# Installs agent-playbook plus your config folder into your home folder (Windows, PowerShell 7).
#   pwsh -File scripts/install.ps1 [-StarterDir <folder>] [-ConfigDir <folder>] [-DryRun] [-Force]
# Run scripts/init-config.ps1 once first: it creates the config folder and the pointer this uses.
# What it does:
#   agents/claude/*.md  (a same-named file in <config>/my/agents/claude/ wins; extra files there are added) -> ~/.claude/agents/
#   agents/codex/*.toml (a same-named file in <config>/my/agents/codex/ wins; extra files there are added)  -> ~/.codex/agents/
#   agents/antigravity/*.md (same layering with my/agents/antigravity/) -> ~/.gemini/config/agents/ (only when ~/.gemini exists)
#   skills/<name>/      (a same-named folder in <config>/my/skills/ wins; extra skills there are added)
#                       -> ~/.claude/skills/<name>/ and ~/.agents/skills/<name>/ (Codex), and
#                          ~/.gemini/config/skills/<name>/ (Antigravity, only when ~/.gemini exists)
#   expansions/<switched on>/skills/<name>/ the same way: the command of an expansion comes and goes with it
#   then runs deploy-instructions.ps1 (global CLAUDE.md / AGENTS.md, starter folder)
#   (without -StarterDir: the folder on the "Starter folder" line of my/setup.md)
#   and prints the settings to merge into ~/.claude/settings.json.
# The last line is RESULT: complete, or NOT complete with what was left out and the next step.
# It never edits settings.json. It keeps records of what it installed (<config>\.deployed\playbook\installed.json):
# files that still match their record are updated or removed as the sources change; a file changed
# by hand is left alone unless -Force (then the old copy is kept as <file>.bak).
param([string]$StarterDir, [switch]$DryRun, [switch]$Force, [string]$TargetHome = $HOME, [string]$ConfigDir)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$homeDir = $TargetHome
. (Join-Path $PSScriptRoot 'lib\config.ps1')
try { $ConfigDir = Resolve-ConfigDir $ConfigDir $TargetHome } catch { "STOP - $($_.Exception.Message)"; exit 1 }
$my = Join-Path $ConfigDir 'my'
"Config folder: $ConfigDir"

# Records of what this script installed (target path -> hash), in the config folder. A target that
# still matches its record is ours and is updated freely: a changed playbook file, an edited or
# deleted override in my/. A target that differs from its record (or has none) was changed by hand
# and is left alone unless -Force.
$stateDir = Get-StateDir $ConfigDir $TargetHome
$recordFile = Join-Path $stateDir 'installed.json'
$records = @{}
if (Test-Path $recordFile) { (Get-Content $recordFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $records[$_.Name] = $_.Value } }
$wanted = @{}
$skipped = [Collections.Generic.List[string]]::new()

function Copy-One([string]$src, [string]$dst) {
    $key = $dst.ToLowerInvariant(); $wanted[$key] = $true
    $srcHash = (Get-FileHash $src).Hash; $ours = $false
    if (Test-Path $dst) {
        $dstHash = (Get-FileHash $dst).Hash
        if ($dstHash -eq $srcHash) { $records[$key] = $srcHash; "  same     $dst"; return }
        $ours = $records.ContainsKey($key) -and $records[$key] -eq $dstHash
        if (-not $ours -and -not $Force) { $skipped.Add($dst); "  SKIPPED  $dst (changed outside the installer; rerun with -Force to replace; the old file is kept as .before-playbook-<date>)"; return }
    }
    if ($DryRun) { "  would copy $dst"; return }
    New-Item -ItemType Directory -Force (Split-Path $dst -Parent) | Out-Null
    if (Test-Path $dst) {
        if (-not $ours) { "  kept     $(Save-OwnCopy $dst) (your own file)" }
        Copy-Item $dst "$dst.bak" -Force
    }
    Copy-Item $src $dst -Force
    $records[$key] = $srcHash
    "  copied   $dst"
}

# Playbook files, with whole-file overrides and additions from my/: name -> source path.
function Get-Layered([string]$playbookDir, [string]$myDir, [string]$filter) {
    $set = [ordered]@{}
    foreach ($d in $playbookDir, $myDir) {
        if (Test-Path $d) { Get-ChildItem $d -Filter $filter -File | ForEach-Object { $set[$_.Name] = $_.FullName } }
    }
    $set
}

# Antigravity is optional: its agents and skills are installed only where it is (<home>\.gemini).
$hasAntigravity = Test-Path (Join-Path $homeDir '.gemini')
"Agents:"
$agentSets = @(@{ Src = 'claude'; Filter = '*.md'; Dst = '.claude\agents' }, @{ Src = 'codex'; Filter = '*.toml'; Dst = '.codex\agents' })
if ($hasAntigravity) { $agentSets += @{ Src = 'antigravity'; Filter = '*.md'; Dst = '.gemini\config\agents' } }
foreach ($a in $agentSets) {
    $files = Get-Layered (Join-Path $repo "agents\$($a.Src)") (Join-Path $my "agents\$($a.Src)") $a.Filter
    foreach ($name in $files.Keys) {
        $tag = if (Test-Inside $files[$name] $my) { ' (yours)' } else { '' }
        (Copy-One $files[$name] (Join-Path $homeDir "$($a.Dst)\$name")) + $tag
    }
}

"Skills:"
$skills = [ordered]@{}
# A skill of an expansion names its folder as <EXPANSION>: it is copied from a filled-in version in a temp folder.
$staged = Join-Path ([IO.Path]::GetTempPath()) "playbook-skills-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
try {
    $ofExpansions = foreach ($exp in Get-EnabledExpansions $ConfigDir) {
        $from = Join-Path $repo "expansions\$exp\skills"
        if (-not (Test-Path $from)) { continue }
        $to = Join-Path $staged $exp
        New-Item -ItemType Directory -Force $to | Out-Null
        Copy-Item (Join-Path $from '*') $to -Recurse
        foreach ($f in Get-ChildItem $to -Recurse -File -Filter *.md) {
            [IO.File]::WriteAllText($f.FullName, [IO.File]::ReadAllText($f.FullName).Replace('<EXPANSION>', "$repo/expansions/$exp".Replace('\', '/')), [Text.UTF8Encoding]::new($false))
        }
        $to
    }
    foreach ($d in @(Join-Path $repo 'skills') + @($ofExpansions) + @(Join-Path $my 'skills')) {
        if ($d -and (Test-Path $d)) { Get-ChildItem $d -Directory | ForEach-Object { $skills[$_.Name] = $_.FullName } }
    }
    foreach ($skill in $skills.Keys) {
        $skillSrc = $skills[$skill]
        $skillRoots = @('.claude\skills', '.agents\skills'); if ($hasAntigravity) { $skillRoots += '.gemini\config\skills' }
        foreach ($root in $skillRoots) {
            # a skill of the user's own under the same name: none of our files go in beside it
            $main = Join-Path $homeDir "$root\$skill\SKILL.md"; $ours = Join-Path $skillSrc 'SKILL.md'
            $own = -not $Force -and (Test-Path $main) -and (Test-Path $ours) -and -not $records.ContainsKey($main.ToLowerInvariant()) -and (Get-FileHash $main).Hash -ne (Get-FileHash $ours).Hash
            Get-ChildItem $skillSrc -Recurse -File | ForEach-Object {
                $rel = $_.FullName.Substring($skillSrc.Length + 1)
                if (-not $own -or $rel -eq 'SKILL.md') { Copy-One $_.FullName (Join-Path $homeDir "$root\$skill\$rel") }
            }
        }
    }
} finally { if (Test-Path $staged) { Remove-Item $staged -Recurse -Force } }

# Files installed earlier that no source provides any more (an override or extra file removed from
# my/, a file dropped from the playbook): removed when still unchanged, otherwise only reported.
foreach ($key in @($records.Keys)) {
    if ($wanted.ContainsKey($key)) { continue }
    if (-not (Test-Path $key)) { $records.Remove($key); continue }
    if ((Get-FileHash $key).Hash -ne $records[$key]) { "  KEPT     $key (no longer provided, but changed by hand)"; continue }
    if ($DryRun) { "  would remove $key"; continue }
    Remove-Item $key -Force; $records.Remove($key)
    "  removed  $key (no longer provided)"
}
if (-not $DryRun) {
    New-Item -ItemType Directory -Force $stateDir | Out-Null
    [IO.File]::WriteAllText($recordFile, ($records | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
}

"Global instructions:"
$deployArgs = @{ TargetHome = $TargetHome; Force = $Force; ConfigDir = $ConfigDir }
if ($StarterDir) { $deployArgs.StarterDir = $StarterDir }
if ($DryRun) { $deployArgs.DryRun = $true }
$left = [Collections.Generic.List[string]]::new()
# what the deploy left out of the starter folder counts in the RESULT line below
& (Join-Path $PSScriptRoot 'deploy-instructions.ps1') @deployArgs | ForEach-Object {
    if ($_ -clike 'starter: SKIPPED - *') { if (-not $left.Count) { $left.Add('the starter folder is not in place (see SKIPPED)') } }
    elseif ($_ -clike 'starter: SKIPPED *') { $skipped.Add($_) }
    $_
}
$deployStatus = $LASTEXITCODE

$snippet = Get-Content (Join-Path $repo 'examples\settings.snippet.json') -Raw
""
"Merge these keys into $homeDir\.claude\settings.json (the script does not edit it):"
"(The .env rules stop Claude Code's file tools and the file commands it recognizes. In the folder you work in, .env and every .env.* are blocked except .env.example; elsewhere only the listed names, so other .env.* files there stay readable. A script or program that opens the file itself, a search that does not name it, and other agents are not stopped. The Claude Code docs describe the command check for Bash only; for PowerShell these rules rest on the Read rules, which the docs do not promise.)"
$snippet
"Optional expansions (status line, MCP cleanup and more): pwsh -File scripts\expansion.ps1 list, then enable <name>. With update-reminder the agent tells you when a newer playbook is out."
""
if ($deployStatus -ne 0) { $left.Add('the global rules are not in place (see STOP under "Global instructions")') }
if ($skipped.Count) { $left.Add("$($skipped.Count) file(s) of the user's own left as they were (see SKIPPED)") }
$next = "Next: do what the STOP and SKIPPED lines above say, then rerun. Use -Force only after the user's own text is in $my (docs/SETUP-FOR-AGENTS.md, step 5)."
if ($left.Count) { "RESULT: NOT complete - $($left -join '; '). $next" }
elseif ($DryRun) { 'RESULT: preview only, nothing is installed yet. Rerun without -DryRun.' }
else { 'RESULT: complete. Open a new chat to use it.' }
if ($deployStatus -ne 0) { exit $deployStatus }
