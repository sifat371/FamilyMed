#!/bin/sh
# Runs inside the backup container. "once" saves one copy, "daily" repeats every 24 hours.
set -u
umask 077
save() {
  file="/backups/familymed-$(date +%Y%m%d-%H%M%S).dump"
  if pg_dump -Fc --no-owner --no-acl > "$file.part" \
    && pg_restore --list "$file.part" | grep -q 'TABLE DATA public users'; then
    mv "$file.part" "$file"
    # Old copies go only after a new one is known to be good.
    find /backups -maxdepth 1 -name 'familymed-*.dump' -mtime +14 -delete
    echo "Saved $file"
  else
    rm -f "$file.part"
    echo "BACKUP FAILED" >&2
    return 1
  fi
}
[ "${1:-once}" = daily ] || { save; exit; }
sleep 60 # let the API create the tables on a first start
while :; do
  if save; then sleep 86400; else sleep 600; fi
done
