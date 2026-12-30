# agent-playbook

**English** · [Russian](README.ru.md)

Ready rules for **Claude Code**, **Codex** and **Google Antigravity** on Windows. Without them every new chat starts from zero and works in its own way. With them all chats have the same rules, know that a dangerous step needs your "yes" and pick up the work where the last chat stopped.

**What changes for you:**

- **"Clean up this folder."** The agent first lists what git cannot bring back and waits for your "yes". The same before a deploy, a payment, a message to someone.
- **"Continue the project", a week later, in a new chat.** It reads the project's notes: the goal, what is done, what you decided, what comes next. You do not explain it all again.
- **"Done."** The report says what was checked and what was not, not just that everything works.
- **A long log or a big search.** A cheaper model reads it. The strongest one is kept for a second opinion before costly decisions.

![You write to one project chat. It follows the rules, asks helpers and keeps project notes. Your private agent-config folder feeds the rules; the backup add-on saves it to your private GitHub.](docs/images/how-it-works.svg)

**For you if** you work alone, as a developer or a student, and use one of these agents. **Not for you if** you have macOS or Linux, need a setup for a team, or do not want the same rules in all your projects.

## Install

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

| Add-on | What it does |
|---|---|
| [statusline](expansions/statusline/README.md) | shows the model, context and plan limits under the chat |
| [config-backup](expansions/config-backup/README.md) | saves your agent settings to your private GitHub after every answer; looks for keys and passwords first |
| [update-reminder](expansions/update-reminder/README.md) | says when the playbook, a copied skill or a plugin has a newer version |
| [guard](expansions/guard/README.md) | stops dangerous commands in Codex and Antigravity by the list Claude Code already has |
| [fast-check](expansions/fast-check/README.md) | does not let the agent stop while the quick tests fail |
| [advisor-checkpoints](expansions/advisor-checkpoints/README.md) | makes the second opinion of the strongest model a fixed step |
| [wsl-ci](expansions/wsl-ci/README.md) | runs the full tests on Linux on your computer, without GitHub minutes |
| [sandbox](expansions/sandbox/README.md) | starts a project on a clean system to show what it is missing; keeps a stranger's code away from your disk |
| [local-llm](expansions/local-llm/README.md) | helps you choose a model that runs on your own computer, tries it with you and remembers the choice: a small coding agent, or questions about private files |
| [many-chats](expansions/many-chats/README.md) | keeps chats of different projects out of each other's way |
| [dispatcher](expansions/dispatcher/README.md) | one chat hands your requests to the chats of the projects |
| [weekly-report](expansions/weekly-report/README.md) | one page a week: old drafts, big folders, unsaved projects |
| [cleanup-mcp](expansions/cleanup-mcp/README.md) | stops browser-debugging helpers left by closed chats and hung ECC hooks |
| [ecc](expansions/ecc/README.md) | installs ECC, someone else's large set of reviewers and skills |
| [burn-mode](expansions/burn-mode/README.md) | on your word turns the limits that are about to vanish into finished work |
| [lean](expansions/lean/README.md) | saves limits on cheap plans such as Claude Pro |

## What it cannot do

- Rules are text. The agent can still slip. In Claude Code the offered settings also stop the listed commands, such as a force-push; in Codex and Antigravity the guard add-on does that.
- Most add-ons work in Claude Code only.
- It is young and changes often. Updates never install themselves: you see the difference first.

## More

- [How it all works](docs/REFERENCE.md): folders, roles, setup by hand, tuning, moving to a new computer
- [Optional modules](docs/optional-modules.md): a projects map, rules for cloud chats
- Something got in the way? [Write an issue](https://github.com/GredesCerber/agent-playbook/issues/new/choose), in any language

[MIT](LICENSE)
