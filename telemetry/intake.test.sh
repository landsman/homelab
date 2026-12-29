#!/bin/sh
# A push through the intake cannot write into a series this stack scrapes: one that claims to be the job "node"
# lands as "pollos/node". Runs Alloy's intake and Prometheus, the versions compose.yml pins, on a network of its own.
set -eu
cd "$(dirname "$0")"

img() { sed -n "s|^ *image: \($1:.*\)|\1|p" compose.yml; }
tmp="$(mktemp -d)"
net="intake-test-$$"
trap 'docker rm -f "$net-prometheus" "$net-alloy" >/dev/null 2>&1; docker network rm "$net" >/dev/null 2>&1; rm -rf "$tmp"' EXIT

# only the intake: the rest of the config needs the socket proxy and Loki
# straight to Prometheus, without the gateway and its login, which gateway/gateway.test.sh covers
sed -n '/^\/\/ Metrics apps on the pollos/,/^\/\/ the intake.s login/p' alloy/config.alloy | sed '$d' |
  sed -e "s|gateway:9090|$net-prometheus:9090|" -e '/otelcol.auth.basic.intake.handler/d' > "$tmp/intake.alloy"
printf 'global:\n  scrape_interval: 1h\n' > "$tmp/prometheus.yml"
chmod a+r "$tmp"/*

docker network create "$net" >/dev/null
docker run -d --name "$net-prometheus" --network "$net" -p 127.0.0.1::9090 -v "$tmp/prometheus.yml:/p.yml:ro" \
  "$(img prom/prometheus)" --config.file=/p.yml --web.enable-otlp-receiver >/dev/null
docker run -d --name "$net-alloy" --network "$net" -p 127.0.0.1::4318 -v "$tmp/intake.alloy:/c.alloy:ro" \
  "$(img grafana/alloy)" run /c.alloy >/dev/null
prometheus="$(docker port "$net-prometheus" 9090 | head -1)"
alloy="$(docker port "$net-alloy" 4318 | head -1)"

push='{"resourceMetrics":[{"resource":{"attributes":[
  {"key":"service.name","value":{"stringValue":"node"}},
  {"key":"service.instance.id","value":{"stringValue":"nas"}}]},
  "scopeMetrics":[{"metrics":[{"name":"intake_test","gauge":{"dataPoints":[
  {"asDouble":1,"timeUnixNano":"'"$(date +%s)"'000000000"}]}}]}]}]}'
i=0
until curl -fsS -o /dev/null -H 'Content-Type: application/json' -d "$push" "http://$alloy/v1/metrics" 2>/dev/null; do
  i=$((i + 1)); [ "$i" -lt 30 ] || { echo "FAIL: the intake never took a push"; exit 1; }; sleep 1
done

i=0
until series="$(curl -fsS "http://$prometheus/api/v1/series" --data-urlencode 'match[]=intake_test')" &&
  printf '%s' "$series" | grep -q '"job"'; do
  i=$((i + 1)); [ "$i" -lt 30 ] || { echo "FAIL: the push never reached Prometheus"; exit 1; }; sleep 1
done

printf '%s' "$series" | grep -q '"job":"pollos/node"' || { echo "FAIL: expected job pollos/node, got $series"; exit 1; }
echo ok
