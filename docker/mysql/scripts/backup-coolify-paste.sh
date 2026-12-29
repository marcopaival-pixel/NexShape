#!/usr/bin/env bash
# Cole este ficheiro inteiro no terminal SSH da VPS / Coolify (servidor).
# Ajuste MYSQL_ROOT_PASSWORD antes de executar, ou exporte no ambiente.
set -euo pipefail

read -r -s -p "MYSQL_ROOT_PASSWORD: " MYSQL_ROOT_PASSWORD
echo
export MYSQL_ROOT_PASSWORD
export DB_DATABASE="${DB_DATABASE:-projetoacademia}"
export BACKUP_ROOT="${BACKUP_ROOT:-/root/backups/nexshape}"
export TS="$(date -u +%Y%m%dT%H%M%SZ)"

mkdir -p "$BACKUP_ROOT"

echo "==> Procurar container MySQL"
MYSQL_CONTAINER="$(docker ps --format '{{.Names}}' | grep -iE 'mysql' | head -1 || true)"
if [[ -z "$MYSQL_CONTAINER" ]]; then
  echo "Nenhum container mysql em execução. Containers:"
  docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'
  exit 1
fi
echo "Container: $MYSQL_CONTAINER"

MYSQL_VOLUME="$(docker inspect "$MYSQL_CONTAINER" --format '{{ range .Mounts }}{{ if eq .Destination "/var/lib/mysql" }}{{ .Name }}{{ end }}{{ end }}')"
echo "Volume: ${MYSQL_VOLUME:-?}"

echo "==> Validar dados"
docker exec "$MYSQL_CONTAINER" mysqladmin ping -h 127.0.0.1 -u root -p"$MYSQL_ROOT_PASSWORD"
TABLE_COUNT="$(docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse \
  "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${DB_DATABASE}';")"
echo "table_count=$TABLE_COUNT"
if [[ "${TABLE_COUNT:-0}" -lt 1 ]]; then
  echo "AVISO: nenhuma tabela na base ${DB_DATABASE}." >&2
fi

DUMP_BASENAME="nexshape-${DB_DATABASE}-pre-mysql-hardened-${TS}"
DUMP_GZ="${BACKUP_ROOT}/${DUMP_BASENAME}.sql.gz"
DUMP_SHA="${DUMP_GZ}.sha256"
DUMP_META="${BACKUP_ROOT}/${DUMP_BASENAME}.meta.txt"

echo "==> mysqldump"
docker exec "$MYSQL_CONTAINER" mysqldump \
  -h 127.0.0.1 -u root -p"$MYSQL_ROOT_PASSWORD" \
  --single-transaction --quick --lock-tables=false \
  --routines --triggers --events \
  --hex-blob --default-character-set=utf8mb4 \
  --set-gtid-purged=OFF \
  --databases "$DB_DATABASE" \
| gzip -9 > "$DUMP_GZ"

gzip -t "$DUMP_GZ"
sha256sum "$DUMP_GZ" | tee "$DUMP_SHA"
sha256sum -c "$DUMP_SHA"

MYSQL_VERSION="$(docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse "SELECT VERSION();")"
BYTES="$(wc -c < "$DUMP_GZ")"

cat > "$DUMP_META" <<EOF
backup_file=${DUMP_GZ}
created_utc=${TS}
mysql_container=${MYSQL_CONTAINER}
mysql_volume=${MYSQL_VOLUME}
database=${DB_DATABASE}
mysql_version=${MYSQL_VERSION}
table_count=${TABLE_COUNT}
bytes_gz=${BYTES}
sha256=$(awk '{print $1}' "$DUMP_SHA")
operator=$(whoami)@$(hostname -f 2>/dev/null || hostname)
EOF

echo "==> Evidência"
ls -lh "$DUMP_GZ"
cat "$DUMP_META"
echo "OK — guarde estes 3 ficheiros e cole a saída no chat para registo."