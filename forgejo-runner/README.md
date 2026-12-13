# forgejo-runner

Forgejo Actions runner for [git.insuit.cz](https://git.insuit.cz), running on
`jesse.pollos` (x86 Debian 13) as a dedicated CI box. Job containers run natively
as `amd64`; cross-arch image builds fall back to QEMU.

The runner is a single container sharing the host Docker socket (`automount`),
so workflow jobs can run `docker buildx` against the box's own daemon — no dind.
It runs non-root (`1001`), reaching the socket via the host `docker` group gid.

## Actions come from this instance

`uses:` is resolved at the start of every job, before its first step, and there is
no runner-side cache for the fetched code. So a workflow with eight jobs made
about ten round trips to somebody else's server on every run, and one of them has
already timed out for no reason anyone could reconstruct afterwards.

The actions are mirrored under `tools-mirror` on `git.insuit.cz` and workflows
point there:

| Action | Origin | Fetched from |
|--------|--------|--------------|
| `checkout@v7` | `github.com/actions/checkout`, mirrored by `code.forgejo.org` | `git.insuit.cz/tools-mirror/checkout` |
| `upload-artifact@v5` | `code.forgejo.org/forgejo/upload-artifact` (a fork — see CAVEATS) | `git.insuit.cz/tools-mirror/upload-artifact` |

```yaml
- uses: https://git.insuit.cz/tools-mirror/checkout@v7
```

Worth being precise about what this buys, because the obvious phrasing is wrong:
the dependency was never on github.com or codeberg.org directly. Actions resolve
against `DEFAULT_ACTIONS_URL`, which is `data.forgejo.org` — Forgejo's own host —
and Codeberg carries Forgejo's *source*, not its actions. What the mirrors remove
is the dependency on that host. `git.insuit.cz` is still reached through
Cloudflare unless the next section is set up.

Two rules for adding another:

- **It has to be public on the instance.** The automatic token reads the
  repositories associated with the workflow, not an unrelated private one, and
  over the tailnet the runner fetches without any token (next section). A private
  mirror fails with an authentication error, not a helpful one. There is nothing
  to protect in a copy of a public action.
- **Check the tag resolves to the same commit as upstream** before pointing a
  workflow at the copy. `git ls-remote <mirror> <tag>` against the same on the
  origin; a mirror is a copy, and a copy can be wrong or stale.

Nothing else is mirrored, so a workflow reaching for an action not in that table
still goes out to the WAN. `actions/setup-java` and `jdx/mise-action` are not
mirrored *anywhere* — not even by Forgejo — which is why a JVM job installs its
toolchain with a script instead of an action.

## Fetching actions over the tailnet

`git.insuit.cz` is proxied by Cloudflare, so fetching the mirrors above leaves the
network, reaches an edge in Prague and comes back — for a Forgejo instance two
hops away, about ten times per eight-job run. A tag is fetched again every time,
even with the clone cached. It has already failed at the connect stage twice,
against two different hosts, which ruled the remote out and pointed at the path.

Set `FORGEJO_INTERNAL_URL` in `.env` to the box's **tailnet** name, with no
trailing slash:

    FORGEJO_INTERNAL_URL=https://nas.dog-macaroni.ts.net

`runner/git` is mounted over `git` in the runner container and rewrites
`https://git.insuit.cz/tools-mirror/` to that address for the runner's own
fetches. Leave the variable unset and it passes everything through.

The tailnet name rather than the LAN address and port, for three reasons:

- **The certificate is real.** Tailscale provisions a Let's Encrypt one for the
  `ts.net` name, so verification stays on and nothing needs a private CA or
  `insecure-registries`. The LAN side has no TLS listener at all — Forgejo
  publishes plain HTTP on 3000 and nothing on 443 — so that route meant sending
  fetches in the clear.
- **No address is hard-coded.** A box that moves, or a runner on another
  network, keeps working as long as both are on the tailnet.
- **It is the same door the deploy already uses.** The registry is published on
  that name for a harder reason — Cloudflare refuses a request body over 100 MiB
  and an image layer is one request — and the actions ride along on a second
  path. Both are in [`../forgejo/Makefile`](../forgejo/Makefile) as
  `SERVE_PATHS`, and nothing else on Forgejo is reachable there: `/`,
  `/user/login` and the API all answer `404`.

Only the mirrors are rewritten, not the whole instance. An action from another
owner on this Forgejo still goes through Cloudflare — slower, but it works,
where a rewrite of everything would turn it into a `404`.

**When the Pi is renamed, this line is the change.** `tailscale serve` publishes
on whatever the node is called, so the serving side needs nothing; the
certificate is reissued for the new name.

Why a wrapper and not `GIT_CONFIG_*` in `compose.yml`, which would need no file:

- **The action cache.** The runner keeps a bare clone of each action under
  `data/.cache/act` and reuses it only while `git remote get-url origin` equals
  the `uses:` URL. `get-url` applies `insteadOf`, so a rewrite in the environment
  makes every `uses:` clone from scratch, and overlapping jobs leave worktrees on
  disk that nothing removes. The wrapper skips that one command.
- **Host jobs.** A `self-hosted:host` job runs in this container and inherits its
  environment. Its checkout would be rewritten too, and `actions/checkout` scopes
  its token to `https://git.insuit.cz/`, so a private repository would fail on
  auth. The wrapper only touches calls that start with `--no-replace-objects`,
  which is how the runner invokes git and a checkout does not.

- **The instance is read, not written down.** The wrapper rewrites
  `<instance>/tools-mirror/`, the instance being the `url` under
  `server.connections.forgejo` in `runner/config.yml`, so the address lives in
  one place. With none found it rewrites nothing and says why on stderr, which
  the job's log shows only when that call fails.
- **A lock left behind.** A cancelled job's fetch is killed with SIGKILL (the
  runner kills the whole process group), so git cannot remove its lock, and
  every later job using that action failed on `Unable to create
  '…/shallow.lock': File exists` (walter, 2026-11-02: a lock from 11:59 still
  there at 15:08, no git running). The runner fetches one action from one job
  at a time, so only a killed git or git's own background gc can hold it. The
  wrapper waits on a lock a second at a time and removes it once it is older
  than `GIT_LOCK_STALE` (2) minutes; any other failure is passed on at once.
  `make test` runs `runner/git.test.sh`.

The runner scopes its job token to `https://git.insuit.cz/`, so it is not sent
to the tailnet name either — which is why a mirror has to be public. If a runner
upgrade changes how it calls git, the fetches go back through Cloudflare without
an error; the Forgejo log check below shows it, the runner-side one does not.

Check it on the box once the runner is up:

```sh
docker compose exec runner git --no-replace-objects ls-remote --get-url https://git.insuit.cz/tools-mirror/checkout
docker compose exec runner git --no-replace-objects ls-remote https://git.insuit.cz/tools-mirror/checkout v7
```

The first should print the tailnet address, which proves the wrapper is in
place. The second makes the fetch the runner makes: a sha means it works; a hang
means the origin is not reachable from this box, and the problem is not
Cloudflare.

Checked from both runners on 2026-09-30:
`git ls-remote https://nas.dog-macaroni.ts.net/tools-mirror/checkout v7.0.1`
resolves to `3d3c42e5aac5`, the commit the workflows pin.

Both commands call the wrapper by hand, so they prove it is in place, not that
the runner still goes through it. Real jobs show up on the Forgejo box, where
every fetch is logged with its source:

```sh
docker logs --since 24h forgejo 2>&1 | grep '/tools-mirror/.*info/refs' \
  | sed -E 's/.* for ([^ ]+):[0-9]+,.*/\1/' | sort | uniq -c
```

Every address should be a runner's tailnet one (`100.x`). The network's public
address in that list is a fetch that went through Cloudflare. A mirror pinned to
a commit the runner has already cached, like `upload-artifact`, is not fetched
at all and does not appear.

Checked on 2026-10-01: every mirror fetch since the switch came from the two
runners' tailnet addresses, none through Cloudflare.

## Job caches

A job container is fresh every run, so without help every JVM job downloads the
JDK again, every lint job fetches shellcheck, and Gradle re-resolves its whole
dependency graph. Two directories from this box are bind-mounted into every job
container to stop that:

| Mount | Holds |
|-------|-------|
| `cache/mise` → `/root/.local/share/mise` | the JDK (173 MB), shellcheck, oxipng |
| `cache/gradle` → `/root/.gradle` | Gradle's dependency cache and build cache |

`runner/config.example.yml` carries the real paths, so a fresh `make config`
already has them; `make prepare` creates the directories. The cache paths must
also appear in `container.valid_volumes` — that setting gates admin-set mounts
too, and drops anything it does not match without a word ([CAVEATS](CAVEATS.md)). The path matters
because the **host** daemon resolves these — the left-hand side is a path on this
box, not one inside the runner container — so `make cache` warns if this checkout
is not where the config expects it.

Measured on two fresh containers sharing one cache: installing the toolchain and
running shellcheck went from 12s to 4s, with 515 MB left in the mise mount. That
was a laptop, so the ratio is the number to trust, not the seconds — and Gradle
was not in the measurement, which makes it the larger unmeasured win.

**Not `actions/cache`.** The Actions cache server is unreachable from job
containers on this layout ([CAVEATS](CAVEATS.md)), so every round trip would
stall until it timed out, and it would be one more action to fetch over the
network path that is already the thing that fails.

The caches are shared by every job on this runner, concurrent ones included.
Gradle and mise both lock their own caches, so that is safe. It does mean jobs
can slow each other down, and that anything able to run here can read what the
others cached.

Worth knowing if you are porting a GitHub workflow: `gradle/actions/setup-gradle`
sets `cache-read-only` on non-default branches, and that does not need to come
across. It exists because the Actions cache stores one tarball per key, so
concurrent pull requests each save a snapshot and clobber each other. A shared
filesystem has no keys — Gradle's dependency cache is content-addressed and its
build cache is keyed by input hash.

## Caveats

Known limitations and gotchas of Forgejo's registry/package and Actions
behavior are collected in [CAVEATS.md](CAVEATS.md) — read it before wiring up
image CI on this instance.

## Setup on a fresh box

1. `make rsync` — asks for the box and pushes this dir (incl. the example
   config) to `<host>:forgejo-runner/`; `HOST=walter.pollos` skips the question
2. On the box, once: `make config` — copies `runner/config.example.yml` →
   `runner/config.yml` (existing config is kept)
3. Edit `runner/config.yml` on the box, filling the **UUID** and **Token** from
   Forgejo UI → **Settings → Actions → Runners → Create new runner**
   into `server.connections.forgejo` (`url` uses the publicly reachable
   `https://git.insuit.cz/`), and replacing `<box>` in `runner.labels` with the
   box's name — see [Labels](#labels).
4. `make prepare` — one-time: owns `data/` for uid `1001` and writes `.env`
   with the docker group gid
5. `make up`
6. Verify the runner shows **online** in the Forgejo UI.
7. One-time, for cross-arch image builds: `make qemu`

`runner/config.yml`, `.env` and `data/` are gitignored — the token and socket
gid never land in the public `homelab` repo.

## macOS runner (iOS and macOS builds)

A macOS job cannot run in Docker, so this runner is the `forgejo-runner` binary on a
Mac, as a LaunchDaemon (`macos/`). Label `macos`, `capacity: 1`; a workflow asks for
it with `runs-on: macos`.

**What it protects, and what it cannot.** Jobs run as a hidden, non-admin
`forgejo-macos-runner` user, not as the Mac's owner, so a job cannot read the owner's
files, login keychain or sessions. The daemon and every job share that one user, though,
so a job can read the runner's own `config.yml` (UUID and token), edit it, register a
runner of its own under the `macos` label and read the secrets of every job that asks for
that label, or leave a process behind that outlives its job. Registered for the whole
instance, any repo on it can do this. Register it for the one org that releases, and
revoke the token in Forgejo if the Mac is ever in doubt.

The daemon starts at boot and needs no login, so the account is never signed in and costs
no RAM beyond the jobs. With FileVault on, a reboot still waits at the disk unlock screen,
so nothing starts until someone unlocks it. Nothing keeps the Mac awake: it sleeps whenever
you let it, a running job is suspended or fails with it, and the runner is offline until the
Mac wakes. A job started during sleep waits in the queue. On an always-on Mac mini,
`macos/daemon.plist` says how to keep it awake.

One-time, as the Mac's owner:

1. `brew install forgejo-runner node` (node: JavaScript actions such as `checkout`). Do not
   also run `brew services start forgejo-runner`: that starts a second runner as you.
2. Xcode installed, then `sudo xcodebuild -license accept && sudo xcodebuild -runFirstLaunch`.
   Both are machine-wide, and so is `xcode-select -p`, which must point at Xcode and not at the
   command line tools. A simulator runtime a job needs is also installed once, for the Mac.
3. Forgejo UI → Settings → Actions → Runners → Create new runner (the org that releases).
4. `sudo ./macos/install.sh setup` creates the user and its `config.yml` from the example,
   and stops, asking you to fill in the UUID and token.
5. `./macos/install.sh shell`, then `vi -u NONE ~/forgejo-runner/config.yml`, fill them in,
   `exit`, and run `sudo ./macos/install.sh setup` again. The runner shows online in the
   Forgejo UI. macOS may announce a new background item; if it is switched off in System
   Settings → Login Items, the daemon does not start.

`setup` also keeps the log at `/Library/Logs/forgejo-macos-runner/runner.log`, which the
runner user can write but not replace and which you can read without sudo, rotates it
(`/etc/newsyslog.d`), and refuses SSH logins for the runner user
(`/etc/ssh/sshd_config.d`), so a key a job plants in its home opens nothing.

Watch and stop jobs from your own user. A job is any process of the runner user without a
terminal, so a helper a job detached counts too, and your own `sudo` shell does not.
`./macos/install.sh jobs` lists them, `watch` refreshes it every 2 s, and
`sudo ./macos/install.sh kill` sends SIGTERM to all of them; the runner stays up and the
workflow reports a failure. `top -U forgejo-macos-runner` is the full-screen view.
Cancelling the run in the Forgejo UI is the gentler way to stop one job.

`sudo ./macos/install.sh pause` keeps jobs away while you use Xcode yourself. It refuses while
one runs, and it lasts until the next reboot: the daemon file stays installed and starts again at
boot. `resume` brings the runner back. `setup` refuses while a job runs, too.

Reaching it from another machine: SSH into your own user on the Mac, then use the runner
user through `sudo`. The runner user has a random password nobody knows and SSH is refused for
it. Use `shell` and not `sudo -iu`: a job can write that user's dotfiles, and `shell` starts
without them.

```sh
ssh <you>@<mac>                      # over the tailnet; needs Remote Login on, and your key in ~/.ssh/authorized_keys
cd <this checkout>/forgejo-runner
./macos/install.sh jobs              # from your own user
./macos/install.sh shell             # a shell as the runner user (asks for your password), for btop or ls ~
```

UI tests belong on your own user: they need a GUI session, which the runner user never has.

Not covered yet: signing. The runner user has no login keychain and a daemon cannot create one
interactively, so a job makes a temporary keychain, imports the certificate from a Forgejo
secret and deletes it after, or signs with an App Store Connect API key. A certificate is never
installed on the runner user, and never in this repo.

`sudo ./macos/install.sh remove` stops the daemon and takes its files out; the user and its home stay.

## Deploy runner

Forgejo has no setting that lets a started run finish first: a job released by
`needs` goes behind everything already queued, so a burst of pull request runs
can hold a deploy between its jobs. `saul` therefore carries only `deploy` and
`saul`, with `capacity: 1`. A job matches a runner only if the runner has its
label, so nothing on `ubuntu-latest` can take this slot.

Setup is the same as above, with `make config-deploy` in step 2. Register it for
the organisation whose deploys it runs, and bring it online before a workflow asks
for `runs-on: deploy`: until then the job waits in the queue and does not fail.

## Operations

**A change in this folder reaches the boxes by `make deploy`**, which asks for
them (or `HOSTS="jesse.pollos walter.pollos"`) and per box:

1. copies the files git tracks here, and nothing else: `runner/config.yml` with
   its token, `.env`, `data/` and `cache/` are the box's own and never leave a
   checkout, whatever it holds;
2. waits until no job container runs (up to 30 minutes), then recreates the
   runner, so it mounts the files just copied;
3. compares the git wrapper inside the container with this checkout's, and
   fails that box when they differ.

A box that fails does not stop the others; the run names it at the end.

What it does not do:

- **Delete.** A file taken out of git stays on the box until someone removes
  it; copying never deletes, so a mistake in the list cannot take a box's own
  file with it. A file deleted in the checkout but not yet in git is skipped.
- **Close the race with a new job.** A job can still start between the "no job
  running" check and the recreate, and that one job fails. Waiting for idle
  makes the window seconds wide, not gone.
`deploy.sh` is the logic, `deploy.test.sh` its test, `make test` runs both.

`runner/config.yml` lives on the box only, so it is edited there, and read once
at startup: a change to it needs `make restart` on the box — `make up` will say
`Running` and do nothing.

```sh
make deploy                                            # this folder to the boxes, asks which
ssh jesse.pollos 'cd forgejo-runner && make restart'   # after editing that box's config
ssh jesse.pollos 'cd forgejo-runner && make logs'      # follow runner logs
ssh jesse.pollos 'cd forgejo-runner && make status'
```

## Disk

The box's disk fills with Docker data jobs leave behind: images pulled or built
for one run and build cache. On 2026-11-10 `walter` hit 0 bytes free (34 GB of
unused images, 21 GB of build cache) and every job failed at checkout with
`No space left on device`.

The `cleanup` service in `compose.yml` runs `cleanup.sh loop`. After every job,
once no job container runs, it checks the disk Docker writes to:

- under `CLEANUP_MIN_FREE` % free (40 by default, set per box in `.env`): stopped
  containers, build cache no build has used for a day, and images without a tag.
  Not images by age: Docker's `until` means *created* for an image, so an image
  built last week that the previous job ran would go;
- under `CLEANUP_CRITICAL_FREE` % (10): also every image and all build cache no
  container uses. The next jobs then start without cache and pull their images
  again, which is why this waits until a job might not even check out.

Volumes and the job caches (`cache/`, Gradle and mise) are left alone; those are
directories, not Docker data, and they are what keeps builds fast.

It acts once per job, not on a timer, looking every 10 s. A job shorter than
that can end unseen; the next one that is seen does the pass. `make cleanup`
runs one check now, `docker compose logs cleanup` says what each pass freed.

What it does not see or fix:

- **A `self-hosted` job** runs inside the runner container, not in a job
  container, so the box looks idle while it runs. A build it runs through the
  socket keeps the cache it is using, as BuildKit does not prune records in use,
  but may lose the rest. On 2026-11-11 one workflow used that label (a review
  job in the product repo, no builds).
- **Data that is not Docker's** on the same disk. On 2026-11-10 a web archive
  under `/home/ansible` held 97 GB on `walter` and kept it near 30 % free
  whatever Docker gave back. A box like that needs a lower `CLEANUP_MIN_FREE`,
  or the gentle pass runs after every job for nothing.

## Labels

| Label           | Execution              | Where a step actually runs                    |
|-----------------|------------------------|-----------------------------------------------|
| `ubuntu-latest` | Docker via host socket | `docker.gitea.com/runner-images:ubuntu-22.04` |
| `jesse`, `walter`, `saul` | Docker via host socket | the same image, on that box only  |
| `deploy`        | Docker via host socket | the same image, on `saul` only                |
| `self-hosted`   | `:host`                | *inside the runner container* — see below     |

**Use `ubuntu-latest` for everything.** The label image is the Gitea project's
runner image (built on the catthehacker `act` base, org-maintained and
version-pinned); `force_pull: true` keeps the job image refreshed. It carries
node, the docker client, make, curl, python3, sudo and apt.

**A box label is for the job that has to reach one box on purpose.** Each runner
also declares its own name, mapped to the same image. Everything under
`container:` — the cache mounts included — belongs to the runner, not to a label,
so a `runs-on: walter` job sees exactly the caches any other job on walter sees.
That is what it is for: the caches are directories on each box's own disk, so a
job that fills one (warming a Gradle dependency cache, say) has to run once per
box. On `ubuntu-latest` it lands on whichever runner polls first, keeps that box
warm, and never reaches the other — whose jobs then run cold with nothing
anywhere saying so.

Adding the label takes nothing away from `ubuntu-latest`. A runner matches when it
carries every label the job asks for, and labels the job does not name are
ignored — which is already why a job asking only for `ubuntu-latest` reaches a
runner that also declares `self-hosted`. So the line goes **next to**
`ubuntu-latest`; putting it there *instead* is the mistake, and it looks like
every workflow queueing with nothing failing. A label change is a config change:
`make restart`.

`self-hosted` is mapped `self-hosted:host`, and "host" does not mean this box.
It forks a shell from the runner *process*, and that process is itself a
container — so a step lands inside `forgejo/runner:13`, which is Alpine with git,
bash and coreutils and nothing else. No node, so no JavaScript action runs there
(`actions/checkout` fails with `Cannot find: node in PATH`); no docker client, no
make, no curl, no JDK. It is almost never what a workflow wants, and the name
suggests otherwise, which is how the mistake gets made.

Forgejo matches a job by `runnerLabels.IsSubset(job.RunsOn)`, so `runs-on` takes
**one** of these names and never a list. A GitHub-style
`runs-on: [self-hosted, linux, x64]` matches no runner here, and an unmatched job
queues indefinitely rather than failing — which is the worst way to find out.

Workflow-authoring gotchas that follow from this layout — the job container's
filesystem and network, which actions work, which CLIs do not — are in
[CAVEATS.md](CAVEATS.md).
