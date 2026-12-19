# Stops chrome-devtools-mcp servers whose Claude session is gone, together with the
# Chrome they started. On Windows Claude Code does not always stop MCP servers when a
# session ends, so copies pile up. Run from Claude Code SessionStart/SessionEnd hooks.
# A server is an orphan when its chain of parents breaks (a parent process is gone)
# before it reaches a live agent app. Servers of live Claude, Codex or editor sessions
# are never touched, whoever started them.
# Usage: cleanup-mcp.ps1 [-DryRun]   (-DryRun only lists what it would stop)
param([switch]$DryRun)
$ErrorActionPreference = 'SilentlyContinue'

$all  = Get-CimInstance Win32_Process
$byId = @{}
foreach ($p in $all) { $byId[[int]$p.ProcessId] = $p }
$hosts = '^(claude|codex|ChatGPT|Code|Cursor|Windsurf|antigravity)\.exe$'

function Test-IsOrphan([int]$id) {
    $seen = @{}
    while (-not $seen[$id]) {
        $seen[$id] = $true
        if (-not $byId.ContainsKey($id)) { return $true }   # a parent died: orphan
        $p = $byId[$id]
        if ($p.Name -match $hosts) { return $false }         # owned by a live agent app
        if ([int]$p.ParentProcessId -le 4) { return $false } # reached the system root: leave it
        $id = [int]$p.ParentProcessId
    }
    return $false
}

# The topmost process of each server chain (npx / cmd / node) that still mentions chrome-devtools-mcp.
$servers = $all | Where-Object { $_.CommandLine -match 'chrome-devtools-mcp' -and $_.Name -match '^(node|cmd)\.exe$' }
$roots = foreach ($s in $servers) {
    $parent = $byId[[int]$s.ParentProcessId]
    if (-not ($parent -and $parent.CommandLine -match 'chrome-devtools-mcp')) { $s }
}

$log = Join-Path (Split-Path -Parent $PSScriptRoot) '.cleanup.log'
foreach ($r in $roots) {
    if (-not (Test-IsOrphan ([int]$r.ProcessId))) { continue }
    $line = "{0:s} orphan chrome-devtools-mcp tree PID {1} (started {2:s})" -f (Get-Date), $r.ProcessId, $r.CreationDate
    if ($DryRun) { Write-Output "would stop: $line"; continue }
    # /T stops the whole tree: node server and the Chrome it launched.
    taskkill /F /T /PID $r.ProcessId *> $null
    if ($LASTEXITCODE -eq 0) { Add-Content $log "stopped: $line" }
}
