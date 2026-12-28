# Stops two kinds of leftovers: orphaned chrome-devtools-mcp servers and stuck hooks.
# 1. chrome-devtools-mcp servers whose Claude session is gone, together with the
# Chrome they started. On Windows Claude Code does not always stop MCP servers when a
# session ends, so copies pile up. Run from Claude Code SessionStart/SessionEnd hooks.
# A server is an orphan when its own launch chain is broken: walking up through the wrapper
# processes that start it (cmd / node / npm / npx), a parent is gone or its PID now belongs to
# a newer process, before reaching the real launcher (claude, codex, an editor, a terminal).
# Once a live non-wrapper launcher is reached, the server is in use and is left alone, whatever
# happened further up (a server started from a live terminal is never stopped).
# 2. Hooks of the ECC plugin that hang on Windows, also when their session is alive. They normally take
# seconds; one was found after two days, holding a whole processor core. Only these exact commands, and only
# when older than -StuckMinutes: any other long command (a test, a build, a script) is never looked at.
# Usage: cleanup-mcp.ps1 [-DryRun]   (-DryRun only lists what it would stop)
# -OnlyPid and -Log are for the tests: they keep the real processes and the real log out of it.
param([switch]$DryRun, [int]$StuckMinutes = 30, [int[]]$OnlyPid, [string]$Log = (Join-Path $HOME '.claude\cleanup-mcp.log'))
$ErrorActionPreference = 'SilentlyContinue'

$all  = Get-CimInstance Win32_Process
if ($OnlyPid) { $all = $all | Where-Object { $_.ProcessId -in $OnlyPid } }
$byId = @{}
foreach ($p in $all) { $byId[[int]$p.ProcessId] = $p }
# Only processes that merely start a package count as wrappers: a non-interactive "cmd /c" and a
# node running npm/npx. An interactive cmd window or a node-based host (e.g. a CLI) is a launcher.
function Test-IsWrapper($p) {
    if ($p.Name -eq 'cmd.exe') { return [bool]($p.CommandLine -match '(?i)\s/[a-z]*c\b') }
    if ($p.Name -eq 'node.exe') { return [bool]($p.CommandLine -match '(?i)(npm|npx)(-cli)?(\.js|\.cmd)?(["\s]|$)') }
    return [bool]($p.Name -match '^(npm|npx)\.(exe|cmd)$')
}

function Test-IsOrphan($root) {
    $p = $root
    for ($i = 0; $i -lt 12; $i++) {
        $parent = $byId[[int]$p.ParentProcessId]
        if (-not $parent) { return $true }                                # a launcher in the chain is gone
        if ($parent.CreationDate -gt $p.CreationDate) { return $true }    # its PID was reused
        if (-not (Test-IsWrapper $parent)) { return $false }              # live real launcher
        $p = $parent
    }
    return $false
}

# The topmost process of each server chain (npx / cmd / node) that still mentions chrome-devtools-mcp.
$pkg = 'chrome-devtools-mcp(@[\w.-]+)?([\\/"\s]|$)'   # the npm package as an argument, not any mention
$servers = $all | Where-Object { $_.CommandLine -match $pkg -and $_.Name -match '^(node|cmd)\.exe$' }
$roots = foreach ($s in $servers) {
    $parent = $byId[[int]$s.ParentProcessId]
    if (-not ($parent -and $parent.CommandLine -match $pkg)) { $s }
}

foreach ($r in $roots) {
    if (-not (Test-IsOrphan $r)) { continue }
    $line = "{0:s} orphan chrome-devtools-mcp tree PID {1} (started {2:s})" -f (Get-Date), $r.ProcessId, $r.CreationDate
    if ($DryRun) { Write-Output "would stop: $line"; continue }
    # /T stops the whole tree: node server and the Chrome it launched.
    taskkill /F /T /PID $r.ProcessId *> $null
    if ($LASTEXITCODE -eq 0) { Add-Content $log "stopped: $line" }
}

# "bash -c :" does nothing by definition (ECC uses it to test the shell), and observe.sh notes down one tool call.
# Only the process itself is stopped, not its parents or children: whoever waits for it goes on.
$exe = '^\s*("[^"]+"|\S+)\s+'
$observe = '[\\/]continuous-learning-v2[\\/]hooks[\\/]observe\.sh'
$oneShot = "$exe-c\s+(:|"":"")\s*$", "$exe(""[^""]*$observe""|[^""\s]*$observe)(\s+(pre|post))?\s*$"
foreach ($p in $all | Where-Object { $_.Name -match '^(bash|sh)\.exe$' -and $_.CreationDate -lt (Get-Date).AddMinutes(-$StuckMinutes) }) {
    if (-not ($oneShot | Where-Object { $p.CommandLine -match $_ })) { continue }
    $line = "{0:s} stuck hook PID {1} (started {2:s}, {3:n0} s of processor time): {4}" -f (Get-Date), $p.ProcessId, $p.CreationDate, (($p.KernelModeTime + $p.UserModeTime) / 1e7), $p.CommandLine
    if ($DryRun) { Write-Output "would stop: $line"; continue }
    $now = Get-Process -Id $p.ProcessId
    if (-not $now -or [math]::Abs(($now.StartTime - $p.CreationDate).TotalSeconds) -gt 1) { continue }   # gone, or its PID was reused
    Stop-Process -InputObject $now -Force
    if ($?) { Add-Content $Log "stopped: $line" }
}
