# agent-playbook

**English** · [Russian](README.ru.md)

A ready-to-use setup for running **Claude Code** and **Codex** as a small team instead of a single chat. One strong model plans and checks the work, cheaper models search and read, and a senior advisor reviews the decisions that are expensive to get wrong. On top of that come a shared rulebook for both agents, a hand-over format so any session can continue another's work, and a starter folder for projects that do not exist yet.

**How you use it:** this public repository is a starting point. You make your own **private** copy of it on your GitHub profile (`<you>/agent-config`). That copy holds all your settings: your folders and language, your projects map, your own rules, a log of changes and, if you want, backups of your config. Updates from the playbook merge into your copy, and your personal files never conflict with them.

> [!CAUTION]
> **Your `agent-config` is sensitive and must stay private.** It holds your folders, projects, rules and config backups. Never make it public, never fork or mirror it publicly. Three locks guard it:
> 1. 🔒 **On creation:** `new-config-repo.ps1` creates the repository as private, checks that GitHub reports it `PRIVATE`, and only then adds your `my/` folder.
> 2. 🔒 **On every push:** a git pre-push hook lets pushes go only to your private `origin`, and only while GitHub reports it `PRIVATE`; pushing to the public playbook is disabled. If GitHub cannot be asked, the push is blocked.
> 3. 🔒 **For the agents:** the shared rules forbid making the config repository public or copying anything from `my/` into public places, and the settings deny `gh repo edit --visibility` and ask before `gh repo create --public`.

## 1. From playbook to your machine

```mermaid
flowchart LR
    P["agent-playbook<br/>(public, generic)"] -->|new-config-repo.ps1<br/>once| C["&lt;you&gt;/agent-config<br/>(private, yours)"]
    P -.->|update.ps1<br/>new versions| C
    subgraph C2 [" "]
        C --- M["my/<br/>setup.md · rules.md<br/>projects.md · DEVLOG.md"]
    end
    C -->|install.ps1<br/>deploy-instructions.ps1| H["~/.claude<br/>~/.codex<br/>starter folder"]
    H --> A1[Claude Code]
    H --> A2[Codex]
```

- Everything personal lives in `my/` in your private copy; the public playbook never ships it, so updates merge cleanly.
- `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md` are generated from the playbook rules plus `my/setup.md` and `my/rules.md`. You edit the sources, never the generated files.

## 2. Who does what

```mermaid
flowchart TD
    U([You]) -->|request| D[Dispatcher chat<br/>optional, routes to projects]
    U -->|or directly| O
    D --> O[Project chat = orchestrator<br/>main model: plans, delegates, verifies]
    O -->|costly decisions| A[advisor<br/>strongest model, read-only]
    O -->|find and quote| S[scout / Explore<br/>Haiku]
    O -->|read and understand| R[reader<br/>Sonnet]
    O -->|well-specified work| E[executor<br/>Sonnet]
    O <-->|hand-over| H[(AGENTS.md +<br/>docs/STATUS.md)]
```

| Role | Claude Code | Codex | Does |
|---|---|---|---|
| Orchestrator | your main model (main chat) | your main GPT model | owns the task, splits it, delegates, checks the results, talks to you |
| Advisor | `advisor` on the strongest model (Opus by default) | `advisor`, xhigh effort | a second opinion on costly decisions: big plans, a fix that failed, a large change before it is called done |
| Executor | `general-purpose` on Sonnet | default subagent | implements a well-specified piece |
| Reader | `reader` on Sonnet | `reader` | reads transcripts, long logs, CI output and the web, and reports with quotes |
| Scout | `scout` / `Explore` on Haiku | `scout` | finds and quotes; no interpretation |

Why bother: the expensive model stops spending its limits on reading logs, and the advisor catches a wrong approach before it turns into a rework.

**Codex roles.** `scripts/install.ps1` copies the three TOML files from `agents/codex/` to `~/.codex/agents/` and builds `~/.codex/AGENTS.md` separately. Each named role sets its reasoning effort and inherits the model of the session that calls it; add a `model` line to pin one. There is no separate executor TOML: the default subagent inherits the parent model. After a role update, rerun the installer and review any skipped files before using `-Force`.

## 3. How a task goes

```mermaid
flowchart TD
    Q([Request]) --> K{New project?}
    K -->|yes| ST["Starter folder chat:<br/>create folder + AGENTS.md + STATUS.md,<br/>move into it"]
    ST --> PL
    K -->|no| RD[Read AGENTS.md + docs/STATUS.md]
    RD --> SZ{Big or risky?<br/>more than 3 files, data,<br/>architecture}
    SZ -->|no| DO
    SZ -->|yes| PL[Plan] --> AD1{{advisor reviews the plan}}
    AD1 --> OK{Your 'yes'}
    OK --> DO[Do the work:<br/>scout / reader read,<br/>executors implement]
    DO --> VF[Verify: tests, diff,<br/>command output]
    VF -->|fails twice| AD2{{advisor}} --> DO
    VF -->|large change| AD3{{advisor final review}} --> UP
    VF -->|passes| UP[Update docs/STATUS.md]
    UP --> REP([Report with evidence.<br/>Deploy, delete, push --force:<br/>only after your 'yes'])
```

## What is inside

| Path | What it is |
|---|---|
| `instructions/shared/AGENTS.md` | Rules for both agents: approval before risky actions, verify before reporting, other projects belong to their own sessions, automate checks, where files go, CI minutes, hand-over files |
| `instructions/claude/CLAUDE.part.md` | Claude-only part: model roles, when to delegate, advisor checkpoints |
| `instructions/codex/AGENTS.part.md` | Codex-only part: the same roles for Codex |
| `agents/claude/`, `agents/codex/` | Subagent definitions: advisor, reader, scout, Explore |
| `skills/project-handoff/` | Skill and templates for `AGENTS.md` (stable rules) and `docs/STATUS.md` (current state) in every project |
| `starter/` | Instructions for a folder where a chat for a new project starts: it creates the project, plans before writing code, and moves into the project folder |
| `expansions/` | Optional add-ons, each switched on by itself: status line, MCP cleanup, strict advisor checkpoints |
| `scripts/new-config-repo.ps1` | Makes your private `<you>/agent-config` from a clone of the playbook and adds `my/` |
| `scripts/install.ps1` | Copies agents and skill into place, deploys the instructions, prints the settings to merge |
| `scripts/deploy-instructions.ps1` | Builds `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`; refuses to overwrite hand edits |
| `scripts/update.ps1` | Merges the latest playbook into your copy and previews what the deploy would change |
| `examples/` | Templates for `my/`, settings to merge (Sonnet subagents, "ask first" for force-push / prod deploy / DB reset, a deny list for `.env` files) |
| `docs/optional-modules.md` | Optional modules, see below |

## Set up in 15 minutes

Requirements: Windows with PowerShell 7 (`pwsh`), Git, the GitHub CLI (`gh`, signed in), Node.js (for the status line expansion), Claude Code and/or Codex CLI. On macOS or Linux, follow the same steps by hand (the scripts are PowerShell).

**Fastest:** open Claude Code or Codex in an empty folder and say *"Set me up from https://github.com/GredesCerber/agent-playbook, following its docs/SETUP-FOR-AGENTS.md"*. The agent asks a few questions and does the steps below, asking before it creates anything on GitHub.

**By hand:**

1. **Clone and make your private copy:**
   ```powershell
   git clone https://github.com/GredesCerber/agent-playbook.git agent-config
   cd agent-config
   pwsh -File scripts/new-config-repo.ps1
   ```
   It creates `<you>/agent-config` as a private repository, checks that GitHub really reports it as private, and only then adds your `my/` folder.
2. **Fill in all six fields in `my/setup.md`**, including the private repository path and GitHub name. Use an absolute path for the projects map. The starter folder and map each accept `none`. Commit and push to `origin`.
3. **Preview, then install:**
   ```powershell
   pwsh -File scripts/install.ps1 -StarterDir C:\dev\new-project -DryRun
   pwsh -File scripts/install.ps1 -StarterDir C:\dev\new-project
   ```
   Omit `-StarterDir` to skip the starter folder. The installer skips differing copies and stops on untracked or hand-edited global instructions. Review them before using `-Force`, which replaces files and saves `.bak` copies.
4. **Merge the settings** the installer prints into `~/.claude/settings.json` (it never edits that file). Optional: switch on expansions from `expansions/`.
5. **Open a new chat** and check it: asking "which subagents do you have?" lists advisor, reader and scout.

**Later:**
- **Your own rule:** add it to `my/rules.md`, log it in `my/DEVLOG.md`, run `pwsh -File scripts/deploy-instructions.ps1` (`-DryRun` shows the diff first).
- **Playbook update:** `pwsh -File scripts/update.ps1`, look at the preview, then deploy.
- **New machine:** clone your private copy, enter it, and repeat steps 3–5 before pushing. Restore the update remote once with the commands below.
  ```powershell
  git remote add playbook https://github.com/GredesCerber/agent-playbook.git
  git remote set-url --push playbook DISABLED
  ```

## Expansions

Add-ons that switch on one at a time, each in its own folder under [expansions/](expansions/) with a README that says what it gives, what it needs and how to switch it on:

- **statusline:** model, context %, 5-hour and 7-day limits, folder and branch under the chat.
- **cleanup-mcp** (Windows): stops chrome-devtools MCP servers left over from closed sessions.
- **advisor-checkpoints:** turns the soft advisor rule into fixed checkpoints (before big plans, after a failed fix, before a large change is called done).

## Optional modules

Parts of the same working setup that depend on your machine or accounts, so they are off by default. [docs/optional-modules.md](docs/optional-modules.md) explains what each gives and how to switch it on (with a template or a ready brief for your agent):

- **Projects map:** one table of all projects, folders and owning chats, in `my/projects.md`.
- **Dispatcher and project chats:** one chat (also from the phone, via the Claude app's Remote Control) routes requests to each project's own chat.
- **Read-only copy of the rules in the cloud:** cloud chats read the same map and notes as local ones.
- **Plan before code:** new projects start with an advisor-reviewed plan (already in `starter/`).
- **Config backup with auto-commit:** every change to your `~/.claude` and `~/.codex` config is versioned in your private `agent-config`.
- **Weekly report:** old drafts to clean, unpushed repositories, GitHub Actions minutes with a month-end forecast, advisor use per project.

## Customising

- **Models:** the roles are model tiers, not names, and the defaults work on every Claude plan: the advisor runs on `opus`, readers and executors on `sonnet`, scouts on `haiku`. If your plan has a stronger model, give your installed `~/.claude/agents/advisor.md` that model (the installer leaves a differing copy alone). Codex roles inherit the session model; add `model = "..."` to a role to pin one (`~/.codex/models_cache.json` lists what your account offers).
- **Rules:** add yours in `my/rules.md`. You can also edit or delete playbook rules in `instructions/`, but such edits may conflict with later updates. The approval list and "verify before reporting" are the ones worth keeping.
- **Plugins:** the setup works without any plugin. If you use a plugin with specialised reviewers (for example a TypeScript reviewer or a build-error fixer), the orchestrator will use them as executors.
- **Contributing back:** open pull requests from a separate public fork of the playbook, never from your private `agent-config` (its history holds your personal files).

## Design notes

- **One source, two agents.** Rules shared by Claude and Codex are written once; each agent gets the shared part plus its own short part.
- **Generic in public, personal in private.** The playbook holds the method; your `agent-config` holds your values, map and history.
- **State lives in the repository, not in a chat.** `AGENTS.md` + `docs/STATUS.md` let any session (Claude or Codex, today or next month) pick up a project without the old conversation.
- **A report is a claim.** Subagent output is checked against the diff or the command output before the user hears "done".
- **The user approves; the agent checks.** Risky actions need an explicit "yes", while tests and checks run without asking, and their evidence goes into the report.

## License

[MIT](LICENSE)
