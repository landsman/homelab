#!/bin/sh
# Dumps every database into <dir>, keeping 14 days. A failed dump leaves no
# file behind: an empty one every night once looked like a backup.
#   ./backup.sh <service> <user> <dir>
set -eu

file="$3/database-backup-$(date +%Y%m%d_%H%M%S).sql.gz"
trap 'rm -f "$file.sql" "$file.part"' EXIT

docker compose exec -T "$1" pg_dumpall -U "$2" > "$file.sql"
gzip -c "$file.sql" > "$file.part"
mv "$file.part" "$file"

find "$3" -name "database-backup-*.sql.gz" -mtime +14 -delete
