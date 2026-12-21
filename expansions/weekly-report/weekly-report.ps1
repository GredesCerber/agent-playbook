# Weekly report on the agent work folder and the projects around it. Report-only unless -Apply.
# No AI involved: a plain PowerShell script, safe to run from Task Scheduler (see register.ps1).
#   pwsh -File weekly-report.ps1            # write a report, change nothing
#   pwsh -File weekly-report.ps1 -Apply     # also move old drafts to the trash folder, purge old trash
#
# Old = the newest file inside was created or changed more than N days ago (the later of
# CreationTime and LastWriteTime, so freshly downloaded or unzipped files count as new).
# With -Apply, these are MOVED (never deleted) to <WorkRoot>\_trash\<date>\:
#   <project>\artifacts\*, <project>\tmp\*, <project>\logs\*   older than -Days      (default 14)
#   misc\<date>-<topic>\                                        older than -MiscDays  (default 30)
# Trash folders older than -TrashDays are then purged (the only place anything is deleted).
# Never touched, only reported: anything with a .git inside at any depth, anything holding a
# .keep file, links and junctions, anything outside the work folder.
# Also reported, read-only: free disk space, big Rust target and node_modules folders, projects from
# my/projects.md with no remote, unpushed or uncommitted work and Codex instruction size, and this
# month's GitHub Actions minutes (only when gh is installed and signed in).
# Output: <WorkRoot>\_report\report-<date>.md and latest.md (the last 12 reports are kept).
param(
    [string]$WorkRoot,
    [int]$Days = 14,
    [int]$MiscDays = 30,
    [int]$TrashDays = 14,
    [string]$ConfigDir,
    [string]$TargetHome = $HOME,
    [int]$BuildMB = 500,
    [switch]$NoGitHub,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\scripts\lib\config.ps1')

# The config folder is optional: without it the defaults apply and the Projects section is skipped.
$cfg = $null
try { $cfg = Resolve-ConfigDir $ConfigDir $TargetHome } catch { if ($ConfigDir) { throw } }

# Work folder: -WorkRoot, else the "Work folder" line of my/setup.md (path in backticks), else C:\dev\work.
if (-not $WorkRoot -and $cfg) {
    $setup = Join-Path $cfg 'my\setup.md'
    if (Test-Path $setup) {
        $line = Get-Content $setup | Where-Object { $_ -match 'Work folder' -and $_ -match '`([^`<>]+)`' } | Select-Object -First 1
        if ($line -and $line -match '`([^`<>]+)`') { $WorkRoot = $Matches[1].Trim() }
    }
}
if (-not $WorkRoot) { $WorkRoot = 'C:\dev\work' }
if (-not (Test-Path -LiteralPath $WorkRoot -PathType Container)) { Write-Error "Work folder not found: $WorkRoot (pass -WorkRoot, or set the Work folder line in my/setup.md)"; exit 1 }
$root = (Get-FullPath (Resolve-Path -LiteralPath $WorkRoot).Path)

$now = Get-Date
$stamp = $now.ToString('yyyy-MM-dd')
$trash = Join-Path $root '_trash'
$reportDir = Join-Path $root '_report'
$skipDirs = '_report', '_trash'
$disposable = 'artifacts', 'tmp', 'logs'
$L = [Collections.Generic.List[string]]::new()
$moved = 0L; $wouldMove = 0L; $purged = 0L

function Test-Link($e) { [bool]($e.Attributes -band [IO.FileAttributes]::ReparsePoint) }
function MB([long]$b) { [math]::Round($b / 1MB) }
function Section([string]$title, [scriptblock]$body) {
    $L.Add(''); $L.Add("## $title")
    try { & $body } catch { $L.Add("- check failed: $($_.Exception.Message)") }
}

# Walks an item without following links: newest time, size, and whether it holds .git or .keep.
function Get-Info($item) {
    $r = [pscustomobject]@{ Newest = [datetime]::MinValue; Size = 0L; HasGit = $false; HasKeep = $false }
    $touch = { param($e) $t = if ($e.CreationTime -gt $e.LastWriteTime) { $e.CreationTime } else { $e.LastWriteTime }; if ($t -gt $r.Newest) { $r.Newest = $t } }
    & $touch $item
    if ($item -is [IO.FileInfo]) { $r.Size = $item.Length; return $r }
    $stack = [Collections.Stack]::new(); $stack.Push($item)
    while ($stack.Count) {
        $cur = $stack.Pop()
        # A folder that cannot be read (path too long, access denied) might hide a .git:
        # protect the whole item so it is never moved.
        try { $entries = @($cur.EnumerateFileSystemInfos()) } catch { $r.HasKeep = $true; continue }
        foreach ($e in $entries) {
            if ($e.Name -eq '.git') { $r.HasGit = $true }
            if ($e.Name -eq '.keep') { $r.HasKeep = $true }
            & $touch $e
            if ($e -is [IO.FileInfo]) { $r.Size += $e.Length }
            elseif (-not (Test-Link $e)) { $stack.Push($e) }
        }
    }
    $r
}

# Size of a folder tree, links not followed.
function Get-TreeSize([string]$path) {
    $size = 0L; $stack = [Collections.Stack]::new(); $stack.Push([IO.DirectoryInfo]::new($path))
    while ($stack.Count) {
        $cur = $stack.Pop()
        try { $entries = @($cur.EnumerateFileSystemInfos()) } catch { continue }
        foreach ($e in $entries) {
            if ($e -is [IO.FileInfo]) { $size += $e.Length } elseif (-not (Test-Link $e)) { $stack.Push($e) }
        }
    }
    $size
}

function Invoke-Git([string]$dir, [string[]]$GitArgs) { $o = & git -C $dir @GitArgs 2>$null; if ($LASTEXITCODE) { $null } else { $o } }
function Get-GitState([string]$dir) {
    $branch = Invoke-Git $dir @('branch', '--show-current')
    $dirty = @(Invoke-Git $dir @('status', '--porcelain')).Count
    $remote = Invoke-Git $dir @('remote')
    $ahead = if ($remote) { Invoke-Git $dir @('rev-list', '--count', 'HEAD', '--not', '--remotes') } else { $null }
    "branch $branch, $dirty uncommitted, " + $(if (-not $remote) { 'NO REMOTE' } elseif ($null -ne $ahead) { "$ahead unpushed" } else { 'unknown' })
}

# Moves an old item to the trash (or reports that it would). Never deletes.
function Retire($e, [string]$label, $info) {
    $full = Get-FullPath $e.FullName
    if (-not (Test-Inside $full $root)) { return }
    $text = "$label ($(MB $info.Size) MB, last change $($info.Newest.ToString('yyyy-MM-dd')))"
    if ($Apply) {
        $dest = Join-Path (Join-Path $trash $stamp) $full.Substring($root.Length + 1)
        # a second run on the same day can meet the same path in today's trash: add a suffix
        $n = 1; $base = $dest
        while (Test-Path -LiteralPath $dest) { $dest = "$base~$n"; $n++ }
        New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
        Move-Item -LiteralPath $full -Destination $dest
        $script:moved += $info.Size
        $script:work.Add("- moved to trash: $text")
    } else {
        $script:wouldMove += $info.Size
        $script:work.Add("- would move to trash: $text")
    }
}

# Items in one disposable folder: protected ones are skipped, old ones retired.
function Sweep($dir, [string]$prefix, [int]$maxDays) {
    foreach ($e in Get-ChildItem -LiteralPath $dir.FullName -Force) {
        if ((Test-Link $e) -or $e.Name -eq '.keep') { continue }
        $info = Get-Info $e
        if ($info.HasGit) { $script:work.Add("- kept $prefix$($e.Name): contains .git ($(Get-GitState $e.FullName))"); continue }
        if ($info.HasKeep) { continue }
        if ($info.Newest -lt $now.AddDays(-$maxDays)) { Retire $e "$prefix$($e.Name)" $info }
    }
}

# Rust target (with CACHEDIR.TAG) and top-level node_modules folders over the limit below a base folder.
function Find-BuildDirs([string]$base, [long]$limit) {
    $stack = [Collections.Stack]::new(); $stack.Push([IO.DirectoryInfo]::new($base))
    while ($stack.Count) {
        $cur = $stack.Pop()
        try { $subs = @($cur.EnumerateDirectories()) } catch { continue }
        foreach ($d in $subs) {
            if ((Test-Link $d) -or $d.Name -eq '.git') { continue }
            if ($d.Name -eq 'node_modules' -or ($d.Name -eq 'target' -and (Test-Path -LiteralPath (Join-Path $d.FullName 'CACHEDIR.TAG')))) {
                $s = Get-TreeSize $d.FullName
                if ($s -gt $limit) { [pscustomobject]@{ Path = $d.FullName; Size = $s } }
            } else { $stack.Push($d) }
        }
    }
}

$L.Add("# Weekly report $($now.ToString('yyyy-MM-dd HH:mm'))")
$L.Add("Work folder: $root. Mode: $(if ($Apply) { 'APPLY (old items go to _trash)' } else { 'report only' }). Drafts older than $Days d, misc older than $MiscDays d, trash purged after $TrashDays d.")

# --- Work folder ---------------------------------------------------------------------------------
Section 'Work folder' {
    $script:work = [Collections.Generic.List[string]]::new()
    foreach ($proj in Get-ChildItem -LiteralPath $root -Directory -Force | Where-Object { $_.Name -notin $skipDirs }) {
        $before = $script:work.Count
        $script:work.Add("### $($proj.Name)")
        $head = $script:work.Count
        if (Test-Link $proj) { $script:work.Add('- link, skipped') }
        elseif (Test-Path -LiteralPath (Join-Path $proj.FullName '.keep')) { $script:work.Add('- has .keep, skipped') }
        elseif ($proj.Name -eq 'misc') { Sweep $proj 'misc\' $MiscDays }
        else {
            foreach ($sub in Get-ChildItem -LiteralPath $proj.FullName -Directory -Force) {
                if (Test-Link $sub) { $script:work.Add("- $($sub.Name): link, skipped"); continue }
                if (Test-Path -LiteralPath (Join-Path $sub.FullName '.git')) { $script:work.Add("- $($sub.Name): git ($(Get-GitState $sub.FullName)) - kept"); continue }
                if (Test-Path -LiteralPath (Join-Path $sub.FullName '.keep')) { $script:work.Add("- $($sub.Name): has .keep, skipped"); continue }
                if ($sub.Name -eq 'worktrees') {
                    foreach ($w in Get-ChildItem -LiteralPath $sub.FullName -Directory -Force) {
                        $age = [int]($now - (Get-Info $w).Newest).TotalDays
                        $script:work.Add("- worktree $($w.Name): $(Get-GitState $w.FullName), untouched $age d - kept, review by hand")
                    }
                    continue
                }
                if ($disposable -contains $sub.Name.ToLower()) { Sweep $sub "$($sub.Name)\" $Days; continue }
                $info = Get-Info $sub
                $script:work.Add("- $($sub.Name): untouched $([int]($now - $info.Newest).TotalDays) d, $(MB $info.Size) MB - not a disposable folder, kept")
            }
        }
        if ($script:work.Count -eq $head) { $script:work.RemoveAt($before) }   # nothing to say about this project
    }
    # Purge trash older than -TrashDays: the only deletion, and only inside <WorkRoot>\_trash.
    if (Test-Path -LiteralPath $trash) {
        foreach ($t in Get-ChildItem -LiteralPath $trash -Directory -Force) {
            $d = [datetime]::MinValue
            if (-not [datetime]::TryParseExact($t.Name, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$d)) { continue }
            if ($d -ge $now.AddDays(-$TrashDays) -or (Test-Link $t)) { continue }
            $size = (Get-Info $t).Size
            if ($Apply) {
                [IO.Directory]::Delete($t.FullName, $true)   # does not follow links inside
                $script:purged += $size; $script:work.Add("- purged trash $($t.Name) ($(MB $size) MB)")
            } else { $script:work.Add("- would purge trash $($t.Name) ($(MB $size) MB)") }
        }
    }
    if (-not $script:work.Count) { $script:work.Add('- nothing to report') }
    foreach ($w in $script:work) { $L.Add($w) }
}

# --- Disk and build folders ----------------------------------------------------------------------
Section 'Disk and build folders' {
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))
    $L.Add(("- {0} {1:N0} GB free of {2:N0} GB" -f $drive.Name, ($drive.TotalFreeSpace / 1GB), ($drive.TotalSize / 1GB)))
    $codexDocs = Join-Path $TargetHome 'Documents\Codex'
    $big = foreach ($base in @($root, $codexDocs)) {
        if (Test-Path -LiteralPath $base -PathType Container) { Find-BuildDirs $base ($BuildMB * 1MB) }
    }
    if ($big) {
        $L.Add("- build folders over $BuildMB MB: $(@($big).Count), $(MB (($big | Measure-Object Size -Sum).Sum)) MB in all (they rebuild on demand, so they are safe to delete by hand):")
        foreach ($b in ($big | Sort-Object Size -Descending | Select-Object -First 15)) { $L.Add("  - $($b.Path): $(MB $b.Size) MB") }
    } else { $L.Add("- no Rust target or node_modules folders over $BuildMB MB in the work folder or Documents\Codex") }
}

# --- Projects ------------------------------------------------------------------------------------
$mapFile = if ($cfg) { Join-Path $cfg 'my\projects.md' } else { $null }
if ($mapFile -and (Test-Path -LiteralPath $mapFile)) {
    Section 'Projects (my/projects.md)' {
        $limit = 32KB
        $toml = Join-Path $TargetHome '.codex\config.toml'
        if ((Test-Path $toml) -and ((Get-Content $toml -Raw) -match '(?m)^\s*project_doc_max_bytes\s*=\s*(\d+)')) { $limit = [int]$Matches[1] }
        $globalDoc = Join-Path $TargetHome '.codex\AGENTS.md'
        $g = if (Test-Path -LiteralPath $globalDoc) { (Get-Item -LiteralPath $globalDoc).Length } else { 0 }
        $dirs = [Collections.Generic.List[string]]::new()
        foreach ($m in [regex]::Matches((Get-Content $mapFile -Raw), '`([^`\r\n]+)`')) {
            $p = $m.Groups[1].Value.Trim()
            if ($p -eq '~' -or $p -match '^~[\\/]') { $p = Join-Path $TargetHome $p.Substring(1).TrimStart('\', '/') }
            if (-not [IO.Path]::IsPathRooted($p) -or $p -match '[<>*?|"]') { continue }
            if (-not (Test-Path -LiteralPath (Join-Path $p '.git'))) { continue }
            $p = Get-FullPath $p
            if (-not ($dirs | Where-Object { $_ -ieq $p })) { $dirs.Add($p) }
        }
        $attention = 0
        foreach ($d in ($dirs | Sort-Object)) {
            $notes = @()
            $remote = Invoke-Git $d @('remote')
            if (-not $remote) { $notes += 'NO REMOTE' }
            else {
                $ahead = Invoke-Git $d @('rev-list', '--count', 'HEAD', '--not', '--remotes')
                if ($ahead -and [int]$ahead -gt 0) { $notes += "$ahead unpushed commit(s)" }
            }
            $dirty = @(Invoke-Git $d @('status', '--porcelain')).Count
            if ($dirty) { $notes += "$dirty uncommitted change(s)" }
            $doc = Join-Path $d 'AGENTS.md'
            if (Test-Path -LiteralPath $doc) {
                $size = (Get-Item -LiteralPath $doc).Length
                $over = Join-Path $d 'AGENTS.override.md'
                if (Test-Path -LiteralPath $over) { $size += (Get-Item -LiteralPath $over).Length }
                if ($g + $size -gt $limit * 0.85) { $notes += "Codex instructions $([math]::Round(($g + $size) / 1KB)) of $([math]::Round($limit / 1KB)) KiB (global + project AGENTS.md): Codex drops the rest past the limit" }
            }
            if ($notes) { $attention++; $L.Add("- ${d}: $($notes -join '; ')") }
        }
        $L.Add("- $($dirs.Count) git project(s) checked, $attention need attention (global Codex AGENTS.md: $([math]::Round($g / 1KB)) KiB)")
    }
}

# --- GitHub Actions minutes ----------------------------------------------------------------------
# An estimate from the jobs API: each job rounded up to a minute, Windows x2, macOS x10. Private
# repositories only (public ones are free). Skipped quietly when gh is missing or not signed in.
$gh = $null
if (-not $NoGitHub) {
    $ghCmd = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ghCmd) {
        try { $owner = & $ghCmd.Source api user --jq .login 2>$null; if (-not $LASTEXITCODE -and $owner) { $gh = $ghCmd.Source } } catch { }
    }
}
if ($gh) {
    Section "GitHub Actions minutes (private repos, $($now.ToString('yyyy-MM')))" {
        $quota = 2000
        $from = $now.ToString('yyyy-MM-01')
        $rows = @()
        foreach ($r in (& $gh repo list $owner --limit 300 --visibility private --json name --jq '.[].name')) {
            $runLines = & $gh api --paginate "repos/$owner/$r/actions/runs?created=>=$from&per_page=100" --jq '.workflow_runs[] | "\(.id) \(.workflow_id) \(.head_sha) \(.run_started_at)"' 2>$null
            if (-not $runLines) { continue }
            # A run of the same workflow on a commit it already ran on is a repeat.
            $ids = @(); $repeat = @{}; $seen = @{}
            foreach ($rl in ($runLines | Sort-Object { ($_ -split ' ')[3] })) {
                $p = $rl -split ' '; $ids += $p[0]; $k = "$($p[1]) $($p[2])"
                if ($seen[$k]) { $repeat[$p[0]] = $true } else { $seen[$k] = $true }
            }
            $min = 0; $byWf = @{}; $dupMin = 0; $dupRuns = 0
            foreach ($id in $ids) {
                $runMin = 0
                $jobs = (& $gh api "repos/$owner/$r/actions/runs/$id/jobs?per_page=100" 2>$null | ConvertFrom-Json).jobs
                foreach ($j in $jobs) {
                    if (-not $j.started_at -or -not $j.completed_at -or $j.conclusion -eq 'skipped') { continue }
                    $sec = ([datetime]$j.completed_at - [datetime]$j.started_at).TotalSeconds
                    $lab = ($j.labels -join ',').ToLower()
                    $mult = if ($lab -match 'macos') { 10 } elseif ($lab -match 'windows') { 2 } else { 1 }
                    $b = [math]::Max(1, [math]::Ceiling($sec / 60)) * $mult
                    $min += $b; $byWf[$j.workflow_name] += $b; $runMin += $b
                }
                if ($repeat[$id]) { $dupMin += $runMin; $dupRuns++ }
            }
            $top = ($byWf.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 2 | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ', '
            $rows += [pscustomobject]@{ Repo = $r; Min = $min; Runs = @($ids).Count; Top = $top; DupMin = $dupMin; DupRuns = $dupRuns }
        }
        $total = ($rows | Measure-Object Min -Sum).Sum; if (-not $total) { $total = 0 }
        $pace = [math]::Round($total / $now.Day * [DateTime]::DaysInMonth($now.Year, $now.Month))
        $pct = [math]::Round(100 * $total / $quota)
        $warn = if ($pace -ge $quota) { "; AT THIS PACE THE FREE MINUTES RUN OUT before the month ends: trim CI in the top repo and check the budget in GitHub Settings > Billing" } elseif ($pct -ge 70) { '; over 70%: look at the top repo' } else { ', fine' }
        $L.Add("- about $total of $quota min used ($pct%, free plan), ~$pace by month end at this pace$warn")
        foreach ($x in $rows | Sort-Object Min -Descending) {
            $dup = if ($x.DupRuns) { "; $($x.DupMin) min in $($x.DupRuns) repeat run(s) of a commit the same workflow had already checked: run heavy CI once per commit" } else { '' }
            $L.Add("- $($x.Repo): $($x.Min) min, $($x.Runs) run(s) ($($x.Top))$dup")
        }
    }
}

$L.Add('')
$L.Add($(if ($Apply) { "Moved to trash: $(MB $moved) MB. Purged: $(MB $purged) MB." } else { "Would move to trash: $(MB $wouldMove) MB (run with -Apply)." }))

New-Item -ItemType Directory -Force $reportDir | Out-Null
$report = Join-Path $reportDir "report-$stamp.md"
[IO.File]::WriteAllLines($report, $L, [Text.UTF8Encoding]::new($false))
Copy-Item -LiteralPath $report (Join-Path $reportDir 'latest.md') -Force
Get-ChildItem -LiteralPath $reportDir -Filter 'report-*.md' | Sort-Object Name -Descending | Select-Object -Skip 12 | Remove-Item -Force
"Report: $report"
