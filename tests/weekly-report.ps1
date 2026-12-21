# Checks expansions/weekly-report against throwaway folders only: a report-only run moves nothing,
# -Apply moves old drafts to _trash and never touches .git, .keep or new files, the projects section
# flags unpushed work and is skipped without my/projects.md.
# Run by CI and by hand: pwsh -File tests/weekly-report.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$script = Join-Path $repo 'expansions\weekly-report\weekly-report.ps1'
$register = Join-Path $repo 'expansions\weekly-report\register.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "playbook-wr-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$homeDir = Join-Path $root 'home'; $cfg = Join-Path $root 'config'; $work = Join-Path $root 'work'
$failures = [Collections.Generic.List[string]]::new()
function Check([bool]$ok, [string]$what) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $failures.Add($what) } }
function Write-File([string]$path, [string]$text = 'x') {
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    Set-Content $path $text
}
# Makes a file or a whole folder tree look $days old (children first, so the folder keeps the old time).
function Set-Age([string]$path, [int]$days) {
    $t = (Get-Date).AddDays(-$days)
    $items = @(Get-ChildItem -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue) + (Get-Item -LiteralPath $path -Force)
    foreach ($i in ($items | Sort-Object { $_.FullName.Length } -Descending)) { $i.CreationTime = $t; $i.LastWriteTime = $t }
}
function Run([string[]]$Extra = @()) {
    $script:out = (& pwsh -NoProfile -NonInteractive -File $script -WorkRoot $work -ConfigDir $cfg -TargetHome $homeDir -NoGitHub -BuildMB 1 @Extra 2>&1 | Out-String)
    $script:code = $LASTEXITCODE
    $script:report = Join-Path $work '_report\latest.md'
    $script:text = if (Test-Path $script:report) { Get-Content $script:report -Raw } else { '' }
}
function Invoke-TestGit([string]$dir, [string[]]$GitArgs) { & git -C $dir -c user.name=t -c user.email=t@example.invalid @GitArgs 2>&1 | Out-Null }

try {
    New-Item -ItemType Directory -Force $homeDir, (Join-Path $cfg 'my'), $work | Out-Null
    Set-Content (Join-Path $cfg 'my\setup.md') "- **Work folder** (drafts): ``$work``."

    $oldTmp = Join-Path $work 'proj\tmp\old-note.txt'
    $newTmp = Join-Path $work 'proj\tmp\new-note.txt'
    $keepDir = Join-Path $work 'proj\tmp\kept-draft'
    $gitDir = Join-Path $work 'proj\artifacts\cloned'
    $oldMisc = Join-Path $work 'misc\2020-01-01-topic'
    $newMisc = Join-Path $work 'misc\2999-01-01-topic'
    Write-File $oldTmp; Write-File $newTmp
    Write-File (Join-Path $keepDir 'a.txt'); Write-File (Join-Path $keepDir '.keep') ''
    Write-File (Join-Path $gitDir 'a.txt'); New-Item -ItemType Directory (Join-Path $gitDir '.git') | Out-Null
    Write-File (Join-Path $oldMisc 'draft.txt'); Write-File (Join-Path $newMisc 'draft.txt')
    foreach ($p in $oldTmp, $keepDir, $gitDir, $oldMisc) { Set-Age $p 90 }

    # report-only
    Run
    Check ($code -eq 0 -and $out -match 'Report: ') 'report-only run exits 0 and prints the report path'
    Check ((Test-Path (Join-Path $work '_report\report-*.md')) -and $text -match '## Work folder' -and $text -match '## Disk and build folders') 'the report and latest.md are written'
    Check ($text -match 'would move to trash: tmp\\old-note\.txt') 'an old tmp file is reported'
    Check ($text -match 'would move to trash: misc\\2020-01-01-topic') 'an old misc folder is reported'
    Check ((Test-Path $oldTmp) -and (Test-Path $oldMisc) -and -not (Test-Path (Join-Path $work '_trash'))) 'report-only moves nothing'
    Check ($text -notmatch 'GitHub Actions') 'the Actions section is skipped when not asked for'
    Check ($text -match 'free of' -and $text -notmatch 'check failed') 'disk section works, no section failed'
    Check ($text -notmatch '## Projects') 'no my/projects.md: the Projects section is skipped without error'

    # build folders over the limit (1 MB in the test)
    $target = Join-Path $work 'proj\build\target'
    Write-File (Join-Path $target 'CACHEDIR.TAG') 'Signature: 8a477f597d28d172789f06886806bc55'
    [IO.File]::WriteAllBytes((Join-Path $target 'big.bin'), (New-Object byte[] (2MB)))
    Run
    Check ($text -match 'build folders over 1 MB: 1' -and $text -match 'proj\\build\\target') 'a Rust target folder over the limit is reported'
    Remove-Item -Recurse -Force (Join-Path $work 'proj\build')

    # apply
    Run @('-Apply')
    $trashDay = Join-Path $work ('_trash\' + (Get-Date).ToString('yyyy-MM-dd'))
    Check ($code -eq 0 -and -not (Test-Path $oldTmp) -and (Test-Path (Join-Path $trashDay 'proj\tmp\old-note.txt'))) '-Apply moves the old tmp file to _trash'
    Check (-not (Test-Path $oldMisc) -and (Test-Path (Join-Path $trashDay 'misc\2020-01-01-topic\draft.txt'))) '-Apply moves the old misc folder to _trash'
    Check ((Test-Path (Join-Path $keepDir 'a.txt')) -and (Test-Path (Join-Path $keepDir '.keep'))) 'a folder with .keep is never moved'
    Check ((Test-Path (Join-Path $gitDir '.git')) -and (Test-Path (Join-Path $gitDir 'a.txt'))) 'a folder with .git is never moved'
    Check ((Test-Path $newTmp) -and (Test-Path $newMisc)) 'new files and folders are untouched'
    Check ($text -match 'moved to trash: tmp\\old-note\.txt') 'the report says what was moved'

    # trash purge: an old trash folder goes only with -Apply
    $oldTrash = Join-Path $work '_trash\2020-02-02'
    Write-File (Join-Path $oldTrash 'gone.txt')
    Run
    Check ((Test-Path $oldTrash) -and $text -match 'would purge trash 2020-02-02') 'report-only keeps old trash and says it would purge it'
    Run @('-Apply')
    Check (-not (Test-Path $oldTrash) -and (Test-Path (Join-Path $trashDay 'proj\tmp\old-note.txt'))) '-Apply purges only trash older than -TrashDays'

    # projects map: a repo with an unpushed commit, a clean one, a repo without a remote
    $bare = Join-Path $root 'remote.git'
    $ahead = Join-Path $root 'ahead'; $clean = Join-Path $root 'clean'; $noRemote = Join-Path $root 'no-remote'
    git init -q --bare $bare
    foreach ($r in $ahead, $clean, $noRemote) { git init -q $r; Write-File (Join-Path $r 'f.txt') '1'; Invoke-TestGit $r @('add', '-A'); Invoke-TestGit $r @('commit', '-q', '-m', 'init') }
    $bare2 = Join-Path $root 'remote2.git'; git init -q --bare $bare2
    Invoke-TestGit $ahead @('remote', 'add', 'origin', $bare); Invoke-TestGit $ahead @('push', '-q', 'origin', 'HEAD')
    Invoke-TestGit $clean @('remote', 'add', 'origin', $bare2); Invoke-TestGit $clean @('push', '-q', 'origin', 'HEAD')
    Write-File (Join-Path $ahead 'f.txt') '2'; Invoke-TestGit $ahead @('commit', '-q', '-am', 'second')
    Write-File (Join-Path $clean 'AGENTS.md') ('a' * 30000)
    Set-Content (Join-Path $cfg 'my\projects.md') "| ahead | ``$ahead`` |`n| clean | ``$clean`` |`n| none | ``$noRemote`` |`n| missing | ``$(Join-Path $root 'nope')`` |`n| placeholder | ``<FILL: path>`` |"
    Run
    Check ($code -eq 0 -and $text -match '## Projects') 'with my/projects.md the Projects section appears'
    Check ($text -match [regex]::Escape($ahead) + ': .*1 unpushed commit') 'a repo with an unpushed commit is flagged'
    Check ($text -match [regex]::Escape($noRemote) + ': .*NO REMOTE') 'a repo without a remote is flagged'
    Check ($text -match [regex]::Escape($clean) + ': .*Codex instructions' -and $text -notmatch [regex]::Escape($clean) + ': .*unpushed') 'a big AGENTS.md is flagged, a pushed clean repo is not'
    Check ($text -match '3 git project\(s\) checked, 3 need attention') 'missing folders and placeholders are skipped'

    # the work folder default comes from my/setup.md
    $script:out = (& pwsh -NoProfile -NonInteractive -File $script -ConfigDir $cfg -TargetHome $homeDir -NoGitHub 2>&1 | Out-String)
    Check ($out -match [regex]::Escape((Join-Path $work '_report'))) 'without -WorkRoot the Work folder line of my/setup.md is used'

    # a missing work folder is an error, not a silent no-op
    $script:out = (& pwsh -NoProfile -NonInteractive -File $script -WorkRoot (Join-Path $root 'nowhere') -ConfigDir $cfg -TargetHome $homeDir -NoGitHub 2>&1 | Out-String)
    Check ($LASTEXITCODE -ne 0 -and $out -match 'not found') 'a missing work folder stops with a clear message'

    # only 12 reports are kept
    $rd = Join-Path $work '_report'
    1..14 | ForEach-Object { Set-Content (Join-Path $rd ('report-2019-01-{0:D2}.md' -f $_)) 'old' }
    Run
    Check (@(Get-ChildItem $rd -Filter 'report-*.md').Count -eq 12) 'the last 12 reports are kept'

    # register.ps1 -DryRun changes nothing and says what it would do
    $reg = (& pwsh -NoProfile -NonInteractive -File $register -DryRun 2>&1 | Out-String)
    Check ($LASTEXITCODE -eq 0 -and $reg -match 'Sunday 10:00' -and $reg -match 'weekly-report\.ps1' -and $reg -notmatch '-Apply') 'register.ps1 -DryRun shows a report-only weekly task'
    $reg = (& pwsh -NoProfile -NonInteractive -File $register -Unregister -DryRun 2>&1 | Out-String)
    Check ($LASTEXITCODE -eq 0 -and $reg -match 'would remove') 'register.ps1 -Unregister -DryRun shows what it would remove'
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
if ($failures.Count) { "$($failures.Count) check(s) failed."; exit 1 }
'All checks passed.'
exit 0
