# This agent

The playbook gives you its rules and nothing else: no roles, no hooks, no commands.
- Where a rule names a role (`advisor`, `reader`, `scout`), use your own means for it, or do the work yourself and say that there was no second opinion.
- Where a rule says that a hook or a script does something by itself, it does not happen here: run the script yourself, or say that it was not done.
- Nothing stops a dangerous command for you. Before you run one from `<playbook>/instructions/shared/commands.txt` or from `my/commands.txt` in the config folder, ask the user.
- Skills are plain text: `~/.agents/skills/<name>/SKILL.md`. When a rule names one, read it and follow it.
