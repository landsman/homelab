#!/bin/sh
# For a project repository's deploy: makes the Pi's scrape files of that repository match a folder,
# removed ones included, and reloads Prometheus, or leaves what was there when they do not check out.
#   project-deploy.sh <repository name> <scrape folder> [ssh host of the Pi, as the Docker user]
# scrape/my-app/metrics.yml of repository "work" is work.my-app.metrics.yml on the box: the folder
# there is flat, and the name in front keeps one repository from removing another's files.
# ALLOW_EMPTY=1 removes all of them, from a folder with no *.yml.
set -eu
usage='usage: project-deploy.sh <repository name> <scrape folder> [ssh host]'
repo=${1:?$usage}
dir=${2:?$usage}
box=${3:-containers@nas.local}
# no dot: the dot is what ends the name on the box
case $repo in *[!A-Za-z0-9_-]* | -*) echo "letters, digits, dash and underscore only, not first a dash: $repo" >&2; exit 1 ;; esac
[ -d "$dir" ] || { echo "no such folder: $dir" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/files"
# -L: a symlinked file counts, or it would be removed from the box
(cd "$dir" && find -L . -name '*.yml') > "$tmp/list"
while IFS= read -r path; do
  rel=${path#./}
  case $rel in *[!A-Za-z0-9._/-]*) echo "letters, digits, dot, dash and underscore only: $rel" >&2; exit 1 ;; esac
  name=$repo.$(printf %s "$rel" | tr / .)
  [ ! -e "$tmp/files/$name" ] || { echo "two files would both be $name" >&2; exit 1; }
  cp "$dir/$rel" "$tmp/files/$name"
done < "$tmp/list"
[ -s "$tmp/list" ] || [ -n "${ALLOW_EMPTY:-}" ] || { echo "no *.yml in $dir; ALLOW_EMPTY=1 removes everything of $repo" >&2; exit 1; }
# without it macOS adds ._ files to the archive
COPYFILE_DISABLE=1 tar -cf "$tmp/files.tar" -C "$tmp/files" .
# a connection lost mid-upload looks like the end of the file, so the box counts
size=$(($(wc -c < "$tmp/files.tar")))

here=$(cd "$(dirname "$0")" && pwd)
# the files take stdin, so the script goes over first; it removes itself on the box
script=.project-deploy.$$.sh
# shellcheck disable=SC2029
ssh "$box" "cat > $script" < "$here/on-pi.sh"
# shellcheck disable=SC2029
ssh "$box" "sh $script '$repo' '$size'" < "$tmp/files.tar"
