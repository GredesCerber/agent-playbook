# Only a local model: set it up by hand

For you if you use none of Claude Code, Codex and Antigravity. With one of them, do not read on: say "help me choose a local model" there, and it does all this with you (add-on [local-llm](../expansions/local-llm/README.md)).

The usual setup guide is written for an agent and is too long for a small model, so here you run the commands yourself. It takes about half an hour, most of it downloads.

**What you need:** Windows 10 or 11, a graphics card with 4 GB of its own memory or more, 10 GB of free disk, [git](https://git-scm.com/download/win), [PowerShell 7.5](https://aka.ms/powershell) and [Node.js](https://nodejs.org) 22.19 or later. Tried on one laptop with an NVIDIA card of 4 GB: small coding tasks work, large files do not.

Run the commands in PowerShell 7, one after another.

1. **Get the playbook and make your private folder.**
   ```powershell
   git clone https://github.com/GredesCerber/agent-playbook "$HOME\agent-playbook"
   Set-Location "$HOME\agent-playbook"
   pwsh -File scripts/init-config.ps1
   ```
   Open `agent-config\my\setup.md` next to the playbook and replace every `<FILL: ...>`: your language and your folders. Never make the folder `agent-config` public. The script ends with a hint to run `install.ps1`: that is for the other agents, skip it.
2. **Install Ollama with its cloud off.** Set the variable first, then run the installer from [ollama.com/download](https://ollama.com/download) (about 2 GB).
   ```powershell
   [Environment]::SetEnvironmentVariable('OLLAMA_NO_CLOUD', '1', 'User')
   ```
   To keep it from starting with Windows: Task Manager > Startup apps > Ollama > Disable.
3. **Get the model** (3.3 GB) in a new PowerShell window, **and Pi**, the program that turns it into an agent.
   ```powershell
   ollama pull qwen3.5:4b
   npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.12.0
   ```
4. **Take the ready settings and write the rules.**
   ```powershell
   Set-Location "$HOME\agent-playbook"
   Copy-Item expansions\local-llm\pi "$HOME\agent-config\my\local-llm" -Recurse
   pwsh -File scripts/deploy-instructions.ps1 -Target local
   ```
5. **Start it** in the folder of a project. The first answer can take a minute.
   ```powershell
   pwsh -File "$HOME\agent-config\my\local-llm\start.ps1"
   ```
   Ask for something small, for example: "Create hello.txt with one line". It must ask you before it writes. If it does not ask, stop and do not use it.

**A newer playbook:** `git pull` in its folder, compare `expansions\local-llm\pi` with your `my\local-llm` and take over what changed, then run the last command of step 4 again.

Your own rules for it go into `my/rules.local.md`; after a change run that command too. Keep them short: it can hold about 32,000 tokens in all. How to remove everything: [UNINSTALL.md](UNINSTALL.md).
