# Checks scripts/expansion.ps1 in a throwaway home: enable/disable merge settings.json without losing
# or changing anything else (dates, unicode, other hooks), are idempotent, respect -DryRun, stop on a
# conflicting key, and expansion rules reach the deployed instructions.
# Run by CI and by hand: pwsh -File tests/expansions.ps1 [-SettingsCopyOf <a real settings.json>]
# -SettingsCopyOf runs the round trip on a COPY of that file (it is only read, never written).
param([string]$SettingsCopyOf)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-exp-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeDir = Join-Path $root 'home'; $cfg = Join-Path $root 'agent-config'
$settings = Join-Path $homeDir '.claude\settings.json'
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Exp([string]$Action, [string]$Name, [switch]$DryRun) {
    $p = @{ Action = $Action; TargetHome = $homeDir }; if ($Name) { $p.Name = $Name }; if ($DryRun) { $p.DryRun = $true }
    $o = & (Join-Path $repo 'scripts\expansion.ps1') @p *>&1 | Out-String; $script:code = $LASTEXITCODE; $o
}
function Canon([string]$file) { ConvertTo-Json -InputObject ([IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable -DateKind String) -Depth 100 -Compress }

try {
    New-Item -ItemType Directory -Force (Split-Path $settings) | Out-Null
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfg -TargetHome $homeDir | Out-Null
    $setup = Join-Path $cfg 'my\setup.md'
    (Get-Content $setup -Raw) -replace '<FILL:[^>]*>', 'test' | Set-Content $setup

    if ($SettingsCopyOf) {
        Copy-Item $SettingsCopyOf $settings
        "round trip on a copy of $SettingsCopyOf"
    } else {
        Set-Content $settings -Encoding utf8 -Value @'
{
  "model": "sonnet",
  "note": "2026-12-21T10:00:00Z",
  "text": "Grüße € 日本 / <tag> & \"quotes\"",
  "permissions": { "allow": ["Read"], "deny": [] },
  "hooks": {
    "Stop": [ { "hooks": [ { "type": "command", "command": "echo mine", "timeout": 5 } ] } ],
    "SessionStart": [ { "matcher": "startup", "hooks": [ { "type": "command", "command": "echo start" } ] } ]
  }
}
'@
    }
    $before = Canon $settings

    $out = Exp enable cleanup-mcp -DryRun
    Check ((Canon $settings) -eq $before -and -not (Test-Path (Join-Path $cfg 'expansions.txt'))) 'enable -DryRun changes nothing'

    $out = Exp enable cleanup-mcp
    $after = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable -DateKind String
    $cmds = @($after.hooks.SessionStart.hooks.command) + @($after.hooks.SessionEnd.hooks.command)
    $ours = @($cmds | Where-Object { $_ -match 'expansions/cleanup-mcp/cleanup-mcp\.ps1' })
    Check ($script:code -eq 0 -and $ours.Count -eq 2) "enable adds the SessionStart and SessionEnd hooks with the real path (exit $script:code, found $($ours.Count) of: $($cmds -join ' | '))"
    Check (-not ($cmds -match '<EXPANSION>')) 'no placeholder left'
    Check (Test-Path "$settings.bak") 'a .bak is kept'
    $out = Exp list
    Check ($out -match '\[on\]\s+cleanup-mcp') 'list shows it on'
    $once = Canon $settings
    $out = Exp enable cleanup-mcp
    Check ((Canon $settings) -eq $once -and $out -match 'nothing to change') 'enable twice is a no-op'

    $out = Exp disable cleanup-mcp
    Check ((Canon $settings) -eq $before) 'disable restores the file exactly (dates, unicode, other hooks intact)'
    Check ((Exp list) -match '\[off\]\s+cleanup-mcp') 'list shows it off'

    if (-not $SettingsCopyOf) {
        $out = Exp enable statusline
        Check ((Canon $settings) -match 'expansions/statusline/statusline\.js') 'statusline sets statusLine'
        $out = Exp disable statusline
        Check ((Canon $settings) -eq $before) 'statusline off restores the file'
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable -DateKind String
        $s.statusLine = @{ type = 'command'; command = 'node mine.js' }
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100))
        $out = Exp enable statusline
        Check ($script:code -ne 0 -and $out -match 'different') 'a different existing statusLine stops the enable'
        $out = Exp disable statusline
        Check ((Canon $settings) -match 'mine\.js') 'disable keeps a statusLine that is not the expansion''s'
    }

    $out = Exp enable advisor-checkpoints
    & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir -Target claude | Out-Null
    Check ((Get-Content (Join-Path $homeDir '.claude\CLAUDE.md') -Raw) -match '## Advisor checkpoints') 'expansion rules reach CLAUDE.md'
    $out = Exp disable advisor-checkpoints
    & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir -Target claude | Out-Null
    Check ((Get-Content (Join-Path $homeDir '.claude\CLAUDE.md') -Raw) -notmatch '## Advisor checkpoints') 'disabled expansion rules leave CLAUDE.md'

    $out = Exp enable no-such-thing
    Check ($script:code -ne 0) 'an unknown expansion is refused'
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
