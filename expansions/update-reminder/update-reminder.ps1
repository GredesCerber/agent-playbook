# Claude Code SessionStart hook (async, so no chat waits for it): once a week looks whether something the user
# took from GitHub is newer there, and asks Claude to tell the user: this playbook, skills they copied, plugins
# (sources.ps1). It never takes an update: hooks run from this clone and a skill is an instruction to the agent,
# so the user sees the difference first.
# - Looking changes nothing in use: a git fetch into this clone's .git, and temporary folders for the rest.
# - Silent when there is nothing to say or the check cannot be done (offline, no remote branch, commits of
#   its own). The two parts have their own stamps: one that fails does not silence the other. When the playbook
#   has news, skills and plugins wait for the next start: slow answers must not cost that message (60 s limit).
# - The message holds a number, a date and names, no text from GitHub.
param([int]$Days = 7, [int]$PluginDays = 30, [string]$TargetHome = $HOME)
$ErrorActionPreference = 'Stop'
$state = Join-Path $TargetHome '.agent-playbook'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
function Test-Due([string]$name, [int]$after) { $f = Join-Path $state $name; -not (Test-Path -LiteralPath $f) -or ((Get-Date) - (Get-Item -LiteralPath $f).LastWriteTime).TotalDays -ge $after }
function Set-Stamp([string]$name, [datetime]$when = (Get-Date)) { $f = Join-Path $state $name; Set-Content -LiteralPath $f (Get-Date $when -Format s); (Get-Item -LiteralPath $f).LastWriteTime = $when }
function Format-Command([string]$file) { "``pwsh -File `"$((Join-Path $repo $file) -replace '\\', '/')`"``" }

function Get-PlaybookNews {
    function Git { $o = & git.exe -C $repo -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 @args 2>$null; if ($LASTEXITCODE) { throw 'git' }; $o }
    $null = Git fetch -q
    Set-Stamp 'update-checked'
    $head = Git rev-parse HEAD
    $tip = Git rev-parse '@{u}'
    if ($head -eq $tip) { return }
    $null = Git merge-base --is-ancestor HEAD '@{u}'   # commits of its own: update.ps1 explains that
    $n = Git rev-list --count --no-merges 'HEAD..@{u}'
    "A newer agent-playbook is out ($n change(s), the latest of $(Git log -1 --format=%cs '@{u}')): $(Format-Command 'scripts\update.ps1') shows what is new and changes nothing."
}
function Get-SourceNews {
    $withPlugins = Test-Due 'plugins-told' $PluginDays   # a busy plugin changes every day: once a month is enough
    Set-Stamp 'sources-checked' (Get-Date).AddDays(1 - $Days)   # offline or stopped half-way: tried again in a day, not at every start
    $all = @(& (Join-Path $PSScriptRoot 'sources.ps1') -Changed -Seconds 30 -NoPlugins:(-not $withPlugins) -TargetHome $TargetHome)
    if (($all | Where-Object { -not $_.reached }) -and -not ($all | Where-Object changed)) { return }   # someone did not answer and there is nothing to tell yet
    Set-Stamp 'sources-checked'
    $skills = @($all | Where-Object { $_.changed -and $_.kind -eq 'skill' }).name; $plugins = @($all | Where-Object { $_.changed -and $_.kind -eq 'plugin' }).name
    if ($plugins) { Set-Stamp 'plugins-told' }
    $what = @(if ($skills) { "copied skills: $($skills -join ', ')" }; if ($plugins) { "plugins: $($plugins -join ', ')" }) -join '; '
    $refused = @($all | Where-Object kind -eq 'refused')[0].name
    if (-not $what -and -not $refused) { return }
    @(if ($what) { "Changed on GitHub since the user took them ($what)." }
        if ($refused) { "$refused entry(s) of the user's my/skill-sources.json, or the whole file, could not be checked: a mistake in the list." }
        "$(Format-Command 'expansions\update-reminder\sources.ps1') shows the difference or the mistake and changes nothing.") -join ' '
}

try {
    $parts = @(if (Test-Due 'update-checked' $Days) { 'Get-PlaybookNews' }; if (Test-Due 'sources-checked' $Days) { 'Get-SourceNews' })
    if (-not $parts) { exit 0 }
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)   # the clone's path can hold any letters
    # never ask for a password or a key: no answer means no check
    $env:GIT_TERMINAL_PROMPT = '0'; $env:GCM_INTERACTIVE = 'never'; $env:GIT_ASKPASS = 'echo'
    if (-not $env:GIT_SSH_COMMAND) { $env:GIT_SSH_COMMAND = 'ssh -o BatchMode=yes -o ConnectTimeout=20' }
    New-Item -ItemType Directory -Force $state | Out-Null
    # several chats can start together: one looks, the others stay silent
    try { $lock = [IO.FileStream]::new((Join-Path $state 'update-checked.lock'), 'OpenOrCreate', 'ReadWrite', 'None', 1, [IO.FileOptions]::DeleteOnClose) } catch { exit 0 }
    $news = $null
    foreach ($p in $parts) { if (-not $news) { try { $news = & $p } catch { } } }
    if ($news) {
        $text = "$news At the end of your next answer tell the user in one line, in their language, and offer to show it. Taking an update is the user's decision: explain it in plain words and get their yes first. If no person reads this session, ignore this."
        @{ hookSpecificOutput = @{ hookEventName = 'SessionStart'; additionalContext = $text } } | ConvertTo-Json -Compress
    }
} catch { }
exit 0
