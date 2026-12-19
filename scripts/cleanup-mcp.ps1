# Stops chrome-devtools-mcp servers whose Claude session is gone, together with the
# Chrome they started. On Windows Claude Code does not always stop MCP servers when a
# session ends, so copies pile up. Run from Claude Code SessionStart/SessionEnd hooks.
# A server is an orphan when its own launch chain is broken: walking up through the wrapper
# processes that start it (cmd / node / npm / npx), a parent is gone or its PID now belongs to
# a newer process, before reaching the real launcher (claude, codex, an editor, a terminal).
# Once a live non-wrapper launcher is reached, the server is in use and is left alone, whatever
# happened further up (a server started from a live terminal is never stopped).
# Usage: cleanup-mcp.ps1 [-DryRun]   (-DryRun only lists what it would stop)
param([switch]$DryRun)
$ErrorActionPreference = 'SilentlyContinue'

$all  = Get-CimInstance Win32_Process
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

$log = Join-Path (Split-Path -Parent $PSScriptRoot) '.cleanup.log'
foreach ($r in $roots) {
    if (-not (Test-IsOrphan $r)) { continue }
    $line = "{0:s} orphan chrome-devtools-mcp tree PID {1} (started {2:s})" -f (Get-Date), $r.ProcessId, $r.CreationDate
    if ($DryRun) { Write-Output "would stop: $line"; continue }
    # /T stops the whole tree: node server and the Chrome it launched.
    taskkill /F /T /PID $r.ProcessId *> $null
    if ($LASTEXITCODE -eq 0) { Add-Content $log "stopped: $line" }
}
