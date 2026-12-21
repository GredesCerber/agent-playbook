# Claude Code Stop hook: run the project's fast check (scripts/check.ps1) and send a failure back to
# the agent, so it fixes the code before it stops. See this expansion's README and rules.md.
#
# - Opt-in twice: runs only when the git repo of the session's folder has scripts/check.ps1 AND that
#   repo is on your allow-list, so a cloned foreign repo never gets its script run. The allow-list is
#   <config>\fast-check-allow.txt (one repo folder per line) plus the folders in backticks in your
#   projects map, if you keep one: the file named on the "Projects map" line of my\setup.md, or
#   <config>\my\projects.md. Kill switch: create ~/.claude/stop-check.off.
# - Verdicts are cached per repo by a tree key (HEAD + diff + untracked files, taken after the run,
#   since a formatter in the check may change files). The same tree is never checked twice.
# - Fail: exit 2 with the output tail on stderr; Claude Code feeds it back and the agent continues.
#   At most 3 attempts per chain (a chain starts at a turn the user began: stop_hook_active false).
# - Never blocks on a timeout (2 min) or on its own errors: it says so and lets the turn end.
$ErrorActionPreference = 'Stop'
$MaxAttempts = 3
$TimeoutMs = 120000
$homeDir = if ($env:AGENT_PLAYBOOK_TEST_HOME) { $env:AGENT_PLAYBOOK_TEST_HOME } else { $HOME }   # tests only

function Say([string]$msg) { [Console]::Out.WriteLine((@{ systemMessage = $msg } | ConvertTo-Json -Compress)); exit 0 }
function Get-Hash([string]$s) { [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($s))) }

try {
    if (Test-Path (Join-Path $homeDir '.claude\stop-check.off')) { exit 0 }
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $in = [Console]::In.ReadToEnd() | ConvertFrom-Json
    $cwd = if ($in.cwd) { $in.cwd } else { (Get-Location).Path }
    if (-not (Test-Path -LiteralPath $cwd)) { exit 0 }

    $root = (& git -C $cwd rev-parse --show-toplevel 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $root) { exit 0 }
    $root = [IO.Path]::GetFullPath($root.Trim())
    $check = Join-Path $root 'scripts\check.ps1'
    if (-not (Test-Path -LiteralPath $check)) { exit 0 }
    $null = & git -C $root rev-parse --verify -q HEAD 2>$null
    if ($LASTEXITCODE -ne 0) { exit 0 }   # no commit yet

    # Allow-list: the main repo folder (worktrees resolve to it) or the worktree itself must be listed.
    . (Join-Path $PSScriptRoot '..\..\scripts\lib\config.ps1')
    $config = Resolve-ConfigDir '' $homeDir
    $listed = @()
    $allowFile = Join-Path $config 'fast-check-allow.txt'
    if (Test-Path $allowFile) { $listed += Get-Content $allowFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^#' } }
    # Projects map: the one named in my/setup.md ("Projects map" line), else my/projects.md.
    $maps = @(Join-Path $config 'my\projects.md')
    $setup = Join-Path $config 'my\setup.md'
    if (Test-Path $setup) {
        foreach ($line in Get-Content $setup | Where-Object { $_ -match 'Projects map' }) {
            if ($line -match '`([A-Za-z]:\\[^`]+)`') { $maps += $Matches[1]; break }
        }
    }
    foreach ($map in $maps | Select-Object -Unique) {
        if (Test-Path $map) { $listed += [regex]::Matches((Get-Content $map -Raw), '`([A-Za-z]:\\[^`]+)`') | ForEach-Object { $_.Groups[1].Value } }
    }
    $listed = $listed | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }
    $common = (& git -C $root rev-parse --path-format=absolute --git-common-dir 2>$null).Trim()
    $mainRoot = [IO.Path]::GetFullPath((Split-Path $common -Parent))
    if (-not ($listed | Where-Object { $_ -ieq $mainRoot.TrimEnd('\') -or $_ -ieq $root.TrimEnd('\') })) { exit 0 }

    function Get-TreeKey {
        $head = (& git -C $root rev-parse HEAD 2>$null)
        $diff = (& git -C $root diff HEAD --no-ext-diff 2>$null) -join "`n"
        $untracked = @(& git -C $root ls-files -o --exclude-standard 2>$null)
        $uh = if ($untracked.Count) { ($untracked | & git -C $root hash-object --stdin-paths 2>$null) -join ',' } else { '' }
        Get-Hash "$head`n$diff`n$($untracked -join ',')`n$uh"
    }

    $stateDir = Join-Path ([IO.Path]::GetTempPath()) 'agent-playbook-stop-check'
    New-Item -ItemType Directory -Force $stateDir | Out-Null
    $repoId = (Get-Hash $root.ToLowerInvariant()).Substring(0, 16)
    $repoFile = Join-Path $stateDir "repo-$repoId.json"        # last verdict for this tree
    $sessFile = Join-Path $stateDir "sess-$((Get-Hash "$($in.session_id)|$repoId").Substring(0, 16)).json"   # attempts
    $verdict = if (Test-Path $repoFile) { Get-Content $repoFile -Raw | ConvertFrom-Json } else { [pscustomobject]@{ key = ''; ok = $false } }
    $sess = if (Test-Path $sessFile) { Get-Content $sessFile -Raw | ConvertFrom-Json } else { [pscustomobject]@{ attempts = 0 } }
    if (-not $in.stop_hook_active) { $sess.attempts = 0 }

    $key = Get-TreeKey
    if ($key -eq $verdict.key) {
        if ($verdict.ok) { exit 0 }
        Say "stop-check: scripts/check.ps1 already failed on this exact code and nothing changed since; not rerun."
    }

    $log = Join-Path $stateDir "$repoId.log"; $errLog = "$log.err"
    $proc = Start-Process pwsh -ArgumentList '-NoProfile', '-NonInteractive', '-File', "`"$check`"" -WorkingDirectory $root `
        -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError $errLog
    if (-not $proc.WaitForExit($TimeoutMs)) {
        try { $proc.Kill($true) } catch {}
        Say "stop-check: scripts/check.ps1 ran over 2 minutes and was stopped; not checked. Make it faster."
    }
    $code = $proc.ExitCode
    $tail = @((Get-Content $log -ErrorAction SilentlyContinue) + (Get-Content $errLog -ErrorAction SilentlyContinue)) | Select-Object -Last 40
    $after = Get-TreeKey
    @{ key = $after; ok = ($code -eq 0) } | ConvertTo-Json | Set-Content $repoFile

    $touched = @(& git -C $root diff --name-only HEAD 2>$null) -contains 'scripts/check.ps1'
    $warn = if ($touched) { ' Note: scripts/check.ps1 itself was changed in this tree; the user should look at that change.' } else { '' }

    if ($code -eq 0) {
        @{ attempts = 0 } | ConvertTo-Json | Set-Content $sessFile
        if ($touched) { Say "stop-check: passed.$warn" }
        exit 0
    }

    $sess.attempts = [int]$sess.attempts + 1
    $sess | ConvertTo-Json | Set-Content $sessFile
    if ($sess.attempts -ge $MaxAttempts) {
        Say "stop-check: scripts/check.ps1 still fails after $MaxAttempts attempts; stopped retrying.$warn Last lines:`n$($tail -join "`n")"
    }
    [Console]::Error.WriteLine("scripts/check.ps1 failed (exit $code, attempt $($sess.attempts) of $MaxAttempts). Fix the code, not the check, tests, hooks or settings; if the check itself is wrong, stop and say why.$warn Last lines:`n$($tail -join "`n")")
    exit 2
} catch {
    Say "stop-check: hook error, check skipped: $($_.Exception.Message)"
}
