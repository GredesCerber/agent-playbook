# Says whether the setup on this computer works: what is on, what is broken, what is left for you. Changes nothing.
#   pwsh -File scripts/doctor.ps1 [-TargetHome <folder>] [-ConfigDir <folder>]
# It looks at
#   - the two folders (the clone, your config) and whether an install would still change something;
#   - every hook and the status line in the settings of Claude Code, Codex and Antigravity: does the script it starts exist,
#     and whose is it (an add-on, a plugin needs none here, or yours);
#   - every add-on that is on: its own check, when its folder has a check.ps1. That file changes nothing either, prints
#     what it found in short lines and exits 0 when all is well. Lines that begin with "you: " are steps only the user can do.
# The last line is RESULT: all well, or what was found. Exit 1 when something is broken.
param([string]$TargetHome = $HOME, [string]$ConfigDir)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\config.ps1')
. (Join-Path $PSScriptRoot 'lib\settings.ps1')
$broken = [Collections.Generic.List[string]]::new(); $you = [Collections.Generic.List[string]]::new()
function Bad([string]$m) { $broken.Add($m); "  BROKEN  $m" }
function You([string]$m) { $you.Add($m); "  YOU     $m" }
function Ok([string]$m) { "  ok      $m" }

'Folders:'
try { $ConfigDir = Resolve-ConfigDir $ConfigDir $TargetHome } catch { Bad $_.Exception.Message; 'RESULT: the playbook is not set up here (docs/SETUP-FOR-AGENTS.md).'; exit 1 }
Ok "playbook $repo ($(Get-PlaybookCommit $repo))"
Ok "your config $ConfigDir"
$other = Get-OtherClone $repo $TargetHome
if ($other) { Bad "this home uses another copy of the playbook: $other. Run the doctor there" }

''
'Installed:'
$preview = @(& (Join-Path $PSScriptRoot 'install.ps1') -DryRun -TargetHome $TargetHome -ConfigDir $ConfigDir *>&1 | ForEach-Object { "$_" })
$stop = @($preview | Where-Object { $_ -cmatch '(^|: )STOP\b' -and $_ -notmatch '^note: this home uses' })
$skipped = @($preview | Where-Object { $_ -cmatch '\bSKIPPED\b' -and $_ -notmatch '^RESULT' })
$late = @($preview | Where-Object { $_ -match '^\s+would (copy|remove) |: would (write|be written)|^(settings|Codex hooks|Antigravity hooks)\.json: (?!nothing to change|skipped)|differs' -and $_ -notmatch '^\s+stays:' })
foreach ($l in $stop) { Bad $l.Trim() }
foreach ($l in $skipped) { You $l.Trim() }
if ($late) { You "scripts/install.ps1 has $($late.Count) change(s) to bring, first: $($late[0].Trim())" }
foreach ($l in $preview | Where-Object { $_ -match '^  (left out|stays): ' }) { "  note    $($l.Trim())" }
if (-not $stop -and -not $skipped -and -not $late) { Ok 'rules, helpers, skills and settings are those of this version' }

''
'What starts by itself:'
$enabled = @(Get-EnabledExpansions $ConfigDir -WithCore); $mine = 0; $seen = 0
foreach ($t in @{ File = '.claude\settings.json'; Label = 'Claude Code' }, @{ File = '.codex\hooks.json'; Label = 'Codex' }, @{ File = '.gemini\config\hooks.json'; Label = 'Antigravity' }) {
    $file = Join-Path $TargetHome $t.File
    if (-not (Test-Path -LiteralPath $file)) { continue }
    try { $json = Read-JsonFile $file } catch { Bad "$($t.Label): $file cannot be read: $($_.Exception.Message)"; continue }
    # every "command" anywhere in hooks and the status line; Antigravity has its hook sets at the top
    $commands = [Collections.Generic.List[string]]::new()
    $walk = { param($v) if (Test-Map $v) { foreach ($k in Get-Keys $v) { if ($k -eq 'command' -and $v[$k] -is [string]) { $commands.Add($v[$k]) } else { & $walk $v[$k] } } } elseif ($v -is [Collections.IList]) { foreach ($i in $v) { & $walk $i } } }
    if ($t.Label -eq 'Claude Code') { & $walk $json['hooks']; & $walk $json['statusLine'] } else { & $walk $json }
    foreach ($c in $commands | Select-Object -Unique) {
        $seen++; $text = $c.Replace('\', '/')
        $paths = @([regex]::Matches($text, '"((?:[A-Za-z]:|~)?/?[^"]*\.(?:ps1|mjs|cjs|js|py|sh|cmd|bat|exe))"|(?<![^\s"''])((?:[A-Za-z]:|~)/[^\s"'']+\.(?:ps1|mjs|cjs|js|py|sh|cmd|bat|exe))') |
            ForEach-Object { $_.Groups[1].Value + $_.Groups[2].Value } | ForEach-Object { $_ -replace '^~', $TargetHome } | Where-Object { $_ -match '^[A-Za-z]:/' })
        $gone = @($paths | Where-Object { -not (Test-Path -LiteralPath $_) })
        if ($gone) { Bad "$($t.Label) starts a script that is not there: $($gone[0])"; continue }
        if ($text -match '/expansions/([a-z0-9-]+)/' -and $enabled -notcontains (Resolve-ExpansionName $Matches[1])) { Bad "$($t.Label) starts a script of '$($Matches[1])', which is off: scripts/expansion.ps1 disable $($Matches[1]) takes it out"; continue }
        if ($text -notmatch '/expansions/') { $mine++; "  yours   $($t.Label): $(if ($paths) { $paths[-1] } else { $c.Substring(0, [Math]::Min(100, $c.Length)) })" }
    }
}
if ($mine) { '  note    What is yours above is typed into the settings by hand. As an add-on of your own it can be switched on and off (docs/REFERENCE.md, "Your own add-on").' }
Ok "$seen command(s) looked at"

''
'Add-ons:'
foreach ($n in $enabled | Where-Object { $_ -ne 'core' }) {
    $dir = Get-ExpansionDir $repo $ConfigDir $n
    if (-not (Test-Path -LiteralPath $dir)) { Bad "$n is on, but its folder is gone: scripts/expansion.ps1 disable $n"; continue }
    $check = Join-Path $dir 'check.ps1'
    if (-not (Test-Path -LiteralPath $check)) { Ok $n; continue }
    $said = @(& pwsh -NoProfile -NonInteractive -File $check -TargetHome $TargetHome -ConfigDir $ConfigDir 2>&1 | ForEach-Object { "$_" } | Where-Object { $_.Trim() }); $code = $LASTEXITCODE
    $steps = @($said | Where-Object { $_ -like 'you: *' }); $rest = @($said | Where-Object { $_ -notlike 'you: *' })
    if ($code) { Bad "${n}: $(if ($rest) { $rest -join '; ' } else { "its check ended with $code and said nothing" })" } else { Ok "$n$(if ($rest) { ": $($rest -join '; ')" })" }
    foreach ($s in $steps) { You "${n}: $($s.Substring(5))" }
}
if ($enabled -notcontains 'core') { You 'the offered settings are off: scripts/expansion.ps1 enable core -DryRun shows them' }

''
if ($broken.Count) { "RESULT: $($broken.Count) broken$(if ($you.Count) { ", $($you.Count) for you" }). See BROKEN above."; exit 1 }
if ($you.Count) { "RESULT: works, $($you.Count) step(s) for you. See YOU above."; exit 0 }
'RESULT: all well.'
exit 0
