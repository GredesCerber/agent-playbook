# Checks scripts/doctor.ps1 in a throwaway home: it says "all well" when it is, finds what is broken, tells the user's own
# hooks from the playbook's, asks an add-on's own check, and never changes a file.
# Run by CI and by hand: pwsh -File tests/doctor.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-doc-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what); $script:out } }
function Put([string]$file, [string]$text) { New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null; [IO.File]::WriteAllText($file, $text) }
function Run([string]$script, [hashtable]$p) { $script:out = & (Join-Path $repo "scripts\$script.ps1") @p *>&1 | Out-String; $script:code = $LASTEXITCODE }
function Doctor { Run doctor @{ TargetHome = $h } }
function Edit([string]$file, [scriptblock]$change) { $j = [IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable; $null = & $change $j; [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $j -Depth 50)) }
function Snap { @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | Sort-Object FullName | ForEach-Object { "$($_.FullName) $((Get-FileHash -LiteralPath $_.FullName).Hash)" }) -join "`n" }

try {
    $h = Join-Path $root 'my home'; $cfg = Join-Path $h 'agent-config';   # inside the home folder, as on a real computer
    $s = Join-Path $h '.claude\settings.json'
    New-Item -ItemType Directory -Force (Join-Path $h '.codex') | Out-Null
    Doctor
    Check ($code -eq 1 -and $out -match 'RESULT: the playbook is not set up here') 'nothing installed: it says so'

    Run init-config @{ ConfigDir = $cfg; TargetHome = $h }
    Put (Join-Path $cfg 'my\setup.md') ([IO.File]::ReadAllText((Join-Path $cfg 'my\setup.md')) -replace '<FILL:[^>]*>', 'test')
    Put $s '{ "theme": "dark" }'
    foreach ($n in 'core', 'statusline', 'guard', 'many-chats') { Run expansion @{ Action = 'enable'; Name = $n; TargetHome = $h } }
    Doctor
    Check ($code -eq 0 -and $out -match 'install\.ps1 has \d+ change\(s\) to bring' -and $out -match 'RESULT: works, \d+ step\(s\) for you') 'before the install: it is left for the user'
    Run install @{ TargetHome = $h }
    $was = Snap; Doctor
    Check ($code -eq 0 -and $out -match 'RESULT: all well' -and $out -cnotmatch 'BROKEN|  YOU |  yours ' -and (Snap) -eq $was) 'after it: all well, and no file changed'

    # the user's own hook, and a dead one
    Put (Join-Path $root 'tools dir\mine.ps1') '1'; $t = (Join-Path $root 'tools dir').Replace('\', '/')
    Edit $s { param($j) $j.hooks = @{ Stop = @(@{ hooks = @(@{ type = 'command'; command = "pwsh -File `"$t/mine.ps1`"" }, @{ type = 'command'; command = 'echo hi' }, @{ type = 'prompt'; prompt = 'x' }) }) } }
    Doctor
    Check ($code -eq 0 -and $out -match 'yours\s+Claude Code: .*mine\.ps1' -and $out -match 'yours\s+Claude Code: echo hi' -and $out -match 'RESULT: all well') 'the user''s own hooks are listed and are no fault'
    Remove-Item -LiteralPath (Join-Path $root 'tools dir\mine.ps1'); Doctor
    Check ($code -eq 1 -and $out -match 'BROKEN\s+Claude Code starts a script that is not there: .*mine\.ps1') 'a hook whose script is gone is broken'

    # ways to write a command: each one healthy with the file there, broken without it
    $d = (Join-Path $h 'x').Replace('\', '/'); $bash = '/' + $d.Substring(0, 1).ToLower() + $d.Substring(2)
    foreach ($case in @{ c = "pwsh -File `"$d/a.ps1`" -Config $d/cfg.json"; f = 'a.ps1' }, @{ c = "bash -c `"node '$d/b.js'`""; f = 'b.js' }, @{ c = "pwsh -Command `"& '$d/two words/c.ps1' -x`""; f = 'two words/c.ps1' },
        @{ c = 'node "$HOME/x/e.mjs"'; f = 'e.mjs' }, @{ c = '%USERPROFILE%\x\g.cmd /q'; f = 'g.cmd' }, @{ c = 'bash "$HOME"/x/m.sh'; f = 'm.sh' }, @{ c = 'python ~/x/h.py'; f = 'h.py' }, @{ c = "bash `"$bash/i.sh`""; f = 'i.sh' }, @{ c = 'node'; a = "$d/k.js"; f = 'k.js' },
        @{ c = "node `"$d/expansions/foo/l [1].js`""; f = 'expansions/foo/l [1].js' }) {
        $one = @{ type = 'command'; command = $case.c }; if ($case.a) { $one.args = @($case.a, '--flag') }
        Edit $s { param($j) $j.hooks = @{ Stop = @(@{ hooks = @($one) }) } }
        Put "$d/$($case.f)" '1'; Put "$d/cfg.json" '{}'; Doctor; $with = $code -eq 0 -and $out -match 'RESULT: all well' -and $out -match 'yours\s+Claude Code'
        Remove-Item -LiteralPath "$d/$($case.f)"; Doctor
        Check ($with -and $code -eq 1 -and $out -match "not there: .*$([regex]::Escape($case.f))") "read right: $($case.c)"
    }
    $p = (Join-Path $root 'plain').Replace('\', '/'); Put "$p/a.ps1" '1'; Put "$p/b.js" '1'
    Edit $s { param($j) $j.hooks = @{ Stop = @(@{ hooks = @(@{ type = 'command'; command = "bash -c `"$p/a.ps1 $p/b.js`"" }) }) } }; Doctor; $with = $code -eq 0
    Remove-Item -LiteralPath "$p/b.js"; Doctor
    Check ($with -and $code -eq 1 -and $out -match 'not there: .*/b\.js') 'two scripts in one pair of quotes are two'
    Edit $s { param($j) $j.hooks = @{ Stop = @(@{ hooks = @(@{ type = 'command'; command = 'cat C:/some/dir --flag x.js' }) }) } }; Doctor
    Check ($code -eq 0) 'a path and a later word are not taken for one script'
    Edit $s { param($j) $j.hooks = @{ Stop = @(@{ hooks = @(@{ type = 'command'; command = 'test -f ~/opt.sh && bash ~/opt.sh || true' }) }) } }; Doctor
    Check ($code -eq 0) 'a command that looks for its file first may do without it'
    Edit $s { param($j) $j.disableAllHooks = $true }; Doctor
    Check ($code -eq 1 -and $out -match 'all hooks are switched off') 'switched-off hooks are named'
    Edit $s { param($j) $j.Remove('hooks'); $j.Remove('disableAllHooks') }
    $path = $env:PATH; $env:PATH = "$env:SystemRoot\System32;$(Split-Path (Get-Command pwsh).Source);$(Split-Path (Get-Command git).Source)"
    try { Doctor } finally { $env:PATH = $path }
    Check ($code -eq 1 -and $out -match 'needs node, which is not on this computer') 'a missing program is named'
    $records = Get-ChildItem (Join-Path $cfg '.deployed') -Recurse -Filter installed.json; $good = [IO.File]::ReadAllText($records.FullName); Put $records.FullName '{ half'; Doctor
    Check ($code -eq 1 -and $out -match 'install\.ps1 -DryRun fails' -and $out -match 'RESULT:') 'a broken record of the install is named'
    Put $records.FullName $good

    # a hook of an add-on that is off
    Edit (Join-Path $h '.codex\hooks.json') { param($j) $j.hooks.Stop = @(@{ hooks = @(@{ type = 'command'; command = "pwsh -File `"$($repo.Replace('\', '/'))/expansions/fast-check/stop-check.ps1`"" }) }) }
    Doctor
    Check ($code -eq 1 -and $out -match "BROKEN\s+Codex starts a script of 'fast-check', which is off") 'a hook left from an add-on that is off is found'
    Run expansion @{ Action = 'disable'; Name = 'fast-check'; TargetHome = $h }; Doctor
    Check ($code -eq 0 -and $out -match 'RESULT: all well') 'and what it says to run puts it right'

    # an add-on of one's own with a check
    $own = Join-Path $cfg 'my\expansions\link'
    Put "$own\README.md" '# Link'; Put "$own\run.ps1" '1'; Put "$own\settings.json" '{ "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "pwsh -File \"<EXPANSION>/run.ps1\"" } ] } ] } }'; Put "$own\check.ps1" "'copies are fine'; 'you: sign in to the drive'; exit 0"
    Run expansion @{ Action = 'enable'; Name = 'link'; TargetHome = $h }; Doctor
    Check ($code -eq 0 -and $out -cnotmatch '  yours ' -and $out -match 'ok\s+link: copies are fine' -and $out -match 'YOU\s+link: sign in to the drive' -and $out -match '1 step\(s\) for you') 'its check is asked, a step for the user is passed on'
    Put "$own\check.ps1" "'the copy is old'; exit 1"; Doctor
    Check ($code -eq 1 -and $out -match 'BROKEN\s+link: the copy is old') 'and a failure counts'
    Put "$own\check.ps1" 'throw "boom"'; Doctor
    Check ($code -eq 1 -and $out -match 'BROKEN\s+link: .*boom' -and $out -match 'RESULT:') 'a check that crashes does not take the doctor with it'
    Remove-Item -LiteralPath $own -Recurse; Doctor
    Check ($code -eq 1 -and $out -match 'link is on, but its folder is gone') 'an add-on whose folder is gone is found'
    Run expansion @{ Action = 'disable'; Name = 'link'; TargetHome = $h }

    Run expansion @{ Action = 'enable'; Name = 'config-backup'; TargetHome = $h }; Put (Join-Path $cfg '.sync-failed') '2027-01-01 push failed'; Doctor
    Check ($code -eq 1 -and $out -match 'config-backup: the last backup failed: 2027-01-01 push failed') 'a failed backup is found'
    Put $s '{ broken'; Doctor
    Check ($code -eq 1 -and $out -match 'BROKEN\s+Claude Code: .*cannot be read' -and $out -match 'RESULT:') 'a broken settings.json is found'
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "`n$($failures.Count) FAILED"; exit 1 }
"`nall ok"
exit 0
