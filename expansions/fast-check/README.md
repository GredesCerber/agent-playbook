# Expansion: fast check on Stop

**Gives you:** when the agent says "done" but the quick tests fail, it is sent back to fix them, without you (up to 3 times, then it tells you). Price: up to 2 minutes at the end of a turn that changed code; each project needs a small check script, which the agent writes.

**Who needs this:** your projects have tests and you want the agent to run them before it says it is done.

**Check first:** do the user's projects have tests, and is there a `scripts/check.ps1`? Without that file nothing runs.

When Claude Code, Codex or Antigravity is about to end a turn, this runs the project's own `scripts/check.ps1`: format, lint, types and fast tests, under 2 minutes. If the check fails, the output goes back to the agent, and the agent fixes the code before it stops. You get a turn that ends green, not a "done" you have to verify yourself.

**Needs:** PowerShell 7.5 or later (for Antigravity also Node.js), and a `scripts/check.ps1` in each project you want checked. The script must exit 0 on pass. Ask your agent to write one for a project.

**Safe by default:**
- **Opt-in twice.** The check runs only in projects that have `scripts/check.ps1` and that are on your allow-list. A cloned foreign repository never gets its script run. The allow-list is `fast-check-allow.txt` in your config folder (one project folder per line). A row in the projects map does not count: agents write that file. A project that is only in the map gets one message about it.
- **Not on other people's code.** A branch with commits that are neither on `origin` nor made on this computer, such as a pull request from a fork, is skipped with a message: the check would run that code with your rights. Read it first, then run the check yourself. It guards against accidents and is not a sandbox: it cannot see a patch applied to your files, a squash merge you committed, or a forged author e-mail on a commit you rebased. If your main remote is not called `origin`, or you pull from `upstream` in a fork, new commits are skipped until they are on `origin`.
- **Cheap.** The verdict is cached per code state, so a chat-only turn costs a few git calls and the same code is never checked twice.
- **Never stuck.** It gives up after 3 failed attempts in a row. A check that runs over 2 minutes is stopped and left alone for an hour, the next time for a day (or until you change `check.ps1`); the agent is told once per chat that nothing was checked. Two chats in one folder never run the check at the same time.
- **Kill switch:** create `~/.claude/stop-check.off`.

**Adds:**
- a synchronous `Stop` hook running `stop-check.ps1` from this folder: `settings.json` for Claude Code, `codex-hooks.json` and `antigravity-hooks.json` for the other two when they are on this computer. **Codex skips a new hook until you have trusted it:** open Codex, type `/hooks`. Entries go in beside the ones you have. If one of this expansion is there already and differs, `enable` stops; with `-Force` it is replaced and your old file is kept as `<name>.before-playbook-<date>`.
- `rules.md`, the "Fast check" rule for all agents.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable fast-check`, then `pwsh -File scripts/deploy-instructions.ps1`. After that, add your projects to `fast-check-allow.txt`.

**Recommended:** also add `"Edit(**/scripts/check.ps1)"` to `permissions.ask` in `~/.claude/settings.json`, so that a change to a check needs your yes.
