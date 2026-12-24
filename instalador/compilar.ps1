# Hace los .exe con el compilador que ya trae Windows (.NET Framework 4).
function New-IconoIDS([string]$Ruta) {
    # Un escudo con palomita, dibujado aquí para no depender de un archivo de fuera.
    Add-Type -AssemblyName System.Drawing
    $imagenes = foreach ($lado in 16, 24, 32, 48, 256) {
        $b = New-Object Drawing.Bitmap $lado, $lado
        $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'
        $p = { param($x, $y) New-Object Drawing.PointF ([single]($x * $lado)), ([single]($y * $lado)) }
        $escudo = New-Object Drawing.Drawing2D.GraphicsPath
        $escudo.AddLines([Drawing.PointF[]]@((& $p 0.5 0.03), (& $p 0.92 0.17), (& $p 0.92 0.5)))
        $escudo.AddBezier((& $p 0.92 0.5), (& $p 0.92 0.75), (& $p 0.72 0.9), (& $p 0.5 0.98))
        $escudo.AddBezier((& $p 0.5 0.98), (& $p 0.28 0.9), (& $p 0.08 0.75), (& $p 0.08 0.5))
        $escudo.AddLine((& $p 0.08 0.5), (& $p 0.08 0.17)); $escudo.CloseFigure()
        $fondo = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(28, 92, 140)); $g.FillPath($fondo, $escudo)
        $pluma = New-Object Drawing.Pen ([Drawing.Color]::White), ([single]($lado * 0.1)); $pluma.StartCap = $pluma.EndCap = 'Round'; $pluma.LineJoin = 'Round'
        $g.DrawLines($pluma, [Drawing.PointF[]]@((& $p 0.29 0.5), (& $p 0.45 0.66), (& $p 0.72 0.34)))
        $m = New-Object IO.MemoryStream; $b.Save($m, [Drawing.Imaging.ImageFormat]::Png)
        foreach ($x in $pluma, $fondo, $escudo, $g, $b) { $x.Dispose() }
        [pscustomobject]@{ Lado = $lado; Datos = $m.ToArray() }
    }
    $f = New-Object IO.BinaryWriter ([IO.File]::Create($Ruta))
    try {
        $f.Write([uint16]0); $f.Write([uint16]1); $f.Write([uint16]$imagenes.Count)
        $lugar = 6 + 16 * $imagenes.Count
        foreach ($i in $imagenes) {
            $f.Write([byte]($i.Lado % 256)); $f.Write([byte]($i.Lado % 256)); $f.Write([uint16]0); $f.Write([uint16]1); $f.Write([uint16]32)
            $f.Write([uint32]$i.Datos.Length); $f.Write([uint32]$lugar); $lugar += $i.Datos.Length
        }
        foreach ($i in $imagenes) { $f.Write($i.Datos) }
    } finally { $f.Dispose() }
}

function New-ProgramaIDS {
    # -Recursos: nombre dentro del programa = archivo.
    param([string]$Salida, [string]$Titulo, [string[]]$Codigo, [hashtable]$Recursos, [string]$Version, [string[]]$Simbolos = @(), [switch]$Prueba)
    $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path -LiteralPath $csc)) { throw "Falta el compilador de .NET Framework 4: $csc" }
    $trabajo = Join-Path ([IO.Path]::GetTempPath()) ('beitonids-armar-' + [Guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $trabajo)
    try {
        $datos = Join-Path $trabajo 'Datos.cs'
        [IO.File]::WriteAllText($datos, "using System.Reflection;`n[assembly: AssemblyTitle(`"$Titulo`")]`n[assembly: AssemblyProduct(`"Beiton IDS`")]`n[assembly: AssemblyCompany(`"Beiton`")]`n[assembly: AssemblyVersion(`"$Version.0`")]`n")
        $manifiesto = Join-Path $trabajo 'programa.manifest'
        $texto = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'programa.manifest'))
        if ($Prueba) { $texto = $texto.Replace('requireAdministrator', 'asInvoker'); $Simbolos += 'PRUEBA' }
        [IO.File]::WriteAllText($manifiesto, $texto)
        $icono = Join-Path $trabajo 'icono.ico'; New-IconoIDS $icono
        # El diseño lo comparten todas las ventanas.
        $diseno = Join-Path (Split-Path $PSScriptRoot -Parent) 'diseno'
        $Codigo += Join-Path $diseno 'Diseno.cs'
        $Recursos = $Recursos + @{ 'Estilos.xaml' = (Join-Path $diseno 'Estilos.xaml') }
        $net = Split-Path $csc
        $argumentos = @('/nologo', '/codepage:65001', '/target:winexe', '/platform:x64', '/optimize+', '/warnaserror+', "/out:$Salida", "/win32manifest:$manifiesto", "/win32icon:$icono",
            '/r:System.dll', '/r:System.Core.dll', '/r:System.Drawing.dll', '/r:System.Windows.Forms.dll', '/r:System.IO.Compression.dll', '/r:System.IO.Compression.FileSystem.dll', '/r:System.Xaml.dll',
            "/r:$net\WPF\PresentationFramework.dll", "/r:$net\WPF\PresentationCore.dll", "/r:$net\WPF\WindowsBase.dll", "/r:$net\WPF\UIAutomationTypes.dll", "/r:$([PSObject].Assembly.Location)")
        foreach ($n in $Recursos.Keys) { $argumentos += "/resource:$($Recursos[$n]),$n" }
        if ($Simbolos) { $argumentos += "/define:$($Simbolos -join ';')" }
        $dicho = & $csc @argumentos @Codigo $datos
        if ($LASTEXITCODE -ne 0) { throw "No compiló: $($dicho -join "`n")" }
    } finally { Remove-Item -LiteralPath $trabajo -Recurse -Force }
}

function New-PanelIDS {
    param([string]$Salida, [string]$Paquete, [string]$Version, [string]$ScriptPrueba)
    $panel = Join-Path (Split-Path $PSScriptRoot -Parent) 'panel'
    $recursos = @{ '1-sistema.ps1' = (Join-Path $Paquete 'sistema.ps1'); '2-nucleo.ps1' = (Join-Path $Paquete 'nucleo.ps1'); 'Panel.xaml' = (Join-Path $panel 'Panel.xaml') }
    if ($ScriptPrueba) { $recursos['3-prueba.ps1'] = $ScriptPrueba }
    New-ProgramaIDS -Salida $Salida -Titulo 'Beiton IDS' -Codigo ('Panel.cs', 'Lector.cs', 'Vigia.cs', 'Icono.cs' | ForEach-Object { Join-Path $panel $_ }) -Recursos $recursos -Version $Version -Prueba:([bool]$ScriptPrueba)
}

function New-InstaladorIDS {
    # El panel y el programa que quita van dentro del que instala.
    param([string]$Salida, [string]$Paquete, [string]$Zip, [string]$Version, [switch]$Prueba)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $contenido = Join-Path ([IO.Path]::GetTempPath()) ('beitonids-contenido-' + [Guid]::NewGuid().ToString('N'))
    $soloQuitar = "$contenido-quitar"
    $codigo = Join-Path $PSScriptRoot 'Instalador.cs'
    $ventana = Join-Path $PSScriptRoot 'Ventana.xaml'
    try {
        [void](New-Item -ItemType Directory -Path $soloQuitar)
        foreach ($a in 'desinstalar.ps1', 'nucleo.ps1', 'sistema.ps1') { Copy-Item -LiteralPath (Join-Path $Paquete $a) -Destination $soloQuitar }
        [IO.Compression.ZipFile]::CreateFromDirectory($soloQuitar, "$soloQuitar.zip")
        Copy-Item -LiteralPath $Paquete -Destination $contenido -Recurse
        # La licencia de IPBan pide que su aviso vaya con el programa.
        Copy-Item -LiteralPath (Join-Path (Split-Path $PSScriptRoot -Parent) 'TERCEROS.md') -Destination $contenido
        Copy-Item -LiteralPath (Join-Path (Split-Path $PSScriptRoot -Parent) 'LICENSE') -Destination (Join-Path $contenido 'LICENSE.md')
        Copy-Item -LiteralPath $Zip -Destination (Join-Path $contenido 'IPBan-Windows-x64_4_1_0.zip')
        New-ProgramaIDS -Salida (Join-Path $contenido 'Beiton-IDS-Quitar.exe') -Titulo 'Quitar Beiton IDS' -Codigo $codigo -Recursos @{ 'paquete.zip' = "$soloQuitar.zip"; 'Ventana.xaml' = $ventana } -Version $Version -Simbolos 'QUITAR' -Prueba:$Prueba
        # En las pruebas de la ventana basta un archivo cualquiera: el panel tiene la suya.
        if ($Prueba) { [IO.File]::WriteAllText((Join-Path $contenido 'Beiton-IDS.exe'), 'no es un programa') }
        else { New-PanelIDS -Salida (Join-Path $contenido 'Beiton-IDS.exe') -Paquete $Paquete -Version $Version }
        [IO.Compression.ZipFile]::CreateFromDirectory($contenido, "$contenido.zip")
        New-ProgramaIDS -Salida $Salida -Titulo 'Instalar Beiton IDS' -Codigo $codigo -Recursos @{ 'paquete.zip' = "$contenido.zip"; 'Ventana.xaml' = $ventana } -Version $Version -Prueba:$Prueba
    } finally { foreach ($c in $contenido, $soloQuitar, "$contenido.zip", "$soloQuitar.zip") { if (Test-Path -LiteralPath $c) { Remove-Item -LiteralPath $c -Recurse -Force } } }
}
