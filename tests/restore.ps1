# Checks scripts/restore.ps1 end to end in throwaway folders: a "machine A" backs up its config to a
# local bare repository, a "machine B" restores from it. Nothing touches the real home, the real
# config folder or GitHub, and nothing is created inside the real playbook clone.
# Windows only, like tests/config-backup.ps1. Run by CI and by hand: pwsh -File tests/restore.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'scripts\lib\config.ps1')
$restore = Join-Path $repo 'scripts\restore.ps1'
$backup = Join-Path $repo 'expansions\config-backup\backup.ps1'
$prePush = Join-Path $repo 'expansions\config-backup\pre-push'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-rs-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeA = Join-Path $root 'home-a'; $homeB = Join-Path $root 'home-b'; $homeC = Join-Path $root 'home-c'
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Fwd([string]$p) { $p -replace '\\', '/' }
function Utf8([string]$p) { [IO.File]::ReadAllText($p, [Text.UTF8Encoding]::new($false)) }
function Put([string]$p, [string]$text) { New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [IO.File]::WriteAllText($p, $text, [Text.UTF8Encoding]::new($false)) }
function Head([string]$dir) { (git -C $dir rev-parse HEAD 2>$null) -join '' }
function Hash([string]$p) { (Get-FileHash $p).Hash }
# every spelling of a path as it can appear in a JSON file
function Has-Path([string]$text, [string]$p) {
    $f = Fwd $p
    $text.IndexOf($f, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or $text.IndexOf(($f -replace '/', '\'), [StringComparison]::OrdinalIgnoreCase) -ge 0 -or $text.IndexOf(($f -replace '/', '\\'), [StringComparison]::OrdinalIgnoreCase) -ge 0
}
# runs restore.ps1 in a child pwsh; returns the exit code, output in $script:out
function Run-Restore([string[]]$a) {
    $script:out = (pwsh -NoProfile -NonInteractive -File $restore @a 2>&1 | Out-String)
    $LASTEXITCODE
}
function Run-Backup([string]$cfg, [string]$h, [string[]]$extra = @()) {
    $script:out = (pwsh -NoProfile -NonInteractive -File $backup -ConfigDir $cfg -TargetHome $h @extra 2>&1 | Out-String)
    $LASTEXITCODE
}

$cloneBefore = (git -C $repo status --porcelain --untracked-files=all) -join "`n"

try {
    New-Item -ItemType Directory -Force $homeA, $homeB, $homeC | Out-Null

    # ---- machine A: a config repo with a local bare origin, the push lock, and a filled-in setup.md ----
    $cfgA = Join-Path $root 'config-a'; $bare = Join-Path $root 'origin.git'
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfgA -TargetHome $homeA | Out-Null
    git -C $cfgA init -q
    git -C $cfgA config user.name tester; git -C $cfgA config user.email tester@example.invalid
    git init -q --bare $bare
    git -C $cfgA remote add origin $bare
    git -C $cfgA config agentplaybook.allowLocalRemote true
    Put (Join-Path $cfgA '.git\hooks\pre-push') (([IO.File]::ReadAllText($prePush)) -replace "`r", '')
    $setup = Join-Path $cfgA 'my\setup.md'
    Put $setup ((Utf8 $setup) -replace '<FILL:[^>]*>', 'test')
    Put (Join-Path $cfgA 'expansions.txt') "# Enabled agent-playbook expansions, one per line (managed by scripts/expansion.ps1)`nadvisor-checkpoints`nconfig-backup`n"

    $oldPlaybook = 'D:/old/agent-playbook'
    $hook = [ordered]@{ type = 'command'; command = "pwsh -NoProfile -NonInteractive -File `"$oldPlaybook/expansions/backup/backup.ps1`""; async = $true; timeout = 60; statusMessage = 'Backing up agent config' }
    $settingsA = [ordered]@{
        theme = 'dark'
        hooks = [ordered]@{ Stop = @([ordered]@{ hooks = @($hook) }) }
        statusLine = [ordered]@{ type = 'command'; command = "node `"$(Fwd $homeA)/.claude/statusline.js`"" }
        backslashPath = "$homeA\.claude\thing"
    }
    Put (Join-Path $homeA '.claude\settings.json') ($settingsA | ConvertTo-Json -Depth 10)
    Put (Join-Path $homeA '.claude\keybindings.json') ([ordered]@{ note = "$(Fwd $homeA)/k" } | ConvertTo-Json)
    Put (Join-Path $homeA '.claude\agents\mine.md') 'my own agent'
    Put (Join-Path $homeA '.claude\projects\p1\memory\note.md') 'remember one'
    # the hook of config-backup, as enable writes it, next to one of the person's own
    $codexHooks = (Utf8 (Join-Path $repo 'expansions\config-backup\codex-hooks.json')).Replace('<EXPANSION>', (Fwd (Get-FullPath (Join-Path $repo 'expansions\config-backup')))) | ConvertFrom-Json -AsHashtable
    $codexHooks.hooks.Stop = @([ordered]@{ hooks = @([ordered]@{ type = 'command'; command = "$(Fwd $homeA)/.codex/run.ps1" }) }) + @($codexHooks.hooks.Stop)
    Put (Join-Path $homeA '.codex\hooks.json') ($codexHooks | ConvertTo-Json -Depth 8)
    Put (Join-Path $homeA '.codex\config.toml') "model = `"m1`"`n[desktop]`nwindow = 1`n[features]`nfast = true`n"
    & (Join-Path $repo 'scripts\install.ps1') -TargetHome $homeA -ConfigDir $cfgA | Out-Null
    Check ((Test-Path (Join-Path $homeA '.claude\agents\advisor.md'))) 'setup: machine A has the playbook agents installed'

    Check ((Run-Backup $cfgA $homeA) -eq 0 -and (Head $cfgA) -eq (Head $bare) -and (Head $bare)) 'setup: machine A backs up and pushes to the bare origin'
    $machine = Utf8 (Join-Path $cfgA 'backup\machine.json') | ConvertFrom-Json
    Check ($machine.home -eq (Fwd $homeA) -and $machine.playbookDir -eq (Fwd (Get-FullPath $repo)) -and $machine.configDir -eq (Fwd $cfgA)) 'setup: backup/machine.json records home, playbook clone and config folder'
    # pretend machine A had its playbook clone somewhere else
    Put (Join-Path $cfgA 'backup\machine.json') ((Utf8 (Join-Path $cfgA 'backup\machine.json')).Replace((Fwd (Get-FullPath $repo)), $oldPlaybook))
    git -C $cfgA add -A; git -C $cfgA commit -q -m 'old playbook path'; git -C $cfgA push -q origin HEAD
    Check ((Head $cfgA) -eq (Head $bare)) 'setup: the machine record with the old playbook path is on the origin'

    # ---- dry run on a missing config folder: clone is only announced ----
    $cfgB = Join-Path $root 'config-b'
    $c = Run-Restore @('-From', $bare, '-ConfigDir', $cfgB, '-TargetHome', $homeC, '-DryRun')
    Check ($c -eq 0 -and $out -match 'would: git clone' -and -not (Test-Path $cfgB) -and -not (Get-ChildItem $homeC -Force)) 'dry run with no config folder: announces the clone, changes nothing'

    # ---- missing -From ----
    $c = Run-Restore @('-ConfigDir', (Join-Path $root 'nowhere'), '-TargetHome', $homeC)
    Check ($c -eq 1 -and $out -match 'pass -From') 'no config folder and no -From: stops'
    $c = Run-Restore @('-From', 'https://example.invalid/someone/agent-playbook.git', '-ConfigDir', (Join-Path $root 'nowhere'), '-TargetHome', $homeC)
    Check ($c -eq 1 -and $out -match 'public playbook' -and -not (Test-Path (Join-Path $root 'nowhere'))) '-From naming the public playbook: refused'

    # ---- the restore into machine B ----
    $c = Run-Restore @('-From', $bare, '-ConfigDir', $cfgB, '-TargetHome', $homeB)
    Check ($c -eq 0) "restore into home B exits 0$(if ($c) { ": $out" })"
    $sB = Join-Path $homeB '.claude\settings.json'
    $text = if (Test-Path $sB) { Utf8 $sB } else { '' }
    Check ($text -and -not (Has-Path $text $homeA)) 'settings.json: no path of machine A is left'
    Check ($text.Contains((Fwd $homeB) + '/.claude/statusline.js') -and $text.Contains(($homeB -replace '\\', '\\') + '\\.claude\\thing')) 'settings.json: both slash styles point to home B'
    $mine = (Fwd (Get-FullPath $repo)) + '/expansions/config-backup/backup.ps1'
    Check ($text.Contains($mine) -and $text -notmatch 'old/agent-playbook|expansions/backup/') 'settings.json: the hook points to this playbook clone and to expansions/config-backup'
    $groups = { param($t) @(($t | ConvertFrom-Json).hooks.Stop | Where-Object { ($_.hooks | Where-Object { $_.command -like '*config-backup/backup.ps1*' }) }).Count }
    Check ((& $groups $text) -eq 1) 'settings.json: exactly one backup hook group after the first restore'
    Check ((Utf8 (Join-Path $homeB '.claude\keybindings.json')) -match [regex]::Escape((Fwd $homeB) + '/k')) 'keybindings.json restored and rewritten'
    Check ((Test-Path (Join-Path $homeB '.claude\agents\mine.md')) -and (Test-Path (Join-Path $homeB '.claude\agents\advisor.md'))) 'Claude agents are present'
    Check ((Test-Path (Join-Path $homeB '.codex\agents\advisor.toml'))) 'Codex agents are present'
    $hj = Utf8 (Join-Path $homeB '.codex\hooks.json')
    Check ($hj.Contains((Fwd $homeB) + '/.codex/run.ps1') -and -not (Has-Path $hj $homeA)) 'Codex hooks.json is rewritten to home B'
    $toml = Join-Path $homeB '.codex\config.toml'
    Check ((Test-Path $toml) -and (Utf8 $toml) -match 'model' -and (Utf8 $toml) -notmatch 'desktop') 'Codex config.toml written from the filtered copy'
    Check ((Utf8 (Join-Path $homeB '.claude\projects\p1\memory\note.md')) -match 'remember one') 'memory restored'
    $ptr = Utf8 (Join-Path $homeB '.agent-playbook\config.json') | ConvertFrom-Json
    Check ($ptr.configDir -eq (Get-FullPath $cfgB)) 'the pointer in home B names the new config folder'
    Check (-not (Test-Path (Join-Path $cfgB '.restore-in-progress'))) 'the restore marker is gone after a successful restore'
    $ex = Utf8 (Join-Path $cfgB '.git\info\exclude')
    Check ((@('.sync-failed', '.sync-blocked', '.sync.lock', '.last-sync', '.restore-in-progress', '.deployed/') | Where-Object { $ex -notmatch [regex]::Escape($_) }).Count -eq 0) 'marker names are in .git/info/exclude'
    Check ((Test-Path (Join-Path $homeB '.claude\CLAUDE.md')) -and (Test-Path (Join-Path $homeB '.codex\AGENTS.md'))) 'install.ps1 deployed the global instructions'
    Check ((Get-Content (Join-Path $homeB '.claude\CLAUDE.md') -Raw) -match 'advisor-checkpoints|Advisor checkpoints') 'expansion rules from expansions.txt reached the instructions'
    Check ([IO.File]::Exists((Join-Path $cfgB '.git\hooks\pre-push')) -and -not ([IO.File]::ReadAllBytes((Join-Path $cfgB '.git\hooks\pre-push')) -contains 13)) 'the push lock is installed with LF endings'

    # ---- a second run is a no-op ----
    $hashes = @{}; foreach ($f in '.claude\settings.json', '.claude\keybindings.json', '.codex\hooks.json', '.codex\config.toml') { $hashes[$f] = Hash (Join-Path $homeB $f) }
    $bakBefore = @(Get-ChildItem $homeB -Recurse -Filter '*.bak').Count
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeB)
    Check ($c -eq 0) "second restore exits 0$(if ($c) { ": $out" })"
    Check ($out -match 'git pull --ff-only' -and $out -match 'ok: .*settings\.json is already the restored one' -and $out -notmatch '(?m)differs, kept|^write ') "second restore: pulls, and everything is ok$(if ($out -match '(?m)differs, kept|^write ') { ": $out" })"
    Check (@($hashes.Keys | Where-Object { (Hash (Join-Path $homeB $_)) -ne $hashes[$_] }).Count -eq 0 -and @(Get-ChildItem $homeB -Recurse -Filter '*.bak').Count -eq $bakBefore) 'second restore changes no file'
    Check ((& $groups (Utf8 $sB)) -eq 1) 'settings.json: still exactly one backup hook group after two runs'
    Check (-not (Test-Path (Join-Path $cfgB '.restore-in-progress'))) 'the marker is gone after the second run too'

    # ---- dry run on a fresh home C with the existing config folder ----
    $before = (git -C $cfgB status --porcelain) -join "`n"
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeC, '-DryRun')
    Check ($c -eq 0 -and $out -match 'would' -and $out -match 'Nothing|nothing was changed') "dry run exits 0 and says what it would do$(if ($c) { ": $out" })"
    Check (-not (Get-ChildItem $homeC -Force)) 'dry run: the fresh home stays empty'
    Check (((git -C $cfgB status --porcelain) -join "`n") -eq $before -and -not (Test-Path (Join-Path $cfgB '.restore-in-progress'))) 'dry run: the config folder is unchanged, no marker'

    # ---- an existing different settings.json ----
    Put $sB ((Utf8 $sB).Replace('"theme": "dark"', '"theme": "light"'))
    $edited = Hash $sB
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeB)
    Check ($c -eq 0 -and $out -match 'differs, kept' -and (Hash $sB) -eq $edited -and -not (Test-Path "$sB.bak")) 'a different settings.json is kept without -Force'
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeB, '-Force')
    Check ($c -eq 0 -and (Test-Path "$sB.bak") -and (Utf8 $sB) -match '"theme": "dark"' -and (Utf8 "$sB.bak") -match '"theme": "light"') '-Force replaces it and keeps a .bak'
    Check ((& $groups (Utf8 $sB)) -eq 1) 'settings.json: still one backup hook group after -Force'

    # ---- keys the backup does not hold ----
    $asRestored = Utf8 $sB
    $j = Utf8 $sB | ConvertFrom-Json -AsHashtable -DateKind String; $j['env'] = [ordered]@{ MY_TOKEN = 'short-1'; OTHER = 'x' }
    Put $sB ((ConvertTo-Json $j -Depth 100))
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeB, '-Force')
    Check ($c -eq 0 -and (Utf8 $sB) -match 'short-1' -and (Utf8 $sB) -notmatch 'OTHER') '-Force takes the backup''s settings and keeps this computer''s keys'
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeB)
    Check ($c -eq 0 -and $out -notmatch 'differs, kept: .*settings\.json') 'a key only this computer has is no difference'
    . (Join-Path $repo 'scripts\lib\config.ps1')
    $compact = (Get-SettingsForBackup '{"a":{"b":1},"env":{}}' -Rewrite).Text
    Check ((Get-SettingsForBackup "{`n  `"a`": { `"b`": 1 },`n  `"env`": { `"OPENAI_KEY`": `"x`" }`n}").Text -eq $compact) 'also when the two files are laid out differently'
    Put $sB $asRestored

    # ---- the config folder in use is never taken for a trial home ----
    $homeG = Join-Path $root 'home-g'; New-Item -ItemType Directory -Force $homeG | Out-Null
    $state = { ((git -C $cfgB status --porcelain) -join "`n") + (Head $cfgB) + (Hash (Join-Path $cfgB 'my\setup.md')) }
    $before = & $state; $realHome = $env:USERPROFILE; $env:USERPROFILE = $homeB      # the child process takes home B for the real one
    try {
        $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeG)
        Check ($c -eq 1 -and $out -match 'config folder in use' -and (& $state) -eq $before -and -not (Get-ChildItem $homeG -Force) -and -not (Test-Path (Join-Path $cfgB '.restore-in-progress'))) 'another home with the config folder in use: refused, nothing changed'
        $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeG, '-DryRun')
        Check ($c -eq 0 -and (& $state) -eq $before -and -not (Get-ChildItem $homeG -Force)) 'its dry run is allowed and changes nothing'
        $c = Run-Restore @('-From', $cfgB, '-ConfigDir', (Join-Path $root 'config-g'), '-TargetHome', $homeG)
        Check ($c -eq 0 -and (& $state) -eq $before -and (Test-Path (Join-Path $homeG '.claude\CLAUDE.md'))) "the way the message names, a copy, works$(if ($c) { ": $out" })"
        # the user's own file in the starter folder outlives a restore with -Force
        $sg = Join-Path $root 'config-g\my\setup.md'; $own = Join-Path $homeG 'dev\new-one\AGENTS.md'
        Put $sg ((Utf8 $sg) -replace '(?m)^- \*\*Starter folder\*\*.*$', '- **Starter folder:** `C:\some\new-one`.')
        Put $own 'HAND-WRITTEN'
        $c = Run-Restore @('-ConfigDir', (Join-Path $root 'config-g'), '-TargetHome', $homeG, '-NoPull', '-Force')
        Check ($c -eq 0 -and (Utf8 $own) -eq 'HAND-WRITTEN' -and $out -match 'starter: SKIPPED' -and (Test-Path (Join-Path (Split-Path $own) 'CLAUDE.md'))) "restore -Force keeps the user's own starter file and adds the missing one$(if ($c) { ": $out" })"
    } finally { $env:USERPROFILE = $realHome }

    # ---- a dirty config folder is never touched ----
    Put (Join-Path $cfgB 'unsaved.md') 'work in progress'
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeB)
    Check ($c -eq 1 -and $out -match 'uncommitted' -and (Test-Path (Join-Path $cfgB 'unsaved.md')) -and -not (Test-Path (Join-Path $cfgB '.restore-in-progress'))) 'uncommitted changes in the config folder: stops before touching anything'
    Remove-Item (Join-Path $cfgB 'unsaved.md')
    $notRepo = Join-Path $root 'not-a-repo'; Put (Join-Path $notRepo 'file.txt') 'x'
    $c = Run-Restore @('-ConfigDir', $notRepo, '-TargetHome', $homeC)
    Check ($c -eq 1 -and $out -match 'not the root of a git repository') 'an existing folder that is not a repository: stops'
    $c = Run-Restore @('-From', $bare, '-ConfigDir', (Join-Path $repo 'inside-clone'), '-TargetHome', $homeC)
    Check ($c -eq 1 -and $out -match 'outside the playbook clone' -and -not (Test-Path (Join-Path $repo 'inside-clone'))) 'a config folder inside the playbook clone: refused'

    # ---- pointer elsewhere needs -Force ----
    $homeD = Join-Path $root 'home-d'
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir (Join-Path $root 'other-config') -TargetHome $homeD | Out-Null
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeD)
    Check ($c -eq 1 -and $out -match 'already points at' -and (Test-Path (Join-Path $cfgB '.restore-in-progress'))) 'a pointer to another folder stops the restore and leaves the marker'
    Remove-Item (Join-Path $cfgB '.restore-in-progress') -Force
    $c = Run-Restore @('-ConfigDir', $cfgB, '-TargetHome', $homeD, '-Force')
    Check ($c -eq 0 -and ((Utf8 (Join-Path $homeD '.agent-playbook\config.json') | ConvertFrom-Json).configDir -eq (Get-FullPath $cfgB))) '-Force repoints the pointer'

    # ---- a failing expansion is reported, the rest goes on ----
    $cfgE = Join-Path $root 'config-e'; $homeE = Join-Path $root 'home-e'
    git clone -q $bare $cfgE
    Put (Join-Path $cfgE 'expansions.txt') "no-such-expansion`nadvisor-checkpoints`n"
    git -C $cfgE -c user.name=t -c user.email=t@example.invalid commit -q -am 'bad expansion'
    $c = Run-Restore @('-ConfigDir', $cfgE, '-TargetHome', $homeE)
    Check ($c -eq 1 -and $out -match 'FAILURES' -and $out -match 'no-such-expansion' -and $out -match 'advisor-checkpoints enabled' -and (Test-Path (Join-Path $homeE '.claude\settings.json'))) 'a failing expansion is reported at the end, the others are still enabled'

    # ---- round trip: backing up machine B changes only what is machine-specific ----
    git -C $cfgB config user.name tester; git -C $cfgB config user.email tester@example.invalid
    $h0 = Head $cfgB
    $c = Run-Backup $cfgB $homeB @('-NoPush', '-Force')
    Check ($c -eq 0 -and (Head $cfgB) -ne $h0) "round trip: backup from machine B commits$(if ($c) { ": $out" })"
    $changed = @(git -C $cfgB diff --name-only HEAD~1 HEAD)
    $allowed = 'backup/machine.json', 'backup/claude/settings.json', 'backup/codex/hooks.json', 'backup/claude/keybindings.json', 'my/DEVLOG.md'
    Check ($changed -contains 'backup/machine.json' -and @($changed | Where-Object { $allowed -notcontains $_ }).Count -eq 0) "round trip: only machine-specific files differ ($($changed -join ', '))"
    $mB = Utf8 (Join-Path $cfgB 'backup\machine.json') | ConvertFrom-Json
    Check ($mB.home -eq (Fwd $homeB) -and $mB.configDir -eq (Fwd $cfgB)) 'round trip: machine.json now names machine B'
    $h1 = Head $cfgB
    Check ((Run-Backup $cfgB $homeB @('-NoPush', '-Force')) -eq 0 -and (Head $cfgB) -eq $h1) 'round trip: a second backup from B commits nothing'
    # ---- the playbook stays where it was, only the home moves (B recorded this very clone) ----
    $homeF = Join-Path $root 'homeF'; New-Item -ItemType Directory -Force $homeF | Out-Null
    $cfgF = Join-Path $root 'cfgF'
    # as on a real machine the old home is a prefix of the playbook path
    $mjB = Join-Path $cfgB 'backup\machine.json'
    $mObj = Utf8 $mjB | ConvertFrom-Json; $mObj.home = Fwd (Split-Path -Parent (Get-FullPath $repo))
    [IO.File]::WriteAllText($mjB, ($mObj | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
    git -C $cfgB add backup/machine.json; git -C $cfgB commit -q -m 'home above the playbook'
    $c = Run-Restore @('-From', $cfgB, '-ConfigDir', $cfgF, '-TargetHome', $homeF)
    $sF = Utf8 (Join-Path $homeF '.claude\settings.json')
    # (paths of home B are not checked here: this machine.json names the playbook's parent as the old home)
    $broken = (Fwd $homeF) + '/' + (Split-Path -Leaf $repo)
    Check ($c -eq 0) "unchanged playbook path, new home: restore exits 0 (exit $c)"
    Check (-not $sF.Contains($broken)) "unchanged playbook path, new home: no playbook path rewritten into the new home ($broken)"
    Check ($sF.Contains((Fwd (Get-FullPath $repo)))) "unchanged playbook path, new home: the playbook path is still there ($(Fwd (Get-FullPath $repo)))"
    # ---- -NoPull, your own steps (my/restore.extra.ps1), Codex tables appended ----
    Set-Content (Join-Path $cfgF 'my\scratch-note.txt') 'uncommitted'            # dirty on purpose
    Set-Content (Join-Path $cfgF 'my\restore.extra.ps1') 'param($ConfigDir, $TargetHome, $PlaybookDir, [switch]$DryRun); if (-not $DryRun) { Set-Content (Join-Path $TargetHome "extra-ran.txt") "$ConfigDir|$PlaybookDir" }; "extra says hello"'
    $tomlF = Join-Path $homeF '.codex\config.toml'
    $tomlText = Utf8 $tomlF
    $firstTable = ([regex]::Match($tomlText, '(?m)^\[[^\]]+\]')).Value
    if ($firstTable) { [IO.File]::WriteAllText($tomlF, ($tomlText -replace ('(?ms)^' + [regex]::Escape($firstTable) + '.*?(?=^\[|\z)'), ''), [Text.UTF8Encoding]::new($false)) }
    $c = Run-Restore @('-ConfigDir', $cfgF, '-TargetHome', $homeF, '-NoPull')
    Check ($c -eq 0) "-NoPull on a folder with uncommitted changes runs (exit $c)"
    $ran = Join-Path $homeF 'extra-ran.txt'
    Check ((Test-Path $ran) -and (Utf8 $ran) -match [regex]::Escape($cfgF) -and $out -match 'extra says hello') 'my/restore.extra.ps1 runs last with -ConfigDir/-PlaybookDir and its output is shown'
    if ($firstTable) { Check ((Utf8 $tomlF).Contains($firstTable) -and (Test-Path "$tomlF.bak")) "a Codex table missing at home is appended ($firstTable), .bak kept" }
    Set-Content (Join-Path $cfgF 'my\restore.extra.ps1') 'exit 3'
    $c = Run-Restore @('-ConfigDir', $cfgF, '-TargetHome', $homeF, '-NoPull')
    Check ($c -eq 1 -and $out -match 'restore\.extra\.ps1 exited 3') 'a failing my/restore.extra.ps1 makes the restore report a failure'
    Set-Content (Join-Path $cfgF 'my\restore.extra.ps1') ('Set-Content (Join-Path "' + $homeF + '" "naive-ran.txt") "ran"')   # no param block, no -DryRun
    $c = Run-Restore @('-ConfigDir', $cfgF, '-TargetHome', $homeF, '-NoPull', '-DryRun')
    Check (-not (Test-Path (Join-Path $homeF 'naive-ran.txt')) -and $out -match 'would run') 'a dry run does not start a my/restore.extra.ps1 that has no -DryRun parameter'    # ---- a submodule that cannot be fetched (private, not signed in) does not stop the restore ----
    $subSrc = Join-Path $root 'sub-src'; git init -q $subSrc; git -C $subSrc config user.name t; git -C $subSrc config user.email t@example.invalid
    Set-Content (Join-Path $subSrc 'a.txt') 'a'; git -C $subSrc add a.txt; git -C $subSrc commit -q -m a
    git -C $cfgB -c protocol.file.allow=always submodule add -q $subSrc skills/sub 2>$null; git -C $cfgB commit -q -m 'add a submodule'
    Remove-Item -Recurse -Force $subSrc
    $homeH = Join-Path $root 'homeH'; New-Item -ItemType Directory -Force $homeH | Out-Null
    $c = Run-Restore @('-From', $cfgB, '-ConfigDir', (Join-Path $root 'cfgH'), '-TargetHome', $homeH)
    Check ($c -eq 0 -and $out -match 'submodule update failed' -and (Test-Path (Join-Path $homeH '.claude\settings.json'))) "an unreachable submodule is reported, the rest is restored (exit $c)"
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
$cloneAfter = (git -C $repo status --porcelain --untracked-files=all) -join "`n"
Check ($cloneAfter -eq $cloneBefore) 'the real playbook clone is untouched by this test'
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
