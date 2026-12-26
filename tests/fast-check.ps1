# Checks expansions/fast-check/stop-check.ps1 against throwaway git repos and a throwaway home:
# opt-in and allow-list, pass, cache, fail and feedback, retry cap, new chain, fix, kill switch.
# Run by CI and by hand: pwsh -File tests/fast-check.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$hook = Join-Path $repo 'expansions\fast-check\stop-check.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-fc-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeDir = Join-Path $root 'home'; $cfg = Join-Path $root 'agent-config'
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function New-Repo([string]$name, [string]$checkBody) {
    $r = Join-Path $root $name
    New-Item -ItemType Directory -Force (Join-Path $r 'scripts'), (Join-Path $r 'src') | Out-Null
    git -C $r init -q
    Set-Content (Join-Path $r 'src\a.txt') 'one'
    if ($checkBody) { Set-Content (Join-Path $r 'scripts\check.ps1') $checkBody }
    git -C $r add -A; git -C $r -c user.name=t -c user.email=t@example.invalid commit -q -m init
    $r
}
function Hook([string]$cwd, [bool]$active = $false, [string]$session = 's1') {
    $json = @{ session_id = $session; cwd = $cwd; stop_hook_active = $active } | ConvertTo-Json -Compress
    $env:AGENT_PLAYBOOK_TEST_HOME = $homeDir
    try { $script:out = ($json | pwsh -NoProfile -NonInteractive -File $hook 2>&1 | Out-String) } finally { Remove-Item Env:AGENT_PLAYBOOK_TEST_HOME }
    $LASTEXITCODE
}

try {
    New-Item -ItemType Directory -Force $homeDir | Out-Null
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfg -TargetHome $homeDir | Out-Null
    # check: pass when src/a.txt says "good", also writes a file (like a formatter would)
    $body = 'Set-Content (Join-Path $PSScriptRoot ''..\out.log'') ''ran''; if ((Get-Content (Join-Path $PSScriptRoot ''..\src\a.txt'') -Raw).Trim() -eq ''bad'') { ''BROKEN-MARK''; exit 1 }; exit 0'
    $none = New-Repo 'no-check' ''
    $listedRepo = New-Repo 'listed' $body
    $unlisted = New-Repo 'unlisted' $body
    $viaMap = New-Repo 'via-map' $body
    $viaSetup = New-Repo 'via-setup' $body
    Set-Content (Join-Path $root 'listed\.gitignore') 'out.log'
    Set-Content (Join-Path $cfg 'fast-check-allow.txt') "# test`n$listedRepo`n$none"
    Set-Content (Join-Path $cfg 'my\projects.md') "| p | ``$viaMap`` |"
    $extMap = Join-Path $root 'elsewhere-projects.md'
    Set-Content $extMap "| q | ``$viaSetup`` |"
    Check ((Hook $viaMap) -eq 0 -and -not (Test-Path (Join-Path $viaMap 'out.log')) -and $script:out -match 'fast-check-allow\.txt' -and $script:out -match 'ask the user') 'a folder only in my/projects.md: the check does not run, one message says how to allow it'
    Check ((Hook $viaMap) -eq 0 -and -not $script:out.Trim()) 'the message comes once'
    Add-Content (Join-Path $cfg 'my\setup.md') "- **Projects map:** ``$extMap``."

    Check ((Hook $none) -eq 0) 'no scripts/check.ps1: nothing runs'
    Check ((Hook $unlisted) -eq 0 -and -not (Test-Path (Join-Path $unlisted 'out.log'))) 'not on the allow-list: the check never runs'
    Check ((Hook (Join-Path $listedRepo 'src')) -eq 0 -and (Test-Path (Join-Path $listedRepo 'out.log'))) 'listed, passing: runs (from a subfolder too) and exits 0'
    Remove-Item (Join-Path $listedRepo 'out.log')
    Check ((Hook $listedRepo) -eq 0 -and -not (Test-Path (Join-Path $listedRepo 'out.log'))) 'same tree again: cached, not rerun'
    Check ((Hook $viaSetup) -eq 0 -and -not (Test-Path (Join-Path $viaSetup 'out.log')) -and $script:out -match 'fast-check-allow\.txt') 'a folder only in the map named in my/setup.md: the same'
    Add-Content (Join-Path $cfg 'fast-check-allow.txt') $viaSetup
    Check ((Hook $viaSetup) -eq 0 -and (Test-Path (Join-Path $viaSetup 'out.log'))) 'added to the allow-list: it runs'

    Set-Content (Join-Path $listedRepo 'src\a.txt') 'bad'
    $c = Hook $listedRepo
    Check ($c -eq 2 -and $script:out -match 'BROKEN-MARK' -and $script:out -match 'attempt 1 of 3') 'failing: exit 2 with the output tail for the agent'
    $c = Hook $listedRepo $true
    Check ($c -eq 0 -and $script:out -match 'already failed') 'same failing tree: not rerun, says so'
    Add-Content (Join-Path $listedRepo 'src\a.txt') ''
    Set-Content (Join-Path $listedRepo 'src\a.txt') "bad`n"
    Set-Content (Join-Path $listedRepo 'src\b.txt') 'x'
    $c = Hook $listedRepo $true
    Check ($c -eq 2 -and $script:out -match 'attempt 2 of 3') 'changed but still failing: attempt 2'
    Set-Content (Join-Path $listedRepo 'src\b.txt') 'y'
    $c = Hook $listedRepo $true
    Check ($c -eq 0 -and $script:out -match 'still fails after 3') 'third failure: gives up and lets the turn end'
    Set-Content (Join-Path $listedRepo 'src\b.txt') 'z'
    $c = Hook $listedRepo $false
    Check ($c -eq 2 -and $script:out -match 'attempt 1 of 3') 'a new turn by the user starts a new chain'
    Set-Content (Join-Path $listedRepo 'src\a.txt') 'good'
    Check ((Hook $listedRepo $true) -eq 0) 'fixed: exits 0'

    # another chat edits a file while the check runs: what was checked is not what is there now
    $race = New-Repo 'race' '$a = Join-Path $PSScriptRoot ''..\src\a.txt''; if ((Get-Content $a -Raw).Trim() -eq ''bad'') { exit 1 }; Set-Content $a ''bad''; exit 0'
    Add-Content (Join-Path $cfg 'fast-check-allow.txt') $race
    $c = Hook $race; $c2 = Hook $race
    Check ($c -eq 0 -and $c2 -eq 2) 'a file changed during the run: the new state is not taken for checked'

    # a check that is too slow: stopped once, then left alone, and the agent of each chat hears it
    $slow = New-Repo 'slow' 'Add-Content (Join-Path $PSScriptRoot ''..\ran.log'') ''x''; Start-Sleep 60'; Set-Content (Join-Path $slow '.gitignore') 'ran.log'
    Add-Content (Join-Path $cfg 'fast-check-allow.txt') $slow
    function Get-Runs { @(Get-Content (Join-Path $slow 'ran.log') -ErrorAction SilentlyContinue).Count }
    $repoState = Join-Path ([IO.Path]::GetTempPath()) "agent-playbook-stop-check\repo-$([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath("$(git -C $slow rev-parse --show-toplevel)").ToLowerInvariant()))).Substring(0, 16)).json"
    $env:AGENT_PLAYBOOK_TEST_TIMEOUT = '15000'
    try {
        $c = Hook $slow; Check ($c -eq 2 -and $script:out -match 'NOTHING was checked' -and (Get-Runs) -eq 1) 'over the time limit: stopped, the agent hears that nothing was checked'
        Set-Content (Join-Path $slow 'src\a.txt') 'two'
        $c = Hook $slow $true; Check ($c -eq 0 -and -not $script:out.Trim() -and (Get-Runs) -eq 1) 'the next turn does not wait again, and is not told again'
        $c = Hook $slow $false 's2'; Check ($c -eq 2 -and (Get-Runs) -eq 1) 'another chat is told too, without a run'
        $v = Get-Content $repoState -Raw | ConvertFrom-Json; $first = $v.hours; $v.at = (Get-Date).AddHours(-2).ToString('o'); $v | ConvertTo-Json | Set-Content $repoState
        $null = Hook $slow $false 's3'; Check ($first -eq 1 -and (Get-Runs) -eq 2 -and (Get-Content $repoState -Raw | ConvertFrom-Json).hours -eq 24) 'an hour later it is tried again; slow again: a day'
        Add-Content (Join-Path $slow 'scripts\check.ps1') '# edited, not faster'
        $n = Get-Runs; $c = Hook $slow $true 's3'; Check ($c -eq 0 -and (Get-Runs) -eq $n + 1) 'check.ps1 was edited and is still slow: the turn ends'
        Set-Content (Join-Path $slow 'scripts\check.ps1') 'exit 0'
        $c = Hook $slow $false 's3'; Check ($c -eq 0 -and (Get-Content $repoState -Raw | ConvertFrom-Json).ok) 'check.ps1 was made faster: it runs at once'
        Set-Content (Join-Path $slow 'src\a.txt') 'three'
        $busy = [IO.FileStream]::new(($repoState -replace 'repo-([0-9A-F]+)\.json$', '$1.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        try { $c = Hook $slow $false 's4' } finally { $busy.Dispose() }
        Check ($c -eq 0 -and $script:out -match 'another chat is running') 'another chat checks the same folder: not started twice'
    } finally { Remove-Item Env:AGENT_PLAYBOOK_TEST_TIMEOUT; Remove-Item $repoState, ($repoState -replace 'repo-([0-9A-F]+)\.json$', '$1.lock') -ErrorAction SilentlyContinue }

    Check ((Hook $root) -eq 0) 'not a git folder: nothing runs'
    New-Item -ItemType Directory -Force (Join-Path $homeDir '.claude') | Out-Null
    Set-Content (Join-Path $homeDir '.claude\stop-check.off') ''
    Set-Content (Join-Path $listedRepo 'src\a.txt') 'bad'
    Check ((Hook $listedRepo) -eq 0) 'kill switch: nothing runs'
} finally {
    foreach ($r in $viaMap, $viaSetup | Where-Object { $_ }) {
        $id = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath("$(git -C $r rev-parse --show-toplevel 2>$null)").ToLowerInvariant()))).Substring(0, 16)
        Remove-Item (Join-Path ([IO.Path]::GetTempPath()) "agent-playbook-stop-check\map-$id") -ErrorAction SilentlyContinue
    }
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
