# Codex only

Roles in `~/.codex/agents/`. Do small work yourself; delegate when a task is large and independent, or when reading would flood this chat.

| Role | Model to pass | Give it |
|---|---|---|
| `scout` | the smallest fast model | find and quote: many files, lists, error lines |
| `reader` | a mid-size model | long transcripts and logs (always), and documents or web research when you need what they mean |
| `advisor` | none (your own model, xhigh effort) | one second opinion before a costly or hard-to-undo decision, after a failed fix, or before calling a large or security-sensitive change done: the files, the saved diff, the exact error |
| `worker` | a mid-size model | a well-specified piece of implementation |

- Spawn roles with `fork_turns: "none"` and pass `model` as in the table (names: `list_agent_models`). Without that a role inherits your model and this whole conversation, and delegating costs more than it saves. The brief must then hold everything: files, goal, what done looks like. Check the result.
- Roles run with this chat's permissions; do not rely on a sandbox set in a role file. After a role returns, check `git status`.
- A second opinion from Claude, only when the user asks: `claude -p "<self-contained brief>"`. Never start a chain of agents consulting each other.
