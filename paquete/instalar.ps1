# Instala Beiton IDS en modo de observación: registra los intentos fallidos y no bloquea a nadie.
# Si ya está instalado, solo actualiza los programas: no toca bloqueos, ajustes ni redes seguras.
[CmdletBinding()]
param([string]$Zip, [string]$Redes, [switch]$TengoOtraEntrada, [string]$MiDireccion, [switch]$SoloActualizar)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
if (-not $Zip) { $Zip = Join-Path $PSScriptRoot 'IPBan-Windows-x64_4_1_0.zip' }
if (-not $Redes) { $Redes = Join-Path $PSScriptRoot 'redes-seguras.txt' }
try {
    if (Test-SisAdministrador) {
        if (Read-Estado) { Update-IDS $PSScriptRoot; Write-Host "Actualizado a $script:VersionIDS. La configuración y las redes seguras siguen igual." -ForegroundColor Green; exit 0 }
    }
    if ($SoloActualizar) { throw 'Beiton IDS no está instalado en este equipo, o faltan permisos de administrador.' }
    Install-IDS -Paquete $PSScriptRoot -Zip $Zip -Redes $Redes -TengoOtraEntrada:$TengoOtraEntrada -MiDireccion $MiDireccion
    Write-Host 'Instalado en modo de observación: registra los intentos y no bloquea a nadie.' -ForegroundColor Green
    Write-Host "Las herramientas quedaron en $((Get-Rutas).Herramientas)"
    exit 0
} catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
