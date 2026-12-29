#!/bin/sh
# Tests `upgrade` in setup/005-tailscale.sh: exit 0 has to mean that the running
# daemon is on the version asked for. The package alone says less, it can be
# installed with the old daemon still running, or with none.
# Everything it calls is a stub: no root, no network, no Tailscale needed.
# shellcheck disable=SC2016 # the stubs expand their variables when they run
set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
TAILSCALE="$SCRIPT_DIR/../src/setup/005-tailscale.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); echo "  ok  — $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL — $1"; }

stub() { printf '#!/bin/sh\n%s\n' "$2" > "$TMP/$1"; chmod +x "$TMP/$1"; }
stub id 'echo 0'
stub hostname 'echo box'
stub systemd-run 'echo "$@" >> "$CALLS"; exit "$APT"'
stub tailscale 'echo "tailscale $1" >> "$CALLS"
case "$1" in
  wait) exit "$WAIT" ;;
  version) printf "Client: 1.106.6\nDaemon: %s\n" "$DAEMON" ;;
esac'

# run <apt exit> <wait exit> <daemon version> <arguments...>
run() {
    APT=$1 WAIT=$2 DAEMON=$3
    export APT WAIT DAEMON CALLS="$TMP/calls"
    shift 3
    : > "$CALLS"
    PATH="$TMP:$PATH" sh "$TAILSCALE" "$@" >/dev/null 2>&1
}

succeeds() { name=$1; shift; if run "$@"; then pass "$name"; else fail "$name"; fi; }
refuses() { name=$1; shift; if run "$@"; then fail "$name"; else pass "$name"; fi; }

succeeds "the daemon on the new version is a success" 0 0 1.106.6-1-tabc-gdef upgrade 1.106.6
if grep -q 'tailscale=1.106.6' "$CALLS"; then pass "apt gets the version"; else fail "apt gets the version"; fi
if grep -q 'tailscale up' "$CALLS"; then fail "tailscale up is never called"; else pass "tailscale up is never called"; fi

refuses "a daemon left on the old version" 0 0 1.106.5-tabc-gdef upgrade 1.106.6
refuses "a longer version with the same start" 0 0 1.106.60-tabc-gdef upgrade 1.106.6
refuses "a daemon that does not answer" 0 1 "" upgrade 1.106.6
refuses "a failed apt" 100 0 1.106.6-tabc-gdef upgrade 1.106.6

refuses "no version" 0 0 1.106.6 upgrade
refuses "a version with a command in it" 0 0 1.106.6 upgrade '1.106.6;id'
if [ -s "$CALLS" ]; then fail "and runs nothing"; else pass "and runs nothing"; fi
refuses "an unknown command" 0 0 1.106.6 upgrdae 1.106.6

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
