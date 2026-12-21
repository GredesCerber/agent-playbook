# Codex only

The shared rules above apply to every agent. This part adds what is specific to Codex.

- The main agent (the strongest GPT model you have) is the orchestrator: it owns planning, execution, verification and communication, and delegates like the Claude setup does. Roles in `~/.codex/agents/`:

| Role | Model | Use for |
|---|---|---|
| `advisor` | strongest model, xhigh effort | only costly decisions: architecture or data model, choosing between approaches, a bug that survived two fixes, security-sensitive changes, final review of a large change |
| executor (default subagent) | default model, prefer a mid-size model when available | well-specified implementation with clear files and a definition of done |
| `scout` | the smallest fast model, low effort | find and quote: unknown locations, many files, lists, error lines |
| `reader` | a mid-size model | reading that needs understanding: transcripts, long logs and CI output, why something broke, web research. Long transcripts and logs always go to `reader`. |

  Choose named roles by task. Check the installed role definitions before assuming a model is available. Give every subagent a complete brief (files, goal, what done looks like) and verify its result. Small, known reads and one-file edits: do them yourself.
- Second opinion from Claude, only when the user asks for it: run Claude Code non-interactively with a self-contained brief (`claude -p "<brief>"`), treat the answer as advisory, and never start a chain of agents consulting each other.
- Full filesystem access does not grant approval: the shared approval rules apply whatever the sandbox mode.
- Codex config lives in `~/.codex/config.toml` and `~/.codex/agents/`. `~/.codex/AGENTS.md` is generated: never edit it directly. Edit `my/rules.md` (both agents) or `my/rules.codex.md` (Codex only) in your config folder (the playbook's `instructions/` only if you maintain the playbook itself), then run `scripts/deploy-instructions.ps1` (`-DryRun` shows the diff first).
