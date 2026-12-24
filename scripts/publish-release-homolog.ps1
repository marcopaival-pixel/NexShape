# Publica branch de release e abre PR para homologacao (nao merge em main/prod).
# Requer: git + gh autenticados com permissao no repo.
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

$release = "release/v1.0.0-go-live-2026-12-24"

Write-Host "Verificando testes locais..."
Push-Location backend
php artisan test
if ($LASTEXITCODE -ne 0) { Pop-Location; exit $LASTEXITCODE }
Pop-Location

Write-Host "Push $release..."
git push -u origin $release

Write-Host "Atualizando branch homologacao (base deploy beta) a partir de origin/main..."
git fetch origin
git branch -f homologacao origin/main
git push -u origin homologacao

$bodyFile = "docs/PR_HOMOLOGACAO_2026-12-24.md"
if (-not (Test-Path $bodyFile)) {
    Write-Error "Arquivo $bodyFile nao encontrado."
}

Write-Host "Criando PR homologacao <- $release ..."
gh pr create --base homologacao --head $release `
  --title "release: v1.0.0 go-live (shop, finance hub, SSO, seguranca, Android)" `
  --body "## Summary`n`nVer docs/CHANGELOG_RELEASE_2026-12-24.md e GO_LIVE_PARECER_2026-12-24.md.`n`n## Test plan`n`n- [ ] CI verde`n- [ ] Deploy homolog + deploy:checklist`n- [ ] MP sandbox + Finance Hub + SSO`n- [ ] Nao fazer deploy prod sem autorizacao."

Write-Host "Concluido. Revise o PR na UI e execute homolog conforme GO_LIVE_MATRIZ_PROGRESSO.md."