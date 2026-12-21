# Expansion: MCP cleanup (Windows)

Stops chrome-devtools MCP server processes left over from closed Claude Code sessions. Without it they pile up and hold memory.

**Needs:** Windows and PowerShell 7.

**Adds:** `settings.json`, with `SessionStart` and `SessionEnd` hooks that run `cleanup-mcp.ps1` from this folder, asynchronously. The script logs to `~/.claude/cleanup-mcp.log`. `cleanup-mcp.ps1 -DryRun` only lists what it would stop.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable cleanup-mcp` (off: `disable`).
