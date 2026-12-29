# Validação local — branch `security/production-hardening`

**Data:** 2026-12-29 (estação Windows, Docker Desktop 29.x)  
**Escopo:** pré-PR; **não** substitui scanner Coolify/Grype na VPS.

| Verificação | Resultado |
|-------------|-----------|
| `php artisan test` | **114 passed** (347 assertions) |
| `npm run build` (Vite 6.4.3) | **OK** |
| `docker compose … config` | **OK** (env dummy: APP_KEY, DB_PASSWORD, REDIS_PASSWORD, MYSQL_ROOT_PASSWORD) |
| Build `php-runtime` → `nexshape-php:audit-test` | **OK** |
| Build `nginx-runtime` → `nexshape-web:audit-test` | **OK** |
| Build `Dockerfile.production` mysql | **OK** |
| Build `redis/Dockerfile` | **OK** |
| PHP extensões (`gd`, `zip`, `redis`, `pdo_mysql`, …) | **OK** (após fix `RUNTIME_PKGS`) |
| `nginx -t` isolado no container web | **Falha esperada** (`upstream "php"` só resolve na rede Compose) |
| `php artisan migrate:status` | **Não executado** (MySQL local sem credencial válida) |
| Grype / Trivy nas imagens | **Pendente** (CLI ausente nesta máquina) |