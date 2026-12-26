---
name: project-handoff
description: Set up or update a project's AGENTS.md and docs/STATUS.md so any agent (Claude Code or Codex) can continue the work without the old chat. Use when starting substantive work in a project that lacks them, when a CLAUDE.md should become AGENTS.md, before ending a working session, or when the user says "handoff", "hand over", "continue in Codex/Claude", "update the status", or in Russian "передай дела", "продолжи в Codex/Claude", "обнови статус" (or equivalent phrases in their language).
---

# Project handoff

Two files per project, both in the repository:
- `AGENTS.md` (root): stable rules - what the project is, how to run and test, conventions, layout, project approval rules. Short.
- `docs/STATUS.md`: the moving state - goal, work in progress, decisions, next steps, open questions.

## Set up (files missing)

1. Read what exists: README, package files, CI config, any `CLAUDE.md`, recent `git log`.
2. Create `AGENTS.md` from `templates/AGENTS.md` (put the real work folder from "Your setup" where it says `<work folder>`): fill only what you can verify; leave a section out rather than guess.
3. If a `CLAUDE.md` exists: move its project rules into `AGENTS.md`; replace `CLAUDE.md` with `@AGENTS.md` and keep only Claude-only lines below it.
4. Create `docs/STATUS.md` from `templates/STATUS.md` with today's date.
5. Say in one line what you created. Commit them with the project's own commit conventions if the project commits that kind of change; otherwise leave them for the user.

## Update (end of a session or handoff)

Rewrite `docs/STATUS.md` so it is true now (do not append a diary):
- Updated: date and agent (Claude / Codex).
- Goal, In progress (branch, PR as links, who), Done since last update (short), Decisions (date - decision - why), Next steps (ordered), Open questions, Gotchas.
- Defects noticed on the way stay under Next steps or Open questions until they are fixed or the user dismisses them.
- Move durable rules you discovered into `AGENTS.md` instead.
- While the work has an open pull request, put the status update into it, worded so that it is true after the merge. No separate pull request only for the status.
- Never write secrets, tokens, `.env` values or private chat content.

## Start of work

Read `AGENTS.md` and `docs/STATUS.md` first; if `STATUS.md` is older than the latest commits, check `git log` since its date before trusting it.
