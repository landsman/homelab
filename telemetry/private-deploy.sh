#!/bin/sh
# For a private repository's deploy: puts one scrape file beside the public config on the Pi and
# reloads Prometheus, or leaves what was there when the file does not check out.
#   private-deploy.sh <file.yml> [ssh host of the Pi, as the Docker user]
set -eu
file=${1:?usage: private-deploy.sh <file.yml> [ssh host]}
box=${2:-containers@nas.local}
name=$(basename "$file")
case $name in
  *[!A-Za-z0-9._-]* | .*) echo "letters, digits, dot, dash and underscore only: $name" >&2; exit 1 ;;
  *.yml) ;;
  *) echo "Prometheus reads *.yml only: $name" >&2; exit 1 ;;
esac
[ -s "$file" ] || { echo "no such file, or empty: $file" >&2; exit 1; }

# runs on the Pi, the file on stdin; single quotes, so it expands there
# shellcheck disable=SC2016
remote='set -eu
: "${DOCKER_HOST:=unix://${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock}"; export DOCKER_HOST
cd "${PRIVATE_DIR:-dev/apps/telemetry/prometheus/private}"
new=".$name.new" old=".$name.old"
cat > "$new"; chmod 644 "$new"
rm -f "$old"; [ ! -e "$name" ] || cp -p "$name" "$old"
mv "$new" "$name"
if ! docker exec prometheus promtool check config /etc/prometheus/prometheus.yml; then
  if [ -e "$old" ]; then mv "$old" "$name"; else rm "$name"; fi
  echo "refused, the Pi is as it was" >&2; exit 1
fi
docker kill --signal HUP prometheus >/dev/null
rm -f "$old"
echo "$name is loaded"'
# shellcheck disable=SC2029
ssh "$box" "name='$name'; $remote" < "$file"
