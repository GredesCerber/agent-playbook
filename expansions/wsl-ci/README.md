# Expansion: local CI in WSL

**Gives you:** you find out that a project fails on Linux before you send it, not after, and spend no GitHub minutes. Price: Ubuntu inside Windows (several GB) and one setup.

**Who needs this:** your project's CI runs on Linux and you want to run it on your computer before you push.

**Check first:** do the last GitHub Actions runs start at all (`gh run list`), is there a Linux distribution (`wsl -l -v`), a `scripts/ci.sh`, and several GB of free disk?

Runs a project's full CI on a clean copy of a commit inside WSL before you push. You catch Linux-only failures, such as case-sensitive file names or a different Node version, without spending GitHub Actions minutes or waiting for a runner.

**Needs:** WSL with a Debian or Ubuntu distribution, and in each project a `scripts/ci.sh` that its GitHub workflow calls too, so local and remote checks cannot drift apart.

**Two scripts:**
- `wsl-setup.ps1` sets up the toolchain inside WSL:
  - build tools, git, curl, OpenSSL headers;
  - nvm at its latest release, plus rustup.

  Each step checks first, so it is safe to rerun. `-Check` reports what is installed and what is outdated; `-Update` upgrades everything; `-Tools node` or `-Tools rust` limits the languages. System packages go in through `wsl -u root`, which asks no password, so no passwordless sudo is ever set up.
- `ci-wsl.ps1`, run in a project, tests one commit:
  - it copies the commit into a clean worktree inside WSL, loads Node from `.nvmrc` and Rust from rustup, and runs `scripts/ci.sh`;
  - the log goes to `<work folder>\<project>\logs\`;
  - a green run deletes its worktree, and only the latest red one is kept for debugging;
  - uncommitted changes are never tested, and it says so.

**Adds:** `rules.md`, the "Local CI in WSL" rule for both agents. No hooks: you or the agent run it by hand.

**Switch on:**
1. If WSL is missing: in an administrator PowerShell, run `wsl --install -d Ubuntu`, restart, and open Ubuntu once to create your user.
2. `pwsh -File expansions/wsl-ci/wsl-setup.ps1`.
3. `pwsh -File scripts/expansion.ps1 enable wsl-ci`, then `pwsh -File scripts/deploy-instructions.ps1`.
