#!/bin/sh
# firewall.sh only deletes, and only port 3211, with ufw stubbed.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\necho "$@" >> "%s/calls"\n' "$tmp" > "$tmp/ufw"; chmod +x "$tmp/ufw"
PATH="$tmp:$PATH" sh "$here/firewall.sh"
[ "$(grep -c '^delete allow .*port 3211 ' "$tmp/calls")" = 2 ] || { echo "both 3211 rules must be deleted"; exit 1; }
[ "$(wc -l < "$tmp/calls" | tr -d ' ')" = 2 ] || { echo "nothing else may be touched"; exit 1; }
echo ok
