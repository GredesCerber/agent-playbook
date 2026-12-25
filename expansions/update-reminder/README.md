# Expansion: update reminder

**Gives you:** when a newer playbook is out, or a skill you copied from GitHub or a plugin has changed there, the agent tells you in one line and offers to show what is new. Price: one short check a week in the background, no chat waits for it.

**Who needs this:** you use Claude Code and do not want to look for updates of the playbook, skills and plugins yourself.

**Check first:** does `git fetch` work in the playbook clone? Without a connection to GitHub it stays silent. Which skills in `~/.claude/skills` were copied from GitHub? They need the list below.

Without it nothing tells you about a new version: `scripts/update.ps1` has to be run by hand.

**Never updates by itself.** Hooks run straight from the playbook clone, so an update brings code that runs on your computer. You see the difference first and say yes. The check is a `git fetch`: it downloads the new commits and leaves the files in use as they are.

## Copied skills

A skill copied from someone's repository stays as it was on the day you copied it. To hear about changes, list it in `my/skill-sources.json` of your config folder. Your agent can write the list: "find which of my skills were copied from GitHub and put them into my/skill-sources.json".

```json
[
  {
    "name": "example",
    "repo": "https://github.com/someone/skills",
    "path": "skills/example/SKILL.md",
    "commit": "the full 40-character commit you copied from",
    "copy": "skills/example/SKILL.md"
  }
]
```

- `path` is the file or folder in their repository, `copy` is your copy: from the config folder on, or `~/.claude/skills/...` or `~/.agents/skills/...`. Only that file or folder is compared: other changes in the repository are not reported. A mistake in the list is reported too.
- `pwsh -File expansions/update-reminder/sources.ps1` shows the difference and changes nothing.
- `-Apply <name> -To <commit>`, as the look prints it, takes a new version of a single file. It stops if you changed your copy or if GitHub has moved since the look. A copied folder is updated by hand.
- `-Skip <name> -To <commit>`: no reminder until the original changes again.

A skill is an instruction to your agent, so a change by someone else changes how your chats behave. Read the difference before you say yes.

## Plugins

Nothing to list: Claude Code's own records are read. A changed plugin is mentioned at most once in 30 days, because some change every day. The look shows the changed files and the commands to update; the script never runs them. Not checked: plugins switched off or installed for one project only, a marketplace pinned to one commit (the playbook's `ecc` expansion does that), one that updates itself, and anything not on github.com.

**Works in Claude Code only.** In Codex or Antigravity ask from time to time: "check agent-playbook for updates with scripts/update.ps1, explain what would change and ask me".

**Good to know:**
- The agent says it at the end of an answer, usually the first or second one in a new chat. If you do not update, it comes up again in a week (plugins in a month). When the playbook and a skill both changed, the skill is named at the next start.
- If the check falls into an automatic run that nobody reads (`claude -p`), that week's reminder is lost.
- A clone with commits of its own gets no reminder.

**Adds:** `settings.json`, an async `SessionStart` hook running `update-reminder.ps1`. The times of the last checks are in `~/.agent-playbook/`: `update-checked`, `sources-checked` and `plugins-told`. Delete them to check again at the next start.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable update-reminder` (off: `disable`).
