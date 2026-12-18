#!/bin/sh
# project-deploy.sh keeps a refused file off the box, with ssh and docker stubbed.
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
  *wget*) [ ! -e "$PROJECTS_DIR/../dead" ] || exit 1
    echo "prometheus_config_last_reload_success_timestamp_seconds $(cat "$PROJECTS_DIR/../time" 2>/dev/null || echo 1)" ;;
  kill*) if grep -q dies "$PROJECTS_DIR"/*.yml 2>/dev/null; then : > "$PROJECTS_DIR/../dead"; fi
    grep -q stuck "$PROJECTS_DIR"/*.yml 2>/dev/null || echo "$(date +%s).$$" > "$PROJECTS_DIR/../time" ;;
esac
STUB
chmod +x "$tmp/bin/"*
run() { rm -f "$tmp/calls"; PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" PROJECTS_DIR="$tmp/box" RELOAD_TRIES=2 sh "$here/project-deploy.sh" "$@" >/dev/null 2>&1; }
fail() { echo "FAIL: $1"; exit 1; }

echo good > "$tmp/app.yml"
run my "$tmp/app.yml" || fail "a good file deploys"
[ "$(cat "$tmp/box/my-app.yml")" = good ] || fail "the file is not on the box"
grep -q kill "$tmp/calls" || fail "Prometheus was not reloaded"

echo broken > "$tmp/app.yml"
! run my "$tmp/app.yml" || fail "a refused file must fail"
[ "$(cat "$tmp/box/my-app.yml")" = good ] || fail "the previous file must be back"
! grep -q kill "$tmp/calls" || fail "a refused file must not reload"

echo broken > "$tmp/new.yml"
! run my "$tmp/new.yml" || fail "a refused new file must fail"
[ ! -e "$tmp/box/my-new.yml" ] || fail "a refused new file must be removed"
[ "$(ls -A "$tmp/box")" = my-app.yml ] || fail "something was left behind"

echo stuck > "$tmp/app.yml"
! run my "$tmp/app.yml" || fail "a reload Prometheus did not take must fail"
[ "$(cat "$tmp/box/my-app.yml")" = good ] || fail "the previous file must be back after a stuck reload"

echo dies > "$tmp/app.yml"
! run my "$tmp/app.yml" || fail "a Prometheus that died on reload must fail"
[ "$(cat "$tmp/box/my-app.yml")" = good ] || fail "the previous file must be back after a death"
rm "$tmp/dead"

# a run killed between the swap and the check leaves the good one in the backup
echo broken > "$tmp/box/my-app.yml"; echo good > "$tmp/box/.my-app.yml.old"
echo broken > "$tmp/app.yml"
! run my "$tmp/app.yml" || fail "still refused"
[ "$(cat "$tmp/box/my-app.yml")" = good ] || fail "the killed run's backup must win"

echo better > "$tmp/app.yml"
! UNMOUNTED=1 run my "$tmp/app.yml" || fail "a folder the container does not see must fail"
[ "$(cat "$tmp/box/my-app.yml")" = good ] || fail "the previous file must be back"
mkdir "$tmp/box/.lock"
! run my "$tmp/app.yml" || fail "a second deploy at once must fail"
[ -d "$tmp/box/.lock" ] || fail "the other deploy's lock must stay"
rmdir "$tmp/box/.lock"
! CUT=1 run my "$tmp/app.yml" || fail "a cut upload must fail"
[ "$(cat "$tmp/box/my-app.yml")" = good ] || fail "a cut upload must not land"
[ "$(ls -A "$tmp/box")" = my-app.yml ] || fail "something was left behind"

echo good > "$tmp/x.yaml"
! run my "$tmp/x.yaml" || fail "a name Prometheus would not read must fail"
! run -x "$tmp/app.yml" || fail "a name that reads as an option must fail"
! run ../up "$tmp/app.yml" || fail "a project name must not be a path"
! run my "$tmp/missing.yml" || fail "a missing file must fail"
[ -z "$(ls -A "$tmp/home")" ] || fail "the script must not stay in the box's home"
echo ok
