# The start of a setup: preflight names the state and the person's own files that an install would touch,
# prints no setting values and writes nothing; install.ps1 ends with a RESULT line; "adapt" and "replace"
# from docs/SETUP-FOR-AGENTS.md do what they promise. Throwaway folders only, no GitHub.
# Run by CI and by hand: pwsh -File tests/preflight.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-pf-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Run([string]$script, [hashtable]$a) { $o = & (Join-Path $repo "scripts\$script") @a *>&1 | Out-String; $script:code = $LASTEXITCODE; $o }
function Put([string]$p, [string]$t) { New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [IO.File]::WriteAllText($p, $t) }
function Txt([string]$p) { if (Test-Path $p) { [IO.File]::ReadAllText($p) } else { '' } }
function Snap([string]$dir) { (Get-ChildItem $dir -Recurse -File -Force | Sort-Object FullName | ForEach-Object { "$($_.FullName) $((Get-FileHash $_.FullName).Hash)" }) -join "`n" }
function New-OwnHome([string]$h) {
    Put "$h\.claude\CLAUDE.md" "- OWN-RULE-MARK`n"
    Put "$h\.claude\agents\advisor.md" 'OWN-ADVISOR'
    Put "$h\.claude\agents\mine.md" 'MINE'
    Put "$h\.agents\skills\project-handoff\SKILL.md" 'OWN-HANDOFF'
    Put "$h\.claude\settings.json" '{"env":{"CLAUDE_CODE_SUBAGENT_MODEL":"SECRET-VALUE","TOKEN":"SECRET-TOKEN"},"advisorModel":"SECRET-MODEL","hooks":{"Stop":[{"hooks":[]}]}}'
}
function New-Cfg([string]$cfg, [string]$h) {
    $null = Run 'init-config.ps1' @{ ConfigDir = $cfg; TargetHome = $h }
    Put "$cfg\my\setup.md" ((Txt "$cfg\my\setup.md") -replace '<FILL:[^>]*>', 'test')
}

try {
    # --- an empty computer ---
    $h0 = Join-Path $root 'h0'; New-Item -ItemType Directory -Force $h0 | Out-Null
    $out = Run 'preflight.ps1' @{ TargetHome = $h0; NoGitHub = $true }
    Check ($script:code -eq 0 -and $out.TrimStart().StartsWith('STATE: clean') -and $out -notmatch 'REPLACED|SAME NAME') 'an empty computer is clean'

    # --- a computer with the person's own settings ---
    $h1 = Join-Path $root 'h1'; $c1 = Join-Path $root 'c1'; New-OwnHome $h1
    $before = Snap $h1
    $out = Run 'preflight.ps1' @{ TargetHome = $h1; NoGitHub = $true }
    Check ($script:code -eq 0 -and $out.TrimStart().StartsWith('STATE: own settings') -and $out -match 'NOT installed yet') 'own settings are not taken for a finished setup'
    Check ($out -match 'REPLACED\s+~\\\.claude\\CLAUDE\.md' -and $out -match 'new\s+~\\\.codex\\AGENTS\.md') 'it names the rules file that is replaced and the one that is new'
    Check ($out -match 'SAME NAME ~\\\.claude\\agents\\advisor\.md' -and $out -match 'SAME NAME ~\\\.agents\\skills\\project-handoff' -and $out -notmatch 'mine\.md') 'it names the agent and skill with a playbook name, not the others'
    Check ($out -match 'STAYS\s+env\.CLAUDE_CODE_SUBAGENT_MODEL' -and $out -match '1 hook group' -and $out -notmatch 'SECRET') 'it names settings and prints no value'
    Check ($out -match 'advisorModel: a built-in advisor is on') 'a second advisor is named'
    Check ((Snap $h1) -eq $before) 'it writes nothing'
    Check (@($out -split "`n" | Where-Object { $_.Trim() }).Count -le 25) 'it stays short'

    # --- an empty rules file holds nothing to lose ---
    $h4 = Join-Path $root 'h4'; $c4 = Join-Path $root 'c4'; Put "$h4\.claude\CLAUDE.md" "`n"; New-Cfg $c4 $h4
    $out = Run 'install.ps1' @{ TargetHome = $h4 }
    Check ($script:code -eq 0 -and $out -match 'RESULT: complete' -and (Txt "$h4\.claude\CLAUDE.md") -match 'GENERATED') 'an empty CLAUDE.md does not stop the install'

    # --- a broken settings file is reported, not a crash ---
    $h2 = Join-Path $root 'h2'; Put "$h2\.claude\settings.json" '{ broken'
    $out = Run 'preflight.ps1' @{ TargetHome = $h2; NoGitHub = $true }
    Check ($script:code -eq 0 -and $out -match 'does not parse') 'a broken settings.json is reported'

    # --- the installer says when it is not finished ---
    New-Cfg $c1 $h1
    $out = Run 'install.ps1' @{ TargetHome = $h1 }
    $last = ($out.TrimEnd() -split "`n")[-1]
    Check ($script:code -ne 0 -and $last -match '^RESULT: NOT complete' -and $last -match 'global rules' -and $last -match 'own left as they were') 'an install stopped by own files ends with NOT complete'
    $out = Run 'preflight.ps1' @{ TargetHome = $h1; NoGitHub = $true }
    Check ($out.TrimStart().StartsWith('STATE: half installed')) 'after that the state is half installed'

    # --- adapt: own text goes to my/ word for word, then -Force ---
    Put "$c1\my\rules.md" (Txt "$h1\.claude\CLAUDE.md")
    Put "$c1\my\agents\claude\advisor.md" 'OWN-ADVISOR'; Put "$c1\my\skills\project-handoff\SKILL.md" 'OWN-HANDOFF'
    $out = Run 'preflight.ps1' @{ TargetHome = $h1; NoGitHub = $true }
    Check ($out -notmatch 'SAME NAME ~\\\.claude\\agents\\advisor') 'an own agent already saved in my/ is no longer listed'
    $out = Run 'install.ps1' @{ TargetHome = $h1; Force = $true; DryRun = $true }
    Check ($out.TrimEnd().EndsWith('Rerun without -DryRun.') -and (Txt "$h1\.claude\CLAUDE.md") -notmatch 'GENERATED') 'a preview says that nothing is installed'
    $out = Run 'install.ps1' @{ TargetHome = $h1; Force = $true }
    $rules = Txt "$h1\.claude\CLAUDE.md"
    Check ($script:code -eq 0 -and ($out.TrimEnd() -split "`n")[-1] -match '^RESULT: complete') 'adapt ends with complete'
    Check ($rules.IndexOf('OWN-RULE-MARK') -gt $rules.IndexOf("# The user's own rules") -and (Txt "$h1\.codex\AGENTS.md").Contains('OWN-RULE-MARK')) 'adapt: own rules are in force for every agent'
    Check ((Txt "$h1\.claude\agents\advisor.md") -eq 'OWN-ADVISOR' -and (Txt "$h1\.agents\skills\project-handoff\SKILL.md") -eq 'OWN-HANDOFF' -and (Txt "$h1\.claude\agents\mine.md") -eq 'MINE') 'adapt: own agents and skills stay in use'
    $out = Run 'preflight.ps1' @{ TargetHome = $h1; NoGitHub = $true }
    Check ($out.TrimStart().StartsWith('STATE: playbook installed') -and $out -notmatch 'REPLACED|SAME NAME') 'a finished setup is reported as installed'
    Check ($out -match 'Config folder in use' -and $out -notmatch 'restore\.ps1') 'a working setup is not told to restore'
    [IO.File]::AppendAllText("$h1\.claude\CLAUDE.md", 'HAND EDIT')
    $out = Run 'preflight.ps1' @{ TargetHome = $h1; NoGitHub = $true }
    Check ($out.TrimStart().StartsWith('STATE: half installed') -and $out -match 'EDITED\s+~\\\.claude\\CLAUDE\.md' -and $out -match 'setup\.md: filled in') 'rules changed by hand since the install are named'
    $lock = [IO.File]::Open("$h1\.codex\AGENTS.md", 'Open', 'Read', 'None')
    try { $out = Run 'preflight.ps1' @{ TargetHome = $h1; NoGitHub = $true } } finally { $lock.Dispose() }
    Check ($script:code -eq 0 -and $out -match 'PROBLEM\s+~\\\.codex') 'a locked file is reported, not a crash'

    # --- replace: the playbook's versions, own files kept as copies ---
    $h3 = Join-Path $root 'h3'; $c3 = Join-Path $root 'c3'; New-OwnHome $h3; New-Cfg $c3 $h3
    $out = Run 'install.ps1' @{ TargetHome = $h3; Force = $true }
    $kept = @(Get-ChildItem $h3 -Recurse -Force -Filter '*.before-playbook-*' | ForEach-Object { (Txt $_.FullName).Trim() })
    Check ($script:code -eq 0 -and (Txt "$h3\.claude\CLAUDE.md") -notmatch 'OWN-RULE-MARK' -and $kept -contains '- OWN-RULE-MARK' -and $kept -contains 'OWN-ADVISOR' -and $kept -contains 'OWN-HANDOFF') 'replace: own files stop working and are kept as copies'

    # --- the pointer is lost: rules written by a playbook, config folder unknown ---
    Remove-Item (Join-Path $h3 '.agent-playbook') -Recurse
    $out = Run 'preflight.ps1' @{ TargetHome = $h3; NoGitHub = $true }
    Check ($out.TrimStart().StartsWith('STATE: half installed') -and $out -notmatch 'REPLACED\s+~') 'a lost config folder is reported, not taken for own rules'

    # --- add-ons: who needs it and what to check, for every one ---
    $out = Run 'expansion.ps1' @{ Action = 'list'; TargetHome = $h1 }
    $n = @(Get-ChildItem (Join-Path $repo 'expansions') -Directory).Count
    Check ([regex]::Matches($out, 'Gives you:.*Price:').Count -eq $n -and [regex]::Matches($out, 'Who needs this:').Count -eq $n -and [regex]::Matches($out, 'Check first:').Count -eq $n) 'every add-on in the list says what it gives, its price, who needs it and what to check'
}
finally { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "$($failures.Count) check(s) failed"; exit 1 }
'all checks passed'
