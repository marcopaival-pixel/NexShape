# Pull Request — `security/production-hardening`

## Título sugerido

**security(prod): hardening PHP/Web, dependências Laravel e digests para Coolify Strict**

## Summary

- Atualiza dependências PHP de produção (Laravel 11.57.2, Symfony 7.4.27, Guzzle, jmespath, dompdf, phpseclib).
- Endurece imagens **PHP** (digest Bookworm, `apt upgrade`, purge `-dev` com retenção de `.so` de runtime) e **Web** (`nginx:stable-alpine` 3.24, `apk upgrade`).
- Propaga digests `PHP_CLI_BASE_DIGEST` / `PHP_FPM_BASE_DIGEST` / `NGINX_BASE_DIGEST` no Compose e GitHub Actions (`linux/amd64`).
- Documenta runbooks Coolify, scanner e riscos residuais (Reverb / Laravel 11 sem backport 12.74).

**Não inclui:** alteração de `APP_KEY`, credenciais, domínio, volumes, `RUN_MIGRATIONS`, política Strict.

## Test plan

- [x] `php artisan test` (114 testes)
- [x] `npm run build`
- [x] `docker compose -f docker/compose.production.yaml config` (com env dummy)
- [x] Build local das 4 imagens (`nexshape-*:audit-test`)
- [x] Extensões PHP `gd`, `zip`, `redis`, `pdo_mysql`, … na imagem PHP
- [ ] Grype/Trivy nas 4 imagens na VPS ou CI (**pendente**)
- [ ] Scanner Coolify Strict pós-deploy (**pendente homologação**)
- [ ] Smoke login/API/fila (**pendente homologação**)

## Rollback

Ver `docs/deploy/ROLLBACK.md`. Fixar tags de imagem anteriores em `NEXSHAPE_*_IMAGE` / reverter commit; **não** usar `docker compose down -v`.

## Bloqueadores conhecidos

- Coolify: *«The scan could not run»* — `docs/security/COOLIFY_SCAN_TROUBLESHOOTING.md`
- Reverb GHSA &lt;1.14: requer Laravel 12 (fora do escopo deste PR)