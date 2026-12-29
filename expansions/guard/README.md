# Expansion: guard

**Gives you:** Codex and Antigravity stop before a dangerous command, such as a force-push, a merge, a production deploy or a clean-up git cannot undo, and ask you. The list is the one Claude Code already has, so all three agents stop at the same things. Price: under a second before every command (in Antigravity about a tenth).

**Who needs this:** you use Codex or Antigravity next to Claude Code, or instead of it.

**Check first:** are Codex or Antigravity on this computer (`~/.codex`, `~/.gemini`), and is Node.js?

Claude Code has permission rules of its own, so nothing is added there.

**What it does with a command:**

- **On your list under `ask`:** it is stopped, and the agent is told to ask you. While it answers your next message, exactly the same command passes once; later it is stopped again.
- **Under `deny`:** it is stopped every time.

**The list:** the `Bash(...)` and `PowerShell(...)` entries under `permissions.ask` and `permissions.deny` in `~/.claude/settings.json`. Add a line there and all three agents know it. If there are none, `guard` takes the list from `examples/settings.snippet.json` of this playbook; do not edit that one, Claude Code does not read it. Try a command: `node expansions/guard/guard.mjs test "git push origin main --force"`.

**What it cannot do:**
- **Your next message is not checked for a "yes".** A hook cannot ask you in either agent (their own "ask" answer lets the command through), so the command is held until you have written something. That gives you the chance to say no; the agent still has to understand your answer. In Antigravity a message with exactly the same words as the one before does not count.
- It is a guard against the mistakes of an eager agent, not a wall. It sees the command line, also inside `pwsh -Command "..."` and `bash -c "..."`, but not what a script file does, nor an encoded command. Reading a file with the agent's own file tool is not a command either.
- It looks only at commands. What a connected service (MCP) does is not checked.
- If Node.js is missing or the hook takes too long, both agents let the command through.

**Adds:** `codex-hooks.json` to `~/.codex/hooks.json` and `antigravity-hooks.json` to `~/.gemini/config/hooks.json`. Nothing for Claude Code, no rules. Entries go in beside the ones you have. If one of this expansion is there already and differs, `enable` stops; with `-Force` it is replaced and your old file is kept as `<name>.before-playbook-<date>`.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable guard`. **Then trust it in Codex:** open Codex, type `/hooks`, look at the new hooks and trust them. Until then Codex skips them without a word, and again after a change of their entry.

**Does it run?** `node expansions/guard/guard.mjs status` says when it last ran in each agent.

**Switch off:** `pwsh -File scripts/expansion.ps1 disable guard`. For a moment: an empty file `~/.agent-playbook/guard/off`.
