#!/bin/sh
# The gateway lets each login do its role and nothing else, and the Loki tenant comes from the login, never from the
# caller. Runs Loki, Prometheus and the gateway, the versions compose.yml pins, with the files credentials.sh builds,
# on a network of their own. Needs docker.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
stack=$(cd "$here/.." && pwd)

img() { sed -n "s|^ *image: \($1:.*\)|\1|p" "$stack/compose.yml"; }
tmp=$(mktemp -d)
net="gateway-test-$$"
cleanup() {
  docker rm -f "$net-loki" "$net-prometheus" "$net-gateway" "$net-grafana" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
  # credentials.sh hands its files to the containers' users: only a container can remove them
  docker run --rm -v "$tmp:/t" --user 0 --entrypoint rm "$(img prom/prometheus)" -rf /t/secrets >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT
fail() { echo "FAIL: $1"; exit 1; }

# the stack's users, plus two zoo tenants to tell apart
cp "$stack/compose.yml" "$tmp/"
{ cat "$here/users.txt"; printf 'zoo-beta write:zoo-beta -\nzoo-beta-reader read:zoo-beta -\nzoo-prod write:zoo-prod -\nzoo-prod-reader read:zoo-prod -\n'; } > "$tmp/users.txt"
USERS_FILE="$tmp/users.txt" GATEWAY_CONTAINER="$net-gateway" "$here/credentials.sh" "$tmp" >/dev/null
pw() { cat "$tmp/secrets/gateway/passwords/$1"; }

docker network create "$net" >/dev/null
docker run -d --name "$net-loki" --network "$net" --network-alias loki \
  -v "$stack/loki/loki.yml:/etc/loki/local-config.yaml:ro" "$(img grafana/loki)" -config.file=/etc/loki/local-config.yaml >/dev/null
docker run -d --name "$net-prometheus" --network "$net" --network-alias prometheus --user 65534 \
  -v "$stack/prometheus/prometheus.yml:/etc/prometheus/prometheus.yml:ro" -v "$stack/prometheus/rules:/etc/prometheus/rules:ro" \
  -v "$tmp/secrets/run/prometheus:/etc/prometheus/secrets:ro" \
  "$(img prom/prometheus)" --config.file=/etc/prometheus/prometheus.yml --web.enable-otlp-receiver \
  --web.config.file=/etc/prometheus/secrets/web.yml >/dev/null
docker run -d --name "$net-gateway" --network "$net" --network-alias gateway --read-only --tmpfs /tmp \
  -p 127.0.0.1::3100 -p 127.0.0.1::9090 \
  -v "$here/nginx.conf:/etc/nginx/nginx.conf:ro" -v "$tmp/secrets/run/gateway:/etc/nginx/secrets:ro" \
  "$(img nginxinc/nginx-unprivileged)" >/dev/null
loki="http://$(docker port "$net-gateway" 3100 | head -1)"
prom="http://$(docker port "$net-gateway" 9090 | head -1)"

# code <user|-> <url> [curl args]: the status the gateway answers; "-" sends no login, "bad" a wrong password
code() {
  u=$1 url=$2; shift 2
  case $u in
    -) set -- "$@" ;;
    bad) set -- -u "heartbeat:wrong" "$@" ;;
    *) printf 'machine 127.0.0.1 login %s password %s\n' "$u" "$(pw "$u")" > "$tmp/netrc"; set -- --netrc-file "$tmp/netrc" "$@" ;;
  esac
  curl -s -o /dev/null -w '%{http_code}' -m 10 "$@" "$url"
}
expect() { [ "$1" = "$2" ] || fail "$3: got $2, expected $1"; }

i=0
until [ "$(code heartbeat "$loki/ready")" = 200 ] && [ "$(code heartbeat "$prom/-/ready")" = 200 ]; do
  i=$((i + 1)); [ "$i" -lt 60 ] || { docker logs "$net-gateway" 2>&1 | tail -5; fail "Loki or Prometheus never answered through the gateway"; }; sleep 1
done

q='query={job="gateway-test"}'
expect 401 "$(code - "$loki/loki/api/v1/query_range" -G --data-urlencode "$q")" "Loki without a login"
expect 401 "$(code bad "$loki/loki/api/v1/query_range" -G --data-urlencode "$q")" "Loki with a wrong password"
expect 401 "$(code homelab-docker "$loki/loki/api/v1/query_range" -G --data-urlencode "$q")" "a Loki writer reading"
expect 401 "$(code heartbeat "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' -d '{}')" "a Loki reader pushing"
for path in /api/prom/push /loki/api/v1%2Fpush /loki/api/v1/query/../push /loki//api/v1/push /flush /config /loki/api/v1/delete; do
  c=$(code homelab-docker "$loki$path" -X POST -H 'Content-Type: application/json' -d '{}' --path-as-is)
  case $c in 2*) fail "a writer reached $path ($c)" ;; esac
done
echo "ok   Loki: no login, a wrong one or the wrong role is refused, and no path around the list"

now=$(date +%s)
line() { printf '{"streams":[{"stream":{"job":"gateway-test"},"values":[["%s000000000","%s"]]}]}' "$now" "$1"; }
expect 204 "$(code homelab-docker "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' -H 'X-Scope-OrgID: zoo-prod' -d "$(line claimed)")" "a push claiming a tenant"
expect 204 "$(code homelab-docker "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' -H 'x-scope-orgid: zoo-prod' -H 'X-Scope-OrgID: zoo-prod' -d "$(line twice)")" "a push claiming it twice"
otlp='{"resourceLogs":[{"resource":{"attributes":[{"key":"service.name","value":{"stringValue":"gateway-otlp"}}]},"scopeLogs":[{"logRecords":[{"timeUnixNano":"'"$now"'000000000","body":{"stringValue":"otlp"}}]}]}]}'
expect 204 "$(code homelab-docker "$loki/otlp/v1/logs" -X POST -H 'Content-Type: application/json' -H 'X-Scope-OrgID: zoo-prod' -d "$otlp")" "an OTLP push claiming a tenant"
expect 204 "$(code zoo-beta "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' -d "$(line beta)")" "a zoo-beta push"
expect 204 "$(code zoo-prod "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' -d "$(line prod)")" "a zoo-prod push"
# 2 MiB, over nginx's default limit
big=$(head -c 2097152 /dev/zero | tr '\0' x)
printf '{"streams":[{"stream":{"job":"gateway-big"},"values":[["%s000000000","%s"]]}]}' "$now" "$big" > "$tmp/big.json"
c=$(code zoo-beta "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' --data-binary "@$tmp/big.json")
[ "$c" != 413 ] || fail "a 2 MiB push was refused for its size"

stream='{job="gateway-test"}'
# lines <reader> [selector]: the log lines that reader sees
lines() {
  printf 'machine 127.0.0.1 login %s password %s\n' "$1" "$(pw "$1")" > "$tmp/netrc"
  curl -fsS -m 10 --netrc-file "$tmp/netrc" -G "$loki/loki/api/v1/query_range" --data-urlencode "query=${2:-$stream}" \
    --data-urlencode "start=$((now - 60))000000000" | jq -r '[.data.result[].values[][1]] | sort | join(" ")'
}
i=0
until [ "$(lines heartbeat)" = "claimed twice" ]; do
  i=$((i + 1)); [ "$i" -lt 30 ] || fail "homelab holds '$(lines heartbeat)', expected the claimed and twice lines"; sleep 1
done
expect otlp "$(lines heartbeat '{service_name="gateway-otlp"}')" "the OTLP push in homelab"
expect prod "$(lines zoo-prod-reader)" "what zoo-prod holds"
expect beta "$(lines zoo-beta-reader)" "what zoo-beta holds"
echo "ok   Loki: the tenant is the login's, whatever the caller claims, and a reader sees its own only"

ws() { code "$1" "$loki/loki/api/v1/tail" -G --data-urlencode "$q" -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
  -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' --max-time 3 || true; }
expect 101 "$(ws heartbeat)" "a live tail"
echo "ok   Loki: live tail through it"

pq='query=up'
expect 401 "$(code - "$prom/api/v1/query" -G --data-urlencode "$pq")" "Prometheus without a login"
expect 200 "$(code heartbeat "$prom/api/v1/query" -G --data-urlencode "$pq")" "a Prometheus reader"
expect 200 "$(code grafana-homelab "$prom/api/v1/query_range" --data-urlencode "$pq" --data-urlencode start=1 --data-urlencode end=2 --data-urlencode step=1)" "a POSTed range query"
expect 401 "$(code intake "$prom/api/v1/query" -G --data-urlencode "$pq")" "the Prometheus writer reading"
expect 401 "$(code heartbeat "$prom/api/v1/otlp/v1/metrics" -X POST -H 'Content-Type: application/json' -d '{}')" "a Prometheus reader pushing"
c=$(code intake "$prom/api/v1/otlp/v1/metrics" -X POST -H 'Content-Type: application/json' -d '{"resourceMetrics":[]}')
case $c in 2*) ;; *) fail "the writer's OTLP push: got $c" ;; esac
for path in /api/v1/admin/tsdb/snapshot /api/v1/write /-/reload /-/quit /api/v1/query/../admin/tsdb/snapshot /api/v1%2Fadmin/tsdb/snapshot; do
  c=$(code heartbeat "$prom$path" -X POST --path-as-is)
  case $c in 2*) fail "a reader reached $path ($c)" ;; esac
done
# beside it on its network, without the gateway
docker run --rm --network "$net" --entrypoint wget "$(img prom/prometheus)" -q -O /dev/null http://prometheus:9090/api/v1/query?query=up 2>/dev/null &&
  fail "Prometheus answered a container on its network without a password"
echo "ok   Prometheus: refused without its login, a role each, nothing past the list, and its own password beneath"

# its own scrape and the one of Loki through the gateway, by the instance the storage alerts know
printf 'machine 127.0.0.1 login heartbeat password %s\n' "$(pw heartbeat)" > "$tmp/netrc"
i=0
until r=$(curl -fsS -m 10 --netrc-file "$tmp/netrc" -G "$prom/api/v1/query" --data-urlencode 'query=up{job=~"prometheus|loki"} == 1' 2>/dev/null) &&
  [ "$(printf '%s' "$r" | jq '.data.result | length')" = 2 ]; do
  i=$((i + 1)); [ "$i" -lt 45 ] || fail "Prometheus does not scrape itself and Loki: $(curl -sS --netrc-file "$tmp/netrc" -G "$prom/api/v1/targets" | jq -c '[.data.activeTargets[] | select(.labels.job == "prometheus" or .labels.job == "loki") | {job: .labels.job, instance: .labels.instance, health, lastError}]')"
  sleep 1
done
printf '%s' "$r" | jq -e '.data.result | any(.metric.instance == "loki:3100")' >/dev/null || fail "Loki is not scraped as loki:3100"
echo "ok   Prometheus scrapes itself and Loki behind their logins"

# Grafana's provisioned datasources, password from its file, through the gateway
docker run -d --name "$net-grafana" --network "$net" -p 127.0.0.1::3000 -e GF_SECURITY_ADMIN_PASSWORD=gateway-test \
  -v "$stack/grafana/provisioning/datasources:/etc/grafana/provisioning/datasources:ro" \
  -v "$tmp/secrets/run/grafana:/etc/grafana/secrets:ro" "$(img grafana/grafana)" >/dev/null
grafana="http://$(docker port "$net-grafana" 3000 | head -1)"
for uid in prometheus loki; do
  i=0
  until curl -fsS -m 10 -u admin:gateway-test "$grafana/api/datasources/uid/$uid/health" 2>/dev/null | jq -e '.status == "OK"' >/dev/null; do
    i=$((i + 1)); [ "$i" -lt 60 ] || fail "Grafana's $uid datasource: $(curl -sS -u admin:gateway-test "$grafana/api/datasources/uid/$uid/health")"; sleep 1
  done
done
echo "ok   Grafana reads both through the gateway"
