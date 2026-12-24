# Expansion: status line

**Gives you:** one line under the terminal chat shows how full the chat is and how much of your limit is left, so it does not end by surprise. Price: nothing, it needs Node.js.

**Who needs this:** you use Claude Code and want the model, context and plan limits in view while you work.

**Check first:** does the user work in the terminal? It is a line of the terminal version of Claude Code.

A status line for Claude Code. It shows the model, context %, the 5-hour and 7-day limits, the folder and, in a git worktree session, the branch, coloured by usage, and a red "backup failed" when the config-backup expansion's last run failed or could not start (it reads the config folder from `~/.agent-playbook/config.json`).

**Needs:** Node.js on PATH.

**Adds:** `settings.json`, which sets Claude Code's `statusLine` to run `statusline.js` from this folder. `<EXPANSION>` stands for this folder's full path, with forward slashes. Because the command points into your playbook clone, `git pull` updates the status line too.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable statusline` (off: `disable`). If your settings already have a different status line, it stops; `-Force` replaces it and keeps your earlier settings file as `settings.json.before-playbook-<date>`.
