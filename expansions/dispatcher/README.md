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

**The dispatcher is in the cloud** (a claude.ai chat, a phone)? The hooks do not reach it, and its agents know nothing of your rules by themselves. Two agents may then fix the same thing at the same time. Write an agreement into a file both sides can read (your private config repository, or a [read-only copy](../../docs/optional-modules.md#read-only-copy-of-the-rules-in-the-cloud) that also holds the files of point 5):
1. **One owner:** each repository is changed only by its project's chat, unless you tell another one "do it here" for one task. The dispatcher and its agents send an issue or a message, not a pull request of their own. In a public repository an issue holds nothing private.
2. **Look first:** before starting, both sides check the open pull requests, branches and issues.
3. **Answers:** try once whether a message gets through in both directions. Often the project's chat cannot answer the cloud: then say where the answer is read.
4. **Your "yes"** is given in the chat that does the work and is not passed on.
5. **What a cloud agent reads before work,** in this order: `instructions/shared/AGENTS.md` of the playbook, with your `my/setup.md` in the place of its MY_SETUP marker, and `instructions/claude/CLAUDE.part.md`; `rules.md` and `rules.claude.md` of each expansion named in your `expansions.txt`, where they exist; your `my/rules.md` and `my/rules.claude.md`, which win over the playbook's rules (over approval and confidentiality only a rule that names the one it changes); then the project's own `AGENTS.md` and `docs/STATUS.md`. Hooks, local programs and paths on your computer do not work there, and nothing from the private config goes into a public place.

**What it cannot do:**
- The hook sees subagents, not work the chat does by hand. That part rests on the role text alone.
- `Do it here: "..."` is checked against your latest messages, so the chat cannot make the words up, but it can misread what you meant. They must be at least 8 characters long.
- After `/clear`, and in a fork, the chat has a new number and is an ordinary chat again: switch it on once more.
- Codex and Antigravity: paste `role.md` as the first message. There is no hook.
