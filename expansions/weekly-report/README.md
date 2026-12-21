# Expansion: weekly report

Once a week, writes a Markdown report on the things that quietly pile up around your agents: old drafts in the work folder, big build folders, projects with unpushed work, instruction files that Codex will cut off, and GitHub Actions minutes. You read one page instead of checking each by hand.

**Needs:** Windows and PowerShell 7. The `gh` CLI is optional: without it, or when it is not signed in, the Actions section is skipped quietly. Git is needed for the Projects section.

**What the report holds** (`<work folder>\_report\report-<date>.md`, plus `latest.md`; the last 12 are kept):
- **Work folder:** drafts older than 14 days in `<project>\artifacts`, `tmp` and `logs`, and one-off folders in `misc\` older than 30 days. "Old" means the newest file inside is that old. Also git repositories and worktrees found there, and the trash that is due to be purged.
- **Disk and build folders:** free space on the work folder's drive; Rust `target` folders and top-level `node_modules` over 500 MB under the work folder and `~/Documents/Codex`. Report only.
- **Projects:** only if your config folder has `my/projects.md`. For each project folder listed there (in backticks) that is a git repository: no remote, unpushed commits, uncommitted changes, and whether `AGENTS.md` plus the global `~/.codex/AGENTS.md` is over 85% of 32 KiB. Codex stops reading there, silently.
- **GitHub Actions minutes this month:** private repositories only, an estimate from the jobs API (Windows x2, macOS x10), with a warning when the free 2000 minutes are on course to run out.

Each section is checked on its own: if one fails, the report says "check failed: <reason>" there and the rest still arrive.

**Safe by default:**
- **Report only.** A plain run changes nothing except writing the report.
- **`-Apply` moves, it never deletes.** Old items go to `<work folder>\_trash\<date>\`, where you can fetch them back. Only trash folders older than 14 days are then purged.
- **Protected, always:** anything with a `.git` inside at any depth, anything with a `.keep` file, links and junctions, and anything outside the work folder.
- No AI is involved and no tokens are spent.

**Options of `weekly-report.ps1`:** `-WorkRoot` (default: the "Work folder" path from your `my/setup.md`, else `C:\dev\work`), `-Days 14`, `-MiscDays 30`, `-TrashDays 14`, `-Apply`; `-ConfigDir` and `-TargetHome` for tests; `-BuildMB 500`; `-NoGitHub`.

**Adds:** nothing to your agents: no hooks, no rules. The only change outside this folder is the scheduled task from `register.ps1`.

**Switch on:**
1. `pwsh -File scripts/expansion.ps1 enable weekly-report`
2. `pwsh -File expansions/weekly-report/register.ps1` registers the task (Sunday 10:00, current user, report only). `-DryRun` shows what it would do, `-Unregister` removes it.

Try it first by hand: `pwsh -File expansions/weekly-report/weekly-report.ps1`. It prints the path of the report.
