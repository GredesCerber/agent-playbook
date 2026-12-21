# Expansion: advisor checkpoints

The core rules ask the agent to consult the advisor on costly decisions, and leave the timing to its judgment. This expansion turns that into fixed checkpoints the agent must follow.

**Why you might want it:** when the advisor rule is optional, agents tend to skip it in exactly the busy projects where it would have saved a rework.

**What it costs:** each checkpoint is a call to your strongest model. On a plan with tight limits (for example Claude Pro), expect a few extra advisor calls per larger task.

**What it adds:** `rules.md`, rules for both Claude Code and Codex.

**Switch on by hand** (until `scripts/expansion.ps1` ships): paste `rules.md` at the end of your config folder's `my/rules.md` and run `scripts/deploy-instructions.ps1`.

**Variant for the strongest models.** If your plan includes a model above Opus, put your own `advisor.md` in `my/agents/claude/` with that model. The checkpoints stay the same.
