# Merges what the playbook offers into the settings files of the agents, and remembers what it wrote.
# Dot-source it after lib\config.ps1; expansion.ps1 is the only caller.
#
# A unit is an expansion, or `core`: the settings of examples/settings.snippet.json. What a unit offers for one file
# is cut into entries, each with an id:
#   key:statusLine          a top-level key as a whole
#   map:env/NAME            one entry of a map (env, enabledPlugins, extraKnownMarketplaces)
#   list:ask/Bash(x *)      one rule of permissions.ask or permissions.deny
#   hooks:Stop              the unit's own hook groups of one event
# The record (<config>\.deployed\playbook\settings.json) keeps, per unit and file, the entries the playbook put there with the
# value it wrote. So there are three values to compare: written last time, there now, wanted now.
#   there now = written last time   the playbook's: an update renews it, disable removes it. The same when it differs from the
#                                   offer only in where the clone is: the clone was moved, or the expansion renamed
#   anything else                   the user's: it stays; enable stops and names it, -Force replaces it
# An entry that was there before the playbook is the user's even when it is the same.
# A unit that was switched on before there were records: what equals the offer counts as written by the playbook.
# Rules of ask and deny are a safeguard: an update adds them and never takes one away, and `allow` cannot be offered.

$mapKeys = @('env', 'enabledPlugins', 'extraKnownMarketplaces')

# The same content gives the same text, whatever the order of the keys.
function Get-Canon($v) {
    if ($v -is [Collections.IDictionary]) { '{' + (@($v.Keys | Sort-Object -CaseSensitive | ForEach-Object { "$(ConvertTo-Json -InputObject "$_"):$(Get-Canon $v[$_])" }) -join ',') + '}' }
    elseif ($v -is [Collections.IEnumerable] -and $v -isnot [string]) { '[' + (@(foreach ($i in $v) { Get-Canon $i }) -join ',') + ']' }
    else { ConvertTo-Json -InputObject $v -Compress }
}
# The same, without the folder the playbook is in: an entry written for another place of the clone is still the unit's.
function Get-Placeless($v, [string]$unit) {
    $names = @(Get-ExpansionNames $unit | ForEach-Object { [regex]::Escape($_) }) -join '|'
    (Get-Canon $v).Replace('\\', '/') -replace "[^`"]*/expansions/(?:$names)/", '<EXPANSION>/' -replace '[^"]*/scripts/lib/', '<PLAYBOOK>/scripts/lib/'
}
# Names of settings differ by case too (git branch -d and -D), so no [ordered]@{} here.
function New-Map { , [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal) }

function Read-JsonFile([string]$file) {
    if (-not (Test-Path -LiteralPath $file)) { return New-Map }
    $read = [IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable -DateKind String
    if ($null -eq $read) { return New-Map }   # an empty file
    if ($read -isnot [Collections.IDictionary]) { throw "$file is not a JSON object. Repair it first." }
    , $read
}
function Write-JsonFile([string]$file, $value) {
    New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
    $tmp = "$file.tmp"
    [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $value -Depth 100), [Text.UTF8Encoding]::new($false))
    $null = [IO.File]::ReadAllText($tmp) | ConvertFrom-Json -AsHashtable   # never leave a broken file
    Move-Item -LiteralPath $tmp -Destination $file -Force
}

# What a unit offers for one file, as id -> value.
function Get-Entries($fragment, [string]$unit) {
    $e = New-Map
    foreach ($key in @($fragment.Keys)) {
        $v = $fragment[$key]
        if ($key -eq 'hooks') { foreach ($event in @($v.Keys)) { $e["hooks:$event"] = @($v[$event]) } }
        elseif ($key -eq 'permissions') {
            foreach ($list in @($v.Keys)) {
                if ($list -cnotin 'ask', 'deny') { throw "'$unit' offers permissions.${list}: only rules for ask and deny can be offered." }
                foreach ($rule in @($v[$list])) { $e["list:$list/$rule"] = $true }
            }
        } elseif ($mapKeys -ccontains $key -and $v -is [Collections.IDictionary]) { foreach ($sub in @($v.Keys)) { $e["map:$key/$sub"] = $v[$sub] } }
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
    [pscustomobject]@{ Path = $Path; Label = $Label; Json = (Read-JsonFile $Path); Changes = [Collections.Generic.List[string]]::new(); Rules = [Collections.Generic.List[string]]::new()
        Notes = [Collections.Generic.List[string]]::new(); Replaced = $false; Ours = '' }
}

# A hook belongs to the unit at work when it runs a script of the unit's folder, in this clone or where the clone was before.
function Test-Ours($f, $hook) { "$($hook.command)".Replace('\', '/') -match $f.Ours }
function Get-OurGroups($f, [string]$event) {
    $out = [Collections.Generic.List[object]]::new()
    foreach ($g in @($f.Json['hooks'][$event])) {
        $mine = @(@($g.hooks) | Where-Object { Test-Ours $f $_ })
        if (-not $mine.Count) { continue }
        $copy = New-Map; foreach ($k in @($g.Keys)) { if ($k -eq 'hooks') { $copy[$k] = $mine } else { $copy[$k] = $g[$k] } }
        $out.Add($copy)
    }
    , $out.ToArray()
}
# Takes the unit's hooks of an event out and puts $new in their place; the user's own command in a shared group stays.
function Set-OurGroups($f, [string]$event, [object[]]$new) {
    $keep = [Collections.Generic.List[object]]::new(); $at = -1; $removed = 0
    foreach ($g in @($f.Json['hooks'][$event])) {
        if ($null -eq $g) { continue }
        $theirs = @(@($g.hooks) | Where-Object { -not (Test-Ours $f $_) })
        $n = @($g.hooks).Count - $theirs.Count
        if (-not $n) { $keep.Add($g); continue }
        $removed += $n
        if ($theirs.Count) { $g['hooks'] = $theirs; $keep.Add($g) }
        if ($at -lt 0) { $at = $keep.Count }
    }
    if ($at -lt 0) { $at = $keep.Count }
    if ($new.Count) { $keep.InsertRange($at, $new) }
    if ($keep.Count) { $f.Json['hooks'][$event] = $keep.ToArray() } else { $f.Json['hooks'].Remove($event); if (-not $f.Json['hooks'].Count) { $f.Json.Remove('hooks') } }
    $removed
}

# What is there now for an entry: Has, and the Value.
function Get-Now($f, $id) {
    $s = $f.Json; $has = $false; $value = $null
    switch ($id.Kind) {
        'key' { if ($s.Contains($id.A)) { $has = $true; $value = $s[$id.A] } }
        'map' {
            if (-not $s.Contains($id.A)) { }
            elseif ($s[$id.A] -isnot [Collections.IDictionary]) { $has = $true; $value = $s[$id.A] }
            elseif ($s[$id.A].Contains($id.B)) { $has = $true; $value = $s[$id.A][$id.B] }
        }
        'list' {
            if ($s.Contains('permissions') -and $s['permissions'] -isnot [Collections.IDictionary]) { throw "'permissions' in $($f.Path) is not in the form the agent reads. Repair it first." }
            if ($s.Contains('permissions') -and $s['permissions'].Contains($id.A)) { $has = @($s['permissions'][$id.A]) -ccontains $id.B; $value = $true }
        }
        'hooks' {
            if (-not $s.Contains('hooks')) { }
            elseif ($s['hooks'] -isnot [Collections.IDictionary]) { throw "'hooks' in $($f.Path) is not in the form the agent reads (a map of events). Repair it first." }
            elseif ($s['hooks'].Contains($id.A)) { $value = Get-OurGroups $f $id.A; $has = $value.Count -gt 0 }
        }
    }
    [pscustomobject]@{ Has = $has; Value = $value }
}
function Set-Entry($f, $id, $value, $made) {
    $s = $f.Json
    switch ($id.Kind) {
        'key' { $s[$id.A] = $value }
        'map' { if (-not $s.Contains($id.A) -or $s[$id.A] -isnot [Collections.IDictionary]) { $s[$id.A] = New-Map }; $s[$id.A][$id.B] = $value }
        'list' {
            if (-not $s.Contains('permissions')) { $s['permissions'] = New-Map; $made.Add('permissions') }
            if (-not $s['permissions'].Contains($id.A)) { $s['permissions'][$id.A] = @(); $made.Add($id.A) }
            $s['permissions'][$id.A] = @($s['permissions'][$id.A]) + $id.B
        }
        'hooks' { if (-not $s.Contains('hooks')) { $s['hooks'] = New-Map }; $null = Set-OurGroups $f $id.A @($value) }
    }
}
function Remove-Entry($f, $id, $made) {
    $s = $f.Json
    switch ($id.Kind) {
        'key' { $s.Remove($id.A) }
        'map' { $s[$id.A].Remove($id.B); if (-not $s[$id.A].Count) { $s.Remove($id.A) } }
        'list' {
            $left = @($s['permissions'][$id.A] | Where-Object { $_ -cne $id.B })
            # a list the playbook made goes with its last rule; one the user had stays, also when it is empty
            if ($left.Count -or $made -cnotcontains $id.A) { $s['permissions'][$id.A] = $left } else { $s['permissions'].Remove($id.A) }
            if (-not $s['permissions'].Count -and $made -ccontains 'permissions') { $s.Remove('permissions') }
        }
    }
}

# Brings one file to what a unit wants. $mode: enable (the user asked for it), sync (an install or update), disable.
# $was is the record of this unit and file or $null, $on whether the unit was switched on before this run.
# Returns the new record, $null when there is nothing to remember.
function Merge-Unit($f, [string]$unit, $wanted, $was, [string]$mode, [bool]$on, [bool]$force) {
    $f.Ours = "/expansions/($(@(Get-ExpansionNames $unit | ForEach-Object { [regex]::Escape($_) }) -join '|'))/"
    $old = if ($was) { $was['entries'] } else { New-Map }
    $made = [Collections.Generic.List[string]]::new(); if ($was) { @($was['made']) | Where-Object { $_ } | ForEach-Object { $made.Add($_) } }
    $rec = New-Map

    if ($mode -eq 'disable') {
        if ($f.Json['hooks'] -is [Collections.IDictionary]) {
            foreach ($event in @($f.Json['hooks'].Keys)) {   # also those the user tuned: they run this expansion's script
                $n = Set-OurGroups $f $event @()
                if ($n) { $f.Changes.Add("remove $n hook(s) from $event") }
            }
        }
        $gone = if ($was) { $old } else { $wanted }
        foreach ($key in @($gone.Keys)) {
            $id = Split-Id $key; if ($id.Kind -eq 'hooks') { continue }
            $now = Get-Now $f $id
            if (-not $now.Has) { continue }
            if ($id.Kind -eq 'list') { Remove-Entry $f $id $made; $f.Rules.Add("- $($id.Name)") }
            elseif ($id.A -like 'agent-playbook-*' -or (Get-Placeless $now.Value $unit) -ceq (Get-Placeless $gone[$key] $unit)) { Remove-Entry $f $id $made; $f.Changes.Add("remove $($id.Name)") }
            else { $f.Notes.Add("  kept $($id.Name) (it differs from the expansion's value, so it is yours)") }
        }
        return $null
    }

    foreach ($key in @($wanted.Keys)) {
        $id = Split-Id $key; $want = $wanted[$key]; $now = Get-Now $f $id
        if (-not $now.Has) {
            if ($mode -eq 'sync' -and $old.Contains($key)) {
                $rec[$key] = $old[$key]
                $f.Notes.Add("  left out: $($id.Name). You took it out of $($f.Label); scripts/expansion.ps1 enable $unit brings it back")
                continue
            }
            # refused outright is stricter than asked about
            if ($id.Kind -eq 'list' -and $id.A -eq 'ask' -and $f.Json['permissions'] -is [Collections.IDictionary] -and @($f.Json['permissions']['deny']) -ccontains $id.B) { continue }
            Set-Entry $f $id $want $made; $rec[$key] = $want
            if ($id.Kind -eq 'list') { $f.Rules.Add("+ $($id.Name)") } else { $f.Changes.Add("$(if ($id.Kind -eq 'hooks') { "add hook $($id.A)" } else { "set $($id.Name)" })") }
            continue
        }
        if ((Get-Canon $now.Value) -ceq (Get-Canon $want)) {
            if ($old.Contains($key) -or $id.Kind -eq 'hooks' -or ($on -and -not $was)) { $rec[$key] = $want }   # else it was the user's before
            continue
        }
        $what = if ($id.Kind -eq 'hooks') { "hook $($id.A)" } else { $id.Name }
        if (($old.Contains($key) -and (Get-Canon $now.Value) -ceq (Get-Canon $old[$key])) -or (Get-Placeless $now.Value $unit) -ceq (Get-Placeless $want $unit)) { Set-Entry $f $id $want $made; $rec[$key] = $want; $f.Changes.Add("update $what"); continue }
        if ($force -and $mode -eq 'enable') { Set-Entry $f $id $want $made; $rec[$key] = $want; $f.Changes.Add("replace $what"); $f.Replaced = $true; continue }
        if ($mode -eq 'enable' -and $unit -ne 'core') {
            throw "$($f.Path) already has a different '$($id.Name)'$(if ($id.Kind -eq 'hooks') { ' entry of this expansion' }). Rerun with -Force to replace it (a .bak is kept)."
        }
        if ($old.Contains($key)) { $rec[$key] = $old[$key] }
        $f.Notes.Add("  stays: $($id.Name) in $($f.Label) differs from what $unit offers; scripts/expansion.ps1 enable $unit -Force replaces it")
    }
    foreach ($key in @($old.Keys)) {
        if ($wanted.Contains($key)) { continue }
        $id = Split-Id $key; $now = Get-Now $f $id   # no longer offered
        if (-not $now.Has) { continue }
        if ($id.Kind -eq 'list') { $rec[$key] = $old[$key]; continue }
        if ((Get-Canon $now.Value) -cne (Get-Canon $old[$key])) { $f.Notes.Add("  stays: $($id.Name) in $($f.Label) is no longer part of $unit, and you changed it: it is yours now"); continue }
        if ($id.Kind -eq 'hooks') { $null = Set-OurGroups $f $id.A @(); $f.Changes.Add("remove hook $($id.A)") } else { Remove-Entry $f $id $made; $f.Changes.Add("remove $($id.Name)") }
    }
    $new = New-Map; $new['entries'] = $rec; $new['made'] = @($made); , $new
}
