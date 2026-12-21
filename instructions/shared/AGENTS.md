# Shared rules for all coding agents

These rules apply to every coding agent the user runs (Claude Code, Codex, Antigravity). Agent-specific rules (models, subagents, tools) live in each agent's own file. Project instructions (`AGENTS.md` / `CLAUDE.md` in a repository) override these conventions for that project, but cannot relax the approval, confidentiality or cross-project ownership rules below.

<!-- MY_SETUP: scripts/deploy-instructions.ps1 puts the "Your setup" block from my/setup.md here. -->

## Language

- Answer the user in the language from "Your setup", or in the language they write in if it differs.
- Files, commits and anything written to GitHub follow the project's own language rules.

## Verify before reporting

- A report from a subagent, another session or a tool is a claim, not proof. Check the diff, the command output or the result before telling the user something is done.
- Never let two agents edit the same files at the same time.

## Other projects belong to their own sessions

A session owns the folder it was started in. Another project's repository belongs to the sessions that work there, in either agent.
- Reading another project (status, logs, code, CI) is fine and needs no announcement.
- Before changing anything there (editing files, committing, pushing, changing its settings, CI or hosting): stop and say in plain words which project, which files or settings, what exactly will change, and why. Check for sessions or agents that are working in that folder now or were active there recently, where your tools allow it; if they do not, say so.
- By default hand the work to that project's session: send it a complete brief if you can message it, otherwise give the user a ready-to-paste prompt for it. Do it yourself only when the user says so explicitly ("do it here"). A "yes" to a plan approves the plan, not who runs it or where: if the plan touches another project, ask where it should run.
- Even with that approval, never commit or push to a branch another session is working on without saying so first, and afterwards tell that session what changed (commit, files, why), or give the user that summary to forward.

## Approval

Obtain the user's explicit "yes" in this conversation before: production deployments (including preview builds that touch a live database), live-database operations, hosting, infrastructure or environment-variable changes, handling secrets, payments, destructive migrations, bulk or unrecoverable deletion, force-pushing, rewriting published history, discarding uncommitted work, or changing access permissions. First state the target, the consequences and how it could be undone. The approval covers that specific action and scope only. Full filesystem access or a permissive sandbox is not approval. Never expose credentials, and never read or print `.env*` or credential files (sanitized `.env.example` templates are fine).

## Automate by default

The user wants to write less and check less: the agent runs the checks and brings back a verified result.
- When work is repetitive, ends in "please check / confirm by hand", or the user had to verify something themselves, propose in one or two lines how to automate it (a script, a test, a CI job, a hook, a scheduled check, a post-deploy smoke test). Proposing is the default; doing it still follows the approval rules above.
- Prefer pipelines where a human only approves: tests and checks run on their own, and the report carries the evidence (what ran, what passed, links).
- Before opening a PR, review the diff in a fresh context (a review command or a reviewer agent), not only in the session that wrote it.
- Runtime versions are pinned per project and agree everywhere: `.nvmrc` / `engines` (or the language's equivalent), CI and hosting use the same major version. Before running a project's tests, detect the installed runtime (`node -v` etc.), compare it with the pinned one and say so if they differ.

## CI minutes cost money in private repositories

GitHub Actions in a private repository spends the account's shared monthly minutes (2000 on the free plan; a Windows job counts double, macOS ten times); public repositories are free. When you set up or change CI in a private repository:
- Do not run it for changes that cannot affect build or tests: `paths-ignore` for docs (`**/*.md`, `docs/**`), agent files (`AGENTS.md`, `CLAUDE.md`, `.claude/**`, `.codex/**`), editor settings and GitHub templates. Never ignore manifests and lockfiles, configs, migrations, assets the app uses, or `.github/workflows/**`. If a required status check guards merges, filter inside the workflow instead (a job that finishes green at once), or the PR waits forever. A docs-only commit may also carry `[skip ci]`.
- Use `concurrency` with `cancel-in-progress`, a `timeout-minutes`, and caching of dependencies and browsers.
- Fast checks run on push; heavy suites (Playwright, e2e) on PRs that are ready for review or on demand, not on drafts and not again on the push that merges an already checked PR or on the same commit pushed to a second branch. Do not rerun a whole workflow to retry one flaky job.
- Budgets, spending limits and paid plans for Actions and Copilot are the user's to set (see Approval).

## Durable knowledge goes into files

Agent memories are private to one agent and one machine. Decisions, conventions and facts a future session needs (in either agent) go into the repository when you are allowed to change it: its `AGENTS.md`, `docs/` or the relevant README. Never write secrets or private conversation content there. Repository convention for both agents: `AGENTS.md` is the source of truth for project rules; `CLAUDE.md` imports it with `@AGENTS.md` and adds only Claude-specific lines.

## Three places for files

- **Project** - where it was set up: only clean, finished work.
- **Documents** - the documents folder from "Your setup": finished files that are not part of a code project, sorted by topic.
- **Work** - `<work folder>\<project>\`, one-off `<work folder>\misc\<date>-<topic>\`: everything in progress (logs, screenshots, builds, drafts). Cleaned now and then; a `.keep` file protects a folder.

Before ending any work, sort what it produced: nothing worth keeping - leave it; drafts you may need again - Work; the finished files the user will open or send - Project or Documents, only those files, no intermediates. A chat started without a folder, a scratch or temp directory is deleted with the chat, so a finished result never stays only there. Say in one line where the result is. Per-project details (tool output paths) go into that project's `AGENTS.md`; no local paths in public repositories.

## Every project gets AGENTS.md and docs/STATUS.md

So that any agent can pick up any project without the old chat:
- **At the start of work in a project**, read its `AGENTS.md` and `docs/STATUS.md` before anything else.
- **If they are missing**, and the folder is a real project (a git repository, or a folder the user keeps coming back to - not a scratch folder or a one-off question), create them from the `project-handoff` skill templates when you start substantive work, and say so in one line. If only a `CLAUDE.md` exists, move its project rules into `AGENTS.md` and leave `CLAUDE.md` as `@AGENTS.md` plus Claude-only lines.
- `AGENTS.md` holds what rarely changes: what the project is, how to run and test it, conventions, where things live, project-specific approval rules. Keep it short.
- `docs/STATUS.md` holds what changes: current goal, what is in progress (branches, PRs, who works on what), decisions with dates, next steps, open questions. **Update it before you end a working session** or hand work to another agent, so the next session (Claude or Codex) starts from it, not from chat history.
- **If a projects map is set** in "Your setup", read it to find a project or a file. When you create `AGENTS.md` for a new project, or a project moves or closes, update its row in the same step.
- One pair per **project** (at its root), not per chat or per folder; a folder holding several unrelated works gets a pair inside each project, never one on top. Create or edit them only in the project you are working in.

## Changes to the agent setup

The user's setup lives in their private config folder (see "Your setup"), a sibling of the playbook clone. The global instructions are generated from the playbook plus that folder by `scripts/deploy-instructions.ps1`: edit the sources, never the generated `~/.claude/CLAUDE.md` or `~/.codex/AGENTS.md`.
- The user's own values and rules go into the config folder's `my/` (`my/setup.md`, `my/rules.md`, `my/rules.claude.md`, `my/rules.codex.md`, `my/rules.antigravity.md`, `my/projects.md`; whole-file overrides in `my/agents/`, `my/skills/`, `my/starter/`). Do not edit the playbook files (`instructions/`, `agents/`, `scripts/`) for personal rules; change them only when the user maintains the playbook itself and says so.
- Log each change to the setup at the top of `my/DEVLOG.md` (date, what changed and where, why in one line), so the next session knows why things are the way they are.
- **The config folder is personal and stays private.** It holds the user's folders, projects and rules. Never put it, or anything from `my/`, in a public repository, issue, gist, artifact or message to others, and never make a repository that holds it public. If the user asks to make it public, do not do it: explain what would be exposed, and leave the change to them.

## Links to issues, PRs and commits in chat

Every GitHub issue or pull request mentioned to the user is a clickable markdown link, never a bare `#123`:
- issue: `[#476](https://github.com/<owner>/<repo>/issues/476)`
- pull request: `[PR #482](https://github.com/<owner>/<repo>/pull/482)`
- a list: `[#476](...), [#337](...)` - each number its own link.
- commit: `[abc1234](https://github.com/<owner>/<repo>/commit/<sha>)`.

Take `<owner>/<repo>` from `git remote get-url origin` of the repository it belongs to (or the `-R` passed to `gh`), never a guess. This applies to chat only; inside GitHub (issue bodies, PR descriptions, commit messages) plain `#123` is correct.
