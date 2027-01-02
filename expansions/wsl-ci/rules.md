## Local CI in WSL

- During work, run the fast tests and the tests of the part you touched on Windows.
- The full CI of a public repository runs in GitHub Actions, for free: push the branch (a push to a public repository needs the user's "yes") and do not also run it here.
- For a private repository, or when Actions cannot be used, run it once in WSL before the push, unless the user's own rules name another place: `pwsh -File <playbook>/expansions/wsl-ci/ci-wsl.ps1` in the project. It takes a clean copy of the commit and runs the project's `scripts/ci.sh`, the script its GitHub workflow calls; a project without one gets it first.
- Do not also run the full suite on Windows for the same commit.
- One heavy job at a time (full test suite, large build, emulator), across all chats you can see; check free memory first, and if it is short, wait and say so.
- Report the commit and the log path. A local pass is evidence, not a substitute for the release check.
- The WSL tools come from `wsl-setup.ps1` in the same folder (`-Check`, `-Update`). Never set up passwordless sudo for it.
