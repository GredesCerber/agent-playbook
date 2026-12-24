# Expansion: Blotfolk, your agents as pixel creatures (Windows)

**Gives you:** a window where every subagent of Claude Code is a small creature in an office or a D&D guild hall: who works on what, who failed, which chat waits for you. One click opens that chat in the Claude desktop app. Price: one more program on your computer; it uses no tokens.

**Who needs this:** you use Claude Code on Windows, your chats start subagents and you want to see what they are doing.

**Check first:** is it Windows 11 on an x64 processor, is Smart App Control on (it blocks unsigned programs: then do not offer this, and never suggest switching it off), and does the user work with subagents or several chats? Without them the house is empty.

![The office turns into the guild hall](https://raw.githubusercontent.com/GredesCerber/blotfolk/main/docs/images/both-worlds.gif)

[Blotfolk](https://github.com/GredesCerber/blotfolk) lives in its own repository, with its own releases and issues. This folder only pins one version of it and installs it. It is an early prototype.

**Switch on:** two commands, the second one after the user's yes, because it installs a program:

```powershell
pwsh -File scripts/expansion.ps1 enable blotfolk
pwsh -File expansions/blotfolk/install.ps1
```

The installer downloads the version named in `release.json`, compares its SHA-256 and puts it at `~/.agent-playbook/apps/blotfolk/blotfolk.exe` with a shortcut on the desktop. If the file is not exactly the reviewed one, nothing is installed. `-DryRun` only shows the steps, `-NoShortcut` leaves the desktop alone. If Windows cannot make the shortcut (this can happen when your user name has letters of another alphabet than the system's), the installer says so and prints the path to start the app from. It does not start the app.

**Start it** with the shortcut. An agent inside the Claude desktop app should not start it for you: it would then keep its settings in that app's private copy of `%LOCALAPPDATA%`. `blotfolk.exe --demo` shows made-up agents.

**What it touches:** it reads Claude Code's transcripts and list of open chats and never changes them, your settings or hooks. It has no network code. It keeps one small file of its own with numbers, `%LOCALAPPDATA%\Blotfolk\blotfolk.json`. More in [its README](https://github.com/GredesCerber/blotfolk#privacy-and-safety).

**Trust:** the exe is not signed, so Windows may warn at the first start, and with Smart App Control switched on it does not start at all. GitHub Actions builds it from the public code. The SHA-256 here proves that you got the same file the playbook's author pinned, not more. You can read the code and build it yourself instead.

**New versions:** the app does not look for them. A playbook update may pin a newer one: then close Blotfolk and run `install.ps1` again.

**Switch off:** `pwsh -File expansions/blotfolk/install.ps1 -Remove`, then `pwsh -File scripts/expansion.ps1 disable blotfolk`. The levels of the creatures stay in `%LOCALAPPDATA%\Blotfolk`; delete that folder only if you want them gone too.

**A problem with the app itself** goes to [its issues](https://github.com/GredesCerber/blotfolk/issues), not to the playbook's.
