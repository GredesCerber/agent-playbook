# Expansion: burn mode

**Gives you:** you say "burn mode", and the limits of your plan that would vanish at the reset turn into finished work: open pull requests, failing tests, reviews nobody had time for. If you have them, the plans of GPT (Codex) and Gemini (Antigravity) help. Price: about 90 words of rules in every chat, and a lot of results to look through.

**Who needs this:** you pay for a plan with a weekly limit, often leave part of it unused, and have projects with unfinished work.

**Check first:** does the user have projects with a list of things to do? Without one the mode only makes busywork. For GPT and Gemini: are `codex` and `agy` installed and signed in with a plan (not an API key), are `gh` and Python 3.12 or later there?

It never starts by itself: only when you say so, for one chat, until you say stop.

**What stays as it was:** more speed is not more permission. A merge, a deploy, a payment, a deletion, publishing and messages still need your "yes". It never goes into paid usage.

**Adds:** the command `/burn-mode` (in Codex `$burn-mode`), a skill of a few lines that opens `mode.md`; saying "burn mode" does the same, and an agent does not start it by itself; and `rules.md` for all agents. No hooks and no settings. The order of work is in `mode.md`.

**Switch on:** `pwsh -File scripts/expansion.ps1 enable burn-mode`, then `pwsh -File scripts/install.ps1`. Off: `disable burn-mode`, then the same; the command goes too.

**Make it yours:** write `my/burn-mode.md` in your config folder: what comes first for you, how many chats your computer bears, which models to use, how far to go in the last days before the reset. The agent reads it after `mode.md`, and it wins.

## GPT and Gemini (Windows)

`vendors.py` sends them a question together with code from GitHub and brings back text. **At first nothing goes to anyone.** You name each repository yourself in `my/burn-mode.json` of your private config folder:

```json
{
  "owner": "your-github-name",
  "public": ["my-open-project"],
  "private": ["my-closed-project"],
  "others": {
    "their-project": { "owner": "a-friend", "vendors": ["gpt"], "permission": "the friend agreed on 2027-01-15" }
  }
}
```

A name in this list means: **the code of this repository goes to OpenAI or Google**, under the terms of your plan with them. Think of clients, employers and co-authors before you add one.

Optional: `week_line` (percent of the week to stop at in the last 3 days, 50-100, usually 90), `models` (`{"gpt": "...", "gemini": "..."}`, otherwise the program's own choice), `work` (folder for the log and the examples, usually `~/.agent-playbook/burn-mode`), `private_names` (words that must not appear in a question or an example) and `private_names_file` (the same from a JSON file in the config folder: `{"privateNames": [], "homePaths": []}`).

**Before the first use:** `python expansions/burn-mode/vendors.py probe gpt` (or `gemini`). It asks the program to read a test file in every way it can and refuses to work with it if one succeeds. The same after each new version.

**Skills:** GPT and Gemini do not see your skills in this mode; the agent adds one or two to a question with `--skill <name>`. Skills in a public repository work at once, if you have them as a clone from GitHub (plugins are) or they come with this playbook. A private skill, or a plain copy the script knows nothing about, is not sent until you name it: a skill can hold clients' names or how things work at your job. If yours holds nothing of the kind, name it freely:

```json
"skills": ["my-skill"]
```

Its text then goes to OpenAI and Google whenever the agent picks it, also after you change it. The check for keys, addresses, phone numbers and private names stays. Only the file `SKILL.md` goes along; the script names the files that do not.

**What the script refuses:** a repository that is not in the list, has another owner, was renamed, or stands under "public" and is not; your config folder as a repository, whatever the list says (from it only a skill you named goes out); keys, e-mail addresses and phone numbers in questions and examples; a closed repository with a key in the code that is sent; work past the stop line; a sign-in that is paid per use. One mistake in the settings file, and it refuses everything. Files named like `.env`, `*.pem` or `id_rsa` stay out of what is sent.

**What it cannot do:**
- It guards against mistakes of an eager agent and is not a lock: an agent that edits `my/burn-mode.json` can add a name. The rules forbid it without your "yes".
- It finds keys by their usual look and key files by their usual names. A password in the middle of the code, or a key in a file called `settings.txt`, goes out with the code. In your open repositories it does not look for keys at all: they are open.
- It reads the limits through interfaces of the two programs that are not promised to stay. When one changes, it refuses.
- Read the terms of your plans: whether they allow use through a script is between you and the vendor.
