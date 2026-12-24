## Fast check

- A project with tests keeps `scripts/check.ps1`: format, lint, types and fast tests, under 2 minutes, exit code 0 on pass.
- In Claude Code, a Stop hook runs it when the code has changed and sends a failure back to the agent. Elsewhere (Codex), run it yourself before reporting done.
- The hook runs only in projects listed in `fast-check-allow.txt` of the config folder. It runs their code without asking, so adding a project there needs the user's "yes".
- The full CI script still runs before a push.
- Never edit `check.ps1`, tests the user approved, hooks or settings just to make a check pass. Fix the code, or say why the check is wrong.
