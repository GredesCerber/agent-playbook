# Says whether the setup on this computer is in order: what is on, what is broken, what is left for you. Changes nothing.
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
try { $preview = @(& (Join-Path $PSScriptRoot 'install.ps1') -DryRun -TargetHome $TargetHome -ConfigDir $ConfigDir *>&1 | ForEach-Object { "$_" }) }
catch { $preview = @(); Bad "install.ps1 -DryRun fails: $($_.Exception.Message)" }
$stop = @($preview | Where-Object { $_ -cmatch '(^|: )STOP\b' -and $_ -notmatch '^note: this home uses' })
$skipped = @($preview | Where-Object { $_ -cmatch '\bSKIPPED\b' -and $_ -notmatch '^RESULT' })
$late = @($preview | Where-Object { $_ -match '^\s+would (copy|remove) |: would (write|be written)|^(settings|Codex hooks|Antigravity hooks)\.json: (?!nothing to change|skipped)|differs' -and $_ -notmatch '^\s+stays:' })
foreach ($l in $stop) { Bad $l.Trim() }
foreach ($l in $skipped) { You $l.Trim() }
if ($late) { You "scripts/install.ps1 has $($late.Count) change(s) to bring, first: $($late[0].Trim())" }
foreach ($l in $preview | Where-Object { $_ -match '^  (left out|stays): ' }) { "  note    $($l.Trim())" }
if ($preview -and -not $stop -and -not $skipped -and -not $late) { Ok 'rules, helpers, skills and settings are those of this version' }

''
'What starts by itself:'
$enabled = @(Get-EnabledExpansions $ConfigDir -WithCore); $mine = 0; $seen = 0; $codex = $false
$programs = 'node', 'python', 'py', 'pwsh', 'powershell', 'bash', 'npx', 'uv', 'uvx', 'bun', 'deno', 'git', 'ruby', 'php'
$ours = '(?i)(?:' + (@($repo, (Join-Path $ConfigDir 'my') | ForEach-Object { [regex]::Escape((Get-FullPath $_).Replace('\', '/')) }) -join '|') + ')/expansions/([a-z0-9-]+)/'
function Get-Short([string]$c) { $c.Substring(0, [Math]::Min(100, $c.Length)) }
# One way to write paths: forward slashes, C:/ for the /c/ of Git Bash, H:/@home for the home folder (its name may have a space).
function Get-PlainCommand([string]$c) {
    $c = $c.Replace('\"', '"') -replace '"(\$\{?HOME\}?)"(?=[\\/])', '$1' -replace '(?i)%USERPROFILE%', '$HOME'
    $c = [Environment]::ExpandEnvironmentVariables($c).Replace('\', '/')
    $c = $c.Replace($TargetHome.Replace('\', '/') + '/', 'H:/@home/', [StringComparison]::OrdinalIgnoreCase)
    $c -replace '(?i)\$\{?HOME\}?(?=/)|%USERPROFILE%|\$\{?env:USERPROFILE\}?|(?<![\w./~-])~(?=/)', 'H:/@home' -replace '(?<![\w./:-])/([A-Za-z])/(?=\S)', '$1:/'
}
# The full paths of scripts in a command: in quotes also with spaces, without quotes up to the next space.
function Get-Scripts([string]$text) {
    $ext = '\.(?:ps1|mjs|cjs|js|ts|py|sh|cmd|bat|exe|rb|php)(?![\w.-])'
    $quoted = [regex]"([`"'])([A-Za-z]:/[^`"'<>|*?:]*?$ext)\1"
    $found = @($quoted.Matches($text) | ForEach-Object { $_.Groups[2].Value })
    $found += @([regex]::Matches($quoted.Replace($text, ' '), "(?<![\w/.-])[A-Za-z]:/[^\s`"'<>|*?;&]+?$ext") | ForEach-Object { $_.Value })
    $found | ForEach-Object { $_.Replace('H:/@home', $TargetHome.Replace('\', '/')) }
}
foreach ($t in @{ File = '.claude\settings.json'; Label = 'Claude Code' }, @{ File = '.codex\hooks.json'; Label = 'Codex' }, @{ File = '.gemini\config\hooks.json'; Label = 'Antigravity' }) {
    $file = Join-Path $TargetHome $t.File
    if (-not (Test-Path -LiteralPath $file)) { continue }
    try { $json = Read-JsonFile $file } catch { Bad "$($t.Label): $file cannot be read: $($_.Exception.Message)"; continue }
    if ($json['disableAllHooks'] -eq $true) { Bad "$($t.Label): all hooks are switched off in $file (disableAllHooks), so nothing below runs" }
    # every "command" anywhere in hooks and the status line; Antigravity has its hook sets at the top
    $commands = [Collections.Generic.List[string]]::new()
    $walk = { param($v) if (Test-Map $v) {
            if ($v['command'] -is [string]) { $commands.Add((@($v['command']) + @($v['args'] | Where-Object { $_ -is [string] } | ForEach-Object { "`"$_`"" })) -join ' ') }
            foreach ($k in Get-Keys $v) { if ($k -notin 'command', 'args') { & $walk $v[$k] } }
        } elseif ($v -is [Collections.IList]) { foreach ($i in $v) { & $walk $i } } }
    if ($t.Label -eq 'Claude Code') { & $walk $json['hooks']; & $walk $json['statusLine'] } else { & $walk $json }
    foreach ($c in $commands | Select-Object -Unique) {
        $seen++; $text = Get-PlainCommand $c; $paths = @(Get-Scripts $text)
        # a command that looks for the file first (test -f x && ...) means to do without it
        $gone = @(if ($text -notmatch '(^|[\s;(&|])(test|\[\[?) -[a-z] ') { $paths | Where-Object { -not (Test-Path -LiteralPath $_) } })
        if ($gone) { Bad "$($t.Label) starts a script that is not there: $($gone[0])"; continue }
        $program = if (($text -replace '^(set [^&]+&&\s*)+', '') -match '^"?([A-Za-z0-9]+)(\.exe)?"?(\s|$)') { $Matches[1] }
        if ($program -in $programs -and -not (Get-Command $program -CommandType Application -ErrorAction SilentlyContinue)) { Bad "$($t.Label) needs $program, which is not on this computer: $(Get-Short $c)"; continue }
        $unit = if ($text.Replace('H:/@home', $TargetHome.Replace('\', '/')) -match $ours) { Resolve-ExpansionName $Matches[1] }
        if ($unit -and $enabled -notcontains $unit) { Bad "$($t.Label) starts a script of '$unit', which is off: scripts/expansion.ps1 disable $unit takes it out"; continue }
        if (-not $unit) { $mine++; "  yours   $($t.Label): $(if ($paths) { $paths[-1] } else { Get-Short $c })" } elseif ($t.Label -eq 'Codex') { $codex = $true }
    }
}
if ($codex) { '  note    Codex runs a hook only after you have trusted it in /hooks. That cannot be seen from here.' }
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
if ($enabled -notcontains 'core') { You 'the offered settings of Claude Code are off: scripts/expansion.ps1 enable core -DryRun shows them' }
if ($enabled -notcontains 'guard' -and ((Test-Path -LiteralPath (Join-Path $TargetHome '.codex\config.toml')) -or (Test-Path -LiteralPath (Join-Path $TargetHome '.gemini')))) { '  note    in Antigravity and Codex nothing stops a dangerous command: scripts/expansion.ps1 enable guard' }

''
if ($broken.Count) { "RESULT: $($broken.Count) broken$(if ($you.Count) { ", $($you.Count) for you" }). See BROKEN above."; exit 1 }
if ($you.Count) { "RESULT: works, $($you.Count) step(s) for you. See YOU above."; exit 0 }
'RESULT: all well.'
exit 0
