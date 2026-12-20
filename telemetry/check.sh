#!/bin/sh
# Validates every config the stack loads, with the image versions compose.yml
# pins, so a typo or a misspelled block fails here rather than as a crash loop
# after `make up` on the Pi.
# usage: ./check.sh   (needs docker and jq; run from anywhere)
set -eu
cd "$(dirname "$0")"

img() { sed -n "s|^ *image: \($1:.*\)|\1|p" compose.yml; }
run() { docker run --rm -v "$PWD:/c:ro" "$@"; }

# grafana's env_file must exist; CI has none, so borrow the example for this run
cleanup=:
trap 'eval "$cleanup"' EXIT
[ -e .env ] || { cp .env.example .env; cleanup="$cleanup; rm -f .env"; }
GF_SECURITY_ADMIN_USER=x GF_SECURITY_ADMIN_PASSWORD=x BETTERSTACK_ALERTS_URL=x XDG_RUNTIME_DIR=/run \
  docker compose config -q
run --entrypoint promtool "$(img prom/prometheus)" check config /c/prometheus/prometheus.yml
run "$(img grafana/loki)" -config.file=/c/loki/loki.yml -verify-config
run "$(img grafana/alloy)" validate /c/alloy/config.alloy
# the host's journal shipper, whose config lives in journal.sh
sh host/journal.sh config | run -i "$(img grafana/alloy)" validate /dev/stdin
run "$(img telegraf)" telegraf config check --config /c/telegraf/telegraf.conf
run "$(img prom/blackbox-exporter)" --config.file=/c/blackbox/blackbox.yml --config.check
for f in grafana/dashboards/*.json; do jq empty "$f" || { echo "invalid JSON: $f"; exit 1; }; done
# alerting provisioning has no validate command: a bad file stops Grafana from
# starting, so load it into a throwaway one and count what it provisioned. A rule
# that points at a missing datasource or refId loads fine and only fails when it
# runs, so those two are checked here first
rules=grafana/provisioning/alerting/storage.yml
uids=$(sed -n 's/^ *uid: *//p' grafana/provisioning/datasources/datasources.yml)
sed -n 's/^ *datasourceUid: *//p' "$rules" | sort -u | while read -r u; do
  [ "$u" = __expr__ ] || echo "$uids" | grep -qx "$u" || { echo "$rules: no datasource $u"; exit 1; }
done
awk '/^      - uid:/ { check(); refs = " "; uses = ""; rule = $3 }
  /refId:/ { refs = refs $NF " " }
  /expression:/ { match($0, /expression: [A-Z]+/); uses = uses substr($0, RSTART + 12, RLENGTH - 12) " " }
  function check(  n, u, i) { n = split(uses, u, " "); for (i = 1; i <= n; i++) if (index(refs, " " u[i] " ") == 0) { print FILENAME ": " rule " uses " u[i] ", which it has no refId for"; bad = 1 } }
  END { check(); exit bad }' "$rules"
c=$(docker run -d -p 127.0.0.1::3000 -e BETTERSTACK_ALERTS_URL=http://example.invalid -e GF_SECURITY_ADMIN_PASSWORD=x \
  -v "$PWD/grafana/provisioning/alerting:/etc/grafana/provisioning/alerting:ro" \
  -v "$PWD/grafana/provisioning/datasources:/etc/grafana/provisioning/datasources:ro" "$(img grafana/grafana)")
cleanup="$cleanup; docker rm -f $c >/dev/null"
api=http://$(docker port "$c" 3000 | head -1)/api/v1/provisioning/alert-rules
want=$(grep -l '^groups:' grafana/provisioning/alerting/*.yml | xargs cat | grep -c '^      - uid:')
for _ in $(seq 60); do
  [ "$(docker inspect -f '{{.State.Running}}' "$c")" = true ] || break
  list=$(curl -sf -u admin:x "$api") && got=$(echo "$list" | jq length) && break
  sleep 2
done
[ "${got:-0}" = "$want" ] || { echo "grafana provisioned ${got:-no} alert rules, the files have $want"; docker logs "$c" 2>&1 | grep -i 'level=error' | tail -5; exit 1; }
