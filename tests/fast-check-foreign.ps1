# Checks that expansions/fast-check/stop-check.ps1 does not run the check on other people's commits (a pull
# request from a fork, also amended, merged, picked or fetched as origin/pr/N) and does run it on the user's
# own ones (unpushed, amended, rebased, from another worktree). Throwaway repos and home.
# Run by CI and by hand: pwsh -File tests/fast-check-foreign.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$hook = Join-Path $repo 'expansions\fast-check\stop-check.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-ff-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeDir = Join-Path $root 'home'; $cfg = Join-Path $root 'agent-config'; $seed = Join-Path $root 'seed'
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Hook([string]$cwd, [bool]$active = $false, [string]$session = 's1') {
    $json = @{ session_id = $session; cwd = $cwd; stop_hook_active = $active } | ConvertTo-Json -Compress
    $env:AGENT_PLAYBOOK_TEST_HOME = $homeDir
    try { $script:out = ($json | pwsh -NoProfile -NonInteractive -File $hook 2>&1 | Out-String) } finally { Remove-Item Env:AGENT_PLAYBOOK_TEST_HOME }
    $LASTEXITCODE
}

try {
    New-Item -ItemType Directory -Force $homeDir, (Join-Path $seed 'scripts'), (Join-Path $seed 'src') | Out-Null
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfg -TargetHome $homeDir | Out-Null
    git -C $seed init -q
    Set-Content (Join-Path $seed 'src\a.txt') 'one'
    Set-Content (Join-Path $seed '.gitignore') 'out.log'
    Set-Content (Join-Path $seed 'scripts\check.ps1') 'Set-Content (Join-Path $PSScriptRoot ''..\out.log'') ''ran''; exit 0'
    git -C $seed add -A; git -C $seed -c user.name=t -c user.email=t@example.invalid commit -q -m init

    # someone else's commits: a contributor's clone plays the fork, origin is a bare repo
    $git = { git -c user.name=me -c user.email=me@example.invalid @args; if ($LASTEXITCODE) { throw "git $args" } }
    $origin = Join-Path $root 'origin.git'; $mine = Join-Path $root 'mine'; $fork = Join-Path $root 'fork'
    $ran = Join-Path $mine 'out.log'
    function Ran { $r = Test-Path $ran; Remove-Item $ran -ErrorAction SilentlyContinue; $r }
    & $git clone -q --bare $seed $origin; & $git clone -q $origin $mine; & $git clone -q $origin $fork
    & $git -C $mine config user.email me@example.invalid; & $git -C $mine config user.name me
    Set-Content (Join-Path $cfg 'fast-check-allow.txt') $mine
    Check ((Hook $mine) -eq 0 -and (Ran)) 'a clean clone of origin: runs'
    Set-Content (Join-Path $mine 'src\a.txt') 'mine'; & $git -C $mine commit -qam 'my work'
    Check ((Hook $mine) -eq 0 -and (Ran)) 'my own unpushed commit: runs'
    & $git -C $mine commit -q --amend -m 'my work, amended'
    & $git -C $mine commit -q --allow-empty -m 'second'
    Check ((Hook $mine) -eq 0 -and (Ran)) 'my amended commit: runs'
    # the fork changes only a file the check reads, not check.ps1 itself
    Set-Content (Join-Path $fork 'src\a.txt') 'theirs'
    git -C $fork -c user.name=x -c user.email=x@example.invalid commit -qam 'fork: change'
    $base = git -C $mine rev-parse origin/HEAD
    & $git -C $mine fetch -q $fork 'HEAD:pr-1'; & $git -C $mine checkout -q pr-1
    Check ((Hook $mine) -eq 0 -and -not (Ran) -and $script:out -match 'check skipped') 'a pull request from a fork: skipped, and says so'
    Check ((Hook $mine) -eq 0 -and -not (Ran) -and -not $script:out.Trim()) 'same commit again: still skipped, silently'
    Check ((Hook $mine $false 's2') -eq 0 -and -not (Ran) -and $script:out -match 'check skipped') 'a new session: says it again'
    & $git -C $mine commit -q --allow-empty -m 'mine on top'
    Check ((Hook $mine) -eq 0 -and -not (Ran)) 'my commit on top of theirs: still skipped'
    & $git -C $mine checkout -q -B amended "pr-1~1"; & $git -C $mine commit -q --amend -m 'reworded'
    Check ((Hook $mine) -eq 0 -and -not (Ran)) 'their commit amended by me: still skipped'
    & $git -C $mine checkout -q -B ff $base; & $git -C $mine merge -q --ff-only 'pr-1~1'
    Check ((Hook $mine) -eq 0 -and -not (Ran)) 'their commit fast-forwarded into my branch: still skipped'
    & $git -C $mine checkout -q -B picked $base; & $git -C $mine commit -q --allow-empty -m 'own'; & $git -C $mine cherry-pick 'pr-1~1' | Out-Null
    Check ((Hook $mine) -eq 0 -and -not (Ran)) 'their commit cherry-picked: still skipped'
    & $git -C $mine checkout -q -B merged $base; & $git -C $mine commit -q --allow-empty -m 'own 2'; & $git -C $mine merge -q --no-edit 'pr-1~1' | Out-Null
    Check ((Hook $mine) -eq 0 -and -not (Ran)) 'their branch merged into mine: still skipped'
    & $git -C $mine update-ref refs/remotes/origin/pr/1 'pr-1~1'; & $git -C $mine checkout -q --detach 'pr-1~1'
    Check ((Hook $mine) -eq 0 -and -not (Ran)) 'fetched as origin/pr/1: still skipped'
    & $git -C $mine update-ref -d refs/remotes/origin/pr/1
    & $git -C $mine push -q origin 'pr-1~1:refs/heads/accepted'
    Check ((Hook $mine) -eq 0 -and (Ran)) 'pushed to a branch of origin: runs'
    $wt = Join-Path $root 'mine-wt'
    & $git -C $mine worktree add -q -b topic $wt $base; Set-Content (Join-Path $wt 'src\a.txt') 'topic'; & $git -C $wt commit -qam 'in a worktree'
    & $git -C $mine checkout -q --detach topic
    Check ((Hook $mine) -eq 0 -and (Ran)) 'my commit made in another worktree: runs'
    & $git -C $mine checkout -q -B rebased $base; Set-Content (Join-Path $mine 'src\c.txt') 'c'; & $git -C $mine add -A; & $git -C $mine commit -q -m 'to move'; & $git -C $mine rebase -q --force-rebase --onto origin/accepted $base | Out-Null
    Check ((Hook $mine) -eq 0 -and (Ran)) 'my commits rebased by me: runs'
    # git pull writes its own words into the reflog: "pull: Merge made by", "pull --rebase (pick)"
    foreach ($how in '--no-rebase', '--rebase') {
        & $git -C $mine checkout -q -B "pull$how" $base; Set-Content (Join-Path $mine 'src\d.txt') $how; & $git -C $mine add -A; & $git -C $mine commit -q -m 'before the pull'
        & $git -C $mine pull -q --no-edit $how origin accepted
        Check ((Hook $mine) -eq 0 -and (Ran)) "my commit after git pull $how`: runs"
    }
    & $git -C $mine checkout -q -B pulled-pr $base; & $git -C $mine commit -q --allow-empty -m 'own 3'
    git -C $fork -c user.name=x -c user.email=x@example.invalid commit -q --allow-empty -m 'fork: more'
    & $git -C $mine pull -q --no-edit --no-rebase $fork HEAD
    Check ((Hook $mine) -eq 0 -and -not (Ran)) 'their branch pulled into mine: still skipped'
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
