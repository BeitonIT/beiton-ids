# Hace un .exe con los archivos de una carpeta dentro. Usa el compilador que ya trae Windows (.NET Framework 4).
function New-ProgramaIDS {
    param([string]$Salida, [string]$Contenido, [string]$Version, [switch]$Quitar, [switch]$Prueba)
    $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path -LiteralPath $csc)) { throw "Falta el compilador de .NET Framework 4: $csc" }
    $trabajo = Join-Path ([IO.Path]::GetTempPath()) ('beitonids-armar-' + [Guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $trabajo)
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = Join-Path $trabajo 'paquete.zip'
        [IO.Compression.ZipFile]::CreateFromDirectory($Contenido, $zip)
        $datos = Join-Path $trabajo 'Datos.cs'
        $titulo = if ($Quitar) { 'Quitar Beiton IDS' } else { 'Instalar Beiton IDS' }
        [IO.File]::WriteAllText($datos, "using System.Reflection;`n[assembly: AssemblyTitle(`"$titulo`")]`n[assembly: AssemblyProduct(`"Beiton IDS`")]`n[assembly: AssemblyCompany(`"Beiton`")]`n[assembly: AssemblyVersion(`"$Version.0`")]`n")
        $manifiesto = Join-Path $trabajo 'programa.manifest'
        $texto = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'programa.manifest'))
        if ($Prueba) { $texto = $texto.Replace('requireAdministrator', 'asInvoker') }
        [IO.File]::WriteAllText($manifiesto, $texto)
        $simbolos = @($(if ($Quitar) { 'QUITAR' }), $(if ($Prueba) { 'PRUEBA' })) -ne $null
        $argumentos = @('/nologo', '/codepage:65001', '/target:winexe', '/platform:x64', '/optimize+', '/warnaserror+', "/out:$Salida", "/win32manifest:$manifiesto",
            "/resource:$zip,paquete.zip", '/r:System.dll', '/r:System.Drawing.dll', '/r:System.Windows.Forms.dll', '/r:System.IO.Compression.dll', '/r:System.IO.Compression.FileSystem.dll')
        if ($simbolos) { $argumentos += "/define:$($simbolos -join ';')" }
        $salida = & $csc @argumentos (Join-Path $PSScriptRoot 'Instalador.cs') $datos
        if ($LASTEXITCODE -ne 0) { throw "No compiló: $($salida -join "`n")" }
    } finally { Remove-Item -LiteralPath $trabajo -Recurse -Force }
}

function New-InstaladorIDS {
    # El programa que quita va dentro del que instala.
    param([string]$Salida, [string]$Paquete, [string]$Zip, [string]$Version, [switch]$Prueba)
    $contenido = Join-Path ([IO.Path]::GetTempPath()) ('beitonids-contenido-' + [Guid]::NewGuid().ToString('N'))
    $soloQuitar = "$contenido-quitar"
    try {
        [void](New-Item -ItemType Directory -Path $soloQuitar)
        foreach ($a in 'desinstalar.ps1', 'nucleo.ps1', 'sistema.ps1') { Copy-Item -LiteralPath (Join-Path $Paquete $a) -Destination $soloQuitar }
        Copy-Item -LiteralPath $Paquete -Destination $contenido -Recurse
        # La licencia de IPBan pide que su aviso vaya con el programa.
        Copy-Item -LiteralPath (Join-Path (Split-Path $PSScriptRoot -Parent) 'TERCEROS.md') -Destination $contenido
        Copy-Item -LiteralPath $Zip -Destination (Join-Path $contenido 'IPBan-Windows-x64_4_1_0.zip')
        New-ProgramaIDS -Salida (Join-Path $contenido 'Beiton-IDS-Quitar.exe') -Contenido $soloQuitar -Version $Version -Quitar -Prueba:$Prueba
        New-ProgramaIDS -Salida $Salida -Contenido $contenido -Version $Version -Prueba:$Prueba
    } finally { foreach ($c in $contenido, $soloQuitar) { if (Test-Path -LiteralPath $c) { Remove-Item -LiteralPath $c -Recurse -Force } } }
}
