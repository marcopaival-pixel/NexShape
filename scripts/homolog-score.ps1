# Calcula score aproximado a partir de um CSV simples (opcional).
# Uso: preencha homolog-status.csv a partir do template e execute:
#   .\scripts\homolog-score.ps1

$ErrorActionPreference = "Stop"
if (-not (Test-Path "$PSScriptRoot\homolog-status.csv")) {
    @"
id,peso,status_pct
P0-01,8,75
P0-02,5,0
P0-03,4,100
P0-04,3,75
P0-05,5,0
P0-06,8,0
P0-07,6,75
P0-08,6,75
P0-09,5,75
P0-10,4,0
P0-11,6,75
P0-12,6,0
P0-13,6,75
P0-14,4,75
P0-15,4,0
P1-01,2,75
P1-02,2,0
P1-03,2,0
P1-04,2,75
P1-05,2,0
"@ | Set-Content -Path "$PSScriptRoot\homolog-status.csv" -Encoding UTF8
    Write-Host "Criado template: scripts/homolog-status.csv — edite status_pct (0-100) e rode de novo."
    Write-Host "Nota: valores iniciais ~'codigo pronto, homolog pendente' (~70 engenharia). Score 90+ exige P0 em 100 apos homolog."
    exit 0
}

$rows = Import-Csv "$PSScriptRoot\homolog-status.csv" | Where-Object { $_.id -and $_.peso }
$totalPeso = 0
$totalPontos = 0
foreach ($r in $rows) {
    $peso = [double]$r.peso
    $pct = [double]$r.status_pct
    if ($pct -lt 0) { $pct = 0 }
    if ($pct -gt 100) { $pct = 100 }
    $totalPeso += $peso
    $totalPontos += $peso * ($pct / 100.0)
}
$score = if ($totalPeso -gt 0) { [math]::Round(100.0 * $totalPontos / $totalPeso, 1) } else { 0 }
Write-Host "Score producao (ponderado): $score%  (pontos $([math]::Round($totalPontos,1)) / $totalPeso)"
if ($score -ge 90) {
    Write-Host "Meta 90% atingida no modelo — validar P0 todos homologados na matriz."
} else {
    Write-Host "Faltam $([math]::Round(90 - $score, 1)) pontos percentuais na matriz."
}