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

# runner(10) > job(11) > xcodebuild(12) > compiler(13); sibling tree 20 > 21 must stay out.
tree=$(printf '1 0\n10 1\n11 10\n12 11\n13 12\n20 1\n21 20\n')
got=$("$script" descendants 10 <<<"$tree" | sort -n | paste -sd' ' -)
if [ "$got" = "11 12 13" ]; then ok "kill reaches every depth below the runner and nothing beside it"; else bad "descendants of the runner: got '$got'"; fi

# The runner is found by its own name. A wrapper whose command line says "forgejo-runner" must not be taken for it.
t=$(mktemp -d)
trap 'kill "${wrap:-}" 2>/dev/null || true; rm -rf "$t"' EXIT
cp "$(command -v bash)" "$t/forgejo-runner"
# macOS kills a copied system binary until it is signed again.
! command -v codesign >/dev/null || codesign -s - -f "$t/forgejo-runner" 2>/dev/null
sh -c "\"$t/forgejo-runner\" -c 'sleep 30; :'; :" >"$t/out" 2>&1 &
wrap=$!
sleep 1
found=$(RUNNER_USER=$(id -un) "$script" runner-pid || true)
if ! command -v pgrep >/dev/null; then ok "runner pid check skipped, no pgrep here"
elif [ -n "$found" ] && [ "$(basename "$(ps -o comm= -p "$found")")" = forgejo-runner ] && [ "$found" != "$wrap" ]; then
  ok "runner pid is the runner process, not a wrapper around it"
else
  bad "runner pid: got '$found', wrapper is $wrap"
  cat "$t/out"; pgrep -la forgejo || true; ls -l "$t"
fi

if [ "$(id -u)" -ne 0 ]; then
  for cmd in setup pause resume kill; do
    if "$script" "$cmd" 2>/dev/null; then bad "$cmd refuses without root"; else ok "$cmd refuses without root"; fi
  done
fi
exit "$rc"
