# Validação local — Hardening Fase 3 (correções pós-PR #5)

**Branch de trabalho:** `fix/production-hardening-phase3-validation`  
**Referência merge:** commit `b4965b5738d18297649be86a8021dce092956485` (PR #5).

Este documento separa o que já pode ser validado **nesta máquina / CI** do que depende da **VPS** ou do **Coolify**.

---

## Implementação (repositório)

| Item | Estado |
|------|--------|
| Dockerfile: purge `curl` sem `\|\| true`, gates `ext-curl` + `libcurl` | **Implementado** |
| `install-php-extensions.sh`: purge condicional, `ldd`, sem mascarar `apt-get` | **Implementado** |
| `scan-production-images.sh`: SBOM integral, Grype+Trivy, resumo, digests fixados | **Implementado** |
| `validate-build-arch.sh` / `validate-production-php-image.sh` fail-fast | **Implementado** |
| `test-phase3-scripts.sh` | **Implementado** |

---

## Testes locais (automáticos)

```bash
# Sintaxe + ShellCheck (se instalado) + mocks leves do scan
bash docker/production/test-phase3-scripts.sh
```

| Cenário | Como validar | Estado neste ambiente |
|---------|----------------|------------------------|
| Sintaxe `bash -n` | `test-phase3-scripts.sh` | **Executar antes do PR** |
| Imagens ausentes → saída ≠ 0 | mock no test script | **Executar antes do PR** |
| Integridade SBOM | mock JSON no test script | **Executar antes do PR** |
| Build imagem PHP + `nexshape-validate-build-arch.sh` | `docker build --target php-runtime -t nexshape-php:phase3-validate .` | **Executado** (2026-12-29, amd64) |
| `validate-production-php-image.sh` na tag local | script host + gates embutidos | **Parcial** — gates embutidos + `artisan` OK via `docker run` |
| Grype/Trivy 4 imagens reais | `scan-production-images.sh` na VPS | **Pendente VPS** |
| Coolify Strict pós-deploy | log deploy completo | **Pendente Coolify** |

> Não marcar como concluído o que ainda não foi executado no ambiente alvo.

---

## Testes VPS (checklist)

1. Tag única: `export NEXSHAPE_IMAGE_TAG=<tag>`
2. Build compose produção (4 imagens, `linux/amd64`).
3. `bash docker/production/validate-production-php-image.sh nexshape-production-php:<tag>`
4. `NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh`
5. Revisar `/root/nexshape-security/<tag>/summary.txt` e `scanner-diff.txt` por imagem.
6. Deploy Coolify (sem alterar Strict); capturar log do scanner.

---

## Homologação / produção

| Ambiente | Estado |
|----------|--------|
| Homologação | **Pendente** — após VPS |
| Produção | **Pendente** — após homologação + backups verificados |

Restrições mantidas: `RUN_MIGRATIONS=false`, sem prune de volumes, sem alteração de `APP_KEY`/credenciais/domínio.