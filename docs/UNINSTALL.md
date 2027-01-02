# Going back: uninstalling agent-playbook

There is no uninstall script. This guide is written so that you can give it to your agent:

> Remove agent-playbook from this computer, following docs/UNINSTALL.md in the playbook clone. Show me the list of files first and wait for my yes before you delete or replace anything.

**For the agent:** go in order. Show what you found before you change it. Delete or replace only after the user's yes. Keep the config folder and the clone until the end: the earlier steps need both.

Commands are for PowerShell 7 and are run in the playbook clone.

## 0. Find the two folders

```powershell
Get-Content "$HOME\.agent-playbook\config.json"
```

`playbookDir` is the clone, `configDir` is your private config folder. If you moved the clone, run the commands from where it is now.

## 1. Switch the expansions off

Do this first. It stops the hooks, so no backup or check runs while files are being removed.

```powershell
pwsh -File scripts/expansion.ps1 list
pwsh -File scripts/expansion.ps1 disable <name> -DryRun
pwsh -File scripts/expansion.ps1 disable <name>
```

Repeat for every line marked `[on]`. `disable` removes the expansion's hooks from `~/.claude/settings.json`, `~/.codex/hooks.json` and `~/.gemini/config/hooks.json`, also if you tuned them (the file from before is next to it as `.bak`). Of its other settings it removes what still equals the expansion's value and keeps what you changed (it prints `kept ...`).

Some expansions leave more behind:

| Expansion | Also do |
|---|---|
| weekly-report | `pwsh -File expansions/weekly-report/register.ps1 -Unregister` removes the scheduled task. Do this even if `list` shows it off. Old reports stay in `<work folder>\_report`, moved drafts in `<work folder>\_trash`. |
| ecc | `claude plugin uninstall ecc@ecc` removes the plugin's files. If you had ECC before the playbook, keep it: put your entries back from the settings copy (step 5). If there is no copy, set `enabledPlugins["ecc@ecc"]` back to `true` by hand (and your `ECC_HOOK_PROFILE`, if you had one) and do not run the uninstall command. |
| blotfolk (no longer an add-on) | If it was installed: close the app, delete `~/.agent-playbook/apps/blotfolk` and the shortcut `Blotfolk` on the desktop. Its small file with numbers stays in `%LOCALAPPDATA%\Blotfolk`. |
| config-backup | The private GitHub repository and the backup in it stay. See step 8. |
| cleanup-mcp | Its log is `~/.claude/cleanup-mcp.log`. |
| update-reminder | Delete `update-checked`, `sources-checked`, `plugins-told` and `skills-asked` in `~/.agent-playbook`. |
| burn-mode | Its log and examples are in `~/.agent-playbook/burn-mode` (or the folder named as `work` in `my/burn-mode.json`). |
| dispatcher | Delete the folder `dispatcher-chats` in `~/.agent-playbook`. |
| fast-check | Delete `~/.claude/stop-check.off` if you made it, and the `Edit(**/scripts/check.ps1)` entry in `permissions.ask` if you added it. |
| sandbox | Copies and logs are in `agent-sandbox` in your temp folder: delete it. The bare Ubuntu is `~/.local/share/agent-sandbox` inside WSL. Windows Sandbox, WSL and bubblewrap stay switched on. |
| local-llm | What you chose stays, and `my/local-llm/README.md` says how to remove it. For Ollama and Pi: Ollama in Windows Settings > Apps, the models in `~/.ollama`, `npm uninstall -g @earendil-works/pi-coding-agent`, the folder `~/.pi`, the user variable `OLLAMA_NO_CLOUD`. The answers of `local.ps1` are where you put them with `-Out`. |
| wsl-ci | The tools stay in WSL (nvm, rustup, apt packages), and so does `~/dev/work` there. Remove them only if nothing else uses them. |

## 2. Agents and skills

`install.ps1` records every agent and skill file it copied, with its hash. This lists them:

```powershell
$cfg = (Get-Content "$HOME\.agent-playbook\config.json" -Raw | ConvertFrom-Json).configDir
$records = Get-Content "$cfg\.deployed\playbook\installed.json" -Raw | ConvertFrom-Json
$records.PSObject.Properties | ForEach-Object {
    $file = $_.Name
    $state = if (-not (Test-Path -LiteralPath $file)) { 'gone' }
             elseif ((Get-FileHash -LiteralPath $file).Hash -eq $_.Value) { 'unchanged' }
             else { 'edited by you' }
    $own = if (Test-Path "$file.before-playbook-*") { '  (has your earlier copy)' }
    "$state  $file$own"
}
```

The files are in `~/.claude/agents`, `~/.codex/agents`, `~/.claude/skills`, `~/.agents/skills` and, for Antigravity, `~/.gemini/config/agents` and `~/.gemini/config/skills`.

- **Has your earlier copy:** you had your own file under this name. Copy the oldest `<name>.before-playbook-<date>` back over `<name>`.
- **Unchanged, no earlier copy:** delete it. Files that came from your `my/` are listed too; the originals stay in `my/`, so keep the installed copies of those you still want.
- **Edited by you:** decide for each one.

Then delete the skill folders that are left empty (after the `.bak` copies in them are gone, see step 6).

## 3. Global instructions

The files are `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/config/AGENTS.md`, for a local model `~/.pi/local-llm/AGENTS.md`, and the files on the "Other agents" line of `my/setup.md`. For each:

```powershell
Get-ChildItem "$HOME\.claude\CLAUDE.md*"   # the same for the others
```

1. If there are `.before-playbook-<date>` copies, take the oldest one whose first line does **not** start with `<!-- GENERATED by agent-playbook`. That is your own file from before. Copy it back over the original name.
2. If there is no such copy and the file starts with that line, delete the file. First look at `<name>.bak`: it holds the version before the last write, and if it does not start with that line, it may be your own file from an older install.
3. A file that does not start with that line is yours. Leave it.

Rules you added after installing are in `my/rules*.md`, not in the restored file. Copy over what you want to keep.

## 4. Starter folder

Its path is on the "Starter folder" line of `my/setup.md`. The setup writes `AGENTS.md` and `CLAUDE.md` there, but leaves your own file alone unless both `-StarterDir` and `-Force` were given; such a file has no copy next to it. The playbook's texts are `starter/<name>` in the clone, or `my/starter/<name>` in the config folder if you made your own. For each of the two files and its `.bak`:

1. If `<name>` has `.before-playbook-<date>` copies, copy the oldest one that is not the playbook's text back over `<name>`.
2. Otherwise delete the file only if its text is the same as the playbook's text.
3. If it differs, it may be your own or edited by you (or written by an older playbook version). Show it to the user and leave it unless they say otherwise.

Keep `CLAUDE.md` if the `AGENTS.md` it imports stays. Projects you created from that folder are yours and stay.

## 5. settings.json

`pwsh -File scripts/expansion.ps1 disable core` removes the offered settings that the playbook added and leaves what you had before (`-DryRun` shows it first). These rules work without the playbook, so consider keeping them: then skip this command.

In a setup from before 2027 they were merged by hand, and `list` shows `core` as off. Compare `~/.claude/settings.json` with `examples/settings.snippet.json`:

- `env.CLAUDE_CODE_SUBAGENT_MODEL`: if you had this setting before the setup, leave it (the setup keeps your value). Remove it only if the setup added it. The setup's entry in `my/DEVLOG.md` or your memory may tell; if unsure, ask the user.
- `permissions.ask` and `permissions.deny`: Claude Code asks before force pushes, `gh pr merge`, `gh repo delete`, `gh release create`, `npm publish`, `git reset --hard` and other commands that discard work, Vercel production deploys, `gh repo create --public` and `supabase db push` or `db reset`. It refuses outright to change a repository's visibility (`gh repo edit --visibility`) and to read `.env` files. These work without the playbook, so consider keeping them. Remove only the entries you do not want, and keep any you had before the setup.

If an expansion was enabled with `-Force`, your earlier values are in `settings.json.before-playbook-<date>`. Copy back the keys you need (for example `statusLine`), not the whole file: you may have changed other settings since. Check that the file still parses:

```powershell
Get-Content "$HOME\.claude\settings.json" -Raw | ConvertFrom-Json | Out-Null
```

## 6. Kept copies

Next to the files above there can be:

- `<name>.before-playbook-<date>`: your file as it was before the playbook or a `-Force` run replaced it.
- `<name>.bak`: the version before the last write.
- `<name>.from-backup`: only after a restore. It is the old computer's version of a file the restore did not replace. Merge what you need into `<name>`.

Delete them when you are sure you no longer need them. Restored settings, skills, commands, memory and `~/.codex/config.toml` are your own and stay.

## 7. The pointer and temporary files

Delete the folder `~/.agent-playbook` (the pointer to your two folders and the backup's notes). If fast-check was on, you can also delete `agent-playbook-stop-check` in your temp folder (`$env:TEMP`).

## 8. The private config folder

It is yours and holds personal data: your setup, rules, projects map, change log and, with config-backup, copies of your settings and Claude's notes about your projects, including their history in git.

- **Keep it** if you might come back. It does nothing by itself once the hooks are off. After cloning the playbook again, `scripts/init-config.ps1 -ConfigDir <folder>` picks it up and keeps your files.
- **Delete it** only yourself, when you are sure: this cannot be undone, unless you have a copy elsewhere.
- **The GitHub repository**, if you made one, is separate: delete it on github.com yourself if you no longer want it.

Never make the folder or the repository public, and do not move its files to public places.

## 9. The clone

Delete the playbook clone last. Then open a new chat, so the agent starts without the old instructions.

Your work and documents folders, and the `AGENTS.md` and `docs/STATUS.md` in your projects, are not touched by any of these steps.
