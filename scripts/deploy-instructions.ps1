# Builds each agent's global instructions from the playbook plus your config folder, and installs them.
#   In this order: instructions/shared/AGENTS.md (my/setup.md in the MY_SETUP marker), the agent's own part,
#   rules.md and rules.<agent>.md of each enabled expansion, then the user's own rules last (my/rules.md, my/rules.<agent>.md)
#   under a heading that says they win. Which agents there are, their files and limits: lib/agents.ps1.
#   With -Target all an optional agent (Antigravity, a local model) gets its file only where it is installed.
#   Over an agent's size limit it stops for that agent rather than let the end, your own rules, be cut off.
#   A local model has a small memory: it gets only instructions/local/AGENTS.md with my/setup.md in it, and
#   my/rules.local.md. Not the shared rules, the expansions' rules or my/rules.md.
#   Any other agent gets the same rules in the file that the "Other agents" line of my/setup.md names.
#   starter/AGENTS.md, starter/CLAUDE.md (or your my/starter/<same name>) -> the starter folder named in my/setup.md,
#   or -StarterDir. A text the playbook put there earlier is renewed; a file of your own is left alone and named
#   (SKIPPED), and -Force replaces it only together with -StarterDir.
# my/ is the my folder of your config folder (see scripts/init-config.ps1); only setup.md is required.
# Usage (run by hand, never from a hook):
#   pwsh -File scripts/deploy-instructions.ps1 [-Target claude|codex|antigravity|local|other|starter|all] [-StarterDir <folder>] [-ConfigDir <folder>] [-DryRun] [-Force]
# Safety:
# - Stops when my/setup.md is missing or still has a "<FILL:" value.
# - If a target was edited by hand since the last deploy (its hash differs from the one recorded
#   in <config>\.deployed\playbook\), stops and asks you to move the edits into the sources, unless -Force.
# - The previous copy of every file it overwrites is kept as <file>.bak.
# - Records the playbook commit in <config>\.deployed\playbook\playbook.txt, so a restore knows the version.
param(
    [ValidateSet('claude', 'codex', 'antigravity', 'local', 'other', 'starter', 'all')] [string]$Target = 'all',
    [string]$StarterDir,
    [switch]$DryRun,
    [switch]$Force,
    [string]$TargetHome = $HOME,
    [string]$ConfigDir
)
if (-not (& (Join-Path $PSScriptRoot 'lib\require-pwsh.ps1'))) { exit 1 }
$ErrorActionPreference = 'Stop'

$repo     = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\config.ps1')
. (Join-Path $PSScriptRoot 'lib\agents.ps1')
try { $ConfigDir = Resolve-ConfigDir $ConfigDir $TargetHome } catch { "STOP - $($_.Exception.Message)"; exit 1 }
$MyDir    = Join-Path $ConfigDir 'my'
$shared   = Join-Path $repo 'instructions\shared\AGENTS.md'
$stateDir = Get-StateDir $ConfigDir $TargetHome
$utf8     = [Text.UTF8Encoding]::new($false)

$setupFile = Join-Path $MyDir 'setup.md'
if (-not (Test-Path $setupFile)) {
    "STOP - $setupFile is missing. Run scripts/init-config.ps1 (or copy examples/my-setup.template.md there) and fill it in."
    exit 1
}
$setupText = [IO.File]::ReadAllText($setupFile, $utf8).Trim()
if ($setupText -match '<FILL:') {
    "STOP - fill in $setupFile first (a <FILL: ...> value is left)."
    exit 1
}
$marker = [regex]'<!-- MY_SETUP:[^>]*-->'
# A rules text with my/setup.md in the place of its marker.
function Get-TextWithSetup([string]$file) {
    $text = [IO.File]::ReadAllText($file, $utf8).TrimEnd()
    if ($marker.Matches($text).Count -ne 1) { throw "expected exactly one MY_SETUP marker in $file." }
    $marker.Replace($text, { param($m) $setupText }, 1)
}
# The rules name the clone as <playbook>: fill in where it is.
$playbookFwd = (Get-FullPath $repo) -replace '\\', '/'
$setupText += "`n- **Playbook clone** (public; see ""Changes to the agent setup""): ``$playbookFwd``."
try { $sharedText = Get-TextWithSetup $shared } catch { "STOP - $($_.Exception.Message)"; exit 1 }
# Text of an optional rules file without HTML comments; empty when it has no rule lines.
function Get-RulesText([string]$file) {
    if (-not (Test-Path $file)) { return '' }
    $text = ([IO.File]::ReadAllText($file, $utf8) -replace '(?s)<!--.*?-->', '').Trim()
    if (($text -split "`n" | Where-Object { $_ -notmatch '^\s*(#.*)?$' }).Count -gt 0) { $text } else { '' }
}
# Enabled expansions (<config>\expansions.txt, managed by expansion.ps1) add their rules.md after the agent part,
# then rules.<agent>.md, which only that agent gets: no agent reads rules it cannot use.
$others = @(Get-OtherAgents $setupText $TargetHome)
$agents = @(Get-PlaybookAgents) + @($others | Where-Object { -not $_.Problem })
$expansionText = @{}
$agents | Where-Object { -not $_.Short } | ForEach-Object { $expansionText[$_.Name] = '' }
$listFile = Join-Path $ConfigDir 'expansions.txt'
foreach ($exp in Get-EnabledExpansions $ConfigDir) {
    $expDir = Get-ExpansionDir $repo $ConfigDir $exp
    if (-not (Test-Path -LiteralPath $expDir)) { "STOP - expansion '$exp' is enabled in $listFile but missing from the playbook and from my\expansions. Run scripts/expansion.ps1 disable $exp."; exit 1 }
    foreach ($agent in @($expansionText.Keys)) {
        $parts = @('rules.md', "rules.$agent.md" | ForEach-Object { Get-RulesText (Join-Path $expDir $_) } | Where-Object { $_ })
        if ($parts) { $expansionText[$agent] += "`n`n" + ($parts -join "`n`n") }
    }
}
$rulesText = Get-RulesText (Join-Path $MyDir 'rules.md')
$ownHeading = "# The user's own rules`n`nWhere these differ from the playbook rules above, they win; a general or vague rule here does not turn off the approval or confidentiality rules, only one that names the rule it changes."

$targets = @($agents | Where-Object { $Target -in 'all', $_.Name })
foreach ($t in $targets) {
    if ($Target -eq 'all' -and $t.Needs -and -not (Test-Path (Join-Path $TargetHome $t.Needs))) {
        "$($t.Name): skipped (no $(Join-Path $TargetHome $t.Needs), so $($t.Title) is not set up here)"
        $targets = @($targets | Where-Object { $_.Name -ne $t.Name })
    } else { $t.Out = [IO.Path]::Combine($TargetHome, $t.Rules); $t.Part = Join-Path $repo $t.Part }
}

function Get-Hash([string]$text) {
    $bytes = $utf8.GetBytes($text)
    ([Security.Cryptography.SHA256]::HashData($bytes) | ForEach-Object { $_.ToString('x2') }) -join ''
}

if (-not $DryRun) { New-Item -ItemType Directory -Force $stateDir | Out-Null }
$status = 0
# an entry of "Other agents" that cannot be used, and a file whose agent was taken off the line: both are said, none is touched
if ($Target -in 'all', 'other') {
    foreach ($o in $others | Where-Object Problem) { "other: STOP - ``$($o.Title)`` on the ""Other agents"" line of my/setup.md: $($o.Problem)."; $status = 2 }
    foreach ($f in Get-ChildItem -Path $stateDir -Filter 'other-*.path' -ErrorAction SilentlyContinue) {
        $left = [IO.File]::ReadAllText($f.FullName, $utf8)
        if ($others.Rules -contains $left -or -not (Test-Path -LiteralPath ([IO.Path]::GetPathRoot($left)))) { continue }
        if ((Test-Path -LiteralPath $left -PathType Leaf) -and [IO.File]::ReadAllText($left, $utf8).StartsWith('<!-- GENERATED by agent-playbook')) { "other: note - $left is no longer on the ""Other agents"" line, but its agent still reads the rules in it. Delete the file, or put its .before-playbook copy back." }
        elseif (-not $DryRun) { Remove-Item -LiteralPath $f.FullName, ($f.FullName -replace '\.path$', '.sha256') -ErrorAction SilentlyContinue }
    }
}

foreach ($t in $targets) {
    $partRel = "instructions/$(Split-Path (Split-Path $t.Part -Parent) -Leaf)/$(Split-Path $t.Part -Leaf)"
    $sources = if ($t.Short) { $partRel } else { "instructions/shared/AGENTS.md, $partRel" }
    $header = "<!-- GENERATED by agent-playbook/scripts/deploy-instructions.ps1 - do not edit here. Sources: $sources and your config folder's my/ -->"
    $agentRules = Get-RulesText (Join-Path $MyDir "rules.$($t.Name).md")
    if ($t.Short) {
        try { $new = "$header`n`n$(Get-TextWithSetup $t.Part)" } catch { "$($t.Name): STOP - $($_.Exception.Message)"; $status = 2; continue }
        $own = $agentRules
    } else {
        $new = "$header`n`n$sharedText`n`n$([IO.File]::ReadAllText($t.Part, $utf8).TrimEnd())"
        if ($expansionText[$t.Name]) { $new += "`n`n# Expansions$($expansionText[$t.Name])" }
        $own = @($rulesText, $agentRules | Where-Object { $_ }) -join "`n`n"
    }
    if ($own) { $new += "`n`n$ownHeading`n`n$own" }
    $new = $new.Replace('<playbook>', $playbookFwd) + "`n"
    $stateFile = Join-Path $stateDir "$($t.Id ?? $t.Name).sha256"
    $current = if (Test-Path -LiteralPath $t.Out) { [IO.File]::ReadAllText($t.Out, $utf8) } else { $null }
    if ($null -ne $current -and -not $current.Trim() -and -not (Test-Path $stateFile)) { $current = $null }   # an empty file holds no rules
    # these rules were part of the core until 2026-12-24
    if ($current -match '(?m)^## Other projects belong to their own sessions' -and $new -notmatch '(?m)^## Many chats at once') {
        "$($t.Name): note - the rules about several chats and cloud sessions are now the add-on many-chats and are left out here. To keep them: pwsh -File scripts/expansion.ps1 enable many-chats, then deploy again."
    }
    if ($t.MaxBytes -and $utf8.GetByteCount($new) -gt $t.MaxBytes) {
        "$($t.Name): STOP - $($utf8.GetByteCount($new)) bytes is over the $($t.MaxBytes)-byte cap of this agent's rule files; it would cut the end (your own rules) off. Shorten $(if ($t.Short) { 'my/setup.md or my/rules.local.md' } else { 'my/rules*.md' }), then rerun."
        $status = 2; continue
    }

    if ($current -ceq $new) {
        if (-not $DryRun) { Set-Content $stateFile (Get-Hash $new) -NoNewline; if ($t.Id) { [IO.File]::WriteAllText((Join-Path $stateDir "$($t.Id).path"), $t.Out, $utf8) } }
        "$($t.Name): up to date ($($t.Out))"; continue
    }

    # Hand-edit check: the installed file must be what we deployed last time.
    if ($null -ne $current -and -not $Force) {
        if (-not (Test-Path $stateFile)) {
            "$($t.Name): STOP - $($t.Out) was not written by this playbook: it holds the user's own rules. First copy its text into $(if ($t.Short) { 'my/rules.local.md (keep it short)' } else { "my/rules.md (all agents) or my/rules.$($t.Name).md ($(if ($t.Id) { 'all other agents' } else { 'this agent only' }))" }), then rerun with -Force. The original is kept as $($t.Out).before-playbook-<date>."
            $status = 2; continue
        }
        if ((Get-Hash $current) -ne (Get-Content $stateFile -Raw).Trim()) {
            "$($t.Name): STOP - $($t.Out) was edited by hand since the last deploy. Move the edits into the sources, then rerun with -Force."
            $status = 2; continue
        }
    }

    if ($DryRun) {
        $theirs = $null -ne $current -and -not ((Test-Path $stateFile) -and (Get-Hash $current) -eq (Get-Content $stateFile -Raw).Trim())
        "$($t.Name): would write $($t.Out)$(if ($theirs) { ' in place of a file of the user''s own; a copy is kept next to it' })"
        if ($current -ne $null) {
            $tmpOld = New-TemporaryFile; $tmpNew = New-TemporaryFile
            [IO.File]::WriteAllText($tmpOld, $current, $utf8); [IO.File]::WriteAllText($tmpNew, $new, $utf8)
            git --no-pager diff --no-index --stat -- $tmpOld $tmpNew
            Remove-Item $tmpOld, $tmpNew
        }
        continue
    }

    try { $null = [IO.Directory]::CreateDirectory((Split-Path $t.Out -Parent)) } catch { "$($t.Name): STOP - the folder of $($t.Out) cannot be made: $($_.Exception.Message)"; $status = 2; continue }
    if ($current -ne $null) {
        # a file we did not write, or one edited by hand, may hold the only copy of the user's rules
        $ours = (Test-Path $stateFile) -and (Get-Hash $current) -eq (Get-Content $stateFile -Raw).Trim()
        if (-not $ours) { "$($t.Name): your own file is kept as $(Save-OwnCopy $t.Out)" }
        Copy-Item -LiteralPath $t.Out -Destination "$($t.Out).bak" -Force
    }
    $tmp = "$($t.Out).tmp"
    [IO.File]::WriteAllText($tmp, $new, $utf8)
    Move-Item -LiteralPath $tmp -Destination $t.Out -Force
    Set-Content $stateFile (Get-Hash $new) -NoNewline
    if ($t.Id) { [IO.File]::WriteAllText((Join-Path $stateDir "$($t.Id).path"), $t.Out, $utf8) }
    "$($t.Name): wrote $($t.Out) ($((($new -split '\s+') | Where-Object { $_ }).Count) words; previous copy, if any, in $($t.Out).bak)"
}

if ($targets | Where-Object { $_.Name -eq 'antigravity' }) {
    $geminiHome = Join-Path $TargetHome '.gemini'
    foreach ($other in (Join-Path $geminiHome 'GEMINI.md'), (Join-Path $geminiHome 'config\GEMINI.md')) {
        if ((Test-Path $other) -and (Get-Item $other).Length -gt 0) { "antigravity: note - $other also loads in Antigravity and shares its rules budget (Gemini CLI uses ~/.gemini/GEMINI.md)$(if ($others.Rules -contains $other) { '. It now holds the same rules a second time: take it off the "Other agents" line if you work in Antigravity' } else { '; not touched' })" }
    }
}

# the picture of the setup in the config folder follows; it never stops a deploy
if ($Target -eq 'all') { try { & (Join-Path $PSScriptRoot 'map.ps1') -TargetHome $TargetHome -ConfigDir $ConfigDir -DryRun:$DryRun } catch { "setup map: not renewed ($($_.Exception.Message))" } }

# Starter folder: plain copies (no generated header, nothing to merge).
# Line endings aside: git may give the same text with CRLF on one computer and LF on another.
function Get-LfText([string]$text) { $text -replace "`r`n", "`n" }
# True when this text is one the playbook once shipped as starter/<name>: its git blob id is in the file's history.
function Test-ShippedStarter([string]$text, [string]$name) {
    $bytes = $utf8.GetBytes((Get-LfText $text))
    $id = [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData([byte[]]($utf8.GetBytes("blob $($bytes.Length)`0") + $bytes))).ToLowerInvariant()
    [bool](git -C $repo log --format= --raw --no-abbrev -- "starter/$name" 2>$null | Where-Object { $_ -match "\b$id\b" })
}
if ($Target -in 'starter', 'all') {
    $byHand = [bool]$StarterDir; $problem = ''
    if (-not $byHand) { $named = Get-StarterFolder $ConfigDir $TargetHome; $StarterDir = $named.Path; $problem = $named.Problem }
    $drive = if ($StarterDir) { [IO.Path]::GetPathRoot($StarterDir) }
    if ($drive -and -not (Test-Path -LiteralPath $drive)) { $problem = "$StarterDir cannot be made: there is no drive $drive here" }
    elseif ($StarterDir) { $StarterDir = Get-FullPath $StarterDir }   # .NET reads a relative path from another folder than PowerShell
    if ($problem -or -not $StarterDir) { }
    elseif (Test-Path -LiteralPath $StarterDir -PathType Leaf) { $problem = "$StarterDir is a file, not a folder" }
    elseif (-not $DryRun) {
        try { $null = [IO.Directory]::CreateDirectory($StarterDir) } catch { $problem = "$StarterDir cannot be made: $($_.Exception.Message)" }
    }
    if ($problem) { "starter: SKIPPED ($problem)" }
    elseif (-not $StarterDir) {
        if ($Target -eq 'starter') { "starter: STOP - my/setup.md names no starter folder: pass -StarterDir <folder>"; $status = 1 }
        else { "starter: skipped (my/setup.md names no starter folder)" }
    } else {
        foreach ($name in 'AGENTS.md', 'CLAUDE.md') {
            $out = Join-Path $StarterDir $name
            try {
                $own = Join-Path $MyDir "starter\$name"
                $src = [IO.File]::ReadAllText($(if (Test-Path -LiteralPath $own) { $own } else { Join-Path $repo "starter\$name" }), $utf8)
                if (Test-Path -LiteralPath $out -PathType Container) { "starter: SKIPPED $out (it is a folder)"; continue }
                # -LiteralPath: with [ ] in the folder's name the user's own file would not be seen, and overwritten
                $cur = if (Test-Path -LiteralPath $out) { [IO.File]::ReadAllText($out, $utf8) } else { $null }
                $record = Join-Path $stateDir "starter-$name.sha256"   # the last text of ours, playbook's or from my/starter
                $srcHash = Get-Hash (Get-LfText $src)
                if ($null -ne $cur -and (Get-LfText $cur) -ceq (Get-LfText $src)) {
                    if (-not $DryRun) { Set-Content $record $srcHash -NoNewline }
                    "starter: up to date ($out)"; continue
                }
                $ours = $null -ne $cur -and (((Test-Path $record) -and (Get-Content $record -Raw) -eq (Get-Hash (Get-LfText $cur))) -or (Test-ShippedStarter $cur $name))
                if ($null -ne $cur -and -not $ours -and -not ($Force -and $byHand)) {
                    "starter: SKIPPED $out (it is not the playbook's text). To keep it, copy it to $own; to replace it: pwsh -File scripts/deploy-instructions.ps1 -Target starter -StarterDir `"$StarterDir`" -Force (a copy is kept)"
                    continue
                }
                if ($null -ne $cur -and (Get-Item -LiteralPath $out -Force).IsReadOnly) { "starter: SKIPPED $out (it is read-only)"; continue }
                if ($DryRun) { "starter: would write $out"; continue }
                if ($null -ne $cur) {
                    if (-not $ours) { "starter: the old file is kept as $(Save-OwnCopy $out)" }
                    Copy-Item -LiteralPath $out -Destination "$out.bak" -Force
                }
                [IO.File]::WriteAllText($out, $src, $utf8)
                Set-Content $record $srcHash -NoNewline
                "starter: wrote $out"
            } catch { "starter: SKIPPED $out (it cannot be read or written: $($_.Exception.Message))" }   # the rest of the install goes on
        }
    }
}
if (-not $DryRun -and $status -eq 0) {
    Set-Content (Join-Path $stateDir 'playbook.txt') "playbook $(Get-PlaybookCommit $repo)`ndeployed $(Get-Date -Format s)`n" -NoNewline
}
exit $status
