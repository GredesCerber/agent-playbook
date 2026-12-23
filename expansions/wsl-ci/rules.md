## Local CI in WSL

- During work, run the fast tests and the tests of the part you touched on Windows.
- Before pushing, or when GitHub Actions minutes run out, run the project's full CI once in WSL:
  - the command is `pwsh -File <playbook>/expansions/wsl-ci/ci-wsl.ps1`, run in the project;
  - it uses a clean copy of the commit, Linux and case-sensitive files, and Node from `.nvmrc`;
  - it runs the project's `scripts/ci.sh`, the same script its GitHub workflow calls.
- Do not also run the full suite on Windows for the same commit.
- One heavy job at a time (full test suite, large build, emulator), across all chats you can see; check free memory first, and if it is short, wait and say so.
- Report the commit and the log path. A local pass is evidence, not a substitute for the release check.
- A project without `scripts/ci.sh` gets one first.
- The WSL toolchain comes from `wsl-setup.ps1` in the same folder. It is safe to rerun, `-Check` reports and `-Update` upgrades.
- Never set up passwordless sudo for it.
