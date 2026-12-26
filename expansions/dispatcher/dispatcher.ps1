# Makes one chat the dispatcher: it hands requests to the chats of the projects and does no project work itself.
#   pwsh -File dispatcher.ps1 -On | -Off | -Status     run by Claude inside that chat (it knows its own session)
#   dispatcher.ps1 -Hook                               started by settings.json; silent in every other chat
# The mark is an empty file named after the session in ~/.agent-playbook/dispatcher-chats.
# -Hook, SessionStart: prints role.md again, because a compaction or a restart loses it.
# -Hook, PreToolUse: stops an agent that does work. Reading and advice stay allowed, and so does work the user
#   told this chat to do: the prompt then holds  Do it here: "<the user's words>"  and the words are looked up in
#   the user's latest messages. It guards against habit, not against a lie, and cannot see work done by hand.
# On an error of its own it lets the call through.
param([switch]$On, [switch]$Off, [switch]$Status, [switch]$Hook, [string]$Session = $env:CLAUDE_CODE_SESSION_ID, [string]$TargetHome = $HOME)
$ErrorActionPreference = 'Stop'
$marks = Join-Path $TargetHome '.agent-playbook\dispatcher-chats'
$reading = 'scout', 'reader', 'Explore', 'advisor', 'web-fetch', 'claude-code-guide'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
function Get-Mark([string]$id) { if ($id -match '^[A-Za-z0-9-]{8,64}\z') { Join-Path $marks $id } }
function Get-Role { [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'role.md'), $utf8) }
function Format-Words([string]$s) { ($s -replace '\s+', ' ').Trim() }

# The user's latest messages. A long chat's transcript is tens of MB and is still being written: only its end is read.
function Get-UserWords([string]$file, [int]$last = 10) {
    $s = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        $tail = 24MB
        if ($s.Length -gt $tail) { $null = $s.Seek(-$tail, 'End') }
        $r = [IO.StreamReader]::new($s, $utf8)
        if ($s.Length -gt $tail) { $null = $r.ReadLine() }   # cut in the middle
        $lines = [Collections.Generic.List[string]]::new()
        while ($null -ne ($l = $r.ReadLine())) { if ($l.Contains('"type":"queued_command"') -or ($l.Contains('"type":"user"') -and -not $l.Contains('"type":"tool_result"'))) { $lines.Add($l) } }
    } finally { $s.Dispose() }
    $said = foreach ($l in $lines) {
        $d = try { $l | ConvertFrom-Json -AsHashtable } catch { continue }
        # written while the chat was working: an attachment. Reports of agents and tasks look the same, without "human"
        $queued = $d.type -eq 'attachment' -and $d.attachment.type -eq 'queued_command' -and $d.attachment.origin.kind -eq 'human'
        # other chats, agents and Claude Code itself also write "user" lines
        if (-not $queued -and ($d.type -ne 'user' -or $d.isMeta -or $d.isCompactSummary -or $d.isSidechain -or ($d.origin -and $d.origin.kind -ne 'human'))) { continue }
        $c = if ($queued) { $d.attachment.prompt } else { $d.message.content }
        Format-Words $(if ($c -is [string]) { $c } else { @($c | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join ' ' })
    }
    @($said | Select-Object -Last $last)
}

if ($Hook) {
    try {
        if (-not (Test-Path -LiteralPath $marks)) { exit 0 }
        $in = [IO.StreamReader]::new([Console]::OpenStandardInput(), $utf8).ReadToEnd() | ConvertFrom-Json
        $mark = Get-Mark $in.session_id
        if (-not $mark -or -not (Test-Path -LiteralPath $mark)) { exit 0 }
        if ($in.hook_event_name -eq 'SessionStart') {
            (Get-Item -LiteralPath $mark).LastWriteTime = Get-Date
            [Console]::Out.WriteLine((@{ hookSpecificOutput = @{ hookEventName = 'SessionStart'; additionalContext = (Get-Role) } } | ConvertTo-Json -Compress))
            exit 0
        }
        if ($in.hook_event_name -ne 'PreToolUse' -or $reading -contains $in.tool_input.subagent_type) { exit 0 }
        $why = 'This chat is the dispatcher. Whose project is this work? Send the brief to that project''s chat, or propose a new chat in its folder. A trial, a comparison or a prototype for a project is its work too. Do not do it by hand instead.'
        $text = "$($in.tool_input.prompt)$($in.tool_input.script)"
        if ($text -match 'Do it here:\s*["\u00AB\u201C](.+?)["\u00BB\u201D]') {
            $words = Format-Words $Matches[1]
            if ($words.Length -ge 8 -and (Get-UserWords $in.transcript_path | Where-Object { $_.Contains($words, [StringComparison]::OrdinalIgnoreCase) })) { exit 0 }
            $why = "The words after `"Do it here:`" are not in the user's latest messages, or are too short to say it. Quote exactly what the user wrote when they told this chat to do the work itself. If they did not: $why"
        } else { $why += ' Only if the user told this chat to do it itself, put the line  Do it here: "<their exact words>"  into the prompt; a "yes" to a proposal is not that.' }
        [Console]::Out.WriteLine((@{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'deny'; permissionDecisionReason = $why } } | ConvertTo-Json -Compress))
    } catch { }
    exit 0
}

$mark = Get-Mark $Session
if (-not $mark) { 'STOP - no session: Claude Code runs this inside the chat that becomes the dispatcher (or pass -Session <id>).'; exit 1 }
if ($On) {
    New-Item -ItemType Directory -Force $marks | Out-Null
    # chats that did not start for three months are gone
    Get-ChildItem -LiteralPath $marks -File | Where-Object LastWriteTime -lt (Get-Date).AddDays(-90) | Remove-Item
    [IO.File]::WriteAllText($mark, '')
    'This chat is now the dispatcher. Your role, from now on:'; ''
    Get-Role
} elseif ($Off) {
    Remove-Item -LiteralPath $mark -ErrorAction SilentlyContinue
    'This chat is no longer the dispatcher: the role you were given earlier no longer applies.'
} else { if (Test-Path -LiteralPath $mark) { 'This chat is the dispatcher.' } else { 'This chat is not the dispatcher.' } }
exit 0
