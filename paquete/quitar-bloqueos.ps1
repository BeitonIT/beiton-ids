# EMERGENCIA. Quita todos los bloqueos y deja el servicio apagado, también después de reiniciar. No usa la red.
# Con -VolverAObservar enciende de nuevo el servicio, sin bloquear.
[CmdletBinding()]
param([switch]$VolverAObservar)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
try {
    if ($VolverAObservar) { Resume-Observacion; Write-Host 'El servicio corre en modo de observación: no bloquea a nadie.' -ForegroundColor Green; exit 0 }
    Clear-Bloqueos
    Write-Host 'Listo: no queda ningún bloqueo de Beiton IDS y el servicio está apagado.' -ForegroundColor Green
    exit 0
} catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
