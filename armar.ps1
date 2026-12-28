# Hace el instalador, un solo .exe con todo dentro, y su firma, en ..\Despliegue\v<versión>. Pide el archivo oficial de IPBan ya bajado y la llave.
# Los tres archivos se suben juntos a la versión de GitHub: con ellos los equipos avisan de la versión nueva y la bajan.
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$Zip, [Parameter(Mandatory = $true)][string]$Llave, [string]$Destino)
$ErrorActionPreference = 'Stop'
# En PowerShell 5.1 $PSScriptRoot viene vacío dentro de param() al correr con -File.
if (-not $Destino) { $Destino = Join-Path (Split-Path $PSScriptRoot -Parent) 'Despliegue' }
$paquete = Join-Path $PSScriptRoot 'paquete'
. (Join-Path $paquete 'nucleo.ps1')
. (Join-Path $PSScriptRoot 'instalador\compilar.ps1')
. (Join-Path $PSScriptRoot 'instalador\firmar.ps1')
if (-not $script:LlavePublica) { throw 'Falta la llave pública en nucleo.ps1. Hazla una vez con llave.ps1.' }
$carpeta = Join-Path $Destino "v$script:VersionIDS"
if (Test-Path -LiteralPath $carpeta) { throw "Ya existe $carpeta. Muévela antes de armar otra." }
Assert-ZipIPBan $Zip ([IO.File]::ReadAllText((Join-Path $paquete 'ipban.json')) | ConvertFrom-Json)
[void](New-Item -ItemType Directory -Path $carpeta)
$salida = Join-Path $carpeta 'Beiton-IDS-Instalar.exe'
New-InstaladorIDS -Salida $salida -Paquete $paquete -Zip $Zip -Version $script:VersionIDS
New-FichaIDS $salida $script:VersionIDS $Llave $script:LlavePublica (Join-Path $paquete 'novedades.json')
$script:RutaBase = $carpeta      # que compruebe la firma sin mirar el Beiton IDS que tenga este equipo
[void](ConvertFrom-Ficha ([IO.File]::ReadAllBytes((Join-Path $carpeta 'actualizar.json'))) ([IO.File]::ReadAllText((Join-Path $carpeta 'actualizar.firma'))))
Write-Host "Armado y firmado en $carpeta"
Write-Host "SHA-256: $((Get-FileHash -LiteralPath $salida -Algorithm SHA256).Hash.ToLower())"
