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
    $head = $claude.IndexOf("# The user's own rules")
    Check ($head -gt $claude.IndexOf('# Claude Code only') -and $claude.IndexOf('SHARED-RULE-MARK') -gt $head -and $claude.IndexOf('CLAUDE-ONLY-MARK') -gt $claude.IndexOf('SHARED-RULE-MARK') -and $claude.TrimEnd().EndsWith('CLAUDE-ONLY-MARK')) 'the user''s own rules come last, under their heading'
    Check ($claude -match 'they win; .*approval or confidentiality') 'the heading says they win and keeps approval and confidentiality'
    Check (-not $claude.Contains('<playbook>') -and $claude.Contains(($repo -replace '\\', '/') + '/scripts/deploy-instructions.ps1')) 'the playbook path is filled into the rules'
    Check (Test-Path (& $installed '.claude\skills\github-actions-minutes\SKILL.md')) 'the CI minutes skill is installed'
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
    Check (-not (Test-Path (& $installed '.gemini'))) 'no Antigravity folder is created where Antigravity is not installed'

    # --- Antigravity: installed only where ~/.gemini exists ---
    New-Item -ItemType Directory -Force (& $installed '.gemini') | Out-Null
    Set-Content (Join-Path $my 'rules.antigravity.md') '- ANTIGRAVITY-ONLY-MARK'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    $agy = & $installed '.gemini\config\AGENTS.md'
    $agyText = if (Test-Path $agy) { Get-Content $agy -Raw } else { '' }
    Check ($script:code -eq 0 -and $agyText.Contains('SHARED-RULE-MARK') -and $agyText.Contains('ANTIGRAVITY-ONLY-MARK') -and -not $agyText.Contains('CLAUDE-ONLY-MARK') -and $agyText.Contains('# Antigravity only')) "Antigravity gets the shared rules, its part and my/rules.antigravity.md (exit $script:code)"
    Check (-not (Get-Content (& $installed '.claude\CLAUDE.md') -Raw).Contains('ANTIGRAVITY-ONLY-MARK')) 'my/rules.antigravity.md reaches Antigravity only'
    Check ((@('advisor.md', 'reader.md', 'scout.md') | Where-Object { Test-Path (& $installed ".gemini\config\agents\$_") }).Count -eq 3) 'Antigravity roles installed (advisor, reader, scout)'
    Check (Test-Path (& $installed '.gemini\config\skills\project-handoff\SKILL.md')) 'skills reach Antigravity'
    Check ([Text.Encoding]::UTF8.GetByteCount($agyText) -le 24000) 'the Antigravity rules file stays under its 24,000-byte cap'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -notmatch 'copied|wrote |removed') 'a second install with Antigravity is a no-op'
    Set-Content (Join-Path $my 'rules.antigravity.md') ('- ' + ('x' * 25000))
    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir; Target = 'antigravity' }
    Check ($script:code -ne 0 -and $out -match 'over the 24000-byte cap' -and (Get-Content $agy -Raw).Contains('ANTIGRAVITY-ONLY-MARK')) 'an Antigravity rules file over 24,000 bytes is not written'
    Remove-Item (Join-Path $my 'rules.antigravity.md')
    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir; Target = 'antigravity'; Force = $true }

    # every tool named by an Antigravity role is a known tool name (a misspelled one can hang the subagent)
    $known = @(Get-Content (Join-Path $repo 'agents\antigravity\TOOLS.txt') | Where-Object { $_ -and $_ -notmatch '^#' } | ForEach-Object { $_.Trim() })
    $bad = foreach ($a in Get-ChildItem (Join-Path $repo 'agents\antigravity') -Filter *.md) {
        $fm = ([regex]::Match((Get-Content $a.FullName -Raw), '(?s)^---\r?\n(.*?)\r?\n---')).Groups[1].Value
        foreach ($m in [regex]::Matches($fm, '(?m)^\s+-\s+(\S+)\s*$')) { if ($known -notcontains $m.Groups[1].Value) { "$($a.Name): $($m.Groups[1].Value)" } }
    }
    Check (-not $bad) "Antigravity roles name only known tools$(if ($bad) { ": $($bad -join ', ')" })"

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
    # CI checks out a pull request without a branch, and git pull needs one: clone through a bare copy that has it
    $src = Join-Path $root 'src.git'
    git clone -q --bare $repo $src 2>$null
    if ($LASTEXITCODE -eq 0) { git -C $src update-ref refs/heads/update-test HEAD; git -C $src symbolic-ref HEAD refs/heads/update-test; git clone -q $src $clone 2>$null }
    if ($LASTEXITCODE -eq 0) {
        $out = & (Join-Path $clone 'scripts\update.ps1') -TargetHome $homeDir *>&1 | Out-String
        Check ($LASTEXITCODE -eq 0 -and $out -match 'Up to date') 'update.ps1 reports up to date'
        # the clone is of the committed HEAD: bring this working tree's scripts into it as a local commit
        foreach ($rel in 'scripts\update.ps1', 'scripts\lib\config.ps1', 'scripts\expansion.ps1', 'scripts\deploy-instructions.ps1') { Copy-Item (Join-Path $repo $rel) (Join-Path $clone $rel) -Force }
        git -C $clone add -A; git -C $clone -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m 'test: working-tree scripts' 2>&1 | Out-Null
        # stale hooks of the renamed expansion (backup -> config-backup) are repaired
        $stale = Join-Path $root 'stale-home'
        New-Item -ItemType Directory -Force (Join-Path $stale '.claude'), (Join-Path $stale '.codex') | Out-Null
        $sj = Join-Path $stale '.claude\settings.json'; $hj = Join-Path $stale '.codex\hooks.json'
        $cmd1 = 'pwsh -File C:/x/agent-playbook/expansions/backup/backup.ps1'
        $cmd2 = 'pwsh -File C:\x\agent-playbook\expansions\backup\backup.ps1'
        @{ hooks = @{ Stop = @(@{ hooks = @(@{ type = 'command'; command = $cmd1; async = $true }) }) } } | ConvertTo-Json -Depth 8 | Set-Content $sj
        @{ hooks = @{ Stop = @(@{ hooks = @(@{ type = 'command'; command = $cmd2 }) }) } } | ConvertTo-Json -Depth 8 | Set-Content $hj
        $out = & (Join-Path $clone 'scripts\update.ps1') -DryRun -TargetHome $stale *>&1 | Out-String
        Check ($out -match 'Would repair' -and (Get-Content $sj -Raw) -match 'expansions/backup/' -and -not (Test-Path "$sj.bak")) 'update.ps1 -DryRun reports the stale hook and changes nothing'
        $out = & (Join-Path $clone 'scripts\update.ps1') -TargetHome $stale *>&1 | Out-String
        $sText = Get-Content $sj -Raw; $hText = Get-Content $hj -Raw
        Check ($LASTEXITCODE -eq 0 -and $out -match 'Repaired' -and $sText -match 'expansions/config-backup/backup\.ps1' -and $sText -notmatch 'expansions/backup/') 'update.ps1 repairs the stale Claude hook'
        Check ($hText -match 'expansions\\\\config-backup\\\\backup\.ps1' -and $hText -notmatch 'expansions\\\\backup') 'update.ps1 repairs the stale Codex hook (escaped backslashes)'
        Check ((Test-Path "$sj.bak") -and (Test-Path "$hj.bak") -and (Get-Content "$sj.bak" -Raw) -match 'expansions/backup/') 'the .bak files keep the old content'
        Check ($null -ne ($sText | ConvertFrom-Json) -and $null -ne ($hText | ConvertFrom-Json)) 'the repaired files are still valid JSON'
        Set-Content (Join-Path $clone 'instructions\shared\AGENTS.md') 'local edit'
        $out = & (Join-Path $clone 'scripts\update.ps1') -TargetHome $homeDir *>&1 | Out-String
        Check ($LASTEXITCODE -ne 0 -and $out -match 'local changes') 'update.ps1 refuses a clone with local changes'

    } else { Check $false 'could not clone the repo for the update test' }
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
