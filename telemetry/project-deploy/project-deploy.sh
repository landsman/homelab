#!/bin/sh
# For a project repository's deploy: puts one scrape file beside the public config on the Pi and
# reloads Prometheus, or leaves what was there when the file does not check out.
#   project-deploy.sh <project> <file.yml> [ssh host of the Pi, as the Docker user]
# On the box it is <project>-<file.yml>: the folder is flat, so two projects must not collide.
set -eu
project=${1:?usage: project-deploy.sh <project> <file.yml> [ssh host]}
file=${2:?usage: project-deploy.sh <project> <file.yml> [ssh host]}
box=${3:-containers@nas.local}
name=$project-$(basename "$file")
case $name in
  *[!A-Za-z0-9._-]* | .* | -*) echo "letters, digits, dot, dash and underscore only, not first a dot or dash: $name" >&2; exit 1 ;;
  *.yml) ;;
  *) echo "Prometheus reads *.yml only: $name" >&2; exit 1 ;;
esac
[ -s "$file" ] || { echo "no such file, or empty: $file" >&2; exit 1; }
# a connection lost mid-upload looks like the end of the file, so the box counts
size=$(($(wc -c < "$file")))

here=$(cd "$(dirname "$0")" && pwd)
# the file takes stdin, so the script goes over first; it removes itself on the box
script=.project-deploy.$$.sh
# shellcheck disable=SC2029
ssh "$box" "cat > $script" < "$here/on-pi.sh"
# shellcheck disable=SC2029
ssh "$box" "sh $script '$name' '$size'" < "$file"
