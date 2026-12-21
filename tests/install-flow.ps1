# End-to-end check of the install flow in throwaway folders: init-config, install with whole-file
# overrides and per-agent rules from my/, the install records (edits, deleted overrides, hand edits),
# the deploy record and hand-edit stop, update.ps1, and the guards. Never touches your real home.
# Run by CI and by hand: pwsh -File tests/install-flow.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-test-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeDir = Join-Path $root 'home'; $cfg = Join-Path $root 'agent-config'
New-Item -ItemType Directory -Force $homeDir | Out-Null
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Run([string]$script, [hashtable]$a) { $o = & (Join-Path $repo "scripts\$script") @a *>&1 | Out-String; $script:code = $LASTEXITCODE; $o }
$installed = { param($rel) Join-Path $homeDir $rel }

try {
    # --- init-config ---
    $out = Run 'init-config.ps1' @{ ConfigDir = $cfg; TargetHome = $homeDir; DryRun = $true }
    Check (-not (Test-Path $cfg) -and -not (Test-Path (Join-Path $homeDir '.agent-playbook'))) 'init-config -DryRun writes nothing'

    # partial my/ made by hand survives; relative path with a trailing slash resolves against the current location
    New-Item -ItemType Directory -Force (Join-Path $cfg 'my') | Out-Null
    Set-Content (Join-Path $cfg 'my\rules.md') 'HAND-MADE-RULES'
    Push-Location $root
    try { $out = Run 'init-config.ps1' @{ ConfigDir = '.\agent-config\'; TargetHome = $homeDir } } finally { Pop-Location }
    $ptr = Get-Content (Join-Path $homeDir '.agent-playbook\config.json') -Raw | ConvertFrom-Json
    Check ($ptr.configDir -eq $cfg) "relative -ConfigDir with a trailing slash resolves to the folder (got '$($ptr.configDir)')"
    Check ((Get-Content (Join-Path $cfg 'my\rules.md') -Raw).Trim() -eq 'HAND-MADE-RULES') 'init-config keeps an existing my/rules.md'
    Check (Test-Path (Join-Path $cfg 'my\setup.md')) 'init-config adds the missing setup.md'
    $out = Run 'init-config.ps1' @{ ConfigDir = $cfg + '\'; TargetHome = $homeDir }
    Check ($script:code -eq 0) 'init-config rerun with the same folder (trailing slash) is fine'
    $out = Run 'init-config.ps1' @{ ConfigDir = (Join-Path $root 'other'); TargetHome = $homeDir }
    Check ($script:code -ne 0 -and $out -match 'already points at') 'init-config will not silently repoint the pointer'
    $out = Run 'init-config.ps1' @{ ConfigDir = (Join-Path $repo 'my-test-config'); TargetHome = $homeDir; DryRun = $true }
    Check ($out -match 'outside the playbook clone' -and -not (Test-Path (Join-Path $repo 'my-test-config'))) 'init-config refuses a folder inside the clone'

    # --- deploy guards ---
    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -ne 0 -and $out -match 'fill in') 'deploy stops while <FILL: is left'
    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir; ConfigDir = (Join-Path $root 'missing') }
    Check ($script:code -ne 0 -and $out -match 'not a config folder') 'deploy stops on a folder without my/'

    # --- homebrew ---
    $my = Join-Path $cfg 'my'
    (Get-Content (Join-Path $my 'setup.md') -Raw) -replace '<FILL:[^>]*>', 'test' | Set-Content (Join-Path $my 'setup.md')
    Set-Content (Join-Path $my 'rules.md') "## Mine`n`n- SHARED-RULE-MARK"
    Set-Content (Join-Path $my 'rules.claude.md') '- CLAUDE-ONLY-MARK'
    Set-Content (Join-Path $my 'rules.codex.md') '- CODEX-ONLY-MARK'
    $advisor = Get-Content (Join-Path $repo 'agents\claude\advisor.md') -Raw
    Set-Content (Join-Path $my 'agents\claude\advisor.md') ($advisor -replace '(?m)^model: .*$', 'model: strongest-test')
    Set-Content (Join-Path $my 'agents\claude\extra.md') "---`nname: extra`ndescription: test`n---`nextra"
    New-Item -ItemType Directory -Force (Join-Path $my 'skills\project-handoff'), (Join-Path $my 'starter') | Out-Null
    Set-Content (Join-Path $my 'skills\project-handoff\SKILL.md') 'MY-SKILL'
    Set-Content (Join-Path $my 'starter\AGENTS.md') 'MY-STARTER'

    $out = Run 'install.ps1' @{ TargetHome = $homeDir; StarterDir = (Join-Path $homeDir 'starter'); DryRun = $true }
    Check (-not (Test-Path (& $installed '.claude'))) 'install -DryRun writes nothing'

    $out = Run 'install.ps1' @{ TargetHome = $homeDir; StarterDir = (Join-Path $homeDir 'starter') }
    Check ($script:code -eq 0) "install succeeds$(if ($script:code) { ": $out" })"
    $claude = Get-Content (& $installed '.claude\CLAUDE.md') -Raw
    $codex = Get-Content (& $installed '.codex\AGENTS.md') -Raw
    Check ($claude -notmatch 'MY_SETUP|<FILL:' -and $claude.Contains('**Config folder**')) 'setup.md fills the marker'
    Check ($claude.Contains('SHARED-RULE-MARK') -and $codex.Contains('SHARED-RULE-MARK')) 'my/rules.md reaches both agents'
    Check ($claude.Contains('CLAUDE-ONLY-MARK') -and -not $codex.Contains('CLAUDE-ONLY-MARK')) 'my/rules.claude.md reaches Claude only'
    Check ($codex.Contains('CODEX-ONLY-MARK') -and -not $claude.Contains('CODEX-ONLY-MARK')) 'my/rules.codex.md reaches Codex only'
    Check ((Get-Content (& $installed '.claude\agents\advisor.md') -Raw) -match 'model: strongest-test') 'my/agents overrides a playbook agent'
    Check (Test-Path (& $installed '.claude\agents\extra.md')) 'my/agents adds an agent'
    Check (Test-Path (& $installed '.codex\agents\advisor.toml')) 'Codex agents installed'
    Check ((Get-Content (& $installed '.claude\skills\project-handoff\SKILL.md') -Raw).Trim() -eq 'MY-SKILL') 'my/skills overrides a playbook skill'
    Check ((Get-Content (& $installed 'starter\AGENTS.md') -Raw).Trim() -eq 'MY-STARTER') 'my/starter overrides the starter'
    $state = Join-Path $cfg '.deployed\playbook'
    Check ((Get-ChildItem $state -Recurse -Filter playbook.txt).Count -eq 1) 'deploy records the playbook commit'
    Check (-not (Test-Path (Join-Path $repo '.deployed'))) 'nothing is written into the playbook clone'

    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -notmatch 'copied|wrote |removed') 'a second install is a no-op'

    # --- install records: edited override, deleted override, deleted extra, hand-edited file ---
    Set-Content (Join-Path $my 'agents\claude\advisor.md') ($advisor -replace '(?m)^model: .*$', 'model: edited-test')
    Remove-Item (Join-Path $my 'agents\claude\extra.md')
    Set-Content (& $installed '.claude\agents\scout.md') 'HAND-EDITED'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ((Get-Content (& $installed '.claude\agents\advisor.md') -Raw) -match 'model: edited-test') 'an edited override is updated without -Force'
    Check (-not (Test-Path (& $installed '.claude\agents\extra.md'))) 'a removed extra agent is removed'
    Check ((Get-Content (& $installed '.claude\agents\scout.md') -Raw).Trim() -eq 'HAND-EDITED' -and $out -match 'SKIPPED.*scout\.md') 'a hand-edited file is kept and reported'
    Remove-Item (Join-Path $my 'agents\claude\advisor.md')
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ((Get-Content (& $installed '.claude\agents\advisor.md') -Raw) -eq $advisor) 'a deleted override brings back the playbook version'

    # --- deploy hand-edit stop ---
    Add-Content (& $installed '.claude\CLAUDE.md') 'HAND EDIT'
    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir; Target = 'claude' }
    Check ($script:code -ne 0 -and $out -match 'edited by hand') 'deploy stops on a hand-edited CLAUDE.md'

    # --- update.ps1 in a throwaway clone of this repo ---
    $clone = Join-Path $root 'clone'
    git clone -q $repo $clone 2>$null
    if ($LASTEXITCODE -eq 0) {
        $out = & (Join-Path $clone 'scripts\update.ps1') *>&1 | Out-String
        Check ($LASTEXITCODE -eq 0 -and $out -match 'Up to date') 'update.ps1 reports up to date'
        Set-Content (Join-Path $clone 'instructions\shared\AGENTS.md') 'local edit'
        $out = & (Join-Path $clone 'scripts\update.ps1') *>&1 | Out-String
        Check ($LASTEXITCODE -ne 0 -and $out -match 'local changes') 'update.ps1 refuses a clone with local changes'
    } else { Check $false 'could not clone the repo for the update test' }
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
