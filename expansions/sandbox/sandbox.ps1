# Runs a command on a COPY of your files in a place it cannot get out of: Windows Sandbox (a throwaway Windows)
# or Linux in WSL behind bubblewrap (no Windows disks, no Windows programs, no home folder).
#   pwsh -File sandbox.ps1 -Check
#   pwsh -File sandbox.ps1 -In linux   -Path C:\x\project -Run "npm test"
#   pwsh -File sandbox.ps1 -In linux -Clean -Network -Path C:\x\project -Run "apt-get update && apt-get install -y python3 python3-pytest && python3 -m pytest"
#   pwsh -File sandbox.ps1 -In windows -Path C:\x\setup.exe -Run "setup.exe /S" [-Show]
# -Clean: a bare Ubuntu without Node, Python or git, to see what the project really needs; what the command installs
#   there is gone afterwards. Its image (30 MB) is fetched once with -GetClean, after the user's yes.
# Options: -Network (off by default), -Show (Windows: open its window and leave it running), -Minutes 10,
#   -To <folder for the copy and the log>, -DryRun (make the copy, show what would run), -Force (little memory).
# What goes in: from a git project the files git knows or would add, otherwise everything; never .env and key files.
# What comes out: <job>\work (the copy, with whatever the command changed) and <job>\log.txt. Your files are not touched.
# Exit code: that of the command; 125 when nothing ran; 124 when the time was up.
param([switch]$Check, [switch]$GetClean, [switch]$Clean, [ValidateSet('windows', 'linux')] [string]$In, [string]$Path, [string]$Run, [switch]$Network, [switch]$Show,
    [int]$Minutes = 10, [string]$To, [string]$Distro, [switch]$DryRun, [switch]$Force)
if (-not (& (Join-Path $PSScriptRoot '..\..\scripts\lib\require-pwsh.ps1'))) { exit 125 }
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8; $env:WSL_UTF8 = '1'
function Stop-Here([string]$why) { "STOP - $why"; exit 125 }
function Get-FreeGB { [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1) }
function Get-Distro {
    if ($Distro) { return $Distro }
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { return }
    @(& wsl.exe -l -q 2>$null | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^(Ubuntu|Debian)' })[0]
}
$image = @{ name = 'ubuntu-24.04.5'; url = 'https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.5-base-amd64.tar.gz'
    sha256 = 'e77b6f10c2590cef872b33ee9f635a0e3fd1f57fb074c0e52b5c7f56147a0c86' }
function Test-Clean([string]$d) { $null = & wsl.exe -d $d --exec bash -c "test -f ~/.local/share/agent-sandbox/$($image.name)/.ready" 2>$null; -not $LASTEXITCODE }
function Get-Bwrap([string]$d) { if ("$(& wsl.exe -d $d --exec bwrap --version 2>$null)" -match '(\d+\.\d+)') { [version]$Matches[1] } }
function Test-Bwrap([string]$d, [version]$least = '0.0') { $v = Get-Bwrap $d; $v -and $v -ge $least }
$layers = [version]'0.11'   # the first bubblewrap with overlays; Ubuntu 24.04 has 0.9

if ($Check) {
    "memory free: $(Get-FreeGB) GB (windows needs 3, linux 1.5)"
    if (Get-Command wsb.exe -ErrorAction SilentlyContinue) { 'windows: ready' }
    else {
        'windows: not ready. It needs Windows 11 24H2 or later, Pro, Enterprise or Education, and virtualization switched on in the BIOS. The user runs this in an administrator PowerShell, then restarts:'
        '  Enable-WindowsOptionalFeature -FeatureName "Containers-DisposableClientVM" -All -Online'
    }
    $d = Get-Distro
    if (-not $d) { 'linux: no Ubuntu or Debian in WSL. The user runs in an administrator PowerShell, then restarts: wsl --install -d Ubuntu' }
    elseif (Test-Bwrap $d) {
        "linux: ready ($d)"
        if (-not (Test-Bwrap $d $layers)) { "linux -Clean: needs bubblewrap $layers or newer, $d has $(Get-Bwrap $d) (Ubuntu 26.04 brings a newer one)" }
        elseif (Test-Clean $d) { 'linux -Clean: ready' } else { "linux -Clean: needs a bare Ubuntu, 30 MB from cdimage.ubuntu.com. After the user's yes: sandbox.ps1 -GetClean" }
    }
    else { "linux: $d has no bubblewrap. After the user's yes: wsl -d $d -u root -- apt-get install -y bubblewrap" }
    exit 0
}
if ($GetClean) {
    $d = Get-Distro
    if (-not $d -or -not (Test-Bwrap $d $layers)) { Stop-Here 'linux is not ready for this, see -Check.' }
    if (Test-Clean $d) { 'already there'; exit 0 }
    # one user exists inside, so a change of owner to another one fails: chown and chgrp try and go on
    $get = @'
set -e
dir=~/.local/share/agent-sandbox; mkdir -p $dir; cd $dir; rm -rf NAME; mkdir NAME
trap 'rm -f NAME.tar.gz' EXIT
curl -fsSL -o NAME.tar.gz URL
echo "SHA  NAME.tar.gz" | sha256sum -c --quiet
tar -xzf NAME.tar.gz -C NAME --exclude='dev/*'
echo 'APT::Sandbox::User "root"; DPkg::Path "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin";' > NAME/etc/apt/apt.conf.d/99sandbox
for t in chown chgrp; do printf '#!/bin/sh\n/usr/bin/%s "$@" 2>/dev/null || true\n' $t > NAME/usr/local/sbin/$t; chmod 755 NAME/usr/local/sbin/$t; done
touch NAME/.ready
# last line: PowerShell adds a carriage return to it
'@
    $get = $get.Replace('NAME', $image.name).Replace('URL', $image.url).Replace('SHA ', "$($image.sha256) ") -replace "`r", ''
    $get | & wsl.exe -d $d --exec bash -s
    if ($LASTEXITCODE) { Stop-Here 'the image could not be fetched or its checksum is wrong; nothing is switched on.' }
    'the bare Ubuntu is ready: -In linux -Clean'; exit 0
}
if (-not $In) { Stop-Here 'say where: -In windows or -In linux (or -Check).' }
if (-not $Run -and -not $Show) { Stop-Here 'say what to run: -Run "<command>".' }
if ($Clean -and $In -ne 'linux') { Stop-Here '-Clean is for -In linux; Windows Sandbox is always clean.' }
if ($Show -and $In -ne 'windows') { Stop-Here '-Show is for -In windows.' }

# --- the copy ---------------------------------------------------------------------------------------------------
$secret = '^(\.env(?!\.(example|sample|template)$)(\..*|rc)?|.*\.(pem|key|pfx|p12)|id_(rsa|ed25519|ecdsa)(\..*)?|\.npmrc|\.pypirc|\.netrc|\.git-credentials|\.?credentials(\..*)?|auth\.json)$'
$job = if ($To) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($To) } else { Join-Path ([IO.Path]::GetTempPath()) "agent-sandbox\$(Get-Date -Format 'yyyyMMdd-HHmmss')-$PID" }
if ((Test-Path -LiteralPath $job) -and (Get-ChildItem -LiteralPath $job -Force | Select-Object -First 1)) { Stop-Here "$job is not empty." }
$work = Join-Path $job 'work'; $log = Join-Path $job 'log.txt'
$left = [Collections.Generic.List[string]]::new(); $count = 0
if ($Path) {
    if (-not (Test-Path -LiteralPath $Path)) { Stop-Here "no such file or folder: $Path" }
    $src = Get-Item -LiteralPath $Path -Force
    $from = $src.FullName
    if (-not $src.PSIsContainer) { $from = $src.DirectoryName; $files = @($src.Name) }
    else {
        if ("$job\".StartsWith($from.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { Stop-Here '-To is inside -Path.' }
        # the project may be a stranger's: its own git settings can name a program for git to start here, outside any sandbox
        $known = if (Get-Command git -ErrorAction SilentlyContinue) { & git -C $from -c core.quotepath=off -c core.fsmonitor=false -c core.untrackedCache=false ls-files -co --exclude-standard 2>$null } else { $null = & cmd /c exit 1 }
        $files = if (-not $LASTEXITCODE -and $known) { @($known | Select-Object -Unique) } else {
            # links are not followed: they can lead anywhere on the disk
            @(Get-ChildItem -LiteralPath $from -Recurse -File -Force -Attributes !ReparsePoint | ForEach-Object { [IO.Path]::GetRelativePath($from, $_.FullName) } | Where-Object { $_ -notmatch '(^|\\)\.git\\' })
        }
    }
    New-Item -ItemType Directory -Force $work | Out-Null
    # git lists what the project's index says, and that can be "..\..\x" or a path through a link
    function Test-Within([string]$f) {
        $full = [IO.Path]::GetFullPath((Join-Path $from $f)); $root = $from.TrimEnd('\')
        if (-not $full.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) { return $false }
        for ($up = Split-Path $full; $up.Length -gt $root.Length; $up = Split-Path $up) {
            if (-not $links.ContainsKey($up)) { $i = Get-Item -LiteralPath $up -Force -ErrorAction SilentlyContinue; $links[$up] = [bool]($i -and $i.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) }
            if ($links[$up]) { return $false }
        }
        $true
    }
    $links = @{}
    foreach ($f in $files) {
        if (-not (Test-Within $f)) { $left.Add($f); continue }
        $one = Get-Item -LiteralPath (Join-Path $from $f) -Force -ErrorAction SilentlyContinue
        if (-not $one -or $one.PSIsContainer) { continue }   # deleted but still known to git, or a submodule
        if ($one.Name -match $secret -or $one.LinkType) { $left.Add($f); continue }
        $dest = Join-Path $work $f
        [IO.Directory]::CreateDirectory((Split-Path $dest)) | Out-Null
        [IO.File]::Copy($one.FullName, $dest); $count++
    }
} else { New-Item -ItemType Directory -Force $work | Out-Null }
"copied $count file(s) to $work$(if ($left.Count) { "; left out (keys, links): $($left -join ', ')" })"

$free = Get-FreeGB; $need = if ($In -eq 'windows') { 3 } else { 1.5 }
if (-not $DryRun -and -not $Force -and $free -lt $need) { Stop-Here "only $free GB of memory is free, $In needs $need. Close something, or -Force." }

# --- Linux ------------------------------------------------------------------------------------------------------
if ($In -eq 'linux') {
    $d = Get-Distro
    if (-not $DryRun) {
        if (-not $d -or -not (Test-Bwrap $d) -or ($Clean -and -not ((Test-Bwrap $d $layers) -and (Test-Clean $d)))) { Stop-Here 'not ready, see -Check.' }
        $home_ = & wsl.exe -d $d --exec sh -c 'echo $HOME'
        $path_ = & wsl.exe -d $d --exec bash -lc 'export NVM_DIR="$HOME/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh" >/dev/null 2>&1; echo "$PATH"'
        $path_ = @(@("$path_" -split ':') + "$home_/.cargo/bin" | Where-Object { $_ -and $_ -notlike '/mnt/*' } | Select-Object -Unique) -join ':'
        $job_ = & wsl.exe -d $d --exec wslpath -a ($job -replace '\\', '/')
        if ($LASTEXITCODE -or -not $job_) { Stop-Here "WSL cannot see $job." }
    } else { $home_ = '<home>'; $path_ = '<path>'; $job_ = '<job>' }
    [IO.File]::WriteAllText((Join-Path $job 'run.sh'), ($Run -replace "`r", '') + "`n", $utf8)
    # only what is named here exists inside; ~/.cargo itself can hold a token, so only its programs
    $box = @('--unshare-all', '--die-with-parent', '--new-session', '--clearenv', '--hostname', 'sandbox',
        '--ro-bind', '/usr', '/usr', '--symlink', 'usr/bin', '/bin', '--symlink', 'usr/sbin', '/sbin', '--symlink', 'usr/lib', '/lib', '--symlink', 'usr/lib64', '/lib64',
        '--ro-bind', '/etc', '/etc', '--proc', '/proc', '--dev', '/dev', '--tmpfs', '/tmp', '--tmpfs', '/home', '--dir', '/home/sandbox',
        '--ro-bind-try', "$home_/.nvm", "$home_/.nvm", '--ro-bind-try', "$home_/.rustup", "$home_/.rustup", '--ro-bind-try', "$home_/.cargo/bin", "$home_/.cargo/bin",
        '--setenv', 'HOME', '/home/sandbox', '--setenv', 'PATH', $path_, '--setenv', 'RUSTUP_HOME', "$home_/.rustup", '--setenv', 'LANG', 'C.UTF-8',
        '--bind', "$job_/work", '/work', '--ro-bind', "$job_/run.sh", '/run.sh', '--chdir', '/work')
    if ($Clean) {
        # everything is written to a layer on the WSL disk (in memory it took over a gigabyte) that is deleted after the
        # command; one left by a run that was cut off goes a day later. uid 0 is only a name inside.
        $layer = "$home_/.local/share/agent-sandbox/run-$(Get-Date -Format 'yyyyMMddHHmmss')-$PID"
        if (-not $DryRun) { & wsl.exe -d $d --exec sh -c "find $home_/.local/share/agent-sandbox -maxdepth 1 -name 'run-*' -mtime +0 -exec chmod -R u+rwx {} + -exec rm -r {} +; mkdir -p $layer/new $layer/work" }
        $box = @('--unshare-all', '--die-with-parent', '--new-session', '--clearenv', '--hostname', 'sandbox', '--uid', '0', '--gid', '0',
            '--overlay-src', "$home_/.local/share/agent-sandbox/$($image.name)", '--overlay', "$layer/new", "$layer/work", '/', '--proc', '/proc', '--dev', '/dev', '--tmpfs', '/tmp',
            '--setenv', 'HOME', '/root', '--setenv', 'PATH', '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin', '--setenv', 'LANG', 'C.UTF-8', '--setenv', 'DEBIAN_FRONTEND', 'noninteractive',
            '--bind', "$job_/work", '/work', '--ro-bind', "$job_/run.sh", '/run.sh', '--chdir', '/work')
        if ($Network) { $box += '--share-net', '--ro-bind', '/etc/resolv.conf', '/etc/resolv.conf' }
    } elseif ($Network) { $box += '--share-net', '--ro-bind-try', '/mnt/wsl/resolv.conf', '/mnt/wsl/resolv.conf' }
    if ($DryRun) { "would run in $($d ?? 'WSL'): bwrap $($box -join ' ') bash /run.sh"; exit 0 }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    & wsl.exe -d $d --exec timeout -k 5 "$($Minutes * 60)" bwrap @box bash /run.sh 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $log
    $code = $LASTEXITCODE
    if ($Clean) { & wsl.exe -d $d --exec sh -c "chmod -R u+rwx $layer; rm -r $layer" }
    if ($code -in 124, 137 -and $clock.Elapsed.TotalSeconds -ge $Minutes * 60) { "stopped after $Minutes minutes"; $code = 124 }
    "exit code $code; the copy and log.txt are in $job"
    exit $code
}

# --- Windows ----------------------------------------------------------------------------------------------------
$xmlJob = [Security.SecurityElement]::Escape($job)
$onOff = { param($x) if ($x) { 'Enable' } else { 'Disable' } }
# no shared clipboard, microphone, camera, printers or graphics card
$config = "<Configuration><Networking>$(& $onOff $Network)</Networking><MemoryInMB>$(if ($free -ge 7) { 4096 } else { 2048 })</MemoryInMB><ClipboardRedirection>Disable</ClipboardRedirection><AudioInput>Disable</AudioInput><VideoInput>Disable</VideoInput><PrinterRedirection>Disable</PrinterRedirection><vGPU>Disable</vGPU>" +
"<MappedFolders><MappedFolder><HostFolder>$xmlJob</HostFolder><SandboxFolder>C:\job</SandboxFolder><ReadOnly>false</ReadOnly></MappedFolder></MappedFolders></Configuration>"
if ($Run) { [IO.File]::WriteAllText((Join-Path $job 'run.cmd'), "@echo off`r`nchcp 65001 >nul`r`ncd /d C:\job\work`r`n$Run`r`nexit /b %errorlevel%`r`n", $utf8) }
if ($DryRun) { "would start Windows Sandbox: $config"; exit 0 }
if (-not (Get-Command wsb.exe -ErrorAction SilentlyContinue)) { Stop-Here 'not ready, see -Check.' }
$started = & wsb.exe start --raw --config $config 2>&1 | Out-String
$id = if ($started -match '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}') { $Matches[0] }
if (-not $id) { Stop-Here "Windows Sandbox did not start: $($started.Trim())" }
$keep = $false
try {
    $as = 'System'
    if ($Show) {
        Start-Process wsb.exe -ArgumentList "connect --id $id" -WindowStyle Hidden   # with & it waits until the window closes
        $as = 'ExistingLogin'
        for ($i = 0; $i -lt 45; $i++) { $null = & wsb.exe exec --id $id -r $as -c 'cmd.exe /c exit 0' 2>&1; if (-not $LASTEXITCODE) { break }; Start-Sleep 2 }
        $keep = $true
        if (-not $Run) { $null = & wsb.exe exec --id $id -r $as -c 'explorer.exe C:\job\work' 2>&1 }
    }
    $code = 0
    if ($Run) {
        $info = [Diagnostics.ProcessStartInfo]::new('wsb.exe'); $info.UseShellExecute = $false; $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true
        foreach ($a in 'exec', '--raw', '--id', $id, '-r', $as, '-c', 'cmd.exe /c C:\job\run.cmd > C:\job\log.txt 2>&1') { $info.ArgumentList.Add($a) }
        $p = [Diagnostics.Process]::Start($info); $said = $p.StandardOutput.ReadToEndAsync(); $bad = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($Minutes * 60000)) { $p.Kill(); $code = 124; "stopped after $Minutes minutes" }
        else {
            $code = $p.ExitCode
            if ($said.Result -match '"ExitCode"\s*:\s*(-?\d+)') { $code = [int]$Matches[1] }
            if (-not (Test-Path -LiteralPath $log)) { "nothing ran: $($said.Result.Trim()) $($bad.Result.Trim())"; $code = 125 }
        }
        if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Encoding utf8 }
    }
} finally { if (-not $keep) { $null = & wsb.exe stop --id $id 2>&1 } }
if ($keep) { "the sandbox window stays open; close it with: wsb stop --id $id" }
"exit code $code; the copy and log.txt are in $job"
exit $code
