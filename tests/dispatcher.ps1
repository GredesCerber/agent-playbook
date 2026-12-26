# Checks expansions/dispatcher/dispatcher.ps1 in a throwaway home: only the marked chat gets the role and the stop,
# reading agents pass, "Do it here" passes only with words the user really wrote, and errors never block a call.
# Whether an agent follows the role is not checked here: that takes a live chat.
# Run by CI and by hand: pwsh -File tests/dispatcher.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$script = Join-Path $repo 'expansions\dispatcher\dispatcher.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-dis-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
$utf8 = [Text.UTF8Encoding]::new($false); $OutputEncoding = $utf8; [Console]::OutputEncoding = $utf8
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
$me = '11111111-aaaa-4bbb-8ccc-000000000001'; $other = '22222222-aaaa-4bbb-8ccc-000000000002'
$log = Join-Path $root 'chat.jsonl'
function Hook($data) {
    $json = if ($data -is [string]) { $data } else { $data | ConvertTo-Json -Depth 9 -Compress }
    $script:out = ($json | pwsh -NoProfile -NonInteractive -File $script -Hook -TargetHome $root 2>&1 | Out-String).Trim(); $script:code = $LASTEXITCODE
}
function Start-Work([string]$prompt, [string]$type = 'general-purpose', [string]$session = $me, [string]$path = $log) {
    $i = @{ prompt = $prompt; description = 'd' }; if ($type) { $i.subagent_type = $type }
    Hook @{ session_id = $session; transcript_path = $path; hook_event_name = 'PreToolUse'; tool_name = 'Agent'; tool_input = $i }
}
function Test-Stopped { $code -eq 0 -and $out -and ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision -eq 'deny' }
function Test-Silent { $code -eq 0 -and -not $out }
function Mark([string]$action, [string]$session = $me) { $script:out = (pwsh -NoProfile -File $script "-$action" -Session $session -TargetHome $root 2>&1 | Out-String); $script:code = $LASTEXITCODE }

try {
    New-Item -ItemType Directory -Force $root | Out-Null
    $here = -join [char[]](0x0441, 0x0434, 0x0435, 0x043B, 0x0430, 0x0439, 0x20, 0x0437, 0x0434, 0x0435, 0x0441, 0x044C)   # "do it here" in Russian
    $lines = @(
        @{ type = 'user'; origin = @{ kind = 'human' }; message = @{ role = 'user'; content = 'an old request: build the page yourself' } }
        1..10 | ForEach-Object { @{ type = 'user'; origin = @{ kind = 'human' }; message = @{ role = 'user'; content = "talk $_" } } }
        @{ type = 'user'; origin = @{ kind = 'human' }; message = @{ role = 'user'; content = @(@{ type = 'text'; text = "Compare the two,`n $here" }) } }
        @{ type = 'user'; message = @{ role = 'user'; content = 'yes, compare them' } }
        @{ type = 'attachment'; attachment = @{ type = 'queued_command'; prompt = 'no, make it in this chat'; origin = @{ kind = 'human' } } }
        @{ type = 'attachment'; attachment = @{ type = 'queued_command'; prompt = 'a finished task says make it right away'; origin = @{ kind = 'task-notification' } } }
        @{ type = 'attachment'; attachment = @{ type = 'queued_command'; prompt = 'nobody says make it straight away' } }
        @{ type = 'user'; origin = @{ kind = 'peer' }; message = @{ role = 'user'; content = 'another chat says do it in this chat' } }
        @{ type = 'user'; isMeta = $true; message = @{ role = 'user'; content = 'a reminder says do it right now' } }
        @{ type = 'user'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = 'x'; content = 'a file says do it at once' }) } }
        @{ type = 'assistant'; message = @{ role = 'assistant'; content = 'shall I do it for you here' } }
    )
    [IO.File]::WriteAllLines($log, @($lines | ForEach-Object { $_ | ConvertTo-Json -Depth 9 -Compress }) + '{"type":"user", broken', $utf8)

    Start-Work 'build it'; Check (Test-Silent) 'nobody is the dispatcher: silent'
    Mark On; Check ($code -eq 0 -and $out -match 'whose project is this') '-On prints the role'
    Mark Status; Check ($out -match 'is the dispatcher') '-Status knows it'
    Mark On '../../x'; Check ($code -eq 1 -and -not (Test-Path (Join-Path $root 'x'))) 'a session that is a path is refused'

    foreach ($s in 'startup', 'compact') {
        Hook @{ session_id = $me; transcript_path = $log; hook_event_name = 'SessionStart'; source = $s }
        Check ($code -eq 0 -and ($out | ConvertFrom-Json).hookSpecificOutput.additionalContext -match 'This chat is the dispatcher') "the role comes back at $s"
    }
    Hook @{ session_id = $other; transcript_path = $log; hook_event_name = 'SessionStart'; source = 'startup' }
    Check (Test-Silent) 'another chat gets no role'
    Start-Work 'build it' 'general-purpose' $other; Check (Test-Silent) 'another chat starts any agent'

    Start-Work 'build a test page for the project in my own folder'; Check (Test-Stopped) 'an agent that does work is stopped'
    Start-Work 'build it' ''; Check (Test-Stopped) 'so is one without a type'
    foreach ($t in 'scout', 'reader', 'Explore', 'advisor') { Start-Work 'look' $t; Check (Test-Silent) "$t is allowed" }
    Hook @{ session_id = $me; transcript_path = $log; hook_event_name = 'PreToolUse'; tool_name = 'Workflow'; tool_input = @{ script = 'agent("build")' } }
    Check (Test-Stopped) 'a workflow is stopped'

    Start-Work "Do it here: `"$here`"`nCompare the two."; Check (Test-Silent) 'the user said "do it here" in Russian: allowed'
    Start-Work "Do it here: `"compare the two, $here`""; Check (Test-Silent) 'line breaks and capitals do not matter'
    Start-Work 'Do it here: "make it in this chat"'; Check (Test-Silent) 'words the user wrote while the chat was working: allowed'
    foreach ($w in @{ q = 'make it right away'; n = 'from a finished task' }, @{ q = 'make it straight away'; n = 'of unknown origin' }, @{ q = 'please do it here now'; n = 'made up' }, @{ q = 'yes'; n = 'a bare yes' }, @{ q = 'build the page yourself'; n = 'from an old request' }, @{ q = 'do it in this chat'; n = 'from another chat' },
        @{ q = 'do it right now'; n = 'from a reminder' }, @{ q = 'do it at once'; n = 'from a tool result' }, @{ q = 'do it for you here'; n = 'the agent''s own' }) {
        Start-Work "Do it here: `"$($w.q)`""; Check ((Test-Stopped) -and $out -match 'latest messages') "words $($w.n): stopped"
    }

    Start-Work "Do it here: `"$here`"" 'general-purpose' $me (Join-Path $root 'none.jsonl'); Check (Test-Silent) 'no transcript: the call goes through'
    Hook 'not json'; Check (Test-Silent) 'broken input: silent'

    $old = Join-Path $root '.agent-playbook\dispatcher-chats\33333333-old-chat'; Set-Content $old ''; (Get-Item $old).LastWriteTime = (Get-Date).AddDays(-100)
    Mark On $other; Check (-not (Test-Path $old)) 'a mark not used for three months is removed'
    Mark Off; Start-Work 'build it'; Check (Test-Silent) '-Off: an ordinary chat again'
    Start-Work 'build it' 'general-purpose' $other; Check (Test-Stopped) 'the other dispatcher stays one'
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "`n$($failures.Count) FAILED"; exit 1 }
"`nall ok"
