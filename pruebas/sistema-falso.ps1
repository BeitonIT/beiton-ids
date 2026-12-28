# Windows de mentira para las pruebas: firewall, servicio y auditoría en memoria. No toca el equipo.
function New-Falso {
    $script:F = @{
        Admin = $true; Compilacion = 20348; Es64 = $true
        Perfiles = @('Domain', 'Private', 'Public' | ForEach-Object { [pscustomobject]@{ Nombre = $_; Activo = $true; PermiteReglasLocales = $true } })
        Reglas = New-Object Collections.ArrayList; SiguienteId = 1
        Servicios = @{}; Programas = @{}; Acceso = $null; Icono = $null; IconoAbierto = $false; Legibles = @(); Auditoria = 1; Kerberos = 1; Controlador = $false; Salida = $null; Relevo = $null; Actualizador = $null; Internet = @{}; Instalado = $null; CarpetasProtegidas = @()
        Propias = @('192.168.1.10', '2001:db8:10:20::5')
        Sesion = [pscustomobject]@{ Tipo = 'Remota'; Direccion = '198.51.100.7' }
        Seguridad = [pscustomobject]@{ EscritorioRemoto = $true; ExigeNLA = $false; Smb1 = $true; AdministradorActivo = $true }
        Falla = @{}; Llamadas = New-Object Collections.ArrayList
    }
}
function Invoke-Falso([string]$Funcion) {
    [void]$script:F.Llamadas.Add($Funcion)
    if ($script:F.Falla[$Funcion]) { throw "falla simulada en $Funcion" }
}
function Add-ReglaFalsa([string]$Nombre, [string]$Grupo, [string]$Accion, [string[]]$Direcciones) {
    [void]$script:F.Reglas.Add([pscustomobject]@{ Id = "id-$($script:F.SiguienteId)"; Nombre = $Nombre; Grupo = $Grupo; Accion = $Accion; Direcciones = $Direcciones })
    $script:F.SiguienteId++
}

function Test-SisAdministrador { $script:F.Admin }
function Get-SisEquipo { [pscustomobject]@{ Compilacion = $script:F.Compilacion; Es64 = $script:F.Es64 } }
function Get-SisPerfilesFirewall { $script:F.Perfiles }
function Get-SisReglas { Invoke-Falso 'Get-SisReglas'; $script:F.Reglas.ToArray() | Where-Object { $_.Nombre -like 'BeitonIDS_*' -or $_.Nombre -like 'IPBan_*' } }
function Remove-SisRegla([string]$Id) {
    Invoke-Falso 'Remove-SisRegla'
    $regla = $script:F.Reglas | Where-Object { $_.Id -eq $Id }
    if (-not $regla) { throw "no existe la regla $Id" }
    $script:F.Reglas.Remove($regla)
}
function Get-SisServicio([string]$Nombre) { $script:F.Servicios[$Nombre] }
function New-SisServicio([string]$Nombre, [string]$Ejecutable, [string]$CarpetaExtraccion) {
    Invoke-Falso 'New-SisServicio'
    $script:F.Servicios[$Nombre] = [pscustomobject]@{ Estado = 'Stopped'; Inicio = 'delayed-auto'; ProcesoId = 0; Cuenta = 'LocalSystem'; MemoriaMB = 0; CpuSegundos = 0 }
}
function Set-SisInicioServicio([string]$Nombre, [string]$Inicio) { Invoke-Falso 'Set-SisInicioServicio'; $script:F.Servicios[$Nombre].Inicio = $Inicio }
function Start-SisServicio([string]$Nombre, [int]$Segundos) {
    Invoke-Falso 'Start-SisServicio'
    if ($script:F.Servicios[$Nombre].Inicio -eq 'disabled') { throw 'el servicio está desactivado' }
    $script:F.Servicios[$Nombre].Estado = 'Running'
    if ($script:Motor) { Start-MotorFalso }
}
function Stop-SisServicio([string]$Nombre, [int]$Segundos) { Invoke-Falso 'Stop-SisServicio'; $script:F.Servicios[$Nombre].Estado = 'Stopped' }
function Remove-SisServicio([string]$Nombre) { Invoke-Falso 'Remove-SisServicio'; $script:F.Servicios.Remove($Nombre) }
function Get-SisDireccionesPropias { $script:F.Propias }
function Get-SisRedesPropias { $script:F.Propias | ForEach-Object { [pscustomobject]@{ Direccion = $_; Prefijo = $(if ($_ -match ':') { 128 } else { 24 }) } } }
function Set-SisPrograma([string]$Nombre, [string]$Version, [string]$Desinstalador) { Invoke-Falso 'Set-SisPrograma'; $script:F.Programas[$Nombre] = $Desinstalador }
function Remove-SisPrograma([string]$Nombre) { Invoke-Falso 'Remove-SisPrograma'; $script:F.Programas.Remove($Nombre) }
function Get-SisSeguridad { $script:F.Seguridad }
function Get-SisMiSesion { $script:F.Sesion }
function Get-SisAuditoria([string]$Guid) { Invoke-Falso 'Get-SisAuditoria'; if ($Guid -like '*9242*') { $script:F.Kerberos } else { $script:F.Auditoria } }
function Set-SisAuditoria([string]$Guid, [int]$Valor) { Invoke-Falso 'Set-SisAuditoria'; if ($Guid -like '*9242*') { $script:F.Kerberos = $Valor } else { $script:F.Auditoria = $Valor } }
function Get-SisEsControlador { $script:F.Controlador }
function Set-SisReglaSalida([string]$Nombre, [string]$Programa) { Invoke-Falso 'Set-SisReglaSalida'; $script:F.Salida = $Programa }
function Test-SisReglaSalida([string]$Nombre) { [bool]$script:F.Salida }
function Remove-SisReglaSalida([string]$Nombre) { Invoke-Falso 'Remove-SisReglaSalida'; $script:F.Salida = $null }
function Set-SisRelevo([string]$Nombre, [string]$Xml) { Invoke-Falso 'Set-SisRelevo'; $script:F.Relevo = $Xml }
function Remove-SisRelevo([string]$Nombre) { Invoke-Falso 'Remove-SisRelevo'; $script:F.Relevo = $null }
function Test-SisActualizador([string]$Nombre) { [bool]$script:F.Actualizador }
function Set-SisActualizador([string]$Nombre, [string]$Xml) { Invoke-Falso 'Set-SisActualizador'; $script:F.Actualizador = $Xml }
function Remove-SisActualizador([string]$Nombre) { Invoke-Falso 'Remove-SisActualizador'; $script:F.Actualizador = $null }
function Save-SisDescarga([string]$Url, [string]$Archivo, [long]$Tope, [int]$Segundos) {
    Invoke-Falso 'Save-SisDescarga'
    $datos = $script:F.Internet[$Url]
    if (-not $datos) { throw "No se pudo bajar de GitHub: no está $Url" }
    if ($datos.Length -gt $Tope) { throw 'No se pudo bajar de GitHub: el archivo es más grande de lo que debe.' }
    [IO.File]::WriteAllBytes($Archivo, $datos)
}
function Invoke-SisInstalador([string]$Archivo, [int]$Minutos) { Invoke-Falso 'Invoke-SisInstalador'; $script:F.Instalado = [IO.File]::ReadAllText($Archivo) }
function Grant-SisLectura([string]$Archivo) { Invoke-Falso 'Grant-SisLectura'; $script:F.Legibles += $Archivo }
function Set-SisIcono([string]$Nombre, [string]$Xml) { Invoke-Falso 'Set-SisIcono'; $script:F.Icono = $Xml }
function Start-SisIcono([string]$Nombre) { Invoke-Falso 'Start-SisIcono'; if (-not $script:F.Icono) { throw 'no existe la tarea' }; $script:F.IconoAbierto = $true }
function Stop-SisIcono([string]$Programa) { Invoke-Falso 'Stop-SisIcono'; $script:F.IconoAbierto = $false }
function Remove-SisIcono([string]$Nombre) { Invoke-Falso 'Remove-SisIcono'; $script:F.Icono = $null }
function Get-SisRutaAcceso { 'acceso' }
function Set-SisAcceso([string]$Programa) { Invoke-Falso 'Set-SisAcceso'; $script:F.Acceso = $Programa }
function Remove-SisAcceso { Invoke-Falso 'Remove-SisAcceso'; $script:F.Acceso = $null }
function Protect-SisCarpeta([string]$Ruta) { Invoke-Falso 'Protect-SisCarpeta'; $script:F.CarpetasProtegidas += $Ruta }
