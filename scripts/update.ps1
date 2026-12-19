# Takes the latest agent-playbook into your private config repository and shows what the
# deploy would change. Your own files in my/ never conflict: the playbook does not ship them.
#   pwsh -File scripts/update.ps1
# Then, if the preview looks right: pwsh -File scripts/deploy-instructions.ps1 (and git push).
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo

if (-not (@(git remote) -contains 'playbook')) { "STOP - no 'playbook' remote. Run scripts/new-config-repo.ps1 first."; exit 1 }
$changes = git status --porcelain
if ($LASTEXITCODE) { exit $LASTEXITCODE }
if ($changes) { "STOP - commit or stash your changes first (git status is not clean)."; exit 1 }

git fetch -q playbook refs/heads/main
if ($LASTEXITCODE) { exit $LASTEXITCODE }
$incoming = git log --oneline HEAD..FETCH_HEAD
if ($LASTEXITCODE) { exit $LASTEXITCODE }
if (-not $incoming) { "Up to date with the playbook."; exit 0 }
"Playbook changes to take:"
$incoming

git merge --no-edit FETCH_HEAD
if ($LASTEXITCODE -ne 0) {
    "STOP - the merge has conflicts (in files you edited outside my/). Resolve them, commit, then run scripts/deploy-instructions.ps1 -DryRun."
    "Tip: keep your additions in my/rules.md instead of editing instructions/, so this does not happen again."
    exit 1
}
""
"Merged. What the deploy would change:"
& (Join-Path $PSScriptRoot 'deploy-instructions.ps1') -DryRun
if ($LASTEXITCODE) { exit $LASTEXITCODE }
"If that looks right: pwsh -File scripts/deploy-instructions.ps1, re-run scripts/install.ps1 if agents or skills changed, and git push."
