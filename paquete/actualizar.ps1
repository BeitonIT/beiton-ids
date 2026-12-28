# Busca en GitHub una versión nueva, comprueba que la firmó Beiton y la instala. La corre cada día la tarea «Beiton IDS - actualizar».
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'sistema.ps1')
. (Join-Path $PSScriptRoot 'nucleo.ps1')
try { Invoke-ActualizarIDS; exit 0 } catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
