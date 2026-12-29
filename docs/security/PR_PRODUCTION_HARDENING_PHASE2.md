# Pull Request — security/production-hardening-phase2

## Summary

- **Nginx:** remove pacote `curl` após `apk upgrade` (elimina 15 High do cURL 8.23.0-r0); healthcheck `wget` / `/up` preservado.
- **PHP-FPM:** Debian **trixie** (PHP 8.3.38), digest fixado, `gosu` reconstruído com Go 1.26, purge de toolchain/`‑dev` no runtime.
- **Laravel 12.78.0** e dependências (Reverb 1.15, Pulse 1.12, Livewire 4.4, Sanctum, Sentry, openai-php 0.22) — `composer audit --no-dev` zerado.
- **PSR-4:** `AiUsageCard.php` (renomeio case-sensitive para Linux).
- **Documentação** em `docs/security/PRODUCTION_HARDENING_PHASE2.md` com matriz, MySQL ELSA/FIPS, Coolify, rollback.
- **MySQL / Redis:** sem mudança de Dockerfile nesta fase (Redis aprovado; MySQL re-scan pendente na VPS).

## Test plan

- [x] `php artisan test` (114 testes)
- [x] `composer validate --strict` / `composer audit --no-dev` / `composer install --no-dev`
- [x] Build local `php-runtime` e `nginx-runtime`
- [ ] Grype/Trivy nas 4 imagens na VPS (commit tag `NEXSHAPE_IMAGE_TAG`)
- [ ] Coolify Strict — scanner deve **executar** (não `The scan could not run`)
- [ ] Smoke: `/up`, login, filas, backup lógico (homologação)
- [ ] Checklist [PRODUCAO_BACKUP_E_LIBERACAO.md](./PRODUCAO_BACKUP_E_LIBERACAO.md)

## Restrições respeitadas

Sem alteração de `APP_KEY`, domínio, volumes, migrations na VPS (`RUN_MIGRATIONS=false`), deploy automático ou prune de volumes.

## Bloqueadores conhecidos pós-merge

MySQL advisories ELSA/FIPS, scanner Coolify integrado e E2E na VPS — **não** declarar go-live até validação explícita.