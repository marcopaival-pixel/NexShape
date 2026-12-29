# Backup e liberação controlada — deploy MySQL endurecido (produção)

**Status:** procedimento preparado — **backup em produção NÃO executado** pela automação local (sem SSH válido); use terminal VPS/Coolify (script `docker/mysql/scripts/backup-coolify-paste.sh`).  
**Data do documento:** 2026-12-28  

## Escopo

Pré-requisitos antes de **autorizar** `git push` + redeploy Coolify com `docker/mysql/Dockerfile.production`.

| Item | Compromisso |
|------|-------------|
| Volume `nexshape-mysql` | **Preservado** — sem `down -v`, sem `volume prune` |
| Credenciais | **Preservadas** — `DB_PASSWORD`, `MYSQL_ROOT_PASSWORD`, `REDIS_PASSWORD` inalterados no Coolify |
| Dados | Backup lógico **obrigatório** com evidência (ficheiro + checksum + registo abaixo) |

---

## Fase 0 — Onde executar

Use **SSH na VPS Hostinger** (utilizador com acesso ao Docker). O Coolify normalmente instala em `/data/coolify` (caminhos podem variar).

Defina variáveis de sessão (ajuste `COOLIFY_COMPOSE_DIR` após Fase 1):

```bash
export COOLIFY_COMPOSE_DIR="/caminho/para/clone/NexShape/docker"   # após identificar o deploy
export BACKUP_ROOT="/root/backups/nexshape"                          # fora de qualquer container
export TS="$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$BACKUP_ROOT"
```

> **Nota:** Os dumps **não** devem ficar apenas dentro do container MySQL; use redirecionamento para o host ou `docker cp` após criar o ficheiro num volume montado.

---

## Fase 1 — Identificar container MySQL e volume real

```bash
# Containers com imagem mysql
docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Mounts}}' | grep -i mysql

# Listar volumes (Coolify costuma prefixar o nome do projeto Compose)
docker volume ls | grep -i mysql

# Detalhe do volume candidato (substitua VOLUME_NAME)
docker volume inspect VOLUME_NAME
```

**O que validar**

| Campo | Esperado NexShape |
|-------|-------------------|
| Nome lógico no compose | `nexshape-mysql` |
| Nome Docker real | Frequentemente `nexshape-production_nexshape-mysql` ou `*-nexshape-mysql` (UUID Coolify) |
| Mount no container | `Mountpoint` → `/var/lib/docker/volumes/.../_data` |
| Serviço Compose | `mysql` em `compose.production.yaml` |

Guarde para o registo de liberação:

```bash
export MYSQL_CONTAINER="<nome-exato-do-container>"
export MYSQL_VOLUME="<nome-exato-do-volume>"
docker inspect "$MYSQL_CONTAINER" --format 'Image={{.Config.Image}} Volume={{range .Mounts}}{{.Name}}:{{.Destination}} {{end}}'
```

**Compose em produção no Coolify** (referência): base directory `docker`, ficheiro `compose.production.yaml`.

Se precisar do caminho do projeto Coolify:

```bash
docker inspect "$MYSQL_CONTAINER" --format '{{ index .Config.Labels "com.docker.compose.project.working_dir" }}'
docker inspect "$MYSQL_CONTAINER" --format '{{ index .Config.Labels "com.docker.compose.project" }}'
```

---

## Fase 2 — Verificar banco ativo e dados

Credenciais: use `MYSQL_ROOT_PASSWORD` e `DB_DATABASE` **do painel Coolify** (não versionadas no Git).

```bash
# Variáveis (preencha a partir do Coolify)
export MYSQL_ROOT_PASSWORD='***'
export DB_DATABASE="${DB_DATABASE:-projetoacademia}"

# Conectividade e versão
docker exec "$MYSQL_CONTAINER" mysqladmin ping -h 127.0.0.1 -u root -p"$MYSQL_ROOT_PASSWORD"
docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse "SELECT VERSION();"

# Base existe
docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -e "SHOW DATABASES LIKE '${DB_DATABASE}';"

# Contagem de tabelas e linhas (amostra)
docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse \
  "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${DB_DATABASE}';"

docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" "${DB_DATABASE}" -e \
  "SELECT table_name, table_rows FROM information_schema.tables WHERE table_schema='${DB_DATABASE}' ORDER BY table_rows DESC LIMIT 15;"

# Tamanho aproximado da base (MB)
docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse \
  "SELECT ROUND(SUM(data_length+index_length)/1024/1024,2) FROM information_schema.tables WHERE table_schema='${DB_DATABASE}';"
```

**Evidência mínima:** captura de ecrã ou log com `VERSION()`, nome da base, **table_count > 0** e tamanho > 0 MB.  
Se `table_count = 0`, **não** prossiga com deploy de dados até confirmar ambiente correto.

---

## Fase 3 — `mysqldump` completo e consistente

### Opção A (recomendada) — script versionado

No clone do repositório na VPS (ou copie o script):

```bash
export MYSQL_ROOT_PASSWORD='***'
export DB_DATABASE="${DB_DATABASE:-projetoacademia}"
export BACKUP_ROOT="/root/backups/nexshape"
bash /caminho/NexShape/docker/mysql/scripts/backup-production.sh "$COOLIFY_COMPOSE_DIR"
```

### Opção B — comandos manuais via `docker compose exec`

```bash
cd "$COOLIFY_COMPOSE_DIR"

export DUMP_BASENAME="nexshape-${DB_DATABASE}-pre-mysql-hardened-${TS}"
export DUMP_SQL="${BACKUP_ROOT}/${DUMP_BASENAME}.sql"
export DUMP_GZ="${DUMP_SQL}.gz"
export DUMP_SHA="${DUMP_GZ}.sha256"
export DUMP_META="${BACKUP_ROOT}/${DUMP_BASENAME}.meta.txt"

docker compose -f compose.production.yaml exec -T mysql \
  mysqldump \
    -h 127.0.0.1 \
    -u root \
    -p"$MYSQL_ROOT_PASSWORD" \
    --single-transaction \
    --quick \
    --lock-tables=false \
    --routines \
    --triggers \
    --events \
    --hex-blob \
    --default-character-set=utf8mb4 \
    --set-gtid-purged=OFF \
    --databases "${DB_DATABASE}" \
  > "$DUMP_SQL"

gzip -9 "$DUMP_SQL"
sha256sum "$DUMP_GZ" | tee "$DUMP_SHA"
```

### Opção C — `docker exec` direto (sem compose no host)

```bash
docker exec "$MYSQL_CONTAINER" mysqldump \
  -h 127.0.0.1 -u root -p"$MYSQL_ROOT_PASSWORD" \
  --single-transaction --quick --lock-tables=false \
  --routines --triggers --events --hex-blob \
  --default-character-set=utf8mb4 --set-gtid-purged=OFF \
  --databases "${DB_DATABASE}" \
| gzip -9 > "${BACKUP_ROOT}/nexshape-${DB_DATABASE}-pre-mysql-hardened-${TS}.sql.gz"
```

### Consistência transacional

| Flag | Função |
|------|--------|
| `--single-transaction` | Snapshot InnoDB coerente sem bloquear leituras prolongadas |
| `--lock-tables=false` | Evita lock global com `--single-transaction` |
| `--quick` | Menos memória em tabelas grandes |

**Janela:** preferir horário de baixo tráfego; filas Redis podem reter jobs — evite migrations simultâneas.

**Incluído no dump:** tabelas, **triggers**, **stored procedures/functions** (`--routines`), **events** (`--events`).

---

## Fase 4 — Validar tamanho, integridade e restauração isolada

```bash
# Integridade gzip
gzip -t "$DUMP_GZ" && echo "gzip OK"

# Tamanho
ls -lh "$DUMP_GZ"
wc -c "$DUMP_GZ"

# Conteúdo legível (primeiras linhas)
zcat "$DUMP_GZ" | head -n 40

# Checksum
sha256sum -c "$DUMP_SHA"

# Metadados de evidência (preencher após execução real)
cat > "$DUMP_META" <<EOF
backup_file=${DUMP_GZ}
created_utc=${TS}
mysql_container=${MYSQL_CONTAINER}
mysql_volume=${MYSQL_VOLUME}
database=${DB_DATABASE}
mysql_version=$(docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse "SELECT VERSION();")
table_count=$(docker exec "$MYSQL_CONTAINER" mysql -u root -p"$MYSQL_ROOT_PASSWORD" -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${DB_DATABASE}';")
sha256=$(awk '{print $1}' "$DUMP_SHA")
operator=$(whoami)@$(hostname)
EOF
cat "$DUMP_META"
```

### Restauração em ambiente isolado (não tocar produção)

```bash
# Container temporário em rede isolada
docker network create nexshape-restore-test 2>/dev/null || true
docker volume create nexshape-mysql-restore-test

docker run -d --name mysql-restore-test --network nexshape-restore-test \
  -v nexshape-mysql-restore-test:/var/lib/mysql \
  -e MYSQL_ROOT_PASSWORD=restoretest \
  nexshape-production-mysql:local \
  || docker run -d --name mysql-restore-test --network nexshape-restore-test \
  -v nexshape-mysql-restore-test:/var/lib/mysql \
  -e MYSQL_ROOT_PASSWORD=restoretest \
  mysql:8.4

# Aguardar healthy (~45s)
sleep 50
docker exec mysql-restore-test mysqladmin ping -h 127.0.0.1 -u root -prestoretest

zcat "$DUMP_GZ" | docker exec -i mysql-restore-test mysql -u root -prestoretest

docker exec mysql-restore-test mysql -u root -prestoretest -Nse \
  "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${DB_DATABASE}';"

# Limpeza do teste
docker rm -f mysql-restore-test
docker volume rm nexshape-mysql-restore-test
docker network rm nexshape-restore-test
```

Substitua a imagem de teste pela tag que for usar no deploy quando existir build local.

---

## Fase 5 — Rollback e compatibilidade de dados

| Cenário | Ação | Compatibilidade dados |
|---------|------|------------------------|
| App falha, MySQL OK | Redeploy commit anterior; **manter volume** | N/A |
| MySQL não sobe após troca de imagem | `docker compose` com imagem/tag anterior; **não** apagar volume | **8.4.13** → mesma família 8.4 LTS; datadir compatível |
| Corrupção / migração errada | Parar writers; restaurar `zcat dump \| mysql` no volume **só** após decisão explícita | Restaurar sobre volume vazio ou base nova |

**Não recomendado:** voltar a `mysql:8.4` upstream — reativa bloqueio do scanner Strict (118 achados). Rollback de **aplicação** sim; rollback de **imagem MySQL** para upstream só em emergência com aceite de risco de segurança.

Detalhe: [../deploy/ROLLBACK.md](../deploy/ROLLBACK.md).

---

## Fase 6 — Resumo de segurança (MySQL) — antes / depois

Fonte Coolify: `docs/nex-shapemain-eteqmce5vtxizh13kg21blwc-vulnerabilities-2026-12-29.json`.

| Métrica | `mysql:8.4` (antes) | Imagem endurecida (validação local Trivy 0.77) |
|---------|---------------------|-----------------------------------------------|
| Export Coolify | 118 (5 crít, 54 altas) | Esperado: queda abaixo do limiar Strict (revalidar no painel) |
| Trivy (total) | 94 | **0** |
| Causa raiz | gosu go1.24.6, mysql-shell Python, RPM OL9 | gosu go1.26.12, shell removido, `microdnf update` |

Alterações no repositório: `docker/mysql/Dockerfile.production`, `docker/compose.production.yaml` (build `mysql`).

---

## Fase 7 — Webhook GitHub e deploy automático

**No repositório (confirmado):**

| Workflow | Dispara em | Efeito |
|----------|------------|--------|
| `.github/workflows/docker-production.yml` | `push` em `main` (paths `docker/**`, `backend/**`) | Build + push **GHCR** só `nexshape-php` e `nexshape-web` — **não** inclui MySQL |
| `backend-ci.yml`, `android-ci.yml`, `bugfix-ci.yml` | CI | **Não** faz deploy na VPS |

**Deploy na VPS:** controlado pelo **Coolify**, não pelo GitHub Actions deste repo.

**Verificar no GitHub** (Settings → Webhooks): existe URL do Coolify? Eventos `push`?  
**Verificar no Coolify** (recurso NexShape → Configuration): *Auto Deploy* / *Deploy on commit* ativado?

Se *Auto Deploy* estiver **ligado**, um `push` em `main` pode **iniciar redeploy sem passo manual**. Para liberação controlada:

1. Desative *Auto Deploy* temporariamente **ou** faça push apenas após backup evidenciado.
2. Use deploy manual: Coolify → **Deploy** após revisar scanner.

---

## Fase 8 — Gate Composer / npm / Redis (pré-liberação pública)

Varredura **local** em 2026-12-28 (não substitui decisão de release da app):

### Composer (`backend/` — árvore de desenvolvimento)

| Severidade | Quantidade |
|------------|------------|
| Critical | 4 |
| High | 42 |
| Medium / Low | 110 / 34 |

Exemplos critical/high: `laravel/framework`, `guzzlehttp/guzzle`, `league/commonmark`, `laravel/reverb`, etc.  
Imagem produção: `composer install --no-dev` — parte dos pacotes pode não ir para runtime; **ainda assim** framework e libs de prod devem ser avaliados.

**Ação recomendada antes de go-live amplo:** `composer update` seletivo + `composer audit` limpo nas dependências de produção; registar exceções.

### npm (`backend/` — build frontend)

| Severidade | Pacotes afetados (top) |
|------------|-------------------------|
| Critical | `concurrently` (devDependency) |
| High | `axios`, outros na árvore de build |

Imagem PHP final **remove `node_modules`** após `npm run build` — risco em **runtime** limitado ao artefato Vite compilado; risco em **CI/dev** permanece.

### Redis (`redis:7-alpine` — Trivy CRITICAL+HIGH)

**10** achados (busybox, libcrypto3, musl, zlib) com versões corrigidas indicadas no Alpine.  
**Não** constavam no JSON Coolify do incidente MySQL; tratar em ciclo seguinte (pin digest + imagem atualizada ou `redis:7.4-alpine` após scan).

---

## Fase 9 — Checklist de liberação (preencher na VPS)

| # | Item | Feito | Evidência |
|---|------|-------|-----------|
| 1 | Container e volume identificados | ☐ | `MYSQL_CONTAINER`, `MYSQL_VOLUME` |
| 2 | Base com dados confirmada | ☐ | table_count, size_mb |
| 3 | Dump com routines/triggers/events | ☐ | `DUMP_GZ` |
| 4 | `gzip -t` + `sha256sum -c` | ☐ | ficheiro `.sha256` |
| 5 | Restauração isolada opcional | ☐ | table_count pós-restore |
| 6 | Backup fora do container | ☐ | path em `$BACKUP_ROOT` |
| 7 | Auto-deploy Coolify alinhado à janela | ☐ | print config |
| 8 | Composer/npm/Redis revisados | ☐ | aceite de risco |
| 9 | Autorização explícita push/redeploy | ☐ | ticket/mensagem |

---

## Fase 10 — Deploy (somente após autorização)

**Não executar** sem checklist completo.

1. Merge/push na branch acordada.
2. Coolify: **Deploy** (ou aguardar webhook se auto-deploy ativo).
3. Confirmar build dos serviços `php`, `web`, **`mysql`**.
4. Scanner **Strict** verde.
5. Smoke: `/up`, login, `php artisan migrate --force` **somente** se planejado (nunca `migrate:fresh`).

```bash
# Pós-deploy (no host ou via Coolify terminal)
cd "$COOLIFY_COMPOSE_DIR"
docker compose -f compose.production.yaml ps
docker compose -f compose.production.yaml exec -T mysql mysqladmin ping -h 127.0.0.1 -u root -p"$MYSQL_ROOT_PASSWORD"
```

---

## Registo de evidência (template)

```
Data/hora UTC:
Operador:
MYSQL_CONTAINER:
MYSQL_VOLUME:
DUMP_GZ:
SHA256:
Table count pré:
MySQL VERSION pré:
Auto-deploy Coolify (on/off):
Autorização push/redeploy:
```