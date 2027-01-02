# Checks expansions/config-backup (backup.ps1, make-private-repo.ps1's lock, pre-push) against a throwaway
# home, throwaway config repos and local bare repos. Nothing touches the real home, the real config
# folder or GitHub, and nothing is created inside the real playbook clone.
# Run by CI and by hand: pwsh -File tests/config-backup.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$backup = Join-Path $repo 'expansions\config-backup\backup.ps1'
$prePush = Join-Path $repo 'expansions\config-backup\pre-push'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-bk-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeDir = Join-Path $root 'home'
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function GitC([string]$dir, [string[]]$a) { $r = git -C $dir @a 2>&1; $script:gitCode = $LASTEXITCODE; $r }

# Runs a backup.ps1 (default: the real one) in a child pwsh; returns the exit code, output in $script:out.
function Run-Backup([string]$cfg, [string[]]$extra = @(), [string]$script = $backup) {
    $script:out = (pwsh -NoProfile -NonInteractive -File $script -ConfigDir $cfg -TargetHome $homeDir @extra 2>&1 | Out-String)
    $LASTEXITCODE
}
function Head([string]$dir) { (git -C $dir rev-parse HEAD 2>$null) -join '' }
function Commits([string]$dir) { [int]((git -C $dir rev-list --count HEAD 2>$null) -join '') }

# A config folder like the one init-config.ps1 makes, as a git repo with a local bare origin.
function New-Config([string]$name, [string]$originUrl = $null, [bool]$withLock = $true) {
    $cfg = Join-Path $root $name
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $cfg -TargetHome (Join-Path $root "home-$name") | Out-Null
    git -C $cfg init -q
    git -C $cfg config user.name tester
    git -C $cfg config user.email tester@example.invalid
    $bare = Join-Path $root "$name-origin.git"
    git init -q --bare $bare
    git -C $cfg remote add origin $(if ($originUrl) { $originUrl } else { $bare })
    git -C $cfg config agentplaybook.allowLocalRemote true   # opt-in: the tests push to local bare repos
    if ($withLock) {
        $hp = Join-Path $cfg '.git\hooks\pre-push'
        New-Item -ItemType Directory -Force (Split-Path $hp) | Out-Null
        [IO.File]::WriteAllText($hp, ([IO.File]::ReadAllText($prePush) -replace "`r", ''), [Text.UTF8Encoding]::new($false))
    }
    [pscustomobject]@{ Cfg = $cfg; Bare = $bare }
}

# the real clone must come out of this test exactly as it went in
$cloneBefore = (git -C $repo status --porcelain --untracked-files=all) -join "`n"

try {
    # throwaway home
    New-Item -ItemType Directory -Force (Join-Path $homeDir '.claude\agents'), (Join-Path $homeDir '.codex') | Out-Null
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"theme":"dark"}'
    Set-Content (Join-Path $homeDir '.claude\agents\x.md') 'agent x'
    $linkTarget = Join-Path $root 'skill-repo-agents'; New-Item -ItemType Directory -Force $linkTarget | Out-Null; Set-Content (Join-Path $linkTarget 'y.md') 'agent y from a skill repo'
    New-Item -ItemType Junction -Path (Join-Path $homeDir '.claude\agents\linked') -Target $linkTarget | Out-Null
    New-Item -ItemType Directory -Force (Join-Path $homeDir '.claude\projects\p1\memory') | Out-Null
    Set-Content (Join-Path $homeDir '.claude\projects\p1\memory\note.md') 'remember one'
    Set-Content (Join-Path $homeDir '.claude\.credentials.json') '{"note":"must never be copied"}'
    Set-Content (Join-Path $homeDir '.codex\auth.json') '{"note":"must never be copied"}'
    Set-Content (Join-Path $homeDir '.codex\config.toml') "model = `"m1`"`n[desktop]`nwindow = 1`n[mcp_servers.s.env]`nSOME = `"v`"`n[mcp_servers.t]`nargs = [`n  `"--api-key`",`n  `"plain-MULTI-VALUE`", # ]`n]`n[mcp_servers.u]`nargs = [`n  `"-y`",`n  `"pkg[KEPT]`",`n]`n[features]`nfast = true"

    $t = New-Config 'cfg'; $cfg = $t.Cfg; $bare = $t.Bare
    $claudeCopy = Join-Path $cfg 'backup\claude'

    # --- main flow ---
    Check ((Run-Backup $cfg) -eq 0) 'first run exits 0'
    Check ((Test-Path (Join-Path $claudeCopy 'settings.json')) -and (Test-Path (Join-Path $claudeCopy 'agents\x.md'))) 'first run copies settings.json and agents/'
    $toml = Join-Path $cfg 'backup\codex\config.filtered.toml'
    Check ((Test-Path $toml) -and (Get-Content $toml -Raw) -match 'model' -and (Get-Content $toml -Raw) -match 'fast' -and (Get-Content $toml -Raw) -notmatch 'desktop|window|SOME') 'codex config.toml is filtered (app section and MCP env table dropped)'
    $filtered = if (Test-Path $toml) { Get-Content $toml -Raw }
    Check ($filtered -notmatch 'api-key|MULTI-VALUE' -and $filtered -match '(?s)args = \[\s*"-y",\s*"pkg\[KEPT\]",\s*\]') 'codex args over several lines: dropped whole with a secret option, kept without one'
    Check (-not (Test-Path (Join-Path $cfg 'backup\claude\.credentials.json')) -and -not (Test-Path (Join-Path $cfg 'backup\codex\auth.json')) -and -not (Get-ChildItem (Join-Path $cfg 'backup') -Recurse -File | Where-Object { $_.Name -match 'credentials|auth' })) 'credentials are never copied'
    Check ((Commits $cfg) -ge 1 -and (GitC $cfg @('log', '-1', '--format=%s')) -match '^backup:') 'first run commits'
    Check ((Head $cfg) -eq (Head $bare) -and (Head $cfg)) 'first run pushes to the bare origin'
    Check (-not (Test-Path (Join-Path $cfg '.sync-failed')) -and (Test-Path (Join-Path $cfg '.last-sync'))) 'success leaves no .sync-failed, but a stamp'
    Check (-not ((git -C $cfg status --porcelain) -match 'sync')) 'marker files stay out of git status'
    Check ((Get-Content (Join-Path $cfg 'backup\memory\p1\note.md') -Raw) -match 'remember one') 'Claude memory is mirrored to backup/memory/<key>'
    Check (-not (Test-Path (Join-Path $claudeCopy 'agents\linked'))) 'a linked folder inside agents/ (junction) is not backed up'
    $mj = Get-Content (Join-Path $cfg 'backup\machine.json') -Raw | ConvertFrom-Json
    Check ($mj.home -eq ($homeDir -replace '\\', '/') -and $mj.configDir -eq ($cfg -replace '\\', '/') -and $mj.playbookDir -eq ($repo -replace '\\', '/')) 'backup/machine.json records home, playbook clone and config folder (forward slashes)'

    $h1 = Head $cfg
    Check ((Run-Backup $cfg) -eq 0 -and (Head $cfg) -eq $h1) 'second run, no change: no commit'
    Check ((Run-Backup $cfg @('-Force')) -eq 0 -and (Head $cfg) -eq $h1) 'forced run, no change: machine.json is not rewritten, no empty commit'

    # the map of the setup follows what changed in the home folder
    $pointer = Join-Path $homeDir '.agent-playbook\config.json'; New-Item -ItemType Directory -Force (Split-Path $pointer) | Out-Null
    @{ playbookDir = $repo; configDir = $cfg } | ConvertTo-Json | Set-Content $pointer
    & (Join-Path $repo 'scripts\map.ps1') -TargetHome $homeDir -ConfigDir $cfg | Out-Null
    $null = Run-Backup $cfg
    New-Item -ItemType Directory -Force (Join-Path $homeDir '.claude\skills\late-skill') | Out-Null; Set-Content (Join-Path $homeDir '.claude\skills\late-skill\SKILL.md') "---`nname: late-skill`ndescription: Comes later.`n---"
    Check ((Run-Backup $cfg) -eq 0 -and ((git -C $cfg show HEAD:README.md) -join "`n") -match 'late-skill \| Comes later\.') 'a new skill is in the map after the next answer, without an install'
    $h1 = Head $cfg
    Check ((Run-Backup $cfg @('-Force')) -eq 0 -and (Head $cfg) -eq $h1) 'and the map alone makes no new commit'
    Remove-Item (Join-Path $homeDir '.claude\skills') -Recurse; Remove-Item $pointer, (Join-Path $cfg 'setup-map.svg'), (Join-Path $cfg 'README.md'); $null = Run-Backup $cfg; $h1 = Head $cfg

    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"theme":"light"}'
    Check ((Run-Backup $cfg) -eq 0 -and (Head $cfg) -ne $h1) 'changed settings.json: new commit'
    $devlog = Get-Content (Join-Path $cfg 'my\DEVLOG.md') -Raw
    Check ($devlog -match '## \d{4}-\d\d-\d\d \d\d:\d\d - auto-sync' -and $devlog -match 'backup/claude/settings\.json') 'changed settings.json: DEVLOG gets an auto-sync entry'
    Check ($devlog.IndexOf('auto-sync') -lt $devlog.IndexOf('Created from agent-playbook')) 'the entry goes above older entries (no marker in the file)'
    Check ((Head $cfg) -eq (Head $bare)) 'the change is pushed'

    # with an <!-- entries --> marker the entry goes right under it
    $dl = Join-Path $cfg 'my\DEVLOG.md'
    Set-Content $dl ("# Log`n`n<!-- entries -->`n`n## 2020-01-01 - old`n") -NoNewline
    Check ((Run-Backup $cfg @('-Force')) -eq 0) 'marker variant: a hand-edited DEVLOG is committed as it is (no auto entry)'
    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"theme":"blue"}'
    Check ((Run-Backup $cfg) -eq 0) 'marker variant: run ok'
    $devlog = Get-Content $dl -Raw
    Check ($devlog -match '(?s)<!-- entries -->\s*## [\d-]+ [\d:]+ - auto-sync.*## 2020-01-01 - old') 'with <!-- entries -->: entry sits under the marker, above old entries'

    # --- secret scan ---
    $good = Head $cfg
    Start-Sleep -Milliseconds 1200
    $fake = 'ghp_' + ('a1B2c3D4e5' * 4).Substring(0, 36)
    Set-Content (Join-Path $homeDir '.claude\settings.json') "{`"env`":{`"X`":`"$fake`"}}"
    Check ((Run-Backup $cfg) -ne 0) 'fake token in settings.json: run fails'
    Check ((Head $cfg) -eq $good -and (Head $bare) -eq $good) 'fake token: nothing committed, nothing pushed'
    Check ((Test-Path (Join-Path $cfg '.sync-failed')) -and (Test-Path (Join-Path $cfg '.sync-blocked'))) 'fake token: .sync-failed and .sync-blocked written'
    Check (-not ((git -C $cfg diff --cached --name-only) -join '')) 'fake token: nothing left staged'
    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\settings.json') "{`"env`":{`"X`":`"$fake`"}} sync-allow-secret"
    Check ((Run-Backup $cfg) -eq 0) 'a line with sync-allow-secret is skipped by the scan'
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"theme":"dark"}'
    Check ((Run-Backup $cfg) -eq 0 -and -not (Test-Path (Join-Path $cfg '.sync-failed'))) 'after the fix: runs, .sync-failed cleared'

    # --- secret patterns ---
    # every value is put together here, so this file holds nothing that looks like a key
    . (Join-Path $repo 'expansions\config-backup\secrets.ps1')
    $a = 'a1B2c3D4e5' * 12; $h = '0123456789abcdef' * 4; $pw = 'Zq8!mR2vLp'
    $real = [ordered]@{
        'GitHub oauth token'    = 'gh' + 'o_' + $a.Substring(0, 36)
        'GitHub server token'   = 'gh' + 's_' + $a.Substring(0, 36)
        'OpenAI project key'    = 'sk-' + 'proj-' + $a.Substring(0, 30) + '_' + $a.Substring(0, 30)
        'OpenAI service key'    = 'sk-' + 'svcacct-' + $a.Substring(0, 60)
        'Anthropic key'         = 'sk-' + 'ant-api03-' + $a.Substring(0, 40)
        'Hugging Face token'    = 'hf' + '_' + $a.Substring(0, 34)
        'Groq key'              = 'gsk' + '_' + $a.Substring(0, 52)
        'AWS temporary key id'  = 'AS' + 'IA' + 'ABCDEFGH12345678'
        'Google OAuth secret'   = 'GOC' + 'SPX-' + $a.Substring(0, 28)
        'Telegram bot token'    = 'TELEGRAM_BOT_TOKEN=' + '123456789:' + 'AA' + $a.Substring(0, 33)
        'Stripe webhook secret' = 'whsec' + '_' + $a.Substring(0, 32)
        'SendGrid key'          = 'SG' + '.' + $a.Substring(0, 22) + '.' + $a.Substring(0, 43)
        'Slack webhook'         = 'https://hooks.slack' + '.com/services/T01234567/B01234567/' + $a.Substring(0, 24)
        'RSA private key'       = '-----BEGIN RSA ' + 'PRIVATE KEY-----'
        'OpenSSH private key'   = '-----BEGIN OPENSSH ' + 'PRIVATE KEY-----'
        'PGP private key'       = '-----BEGIN PGP ' + 'PRIVATE KEY BLOCK-----'
        'age private key'       = 'AGE-SECRET' + '-KEY-1' + ('QPZRY9X8' * 8)
        'postgres URL'          = 'postgresql://app:' + $pw + '@db.example.com:5432/x'
        'mongodb+srv URL'       = 'mongodb+srv://app:' + $pw + '@cluster0.example.net/x'
        'redis URL, no user'    = 'redis://:' + $pw + '@10.0.0.5:6379'
        'https URL'             = 'https://deploy:' + $pw + '@git.example.com/r.git'
        'ADO connection string' = 'Server=db.local;Database=x;User Id=sa;Password=' + $pw + ';'
        'Azure account key'     = 'AccountKey=' + $a.Substring(0, 86) + '=='
        'AWS secret access key' = 'AWS_SECRET_ACCESS_KEY=' + $a.Substring(0, 40)
        'AWS secret key, JSON'  = '"SecretAccessKey": "' + $a.Substring(0, 40) + '"'
        'URL, your- user name'  = 'https://your-team-bot:' + $pw + '@git.example.com/r.git'
        'ADO, your_ db name'    = 'Server=db;Database=your_db;Password=' + $pw + ';'
        'localhost, own password' = 'postgres://app:' + $pw + '@localhost:5432/db'
        'user as password, remote' = 'postgres://postgres:' + 'postgres@db.example.com/x'
        'placeholder beside a real key' = 'your_key or gh' + 'p_' + $a.Substring(0, 36)
    }
    $missed = @($real.Keys | Where-Object { -not (Test-SecretLine $real[$_]) })
    Check (-not $missed) "current token formats, private keys and connection strings are caught$(if ($missed) { " (missed: $($missed -join ', '))" })"
    $harmless = @(
        'gh' + 'p_' + ('x' * 36)
        'sk-' + 'proj-' + ('x' * 40)
        'sk-' + 'ant-your-key-here-000000'
        'AKIA' + 'IOSFODNN7EXAMPLE'
        'postgres://user:password@localhost:5432/db'
        'postgresql://postgres:[YOUR-PASSWORD]@db.example.co:5432/postgres'
        'postgres://app:${DB_PASSWORD}@db/x'
        'mysql://root:<password>@localhost/x'
        'redis://:$REDIS_PASSWORD@cache:6379'
        'mongodb+srv://app:%MONGO_PASS%@cluster0.example.net'
        'https://x-access-token:{token}@git.example.com/r.git'
        'http://localhost:3000/@vite/client'
        'Server=.;Database=x;Password=${DB_PASSWORD};'
        'Data Source=x;Password=<your password>;'
        'postgres://user:mypassword@localhost/db'
        'postgres://postgres:postgres@localhost:5432/db'
        'https://username:password123@example.com'
        'Server=x;Password=myPassword;'
        'AWS_SECRET_ACCESS_KEY=wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY'
        'const url = process.env.DATABASE_URL'
        'a Telegram token looks like 123456:ABC'
    )
    $alarms = @($harmless | Where-Object { Test-SecretLine $_ })
    Check (-not $alarms) "placeholders do not raise an alarm$(if ($alarms) { " ($($alarms -join ' | '))" })"
    $own = @(git -C $repo ls-files --cached --others --exclude-standard | Where-Object { Get-Content -LiteralPath (Join-Path $repo $_) | Where-Object { Test-SecretLine $_ } })
    Check (-not $own) "nothing in the playbook itself looks like a secret$(if ($own) { " ($($own -join ', '))" })"

    # a hit stops the push, and no message shows the value
    $hs = Head $cfg
    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\settings.json') ('{"db":"postgres://app:' + $pw + '@db.example.com/x"}')
    $code = Run-Backup $cfg
    $said = $script:out + (Get-Content (Join-Path $cfg '.sync-failed') -Raw) + (Get-Content (Join-Path $cfg '.sync-blocked') -Raw)
    Check ($code -ne 0 -and (Head $cfg) -eq $hs -and (Head $bare) -eq $hs) 'a connection string with a password stops the commit and the push'
    Check ($said -match 'settings\.json:1' -and -not $said.Contains($pw)) 'the messages name the file and line, never the secret'
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"theme":"dark"}'
    Check ((Run-Backup $cfg) -eq 0) 'clean again after the secret is removed'

    # --- restore in progress ---
    $h = Head $cfg
    Set-Content (Join-Path $cfg '.restore-in-progress') ''
    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"theme":"during-restore"}'
    Check ((Run-Backup $cfg @('-Force')) -eq 0 -and (Head $cfg) -eq $h -and (Get-Content (Join-Path $claudeCopy 'settings.json') -Raw) -notmatch 'during-restore') '.restore-in-progress: skips, copies nothing'
    Remove-Item (Join-Path $cfg '.restore-in-progress')
    # a marker older than an hour: a restore crashed -> .sync-failed and exit 1, nothing committed
    Set-Content (Join-Path $cfg '.restore-in-progress') ''
    (Get-Item (Join-Path $cfg '.restore-in-progress')).LastWriteTime = (Get-Date).AddHours(-2)
    Check ((Run-Backup $cfg @('-Force')) -eq 1 -and (Head $cfg) -eq $h -and (Get-Content (Join-Path $cfg '.sync-failed') -Raw) -match 'older than an hour') 'stale .restore-in-progress (2 h): .sync-failed written, exit 1, nothing committed'
    Remove-Item (Join-Path $cfg '.restore-in-progress')

    # --- delete guards ---
    Check ((Run-Backup $cfg) -eq 0) 'run after the restore marker is gone'
    $agents = Join-Path $homeDir '.claude\agents'
    Rename-Item $agents "$agents-away"
    $h = Head $cfg
    Check ((Run-Backup $cfg @('-Force')) -ne 0 -and (Head $cfg) -eq $h -and (Get-Content (Join-Path $cfg '.sync-failed') -Raw) -match 'missing') 'mirrored folder missing at home: refused'
    Rename-Item "$agents-away" $agents
    1..20 | ForEach-Object { Set-Content (Join-Path $agents "a$_.md") "agent $_" }
    Check ((Run-Backup $cfg @('-Force')) -eq 0) 'twenty new agents are backed up'
    $h = Head $cfg
    2..20 | ForEach-Object { Remove-Item (Join-Path $agents "a$_.md") }
    Check ((Run-Backup $cfg @('-Force')) -ne 0 -and (Head $cfg) -eq $h -and (Get-Content (Join-Path $cfg '.sync-failed') -Raw) -match 'refused') 'more than 15 deletions: refused, nothing committed'
    Check (-not ((git -C $cfg diff --cached --name-only) -join '')) 'delete guard leaves nothing staged'
    2..20 | ForEach-Object { Set-Content (Join-Path $agents "a$_.md") "agent $_" }
    Check ((Run-Backup $cfg @('-Force')) -eq 0 -and -not (Test-Path (Join-Path $cfg '.sync-failed'))) 'files back: runs, failure cleared'

    # --- memory: a change is picked up by the fast check; a key gone at home is kept ---
    $hm = Head $cfg
    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\projects\p1\memory\note.md') 'remember two'
    Check ((Run-Backup $cfg) -eq 0 -and (Head $cfg) -ne $hm -and (Get-Content (Join-Path $cfg 'backup\memory\p1\note.md') -Raw) -match 'two') 'a memory edit is committed without -Force'
    Remove-Item -Recurse -Force (Join-Path $homeDir '.claude\projects\p1')
    Check ((Run-Backup $cfg @('-Force')) -eq 0 -and (Test-Path (Join-Path $cfg 'backup\memory\p1\note.md'))) 'a memory key gone at home stays in the backup'

    # --- DEVLOG at the config root when my/ has none ---
    $t2 = New-Config 'cfgroot'; $c2 = $t2.Cfg
    Remove-Item (Join-Path $c2 'my\DEVLOG.md') -ErrorAction SilentlyContinue
    Set-Content (Join-Path $c2 'DEVLOG.md') "# Log`n`n<!-- entries -->`n`n## 2020-01-01 - old`n"
    Check ((Run-Backup $c2) -eq 0) 'root-DEVLOG config: first run ok'
    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"theme":"root-devlog"}'
    Check ((Run-Backup $c2) -eq 0 -and (Get-Content (Join-Path $c2 'DEVLOG.md') -Raw) -match '(?s)<!-- entries -->\s*## [\d-]+ [\d:]+ - auto-sync') 'without my/DEVLOG.md the auto entry goes to DEVLOG.md at the root'
    # --- -NoPush ---
    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"theme":"nopush"}'
    $hb = Head $bare
    Check ((Run-Backup $cfg @('-NoPush')) -eq 0 -and (Head $cfg) -ne $hb -and (Head $bare) -eq $hb) '-NoPush commits but does not push'
    Check ((Run-Backup $cfg) -eq 0 -and (Head $cfg) -eq (Head $bare)) 'the next normal run pushes what is ahead'

    # --- env entries named like a key never leave, however short; the rest of the file does ---
    Start-Sleep -Milliseconds 1200
    Set-Content (Join-Path $homeDir '.claude\settings.json') '{"env":{"MY_TOKEN":"short-1","CLAUDE_CODE_MAX_OUTPUT_TOKENS":"8000"},"theme":"env"}'
    $copy = { Get-Content (Join-Path $cfg 'backup\claude\settings.json') -Raw }
    Check ((Run-Backup $cfg) -eq 0 -and (& $copy) -notmatch 'short-1|MY_TOKEN' -and (& $copy) -match 'MAX_OUTPUT_TOKENS' -and (& $copy) -match '"env"') 'a short key in env is left out of the copy, a limit named TOKENS stays'
    $ns = Get-Content (Join-Path $cfg 'backup\not-saved.md') -Raw
    Check ($ns -match 'env\.MY_TOKEN' -and $ns -notmatch 'short-1') 'not-saved.md names the entry, not its value'
    Check ((Get-Content (Join-Path $homeDir '.claude\settings.json') -Raw) -match 'short-1') 'the file at home is untouched'

    # --- a backup that could not start shows in the status line until a run passes ---
    $lockFile = Join-Path $cfg '.git\hooks\pre-push'; $lockBytes = [IO.File]::ReadAllBytes($lockFile)
    function Status-Line {
        $old = $env:USERPROFILE; $env:USERPROFILE = $homeDir
        try { '{"cwd":"C:/x"}' | node (Join-Path $repo 'expansions\statusline\statusline.js') } finally { $env:USERPROFILE = $old }
    }
    Remove-Item $lockFile; $null = Run-Backup $cfg
    Remove-Item (Join-Path $cfg '.sync-failed') -ErrorAction SilentlyContinue   # leaves only ~/.agent-playbook/backup-failed
    Check ((Status-Line) -match 'backup failed') 'the status line shows a backup that could not start'
    [IO.File]::WriteAllBytes($lockFile, $lockBytes)
    Check ((Run-Backup $cfg) -eq 0 -and (Status-Line) -notmatch 'backup failed') 'the next good run clears it, also when nothing changed'

    # --- root guards: refuse, and write nothing into a foreign folder ---
    $pb = New-Config 'cfg-pb' 'https://example.invalid/someone/agent-playbook.git'
    Check ((Run-Backup $pb.Cfg) -eq 1 -and $script:out -match 'public playbook' -and -not (Test-Path (Join-Path $pb.Cfg 'backup')) -and -not (Test-Path (Join-Path $pb.Cfg '.sync-failed'))) 'guard: origin is an agent-playbook URL -> refused, nothing written'
    Check ((Commits $pb.Cfg) -eq 0) 'guard: origin playbook -> no commit'
    # -DryRun: should the check ever break, this test must not create a repository
    $r = pwsh -NoProfile -NonInteractive -File (Join-Path $repo 'expansions\config-backup\make-private-repo.ps1') -Name 'my-Agent-Playbook-config' -DryRun -ConfigDir $pb.Cfg -TargetHome $homeDir 2>&1 | Out-String
    Check ($LASTEXITCODE -eq 1 -and $r -match "without 'agent-playbook'" -and $r -notmatch 'would:|Creating') 'a repository name the backup would refuse is refused before anything is created'

    $nl = New-Config 'cfg-nolock' $null $false
    Check ((Run-Backup $nl.Cfg) -eq 1 -and $script:out -match 'pre-push lock' -and -not (Test-Path (Join-Path $nl.Cfg 'backup')) -and (Commits $nl.Cfg) -eq 0) 'guard: pre-push lock missing -> refused before copying'
    $crlf = New-Config 'cfg-crlf'
    [IO.File]::WriteAllText((Join-Path $crlf.Cfg '.git\hooks\pre-push'), ([IO.File]::ReadAllText($prePush) -replace "`n", "`r`n"), [Text.UTF8Encoding]::new($false))
    Check ((Run-Backup $crlf.Cfg) -eq 1 -and -not (Test-Path (Join-Path $crlf.Cfg 'backup'))) 'guard: a CRLF copy of the lock counts as missing'
    $edited = New-Config 'cfg-edited'
    Add-Content (Join-Path $edited.Cfg '.git\hooks\pre-push') 'exit 0'
    Check ((Run-Backup $edited.Cfg) -eq 1 -and -not (Test-Path (Join-Path $edited.Cfg 'backup'))) 'guard: an edited lock counts as missing'

    $nomy = Join-Path $root 'cfg-nomy'; New-Item -ItemType Directory -Force $nomy | Out-Null; git -C $nomy init -q
    Check ((Run-Backup $nomy) -eq 1 -and $script:out -match 'my/' -and -not (Test-Path (Join-Path $nomy 'backup'))) 'guard: no my/ -> refused'

    $notrepo = Join-Path $root 'cfg-norepo'
    & (Join-Path $repo 'scripts\init-config.ps1') -ConfigDir $notrepo -TargetHome (Join-Path $root 'home-norepo') | Out-Null
    Check ((Run-Backup $notrepo) -eq 1 -and $script:out -match 'git repository' -and -not (Test-Path (Join-Path $notrepo 'backup'))) 'guard: not a git repo -> refused'
    $sub = Join-Path $cfg 'nested'
    New-Item -ItemType Directory -Force (Join-Path $sub 'my') | Out-Null
    Check ((Run-Backup $sub) -eq 1 -and $script:out -match 'git repository' -and -not (Test-Path (Join-Path $sub 'backup'))) 'guard: a subfolder of another repo is not a repo root -> refused'

    # config folder inside a playbook clone: run a copy of the expansion from a fake clone, so the
    # real clone is never touched
    $fake = Join-Path $root 'fake-playbook'
    New-Item -ItemType Directory -Force (Join-Path $fake 'scripts'), (Join-Path $fake 'expansions') | Out-Null
    Copy-Item (Join-Path $repo 'scripts\lib') (Join-Path $fake 'scripts\lib') -Recurse
    Copy-Item (Join-Path $repo 'expansions\config-backup') (Join-Path $fake 'expansions\config-backup') -Recurse
    $inside = Join-Path $fake 'my-config'
    New-Item -ItemType Directory -Force (Join-Path $inside 'my') | Out-Null
    git -C $inside init -q
    Check ((Run-Backup $inside @() (Join-Path $fake 'expansions\config-backup\backup.ps1')) -eq 1 -and $script:out -match 'playbook' -and -not (Test-Path (Join-Path $inside 'backup'))) 'guard: config folder inside the playbook clone -> refused'

    # --- a secret added and removed again in unpushed commits still blocks the push ---
    $s = New-Config 'cfg-history'
    Run-Backup $s.Cfg | Out-Null
    $tok = 'ghp_' + ('a1B2' * 9)
    Set-Content (Join-Path $s.Cfg 'my\notes.md') "token $tok"
    git -C $s.Cfg add -A; git -C $s.Cfg commit -q -m 'oops'
    Set-Content (Join-Path $s.Cfg 'my\notes.md') 'clean'
    git -C $s.Cfg add -A; git -C $s.Cfg commit -q -m 'fix'
    $pushedBefore = (git -C $s.Bare rev-parse HEAD 2>$null) -join ''
    Check ((Run-Backup $s.Cfg @('-Force')) -ne 0 -and ((git -C $s.Bare rev-parse HEAD 2>$null) -join '') -eq $pushedBefore) 'a secret in an earlier unpushed commit blocks the push even after it was removed'
    Check (-not ($script:out + (Get-Content (Join-Path $s.Cfg '.sync-blocked') -Raw)).Contains($tok)) 'the push block message does not print the token'

    # --- the push lock ---
    $o = New-Config 'cfg-lock'
    Run-Backup $o.Cfg | Out-Null
    $bare2 = Join-Path $root 'other.git'; git init -q --bare $bare2
    git -C $o.Cfg remote add other $bare2
    Start-Sleep -Milliseconds 300
    $r = GitC $o.Cfg @('push', 'other', 'HEAD')
    Check ($script:gitCode -ne 0 -and ($r -join ' ') -match 'only to origin' -and -not (git -C $bare2 for-each-ref)) 'lock: a push to a remote that is not origin is refused'
    $r = GitC $o.Cfg @('push', 'origin', 'HEAD')
    Check ($script:gitCode -eq 0) 'lock: a push to origin (a local path) is allowed'
    # the hook itself, with a stand-in gh: PRIVATE passes; PUBLIC, an error and a missing gh fail closed
    $fakeBin = Join-Path $root 'fakebin'; New-Item -ItemType Directory -Force $fakeBin | Out-Null
    $savedPath = $env:PATH
    function Run-Hook([string]$remote, [string]$url) {
        $r = (git -C $o.Cfg hook run pre-push -- $remote $url 2>&1 | Out-String); $script:hookOut = $r; $LASTEXITCODE
    }
    try {
        $env:PATH = "$fakeBin$([IO.Path]::PathSeparator)$savedPath"
        [IO.File]::WriteAllText((Join-Path $fakeBin 'gh'), "#!/bin/sh`necho PRIVATE`n", [Text.UTF8Encoding]::new($false))
        Check ((Run-Hook 'origin' 'https://example.invalid/me/cfg.git') -eq 0) 'lock: https origin reported PRIVATE -> allowed'
        [IO.File]::WriteAllText((Join-Path $fakeBin 'gh'), "#!/bin/sh`necho PUBLIC`n", [Text.UTF8Encoding]::new($false))
        Check ((Run-Hook 'origin' 'https://example.invalid/me/cfg.git') -ne 0 -and $script:hookOut -match 'not PRIVATE') 'lock: origin reported PUBLIC -> blocked'
        [IO.File]::WriteAllText((Join-Path $fakeBin 'gh'), "#!/bin/sh`nexit 1`n", [Text.UTF8Encoding]::new($false))
        Check ((Run-Hook 'origin' 'git@example.invalid:me/cfg.git') -ne 0 -and $script:hookOut -match 'unknown') 'lock: gh cannot answer -> blocked (fail closed)'
        [IO.File]::WriteAllText((Join-Path $fakeBin 'gh'), "#!/bin/sh`necho PRIVATE`n", [Text.UTF8Encoding]::new($false))
        Check ((Run-Hook 'origin' 'https://example.invalid/me/agent-playbook.git') -ne 0 -and $script:hookOut -match 'public playbook') 'lock: an origin URL naming agent-playbook -> blocked even if gh says PRIVATE'
        Check ((Run-Hook 'playbook' 'https://example.invalid/me/cfg.git') -ne 0) 'lock: remote named playbook -> blocked'
        [IO.File]::WriteAllText((Join-Path $fakeBin 'gh'), "#!/bin/sh`nexit 1`n", [Text.UTF8Encoding]::new($false))
        Check ((Run-Hook 'origin' '\\server\share\cfg.git') -ne 0) 'lock: a network path never counts as local, even with the opt-in'
        Check ((Run-Hook 'origin' 'file://server/share/cfg.git') -ne 0) 'lock: a file:// URL never counts as local'
        git -C $o.Cfg config --unset agentplaybook.allowLocalRemote
        Check ((Run-Hook 'origin' (Join-Path $root 'x.git')) -ne 0) 'lock: without the opt-in a local path is not trusted'
        git -C $o.Cfg config agentplaybook.allowLocalRemote true
    } finally { $env:PATH = $savedPath }
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
$cloneAfter = (git -C $repo status --porcelain --untracked-files=all) -join "`n"
Check ($cloneAfter -eq $cloneBefore) 'the real playbook clone is untouched by this test'
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
