# agent-playbook

**English** · [Русский](README.ru.md)

A ready-to-use setup for running **Claude Code** and **Codex** as a small team instead of a single chat. One strong model plans and checks the work, cheaper models search and read, and a senior advisor reviews the decisions that are expensive to get wrong. On top of that come a shared rulebook for both agents, a hand-over format so any session can continue another's work, and a starter folder for projects that do not exist yet.

It is a working personal setup, cleaned up for sharing. Copy all of it or take only the parts you like.

## The scheme

```mermaid
flowchart TD
    U([You]) -->|request| D[Dispatcher chat<br/>optional, routes to projects]
    U -->|or directly| O
    D --> O[Project chat = orchestrator<br/>Opus: plans, delegates, verifies]
    O -->|costly decisions| A[advisor<br/>Fable, read-only]
    O -->|find and quote| S[scout / Explore<br/>Haiku]
    O -->|read and understand| R[reader<br/>Sonnet]
    O -->|well-specified work| E[executor<br/>Sonnet]
    O <-->|hand-over| H[(AGENTS.md +<br/>docs/STATUS.md)]
```

| Role | Claude Code | Codex | Does |
|---|---|---|---|
| Orchestrator | Opus (main chat) | strongest GPT model | owns the task, splits it, delegates, checks the results, talks to you |
| Advisor | `advisor` on Fable | `advisor`, xhigh effort | reviews plans before they start, after a failed fix, and before a large change is called done |
| Executor | `general-purpose` on Sonnet | default subagent | implements a well-specified piece |
| Reader | `reader` on Sonnet | `reader` | reads transcripts, long logs, CI output and the web, and reports with quotes |
| Scout | `scout` / `Explore` on Haiku | `scout` | finds and quotes; no interpretation |

Why bother: the expensive model stops spending its limits on reading logs, and the advisor checkpoints catch a wrong approach before it turns into a rework.

## What is inside

| Path | What it is |
|---|---|
| `instructions/shared/AGENTS.md` | Rules for both agents: approval before risky actions, verify before reporting, other projects belong to their own sessions, automate checks, where files go, CI minutes, hand-over files |
| `instructions/claude/CLAUDE.part.md` | Claude-only part: model roles, when to delegate, advisor checkpoints |
| `instructions/codex/AGENTS.part.md` | Codex-only part: the same roles for Codex |
| `agents/claude/`, `agents/codex/` | Subagent definitions: advisor, reader, scout, Explore |
| `skills/project-handoff/` | Skill and templates for `AGENTS.md` (stable rules) and `docs/STATUS.md` (current state) in every project |
| `starter/` | Instructions for a folder where a chat for a new project starts: it creates the project, plans before writing code, and moves into the project folder |
| `statusline/statusline.js` | Status line: model · context % · 5-hour and 7-day limits · folder · branch, coloured by usage |
| `scripts/deploy-instructions.ps1` | Builds `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md` from the sources; refuses to overwrite hand edits |
| `scripts/install.ps1` | Copies everything into place and prints the settings to merge |
| `scripts/cleanup-mcp.ps1` | Windows: stops leftover chrome-devtools MCP servers from closed sessions |
| `examples/` | Settings to merge: Opus main model, Sonnet subagents, the status line, an "ask first" list for force-push / prod deploy / DB reset, and a deny list for `.env` files |

## Set up in 15 minutes

Requirements: Windows with PowerShell 7 (`pwsh`), Node.js (for the status line), Claude Code and/or Codex CLI. On macOS or Linux, copy the files by hand following the table above (the scripts are PowerShell).

1. **Clone** (a fork is better if you want to keep your own changes):
   ```powershell
   git clone https://github.com/GredesCerber/agent-playbook.git
   cd agent-playbook
   ```
2. **Fill in "Your setup"** at the top of `instructions/shared/AGENTS.md`: your language, a work folder for drafts, a documents folder, a starter folder (or `none`), a projects map (or `none`). Every `<FILL: ...>` value must be replaced; the deploy stops until they are.
3. **Preview, then install:**
   ```powershell
   pwsh -File scripts/install.ps1 -StarterDir C:\dev\new-project -DryRun
   pwsh -File scripts/install.ps1 -StarterDir C:\dev\new-project
   ```
   Leave out `-StarterDir` if you do not want a starter folder. Existing files that differ are skipped; `-Force` replaces them and keeps a `.bak` copy.
4. **Merge the settings** the installer prints into `~/.claude/settings.json` (it never edits that file). Optional: the hooks in `examples/hooks.cleanup-mcp.json`.
5. **Open a new chat** and check it: the status line shows up, and asking "which subagents do you have?" lists advisor, reader and scout.

To change a rule later, edit the sources in `instructions/` and run `pwsh -File scripts/deploy-instructions.ps1` (add `-DryRun` to see the diff first). Do not edit the generated `~/.claude/CLAUDE.md` directly: the next deploy will stop and point at the hand edit.

## Optional modules

Parts of the same working setup that depend on your machine or accounts, so they are off by default. [docs/optional-modules.md](docs/optional-modules.md) explains what each gives and how to switch it on (with a template or a ready brief for your agent):

- **Projects map:** one table of all projects, folders and owning chats ([template](examples/projects.template.md)).
- **Dispatcher and project chats:** one chat (also from the phone, via the Claude app's Remote Control) routes requests to each project's own chat.
- **Read-only copy of the rules in the cloud:** cloud chats read the same map and notes as local ones.
- **Plan before code:** new projects start with an advisor-reviewed plan (already in `starter/`).
- **Config backup with auto-commit:** every change to the agent setup is versioned and logged in a private repository.
- **Weekly report:** old drafts to clean, unpushed repositories, GitHub Actions minutes with a month-end forecast, advisor use per project.

## Customising

- **Models:** the roles are tied to model tiers, not names. If you have no Fable access, point `agents/claude/advisor.md` at `opus`. For Codex, set the model names in `agents/codex/*.toml` to whatever your account offers (`~/.codex/models_cache.json` lists them).
- **Rules:** remove any section of `instructions/shared/AGENTS.md` you disagree with. The approval list and "verify before reporting" are the ones worth keeping.
- **Plugins:** the setup works without any plugin. If you use a plugin with specialised reviewers (for example a TypeScript reviewer or a build-error fixer), the orchestrator will use them as executors.

## Design notes

- **One source, two agents.** Rules shared by Claude and Codex are written once; each agent gets the shared part plus its own short part.
- **State lives in the repository, not in a chat.** `AGENTS.md` + `docs/STATUS.md` let any session (Claude or Codex, today or next month) pick up a project without the old conversation.
- **A report is a claim.** Subagent output is checked against the diff or the command output before the user hears "done".
- **The user approves; the agent checks.** Risky actions need an explicit "yes", while tests and checks run without asking, and their evidence goes into the report.

## License

[MIT](LICENSE)
