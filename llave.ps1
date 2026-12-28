# Una sola vez: hace la llave con la que se firman las versiones y pone su mitad pública en paquete\nucleo.ps1.
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$Llave)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'instalador\firmar.ps1')
$nucleo = Join-Path $PSScriptRoot 'paquete\nucleo.ps1'
$texto = [IO.File]::ReadAllText($nucleo)
if (-not $texto.Contains("`$script:LlavePublica = ''")) { throw 'nucleo.ps1 ya tiene una llave. Cambiarla deja a los equipos instalados sin actualizaciones.' }
if ([IO.Path]::GetFullPath($Llave).StartsWith($PSScriptRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'La llave no se guarda dentro del repo.' }
$publica = New-LlaveIDS $Llave
[IO.File]::WriteAllText($nucleo, $texto.Replace("`$script:LlavePublica = ''", "`$script:LlavePublica = '$publica'"), (New-Object Text.UTF8Encoding $true))
Write-Host "Llave guardada en $Llave. Solo la abre esta cuenta de Windows en este equipo."
