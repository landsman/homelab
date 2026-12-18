#!/bin/sh
# dashboard-preview.sh refuses a busy port and touches no container then, with nc and docker stubbed.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\nexit 0\n' > "$tmp/nc"
printf '#!/bin/sh\ntouch "%s/docker-called"\n' "$tmp" > "$tmp/docker"
chmod +x "$tmp/nc" "$tmp/docker"
if PATH="$tmp:$PATH" sh "$here/dashboard-preview.sh" >/dev/null 2>&1; then echo "FAIL: a busy port must refuse"; exit 1; fi
[ ! -e "$tmp/docker-called" ] || { echo "FAIL: a busy port must leave Docker alone"; exit 1; }
echo ok
