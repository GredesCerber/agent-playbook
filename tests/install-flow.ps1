# End-to-end check of the install flow in a throwaway home: init-config, install with whole-file
# overrides and per-agent rules from my/, the deploy record, and the guard against a config folder
# inside the playbook clone. Run by CI and by hand: pwsh -File tests/install-flow.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-test-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeDir = Join-Path $root 'home'; $cfg = Join-Path $root 'agent-config'
New-Item -ItemType Directory -Force $homeDir | Out-Null
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }

try {
    # 1. init-config: my/ from the templates and the pointer
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfg -TargetHome $homeDir | Out-Null
    Check (Test-Path (Join-Path $cfg 'my\setup.md')) 'init-config creates my/setup.md'
    Check (Test-Path (Join-Path $homeDir '.agent-playbook\config.json')) 'init-config writes the pointer'

    # 2. deploy refuses an unfilled setup.md
    $out = & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $homeDir *>&1 | Out-String
    Check ($LASTEXITCODE -ne 0 -and $out -match 'fill in') 'deploy stops while <FILL: is left'

    # 3. homebrew: fill setup, per-agent rules, an agent override, an extra agent, a starter override
    $my = Join-Path $cfg 'my'
    (Get-Content (Join-Path $my 'setup.md') -Raw) -replace '<FILL:[^>]*>', 'test' | Set-Content (Join-Path $my 'setup.md')
    Set-Content (Join-Path $my 'rules.md') "## Mine`n`n- SHARED-RULE-MARK"
    Set-Content (Join-Path $my 'rules.claude.md') "- CLAUDE-ONLY-MARK"
    $adv = (Get-Content (Join-Path $repo 'agents\claude\advisor.md') -Raw) -replace '(?m)^model: .*$', 'model: strongest-test'
    Set-Content (Join-Path $my 'agents\claude\advisor.md') $adv
    Set-Content (Join-Path $my 'agents\claude\extra.md') "---`nname: extra`ndescription: test`n---`nextra"
    New-Item -ItemType Directory -Force (Join-Path $my 'starter') | Out-Null
    Set-Content (Join-Path $my 'starter\AGENTS.md') 'MY-STARTER'

    $out = & (Join-Path $repo 'scripts\install.ps1') -TargetHome $homeDir -StarterDir (Join-Path $homeDir 'starter') *>&1 | Out-String
    Check ($LASTEXITCODE -eq 0) "install succeeds$(if ($LASTEXITCODE) { ": $out" })"
    $claude = Get-Content (Join-Path $homeDir '.claude\CLAUDE.md') -Raw
    $codex = Get-Content (Join-Path $homeDir '.codex\AGENTS.md') -Raw
    Check ($claude -notmatch 'MY_SETUP|<FILL:' -and $claude.Contains('**Config folder**')) 'setup.md fills the marker'
    Check ($claude.Contains('SHARED-RULE-MARK') -and $codex.Contains('SHARED-RULE-MARK')) 'my/rules.md reaches both agents'
    Check ($claude.Contains('CLAUDE-ONLY-MARK') -and -not $codex.Contains('CLAUDE-ONLY-MARK')) 'my/rules.claude.md reaches Claude only'
    Check ((Get-Content (Join-Path $homeDir '.claude\agents\advisor.md') -Raw) -match 'model: strongest-test') 'my/agents overrides a playbook agent'
    Check (Test-Path (Join-Path $homeDir '.claude\agents\extra.md')) 'my/agents adds an agent'
    Check (Test-Path (Join-Path $homeDir '.codex\agents\advisor.toml')) 'Codex agents installed'
    Check (Test-Path (Join-Path $homeDir '.claude\skills\project-handoff\SKILL.md')) 'skill installed'
    Check ((Get-Content (Join-Path $homeDir 'starter\AGENTS.md') -Raw).Trim() -eq 'MY-STARTER') 'my/starter overrides the starter'
    Check ((Get-ChildItem (Join-Path $cfg '.deployed') -Recurse -Filter playbook.txt).Count -eq 1) 'deploy records the playbook commit'
    Check (-not (Test-Path (Join-Path $repo '.deployed'))) 'nothing is written into the playbook clone'

    # 4. a second install changes nothing
    $out = & (Join-Path $repo 'scripts\install.ps1') -TargetHome $homeDir *>&1 | Out-String
    Check ($LASTEXITCODE -eq 0 -and $out -notmatch 'copied|wrote ') 'a second install is a no-op'

    # 5. guard: a config folder inside the playbook clone is refused
    $out = & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir (Join-Path $repo 'my-test-config') -TargetHome $homeDir -DryRun *>&1 | Out-String
    Check ($out -match 'outside the playbook clone') 'init-config refuses a folder inside the clone'
    Check (-not (Test-Path (Join-Path $repo 'my-test-config'))) 'nothing created inside the clone'
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
