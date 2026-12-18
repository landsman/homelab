#!/bin/sh
# private-deploy.sh keeps a refused file off the box, with ssh and docker stubbed.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/box"
# the "box" is a folder here: ssh runs the command locally
# shellcheck disable=SC2016
printf '#!/bin/sh\nshift\nexec sh -c "$1"\n' > "$tmp/bin/ssh"
# docker: the check fails when the box holds a file saying "broken"
cat > "$tmp/bin/docker" <<'STUB'
#!/bin/sh
echo "$1" >> "$CALLS"
[ "$1" != exec ] || ! grep -q broken "$PRIVATE_DIR"/*.yml
STUB
chmod +x "$tmp/bin/"*
run() { rm -f "$tmp/calls"; PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" PRIVATE_DIR="$tmp/box" sh "$here/private-deploy.sh" "$@" >/dev/null 2>&1; }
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

echo good > "$tmp/x.yaml"
! run "$tmp/x.yaml" || fail "a name Prometheus would not read must fail"
! run "$tmp/missing.yml" || fail "a missing file must fail"
echo ok
