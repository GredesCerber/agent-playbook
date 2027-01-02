# Expansion: config backup

**Gives you:** your agent settings save themselves after every answer. The computer dies or a setting breaks, and one command brings everything back. Price: a private GitHub repository that also holds the agent's notes about your projects.

**Who needs this:** you want your agent settings saved to a private GitHub repository after every turn.

**Check first:** is the config folder already in a private GitHub repository? If not, a dead disk takes the rules, agents and memory with it.

After every turn, copies the configuration of Claude Code and Codex, and the helpers and skills of Antigravity (not its settings), into your private config repository, commits and pushes. If a machine dies or a setting gets lost, you restore from a repository that is always a turn behind at most.

**Runs after every turn of Claude Code, Codex and Antigravity** (the last two when they are on this computer; Antigravity also needs Node.js). **Codex skips a new hook until you have trusted it:** open Codex, type `/hooks`. A failed backup is told by Claude Code only; without it look now and then for `.sync-failed` in the config folder.

**Keeps the map of your setup fresh:** when something changed, it redraws the picture and the lists in the README of your config folder before it saves.

**Needs:** PowerShell 7.5 or later, git, and the GitHub CLI (`gh`) signed in (`gh auth login`). A config folder made by `scripts/init-config.ps1`.

**Safe by default:**
- **Private only.** `make-private-repo.ps1` creates the repository as PRIVATE and stops unless GitHub reports it PRIVATE. The push lock (`pre-push`, installed into the config repo's `.git/hooks`) lets pushes go only to `origin`, and only while GitHub says PRIVATE right now. If GitHub cannot be asked, the push is blocked. The backup refuses to run at all when the lock is missing.
- **Root guards.** Before anything is copied, `backup.ps1` checks that the config folder has `my/`, is outside the playbook clone, is the root of its own git repository, and that `origin` is not the public playbook. A wrong folder is never written to.
- **Secret scan.** Every added line is scanned (tokens, keys, private keys, connection strings with a password, `api_key = ...` assignments; the list is `secrets.ps1`, and obvious placeholders such as `xxxx`, `${VAR}` or `<password>` are ignored) before the commit and again before the push. A hit blocks the commit, writes `.sync-blocked` and `.sync-failed`. A reviewed false positive: put `sync-allow-secret` on that line.
- **Delete guard.** If a run would delete more than 15 saved items (a skill counts as one), or a mirrored folder is missing at home (a half-restored machine), it stops instead of wiping the backup.
- **Allow-list.** Only these are read: `~/.claude/settings.json` (without `env` entries whose name ends in TOKEN, SECRET, PASSWORD, KEY, CREDENTIALS, _PAT or _HEADERS; a restore does not bring those back), `keybindings.json`, `agents/`; `~/.codex/config.toml` (filtered: app-managed sections, machine paths, MCP `env` and header tables and any key named like a token or password are dropped), `hooks.json`, `agents/`; Claude's notes about each project (`~/.claude/projects/*/memory`): **they can hold details of your projects, so look through them before you switch this on**; and your own skills, commands, prompts, hook scripts, output styles and rules of the three agents (the list is `Get-OwnFolders` in `scripts/lib/config.ps1`) plus loose scripts in `~/.claude`. Links, files the playbook installed and `.bak` files are left out. An item with a possible key in it, over 20 MB, or with its own git repository is skipped and named in `backup/not-saved.md`; the rest is saved. Credentials (`auth.json`, `.credentials.json`) and session history are never read. Generated `CLAUDE.md` and `AGENTS.md` are not backed up: they are rebuilt from the playbook.
- **Cheap.** When nothing changed it exits after a few file checks and git calls.
- **Never saves over a better copy.** After a restore that kept this computer's version of a file, the backup's version lies next to it as `<name>.from-backup`, and the copy in the backup is not touched until you merge and delete that file.
- **Restore-safe.** While `<config>/.restore-in-progress` exists it does nothing (when the marker is an hour old or older it writes `.sync-failed` and stops: a restore crashed).

**What you get:**
- `backup/machine.json`: this machine's home, playbook clone and config folder, so a restore can rewrite paths;
- the copy in `<config>/backup/claude` and `<config>/backup/codex`, and Claude's per-project memory in `<config>/backup/memory/<project key>/` (a key that is gone at home is kept), one commit per change, pushed;
- an "auto-sync" entry in `my/DEVLOG.md` (or `DEVLOG.md` at the config folder's root if `my/` has none) when a backup commit has changes nobody logged (an agent that changes the setup on purpose writes its own entry);
- when a run fails (guard, secret, commit or push): `<config>/.sync-failed`, or `~/.agent-playbook/backup-failed` when the config folder itself is the problem. Claude Code shows nobody the output of a background hook, so the script also passes one message to Claude, once per problem, asking it to tell you. The next run retries and clears the marker.

**Shares the notes:** `rules.md` tells Codex and Antigravity where Claude's notes about a project lie, so they do not start from zero.

**Adds:** a background `Stop` hook running `backup.ps1` (`settings.json`, `codex-hooks.json`, `antigravity-hooks.json`); `rules.md`; `make-private-repo.ps1`; the `pre-push` lock. Entries go in beside the ones you have. If one of this expansion is there already and differs, `enable` stops; with `-Force` it is replaced and your old file is kept as `<name>.before-playbook-<date>`.

**Switch on:**
1. `pwsh -File expansions/config-backup/make-private-repo.ps1` (try `-DryRun` first; `-Name` sets the repository name, default `agent-config`). It creates the private repository, installs the lock and makes the first backup.
2. `pwsh -File scripts/expansion.ps1 enable config-backup`, then `pwsh -File scripts/deploy-instructions.ps1`

Run a backup by hand: `pwsh -File expansions/config-backup/backup.ps1 -Force`. `-NoPush` commits only.

**Switch off:** `pwsh -File scripts/expansion.ps1 disable config-backup`. The private repository, the backup in it and the push lock stay.

**Restore on a new machine:** clone the playbook, then run `pwsh -File scripts/restore.ps1 -From <your private config repo URL>` (try `-DryRun` first; for a private repo `git` must be able to clone it, for example after `gh auth login`). It clones the config repo (or fast-forwards an existing, clean one), writes the pointer, rewrites the old machine's paths in `settings.json`, `keybindings.json` and Codex `hooks.json` to this machine's (from `backup/machine.json`, which every backup writes), also in `my/setup.md`, the projects map and `fast-check-allow.txt`, restores agents, your own skills, commands and scripts, and Claude memory (only files that are missing, never overwritten), writes `~/.codex/config.toml` when it is absent, runs `install.ps1`, enables every expansion in `expansions.txt`, installs the push lock, registers the weekly report's scheduled task if that expansion is on, and at the end runs your own `my/restore.extra.ps1` if there is one. A file that already exists and differs is kept, and the backup's version is put next to it as `<name>.from-backup`: merge what you need and delete that file, or rerun with `-Force` to take the backup's settings files (yours stay as `<name>.before-playbook-<date>`). The report lists every such file, folders in `my/setup.md` that do not exist here, and what the backup never held. An older version of anything is in the config repository's git history: `git log -p -- backup/claude/settings.json`. While it runs, `<config>/.restore-in-progress` keeps the backup idle; a marker older than an hour makes the backup write `.sync-failed` (a restore crashed). Stays manual: sign-ins (Claude Code, Codex, `gh`), Remote Control per folder, `.env` files, connectors, and merging `~/.codex/config.toml` when one already exists. Memory keys encode the old machine's folder paths, so they match only where a project sits in the same folder.

**Trust:** a restore runs code from the config repository it restores (its settings' hooks and `my/restore.extra.ps1`): restore only from your own private repository.
