# agent-playbook

A public, generic setup for practically any coding agent (Claude Code, Codex, Antigravity, a local model, or any other that reads a rules file): shared rules, subagent roles, a hand-over format and install scripts. Users keep the clone pristine and create a separate PRIVATE config folder next to it (scripts/init-config.ps1); their personal files live in `my/` there. See README.md.

## Run and test
- No build. The scripts are PowerShell 7 (`pwsh`); the status line expansion needs Node.js.
- Test the whole flow (init-config, install, update) against throwaway folders, never your real home: `pwsh -File tests/install-flow.ps1`. CI (`.github/workflows/check.yml`) does the same on windows-latest.
- JSON in `examples/` must parse.

## Layout
- `instructions/` - sources of the global instructions (shared + per agent).
- `agents/` - subagent definitions; `skills/` - skills; `starter/` - starter-folder instructions.
- `scripts/` - install, update, deploy; `expansions/` - optional add-ons, one folder each; `examples/` - settings to merge.

## Which layer a rule goes to
- **Core** (`instructions/`, `agents/`, `skills/`, `starter/`): right for everyone, on the cheapest plan and any supported computer. `instructions/` is loaded in every chat, so keep it short.
- **Expansion** (`expansions/<name>/`): useful to some people, or a stricter variant, or needs a tool or a certain computer. Off until switched on.
- **Homebrew** (`my/` in the user's private config folder, never here; an add-on of one's own in `my/expansions/`): one person's paths, projects, words, numbers and tastes.

When unsure, start lower: homebrew first, an expansion once others need it, core only when leaving it out would hurt everyone.

## No agent is the main one
- What the playbook gives is written and stored once, in a form that belongs to no agent: the rules in `instructions/shared/AGENTS.md`, the commands that need a yes in `instructions/shared/commands.txt`. Each agent has a thin adapter: its part in `instructions/`, its roles in `agents/`, its hooks file in an expansion.
- Never make one agent read the settings of another as the source, and never describe a feature as "like in Claude Code" or "also in Codex".
- A new expansion gets its group in `scripts/map.ps1` (`$kindOf`) and works in Antigravity, Claude Code and Codex. If the thing it sets up exists in one agent only, it says so and stands in that table of the README.
- A new agent is a row in `scripts/lib/agents.ps1` and its adapter; nothing in the shared part changes. One without an adapter is named in the user's `my/setup.md` and gets the shared rules.

## Conventions
- English everywhere except `README.ru.md` and `docs/REFERENCE.ru.md`, which mirror the English ones, and the pictures `docs/images/*.ru.*`: change both languages together.
- The README stays short (one front page): what it gives, the install phrase, one line per expansion, the limits. Everything else goes to `docs/REFERENCE.md`; a new expansion gets a line in the README table and its description there. The README opens with a recording of real answers (`docs/images/relay*.webp`) and an example of the setup map (`docs/images/setup-map*.svg`, output of `scripts/map.ps1` for a made-up home): when either no longer tells the truth, record or draw it anew.
- `my/` must never exist in this repository (CI fails if it does); personal values go only into users' private config folders. Templates for `my/` live in `examples/`.
- Keep updates safe for users: do not rename agents, skills or starter files that users may override by name in `my/`; add new personal knobs as templates for `my/`, never as edits users must make in the clone.
- Public repository: no personal data, no local paths, no account ids (MCP connector UUIDs), no names of private projects or people. Before every push, grep the tree for `C:\Users`, the owner's local username, Cyrillic outside `*.ru.md` and `*.ru.svg`, UUIDs and hostnames.
- Settings of the agents are written only through `scripts/lib/settings.ps1` (used by `expansion.ps1`), which records what it wrote. Never add another writer.
- Commits: short imperative English subject.

## Approval in this project
- Pushing, releases and changing the repository's visibility need the owner's explicit "yes".

## More
- Current state and next steps: `docs/STATUS.md`.
