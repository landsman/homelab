#!/bin/sh
# private-deploy.sh keeps a refused file off the box, with ssh and docker stubbed.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/box"
# the "box" is a folder here: ssh runs the command locally
# shellcheck disable=SC2016
printf '#!/bin/sh\nshift\nexec sh -c "$1"\n' > "$tmp/bin/ssh"
# docker: the check fails on a file saying "broken"; a reload moves the success time unless it says "stuck"
cat > "$tmp/bin/docker" <<'STUB'
#!/bin/sh
echo "$1 $3" >> "$CALLS"
case "$*" in
  "exec prometheus test -f "*) [ -z "${UNMOUNTED:-}" ] ;;
  *promtool*) ! grep -q broken "$PRIVATE_DIR"/*.yml ;;
  *wget*) echo "prometheus_config_last_reload_success_timestamp_seconds $(cat "$PRIVATE_DIR/../time" 2>/dev/null || echo 1)" ;;
  kill*) grep -q stuck "$PRIVATE_DIR"/*.yml 2>/dev/null || echo "$(date +%s).$$" > "$PRIVATE_DIR/../time" ;;
esac
STUB
chmod +x "$tmp/bin/"*
run() { rm -f "$tmp/calls"; PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" PRIVATE_DIR="$tmp/box" RELOAD_TRIES=2 sh "$here/private-deploy.sh" "$@" >/dev/null 2>&1; }
fail() { echo "FAIL: $1"; exit 1; }

echo good > "$tmp/app.yml"
run "$tmp/app.yml" || fail "a good file deploys"
[ "$(cat "$tmp/box/app.yml")" = good ] || fail "the file is not on the box"
grep -q kill "$tmp/calls" || fail "Prometheus was not reloaded"

echo broken > "$tmp/app.yml"
! run "$tmp/app.yml" || fail "a refused file must fail"
[ "$(cat "$tmp/box/app.yml")" = good ] || fail "the previous file must be back"
! grep -q kill "$tmp/calls" || fail "a refused file must not reload"

echo broken > "$tmp/new.yml"
! run "$tmp/new.yml" || fail "a refused new file must fail"
[ ! -e "$tmp/box/new.yml" ] || fail "a refused new file must be removed"
[ "$(ls -A "$tmp/box")" = app.yml ] || fail "something was left behind"

echo stuck > "$tmp/app.yml"
! run "$tmp/app.yml" || fail "a reload Prometheus did not take must fail"
[ "$(cat "$tmp/box/app.yml")" = good ] || fail "the previous file must be back after a stuck reload"

echo better > "$tmp/app.yml"
! UNMOUNTED=1 run "$tmp/app.yml" || fail "a folder the container does not see must fail"
[ "$(cat "$tmp/box/app.yml")" = good ] || fail "the previous file must be back"
mkdir "$tmp/box/.lock"
! run "$tmp/app.yml" || fail "a second deploy at once must fail"
[ -d "$tmp/box/.lock" ] || fail "the other deploy's lock must stay"
rmdir "$tmp/box/.lock"
# ssh that loses the end of the file
# shellcheck disable=SC2016
printf '#!/bin/sh\nshift\nhead -c 2 | sh -c "$1"\n' > "$tmp/bin/ssh"
! run "$tmp/app.yml" || fail "a cut upload must fail"
[ "$(cat "$tmp/box/app.yml")" = good ] || fail "a cut upload must not land"
[ "$(ls -A "$tmp/box")" = app.yml ] || fail "something was left behind"

echo good > "$tmp/x.yaml"; echo good > "$tmp/-x.yml"
! run "$tmp/x.yaml" || fail "a name Prometheus would not read must fail"
! run "$tmp/-x.yml" || fail "a name that reads as an option must fail"
! run "$tmp/missing.yml" || fail "a missing file must fail"
echo ok
