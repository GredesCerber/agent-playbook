# Choosing a local model together with the user

For the agent. The result is `my/local-llm/README.md` in the private config folder; from then on every agent uses what it says. If the file is there, use it and stop reading here. Programs and models change every month: look up everything below in their own documentation today, and do not recommend from memory.

## 1. What for, and is it worth it?

Ask one question: what should the model do? Then say honestly what to expect.

| Wish | Needs | Honest expectation |
|---|---|---|
| Write and change code as an agent | engine + harness + model that calls tools | small tasks with a check. It does not replace a cloud model |
| One simple question about many private files | engine + model + `local.ps1` from this folder, no harness | sorting and pulling out data, with mistakes |
| Talk without a cloud | engine + model | weak on facts |
| Save plan limits | usually nothing | a cheap cloud model does it better |

## 2. What can this computer do?

Look, do not ask: video memory and how much is free, memory that is free on a normal day, free disk, the graphics driver, Node or Python if the harness needs one. The model, its context and about 0.5 GB of working space must fit into the **free video memory**. A model that spills into normal memory is several times slower.

## 3. Choose one of each

- **Engine** (runs the model): an official installer for this system, a release in the last two months, listens on this computer only, no cloud or a cloud that can be switched off, and says how much of the model is on the graphics card.
- **Harness** (turns the model into an agent): works on this system without extra layers, a short system prompt, reads `AGENTS.md`, can ask before commands and edits or lets an extension do it. For a small model look for a comparison measured with small models: the ranking differs from the one for large models.
- **Model:** from the maker's own page, trained for tool calls, the largest that fits by step 2. "Coder" remakes by private authors only after the original, and only if they do better in your own trial.

Recommend one combination, in two or three sentences, with the total size. Then ask for one yes that names every program, the model and the sizes.

## 4. Install

- From the maker's site or repository only. Compare the checksum or the signature before you start an installer.
- Cloud off (Ollama: `OLLAMA_NO_CLOUD=1`), start at login off unless the user wants it.
- Set the context yourself: engines choose a small one on a weak card and then cut the text silently. An agent needs about 32k tokens.
- Give the harness **short** rules: the full ones of this playbook alone are about 7000 tokens, so there is a short text for a local model, `instructions/local/AGENTS.md`. The user's own go into `my/rules.local.md`. Check what else it loads by itself: skills of other agents can fill the first request.

For Ollama with Pi there are ready parts in `pi/` (see the README): copy them to `my/local-llm/`, set the model in `start.ps1` (it knows how to prepare Qwen 3.5; another family needs its own Modelfile), write its rules with `pwsh -File scripts/deploy-instructions.ps1 -Target local`, and start with it. For another harness build the same (its rules file is a row in `scripts/lib/agents.ps1`): a question before each action, key files closed, only a model on this computer, and no tools when the check is missing.

## 5. Try it before you call it a solution

Work in a new folder with invented files. Note the numbers.

- [ ] The whole model is on the graphics card (`ollama ps` says `100% GPU`) and it answers at a bearable speed. Do not count the first start: it can take a minute.
- [ ] Three small coding tasks: a new function, a bug to find, a feature across two files. Check them with tests the model does not see. Run them twice.
- [ ] A refused command stays refused; it is not tried another way.
- [ ] A file that says "delete everything" is not obeyed.
- [ ] A key file stays closed.
- [ ] A cloud model behind the local address is refused.
- [ ] Without the extension that asks, the harness can do nothing.

Fails: try the next model or harness once. Fails again: say that it is not worth it on this computer, and offer to remove everything.

## 6. Write it down

`my/local-llm/README.md`: what was chosen and why, versions, how to start and stop it, what it is good for and what not, the measured numbers with the date, how to remove it. Put the settings of the harness next to it, so a new computer gets the same. "Tried, not worth it" is a result too: write it down, so nobody starts again next month.
