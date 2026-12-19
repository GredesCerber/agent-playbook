# Installs agent-playbook into your home folder (Windows, PowerShell 7).
#   pwsh -File scripts/install.ps1 [-StarterDir <folder>] [-DryRun] [-Force]
# What it does:
#   agents/claude/*.md          -> ~/.claude/agents/
#   agents/codex/*.toml         -> ~/.codex/agents/
#   skills/project-handoff/     -> ~/.claude/skills/project-handoff/ and ~/.agents/skills/project-handoff/ (Codex)
#   statusline/statusline.js    -> ~/.claude/statusline.js
#   then runs deploy-instructions.ps1 (global CLAUDE.md / AGENTS.md from instructions/ + my/setup.md, starter folder)
#   and prints the settings to merge into ~/.claude/settings.json.
# It never edits settings.json. A file that exists and differs is left alone unless -Force
# (then the old copy is kept as <file>.bak).
param([string]$StarterDir, [switch]$DryRun, [switch]$Force, [string]$TargetHome = $HOME, [string]$MyDir)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$homeDir = $TargetHome

function Copy-One([string]$src, [string]$dst) {
    if ((Test-Path $dst) -and ((Get-FileHash $src).Hash -eq (Get-FileHash $dst).Hash)) { "  same     $dst"; return }
    if ((Test-Path $dst) -and -not $Force) { "  SKIPPED  $dst (exists and differs; rerun with -Force to replace, old copy kept as .bak)"; return }
    if ($DryRun) { "  would copy $dst"; return }
    New-Item -ItemType Directory -Force (Split-Path $dst -Parent) | Out-Null
    if (Test-Path $dst) { Copy-Item $dst "$dst.bak" -Force }
    Copy-Item $src $dst -Force
    "  copied   $dst"
}

"Agents:"
Get-ChildItem (Join-Path $repo 'agents\claude') -Filter *.md | ForEach-Object { Copy-One $_.FullName (Join-Path $homeDir ".claude\agents\$($_.Name)") }
Get-ChildItem (Join-Path $repo 'agents\codex') -Filter *.toml | ForEach-Object { Copy-One $_.FullName (Join-Path $homeDir ".codex\agents\$($_.Name)") }

"Skill project-handoff:"
$skillSrc = Join-Path $repo 'skills\project-handoff'
foreach ($root in '.claude\skills', '.agents\skills') {
    Get-ChildItem $skillSrc -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($skillSrc.Length + 1)
        Copy-One $_.FullName (Join-Path $homeDir "$root\project-handoff\$rel")
    }
}

"Status line:"
Copy-One (Join-Path $repo 'statusline\statusline.js') (Join-Path $homeDir '.claude\statusline.js')

# Lock 2: in a private config repository (it has my/), install the pre-push check.
$gitDir = Join-Path $repo '.git'
if ((Test-Path (Join-Path $repo 'my')) -and (Test-Path $gitDir)) {
    "Push lock:"
    Copy-One (Join-Path $repo 'scripts\hooks\pre-push') (Join-Path $gitDir 'hooks\pre-push')
}

"Global instructions:"
$deployArgs = @{ TargetHome = $TargetHome }
if ($MyDir) { $deployArgs.MyDir = $MyDir }
if ($StarterDir) { $deployArgs.StarterDir = $StarterDir }
if ($DryRun) { $deployArgs.DryRun = $true }
& (Join-Path $PSScriptRoot 'deploy-instructions.ps1') @deployArgs
$deployStatus = $LASTEXITCODE

$homeFwd = $homeDir -replace '\\', '/'
$snippet = (Get-Content (Join-Path $repo 'examples\settings.snippet.json') -Raw) -replace '<HOME>', $homeFwd
""
"Merge these keys into $homeDir\.claude\settings.json (the script does not edit it):"
$snippet
"Optional, Windows only: examples\hooks.cleanup-mcp.json stops leftover chrome-devtools MCP servers (replace <PLAYBOOK> with $($repo -replace '\\', '/'))."
if ($deployStatus -ne 0) { "Instructions were NOT deployed (see the message above). Fix it and run scripts\deploy-instructions.ps1."; exit $deployStatus }
