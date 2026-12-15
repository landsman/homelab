# forgejo-runner on macOS (iOS and macOS builds)

A macOS job cannot run in Docker, so this runner is the `forgejo-runner` binary on a
Mac, as a LaunchDaemon (this folder). Label `macos`, `capacity: 1`; a workflow asks for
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
`daemon.plist` says how to keep it awake.

One-time, as the Mac's owner:

1. `brew install forgejo-runner node` (node: JavaScript actions such as `checkout`). Do not
   also run `brew services start forgejo-runner`: that starts a second runner as you.
2. Xcode installed, then `sudo xcodebuild -license accept && sudo xcodebuild -runFirstLaunch`.
   Both are machine-wide, and so is `xcode-select -p`, which must point at Xcode and not at the
   command line tools. A simulator runtime a job needs is also installed once, for the Mac.
   `setup` runs `-runFirstLaunch` itself when `xcodebuild -checkFirstLaunchStatus` says it is missing, but never
   accepts the license. A job fails with "xcodebuild failed to load a required plug-in" until it has run, and
   again after every Xcode update, so run `setup` again then.
3. Forgejo UI → Settings → Actions → Runners → Create new runner (the org that releases).
4. `sudo ./install.sh setup` creates the user and its `config.yml` from the example,
   and stops, asking you to fill in the UUID and token.
5. `./install.sh shell`, then `vi -u NONE ~/forgejo-runner/config.yml`, fill them in,
   `exit`, and run `sudo ./install.sh setup` again. The runner shows online in the
   Forgejo UI. macOS may announce a new background item; if it is switched off in System
   Settings → Login Items, the daemon does not start.

`setup` also keeps the log at `/Library/Logs/forgejo-macos-runner/runner.log`, which the
runner user can write but not replace and which you can read without sudo, rotates it
(`/etc/newsyslog.d`), and refuses SSH logins for the runner user
(`/etc/ssh/sshd_config.d`), so a key a job plants in its home opens nothing.

Watch and stop jobs from your own user. A job is any process of the runner user without a
terminal, so a helper a job detached counts too, and your own `sudo` shell does not.
`./install.sh jobs` lists them, `watch` refreshes it every 2 s, and
`sudo ./install.sh kill` sends SIGTERM to all of them; the runner stays up and the
workflow reports a failure. `top -U forgejo-macos-runner` is the full-screen view.
Cancelling the run in the Forgejo UI is the gentler way to stop one job.

`sudo ./install.sh pause` keeps jobs away while you use Xcode yourself. It refuses while
one runs, and it lasts until the next reboot: the daemon file stays installed and starts again at
boot. `resume` brings the runner back. `setup` refuses while a job runs, too.

Reaching it from another machine: SSH into your own user on the Mac, then use the runner
user through `sudo`. The runner user has a random password nobody knows and SSH is refused for
it. Use `shell` and not `sudo -iu`: a job can write that user's dotfiles, and `shell` starts
without them.

```sh
ssh <you>@<mac>                      # over the tailnet; needs Remote Login on, and your key in ~/.ssh/authorized_keys
cd <this checkout>/forgejo-runner/macos
./install.sh jobs              # from your own user
./install.sh shell             # a shell as the runner user (asks for your password), for btop or ls ~
```

UI tests belong on your own user: they need a GUI session, which the runner user never has.

Not covered yet: signing. The runner user has no login keychain and a daemon cannot create one
interactively, so a job makes a temporary keychain, imports the certificate from a Forgejo
secret and deletes it after, or signs with an App Store Connect API key. A certificate is never
installed on the runner user, and never in this repo.

`sudo ./install.sh remove` stops the daemon and takes its files out; the user and its home stay.

`make test` here shellchecks the script and runs its test; the Linux boxes are in [../linux](../linux/README.md).
