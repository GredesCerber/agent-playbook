# Restores your setup on a new or reinstalled machine from your private config repository.
#   pwsh -File scripts/restore.ps1 -From <your private config repo URL> [-ConfigDir <folder>] [-DryRun] [-Force]
# Run it from a fresh clone of the playbook. Needs git, and gh / git signed in when the repo is private.
# It is the reverse of the config-backup expansion and runs by hand, never from a hook. Steps:
#   1. clones the config repo into -ConfigDir (default: agent-config next to the playbook clone), or,
#      when that folder exists, checks it is a clean git repository and fast-forwards it;
#   2. keeps the marker files out of git status and creates <config>/.restore-in-progress, so the
#      backup does nothing until the restore is over (removed at the end; left in place when the
#      restore had to stop half way);
#   3. runs scripts/init-config.ps1 (the pointer ~/.agent-playbook/config.json; existing my/ files are kept,
#      missing template files are added);
#   4. rewrites machine paths of the old machine (backup/machine.json) to this machine's, also in
#      my/setup.md, the projects map and fast-check-allow.txt;
#   5. ~/.claude/settings.json, keybindings.json and ~/.codex/hooks.json: written when missing,
#      kept when they differ: the backup's version goes next to the file as <name>.from-backup, and the
#      backup leaves its own copy alone until that file is gone (-Force replaces the file instead);
#   6. runs scripts/install.ps1 (agents, skills, global instructions);
#   7. agents of Claude and Codex that install.ps1 does not provide, and your own skills, commands,
#      hook scripts and so on (Get-OwnFolders in lib/config.ps1): only missing files are copied;
#   8. ~/.codex/config.toml: written from the filtered copy when missing, otherwise left for you to merge;
#   9. Claude memory: only files missing at home are copied, never overwritten;
#  10. enables every expansion in <config>/expansions.txt, one by one (a failure is reported and the
#      rest goes on);
#  11. installs the config repo's push lock when config-backup is enabled, registers the weekly report's task
#      when weekly-report is enabled (Windows, real home), then runs your own <config>/my/restore.extra.ps1
#      if you have one: the personal part of your restore (tools, plugins, MCP servers, skill repos...).
# -Force: replaces differing settings files (with a .bak), repoints the pointer when it names another
# config folder, and lets install.ps1 replace hand-edited agents and instructions (it keeps .bak copies).
# -DryRun changes nothing: it prints what each step would do (on a fresh machine only the clone, since the
# later steps read the cloned files). Exit 0 when all went well, 1 otherwise.
# It never creates a GitHub repository and never reads credentials.
# -NoPull: use an existing config folder as it is (no pull, no clean-tree check); for wrappers that already have it.
param([string]$From, [string]$ConfigDir, [string]$TargetHome = $HOME, [switch]$DryRun, [switch]$Force, [switch]$NoPull)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\config.ps1')
$utf8 = [Text.UTF8Encoding]::new($false)
$repoFull = Get-FullPath $repo
$TargetHome = Get-FullPath $TargetHome
$prefix = if ($DryRun) { 'would: ' } else { '' }

$failures = [Collections.Generic.List[string]]::new()
$kept = [Collections.Generic.List[string]]::new()
$byHand = [Collections.Generic.List[string]]::new()
$restored = [Collections.Generic.List[string]]::new()
$marker = $null; $markerMade = $false

function Say([string]$m) { Write-Host $m }
function Step([string]$title) { Write-Host ''; Write-Host "== $title" }
function Finish([int]$code) {
    if ($script:markerMade) {
        if ($script:aborted) {
            Say "The restore stopped half way: $($script:marker) was left in place, so the backup stays idle (after an hour it reports it). Fix the cause and run restore.ps1 again, or delete the marker after checking."
        } else {
            # from here on this home takes part in the backup (files kept as different stay held)
            $hs = Get-HomeStamp $cfg $TargetHome
            New-Item -ItemType Directory -Force (Split-Path $hs) | Out-Null; Set-Content -LiteralPath $hs $cfg
            Remove-Item $script:marker -Force -ErrorAction SilentlyContinue
            Say "removed the marker $($script:marker)"
        }
    }
    exit $code
}
function Stop-Restore([string]$why) { Say "STOP - $why"; $script:aborted = $true; Finish 1 }
$script:aborted = $false

# ---- 1. the config folder ----
Step '1. config folder'
if (-not $ConfigDir) { $ConfigDir = Join-Path (Split-Path -Parent $repoFull) 'agent-config' }
$cfg = Get-FullPath $ConfigDir
if (Test-Inside $cfg $repoFull) { Stop-Restore "the config folder must be outside the playbook clone ($repoFull): the playbook is public." }
# A test home with the config folder this computer works with: the steps below would write the test home's
# paths into that folder (my/setup.md, the projects map, fast-check-allow.txt).
if (-not $DryRun -and $TargetHome -ine (Get-FullPath $HOME)) {
    $inUse = try { (Get-Content -LiteralPath (Get-PointerPath) -Raw -ErrorAction Stop | ConvertFrom-Json).configDir } catch { $null }
    if ($inUse -and (Get-FullPath $inUse) -ieq $cfg) { Stop-Restore "$cfg is the config folder in use on this computer, and a restore into another home ($TargetHome) would rewrite the paths in it. Nothing was changed. For a trial give a copy: -From `"$cfg`" -ConfigDir <a new folder>." }
}
if ($From -match '[/\\:]agent-playbook(\.git)?/?$') { Stop-Restore "-From names the public playbook ($From). Give your private config repository." }
$exists = (Test-Path $cfg) -and (@(Get-ChildItem $cfg -Force).Count -gt 0)
$markerNames = '.sync-failed', '.sync-blocked', '.sync.lock', '.last-sync', '.restore-in-progress', '.deployed/'

if (-not $exists) {
    if (-not $From) { Stop-Restore "$cfg does not exist: pass -From <your private config repository URL> to clone it." }
    if ($DryRun) {
        Say "would: git clone $From $cfg"
        Say 'would: ...then every step below, which reads the cloned repository (a dry run stops here when the folder is missing).'
        Say 'Nothing was changed.'
        exit 0
    }
    Say "git clone $From $cfg"
    # Claude memory folders are named after long project paths: allow paths over 260 characters.
    $out = git -c core.longpaths=true clone -q -c core.longpaths=true -- $From $cfg 2>&1
    if ($LASTEXITCODE -ne 0) { Stop-Restore "git clone failed: $($out -join ' ')" }
    # Submodules (often private repositories) are a soft step: a machine not signed in to GitHub yet still restores the rest.
    if (Test-Path (Join-Path $cfg '.gitmodules')) {
        $out = git -C $cfg -c core.longpaths=true submodule update -q --init --recursive 2>&1
        if ($LASTEXITCODE -ne 0) {
            Say "note: git submodule update failed ($($out -join ' ')); sign in (gh auth login), then run: git -C `"$cfg`" submodule update --init --recursive"
            $byHand.Add("submodules: git -C `"$cfg`" submodule update --init --recursive (after signing in to GitHub)")
        }
    }
} else {
    if ($From) { Say "note: $cfg exists, so -From is not used." }
    if ($NoPull) { Say "-NoPull: $cfg is used as it is (no pull, no clean-tree check)" }
    if (-not (Test-GitRoot $cfg)) { Stop-Restore "$cfg exists but is not the root of a git repository$(if ($gitRootError) { " (git says: $gitRootError)" }). Use another -ConfigDir, or clone into an empty folder." }
    # Content based, not `git status`: with core.autocrlf a file that only differs in line endings
    # (an expansion rewriting expansions.txt) shows as modified in status but has no diff.
    $dirty = @()
    $dirty += @(git -C $cfg diff --name-only 2>$null)
    $dirty += @(git -C $cfg diff --cached --name-only 2>$null)
    $dirty += @(git -C $cfg ls-files --others --exclude-standard 2>$null | Where-Object { $p = $_; -not ($markerNames | Where-Object { $p -eq $_ -or $p.StartsWith($_) }) })
    $dirty = @($dirty | Where-Object { $_ })
    # A restore itself adds template files to my/ and rewrites paths there, and its report may ask for a
    # corrected line in my/setup.md: none of that may block the next run.
    $ownEdits = @($dirty | Where-Object { $_ -like 'my/*' -or $_ -in 'fast-check-allow.txt', 'projects.md', 'expansions.txt' })
    $dirty = @($dirty | Where-Object { $ownEdits -notcontains $_ })
    if ($ownEdits -and -not $NoPull) { Say "note: uncommitted changes in your own files are used as they are: $($ownEdits -join ', ')" }
    if ($dirty -and -not $NoPull) { Stop-Restore "$cfg has uncommitted changes ($($dirty[0]) ...). Commit or stash them first: a restore never touches unsaved work." }
    if ($NoPull) { }
    elseif ($DryRun) { Say "would: git pull --ff-only in $cfg (a dry run does not fetch; it reads what is on disk)" }
    else {
        Say "git pull --ff-only in $cfg"
        $out = git -C $cfg pull -q --ff-only 2>&1
        if ($LASTEXITCODE -ne 0 -and $ownEdits) { Say "note: not pulled, going on with what is on disk: $($out -join ' ')" }
        elseif ($LASTEXITCODE -ne 0) { Stop-Restore "git pull --ff-only failed: $($out -join ' ')" }
        if (Test-Path (Join-Path $cfg '.gitmodules')) {
            $out = git -C $cfg submodule update -q --init --recursive 2>&1
            if ($LASTEXITCODE -ne 0) { Say "note: git submodule update failed ($($out -join ' ')); private submodules need gh / git signed in" }
        }
    }
}
if (-not (Test-Path (Join-Path $cfg 'my'))) { Stop-Restore "$cfg has no my/ folder: it is not a config repository made by this playbook." }

# ---- 2. marker names out of git status, restore marker on ----
Step '2. markers'
$exclude = (git -C $cfg rev-parse --path-format=absolute --git-path info/exclude) -join ''
$have = if (Test-Path $exclude) { @(Get-Content $exclude) } else { @() }
$missing = @($markerNames | Where-Object { $have -notcontains $_ })
if ($missing) {
    Say "${prefix}add to $exclude : $($missing -join ' ')"
    if (-not $DryRun) { New-Item -ItemType Directory -Force (Split-Path $exclude) | Out-Null; Add-Content $exclude $missing }
} else { Say 'ok: marker names already excluded from git status' }
$marker = Join-Path $cfg '.restore-in-progress'
Say "${prefix}create $marker (the backup stays idle until the end)"
if (-not $DryRun) { New-Item -ItemType File -Force $marker | Out-Null; $markerMade = $true }

try {
    # ---- 3. pointer and my/ ----
    Step '3. pointer and my/'
    $a = @{ ConfigDir = $cfg; TargetHome = $TargetHome }
    if ($DryRun) { $a.DryRun = $true }
    if ($Force) { $a.Force = $true }
    $out = & (Join-Path $PSScriptRoot 'init-config.ps1') @a *>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { Stop-Restore ("init-config.ps1 refused:`n" + $out.Trim()) }
    Say (($out -split "`r?`n" | Where-Object { $_ -match '^(done|would|kept):' }) -join "`n")

    # ---- 4. path rewrite map ----
    Step '4. path rewrite'
    $machineFile = Join-Path $cfg 'backup\machine.json'
    $script:rules = [ordered]@{}      # lowercase old text -> new text, over every spelling
    function Add-Rule([string]$old, [string]$new) {
        if (-not $old) { return }
        $o = ($old -replace '\\', '/').TrimEnd('/'); $n = ($new -replace '\\', '/').TrimEnd('/')
        # a path that stays the same is kept as a rule too: as the longest match it shields itself from a shorter rule (e.g. the home folder)
        foreach ($form in @(@($o, $n), @($o.Replace('/', '\'), $n.Replace('/', '\')), @($o.Replace('/', '\\'), $n.Replace('/', '\\')))) {
            $script:rules[$form[0].ToLowerInvariant()] = $form[1]
        }
    }
    if (Test-Path $machineFile) {
        $m = [IO.File]::ReadAllText($machineFile, $utf8) | ConvertFrom-Json
        Add-Rule $m.home $TargetHome
        Add-Rule $m.playbookDir $repoFull
        Add-Rule $m.configDir $cfg
        Say "old machine: home $($m.home); this machine: home $($TargetHome -replace '\\', '/')"
    } else {
        Say 'no backup/machine.json: no path rewrite (the old machine never recorded its paths).'
    }
    $script:pathRegex = $null
    if ($script:rules.Count) {
        $alts = $script:rules.Keys | Sort-Object { $_.Length } -Descending | ForEach-Object { [regex]::Escape($_) }
        $script:pathRegex = [regex]::new('(?:' + ($alts -join '|') + ')(?![\w.-])', 'IgnoreCase')
    }
    function Convert-Paths([string]$text) {
        if ($script:pathRegex) {
            $text = $script:pathRegex.Replace($text, [Text.RegularExpressions.MatchEvaluator]{ param($mm) $script:rules[$mm.Value.ToLowerInvariant()] })
        }
        # the expansion folder was renamed
        [regex]::Replace($text, 'expansions([/\\]{1,2})backup([/\\]{1,2})', 'expansions$1config-backup$2')
    }
    function Get-Norm([string]$t) { $t -replace "`r`n", "`n" }
    # Until this home has been backed up or restored once (Test-KnownHome), the backup holds the better
    # version. A file kept as different is then held: the backup's version goes next to it, and backup.ps1
    # does not touch its copy while that file exists. Later the machine's own files are the newer ones.
    $script:firstTime = -not (Test-KnownHome $cfg $TargetHome)
    function Hold-Back([string]$dst, [byte[]]$bytes) {
        if (Test-Path -LiteralPath "$dst.from-backup") { return $true }   # still waiting from an earlier run
        if (-not $script:firstTime) { return $false }
        if (-not $DryRun) { [IO.File]::WriteAllBytes("$dst.from-backup", $bytes) }
        $true
    }
    # Same content, line endings aside; anything that is not clean UTF-8 text is compared byte by byte.
    $strict = [Text.UTF8Encoding]::new($false, $true)
    function Test-Same([byte[]]$x, [byte[]]$y) {
        if ([Linq.Enumerable]::SequenceEqual($x, $y)) { return $true }
        try { (Get-Norm $strict.GetString($x)) -ceq (Get-Norm $strict.GetString($y)) } catch { $false }
    }
    function Clear-Held([string]$dst) { if (-not $DryRun) { Remove-Item -LiteralPath "$dst.from-backup" -Force -ErrorAction SilentlyContinue } }
    $heldHint = 'the backup''s version is next to it as <name>.from-backup. Merge what you need and delete that file; until then changes to this file are not backed up'

    # Your own files that name folders of the old machine.
    foreach ($rel in 'my\setup.md', 'my\projects.md', 'projects.md', 'fast-check-allow.txt') {
        $f = Join-Path $cfg $rel
        if (-not (Test-Path $f)) { continue }
        try { $old = $strict.GetString([IO.File]::ReadAllBytes($f)) } catch { $byHand.Add("$f is not saved as UTF-8, so the old computer's paths in it were not rewritten: save it as UTF-8 and correct them"); continue }
        $new = Convert-Paths $old
        if ($old -ceq $new) { continue }
        Say "${prefix}rewrite old paths in $rel"
        if (-not $DryRun) { [IO.File]::WriteAllText($f, $new, $utf8) }
        $script:restored.Add("old paths rewritten in $rel")
    }

    # A JSON file from the backup, rewritten, to its place at home.
    function Restore-Json([string]$srcFile, [string]$dst, [string]$label) {
        if (-not (Test-Path $srcFile)) { Say "skip: no $label in the backup"; return }
        $text = Convert-Paths ([IO.File]::ReadAllText($srcFile, $utf8))
        try { $null = $text | ConvertFrom-Json } catch { $script:failures.Add("$label : the rewritten backup is not valid JSON ($($_.Exception.Message))"); Say "FAIL  $label (not valid JSON after the rewrite)"; return }
        if (-not (Test-Path $dst)) {
            Say "${prefix}write $dst"
            if (-not $DryRun) { New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null; [IO.File]::WriteAllText($dst, $text, $utf8) }
            $script:restored.Add($label); return
        }
        # the backup leaves out env entries that hold keys: they are no difference, and -Force keeps them
        $safe = Get-SettingsForBackup ([IO.File]::ReadAllText($dst, $utf8))
        $theirs = if ($safe.Left.Count) { (Get-SettingsForBackup $text -Rewrite).Text } else { $text }
        if ((Get-Norm $safe.Text) -eq (Get-Norm $theirs)) { Say "ok: $dst is already the restored one"; Clear-Held $dst; return }
        if (-not $Force) {
            Say "differs, kept: $dst (rerun with -Force to replace; the old file is kept)"
            $script:kept.Add("$dst ($(if (Hold-Back $dst $utf8.GetBytes($text)) { "$heldHint; or " })rerun with -Force to take the backup's version)"); return
        }
        if ($safe.Left.Count) {
            $mine = [IO.File]::ReadAllText($dst, $utf8) | ConvertFrom-Json -AsHashtable -DateKind String
            $merged = $text | ConvertFrom-Json -AsHashtable -DateKind String
            if ($merged['env'] -isnot [Collections.IDictionary]) { $merged['env'] = [ordered]@{} }
            foreach ($name in $safe.Left) { if (-not $merged['env'].Contains($name)) { $merged['env'][$name] = $mine['env'][$name] } }
            $text = (ConvertTo-Json -InputObject $merged -Depth 100) + "`n"
            Say "kept from this computer: env.$($safe.Left -join ', env.') (the backup does not hold keys)"
        }
        Say "${prefix}replace $dst (old copy kept as .bak)"
        if (-not $DryRun) { Say "your file is kept as $(Save-OwnCopy $dst)"; Copy-Item $dst "$dst.bak" -Force; [IO.File]::WriteAllText($dst, $text, $utf8); Clear-Held $dst }
        $script:restored.Add("$label (replaced, .bak kept)")
    }
    # Files missing at the destination only; never overwrites. Returns how many. A file that exists and
    # differs is reported and held (see Hold-Back), unless install.ps1 provides it (-SkipProvided).
    function Copy-Missing([string]$srcDir, [string]$dstDir, [switch]$SkipProvided) {
        $n = 0
        if (-not (Test-Path $srcDir)) { return 0 }
        foreach ($f in Get-ChildItem $srcDir -Recurse -File -Force) {
            $rel = $f.FullName.Substring($srcDir.Length).TrimStart('\', '/')
            $to = Join-Path $dstDir $rel
            if (Test-Path -LiteralPath $to) {
                if ($SkipProvided -and $script:provided.ContainsKey($to.ToLowerInvariant())) { continue }
                $bytes = [IO.File]::ReadAllBytes($f.FullName)
                if (Test-Same ([IO.File]::ReadAllBytes($to)) $bytes) { Clear-Held $to; continue }
                if (Hold-Back $to $bytes) { Say "differs, kept: $to"; $script:kept.Add("$to ($heldHint)") }
                continue
            }
            if (-not $DryRun) { New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null; Copy-Item -LiteralPath $f.FullName -Destination $to }
            $n++
        }
        $n
    }

    # ---- 5. Claude settings ----
    Step '5. Claude settings and keybindings'
    $bc = Join-Path $cfg 'backup\claude'; $bx = Join-Path $cfg 'backup\codex'
    $hc = Join-Path $TargetHome '.claude'; $hx = Join-Path $TargetHome '.codex'
    Restore-Json (Join-Path $bc 'settings.json') (Join-Path $hc 'settings.json') '~/.claude/settings.json'
    Restore-Json (Join-Path $bc 'keybindings.json') (Join-Path $hc 'keybindings.json') '~/.claude/keybindings.json'

    # ---- 6. install ----
    Step '6. install.ps1 (agents, skills, global instructions)'
    $a = @{ TargetHome = $TargetHome; ConfigDir = $cfg }
    if ($DryRun) { $a.DryRun = $true }
    if ($Force) { $a.Force = $true }
    # The starter folder named in my/setup.md ("Starter folder" line); under a test home it goes to <home>\dev\<its name>.
    $setupFile = Join-Path $cfg 'my\setup.md'; $starter = ''
    if (Test-Path $setupFile) {
        $starter = (Get-StarterFolder $cfg $TargetHome).Path
        if ($starter) {
            # the old machine may have had another drive: a folder that cannot be made is a note, not the end
            try {
                if (-not (Test-Path ([IO.Path]::GetPathRoot($starter)))) { throw "there is no drive $([IO.Path]::GetPathRoot($starter)) here" }
                if (Test-Path -LiteralPath $starter -PathType Leaf) { throw 'a file is in its place' }
                if (-not $DryRun) { $null = [IO.Directory]::CreateDirectory($starter) }
                Say "starter folder: $starter"      # install.ps1 reads the same line; -StarterDir with -Force would replace the user's own file there
            } catch {
                Say "note: starter folder $starter skipped: $($_.Exception.Message)"
                $byHand.Add("starter folder $starter cannot be made here ($($_.Exception.Message)): correct the `"Starter folder`" line in $setupFile, then run scripts/install.ps1")
            }
        }
        $gone = @([regex]::Matches([IO.File]::ReadAllText($setupFile, $utf8), '`([A-Za-z]:\\[^`<>*?|"\r\n]+)`') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique | Where-Object { $_ -ine $starter -and -not (Test-Path -LiteralPath $_) })
        if ($gone) { $byHand.Add("$setupFile names folders that do not exist here: $($gone -join ', '). Create them, or correct the lines and run scripts/deploy-instructions.ps1") }
    }
    $out = & (Join-Path $PSScriptRoot 'install.ps1') @a *>&1 | Out-String
    $code = $LASTEXITCODE
    ($out -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { "  $_" }) | ForEach-Object { Say $_ }
    if ($code -ne 0) { $failures.Add("install.ps1 exited $code (see its output above)") } else { $restored.Add('install.ps1 (agents, skills, global instructions)') }

    # ---- 7. agents ----
    Step '7. agents left over (not provided by the playbook or my/)'
    $script:provided = Get-InstallRecords $cfg $TargetHome
    $n = Copy-Missing (Join-Path $bc 'agents') (Join-Path $hc 'agents') -SkipProvided; Say "$prefix$n Claude agent file(s) missing at home, copied (existing ones are never overwritten)"
    if ($n) { $restored.Add("$n Claude agent file(s)") }
    $n = Copy-Missing (Join-Path $bx 'agents') (Join-Path $hx 'agents') -SkipProvided; Say "$prefix$n Codex agent file(s) missing at home, copied"
    if ($n) { $restored.Add("$n Codex agent file(s)") }
    # your own skills, commands, hook scripts, output styles, rules, and loose scripts in ~/.claude
    foreach ($o in @(Get-OwnFolders) + @{ Home = '.claude'; Backup = 'claude\scripts' }) {
        $n = Copy-Missing (Join-Path $cfg "backup\$($o.Backup)") (Join-Path $TargetHome $o.Home)
        if ($n) { Say "$prefix$n own file(s) missing in ~\$($o.Home), copied"; $restored.Add("$n own file(s) in ~/$($o.Home -replace '\\', '/')") }
    }

    # ---- 8. Codex ----
    Step '8. Codex'
    Restore-Json (Join-Path $bx 'hooks.json') (Join-Path $hx 'hooks.json') '~/.codex/hooks.json'
    $toml = Join-Path $bx 'config.filtered.toml'; $dstToml = Join-Path $hx 'config.toml'
    if (-not (Test-Path $toml)) { Say 'skip: no Codex config in the backup' }
    elseif (-not (Test-Path $dstToml)) {
        Say "${prefix}write $dstToml (from config.filtered.toml: app sections, machine paths and secrets are not in it)"
        if (-not $DryRun) { New-Item -ItemType Directory -Force $hx | Out-Null; Copy-Item $toml $dstToml }
        $restored.Add('~/.codex/config.toml')
    } else {
        # Never overwritten: only tables ([name]) missing from the live file are appended; keys inside an
        # existing table are left as they are (merge those by hand if they differ).
        $liveText = [IO.File]::ReadAllText($dstToml, $utf8)
        $add = @()
        foreach ($b in [regex]::Split([IO.File]::ReadAllText($toml, $utf8), '(?m)^(?=\[)')) {
            $hdr = ([regex]::Match($b, '^\[[^\]]+\]')).Value
            if ($hdr -and $liveText -notmatch [regex]::Escape($hdr)) { $add += $b }
        }
        if (-not $add.Count) { Say "ok: $dstToml has every table of the backup" }
        else {
            Say "${prefix}append $($add.Count) missing table(s) to $dstToml (a .bak is kept)"
            if (-not $DryRun) { Copy-Item $dstToml "$dstToml.bak" -Force; [IO.File]::WriteAllText($dstToml, ($liveText.TrimEnd() + "`n`n" + ($add -join '')), $utf8) }
            $restored.Add("~/.codex/config.toml ($($add.Count) table(s) appended)")
        }
        # lines of the backup that the live file lacks or has with another value (model, approval_policy...)
        function Get-TomlLines([string]$t) { $tab = ''; foreach ($l in $t -split "`r?`n") { $l = $l.Trim(); if ($l -match '^\[') { $tab = $l } elseif ($l -and $l -notmatch '^#') { "$tab $l" } } }
        $backupToml = [IO.File]::ReadAllText($toml, $utf8)
        $live = @(Get-TomlLines ($liveText.TrimEnd() + "`n`n" + ($add -join '')))
        $lack = @(Get-TomlLines $backupToml | Where-Object { $live -cnotcontains $_ })
        if (-not $lack.Count) { Clear-Held $dstToml }
        elseif (Hold-Back $dstToml $utf8.GetBytes($backupToml)) { Say "differs, kept: $dstToml ($($lack.Count) line(s) of the backup are not in it)"; $kept.Add("$dstToml ($($lack.Count) line(s) of the backup are not in it, first: $($lack[0].Trim()); $heldHint)") }
    }

    # ---- 9. memory ----
    Step '9. Claude memory'
    $mem = Join-Path $cfg 'backup\memory'; $count = 0; $keys = 0
    if (Test-Path $mem) {
        foreach ($k in Get-ChildItem $mem -Directory) {
            $c = Copy-Missing $k.FullName (Join-Path $hc "projects\$($k.Name)\memory")
            if ($c) { $keys++ }; $count += $c
        }
    }
    Say "$prefix$count memory file(s) in $keys project key(s) missing at home, copied (existing ones are never overwritten)"
    if ($count) { $restored.Add("$count memory file(s)") }
    Say 'note: a memory key encodes the folder path of the project on the OLD machine; it is used only when a project sits in the same folder here.'

    # ---- 10. expansions ----
    Step '10. expansions'
    $list = Join-Path $cfg 'expansions.txt'
    $names = @()
    if (Test-Path $list) {
        $names = @(Get-Content $list | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^#' } | ForEach-Object { if ($_ -eq 'backup') { 'config-backup' } else { $_ } } | Select-Object -Unique)
    }
    if (-not $names) { Say 'no expansions.txt (or it is empty): nothing to enable.' }
    foreach ($name in $names) {
        $a = @{ TargetHome = $TargetHome; ConfigDir = $cfg }
        if ($DryRun) { $a.DryRun = $true }
        $out = & (Join-Path $PSScriptRoot 'expansion.ps1') enable $name @a *>&1 | Out-String
        $code = $LASTEXITCODE
        $lines = @($out -split "`r?`n" | Where-Object { $_.Trim() })
        if ($code -eq 0) {
            Say "ok: $prefix$name enabled ($(($lines | Where-Object { $_ -match '^(settings|Codex hooks|Antigravity hooks)\.json:' }) -join ' '))"
            $restored.Add("expansion $name")
        } else {
            $why = ($lines | Where-Object { $_ -match 'STOP' } | Select-Object -First 1)
            if (-not $why) { $why = $lines | Select-Object -Last 1 }
            # a value the person tuned (it came back with settings.json) is theirs, not a failure
            if ($why -match "already has a different '([^']+)'") {
                $what = $Matches[1]
                $older = if ($what -like 'hooks.*') { " (or an entry of an older playbook: scripts/expansion.ps1 enable $name -Force renews it)" } else { '' }
                Say "ok: ${name}: your own value of $what stays$older"; $kept.Add("expansion ${name}: your own value of $what stays$older"); continue
            }
            Say "FAIL  expansion ${name}: $why"
            $failures.Add("expansion $name : $why")
        }
    }

    # ---- 11. push lock ----
    Step '11. push lock'
    if ($names -contains 'config-backup') {
        $lockSrc = Join-Path $repo 'expansions\config-backup\pre-push'
        $lockText = ([IO.File]::ReadAllText($lockSrc)) -replace "`r", ''
        $hp = (git -C $cfg rev-parse --path-format=absolute --git-path hooks/pre-push) -join ''
        if ($hp -ne ("$cfg/.git/hooks/pre-push" -replace '\\', '/')) {
            $failures.Add("push lock not installed: unusual hooks path $hp (check core.hooksPath); run expansions/config-backup/make-private-repo.ps1")
            Say "FAIL  unusual hooks path $hp"
        } elseif ((Test-Path -LiteralPath $hp) -and (([IO.File]::ReadAllText($hp) -replace "`r", '') -ne $lockText)) {
            $failures.Add("push lock not installed: a different pre-push hook exists at $hp; review it, remove it, rerun")
            Say "FAIL  a different pre-push hook exists at $hp"
        } elseif ((Test-Path -LiteralPath $hp) -and -not ([IO.File]::ReadAllBytes($hp) -contains 13)) { Say 'ok: push lock already installed' }
        else {
            Say "${prefix}install the push lock into $hp"
            if (-not $DryRun) { New-Item -ItemType Directory -Force (Split-Path $hp) | Out-Null; [IO.File]::WriteAllText($hp, $lockText, $utf8) }
            $restored.Add('push lock')
        }
    } else { Say 'config-backup is not enabled: no push lock needed.' }

    # ---- 11b. the weekly report's scheduled task (Windows, real home only) ----
    if ($names -contains 'weekly-report') {
        Step '11b. weekly report task'
        $isRealHome = (Get-FullPath $TargetHome) -ieq (Get-FullPath $HOME)
        if (-not $IsWindows -or -not $isRealHome) { Say 'skip: only on Windows and for your real home folder' }
        elseif (Get-ScheduledTask -TaskName 'agent-playbook weekly report' -ErrorAction SilentlyContinue) { Say 'ok: task registered' }
        else {
            $a = @{}; if ($DryRun) { $a.DryRun = $true }
            # register.ps1 returns without an exit code: judge it by exceptions, never by $LASTEXITCODE
            try {
                $out = & (Join-Path $repo 'expansions\weekly-report\register.ps1') @a *>&1 | Out-String
                ($out -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { "  $_" }) | ForEach-Object { Say $_ }
                $restored.Add('weekly report task')
            } catch { Say "FAIL  weekly report task: $($_.Exception.Message)"; $failures.Add("weekly report task: $($_.Exception.Message)") }
        }
    }

    # ---- 11c. your own steps: <config>/my/restore.extra.ps1 ----
    # Everything personal that a restore should bring back and the playbook cannot know about: your
    # tools, plugin marketplaces, MCP servers, skill repositories, environment variables. It gets
    # -ConfigDir, -TargetHome, -PlaybookDir and -DryRun, and runs last, in its own pwsh.
    $extra = Join-Path $cfg 'my\restore.extra.ps1'
    if (Test-Path $extra) {
        Step '11c. your own steps (my/restore.extra.ps1)'
        $xa = @('-NoProfile', '-File', $extra, '-ConfigDir', $cfg, '-TargetHome', $TargetHome, '-PlaybookDir', $repoFull)
        # A dry run must change nothing: run the file only when it declares -DryRun itself.
        $declaresDryRun = [IO.File]::ReadAllText($extra) -match '(?i)\[switch\]\s*\$DryRun'
        if ($DryRun -and -not $declaresDryRun) { Say "would run $extra (it has no [switch]`$DryRun parameter, so a dry run does not start it)" }
        else {
            if ($DryRun) { $xa += '-DryRun' }
            & pwsh @xa 2>&1 | ForEach-Object { Say "  $_" }
            if ($LASTEXITCODE -ne 0) { $failures.Add("my/restore.extra.ps1 exited $LASTEXITCODE (see its output above)") } else { $restored.Add('your own steps (my/restore.extra.ps1)') }
        }
    }
}
catch {
    Say "FAIL  unexpected error: $($_.Exception.Message)"
    $failures.Add("unexpected error: $($_.Exception.Message)")
    $script:aborted = $true
}

# What the backup never had, and what would fail quietly on this machine.
if (-not $script:aborted) {
    if (-not ((git -C $cfg config user.email) -join '') -or -not ((git -C $cfg config user.name) -join '')) { $byHand.Add('git has no name and email here yet (your own commits need them; the backup has a stand-in): git config --global user.name "..." and user.email "..."') }
    $sFile = Join-Path $TargetHome '.claude\settings.json'
    if (Test-Path $sFile) {
        $sText = [IO.File]::ReadAllText($sFile, $utf8) -replace '\\\\', '/'
        $homeFwd = [regex]::Escape(($TargetHome -replace '\\', '/'))
        $lost = @([regex]::Matches($sText, "(?i)(?:$homeFwd|~|\`$HOME)/(\.claude/[^`"'\s\\]+\.(?:ps1|js|mjs|cjs|sh|py|cmd|bat))") | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique | Where-Object { -not (Test-Path -LiteralPath (Join-Path $TargetHome $_)) })
        if ($lost) { $byHand.Add("settings.json runs scripts that are not here: ~/$($lost -join ', ~/')") }
    }
    $ns = Join-Path $cfg 'backup\not-saved.md'
    $nsLines = if (Test-Path $ns) { @(Get-Content $ns | Where-Object { $_ -like '- *' } | ForEach-Object { $_.Substring(2) }) } else { @('this backup was made by an older version: it holds settings, agents and memory only. Copy your own skills, commands and hook scripts by hand') }
}

# ---- 12. report ----
Step '12. report'
if ($DryRun) { Say 'Dry run: nothing was changed.' }
Say "Config folder: $cfg"
if ($restored.Count) { Say 'Restored / checked:'; $restored | ForEach-Object { Say "  - $_" } }
if ($kept.Count) { Say 'Differs, kept as it was:'; $kept | ForEach-Object { Say "  - $_" } }
if ($byHand.Count) { Say 'For you to merge:'; $byHand | ForEach-Object { Say "  - $_" } }
if ($nsLines) { Say 'Not in the backup, so not restored:'; $nsLines | ForEach-Object { Say "  - $_" } }
if ($failures.Count) { Say 'FAILURES:'; $failures | ForEach-Object { Say "  - $_" } }
Say 'Still by hand: sign in to Claude Code, Codex and gh; turn Remote Control on per folder in the Claude app; copy your .env files and project secrets; reconnect connectors / MCP servers that need a login.'
if ($failures.Count) { Finish 1 }
if (-not $DryRun) { Say 'Restore finished.' }
Finish 0
