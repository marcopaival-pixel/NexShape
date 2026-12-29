# Gate de dependências — antes da liberação pública

**Escopo:** riscos **fora** do bloqueio Coolify MySQL (118 CVEs), mas relevantes para exposição HTTP da aplicação.  
**Última varredura local:** 2026-12-29 (estação de desenvolvimento). **Não** equivale a auditoria de produção na VPS.

## Composer (`backend/`)

Comando: `composer audit --format=json`

| Ciclo | Advisories | Pacotes afetados |
|-------|------------|------------------|
| Antes (11.51.0) | 190 | 30 |
| Após update 11.57.2 | 44 | 6 |
| **Fase 2 — Laravel 12.78 + openai 0.22** | **0** | **0** (`composer audit --no-dev`, local 2026-12-29) |

Pacotes ainda com critical/high (amostra): `laravel/framework` (DoS sem backport 11.x), `laravel/reverb` (&lt;1.14 — requer Laravel 12), transitivos dev-only `symfony/yaml` (fora do `--no-dev`).

Detalhes: [PHP_WEB_REMEDIATION.md](./PHP_WEB_REMEDIATION.md).

**Runtime produção:** imagem `php-runtime` usa `composer install --no-dev`. Pacotes **only-dev** do audit podem não estar no container; **framework e dependências de produção** permanecem.

**Ações recomendadas (backlog ou pré-go-live):**

```bash
cd backend
composer audit --format=plain | less
composer outdated --direct
# Atualizar com testes: composer update <pacote> --with-all-dependencies
```

## npm (`backend/` — build Vite)

Comando: `npm audit`

| Severidade | Pacotes notáveis |
|------------|------------------|
| Critical | `concurrently`, `shell-quote` (tooling dev), `vite` |
| High | `axios`, `browserslist`, `follow-redirects`, `nanoid`, `source-map-js` |

**Runtime produção:** `node_modules` **removido** após `npm run build` no Dockerfile; superfície em produção = assets estáticos compilados + PHP.

**Ações:** `npm audit fix` em branch separada + CI verde; validar build Vite.

## Redis (`nexshape-production-redis` — corrigido 2026-12-29)

**Implementado:** `docker/production/redis/Dockerfile` + build no compose. Ver [REDIS_REMEDIATION.md](./REDIS_REMEDIATION.md).

Scan local (Trivy HIGH/CRITICAL, Grype `--fail-on high`): **0** bloqueadores na imagem endurecida.

Redeploy **sem** `-v` no volume `nexshape-redis`.

## Decisão de liberação

| Camada | Bloqueia deploy MySQL endurecido? | Bloqueia tráfego público amplo? |
|--------|-----------------------------------|----------------------------------|
| MySQL imagem | Sim (scanner Strict) | — |
| Composer/npm app | Não (no incidente atual) | Revisar critical em `laravel/framework` |
| Redis imagem | Sim (scanner Strict, ciclo bd43a896+) | — |

Registar aceite explícito na checklist em [PRODUCAO_BACKUP_E_LIBERACAO.md](./PRODUCAO_BACKUP_E_LIBERACAO.md).