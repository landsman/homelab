#!/bin/sh
# The Pi's ufw rules this stack no longer needs, removed. Safe to run again:
#   ssh <admin>@<pi> sudo sh -s < telemetry/host/firewall.sh
set -eu
command -v ufw >/dev/null || { echo "ufw is not installed" >&2; exit 1; }
# Grafana's old plain-HTTP port, on 127.0.0.1 only now
ufw delete allow in on tailscale0 to any port 3211 proto tcp
ufw delete allow from 192.168.0.0/24 to any port 3211 proto tcp
