# PR: fix/docker-amd64-production

## Summary

- Corrige digest PHP único que resolvia para **linux/386** na VPS **x86_64** (`InvalidBaseImagePlatform`, PHP 32-bit).
- Separa `PHP_CLI_DIGEST` / `PHP_FPM_DIGEST` e `PHP_CLI_BASE_DIGEST` / `PHP_FPM_BASE_DIGEST` (PHP **8.3.38** trixie **amd64**).
- Fixa `platform: linux/amd64` no Compose e nos builds do GitHub Actions; remove `PHP_BASE_DIGEST` dos manifests.
- Barreira no Dockerfile (`validate-build-arch.sh`) + guard/validação no workflow `docker-production.yml`.

## Digests (homologados VPS)

| Variante | Digest |
|----------|--------|
| CLI | `sha256:404024f3b9952e3c418a634d2f0b37c188af32920fd6a2ecd5ea305c62a2b34a` |
| FPM | `sha256:e3bfbde2c74c0c75cf80ef90c1a6d4b7c7f782fd93e8a727435a20e9de2c1883` |

## Validação local (2026-12-29)

| Check | Resultado |
|-------|-----------|
| `check-php-digest-sources.sh` | OK |
| `docker buildx build --platform linux/amd64` → `php-runtime` | OK |
| `nexshape-validate-build-arch.sh` in-build | OK (amd64, PHP 64-bit, gosu x86-64) |
| `validate-production-php-image.sh` | OK |
| Grype/Trivy 4 imagens amd64 | **Pendente VPS/CI** |

## Test plan

- [ ] Merge PR
- [ ] CI `Docker Production Build` verde
- [ ] Coolify: remover `PHP_BASE_DIGEST` legado; rebuild com novos defaults
- [ ] VPS: `docker image inspect` → `linux/amd64`; `PHP_INT_SIZE` → 8
- [ ] Grype/Trivy nas 4 imagens amd64; fichas CVE residual
- [ ] Smoke test operador (sem migrations automáticas; `RUN_MIGRATIONS=false`)

Detalhes: [DOCKER_AMD64_REMEDIATION.md](./DOCKER_AMD64_REMEDIATION.md).