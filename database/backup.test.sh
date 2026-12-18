#!/bin/sh
# Stubs docker: a failed dump must leave no file, a good one must hold the dump.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/out"
# shellcheck disable=SC2016 # the stub expands it, not this script
printf '#!/bin/sh\necho "-- dump"\nexit "$STUB_EXIT"\n' > "$tmp/bin/docker"
chmod +x "$tmp/bin/docker"
run() { PATH="$tmp/bin:$PATH" STUB_EXIT="$1" ./backup.sh postgres postgres "$tmp/out"; }

! run 1 || { echo "FAIL: a failed dump must fail"; exit 1; }
[ -z "$(ls "$tmp/out")" ] || { echo "FAIL: a failed dump left a file"; exit 1; }
run 0
[ "$(gunzip -c "$tmp/out"/*.sql.gz)" = "-- dump" ] || { echo "FAIL: the dump is not in the backup"; exit 1; }
[ "$(find "$tmp/out" -type f | wc -l | tr -d ' ')" = 1 ] || { echo "FAIL: leftovers"; exit 1; }
echo ok
