# The agents the playbook writes rules for, one row each. Dot-source it: . (Join-Path $PSScriptRoot 'lib\agents.ps1')
#   Name     the word for -Target and for my/rules.<name>.md
#   Rules    the rules file the agent reads, in the home folder
#   Part     the agent's own text in instructions/
#   Needs    a folder in the home folder that shows the agent is here; without Needs the rules are always written
#   MaxBytes the longest file the agent reads to the end
#   Short    the agent gets only Part, with my/setup.md in it, and my/rules.<name>.md: for a model with a small memory
# An agent that is not in the table: the user names its rules file in my/setup.md, see Get-OtherAgents.
# A new agent in the table: a row here, its Part, a case in tests/agents.ps1. Its roles, skills and hooks are separate
# (install.ps1, expansion.ps1) and are added there when it has any.
function Get-PlaybookAgents {
    @{ Name = 'claude'; Title = 'Claude Code'; Rules = '.claude\CLAUDE.md'; Part = 'instructions\claude\CLAUDE.part.md' }
    @{ Name = 'codex'; Title = 'Codex'; Rules = '.codex\AGENTS.md'; Part = 'instructions\codex\AGENTS.part.md' }
    @{ Name = 'antigravity'; Title = 'Antigravity'; Rules = '.gemini\config\AGENTS.md'; Part = 'instructions\antigravity\AGENTS.part.md'; Needs = '.gemini'; MaxBytes = 24000 }
    @{ Name = 'local'; Title = 'a local model in Pi'; Rules = '.pi\local-llm\AGENTS.md'; Part = 'instructions\local\AGENTS.md'; Needs = '.pi\local-llm'; MaxBytes = 6000; Short = $true }
}
# Any other agent that reads a rules file: the "Other agents" line of my/setup.md names the files, full paths to .md files in
# backticks. Each gets the shared rules, those of the add-ons and the user's own, with instructions/other. No roles, no hooks.
function Get-OtherAgents([string]$setupText, [string]$TargetHome = $HOME) {
    $line = $setupText -split "`n" | Where-Object { $_ -match 'Other agents' } | Select-Object -First 1
    $taken = @(Get-PlaybookAgents | ForEach-Object { Join-Path $TargetHome $_.Rules })
    foreach ($m in [regex]::Matches("$line", '`((?:[A-Za-z]:|~)[\\/][^`]*\.md)`')) {
        $path = [IO.Path]::GetFullPath(($m.Groups[1].Value -replace '^~', $TargetHome.Replace('$', '$$')))
        # a trial in another home never writes into the real one
        if ($TargetHome -ine $HOME -and -not $path.StartsWith("$TargetHome\", [StringComparison]::OrdinalIgnoreCase)) { continue }
        if ($taken -contains $path) { continue }
        $taken += $path
        $id = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($path.ToLowerInvariant()))).Substring(0, 8).ToLowerInvariant()
        @{ Name = 'other'; Id = "other-$id"; Title = $path; Rules = $path; Part = 'instructions\other\AGENTS.part.md' }
    }
}
