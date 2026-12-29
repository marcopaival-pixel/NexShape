#!/usr/bin/env bash
# NexShape — backup lógico MySQL (produção / VPS / Coolify)
# Uso: export MYSQL_ROOT_PASSWORD=... DB_DATABASE=projetoacademia
#      ./backup-production.sh [docker-compose-dir]
#
# Não apaga volumes. Escreve dump gzip + sha256 + meta.txt em BACKUP_ROOT.
set -euo pipefail

COMPOSE_DIR="${1:-.}"
COMPOSE_FILE="${COMPOSE_FILE:-compose.production.yaml}"
BACKUP_ROOT="${BACKUP_ROOT:-/root/backups/nexshape}"
DB_DATABASE="${DB_DATABASE:-projetoacademia}"
SERVICE="${MYSQL_SERVICE:-mysql}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"

if [[ -z "${MYSQL_ROOT_PASSWORD:-}" ]]; then
  echo "Erro: defina MYSQL_ROOT_PASSWORD (valor do Coolify)." >&2
  exit 1
fi

mkdir -p "$BACKUP_ROOT"
DUMP_BASENAME="nexshape-${DB_DATABASE}-pre-mysql-hardened-${TS}"
DUMP_GZ="${BACKUP_ROOT}/${DUMP_BASENAME}.sql.gz"
DUMP_SHA="${DUMP_GZ}.sha256"
DUMP_META="${BACKUP_ROOT}/${DUMP_BASENAME}.meta.txt"

cd "$COMPOSE_DIR"

echo "==> Ping MySQL"
docker compose -f "$COMPOSE_FILE" exec -T "$SERVICE" \
  mysqladmin ping -h 127.0.0.1 -u root -p"$MYSQL_ROOT_PASSWORD"

echo "==> mysqldump (single-transaction, routines, triggers, events)"
docker compose -f "$COMPOSE_FILE" exec -T "$SERVICE" \
  mysqldump \
    -h 127.0.0.1 \
    -u root \
    -p"$MYSQL_ROOT_PASSWORD" \
    --single-transaction \
    --quick \
    --lock-tables=false \
    --routines \
    --triggers \
    --events \
    --hex-blob \
    --default-character-set=utf8mb4 \
    --set-gtid-purged=OFF \
    --databases "$DB_DATABASE" \
  | gzip -9 > "$DUMP_GZ"

echo "==> Validação"
gzip -t "$DUMP_GZ"
BYTES="$(wc -c < "$DUMP_GZ")"
if [[ "$BYTES" -lt 1024 ]]; then
  echo "Erro: dump suspeito (menos de 1 KiB)." >&2
  exit 1
fi
sha256sum "$DUMP_GZ" | tee "$DUMP_SHA"
sha256sum -c "$DUMP_SHA"

MYSQL_CONTAINER="$(docker compose -f "$COMPOSE_FILE" ps -q "$SERVICE")"
MYSQL_VOLUME="$(docker inspect "$MYSQL_CONTAINER" --format '{{ range .Mounts }}{{ if eq .Destination "/var/lib/mysql" }}{{ .Name }}{{ end }}{{ end }}')"
TABLE_COUNT="$(docker compose -f "$COMPOSE_FILE" exec -T "$SERVICE" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse \
  "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${DB_DATABASE}';")"
MYSQL_VERSION="$(docker compose -f "$COMPOSE_FILE" exec -T "$SERVICE" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse "SELECT VERSION();")"

cat > "$DUMP_META" <<EOF
backup_file=${DUMP_GZ}
created_utc=${TS}
compose_dir=${COMPOSE_DIR}
mysql_container=${MYSQL_CONTAINER}
mysql_volume=${MYSQL_VOLUME}
database=${DB_DATABASE}
mysql_version=${MYSQL_VERSION}
table_count=${TABLE_COUNT}
bytes_gz=${BYTES}
sha256=$(awk '{print $1}' "$DUMP_SHA")
operator=$(whoami)@$(hostname -f 2>/dev/null || hostname)
EOF

echo "==> Concluído"
ls -lh "$DUMP_GZ"
cat "$DUMP_META"
echo "Preencha a checklist em docs/security/PRODUCAO_BACKUP_E_LIBERACAO.md"