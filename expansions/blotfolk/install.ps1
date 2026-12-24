# Installs (or removes) Blotfolk, a separate Windows app that shows Claude Code subagents at work.
# The app lives in its own repository; release.json here pins one version and its SHA-256, so a file
# that differs from the reviewed one is never put in place. The app is never started by this script.
#   pwsh -File install.ps1                 # download the pinned version, check it, make a desktop shortcut
#   pwsh -File install.ps1 -DryRun         # show what it would do, change nothing (also with -Remove)
#   pwsh -File install.ps1 -From <file>    # use a file you already have instead of downloading (same check)
#   pwsh -File install.ps1 -NoShortcut
#   pwsh -File install.ps1 -Remove         # delete the app and its shortcut
# It goes to ~/.agent-playbook/apps/blotfolk and not to AppData: what an agent inside the Claude desktop app
# creates in AppData can land in that app's private copy, where a shortcut would not find it.
param(
    [switch]$Remove,
    [switch]$DryRun,
    [switch]$NoShortcut,
    [string]$From,
    [string]$ReleaseFile = (Join-Path $PSScriptRoot 'release.json'),
    [string]$TargetHome = $HOME
)
if (-not (& (Join-Path $PSScriptRoot '..\..\scripts\lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { 'STOP - Blotfolk is a Windows app.'; exit 1 }

$TargetHome = [IO.Path]::GetFullPath($TargetHome)
$dir = Join-Path $TargetHome '.agent-playbook\apps\blotfolk'
$exe = Join-Path $dir 'blotfolk.exe'
# the real desktop can be elsewhere (OneDrive); another home (tests) has its own
$desktop = if ($TargetHome -ieq [IO.Path]::GetFullPath($HOME)) { [Environment]::GetFolderPath('Desktop') } else { Join-Path $TargetHome 'Desktop' }
# no desktop folder: the app still installs, without a shortcut
$link = if ($desktop) { Join-Path $desktop 'Blotfolk.lnk' } else { $NoShortcut = $true; $null }

function Get-Sha([string]$file) { (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash }
# a shortcut that cannot be read is not known to be ours, so it stays
function Get-LinkTarget { try { (New-Object -ComObject WScript.Shell).CreateShortcut($link).TargetPath } catch { '' } }

if ($Remove) {
    # the app first: while it runs its file cannot be deleted, and then the shortcut must stay
    if (Test-Path -LiteralPath $exe) {
        if (-not $DryRun) {
            try { Remove-Item -LiteralPath $exe } catch { "STOP - could not delete $exe. Close Blotfolk and run this again. ($($_.Exception.Message))"; exit 1 }
            if (-not (Get-ChildItem -LiteralPath $dir -Force)) { Remove-Item -LiteralPath $dir }
        }
        "$(if ($DryRun) { 'would remove' } else { 'removed' }): $exe"
    } else { 'Blotfolk is not installed here: no app to remove.' }
    if ($link -and (Test-Path -LiteralPath $link)) {
        if ((Get-LinkTarget) -ieq $exe) {
            if (-not $DryRun) { Remove-Item -LiteralPath $link }
            "$(if ($DryRun) { 'would remove' } else { 'removed' }): $link"
        } else { "kept: $link (it starts another file, so it is yours)" }
    }
    'Its own small file with the levels of the creatures stays: %LOCALAPPDATA%\Blotfolk. Ask the user before deleting that folder.'
    exit 0
}

$release = Get-Content -LiteralPath $ReleaseFile -Raw | ConvertFrom-Json
if (-not $release.version) { 'STOP - Blotfolk has no ready release yet. Build it yourself: https://github.com/GredesCerber/blotfolk#build'; exit 1 }
if ($release.sha256 -notmatch '^[0-9a-fA-F]{64}$' -or $release.url -notmatch '^https://github\.com/GredesCerber/blotfolk/releases/download/') { "STOP - $ReleaseFile does not name a Blotfolk release and its SHA-256."; exit 1 }

if ((Test-Path -LiteralPath $exe) -and (Get-Sha $exe) -eq $release.sha256) {
    "ok: Blotfolk $($release.version) is already there: $exe"
} elseif ($DryRun) {
    "would take Blotfolk $($release.version) from $(if ($From) { $From } else { $release.url })"
    "would check its SHA-256 and put it at $exe"
} else {
    New-Item -ItemType Directory -Force $dir | Out-Null
    $new = "$exe.new"
    try {
        if ($From) { try { Copy-Item -LiteralPath $From $new -Force } catch { "STOP - could not read $From, nothing was changed. ($($_.Exception.Message))"; exit 1 } }
        else {
            "downloading $($release.url)"
            $ProgressPreference = 'SilentlyContinue'   # the progress bar makes the download many times slower
            try { Invoke-WebRequest -Uri $release.url -OutFile $new -TimeoutSec 300 } catch { "STOP - the download failed, nothing was changed. ($($_.Exception.Message))"; exit 1 }
        }
        $have = Get-Sha $new
        if ($have -ne $release.sha256) { "STOP - the file is not the reviewed one, nothing was changed. SHA-256 expected $($release.sha256), got $have."; exit 1 }
        try { Move-Item -LiteralPath $new $exe -Force } catch { "STOP - could not replace $exe. Close Blotfolk and run this again. ($($_.Exception.Message))"; exit 1 }
    } finally {
        if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new }
        if (-not (Get-ChildItem -LiteralPath $dir -Force)) { Remove-Item -LiteralPath $dir }
    }
    "installed: Blotfolk $($release.version), $exe"
}

if (-not $NoShortcut) {
    if (Test-Path -LiteralPath $link) {
        if ((Get-LinkTarget) -ieq $exe) { "ok: the shortcut is there: $link" } else { "kept: $link starts another file. Start Blotfolk from $exe" }
    } elseif ($DryRun) { "would make a shortcut: $link" }
    else {
        # a shortcut is a convenience: a failure here does not undo a good install
        try {
            $s = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
            $s.TargetPath = $exe; $s.WorkingDirectory = $dir; $s.Description = 'Claude Code subagents at work'
            $s.Save()
            "shortcut: $link"
        } catch { "no shortcut ($($_.Exception.Message)). Start Blotfolk from $exe" }
    }
}
exit 0
