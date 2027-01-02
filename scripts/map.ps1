# Draws the setup of this computer: which agents there are, what they get from the playbook, its add-ons and the user's own
# things, and what runs by itself. For the user to see at a glance what their setup consists of.
#   pwsh -File scripts/map.ps1 [-DryRun]
# Writes <config>\setup-map.svg and, in <config>\README.md, the part between <!-- setup-map --> and <!-- /setup-map -->: the
# picture and the same as lists. A README that is not there is made; one without the two marks is the user's and stays.
# deploy-instructions.ps1 (so also install.ps1) and expansion.ps1 run it, and config-backup after an answer when something has
# changed, so the picture follows the setup by itself.
# A skill is the user's own, or connected: copied from somebody's repository (my/skill-sources.json), or a link into a repository of
# another owner than the config folder's. Services and programs cannot be seen from here; the user may name them in my/map.md, one
# row a line: "- services: Supabase, Google Drive" (a name may be a link: [Supabase](https://...)),
# and describe a skill or a service in their own words: "- my-skill: makes invoices".
# It names add-ons, skills, plugins and agents; no paths, no settings values, nothing out of the rules. The config folder is
# private all the same. The words are in Russian when the "Language" line of my/setup.md says so, otherwise in English.
param([string]$TargetHome = $HOME, [string]$ConfigDir, [switch]$DryRun)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\config.ps1')
. (Join-Path $PSScriptRoot 'lib\agents.ps1')
. (Join-Path $PSScriptRoot 'lib\settings.ps1')
. (Join-Path $repo 'expansions\config-backup\secrets.ps1')   # Test-SecretLine: what looks like a key is not shown, and so cannot stop a backup
try { $ConfigDir = Resolve-ConfigDir $ConfigDir $TargetHome } catch { "STOP - $($_.Exception.Message)"; exit 1 }
# a trial in another home draws nothing into the config folder that is in use
$pointer = Get-PointerPath $TargetHome
$isIts = if (Test-Path -LiteralPath $pointer) { try { (Get-FullPath (Resolve-ConfigDir '' $TargetHome)) -ieq (Get-FullPath $ConfigDir) } catch { $false } } else { Test-Inside $ConfigDir $TargetHome }
if (-not $isIts) { "setup map: left alone ($ConfigDir is not the config folder of $TargetHome)"; exit 0 }
$my = Join-Path $ConfigDir 'my'
function Read-Text([string]$file) { if (Test-Path -LiteralPath $file -PathType Leaf) { [IO.File]::ReadAllText($file) } else { '' } }
function Get-Names([string]$dir) { if (Test-Path -LiteralPath $dir) { Get-ChildItem -LiteralPath $dir -Directory | Where-Object { (Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md')) -and -not ($_.LinkTarget -and (Test-Inside "$($_.LinkTarget)" (Join-Path $TargetHome '.claude\plugins'))) } | ForEach-Object Name } }   # a link into a plugin is the plugin's

# ---- what is set up ----
$setup = Read-Text (Join-Path $my 'setup.md')
$ru = $setup -match '(?im)^.*\bLanguage\b.*(Russian|русск)'
$w = if ($ru) { @{
    Head = 'МОЯ СБОРКА'; Title = 'Из чего собраны мои агенты'; Role = @{ advisor = 'советник'; reader = 'читатель'; scout = 'разведчик' }; Same = 'как в чате'; Size = 'размер'; Context = 'контекст'; Tokens = 'токенов'; RunsIn = 'через'; Stop = 'спросит перед опасным'; NotSeen = 'guard ещё не запускался'; NoRoles = 'без помощников'; NoStop = 'опасное: только правила'; LocalStop = 'спрашивает каждый раз'
    Core = 'ОСНОВА'; CoreText = 'playbook: правила для всех, помощники, заметки проектов'; Add = 'ДОПОЛНЕНИЯ'; Off = 'выключены'; Own = 'МОЁ'; OwnRules = 'своих правил'; Plugins = 'плагины'; Skills = 'навыки'; AddOns = 'дополнения'; Instead = 'свои роли'; Kinds = @('защита', 'качество', 'чаты', 'модели', 'порядок', 'другое')
    Auto = 'РАБОТАЕТ САМО'; Start = 'чат открылся'; Before = 'перед командой'; After = 'после ответа'; Week = 'раз в неделю'; Nothing = 'ничего'; Settings = 'настройки основы'; None = 'пока ничего своего'; Linked = 'ПОДКЛЮЧЕНО'
    Hint = 'Забыли, что здесь настроено? Откройте нужный вопрос, названия в нём нажимаются.'; Made = 'Рисунок и ответы обновляет playbook (`scripts/map.ps1`), править их руками не нужно. Своё описание навыка или сервиса впишите в `my/map.md`.'
    QAuto = 'Что работает само, без моей просьбы?'; When = 'Когда'; What = 'Что'; Does = 'Что делает'; CoreDoes = 'Claude Code спрашивает перед опасной командой и не открывает файлы с паролями'
    QAsk = 'Что я могу попросить?'; AskHint = 'Просто опишите задачу: агент сам возьмёт подходящий навык. Можно и назвать его.'; Skill = 'Навык'; For = 'Для чего'; Whose = 'Чей'; Mine = 'мой'
    Name = 'Дополнение'; QDo = 'Что делают мои дополнения?'; QMore = 'Что можно включить ещё?'; MoreHint = 'Скажите агенту, например: «включи {0} из playbook».'; QLinked = 'Что подключено?'; QMine = 'Что здесь моё и где это лежит?'; Rules = 'правила'
    QWhen = 'Когда агент спрашивает меня, а когда делает сам?'; WhenAsk = 'Ждёт вашего «да»:'; WhenDo = 'Делает сам и потом рассказывает:'; WhenOwn = 'Это общие правила playbook. Ваши правила из `my/` могут их менять.'
    Ask = @('выкладка на рабочий сайт, живая база, хостинг и домены', 'слияние pull request и отправка в главную ветку', 'сообщения людям и всё, что становится публичным', 'удаление, которое нельзя отменить', 'деньги, пароли и ключи', 'установка программ', 'изменения в другом проекте', 'ослабление защиты'); Do = @('исправления внутри начатой задачи', 'сборка и тесты на компьютере', 'следующий шаг плана, с которым вы согласились', 'рабочая ветка и черновой pull request в вашем закрытом репозитории')
    QChange = 'Как что-то поменять?'; Change = @('«Выключи guard» или «включи sandbox»: дополнения', '«Запомни для всех агентов: отвечай коротко»: своё правило', '«Проверь, всё ли в порядке с playbook»: что работает, а что сломалось', '«Есть ли новая версия playbook? Покажи, что изменится»: обновление, только после вашего «да»', '«Убери playbook и верни как было»: удаление по шагам'); ChangeHint = 'Скажите это любому своему агенту обычными словами:'
    Private = 'Моя личная настройка агентов поверх [agent-playbook](https://github.com/GredesCerber/agent-playbook). Папка закрытая: в ней правила, проекты и заметки.'; Readme = 'README.ru.md'
} } else { @{
    Head = 'MY SETUP'; Title = 'What my agents are made of'; Role = @{ advisor = 'adviser'; reader = 'reader'; scout = 'scout' }; Same = 'as in the chat'; Size = 'size'; Context = 'context'; Tokens = 'tokens'; RunsIn = 'runs in'; Stop = 'stops before danger'; NotSeen = 'guard has not run yet'; NoRoles = 'no helpers'; NoStop = 'danger: only the rules'; LocalStop = 'asks every time'
    Core = 'CORE'; CoreText = 'playbook: rules for all, helpers, project notes'; Add = 'ADD-ONS'; Off = 'off'; Own = 'MINE'; OwnRules = 'rules of my own'; Plugins = 'plugins'; Skills = 'skills'; AddOns = 'add-ons'; Instead = 'own roles'; Kinds = @('safety', 'quality', 'chats', 'models', 'order', 'other')
    Auto = 'RUNS BY ITSELF'; Start = 'a chat opens'; Before = 'before a command'; After = 'after an answer'; Week = 'once a week'; Nothing = 'nothing'; Settings = 'core settings'; None = 'nothing of my own yet'; Linked = 'CONNECTED'
    Hint = 'Forgot what is set up here? Open a question; the names in it are links.'; Made = 'The playbook keeps the picture and the answers up to date (`scripts/map.ps1`); do not edit them by hand. A description of your own for a skill or a service goes into `my/map.md`.'
    QAuto = 'What runs by itself, without my asking?'; When = 'When'; What = 'What'; Does = 'What it does'; CoreDoes = 'Claude Code asks before a dangerous command and leaves files with passwords closed'
    QAsk = 'What can I ask for?'; AskHint = 'Just describe the task: the agent takes the skill that fits. You can also name it.'; Skill = 'Skill'; For = 'What for'; Whose = 'Whose'; Mine = 'mine'
    Name = 'Add-on'; QDo = 'What do my add-ons do?'; QMore = 'What else can I switch on?'; MoreHint = 'Tell your agent, for example: "switch on {0} from the playbook".'; QLinked = 'What is connected?'; QMine = 'What here is my own, and where is it?'; Rules = 'rules'
    QWhen = 'When does the agent ask me, and when does it just do it?'; WhenAsk = 'Waits for your "yes":'; WhenDo = 'Does by itself and tells you afterwards:'; WhenOwn = 'These are the rules of the playbook for everybody. Your rules in `my/` can change them.'
    Ask = @('a deploy to a live site, a live database, hosting and domains', 'merging a pull request and pushing to the main branch', 'messages to people and anything that becomes public', 'deleting what cannot be brought back', 'money, passwords and keys', 'installing programs', 'changes in another project', 'loosening a safeguard'); Do = @('fixes inside the task you started', 'builds and tests on this computer', 'the next step of a plan you agreed to', 'a work branch and a draft pull request in your own private repository')
    QChange = 'How do I change something?'; Change = @('"Switch guard off" or "switch sandbox on": add-ons', '"Remember for all agents: keep answers short": a rule of your own', '"Check that everything is fine with the playbook": what works and what is broken', '"Is there a new version of the playbook? Show me what would change": an update, only after your "yes"', '"Remove the playbook and put everything back": step by step'); ChangeHint = 'Say it to any of your agents in plain words:'
    Private = 'My private setup for coding agents on top of [agent-playbook](https://github.com/GredesCerber/agent-playbook). Keep this folder private: it holds rules, projects and notes.'; Readme = 'README.md'
} }

# what an add-on is for, in the order of Kinds; one that is not here stands under the last
$kindOf = @{}; $k = 0
foreach ($names in 'guard config-backup sandbox', 'fast-check advisor-checkpoints wsl-ci ecc', 'many-chats dispatcher', 'burn-mode local-llm lean statusline', 'weekly-report update-reminder cleanup-mcp') { foreach ($n in -split $names) { $kindOf[$n] = $k }; $k++ }

$enabled = @(Get-EnabledExpansions $ConfigDir -WithCore)
$theirs = @(Get-ChildItem -LiteralPath (Join-Path $repo 'expansions') -Directory | ForEach-Object Name)
$ownRoot = Join-Path $my 'expansions'
$ownAll = @(if (Test-Path -LiteralPath $ownRoot) { Get-ChildItem -LiteralPath $ownRoot -Directory | ForEach-Object Name })
$on = @($enabled | Where-Object { $_ -ne 'core' -and $theirs -contains $_ -and $ownAll -notcontains $_ } | Sort-Object)
$off = @($theirs | Where-Object { $enabled -notcontains $_ } | Sort-Object)
$ownOn = @($ownAll | Where-Object { $enabled -contains $_ } | Sort-Object)

# the rules of these two are always written; an agent that was never started here is left out, unless that leaves none
$used = @{ claude = '.claude.json', '.claude\projects'; codex = '.codex\config.toml', '.codex\auth.json' }
$seen = @($used.Keys | Where-Object { $used[$_] | Where-Object { Test-Path -LiteralPath (Join-Path $TargetHome $_) } })
$guardDir = Join-Path $TargetHome '.agent-playbook\guard'
function Get-AgentName([string]$path) { $parts = $path -split '[\\/]'; $dot = $parts | Where-Object { $_ -match '^\.\w' } | Select-Object -First 1; if ($dot) { $dot.TrimStart('.') } else { [IO.Path]::GetFileNameWithoutExtension($path) } }
# The local model by its own name: from my/local-llm/start.ps1, its size and quantization from what Ollama keeps next to it.
$local = Read-Text (Join-Path $my 'local-llm\start.ps1'); $model = $null; $facts = @()
if ($local -match "(?m)^\`$base\s*=\s*'([\w./-]+(?::[\w.-]+)?)'") {
    $model = $Matches[1]; $name, $tag = $model -split ':', 2
    try {
        $store = Join-Path $TargetHome '.ollama\models'; if ($name -notmatch '/') { $name = "library/$name" }
        $about = (Read-Text (Join-Path $store "manifests\registry.ollama.ai\$name\$($tag ? $tag : 'latest')")) | ConvertFrom-Json
        $about = (Read-Text (Join-Path $store "blobs\$($about.config.digest -replace ':', '-')")) | ConvertFrom-Json
        $size = @($about.model_type, $about.file_type | Where-Object { $_ }) -join ', '; if ($size) { $facts += [pscustomobject]@{ Name = $w.Size; Model = $size } }
    } catch { }   # not downloaded here, or kept elsewhere
    if ($local -match '(?m)^\$context\s*=\s*(\d{4,7})\b') { $facts += [pscustomobject]@{ Name = $w.Context; Model = "$([int]([int]$Matches[1] / 1024))k $($w.Tokens)" } }
    $facts += [pscustomobject]@{ Name = $w.RunsIn; Model = "Pi$(if ($local -match '(?i)ollama') { ', Ollama' })" }
}
$agents = foreach ($a in @(Get-PlaybookAgents | Where-Object { -not $seen.Count -or -not $used[$_.Name] -or $seen -contains $_.Name }) + @(Get-OtherAgents $setup $TargetHome | Where-Object { -not $_.Problem })) {
    $text = Read-Text ([IO.Path]::Combine($TargetHome, $a.Rules))
    if (-not $text.StartsWith('<!-- GENERATED by agent-playbook')) { continue }
    $roleDir = @{ claude = '.claude\agents'; codex = '.codex\agents'; antigravity = '.gemini\config\agents' }[$a.Name]
    $roles = @(foreach ($n in 'advisor', 'reader', 'scout') {
        $file = if ($roleDir) { Get-ChildItem -Path (Join-Path $TargetHome $roleDir) -Filter "$n.*" -ErrorAction SilentlyContinue | Where-Object Extension -in '.md', '.toml' | Select-Object -First 1 }
        if ($file) { [pscustomobject]@{ Name = $w.Role[$n]; Model = if (((Read-Text $file.FullName) -split '(?m)^---\s*$|"""' | Where-Object { $_.Trim() } | Select-Object -First 1) -match '(?m)^model\s*[:=]\s*["'']?([^\s"''#]+)' -and $Matches[1] -ne 'inherit') { $Matches[1] } else { $w.Same } } }
    })
    $stop = switch ($a.Name) { 'claude' { $enabled -contains 'core' } 'local' { $null } 'other' { $false } default { $enabled -contains 'guard' -and -not (Test-Path -LiteralPath (Join-Path $guardDir 'off')) } }
    $waits = $stop -and $a.Name -in 'codex', 'antigravity' -and -not (Test-Path -LiteralPath (Join-Path $guardDir "last-$($a.Name)"))   # Codex: until the user has trusted the hook
    [pscustomobject]@{
        Name = switch ($a.Name) { 'local' { $model ?? 'Pi' } 'other' { Get-AgentName $a.Rules.Replace($TargetHome, '') } default { $a.Title } }
        Roles = if ($a.Name -eq 'local') { @($facts) } else { $roles }
        Stop = if ($null -eq $stop) { $w.LocalStop } elseif ($waits) { $w.NotSeen } elseif ($stop) { $w.Stop } else { $w.NoStop }; Stops = $stop -ne $false -and -not $waits
    }
}
$agents = @($agents | Sort-Object { $_.Name })

# what runs by itself, from the hooks that the add-ons bring
$auto = [ordered]@{ Start = @(); Before = @(); After = @(); Week = @() }
if ($enabled -contains 'core') { $auto.Before += $w.Settings }
foreach ($n in @($on) + @($ownOn)) {
    $dir = Get-ExpansionDir $repo $ConfigDir $n
    $events = foreach ($file in 'settings.json', 'codex-hooks.json', 'antigravity-hooks.json') {
        $text = Read-Text (Join-Path $dir $file)
        if ($text) { [regex]::Matches($text, '"(SessionStart|PreToolUse|Stop)"\s*:') | ForEach-Object { $_.Groups[1].Value } }
    }
    if ($events -contains 'SessionStart') { $auto.Start += $n }
    if ($events -contains 'PreToolUse') { $auto.Before += $n }
    if ($events -contains 'Stop' -and $n -ne 'guard') { $auto.After += $n }   # the guard only tidies up there
    if ($n -eq 'weekly-report') { $auto.Week += $n }
}

# the user's own
$rules = @(Get-ChildItem -Path $my -Filter 'rules*.md' -File -ErrorAction SilentlyContinue | ForEach-Object { ((Read-Text $_.FullName) -replace '(?s)<!--.*?-->', '') -split "`n" | Where-Object { $_ -match '^- ' } }).Count
$ship = @(Get-Names (Join-Path $repo 'skills')) + @($theirs | ForEach-Object { Get-Names (Join-Path $repo "expansions\$_\skills") })
$skills = @('.claude\skills', '.agents\skills', '.gemini\config\skills' | ForEach-Object { Get-Names (Join-Path $TargetHome $_) } | Where-Object { $ship -notcontains $_ } | Sort-Object -Unique)
# whose they are: name -> owner of the repository, for the skills that are not the user's own
$from = @{}
# The parts of a repository's address; nothing else of it is ever shown, it may hold a password.
function Get-Repo([string]$url) {
    if ($url -match '^(?:https?|ssh|git)://(?:[^@/\s]*@)?([\w-]+(?:\.[\w-]+)+)(?::\d+)?/([\w.-]+(?:/[\w.-]+)+?)(?:\.git)?/?\s*$' -or $url -match '^(?:[\w.-]+@)?([\w-]+(?:\.[\w-]+)+):([\w.-]+(?:/[\w.-]+)+?)(?:\.git)?/?\s*$') {
        $site = $Matches[1] -replace '^github\.com-[\w-]+(\.[\w-]+)*$', 'github.com'; $path = $Matches[2] -replace '\.git\z', ''
        @{ Host = $site; Owner = ($path -split '/')[0]; Url = "https://$site/$path" }
    }
}
function Get-Link($r, [string]$at, [string]$path) { if ($r.Host -ne 'github.com' -or -not $path) { $r.Url } else { "$($r.Url)/$at/$((($path -replace '\\', '/').Trim('/') -split '/' | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/')" } }
$url = @{}; $where = @{}; $say = @{}   # name -> where a click leads, its folder, the user's own words about it
try {
    foreach ($e in @((Read-Text (Join-Path $my 'skill-sources.json')) | ConvertFrom-Json)) {
        $r = Get-Repo $e.repo; $folder = "$($e.copy)" -replace '[\\/]SKILL\.md\z', '' -replace '^.*[\\/]', ''
        foreach ($n in $e.name, $folder | Where-Object { $_ } | Select-Object -Unique) { $from[$n] = "$($r.Owner)"; if ($r) { $url[$n] = if ($e.commit -match '^[0-9a-f]{40}$') { Get-Link $r "blob/$($e.commit)" $e.path } else { $r.Url } } }
    }
} catch { }
$me = try { (Get-Repo "$(git -C $ConfigDir remote get-url origin 2>$null)").Owner } catch { }
foreach ($n in $skills) {
    $at = '.claude\skills', '.agents\skills', '.gemini\config\skills' | ForEach-Object { Get-Item -LiteralPath (Join-Path $TargetHome "$_\$n") -ErrorAction SilentlyContinue } | Sort-Object { -not $_.LinkTarget } | Select-Object -First 1
    $dir = try { ($at.ResolveLinkTarget($true) ?? $at).FullName } catch { continue }
    $mineAt = "my\skills\$n"; if (-not $at.LinkTarget -and (Test-Path -LiteralPath (Join-Path $ConfigDir "$mineAt\SKILL.md"))) { $dir = Join-Path $ConfigDir $mineAt }
    $where[$n] = $dir
    $top = $dir; while ($top -and -not (Test-Path -LiteralPath (Join-Path $top '.git'))) { $top = Split-Path $top }
    if ($from.ContainsKey($n)) { continue }
    if ($top -ieq (Get-FullPath $ConfigDir) -or (-not $top -and (Test-Inside $dir $ConfigDir))) { $url[$n] = ((($dir.Substring((Get-FullPath $ConfigDir).Length + 1)) -split '[\\/]' | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'); continue }
    if (-not $top -or (Get-FullPath $top) -ieq (Get-FullPath $TargetHome)) { continue }   # no repository, or the whole home folder is one: nothing is known
    $r = try { Get-Repo "$(git -C $top remote get-url origin 2>$null)" } catch { }
    if (-not $r) { continue }
    $url[$n] = Get-Link $r 'tree/HEAD' $dir.Substring($top.Length)
    if ($r.Owner -ine $me) { $from[$n] = $r.Owner }
}
$linked = @($skills | Where-Object { $from.ContainsKey($_) } | ForEach-Object { if ($from[$_]) { "$_ · $($from[$_])" } else { $_ } })
$skills = @($skills | Where-Object { -not $from.ContainsKey($_) })
$named = @((Read-Text (Join-Path $my 'map.md')) -replace '(?s)<!--.*?(-->|\z)', '' -replace '[^\P{C}\r\n]', '' -replace '(?i)([a-z][a-z0-9+.-]*://)[^/\s@]*@', '$1' -replace '(://[^\s?)]*)\?[^\s)]*', '$1' -split '\r?\n' | ForEach-Object { if ($_ -match '^\s*[-*]\s+([^:]{1,40}):\s*(.+?)\s*$') { $label = $Matches[1].Trim(); $words = $Matches[2].Trim(); , @($label, @($words -split ',\s+' | Where-Object { $_ } | ForEach-Object { if (Test-SecretLine $_) { '…' } else { $_ } } | ForEach-Object { if ($_ -match '^\[([^\]]+)\]\(([^)]*)\)?') { $n = $Matches[1]; if ($Matches[2] -match '^https?://[\w.-]+(:\d+)?(/[^\s()<>?#@]*)?$') { $url[$n] = $Matches[0] }; $n } else { $_ } }), $words) } })   # of an address with a name, a password or a key in it only the label is shown
$instead = @(foreach ($d in 'claude', 'codex', 'antigravity') { Get-ChildItem -Path (Join-Path $my "agents\$d") -File -ErrorAction SilentlyContinue | ForEach-Object { "$($_.BaseName) ($d)" } })
$shopUrl = @{}
$plugins = @(try { $s = Read-JsonFile (Join-Path $TargetHome '.claude\settings.json'); if (Test-Map $s['enabledPlugins']) { Get-Keys $s['enabledPlugins'] | Where-Object { $s['enabledPlugins'][$_] } | ForEach-Object { $n, $shop = $_ -split '@', 2; $m = $s['extraKnownMarketplaces']; $r = if ($m -and $m[$shop] -and $m[$shop]['source']) { "$($m[$shop]['source']['repo'])" }; if ($r -match '^[\w.-]+/[\w.-]+$') { $shopUrl[$n] = "https://github.com/$r" }; $n } } } catch { }) | Where-Object { $on -notcontains $_ } | Sort-Object   # ecc is an add-on already

# a line of my/map.md whose label is a thing that is here anyway describes it, it is no row: "- my-skill: makes invoices"
$known = @($skills) + @($on) + @($off) + @($ownOn) + @($plugins) + @($linked | ForEach-Object { ($_ -split ' · ')[0] }) + @($named | ForEach-Object { $_[1] })
foreach ($row in $named) { if ($known -ccontains $row[0]) { $say[$row[0]] = $row[2] } }
$named = @($named | Where-Object { -not $say.ContainsKey($_[0]) } | ForEach-Object { , $_ })

# ---- the picture ----
$svg = [Text.StringBuilder]::new(); $y = 0
function Esc([string]$t) { [Security.SecurityElement]::Escape($t) }
function Out([string]$t) { $null = $svg.Append($t) }
function Text($x, $yy, [string]$t, $size = 18, $fill = '#b4b4b4', $more = '') { if (Test-SecretLine $t) { $t = '…' }; Out "<text x=`"$x`" y=`"$yy`" font-size=`"$size`" fill=`"$fill`"$more>$(Esc $t)</text>" }
function Box($x, $yy, $bw, $bh, $stroke = '#3a3a3a', $more = '') { Out "<rect x=`"$x`" y=`"$yy`" width=`"$bw`" height=`"$bh`" rx=`"6`" fill=`"#0a0a0a`" stroke=`"$stroke`" stroke-width=`"2`"$more/>" }
function Cut([string]$t, [int]$max) { if ($t.Length -le $max) { return $t }; $n = $max - 1; if ([char]::IsHighSurrogate($t[$n - 1])) { $n-- }; $t.Substring(0, $n) + '…' }
# text of others in Markdown: no link, no table sign, no HTML comes out of it
function Format-Name([string]$t) { if (Test-SecretLine $t) { return '…' }; $t -replace '([\\\[\]|*`])', '\$1' -replace '<', '&lt;' -replace '://', ':&#47;/' -replace '(?i)\bwww\.', 'www&#46;' }
# names in frames, as many lines as they need; returns the next free line
function Chips([string[]]$names, $x, $yy, $right, [string]$kind) {
    $cx = $x
    foreach ($n in $names) {
        $t = Cut $n 40; $cw = [int]($t.Length * 10.3 + 22)
        if ($cx + $cw -gt $right -and $cx -gt $x) { $cx = $x; $yy += 40 }
        $c = switch ($kind) { 'on' { '#8a8a8a', '#e6e6e6', '' } 'mine' { '#ece67a', '#ece67a', '' } default { '#2e2e2e', '#6e6e6e', ' stroke-dasharray="4 4"' } }
        Box $cx $yy $cw 32 $c[0] $c[2]; Text ($cx + 11) ($yy + 22) $t 17 $c[1]
        $cx += $cw + 10
    }
    $yy + 40
}
function Label($x, $yy, [string]$t, [string]$fill = '#ece67a') { Text $x $yy $t 16 $fill ' letter-spacing="3"' }

Label 36 48 $w.Head; Text 36 92 $w.Title 32 '#f0f0f0'
# agents: three in a row, or two when that leaves no gap
$y = 124; $per = switch ($agents.Count) { 1 { 1 } 2 { 2 } 4 { 2 } default { 3 } }; $bw = [int]((888 - 20 * ($per - 1)) / $per)
for ($i = 0; $i -lt $agents.Count; $i++) {
    $a = $agents[$i]; $x = 36 + ($i % $per) * ($bw + 20); if ($i -and $i % $per -eq 0) { $y += 202 }
    Box $x $y $bw 182 '#d0d0d0'
    Out "<g transform=`"translate($($x + 18) $($y + 18))`" fill=`"#d0d0d0`"><path d=`"M0 0h48v4H0zM0 4h4v28H0zM44 4h4v28h-4zM0 32h48v4H0zM20 36h8v4h-8zM12 40h24v4H12z`"/><path class=`"cur`" fill=`"#ece67a`" d=`"M10 12h4v4h-4zM14 16h4v4h-4zM10 20h4v4h-4zM22 22h12v4H22z`"/></g>"
    Text ($x + 82) ($y + 48) (Cut $a.Name ([int](($bw - 96) / 14.4))) 24 '#f0f0f0'
    for ($k = 0; $k -lt $a.Roles.Count; $k++) { Text ($x + 18) ($y + 90 + 25 * $k) $a.Roles[$k].Name 17; Text ($x + 126) ($y + 90 + 25 * $k) (Cut $a.Roles[$k].Model ([int](($bw - 140) / 10.3))) 17 '#f0f0f0' }
    if (-not $a.Roles) { Text ($x + 18) ($y + 90) $w.NoRoles 17 '#8a8a8a' }
    Text ($x + 18) ($y + 167) (Cut $a.Stop ([int](($bw - 30) / 10.3))) 17 $(if ($a.Stops) { '#ece67a' } else { '#8a8a8a' })
}
$y += 182
Out "<path d=`"M480 $y v44`" stroke=`"#5a5a5a`" stroke-width=`"2`" stroke-dasharray=`"4 4`"/><rect class=`"up`" x=`"476`" y=`"$($y + 36)`" width=`"8`" height=`"8`" fill=`"#ece67a`"/>"
$y += 44
# three layers, the lowest first in meaning, all reach the agents above
$top = $y; Box 36 $top 888 74; Label 56 ($top + 30) $w.Core '#d0d0d0'; Text 56 ($top + 57) $w.CoreText 18
$y = $top + 90; $start = $y; $inner = [Text.StringBuilder]::new(); $keep = $svg; $svg = $inner
$n = $y + 46
for ($k = 0; $k -lt $w.Kinds.Count; $k++) {
    $names = @($on | Where-Object { ($kindOf[$_] ?? ($w.Kinds.Count - 1)) -eq $k }); if (-not $names.Count) { continue }
    Text 56 ($n + 22) $w.Kinds[$k] 17 '#8a8a8a'; $n = Chips $names 180 $n 904 'on'
}
if ($off) { Text 56 ($n + 22) $w.Off 17 '#6e6e6e'; $n = Chips $off 180 $n 904 'off' }
$svg = $keep; Box 36 $start 888 ($n - $start + 10); Label 56 ($start + 30) $w.Add '#d0d0d0'; Out $inner.ToString(); $y = $n + 26
$start = $y; $inner = [Text.StringBuilder]::new(); $svg = $inner; $n = $y + 46
foreach ($group in @($w.AddOns, $ownOn), @($w.Instead, $instead), @($w.Skills, $skills)) {
    $names = @($group[1] | Where-Object { $_ }); if (-not $names.Count) { continue }
    Text 56 ($n + 22) $group[0] 17 '#8a8a8a'; $n = Chips $names 180 $n 904 'mine'
}
if ($rules) { Text 180 ($n + 22) "$($w.OwnRules): $rules" 17 '#ece67a'; $n += 36 }
if ($n -eq $y + 46) { Text 56 ($n + 16) $w.None 17 '#6e6e6e'; $n += 32 }
$svg = $keep; Box 36 $start 888 ($n - $start + 10) '#ece67a'; Label 56 ($start + 30) $w.Own; Out $inner.ToString(); $y = $n + 26
$groups = @(, @($w.Skills, $linked)) + @(, @($w.Plugins, $plugins)) + @($named)
if ($linked -or $plugins -or $named) {
    $start = $y; $inner = [Text.StringBuilder]::new(); $svg = $inner; $n = $y + 46
    foreach ($group in $groups) {
        $names = @($group[1] | Where-Object { $_ }); if (-not $names.Count) { continue }
        Text 56 ($n + 22) (Cut $group[0] 12) 17 '#8a8a8a'; $n = Chips $names 180 $n 904 'on'
    }
    $svg = $keep; Box 36 $start 888 ($n - $start + 10); Label 56 ($start + 30) $w.Linked '#d0d0d0'; Out $inner.ToString(); $y = $n + 26
}
$y += 14
# when it happens
Label 36 ($y + 12) $w.Auto; $y += 30; $max = 0
$keys = @($auto.Keys); for ($i = 0; $i -lt 4; $i++) { $max = [Math]::Max($max, $auto[$keys[$i]].Count) }
$h = 62 + 26 * [Math]::Max(1, $max)
for ($i = 0; $i -lt 4; $i++) {
    $x = 36 + $i * 227; $list = @($auto[$keys[$i]])
    Box $x $y 207 $h; Out "<rect x=`"$($x + 16)`" y=`"$($y + 18)`" width=`"10`" height=`"10`" fill=`"$(if ($list) { '#ece67a' } else { '#3a3a3a' })`"/>"
    Text ($x + 36) ($y + 30) $w[$keys[$i]] 17 '#f0f0f0'
    if (-not $list) { Text ($x + 16) ($y + 62) $w.Nothing 16 '#6e6e6e' }
    for ($k = 0; $k -lt $list.Count; $k++) { Text ($x + 16) ($y + 62 + 26 * $k) (Cut $list[$k] 18) 16 }
}
$y += $h + 36
$alt = "$($w.Title): $($agents.Name -join ', '). $($w.Add): $($on -join ', '). $($w.Own): $((@($ownOn) + @($skills)) -join ', ' -replace '^$', $w.None). $($w.Linked): $((@($linked) + @($plugins) + @($named | ForEach-Object { $_[1] })) -join ', ' -replace '^$', $w.Nothing)."
$picture = "<svg xmlns=`"http://www.w3.org/2000/svg`" viewBox=`"0 0 960 $y`" role=`"img`" font-family=`"'Cascadia Mono','Cascadia Code',Consolas,Menlo,'DejaVu Sans Mono',monospace`">`n<title>$(Esc $alt)</title>`n" +
    "<defs><pattern id=`"scan`" width=`"4`" height=`"4`" patternUnits=`"userSpaceOnUse`"><path d=`"M0 .5H4`" stroke=`"#000`" stroke-width=`"1`" opacity=`".45`"/></pattern></defs>`n" +
    "<style>.cur{animation:b 2.4s steps(1) infinite}@keyframes b{70%{opacity:.25}}.up{animation:u 2.4s linear infinite}@keyframes u{0%{opacity:0}15%{opacity:1}85%{opacity:1}100%{transform:translateY(-34px);opacity:0}}@media(prefers-reduced-motion:reduce){*{animation:none!important}}</style>`n" +
    "<rect x=`"1`" y=`"1`" width=`"958`" height=`"$($y - 2)`" rx=`"16`" fill=`"#050505`" stroke=`"#2a2a2a`" stroke-width=`"2`"/>`n$svg`n<rect x=`"2`" y=`"2`" width=`"956`" height=`"$($y - 4)`" rx=`"15`" fill=`"url(#scan)`"/>`n</svg>`n"

# ---- the same as text, for a screen reader, a search and an agent ----
$about = @{}
foreach ($m in [regex]::Matches((Read-Text (Join-Path $repo $w.Readme)), '(?m)^\| \[([a-z0-9-]+)\]\(expansions/[^)]*\) \| (.+?) \|\r?$')) { $about[$m.Groups[1].Value] = if ($say[$m.Groups[1].Value]) { Format-Name $say[$m.Groups[1].Value] } else { $m.Groups[2].Value } }
$home0 = try { Get-Repo "$(git -C $repo remote get-url origin 2>$null)" } catch { }
foreach ($n in $shopUrl.Keys) { $url[$n] = $shopUrl[$n] }
foreach ($n in $ownOn) { $url[$n] = "my/expansions/$n/"; $about[$n] = Format-Name ($say[$n] ?? "$(Get-Content -LiteralPath (Join-Path $ownRoot "$n\README.md") -TotalCount 1 -ErrorAction SilentlyContinue)" -replace '^#\s*', '') }
if ($home0) { foreach ($n in @($on) + @($off)) { $url[$n] = Get-Link $home0 'blob/HEAD' "expansions/$n/README.md" } }
function Format-Link([string]$n) { if ($url[$n]) { "[$(Format-Name $n)]($($url[$n]))" } else { Format-Name $n } }
# what a skill is for: the user's words from my/map.md, or the first sentence its author wrote
function Get-Purpose([string]$n) {
    if ($say[$n]) { return Format-Name $say[$n] }
    if (-not $where[$n] -or (Read-Text (Join-Path $where[$n] 'SKILL.md')).Replace("`r", '') -notmatch '(?s)\A---\n(.*?)\n---\s*(\n|\z)') { return '' }
    if ("$($Matches[1])`n" -notmatch '(?ms)^description:[ \t]*(?:[>|][^\n]*\n)?(.+?)(?=^\S|\z)') { return '' }
    $t = ($Matches[1] -replace '\s+', ' ').Trim(' ', '"', "'") -replace "''", "'"; $t = ($t -split '(?<=[.!?]) ', 2)[0]
    Format-Name (Cut $t 160)
}
function Get-Fold([string]$title, [string[]]$body, [switch]$Open) { @("<details$(if ($Open) { ' open' })>", "<summary><b>$title</b></summary>", '') + $body + @('', '</details>', '') }
function Get-Table([string[]]$heads, [string[]]$rows) { @("| $($heads -join ' | ') |", "|$('---|' * $heads.Count)") + $rows }
$lines = @('<!-- setup-map -->', "![$($alt.Replace('[', '(').Replace(']', ')'))](setup-map.svg)", '', $w.Hint, '')
$rows = @(foreach ($k in $auto.Keys) { $head = $w[$k]; foreach ($n in $auto[$k]) { "| $head | $(Format-Link $n) | $(if ($n -ceq $w.Settings) { $w.CoreDoes } else { $about[$n] }) |"; $head = '' } })
if ($rows) { $lines += Get-Fold $w.QAuto (Get-Table @($w.When, $w.What, $w.Does) $rows) -Open }
$rows = @(foreach ($n in $skills) { "| $(Format-Link $n) | $(Get-Purpose $n) | $($w.Mine) |" }) + @(foreach ($t in $linked) { $n, $by = $t -split ' · ', 2; "| $(Format-Link $n) | $(Get-Purpose $n) | $(Format-Name $by) |" })
if ($rows) { $lines += Get-Fold $w.QAsk (@($w.AskHint, '') + (Get-Table @($w.Skill, $w.For, $w.Whose) $rows)) -Open }
$rows = @(foreach ($n in @($on) + @($ownOn)) { "| $(Format-Link $n) | $($about[$n]) |" }); if ($rows) { $lines += Get-Fold $w.QDo (Get-Table @($w.Name, $w.Does) $rows) }
if ($off) { $lines += Get-Fold $w.QMore (@(($w.MoreHint -f $off[0]), '') + (Get-Table @($w.Name, $w.Does) @($off | ForEach-Object { "| $(Format-Link $_) | $($about[$_]) |" }))) }
$rows = @(foreach ($group in $groups | Select-Object -Skip 1) { if (@($group[1] | Where-Object { $_ }).Count) { "- **$(Format-Name $group[0]):** $(($group[1] | ForEach-Object { "$(Format-Link $_)$(if ($say[$_]) { " ($(Format-Name $say[$_]))" })" }) -join ', ')" } })
if ($rows) { $lines += Get-Fold $w.QLinked $rows }
$rows = @(if ($rules) { "- **$($w.Rules):** $rules, [my/rules.md](my/rules.md)" }; if ($instead) { "- **$($w.Instead):** $($instead -join ', '), [my/agents](my/agents)" }; if ($ownOn) { "- **$($w.AddOns):** $(($ownOn | ForEach-Object { Format-Link $_ }) -join ', ')" }; if ($skills) { "- **$($w.Skills):** $(($skills | ForEach-Object { Format-Link $_ }) -join ', ')" })
if ($rows) { $lines += Get-Fold $w.QMine $rows }
$lines += Get-Fold $w.QWhen (@($w.WhenAsk, '') + @($w.Ask | ForEach-Object { "- $_" }) + @('', $w.WhenDo, '') + @($w.Do | ForEach-Object { "- $_" }) + @('', $w.WhenOwn))
$lines += Get-Fold $w.QChange (@($w.ChangeHint, '') + @($w.Change | ForEach-Object { "- $_" }))
$block = ($lines + @("<sub>$($w.Made)</sub>", '<!-- /setup-map -->')) -join "`n"

# ---- write what changed ----
# Only a pair of marks that stands once, each alone on its line, is ours to fill; anything else is the user's text. A file that is
# not UTF-8 is left alone, its letters would be lost.
$readme = Join-Path $ConfigDir 'README.md'; $old = ''; $unread = $false
if (Test-Path -LiteralPath $readme) { try { $old = [Text.UTF8Encoding]::new($false, $true).GetString([IO.File]::ReadAllBytes($readme)) } catch { $unread = $true } }
$from = [regex]::Matches($old, '(?m)^<!-- setup-map -->[ \t]*\r?$'); $to = [regex]::Matches($old, '(?m)^<!-- /setup-map -->[ \t]*\r?$')
$ours = $from.Count -eq 1 -and $to.Count -eq 1 -and $from[0].Index -lt $to[0].Index
$new = if ($unread) { $null } elseif (-not $old.Trim()) { "# agent-config`n`n$($w.Private)`n`n$block`n" } elseif ($ours) {
    $end = $to[0].Index + $to[0].Value.TrimEnd("`r").Length
    $old.Substring(0, $from[0].Index) + $(if ($old.Contains("`r`n")) { $block.Replace("`n", "`r`n") } else { $block }) + $old.Substring($end)
} else { $old }
$changed = @()
foreach ($f in @{ Path = (Join-Path $ConfigDir 'setup-map.svg'); Text = $picture }, @{ Path = $readme; Text = $new }) {
    if ($null -eq $f.Text) { continue }
    if ((Read-Text $f.Path).Replace("`r`n", "`n") -ceq $f.Text.Replace("`r`n", "`n")) { continue }
    $changed += Split-Path -Leaf $f.Path
    if (-not $DryRun) { [IO.File]::WriteAllText($f.Path, $f.Text, [Text.UTF8Encoding]::new($false)) }
}
"setup map: $(if (-not $changed) { 'up to date' } elseif ($DryRun) { "would renew $($changed -join ', ')" } else { "renewed $($changed -join ', ')" }) ($ConfigDir)"
if ($unread) { '  README.md is not saved as UTF-8, so it is left alone' }
elseif ($old.Trim() -and -not $ours) { '  to show it in your README.md, put these two lines in it, once, each alone on its line: <!-- setup-map --> and <!-- /setup-map -->' }
exit 0
