## Fast check

- A project with tests keeps `scripts/check.ps1`: format, lint, types and fast tests, under 2 minutes, exit code 0 on pass.
- A Stop hook runs it when the code has changed and sends a failure back to the agent. Nothing came from the hook after a change (Codex skips it until the user has trusted it): run the check yourself before reporting done.
- The hook runs only in projects listed in `fast-check-allow.txt` of the config folder. It runs their code without asking, so adding a project there needs the user's "yes".
- If the hook says the check is too slow, it stays off in that project for a while: run the check yourself in the background before you report done.
- It is not the full test suite: that one runs in the project's CI.
- Never edit `check.ps1`, tests the user approved, hooks or settings just to make a check pass. Fix the code, or say why the check is wrong.
