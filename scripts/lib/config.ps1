# Finds the user's config folder: the private folder next to the playbook clone that holds my/
# (the user's homebrew), the enabled expansions and the deploy records. Dot-source it:
#   . (Join-Path $PSScriptRoot 'lib\config.ps1'); $cfg = Resolve-ConfigDir $ConfigDir $TargetHome
# Order: an explicit -ConfigDir, else the pointer file <home>\.agent-playbook\config.json written by
# init-config.ps1. Never derived from where a script lives, so a script run from the public clone
# can never mistake the clone for the private config.

# Full path resolved against the current PowerShell location (not the process folder), ~ expanded,
# no trailing separator.
function Get-FullPath([string]$Path) {
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $full = [IO.Path]::GetFullPath($full)
    if ($full.Length -gt 3) { $full = $full.TrimEnd('\', '/') }
    $full
}

# True when $Path is $Root or inside it.
function Test-Inside([string]$Path, [string]$Root) {
    $Path -ieq $Root -or $Path.StartsWith($Root + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Get-PointerPath([string]$TargetHome = $HOME) {
    Join-Path $TargetHome '.agent-playbook\config.json'
}

function Resolve-ConfigDir([string]$ConfigDir, [string]$TargetHome = $HOME) {
    if (-not $ConfigDir) {
        $pointer = Get-PointerPath $TargetHome
        if (-not (Test-Path $pointer)) {
            throw "No config folder: pass -ConfigDir, or run scripts/init-config.ps1 first (it writes $pointer)."
        }
        $ConfigDir = (Get-Content $pointer -Raw | ConvertFrom-Json).configDir
        if (-not $ConfigDir) { throw "$pointer has no configDir." }
    }
    $ConfigDir = Get-FullPath $ConfigDir
    if (-not (Test-Path (Join-Path $ConfigDir 'my'))) { throw "$ConfigDir has no my/ folder: it is not a config folder (run scripts/init-config.ps1)." }
    $playbook = Get-FullPath (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    if (Test-Inside $ConfigDir $playbook) {
        throw "The config folder must be outside the playbook clone ($playbook): the playbook is public."
    }
    $ConfigDir
}

# Where this playbook keeps its records in the config folder. Namespaced, so other tools that keep
# their own records in .deployed/ never mix with these. A test home gets its own subfolder.
function Get-StateDir([string]$ConfigDir, [string]$TargetHome = $HOME) {
    $dir = Join-Path $ConfigDir '.deployed\playbook'
    if ($TargetHome -ne $HOME) { $dir = Join-Path $dir ('test-' + ($TargetHome -replace '[^A-Za-z0-9]', '_')) }
    $dir
}

# The playbook's own commit, recorded on deploy so a restore knows which version the config was built on.
function Get-PlaybookCommit([string]$PlaybookDir) {
    $sha = git -C $PlaybookDir rev-parse HEAD 2>$null
    if ($LASTEXITCODE -or -not $sha) { return 'unknown (not a git clone)' }
    $dirty = git -C $PlaybookDir status --porcelain 2>$null
    if ($dirty) { "$sha (with local changes)" } else { $sha }
}
