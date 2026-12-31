# Turns your config folder into a git repository with a PRIVATE GitHub remote, so the backup
# expansion has somewhere safe to push.
#   pwsh -File expansions/config-backup/make-private-repo.ps1 [-Name agent-config] [-DryRun] [-ConfigDir <folder>]
# What it does:
#   1. git init in the config folder, if it is not a repository yet;
#   2. creates <you>/<Name> on GitHub as a PRIVATE repository and adds it as "origin"
#      (when origin already exists it must be PRIVATE, or this stops);
#   3. checks that GitHub reports it as PRIVATE, and stops if not;
#   4. installs the pre-push lock (expansions/config-backup/pre-push) into the config repo's .git/hooks:
#      pushes go only to origin, and only while GitHub reports it PRIVATE;
#   5. only then makes the first backup (backup.ps1 -Force): secret scan, commit, push.
# Refuses when the config folder is inside the playbook clone (the playbook is public).
# Needs: git and the GitHub CLI (gh), signed in (gh auth login).
param([string]$Name = 'agent-config', [switch]$DryRun, [string]$ConfigDir, [string]$TargetHome = $HOME)
if (-not (& (Join-Path $PSScriptRoot '..\..\scripts\lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
. (Join-Path $here '..\..\scripts\lib\config.ps1')

function Stop-Here([string]$why) { "STOP - $why"; exit 1 }
function Invoke-Step([string]$what, [scriptblock]$action) {
    if ($DryRun) { "would: $what"; return }
    "$what"
    & $action
}

try { $cfg = Resolve-ConfigDir $ConfigDir $TargetHome } catch { Stop-Here $_.Exception.Message }
$playbook = Get-FullPath (Split-Path -Parent (Split-Path -Parent $here))
if (Test-Inside $cfg $playbook) { Stop-Here "the config folder must be outside the playbook clone ($playbook): the playbook is public." }
if ($Name -notmatch '^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$') { Stop-Here 'use a repository name without an owner or path.' }
# backup.ps1 and the push lock take any address with these words for the public playbook
if ($Name -match 'agent-playbook') { Stop-Here "choose a name without 'agent-playbook' in it (for example agent-config): the backup would take '$Name' for the public playbook and refuse it." }

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { Stop-Here "install the GitHub CLI (gh) and run 'gh auth login' first." }
gh auth status *> $null
if ($LASTEXITCODE -ne 0) { Stop-Here "run 'gh auth login' first." }

# The folder must be the root of its own repository, never a subfolder of some other one.
$isRepo = Test-Path (Join-Path $cfg '.git')
if (-not $isRepo) {
    $outer = (git -C $cfg rev-parse --show-toplevel 2>$null) -join ''
    if ($outer) { Stop-Here "$cfg is inside another git repository ($outer). Use a folder of its own." }
}
$origin = ''
if ($isRepo) { $origin = (git -C $cfg remote get-url origin 2>$null) -join '' }
if ($origin -match 'agent-playbook') { Stop-Here "origin is the public playbook ($origin). This folder must not push there." }

$hookPath = $null
if ($isRepo) {
    $hookPath = (git -C $cfg rev-parse --path-format=absolute --git-path hooks/pre-push) -join ''
    if ($hookPath -ne ("$cfg/.git/hooks/pre-push" -replace '\\', '/')) {
        Stop-Here "cannot install the push lock safely (hooks path $hookPath). Check core.hooksPath and use a regular repository."
    }
}
$lockSrc = Join-Path $here 'pre-push'
$lockText = ([IO.File]::ReadAllText($lockSrc)) -replace "`r", ''     # the hook is a shell script: LF only
if ($hookPath -and (Test-Path -LiteralPath $hookPath)) {
    if (([IO.File]::ReadAllText($hookPath) -replace "`r", '') -ne $lockText) { Stop-Here "a different pre-push hook already exists ($hookPath). Review it, remove it if it is not needed, and run again." }
}

# An existing origin must be PRIVATE already; its owner/name is then reused.
$slug = $null
if ($origin) {
    $vis = gh repo view $origin --json visibility --jq .visibility 2>$null
    if ($LASTEXITCODE -ne 0 -or $vis -cne 'PRIVATE') { Stop-Here "origin ($origin) is reported as '$vis', not PRIVATE. Nothing was changed. Make it private on GitHub first." }
    "origin $origin is PRIVATE: reusing it."
} else {
    $owner = gh api user --jq .login
    if ($LASTEXITCODE -or -not $owner) { throw 'Cannot determine the GitHub login.' }
    $slug = "$owner/$Name"
    if ($slug -match 'agent-playbook') { Stop-Here "the backup refuses every address with 'agent-playbook' in it, and your GitHub name has it ($slug)." }
    "Creating the private repository $slug from $cfg."
}

if (-not $isRepo) {
    Invoke-Step "git init $cfg" {
        git -C $cfg init -q
        if ($LASTEXITCODE) { throw 'git init failed.' }
    }
}
if (-not $origin) {
    Invoke-Step "create $slug (private) and add it as origin" {
        gh repo create $Name --private --source $cfg --remote origin
        if ($LASTEXITCODE) { throw 'gh repo create failed.' }
    }
    if (-not $DryRun) {
        $vis = gh repo view $slug --json visibility --jq .visibility
        if ($LASTEXITCODE -or $vis -cne 'PRIVATE') { Stop-Here "GitHub reports $slug as '$vis', not PRIVATE. Nothing was pushed. Fix the visibility on GitHub before going on." }
        "checked: $slug is PRIVATE"
    }
}
Invoke-Step 'install the pre-push lock' {
    # checked again here: a fresh repository only exists now, and a global core.hooksPath would
    # otherwise put the lock into a shared hooks folder used by every repository
    $hp = (git -C $cfg rev-parse --path-format=absolute --git-path hooks/pre-push) -join ''
    if ($hp -ne ("$cfg/.git/hooks/pre-push" -replace '\\', '/')) { throw "cannot install the push lock safely (hooks path $hp). Check core.hooksPath (also the global one) and use a regular repository." }
    if ((Test-Path -LiteralPath $hp) -and (([IO.File]::ReadAllText($hp) -replace "`r", '') -ne $lockText)) { throw "a different pre-push hook already exists ($hp). Review it first." }
    New-Item -ItemType Directory -Force (Split-Path $hp) | Out-Null
    [IO.File]::WriteAllText($hp, $lockText, [Text.UTF8Encoding]::new($false))
}
Invoke-Step 'first backup: secret scan, commit, push' {
    & pwsh -NoProfile -NonInteractive -File (Join-Path $here 'backup.ps1') -Force -ConfigDir $cfg -TargetHome $TargetHome
    if ($LASTEXITCODE) { throw "the first backup failed (see $cfg\.sync-failed). Nothing is lost: fix the cause and run backup.ps1 -Force." }
}

if ($DryRun) { exit 0 }
""
"Your config repository is PRIVATE and holds personal data. Never make it public, never fork or mirror it publicly."
"Next: pwsh -File scripts/expansion.ps1 enable config-backup"
