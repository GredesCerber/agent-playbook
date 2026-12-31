# Checks expansions/weekly-report against throwaway folders only: a report-only run moves nothing,
# -Apply moves old drafts to _trash and never touches .git, .keep or new files, the projects section
# flags unpushed work and is skipped without my/projects.md, and the transcript, ECC, quota and
# personal-checks sections work on fixtures.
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
function Run([string[]]$Extra = @(), [switch]$GitHub) {
    if (-not $GitHub) { $Extra += '-NoGitHub' }
    $script:out = (& pwsh -NoProfile -NonInteractive -File $script -WorkRoot $work -ConfigDir $cfg -TargetHome $homeDir -BuildMB 1 @Extra 2>&1 | Out-String)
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
    # a project folder that is itself a repository, with old files in folders the sweep would clean
    $ownRepo = Join-Path $work 'thesis-app'
    New-Item -ItemType Directory -Force $ownRepo | Out-Null; git init -q $ownRepo
    Write-File (Join-Path $ownRepo 'tmp\keep.sql'); Write-File (Join-Path $ownRepo 'artifacts\model\weights.bin'); Write-File (Join-Path $ownRepo 'logs\results.csv')
    foreach ($p in $oldTmp, $keepDir, $gitDir, $oldMisc, (Join-Path $ownRepo 'tmp'), (Join-Path $ownRepo 'artifacts'), (Join-Path $ownRepo 'logs')) { Set-Age $p 90 }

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
    Check ((Test-Path (Join-Path $ownRepo 'tmp\keep.sql')) -and (Test-Path (Join-Path $ownRepo 'artifacts\model\weights.bin')) -and (Test-Path (Join-Path $ownRepo 'logs\results.csv')) -and $text -match 'git repository') 'nothing is taken out of a project folder that is a git repository'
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

    # the map named in my/setup.md can live outside my/
    $extMap = Join-Path $root 'elsewhere-projects.md'
    Set-Content $extMap "| ext | ``$ahead`` |"
    Remove-Item (Join-Path $cfg 'my\projects.md')
    Add-Content (Join-Path $cfg 'my\setup.md') "- **Projects map:** ``$extMap``."
    Run
    Check ($code -eq 0 -and $text -match '## Projects \(projects map\)' -and $text -match [regex]::Escape($ahead) + ': .*unpushed' -and $text -match '1 git project\(s\) checked') 'a map outside my/ named in setup.md gets a Projects section'
    Add-Content (Join-Path $cfg 'my\setup.md') "- **Projects map:** ``none``."
    Set-Content (Join-Path $cfg 'my\projects.md') "| ahead | ``$ahead`` |"
    Remove-Item $extMap
    Run
    Check ($code -eq 0 -and $text -notmatch '## Projects') 'a dangling map path with my/projects.md present: map named but gone, setup says none -> skipped'
    Set-Content (Join-Path $cfg 'my\setup.md') ((Get-Content (Join-Path $cfg 'my\setup.md')) | Where-Object { $_ -notmatch 'Projects map' })
    Run
    Check ($code -eq 0 -and $text -match '## Projects') 'no Projects map line: my/projects.md is used again'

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

    # sections added for the agent setup: headers appear on a throwaway home, nothing fails
    Run
    foreach ($h in 'Codex skills', 'ECC plugin libraries', 'Advisor \(Claude Code', 'Tokens \(last 7 days\)', 'WSL local CI') {
        Check ($text -match "## $h") "the section '$($h -replace '\\', '')' is in the report"
    }
    Check ($text -notmatch 'check failed') 'no new section fails on an empty home'
    Check ($text -match 'ECC plugin libraries\s+- skipped' -and $text -match 'Codex skills\s+- skipped') 'sections without data skip with one line'
    Check ($text -notmatch 'Personal checks') 'no my/weekly-report.extra.ps1: no personal section'

    # ECC libraries: a declared dependency without node_modules gives the fix command
    $ecc = Join-Path $root 'ecc-plugin'
    Write-File (Join-Path $ecc 'package.json') '{"dependencies":{"left-pad":"1.0.0","present":"1.0.0"}}'
    Write-File (Join-Path $ecc 'node_modules\present\package.json') '{}'
    $eccJson = @{ plugins = @{ 'ecc@ecc' = @(@{ installPath = $ecc }) } } | ConvertTo-Json -Depth 5
    Write-File (Join-Path $homeDir '.claude\plugins\installed_plugins.json') $eccJson
    Run
    Check ($text -match 'MISSING left-pad\. Run there: npm ci --omit=dev --ignore-scripts' -and $text -notmatch 'MISSING left-pad, present') 'ECC: a missing library gives the fix command'
    Remove-Item -Recurse -Force (Join-Path $ecc 'node_modules')
    Write-File (Join-Path $ecc 'node_modules\left-pad\package.json') '{}'; Write-File (Join-Path $ecc 'node_modules\present\package.json') '{}'
    Run
    Check ($text -match 'all 2 installed, fine') 'ECC: all libraries present is fine'

    # advisor calls and tokens from a fake transcript
    $sessionDir = Join-Path $homeDir '.claude\projects\fixture-proj'
    $stamp8601 = (Get-Date).ToUniversalTime().ToString('o')
    Write-File (Join-Path $sessionDir 's1.jsonl') (@(
        '{"type":"system","cwd":"C:\\fixture\\zzproj"}',
        '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Agent","input":{"description":"d","subagent_type":"advisor","prompt":"p"}}]}}',
        '{"timestamp":"' + $stamp8601 + '","message":{"id":"msg_1","model":"claude-opus","usage":{"input_tokens":10,"cache_creation_input_tokens":5,"cache_read_input_tokens":100,"output_tokens":20}}}'
    ) -join "`n")
    Run
    Check ($text -match '- zzproj: advisor 1,') 'a transcript with one advisor call counts 1'
    Check ($text -match 'Claude opus: new 35' -and $text -match '- zzproj: 35 \(opus 100%\)') 'tokens are summed per model and per project'
    Run
    Check ($text -match 'vs the report of') 'the second run compares tokens with the history row'
    Check (Test-Path (Join-Path $work '_report\tokens-history.csv')) 'the tokens history CSV goes to the report folder'

    # a running Codex holds its session file open for writing
    $cx = Join-Path $homeDir ".codex\sessions\rollout-1.jsonl"
    Write-File $cx ('{"model":"gpt-test","total_token_usage":{"input_tokens":50,"cached_input_tokens":20,"output_tokens":7}}')
    $held = [IO.File]::Open($cx, "Open", "ReadWrite", "Read")
    try { Run } finally { $held.Dispose() }
    Check ($text -match "Codex gpt-test: input 30 new" -and $text -match "Claude opus: new 35") "a session file held open by Codex is read"

    # -ActionsQuota is accepted
    Run @('-ActionsQuota', '3000')
    Check ($code -eq 0 -and $text -notmatch 'check failed') '-ActionsQuota is accepted'

    # GitHub Actions minutes, with a stand-in for gh: 125 s on Linux = 3 min, 150 s on Windows = 3 min at 10/6 the price = 5, a job
    # that GitHub refused to start and a cancelled one without a machine = 0, one run cannot be read
    $bin = Join-Path $root 'bin'; New-Item -ItemType Directory -Force $bin | Out-Null
    Set-Content (Join-Path $root 'gh.cs') @'
class P { static int Main(string[] a) {
  string s = string.Join(" ", a), job = "{\"jobs\":[{\"workflow_name\":\"ci\",\"created_at\":\"2026-01-05T10:00:00Z\",\"started_at\":\"2026-01-05T10:00:00Z\",\"completed_at\":\"2026-01-05T10:TIME\",\"labels\":[\"LABEL\"],\"conclusion\":\"END\",\"steps\":[STEPS]}]}";
  System.Func<string, string, string, string, string> j = (t, l, c, st) => job.Replace("TIME", t).Replace("LABEL", l).Replace("END", c).Replace("STEPS", st);
  string step = "{\"name\":\"x\"}", o = null;
  if (s.StartsWith("api user")) o = "me";
  else if (s.StartsWith("repo list")) o = "app";
  else if (s.Contains("/actions/runs?")) o = "1 7 aaa 2026-01-05T10:00:00Z\n2 7 aaa 2026-01-05T11:00:00Z\n3 7 bbb 2026-01-05T12:00:00Z\n4 7 ccc 2026-01-05T13:00:00Z\n5 7 ddd 2026-01-05T14:00:00Z";
  else if (s.Contains("/runs/1/jobs")) o = j("02:05Z", "ubuntu-latest", "success", step);
  else if (s.Contains("/runs/2/jobs")) o = j("00:03Z", "ubuntu-latest", "failure", "");
  else if (s.Contains("/runs/3/jobs")) o = j("02:30Z", "windows-latest", "failure", step);
  else if (s.Contains("/runs/4/jobs")) o = j("00:03Z", "ubuntu-latest", "cancelled", "");
  if (o == null) return 1;
  System.Console.WriteLine(o); return 0; } }
'@
    powershell.exe -NoProfile -Command "Add-Type -Path '$root\gh.cs' -OutputType ConsoleApplication -OutputAssembly '$bin\gh.exe'"
    if (-not (Test-Path (Join-Path $bin 'gh.exe'))) { throw 'the stand-in for gh was not built; the real one must not be called' }
    $path = $env:PATH; $env:PATH = "$bin;$path"
    try { Run -GitHub } finally { $env:PATH = $path }
    Check ($text -match '- about 8 of 2000 min used [^\r\n]*; GitHub refused to start jobs, see below' -and $text -match '- app: 8 min, 5 run\(s\) \(ci 8\)\r?\n') 'Actions minutes: rounded up, a Windows minute by its price, a repeat that never started is not a repeat'
    Check ($text -match 'GitHub did not start 1 job\(s\), the last on 2026-01-05') 'a job GitHub refused to start is named and not counted'
    Check ($text -match '- 1 run\(s\) could not be read from GitHub') 'a run that cannot be read is named'

    # personal checks: my/weekly-report.extra.ps1 runs and its lines land in the report
    $extraFile = Join-Path $cfg 'my\weekly-report.extra.ps1'
    Set-Content $extraFile 'param($WorkRoot, $ConfigDir, $TargetHome)
"- extra ran for $(Split-Path $WorkRoot -Leaf) with home $(Split-Path $TargetHome -Leaf)"
"- second line"'
    Run
    Check ($text -match '## Personal checks \(my/weekly-report\.extra\.ps1\)\s+- extra ran for work with home home\s+- second line') 'the extra file runs with its parameters and its lines are in the report'
    # a run that Task Scheduler stops half-way leaves what is ready
    Set-Content $extraFile 'param($WorkRoot, $ConfigDir, $TargetHome)
$so = Get-Content (Join-Path $WorkRoot "_report\latest.md") -Raw
"- so far: $($so -match "NOT FINISHED: the run stopped after: ") $($so -match "## Disk and build folders")"'
    Run
    Check ($text -match '- so far: True True') 'the report is saved after every section, marked as not finished'
    Check ($text -notmatch 'NOT FINISHED' -and $text -match 'Took \d+ min; slowest: ') 'a finished report is not marked and names its slowest sections'
    Set-Content $extraFile 'throw "boom"'
    Run
    Check ($code -eq 0 -and $text -match 'Personal checks[^#]*check failed' -and $text -match 'Would move to trash') 'a throwing extra file gives a "check failed" line and the report completes'
    Remove-Item $extraFile -Force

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
