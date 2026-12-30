# PR — Homologação HTTPS NexShape Staging

## Summary

- Ingress dedicado `nexshape-staging-1-ingress` (internal) ligando Traefik Coolify apenas a Nginx e Reverb.
- Template Traefik com BasicAuth obrigatório, redirect HTTP→HTTPS, Reverb em `/app/` (sem `/apps`).
- Scripts de reconcile do proxy, build/validação/scan de imagens PHP+Web, rollback orquestrado.
- `TRUSTED_PROXIES` validado (sem wildcard); testes PHPUnit de spoofing; testes HTTP com Traefik descartável.

## Test plan

- [x] `bash docker/staging/test-staging-ops.sh`
- [x] `bash docker/staging/test-staging-ingress.sh`
- [x] `bash docker/staging/test-staging-traefik-disposable.sh`
- [x] `vendor/bin/phpunit tests/Unit/Http/TrustedProxyHeaders*.php`
- [ ] VPS pós-merge: build imagens, scan Grype/Trivy, curls HTTPS, WS browsers, C3 túnel mobile

## VPS (manual após merge)

Ver `docs/security/STAGING_HTTPS_TRAEFIK.md` §6 e §9.

## Rollback

`docker/staging/staging-rollback-homolog-https.sh` + backup `.env.staging`.

## Acessos testadores

`docs/security/STAGING_HOMOLOG_ACCESS.md`