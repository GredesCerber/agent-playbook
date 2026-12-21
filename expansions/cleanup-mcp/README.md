# Expansion: MCP cleanup (Windows)

Stops chrome-devtools MCP server processes left over from closed Claude Code sessions. Without it they pile up and hold memory.

**Needs:** Windows and PowerShell 7.

**Adds:** `settings.json`, with `SessionStart` and `SessionEnd` hooks that run `cleanup-mcp.ps1` from this folder, asynchronously. The script logs to `~/.claude/cleanup-mcp.log`. `cleanup-mcp.ps1 -DryRun` only lists what it would stop.

**Switch on by hand** (until `scripts/expansion.ps1` ships): add the two hooks from `settings.json` to `~/.claude/settings.json` and replace `<EXPANSION>` with this folder's path, using forward slashes.
