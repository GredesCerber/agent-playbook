## ECC agents (Claude Code)

In Claude Code, when the ECC plugin's `ecc:*` agents are available: for a language review or a failing build, prefer the matching ECC agent (`ecc:<language>-reviewer`, `ecc:<language>-build-resolver`, `ecc:security-reviewer`) over `general-purpose`; use `general-purpose` with model `sonnet` when none fits. Use an ECC skill only when the task matches its description.
