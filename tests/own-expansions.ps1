# Checks the user's own expansions in <config>\my\expansions: the same form and the same commands as the playbook's,
# switched on and off without a trace, in place of a playbook one of the same name, and after the config folder moved.
# Everything happens in throwaway folders. Run by CI and by hand: pwsh -File tests/own-expansions.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-own-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Put([string]$file, [string]$text) { New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null; [IO.File]::WriteAllText($file, $text) }
function Txt([string]$file) { if (Test-Path -LiteralPath $file) { [IO.File]::ReadAllText($file) } else { '' } }
function Read-It([string]$file) { [IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable }
function Canon([string]$file) { ConvertTo-Json -InputObject (Read-It $file) -Depth 50 -Compress }
function Exp([string]$action, [string]$name) { $script:out = & (Join-Path $repo 'scripts\expansion.ps1') -Action $action -Name $name -TargetHome $h *>&1 | Out-String; $script:code = $LASTEXITCODE }
function Install { $script:out = & (Join-Path $repo 'scripts\install.ps1') -TargetHome $h *>&1 | Out-String; $script:code = $LASTEXITCODE }

try {
    $h = Join-Path $root 'home'; $cfg = Join-Path $root 'my config'; $s = Join-Path $h '.claude\settings.json'
    Put $s '{ "theme": "dark", "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] } ] } }'
    New-Item -ItemType Directory -Force (Join-Path $h '.codex') | Out-Null
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfg -TargetHome $h | Out-Null
    Put (Join-Path $cfg 'my\setup.md') ((Txt (Join-Path $cfg 'my\setup.md')) -replace '<FILL:[^>]*>', 'test')
    $before = Canon $s

    $mine = Join-Path $cfg 'my\expansions\drive-link'
    Put "$mine\README.md" "# Drive link: my map on the phone`n`n**Gives you:** the map in a synced folder"
    Put "$mine\copy.ps1" "'copied'"
    Put "$mine\settings.json" '{ "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "pwsh -NoProfile -File \"<EXPANSION>/copy.ps1\"", "timeout": 20 } ] } ] }, "permissions": { "ask": ["Bash(rclone delete *)"] } }'
    Put "$mine\codex-hooks.json" '{ "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "pwsh -NoProfile -File \"<EXPANSION>/copy.ps1\"" } ] } ] } }'
    Put "$mine\rules.md" "## Drive link`n`n- OWN-EXPANSION-RULE"
    Put "$mine\rules.codex.md" '- OWN-CODEX-RULE'
    Put "$mine\skills\drive-push\SKILL.md" "---`nname: drive-push`ndescription: x`n---`nRun <EXPANSION>/copy.ps1"
    New-Item -ItemType Directory -Force (Join-Path $cfg 'my\expansions\bare') | Out-Null

    Exp list
    Check ($code -eq 0 -and $out -match '\[off\] drive-link\s+\(yours\) Drive link' -and $out -match 'Gives you: the map' -and $out -match '\[off\] bare' -and $out -match '\[off\] guard') 'list shows own expansions next to the playbook''s, also one without a README'
    foreach ($bad in 'backup', 'core', 'my_link') { Put (Join-Path $cfg "my\expansions\$bad\README.md") '# x' }
    Exp list; $named = ([regex]::Matches($out, 'this name cannot be used')).Count
    Exp enable backup; $a = $code; Exp enable core; $b = $code; Exp enable my_link
    Check ($named -eq 3 -and $a -and $b -and $code -and (Canon $s) -eq $before -and -not (Test-Path (Join-Path $cfg 'expansions.txt'))) 'a name that means something else is refused, and nothing else is switched on instead'
    foreach ($bad in 'backup', 'core', 'my_link') { Remove-Item (Join-Path $cfg "my\expansions\$bad") -Recurse }

    Exp enable drive-link; Install
    $fwd = $mine.Replace('\', '/'); $j = Read-It $s
    Check ($code -eq 0 -and $out -cmatch 'RESULT: complete' -and $j.hooks.Stop[1].hooks[0].command -eq "pwsh -NoProfile -File `"$fwd/copy.ps1`"" -and $j.permissions.ask -contains 'Bash(rclone delete *)' -and (Txt (Join-Path $h '.codex\hooks.json')).Contains("$fwd/copy.ps1")) 'on: its hook and its rule are in the settings, in Codex too'
    $claude = Txt (Join-Path $h '.claude\CLAUDE.md'); $codex = Txt (Join-Path $h '.codex\AGENTS.md')
    Check ($claude -match 'OWN-EXPANSION-RULE' -and $claude -notmatch 'OWN-CODEX-RULE' -and $codex -match 'OWN-EXPANSION-RULE' -and $codex -match 'OWN-CODEX-RULE') 'its rules reach the agents they are for'
    Check ((Txt (Join-Path $h '.claude\skills\drive-push\SKILL.md')) -match [regex]::Escape("Run $fwd/copy.ps1") -and (Test-Path (Join-Path $h '.agents\skills\drive-push\SKILL.md'))) 'its command is installed'
    $pre = & (Join-Path $repo 'scripts\preflight.ps1') -TargetHome $h -NoGitHub *>&1 | Out-String
    Check ($pre -match 'STAYS\s+0 of the user') 'preflight knows its command'
    $once = Canon $s; Install
    Check ((Canon $s) -eq $once -and $out -match 'settings\.json: nothing to change') 'a second install changes nothing'
    Put "$mine\settings.json" (Txt "$mine\settings.json").Replace('20', '30'); Install
    Check ((Read-It $s).hooks.Stop[1].hooks[0].timeout -eq 30) 'a change in it arrives with the next install'

    # the config folder moves: a restore on a computer with another user name does the same
    $new = Join-Path $root 'elsewhere\agent-config'; New-Item -ItemType Directory -Force (Split-Path $new) | Out-Null; Move-Item -LiteralPath $cfg $new
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $new -TargetHome $h -Force | Out-Null
    Install; $cfg = $new; $fwd = (Join-Path $new 'my\expansions\drive-link').Replace('\', '/')
    Check ($code -eq 0 -and (Read-It $s).hooks.Stop.Count -eq 2 -and (Read-It $s).hooks.Stop[1].hooks[0].command.Contains("$fwd/")) 'the config folder moved: the hook follows and is not doubled'

    Exp disable drive-link; Install
    Check ((Canon $s) -eq $before -and (Read-It (Join-Path $h '.codex\hooks.json')).Count -eq 0 -and (Txt (Join-Path $h '.claude\CLAUDE.md')) -notmatch 'OWN-EXPANSION' -and -not (Test-Path (Join-Path $h '.claude\skills\drive-push\SKILL.md'))) 'off: nothing of it is left'

    # an own one with the name of a playbook one
    Exp enable statusline; $theirs = Canon $s
    Put (Join-Path $cfg 'my\expansions\statusline\settings.json') '{ "statusLine": { "type": "command", "command": "node \"<EXPANSION>/mine.js\"" } }'
    Put (Join-Path $cfg 'my\expansions\statusline\mine.js') '1'
    Exp list; $listed = $out -match '\[on\]\s+statusline\s+\(yours, in place of the one in the playbook\)' -and ([regex]::Matches($out, '(?m)^\[\S+\s+statusline\s')).Count -eq 1
    Exp sync
    Check ($listed -and (Read-It $s).statusLine.command -match 'my/expansions/statusline/mine\.js') 'an own expansion takes the place of the playbook''s of the same name'
    Remove-Item -LiteralPath (Join-Path $cfg 'my\expansions\statusline') -Recurse; Exp sync
    Check ((Canon $s) -eq $theirs) 'and when it is deleted, the playbook''s is back'
    Exp disable statusline

    Exp enable drive-link; Remove-Item -LiteralPath (Join-Path $cfg 'my\expansions\drive-link') -Recurse
    Exp disable drive-link
    Check ($code -eq 0 -and (Canon $s) -eq $before) 'its folder was deleted while it was on: disable still cleans up'
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "`n$($failures.Count) FAILED"; exit 1 }
"`nall ok"
exit 0
