#!/usr/bin/env bash

set -euo pipefail

REMOTE="azure-nc"				# Apodo de host definido en ~/.ssh/config
NC_CONTAINER="nc-app"			# Nombre del contenedor de Nextcloud
DB_CONTAINER="nc-db"				# Nombre del contenedor de MariaDB
DB_NAME="nextcloud"				# Nombre de la base de datos
DEST="/srv/backups/nextcloud"	# Destino del backup dentro del servidor privado
MIN_FREE_GB=5					# No respaldar si quedan menos GB libres

STAMP="$(date +%F_%H%M)"
OUT="$DEST/$STAMP"
LOG="$DEST/backup.log"
mkdir -p "$DEST"
exec >>"$LOG" 2>&1
echo "=== $(date '+%F %T') inicio ==="

# Verificar espacio libre antes de empezar
FREE_GB="$(df --output=avail -BG "$DEST" | tail -1 | tr -dc '0-9')"
if [ "$FREE_GB" -lt "$MIN_FREE_GB" ]; then
  echo "ERROR: solo ${FREE_GB}G libres (mínimo ${MIN_FREE_GB}G). Backup cancelado."
  exit 1
fi

mkdir -p "$OUT"

occ() { ssh "$REMOTE" "docker exec -u www-data $NC_CONTAINER php occ $*"; }

# Si algo falla, quitar modo mantenimiento y borrar el backup incompleto
cleanup() {
  rc=$?
  occ maintenance:mode --off || true
  if [ $rc -ne 0 ]; then
    echo "ERROR ($rc), se elimina $OUT"
    rm -rf "$OUT"
  fi
  echo "=== $(date '+%F %T') fin (rc=$rc) ==="
}
trap cleanup EXIT

occ maintenance:mode --on

# 1) Base de datos
ssh "$REMOTE" "docker exec $DB_CONTAINER sh -c 'mariadb-dump -u root -p\"\$MYSQL_ROOT_PASSWORD\" --single-transaction --default-character-set=utf8mb4 $DB_NAME'" \
  | gzip > "$OUT/db.sql.gz"

# 2) Config, apps y datos
ssh "$REMOTE" "docker exec $NC_CONTAINER tar czf - -C /var/www/html ." \
  > "$OUT/html.tar.gz"

occ maintenance:mode --off

# Verificación básica de los archivos
gzip -t "$OUT/db.sql.gz"
tar tzf "$OUT/html.tar.gz" >/dev/null
du -sh "$OUT"
