#!/usr/bin/env bash
# Sets up the macOS Forgejo runner as a LaunchDaemon that runs as a hidden, non-admin user, so it needs no login
# session and no GUI, and a job cannot read the owner's files or keychain.
#   sudo ./install.sh setup   create the user, the files and the daemon; idempotent
#   ./install.sh plist        print the daemon definition
#   sudo ./install.sh remove  stop the daemon and delete it; the user and its home stay
set -euo pipefail

RUNNER_USER=${RUNNER_USER:-runner}
LABEL=local.forgejo-runner
DAEMON=/Library/LaunchDaemons/$LABEL.plist
BIN=${BIN:-/opt/homebrew/bin/forgejo-runner}
HOME_DIR=/Users/$RUNNER_USER
DIR=$HOME_DIR/forgejo-runner
here=$(cd "$(dirname "$0")" && pwd)

plist() {
  # caffeinate -i: no idle sleep while the runner lives. Closing the lid still sleeps the Mac.
  cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>UserName</key><string>$RUNNER_USER</string>
  <key>WorkingDirectory</key><string>$DIR</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/caffeinate</string><string>-i</string>
    <string>$BIN</string><string>daemon</string><string>--config</string><string>$DIR/config.yml</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HOME</key><string>$HOME_DIR</string>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$DIR/runner.log</string>
  <key>StandardErrorPath</key><string>$DIR/runner.log</string>
</dict>
</plist>
PLIST
}

need_root() { [ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }; }

setup() {
  need_root
  [ -x "$BIN" ] || { echo "$BIN missing: brew install forgejo-runner node (as your own user)" >&2; exit 1; }
  if ! id "$RUNNER_USER" >/dev/null 2>&1; then
    # The password is thrown away: the daemon never logs in, and no password means no prompt.
    sysadminctl -addUser "$RUNNER_USER" -fullName "Forgejo runner" -home "$HOME_DIR" \
      -password "$(openssl rand -base64 24)" >/dev/null 2>&1
    dscl . create "/Users/$RUNNER_USER" IsHidden 1
  fi
  install -d -o "$RUNNER_USER" -g staff -m 700 "$DIR"
  [ -f "$DIR/config.yml" ] || install -o "$RUNNER_USER" -g staff -m 600 "$here/config.example.yml" "$DIR/config.yml"
  if grep -q '<TOKEN' "$DIR/config.yml"; then
    echo "fill the UUID and token in $DIR/config.yml (sudo -u $RUNNER_USER), then run setup again" >&2
    exit 1
  fi
  plist >"$DAEMON"
  chown root:wheel "$DAEMON"
  chmod 644 "$DAEMON"
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  launchctl bootstrap system "$DAEMON"
  echo "running: tail -f $DIR/runner.log"
}

remove() {
  need_root
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  rm -f "$DAEMON"
}

case "${1:-}" in
  setup) setup ;;
  plist) plist ;;
  remove) remove ;;
  *) sed -n '2,6p' "$0" >&2; exit 2 ;;
esac
