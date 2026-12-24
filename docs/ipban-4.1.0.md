# IPBan 4.1.0: lo que se revisó

Revisado el 23-dic-2026 en el [repo oficial](https://github.com/DigitalRuby/IPBan), en la etiqueta `4.1.0` (commit `38fd281`,
16-jun-2026), la última estable. La 4.2.0 es preliminar. Es **lectura del código**: no se instaló ni se ejecutó. Lo marcado con
(servidor) falta comprobarlo en el servidor de prueba.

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

Además, `ProcessInternalIPAddresses=false` hace que IPBan no cuente las direcciones privadas. Ojo: de las IPv6 privadas solo
reconoce `fc00::/8`, no `fd00::/8`, que es la que se usa. Por eso el instalador exige que las del servidor estén en la lista.

IPBan no trae modo de observación. Aquí se logra con `WhitelistRegex=.`: todo es seguro, se registra y no se bloquea.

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
- Revisa la configuración y los bloqueos cada 15 segundos. Al arrancar vuelve a poner los bloqueos de `ipban.sqlite`.

## Cómo se desinstala

El desinstalador oficial (`uninstall.cmd`) borra el servicio y la carpeta. **No quita las reglas del firewall ni regresa la
auditoría:** los bloqueos se quedan hasta que alguien los borre. `desinstalar.ps1` sí hace las dos cosas.

## Conexiones hacia afuera

| A dónde | Qué manda | De fábrica | En este paquete |
|---|---|---|---|
| `api.ipban.com/IPSubmitBanned` | Dirección bloqueada, **nombre de usuario**, servicio, versión de Windows y hora | Encendida | Apagada |
| `api.ipban.com/myip` | Nada, pero ve la dirección pública del servidor. Solo si el servidor tiene dirección privada; si falla, repite cada 15 s | Encendida | **No hay opción para apagarla** |
| `api.ipthreat.net` | Bloqueos | Apagada (pide llave) | Apagada |
| `GetUrlUpdate` / `Start` / `Stop` / `Config` | Lo que se configure. `GetUrlUpdate` **ejecuta** lo que baja | Apagadas | Apagadas |
| `FirewallUriRules` | Baja listas de direcciones | Apagada | Apagada |
| DNS del servidor | Su propio nombre, cada minuto, y los nombres que vengan en los eventos | Encendida | Encendida |

No se actualiza solo.

## Registro y base

- El registro de fábrica cambia de archivo cada día y guarda 30, **sin tope de tamaño**. El paquete pone 5 MB por archivo y 10
  anteriores (servidor: comprobar que rota).
- `ipban.sqlite` olvida los fallos después de un día y los bloqueos al vencer, pero **no tiene tope**. `revisar.ps1` avisa si pasa de
  50 MB.
- El registro guarda los nombres de usuario que se intentaron. Por eso la carpeta es solo para administradores.
