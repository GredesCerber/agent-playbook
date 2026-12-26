# Expansion: sandbox (Windows)

**Gives you:** the agent can try a project on a bare system and see what it is missing ("does it start for a person who has nothing installed?"), or try a stranger's code or installer away from your disk. Price: about 140 words of rules in every chat, and memory while it runs (Windows Sandbox needs about 3 GB free, Linux about 1.5).

**Who needs this:** you give your projects or programs to other people and want to see them start on a clean computer, or you try other people's code.

**Check first:** `pwsh -File expansions/sandbox/sandbox.ps1 -Check` says what is ready, what still has to be switched on and how much memory is free. With 8 GB of memory in the computer offer only the Linux part.

**Two places, one command:**

| | `-In linux` | `-In windows` |
|---|---|---|
| What it is | your Ubuntu or Debian in WSL, closed off with [bubblewrap](https://github.com/containers/bubblewrap) | [Windows Sandbox](https://learn.microsoft.com/windows/security/application-security/application-isolation/windows-sandbox/), a clean Windows that is thrown away |
| Good for | projects, scripts, tests; with `-Clean` on a bare Ubuntu | installers and Windows programs |
| Starts in | seconds | about 10 seconds |
| Tools inside | what WSL has: Node, Rust and so on; with `-Clean` none | only Windows itself |
| Needs | WSL and one small package; `-Clean` needs bubblewrap 0.11, which Ubuntu 26.04 has and 24.04 has not | Windows 11 24H2, Pro, Enterprise or Education |

```powershell
pwsh -File expansions/sandbox/sandbox.ps1 -In linux -Path C:\x\project -Run "npm test"
pwsh -File expansions/sandbox/sandbox.ps1 -In linux -Clean -Path C:\x\project -Run "python3 -m pytest"
pwsh -File expansions/sandbox/sandbox.ps1 -In windows -Path C:\x\setup.exe -Show
```

**What happens:** it copies the project into a new folder without `.env` and key files, runs the command there and leaves you that copy and `log.txt`. Your own files are not touched. There is no network unless you add `-Network` (for example for `npm install`).

**What is missing in my project?** Run it with `-Clean`: the first "command not found" or missing library is something your README has to name. Add `-Network` and put the install command from your README in front (`apt-get update && apt-get install -y python3 ... && ...`): if that works, the README is complete. What was installed is gone afterwards. The bare Ubuntu is fetched once (30 MB, `-GetClean`).

**What it cannot do:**
- A command in Windows Sandbox runs as the system account, without a window. For a program with a window or an installer that asks questions use `-Show`: it opens the sandbox window and works as its normal user.
- With `-Clean` a few packages that need their own system user (servers, for example) may not install completely.
- With `-Network` the program reaches the internet and your home network, and can send out what is in the copy.
- Keys are left out by file name. A key written inside a code file goes in.
- The Linux part shares one Linux core with the rest of WSL: enough against accidents and ordinary bad scripts, not for real malware. For that use `-In windows` without `-Network`.
- What comes out is still a stranger's file: look before you open it.
- It is not a copy of your working environment and does not install your programs.

**Adds:** `rules.md` for all agents. No hooks and no settings.

**Switch on:**
1. `-Check`, and what it asks for; `-GetClean` for the bare Ubuntu, after the user's yes. Switching on Windows Sandbox or WSL needs an administrator window and a restart: the user does it.
2. `pwsh -File scripts/expansion.ps1 enable sandbox`, then `pwsh -File scripts/deploy-instructions.ps1`.
