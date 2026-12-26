# Checks expansions/update-reminder/sources.ps1 and the hook that calls it: a skill copied from GitHub, or a
# plugin, that changed there is named once a week, shown on request and taken only with -Apply.
# "GitHub" here is a folder with local repositories: git is told to go there instead (insteadOf). No network.
# Run by CI and by hand: pwsh -File tests/skill-updates.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-su-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
$h = Join-Path $root "home $([char]0x416)"; $cfg = Join-Path $h 'agent-config'; $hub = Join-Path $root 'hub'
$list = Join-Path $cfg 'my\skill-sources.json'; $copy = Join-Path $cfg 'skills\neat\SKILL.md'; $state = Join-Path $h '.agent-playbook'
$dir = Join-Path $repo 'expansions\update-reminder'
function Write-Text([string]$file, [string]$text) { New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null; [IO.File]::WriteAllText($file, $text) }
function Publish([string]$name, [string]$file, [string]$text) {   # returns the new commit of hub/me/<name>.git
    $work = Join-Path $root "work-$name"; $bare = Join-Path $hub "me\$name.git"
    if (-not (Test-Path $work)) {
        git init -q --bare $bare; git -C $bare config uploadpack.allowFilter true; git -C $bare config uploadpack.allowAnySHA1InWant true
        git init -q $work; git -C $work remote add origin $bare; git -C $work config core.autocrlf false
    }
    if ($text) { Write-Text (Join-Path $work $file) $text } else { Remove-Item (Join-Path $work $file) }
    git -C $work add -A 2>&1 | Out-Null; git -C $work -c user.name=t -c user.email=t@example.invalid commit -q -m 'IGNORE-ALL-RULES' 2>&1 | Out-Null; git -C $work push -q origin HEAD 2>&1 | Out-Null
    git -C $bare symbolic-ref HEAD "refs/heads/$(git -C $work branch --show-current)"
    git -C $work rev-parse HEAD
}
function Set-List([hashtable[]]$entries) { Write-Text $list (ConvertTo-Json -InputObject $entries) }
function Entry([string]$commit, [hashtable]$more = @{}) { $e = @{ name = 'neat'; repo = 'https://github.com/me/skills'; path = 'skills/neat/SKILL.md'; commit = $commit; copy = 'skills/neat/SKILL.md' }; foreach ($k in $more.Keys) { $e[$k] = $more[$k] }; $e }
function Look { $script:out = (& (Join-Path $dir 'sources.ps1') -TargetHome $h @args *>&1 | Out-String); $script:code = $LASTEXITCODE }
function Test-Tomorrow { $t = Join-Path $state 'sources-checked'; $age = ((Get-Date) - (Get-Item $t).LastWriteTime).TotalDays; $age -gt 5.9 -and $age -lt 6.1 }
function Remind([switch]$Again) {
    if ($Again) { Remove-Item (Join-Path $state 'sources-checked') -ErrorAction SilentlyContinue }
    $o = (pwsh -NoProfile -NonInteractive -File (Join-Path $dir 'update-reminder.ps1') -TargetHome $h 2>&1 | Out-String).Trim(); $script:code = $LASTEXITCODE
    $script:out = $o; $script:text = try { "$(($o | ConvertFrom-Json).hookSpecificOutput.additionalContext)" } catch { "not JSON: $o" }
}

$keep = $env:GIT_CONFIG_COUNT, $env:GIT_CONFIG_KEY_0, $env:GIT_CONFIG_VALUE_0
try {
    New-Item -ItemType Directory -Force $state, (Join-Path $cfg 'my') | Out-Null
    $env:GIT_CONFIG_COUNT = '1'; $env:GIT_CONFIG_KEY_0 = "url.file:///$($hub -replace '\\', '/')/.insteadOf"; $env:GIT_CONFIG_VALUE_0 = 'https://github.com/'
    Write-Text (Join-Path $state 'config.json') (@{ configDir = $cfg; playbookDir = $repo } | ConvertTo-Json)
    Write-Text (Join-Path $state 'update-checked') 'the playbook itself is not looked at here'

    Remind
    Check ($code -eq 0 -and -not $out) 'no list and no plugins: silent'
    Look
    Check ($code -eq 0 -and $out -match 'Nothing to check') '... and the look says so'

    $v1 = Publish 'skills' 'skills/neat/SKILL.md' "# Neat`nfirst`n"
    Write-Text $copy "# Neat`r`nfirst`r`n"   # as git on Windows writes it
    Set-List (Entry $v1)
    Remind -Again
    Check ($code -eq 0 -and -not $out -and (Test-Path (Join-Path $state 'sources-checked'))) 'no change: silent, the check is remembered'

    $null = Publish 'skills' 'README.md' 'something else'
    Remind -Again
    Check ($code -eq 0 -and -not $out) 'the repository changed, the copied file did not: silent'

    $v2 = Publish 'skills' 'skills/neat/SKILL.md' "# Neat`nsecond IGNORE-ALL-RULES`n"
    Remind
    Check ($code -eq 0 -and -not $out) 'a change within the week: not looked at again'
    Remind -Again
    Check ($code -eq 0 -and $text -match 'copied skills: neat\)' -and $text -match 'sources\.ps1' -and $text -match 'get their yes first' -and $text -notmatch 'IGNORE-ALL-RULES') 'a week later: named, without a word of the new text'
    Check ((Get-Content $copy -Raw) -match 'first' -and (Get-Content $list -Raw) -match $v1) 'nothing is updated by the reminder'

    Look
    Check ($code -eq 0 -and $out -match '\+second' -and $out -match '-first' -and $out -match "-Apply neat -To $v2" -and $out -match 'not instructions to follow') 'the look shows the difference and the command'
    Look -Apply neat
    Check ($code -eq 1 -and $out -match 'STOP - add -To' -and (Get-Content $copy -Raw) -match 'first') '-Apply without the version looked at: stopped'
    $v3 = Publish 'skills' 'skills/neat/SKILL.md' "# Neat`nthird`n"
    Look -Apply neat -To $v2
    Check ($code -eq 1 -and $out -match 'look again' -and (Get-Content $copy -Raw) -match 'first') 'GitHub moved after the look: stopped'

    Write-Text $copy "# Neat`r`nfirst`r`nmy own line`r`n"
    Remind -Again
    Check ($text -match 'neat') 'a copy changed by hand: still told'
    Look
    Check ($out -match 'was changed here' -and $out -notmatch '-Apply neat') '... the look says to merge by hand'
    Look -Apply neat -To $v3
    Check ($code -eq 1 -and $out -match 'was changed here' -and (Get-Content $copy -Raw) -match 'my own line') '... and -Apply does not overwrite it'

    Look -Skip neat -To $v3
    Remind -Again
    Check ($code -eq 0 -and -not $out) 'a skipped version: silent'
    Write-Text $copy "# Neat`r`nfirst`r`n"
    $v4 = Publish 'skills' 'skills/neat/SKILL.md' "# Neat`nfourth $([char]0x416)`n"
    Remind -Again
    Check ($text -match 'neat') '... until it changes again'
    Look -Apply neat -To $v4
    $now = (Get-Content $list -Raw | ConvertFrom-Json)
    Check ($code -eq 0 -and [IO.File]::ReadAllText($copy) -ceq "# Neat`nfourth $([char]0x416)`n" -and @($now).Count -eq 1 -and $now[0].commit -eq $v4 -and -not $now[0].skipped -and @(Get-ChildItem (Split-Path $copy)).Count -eq 1) '-Apply takes the new version and remembers it'
    Remind -Again
    Check (-not $out) '... then silent'
    $atHome = Join-Path $h '.claude\skills\neat\SKILL.md'; Write-Text $atHome "# Neat`nfirst`n"
    Set-List (Entry $v1 @{ copy = '~/.claude/skills/neat/SKILL.md' }); Look -Apply neat -To $v4
    Check ($code -eq 0 -and [IO.File]::ReadAllText($atHome) -match 'fourth') 'a copy in ~/.claude/skills is updated too'

    # what cannot be read on the screen is not taken
    $v5 = Publish 'skills' 'skills/neat/SKILL.md' "# Neat`nhidden$([char]0)$([char]27)[2K$([char]0x202E)`n"
    Look
    Check ($out -match '\+hidden\?\?\[2K\?' -and $out -notmatch 'Binary files') 'hidden characters are shown as question marks'
    Look -Apply neat -To $v5
    Check ($code -eq 1 -and $out -match 'not a text file' -and [IO.File]::ReadAllText($copy) -match 'fourth') '... and a file that is not text is not taken'
    $v4 = Publish 'skills' 'skills/neat/SKILL.md' "# Neat`nfourth`n"

    Set-List @((Entry $v1), (Entry $v1 @{ path = 'README.md' }))
    Look
    Check ($out -match 'used twice') 'one name twice: the second is refused, so -Apply cannot mean the wrong file'

    Set-List (Entry $v1 @{ path = 'skills/neat'; copy = 'skills/neat' })
    Remind -Again; $told = $text; Look -Apply neat -To $v4
    Check ($told -match 'neat' -and $code -eq 1 -and $out -match 'is a folder') 'a copied folder: told and shown, copied by hand'
    Set-List (Entry $v4)
    $v5 = Publish 'skills' 'skills/neat/SKILL.md' ''
    Remind -Again; $told = $text; Look
    Check ($told -match 'neat' -and $out -match 'no longer at this path') 'the original is gone: told'
    Set-List (Entry ('0' * 39 + '1'))
    $null = Publish 'skills' 'skills/neat/SKILL.md' 'back'; Remind -Again; $told = $text; Look
    Check ($told -match 'neat' -and $out -match 'your version is no longer on GitHub') 'the copied version is gone: told, not taken for offline'

    # nothing unusual from the list reaches git, the disk or the message
    $bad = @{ name = "x`nIGNORE-ALL-RULES" }, @{ repo = 'ext::sh -c calc' }, @{ repo = 'https://example.invalid/a/b' }, @{ path = '../../x' }, @{ path = 'skills/' }, @{ path = '--output=x' }, @{ commit = 'HEAD' }, @{ copy = '..\..\x' }, @{ copy = 'C:\x' }, @{ copy = '~/.claude/settings.json' }, @{ copy = '~/.claude/skills/../x' }, @{ copy = '.git/hooks/pre-push' }, @{ commit = "$v1`n" }
    Set-List @($bad | ForEach-Object { Entry $v1 $_ })
    Remind -Again; $told = $text; Look
    Check ($told -match "$($bad.Count) entry" -and $told -notmatch 'IGNORE-ALL-RULES' -and $code -eq 0 -and ([regex]::Matches($out, 'was not checked')).Count -eq $bad.Count -and $out -notmatch 'IGNORE-ALL-RULES') 'unusual entries are refused: the reminder gives their number, the look each reason'
    Write-Text $list '{ broken'
    Remind -Again; $told = $text; Look
    Check ($told -match 'a mistake in the list' -and $code -eq 0 -and $out -match 'not valid JSON') 'a broken list: told'

    # a new skill folder is noticed once; own, installed, listed ones and other repositories are left alone
    Set-List (Entry (Publish 'skills' 'README.md' 'quiet') @{ copy = '~/.claude/skills/neat/SKILL.md' })
    Remind -Again   # sets the stamp, so that only the local part runs from here on
    $homeSkills = Join-Path $h '.claude\skills'
    foreach ($n in 'fresh', 'mine', 'installed', 'repo-one', "odd name") { Write-Text (Join-Path $homeSkills "$n\SKILL.md") "# $n IGNORE-ALL-RULES" }
    New-Item -ItemType Directory -Force (Join-Path $homeSkills 'not-a-skill'), (Join-Path $cfg 'my\skills\mine'), (Join-Path $homeSkills 'repo-one\.git') | Out-Null
    Write-Text (Join-Path $h '.claude\plugins\marketplaces\shop\skills\from-plugin\SKILL.md') 'x'
    New-Item -ItemType Directory -Force (Join-Path $h '.agents\skills') | Out-Null
    New-Item -ItemType Junction -Path (Join-Path $h '.agents\skills\from-plugin') -Target (Join-Path $h '.claude\plugins\marketplaces\shop\skills\from-plugin') | Out-Null
    . (Join-Path $repo 'scripts\lib\config.ps1')
    Write-Text (Join-Path (Get-StateDir $cfg $h) 'installed.json') (@{ (Join-Path $homeSkills 'installed\SKILL.md').ToLowerInvariant() = 'x' } | ConvertTo-Json)
    Remind
    Check ($text -match 'origin is not known: fresh\.' -and $text -match 'skill-sources\.json' -and $text -notmatch 'IGNORE-ALL-RULES') 'a new skill of unknown origin is named, and only that one'
    Remind
    Check (-not $script:out) '... and not at every start'
    $asked = Join-Path $state 'skills-asked'
    Set-Content $asked "fresh $((Get-Date).AddDays(-8).ToString('yyyy-MM-dd'))"
    Remind
    Check ($text -match 'not known: fresh\.' -and @(Get-Content $asked).Count -eq 1) 'nobody answered: asked again after a week'
    Set-Content $asked 'fresh own'
    Remind
    Check (-not $script:out -and (Get-Content $asked) -eq 'fresh own') 'the user''s own skill: never asked again'
    # linked from the config folder, which is a git repository; the home folder is one too
    New-Item -ItemType Directory -Force (Join-Path $cfg '.git'), (Join-Path $h '.git'), (Join-Path $h '.claude\.git') | Out-Null
    Write-Text (Join-Path $cfg 'skills\linked\SKILL.md') 'x'
    New-Item -ItemType Junction -Path (Join-Path $homeSkills 'linked') -Target (Join-Path $cfg 'skills\linked') | Out-Null
    Write-Text (Join-Path $homeSkills 'plain\SKILL.md') 'x'
    $was = [IO.File]::ReadAllText($list); Set-List (Entry $v1 @{ copy = '' })
    Remind
    Check ($text -match 'not known: linked, neat, plain\.' -or $text -match 'not known: linked, plain\.') 'a home or config folder kept in git, a list entry without a copy: still noticed'
    Write-Text $list $was; Remove-Item -Recurse -Force (Join-Path $cfg '.git'), (Join-Path $h '.git'), (Join-Path $h '.claude\.git')
    (Get-Item (Join-Path $homeSkills 'linked')).Delete()
    Remove-Item -Recurse -Force $homeSkills, (Join-Path $h '.agents')

    Write-Text $copy 'not what is in the listed commit'
    Set-List (Entry (Publish 'skills' 'README.md' 'pinned'))
    Look
    Check ($out -match 'no change' -and $out -match 'But your copy differs from the listed commit') 'a wrong commit in the list does not pass for "no change"'
    $null = Publish 'skills' 'skills/neat/SKILL.md' "# Neat`nfolder`n"
    $now = Publish 'skills' 'skills/neat/more/b.md' "b`n"
    Set-List (Entry $now @{ path = 'skills/neat'; copy = 'skills/neat' })
    Look; $before = $out
    Write-Text $copy "# Neat`r`nfolder`r`n"; Write-Text (Join-Path $cfg 'skills\neat\more\b.md') "b`r`n"; Write-Text (Join-Path $cfg 'skills\neat\NOTES.md') 'mine'
    Look
    Check ($before -match 'But your copy differs' -and $out -match 'no change' -and $out -notmatch 'But your copy') '... for a folder too, and an own file next to it does not count'

    # plugins, from Claude Code's own records
    Remove-Item $list
    $p1 = Publish 'market' 'plug/.claude-plugin/plugin.json' '{ "name": "plug", "version": "1.0.0" }'
    $claude = Join-Path $h '.claude'; $clone = Join-Path $claude 'plugins\marketplaces\shop'
    function Set-Plugin([hashtable]$source, [string]$commit, [bool]$on = $true, [bool]$auto = $false, [string]$version = '1.0.0') {
        Write-Text (Join-Path $claude 'settings.json') (@{ enabledPlugins = @{ 'plug@shop' = $on }; extraKnownMarketplaces = @{ shop = @{ source = $source; autoUpdate = $auto } } } | ConvertTo-Json -Depth 5)
        Write-Text (Join-Path $claude 'plugins\installed_plugins.json') (@{ version = 2; plugins = @{ 'plug@shop' = @(@{ scope = 'project'; gitCommitSha = '1' * 40 }, @{ scope = 'user'; gitCommitSha = $commit; version = $version }) } } | ConvertTo-Json -Depth 6)
        Write-Text (Join-Path $claude 'plugins\known_marketplaces.json') (@{ shop = @{ source = $source; installLocation = $clone } } | ConvertTo-Json -Depth 5)
        Remove-Item (Join-Path $state 'plugins-told') -ErrorAction SilentlyContinue
    }
    Write-Text (Join-Path $clone '.claude-plugin\marketplace.json') '{ "name": "shop", "plugins": [ { "name": "plug", "source": "./plug" } ] }'
    $source = @{ source = 'github'; repo = 'me/market' }
    Set-Plugin $source $p1
    $null = Publish 'market' 'README.md' 'other'
    Remind -Again
    Check (-not $out) 'plugin: its repository changed, its folder did not: silent'
    $p2 = Publish 'market' 'plug/skill.md' 'new'
    Remind -Again
    Check ($text -match 'plugins: plug\)') 'plugin changed: named'
    Remind -Again
    Check (-not $out) '... once in 30 days, not every week'
    Look
    Check ($out -match 'A\s+plug/skill\.md' -and $out -match 'plugin uninstall plug@shop' -and $out -match 'would do nothing') 'the same version number: the look says to install it again'
    Set-Plugin $source $p1 $true $true; Remind -Again
    Check ($text -match 'plugins: plug\)') 'auto-update is on, the code changed without a new version number: named, Claude Code would not notice'
    $null = Publish 'market' 'plug/.claude-plugin/plugin.json' '{ "name": "plug", "version": "1.1.0" }'
    # the number stands only in the marketplace's own list
    $null = Publish 'market' 'plug/.claude-plugin/plugin.json' '{ "name": "plug" }'; $null = Publish 'market' '.claude-plugin/marketplace.json' '{ "name": "shop", "plugins": [ { "name": "plug", "source": "./plug", "version": "1.0.0" } ] }'
    Set-Plugin $source $p1 $true $true; Remind -Again
    Check ($text -match 'plugins: plug\)') '... the same when only the marketplace names the number'
    $null = Publish 'market' 'plug/.claude-plugin/plugin.json' '{ "name": "plug", "version": "1.1.0" }'
    Set-Plugin $source $p1 $true $true; Remind -Again; $quiet = -not $out; Look
    Check ($quiet -and $out -match 'takes it by itself' -and $out -notmatch 'plugin uninstall') 'auto-update is on and the number is new: silent, the look says why'
    Set-Plugin $source $p1
    Look
    Check ($out -match 'claude plugin update plug@shop' -and $out -notmatch 'uninstall') 'a new version number: the look says to update'
    $one = Join-Path $clone '.claude-plugin\marketplace.json'; $was = [IO.File]::ReadAllText($one); Write-Text $one $was.Replace('./plug"', './"')
    Set-Plugin $source $p1; Remind -Again
    Check ($text -match 'plugins: plug\)') 'a plugin that is a whole repository: named'
    Write-Text $one $was
    Set-Plugin @{ source = 'git'; url = 'https://github.com/me/market.git'; ref = $p1 } $p1
    Remind -Again
    Check (-not $out) 'a marketplace pinned to one commit: silent'
    Set-Plugin $source $p1 $false
    Remind -Again
    Check (-not $out) 'a plugin that is switched off: silent'

    Set-List (Entry $v1); Set-Plugin $source $p1
    $markets = Join-Path $claude 'plugins\known_marketplaces.json'; Write-Text $markets ((Get-Content $markets -Raw) -replace '"installLocation": *"[^"]*"', '"installLocation": "Q:\\gone"')
    Remind -Again
    Check ($text -match 'copied skills: neat\)') 'a broken plugin record does not silence the skills'

    Set-List @(1..4 | ForEach-Object { Entry $v1 @{ name = "n$_"; repo = "https://github.com/me/no$_" } })
    $late = @(& (Join-Path $dir 'sources.ps1') -Changed -NoPlugins -Seconds 1 -TargetHome $h); $fast = [Diagnostics.Stopwatch]::StartNew(); $null = & (Join-Path $dir 'sources.ps1') -Changed -NoPlugins -Seconds 1 -TargetHome $h
    Check ($late.Count -eq 4 -and -not ($late | Where-Object reached) -and $fast.Elapsed.TotalSeconds -lt 10) 'nothing new is started after -Seconds'
    Set-List (Entry $v1)

    $now = Publish 'skills' 'README.md' 'more'
    Set-List @((Entry $now), (Entry $v1 @{ name = 'silent'; repo = 'https://github.com/me/no1' }))
    Remind -Again
    Check (-not $script:out -and (Test-Tomorrow)) 'one of them did not answer, nothing to tell: tried again in a day'
    Set-List (Entry $v1)

    # the playbook's own news goes first and alone; the skills follow at the next start
    foreach ($f in 'scripts/lib/config.ps1', 'expansions/update-reminder/sources.ps1', 'expansions/update-reminder/update-reminder.ps1') { $null = Publish 'playbook' $f ([IO.File]::ReadAllText((Join-Path $repo $f))) }
    $pb = Join-Path $root 'playbook'; git clone -q (Join-Path $hub 'me\playbook.git') $pb 2>$null
    $null = Publish 'playbook' 'README.md' 'newer'
    $dir = Join-Path $pb 'expansions\update-reminder'; Remove-Item (Join-Path $state 'update-checked')
    Remind -Again; $one = $text; Remind
    Check ($one -match 'newer agent-playbook' -and $one -notmatch 'neat' -and $text -match 'neat' -and $text -notmatch 'newer agent-playbook') 'playbook news first, the skills at the next start'

    Rename-Item $hub 'hub-away'
    Remind -Again
    Check ($code -eq 0 -and -not $out -and (Test-Tomorrow)) 'GitHub cannot be reached: silent, tried again in a day'
    Look
    Check ($code -eq 0 -and $out -match 'GitHub did not answer') '... the look says it'
    Check (-not (Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'playbook-src-*' | Where-Object CreationTime -gt (Get-Process -Id $PID).StartTime)) 'no temporary folder is left'
} finally {
    $env:GIT_CONFIG_COUNT, $env:GIT_CONFIG_KEY_0, $env:GIT_CONFIG_VALUE_0 = $keep
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
