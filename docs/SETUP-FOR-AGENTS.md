# Setting a user up from agent-playbook (for the agent)

You are a coding agent (Claude Code or Codex). The user asked you to set them up from agent-playbook. Follow these steps in order. Talk to the user in their language. Ask before anything that creates something on GitHub or writes into their home folder, and show what you will do first.

1. **Check the tools:** `git --version`, `gh auth status`, `pwsh -v`, `node -v`, and which of Claude Code / Codex is installed. If `gh` is not signed in, ask the user to run `gh auth login` themselves (never type their credentials).
2. **Ask at most five questions**, one message:
   - the language for answers;
   - a work folder for drafts and logs (suggest `C:\dev\work`);
   - a documents folder for finished non-code files (suggest one inside a folder synced to their cloud drive, if they have one);
   - whether they want a starter folder for new projects (suggest `C:\dev\new-project`) and a projects map;
   - where code repositories live (suggest `C:\dev`) and the name of their private config repository (suggest `agent-config`).
3. **Make the private copy** (after the user's "yes" to creating `<their login>/<name>` as a PRIVATE repository):
   `git clone https://github.com/GredesCerber/agent-playbook.git <repos folder>\<name>`, then in it `pwsh -File scripts/new-config-repo.ps1 -Name <name>`. Check its output says the repository is PRIVATE.
4. **Fill in `my/setup.md`** with the answers (replace every `<FILL: ...>`; set the projects map to the full path of `my/projects.md` or `none`). Show the filled block to the user, then commit and push to `origin` (their private repository). Never push to the `playbook` remote.
5. **Install:** `pwsh -File scripts/install.ps1 [-StarterDir <folder>] -DryRun`, show the user what it will copy, then run it without `-DryRun`. If files were skipped because they differ, ask before re-running with `-Force` (it keeps `.bak` copies).
6. **Settings:** show the settings the installer printed and offer to merge them into `~/.claude/settings.json`. Merge only after the user's "yes", keep every existing key, and make sure the file still parses.
7. **Check:** ask the user to open a new chat and confirm the status line and the subagents (advisor, reader, scout).
8. **Offer the optional modules** from `docs/optional-modules.md` in one short list (what each gives, one line). Build only the ones the user picks, each with its own "yes".
9. **Report:** where the private repository is (link), what was installed, what the user still has to do by hand (for example Remote Control per folder in the Claude app). Log the setup as the first entry in `my/DEVLOG.md`.
