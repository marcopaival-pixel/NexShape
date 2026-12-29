# NexShape — Hardening de produção (Fase 2)

**Branch:** `security/production-hardening-phase2`  
**Commit de referência VPS (fase 1):** `c197221`  
**Data desta entrega:** 2026-12-29  
**Escopo:** remediação PHP/Web/Composer, PSR-4, Laravel 12, documentação MySQL/Coolify. **Sem deploy automático na VPS.**

## Diagnóstico consolidado (pós-build `c197221` na Hostinger)

| Imagem | Situação reportada (Grype/Coolify) | Ação fase 2 |
|--------|-----------------------------------|-------------|
| **Redis** 7.4.12 | 0 Critical/High/Medium; 2 Low | **Sem alteração** de Dockerfile — revalidar após qualquer mudança de base |
| **Web/Nginx** | 15× High em `curl` 8.23.0-r0 (CVE-2026-124334 … CVE-2026-115528) | `apk del curl` após upgrade; healthcheck permanece `wget` → `/up` |
| **PHP-FPM** | Critical/High em OS + binário Go antigo (`gosu` do pacote Debian) + Composer | Base **Debian 13 trixie** + `gosu` rebuild (Go 1.26) + purge `-dev`/toolchain |
| **MySQL** 8.4.13 | 7 High + 16 Medium (muitos `ELSA-*` com `*_fips`) | Investigação documentada; imagem fase 1 mantida |
| **Coolify scanner** | `Deploy blocked: The scan could not run` | Runbook ampliado — ver [COOLIFY_SCAN_TROUBLESHOOTING.md](./COOLIFY_SCAN_TROUBLESHOOTING.md) |
| **Composer (app)** | Laravel 11.57.2 com GHSA sem backport em 11.x | Migração **Laravel 12.78.0** + deps corrigidas |

## Matriz antes / depois (local + evidência parcial)

| Camada | Antes (VPS / audit) | Depois (branch fase 2) | Evidência |
|--------|---------------------|-------------------------|-----------|
| Nginx High (cURL) | 15 | **0 esperado** (pacote `curl` removido) | `docker run … which curl` → ausente; build `nexshape-web:phase2-test` |
| `composer audit --no-dev` | 44 advisories / 6 pacotes (11.57.2) | **0 advisories** | CLI local 2026-12-29 |
| Laravel | 11.57.2 | **12.78.0** | `composer.lock` |
| Reverb | 1.13.0 (High sem fix em L11) | **1.15.0** | lock |
| Livewire (trans.) | 4.2.4 | **4.4.14** | lock |
| PSR-4 `AiUsageCard` | `AIUsageCard.php` vs classe `AiUsageCard` | **`AiUsageCard.php`** | git rename + `composer dump-autoload -o` no build |
| PHP base | bookworm @ `9fb1ae5…` | **trixie** @ `4292250d…` | `docker/production/Dockerfile` |
| PHP `gosu` | pacote Debian (stdlib Go antigo no scanner) | **rebuild gosu 1.17** (Go 1.26) | mesmo padrão MySQL |
| Redis / MySQL Dockerfiles | endurecidos fase 1 | **inalterados** | — |

> **Produção:** contagem Critical/High no painel Coolify Strict só é aceita após rebuild das quatro imagens na VPS e novo export JSON. Valores acima são **local/estação + expectativa técnica**, não declaração de go-live.

## Alterações realizadas

### Web (`nginx-runtime`)

1. `apk upgrade` (stable Alpine 3.24).
2. `apk del --no-cache curl` — remove `curl`, `libcurl` e dependências não usadas (Nginx não chama HTTP client; FastCGI para `php:9000`).
3. Healthcheck inalterado: `wget -qO- http://127.0.0.1/up`.

CVEs cURL citados no escopo mapeiam ao pacote Alpine `curl` 8.23.0-r0; após remoção, Grype não deve associar esses IDs à imagem Web.

### PHP (`php-runtime` + estágio `vendor`)

1. `PHP_DISTRO=trixie`, digests **amd64 separados** CLI/FPM — ver [DOCKER_AMD64_REMEDIATION.md](./DOCKER_AMD64_REMEDIATION.md) (correção pós-`1feb6f1`; digest único anterior era **linux/386**).
2. Estágio `gosu-builder` (Go **1.26**) substitui pacote `gosu` do Debian — mitiga detecção de stdlib Go 1.19.x no binário embutido.
3. `install-php-extensions.sh`: runtime `libicu76` / `libzip5` em trixie; purge de `-dev` e `${PHPIZE_DEPS}` no runtime.
4. Mantidos no runtime: `curl` (CLI), `default-mysql-client` (backup lógico), extensões `gd`, `zip`, `redis`, `pdo_mysql`, `intl`, etc.

### Laravel e dependências

| Pacote | Versão anterior | Versão fase 2 |
|--------|-----------------|---------------|
| `laravel/framework` | 11.57.2 | **12.78.0** |
| `laravel/reverb` | 1.13.0 | **1.15.0** |
| `laravel/pulse` | 1.7.3 | **1.12.0** |
| `laravel/sanctum` | 4.3.2 | **4.5.0** |
| `livewire/livewire` | 4.2.4 | **4.4.14** |
| `sentry/sentry-laravel` | 4.25.1 | **4.32.0** |
| `openai-php/client` | 0.19.1 | **0.22.0** |

- `composer validate --strict`: válido (warning apenas em `endroid/qr-code` pin fixo).
- `composer install --no-dev`: reproduzível a partir do lock.
- **Não** foi usado `--ignore-platform-reqs`.

### PSR-4

- Renomeado `app/Livewire/Pulse/AIUsageCard.php` → `AiUsageCard.php` (classe `App\Livewire\Pulse\AiUsageCard`).
- Referência Livewire: `livewire:pulse.ai-usage-card` em `resources/views/vendor/pulse/dashboard.blade.php` (inalterada).
- Demais classes `app/` seguem convenção; único achado conhecido no build era este card Pulse.

## MySQL — advisories ELSA / FIPS (sem exceção genérica)

**Contexto VPS:** 23 ocorrências Grype com `fixed_in` apontando RPMs Oracle **FIPS** (`10:3.5.x-_fips`) enquanto a imagem usa OpenSSL **não-FIPS** `1:3.5.10-1.0.1.el9_9` após `microdnf update`.

| Pacote | Advisory tipo | Avaliação fase 2 |
|--------|---------------|------------------|
| `openssl` / `openssl-libs` | ELSA-2026-50075 (12 CVE) | Scanner cruza feed FIPS; **não** instalar variantes `_fips` sem requisito regulatório |
| `gnutls` | ELSA correlatos | MySQL não termina TLS público; Traefik na borda |
| `libgcrypt` | ELSA correlatos | Validar versão RPM pós-`microdnf update` vs advisory |
| `gosu` / Go stdlib | GO-2026-* | **Corrigido** fase 1 (rebuild) |

**Comparativo motores:** na fase 1, Trivy local reportou **0** Critical/High na imagem endurecida enquanto Coolify/Grype listava ELSA cruzados. Repetir na VPS:

```bash
grype nexshape-production-mysql:<tag> -o json | jq '.matches | length'
trivy image --severity HIGH,CRITICAL nexshape-production-mysql:<tag>
```

**Decisão:** cada CVE MySQL residual exige ficha individual (versão RPM, advisory, digest) antes de aprovação como falso positivo. Nenhuma exceção genérica nesta fase.

## Redis

Imagem aprovada mantida. Reexecutar Grype apenas se `REDIS_DIGEST` ou `apk upgrade` mudar.

## Coolify — scanner integrado

Sintoma distinto de bloqueio por CVE: motor falha antes do relatório. Hipóteses prioritárias (fase 2):

1. **Timeout/memória** ao escanear imagem PHP grande (vendor + assets) × 4 serviços.
2. **Docker 29 / image store** — imagem `linux/amd64` vs manifest list / attestations do BuildKit; CLI manual usa tag local, job Coolify pode referenciar digest ausente.
3. **Build paralelo** — serviço `web` depende do estágio `vendor` do mesmo Dockerfile; scan inicia antes de todas as tags `NEXSHAPE_IMAGE_TAG` existirem.
4. **SBOM size** — Syft 1.55.0 + limite interno Coolify 4.7.13.

**Mitigações operacionais (sem afrouxar Strict):** publicar tags imutáveis via GHCR (`docker-production.yml`), `NEXSHAPE_PULL_POLICY=always`, redeploy após confirmar `docker images | grep nexshape-production` com **quatro** tags iguais. Detalhes: [COOLIFY_SCAN_TROUBLESHOOTING.md](./COOLIFY_SCAN_TROUBLESHOOTING.md).

## Testes e evidências (local)

| Teste | Resultado |
|-------|-----------|
| `php artisan test` | **114 passed** (347 assertions) |
| `composer audit --no-dev` | **0** advisories |
| `composer install --no-dev` | OK |
| Build `nginx-runtime` / `php-runtime` | OK (`nexshape-web:phase2-test`, `nexshape-php:phase2-test`) |
| Web: sem binário `curl` | OK |
| Grype/Trivy na VPS | **Pendente** (obrigatório para aceite Strict) |

Checklist E2E em produção (auth, RBAC, MP, backup, filas, etc.) permanece em [PRODUCAO_BACKUP_E_LIBERACAO.md](./PRODUCAO_BACKUP_E_LIBERACAO.md) — **não executado nesta entrega** na VPS (restrições de deploy/migrations).

## Riscos residuais

| Item | Nota |
|------|------|
| MySQL Grype High/Medium (ELSA/FIPS) | Revalidação VPS + ficha por CVE |
| Coolify scan job | Pode bloquear deploy mesmo com imagens limpas no CLI |
| PHP trixie | Primeira migração de suite Debian; monitorar CVE Debian security |
| Laravel 12 | Major version — homologação funcional completa na VPS antes de tráfego |
| `endroid/qr-code` pin `5.0` | Warning composer validate apenas |

## Rollback

1. Reverter Coolify para imagens/tags do commit `c197221` (PHP bookworm, Laravel 11 lock anterior).
2. **Não** executar `docker compose down -v` nem `volume prune`.
3. `RUN_MIGRATIONS=false` — rollback de código não exige migrate:rollback automático na VPS.
4. Restaurar branch git anterior e rebuild das quatro imagens.

## Checklist de liberação para produção

- [ ] Rebuild quatro imagens na VPS com esta branch
- [ ] Grype/Trivy Critical+High = 0 ou exceções documentadas e aprovadas **individualmente**
- [ ] Coolify Strict: scanner conclui (não `scan could not run`)
- [ ] Smoke HTTP `/up`, login, webhook MP em homologação
- [ ] Backup lógico Spatie testado pós-deploy
- [ ] Aceite explícito do operador em [PRODUCAO_BACKUP_E_LIBERACAO.md](./PRODUCAO_BACKUP_E_LIBERACAO.md)

**Status:** existem bloqueadores de validação na VPS (scanner integrado, re-scan MySQL, E2E produção). **Não** declarar NexShape pronto para produção até concluir itens acima.

## Separação de ambientes

| Ambiente | O que foi validado nesta fase |
|----------|-------------------------------|
| Local (Windows + Docker Desktop) | Testes PHPUnit, builds, composer audit |
| CI (GitHub Actions) | Disparará em push/PR com novos digests |
| Homologação VPS | Pendente operador |
| Produção | Pendente — sem deploy automático |