# Confirma que se puede seguir entrando con el bloqueo activo. Si nadie lo hace en 10 minutos, el bloqueo se quita solo.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
try { Confirm-Bloqueo; Write-Host 'Confirmado: el bloqueo se queda activo.' -ForegroundColor Green; exit 0 }
catch { Write-Host $_.Exception.Message -ForegroundColor Yellow; exit 1 }
