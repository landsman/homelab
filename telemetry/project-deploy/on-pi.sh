#!/bin/sh
# The Pi's half of project-deploy.sh, as the Docker user: <repository name> <size of the tar on stdin>.
# Replaces <name>.*.yml beside the public config and reloads Prometheus, or leaves what was there.
set -eu
repo=$1 size=$2
rm -f "$0"
: "${DOCKER_HOST:=unix://${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock}"; export DOCKER_HOST
cd "${PROJECTS_DIR:-dev/apps/telemetry/prometheus/projects}"
new=".new.$repo" old=".old.$repo"
# held by the process, so a killed or rebooted deploy leaves nothing locked
exec 9>>.lock
flock -n 9 || { echo "another deploy is running" >&2; exit 1; }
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
  # renamed first: a kill during the removal must not leave half a backup
  [ ! -d "$old" ] || { rm -rf "$old.done"; mv "$old" "$old.done"; }
  rm -rf "$new" "$old.done" "$new.tar"
}
trap finish EXIT
trap "exit 1" HUP INT TERM PIPE
# when Prometheus last loaded its config, through the gateway with the heartbeat's login (gateway/credentials.sh):
# both run as this user on the Pi and only read, so a login of its own would guard nothing. Read by curl from its
# file: a password in a command line shows in the host's ps, a container's included
loaded_at() {
  curl -fsS -m 10 --netrc-file "${DEPLOY_NETRC:-../../secrets/heartbeat.netrc}" http://127.0.0.1:3210/api/v1/status/runtimeinfo |
    jq -er 'select(.data.reloadConfigSuccess) | .data.lastConfigTime' ||
    { echo "no config load time from Prometheus: its last reload failed, or the gateway refused" >&2; return 1; }
}

cat > "$new.tar"
[ "$(($(wc -c < "$new.tar")))" -eq "$size" ] || { echo "the upload was cut short" >&2; exit 1; }
rm -rf "$new"; mkdir "$new"
tar -xf "$new.tar" -C "$new"
# a backup still there is from a run that was killed: it is the good one
[ ! -d "$old" ] || restore
# built aside and renamed: a kill during the copy must not leave half a backup
rm -rf "$old" "$old.part"; mkdir "$old.part"
for f in "$repo".*.yml; do [ ! -e "$f" ] || cp -p "$f" "$old.part/"; done
mv "$old.part" "$old"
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
until now=$(loaded_at 2>/dev/null) && [ -n "$now" ] && [ "$now" != "$before" ]; do
  tries=$((tries + 1))
  [ "$tries" -lt "${RELOAD_TRIES:-30}" ] || { echo "Prometheus did not take it, see docker logs prometheus" >&2; exit 1; }
  sleep 1
done
changed=''
echo "Prometheus loaded this for $repo:"
for f in "$repo".*.yml; do [ ! -e "$f" ] || echo "  $f"; done
