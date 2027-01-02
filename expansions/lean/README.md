# Expansion: lean limits (Claude Pro and other tight plans)

**Gives you:** your limits last longer: cheap models do the searching and small work, the strong one is called only for hard decisions. Price: fewer second opinions.

**Who needs this:** you use Claude Code on Claude Pro or another plan where limits run out fast.

**Check first:** which plan is it, and how often do the limits run out?

For a plan where usage limits run out fast (Claude Pro, no Fable). The main chat works on Sonnet and writes the code, the advisor stays on Opus for the few decisions that need it, and everything else runs on Haiku.

**Do by hand:** pick Sonnet as the main model (`/model`). The expansion does not set it, so your choice stays yours.

**Adds** to `~/.claude/settings.json`: `env.CLAUDE_CODE_SUBAGENT_MODEL = "haiku"`. Subagents with no model of their own (`general-purpose` and plugin agents that do not name one) then run on Haiku. Agents that name a model in their definition keep it: the advisor (Opus), `reader` (Sonnet), `scout` (Haiku), and ECC agents that pin one. Claude Code's built-in Explore and Plan agents ignore this variable.

**Adds** to the instructions of Claude Code (`rules.claude.md`): implement in the main chat, send searches to `scout` and only hard reading to `reader`, call the advisor at most once per task. These rules win over the `advisor-checkpoints` and `ecc` rules where they differ, so switching both on is allowed, but `advisor-checkpoints` then has little effect.

**With the ECC expansion:** set `ECC_HOOK_PROFILE` to `minimal` in `~/.claude/settings.json` so fewer ECC hooks run. ECC's skill list still takes context in every session.

**If enable stops on `env.CLAUDE_CODE_SUBAGENT_MODEL`:** you already have a value there (the playbook's settings snippet suggests `sonnet`). `enable lean -Force` replaces it with `haiku`; a later `disable lean` removes it and does not bring the old value back. The earlier settings file is kept as `settings.json.before-playbook-<date>`.

**If your plan has no Opus:** copy `agents/claude/advisor.md` to `my/agents/claude/advisor.md` in your config folder, set `model: sonnet` there and rerun `scripts/install.ps1`.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable lean`, then `pwsh -File scripts/deploy-instructions.ps1` and restart Claude Code. Off: `disable lean` and deploy again.
