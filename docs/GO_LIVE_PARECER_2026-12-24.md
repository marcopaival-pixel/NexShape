# Parecer técnico go-live — NexShape

**Data:** 2026-12-24  
**Versão alvo:** v1.0.0 (`AppVersion`)  
**Branch de release:** `release/v1.0.0-go-live-2026-12-24`  
**Auditor:** preparação automatizada + revisão estática (sem deploy em produção)

---

## Veredito

### **NO-GO** para produção comercial ampla

**GO condicional** apenas para **homologação controlada** (beta fechado) após subir ambiente com MySQL, executar checklist completo e validar integrações externas listadas abaixo.

**Score estimado “pronto para produção”:** **~70%** — matriz rastreável até **≥90%:** [GO_LIVE_MATRIZ_PROGRESSO.md](./GO_LIVE_MATRIZ_PROGRESSO.md) (script: `scripts/homolog-score.ps1`).

---

## Evidências por ambiente

| Verificação | Local (dev auditoria) | Homologação | Produção |
|-------------|----------------------|-------------|----------|
| `php artisan test` | **PASS** — 113 testes, 345 assertions | *Pendente CI/remoto* | *Não executado* |
| `composer audit` | Falhou (SSL Windows) | **Esperado OK** no GitHub Actions | *Pendente* |
| `app:deploy:checklist --target=homologacao` | **FALHA** — MySQL offline (`127.0.0.1:3306`) | *Pendente* | — |
| `app:deploy:checklist --target=production` | **FALHA** — BD + homolog não registrada | *Pendente* | *Não autorizado* |
| `app:api:smoke` | Não executado (sem URL estável) | *Pendente* | *Não autorizado* |
| Webhook MP sandbox | Não executado (sem token/rede) | *Pendente* | *Não autorizado* |
| Finance Hub pull real | Testes PHPUnit com token mock | *Pendente* token Paiva | *Pendente* |
| SSO HUB JWT | `sso-smoke.php` disponível; testes PHPUnit | *Pendente* secret HUB homolog | *Pendente* |
| Backup/restore Spatie | Não executado | *Pendente* | *Pendente* |
| Workers + scheduler | Revisão estática OK (`routes/console.php`) | *Pendente* Supervisor | *Pendente* |
| Jornadas manuais (perfis) | Checklists em `docs/TESTE_ALUNO_CHECKLIST.md` | *Pendente* | *Não executado* |

---

## Revisão de secrets e artefatos

| Item | Resultado |
|------|-----------|
| `.env` versionado | **Não** (`.gitignore` OK) |
| `keystore.properties` / `google-services.json` | Ignorados |
| `builds/**` (APK) | Ignorados |
| Secret dev SSO em `.env.example` / testes | **Placeholder homolog** — rotacionar em produção |
| Scripts debug (`scratch_debug.php`, etc.) | Listados no `.gitignore` |
| Arquivo `docs/# AUDITORIA…` | Rascunho local — não usar como doc oficial |

**Ação:** antes do push, conferir `git diff` por tokens acidentais; nunca commitar `.env` real.

---

## Bloqueadores restantes (P0)

1. **Homologação runtime** — checklist deploy, migrations em BD real, smoke API, login web (admin/prof/paciente).
2. **Mercado Pago** — webhook assinado em sandbox + um pagamento real mínimo em homolog.
3. **Finance Hub** — `FINANCE_HUB_READ_TOKEN` alinhado com Paiva Finance; pull incremental validado.
4. **SSO Portal Central** — fluxo ponta a ponta com secret do HUB (não `dev_suite_*`).
5. **Registro de homologação aprovada** em `/admin/deploy` para liberar checklist produção.
6. **Operação** — Redis/filas, `schedule:run`, backup testado, `APP_DEBUG=false` em prod.
7. **iOS** — placeholder; comercialização “multiplataforma” depende só de Android.

---

## Itens P1 (pós-go-live ou antes se possível)

- Cobertura de testes ainda baixa vs superfície (~370 rotas admin web).
- API paciente mobile incompleta vs web (comentário em `api.php`).
- Impersonação apenas web — comunicar suporte e admins.
- Composer audit local Windows (certificado).

---

## Homologação — roteiro executável

```bash
# No servidor homolog (após deploy da branch release)
cd backend
composer install --no-dev --optimize-autoloader
php artisan migrate --force
php artisan config:cache
php artisan route:cache
php artisan test
php artisan app:deploy:checklist --target=homologacao
php artisan app:api:smoke --url=https://{HOST_HOMOLOG} --email=... --password=...
php artisan commissions:release-available --dry-run
```

**Manual:** `docs/TESTE_ALUNO_CHECKLIST.md`, `backend/docs/GO_LIVE_CHECKLIST.md` fases B–D, compra loja `/loja`, checkout assinatura, créditos IA, comissão representante, **duas empresas** (isolamento `academy_company_id`).

---

## Rollback

1. Manter release anterior em `deploy_releases` + tag git anterior.  
2. `php artisan migrate:rollback --step=N` somente se migrations desta release forem reversíveis (validar `down()`).  
3. Restaurar backup BD + `storage/app` conforme `docs/RTO_RPO_NEXSHAPE.md`.  
4. Reverter artefatos Vite `public/build` da build anterior.

---

## Documentos atualizados nesta preparação

- [API_REFERENCE_GO_LIVE.md](./API_REFERENCE_GO_LIVE.md)
- [CHANGELOG_RELEASE_2026-12-24.md](./CHANGELOG_RELEASE_2026-12-24.md)
- [STATUS_IMPLEMENTACAO_2026-12-24.md](./STATUS_IMPLEMENTACAO_2026-12-24.md)
- Referência histórica: [AUDITORIA_360_NEXSHAPE_2026-07-28.md](./AUDITORIA_360_NEXSHAPE_2026-07-28.md)

---

## Assinatura técnica

| Campo | Valor |
|-------|--------|
| **Decisão** | **NO-GO** produção até homologação com evidências |
| **Próximo gate** | Homologação Fase B aprovada + registro em `/admin/deploy` |
| **Deploy produção** | **Não realizado** — aguarda autorização explícita |