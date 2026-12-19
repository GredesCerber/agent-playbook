# Starter folder for new projects

This folder is not a project. It exists so that a chat can be opened for a project that has no folder yet, including remotely (from a phone, a dispatcher chat or claude.ai): the Claude app's Remote Control can start new sessions only in a folder it already knows, and this is that folder.

Deployed from `starter/` in agent-playbook by `scripts/deploy-instructions.ps1`; edit it there, not here. Keep this folder empty apart from `AGENTS.md` and `CLAUDE.md`: never put project files, drafts or scratch output here.

## What a chat started here does

1. **Understand the project from the request:** its name, what it is (code, a document, something else), and who it is for. If the place or the kind is unclear, ask one short question; do not guess.
2. **Check it does not exist yet:** if a projects map is set in the global instructions ("Your setup"), read it. If the project is already there, do not create a second copy: move to its folder (step 6) and continue there.
3. **Pick the place** (the "Three places for files" rule in the global instructions):
   - code with its own repository: next to your other repositories;
   - a finished document that is not code: the documents folder;
   - a one-off task that is not a project: no new project; work in `<work folder>\misc\<date>-<topic>\` and put the finished files in the documents folder.
4. **Create the folder** and, for code, run `git init`. Creating a GitHub repository needs the user's "yes" (and is private unless they say otherwise).
5. **Make the hand-over files:** `AGENTS.md` and `docs/STATUS.md` from the `project-handoff` skill, and `CLAUDE.md` containing `@AGENTS.md`. If a projects map is set, add the project's row in the same step.
6. **Move this chat into the project:** call `change_directory` with the new folder (the user approves it), then rename the chat to the project's name. From then on this chat is the project's chat; carry on with the user's request there.
7. **Plan before code:** before writing any project code, add a `## Plan` section to `docs/STATUS.md`: the goal in one line; what the first version includes and what it leaves out; the architecture and why it fits this project (choose it here, there is no fixed default); 3-7 steps; risks and open questions. Give it to the `advisor` for review, fix what it finds, show the plan to the user and start only after their "yes". Small one-off tasks skip this step.
8. **Tell the user the one manual step left**, if they use Remote Control: so that more chats can be opened in this project later, in the Claude app open the new folder and set its Remote Control menu to "Continue and start new sessions".

If `change_directory` is not available (for example the chat was started from a terminal), finish steps 1-5, give the user the folder path and stop: the project's work starts in a chat opened in that folder.
