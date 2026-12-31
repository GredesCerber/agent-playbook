# Expansion: weekly report

**Gives you:** once a week one page tells you what piled up: old drafts, heavy folders, work not sent to GitHub, where the limits went. It deletes nothing. Price: a Windows scheduled task on Sundays.

**Who needs this:** you have many projects and drafts on one computer and want one page a week about what piles up.

**Check first:** how many projects and old drafts are there, and how much free disk space?

Once a week, writes a Markdown report on the things that quietly pile up around your agents: old drafts in the work folder, big build folders, projects with unpushed work, instruction files that Codex will cut off, GitHub Actions minutes, and how much your agents use. You read one page instead of checking each by hand.

**Needs:** Windows and PowerShell 7.5 or later. The `gh` CLI is optional: without it, or when it is not signed in, the Actions section is skipped quietly. Git is needed for the Projects section.

**What the report holds** (`<work folder>\_report\report-<date>.md`, plus `latest.md`; the last 12 are kept):
- **Work folder:** drafts older than 14 days in `<project>\artifacts`, `tmp` and `logs`, and one-off folders in `misc\` older than 30 days. "Old" means the newest file inside is that old. Also git repositories and worktrees found there, and the trash that is due to be purged.
- **Disk and build folders:** free space on the work folder's drive; Rust `target` folders and top-level `node_modules` over 500 MB under the work folder and `~/Documents/Codex`. Report only.
- **Projects:** only if your config folder has `my/projects.md`. For each project folder listed there (in backticks) that is a git repository: no remote, unpushed commits, uncommitted changes, and whether `AGENTS.md` plus the global `~/.codex/AGENTS.md` is over 85% of 32 KiB. Codex stops reading there, silently.
- **GitHub Actions minutes this month:** private repositories only, an estimate from the jobs API (in Linux minutes: a Windows minute counts 1.67, a macOS one 10.33, by GitHub's prices), with a warning when the free minutes (`-ActionsQuota`, default 2000) are on course to run out. Jobs that GitHub did not start, as it does once the minutes are used up, are named and not counted.
- **Codex skills:** how many skills Codex can see (`codex debug prompt-input`, no model call); above 80 some silently drop out of its catalog. Skipped without Codex.
- **ECC plugin libraries:** for each `ecc@*` plugin in `~/.claude/plugins/installed_plugins.json`, every dependency of its `package.json` must have a `node_modules` folder; if not, the report prints the fix (`npm ci --omit=dev --ignore-scripts`).
- **Advisor (Claude Code, last 7 days):** calls to the subagent named `advisor` per project, from local transcripts, and a flag for projects with 100+ edits and no call.
- **Tokens (last 7 days):** new and cached tokens per Claude model and per project (and Codex per model), from local transcripts; totals are appended to `_report\tokens-history.csv` and compared with the previous run.
- **WSL local CI:** size of `~/dev/work` in WSL, where the `wsl-ci` expansion keeps failed runs. Skipped without `wsl.exe`.
- **Personal checks:** see below.

Each section is checked on its own: if one fails, the report says "check failed: <reason>" there and the rest still arrive. The report is saved after every section: if the run is stopped half-way (the scheduled task ends after 30 minutes), what is ready stays, marked "NOT FINISHED". The last line says how long the run took and which sections were slowest.

**Safe by default:**
- **Report only.** A plain run changes nothing except writing the report.
- **`-Apply` moves first.** Old items go to `<work folder>\_trash\<date>\`, where you can fetch them back. Only trash folders older than 14 days are then purged.
- **Protected, always:** anything with a `.git` inside at any depth, anything with a `.keep` file, links and junctions, and anything outside the work folder.
- No AI is involved and no tokens are spent.

**Options of `weekly-report.ps1`:** `-WorkRoot` (default: the "Work folder" path from your `my/setup.md`, else `C:\dev\work`), `-Days 14`, `-MiscDays 30`, `-TrashDays 14`, `-Apply`; `-ConfigDir` and `-TargetHome` for tests; `-BuildMB 500`; `-ActionsQuota 2000` (your free GitHub Actions minutes per month); `-NoGitHub`.

Sections that read your home (transcripts, ECC, Codex) use `-TargetHome`; the Codex and WSL checks run only for the real home.

**Personal checks:** put your own checks in `my/weekly-report.extra.ps1` in your config folder. It is a normal script that takes `-WorkRoot`, `-ConfigDir` and `-TargetHome` and prints Markdown lines (for example `- my backup is 3 days old`); every line it prints goes into the report under "Personal checks". It runs as a separate process inside the same scheduled task, so no extra task is needed. If it fails, the report says "check failed" there and the rest is unaffected.

**Adds:** nothing to your agents: no hooks, no rules. The only change outside this folder is the scheduled task from `register.ps1`.

**Switch on:**
1. `pwsh -File scripts/expansion.ps1 enable weekly-report`
2. `pwsh -File expansions/weekly-report/register.ps1` registers the task (Sunday 10:00, current user, report only). `-DryRun` shows what it would do, `-Unregister` removes it.

**Switch off:** `pwsh -File scripts/expansion.ps1 disable weekly-report`, then `pwsh -File expansions/weekly-report/register.ps1 -Unregister`. `disable` alone leaves the scheduled task running.

Try it first by hand: `pwsh -File expansions/weekly-report/weekly-report.ps1`. It prints the path of the report.
