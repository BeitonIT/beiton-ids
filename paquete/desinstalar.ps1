# Quita todo: servicio, reglas del firewall, carpeta, y regresa la auditoría de Windows como estaba.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
Set-Location -LiteralPath "$env:SystemDrive\"
try {
    Uninstall-IDS
    Write-Host 'Beiton IDS quedó quitado por completo.' -ForegroundColor Green
    exit 0
} catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
