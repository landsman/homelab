#!/bin/sh
# The dashboards in this checkout, in a throwaway Grafana on this Mac that reads the Pi's live
# metrics and logs over SSH. The Pi's Grafana is not touched. Ctrl-C stops it.
#   make dashboard-preview [PI=<ssh host of the Pi>]
set -eu
box=${1:-containers@nas.local}
shift "$#"
stack=$(cd "$(dirname "$0")/.." && pwd)
# whatever already listens there would be shown as the Pi's data
for port in 13210 13215 13211; do
  ! nc -z 127.0.0.1 "$port" 2>/dev/null || { echo "port $port is in use, is a dashboard preview already running?" >&2; exit 1; }
done
docker info >/dev/null 2>&1 || { echo "Docker is not running" >&2; exit 1; }
name=dashboard-preview-$$
tmp=$(mktemp -d)
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:13210:127.0.0.1:3210 -L 127.0.0.1:13215:127.0.0.1:3215 "$box" &
tunnel=$!
trap 'kill "$tunnel" 2>/dev/null || true; docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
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

# the tunnel first: a slow ssh would otherwise fail after the address is printed
# wait_for <what> <url>: a minute, the SSH login included
wait_for() {
  tries=0
  until curl -sf -o /dev/null -m 2 "$2"; do
    kill -0 "$tunnel" 2>/dev/null || { echo "no SSH tunnel to $box" >&2; exit 1; }
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || { echo "$1 on $box does not answer" >&2; exit 1; }
    sleep 1
  done
}
wait_for Prometheus http://127.0.0.1:13210/-/ready
wait_for Loki http://127.0.0.1:13215/ready

# the plugins pinned as on the Pi, or Grafana fetches whatever is newest
# no spaces in those values, so words are lines
# shellcheck disable=SC2013
for plugins in $(sed -n 's/^ *- \(GF_PLUGINS_[A-Z_]*=.*\)/\1/p' "$stack/compose.yml"); do
  set -- "$@" -e "$plugins"
done

image=$(sed -n 's/^ *image: \(grafana\/grafana:.*\)/\1/p' "$stack/compose.yml")
docker run -d --name "$name" -p 127.0.0.1:13211:3000 -e GF_AUTH_ANONYMOUS_ENABLED=true "$@" \
  -v "$tmp:/etc/grafana/provisioning:ro" -v "$stack/grafana/dashboards:/dashboards:ro" "$image" >/dev/null
running() {
  kill -0 "$tunnel" 2>/dev/null || { echo "the SSH tunnel to $box closed" >&2; exit 1; }
  [ "$(docker inspect -f '{{.State.Running}}' "$name")" = true ] || { echo "Grafana stopped:" >&2; docker logs --tail 5 "$name" >&2; exit 1; }
}
until curl -sf -o /dev/null -m 2 http://127.0.0.1:13211/api/health; do running; sleep 1; done
echo "http://127.0.0.1:13211/dashboards  (Ctrl-C stops it; an edited dashboard file shows after a reload)"
while running; do sleep 5; done
