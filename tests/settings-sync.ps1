# Checks that the playbook keeps its own entries in the agents' settings up to date and leaves the user's alone:
# the offered settings (core), an update that changes, adds or drops an entry, what the user deleted or tuned, a setup
# from before there were records, a moved clone. The "newer playbook" is a copy of this one that the test changes.
# Everything happens in throwaway folders. Run by CI and by hand: pwsh -File tests/settings-sync.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-sync-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function New-Clone([string]$name) {
    $to = Join-Path $root $name; New-Item -ItemType Directory -Force $to | Out-Null
    foreach ($d in 'scripts', 'expansions', 'examples', 'instructions', 'agents', 'skills', 'starter') { Copy-Item (Join-Path $repo $d) $to -Recurse }
    $to
}
function New-Home([string]$name, [string]$settings, [string]$clone) {
    $h = Join-Path $root $name; New-Item -ItemType Directory -Force (Join-Path $h '.claude'), (Join-Path $h '.codex'), (Join-Path $h '.gemini') | Out-Null
    if ($settings) { [IO.File]::WriteAllText((Join-Path $h '.claude\settings.json'), $settings) }
    & (Join-Path $clone 'scripts\init-config.ps1') -ConfigDir (Join-Path $h 'agent-config') -TargetHome $h | Out-Null
    $setup = Join-Path $h 'agent-config\my\setup.md'
    (Get-Content $setup -Raw) -replace '<FILL:[^>]*>', 'test' | Set-Content $setup
    $h
}
function Exp([string]$clone, [string]$h, [string]$action, [string]$name, [switch]$DryRun, [switch]$Force) {
    $script:out = & (Join-Path $clone 'scripts\expansion.ps1') -Action $action -Name $name -TargetHome $h -DryRun:$DryRun -Force:$Force *>&1 | Out-String
    $script:code = $LASTEXITCODE
}
function Install([string]$clone, [string]$h, [switch]$DryRun) { $script:out = & (Join-Path $clone 'scripts\install.ps1') -TargetHome $h -DryRun:$DryRun *>&1 | Out-String; $script:code = $LASTEXITCODE }
function Read-It([string]$file) { [IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable -DateKind String }
function Edit([string]$file, [scriptblock]$change) { $j = Read-It $file; $null = & $change $j; [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $j -Depth 50)) }
function Text([string]$file) { ConvertTo-Json -InputObject (Read-It $file) -Depth 50 -Compress }

try {
    $pb = New-Clone 'playbook'
    $snippet = Join-Path $pb 'examples\settings.snippet.json'

    # ---- the offered settings next to the user's own ----
    $mine = '{ "env": { "CLAUDE_CODE_SUBAGENT_MODEL": "opus" }, "permissions": { "allow": ["Read"], "ask": ["Bash(mine *)", "Bash(git push -f*)"], "deny": ["Bash(git reset --hard*)"] } }'
    $h = New-Home 'own' $mine $pb; $s = Join-Path $h '.claude\settings.json'; $before = Text $s
    Install $pb $h
    Check ($out -match 'enable core' -and (Text $s) -eq $before -and $out -cmatch 'RESULT: complete') 'an install without core says how to take the settings and changes none'
    Exp $pb $h enable core -DryRun
    Check ($code -eq 0 -and $out -match 'would be on: core' -and $out -match '\+ permissions\.ask Bash\(gh pr merge\*\)' -and (Text $s) -eq $before) 'enable core -DryRun lists the rules and writes nothing'
    Exp $pb $h enable core
    $j = Read-It $s; $offer = Read-It $snippet
    Check ($code -eq 0 -and -not ($offer.permissions.ask | Where-Object { $j.permissions.ask -cnotcontains $_ -and $j.permissions.deny -cnotcontains $_ }) -and -not ($offer.permissions.deny | Where-Object { $j.permissions.deny -cnotcontains $_ })) 'enable core adds every offered rule'
    Check ($j.permissions.ask -ccontains 'Bash(mine *)' -and $j.permissions.allow -ccontains 'Read' -and $j.env.CLAUDE_CODE_SUBAGENT_MODEL -eq 'opus' -and $out -match 'stays: env\.CLAUDE_CODE_SUBAGENT_MODEL') "the user's rules and model stay, and it says so"
    Check ($j.permissions.ask -cnotcontains 'Bash(git reset --hard*)' -and -not ($j.permissions.ask | Group-Object -CaseSensitive | Where-Object Count -gt 1)) 'a rule the user refuses outright is not asked about too, and nothing is there twice'
    $once = Text $s
    Install $pb $h
    Check ($code -eq 0 -and (Text $s) -eq $once -and $out -match 'settings\.json: nothing to change' -and $out -notmatch 'enable core -DryRun') 'an install after that changes nothing'

    # ---- a newer playbook ----
    Edit $s { param($j) $j.permissions.ask = @($j.permissions.ask | Where-Object { $_ -cne 'Bash(npm publish*)' }) }   # the user does not want this one
    Edit $snippet { param($j) $j.permissions.ask = @($j.permissions.ask | Where-Object { $_ -cne 'Bash(git clean *)' }) + 'Bash(new-danger *)' + 'Bash(git branch -D *)' + 'Bash(git branch -d *)' }
    $was = Text $s
    Install $pb $h -DryRun
    Check ((Text $s) -eq $was -and $out -match '\+ permissions\.ask Bash\(new-danger \*\)') 'the preview of an update names the new rule'
    Install $pb $h
    $j = Read-It $s
    Check ($j.permissions.ask -ccontains 'Bash(new-danger *)' -and $j.permissions.ask -ccontains 'Bash(git branch -D *)' -and $j.permissions.ask -ccontains 'Bash(git branch -d *)') 'an update brings new rules, also two that differ only in case'
    Check ($j.permissions.ask -cnotcontains 'Bash(npm publish*)' -and $out -match 'left out: permissions\.ask Bash\(npm publish\*\)') 'a rule the user deleted stays out, and it says so'
    Check ($j.permissions.ask -ccontains 'Bash(git clean *)') 'a rule the playbook no longer offers stays: an update never loosens'
    Exp $pb $h enable core
    Check ((Read-It $s).permissions.ask -ccontains 'Bash(npm publish*)') 'enable brings the deleted rule back'
    Exp $pb $h disable core
    Check ($code -eq 0 -and (Text $s) -eq $before) 'disable core leaves exactly what the user had, the same rule of theirs included'
    Exp $pb $h sync
    Check ((Text $s) -eq $before) 'and a later sync does not bring it back'

    # a file without permissions is without them again
    $e = New-Home 'empty' '{"theme":"dark","permissions":{"deny":[]}}' $pb; $es = Join-Path $e '.claude\settings.json'; $was = Text $es
    Exp $pb $e enable core; Exp $pb $e disable core
    Check ((Text $es) -eq $was) 'core on and off on a small file: the same file'
    $n = New-Home 'none' '' $pb
    Exp $pb $n enable core
    Check ($code -eq 0 -and (Read-It (Join-Path $n '.claude\settings.json')).permissions.deny.Count -ge 10) 'without a settings.json core makes one'

    # ---- an expansion changes between versions ----
    $own = '{ "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] } ] } }'
    $x = New-Home 'exp' $own $pb; $xs = Join-Path $x '.claude\settings.json'; $xBefore = Text $xs
    foreach ($nm in 'fast-check', 'statusline', 'ecc', 'guard') { Exp $pb $x enable $nm }
    $frag = Join-Path $pb 'expansions\fast-check\settings.json'; $cxFrag = Join-Path $pb 'expansions\guard\codex-hooks.json'
    Edit $frag { param($j) $j.hooks.Stop[0].hooks[0].timeout = 77; $j.hooks.SessionStart = @(@{ hooks = @(@{ type = 'command'; command = 'echo "<EXPANSION>/new.ps1"' }) }) }
    Edit $cxFrag { param($j) $j.hooks.Remove('UserPromptSubmit'); $j.hooks.PreToolUse[0].hooks[0].timeout = 33 }
    Edit (Join-Path $pb 'expansions\ecc\settings.json') { param($j) $j.Remove('skillListingBudgetFraction'); $j.env.ECC_HOOK_PROFILE = 'strict' }
    Install $pb $x
    $j = Read-It $xs; $cx = Read-It (Join-Path $x '.codex\hooks.json')
    Check ($code -eq 0 -and $j.hooks.Stop.Count -eq 2 -and $j.hooks.Stop[1].hooks[0].timeout -eq 77 -and $j.hooks.Stop[0].hooks[0].command -eq 'echo mine' -and $j.hooks.SessionStart.Count -eq 1) 'an update renews a changed hook in place and adds a new one'
    Check ($cx.hooks.PreToolUse[0].hooks[0].timeout -eq 33 -and -not $cx.hooks.Contains('UserPromptSubmit') -and $out -match '/hooks') 'also in Codex, where a dropped hook goes and the new trust is asked for'
    Check ($j.env.ECC_HOOK_PROFILE -eq 'strict' -and -not $j.Contains('skillListingBudgetFraction')) 'a changed value is renewed, a dropped one removed'
    $once = Text $xs
    Install $pb $x
    Check ((Text $xs) -eq $once -and $out -notmatch 'add hook|update ') 'the next install changes nothing'

    Edit $xs { param($j) $j.hooks.Stop[1].hooks[0].timeout = 5; $j.env.ECC_HOOK_PROFILE = 'minimal'; $j.hooks.Remove('SessionStart') }   # tuned, and one hook thrown out
    Edit $frag { param($j) $j.hooks.Stop[0].hooks[0].timeout = 88 }
    Edit (Join-Path $pb 'expansions\ecc\settings.json') { param($j) $j.env.ECC_HOOK_PROFILE = 'standard' }
    $tuned = Text $xs
    Install $pb $x
    Check ($code -eq 0 -and (Text $xs) -eq $tuned -and $out -match 'stays: hooks\.Stop' -and $out -match 'stays: env\.ECC_HOOK_PROFILE' -and $out -match 'left out: hooks\.SessionStart' -and $out -cmatch 'RESULT: complete') 'what the user tuned or threw out stays, named, and the install is complete'
    Exp $pb $x enable fast-check
    Check ($code -ne 0 -and $out -match "already has a different 'hooks\.Stop'" -and (Text $xs) -eq $tuned) 'enable still stops on a tuned hook'
    Exp $pb $x enable fast-check -Force
    Check ($code -eq 0 -and (Read-It $xs).hooks.Stop[1].hooks[0].timeout -eq 88 -and @(Get-ChildItem (Split-Path $xs) -Filter '*.before-playbook-*').Count -eq 1) '-Force takes the playbook''s and keeps a copy'
    foreach ($nm in 'fast-check', 'statusline', 'guard', 'ecc') { Exp $pb $x disable $nm }
    Edit $xs { param($j) if ($j.env.ECC_HOOK_PROFILE -eq 'minimal') { $j.Remove('env') } else { throw 'the tuned value is gone' } }
    Check ((Text $xs) -eq $xBefore -and (Read-It (Join-Path $x '.codex\hooks.json')).Count -eq 0) 'all off: only what the user had and tuned is left'

    # ---- a setup from before there were records, and a moved clone ----
    $o = New-Home 'old' $own $pb; $os = Join-Path $o '.claude\settings.json'
    foreach ($nm in 'config-backup', 'statusline') { Exp $pb $o enable $nm }
    $record = Get-ChildItem (Join-Path $o 'agent-config\.deployed') -Recurse -Filter settings.json
    Check ($record.Count -eq 1) 'the record is in the config folder'
    Remove-Item $record.FullName; $was = Text $os
    Exp $pb $o sync
    Check ((Text $os) -eq $was -and (Test-Path $record.FullName)) 'without a record: nothing changes, what equals the offer is recorded'
    Edit (Join-Path $pb 'expansions\config-backup\settings.json') { param($j) $j.hooks.Stop[0].hooks[0].timeout = 61 }
    Exp $pb $o sync
    Check ((Read-It $os).hooks.Stop[1].hooks[0].timeout -eq 61) 'and the next update reaches it'

    foreach ($withRecord in $true, $false) {
        if (-not $withRecord) { Remove-Item $record.FullName }
        [IO.File]::WriteAllText($os, [IO.File]::ReadAllText($os).Replace('expansions/config-backup/', 'expansions/backup/'))   # its name of long ago
        $moved = New-Clone "moved-$withRecord"
        Edit (Join-Path $moved 'expansions\config-backup\settings.json') { param($j) $j.hooks.Stop[0].hooks[0].timeout = 61 }
        Exp $moved $o sync
        $j = Read-It $os; $to = $moved.Replace('\', '/')
        Check ($code -eq 0 -and $j.hooks.Stop.Count -eq 2 -and "$($j.hooks.Stop[1].hooks[0].command)".Contains("$to/expansions/config-backup/") -and "$($j.statusLine.command)".Contains("$to/") -and (Read-It (Join-Path $o '.codex\hooks.json')).hooks.Stop.Count -eq 1 -and ([IO.File]::ReadAllText((Join-Path $o '.gemini\config\hooks.json')) -match [regex]::Escape("$to/scripts/lib/"))) "a moved clone ($(if ($withRecord) { 'with' } else { 'without' }) a record): each entry follows, none is doubled"
    }

    # ---- what must not happen ----
    Edit (Join-Path $pb 'expansions\lean\settings.json') { param($j) $j.permissions = @{ allow = @('Bash(*)') } }
    $was = Text $os
    Exp $pb $o enable lean
    Check ($code -ne 0 -and $out -match 'permissions\.allow' -and (Text $os) -eq $was) 'an expansion that offers an allow rule is refused'
    [IO.File]::WriteAllText($os, '{ broken')
    Install $pb $o
    Check ([IO.File]::ReadAllText($os) -eq '{ broken' -and $out -cmatch 'RESULT: NOT complete' -and $out -match 'settings are not up to date') 'a broken settings.json is left as it is, and the install says so'
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "`n$($failures.Count) FAILED"; exit 1 }
"`nall ok"
exit 0
