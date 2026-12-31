# Finds the user's config folder: the private folder next to the playbook clone that holds my/
# (the user's homebrew), the enabled expansions and the deploy records. Dot-source it:
#   . (Join-Path $PSScriptRoot 'lib\config.ps1'); $cfg = Resolve-ConfigDir $ConfigDir $TargetHome
# Order: an explicit -ConfigDir, else the pointer file <home>\.agent-playbook\config.json written by
# init-config.ps1. Never derived from where a script lives, so a script run from the public clone
# can never mistake the clone for the private config.

# git prints paths in UTF-8; without this a path with Cyrillic (or any non-ASCII) letters is read in
# the console's old code page and compares as a different folder.
try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch { }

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

# True when $Dir is the root of its own git repository. Asks git for the way up (empty at the root)
# instead of comparing path texts. $script:gitRootError then holds git's own words when it failed.
function Test-GitRoot([string]$Dir) {
    $script:gitRootError = ''
    $out = git -C $Dir rev-parse --is-inside-work-tree --show-cdup 2>&1
    if ($LASTEXITCODE -ne 0) { $script:gitRootError = ($out -join ' ').Trim(); return $false }
    $lines = @($out | ForEach-Object { "$_" })
    $lines[0] -eq 'true' -and -not ($lines | Select-Object -Skip 1 | Where-Object { $_.Trim() })
}

# Keeps a file that is the user's own under a name that is never used again, and returns that name.
# The plain .bak is overwritten by the next run; this copy is not.
function Save-OwnCopy([string]$Path) {
    $base = "$Path.before-playbook-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    $to = $base; $n = 1
    while (Test-Path -LiteralPath $to) { $n++; $to = "$base-$n" }
    Copy-Item -LiteralPath $Path -Destination $to
    $to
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

# The projects map of a config folder: the file named on the "Projects map" line of my/setup.md (a
# backticked absolute path that exists; the word none means no map), else my/projects.md, else $null.
function Get-ProjectsMap([string]$cfg) {
    if (-not $cfg) { return $null }
    $setup = Join-Path $cfg 'my\setup.md'
    if (Test-Path -LiteralPath $setup) {
        foreach ($line in Get-Content -LiteralPath $setup | Where-Object { $_ -match 'Projects map' }) {
            foreach ($m in [regex]::Matches($line, '`([^`\r\n]+)`')) {
                $p = $m.Groups[1].Value.Trim()
                if ([IO.Path]::IsPathRooted($p) -and $p -notmatch '[<>*?|"]' -and (Test-Path -LiteralPath $p -PathType Leaf)) { return (Get-FullPath $p) }
            }
            if ($line -match '(?i)`none`' -and $line -notmatch '<FILL') { return $null }   # explicitly no map
        }
    }
    $own = Join-Path $cfg 'my\projects.md'
    if (Test-Path -LiteralPath $own -PathType Leaf) { return $own }
    $null
}

# What the "Starter folder" line of my/setup.md says. Dir: the folder (a backticked absolute path), '' when there is none;
# the word none wins over a path on the same line. Unread: the value, when it looks like a path but is not in that form.
# Under a test home Dir is <home>\dev\<its name>, so a trial run never touches the real one.
function Get-StarterSetting([string]$cfg, [string]$TargetHome = $HOME) {
    $found = [pscustomobject]@{ Dir = ''; Unread = '' }
    $setup = Join-Path $cfg 'my\setup.md'
    if (-not (Test-Path -LiteralPath $setup)) { return $found }
    $line = Get-Content -LiteralPath $setup | Where-Object { $_ -match 'Starter folder' } | Select-Object -First 1
    # the value alone: without the label, its hint in brackets, and the template's ", or `none`" left behind a filled-in path
    $value = $line -replace '^.*?Starter folder\**\s*(\([^)]*\)(?=\s*:))?[\s:*]*', '' -replace '(?<=`),?\s+or\s+`none`', ''
    if ($value -match '^none\b|`none`') { return $found }
    if ($value -match '`([A-Za-z]:[\\/][^`]+)`') {
        $dir = $Matches[1].Replace('/', '\')
        if ((Get-FullPath $TargetHome) -ine (Get-FullPath $HOME)) { $dir = Join-Path $TargetHome ('dev\' + (Split-Path -Leaf $dir)) }
        $found.Dir = $dir
    } elseif ($value -match '[\\/~]') { $found.Unread = $value.Trim() }
    $found
}

# Makes a folder, or throws with the reason (New-Item -Force says nothing when a file is in the way).
# -DryRun makes nothing and throws for the same two reasons: no such drive, a file in the way.
function New-Folder([string]$Path, [switch]$DryRun) {
    $up = $Path
    while ($up -and -not (Test-Path -LiteralPath $up)) { $up = [IO.Path]::GetDirectoryName($up) }
    if (-not $up) { throw "there is no drive $([IO.Path]::GetPathRoot($Path)) here" }
    if (-not (Test-Path -LiteralPath $up -PathType Container)) { throw "$up is a file" }
    if (-not $DryRun) { $null = [IO.Directory]::CreateDirectory($Path) }
}

# The user's own folders that are backed up and restored besides settings and agents: a path under the
# home folder -> a path under <config>\backup. One list, so backup.ps1 and restore.ps1 cannot disagree.
function Get-OwnFolders {
    @(
        @{ Home = '.claude\skills';         Backup = 'claude\skills' }
        @{ Home = '.claude\commands';       Backup = 'claude\commands' }
        @{ Home = '.claude\hooks';          Backup = 'claude\hooks' }
        @{ Home = '.claude\output-styles';  Backup = 'claude\output-styles' }
        @{ Home = '.claude\rules';          Backup = 'claude\rules' }
        @{ Home = '.codex\prompts';         Backup = 'codex\prompts' }
        @{ Home = '.codex\skills';          Backup = 'codex\skills' }
        @{ Home = '.agents\skills';         Backup = 'agents\skills' }
        @{ Home = '.gemini\config\agents';  Backup = 'gemini\agents' }
        @{ Home = '.gemini\config\skills';  Backup = 'gemini\skills' }
    )
}

# This home's own note that it has been backed up into, or restored from, this config folder. Kept at home
# on purpose: .last-sync in the config folder survives a reinstalled Windows and says nothing about the home.
function Get-HomeStamp([string]$ConfigDir, [string]$TargetHome = $HOME) {
    $id = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($ConfigDir.ToLowerInvariant()))).Substring(0, 12)
    Join-Path $TargetHome ".agent-playbook\backup-done-$id"
}
# Known: the note is there, or (a setup older than the note) the pointer at home is older than the last backup.
function Test-KnownHome([string]$ConfigDir, [string]$TargetHome = $HOME) {
    if (Test-Path -LiteralPath (Get-HomeStamp $ConfigDir $TargetHome)) { return $true }
    $last = Join-Path $ConfigDir '.last-sync'; $ptr = Get-PointerPath $TargetHome
    (Test-Path -LiteralPath $last) -and (Test-Path -LiteralPath $ptr) -and (Get-Item -LiteralPath $ptr).CreationTimeUtc -lt (Get-Item -LiteralPath $last -Force).LastWriteTimeUtc
}

# settings.json as the backup keeps it: env entries named like a key or password are left out (Left names
# them). Text without such entries, or that is not JSON, comes back as it is. One function, so backup.ps1
# and restore.ps1 cannot disagree.
$secretEnvName = '(?i)(TOKEN|SECRET|PASSWORD|PASSWD|KEY|CREDENTIALS?|_PAT|_HEADERS)$'
# -Rewrite: the text is written out anew even when nothing is left out, to compare two files by content.
function Get-SettingsForBackup([string]$text, [switch]$Rewrite) {
    $left = @()
    try { $json = $text | ConvertFrom-Json -AsHashtable -DateKind String } catch { $json = $null }
    if ($json -is [Collections.IDictionary] -and $json['env'] -is [Collections.IDictionary]) {
        $left = @(@($json['env'].Keys) | Where-Object { $_ -match $secretEnvName })
        foreach ($name in $left) { $json['env'].Remove($name) }
        if (($left.Count -or $Rewrite) -and -not $json['env'].Count) { $json.Remove('env') }
    }
    [pscustomobject]@{ Text = $(if ($left.Count -or ($Rewrite -and $null -ne $json)) { (ConvertTo-Json -InputObject $json -Depth 100) + "`n" } else { $text }); Left = $left }
}

# Files install.ps1 put at home: lowercase full path -> hash (empty when there is no record yet).
function Get-InstallRecords([string]$ConfigDir, [string]$TargetHome = $HOME) {
    $map = @{}; $f = Join-Path (Get-StateDir $ConfigDir $TargetHome) 'installed.json'
    if (Test-Path $f) { (Get-Content $f -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $map[$_.Name] = $_.Value } }
    $map
}

# Expansions that were renamed: an old name in expansions.txt or on the command line means the new one.
function Resolve-ExpansionName([string]$Name) {
    $renamed = @{ 'backup' = 'config-backup' }
    if ($renamed.ContainsKey($Name)) { $renamed[$Name] } else { $Name }
}

# Names in <config>\expansions.txt, the expansions that are switched on.
function Get-EnabledExpansions([string]$ConfigDir) {
    $file = Join-Path $ConfigDir 'expansions.txt'
    if (Test-Path $file) { Get-Content $file | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^#' } | ForEach-Object { Resolve-ExpansionName $_ } | Select-Object -Unique }
}
