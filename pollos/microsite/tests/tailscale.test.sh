#!/bin/sh
# Tests `upgrade` in setup/005-tailscale.sh: exit 0 has to mean that the running
# daemon is connected and on the version asked for. The package alone says less, it
# can be installed with the old daemon still running, or with none.
# Everything it calls is a stub: no root, no network, no Tailscale needed.
# shellcheck disable=SC2016 # the stubs expand their variables when they run
set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
TAILSCALE="$SCRIPT_DIR/../src/setup/005-tailscale.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export CALLS="$TMP/calls" DAEMON="$TMP/daemon"

PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); echo "  ok  — $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL — $1"; }

stub() { printf '#!/bin/sh\necho "%s $*" >> "$CALLS"\n%s\n' "$1" "$2" > "$TMP/$1"; chmod +x "$TMP/$1"; }
stub id 'echo 0'
stub hostname 'echo box'
# Runs the unit's command, so what is inside it is tested too.
stub systemd-run 'while [ "$1" != sh ]; do shift; done; exec "$@"'
stub dpkg ''
stub apt-get '[ "$APT" = ok ]'
stub systemctl 'case "$RESTART" in
  ok) echo 1.106.6-tabc-gdef > "$DAEMON" ;;
  broken) exit 1 ;;
esac'
stub tailscale 'case "$1" in
  wait) [ "$WAIT" = ok ] ;;
  version) echo "Client: 1.106.6"; echo "Daemon: $(cat "$DAEMON")" ;;
esac'

# run <running daemon> <arguments...>, with APT, WAIT and RESTART as set before it
run() {
    echo "$1" > "$DAEMON"
    shift
    : > "$CALLS"
    PATH="$TMP:$PATH" sh "$TAILSCALE" "$@" >/dev/null 2>&1
}
reset() { export APT=ok WAIT=ok RESTART=ok; }

succeeds() { name=$1; shift; if run "$@"; then pass "$name"; else fail "$name"; fi; reset; }
refuses() { name=$1; shift; if run "$@"; then fail "$name"; else pass "$name"; fi; reset; }
called() { if grep -q -e "$1" "$CALLS"; then pass "$2"; else fail "$2"; fi; }
not_called() { if grep -q -e "$1" "$CALLS"; then fail "$2"; else pass "$2"; fi; }
NEW=1.106.6-1-tabc-gdef
OLD=1.106.5-tabc-gdef

reset
succeeds "the daemon on the new version" "$NEW" upgrade 1.106.6
called '^systemd-run .*--wait' "waits for the unit"
called '^dpkg --configure -a' "finishes a package left half done"
called '^apt-get install .*--only-upgrade tailscale=1.106.6' "apt gets the version"
not_called '^systemctl' "a current daemon is not restarted"
not_called '^tailscale up' "tailscale up is never called"

succeeds "a daemon left on the old version is restarted" "$OLD" upgrade 1.106.6
succeeds "a stopped daemon is started" "" upgrade 1.106.6

RESTART=broken; refuses "a daemon that will not restart" "$OLD" upgrade 1.106.6
RESTART=useless; refuses "a daemon still old after a restart" "$OLD" upgrade 1.106.6
RESTART=useless; refuses "a longer version with the same start" 1.106.60-tabc upgrade 1.106.6
WAIT=broken; refuses "a daemon that does not connect" "$NEW" upgrade 1.106.6
APT=broken; refuses "a failed apt" "$NEW" upgrade 1.106.6

# Refused before anything runs, not by a check at the end.
for args in 'upgrade' 'upgrade 1.106.6;id' 'upgrdae 1.106.6'; do
    # shellcheck disable=SC2086 # two arguments
    refuses "'$args'" "$NEW" $args
    not_called '^\(systemd-run\|systemctl\|tailscale\|apt-get\)' "  and runs nothing"
done

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
