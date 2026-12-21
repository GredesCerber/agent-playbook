# Base toolchain in WSL for local CI (ci-wsl.ps1 in this folder). Safe to run again: each step
# checks first and skips what is already there.
#   pwsh -File wsl-setup.ps1                    # install what is missing (default distro, Node and Rust)
#   pwsh -File wsl-setup.ps1 -Check             # only report what is installed and what is outdated
#   pwsh -File wsl-setup.ps1 -Update            # also upgrade: apt packages, nvm to its latest release, rustup and stable Rust
#   pwsh -File wsl-setup.ps1 -Distro Ubuntu -Tools node   # pick a distro, or only some languages
# What it sets up:
#   as root (through `wsl -u root`, which asks no password): build-essential git curl ca-certificates
#     pkg-config libssl-dev (Debian/Ubuntu only; other distros stop with a message)
#   as the distro's default user: nvm (Node itself comes per project from .nvmrc, installed by
#     ci-wsl.ps1) and rustup (minimal profile; projects pin Rust in rust-toolchain.toml)
# Deliberately not done: passwordless sudo. Root is reachable from Windows without a password
# already; NOPASSWD would only give silent root to code running inside WSL (CI scripts, npm
# postinstall, cargo build scripts).
# Project-specific system libraries (browser deps for Playwright and the like) stay with the project.
param(
    [string]$Distro,
    [ValidateSet('node', 'rust')] [string[]]$Tools = @('node', 'rust'),
    [string]$NvmVersion,          # default: the latest nvm release on GitHub
    [switch]$Check,
    [switch]$Update
)
$ErrorActionPreference = 'Stop'
$d = if ($Distro) { @('-d', $Distro) } else { @() }

if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    "STOP - WSL is not installed. In an administrator PowerShell run: wsl --install -d Ubuntu, restart, open Ubuntu once to create your user, then run this again."; exit 1
}
foreach ($i in 1, 2) { wsl.exe @d -e true 2>$null; if ($LASTEXITCODE -eq 0) { break } }
if ($LASTEXITCODE) { "STOP - no WSL distribution starts. Install one (wsl --install -d Ubuntu) or try 'wsl --shutdown' and run again."; exit 1 }
$null = wsl.exe @d -e sh -c 'command -v apt-get' 2>$null
if ($LASTEXITCODE) { "STOP - this distribution has no apt-get. The script supports Debian and Ubuntu; install the build tools, nvm and rustup by hand."; exit 1 }

function Invoke-WslScript([string]$body, [switch]$AsRoot) {
    # pass the script as a file with LF line endings: no quoting through wsl.exe arguments
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("wsl-setup-{0}.sh" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
    [IO.File]::WriteAllText($tmp, ($body -replace "`r`n", "`n"), [Text.UTF8Encoding]::new($false))
    $full = [IO.Path]::GetFullPath($tmp)
    $tmpWsl = '/mnt/' + $full.Substring(0, 1).ToLower() + '/' + ($full.Substring(3) -replace '\\', '/')
    try {
        # Out-Host: keep the output on screen, so the function returns only the exit code
        if ($AsRoot) { wsl.exe @d -u root -e bash $tmpWsl | Out-Host } else { wsl.exe @d -e bash $tmpWsl | Out-Host }
        return $LASTEXITCODE
    } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
}

if (-not $NvmVersion) {
    try { $NvmVersion = (Invoke-RestMethod 'https://api.github.com/repos/nvm-sh/nvm/releases/latest' -TimeoutSec 15).tag_name } catch {}
    if (-not $NvmVersion) { $NvmVersion = 'v0.42.0'; "note: could not ask GitHub for the latest nvm; using $NvmVersion" }
}
$packages = 'build-essential git curl ca-certificates pkg-config libssl-dev'
$node = [int]($Tools -contains 'node'); $rust = [int]($Tools -contains 'rust')

$report = @'
set -u
for p in __PKGS__; do dpkg -s "$p" >/dev/null 2>&1 && echo "apt $p: installed" || echo "apt $p: MISSING"; done
n=$(apt list --upgradable 2>/dev/null | grep -c upgradable); echo "apt: $n package(s) can be upgraded"
if [ __NODE__ = 1 ]; then
  if [ -s "$HOME/.nvm/nvm.sh" ]; then v=$(. "$HOME/.nvm/nvm.sh" && nvm --version); echo "nvm: v$v (latest __NVM__)$( [ "v$v" = "__NVM__" ] || echo ' - OUTDATED')"; else echo "nvm: MISSING"; fi
fi
if [ __RUST__ = 1 ]; then
  [ -x "$HOME/.cargo/bin/rustup" ] && echo "rustup: $("$HOME/.cargo/bin/rustup" --version 2>/dev/null)" || echo "rustup: MISSING"
fi
'@.Replace('__PKGS__', $packages).Replace('__NODE__', $node).Replace('__RUST__', $rust).Replace('__NVM__', $NvmVersion)
if ($Check) { exit (Invoke-WslScript $report) }

$rootPart = @'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
need=()
for p in __PKGS__; do dpkg -s "$p" >/dev/null 2>&1 || need+=("$p"); done
if [ ${#need[@]} -gt 0 ] || [ __UPDATE__ = 1 ]; then apt-get update -q; fi
if [ ${#need[@]} -gt 0 ]; then echo "wsl-setup: installing ${need[*]}"; apt-get install -y -q --no-install-recommends "${need[@]}"; else echo "wsl-setup: apt packages already installed"; fi
if [ __UPDATE__ = 1 ]; then echo "wsl-setup: upgrading apt packages (no release upgrade)"; apt-get upgrade -y -q; fi
'@.Replace('__PKGS__', $packages).Replace('__UPDATE__', [int][bool]$Update)
"== system packages (as root)"
if (Invoke-WslScript $rootPart -AsRoot) { "STOP - apt step failed."; exit 1 }

$userPart = @'
set -euo pipefail
[ "$(id -u)" -ne 0 ] || { echo "wsl-setup: the user part must not run as root (make a normal user in this distro first)"; exit 1; }
if [ __NODE__ = 1 ]; then
  cur=""; [ -s "$HOME/.nvm/nvm.sh" ] && cur="v$(. "$HOME/.nvm/nvm.sh" && nvm --version)"
  if [ -z "$cur" ] || { [ __UPDATE__ = 1 ] && [ "$cur" != "__NVM__" ]; }; then
    echo "wsl-setup: installing nvm __NVM__${cur:+ (was $cur)}"
    curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/__NVM__/install.sh" | PROFILE=/dev/null bash
    # PROFILE=/dev/null: the installer leaves shell profiles alone; add the lines once, ourselves
    grep -q 'NVM_DIR' "$HOME/.bashrc" 2>/dev/null || printf '\nexport NVM_DIR="$HOME/.nvm"\n[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"\n' >> "$HOME/.bashrc"
  else echo "wsl-setup: nvm $cur already installed"; fi
fi
if [ __RUST__ = 1 ]; then
  if [ -x "$HOME/.cargo/bin/rustup" ]; then
    echo "wsl-setup: rustup already installed"
    if [ __UPDATE__ = 1 ]; then "$HOME/.cargo/bin/rustup" self update && "$HOME/.cargo/bin/rustup" update stable; fi
  else
    echo "wsl-setup: installing rustup (minimal profile)"
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
  fi
fi
'@.Replace('__NODE__', $node).Replace('__RUST__', $rust).Replace('__NVM__', $NvmVersion).Replace('__UPDATE__', [int][bool]$Update)
"== languages (as $((wsl.exe @d -e whoami) -join ''))"
if (Invoke-WslScript $userPart) { "STOP - user step failed."; exit 1 }

"== result"
exit (Invoke-WslScript $report)
