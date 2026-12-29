#!/bin/sh
# heartbeat.sh pings only a healthy stack, and never puts the URL on a command line.
set -eu
cd "$(dirname "$0")"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
echo 'https://example.invalid/heartbeat/s3cret' > "$tmp/url"
echo 'https://example.invalid/heartbeat/al3rts' > "$tmp/alerts"
echo 'machine 127.0.0.1 login heartbeat password p4ss' > "$tmp/netrc"

# a stand-in curl: DOWN names a port that fails, LOGS is Loki's answer, RULES Prometheus's rules.
# A ping is logged as its URL, then the body it sent, if any
cat > "$tmp/curl" <<'STUB'
#!/bin/sh
echo "$*" >> "$STATE/args"
case "$*" in
  *"-K -"*)
    u=$(sed -n 's/^url = "\(.*\)"$/\1/p'); echo "$u" >> "$STATE/pinged"
    case $u in *"${FAILPING:-none}"*) exit 22 ;; esac
    for a; do case $a in @*) cat "${a#@}" >> "$STATE/pinged" ;; esac; done ;;
  *":$DOWN/"*) exit 22 ;;
  *last_reload_successful*) echo "$RELOAD" ;;
  *api/v1/rules*) case "$*" in *":$DOWN/"*) exit 22 ;; esac; cat "$STATE/rules" ;;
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
run() { rm -f "$tmp/pinged" "$tmp/args"; PATH="$tmp:$PATH" STATE="$tmp" DOWN="$1" LOGS="$2" QUIET="${3:-nothing}" RELOAD="${4:-$loaded}" HEARTBEAT_URL_FILE="$tmp/url" ALERTS_URL_FILE="$tmp/alerts" ALERTS_STATE_FILE="$tmp/state" HEARTBEAT_NETRC="$tmp/netrc" ./heartbeat.sh >/dev/null 2>&1; }
# rules [firing alert] [rule error] [count] [summary] [health]: Prometheus's /api/v1/rules, as two groups.
# Rule0, the one that fires or breaks, sits in the second group, so reading only "storage" loses it.
rules() {
  jq -n --arg fire "${1:-}" --arg bad "${2:-}" --argjson n "${3:-17}" --arg sum "${4:-nas /: almost full}" --arg health "${5:-ok}" '[range($n) as $i | {
    name: "Rule\($i)", health: (if $i == 0 and $bad != "" then "err" elif $i == 0 then $health else "ok" end), lastError: $bad,
    alerts: (if $i == 0 and $fire != "" then [{state: "firing", labels: {alertname: $fire, severity: "critical"}, annotations: {summary: $sum}},
                                            {state: "pending", labels: {alertname: "Pending", severity: "warning"}, annotations: {summary: "not yet"}}] else [] end)
  }] | {data: {groups: [{name: "storage", rules: .[1:7]}, {name: "disks", rules: ([.[0]] + .[7:])}]}}' > "$tmp/rules"
}
rules
fail() { echo "FAIL: $1"; exit 1; }

run 0 "$some" || fail "a healthy stack exits 0"
grep -qx 'https://example.invalid/heartbeat/s3cret' "$tmp/pinged" || fail "a healthy stack pings"
grep -qx 'https://example.invalid/heartbeat/al3rts' "$tmp/pinged" || fail "no firing alert pings the alerts heartbeat"
! grep -q 'al3rts/fail' "$tmp/pinged" || fail "no firing alert must not fail"
! grep -q 's3cret\|al3rts' "$tmp/args" || fail "a URL reached a command line"
! grep -q 'p4ss' "$tmp/args" || fail "the gateway password reached a command line"
for port in 3210 3215; do
  ! grep "127.0.0.1:$port/" "$tmp/args" | grep -qv -- "--netrc-file $tmp/netrc" || fail "a call to $port went without the gateway login"
done
echo "ok   pings a healthy stack, URL only on stdin"
for job in docker journal; do
  grep -qF "{job=\"$job\"}" "$tmp/args" || fail "$job logs are not asked for on their own"
done

for port in 3211 3210 3215; do
  ! run "$port" "$some" || fail "port $port down must fail"
  ! grep -q s3cret "$tmp/pinged" 2>/dev/null || fail "port $port down must not ping"
  [ "$port" != 3210 ] || ! grep -q al3rts "$tmp/pinged" 2>/dev/null || fail "Prometheus down must not report alerts either"
done
! run 0 "$none" || fail "no fresh logs must fail"
! grep -q s3cret "$tmp/pinged" || fail "no fresh logs must not ping"
for job in docker journal; do
  ! run 0 "$some" "$job" || fail "no fresh $job logs must fail"
  ! grep -q s3cret "$tmp/pinged" || fail "no fresh $job logs must not ping"
done
! run 0 "$some" nothing "$none" || fail "a refused config must fail"
! grep -q s3cret "$tmp/pinged" || fail "a refused config must not ping"
echo "ok   stays silent when a part is down or logs stopped"

rm -f "$tmp/state"
rules DiskFull
# a full disk also stops Loki: the alert must still go out
! run 0 "$none" || fail "no fresh logs must still fail"
grep -qx 'https://example.invalid/heartbeat/al3rts/fail' "$tmp/pinged" || fail "a firing alert beside a dead Loki must fail the alerts heartbeat"
grep -qx 'critical DiskFull: nas /: almost full' "$tmp/pinged" || fail "the body does not name the alert"
! grep -q 'Pending' "$tmp/pinged" || fail "a pending alert was reported"
! grep -q 'DiskFull' "$tmp/args" || fail "the body reached a command line"
[ "$(grep -cx 'https://example.invalid/heartbeat/al3rts' "$tmp/pinged")" = 1 ] || fail "a new firing set must close the open incident first"
run 0 "$some"
[ "$(grep -c 'al3rts' "$tmp/pinged")" = 1 ] || fail "the same firing set must only fail again"
rules DiskFull "" 17 "nas /: almost full, 12 lines"
run 0 "$some"
[ "$(grep -c 'al3rts' "$tmp/pinged")" = 1 ] || fail "a summary whose text moves is still the same firing set"
rules DiskAlmostFull
run 0 "$some"
grep -qx 'https://example.invalid/heartbeat/al3rts' "$tmp/pinged" || fail "a changed firing set must close the open incident"
rules "" "bad_data: many-to-many"
run 0 "$some"
grep -q '^error Rule0: the rule cannot evaluate (bad_data' "$tmp/pinged" || fail "a rule that cannot evaluate must fail"
rules "" "" 16
run 0 "$some"
grep -q '^error: Prometheus has 16 alert rules loaded, not 17' "$tmp/pinged" || fail "a lost rule must fail"
rules "" "" 17 "" unknown
run 0 "$some"
! grep -q 'al3rts/fail' "$tmp/pinged" || fail "a rule not evaluated yet, as after a restart, must not fail"
rules
run 0 "$some"
! grep -q 'al3rts/fail' "$tmp/pinged" || fail "all clear must ping, not fail"
echo '{"data": null}' > "$tmp/rules"
! run 0 "$some" || fail "a rules answer jq cannot walk must fail"
! grep -q al3rts "$tmp/pinged" || fail "a rules answer jq cannot walk must not read as all clear"
echo 'not json' > "$tmp/rules"
! run 0 "$some" || fail "a rules answer that is not JSON must fail"
! grep -q al3rts "$tmp/pinged" || fail "a rules answer that is not JSON must not read as all clear"
rules DiskFull
FAILPING=s3cret run 0 "$some" || true
grep -q 'al3rts' "$tmp/pinged" || fail "a refused liveness ping must not stop the alerts report"
echo "ok   reports firing alerts, broken and lost rules, whatever the stack's health"

: > "$tmp/alerts"
! run 0 "$some" || fail "an empty alerts URL file must fail"
[ ! -e "$tmp/pinged" ] || fail "an empty alerts URL must not ping liveness either, or nothing ever notices"
echo 'https://example.invalid/heartbeat/al3rts' > "$tmp/alerts"
: > "$tmp/url"
! run 0 "$some" || fail "an empty URL file must fail"
echo "ok   refuses without a URL"
