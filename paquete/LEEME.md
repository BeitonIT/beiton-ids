# Beiton IDS: paquete de prueba (etapa 1)

Detecta intentos fallidos de entrar por Escritorio remoto y bloquea la dirección en el firewall de Windows. El motor es
[IPBan](https://github.com/DigitalRuby/IPBan) 4.1.0, sin cambios. Es una prueba para **un solo servidor**.

Requisitos: Windows 10 (1607), 11 o Server 2016 o posterior, de 64 bits, con el firewall de Windows encendido.

## 1. Antes de instalar

1. Comprueba que puedes entrar al equipo **sin red**: su teclado y pantalla, o la consola de la máquina virtual. Entra una vez por ahí.
2. Ten a la mano las direcciones de internet desde donde se administra (oficina, casa).

## 2. Instalar (no bloquea a nadie)

Doble clic en `Beiton-IDS-Instalar-0.1.0.exe` y acepta el permiso de administrador. El programa todavía no va firmado: Windows avisa que el
editor es desconocido.

La ventana ya trae la red del equipo y la dirección desde la que estás conectado. Agrega las que falten, marca la casilla y presiona
**Instalar**. No descarga nada: IPBan va dentro y se comprueba que sea el original.

Queda en **observación**: registra los intentos fallidos y no bloquea. No se instala si falta tu dirección o la red del equipo en la lista,
si ya hay otro IPBan o si el firewall está apagado. Si algo falla, intenta dejar el equipo como estaba y dice si algo no se pudo quitar.

Lo que cambia en el servidor:

| Qué | Dónde |
|---|---|
| Carpeta | `C:\Program Files\BeitonIDS`, solo para SYSTEM y administradores |
| Servicio | `BeitonIDS`, como SYSTEM: necesita leer el registro de Seguridad y cambiar el firewall |
| Auditoría de Windows | Se registran los inicios de sesión fallidos. Se anota cómo estaba |
| Aplicaciones de Windows | «Beiton IDS», para quitarlo |
| Reglas del firewall | Solo con el nombre `BeitonIDS_…`, y solo cuando hay bloqueos |

## 3. Revisar

Lo que sigue se corre en PowerShell **como administrador**.

```powershell
cd "C:\Program Files\BeitonIDS\herramientas"
powershell -ExecutionPolicy Bypass -File .\revisar.ps1
```

Dice el modo, las direcciones bloqueadas, la memoria y lo que haya que atender. El detalle está en `..\motor\logfile.txt`.

## 4. Activar el bloqueo

```powershell
powershell -ExecutionPolicy Bypass -File .\activar.ps1
powershell -ExecutionPolicy Bypass -File .\activar.ps1 -Confirmo
```

La primera muestra la lista de redes seguras y no cambia nada; la segunda activa. De fábrica son 5 intentos y 60 minutos; se
cambia con `-Intentos` y `-MinutosBloqueo`. Si editas `C:\Program Files\BeitonIDS\redes-seguras.txt`, corre `activar.ps1` otra vez.

## 5. Emergencia: alguien quedó fuera

Entra por la consola. No hace falta red.

- **Quitar todo:** en `C:\Program Files\BeitonIDS\herramientas`, clic derecho en `QUITAR-BLOQUEOS.cmd` y «Ejecutar como
  administrador». El servicio queda apagado, también después de reiniciar.
- **Volver a observar después:** `quitar-bloqueos.ps1 -VolverAObservar`.
- **Soltar una sola dirección:** con el servicio corriendo, se libera en unos 15 segundos:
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

En las Aplicaciones de Windows, **Beiton IDS** → Desinstalar. Si no abre, en PowerShell como administrador:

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
| 1 | En observación, 6 intentos fallidos desde fuera | Salen en `logfile.txt` con la dirección correcta; 0 bloqueadas | |
| 2 | `activar.ps1 -Confirmo -MinutosBloqueo 5` y 5 intentos desde fuera | Se bloquea en unos 15 s | |
| 3 | Esperar 5 minutos | Se suelta sola | |
| 4 | 10 intentos fallidos desde una red segura **pública** | Nunca se bloquea | |
| 5 | Lo mismo por IPv6, si el servidor lo tiene | Igual que en IPv4 | |
| 6 | Reiniciar con un bloqueo vigente | El bloqueo sigue | |
| 7 | Quitar los bloqueos desde la consola, con la red desconectada | Queda en 0 y no vuelve al reiniciar | |
| 8 | Conexiones hacia afuera, varias veces: `Get-NetTCPConnection -OwningProcess (Get-CimInstance Win32_Service -Filter "Name='BeitonIDS'").ProcessId` | Solo la consulta a `api.ipban.com` | |
| 9 | Memoria, CPU y tamaño del registro después de un día (`revisar.ps1`) | Se anota | |
| 10 | Desinstalar desde Aplicaciones | `Get-NetFirewallRule -DisplayName BeitonIDS_*` no encuentra nada | |
