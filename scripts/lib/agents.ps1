# The agents the playbook writes rules for, one row each. Dot-source it: . (Join-Path $PSScriptRoot 'lib\agents.ps1')
#   Name     the word for -Target and for my/rules.<name>.md
#   Rules    the rules file the agent reads, in the home folder
#   Part     the agent's own text in instructions/
#   Needs    a folder in the home folder that shows the agent is here; without Needs the rules are always written
#   MaxBytes the longest file the agent reads to the end
#   Short    the agent gets only Part, with my/setup.md in it, and my/rules.<name>.md: for a model with a small memory
# A new agent: a row here, its Part, a case in tests/agents.ps1. Its roles, skills and hooks are separate
# (install.ps1, expansion.ps1) and are added there when it has any.
function Get-PlaybookAgents {
    @{ Name = 'claude'; Title = 'Claude Code'; Rules = '.claude\CLAUDE.md'; Part = 'instructions\claude\CLAUDE.part.md' }
    @{ Name = 'codex'; Title = 'Codex'; Rules = '.codex\AGENTS.md'; Part = 'instructions\codex\AGENTS.part.md' }
    @{ Name = 'antigravity'; Title = 'Antigravity'; Rules = '.gemini\config\AGENTS.md'; Part = 'instructions\antigravity\AGENTS.part.md'; Needs = '.gemini'; MaxBytes = 24000 }
    @{ Name = 'local'; Title = 'a local model in Pi'; Rules = '.pi\local-llm\AGENTS.md'; Part = 'instructions\local\AGENTS.md'; Needs = '.pi\local-llm'; MaxBytes = 6000; Short = $true }
}
