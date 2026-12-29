# Auditoria de segurança Docker — NexShape (produção)

**Data:** 2026-12-29 (PHP/Web + MySQL/Redis)  
**Ambiente alvo:** VPS Hostinger, Coolify v4.7.13, política **Strict**  
**Compose:** `docker/compose.production.yaml`  
**Export do scanner:** `docs/nex-shapemain-eteqmce5vtxizh13kg21blwc-vulnerabilities-2026-12-29.json`  
**Commit referência (tentativa de deploy):** `922ca02`

## Escopo

| Componente | Imagem / build | Papel |
|------------|----------------|--------|
| `web` | `docker/production/Dockerfile` → `nginx-runtime` | **nginx stable-alpine** (1.30.x / Alpine 3.24) + `apk upgrade` |
| `php`, `queue`, `scheduler`, `reverb` | `php-runtime` | PHP 8.3 FPM Bookworm @ digest + `apt upgrade` + sem `-dev` no runtime |
| `mysql` | **`docker/mysql/Dockerfile.production`** (antes: `mysql:8.4` upstream) | MySQL **8.4.13** LTS |
| `redis` | **`docker/production/redis/Dockerfile`** (antes: `redis:7-alpine`) | Sessão, cache, filas |

## Resultado do scanner Coolify (antes)

- **118** ocorrências, **todas** com `image: mysql:8.4`.
- **5** críticas, **54** altas, **51** médias, **8** baixas.
- **110** identificadores únicos (8 IDs repetidos no export, p.ex. `ELSA-2026-50075` em `openssl` + `openssl-libs`).

### Causa raiz

1. **`/usr/local/bin/gosu`** (entrypoint oficial MySQL): binário Go **estático** compilado com **go1.24.6** → **65** achados `stdlib` (GO-*/CVE-*).
2. **Pacote RPM `mysql-shell`**: Python embarcado (cryptography, certifi, pyOpenSSL, urllib3, pip) → **25** achados.
3. **RPMs Oracle Linux 9** (openssl, gnutls, shadow-utils, sqlite-libs, …): **26** achados; vários `fixed_in` apontam para builds **FIPS** (`*_fips`) com numeração de epoch/release **não comparável** ao pacote não-FIPS instalado (`1:3.5.10-1.0.1.el9_9`).
4. **Duplicidade CVE / GHSA / ELSA:** um mesmo `ELSA-*` agrega vários CVE; o export Coolify repete linhas por pacote RPM (`openssl` vs `openssl-libs`).

### Executáveis com runtime Go vulnerável (evidência)

| Caminho | Papel | Versão Go (upstream) |
|---------|--------|----------------------|
| `/usr/local/bin/gosu` | `exec gosu mysql` no entrypoint (linha ~380) | **go1.24.6** |
| `/usr/bin/mysql-secret-store-login-path` | Ferramenta MySQL Shell | Removido com `mysql-shell` |

MySQL Server (`mysqld`) **não** é binário Go; não faz parte dos achados stdlib.

### Aplicabilidade Windows em Linux

| ID | Resumo |
|----|--------|
| `GO-2026-6604` / CVE-2026-56857 | `Root.Mkdir` em **junctions Windows** — **não aplicável** ao container Linux. |
| `GO-2026-4971` | Semelhante (Windows) — **não aplicável**. |
| CVE-2026-39824 (`golang.org/x/sys/windows`) | Pacote **windows** — **não aplicável** em OL9 amd64. |

### Componentes Python

| Pacote | Necessário em runtime NexShape? | Ação |
|--------|----------------------------------|------|
| Stack `mysql-shell` | **Não** (Laravel usa PDO; admin via cliente externo) | **Removido** (`microdnf remove mysql-shell`) |
| Python do host OL9 | Não usado pelo app | Mantido mínimo do SO |

## Correção implementada

Imagem customizada: `docker/mysql/Dockerfile.production`

1. Base fixada por digest `sha256:40cbe63f35f4ebcf8261d4bf3eceabce8a7d0043fef38b36315206a0c91a60ea` (MySQL 8.4.13 / OL 9.9).
2. `microdnf update -y` (gnutls, shadow-utils, sqlite-libs, systemd-libs, …).
3. **gosu** reconstruído com **go1.26.12** + `github.com/moby/sys/user@v0.4.1`.
4. Remoção de **mysql-shell** (~514 MB).

Compose: serviço `mysql` passa a **build** com tag `nexshape-production-mysql:${NEXSHAPE_IMAGE_TAG}`.

### Redis (2026-12-29)

Imagem customizada: `docker/production/redis/Dockerfile`

1. Base `redis:7-alpine@sha256:7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe` (Redis 7.4.12).
2. `apk upgrade --no-cache` nos repositórios **Alpine 3.22 stable** (zlib, busybox, openssl 3.5.10-r0).
3. Sem repositório edge; Debian não necessário após scan local.

Compose: serviço `redis` com tag `nexshape-production-redis:${NEXSHAPE_IMAGE_TAG}`.

Detalhes e evidências: [REDIS_REMEDIATION.md](./REDIS_REMEDIATION.md).

## Infraestrutura (Fase 4)

| Controle | Estado |
|----------|--------|
| MySQL 3306 público | **Não** — só rede `nexshape` + `expose` implícito interno |
| Redis 6379 público | **Não** |
| Rede | `nexshape` bridge privada |
| Redis auth | `--requirepass` + `REDIS_PASSWORD` |
| Healthchecks | mysqladmin, redis-cli, PHP-FPM, workers |
| Credenciais no compose | `${VAR:?}` para segredos críticos |

## Varreduras locais (evidência)

Executado na estação de desenvolvimento (2026-12-28), **não** na VPS:

| Ferramenta | Alvo | Resultado |
|------------|------|-----------|
| **Trivy** 0.77 | `mysql:8.4` | 94 vulns (2 CRITICAL, 42 HIGH, …) |
| **Trivy** 0.77 | `nexshape-production-mysql:audit-test` | **0** vulns (oracle + gosu) |
| **Trivy** 0.77 | `redis:7-alpine` | 13 HIGH (Alpine OS) |
| **Trivy** 0.77 | `nexshape-production-redis:audit-test` | **0** vulns (alpine) |
| **Grype** | `nexshape-production-redis:audit-test` (`--fail-on high`) | Nenhuma vulnerabilidade |
| **Syft** | imagem endurecida | SBOM CycloneDX (~4230 componentes) |
| **Composer audit** | `backend/` | 190 advisories (app PHP; **fora** do bloqueio Coolify deste deploy) |
| **npm audit** | `backend/` | axios e outros (build-time; imagem produção usa `npm ci` + remove `node_modules`) |

Builds Docker validados localmente:

- `php-runtime` — OK  
- `nginx-runtime` — OK  
- `nexshape-production-mysql:audit-test` — OK  

Teste MySQL (volume descartável, **não** produção):

- Inicialização, `mysqladmin ping`, `VERSION() = 8.4.13`, persistência após `docker restart` — OK  

**Não executado localmente:** deploy Coolify em produção, teste de login/API contra dados reais, workers/scheduler/reverb em VPS.

## Liberação produção (operacional)

- Backup e checklist VPS: [PRODUCAO_BACKUP_E_LIBERACAO.md](./PRODUCAO_BACKUP_E_LIBERACAO.md)
- Gate Composer/npm/Redis: [PRE_LIBERACAO_DEPENDENCIAS.md](./PRE_LIBERACAO_DEPENDENCIAS.md)

## Referências

- [docker-library/mysql#1135](https://github.com/docker-library/mysql/issues/1135) (gosu / stdlib)
- [tianon/gosu SECURITY.md](https://github.com/tianon/gosu/blob/master/SECURITY.md)
- Matriz detalhada: `VULNERABILITY_MATRIX.md`, remediação: `SECURITY_REMEDIATION.md`