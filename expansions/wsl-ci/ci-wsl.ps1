# Local substitute for GitHub Actions CI: runs a project's own CI script on a clean copy of a
# commit inside WSL (Linux, case-sensitive files, the Node version from .nvmrc).
#   pwsh -File ci-wsl.ps1 [-Repo <path>] [-Ref HEAD] [-Script scripts/ci.sh] [-Project <name>] [-Distro <name>] [-WorkRoot <folder>]
# The commands are the project's: a committed shell script (default scripts/ci.sh) that the
# project's GitHub workflow calls too, so local and GitHub checks cannot drift apart.
#
# Layout (WorkRoot: -WorkRoot, else $env:AGENT_WORK_ROOT, else C:\dev\work):
#   WSL  ~/dev/work/<project>/repo.git           bare mirror, fetched from the Windows repo
#   WSL  ~/dev/work/<project>/runs/<sha>/        clean worktree of the commit under test
#   Win  <WorkRoot>\<project>\logs\ci-<date>-<sha>.log
# Cleanup: a green run deletes its worktree; a red run keeps it for debugging, and only the
# latest red worktree of a project is kept. Uncommitted changes are never tested: say so.
# One-time WSL setup: the base toolchain (build tools, nvm, rustup) comes from wsl-setup.ps1 in this folder;
# Node comes per project from .nvmrc (installed here); project-specific libraries (browsers) are the project's job.
param(
    [string]$Repo = (Get-Location).Path,
    [string]$Ref = 'HEAD',
    [string]$Script = 'scripts/ci.sh',
    [string]$Project,
    [string]$Distro,                                  # default: WSL's default distribution
    [string]$WorkRoot = $(if ($env:AGENT_WORK_ROOT) { $env:AGENT_WORK_ROOT } else { 'C:\dev\work' })
)
$ErrorActionPreference = 'Stop'
# git prints paths in UTF-8; read them as UTF-8 so non-ASCII folder names survive
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$top = git -C $Repo rev-parse --show-toplevel 2>$null
if ($LASTEXITCODE -or -not $top) { "STOP - $Repo is not a git repository."; exit 1 }
$sha = git -C $top rev-parse --verify --quiet $Ref 2>$null
if ($LASTEXITCODE -or -not $sha -or (git -C $top cat-file -t $sha) -ne 'commit') { "STOP - cannot resolve '$Ref' to a commit."; exit 1 }
$Script = $Script -replace '\\', '/'
git -C $top cat-file -e "${sha}:$Script" 2>$null
if ($LASTEXITCODE) { "STOP - $Script is not in commit $($sha.Substring(0,7)). Add the project's CI script (the one its workflow runs) first."; exit 1 }
if (-not $Project) {
    $origin = git -C $top remote get-url origin 2>$null
    $Project = if ($origin) { ($origin -split '[/:]')[-1] -replace '\.git$', '' } else { Split-Path $top -Leaf }
}
if ($Project -notmatch '^[A-Za-z0-9._-]+$') { "STOP - project name '$Project' must be ASCII (pass -Project)."; exit 1 }
$dirty = git -C $top status --porcelain
if ($dirty) { "NOTE - uncommitted changes in $top are NOT tested; testing commit $($sha.Substring(0,7))." }

# Windows path -> WSL path (done here, so non-ASCII folder names never pass through wsl.exe arguments)
$full = (Resolve-Path $top).Path
if ($full -notmatch '^([A-Za-z]):[\\/](.*)$') { "STOP - $full is not on a local drive."; exit 1 }
$src = '/mnt/' + $Matches[1].ToLower() + '/' + ($Matches[2] -replace '\\', '/')
$logDir = Join-Path $WorkRoot "$Project\logs"
New-Item -ItemType Directory -Force $logDir | Out-Null
$log = Join-Path $logDir ("ci-{0}-{1}.log" -f (Get-Date -Format 'yyyy-MM-dd-HHmm'), $sha.Substring(0, 7))
$logWsl = '/mnt/' + $log.Substring(0, 1).ToLower() + '/' + ($log.Substring(3) -replace '\\', '/')

$runner = @'
#!/bin/bash
set -uo pipefail
SRC='__SRC__'; SHA='__SHA__'; SCRIPT='__SCRIPT__'; P="$HOME/dev/work/__PROJECT__"; LOG='__LOG__'
exec > >(tee "$LOG") 2>&1
echo "ci-wsl: project __PROJECT__ commit $SHA script $SCRIPT ($(date -Is))"
git config --global --get-all safe.directory 2>/dev/null | grep -qxF "$SRC" || git config --global --add safe.directory "$SRC"
mkdir -p "$P/runs"
if [ ! -d "$P/repo.git" ]; then git init -q --bare "$P/repo.git" || exit 1; fi
git -C "$P/repo.git" fetch -q "$SRC" "$SHA" || { echo "ci-wsl: fetch failed"; exit 1; }
W="$P/runs/$SHA"
git -C "$P/repo.git" worktree remove --force "$W" 2>/dev/null; rm -rf "$W"
git -C "$P/repo.git" worktree add -q --detach "$W" "$SHA" || exit 1
cd "$W"
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
if [ -f .nvmrc ]; then
  command -v nvm >/dev/null || { echo "ci-wsl: .nvmrc found but nvm is not installed in WSL (one-time setup)"; exit 1; }
  nvm install >/dev/null && nvm use >/dev/null || exit 1
fi
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"
# Windows PATH leaks into WSL (npm from C:\Program Files resolves as "npm"): log where each tool comes from
for t in node npm cargo rustc; do echo "ci-wsl: $t -> $(command -v $t || echo none)"; done
command -v node >/dev/null && echo "ci-wsl: node $(node -v), npm $(npm -v)"
CI=true bash "$SCRIPT"
rc=$?
cd "$P"
if [ $rc -eq 0 ]; then
  git -C "$P/repo.git" worktree remove --force "$W"
else
  for d in "$P"/runs/*; do [ "$d" != "$W" ] && [ -d "$d" ] && git -C "$P/repo.git" worktree remove --force "$d" 2>/dev/null; done
  echo "ci-wsl: FAILED (exit $rc); worktree kept at $W"
fi
git -C "$P/repo.git" worktree prune
echo "ci-wsl: result $([ $rc -eq 0 ] && echo PASS || echo FAIL) for $SHA"
exit $rc
'@
# every value goes into a single-quoted bash string: escape ' as '\'' so no folder name can break out
$q = { param($v) $v.Replace("'", "'\''") }
$runner = $runner.Replace('__SRC__', (& $q $src)).Replace('__SHA__', $sha).Replace('__SCRIPT__', (& $q $Script)).Replace('__PROJECT__', $Project).Replace('__LOG__', (& $q $logWsl))
$tmpDir = Join-Path $WorkRoot "$Project\tmp"
New-Item -ItemType Directory -Force $tmpDir | Out-Null
$runnerPath = Join-Path $tmpDir "ci-wsl-$($sha.Substring(0,7)).sh"
[IO.File]::WriteAllText($runnerPath, ($runner -replace "`r`n", "`n"), [Text.UTF8Encoding]::new($false))
$runnerWsl = '/mnt/' + $runnerPath.Substring(0, 1).ToLower() + '/' + ($runnerPath.Substring(3) -replace '\\', '/')

# WSL can time out on a cold start: warm it up, retry once.
$d = if ($Distro) { @('-d', $Distro) } else { @() }
foreach ($i in 1, 2) { wsl.exe @d -e true 2>$null; if ($LASTEXITCODE -eq 0) { break } }
if ($LASTEXITCODE) { "STOP - WSL does not start. Try 'wsl --shutdown' and run again."; exit 1 }

wsl.exe @d -e bash $runnerWsl
$rc = $LASTEXITCODE
Remove-Item $runnerPath -ErrorAction SilentlyContinue
""
"Commit $($sha.Substring(0,7)): $(if ($rc -eq 0) { 'PASS' } else { "FAIL (exit $rc)" }). Log: $log"
exit $rc
