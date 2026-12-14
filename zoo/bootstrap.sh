#!/bin/sh
#
# Prepares a pollos box to run the zoo stack. Run as root, on the box, after the box's own setup (pollos/setup):
#
#   sudo ZOO_AGE_RECIPIENT=age1... sh bootstrap.sh
#
# It creates /srv/zoo and its folders, installs the two helpers the laptop calls and the backup timer, and writes
# /srv/zoo/.env when there is none. It never touches secrets, the stack or Docker, and it is safe to run again: a
# file that exists is kept, the units are rewritten.
#
# ZOO_ROOT, ZOO_SKIP_PACKAGES and ZOO_SKIP_SYSTEMD exist for the test, which runs in a throwaway directory.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=${ZOO_ROOT:-}
zoo=$root/srv/zoo
units=$root/etc/systemd/system

[ -n "${ZOO_ROOT:-}" ] || [ "$(id -u)" -eq 0 ] || { echo "bootstrap: run as root" >&2; exit 1; }
: "${ZOO_AGE_RECIPIENT:?set ZOO_AGE_RECIPIENT to the age public key}"
case $ZOO_AGE_RECIPIENT in age1*) ;; *) echo "bootstrap: ZOO_AGE_RECIPIENT is a public key, age1..." >&2; exit 1 ;; esac

if [ -z "${ZOO_SKIP_PACKAGES:-}" ]; then
	if ! command -v age >/dev/null 2>&1 || ! command -v rclone >/dev/null 2>&1; then apt-get install -y age rclone; fi
	command -v flock >/dev/null 2>&1 || apt-get install -y util-linux
fi

mkdir -p "$zoo/secrets" "$zoo/backups" "$zoo/state" "$units"
chmod 0700 "$zoo/secrets" "$zoo/backups"

install -m 0755 "$here/box/put-secret.sh" "$zoo/put-secret.sh"
install -m 0755 "$here/box/install-release.sh" "$zoo/install-release.sh"
install -m 0644 "$here/box/systemd/zoo-backup.service" "$units/zoo-backup.service"
install -m 0644 "$here/box/systemd/zoo-backup.timer" "$units/zoo-backup.timer"

if [ ! -f "$zoo/.env" ]; then
	umask 022
	cat >"$zoo/.env" <<ENV
# Written by zoo/bootstrap.sh. Nothing secret: secrets are files in /srv/zoo/secrets.
ZOO_SECRETS_DIR=/srv/zoo/secrets
ZOO_BACKUP_DIR=/srv/zoo/backups
ZOO_STATE_DIR=/srv/zoo/state
ZOO_BOX_TZ=$(cat "$root/etc/timezone" 2>/dev/null || echo Europe/Prague)
ZOO_BACKUP_REMOTE=r2:zoo-backups
ZOO_AGE_RECIPIENT=$ZOO_AGE_RECIPIENT
ENV
	echo "bootstrap: wrote $zoo/.env"
fi

if [ -z "${ZOO_SKIP_SYSTEMD:-}" ]; then
	systemctl daemon-reload
	systemctl enable --now zoo-backup.timer
fi
echo "bootstrap: done. Next: make zoo-secrets, then make zoo-deploy TAG=<release>"
