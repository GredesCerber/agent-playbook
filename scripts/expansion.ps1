# Switches expansions (expansions/<name>/) on and off, one at a time, and keeps their settings up to date.
#   pwsh -File scripts/expansion.ps1 list
#   pwsh -File scripts/expansion.ps1 enable  <name> [-DryRun] [-Force]
#   pwsh -File scripts/expansion.ps1 disable <name> [-DryRun]
#   pwsh -File scripts/expansion.ps1 sync [-DryRun]     brings the settings of everything that is on to this version
#                                                       of the playbook; install.ps1 runs it
# <name> is an expansion, or `core`: the settings every user is offered (examples/settings.snippet.json: questions
# before commands that cannot be undone, .env files closed, the model of subagents), and the user's my/commands.txt
# (see instructions/shared/commands.txt): the same list reaches Codex and Antigravity through the guard expansion.
# Your own expansions live in <config>/my/expansions/<name>/, in the same form; docs/REFERENCE.md, "Your own add-on".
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
#   check.ps1     - asked by doctor.ps1 whether the expansion works; it changes nothing (see there).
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
$expRoot = Join-Path $repo 'expansions'; $ownRoot = Join-Path $ConfigDir 'my\expansions'
# `core`, and a former name of a playbook expansion, already mean something else
function Test-OwnName([string]$n) { $n -cmatch '^[a-z0-9][a-z0-9-]*$' -and $n -ne 'core' -and (Resolve-ExpansionName $n) -eq $n }
function Get-Dir([string]$n) { Get-ExpansionDir $repo $ConfigDir $n }
$listFile = Join-Path $ConfigDir 'expansions.txt'
$coreFile = Join-Path $repo 'examples\settings.snippet.json'
$commandsFile = Join-Path $ConfigDir 'my\commands.txt'
# The user's list of commands for all agents, in the form of Claude Code. "off" takes back what this unit offers.
function Add-OwnCommands($wanted) {
    if (-not (Test-Path -LiteralPath $commandsFile)) { return }
    $lines = foreach ($line in [IO.File]::ReadAllLines($commandsFile, $utf8)) { if ($line -match '^\s*(?!#)(?:(ask|deny|off)\s+)?(\S.*?)\s*$') { [pscustomobject]@{ Kind = "$($Matches[1])".ToLowerInvariant(); Command = $Matches[2] } } }
    foreach ($l in @($lines | Where-Object Kind -ne 'off') + @($lines | Where-Object Kind -eq 'off')) {   # "off" last: it also holds against a line of the same file
        $kind = if ($l.Kind) { $l.Kind } else { 'ask' }; $command = $l.Command
        foreach ($shell in 'Bash', 'PowerShell') {
            if ($kind -eq 'off') { foreach ($k in @(Get-Keys $wanted)) { if ($k -ieq "list:ask/$shell($command)") { $wanted.Remove($k) } } } else { $wanted["list:$kind/$shell($command)"] = $true }
        }
    }
}

function Get-Enabled { @(Get-EnabledExpansions $ConfigDir -WithCore) }
function Get-ListText([string[]]$names) { "# Enabled agent-playbook expansions, one per line (managed by scripts/expansion.ps1)`n" + (($names | Sort-Object -Unique) -join "`n") + "`n" }

if ($Action -eq 'list') {
    $enabled = Get-Enabled
    '{0} {1,-22} {2}' -f $(if ($enabled -contains 'core') { '[on] ' } else { '[off]' }), 'core', 'The offered settings of Claude Code (not an add-on): it asks before commands that cannot be undone (in Antigravity and Codex: guard) and leaves .env files closed'
    $theirs = @(Get-ChildItem -LiteralPath $expRoot -Directory)
    $own = @(if (Test-Path -LiteralPath $ownRoot) { Get-ChildItem -LiteralPath $ownRoot -Directory })
    foreach ($d in @($theirs | Where-Object { $own.Name -notcontains $_.Name }) + $own) {
        $readme = Join-Path $d.FullName 'README.md'; $text = if (Test-Path -LiteralPath $readme) { Get-Content -LiteralPath $readme -TotalCount 10 }
        $title = "$($text | Select-Object -First 1)" -replace '^#\s*(Expansion:\s*)?', ''
        if ($own -contains $d -and -not (Test-OwnName $d.Name)) { "[---] $($d.Name) (yours): this name cannot be used, rename the folder (small letters, digits and -)"; continue }
        if ($own -contains $d) { $title = "(yours$(if ($theirs.Name -contains $d.Name) { ', in place of the one in the playbook' })) $title" }
        '{0} {1,-22} {2}' -f $(if ($enabled -contains $d.Name) { '[on] ' } else { '[off]' }), $d.Name, $title
        # what the user gets and pays, who it is for, and which fact to check on this computer before offering it
        $text | Where-Object { $_ -match '^\*\*(Gives you|Who needs this|Check first):\*\*' } | ForEach-Object { "        $($_ -replace '\*\*', '')" }
    }
    foreach ($n in $enabled) { if ($n -ne 'core' -and -not (Test-Path -LiteralPath (Get-Dir $n))) { "[on]  $n (MISSING: no such expansion in this playbook or in my/expansions)" } }
    exit 0
}

$enabled = Get-Enabled
if ($Action -eq 'sync') {
    if ($Name) { 'STOP - sync takes no name: it goes through everything that is on.'; exit 1 }
    $units = @(@($enabled | Where-Object { $_ -eq 'core' }) + @($enabled | Where-Object { $_ -ne 'core' -and (Test-Path -LiteralPath (Get-Dir $_)) }))
} else {
    if (-not $Name -or $Name -notmatch '^[a-z0-9][a-z0-9-]*$') { "STOP - name an expansion: small letters, digits and - (see: expansion.ps1 list)."; exit 1 }
    # Renamed expansions: the old name still works, and the enabled list is moved to the new one.
    $resolved = Resolve-ExpansionName $Name
    if ($Action -eq 'enable' -and -not (Test-OwnName $Name) -and (Test-Path -LiteralPath (Join-Path $ownRoot $Name))) { "STOP - your expansion '$Name' has a name that cannot be used. Rename its folder (small letters, digits and -)."; exit 1 }
    if ($resolved -ne $Name) { "note: '$Name' is now '$resolved'"; $Name = $resolved }
    # taken out of the playbook while the user had it on: disable still takes its entries away, and no later deploy stops on it
    if ($Name -ne 'core' -and -not (Test-Path -LiteralPath (Get-Dir $Name)) -and -not ($Action -eq 'disable' -and $enabled -contains $Name)) { "STOP - no expansion '$Name' in $expRoot or $ownRoot."; exit 1 }
    $units = @($Name)
}

$repoFwd = (Get-FullPath $repo) -replace '\\', '/'
$inUse = if ($Action -ne 'disable') { Get-OtherClone $repo $TargetHome }
if ($inUse -and $DryRun) { "note: this home uses the playbook in $inUse; below is what would change if it used this one." }
elseif ($inUse) { "STOP - this home uses the playbook in $inUse. Run the script there, or move over to this clone first: pwsh -File scripts/init-config.ps1 -ConfigDir `"$ConfigDir`""; exit 1 }
$stateFile = Join-Path $TargetHome '.agent-playbook\settings-record.json'
# The settings files, and where a unit keeps what it offers for each. An agent that is not on this computer is left out.
$targets = @(
    @{ Id = 'claude'; Add = 'settings.json'; File = Join-Path $TargetHome '.claude\settings.json'; Label = 'settings.json' }
    @{ Id = 'codex'; Add = 'codex-hooks.json'; File = Join-Path $TargetHome '.codex\hooks.json'; Label = 'Codex hooks.json'; Needs = '.codex' }
    @{ Id = 'antigravity'; Add = 'antigravity-hooks.json'; File = Join-Path $TargetHome '.gemini\config\hooks.json'; Label = 'Antigravity hooks.json'; Needs = '.gemini' }
)
$open = [ordered]@{}
try {
    $records = Read-JsonFile $stateFile; $made = @{}
    foreach ($t in $targets) {
        $made[$t.Id] = [Collections.Generic.List[string]]::new()
        if ($records['~made'] -and (Test-Path -LiteralPath $t.File)) { foreach ($m in @($records['~made'][$t.Id])) { if ($m) { $made[$t.Id].Add($m) } } }
    }
    foreach ($unit in $units) {
        $dir = Get-Dir $unit
        $dirFwd = (Get-FullPath $dir) -replace '\\', '/'
        $places = @($repoFwd, ($dirFwd -replace '/expansions/[^/]+$', ''))
        $legacy = -not $records.Contains($unit)   # switched on by a playbook that kept no record
        $unitRec = if ($records.Contains($unit)) { $records[$unit] } else { New-Map }
        foreach ($t in $targets) {
            $source = if ($unit -ne 'core') { Join-Path $dir $t.Add } elseif ($t.Id -eq 'claude') { $coreFile }
            $offers = $source -and (Test-Path -LiteralPath $source)
            $was = $unitRec[$t.Id]
            # an expansion that is gone: its hooks are still known by the path of its folder
            if (-not $offers -and -not $was -and ($unit -eq 'core' -or (Test-Path -LiteralPath $dir))) { continue }
            if ($t.Needs -and -not (Test-Path (Join-Path $TargetHome $t.Needs))) {
                if ($Action -ne 'sync') { "$($t.Label): skipped, there is no ~/$($t.Needs) here (after installing that agent run this again)" }
                continue
            }
            $wanted = New-Map
            if ($offers) {
                $text = [IO.File]::ReadAllText($source, $utf8).Replace('<EXPANSION>', $dirFwd).Replace('<PLAYBOOK>', $repoFwd)
                $wanted = Get-Entries ($text | ConvertFrom-Json -AsHashtable -DateKind String) $unit
                if ($unit -eq 'core') { Add-OwnCommands $wanted }
            }
            if (-not $open.Contains($t.Id)) { $open[$t.Id] = New-AgentFile $t.File $t.Label }
            $f = $open[$t.Id]
            $otherNames = @($records.get_Keys() | Where-Object { $_ -ne $unit -and $enabled -contains $_ -and $records[$_][$t.Id] })
            $others = @($otherNames | ForEach-Object { , $records[$_][$t.Id]['entries'] })
            $new = Merge-Unit $f $unit $wanted $was $Action ($enabled -contains $unit) $legacy $Force $others $made[$t.Id] $places
            if ($new) { $unitRec[$t.Id] = $new } else { $unitRec.Remove($t.Id) }
            # -Force had put this unit's value in the place of another one's: that one is back
            foreach ($key in @($f.Removed)) {
                foreach ($o in $otherNames) {
                    $theirs = $records[$o][$t.Id]; if (-not $theirs['entries'].Contains($key)) { continue }
                    $id = Split-Id $key; Set-Entry $f $id $theirs['entries'][$key] $made[$t.Id]
                    $f.Changes.Add("set $($id.Name) (from $o)"); break
                }
            }
            $f.Removed.Clear()
        }
        # also an empty one: an agent that comes to this computer later is then new, not one the user cleared
        if ($unitRec.Count -or $Action -eq 'enable' -or (-not $legacy -and $Action -eq 'sync')) { $records[$unit] = $unitRec } else { $records.Remove($unit) }
    }
    $records.Remove('~made'); $keep = New-Map
    foreach ($t in $targets) { if ($made[$t.Id].Count) { $keep[$t.Id] = @($made[$t.Id] | Select-Object -Unique) } }
    if ($records.get_Count() -and $keep.Count) { $records['~made'] = $keep }
} catch { "STOP - $($_.Exception.Message)"; exit 1 }

# nothing is written before every file has passed: a stop leaves all of them as they were
if (-not $open.Count) { 'settings.json: nothing to change' }
$write = [ordered]@{}; $report = [Collections.Generic.List[string]]::new()
try {
    foreach ($f in $open.Values) {
        $f.Notes | ForEach-Object { $report.Add($_) }
        $new = @($f.Rules | Where-Object { $_ -like '+*' }).Count; $out = $f.Rules.Count - $new
        if ($new) { $f.Changes.Add("add $new rule(s) to permissions") }
        if ($out) { $f.Changes.Add("remove $out rule(s) from permissions") }
        if (-not $f.Changes.Count) { $report.Add("$($f.Label): nothing to change"); continue }
        $report.Add("$($f.Label): $($f.Changes -join '; ')")
        $f.Rules | ForEach-Object { $report.Add("  $_") }
        $write[$f.Path] = Get-JsonText $f.Json
        if (-not $f.Plain) { $report.Add("  comments in $($f.Path) cannot be kept$(if ($DryRun) { ': a copy of the file would be' })") }
        if ($DryRun -or -not (Test-Path -LiteralPath $f.Path)) { continue }
        # a value of the user's is replaced, or comments are lost: keep the whole file under a name no later run reuses
        if ($f.Replaced -or -not $f.Plain) { $report.Add("your settings from before are kept as $(Save-OwnCopy $f.Path)") }
        Copy-Item -LiteralPath $f.Path -Destination "$($f.Path).bak" -Force
    }
    if ($records.get_Count() -or (Test-Path -LiteralPath $stateFile)) { $write[$stateFile] = Get-JsonText $records }
    if ($Action -ne 'sync') { $write[$listFile] = Get-ListText $(if ($Action -eq 'enable') { @($enabled) + $Name } else { $enabled | Where-Object { $_ -ne $Name } }) }
    if (-not $DryRun) { Save-Files $write }
} catch { "STOP - $($_.Exception.Message)"; exit 1 }
$report
if ($Action -ne 'disable' -and $open.Contains('codex') -and $open['codex'].Changes.Count) {
    'Codex runs a new or changed hook only after you have trusted it once: open Codex, type /hooks and look at it. Until then it skips the hook without a word.'
}
if ($Action -eq 'sync') { exit 0 }
if (-not $DryRun) { try { & (Join-Path $PSScriptRoot 'map.ps1') -TargetHome $TargetHome -ConfigDir $ConfigDir } catch { "setup map: not renewed ($($_.Exception.Message))" } }

"$(if ($DryRun) { 'would be' } else { 'now' }) $(if ($Action -eq 'enable') { 'on' } else { 'off' }): $Name"
if ($Name -eq 'core') {
    if ($Action -eq 'enable') {
        'From now on install.ps1 also adds the questions that a newer playbook brings. A rule you delete from settings.json stays out.'
        "The .env rules stop Claude Code's file tools and the file commands it recognizes. In the folder you work in, .env and every .env.* are closed except .env.example; elsewhere only the listed names. A script or program that opens the file itself, a search that does not name it, and other agents are not stopped."
    }
    exit 0
}
$dir = Get-Dir $Name
if (-not (Test-Path -LiteralPath $dir)) { 'Its folder is gone; for one of the playbook docs/UNINSTALL.md says what else it may have left.'; exit 0 }
if ($Action -eq 'enable' -and $Name -eq 'guard' -and $enabled -notcontains 'core' -and (Test-Path -LiteralPath (Join-Path $TargetHome '.claude'))) { 'Claude Code stops the same commands by its own rules: scripts/expansion.ps1 enable core' }
if ($Action -eq 'disable' -and $Name -eq 'config-backup' -and -not $DryRun) {
    # no later run would clear them, and the status line would say "backup failed" forever
    Remove-Item (Join-Path $ConfigDir '.sync-failed'), (Join-Path $TargetHome '.agent-playbook\backup-failed') -ErrorAction SilentlyContinue
}
if ($Action -eq 'enable' -and -not $DryRun) {
    'It works almost out of the box. Use it in real work for a while and tune what gets in the way: settings in ~/.claude/settings.json (disable leaves values you changed alone), rules in my/rules.md or my/rules.claude.md (they come after and win). Its README lists the usual knobs.'
}
if (Test-Path -LiteralPath (Join-Path $dir 'skills')) {
    $commands = (Get-ChildItem -LiteralPath (Join-Path $dir 'skills') -Directory | ForEach-Object { "/$($_.Name)" }) -join ', '
    "This expansion has a command ($commands): run scripts/install.ps1 to $(if ($Action -eq 'enable') { 'add' } else { 'remove' }) it$(if (Get-ChildItem -LiteralPath $dir -Filter 'rules*.md') { ' together with the rules' }). A new chat sees the change."
} elseif (Get-ChildItem -LiteralPath $dir -Filter 'rules*.md') {
    "This expansion has rules: run scripts/deploy-instructions.ps1 to $(if ($Action -eq 'enable') { 'add' } else { 'remove' }) them."
}
exit 0
