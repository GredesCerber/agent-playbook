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

    # --- the command of an expansion comes and goes with it ---
    $command = '.claude\skills\burn-mode\SKILL.md', '.agents\skills\burn-mode\SKILL.md', '.gemini\config\skills\burn-mode\SKILL.md' | ForEach-Object { & $installed $_ }
    Check (-not ($command | Where-Object { Test-Path $_ })) 'an expansion that is off gives no command'
    $out = Run 'expansion.ps1' @{ Action = 'enable'; Name = 'burn-mode'; TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -match 'has a command \(/burn-mode\): run scripts/install\.ps1 to add it together with the rules') 'enable says that the installer adds the command'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    $mode = ($repo -replace '\\', '/') + '/expansions/burn-mode/mode.md'
    Check ($script:code -eq 0 -and @($command | Where-Object { (Test-Path $_) -and (Get-Content $_ -Raw).Contains($mode) -and (Get-Content $_ -Raw) -notmatch '<EXPANSION>' }).Count -eq 3 -and (Test-Path $mode)) 'all three agents get the command, with the real path in it'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -notmatch 'copied|wrote |removed') 'a second install with the command is a no-op'
    Check (-not (Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'playbook-skills-*' | Where-Object CreationTime -gt (Get-Date).AddMinutes(-2))) 'no temp folder is left behind'
    $pre = Run 'preflight.ps1' @{ TargetHome = $homeDir }
    Check ($pre -notmatch 'SAME NAME [^\r\n]*burn-mode') 'preflight knows the command as the playbook''s'
    Add-Content (Join-Path $cfg 'expansions.txt') 'burn-mode'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -match 'RESULT: complete') 'an expansion listed twice does not stop the install'
    New-Item -ItemType Directory -Force (Join-Path $my 'skills\burn-mode') | Out-Null; Set-Content (Join-Path $my 'skills\burn-mode\SKILL.md') 'MY-BURN'
    $null = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ((Get-Content $command[0] -Raw).Trim() -eq 'MY-BURN') 'my/skills overrides the command of an expansion'
    Remove-Item (Join-Path $my 'skills\burn-mode') -Recurse
    Add-Content (Join-Path $cfg 'expansions.txt') 'gone-from-the-playbook'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($out -match "expansion 'gone-from-the-playbook' is enabled .* but missing" -and (Get-Content $command[0] -Raw).Contains($mode)) 'an expansion that left the playbook is named, the other command still works'
    $null = Run 'expansion.ps1' @{ Action = 'disable'; Name = 'gone-from-the-playbook'; TargetHome = $homeDir }
    $out = Run 'expansion.ps1' @{ Action = 'disable'; Name = 'burn-mode'; TargetHome = $homeDir }
    Check ($out -match 'run scripts/install\.ps1 to remove it') 'disable says how the command goes'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and -not ($command | Where-Object { Test-Path $_ })) 'switched off: the command is gone from all three agents'
    # the user's own skill under the name of the command
    New-Item -ItemType Directory -Force (Split-Path $command[1]) | Out-Null; Set-Content $command[1] 'OWN-BURN'
    $null = Run 'expansion.ps1' @{ Action = 'enable'; Name = 'burn-mode'; TargetHome = $homeDir }
    $out = Run 'install.ps1' @{ TargetHome = $homeDir; DryRun = $true }
    Check ($out -match 'would copy [^\r\n]*burn-mode' -and -not (Test-Path $command[0])) '-DryRun names the command and copies nothing'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    $beside = Join-Path (Split-Path $command[1]) 'agents\openai.yaml'
    Check ($out -match 'SKIPPED [^\r\n]*burn-mode' -and (Get-Content $command[1] -Raw).Trim() -eq 'OWN-BURN' -and -not (Test-Path $beside) -and (Test-Path $command[0])) 'the user''s own skill of that name stays, and nothing is put beside it'
    $pre = Run 'preflight.ps1' @{ TargetHome = $homeDir }
    Check ($pre -match 'SAME NAME [^\r\n]*burn-mode') 'preflight warns about the same name'
    Remove-Item (Split-Path $command[1]) -Recurse
    $null = Run 'expansion.ps1' @{ Action = 'disable'; Name = 'burn-mode'; TargetHome = $homeDir }
    $null = Run 'install.ps1' @{ TargetHome = $homeDir }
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

    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir; Target = 'claude'; Force = $true }

    # --- starter folder: the path comes from my/setup.md, our own text is updated, the user's is not ---
    Remove-Item (& $installed '.claude\agents\scout.md')   # hand-edited above; without it an install is complete
    $setupFile = Join-Path $my 'setup.md'; $ownStarter = Join-Path $my 'starter\AGENTS.md'
    function Set-StarterLine([string]$value) { (Get-Content $setupFile -Raw) -replace '(?m)^(- \*\*Starter folder\*\*).*$', "`$1: ``$value``." | Set-Content $setupFile }
    $starter = & $installed 'dev\new-project\AGENTS.md'
    Set-StarterLine 'C:\dev\new-project'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir; DryRun = $true }
    Check ($out -match 'would write [^\r\n]*new-project' -and -not (Test-Path (Split-Path $starter))) 'without -StarterDir the preview names the starter folder of my/setup.md and makes nothing'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -match 'RESULT: complete' -and (Get-Content $starter -Raw).Trim() -eq 'MY-STARTER' -and (Test-Path (Join-Path (Split-Path $starter) 'CLAUDE.md'))) "the install fills that folder (exit $script:code)"
    Set-Content $ownStarter 'MY-STARTER-2'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($out -match 'RESULT: complete' -and (Get-Content $starter -Raw).Trim() -eq 'MY-STARTER-2' -and (Get-Content "$starter.bak" -Raw).Trim() -eq 'MY-STARTER') 'a starter file that is still ours is updated without -Force'
    Check (-not (Get-ChildItem (Split-Path $starter) -Filter '*.before-playbook-*')) 'our own text gets no kept copy'
    Set-Content $starter 'HAND-STARTER'; Set-Content $ownStarter 'MY-STARTER-3'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and (Get-Content $starter -Raw).Trim() -eq 'HAND-STARTER' -and $out -match 'starter: SKIPPED [^\r\n]*AGENTS\.md' -and $out -match 'RESULT: NOT complete - 1 file\(s\)') 'a starter file edited by hand stays, and the last line counts it'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir; Force = $true }
    Check ((Get-Content $starter -Raw).Trim() -eq 'HAND-STARTER' -and $out -match 'starter: SKIPPED ') '-Force alone does not reach it'
    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir; Target = 'starter'; StarterDir = (Split-Path $starter); Force = $true }
    $kept = @(Get-ChildItem (Split-Path $starter) -Filter 'AGENTS.md.before-playbook-*')
    Check ($script:code -eq 0 -and (Get-Content $starter -Raw).Trim() -eq 'MY-STARTER-3' -and $kept.Count -eq 1 -and (Get-Content $kept[0].FullName -Raw).Trim() -eq 'HAND-STARTER') '-StarterDir with -Force replaces it and keeps the old text'
    Set-Content (& $installed 'dev\taken') 'a file, not a folder'; Set-StarterLine 'C:\dev\taken'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -match 'starter: SKIPPED - the folder [^\r\n]*taken' -and $out -match 'RESULT: NOT complete - the starter folder') "a folder that cannot be made does not stop the install, and the last line says so (exit $script:code)"
    $out = Run 'install.ps1' @{ TargetHome = $homeDir; DryRun = $true }
    Check ($script:code -eq 0 -and $out -match 'starter: SKIPPED - the folder [^\r\n]*taken' -and $out -notmatch 'would write [^\r\n]*taken') 'the preview says it too'
    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir; Target = 'starter'; StarterDir = (& $installed 'dev\taken\below') }
    Check ($script:code -eq 1 -and $out -match 'starter: SKIPPED - the folder ' -and (Get-Content (& $installed 'dev\taken') -Raw).Trim() -eq 'a file, not a folder') "the same for a folder below that file, named by hand (exit $script:code)"
    # one file that cannot be written: the other one and the install go on
    $blocked = & $installed 'dev\blocked'
    New-Item -ItemType Directory -Force (Join-Path $blocked 'AGENTS.md') | Out-Null; Set-StarterLine 'C:\dev\blocked'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -match 'starter: SKIPPED - [^\r\n]*AGENTS\.md' -and $out -match 'RESULT: NOT complete - the starter folder' -and (Test-Path (Join-Path $blocked 'CLAUDE.md') -PathType Leaf)) "a starter file that cannot be written does not stop the install either (exit $script:code)"
    # brackets in the folder's name are not a wildcard
    $odd = & $installed 'dev\new [x]'; $oddFile = Join-Path $odd 'AGENTS.md'
    $null = [IO.Directory]::CreateDirectory($odd); Set-Content -LiteralPath $oddFile 'OWN-IN-BRACKETS'
    Set-StarterLine 'C:\dev\new [x]'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and (Get-Content -LiteralPath $oddFile -Raw).Trim() -eq 'OWN-IN-BRACKETS' -and $out -match 'starter: SKIPPED ' -and (Test-Path -LiteralPath (Join-Path $odd 'CLAUDE.md'))) "a folder with brackets in its name: the user's own file stays (exit $script:code)"
    $out = Run 'deploy-instructions.ps1' @{ TargetHome = $homeDir; Target = 'starter'; StarterDir = $odd; Force = $true }
    $kept = @(Get-ChildItem -LiteralPath $odd | Where-Object { $_.Name -like 'AGENTS.md.before-playbook-*' })
    Check ($script:code -eq 0 -and (Get-Content -LiteralPath $oddFile -Raw).Trim() -eq 'MY-STARTER-3' -and $kept.Count -eq 1 -and (Get-Content -LiteralPath $kept[0].FullName -Raw).Trim() -eq 'OWN-IN-BRACKETS') "...and with -Force its text is kept as a copy (exit $script:code)"
    # what the line can say
    Set-StarterLine '~/new-project'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -match 'starter: SKIPPED - the path on ' -and $out -match 'RESULT: NOT complete - the starter folder') "a path in another form is named, and the last line says so (exit $script:code)"
    $lineCfg = Join-Path $root 'line-config'; New-Item -ItemType Directory -Force (Join-Path $lineCfg 'my') | Out-Null
    foreach ($case in @(
            @{ Says = '`C:\dev\new-project`.'; Dir = 'C:\dev\new-project'; Unread = $false }
            @{ Says = '`C:\dev\new-project`, or `none`.'; Dir = 'C:\dev\new-project'; Unread = $false }   # the end of the template's line left in place
            @{ Says = '`C:/dev/new-project`.'; Dir = 'C:\dev\new-project'; Unread = $false }
            @{ Says = '`none`, new projects go to `D:\work`.'; Dir = ''; Unread = $false }
            @{ Says = 'new projects go to `D:\work`, so `none` here.'; Dir = ''; Unread = $false }
            @{ Says = 'none.'; Dir = ''; Unread = $false }
            @{ Says = '`~/dev/new-project`.'; Dir = ''; Unread = $true }
            @{ Says = '"C:\dev\new-project"'; Dir = ''; Unread = $true }
            @{ Says = 'C:\dev\new-project'; Dir = ''; Unread = $true })) {
        Set-Content (Join-Path $lineCfg 'my\setup.md') "- **Starter folder** (where a new chat starts; see ``starter/``): $($case.Says)"
        $got = & { . (Join-Path $repo 'scripts\lib\config.ps1'); Get-StarterSetting $lineCfg }
        Check ($got.Dir -ceq $case.Dir -and [bool]$got.Unread -eq $case.Unread) "the line says $($case.Says) (folder '$($got.Dir)', not read '$($got.Unread)')"
    }
    Set-StarterLine 'none'
    $out = Run 'install.ps1' @{ TargetHome = $homeDir }
    Check ($script:code -eq 0 -and $out -match 'starter: skipped' -and $out -match 'RESULT: complete') 'none: no starter folder, and the install is complete'

    # --- the PowerShell version check ---
    $need = Join-Path $repo 'scripts\lib\require-pwsh.ps1'
    $old = & $need -Have '7.4.6' 6>&1 | Out-String
    Check ($old -match 'needs PowerShell 7\.5' -and $old -match '7\.4\.6' -and $old -match 'winget install' -and $old -match 'False') 'PowerShell 7.4 is refused, with what is installed and how to update'
    Check ((& $need -Have '7.5.0') -and (& $need -Have '7.6.0-preview.2') -and (& $need)) 'PowerShell 7.5 and later pass'
    foreach ($s in 'install', 'deploy-instructions', 'update', 'init-config', 'find-config', 'restore', 'expansion') {
        $text = Get-Content (Join-Path $repo "scripts\$s.ps1") -Raw
        Check ($text -match "if \(-not \(& \(Join-Path \`$PSScriptRoot 'lib\\require-pwsh\.ps1'\)\)\) \{ exit 1 \}") "$s.ps1 starts with the version check"
    }
    if (Get-Command powershell.exe -ErrorAction SilentlyContinue) {
        $out = powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'scripts\install.ps1') -TargetHome (Join-Path $root 'ps5-home') 2>&1 | Out-String
        Check ($LASTEXITCODE -eq 1 -and $out -match 'needs PowerShell 7\.5' -and $out -notmatch 'Config folder' -and -not (Test-Path (Join-Path $root 'ps5-home'))) 'Windows PowerShell 5.1 gets the message and nothing runs'
    }

    # --- .env deny rules in the settings snippet ---
    $deny = @((Get-Content (Join-Path $repo 'examples\settings.snippet.json') -Raw | ConvertFrom-Json).permissions.deny)
    # a small model of the documented matching: relative rules cover the working folder, where a later
    # Read(!name) carves out; //**/ rules cover every folder and no "!" reaches them. * stays in one name.
    function Test-Name([string]$name, [string]$glob) { $name -match ('^' + [regex]::Escape($glob).Replace('\*', '[^/]*') + '$') }
    function Test-Denied([string]$name, [switch]$Elsewhere) {
        $near = $false; $far = $false
        foreach ($r in $deny) {
            if ($r -notmatch '^Read\((.+)\)$') { continue }
            $g = $Matches[1]
            if ($g.StartsWith('//**/')) { if (Test-Name $name $g.Substring(5)) { $far = $true } }
            elseif ($g.StartsWith('!')) { if (Test-Name $name $g.Substring(1)) { $near = $false } }
            elseif (Test-Name $name $g) { $near = $true }
        }
        $far -or ($near -and -not $Elsewhere)
    }
    $listed = '.env', '.env.local', '.env.production', '.env.development.local', '.env.test', '.env.preview', '.env.stage'
    Check (-not ($listed + '.env.ci', '.env.bak', '.env.production.backup' | Where-Object { -not (Test-Denied $_) })) 'in the working folder every .env file is blocked'
    Check (-not ($listed | Where-Object { -not (Test-Denied $_ -Elsewhere) })) 'the listed .env names are blocked in other folders too'
    Check (-not (Test-Denied '.env.example') -and -not (Test-Denied '.env.example' -Elsewhere)) '.env.example stays readable'
    Check (-not ($deny | Where-Object { $_ -match '^(Bash|PowerShell)\(.*env' })) 'no shell text rule, so a search for process.env is not blocked'

    # --- update.ps1 in a throwaway clone of this repo ---
    # a bare "remote" holding this working tree as one commit, an author clone to publish updates, a user clone
    $src = Join-Path $root 'src.git'; $author = Join-Path $root 'author'; $clone = Join-Path $root 'clone'
    function Push-Author([string]$msg) { git -C $author add -A 2>&1 | Out-Null; git -C $author -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m $msg 2>&1 | Out-Null; git -C $author push -q origin HEAD 2>&1 | Out-Null }
    function Update([hashtable]$a) { $o = & (Join-Path $clone 'scripts\update.ps1') @a *>&1 | Out-String; $script:code = $LASTEXITCODE; $o }
    git clone -q --bare $repo $src 2>$null
    if ($LASTEXITCODE -eq 0) { git -C $src update-ref refs/heads/update-test HEAD; git -C $src symbolic-ref HEAD refs/heads/update-test; git clone -q $src $author 2>$null }
    if ($LASTEXITCODE -eq 0) {
        foreach ($rel in git -C $repo -c core.quotepath=off ls-files --cached --others --exclude-standard) {
            $to = Join-Path $author $rel; New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
            Copy-Item -LiteralPath (Join-Path $repo $rel) -Destination $to -Force
        }
        Push-Author 'test: working tree'
        git clone -q $src $clone 2>$null
        $out = Update @{ TargetHome = $homeDir }
        Check ($script:code -eq 0 -and $out -match 'Up to date') 'update.ps1 reports up to date'

        Add-Content (Join-Path $author 'instructions\shared\AGENTS.md') '- INCOMING-RULE-MARK'
        Add-Content (Join-Path $author 'expansions\fast-check\stop-check.ps1') '# INCOMING-HOOK-MARK'
        Push-Author 'test: new rule and hook'
        Set-Content (Join-Path $cfg 'expansions.txt') 'fast-check'
        $head = git -C $clone rev-parse HEAD
        $claudeBefore = (Get-FileHash (& $installed '.claude\CLAUDE.md')).Hash
        $out = Update @{ TargetHome = $homeDir; DryRun = $true; Apply = $true }
        Check ($script:code -eq 0 -and (git -C $clone rev-parse HEAD) -eq $head -and $out -match 'Nothing was changed') 'update.ps1 -DryRun takes nothing, even with -Apply'
        $out = Update @{ TargetHome = $homeDir }
        Check ($script:code -eq 0 -and (git -C $clone rev-parse HEAD) -eq $head) 'update.ps1 without -Apply does not pull'
        Check ($out -match 'test: new rule and hook' -and $out -match '\+- INCOMING-RULE-MARK' -and $out -match '\+# INCOMING-HOOK-MARK') 'the preview shows the incoming commits, the rule text and the hook code'
        Check ($out -match 'Switched on here and changed by this update: fast-check' -and $out -match 'run straight from this clone') 'the preview names the switched-on hooks and says when new code becomes active'
        $seen = [regex]::Match($out, '-Apply -To (\w+)').Groups[1].Value
        # published after the person looked: -To takes only what was shown
        Add-Content (Join-Path $author 'instructions\shared\AGENTS.md') '- LATER-RULE-MARK'
        Push-Author 'test: later rule'
        $out = Update @{ TargetHome = $homeDir; Apply = $true; To = $seen }
        $text = Get-Content (Join-Path $clone 'instructions\shared\AGENTS.md') -Raw
        Check ($script:code -eq 0 -and $seen -and $text -match 'INCOMING-RULE-MARK' -and $text -notmatch 'LATER-RULE-MARK') "-Apply -To takes exactly the commit that was shown (exit $script:code)"
        Check ($out -match 'What install\.ps1 would change' -and (Get-FileHash (& $installed '.claude\CLAUDE.md')).Hash -eq $claudeBefore) 'taking an update changes no installed file'
        $out = Update @{ TargetHome = $homeDir; Apply = $true }
        Check ((Get-Content (Join-Path $clone 'instructions\shared\AGENTS.md') -Raw) -match 'LATER-RULE-MARK' -and $out -match '\+- LATER-RULE-MARK') '-Apply shows the difference and takes the newest'
        Remove-Item (Join-Path $cfg 'expansions.txt')

        # a starter folder from before its hash was recorded: an earlier text of the playbook is updated, any other stays
        $oldDir = Join-Path $root 'old-starter'; New-Item -ItemType Directory -Force $oldDir | Out-Null
        $oldDir2 = Join-Path $root 'old-starter-2'; New-Item -ItemType Directory -Force $oldDir2 | Out-Null
        Copy-Item (Join-Path $clone 'starter\CLAUDE.md') $oldDir2
        Copy-Item (Join-Path $clone 'starter\CLAUDE.md') $oldDir; Set-Content (Join-Path $oldDir 'AGENTS.md') 'OWN-STARTER'
        Add-Content (Join-Path $author 'starter\CLAUDE.md') 'NEW-STARTER-MARK'
        Push-Author 'test: new starter text'
        $null = Update @{ TargetHome = $homeDir; Apply = $true }
        Get-ChildItem $state -Recurse -Filter 'starter-*.sha256' | Remove-Item
        $out = & (Join-Path $clone 'scripts\deploy-instructions.ps1') -Target starter -StarterDir $oldDir -TargetHome $homeDir *>&1 | Out-String
        Check ($LASTEXITCODE -eq 0 -and (Get-Content (Join-Path $oldDir 'CLAUDE.md') -Raw) -match 'NEW-STARTER-MARK') "an earlier playbook text without a record is updated (exit $LASTEXITCODE) $out"
        Check ($out -match 'starter: SKIPPED [^\r\n]*AGENTS\.md' -and (Get-Content (Join-Path $oldDir 'AGENTS.md') -Raw).Trim() -eq 'OWN-STARTER') 'the user''s own text without a record stays'
        # now there is a record, but it is about the first folder
        $out = & (Join-Path $clone 'scripts\deploy-instructions.ps1') -Target starter -StarterDir $oldDir2 -TargetHome $homeDir *>&1 | Out-String
        Check ($LASTEXITCODE -eq 0 -and (Get-Content (Join-Path $oldDir2 'CLAUDE.md') -Raw) -match 'NEW-STARTER-MARK') "an earlier playbook text in another folder is updated too (exit $LASTEXITCODE) $out"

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
        Check ($out -match 'Would repair' -and -not (Test-Path "$sj.bak")) 'update.ps1 without -Apply only reports the stale hook'
        $out = & (Join-Path $clone 'scripts\update.ps1') -Apply -TargetHome $stale *>&1 | Out-String
        $sText = Get-Content $sj -Raw; $hText = Get-Content $hj -Raw
        Check ($LASTEXITCODE -eq 0 -and $out -match 'Repaired' -and $sText -match 'expansions/config-backup/backup\.ps1' -and $sText -notmatch 'expansions/backup/') 'update.ps1 repairs the stale Claude hook'
        Check ($hText -match 'expansions\\\\config-backup\\\\backup\.ps1' -and $hText -notmatch 'expansions\\\\backup') 'update.ps1 repairs the stale Codex hook (escaped backslashes)'
        Check ((Test-Path "$sj.bak") -and (Test-Path "$hj.bak") -and (Get-Content "$sj.bak" -Raw) -match 'expansions/backup/') 'the .bak files keep the old content'
        Check ($null -ne ($sText | ConvertFrom-Json) -and $null -ne ($hText | ConvertFrom-Json)) 'the repaired files are still valid JSON'
        Set-Content (Join-Path $clone 'instructions\shared\AGENTS.md') 'local edit'
        $out = Update @{ TargetHome = $homeDir }
        Check ($script:code -ne 0 -and $out -match 'local changes') 'update.ps1 refuses a clone with local changes'
        git -C $clone -c user.name=t -c user.email=t@example.invalid commit -qam 'test: own commit' 2>&1 | Out-Null
        Push-Author 'test: remote moves on'
        $head = git -C $clone rev-parse HEAD
        $out = Update @{ TargetHome = $homeDir; Apply = $true }
        Check ($script:code -ne 0 -and $out -match 'commits of its own' -and (git -C $clone rev-parse HEAD) -eq $head) 'update.ps1 stops on a diverged clone'

    } else { Check $false 'could not clone the repo for the update test' }
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
