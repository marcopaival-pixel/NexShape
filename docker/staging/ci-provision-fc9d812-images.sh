#!/usr/bin/env bash
# Provisiona tags locais fc9d812/c197221 no runner CI (build a partir do commit fonte ou pull GHCR).
# NÃO equivale automaticamente aos digests homologados na VPS — regista digests deste build/pull.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

NEXSHAPE_FC9D812_COMMIT="${NEXSHAPE_FC9D812_COMMIT:-fc9d8122c164809c917643e04b6d0360e6171427}"
PHP_LOCAL="${NEXSHAPE_CI_PHP_IMAGE:-nexshape-production-php:alpine-fc9d812}"
WEB_LOCAL="${NEXSHAPE_CI_WEB_IMAGE:-nexshape-production-web:fc9d812}"
MYSQL_LOCAL="${NEXSHAPE_CI_MYSQL_IMAGE:-nexshape-production-mysql:c197221}"
REDIS_LOCAL="${NEXSHAPE_CI_REDIS_IMAGE:-nexshape-production-redis:c197221}"

DIGEST_LOG="${STAGING_CI_IMAGE_DIGEST_LOG:-${ROOT}/docker/staging/fixtures/ci-runner-image-digests.txt}"
VITE_KEY="${NEXSHAPE_CI_VITE_REVERB_APP_KEY:-ci_unit_test_reverb_app_key_32c}"
HOMOLOG_HOST="${NEXSHAPE_HOMOLOG_HOST:-homolog-nexshape.paivatech.com.br}"

log_digest() {
    local name="$1"
    local ref="$2"
    local digest
    digest="$(docker image inspect "$ref" --format '{{.Id}}' 2>/dev/null || true)"
  echo "${name} ref=${ref} id=${digest} source_commit=${NEXSHAPE_FC9D812_COMMIT} note=ci_runner_not_vps_homolog" | tee -a "$DIGEST_LOG"
}

require_docker() {
    command -v docker >/dev/null 2>&1 || { echo "FATAL: docker obrigatório" >&2; exit 1; }
    docker info >/dev/null 2>&1 || { echo "FATAL: docker daemon indisponível" >&2; exit 1; }
}

already_present() {
    docker image inspect "$PHP_LOCAL" >/dev/null 2>&1 \
        && docker image inspect "$WEB_LOCAL" >/dev/null 2>&1 \
        && docker image inspect "$MYSQL_LOCAL" >/dev/null 2>&1 \
        && docker image inspect "$REDIS_LOCAL" >/dev/null 2>&1
}

try_ghcr_pull() {
    local repo="${GITHUB_REPOSITORY:-}"
    [ -n "$repo" ] || return 1
    local repo_lc
    repo_lc="$(echo "$repo" | tr '[:upper:]' '[:lower:]')"
    local php_ghcr="ghcr.io/${repo_lc}/nexshape-php:${NEXSHAPE_FC9D812_COMMIT}"
    local web_ghcr="ghcr.io/${repo_lc}/nexshape-web:${NEXSHAPE_FC9D812_COMMIT}"
    local mysql_ghcr="ghcr.io/${repo_lc}/nexshape-mysql:${NEXSHAPE_FC9D812_COMMIT}"
    local redis_ghcr="ghcr.io/${repo_lc}/nexshape-redis:${NEXSHAPE_FC9D812_COMMIT}"

    echo "==> Tentativa GHCR (commit ${NEXSHAPE_FC9D812_COMMIT})"
  if ! docker pull "$php_ghcr" 2>/dev/null; then
    return 1
  fi
    docker tag "$php_ghcr" "$PHP_LOCAL"
  docker pull "$web_ghcr" && docker tag "$web_ghcr" "$WEB_LOCAL" || return 1
  docker pull "$mysql_ghcr" && docker tag "$mysql_ghcr" "$MYSQL_LOCAL" || return 1
  docker pull "$redis_ghcr" && docker tag "$redis_ghcr" "$REDIS_LOCAL" || return 1
    echo "OK: imagens obtidas do GHCR e reetiquetadas (tags locais VPS)"
    return 0
}

build_from_commit() {
    local wt="${ROOT}/.ci-worktree-fc9d812"
    rm -rf "$wt"
    echo "==> git worktree ${NEXSHAPE_FC9D812_COMMIT}"
    git worktree add --detach "$wt" "$NEXSHAPE_FC9D812_COMMIT"

    local common_vite=(
        --build-arg "VITE_BROADCAST_CONNECTION=reverb"
        --build-arg "VITE_REVERB_APP_KEY=${VITE_KEY}"
        --build-arg "VITE_REVERB_HOST=${HOMOLOG_HOST}"
        --build-arg "VITE_REVERB_PORT=443"
        --build-arg "VITE_REVERB_SCHEME=https"
    )

    echo "==> Build PHP Alpine (fonte commit fc9d812)"
    docker build -f "${wt}/docker/production/Dockerfile.php-alpine" \
        --target php-runtime \
        --build-arg "NEXSHAPE_BUILD_VERSION=alpine-fc9d812" \
        "${common_vite[@]}" \
        -t "$PHP_LOCAL" \
        "${wt}"

    echo "==> Build Web Nginx (fonte commit fc9d812)"
    docker build -f "${wt}/docker/production/Dockerfile" \
        --target nginx-runtime \
        --build-arg "NEXSHAPE_BUILD_VERSION=fc9d812" \
        "${common_vite[@]}" \
        -t "$WEB_LOCAL" \
        "${wt}"

    echo "==> Build MySQL c197221 (Dockerfile do commit fonte)"
    if [ -f "${wt}/docker/mysql/Dockerfile.production" ]; then
        docker build -f "${wt}/docker/mysql/Dockerfile.production" \
            --build-arg "MYSQL_DIGEST=${MYSQL_DIGEST:-sha256:40cbe63f35f4ebcf8261d4bf3eceabce8a7d0043fef38b36315206a0c91a60ea}" \
            -t "$MYSQL_LOCAL" \
            "${wt}"
    else
        echo "FATAL: Dockerfile MySQL ausente no commit ${NEXSHAPE_FC9D812_COMMIT}" >&2
        exit 1
    fi

    echo "==> Build Redis c197221"
    if [ -f "${wt}/docker/production/redis/Dockerfile" ]; then
        docker build -f "${wt}/docker/production/redis/Dockerfile" \
            --build-arg "REDIS_DIGEST=${REDIS_DIGEST:-sha256:7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe}" \
            -t "$REDIS_LOCAL" \
            "${wt}"
    else
        echo "FATAL: Dockerfile Redis ausente no commit ${NEXSHAPE_FC9D812_COMMIT}" >&2
        exit 1
    fi

    git worktree remove --force "$wt" 2>/dev/null || rm -rf "$wt"
    echo "OK: build local a partir de ${NEXSHAPE_FC9D812_COMMIT}"
}

require_docker
: >"$DIGEST_LOG"
echo "# CI runner image digests — $(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$DIGEST_LOG"
echo "# AVISO: não declarar equivalência com digests VPS em PR39_FC9D812_VULNERABILITY_RECONCILIATION.md" >>"$DIGEST_LOG"

if already_present; then
    echo "OK: imagens já presentes localmente"
else
    if ! try_ghcr_pull; then
        build_from_commit
    fi
fi

for pair in \
    "PHP ${PHP_LOCAL}" \
    "WEB ${WEB_LOCAL}" \
    "MYSQL ${MYSQL_LOCAL}" \
    "REDIS ${REDIS_LOCAL}"; do
    log_digest "${pair%% *}" "${pair#* }"
done

export NEXSHAPE_PHP_IMAGE="$PHP_LOCAL"
export NEXSHAPE_WEB_IMAGE="$WEB_LOCAL"
export NEXSHAPE_MYSQL_IMAGE="$MYSQL_LOCAL"
export NEXSHAPE_REDIS_IMAGE="$REDIS_LOCAL"

echo "OK: ci-provision-fc9d812-images.sh"
echo "NEXSHAPE_PHP_IMAGE=${PHP_LOCAL}"
cat "$DIGEST_LOG"