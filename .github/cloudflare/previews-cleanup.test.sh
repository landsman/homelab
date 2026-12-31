#!/usr/bin/env bash
# What it would get wrong silently: deleting production, an open pull request's
# preview, or everything because the list of open ones could not be read.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/previews-cleanup.sh"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
rc=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; rc=1; fi; }

deployment() { printf '{"id":"%s","environment":"%s","deployment_trigger":{"metadata":{"branch":"%s"}}}' "$@"; }
printf '{"result":[%s,%s,%s]}' "$(deployment live production main)" "$(deployment open1 preview fe/open)" \
  "$(deployment gone1 preview fe/gone)" >"$t/1.json"
printf '{"result":[%s,%s]}' "$(deployment gone2 preview fe/gone)" "$(deployment near preview fe/open-2)" >"$t/2.json"
echo '{"result":[]}' >"$t/3.json"

# gh prints the open branches or fails; curl serves the pages and records deletes.
cat >"$t/gh" <<'S'
#!/usr/bin/env bash
[ -z "${GH_FAILS:-}" ] || exit 1
echo "$OPEN"
S
cat >"$t/curl" <<'S'
#!/usr/bin/env bash
for url; do :; done
case " $* " in
  *" DELETE "*) url=${url##*/}; echo "$url" >>"$T/deleted" ;;
  *) cat "$T/${url##*page=}.json" ;;
esac
S
chmod +x "$t/gh" "$t/curl"
export T=$t CF_ACCOUNT_ID=a CF_API_TOKEN=b
run() { : >"$t/deleted"; PATH="$t:$PATH" "$script" prune o/r previews >"$t/out" 2>&1; }

OPEN=fe/open run
check "deletes every preview without an open pull request, on every page" \
  "gone1?force=true gone2?force=true near?force=true" "$(paste -sd' ' "$t/deleted")"
check "says how many it deleted" "previews: 3 previews deleted" "$(cat "$t/out")"

OPEN='' run
check "with none open deletes all previews, and never production" \
  "open1?force=true gone1?force=true gone2?force=true near?force=true" "$(paste -sd' ' "$t/deleted")"

if GH_FAILS=1 run; then failed=no; else failed=yes; fi
check "deletes nothing when the open pull requests cannot be read" "yes " "$failed $(cat "$t/deleted")"
exit $rc
