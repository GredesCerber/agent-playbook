# For scripts/doctor.ps1: is the backup running? Changes nothing.
param([string]$TargetHome = $HOME, [string]$ConfigDir)
$failed = @((Join-Path $ConfigDir '.sync-failed'), (Join-Path $TargetHome '.agent-playbook\backup-failed') | Where-Object { Test-Path -LiteralPath $_ })
if ($failed) { "the last backup failed: $((Get-Content -LiteralPath $failed[0] -TotalCount 1)) ($($failed[0]))"; exit 1 }
$stamp = Join-Path $ConfigDir '.last-sync'
if (-not (Test-Path -LiteralPath $stamp)) { 'you: no backup has run yet: it starts after the next answer of the agent'; exit 0 }
"last run $((Get-Item -LiteralPath $stamp -Force).LastWriteTime.ToString('yyyy-MM-dd HH:mm'))"
exit 0
