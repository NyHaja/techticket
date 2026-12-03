#!/usr/bin/env bash
# Sauvegarde de la base TechTicket (pg_dump), conservation 7 jours.
# Lancé chaque nuit par le timer systemd, ou à la main : sudo ./scripts/backup.sh
set -euo pipefail

APP_DIR=/opt/techticket
BACKUP_DIR=/var/backups/techticket
KEEP_DAYS=7
cd "$APP_DIR"

COMPOSE=(docker compose -f docker-compose.prod.yml --env-file .env.prod --env-file .env.version)
POSTGRES_USER=$(grep -E '^POSTGRES_USER=' .env.prod | cut -d= -f2)
POSTGRES_DB=$(grep -E '^POSTGRES_DB=' .env.prod | cut -d= -f2)
# URL de ping healthchecks.io (dead man's switch), facultative
HC_URL=$(grep -E '^HEALTHCHECK_BACKUP_URL=' .env.prod | cut -d= -f2- || true)

FILE="$BACKUP_DIR/techticket-$(date +%Y-%m-%d_%H%M).dump"
trap 'rm -f "$FILE.tmp"' EXIT   # pas de fichier à moitié écrit en cas d'échec

# -T : pas de terminal (il abîmerait le fichier binaire)
# -Fc : format compressé, restaurable avec pg_restore
"${COMPOSE[@]}" exec -T postgres pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc > "$FILE.tmp"

# Vérifie que la sauvegarde est lisible avant de la garder
"${COMPOSE[@]}" exec -T postgres pg_restore --list < "$FILE.tmp" > /dev/null
mv "$FILE.tmp" "$FILE"
chmod 640 "$FILE"

# Rotation : supprime les sauvegardes de plus de KEEP_DAYS jours
find "$BACKUP_DIR" -name 'techticket-*.dump' -mtime +$((KEEP_DAYS - 1)) -delete

echo "✅ Sauvegarde : $FILE ($(du -h "$FILE" | cut -f1))"

# Signal « tout va bien » : s'il n'arrive pas, healthchecks.io envoie une alerte
if [[ -n "$HC_URL" ]]; then
  curl -fsS -m 10 --retry 3 "$HC_URL" > /dev/null
fi