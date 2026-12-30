# Expansion: ECC plugin (Claude Code)

**Gives you:** dozens of ready specialists: reviewers for your programming language, helpers that repair a broken build, always in the author's latest version. Price: it is another author's code running on your computer, new versions of it come without a check, and it uses more of your limits in every chat.

**Who needs this:** you use Claude Code, your plan has room to spare and you want ready language reviewers and build fixers from a third-party plugin.

**Check first:** which plan is it, and is ECC already installed? Its first-edit gate and long skill list cost tokens in every chat.

Installs [ECC](https://github.com/affaan-m/ECC), a third-party Claude Code plugin with about 70 agents and 300+ skills: language reviewers (`ecc:typescript-reviewer`, `ecc:python-reviewer`, ...), build fixers (`ecc:*-build-resolver`), TDD, security and workflow skills. The playbook's executor role then has specialised agents to hand reviews and build fixes to.

**Needs:** a current Claude Code (`claude --version`).

**Adds** to `~/.claude/settings.json`:
- `extraKnownMarketplaces.ecc`: the ECC repository on GitHub, its newest state, with `autoUpdate: true`: Claude Code takes every new numbered version by itself (from the next start of a chat).
- `enabledPlugins["ecc@ecc"]: true`: Claude Code downloads and turns on the plugin at the next start.
- `env.ECC_HOOK_PROFILE`: which of ECC's hooks run at all. `standard` (ECC's default, set here explicitly) runs all 26 of its profiled hooks; `minimal` keeps 10 (session markers, the cost tracker, hookify rules) and is the better choice on a plan with tight limits; `strict` runs the same hooks as `standard` with stricter checks. Change the value in your `~/.claude/settings.json` to switch.
- `skillListingBudgetFraction: 0.02`: Claude Code lists every skill with its description, and by default keeps the list to 1% of the context window. ECC's names and descriptions are about 125,000 characters. On one computer with the default almost every description was cut to 3 characters, the user's own skills included, so Claude could not tell what a skill is for; with 2% each kept about its first sentence.


**Adds** to the instructions of Claude Code (`rules.claude.md`): prefer `ecc:*` reviewers and build fixers when they fit.

**Costs:** every session lists ECC's skills and agents in its context, and ECC's hooks run on tool calls. On a plan with tight limits (Pro), weigh that before switching it on. The 2% list costs up to twice as much as the default one in every chat (about 10,000 tokens more on a model with a large window). The budget is a share of the window, so on a small one descriptions stay short even with 2%. `/context` shows what the skills take. To go back, set `skillListingBudgetFraction` to `0.01` in your settings.

**New versions:** ECC often changes its code without a new version number, and Claude Code does not notice that. The [update-reminder](../update-reminder/README.md) expansion does: it tells you, shows what changed and prints the commands. By hand: `claude plugin marketplace update ecc`, `claude plugin uninstall ecc@ecc --scope user --keep-data`, `claude plugin install ecc@ecc --scope user`, then restart Claude Code.

**Trust:** ECC is code from someone else's repository that runs on your machine through its hooks, with your rights, and updates arrive unread. If that account or repository is ever taken over, so is this door. If you would rather read first, pin it: add `"ref": "<full commit SHA>"` next to `url` in your `~/.claude/settings.json` (Claude Code 2.1.324 or later) and set `autoUpdate` to `false`. A pinned ECC gets no updates, and update-reminder says nothing about it.

**Some ECC scripts** (for example its harness audit) need their Node dependencies. After an install or update, run `npm ci --omit=dev --ignore-scripts` in the plugin's folder under `~/.claude/plugins/cache/ecc/ecc/<version>`. Its hooks do not need this.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable ecc`, then run `scripts/deploy-instructions.ps1` for the rule and restart Claude Code. Off: `disable ecc`. It removes only the entries that still equal this expansion's, so an `ecc@ecc: true` you had before goes too, and the plugin's files stay: `claude plugin uninstall ecc@ecc` removes them.

**If ECC is not there after the restart** (`claude plugin list`): on one computer the marketplace had not been downloaded, and `claude plugin install ecc@ecc` said `Plugin "ecc" not found in marketplace "ecc"`. Starting Claude Code once with `CLAUDE_CODE_SYNC_PLUGIN_INSTALL=1` set (about 2 minutes) and then installing helped.

**If you already use ECC**, enable stops at the first entry that differs (usually your own `extraKnownMarketplaces.ecc`, your own `ECC_HOOK_PROFILE` or `skillListingBudgetFraction`) and names it. Run `enable ecc -DryRun` first; `-Force` replaces only the entries that differ.

**Tune it as you go.** It works almost out of the box; use it in real work for a while and adjust what gets in the way, in your `~/.claude/settings.json` (disable leaves values you changed alone). The usual knobs are environment variables: `ECC_HOOK_PROFILE` (above); `ECC_DISABLED_HOOKS`, a comma-separated list of hook ids to skip (ids look like `pre:edit-write:suggest-compact`; each one stands before its script path in the plugin's `hooks/hooks.json`); `GATEGUARD_DISABLED=1` if its gate annoys you (it stops the first edit of each file, the first shell command of a session that is not read-only, and destructive commands until the agent states facts); `ECC_CONTEXT_MONITOR_COST_WARNINGS=off` to silence cost warnings. Rules: add your own lines to `my/rules.claude.md`; they come after this expansion's and win.
