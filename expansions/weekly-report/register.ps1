# Registers (or removes) the weekly Windows scheduled task that runs weekly-report.ps1 for the
# current user: Sunday 10:00, report-only (the task never passes -Apply). No AI, no tokens.
#   pwsh -File register.ps1               # register or update the task
#   pwsh -File register.ps1 -DryRun       # show what it would do, change nothing
#   pwsh -File register.ps1 -Unregister   # remove the task
param([switch]$Unregister, [switch]$DryRun)
$ErrorActionPreference = 'Stop'
$taskName = 'agent-playbook weekly report'
$script = Join-Path $PSScriptRoot 'weekly-report.ps1'
if ($Unregister) {
    if ($DryRun) { "would remove the scheduled task '$taskName' (if it exists)"; return }
    if (-not $IsWindows) { 'STOP - Task Scheduler needs Windows.'; exit 1 }
    if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
        "removed: $taskName"
    } else { "no task named '$taskName': nothing to remove" }
    return
}
$arg = "-NoProfile -NonInteractive -WindowStyle Hidden -File `"$script`""
if ($DryRun) {
    "would register the scheduled task '$taskName' for the current user:"
    "  weekly, Sunday 10:00, report only"
    "  pwsh $arg"
    return
}
if (-not $IsWindows) { 'STOP - Task Scheduler needs Windows.'; exit 1 }
$pwsh = (Get-Command pwsh).Source
$action = New-ScheduledTaskAction -Execute $pwsh -Argument $arg
$trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 10:00
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Description 'Weekly report-only check of the agent work folder (agent-playbook weekly-report expansion). Report: <work folder>\_report\latest.md' -Force | Out-Null
"registered: $taskName, weekly, Sunday 10:00, report only"
