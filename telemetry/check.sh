#!/bin/sh
# Validates every config the stack loads, with the image versions compose.yml
# pins, so a typo or a misspelled block fails here rather than as a crash loop
# after `make up` on the Pi.
# usage: ./check.sh   (needs docker and jq; run from anywhere)
set -eu
cd "$(dirname "$0")"

img() { sed -n "s|^ *image: \($1:.*\)|\1|p" compose.yml | head -1; }
run() { docker run --rm -v "$PWD:/c:ro" "$@"; }

# grafana's env_file must exist; CI has none, so borrow the example for this run
cleanup=:
trap 'eval "$cleanup"' EXIT
[ -e .env ] || { cp .env.example .env; cleanup="$cleanup; rm -f .env"; }
GF_SECURITY_ADMIN_USER=x GF_SECURITY_ADMIN_PASSWORD=x XDG_RUNTIME_DIR=/run \
  docker compose config -q
run --entrypoint promtool "$(img prom/prometheus)" check config /c/prometheus/prometheus.yml
run -v "$PWD/loki:/etc/loki/conf:ro" "$(img grafana/loki)" -config.file=/etc/loki/conf/loki.yml -verify-config
run "$(img grafana/alloy)" validate /c/alloy/config.alloy
run "$(img grafana/alloy)" validate /c/intake/config.alloy
# the intake's lists become one regex each: an empty line or file would match every name
for f in intake/allow/*.txt; do
  if [ ! -s "$f" ] || grep -qvE '^[a-z0-9_]+\$?$' "$f"; then echo "$f: every line a metric name or prefix, [a-z0-9_]+ and an optional \$"; exit 1; fi
done
for f in intake/services/*.txt; do
  if [ ! -s "$f" ] || grep -qvE '^[a-z0-9-]+$' "$f"; then echo "$f: every line a service name, [a-z0-9-]+"; exit 1; fi
done
# the gateway, with empty stand-ins for the files credentials.sh writes
gw=$(mktemp -d)
cleanup="$cleanup; rm -rf $gw"
for f in tenants.map prometheus-auth.conf; do : > "$gw/$f"; done
chmod -R a+rX "$gw"
run -v "$gw:/etc/nginx/secrets:ro" -v "$PWD/gateway/nginx.conf:/etc/nginx/nginx.conf:ro" "$(img nginxinc/nginx-unprivileged)" nginx -t -q
# the host's journal shipper, whose config lives in journal.sh
sh host/journal.sh config | run -i "$(img grafana/alloy)" validate /dev/stdin
run "$(img telegraf)" telegraf config check --config /c/telegraf/telegraf.conf
run "$(img prom/blackbox-exporter)" --config.file=/c/blackbox/blackbox.yml --config.check
for f in grafana/dashboards/*.json; do jq empty "$f" || { echo "invalid JSON: $f"; exit 1; }; done
# the alert rules (also read by check config above), then each one driven to firing and not
run -w /c/prometheus/tests --entrypoint promtool "$(img prom/prometheus)" test rules storage.test.yml disks.test.yml zoo.test.yml
