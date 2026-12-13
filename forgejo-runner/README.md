# forgejo-runner

Forgejo Actions runners for [git.insuit.cz](https://git.insuit.cz). One folder per platform, each with its own
README, setup, tests and `make test`:

| Folder | Runs | Label | Where |
|--------|------|-------|-------|
| [`linux/`](linux/README.md) | Docker job containers | `ubuntu-latest`, a box's own name, `deploy` | the CI boxes (x86 Debian) |
| [`macos/`](macos/README.md) | jobs directly on a Mac: iOS and macOS builds | `macos` | a MacBook, later a Mac mini |

`make test` here runs every platform's checks. What holds for any runner (token scoping, registry auth, package
visibility) is in [CAVEATS.md](CAVEATS.md).

## Every runner

- **A job matches a runner by its labels**, and `runs-on` takes one name, never a GitHub-style list. An unmatched
  job queues for ever instead of failing, so a new platform's label is added next to the existing ones, never
  instead of them.
- **Register it for the narrowest scope that works**: the org or repo that needs it, not the instance. A host
  runner (no container, like `macos`) shares its user with every job it runs, so a job there can read the
  runner's own token.
- **The token and UUID live on the box only**, in a gitignored `config.yml`, never in this public repo.
- **Anything that decides gets a script and a test beside it**, run by that folder's `make test`.

## Adding a platform (Windows next)

1. A folder named for it, with a `README.md` (one-time setup, how to watch and stop jobs, what it cannot
   protect), a `config.example.yml` and a `Makefile` whose `test` target needs no machine of that kind.
2. Add the folder to the table above and to `test` in the [Makefile](Makefile).
3. The CI workflow in `.github/workflows/forgejo-runner-ci.yml` already runs `make test` here, so a new
   folder is checked without a change to it.
