#!/bin/sh
set -eu

#
# PURPOSE: tell Better Stack the stack is alive, so that silence raises the
# alert: nothing outside the tailnet can reach Grafana to probe it, and a dead
# Pi cannot report itself. Run from the Docker user's crontab (make cron-install).
#
# Pings only when Grafana and Prometheus answer, Prometheus took its latest config and Loki holds a container log
# line and a journal line from the last 10 minutes: Loki stays "ready" while it refuses every write.
#
# Then, whatever that found, reports Prometheus's alerts (storage and disks) to a second heartbeat: a plain ping when none
# fires, /fail with their summaries when some do. A full disk is also what stops Loki, so the report cannot wait
# for the stack to be healthy.
#
# Both URLs are secrets. They live in heartbeat.url and alerts.url beside this script
# (gitignored, owner-only) and reach curl on stdin, never on a command line. Its login to the gateway in front of
# Prometheus and Loki is secrets/heartbeat.netrc, from gateway/credentials.sh, read by curl from that file.
#

here=$(dirname "$0")
URL_FILE="${HEARTBEAT_URL_FILE:-$here/heartbeat.url}"
ALERTS_URL_FILE="${ALERTS_URL_FILE:-$here/alerts.url}"
# the firing set last reported, so a change opens a new incident
STATE_FILE="${ALERTS_STATE_FILE:-$here/alerts.state}"
# the rules prometheus/rules/*.yml hold together; fewer loaded is a lost rule, not a quiet disk
RULES=17
[ -s "$URL_FILE" ] || { echo "no heartbeat URL in $URL_FILE, see README.md"; exit 1; }
[ -s "$ALERTS_URL_FILE" ] || { echo "no alerts heartbeat URL in $ALERTS_URL_FILE, see README.md"; exit 1; }
NETRC="${HEARTBEAT_NETRC:-$here/secrets/heartbeat.netrc}"
[ -s "$NETRC" ] || { echo "no gateway login in $NETRC, run make credentials"; exit 1; }

get() { curl -fsS -m 10 "$@"; }
# the stack's own APIs, behind the gateway's login
api() { get --netrc-file "$NETRC" "$@"; }
# ping <url file> [suffix] [body file]: the URL goes in on stdin, the body from a file
ping() { printf 'url = "%s%s"\n' "$(cat "$1")" "${2:-}" | get --retry 2 -o /dev/null ${3:+--data-binary "@$3"} -K -; }

failed=
get -o /dev/null http://127.0.0.1:3211/api/health || { echo "Grafana is not healthy"; failed=1; }
api -o /dev/null http://127.0.0.1:3210/-/ready || { echo "Prometheus is not ready"; failed=1; }
# a scrape file Prometheus refused: it runs on with the old one, and would not start again
loaded="$(api -G http://127.0.0.1:3210/api/v1/query \
  --data-urlencode 'query=prometheus_config_last_reload_successful{job="prometheus"} == 1')" || loaded=
case "$loaded" in
  *'"result":[{'*) ;;
  *) echo "Prometheus refused its latest config"; failed=1 ;;
esac
# each shipper on its own: the journal would otherwise hide dead container logs
for job in docker journal; do
  logs="$(api -G http://127.0.0.1:3215/loki/api/v1/query \
    --data-urlencode "query=sum(count_over_time({job=\"$job\"}[10m]))")" || logs=
  case "$logs" in
    *'"result":[{'*) ;;
    *) echo "Loki has no $job line from the last 10 minutes"; failed=1 ;;
  esac
done
[ -n "$failed" ] || ping "$URL_FILE" || { echo "Better Stack did not take the liveness ping"; failed=1; }

# Prometheus down: say nothing, so the alerts heartbeat goes quiet and raises its own incident
rules="$(api -G http://127.0.0.1:3210/api/v1/rules --data-urlencode type=alert)" || { echo "Prometheus has no rules to report"; exit 1; }
body=$(mktemp) key=$(mktemp)
trap 'rm -f "$body" "$key"' EXIT
# report <text|key>: one line per firing alert, then one per rule that fails to evaluate, then a lost rule.
# "unknown" is a rule not evaluated yet, as after every restart; one that never is shows up as quiet Prometheus.
# The key names what fires by its labels only: a summary can carry a value that moves every minute
report() {
  echo "$rules" | jq -er --arg mode "$1" --argjson want "$RULES" '
    [.data.groups[] | .rules[]] as $r
    | ([$r[] | .alerts[] | select(.state == "firing")
        | if $mode == "key" then .labels | tojson else "\(.labels.severity) \(.labels.alertname): \(.annotations.summary)" end]
      + [$r[] | select(.health == "err") | if $mode == "key" then "error \(.name)" else "error \(.name): the rule cannot evaluate (\(.lastError))" end]
      + (if ($r | length) != $want then ["error: Prometheus has \($r | length) alert rules loaded, not \($want)"] else [] end))
    | sort | .[]'
}
# jq exits 4 on no output, which here is all clear; any other failure is a rules answer it could not read
for as in text key; do
  rc=0; report "$as" > "$key.$as" || rc=$?
  [ "$rc" = 0 ] || [ "$rc" = 4 ] || { echo "cannot read Prometheus's rules"; rm -f "$key.$as"; exit 1; }
done
head -c 4000 "$key.text" > "$body"
cksum < "$key.key" > "$key"
rm -f "$key.text" "$key.key"
now=$(cat "$key")

if [ ! -s "$body" ]; then
  ping "$ALERTS_URL_FILE"
else
  # a heartbeat already down takes another /fail into the same incident: close it first, so the new set mails
  [ "$now" = "$(cat "$STATE_FILE" 2>/dev/null)" ] || { cat "$body"; ping "$ALERTS_URL_FILE"; }
  ping "$ALERTS_URL_FILE" /fail "$body"
fi
echo "$now" > "$STATE_FILE"
[ -z "$failed" ] || exit 1
