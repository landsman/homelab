#!/bin/sh
set -eu

#
# PURPOSE: host metrics for the telemetry stack — CPU, RAM, disks, temperatures,
# network, SMART and NVMe wear — from Debian's prometheus-node-exporter,
# listening only on this host's Tailscale address, port 9100. Prometheus
# scrapes it by MagicDNS name (../prometheus/prometheus.yml, job "node").
#
# Run on every host (the Pi and each pollos box), as root, after Tailscale is up:
#
#   curl -fsSL https://raw.githubusercontent.com/landsman/homelab/main/telemetry/host/node-exporter.sh | sudo sh
#
# Subcommands, same way with `sudo sh -s <subcommand>`:
#   install    (default) install or update, rebind to the current Tailscale address,
#              and install smart-health.sh beside the packaged collectors
#   status     show the units and whether metrics are served
#   uninstall  remove the exporter and everything this script added
#
# Safe to re-run. Package files are left alone: the listen address is a socket
# unit and the flags a drop-in, so `apt upgrade` never asks about a changed
# /etc/default file. Extra flags still go in ARGS there.
#

[ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }

UNIT=prometheus-node-exporter
SOCKET=/etc/systemd/system/$UNIT.socket
DROPIN=/etc/systemd/system/$UNIT.service.d/telemetry.conf
# SATA wear and self-tests, which the packaged smartmon collector leaves out
SMART_HEALTH_SRC="${SMART_HEALTH_SRC:-https://raw.githubusercontent.com/landsman/homelab/main/telemetry/host/smart-health.sh}"
SMART_HEALTH=/usr/local/sbin/smart-health

ts_ip() {
  tailscale ip -4 2>/dev/null | head -n 1
}

install() {
  ip="$(ts_ip)"
  [ -n "$ip" ] || { echo "no Tailscale IPv4 address — run tailscale up first"; exit 1; }

  # bound to the Tailscale address only: the metrics are unauthenticated and
  # describe the whole box. FreeBind lets it bind before tailscaled is up.
  cat > "$SOCKET" <<EOF
[Unit]
Description=node-exporter on the Tailscale address

[Socket]
ListenStream=$ip:9100
FreeBind=yes

[Install]
WantedBy=sockets.target
EOF

  mkdir -p "$(dirname "$DROPIN")"
  # Debian excludes /mnt from filesystems, where the Pi mounts its RAID
  cat > "$DROPIN" <<'EOF'
[Unit]
Requires=prometheus-node-exporter.socket
After=prometheus-node-exporter.socket

[Service]
ExecStart=
ExecStart=/usr/bin/prometheus-node-exporter --web.systemd-socket --collector.filesystem.mount-points-exclude=^/(dev|proc|run|sys|var/lib/docker/.+)($$|/) $ARGS
EOF

  systemctl daemon-reload

  # after the units above, so the package's own start already comes up on the
  # socket: installed first, it would serve on 0.0.0.0:9100 until the stop
  # below, and for good if anything in between failed.
  # The collectors package adds root timers every 15 min: smartmon for SATA
  # disks, nvme for NVMe wear and temperature, apt for pending updates. Without
  # recommends: they pull in ipmitool and openipmi, which fail at boot on a box
  # with no BMC. jq is the one the nvme collector needs.
  apt-get update
  apt-get install -y --no-install-recommends $UNIT prometheus-node-exporter-collectors smartmontools nvme-cli jq

  # one installed by hand before this script still listens on 0.0.0.0:9100,
  # which the socket cannot share.
  # restart, not start: a socket that is already listening keeps the old
  # address after daemon-reload and hands the service no descriptor
  systemctl stop $UNIT.service
  systemctl enable $UNIT.socket
  systemctl restart $UNIT.socket
  systemctl start $UNIT.service
  smart_health
  status
}

# every 15 minutes like the packaged collectors, and a long self-test on Sunday
# night; SSDs finish it in minutes. Its own units, so smartd.conf, a package
# conffile, stays untouched. The first install starts a test now, since an
# untested disk counts as overdue.
smart_health() {
  curl -fsSL "$SMART_HEALTH_SRC" -o "$SMART_HEALTH.tmp"
  chmod 755 "$SMART_HEALTH.tmp"
  mv "$SMART_HEALTH.tmp" "$SMART_HEALTH"
  d=/etc/systemd/system
  first=; [ -e $d/smart-selftest.timer ] || first=1
  printf '[Unit]\nDescription=Collect SATA wear and self-test results for node-exporter\n\n[Service]\nType=oneshot\nExecStart=%s collect\n' "$SMART_HEALTH" > $d/smart-health.service
  printf '[Unit]\nDescription=SATA wear every 15 minutes\n\n[Timer]\nOnBootSec=2min\nOnUnitActiveSec=15min\n\n[Install]\nWantedBy=timers.target\n' > $d/smart-health.timer
  printf '[Unit]\nDescription=Start a long SMART self-test on every SATA disk\n\n[Service]\nType=oneshot\nExecStart=%s selftest\n' "$SMART_HEALTH" > $d/smart-selftest.service
  printf '[Unit]\nDescription=Weekly long SMART self-test\n\n[Timer]\nOnCalendar=Sun 04:00\nPersistent=true\n\n[Install]\nWantedBy=timers.target\n' > $d/smart-selftest.timer
  systemctl daemon-reload
  systemctl enable --now smart-health.timer smart-selftest.timer
  # a re-run leaves the testing to the timer
  [ -z "$first" ] || "$SMART_HEALTH" selftest
  "$SMART_HEALTH" collect
}

status() {
  systemctl --no-pager --lines=0 status $UNIT.socket $UNIT.service || true
  ip="$(ts_ip)"
  if curl -fsS "http://$ip:9100/metrics" | grep -q '^node_uname_info'; then
    echo "ok: metrics served on $ip:9100"
  else
    echo "not serving on $ip:9100"
    exit 1
  fi
}

uninstall() {
  systemctl disable --now $UNIT.socket 2>/dev/null || true
  for u in smart-health.timer smart-selftest.timer smart-health.service smart-selftest.service; do
    systemctl disable --now "$u" 2>/dev/null || true
    rm -f "/etc/systemd/system/$u"
  done
  rm -f "$SOCKET" "$DROPIN" "$SMART_HEALTH" /var/lib/prometheus/node-exporter/smart-health.prom
  systemctl daemon-reload
  apt-get purge -y $UNIT prometheus-node-exporter-collectors
  echo "removed; smartmontools, nvme-cli and jq stay installed"
}

case "${1:-install}" in
  install | status | uninstall) "${1:-install}" ;;
  *) echo "usage: $0 [install|status|uninstall]"; exit 1 ;;
esac
