# Validação local — Fase 2 (`security/production-hardening-phase2`)

**Data:** 2026-12-29 | **Ambiente:** Windows, Docker Desktop 29.x  
**Não substitui** Grype/Coolify Strict na VPS Hostinger.

| Verificação | Resultado |
|-------------|-----------|
| `php artisan test` | **114 passed** (347 assertions) |
| `composer validate --strict` | OK (warning `endroid/qr-code` pin) |
| `composer audit --no-dev` | **0 advisories** |
| `composer install --no-dev` | OK |
| Build `nginx-runtime` → `nexshape-web:phase2-test` | OK |
| Build `php-runtime` → `nexshape-php:phase2-test` (`linux/amd64`) | OK (digest único corrigido em `fix/docker-amd64-production` — ver [DOCKER_AMD64_REMEDIATION.md](./DOCKER_AMD64_REMEDIATION.md)) |
| Web: `curl` ausente no PATH | OK |
| PHP: `gosu` go1.26.12, extensões gd/redis/pdo_mysql/curl, sem `gcc` | OK |
| MySQL / Redis Dockerfiles | Inalterados (fase 1) |
| Grype / Trivy completo (4 imagens) | **Pendente VPS** |
| Coolify scanner integrado | **Pendente VPS** |
| E2E homologação/produção | **Pendente operador** |

Detalhes: [PRODUCTION_HARDENING_PHASE2.md](./PRODUCTION_HARDENING_PHASE2.md).