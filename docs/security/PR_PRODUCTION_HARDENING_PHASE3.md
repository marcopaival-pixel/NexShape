# PR — Correção e complementação Hardening Fase 3

**Branch:** `fix/production-hardening-phase3-validation`  
**Base sugerida:** `main` (após PR #5)

## Resumo

Correções pós-auditoria VPS do hardening Fase 3: remoção segura de pacotes de build PHP, scan reproduzível (Syft/Grype/Trivy) com relatórios completos, validações fail-fast nas imagens PHP e documentação MySQL FIPS / Coolify scanner.

## Alterações principais

| Área | Arquivos |
|------|----------|
| PHP runtime | `docker/production/Dockerfile`, `install-php-extensions.sh`, `validate-build-arch.sh` |
| Validação pós-build | `validate-production-php-image.sh` |
| Scan VPS | `scan-production-images.sh`, `test-phase3-scripts.sh` |
| Documentação | `docs/security/*` (Fase 3, matriz, Coolify, validação local) |

## O que não muda

- Nginx / Redis (Fase 2), PHP 8.3 trixie, Laravel 12, Debian 13, AMD64.
- Política Coolify **Strict**; scanners habilitados.
- Sem deploy automático neste PR.

## Test plan

- [ ] `bash docker/production/test-phase3-scripts.sh`
- [ ] Build `php-runtime` com gates embutidos
- [ ] `validate-production-php-image.sh` na imagem taggeada
- [ ] `scan-production-images.sh` nas 4 imagens (relatórios em `/root/nexshape-security/<tag>/`)
- [ ] Deploy Coolify: scanner conclui (pass ou fail explícito por CVE — não «scan could not run»)

## Pendências conhecidas (não bloqueiam revisão do diff)

- Execução real Grype/Trivy/Coolify na VPS (**evidência pós-merge**).
- CVEs distro `won't fix` (libcurl, perl/mysql client) permanecem documentados — não são mascarados no script.