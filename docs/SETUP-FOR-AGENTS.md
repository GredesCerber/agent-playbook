# Setting a user up from agent-playbook (for the agent)

You are a coding agent (Claude Code or Codex). The user asked you to set them up from agent-playbook. Follow these steps in order. Talk to the user in their language. Ask before anything that writes into their home folder, and show what you will do first. Core setup creates no GitHub repository; never create one, and never put the user's config folder in a public place.

0. **Already have a private config repo?** If the user says they already have a private config repository (a reinstall or a new machine), do this instead of steps 4-7: check the tools (step 1), clone the playbook (step 3), then run `pwsh -File scripts/restore.ps1 -From <their repo URL> -DryRun`, show the user what it would do, and after their yes run it without `-DryRun`. It restores settings, agents, memory, expansions and the push lock, runs the installer and rewrites the old machine's paths. Tell the user what stays manual (sign-ins, Remote Control, `.env` files, connectors), then skip to step 8 (check).
1. **Check the tools:** `git --version`, `pwsh -v`, `node -v`, and which of Claude Code / Codex is installed.
2. **Ask at most five questions**, one message:
   - the language for answers;
   - a work folder for drafts and logs (suggest `C:\dev\work`);
   - a documents folder for finished non-code files (suggest one inside a folder synced to their cloud drive, if they have one);
   - whether they want a starter folder for new projects (suggest `C:\dev\new-project`) and a projects map;
   - where to clone the playbook (suggest `C:\dev\agent-playbook`) and where their private config folder goes (default: `agent-config` next to the clone).
3. **Clone the playbook:** `git clone https://github.com/GredesCerber/agent-playbook.git <folder>`. Do not edit the clone.
4. **Create the config folder:** in the clone, `pwsh -File scripts/init-config.ps1 [-ConfigDir <folder>]` (add `-DryRun` first if the user wants a preview). It creates `my/` there and writes the pointer `~/.agent-playbook/config.json`.
5. **Fill in `my/setup.md`** in the config folder with the answers (replace every `<FILL: ...>`; set the projects map to the full path of `my/projects.md` or `none`; set the config folder to its full path). Show the filled block to the user.
6. **Install:** `pwsh -File scripts/install.ps1 [-StarterDir <folder>] -DryRun`, show the user what it will copy, then run it without `-DryRun`. If files were skipped because they differ, ask before re-running with `-Force` (it keeps `.bak` copies).
7. **Settings:** show the settings the installer printed and offer to merge them into `~/.claude/settings.json`. Merge only after the user's "yes", keep every existing key, and make sure the file still parses. Where the user already has a different value for the same setting (for example `CLAUDE_CODE_SUBAGENT_MODEL`), keep theirs: list each such conflict and change it only if they ask. On a plan with tight limits, `haiku` there is a fair choice.
8. **Check:** ask the user to open a new chat and confirm the subagents (advisor, reader, scout).
9. **Offer the optional modules** from `docs/optional-modules.md` and the add-ons from `pwsh -File scripts/expansion.ps1 list` in one short list (what each gives, one line). Build or switch on only the ones the user picks, each with its own "yes". When you switch one on, tell the user it works almost out of the box and is meant to be tuned during real work: offer to adjust it (its README lists the knobs) whenever something in it gets in the way.
10. **Report:** where the playbook clone and the config folder are, what was installed, and what the user still has to do by hand (for example Remote Control per folder in the Claude app). Tell them the config folder is private; if they back it up to GitHub, the repository must be private. Log the setup as the first entry in `my/DEVLOG.md`. Later playbook updates: `pwsh -File scripts/update.ps1`.
