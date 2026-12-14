#!/bin/sh
# Installed on the box as /srv/zoo/put-secret.sh. Reads a secret from stdin into /srv/zoo/secrets/<name>, so the
# value is never in an argument list, a journal or a shell history.
#
#   put-secret.sh <name> <mode>      e.g.  put-secret.sh db_app_password 0444
#
# The directory is root-only (0700); the files that containers read are 0444 because a bind-mounted secret keeps the
# host's permissions and the container users differ. backup.env is read by systemd only: 0400.
set -eu

name=${1:?usage: put-secret.sh <name> <mode>}
mode=${2:?usage: put-secret.sh <name> <mode>}
dir=${ZOO_SECRETS_DIR:-/srv/zoo/secrets}

case $name in
	*[!a-zA-Z0-9_.]* | .*) echo "put-secret: a name is letters, digits, _ and ." >&2; exit 2 ;;
esac
case $mode in
	0400 | 0444) ;;
	*) echo "put-secret: mode is 0400 or 0444" >&2; exit 2 ;;
esac

umask 077
tmp=$(mktemp "$dir/.put.XXXXXX")
trap 'rm -f "$tmp"' EXIT
cat >"$tmp"
[ -s "$tmp" ] || { echo "put-secret: $name is empty, nothing written" >&2; exit 1; }
chmod "$mode" "$tmp"
mv "$tmp" "$dir/$name"
trap - EXIT
echo "put-secret: $name written"
