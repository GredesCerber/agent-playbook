# Checks expansions/sandbox/sandbox.ps1 without starting a sandbox (CI has none): what gets into the copy, and that the
# prepared start is closed off: no network, no Windows disks, no clipboard. The real runs are checked by hand.
# Run by CI and by hand: pwsh -File tests/sandbox.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$script = Join-Path $repo 'expansions\sandbox\sandbox.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-sbx-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
$n = 0
function Box { $script:n++; $script:job = Join-Path $root "job$n"; $script:out = (pwsh -NoProfile -File $script @args -To $job -DryRun 2>&1 | Out-String); $script:code = $LASTEXITCODE }
function Get-Copied { @(Get-ChildItem (Join-Path $job 'work') -Recurse -File -Force | ForEach-Object { [IO.Path]::GetRelativePath((Join-Path $job 'work'), $_.FullName) } | Sort-Object) -join ' ' }

try {
    $plain = Join-Path $root 'plain & co'; New-Item -ItemType Directory -Force (Join-Path $plain 'sub') | Out-Null
    foreach ($f in 'a.txt', 'sub\b.txt', '.env', 'sub\.env.local', '.env.example', 'server.key', '.npmrc', 'id_rsa') { Set-Content (Join-Path $plain $f) 'x' }
    Box -In linux -Path $plain -Run 'ls'
    Check ($code -eq 0 -and (Get-Copied) -eq '.env.example a.txt sub\b.txt') "keys and .env stay outside: $(Get-Copied)"
    Check ($out -match 'left out.*server\.key') 'it names what it left out'
    Check ($out -match '--unshare-all' -and $out -match '--clearenv' -and $out -notmatch '--share-net' -and $out -notmatch '/mnt/c') 'linux: no network, no variables, no Windows disk'
    Check ([IO.File]::ReadAllText((Join-Path $job 'run.sh')) -eq "ls`n") 'the command goes in as a file'
    Box -In linux -Path $plain -Run 'ls' -Network; Check ($out -match '--share-net') 'linux: the network only when asked for'

    Box -In linux -Clean -Path $plain -Run 'ls'
    Check ($code -eq 0 -and $out -match '--overlay ' -and $out -notmatch '\.nvm|--ro-bind /usr|--share-net') 'linux -Clean: a bare system, none of the tools of this computer'
    Box -In windows -Clean -Run 'dir'; Check ($code -eq 125) '-Clean is for linux'

    Box -In windows -Path (Join-Path $plain 'a.txt') -Run 'dir'
    Check ($code -eq 0 -and (Get-Copied) -eq 'a.txt') 'one file: only that file'
    $xml = [xml]($out -replace '(?s)^.*?(<Configuration>.*</Configuration>).*$', '$1'); $c = $xml.Configuration
    Check ($c.Networking -eq 'Disable' -and $c.ClipboardRedirection -eq 'Disable' -and $c.AudioInput -eq 'Disable' -and $c.vGPU -eq 'Disable') 'windows: network, clipboard, microphone and graphics are off'
    Check (@($c.MappedFolders.MappedFolder).Count -eq 1 -and $c.MappedFolders.MappedFolder.HostFolder -eq $job) 'windows: it sees one folder, the copy'

    $g = Join-Path $root 'git'; New-Item -ItemType Directory -Force (Join-Path $g 'node_modules') | Out-Null
    git -C $g init -q; Set-Content (Join-Path $g '.gitignore') "node_modules`nprivate.txt"
    foreach ($f in 'code.js', 'new.js', 'private.txt', 'node_modules\m.js') { Set-Content (Join-Path $g $f) 'x' }
    git -C $g add code.js .gitignore 2>$null
    Box -In windows -Path $g -Run 'dir'; Check ((Get-Copied) -eq '.gitignore code.js new.js') "a git project: what git knows or would add: $(Get-Copied)"

    Box -In windows; Check ($code -eq 125 -and $out -match 'what to run') 'nothing to run: refused'
    Box -In linux -Path (Join-Path $root 'none') -Run 'ls'; Check ($code -eq 125) 'no such folder: refused'
    $script:out = (pwsh -NoProfile -File $script -In linux -Path $plain -Run ls -To (Join-Path $plain 'in') -DryRun | Out-String); Check ($LASTEXITCODE -eq 125) 'a copy into the project itself: refused'
    $script:out = (pwsh -NoProfile -File $script -In linux -Path $plain -Run ls -To $g -DryRun | Out-String); Check ($LASTEXITCODE -eq 125 -and $out -match 'not empty') 'a folder with files is never used for the copy'
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "`n$($failures.Count) FAILED"; exit 1 }
"`nall ok"
