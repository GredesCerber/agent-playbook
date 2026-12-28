# Checks expansions/cleanup-mcp on real processes: a stuck hook is stopped, long commands of a chat and
# a fresh hook are not, -DryRun stops nothing. Only processes started here are shown to the script.
# Run by CI and by hand: pwsh -File tests/cleanup-mcp.ps1
$ErrorActionPreference = 'Stop'
$script = Join-Path (Split-Path -Parent $PSScriptRoot) 'expansions\cleanup-mcp\cleanup-mcp.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook cl-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
$started = [ordered]@{}
# A stand-in for a hanging shell: a program that sleeps whatever its arguments are, under the name bash.exe.
function Start-Fake([string]$key, [string]$arguments, [string]$exe = 'bash.exe') {
    $i = [Diagnostics.ProcessStartInfo]::new((Join-Path $root $exe), $arguments)
    $i.UseShellExecute = $false; $i.CreateNoWindow = $true
    $started[$key] = [Diagnostics.Process]::Start($i)
}
function Clean([string[]]$Extra = @()) {
    $ids = ($started.Values | ForEach-Object Id) -join ','
    & pwsh -NoProfile -NonInteractive -Command "& '$script' -OnlyPid $ids -Log '$root\log.txt' $Extra" | Out-String
}
function Alive([string]$key) { -not $started[$key].WaitForExit(300) }

try {
    New-Item -ItemType Directory $root | Out-Null
    # Windows PowerShell, because PowerShell 7 cannot build an .exe
    powershell.exe -NoProfile -Command "Add-Type -TypeDefinition 'class P { static void Main() { System.Threading.Thread.Sleep(600000); } }' -OutputType ConsoleApplication -OutputAssembly '$root\bash.exe'"
    foreach ($n in 'sh.exe', 'tool.exe') { Copy-Item "$root\bash.exe" (Join-Path $root $n) }
    $hook = '/c/Users/x/.claude/plugins/cache/ecc/ecc/9.9.9/skills/continuous-learning-v2/hooks/observe.sh'
    $stuck = 'probe', 'probe-quoted', 'probe-sh', 'observe', 'observe-windows'
    Start-Fake probe '-c :'
    Start-Fake probe-quoted '-c ":"'
    Start-Fake probe-sh '-c :' 'sh.exe'
    Start-Fake observe "$hook post"
    Start-Fake observe-windows "`"$($hook -replace '/c/', 'C:\' -replace '/', '\')`" pre"
    $live = 'test-run', 'colon-first', 'script', 'mentions', 'checks-the-file', 'observer-daemon', 'other-program'
    Start-Fake test-run '-c "npm test"'
    Start-Fake colon-first '-c ": ; npm run build"'
    Start-Fake script 'film/queue.sh desk'
    Start-Fake mentions "-c `"tail -f $hook`""
    Start-Fake checks-the-file "-x check-all.sh $hook"
    Start-Fake observer-daemon ($hook -replace 'hooks/observe\.sh', 'agents/observer-loop.sh')
    Start-Fake other-program '-c :' 'tool.exe'
    Check (@($started.Keys | Where-Object { Alive $_ }).Count -eq 12) 'all stand-ins are running'

    $out = Clean
    Check (-not $out.Trim() -and @($started.Keys | Where-Object { Alive $_ }).Count -eq 12) 'a fresh hook is left alone (younger than 30 minutes)'

    $out = Clean @('-StuckMinutes 0 -DryRun')
    $named = @($started.Keys | Where-Object { $out -match "stuck hook PID $($started[$_].Id) " })
    Check (($named -join ' ') -eq ($stuck -join ' ')) "-DryRun names exactly the stuck hooks ($($named -join ' '))"
    Check (@($started.Keys | Where-Object { Alive $_ }).Count -eq 12 -and -not (Test-Path "$root\log.txt")) '-DryRun stops nothing and logs nothing'

    $null = Clean @('-StuckMinutes 0')
    foreach ($k in $stuck) { Check (-not (Alive $k)) "stopped: $k" }
    foreach ($k in $live) { Check (Alive $k) "left alone: $k" }
    Check (@(Get-Content "$root\log.txt" | Where-Object { $_ -match '^stopped: .* stuck hook PID ' }).Count -eq $stuck.Count) 'every stopped process is in the log'
} finally {
    foreach ($p in $started.Values) { if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit() } }
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}
if ($failures.Count) { "FAILED: $($failures.Count)"; exit 1 }
'cleanup-mcp: all checks passed'
exit 0
