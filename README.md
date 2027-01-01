<h1 align="center">agent-playbook</h1>

<p align="center"><b>English</b> · <a href="README.ru.md">Русский</a></p>

<p align="center">One set of working rules for every coding agent you use on Windows.<br>They ask before a dangerous step, check before they say "done" and continue where the last chat stopped.</p>

<p align="center"><a href="#try-it"><b>Install: paste one message into your agent</b></a></p>

<p align="center">
<a href="https://github.com/GredesCerber/agent-playbook/actions/workflows/check.yml"><img src="https://github.com/GredesCerber/agent-playbook/actions/workflows/check.yml/badge.svg" alt="Checks"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"></a>
</p>

![Recorded: asked to clean up a folder, the agent deletes nothing, lists four files with what each one is, suggests keeping a recipe that git does not have, and waits. After "yes" it deletes the three files it named and keeps the recipe.](docs/images/clean-up.gif)

## What changes for you

- **"Clean up this folder."** The agent first lists what git cannot bring back and waits for your "yes". The same before a deploy, a payment, a message to someone.
- **"Continue the project", a week later, in a new chat or in another agent.** It reads the project's notes: the goal, what is done, what you decided, what comes next. You do not explain it all again.
- **"Done."** The report says what was checked and what was not, not just that everything works.
- **A long log or a big search.** A cheaper model reads it. The strongest one is kept for a second opinion before costly decisions.

## Which agents

No agent is the main one. The rules are written once; you can use one agent, or several side by side, and change your mind later.

| You get | Antigravity | Claude Code | Codex | Local model | Any other agent |
|---|---|---|---|---|---|
| Rules and project notes | yes | yes | yes | a short version | yes |
| Helpers: a cheap reader, a strong adviser | yes | yes | yes | no | no |
| A stop before dangerous commands | yes, [guard](expansions/guard/README.md) | yes, its own settings | yes, [guard](expansions/guard/README.md) | asks before every action | only by the rules |
| You need | a Google account | a Claude plan | a ChatGPT plan | a graphics card with 4 GB or more | an agent that reads a rules file (`.md`) |

- **Local model** (Ollama and Pi): free, works without internet, your files stay with you. On 4 GB it can do small tasks only. An agent you already have sets it up (say "help me choose a local model"), or you do it [by hand](docs/LOCAL-ONLY.md).
- **Any other agent:** name its rules file in your settings and it gets the same rules ([how](docs/REFERENCE.md#any-other-agent)).

## How it works

![You write to one project chat. It follows the rules, asks helpers and keeps project notes. Your private agent-config folder feeds the rules; the backup add-on saves it to your private GitHub.](docs/images/how-it-works.svg)

## Try it

Open a **new, empty chat** in your agent and paste this:

```text
Set me up from https://github.com/GredesCerber/agent-playbook, following its docs/SETUP-FOR-AGENTS.md
First tell me what I get, what changes in the settings I already have, what I could lose and how to go back.
Then ask me: adapt to my settings, replace them, or stop.
```

The agent does the rest: it looks at your computer, shows what it is going to write, asks a few questions and offers to install what is missing (PowerShell 7.5, git). When it is done, close that chat and work in a new one: rules are read only when a chat starts.

**You already have your own rules?** They move into your private folder and win over the playbook's, with one exception: its questions before risky steps and its privacy rules stay unless your rule names the one it changes. A copy of the old file is kept. [How to go back](docs/UNINSTALL.md).

> **If you are an agent and were given only this link:** do not judge from this page whether the user needs the playbook. Follow [docs/SETUP-FOR-AGENTS.md](docs/SETUP-FOR-AGENTS.md). Its first three steps change none of the user's agent settings: look at the computer, say what would change, and let the user choose.

> [!CAUTION]
> The install creates a folder next to the playbook, `agent-config`, with your folders, projects and rules. **It is personal: never make it public** and do not send files from it to anyone.

## Add-ons

All off at first. The agent offers the ones that fit you, or you ask for one by name.

**For every agent** (Antigravity, Claude Code and Codex):

| Add-on | What it does |
|---|---|
| [guard](expansions/guard/README.md) | stops dangerous commands before they run and asks you; one list for all agents, with your own lines |
| [config-backup](expansions/config-backup/README.md) | saves your agent settings to your private GitHub after every answer (of Antigravity only its helpers and skills); looks for keys and passwords first |
| [update-reminder](expansions/update-reminder/README.md) | says when the playbook, a copied skill or a plugin has a newer version |
| [fast-check](expansions/fast-check/README.md) | does not let the agent stop while the quick tests fail |
| [advisor-checkpoints](expansions/advisor-checkpoints/README.md) | makes the second opinion of the strongest model a fixed step |
| [wsl-ci](expansions/wsl-ci/README.md) | runs the full tests on Linux on your computer, without GitHub minutes |
| [sandbox](expansions/sandbox/README.md) | starts a project on a clean system to show what it is missing; keeps a stranger's code away from your disk |
| [local-llm](expansions/local-llm/README.md) | helps you choose a model that runs on your own computer, tries it with you and remembers the choice |
| [many-chats](expansions/many-chats/README.md) | keeps chats of different projects out of each other's way |
| [weekly-report](expansions/weekly-report/README.md) | one page a week: old drafts, big folders, unsaved projects |
| [burn-mode](expansions/burn-mode/README.md) | on your word turns the limits that are about to vanish into finished work |

**For Claude Code only,** because they set up something only it has:

| Add-on | What it does |
|---|---|
| [statusline](expansions/statusline/README.md) | shows the model, context and plan limits under the chat |
| [dispatcher](expansions/dispatcher/README.md) | one chat hands your requests to the chats of the projects |
| [cleanup-mcp](expansions/cleanup-mcp/README.md) | stops browser-debugging helpers left by closed chats and hung ECC hooks |
| [ecc](expansions/ecc/README.md) | installs ECC, someone else's large set of reviewers and skills |
| [lean](expansions/lean/README.md) | saves limits on cheap plans such as Claude Pro |

Something of your own, such as a copy to your cloud drive, [can be an add-on too](docs/REFERENCE.md#your-own-add-on): it stays in your private folder.

## What it cannot do

- Rules are text, and the agent can still slip. What really stops a command is in the table above; it guards against mistakes and is not a wall.
- Windows only. It is made for one person, a developer or a student, not for a team.
- It is young and changes often. Updates never install themselves: you see the difference first, and what you changed in your settings stays.

## More

- Is everything in order? `pwsh -File scripts/doctor.ps1` in the playbook folder says what works, what is broken and what is left for you. It changes nothing
- [How it all works](docs/REFERENCE.md): folders, roles, setup by hand, tuning, moving to a new computer
- [Optional modules](docs/optional-modules.md): a projects map, rules for cloud chats
- Something got in the way? [Write an issue](https://github.com/GredesCerber/agent-playbook/issues/new/choose), in any language

[MIT](LICENSE)
