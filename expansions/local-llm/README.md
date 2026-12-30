# Expansion: local-llm (Windows)

**Gives you:** one small question about many of your text files, answered on your own computer: sort notes by topic, pull dates or sums into a table. The files go to no cloud and cost no plan limits. Price: about 100 words of rules in every chat, about 7 GB of disk for Ollama and a small model, memory while the model runs, and answers with mistakes.

**Who needs this:** you have a folder of notes, letters or receipts that you do not want to send to a cloud, and one simple question about them. To save limits alone it is not worth the disk: a cheap cloud model does such work too.

**Check first:** `pwsh -File expansions/local-llm/local.ps1 -Check` says what is ready, what is missing and how much memory and disk is free. It installs and downloads nothing.

**Not tried with a live model yet.** The script is tested against a stand-in for Ollama. Nobody has measured speed or quality.

It uses [Ollama](https://ollama.com), which runs in the background and starts at login (switch that off in Task Manager > Startup apps). It needs Windows 10 22H2 or newer. NVIDIA needs driver 551.61 or newer. A model bigger than the free video memory runs partly on the slower processor, so with 4 GB take one of 2 to 3 GB. More context needs more memory. `ollama ps` shows under PROCESSOR how much of a loaded model is on the graphics card.

**What happens:**

From the playbook folder, in PowerShell 7.5 or later, try one of these with your own paths and a name from `-Check`.

```powershell
$local = './expansions/local-llm/local.ps1'

& $local -Ask "What kind of document is this?" -Files './notes/*.txt' `
    -Labels bill,letter,receipt -Model qwen3.5:2b -Out "$HOME/kinds.jsonl"

& $local -Ask "What is the payment date?" -Files './notes/*.txt' `
    -Schema './date.json' -Model qwen3.5:2b -Out "$HOME/dates.jsonl"

& $local -Ask "What is this about?" -Files './notes/*.txt','./letters/*.txt' `
    -Model qwen3.5:2b -Out "$HOME/lines.jsonl"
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

**What it cannot do:**

- If the agent reads a private file itself, it has already sent the text to its cloud. The question, labels and schema go through the agent too. Keep private details out of them.
- The agent opens the answers only when you say it may. That is a rule, not a lock. The answers and paths can be private. If `OLLAMA_DEBUG_LOG_REQUESTS` is set, Ollama also writes requests to a temporary folder.
- Keys and `.env*` stay forbidden even locally. The script goes by the file name, so `.env.example` is refused too. A secret inside an ordinary text file can still go in.
- The script skips empty, binary and oversized files. It expects UTF-8. The size estimate can be wrong. A cut answer or invalid JSON counts as a failure.
- The prompt tells the model to treat the file as data. A text written to mislead it can still succeed.
- Avoid code, reviews, decisions, knowledge questions and long texts. Spot-check a sample. Never use this to remove personal data before sending text to a cloud. Its output proves nothing about the text.
- It does not know about other programs that copy a folder to a cloud, and it does not look behind a drive letter made with `subst`. Choose another folder for `-Out`.

Running a whole agent on a local model is another use of Ollama. Its docs ask for at least 64k tokens of context there, which needs more memory than a weak laptop can spare.

**Adds:** `rules.md` for all agents. No hooks and no settings.

**Switch on:**
1. `-Check`, and what it asks for, each after the user's yes: `OllamaSetup.exe` from ollama.com/download (at least 4 GB, no administrator) and one small model, for example `ollama pull qwen3.5:2b` (2.7 GB).
2. With the user's agreement, set `OLLAMA_NO_CLOUD=1` for Ollama or set `disable_ollama_cloud` to `true` in `~/.ollama/server.json`. Restart Ollama. Run `-Check` again.
3. `pwsh -File scripts/expansion.ps1 enable local-llm`, then `pwsh -File scripts/deploy-instructions.ps1`.
