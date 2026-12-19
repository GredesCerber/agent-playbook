# Status

Updated: 2026-12-19, Claude

## Goal
First public version: a cleaned, installable copy of a working personal agent setup, for teammates and as a portfolio piece.

## In progress
- v0.1 prepared locally; waiting for the owner's review before the first push.

## Decisions
- 2026-12-19 - Fresh history, not a filtered copy of the private repo - nothing personal can survive in old commits.
- 2026-12-19 - Personal values live in one "Your setup" block in `instructions/shared/AGENTS.md`; no templating engine - four values do not justify a second mechanism.
- 2026-12-19 - Machine- and account-specific parts (projects map, dispatcher, cloud copy, config backup, weekly report) are optional modules in docs/optional-modules.md: described with a template or a ready brief, off by default. No auto-commit backup script is shipped (a hook that pushes every turn must be fitted to the machine). Domain-specific skills are left out.

## Next steps
1. Owner review, then push and make public.
2. Optional: a CI job that runs install.ps1 against a temp home on windows-latest (free in a public repository).
3. Optional: ship generic scripts for the weekly report and the config backup (dry-run by default), if briefs prove not enough.

## Open questions
- None.
