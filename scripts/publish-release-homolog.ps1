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

$remote = "NexShape"
if (-not (git remote get-url $remote 2>$null)) {
    Write-Error "Remote '$remote' nao configurado. Esperado: https://github.com/marcopaival-pixel/NexShape.git"
}

Write-Host "Push $release para $remote..."
git push -u $remote $release

Write-Host "Push main para $remote (go-live merge)..."
git push $remote main:main

Write-Host "Atualizando branch homologacao (base deploy beta) a partir de main local..."
git branch -f homologacao main
git push -u $remote homologacao:homologacao 2>$null

$bodyFile = "docs/PR_HOMOLOGACAO_2026-12-24.md"
if (-not (Test-Path $bodyFile)) {
    Write-Error "Arquivo $bodyFile nao encontrado."
}

Write-Host "Criando PR homologacao <- $release ..."
gh pr create --base homologacao --head $release `
  --title "release: v1.0.0 go-live (shop, finance hub, SSO, seguranca, Android)" `
  --body "## Summary`n`nVer docs/CHANGELOG_RELEASE_2026-12-24.md e GO_LIVE_PARECER_2026-12-24.md.`n`n## Test plan`n`n- [ ] CI verde`n- [ ] Deploy homolog + deploy:checklist`n- [ ] MP sandbox + Finance Hub + SSO`n- [ ] Nao fazer deploy prod sem autorizacao."

Write-Host "Concluido. Revise o PR na UI e execute homolog conforme GO_LIVE_MATRIZ_PROGRESSO.md."