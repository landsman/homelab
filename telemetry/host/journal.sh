#!/bin/sh
set -eu

#
# PURPOSE: ship the Pi's systemd journal — kernel, systemd, disk and USB errors
# — into the telemetry stack's Loki, from the host. Grafana Alloy runs as a
# systemd service in the systemd-journal group and pushes to Loki on
# 127.0.0.1:3215, so no container ever gets the journal files.
#
# Loki is on the rootless side like every container, so what reaches it is
# what a compromised container could read. The auth and authpriv facilities
# are therefore dropped here, on the host: sudo command lines (with any
# VAR=secret typed on them), SSH logins, PAM sessions. They stay in journalctl.
#
# Run on the Pi that runs the stack, as root:
#
#   curl -fsSL https://raw.githubusercontent.com/landsman/homelab/main/telemetry/host/journal.sh | sudo sh -s install ~containers/dev/apps/telemetry
#
# Subcommands, same way with `sudo sh -s <subcommand>`:
#   install    (default) install or update, rewrite the config, restart. Once the stack has its gateway, it
#              takes the stack's folder, whose secrets/ hold the journal's password:
#              sudo sh -s install ~containers/dev/apps/telemetry
#   status     show the unit and how many journal lines it has read and sent
#   uninstall  remove Alloy, the Grafana apt source and everything this added
#
# Safe to re-run. Package files are left alone: the config and its flags come
# in through a drop-in's second EnvironmentFile, which wins over
# /etc/default/alloy, so `apt upgrade` never asks about a changed file.
#

[ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }

KEY=/etc/apt/keyrings/grafana.asc
LIST=/etc/apt/sources.list.d/grafana.list
PIN=/etc/apt/preferences.d/grafana
CONF=/etc/alloy/journal.alloy
# readable by alloy only, not by the Docker user's containers
PASSWORD=/etc/alloy/journal.password
ENVF=/etc/alloy/journal.env
DROPIN=/etc/systemd/system/alloy.service.d/telemetry.conf

install() {
  # both from the deployed stack, so the config is the version the stack runs
  stack=${1:?the stack folder, whose host/journal.alloy is the config and secrets/gateway/passwords/homelab-journal the password}
  [ -s "$stack/host/journal.alloy" ] || { echo "no $stack/host/journal.alloy: deploy the stack first (make deploy)"; exit 1; }
  pw="$stack/secrets/gateway/passwords/homelab-journal"
  [ -s "$pw" ] || { echo "no $pw: deploy the stack first (make deploy), it makes the password"; exit 1; }
  # Grafana's apt repository, as its docs set it up
  # (https://grafana.com/docs/alloy/latest/set-up/install/linux/)
  mkdir -p /etc/apt/keyrings
  curl -fsSL -o "$KEY" https://apt.grafana.com/gpg-full.key
  chmod 644 "$KEY"
  echo "deb [signed-by=$KEY] https://apt.grafana.com stable main" > "$LIST"
  # the repository may supply alloy and nothing else, whatever it publishes
  cat > "$PIN" <<'EOF'
Package: *
Pin: origin apt.grafana.com
Pin-Priority: -1

Package: alloy
Pin: origin apt.grafana.com
Pin-Priority: 500
EOF
  apt-get update
  apt-get install -y alloy

  # without it loki.source.journal starts without error and reads nothing.
  # The package's postinst adds alloy to adm as well, on every install and
  # upgrade, so removing it would not last. adm reads /var/log, which stays on
  # the host: this config ships the journal and nothing else.
  usermod -aG systemd-journal alloy

  # not install(1): this function is called install
  cp "$pw" "$PASSWORD.new" && chown root:alloy "$PASSWORD.new" && chmod 640 "$PASSWORD.new" && mv "$PASSWORD.new" "$PASSWORD"
  cp "$stack/host/journal.alloy" "$CONF"

  cat > "$ENVF" <<EOF
CONFIG_FILE=$CONF
CUSTOM_ARGS=--disable-reporting
EOF

  mkdir -p "$(dirname "$DROPIN")"
  cat > "$DROPIN" <<EOF
[Service]
EnvironmentFile=$ENVF
EOF

  systemctl daemon-reload
  systemctl enable alloy >/dev/null 2>&1
  # restart, not start: the group membership above only reaches a new process
  systemctl restart alloy
  echo "installed; lines appear in Loki within a minute: sudo sh journal.sh status"
}

status() {
  systemctl --no-pager --lines=0 status alloy || true
  metrics="$(curl -fsS http://127.0.0.1:12345/metrics 2>/dev/null || true)"
  [ -n "$metrics" ] || { echo "alloy is not answering on 127.0.0.1:12345"; exit 1; }
  read_lines="$(echo "$metrics" | awk '/^loki_source_journal_target_lines_total/ {s += $NF} END {print s + 0}')"
  sent="$(echo "$metrics" | awk '/^loki_write_sent_entries_total/ {s += $NF} END {print s + 0}')"
  echo "journal lines read: $read_lines, sent to Loki: $sent"
  [ "$read_lines" != 0 ] || { echo "nothing read — is alloy in the systemd-journal group? id alloy"; exit 1; }
}

uninstall() {
  systemctl disable --now alloy 2>/dev/null || true
  apt-get purge -y alloy
  rm -f "$DROPIN" "$ENVF" "$CONF" "$PASSWORD" "$LIST" "$PIN" "$KEY"
  systemctl daemon-reload
  echo "removed"
}

case "${1:-install}" in
  install) install "${2:-}" ;;
  status | uninstall) "$1" ;;
  *) echo "usage: $0 [install <stack folder>|status|uninstall]"; exit 1 ;;
esac
