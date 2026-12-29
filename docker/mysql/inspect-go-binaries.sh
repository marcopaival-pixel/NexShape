#!/bin/sh
set -e
for f in /usr/bin/mysql-secret-store-login-path /usr/bin/mysqlsh /usr/sbin/mysqld /usr/bin/mysql_migrate_keyring; do
  if [ -f "$f" ]; then
    echo "=== $f ==="
    strings "$f" 2>/dev/null | grep -E '^go[0-9]' | head -5 || true
    file "$f" 2>/dev/null || true
  fi
done
find /usr -type f -executable 2>/dev/null | while read -r f; do
  if strings "$f" 2>/dev/null | grep -q 'go1\.24\.6'; then
    echo "go1.24.6: $f"
  fi
done