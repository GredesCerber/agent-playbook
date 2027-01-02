# agent-playbook in detail

What you do not need for the start: how the folders, roles and add-ons work, setup by hand, tuning. The start is in the [README](../README.md).

**English** · [Russian](REFERENCE.ru.md)

## The install and what comes after

The agent asks a few questions, offers to install what is missing and shows what it will write before it does. Your own global `CLAUDE.md` or `AGENTS.md` is replaced by a generated file: its text is first moved into your private folder, and a copy of the old file is kept. Your hooks and settings stay. To go back, see [docs/UNINSTALL.md](UNINSTALL.md).

![Four steps: today the core; right after, add-ons; with GitHub nothing gets lost; later all your projects in order.](images/what-grows.svg)

**Do you need GitHub?** Not to start. It is worth having: a free account and the config-backup add-on save your settings to a private repository after every answer of your agent, and one command brings them to a new computer (you sign in to your accounts yourself). Your projects can live there too.

**Your config folder must stay private.** Never copy files from `my/` to public places: issues, gists, forks, chats with others. The core setup creates no GitHub repository. The locks for a backup on GitHub (a private-only check and a pre-push hook) come with the config-backup expansion; until then, if you back the folder up to GitHub yourself, make that repository private. The agent rules also forbid copying `my/` to public places.

## From playbook to your machine

![You write to one project chat. It follows the rules, asks helpers and keeps project notes. Your private agent-config folder feeds the rules; the backup add-on saves it to your private GitHub.](images/how-it-works.svg)

You keep two sibling folders. The **playbook clone** (this repository) stays untouched and updates with one command. Your **private config folder** holds everything that is yours: your folders and language, your projects map, your own rules, a log of changes. The scripts read the playbook, add your files on top, and install the result into `~/.claude`, `~/.codex` and `~/.gemini/config`.

For Google Antigravity, where it is installed, the rules go to `~/.gemini/config/AGENTS.md` (Antigravity's own file; `~/.gemini/GEMINI.md` stays for Gemini CLI), the roles (advisor, reader, scout) to `~/.gemini/config/agents/`, and your Antigravity-only rules come from `my/rules.antigravity.md`. The deploy stops if that file exceeds 24,000 bytes (Antigravity's per-file cap), so your rules at the end are not cut off.

```mermaid
flowchart LR
    P["agent-playbook clone<br/>(public, stays pristine)"] -->|init-config.ps1<br/>once| C["config folder<br/>(private, yours)"]
    subgraph C2 [" "]
        C --- M["my/<br/>setup.md · rules*.md<br/>projects.md · DEVLOG.md"]
    end
    P -->|install.ps1| H["~/.claude<br/>~/.codex<br/>~/.gemini/config<br/>starter folder"]
    C -->|install.ps1| H
    H --> A1[Claude Code]
    H --> A2[Codex]
    H --> A3[Antigravity]
    H --> A4[Local model]
```

- Everything personal lives in `my/` in your config folder, next to the clone. The clone is never edited, so `update.ps1` can show the incoming commits and differences first and take them with a plain fast-forward.
- `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` and `~/.gemini/config/AGENTS.md` are generated from the playbook rules plus your `my/setup.md` and `my/rules*.md`. You edit the sources, never the generated files.
- `my/agents/`, `my/skills/` and `my/starter/` replace a same-named playbook file as a whole, or add a new one. `my/expansions/` does the same for add-ons, see [Your own add-on](#your-own-add-on).

## Who does what

```mermaid
flowchart TD
    U([You]) -->|request| O[Project chat = orchestrator<br/>main model: plans, delegates, verifies]
    O -->|costly decisions| A[advisor<br/>strongest model, read-only]
    O -->|find and quote| S[scout / Explore<br/>Haiku]
    O -->|read and understand| R[reader<br/>Sonnet]
    O -->|well-specified work| E[executor<br/>Sonnet]
    O <-->|hand-over| H[(AGENTS.md +<br/>docs/STATUS.md)]
```

| Role | Claude Code | Codex | Antigravity | Does |
|---|---|---|---|---|
| Orchestrator | your main model (main chat) | your main GPT model | your main model | owns the task, splits it, delegates, checks the results, talks to you |
| Advisor | `advisor` on the strongest model (Opus by default) | `advisor`, xhigh effort | `advisor` on `pro` | a second opinion on costly decisions: big plans, a fix that failed, a large change before it is called done |
| Executor | `general-purpose` on Sonnet | default subagent | — | implements a well-specified piece |
| Reader | `reader` on Sonnet | `reader` | `reader` on your model | reads transcripts, long logs, CI output and the web, and reports with quotes |
| Scout | `scout` / `Explore` on Haiku | `scout` | `scout` on `flash` | finds and quotes; no interpretation |

Why bother: the expensive model stops spending its limits on reading logs, and the advisor catches a wrong approach before it turns into a rework.

**Codex roles.** `scripts/install.ps1` copies the three TOML files from `agents/codex/` to `~/.codex/agents/` and builds `~/.codex/AGENTS.md` separately. Each named role sets its reasoning effort and inherits the model of the session that calls it; add a `model` line to pin one. There is no separate executor TOML: the default subagent inherits the parent model. After a role update, rerun the installer and review any skipped files before using `-Force`.

## How a task goes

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
| `instructions/shared/AGENTS.md` | Rules for all agents: approval before risky actions, verify before reporting, other projects belong to their own sessions, automate checks, where files go, hand-over files |
| `instructions/shared/commands.txt` | The commands that need your yes, one list for all agents |
| `instructions/claude/CLAUDE.part.md` | Claude-only part: model roles, when to delegate, other chats |
| `instructions/codex/AGENTS.part.md` | Codex-only part: the same roles for Codex |
| `instructions/antigravity/AGENTS.part.md` | Antigravity-only part: the same roles for Antigravity (`advisor`, `reader`, `scout`) |
| `instructions/local/AGENTS.md` | All the rules of a local model: short, because its memory is small. No roles and no rules of expansions |
| `instructions/other/AGENTS.part.md` | The part for [any other agent](#any-other-agent): what it has to do itself |
| `scripts/lib/agents.ps1` | The table of agents: which there are, where their rules go, how long these may be. A new agent starts with a row here |
| `agents/claude/`, `agents/codex/`, `agents/antigravity/` | Subagent definitions: advisor, reader, scout (Claude Code also Explore) |
| `skills/github-actions-minutes/` | Skill: keeping GitHub Actions cheap in private repositories, loaded only when needed |
| `skills/project-handoff/` | Skill and templates for `AGENTS.md` (stable rules) and `docs/STATUS.md` (current state) in every project |
| `starter/` | Instructions for a folder where a chat for a new project starts: it creates the project, plans before writing code, and moves into the project folder |
| `expansions/` | Optional add-ons, each switched on by itself, [listed below](#expansions) |
| `scripts/expansion.ps1` | Lists, switches on and switches off expansions and the offered settings (`core`); merges their settings with a `.bak` and `-DryRun`, and remembers what it wrote |
| `scripts/init-config.ps1` | Creates your private config folder with `my/` next to the clone and writes the pointer `~/.agent-playbook/config.json` |
| `scripts/doctor.ps1` | Looks through the setup on this computer: what is on, what is broken (a hook without its script, a failed backup), what is left for you. Changes nothing |
| `scripts/map.ps1` | Draws your setup: agents and the models of their helpers, a local model with its size and context, add-ons, what is your own, what is connected (skills of others with the name of the owner, plugins), what runs by itself. Under the picture it answers what you ask after you forgot: what runs by itself, what you can ask for, what else can be switched on, how to change something. Services and programs it cannot see: name them in `my/map.md`, a row a line, such as `- services: Supabase, Google Drive`; describe a skill in your own words there too: `- my-skill: makes invoices`. The picture and the lists stand in the `README.md` of your config folder and make themselves: at the install, at every `enable` / `disable`, and with config-backup on also after an answer when you added a skill or changed something. In a README of your own put the two lines `<!-- setup-map -->` and `<!-- /setup-map -->` where the map should be |
| `scripts/install.ps1` | Copies agents and skills (with your `my/` overrides) into place, deploys the instructions, brings the settings of everything that is on to this version |
| `scripts/deploy-instructions.ps1` | Builds `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` and `~/.gemini/config/AGENTS.md`; refuses to overwrite hand edits |
| `scripts/update.ps1` | Shows the incoming commits and differences; `-Apply` takes them (fast-forward only) and previews the install |
| `scripts/preflight.ps1` | Shows what is on this computer and what an install would change; changes nothing |
| `scripts/restore.ps1`, `scripts/find-config.ps1` | Find your config folder and restore your setup on a new machine |
| `tests/install-flow.ps1` | End-to-end check of the init, install and update flow (CI runs it) |
| `examples/` | Templates for `my/`, settings to merge (Sonnet subagents, "ask first" for force-push / merging a pull request / discarding work / prod deploy / DB reset, a deny list for `.env` files) |
| `docs/optional-modules.md` | Optional modules, see below |
| `docs/UNINSTALL.md` | How to go back |

## Setup by hand

The agent does this for you with the sentence in the README. By hand you also need one of the agents installed; Node.js is needed for the expansions statusline and guard, and for fast-check and config-backup in Antigravity; the GitHub CLI (`gh`) only for a private config repository.

1. **Clone the playbook** to a folder of your choice and create your config folder next to it:
   ```powershell
   git clone https://github.com/GredesCerber/agent-playbook.git C:\dev\agent-playbook
   cd C:\dev\agent-playbook
   pwsh -File scripts/init-config.ps1
   ```
   It creates `agent-config\my\` next to the clone (`-ConfigDir <folder>` picks another place) and writes the pointer `~/.agent-playbook/config.json`. It creates no GitHub repository.
2. **Fill in every `<FILL: ...>` in `my/setup.md`** in the config folder, including the config folder path. Use an absolute path for the projects map. The starter folder and map each accept `none`.
3. **Preview, then install** (run from the clone). `pwsh -File scripts/preflight.ps1` first shows which of your own files are in the way; the installer's last line says `RESULT: complete` or what is left:
   ```powershell
   pwsh -File scripts/install.ps1 -DryRun
   pwsh -File scripts/install.ps1
   ```
   The starter folder is the one named in `my/setup.md` (`none` leaves it out; `-StarterDir <folder>` names another). Your own `AGENTS.md` or `CLAUDE.md` there stays, unless you give both `-StarterDir` and `-Force`. The installer skips differing copies and stops on untracked or hand-edited global instructions. If you already have your own `CLAUDE.md` or `AGENTS.md`, first copy its text into `my/rules.md` (or `my/rules.claude.md` / `my/rules.codex.md` / `my/rules.antigravity.md`), then use `-Force`. Each replaced file of yours is kept next to the new one as `<name>.before-playbook-<date>`.
4. **Take the offered settings:** `pwsh -File scripts/expansion.ps1 enable core -DryRun` shows what it adds to `~/.claude/settings.json`, without `-DryRun` it adds it. What you already have stays. For Antigravity and Codex the add-on `guard` does the same. Optional: `pwsh -File scripts/expansion.ps1 list`, then `enable <name>` for the add-ons you want.
5. **Open a new chat** and check it: asking "which subagents do you have?" lists advisor, reader and scout.

**Later:**
- **Your own rule:** add it to `my/rules.md` (all agents) or `my/rules.claude.md` / `my/rules.codex.md` / `my/rules.antigravity.md` (one agent), log it in `my/DEVLOG.md`, run `pwsh -File scripts/deploy-instructions.ps1` (`-DryRun` first shows what would change).
- **Playbook update** (the update-reminder expansion tells you when there is one): `pwsh -File scripts/update.ps1` shows what would change and changes nothing; run the `-Apply` command it prints (hooks run from the clone, so their new code is active right then), then `install.ps1`. It also renews the playbook's own entries in your settings. What you changed or deleted there stays, and it names it; rules that ask or refuse are only ever added.
- **New machine:** clone the playbook, then run one command: `pwsh -File scripts/restore.ps1 -From <your private config repo URL>` (add `-DryRun` first to see what it would do). It clones your private config repo, restores your settings, agents, own skills and commands, memory, expansions and the push lock with machine paths rewritten, runs the installer, and ends with a list of what differs, what the backup did not hold and what is left to do; for a private repo it needs `git` (and `gh`) signed in. What stays manual: sign-ins, `.env` files, Remote Control, connectors. Details in [expansions/config-backup/README.md](../expansions/config-backup/README.md).
  Not sure where your config is? `pwsh -File scripts/find-config.ps1` looks on this machine and in your private GitHub repositories. Anything personal the playbook cannot know (your tools, plugins, MCP servers, skill repos) goes into `my/restore.extra.ps1` in your config: the restore runs it last, so nothing personal has to be remembered.

## Any other agent

The playbook knows the files, roles and hooks of Antigravity, Claude Code, Codex and a local model in Pi. Any other agent that reads a Markdown file with rules in every project can use the same rules:

1. Find in its documentation where that file is.
2. Put the full path on the "Other agents" line of `my/setup.md`, in backticks; several are separated by commas:
   ```markdown
   - **Other agents** (...): `~\.some-agent\AGENTS.md`.
   ```
3. Run `pwsh -File scripts/install.ps1`. If the file already holds rules of yours, it stops and says how to keep them.

It gets the shared rules, those of the add-ons that are on, and your `my/rules.md` and `my/rules.other.md`; the notes in a project (`AGENTS.md`, `docs/STATUS.md`) are plain files for everyone. It has no helpers, and nothing stops a command there: it rests on the rules. An entry it cannot use is named and the install is not complete until you correct it. To stop using it, take the path off the line and delete the file.

## Your own add-on

Something of your own that runs by itself, has rules or needs setting up (a copy to your cloud folder, a button, a link to another service) is easiest to keep as one folder: `my/expansions/<name>/` in your config folder. It works like the add-ons of the playbook, is saved with your config and comes back with a restore.

| File (all optional) | What it does |
|---|---|
| `README.md` | the first line is the title in `list`; say here what it is and what has to be connected by hand |
| `settings.json` | hooks, values and `ask` / `deny` rules for Claude Code; `<EXPANSION>` in it becomes the path of the folder |
| `codex-hooks.json`, `antigravity-hooks.json` | the same for the other two |
| `rules.md`, `rules.claude.md`, `rules.codex.md`, `rules.antigravity.md` | rules for every agent, or for one |
| `skills/<name>/` | a command |
| `check.ps1` | `scripts/doctor.ps1` asks it whether all is well: short lines, exit 0 or 1, changes nothing; a line that begins with `you: ` is a step for you |
| your scripts | the hooks start them from here |

`pwsh -File scripts/expansion.ps1 enable <name>`, then `scripts/install.ps1`; `disable` takes everything out again. The name has small letters, digits and `-`, and should be one the playbook does not have (if a later version brings the same name, yours stays in its place). After you change the folder, run `install.ps1`. The folders in `expansions/` show the form; do not copy one with scripts, they use other files of the playbook. Useful to others as well? Offer it as an issue, without anything personal.

## Expansions

Add-ons that switch on one at a time with `pwsh -File scripts/expansion.ps1 enable <name>` (`list` shows them, `disable` turns one off; weekly-report also has a scheduled task, see its README). Most work in Antigravity, Claude Code and Codex; those marked "Claude Code" set up something only it has. Antigravity and Codex keep hooks in files of their own, and Codex runs a new one only after you have trusted it in `/hooks`. The rules of an expansion (`rules.md`) reach every agent, those in `rules.<agent>.md` only that one. Each lives in its own folder under [expansions/](../expansions/) with a README that says what it gives and what it needs. The script merges an expansion's entries into the settings of each agent (a `.bak` is kept, `-DryRun` previews) and the deploy adds its rules. Each works almost out of the box and is meant to be tuned as you work: change its values in your settings or add rules in `my/`. The list:

- **statusline** (Claude Code): model, context %, 5-hour and 7-day limits, folder in a line under the chat, plus the branch in a git worktree session.
  Who needs this: you use Claude Code and want the model, context and plan limits in view while you work.
- **cleanup-mcp** (Claude Code): stops chrome-devtools MCP servers left over from closed sessions, and ECC hooks that have hung for more than 30 minutes.
  Who needs this: you use the chrome-devtools MCP server or the ECC plugin with Claude Code on Windows.
- **guard:** stops a dangerous command (force-push, a merge, a production deploy) before it runs and has the agent ask you. One list for all agents: `instructions/shared/commands.txt` and your own `my/commands.txt`. A hook in Antigravity and Codex; in Claude Code the offered settings (`core`) do it. It guards against mistakes and is not a wall.
  Who needs this: you use Antigravity or Codex.
- **fast-check:** before a turn ends, runs the project's `scripts/check.ps1` and sends a failure back to the agent (allow-listed projects only).
  Who needs this: your projects have tests and you want the agent to run them before it says it is done.
- **wsl-ci:** runs a project's full CI on a clean copy of a commit inside WSL before you push, plus a WSL toolchain installer (`-Check`, `-Update`).
  Who needs this: your project's CI runs on Linux and you want to run it on your computer before you push.
- **sandbox** (Windows): starts a copy of a project or program on a bare Linux (WSL) or in a throwaway Windows (Windows Sandbox), so you see what it is missing; also keeps a stranger's code away from your disk and network.
  Who needs this: you give your projects to other people and want to see them start on a clean computer, or you try other people's code.
- **local-llm** (Windows): the agent looks for your solution in `my/local-llm/`; if there is none, it helps you choose an engine, a harness and a model, tries them and writes the choice down. Has ready parts for Ollama and Pi (asks before every action, key files closed, only a model on this computer) and a script that asks one question about many private files. Installs nothing by itself.
  Who needs this: you have a folder of private notes or receipts and one simple question about them.
- **weekly-report:** a weekly Markdown report: old drafts to clean (moved to a trash folder only with -Apply), big build folders, unpushed projects, Codex instruction size, GitHub Actions minutes.
  Who needs this: you have many projects and drafts on one computer and want one page a week about what piles up.
- **config-backup:** after every turn, copies your Claude Code and Codex config, your own skills and Claude's notes about your projects into your private config repo, commits and pushes; private-only push lock, secret scan, delete guard.
  Who needs this: you want your agent settings saved to a private GitHub repository after every turn.
- **update-reminder:** once a week looks whether a newer playbook is out, or a skill you copied from GitHub or a plugin has changed there, and has the agent tell you; it never updates by itself.
  Who needs this: you do not want to look for updates of the playbook, skills and plugins yourself.
- **many-chats:** rules for several chats at once: work goes to the chat that owns the project, and that chat starts and checks its cloud sessions.
  Who needs this: you keep several chats open, use cloud sessions or pass work from one chat to another.
- **dispatcher** (Claude Code): turns one chat you choose into the one you talk to about everything: it passes each request to the project's own chat and brings back the result. A hook stops it from starting subagents that would do the project's work there. Other chats do not change.
  Who needs this: you run several projects in separate chats and your main chat keeps doing their work itself.
- **advisor-checkpoints:** turns the soft advisor rule into fixed checkpoints (before big plans, after a failed fix, before a large change is called done).
  Who needs this: your agent skips the advisor and you want it consulted at fixed points.
- **ecc** (Claude Code): installs [ECC](https://github.com/affaan-m/ECC), a third-party Claude Code plugin with extra agents and skills (language reviewers, build fixers and more), always its latest version. ECC's hooks run with its default `standard` profile, including a gate that stops the first edit of each file, the first shell command of a session that is not read-only, and destructive commands until the agent states facts; the expansion's README shows how to turn them down. It takes context in every session.
  Who needs this: you use Claude Code, your plan has room to spare and you want ready language reviewers and build fixers from a third-party plugin.
- **burn-mode:** when you say "burn mode" or type `/burn-mode`, the agent spends plan limits that are about to reset on unfinished work in your projects, one chat per project, and stops at the lines you set. Work for GPT and Gemini (Windows only) goes through a script that sends only repositories you have named; the list is empty at first.
  Who needs this: you often leave part of a weekly limit unused and have projects with unfinished work.
- **lean** (Claude Code): for Claude Pro and other tight plans: subagents default to Haiku and the rules keep the code in a Sonnet main chat, the advisor to once per task. Pair it with the ECC `minimal` hook profile.
  Who needs this: you use Claude Code on Claude Pro or another plan where limits run out fast.

## Optional modules

Parts of the same working setup that depend on your machine or accounts, so they are off by default. [docs/optional-modules.md](optional-modules.md) explains what each gives and how to switch it on (with a template or a ready brief for your agent):

- **Projects map:** one table of all projects, folders and owning chats, in `my/projects.md`.
- **Dispatcher and project chats:** one chat (also from the phone, via the Claude app's Remote Control) routes requests to each project's own chat.
- **Read-only copy of the rules in the cloud:** cloud chats read the same map and notes as local ones.
- **Plan before code:** new projects start with an advisor-reviewed plan (already in `starter/`).
- **Config backup with auto-commit:** every change to your `~/.claude` and `~/.codex` config is versioned in your private config folder (the config-backup expansion).
- **Weekly report:** old drafts to clean, unpushed repositories, GitHub Actions minutes with a month-end forecast, advisor use per project.

## Customising

- **Models:** the roles are model tiers, not names, and the defaults work on every Claude plan: the advisor runs on `opus`, readers and executors on `sonnet`, scouts on `haiku`. If your plan has a stronger model, copy `agents/claude/advisor.md` to your config folder's `my/agents/claude/advisor.md`, set that model there and rerun `install.ps1`. Codex roles inherit the session model; add `model = "..."` to a role to pin one (`~/.codex/models_cache.json` lists what your account offers). Antigravity pins `advisor` to `pro` and `scout` to `flash`, and `reader` inherits your model; override them in `my/agents/antigravity/`.
- **Rules:** personal rules go in `my/rules.md` (all agents) or `my/rules.claude.md` / `my/rules.codex.md` / `my/rules.antigravity.md` (one agent). They come last in the built file and win over the playbook rules; to change an approval or confidentiality rule, name it. To change a subagent, skill or starter file, put your own version in `my/agents/`, `my/skills/` or `my/starter/`: it replaces the playbook file of the same name as a whole. Do not edit the clone: `update.ps1` refuses to run on a modified clone. The approval list and "verify before reporting" are worth keeping.
- **Fewer questions before a merge:** the rules let one "yes" to a merge hold until the checks are green, but the stop before `gh pr merge` then asks again. To be asked once only, take the two `gh pr merge*` lines out of `permissions.ask` in `~/.claude/settings.json` yourself (an update does not put them back); for Antigravity and Codex write `off gh pr merge*` into `my/commands.txt`. After that only the text of the rules stands before a merge.
- **Plugins:** the setup works without any plugin. If you use a plugin with specialised reviewers (for example a TypeScript reviewer or a build-error fixer), the orchestrator will use them as executors.
- **Something got in the way?** Tell the author in an [issue](https://github.com/GredesCerber/agent-playbook/issues/new/choose), in any language. Your agent can write it: it shows you the text and sends it only after your yes. Issues are public.
- **Contributing back:** open pull requests from a fork of the playbook. Your config folder is a separate folder, so your personal files are never in the fork.

## Design notes

- **One source, all agents, none of them the main one.** The rules and the list of dangerous commands are written once, in files that belong to no agent; each agent gets them through a small part of its own.
- **Generic in public, personal in private.** The playbook holds the method; your config folder holds your values, map and history.
- **State lives in the repository, not in a chat.** `AGENTS.md` + `docs/STATUS.md` let any session (in any agent, today or next month) pick up a project without the old conversation.
- **A report is a claim.** Subagent output is checked against the diff or the command output before the user hears "done".
- **Findings do not get lost.** A subagent does not fix what is outside its task, it reports it; the main chat fixes the small ones in files it already changes, writes the rest into `docs/STATUS.md` where it may change that file (never a security hole of a public repository) and tells the user.
- **The user approves; the agent checks.** Risky actions need an explicit "yes". Work that can be undone, tests and checks run without asking, and their evidence goes into the report: a question that is always answered "yes" protects nothing and teaches the user to stop reading.
- **What really stops an agent.** The rules are text: they tell the agent to ask, and it can still slip. Before the listed commands (force-push, `gh pr merge`, `git clean`, a production deploy and others, see `instructions/shared/commands.txt`) the agent is really stopped: in Antigravity and Codex by the guard add-on, in Claude Code by the offered settings (`enable core`). Deleting files and a plain `git push` rest on the rules alone.
