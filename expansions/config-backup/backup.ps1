# Backs up your Claude Code and Codex user config into your private config repository: copies by an
# allow-list, mirrors Claude's per-project memory, scans for secrets, records unlogged changes in
# the config folder's DEVLOG (my/DEVLOG.md, else DEVLOG.md at its root), commits and pushes.
# One direction only: home -> config repo. Runs as a Stop hook after every turn, so it exits fast
# when nothing changed.
#   pwsh -File backup.ps1 [-Force] [-NoPush] [-TargetHome <folder>] [-ConfigDir <folder>]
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
# - On failure it writes <config>/.sync-failed (a status line can show it); the next run retries.
param([switch]$Force, [switch]$NoPush, [string]$TargetHome = $HOME, [string]$ConfigDir)
$ErrorActionPreference = 'Stop'
$env:GIT_TERMINAL_PROMPT = '0'; $env:GCM_INTERACTIVE = 'never'   # a hook must never wait for a password prompt
if (-not $IsWindows) { [Console]::Error.WriteLine('backup.ps1: Windows only for now (the push lock is installed without +x elsewhere).'); exit 1 }
$here = $PSScriptRoot
. (Join-Path $here '..\..\scripts\lib\config.ps1')

function Stop-Guard([string]$why) {
    [Console]::Error.WriteLine("backup.ps1: STOP - $why")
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
        exit 1
    }
    exit 0
}

$top = (git -C $cfg rev-parse --show-toplevel 2>$null) -join ''
if ($LASTEXITCODE -ne 0 -or -not $top -or (Get-FullPath $top) -ine $cfg) {
    Stop-Guard "$cfg is not the root of a git repository. Run expansions/config-backup/make-private-repo.ps1 first."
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
$secretPattern = 'ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|(?<![A-Za-z0-9_-])sk-ant-[A-Za-z0-9-]{10,}|(?<![A-Za-z0-9_-])sk-[A-Za-z0-9]{32,}|(?<![A-Za-z0-9])AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|eyJhbGciOi[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{20,}\.|sb_secret_[A-Za-z0-9_-]{10,}|sbp_[A-Za-z0-9]{20,}|postgres(ql)?://[^:\s/]+:[^@\s]{6,}@|vercel_[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{35}|xox[abprs]-[A-Za-z0-9-]{10,}|npm_[A-Za-z0-9]{36}|glpat-[A-Za-z0-9_-]{20,}|[sr]k_live_[A-Za-z0-9]{20,}|(?i)bearer\s+[A-Za-z0-9._~+/-]{24,}|(?i)(api[_-]?key|secret|token|passw(or)?d)["'']?\s*[=:]\s*["'']?(?!process\.env|os\.environ|env\.|\$\{|\$env:)(?=[A-Za-z0-9_+/=.-]*\d)(?=[A-Za-z0-9_+/=.-]*[A-Za-z])[A-Za-z0-9_+/=.-]{24,}|(?i)--(api[_-]?key|token|secret|password)["'',\s=]+["'']?(?=[A-Za-z0-9_+/=.-]*\d)[A-Za-z0-9_+/=.-]{16,}'
# Values that can hold credentials never leave the machine: MCP server env / header tables and any
# key named like a token, secret, password or API key (a *_env_var key only names a variable).
$csecretTable = '^\s*\[(mcp_servers|model_providers)\.[^\]]+\.(env|http_headers|env_http_headers|query_params)\]'
$csecretKey   = '(?i)^\s*("?)(env|http_headers|env_http_headers|query_params|[A-Za-z0-9_.-]*(token|secret|password|passwd|api[_-]?key|authorization|credential)[A-Za-z0-9_.-]*|(env|http_headers)\.[A-Za-z0-9_.-]+)\1\s*=|(?i)^\s*args\s*=.*--(api[_-]?key|token|secret|password)'

function Fail([string]$why) {
    "$(Get-Date -Format s) $why" | Set-Content $failed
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
            if ($l -cmatch $secretPattern -and $l -notmatch 'sync-allow-secret') { $hits += "${file}:$n" }
            $n++
        }
    }
    $hits
}

function Get-FilteredCodexConfig([string]$path) {
    $keep = $true; $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in [IO.File]::ReadAllLines($path)) {
        if ($line -match '^\s*\[') { $keep = -not ($line -match $cdrop -or $line -match $csecretTable) }
        elseif ($line -match '^\s*notify\s*=') { continue }
        elseif ($line -match $csecretKey -and $line -notmatch '(?i)^\s*"?[A-Za-z0-9_]*_env_var"?\s*=') { continue }
        if ($keep) { $out.Add($line) }
    }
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

# Claude memory: ~/.claude/projects/<key>/memory/*.md -> backup/memory/<key>/.
# Copies a folder tree but skips links (junctions, symlinks): a linked folder or file points into
# another repository (for example a skill repo's agents) and is restored by whatever made the link.
function Copy-TreeNoLinks([string]$from, [string]$to) {
    New-Item -ItemType Directory -Force $to | Out-Null
    foreach ($e in Get-ChildItem -LiteralPath $from -Force) {
        if ($e.LinkType) { continue }   # junctions and symlinks; cloud placeholder files are real files
        $dst = Join-Path $to $e.Name
        if ($e.PSIsContainer) { Copy-TreeNoLinks $e.FullName $dst } else { Copy-Item -LiteralPath $e.FullName -Destination $dst -Force }
    }
}
function Get-MemoryDirs {
    $p = Join-Path $src 'projects'
    if (-not (Test-Path $p)) { return @() }
    @(Get-ChildItem $p -Directory | ForEach-Object { $m = Join-Path $_.FullName 'memory'; if (Test-Path $m) { [pscustomobject]@{ Key = $_.Name; Path = $m } } })
}

# 1. Fast exit: nothing under the allow-list touched since the last good sync, nothing else
#    changed in the repo, and no failed run to retry.
if (-not $Force -and -not (Test-Path $failed) -and (Test-Path $stamp)) {
    $last = (Get-Item $stamp).LastWriteTimeUtc
    $c = New-Object System.Collections.Generic.List[object]
    foreach ($f in $files)  { $p = Join-Path $src $f;  if (Test-Path $p) { $c.Add((Get-Item $p)) } }
    foreach ($d in $dirs)   { $p = Join-Path $src $d;  if (Test-Path $p) { $c.Add((Get-Item $p)); Get-ChildItem $p -File -Recurse | ForEach-Object { $c.Add($_) } } }
    foreach ($f in $cfiles + 'config.toml') { $p = Join-Path $csrc $f; if (Test-Path $p) { $c.Add((Get-Item $p)) } }
    foreach ($d in $cdirs)  { $p = Join-Path $csrc $d; if (Test-Path $p) { Get-ChildItem $p -File -Recurse | ForEach-Object { $c.Add($_) } } }
    foreach ($m in Get-MemoryDirs) { $c.Add((Get-Item $m.Path)); Get-ChildItem $m.Path -File | ForEach-Object { $c.Add($_) } }
    if (-not ($c | Where-Object { $_.LastWriteTimeUtc -gt $last })) {
        $dirty = git -C $cfg --no-optional-locks status --porcelain
        if ($LASTEXITCODE -eq 0 -and -not $dirty) { exit 0 }
    }
}

# 2. One run at a time (several sessions can finish a turn together).
try { $lockHandle = [IO.File]::Open($lock, 'OpenOrCreate', 'ReadWrite', 'None') } catch { exit 0 }
try {
    Set-Location $cfg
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
            if (Test-Path $from) { Copy-Item $from $to -Force } elseif (Test-Path $to) { Remove-Item $to -Force }
        }
        foreach ($d in $dirs) {
            $from = Join-Path $src $d; $to = Join-Path $dst $d
            if (Test-Path $to) { Remove-Item $to -Recurse -Force }
            if (Test-Path $from) { Copy-TreeNoLinks $from $to }
        }
    }

    # 5. Mirror Codex config (filtered config.toml).
    if (Test-Path $csrc) {
        New-Item -ItemType Directory -Force $cdst | Out-Null
        foreach ($f in $cfiles) {
            $from = Join-Path $csrc $f; $to = Join-Path $cdst $f
            if (Test-Path $from) { Copy-Item $from $to -Force } elseif (Test-Path $to) { Remove-Item $to -Force }
        }
        foreach ($d in $cdirs) {
            $from = Join-Path $csrc $d; $to = Join-Path $cdst $d
            if (Test-Path $to) { Remove-Item $to -Recurse -Force }
            if (Test-Path $from) { Copy-TreeNoLinks $from $to }
        }
        $toml = Join-Path $csrc 'config.toml'
        if (Test-Path $toml) { [IO.File]::WriteAllText((Join-Path $cdst 'config.filtered.toml'), (Get-FilteredCodexConfig $toml), [Text.UTF8Encoding]::new($false)) }
    }

    # 5b. Mirror Claude memory per project key. A key missing at home is kept, never deleted from
    #     here: it may come from another machine or an archived project.
    foreach ($m in Get-MemoryDirs) {
        $to = Join-Path $mdst $m.Key
        if (Test-Path $to) { Remove-Item $to -Recurse -Force }
        New-Item -ItemType Directory -Force $to | Out-Null
        Get-ChildItem $m.Path -File | Copy-Item -Destination $to -Force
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

    # 6. Stage everything not ignored, then never commit a secret: scan every added line of the
    #    staged change, in any file.
    git add -A
    if ($LASTEXITCODE -ne 0) { Fail "git add failed ($LASTEXITCODE)" }
    $hits = @(Find-Secrets @('--cached'))
    if ($hits) {
        git reset -q
        "Backup blocked $(Get-Date -Format s): possible secret at $((@($hits | Select-Object -Unique -First 20)) -join ', '). If one is a reviewed false positive, add the text sync-allow-secret to that line." | Set-Content $blocked
        Fail "blocked: possible secret, see .sync-blocked"
    }
    Remove-Item $blocked -ErrorAction SilentlyContinue

    $deleted = @(git diff --cached --name-only --diff-filter=D)
    if ($deleted.Count -gt $maxDeletes) {
        git reset -q
        Fail "refused: this run would delete $($deleted.Count) tracked files (first: $($deleted[0])). Check the home folders, then run with the files restored."
    }

    # 7. Commit. A change to the backup that nobody described gets an automatic DEVLOG entry.
    $changed = @(git diff --cached --name-only)
    if ($changed.Count -gt 0) {
        $backupChanged = @($changed | Where-Object { $_ -like 'backup/*' })
        $devlogEdited  = $changed -contains $devlogRel
        $logWorthy = @($backupChanged | Where-Object { $_ -ne 'backup/machine.json' })   # the machine record alone is not worth a log entry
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
        git commit -q -m $msg
        if ($LASTEXITCODE -ne 0) { Fail "git commit failed ($LASTEXITCODE)" }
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
                Fail "blocked: possible secret in unpushed commits, see .sync-blocked"
            }
            $out = git push -q -u origin HEAD 2>&1
            if ($LASTEXITCODE -ne 0) { Fail "git push failed: $($out -join ' ')" }
        }
    }

    # 9. Success: move the stamp and clear any earlier failure.
    Remove-Item $failed -ErrorAction SilentlyContinue
    New-Item -ItemType File -Force $stamp | Out-Null
    (Get-Item $stamp).LastWriteTimeUtc = $runStartUtc
}
catch {
    "$(Get-Date -Format s) unexpected error: $($_.Exception.Message)" | Set-Content $failed
    exit 1
}
finally {
    $lockHandle.Close()
}
