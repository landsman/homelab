#!/bin/sh
# Installed on the box as /srv/zoo/install-release.sh. Replaces /srv/zoo/deploy with the folder of a release,
# all or nothing: the old one stays until the new one is unpacked.
#
#   install-release.sh <deploy.tar.gz>
set -eu

tarball=${1:?usage: install-release.sh <deploy.tar.gz>}
root=${ZOO_ROOT_DIR:-/srv/zoo}

new=$(mktemp -d "$root/.release.XXXXXX")
trap 'rm -rf "$new"' EXIT
tar -xzf "$tarball" -C "$new"
[ -x "$new/deploy/deploy.sh" ] || { echo "install-release: no deploy/deploy.sh in $tarball" >&2; exit 1; }
rm -rf "$root/deploy.old"
[ -d "$root/deploy" ] && mv "$root/deploy" "$root/deploy.old"
mv "$new/deploy" "$root/deploy"
echo "install-release: $root/deploy replaced"
