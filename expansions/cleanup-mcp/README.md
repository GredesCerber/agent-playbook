# Expansion: MCP cleanup (Windows)

**Gives you:** browser-debugging helpers left by closed chats and hung ECC hooks are stopped by themselves and give memory and processor time back. Price: nothing.

**Who needs this:** you use the chrome-devtools MCP server or the ECC plugin with Claude Code on Windows.

**Check first:** does the user have the chrome-devtools MCP server or the ECC plugin? `cleanup-mcp.ps1 -DryRun` shows what it would stop now. It cleans nothing else.

It looks each time a Claude Code session starts or ends, and stops:
- **chrome-devtools MCP servers** left over from closed sessions, with their Chrome. A server in use is left alone.
- **Stuck ECC hooks**, also when their session is still open: `bash -c :` (ECC's test whether the shell works) and `observe.sh` (it notes down a tool call) take seconds, but on Windows one sometimes hangs for days and can hold a whole processor core. Only these two commands, only when older than 30 minutes (`-StuckMinutes`), and only the process itself. Other long commands, such as tests, builds and scripts, are never touched. A stopped `observe.sh` loses at most the note about one tool call.

**Needs:** Windows and PowerShell 7.5 or later.

**Adds:** `settings.json`, with `SessionStart` and `SessionEnd` hooks that run `cleanup-mcp.ps1` from this folder, asynchronously. The script logs to `~/.claude/cleanup-mcp.log`. `cleanup-mcp.ps1 -DryRun` only lists what it would stop.

**Limit:** a hook that hangs while no session starts or ends stays until the next one does.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable cleanup-mcp` (off: `disable`).
