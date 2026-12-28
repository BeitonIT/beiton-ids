# Beiton IDS: en pruebas

Detecta intentos fallidos de entrar por Escritorio remoto y otros servicios, y bloquea la dirección en el firewall de Windows. El motor es
[IPBan](https://github.com/DigitalRuby/IPBan) 4.1.0, sin cambios. Es una prueba para **un solo servidor**.

Requisitos: Windows 10 (1607), 11 o Server 2016 o posterior, de 64 bits, con el firewall de Windows encendido.

## 1. Antes de instalar

1. Comprueba que puedes entrar al equipo **sin red**: su teclado y pantalla, o la consola de la máquina virtual. Entra una vez por ahí.
2. Ten a la mano las direcciones de internet desde donde se administra (oficina, casa).

## 2. Instalar (no bloquea a nadie)

Doble clic en `Beiton-IDS-Instalar.exe` y acepta el permiso de administrador. El programa todavía no va firmado: Windows avisa que el
editor es desconocido.

La ventana ya trae la red del equipo y la dirección desde la que estás conectado. Agrega las que falten, marca la casilla y presiona
**Instalar**. No descarga nada: IPBan va dentro y se comprueba que sea el original.

Queda en **observación**: registra los intentos fallidos y no bloquea. No se instala si falta tu dirección o la red del equipo en la lista,
si ya hay otro IPBan o si el firewall está apagado. Si algo falla, intenta dejar el equipo como estaba y dice si algo no se pudo quitar.

**Actualizar:** desde la 0.7.0, el equipo busca una vez al día si hay una versión nueva en GitHub. Si la hay, el icono avisa y el panel muestra en Inicio «Hay una
actualización disponible» con sus mejoras. **Tú decides:**

- **Actualizar:** la baja completa, comprueba que la firmó Beiton, cierra el panel y abre el instalador. Los bloqueos, los ajustes y las redes seguras se quedan. Si
  faltan reglas nuevas, el servicio se reinicia en unos segundos.
- **Ahora no:** el aviso vuelve en una semana. Nunca se instala nada sin tu permiso.
- En **Ajustes** se busca en el momento con **Buscar ahora** y se apaga el aviso. Apagado, el equipo no se conecta a GitHub por su cuenta.
- GitHub ve la dirección de internet del equipo, como en cualquier descarga. No se manda nada más.
- Sin internet, o desde la 0.6.0 o anterior: doble clic en el instalador nuevo.

Lo que cambia en el servidor:

| Qué | Dónde |
|---|---|
| Carpeta | `C:\Program Files\BeitonIDS`, solo para SYSTEM y administradores. Los demás solo pueden abrir el panel y el programa que quita, y Windows les pide permiso de administrador |
| Servicio | `BeitonIDS`, como SYSTEM: necesita leer el registro de Seguridad y cambiar el firewall |
| Auditoría de Windows | Se registran los inicios de sesión fallidos y, en un controlador de dominio, las contraseñas equivocadas de Kerberos. Se anota cómo estaba |
| Menú Inicio | «Beiton IDS», el panel |
| Programador de tareas | «Beiton IDS - icono»: muestra el icono al entrar un administrador. Corre con sus permisos, porque el registro no lo puede leer nadie más, y solo lee |
| Programador de tareas, solo 10 minutos | «Beiton IDS - soltar si nadie confirma»: como SYSTEM, quita el bloqueo recién activado si nadie lo confirma |
| Programador de tareas | «Beiton IDS - buscar actualizaciones»: una vez al día, como SYSTEM porque anota en la carpeta protegida. No instala nada. No existe si se apaga en Ajustes |
| Aplicaciones de Windows | «Beiton IDS», para quitarlo |
| Reglas del firewall | «Beiton IDS - sin salida a internet», que no deja conectarse a IPBan. Las demás se llaman `BeitonIDS_…` y solo existen cuando hay bloqueos |

## 3. El panel

Menú Inicio → **Beiton IDS**. Solo se abre en el propio equipo y pide permiso de administrador.

- **Inicio:** si observa, bloquea o está apagado, los intentos de las últimas 24 horas y lo que haya que atender. Aquí se quitan todos los bloqueos.
- **Bloqueos:** dirección, servicio, usuario intentado, desde y hasta cuándo. Marca una o varias y presiona **Desbloquear** (tarda hasta medio minuto).
- **Avisos:** cada bloqueo y desbloqueo, con un contador de los nuevos en el menú. No se mandan por correo ni por internet.
- **Registro:** lo que ha pasado, con buscador. Muestra a lo más los últimos 1000 renglones; el archivo completo es `C:\Program Files\BeitonIDS\motor\logfile.txt`.
- **Redes seguras:** las que nunca se bloquean. No se guarda si falta la red del equipo o la dirección desde la que estás conectado.
- **Servicios:** por dónde se vigila (Escritorio remoto, Active Directory, FTP, FileMaker, SQL Server, VPN, correo…). Cada uno se apaga o se bloquea con otro número de intentos fallidos. Al guardar, el servicio se reinicia en unos segundos; los bloqueos no se sueltan.
- **Ajustes:** observar o bloquear, cuántos intentos y por cuánto tiempo. **Bloquear más tiempo a quien insiste** es un segundo bloqueo, en horas o para siempre, para quien vuelve a fallar al terminar el primero: al juntar otra vez los intentos, o al primer fallo.
- **Sugerencias:** lo que conviene mejorar en el equipo; solo revisa, no cambia nada. Arriba, **Pedir soporte** abre `soporte.beiton.mx` para levantar un ticket. Abajo, un buzón de ideas: abre tu correo con el mensaje y tú lo envías.

**El icono junto al reloj** sale solo cuando entra un administrador y avisa de cada bloqueo, aunque el panel esté cerrado. Windows puede guardarlo en
la flecha «^»; arrástralo a la barra para verlo siempre. Con un clic abre el panel. Si lo cierras, vuelve la próxima vez que entres.

## 4. Activar el bloqueo

Primero revisa que en **Redes seguras** estén todas las direcciones desde donde se administra el equipo. Luego, en **Ajustes**, elige
«Bloquear a quien falle demasiadas veces» y presiona **Guardar**.

**Confirma antes de 10 minutos.** Entra al equipo desde otra ventana, como siempre, y presiona **Sí, puedo entrar**. Si nadie confirma, el bloqueo se quita solo y
vuelve a observar, aunque el panel esté cerrado o el equipo se haya reiniciado.

También se puede sin el panel, en PowerShell como administrador, desde `C:\Program Files\BeitonIDS\herramientas`: `revisar.ps1` dice el estado y
`activar.ps1 -Confirmo` activa el bloqueo y `confirmar.ps1` lo confirma.

## 5. Emergencia: alguien quedó fuera

Entra por la consola. No hace falta red.

- **Quitar todo:** en el panel, Inicio → «Quitar todos los bloqueos». O en `C:\Program Files\BeitonIDS\herramientas`, clic derecho en `QUITAR-BLOQUEOS.cmd` y «Ejecutar como
  administrador». El servicio queda apagado, también después de reiniciar.
- **Volver a observar después:** en el panel, «Volver a observar», o `quitar-bloqueos.ps1 -VolverAObservar`.
- **Soltar una sola dirección:** en el panel, Bloqueos. Sin el panel, con el servicio corriendo, se libera en unos 15 segundos:
  ```powershell
  Set-Content "C:\Program Files\BeitonIDS\motor\unban.txt" "203.0.113.25"
  ```
- **Si los scripts no corren** (una directiva los prohíbe), a mano:
  ```powershell
  sc.exe config BeitonIDS start= disabled
  sc.exe stop BeitonIDS
  netsh advfirewall firewall delete rule name="BeitonIDS_Block_0"
  ```
  Con más de 1000 direcciones hay más reglas: `BeitonIDS_Block_1000`, `BeitonIDS_Block_2000`…

## 6. Quitar todo

Cierra el panel. En las Aplicaciones de Windows, **Beiton IDS** → Desinstalar. Si no abre, en PowerShell como administrador:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Program Files\BeitonIDS\herramientas\desinstalar.ps1"
```

Quita el servicio, sus reglas y la carpeta (el programa que quita se borra al reiniciar), y regresa la auditoría como estaba. No toca las reglas del cliente. Si algo no se
pudo quitar, lo dice y se puede repetir.

## 7. Qué probar en el servidor

Los intentos se hacen desde una conexión que **no** esté en la lista, por ejemplo el celular compartiendo internet. Desde la red
local no sirve: IPBan no cuenta las direcciones privadas.

| # | Prueba | Debe pasar | Resultado |
|---|---|---|---|
| 0 | Instalar con doble clic, revisar Aplicaciones y ver si el antivirus lo detiene | Se instala; aparece «Beiton IDS» | |
| 1 | En observación, 6 intentos fallidos desde fuera | Salen en Registro con la dirección correcta; 0 bloqueadas | |
| 2 | En Ajustes, bloquear 5 minutos, y 5 intentos desde fuera | Se bloquea en unos 15 s y sale en el panel con su servicio y sus fechas | |
| 2b | Desbloquearla desde el panel | Se suelta en menos de medio minuto y desde fuera se puede volver a entrar | |
| 2c | Con el panel cerrado, provocar otro bloqueo | El icono junto al reloj avisa; al darle clic, Windows pide permiso y abre el panel | |
| 2d | Activar el bloqueo y no confirmar | A los 10 minutos vuelve a observar solo y el panel lo dice | |
| 2e | Fallar la contraseña en FTP, FileMaker o Active Directory, si el equipo los tiene | Sale en Registro con su servicio y la dirección correcta | |
| 2f | Con una versión nueva publicada, correr la tarea «Beiton IDS - buscar actualizaciones» | El icono avisa y el panel muestra las mejoras; no se instala nada | |
| 2g | Presionar «Ahora no», y después «Actualizar» desde Ajustes | El aviso se quita; luego se cierra el panel, el instalador actualiza y los bloqueos siguen | |
| 3 | Esperar 5 minutos | Se suelta sola | |
| 3b | Volver a fallar 5 veces con esa dirección | Se bloquea otra vez, ahora por las horas de «quien insiste» | |
| 3c | En Servicios, poner 3 intentos a Escritorio remoto y guardar | El servicio reinicia, los bloqueos siguen y bloquea al tercer intento | |
| 3d | En Sugerencias, «Pedir soporte», «Abrir en mi correo» y el enlace beiton.mx | Se abren el correo y el navegador | |
| 4 | 10 intentos fallidos desde una red segura **pública** | Nunca se bloquea | |
| 5 | Lo mismo por IPv6, si el servidor lo tiene | Igual que en IPv4 | |
| 6 | Reiniciar con un bloqueo vigente | El bloqueo sigue, y el icono sale al entrar | |
| 7 | Quitar los bloqueos desde la consola, con la red desconectada | Queda en 0 y no vuelve al reiniciar | |
| 8 | Conexiones hacia afuera, varias veces: `Get-NetTCPConnection -OwningProcess (Get-CimInstance Win32_Service -Filter "Name='BeitonIDS'").ProcessId` | Ninguna | |
| 9 | Memoria, CPU y tamaño del registro después de un día (`revisar.ps1`) | Se anota | |
| 10 | Desinstalar desde Aplicaciones | `Get-NetFirewallRule -DisplayName BeitonIDS_*` no encuentra nada | |
