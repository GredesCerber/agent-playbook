# Status

Updated: 2026-12-20, Codex

## Goal
First public version: a cleaned, installable copy of a working personal agent setup, for teammates and as a portfolio piece.

## In progress
- 2026-12-20 - Documented Codex role installation and default executor behavior. English-only examples outside the Russian README.
- v0.1 published 2026-12-19 (public); CI check green on windows-latest.

## Decisions
- 2026-12-19 - Fresh history, not a filtered copy of the private repo - nothing personal can survive in old commits.
- 2026-12-19 - Each user makes a PRIVATE copy (`<user>/agent-config`) by cloning and pushing (shared history, so `scripts/update.ps1` merges playbook updates); a GitHub template was rejected (unrelated history). Personal files live in `my/` (setup.md replaces the MY_SETUP marker, rules.md is appended), which the playbook never ships, so updates do not conflict.
- 2026-12-19 - Three locks keep the private copy private: visibility check before `my/` is added, a pre-push hook (origin only, PRIVATE only, fail closed), and agent rules plus settings denying `gh repo edit --visibility`.
- 2026-12-19 - Machine- and account-specific parts (projects map, dispatcher, cloud copy, config backup, weekly report) are optional modules in docs/optional-modules.md: described with a template or a ready brief, off by default. No auto-commit backup script is shipped (a hook that pushes every turn must be fitted to the machine). Domain-specific skills are left out.

## Next steps
1. Optional: ship generic scripts for the weekly report and the config backup (dry-run by default), if briefs prove not enough.

## Open questions
- None.
