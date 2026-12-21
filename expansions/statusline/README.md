# Expansion: status line

A status line for Claude Code. It shows the model, context %, the 5-hour and 7-day limits, the folder and the git branch, coloured by usage.

**Needs:** Node.js on PATH.

**Adds:** `settings.json`, which sets Claude Code's `statusLine` to run `statusline.js` from this folder. `<EXPANSION>` stands for this folder's full path, with forward slashes. Because the command points into your playbook clone, `git pull` updates the status line too.

**Switch on by hand** (until `scripts/expansion.ps1` ships): copy the `statusLine` key from `settings.json` into `~/.claude/settings.json` and replace `<EXPANSION>` with this folder's path.
