#!/bin/sh
# A real repo and the real rsync, with "box:" pointed at a local folder: a preview must
# change nothing, and a deploy must copy main only, delete nothing and keep what it replaced.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/box" "$tmp/box/app"
cat > "$tmp/bin/rsync" <<STUB
#!/bin/sh
n=\$#
for a; do case \$a in box:*) a=$tmp/box/\${a#box:} ;; esac; set -- "\$@" "\$a"; done
shift \$n
# the PATH without this stub, or a shim of the real one would find it again
PATH='$PATH' exec rsync "\$@"
STUB
# shellcheck disable=SC2016 # the stub expands it, not this script
printf '#!/bin/sh\necho "$2" >> "$CALLS"\n' > "$tmp/bin/ssh"
chmod +x "$tmp/bin/rsync" "$tmp/bin/ssh"

g() { git -C "$tmp/repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/repo" 2>/dev/null
mkdir "$tmp/repo/app"
echo merged > "$tmp/repo/app/config"
g add -A && g commit -qm one && g push -q origin HEAD:main
echo unmerged > "$tmp/repo/app/config"
echo untracked > "$tmp/repo/app/stray"
echo old > "$tmp/box/app/config"
echo secret > "$tmp/box/app/.env"

deploy() { (cd "$tmp/repo/app" && PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" CONFIRM="$1" "$here/pi-deploy.sh" app box app "make up" >/dev/null); }
fail() { echo "FAIL: $1"; exit 1; }

deploy ""
[ "$(cat "$tmp/box/app/config")" = old ] || fail "a preview changed the box"
[ ! -e "$tmp/calls" ] || fail "a preview ran the command"
deploy yes
[ "$(cat "$tmp/box/app/config")" = merged ] || fail "the box does not hold main"
[ ! -e "$tmp/box/app/stray" ] || fail "an untracked file was copied"
[ "$(cat "$tmp/box/app/.env")" = secret ] || fail ".env was touched"
[ "$(cat "$tmp"/box/app/.deploy-backup/*/config)" = old ] || fail "the replaced file was not kept"
grep -qx "cd 'app' && make up" "$tmp/calls" || fail "the command did not run in the folder"
echo ok
