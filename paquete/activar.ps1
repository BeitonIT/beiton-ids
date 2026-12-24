# Activa el bloqueo con la lista de redes seguras instalada. También aplica los cambios a esa lista.
[CmdletBinding()]
param([int]$MinutosBloqueo = 60, [int]$Intentos = 5, [switch]$Confirmo, [string]$MiDireccion)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
try {
    Enable-Bloqueo -MinutosBloqueo $MinutosBloqueo -Intentos $Intentos -Confirmo:$Confirmo -MiDireccion $MiDireccion
    Write-Host "Bloqueo activo: $Intentos intentos fallidos, $MinutosBloqueo minutos. IPBan lo aplica en unos 15 segundos." -ForegroundColor Green
    if (Read-PorConfirmar) { Write-Host 'Comprueba desde otra ventana que puedes entrar y corre confirmar.ps1. Si nadie confirma en 10 minutos, el bloqueo se quita solo.' -ForegroundColor Yellow }
    exit 0
} catch { Write-Host $_.Exception.Message -ForegroundColor Yellow; exit 1 }
