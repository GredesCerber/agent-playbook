# The one place that states which PowerShell the playbook needs. The scripts in scripts/ and
# expansions/config-backup/make-private-repo.ps1 start (right after param()) with:
#   if (-not (& <this file>)) { exit 1 }
# The other expansion scripts and hooks do not call it.
# Keep this file, and those scripts, readable by Windows PowerShell 5.1 (ASCII, no newer syntax), so
# an old PowerShell gets this message and not a parse error.
# Why 7.5: expansion.ps1 (and restore.ps1, which calls it) reads settings.json with
# ConvertFrom-Json -DateKind, added in 7.5. Without it, date-like text in your settings is rewritten.
param([string]$Have = "$($PSVersionTable.PSVersion)")
if ([version](($Have -split '-')[0]) -ge [version]'7.5') { return $true }
Write-Host "STOP - agent-playbook needs PowerShell 7.5 or later; this is $Have."
Write-Host "Install or update it: winget install --id Microsoft.PowerShell --source winget"
Write-Host "(other ways: https://aka.ms/powershell). Then open a new terminal and run the script with pwsh, not powershell."
$false
