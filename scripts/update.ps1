# Shows what a newer agent-playbook would change, and takes it only when you say so. Your files live in
# your config folder, outside this clone, so an update never touches them.
#   pwsh -File scripts/update.ps1                      look: incoming commits and the difference; changes nothing
#   pwsh -File scripts/update.ps1 -Apply -To <commit>   take exactly what you looked at
#   pwsh -File scripts/update.ps1 -Apply                unattended: show the same, then take the newest
# Then, if the install preview looks right: pwsh -File scripts/install.ps1.
# Hooks of switched-on expansions run straight from this clone: taking an update is the moment their new
# code becomes active, before any install. That is why the difference is shown first.
# -DryRun never takes anything, also with -Apply. Looking runs git fetch, which downloads the new commits
# into .git and leaves your files and the checked-out code as they are.
# -TargetHome is the home whose agent files are previewed and repaired.
param(
    [switch]$Apply,
    [string]$To,
    [switch]$DryRun,
    [string]$TargetHome = $HOME
)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\config.ps1')
$take = $Apply -and -not $DryRun

# Content based, not `git status`: with core.autocrlf a file that differs only in line endings shows
# as modified in status but has no diff.
$changes = @(git -C $repo diff --name-only) + @(git -C $repo diff --cached --name-only) + @(git -C $repo ls-files --others --exclude-standard) | Where-Object { $_ }
if ($LASTEXITCODE) { exit $LASTEXITCODE }
if ($changes) {
    "STOP - this playbook clone has local changes. Your own rules and files belong in your config folder's my/;"
    "move them there (or commit them on a branch if you maintain the playbook), then rerun."
    exit 1
}
git -C $repo fetch -q
if ($LASTEXITCODE) { "STOP - git fetch failed (no network, or the remote is gone?)."; exit 1 }
$head = git -C $repo rev-parse HEAD
$tip = git -C $repo rev-parse --verify -q '@{u}'
if ($LASTEXITCODE) { "STOP - the checked-out branch follows no remote branch (git checkout main, then rerun)."; exit 1 }
$target = $tip
if ($To) {
    $target = git -C $repo rev-parse --verify -q "$To^{commit}"
    if ($LASTEXITCODE) { "STOP - -To: no commit '$To' here."; exit 1 }
    git -C $repo merge-base --is-ancestor $target $tip
    if ($LASTEXITCODE) { "STOP - -To: '$To' is not a commit of the branch this clone follows."; exit 1 }
}
git -C $repo merge-base --is-ancestor $target $head
$upToDate = $LASTEXITCODE -eq 0
if (-not $upToDate) {
    git -C $repo merge-base --is-ancestor $head $target
    if ($LASTEXITCODE) { "STOP - this clone has commits of its own and the remote has others: an update cannot be taken without a merge."; exit 1 }

    "Incoming commits:"
    git -C $repo --no-pager log --oneline --no-decorate "$head..$target"
    ""
    "Files changed:"
    git -C $repo -c core.quotepath=off --no-pager diff --no-color --stat=100 $head $target
    ""
    # everything an agent reads or a machine runs; documentation and tests are in the list above only
    "Difference in the rules, agents, skills, settings and code that would be deployed or run from this clone:"
    git -C $repo -c core.quotepath=off --no-pager diff --no-color --no-ext-diff --no-textconv $head $target -- instructions agents skills starter examples expansions scripts
    ""
    # which of the changed expansions are switched on here
    $on = @()
    try {
        $list = Join-Path (Resolve-ConfigDir '' $TargetHome) 'expansions.txt'
        if (Test-Path $list) { $on = @(Get-Content $list | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^#' } | ForEach-Object { Resolve-ExpansionName $_ }) }
    } catch { }
    $hit = @(git -C $repo diff --name-only $head $target -- expansions | ForEach-Object { ($_ -split '/')[1] } | Select-Object -Unique | Where-Object { $on -contains $_ })
    if ($hit) { "Switched on here and changed by this update: $($hit -join ', ')." }
    # the hook entries in the agents' settings are copies made by enable, so an update does not renew them
    $stale = @($hit | Where-Object { git -C $repo diff --name-only $head $target -- "expansions/$_/settings.json" "expansions/$_/codex-hooks.json" "expansions/$_/antigravity-hooks.json" })
    if ($stale) { "Their entry in the settings of Claude Code, Codex or Antigravity changed too. After the update, renew it: $(($stale | ForEach-Object { "pwsh -File scripts/expansion.ps1 enable $_" }) -join '; '). If it stops, it names the value that differs; -Force replaces it, also when you had set it yourself." }
    "Hooks run straight from this clone: once the update is taken, their new code is active, also before install.ps1."
    if (-not $take) {
        "Nothing was changed. To take exactly this: pwsh -File scripts/update.ps1 -Apply -To $(git -C $repo rev-parse --short $target)"
    } else {
        git -C $repo merge -q --ff-only $target
        if ($LASTEXITCODE) { "STOP - git merge --ff-only failed; nothing was taken."; exit 1 }
        "Update taken: the clone is at $(git -C $repo rev-parse --short HEAD)."
    }
}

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
    if (-not $take) { "Would repair $f : expansions/backup -> expansions/config-backup (-Apply does it and keeps a .bak)"; continue }
    Copy-Item -LiteralPath $f -Destination "$f.bak" -Force
    [IO.File]::WriteAllText($f, $fixed, $utf8)
    "Repaired $f : expansions/backup -> expansions/config-backup (old file kept as $f.bak)"
}
if ($upToDate) { "Up to date with the playbook."; exit 0 }
if (-not $take) { exit 0 }
""
"What install.ps1 would change:"
& (Join-Path $PSScriptRoot 'install.ps1') -DryRun -TargetHome $TargetHome
if ($LASTEXITCODE) { exit $LASTEXITCODE }
"If that looks right: pwsh -File scripts/install.ps1 (it deploys the rules and copies changed agents and skills)."
