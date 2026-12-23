# Setting a user up from agent-playbook (for the agent)

You are a coding agent (Claude Code, Codex or Google Antigravity). The user asked you to set them up from agent-playbook. Follow these steps in order. Talk to the user in their language and in plain words. Ask before anything that writes into their home folder, and show what you will do first. Core setup creates no GitHub repository; never create one, and never put the user's config folder in a public place.

The setup is for Windows only. On macOS or Linux, say so and stop.

**What goes wrong most often:**
- **Settings that already exist are not a finished setup.** Most people have some. The playbook is built around them: carry on to step 3, do not stop with "you already have something configured".
- **`STOP`, `SKIPPED` and `RESULT: NOT complete` mean "not finished yet".** Tell the user what is left and do it with them. The setup is done only when `install.ps1` ends with `RESULT: complete`.
- **Do not say "you do not need this" about something you have not checked.** Say what it does, what you checked and what you found. The user decides.
- **Install the whole core, do not pick pieces of it by hand.** Copied pieces get no updates and look like the user's own files later. "Install everything" means the core and every add-on, not the parts you suggested; name what those add-ons cost and ask once.

## Before the first question

1. **Check the tools:** `git --version` (and that `git config --global user.name` and `user.email` are set; if not, offer to set them), `pwsh -v` (7.5 or later), `node -v` (only the status line add-on needs Node.js), `gh --version`, and which of Claude Code / Codex / Google Antigravity (`agy --version`) is installed; the setup covers each one that is there. The playbook's scripts need PowerShell 7.5 or later and git; `gh` (signed in) is needed for a private config repository. If something is missing, say what and why, offer to install it (on Windows with `winget`), and do it after the user's yes. Decide yourself what else their setup needs; the scripts only do the parts that must be exact.
2. **Clone the playbook and look:** `git clone https://github.com/GredesCerber/agent-playbook.git C:\dev\agent-playbook` (or a folder the user named; use the clone if it is already there). The clone changes none of their settings; do not edit it. Then run `pwsh -File scripts/preflight.ps1` in it. It only reads, and prints what is on this computer and what an install does to it. Its first line decides:
   - `STATE: clean` or `STATE: own settings`: go on with step 3. If it lists a config folder to restore, or the user says they have one, go to "Restoring an existing config" below instead.
   - `STATE: half installed`: say what is not in place yet and finish it. If it shows a config folder in use and `my/setup.md: filled in`, the questions are already answered: show what changes, ask "adapt, replace or stop" for the user's own files, and go to step 5. Otherwise go on with step 3 (or restore, as above). Existing files in the config folder are kept.
   - `STATE: playbook installed`: say so, show what `pwsh -File scripts/update.ps1` prints and offer the update, then go to step 7.

## The first message

3. **Say this first, in one message, before you change anything.** Take the facts from preflight, read each `REPLACED` file, name their real files, and keep it short:
   - **What you get:** one set of rules for all your agents (ask before risky steps, check before saying "done", where files go), helper agents (one reviews costly decisions, cheaper ones search and read), and notes that let a new chat continue a project.
   - **What changes in your files:** each `REPLACED` and `SAME NAME` line, in plain words. If there are none, say so.
   - **What you could lose:** no file is deleted, and each replaced one is kept next to the new one as `<name>.before-playbook-<date>`. Say what stops working in each choice below. The rules will apply in all their projects. If a rule of theirs skips a yes (for example "push without asking"), quote it and say what changes: the agent will still ask before risky steps, unless they write into `my/rules.md` which approval rule they change.
   - **What stays:** the `STAYS` lines, projects, chats, sign-ins, plugins.
   - **How to go back:** `docs/UNINSTALL.md`.
   - **Your choice** (only when they have own rules or same-named agents or skills):
     1. **Adapt** (recommended): your rules move into your private folder word for word and win over the playbook's, except that a general rule does not switch off asking before risky steps. Your own agents and skills with the same names stay in use instead of the playbook's.
     2. **Replace:** only the playbook's rules, agents and skills apply. Yours stay as copies and stop working.
     3. **Stop:** nothing is installed.
   - **Three questions,** each with a suggestion they can accept by saying "yes":
     - the language for answers;
     - the folders, as one list: work folder for drafts and logs (suggest `C:\dev\work`), documents folder for finished non-code files (suggest one synced to their cloud drive, if they have one), starter folder for new projects (`C:\dev\new-project`, or none), private config folder (`agent-config` next to the clone), and whether they want a projects map;
     - which plan they have (Pro, Max, other). The playbook's advisor runs on Opus. If preflight shows `advisorModel`, a built-in advisor is on as well: ask which one to keep, or both will be called. To keep the playbook's, offer to remove `advisorModel` in step 6. On a plan with little Opus, offer a copy of `agents/claude/advisor.md` in `my/agents/claude/` with `model: sonnet`.

   Wait for the answer. Do not choose for them.

## Install

4. **Create the config folder:** in the clone, `pwsh -File scripts/init-config.ps1 [-ConfigDir <folder>]` (add `-DryRun` first if the user wants a preview). It creates `my/` there and writes the pointer `~/.agent-playbook/config.json`. Fill in `my/setup.md` with the answers (replace every `<FILL: ...>`; set the projects map to the full path of `my/projects.md` or `none`; set the config folder to its full path). Show the filled block to the user.
5. **Install what they chose:**
   - **Adapt:** copy the text of each `REPLACED` file into the config folder **word for word, never a summary**: `my/rules.md` for what fits every agent, `my/rules.claude.md` / `my/rules.codex.md` / `my/rules.antigravity.md` for the rest. Copy each `SAME NAME` agent to `my/agents/<claude|codex|antigravity>/` and each such skill folder to `my/skills/`. Show the user what went where. If one of their rules contradicts a playbook rule, name it: theirs wins, unless it is about approval or confidentiality.
     Then clean up **together with the user**: compare their rules with the core rules and list which repeat them, which contradict them, and which are only theirs. A rule that is stricter or more specific than the playbook's counts as theirs. Offer to keep in `my/` only the last group and the contradictions they want to win. Change it after their yes; the full old text will be kept in the `.before-playbook` copy.
   - **Replace:** copy nothing; the installer keeps their files as copies.
   - Then `pwsh -File scripts/install.ps1 [-StarterDir <folder>] -Force -DryRun`: show what it would write. After their yes, the same without `-DryRun`. `-Force` is needed only when there are `REPLACED` or `SAME NAME` files; with nothing of theirs in the way, leave it out. In "adapt", check before `-Force` that every such file is in `my/`, in full or as cleaned up with the user. A starter folder that already has its own `AGENTS.md` is reported as `starter: SKIPPED` and `-Force` replaces it too (a copy is kept): tell the user, or leave `-StarterDir` out.
   - The last line must be `RESULT: complete`. Otherwise do what it says and run it again. Tell the user where the kept copies are.
6. **Settings:** show the settings the installer printed and offer to merge them into `~/.claude/settings.json`. Merge only after the user's "yes", keep every existing key, and make sure the file still parses. Where the user already has a different value for the same setting (for example `CLAUDE_CODE_SUBAGENT_MODEL`), keep theirs: list each such conflict and change it only if they ask. On a plan with tight limits, `haiku` there is a fair choice.
   - If their settings hold the older rules `Bash(... *.env*)`, `PowerShell(... *.env*)` or `Read(**/.env.*)`, offer to remove them: they also block `.env.example` and searches that merely mention `.env`.
   - Say what the `.env` rules do not do: they stop Claude Code's file tools and the file commands it recognizes, not a script or program that opens the file itself, a search that does not name the file, or another agent (Codex and Antigravity do not read these settings). In the working folder every `.env.*` except `.env.example` is blocked; elsewhere only the listed names. The Claude Code docs describe the command check for Bash, not for PowerShell.

## After the install

7. **Check:** ask the user to open a new chat and confirm the subagents (advisor, reader, scout).
8. **Offer the add-ons** from `pwsh -File scripts/expansion.ps1 list` and the modules from `docs/optional-modules.md` in one short list. For each add-on the command prints who needs it and what to check. Check that on this computer first, then write one line per add-on: `<name>: <what it does for them>. Checked: <what you found>`, or `Not checked: <why>`. Give no verdict such as "not needed"; if something is missing for it to work, say what. Their hooks, settings, plugin and status line work in Claude Code only, while the rules of any expansion reach every agent. Switch on only the ones the user picks, each with its own "yes" (or one yes to the whole list with its costs, if they asked for everything), and say that it is meant to be tuned during real work (its README lists the knobs).
9. **Report:** what was installed, where the playbook clone, the config folder and the kept copies are, and what the user still has to do by hand (for example Remote Control per folder in the Claude app).
   **Say how to use it from tomorrow,** in their language: in an existing project, open a chat in its folder and ask "connect this project to the playbook with the project-handoff skill"; for a new one, open a chat in the starter folder and describe the idea; later "continue from STATUS.md" and "update the status". Offer to connect the project they work on now.
   Tell them the config folder is private; if they back it up to GitHub, the repository must be private. Log the setup as the first entry in `my/DEVLOG.md`, including which keys you added to `settings.json` (uninstalling needs this). Later playbook updates: `pwsh -File scripts/update.ps1` shows what is new and changes nothing; take it with the `-Apply` command it prints, after the user's yes. How to undo the setup: `docs/UNINSTALL.md` in the clone.

## Restoring an existing config

For a reinstall or a new machine. Preflight prints what it found on this computer (the pointer, an `agent-config` folder next to the clone) and, if `gh` is signed in, in the user's private GitHub repositories that hold `my/setup.md`.

- **A git repository:** run the `restore.ps1` command that preflight prints, with `-DryRun`, show the user what it would do, and after their yes run it without `-DryRun`. It restores settings, agents, memory, expansions, the push lock and the weekly task, runs the installer, rewrites the old machine's paths and finally runs the user's own `my/restore.extra.ps1` (their tools, plugins, MCP servers, skill repos). Read its report to the user: what was kept because it differs (each such file has the old computer's version next to it as `<name>.from-backup`; help merge it, then delete that file), what the backup did not hold, and what stays manual (sign-ins, Remote Control, `.env` files, connectors). Then go to step 7.
- **A local folder that is not a git repository:** `restore.ps1` does not work on it, and the core setup does not make one. Keep the folder and go through steps 3-6, with `-ConfigDir <that folder>` in step 4 (existing files are kept). It may still list add-ons in `expansions.txt`, and their hooks and status line are not in the new settings: after step 6 run `pwsh -File scripts/expansion.ps1 list` and, after the user's yes, run `enable` again for each line marked `[on]` (weekly-report also needs its `register.ps1`, see its README).
