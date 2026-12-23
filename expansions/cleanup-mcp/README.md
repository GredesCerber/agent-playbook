# Expansion: MCP cleanup (Windows)

**Gives you:** browser-debugging helpers left by closed chats are stopped by themselves and give the memory back. Price: nothing.

**Who needs this:** you use the chrome-devtools MCP server with Claude Code and its processes stay in memory after sessions close.

**Check first:** does the user have the chrome-devtools MCP server, and how many of its processes run now? It cleans no other server.

Stops chrome-devtools MCP server processes left over from closed Claude Code sessions. Without it they pile up and hold memory.

**Needs:** Windows and PowerShell 7.5 or later.

**Adds:** `settings.json`, with `SessionStart` and `SessionEnd` hooks that run `cleanup-mcp.ps1` from this folder, asynchronously. The script logs to `~/.claude/cleanup-mcp.log`. `cleanup-mcp.ps1 -DryRun` only lists what it would stop.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable cleanup-mcp` (off: `disable`).
