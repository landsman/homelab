#!/bin/sh
set -eu

# Upgrade Tailscale on a box to one version, from the laptop:
#   ssh <box>.pollos 'sudo sh -s 1.106.6' < pollos/setup/tailscale-upgrade.sh
#
# Not 005-tailscale.sh: that one skips an installed Tailscale, and its `tailscale up`
# would advertise tag:pollos alone, which drops gus's tag:zoo.
#
# apt runs in its own systemd unit, because it restarts tailscaled and the SSH session
# came through it: a dropped session must not leave dpkg half done.
# If this gets cut off, run it again; the log is `journalctl -u tailscale-upgrade`.

version="${1:?usage: tailscale-upgrade.sh <version>}"
case "$version" in
  *[!0-9.]*) echo "not a version: $version" >&2; exit 1 ;;
esac
if [ "$(id -u)" -ne 0 ]; then
  echo "run this as root." >&2
  exit 1
fi

installed() { dpkg-query -W -f='${Version}' tailscale; }

if [ "$(installed)" = "$version" ]; then
  echo "$(hostname -s): already on $version"
  exit 0
fi

# --only-upgrade and no --allow-downgrades: an older version is refused.
systemd-run --quiet --collect --wait --unit=tailscale-upgrade \
  --setenv=DEBIAN_FRONTEND=noninteractive --setenv=NEEDRESTART_MODE=l \
  sh -c "apt-get update -q && apt-get install -y -q --only-upgrade tailscale=$version"

tailscale wait --timeout=60s
echo "$(hostname -s): $(installed), $(tailscale ip -4)"
