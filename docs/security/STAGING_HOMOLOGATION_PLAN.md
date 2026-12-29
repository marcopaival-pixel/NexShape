# Plano executável — homologação funcional staging 1 (C1–C15)

**Prioridade:** imediata (paralelo ao aguardo upstream SQLite Alpine).  
**Imagem PHP:** `nexshape-production-php:alpine-poc` — **já validada na VPS** (build, extensões, `composer audit`, Trivy 0 H/C).  
**Segurança:** reprovações de política documentadas em [SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md) — **NO-GO produção** inalterado.  
**Compose produção:** **não** modificado — usar somente `docker/compose.staging.yaml`.

---

## 1. Isolamento obrigatório

| Recurso | Implementação staging 1 |
|---------|-------------------------|
| Rede | `nexshape-staging-1-net` (`docker/compose.staging.yaml`) |
| Volumes | Nomes fixos `nexshape-staging-1-*` — **sem** volumes prod |
| MySQL | DB `nexshape_staging`, usuário dedicado |
| Redis | Instância + senha exclusivas |
| `APP_KEY` | Gerada só para staging — **nunca** copiar produção |
| HTTP | `127.0.0.1:18081` (túnel SSH) — **sem** exposição pública |
| Pagamentos | Sandbox MP/Asaas ou tokens vazios |
| SSO / Finance Hub | Desabilitado ou credenciais homolog |
| IA / WhatsApp / Omni | Desligados ou keys de teste |
| Mail | `MAIL_MAILER=log` recomendado |

**Proibido:** deploy Coolify prod, `migrate` em BD prod, prune global, alterar `compose.production.yaml`, backups prod, `APP_KEY` prod.

---

## 2. Artefatos no repositório

| Arquivo | Função |
|---------|--------|
| `docker/compose.staging.yaml` | Stack completa (web, php, queue, scheduler, reverb, mysql, redis) |
| `docker/env.staging.example` | Modelo de variáveis — copiar para `docker/.env.staging` |
| `docker/staging/staging-ops.sh` | `init` / `validate` / `rollback` / `status` / `logs` |
| `docs/security/PHP_ALPINE_VALIDATION.md` | Matriz C1–C15 e registro de evidências |
| `scripts/homolog-status.csv` | (opcional) rastreio percentual legado |

---

## 3. Inicialização (VPS)

Executar na **raiz do monorepo**. Ajustar tags de imagem para as existentes na VPS (Nginx/Redis/MySQL das builds já aprovadas).

```bash
# 1) Variáveis
cp docker/env.staging.example docker/.env.staging
$EDITOR docker/.env.staging
# - Senhas DB/Redis/backup (exclusivas)
# - NEXSHAPE_PHP_IMAGE=nexshape-production-php:alpine-poc
# - NEXSHAPE_WEB_IMAGE / MYSQL / REDIS com tags reais

# 2) APP_KEY exclusiva
docker compose -f docker/compose.staging.yaml --env-file docker/.env.staging \
  run --rm --no-deps php php artisan key:generate --show
# colar em APP_KEY= no .env.staging

# 3) Subir stack + migrations + seed sintético
chmod +x docker/staging/staging-ops.sh
export NEXSHAPE_STAGING_ENV_FILE=docker/.env.staging
bash docker/staging/staging-ops.sh init

# 4) Smoke infra (grava em /root/nexshape-security/staging-homolog-YYYYMMDD/)
export NEXSHAPE_STAGING_EVIDENCE=/root/nexshape-security/staging-homolog-$(date +%Y%m%d)
bash docker/staging/staging-ops.sh validate
```

Acesso local na VPS:

```bash
# Na estação de trabalho
ssh -L 18081:127.0.0.1:18081 user@vps
curl -sS http://127.0.0.1:18081/up
```

UID/GID storage (Alpine `www-data` 82:82): se permissão negada em `storage/`, `chown -R 82:82` nos volumes staging apenas — ver [PHP_DEBIAN_VS_ALPINE.md](./PHP_DEBIAN_VS_ALPINE.md) §1.1.

---

## 4. Matriz C1–C15 (preservada)

Registrar cada teste em `NEXSHAPE_STAGING_EVIDENCE` (screenshot, log, comando + saída). Atualizar colunas em [PHP_ALPINE_VALIDATION.md](./PHP_ALPINE_VALIDATION.md).

| ID | Área | Passos mínimos | Evidência obrigatória |
|----|------|----------------|------------------------|
| C1 | Login / RBAC | Admin + usuário limitado; rota proibida → 403 | Log HTTP + usuário |
| C2 | Multiempresa | Dois tenants; sem vazamento | Query IDs cruzados |
| C3 | API mobile | Token Sanctum; rotas críticas | `curl` + status |
| C4 | MP / Asaas | Webhook **sandbox** | Payload + status pago |
| C5 | Finance Hub / SSO | Fluxo homolog ou skip documentado | Redirect / N/A assinado |
| C6 | IA | Chamada com crédito teste ou mock | Log audit |
| C7 | Upload GD/EXIF | JPEG/PNG + thumb | Path `storage/app` |
| C8 | PDF | Documento com fontes | PDF válido |
| C9 | Filas / schedule | Job + `schedule:run` | Log worker |
| C10 | Reverb | WS `127.0.0.1:18082` | Cliente conecta |
| C11 | HTTPS / cURL | TLS para API externa | Sem erro SSL |
| C12 | Redis | cache/fila/sessão | `redis-cli` keys |
| C13 | Backup / restore | `backup:run` + restore **só** DB staging | Dump UTF-8 |
| C14 | Locale | pt-BR, `America/Sao_Paulo` | `artisan about` + UI |
| C15 | Testes auto | `php artisan test` no **CI** (sqlite memory) | JUnit / exit 0 no workflow |

**C15:** não exigir ausência de SQLite na imagem FPM — PHPUnit usa engine CI, não elimina CVE de pacote.

**Ordem sugerida:** C1→C14 na VPS; C15 no GitHub Actions; revisar GO/NO-GO em [PRODUCTION_RELEASE_DECISION.md](./PRODUCTION_RELEASE_DECISION.md).

---

## 5. Validações infraestrutura (pós-init)

| Verificação | Comando |
|-------------|---------|
| OPcache FPM | `docker compose ... exec php php -i \| grep opcache.enable` |
| PHP-FPM | `docker compose ... exec php php-fpm -t` |
| Laravel | `docker compose ... exec php php artisan about` |
| MySQL charset | `SHOW VARIABLES LIKE 'character_set%';` |
| Cliente SQL no PHP | `docker compose ... exec php mysqldump --version` |
| Imagem Alpine | `docker compose ... exec php php -v` → 8.3.x musl |

---

## 6. Rollback (somente staging)

```bash
bash docker/staging/staging-ops.sh rollback
# confirmar remoção de volumes staging-1 (dados sintéticos)
```

Não remove imagens Docker nem volumes de produção.

---

## 7. Critério de saída

- [ ] C1–C14 executados com evidências em `/root/nexshape-security/staging-homolog-<data>/`.
- [ ] C15 verde no CI.
- [ ] Nenhum incidente em credenciais/volumes prod.
- [ ] Decisão produção permanece **NO-GO** até `vulnerability_policy_failures=0` ou exceções formais ([PRODUCTION_RELEASE_DECISION.md](./PRODUCTION_RELEASE_DECISION.md)).

**Promoção Alpine → produção:** proposta de tag **somente** após checklist acima + política de segurança — **sem** editar `compose.production.yaml` até aprovação explícita.