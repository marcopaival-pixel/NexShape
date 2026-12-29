# Plano de homologação funcional isolada (staging)

**Objetivo:** validar a stack NexShape (incluindo imagem PHP Alpine POC) **sem** impactar produção Coolify, credenciais definitivas, volumes prod ou migrations prod.

**Pré-requisito de segurança:** scanner integrado sem falhas **operacionais** (`operational_failure_events=0`); reprovações de política documentadas em [SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md).

---

## 1. Isolamento obrigatório

| Recurso | Regra |
|---------|--------|
| Banco MySQL | Instância ou database **dedicado** (`nexshape_staging_*`); usuário/senha só staging |
| Redis | DB index ou instância exclusiva |
| Volumes | Prefixo `staging_` ou host path separado — **nunca** montar volumes prod |
| `.env` | Cópia a partir de `.env.example`; **não** copiar `APP_KEY` nem tokens prod |
| Domínio | Hostname staging (subdomínio) distinto |
| Pagamentos | **Sandbox** Mercado Pago e Asaas apenas |
| Finance Hub / SSO | URLs e client IDs de homologação |

Não executar: deploy no Coolify prod, `migrate` no banco prod, `docker system prune`, alteração do Compose prod versionado.

---

## 2. Stack sugerida (compose de teste)

1. Reutilizar imagens **já aprovadas** para Nginx, Redis, MySQL (tags de build CI/VPS).
2. Substituir **somente** o serviço `php` / `php-fpm` pela imagem `nexshape-production-php:alpine-poc` (ou `alpine-poc-nosqlite` após scan).
3. UID/GID: alinhar `www-data` (82:82 Alpine) com ownership dos volumes — ver [PHP_DEBIAN_VS_ALPINE.md](./PHP_DEBIAN_VS_ALPINE.md) §1.1.

```bash
# Exemplo: variáveis (ajustar paths na VPS)
export NEXSHAPE_STAGING_TAG=alpine-poc
export NEXSHAPE_PHP_IMAGE=nexshape-production-php:${NEXSHAPE_STAGING_TAG}
# Usar compose.local ou overlay staging existente — não docker-compose.prod.yml
```

---

## 3. Matriz de testes (mapeamento C1–C15)

| ID | Área | Passos mínimos | Evidência |
|----|------|----------------|-----------|
| C1 | Login / RBAC | Admin + usuário limitado; negar rota sem permissão | Screenshot/log 403 |
| C2 | Multiempresa | Trocar tenant; dados não vazam entre tenants | Query em duas empresas |
| C3 | API mobile | Token OAuth/Personal; rotas críticas | `curl`/Postman + log 200 |
| C4 | Mercado Pago / Asaas | Webhook sandbox + cobrança teste | Log webhook + status pago |
| C5 | Finance Hub / SSO | Fluxo OAuth/SAML homolog | Redirect + sessão |
| C6 | IA | Chamada configurada (créditos) | Resposta API + audit |
| C7 | Upload / GD / EXIF | Imagem JPEG/PNG + thumbnail | Arquivo em `storage/app` |
| C8 | PDF | Gerar documento com fontes | PDF abre sem erro |
| C9 | Filas / scheduler | `queue:work` + job; `schedule:run` | Horizon/log job OK |
| C10 | Reverb | `reverb:start` + heartbeat WS | Cliente conecta |
| C11 | HTTPS / cURL | Chamada TLS API externa | Sem erro SSL |
| C12 | Redis | Cache, fila, sessão | `redis-cli` keys / flush test |
| C13 | Backup / restore | `backup:run` + restore em DB staging | Dump + restore acentuação UTF-8 |
| C14 | Locale | pt-BR, timezone America/Sao_Paulo | UI + `artisan about` |
| C15 | Testes auto | `php artisan test` no **runner CI** (sqlite); opcional contra MySQL staging | JUnit / exit 0 |

---

## 4. Verificações infraestrutura

| Verificação | Comando / critério |
|-------------|-------------------|
| OPcache ativo no FPM | `php -i` via `docker exec` ou status page; `opcache.enable=1` |
| Permissões storage | `storage/framework/*`, `bootstrap/cache` graváveis por `www-data` |
| PHP-FPM + Nginx | `fastcgi_pass` responde; `/up` 200 |
| MySQL 8.4 auth | `caching_sha2_password` com user app staging |
| Backup nativo | `mysqldump` do container PHP para DB staging |

---

## 5. Ordem de execução recomendada

1. Provisionar DB + Redis + volumes staging.
2. Subir stack com PHP Alpine; rodar migrations **no DB staging** (`php artisan migrate --force`).
3. Seed mínimo (tenant teste) se necessário.
4. Executar C1→C14 manualmente; registrar em checklist (issue ou `homolog-status.csv`).
5. C15 no pipeline CI (não bloquear por sqlite na imagem prod se `NEXSHAPE_ALPINE_SQLITE=0`).
6. Se **todos** C1–C14 OK e política de segurança aceita (0 High ou exceção assinada): proposta de tag promocional — **ainda** sem alterar Compose prod até aprovação explícita.

---

## 6. Critério de saída

- Checklist C1–C14 **100% executado** com evidências arquivadas em `/root/nexshape-security/staging-homolog-<data>/`.
- Nenhum incidente em dados prod.
- Decisão registrada em [PRODUCTION_RELEASE_DECISION.md](./PRODUCTION_RELEASE_DECISION.md) (revisão GO/NO-GO).