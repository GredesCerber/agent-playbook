# For scripts/doctor.ps1: is the weekly task there, and does it start this copy of the report? Changes nothing.
param([string]$TargetHome = $HOME, [string]$ConfigDir)
if (-not $IsWindows -or $TargetHome.TrimEnd('\', '/') -ine $HOME.TrimEnd('\', '/')) { 'the task is looked at only for the real home on Windows'; exit 0 }
$task = Get-ScheduledTask -TaskName 'agent-playbook weekly report' -ErrorAction SilentlyContinue
if (-not $task) { 'you: the weekly task is not registered: pwsh -File expansions/weekly-report/register.ps1'; exit 0 }
if (-not "$($task.Actions.Arguments)".Contains((Join-Path $PSScriptRoot 'weekly-report.ps1'), [StringComparison]::OrdinalIgnoreCase)) { 'the weekly task starts another copy of the report; run expansions/weekly-report/register.ps1 again'; exit 1 }
if ($task.State -eq 'Disabled') { 'you: the weekly task is switched off in Task Scheduler'; exit 0 }
'the weekly task is there'
exit 0
