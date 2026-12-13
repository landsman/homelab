#!/usr/bin/env bash
# Sets up the macOS Forgejo runner as a LaunchDaemon that runs as a hidden, non-admin user, so it needs no login
# session and no GUI, and a job cannot read the owner's files or keychain.
#   sudo ./install.sh setup   create the user, the files and the daemon; idempotent
#   ./install.sh plist        print the daemon definition
#   sudo ./install.sh remove  stop the daemon and delete it; the user and its home stay
#   ./install.sh jobs         what the runner is running now: one line per process under it
#   ./install.sh watch        the same, refreshed every 2 s (Ctrl-C to leave)
#   sudo ./install.sh pause   stop the runner so no job starts; refuses while one is running
#   sudo ./install.sh resume  start it again
#   sudo ./install.sh kill    SIGTERM every job process; the runner stays up and reports the jobs failed
set -euo pipefail

RUNNER_USER=${RUNNER_USER:-forgejo-macos-runner}
LABEL=local.forgejo-runner
DAEMON=/Library/LaunchDaemons/$LABEL.plist
BIN=${BIN:-/opt/homebrew/bin/forgejo-runner}
HOME_DIR=/Users/$RUNNER_USER
DIR=$HOME_DIR/forgejo-runner
here=$(cd "$(dirname "$0")" && pwd)

plist() {
  sed -e "s|@LABEL@|$LABEL|g" -e "s|@USER@|$RUNNER_USER|g" -e "s|@DIR@|$DIR|g" \
    -e "s|@BIN@|$BIN|g" -e "s|@HOME@|$HOME_DIR|g" "$here/daemon.plist"
}

need_root() { [ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }; }

setup() {
  need_root
  [ -x "$BIN" ] || { echo "$BIN missing: brew install forgejo-runner node (as your own user)" >&2; exit 1; }
  if ! id "$RUNNER_USER" >/dev/null 2>&1; then
    # The password is thrown away: the daemon never logs in, and no password means no prompt.
    sysadminctl -addUser "$RUNNER_USER" -fullName "Forgejo runner" -home "$HOME_DIR" \
      -password "$(openssl rand -base64 24)" >/dev/null
    id "$RUNNER_USER" >/dev/null || { echo "could not create user $RUNNER_USER" >&2; exit 1; }
    dscl . create "/Users/$RUNNER_USER" IsHidden 1
  fi
  install -d -o "$RUNNER_USER" -g staff -m 700 "$DIR"
  [ -f "$DIR/config.yml" ] || install -o "$RUNNER_USER" -g staff -m 600 "$here/config.example.yml" "$DIR/config.yml"
  if grep -qE '<(TOKEN|UUID)' "$DIR/config.yml"; then
    echo "fill the UUID and token in $DIR/config.yml (sudo -u $RUNNER_USER), then run setup again" >&2
    exit 1
  fi
  refuse_when_busy
  plist >"$DAEMON"
  chown root:wheel "$DAEMON"
  chmod 644 "$DAEMON"
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  # bootout returns before the old instance is gone, and bootstrap fails while it still is.
  for _ in $(seq 20); do launchctl print "system/$LABEL" >/dev/null 2>&1 || break; sleep 0.5; done
  launchctl bootstrap system "$DAEMON"
  echo "running: tail -f $DIR/runner.log"
}

remove() {
  need_root
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  rm -f "$DAEMON"
}

# Reads `ps -A -o pid=,ppid=` on stdin, prints the pids below $1 (not $1 itself), all depths.
descendants() {
  awk -v root="$1" '{ kids[$2] = kids[$2] " " $1 }
    function walk(p,  n, a, i) { n = split(kids[p], a, " "); for (i = 1; i <= n; i++) { print a[i]; walk(a[i]) } }
    END { walk(root) }'
}

# The pid of the runner process itself, matched by its exact name so a wrapper's command line cannot match.
runner_pid() { pgrep -u "$RUNNER_USER" -x forgejo-runner 2>/dev/null | head -1; }

jobs_list() {
  local pid; pid=$(runner_pid) || true
  [ -n "$pid" ] || { echo "runner not running"; return 0; }
  local pids; pids=$(ps -A -o pid=,ppid= | descendants "$pid" | paste -sd, -)
  [ -n "$pids" ] || { echo "runner up (pid $pid), no job running"; return 0; }
  # A process can exit between the two ps calls; that is not an error.
  ps -o pid,etime,%cpu,%mem,command -p "$pids" || true
}

kill_jobs() {
  need_root
  local pid; pid=$(runner_pid) || true
  [ -n "$pid" ] || { echo "runner not running"; return 0; }
  ps -A -o pid=,ppid= | descendants "$pid" | xargs kill -TERM 2>/dev/null || true
}

loaded() { launchctl print "system/$LABEL" >/dev/null 2>&1; }

# Refuses while a job runs: stopping or restarting the runner takes the job down with it.
refuse_when_busy() {
  local pid; pid=$(runner_pid) || true
  if [ -n "$pid" ] && [ -n "$(ps -A -o pid=,ppid= | descendants "$pid")" ]; then
    echo "a job is running, cancel it first (or: install.sh kill):" >&2
    jobs_list >&2
    exit 1
  fi
}

pause() {
  need_root
  loaded || { echo "already paused"; return 0; }
  refuse_when_busy
  launchctl bootout "system/$LABEL"
}

resume() {
  need_root
  ! loaded || { echo "already running"; return 0; }
  launchctl bootstrap system "$DAEMON"
}

case "${1:-}" in
  pause) pause ;;
  resume) resume ;;
  descendants) descendants "$2" ;;
  runner-pid) runner_pid ;;
  jobs) jobs_list ;;
  watch) while true; do clear; date; jobs_list; sleep 2; done ;;
  kill) kill_jobs ;;
  setup) setup ;;
  plist) plist ;;
  remove) remove ;;
  *) sed -n '2,11p' "$0" >&2; exit 2 ;;
esac
