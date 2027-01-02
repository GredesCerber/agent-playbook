# Checks the expansions together, in throwaway homes: every one can be switched on next to all the others,
# the order does not matter, nothing is left after switching all off, hooks point to files that exist, and
# the instructions with every rule still fit the limits of the agents. The other tests try one at a time.
# Hooks are not run here: each has its own test, and some act on the whole computer.
# Run by CI and by hand: pwsh -File tests/all-on.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-all-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
$names = @((Get-ChildItem (Join-Path $repo 'expansions') -Directory).Name)
# enable stops here on purpose: the settings offered at the install say sonnet, lean says haiku (see its README)
$known = @{ lean = 'env\.CLAUDE_CODE_SUBAGENT_MODEL' }

function New-Home([string]$name, [string]$settings) {
    $h = Join-Path $root $name; New-Item -ItemType Directory -Force (Join-Path $h '.claude'), (Join-Path $h '.gemini'), (Join-Path $h '.codex') | Out-Null
    [IO.File]::WriteAllText((Join-Path $h '.claude\settings.json'), $settings)
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir (Join-Path $h 'agent-config') -TargetHome $h | Out-Null
    $setup = Join-Path $h 'agent-config\my\setup.md'
    (Get-Content $setup -Raw) -replace '<FILL:[^>]*>', 'test' | Set-Content $setup
    $h
}
function Exp([string]$h, [string]$action, [string]$name) { $script:out = & (Join-Path $repo 'scripts\expansion.ps1') -Action $action -Name $name -TargetHome $h *>&1 | Out-String; $script:code = $LASTEXITCODE }
function Read-Settings([string]$h, [string]$file = '.claude\settings.json') { [IO.File]::ReadAllText((Join-Path $h $file)) | ConvertFrom-Json -AsHashtable -DateKind String }
# the same content reads the same whatever the order of keys and hook groups
function Canon($v) {
    if ($v -is [Collections.IDictionary]) { '{' + ((@($v.Keys) | Sort-Object | ForEach-Object { "$_=$(Canon $v[$_])" }) -join ',') + '}' }
    elseif ($v -is [Collections.IList]) { '[' + ((@($v | ForEach-Object { Canon $_ }) | Sort-Object) -join ',') + ']' }
    else { ConvertTo-Json -InputObject $v -Compress }
}

try {
    $own = '{ "model": "sonnet", "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] } ] } }'
    $h = New-Home 'forward' $own; $before = Canon (Read-Settings $h)
    $stopped = @(foreach ($n in $names) { Exp $h enable $n; if ($code) { "${n}: $($out.Trim())" } })
    Check (-not $stopped) "all $($names.Count) expansions switch on together $($stopped -join '; ')"
    $all = Read-Settings $h

    $r = New-Home 'backward' $own
    foreach ($n in $names[($names.Count - 1)..0]) { Exp $r enable $n }
    Check ((Canon (Read-Settings $r)) -eq (Canon $all)) 'the other order gives the same settings'

    $commands = @($all.hooks.Values | ForEach-Object { $_ } | ForEach-Object { $_.hooks.command }) + $all.statusLine.command
    $files = @($commands | ForEach-Object { if ($_ -match '"([^"]+/expansions/[^"]+)"') { $Matches[1] } })
    Check ($files.Count -eq @($commands | Where-Object { $_ -match '/expansions/' }).Count -and $files.Count -ge 5 -and -not ($files | Where-Object { -not (Test-Path -LiteralPath $_) })) "the $($files.Count) scripts named in the settings exist"
    # Codex and Antigravity: the same four expansions, and every script they name is there
    $cx = Read-Settings $h '.codex\hooks.json'; $ag = Read-Settings $h '.gemini\config\hooks.json'
    $text = (ConvertTo-Json $cx -Depth 20) + (ConvertTo-Json $ag -Depth 20)
    $named = @([regex]::Matches($text, '\\"([^"]+\.(ps1|mjs))\\"') | ForEach-Object { $_.Groups[1].Value })
    Check ($text -notmatch '<(EXPANSION|PLAYBOOK)>' -and $named.Count -ge 8 -and -not ($named | Where-Object { -not (Test-Path -LiteralPath $_) })) "the $($named.Count) scripts named in the hooks of Codex and Antigravity exist"
    Check (@($cx.hooks.Stop).Count -eq 2 -and @($cx.hooks.PreToolUse).Count -eq 1 -and (@($ag.Keys | Sort-Object) -join ',') -eq 'agent-playbook-config-backup,agent-playbook-fast-check,agent-playbook-guard,agent-playbook-update-reminder' -and @($cx.hooks.SessionStart).Count -eq 1) 'guard, fast-check, config-backup and update-reminder are in both'
    $twice = @(foreach ($e in $all.hooks.Keys) { $all.hooks[$e] | ForEach-Object { $_.hooks.command } | Group-Object | Where-Object Count -gt 1 | ForEach-Object { "${e}: $($_.Name)" } })
    Check (-not $twice) "no event starts the same command twice $($twice -join '; ')"

    & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $h -ConfigDir (Join-Path $h 'agent-config') | Out-Null
    # Codex cuts AGENTS.md at 32 KiB, Antigravity at 24,000 characters; leave room for the user's own rules
    foreach ($t in @{ f = '.codex\AGENTS.md'; max = 32768 }, @{ f = '.gemini\config\AGENTS.md'; max = 24000 }) {
        $file = Join-Path $h $t.f
        $size = if (Test-Path $file) { (Get-Item $file).Length } else { 0 }
        Check ($size -gt 0 -and $size -le $t.max - 3000) "$($t.f) with every rule: $size bytes, at least 3000 below $($t.max)"
    }

    $has = @{}; foreach ($f in '.claude\CLAUDE.md', '.codex\AGENTS.md', '.gemini\config\AGENTS.md') { $has[$f] = [IO.File]::ReadAllText((Join-Path $h $f)) }
    $own = @($has.Keys | Where-Object { $has[$_] -match '(?m)^## ECC agents' -and $has[$_] -match '(?m)^In Claude Code:' })
    $other = @($has.Keys | Where-Object { $has[$_] -match '(?m)^## ECC agents|^In Claude Code:' })
    $shared = @($has.Keys | Where-Object { $has[$_] -match '(?m)^## Many chats at once' -and $has[$_] -match '(?m)^## One agent or several' })
    Check (($own -join ',') -eq '.claude\CLAUDE.md' -and $other.Count -eq 1 -and $shared.Count -eq 3) 'rules for one agent reach that agent only, the others reach all three'

    foreach ($n in $names) { Exp $h disable $n }
    Check ((Canon (Read-Settings $h)) -eq $before) 'all off: the settings are as before'
    Check ((Read-Settings $h '.codex\hooks.json').Count + (Read-Settings $h '.gemini\config\hooks.json').Count -eq 0) 'and nothing is left in Codex and Antigravity'

    $s = New-Home 'snippet' ([IO.File]::ReadAllText((Join-Path $repo 'examples\settings.snippet.json')))
    $wrong = @(foreach ($n in $names) {
            Exp $s enable $n
            if ($known.ContainsKey($n)) { if (-not $code -or $out -notmatch $known[$n]) { "$n no longer stops: take it off the list here and in its README" } }
            elseif ($code) { "${n}: $($out.Trim())" }
        })
    Check (-not $wrong) "on top of the settings offered at the install, only the known conflicts stop $($wrong -join '; ')"
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "`n$($failures.Count) FAILED"; exit 1 }
"`nall ok"
