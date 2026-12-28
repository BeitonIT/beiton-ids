# Beiton IDS: reglas del paquete. Aquí no se toca Windows directamente; eso va en sistema.ps1 (funciones *-Sis*).
# Las pruebas cargan este mismo archivo con un sistema falso.

$script:VersionIDS = '0.7.0'
$script:Icono = 'Beiton IDS - icono'
$script:Nombre = 'BeitonIDS'
$script:Prefijo = 'BeitonIDS_'
$script:GrupoIPBan = 'IPBan'            # IPBan pone este grupo a todas las reglas que crea
$script:AuditoriaInicio = '{0CCE9215-69AE-11D9-BED3-505054503030}'   # subcategoría "Inicio de sesión" (evento 4625)
$script:AuditoriaKerberos = '{0CCE9242-69AE-11D9-BED3-505054503030}' # subcategoría "Servicio de autenticación Kerberos" (evento 4771); solo en controladores de dominio
$script:ReglaSalida = 'Beiton IDS - sin salida a internet'
$script:Relevo = 'Beiton IDS - soltar si nadie confirma'
$script:MinutosConfirmar = 10
$script:Buscador = 'Beiton IDS - buscar actualizaciones'
$script:Origen = 'https://github.com/BeitonIT/beiton-ids/releases'
$script:LlavePublica = '<RSAKeyValue><Modulus>tMKpe0i/ttBPndgbY3rOEJgk3fayKm5W7k4AJNSXoWAhnJSnHBum94FnBoYw2bYmpMFsodKukogk6f+Pi07JbW7TEDMbFFzslBqf9Kbr/Qj+UDbwOSofqhhohSK/+WeCcCnvVdeWvdI2TQ3EBh+tDOsEKpWCOJDDRH4fzZ+t6aIIrdnCSc+/lj+9BV3QSICn05ME8WcTp0OpMsPGIVZnV4/9j7rvMnaXMUiMHo5d3TTfA012S1709vKgasqber+lB6GYg+Y81YTPZ0ZFgDJx087FtPKydynSH8OEHMuoyuyo3qurDsj4uula4IZhxw2mwbXFZVfXgTDPAFtJ0ikPzoEtENgweVcpIaugTbdA7vwm1F8tH5khl/5A4WCkUP0H8fIiG8uBS4Butcggxs/kmi/mYV3XRGscY2i4RyRlYJ/qlwj6KP/9jftXIMfOTSwmsMAHXxlDGU8GqRYdq0CUMIaJd9JUfMY9GhBccT0XH8T69PM73pGsdctu7FQ98eUB</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'               # con ella se comprueba la firma de cada versión; la pone llave.ps1
$script:RegexObservar = '.'             # todo cuenta como red segura: se registra y nunca se bloquea
if (-not $script:RutaBase) { $script:RutaBase = Join-Path $env:ProgramFiles 'BeitonIDS' }
if ($null -eq $script:EsperaMaxima) { $script:EsperaMaxima = 60 }

function Get-Rutas {
    $motor = Join-Path $script:RutaBase 'motor'
    [pscustomobject]@{
        Base         = $script:RutaBase
        Motor        = $motor
        Herramientas = Join-Path $script:RutaBase 'herramientas'
        Redes        = Join-Path $script:RutaBase 'redes-seguras.txt'
        Quitar       = Join-Path $script:RutaBase 'Beiton-IDS-Quitar.exe'
        Panel        = Join-Path $script:RutaBase 'Beiton-IDS.exe'
        Avisos       = Join-Path $script:RutaBase 'avisos-vistos.txt'
        Estado       = Join-Path $script:RutaBase 'estado.json'
        PorConfirmar = Join-Path $script:RutaBase 'por-confirmar.txt'
        Soltado      = Join-Path $script:RutaBase 'soltado.txt'
        SinAvisar = Join-Path $script:RutaBase 'sin-avisar.txt'
        Actualizacion = Join-Path $script:RutaBase 'actualizacion.json'
        AvisoVersion = Join-Path $script:RutaBase 'aviso-version.txt'
        Descargas    = Join-Path $script:RutaBase 'descargas'
        Ejecutable   = Join-Path $motor 'DigitalRuby.IPBan.exe'
        Config       = Join-Path $motor 'ipban.config'
        ConfigFabrica = Join-Path $script:RutaBase 'ipban-fabrica.config'
        Ajustes      = Join-Path $motor 'ipban.override.config'
        Registro     = Join-Path $motor 'logfile.txt'
        BaseDatos    = Join-Path $motor 'ipban.sqlite'
    }
}

function Write-TextoSeguro([string]$Ruta, [string]$Texto) {
    # Escribe aparte y cambia el archivo de un golpe: IPBan nunca lee uno a medias.
    $temporal = "$Ruta.nuevo"
    [IO.File]::WriteAllText($temporal, $Texto, (New-Object Text.UTF8Encoding($false)))
    if (-not [IO.File]::Exists($Ruta)) { [IO.File]::Move($temporal, $Ruta); return }
    for ($intento = 1; ; $intento++) {
        # IPBan puede tenerlo abierto un instante.
        try { [IO.File]::Replace($temporal, $Ruta, [NullString]::Value); return }
        catch { if ($intento -ge 10) { throw }; Start-Sleep -Milliseconds 300 }
    }
}

function Wait-Condicion([scriptblock]$Condicion, [int]$Segundos = $script:EsperaMaxima) {
    $limite = [DateTime]::UtcNow.AddSeconds($Segundos)
    while ($true) {
        if (& $Condicion) { return $true }
        if ([DateTime]::UtcNow -ge $limite) { return $false }
        Start-Sleep -Milliseconds 500
    }
}

# ---------- Redes seguras ----------

function Get-InicioRed([Net.IPAddress]$Ip, [int]$Prefijo) {
    $inicio = $Ip.GetAddressBytes()
    for ($bit = $Prefijo; $bit -lt 8 * $inicio.Length; $bit++) {
        $i = [Math]::Floor($bit / 8)
        $inicio[$i] = [byte]($inicio[$i] -band (255 -bxor (128 -shr ($bit % 8))))
    }
    New-Object Net.IPAddress(, $inicio)
}

function ConvertTo-RedSegura([string]$Texto) {
    $partes = $Texto.Trim().Split('/')
    if ($partes.Count -gt 2) { throw "'$Texto' no es una dirección ni una red." }
    $direccion = $partes[0].Trim()
    $ip = $null
    $esV4 = $direccion -match '^\d{1,3}(\.\d{1,3}){3}$'
    if ($esV4 -and $direccion -match '(^|\.)0\d') { throw "'$Texto': quita los ceros a la izquierda." }
    if (-not $esV4 -and ($direccion -notmatch ':' -or $direccion -match '[%\[\].]')) {
        throw "'$Texto' no es una dirección ni una red. No se aceptan nombres, solo IPv4 o IPv6."
    }
    if (-not [Net.IPAddress]::TryParse($direccion, [ref]$ip)) { throw "'$Texto' no es una dirección válida." }

    $total = if ($esV4) { 32 } else { 128 }
    $minimo = if ($esV4) { 8 } else { 32 }
    $prefijo = $total
    if ($partes.Count -eq 2) {
        if ($partes[1] -notmatch '^\d{1,3}$' -or [int]$partes[1] -gt $total) { throw "'$Texto': el prefijo va de $minimo a $total." }
        $prefijo = [int]$partes[1]
    }
    if ($prefijo -lt $minimo) { throw "'$Texto' es demasiado amplia: dejaría fuera de la vigilancia a media internet. El mínimo es /$minimo." }

    $red = Get-InicioRed $ip $prefijo
    if (-not $red.Equals($ip)) { throw "'$Texto' no es el inicio de la red. ¿Quisiste decir $red/${prefijo}?" }
    if ([Net.IPAddress]::IsLoopback($ip) -or $ip.Equals([Net.IPAddress]::Any) -or $ip.Equals([Net.IPAddress]::IPv6Any)) {
        throw "'$Texto' no hace falta: el propio equipo nunca se bloquea."
    }
    [pscustomobject]@{ Texto = "$red/$prefijo"; Bytes = $red.GetAddressBytes(); Prefijo = $prefijo; EsV4 = $esV4 }
}

function Read-RedesSeguras([string]$Ruta) {
    if (-not (Test-Path -LiteralPath $Ruta)) { throw "Falta la lista de redes seguras: $Ruta" }
    ConvertFrom-ListaRedes ([IO.File]::ReadAllText($Ruta))
}

function ConvertFrom-ListaRedes([string]$Lista) {
    $redes = @()
    $errores = @()
    $numero = 0
    foreach ($renglon in ($Lista -split '\r\n|\n|\r')) {
        $numero++
        $texto = ($renglon -split '#', 2)[0].Trim()
        if (-not $texto) { continue }
        try { $redes += ConvertTo-RedSegura $texto } catch { $errores += "  Renglón ${numero}: $($_.Exception.Message)" }
    }
    if ($errores) { throw ("La lista de redes seguras tiene errores:`n" + ($errores -join "`n")) }
    if (-not $redes) { throw "La lista de redes seguras está vacía. Escribe la red local y las direcciones de quien administra." }
    , $redes
}

function Test-EnRedes([string]$Direccion, $Redes) {
    $ip = $null
    if (-not [Net.IPAddress]::TryParse(($Direccion -split '%')[0], [ref]$ip)) { return $false }
    if ($ip.IsIPv4MappedToIPv6) { $ip = $ip.MapToIPv4() }
    $bytes = $ip.GetAddressBytes()
    foreach ($red in $Redes) {
        if ($red.Bytes.Length -ne $bytes.Length) { continue }
        $igual = $true
        for ($i = 0; $i -lt $bytes.Length -and $igual; $i++) {
            $bits = [Math]::Min(8, [Math]::Max(0, $red.Prefijo - 8 * $i))
            $mascara = (0xFF00 -shr $bits) -band 0xFF
            $igual = ($bytes[$i] -band $mascara) -eq $red.Bytes[$i]
        }
        if ($igual) { return $true }
    }
    $false
}

# IPBan compara WhitelistRegex con el texto normal de la dirección (la forma corta en IPv6), así que cada red se
# convierte en una expresión que acepta exactamente ese texto para todas sus direcciones. Por qué no se usa la
# opción Whitelist: ver docs/ipban-4.1.0.md.

function Get-RegexDigitosHex([int]$Desde, [int]$Hasta, [int]$Digitos) {
    if ($Digitos -eq 0) { return '' }
    $unidad = [int][Math]::Pow(16, $Digitos - 1)
    if ($Desde -eq 0 -and $Hasta -eq $unidad * 16 - 1) { return "[0-9a-f]{$Digitos}" }
    $a = [int][Math]::Floor($Desde / $unidad); $b = [int][Math]::Floor($Hasta / $unidad)
    $restoA = $Desde % $unidad; $restoB = $Hasta % $unidad
    if ($a -eq $b) { return ('{0:x}' -f $a) + (Get-RegexDigitosHex $restoA $restoB ($Digitos - 1)) }
    $partes = @()
    if ($restoA -ne 0) { $partes += ('{0:x}' -f $a) + (Get-RegexDigitosHex $restoA ($unidad - 1) ($Digitos - 1)); $a++ }
    $cola = $null
    if ($restoB -ne $unidad - 1) { $cola = ('{0:x}' -f $b) + (Get-RegexDigitosHex 0 $restoB ($Digitos - 1)); $b-- }
    if ($a -le $b) {
        $clase = '[' + (-join ($a..$b | ForEach-Object { '{0:x}' -f $_ })) + ']'
        $partes += $clase + $(if ($Digitos -gt 1) { "[0-9a-f]{$($Digitos - 1)}" })
    }
    if ($cola) { $partes += $cola }
    '(?:' + ($partes -join '|') + ')'
}

function Get-RegexGrupoHex([int]$Desde, [int]$Hasta) {
    $partes = @()
    for ($d = 1; $d -le 4; $d++) {
        $a = [Math]::Max($Desde, [int][Math]::Pow(16, $d - 1))
        $b = [Math]::Min($Hasta, [int][Math]::Pow(16, $d) - 1)
        if ($a -le $b) { $partes += Get-RegexDigitosHex $a $b $d }
    }
    if ($partes.Count -eq 1) { $partes[0] } else { '(?:' + ($partes -join '|') + ')' }
}

function ConvertTo-RegexRed($Red) {
    if ($Red.EsV4) {
        $octetos = for ($i = 0; $i -lt 4; $i++) {
            $libres = [Math]::Min(8, [Math]::Max(0, 8 * ($i + 1) - $Red.Prefijo))
            $desde = [int]$Red.Bytes[$i]
            if ($libres -eq 8) { '[0-9]{1,3}' }
            elseif ($libres -eq 0) { "$desde" }
            else { '(?:' + (($desde..($desde + [Math]::Pow(2, $libres) - 1)) -join '|') + ')' }
        }
        return $octetos -join '\.'
    }

    # IPv6: una alternativa por cada combinación de grupos en cero, porque de eso depende dónde queda el "::".
    $desde = @(); $hasta = @()
    for ($g = 0; $g -lt 8; $g++) {
        $libres = [Math]::Min(16, [Math]::Max(0, 16 * ($g + 1) - $Red.Prefijo))
        $valor = 256 * [int]$Red.Bytes[2 * $g] + [int]$Red.Bytes[2 * $g + 1]
        $desde += $valor; $hasta += $valor + [int][Math]::Pow(2, $libres) - 1
    }
    $noCero = for ($g = 0; $g -lt 8; $g++) { if ($hasta[$g] -gt 0) { Get-RegexGrupoHex ([Math]::Max(1, $desde[$g])) $hasta[$g] } else { '' } }
    $alternativas = @()
    for ($combinacion = 0; $combinacion -lt 256; $combinacion++) {
        $posible = $true; $inicioMejor = -1; $largoMejor = 1; $largo = 0
        $textos = @()
        for ($g = 0; $g -lt 8; $g++) {
            if ($combinacion -band (1 -shl $g)) {
                if ($desde[$g] -ne 0) { $posible = $false; break }
                $textos += '0'; $largo++
                if ($largo -gt $largoMejor) { $largoMejor = $largo; $inicioMejor = $g - $largo + 1 }
            } else {
                if ($hasta[$g] -eq 0) { $posible = $false; break }
                $textos += $noCero[$g]; $largo = 0
            }
        }
        if (-not $posible) { continue }
        if ($inicioMejor -lt 0) { $alternativas += $textos -join ':'; continue }
        $izquierda = @(); $derecha = @()
        for ($g = 0; $g -lt 8; $g++) {
            if ($g -lt $inicioMejor) { $izquierda += $textos[$g] } elseif ($g -ge $inicioMejor + $largoMejor) { $derecha += $textos[$g] }
        }
        $alternativas += ($izquierda -join ':') + '::' + ($derecha -join ':')
    }
    '(?:' + ($alternativas -join '|') + ')'
}

function Get-RegexRedes($Redes) { '^(?:' + ((@($Redes) | ForEach-Object { ConvertTo-RegexRed $_ }) -join '|') + ')$' }

function Get-RedesPropuestas {
    # Punto de partida para la lista. Una dirección pública IPv4 entra sola: su red es del proveedor y trae a extraños.
    $textos = @()
    foreach ($propia in Get-SisRedesPropias) {
        $ip = [Net.IPAddress]::Parse($propia.Direccion)
        if ($ip.AddressFamily -eq 'InterNetworkV6') { $prefijo = 64 }
        elseif ($propia.Direccion -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.)') { $prefijo = [Math]::Max(8, $propia.Prefijo) }
        else { $prefijo = 32 }
        $textos += "$(Get-InicioRed $ip $prefijo)/$prefijo"
    }
    $textos = @($textos | Select-Object -Unique)
    $textos | ForEach-Object { "$_   # red de este equipo" }
    $sesion = Get-SisMiSesion
    if ($sesion.Tipo -eq 'Remota' -and -not (Test-EnRedes $sesion.Direccion @($textos | ForEach-Object { ConvertTo-RedSegura $_ }))) {
        "$(($sesion.Direccion -split '%')[0])   # desde donde estás conectado"
    }
}

function Assert-RedesCubren($Redes, [string]$MiDireccion) {
    # La lista tiene que traer la red del servidor y la dirección desde la que se está trabajando ahora.
    $faltan = @(Get-SisDireccionesPropias | Where-Object { -not (Test-EnRedes $_ $Redes) })
    if ($faltan) { throw "Falta la red local en la lista de redes seguras. Este servidor usa: $($faltan -join ', ')" }

    $sesion = Get-SisMiSesion
    if ($sesion.Tipo -eq 'Remota') {
        if (-not (Test-EnRedes $sesion.Direccion $Redes)) {
            throw "Estás conectado desde $($sesion.Direccion) y esa dirección no está en la lista de redes seguras. Agrégala antes de seguir."
        }
    } elseif ($sesion.Tipo -ne 'Local' -and -not $MiDireccion) {
        throw 'No se pudo saber desde qué dirección estás conectado. Escribe tu dirección (en PowerShell, con -MiDireccion).'
    }
    if ($MiDireccion -and -not (Test-EnRedes $MiDireccion $Redes)) { throw "$MiDireccion no está en la lista de redes seguras." }
}

# ---------- Configuración de IPBan ----------

function ConvertTo-Duracion([int]$Minutos) { $d = [TimeSpan]::FromMinutes($Minutos); '{0:00}:{1:00}:{2:00}:00' -f $d.Days, $d.Hours, $d.Minutes }

# HorasFuerte es el segundo bloqueo, para quien vuelve a fallar: 0 = no hay, -1 = para siempre.
function New-AjustesIPBan([string]$RegexSeguras, [int]$MinutosBloqueo, [int]$Intentos, [int]$HorasFuerte = 0, [bool]$AlPrimerFallo = $false) {
    $tiempos = ConvertTo-Duracion $MinutosBloqueo
    if ($HorasFuerte -gt 0) { $tiempos += ',' + (ConvertTo-Duracion (60 * $HorasFuerte)) }
    elseif ($HorasFuerte -lt 0) { $tiempos += ',00:00:00:00' }      # IPBan entiende cero como lo más que se puede: 27 años
    $ajustes = [ordered]@{
        FirewallRulePrefix                = $script:Prefijo
        WhitelistRegex                    = $RegexSeguras
        Whitelist                         = ''       # vacía a propósito: crea una regla que abre todos los puertos
        FailedLoginAttemptsBeforeBan      = "$Intentos"
        BanTime                           = $tiempos
        # Con «true» hay que juntar otra vez los intentos; con «false» basta un fallo después del primer bloqueo.
        ResetFailedLoginCountForUnbannedIPAddresses = "$($HorasFuerte -ne 0 -and -not $AlPrimerFallo)".ToLower()
        ExpireTime                        = '01:00:00:00'
        ClearBannedIPAddressesOnRestart   = 'false'
        ProcessInternalIPAddresses        = 'false'  # segunda protección: las redes privadas no se bloquean
        Blacklist                         = ''
        BlacklistRegex                    = ''
        UserNameWhitelist                 = ''
        UserNameWhitelistRegex            = ''
        FirewallRules                     = ''
        # Nada sale del servidor ni se ejecuta nada de fuera:
        UseDefaultBannedIPAddressHandler  = 'false'  # si no, manda a ipban.com la dirección y el usuario de cada bloqueo
        IPThreatApiKey                    = ''
        FirewallUriRules                  = ''
        GetUrlUpdate                      = ''
        GetUrlStart                       = ''
        GetUrlStop                        = ''
        GetUrlConfig                      = ''
        ProcessToRunOnBan                 = ''
        ProcessToRunOnUnban               = ''
        ProcessToRunOnSuccessfulLogin     = ''
    }
    $xml = New-Object Xml.XmlDocument
    $xml.LoadXml('<configuration><appSettings/></configuration>')
    $nodo = $xml.SelectSingleNode('/configuration/appSettings')
    foreach ($clave in $ajustes.Keys) {
        $ajuste = $xml.CreateElement('add')
        $ajuste.SetAttribute('key', $clave)
        $ajuste.SetAttribute('value', $ajustes[$clave])
        [void]$nodo.AppendChild($ajuste)
    }
    "<?xml version=`"1.0`"?>`n" + $xml.OuterXml
}

function Read-AjustesIPBan([string]$Ruta) {
    $xml = New-Object Xml.XmlDocument
    $xml.LoadXml([IO.File]::ReadAllText($Ruta))
    $ajustes = @{}
    foreach ($nodo in $xml.SelectNodes('/configuration/appSettings/add')) { $ajustes[$nodo.GetAttribute('key')] = $nodo.GetAttribute('value') }
    $ajustes
}

function Assert-Ajustes([int]$MinutosBloqueo, [int]$Intentos, [int]$HorasFuerte) {
    if ($MinutosBloqueo -lt 1 -or $MinutosBloqueo -gt 43200) { throw 'El bloqueo dura de 1 a 43200 minutos (30 días).' }
    if ($Intentos -lt 3 -or $Intentos -gt 50) { throw 'Los intentos van de 3 a 50.' }
    if ($HorasFuerte -lt -1 -or $HorasFuerte -gt 8760) { throw 'El bloqueo a quien insiste dura de 1 a 8760 horas (un año), o para siempre.' }
    if ($HorasFuerte -gt 0 -and 60 * $HorasFuerte -le $MinutosBloqueo) { throw 'El bloqueo a quien insiste debe durar más que el primero.' }
}

# ---------- Servicios que se vigilan ----------
# IPBan los trae en ipban.config. Se apagan quitando su parte de ese archivo, y se guarda el original para volver a ponerla.

$script:Servicios = [ordered]@{
    RDP = 'Escritorio remoto e inicios de sesión de Windows'; ActiveDirectory = 'Active Directory (controlador de dominio)'; FTP = 'FTP de Windows (IIS)'; FileMaker = 'FileMaker Server'; MSSQL = 'SQL Server'; RRAS = 'VPN de Windows (RRAS)'; RDWeb = 'Acceso web a Escritorio remoto (RD Web)'
    MSExchange = 'Correo Exchange'; SmarterMail = 'Correo SmarterMail'; MailEnable = 'Correo MailEnable'; MySQL = 'MySQL y MariaDB'; PostgreSQL = 'PostgreSQL'
    phpMyAdmin = 'phpMyAdmin'; Apache = 'Sitio web en Apache'; SSH = 'SSH'; VNC = 'VNC'; SVN = 'Subversion (SVN)'
}

# Lo que IPBan no trae, en su mismo formato. Todas usan ipaddress_exact: con ipaddress, IPBan buscaría en el DNS lo que escriba un atacante.
$script:MarcaReglas = 'Beiton IDS: reglas propias 1'
$script:ReglasPropias = @'
<reglas>
  <LogFiles>
    <!-- FTP de IIS, con las columnas de fábrica. Solo contraseña equivocada (1326); el usuario viene en otro renglón. -->
    <LogFile>
      <Id>BeitonIDS_FTP</Id>
      <Source>FTP</Source>
      <PathAndMask>C:/inetpub/logs/LogFiles/FTPSVC*/*.log</PathAndMask>
      <FailedLoginRegex><![CDATA[^(?<timestamp_utc>\d{4}-\d\d-\d\d\s\d\d:\d\d:\d\d)\s(?<ipaddress_exact>[^\s]+)\s(?<username>[^\s]+)\s[^\s]+\s\d+\sPASS\s[^\s]+\s(?<log>530\s1326)\s]]></FailedLoginRegex>
      <PlatformRegex>Windows</PlatformRegex>
      <PingInterval>10000</PingInterval>
      <MaxFileSize>0</MaxFileSize>
      <FailedLoginThreshold>0</FailedLoginThreshold>
    </LogFile>
    <!-- Aviso 661 de FileMaker Server. El nombre del cliente lo escribe quien ataca: vale la última dirección entre corchetes, y ningún texto puede traer comillas. -->
    <LogFile>
      <Id>BeitonIDS_FileMaker</Id>
      <Source>FileMaker</Source>
      <PathAndMask>C:/Program Files/FileMaker/FileMaker Server/Logs/Event.log</PathAndMask>
      <FailedLoginRegex><![CDATA[^(?<timestamp>\d{4}-\d\d-\d\d\s\d\d:\d\d:\d\d)[^\t\n]*\t[^\t\n]+\t661\t[^\t\n]*\t[^"\n]*Client\s"[^"\n]*\[(?<ipaddress_exact>[0-9a-f:.]+)\]"\s(?<log>authentication\sfailed)\son\sdatabase\s"[^"\n]*"\susing\s"(?<username>[^"\n]*?)\s*(?:\[[^\]"\n]*\])?"\.?$]]></FailedLoginRegex>
      <PlatformRegex>Windows</PlatformRegex>
      <PingInterval>10000</PingInterval>
      <MaxFileSize>0</MaxFileSize>
      <FailedLoginThreshold>0</FailedLoginThreshold>
    </LogFile>
  </LogFiles>
  <Groups>
    <!-- Contraseña equivocada en Kerberos. El 4776 (NTLM) no sirve: solo trae el nombre que dice tener el equipo, y se puede inventar. -->
    <Group>
      <Id>BeitonIDS_ActiveDirectory</Id>
      <Source>ActiveDirectory</Source>
      <Keywords>0x8010000000000000</Keywords>
      <Path>Security</Path>
      <FailedLoginThreshold>0</FailedLoginThreshold>
      <Expressions>
        <Expression><XPath>//EventID</XPath><Regex><![CDATA[^(?<log>4771)$]]></Regex></Expression>
        <Expression><XPath>//Data[@Name='Status']</XPath><Regex><![CDATA[^0x18$]]></Regex></Expression>
        <Expression><XPath>//Data[@Name='IpAddress']</XPath><Regex><![CDATA[^(?<ipaddress_exact>.+)$]]></Regex></Expression>
      </Expressions>
    </Group>
  </Groups>
</reglas>
'@

function Read-XmlIPBan([string]$Ruta) {
    $xml = New-Object Xml.XmlDocument
    $xml.PreserveWhitespace = $true
    $xml.LoadXml([IO.File]::ReadAllText($Ruta))
    $xml
}

function Get-NodosServicio($Xml, [string]$Servicio) {
    , @($Xml.SelectNodes("/configuration/ExpressionsToBlock/Groups/Group[normalize-space(Source)='$Servicio'] | /configuration/LogFilesToParse/LogFiles/LogFile[normalize-space(Source)='$Servicio']"))
}

function Read-XmlFabrica {
    # El de IPBan más las reglas propias. ipban-fabrica.config es siempre el original, sin tocar.
    $r = Get-Rutas
    $xml = Read-XmlIPBan $(if (Test-Path -LiteralPath $r.ConfigFabrica) { $r.ConfigFabrica } else { $r.Config })
    # De fábrica, IPBan VACÍA los registros que lee cuando pasan de 16 MB, y son del cliente (IIS, Exchange, Apache…). Cero es nunca.
    foreach ($n in $xml.SelectNodes('/configuration/LogFilesToParse/LogFiles/LogFile/MaxFileSize')) { $n.InnerText = '0' }
    $propias = New-Object Xml.XmlDocument
    $propias.LoadXml($script:ReglasPropias)
    foreach ($par in @('/configuration/LogFilesToParse/LogFiles', '/reglas/LogFiles/LogFile'), @('/configuration/ExpressionsToBlock/Groups', '/reglas/Groups/Group')) {
        $lugar = $xml.SelectSingleNode($par[0])
        if (-not $lugar) { throw "El archivo de IPBan no trae $($par[0])." }
        foreach ($n in $propias.SelectNodes($par[1])) { [void]$lugar.AppendChild($xml.ImportNode($n, $true)) }
    }
    [void]$xml.DocumentElement.AppendChild($xml.CreateComment(" $script:MarcaReglas "))
    $xml
}

function Test-ReglasPropias { [IO.File]::ReadAllText((Get-Rutas).Config).Contains($script:MarcaReglas) }

function Write-ConfigIPBan($Lista) {
    # Siempre con el servicio detenido.
    $r = Get-Rutas
    if (-not (Test-Path -LiteralPath $r.ConfigFabrica)) { Write-TextoSeguro $r.ConfigFabrica ([IO.File]::ReadAllText($r.Config)) }
    Write-TextoSeguro $r.Config (New-ConfigServicios $Lista)
}

function Get-ServiciosIDS {
    # Intentos 0 = los generales. Solo salen los que trae este IPBan y los propios.
    $actual = Read-XmlIPBan (Get-Rutas).Config
    $fabrica = Read-XmlFabrica
    foreach ($s in $script:Servicios.Keys) {
        if (-not (Get-NodosServicio $fabrica $s).Count) { continue }
        $nodos = Get-NodosServicio $actual $s
        $intentos = 0
        if ($nodos.Count) { $n = $nodos[0].SelectSingleNode('FailedLoginThreshold'); if ($n) { $intentos = [int]$n.InnerText } }
        [pscustomobject]@{ Servicio = $s; Nombre = $script:Servicios[$s]; Vigila = [bool]$nodos.Count; Intentos = $intentos }
    }
}

function New-ConfigServicios($Lista) {
    $xml = Read-XmlFabrica
    foreach ($s in $Lista) {
        foreach ($nodo in (Get-NodosServicio $xml $s.Servicio)) {
            if (-not $s.Vigila) { [void]$nodo.ParentNode.RemoveChild($nodo); continue }
            $tope = $nodo.SelectSingleNode('FailedLoginThreshold')
            if (-not $tope) { $tope = $nodo.AppendChild($xml.CreateElement('FailedLoginThreshold')) }
            $tope.InnerText = "$($s.Intentos)"
        }
    }
    $xml.OuterXml
}

function ConvertFrom-ListaServicios([string[]]$Textos) {
    # Del panel llega «RDP|True|5»: servicio, si se vigila y sus intentos.
    foreach ($t in $Textos) {
        $p = $t -split '\|'
        if ($p.Count -ne 3 -or -not $script:Servicios.Contains($p[0]) -or $p[1] -notin 'True', 'False' -or $p[2] -notmatch '^\d{1,2}\z') { throw "No se entiende el servicio '$t'." }
        $n = [int]$p[2]
        if ($n -ne 0 -and ($n -lt 3 -or $n -gt 50)) { throw "$($script:Servicios[$p[0]]): los intentos van de 3 a 50." }
        [pscustomobject]@{ Servicio = $p[0]; Vigila = $p[1] -eq 'True'; Intentos = $n }
    }
}

# ---------- Consultas ----------

function Get-AjustesActuales {
    # Lo que está puesto ahora. Si no se puede leer, lo de fábrica: observar, 60 minutos, 5 intentos y 24 horas a quien insiste.
    $actual = [pscustomobject]@{ Observando = $true; Minutos = 60; Intentos = 5; HorasFuerte = 24; AlPrimerFallo = $false }
    try {
        $a = Read-AjustesIPBan (Get-Rutas).Ajustes
        $minutos, $segundo = @($a['BanTime'] -split ',' | ForEach-Object { $d = $_ -split ':'; 1440 * [int]$d[0] + 60 * [int]$d[1] + [int]$d[2] })
        $intentos = [int]$a['FailedLoginAttemptsBeforeBan']
        if ($minutos -ge 1 -and $intentos -ge 3) {
            $actual.Minutos = $minutos; $actual.Intentos = $intentos
            $actual.HorasFuerte = $(if ($null -eq $segundo) { 0 } elseif ($segundo -eq 0) { -1 } else { [int]($segundo / 60) })
            $actual.AlPrimerFallo = $actual.HorasFuerte -ne 0 -and $a['ResetFailedLoginCountForUnbannedIPAddresses'] -eq 'false'
        }
        $actual.Observando = $a['WhitelistRegex'] -eq $script:RegexObservar
    } catch { }
    $actual
}

function Get-PanelIDS {
    # Todo lo que enseña el panel, menos los bloqueos y el registro, que los lee él mismo.
    if (-not (Test-SisAdministrador)) { throw 'Abre el panel como administrador.' }
    $r = Get-Rutas
    $estado = Get-EstadoIDS
    if (-not $estado.Version) { throw 'Beiton IDS no está instalado en este equipo.' }
    $ajustes = Get-AjustesActuales
    $version = Read-Actualizacion
    [pscustomobject]@{
        Modo       = $estado.Modo
        Observando = $ajustes.Observando
        Corriendo  = [bool]($estado.Servicio -and $estado.Servicio.Estado -eq 'Running')
        MemoriaMB  = $(if ($estado.Servicio) { $estado.Servicio.MemoriaMB })
        Version    = $estado.Version
        VersionIDS = $script:VersionIDS
        Problemas  = [string[]]@($estado.Problemas)
        Minutos    = $ajustes.Minutos
        Intentos   = $ajustes.Intentos
        HorasFuerte = $ajustes.HorasFuerte
        AlPrimerFallo = $ajustes.AlPrimerFallo
        Servicios  = [string[]]@(Get-ServiciosIDS | ForEach-Object { "$($_.Servicio)|$($_.Vigila)|$($_.Intentos)|$($_.Nombre)" })
        Redes      = $(if (Test-Path -LiteralPath $r.Redes) { [IO.File]::ReadAllText($r.Redes) })
        Sesion     = (Get-SisMiSesion).Tipo
        PorConfirmar = $(if ($estado.PorConfirmar) { $estado.PorConfirmar.ToString('s') + 'Z' })
        Soltado    = Test-Path -LiteralPath $r.Soltado
        AvisosVistos = $(if (Test-Path -LiteralPath $r.Avisos) { [IO.File]::ReadAllText($r.Avisos).Trim() })
        AvisaVersion = Test-AvisaVersion
        Disponible = $(if ($version.Disponible -match '^[\d.]+$' -and [Version]$version.Disponible -gt [Version](Get-VersionInstalada)) { $version.Disponible })
        Mejoras    = $version.Mejoras
        MostrarAviso = (Test-AvisaVersion) -and -not (Test-AvisoPospuesto $version.Disponible)
        Revisado   = $version.Revisado
        FallaActualizar = $version.Falla
        Motor      = $r.Motor
        BaseDatos  = $r.BaseDatos
    }
}

function Get-ConsejosIDS {
    # Lo que conviene mejorar en este equipo. Solo lee y no sale nada de aquí; cada consejo es título, texto y la página donde se cambia.
    if (-not (Test-SisAdministrador)) { throw 'Abre el panel como administrador.' }
    $a = Get-AjustesActuales
    $s = Get-SisSeguridad
    $consejos = @()
    if ($a.Observando) { $consejos += "Activa el bloqueo`nHoy solo se anotan los intentos y no se detiene a nadie. Revisa antes las redes seguras.`nAjustes" }
    elseif ($a.HorasFuerte -eq 0) { $consejos += "Bloquea más tiempo a quien insiste`nHoy todos los bloqueos duran lo mismo, y quien ataca vuelve a probar cuando termina.`nAjustes" }
    $apagados = @(Get-ServiciosIDS | Where-Object { -not $_.Vigila })
    if ($s.EscritorioRemoto -ne $false -and $apagados.Servicio -contains 'RDP') { $consejos += "Vuelve a vigilar los inicios de sesión de Windows`nEstá apagado, y es lo que más se ataca: por ahí entra Escritorio remoto.`nServicios" }
    if ($s.EscritorioRemoto -and $s.ExigeNLA -eq $false) { $consejos += "Pide autenticación a nivel de red en Escritorio remoto`nSin ella, cualquiera llega a la pantalla de entrada antes de identificarse. Se activa en Configuración de Windows, Sistema, Escritorio remoto.`n" }
    if ($s.Smb1) { $consejos += "Apaga SMB 1`nEs la versión vieja para compartir carpetas y la usan los virus que se propagan solos. Antes revisa que ningún equipo o escáner viejo la necesite.`n" }
    if ($s.AdministradorActivo) { $consejos += "Usa otra cuenta en lugar de Administrador`nLa cuenta que trae Windows está activa y es el primer nombre que prueban. Crea otra cuenta de administrador, comprueba que entra y luego desactiva esta.`n" }
    $sinDato = @(@{ ExigeNLA = 'Escritorio remoto'; Smb1 = 'SMB 1'; AdministradorActivo = 'la cuenta Administrador' }.GetEnumerator() | Where-Object { $null -eq $s.($_.Key) } | ForEach-Object { $_.Value })
    [pscustomobject]@{ Consejos = [string[]]$consejos; SinDato = $sinDato -join ', ' }
}

function Get-ReglasPropias { Get-SisReglas | Where-Object { $_.Nombre -like "$script:Prefijo*" -and $_.Grupo -eq $script:GrupoIPBan } }

function Read-Estado {
    $ruta = (Get-Rutas).Estado
    if (-not (Test-Path -LiteralPath $ruta)) { return $null }
    [IO.File]::ReadAllText($ruta) | ConvertFrom-Json
}

function ConvertFrom-RespaldoAuditoria([string[]]$Renglones, [string]$Guid) {
    # El último campo es el número (0 nada, 1 aciertos, 2 errores, 3 ambos) y no cambia con el idioma de Windows.
    foreach ($renglon in $Renglones) {
        if ($renglon.IndexOf($Guid, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and $renglon -match ',\s*([0-3])\s*$') { return [int]$Matches[1] }
    }
    throw 'No se pudo leer la auditoría de inicio de sesión de Windows.'
}

function Get-EstadoIDS {
    $r = Get-Rutas
    $estado = Read-Estado
    $problemas = @()
    $servicio = Get-SisServicio $script:Nombre
    $reglas = @(Get-ReglasPropias)
    $modo = 'Sin instalar'

    if ($estado) {
        $modo = 'Desconocido'
        $ajustes = @{}
        try { $ajustes = Read-AjustesIPBan $r.Ajustes } catch { $problemas += "No se pudo leer la configuración: $($_.Exception.Message)" }
        if ($ajustes['WhitelistRegex'] -eq $script:RegexObservar) { $modo = 'Observación (no bloquea)' }
        elseif ($ajustes['WhitelistRegex']) {
            $modo = 'Bloqueo activo'
            try {
                if ($ajustes['WhitelistRegex'] -cne (Get-RegexRedes (Read-RedesSeguras $r.Redes))) {
                    $problemas += 'La lista de redes seguras cambió y no se ha aplicado. Guárdala otra vez desde el panel.'
                }
            } catch { $problemas += $_.Exception.Message }
        } elseif ($ajustes.Count) { $problemas += 'PELIGRO: no hay redes seguras en la configuración. Quita todos los bloqueos.' }
        if ($ajustes.Count) {
            if ($ajustes['UseDefaultBannedIPAddressHandler'] -ne 'false') { $problemas += 'IPBan está mandando los bloqueos a ipban.com.' }
            if ($ajustes['FirewallRulePrefix'] -cne $script:Prefijo) { $problemas += 'IPBan no usa el prefijo de reglas de Beiton IDS.' }
        }
        if (-not $servicio) { $problemas += 'No existe el servicio.' }
        elseif ($servicio.Estado -ne 'Running') { $problemas += $(if ($servicio.Estado -eq 'Stopped') { 'El servicio está apagado: no está corriendo.' } else { "El servicio no está corriendo ($($servicio.Estado))." }) }
        if (-not ((Get-SisAuditoria $script:AuditoriaInicio) -band 2)) {
            $problemas += 'Windows no está registrando los inicios de sesión fallidos: no hay nada que detectar. Puede ser una directiva del dominio.'
        }
        if ((Get-SisEsControlador) -and -not ((Get-SisAuditoria $script:AuditoriaKerberos) -band 2)) {
            $problemas += 'Windows no está registrando las contraseñas equivocadas de Active Directory. Puede ser una directiva del dominio.'
        }
        if (-not (Test-SisReglaSalida $script:ReglaSalida)) { $problemas += 'Falta la regla que impide a IPBan salir a internet. Abre el instalador y presiona Actualizar.' }
        foreach ($perfil in Get-SisPerfilesFirewall) {
            if (-not $perfil.Activo) { $problemas += "El firewall está apagado en el perfil $($perfil.Nombre)." }
            if (-not $perfil.PermiteReglasLocales) { $problemas += "Una directiva ignora las reglas locales en el perfil $($perfil.Nombre): los bloqueos no sirven." }
        }
        if ((Test-Path -LiteralPath $r.BaseDatos) -and (Get-Item -LiteralPath $r.BaseDatos).Length -gt 50MB) { $problemas += 'La base de IPBan pasa de 50 MB.' }
        $registros = (Get-ChildItem -Path (Join-Path $r.Motor 'logfile*.txt') -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        if ($registros -gt 80MB) { $problemas += 'El registro pasa de 80 MB: el tope no está funcionando.' }
        if (@($reglas | Where-Object { $_.Accion -eq 'Allow' }).Count) { $problemas += 'Hay una regla propia que abre puertos; no debería existir.' }
    } elseif ($servicio -or $reglas.Count) { $problemas += 'Quedaron restos de una instalación. Corre desinstalar.ps1.' }

    [pscustomobject]@{
        Modo       = $modo
        Version    = $(if ($estado) { $estado.version })
        Servicio   = $servicio
        Bloqueadas = @($reglas | Where-Object { $_.Accion -eq 'Block' } | ForEach-Object { $_.Direcciones } | Sort-Object -Unique)
        Reglas     = $reglas
        PorConfirmar = Read-PorConfirmar
        Problemas  = $problemas
    }
}

# ---------- Confirmar el bloqueo ----------
# Al empezar a bloquear, una tarea de Windows lo quita si nadie confirma que todavía se puede entrar. No depende del panel ni de la red.

function Read-PorConfirmar {
    # Hasta cuándo se espera, en UTC; nada si no hay nada por confirmar. Un archivo dañado cuenta como vencido.
    $ruta = (Get-Rutas).PorConfirmar
    if (-not (Test-Path -LiteralPath $ruta)) { return $null }
    $fecha = [DateTime]::MinValue
    [void][DateTime]::TryParseExact([IO.File]::ReadAllText($ruta).Trim(), 'yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture, 'AssumeUniversal, AdjustToUniversal', [ref]$fecha)
    $fecha
}

function Get-XmlRelevo([string]$Programa, [DateTime]$Hasta) {
    # Se repite cada 5 minutos hasta que lo logre, y también al encender el equipo. Al terminar se borra sola.
    @"
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>Beiton</Author><Description>Quita el bloqueo de Beiton IDS si nadie confirma que se puede seguir entrando.</Description></RegistrationInfo>
  <Triggers>
    <TimeTrigger><Repetition><Interval>PT5M</Interval></Repetition><StartBoundary>$($Hasta.AddSeconds(5).ToString('s'))Z</StartBoundary><Enabled>true</Enabled></TimeTrigger>
    <BootTrigger><Enabled>true</Enabled><Delay>PT1M</Delay></BootTrigger>
  </Triggers>
  <Principals><Principal id="Sistema"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Sistema"><Exec><Command>$([Security.SecurityElement]::Escape($Programa))</Command><Arguments>soltar</Arguments></Exec></Actions>
</Task>
"@
}

function Start-Espera {
    # Antes de empezar a bloquear: si la tarea no se puede crear, no se bloquea.
    $r = Get-Rutas
    $hasta = [DateTime]::UtcNow.AddMinutes($script:MinutosConfirmar)
    try {
        Write-TextoSeguro $r.PorConfirmar ($hasta.ToString('s') + 'Z')
        Set-SisRelevo $script:Relevo (Get-XmlRelevo $r.Panel $hasta)
    } catch { $motivo = $_.Exception.Message; Stop-Espera; throw "No se activó el bloqueo: no se pudo preparar la tarea que lo quita si nadie confirma. $motivo" }
    if (Test-Path -LiteralPath $r.Soltado) { Remove-Item -LiteralPath $r.Soltado -Force }
}

function Stop-Espera {
    # Sin el archivo ya no hay nada que soltar. Si la tarea no se deja quitar, se quita sola cuando le toque.
    $ruta = (Get-Rutas).PorConfirmar
    if (Test-Path -LiteralPath $ruta) { Remove-Item -LiteralPath $ruta -Force }
    try { Remove-SisRelevo $script:Relevo } catch { Write-Verbose $_.Exception.Message }
}

function Confirm-Bloqueo {
    if (-not (Test-SisAdministrador)) { throw 'Abre el panel como administrador.' }
    if (-not (Read-PorConfirmar)) { throw 'No hay un bloqueo por confirmar. Si ya pasaron los 10 minutos, se quitó solo: actívalo otra vez.' }
    Stop-Espera
}

function Invoke-Soltar {
    # Lo corre la tarea de Windows, como SYSTEM. Si algo falla se conserva todo para intentarlo otra vez.
    $hasta = Read-PorConfirmar
    if (-not $hasta) { Remove-SisRelevo $script:Relevo; return }
    if ([DateTime]::UtcNow -lt $hasta) { return }
    $falla = $null
    try { Clear-Bloqueos -SinTerminarEspera } catch { $falla = $_.Exception.Message }
    # Aunque quede alguna regla, al volver a observar IPBan suelta lo que tenga.
    Resume-Observacion -SinTerminarEspera
    if ($falla) { throw $falla }
    Write-TextoSeguro (Get-Rutas).Soltado ([DateTime]::UtcNow.ToString('s') + 'Z')
    Stop-Espera
}

# ---------- Actualizar desde GitHub ----------
# Aquí solo se busca, se avisa y se baja; instalar lo decide la persona.
# Cada versión trae una ficha con su número, su tamaño, su SHA-256 y sus mejoras, firmada con una llave que no está en GitHub. Sin esa firma no se
# instala nada, aunque alguien entre a la cuenta donde se publica.

function Get-VersionInstalada { $e = Read-Estado; if ($e -and $e.versionIDS) { [string]$e.versionIDS } else { $script:VersionIDS } }

function Read-Actualizacion {
    # Cómo fue la última revisión. Un archivo dañado cuenta como si no hubiera.
    $a = @{ Revisado = ''; Disponible = ''; Falla = ''; Mejoras = '' }
    try {
        $leido = [IO.File]::ReadAllText((Get-Rutas).Actualizacion) | ConvertFrom-Json
        foreach ($k in @($a.Keys)) { $a[$k] = "$($leido.$k)" }
    } catch { Write-Verbose $_.Exception.Message }
    $a
}

function Write-Actualizacion([hashtable]$Cambios) {
    $a = Read-Actualizacion
    foreach ($k in $Cambios.Keys) { $a[$k] = $Cambios[$k] }
    Write-TextoSeguro (Get-Rutas).Actualizacion ($a | ConvertTo-Json)
}

function Test-AvisaVersion { -not (Test-Path -LiteralPath (Get-Rutas).SinAvisar) }

function Get-XmlBuscador([string]$Script) {
    # De madrugada y a una hora distinta en cada equipo. Si estaba apagado, al encenderlo.
    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    @"
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>Beiton</Author><Description>Busca en GitHub si hay una versión nueva de Beiton IDS para avisar. No instala nada. Se apaga en Ajustes.</Description></RegistrationInfo>
  <Triggers><CalendarTrigger><StartBoundary>2026-01-01T02:00:00</StartBoundary><Enabled>true</Enabled><RandomDelay>PT4H</RandomDelay><ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay></CalendarTrigger></Triggers>
  <Principals><Principal id="Sistema"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Sistema"><Exec><Command>$([Security.SecurityElement]::Escape($powershell))</Command><Arguments>$([Security.SecurityElement]::Escape("-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$Script`""))</Arguments></Exec></Actions>
</Task>
"@
}

function Set-AvisaVersion([bool]$Si) {
    $r = Get-Rutas
    if ($Si) {
        Set-SisBuscador $script:Buscador (Get-XmlBuscador (Join-Path $r.Herramientas 'buscar-actualizaciones.ps1'))
        if (Test-Path -LiteralPath $r.SinAvisar) { Remove-Item -LiteralPath $r.SinAvisar -Force }
        return
    }
    Write-TextoSeguro $r.SinAvisar 'Mientras exista este archivo, Beiton IDS no busca versiones nuevas.'
    Remove-SisBuscador $script:Buscador
}

function Complete-Programas {
    # Lo último al instalar y al actualizar. No poder programar la tarea no deshace nada: se dice en Ajustes.
    $r = Get-Rutas
    $estado = Read-Estado
    $estado | Add-Member -NotePropertyName versionIDS -NotePropertyValue $script:VersionIDS -Force
    Write-TextoSeguro $r.Estado ($estado | ConvertTo-Json)
    $falla = ''
    if (Test-AvisaVersion) { try { Set-AvisaVersion $true } catch { $falla = "No se pudo programar la búsqueda de versiones: $($_.Exception.Message)" } }
    Write-Actualizacion @{ Falla = $falla }
}

function ConvertFrom-Ficha([byte[]]$Ficha, [string]$Firma) {
    # Primero la firma: antes de eso no se lee nada de lo que llegó.
    if (-not $script:LlavePublica) { throw 'Esta versión no trae la llave para comprobar actualizaciones.' }
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.PersistKeyInCsp = $false
        $rsa.FromXmlString($script:LlavePublica)
        $bien = $false
        try { $bien = $rsa.VerifyData($Ficha, 'SHA256', [Convert]::FromBase64String($Firma.Trim())) } catch { $bien = $false }
    } finally { $rsa.Dispose() }
    if (-not $bien) { throw 'La versión publicada no trae la firma de Beiton. No se instala.' }
    $f = [Text.Encoding]::UTF8.GetString($Ficha) | ConvertFrom-Json
    if ($f.producto -cne 'Beiton IDS' -or "$($f.version)" -notmatch '^\d{1,4}\.\d{1,4}\.\d{1,4}\z' -or "$($f.sha256)" -notmatch '^[0-9a-f]{64}\z' -or [long]$f.bytes -lt 1 -or [long]$f.bytes -gt 200MB) {
        throw 'La ficha de la versión publicada está mal hecha. No se instala.'
    }
    # De más nueva a más vieja, solo las que le faltan a este equipo. Es texto para leer: sin caracteres raros y con tope.
    $instalada = [Version](Get-VersionInstalada)
    $mejoras = @($f.novedades | Where-Object { "$($_.version)" -match '^\d{1,4}\.\d{1,4}\.\d{1,4}\z' -and [Version]$_.version -gt $instalada -and [Version]$_.version -le [Version]$f.version } |
        Sort-Object { [Version]$_.version } -Descending | ForEach-Object { $_.mejoras } | ForEach-Object { $m = "$_" -replace '\p{C}', ' '; $m.Substring(0, [Math]::Min(200, $m.Length)) } | Select-Object -First 20)
    [pscustomobject]@{ Mejoras = $mejoras -join "`n"; Version = [string]$f.version; Bytes = [long]$f.bytes; Sha256 = [string]$f.sha256 }
}

function Find-ActualizacionIDS {
    # La ficha de la versión nueva, o nada si ya está la última. Nunca regresa a una anterior.
    if (-not (Test-SisAdministrador)) { throw 'Abre el panel como administrador.' }
    if (-not (Read-Estado)) { throw 'Beiton IDS no está instalado.' }
    $r = Get-Rutas
    try {
        if (-not (Test-Path -LiteralPath $r.Descargas)) { [void](New-Item -ItemType Directory -Path $r.Descargas) }
        $ficha = Join-Path $r.Descargas 'actualizar.json'; $firma = Join-Path $r.Descargas 'actualizar.firma'
        Save-SisDescarga "$script:Origen/latest/download/actualizar.json" $ficha 100KB 60
        Save-SisDescarga "$script:Origen/latest/download/actualizar.firma" $firma 10KB 60
        $f = ConvertFrom-Ficha ([IO.File]::ReadAllBytes($ficha)) ([IO.File]::ReadAllText($firma))
    } catch { Write-Actualizacion @{ Falla = $_.Exception.Message }; throw }
    $nueva = [Version]$f.Version -gt [Version](Get-VersionInstalada)
    Write-Actualizacion @{ Revisado = [DateTime]::UtcNow.ToString('s') + 'Z'; Disponible = $(if ($nueva) { $f.Version } else { '' }); Mejoras = $f.Mejoras; Falla = '' }
    if ($nueva) { return $f }
    Get-ChildItem -LiteralPath $r.Descargas -Filter *.exe | Remove-Item -Force -ErrorAction SilentlyContinue
}

function Test-AvisoPospuesto([string]$Version) {
    # Quien dijo «Ahora no» descansa una semana de esa versión. El mismo archivo lo usa el icono (Vigia.cs) para avisar una vez por semana.
    $partes = @(); try { $partes = [IO.File]::ReadAllText((Get-Rutas).AvisoVersion).Trim() -split '\|' } catch { return $false }
    $cuando = [DateTime]::MinValue
    if ($partes.Count -ne 3 -or $partes[0] -cne $Version -or $partes[2] -cne 'pospuesto') { return $false }
    if (-not [DateTime]::TryParseExact($partes[1], 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$cuando)) { return $false }
    [Math]::Abs(([DateTime]::Now - $cuando).TotalDays) -lt 7
}

function Suspend-AvisoVersion {
    if (-not (Test-SisAdministrador)) { throw 'Abre el panel como administrador.' }
    Write-TextoSeguro (Get-Rutas).AvisoVersion "$((Read-Actualizacion).Disponible)|$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture))|pospuesto"
}

function Test-Descarga([string]$Archivo, $Ficha) {
    (Test-Path -LiteralPath $Archivo) -and (Get-Item -LiteralPath $Archivo).Length -eq $Ficha.Bytes -and (Get-FileHash -LiteralPath $Archivo -Algorithm SHA256).Hash -eq $Ficha.Sha256
}

function Receive-ActualizacionIDS {
    # Baja el instalador nuevo, con todo dentro, y dice dónde quedó. La carpeta solo la pueden cambiar SYSTEM y los administradores.
    $f = Find-ActualizacionIDS
    if (-not $f) { return }
    $archivo = Join-Path (Get-Rutas).Descargas "Beiton-IDS-Instalar-$($f.Version).exe"
    try {
        if (-not (Test-Descarga $archivo $f)) {
            Get-ChildItem -LiteralPath (Get-Rutas).Descargas -Filter *.exe | Remove-Item -Force
            Save-SisDescarga "$script:Origen/download/v$($f.Version)/Beiton-IDS-Instalar.exe" $archivo $f.Bytes 900
            if (-not (Test-Descarga $archivo $f)) { Remove-Item -LiteralPath $archivo -Force; throw 'El instalador que se bajó no es el que firmó Beiton. No se instala.' }
        }
    } catch { Write-Actualizacion @{ Falla = $_.Exception.Message }; throw }
    $archivo
}

# ---------- Acciones ----------

function Set-Complementos {
    # Lo que va además de IPBan: que no salga a internet y, en un controlador de dominio, que Windows anote las contraseñas equivocadas.
    $r = Get-Rutas
    Set-SisReglaSalida $script:ReglaSalida $r.Ejecutable
    if (-not (Get-SisEsControlador)) { return }
    $estado = Read-Estado
    if ($null -ne $estado.kerberosAntes) { return }
    $antes = Get-SisAuditoria $script:AuditoriaKerberos
    $estado | Add-Member -NotePropertyName kerberosAntes -NotePropertyValue $antes
    $estado | Add-Member -NotePropertyName kerberosPuesta -NotePropertyValue ($antes -bor 2)
    Write-TextoSeguro $r.Estado ($estado | ConvertTo-Json)
    if (-not ($antes -band 2)) { Set-SisAuditoria $script:AuditoriaKerberos ($antes -bor 2) }
}

function Assert-PanelCerrado {
    # Windows no deja cambiar ni borrar un programa abierto.
    foreach ($programa in (Get-Rutas).Panel, (Get-Rutas).Quitar) {
        if (-not (Test-Path -LiteralPath $programa)) { continue }
        try { [IO.File]::Open($programa, 'Open', 'ReadWrite', 'None').Dispose() } catch { throw 'El panel de Beiton IDS está abierto. Ciérralo y repite.' }
    }
}

function Get-XmlIcono([string]$Programa) {
    # Al entrar cualquier administrador, en su sesión y sin preguntarle: el icono solo lee. Abrir el panel sí pide permiso.
    @"
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>Beiton</Author><Description>Icono de Beiton IDS junto al reloj: avisa de los bloqueos.</Description></RegistrationInfo>
  <Triggers><LogonTrigger><Enabled>true</Enabled></LogonTrigger></Triggers>
  <Principals><Principal id="Administradores"><GroupId>S-1-5-32-544</GroupId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>Parallel</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Administradores"><Exec><Command>$([Security.SecurityElement]::Escape($Programa))</Command><Arguments>icono</Arguments></Exec></Actions>
</Task>
"@
}

function Close-Programas {
    # El icono se cierra solo; el panel lo tiene que cerrar la persona, porque puede tener cambios sin guardar.
    Stop-SisIcono (Get-Rutas).Panel
    try { Assert-PanelCerrado } catch { Show-Icono; throw }
}

# Si no se puede mostrar ahora, sale la próxima vez que alguien entre: no es motivo para deshacer nada.
function Show-Icono { try { Start-SisIcono $script:Icono } catch { Write-Verbose $_.Exception.Message } }

function Copy-Programas([string]$Paquete) {
    # Herramientas, panel y el programa que quita. Es lo único que cambia al actualizar.
    $r = Get-Rutas
    Get-ChildItem -LiteralPath $Paquete -File | Where-Object { $_.Extension -in '.ps1', '.cmd', '.json', '.md' } |
        Copy-Item -Destination $r.Herramientas -Force
    foreach ($programa in $r.Panel, $r.Quitar) {
        $origen = Join-Path $Paquete (Split-Path $programa -Leaf)
        if (-not (Test-Path -LiteralPath $origen)) { continue }
        Copy-Item -LiteralPath $origen -Destination $programa -Force
        # Windows lo abre antes de pedir el permiso de administrador: si no lo puede leer, ni lo pide.
        Grant-SisLectura $programa
        if ($programa -eq $r.Quitar) { Set-SisPrograma $script:Nombre $script:VersionIDS $programa } else { Set-SisAcceso $programa; Set-SisIcono $script:Icono (Get-XmlIcono $programa) }
    }
}

function Update-IDS([string]$Paquete) {
    # Pone los programas nuevos. No toca los bloqueos, los ajustes ni las redes seguras. El servicio solo se reinicia si faltan las reglas propias.
    if (-not (Test-SisAdministrador)) { throw 'Abre PowerShell como administrador.' }
    $estado = Read-Estado
    if (-not $estado) { throw 'Beiton IDS no está instalado.' }
    $fijo = [IO.File]::ReadAllText((Join-Path $Paquete 'ipban.json')) | ConvertFrom-Json
    if ($estado.version -ne $fijo.version) { throw "Este instalador trae IPBan $($fijo.version) y el equipo tiene $($estado.version). Todavía no sabe cambiar de versión." }
    Close-Programas
    try {
        Protect-SisCarpeta (Get-Rutas).Base
        Copy-Programas $Paquete
        Set-Complementos
        if (-not (Test-ReglasPropias)) {
            # Los servicios se quedan como estaban; los nuevos empiezan vigilados.
            $lista = @(Get-ServiciosIDS)
            foreach ($s in $lista) { if ($script:ReglasPropias.Contains("<Source>$($s.Servicio)</Source>")) { $s.Vigila = $true } }
            $servicio = Get-SisServicio $script:Nombre
            $corriendo = [bool]($servicio -and $servicio.Estado -eq 'Running')
            try {
                if ($corriendo) { Stop-SisServicio $script:Nombre $script:EsperaMaxima }
                Write-ConfigIPBan $lista
            } finally { if ($corriendo) { Start-SisServicio $script:Nombre $script:EsperaMaxima } }
        }
        Complete-Programas
    } finally { Show-Icono }
}

function Assert-PuedeInstalar {
    if (-not (Test-SisAdministrador)) { throw 'Abre PowerShell como administrador.' }
    $equipo = Get-SisEquipo
    if (-not $equipo.Es64 -or $equipo.Compilacion -lt 14393) { throw 'Hace falta Windows Server 2016 o Windows 10 (versión 1607) o posterior, de 64 bits.' }
    if (Test-Path -LiteralPath $script:RutaBase) { throw "Beiton IDS ya está en $script:RutaBase. Para instalarlo otra vez, quítalo primero desde las Aplicaciones de Windows." }
    foreach ($nombre in $script:Nombre, 'IPBAN') { if (Get-SisServicio $nombre) { throw "Ya existe el servicio $nombre. No se instala encima." } }
    # Al arrancar, IPBan cambia de nombre las reglas viejas "IPBan_*": si hay, son de otra instalación y no se tocan.
    $otras = @(Get-SisReglas | Where-Object { $_.Nombre -like 'IPBan_*' -or $_.Nombre -like "$script:Prefijo*" })
    if ($otras) { throw "El firewall ya tiene reglas con estos nombres: $(($otras.Nombre | Select-Object -First 5) -join ', '). No se instala encima." }
    foreach ($perfil in Get-SisPerfilesFirewall) {
        if (-not $perfil.Activo) { throw "El firewall de Windows está apagado en el perfil $($perfil.Nombre). Beiton IDS no lo enciende: puede cortar otros programas." }
        if (-not $perfil.PermiteReglasLocales) { throw "Una directiva ignora las reglas locales en el perfil $($perfil.Nombre): los bloqueos no servirían." }
    }
}

function Assert-ZipIPBan([string]$Zip, $Fijo) {
    if (-not (Test-Path -LiteralPath $Zip -PathType Leaf)) { throw "No está el archivo $Zip. Bájalo de $($Fijo.origen)" }
    if ((Get-Item -LiteralPath $Zip).Length -ne $Fijo.bytes) { throw 'El archivo de IPBan no mide lo que debe. No se instala.' }
    if ((Get-FileHash -LiteralPath $Zip -Algorithm SHA256).Hash -ne $Fijo.sha256) { throw 'El SHA-256 del archivo de IPBan no coincide. No se instala.' }
}

function Install-IDS {
    param([string]$Paquete, [string]$Zip, [string]$Redes, [switch]$TengoOtraEntrada, [string]$MiDireccion)
    if (-not $TengoOtraEntrada) {
        throw 'Antes de instalar confirma que puedes entrar al servidor sin red (consola o acceso físico) y repite con -TengoOtraEntrada.'
    }
    Assert-PuedeInstalar
    $lista = Read-RedesSeguras $Redes
    Assert-RedesCubren $lista $MiDireccion
    $fijo = [IO.File]::ReadAllText((Join-Path $Paquete 'ipban.json')) | ConvertFrom-Json
    Assert-ZipIPBan $Zip $fijo

    $r = Get-Rutas
    $auditoriaAntes = Get-SisAuditoria $script:AuditoriaInicio
    $auditoriaNueva = $auditoriaAntes -bor 2
    try {
        [void](New-Item -ItemType Directory -Path $r.Base)
        Protect-SisCarpeta $r.Base       # el registro trae nombres de usuario: solo SYSTEM y administradores
        $estado = [ordered]@{ version = $fijo.version; instalado = [DateTime]::UtcNow.ToString('s') + 'Z'; auditoriaAntes = $auditoriaAntes; auditoriaPuesta = $auditoriaNueva }
        Write-TextoSeguro $r.Estado ($estado | ConvertTo-Json)
        [void](New-Item -ItemType Directory -Path $r.Motor, $r.Herramientas)
        Copy-Item -LiteralPath $Redes -Destination $r.Redes
        Copy-Programas $Paquete          # desde aquí ya se puede quitar en «Aplicaciones», aunque lo que sigue se interrumpa

        Expand-Archive -LiteralPath $Zip -DestinationPath $r.Motor
        foreach ($archivo in $r.Ejecutable, $r.Config) { if (-not (Test-Path -LiteralPath $archivo)) { throw "El archivo de IPBan no trae $(Split-Path $archivo -Leaf)." } }
        Copy-Item -LiteralPath (Join-Path $Paquete 'nlog.config') -Destination $r.Motor -Force
        Write-ConfigIPBan @()
        Write-TextoSeguro $r.Ajustes (New-AjustesIPBan $script:RegexObservar 60 5 24 $false)
        Set-Complementos      # antes de encender: así IPBan nunca sale a internet

        if ($auditoriaNueva -ne $auditoriaAntes) { Set-SisAuditoria $script:AuditoriaInicio $auditoriaNueva }
        New-SisServicio $script:Nombre $r.Ejecutable (Join-Path $r.Motor 'extraido')
        Start-SisServicio $script:Nombre $script:EsperaMaxima
        $listo = Wait-Condicion { (Test-Path -LiteralPath $r.Registro) -and (Select-String -LiteralPath $r.Registro -SimpleMatch 'IPBan is running correctly' -Quiet) }
        if (-not $listo) { throw "IPBan no terminó de arrancar en $script:EsperaMaxima segundos." }
        Complete-Programas
        Show-Icono
    } catch {
        $motivo = $_.Exception.Message
        $restos = ''
        try { Uninstall-IDS } catch { $restos = " Además, no se pudo quitar todo: $($_.Exception.Message)" }
        throw "No se instaló: $motivo$restos"
    }
}

function Enable-Bloqueo {
    param([int]$MinutosBloqueo = 60, [int]$Intentos = 5, [switch]$Confirmo, [string]$MiDireccion)
    if (-not (Test-SisAdministrador)) { throw 'Abre PowerShell como administrador.' }
    if (-not (Read-Estado)) { throw 'Beiton IDS no está instalado.' }
    $actual = Get-AjustesActuales      # lo de quien insiste se queda como esté
    Assert-Ajustes $MinutosBloqueo $Intentos $actual.HorasFuerte
    $servicio = Get-SisServicio $script:Nombre
    if (-not $servicio -or $servicio.Estado -ne 'Running') { throw 'El servicio no está corriendo. Corre revisar.ps1.' }
    $r = Get-Rutas
    $lista = Read-RedesSeguras $r.Redes
    Assert-RedesCubren $lista $MiDireccion
    if (-not $Confirmo) { throw ("Estas redes nunca se bloquearán:`n  " + ($lista.Texto -join "`n  ") + "`nSi están todas, repite con -Confirmo.") }
    if ($actual.Observando) { Start-Espera }
    Write-TextoSeguro $r.Ajustes (New-AjustesIPBan (Get-RegexRedes $lista) $MinutosBloqueo $Intentos $actual.HorasFuerte $actual.AlPrimerFallo)
}

function Set-ConfiguracionIDS([string]$TextoRedes, [bool]$Bloquear, [int]$MinutosBloqueo, [int]$Intentos, [string]$MiDireccion, [int]$HorasFuerte = 0, [bool]$AlPrimerFallo = $false, [string[]]$Servicios, $AvisaVersion = $null) {
    # Lo que guarda el panel. Primero se revisa todo; si algo está mal no cambia nada. Sin -Servicios o -AvisaVersion, esos no se tocan.
    if (-not (Test-SisAdministrador)) { throw 'Abre el panel como administrador.' }
    if (-not (Read-Estado)) { throw 'Beiton IDS no está instalado.' }
    Assert-Ajustes $MinutosBloqueo $Intentos $HorasFuerte
    $lista = ConvertFrom-ListaRedes $TextoRedes
    Assert-RedesCubren $lista $MiDireccion
    $pedidos = @(ConvertFrom-ListaServicios $Servicios)
    $servicio = Get-SisServicio $script:Nombre
    $corriendo = [bool]($servicio -and $servicio.Estado -eq 'Running')
    if ($Bloquear -and -not $corriendo) { throw 'El servicio está apagado. Enciéndelo en Inicio antes de activar el bloqueo.' }
    $r = Get-Rutas
    $antes = @{}
    if ($pedidos) { Get-ServiciosIDS | ForEach-Object { $antes[$_.Servicio] = "$($_.Vigila)|$($_.Intentos)" } }
    $cambian = @($pedidos | Where-Object { $antes[$_.Servicio] -ne "$($_.Vigila)|$(if ($_.Vigila) { $_.Intentos } else { 0 })" }).Count -gt 0
    $ajustes = New-AjustesIPBan $(if ($Bloquear) { Get-RegexRedes $lista } else { $script:RegexObservar }) $MinutosBloqueo $Intentos $HorasFuerte $AlPrimerFallo

    if ($null -ne $AvisaVersion -and [bool]$AvisaVersion -ne (Test-AvisaVersion)) { Set-AvisaVersion ([bool]$AvisaVersion) }
    if ($Bloquear -and (Get-AjustesActuales).Observando) { Start-Espera }
    if (-not $cambian) {
        Write-TextoSeguro $r.Redes $TextoRedes
        Write-TextoSeguro $r.Ajustes $ajustes
        if (-not $Bloquear) { Stop-Espera }
        return
    }
    # ipban.config nunca se cambia con IPBan corriendo: si ve cambiar solo ese archivo, por un momento olvida los ajustes de este
    # paquete, y con ellos las redes seguras (docs/ipban-4.1.0.md). Los bloqueos siguen en el firewall mientras tanto.
    try {
        if ($corriendo) { Stop-SisServicio $script:Nombre $script:EsperaMaxima }
        Write-TextoSeguro $r.Redes $TextoRedes
        Write-TextoSeguro $r.Ajustes $ajustes
        Write-ConfigIPBan $pedidos
        if (-not $Bloquear) { Stop-Espera }
    } finally { if ($corriendo) { Start-SisServicio $script:Nombre $script:EsperaMaxima } }
}

function Set-AvisosVistos([DateTime]$Hasta) {
    # Hasta qué momento ya se vieron los avisos. Vale para todos los que administran el equipo.
    if (-not (Test-SisAdministrador)) { throw 'Abre el panel como administrador.' }
    if (-not (Read-Estado)) { throw 'Beiton IDS no está instalado.' }
    Write-TextoSeguro (Get-Rutas).Avisos $Hasta.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
}

function Unblock-Direcciones([string[]]$Direcciones) {
    # Se le pide a IPBan, para que también la quite de su lista; si solo se borrara del firewall, la volvería a poner.
    if (-not (Test-SisAdministrador)) { throw 'Abre el panel como administrador.' }
    $servicio = Get-SisServicio $script:Nombre
    if (-not $servicio -or $servicio.Estado -ne 'Running') { throw 'El servicio está apagado. Usa «Quitar todos los bloqueos».' }
    $limpias = @(foreach ($d in $Direcciones) {
        $ip = $null
        if (-not [Net.IPAddress]::TryParse($d, [ref]$ip)) { throw "'$d' no es una dirección." }
        $ip.ToString()
    })
    if (-not $limpias.Count) { throw 'No hay direcciones para desbloquear.' }
    $archivo = Join-Path (Get-Rutas).Motor 'unban.txt'
    if (-not (Wait-Condicion { -not (Test-Path -LiteralPath $archivo) })) { throw 'IPBan no ha atendido el desbloqueo anterior. Revisa el servicio.' }
    Write-TextoSeguro $archivo (($limpias -join "`r`n") + "`r`n")
    $libres = Wait-Condicion {
        if (Test-Path -LiteralPath $archivo) { return $false }
        $puestas = @(Get-ReglasPropias | Where-Object { $_.Accion -eq 'Block' } | ForEach-Object { $_.Direcciones } | ForEach-Object { ($_ -split '/')[0] })
        -not @($limpias | Where-Object { $puestas -contains $_ }).Count
    }
    if (-not $libres) { throw "Se pidió el desbloqueo, pero después de $script:EsperaMaxima segundos el firewall todavía tiene alguna dirección." }
}

function Invoke-Paso([string]$Que, [scriptblock]$Paso, [Collections.ArrayList]$Fallas) {
    # En una emergencia un paso que falla no detiene los demás.
    try { [void](& $Paso) } catch { [void]$Fallas.Add("${Que}: $($_.Exception.Message)") }
}

function Remove-ReglasPropias {
    $fallas = @()
    foreach ($regla in Get-ReglasPropias) { try { Remove-SisRegla $regla.Id } catch { $fallas += "$($regla.Nombre): $($_.Exception.Message)" } }
    if ($fallas) { throw ($fallas -join '; ') }
}

function Clear-Bloqueos([switch]$SinTerminarEspera) {
    # Funciona sin red. El orden importa: primero se detiene el servicio para que no vuelva a crear las reglas.
    if (-not (Test-SisAdministrador)) { throw 'Abre PowerShell como administrador.' }
    $r = Get-Rutas
    $ajustes = Get-AjustesActuales
    $fallas = New-Object Collections.ArrayList
    if (Get-SisServicio $script:Nombre) {
        Invoke-Paso 'Desactivar el servicio' { Set-SisInicioServicio $script:Nombre 'disabled' } $fallas
        Invoke-Paso 'Detener el servicio' { Stop-SisServicio $script:Nombre $script:EsperaMaxima } $fallas
    }
    Invoke-Paso 'Quitar las reglas' { Remove-ReglasPropias } $fallas
    if (Test-Path -LiteralPath $r.Motor) {
        Invoke-Paso 'Volver a observación' { Write-TextoSeguro $r.Ajustes (New-AjustesIPBan $script:RegexObservar $ajustes.Minutos $ajustes.Intentos $ajustes.HorasFuerte $ajustes.AlPrimerFallo) } $fallas
        # Sin esto, IPBan volvería a poner los bloqueos vigentes al arrancar.
        Invoke-Paso 'Borrar la lista de bloqueos' {
            foreach ($cola in '', '-wal', '-shm') { $a = $r.BaseDatos + $cola; if (Test-Path -LiteralPath $a) { Remove-Item -LiteralPath $a -Force } }
        } $fallas
    }
    $quedan = @(Get-ReglasPropias)
    if ($quedan.Count) { [void]$fallas.Add("Quedaron $($quedan.Count) reglas: $($quedan.Nombre -join ', ')") }
    if (-not $fallas.Count -and -not $SinTerminarEspera) { Stop-Espera }
    if ($fallas.Count) { throw ("No se completó todo:`n  " + ($fallas -join "`n  ")) }
}

function Resume-Observacion([switch]$SinTerminarEspera) {
    if (-not (Test-SisAdministrador)) { throw 'Abre PowerShell como administrador.' }
    if (-not (Read-Estado)) { throw 'Beiton IDS no está instalado.' }
    $ajustes = Get-AjustesActuales
    Write-TextoSeguro (Get-Rutas).Ajustes (New-AjustesIPBan $script:RegexObservar $ajustes.Minutos $ajustes.Intentos $ajustes.HorasFuerte $ajustes.AlPrimerFallo)
    if (-not $SinTerminarEspera) { Stop-Espera }
    Set-SisInicioServicio $script:Nombre 'delayed-auto'
    Start-SisServicio $script:Nombre $script:EsperaMaxima
}

function Uninstall-IDS {
    if (-not (Test-SisAdministrador)) { throw 'Abre PowerShell como administrador.' }
    $r = Get-Rutas
    $estado = $null
    $fallas = New-Object Collections.ArrayList
    Close-Programas
    try { $estado = Read-Estado } catch { [void]$fallas.Add("Leer estado.json: $($_.Exception.Message)") }
    # Una carpeta sin estado.json no la hizo este paquete: no se borra.
    $carpetaPropia = [bool]$estado -or ((Test-Path -LiteralPath $r.Base) -and -not (Get-ChildItem -LiteralPath $r.Base -Force))

    if (Get-SisServicio $script:Nombre) {
        Invoke-Paso 'Desactivar el servicio' { Set-SisInicioServicio $script:Nombre 'disabled' } $fallas
        Invoke-Paso 'Detener el servicio' { Stop-SisServicio $script:Nombre $script:EsperaMaxima } $fallas
        Invoke-Paso 'Quitar el servicio' { Remove-SisServicio $script:Nombre } $fallas
    }
    Invoke-Paso 'Quitar las reglas' { Remove-ReglasPropias } $fallas
    Invoke-Paso 'Quitar la regla de salida' { Remove-SisReglaSalida $script:ReglaSalida } $fallas
    Invoke-Paso 'Quitar la tarea que suelta el bloqueo' { Remove-SisRelevo $script:Relevo } $fallas
    Invoke-Paso 'Quitar la tarea que busca versiones' { Remove-SisBuscador $script:Buscador } $fallas
    if ($estado -and $estado.auditoriaPuesta -ne $estado.auditoriaAntes) {
        # Solo si sigue como la dejamos: si alguien la cambió después, es suya.
        Invoke-Paso 'Regresar la auditoría' {
            if ((Get-SisAuditoria $script:AuditoriaInicio) -eq $estado.auditoriaPuesta) { Set-SisAuditoria $script:AuditoriaInicio $estado.auditoriaAntes }
        } $fallas
    }
    if ($estado -and $null -ne $estado.kerberosAntes -and $estado.kerberosPuesta -ne $estado.kerberosAntes) {
        Invoke-Paso 'Regresar la auditoría de Active Directory' {
            if ((Get-SisAuditoria $script:AuditoriaKerberos) -eq $estado.kerberosPuesta) { Set-SisAuditoria $script:AuditoriaKerberos $estado.kerberosAntes }
        } $fallas
    }
    $quedanReglas = @(Get-ReglasPropias)
    if ($quedanReglas.Count) { [void]$fallas.Add("Quedaron $($quedanReglas.Count) reglas: $($quedanReglas.Nombre -join ', ')") }
    if (Get-SisServicio $script:Nombre) { [void]$fallas.Add('El servicio sigue ahí; puede hacer falta reiniciar.') }

    if (Test-Path -LiteralPath $r.Base) {
        if (-not $carpetaPropia) { [void]$fallas.Add("$($r.Base) no la creó este paquete; no se borró.") }
        elseif ($fallas.Count) { [void]$fallas.Add("Se conservó $($r.Base) para poder quitarlo otra vez.") }
        else { Invoke-Paso 'Borrar la carpeta' { Remove-Item -LiteralPath $r.Base -Recurse -Force } $fallas }
    }
    if (-not $fallas.Count) {
        Invoke-Paso 'Quitar el icono' { Remove-SisIcono $script:Icono } $fallas
        Invoke-Paso 'Quitar del menú Inicio' { Remove-SisAcceso } $fallas
        Invoke-Paso 'Quitar de Aplicaciones' { Remove-SisPrograma $script:Nombre } $fallas
    }
    if ($fallas.Count) { throw ("No se quitó todo:`n  " + ($fallas -join "`n  ")) }
}
