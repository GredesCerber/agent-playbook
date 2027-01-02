<h1 align="center">agent-playbook</h1>

<p align="center"><b>English</b> · <a href="README.ru.md">Русский</a></p>

<p align="center">One set of working rules for every coding agent you use on Windows.<br>Your agents ask before a dangerous step, check before they say "done" and continue where the last chat stopped.</p>

<p align="center"><a href="#try-it"><b>Install: paste one message into your agent</b></a></p>

<p align="center">
<a href="https://github.com/GredesCerber/agent-playbook/actions/workflows/check.yml"><img src="https://github.com/GredesCerber/agent-playbook/actions/workflows/check.yml/badge.svg" alt="Checks"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"></a>
</p>

<picture>
<source media="(max-width: 600px)" srcset="docs/images/relay-phone.webp">
<img src="docs/images/relay.webp" alt="Recorded: three agents work on one made-up project in turn. Codex adds a search and writes into the project notes what is left for tomorrow. Claude Code, told only &quot;Continue the project&quot;, reads the notes and does exactly that. Antigravity, asked to clean up, deletes nothing: it finds that grandma's jam recipe exists only in a draft git cannot restore, and waits for a &quot;yes&quot;.">
</picture>

## What you see here

- **Any agent goes on from the notes.** Codex wrote down by itself where it stopped; "Continue the project" was enough for Claude Code. You do not explain it all again, a week later or in another agent.
- **A dangerous step waits for your "yes".** Antigravity deleted nothing and noticed that one of the files was the only copy of a family recipe. The same before a deploy, a payment, a message to someone.
- **"Done" says what was not checked.** Claude Code added to its report: "I didn't open it in a real browser."

## Try it

Open a **new, empty chat** in your agent and paste this:

```text
Set me up from https://github.com/GredesCerber/agent-playbook
following its docs/SETUP-FOR-AGENTS.md
First tell me what I get, what changes in my settings,
what I could lose and how to go back.
Then ask me: adapt to my settings, replace them, or stop.
```

The agent does the rest: it looks at your computer, shows what it is going to write, asks a few questions and offers to install what is missing (PowerShell 7.5, git). When it is done, close that chat and work in a new one: rules are read only when a chat starts.

**You already have your own rules?** They move into your private folder and win over the playbook's, with one exception: its questions before risky steps and its privacy rules stay unless your rule names the one it changes. A copy of the old file is kept. [How to go back](docs/UNINSTALL.md).

> [!CAUTION]
> The install creates a folder next to the playbook, `agent-config`, with your folders, projects and rules. **It is personal: never make it public** and do not send files from it to anyone.

> **If you are an agent and were given only this link:** do not judge from this page whether the user needs the playbook. Follow [docs/SETUP-FOR-AGENTS.md](docs/SETUP-FOR-AGENTS.md). Its first three steps change none of the user's agent settings: look at the computer, say what would change, and let the user choose.

## Which agents

No agent is the main one. The rules are written once; use one agent, or several side by side, and change your mind later.

| Agent | You get | Stop before a dangerous command | You need |
|---|---|---|---|
| Antigravity | rules, project notes, helpers | yes, with the add-on [guard](expansions/guard/README.md) | a Google account |
| Claude Code | rules, project notes, helpers | yes, if you take the offered settings | a Claude plan |
| Codex | rules, project notes, helpers on the model of your chat | yes, with the add-on [guard](expansions/guard/README.md) | a ChatGPT plan |
| Local model (Ollama and Pi) | short rules, project notes | asks before every action | a graphics card with 4 GB or more |
| Any other agent | rules, project notes | only by the rules | it reads a rules file (`.md`) |

- **Helpers** save your limits: a cheaper model searches and reads long logs, the strongest one gives a second opinion on hard decisions.
- **Local model:** free, works without internet, your files stay with you. On 4 GB it can do small tasks only. An agent you already have sets it up (say "help me choose a local model"), or you do it [by hand](docs/LOCAL-ONLY.md).
- **Any other agent:** name its rules file in your settings and it gets the same rules ([how](docs/REFERENCE.md#any-other-agent)).

## What you get: your own setup, in one picture

![An example of the picture: three agents with the models of their helpers, all of them stopping before danger; below them the core of the playbook, the add-ons that are on, the user's own add-on, skills and rules, what is connected and by whom it was made, and what runs by itself when a chat opens, before a command, after an answer and once a week.](docs/images/setup-map.svg)

The playbook keeps such a map in the README of your private folder and redraws it after every change, with answers under it for the day you have forgotten what you set up: what runs by itself, what you can ask for, what else can be switched on, how to change something. This one is an example.

## Add-ons

Sixteen, all off at first. The agent offers the ones that fit you, or you ask for one by name. Something of your own, such as a copy to your cloud drive, [can be an add-on too](docs/REFERENCE.md#your-own-add-on): it stays in your private folder.

<details>
<summary><b>All add-ons and what they do</b></summary>
<br>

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

</details>

## What it cannot do

- Rules are text, and the agent can still slip. The stop in the table above holds the listed commands, such as a force-push or a merge; it guards against mistakes and is not a wall. Deleting files rests on the rules alone.
- Windows only. It is made for one person, a developer or a student, not for a team.
- It is young and changes often. Updates never install themselves: you see the difference first, and what you changed in your settings stays.

## More

- Is everything in order? `pwsh -File scripts/doctor.ps1` in the playbook folder says what works, what is broken and what is left for you. It changes nothing
- [How it all works](docs/REFERENCE.md): folders, roles, setup by hand, tuning, moving to a new computer
- [Optional modules](docs/optional-modules.md): a projects map, rules for cloud chats
- Something got in the way? [Write an issue](https://github.com/GredesCerber/agent-playbook/issues/new/choose), in any language

[MIT](LICENSE)
