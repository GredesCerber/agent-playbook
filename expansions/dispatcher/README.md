# Expansion: dispatcher

**Gives you:** one chat you talk to about everything: it finds the project a request belongs to, sends the brief to that project's chat, checks the result and reports back. Price: about 300 words, in that one chat only; the start of every chat and every subagent call wait about a second for a small check.

**Who needs this:** you run several projects in separate chats and are tired of looking for the right one, or your main chat keeps doing the projects' work itself.

**Check first:** does the user keep a chat per project and is Claude Code able to message them (the desktop app can)? With one or two projects this is not needed.

This is not how the playbook works by default, and no other chat changes. You choose the one chat that becomes the dispatcher.

**Adds:** `settings.json`, two hooks for Claude Code: one gives that chat its role (`role.md`) again after a restart or a compaction, the other stops subagents that do work there. Reading and advice stay allowed (`scout`, `reader`, `Explore`, `advisor`). No rules are added to other chats.

**Switch on:**
1. `pwsh -File scripts/expansion.ps1 enable dispatcher`. Best together with [many-chats](../many-chats/README.md): it tells the projects' chats how to take a request that another chat passes on.
2. Open the chat that should be the dispatcher and say: "Become the dispatcher: run `pwsh -File <playbook clone>/expansions/dispatcher/dispatcher.ps1 -On`". Off: the same with `-Off`. `-Status` says what the chat is.

**Need something done right there?** Say "do it here". That covers one task.

**What it cannot do:**
- The hook sees subagents, not work the chat does by hand. That part rests on the role text alone.
- `Do it here: "..."` is checked against your latest messages, so the chat cannot make the words up, but it can misread what you meant. They must be at least 8 characters long.
- After `/clear`, and in a fork, the chat has a new number and is an ordinary chat again: switch it on once more.
- Codex and Antigravity: paste `role.md` as the first message. There is no hook.
