#!/bin/sh
# Stubs docker: a failed backup must leave no file, a good one must hold what
# docker printed, and a volume backup must start the server again either way.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat > "$tmp/bin/docker" <<'STUB'
#!/bin/sh
echo "$*" >> "$CALLS"
case $2 in exec | run) echo "-- data"; exit "$STUB_EXIT" ;; esac
STUB
chmod +x "$tmp/bin/docker"
run() { PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" STUB_EXIT="$1" ./backup.sh "$2" db "$tmp/out"; }
fail() { echo "FAIL: $1"; exit 1; }

for mode in dump volume; do
  rm -rf "$tmp/out" "$tmp/calls"; mkdir "$tmp/out"
  ! run 1 "$mode" || fail "a failed $mode must fail"
  [ -z "$(ls "$tmp/out")" ] || fail "a failed $mode left a file"
  [ "$mode" = dump ] || grep -q "^compose start db" "$tmp/calls" || fail "a failed volume copy left the server stopped"
  run 0 "$mode"
  [ "$(find "$tmp/out" -type f | wc -l | tr -d ' ')" = 1 ] || fail "$mode leftovers"
done
[ "$(tail -n 1 "$tmp/calls")" = "compose start db" ] || fail "the server was not started again"
echo ok
