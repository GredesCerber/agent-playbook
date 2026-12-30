# Creates your config folder: a PRIVATE folder next to this playbook clone that holds everything
# that is yours (my/), and points the playbook scripts at it.
#   pwsh -File scripts/init-config.ps1 [-ConfigDir <folder>] [-DryRun]
# Default folder: agent-config next to the playbook clone (for example C:\dev\agent-playbook and
# C:\dev\agent-config). The playbook clone stays untouched: update it with scripts/update.ps1.
# What it does:
#   1. creates <ConfigDir>\my\ from the templates: setup.md (fill it in), rules.md, rules.claude.md,
#      rules.codex.md, rules.antigravity.md, rules.local.md, projects.md, DEVLOG.md, and empty agents\ and skills\ folders for whole-file overrides;
#   2. writes the pointer <home>\.agent-playbook\config.json, so every script finds the folder.
# It never creates a GitHub repository. To back the folder up, see the config-backup expansion.
param([string]$ConfigDir, [switch]$DryRun, [switch]$Force, [string]$TargetHome = $HOME)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\config.ps1')

if (-not $ConfigDir) { $ConfigDir = Join-Path (Split-Path -Parent $repo) 'agent-config' }
$ConfigDir = Get-FullPath $ConfigDir
$repoFull = Get-FullPath $repo
if (Test-Inside $ConfigDir $repoFull) {
    "STOP - the config folder must be outside the playbook clone ($repoFull): the playbook is public."; exit 1
}
$my = Join-Path $ConfigDir 'my'
$pointer = Get-PointerPath $TargetHome

function Step([string]$what, [scriptblock]$action) { if ($DryRun) { "would: $what" } else { & $action; "done: $what" } }

# Each file is created only when missing, so a rerun (or a my/ you started by hand) never loses anything.
$devlog = "# Changes to my agent setup`n`nNewest first. One entry per change: date, what changed and where, why in one line.`n`n## $(Get-Date -Format yyyy-MM-dd) - Created from agent-playbook`n"
$files = [ordered]@{
    'setup.md'        = @{ Template = 'examples\my-setup.template.md' }
    'rules.md'        = @{ Template = 'examples\my-rules.template.md' }
    'projects.md'     = @{ Template = 'examples\projects.template.md' }
    'rules.claude.md' = @{ Text = "<!-- Optional. Your rules for Claude Code only; appended after the playbook's Claude part. -->`n" }
    'rules.codex.md'  = @{ Text = "<!-- Optional. Your rules for Codex only; appended after the playbook's Codex part. -->`n" }
    'rules.antigravity.md' = @{ Text = "<!-- Optional. Your rules for Antigravity only; appended after the playbook's Antigravity part. -->`n" }
    'rules.local.md'  = @{ Text = "<!-- Optional. Your rules for a local model only. It gets no other rules of yours: keep them few and short. -->`n" }
    'DEVLOG.md'       = @{ Text = $devlog }
}
foreach ($dir in 'agents\claude', 'agents\codex', 'agents\antigravity', 'skills') {
    $d = Join-Path $my $dir
    if (-not (Test-Path $d)) { Step "create $d" { New-Item -ItemType Directory -Force $d | Out-Null } }
}
foreach ($name in $files.Keys) {
    $dst = Join-Path $my $name
    if (Test-Path $dst) { "kept: $dst"; continue }
    if ($name -eq 'DEVLOG.md' -and (Test-Path (Join-Path $ConfigDir 'DEVLOG.md'))) { "kept: $ConfigDir\DEVLOG.md at the root is the log"; continue }
    if ($name -eq 'projects.md' -and (Test-Path (Join-Path $ConfigDir 'projects.md'))) { "kept: $ConfigDir\projects.md at the root is the projects map"; continue }
    $f = $files[$name]
    Step "create $dst" {
        if ($f.Template) { Copy-Item (Join-Path $repo $f.Template) $dst } else { Set-Content $dst $f.Text -NoNewline }
    }
}

if ((Test-Path $pointer) -and -not $Force) {
    $old = (Get-Content $pointer -Raw | ConvertFrom-Json).configDir
    if ($old -and ((Get-FullPath $old) -ine $ConfigDir)) {
        "STOP - $pointer already points at $old. Rerun with -Force to point it at $ConfigDir."; exit 1
    }
}
# Fixed key order and no rewrite when nothing changed: a plain hashtable's order differs between runs.
$ptrText = [ordered]@{ playbookDir = $repoFull; configDir = $ConfigDir } | ConvertTo-Json
if ((Test-Path $pointer) -and ([IO.File]::ReadAllText($pointer)).Trim() -eq $ptrText.Trim()) { "kept: $pointer (already points here)" }
else {
    Step "write the pointer $pointer" {
        New-Item -ItemType Directory -Force (Split-Path $pointer) | Out-Null
        [IO.File]::WriteAllText($pointer, $ptrText, [Text.UTF8Encoding]::new($false))
    }
}

if ($DryRun) { exit 0 }
""
"Your config folder is $ConfigDir. It holds personal data: keep it private, never put it in a public repository."
"Next:"
"  1. Fill in $my\setup.md."
"  2. pwsh -File scripts/install.ps1 -StarterDir <your starter folder> -DryRun, then without -DryRun."
"  3. Later, to take playbook updates: pwsh -File scripts/update.ps1"
