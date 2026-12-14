#!/usr/bin/env bash
#
# Drives the zoo stack on its box from a laptop. The stack's own scripts are in the zoo repo's deploy/ folder and
# travel with a release; this only copies one over and calls them.
#
#   zoo.sh bootstrap                 copy the box helpers and run bootstrap.sh there (needs ZOO_AGE_RECIPIENT)
#   zoo.sh secrets                   write the secrets from 1Password to the box (needs ZOO_OP_VAULT)
#   zoo.sh deploy <vX.Y.Z>           take a release's deploy folder and image, roll the box to it
#   zoo.sh rollback                  roll the box to the image before the current one
#   zoo.sh status                    what runs on the box
#   zoo.sh restore-drill             restore the newest dump into a throwaway database, here (needs the age key)
#
# ZOO_BOX (default gus.pollos), ZOO_REPO (default landsman/zoo), ZOO_OP_VAULT, ZOO_DRILL_SOURCE.
# A secret travels over ssh stdin and is never an argument.
set -euo pipefail

BOX=${ZOO_BOX:-gus.pollos}
REPO=${ZOO_REPO:-landsman/zoo}
HERE=$(cd "$(dirname "$0")" && pwd)

# name:mode. The files containers read are 0444 and backup.env, read by systemd only, 0400.
SECRETS="db_admin_password:0444 db_owner_password:0444 db_app_password:0444 db_backup_password:0444 zoo_auth_tokens:0444 sentry_dsn:0444 tunnel_token:0444 backup.env:0400"

die() { echo "zoo: $*" >&2; exit 1; }
# The remote command is built here on purpose: the box name, secret names and the image are expanded on the laptop.
# shellcheck disable=SC2029
remote() { ssh "$BOX" "$@"; }

valid_tag() { [[ ${1:-} =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; }
valid_image() { [[ ${1:-} =~ ^[^@[:space:]]+@sha256:[0-9a-f]{64}$ ]]; }

bootstrap() {
	: "${ZOO_AGE_RECIPIENT:?set ZOO_AGE_RECIPIENT to the age public key}"
	scp -qr "$HERE/bootstrap.sh" "$HERE/box" "$BOX:/tmp/zoo-bootstrap/"
	remote "sudo ZOO_AGE_RECIPIENT=$ZOO_AGE_RECIPIENT sh /tmp/zoo-bootstrap/bootstrap.sh"
}

secrets() {
	: "${ZOO_OP_VAULT:?set ZOO_OP_VAULT to the vault that holds the zoo items}"
	local pair name mode
	for pair in $SECRETS; do
		name=${pair%%:*}
		mode=${pair##*:}
		op read "op://$ZOO_OP_VAULT/zoo $name/credential" | remote "sudo /srv/zoo/put-secret.sh $name $mode"
	done
}

deploy() {
	local tag=${1:-} dir image
	valid_tag "$tag" || die "give a release tag like v0.1.0"
	dir=$(mktemp -d)
	trap 'rm -rf "$dir"' RETURN
	gh release download "$tag" -R "$REPO" -p deploy.tar.gz -p image.txt -D "$dir"
	image=$(tr -d '[:space:]' <"$dir/image.txt")
	valid_image "$image" || die "image.txt of $tag does not hold an image by digest"
	scp -q "$dir/deploy.tar.gz" "$BOX:/tmp/zoo-deploy.tar.gz"
	remote "sudo /srv/zoo/install-release.sh /tmp/zoo-deploy.tar.gz"
	# systemd-run: a dropped ssh session must not kill a half-done deploy.
	remote "sudo systemd-run --collect --wait --pipe --unit zoo-deploy-$(date +%s) /srv/zoo/deploy/deploy.sh up $image $tag"
}

case ${1:-} in
	bootstrap) bootstrap ;;
	secrets) secrets ;;
	deploy) shift; deploy "$@" ;;
	rollback) remote "sudo systemd-run --collect --wait --pipe --unit zoo-rollback-$(date +%s) /srv/zoo/deploy/deploy.sh rollback" ;;
	status) remote "sudo /srv/zoo/deploy/deploy.sh status" ;;
	restore-drill)
		: "${ZOO_DRILL_SOURCE:?set ZOO_DRILL_SOURCE to the rclone path of the daily dumps}"
		: "${ZOO_OP_VAULT:?set ZOO_OP_VAULT}"
		key=$(mktemp)
		trap 'rm -f "$key"' EXIT
		op read "op://$ZOO_OP_VAULT/zoo age key/credential" >"$key"
		# The rclone remote of the bucket, as the box has it (backup.env); a drill reads the dumps with it.
		set -a
		# shellcheck disable=SC1090
		. <(op read "op://$ZOO_OP_VAULT/zoo backup.env/credential")
		set +a
		dir=$(mktemp -d)
		trap 'rm -f "$key"; rm -rf "$dir"' EXIT
		gh release download -R "$REPO" -p deploy.tar.gz -D "$dir"
		tar -xzf "$dir/deploy.tar.gz" -C "$dir"
		ZOO_DRILL_IDENTITY=$key ZOO_DRILL_BOX=$BOX "$dir/deploy/restore-drill.sh" run ;;
	*) sed -n '3,12p' "$0" >&2; exit 2 ;;
esac
