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
    $h = Join-Path $root $name; New-Item -ItemType Directory -Force (Join-Path $h '.claude'), (Join-Path $h '.gemini') | Out-Null
    [IO.File]::WriteAllText((Join-Path $h '.claude\settings.json'), $settings)
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir (Join-Path $h 'agent-config') -TargetHome $h | Out-Null
    $setup = Join-Path $h 'agent-config\my\setup.md'
    (Get-Content $setup -Raw) -replace '<FILL:[^>]*>', 'test' | Set-Content $setup
    $h
}
function Exp([string]$h, [string]$action, [string]$name) { $script:out = & (Join-Path $repo 'scripts\expansion.ps1') -Action $action -Name $name -TargetHome $h *>&1 | Out-String; $script:code = $LASTEXITCODE }
function Read-Settings([string]$h) { [IO.File]::ReadAllText((Join-Path $h '.claude\settings.json')) | ConvertFrom-Json -AsHashtable -DateKind String }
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
    $twice = @(foreach ($e in $all.hooks.Keys) { $all.hooks[$e] | ForEach-Object { $_.hooks.command } | Group-Object | Where-Object Count -gt 1 | ForEach-Object { "${e}: $($_.Name)" } })
    Check (-not $twice) "no event starts the same command twice $($twice -join '; ')"

    & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $h -ConfigDir (Join-Path $h 'agent-config') | Out-Null
    # Codex cuts AGENTS.md at 32 KiB, Antigravity at 24,000 characters; leave room for the user's own rules
    foreach ($t in @{ f = '.codex\AGENTS.md'; max = 32768 }, @{ f = '.gemini\config\AGENTS.md'; max = 24000 }) {
        $file = Join-Path $h $t.f
        $size = if (Test-Path $file) { (Get-Item $file).Length } else { 0 }
        Check ($size -gt 0 -and $size -le $t.max - 3000) "$($t.f) with every rule: $size bytes, at least 3000 below $($t.max)"
    }

    foreach ($n in $names) { Exp $h disable $n }
    Check ((Canon (Read-Settings $h)) -eq $before) 'all off: the settings are as before'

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
