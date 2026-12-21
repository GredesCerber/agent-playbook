# Antigravity only

The shared rules above apply to every agent. This part adds what is specific to Google Antigravity (the app and the `agy` CLI).

- The main agent (the model you picked, the strongest you have for planning) is the orchestrator: it owns planning, execution, verification and communication, and delegates with `invoke_subagent`. Roles in `~/.gemini/config/agents/`:

| Role | Model tier | Use for |
|---|---|---|
| `advisor` | `pro` | only costly decisions: architecture or data model, choosing between approaches, a bug that survived a fix, security-sensitive changes, final review of a large change |
| executor | the main model, or a subagent you define for the task | well-specified implementation with clear files and a definition of done |
| `scout` | `flash` | find and quote: unknown locations, many files, lists, error lines |
| `reader` | `inherit` | reading that needs understanding: transcripts, long logs and CI output, why something broke, web research. Long transcripts and logs always go to `reader`. |

  Give every subagent a complete brief (files, goal, what done looks like) and verify its result. Small, known reads and one-file edits: do them yourself.
- Antigravity has no hook that runs a project's checks for you here: run a project's `scripts/check.ps1` yourself before reporting done.
- Full access or an auto-approve mode does not grant approval: the shared approval rules apply whatever the permission settings.
- Antigravity config lives in `~/.gemini/config/` (`agents/`, `skills/`, `mcp_config.json`, `hooks.json`). `~/.gemini/config/AGENTS.md` is generated: never edit it directly. Edit `my/rules.md` (all agents) or `my/rules.antigravity.md` (Antigravity only) in your config folder, then run `scripts/deploy-instructions.ps1` (`-DryRun` shows the diff first). Keep `~/.gemini/GEMINI.md` for Gemini CLI only: Antigravity loads it too, and both share one rules budget.
