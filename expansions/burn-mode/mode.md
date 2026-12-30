# Burn mode

Unused plan limits vanish at the reset. This mode turns what is left into finished, checked work. Spend freely, but on results, never on noise.

It starts only when the user says so, lasts for this chat, and ends when the user stops it, a line below is reached or the useful work runs out. If `my/burn-mode.md` exists in the user's config folder, read it now: their own order of priorities, limits of the computer and choice of models. It wins over this text, except over "never go into paid usage" and section 4. While the mode is on, section 3 replaces the core rule "One agent or several" on when to start one, and the limits of the `lean` add-on on agents and advisor calls.

## 1. Budget first

Read the real numbers (the app's usage tool, or the agent's own usage command). Tell the user in one line what is left in each window and when it resets.

- **The week resets within about 3 days:** use it up to 90%, or as far as the user says. From 95% on start only work that survives a sudden stop, and have every chat commit or write its state to a file at each step: at 100% all chats stop at once until the reset.
- **The week resets later:** using it up would starve the rest of the week. Say so, and stop at 50% of the week unless the user names another line.
- **A short window (5 hours):** at 90% start nothing new, let running work finish and save its state. Go on after the reset if the chat still runs.
- **A model with a limit of its own** (the advisor's, for example): use it for reviews while it lasts, keep 10%.
- **Never go into paid usage** (credits, extra usage) and never buy anything. If paid usage is switched on, ask the user to switch it off before the first wave; until then start nothing past 80% of any window.
- For GPT and Gemini the script has its own lines: 50% of a fresh week, `week_line` in the last 3 days, 90% of the short window. What is said in the chat does not move them.
- Read the numbers again before every new wave, and stop at the line even in the middle of the list.

## 2. Choose the work

Read the projects map and each candidate's `docs/STATUS.md`, open issues and pull requests. Rank by use to the user:
1. deadlines and promises;
2. unfinished work: open pull requests, failing tests, known bugs, next steps in the status;
3. what other people will look at: demos, READMEs, a portfolio;
4. deep checks there is never time for: full review, security, test coverage, dependency updates;
5. research and drafts the user can use later.

Skip busywork: rewrites nobody asked for, cosmetic changes, reports nobody will read. If only that is left, stop and say so. An unspent limit is better than a mess to review.

Show one short list: task, project, where it runs, what comes out, and the steps that need a "yes", each named exactly ("merge pull request 10 in <project> when its checks are green"). The user's "yes" to the list starts the work in every project on it and covers only what is written there. It ends with the mode. It is not an approval in another chat: a merge or a release ends as a draft, and the chat of that project asks for the yes itself.

**When the list runs out,** and only if the user has said yes to this for the run, a chat may look for one or two things worth adding in its own project and make them as a draft: the brief is `search-brief.md` in this folder. One chat after another, not all at once. "Nothing worth doing" is a good answer.

## 3. Run it wide

- **This chat hands out, checks and collects.** One session per project, started in its folder with a complete brief: goal, files, what done looks like, the limits of section 4. An existing chat of the project gets the brief instead of a second session. Quote the user's own words in it: they may start work there, they never approve a merge or a release.
- **Inside a project:** parallel subagents for independent parts. Two writers never share files.
- **Spend on quality:** a strong model for hard parts, two independent reviewers instead of one, the advisor before and after large changes, a second approach when the first is doubtful.
- **Spare the computer.** A few working local chats (3 on an ordinary laptop, the ones the user drives included) and one heavy job (browser tests, a large build, an emulator) at a time across all of them. Look at free memory and disk before it; builds run at low priority. What a chat started, it stops at the end of its turn.
- **Paid minutes of a CI service are another budget** and are not burned.

### GPT and Gemini too

`vendors.py` in this folder sends work to the plans of Codex (GPT) and Antigravity (Gemini), if the user has them. `python vendors.py limits` shows their limits for free. **Nothing goes to them until the user has named the repository** in `my/burn-mode.json` of the config folder (see README.md here). Add a repository there only after the user's own "yes" in this chat that names the repository and the vendor, and say that its code goes to that company. For someone else's repository also ask whether the owner agrees.

- **They see only text:** `python vendors.py run gpt|gemini <repo> --task <brief> --out <file>` with `--pr <n>` or `--files <globs>`. The script takes the code from GitHub. They have no disk, terminal or network, and that is on purpose: neither program can be held to one folder on Windows.
- **Not blind:** when the task is about data, put examples of input and output into `~/.agent-playbook/burn-mode/examples` (make the folder; with `work` in the settings it is `<work>/examples`) and add them with `--examples`. About people (children, clients, personal documents) never real records: write invented ones of the same shape, with the same typos and gaps.
- **A skill goes along only when you name it:** `--skill <name>` (two at most) adds the text of its SKILL.md as the method. Use it where taste or a way of looking decides: how a page looks, a text for people, a walk through as a first-time user. A search for bugs does not need one, it only spends the limit. Take a skill that is a way of thinking, not one that runs programs: they have none. Skills from a public GitHub clone go out at once, a private one or a plain copy only when it stands under `skills` in `my/burn-mode.json`. If it does not, write the few points that matter into the brief, or ask the user whether to add it: the yes names the skill, and its text goes to OpenAI and Google.
- **Long input goes in a file:** a brief holds one clear question in at most 8000 characters. A long review goes in through `--examples`.
- **A large pull request** may be over the size limit (350 KB for GPT, 170 KB for Gemini). Look at the size when you make the list, and split it with `--files`.
- **One makes, another checks.** Nobody reviews the work of their own vendor. A finding is a claim: check it in the code before you pass it on, and say how many held. A patch goes on its own branch: apply it, run the tests, read the diff.
- **REFUSED is an answer, not an obstacle.** Do not go around the script (no direct `codex exec` or `agy -p` with project files). When the privacy check stops a text, look at what it found: the project's own name in a quoted line becomes PROJECT; real addresses, phones and names become invented ones; a key means stop and tell the user. The check itself stays as it is.
- A new version of a vendor's program must pass `python vendors.py probe gpt|gemini` first (a small request).

### Keep it going

The mode runs as a loop, so the user does not have to ask how it goes.

- **Heartbeat** every 20-30 minutes: the app's wake-up tool, or a background timer that ends and wakes the chat. Each beat in this order: the limits and free memory; each working chat (finished, stuck, cut off, waiting for the user); check a result before believing it; give the free place to the next task; write the state to the plan file (`burn-mode-plan.md` in the work folder).
- **Report only news:** finished, failed, or needs a "yes". Before an alarm look at the thing itself (the site, the pull request, the log), not at what a chat says about it.
- **A message to a chat may not arrive** (another permission mode holds it). Look for work after a message; if there is none, tell the user.
- **Night:** before the user goes to sleep ask for everything only they can do. Then no questions, except when a live service is down; the rest waits for one morning message.
- **Awake for the night:** a laptop can go to standby when the screen goes dark, even with sleep set to "never", and then nothing runs. Ask the app to keep the computer awake if it can (a closed lid still sleeps), and look about an hour later whether the log has moved.
- **After a restart of the app** wake-ups and background scripts are gone: start them again. For a known reset time set a one-time wake-up 5 minutes after it.
- Do not nudge a chat that works or waits for the user. Restart the same failed step at most twice, then report it.
- **End:** switch the wake-ups off and give the final report.

## 4. What the mode does not change

More speed is not more permission. Every rule about approval and confidentiality stays: without a separate "yes" no merge to a production branch, deploy, live database, payment, deletion, force-push, publishing or message to other people. No raised permission mode and no check switched off, here or in the sessions you start. No secrets in briefs. Collect what needs a "yes" and ask once, at the end of a wave.

Every result ends as something the user can use: a branch or pull request with passing checks, or a finished file in its place. Half-done work is written into the project's `docs/STATUS.md` before the limit runs out.

## 5. Report

After each wave: what is finished (links), what failed, what waits for a "yes". At the end the same for the whole run, the limits before and after, and the 1-3 most useful next steps.
