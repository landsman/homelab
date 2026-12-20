#!/bin/sh
# A real repo and the real rsync, with "box:" pointed at a local folder: a preview must
# change nothing, and a deploy must copy main only, delete nothing and keep what it replaced.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/box"
cat > "$tmp/bin/rsync" <<STUB
#!/bin/sh
n=\$#
for a; do case \$a in box:*) a=$tmp/box/\${a#box:} ;; esac; set -- "\$@" "\$a"; done
shift \$n
# the PATH without this stub, or a shim of the real one would find it again
PATH='$PATH' exec rsync "\$@"
STUB
# shellcheck disable=SC2016 # the stub expands it, not this script
printf '#!/bin/sh\necho "$2" >> "$CALLS"\ncase $2 in mkdir* | test*) cd "$BOX" && sh -c "$2" ;; esac\n' > "$tmp/bin/ssh"
chmod +x "$tmp/bin/rsync" "$tmp/bin/ssh"

g() { git -C "$tmp/repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/repo" 2>/dev/null
mkdir "$tmp/repo/app"
echo merged > "$tmp/repo/app/config"
g add -A && g commit -qm one && g push -q origin HEAD:main
echo unmerged > "$tmp/repo/app/config"
echo untracked > "$tmp/repo/app/stray"

deploy() { (cd "$tmp/repo/app" && PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" BOX="$tmp/box" CONFIRM="$1" "$here/pi-deploy.sh" app box new/app "make up" >/dev/null); }
fail() { echo "FAIL: $1"; exit 1; }

umask 077
# a box that never had the folder, parents included
deploy yes
[ "$(cat "$tmp/box/new/app/config")" = merged ] || fail "a missing folder was not made"
[ -n "$(find "$tmp/box/new/app/config" -perm 644)" ] || fail "a strict umask here reached the box"
echo old > "$tmp/box/new/app/config"
echo secret > "$tmp/box/new/app/.env"
rm "$tmp/calls"
deploy ""
[ "$(cat "$tmp/box/new/app/config")" = old ] || fail "a preview changed the box"
[ ! -e "$tmp/calls" ] || fail "a preview ran the command"
deploy yes
[ "$(cat "$tmp/box/new/app/config")" = merged ] || fail "the box does not hold main"
[ ! -e "$tmp/box/new/app/stray" ] || fail "an untracked file was copied"
[ "$(cat "$tmp/box/new/app/.env")" = secret ] || fail ".env was touched"
[ "$(cat "$tmp"/box/new/app/.deploy-backup/*/config)" = old ] || fail "the replaced file was not kept"
grep -qx "cd 'new/app' && make up" "$tmp/calls" || fail "the command did not run in the folder"
# shellcheck disable=SC2030,SC2031 # each case sets its own NEEDS, in its own subshell on purpose
if (export NEEDS=missing; deploy yes) 2>/dev/null; then fail "a missing file on the box must stop it"; fi
echo 'URL=' >> "$tmp/box/new/app/.env"
# shellcheck disable=SC2030,SC2031
if (export NEEDS=.env:URL; deploy yes) 2>/dev/null; then fail "a variable with no value must stop it"; fi
echo 'URL=x' >> "$tmp/box/new/app/.env"
# shellcheck disable=SC2031
(export NEEDS=.env:URL; deploy yes) || fail "a variable with a value must let it through"
echo ok
