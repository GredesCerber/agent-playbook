# Expansion: update reminder

**Gives you:** when a newer playbook is out, with fixes for example, the agent tells you in one line and offers to show what is new. Price: one short check a week in the background, no chat waits for it.

**Who needs this:** you use Claude Code and do not want to look for playbook updates yourself.

**Check first:** does `git fetch` work in the playbook clone? Without a connection to GitHub it stays silent.

Without it nothing tells you about a new version: `scripts/update.ps1` has to be run by hand.

**Never updates by itself.** Hooks run straight from the playbook clone, so an update brings code that runs on your computer. You see the difference first and say yes. The check is a `git fetch`: it downloads the new commits and leaves the files in use as they are.

**Works in Claude Code only.** In Codex or Antigravity ask from time to time: "check agent-playbook for updates with scripts/update.ps1, explain what would change and ask me".

**Good to know:**
- The agent says it at the end of an answer, usually the first or second one in a new chat. If you do not update, it comes up again in a week.
- If the check falls into an automatic run that nobody reads (`claude -p`), that week's reminder is lost.
- A clone with commits of its own gets no reminder.

**Adds:** `settings.json`, an async `SessionStart` hook running `update-reminder.ps1`. The time of the last check is in `~/.agent-playbook/update-checked`; delete that file to check again at the next start.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable update-reminder` (off: `disable`).
