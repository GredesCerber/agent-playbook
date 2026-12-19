# agent-playbook

A public, shareable setup for Claude Code and Codex: shared rules, subagent roles, a hand-over format and install scripts. See README.md for what it is and how to install it.

## Run and test
- No build. The scripts are PowerShell 7 (`pwsh`); the status line needs Node.js.
- Test the scripts against a throwaway home folder, never your real one:
  `pwsh -File scripts/install.ps1 -TargetHome <temp folder> -StarterDir <temp folder>\starter` (needs the "Your setup" block filled, so fill a temporary copy and restore it).
- JSON in `examples/` must parse.

## Layout
- `instructions/` - sources of the global instructions (shared + per agent).
- `agents/` - subagent definitions; `skills/` - skills; `starter/` - starter-folder instructions.
- `scripts/` - install, deploy, cleanup; `statusline/`; `examples/` - settings to merge.

## Conventions
- English everywhere except `README.ru.md`, which mirrors `README.md`: change both together.
- Public repository: no personal data, no local paths, no account ids (MCP connector UUIDs), no names of private projects or people. Before every push, grep the tree for `C:\Users`, the owner's local username, Cyrillic outside `README.ru.md`, UUIDs and hostnames.
- Commits: short imperative English subject.

## Approval in this project
- Pushing, releases and changing the repository's visibility need the owner's explicit "yes".

## More
- Current state and next steps: `docs/STATUS.md`.
