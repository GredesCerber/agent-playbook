# Backs up your Claude Code and Codex user config into your private config repository: copies by an
# allow-list, mirrors Claude's per-project memory, scans for secrets, records unlogged changes in
# the config folder's DEVLOG (my/DEVLOG.md, else DEVLOG.md at its root), commits and pushes.
# One direction only: home -> config repo. Runs as a Stop hook after every turn, so it exits fast
# when nothing changed.
#   pwsh -File backup.ps1 [-Force] [-NoPush] [-Quiet] [-TargetHome <folder>] [-ConfigDir <folder>]
# The config folder comes from -ConfigDir, else from the pointer ~/.agent-playbook/config.json
# (written by scripts/init-config.ps1). It is never derived from where this script lives.
#
# Safety:
# - Root guards, checked before anything is copied or staged (fail closed, exit 1, nothing written
#   into a foreign folder): the config folder has my/, is outside the playbook clone, is the root of
#   its own git repository, its origin is not an agent-playbook URL, and the pre-push lock
#   (expansions/config-backup/pre-push) is installed. Whether GitHub says the repo is PRIVATE is checked by
#   that lock at push time, not on every turn.
# - While <config>/.restore-in-progress exists the script does nothing; when that marker is older than
#   an hour it writes .sync-failed and exits 1 (a restore crashed).
# - It writes backup/machine.json (home, playbook clone and config folder of this machine) so
#   scripts/restore.ps1 can rewrite machine paths on another machine.
# - It copies only the allow-list below. Credentials (auth.json, .credentials.json) and sessions
#   are never read.
# - Every added line is scanned for secrets before the commit and again before the push. A line
#   holding "sync-allow-secret" is skipped (for a reviewed false positive).
# - If a mirrored folder is missing at home, or a run would delete more than $maxDeletes tracked
#   files, it stops instead of pushing the deletions (a half-restored machine must never wipe
#   the backup).
# - On failure it writes <config>/.sync-failed (or ~/.agent-playbook/backup-failed when the config
#   folder itself is in doubt) and prints one line of JSON, once per distinct problem: Claude Code
#   gives it to Claude on the next turn, so the person hears about it. The next run retries.
# - A file with a <name>.from-backup next to it is held: a restore kept this machine's version and put
#   the backup's version beside it. The copy in the backup stays as it is until that file is gone.
# -Quiet: for the hooks of Codex and Antigravity, where nobody sees the message; it is left for Claude Code to tell.
param([switch]$Force, [switch]$NoPush, [switch]$Quiet, [string]$TargetHome = $HOME, [string]$ConfigDir)
$ErrorActionPreference = 'Stop'
$env:GIT_TERMINAL_PROMPT = '0'; $env:GCM_INTERACTIVE = 'never'   # a hook must never wait for a password prompt
if (-not $IsWindows) { [Console]::Error.WriteLine('backup.ps1: Windows only for now (the push lock is installed without +x elsewhere).'); exit 1 }
$here = $PSScriptRoot
. (Join-Path $here '..\..\scripts\lib\config.ps1')
. (Join-Path $here 'secrets.ps1')   # $secretPattern, Test-SecretLine

# Async hook output is shown to nobody; its systemMessage reaches Claude on the next turn. Said once per
# distinct problem ($kind keeps failures and held files apart), again after a good run in between.
$noteDir = Join-Path $TargetHome '.agent-playbook'
$guardFailed = Join-Path $noteDir 'backup-failed'
function Send-Note([string]$text, [string]$kind = 'failure') {
    if ($Quiet) { return }
    $told = Join-Path $noteDir "backup-told-$kind"
    $key = $text -replace '\d+', '#'
    if ((Test-Path -LiteralPath $told) -and [IO.File]::ReadAllText($told) -ceq $key) { return }
    New-Item -ItemType Directory -Force $noteDir | Out-Null
    [IO.File]::WriteAllText($told, $key)
    [Console]::Out.WriteLine((@{ systemMessage = "agent-playbook config backup: $text Tell the user in plain words and offer to fix it." } | ConvertTo-Json -Compress))
}
function Stop-Guard([string]$why) {
    New-Item -ItemType Directory -Force $noteDir | Out-Null
    "$(Get-Date -Format s) $why" | Set-Content $guardFailed
    [Console]::Error.WriteLine("backup.ps1: STOP - $why")
    Send-Note "NOT running. $why"
    exit 1
}

# ---- ROOT GUARDS (nothing is copied, staged or written before these pass) ----
try { $cfg = Resolve-ConfigDir $ConfigDir $TargetHome } catch { Stop-Guard $_.Exception.Message }   # needs my/, outside the playbook clone
$playbook = Get-FullPath (Split-Path -Parent (Split-Path -Parent $here))
if (Test-Inside $cfg $playbook) { Stop-Guard "the config folder $cfg is inside the playbook clone ($playbook): the playbook is public." }

# While a restore runs (scripts/restore.ps1 sets the marker) the machine is half-built: do nothing.
$restoreMarker = Join-Path $cfg '.restore-in-progress'
if (Test-Path $restoreMarker) {
    # a marker older than an hour means a restore crashed: say so instead of staying silent forever
    if (((Get-Date).ToUniversalTime() - (Get-Item $restoreMarker).LastWriteTimeUtc) -gt [TimeSpan]::FromHours(1)) {
        "$(Get-Date -Format s) restore marker older than an hour: a restore crashed? delete $restoreMarker after checking" | Set-Content (Join-Path $cfg '.sync-failed')
        [Console]::Error.WriteLine("backup.ps1: the restore marker $restoreMarker is older than an hour: a restore crashed? Delete it after checking.")
        Send-Note "NOT running. A restore did not finish: $restoreMarker is older than an hour. Rerun scripts/restore.ps1, or delete the marker after checking."
        exit 1
    }
    exit 0
}

if (-not (Test-GitRoot $cfg)) {
    Stop-Guard "$cfg is not the root of a git repository$(if ($gitRootError) { " (git says: $gitRootError)" }). Run expansions/config-backup/make-private-repo.ps1 first."
}
$origin = (git -C $cfg remote get-url origin 2>$null) -join ''
if ($origin -match 'agent-playbook') { Stop-Guard "origin of the config repo is the public playbook ($origin)." }
if (-not $origin -and -not $NoPush) { Stop-Guard "the config repo has no origin. Run expansions/config-backup/make-private-repo.ps1 first." }

$failed  = Join-Path $cfg '.sync-failed'
$blocked = Join-Path $cfg '.sync-blocked'
$stamp   = Join-Path $cfg '.last-sync'
$lock    = Join-Path $cfg '.sync.lock'

# The push lock must be the one git really runs (same content as expansions/config-backup/pre-push; line
# endings do not count, a CRLF copy would break the shell script, so it is treated as missing).
function Get-LfHash([string]$path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    $lf = [byte[]]@($bytes | Where-Object { $_ -ne 13 })
    [BitConverter]::ToString([Security.Cryptography.SHA256]::HashData($lf))
}
$lockSrc = Join-Path $here 'pre-push'
$hook = (git -C $cfg rev-parse --path-format=absolute --git-path hooks/pre-push 2>$null) -join ''
if (-not $hook -or -not (Test-Path $hook) -or (Get-LfHash $hook) -ne (Get-LfHash $lockSrc) -or ([IO.File]::ReadAllBytes($hook) -contains 13)) {
    "$(Get-Date -Format s) push lock missing or changed ($hook): run expansions/config-backup/make-private-repo.ps1" | Set-Content $failed
    Stop-Guard "the pre-push lock is not installed in the config repo ($hook). Run expansions/config-backup/make-private-repo.ps1."
}

# ---- allow-list ----
$src   = Join-Path $TargetHome '.claude'
$csrc  = Join-Path $TargetHome '.codex'
$dst   = Join-Path $cfg 'backup\claude'
$cdst  = Join-Path $cfg 'backup\codex'
$mdst  = Join-Path $cfg 'backup\memory'
# The DEVLOG for automatic entries: my/DEVLOG.md, else DEVLOG.md at the config folder's root.
$devlogRel = if (Test-Path (Join-Path $cfg 'my\DEVLOG.md')) { 'my/DEVLOG.md' } else { 'DEVLOG.md' }
$devlog = Join-Path $cfg $devlogRel
$maxDeletes = 15
$files  = @('settings.json', 'keybindings.json')
$dirs   = @('agents')
$cfiles = @('hooks.json')
$cdirs  = @('agents')
# config.toml is filtered: app-managed sections and machine paths are left out.
$cdrop  = '^\[(desktop|projects|hooks\.state|computer_use|apps|marketplaces|windows|mcp_servers\.(node_repl|cua_repl|codex_app))(\]|\.)'
# Values that can hold credentials never leave the machine: MCP server env / header tables and any
# key named like a token, secret, password or API key (a *_env_var key only names a variable).
$csecretTable = '^\s*\[(mcp_servers|model_providers)\.[^\]]+\.(env|http_headers|env_http_headers|query_params)\]'
$csecretKey   = '(?i)^\s*("?)(env|http_headers|env_http_headers|query_params|[A-Za-z0-9_.-]*(token|secret|password|passwd|api[_-]?key|authorization|credential)[A-Za-z0-9_.-]*|(env|http_headers)\.[A-Za-z0-9_.-]+)\1\s*=|(?i)^\s*args\s*=.*--(api[_-]?key|token|secret|password)'
$csecretOption = '(?i)--(api[_-]?key|token|secret|password)'

function Fail([string]$why) {
    "$(Get-Date -Format s) $why" | Set-Content $failed
    [Console]::Error.WriteLine("backup.ps1: FAILED - $why")
    Send-Note "FAILED, nothing new is saved until it is fixed. $why (details: $failed)"
    exit 1
}

# Secret scan of a diff: every added line of every file (binary or UTF-16 files are read as text,
# NULs stripped). Returns "file:line" for each hit; throws if git fails, so a broken scan never lets
# a commit through.
function Find-Secrets([string[]]$diffArgs, [switch]$PerCommit) {
    $hits = @(); $file = $null; $inHeader = $false; $n = 0
    # -PerCommit: every commit in the range on its own (git log -p), so a secret added in one unpushed
    # commit and removed in a later one is still found; a net diff would miss it.
    $lines = if ($PerCommit) { @(git -c core.quotepath=off log -p --format= --text --no-textconv --no-ext-diff --no-color -U0 @diffArgs) }
             else { @(git -c core.quotepath=off diff --text --no-textconv --no-ext-diff --no-color -U0 @diffArgs) }
    if ($LASTEXITCODE -ne 0) { throw "git diff failed ($LASTEXITCODE): secret scan not possible" }
    foreach ($raw in $lines) {
        $l = $raw -replace "`0", ''
        if ($l.StartsWith('diff --git ')) { $inHeader = $true; continue }
        if ($inHeader) {
            if ($l.StartsWith('+++ ')) { $file = $l.Substring(4) -replace '^b/', '' }
            if ($l.StartsWith('@@')) { $inHeader = $false } else { continue }
        }
        if ($l.StartsWith('@@')) { if ($l -match '\+(\d+)') { $n = [int]$Matches[1] }; continue }
        if ($l.StartsWith('+')) {
            if (Test-SecretLine $l) { $hits += "${file}:$n" }
            $n++
        }
    }
    $hits
}

function Get-FilteredCodexConfig([string]$path) {
    $keep = $true; $out = New-Object System.Collections.Generic.List[string]
    $array = $null; $depth = 0   # an args array written over several lines is kept or dropped as a whole
    foreach ($line in [IO.File]::ReadAllLines($path)) {
        if ($null -ne $array -or $line -match '^\s*args\s*=\s*\[') {
            if ($null -eq $array) { $array = New-Object System.Collections.Generic.List[string] }
            $array.Add($line)
            $bare = $line -replace '"(\\.|[^"\\])*"|''[^'']*''', '' -replace '#.*$', ''   # brackets in strings and comments do not count
            $depth += ($bare -replace '[^\[]').Length - ($bare -replace '[^\]]').Length
            if ($depth -gt 0) { continue }
            if ($keep -and ($array -join "`n") -notmatch $csecretOption) { $out.AddRange($array) }
            $array = $null; $depth = 0
            continue
        }
        if ($line -match '^\s*\[') { $keep = -not ($line -match $cdrop -or $line -match $csecretTable) }
        elseif ($line -match '^\s*notify\s*=') { continue }
        elseif ($line -match $csecretKey -and $line -notmatch '(?i)^\s*"?[A-Za-z0-9_]*_env_var"?\s*=') { continue }
        if ($keep) { $out.Add($line) }
    }
    if ($array -and $keep -and ($array -join "`n") -notmatch $csecretOption) { $out.AddRange($array) }
    ($out -join "`n").TrimEnd() + "`n"
}

# Our own marker files are never committed: keep them out of git status without touching a
# tracked .gitignore.
$exclude = (git -C $cfg rev-parse --path-format=absolute --git-path info/exclude) -join ''
$wanted = '.sync-failed', '.sync-blocked', '.sync.lock', '.last-sync', '.restore-in-progress', '.deployed/'
$have = if (Test-Path $exclude) { @(Get-Content $exclude) } else { @() }
$missing = @($wanted | Where-Object { $have -notcontains $_ })
if ($missing) {
    New-Item -ItemType Directory -Force (Split-Path $exclude) | Out-Null
    Add-Content $exclude $missing
}

# Every file of a folder tree, without following links (junctions, symlinks): a linked folder or file
# points into another repository (for example a skill repo's agents) and is restored by whatever made
# the link. Cloud placeholder files are real files.
function Get-RealFiles([string]$dir) {
    foreach ($e in Get-ChildItem -LiteralPath $dir -Force) {
        if ($e.LinkType) { continue }
        if ($e.PSIsContainer) { if ($e.Name -notin '.git', 'node_modules') { Get-RealFiles $e.FullName } } else { $e }
    }
}
$heldFiles = [Collections.Generic.List[string]]::new()
function Test-Held([string]$homeFile) {
    if (-not (Test-Path -LiteralPath "$homeFile.from-backup")) { return $false }
    $heldFiles.Add($homeFile); $true
}
# Makes $to hold exactly $files (of the folder $from). Held files, and items named in $keepItems, keep
# the copy the backup already has.
function Sync-Files([string]$from, [string]$to, [object[]]$files, [string[]]$keepItems = @()) {
    $want = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $files) {
        if (-not $f) { continue }
        $rel = $f.FullName.Substring($from.Length).TrimStart('\', '/')
        if ($f.Name -like '*.from-backup') { $null = $want.Add($rel.Substring(0, $rel.Length - 12)); continue }   # held even when the file itself was removed meanwhile
        $null = $want.Add($rel)
        $dst = Join-Path $to $rel
        if (Test-Held $f.FullName) { continue }
        New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
        Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
    }
    if (-not (Test-Path -LiteralPath $to)) { return }
    foreach ($old in @(Get-ChildItem -LiteralPath $to -Recurse -File -Force)) {
        $rel = $old.FullName.Substring($to.Length).TrimStart('\', '/')
        if (-not $want.Contains($rel) -and ($rel -split '[\\/]')[0] -notin $keepItems) { Remove-Item -LiteralPath $old.FullName -Force }
    }
    foreach ($e in @(Get-ChildItem -LiteralPath $to -Recurse -Directory -Force | Sort-Object { $_.FullName.Length } -Descending)) {
        if (-not (Get-ChildItem -LiteralPath $e.FullName -Force | Select-Object -First 1)) { Remove-Item -LiteralPath $e.FullName -Force }
    }
}
# The person's own skills, commands, hook scripts and so on (Get-OwnFolders in lib/config.ps1), one item
# at a time. Not taken: links, what install.ps1 or the app put there, .bak files. An item that cannot be
# saved is named in backup/not-saved.md instead of stopping the whole backup.
$maxItemMB = 20
$scriptExt = '.ps1', '.js', '.mjs', '.cjs', '.sh', '.py', '.cmd', '.bat'
$notSaved = [Collections.Generic.List[string]]::new()
function Test-SecretFile([IO.FileInfo]$f, [string]$copy) {
    if ($f.Length -gt 5MB) { return $false }
    if ((Test-Path -LiteralPath $copy) -and (Get-Item -LiteralPath $copy -Force).Length -eq $f.Length -and (Get-FileHash -LiteralPath $copy).Hash -eq (Get-FileHash -LiteralPath $f.FullName).Hash) { return $false }   # already accepted
    foreach ($line in [IO.File]::ReadLines($f.FullName)) { if (Test-SecretLine $line) { return $true } }
    $false
}
function Get-OwnItems([string]$dir) {
    Get-ChildItem -LiteralPath $dir -Force | Where-Object { -not $_.LinkType -and $_.Name -notin '.trash', 'synced', '.system' -and $_.Name -notlike '*.bak' }
}
function Get-LooseScripts {
    if (Test-Path $src) { Get-ChildItem -LiteralPath $src -File -Force | Where-Object { -not $_.LinkType -and [IO.Path]::GetExtension(($_.Name -replace '\.from-backup$', '')) -in $scriptExt } }
}
function Sync-Own([string]$from, [string]$to, [string]$label, [object[]]$items) {
    $take = [Collections.Generic.List[object]]::new(); $before = $notSaved.Count; $skipped = @()
    foreach ($e in $items) {
        if ($notSaved.Count -gt $before) { $before = $notSaved.Count; $skipped += $last }
        $last = $e.Name
        if ($e.PSIsContainer -and (Test-Path -LiteralPath (Join-Path $e.FullName '.git'))) { $notSaved.Add("$label/$($e.Name): it is a git repository of its own"); continue }
        $own = @($(if ($e.PSIsContainer) { Get-RealFiles $e.FullName } else { $e }) | Where-Object {
            $_ -and $_.Name -notlike '*.bak' -and $installRecords[$_.FullName.ToLowerInvariant()] -ne (Get-FileHash -LiteralPath $_.FullName).Hash })
        if (-not $own) { continue }
        if (($own | Measure-Object Length -Sum).Sum -gt $maxItemMB * 1MB) { $notSaved.Add("$label/$($e.Name): larger than $maxItemMB MB"); continue }
        $bad = $own | Where-Object { Test-SecretFile $_ (Join-Path $to $_.FullName.Substring($from.Length).TrimStart('\', '/')) } | Select-Object -First 1
        if ($bad) { $notSaved.Add("$label/$($e.Name): $($bad.Name) may hold a key or password (if not, put sync-allow-secret on that line)"); continue }
        $own | ForEach-Object { $take.Add($_) }
    }
    if ($notSaved.Count -gt $before) { $skipped += $last }
    Sync-Files $from $to $take.ToArray() $skipped   # an item that cannot be saved now keeps its earlier copy
}
# Claude memory: ~/.claude/projects/<key>/memory/** -> backup/memory/<key>/.
function Get-MemoryDirs {
    $p = Join-Path $src 'projects'
    if (-not (Test-Path $p)) { return @() }
    @(Get-ChildItem $p -Directory | ForEach-Object { $m = Join-Path $_.FullName 'memory'; if (Test-Path $m) { [pscustomobject]@{ Key = $_.Name; Path = $m } } })
}

# 1. Fast exit: nothing under the allow-list touched since the last good sync, nothing else
#    changed in the repo, and no failed run to retry.
$homeStamp = Get-HomeStamp $cfg $TargetHome
if (-not $Force -and -not (Test-Path $failed) -and -not (Test-Path $guardFailed) -and (Test-Path $stamp) -and (Test-Path -LiteralPath $homeStamp)) {
    $last = (Get-Item $stamp).LastWriteTimeUtc
    $c = New-Object System.Collections.Generic.List[object]
    foreach ($f in $files)  { $p = Join-Path $src $f;  if (Test-Path $p) { $c.Add((Get-Item $p)) } }
    foreach ($d in $dirs)   { $p = Join-Path $src $d;  if (Test-Path $p) { $c.Add((Get-Item $p)); Get-ChildItem $p -File -Recurse | ForEach-Object { $c.Add($_) } } }
    foreach ($f in $cfiles + 'config.toml') { $p = Join-Path $csrc $f; if (Test-Path $p) { $c.Add((Get-Item $p)) } }
    foreach ($d in $cdirs)  { $p = Join-Path $csrc $d; if (Test-Path $p) { Get-ChildItem $p -File -Recurse | ForEach-Object { $c.Add($_) } } }
    foreach ($m in Get-MemoryDirs) { $c.Add((Get-Item $m.Path)); Get-RealFiles $m.Path | ForEach-Object { $c.Add($_) } }
    foreach ($o in Get-OwnFolders) { $p = Join-Path $TargetHome $o.Home; if (Test-Path $p) { foreach ($e in Get-OwnItems $p) { $c.Add($e); if ($e.PSIsContainer) { Get-ChildItem -LiteralPath $e.FullName -Recurse -Force | ForEach-Object { $c.Add($_) } } } } }   # -Recurse does not follow links
    Get-LooseScripts | ForEach-Object { $c.Add($_) }
    if (-not ($c | Where-Object { $_.LastWriteTimeUtc -gt $last })) {
        $dirty = git -C $cfg --no-optional-locks status --porcelain
        $clean = $LASTEXITCODE -eq 0 -and -not $dirty
        # a commit made by hand (or by a run that could not push) also has to leave
        if ($clean -and -not $NoPush) { $ahead = git -C $cfg rev-list --count '@{u}..HEAD' 2>$null; $clean = $LASTEXITCODE -eq 0 -and [int]$ahead -eq 0 }
        if ($clean) { exit 0 }
    }
}

# 2. One run at a time (several sessions can finish a turn together).
try { $lockHandle = [IO.File]::Open($lock, 'OpenOrCreate', 'ReadWrite', 'None') } catch {
    # the file's time is set when a run takes the lock: a run that holds it for long is stuck
    $held = (Get-Date).ToUniversalTime() - (Get-Item -LiteralPath $lock -Force).LastWriteTimeUtc
    if ($held.TotalMinutes -gt 15) { Fail "another backup run has been holding $lock for $([int]$held.TotalMinutes) minutes (a stuck git push?). End that pwsh process." }
    if ($Force) { [Console]::Error.WriteLine('backup.ps1: another backup is running right now; try again in a minute.'); exit 1 }
    exit 0
}
try {
    $lockHandle.SetLength(0); $lockHandle.WriteByte(49); $lockHandle.Flush($true)
    Set-Location $cfg
    # memory folders are named after long project paths: past 260 characters git needs this
    if (((git config --local core.longpaths) -join '') -ne 'true') { git config --local core.longpaths true }
    $gitDir = (git rev-parse --absolute-git-dir) -join ''
    foreach ($s in 'MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-merge', 'rebase-apply') {
        if (Test-Path (Join-Path $gitDir $s)) { Fail "a merge or rebase in $cfg is not finished. Finish it first: a half-merged rules file must not be saved." }
    }
    # A backup that already holds settings, and a home that never took part in it (a reinstalled Windows, a
    # config folder cloned by hand): mirroring now would replace the good copy with a nearly empty one.
    if (-not (Test-KnownHome $cfg $TargetHome) -and (git ls-files -- backup/claude backup/codex | Select-Object -First 1)) {
        Fail "this computer has not been restored from this backup yet, so saving now could replace the good copy. Run once: pwsh -File `"$(Join-Path $playbook 'scripts\restore.ps1')`" -ConfigDir `"$cfg`" (it overwrites nothing here)."
    }
    $installRecords = Get-InstallRecords $cfg $TargetHome
    # changes made while this run copies files must still be newer than the stamp it leaves
    $runStartUtc = (Get-Date).ToUniversalTime()

    # 3. Refuse to mirror from an incomplete home: a mirrored folder that exists in the backup
    #    but is missing at home means a broken or half-restored machine.
    if (-not (Test-Path $src) -and (Test-Path $dst)) { Fail "~/.claude is missing; not mirroring (restore incomplete?)" }
    foreach ($d in $dirs)  { if (-not (Test-Path (Join-Path $src $d)) -and (Test-Path (Join-Path $dst $d))) { Fail "~/.claude/$d is missing; not mirroring (restore incomplete?)" } }
    foreach ($d in $cdirs) { if ((Test-Path $csrc) -and -not (Test-Path (Join-Path $csrc $d)) -and (Test-Path (Join-Path $cdst $d))) { Fail "~/.codex/$d is missing; not mirroring (restore incomplete?)" } }

    # 4. Mirror Claude config.
    if (Test-Path $src) {
        New-Item -ItemType Directory -Force $dst | Out-Null
        foreach ($f in $files) {
            $from = Join-Path $src $f; $to = Join-Path $dst $f
            if (Test-Held $from) { continue }
            if ($f -eq 'settings.json' -and (Test-Path $from)) {
                $safe = Get-SettingsForBackup ([IO.File]::ReadAllText($from))
                if ($safe.Left.Count) {
                    [IO.File]::WriteAllText($to, $safe.Text, [Text.UTF8Encoding]::new($false))
                    foreach ($name in $safe.Left) { $notSaved.Add("~/.claude/settings.json: env.$name is left out, its name says it is a key or password. Copies saved before this rule may still hold it in this repository's history") }
                    continue
                }
            }
            if (Test-Path $from) { Copy-Item $from $to -Force } elseif (Test-Path $to) { Remove-Item $to -Force }
        }
        foreach ($d in $dirs) {
            $from = Join-Path $src $d
            if (Test-Path $from) { Sync-Files $from (Join-Path $dst $d) @(Get-RealFiles $from) }
        }
    }

    # 5. Mirror Codex config (filtered config.toml).
    if (Test-Path $csrc) {
        New-Item -ItemType Directory -Force $cdst | Out-Null
        foreach ($f in $cfiles) {
            $from = Join-Path $csrc $f; $to = Join-Path $cdst $f
            if (Test-Held $from) { continue }
            if (Test-Path $from) { Copy-Item $from $to -Force } elseif (Test-Path $to) { Remove-Item $to -Force }
        }
        foreach ($d in $cdirs) {
            $from = Join-Path $csrc $d
            if (Test-Path $from) { Sync-Files $from (Join-Path $cdst $d) @(Get-RealFiles $from) }
        }
        $toml = Join-Path $csrc 'config.toml'
        if ((Test-Path $toml) -and -not (Test-Held $toml)) { [IO.File]::WriteAllText((Join-Path $cdst 'config.filtered.toml'), (Get-FilteredCodexConfig $toml), [Text.UTF8Encoding]::new($false)) }
    }

    # 5b. Mirror Claude memory per project key. A key missing at home is kept, never deleted from
    #     here: it may come from another machine or an archived project.
    foreach ($m in Get-MemoryDirs) {
        Sync-Files $m.Path (Join-Path $mdst $m.Key) @(Get-RealFiles $m.Path)
    }

    # 5b2. The person's own skills, commands, hook scripts... and loose scripts in ~/.claude (a status
    #      line, for example). A folder missing at home keeps its copy, like a memory key.
    foreach ($o in Get-OwnFolders) {
        $from = Join-Path $TargetHome $o.Home
        if (Test-Path $from) { Sync-Own $from (Join-Path $cfg "backup\$($o.Backup)") ("~/$($o.Home)" -replace '\\', '/') @(Get-OwnItems $from) }
    }
    if (Test-Path $src) { Sync-Own $src (Join-Path $dst 'scripts') '~/.claude' @(Get-LooseScripts) }
    $nsText = "# What this backup does not hold`n`nWritten by backup.ps1; restore.ps1 prints it.`n`n" +
        "- MCP servers added with ``claude mcp add``: they live in ~/.claude.json, which also holds account data`n- Antigravity's settings and MCP servers (~/.gemini)`n- skills and agents that are links into other repositories, and plugins: add them to my/restore.extra.ps1`n" +
        (($notSaved | Sort-Object | ForEach-Object { "- $_`n" }) -join '')
    $nsFile = Join-Path $cfg 'backup\not-saved.md'
    if (-not (Test-Path $nsFile) -or ([IO.File]::ReadAllText($nsFile) -replace "`r`n", "`n") -cne $nsText) {
        New-Item -ItemType Directory -Force (Split-Path $nsFile) | Out-Null
        [IO.File]::WriteAllText($nsFile, $nsText, [Text.UTF8Encoding]::new($false))
    }

    # 5c. Where this backup came from, so a restore can rewrite machine paths. Rewritten only when
    #     the content differs (no empty commits).
    $machineJson = ([ordered]@{
        home        = ((Get-FullPath $TargetHome) -replace '\\', '/')
        playbookDir = ($playbook -replace '\\', '/')
        configDir   = ($cfg -replace '\\', '/')
    } | ConvertTo-Json) -replace "`r`n", "`n"
    $machineJson = $machineJson.TrimEnd() + "`n"
    $machineFile = Join-Path $cfg 'backup\machine.json'
    $machineOld = if (Test-Path $machineFile) { ([IO.File]::ReadAllText($machineFile) -replace "`r`n", "`n") } else { $null }
    if ($machineOld -ne $machineJson) {
        New-Item -ItemType Directory -Force (Split-Path $machineFile) | Out-Null
        [IO.File]::WriteAllText($machineFile, $machineJson, [Text.UTF8Encoding]::new($false))
    }

    # 5d. Something has changed, so the map of the setup in README.md may be old: a new skill, another model, a line in my/.
    #     Only when the map is in use; it never stops a backup.
    if (Test-Path -LiteralPath (Join-Path $cfg 'setup-map.svg')) { try { $null = & (Join-Path $playbook 'scripts\map.ps1') -TargetHome $TargetHome -ConfigDir $cfg *>&1 } catch { } }

    # 6. Stage everything not ignored, then never commit a secret: scan every added line of the
    #    staged change, in any file.
    $addOut = (@(git add -A 2>&1) | Where-Object { "$_" -notmatch 'LF will be replaced|CRLF will be replaced' }) -join ' '
    if ($LASTEXITCODE -ne 0) { Fail "git add failed ($LASTEXITCODE): $addOut" }
    if ($addOut -match 'Filename too long') { git reset -q; Fail "a path is too long for git, so that file would be missing: $addOut" }
    $hits = @(Find-Secrets @('--cached'))
    if ($hits) {
        git reset -q
        "Backup blocked $(Get-Date -Format s): possible secret at $((@($hits | Select-Object -Unique -First 20)) -join ', '). If one is a reviewed false positive, add the text sync-allow-secret to that line." | Set-Content $blocked
        Fail "blocked: possible secret, see .sync-blocked"
    }
    Remove-Item $blocked -ErrorAction SilentlyContinue

    $deleted = @(git diff --cached --name-only --diff-filter=D)
    # one skill is one item, however many files it has
    $ownRoots = @(Get-OwnFolders | ForEach-Object { 'backup/' + ($_.Backup -replace '\\', '/') + '/' })
    $deletedItems = @($deleted | ForEach-Object { $p = $_; $r = $ownRoots | Where-Object { $p.StartsWith($_) } | Select-Object -First 1; if ($r) { $r + ($p.Substring($r.Length) -split '/')[0] } else { $p } } | Select-Object -Unique)
    if ($deletedItems.Count -gt $maxDeletes) {
        git reset -q
        Fail "refused: this run would delete $($deletedItems.Count) saved items (first: $($deletedItems[0])). If they are missing by mistake, put them back at home. If they were removed on purpose, confirm it once by hand: git -C `"$cfg`" add -A; git -C `"$cfg`" commit -m cleanup"
    }

    # 7. Commit. A change to the backup that nobody described gets an automatic DEVLOG entry.
    $changed = @(git diff --cached --name-only)
    if ($changed.Count -gt 0) {
        $backupChanged = @($changed | Where-Object { $_ -like 'backup/*' })
        $devlogEdited  = $changed -contains $devlogRel
        $logWorthy = @($backupChanged | Where-Object { $_ -notin 'backup/machine.json', 'backup/not-saved.md' })   # these records alone are not worth a log entry
        if ($logWorthy.Count -gt 0 -and -not $devlogEdited -and (Test-Path $devlog)) {
            $entry = "## $(Get-Date -Format 'yyyy-MM-dd HH:mm') - auto-sync`n`nChanged: $(($logWorthy | ForEach-Object { '`' + $_ + '`' }) -join ', ').`nNo description was written for this change (made outside a Claude session, or Claude did not log it).`n"
            $text = [IO.File]::ReadAllText($devlog)
            if ($text -match '<!-- entries -->') {
                $text = $text -replace '(<!-- entries -->\r?\n)', "`$1`n$entry"
            } elseif ($text -match '(?m)^## ') {
                $text = [regex]::new('(?m)^## ').Replace($text, "$entry`n## ", 1)
            } else {
                $text = $text.TrimEnd() + "`n`n$entry"
            }
            [IO.File]::WriteAllText($devlog, $text, [Text.UTF8Encoding]::new($false))
            git add -- $devlogRel
            if ($LASTEXITCODE -ne 0) { Fail "git add DEVLOG failed ($LASTEXITCODE)" }
        }
        $names = ($backupChanged | ForEach-Object { Split-Path $_ -Leaf } | Select-Object -Unique -First 12) -join ', '
        $other = @($changed | Where-Object { $_ -notlike 'backup/*' } | ForEach-Object { ($_ -split '/')[0] } | Select-Object -Unique) -join ', '
        $msg = if ($names) { "backup: $names" } elseif ($other) { "backup: $other" } else { 'backup' }
        # a fresh machine has no git name and email yet (signing in with gh does not set them)
        $ident = @()
        if (-not ((git config user.email) -join '') -or -not ((git config user.name) -join '')) { $ident = @('-c', 'user.name=agent-playbook backup', '-c', 'user.email=backup@agent-playbook.invalid') }
        $commitOut = (git @ident commit -q -m $msg 2>&1) -join ' '
        if ($LASTEXITCODE -ne 0) { Fail "git commit failed ($LASTEXITCODE): $commitOut" }
    }

    # 8. Push whatever is not on the remote yet (also retries an earlier failed run).
    if (-not $NoPush) {
        $ahead = git rev-list --count '@{u}..HEAD' 2>$null
        $noUpstream = $LASTEXITCODE -ne 0
        if ($noUpstream -or [int]$ahead -gt 0) {
            # every commit about to leave, also ones made by hand, gets the same secret scan, one by one;
            # with no upstream yet the whole history leaves
            $range = if ($noUpstream) { @('HEAD') } else { @('@{u}..HEAD') }
            $outHits = @(Find-Secrets $range -PerCommit)
            if ($outHits) {
                "Push blocked $(Get-Date -Format s): possible secret in unpushed commits at $((@($outHits | Select-Object -Unique -First 20)) -join ', ')" | Set-Content $blocked
                Fail "blocked: possible secret in commits that are not pushed yet, see .sync-blocked. A later commit does not help, each one is checked. Take them back without losing files: git -C `"$cfg`" reset --soft '@{u}'; then remove the key (or, for a false alarm, put sync-allow-secret on that line) and run the backup again."
            }
            # a dead connection ends by itself instead of holding the lock
            $out = (git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60 push -q -u origin HEAD 2>&1) -join ' '
            if ($LASTEXITCODE -ne 0) {
                if ($out -match 'fetch first|non-fast-forward') { $out = "GitHub has changes this computer does not (another computer pushed?). Run: git -C `"$cfg`" pull --rebase. $out" }
                Fail "git push failed: $out"
            }
        }
    }

    # 9. Success: move the stamp and clear any earlier failure.
    Remove-Item $failed, $guardFailed, (Join-Path $noteDir 'backup-told-failure') -ErrorAction SilentlyContinue
    if ($heldFiles.Count) { Send-Note "$(@($heldFiles | Select-Object -Unique).Count) file(s) wait for a decision after a restore, and their changes are not saved until then: $(@($heldFiles | Select-Object -Unique -First 5) -join ', '). Next to each is <name>.from-backup with the old computer's version. Merge what is needed and delete the .from-backup file." 'held' }
    else { Remove-Item (Join-Path $noteDir 'backup-told-held') -ErrorAction SilentlyContinue }
    New-Item -ItemType File -Force $stamp | Out-Null
    if (-not (Test-Path -LiteralPath $homeStamp)) { New-Item -ItemType Directory -Force $noteDir | Out-Null; Set-Content -LiteralPath $homeStamp $cfg }
    (Get-Item $stamp).LastWriteTimeUtc = $runStartUtc
}
catch {
    Fail "unexpected error: $($_.Exception.Message)"
}
finally {
    $lockHandle.Close()
}
