# Expansion: config backup

After every turn, copies your Claude Code and Codex configuration into your private config repository, commits and pushes. If a machine dies or a setting gets lost, you restore from a repository that is always a turn behind at most.

**Needs:** PowerShell 7, git, and the GitHub CLI (`gh`) signed in (`gh auth login`). A config folder made by `scripts/init-config.ps1`.

**Safe by default:**
- **Private only.** `make-private-repo.ps1` creates the repository as PRIVATE and stops unless GitHub reports it PRIVATE. The push lock (`pre-push`, installed into the config repo's `.git/hooks`) lets pushes go only to `origin`, and only while GitHub says PRIVATE right now. If GitHub cannot be asked, the push is blocked. The backup refuses to run at all when the lock is missing.
- **Root guards.** Before anything is copied, `backup.ps1` checks that the config folder has `my/`, is outside the playbook clone, is the root of its own git repository, and that `origin` is not the public playbook. A wrong folder is never written to.
- **Secret scan.** Every added line is scanned (tokens, keys, private keys, connection strings, `api_key = ...` assignments) before the commit and again before the push. A hit blocks the commit, writes `.sync-blocked` and `.sync-failed`. A reviewed false positive: put `sync-allow-secret` on that line.
- **Delete guard.** If a run would delete more than 15 tracked files, or a mirrored folder is missing at home (a half-restored machine), it stops instead of wiping the backup.
- **Allow-list.** Only these are read: `~/.claude/settings.json`, `keybindings.json`, `agents/`; `~/.codex/config.toml` (filtered: app-managed sections, machine paths, MCP `env` and header tables and any key named like a token or password are dropped), `hooks.json`, `agents/`. Credentials (`auth.json`, `.credentials.json`) and session history are never read. Generated `CLAUDE.md` and `AGENTS.md` are not backed up: they are rebuilt from the playbook.
- **Cheap.** When nothing changed it exits after a few file checks and git calls.
- **Restore-safe.** While `<config>/.restore-in-progress` exists it does nothing.

**What you get:**
- the copy in `<config>/backup/claude` and `<config>/backup/codex`, and Claude's per-project memory in `<config>/backup/memory/<project key>/` (a key that is gone at home is kept), one commit per change, pushed;
- an "auto-sync" entry in `my/DEVLOG.md` (or `DEVLOG.md` at the config folder's root if `my/` has none) when a backup commit has changes nobody logged (an agent that changes the setup on purpose writes its own entry);
- `<config>/.sync-failed` when a run failed (guard, secret, commit or push). A status line can show it; the next run retries and clears it on success.

**Adds:** `settings.json`, an async `Stop` hook running `backup.ps1` (timeout 60 s); `make-private-repo.ps1`; the `pre-push` lock.

**Switch on:**
1. `pwsh -File expansions/config-backup/make-private-repo.ps1` (try `-DryRun` first; `-Name` sets the repository name, default `agent-config`). It creates the private repository, installs the lock and makes the first backup.
2. `pwsh -File scripts/expansion.ps1 enable config-backup`

Run a backup by hand: `pwsh -File expansions/config-backup/backup.ps1 -Force`. `-NoPush` commits only.

**Restore on a new machine:**
1. Clone the playbook, then clone your config repository next to it (never inside it).
2. `pwsh -File scripts/init-config.ps1 -ConfigDir <your cloned config folder>`, then `pwsh -File scripts/install.ps1`.
3. Look at `backup/claude/settings.json`, and copy it back to `~/.claude/settings.json` by hand after reviewing it (it has paths and permissions of the old machine). Do the same for `backup/codex/config.filtered.toml` if you use Codex. Copy each `backup/memory/<key>/` folder to `~/.claude/projects/<key>/memory/` to bring Claude's memory back.
4. Run `make-private-repo.ps1` again to put the push lock into the fresh clone; it reuses the existing private `origin`.
