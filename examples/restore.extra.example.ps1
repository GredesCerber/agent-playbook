# Example of <config>/my/restore.extra.ps1: the personal part of your restore.
# scripts/restore.ps1 runs it last, in its own pwsh, with these parameters. Print what you do;
# exit non-zero when something failed (the restore then reports it). Respect -DryRun.
param([string]$ConfigDir, [string]$TargetHome = $HOME, [string]$PlaybookDir, [switch]$DryRun)
$ErrorActionPreference = 'Stop'
$would = if ($DryRun) { 'would ' } else { '' }

# Tools you always want (winget ids).
foreach ($id in @('Git.Git', 'GitHub.cli')) {
    if (winget list --id $id -e 2>$null | Select-String $id) { "ok: $id"; continue }
    "${would}install $id"
    if (-not $DryRun) { winget install --id $id -e --silent --accept-source-agreements --accept-package-agreements }
}

# Claude Code MCP servers you use (user scope).
# if (-not $DryRun) { claude mcp add context7 --scope user -- npx -y @upstash/context7-mcp }

exit 0