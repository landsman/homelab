#!/bin/sh
# install-hosts.sh: a failing host is reported and does not stop the next one,
# the exit code says one failed, and each host gets the checkout's scripts.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
rc=0
report() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; rc=1; fi; }
# ssh: "mktemp" answers a path, anything else reads the script on stdin; host "bad" fails
cat > "$tmp/ssh" <<STUB
#!/bin/sh
host=\$3; shift 3
case "\$host" in bad) exit 255 ;; esac
case "\$*" in mktemp) echo /tmp/sh.x ;; *) echo "\$host \$*" >> "$tmp/calls"; cat > "$tmp/stdin.\$host" ;; esac
STUB
printf '#!/bin/sh\necho "scp $*" >> "%s/calls"\n' "$tmp" > "$tmp/scp"
chmod +x "$tmp/ssh" "$tmp/scp"

r=0; PATH="$tmp:$PATH" sh "$here/install-hosts.sh" good bad other > "$tmp/out" 2>&1 || r=$?
report "$([ "$r" = 1 ] && echo 0 || echo 1)" "one failed host makes the exit code 1"
r=0; grep -qx 'FAIL bad' "$tmp/out" || r=1; report $r "the failed host is named"
r=0; grep -qx 'ok   other' "$tmp/out" || r=1; report $r "the host after a failed one still runs"
r=0; grep -q "scp -q -o BatchMode=yes $here/smart-health.sh good:/tmp/sh.x" "$tmp/calls" || r=1; report $r "the checkout's collector is copied over"
r=0; grep -q 'good sudo -n env SMART_HEALTH_SRC=file:///tmp/sh.x sh -s' "$tmp/calls" || r=1; report $r "node-exporter.sh installs it from the copy, sudo never asks"
r=0; cmp -s "$tmp/stdin.good" "$here/node-exporter.sh" || r=1; report $r "the checkout's node-exporter.sh is what runs"
exit $rc
