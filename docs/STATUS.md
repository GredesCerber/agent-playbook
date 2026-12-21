# Status

Updated: 2026-12-21, Claude Code

## Goal
The playbook is a **core rulebook** that anyone can start from, plus **expansions** that can be switched on one at a time. Everything personal is the user's own **homebrew**, kept in a separate private config. The playbook is the source of truth: a user's private config is built on it and never the other way round. Target users are solo developers and students on Windows (Claude Pro or Max, maybe ChatGPT). macOS, Linux and teams are not blocked, but not built yet.

## Done (merged into main 2026-12-21)
The three-layer work from branch `three-layers`:
- core without premium-model assumptions: roles are model tiers, the advisor defaults to `opus`, Codex roles inherit the session model, and the advisor rule in core is soft;
- the user's config is a sibling folder found through a pointer, with `my/` rules and whole-file overrides, and the playbook commit recorded on deploy;
- `scripts/expansion.ps1` switches expansions on and off: statusline, cleanup-mcp, advisor-checkpoints, fast-check, wsl-ci, weekly-report, backup, ecc;
- a cold start by a new user on Claude Pro passed. Its findings were fixed: SETUP keeps a settings value the user already has, and ECC became an expansion.

## Next
- Watch the next new users' setups; fix what they trip on.
## Decisions
- 2026-12-21: **Three layers.** Core rulebook, expansions, homebrew; the D&D model.
  - Strict rules that come with variants (for example, advisor checkpoints) are expansions.
  - Only what is truly one person's is homebrew.
- 2026-12-21: **Sibling folders, not a merge clone or a submodule.** The playbook clone stays pristine and updates with `git pull`; the private config folder holds only the user's files.
  - Reason: a maintainer's auto-committing backup must never pull private files into public history, and new users need no git tricks.
  - Reviewed by two models from different vendors.
- 2026-12-21: **No pinned premium models in core.** Defaults must work on the cheapest Claude plan; stronger models are a user override.
- 2026-12-19: Fresh history, not a filtered copy of a private repo, so nothing personal can survive in old commits.
- 2026-12-19: A visibility check and a pre-push lock guard the private config. Under the sibling model they move into the config-backup expansion; the agent rules against making the config public stay in core.

## Superseded
- 2026-12-19 private copy by clone plus a `update.ps1` merge: replaced by sibling folders (step 3).
- 2026-12-19 "no auto-commit backup script is shipped": the backup becomes an expansion with guards (step 5).

## Open questions
- Codex hook merging for expansions: the format is not verified yet.
