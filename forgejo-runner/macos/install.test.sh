#!/usr/bin/env bash
# Tests what install.sh would get wrong silently: a daemon that runs as root instead of the runner user, one that does
# not restart, a config path pointing at the wrong user, and setup running without sudo. Nothing touches the machine.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/install.sh"
rc=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; rc=1; }
check() { if python3 -I -c "$2" <<<"$plist"; then ok "$1"; else bad "$1"; fi; }

plist=$(RUNNER_USER=ci "$script" plist)
pre='import sys, plistlib; d = plistlib.loads(sys.stdin.read().encode())'
check "daemon runs as the runner user, not root" "$pre; assert d['UserName'] == 'ci'"
check "daemon restarts and starts at boot" "$pre; assert d['KeepAlive'] and d['RunAtLoad']"
check "config comes from the runner user's home" "$pre; assert d['ProgramArguments'][-1] == '/Users/ci/forgejo-runner/config.yml'"

if [ "$(id -u)" -ne 0 ]; then
  if "$script" setup 2>/dev/null; then bad "setup refuses without root"; else ok "setup refuses without root"; fi
fi
exit "$rc"
