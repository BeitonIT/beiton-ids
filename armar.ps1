# Junta el paquete en ..\Despliegue. Sin -Zip queda sin el motor y hay que ponerlo antes de instalar.
[CmdletBinding()]
param([string]$Zip, [string]$Destino)
$ErrorActionPreference = 'Stop'
# En PowerShell 5.1 $PSScriptRoot viene vacío dentro de param() al correr con -File.
if (-not $Destino) { $Destino = Join-Path (Split-Path $PSScriptRoot -Parent) 'Despliegue' }
. (Join-Path $PSScriptRoot 'paquete\nucleo.ps1')
$carpeta = Join-Path $Destino 'Beiton-IDS-prueba-1'
foreach ($salida in $carpeta, "$carpeta.zip") { if (Test-Path -LiteralPath $salida) { throw "Ya existe $salida. Muévelo antes de armar otro." } }
if ($Zip) { Assert-ZipIPBan $Zip ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'paquete\ipban.json')) | ConvertFrom-Json) }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'paquete') -Destination $carpeta -Recurse
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'TERCEROS.md') -Destination $carpeta
if ($Zip) { Copy-Item -LiteralPath $Zip -Destination $carpeta }
Compress-Archive -Path $carpeta -DestinationPath "$carpeta.zip"
Write-Host "Armado: $carpeta.zip$(if (-not $Zip) { ' (SIN el archivo de IPBan)' })"
