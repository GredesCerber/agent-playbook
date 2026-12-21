# Expansion: status line

A status line for Claude Code. It shows the model, context %, the 5-hour and 7-day limits, the folder and the git branch, coloured by usage, and a red "backup failed" when the config-backup expansion's last run failed (it reads the config folder from `~/.agent-playbook/config.json`).

**Needs:** Node.js on PATH.

**Adds:** `settings.json`, which sets Claude Code's `statusLine` to run `statusline.js` from this folder. `<EXPANSION>` stands for this folder's full path, with forward slashes. Because the command points into your playbook clone, `git pull` updates the status line too.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable statusline` (off: `disable`). If your settings already have a different status line, it stops; `-Force` replaces it and keeps a `.bak`.
