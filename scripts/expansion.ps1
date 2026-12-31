# Switches expansions (expansions/<name>/) on and off, one at a time.
#   pwsh -File scripts/expansion.ps1 list
#   pwsh -File scripts/expansion.ps1 enable  <name> [-DryRun] [-Force]
#   pwsh -File scripts/expansion.ps1 disable <name> [-DryRun]
# An expansion folder may hold:
#   settings.json - keys merged into ~/.claude/settings.json; "<EXPANSION>" is replaced with the
#                   folder's full path (forward slashes). Hooks are appended per event and recognised
#                   later by that path; env, enabledPlugins and extraKnownMarketplaces are merged
#                   entry by entry; other top-level keys are set only when absent or equal. A
#                   different existing value (key, entry or this expansion's own hooks of an event) stops
#                   the enable unless -Force, which replaces only that. Disable removes only what equals the expansion's.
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
# The enabled list is <config>\expansions.txt. settings.json is backed up to settings.json.bak before
# every write, and -DryRun only shows what would change.
param(
    [Parameter(Position = 0, Mandatory)] [ValidateSet('list', 'enable', 'disable')] [string]$Action,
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
try { $ConfigDir = Resolve-ConfigDir $ConfigDir $TargetHome } catch { "STOP - $($_.Exception.Message)"; exit 1 }
$utf8 = [Text.UTF8Encoding]::new($false)
$expRoot = Join-Path $repo 'expansions'
$listFile = Join-Path $ConfigDir 'expansions.txt'
$settingsFile = Join-Path $TargetHome '.claude\settings.json'

function Get-Enabled { @(Get-EnabledExpansions $ConfigDir) }
function Save-Enabled([string[]]$names) {
    if ($DryRun) { return }
    [IO.File]::WriteAllText($listFile, ("# Enabled agent-playbook expansions, one per line (managed by scripts/expansion.ps1)`n" + (($names | Sort-Object -Unique) -join "`n") + "`n"), $utf8)
}

if ($Action -eq 'list') {
    $enabled = Get-Enabled
    Get-ChildItem $expRoot -Directory | ForEach-Object {
        $title = (Get-Content (Join-Path $_.FullName 'README.md') -TotalCount 1) -replace '^#\s*(Expansion:\s*)?', ''
        '{0} {1,-22} {2}' -f $(if ($enabled -contains $_.Name) { '[on] ' } else { '[off]' }), $_.Name, $title
        # what the user gets and pays, who it is for, and which fact to check on this computer before offering it
        Get-Content (Join-Path $_.FullName 'README.md') -TotalCount 10 | Where-Object { $_ -match '^\*\*(Gives you|Who needs this|Check first):\*\*' } | ForEach-Object { "        $($_ -replace '\*\*', '')" }
    }
    foreach ($n in $enabled) { if (-not (Test-Path (Join-Path $expRoot $n))) { "[on]  $n (MISSING: no such expansion in this playbook)" } }
    exit 0
}

if (-not $Name -or $Name -notmatch '^[a-z0-9][a-z0-9-]*$') { "STOP - name an expansion (see: expansion.ps1 list)."; exit 1 }
# Renamed expansions: the old name still works, and the enabled list is moved to the new one.
$resolved = Resolve-ExpansionName $Name
if ($resolved -ne $Name) { "note: '$Name' is now '$resolved'"; $Name = $resolved }
$dir = Join-Path $expRoot $Name
if (-not (Test-Path $dir)) {
    # taken out of the playbook while the user had it on: the list must let go of it, or no later deploy works
    if ($Action -eq 'disable' -and (Get-Enabled) -contains $Name) {
        Save-Enabled @(Get-Enabled | Where-Object { $_ -ne $Name })
        "$(if ($DryRun) { 'would be' } else { 'now' }) off: $Name (it is no longer in the playbook; docs/UNINSTALL.md says what it may have left)"
        exit 0
    }
    "STOP - no expansion '$Name' in $expRoot."; exit 1
}
$dirFwd = (Get-FullPath $dir) -replace '\\', '/'

function Read-Settings([string]$file) {
    if (-not (Test-Path $file)) { return [ordered]@{} }
    $read = [IO.File]::ReadAllText($file, $utf8) | ConvertFrom-Json -AsHashtable -DateKind String
    if ($null -eq $read) { [ordered]@{} } else { $read }   # an empty file
}
function Get-Json($value) { ConvertTo-Json -InputObject $value -Depth 100 -Compress }
# A hook group belongs to this expansion when one of its commands names the expansion's folder.
function Test-Ours($group) { foreach ($h in @($group.hooks)) { if ("$($h.command)".Replace('\', '/').Contains($dirFwd)) { return $true } }; $false }

# Map-like keys whose entries are merged one by one; every other key is set or removed as a whole.
$mapKeys = @('env', 'enabledPlugins', 'extraKnownMarketplaces')

# What the expansion adds, per agent. Codex has hooks in Claude Code's shape; in Antigravity's file every top-level key is
# one named set of hooks, ours are called agent-playbook-<name>. An agent that is not on this computer is left out.
$plan = [Collections.Generic.List[object]]::new()
foreach ($t in @{ Add = 'settings.json'; File = $settingsFile; Label = 'settings.json' },
    @{ Add = 'codex-hooks.json'; File = Join-Path $TargetHome '.codex\hooks.json'; Label = 'Codex hooks.json'; Needs = '.codex' },
    @{ Add = 'antigravity-hooks.json'; File = Join-Path $TargetHome '.gemini\config\hooks.json'; Label = 'Antigravity hooks.json'; Needs = '.gemini' }) {
    $fragFile = Join-Path $dir $t.Add
    if (-not (Test-Path $fragFile)) { continue }
    if ($t.Needs -and -not (Test-Path (Join-Path $TargetHome $t.Needs))) { "$($t.Label): skipped, there is no ~/$($t.Needs) here (after installing that agent run this again)"; continue }
    $fragment = ([IO.File]::ReadAllText($fragFile, $utf8).Replace('<EXPANSION>', $dirFwd).Replace('<PLAYBOOK>', ((Get-FullPath $repo) -replace '\\', '/'))) | ConvertFrom-Json -AsHashtable -DateKind String
    $file = $t.File
    $settings = Read-Settings $file
    $changes = [Collections.Generic.List[string]]::new()

    if ($Action -eq 'enable' -and $fragment) {
        foreach ($key in @($fragment.Keys)) {
            if ($key -eq 'hooks') {
                if (-not $settings.Contains('hooks')) { $settings['hooks'] = [ordered]@{} }
                if ($settings.hooks -isnot [Collections.IDictionary]) { "STOP - 'hooks' in $file is not in the form the agent reads (a map of events). Repair it first."; exit 1 }
                foreach ($event in @($fragment.hooks.Keys)) {
                    $existing = [Collections.Generic.List[object]]::new()
                    if ($settings.hooks.Contains($event)) { foreach ($g in @($settings.hooks[$event])) { $existing.Add($g) } }
                    # an older or tuned version of our hook is replaced, never doubled: both would run
                    $ours = @($existing | Where-Object { Test-Ours $_ })
                    $new = @($fragment.hooks[$event])
                    if ($ours.Count) {
                        if ((Get-Json $ours) -eq (Get-Json $new)) { continue }
                        if (-not $Force) { "STOP - $file already has a different 'hooks.$event' entry of this expansion. Rerun with -Force to replace it (a .bak is kept)."; exit 1 }
                        foreach ($group in $ours) {
                            $theirs = @($group.hooks | Where-Object { -not (Test-Ours @{ hooks = @($_) }) })   # the user's own command in the same group stays
                            if ($theirs.Count) { $group.hooks = $theirs } else { $null = $existing.Remove($group) }
                        }
                        $changes.Add("replace hook $event")
                    } else { $changes.Add("add hook $event") }
                    foreach ($group in $new) { $existing.Add($group) }
                    $settings.hooks[$event] = $existing.ToArray()
                }
            } elseif ($mapKeys -contains $key -and $settings.Contains($key) -and $settings[$key] -is [Collections.IDictionary] -and $fragment[$key] -is [Collections.IDictionary]) {
                foreach ($sub in @($fragment[$key].Keys)) {
                    if (-not $settings[$key].Contains($sub)) {
                        $settings[$key][$sub] = $fragment[$key][$sub]; $changes.Add("set $key.$sub")
                    } elseif ((Get-Json $settings[$key][$sub]) -ne (Get-Json $fragment[$key][$sub])) {
                        if (-not $Force) { "STOP - $file already has a different '$key.$sub'. Rerun with -Force to replace it (a .bak is kept)."; exit 1 }
                        $settings[$key][$sub] = $fragment[$key][$sub]; $changes.Add("replace $key.$sub")
                    }
                }
            } elseif (-not $settings.Contains($key)) {
                $settings[$key] = $fragment[$key]; $changes.Add("set $key")
            } elseif ((Get-Json $settings[$key]) -ne (Get-Json $fragment[$key])) {
                if (-not $Force) { "STOP - $file already has a different '$key'. Rerun with -Force to replace it (a .bak is kept)."; exit 1 }
                $settings[$key] = $fragment[$key]; $changes.Add("replace $key")
            }
        }
    }
    if ($Action -eq 'disable' -and $fragment) {
        foreach ($key in @($fragment.Keys)) {
            if ($key -eq 'hooks') {
                if ($settings['hooks'] -isnot [Collections.IDictionary]) { continue }
                foreach ($event in @($settings.hooks.Keys)) {
                    $keep = [Collections.Generic.List[object]]::new(); $removed = 0; $shared = 0
                    foreach ($group in @($settings.hooks[$event])) {
                        if (-not (Test-Ours $group)) { $keep.Add($group); continue }
                        $theirs = @($group.hooks | Where-Object { -not (Test-Ours @{ hooks = @($_) }) })   # the user's own command in the same group stays
                        if ($theirs.Count) { $group.hooks = $theirs; $keep.Add($group); $shared++ } else { $removed++ }
                    }
                    if ($removed) { $changes.Add("remove $removed hook group(s) from $event") }
                    if ($shared) { $changes.Add("remove this expansion's command from $shared hook group(s) of $event, your own command there stays") }
                    if ($removed -or $shared) {
                        if ($keep.Count) { $settings.hooks[$event] = $keep.ToArray() } else { $settings.hooks.Remove($event) }
                    }
                }
                if ($settings.hooks.Count -eq 0) { $settings.Remove('hooks') }
            } elseif ($mapKeys -contains $key -and $settings.Contains($key) -and $settings[$key] -is [Collections.IDictionary] -and $fragment[$key] -is [Collections.IDictionary]) {
                foreach ($sub in @($fragment[$key].Keys)) {
                    if (-not $settings[$key].Contains($sub)) { continue }
                    if ((Get-Json $settings[$key][$sub]) -eq (Get-Json $fragment[$key][$sub])) { $settings[$key].Remove($sub); $changes.Add("remove $key.$sub") }
                    else { "  kept $key.$sub (it differs from the expansion's value, so it is yours)" }
                }
                if ($settings[$key].Count -eq 0) { $settings.Remove($key) }
            } elseif ($settings.Contains($key) -and ($key -like 'agent-playbook-*' -or (Get-Json $settings[$key]) -eq (Get-Json $fragment[$key]))) {
                $settings.Remove($key); $changes.Add("remove $key")
            } elseif ($settings.Contains($key)) {
                "  kept $key (it differs from the expansion's value, so it is yours)"
            }
        }
    }
    $plan.Add(@{ File = $file; Label = $t.Label; Settings = $settings; Changes = $changes })
}

# nothing is written before every file has passed: a stop above leaves all of them as they were
if (-not $plan.Count) { 'settings.json: nothing to change' }
foreach ($p in $plan) {
    if (-not $p.Changes.Count) { "$($p.Label): nothing to change"; continue }
    "$($p.Label): $($p.Changes -join '; ')"
    if ($DryRun) { continue }
    New-Item -ItemType Directory -Force (Split-Path $p.File) | Out-Null
    if (Test-Path $p.File) {
        # -Force replaced a value of the user's: keep the whole file under a name no later run reuses
        if ($p.Changes | Where-Object { $_ -like 'replace *' }) { "your settings from before are kept as $(Save-OwnCopy $p.File)" }
        Copy-Item $p.File "$($p.File).bak" -Force
    }
    $tmp = "$($p.File).tmp"
    [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $p.Settings -Depth 100), $utf8)
    $null = [IO.File]::ReadAllText($tmp, $utf8) | ConvertFrom-Json -AsHashtable   # never leave a broken file
    Move-Item $tmp $p.File -Force
}
if ($Action -eq 'enable' -and ($plan | Where-Object { $_.Label -like 'Codex*' -and $_.Changes.Count })) {
    'Codex runs a new or changed hook only after you have trusted it once: open Codex, type /hooks and look at it. Until then it skips the hook without a word.'
}

$enabled = Get-Enabled
if ($Action -eq 'enable') { Save-Enabled (@($enabled) + $Name) } else { Save-Enabled @($enabled | Where-Object { $_ -ne $Name }) }
"$(if ($DryRun) { 'would be' } else { 'now' }) $(if ($Action -eq 'enable') { 'on' } else { 'off' }): $Name"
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
