#!/bin/sh
# project-deploy.sh mirrors a folder to the box and keeps refused files off it, with ssh and docker stubbed.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/box" "$tmp/home"
# the "box" is a folder here: ssh runs the command locally, in a home of its own
cat > "$tmp/bin/ssh" <<STUB
#!/bin/sh
shift
cd "$tmp/home"
# CUT: the upload of the scrape file loses its end
case "\$1" in "sh "*) [ -z "\${CUT:-}" ] || { head -c 2 | sh -c "\$1"; exit; } ;; esac
exec sh -c "\$1"
STUB
# docker: the check fails on a file saying "broken"; a reload moves the success time unless it says "stuck"
cat > "$tmp/bin/docker" <<'STUB'
#!/bin/sh
echo "$1 $3" >> "$CALLS"
case "$*" in
  "exec prometheus test -f "*) [ -z "${UNMOUNTED:-}" ] ;;
  *promtool*) ! grep -q broken "$PROJECTS_DIR"/*.yml ;;
  kill*) if grep -q dies "$PROJECTS_DIR"/*.yml 2>/dev/null; then : > "$PROJECTS_DIR/../dead"; fi
    grep -q stuck "$PROJECTS_DIR"/*.yml 2>/dev/null || echo "$(date +%s).$$" > "$PROJECTS_DIR/../time" ;;
esac
STUB
# curl: Prometheus's runtime info through the gateway, its load time moved by a reload
cat > "$tmp/bin/curl" <<'STUB'
#!/bin/sh
[ ! -e "$PROJECTS_DIR/../dead" ] || exit 22
printf '{"data":{"reloadConfigSuccess":true,"lastConfigTime":"%s"}}\n' "$(cat "$PROJECTS_DIR/../time" 2>/dev/null || echo 1)"
STUB
# flock: the real one where there is one
real=$(command -v flock || true)
cat > "$tmp/bin/flock" <<STUB
#!/bin/sh
[ -z "\${BUSY:-}" ] || exit 1
[ -z "$real" ] || exec "$real" "\$@"
STUB
chmod +x "$tmp/bin/"*
run() { rm -f "$tmp/calls"; PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" PROJECTS_DIR="$tmp/box" RELOAD_TRIES=2 sh "$here/project-deploy.sh" "$@" >/dev/null 2>&1; }
fail() { echo "FAIL: $1"; exit 1; }
# shellcheck disable=SC2010,SC2012
box() { ls -A "$tmp/box" | grep -vx .lock | tr '\n' ' '; }  # the lock file stays, unlocked
src=$tmp/scrape
put() { mkdir -p "$src/$(dirname "$1")"; echo "$2" > "$src/$1"; }

echo other > "$tmp/box/other.app.yml"
put a/metrics.yml good
put b/metrics.yml good
run work "$src" || fail "a good folder deploys"
[ "$(box)" = "other.app.yml work.a.metrics.yml work.b.metrics.yml " ] || fail "both on the box: $(box)"
grep -q kill "$tmp/calls" || fail "Prometheus was not reloaded"
rm -r "$src/b"
run work "$src" || fail "deploying after a removal"
[ "$(box)" = "other.app.yml work.a.metrics.yml " ] || fail "a removed file must leave the box: $(box)"
mkdir "$tmp/shared"; echo good > "$tmp/shared/s.yml"; ln -s "$tmp/shared/s.yml" "$src/a/linked.yml"
run work "$src" || fail "a symlinked file deploys"
[ -f "$tmp/box/work.a.linked.yml" ] || fail "a symlinked file must reach the box"
rm "$src/a/linked.yml"; run work "$src" || fail "removing the link"
echo "ok   mirrors the folder, another repository's files stay"

for bad in broken stuck dies; do
  put a/metrics.yml "$bad"; put c/new.yml good
  ! run work "$src" || fail "$bad must fail"
  [ "$(box)" = "other.app.yml work.a.metrics.yml " ] || fail "$bad left: $(box)"
  [ "$(cat "$tmp/box/work.a.metrics.yml")" = good ] || fail "$bad: the previous file must be back"
  rm -f "$tmp/dead"; rm -r "$src/c"
done
put a/metrics.yml better
# subshells: a variable set before a function call stays set in some shells
! (export UNMOUNTED=1; run work "$src") || fail "a folder the container does not see must fail"
! (export CUT=1; run work "$src") || fail "a cut upload must fail"
# macOS has no flock: there the lock is stubbed away and the refusal is faked
! (export BUSY=1; run work "$src") || fail "a second deploy at once must fail"
[ "$(cat "$tmp/box/work.a.metrics.yml")" = good ] || fail "none of those may change the file"
echo "ok   a refused, stuck, cut or blocked deploy leaves the box as it was"

# a run killed between the swap and the check leaves the good one in the backup
touch "$tmp/box/.lock"; mkdir "$tmp/box/.old.work"; echo good > "$tmp/box/.old.work/work.a.metrics.yml"
echo broken > "$tmp/box/work.a.metrics.yml"
put a/metrics.yml broken
! run work "$src" || fail "still refused"
[ "$(cat "$tmp/box/work.a.metrics.yml")" = good ] || fail "the killed run's backup must win"

mkdir "$tmp/empty"
! run work "$tmp/empty" || fail "an empty folder must not remove by accident"
(export ALLOW_EMPTY=1; run work "$tmp/empty") || fail "ALLOW_EMPTY removes everything"
[ "$(box)" = "other.app.yml " ] || fail "only this repository's files go: $(box)"
! run wo.rk "$src" || fail "a dot in the name would reach other files"
! run work "$tmp/missing" || fail "a missing folder must fail"
[ -z "$(ls -A "$tmp/home")" ] || fail "the script must not stay in the box's home"
echo "ok   recovers a killed run, removes all only when asked"
