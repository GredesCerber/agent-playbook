# Checks expansions/blotfolk/install.ps1 with a made-up file in throwaway homes: only the pinned file is
# installed, a wrong one changes nothing, the user's own shortcut stays, -Remove takes away only its own.
# No network, and the installed file is never started.
# Run by CI and by hand: pwsh -File tests/blotfolk.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$script = Join-Path $repo 'expansions\blotfolk\install.ps1'
# GitHub's temp folder has a short name (RUNNER~1), and a shortcut gives back the long one
$root = Join-Path ($env:RUNNER_TEMP ?? [IO.Path]::GetTempPath()) "playbook-bf-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
$h = Join-Path $root 'home'; $desk = Join-Path $h 'Desktop'; $link = Join-Path $desk 'Blotfolk.lnk'
$dir = Join-Path $h '.agent-playbook\apps\blotfolk'; $exe = Join-Path $dir 'blotfolk.exe'
$v1 = Join-Path $root 'v1.exe'; $v2 = Join-Path $root 'v2.exe'; $rel = Join-Path $root 'release.json'
function Pin([string]$file, [string]$version, [string]$url = 'https://github.com/GredesCerber/blotfolk/releases/download/v0/blotfolk.exe') { @{ version = $version; url = $url; sha256 = (Get-FileHash $file).Hash.ToLower() } | ConvertTo-Json | Set-Content $rel }
function Run([string[]]$more, [string]$in = $h) { $script:out = (pwsh -NoProfile -NonInteractive -File $script -TargetHome $in -ReleaseFile $rel @more 2>&1 | Out-String); $script:code = $LASTEXITCODE }
function Files { @(Get-ChildItem $h -Recurse -File -Force | ForEach-Object FullName) }

try {
    New-Item -ItemType Directory -Force $desk | Out-Null
    Set-Content $v1 'made-up app 1'; Set-Content $v2 'made-up app 2'
    Pin $v1 '0.0.1'

    Run '-DryRun', '-From', $v1
    Check ($code -eq 0 -and $out -match 'would take Blotfolk 0\.0\.1' -and -not (Files)) '-DryRun changes nothing'
    Run '-From', $v2
    Check ($code -eq 1 -and $out -match 'not the reviewed one' -and -not (Files) -and -not (Test-Path $dir)) 'a file with another SHA-256: stopped, nothing left behind'

    Run '-From', (Join-Path $root 'no-such.exe')
    Check ($code -eq 1 -and $out -match 'STOP - could not read' -and -not (Test-Path $dir)) 'a mistyped -From: says so, nothing left behind'

    Run '-From', $v1
    $target = if (Test-Path $link) { (New-Object -ComObject WScript.Shell).CreateShortcut($link).TargetPath }
    Check ($code -eq 0 -and (Get-FileHash $exe).Hash -eq (Get-FileHash $v1).Hash -and $target -ieq $exe) 'the pinned file is installed, the shortcut starts it'
    Run '-From', $v2
    Check ($code -eq 0 -and $out -match 'already there') 'again: nothing to do'

    Pin $v2 '0.0.2'
    Run '-From', $v1
    Check ($code -eq 1 -and (Get-FileHash $exe).Hash -eq (Get-FileHash $v1).Hash) 'a wrong new version: the working one stays'
    $open = [IO.File]::Open($exe, 'Open', 'Read', 'Read')   # as if the app were running
    try { Run '-From', $v2 } finally { $open.Dispose() }
    Check ($code -eq 1 -and $out -match 'Close Blotfolk' -and @(Get-ChildItem $dir).Count -eq 1) 'the app is running: says so, leaves no half-done file'
    Run '-From', $v2
    Check ($code -eq 0 -and (Get-FileHash $exe).Hash -eq (Get-FileHash $v2).Hash) 'a new pinned version replaces the old one'

    Run '-Remove', '-DryRun'
    Check ($code -eq 0 -and $out -match 'would remove' -and (Test-Path $exe) -and (Test-Path $link)) '-Remove -DryRun changes nothing'
    $open = [IO.File]::Open($exe, 'Open', 'Read', 'Read')
    try { Run '-Remove' } finally { $open.Dispose() }
    Check ($code -eq 1 -and $out -match 'Close Blotfolk' -and (Test-Path $exe) -and (Test-Path $link)) '-Remove while the app is running: says so, app and shortcut stay'
    Run '-Remove'
    Check ($code -eq 0 -and -not (Test-Path $dir) -and -not (Test-Path $link)) '-Remove takes the app and its shortcut'
    Run '-Remove'
    Check ($code -eq 0 -and $out -match 'not installed') '-Remove without the app: fine'

    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($link); $s.TargetPath = $v1; $s.Save(); $mine = (Get-FileHash $link).Hash
    Run '-From', $v2
    Check ($code -eq 0 -and $out -match 'kept:' -and (Get-FileHash $link).Hash -eq $mine) 'a shortcut of the user''s with this name is not replaced'
    Run '-Remove'
    Check ($code -eq 0 -and (Test-Path $link) -and -not (Test-Path $exe)) '... nor removed'

    $other = Join-Path $root "home $([char]0x416)"; New-Item -ItemType Directory -Force (Join-Path $other 'Desktop') | Out-Null
    Run @('-From', $v2) $other
    Check ($code -eq 0 -and (Test-Path (Join-Path $other '.agent-playbook\apps\blotfolk\blotfolk.exe'))) 'a home with a space and a letter outside English'

    Pin $v2 '0.0.2' 'https://example.invalid/blotfolk.exe'
    Run '-From', $v2
    Check ($code -eq 1 -and $out -match 'does not name a Blotfolk release') 'an address outside the Blotfolk releases is refused'

    New-Item -ItemType Directory -Force (Join-Path $root 'my') | Out-Null
    $o = & (Join-Path $repo 'scripts\expansion.ps1') enable blotfolk -DryRun -TargetHome $h -ConfigDir $root *>&1 | Out-String
    Check ($o -match 'NOT installed yet' -and $o -match 'expansions/blotfolk/install\.ps1') 'enable says that the program still has to be installed, after a yes'

    $pin = Get-Content (Join-Path $repo 'expansions\blotfolk\release.json') -Raw | ConvertFrom-Json
    Check (-not $pin.version -or ($pin.sha256 -match '^[0-9a-f]{64}$' -and $pin.url -eq "https://github.com/GredesCerber/blotfolk/releases/download/v$($pin.version)/blotfolk.exe")) 'release.json: no version yet, or version, address and SHA-256 fit together'
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "`n$($failures.Count) FAILED"; exit 1 }
"`nall ok"
