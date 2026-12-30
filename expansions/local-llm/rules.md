## Local model

- One simple question about many text files that are private (sort them by a list, pull out dates, sums or names, one line about each): offer `pwsh -File <playbook>/expansions/local-llm/local.ps1` (`-Check` first; its README explains the options).
- Give it the paths and do not read the files yourself: what you read goes to your cloud. Open the answers only if the user says so.
- It makes mistakes: have a sample checked. Not for code, reviews or decisions, never for keys or `.env`, and never to clean a text of personal data before it goes to a cloud.
