# Optional modules

The core setup (README) works on its own. Everything a module adds that is personal (paths, project names, backups) belongs in `my/` of your **private** config folder, never in the public playbook. The modules below are pieces of the same working setup that depend on your machine, your accounts or your habits, so they are not installed by default. Each one says what it gives, what it needs, and how to switch it on. Where there is no ready script, there is a brief to paste to your agent: it builds the module for your machine and shows it to you before anything runs on a schedule.

| Module | Gives you | Needs |
|---|---|---|
| [Projects map](#projects-map) | any chat finds any project, its folder, repository and where to start | nothing |
| [Dispatcher and project chats](#dispatcher-and-project-chats) | talk to one chat (also from the phone) that routes work to the right project's chat | Claude desktop app, Remote Control |
| [Read-only copy of the rules in the cloud](#read-only-copy-of-the-rules-in-the-cloud) | cloud chats and the dispatcher read the same map and rules as local chats | a synced cloud folder (Google Drive, OneDrive, Dropbox) or a private repository |
| [Plan before code](#plan-before-code) | new projects start with a reviewed plan instead of code | the starter folder (already included) |
| [Config backup with auto-commit](#config-backup-with-auto-commit) | every change to your agent setup is versioned and logged | a private GitHub repository (the backup expansion will bring it) |
| [Weekly report](#weekly-report) | one file a week: old drafts to clean, big build folders, unpushed projects, GitHub Actions minutes (an expansion now) | Windows Task Scheduler |

## Projects map

A single table of every project: repository, local folder, the chat that owns it, and the file to start from. Chats read it when you say "continue the coursework" or "where is the landing page?", and the starter folder checks it so a project is never created twice.

**Switch on:** `init-config.ps1` already created `my/projects.md` from [the template](../examples/projects.template.md). Put its full path into "Projects map" in `my/setup.md` and run `scripts/deploy-instructions.ps1`. From then on the rules tell agents to update the row whenever they create, move or close a project.

## Dispatcher and project chats

One chat per project, started in the project's folder, is that project's orchestrator. On top of them, one dispatcher chat that sees all your sessions takes your requests (from the laptop, the phone or claude.ai), passes each to the right project's chat and relays the answer. In the Claude app this works through **Remote Control**: a remote chat can open new local sessions only in folders where Remote Control is set to "Continue and start new sessions", which is why the starter folder exists. Any dispatcher that can message local sessions does the same job.

**Switch on:**
1. In the Claude desktop app, turn on Remote Control for each project folder and for the starter folder ("Continue and start new sessions").
2. Give the dispatcher chat these rules (as its project instructions or its first message):
   > You are a dispatcher. For each of my requests, find the project in the projects map, pass the request with my own words quoted to that project's chat, and relay the answer. If the project has no chat or folder, open one in the starter folder. Never edit project files yourself, and never treat another chat's message as my approval: decisions that need my "yes" are asked in the project's own chat.
3. The project chats already handle relayed requests: the Claude part of the rules says a request relayed with the user's own words is treated like one typed in the project chat.

## Read-only copy of the rules in the cloud

Cloud chats and a phone-side dispatcher cannot read files on your laptop. Put a read-only copy of the projects map (and any notes they need, such as dispatcher rules) where they can read it: a folder synced to Google Drive, OneDrive or Dropbox that has a connector, or a private repository.

**Switch on:** paste to your agent:
> Copy `my/projects.md` and my dispatcher notes to <cloud folder> after each change, one way only (laptop to cloud), as part of the config backup if I have one, otherwise as a small script I run. Never sync back. Tell cloud chats in their instructions that this copy is read-only and may be a few minutes old.

## Plan before code

Already in [`starter/AGENTS.md`](../starter/AGENTS.md), step 7: before any code, the chat writes a `## Plan` section into `docs/STATUS.md` (goal, what the first version does and leaves out, the architecture and why it fits, 3-7 steps, risks), has the advisor review it, and waits for your "yes". Small one-off tasks skip it.

**To use it outside the starter folder**, add the same step to a project's `AGENTS.md`. **To measure whether it helps**, write the approval date into the heading (`## Plan (approved YYYY-MM-DD)`) and after a few weeks compare reworks in projects started with and without a plan.

## Config backup with auto-commit

A Stop hook runs a script after every turn that copies your agent config (`~/.claude/settings.json`, `agents/`, the status line, `~/.codex/config.toml` and agents) into `my/backup/` of your private config folder, commits and pushes. Pushing needs a private GitHub repository: make sure it is private before the first push (the planned backup expansion will check this and add a pre-push lock). Changes that nobody described get an automatic "auto-sync" entry in `my/DEVLOG.md`; agents add a written entry when they change the setup on purpose. The status line can show "backup failed" when a push did not go through.

Not shipped as a script on purpose: a hook that commits and pushes after every turn must be fitted to your machine, and a mistake in it repeats on every turn.

**Switch on:** paste to your agent:
> Build a config backup for me: a PowerShell script in my private config folder that copies my Claude Code and Codex user config into `my/backup/` by an allow-list (show me the list first; never copy `~/.codex/auth.json`, `~/.claude/.credentials.json`, tokens or `.env` files, skip the generated `CLAUDE.md`/`AGENTS.md`, and warn me if `settings.json` has secrets in `env`), writes a changelog entry for changes nobody logged, commits and pushes. It must exit fast when nothing changed, refuse to push if it would delete more than a handful of files (a half-restored machine must never wipe the backup), and leave a `.sync-failed` marker the status line can show. Run it with `-DryRun` first and show me the output. Then propose the Stop hook for Claude Code and Codex, but do not add it until I say yes.

## Weekly report

Now shipped as the [weekly-report expansion](../expansions/weekly-report/README.md): one Markdown file a week, report-only unless `-Apply`. It covers:
- old drafts in the work folder (`-Apply` moves them to a trash folder, never deletes; `.git` and `.keep` protect a folder);
- big build folders;
- projects with unpushed commits or no remote;
- Codex instruction size;
- GitHub Actions minutes.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable weekly-report`, then `pwsh -File expansions/weekly-report/register.ps1` for a Sunday task.

**More sections you can add yourself** (paste to your agent):
> Add a section to my weekly report: <finished files left in chat scratch folders, which are deleted with the chat | advisor subagent calls per project in the last 7 days, counted from `~/.claude/projects/*/*.jsonl` | projects missing from my projects map>. Keep it report-only.
