#!/bin/sh
# Barreira de build/runtime: entrypoint deve ser legível por www-data (gosu re-exec).
set -eu

EP=/usr/local/bin/docker-entrypoint.sh

if [ ! -f "$EP" ]; then
    echo "FATAL: missing $EP" >&2
    exit 1
fi

perms="$(stat -c '%a' "$EP" 2>/dev/null || true)"
if [ "$perms" != "755" ]; then
    echo "FATAL: $EP mode is ${perms:-unknown}, expected 755 (chmod +x on a 0600 COPY yields 0711 — www-data cannot read shell scripts)" >&2
    exit 1
fi

owner_uid="$(stat -c '%u' "$EP")"
owner_gid="$(stat -c '%g' "$EP")"
if [ "$owner_uid" != "0" ] || [ "$owner_gid" != "0" ]; then
    echo "FATAL: $EP owner is ${owner_uid}:${owner_gid}, expected root:root (0:0)" >&2
    exit 1
fi

if ! gosu www-data test -r "$EP"; then
    echo "FATAL: www-data cannot read $EP" >&2
    exit 1
fi
if ! gosu www-data test -x "$EP"; then
    echo "FATAL: www-data cannot execute $EP" >&2
    exit 1
fi
if ! gosu www-data sh -c "head -n 1 '$EP' | grep -q '^#!/bin/sh'"; then
    echo "FATAL: www-data shell cannot open $EP for reading" >&2
    exit 1
fi

# UID/GID www-data (Alpine 82; Debian pode diferir — validamos o utilizador configurado no entrypoint).
www_uid="$(id -u www-data)"
www_gid="$(id -g www-data)"
case "$www_uid" in
    33|82) ;;
    *)
        echo "FATAL: unexpected www-data uid=$www_uid (expected 33 Debian or 82 Alpine)" >&2
        exit 1
        ;;
esac

for dir in storage bootstrap/cache; do
    if [ ! -d "$dir" ]; then
        echo "FATAL: missing $dir in image" >&2
        exit 1
    fi
    dir_uid="$(stat -c '%u' "$dir")"
    dir_gid="$(stat -c '%g' "$dir")"
    if [ "$dir_uid" != "$www_uid" ] || [ "$dir_gid" != "$www_gid" ]; then
        echo "FATAL: $dir owner is ${dir_uid}:${dir_gid}, expected ${www_uid}:${www_gid} (www-data)" >&2
        exit 1
    fi
done

if ! gosu www-data sh -c 'touch storage/logs/.nexshape-entrypoint-write-test && rm -f storage/logs/.nexshape-entrypoint-write-test'; then
    echo "FATAL: www-data cannot write to storage/logs" >&2
    exit 1
fi
if ! gosu www-data sh -c 'touch bootstrap/cache/.nexshape-entrypoint-write-test && rm -f bootstrap/cache/.nexshape-entrypoint-write-test'; then
    echo "FATAL: www-data cannot write to bootstrap/cache" >&2
    exit 1
fi

# Smoke: root → gosu www-data → gosu-inner → exec (sem sobrescrever ENTRYPOINT).
export APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:2fl+KtvkdphvQyEfm3rpsGEHFVlY2oWdt0X45N5AaxE=}"
export DB_CONNECTION=sqlite
export RUN_MIGRATIONS=false
export OPTIMIZE_ON_START=false
if ! "$EP" true; then
    echo "FATAL: entrypoint root→gosu www-data re-exec smoke failed" >&2
    exit 1
fi

echo "OK: docker-entrypoint.sh 0755 root:root, www-data read/exec, gosu re-exec, storage writable"