# Checks scripts/expansion.ps1 in a throwaway home: enable/disable merge settings.json without losing
# or changing anything else (dates, unicode, other hooks), are idempotent, respect -DryRun, stop on a
# conflicting key, and expansion rules reach the deployed instructions.
# Run by CI and by hand: pwsh -File tests/expansions.ps1 [-SettingsCopyOf <a real settings.json>]
# -SettingsCopyOf runs the round trip on a COPY of that file (it is only read, never written).
param([string]$SettingsCopyOf)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-exp-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeDir = Join-Path $root 'home'; $cfg = Join-Path $root 'agent-config'
$settings = Join-Path $homeDir '.claude\settings.json'
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Exp([string]$Action, [string]$Name, [switch]$DryRun, [switch]$Force) {
    $p = @{ Action = $Action; TargetHome = $homeDir }; if ($Name) { $p.Name = $Name }; if ($DryRun) { $p.DryRun = $true }; if ($Force) { $p.Force = $true }
    $o = & (Join-Path $repo 'scripts\expansion.ps1') @p *>&1 | Out-String; $script:code = $LASTEXITCODE; $o
}
function Get-Json($v) { ConvertTo-Json -InputObject $v -Depth 100 -Compress }
function Canon([string]$file) { ConvertTo-Json -InputObject ([IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable -DateKind String) -Depth 100 -Compress }

try {
    New-Item -ItemType Directory -Force (Split-Path $settings) | Out-Null
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfg -TargetHome $homeDir | Out-Null
    $setup = Join-Path $cfg 'my\setup.md'
    (Get-Content $setup -Raw) -replace '<FILL:[^>]*>', 'test' | Set-Content $setup

    if ($SettingsCopyOf) {
        Copy-Item $SettingsCopyOf $settings
        "round trip on a copy of $SettingsCopyOf"
        if ((Get-Content $settings -Raw) -match 'expansions/cleanup-mcp/') { $null = Exp disable cleanup-mcp; Remove-Item (Join-Path $cfg 'expansions.txt') -ErrorAction SilentlyContinue; '(cleanup-mcp was on in the copy: switched off first, so the round trip starts from off)' }
    } else {
        Set-Content $settings -Encoding utf8 -Value @'
{
  "model": "sonnet",
  "note": "2026-12-21T10:00:00Z",
  "text": "Grüße € 日本 / <tag> & \"quotes\"",
  "permissions": { "allow": ["Read"], "deny": [] },
  "hooks": {
    "Stop": [ { "hooks": [ { "type": "command", "command": "echo mine", "timeout": 5 } ] } ],
    "SessionStart": [ { "matcher": "startup", "hooks": [ { "type": "command", "command": "echo start" } ] } ]
  }
}
'@
    }
    $before = Canon $settings

    $out = Exp enable cleanup-mcp -DryRun
    Check ((Canon $settings) -eq $before -and -not (Test-Path (Join-Path $cfg 'expansions.txt'))) 'enable -DryRun changes nothing'

    $out = Exp enable cleanup-mcp
    $after = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable -DateKind String
    $cmds = @($after.hooks.SessionStart.hooks.command) + @($after.hooks.SessionEnd.hooks.command)
    $ours = @($cmds | Where-Object { $_ -match 'expansions/cleanup-mcp/cleanup-mcp\.ps1' })
    Check ($script:code -eq 0 -and $ours.Count -eq 2) "enable adds the SessionStart and SessionEnd hooks with the real path (exit $script:code, found $($ours.Count) of: $($cmds -join ' | '))"
    Check (-not ($cmds -match '<EXPANSION>')) 'no placeholder left'
    Check (Test-Path "$settings.bak") 'a .bak is kept'
    $out = Exp list
    Check ($out -match '\[on\]\s+cleanup-mcp') 'list shows it on'
    $once = Canon $settings
    $out = Exp enable cleanup-mcp
    Check ((Canon $settings) -eq $once -and $out -match 'nothing to change') 'enable twice is a no-op'

    $out = Exp disable cleanup-mcp
    Check ((Canon $settings) -eq $before) 'disable restores the file exactly (dates, unicode, other hooks intact)'
    Check ((Exp list) -match '\[off\]\s+cleanup-mcp') 'list shows it off'

    if (-not $SettingsCopyOf) {
        $out = Exp enable statusline
        Check ((Canon $settings) -match 'expansions/statusline/statusline\.js') 'statusline sets statusLine'
        $out = Exp disable statusline
        Check ((Canon $settings) -eq $before) 'statusline off restores the file'
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable -DateKind String
        $s.statusLine = @{ type = 'command'; command = 'node mine.js' }
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100))
        $out = Exp enable statusline
        Check ($script:code -ne 0 -and $out -match 'different') 'a different existing statusLine stops the enable'
        $out = Exp disable statusline
        $sl = ([IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable).statusLine
        Check ($sl.type -eq 'command' -and $sl.command -eq 'node mine.js' -and $sl.Count -eq 2) 'disable keeps a statusLine that is not the expansion''s, whole'

        # ecc: env, enabledPlugins and extraKnownMarketplaces are merged entry by entry.
        $plain = Canon $settings
        $out = Exp enable ecc
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
        Check ($script:code -eq 0 -and $s.enabledPlugins['ecc@ecc'] -eq $true -and -not $s.extraKnownMarketplaces.ecc.source.ref -and $s.extraKnownMarketplaces.ecc.autoUpdate -eq $true -and $s.env.ECC_HOOK_PROFILE -eq 'standard' -and $s.skillListingBudgetFraction -eq 0.02) "ecc on a file without those keys sets them, the latest version with auto-update (exit $script:code)"
        $out = Exp disable ecc
        Check ((Canon $settings) -eq $plain) 'ecc off removes the keys it created'

        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
        $s.env = [ordered]@{ MY_VAR = 'x' }; $s.enabledPlugins = [ordered]@{ 'other@market' = $true }
        $s.extraKnownMarketplaces = [ordered]@{ market = [ordered]@{ source = [ordered]@{ source = 'github'; repo = 'a/b' } } }
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100))
        $mine = Canon $settings
        $out = Exp enable ecc
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
        Check ($script:code -eq 0 -and $s.env.MY_VAR -eq 'x' -and $s.env.Count -eq 2 -and $s.enabledPlugins['other@market'] -and $s.enabledPlugins['ecc@ecc'] -and $s.extraKnownMarketplaces.Contains('market') -and $s.extraKnownMarketplaces.Contains('ecc')) 'ecc keeps the user''s own env, plugins and marketplaces'
        $once = Canon $settings
        $out = Exp enable ecc
        Check ((Canon $settings) -eq $once -and $out -match 'nothing to change') 'ecc on twice is a no-op'
        $out = Exp disable ecc
        Check ((Canon $settings) -eq $mine) 'ecc off restores the user''s entries exactly'

        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
        $s.env.ECC_HOOK_PROFILE = 'minimal'
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100))
        $conflict = Canon $settings
        $out = Exp enable ecc
        Check ($script:code -ne 0 -and $out -match 'env\.ECC_HOOK_PROFILE' -and (Canon $settings) -eq $conflict) 'a different entry stops ecc, names it and writes nothing'
        $out = Exp enable ecc -Force
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
        Check ($script:code -eq 0 -and $s.env.MY_VAR -eq 'x' -and $s.env.ECC_HOOK_PROFILE -eq 'standard') '-Force replaces only the differing entry'
        $out = Exp disable ecc
        Check ((Canon $settings) -eq $mine) 'ecc off after -Force leaves only the user''s entries'

        # an entry added by an older version: a second one next to it would run the check twice
        $null = Exp enable fast-check
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable -DateKind String
        $now = $s.hooks.Stop[-1].hooks[0].timeout
        $s.hooks.Stop[-1].hooks[0].timeout = 99
        $s.hooks.Stop[-1].hooks = @($s.hooks.Stop[-1].hooks) + @{ type = 'command'; command = 'echo joined' }   # the user's own command next to ours
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100)); $conflict = Canon $settings
        $out = Exp enable fast-check
        Check ($script:code -ne 0 -and $out -match "already has a different 'hooks\.Stop'" -and (Canon $settings) -eq $conflict) 'an older hook entry: enable stops and writes nothing'
        $out = Exp enable fast-check -Force
        $stop = @(([IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable).hooks.Stop)
        $fc = @($stop.hooks | Where-Object { $_.command -match 'stop-check' })
        Check ($script:code -eq 0 -and $fc.Count -eq 1 -and $fc[0].timeout -eq $now -and @($stop.hooks.command) -contains 'echo mine' -and @($stop.hooks.command) -contains 'echo joined') '-Force renews the older hook entry: one is left, other hooks stay'
        $out = Exp enable fast-check
        Check ($script:code -eq 0 -and $out -match 'nothing to change') 'enable again: nothing to change'

        # the user's own command in the same group as ours stays when the expansion goes
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable -DateKind String
        $s.hooks.Stop[-1].hooks = @($s.hooks.Stop[-1].hooks) + @{ type = 'command'; command = 'echo neighbour' }
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100))
        $out = Exp disable fast-check
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable -DateKind String
        $cmds = @($s.hooks.Stop | ForEach-Object { $_.hooks } | ForEach-Object { $_.command })
        Check ($script:code -eq 0 -and $cmds -contains 'echo neighbour' -and $cmds -contains 'echo mine' -and -not ($cmds -match 'stop-check') -and $out -match 'your own command there stays') 'disable takes only our command out of a shared hook group'
        Check ($s.hooks.Stop -is [array] -and $s.hooks.Stop[-1].hooks -is [array] -and $s.hooks.Stop[-1].hooks.Count -eq 1) 'the group that is left keeps its form (a list with one command)'
        $s.hooks.Stop = @($s.hooks.Stop | Where-Object { @($_.hooks.command) -notcontains 'echo neighbour' })
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100))
        $null = Exp enable fast-check

        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable -DateKind String
        $s.hooks.Stop = @($s.hooks.Stop | Where-Object { @($_.hooks.command) -notcontains 'echo joined' })
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100))
        $null = Exp disable fast-check
        Check ((Canon $settings) -eq $mine) 'fast-check off leaves only the user''s entries'
    }

    $out = Exp enable advisor-checkpoints
    & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir -Target claude | Out-Null
    $md = Get-Content (Join-Path $homeDir '.claude\CLAUDE.md') -Raw
    Check ($md -match '## Advisor checkpoints') 'expansion rules reach CLAUDE.md'
    Check ($md.IndexOf('## Advisor checkpoints') -gt $md.IndexOf('# Claude Code only') -and $md -notmatch '# The user''s own rules') 'expansion rules follow the agent part; no own-rules heading without own rules'
    Set-Content (Join-Path $cfg 'my\rules.md') '- OWN-MARK'
    & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir -Target claude | Out-Null
    $md = Get-Content (Join-Path $homeDir '.claude\CLAUDE.md') -Raw
    Check ($md.IndexOf('OWN-MARK') -gt $md.IndexOf('# The user''s own rules') -and $md.IndexOf('# The user''s own rules') -gt $md.IndexOf('## Advisor checkpoints')) 'own rules come after expansion rules'
    $out = Exp disable advisor-checkpoints
    & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir -Target claude | Out-Null
    Check ((Get-Content (Join-Path $homeDir '.claude\CLAUDE.md') -Raw) -notmatch '## Advisor checkpoints') 'disabled expansion rules leave CLAUDE.md'

    if (-not $SettingsCopyOf) {
        # lean: haiku as the default subagent model; its rules come after advisor-checkpoints.
        $base = Canon $settings
        $out = Exp enable lean
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
        Check ($script:code -eq 0 -and $s.env.CLAUDE_CODE_SUBAGENT_MODEL -eq 'haiku') "lean sets the default subagent model to haiku (exit $script:code)"
        $out = Exp enable advisor-checkpoints
        & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir -Target claude | Out-Null
        $md = Get-Content (Join-Path $homeDir '.claude\CLAUDE.md') -Raw
        Check ($md.IndexOf('## Lean limits') -gt $md.IndexOf('## Advisor checkpoints') -and $md.IndexOf('## Advisor checkpoints') -ge 0) 'lean rules come after advisor-checkpoints, so they win'
        $out = Exp disable advisor-checkpoints
        $out = Exp disable lean
        Check ((Canon $settings) -eq $base) 'lean off restores the file'
        $s = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
        if (-not $s.Contains('env')) { $s.env = [ordered]@{} }
        $s.env.CLAUDE_CODE_SUBAGENT_MODEL = 'sonnet'
        [IO.File]::WriteAllText($settings, (ConvertTo-Json $s -Depth 100))
        $out = Exp enable lean
        Check ($script:code -ne 0 -and $out -match 'env\.CLAUDE_CODE_SUBAGENT_MODEL') 'an existing sonnet stops lean and names the entry'
    }

    # rules that left the core for many-chats: whoever had them is told once
    $rulesFile = Join-Path $homeDir '.claude\CLAUDE.md'
    function Deploy { & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir -Target claude -Force *>&1 | Out-String }
    Set-Content $rulesFile "# old`n`n## Other projects belong to their own sessions`n"
    $out = Deploy
    Check ($out -match 'enable many-chats' -and (Get-Content $rulesFile -Raw) -match '(?m)^## Other projects\r?$') 'rules that moved to many-chats: the deploy says how to keep them'
    Check ((Deploy) -notmatch 'enable many-chats') 'said once'
    $null = Exp enable many-chats
    Set-Content $rulesFile "# old`n`n## Other projects belong to their own sessions`n"
    $out = Deploy
    Check ($out -notmatch 'enable many-chats' -and (Get-Content $rulesFile -Raw) -match '## Many chats at once') 'with many-chats on the rules are there and nothing is said'
    $null = Exp disable many-chats

    # Codex and Antigravity: only when they are here, next to the user's own hooks, all files or none
    $cxFile = Join-Path $homeDir '.codex\hooks.json'; $agFile = Join-Path $homeDir '.gemini\config\hooks.json'
    Remove-Item -Recurse -Force (Split-Path $cxFile), (Join-Path $homeDir '.gemini') -ErrorAction SilentlyContinue
    $out = Exp enable guard
    Check ($script:code -eq 0 -and $out -match 'skipped, there is no ~/\.codex' -and $out -match 'skipped, there is no ~/\.gemini' -and -not (Test-Path $cxFile) -and -not (Test-Path $agFile)) 'an agent that is not here is left out, and it says so'
    New-Item -ItemType Directory -Force (Split-Path $cxFile), (Split-Path $agFile) | Out-Null
    [IO.File]::WriteAllText($cxFile, ''); [IO.File]::WriteAllText($agFile, '')
    $out = Exp enable guard
    Check ($script:code -eq 0 -and (Get-Content $agFile -Raw) -match 'agent-playbook-guard' -and (Get-Content $cxFile -Raw) -match 'guard\.mjs') 'empty hook files are filled'
    $null = Exp disable guard
    Set-Content $cxFile '{ "hooks": [] }'
    $out = Exp enable guard
    Check ($script:code -ne 0 -and $out -match 'Repair it first' -and -not ((Get-Content $agFile -Raw) -match 'guard')) 'a hooks file in an unknown form: said, nothing written'
    Set-Content $cxFile '{ "hooks": { "PreToolUse": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] } ] } }'
    Set-Content $agFile '{ "mine": { "Stop": [ { "command": "echo mine" } ] } }'
    $cxWas = Canon $cxFile; $agWas = Canon $agFile
    $out = Exp enable guard -DryRun
    Check ((Canon $cxFile) -eq $cxWas -and (Canon $agFile) -eq $agWas) 'a dry run writes nothing in either'
    $out = Exp enable guard
    $cx = Get-Content $cxFile -Raw | ConvertFrom-Json -AsHashtable; $ag = Get-Content $agFile -Raw | ConvertFrom-Json -AsHashtable
    Check ($out -match '/hooks' -and @($cx.hooks.PreToolUse).Count -eq 2 -and $cx.hooks.UserPromptSubmit -and $ag['agent-playbook-guard'].PreToolUse[0].matcher -eq 'run_command' -and $ag.mine) "the hooks stand next to the user's own, and the trust in Codex is asked for"
    $out = Exp enable guard
    Check ($out -match 'Codex hooks.json: nothing to change' -and $out -match 'Antigravity hooks.json: nothing to change') 'a second time changes nothing'
    $ag['agent-playbook-guard'].PreToolUse[0].hooks[0].timeout = 99; Set-Content $agFile (ConvertTo-Json $ag -Depth 20)
    $null = $cx.hooks.Remove('UserPromptSubmit'); Set-Content $cxFile (ConvertTo-Json $cx -Depth 20); $half = Canon $cxFile
    $out = Exp enable guard
    Check ($script:code -ne 0 -and $out -match 'agent-playbook-guard' -and (Canon $cxFile) -eq $half) 'a conflict in one file: neither is written'
    $out = Exp enable guard -Force; Check ($script:code -eq 0) '-Force renews it'
    $null = Exp disable guard
    Check ((Canon $cxFile) -eq $cxWas -and (Canon $agFile) -eq $agWas) "off: both files are the user's again"

    $was = Get-Content (Join-Path $cfg 'expansions.txt') -Raw
    Add-Content (Join-Path $cfg 'expansions.txt') 'gone-one'
    Check ((Deploy) -match 'disable gone-one') 'an expansion taken out of the playbook: the deploy says what to run'
    $out = Exp disable gone-one
    Check ($script:code -eq 0 -and (Get-Content (Join-Path $cfg 'expansions.txt') -Raw) -eq $was) 'and that works: only its line is gone'
    $out = Exp disable never-there; Check ($script:code -ne 0) 'a name that was never on is refused'

    Add-Content (Join-Path $cfg 'expansions.txt') 'backup'
    $out = Exp list
    Check ($out -match 'config-backup' -and $out -cnotmatch 'MISSING') 'an old ''backup'' entry is read as config-backup'
    & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir -Target claude | Out-Null
    Check ($LASTEXITCODE -eq 0) 'deploy accepts the old name backup'

    # a switched-off backup leaves no failure note that nothing would ever clear
    $notes = (Join-Path $cfg '.sync-failed'), (Join-Path $homeDir '.agent-playbook\backup-failed')
    $notes | ForEach-Object { Set-Content $_ 'x' }
    $null = Exp disable config-backup
    Check (-not ($notes | Where-Object { Test-Path $_ })) 'config-backup off clears its failure notes'

    $out = Exp enable no-such-thing
    Check ($script:code -ne 0) 'an unknown expansion is refused'
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
