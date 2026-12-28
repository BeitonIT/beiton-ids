# Beiton IDS: lo único que toca Windows. Cada función hace una sola cosa; las decisiones van en nucleo.ps1.

function Test-SisAdministrador {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-SisEquipo { [pscustomobject]@{ Compilacion = [Environment]::OSVersion.Version.Build; Es64 = [Environment]::Is64BitOperatingSystem -and [Environment]::Is64BitProcess } }

function Get-SisPerfilesFirewall {
    # ActiveStore trae lo que de verdad se aplica, con las directivas del dominio.
    Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop | ForEach-Object {
        [pscustomobject]@{ Nombre = "$($_.Name)"; Activo = "$($_.Enabled)" -eq 'True'; PermiteReglasLocales = "$($_.AllowLocalFirewallRules)" -ne 'False' }
    }
}

function Get-SisReglas {
    # Se leen todas y se filtra aquí: buscar por nombre da error cuando no hay, y ese error taparía uno de verdad.
    Get-NetFirewallRule -PolicyStore PersistentStore -ErrorAction Stop |
        Where-Object { $_.DisplayName -like 'BeitonIDS_*' -or $_.DisplayName -like 'IPBan_*' } | ForEach-Object {
            [pscustomobject]@{
                Id          = $_.Name
                Nombre      = $_.DisplayName
                Grupo       = $_.Group
                Accion      = "$($_.Action)"
                Direcciones = @(($_ | Get-NetFirewallAddressFilter -ErrorAction Stop).RemoteAddress)
            }
        }
}

function Remove-SisRegla([string]$Id) { Remove-NetFirewallRule -PolicyStore PersistentStore -Name $Id -ErrorAction Stop }

function Set-SisReglaSalida([string]$Nombre, [string]$Programa) {
    # IPBan no necesita internet. Las consultas de nombres las hace Windows, no él, y siguen funcionando.
    Remove-SisReglaSalida $Nombre
    [void](New-NetFirewallRule -PolicyStore PersistentStore -DisplayName $Nombre -Group 'Beiton IDS' -Direction Outbound -Program $Programa -Action Block -Profile Any -Enabled True -ErrorAction Stop)
}

function Get-ReglaSalida([string]$Nombre) {
    # Que no exista no es un error; cualquier otra cosa sí.
    try { Get-NetFirewallRule -PolicyStore PersistentStore -DisplayName $Nombre -ErrorAction Stop | Where-Object { $_.Group -eq 'Beiton IDS' } }
    catch { if ($_.FullyQualifiedErrorId -notlike 'CmdletizationQuery_NotFound*') { throw } }
}

function Test-SisReglaSalida([string]$Nombre) { [bool]@(Get-ReglaSalida $Nombre | Where-Object { "$($_.Enabled)" -eq 'True' }).Count }

function Remove-SisReglaSalida([string]$Nombre) { Get-ReglaSalida $Nombre | Remove-NetFirewallRule -ErrorAction Stop }

function Get-SisEsControlador { (Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 30 -ErrorAction Stop).ProductType -eq 2 }

function Get-SisServicio([string]$Nombre) {
    $s = Get-CimInstance -ClassName Win32_Service -Filter "Name='$Nombre'" -OperationTimeoutSec 30 -ErrorAction Stop
    if (-not $s) { return $null }
    $memoria = $null; $cpu = $null
    if ($s.ProcessId) {
        $p = Get-Process -Id $s.ProcessId -ErrorAction SilentlyContinue
        if ($p) { $memoria = [Math]::Round($p.WorkingSet64 / 1MB, 1); $cpu = [Math]::Round($p.TotalProcessorTime.TotalSeconds, 1) }
    }
    [pscustomobject]@{ Estado = $s.State; Inicio = $s.StartMode; ProcesoId = $s.ProcessId; Cuenta = $s.StartName; MemoriaMB = $memoria; CpuSegundos = $cpu }
}

function Invoke-SisPrograma([string]$Programa, [string[]]$Argumentos) {
    $salida = & (Join-Path $env:SystemRoot "System32\$Programa") @Argumentos
    if ($LASTEXITCODE -ne 0) { throw "$Programa terminó con error ${LASTEXITCODE}: $($salida -join ' ')" }
    $salida
}

function New-SisServicio([string]$Nombre, [string]$Ejecutable, [string]$CarpetaExtraccion) {
    # Corre como SYSTEM porque IPBan necesita leer el registro de Seguridad y cambiar el firewall.
    [void](New-Service -Name $Nombre -BinaryPathName "`"$Ejecutable`"" -DisplayName 'Beiton IDS' `
        -Description 'Bloquea en el firewall las direcciones con muchos intentos fallidos de entrar. Motor: IPBan.' -StartupType Automatic -ErrorAction Stop)
    # .NET saca sus bibliotecas aquí y no en Windows\Temp, para que al desinstalar no quede nada.
    [void](New-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$Nombre" -Name Environment -PropertyType MultiString `
        -Value @("DOTNET_BUNDLE_EXTRACT_BASE_DIR=$CarpetaExtraccion") -ErrorAction Stop)
    [void](Invoke-SisPrograma 'sc.exe' @('config', $Nombre, 'start=', 'delayed-auto'))
    [void](Invoke-SisPrograma 'sc.exe' @('failure', $Nombre, 'reset=', '9999', 'actions=', 'restart/60000/restart/60000/restart/60000'))
}

function Set-SisInicioServicio([string]$Nombre, [string]$Inicio) { [void](Invoke-SisPrograma 'sc.exe' @('config', $Nombre, 'start=', $Inicio)) }

function Start-SisServicio([string]$Nombre, [int]$Segundos) {
    $s = Get-Service -Name $Nombre -ErrorAction Stop
    if ($s.Status -ne 'Running') { $s.Start(); $s.WaitForStatus('Running', [TimeSpan]::FromSeconds($Segundos)) }
}

function Stop-SisServicio([string]$Nombre, [int]$Segundos) {
    $s = Get-Service -Name $Nombre -ErrorAction Stop
    if ($s.Status -eq 'Stopped') { return }
    # Se guarda el proceso antes de pedir el cierre, para terminar ese y no otro si no responde.
    $proceso = (Get-SisServicio $Nombre).ProcesoId
    try { $s.Stop(); $s.WaitForStatus('Stopped', [TimeSpan]::FromSeconds($Segundos)) }
    catch {
        if (-not $proceso) { throw }
        Stop-Process -Id $proceso -Force -ErrorAction Stop
        $s.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(15))
    }
}

function Remove-SisServicio([string]$Nombre) { [void](Invoke-SisPrograma 'sc.exe' @('delete', $Nombre)) }

function Get-SisDireccionesPropias { Get-SisRedesPropias | ForEach-Object { $_.Direccion } }

function Get-SisRedesPropias {
    Get-NetIPAddress -AddressState Preferred -ErrorAction Stop |
        Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -ne '::1' -and $_.IPAddress -notlike 'fe80:*' -and $_.IPAddress -notlike '169.254.*' } |
        ForEach-Object { [pscustomobject]@{ Direccion = ($_.IPAddress -split '%')[0]; Prefijo = [int]$_.PrefixLength } }
}

function Get-SisMiSesion {
    # Windows anota de qué dirección llegó cada sesión: 21 entrada, 25 reconexión.
    $numero = (Get-Process -Id $PID).SessionId
    $consulta = "*[System[(EventID=21 or EventID=25)] and UserData/*[SessionID='$numero']]"
    $direccion = $null
    try {
        $evento = Get-WinEvent -LogName 'Microsoft-Windows-TerminalServices-LocalSessionManager/Operational' -FilterXPath $consulta -MaxEvents 1 -ErrorAction Stop
        $nodo = ([xml]$evento.ToXml()).SelectSingleNode("//*[local-name()='Address']")
        if ($nodo) { $direccion = $nodo.InnerText.Trim() }
    } catch { $direccion = $null }
    $ip = $null
    if ($direccion -and [Net.IPAddress]::TryParse(($direccion -split '%')[0], [ref]$ip)) { return [pscustomobject]@{ Tipo = 'Remota'; Direccion = $direccion } }
    # La variable SESSIONNAME no siempre llega a un programa abierto como administrador; esto sí.
    if (-not ('BeitonIDS.Sesion' -as [type])) {
        Add-Type -Namespace BeitonIDS -Name Sesion -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint WTSGetActiveConsoleSessionId();'
    }
    if ($numero -eq [BeitonIDS.Sesion]::WTSGetActiveConsoleSessionId()) { return [pscustomobject]@{ Tipo = 'Local'; Direccion = $null } }
    [pscustomobject]@{ Tipo = 'Desconocida'; Direccion = $null }
}

function Get-SisSeguridad {
    # Cómo está el equipo, para los consejos. Lo que no se pueda leer queda en $null.
    $valor = { param($clave, $nombre) try { (Get-ItemProperty -LiteralPath $clave -Name $nombre -ErrorAction Stop).$nombre } catch { $null } }
    $terminal = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
    $directiva = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services'      # la directiva manda sobre lo local
    $cerrado = & $valor $directiva 'fDenyTSConnections'; if ($null -eq $cerrado) { $cerrado = & $valor $terminal 'fDenyTSConnections' }
    $nla = & $valor $directiva 'UserAuthentication'; if ($null -eq $nla) { $nla = & $valor "$terminal\WinStations\RDP-Tcp" 'UserAuthentication' }
    $smb1 = $null; try { $smb1 = [bool](Get-SmbServerConfiguration -ErrorAction Stop).EnableSMB1Protocol } catch { $smb1 = $null }
    $admin = $null
    try {
        $cuenta = Get-CimInstance -ClassName Win32_UserAccount -Filter "LocalAccount=True AND SID LIKE 'S-1-5-21-%-500'" -OperationTimeoutSec 30 -ErrorAction Stop
        $admin = [bool](@($cuenta | Where-Object { -not $_.Disabled }).Count)
    } catch { $admin = $null }
    [pscustomobject]@{
        EscritorioRemoto = $(if ($null -ne $cerrado) { $cerrado -eq 0 }); ExigeNLA = $(if ($null -ne $nla) { $nla -ne 0 })
        Smb1 = $smb1; AdministradorActivo = $admin
    }
}

function Get-SisAuditoria([string]$Guid) {
    $archivo = Join-Path ([IO.Path]::GetTempPath()) ("beitonids-" + [Guid]::NewGuid().ToString('N') + '.csv')
    try {
        [void](Invoke-SisPrograma 'auditpol.exe' @('/backup', "/file:$archivo"))
        ConvertFrom-RespaldoAuditoria (Get-Content -LiteralPath $archivo) $Guid
    } finally { Remove-Item -LiteralPath $archivo -Force -ErrorAction SilentlyContinue }
}

function Set-SisAuditoria([string]$Guid, [int]$Valor) {
    $si = @{ $true = 'enable'; $false = 'disable' }
    [void](Invoke-SisPrograma 'auditpol.exe' @('/set', "/subcategory:$Guid", "/success:$($si[[bool]($Valor -band 1)])", "/failure:$($si[[bool]($Valor -band 2)])"))
}

function Set-SisPrograma([string]$Nombre, [string]$Version, [string]$Desinstalador) {
    # Lo que Windows muestra en «Aplicaciones».
    $clave = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$Nombre"
    [void](New-Item -Path $clave -Force -ErrorAction Stop)
    $textos = @{ DisplayName = 'Beiton IDS'; DisplayVersion = $Version; Publisher = 'Beiton'; UninstallString = "`"$Desinstalador`""; DisplayIcon = $Desinstalador; InstallLocation = (Split-Path $Desinstalador) }
    foreach ($k in $textos.Keys) { [void](New-ItemProperty -Path $clave -Name $k -Value $textos[$k] -PropertyType String -ErrorAction Stop) }
    foreach ($k in 'NoModify', 'NoRepair') { [void](New-ItemProperty -Path $clave -Name $k -Value 1 -PropertyType DWord -ErrorAction Stop) }
}

function Remove-SisPrograma([string]$Nombre) {
    $clave = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$Nombre"
    if (Test-Path -LiteralPath $clave) { Remove-Item -LiteralPath $clave -Recurse -Force -ErrorAction Stop }
}

function Protect-SisCarpeta([string]$Ruta) {
    [void](Invoke-SisPrograma 'icacls.exe' @($Ruta, '/inheritance:r', '/grant:r', '*S-1-5-18:(OI)(CI)F', '*S-1-5-32-544:(OI)(CI)F', '*S-1-5-32-545:(RX)'))
    # Los usuarios solo pasan por la carpeta; lo de adentro no lo pueden leer, salvo lo que abra Grant-SisLectura.
}

function Grant-SisLectura([string]$Archivo) { [void](Invoke-SisPrograma 'icacls.exe' @($Archivo, '/grant:r', '*S-1-5-32-545:(RX)')) }

function Get-SisRutaAcceso { Join-Path ([Environment]::GetFolderPath('CommonPrograms')) 'Beiton IDS.lnk' }

function Set-SisIcono([string]$Nombre, [string]$Xml) { [void](Register-ScheduledTask -TaskName $Nombre -Xml $Xml -Force -ErrorAction Stop) }

function Set-SisRelevo([string]$Nombre, [string]$Xml) { [void](Register-ScheduledTask -TaskName $Nombre -Xml $Xml -Force -ErrorAction Stop) }

function Remove-SisRelevo([string]$Nombre) {
    if (Get-ScheduledTask -TaskName $Nombre -TaskPath '\' -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $Nombre -TaskPath '\' -Confirm:$false -ErrorAction Stop }
}

function Test-SisActualizador([string]$Nombre) { [bool](Get-ScheduledTask -TaskName $Nombre -TaskPath '\' -ErrorAction SilentlyContinue) }

function Set-SisActualizador([string]$Nombre, [string]$Xml) { [void](Register-ScheduledTask -TaskName $Nombre -Xml $Xml -Force -ErrorAction Stop) }

function Remove-SisActualizador([string]$Nombre) {
    if (Get-ScheduledTask -TaskName $Nombre -TaskPath '\' -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $Nombre -TaskPath '\' -Confirm:$false -ErrorAction Stop }
}

function Save-SisDescarga([string]$Url, [string]$Archivo, [long]$Tope, [int]$Segundos) {
    # La única conexión a internet de todo el paquete. Solo baja: no manda nada del equipo.
    $limite = [DateTime]::UtcNow.AddSeconds($Segundos)
    # En Windows Server 2016, .NET no siempre ofrece TLS 1.2 por su cuenta.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $respuesta = $null
    try {
        $peticion = [Net.WebRequest]::Create($Url)
        $peticion.UserAgent = 'Beiton-IDS'; $peticion.Timeout = 30000; $peticion.ReadWriteTimeout = 30000
        $respuesta = $peticion.GetResponse()
        if ($respuesta.ResponseUri.Scheme -ne 'https') { throw 'la conexión no es segura.' }
        $entra = $respuesta.GetResponseStream()
        $sale = [IO.File]::Create($Archivo)
        try {
            $parte = New-Object byte[] 65536; $van = 0
            while (($n = $entra.Read($parte, 0, $parte.Length)) -gt 0) {
                $van += $n
                if ($van -gt $Tope) { throw 'el archivo es más grande de lo que debe.' }
                if ([DateTime]::UtcNow -gt $limite) { throw "no terminó en $Segundos segundos." }
                $sale.Write($parte, 0, $n)
            }
        } finally { $sale.Dispose() }
    } catch {
        $motivo = $_.Exception.GetBaseException().Message
        if (Test-Path -LiteralPath $Archivo) { Remove-Item -LiteralPath $Archivo -Force -ErrorAction SilentlyContinue }
        throw "No se pudo bajar de GitHub: $motivo"
    } finally { if ($respuesta) { $respuesta.Dispose() } }
}

function Invoke-SisInstalador([string]$Archivo, [int]$Minutos) {
    # Sin ventana. Contesta con texto y con 0 si terminó bien; por dentro tiene su propio tope, más corto.
    $inicio = New-Object Diagnostics.ProcessStartInfo $Archivo, '/callado'
    $inicio.UseShellExecute = $false; $inicio.RedirectStandardOutput = $true; $inicio.StandardOutputEncoding = New-Object Text.UTF8Encoding $false
    $inicio.WorkingDirectory = Split-Path $Archivo
    $p = [Diagnostics.Process]::Start($inicio)
    try {
        $dicho = $p.StandardOutput.ReadToEndAsync()
        if (-not $p.WaitForExit($Minutos * 60000)) { throw "El instalador no terminó en $Minutos minutos." }
        if ($p.ExitCode -ne 0) { throw "No se actualizó. $(if ($dicho.Wait(10000)) { $dicho.Result.Trim() })" }
    } finally { $p.Dispose() }
}

function Start-SisIcono([string]$Nombre) {
    # En la sesión de quien instala (4 = la que se indica). A los demás les sale al entrar.
    $tareas = New-Object -ComObject Schedule.Service
    $tareas.Connect()
    $tarea = $tareas.GetFolder('\').GetTask($Nombre)
    $sesion = (Get-Process -Id $PID).SessionId
    if ($sesion) { [void]$tarea.RunEx($null, 4, $sesion, $null); return }
    # Al actualizar solo no hay sesión propia: en las que tienen escritorio. En la de quien no administra, Windows no lo deja.
    foreach ($s in @(Get-Process -Name explorer -ErrorAction SilentlyContinue | Select-Object -ExpandProperty SessionId -Unique)) {
        try { [void]$tarea.RunEx($null, 4, $s, $null) } catch { Write-Verbose $_.Exception.Message }
    }
}

function Stop-SisIcono([string]$Programa) {
    # Solo los que son este programa y están como icono; el panel abierto no se cierra.
    foreach ($p in @(Get-CimInstance -ClassName Win32_Process -Filter "Name='$(Split-Path $Programa -Leaf)'" -OperationTimeoutSec 30 -ErrorAction Stop)) {
        if ($p.ExecutablePath -ne $Programa -or $p.CommandLine -notmatch '\sicono\s*$') { continue }
        $proceso = Get-Process -Id $p.ProcessId -ErrorAction SilentlyContinue
        if (-not $proceso) { continue }
        Stop-Process -InputObject $proceso -Force -ErrorAction Stop
        if (-not $proceso.WaitForExit(10000)) { throw 'El icono de Beiton IDS no se cerró.' }
    }
}

function Remove-SisIcono([string]$Nombre) {
    if (Get-ScheduledTask -TaskName $Nombre -TaskPath '\' -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $Nombre -TaskPath '\' -Confirm:$false -ErrorAction Stop }
}

function Set-SisAcceso([string]$Programa) {
    # El acceso del menú Inicio, para todos los usuarios.
    $acceso = (New-Object -ComObject WScript.Shell).CreateShortcut((Get-SisRutaAcceso))
    $acceso.TargetPath = $Programa
    $acceso.WorkingDirectory = Split-Path $Programa
    $acceso.Description = 'Ver y soltar bloqueos, redes seguras y ajustes'
    $acceso.Save()
}

function Remove-SisAcceso { $ruta = Get-SisRutaAcceso; if (Test-Path -LiteralPath $ruta) { Remove-Item -LiteralPath $ruta -Force -ErrorAction Stop } }
