# Creates your config folder: a PRIVATE folder next to this playbook clone that holds everything
# that is yours (my/), and points the playbook scripts at it.
#   pwsh -File scripts/init-config.ps1 [-ConfigDir <folder>] [-DryRun]
# Default folder: agent-config next to the playbook clone (for example C:\dev\agent-playbook and
# C:\dev\agent-config). The playbook clone stays untouched: update it with scripts/update.ps1.
# What it does:
#   1. creates <ConfigDir>\my\ from the templates: setup.md (fill it in), rules.md, rules.claude.md,
#      rules.codex.md, projects.md, DEVLOG.md, and empty agents\ and skills\ folders for whole-file overrides;
#   2. writes the pointer <home>\.agent-playbook\config.json, so every script finds the folder.
# It never creates a GitHub repository. To back the folder up, see the backup expansion.
param([string]$ConfigDir, [switch]$DryRun, [switch]$Force, [string]$TargetHome = $HOME)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\config.ps1')

if (-not $ConfigDir) { $ConfigDir = Join-Path (Split-Path -Parent $repo) 'agent-config' }
$ConfigDir = [IO.Path]::GetFullPath($ConfigDir)
$repoFull = [IO.Path]::GetFullPath($repo).TrimEnd('\')
if ($ConfigDir.TrimEnd('\') -ieq $repoFull -or $ConfigDir.StartsWith($repoFull + '\', [StringComparison]::OrdinalIgnoreCase)) {
    "STOP - the config folder must be outside the playbook clone ($repoFull): the playbook is public."; exit 1
}
$my = Join-Path $ConfigDir 'my'
$pointer = Get-PointerPath $TargetHome

function Step([string]$what, [scriptblock]$action) { if ($DryRun) { "would: $what" } else { & $action; "done: $what" } }

if (Test-Path (Join-Path $my 'setup.md')) {
    "my/ already exists in ${ConfigDir}: keeping it."
} else {
    Step "create $my from the templates" {
        New-Item -ItemType Directory -Force (Join-Path $my 'agents\claude'), (Join-Path $my 'agents\codex'), (Join-Path $my 'skills') | Out-Null
        Copy-Item (Join-Path $repo 'examples\my-setup.template.md') (Join-Path $my 'setup.md')
        Copy-Item (Join-Path $repo 'examples\my-rules.template.md') (Join-Path $my 'rules.md')
        Copy-Item (Join-Path $repo 'examples\projects.template.md') (Join-Path $my 'projects.md')
        foreach ($a in 'claude', 'codex') {
            Set-Content (Join-Path $my "rules.$a.md") "<!-- Optional. Your rules for $a only; appended after the playbook's $a part. -->`n" -NoNewline
        }
        Set-Content (Join-Path $my 'DEVLOG.md') "# Changes to my agent setup`n`nNewest first. One entry per change: date, what changed and where, why in one line.`n`n## $(Get-Date -Format yyyy-MM-dd) - Created from agent-playbook`n" -NoNewline
    }
}

if ((Test-Path $pointer) -and -not $Force) {
    $old = (Get-Content $pointer -Raw | ConvertFrom-Json).configDir
    if ($old -and ([IO.Path]::GetFullPath($old) -ine $ConfigDir)) {
        "STOP - $pointer already points at $old. Rerun with -Force to point it at $ConfigDir."; exit 1
    }
}
Step "write the pointer $pointer" {
    New-Item -ItemType Directory -Force (Split-Path $pointer) | Out-Null
    [IO.File]::WriteAllText($pointer, (@{ configDir = $ConfigDir; playbookDir = $repoFull } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
}

if ($DryRun) { exit 0 }
""
"Your config folder is $ConfigDir. It holds personal data: keep it private, never put it in a public repository."
"Next:"
"  1. Fill in $my\setup.md."
"  2. pwsh -File scripts/install.ps1 -StarterDir <your starter folder> -DryRun, then without -DryRun."
"  3. Later, to take playbook updates: pwsh -File scripts/update.ps1"
