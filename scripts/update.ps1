# Takes the latest agent-playbook into this clone and shows what the deploy would change.
# Your files live in your config folder, outside this clone, so an update never touches them.
#   pwsh -File scripts/update.ps1
# Then, if the preview looks right: pwsh -File scripts/install.ps1 (or deploy-instructions.ps1 for rules only).
# -DryRun only reports the hook repair below; -TargetHome is the home whose agent files are repaired.
param(
    [switch]$DryRun,
    [string]$TargetHome = $HOME
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

# Content based, not `git status`: with core.autocrlf a file that differs only in line endings shows
# as modified in status but has no diff.
$changes = @(git -C $repo diff --name-only) + @(git -C $repo diff --cached --name-only) + @(git -C $repo ls-files --others --exclude-standard) | Where-Object { $_ }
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

# The expansion 'backup' was renamed 'config-backup': hooks enabled earlier name a script that no
# longer exists, so the async Stop hook fails silently. Point them at the new folder.
$utf8 = [Text.UTF8Encoding]::new($false)
foreach ($rel in '.claude\settings.json', '.codex\hooks.json') {
    $f = Join-Path $TargetHome $rel
    if (-not (Test-Path -LiteralPath $f)) { continue }
    $text = [IO.File]::ReadAllText($f, $utf8)
    $fixed = [regex]::Replace($text, 'expansions(\\\\|\\|/)backup(\\\\|\\|/)', 'expansions$1config-backup$2')
    if ($fixed -eq $text) { continue }
    try { $null = $fixed | ConvertFrom-Json } catch { "WARNING - $f has a stale expansions/backup hook, but the repaired text is not valid JSON; left unchanged."; continue }
    if ($DryRun) { "Would repair $f : expansions/backup -> expansions/config-backup (backup kept as .bak)"; continue }
    Copy-Item -LiteralPath $f -Destination "$f.bak" -Force
    [IO.File]::WriteAllText($f, $fixed, $utf8)
    "Repaired $f : expansions/backup -> expansions/config-backup (old file kept as $f.bak)"
}
if ($before -eq $after) { "Up to date with the playbook."; exit 0 }
"Playbook changes taken:"
git -C $repo log --oneline "$before..$after"
""
"What the deploy would change:"
& (Join-Path $PSScriptRoot 'deploy-instructions.ps1') -DryRun -TargetHome $TargetHome
if ($LASTEXITCODE) { exit $LASTEXITCODE }
"If that looks right: pwsh -File scripts/install.ps1 (it deploys the rules and copies changed agents and skills)."
