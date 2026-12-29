#!/usr/bin/env bash
# Compara módulos PHP entre duas imagens (Debian produção vs Alpine POC).
# Uso: bash docker/production/compare-php-extensions.sh [debian_tag] [alpine_tag]
set -euo pipefail

DEBIAN_IMAGE="${1:-nexshape-production-php:112eb82}"
ALPINE_IMAGE="${2:-nexshape-production-php:alpine-poc}"

CANONICAL=(
    bcmath curl dom exif fileinfo gd intl mbstring mysqlnd opcache openssl
    pcntl pdo pdo_mysql pdo_sqlite redis simplexml sodium xml xmlreader xmlwriter zip
)

normalize_php_module_line() {
    sed -e 's/^zend opcache$/opcache/' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
}

php_modules() {
    local img="$1"
    docker run --rm --entrypoint php "$img" -m 2>/dev/null \
        | tr '[:upper:]' '[:lower:]' \
        | normalize_php_module_line \
        | grep -v '^$' \
        | sort -u
}

mods_debian="$(php_modules "$DEBIAN_IMAGE")"
mods_alpine="$(php_modules "$ALPINE_IMAGE")"

printf 'Comparing PHP modules\n  Debian: %s\n  Alpine: %s\n\n' "$DEBIAN_IMAGE" "$ALPINE_IMAGE"

missing_debian=()
missing_alpine=()
for ext in "${CANONICAL[@]}"; do
    deb_has=0
    alp_has=0
    printf '%s\n' "$mods_debian" | grep -qx "$ext" && deb_has=1
    printf '%s\n' "$mods_alpine" | grep -qx "$ext" && alp_has=1
    if [ "$deb_has" = 0 ]; then missing_debian+=("$ext"); fi
    if [ "$alp_has" = 0 ]; then missing_alpine+=("$ext"); fi
    if [ "$deb_has" = 0 ] && [ "$alp_has" = 0 ]; then
        printf '  [FAIL] %-12s ausente em Debian e Alpine\n' "$ext"
    elif [ "$deb_has" = "$alp_has" ]; then
        printf '  [OK] %-12s debian=%s alpine=%s\n' "$ext" "$deb_has" "$alp_has"
    else
        printf '  [!!] %-12s debian=%s alpine=%s\n' "$ext" "$deb_has" "$alp_has"
    fi
done

echo
only_debian="$(comm -23 <(printf '%s\n' "$mods_debian") <(printf '%s\n' "$mods_alpine") | grep -v '^$' || true)"
only_alpine="$(comm -13 <(printf '%s\n' "$mods_debian") <(printf '%s\n' "$mods_alpine") | grep -v '^$' || true)"
if [ -n "$only_debian" ]; then
    echo "Only in Debian image:"
    printf '  %s\n' $only_debian
fi
if [ -n "$only_alpine" ]; then
    echo "Only in Alpine image:"
    printf '  %s\n' $only_alpine
fi

if [ "${#missing_debian[@]}" -gt 0 ] || [ "${#missing_alpine[@]}" -gt 0 ]; then
    echo
    echo "FATAL: canonical extension mismatch" >&2
    exit 1
fi

echo
echo "OK: canonical PHP extensions match between images"