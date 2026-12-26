# Claude Code Stop hook: run the project's fast check (scripts/check.ps1) and send a failure back to
# the agent, so it fixes the code before it stops. See this expansion's README and rules.md.
#
# - Opt-in twice: runs only when the git repo of the session's folder has scripts/check.ps1 AND that
#   repo is on your allow-list, so a cloned foreign repo never gets its script run. The allow-list is
#   <config>\fast-check-allow.txt (one repo folder per line). The projects map is not one: agents add
#   rows to it as they work, and a row must not let code run. Kill switch: create ~/.claude/stop-check.off.
# - Skips a checkout that holds someone else's commits (a pull request from a fork): the check runs the
#   code of the branch, tests included, with your rights and without a permission prompt. A commit is
#   trusted when it is on a branch of origin or was made on this computer; see Get-ForeignCommit.
# - Verdicts are cached per repo by a tree key (HEAD + diff + untracked files, taken after the run,
#   since a formatter in the check may change files). The same tree is never checked twice.
# - Fail: exit 2 with the output tail on stderr; Claude Code feeds it back and the agent continues.
#   At most 3 attempts per chain (a chain starts at a turn the user began: stop_hook_active false).
# - Too slow (2 min): stopped and left alone for an hour, the second time in a row for a day, or until check.ps1
#   changes: else every turn would wait 2 minutes for nothing. The agent of each chat hears once that nothing was checked.
# - Two chats in one folder: only one runs the check at a time.
# - Never blocks on its own errors: it says so and lets the turn end.
$ErrorActionPreference = 'Stop'
$MaxAttempts = 3
$TimeoutMs = if ($env:AGENT_PLAYBOOK_TEST_TIMEOUT) { [int]$env:AGENT_PLAYBOOK_TEST_TIMEOUT } else { 120000 }
$homeDir = if ($env:AGENT_PLAYBOOK_TEST_HOME) { $env:AGENT_PLAYBOOK_TEST_HOME } else { $HOME }   # tests only

function Say([string]$msg) { [Console]::Out.WriteLine((@{ systemMessage = $msg } | ConvertTo-Json -Compress)); exit 0 }
function Get-Hash([string]$s) { [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($s))) }

try {
    if (Test-Path (Join-Path $homeDir '.claude\stop-check.off')) { exit 0 }
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    # Claude Code sends UTF-8; [Console]::In would read it in the old console code page
    $in = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false)).ReadToEnd() | ConvertFrom-Json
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
    $common = (& git -C $root rev-parse --path-format=absolute --git-common-dir 2>$null).Trim()
    $mainRoot = [IO.Path]::GetFullPath((Split-Path $common -Parent))
    function Test-Listed([string[]]$folders) { [bool]($folders | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') } | Where-Object { $_ -ieq $mainRoot.TrimEnd('\') -or $_ -ieq $root.TrimEnd('\') }) }
    $stateDir = Join-Path ([IO.Path]::GetTempPath()) 'agent-playbook-stop-check'
    $repoId = (Get-Hash $root.ToLowerInvariant()).Substring(0, 16)
    if (-not (Test-Listed $listed)) {
        # until 2026-12-24 a row in the projects map was enough: say once that it no longer is
        $told = Join-Path $stateDir "map-$repoId"
        $map = Get-ProjectsMap $config
        if (-not $map -or (Test-Path $told)) { exit 0 }
        if (-not (Test-Listed @([regex]::Matches((Get-Content $map -Raw), '`([A-Za-z]:\\[^`]+)`') | ForEach-Object { $_.Groups[1].Value }))) { exit 0 }
        New-Item -ItemType Directory -Force $stateDir | Out-Null; Set-Content $told ''
        Say "stop-check: not checked. This project is only in the projects map, and the map no longer switches the check on. If the user wants scripts/check.ps1 to run by itself here, add this line to ${allowFile}: $mainRoot. Agent: ask the user first."
    }

    # The first commit of HEAD that is neither on a branch of origin (only people with write access put
    # commits there) nor made here according to the reflogs, which exist only on this computer. A fetched
    # pull request is neither. Amended, rebased and cherry-picked commits keep the author of the original,
    # so those count only when the author is the user. This is a guard against running a stranger's code by
    # accident, not a proof: it does not see a patch applied to the files or a squash merge committed here,
    # nor a rebased commit whose author e-mail was forged to be the user's.
    function Get-ForeignCommit {
        $remotes = @(& git -C $root remote 2>$null)
        if ($LASTEXITCODE -ne 0) { throw 'cannot tell whose commits these are (git remote failed)' }
        if (-not $remotes.Count) { return }
        $new = @(& git -C $root rev-list HEAD --not --exclude='origin/pr/*' --exclude='origin/pull/*' --remotes=origin 2>$null)
        if ($LASTEXITCODE -ne 0) { throw 'cannot tell whose commits these are (git rev-list failed)' }
        if (-not $new.Count) { return }
        $me = "$(& git -C $root config user.email 2>$null)".Trim()
        $own = [Collections.Generic.HashSet[string]]::new()
        foreach ($line in (& git -C $root log --walk-reflogs --all --format='%H%x09%ae%x09%gs' 2>$null)) {
            $sha, $author, $action = $line -split "`t", 3
            $made = $action -match '^commit( \((initial|merge)\))?: ' -or $action -match '^(merge|pull)( .*)?: Merge made by '
            $remade = $action -match '^(commit \(amend\)|cherry-pick|revert|(rebase|pull).*\((pick|reword|edit|squash|fixup|continue)\)): '
            if ($made -or ($remade -and $me -and $author -ieq $me)) { $null = $own.Add($sha) }
        }
        $new | Where-Object { -not $own.Contains($_) } | Select-Object -First 1
    }

    function Get-TreeKey {
        $head = (& git -C $root rev-parse HEAD 2>$null)
        $diff = (& git -C $root diff HEAD --no-ext-diff 2>$null) -join "`n"
        $untracked = @(& git -C $root ls-files -o --exclude-standard 2>$null)
        $uh = if ($untracked.Count) { ($untracked | & git -C $root hash-object --stdin-paths 2>$null) -join ',' } else { '' }
        Get-Hash "$head`n$diff`n$($untracked -join ',')`n$uh"
    }

    New-Item -ItemType Directory -Force $stateDir | Out-Null
    $repoFile = Join-Path $stateDir "repo-$repoId.json"        # last verdict for this tree
    $sessFile = Join-Path $stateDir "sess-$((Get-Hash "$($in.session_id)|$repoId").Substring(0, 16)).json"   # attempts
    $verdict = if (Test-Path $repoFile) { Get-Content $repoFile -Raw | ConvertFrom-Json } else { [pscustomobject]@{ key = ''; ok = $false } }
    $sess = if (Test-Path $sessFile) { Get-Content $sessFile -Raw | ConvertFrom-Json } else { [pscustomobject]@{ attempts = 0 } }
    if (-not $in.stop_hook_active) { $sess.attempts = 0 }

    $foreign = Get-ForeignCommit
    if ($foreign) {
        $head = "$(& git -C $root rev-parse HEAD 2>$null)".Trim()
        if ($sess.PSObject.Properties['skipped'] -and $sess.skipped -eq $head) { exit 0 }   # said once per commit
        @{ attempts = 0; skipped = $head } | ConvertTo-Json | Set-Content $sessFile
        Say "stop-check: check skipped, this branch holds commits that were not made on this computer and are not on origin (first: $($foreign.Substring(0, 7))), for example a pull request from a fork. Running scripts/check.ps1 would run that code. Read the changes first, then run the check yourself if you trust them."
    }

    $checkId = (Get-FileHash -LiteralPath $check).Hash
    function Stop-Slow([string]$what) {
        if ($sess.slow -eq $checkId -or ($in.stop_hook_active -and $sess.slow)) { exit 0 }   # the second: check.ps1 was edited and is still slow
        $sess | Add-Member slow $checkId -Force; $sess | ConvertTo-Json | Set-Content $sessFile
        [Console]::Error.WriteLine("$what NOTHING was checked, and the hook leaves this project alone for a while (an hour, then a day) or until scripts/check.ps1 changes. If you changed code: run the check yourself in the background and wait for it before you say done, or say plainly that it was not checked. Offer the user to make the check faster (under 2 minutes).")
        exit 2
    }
    if ($verdict.slow -eq $checkId -and $verdict.at -and ((Get-Date) - [datetime]$verdict.at).TotalHours -lt $verdict.hours) { Stop-Slow 'scripts/check.ps1 takes over 2 minutes here.' }

    $key = Get-TreeKey
    if ($key -eq $verdict.key) {
        if ($verdict.ok) { exit 0 }
        Say "stop-check: scripts/check.ps1 already failed on this exact code and nothing changed since; not rerun."
    }

    try { $lock = [IO.FileStream]::new((Join-Path $stateDir "$repoId.lock"), 'OpenOrCreate', 'ReadWrite', 'None', 1, [IO.FileOptions]::DeleteOnClose) }
    catch { Say 'stop-check: another chat is running scripts/check.ps1 in this folder right now; not started a second time, so this turn was not checked.' }
    $log = Join-Path $stateDir "$repoId.log"; $errLog = "$log.err"
    $proc = Start-Process pwsh -ArgumentList '-NoProfile', '-NonInteractive', '-File', "`"$check`"" -WorkingDirectory $root `
        -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError $errLog
    if (-not $proc.WaitForExit($TimeoutMs)) {
        try { $proc.Kill($true) } catch {}
        @{ slow = $checkId; at = (Get-Date -Format o); hours = ($verdict.slow -eq $checkId ? 24 : 1) } | ConvertTo-Json | Set-Content $repoFile
        Stop-Slow 'scripts/check.ps1 ran over 2 minutes and was stopped.'
    }
    $code = $proc.ExitCode
    $tail = @((Get-Content $log -ErrorAction SilentlyContinue) + (Get-Content $errLog -ErrorAction SilentlyContinue)) | Select-Object -Last 40
    $after = Get-TreeKey
    # files changed during the run (another chat, a formatter): the verdict belongs to no tree, the next turn runs it again
    @{ key = ($after -eq $key ? $after : ''); ok = ($code -eq 0) } | ConvertTo-Json | Set-Content $repoFile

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
