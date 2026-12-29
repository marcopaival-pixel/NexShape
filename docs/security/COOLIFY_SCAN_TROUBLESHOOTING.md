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
   # Relatórios completos (sem truncar):
   ls -la /root/nexshape-security/<tag>/
   cat /root/nexshape-security/<tag>/summary.txt
   # Campos úteis no summary (2026-12-29+):
   #   vulnerability_policy_failures=N   (contagem Grype/Trivy reprovados)
   #   operational_failure_events=N      (SBOM, parse, tabela Grype, Trivy op)
   #   trivy_cache_dir=...               (cache DB — um download por execução)
   ```
   Cache Trivy opcional persistente entre tags:
   ```bash
   export NEXSHAPE_TRIVY_CACHE_DIR=/var/cache/nexshape/trivy
   # Só reutilizar DB sem redownload (CI rápido) se apropriado:
   # export NEXSHAPE_TRIVY_SKIP_DB_UPDATE=1
   ```
5. **Classificar a falha** (não misturar categorias):

| Fase | Sintoma no log | Evidência |
|------|----------------|-----------|
| Acesso à imagem | `image not found`, `pull access denied` | `docker image inspect nexshape-production-php:<tag>` |
| SBOM (Syft) | timeout/OOM, JSON vazio | `.../sbom.cyclonedx.json` ausente ou inválido em `/root/nexshape-security/<tag>/` |
| Grype no SBOM | erro de parse, DB download | `grype.json` ausente; `scanner-versions.txt` |
| Trivy direto | DB/registry | `trivy.json` ausente |
| Reprovação Strict | lista CVE, exit 2 do script | `grype.txt` / `trivy.txt` com achados HIGH+ |

6. Comparar com host:
   ```bash
   # Backend docker (padrão se CLI não instalado):
   NEXSHAPE_SCANNER_BACKEND=docker NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh
   echo $?   # 0=OK, 1=operacional, 2=política
   ```
7. Se manual OK e Coolify falha: **Redeploy** após `docker builder prune` (apenas cache, **não** `-v`).
8. Atualizar Coolify para último patch **4.7.x** se changelog mencionar security scanner fix.
9. Alternativa operacional: publicar imagens via GHCR (workflow `docker-production.yml`) e `NEXSHAPE_PULL_POLICY=always` + tags imutáveis — o scan às vezes estabiliza com pull em vez de build paralelo.

## Bugs corrigidos no `scan-production-images.sh` (2026-12-29)

| Sintoma | Causa | Correção |
|---------|--------|----------|
| `IndexError: list index out of range` ao processar **Redis** (ou qualquer imagem) | `grype_json_to_table` assumia `fix.versions[0]` sempre presente | `fix.versions` vazio → `n/a` |
| `vulnerability_failures=1` com **duas** imagens reprovadas | Campo era booleano `VULN_EXIT` | `vulnerability_policy_failures` conta reprovações |
| Falha na geração `grype.txt` podia abortar o run sem classificação operacional | Python sem tratamento no caller | Retorno 1 → `operational_failure_events++` |
| Trivy baixava DB várias vezes (4 imagens × 3 invocações) | Sem cache compartilhado | `ensure_trivy_vulnerability_db` + `--skip-db-update` + mount cache |

Testes: `bash docker/production/test-phase3-scripts.sh` (inclui cenários acima).

## Status investigação «scan could not run»

| Etapa | Estado |
|-------|--------|
| Script VPS alinhado (SBOM integral, 4 imagens, sem `\|\| true`) | **Implementado** no repositório |
| Bugs de relatório / contadores / cache Trivy | **Corrigido** — ver tabela acima |
| Reprodução no painel Coolify com log completo | **Pendente** — necessário deploy de teste |
| Declarar problema resolvido | **Não** — aguarda teste real Coolify |

## O que **não** fazer

- Desativar scanner ou baixar política Strict.
- `docker compose down -v` ou prune de volumes MySQL/Redis.
- Ignorar CVE em massa sem evidência de não aplicabilidade.

## Critério de sucesso

- Mensagem de deploy: scanner concluído **sem** bloqueio, ou bloqueio **explícito** por CVE (tratar com [SECURITY_REMEDIATION.md](./SECURITY_REMEDIATION.md) / [PHP_WEB_REMEDIATION.md](./PHP_WEB_REMEDIATION.md)).
- Healthchecks verdes + smoke test HTTP.