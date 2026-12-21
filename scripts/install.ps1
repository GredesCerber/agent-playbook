# Installs agent-playbook plus your config folder into your home folder (Windows, PowerShell 7).
#   pwsh -File scripts/install.ps1 [-StarterDir <folder>] [-ConfigDir <folder>] [-DryRun] [-Force]
# Run scripts/init-config.ps1 once first: it creates the config folder and the pointer this uses.
# What it does:
#   agents/claude/*.md  (a same-named file in <config>/my/agents/claude/ wins; extra files there are added) -> ~/.claude/agents/
#   agents/codex/*.toml (a same-named file in <config>/my/agents/codex/ wins; extra files there are added)  -> ~/.codex/agents/
#   skills/<name>/      (a same-named folder in <config>/my/skills/ wins; extra skills there are added)
#                       -> ~/.claude/skills/<name>/ and ~/.agents/skills/<name>/ (Codex)
#   then runs deploy-instructions.ps1 (global CLAUDE.md / AGENTS.md, starter folder)
#   and prints the settings to merge into ~/.claude/settings.json.
# It never edits settings.json. A file that exists and differs is left alone unless -Force
# (then the old copy is kept as <file>.bak).
param([string]$StarterDir, [switch]$DryRun, [switch]$Force, [string]$TargetHome = $HOME, [string]$ConfigDir)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$homeDir = $TargetHome
. (Join-Path $PSScriptRoot 'lib\config.ps1')
try { $ConfigDir = Resolve-ConfigDir $ConfigDir $TargetHome } catch { "STOP - $($_.Exception.Message)"; exit 1 }
$my = Join-Path $ConfigDir 'my'
"Config folder: $ConfigDir"

function Copy-One([string]$src, [string]$dst) {
    if ((Test-Path $dst) -and ((Get-FileHash $src).Hash -eq (Get-FileHash $dst).Hash)) { "  same     $dst"; return }
    if ((Test-Path $dst) -and -not $Force) { "  SKIPPED  $dst (exists and differs; rerun with -Force to replace, old copy kept as .bak)"; return }
    if ($DryRun) { "  would copy $dst"; return }
    New-Item -ItemType Directory -Force (Split-Path $dst -Parent) | Out-Null
    if (Test-Path $dst) { Copy-Item $dst "$dst.bak" -Force }
    Copy-Item $src $dst -Force
    "  copied   $dst"
}

# Playbook files, with whole-file overrides and additions from my/: name -> source path.
function Get-Layered([string]$playbookDir, [string]$myDir, [string]$filter) {
    $set = [ordered]@{}
    foreach ($d in $playbookDir, $myDir) {
        if (Test-Path $d) { Get-ChildItem $d -Filter $filter -File | ForEach-Object { $set[$_.Name] = $_.FullName } }
    }
    $set
}

"Agents:"
foreach ($a in @(@{ Src = 'claude'; Filter = '*.md'; Dst = '.claude\agents' }, @{ Src = 'codex'; Filter = '*.toml'; Dst = '.codex\agents' })) {
    $files = Get-Layered (Join-Path $repo "agents\$($a.Src)") (Join-Path $my "agents\$($a.Src)") $a.Filter
    foreach ($name in $files.Keys) {
        $tag = if ($files[$name].StartsWith($my, [StringComparison]::OrdinalIgnoreCase)) { ' (yours)' } else { '' }
        (Copy-One $files[$name] (Join-Path $homeDir "$($a.Dst)\$name")) + $tag
    }
}

"Skills:"
$skills = [ordered]@{}
foreach ($d in (Join-Path $repo 'skills'), (Join-Path $my 'skills')) {
    if (Test-Path $d) { Get-ChildItem $d -Directory | ForEach-Object { $skills[$_.Name] = $_.FullName } }
}
foreach ($skill in $skills.Keys) {
    $skillSrc = $skills[$skill]
    foreach ($root in '.claude\skills', '.agents\skills') {
        Get-ChildItem $skillSrc -Recurse -File | ForEach-Object {
            $rel = $_.FullName.Substring($skillSrc.Length + 1)
            Copy-One $_.FullName (Join-Path $homeDir "$root\$skill\$rel")
        }
    }
}

"Global instructions:"
$deployArgs = @{ TargetHome = $TargetHome; Force = $Force; ConfigDir = $ConfigDir }
if ($StarterDir) { $deployArgs.StarterDir = $StarterDir }
if ($DryRun) { $deployArgs.DryRun = $true }
& (Join-Path $PSScriptRoot 'deploy-instructions.ps1') @deployArgs
$deployStatus = $LASTEXITCODE

$homeFwd = $homeDir -replace '\\', '/'
$snippet = (Get-Content (Join-Path $repo 'examples\settings.snippet.json') -Raw).Replace('<HOME>', $homeFwd)
""
"Merge these keys into $homeDir\.claude\settings.json (the script does not edit it):"
$snippet
"Optional expansions (status line, MCP cleanup and more): see expansions\; each README says how to switch it on."
if ($deployStatus -ne 0) { "Instructions were NOT deployed (see the message above). Fix it and run scripts\deploy-instructions.ps1."; exit $deployStatus }
