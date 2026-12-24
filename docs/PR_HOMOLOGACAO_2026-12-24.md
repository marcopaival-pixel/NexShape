# PR — Release go-live → homologação

**Head:** `release/v1.0.0-go-live-2026-12-24`  
**Base sugerida:** `homologacao` (criar a partir de `main` se não existir)  
**Não fazer merge em `main` nem deploy em produção** sem autorização.

## Título sugerido

```
release: v1.0.0 go-live (shop, finance hub, SSO, segurança, Android)
```

## Corpo do PR (copiar para `gh pr create`)

```markdown
## Summary

- Loja pública `/loja`, admin shop e API mobile de catálogo.
- Finance Hub M2M read-only (`/api/v1/finance/*`).
- SSO Portal Central (JWT) + scripts de smoke.
- Endurecimento de segurança: rate limits auth API, masking `SystemError`, tenant na API profissional.
- Android 1.8.1 (nutrição, comunidade, créditos IA, deep link senha).
- Documentação go-live: API_REFERENCE, parecer NO-GO, matriz 90%, changelog.
- CI: `composer audit` no backend.

## Test plan

- [ ] CI Backend: `php artisan test` + `composer audit` + `npm run build`
- [ ] Deploy branch em servidor **homologação** (não prod)
- [ ] `php artisan migrate --force` + `app:deploy:checklist --target=homologacao`
- [ ] `app:api:smoke --url=https://{HOST_HOMOLOG}`
- [ ] MP sandbox: pagamento + webhook
- [ ] Finance Hub: pull com `FINANCE_HUB_READ_TOKEN` homolog
- [ ] SSO: `php scripts/sso-smoke.php` contra homolog
- [ ] Loja: pedido teste `/loja`
- [ ] `docs/TESTE_ALUNO_CHECKLIST.md` (amostra)
- [ ] Registrar homolog aprovada em `/admin/deploy`
- [ ] Atualizar `scripts/homolog-status.csv` + meta score ≥ 90% (`homolog-score.ps1`)

## Referências

- [CHANGELOG_RELEASE_2026-12-24.md](./CHANGELOG_RELEASE_2026-12-24.md)
- [GO_LIVE_PARECER_2026-12-24.md](./GO_LIVE_PARECER_2026-12-24.md)
- [GO_LIVE_MATRIZ_PROGRESSO.md](./GO_LIVE_MATRIZ_PROGRESSO.md)
```

## Repositório remoto canônico

**GitHub:** [marcopaival-pixel/NexShape](https://github.com/marcopaival-pixel/NexShape)  
Branch padrão no remoto hoje: `MAPL_0008` (não `main`).  
Remote local: `NexShape` → `https://github.com/marcopaival-pixel/NexShape.git`  
(`origin` ainda aponta para `ProjetoAcademia` — use `NexShape` para publicar go-live.)

## Comandos (conta com permissão no repositório)

```powershell
cd C:\Projetos\NexShape

# Publicar main mergeada no NexShape (escolha uma)
git push NexShape main:main          # cria/atualiza branch main no NexShape
# ou alinhar à branch padrão atual do repo:
git push NexShape main:MAPL_0008

# 1) Publicar release (opcional)
git push -u NexShape release/v1.0.0-go-live-2026-12-24

# 2) Criar/atualizar branch homologacao (base de deploy beta)
git fetch origin
git branch -f homologacao origin/main
git push -u origin homologacao

# 3) Abrir PR (homologacao <- release)
gh pr create --base homologacao --head release/v1.0.0-go-live-2026-12-24 `
  --title "release: v1.0.0 go-live (shop, finance hub, SSO, segurança, Android)" `
  --body-file docs/PR_HOMOLOGACAO_2026-12-24.md
```

> Se `gh` não aceitar `--body-file` com markdown completo, use o bloco Summary/Test plan acima em `--body` ou cole na UI do GitHub.

## Erro conhecido (2026-12-24)

Push com usuário `7maiv` retornou **403** em `marcopaival-pixel/NexShape` e `ProjetoAcademia`.  
Solução: `gh auth login` com conta **marcopaival-pixel** (ou colaborador com write), ou Connect GitHub no Cursor com acesso ao repo NexShape.