#!/usr/bin/env bash
# Valida imagem PHP já construída (CI / VPS). Uso: validate-production-php-image.sh <image-ref>
set -euo pipefail

IMAGE="${1:?image ref required}"

PLATFORM="$(docker image inspect "$IMAGE" --format '{{.Os}}/{{.Architecture}}')"
if [ "$PLATFORM" != "linux/amd64" ]; then
    echo "FATAL: image platform is $PLATFORM, expected linux/amd64" >&2
    exit 1
fi

docker run --rm --platform linux/amd64 --entrypoint /bin/sh "$IMAGE" -c '
    set -eu
    test "$(dpkg --print-architecture)" = amd64
    php -r "exit(PHP_INT_SIZE === 8 ? 0 : 1);"
    command -v php-fpm >/dev/null
    php -r "echo \"laravel:\".(file_exists(\"vendor/laravel/framework/src/Illuminate/Foundation/Application.php\")?\"present\":\"missing\").PHP_EOL;"
'

docker run --rm --platform linux/amd64 --entrypoint php "$IMAGE" artisan --version 2>/dev/null || true

echo "OK: $IMAGE validated as linux/amd64"