# Looks for a config folder you already have, so a setup can restore it instead of starting over.
#   pwsh -File scripts/find-config.ps1 [-TargetHome <folder>] [-NoGitHub]
# Checks, in order:
#   1. the pointer ~/.agent-playbook/config.json (a config folder on this machine);
#   2. a folder named agent-config next to this playbook clone;
#   3. with the GitHub CLI signed in: your PRIVATE repositories that hold my/setup.md (a config repo
#      made by this playbook), names with "config" first, at most 40 repositories looked at.
# Prints one line per find ("local: <folder>" or "github: <owner/name>") and a next step. Read only:
# it changes nothing. Exit 0 always; no find prints "none found".
param([string]$TargetHome = $HOME, [switch]$NoGitHub)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$found = [Collections.Generic.List[string]]::new()
function Test-Config([string]$dir) { $dir -and (Test-Path (Join-Path $dir 'my\setup.md')) }

$pointer = Join-Path $TargetHome '.agent-playbook\config.json'
if (Test-Path $pointer) {
    try { $c = (Get-Content $pointer -Raw | ConvertFrom-Json).configDir } catch { $c = $null }
    if (Test-Config $c) { $found.Add("local: $c (the pointer names it)") }
}
$sibling = Join-Path (Split-Path -Parent $repo) 'agent-config'
if ((Test-Config $sibling) -and -not ($found | Where-Object { $_ -like "local: $sibling*" })) { $found.Add("local: $sibling (next to the playbook clone)") }

if (-not $NoGitHub -and (Get-Command gh -ErrorAction SilentlyContinue)) {
    $null = gh auth status 2>&1
    if ($LASTEXITCODE -eq 0) {
        $list = gh repo list --limit 200 --json nameWithOwner,isPrivate 2>$null | ConvertFrom-Json
        $private = @($list | Where-Object isPrivate | ForEach-Object nameWithOwner | Sort-Object { if ($_ -match 'config') { 0 } else { 1 } }, { $_ } | Select-Object -First 40)
        foreach ($r in $private) {
            $null = gh api "repos/$r/contents/my/setup.md" --silent 2>$null
            if ($LASTEXITCODE -eq 0) { $found.Add("github: $r (private, has my/setup.md)") }
        }
    } else { 'note: gh is not signed in, GitHub not searched (gh auth login)' }
} elseif (-not $NoGitHub) { 'note: no GitHub CLI, GitHub not searched' }

if (-not $found.Count) { 'none found: set up a new config (scripts/init-config.ps1)'; exit 0 }
$found
$local = $found | Where-Object { $_ -like 'local:*' } | Select-Object -First 1
$gh = $found | Where-Object { $_ -like 'github:*' } | Select-Object -First 1
function Get-Target([string]$line) { ($line -replace '^\w+: ', '') -replace ' \(.*\)$', '' }
if ($local) { $dir = Get-Target $local; "next: pwsh -File scripts/restore.ps1 -ConfigDir `"$dir`" -DryRun" }
elseif ($gh) { $name = Get-Target $gh; "next: pwsh -File scripts/restore.ps1 -From https://github.com/$name.git -DryRun" }
exit 0
