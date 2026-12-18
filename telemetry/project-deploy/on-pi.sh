#!/bin/sh
# The Pi's half of project-deploy.sh, as the Docker user: <repository name> <size of the tar on stdin>.
# Replaces <name>.*.yml beside the public config and reloads Prometheus, or leaves what was there.
set -eu
repo=$1 size=$2
rm -f "$0"
: "${DOCKER_HOST:=unix://${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock}"; export DOCKER_HOST
cd "${PROJECTS_DIR:-dev/apps/telemetry/prometheus/projects}"
new=".new.$repo" old=".old.$repo"
mkdir .lock 2>/dev/null || { echo "another deploy is running; if none is, remove $PWD/.lock" >&2; exit 1; }
changed='' signalled=''

# puts the backup in place of whatever this repository has now
restore() {
  rm -f "$repo".*.yml
  for f in "$old"/*.yml; do [ ! -e "$f" ] || mv "$f" .; done
}
# whatever stops this half way, the box gets back what it had
finish() {
  if [ -n "$changed" ]; then
    restore
    [ -z "$signalled" ] || docker kill --signal HUP prometheus >/dev/null || true
  fi
  rm -rf "$new" "$old" "$new.tar"; rmdir .lock
}
trap finish EXIT
trap "exit 1" HUP INT TERM PIPE
loaded_at() { docker exec prometheus wget -qO- http://localhost:9090/metrics | grep "^prometheus_config_last_reload_success_timestamp_seconds "; }

cat > "$new.tar"
[ "$(($(wc -c < "$new.tar")))" -eq "$size" ] || { echo "the upload was cut short" >&2; exit 1; }
rm -rf "$new"; mkdir "$new"
tar -xf "$new.tar" -C "$new"
# a backup still there is from a run that was killed: it is the good one
[ ! -d "$old" ] || restore
rm -rf "$old"; mkdir "$old"
for f in "$repo".*.yml; do [ ! -e "$f" ] || cp -p "$f" "$old/"; done
changed=1
rm -f "$repo".*.yml
for f in "$new"/*.yml; do
  [ -e "$f" ] || continue
  chmod 644 "$f"; mv "$f" .
  # a container started before the folder was mounted would pass the check without the files
  docker exec prometheus test -f "/etc/prometheus/projects/${f#"$new"/}" || { echo "Prometheus is not running, or does not see the folder: docker logs prometheus, or make up in the stack" >&2; exit 1; }
done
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
changed=''
echo "Prometheus loaded this for $repo:"
for f in "$repo".*.yml; do [ ! -e "$f" ] || echo "  $f"; done
