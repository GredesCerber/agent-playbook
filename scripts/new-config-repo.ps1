# Turns your clone of agent-playbook into YOUR private config repository on GitHub.
#   git clone https://github.com/GredesCerber/agent-playbook.git agent-config
#   cd agent-config
#   pwsh -File scripts/new-config-repo.ps1 [-Name agent-config] [-DryRun]
# What it does:
#   1. renames the remote "origin" (the public playbook) to "playbook" and disables pushing to it;
#   2. creates <you>/<Name> on GitHub as a PRIVATE repository and pushes the playbook into it
#      (shared history, so later playbook updates merge with scripts/update.ps1);
#   3. checks that GitHub reports the new repository as PRIVATE, and stops if not;
#   4. installs the pre-push lock (scripts/hooks/pre-push): pushes go only to origin, and only
#      while GitHub reports it PRIVATE;
#   5. only then adds your personal folder my/ (setup.md, rules.md, projects.md, DEVLOG.md)
#      from the templates, commits and pushes it to your private repository.
# Needs: git and the GitHub CLI (gh), signed in (gh auth login).
param([string]$Name = 'agent-config', [switch]$DryRun)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo

function Invoke-Step([string]$what, [scriptblock]$action) {
    if ($DryRun) { "would: $what"; return }
    "$what"
    & $action
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "failed: $what" }
}

# Preconditions
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { "STOP - install the GitHub CLI (gh) and run 'gh auth login' first."; exit 1 }
gh auth status *> $null
if ($LASTEXITCODE -ne 0) { "STOP - run 'gh auth login' first."; exit 1 }
if (Test-Path (Join-Path $repo 'my')) { "STOP - my/ already exists: this clone already is a config repository."; exit 1 }
if (git status --porcelain) { "STOP - commit or stash your changes first (git status is not clean)."; exit 1 }
$remotes = @(git remote)
if ($remotes -contains 'playbook') { "STOP - a 'playbook' remote already exists: this clone was set up before."; exit 1 }
$originUrl = if ($remotes -contains 'origin') { git remote get-url origin } else { '' }
if ($originUrl -notmatch 'agent-playbook') { "STOP - 'origin' should be the public agent-playbook (it is '$originUrl'). Run this in a fresh clone of agent-playbook."; exit 1 }

$owner = gh api user --jq .login
"Creating the private repository $owner/$Name from this clone."

Invoke-Step "rename remote origin -> playbook, disable pushing to it" {
    git remote rename origin playbook
    git remote set-url --push playbook DISABLED
}
Invoke-Step "create $owner/$Name (private) and push" {
    gh repo create $Name --private --source . --remote origin --push
}
if (-not $DryRun) {
    $visibility = gh repo view "$owner/$Name" --json visibility --jq .visibility
    if ($visibility -ne 'PRIVATE') { "STOP - GitHub reports $owner/$Name as '$visibility', not PRIVATE. Nothing personal was added. Fix the visibility on GitHub before going on."; exit 1 }
    "checked: $owner/$Name is PRIVATE"
}
Invoke-Step "install the pre-push lock" {
    Copy-Item (Join-Path $repo 'scripts\hooks\pre-push') (Join-Path $repo '.git\hooks\pre-push') -Force
}

Invoke-Step "add my/ from the templates, commit and push to $owner/$Name" {
    $my = Join-Path $repo 'my'
    New-Item -ItemType Directory -Force $my | Out-Null
    Copy-Item (Join-Path $repo 'examples\my-setup.template.md') (Join-Path $my 'setup.md')
    Copy-Item (Join-Path $repo 'examples\my-rules.template.md') (Join-Path $my 'rules.md')
    Copy-Item (Join-Path $repo 'examples\projects.template.md') (Join-Path $my 'projects.md')
    Set-Content (Join-Path $my 'DEVLOG.md') "# Changes to my agent setup`n`nNewest first. One entry per change: date, what changed and where, why in one line.`n`n## $(Get-Date -Format yyyy-MM-dd) - Created from agent-playbook`n" -NoNewline
    git add my
    git commit -q -m "Add my setup (to fill in)"
    git push -q origin HEAD
}

""
"Your agent-config is PRIVATE and holds personal data. Never make it public, never fork or mirror it publicly."
"Done. Next:"
"  1. Fill in my/setup.md (and my/projects.md if you want a projects map), commit and push."
"  2. pwsh -File scripts/install.ps1 -StarterDir <your starter folder> -DryRun, then without -DryRun."
"  3. Later, to take playbook updates: pwsh -File scripts/update.ps1"
