# The person's own files must survive the playbook: their old rules after an install with -Force, the
# good backup after a restore that kept a file, their own skills and scripts on a new machine, and a
# backup that works on an ordinary PC (no git identity, Cyrillic folders, long paths) or says it does not.
# Throwaway folders only: never the real home, config folder or GitHub.
# Windows only. Run by CI and by hand: pwsh -File tests/own-files.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$backup = Join-Path $repo 'expansions\config-backup\backup.ps1'
$restore = Join-Path $repo 'scripts\restore.ps1'
$prePush = Join-Path $repo 'expansions\config-backup\pre-push'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-of-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$utf8 = [Text.UTF8Encoding]::new($false)
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Put([string]$p, [string]$t) { New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [IO.File]::WriteAllText($p, $t, $utf8) }
function Txt([string]$p) { if (Test-Path -LiteralPath $p) { [IO.File]::ReadAllText($p, $utf8) } else { '' } }
function Head([string]$dir) { (git -C $dir rev-parse HEAD 2>$null) -join '' }
# Runs a script in a child pwsh; the exit code comes back, the output is in $script:out.
function Run([string]$file, [string[]]$a) { $script:out = (pwsh -NoProfile -NonInteractive -File $file @a 2>&1 | Out-String); $LASTEXITCODE }
# The same under the old Russian console code page, as on an ordinary Russian Windows.
function Run-866([string]$file, [string[]]$a) {
    $cmd = Join-Path $root 'run866.cmd'
    [IO.File]::WriteAllText($cmd, "@chcp 65001 >nul`r`n@set A=$($a -join ' ')`r`n@chcp 866 >nul`r`n@pwsh -NoProfile -NonInteractive -File `"$file`" %A%`r`n", $utf8)
    $script:out = (cmd /d /c $cmd 2>&1 | Out-String); $LASTEXITCODE
}
# A config repository with the push lock and a local bare origin, and a filled-in setup.md.
function New-Config([string]$cfg, [string]$h, [string]$workFolder = '', [string]$starterFolder = '') {
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfg -TargetHome $h | Out-Null
    $s = Join-Path $cfg 'my\setup.md'; $t = Txt $s
    if ($workFolder) { $t = $t -replace '(?m)^(- \*\*Work folder\*\*).*$', "`$1: ``$workFolder``." -replace '(?m)^(- \*\*Starter folder\*\*).*$', "`$1: ``$starterFolder``." }
    Put $s ($t -replace '<FILL:[^>]*>', 'test')
    $bare = "$cfg-origin.git"
    git init -q --bare $bare; git -C $cfg init -q; git -C $cfg remote add origin $bare
    git -C $cfg config agentplaybook.allowLocalRemote true
    Put (Join-Path $cfg '.git\hooks\pre-push') ((Txt $prePush) -replace "`r", '')
    $bare
}

# An almost empty git config: no name, no email, no core.longpaths, whatever this machine has.
$saved = $env:GIT_CONFIG_GLOBAL, $env:GIT_CONFIG_NOSYSTEM, $env:USERPROFILE
New-Item -ItemType Directory -Force $root | Out-Null
Put (Join-Path $root 'gitconfig') "[init]`n`tdefaultBranch = main`n"
$env:GIT_CONFIG_GLOBAL = Join-Path $root 'gitconfig'; $env:GIT_CONFIG_NOSYSTEM = '1'
try {
    # ---- 1. rules the person already had ----
    $h1 = Join-Path $root 'h1'; $c1 = Join-Path $root 'c1'
    Put (Join-Path $h1 '.claude\CLAUDE.md') 'MY TWO YEARS OF RULES'
    Put (Join-Path $h1 '.codex\AGENTS.md') 'MY CODEX RULES'
    Put (Join-Path $h1 '.claude\agents\advisor.md') 'MY OWN ADVISOR'
    $null = New-Config $c1 $h1
    $install = Join-Path $repo 'scripts\install.ps1'; $deploy = Join-Path $repo 'scripts\deploy-instructions.ps1'
    $c = Run $install @('-ConfigDir', $c1, '-TargetHome', $h1)
    Check ($c -ne 0 -and (Txt (Join-Path $h1 '.claude\CLAUDE.md')) -eq 'MY TWO YEARS OF RULES' -and $out -match 'my/rules\.md') 'own CLAUDE.md: the install stops and says where the rules belong'
    $c = Run $install @('-ConfigDir', $c1, '-TargetHome', $h1, '-Force')
    Check ($c -eq 0 -and $out -match 'before-playbook') '-Force installs and names the kept originals'
    foreach ($i in 1..2) { Add-Content (Join-Path $c1 'my\rules.md') "- rule $i"; $null = Run $deploy @('-ConfigDir', $c1, '-TargetHome', $h1) }
    $left = @(Get-ChildItem $h1 -Recurse -File -Force | ForEach-Object { Txt $_.FullName })
    Check (($left -contains 'MY TWO YEARS OF RULES') -and ($left -contains 'MY CODEX RULES') -and ($left -contains 'MY OWN ADVISOR')) 'after two more deploys the original rules and agent still exist'
    Check (@(Get-ChildItem $h1 -Recurse -Filter '*.before-playbook-*' -Force).Count -eq 3) 'ordinary deploys of our own text make no more kept copies'

    # ---- 2. machine A: own skills, scripts and nested memory; no git identity ----
    $hA = Join-Path $root 'hA'; $cA = Join-Path $root 'cA'
    $bareA = New-Config $cA $hA "$hA\work" 'Q:\none\new-project'
    Put (Join-Path $cA 'fast-check-allow.txt') "$hA\code\app`n"
    Put (Join-Path $cA 'expansions.txt') "ecc`nconfig-backup`n"
    Put (Join-Path $hA '.claude\settings.json') (@{ permissions = @{ deny = @('Read(secret)') }; env = @{ ECC_HOOK_PROFILE = 'minimal' }; statusLine = @{ type = 'command'; command = "node `"$($hA -replace '\\', '/')/.claude/line.js`"" }; hooks = @{ PreToolUse = @(@{ hooks = @(@{ type = 'command'; command = 'node ~/.claude/gone.js' }) }) } } | ConvertTo-Json -Depth 9)
    Put (Join-Path $hA '.claude\line.js') 'LINE'
    Put (Join-Path $hA '.claude\skills\invoice\SKILL.md') 'INVOICE'
    Put (Join-Path $hA '.claude\skills\leaky\SKILL.md') ('token ghp_' + ('a1B2' * 9))
    Put (Join-Path $hA '.claude\skills\synced\app\SKILL.md') 'from the app'
    Put (Join-Path $hA '.claude\commands\ship.md') 'SHIP'
    Put (Join-Path $hA '.agents\skills\codex-own\SKILL.md') 'CODEX-OWN'
    Put (Join-Path $hA '.claude\projects\p1\memory\topics\deep.md') 'DEEP NOTE'
    Put (Join-Path $hA '.claude\projects\p1\memory\MEMORY.md') 'GOOD INDEX'
    Put (Join-Path $hA ".claude\projects\$('k' * 190)\memory\a-note-with-a-rather-long-name-of-its-own.md") 'LONG PATH NOTE'
    Put (Join-Path $hA '.codex\config.toml') "model = `"big`"`napproval_policy = `"on-request`"`n[features]`nfast = true`n"
    $null = Run $install @('-ConfigDir', $cA, '-TargetHome', $hA)
    $c = Run $backup @('-ConfigDir', $cA, '-TargetHome', $hA)
    Check ($c -eq 0 -and (Head $cA) -and (Head $cA) -eq (Head $bareA)) "no git name and email, a 190-letter memory folder: the backup commits and pushes (exit $c) $(if ($c) { $out })"
    $files = @(git -C $cA -c core.quotepath=off ls-tree -r --name-only HEAD)
    Check (@('backup/claude/skills/invoice/SKILL.md', 'backup/claude/commands/ship.md', 'backup/agents/skills/codex-own/SKILL.md', 'backup/claude/scripts/line.js', 'backup/memory/p1/topics/deep.md' | Where-Object { $files -notcontains $_ }).Count -eq 0) 'own skills, commands, scripts and nested notes are in the backup'
    Check (@($files | Where-Object { $_ -like 'backup/memory/kkk*' }).Count -eq 1) 'the note with a path over 260 characters is in the backup'
    Check (-not ($files -match 'leaky|synced|project-handoff')) 'a skill with a token, the app''s skills and the playbook''s own skill are not'
    Check ((Txt (Join-Path $cA 'backup\not-saved.md')) -match 'leaky.*key or password') 'not-saved.md names the skill that was left out'

    # ---- 3. a new machine that already has a small settings.json ----
    $hB = Join-Path $root 'hB'; $cB = Join-Path $root 'cB'
    Put (Join-Path $hB '.claude\settings.json') '{"theme":"tiny"}'
    Put (Join-Path $hB '.claude\projects\p1\memory\MEMORY.md') 'TINY INDEX'
    Put (Join-Path $hB '.codex\config.toml') "model = `"small`"`n"
    # the child process sees this folder as its real home, so the real-home branches run too
    $env:USERPROFILE = $hB
    $c = Run $restore @('-From', $bareA, '-ConfigDir', $cB)
    Check ($c -eq 0) "restore with a starter folder on a missing drive finishes (exit $c) $(if ($c) { $out })"
    Check ($out -match 'Q:\\none\\new-project cannot be made here' -and $out -match [regex]::Escape("$hB\work")) 'the report names the starter folder that cannot be made and the folders to create'
    Check ($out -match 'git has no name and email' -and $out -match '(?s)Not in the backup.*leaky') 'the report names the missing git identity and what was not saved'
    Check ((Txt (Join-Path $hB '.claude\skills\invoice\SKILL.md')) -eq 'INVOICE' -and (Txt (Join-Path $hB '.claude\commands\ship.md')) -eq 'SHIP' -and (Txt (Join-Path $hB '.agents\skills\codex-own\SKILL.md')) -eq 'CODEX-OWN' -and (Txt (Join-Path $hB '.claude\line.js')) -eq 'LINE' -and (Txt (Join-Path $hB '.claude\projects\p1\memory\topics\deep.md')) -eq 'DEEP NOTE') 'own skills, commands, scripts and nested notes are back'
    $md = Txt (Join-Path $hB '.claude\CLAUDE.md')
    Check ($md.Contains("$hB\work") -and -not $md.Contains($hA) -and (Txt (Join-Path $cB 'fast-check-allow.txt')).Contains("$hB\code\app")) 'the new rules and the allow-list name this machine''s folders, not the old ones'
    git -C $cB config agentplaybook.allowLocalRemote true
    $sB = Join-Path $hB '.claude\settings.json'
    Check ((Txt $sB) -match 'tiny' -and (Txt "$sB.from-backup") -match 'Read\(secret\)') 'the small settings.json stays, the good one is next to it'
    # what the Stop hook does right after the restore
    $c = Run $backup @('-ConfigDir', $cB)
    $note = $out
    $c2 = Run $backup @('-ConfigDir', $cB, '-Force')
    Check ($c -eq 0 -and $c2 -eq 0 -and (Txt (Join-Path $cB 'backup\claude\settings.json')) -match 'Read\(secret\)' -and (Txt (Join-Path $cB 'backup\memory\p1\MEMORY.md')) -eq 'GOOD INDEX' -and (Txt (Join-Path $cB 'backup\codex\config.filtered.toml')) -match 'model = "big"') "two backups later the good settings, note and Codex config are still in the backup (exit $c, $c2) $(if ($c) { $note })"
    Check (((git -C $bareA show HEAD:backup/claude/settings.json) -join '') -match 'Read\(secret\)') '...and on the origin'
    Check ($note -match '"systemMessage".*from-backup' -and $out -notmatch 'systemMessage') 'Claude is told about the held files, once'
    $c = Run $restore @('-ConfigDir', $cB, '-Force')
    Check ($c -eq 0 -and (Txt $sB) -match 'Read\(secret\)' -and -not (Test-Path "$sB.from-backup") -and @(Get-ChildItem (Split-Path $sB) -Filter 'settings.json.before-playbook-*' | Where-Object { (Txt $_.FullName) -match 'tiny' }).Count -ge 1) "-Force then takes the good settings and keeps the small file (exit $c) $(if ($c) { $out })"
    Check ($out -match 'your own value of env\.ECC_HOOK_PROFILE' -and (Txt $sB) -match '"minimal"') 'a tuned expansion value is kept and is not called a failure'
    Check ($out -match 'scripts that are not here: ~/\.claude/gone\.js' -and $out -notmatch 'not here: .*line\.js') 'the report names a hook script that settings.json runs but nobody saved'
    # the person merges by hand: the held file goes, the machine's version is saved from then on
    $mB = Join-Path $hB '.claude\projects\p1\memory\MEMORY.md'
    Put $mB 'MERGED INDEX'; Remove-Item "$mB.from-backup"
    $c = Run $backup @('-ConfigDir', $cB)
    Check ($c -eq 0 -and (Txt (Join-Path $cB 'backup\memory\p1\MEMORY.md')) -eq 'MERGED INDEX') 'once .from-backup is gone, the merged note is backed up'
    $env:USERPROFILE = $saved[2]

    # ---- 3b. Windows reinstalled, the config folder survived with its .last-sync ----
    $hR = Join-Path $root 'hR'; Put (Join-Path $hR '.claude\settings.json') '{"theme":"tiny"}'
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cB -TargetHome $hR | Out-Null
    $goodB = Head $cB
    $c = Run $backup @('-ConfigDir', $cB, '-TargetHome', $hR, '-Force')
    Check ($c -eq 1 -and (Head $cB) -eq $goodB -and (Txt (Join-Path $cB 'backup\claude\settings.json')) -match 'Read\(secret\)' -and (Test-Path (Join-Path $cB 'backup\claude\skills\invoice\SKILL.md')) -and $out -match 'restore\.ps1') "a home that never took part in this backup cannot overwrite it (exit $c)"
    [IO.File]::WriteAllBytes((Join-Path $cB 'my\projects.md'), [Text.Encoding]::Latin1.GetBytes("caf" + [char]0xE9 + " $hB\code"))
    $legacy = (Get-FileHash (Join-Path $cB 'my\projects.md')).Hash
    Put (Join-Path $hR 'dev\new-project') 'A FILE'   # in the place of the starter folder
    $c = Run $restore @('-ConfigDir', $cB, '-TargetHome', $hR)
    $sR = Join-Path $hR '.claude\settings.json'
    Check ($c -eq 0 -and (Txt $sR) -match 'tiny' -and (Txt "$sR.from-backup") -match 'Read\(secret\)') "...and its restore holds the good version, although .last-sync exists (exit $c) $(if ($c) { $out })"
    Check ((Get-FileHash (Join-Path $cB 'my\projects.md')).Hash -eq $legacy -and $out -match 'not saved as UTF-8') 'a file that is not UTF-8 is left exactly as it is, and named'
    Check ($out -match '(?s)For you to merge.*new-project cannot be made here' -and (Txt (Join-Path $hR 'dev\new-project')) -eq 'A FILE') 'a file in the place of the starter folder stays and is a note in the report'
    Remove-Item $sR   # the person deletes the small file first and renames later
    $c = Run $backup @('-ConfigDir', $cB, '-TargetHome', $hR, '-NoPush')
    Check ($c -eq 0 -and (Txt (Join-Path $cB 'backup\claude\settings.json')) -match 'Read\(secret\)') "a held file that was deleted at home stays in the backup (exit $c) $(if ($c) { $out })"

    # ---- 4. Cyrillic folders under the old code page ----
    $hC = Join-Path $root 'Влад'; $cC = Join-Path $root 'настройки'
    $bareC = New-Config $cC $hC
    Put (Join-Path $hC '.claude\settings.json') '{"theme":"dark"}'
    $c = Run-866 $backup @('-ConfigDir', $cC, '-TargetHome', $hC)
    Check ($c -eq 0 -and (Head $cC) -and (Head $cC) -eq (Head $bareC)) "Cyrillic home and config folder: the backup works (exit $c) $(if ($c) { $out })"
    $hD = Join-Path $root 'Новый'; $cD = Join-Path $root 'копия'
    $before = @(Get-ChildItem $root).Count
    Put (Join-Path $cC 'expansions.txt') "config-backup`n"; $null = Run $backup @('-ConfigDir', $cC, '-TargetHome', $hC, '-Force')
    $c = Run-866 $restore @('-From', $bareC, '-ConfigDir', $cD, '-TargetHome', $hD)
    Check ($c -eq 0 -and (Test-Path (Join-Path $cD '.git\hooks\pre-push')) -and @(Get-ChildItem $root).Count -eq $before + 2) "Cyrillic folders: the restore installs the push lock and makes no garbled folder (exit $c) $(if ($c) { $out })"

    # fast-check in a project with a Cyrillic name: a failing check must reach the agent (exit 2)
    $proj = Join-Path $root 'Курсовая'; Put (Join-Path $proj 'scripts\check.ps1') "'BROKEN-MARK'; exit 1"
    git init -q $proj; git -C $proj add -A; git -C $proj -c user.name=t -c user.email=t@example.invalid commit -q -m init
    Put (Join-Path $cC 'fast-check-allow.txt') "$proj`n"
    Put (Join-Path $root 'in.json') (@{ session_id = 's'; cwd = $proj; stop_hook_active = $false } | ConvertTo-Json -Compress)
    Put (Join-Path $root 'fc.cmd') "@chcp 866 >nul`r`n@pwsh -NoProfile -NonInteractive -File `"$(Join-Path $repo 'expansions\fast-check\stop-check.ps1')`" < `"$(Join-Path $root 'in.json')`"`r`n"
    $env:AGENT_PLAYBOOK_TEST_HOME = $hC
    try { $out = (cmd /d /c (Join-Path $root 'fc.cmd') 2>&1 | Out-String); $c = $LASTEXITCODE } finally { Remove-Item Env:AGENT_PLAYBOOK_TEST_HOME }
    Check ($c -eq 2 -and $out -match 'BROKEN-MARK') "fast-check runs in a project folder with a Cyrillic name (exit $c)"

    # ---- 5. a backup that cannot work says so ----
    $hE = Join-Path $root 'hE'; $plain = Join-Path $root 'plain'; New-Item -ItemType Directory -Force (Join-Path $plain 'my') | Out-Null
    $c = Run $backup @('-ConfigDir', $plain, '-TargetHome', $hE); $first = $out
    $c2 = Run $backup @('-ConfigDir', $plain, '-TargetHome', $hE)
    Check ($c -eq 1 -and $c2 -eq 1 -and (Test-Path (Join-Path $hE '.agent-playbook\backup-failed')) -and $first -match '"systemMessage".*NOT running' -and $out -notmatch 'systemMessage') 'a refused backup leaves a marker and tells Claude once'
    $line = @($first -split "`r?`n" | Where-Object { $_.StartsWith('{') })
    Check ($line.Count -eq 1 -and ($line[0] | ConvertFrom-Json).systemMessage) 'the message is one line of valid JSON'
    # an unfinished merge is never committed (-NoPush: machine B has pushed to this origin meanwhile)
    $good = Head $cA
    Put (Join-Path $cA '.git\MERGE_HEAD') "$good`n"; Add-Content (Join-Path $cA 'my\rules.md') "<<<<<<< HEAD"
    $c = Run $backup @('-ConfigDir', $cA, '-TargetHome', $hA, '-NoPush')
    Check ($c -eq 1 -and (Head $cA) -eq $good -and (Txt (Join-Path $cA '.sync-failed')) -match 'merge or rebase') 'an unfinished merge stops the backup, nothing is committed'
    Remove-Item (Join-Path $cA '.git\MERGE_HEAD')
    # removing one skill with many files is not a mass deletion
    1..20 | ForEach-Object { Put (Join-Path $hA ".claude\skills\big\f$_.md") "$_" }
    $c = Run $backup @('-ConfigDir', $cA, '-TargetHome', $hA, '-NoPush'); Remove-Item -Recurse -Force (Join-Path $hA '.claude\skills\big')
    $c2 = Run $backup @('-ConfigDir', $cA, '-TargetHome', $hA, '-NoPush', '-Force')
    Check ($c -eq 0 -and $c2 -eq 0 -and -not (Test-Path (Join-Path $cA 'backup\claude\skills\big')) -and (Test-Path (Join-Path $cA 'backup\claude\skills\invoice\SKILL.md'))) "a removed skill leaves the backup without tripping the delete guard (exit $c, $c2)"
    # a saved skill that gains a token keeps its earlier copy
    Put (Join-Path $hA '.claude\skills\invoice\SKILL.md') ('INVOICE ghp_' + ('a1B2' * 9))
    $c = Run $backup @('-ConfigDir', $cA, '-TargetHome', $hA, '-NoPush', '-Force')
    Check ($c -eq 0 -and (Txt (Join-Path $cA 'backup\claude\skills\invoice\SKILL.md')) -eq 'INVOICE') 'a skill that gains a token keeps its earlier saved copy'
} finally {
    $env:GIT_CONFIG_GLOBAL, $env:GIT_CONFIG_NOSYSTEM, $env:USERPROFILE = $saved
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
