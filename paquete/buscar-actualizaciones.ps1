# Busca en GitHub si hay una versión nueva y deja anotado qué trae. No instala nada: eso lo decide quien administra, en el panel.
# La corre cada día la tarea «Beiton IDS - buscar actualizaciones».
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
try {
    if (-not (Test-AvisaVersion)) { exit 0 }
    $nueva = Find-ActualizacionIDS
    Write-Host $(if ($nueva) { "Hay una actualización disponible: $($nueva.Version)`n$($nueva.Mejoras)" } else { 'Ya está la última versión.' })
    exit 0
} catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
