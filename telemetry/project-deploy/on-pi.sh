#!/bin/sh
# The Pi's half of project-deploy.sh, as the Docker user: <name> <size in bytes>, the file on stdin.
# Puts it beside the public config and reloads Prometheus, or leaves what was there.
set -eu
name=$1 size=$2
rm -f "$0"
: "${DOCKER_HOST:=unix://${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock}"; export DOCKER_HOST
cd "${PROJECTS_DIR:-dev/apps/telemetry/prometheus/projects}"
new=".$name.new" old=".$name.old"
mkdir .lock 2>/dev/null || { echo "another deploy is running; if none is, remove $PWD/.lock" >&2; exit 1; }
changed='' signalled=''
# whatever stops this half way, the box gets back what it had
finish() {
  if [ -n "$changed" ]; then
    if [ -e "$old" ]; then mv "$old" "$name"; else rm -f "$name"; fi
    [ -z "$signalled" ] || docker kill --signal HUP prometheus >/dev/null || true
  fi
  rm -f "$new" "$old"; rmdir .lock
}
trap finish EXIT
trap "exit 1" HUP INT TERM PIPE
loaded_at() { docker exec prometheus wget -qO- http://localhost:9090/metrics | grep "^prometheus_config_last_reload_success_timestamp_seconds "; }

cat > "$new"; chmod 644 "$new"
[ "$(($(wc -c < "$new")))" -eq "$size" ] || { echo "the upload was cut short" >&2; exit 1; }
# a backup still there is from a run that was killed: it is the good one
[ ! -e "$old" ] || mv "$old" "$name"
[ ! -e "$name" ] || cp -p "$name" "$old"
changed=1
mv "$new" "$name"
# a container started before the folder was mounted would pass the check without the file
docker exec prometheus test -f "/etc/prometheus/projects/$name" || { echo "Prometheus is not running, or does not see the folder: docker logs prometheus, or make up in the stack" >&2; exit 1; }
docker exec prometheus promtool check config /etc/prometheus/prometheus.yml || { echo "refused" >&2; exit 1; }
before=$(loaded_at)
signalled=1
docker kill --signal HUP prometheus >/dev/null
# the reload is asynchronous: only a newer success time says it was taken
tries=0
until now=$(loaded_at) && [ -n "$now" ] && [ "$now" != "$before" ]; do
  tries=$((tries + 1))
  [ "$tries" -lt "${RELOAD_TRIES:-30}" ] || { echo "Prometheus did not take it, see docker logs prometheus" >&2; exit 1; }
  sleep 1
done
changed=
echo "$name is loaded"
