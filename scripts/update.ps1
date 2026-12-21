# Takes the latest agent-playbook into this clone and shows what the deploy would change.
# Your files live in your config folder, outside this clone, so an update never touches them.
#   pwsh -File scripts/update.ps1
# Then, if the preview looks right: pwsh -File scripts/install.ps1 (or deploy-instructions.ps1 for rules only).
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

$changes = git -C $repo status --porcelain
if ($LASTEXITCODE) { exit $LASTEXITCODE }
if ($changes) {
    "STOP - this playbook clone has local changes. Your own rules and files belong in your config folder's my/;"
    "move them there (or commit them on a branch if you maintain the playbook), then rerun."
    exit 1
}
$before = git -C $repo rev-parse HEAD
git -C $repo pull -q --ff-only
if ($LASTEXITCODE) { "STOP - git pull --ff-only failed (is this clone on a branch that diverged from origin?)."; exit 1 }
$after = git -C $repo rev-parse HEAD
if ($before -eq $after) { "Up to date with the playbook."; exit 0 }
"Playbook changes taken:"
git -C $repo log --oneline "$before..$after"
""
"What the deploy would change:"
& (Join-Path $PSScriptRoot 'deploy-instructions.ps1') -DryRun
if ($LASTEXITCODE) { exit $LASTEXITCODE }
"If that looks right: pwsh -File scripts/install.ps1 (it deploys the rules and copies changed agents and skills)."
