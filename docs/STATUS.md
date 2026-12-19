# Status

Updated: 2026-12-19, Claude

## Goal
First public version: a cleaned, installable copy of a working personal agent setup, for teammates and as a portfolio piece.

## In progress
- v0.1 prepared locally; waiting for the owner's review before the first push.

## Decisions
- 2026-12-19 - Fresh history, not a filtered copy of the private repo - nothing personal can survive in old commits.
- 2026-12-19 - Personal values live in one "Your setup" block in `instructions/shared/AGENTS.md`; no templating engine - four values do not justify a second mechanism.
- 2026-12-19 - Left out of v0.1: config backup with auto-commit on every turn (risky for newcomers), the weekly cleanup report, domain-specific skills.

## Next steps
1. Owner review, then push and make public.
2. Optional: a CI job that runs install.ps1 against a temp home on windows-latest (free in a public repository).
3. Optional: a generic weekly cleanup report and a backup script with a dry-run default.

## Open questions
- None.
