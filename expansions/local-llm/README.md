# Expansion: local-llm (Windows)

**Gives you:** your agent helps you choose a model that runs on your own computer, tries it with you and writes the result into your private config. From then on Claude Code, Codex and Antigravity know what you use and how. Price: about 130 words of rules in every chat, 7 to 10 GB of disk, and answers with more mistakes than a cloud model makes.

**Who needs this:** you want a coding agent that works without internet and without plan limits for small tasks, or have files that must not go to a cloud. For real work on a large project it is no replacement.

**Check first:** a graphics card with 4 GB of its own memory or more, and 10 GB of free disk. Without such a card the answers take minutes.

**How it works:** the agent looks for `my/local-llm/README.md` in your config folder.
- **It is there:** the agent uses the solution written in it.
- **It is not:** the agent goes through `choose.md` with you: what for, what the computer can do, one engine, one harness (the program that turns a model into an agent), one model, a trial on invented files. Then it writes the file. "Not worth it on this computer" is a result too.

The expansion prescribes no program, and nothing is installed without your yes to the name and the size.

**What to expect** (one laptop with 4 GB of video memory, 2026-12-30, Ollama + Pi + `qwen3.5:4b`, about 45 tokens a second): small coding tasks 16 of 19 solved, most in 20 to 80 seconds. A small change in a 640-line file: 2 of 6 exactly as asked, and three times it said "done" although the result was not what was asked. Always check with tests.

**Adds:** `rules.md` for all agents, so that they know your local model. No hooks and no settings.

**No other agent at hand?** Set it up [by hand](../../docs/LOCAL-ONLY.md).

**Switch on:** `pwsh -File scripts/expansion.ps1 enable local-llm`, then `pwsh -File scripts/deploy-instructions.ps1`, then tell your agent in a new chat: "help me choose a local model".

## Ready parts for Ollama and Pi: `pi/`

If the choice falls on [Ollama](https://ollama.com) and [Pi](https://pi.dev), the agent copies this folder to `my/local-llm/`, and you change it there.
- `start.ps1` starts Ollama and Pi in the current folder and stops at the end what it started (an Ollama that was already running stays). It refuses while Ollama's cloud is on.
- `gate.ts` is needed because Pi itself does not ask before it acts. It asks before every command and every change, closes key files and `.env`, and sends text only to a model on this computer. If it does not load, Pi has no tools at all.
- `settings.json` and `models.json`.
- The rules come from the playbook like those of the other agents, only shorter, because the full ones fill a small memory: `instructions/local/AGENTS.md`, your `my/setup.md` and `my/rules.local.md`. Write them with `pwsh -File scripts/deploy-instructions.ps1 -Target local`, once now and after a change; later installs renew them by themselves.

**The gate is not a sandbox.** It stops accidents of a weak model. A command you approve can do anything you can, and it recognises key files by their usual names only. Pi keeps your conversations in `~/.pi/local-llm/sessions`. Its command `/share` uploads one to the internet: the gate does not stop what you type yourself.

## One question about many private files: `local.ps1`

No agent, only a script: it reads the files, asks the local model about each and writes the answers to a file. Your cloud agent sees counts, not texts. Needs Ollama running with its cloud off; `pwsh -File expansions/local-llm/local.ps1 -Check` says what is missing.

From the playbook folder, in PowerShell 7.5 or later, try one of these with your own paths and a name from `-Check`.

```powershell
$local = './expansions/local-llm/local.ps1'

& $local -Ask "What kind of document is this?" -Files './notes/*.txt' `
    -Labels bill,letter,receipt -Model local-agent -Out "$HOME/kinds.jsonl"

& $local -Ask "What is the payment date?" -Files './notes/*.txt' `
    -Schema './date.json' -Model local-agent -Out "$HOME/dates.jsonl"

& $local -Ask "What is this about?" -Files './notes/*.txt','./letters/*.txt' `
    -Model local-agent -Out "$HOME/lines.jsonl"
```

For the second example, `date.json` could hold this.

```json
{
  "type": "object",
  "properties": { "date": { "type": ["string", "null"] } },
  "required": ["date"],
  "additionalProperties": false
}
```

The agent passes paths; `*` and `?` work in the last part of a path only. The script reads the files and asks once per file. It connects only to `127.0.0.1`, without a proxy or redirects. It ignores `OLLAMA_HOST`. A model with a cloud tag can run remotely even at this address, so the script checks both the server and the model before sending text.

`-Labels` builds a schema and adds `unclear`. Without labels or a schema you get a short text answer. The defaults are `-Context 8192 -Port 11434 -TimeoutSec 300`. The size estimate allows two UTF-8 bytes per token, less the question, instructions, schema and 256 tokens for the answer.

Use a new output file in an existing folder on a disk of this computer. The script refuses network folders, git repositories (also when your whole home folder is one), OneDrive and the Google Drive disk. Each line is a JSON object with `file`, `ok` and either `answer` or `error`. For labels, look at `answer.label`. A failed file normally leaves the others running. A remote answer stops the run.

Exit 0 means the checks passed or every file got an answer. Exit 1 means a file failed. Exit 125 means a refusal, named as `refused_<why>` (for example `refused_cloud`, `refused_model`, `refused_git`, `refused_files` when one of the paths matches nothing), or a problem writing the results. Without `-Model` the script names the local choices. It never picks one for you.

What it cannot do:

- If the agent reads a private file itself, it has already sent the text to its cloud. The question, labels and schema go through the agent too. Keep private details out of them.
- The agent opens the answers only when you say it may. That is a rule, not a lock. The answers and paths can be private. If `OLLAMA_DEBUG_LOG_REQUESTS` is set, Ollama also writes requests to a temporary folder.
- Keys and `.env*` stay forbidden even locally. The script goes by the file name, so `.env.example` is refused too. A secret inside an ordinary text file can still go in.
- The script skips empty, binary and oversized files. It expects UTF-8. The size estimate can be wrong. A cut answer or invalid JSON counts as a failure.
- The prompt tells the model to treat the file as data. A text written to mislead it can still succeed.
- Avoid code, reviews, decisions, knowledge questions and long texts. Spot-check a sample. Never use this to remove personal data before sending text to a cloud. Its output proves nothing about the text.
- It does not know about other programs that copy a folder to a cloud, and it does not look behind a drive letter made with `subst`. Choose another folder for `-Out`.
