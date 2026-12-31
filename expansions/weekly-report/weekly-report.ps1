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
# the projects map with no remote, unpushed or uncommitted work and Codex instruction size, and this
# month's GitHub Actions minutes (only when gh is installed and signed in; -ActionsQuota is the free
# allowance), the Codex skills count, ECC plugin libraries, advisor calls and tokens per project from
# local transcripts, the WSL local-CI folder, and the optional personal checks of
# <config>\my\weekly-report.extra.ps1.
# Output: <WorkRoot>\_report\report-<date>.md and latest.md (the last 12 reports are kept).
param(
    [string]$WorkRoot,
    [int]$Days = 14,
    [int]$MiscDays = 30,
    [int]$TrashDays = 14,
    [string]$ConfigDir,
    [string]$TargetHome = $HOME,
    [int]$BuildMB = 500,
    [int]$ActionsQuota = 2000,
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
# Written after every section: Task Scheduler stops a long run, and what is ready must not be lost with it.
$report = Join-Path $reportDir "report-$stamp.md"
$times = [ordered]@{}
function Save-Report([string]$unfinished) {
    New-Item -ItemType Directory -Force $reportDir | Out-Null
    $text = if ($unfinished) { @($L[0], "**NOT FINISHED: the run stopped after: $unfinished.**") + @($L | Select-Object -Skip 1) } else { $L }
    [IO.File]::WriteAllLines($report, [string[]]$text, [Text.UTF8Encoding]::new($false))
    Copy-Item -LiteralPath $report (Join-Path $reportDir 'latest.md') -Force
}
function Section([string]$title, [scriptblock]$body) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $L.Add(''); $L.Add("## $title")
    try { & $body } catch { $L.Add("- check failed: $($_.Exception.Message)") }
    $times[$title] = $clock.Elapsed
    try { Save-Report $title } catch { }   # the file is open elsewhere: the next save has everything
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

try { Save-Report 'the start' } catch { }

# --- Work folder ---------------------------------------------------------------------------------
Section 'Work folder' {
    $script:work = [Collections.Generic.List[string]]::new()
    foreach ($proj in Get-ChildItem -LiteralPath $root -Directory -Force | Where-Object { $_.Name -notin $skipDirs }) {
        $before = $script:work.Count
        $script:work.Add("### $($proj.Name)")
        $head = $script:work.Count
        if (Test-Link $proj) { $script:work.Add('- link, skipped') }
        elseif (Test-Path -LiteralPath (Join-Path $proj.FullName '.keep')) { $script:work.Add('- has .keep, skipped') }
        elseif (Test-Path -LiteralPath (Join-Path $proj.FullName '.git')) { $script:work.Add("- git repository ($(Get-GitState $proj.FullName)) - kept") }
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
$mapFile = if ($cfg) { Get-ProjectsMap $cfg } else { $null }
if ($mapFile -and (Test-Path -LiteralPath $mapFile)) {
    Section 'Projects (projects map)' {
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
# An estimate from the jobs API in Linux minutes: each job rounded up to a minute, then weighted by the price
# of a standard runner (docs.github.com/en/billing/reference/actions-runner-pricing, read 2026-12-31: Linux
# 0.006, Windows 0.010, macOS 0.062 USD a minute). Private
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
        $quota = $ActionsQuota
        $from = $now.ToString('yyyy-MM-01')
        $rows = @(); $unread = 0; $refused = 0; $refusedLast = ''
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
            # about a second per call and hundreds of runs a month: eight at a time
            $jobsOf = @{}
            $ids | ForEach-Object -ThrottleLimit 8 -Parallel {
                [pscustomobject]@{ Id = $_; Jobs = (& $using:gh api "repos/$using:owner/$using:r/actions/runs/$_/jobs?per_page=100" 2>$null | ConvertFrom-Json).jobs }
            } | ForEach-Object { $jobsOf[$_.Id] = $_.Jobs; if ($null -eq $_.Jobs) { $unread++ } }
            foreach ($id in $ids) {
                $runMin = 0
                foreach ($j in $jobsOf[$id]) {
                    # no steps: the job never got a machine and costs nothing, for example once the free minutes are used up
                    if (-not $j.steps) {
                        if ($j.conclusion -eq 'failure') { $refused++; $day = ([datetime]$j.created_at).ToString('yyyy-MM-dd'); if ($day -gt $refusedLast) { $refusedLast = $day } }
                        continue
                    }
                    if (-not $j.started_at -or -not $j.completed_at -or $j.conclusion -eq 'skipped') { continue }
                    $sec = ([datetime]$j.completed_at - [datetime]$j.started_at).TotalSeconds
                    $lab = ($j.labels -join ',').ToLower()
                    $mult = if ($lab -match 'macos') { 62 / 6 } elseif ($lab -match 'windows') { 10 / 6 } else { 1 }
                    $b = [math]::Max(1, [math]::Ceiling($sec / 60)) * $mult
                    $min += $b; $byWf[$j.workflow_name] += $b; $runMin += $b
                }
                if ($repeat[$id] -and $runMin) { $dupMin += $runMin; $dupRuns++ }
            }
            $top = ($byWf.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 2 | ForEach-Object { "$($_.Key) $([math]::Round($_.Value))" }) -join ', '
            $rows += [pscustomobject]@{ Repo = $r; Min = $min; Runs = @($ids).Count; Top = $top; DupMin = $dupMin; DupRuns = $dupRuns }
        }
        $total = [math]::Round(($rows | Measure-Object Min -Sum).Sum)
        $pace = [math]::Round($total / $now.Day * [DateTime]::DaysInMonth($now.Year, $now.Month))
        $pct = [math]::Round(100 * $total / $quota)
        $warn = if ($refused) { '; GitHub refused to start jobs, see below' } elseif ($pace -ge $quota) { "; AT THIS PACE THE FREE MINUTES RUN OUT before the month ends: trim CI in the top repo and check the budget in GitHub Settings > Billing" } elseif ($pct -ge 70) { '; over 70%: look at the top repo' } else { ', fine' }
        $L.Add("- about $total of $quota min used ($pct%), ~$pace by month end at this pace$warn")
        if ($refused) { $L.Add("- GitHub did not start $refused job(s), the last on ${refusedLast}: usually the free minutes or the spending limit are used up. They are not counted, and their red checks say nothing about the code") }
        if ($unread) { $L.Add("- $unread run(s) could not be read from GitHub and are not counted") }
        foreach ($x in $rows | Sort-Object Min -Descending) {
            $dup = if ($x.DupRuns) { "; $([math]::Round($x.DupMin)) min in $($x.DupRuns) repeat run(s) of a commit the same workflow had already checked: run heavy CI once per commit" } else { '' }
            $L.Add("- $($x.Repo): $([math]::Round($x.Min)) min, $($x.Runs) run(s)$(if ($x.Top) { " ($($x.Top))" })$dup")
        }
    }
}

# --- Codex skills --------------------------------------------------------------------------------
# Codex shows its skills to the model as a catalog with a capped budget: with too many skills some
# silently vanish. `codex debug prompt-input` renders the prompt locally, without a model call.
# About 40 is normal; with descriptions on (about 85 tokens each) more than 80 starts to overflow.
# Codex reads the real home, so this runs only when -TargetHome is the real home.
$realHome = ((Get-FullPath $TargetHome).TrimEnd('\') -ieq (Get-FullPath $HOME).TrimEnd('\'))
Section 'Codex skills' {
    $codexCmd = Get-Command codex.cmd, codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $codexCmd) { $L.Add('- skipped: codex is not installed'); return }
    if (-not $realHome) { $L.Add('- skipped: -TargetHome is not the real home'); return }
    $tmp = [IO.Path]::GetTempFileName()
    try {
        $proc = Start-Process $codexCmd.Source -ArgumentList 'debug', 'prompt-input', 'hi' -NoNewWindow -PassThru -RedirectStandardOutput $tmp -RedirectStandardError "$tmp.err"
        if (-not $proc.WaitForExit(120000)) { $proc.Kill(); throw 'codex debug prompt-input timed out' }
        $n = ([regex]::Matches([IO.File]::ReadAllText($tmp), '\(file: r\d+/')).Count
        if ($n -eq 0) { throw 'no skills found in the rendered prompt (format changed?)' }
        $L.Add("- $n skill(s) visible to Codex$(if ($n -gt 80) { '; TOO MANY: Codex drops what does not fit its catalog budget - disable a Codex plugin or unlink skills it does not need' } else { ', fine' })")
    } finally { Remove-Item $tmp, "$tmp.err" -Force -ErrorAction SilentlyContinue }
}

# --- ECC plugin libraries ------------------------------------------------------------------------
# The plugin installer does not install an ECC plugin's runtime libraries, and every reinstall or
# update wipes node_modules. Hooks keep working; the plugin's own scripts fail.
Section 'ECC plugin libraries' {
    $ip = Join-Path $TargetHome '.claude\plugins\installed_plugins.json'
    if (-not (Test-Path -LiteralPath $ip)) { $L.Add('- skipped: no installed_plugins.json'); return }
    $plugins = (Get-Content -LiteralPath $ip -Raw | ConvertFrom-Json).plugins
    $paths = @($plugins.PSObject.Properties | Where-Object { $_.Name -like 'ecc@*' } | ForEach-Object { $_.Value } |
        ForEach-Object { $_.installPath } | Where-Object { $_ } | Sort-Object -Unique)
    if (-not $paths) { $L.Add('- skipped: ECC plugin is not installed'); return }
    foreach ($p in $paths) {
        $pkg = Join-Path $p 'package.json'
        if (-not (Test-Path -LiteralPath $pkg)) { $L.Add("- ${p}: no package.json (plugin folder missing?)"); continue }
        $deps = @((Get-Content -LiteralPath $pkg -Raw | ConvertFrom-Json).dependencies.PSObject.Properties.Name)
        $miss = @($deps | Where-Object { -not (Test-Path -LiteralPath (Join-Path $p "node_modules\$_")) })
        if ($miss) { $L.Add("- ${p}: MISSING $($miss -join ', '). Run there: npm ci --omit=dev --ignore-scripts") }
        else { $L.Add("- ${p}: all $($deps.Count) installed, fine") }
    }
}

# --- Claude Code transcripts: advisor calls and tokens -------------------------------------------
# Both sections read local transcripts (<home>\.claude\projects\<project>\<session>.jsonl, plus
# <session>\subagents\*.jsonl); no AI involved. Project names come from the projects map (the longest
# listed folder that contains the session's folder), else the work folder, else the folder name.
$trRoot = Join-Path $TargetHome '.claude\projects'
$mapFolders = @()
if ($mapFile -and (Test-Path -LiteralPath $mapFile)) {
    foreach ($row in [IO.File]::ReadAllLines($mapFile)) {
        if ($row -notmatch '^\|\s*([^|]+?)\s*\|') { continue }
        $nm = $Matches[1] -replace '\s*\(.*$', ''
        foreach ($m in [regex]::Matches($row, '`([^`\r\n]+)`')) {
            $p = $m.Groups[1].Value.Trim()
            if ($p -eq '~' -or $p -match '^~[\\/]') { $p = Join-Path $TargetHome $p.Substring(1).TrimStart('\', '/') }
            if ([IO.Path]::IsPathRooted($p) -and $p -notmatch '[<>*?|"]') { $mapFolders += [pscustomobject]@{ Name = $nm; Dir = (Get-FullPath $p).TrimEnd('\') } }
        }
    }
    $mapFolders = @($mapFolders | Sort-Object { $_.Dir.Length } -Descending)
}
function Get-SessionProject([string]$cwd) {
    if ($cwd -like '*\scratch-workspaces\*') { return 'chats without a folder' }
    foreach ($m in $mapFolders) { if ($cwd -ieq $m.Dir -or $cwd.StartsWith($m.Dir + '\', [StringComparison]::OrdinalIgnoreCase)) { return $m.Name } }
    if ($cwd.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { return "$(($cwd.Substring($root.Length + 1) -split '\\')[0]) (work folder)" }
    Split-Path $cwd -Leaf
}
$tempMark = '*\AppData\Local\Temp\*'

# Calls to the subagent named "advisor" over the last 7 days, per project. A project with 100+ edits
# and no advisor call is flagged: consult the advisor before big changes (if your rules say so).
Section 'Advisor (Claude Code, last 7 days)' {
    if (-not (Test-Path -LiteralPath $trRoot)) { $L.Add('- skipped: no Claude Code transcripts'); return }
    $since = $now.AddDays(-7)
    $userMark = '"type":"user","message":{"role":"user","content":"'
    $stats = @{}
    foreach ($f in Get-ChildItem -LiteralPath $trRoot -Filter *.jsonl -File -Recurse -Depth 1 | Where-Object LastWriteTime -gt $since) {
        $s = [pscustomobject]@{ Sessions = 1; Msgs = 0; Advisor = 0; Edits = 0 }; $proj = $null
        foreach ($line in [IO.File]::ReadLines($f.FullName)) {
            # raw API request copies repeat the conversation: skip them (double counts, and slow)
            if ($line.StartsWith('{"type":"api-request') -or $line.StartsWith('{"type":"data-flow')) { continue }
            if (-not $proj -and $line -match '"cwd":"([^"]+)"') { $proj = $Matches[1] -replace '\\\\', '\' }
            if ($line.Contains($userMark) -and -not $line.Contains($userMark + '<')) { $s.Msgs++ }
            # each call line also carries a second copy of the input keyed by tool id: match the call itself
            if ($line.Contains('"subagent_type":"advisor"')) { $s.Advisor += @($line -split '\{"type":"tool_use"' | Select-Object -Skip 1 | Where-Object { $_.Contains('"name":"Agent"') -and $_.Contains('"subagent_type":"advisor"') }).Count }   # one tool_use block per call, whatever the key order or prompt length
            if ($line.Contains('"name":"Edit","input"') -or $line.Contains('"name":"Write","input"')) { $s.Edits += ([regex]::Matches($line, '"name":"(?:Edit|Write)","input"')).Count }
        }
        if (-not $proj -or $proj -like $tempMark) { continue }
        $name = Get-SessionProject $proj
        if (-not $stats[$name]) { $stats[$name] = [pscustomobject]@{ Sessions = 0; Msgs = 0; Advisor = 0; Edits = 0 } }
        foreach ($k in 'Sessions', 'Msgs', 'Advisor', 'Edits') { $stats[$name].$k += $s.$k }
    }
    if (-not $stats.Count) { $L.Add('- no Claude Code sessions this week') }
    $quiet = 0
    foreach ($e in $stats.GetEnumerator() | Sort-Object { $_.Value.Edits } -Descending) {
        $v = $e.Value
        $flag = if ($v.Advisor -eq 0 -and $v.Edits -ge 100) { $quiet++; ' - NO ADVISOR on a big change' } else { '' }
        $L.Add("- $($e.Key): advisor $($v.Advisor), edits $($v.Edits), your messages $($v.Msgs), sessions $($v.Sessions)$flag")
    }
    if ($quiet) { $L.Add("- $quiet project(s) made 100+ edits without the advisor: check that your advisor rule is being followed") }
}

# Tokens over the last 7 days. Claude Code: every model reply is logged once per content block, so
# each message id counts once. "new" = uncached input + cache writes + output (what grows the bill and
# the limits); cache reads are listed apart (cheap but large). Codex: the last token total of each
# session in <home>\.codex\sessions. Totals go to <report folder>\tokens-history.csv to compare weeks.
Section 'Tokens (last 7 days)' {
    if (-not (Test-Path -LiteralPath $trRoot)) { $L.Add('- skipped: no Claude Code transcripts'); return }
    $since = $now.AddDays(-7)
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $fmt = { param($n) if ($n -ge 1e6) { [string]::Format($inv, '{0:0.0}M', $n / 1e6) } elseif ($n -ge 1e3) { [string]::Format($inv, '{0:0}k', $n / 1e3) } else { "$n" } }
    $num = { param($line, $key) $m = [regex]::Match($line, '"' + $key + '":(\d+)'); if ($m.Success) { [double]$m.Groups[1].Value } else { 0 } }
    $byModel = @{}; $byProj = @{}
    foreach ($f in Get-ChildItem -LiteralPath $trRoot -Filter *.jsonl -File -Recurse -Depth 3 | Where-Object LastWriteTime -gt $since) {
        $projDir = $f.FullName.Substring($trRoot.Length + 1).Split('\')[0]
        $seen = @{}; $proj = $null; $sub = $f.FullName -like '*\subagents\*'
        foreach ($line in [IO.File]::ReadLines($f.FullName)) {
            if ($line.StartsWith('{"type":"api-request') -or $line.StartsWith('{"type":"data-flow')) { continue }
            if (-not $proj -and $line -match '"cwd":"([^"]+)"') { $proj = $Matches[1] -replace '\\\\', '\' }
            if (-not $line.Contains('"usage":{')) { continue }
            $id = [regex]::Match($line, '"id":"(msg_[^"]+)"').Groups[1].Value
            if (-not $id -or $seen[$id]) { continue }; $seen[$id] = $true
            $ts = [regex]::Match($line, '"timestamp":"([^"]+)"').Groups[1].Value
            if ($ts -and [datetime]$ts -lt $since) { continue }
            $model = [regex]::Match($line, '"model":"(claude-[a-z]+)').Groups[1].Value -replace '^claude-', ''
            if (-not $model) { continue }
            $u = [ordered]@{ In = (& $num $line 'input_tokens'); Write = (& $num $line 'cache_creation_input_tokens'); Read = (& $num $line 'cache_read_input_tokens'); Out = (& $num $line 'output_tokens') }
            if (-not $byModel[$model]) { $byModel[$model] = @{ In = 0; Write = 0; Read = 0; Out = 0; Sub = 0 } }
            foreach ($k in 'In', 'Write', 'Read', 'Out') { $byModel[$model][$k] += $u[$k] }
            $new = $u.In + $u.Write + $u.Out
            if ($sub) { $byModel[$model].Sub += $new }
            $name = if ($proj) { if ($proj -like $tempMark) { 'temp folders (tests)' } else { Get-SessionProject $proj } } else { $projDir }
            if (-not $byProj[$name]) { $byProj[$name] = @{ New = 0; Read = 0; Models = @{} } }
            $byProj[$name].New += $new; $byProj[$name].Read += $u.Read; $byProj[$name].Models[$model] += $new
        }
    }
    $codex = @{}
    $cxDir = Join-Path $TargetHome '.codex\sessions'
    if (Test-Path -LiteralPath $cxDir) {
        foreach ($f in Get-ChildItem -LiteralPath $cxDir -Filter *.jsonl -File -Recurse | Where-Object LastWriteTime -gt $since) {
            $last = $null; $model = $null
            # a running Codex keeps its session file open for writing; ReadLines would refuse to share it
            $reader = [IO.StreamReader]::new([IO.FileStream]::new($f.FullName, 'Open', 'Read', 'ReadWrite, Delete'))
            try {
                while ($null -ne ($line = $reader.ReadLine())) {
                    if (-not $model -and $line -match '"model":"([^"]+)"') { $model = $Matches[1] }
                    if ($line.Contains('"total_token_usage"')) { $last = $line }
                }
            } finally { $reader.Dispose() }
            if (-not $last) { continue }
            $t = [regex]::Match($last, '"total_token_usage":\{[^}]*\}').Value
            if (-not $model) { $model = 'unknown' }
            if (-not $codex[$model]) { $codex[$model] = @{ In = 0; Cached = 0; Out = 0; Sessions = 0 } }
            $codex[$model].In += (& $num $t 'input_tokens'); $codex[$model].Cached += (& $num $t 'cached_input_tokens'); $codex[$model].Out += (& $num $t 'output_tokens'); $codex[$model].Sessions++
        }
    }
    if (-not $byModel.Count -and -not $codex.Count) { $L.Add('- no sessions this week') }
    $totalNew = 0
    foreach ($e in $byModel.GetEnumerator() | Sort-Object { $_.Value.In + $_.Value.Write + $_.Value.Out } -Descending) {
        $v = $e.Value; $n = $v.In + $v.Write + $v.Out; $totalNew += $n
        $L.Add("- Claude $($e.Key): new $(& $fmt $n) (output $(& $fmt $v.Out), cache writes $(& $fmt $v.Write)), cache reads $(& $fmt $v.Read); in subagents $(& $fmt $v.Sub)")
    }
    foreach ($e in $codex.GetEnumerator() | Sort-Object { $_.Value.In } -Descending) {
        $v = $e.Value
        $L.Add("- Codex $($e.Key): input $(& $fmt ($v.In - $v.Cached)) new + $(& $fmt $v.Cached) cached, output $(& $fmt $v.Out), $($v.Sessions) session(s)")
    }
    # the strongest tier is the one named opus here; the history column keeps the name for week-to-week comparison
    $opusNew = if ($byModel['opus']) { $byModel['opus'].In + $byModel['opus'].Write + $byModel['opus'].Out } else { 0 }
    if ($totalNew) {
        $subAll = ($byModel.Values | ForEach-Object { $_.Sub } | Measure-Object -Sum).Sum
        $L.Add("- Claude total: new $(& $fmt $totalNew); opus $([math]::Round(100 * $opusNew / $totalNew))%, subagents $([math]::Round(100 * $subAll / $totalNew))% (delegating reading to smaller models should keep the big model's share falling)")
    }
    if ($byProj.Count) {
        $L.Add('- Claude by project (new tokens, model shares):')
        foreach ($e in $byProj.GetEnumerator() | Sort-Object { $_.Value.New } -Descending | Select-Object -First 12) {
            $v = $e.Value; if (-not $v.New) { continue }
            $shares = ($v.Models.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($_.Key) $([math]::Round(100 * $_.Value / $v.New))%" }) -join ', '
            $L.Add("  - $($e.Key): $(& $fmt $v.New) ($shares)")
        }
    }
    # week over week: one row per report run, compared with the previous row
    New-Item -ItemType Directory -Force $reportDir | Out-Null
    $hist = Join-Path $reportDir 'tokens-history.csv'
    $prev = if (Test-Path -LiteralPath $hist) { Get-Content -LiteralPath $hist | Select-Object -Last 1 } else { $null }
    if ($prev -and $prev -notmatch '^date') {
        $pp = $prev -split ','
        $chg = { param($a, $b) if ([double]$b -gt 0) { '{0:+0;-0}%' -f (100 * ($a - [double]$b) / [double]$b) } else { 'n/a' } }
        $L.Add("- vs the report of $($pp[0]): Claude new tokens $(& $chg $totalNew $pp[1]), opus $(& $chg $opusNew $pp[2])")
    }
    if (-not (Test-Path -LiteralPath $hist)) { Set-Content -LiteralPath $hist 'date,claude_new,opus_new' }
    Add-Content -LiteralPath $hist ('{0},{1},{2}' -f $now.ToString('yyyy-MM-dd'), $totalNew, $opusNew)
}

# --- WSL local CI --------------------------------------------------------------------------------
# The wsl-ci expansion keeps clean worktrees of failed runs and bare mirrors in ~/dev/work inside WSL
# (a green run deletes its worktree). Report the size only. WSL has its own home: real home only.
Section 'WSL local CI (~/dev/work in WSL)' {
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { $L.Add('- skipped: wsl.exe is not available'); return }
    if (-not $realHome) { $L.Add('- skipped: -TargetHome is not the real home'); return }
    $out = & wsl.exe -e bash -c 'cd ~/dev/work 2>/dev/null || { echo none; exit 0; }; shopt -s nullglob; set -- */; [ $# -eq 0 ] && { echo none; exit 0; }; for d in "$@"; do echo "${d%/} $(du -sm "$d" | cut -f1) $(ls "$d/runs" 2>/dev/null | wc -l)"; done' 2>$null
    if ($LASTEXITCODE) { throw "WSL did not start (exit $LASTEXITCODE)" }
    if (-not $out -or "$out".Trim() -eq 'none') { $L.Add('- nothing there yet') }
    else { foreach ($o in $out) { $p = "$o" -split ' '; $L.Add("- $($p[0]): $($p[1]) MB, $($p[2]) kept failed run(s)") } }
}

# --- Personal checks -----------------------------------------------------------------------------
# <config>\my\weekly-report.extra.ps1, if present, runs as a separate pwsh process; every line it
# prints becomes a line of the report. A failure there is reported and does not stop the report.
$extra = if ($cfg) { Join-Path $cfg 'my\weekly-report.extra.ps1' } else { $null }
if ($extra -and (Test-Path -LiteralPath $extra)) {
    Section 'Personal checks (my/weekly-report.extra.ps1)' {
        $o = & pwsh -NoProfile -NonInteractive -File $extra -WorkRoot $root -ConfigDir $cfg -TargetHome $TargetHome 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE) { throw "exit code ${LASTEXITCODE}: $((@($o | Where-Object { $_.Trim() }) | Select-Object -First 1))" }
        foreach ($x in @($o)) { $L.Add($x) }
    }
}

$L.Add('')
$L.Add($(if ($Apply) { "Moved to trash: $(MB $moved) MB. Purged: $(MB $purged) MB." } else { "Would move to trash: $(MB $wouldMove) MB (run with -Apply)." }))

$total = ($times.Values | Measure-Object TotalMinutes -Sum).Sum
$slow = ($times.GetEnumerator() | Sort-Object { $_.Value } -Descending | Select-Object -First 3 | ForEach-Object { '{0} {1:0.0}' -f $_.Key, $_.Value.TotalMinutes }) -join ', '
$L.Add(('Took {0:0} min; slowest: {1}.{2}' -f $total, $slow, $(if ($total -gt 20) { ' The scheduled task is stopped after 30 minutes: look at the slowest section.' })))
Save-Report
Get-ChildItem -LiteralPath $reportDir -Filter 'report-*.md' | Sort-Object Name -Descending | Select-Object -Skip 12 | Remove-Item -Force
"Report: $report"
