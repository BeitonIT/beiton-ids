# Muestra cómo está Beiton IDS. No cambia nada. Sale con 1 si hay algo que atender.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
try {
    if (-not (Test-SisAdministrador)) { throw 'Abre PowerShell como administrador.' }
    $e = Get-EstadoIDS
    Write-Host "Modo:       $($e.Modo)"
    if ($e.Version) { Write-Host "IPBan:      $($e.Version)" }
    if ($e.Servicio) { Write-Host "Servicio:   $($e.Servicio.Estado), inicio $($e.Servicio.Inicio), memoria $($e.Servicio.MemoriaMB) MB, CPU $($e.Servicio.CpuSegundos) s" }
    Write-Host "Reglas:     $($e.Reglas.Count)"
    Write-Host "Bloqueadas: $($e.Bloqueadas.Count)"
    $e.Bloqueadas | ForEach-Object { Write-Host "  $_" }
    if ($e.Problemas) { $e.Problemas | ForEach-Object { Write-Host "ATENCIÓN: $_" -ForegroundColor Yellow }; exit 1 }
    Write-Host 'Sin problemas.' -ForegroundColor Green
    exit 0
} catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
