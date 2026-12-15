#!/usr/bin/env bash
# Tests what install.sh would get wrong silently: a daemon that runs as root instead of the runner user, a placeholder
# left in what launchd loads, an odd user name reaching sed, the owner's own shell counted as a job, a wrapper or a
# stale process taken for the runner, and a privileged command running without sudo. Nothing touches the machine.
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
check "the log is outside the runner user's reach" "$pre; assert d['StandardOutPath'] == '/Library/Logs/ci/runner.log'"
if grep -q '@[A-Z]*@' <<<"$plist"; then bad "a placeholder is left in the daemon file"; else ok "no placeholder is left in the daemon file"; fi
if RUNNER_USER='a&b' "$script" plist >/dev/null 2>&1; then bad "a user name with & is refused"; else ok "a user name with & is refused"; fi
if BIN='/x/y|z' "$script" plist >/dev/null 2>&1; then bad "a binary path with | is refused"; else ok "a binary path with | is refused"; fi

# runner 10; job 11 and its detached helper 12 (parent 1) have no terminal; the owner's shell 20 has one.
got=$(printf '10 ?? /opt/homebrew/bin/forgejo-runner\n11 ?? /usr/bin/xcodebuild\n12 ?? /bin/sleep\n20 ttys001 -zsh\n21 ? /tmp/x\n' | "$script" select-jobs 10 | paste -sd' ' -)
if [ "$got" = "11 12 21" ]; then ok "jobs are the terminal-less processes, detached ones too, not the runner or an owner's shell"
else bad "select-jobs: got '$got'"; fi

# macOS's own agents for the runner user are not jobs: setup must not refuse on them, and kill must not chase them.
got=$(printf '10 ?? /opt/homebrew/bin/forgejo-runner\n30 ?? /usr/sbin/distnoted\n31 ?? /usr/libexec/lsd\n32 ?? /System/Library/x/mdbulkimport\n' | "$script" select-jobs 10 | paste -sd' ' -)
if [ -z "$got" ]; then ok "system agents are not jobs"; else bad "select-jobs counted system agents: '$got'"; fi

# The runner is found by its own name, and the oldest such process. A wrapper whose command line says the same must
# not be taken for it, and neither may a leftover: the fake runner has a name of its own and writes its pid.
t=$(mktemp -d)
name=fjr-test-$$
trap 'kill "$(cat "$t/pid" 2>/dev/null)" 2>/dev/null || true; rm -rf "$t"' EXIT
cp "$(command -v bash)" "$t/$name"
# macOS kills a copied system binary until it is signed again.
! command -v codesign >/dev/null || codesign -s - -f "$t/$name" 2>/dev/null
sh -c "\"$t/$name\" -c 'echo \$\$ >\"$t/pid\"; sleep 30; :'; :" >"$t/out" 2>&1 &
for _ in $(seq 50); do [ -s "$t/pid" ] && break; sleep 0.1; done
found=$(LABEL=local.test-none RUNNER_USER=$(id -un) RUNNER_PROC=$name "$script" runner-pid || true)
if ! command -v pgrep >/dev/null; then ok "runner pid check skipped, no pgrep here"
elif [ -n "$found" ] && [ "$found" = "$(cat "$t/pid")" ]; then ok "runner pid is the runner process, not a wrapper around it"
else bad "runner pid: got '$found', want '$(cat "$t/pid" 2>/dev/null)'"; cat "$t/out"; fi

# Xcode's first-launch step runs when missing, once, and not when done; the license failure is named.
st=$(mktemp -d)
cat >"$st/xcodebuild" <<'STUB'
#!/bin/sh
case $1 in
  -checkFirstLaunchStatus) [ -e "$XSTATE/done" ] && exit 0 || exit 69 ;;
  -runFirstLaunch) echo run >>"$XSTATE/calls"; [ -e "$XSTATE/nolicense" ] && exit 1; touch "$XSTATE/done" ;;
esac
STUB
printf '#!/bin/sh\necho /Applications/Xcode.app/Contents/Developer\n' >"$st/xcode-select"
chmod +x "$st/xcodebuild" "$st/xcode-select"
xrun() { XSTATE=$st PATH="$st:$PATH" "$script" xcode 2>&1; }
xrun >/dev/null || true; xrun >/dev/null || true
if [ "$(wc -l <"$st/calls" 2>/dev/null | tr -d ' ')" = 1 ]; then ok "first launch runs once, not again when done"; else bad "first launch ran '$(cat "$st/calls" 2>/dev/null)'"; fi
rm -f "$st/done"; touch "$st/nolicense"
out=$(xrun || true)
if grep -q 'license' <<<"$out"; then ok "a failed first launch names the license"; else bad "a failed first launch names the license"; fi
rm -rf "$st"

if [ "$(id -u)" -ne 0 ]; then
  for cmd in setup pause resume kill; do
    out=$("$script" "$cmd" 2>&1 || true)
    if grep -q 'run with sudo' <<<"$out"; then ok "$cmd refuses without root"; else bad "$cmd refuses without root"; fi
  done
fi
exit "$rc"
