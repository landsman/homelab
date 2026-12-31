#!/usr/bin/env bash
# Deletes the Cloudflare Pages previews of branches with no open pull request.
#
#   previews-cleanup.sh prune <owner/repo> <pages project>   needs GH_TOKEN, CF_ACCOUNT_ID and CF_API_TOKEN
#   previews-cleanup.sh stale <open branches> < pages.json   ids to delete; the branches one per line
set -euo pipefail

# Production is never listed, whatever branch it was deployed from.
stale() {
  jq -r --arg open "$1" '($open | split("\n")) as $open
    | .result[]
    | select(.environment == "preview")
    | select(.deployment_trigger.metadata.branch | IN($open[]) | not)
    | .id'
}

cloudflare() {
  curl -sS --fail-with-body --retry 3 -H "Authorization: Bearer $CF_API_TOKEN" "$@"
}

prune() {
  local repo=$1 project=$2 open page body all='' ids id n=0
  local api="https://api.cloudflare.com/client/v4/accounts/$CF_ACCOUNT_ID/pages/projects/$project/deployments"
  # On a line of its own, so a failed call stops here instead of reading as "none open".
  open=$(gh pr list --repo "$repo" --state open --limit 1000 --json headRefName --jq '.[].headRefName')
  # Every page is read before the first delete, which would shift the ones after it.
  for ((page = 1; ; page++)); do
    body=$(cloudflare "$api?env=preview&per_page=25&page=$page")
    [ "$(jq '.result | length' <<<"$body")" -gt 0 ] || break
    all+=$body
  done
  ids=$(stale "$open" <<<"$all")
  for id in $ids; do
    # force: the newest one of a branch holds its address, and is refused without it.
    cloudflare -X DELETE "$api/$id?force=true" >/dev/null
    n=$((n + 1))
  done
  echo "$project: $n previews deleted"
}

case ${1:-} in
  stale) stale "${2-}" ;;
  prune) shift; prune "$@" ;;
  *) sed -n '2,5p' "$0" >&2; exit 2 ;;
esac
