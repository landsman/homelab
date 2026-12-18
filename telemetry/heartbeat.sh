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
# The heartbeat URL is a secret. It lives in heartbeat.url beside this script
# (gitignored, owner-only) and reaches curl on stdin, never on a command line.
#

URL_FILE="${HEARTBEAT_URL_FILE:-$(dirname "$0")/heartbeat.url}"
[ -s "$URL_FILE" ] || { echo "no heartbeat URL in $URL_FILE, see README.md"; exit 1; }

get() { curl -fsS -m 10 "$@"; }

failed=
get -o /dev/null http://127.0.0.1:3211/api/health || { echo "Grafana is not healthy"; failed=1; }
get -o /dev/null http://127.0.0.1:3210/-/ready || { echo "Prometheus is not ready"; failed=1; }
# a scrape file Prometheus refused: it runs on with the old one, and would not start again
loaded="$(get -G http://127.0.0.1:3210/api/v1/query \
  --data-urlencode 'query=prometheus_config_last_reload_successful{job="prometheus"} == 1')" || loaded=
case "$loaded" in
  *'"result":[{'*) ;;
  *) echo "Prometheus refused its latest config"; failed=1 ;;
esac
# each shipper on its own: the journal would otherwise hide dead container logs
for job in docker journal; do
  logs="$(get -G http://127.0.0.1:3215/loki/api/v1/query \
    --data-urlencode "query=sum(count_over_time({job=\"$job\"}[10m]))")" || logs=
  case "$logs" in
    *'"result":[{'*) ;;
    *) echo "Loki has no $job line from the last 10 minutes"; failed=1 ;;
  esac
done
[ -z "$failed" ] || exit 1

printf 'url = "%s"\n' "$(cat "$URL_FILE")" | get --retry 2 -o /dev/null -K -
