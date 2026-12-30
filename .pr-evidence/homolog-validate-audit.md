# Auditoria validador HTTPS homolog — causa raiz e correções

## Causa raiz (exit 4 na VPS)

- `validate-staging-homolog-build.sh` lia `public/build/manifest.json` com `grep` + `sed` na linha que contém `resources/js/echo.js`.
- Em manifests reais do Vite, essa string aparece primeiro em `dynamicImports` (uma linha sem `file`).
- O `sed` não encontrava `"file":"..."` na mesma linha → `rel` vazio → **exit 4**.
- Confirmação na VPS: `python3 json.load` no manifest real resolve `assets/echo-Dae7MIBr.js` com exit 0.

## Correções

| Área | Antes | Depois |
|------|--------|--------|
| Manifest Vite | grep/sed no container | `json.load` via `homolog_validate_lib.py` no host |
| Nomenclatura | `MANIFEST_APP` = build; `.vite` como “Vite” | `MANIFEST_VITE_BUILD`, `MANIFEST_PWA`, meta `.vite` opcional |
| Echo asset PHP | opcional (só web obrigatório) | obrigatório nas duas imagens + hash igual |
| Assets manifest | não validados | todos os `file` do manifest com paridade PHP/Web |
| Reverb | host em qualquer `*.js` | só no bundle echo: wsHost, ws/wssPort, forceTLS, wss, chave |
| Loopback | qualquer `localhost` no asset | wsHost/host/URL `ws(s)://` loopback; libs com `http://localhost` OK |
| Docker | confusão ausência vs operacional | exit 2 ausente; mensagens `operational_fail` explícitas |

## Testes

- `test_homolog_validate_lib.py`: JSON multilinha, minificado, dynamicImports, JSON inválido, file ausente, path traversal, Reverb/TLS, loopback.
- `test-staging-homolog-validate.sh`: mock Docker — cenários negativos listados no pedido + falha operacional.
- `test-staging-homolog-validate-integration.sh`: imagens Alpine reais no CI.

## Imagens `staging-https-1` (reutilizar, sem rebuild)

SHA256 documentados em `docs/security/STAGING_HTTPS_TRAEFIK.md` §9.1 (caminhos corrigidos):

- Vite build: `33c508319ad3276ceac3ef1a95720e08b174f0a75cdc2c7dd420cec49a6e4fda`
- PWA: `20c32954b1b27a00a3510b6972bbc6361a027988025162f57c510397650ea885`
- Echo: `50e615e32c87c1f44718ac6cdd4f1d3ca3f38147bb7c9a40e6b558a3261f1baf`

## PR #24 — Reverb portas string + exit codes + POSIX sh

- **Causa**: validação Reverb usava substring `wsPort:443` numérica; build real minifica `wsPort:"443"`. Regex também ignorava bloco efetivo vs defaults Pusher (`wsPort:80`).
- **Correções**: `extract_effective_reverb_regions` + portas após `wsHost`; `if ! python` → captura `reverb_rc`/`loop_rc`; `shopt` → `[ -f ]` no Ash; assets vazios → fail explícito.
- **Testes**: +9 casos unitários; regressão mock (string ports, 4430, assets vazio, rc 11 funcional, BusyBox); integração Dockerfiles produção (`test-staging-homolog-validate-production-integration.sh`).

## Base

- PR #22 merge na main: `bb2ccd61209a23a48da8ecdd6455cccfe2447095`
- PR #23 merge na main: `83ec80418a2b8ea30ea8b3f195cac5e482918fd3`