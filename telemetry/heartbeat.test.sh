#!/bin/sh
# heartbeat.sh pings only a healthy stack, and never puts the URL on a command line.
set -eu
cd "$(dirname "$0")"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
echo 'https://example.invalid/heartbeat/s3cret' > "$tmp/url"

# a stand-in curl: DOWN names a port that fails, LOGS is Loki's answer
cat > "$tmp/curl" <<'STUB'
#!/bin/sh
echo "$*" >> "$STATE/args"
case "$*" in
  *"-K -"*) cat >> "$STATE/pinged" ;;
  *":$DOWN/"*) exit 22 ;;
  *last_reload_successful*) echo "$RELOAD" ;;
  *:3215/*) case "$*" in
      *"$QUIET"*) echo '{"data":{"result":[]}}' ;;
      *) echo "$LOGS" ;;
    esac ;;
esac
STUB
chmod +x "$tmp/curl"

some='{"data":{"result":[{"value":[1,"5"]}]}}'
none='{"data":{"result":[]}}'
loaded=$some
run() { rm -f "$tmp/pinged" "$tmp/args"; PATH="$tmp:$PATH" STATE="$tmp" DOWN="$1" LOGS="$2" QUIET="${3:-nothing}" RELOAD="${4:-$loaded}" HEARTBEAT_URL_FILE="$tmp/url" ./heartbeat.sh >/dev/null 2>&1; }
fail() { echo "FAIL: $1"; exit 1; }

run 0 "$some" || fail "a healthy stack exits 0"
grep -q s3cret "$tmp/pinged" || fail "a healthy stack pings"
! grep -q s3cret "$tmp/args" || fail "the URL reached a command line"
echo "ok   pings a healthy stack, URL only on stdin"
for job in docker journal; do
  grep -qF "{job=\"$job\"}" "$tmp/args" || fail "$job logs are not asked for on their own"
done

for port in 3211 3210 3215; do
  ! run "$port" "$some" || fail "port $port down must fail"
  [ ! -e "$tmp/pinged" ] || fail "port $port down must not ping"
done
! run 0 "$none" || fail "no fresh logs must fail"
[ ! -e "$tmp/pinged" ] || fail "no fresh logs must not ping"
for job in docker journal; do
  ! run 0 "$some" "$job" || fail "no fresh $job logs must fail"
  [ ! -e "$tmp/pinged" ] || fail "no fresh $job logs must not ping"
done
! run 0 "$some" nothing "$none" || fail "a refused config must fail"
[ ! -e "$tmp/pinged" ] || fail "a refused config must not ping"
echo "ok   stays silent when a part is down or logs stopped"

: > "$tmp/url"
! run 0 "$some" || fail "an empty URL file must fail"
echo "ok   refuses without a URL"
