# Corre todas las pruebas con un Windows falso:  powershell -NoProfile -ExecutionPolicy Bypass -File pruebas\correr.ps1
# No instala nada, no pide permisos y no lee ni cambia el firewall, los servicios ni la auditoría del equipo.
# Sin -Parte corre las partes a la vez, cada una en su proceso y con su carpeta temporal.
param([ValidateSet('', 'redes', 'instalar', 'bloquear', 'quitar', 'ventana', 'ventana-fallas', 'panel')][string]$Parte = '')
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
if (-not $Parte) {
    $procesos = @()
    $malas = 0
    try {
        foreach ($p in 'redes', 'instalar', 'bloquear', 'quitar', 'ventana', 'ventana-fallas', 'panel') {
            $inicio = New-Object Diagnostics.ProcessStartInfo 'powershell.exe', "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Parte $p"
            $inicio.UseShellExecute = $false; $inicio.CreateNoWindow = $true; $inicio.RedirectStandardOutput = $true
            $inicio.StandardOutputEncoding = New-Object Text.UTF8Encoding $false
            $proceso = [Diagnostics.Process]::Start($inicio)
            $procesos += [pscustomobject]@{ Parte = $p; Proceso = $proceso; Salida = $proceso.StandardOutput.ReadToEndAsync() }
        }
        $limite = [DateTime]::UtcNow.AddSeconds(120)
        foreach ($x in $procesos) {
            $resta = [Math]::Max(1, ($limite - [DateTime]::UtcNow).TotalMilliseconds)
            if (-not $x.Proceso.WaitForExit([int]$resta)) { Write-Host "MAL   la parte $($x.Parte) no terminó a tiempo"; $malas++; continue }
            Write-Host $x.Salida.Result
            if ($x.Proceso.ExitCode -ne 0) { $malas++ }
        }
    } finally { foreach ($x in $procesos) { if (-not $x.Proceso.HasExited) { $x.Proceso.Kill() } } }
    if ($malas) { Write-Host "FALLARON $malas partes"; exit 1 }
    Write-Host 'Todas las partes bien'
    exit 0
}
$raiz = Split-Path $PSScriptRoot -Parent
$paquete = Join-Path $raiz 'paquete'
$temporal = Join-Path ([IO.Path]::GetTempPath()) ('beitonids-pruebas-' + [Guid]::NewGuid().ToString('N'))
$script:RutaBase = Join-Path $temporal 'BeitonIDS'
$script:EsperaMaxima = 2
$panel = Join-Path $raiz 'panel'
if ($Parte -notin 'redes') { Add-Type -Path (Join-Path $panel 'Lector.cs'), (Join-Path $panel 'Vigia.cs') }
. (Join-Path $PSScriptRoot 'sistema-falso.ps1')
. (Join-Path $PSScriptRoot 'motor-falso.ps1')
. (Join-Path $paquete 'nucleo.ps1')

$script:Bien = 0; $script:Mal = @()
function Assert-Que($Condicion, [string]$Que) { if (-not $Condicion) { throw $Que } }
function Assert-Falla([scriptblock]$Bloque, [string]$Texto) {
    $mensaje = $null
    try { [void](& $Bloque) } catch { $mensaje = $_.Exception.Message }
    if ($null -eq $mensaje) { throw "debía fallar con '$Texto' y no falló" }
    if ($mensaje -notlike "*$Texto*") { throw "falló con otro mensaje: $mensaje" }
}
function Prueba([string]$Titulo, [scriptblock]$Bloque) {
    New-Falso; New-MotorFalso
    if (Test-Path -LiteralPath $temporal) { Remove-Item -LiteralPath $temporal -Recurse -Force }
    [void](New-Item -ItemType Directory -Path $temporal)
    try { & $Bloque; $script:Bien++; Write-Host "  bien  $Titulo" }
    catch { $script:Mal += $Titulo; Write-Host "  MAL   $Titulo`n        $($_.Exception.Message)`n        $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red }
}

# Con la forma del ipban.config de verdad: textos con espacios, comentarios y expresiones.
$configIPBan = @'
<?xml version="1.0"?>
<configuration>
  <LogFilesToParse><LogFiles><LogFile><Id>IPBanCustom_Windows</Id><Source>IPBanCustom</Source><MaxFileSize>16777216</MaxFileSize><FailedLoginThreshold>0</FailedLoginThreshold></LogFile></LogFiles></LogFilesToParse>
  <ExpressionsToBlock><Groups>
    <!-- comentario -->
    <Group><Id>RDP_AuditFailure</Id><Source>RDP</Source><FailedLoginThreshold>0</FailedLoginThreshold><Expressions><Expression><Regex><![CDATA[ ^(?<log>4625)$ ]]></Regex></Expression></Expressions></Group>
    <Group><Id>RDP_Otro</Id><Source>RDP</Source><FailedLoginThreshold>0</FailedLoginThreshold></Group>
    <Group><Id>MSSQL_Failed</Id><Source>MSSQL</Source><FailedLoginThreshold>0</FailedLoginThreshold></Group>
    <Group><Id>MySQL_Failed</Id><Source>MySQL</Source><FailedLoginThreshold>0</FailedLoginThreshold></Group>
  </Groups></ExpressionsToBlock>
  <ExpressionsToNotify><Groups><Group><Id>RDP_Success</Id><Source>RDP</Source></Group></Groups></ExpressionsToNotify>
  <appSettings><add key="BanTime" value="01:00:00:00" /></appSettings>
</configuration>
'@
$listaBuena = "192.168.1.0/24 # local`n2001:db8:10:20::/64`n198.51.100.7   # quien administra`n"
function New-Escenario([string]$Lista = $listaBuena) {
    # Copia del paquete con un "IPBan" vacío y su huella, para que Install-IDS corra completo.
    $copia = Join-Path $temporal 'paquete'
    Copy-Item -LiteralPath $paquete -Destination $copia -Recurse
    $contenido = Join-Path $temporal 'contenido'
    [void](New-Item -ItemType Directory -Path $contenido)
    [IO.File]::WriteAllText((Join-Path $contenido 'DigitalRuby.IPBan.exe'), 'no es un programa')
    [IO.File]::WriteAllText((Join-Path $contenido 'ipban.config'), $configIPBan)
    $zip = Join-Path $temporal 'ipban.zip'
    Compress-Archive -Path (Join-Path $contenido '*') -DestinationPath $zip
    $fijo = @{ version = '4.1.0'; origen = 'prueba'; bytes = (Get-Item $zip).Length; sha256 = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() }
    [IO.File]::WriteAllText((Join-Path $copia 'ipban.json'), ($fijo | ConvertTo-Json))
    $redes = Join-Path $temporal 'redes.txt'
    [IO.File]::WriteAllText($redes, $Lista)
    foreach ($p in 'Beiton-IDS-Quitar.exe', 'Beiton-IDS.exe') { [IO.File]::WriteAllText((Join-Path $copia $p), 'no es un programa') }
    @{ Paquete = $copia; Zip = $zip; Redes = $redes; TengoOtraEntrada = $true }
}
function Install-Prueba { $e = New-Escenario; Install-IDS @e }
function New-Publicada([string]$Version, [string]$Contenido = 'instalador nuevo') {
    # Lo que habría en GitHub, firmado con una llave hecha para la prueba.
    if (-not $script:LlavePrueba) {
        . (Join-Path $raiz 'instalador\firmar.ps1')
        $script:LlavePrueba = Join-Path ([IO.Path]::GetTempPath()) ('beitonids-llave-' + [Guid]::NewGuid().ToString('N'))
        $script:LlavePublica = New-LlaveIDS $script:LlavePrueba
    }
    . (Join-Path $raiz 'instalador\firmar.ps1')
    $sube = Join-Path $temporal 'sube'; [void](New-Item -ItemType Directory -Path $sube -Force); $exe = Join-Path $sube 'x.exe'
    [IO.File]::WriteAllText($exe, $Contenido); $novedades = Join-Path $sube 'novedades.json'
    [IO.File]::WriteAllText($novedades, "[{`"version`":`"0.0.2`",`"mejoras`":[`"Vieja`"]},{`"version`":`"98.0.0`",`"mejoras`":[`"Mejora dos`"]},{`"version`":`"$Version`",`"mejoras`":[`"Mejora uno`"]}]")
    New-FichaIDS $exe $Version $script:LlavePrueba $script:LlavePublica $novedades
    $script:F.Internet = @{ "$script:Origen/download/v$Version/Beiton-IDS-Instalar.exe" = [IO.File]::ReadAllBytes($exe) }
    foreach ($a in 'actualizar.json', 'actualizar.firma') { $script:F.Internet["$script:Origen/latest/download/$a"] = [IO.File]::ReadAllBytes((Join-Path $sube $a)) }
}
function Get-Bloqueadas { @((Get-EstadoIDS).Bloqueadas) }
function Send-Intentos([string]$Ip, [int]$Veces = 5) { 1..$Veces | ForEach-Object { Send-Evento4625 $Ip } }

try {
    if ($Parte -eq 'redes') {
    Write-Host 'Archivos'
    Prueba 'todos los scripts se entienden y llevan BOM (acentos en PowerShell 5.1)' {
        foreach ($a in Get-ChildItem $paquete, $PSScriptRoot, (Join-Path $raiz 'instalador'), $raiz -Filter *.ps1) {
            $errores = $null
            [void][Management.Automation.Language.Parser]::ParseFile($a.FullName, [ref]$null, [ref]$errores)
            Assert-Que (-not $errores) "$($a.Name): $($errores | Select-Object -First 1)"
            $b = [IO.File]::ReadAllBytes($a.FullName)
            Assert-Que ($b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) "$($a.Name) no lleva BOM"
        }
    }
    Prueba 'el sistema falso tiene las mismas funciones y parámetros que el real' {
        function Get-Firmas([string]$Ruta) {
            $arbol = [Management.Automation.Language.Parser]::ParseFile($Ruta, [ref]$null, [ref]$null)
            $arbol.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -like '*-Sis*' -and $n.Name -ne 'Invoke-SisPrograma' }, $true) |
                ForEach-Object { "$($_.Name)($(@($_.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) -join ','))" } | Sort-Object
        }
        $reales = Get-Firmas (Join-Path $paquete 'sistema.ps1'); $falsas = Get-Firmas (Join-Path $PSScriptRoot 'sistema-falso.ps1')
        Assert-Que (($reales -join ';') -eq ($falsas -join ';')) "distintas: $(Compare-Object $reales $falsas | Out-String)"
    }
    Prueba 'nada del paquete descarga ni manda datos' {
        $texto = (Get-ChildItem $paquete, (Join-Path $raiz 'instalador'), (Join-Path $raiz 'diseno'), $panel -Include *.ps1, *.cmd, *.cs -Recurse | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
        # La única salida es la que baja versiones, en sistema.ps1, y solo de la página de versiones de este proyecto.
        Assert-Que ([regex]::Matches($texto, 'WebRequest\]').Count -eq 1 -and [regex]::Matches($texto, 'Save-SisDescarga "\$script:Origen/').Count -eq 3 -and [regex]::Matches($texto, 'Save-SisDescarga').Count -eq 4) 'hay otra descarga'
        Assert-Que ($script:Origen -ceq 'https://github.com/BeitonIT/beiton-ids/releases') 'baja de otro lado'
        Assert-Que ($texto -notmatch 'TcpClient|UdpClient|Net\.Sockets|ServerCertificateValidationCallback|Invoke-WebRequest|Invoke-RestMethod|WebClient|HttpClient|Start-BitsTransfer|Invoke-Expression|\biex\b|curl') 'hay una descarga'
    }
    }

    if ($Parte -eq 'redes') {
    Write-Host 'Redes seguras'
    Prueba 'rechaza listas vacías, nombres, redes mal escritas y demasiado amplias' {
        $ruta = Join-Path $temporal 'x.txt'
        [IO.File]::WriteAllText($ruta, "# nada`n`n"); Assert-Falla { Read-RedesSeguras $ruta } 'vacía'
        foreach ($mala in '0.0.0.0/0', '::/0', '10.0.0.0/7', '2001:db8::/31', 'oficina.ejemplo.com', '192.168.1.5/24', '1.2.3', '1.2.3.256', '010.1.1.1',
            '1.2.3.4/33', '1.2.3.4/', '1.2.3.4/8/8', '::ffff:1.2.3.4', 'fe80::1%4', '127.0.0.1', '::1', '1.2.3.4-1.2.3.9', '*', '.*') {
            [IO.File]::WriteAllText($ruta, $mala); Assert-Falla { Read-RedesSeguras $ruta } 'Renglón 1'
        }
    }
    Prueba 'la lista de ejemplo del paquete no deja instalar' { Assert-Falla { Read-RedesSeguras (Join-Path $paquete 'redes-seguras.txt') } 'vacía' }
    Prueba 'propone la red del equipo y tu dirección, y con eso basta para instalar' {
        $script:F.Propias = '192.168.1.10', '10.20.30.40', '45.10.0.9', '2001:db8:10:20::5', '2001:db8:10:20::6'
        $p = @(Get-RedesPropuestas)
        Assert-Que ((($p | ForEach-Object { ($_ -split '#')[0].Trim() }) -join ' ') -eq '192.168.1.0/24 10.20.30.0/24 45.10.0.9/32 2001:db8:10:20::/64 198.51.100.7') ($p -join ' | ')
        $ruta = Join-Path $temporal 'p.txt'; [IO.File]::WriteAllLines($ruta, $p); Assert-RedesCubren (Read-RedesSeguras $ruta) ''
        $script:F.Sesion.Direccion = '192.168.1.80'; Assert-Que ((Get-RedesPropuestas) -notlike '*conectado*').Count 'repite la dirección'
    }
    Prueba 'IPv4: la expresión acepta justo la red, en todos los prefijos' {
        $azar = New-Object Random 7
        foreach ($prefijo in 8..32) {
            $bytes = New-Object byte[] 4; $azar.NextBytes($bytes); $bytes[0] = [byte](1 + $azar.Next(120))
            for ($bit = $prefijo; $bit -lt 32; $bit++) { $i = [Math]::Floor($bit / 8); $bytes[$i] = [byte]($bytes[$i] -band (255 -bxor (128 -shr ($bit % 8)))) }
            $red = ConvertTo-RedSegura ("$($bytes -join '.')/$prefijo")
            $regex = Get-RegexRedes @($red)
            for ($n = 0; $n -lt 60; $n++) {
                $otra = New-Object byte[] 4; $azar.NextBytes($otra)
                if ($n % 2) { for ($i = 0; $i -lt 4; $i++) { if (8 * $i -lt $prefijo) { $otra[$i] = $bytes[$i] } } ; if ($n % 4 -eq 3) { $k = $azar.Next(32); $j = [Math]::Floor($k / 8); $otra[$j] = [byte]($otra[$j] -bxor (128 -shr ($k % 8))) } }
                $texto = $otra -join '.'
                Assert-Que (($texto -match $regex) -eq (Test-EnRedes $texto @($red))) "$texto en $($red.Texto)"
            }
        }
        Assert-Que ('192.168.1.255' -match (Get-RegexRedes @(ConvertTo-RedSegura '192.168.1.0/24'))) 'último de la red'
        Assert-Que ('192.168.10.1' -notmatch (Get-RegexRedes @(ConvertTo-RedSegura '192.168.1.0/24'))) 'vecina parecida'
        Assert-Que ('1192.168.1.1' -notmatch (Get-RegexRedes @(ConvertTo-RedSegura '192.168.1.0/24'))) 'anclada al inicio'
        Assert-Que ('192x168x1x1' -notmatch (Get-RegexRedes @(ConvertTo-RedSegura '192.168.1.0/24'))) 'puntos literales'
    }
    Prueba 'IPv6: la expresión acepta justo la red, con ceros y "::" en cualquier lugar' {
        $azar = New-Object Random 11
        foreach ($prefijo in 32, 36, 44, 47, 48, 52, 56, 60, 61, 64, 65, 80, 96, 112, 120, 127, 128) {
            foreach ($vuelta in 1..3) {
                $bytes = New-Object byte[] 16; $azar.NextBytes($bytes); $bytes[0] = 0x20
                foreach ($g in 1..7) { if ($azar.Next(2)) { $bytes[2 * $g] = 0; $bytes[2 * $g + 1] = 0 } }
                for ($bit = $prefijo; $bit -lt 128; $bit++) { $i = [Math]::Floor($bit / 8); $bytes[$i] = [byte]($bytes[$i] -band (255 -bxor (128 -shr ($bit % 8)))) }
                $red = ConvertTo-RedSegura ("$(New-Object Net.IPAddress (, $bytes))/$prefijo")
                $regex = New-Object Text.RegularExpressions.Regex (Get-RegexRedes @($red)), 'IgnoreCase, CultureInvariant'
                for ($n = 0; $n -lt 40; $n++) {
                    $otra = New-Object byte[] 16; $azar.NextBytes($otra)
                    foreach ($g in 0..7) { switch ($azar.Next(4)) { 0 { $otra[2 * $g] = 0; $otra[2 * $g + 1] = 0 } 1 { $otra[2 * $g] = 0 } } }
                    for ($bit = 0; $bit -lt $prefijo; $bit++) { $i = [Math]::Floor($bit / 8); $m = 128 -shr ($bit % 8); $otra[$i] = [byte](($otra[$i] -band (255 -bxor $m)) -bor ($bytes[$i] -band $m)) }
                    if ($n % 3 -eq 2) { $k = $azar.Next(128); $j = [Math]::Floor($k / 8); $otra[$j] = [byte]($otra[$j] -bxor (128 -shr ($k % 8))) }
                    $texto = (New-Object Net.IPAddress (, $otra)).ToString()
                    Assert-Que ($regex.IsMatch($texto) -eq (Test-EnRedes $texto @($red))) "$texto en $($red.Texto)"
                }
            }
        }
    }
    }

    if ($Parte -eq 'instalar') {
    Write-Host 'Instalar'
    Prueba 'instala en observación, protege la carpeta y anota cómo estaba la auditoría' {
        Install-Prueba
        $e = Get-EstadoIDS
        Assert-Que ($e.Modo -like 'Observación*') $e.Modo
        Assert-Que (-not $e.Problemas) "$($e.Problemas)"
        Assert-Que ($script:F.Auditoria -eq 3) 'auditoría'
        Assert-Que ($script:F.CarpetasProtegidas -contains $script:RutaBase) 'permisos'
        Assert-Que ($script:F.Reglas.Count -eq 0) 'no crea reglas'
        Assert-Que ((Test-Path -LiteralPath $script:F.Programas['BeitonIDS']) -and $script:F.Programas['BeitonIDS'] -like "$script:RutaBase\*") 'Aplicaciones'
        Assert-Que ($script:F.Acceso -eq (Get-Rutas).Panel) 'menú Inicio'
        Assert-Que ($script:F.IconoAbierto -and $script:F.Icono -like "*<Command>$((Get-Rutas).Panel)</Command><Arguments>icono<*") 'icono'
        Assert-Que (($script:F.Legibles -join '|') -eq "$((Get-Rutas).Panel)|$((Get-Rutas).Quitar)") 'Windows no podría abrir el panel ni el programa que quita'
    }
    Prueba 'no cambia nada si falta la otra entrada, el permiso, la lista o tu dirección' {
        $e = New-Escenario
        $sin = $e.Clone(); $sin.Remove('TengoOtraEntrada'); Assert-Falla { Install-IDS @sin } 'consola'
        $script:F.Admin = $false; Assert-Falla { Install-IDS @e } 'administrador'; $script:F.Admin = $true
        $script:F.Sesion.Direccion = '198.51.100.8'; Assert-Falla { Install-IDS @e } '198.51.100.8'
        $script:F.Sesion = [pscustomobject]@{ Tipo = 'Desconocida' }; Assert-Falla { Install-IDS @e } '-MiDireccion'
        $script:F.Sesion = [pscustomobject]@{ Tipo = 'Local' }; $script:F.Propias += '10.9.8.7'; Assert-Falla { Install-IDS @e } '10.9.8.7'
        Assert-Que (-not (Test-Path $script:RutaBase)) 'creó la carpeta'
        Assert-Que ($script:F.Servicios.Count -eq 0 -and $script:F.Auditoria -eq 1) 'cambió algo'
    }
    Prueba 'no instala encima de otro IPBan ni con el firewall apagado o mandado por directiva' {
        $e = New-Escenario
        $script:F.Servicios['IPBAN'] = [pscustomobject]@{ Estado = 'Running' }; Assert-Falla { Install-IDS @e } 'IPBAN'; $script:F.Servicios.Clear()
        Add-ReglaFalsa 'IPBan_0' 'IPBan' 'Block' '1.2.3.4'; Assert-Falla { Install-IDS @e } 'IPBan_0'; $script:F.Reglas.Clear()
        $script:F.Perfiles[2].Activo = $false; Assert-Falla { Install-IDS @e } 'apagado'; $script:F.Perfiles[2].Activo = $true
        $script:F.Perfiles[0].PermiteReglasLocales = $false; Assert-Falla { Install-IDS @e } 'directiva'
    }
    Prueba 'no instala un archivo de IPBan cambiado, aunque mida lo mismo' {
        $e = New-Escenario
        $b = [IO.File]::ReadAllBytes($e.Zip); $b[40] = $b[40] -bxor 1; [IO.File]::WriteAllBytes($e.Zip, $b)
        Assert-Falla { Install-IDS @e } 'SHA-256'
        [IO.File]::AppendAllText($e.Zip, 'x'); Assert-Falla { Install-IDS @e } 'mide'
    }
    foreach ($donde in 'Protect-SisCarpeta', 'Set-SisPrograma', 'Set-SisAcceso', 'Set-SisIcono', 'Set-SisAuditoria', 'New-SisServicio', 'Start-SisServicio') {
        Prueba "si falla $donde, deja el servidor como estaba" {
            $e = New-Escenario; $script:F.Falla[$donde] = $true
            Assert-Falla { Install-IDS @e } "falla simulada en $donde"
            Assert-Que (-not (Test-Path $script:RutaBase)) 'quedó la carpeta'
            Assert-Que ($script:F.Servicios.Count -eq 0) 'quedó el servicio'
            Assert-Que ($script:F.Programas.Count -eq 0) 'quedó en Aplicaciones'
            if ($donde -ne 'Set-SisAuditoria') { Assert-Que ($script:F.Auditoria -eq 1) 'quedó la auditoría' }
        }
    }
    }

    if ($Parte -eq 'instalar') {
    Write-Host 'Configuración que recibe IPBan'
    Prueba 'nada sale del servidor, nada se ejecuta y ninguna regla abre puertos' {
        Install-Prueba; Enable-Bloqueo -Confirmo
        $a = Read-AjustesIPBan (Get-Rutas).Ajustes
        Assert-Que ($a['UseDefaultBannedIPAddressHandler'] -eq 'false') 'envío a ipban.com'
        foreach ($k in 'IPThreatApiKey', 'FirewallUriRules', 'GetUrlUpdate', 'GetUrlStart', 'GetUrlStop', 'GetUrlConfig', 'ProcessToRunOnBan', 'ProcessToRunOnUnban', 'ProcessToRunOnSuccessfulLogin', 'FirewallRules', 'Whitelist') {
            Assert-Que ($a.ContainsKey($k) -and $a[$k] -eq '') "$k debe ir vacío"
        }
        Assert-Que ($a['ProcessInternalIPAddresses'] -eq 'false') 'redes privadas'
        Assert-Que ($a['FirewallRulePrefix'] -cmatch '^[A-Za-z0-9_]+$') 'prefijo'
    }
    Prueba 'la duración se escribe en días:horas:minutos:segundos' {
        foreach ($par in @(5, '00:00:05:00'), @(60, '00:01:00:00'), @(1500, '01:01:00:00'), @(43200, '30:00:00:00')) {
            $x = New-Object Xml.XmlDocument; $x.LoadXml((New-AjustesIPBan 'a' $par[0] 5))
            Assert-Que ($x.SelectSingleNode("//add[@key='BanTime']").GetAttribute('value') -eq $par[1]) "$($par[0]) minutos"
        }
    }
    }

    if ($Parte -eq 'bloquear') {
    Write-Host 'Detectar y bloquear (con la imitación de IPBan)'
    Prueba 'en observación no bloquea a nadie, con cualquier cantidad de intentos' {
        Install-Prueba; Send-Intentos '8.8.4.4' 500; Send-Intentos '2a00:1450::9' 500; Invoke-CicloFalso
        Assert-Que ((Get-Bloqueadas).Count -eq 0) 'bloqueó'
        Assert-Que ($script:Motor.Ignorados -eq 1000) 'no los registró'
    }
    Prueba 'activar pide confirmar y vuelve a revisar tu dirección' {
        Install-Prueba
        Assert-Falla { Enable-Bloqueo } '-Confirmo'
        $script:F.Sesion.Direccion = '8.8.8.8'; Assert-Falla { Enable-Bloqueo -Confirmo } '8.8.8.8'
        Assert-Que ((Get-EstadoIDS).Modo -like 'Observación*') 'se activó'
    }
    Prueba 'bloquea al quinto intento, no al cuarto, en IPv4 e IPv6' {
        Install-Prueba; Enable-Bloqueo -Confirmo
        Send-Intentos '8.8.4.4' 4; Send-Intentos '2a00:1450::9' 4; Invoke-CicloFalso; Assert-Que ((Get-Bloqueadas).Count -eq 0) 'antes de tiempo'
        Send-Intentos '8.8.4.4' 1; Send-Intentos '2a00:1450::9' 1; Invoke-CicloFalso
        Assert-Que (((Get-Bloqueadas) -join ',') -eq '2a00:1450::9,8.8.4.4') "$(Get-Bloqueadas)"
    }
    Prueba 'ráfaga: 1500 direcciones IPv4 e IPv6 mezcladas, y quitar todo en varias reglas' {
        Install-Prueba; Enable-Bloqueo -Confirmo
        foreach ($vuelta in 1..5) { foreach ($n in 0..749) { Send-Evento4625 "45.10.$([Math]::Floor($n / 250)).$($n % 250)"; Send-Evento4625 ('2a00:1450::{0:x}' -f ($n + 1)) } }
        Invoke-CicloFalso
        $e = Get-EstadoIDS
        Assert-Que ($e.Bloqueadas.Count -eq 1500 -and $e.Reglas.Count -eq 2) "$($e.Bloqueadas.Count) en $($e.Reglas.Count) reglas"
        Clear-Bloqueos; Assert-Que ($script:F.Reglas.Count -eq 0) 'quedaron reglas'
    }
    Prueba 'una red segura con miles de fallos nunca se bloquea' {
        Install-Prueba; Enable-Bloqueo -Confirmo
        foreach ($ip in '192.168.1.77', '198.51.100.7', '2001:db8:10:20::', '2001:db8:10:20::1', '2001:db8:10:20:a:0:0:1', '::ffff:198.51.100.7') { Send-Intentos $ip 1000 }
        Invoke-CicloFalso
        Assert-Que ((Get-Bloqueadas).Count -eq 0) "bloqueó $(Get-Bloqueadas)"
    }
    Prueba 'el nombre de usuario de un atacante no cambia nada' {
        Install-Prueba; Enable-Bloqueo -Confirmo
        foreach ($u in '198.51.100.7', '<x>&"', "a`r`n198.51.100.7", '$(calc)', "'; --") { Send-Evento4625 '8.8.4.4' $u }
        Invoke-CicloFalso; Assert-Que (((Get-Bloqueadas) -join ',') -eq '8.8.4.4') "$(Get-Bloqueadas)"
    }
    Prueba 'suelta la dirección al vencer el plazo' {
        Install-Prueba; Enable-Bloqueo -Confirmo -MinutosBloqueo 5
        Send-Intentos '8.8.4.4'; Invoke-CicloFalso
        Invoke-CicloFalso 280; Assert-Que ((Get-Bloqueadas).Count -eq 1) 'la soltó antes'
        Invoke-CicloFalso 21; Assert-Que ((Get-Bloqueadas).Count -eq 0) 'no la soltó'
        Assert-Que ($script:F.Reglas.Count -eq 0) 'quedó la regla'
    }
    Prueba 'a quien insiste lo bloquea más tiempo, al juntar los intentos o al primer fallo' {
        Install-Prueba
        foreach ($primero in $false, $true) {
            $ip = if ($primero) { '8.8.4.4' } else { '9.9.9.9' }
            Set-ConfiguracionIDS $listaBuena $true 20 3 '' 24 $primero
            Send-Intentos $ip 3; Invoke-CicloFalso; Assert-Que ((Get-Bloqueadas) -contains $ip) 'no bloqueó'
            Invoke-CicloFalso 1201; Assert-Que ((Get-Bloqueadas) -notcontains $ip) 'no la soltó a los 20 minutos'
            Send-Intentos $ip 1; Invoke-CicloFalso; Assert-Que (((Get-Bloqueadas) -contains $ip) -eq $primero) "un fallo, al primero=$primero"
            if (-not $primero) { Send-Intentos $ip 2; Invoke-CicloFalso }
            Invoke-CicloFalso 80000; Assert-Que ((Get-Bloqueadas) -contains $ip) 'no duró 24 horas'
            Invoke-CicloFalso 7000; Assert-Que ((Get-Bloqueadas) -notcontains $ip) 'no la soltó al día'
        }
        Set-ConfiguracionIDS $listaBuena $true 20 3 '' -1 $true
        Send-Intentos '8.8.8.8' 3; Invoke-CicloFalso; Invoke-CicloFalso 1201; Send-Intentos '8.8.8.8' 1; Invoke-CicloFalso; Invoke-CicloFalso 31536000
        Assert-Que ((Get-Bloqueadas) -contains '8.8.8.8') 'no fue para siempre'
    }
    Prueba 'al reiniciar conserva los bloqueos vigentes' {
        Install-Prueba; Enable-Bloqueo -Confirmo; Send-Intentos '8.8.4.4'; Invoke-CicloFalso
        Stop-SisServicio 'BeitonIDS' 1; $script:F.Reglas.Clear(); Start-SisServicio 'BeitonIDS' 1
        Assert-Que (((Get-Bloqueadas) -join ',') -eq '8.8.4.4') 'se perdió'
    }
    Prueba 'agregar una red segura y activar otra vez suelta esa dirección' {
        Install-Prueba; Enable-Bloqueo -Confirmo; Send-Intentos '8.8.4.4'; Invoke-CicloFalso
        [IO.File]::AppendAllText((Get-Rutas).Redes, "8.8.4.4`n")
        Assert-Que ((Get-EstadoIDS).Problemas -like '*no se ha aplicado*') 'no avisa'
        Enable-Bloqueo -Confirmo; Invoke-CicloFalso
        Assert-Que ((Get-Bloqueadas).Count -eq 0) 'sigue bloqueada'
    }
    }

    if ($Parte -eq 'quitar') {
    Write-Host 'Quitar bloqueos y desinstalar'
    Prueba 'quitar bloqueos suelta todo, no vuelve tras reiniciar y no toca reglas del cliente' {
        Install-Prueba; Enable-Bloqueo -Confirmo
        Add-ReglaFalsa 'Regla del cliente' 'Ventas' 'Block' '9.9.9.9'; Add-ReglaFalsa 'BeitonIDS_Block_del_cliente' '' 'Block' '9.9.9.8'
        Send-Intentos '8.8.4.4'; Invoke-CicloFalso; Clear-Bloqueos
        Assert-Que ((($script:F.Reglas | ForEach-Object Nombre | Sort-Object) -join ',') -eq 'BeitonIDS_Block_del_cliente,Regla del cliente') 'reglas'
        Assert-Que ($script:F.Servicios['BeitonIDS'].Inicio -eq 'disabled') 'puede volver al reiniciar'
        Resume-Observacion; Send-Intentos '8.8.4.4' 50; Invoke-CicloFalso
        Assert-Que ((Get-Bloqueadas).Count -eq 0) 'volvió a bloquear'
    }
    Prueba 'quitar bloqueos suelta las reglas aunque el servicio no se deje detener, y lo dice' {
        Install-Prueba; Enable-Bloqueo -Confirmo; Send-Intentos '8.8.4.4'; Invoke-CicloFalso
        $script:F.Falla['Stop-SisServicio'] = $true
        Assert-Falla { Clear-Bloqueos } 'Detener el servicio'
        Assert-Que ($script:F.Reglas.Count -eq 0) 'quedaron reglas'
    }
    Prueba 'quitar bloqueos no dice que terminó si quedan reglas' {
        Install-Prueba; Enable-Bloqueo -Confirmo; Send-Intentos '8.8.4.4'; Invoke-CicloFalso
        $script:F.Falla['Remove-SisRegla'] = $true; Assert-Falla { Clear-Bloqueos } 'Quedaron 1 reglas'
    }
    Prueba 'quitar bloqueos funciona aunque borren la carpeta' {
        Install-Prueba; Enable-Bloqueo -Confirmo; Send-Intentos '8.8.4.4'; Invoke-CicloFalso
        Remove-Item $script:RutaBase -Recurse -Force; Clear-Bloqueos
        Assert-Que ($script:F.Reglas.Count -eq 0) 'quedaron reglas'
    }
    Prueba 'desinstalar con bloqueos vigentes no deja nada, y conserva lo del cliente' {
        Install-Prueba; Enable-Bloqueo -Confirmo; Add-ReglaFalsa 'Regla del cliente' 'Ventas' 'Allow' '9.9.9.9'
        Send-Intentos '8.8.4.4'; Send-Intentos '2a00:1450::9'; Invoke-CicloFalso; Uninstall-IDS
        Assert-Que ($script:F.Reglas.Count -eq 1 -and $script:F.Reglas[0].Nombre -eq 'Regla del cliente') 'reglas'
        Assert-Que ($script:F.Servicios.Count -eq 0) 'servicio'
        Assert-Que ($script:F.Auditoria -eq 1) 'auditoría'
        Assert-Que (-not (Test-Path $script:RutaBase)) 'carpeta'
        Assert-Que ($script:F.Programas.Count -eq 0 -and -not $script:F.Acceso -and -not $script:F.Icono -and -not $script:F.IconoAbierto) 'sigue en Aplicaciones, en Inicio o el icono'
        Uninstall-IDS   # repetirlo no falla
    }
    Prueba 'desinstalar respeta la auditoría si alguien la cambió después' {
        Install-Prueba; $script:F.Auditoria = 2; Uninstall-IDS; Assert-Que ($script:F.Auditoria -eq 2) "$($script:F.Auditoria)"
    }
    Prueba 'desinstalar no borra una carpeta que no es suya' {
        [void](New-Item -ItemType Directory $script:RutaBase); [IO.File]::WriteAllText((Join-Path $script:RutaBase 'ajeno.txt'), 'x')
        Assert-Falla { Uninstall-IDS } 'no la creó'; Assert-Que (Test-Path (Join-Path $script:RutaBase 'ajeno.txt')) 'la borró'
    }
    Prueba 'si desinstalar falla a medias, se puede repetir' {
        Install-Prueba; Enable-Bloqueo -Confirmo; Send-Intentos '8.8.4.4'; Invoke-CicloFalso
        $script:F.Falla['Remove-SisRegla'] = $true; Assert-Falla { Uninstall-IDS } 'para poder quitarlo'
        Assert-Que ($script:F.Programas.Count -eq 1) 'ya no está en Aplicaciones y no se puede repetir'
        $script:F.Falla.Clear(); Uninstall-IDS
        Assert-Que ($script:F.Reglas.Count -eq 0 -and $script:F.Auditoria -eq 1 -and -not (Test-Path $script:RutaBase)) 'quedó algo'
    }
    }

    if ($Parte -eq 'quitar') {
    Write-Host 'Revisar'
    Prueba 'avisa de lo que deja sin protección' {
        Install-Prueba
        $script:F.Auditoria = 1; Assert-Que ((Get-EstadoIDS).Problemas -like '*no está registrando*') 'auditoría'; $script:F.Auditoria = 3
        $script:F.Perfiles[1].Activo = $false; Assert-Que ((Get-EstadoIDS).Problemas -like '*Private*') 'firewall'; $script:F.Perfiles[1].Activo = $true
        $script:F.Servicios['BeitonIDS'].Estado = 'Stopped'; Assert-Que ((Get-EstadoIDS).Problemas -like '*no está corriendo*') 'servicio'
    }
    Prueba 'lee la auditoría aunque Windows esté en español' {
        $g = '{0CCE9215-69AE-11D9-BED3-505054503030}'
        $csv = 'Nombre de equipo,Destino,Subcategoría,GUID,Inclusión,Exclusión,Valor', 'SRV,System,Cerrar sesión,{0cce9216-69ae-11d9-bed3-505054503030},Aciertos,,1',
            'SRV,System,Inicio de sesión,{0cce9215-69ae-11d9-bed3-505054503030},Aciertos y errores,,3'
        Assert-Que ((ConvertFrom-RespaldoAuditoria $csv $g) -eq 3) 'valor'
        Assert-Falla { ConvertFrom-RespaldoAuditoria $csv[0..1] $g } 'No se pudo leer'
    }
    }

    if ($Parte -like 'ventana*') {
    Write-Host 'Instalador con ventana (compilado para pruebas, con el Windows falso dentro)'
    . (Join-Path $raiz 'instalador\compilar.ps1')
    function New-InstaladorPrueba([string]$Extra = '') {
        $e = New-Escenario; $copia = $e.Paquete
        $falso = @("if (-not ('Lector' -as [type])) { Add-Type -Path '$(Join-Path $panel 'Lector.cs')' }") + @(foreach ($a in 'sistema-falso.ps1', 'motor-falso.ps1') { [IO.File]::ReadAllText((Join-Path $PSScriptRoot $a)) })
        $falso += "`nNew-Falso; New-MotorFalso`n`$script:RutaBase = '$script:RutaBase'; `$script:EsperaMaxima = 2`n$Extra`n"
        [IO.File]::WriteAllText((Join-Path $copia 'sistema.ps1'), ($falso -join "`n"), (New-Object Text.UTF8Encoding $true))
        Remove-Item -LiteralPath (Join-Path $copia 'Beiton-IDS-Quitar.exe'), (Join-Path $copia 'Beiton-IDS.exe')
        $exe = Join-Path $temporal 'Instalar.exe'
        New-InstaladorIDS -Salida $exe -Paquete $copia -Zip $e.Zip -Version '0.0.1' -Prueba
        $exe
    }
    function Invoke-Ventana([string]$Exe, [string]$Lista) {
        $fotos = Join-Path $temporal ([IO.Path]::GetFileNameWithoutExtension($Exe) + [Guid]::NewGuid().ToString('N').Substring(0, 4))
        [void](New-Item -ItemType Directory -Path $fotos)
        $inicio = New-Object Diagnostics.ProcessStartInfo $Exe, ("`"$fotos`"" + $(if ($Lista) { " `"$Lista`"" }))
        $inicio.UseShellExecute = $false
        $p = [Diagnostics.Process]::Start($inicio)
        if (-not $p.WaitForExit(60000)) { $p.Kill(); throw 'la ventana no terminó' }
        Assert-Que (-not (Test-Path (Join-Path $fotos 'error.txt'))) 'el botón estaba activo sin confirmar'
        if ($env:BEITONIDS_CAPTURAS) { Get-ChildItem $fotos -Filter *.png | ForEach-Object { Copy-Item $_.FullName (Join-Path $env:BEITONIDS_CAPTURAS "$($Titulo.Split(' ')[0..3] -join '-')-$(Split-Path $fotos -Leaf)-$($_.Name)") } }
        [pscustomobject]@{ Codigo = $p.ExitCode; Texto = [IO.File]::ReadAllText((Join-Path $fotos 'mensaje.txt')) }
    }
    if ($Parte -eq 'ventana') {
    Prueba 'instala con lo que propone la ventana, y el programa que quita lo quita' {
        $r = Invoke-Ventana (New-InstaladorPrueba)
        Assert-Que ($r.Codigo -eq 0 -and $r.Texto -like 'Listo.*no bloquea a nadie*') "$($r.Codigo): $($r.Texto)"
        Assert-Que ((Read-Estado).version -eq '4.1.0') 'no instaló'
        foreach ($l in 'TERCEROS.md', 'LICENSE.md') { Assert-Que (Test-Path -LiteralPath (Join-Path (Get-Rutas).Herramientas $l)) "falta $l" }
        Assert-Que ([IO.File]::ReadAllText((Get-Rutas).Redes) -like '*192.168.1.0/24*198.51.100.7*') 'lista'
        [IO.File]::AppendAllText((Get-Rutas).Redes, "203.0.113.9 # nueva`n"); [IO.File]::WriteAllText((Get-Rutas).Panel, 'viejo')
        $r = Invoke-Ventana (Join-Path $temporal 'Instalar.exe')
        Assert-Que ($r.Codigo -eq 0 -and $r.Texto -like 'Listo.*actualizado*') "no actualizó: $($r.Texto)"
        Assert-Que ([IO.File]::ReadAllText((Get-Rutas).Redes) -like '*203.0.113.9*' -and [IO.File]::ReadAllText((Get-Rutas).Panel) -ne 'viejo') 'pisó las redes o no cambió el panel'
        $quitar = Join-Path $temporal 'Quitar.exe'; Copy-Item -LiteralPath (Get-Rutas).Quitar -Destination $quitar
        $r = Invoke-Ventana $quitar
        Assert-Que ($r.Codigo -eq 0 -and -not (Test-Path -LiteralPath $script:RutaBase)) "no quitó: $($r.Texto)"
    }
    Prueba 'una lista mala no instala nada y dice qué renglón corregir' {
        $r = Invoke-Ventana (New-InstaladorPrueba) '192.168.1.5/24'
        Assert-Que ($r.Codigo -eq 1 -and $r.Texto -like '*Renglón 1*¿Quisiste decir 192.168.1.0/24?*') "$($r.Codigo): $($r.Texto)"
        Assert-Que (-not (Test-Path -LiteralPath $script:RutaBase)) 'instaló'
    }
    } else {
    Prueba 'pide tu dirección si no la puede saber, y muestra la falla si no arranca' {
        $r = Invoke-Ventana (New-InstaladorPrueba "`$script:F.Sesion = [pscustomobject]@{ Tipo = 'Desconocida' }") "192.168.1.0/24`n2001:db8:10:20::/64`n198.51.100.7"
        Assert-Que ($r.Codigo -eq 0) "$($r.Texto)"
        Remove-Item -LiteralPath $script:RutaBase -Recurse -Force; Remove-Item (Join-Path $temporal '*') -Recurse -Force
        $r = Invoke-Ventana (New-InstaladorPrueba "`$script:F.Falla['Start-SisServicio'] = `$true")
        Assert-Que ($r.Codigo -eq 1 -and $r.Texto -like 'No se instaló: falla simulada*' -and -not (Test-Path -LiteralPath $script:RutaBase)) "$($r.Texto)"
    }
    Prueba 'el programa que se entrega pide permiso de administrador y no lleva nada de las pruebas' {
        $exe = Join-Path $temporal 'x.exe'
        New-ProgramaIDS -Salida $exe -Titulo 'x' -Codigo (Join-Path $raiz 'instalador\Instalador.cs') -Recursos @{} -Version '0.0.1'
        $texto = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($exe))
        Assert-Que ($texto -like '*level="requireAdministrator"*' -and $texto -notlike '*Automatico*') 'compilado como prueba'
    }
    }
    }

    if ($Parte -eq 'panel') {
    Write-Host 'Panel'
    . (Join-Path $raiz 'instalador\compilar.ps1')
    Prueba 'desbloquea una dirección y deja las demás' {
        Install-Prueba; Enable-Bloqueo -Confirmo; Send-Intentos '8.8.4.4'; Send-Intentos '2a00:1450::9'; Send-Intentos '9.9.9.9'; Invoke-CicloFalso
        Unblock-Direcciones '8.8.4.4', '2A00:1450:0::9'; Invoke-CicloFalso
        Assert-Que (((Get-Bloqueadas) -join ',') -eq '9.9.9.9') "$(Get-Bloqueadas)"
        Assert-Falla { Unblock-Direcciones "9.9.9.9`r`n1.1.1.1" } 'no es una dirección'
        $script:Motor.NoDesbloquea = $true; Assert-Falla { Unblock-Direcciones '9.9.9.9' } 'todavía tiene'
        Stop-SisServicio 'BeitonIDS' 1; Assert-Falla { Unblock-Direcciones '9.9.9.9' } 'apagado'
    }
    Prueba 'guardar la configuración: si algo está mal no cambia nada' {
        Install-Prueba; $r = Get-Rutas
        $antes = [IO.File]::ReadAllText($r.Redes) + [IO.File]::ReadAllText($r.Ajustes)
        Assert-Falla { Set-ConfiguracionIDS "192.168.1.0/24`n2001:db8:10:20::/64" $false 60 5 '' } '198.51.100.7'
        Assert-Falla { Set-ConfiguracionIDS '' $false 60 5 '' } 'vacía'
        Assert-Falla { Set-ConfiguracionIDS $listaBuena $true 0 5 '' } 'de 1 a'
        Assert-Falla { Set-ConfiguracionIDS $listaBuena $true 60 1 '' } 'de 3 a'
        $script:F.Servicios['BeitonIDS'].Estado = 'Stopped'; Assert-Falla { Set-ConfiguracionIDS $listaBuena $true 60 5 '' } 'apagado'
        Assert-Que (([IO.File]::ReadAllText($r.Redes) + [IO.File]::ReadAllText($r.Ajustes)) -ceq $antes) 'cambió algo'
    }
    Prueba 'bloqueo a quien insiste: se guarda, se lee igual y no acepta tiempos que no crecen' {
        Install-Prueba; $a = Get-AjustesActuales; Assert-Que ($a.HorasFuerte -eq 24 -and -not $a.AlPrimerFallo) 'de fábrica'
        foreach ($x in @(0, $false), @(24, $false), @(24, $true), @(8760, $false), @(-1, $true)) {
            Set-ConfiguracionIDS $listaBuena $true 90 4 '' $x[0] $x[1]
            $a = Get-AjustesActuales; Assert-Que ($a.Minutos -eq 90 -and $a.HorasFuerte -eq $x[0] -and $a.AlPrimerFallo -eq $x[1]) "$($x -join ' '): $a"
        }
        Enable-Bloqueo -Confirmo; Clear-Bloqueos; Resume-Observacion
        $a = Get-AjustesActuales; Assert-Que ($a.HorasFuerte -eq -1 -and $a.AlPrimerFallo) 'se perdió al quitar todo'
        Assert-Falla { Set-ConfiguracionIDS $listaBuena $false 120 5 '' 2 $false } 'más que el primero'
        Assert-Falla { Set-ConfiguracionIDS $listaBuena $false 60 5 '' 9000 $false } '8760'
    }
    Prueba 'servicios: apagar, intentos propios y regresar, siempre con IPBan detenido' {
        Install-Prueba; $r = Get-Rutas; Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false; $texto = { [IO.File]::ReadAllText($r.Config).Replace("`r", '') }; $fabrica = & $texto
        $lee = { (Get-ServiciosIDS | ForEach-Object { "$($_.Servicio)|$($_.Vigila)|$($_.Intentos)" }) -join ',' }
        Assert-Que ((& $lee) -eq 'RDP|True|0,ActiveDirectory|True|0,FTP|True|0,FileMaker|True|0,MSSQL|True|0,MySQL|True|0') (& $lee)
        Send-Intentos '9.9.9.9'; Invoke-CicloFalso
        $script:F.Llamadas.Clear(); Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false @('RDP|True|0', 'MSSQL|True|0', 'MySQL|True|0')
        Assert-Que (-not ($script:F.Llamadas -match 'Servicio')) 'reinició sin cambios'
        Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false @('RDP|True|3', 'MSSQL|True|0', 'MySQL|False|0')
        Assert-Que ((($script:F.Llamadas -match 'S.*-SisServicio') -join ',') -eq 'Stop-SisServicio,Start-SisServicio') "$($script:F.Llamadas)"
        Assert-Que ((& $lee) -eq 'RDP|True|3,ActiveDirectory|True|0,FTP|True|0,FileMaker|True|0,MSSQL|True|0,MySQL|False|0') (& $lee)
        $x = New-Object Xml.XmlDocument; $x.Load($r.Config)
        Assert-Que ($x.SelectNodes("//ExpressionsToBlock//Group[Source='RDP' and FailedLoginThreshold='3']").Count -eq 2 -and $x.SelectNodes("//ExpressionsToNotify//Group").Count -eq 1 -and $x.InnerXml.Contains('<![CDATA[ ^(?<log>4625)$ ]]>')) 'el archivo'
        Assert-Que ((Get-Bloqueadas) -contains '9.9.9.9') 'soltó un bloqueo'
        Send-Intentos '8.8.4.4' 3; Invoke-CicloFalso; Assert-Que ((Get-Bloqueadas) -contains '8.8.4.4') 'no usó los intentos propios'
        Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false @('RDP|False|0'); Send-Intentos '8.8.8.8' 50; Invoke-CicloFalso; Assert-Que ((Get-Bloqueadas) -notcontains '8.8.8.8') 'vigiló uno apagado'
        Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false @('RDP|True|0', 'MSSQL|True|0', 'MySQL|True|0'); Assert-Que ((& $texto) -ceq $fabrica) 'no quedó como de fábrica'
        foreach ($malo in 'Otro|True|0', 'RDP|True|2', 'RDP|True', "RDP|True|5`n") { Assert-Falla { Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false @($malo) } '' }
        $script:F.Falla['Stop-SisServicio'] = $true; Assert-Falla { Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false @('RDP|True|4') } 'simulada'
        Assert-Que ((& $texto) -ceq $fabrica -and $script:F.Servicios['BeitonIDS'].Estado -eq 'Running') 'cambió algo sin detener'
    }
    Prueba 'reglas propias: detectan lo real, no se dejan engañar y no vacían los registros del cliente' {
        Install-Prueba
        $x = New-Object Xml.XmlDocument; $x.Load((Get-Rutas).Config)
        Assert-Que ($x.SelectNodes("//LogFile[MaxFileSize!='0']").Count -eq 0) 'IPBan vaciaría un registro'
        Assert-Que ([IO.File]::ReadAllText((Get-Rutas).ConfigFabrica) -ceq $configIPBan) 'el original cambió'
        # Igual que IPBan: texto sin CR, entre saltos de línea y con estas opciones.
        $halla = { param($id, $texto)
            $re = New-Object Text.RegularExpressions.Regex $x.SelectSingleNode("//LogFile[Id='$id']/FailedLoginRegex").InnerText.Trim(), 'IgnoreCase, CultureInvariant, Multiline'
            ($re.Matches("`n$texto`n") | ForEach-Object { "$($_.Groups['ipaddress_exact'].Value)|$($_.Groups['username'].Value)" }) -join ',' }
        $ftp = @('#Fields: date time c-ip cs-username s-ip s-port cs-method cs-uri-stem sc-status sc-win32-status sc-substatus x-session x-fullpath', '2025-03-20 07:40:27 203.0.113.5 - 192.0.2.1 21 USER Jason 331 0 0 849d7cae -',
            '2025-03-20 07:40:29 203.0.113.5 - 192.0.2.1 21 PASS *** 530 1326 41 849d7cae -', '2025-03-20 07:40:30 2001:db8::9 - ::1 21 PASS anonymous@ 530 1326 42 1a -',
            '2025-03-20 07:41:00 203.0.113.6 ana 192.0.2.1 21 PASS *** 230 0 0 2b /', '2025-03-20 07:42:00 203.0.113.7 ana 192.0.2.1 21 PASS *** 530 5 1 3c /', '2025-03-20 07:43:00 203.0.113.8 - 192.0.2.1 21 USER PASS 331 1326 0 4d -')
        Assert-Que ((& $halla 'BeitonIDS_FTP' ($ftp -join "`n")) -eq '203.0.113.5|-,2001:db8::9|-') "FTP: $(& $halla 'BeitonIDS_FTP' ($ftp -join "`n"))"
        $f = { param($cliente, $cuenta, $n = 661) "2021-01-15 21:04:24.975 -0500`tWarning`t$n`tSRV1`tSECURITY: Client `"$cliente`" authentication failed on database `"a.fmp12`" using `"$cuenta`"." }
        foreach ($caso in @((& $f '[WebDirect-6517D] [203.0.113.5]' 'ana@ejemplo.com [fmwebdirect]'), '203.0.113.5|ana@ejemplo.com'), @((& $f 'Ana (PC1) [203.0.113.5]' 'admin [fmapp]'), '203.0.113.5|admin'), @((& $f 'Ana [2001:db8::9]' 'admin '), '2001:db8::9|admin'),
            @((& $f 'x [8.8.8.8] (y) [203.0.113.5]' 'z'), '203.0.113.5|z'), @((& $f 'x [8.8.8.8]" authentication failed on database "a" using "b [c]". [203.0.113.5]' 'z'), ''),
            @((& $f 'x [203.0.113.5]' '"`tClient "y [8.8.8.8]" authentication failed on database "a" using "b'), ''), @((& $f 'x [203.0.113.5]' 'z' 730), ''), @((& $f 'x [servidor]' 'z'), '')) {
            $r = & $halla 'BeitonIDS_FileMaker' $caso[0]; Assert-Que ($r -eq $caso[1]) "FileMaker: $($caso[0]) dio $r"
        }
        $g = $x.SelectSingleNode("//Group[Id='BeitonIDS_ActiveDirectory']")
        $ev = { param($id, $estado) $d = New-Object Xml.XmlDocument; $d.LoadXml("<Event><System><EventID>$id</EventID></System><EventData><Data Name='TargetUserName'>ana</Data><Data Name='Status'>$estado</Data><Data Name='IpAddress'>::ffff:203.0.113.5</Data></EventData></Event>")
            -not @($g.SelectNodes('Expressions/Expression') | Where-Object { $n = $d.SelectSingleNode($_.XPath); -not $n -or $n.InnerText -notmatch $_.Regex.InnerText.Trim() }).Count }
        Assert-Que ((& $ev 4771 '0x18') -and -not (& $ev 4771 '0x17') -and -not (& $ev 4776 '0x18')) 'Active Directory'
        Assert-Que ($x.InnerXml -notmatch 'BeitonIDS_[A-Za-z]+</Id>(?:(?!</LogFile>|</Group>).)*\(\?<ipaddress>') 'buscaría nombres en el DNS'
    }
    Prueba 'actualizar desde una versión sin reglas propias las agrega, corta la salida y respeta lo elegido' {
        Install-Prueba; Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false; Send-Intentos '9.9.9.9'; Invoke-CicloFalso
        # Como lo dejaba la 0.5: sin reglas propias, sin regla de salida y MySQL apagado.
        $r = Get-Rutas; $script:F.Salida = $null
        [IO.File]::WriteAllText($r.Config, ($configIPBan -replace '<Group><Id>MySQL_Failed.*', '')); $ajustes = [IO.File]::ReadAllText($r.Ajustes)
        Assert-Que ((Get-EstadoIDS).Problemas -like '*salir a internet*') 'no avisa que falta la regla'
        $script:F.Llamadas.Clear(); Update-IDS (Join-Path $temporal 'paquete')
        Assert-Que ((($script:F.Llamadas -match 'S.*-SisServicio') -join ',') -eq 'Stop-SisServicio,Start-SisServicio') "$($script:F.Llamadas)"
        Assert-Que (((Get-ServiciosIDS | ForEach-Object { "$($_.Servicio)|$($_.Vigila)" }) -join ',') -eq 'RDP|True,ActiveDirectory|True,FTP|True,FileMaker|True,MSSQL|True,MySQL|False') 'servicios'
        Assert-Que ($script:F.Salida -eq $r.Ejecutable -and -not (Get-EstadoIDS).Problemas -and [IO.File]::ReadAllText($r.Ajustes) -ceq $ajustes -and (Get-Bloqueadas) -contains '9.9.9.9') "quedó mal: $((Get-EstadoIDS).Problemas)"
    }
    Prueba 'en un controlador de dominio anota las contraseñas equivocadas, y al quitar lo regresa' {
        $script:F.Controlador = $true; Install-Prueba
        Assert-Que ($script:F.Kerberos -eq 3 -and -not (Get-EstadoIDS).Problemas) "auditoría $($script:F.Kerberos)"
        Update-IDS (Join-Path $temporal 'paquete'); Assert-Que ((Read-Estado).kerberosAntes -eq 1) 'perdió cómo estaba'
        $script:F.Kerberos = 1; Assert-Que ((Get-EstadoIDS).Problemas -like '*Active Directory*') 'no avisa'; $script:F.Kerberos = 3
        Uninstall-IDS; Assert-Que ($script:F.Kerberos -eq 1 -and $script:F.Auditoria -eq 1 -and -not $script:F.Salida) 'no lo regresó'
    }
    Prueba 'si nadie confirma, el bloqueo se quita solo; si confirma, se queda' {
        Install-Prueba; $r = Get-Rutas; $vence = { [IO.File]::WriteAllText($r.PorConfirmar, '2020-01-01T00:00:00Z') }
        Assert-Falla { Confirm-Bloqueo } 'No hay un bloqueo'
        Enable-Bloqueo -Confirmo; Assert-Que ($script:F.Relevo -like '*soltar*' -and (Get-PanelIDS).PorConfirmar) 'no quedó la espera'
        $antes = Read-PorConfirmar; Set-ConfiguracionIDS $listaBuena $true 90 5 '' 24 $false; Assert-Que ((Read-PorConfirmar) -eq $antes) 'guardar otra cosa alargó la espera'
        Invoke-Soltar; Assert-Que ((Get-PanelIDS).Observando -eq $false) 'lo quitó antes de tiempo'
        Confirm-Bloqueo; Assert-Que (-not $script:F.Relevo -and -not (Read-PorConfirmar)) 'no confirmó'
        Invoke-Soltar; Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false; Assert-Que (-not (Get-PanelIDS).Observando -and -not (Read-PorConfirmar)) 'volvió a pedir o lo quitó'

        Set-ConfiguracionIDS $listaBuena $false 60 5 '' 24 $false; Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false; Send-Intentos '8.8.4.4'; Invoke-CicloFalso; & $vence
        $script:F.Falla['Remove-SisRegla'] = $true; Assert-Falla { Invoke-Soltar } 'No se completó'; Assert-Que ($script:F.Relevo -and (Read-PorConfirmar)) 'no lo intentaría otra vez'; $script:F.Falla.Clear()
        Invoke-Soltar; $p = Get-PanelIDS
        Assert-Que ($p.Observando -and $p.Corriendo -and $p.Soltado -and -not $p.PorConfirmar -and -not $script:F.Relevo -and (Get-Bloqueadas).Count -eq 0) 'no soltó'
        Enable-Bloqueo -Confirmo; Assert-Que (-not (Get-PanelIDS).Soltado) 'sigue el aviso'; Set-ConfiguracionIDS $listaBuena $false 60 5 '' 24 $false; Assert-Que (-not $script:F.Relevo) 'observar no quitó la espera'
        Enable-Bloqueo -Confirmo; Clear-Bloqueos; Assert-Que (-not $script:F.Relevo -and -not (Read-PorConfirmar)) 'quitar todo no quitó la espera'
        Resume-Observacion; $script:F.Falla['Set-SisRelevo'] = $true; Assert-Falla { Enable-Bloqueo -Confirmo } 'No se activó'
        Assert-Que ((Get-PanelIDS).Observando -and -not (Read-PorConfirmar)) 'bloqueó sin red de seguridad'; $script:F.Falla.Clear()
        Enable-Bloqueo -Confirmo; Uninstall-IDS; Assert-Que (-not $script:F.Relevo) 'quedó la tarea'
    }
    Prueba 'busca versiones nuevas y dice qué mejoran, sin bajar ni instalar nada, y nunca una anterior ni la misma' {
        Install-Prueba; Assert-Que ($script:F.Buscador -like '*buscar-actualizaciones.ps1*' -and (Get-PanelIDS).AvisaVersion) 'no quedó programada'
        New-Publicada '99.0.0'; $script:F.Llamadas.Clear(); [void](Find-ActualizacionIDS); $p = Get-PanelIDS
        Assert-Que ($p.Disponible -eq '99.0.0' -and $p.MostrarAviso -and $p.Mejoras -eq "Mejora uno`nMejora dos") "aviso: $($p.Mejoras)"
        Assert-Que (@($script:F.Llamadas -eq 'Save-SisDescarga').Count -eq 2 -and -not @(Get-ChildItem (Get-Rutas).Descargas -Filter *.exe).Count) 'bajó el instalador sin preguntar'
        # Cuando la persona dice que sí; la segunda vez no vuelve a bajar lo que ya tiene.
        Assert-Que ([IO.File]::ReadAllText((Receive-ActualizacionIDS)) -eq 'instalador nuevo') 'no lo bajó'
        $script:F.Llamadas.Clear(); [void](Receive-ActualizacionIDS); Assert-Que (@($script:F.Llamadas -eq 'Save-SisDescarga').Count -eq 2) 'bajó otra vez'
        foreach ($v in '0.0.1', $script:VersionIDS) { New-Publicada $v; Assert-Que (-not (Receive-ActualizacionIDS) -and -not (Get-PanelIDS).Disponible -and (Get-PanelIDS).Revisado) "ofreció $v" }
    }
    Prueba 'si no la instalan, avisa una vez por semana: en el panel y en el icono' {
        Install-Prueba; New-Publicada '99.0.0'; [void](Find-ActualizacionIDS); $r = Get-Rutas; $v = New-Object Vigia $r.Base; $mia = [Version]'0.7.0.0'; $hoy = [DateTime]::Now
        Assert-Que ($v.RevisarVersion($mia, $hoy) -like 'Hay una actualización disponible: 99.0.0*') 'no avisó'
        Assert-Que ($null -eq $v.RevisarVersion($mia, $hoy.AddDays(6.9)) -and $null -eq (New-Object Vigia $r.Base).RevisarVersion($mia, $hoy.AddDays(1))) 'avisó antes de la semana'
        Assert-Que ((Get-PanelIDS).MostrarAviso) 'el panel lo escondió sin que dijeran que no'
        Assert-Que ($v.RevisarVersion($mia, $hoy.AddDays(7.1))) 'no lo recordó a la semana'
        Suspend-AvisoVersion; Assert-Que (-not (Get-PanelIDS).MostrarAviso -and (Get-PanelIDS).Disponible -eq '99.0.0' -and $null -eq $v.RevisarVersion($mia, $hoy.AddDays(6.9))) 'no respetó «Ahora no»'
        [IO.File]::WriteAllText($r.AvisoVersion, "99.0.0|$($hoy.AddDays(-7.1).ToString('yyyy-MM-dd HH:mm:ss'))|pospuesto"); Assert-Que ((Get-PanelIDS).MostrarAviso -and $v.RevisarVersion($mia, $hoy)) 'no volvió a la semana'
        Suspend-AvisoVersion; New-Publicada '99.0.1'; [void](Find-ActualizacionIDS); Assert-Que ((Get-PanelIDS).MostrarAviso -and $v.RevisarVersion($mia, $hoy) -like '*99.0.1*') 'calló una versión distinta'
        [IO.File]::WriteAllText($r.AvisoVersion, 'basura'); Assert-Que ((Get-PanelIDS).MostrarAviso -and $v.RevisarVersion($mia, $hoy)) 'archivo dañado'
        Remove-Item $r.AvisoVersion; Assert-Que ($null -eq $v.RevisarVersion([Version]'99.0.1.0', $hoy)) 'avisó ya instalada'
        Assert-Que ((Get-PanelIDS).MostrarAviso) 'antes de apagarlo'; Set-AvisaVersion $false; Assert-Que ($null -eq $v.RevisarVersion($mia, $hoy) -and -not (Get-PanelIDS).MostrarAviso) 'avisó apagado'
    }
    Prueba 'no instala nada que no haya firmado Beiton, aunque esté en GitHub' {
        Install-Prueba; $json = "$script:Origen/latest/download/actualizar.json"; $firma = "$script:Origen/latest/download/actualizar.firma"; $exe = "$script:Origen/download/v99.0.0/Beiton-IDS-Instalar.exe"
        $texto = { param($t) [Text.Encoding]::UTF8.GetBytes($t) }
        New-Publicada '99.0.0'; $script:F.Internet[$exe] = & $texto 'instalador malo!'; Assert-Falla { Receive-ActualizacionIDS } 'no es el que firmó'      # mismo tamaño
        New-Publicada '99.0.0'; $script:F.Internet[$exe] = & $texto ('x' * 500); Assert-Falla { Receive-ActualizacionIDS } 'más grande'
        New-Publicada '99.0.0'; $script:F.Internet[$json] = & $texto ([Text.Encoding]::UTF8.GetString($script:F.Internet[$json]).Replace('99.0.0', '99.0.1')); Assert-Falla { Receive-ActualizacionIDS } 'firma de Beiton'
        foreach ($mala in 'basura', 'QUJD', ' ') { New-Publicada '99.0.0'; $script:F.Internet[$firma] = & $texto $mala; Assert-Falla { Receive-ActualizacionIDS } 'firma de Beiton' }
        # Otra llave, bien hecha pero que no es la de Beiton.
        New-Publicada '99.0.0'; $buena = $script:LlavePublica; $otra = Join-Path $temporal 'otra'; . (Join-Path $raiz 'instalador\firmar.ps1')
        $script:LlavePublica = New-LlaveIDS $otra; Assert-Falla { Receive-ActualizacionIDS } 'firma de Beiton'
        Assert-Falla { New-FichaIDS (Join-Path $temporal 'sube\x.exe') '99.0.0' $script:LlavePrueba $script:LlavePublica (Join-Path $temporal 'sube\novedades.json') } 'no es la pareja'; Assert-Falla { New-FichaIDS (Join-Path $temporal 'sube\x.exe') '97.0.0' $script:LlavePrueba $script:LlavePublica (Join-Path $temporal 'sube\novedades.json') } 'Faltan las mejoras'; Assert-Falla { New-LlaveIDS $otra } 'Ya existe'
        $script:LlavePublica = ''; Assert-Falla { Receive-ActualizacionIDS } 'no trae la llave'; $script:LlavePublica = $buena
        # Firmada, pero con una ruta metida en la versión.
        New-Publicada '99.0.0'; New-Publicada '9/../../x' -ErrorAction SilentlyContinue; Assert-Falla { Receive-ActualizacionIDS } 'mal hecha'
        $script:F.Internet = @{}; Assert-Falla { Receive-ActualizacionIDS } 'No se pudo bajar'; Assert-Que ((Get-PanelIDS).FallaActualizar -like '*GitHub*') 'no lo dice'
        Assert-Que (-not @(Get-ChildItem (Get-Rutas).Descargas -Filter *.exe).Count) 'dejó algo malo'
    }
    Prueba 'apagar el aviso quita la tarea, y actualizar a mano no la vuelve a encender' {
        Install-Prueba; Set-ConfiguracionIDS $listaBuena $false 60 5 '' 24 $false -AvisaVersion $false
        Assert-Que (-not $script:F.Buscador -and -not (Get-PanelIDS).AvisaVersion) 'no la quitó'
        Update-IDS (Join-Path $temporal 'paquete'); Set-ConfiguracionIDS $listaBuena $false 60 5 '' 24 $false; Assert-Que (-not $script:F.Buscador) 'se encendió sola'
        Set-ConfiguracionIDS $listaBuena $false 60 5 '' 24 $false -AvisaVersion $true; Assert-Que ($script:F.Buscador -and (Get-PanelIDS).AvisaVersion) 'no se encendió'
        $script:F.Falla['Set-SisBuscador'] = $true; Update-IDS (Join-Path $temporal 'paquete'); $script:F.Falla.Clear(); Assert-Que ((Get-PanelIDS).FallaActualizar -like '*programar*') 'no lo dijo'
        Update-IDS (Join-Path $temporal 'paquete'); Assert-Que ($script:F.Buscador -and -not (Get-PanelIDS).FallaActualizar -and (Read-Estado).versionIDS -eq $script:VersionIDS) 'no la puso'; Uninstall-IDS; Assert-Que (-not $script:F.Buscador) 'quedó la tarea'
    }
    Prueba 'consejos: dice lo que falta y calla lo que está bien' {
        Install-Prueba; Assert-Que ((Get-ConsejosIDS).Consejos.Count -eq 4) 'recién instalado'
        Set-ConfiguracionIDS $listaBuena $true 60 5 '' 24 $false; $script:F.Seguridad = [pscustomobject]@{ EscritorioRemoto = $true; ExigeNLA = $true; Smb1 = $null; AdministradorActivo = $false }
        $c = Get-ConsejosIDS; Assert-Que ($c.Consejos.Count -eq 0 -and $c.SinDato -eq 'SMB 1') "$($c.Consejos) / $($c.SinDato)"
    }
    Prueba 'guardar activa el bloqueo, y quitar todo conserva los ajustes' {
        Install-Prueba; Set-ConfiguracionIDS "$listaBuena`n203.0.113.0/24" $true 1500 7 ''
        $a = Get-AjustesActuales; Assert-Que (-not $a.Observando -and $a.Minutos -eq 1500 -and $a.Intentos -eq 7) "$a"
        Send-Intentos '203.0.113.5' 50; Send-Intentos '8.8.4.4' 6; Invoke-CicloFalso; Assert-Que ((Get-Bloqueadas).Count -eq 0) 'bloqueó de más'
        Send-Intentos '8.8.4.4' 1; Invoke-CicloFalso; Assert-Que ((Get-Bloqueadas).Count -eq 1) 'no bloqueó'
        Clear-Bloqueos; Resume-Observacion
        $a = Get-AjustesActuales; Assert-Que ($a.Observando -and $a.Minutos -eq 1500 -and $a.Intentos -eq 7) "$a"
    }
    Prueba 'actualizar no toca servicio, bloqueos, ajustes ni redes, y pide cerrar el panel' {
        Install-Prueba; Set-AvisosVistos '2026-01-02 03:04:05'; Set-ConfiguracionIDS "$listaBuena`n203.0.113.0/24" $true 90 6 ''; Send-Intentos '8.8.4.4' 6; Invoke-CicloFalso
        $r = Get-Rutas; $antes = [IO.File]::ReadAllText($r.Redes) + [IO.File]::ReadAllText($r.Ajustes); $copia = Join-Path $temporal 'paquete'
        $abierto = [IO.File]::Open($r.Panel, 'Open', 'Read', 'Read'); try { Assert-Falla { Update-IDS $copia } 'Ciérralo'; Assert-Falla { Uninstall-IDS } 'Ciérralo' } finally { $abierto.Dispose() }
        Assert-Que $script:F.IconoAbierto 'el icono no volvió'
        $script:F.Llamadas.Clear(); Update-IDS $copia
        Assert-Que (-not ($script:F.Llamadas -match 'Servicio|Regla$|Set-SisAuditoria')) "$($script:F.Llamadas)"
        Assert-Que ((Get-PanelIDS).AvisosVistos -eq '2026-01-02 03:04:05') 'perdió los avisos vistos'
        Assert-Que (([IO.File]::ReadAllText($r.Redes) + [IO.File]::ReadAllText($r.Ajustes)) -ceq $antes -and (Get-Bloqueadas).Count -eq 1) 'cambió la configuración'
        Assert-Que $script:F.IconoAbierto 'el icono no volvió al actualizar'
        [IO.File]::WriteAllText((Join-Path $copia 'ipban.json'), '{"version":"9.9"}'); Assert-Falla { Update-IDS $copia } 'cambiar de versión'
    }
    Prueba 'permisos reales: quien no es administrador abre el panel, pero no lee la configuración' {
        # Los permisos de verdad, sobre una carpeta temporal de esta prueba.
        $solo = Join-Path $temporal 'permisos'; [void](New-Item -ItemType Directory $solo)
        $codigo = [IO.File]::ReadAllText((Join-Path $paquete 'sistema.ps1'))
        & {
            . ([scriptblock]::Create($codigo))
            foreach ($n in 'panel.exe', 'redes.txt') { [IO.File]::WriteAllText((Join-Path $solo $n), 'x') }
            Protect-SisCarpeta $solo; Grant-SisLectura (Join-Path $solo 'panel.exe')
        }
        try {
            $acl = Get-Acl -LiteralPath (Join-Path $solo 'panel.exe')
            $usuarios = { param($a) @($a.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) | Where-Object { $_.IdentityReference.Value -eq 'S-1-5-32-545' }) }
            $u = & $usuarios $acl; Assert-Que ($u.Count -eq 1 -and "$($u[0].FileSystemRights)" -eq 'ReadAndExecute, Synchronize') "panel: $($u.FileSystemRights)"
            Assert-Que ((& $usuarios (Get-Acl -LiteralPath (Join-Path $solo 'redes.txt'))).Count -eq 0) 'cualquiera lee las redes'
            if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')) {
                Assert-Que ([IO.File]::ReadAllText((Join-Path $solo 'panel.exe')) -eq 'x') 'no se puede abrir el panel'
                Assert-Falla { [IO.File]::ReadAllText((Join-Path $solo 'redes.txt')) } 'denegado'
            }
        } finally { [void](& icacls.exe $solo /reset /T /C /Q) }
    }
    Prueba 'lee el registro de IPBan y no se confía del nombre de usuario' {
        $c = '2026-12-24 09:15:01.1234|WARN|IPBan|'
        $s = [Lector]::Leer($c + "Login failure: 8.8.4.4, ANA, RDP, 3, , reason: , id: RDP_AuditFailure"); Assert-Que ($s.Que -eq 'Intento fallido' -and $s.Direccion -eq '8.8.4.4' -and $s.Usuario -eq 'ANA' -and $s.Servicio -eq 'RDP') "$($s.Que)"
        $s = [Lector]::Leer($c + 'Login failure, ignoring whitelisted ip address 2a00:1450::9, a, b, RDP, reason: Regex .'); Assert-Que ($s.Direccion -eq '2a00:1450::9' -and $s.Usuario -eq 'a, b') 'observación'
        Assert-Que ([Lector]::Leer($c + 'Banning ip address: 8.8.4.4, user name: x, config blacklisted: False, count: 5, extra info: , duration: 01:00:00').Que -eq 'Bloqueo') 'bloqueo'
        Assert-Que ([Lector]::Leer($c + 'Un-banning ip address 8.8.4.4, ban expired').Que -eq 'Desbloqueo') 'desbloqueo'
        Assert-Que ([Lector]::Leer($c + 'Preparing ip address 8.8.4.4 for next ban time 1.00:00:00').Que -eq 'Desbloqueo') 'venció el primero'
        Assert-Que ([Lector]::Leer($c + 'Banning ip address: 8.8.4.4, user name: x, config blacklisted: False, count: 5, extra info: , duration: 01:00:00').Intentos -eq 5) 'cuántos intentos'
        Assert-Que ($null -eq [Lector]::Leer($c + 'Login failure: no-es-ip, x, RDP, 1, , reason: ') -and $null -eq [Lector]::Leer('basura')) 'basura'
        $malo = "a$([char]0x202E)b`t$('x' * 500)"; $l = [Lector]::Limpiar($malo); Assert-Que ($l.Length -eq 81 -and $l.StartsWith([string]('a' + [char]0xB7 + 'b' + [char]0xB7 + 'x'))) $l
    }
    Prueba 'el icono avisa una sola vez de cada bloqueo' {
        $motor = Join-Path $temporal 'motor'; [void](New-Item -ItemType Directory $motor); $log = Join-Path $motor 'logfile.txt'; $marca = Join-Path $temporal 'avisos-vistos.txt'
        $b = { param($hora, $ip) [IO.File]::AppendAllText($log, "2026-12-24 $hora.0001|WARN|IPBan|Banning ip address: $ip, user name: x, config blacklisted: False, count: 5, extra info: , duration: 01:00:00`n") }
        $v = New-Object Vigia $temporal; Assert-Que ($null -eq $v.Revisar()) 'avisó sin nada'
        & $b '10:00:00' '8.8.4.4'; Assert-Que ($v.Revisar() -eq 'Se bloqueó 8.8.4.4.' -and $v.Nuevos -eq 1) 'uno'; Assert-Que ($null -eq $v.Revisar()) 'repitió'
        [IO.File]::AppendAllText($log, "2026-12-24 10:00:05.0001|WARN|IPBan|Login failure: 1.1.1.1, x, RDP, 1, , reason: `n"); Assert-Que ($null -eq $v.Revisar()) 'avisó de un intento'
        & $b '10:00:10' '9.9.9.9'; & $b '10:00:11' '2a00:1450::9'; Assert-Que ($v.Revisar() -eq 'Se bloquearon 2 direcciones.' -and $v.Nuevos -eq 3) 'dos'
        $v = New-Object Vigia $temporal; Assert-Que ($v.Revisar() -eq 'Hay 3 bloqueos que no has visto.') 'al entrar'
        [IO.File]::WriteAllText($marca, '2026-12-24 10:00:10'); [void]$v.Revisar(); Assert-Que ($v.Nuevos -eq 1) 'marcados'
        $v = New-Object Vigia $temporal; Assert-Que ($v.Revisar() -eq 'Hay 1 bloqueo que no has visto.') 'al volver a entrar'
    }
    Prueba 'Windows entiende las tres tareas (se revisan, no se registran)' {
        $s = New-Object -ComObject Schedule.Service; $s.Connect(); $t = $s.NewTask(0)
        $h = [DateTime]'2026-12-24T15:00:00Z'; $t.XmlText = Get-XmlRelevo 'C:\A & B\x.exe' $h.ToUniversalTime()
        Assert-Que ($t.Actions.Item(1).Arguments -eq 'soltar' -and $t.Triggers.Item(1).StartBoundary -eq '2026-12-24T15:00:05Z' -and $t.Triggers.Item(1).Repetition.Interval -eq 'PT5M' -and $t.Triggers.Item(2).Type -eq 8 -and $t.Settings.StartWhenAvailable -and $t.Principal.UserId -match 'S-1-5-18|SYSTEM') 'la que suelta'
        $t = $s.NewTask(0); $t.XmlText = Get-XmlBuscador 'C:\Program Files\A & B\buscar-actualizaciones.ps1'
        Assert-Que ($t.Actions.Item(1).Arguments -like '*-File "C:\Program Files\A & B\buscar-actualizaciones.ps1"' -and (Test-Path $t.Actions.Item(1).Path) -and $t.Triggers.Item(1).Type -eq 2 -and $t.Triggers.Item(1).RandomDelay -eq 'PT4H' -and $t.Principal.UserId -match 'S-1-5-18|SYSTEM' -and $t.Settings.StartWhenAvailable) 'la que busca versiones'
        $t = $s.NewTask(0); $t.XmlText = Get-XmlIcono 'C:\Program Files\A & B\Beiton-IDS.exe'
        Assert-Que ($t.Actions.Item(1).Path -eq 'C:\Program Files\A & B\Beiton-IDS.exe' -and $t.Actions.Item(1).Arguments -eq 'icono') 'acción'
        Assert-Que ($t.Principal.GroupId -and $t.Principal.RunLevel -eq 1 -and $t.Triggers.Item(1).Type -eq 9 -and $t.Settings.ExecutionTimeLimit -eq 'PT0S' -and $t.Settings.MultipleInstances -eq 0) 'ajustes'
    }
    Prueba 'el panel real compila y pide administrador (no se abre)' {
        $exe = Join-Path $temporal 'real.exe'; New-PanelIDS -Salida $exe -Paquete $paquete -Version '0.0.1'
        Assert-Que ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($exe)).Contains('requireAdministrator')) 'no pide administrador'
    }
    Prueba 'el panel completo, con el Windows falso: ver, buscar, desbloquear, redes, ajustes y emergencia' {
        $e = New-Escenario; $prueba = Join-Path $temporal 'prueba.ps1'; $sistema = Join-Path $e.Paquete 'sistema.ps1'
        $falso = foreach ($a in 'sistema-falso.ps1', 'motor-falso.ps1') { [IO.File]::ReadAllText((Join-Path $PSScriptRoot $a)) }
        [IO.File]::WriteAllText($sistema, (($falso -join "`n") + "`nNew-Falso; New-MotorFalso; `$script:RutaBase = '$script:RutaBase'; `$script:EsperaMaxima = 2"), (New-Object Text.UTF8Encoding $true))
        $hora = { param($h) [DateTime]::Now.AddHours(-$h).ToString('yyyy-MM-dd HH:mm:ss') + '.0001|WARN|IPBan|' }
        $registro = @("$(& $hora 30)Login failure: 8.8.4.4, viejo, RDP, 1, , reason: ", "$(& $hora 2)Login failure: 8.8.4.4, Administrador, RDP, 1, , reason: , id: RDP_AuditFailure",
            "$(& $hora 2)Login failure: 2a00:1450::9, sa, MSSQL, 5, , reason: ", "$(& $hora 1)Login failure: 2a00:1450::9, sa, MSSQL, 5, , reason: ",
            "$(& $hora 1)Banning ip address: 8.8.4.4, user name: Administrador, config blacklisted: False, count: 5, extra info: , duration: 01:00:00") -join "`n"
        [IO.File]::WriteAllText($prueba, @"
`$ErrorActionPreference = 'Continue'     # en un Windows en español, este módulo avisa que no halla sus textos; el panel real no lo usa
Import-Module Microsoft.PowerShell.Archive -ErrorAction SilentlyContinue
`$ErrorActionPreference = 'Stop'
Install-IDS -Paquete '$($e.Paquete)' -Zip '$($e.Zip)' -Redes '$($e.Redes)' -TengoOtraEntrada
Enable-Bloqueo -Confirmo
`$script:Motor.Ahora = [DateTime]::UtcNow
1..5 | ForEach-Object { Send-Evento4625 '8.8.4.4' 'Administrador'; Send-Evento4625 '2a00:1450::9' 'sa' }
Invoke-CicloFalso
[IO.File]::AppendAllText((Get-Rutas).Registro, "``n" + @'
$registro
'@ + "``n")
"@, (New-Object Text.UTF8Encoding $true))
        New-Publicada '99.0.0'
        $red = foreach ($u in $script:F.Internet.Keys) { "`$script:F.Internet['$u'] = [Convert]::FromBase64String('$([Convert]::ToBase64String($script:F.Internet[$u]))')" }
        [IO.File]::AppendAllText($prueba, "`n`$script:LlavePublica = '$script:LlavePublica'`n" + ($red -join "`n"))
        $exe = Join-Path $temporal 'panel.exe'; New-PanelIDS -Salida $exe -Paquete $e.Paquete -Version '0.0.1' -ScriptPrueba $prueba
        $fotos = Join-Path $temporal 'fotos'; [void](New-Item -ItemType Directory $fotos)
        $inicio = New-Object Diagnostics.ProcessStartInfo $exe, "`"$fotos`""; $inicio.UseShellExecute = $false
        $p = [Diagnostics.Process]::Start($inicio)
        if (-not $p.WaitForExit(60000)) { $p.Kill(); throw 'el panel no terminó' }
        if ($env:BEITONIDS_CAPTURAS) { Get-ChildItem $fotos -Filter *.png | ForEach-Object { Copy-Item $_.FullName (Join-Path $env:BEITONIDS_CAPTURAS "panel-$($_.Name)") } }
        $fallas = Join-Path $fotos 'fallas.txt'
        if (Test-Path $fallas) { throw [IO.File]::ReadAllText($fallas) }
        Assert-Que ($p.ExitCode -eq 0) "salió con $($p.ExitCode)"
    }
    }

} finally {
    if (Test-Path -LiteralPath $temporal) { Remove-Item -LiteralPath $temporal -Recurse -Force }
    if ($script:LlavePrueba -and (Test-Path -LiteralPath $script:LlavePrueba)) { Remove-Item -LiteralPath $script:LlavePrueba -Force }
}

Write-Host "$Parte`: $script:Bien bien, $($script:Mal.Count) mal"
if ($script:Mal.Count) { exit 1 }
exit 0
