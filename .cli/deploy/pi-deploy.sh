#!/bin/sh
# Brings a folder on a box up to what origin/main holds, then runs a command there.
# Without CONFIRM=yes it only lists what would change.
#   pi-deploy.sh <folder in the repo> <ssh host> <folder on the box> <command>
#
# The source is main itself, never the checkout, so nothing unmerged can reach the box.
# Nothing is deleted there, so .env, secrets and data stay, and so does a file that was
# removed from the repo. What gets overwritten is kept in .deploy-backup/ beside it.
set -eu

app=$1 box=$2 dir=$3 apply=$4
root=$(git rev-parse --show-toplevel)
git -C "$root" fetch -q origin main
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# ONLY="path path" narrows it, for a folder the box needs a few files of
# shellcheck disable=SC2086 # a list of paths, split on purpose
git -C "$root" -c tar.umask=022 archive origin/main -- ${ONLY:-"$app"} | tar -xpf - -C "$tmp" # -p, or a strict umask here reaches the box

# by content (-c), so a file that only has a newer date is not a change
copy() { rsync -rlpc --itemize-changes --exclude='*.test.ts' --exclude='*.test.sh' "$@" "$tmp/$app/" "$box:$dir/"; }

echo "origin/main $(git -C "$root" rev-parse --short origin/main): $app -> $box:$dir"
# NEEDS="file file": what only the box has and the command cannot run without. Looked for
# before anything is copied: new files beside a missing .env break the stack's own make targets
for f in ${NEEDS:-}; do
  # shellcheck disable=SC2029
  ssh "$box" "test -s '$dir/$f'" || { echo "$box:$dir/$f is missing or empty, nothing copied" >&2; exit 1; }
done
if [ "${CONFIRM:-}" != yes ]; then
  copy --dry-run
  echo "preview, nothing changed. CONFIRM=yes copies these and runs: $apply"
  exit 0
fi
# shellcheck disable=SC2029
ssh "$box" "mkdir -p '$dir'"
copy --backup --backup-dir=".deploy-backup/$(date +%Y%m%d-%H%M%S)"
# shellcheck disable=SC2029 # the folder and the command are meant to expand here
ssh "$box" "cd '$dir' && $apply"
