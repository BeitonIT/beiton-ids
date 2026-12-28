# La firma de cada versión. La llave se guarda cifrada con la cuenta de Windows de quien publica y nunca va al repo ni a GitHub.
Add-Type -AssemblyName System.Security

function New-LlaveIDS([string]$Llave) {
    # Hace la llave y devuelve la mitad pública, la que va en nucleo.ps1.
    if (Test-Path -LiteralPath $Llave) { throw "Ya existe $Llave. Con otra llave, los equipos instalados no aceptarían las versiones nuevas." }
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider 3072
    try {
        $rsa.PersistKeyInCsp = $false
        $cifrada = [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($rsa.ToXmlString($true)), $null, 'CurrentUser')
        [IO.File]::WriteAllBytes($Llave, $cifrada)
        $rsa.ToXmlString($false)
    } finally { $rsa.Dispose() }
}

function New-FichaIDS([string]$Instalador, [string]$Version, [string]$Llave, [string]$LlavePublica, [string]$Novedades) {
    # Deja actualizar.json y actualizar.firma junto al instalador.
    $carpeta = Split-Path $Instalador
    # Se rehace la lista: PowerShell 5.1 guarda mal la que devuelve ConvertFrom-Json.
    $lista = [object[]]@([IO.File]::ReadAllText($Novedades) | ConvertFrom-Json | ForEach-Object { $_ } | ForEach-Object { [ordered]@{ version = "$($_.version)"; mejoras = [string[]]@($_.mejoras) } })
    if (-not @($lista | Where-Object { $_.version -eq $Version -and @($_.mejoras).Count }).Count) { throw "Faltan las mejoras de la $Version en novedades.json: es lo que se le muestra a la gente." }
    $ficha = [ordered]@{ producto = 'Beiton IDS'; version = $Version; bytes = (Get-Item -LiteralPath $Instalador).Length; sha256 = (Get-FileHash -LiteralPath $Instalador -Algorithm SHA256).Hash.ToLower(); novedades = $lista }
    $datos = [Text.Encoding]::UTF8.GetBytes(($ficha | ConvertTo-Json -Compress -Depth 5))
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.PersistKeyInCsp = $false
        $rsa.FromXmlString([Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($Llave), $null, 'CurrentUser')))
        if ($rsa.ToXmlString($false) -cne $LlavePublica) { throw 'La llave no es la pareja de la que lleva nucleo.ps1: los equipos rechazarían esta versión.' }
        $firma = [Convert]::ToBase64String($rsa.SignData($datos, 'SHA256'))
    } finally { $rsa.Dispose() }
    [IO.File]::WriteAllBytes((Join-Path $carpeta 'actualizar.json'), $datos)
    [IO.File]::WriteAllText((Join-Path $carpeta 'actualizar.firma'), $firma)
}
