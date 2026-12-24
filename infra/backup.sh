#!/bin/bash
# Saves a copy of the FamilyMed database on this computer and proves it can be read.
#   infra/backup.sh            save a copy, keep the last 14 days
#   infra/backup.sh restore FILE   load a copy into the EMPTY database in RESTORE_URL
# The address is read from ~/familymed-hosting/database.env (FAMILYMED_DATABASE_URL=...),
# which only the owner may read. Copies hold health records: keep this disk encrypted.
set -euo pipefail
umask 077
dir="${FAMILYMED_BACKUP_DIR:-$HOME/familymed-backups}"
image=postgres:17-alpine
network="${FAMILYMED_BACKUP_NETWORK:-bridge}"

pg() { docker run --rm -i --network "$network" -e DATABASE_URL "$image" sh -c "$1"; }

if [ "${1:-}" = restore ]; then
  export DATABASE_URL="${RESTORE_URL:?Set RESTORE_URL to the empty database}"
  tables=$(pg 'psql "$DATABASE_URL" -Atc "select count(*) from information_schema.tables where table_schema = '"'public'"'"')
  [ "$tables" = 0 ] || { echo "That database is not empty. Nothing was changed."; exit 1; }
  pg 'pg_restore --no-owner --no-acl --single-transaction --exit-on-error -d "$DATABASE_URL"' < "${2:?Which file?}"
  echo "Restored."
  exit
fi

file_env="${FAMILYMED_HOSTING_ENV:-$HOME/familymed-hosting/database.env}"
[ "$(stat -c %a "$file_env")" = 600 ] || { echo "$file_env must be private: chmod 600"; exit 1; }
DATABASE_URL=$(sed -n 's/^FAMILYMED_DATABASE_URL=//p' "$file_env")
export DATABASE_URL
mkdir -p "$dir"
file="$dir/familymed-$(date +%Y%m%d-%H%M%S).dump"
trap 'rm -f "$file.part"' EXIT
pg 'pg_dump -Fc --no-owner --no-acl "$DATABASE_URL"' > "$file.part"
pg 'pg_restore --list' < "$file.part" | grep -q 'TABLE DATA public users' || { echo "The copy is not readable."; exit 1; }
mv "$file.part" "$file"
# Old copies go only after a new one is known to be good.
find "$dir" -maxdepth 1 -name 'familymed-*.dump' -mtime +14 -delete
echo "Saved $file ($(du -h "$file" | cut -f1))"
