#!/usr/bin/env bash
# Sets up the macOS Forgejo runner as a LaunchDaemon that runs as a hidden, non-admin user, so it needs no login
# session and no GUI, and a job cannot read the owner's files or keychain.
#   sudo ./install.sh setup   check Xcode (runs its first-launch step), create the user, the files and the daemon;
#                             idempotent, refuses while a job runs
#   ./install.sh plist        print the daemon definition
#   sudo ./install.sh remove  stop the daemon and delete it; the user and its home stay
#   ./install.sh jobs         what the runner user runs besides the runner: processes without a terminal
#   ./install.sh watch        the same, refreshed every 2 s (Ctrl-C to leave)
#   ./install.sh shell        a shell as the runner user, without its startup files (jobs can write them)
#   sudo ./install.sh pause   stop the runner so no job starts; refuses while one is running; lasts until reboot
#   sudo ./install.sh resume  start it again
#   sudo ./install.sh kill    SIGTERM every job process, daemonised ones too; the runner stays up
set -euo pipefail

RUNNER_USER=${RUNNER_USER:-forgejo-macos-runner}
RUNNER_PROC=${RUNNER_PROC:-forgejo-runner}
LABEL=${LABEL:-local.forgejo-runner}
DAEMON=/Library/LaunchDaemons/$LABEL.plist
BIN=${BIN:-/opt/homebrew/bin/forgejo-runner}
HOME_DIR=/Users/$RUNNER_USER
DIR=$HOME_DIR/forgejo-runner
LOG_DIR=/Library/Logs/$RUNNER_USER
SSHD_DROPIN=/etc/ssh/sshd_config.d/100-$RUNNER_USER.conf
NEWSYSLOG=/etc/newsyslog.d/$LABEL.conf
here=$(cd "$(dirname "$0")" && pwd)

# Values go into sed and XML, so only plain characters are allowed.
[[ $RUNNER_USER =~ ^[a-z_][a-z0-9_-]{0,30}$ ]] || { echo "bad RUNNER_USER: $RUNNER_USER" >&2; exit 1; }
[[ $BIN =~ ^/[A-Za-z0-9._/+-]+$ ]] || { echo "bad BIN: $BIN" >&2; exit 1; }

render() { # <template>
  sed -e "s|@LABEL@|$LABEL|g" -e "s|@USER@|$RUNNER_USER|g" -e "s|@DIR@|$DIR|g" -e "s|@BIN@|$BIN|g" \
    -e "s|@HOME@|$HOME_DIR|g" -e "s|@LOG@|$LOG_DIR/runner.log|g" "$here/$1"
}
plist() { render daemon.plist; }

need_root() { [ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }; }
loaded() { launchctl print "system/$LABEL" >/dev/null 2>&1; }

wait_unloaded() { # bootout returns before the old instance is gone, and bootstrap fails while it still is
  for _ in $(seq 120); do loaded || return 0; sleep 0.5; done
  echo "the runner is still shutting down after 60 s" >&2
  exit 1
}

# The runner's own pid: launchd knows it exactly. Without root, the oldest process with its name.
runner_pid() {
  local p=''
  p=$(launchctl print "system/$LABEL" 2>/dev/null | awk '$1 == "pid" && $2 == "=" { print $3 }') || true
  [ -n "$p" ] || p=$(pgrep -o -u "$RUNNER_USER" -x "$RUNNER_PROC" 2>/dev/null) || true
  echo "$p"
}

# Reads `ps -o pid=,tty=,comm=` on stdin and prints the pids of processes without a terminal, except $1 (the runner).
# A job has no terminal; an owner's `sudo -u` shell has one, and must not count as a job. macOS starts its own agents
# (distnoted, cfprefsd, lsd, ...) for any user that runs anything, from these folders, and respawns them when killed.
select_jobs() { awk -v runner="$1" '$2 ~ /^\?/ && $1 != runner && $3 !~ /^\/(usr\/libexec|usr\/sbin|System)\// { print $1 }'; }

job_pids() {
  id "$RUNNER_USER" >/dev/null 2>&1 || return 0
  local snapshot
  snapshot=$(ps -u "$RUNNER_USER" -o pid=,tty=,comm=) || { echo "ps failed, cannot tell what runs" >&2; exit 1; }
  select_jobs "$(runner_pid)" <<<"$snapshot"
}

jobs_list() {
  local pids; pids=$(job_pids | paste -sd, -)
  [ -n "$pids" ] || { echo "no job running"; return 0; }
  ps -o pid,etime,%cpu,%mem,command -p "$pids" || true # one may exit between the two calls
}

# Stopping or restarting the runner takes a running job down with it.
refuse_when_busy() {
  [ -z "$(job_pids)" ] || { echo "a job is running, cancel it first (or: install.sh kill):" >&2; jobs_list >&2; exit 1; }
}

# xcodebuild fails a job with "failed to load a required plug-in" until its first-launch step has run, machine-wide,
# and again after an Xcode update. The license is not accepted here: that is a decision for the Mac's owner.
xcode_ready() {
  command -v xcodebuild >/dev/null || { echo "xcodebuild missing: install Xcode" >&2; exit 1; }
  case $(xcode-select -p) in *CommandLineTools*) echo "xcode-select points at the command line tools: sudo xcode-select -s /Applications/Xcode.app" >&2; exit 1 ;; esac
  ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1 || return 0
  echo "running xcodebuild -runFirstLaunch"
  xcodebuild -runFirstLaunch || { echo "it failed: accept the license first, sudo xcodebuild -license accept" >&2; exit 1; }
}

setup() {
  need_root
  xcode_ready
  [ -x "$BIN" ] || { echo "$BIN missing: brew install forgejo-runner node (as your own user)" >&2; exit 1; }
  if ! id "$RUNNER_USER" >/dev/null 2>&1; then
    # A random password nobody learns: the daemon never logs in, and you reach the user through sudo.
    sysadminctl -addUser "$RUNNER_USER" -fullName "Forgejo runner" -home "$HOME_DIR" -shell /bin/zsh \
      -password "$(openssl rand -base64 24)" >/dev/null
    id "$RUNNER_USER" >/dev/null || { echo "could not create user $RUNNER_USER" >&2; exit 1; }
  fi
  [ "$(id -u "$RUNNER_USER")" -ge 501 ] || { echo "$RUNNER_USER is a system account, pick another" >&2; exit 1; }
  ! dseditgroup -o checkmember -m "$RUNNER_USER" admin >/dev/null 2>&1 || { echo "$RUNNER_USER is an admin" >&2; exit 1; }
  dscl . create "/Users/$RUNNER_USER" IsHidden 1
  [ -d "$HOME_DIR" ] || createhomedir -c -u "$RUNNER_USER" >/dev/null

  # Nothing of the runner user's may run while root touches its folders: a job could swap one for a symlink.
  refuse_when_busy
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  wait_unloaded
  [ ! -L "$DIR" ] && [ ! -L "$DIR/config.yml" ] || { echo "$DIR holds a symlink, look at it before going on" >&2; exit 1; }
  install -d -o "$RUNNER_USER" -g staff -m 700 "$DIR"
  [ -f "$DIR/config.yml" ] || install -o "$RUNNER_USER" -g staff -m 600 "$here/config.example.yml" "$DIR/config.yml"
  if grep -qE '<(TOKEN|UUID)' "$DIR/config.yml"; then
    echo "fill in the UUID and token: ./install.sh shell, then vi -u NONE $DIR/config.yml; then run setup again" >&2
    exit 1
  fi

  # The log lives where the runner user cannot swap the file for a symlink.
  install -d -o root -g wheel -m 755 "$LOG_DIR"
  touch "$LOG_DIR/runner.log"
  chown "$RUNNER_USER:staff" "$LOG_DIR/runner.log"
  chmod 644 "$LOG_DIR/runner.log"
  render newsyslog.conf >"$NEWSYSLOG"
  # A job could add its own key to the runner user's authorized_keys, so ssh as that user is refused outright.
  install -d -m 755 "$(dirname "$SSHD_DROPIN")"
  echo "DenyUsers $RUNNER_USER" >"$SSHD_DROPIN"

  plist >"$DAEMON.new"
  chown root:wheel "$DAEMON.new"
  chmod 644 "$DAEMON.new"
  mv "$DAEMON.new" "$DAEMON"
  launchctl enable "system/$LABEL"
  launchctl bootstrap system "$DAEMON"
  echo "running, log: tail -f $LOG_DIR/runner.log"
}

remove() {
  need_root
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  rm -f "$DAEMON" "$NEWSYSLOG" "$SSHD_DROPIN"
}

pause() {
  need_root
  loaded || { echo "already paused"; return 0; }
  refuse_when_busy
  launchctl bootout "system/$LABEL"
  wait_unloaded
}

resume() {
  need_root
  ! loaded || { echo "already running"; return 0; }
  launchctl enable "system/$LABEL"
  launchctl bootstrap system "$DAEMON"
}

kill_jobs() {
  need_root
  local pids; pids=$(job_pids | paste -sd' ' -)
  [ -n "$pids" ] || { echo "no job running"; return 0; }
  # shellcheck disable=SC2086 # a list of pids
  kill -TERM $pids 2>/dev/null || true
  echo "sent SIGTERM to: $pids"
}

# No startup files, no inherited environment: a job can write the runner user's dotfiles.
user_shell() {
  exec sudo -H -u "$RUNNER_USER" env -i HOME="$HOME_DIR" TERM="${TERM:-xterm}" PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin \
    /bin/zsh -f
}

case "${1:-}" in
  setup) setup ;;
  plist) plist ;;
  remove) remove ;;
  pause) pause ;;
  resume) resume ;;
  select-jobs) select_jobs "${2:?runner pid}" ;;
  runner-pid) runner_pid ;;
  xcode) xcode_ready ;;
  jobs) jobs_list ;;
  watch) while true; do clear || true; date; jobs_list; sleep 2; done ;;
  shell) user_shell ;;
  kill) kill_jobs ;;
  *) sed -n '2,11p' "$0" >&2; exit 2 ;;
esac
