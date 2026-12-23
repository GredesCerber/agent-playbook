# Expansion: advisor checkpoints

**Gives you:** before a big change, and after a failed fix, the agent asks a stronger model for a second opinion, so fewer things are done twice. Price: usually 1-3 calls of the strong model per larger task.

**Who needs this:** your agent skips the advisor and you want it consulted at fixed points.

**Check first:** in recent chats, was the advisor called before large changes? On a tight plan each call costs.

The core rules ask the agent to consult the advisor on costly decisions, and leave the timing to its judgment. This expansion turns that into fixed checkpoints the agent must follow.

**Why you might want it:** when the advisor rule is optional, agents tend to skip it in exactly the busy projects where it would have saved a rework.

**What it costs:** each checkpoint is a call to your strongest model. On a plan with tight limits (for example Claude Pro), expect a few extra advisor calls per larger task.

**What it adds:** `rules.md`, rules for both Claude Code and Codex.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable advisor-checkpoints`, then `pwsh -File scripts/deploy-instructions.ps1` (off: `disable`, then deploy again).

**Variant for the strongest models.** If your plan includes a model above Opus, put your own `advisor.md` in `my/agents/claude/` with that model. The checkpoints stay the same.
