# Gate de dependências — antes da liberação pública

**Escopo:** riscos **fora** do bloqueio Coolify MySQL (118 CVEs), mas relevantes para exposição HTTP da aplicação.  
**Última varredura local:** 2026-12-28 (estação de desenvolvimento). **Não** equivale a auditoria de produção na VPS.

## Composer (`backend/`)

Comando: `composer audit --format=json`

| Severidade | Contagem |
|------------|----------|
| Critical | 4 |
| High | 42 |
| Medium | 110 |
| Low | 34 |

Pacotes com critical/high (amostra): `laravel/framework` (incl. critical), `guzzlehttp/guzzle`, `league/commonmark`, `egulias/email-validator`, `laravel/reverb`, `laravel/serializable-closure`.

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

## Redis (`redis:7-alpine` — Trivy CRITICAL+HIGH)

**10** achados com fix disponível no Alpine (busybox, openssl/musl, zlib). Não apareceram no export Coolify do deploy bloqueado.

```bash
# Na estação com Docker (ou VPS)
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:latest image --severity HIGH,CRITICAL redis:7-alpine
```

**Ações futuras:** testar `redis:7-alpine` digest mais recente ou pin após scan; redeploy **sem** `-v` no volume Redis.

## Decisão de liberação

| Camada | Bloqueia deploy MySQL endurecido? | Bloqueia tráfego público amplo? |
|--------|-----------------------------------|----------------------------------|
| MySQL imagem | Sim (scanner Strict) | — |
| Composer/npm app | Não (no incidente atual) | Revisar critical em `laravel/framework` |
| Redis imagem | Não (no incidente atual) | Ciclo seguinte |

Registar aceite explícito na checklist em [PRODUCAO_BACKUP_E_LIBERACAO.md](./PRODUCAO_BACKUP_E_LIBERACAO.md).