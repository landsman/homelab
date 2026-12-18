#!/bin/sh
# Backs Postgres up into <dir>, keeping 14 days. A failed run leaves no file
# behind: an empty one every night once looked like a backup.
#   ./backup.sh dump   <service> <dir>   every database as SQL, server running
#   ./backup.sh volume <service> <dir>   the data volume, server stopped for it
set -eu
umask 077

mode=$1 service=$2 dir=$3
case $mode in
  dump) name=backup ext=sql.gz ;;
  volume) name=volume ext=tar.gz ;;
  *) echo "usage: $0 dump|volume <service> <dir>" >&2; exit 2 ;;
esac
file="$dir/database-$name-$(date +%Y%m%d_%H%M%S).$ext"

finish() {
  rm -f "$file.sql" "$file.part"
  if [ "$mode" = volume ]; then docker compose start "$service"; fi
}
trap finish EXIT

if [ "$mode" = dump ]; then
  docker compose exec -T "$service" pg_dumpall -U postgres > "$file.sql"
  gzip -c "$file.sql" > "$file.part"
else
  # copied while running, the files of a cluster do not agree with each other
  docker compose stop "$service"
  docker compose run --rm --no-deps -T --entrypoint tar "$service" \
    -C /var/lib/postgresql -czf - . > "$file.part"
fi
mv "$file.part" "$file"

find "$dir" -name "database-$name-*.$ext" -mtime +14 -delete
