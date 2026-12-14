#!/usr/bin/env bash
#
# What zoo.sh would get wrong silently: deploying a branch name or a tag that is not a release, rolling an image
# that is not pinned by digest, or putting a secret into an argument list where `ps` and the journal keep it.
# `ssh`, `scp`, `gh` and `op` are stubs on PATH; nothing leaves the machine.
# shellcheck disable=SC2016,SC2329,SC2034
set -u
src="$(cd "$(dirname "$0")" && pwd)"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
rc=0
ck() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; rc=1; fi; }

mkdir -p "$t/bin"
# Only the secret's own ssh reads stdin; any other would wait on the terminal.
cat >"$t/bin/ssh" <<'S'
#!/bin/sh
echo "ssh $*" >>"$LOG"
case "$*" in *put-secret*) cat >>"$STDIN" ;; esac
S
printf '#!/bin/sh\necho "scp $*" >>"$LOG"\n' >"$t/bin/scp"
cat >"$t/bin/op" <<'S'
#!/bin/sh
echo "op $*" >>"$LOG"
echo "s3cret-value-from-1password"
S
cat >"$t/bin/gh" <<'S'
#!/bin/sh
echo "gh $*" >>"$LOG"
# gh release download <tag> -R repo -p deploy.tar.gz -p image.txt -D dir
for a; do last=$a; done
echo "deploy" >"$last/deploy.tar.gz"
printf '%s\n' "${STUB_IMAGE:-ghcr.io/landsman/zoo-backend@sha256:$(printf 'c%.0s' $(seq 64))}" >"$last/image.txt"
S
chmod +x "$t/bin/"*

run() {
	: >"$t/log"; : >"$t/stdin"
	env PATH="$t/bin:$PATH" LOG="$t/log" STDIN="$t/stdin" ZOO_BOX=box.test ZOO_OP_VAULT=vault "$@" >"$t/out" 2>&1
}
logged() { grep -q -- "$1" "$t/log"; }

run "$src/zoo.sh" deploy main; r=$?
ck "a branch name is not a release" '[ "$r" -ne 0 ] && [ ! -s "$t/log" ]'
run "$src/zoo.sh" deploy v1.2; r=$?
ck "a half version is not a release" '[ "$r" -ne 0 ] && [ ! -s "$t/log" ]'

STUB_IMAGE='ghcr.io/landsman/zoo-backend:v0.1.0' run "$src/zoo.sh" deploy v0.1.0; r=$?
ck "an image without a digest is refused before the box is touched" '[ "$r" -ne 0 ] && ! logged "^ssh" && ! logged "^scp"'

run "$src/zoo.sh" deploy v0.1.0; r=$?
ck "a release is copied, installed and rolled by digest under systemd-run" '[ "$r" -eq 0 ] && logged "^scp" && logged "install-release.sh" && logged "systemd-run .*deploy.sh up ghcr.io/landsman/zoo-backend@sha256:c\{64\} v0.1.0"'

run "$src/zoo.sh" secrets; r=$?
ck "every secret is read from 1Password and written by name and mode" '[ "$r" -eq 0 ] && [ "$(grep -c "^op read" "$t/log")" -eq 8 ] && logged "put-secret.sh db_app_password 0444" && logged "put-secret.sh backup.env 0400"'
ck "no secret value is in any argument" '! grep -q "s3cret-value" "$t/log"'
ck "the value travels on stdin" '[ "$(grep -c s3cret-value "$t/stdin")" -eq 8 ]'

run env -u ZOO_OP_VAULT "$src/zoo.sh" secrets; r=$?
ck "no vault, no secrets" '[ "$r" -ne 0 ] && ! logged "^ssh"'

exit "$rc"
