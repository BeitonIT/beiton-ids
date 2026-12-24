# Imitación de IPBan 4.1.0 para las pruebas. NO es IPBan: sigue lo que se leyó en su código (docs/ipban-4.1.0.md)
# para comprobar que la configuración, las reglas y los scripts de este paquete encajan. Lee los ajustes reales que
# escribe el paquete y guarda los bloqueos en un archivo donde IPBan guarda su base.
$script:Motor = $null
function New-MotorFalso { $script:Motor = @{ Ahora = [DateTime]'2026-01-01T00:00:00Z'; Datos = @{}; NoDesbloquea = $false; Fallos = @{}; Bloqueos = @{}; Nivel = @{}; Ultimo = @{}; Pendientes = New-Object Collections.ArrayList; Ignorados = 0 } }

function Read-EventoFalso([string]$Xml) {
    # Mismas condiciones que el grupo RDP de ipban.config: errores de auditoría, evento 4625 e IpAddress.
    $doc = New-Object Xml.XmlDocument
    $doc.LoadXml(($Xml -replace " xmlns='[^']*'", ''))
    if ($doc.SelectSingleNode('//Keywords').InnerText -ne '0x8010000000000000') { return }
    if ($doc.SelectSingleNode('//EventID').InnerText -notmatch '^(4625|4768|6273)$') { return }
    $nodo = $doc.SelectSingleNode("//Data[@Name='IpAddress']")
    $ip = $null
    if (-not $nodo -or -not [Net.IPAddress]::TryParse($nodo.InnerText.Trim(), [ref]$ip)) { return }
    if ($ip.IsIPv4MappedToIPv6) { $ip = $ip.MapToIPv4() }
    [pscustomobject]@{ Ip = $ip.ToString(); Usuario = $doc.SelectSingleNode("//Data[@Name='TargetUserName']").InnerText }
}
function Send-Evento4625([string]$Ip, [string]$Usuario = 'Administrador') {
    $usuarioXml = [Security.SecurityElement]::Escape($Usuario)
    $e = Read-EventoFalso ("<Event xmlns='http://schemas.microsoft.com/win/2004/08/events/event'><System><EventID>4625</EventID><Keywords>0x8010000000000000</Keywords></System>" +
        "<EventData><Data Name='TargetUserName'>$usuarioXml</Data><Data Name='LogonType'>3</Data><Data Name='ProcessName'>-</Data><Data Name='IpAddress'>$Ip</Data></EventData></Event>")
    if ($e) { [void]$script:Motor.Pendientes.Add($e) }
}
function Test-Privada([string]$Ip) { $Ip -match '^(10\.|127\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.|fe80:|fc)' -or $Ip -eq '::1' }
function ConvertTo-Ms([DateTime]$Fecha) { [long]($Fecha.ToUniversalTime() - [DateTime]::SpecifyKind('1970-01-01', 'Utc')).TotalMilliseconds }
# Mientras el código espera, IPBan sigue trabajando.
function Start-Sleep([int]$Milliseconds) { if ($script:Motor) { Invoke-DesbloqueoFalso }; Microsoft.PowerShell.Utility\Start-Sleep -Milliseconds $Milliseconds }
function Invoke-DesbloqueoFalso {
    # IPBan lee unban.txt en su ciclo, suelta esas direcciones y borra el archivo.
    $archivo = Join-Path (Get-Rutas).Motor 'unban.txt'
    if ($script:Motor.NoDesbloquea -or -not (Test-Path -LiteralPath $archivo)) { return }
    foreach ($ip in [IO.File]::ReadAllLines($archivo)) { $script:Motor.Bloqueos.Remove($ip) }
    Remove-Item -LiteralPath $archivo
    Update-FirewallFalso
}
function Get-BaseFalsa { (Get-Rutas).BaseDatos }

function Update-FirewallFalso {
    $activas = @($script:Motor.Bloqueos.Keys)
    foreach ($vieja in @($script:F.Reglas | Where-Object { $_.Nombre -match "^$($script:Motor.Prefijo)Block_[0-9]+$" })) { $script:F.Reglas.Remove($vieja) }
    for ($i = 0; $i -lt $activas.Count; $i += 1000) {     # IPBan pone hasta 1000 direcciones por regla
        Add-ReglaFalsa "$($script:Motor.Prefijo)Block_$i" 'IPBan' 'Block' $activas[$i..([Math]::Min($i + 999, $activas.Count - 1))]
    }
    # La misma tabla que crea IPBan, con las columnas que se usan.
    $sql = New-Object Text.StringBuilder
    foreach ($b in $script:Motor.Bloqueos.GetEnumerator()) {
        $datos = $script:Motor.Datos[$b.Key]
        [void]$sql.Append($(if ($sql.Length) { ',' } else { 'INSERT INTO IPAddresses VALUES ' })).Append("('$($b.Key)',$($datos.Intentos),$($datos.Desde),0,$(ConvertTo-Ms $b.Value),'$($datos.Usuario.Replace("'", "''"))','RDP')")
    }
    $base = Get-BaseFalsa
    foreach ($s in 'CREATE TABLE IF NOT EXISTS IPAddresses (IPAddressText VARCHAR(64), FailedLoginCount BIGINT, BanDate BIGINT, State INT, BanEndDate BIGINT, UserName TEXT, Source TEXT)', 'DELETE FROM IPAddresses', $sql.ToString()) {
        if ($s) { [void][Lector]::Consultar($base, $s, $true) }
    }
}
function Start-MotorFalso {
    # Al arrancar vuelve a poner los bloqueos de su base.
    $script:Motor.Fallos = @{}; $script:Motor.Bloqueos = @{}; $script:Motor.Nivel = @{}; $script:Motor.Pendientes.Clear()
    if (Test-Path -LiteralPath (Get-BaseFalsa)) {
        foreach ($f in [Lector]::Consultar((Get-BaseFalsa), 'SELECT IPAddressText, BanEndDate, FailedLoginCount, BanDate, UserName FROM IPAddresses')) {
            $script:Motor.Bloqueos[$f[0]] = [DateTime]::SpecifyKind('1970-01-01', 'Utc').AddMilliseconds([long]$f[1])
            $script:Motor.Datos[$f[0]] = @{ Intentos = [int]$f[2]; Desde = [long]$f[3]; Usuario = $f[4] }
        }
    }
    Invoke-CicloFalso
    [IO.File]::AppendAllText((Get-Rutas).Registro, "`nWARN|IPBan|IPBan is running correctly. You can perform a failed login`n")
}
function Invoke-CicloFalso([int]$Segundos = 15) {
    if ($script:F.Servicios['BeitonIDS'].Estado -ne 'Running') { $script:Motor.Pendientes.Clear(); return }
    $script:Motor.Ahora = $script:Motor.Ahora.AddSeconds($Segundos)
    $ajustes = Read-AjustesIPBan (Get-Rutas).Ajustes
    $script:Motor.Prefijo = $ajustes['FirewallRulePrefix']
    $seguras = New-Object Text.RegularExpressions.Regex $ajustes['WhitelistRegex'], 'IgnoreCase, CultureInvariant'
    # Varios tiempos separados por coma: cada bloqueo de la misma dirección usa el siguiente. Cero es lo más que se puede.
    $tiempos = @($ajustes['BanTime'] -split ',' | ForEach-Object { $d = $_ -split ':'; $x = New-Object TimeSpan ([int]$d[0]), ([int]$d[1]), ([int]$d[2]), ([int]$d[3]); if ($x.Ticks) { $x } else { [TimeSpan]::FromDays(9999) } })
    $aCero = $ajustes['ResetFailedLoginCountForUnbannedIPAddresses'] -eq 'true'
    $config = New-Object Xml.XmlDocument; $config.LoadXml([IO.File]::ReadAllText((Get-Rutas).Config))
    $grupo = $config.SelectSingleNode("//ExpressionsToBlock//Group[Source='RDP']")
    $tope = if ($grupo -and [int]$grupo.FailedLoginThreshold) { [int]$grupo.FailedLoginThreshold } else { [int]$ajustes['FailedLoginAttemptsBeforeBan'] }
    foreach ($ip in @($script:Motor.Bloqueos.Keys)) {
        if ($seguras.IsMatch($ip)) { $script:Motor.Bloqueos.Remove($ip); $script:Motor.Nivel.Remove($ip) }
        elseif ($script:Motor.Bloqueos[$ip] -le $script:Motor.Ahora) {
            $script:Motor.Bloqueos.Remove($ip)
            $script:Motor.Nivel[$ip] = 1 + [int]$script:Motor.Nivel[$ip]
            if ($script:Motor.Nivel[$ip] -ge $tiempos.Count) { $script:Motor.Nivel.Remove($ip) }      # pasó el último: empieza de cero
            elseif (-not $aCero) { $script:Motor.Fallos[$ip] = $script:Motor.Datos[$ip].Intentos }
        }
    }
    foreach ($evento in $script:Motor.Pendientes) {
        $ip = $evento.Ip
        if (-not $grupo) { continue }                      # ese servicio no se vigila
        if ((Test-Privada $ip) -or $seguras.IsMatch($ip)) { $script:Motor.Ignorados++; continue }
        if ($script:Motor.Bloqueos.ContainsKey($ip)) { continue }
        $script:Motor.Fallos[$ip] = 1 + [int]$script:Motor.Fallos[$ip]
        if ($script:Motor.Fallos[$ip] -ge $tope) {
            $script:Motor.Datos[$ip] = @{ Intentos = $(if ($aCero) { 0 } else { $script:Motor.Fallos[$ip] }); Desde = (ConvertTo-Ms $script:Motor.Ahora); Usuario = $evento.Usuario }
            $script:Motor.Bloqueos[$ip] = $script:Motor.Ahora + $tiempos[[Math]::Min([int]$script:Motor.Nivel[$ip], $tiempos.Count - 1)]; $script:Motor.Fallos.Remove($ip)
        }
    }
    $script:Motor.Pendientes.Clear()
    Update-FirewallFalso
}
