# Builds each agent's global instructions from the playbook plus your config folder, and installs them.
#   In this order: instructions/shared/AGENTS.md (my/setup.md in the MY_SETUP marker), the agent's own part,
#   rules.md and rules.<agent>.md of each enabled expansion, then the user's own rules last (my/rules.md, my/rules.<agent>.md)
#   under a heading that says they win. Which agents there are, their files and limits: lib/agents.ps1.
#   With -Target all an optional agent (Antigravity, a local model) gets its file only where it is installed.
#   Over an agent's size limit it stops for that agent rather than let the end, your own rules, be cut off.
#   A local model has a small memory: it gets only instructions/local/AGENTS.md with my/setup.md in it, and
#   my/rules.local.md. Not the shared rules, the expansions' rules or my/rules.md.
#   starter/AGENTS.md, starter/CLAUDE.md (or your my/starter/<same name>) -> -StarterDir, else the folder on the
#   "Starter folder" line of my/setup.md (none there: skipped)
# my/ is the my folder of your config folder (see scripts/init-config.ps1); only setup.md is required.
# Usage (run by hand, never from a hook):
#   pwsh -File scripts/deploy-instructions.ps1 [-Target claude|codex|antigravity|local|starter|all] [-StarterDir <folder>] [-ConfigDir <folder>] [-DryRun] [-Force]
# Safety:
# - Stops when my/setup.md is missing or still has a "<FILL:" value.
# - If a target was edited by hand since the last deploy (its hash differs from the one recorded
#   in <config>\.deployed\playbook\), stops and asks you to move the edits into the sources, unless -Force.
# - A starter file is replaced only while it is still what was deployed (recorded the same way) or an earlier
#   version of the playbook's own text; one you wrote or edited is left alone and named as SKIPPED, unless -Force comes with -StarterDir.
# - The previous copy of every file it overwrites is kept as <file>.bak.
# - Records the playbook commit in <config>\.deployed\playbook\playbook.txt, so a restore knows the version.
param(
    [ValidateSet('claude', 'codex', 'antigravity', 'local', 'starter', 'all')] [string]$Target = 'all',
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
$agents = @(Get-PlaybookAgents)
$expansionText = @{}
$agents | Where-Object { -not $_.Short } | ForEach-Object { $expansionText[$_.Name] = '' }
$listFile = Join-Path $ConfigDir 'expansions.txt'
if (Test-Path $listFile) {
    foreach ($exp in Get-Content $listFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^#' } | ForEach-Object { Resolve-ExpansionName $_ }) {
        $expDir = Join-Path $repo "expansions\$exp"
        if (-not (Test-Path $expDir)) { "STOP - expansion '$exp' is enabled in $listFile but missing from the playbook. Run scripts/expansion.ps1 disable $exp."; exit 1 }
        foreach ($agent in @($expansionText.Keys)) {
            $parts = @('rules.md', "rules.$agent.md" | ForEach-Object { Get-RulesText (Join-Path $expDir $_) } | Where-Object { $_ })
            if ($parts) { $expansionText[$agent] += "`n`n" + ($parts -join "`n`n") }
        }
    }
}
$rulesText = Get-RulesText (Join-Path $MyDir 'rules.md')
$ownHeading = "# The user's own rules`n`nWhere these differ from the playbook rules above, they win; a general or vague rule here does not turn off the approval or confidentiality rules, only one that names the rule it changes."

$targets = @($agents | Where-Object { $Target -in 'all', $_.Name })
foreach ($t in $targets) {
    if ($Target -eq 'all' -and $t.Needs -and -not (Test-Path (Join-Path $TargetHome $t.Needs))) {
        "$($t.Name): skipped (no $(Join-Path $TargetHome $t.Needs), so $($t.Title) is not set up here)"
        $targets = @($targets | Where-Object { $_.Name -ne $t.Name })
    } else { $t.Out = Join-Path $TargetHome $t.Rules; $t.Part = Join-Path $repo $t.Part }
}

function Get-Hash([string]$text) {
    $bytes = $utf8.GetBytes($text)
    ([Security.Cryptography.SHA256]::HashData($bytes) | ForEach-Object { $_.ToString('x2') }) -join ''
}

if (-not $DryRun) { New-Item -ItemType Directory -Force $stateDir | Out-Null }
$status = 0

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
    $stateFile = Join-Path $stateDir "$($t.Name).sha256"
    $current = if (Test-Path $t.Out) { [IO.File]::ReadAllText($t.Out, $utf8) } else { $null }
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
        if (-not $DryRun) { Set-Content $stateFile (Get-Hash $new) -NoNewline }
        "$($t.Name): up to date ($($t.Out))"; continue
    }

    # Hand-edit check: the installed file must be what we deployed last time.
    if ($null -ne $current -and -not $Force) {
        if (-not (Test-Path $stateFile)) {
            "$($t.Name): STOP - $($t.Out) was not written by this playbook: it holds the user's own rules. First copy its text into $(if ($t.Short) { 'my/rules.local.md (keep it short)' } else { "my/rules.md (all agents) or my/rules.$($t.Name).md (this agent only)" }), then rerun with -Force. The original is kept as $($t.Out).before-playbook-<date>."
            $status = 2; continue
        }
        if ((Get-Hash $current) -ne (Get-Content $stateFile -Raw).Trim()) {
            "$($t.Name): STOP - $($t.Out) was edited by hand since the last deploy. Move the edits into the sources, then rerun with -Force."
            $status = 2; continue
        }
    }

    if ($DryRun) {
        "$($t.Name): would write $($t.Out)"
        if ($current -ne $null) {
            $tmpOld = New-TemporaryFile; $tmpNew = New-TemporaryFile
            [IO.File]::WriteAllText($tmpOld, $current, $utf8); [IO.File]::WriteAllText($tmpNew, $new, $utf8)
            git --no-pager diff --no-index --stat -- $tmpOld $tmpNew
            Remove-Item $tmpOld, $tmpNew
        }
        continue
    }

    New-Item -ItemType Directory -Force (Split-Path $t.Out -Parent) | Out-Null
    if ($current -ne $null) {
        # a file we did not write, or one edited by hand, may hold the only copy of the user's rules
        $ours = (Test-Path $stateFile) -and (Get-Hash $current) -eq (Get-Content $stateFile -Raw).Trim()
        if (-not $ours) { "$($t.Name): your own file is kept as $(Save-OwnCopy $t.Out)" }
        Copy-Item $t.Out "$($t.Out).bak" -Force
    }
    $tmp = "$($t.Out).tmp"
    [IO.File]::WriteAllText($tmp, $new, $utf8)
    Move-Item $tmp $t.Out -Force
    Set-Content $stateFile (Get-Hash $new) -NoNewline
    "$($t.Name): wrote $($t.Out) ($((($new -split '\s+') | Where-Object { $_ }).Count) words; previous copy, if any, in $($t.Out).bak)"
}

if ($targets | Where-Object { $_.Name -eq 'antigravity' }) {
    $geminiHome = Join-Path $TargetHome '.gemini'
    foreach ($other in (Join-Path $geminiHome 'GEMINI.md'), (Join-Path $geminiHome 'config\GEMINI.md')) {
        if ((Test-Path $other) -and (Get-Item $other).Length -gt 0) { "antigravity: note - $other also loads in Antigravity and shares its rules budget (Gemini CLI uses ~/.gemini/GEMINI.md); not touched" }
    }
}

# True when $file is an earlier version of starter/$name in this clone's history: installs from before the hash was
# recorded. git compares the whole text, line endings aside. Not in the history (a zip, a shallow clone): false, the file stays.
function Test-EarlierStarter([string]$name, [string]$file) {
    $blob = git -C $repo hash-object --path "starter/$name" -- (Get-FullPath $file) 2>$null
    if ($LASTEXITCODE -or -not $blob) { return $false }
    [bool](git -C $repo log -1 --format=%H "--find-object=$blob" -- "starter/$name" 2>$null)
}

# Starter folder: plain copies (no generated header, nothing to merge). A folder or file that cannot be written (another
# drive on this computer, a file in the way, no rights) is reported as "SKIPPED - " and does not stop the rest of an install.
if ($Target -in 'starter', 'all') {
    $replaceOwn = $Force -and $StarterDir   # -Force meant for the rules must not reach a folder nobody named in this run
    $failed = $false
    if (-not $StarterDir) {
        $named = Get-StarterSetting $ConfigDir $TargetHome
        $StarterDir = $named.Dir
        if ($named.Unread) {
            "starter: SKIPPED - the path on the ""Starter folder"" line in $setupFile cannot be read: '$($named.Unread)'. Write it in backticks and from the drive letter, like ``C:\dev\new-project``, or write ``none``."
            $failed = $true
        }
        elseif ($StarterDir) { }
        elseif ($Target -eq 'starter') { "starter: STOP - pass -StarterDir <folder>, or name it on the ""Starter folder"" line in $setupFile"; $status = 1 }
        else { "starter: skipped (no -StarterDir given and no folder on the ""Starter folder"" line in my/setup.md)" }
    }
    if ($StarterDir) {
        try {
            if (-not [IO.Path]::IsPathFullyQualified($StarterDir)) { $StarterDir = Get-FullPath $StarterDir }
            New-Folder $StarterDir -DryRun:$DryRun
        } catch {
            "starter: SKIPPED - the folder $StarterDir cannot be made here ($($_.Exception.Message)). Correct the ""Starter folder"" line in $setupFile (``none`` there: no such folder), or pass another -StarterDir."
            $StarterDir = ''; $failed = $true
        }
    }
    if ($StarterDir) {
        foreach ($name in 'AGENTS.md', 'CLAUDE.md') {
            $out = Join-Path $StarterDir $name
            try {
                $own = Join-Path $MyDir "starter\$name"
                $src = [IO.File]::ReadAllText($(if (Test-Path -LiteralPath $own) { $own } else { Join-Path $repo "starter\$name" }), $utf8)
                $cur = if (Test-Path -LiteralPath $out) { [IO.File]::ReadAllText($out, $utf8) } else { $null }
                $stateFile = Join-Path $stateDir "starter-$name.sha256"
                if ($cur -ceq $src) {
                    if (-not $DryRun) { Set-Content -LiteralPath $stateFile (Get-Hash $src) -NoNewline }
                    "starter: up to date ($out)"; continue
                }
                $ours = $false
                if ($null -ne $cur) {
                    # the record does not say which folder it is about: a text it does not know may still be an earlier one of ours
                    $ours = ((Test-Path -LiteralPath $stateFile) -and (Get-Hash $cur) -eq (Get-Content -LiteralPath $stateFile -Raw).Trim()) -or (Test-EarlierStarter $name $out)
                }
                if ($null -ne $cur -and -not $ours -and -not $replaceOwn) {
                    "starter: SKIPPED $out (exists and differs: the user's own or edited by hand; to keep its text copy it to my/starter/$name, to replace it rerun with -StarterDir <folder> -Force, a copy is kept)"
                    continue
                }
                if ($DryRun) { "starter: would write $out"; continue }
                if ($null -ne $cur) {
                    if (-not $ours) { "starter: the old file is kept as $(Save-OwnCopy $out)" }
                    Copy-Item -LiteralPath $out -Destination "$out.bak" -Force
                }
                [IO.File]::WriteAllText($out, $src, $utf8)
                Set-Content -LiteralPath $stateFile (Get-Hash $src) -NoNewline
                "starter: wrote $out"
            } catch {
                "starter: SKIPPED - $out cannot be updated ($($_.Exception.Message)). Free or repair that file, then rerun."
                $failed = $true
            }
        }
    }
    if ($failed -and $Target -eq 'starter') { $status = 1 }
}
if (-not $DryRun -and $status -eq 0) {
    Set-Content (Join-Path $stateDir 'playbook.txt') "playbook $(Get-PlaybookCommit $repo)`ndeployed $(Get-Date -Format s)`n" -NoNewline
}
exit $status
