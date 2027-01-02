# Expansion: guard

**Gives you:** before a dangerous command, such as a force-push, a merge, a production deploy or a clean-up git cannot undo, the agent stops and asks you. One list for all your agents, and you can add your own commands. Price: under a second before every command (in Antigravity about a tenth).

**Who needs this:** you use Antigravity or Codex. In Claude Code its own settings stop the same commands: `scripts/expansion.ps1 enable core`.

**Check first:** are Codex or Antigravity on this computer (`~/.codex`, `~/.gemini`), and is Node.js?

**What it does with a command:**

- **On your list under `ask`:** it is stopped, and the agent is told to ask you. While it answers your next message, exactly the same command passes once; later it is stopped again.
- **Under `deny`:** it is stopped every time.

**The list** is made of two files that belong to no agent:
- `instructions/shared/commands.txt` in the playbook. Do not edit it: updates bring new lines.
- `my/commands.txt` in your config folder, yours (make it when you need it). One command a line, `*` stands for anything:

```text
# ask me first
terraform apply*
# never run this
deny format *
# do not ask about this line of the playbook's list
off npm publish*
```

Antigravity and Codex read both before every command. Claude Code gets your lines with the next `scripts/install.ps1`, when `core` is on; a question it already has is never taken away by itself, so for `off`, or after you delete or soften a line, take the old rule out of `~/.claude/settings.json` too. If you have rules for commands there, `guard` keeps to them as well. The other way round, a question you deleted there is still asked in Antigravity and Codex: `off` takes it out.

Write your line as you type the command (`deny ./deploy.sh*`, `psql *DROP TABLE*`). A line without a `*` at the end is exactly that command. Try one: `node expansions/guard/guard.mjs test "git push origin main --force"`.

**What it cannot do:**
- **Your next message is not checked for a "yes".** A hook cannot ask you in either agent (their own "ask" answer lets the command through), so the command is held until you have written something. That gives you the chance to say no; the agent still has to understand your answer. In Antigravity a message with exactly the same words as the one before does not count.
- It is a guard against the mistakes of an eager agent, not a wall. It sees the command line, also inside `pwsh -Command "..."` and `bash -c "..."`, but not what a script file does, nor an encoded command. Reading a file with the agent's own file tool is not a command either.
- It looks only at commands. What a connected service (MCP) does is not checked.
- If Node.js is missing or the hook takes too long, both agents let the command through.

**Adds:** `codex-hooks.json` to `~/.codex/hooks.json` and `antigravity-hooks.json` to `~/.gemini/config/hooks.json`. Nothing for Claude Code, no rules. Entries go in beside the ones you have. If one of this expansion is there already and differs, `enable` stops; with `-Force` it is replaced and your old file is kept as `<name>.before-playbook-<date>`.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable guard`. **Then trust it in Codex:** open Codex, type `/hooks`, look at the new hooks and trust them. Until then Codex skips them without a word, and again after a change of their entry.

**Does it run?** `node expansions/guard/guard.mjs status` says when it last ran in each agent.

**Switch off:** `pwsh -File scripts/expansion.ps1 disable guard`. For a moment: an empty file `~/.agent-playbook/guard/off`.
