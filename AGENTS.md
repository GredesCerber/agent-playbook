# agent-playbook

A public, generic setup for Claude Code and Codex: shared rules, subagent roles, a hand-over format and install scripts. Users turn a clone into their own PRIVATE `agent-config` (scripts/new-config-repo.ps1); their personal files live in `my/` there. See README.md.

## Run and test
- No build. The scripts are PowerShell 7 (`pwsh`); the status line expansion needs Node.js.
- Test the scripts against a throwaway home folder, never your real one:
  `pwsh -File scripts/install.ps1 -TargetHome <temp home> -MyDir <temp my> -StarterDir <temp home>\starter`, with `<temp my>\setup.md` made from `examples/my-setup.template.md` with the FILL values replaced. CI (`.github/workflows/check.yml`) does the same on windows-latest.
- JSON in `examples/` must parse.

## Layout
- `instructions/` - sources of the global instructions (shared + per agent).
- `agents/` - subagent definitions; `skills/` - skills; `starter/` - starter-folder instructions.
- `scripts/` - install, update, deploy; `expansions/` - optional add-ons, one folder each; `examples/` - settings to merge.

## Conventions
- English everywhere except `README.ru.md`, which mirrors `README.md`: change both together.
- `my/` must never exist in this repository (CI fails if it does); personal values go only into users' private copies. Templates for `my/` live in `examples/`.
- Keep playbook updates merge-friendly: do not move or rename files users are told to edit; add new personal knobs as templates for `my/`, not as edits users must make in `instructions/`.
- Public repository: no personal data, no local paths, no account ids (MCP connector UUIDs), no names of private projects or people. Before every push, grep the tree for `C:\Users`, the owner's local username, Cyrillic outside `README.ru.md`, UUIDs and hostnames.
- Commits: short imperative English subject.

## Approval in this project
- Pushing, releases and changing the repository's visibility need the owner's explicit "yes".

## More
- Current state and next steps: `docs/STATUS.md`.
