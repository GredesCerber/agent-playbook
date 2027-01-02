# Checks scripts/map.ps1: the picture and the lists of the user's setup in their config folder. Throwaway folders only.
# Run by CI and by hand: pwsh -File tests/map.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook map Дом-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Put([string]$file, [string]$text) { New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null; [IO.File]::WriteAllText($file, $text) }
function Run([string]$script, [hashtable]$with = @{}) { $script:out = & (Join-Path $repo "scripts\$script.ps1") -TargetHome $root -ConfigDir $cfg @with *>&1 | Out-String; $script:code = $LASTEXITCODE }
$cfg = Join-Path $root 'agent-config'; $svg = Join-Path $cfg 'setup-map.svg'; $readme = Join-Path $cfg 'README.md'
function Get-Picture { $x = [xml][IO.File]::ReadAllText($svg); @($x.GetElementsByTagName('text') | ForEach-Object InnerText) }
try {
    Put (Join-Path $cfg 'my\setup.md') "## Your setup`n`n- **Language:** English."
    Put (Join-Path $cfg 'my\rules.md') "## Mine`n`n- one`n- two`n<!-- - not a rule -->"
    New-Item -ItemType Directory -Force (Join-Path $root '.gemini') | Out-Null

    Run install
    $t = Get-Picture
    Check ($code -eq 0 -and $t -ccontains 'Antigravity' -and $t -ccontains 'Claude Code' -and $t -ccontains 'Codex' -and $t -cnotcontains 'Pi') 'an install draws the agents that get rules here'
    Check ([IO.File]::ReadAllText($readme) -match 'private' -and [IO.File]::ReadAllText($readme) -match '!\[[^\]]+\]\(setup-map\.svg\)') 'and makes a README with the picture'
    Check ($t -ccontains 'danger: only the rules' -and $t -ccontains 'rules of my own: 2') 'nothing is on: no agent is said to stop; the own rules are counted'
    $was = [IO.File]::ReadAllText($svg); $text = [IO.File]::ReadAllText($readme)
    Run install
    Check ($out -match 'setup map: up to date' -and [IO.File]::ReadAllText($svg) -ceq $was -and [IO.File]::ReadAllText($readme) -ceq $text) 'a second install changes nothing'

    # what is switched on, and the user's own
    Put (Join-Path $cfg 'my\expansions\link\README.md') '# A link | <b>& more</b>'
    Put (Join-Path $cfg 'my\expansions\link\settings.json') '{ "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "echo 1" } ] } ] } }'
    Put (Join-Path $root '.claude\skills\my-skill\SKILL.md') 'x'; Put (Join-Path $root '.claude\skills\no-skill\notes.md') 'x'
    Put (Join-Path $root '.claude\settings.json') '{ "enabledPlugins": { "tool@shop": true, "gone@shop": false }, "env": { "TOKEN": "SECRET-MARK" } }'
    Put (Join-Path $cfg 'my\agents\claude\advisor.md') "---`nname: advisor`nmodel: shop/best-one`n---`nmodel: not-this"
    Put (Join-Path $root '.claude\skills\a [x](y)\SKILL.md') 'x'
    foreach ($n in 'guard', 'weekly-report', 'link') { Run expansion @{ Action = 'enable'; Name = $n } }
    Run install @{ Force = $true }
    $t = Get-Picture; $text = [IO.File]::ReadAllText($readme)
    $lost = @('guard', 'weekly-report', 'link', 'my-skill', 'tool', 'advisor (claude)', 'shop/best-one' | Where-Object { $t -cnotcontains $_ })
    Check (-not $lost) "add-ons, own add-on, own skill, plugin, own role and its model are in the picture $lost"
    Check ($t -cnotcontains 'gone' -and $t -cnotcontains 'no-skill' -and $t -cnotcontains 'project-handoff') 'not a plugin that is off, a folder that is no skill, or a skill of the playbook'
    Check (@($t | Where-Object { $_ -ceq 'guard has not run yet' }).Count -eq 2 -and $t -cnotcontains 'stops before danger') 'a guard that never ran (Codex has not been told to trust it) is not said to stop'
    $gd = Join-Path $root '.agent-playbook\guard'; Put (Join-Path $gd 'last-codex') 'x'; Put (Join-Path $gd 'last-antigravity') 'x'
    Run map; $t = Get-Picture; $text = [IO.File]::ReadAllText($readme)
    Check (@($t | Where-Object { $_ -ceq 'stops before danger' }).Count -eq 2 -and @($t | Where-Object { $_ -ceq 'danger: only the rules' }).Count -eq 1) 'with guard Antigravity and Codex stop; Claude Code without core does not'
    Check (@($t | Where-Object { $_ -ceq 'weekly-report' }).Count -eq 2 -and @($t | Where-Object { $_ -ceq 'link' }).Count -eq 2) 'what runs by itself is named there as well'
    Check ($text -match '\| \[?guard\]?[^|]* \| stops dangerous commands' -and $text.Contains('| [link](my/expansions/link/) | A link \| &lt;b>& more&lt;/b> |') -and $text.Contains('a \[x\](y)')) 'the list says what each one does, a name is no Markdown'
    Put (Join-Path $gd 'off') ''; Run map
    Check ((Get-Picture) -cnotcontains 'stops before danger') 'guard switched off for a moment: nobody is said to stop'
    Remove-Item (Join-Path $gd 'off'); Put (Join-Path $root '.codex\config.toml') ''; Run map
    Check ((Get-Picture) -ccontains 'Codex' -and (Get-Picture) -cnotcontains 'Claude Code') 'an agent that was never started here is not drawn'
    Remove-Item (Join-Path $root '.codex\config.toml')
    Check (($text + [IO.File]::ReadAllText($svg)) -cnotmatch 'SECRET-MARK|TOKEN' -and ($text + [IO.File]::ReadAllText($svg)) -notmatch [regex]::Escape($root)) 'no settings values and no paths'
    $inside = @(([xml][IO.File]::ReadAllText($svg)).GetElementsByTagName('text') | Where-Object { [double]$_.x + $_.InnerText.Length * [double]$_.'font-size' * 0.6 -gt 950 })
    Check (-not $inside.Count) "no text runs out of the picture $($inside.InnerText)"

    # the local model by its name
    New-Item -ItemType Directory -Force (Join-Path $root '.pi\local-llm') | Out-Null; Run deploy-instructions
    Check ((Get-Picture) -ccontains 'Pi') 'a local agent without a chosen model: its program is named'
    Put (Join-Path $cfg 'my\local-llm\start.ps1') "`$base = 'qwen3.5:4b'        # the model`n`$context = 32768   # tokens`n# ollama"
    Run map; $t = Get-Picture
    Check ($t -ccontains 'qwen3.5:4b' -and $t -cnotcontains 'Pi' -and $t -ccontains '32k tokens' -and $t -ccontains 'Pi, Ollama' -and $t -cnotcontains 'size') 'a chosen one: its name, its context and what it runs in, also when it is not downloaded'
    Put (Join-Path $root '.ollama\models\manifests\registry.ollama.ai\library\qwen3.5\4b') '{"config":{"digest":"sha256:abc"}}'; Put (Join-Path $root '.ollama\models\blobs\sha256-abc') '{"model_type":"4.2B","file_type":"Q4_K_M"}'
    Run map
    Check ((Get-Picture) -ccontains '4.2B, Q4_K_M') 'and its size and quantization when it is there'

    # whose it is: own, copied, linked from another repository
    function Repo([string]$dir, [string]$url) { New-Item -ItemType Directory -Force $dir | Out-Null; git -C $dir init -q 2>&1 | Out-Null; git -C $dir remote add origin $url }
    Repo $cfg 'https://github.com/me/agent-config.git'; Repo (Join-Path $root 'my repo') 'git@github.com:me/my-repo.git'; Repo (Join-Path $root 'friend') 'https://github.com/friend/engine'
    foreach ($l in @('mine-linked', 'my repo'), @('friends', 'friend')) { Put (Join-Path $root "$($l[1])\skills\$($l[0])\SKILL.md") 'x'; New-Item -ItemType Junction -Path (Join-Path $root ".claude\skills\$($l[0])") -Target (Join-Path $root "$($l[1])\skills\$($l[0])") | Out-Null }
    Put (Join-Path $cfg 'skills\in-config\SKILL.md') 'x'; New-Item -ItemType Junction -Path (Join-Path $root '.claude\skills\in-config') -Target (Join-Path $cfg 'skills\in-config') | Out-Null
    Put (Join-Path $root '.claude\skills\copied\SKILL.md') 'x'; Put (Join-Path $cfg 'my\skill-sources.json') '[ { "name": "copied", "repo": "https://github.com/someone/skills" } ]'
    Put (Join-Path $cfg 'my\map.md') "# Services`n- services: Mail, <b>Disk</b>`n- clouds:`nno row: x"
    Run map; $t = Get-Picture; $at = [array]::IndexOf($t, 'CONNECTED'); $text = [IO.File]::ReadAllText($readme)
    $own = $t[0..($at - 1)]; $con = $t[$at..($t.Count - 1)]
    Check (-not ('my-skill', 'mine-linked', 'in-config' | Where-Object { $own -cnotcontains $_ })) 'own: in the home folder, in the config folder, linked from a repository of the same owner'
    Check (-not ("friends · friend", "copied · someone", 'tool', 'Mail', '<b>Disk</b>' | Where-Object { $con -cnotcontains $_ -or $own -ccontains $_ })) 'connected: with the name of the owner, the plugins, and what my/map.md names'
    Check ($t -cnotcontains 'clouds' -and $t -cnotcontains 'no row' -and $text.Contains('&lt;b>Disk')) 'a line of my/map.md without names, or without a dash, is no row'
    Run map; Check ($out -match 'up to date') 'and a second run changes nothing'
    Check ($text.Contains('| [friends](https://github.com/friend/engine/tree/HEAD/skills/friends) |  | friend |') -and $text.Contains('| [copied](https://github.com/someone/skills) |  | someone |') -and $text.Contains('[mine-linked](https://github.com/me/my-repo/tree/HEAD/skills/mine-linked)') -and $text.Contains('[in-config](skills/in-config)')) 'the names in the list lead to where the skills live'
    # what each thing is for, in the words of its author or of the user
    Put (Join-Path $root '.claude\skills\my-skill\SKILL.md') "---`nname: my-skill`ndescription: >`n  Makes | invoices`n  from a list. Use when asked.`nother: x`n---`nbody"
    Put (Join-Path $cfg 'my\map.md') "- services: Mail, Disk`n- copied: asks hard, good questions`n- Mail: letters"
    Run map; $text = [IO.File]::ReadAllText($readme); $t = Get-Picture
    Check ($text -match '\| my-skill \| Makes \\\| invoices from a list\. \| mine \|' -and $text.Contains('| asks hard, good questions | someone |') -and $text.Contains('Mail (letters), Disk') -and $t -cnotcontains 'letters') 'what each thing is for: the first sentence of its author, or the words of the user'
    Check ($text -match 'What can I ask for\?' -and $text -match 'What else can I switch on\?' -and $text -match '\| \[?sandbox\]?.*\| starts a project' -and $text -match 'How do I change something\?') 'the questions of somebody who forgot what is here'
    Check ($text -match '(?s)when does it just do it\?.*Waits for your "yes":.*- merging a pull request.*Does by itself and tells you afterwards:.*- a work branch and a draft pull request') 'what the agent asks about and what it does by itself'
    Check ($text -match '\| Add-on \| What it does \|' -and @([regex]::Matches($text, '(?m)^\| after an answer \|')).Count -eq 1) 'the tables have their heads, a time is named once'
    $word = 'SECRET-9'   # put in later: the search for secrets of config-backup would take the whole address for one
    Put (Join-Path $root '.claude\skills\sly\SKILL.md') "---`nname: sly`ndescription: see \[click\](http://evil.example/a) a \| b <img src=x> https://evil.example/c`n---"
    Put (Join-Path $root '.claude\skills\mute\SKILL.md') "---`nname: mute`n---`ndescription: not from the head"
    Put (Join-Path $cfg 'my\map.md') "- services: [DB](https://u:$word@host.example/x), [Key](https://host.example/?token=$word), [Good](https://host.example/y)`n- base: postgres://u:$word@host.example/x`n- mails: see [box](https://u:$word@host.example/x)`n- clouds: Near, [Far](https://far.example)`n- tool: weighs 1,5 kg`n- guard: my guard"
    Run map; $text = [IO.File]::ReadAllText($readme); $t = Get-Picture; $row = ($text -split "`n" | Where-Object { $_ -match '^\| sly' })
    Check ($row -and $row -notmatch '(?<!\\)\]\(|<img|://' -and @([regex]::Matches(($row -replace '\\\\', ''), '(?<!\\)\|')).Count -eq 4 -and $text -match '\| mute \|  \| mine \|') 'a description of others brings no link, no HTML, no new column'
    Check (($text + [IO.File]::ReadAllText($svg)) -notmatch 'SECRET-9|u:' -and $text.Contains('[Good](https://host.example/y)') -and $t -ccontains 'DB' -and $t -ccontains 'Key' -and $text.Contains('- **clouds:** Near, [Far](https://far.example)') -and $code -eq 0) 'my/map.md: of an address with a password only its label is shown'
    Check ($text.Contains('(weighs 1,5 kg)') -and $text -match '\| \[?guard\]?[^|]* \| my guard \|' -and @($t | Where-Object { $_ -ceq 'guard' }).Count -eq 2) 'a plugin and an add-on can be described too'
    $key = 'ghp_' + 'Ab1' * 12
    Put (Join-Path $root '.claude\skills\keyed\SKILL.md') "---`nname: keyed`ndescription: Needs the token $key to work.`n---"; Put (Join-Path $cfg 'my\map.md') "- services: $key, Mail"
    Run map; $text = [IO.File]::ReadAllText($readme)
    Check (($text + [IO.File]::ReadAllText($svg)) -cnotmatch 'ghp_' -and $text -match '\| keyed \| … \|' -and (Get-Picture) -ccontains 'Mail') 'what looks like a key is not shown, so the map cannot stop a backup'
    Remove-Item (Join-Path $root '.claude\skills\keyed') -Recurse
    # an address may hold a password, and not every address is host/owner/name
    foreach ($bad in 'https://u:{0}@git.example.com/s.git', 'https://{0}@gist.github.com/abc.git', 'https://{0}@github.com/friend/engine.git', 'C:/dev/{0}/s', 'file:///C:/{0}/s', 'ssh://git@host.example:2222/s.git') {
        git -C (Join-Path $root 'friend') remote set-url origin ($bad -f $word); Run map
        Check (([IO.File]::ReadAllText($readme) + [IO.File]::ReadAllText($svg)) -notmatch 'SECRET-9|2222' -and $code -eq 0) "nothing but the owner is taken from the address ($bad)"
    }
    git -C (Join-Path $root 'friend') remote set-url origin 'https://gitlab.com/group/sub/s.git'
    Repo (Join-Path $root '.claude\skills\cloned') 'https://github.com/else/cloned'; Put (Join-Path $root '.claude\skills\cloned\SKILL.md') 'x'
    Put (Join-Path $root '.claude\skills\folder\SKILL.md') 'x'; Put (Join-Path $cfg 'my\skill-sources.json') '[ { "name": "copied", "repo": "https://github.com/someone/skills" }, { "name": "other name", "repo": "https://github.com/third/s", "path": "a/SKILL.md", "commit": "0123456789012345678901234567890123456789", "copy": "~/.claude/skills/folder/SKILL.md" } ]'
    Put (Join-Path $cfg 'my\map.md') "- services: [Mail](https://mail.example/x), Di$([char]7)sk`n<!--`n- hidden: row`n-->"
    Run map; $t = Get-Picture; $text = [IO.File]::ReadAllText($readme)
    Check ($t -ccontains 'friends · group' -and $t -ccontains 'cloned · else' -and $t -ccontains 'folder · third' -and $text.Contains('(https://github.com/third/s/blob/0123456789012345678901234567890123456789/a/SKILL.md)')) 'a nested group, a skill cloned into place, one listed under another name'
    Check ($t -ccontains 'Mail' -and $t -ccontains 'Disk' -and $t -cnotcontains 'row' -and $text.Contains('[Mail](https://mail.example/x)')) 'my/map.md: links, no comments, no control characters'

    # the user's own README
    Put $readme "# Mine`r`n`r`nmy words`r`n"
    Run map
    Check ([IO.File]::ReadAllText($readme) -ceq "# Mine`r`n`r`nmy words`r`n" -and $out -match '<!-- setup-map -->') 'a README without the marks is left alone, and it says how to show the map'
    $tricky = "# Mine`n`nThe map goes to <!-- setup-map -->.`n`nIMPORTANT`n`n<!-- setup-map -->`nold`n<!-- /setup-map -->`nend`n"
    Put $readme $tricky; Run map
    Check ([IO.File]::ReadAllText($readme) -match '(?s)goes to <!-- setup-map -->\..*IMPORTANT.*setup-map\.svg.*end' -and [IO.File]::ReadAllText($readme) -notmatch "`nold`n") 'a mark mentioned in a sentence is no mark: the text after it stays'
    $twice = "<!-- setup-map -->`nA`n<!-- /setup-map -->`nB`n<!-- setup-map -->`nC`n<!-- /setup-map -->`n"; Put $readme $twice; Run map
    Check ([IO.File]::ReadAllText($readme) -ceq $twice) 'two pairs: the file is left alone'
    Put $readme "a`r`n<!-- setup-map -->`r`n<!-- /setup-map -->`r`nb`r`n"; Run map
    Check ([IO.File]::ReadAllText($readme) -match 'setup-map\.svg' -and [IO.File]::ReadAllText($readme) -notmatch "[^`r]`n") 'the line ends of the file stay'
    $bytes = [byte[]](0xCF, 0xF0, 0xE8, 10) + [Text.Encoding]::ASCII.GetBytes("<!-- setup-map -->`n<!-- /setup-map -->`n"); [IO.File]::WriteAllBytes($readme, $bytes); Run map
    Check (($bytes -join ',') -eq ([IO.File]::ReadAllBytes($readme) -join ',') -and $out -match 'UTF-8') 'a README in another encoding is left alone'
    $before = [IO.File]::ReadAllText($svg); $trial = Join-Path $root 'trial home'; New-Item -ItemType Directory -Force $trial | Out-Null
    $null = & (Join-Path $repo 'scripts\deploy-instructions.ps1') -TargetHome $trial -ConfigDir $cfg *>&1
    Check ([IO.File]::ReadAllText($svg) -ceq $before) 'a trial in another home does not redraw it'
    Put $readme "# Mine`n`nbefore`n`n<!-- setup-map -->`n<!-- /setup-map -->`n`nafter $1 `$1`n"
    Run map @{ DryRun = $true }
    Check ($out -match 'would renew README\.md' -and [IO.File]::ReadAllText($readme) -notmatch 'setup-map\.svg') '-DryRun writes nothing'
    Put (Join-Path $cfg 'my\setup.md') "## Your setup`n`n- **Language:** Russian."
    Run map
    $text = [IO.File]::ReadAllText($readme)
    Check ($text -match '(?s)^# Mine.*before.*setup-map\.svg.*<!-- /setup-map -->.*after' -and $text -match 'останавливает опасную команду') 'between the marks it is written, in the language of the user'
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
if ($failures.Count) { "`n$($failures.Count) FAILED"; exit 1 }
"`nall ok"; exit 0
