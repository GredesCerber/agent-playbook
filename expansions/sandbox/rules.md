## Sandbox

- Before you run code or a program that neither the user nor this project wrote (a stranger's repository, a downloaded script or installer), run it in the sandbox first: `pwsh -File <playbook clone>/expansions/sandbox/sandbox.ps1` (its first lines explain the options, `-Check` says what is ready). `-In linux` is quick; `-In windows` is for Windows programs, installers and anything you distrust.
- Before you tell the user that a project of theirs is ready for other people, offer to start it on a bare system (`-In linux -Clean`, or `-In windows` for a Windows program): it shows what the README forgot to name.
- It does not replace the user's "yes" for a download or an install, and a quiet run there is no proof that the program is safe. Files that come out of it are still a stranger's.
