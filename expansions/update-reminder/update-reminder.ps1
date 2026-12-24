# Claude Code SessionStart hook (async, so no chat waits for it): once a week looks whether the playbook on
# GitHub is newer than this clone and, if so, asks Claude to tell the user. It never takes an update: hooks
# run from this clone, so the user sees the difference first (scripts/update.ps1).
# - Looking is a git fetch: new commits come into .git, the files in use stay as they are.
# - Silent when there is nothing to say or the check cannot be done (offline, no remote branch, commits of
#   its own). Only a finished look counts, so an interrupted one is repeated at the next start.
# - The message holds a number and a date, no text from the new commits.
param([int]$Days = 7, [string]$TargetHome = $HOME)
$ErrorActionPreference = 'Stop'
try {
    $stamp = Join-Path $TargetHome '.agent-playbook\update-checked'
    if ((Test-Path -LiteralPath $stamp) -and ((Get-Date) - (Get-Item -LiteralPath $stamp).LastWriteTime).TotalDays -lt $Days) { exit 0 }
    $repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)   # the clone's path can hold any letters
    # never ask for a password or a key: no answer means no check
    $env:GIT_TERMINAL_PROMPT = '0'; $env:GCM_INTERACTIVE = 'never'; $env:GIT_ASKPASS = 'echo'
    if (-not $env:GIT_SSH_COMMAND) { $env:GIT_SSH_COMMAND = 'ssh -o BatchMode=yes -o ConnectTimeout=20' }
    function Git { $o = & git.exe -C $repo -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 @args 2>$null; if ($LASTEXITCODE) { exit 0 }; $o }
    New-Item -ItemType Directory -Force (Split-Path $stamp) | Out-Null
    # several chats can start together: one looks, the others stay silent
    try { $lock = [IO.FileStream]::new("$stamp.lock", 'OpenOrCreate', 'ReadWrite', 'None', 1, [IO.FileOptions]::DeleteOnClose) } catch { exit 0 }
    $null = Git fetch -q
    Set-Content -LiteralPath $stamp (Get-Date -Format s)
    $head = Git rev-parse HEAD
    $tip = Git rev-parse '@{u}'
    if ($head -ne $tip) { $null = Git merge-base --is-ancestor HEAD '@{u}' }   # commits of its own: update.ps1 explains that
    if ($head -eq $tip) { exit 0 }
    $n = Git rev-list --count --no-merges 'HEAD..@{u}'
    $date = Git log -1 --format=%cs '@{u}'
    $update = (Join-Path $repo 'scripts\update.ps1') -replace '\\', '/'
    $text = "A newer agent-playbook is out ($n change(s), the latest of $date). At the end of your next answer tell the user in one line, in their language, and offer to show what is new: ``pwsh -File `"$update`"`` shows it and changes nothing. Taking the update is the user's decision: explain it in plain words and get their yes first. If no person reads this session, ignore this."
    @{ hookSpecificOutput = @{ hookEventName = 'SessionStart'; additionalContext = $text } } | ConvertTo-Json -Compress
} catch { }
exit 0
