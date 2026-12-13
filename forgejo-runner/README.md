# forgejo-runner

Forgejo Actions runners for [git.insuit.cz](https://git.insuit.cz). One folder per platform, each with its own
README, setup and tests:

| Folder | Runs | Where |
|--------|------|-------|
| [`linux/`](linux/README.md) | Docker job containers: `ubuntu-latest`, a box's own name, `deploy` | the CI boxes (x86 Debian) |
| [`macos/`](macos/README.md) | jobs directly on a Mac, label `macos`: iOS and macOS builds | a MacBook, later a Mac mini |

`make test` here runs both folders' checks.
