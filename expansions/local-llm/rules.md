## Local model

- When the user wants a model on their own computer (as a coding agent, or for files that must not go to a cloud), read `my/local-llm/README.md` in the config folder and use the solution written there.
- No such file: no solution is chosen yet. Offer to choose one together by `<playbook>/expansions/local-llm/choose.md`. Install and download nothing without a yes that names the program, the model and the size.
- Do not read private files yourself in order to hand them over: what you read goes to your cloud. Give the local model the paths.
- A small model makes mistakes: check its code with tests, its answers with a sample. Never give it keys or `.env`, and never use it to clean a text of personal data for a cloud.
