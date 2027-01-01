# Switches expansions (expansions/<name>/) on and off, one at a time, and keeps their settings up to date.
#   pwsh -File scripts/expansion.ps1 list
#   pwsh -File scripts/expansion.ps1 enable  <name> [-DryRun] [-Force]
#   pwsh -File scripts/expansion.ps1 disable <name> [-DryRun]
#   pwsh -File scripts/expansion.ps1 sync [-DryRun]     brings the settings of everything that is on to this version
#                                                       of the playbook; install.ps1 runs it
# <name> is an expansion, or `core`: the settings every user is offered (examples/settings.snippet.json: questions
# before commands that cannot be undone, .env files closed, the model of subagents).
# An expansion folder may hold:
#   settings.json - what goes into ~/.claude/settings.json; "<EXPANSION>" is replaced with the folder's full path
#                   (forward slashes). Hooks go next to the user's own; env, enabledPlugins and extraKnownMarketplaces are
#                   merged entry by entry, permissions.ask and deny rule by rule (permissions.allow is refused);
#                   any other top-level key as a whole.
#   codex-hooks.json, antigravity-hooks.json - the same for ~/.codex/hooks.json and ~/.gemini/config/hooks.json,
#                   when that agent is on this computer; "<PLAYBOOK>" is this clone. Hooks start in the
#                   project's folder. Codex starts them with PowerShell (pwsh or the old 5.1: no "&&" there).
#                   Antigravity uses cmd, which looks for programs in that folder first: its commands begin with
#                   "set NoDefaultCurrentDirectoryInExePath=1&&", so a node.bat in a project is not run.
#   skills/<name>/ - a skill, so a command of the expansion; install.ps1 copies it for all agents while the
#                   expansion is on and removes it after. "<EXPANSION>" in its .md files is replaced as above.
#   rules.md      - rules appended to every agent's instructions by deploy-instructions.ps1, after the
#                   playbook rules and before my/rules.md; rules.<agent>.md (claude, codex, antigravity)
#                   goes to that agent only.
# What was written is recorded, so the playbook changes and removes only its own entries; lib/settings.ps1 says how.
# A value the user already has or changed: enable stops and names it (-Force replaces it), sync leaves it and says so.
# What is on stands in <config>\expansions.txt. A settings file is copied to <name>.bak before every write, and
# -DryRun only shows what would change.
param(
    [Parameter(Position = 0, Mandatory)] [ValidateSet('list', 'enable', 'disable', 'sync')] [string]$Action,
    [Parameter(Position = 1)] [string]$Name,
    [switch]$DryRun,
    [switch]$Force,
    [string]$TargetHome = $HOME,
    [string]$ConfigDir
)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\config.ps1')
. (Join-Path $PSScriptRoot 'lib\settings.ps1')
try { $ConfigDir = Resolve-ConfigDir $ConfigDir $TargetHome } catch { "STOP - $($_.Exception.Message)"; exit 1 }
$utf8 = [Text.UTF8Encoding]::new($false)
$expRoot = Join-Path $repo 'expansions'
$listFile = Join-Path $ConfigDir 'expansions.txt'
$coreFile = Join-Path $repo 'examples\settings.snippet.json'

function Get-Enabled { @(Get-EnabledExpansions $ConfigDir -WithCore) }
function Save-Enabled([string[]]$names) {
    if ($DryRun) { return }
    [IO.File]::WriteAllText($listFile, ("# Enabled agent-playbook expansions, one per line (managed by scripts/expansion.ps1)`n" + (($names | Sort-Object -Unique) -join "`n") + "`n"), $utf8)
}

if ($Action -eq 'list') {
    $enabled = Get-Enabled
    '{0} {1,-22} {2}' -f $(if ($enabled -contains 'core') { '[on] ' } else { '[off]' }), 'core', 'The offered settings of Claude Code (not an add-on): it asks before commands that cannot be undone and leaves .env files closed'
    Get-ChildItem $expRoot -Directory | ForEach-Object {
        $title = (Get-Content (Join-Path $_.FullName 'README.md') -TotalCount 1) -replace '^#\s*(Expansion:\s*)?', ''
        '{0} {1,-22} {2}' -f $(if ($enabled -contains $_.Name) { '[on] ' } else { '[off]' }), $_.Name, $title
        # what the user gets and pays, who it is for, and which fact to check on this computer before offering it
        Get-Content (Join-Path $_.FullName 'README.md') -TotalCount 10 | Where-Object { $_ -match '^\*\*(Gives you|Who needs this|Check first):\*\*' } | ForEach-Object { "        $($_ -replace '\*\*', '')" }
    }
    foreach ($n in $enabled) { if ($n -ne 'core' -and -not (Test-Path (Join-Path $expRoot $n))) { "[on]  $n (MISSING: no such expansion in this playbook)" } }
    exit 0
}

$enabled = Get-Enabled
if ($Action -eq 'sync') {
    if ($Name) { 'STOP - sync takes no name: it goes through everything that is on.'; exit 1 }
    $units = @(@($enabled | Where-Object { $_ -eq 'core' }) + @($enabled | Where-Object { $_ -ne 'core' -and (Test-Path (Join-Path $expRoot $_)) }))
} else {
    if (-not $Name -or $Name -notmatch '^[a-z0-9][a-z0-9-]*$') { "STOP - name an expansion (see: expansion.ps1 list)."; exit 1 }
    # Renamed expansions: the old name still works, and the enabled list is moved to the new one.
    $resolved = Resolve-ExpansionName $Name
    if ($resolved -ne $Name) { "note: '$Name' is now '$resolved'"; $Name = $resolved }
    # taken out of the playbook while the user had it on: disable still takes its entries away, and no later deploy stops on it
    if ($Name -ne 'core' -and -not (Test-Path (Join-Path $expRoot $Name)) -and -not ($Action -eq 'disable' -and $enabled -contains $Name)) { "STOP - no expansion '$Name' in $expRoot."; exit 1 }
    $units = @($Name)
}

$stateFile = Join-Path (Get-StateDir $ConfigDir $TargetHome) 'settings.json'
# The settings files, and where a unit keeps what it offers for each. An agent that is not on this computer is left out.
$targets = @(
    @{ Id = 'claude'; Add = 'settings.json'; File = Join-Path $TargetHome '.claude\settings.json'; Label = 'settings.json' }
    @{ Id = 'codex'; Add = 'codex-hooks.json'; File = Join-Path $TargetHome '.codex\hooks.json'; Label = 'Codex hooks.json'; Needs = '.codex' }
    @{ Id = 'antigravity'; Add = 'antigravity-hooks.json'; File = Join-Path $TargetHome '.gemini\config\hooks.json'; Label = 'Antigravity hooks.json'; Needs = '.gemini' }
)
$open = [ordered]@{}
try {
    $records = Read-JsonFile $stateFile
    foreach ($unit in $units) {
        $dir = Join-Path $expRoot $unit
        $dirFwd = (Get-FullPath $dir) -replace '\\', '/'
        $unitRec = if ($records.Contains($unit)) { $records[$unit] } else { New-Map }
        foreach ($t in $targets) {
            $source = if ($unit -ne 'core') { Join-Path $dir $t.Add } elseif ($t.Id -eq 'claude') { $coreFile }
            $offers = $source -and (Test-Path -LiteralPath $source)
            $was = $unitRec[$t.Id]
            # an expansion that is gone: its hooks are still known by the path of its folder
            if (-not $offers -and -not $was -and (Test-Path $dir)) { continue }
            if ($t.Needs -and -not (Test-Path (Join-Path $TargetHome $t.Needs))) {
                if ($Action -ne 'sync') { "$($t.Label): skipped, there is no ~/$($t.Needs) here (after installing that agent run this again)" }
                continue
            }
            $wanted = New-Map
            if ($offers) {
                $text = [IO.File]::ReadAllText($source, $utf8).Replace('<EXPANSION>', $dirFwd).Replace('<PLAYBOOK>', ((Get-FullPath $repo) -replace '\\', '/'))
                $wanted = Get-Entries ($text | ConvertFrom-Json -AsHashtable -DateKind String) $unit
            }
            if (-not $open.Contains($t.Id)) { $open[$t.Id] = New-AgentFile $t.File $t.Label }
            $f = $open[$t.Id]
            $new = Merge-Unit $f $unit $wanted $was $Action ($enabled -contains $unit) $Force
            if ($new) { $unitRec[$t.Id] = $new } else { $unitRec.Remove($t.Id) }
        }
        if ($unitRec.Count) { $records[$unit] = $unitRec } else { $records.Remove($unit) }
    }
} catch { "STOP - $($_.Exception.Message)"; exit 1 }

# nothing is written before every file has passed: a stop above leaves all of them as they were
if (-not $open.Count) { 'settings.json: nothing to change' }
foreach ($f in $open.Values) {
    $f.Notes
    $new = @($f.Rules | Where-Object { $_ -like '+*' }).Count; $out = $f.Rules.Count - $new
    if ($new) { $f.Changes.Add("add $new rule(s) to permissions") }
    if ($out) { $f.Changes.Add("remove $out rule(s) from permissions") }
    if (-not $f.Changes.Count) { "$($f.Label): nothing to change"; continue }
    "$($f.Label): $($f.Changes -join '; ')"
    $f.Rules | ForEach-Object { "  $_" }
    if ($DryRun) { continue }
    if (Test-Path -LiteralPath $f.Path) {
        # -Force replaced a value of the user's: keep the whole file under a name no later run reuses
        if ($f.Replaced) { "your settings from before are kept as $(Save-OwnCopy $f.Path)" }
        Copy-Item -LiteralPath $f.Path -Destination "$($f.Path).bak" -Force
    }
    Write-JsonFile $f.Path $f.Json
}
if (-not $DryRun -and ($records.Count -or (Test-Path -LiteralPath $stateFile))) { Write-JsonFile $stateFile $records }
if ($Action -ne 'disable' -and $open.Contains('codex') -and $open['codex'].Changes.Count) {
    'Codex runs a new or changed hook only after you have trusted it once: open Codex, type /hooks and look at it. Until then it skips the hook without a word.'
}
if ($Action -eq 'sync') { exit 0 }

if ($Action -eq 'enable') { Save-Enabled (@($enabled) + $Name) } else { Save-Enabled @($enabled | Where-Object { $_ -ne $Name }) }
"$(if ($DryRun) { 'would be' } else { 'now' }) $(if ($Action -eq 'enable') { 'on' } else { 'off' }): $Name"
if ($Name -eq 'core') {
    if ($Action -eq 'enable') {
        'From now on install.ps1 also adds the questions that a newer playbook brings. A rule you delete from settings.json stays out.'
        "The .env rules stop Claude Code's file tools and the file commands it recognizes. In the folder you work in, .env and every .env.* are closed except .env.example; elsewhere only the listed names. A script or program that opens the file itself, a search that does not name it, and other agents are not stopped."
    }
    exit 0
}
$dir = Join-Path $expRoot $Name
if (-not (Test-Path $dir)) { 'It is no longer in the playbook; docs/UNINSTALL.md says what else it may have left.'; exit 0 }
if ($Action -eq 'disable' -and $Name -eq 'config-backup' -and -not $DryRun) {
    # no later run would clear them, and the status line would say "backup failed" forever
    Remove-Item (Join-Path $ConfigDir '.sync-failed'), (Join-Path $TargetHome '.agent-playbook\backup-failed') -ErrorAction SilentlyContinue
}
if ($Action -eq 'enable' -and -not $DryRun) {
    'It works almost out of the box. Use it in real work for a while and tune what gets in the way: settings in ~/.claude/settings.json (disable leaves values you changed alone), rules in my/rules.md or my/rules.claude.md (they come after and win). Its README lists the usual knobs.'
}
if (Test-Path (Join-Path $dir 'skills')) {
    $commands = (Get-ChildItem (Join-Path $dir 'skills') -Directory | ForEach-Object { "/$($_.Name)" }) -join ', '
    "This expansion has a command ($commands): run scripts/install.ps1 to $(if ($Action -eq 'enable') { 'add' } else { 'remove' }) it$(if (Test-Path (Join-Path $dir 'rules*.md')) { ' together with the rules' }). A new chat sees the change."
} elseif (Test-Path (Join-Path $dir 'rules*.md')) {
    "This expansion has rules: run scripts/deploy-instructions.ps1 to $(if ($Action -eq 'enable') { 'add' } else { 'remove' }) them."
}
exit 0
