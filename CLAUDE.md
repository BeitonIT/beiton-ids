# CLAUDE.md: Beiton IDS

Lee `README.md` (qué es y cómo se prueba) y `docs/ipban-4.1.0.md` (cómo se comporta IPBan) antes de cambiar algo.

## Este repo será público

Nace privado y se publica con el sí final del usuario. **Todo el historial** quedará a la vista: nada de contraseñas, llaves, nombres
ni direcciones de clientes o servidores, rutas ni documentos internos, correos personales (los commits usan la dirección `noreply` de GitHub).
En ejemplos, solo direcciones de documentación (`192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`, `2001:db8::/32`).

## Reglas

- Rama desde `main` y PR a `main`. **Los PR los une el usuario.** Cada PR lleva «Lo pedido y lo entregado», «Arreglos de paso» y
  «Sugerencias (no hechas)».
- **No se instala ni se ejecuta IPBan en la computadora de desarrollo**, ni se tocan su firewall o sus servicios. Se prueba con el sistema
  falso; lo real, solo en el servidor de prueba y con el sí del usuario en ese momento.

## Lo que no debe romperse

- **Nadie se queda fuera.** No hay bloqueo sin lista de redes seguras comprobada. Instalar deja siempre en observación.
- Las redes seguras van en `WhitelistRegex`, no en `Whitelist` (abre todos los puertos y falla con los DNS del servidor).
- Solo se tocan reglas con nombre `BeitonIDS_` **y** grupo `IPBan`, y la propia que corta la salida de IPBan a internet.
- Al empezar a bloquear, primero se crea la tarea que lo quita si nadie confirma en 10 minutos. Sin ella no se bloquea.
- Quitar bloqueos y desinstalar no usan la red, siguen aunque un paso falle y **nunca dicen que terminaron si quedó algo**.
- Ninguna espera sin tope.
- **La única conexión a internet es `Save-SisDescarga`**, y solo a las versiones de este repo. Nada bajado se abre sin comprobar antes la firma, el tamaño y el
  SHA-256, y nunca se regresa a una versión anterior.
- **La llave que firma nunca va al repo, a GitHub ni a un mensaje.** Quien la tenga puede instalar lo que quiera en todos los equipos. Si se pierde, los equipos
  instalados ya no aceptan versiones: hay que actualizarlos a mano. No se cambia `$script:LlavePublica` sin el sí del usuario.
- Los nombres `Beiton-IDS-Instalar.exe`, `actualizar.json` y `actualizar.firma`, y la etiqueta `v<versión>`, no cambian: los buscan los equipos ya instalados.
- **Nunca se instala una versión sin que la persona lo pida** (decisión del usuario). Se avisa con sus mejoras y, si no la pone, una vez por semana. Cada versión
  lleva las suyas en `paquete/novedades.json`, en palabras de quien la usa.
- Publicar una versión la ofrece a todos los equipos: solo con el sí del usuario.
- La versión de IPBan es fija, con tamaño y SHA-256 en `paquete/ipban.json`. Al cambiarla, se repite la revisión de `docs/`.

## Código

- PowerShell 5.1, sin módulos de fuera. Los `.ps1` van en UTF-8 **con BOM** (sin él, 5.1 rompe los acentos; hay una prueba).
- `sistema.ps1` es lo único que toca Windows y no decide nada; `nucleo.ps1` decide. Función nueva en `sistema.ps1`: también en
  `pruebas/sistema-falso.ps1`, con los mismos parámetros.
- `panel/`: se abre como administrador y no escucha en ningún puerto. Lee la base y el registro de IPBan sin escribirlos; todo cambio pasa
  por una función de `nucleo.ps1` que revisa lo que recibe. Los nombres de usuario los escribe el atacante: pasan por `Lector.Limpiar`.
- El icono es el panel con el argumento `icono`. Corre con permisos de administrador desde una tarea, sin preguntar, así que **solo lee** (escribe nada más cuándo avisó de una versión): nada de
  acciones en su menú. Con el argumento `soltar` lo corre una tarea como SYSTEM, sin ventana, y solo puede quitar un bloqueo vencido sin confirmar. El panel lo abre el escritorio, para que Windows sí pida el permiso.
- Colores, tamaños y controles van en `diseno/Estilos.xaml`. Ver las capturas con `BEITONIDS_CAPTURAS`.
- `motor\ipban.config` solo se cambia con el servicio detenido (por qué, en `docs/`). El original se guarda en `ipban-fabrica.config` y siempre se parte de él.
- Página Sugerencias: los consejos solo leen, y el buzón abre el correo de la persona. **El panel nunca manda nada solo.**
- Actualizar nunca cambia los bloqueos, los ajustes ni las redes seguras, ni vuelve a encender el aviso de versiones si alguien lo apagó. El servicio solo se reinicia si faltan las reglas propias (`MarcaReglas`).
- Reglas propias (`$script:ReglasPropias`): solo con un registro real o la documentación del fabricante a la vista, ancladas, con `ipaddress_exact` y `MaxFileSize` en 0. Todo
  lo que escribe un atacante puede intentar pasar por la dirección de otro: cada regla lleva pruebas de eso.
- `instalador/Instalador.cs` solo muestra y corre los scripts; no decide nada. El compilador de Windows entiende hasta C# 5.
- **Nunca abrir en la computadora de desarrollo el `.exe` que hace `armar.ps1`:** instala de verdad. Para verlo, `pruebas\correr.ps1`.
- En 5.1 un resultado de un solo elemento no trae `.Count`: envolver en `@()`.
