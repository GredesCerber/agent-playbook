# Merges what the playbook offers into the settings files of the agents, and remembers what it wrote.
# Dot-source it after lib\config.ps1; expansion.ps1 is the only caller.
#
# A unit is an expansion, or `core`: the settings of examples/settings.snippet.json. What a unit offers for one file
# is cut into entries, each with an id:
#   key:statusLine          a top-level key as a whole
#   map:env/NAME            one entry of a map (env, enabledPlugins, extraKnownMarketplaces)
#   list:ask/Bash(x *)      one rule of permissions.ask or permissions.deny
#   hooks:Stop              the unit's own hook groups of one event
# The record (<home>\.agent-playbook\settings-record.json; it describes this home, so it is not part of the backup) keeps, per unit
# and file: entries, what the playbook put there, with the value it wrote; seen, offered entries that were there before it and
# so are the user's. `~made` holds the lists and maps it had to create in a file, whatever the unit.
# So there are three values to compare: written last time, there now, wanted now.
#   there now = written last time   the playbook's: an update renews it, disable removes it
#   gone, but written or seen        the user took it out: an update leaves it out, enable puts it back
#   anything else                   the user's: it stays; enable stops and names it, -Force replaces it
# No record (switched on by an older playbook, or the computer is new): hooks and values that equal the offer count as written.
# Rules of ask and deny are a safeguard. An update adds them and never takes one away, without a record they count as
# the user's, and `allow` cannot be offered at all.
# In doubt an entry is the user's. Every function takes dictionaries by method (get_Keys): a setting may be called "Count".

$mapKeys = @('env', 'enabledPlugins', 'extraKnownMarketplaces')

function Test-Map($v) { $v -is [Collections.IDictionary] }
function Get-Keys($map) { @($map.get_Keys()) }
# The same content gives the same text, whatever the order of the keys.
function Get-Canon($v) {
    if (Test-Map $v) { '{' + (@(Get-Keys $v | Sort-Object -CaseSensitive | ForEach-Object { "$(ConvertTo-Json -InputObject "$_"):$(Get-Canon $v[$_])" }) -join ',') + '}' }
    elseif ($v -is [Collections.IEnumerable] -and $v -isnot [string]) { '[' + (@(foreach ($i in $v) { Get-Canon $i }) -join ',') + ']' }
    else { ConvertTo-Json -InputObject $v -Compress }
}
# Names of settings differ by case too (git branch -d and -D), so no [ordered]@{} here.
function New-Map { , [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal) }

function Read-JsonFile([string]$file) {
    if (-not (Test-Path -LiteralPath $file)) { return New-Map }
    $text = [IO.File]::ReadAllText($file)
    if (-not $text.Trim()) { return New-Map }
    $read = ConvertFrom-Json -InputObject $text -AsHashtable -DateKind String -NoEnumerate
    if ($null -eq $read) { return New-Map }
    if (-not (Test-Map $read)) { throw "$file is not a JSON object. Repair it first." }
    , $read
}
# Comments and trailing commas are read, but cannot be written back.
function Test-PlainJson([string]$file) {
    if (-not (Test-Path -LiteralPath $file)) { return $true }
    $text = [IO.File]::ReadAllText($file); if (-not $text.Trim()) { return $true }
    try { [Text.Json.JsonDocument]::Parse($text, [Text.Json.JsonDocumentOptions]@{ MaxDepth = 1000 }).Dispose(); $true } catch { $false }
}
# Writes all files or none: path -> text. A link stays a link, the file it points to is written.
function Save-Files($files) {
    $done = [Collections.Generic.List[object]]::new(); $plan = [Collections.Generic.List[object]]::new()
    try {
        foreach ($path in $files.Keys) {
            New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
            $real = $path; $old = $null
            if (Test-Path -LiteralPath $path) {
                $link = (Get-Item -LiteralPath $path -Force).ResolveLinkTarget($true); if ($link) { $real = $link.FullName }
                if (Test-Path -LiteralPath $real) { $old = [IO.File]::ReadAllBytes($real) }
            }
            $plan.Add(@{ Path = $real; Old = $old })
            [IO.File]::WriteAllText("$real.tmp", $files[$path], [Text.UTF8Encoding]::new($false))
        }
        foreach ($p in $plan) { Move-Item -LiteralPath "$($p.Path).tmp" -Destination $p.Path -Force; $done.Add($p) }
    } catch {
        $why = $_.Exception.Message
        foreach ($p in $done) { if ($null -eq $p.Old) { Remove-Item -LiteralPath $p.Path -Force } else { [IO.File]::WriteAllBytes($p.Path, $p.Old) } }
        foreach ($p in $plan) { Remove-Item -LiteralPath "$($p.Path).tmp" -Force -ErrorAction SilentlyContinue }
        throw "a file could not be written, so nothing was changed: $why"
    }
}
function Get-JsonText($value) { ConvertTo-Json -InputObject $value -Depth 100 -WarningAction Stop }   # deeper would be cut: stop instead

# What a unit offers for one file, as id -> value.
function Get-Entries($fragment, [string]$unit) {
    $e = New-Map
    foreach ($key in Get-Keys $fragment) {
        $v = $fragment[$key]
        if ($key -eq 'hooks') { foreach ($event in Get-Keys $v) { $e["hooks:$event"] = @($v[$event]) } }
        elseif ($key -eq 'permissions') {
            foreach ($list in Get-Keys $v) {
                if ($list -cnotin 'ask', 'deny') { throw "'$unit' offers permissions.${list}: only rules for ask and deny can be offered." }
                foreach ($rule in @($v[$list])) { $e["list:$list/$rule"] = $true }
            }
        } elseif ($mapKeys -ccontains $key -and (Test-Map $v)) { foreach ($sub in Get-Keys $v) { $e["map:$key/$sub"] = $v[$sub] } }
        else { $e["key:$key"] = $v }
    }
    , $e
}
function Split-Id([string]$id) {
    $kind, $rest = $id -split ':', 2
    $a, $b = if ($kind -in 'map', 'list') { $rest -split '/', 2 } else { $rest, '' }
    [pscustomobject]@{ Kind = $kind; A = $a; B = $b; Name = switch ($kind) { 'map' { "$a.$b" } 'list' { "permissions.$a $b" } 'hooks' { "hooks.$a" } default { $a } } }
}

# One settings file with the changes so far. Nothing is written before every unit has passed.
function New-AgentFile([string]$Path, [string]$Label) {
    [pscustomobject]@{ Path = $Path; Label = $Label; Json = (Read-JsonFile $Path); Existed = (Test-Path -LiteralPath $Path); Plain = (Test-PlainJson $Path)
        Changes = [Collections.Generic.List[string]]::new(); Rules = [Collections.Generic.List[string]]::new(); Notes = [Collections.Generic.List[string]]::new()
        Removed = [Collections.Generic.List[string]]::new(); Replaced = $false; Unit = $null }
}

# ---- whose is a path: the unit at work, in this clone or where the clone was before ----
# $f.Unit is set for each unit: Files (the scripts it offers), Commands (hooks of the record), HasRecord, Places (this clone, and the
# folder that holds expansions/: the clone or the user's my/).
function Set-Unit($f, [string]$unit, $wanted, $was, [string[]]$places) {
    $names = @(Get-ExpansionNames $unit | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $texts = @(Get-Canon $wanted) + $(if ($was) { Get-Canon $was['entries'] })
    $commands = @(if ($was) { foreach ($k in Get-Keys $was['entries']) { if ($k -like 'hooks:*') { foreach ($g in @($was['entries'][$k])) { foreach ($h in @($g['hooks'])) { "$($h['command'])" } } } } })
    $f.Unit = @{ Name = $unit; Places = $places; HasRecord = [bool]$was; Commands = $commands
        Pattern = [regex]"(?i)((?:[A-Z]:|/)/[^`":]*)/(expansions/(?:$names)|scripts/lib)/([^`"/\s\\]+)"
        Files = @($texts | ForEach-Object { [regex]::Matches($_, "/(?:expansions/(?:$names)|scripts/lib)/([^`"/\s\\]+)") } | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique) }
}
function Test-OurPlace($u, $m) {
    $place = $m.Groups[1].Value; $file = $m.Groups[3].Value
    if ($u.Places -contains $place) { return $true }
    if ($u.Files -notcontains $file) { return $false }
    if (-not (Test-Path -LiteralPath "$place/$($m.Groups[2].Value)/$file")) { return $true }   # the clone was moved, or the expansion renamed
    # another clone that is still there: without a record it is the one that switched the unit on; with one, the user chose it
    -not $u.HasRecord -and (Test-Path -LiteralPath "$place/scripts/expansion.ps1")
}
function Test-Ours($f, $hook) {
    if (-not (Test-Map $hook) -or $hook['command'] -isnot [string]) { return $false }
    if ($f.Unit.Commands -ccontains $hook['command']) { return $true }
    foreach ($m in $f.Unit.Pattern.Matches($hook['command'].Replace('\', '/'))) { if ($m.Groups[2].Value -ne 'scripts/lib' -and (Test-OurPlace $f.Unit $m)) { return $true } }
    $false
}
# The content without the place of the playbook: the same for an entry written for another place of it.
function Get-Placeless($f, $v) {
    $u = $f.Unit
    $u.Pattern.Replace((Get-Canon $v).Replace('\\', '/'), [Text.RegularExpressions.MatchEvaluator]{ param($m) if (Test-OurPlace $u $m) { "<PLAYBOOK>/$(if ($m.Groups[2].Value -eq 'scripts/lib') { 'lib' })/$($m.Groups[3].Value)" } else { $m.Value } })
}
function Test-Dead($f, $v) {
    foreach ($m in $f.Unit.Pattern.Matches((Get-Canon $v).Replace('\\', '/'))) { if (-not (Test-Path -LiteralPath $m.Value)) { return $true } }
    $false
}
function Test-Same($a, $b) { (Get-Canon $a) -ceq (Get-Canon $b) }
function Test-SamePlaceless($f, $a, $b) { (Get-Placeless $f $a) -ceq (Get-Placeless $f $b) }

# ---- hooks ----
function Get-Groups($f, [string]$event) {
    $v = $f.Json['hooks'][$event]
    if ($null -eq $v) { return , @() }
    if ($v -is [string] -or (Test-Map $v) -or $v -isnot [Collections.IEnumerable]) { throw "'hooks.$event' in $($f.Path) is not a list. Repair it first." }
    , @($v)
}
function Get-Hooks($group) { if (Test-Map $group) { @($group['hooks']) } }
function Get-OurGroups($f, [string]$event) {
    $out = [Collections.Generic.List[object]]::new()
    foreach ($g in (Get-Groups $f $event)) {
        $mine = @(Get-Hooks $g | Where-Object { Test-Ours $f $_ })
        if (-not $mine.Count) { continue }
        $copy = New-Map; foreach ($k in Get-Keys $g) { if ($k -eq 'hooks') { $copy[$k] = $mine } else { $copy[$k] = $g[$k] } }
        $out.Add($copy)
    }
    , $out.ToArray()
}
# Takes the unit's hooks of an event out and puts $new in their place; the user's own command in a shared group stays.
function Set-OurGroups($f, [string]$event, [object[]]$new) {
    $keep = [Collections.Generic.List[object]]::new(); $at = -1; $removed = 0
    foreach ($g in (Get-Groups $f $event)) {
        $all = @(Get-Hooks $g); $theirs = @($all | Where-Object { -not (Test-Ours $f $_) })
        $n = $all.Count - $theirs.Count
        if (-not $n) { $keep.Add($g); continue }
        $removed += $n
        if ($theirs.Count) { $g['hooks'] = $theirs; $keep.Add($g) }
        if ($at -lt 0) { $at = $keep.Count }
    }
    if ($at -lt 0) { $at = $keep.Count }
    if ($new.Count) { $keep.InsertRange($at, $new) }
    if ($keep.Count) { $f.Json['hooks'][$event] = $keep.ToArray() } else { $f.Json['hooks'].Remove($event); if (-not (Get-Keys $f.Json['hooks']).Count) { $f.Json.Remove('hooks') } }
    $removed
}

# ---- one entry: what is there now (Has, Value), write it, take it out ----
function Get-Rules($f, [string]$list) {
    $p = $f.Json['permissions']
    if ($null -eq $p) { return , @() }
    if (-not (Test-Map $p)) { throw "'permissions' in $($f.Path) is not in the form the agent reads. Repair it first." }
    $v = $p[$list]
    if ($null -eq $v) { return , @() }
    if ($v -is [string] -or (Test-Map $v) -or $v -isnot [Collections.IEnumerable]) { throw "'permissions.$list' in $($f.Path) is not a list. Repair it first." }
    , @($v)
}
function Get-Now($f, $id) {
    $s = $f.Json; $has = $false; $value = $null
    switch ($id.Kind) {
        'key' { if ($s.Contains($id.A)) { $has = $true; $value = $s[$id.A] } }
        'map' {
            if (-not $s.Contains($id.A) -or $null -eq $s[$id.A]) { }
            elseif (-not (Test-Map $s[$id.A])) { throw "'$($id.A)' in $($f.Path) is not in the form the agent reads. Repair it first." }
            elseif ($s[$id.A].Contains($id.B)) { $has = $true; $value = $s[$id.A][$id.B] }
        }
        'list' { $has = (Get-Rules $f $id.A) -ccontains $id.B; $value = $true }
        'hooks' {
            if (-not $s.Contains('hooks') -or $null -eq $s['hooks']) { }
            elseif (-not (Test-Map $s['hooks'])) { throw "'hooks' in $($f.Path) is not in the form the agent reads (a map of events). Repair it first." }
            elseif ($s['hooks'].Contains($id.A)) { $value = Get-OurGroups $f $id.A; $has = $value.Count -gt 0 }
        }
    }
    [pscustomobject]@{ Has = $has; Value = $value }
}
function Set-Entry($f, $id, $value, $made) {
    $s = $f.Json
    switch ($id.Kind) {
        'key' { $s[$id.A] = $value }
        'map' { if ($null -eq $s[$id.A]) { $s[$id.A] = New-Map; $made.Add($id.A) }; $s[$id.A][$id.B] = $value }
        'list' {
            if ($null -eq $s['permissions']) { $s['permissions'] = New-Map; $made.Add('permissions') }
            if ($null -eq $s['permissions'][$id.A]) { $made.Add($id.A) }
            $s['permissions'][$id.A] = (Get-Rules $f $id.A) + $id.B
        }
        'hooks' { if ($null -eq $s['hooks']) { $s['hooks'] = New-Map }; $null = Set-OurGroups $f $id.A @($value) }
    }
}
# A list or map goes with its last entry when the playbook made it; one the user had stays, also when it is empty.
function Remove-Entry($f, $id, $made, [bool]$always) {
    $s = $f.Json
    switch ($id.Kind) {
        'key' { $s.Remove($id.A) }
        'map' { $s[$id.A].Remove($id.B); if (-not (Get-Keys $s[$id.A]).Count -and ($always -or $made -ccontains $id.A)) { $s.Remove($id.A) } }
        'list' {
            $left = @((Get-Rules $f $id.A) | Where-Object { $_ -cne $id.B })
            if ($left.Count -or $made -cnotcontains $id.A) { $s['permissions'][$id.A] = $left } else { $s['permissions'].Remove($id.A) }
            if (-not (Get-Keys $s['permissions']).Count -and $made -ccontains 'permissions') { $s.Remove('permissions') }
        }
    }
}

# Brings one file to what a unit wants. $mode: enable (the user asked for it), sync (an install or update), disable.
# $was is the record of this unit and file or $null, $on whether the unit was switched on before this run, $legacy whether it has
# no record for any file, $others what the
# records of the other units hold for this file, $made the list that belongs to the file. Returns the new record, $null when there is nothing to remember.
function Merge-Unit($f, [string]$unit, $wanted, $was, [string]$mode, [bool]$on, [bool]$legacy, [bool]$force, $others, $made, [string[]]$places) {
    Set-Unit $f $unit $wanted $was $places
    $old = if ($was) { $was['entries'] } else { New-Map }
    $seen = [Collections.Generic.List[string]]::new()
    if ($was) { foreach ($x in @($was['seen'])) { if ($x) { $seen.Add($x) } } }

    if ($mode -eq 'disable') {
        if (Test-Map $f.Json['hooks']) {
            foreach ($event in Get-Keys $f.Json['hooks']) {   # also those the user tuned: they run this expansion's script
                if ($f.Json['hooks'][$event] -isnot [Collections.IList]) { continue }   # nothing of ours in there
                if (-not @((Get-Now $f (Split-Id "hooks:$event")).Value).Where({ $_ }).Count) { continue }
                $f.Changes.Add("remove $(Set-OurGroups $f $event @()) hook(s) from $event")
            }
        }
        if ($unit -eq 'core' -and -not $was) { $f.Notes.Add('  There is no record of adding these settings, so they count as yours and stay (docs/UNINSTALL.md, step 5)'); return $null }
        $gone = if ($was) { $old } elseif ($on) { $wanted } else { New-Map }
        foreach ($key in Get-Keys $gone) {
            $id = Split-Id $key; if ($id.Kind -eq 'hooks' -or ($id.Kind -eq 'list' -and -not $was)) { continue }
            $now = Get-Now $f $id
            if (-not $now.Has) { continue }
            if ($id.Kind -eq 'list') { Remove-Entry $f $id $made $false; $f.Rules.Add("- $($id.Name)") }
            elseif ($id.A -like 'agent-playbook-*' -or (Test-SamePlaceless $f $now.Value $gone[$key])) { Remove-Entry $f $id $made (-not $was); $f.Changes.Add("remove $($id.Name)"); $f.Removed.Add($key) }
            else { $f.Notes.Add("  kept $($id.Name) (it differs from the expansion's value, so it is yours)") }
        }
        return $null
    }

    # A settings file that is gone, or has none of the rules any more, was reset: that is no wish to live without them.
    if (-not $f.Existed) { $old = New-Map; $seen.Clear() }
    elseif ($unit -eq 'core' -and $was) {
        $rules = @(@(Get-Keys $old) + @($seen) | Where-Object { $_ -like 'list:*' })
        if ($rules.Count -and -not ($rules | Where-Object { (Get-Now $f (Split-Id $_)).Has } | Select-Object -First 1)) {
            $old = New-Map; $seen.Clear()
            $f.Notes.Add('  None of the offered rules was left, so they are back. To live without them: scripts/expansion.ps1 disable core')
        }
    }
    $rec = New-Map; $mine = [Collections.Generic.List[string]]::new()   # $mine: the user's, the new `seen`

    foreach ($key in Get-Keys $wanted) {
        $id = Split-Id $key; $want = $wanted[$key]; $now = Get-Now $f $id; $wrote = $old.Contains($key)
        if (-not $now.Has) {
            # refused outright is stricter than asked about
            if ($id.Kind -eq 'list' -and $id.A -eq 'ask' -and (Get-Rules $f 'deny') -ccontains $id.B) { continue }
            # without a record nobody knows whether the user took it out or it is new: say so, do not start it
            if ($mode -eq 'sync' -and ($wrote -or $seen -ccontains $key -or ($legacy -and $unit -ne 'core' -and $f.Existed))) {
                if ($wrote) { $rec[$key] = $old[$key] } else { $mine.Add($key) }
                $f.Notes.Add("  left out: $($id.Name) in $($f.Label). You took it out$(if (-not $wrote) { ', or it is new' }); scripts/expansion.ps1 enable $unit adds it")
                continue
            }
            Set-Entry $f $id $want $made; $rec[$key] = $want
            if ($id.Kind -eq 'list') { $f.Rules.Add("+ $($id.Name)") } else { $f.Changes.Add("$(if ($id.Kind -eq 'hooks') { "add hook $($id.A)" } else { "set $($id.Name)" })") }
            continue
        }
        if (Test-Same $now.Value $want) {
            if ($wrote -or $id.Kind -eq 'hooks' -or ($on -and -not $was -and $unit -ne 'core' -and $id.Kind -ne 'list')) { $rec[$key] = $want } else { $mine.Add($key) }
            continue
        }
        $what = if ($id.Kind -eq 'hooks') { "hook $($id.A)" } else { $id.Name }
        if (($wrote -and (Test-Same $now.Value $old[$key])) -or (Test-SamePlaceless $f $now.Value $want)) { Set-Entry $f $id $want $made; $rec[$key] = $want; $f.Changes.Add("update $what"); continue }
        if ($force -and $mode -eq 'enable') { Set-Entry $f $id $want $made; $rec[$key] = $want; $f.Changes.Add("replace $what"); $f.Replaced = $true; continue }
        if ($mode -eq 'enable' -and $unit -ne 'core') {
            throw "$($f.Path) already has a different '$($id.Name)'$(if ($id.Kind -eq 'hooks') { ' entry of this expansion' }). Rerun with -Force to replace it (a .bak is kept)."
        }
        if ($wrote) { $rec[$key] = $old[$key] }
        if ($others | Where-Object { $_.Contains($key) -and (Test-Same $_[$key] $now.Value) }) { continue }   # another unit's, with the user's -Force
        $f.Notes.Add("  stays: $($id.Name) in $($f.Label) differs from what $unit offers$(if (Test-Dead $f $now.Value) { ' and runs a script that is not there any more' }); scripts/expansion.ps1 enable $unit -Force replaces it")
    }
    foreach ($key in Get-Keys $old) {
        if ($wanted.Contains($key)) { continue }
        $id = Split-Id $key; $now = Get-Now $f $id   # no longer offered
        if (-not $now.Has) { continue }
        if ($id.Kind -eq 'list') { $rec[$key] = $old[$key]; continue }
        if (-not (Test-Same $now.Value $old[$key])) { $f.Notes.Add("  stays: $($id.Name) in $($f.Label) is no longer part of $unit, and you changed it: it is yours now"); continue }
        if ($id.Kind -eq 'hooks') { $null = Set-OurGroups $f $id.A @(); $f.Changes.Add("remove hook $($id.A)") } else { Remove-Entry $f $id $made $false; $f.Changes.Add("remove $($id.Name)") }
    }
    $new = New-Map; $new['entries'] = $rec; $new['seen'] = @($mine); , $new
}
