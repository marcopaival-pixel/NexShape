# Correção emergencial — imagens Docker linux/amd64 (VPS Hostinger)

**Branch:** `fix/docker-amd64-production`  
**Contexto:** commit `1feb6f1` — digest PHP único (`PHP_DIGEST` / `PHP_BASE_DIGEST`) apontava para manifest **linux/386** (FPM), gerando `InvalidBaseImagePlatform` e PHP 32-bit na VPS **x86_64**.

## Causa raiz

| Item | Valor incorreto | Esperado |
|------|-----------------|----------|
| Digest único | `sha256:4292250d…` (FPM **i386**) | CLI amd64 + FPM amd64 **distintos** |
| `docker image inspect` | `linux/386` | `linux/amd64` |
| `dpkg --print-architecture` | `i386` | `amd64` |
| `PHP_INT_SIZE * 8` | 32 | 64 |

## Digests homologados (PHP 8.3.38, Debian trixie, linux/amd64)

| Variante | Variável Compose / CI | Digest |
|----------|------------------------|--------|
| **CLI** | `PHP_CLI_BASE_DIGEST` → `PHP_CLI_DIGEST` | `sha256:404024f3b9952e3c418a634d2f0b37c188af32920fd6a2ecd5ea305c62a2b34a` |
| **FPM** | `PHP_FPM_BASE_DIGEST` → `PHP_FPM_DIGEST` | `sha256:e3bfbde2c74c0c75cf80ef90c1a6d4b7c7f782fd93e8a727435a20e9de2c1883` |

`PHP_BASE_DIGEST` foi **removido** dos manifests de build para evitar sobrescrita silenciosa no Coolify.

## Alterações no repositório

- `docker/production/Dockerfile`: `PHP_CLI_DIGEST` / `PHP_FPM_DIGEST`; `validate-build-arch.sh` no estágio `php-runtime`; `gosu` com `GOARCH=${TARGETARCH}`.
- `docker/compose.production.yaml`: build args separados; `platform: linux/amd64` nos serviços de produção.
- `.github/workflows/docker-production.yml`: `--platform linux/amd64`, `provenance: false`, job `guard-digest-sources`, validação pós-build.
- Scripts: `check-php-digest-sources.sh`, `validate-production-php-image.sh`, `resolve-php-base-digests.sh`.

## Barreiras CI/CD

1. **Guard:** falha se `PHP_DIGEST` / `PHP_BASE_DIGEST` voltarem aos arquivos de produção.
2. **Build:** `platforms: linux/amd64` em todas as imagens publicadas.
3. **In-image:** `nexshape-validate-build-arch.sh` (amd64, PHP 64-bit, php-fpm, extensões, gosu amd64).
4. **Pós-build:** `validate-production-php-image.sh` via `docker image inspect`.

## Coolify / operador

1. Remover `PHP_BASE_DIGEST` das variáveis do recurso (se existir).
2. Opcional: definir `PHP_CLI_BASE_DIGEST` e `PHP_FPM_BASE_DIGEST` conforme tabela acima.
3. Rebuild **sem** deploy automático até validação na VPS (restrito pelo runbook do incidente).
4. Manter `RUN_MIGRATIONS=false`.

## Validação na VPS (obrigatória antes de aceite Strict)

```bash
docker image inspect nexshape-production-php:<tag> --format '{{.Os}}/{{.Architecture}}'
# linux/amd64

docker run --rm --entrypoint dpkg nexshape-production-php:<tag> --print-architecture
# amd64

docker run --rm --entrypoint php nexshape-production-php:<tag> -r 'echo PHP_INT_SIZE*8, PHP_EOL;'
# 64

bash docker/production/validate-production-php-image.sh nexshape-production-php:<tag>
```

## Segurança (Grype / Trivy)

- Reexecutar scanners **somente** nas imagens reconstruídas em **amd64**.
- Relatórios da imagem **i386** anterior **não** são evidência para amd64.
- Investigar residual individualmente: cURL/libcurl, Perl, libxml2, SQLite, Kerberos, OpenSSL, Glibc, util-linux.
- Preservar remoção de `curl` no Nginx e healthcheck `wget` em `/up`.

| Scanner | Imagem amd64 | Status nesta entrega |
|---------|--------------|----------------------|
| Grype PHP/Web/MySQL/Redis | 4 imagens | **Pendente VPS/CI** |
| Trivy | idem | **Pendente VPS/CI** |

## Riscos residuais

- Vulnerabilidades de SO/PHP só confirmadas após scan na arquitetura correta.
- `PHP_BASE_DIGEST` legado no painel Coolify não tem efeito — mas confusão operacional até remoção manual.
- MySQL Grype ELSA/FIPS (fase 2): decisão por CVE inalterada.

## Declaração

O ambiente **não** está declarado pronto para produção até evidências reais na VPS (arquitetura + scanners + smoke test operador).