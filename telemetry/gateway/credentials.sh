#!/bin/sh
# Makes a password for each user in users.txt that has none, and builds from them everything the gateway and its
# callers read: per-role htpasswd files and the tenant map for nginx, Prometheus's own web config, and each caller's
# password file. Safe to run again: passwords stay, the derived files are rebuilt.
#   credentials.sh [stack folder]   (default: the folder above this script; run as the Docker user, needs docker)
#
# Under rootless Docker a file the Docker user owns is root's inside a container, and every reader runs as another
# user, so each container's files are copied into a folder of its own and handed to that container's user there.
# The folders are mounted whole: a single-file mount keeps the old file after a rename, and a rotation would do
# nothing.
# lists of user names, split on purpose: parse() allows only [a-z0-9-] in them
# shellcheck disable=SC2086
set -eu

here=$(cd "$(dirname "$0")" && pwd)
stack=$(cd "${1:-$here/..}" && pwd)
users=${USERS_FILE:-$here/users.txt}
img=${HTPASSWD_IMAGE:-httpd:2.4.72-alpine}
# nginx checks a password on every request, synchronously and with no cache; the passwords are some 37
# random characters, so a low cost loses nothing. Prometheus caches the check, so its own users keep the default.
nginx_cost=${NGINX_BCRYPT_COST:-5}

secrets=$stack/secrets
pw=$secrets/gateway/passwords
run=$secrets/run
umask 077
mkdir -p "$pw" "$run"

# users.txt, checked: a typo must not become a user with no role, or a tenant nobody meant
parse() {
  sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$users" | while read -r user loki prom extra; do
    [ -z "${extra:-}" ] && [ -n "${prom:-}" ] || { echo "users.txt: three fields per line: $user $loki ${prom:-}" >&2; exit 1; }
    case $user in *[!a-z0-9-]* | "") echo "users.txt: bad user name: $user" >&2; exit 1 ;; esac
    case $loki in
      -|metrics) ;;
      write:*|read:*) t=${loki#*:}; case $t in *[!a-z0-9-]* | "") echo "users.txt: bad tenant for $user: $t" >&2; exit 1 ;; esac ;;
      *) echo "users.txt: bad loki role for $user: $loki" >&2; exit 1 ;;
    esac
    case $prom in -|read|write) ;; *) echo "users.txt: bad prometheus role for $user: $prom" >&2; exit 1 ;; esac
    echo "$user $loki $prom"
  done
}
list=$(parse)
[ -n "$list" ] || { echo "users.txt lists nobody" >&2; exit 1; }
dups=$(echo "$list" | cut -d' ' -f1 | sort | uniq -d)
[ -z "$dups" ] || { echo "users.txt names a user twice: $dups" >&2; exit 1; }

# the gateway's own login to Prometheus, and Prometheus's to itself: theirs, not in users.txt
internal="prometheus-gateway prometheus-self"
for u in $(echo "$list" | cut -d' ' -f1) $internal; do
  [ -s "$pw/$u" ] || head -c 30 /dev/urandom | base64 | tr -d '/+=\n' | head -c 40 > "$pw/$u"
done
secret() { cat "$pw/$1"; }

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/gateway" "$stage/prometheus" "$stage/alloy" "$stage/grafana" "$stage/intake"

# hash <cost> <user>...: htpasswd lines; the passwords go in on stdin, never on a command line
hash() {
  cost=$1; shift
  for u; do printf '%s %s\n' "$u" "$(secret "$u")"; done |
    docker run --rm -i --entrypoint sh "$img" -c \
      'while read -r u p; do printf "%s\n" "$p" | htpasswd -niBC "$0" "$u"; done' "$cost" | grep :
}
role() { echo "$list" | awk -v col="$1" -v want="$2" '$col == want { print $1 }'; }
roles_like() { echo "$list" | awk -v col="$1" -v pre="$2" 'index($col, pre) == 1 { print $1 }'; }

# an empty file is a role nobody holds: nginx then refuses everyone there, which is the point
for f in loki-write loki-read loki-metrics prometheus-read prometheus-write; do : > "$stage/gateway/$f.htpasswd"; done
w=$(roles_like 2 write:); [ -z "$w" ] || hash "$nginx_cost" $w > "$stage/gateway/loki-write.htpasswd"
r=$(roles_like 2 read:); [ -z "$r" ] || hash "$nginx_cost" $r > "$stage/gateway/loki-read.htpasswd"
m=$(role 2 metrics); [ -z "$m" ] || hash "$nginx_cost" $m > "$stage/gateway/loki-metrics.htpasswd"
r=$(role 3 read); [ -z "$r" ] || hash "$nginx_cost" $r > "$stage/gateway/prometheus-read.htpasswd"
w=$(role 3 write); [ -z "$w" ] || hash "$nginx_cost" $w > "$stage/gateway/prometheus-write.htpasswd"
# the tenant of each Loki user; anyone else maps to nothing, so nginx sends no X-Scope-OrgID and Loki refuses
echo "$list" | awk '$2 ~ /:/ { split($2, a, ":"); printf "%s %s;\n", $1, a[2] }' > "$stage/gateway/tenants.map"
printf 'proxy_set_header Authorization "Basic %s";\n' \
  "$(printf 'prometheus-gateway:%s' "$(secret prometheus-gateway)" | base64 | tr -d '\n')" > "$stage/gateway/prometheus-auth.conf"

# a web.yml without users would start Prometheus open, so a failed hash stops here
hashed=$(hash 10 $internal)
[ "$(echo "$hashed" | grep -c :)" = 2 ] || { echo "could not hash Prometheus's own users" >&2; exit 1; }
{
  echo "# built by gateway/credentials.sh; the gateway and Prometheus's scrape of itself"
  echo "basic_auth_users:"
  echo "$hashed" | sed 's/^\([^:]*\):\(.*\)$/  \1: "\2"/'
} > "$stage/prometheus/web.yml"
secret prometheus-self > "$stage/prometheus/self.password"
secret prometheus > "$stage/prometheus/loki.password"
secret homelab-docker > "$stage/alloy/homelab-docker.password"
for u in $(echo "$list" | awk '$1 ~ /^grafana-/ { print $1 }'); do secret "$u" > "$stage/grafana/$u.password"; done
# the intake: its Prometheus writer, a Loki writer per tenant, and the tokens the boxes send, put in
# secrets/intake/<tenant>.token from 1Password (intake/README.md); without its token a tenant cannot start
secret intake > "$stage/intake/intake.password"
for u in $(echo "$list" | awk 'index($2, "write:") == 1 && $2 != "write:homelab" { print $1 }'); do
  secret "$u" > "$stage/intake/$u.password"
  [ -s "$secrets/intake/$u.token" ] || { echo "no $secrets/intake/$u.token: put the box's token there first, see intake/README.md" >&2; exit 1; }
done
# every token, a rotation's second one too; no newline, since the intake compares the file as it is
for f in "$secrets"/intake/*.token; do printf %s "$(cat "$f")" > "$stage/intake/$(basename "$f")"; done

# install <folder> <uid:gid>: replace its files one by one inside the mounted folder, then hand them to that user
install_for() {
  mkdir -p "$run/$1"
  docker run --rm -i --user 0 -v "$stage/$1:/new:ro" -v "$run/$1:/d" --entrypoint sh "$img" -c '
    set -e
    for f in /new/*; do n=$(basename "$f"); cp "$f" "/d/.$n.new"; mv -f "/d/.$n.new" "/d/$n"; done
    for f in /d/*; do [ -e "/new/$(basename "$f")" ] || rm -f "$f"; done
    chown -R "$0" /d; chmod 500 /d; chmod 400 /d/*' "$2"
}
install_for gateway 101:101
install_for prometheus 65534:65534
install_for alloy 473:473
install_for grafana 472:0
install_for intake 473:473

# what heartbeat.sh reads, as the Docker user: curl takes it with --netrc-file
printf 'machine 127.0.0.1 login heartbeat password %s\n' "$(secret heartbeat)" > "$secrets/heartbeat.netrc.new"
mv -f "$secrets/heartbeat.netrc.new" "$secrets/heartbeat.netrc"
# a web config Prometheus would refuse stops it at its next start, not now
docker run --rm -v "$run/prometheus:/s:ro" --user 65534 --entrypoint promtool "$(sed -n 's|^ *image: \(prom/prometheus:.*\)|\1|p' "$stack/compose.yml")" \
  check web-config /s/web.yml >/dev/null 2>&1 || { echo "Prometheus would refuse its web config" >&2; exit 1; }
# the tenant map is read at start only; a running gateway takes the new files now
gw=${GATEWAY_CONTAINER:-gateway}
[ "$(docker inspect -f '{{.State.Running}}' "$gw" 2>/dev/null)" != true ] || docker kill --signal HUP "$gw" >/dev/null
echo "credentials built for: $(echo "$list" | cut -d' ' -f1 | tr '\n' ' ')"
