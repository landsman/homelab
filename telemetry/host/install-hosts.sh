#!/bin/sh
set -eu

#
# PURPOSE: install or update node-exporter.sh, with smart-health.sh, on hosts
# over SSH, from this checkout: what runs is what the checkout holds, not main.
# Each host needs passwordless sudo for its SSH user; nothing waits for input.
#
#   host/install-hosts.sh <ssh host>...      e.g. walter.pollos jesse.pollos
#   make hosts-install HOSTS="<box>.pollos ..."   every box of ../pollos/README.md
#
# A host that fails does not stop the rest; the exit code is 1 if any failed.
#

here=$(cd "$(dirname "$0")" && pwd)
[ $# -gt 0 ] || { echo "usage: $0 <ssh host>..."; exit 1; }

rc=0
for h; do
  echo "== $h"
  # the collector goes over first, and node-exporter.sh installs it from there
  if t=$(ssh -o BatchMode=yes "$h" mktemp) \
    && scp -q -o BatchMode=yes "$here/smart-health.sh" "$h:$t" \
    && ssh -o BatchMode=yes "$h" "sudo -n env SMART_HEALTH_SRC=file://$t sh -s; r=\$?; rm -f $t; exit \$r" < "$here/node-exporter.sh"; then
    echo "ok   $h"
  else
    echo "FAIL $h"
    rc=1
  fi
done
exit $rc
