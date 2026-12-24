# Hace el instalador, un solo .exe con todo dentro, en ..\Despliegue. Pide el archivo oficial de IPBan ya bajado.
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$Zip, [string]$Destino)
$ErrorActionPreference = 'Stop'
# En PowerShell 5.1 $PSScriptRoot viene vacío dentro de param() al correr con -File.
if (-not $Destino) { $Destino = Join-Path (Split-Path $PSScriptRoot -Parent) 'Despliegue' }
$paquete = Join-Path $PSScriptRoot 'paquete'
. (Join-Path $paquete 'nucleo.ps1')
. (Join-Path $PSScriptRoot 'instalador\compilar.ps1')
$salida = Join-Path $Destino "Beiton-IDS-Instalar-$script:VersionIDS.exe"
if (Test-Path -LiteralPath $salida) { throw "Ya existe $salida. Muévelo antes de armar otro." }
Assert-ZipIPBan $Zip ([IO.File]::ReadAllText((Join-Path $paquete 'ipban.json')) | ConvertFrom-Json)
New-InstaladorIDS -Salida $salida -Paquete $paquete -Zip $Zip -Version $script:VersionIDS
Write-Host "Armado: $salida"
Write-Host "SHA-256: $((Get-FileHash -LiteralPath $salida -Algorithm SHA256).Hash.ToLower())"
