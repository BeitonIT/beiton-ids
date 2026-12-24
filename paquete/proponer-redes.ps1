# Escribe una lista de redes seguras para empezar: la red de este equipo y la dirección desde la que estás conectado.
# No cambia nada. Sale con 3 si no se pudo saber desde dónde estás conectado.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
try {
    Get-RedesPropuestas | ForEach-Object { Write-Host $_ }
    if ((Get-SisMiSesion).Tipo -eq 'Desconocida') { exit 3 }
    exit 0
} catch { Write-Host $_.Exception.Message; exit 1 }
