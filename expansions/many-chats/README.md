# Expansion: many chats

**Gives you:** chats of different projects do not get in each other's way: work goes to the chat that owns the project, and cloud sessions are started and checked by that chat. Price: about 330 more words of rules in every chat.

**Who needs this:** you keep several chats open at once, use cloud sessions, or pass work from one chat to another.

**Check first:** does the user work in several projects in parallel, or in one chat at a time? With one chat the core rule "Other projects" is enough.

The core only says: before changing another project, name it and get a yes. This add-on says who does the work then, how chats hand it over, and how to deal with cloud sessions. Until 2026-12-24 these rules were part of the core.

**Adds:** `rules.md` for all agents and `rules.claude.md` for Claude Code only.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable many-chats`, then `pwsh -File scripts/deploy-instructions.ps1` (off: `disable`, then deploy again).
