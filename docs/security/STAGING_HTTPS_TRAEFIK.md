# Homologação compartilhada — HTTPS, Traefik e isolamento

**Domínio:** `homolog-nexshape.paivatech.com.br`  
**Estado:** aprovado — PR com testes CI; **VPS só após merge e build manual**.  
**Produção / APP_KEY / migrations / volumes:** intocados pelos procedimentos abaixo.

---

## 1. Arquitetura proposta

```mermaid
flowchart TB
    Internet([Internet])
    Traefik[Traefik Coolify<br/>coolify + ingress]
    Auth[BasicAuth htpasswd]
    NetIn[nexshape-staging-1-ingress<br/>internal bridge]
    NetApp[nexshape-staging-1-net<br/>internal bridge]
    Web[Nginx web :80]
    Rev[Reverb :8080]
    Php[PHP-FPM]
    Data[(MySQL / Redis)]

    Internet -->|443 TLS letsencrypt| Traefik
    Internet -->|80 redirect| Traefik
    Traefik --> Auth
    Auth --> NetIn
    NetIn --> Web
    NetIn --> Rev
    Web --> NetApp
    Rev --> NetApp
    Php --> NetApp
    Data --> NetApp
    Web --> Php
```

| Camada | Função |
|--------|--------|
| **Traefik** (rede `coolify`) | Termina TLS, redirect HTTP→HTTPS, BasicAuth, rate limit, cabeçalhos |
| **`nexshape-staging-1-ingress`** | Ponte **somente** Traefik ↔ `web` / `reverb`; aliases DNS fixos |
| **`nexshape-staging-1-net`** | Stack aplicacional isolada (`internal: true`); sem egress para Internet |
| **Portas `127.0.0.1:18081/18082`** | Mantidas para túnel SSH (smoke e API mobile alternativa) |

### Roteamento Traefik (prioridades)

| Router | Entry | Prioridade | Destino |
|--------|-------|------------|---------|
| `nexshape-staging-reverb-wss` | `https` | 200 | `PathPrefix(/app/)` ou `Path(/app)` → Reverb :8080 (**sem** `/apps`) |
| `nexshape-staging-https` | `https` | 100 | Nginx :80 |
| `nexshape-staging-http` | `http` | 50 | Redirect permanente para HTTPS |

Todos os routers HTTPS incluem **BasicAuth** (`usersFile` + `removeHeader: true`). O ficheiro htpasswd **não** entra no Git.

---

## 2. Riscos identificados

| Risco | Impacto | Mitigação proposta |
|-------|---------|-------------------|
| **BasicAuth vs `Authorization: Bearer` (API mobile)** | Traefik usa o cabeçalho `Authorization` para Basic; Sanctum mobile usa Bearer — **não coexistem** num mesmo pedido | Manter testes mobile via **túnel SSH** (`127.0.0.1:18081`) ou endpoint interno não publicado; documentar em C3 |
| **Laravel sem proxies confiáveis** | `APP_URL` HTTPS mas `$request->secure()` falso → cookies, URLs mixtas | `TRUSTED_PROXIES` restrito à rede/subnet do Traefik + `config:cache` após alterar `.env` |
| **Bundle Vite desalinhado** | `VITE_REVERB_*` compilados na imagem `web` com `127.0.0.1` | Rebuild `nexshape-production-web` com `VITE_REVERB_HOST` = domínio homolog **ou** variáveis injetadas no build CI com o mesmo SHA |
| **WebSocket + BasicAuth** | Cliente WS precisa da mesma sessão Basic do browser | Acesso web primeiro com credenciais; Echo no mesmo origin HTTPS |
| **Certificado Let's Encrypt** | Falha DNS/firewall bloqueia TLS | Validar DNS antes de `install`; não publicar até `validate-installed` |
| **Rede ingress mal ligada** | 502 ou exposição lateral | Scripts `prepare-network` + `connect-proxy`; validação Compose (só web/reverb na ingress) |
| **Bypass de auth** | Router órfão no dynamic/ | `validate-traefik-dynamic.py` + revisão manual; não editar `default_redirect_503.yaml` |
| **Vulnerabilidades Alpine/SQLite** | Evidências C1–C15 | **Não** mascarar; matriz em `PHP_ALPINE_VALIDATION.md` preservada |

---

## 3. Artefatos no repositório

| Arquivo | Função |
|---------|--------|
| `docker/compose.staging.ingress.yaml` | Rede externa + aliases `web`/`reverb` |
| `docker/traefik/nexshape-staging.yaml.template` | Dynamic config Traefik (instalar em `/data/coolify/proxy/dynamic/`) |
| `docker/staging/staging-ingress.sh` | `validate-template`, `install`, `rollback-traefik`, rede, `connect-proxy` |
| `docker/staging/validate-traefik-dynamic.py` | Política: Host único, BasicAuth em HTTPS, sem credenciais no YAML |
| `docker/staging/validate-compose-config.py` | Topologia ingress + isolamento backend |
| `docker/staging/fixtures/compose-effective-ingress.json` | Fixture CI |
| `docker/staging/test-staging-ingress.sh` | Testes segurança/isolamento |
| `docker/staging/staging-ingress-lib.sh` | Funções rede/proxy |
| `docker/staging/staging-proxy-network-reconcile.sh` | Cron pós-recreate `coolify-proxy` |
| `docker/staging/test-staging-traefik-disposable.sh` | HTTP real (Traefik descartável) |
| `docker/staging/build-staging-homolog-images.sh` | Build PHP+Web homolog HTTPS |
| `docker/staging/validate-staging-homolog-build.sh` | Manifests, Reverb, sem localhost (`--network none`) |
| `docker/staging/scan-staging-homolog-images.sh` | Runtime PHP-FPM (FastCGI **dentro** de `nexshape-validate-php-fpm-runtime.sh`) + Grype/Trivy Strict |
| `docker/staging/test-staging-homolog-scan.sh` | Regressão: sem `nexshape-fcgi-ping.sh` isolado; exit 0/1/2 (mock) |
| `docker/staging/test-staging-homolog-scan-docker-integration.sh` | Docker real: runtime → scan (scanners mock) |
| `docker/staging/staging-rollback-homolog-https.sh` | Rollback orquestrado |
| `docker/staging/validate-trusted-proxies.py` | Sem wildcard em `TRUSTED_PROXIES` |
| `docs/security/STAGING_HOMOLOG_ACCESS.md` | Testadores, BasicAuth, mobile privado |
| `docs/security/STAGING_HTTPS_TRAEFIK.md` | Este documento |

Ativar ingress no Compose:

```bash
export NEXSHAPE_STAGING_INGRESS=1
bash docker/staging/staging-ops.sh validate-config
```

---

## 4. Laravel / frontend (`.env.staging` na VPS)

Alterar **somente** após aprovação (sem mudar `APP_KEY`):

| Variável | Valor homolog HTTPS |
|----------|---------------------|
| `APP_URL` | `https://homolog-nexshape.paivatech.com.br` |
| `APP_PUBLIC_URL` | idem |
| `SESSION_SECURE_COOKIE` | `true` |
| `SESSION_DOMAIN` | `homolog-nexshape.paivatech.com.br` (ou `.paivatech.com.br` se necessário subdomínios) |
| `SANCTUM_STATEFUL_DOMAINS` | `homolog-nexshape.paivatech.com.br` (+ `127.0.0.1` se túnel) |
| `TRUSTED_PROXIES` | CIDR/subnet da rede Docker do proxy (ex.: `172.18.0.0/16` — **medir na VPS**) |
| `REVERB_CLIENT_*` / `VITE_REVERB_*` | host domínio, porta `443`, scheme `https` |
| `REVERB_SCHEME` / `REVERB_PORT` (cliente) | `https` / `443` |

Depois:

```bash
docker compose -p nexshape-staging-1 … exec -T php php artisan config:cache
```

**Rebuild web:** obrigatório se `VITE_REVERB_*` na imagem ainda apontam para `127.0.0.1` (ver `env.staging.example`).

**CORS:** middleware `HandleCors` permite origens Vite locais; browser homolog é same-origin — sem alteração obrigatória.

**Reverb `allowed_origins`:** `config/reverb.php` usa `['*']` — aceitável em homolog isolado; opcional restringir ao domínio homolog num PR futuro.

---

## 5. API mobile em homolog (alternativa segura)

Não remover BasicAuth na borda para “facilitar” Bearer.

| Opção | Segurança | Uso |
|-------|-----------|-----|
| **A — Túnel SSH** (recomendado C3) | Alta — sem exposição pública da API | `ssh -L 18081:127.0.0.1:18081` + `APP_URL` local ou header Host |
| **B — Subdomínio dedicado só VPN** | Alta | Fora do escopo atual |
| **C — Credenciais Basic embutidas no app** | Baixa | **Não recomendado** |

---

## 6. Procedimento de implantação na VPS (passo a passo)

**Pré-checks**

1. Stack `nexshape-staging-1` healthy (7 serviços).
2. `docker/.env.staging` com mode `600`; **não** alterar `APP_KEY`.
3. htpasswd em `/data/coolify/proxy/auth/nexshape-staging.htpasswd` (utilizador `marco` validado).
4. DNS `homolog-nexshape.paivatech.com.br` → `179.197.232.234`.

**Ordem**

```bash
cd /caminho/NexShape
git pull   # após merge do PR

# 1) Template Traefik (ainda sem tráfego externo útil se DNS não apontar)
bash docker/staging/staging-ingress.sh validate-template

# 2) Rede ingress + Traefik
bash docker/staging/staging-ingress.sh prepare-network
export NEXSHAPE_COOLIFY_PROXY_CONTAINER=<nome-container-traefik>
bash docker/staging/staging-ingress.sh connect-proxy

# 3) Compose com ingress
export NEXSHAPE_STAGING_INGRESS=1
bash docker/staging/staging-ops.sh validate-config
docker compose -p nexshape-staging-1 \
  -f docker/compose.staging.yaml \
  -f docker/compose.staging.network-internal.yaml \
  -f docker/compose.staging.ingress.yaml \
  --env-file docker/.env.staging up -d

# 4) Ajustar .env.staging (secção HTTPS) + config:cache + rebuild web se necessário

# 5) Publicar rota Traefik SOMENTE após testes de auth locais
bash docker/staging/staging-ingress.sh install
bash docker/staging/staging-ingress.sh validate-installed

# 6) Evidências
export NEXSHAPE_STAGING_EVIDENCE=/root/nexshape-security/staging-https-$(date +%Y%m%d)
bash docker/staging/staging-ops.sh validate
# curl -u marco:… -I https://homolog-nexshape.paivatech.com.br/up
```

**Rollback**

```bash
bash docker/staging/staging-ingress.sh rollback-traefik
export NEXSHAPE_STAGING_INGRESS=1
docker compose -p nexshape-staging-1 -f docker/compose.staging.yaml \
  -f docker/compose.staging.network-internal.yaml \
  --env-file docker/.env.staging up -d   # sem ficheiro ingress
# Rede ingress e connect-proxy podem permanecer; sem dynamic YAML não há rota pública
```

---

## 7. Testes automatizados (desenvolvimento / CI)

```bash
bash docker/staging/test-staging-ops.sh
bash docker/staging/test-staging-ingress.sh
bash docker/staging/test-staging-traefik-disposable.sh
vendor/bin/phpunit tests/Unit/Http/TrustedProxyHeadersTest.php tests/Unit/Http/TrustedProxyHeadersWithTrustTest.php
```

### Matriz: automatizado vs homolog real

| Item | CI / local | VPS homolog |
|------|------------|-------------|
| Template Traefik sem credenciais | `validate-traefik-dynamic.py` | `validate-installed` |
| HTTP→HTTPS, 401/200 BasicAuth | `test-staging-traefik-disposable.sh` | curl + Let's Encrypt |
| `removeHeader` Authorization | disposable whoami | log Laravel / proxy |
| Reconnect proxy↔ingress | disposable reconcile | cron `staging-proxy-network-reconcile.sh` |
| Participantes rede ingress | `validate-network-members` | `staging-ingress.sh diagnose` |
| Compose isolamento | `validate-compose-config.py` | `validate-config` |
| TRUSTED_PROXIES sem `*` | `validate-trusted-proxies.py` + PHPUnit | medir subnet Traefik |
| Vite homolog host / Reverb no bundle | `validate-staging-homolog-build.sh` (`--network none`, `--entrypoint sh`, `/var/www/html`) | pós-build |
| WS 101 + canais privados | — | browsers + Echo |
| Grype/Trivy/regressão FPM | `scan-staging-homolog-images.sh` + testes `test-staging-homolog-scan*.sh` | evidências em `NEXSHAPE_STAGING_EVIDENCE` |

Evidências manuais pós-deploy: `401` sem auth, `200` `/up` com BasicAuth, WS `/app/{key}` (Basic **não** é garantido em todos os clientes WS — testar Chrome/Firefox), `mysql`/`redis` fora da ingress.

---

## 8. Persistência Traefik ↔ rede ingress

Quando o Coolify recria `coolify-proxy`, a ligação a `nexshape-staging-1-ingress` pode desaparecer → **502 HTTPS**.

```bash
# Idempotente (manual ou cron)
*/5 * * * * root /caminho/NexShape/docker/staging/staging-proxy-network-reconcile.sh

export NEXSHAPE_COOLIFY_PROXY_CONTAINER=coolify-proxy
bash docker/staging/staging-ingress.sh diagnose
bash docker/staging/staging-ingress.sh ensure-proxy-network
bash docker/staging/staging-ingress.sh validate-network-members
```

**Não** editar o Compose do Coolify sem revisão — só `docker network connect` no container proxy.

---

## 9. Build imagens (PHP + Nginx)

Tags allowlist (túnel SSH): `nexshape-production-php:alpine-fc9d812`, `nexshape-production-web:fc9d812` (commit `fc9d8122…`, pós-#28). HTTPS manual: `alpine-staging-https-1`, `staging-https-1`. Rollback: `alpine-4b72297` / `web:4b72297`.

```bash
export VITE_REVERB_APP_KEY="<igual REVERB_APP_KEY .env.staging>"
bash docker/staging/build-staging-homolog-images.sh
bash docker/staging/validate-staging-homolog-build.sh \
  nexshape-production-php:alpine-staging-https-1 \
  nexshape-production-web:staging-https-1
bash docker/staging/scan-staging-homolog-images.sh \
  nexshape-production-php:alpine-staging-https-1 \
  nexshape-production-web:staging-https-1
```

**Runtime FastCGI:** o ping FastCGI só é válido com PHP-FPM a escutar em `:9000`. O wrapper executa `nexshape-validate-php-fpm-runtime.sh` (arranque real via `docker-entrypoint` + ping integrado). **Não** invocar `nexshape-fcgi-ping.sh` como entrypoint isolado — falha com `set -e` e impede Grype/Trivy.

**Limites opcionais** (VPS 2 vCPU / ~8 GiB) no container de validação runtime: `NEXSHAPE_STAGING_RUNTIME_MEM` (default `1536m`), `NEXSHAPE_STAGING_RUNTIME_CPUS` (`1.5`), `NEXSHAPE_STAGING_RUNTIME_PIDS` (`256`), sempre com `--network none`.

**Códigos de saída:** `0` OK · `1` falha operacional (runtime ou scanner) · `2` reprovação CVE (policy Strict). Logs marcam `[INÍCIO]` / `[OK]` / `[FALHA RUNTIME]` / `[FALHA OPERACIONAL]` / `[REPROVAÇÃO CVE]`.

Atualizar `docker/.env.staging` (`NEXSHAPE_PHP_IMAGE`, `NEXSHAPE_WEB_IMAGE`) + `TRUSTED_PROXIES` + URLs HTTPS + `REVERB_ALLOWED_ORIGINS=homolog-nexshape.paivatech.com.br`.

**Rebuild:** não é necessário repetir o build das tags `staging-https-1` após correções **somente** do validador, testes e documentação (imagens já homologadas na VPS).

### 9.1 Evidências SHA256 — `staging-https-1` (VPS, 2026-12-30)

Inspeção offline (sem rede), idêntica em `nexshape-production-php:alpine-staging-https-1` e `nexshape-production-web:staging-https-1`:

```bash
docker run --rm --network none --entrypoint sh IMAGE -c \
  'sha256sum /var/www/html/public/build/manifest.json \
            /var/www/html/public/manifest.json \
            /var/www/html/public/build/assets/echo-Dae7MIBr.js'
```

| Artefato | Caminho na imagem | SHA256 (completo) |
|----------|-------------------|-------------------|
| Manifest Vite (build) | `/var/www/html/public/build/manifest.json` | `33c508319ad3276ceac3ef1a95720e08b174f0a75cdc2c7dd420cec49a6e4fda` |
| Manifest PWA (aplicação) | `/var/www/html/public/manifest.json` | `20c32954b1b27a00a3510b6972bbc6361a027988025162f57c510397650ea885` |
| Asset Echo | `/var/www/html/public/build/assets/echo-Dae7MIBr.js` | `50e615e32c87c1f44718ac6cdd4f1d3ca3f38147bb7c9a40e6b558a3261f1baf` |

O ficheiro opcional `/var/www/html/public/build/.vite/manifest.json` não substitui o manifest Vite principal; o validador trata-o como metadado auxiliar quando presente.

Pinar no validador (opcional, mesmo par de imagens):

```bash
export NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256=33c508319ad3276ceac3ef1a95720e08b174f0a75cdc2c7dd420cec49a6e4fda
export NEXSHAPE_EXPECT_APP_MANIFEST_SHA256=20c32954b1b27a00a3510b6972bbc6361a027988025162f57c510397650ea885
export NEXSHAPE_EXPECT_ECHO_ASSET_SHA256=50e615e32c87c1f44718ac6cdd4f1d3ca3f38147bb7c9a40e6b558a3261f1baf
bash docker/staging/validate-staging-homolog-build.sh \
  nexshape-production-php:alpine-staging-https-1 \
  nexshape-production-web:staging-https-1
```

---

## 10. Rollback completo

```bash
cp -a docker/.env.staging /root/nexshape-security/env.staging.before-https.bak
NEXSHAPE_STAGING_ENV_ROLLBACK=/root/nexshape-security/env.staging.before-https.bak \
  bash docker/staging/staging-rollback-homolog-https.sh
```

Remove **apenas** `dynamic/nexshape-staging.yaml` — nunca restore completo do diretório proxy (outros sites/certificados).

---

## 11. Lista de ficheiros alterados (PR)

- `docker/compose.staging.ingress.yaml` (novo)
- `docker/traefik/nexshape-staging.yaml.template` (novo)
- `docker/staging/staging-ingress.sh` (novo)
- `docker/staging/validate-traefik-dynamic.py` (novo)
- `docker/staging/test-staging-ingress.sh` (novo)
- `docker/staging/validate-compose-config.py`
- `docker/staging/staging-guards.sh`
- `docker/staging/staging-ops.sh`
- `docker/staging/test-staging-ops.sh`
- `docker/staging/fixtures/compose-effective-ingress.json` (novo)
- `docker/env.staging.example`
- `backend/bootstrap/app.php` (proxies confiáveis via `TRUSTED_PROXIES`)
- `docs/security/STAGING_HTTPS_TRAEFIK.md` (novo)
- `.github/workflows/backend-ci.yml` (paths + job ingress)

**Não modificar:** `coolify.yaml`, `default_redirect_503.yaml`, `acme.json`, `compose.production.yaml`.