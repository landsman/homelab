#!/bin/sh
# The dashboards in this checkout, in a throwaway Grafana on this Mac that reads the Pi's live
# metrics and logs over SSH. The Pi's Grafana is not touched. Ctrl-C stops it.
#   ./preview.sh [ssh host of the Pi]
set -eu
box=${1:-containers@nas.local}
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:13210:127.0.0.1:3210 -L 127.0.0.1:13215:127.0.0.1:3215 "$box" &
tunnel=$!
trap 'kill "$tunnel" 2>/dev/null || true; docker rm -f telemetry-preview >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
trap 'exit 0' INT TERM

mkdir "$tmp/datasources" "$tmp/dashboards"
cat > "$tmp/datasources/preview.yml" <<'YML'
apiVersion: 1
datasources:
  - { name: Prometheus, type: prometheus, uid: prometheus, url: "http://host.docker.internal:13210", isDefault: true }
  - { name: Loki, type: loki, uid: loki, url: "http://host.docker.internal:13215" }
YML
cat > "$tmp/dashboards/preview.yml" <<'YML'
apiVersion: 1
providers:
  - { name: preview, type: file, options: { path: /dashboards } }
YML
chmod -R a+rX "$tmp"

image=$(sed -n 's/^ *image: \(grafana\/grafana:.*\)/\1/p' "$here/compose.yml")
docker run -d --name telemetry-preview -p 127.0.0.1:13211:3000 -e GF_AUTH_ANONYMOUS_ENABLED=true \
  -v "$tmp:/etc/grafana/provisioning:ro" -v "$here/grafana/dashboards:/dashboards:ro" "$image" >/dev/null
until curl -sf -o /dev/null -m 2 http://127.0.0.1:13211/api/health; do
  kill -0 "$tunnel" 2>/dev/null || { echo "the SSH tunnel to $box closed" >&2; exit 1; }
  sleep 1
done
echo "http://127.0.0.1:13211/dashboards  (Ctrl-C stops it; an edited dashboard file shows after a reload)"
wait "$tunnel"
