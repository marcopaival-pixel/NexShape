# Coolify — «Deploy blocked: The scan could not run»

**Contexto:** Coolify **4.7.13**, política **Strict**, Compose `docker/compose.production.yaml`, quatro imagens custom (`php`, `web`, `mysql`, `redis`).

## Sintoma

- Grype/Syft **manuais** na VPS concluem com sucesso nas imagens taggeadas.
- O deploy Coolify termina com: **`Deploy blocked: The scan could not run.`** (sem relatório JSON de vulnerabilidades).

Isto é distinto de **«Deploy blocked»** por CVE acima do limiar (nesse caso o scanner **corre** e lista achados).

## Causas prováveis (ordenadas)

1. **Timeout ou memória** ao escanear várias imagens grandes na mesma pipeline (PHP vendor + assets Vite + Nginx public).
2. **Build parcial** — algum serviço do Compose não terminou `build`/`pull` antes do job de scan (worker reutiliza `NEXSHAPE_PHP_IMAGE` mas `mysql`/`redis` têm Dockerfile próprio).
3. **Registry / digest** — tag `:local` ou imagem intermediária ausente no host do scanner.
4. **Versão Coolify / motor Trivy-Grype** divergente do CLI manual (bug conhecido em alguns 4.7.x quando SBOM &gt; limite).
5. **Permissões Docker** do usuário `coolify` ao acessar imagens recém-buildadas.
6. **Docker 29 + Compose 5.8** — imagens com attestations/manifest lists do BuildKit: o job integrado pode falhar ao resolver a tag enquanto `grype nexshape-production-php:<tag>` no host funciona. Mitigação: push GHCR + pull explícito antes do scan, ou tag única `linux/amd64` sem attestation no workflow (`provenance: false` no build-push-action) **somente** se o log Coolify citar erro OCI/attestation.

## Checklist VPS (sem alterar política Strict)

1. **Coolify → recurso NexShape → Deployments:** abrir log completo; procurar `scan`, `grype`, `trivy`, `OCI`, `timeout`.
2. Confirmar **quatro** imagens com a mesma tag `NEXSHAPE_IMAGE_TAG`:
   - `nexshape-production-php:<tag>`
   - `nexshape-production-web:<tag>`
   - `nexshape-production-mysql:<tag>`
   - `nexshape-production-redis:<tag>`
3. No host SSH:
   ```bash
   docker images | grep nexshape-production
   docker inspect nexshape-production-php:<tag> --format '{{.Id}}'
   ```
4. Reproduzir scan como o Coolify (ajustar tag):
   ```bash
   NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh
   # ou manual:
   grype nexshape-production-web:<tag> -o json | head
   syft nexshape-production-php:<tag> -o cyclonedx-json | head
   ```
5. Se manual OK e Coolify falha: **Redeploy** após `docker builder prune` (apenas cache, **não** `-v`).
6. Atualizar Coolify para último patch **4.7.x** se changelog mencionar security scanner fix.
7. Alternativa operacional: publicar imagens via GHCR (workflow `docker-production.yml`) e `NEXSHAPE_PULL_POLICY=always` + tags imutáveis — o scan às vezes estabiliza com pull em vez de build paralelo.

## O que **não** fazer

- Desativar scanner ou baixar política Strict.
- `docker compose down -v` ou prune de volumes MySQL/Redis.
- Ignorar CVE em massa sem evidência de não aplicabilidade.

## Critério de sucesso

- Mensagem de deploy: scanner concluído **sem** bloqueio, ou bloqueio **explícito** por CVE (tratar com [SECURITY_REMEDIATION.md](./SECURITY_REMEDIATION.md) / [PHP_WEB_REMEDIATION.md](./PHP_WEB_REMEDIATION.md)).
- Healthchecks verdes + smoke test HTTP.