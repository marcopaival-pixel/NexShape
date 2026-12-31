# Plano executável — homologação funcional staging 1 (C1–C15)

**Prioridade:** imediata (paralelo ao aguardo upstream SQLite Alpine).  
**Imagem PHP (homologada — exclusiva staging 1 isolado):** `nexshape-production-php:alpine-90b43eb` — commit empacotado `90b43eb1a448c98897c519cf1cf41464129de0c2`, ID `sha256:9fc53a47db63099e8185c0c3882ed8f7ede624d41af4d3098f9aa066d8c7a7b3` (build/validação VPS **2026-12-29**, `linux/amd64`, 742669126 bytes). **Não** autorizada em produção Coolify Strict.  
**Rollback staging (allowlist):** tags históricas na `validate-compose-config.py` — **não** recuperam PHP-FPM se a tag tiver exit 78 (`alpine-d88f7bb`, `alpine-64390bf`). Usar compose com projeto `nexshape-staging-1` e `docker/.env.staging`; ver [PHP_FPM_EXIT_78.md](./PHP_FPM_EXIT_78.md).  
**Imagens de referência (main pós-#28):** PHP `alpine-fc9d812`, Web `fc9d812` (código `fc9d8122c164809c917643e04b6d0360e6171427` — allowlist em `validate-compose-config.py`). Histórico: `alpine-4b72297` / `web:4b72297`, `alpine-0bfc4c0`, rollback `alpine-90b43eb`, Web rollback `7218ea4`. MySQL/Redis `c197221`, `NEXSHAPE_PULL_POLICY=never`.  
**Vulnerabilidades residuais (VPS, mesma ordem da imagem anterior):** Grype **0** Critical, **2** High (`sqlite-libs` FTS5 — ver [PHP_ALPINE_VALIDATION.md](./PHP_ALPINE_VALIDATION.md) §B.1), **15** Medium; Trivy **0** High/Critical (exit 0). Não classificadas como falso positivo — aceitas só para homologação isolada até upstream Alpine/SQLite.  
**Rede:** aplicar override `docker/compose.staging.network-internal.yaml` (`internal: true` na config efetiva).  
**Segurança:** reprovações de política documentadas em [SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md) — **NO-GO produção** inalterado.  
**Compose produção:** **não** modificado — usar somente `docker/compose.staging.yaml`.

---

## 1. Isolamento obrigatório

| Recurso | Implementação staging 1 |
|---------|-------------------------|
| Projeto Compose | `nexshape-staging-1` (`docker compose -p nexshape-staging-1`) |
| Rede | `nexshape-staging-1-net` (`docker/compose.staging.yaml`) |
| Volumes | Nomes fixos `nexshape-staging-1-*` — **sem** volumes prod |
| MySQL | DB `nexshape_staging`, usuário dedicado |
| Redis | Instância + senha exclusivas |
| `APP_KEY` | Gerada só para staging — **nunca** copiar produção |
| HTTP | `127.0.0.1:18081` (túnel SSH) — **sem** bind público |
| Reverb | Servidor interno `reverb:8080`; browser `127.0.0.1:18082` (túnel SSH) |
| Pagamentos | Sandbox MP/Asaas ou tokens vazios |
| SSO / Finance Hub | Desabilitado ou credenciais homolog |
| IA / WhatsApp / Omni | Desligados ou keys de teste |
| Mail | `MAIL_MAILER=log` recomendado |
| Env file | Somente `docker/.env.staging` (mode `600`, gitignored) |
| Nginx | **Sem** `env_file` — não recebe credenciais Laravel |

**Proibido:** deploy Coolify prod, `migrate` em BD prod, prune global, alterar `compose.production.yaml`, backups prod, `APP_KEY` prod, `docker system prune` no rollback.

**Guards:** `docker/staging/staging-ops.sh` / `staging-guards.sh` rejeitam `CHANGE_ME`, `APP_KEY` inválida (Base64 → 32 bytes), `DB_DATABASE` ≠ `nexshape_staging`, variáveis críticas exportadas no shell, SSO/Finance Hub ativos, bypass de mock (`NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD` sem `ALLOW`), e config Compose fora da allowlist estrutural (projeto, imagens, volumes, rede, portas `127.0.0.1`, sem socket/bind de produção).

**Inicialização administrativa (PR #31):** os entrypoints (`staging-ops.sh`, `staging-rollback-homolog-https.sh`, `test-scheduler-stability.sh`) chamam `staging_admin_entry_init` em `staging-guards.sh`, que tira um *snapshot* das variáveis de proteção **antes** de qualquer export interno. O projeto Compose usa `STAGING_COMPOSE_PROJECT_NAME` (fixo `nexshape-staging-1`); **não** exporte `NEXSHAPE_STAGING_PROJECT` no shell da VPS — `unset NEXSHAPE_STAGING_PROJECT` e `unset COMPOSE_PROFILES` antes de `validate-config`. A montagem do comando Compose centraliza-se em `staging-compose-lib.sh` (`staging_admin_build_compose_cmd`).

---

## 2. Artefatos no repositório

| Arquivo | Função |
|---------|--------|
| `docker/compose.staging.yaml` | Stack completa (web, php, queue, scheduler, reverb, mysql, redis) |
| `docker/compose.staging.network-internal.yaml` | Override VPS — rede `nexshape-staging-1-net` com `internal: true` |
| `docker/compose.staging.ingress.yaml` | Override VPS — rede `nexshape-staging-1-ingress` (Traefik ↔ web/reverb) |
| `docker/traefik/nexshape-staging.yaml.template` | Dynamic Traefik homolog HTTPS (instalação manual na VPS) |
| `docs/security/STAGING_HTTPS_TRAEFIK.md` | HTTPS compartilhado, riscos e procedimento de implantação |
| `docker/env.staging.example` | Modelo de variáveis — base para `generate-env --write` |
| `docker/staging/validate-compose-config.py` | Validação estrutural do `docker compose config --format json` |
| `docker/staging/fixtures/compose-effective-valid.json` | Fixture de config efetiva (testes / referência) |
| `docker/staging/staging-ops.sh` | `init` / `validate` / `validate-config` / `generate-env` / `rollback` |
| `docker/staging/staging-guards.sh` | Isolamento e validação de credenciais (sourced) |
| `docker/staging/test-staging-ops.sh` | Testes locais dos guards |
| `docs/security/PHP_ALPINE_VALIDATION.md` | Matriz C1–C15 e registro de evidências |
| `scripts/homolog-status.csv` | (opcional) rastreio percentual legado |

---

## 3. Credenciais exclusivas (geração segura)

Na VPS (raiz do monorepo):

```bash
# Opção A — imprimir valores para colar manualmente
bash docker/staging/staging-ops.sh generate-env

# Opção B — criar docker/.env.staging a partir do example (somente se ainda não existir; umask 077 + mode 600)
bash docker/staging/staging-ops.sh generate-env --write   # falha se o ficheiro já existir
```

Completar no editor: tags de imagem (já no example), `REVERB_APP_KEY` alinhada ao bundle Vite da imagem `nexshape-production-web:4b72297`:

```bash
docker run --rm nexshape-production-web:4b72297 \
  sh -c 'grep -rho "staging-reverb-key-change-me" public/build/assets/*.js 2>/dev/null | head -1'
```

Gerar `APP_KEY` se necessário:

```bash
# Compose completo: ver docker/staging/staging-compose-lib.sh (3 overlays obrigatórios)
docker compose -p nexshape-staging-1 \
  -f docker/compose.staging.yaml \
  -f docker/compose.staging.network-internal.yaml \
  -f docker/compose.staging.resource-limits.yaml \
  --env-file docker/.env.staging \
  run --rm --no-deps php php artisan key:generate --show
```

---

## 4. Inicialização (VPS)

**Ordem:** validação de config → MySQL + Redis → migrate único → seed (se `users` vazio) → PHP, Nginx, fila, scheduler, Reverb.

```bash
cd /caminho/para/NexShape
chmod +x docker/staging/staging-ops.sh

# Guards (sem subir serviços)
bash docker/staging/staging-ops.sh validate-config

# Init completo
bash docker/staging/staging-ops.sh init

# Smoke com PASS/FAIL e exit code real
export NEXSHAPE_STAGING_EVIDENCE=/root/nexshape-security/staging-homolog-$(date +%Y%m%d)
bash docker/staging/staging-ops.sh validate
```

**Reexecução segura:** segundo `init` reaplica migrations idempotentes e **pula** `db:seed` se já existirem usuários.

**DatabaseSeeder:** encadeia `HomologCatalogSeeder` (RBAC, planos idempotentes, governança IA, master com `MASTER_USER_PASSWORD`, homolog **pendente**) + treinos demo; exige `MASTER_USER_PASSWORD` e `QA_SEED_USER_PASSWORD` no `docker/.env.staging`. Seeders de QA (`TenantSecurityTestSeeder`, `StudentProfileTestSeeder`, `TestEnvironmentSeeder`) são **opcionais** e bloqueados em produção.

---

## 5. Túneis SSH (estação de trabalho)

```bash
# HTTP (18081) + Reverb WebSocket (18082)
ssh -N -L 18081:127.0.0.1:18081 -L 18082:127.0.0.1:18082 user@vps
```

Verificação:

```bash
curl -sS http://127.0.0.1:18081/up
# Reverb (C10): cliente WS em 127.0.0.1:18082 com REVERB_APP_KEY do .env.staging
```

---

## 6. Matriz C1–C15 (preservada)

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
| C9 | Filas / schedule | `queue:work` processa job; `schedule:work` único (contagem `/proc`); `schedule:list` **sem** `pulse:work`; overlays rede+limites; reciclagem `queue` com evidência ou `not_observed`; homologação **só** com `test-scheduler-stability.sh` **≥60 min** e `homologation_complete_equivalent=true` (modalidades 5/30 min para smoke, não substituem 60 min) | `samples.tsv`, `summary.json`, `report.txt`, `docker-events.jsonl`, `restart-analysis.json` |
| C10 | Reverb | WS `127.0.0.1:18082` | Cliente conecta |
| C11 | HTTPS / cURL | TLS para API externa | Sem erro SSL |
| C12 | Redis | cache/fila/sessão | `redis-cli` keys |
| C13 | Backup / restore | `backup:run` + restore **só** DB staging | Dump UTF-8 |
| C14 | Locale | pt-BR, `America/Sao_Paulo` | `artisan about` + UI |
| C15 | Testes auto | `php artisan test` no **CI** (sqlite memory) | JUnit / exit 0 no workflow |

**C15:** não exigir ausência de SQLite na imagem FPM — PHPUnit usa engine CI, não elimina CVE de pacote.

**Ordem sugerida:** C1→C14 na VPS; C15 no GitHub Actions; revisar GO/NO-GO em [PRODUCTION_RELEASE_DECISION.md](./PRODUCTION_RELEASE_DECISION.md).

---

## 7. Validações infraestrutura (automáticas)

`staging-ops.sh validate` verifica:

| Verificação | Método |
|-------------|--------|
| Laravel | `php artisan about` |
| HTTP /up | `wget` no container **web** (sem `\|\| true`) |
| MySQL | `SELECT 1` com usuário da aplicação |
| Redis | `redis-cli -a … ping` |
| OPcache | `php-fpm -i` → `opcache.enable=1` (não CLI) |
| PHP-FPM | `php-fpm -t` |

Relatório em `NEXSHAPE_STAGING_EVIDENCE/infra-smoke.txt` — **sem** senhas ou tokens em claro.

Healthchecks Compose usam `wget` (nginx Alpine), `mysqladmin ping`, `redis-cli` AUTH e heartbeats artisan — compatíveis com as imagens já na VPS.

---

## 8. Rollback (somente staging)

```bash
# Padrão: para containers, preserva volumes
bash docker/staging/staging-ops.sh rollback

# Destruir volumes staging-1 (dados sintéticos) — exige confirmação interativa do nome do projeto
NEXSHAPE_STAGING_DESTROY_VOLUMES=1 bash docker/staging/staging-ops.sh rollback
# Digitar: nexshape-staging-1
```

Não remove imagens Docker, não executa `prune`, não toca volumes de produção.

---

## 9. Testes locais (desenvolvimento)

```bash
bash docker/staging/test-staging-ops.sh
```

---

## 10. Critério de saída

- [ ] C1–C14 executados com evidências em `/root/nexshape-security/staging-homolog-<data>/`.
- [ ] C15 verde no CI.
- [ ] `test-staging-ops.sh` verde após alterações em guards.
- [ ] Nenhum incidente em credenciais/volumes prod.
- [ ] Decisão produção permanece **NO-GO** até `vulnerability_policy_failures=0` ou exceções formais ([PRODUCTION_RELEASE_DECISION.md](./PRODUCTION_RELEASE_DECISION.md)).

**Promoção Alpine → produção:** proposta de tag **somente** após checklist acima + política de segurança — **sem** editar `compose.production.yaml` até aprovação explícita.