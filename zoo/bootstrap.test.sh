#!/usr/bin/env bash
#
# What bootstrap.sh and the two helpers would get wrong silently: a secrets folder others can read, an existing
# .env overwritten, a secret written as an empty file, a half-unpacked release replacing the working one.
# Everything happens under a throwaway root; no package, no systemd.
# shellcheck disable=SC2016,SC2329,SC2034
set -u
src="$(cd "$(dirname "$0")" && pwd)"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
rc=0
ck() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; rc=1; fi; }
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

export ZOO_ROOT=$t/root ZOO_SKIP_PACKAGES=1 ZOO_SKIP_SYSTEMD=1
zoo=$ZOO_ROOT/srv/zoo
sh "$src/bootstrap.sh" >/dev/null 2>&1; r=$?
ck "no age key, no bootstrap" '[ "$r" -ne 0 ] && [ ! -d "$zoo" ]'
ZOO_AGE_RECIPIENT=notakey sh "$src/bootstrap.sh" >/dev/null 2>&1; r=$?
ck "a value that is not an age public key is refused" '[ "$r" -ne 0 ]'

ZOO_AGE_RECIPIENT=age1testkey sh "$src/bootstrap.sh" >/dev/null 2>&1; r=$?
ck "bootstrap lays out the folders" '[ "$r" -eq 0 ] && [ -d "$zoo/secrets" ] && [ -d "$zoo/backups" ] && [ -d "$zoo/state" ]'
ck "the secrets folder is private" '[ "$(mode "$zoo/secrets")" = 700 ]'
ck "the helpers and the backup timer are installed" '[ -x "$zoo/put-secret.sh" ] && [ -x "$zoo/install-release.sh" ] && [ -f "$ZOO_ROOT/etc/systemd/system/zoo-backup.timer" ]'
ck ".env names the age recipient and holds no secret" 'grep -q "^ZOO_AGE_RECIPIENT=age1testkey" "$zoo/.env" && ! grep -qi "password\|token" "$zoo/.env"'

echo "ZOO_BOX_TZ=custom" >>"$zoo/.env"
ZOO_AGE_RECIPIENT=age1other sh "$src/bootstrap.sh" >/dev/null 2>&1
ck "a second run keeps the .env that is there" 'grep -q "ZOO_BOX_TZ=custom" "$zoo/.env" && grep -q "age1testkey" "$zoo/.env"'

# put-secret.sh
export ZOO_SECRETS_DIR=$zoo/secrets
printf 'hunter2' | "$zoo/put-secret.sh" db_app_password 0444 >/dev/null
ck "a secret is written with its mode" '[ "$(cat "$zoo/secrets/db_app_password")" = hunter2 ] && [ "$(mode "$zoo/secrets/db_app_password")" = 444 ]'
printf 'x=1' | "$zoo/put-secret.sh" backup.env 0400 >/dev/null
ck "backup.env is readable by its owner only" '[ "$(mode "$zoo/secrets/backup.env")" = 400 ]'
: | "$zoo/put-secret.sh" db_app_password 0444 >/dev/null 2>&1; r=$?
ck "an empty secret fails and leaves the old value" '[ "$r" -ne 0 ] && [ "$(cat "$zoo/secrets/db_app_password")" = hunter2 ]'
printf 'x' | "$zoo/put-secret.sh" ../evil 0444 >/dev/null 2>&1; r=$?
ck "a name with a slash is refused" '[ "$r" -ne 0 ]'
printf 'x' | "$zoo/put-secret.sh" db_app_password 0777 >/dev/null 2>&1; r=$?
ck "a mode other than 0400 and 0444 is refused" '[ "$r" -ne 0 ]'
ck "no temporary file is left behind" '[ -z "$(find "$zoo/secrets" -name ".put.*")" ]'

# install-release.sh
export ZOO_ROOT_DIR=$zoo
mkdir -p "$t/rel/deploy" && printf '#!/bin/sh\necho v1\n' >"$t/rel/deploy/deploy.sh" && chmod +x "$t/rel/deploy/deploy.sh"
tar -czf "$t/v1.tar.gz" -C "$t/rel" deploy
"$zoo/install-release.sh" "$t/v1.tar.gz" >/dev/null
ck "a release replaces the deploy folder" '[ "$("$zoo/deploy/deploy.sh")" = v1 ]'
mkdir -p "$t/bad/deploy" && echo nothing >"$t/bad/deploy/README"; tar -czf "$t/bad.tar.gz" -C "$t/bad" deploy
"$zoo/install-release.sh" "$t/bad.tar.gz" >/dev/null 2>&1; r=$?
ck "a tarball without deploy.sh is refused and the working folder stays" '[ "$r" -ne 0 ] && [ "$("$zoo/deploy/deploy.sh")" = v1 ]'
exit "$rc"
