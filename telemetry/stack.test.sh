#!/bin/sh
# The gateway lets each login do its role and nothing else, and the Loki tenant comes from the login, never from the
# caller; the intake lets a box's token decide who its data is, whatever the box claims. Runs Loki, Prometheus, the
# gateway, the intake and Grafana, the versions compose.yml pins, with the files gateway/credentials.sh builds, on a
# network of their own. Needs docker and jq.
set -eu
stack=$(cd "$(dirname "$0")" && pwd)
here=$stack/gateway

img() { sed -n "s|^ *image: \($1:.*\)|\1|p" "$stack/compose.yml" | head -1; }
tmp=$(mktemp -d)
net="stack-test-$$"
cleanup() {
  docker rm -f "$net-loki" "$net-prometheus" "$net-gateway" "$net-grafana" "$net-intake" >/dev/null 2>&1 || true
  for n in "$net" "$net-logs" "$net-intake" "$net-edge"; do docker network rm "$n" >/dev/null 2>&1 || true; done
  # credentials.sh hands its files to the containers' users: only a container can remove them
  docker run --rm -v "$tmp:/t" --user 0 --entrypoint rm "$(img prom/prometheus)" -rf /t/secrets >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT
fail() { echo "FAIL: $1"; exit 1; }

# the stack's users, plus a second zoo tenant and a reader each, to tell them apart
cp "$stack/compose.yml" "$tmp/"
{ cat "$here/users.txt"; printf 'zoo-beta-reader read:zoo-beta -\nzoo-prod write:zoo-prod -\nzoo-prod-reader read:zoo-prod -\n'; } > "$tmp/users.txt"
mkdir -p "$tmp/secrets/intake"
token=t0ken-beta
echo "$token" > "$tmp/secrets/intake/zoo-beta.token"
echo t0ken-prod > "$tmp/secrets/intake/zoo-prod.token"
USERS_FILE="$tmp/users.txt" GATEWAY_CONTAINER="$net-gateway" "$here/credentials.sh" "$tmp" >/dev/null
pw() { cat "$tmp/secrets/gateway/passwords/$1"; }

# the networks of compose.yml: the stack's, Loki's and the intake's internal ones, and the intake's own edge
docker network create "$net" >/dev/null
docker network create --internal "$net-logs" >/dev/null
docker network create --internal "$net-intake" >/dev/null
docker network create "$net-edge" >/dev/null
docker run -d --name "$net-loki" --network "$net-logs" --network-alias loki \
  -v "$stack/loki:/etc/loki/conf:ro" "$(img grafana/loki)" -config.file=/etc/loki/conf/loki.yml >/dev/null
docker run -d --name "$net-prometheus" --network "$net" --network-alias prometheus --user 65534 \
  -v "$stack/prometheus/prometheus.yml:/etc/prometheus/prometheus.yml:ro" -v "$stack/prometheus/rules:/etc/prometheus/rules:ro" \
  -v "$tmp/secrets/run/prometheus:/etc/prometheus/secrets:ro" \
  "$(img prom/prometheus)" --config.file=/etc/prometheus/prometheus.yml --web.enable-otlp-receiver \
  --web.config.file=/etc/prometheus/secrets/web.yml >/dev/null
docker run -d --name "$net-gateway" --network "$net" --network-alias gateway --read-only --tmpfs /tmp \
  -p 127.0.0.1::3100 -p 127.0.0.1::9090 \
  -v "$here/nginx.conf:/etc/nginx/nginx.conf:ro" -v "$tmp/secrets/run/gateway:/etc/nginx/secrets:ro" \
  "$(img nginxinc/nginx-unprivileged)" >/dev/null
docker network connect --alias gateway "$net-logs" "$net-gateway"
docker network connect --alias gateway "$net-intake" "$net-gateway"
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
otlp='{"resourceLogs":[{"resource":{"attributes":[{"key":"service.name","value":{"stringValue":"gateway-otlp"}}]},"scopeLogs":[{"scope":{"name":"leak-scope","attributes":[{"key":"scope_email","value":{"stringValue":"leak"}}]},"logRecords":[{"timeUnixNano":"'"$now"'000000000","body":{"stringValue":"otlp"}}]}]}]}'
expect 204 "$(code homelab-docker "$loki/otlp/v1/logs" -X POST -H 'Content-Type: application/json' -H 'X-Scope-OrgID: zoo-prod' -d "$otlp")" "an OTLP push claiming a tenant"
expect 204 "$(code zoo-beta "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' -d "$(line beta)")" "a zoo-beta push"
expect 204 "$(code zoo-prod "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' -d "$(line prod)")" "a zoo-prod push"
# a box's batch after an outage: 5300 lines of 400 bytes, 2 MiB, over nginx's default body limit and Loki's
# default burst, each of which would refuse it for good
awk -v now="$now" 'BEGIN { l = sprintf("%400s", ""); gsub(/ /, "x", l); printf "{\"streams\":[{\"stream\":{\"job\":\"gateway-big\"},\"values\":["
  for (i = 0; i < 5300; i++) printf "%s[\"%d%09d\",\"%s\"]", (i ? "," : ""), now, i, l; print "]}]}" }' > "$tmp/big.json"
c=$(code zoo-beta "$loki/loki/api/v1/push" -X POST -H 'Content-Type: application/json' --data-binary "@$tmp/big.json")
[ "$c" = 204 ] || fail "a 2 MiB push to zoo-beta: got $c, the box would drop it"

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
out=$(docker run --rm --network "$net" --entrypoint wget "$(img prom/prometheus)" -q -O /dev/null http://prometheus:9090/api/v1/query?query=up 2>&1 || true)
case $out in *401*) ;; *) fail "Prometheus beside it, without a password: expected 401, got: $out" ;; esac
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
for uid in prometheus loki loki-zoo-beta; do
  i=0
  until curl -fsS -m 10 -u admin:gateway-test "$grafana/api/datasources/uid/$uid/health" 2>/dev/null | jq -e '.status == "OK"' >/dev/null; do
    i=$((i + 1)); [ "$i" -lt 60 ] || fail "Grafana's $uid datasource: $(curl -sS -u admin:gateway-test "$grafana/api/datasources/uid/$uid/health")"; sleep 1
  done
done
echo "ok   Grafana reads both through the gateway"

# The intake, as compose.yml runs it
docker run -d --name "$net-intake" --network "$net-edge" --user 473 --read-only --tmpfs /tmp -p 127.0.0.1::4318 \
  -v "$stack/intake:/etc/alloy/intake:ro" -v "$tmp/secrets/run/intake:/etc/alloy/secrets:ro" "$(img grafana/alloy)" \
  run --server.http.listen-addr=127.0.0.1:12345 --storage.path=/tmp/alloy /etc/alloy/intake/config.alloy >/dev/null
docker network connect "$net-intake" "$net-intake"
intake="http://$(docker port "$net-intake" 4318 | head -1)"
# send <signal> <body> [token]: the status the intake answers; no third argument sends no token
send() {
  set -- "$1" "$2" ${3:+-H "Authorization: Bearer $3"}
  sig=$1 body=$2; shift 2
  curl -s -o /dev/null -w "%{http_code}" -m 20 -H "Content-Type: application/json" "$@" -d "$body" "$intake/v1/$sig" || true
}
# a resource as a box would send it: service.name, service.instance.id, and claims of its own
res() { printf '{"attributes":[{"key":"service.name","value":{"stringValue":"%s"}},{"key":"service.instance.id","value":{"stringValue":"%s"}},{"key":"service.namespace","value":{"stringValue":"homelab"}},{"key":"deployment.environment.name","value":{"stringValue":"prod"}},{"key":"host.name","value":{"stringValue":"leak"}}]}' "$1" "$2"; }
gauge() { printf '{"name":"%s","gauge":{"dataPoints":[{"asDouble":1,"timeUnixNano":"%s000000000","attributes":[{"key":"state","value":{"stringValue":"runnable"}},{"key":"job","value":{"stringValue":"node"}},{"key":"deployment_environment_name","value":{"stringValue":"prod"}},{"key":"user_id","value":{"stringValue":"42"}},{"key":"le","value":{"stringValue":"0.5"}}]}]}}' "$1" "$(date +%s)"; }
metrics() { printf '{"resourceMetrics":[{"resource":%s,"scopeMetrics":[{"metrics":[%s]}]}]}' "$1" "$2"; }

empty='{"resourceMetrics":[]}'
i=0
until [ "$(send metrics "$empty" "$token")" = 200 ]; do
  i=$((i + 1)); [ "$i" -lt 60 ] || { docker logs "$net-intake" 2>&1 | tail -5; fail "the intake never took a push"; }; sleep 1
done
expect 401 "$(send metrics "$empty")" "a push without a token"
expect 401 "$(send metrics "$empty" t0ken-prod)" "a push with another tenant's token"
echo "ok   intake: no token or another's is refused"

expect 200 "$(send metrics "$(metrics "$(res backend beta-1)" "$(gauge jvm_threads_live),$(gauge secret_unlisted)")" "$token")" "a beta push"
expect 200 "$(send metrics "$(metrics "$(res backend prod-1)" "$(gauge jvm_threads_live)")" "$token")" "a push claiming a prod instance"
expect 200 "$(send metrics "$(metrics "$(res unlisted beta-1)" "$(gauge jvm_threads_live)")" "$token")" "a push from an unlisted service"
printf 'machine 127.0.0.1 login heartbeat password %s\n' "$(pw heartbeat)" > "$tmp/netrc"
series() { curl -fsS -m 10 --netrc-file "$tmp/netrc" -G "$prom/api/v1/series" --data-urlencode "match[]=$1" | jq -c '[.data[] | del(.__name__)] | sort_by(.instance)'; }
i=0
until [ "$(series jvm_threads_live | jq length)" = 2 ]; do
  i=$((i + 1)); [ "$i" -lt 30 ] || fail "jvm_threads_live never reached Prometheus twice: $(series jvm_threads_live)"; sleep 1
done
want='[{"deployment_environment_name":"beta","instance":"beta-1","job":"zoo/backend","le":"0.5","service_namespace":"zoo","state":"runnable"},{"deployment_environment_name":"beta","instance":"beta-invalid","job":"zoo/backend","le":"0.5","service_namespace":"zoo","state":"runnable"}]'
expect "$want" "$(series jvm_threads_live)" "what Prometheus holds"
expect '[]' "$(series secret_unlisted)" "an unlisted metric"
expect 0 "$(curl -fsS -m 10 --netrc-file "$tmp/netrc" -G "$prom/api/v1/query" --data-urlencode 'query=count(target_info{job="zoo/unlisted"}) or vector(0)' | jq -r '.data.result[0].value[1]')" "an unlisted service"
echo "ok   intake: the token stamps namespace, environment and instance, and only listed metrics and services land"

logs() { printf '{"resourceLogs":[{"resource":%s,"scopeLogs":[{"scope":{"name":"leak-scope","attributes":[{"key":"scope_email","value":{"stringValue":"leak"}}]},"logRecords":[{"timeUnixNano":"%s000000000","body":{"stringValue":"%s"},"attributes":[{"key":"level","value":{"stringValue":"info"}},{"key":"user_email","value":{"stringValue":"leak"}}]}]}]}]}' "$1" "$(date +%s)" "$2"; }
expect 200 "$(send logs "$(logs "$(res backend beta-1)" "from-beta for jane.doe@example.com")" "$token")" "a beta log push"
i=0
until got=$(curl -fsS -m 10 --netrc-file "$tmp/netrc" -G "$loki/loki/api/v1/query_range" --data-urlencode 'query={service_name="backend"}' --data-urlencode "start=$((now - 60))000000000" 2>/dev/null) &&
  printf '%s' "$got" | jq -e '.data.result | length > 0' >/dev/null; do
  printf 'machine 127.0.0.1 login zoo-beta-reader password %s\n' "$(pw zoo-beta-reader)" > "$tmp/netrc"
  i=$((i + 1)); [ "$i" -lt 30 ] || fail "the beta log line never reached tenant zoo-beta: $got"; sleep 1
done
stream=$(printf '%s' "$got" | jq -c '.data.result[0].stream')
for want in '"deployment_environment_name":"beta"' '"service_namespace":"zoo"' '"service_instance_id":"beta-1"'; do
  case $stream in *"$want"*) ;; *) fail "the beta log stream lacks $want: $stream" ;; esac
done
case $stream in *leak*) fail "an attribute off the list reached Loki: $stream" ;; esac
case $got in *example.com*) fail "an e-mail address in the body reached Loki: $got" ;; *from-beta*) ;; *) fail "the beta line lost its text: $got" ;; esac
for key in user_email scope_email scope_name; do
  n=$(curl -fsS -m 10 --netrc-file "$tmp/netrc" -G "$loki/loki/api/v1/query_range" --data-urlencode "query={service_name=\"backend\"} | $key != \"\"" \
    --data-urlencode "start=$((now - 60))000000000" | jq '.data.result | length')
  expect 0 "$n" "lines carrying $key as structured metadata"
done
echo "ok   intake: logs land in the token's tenant, stamped, attributes cut to the list, no e-mail in the body"

# the per-tenant counter ZooBetaLogsSilent reads
printf 'machine 127.0.0.1 login heartbeat password %s\n' "$(pw heartbeat)" > "$tmp/netrc"
i=0
until [ "$(curl -fsS -m 10 --netrc-file "$tmp/netrc" -G "$prom/api/v1/query" --data-urlencode 'query=count(loki_distributor_lines_received_total{job="loki",tenant="zoo-beta"}) or vector(0)' | jq -r '.data.result[0].value[1]')" != 0 ]; do
  i=$((i + 1)); [ "$i" -lt 60 ] || fail "Prometheus has no loki_distributor_lines_received_total for tenant zoo-beta"; sleep 1
done
echo "ok   Prometheus counts zoo-beta's lines, which its logs alert watches"

docker stop "$net-loki" >/dev/null
c=$(send logs "$(logs "$(res backend beta-1)" "loki-down")" "$token")
case $c in 429 | 502 | 503 | 504) ;; *) fail "a log push with Loki down: got $c, expected a status the box retries" ;; esac
echo "ok   intake: with Loki down a push is refused, not taken ($c)"
