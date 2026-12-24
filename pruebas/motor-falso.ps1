# Imitación de IPBan 4.1.0 para las pruebas. NO es IPBan: sigue lo que se leyó en su código (docs/ipban-4.1.0.md)
# para comprobar que la configuración, las reglas y los scripts de este paquete encajan. Lee los ajustes reales que
# escribe el paquete y guarda los bloqueos en un archivo donde IPBan guarda su base.
$script:Motor = $null
function New-MotorFalso { $script:Motor = @{ Ahora = [DateTime]'2026-01-01T00:00:00Z'; Fallos = @{}; Bloqueos = @{}; Ultimo = @{}; Pendientes = New-Object Collections.ArrayList; Ignorados = 0 } }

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
function Get-BaseFalsa { (Get-Rutas).BaseDatos }

function Update-FirewallFalso {
    $activas = @($script:Motor.Bloqueos.Keys)
    foreach ($vieja in @($script:F.Reglas | Where-Object { $_.Nombre -match "^$($script:Motor.Prefijo)Block_[0-9]+$" })) { $script:F.Reglas.Remove($vieja) }
    for ($i = 0; $i -lt $activas.Count; $i += 1000) {     # IPBan pone hasta 1000 direcciones por regla
        Add-ReglaFalsa "$($script:Motor.Prefijo)Block_$i" 'IPBan' 'Block' $activas[$i..([Math]::Min($i + 999, $activas.Count - 1))]
    }
    $renglones = $script:Motor.Bloqueos.GetEnumerator() | ForEach-Object { "$($_.Key)|$($_.Value.Ticks)" }
    [IO.File]::WriteAllLines((Get-BaseFalsa), [string[]]@($renglones))
}
function Start-MotorFalso {
    # Al arrancar vuelve a poner los bloqueos de su base.
    $script:Motor.Fallos = @{}; $script:Motor.Bloqueos = @{}; $script:Motor.Pendientes.Clear()
    if (Test-Path -LiteralPath (Get-BaseFalsa)) {
        foreach ($renglon in [IO.File]::ReadAllLines((Get-BaseFalsa))) { $ip, $fin = $renglon -split '\|'; $script:Motor.Bloqueos[$ip] = New-Object DateTime ([long]$fin), 'Utc' }
    }
    Invoke-CicloFalso
    [IO.File]::WriteAllText((Get-Rutas).Registro, 'WARN|IPBan|IPBan is running correctly. You can perform a failed login')
}
function Invoke-CicloFalso([int]$Segundos = 15) {
    if ($script:F.Servicios['BeitonIDS'].Estado -ne 'Running') { $script:Motor.Pendientes.Clear(); return }
    $script:Motor.Ahora = $script:Motor.Ahora.AddSeconds($Segundos)
    $ajustes = Read-AjustesIPBan (Get-Rutas).Ajustes
    $script:Motor.Prefijo = $ajustes['FirewallRulePrefix']
    $seguras = New-Object Text.RegularExpressions.Regex $ajustes['WhitelistRegex'], 'IgnoreCase, CultureInvariant'
    $d = $ajustes['BanTime'] -split ':'
    $duracion = New-Object TimeSpan ([int]$d[0]), ([int]$d[1]), ([int]$d[2]), ([int]$d[3])
    foreach ($ip in @($script:Motor.Bloqueos.Keys)) { if ($script:Motor.Bloqueos[$ip] -le $script:Motor.Ahora -or $seguras.IsMatch($ip)) { $script:Motor.Bloqueos.Remove($ip) } }
    foreach ($evento in $script:Motor.Pendientes) {
        $ip = $evento.Ip
        if ((Test-Privada $ip) -or $seguras.IsMatch($ip)) { $script:Motor.Ignorados++; continue }
        if ($script:Motor.Bloqueos.ContainsKey($ip)) { continue }
        $script:Motor.Fallos[$ip] = 1 + [int]$script:Motor.Fallos[$ip]
        if ($script:Motor.Fallos[$ip] -ge [int]$ajustes['FailedLoginAttemptsBeforeBan']) { $script:Motor.Bloqueos[$ip] = $script:Motor.Ahora + $duracion; $script:Motor.Fallos.Remove($ip) }
    }
    $script:Motor.Pendientes.Clear()
    Update-FirewallFalso
}
