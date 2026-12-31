#!/usr/bin/env bash
# Posts the preview link on a PR as a new comment, after hiding the earlier
# ones as outdated, so the newest link is always the one at the bottom.
#
#   preview-comment.sh post <site> <owner/repo> <pr> <url> <commit>   needs GH_TOKEN
#   preview-comment.sh stale <site> < comments.json   node ids of the comments to hide
set -euo pipefail

# Earlier preview comments of the site by the bot that are not hidden yet.
stale() {
  jq -r --arg m "$1 preview:" '.[]
    | select(.user.login == "github-actions[bot]")
    | select(.body | startswith($m))
    | .node_id'
}

post() {
  local site=$1 repo=$2 pr=$3 url=$4 commit=$5 id
  # Hidden comments come back too; minimizing one twice is harmless.
  gh api --paginate "repos/$repo/issues/$pr/comments" | jq -s add | stale "$site" |
    while read -r id; do
      # shellcheck disable=SC2016 # $id is a GraphQL variable, not a shell one
      gh api graphql -f id="$id" \
        -f query='mutation($id: ID!) { minimizeComment(input: {subjectId: $id, classifier: OUTDATED}) { clientMutationId } }' >/dev/null
    done
  gh pr comment "$pr" --repo "$repo" --body "$site preview: $url (commit $commit)"
}

case ${1:-} in
  stale) stale "${2:?site}" ;;
  post) shift; post "$@" ;;
  *) sed -n '2,6p' "$0" >&2; exit 2 ;;
esac
