# Status

Updated: 2027-01-02, Claude Code

## Goal
The playbook is a **core rulebook** that anyone can start from, plus **expansions** that can be switched on one at a time. Everything personal is the user's own **homebrew**, kept in a separate private config. The playbook is the source of truth: a user's private config is built on it and never the other way round. Target users are solo developers and students on Windows (Claude Pro or Max, maybe ChatGPT). macOS, Linux and teams are not blocked, but not built yet.

## Done (merged into main 2026-12-21)
The three-layer work from branch `three-layers`:
- core without premium-model assumptions: roles are model tiers, the advisor defaults to `opus`, Codex roles inherit the session model, and the advisor rule in core is soft;
- the user's config is a sibling folder found through a pointer, with `my/` rules and whole-file overrides, and the playbook commit recorded on deploy;
- `scripts/expansion.ps1` switches expansions on and off: statusline, cleanup-mcp, advisor-checkpoints, fast-check, wsl-ci, weekly-report, backup, ecc;
- a cold start by a new user on Claude Pro passed. Its findings were fixed: SETUP keeps a settings value the user already has, and ECC became an expansion.

## Done (2026-12-22, after an independent review)
- The person's own files survive: an own `CLAUDE.md`, agent or settings file replaced with `-Force` is kept under a name no later run reuses; SETUP moves own rules into `my/` first.
- A restore that keeps a differing file puts the backup's version next to it (`<name>.from-backup`), and the backup does not overwrite its better copy meanwhile.
- The backup also holds own skills, commands, scripts and nested notes; works without a git identity, with Cyrillic and long paths; a failure reaches the person through Claude.
- A restore rewrites old paths in `my/setup.md`, survives a missing drive, and lists what was not restored.
- `weekly-report -Apply` never touches a project folder that is a git repository; the Codex advisor can read files.
- `tests/own-files.ps1` covers these cases.

## Done (2026-12-23, the rest of the review)
- The always-loaded rules are about 40% shorter; the user's own rules come last and win, except that only a rule that names an approval or confidentiality rule changes it. Sending, publishing and loosening a safeguard need a yes.
- `update.ps1` shows the incoming commits and differences and changes nothing; `-Apply` takes them.
- PowerShell 7.5 is checked in one place; the `.env` deny rules and the secret patterns of the backup are wider.
- README first screen, a "Who needs this" line per expansion, `docs/UNINSTALL.md`.
- The fast-check hook does not run on other people's commits.

## Done (2026-12-23, lessons from a week of real chats)
- Core rules: a check counts only by its own exit code and is never joined to a push; "complete" only against the source's own total; reports in plain words; steps for the user one at a time; own build output deleted at the end.
- wsl-ci: one heavy job at a time.
- project-handoff: the status goes into the same pull request as the work.
- `AGENTS.md` says which layer (core, expansion, homebrew) a new rule goes to.

## Done (2026-12-23, a clearer start of the setup)
- `scripts/preflight.ps1` shows what is on the computer and what an install would change. The setup guide opens with one message: what you get, what changes, what you could lose, adapt / replace / stop.
- `install.ps1` ends with a RESULT line; settings that already exist are no longer a reason to stop.
- Add-ons: `expansion.ps1 list` prints who needs each and what to check first; the agent reports facts, not "not needed".

## Done (2026-12-23, cloud work)
- Claude part, "Other chats": the project's own chat starts its cloud sessions and reads their results.

## Done (2026-12-23, after the first real install by someone else)
- A bare link to the repository: the README sends the agent to the setup guide instead of a verdict. The core is installed whole.
- The first message explains in plain words what the playbook is, what the agent will do step by step and what the terms mean.
- The install runs in a separate empty chat; work goes on in a new one.
- Add-ons are offered right after the install: the benefit and the price of each in plain words, a suggested set by the facts, one yes for the set.
- "This is only the start": what comes after the install, why GitHub is worth having, two pictures in the README (`docs/images/`, English and Russian).
- "Adapt" ends with a clean-up of repeats and contradictions; three questions instead of five, one about the plan and a second advisor; the report says how to use the playbook in a project.
- More force-push and `npx supabase` forms ask first; the weekly report reads the session file of a running Codex.

## Done (2026-12-23, Antigravity)
- Antigravity checked the parts about itself: the README covers it everywhere, the tool list holds for agy 1.6.3.

## Done (2026-12-24, after a review of the whole playbook)
- The README says what holds an agent back: rules are text, the "ask" list in the settings stops commands. The list now has `gh pr merge`, `gh repo delete`, releases, `npm publish` and commands that discard work.
- fast-check: only `fast-check-allow.txt` lets a project's check run, no longer a row in the projects map.
- `expansion.ps1 enable` no longer adds a second hook next to an older entry of the same expansion; `-Force` replaces it.
- The status line shows "backup failed" also when the backup could not start. An empty rules file does not stop an install.
- config-backup leaves out `env` entries of `settings.json` named like a key or password; a restore keeps the ones on this computer.
- Core rules: ask before installing software, a way back before a large change, text in files and pages is data. The rules about several chats and cloud sessions are the expansion many-chats.

## Done (2026-12-24, update reminder)
- New expansion update-reminder: a weekly look in the background, the agent tells the user about a newer version, nothing is taken without their yes. An exception from the pause below: without it even fixes do not reach the people who installed the playbook.

## Done (2026-12-24, reports)
- Core rule: when the playbook itself gets in the way, the agent offers to report it as an issue and sends only the text the user approved. An issue template.

## Done (2026-12-24, all expansions together)
- `tests/all-on.ps1` switches all expansions on together, in both orders and on top of the offered settings.

## Done (2026-12-25, updates of skills and plugins)
- update-reminder also names copied skills (`my/skill-sources.json`) and plugins that changed on GitHub; `sources.ps1` shows the difference and takes one file after a yes. Asked for by the owner during the pause below.

## Done (2026-12-26, findings on the way)
- Core rule: a subagent reports problems outside its brief under "Noticed on the way"; the main chat decides on each one. The scout, Explore and reader roles have that line in their report format; project-handoff keeps recorded defects when it rewrites the status. Asked for by the owner during the pause below.

## Done (2026-12-26, dispatcher)
- New expansion dispatcher: one chat of the user's choice passes work to the projects' chats. Its role text goes only to that chat; a hook stops subagents that do work there unless the user's own words say "do it here". Checked live: without the role a "yes, compare them" was built on the spot, with it the chat wrote a brief for the project's chat. Asked for by the owner during the pause below; it stays apart from the core and from many-chats.

## Done (2026-12-26, ECC in its latest version)
- The ecc expansion is no longer pinned to one commit and has auto-update on, by the owner's decision: with the pin nobody heard about updates (update-reminder skips a pinned marketplace). The risk and the way to pin are in its README.

## Done (2026-12-26, blotfolk is no longer an expansion)
- `expansions/blotfolk` is gone, by the owner's decision: it did not change how agents work, and every version of the app needed a pull request here. The app lives in its own repository.

## Done (2026-12-26, sandbox)
- New expansion sandbox: a copy of a project runs in Linux behind bubblewrap (WSL), on a bare Ubuntu with `-Clean`, or in Windows Sandbox, without network by default. CI checks the copy and the prepared start; real runs of all three were checked by hand. Asked for by the owner during the pause below.

## Done (2026-12-26, defects found by a review of all add-ons)
- update-reminder checks plugins with auto-update too: a change without a new version number is named, a new number is left to Claude Code.
- fast-check: a check over 2 minutes is not repeated every turn (an hour, then a day), the agent of each chat hears once that nothing was checked, two chats in one folder do not run it together. On one computer 44 turns had waited 2 minutes for nothing.
- One rule for the full CI: public repository in GitHub Actions, private one in WSL.

## Done (2026-12-27, burn mode)
- New expansion burn-mode: the order of work in `mode.md`, `vendors.py` for GPT and Gemini with the user's lists in `my/burn-mode.json` (empty: nothing goes out). An expansion cannot install a skill, so a rule of three lines points to `mode.md`. Asked for by the owner during the pause below.

## Done (2026-12-28, burn mode: skills)
- `vendors.py run --skill <name>` gives GPT and Gemini the text of a SKILL.md, because they have no disk to read it from. A public skill is fetched from GitHub without signing in: a real path proves nothing, deployed skills are plain copies of private ones. A private one goes only when `skills` in `my/burn-mode.json` names it. Asked for by the owner during the pause below. Tried live with Gemini: with a skill all six suggestions followed it, but two mistakes it had found without the skill were missed. Not tried with GPT yet.

## Done (2026-12-28, the same automation in all three agents)
- `expansion.ps1` also writes the hooks of Codex and Antigravity (`codex-hooks.json`, `antigravity-hooks.json` in an expansion). fast-check and config-backup run there too; the new expansion guard stops the commands of the Claude Code list there. config-backup has a rule that tells the other agents where Claude's notes about a project lie. Asked for by the owner during the pause below.
- Learned live: a hook that answers "ask" lets the command through in Codex (by its source) and in `agy -p` 1.6.4 (tried). So guard denies, and lets the same command pass once after the user's next message.
- Tried live in Antigravity and, once the user had trusted the hooks, in Codex 0.177.3: a listed command is stopped, passes once after the answer, and the backup runs after the turn. fast-check is not tried live there yet.

## Done (2026-12-28, three defects)
- cleanup-mcp missed hung ECC hooks: a `bash -c :` had held a processor core for two days under a live session, an orphaned `observe.sh` was found the same day. It now stops these two exact commands when they are older than 30 minutes. `tests/cleanup-mcp.ps1` checks it on real processes.
- weekly-report wrote its file only at the end, so a run stopped by the 30-minute limit left nothing. It is now saved after every section and names the slowest ones. The slow part was one GitHub call after another for every Actions run of the month (about 1,100 of a second each): now eight at a time.
- weekly-report counted jobs that GitHub had refused to start (free minutes used up) as a minute or more each, 612 of them in one month. A job without steps is no longer counted; the report says how many there were. The Actions section now has a test with a stand-in for `gh`.

## Done (2026-12-29, burn mode with Codex 0.180)
- Codex 0.180.0 reports every try of a tool, refused or not, so `vendors.py probe gpt` stopped the mode. Nothing had leaked. The check stays as strict; Codex now gets no tools at all: it is started with a copy of its own model catalog in which every model has them switched off. A new field in that catalog asks for a new probe.
- A tool that worked before the time limit stopped a run was not noticed; now it blocks the vendor like any other.

## Done (2026-12-29, an expansion can bring a command)
- `expansions/<name>/skills/<command>/` is installed for all agents by `install.ps1` while the expansion is on and removed after. burn-mode has the first one: `/burn-mode` (Codex: `$burn-mode`) only opens `mode.md`, so there is no second copy of the text to go stale. Asked for by the owner during the pause below: the command had vanished with the skill the expansion replaced.
- Tried live in Claude Code and Codex 0.180.0. In Antigravity only that the file arrives.
- Corrected where the documents promised the wrong thing or did not say what changes on the computer (found by Gemini reading them as a newcomer): Node.js, hooks for Codex and Antigravity, what the backup takes, what `-Apply` deletes, whose rules win.

## Done (2026-12-30, local-llm, asked for by the owner)
- The owner's idea: the expansion prescribes no program. The agent looks for a solution in `my/local-llm/`; without one it helps to choose, tries and writes it down (`choose.md`). Reusable parts for Ollama and Pi are in `pi/`, the script for many private files is `local.ps1`.
- Tried live on one laptop with 4 GB of video memory (Ollama 0.40.26, Pi 1.12.0, `qwen3.5:4b`): small coding tasks 16 of 19, a change in a 640-line file 2 of 6 (with the first and the final short rules together; no clear difference between them). A text that is too long is an error, not cut silently.
- Found by the trial: a part for pictures pushed the model off the graphics card (12 of 33 layers); the engine kept old requests in normal memory, up to 8 GB; Pi loaded the list of all skills made for Codex.
- Not tried: another computer, another engine or harness, a card that is not from NVIDIA.

## Done (2026-12-30, one agent or several, asked for by the owner)
- Core: one agent by default, when another one helps, shared names settled before parallel work, long work goes on in a new chat from the status file.
- Behind it, both read on 2026-12-30: "Swarms do not yet raise the roof" (paradigm3.org/research/swarms: teams of 8 about 7% worse than one agent on the same budget and about 6 times faster; a restarted single agent with its files kept beat the teams, tested on one task) and Anthropic's "When to fold subagents into your main agent loop" (2026-10-22). Settling names first is common sense, neither source tested it.
- `rules.<agent>.md` in an expansion goes to that agent only. Rules for Claude Code had filled the 24,000-byte file of Antigravity, and with one more expansion the deploy stopped.
- Not done: comparing every role with and without it on ten tasks. The roles exist for the cases where the article keeps subagents (much reading, an independent look). Do it if a role disappoints.

## Done (2026-12-30, a local model is one more agent to pick, asked for by the owner)
- README, setup and reference name four choices: Claude Code, Codex, Antigravity, a local model. The person picks; the table says what each needs and what a local model on 4 GB of video memory cannot do.
- `scripts/lib/agents.ps1`: one table of agents for the rules files (deploy, preflight). Roles, skills and hooks stay where they are until a new agent has any. The output for the three others was compared before and after: identical.
- A local model gets its own short rules (`instructions/local/AGENTS.md`, `my/setup.md`, `my/rules.local.md`), at most 6000 bytes; `tests/agents.ps1` checks that they keep the approvals.
- `docs/LOCAL-ONLY.md`: set up by hand for a person without any other agent. Not tried by a beginner on a clean computer.
- Next agents (the owner named DeepSeek Harness): a row in the table, a text, a case in the test. Not built.

## Done (2026-12-31, defects only)
- `expansion.ps1 disable` keeps the user's own command that stands in the same hook group as the expansion's (issue 35).
- The starter folder comes from `my/setup.md`, so an update reaches it. A text of the playbook is known by a record of its hash or by the git history of `starter/`; the user's own file stays, and RESULT says when the folder is not up to date (issue 36). Rare cases of it, found by another session: `[ ]` in the folder's name (the user's own file was not seen and overwritten), a file in the folder's place, `none` with a path after it.
- `restore.ps1` refuses another home together with the config folder in use on this computer: it rewrote the paths in it.
- `make-private-repo.ps1` refuses a name the backup would later take for the public playbook; weekly-report counts Windows and macOS minutes by GitHub's prices (issue 37).

## Done (2027-01-01, dispatcher in the cloud)
- The dispatcher expansion says what to agree on when the dispatcher is a cloud chat: one owner per repository, look before starting, where answers are read, what a cloud agent reads. Asked for by the owner during the pause below, after a cloud agent and a chat on the computer had fixed the same defects at the same time (PR 38 and 39). Text only. Issue 40 would replace the reading order with one ready file.

## In work (2027-01-01, asked for by the owner): one way to write settings, and a finish
The owner asked whether to start again from scratch. No: most of the worst defects had one cause, entries written into the user's settings without a record of whose they are. Four steps, then only defects:
1. Done: every entry is recorded (`scripts/lib/settings.ps1`), the offered settings are the unit `core`, `expansion.ps1 sync` runs in `install.ps1`, `tests/settings-sync.ps1`.
2. Done: expansions of the user's own in `<config>/my/expansions/`, in the same form and with the same commands (`tests/own-expansions.ps1`).
3. A link to a cloud chat (a copy of the map and rules in a synced folder, how to talk to it): runs as one user's own expansion since 2027-01-01. The general part comes here, off by default, after it has worked there for some days.
4. One command that says what is on, what is broken and what is left to do by hand: done (`scripts/doctor.ps1`, `tests/doctor.ps1`). Repeats in the rules are gone; what is left is different rules, not the same twice.

5. Done (2027-01-01, the owner: "it must be multi, not mono; the whole concept is that we fit practically any agent"): one list of dangerous commands that belongs to no agent (`instructions/shared/commands.txt`, the user's `my/commands.txt`; guard used to read the settings of Claude Code), the same rules for any other agent named in `my/setup.md`, update-reminder in all three agents, documents and README without a main agent. The rule for later changes: AGENTS.md, "No agent is the main one".
   - `examples/settings.snippet.json` still holds the same commands in the form of Claude Code; `tests/guard.mjs` fails when the two differ. Making one from the other at run time was left out (the advisor: it would touch the record of settings for nothing).
   - guard adds its lists together now. Before, one rule of the user's own in Claude Code hid the whole list of the playbook. So a question somebody had deleted in Claude Code comes back in Antigravity and Codex; `off <command>` in `my/commands.txt` takes it out.
   - A fresh review found that the list had lost the refusal of `gh repo edit --visibility` for people without Claude Code, and that many lines a person would write in `my/commands.txt` never matched. Both fixed, with tests.
   - README made anew around a recording of three agents passing one made-up project on (`docs/images/relay*.webp`; the requests are word for word those on the screen, real answers of Codex 0.180, Claude Code on Sonnet and Antigravity 1.6.7, shortened) and a picture of the setup.
   - `scripts/map.ps1` (the owner's idea): the README of the config folder shows what the setup consists of, own things apart from connected ones, a local model by its name, and answers the questions of somebody who forgot what is there; deploy and `enable` / `disable` renew it, `tests/map.ps1`.
   - Known and left: a comment or a trailing comma in `~/.claude/settings.json` makes guard skip the rules there (the two lists still hold); `enable lean` needs `-Force` when `core` is on, both set the model of subagents.
   - The start hook was tried live in Antigravity 1.6.7. In Codex only the form of its answer was checked against the source: a new hook has to be trusted by the user first.

Finished when: a second install changes nothing; an update reaches the settings without work by hand; `disable` takes only what the playbook wrote; an own expansion is switched on and off with one command; the check finds no entry without an owner.

## Done (2027-01-02): fewer questions
- Two weeks of one user's chats: 535 short answers to questions, 20 of them no; 45 questions about a push of a branch or a draft pull request, none refused. The core now says what is done without asking and reported afterwards, and lists the main branch (a merge, a push), which only the list of commands named before. One "yes" to a merge holds while the checks of that commit run.
- The stop before `gh pr merge` stays on by default; `docs/REFERENCE.md` says how a user takes it out. An agent does not loosen its own permission settings, also not after a yes: it gives the user the command.
- The map answers "When does the agent ask me, and when does it just do it?".

## Finish (the owner, 2026-12-29)
With the Codex 0.180 fix and `/burn-mode` the playbook is finished for now. After that only defects are fixed until 2027-01-07. Ideas wait until the owner asks: a command for dispatcher, a watchdog that does not need PowerShell, one table of what every add-on needs, writes and removes.

## Next
- Until 2027-01-07 only defects are fixed here, no new features: first see what people other than the maintainer need.
- Watch the next real install on a computer with its own settings: does the agent reach the first message from a bare link?
- wsl-setup.ps1: create the Linux user, or print the exact command for it.
- Write a generic walkthrough skill: go through a product as a first-time user of a given role.
- Try the `.env` deny rules in a live Claude Code session, PowerShell `Get-Content` included: they were checked only against the documented syntax.
- Watch how agents follow the shorter rules, and what the next new users trip on.

## Decisions
- 2026-12-21: **Three layers.** Core rulebook, expansions, homebrew; the D&D model.
  - Strict rules that come with variants (for example, advisor checkpoints) are expansions.
  - Only what is truly one person's is homebrew.
- 2026-12-21: **Sibling folders, not a merge clone or a submodule.** The playbook clone stays pristine and updates with `git pull`; the private config folder holds only the user's files.
  - Reason: a maintainer's auto-committing backup must never pull private files into public history, and new users need no git tricks.
  - Reviewed by two models from different vendors.
- 2026-12-21: **No pinned premium models in core.** Defaults must work on the cheapest Claude plan; stronger models are a user override.
- 2026-12-19: Fresh history, not a filtered copy of a private repo, so nothing personal can survive in old commits.
- 2026-12-19: A visibility check and a pre-push lock guard the private config. Under the sibling model they move into the config-backup expansion; the agent rules against making the config public stay in core.

## Superseded
- 2026-12-19 private copy by clone plus a `update.ps1` merge: replaced by sibling folders (step 3).
- 2026-12-19 "no auto-commit backup script is shipped": the backup becomes an expansion with guards (step 5).

## Open questions
- None at the moment.
