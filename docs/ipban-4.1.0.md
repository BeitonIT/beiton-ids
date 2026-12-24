# IPBan 4.1.0: lo que se revisó

Revisado el 23-dic-2026 en el [repo oficial](https://github.com/DigitalRuby/IPBan). La 4.1.0 es la última estable; la 4.2.0 es preliminar.
Es **lectura del código**: no se ha instalado ni ejecutado. Lo marcado con (servidor) falta comprobarlo en el servidor de prueba.

**La etiqueta `4.1.0` no es el código del programa publicado.** Apunta al commit `38fd281` (28-abr-2026), pero los archivos de la descarga se
volvieron a subir el 28-sep-2026 y el programa dice venir del commit `55498077364796a84311140ba755679d0ede734a`. Su `ipban.config` es igual
al de ese commit y distinto al de la etiqueta, así que lo de abajo se revisó contra `5549807`. Si vuelven a subir el archivo, el SHA-256
cambia y el instalador lo rechaza.

El programa del zip lleva firma digital válida de Digitalruby, LLC.

## Redes seguras

Hay dos opciones, y este paquete usa la segunda:

- **`Whitelist`** (direcciones y redes). Tiene dos problemas:
  - Crea la regla `GlobalWhitelist`, que **permite todos los puertos** a esas redes (`IPBanWindowsFirewall.cs`,
    `AllowIPAddresses` sin puertos). En Windows un bloqueo le gana a un permiso, así que esa regla no protege de nada y sí abre el
    servidor.
  - **No protege una dirección que también sea un DNS o una dirección del propio servidor:** `IPBanFilter.IsFiltered` pregunta antes
    por la lista de DNS y contesta que no es segura. Es una explicación posible, no confirmada, del
    [reporte 363](https://github.com/DigitalRuby/IPBan/issues/363) (26-sep-2026, abierto): bloqueó una dirección que sí estaba en
    `Whitelist`. Ese archivo es igual en la 4.2.0.
- **`WhitelistRegex`** (expresión regular). No crea reglas ni pasa por esa consulta, y quien hizo el reporte dice que con ella no
  hubo bloqueo. `nucleo.ps1` convierte cada red de `redes-seguras.txt` en una expresión que acepta justo sus direcciones. No cubre
  la escritura especial de las direcciones ISATAP (IPv6 dentro de IPv4), que casi no se usan.

Además, `ProcessInternalIPAddresses=false` hace que IPBan no cuente las direcciones privadas, de IPv4 ni de IPv6 (`fc00::/7`). Es una segunda
protección: el instalador exige de todos modos que las del servidor estén en la lista.

IPBan no trae modo de observación. Aquí se logra con `WhitelistRegex=.`: todo es seguro, se registra y no se bloquea.

## Bloqueo a quien insiste

`BanTime` acepta varios tiempos separados por coma, siempre de menor a mayor; cero es lo más que se puede (9999 días). Cada bloqueo de la misma
dirección usa el siguiente; después del último, empieza de cero, y también si pasa `ExpireTime` (un día) sin fallar.
`ResetFailedLoginCountForUnbannedIPAddresses` dice cuándo: con `true` hay que juntar otra vez los intentos, con `false` basta un fallo. **No hay un
segundo número de intentos.** Con `true`, IPBan también pone en cero la cuenta de la base al bloquear; el panel la toma del registro.

## Servicios

Cada servicio es un grupo de `ipban.config` y puede llevar sus intentos (`FailedLoginThreshold`; 0 = los generales). La cuenta es por dirección,
sumando todos los servicios. No hay opción para apagar un grupo ni para darle otra duración, y lo que se ponga en `ipban.override.config` se
**agrega**, no reemplaza. Por eso se cambia `ipban.config`.

**Nunca con IPBan corriendo:** `UpdateConfiguration` lee los dos archivos por separado y, si solo cambió `ipban.config`, arma la configuración sin
`ipban.override.config`: se pierden las redes seguras y el prefijo hasta que vuelva a leer ese otro archivo. Se detiene, se escribe y se enciende.

No trae FTP, SMTP de Windows, FileMaker ni validación de credenciales de Active Directory (4776), que Cyberarms sí vigilaba.

**Vacía los registros que lee.** De fábrica, `MaxFileSize` es 16 MB: al pasarlos, `LogFileScanner.Update` abre el archivo con `FileMode.Truncate`. Son los
registros del cliente (IIS, Exchange, Apache, SmarterMail, MailEnable). Aquí va en 0, que es nunca.

## Reglas propias

| Servicio | De dónde sale | Qué cuenta |
|---|---|---|
| FTP de IIS | `C:\inetpub\logs\LogFiles\FTPSVC*`, con las columnas de fábrica | `PASS` con 530 y 1326. El usuario viene en otro renglón y no se muestra |
| FileMaker Server | `Event.log` en su carpeta de fábrica | Aviso 661. Un archivo que se abre solo con una cuenta guardada también lo produce |
| Active Directory | Evento 4771 de Seguridad, solo en controladores de dominio | Contraseña equivocada (0x18) |

FTP y FileMaker se escribieron con renglones reales publicados; Active Directory, con la documentación de Microsoft. Ninguna se ha comprobado en un
servidor. Si el registro está en otra carpeta o con otras columnas, no detectan nada.

- **4776 no se usa:** no trae la dirección, solo el nombre que dice tener el equipo. Ese nombre se puede inventar para hacer bloquear a otro.
- **SMTP de Windows, pendiente:** no se halló ningún registro real de un intento fallido de entrada. El único 535 publicado es de correo que **sale**, y ahí
  la dirección es la del proveedor. Viene sin registro de fábrica. Hace falta capturar uno bueno y uno malo.

## Qué detecta en Windows

- **Escritorio remoto** y otros inicios de sesión de Windows: eventos 4625, 4768 y 6273 del registro de Seguridad. Necesita que
  Windows audite los errores; el paquete activa solo «Inicio de sesión» (4625). El instalador oficial activa dos categorías
  completas y no las regresa al quitarlo.
- También SQL Server, MySQL/MariaDB, PostgreSQL, Exchange, OpenSSH, VNC, phpMyAdmin, RD Web, SmarterMail y MailEnable, si están.
- **No detecta** un evento que venga sin dirección. Si Escritorio remoto la anota siempre es lo primero que hay que ver (servidor).
- Los eventos con un nombre en lugar de dirección los busca en el DNS.
- Varios fallos de la misma dirección y usuario en menos de 1 s cuentan como uno.

## Reglas que crea

- `<prefijo>Block_0`, `_1000`, `_2000`…: hasta 1000 direcciones por regla, de entrada, todos los puertos y protocolos, grupo
  `IPBan`. El prefijo de fábrica es `IPBan_`; aquí es `BeitonIDS_`.
- `<prefijo>GlobalWhitelist_0`, `GlobalBlacklist_0` y `EXTRA_…`: solo si se usan esas opciones. Aquí van vacías.
- Al arrancar cambia de nombre las reglas viejas `IPBan_0`, `IPBan_1000`… Por eso no se instala donde ya las hay.
- No arranca si el firewall de Windows está apagado.
- Suelta las direcciones escritas en `motor\unban.txt`, una por renglón, en su siguiente vuelta, y borra el archivo. Así desbloquea el panel.
- `logfile.txt` va en la hora del equipo; las fechas de `ipban.sqlite`, en milisegundos y hora universal.
- Revisa la configuración y los bloqueos cada 15 segundos. Al arrancar vuelve a poner los bloqueos de `ipban.sqlite`.

## Cómo se desinstala

El desinstalador oficial (`uninstall.cmd`) borra el servicio y la carpeta. **No quita las reglas del firewall ni regresa la
auditoría:** los bloqueos se quedan hasta que alguien los borre. `desinstalar.ps1` sí hace las dos cosas.

## Conexiones hacia afuera

| A dónde | Qué manda | De fábrica | En este paquete |
|---|---|---|---|
| `api.ipban.com/IPSubmitBanned` | Dirección bloqueada, **nombre de usuario**, servicio, versión de Windows y hora | Encendida | Apagada |
| `api.ipban.com/myip` | Nada, pero ve la dirección pública del servidor. Solo si el servidor tiene dirección privada; si falla, repite cada 15 s | Encendida | Cortada con la regla de salida. No hay opción: `ExternalIPAddressUrl` está en la configuración, pero el código no la usa. Si falla, IPBan sigue igual |
| `api.ipthreat.net` | Bloqueos | Apagada (pide llave) | Apagada |
| `GetUrlUpdate` / `Start` / `Stop` / `Config` | Lo que se configure. `GetUrlUpdate` ejecuta lo que baja si se puso su SHA-256 | Apagadas | Apagadas |
| `FirewallUriRules` | Baja listas de direcciones | Apagada | Apagada |
| DNS del servidor | Su propio nombre, cada minuto, y los nombres que vengan en los eventos | Encendida | Encendida |

No se actualiza solo.

Además, una regla de salida del firewall bloquea todo lo que intente `DigitalRuby.IPBan.exe`. No lleva el prefijo `BeitonIDS_` porque IPBan administra
las que lo llevan. Las consultas de nombres las hace Windows y siguen funcionando.

## Registro y base

- El registro de fábrica cambia de archivo cada día y guarda 30, **sin tope de tamaño**. El paquete pone 5 MB por archivo y 10
  anteriores (servidor: comprobar que rota).
- `ipban.sqlite` olvida los fallos después de un día y los bloqueos al vencer, pero **no tiene tope**. `revisar.ps1` avisa si pasa de
  50 MB.
- El registro guarda los nombres de usuario que se intentaron. Por eso la carpeta es solo para administradores.
