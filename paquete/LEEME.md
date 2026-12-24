# Beiton IDS: paquete de prueba (etapa 1)

Detecta intentos fallidos de entrar por Escritorio remoto y bloquea la dirección en el firewall de Windows. El motor es
[IPBan](https://github.com/DigitalRuby/IPBan) 4.1.0, sin cambios. Es una prueba para **un solo servidor**.

Todo se corre en PowerShell **como administrador**. Requisitos: Windows Server 2016 o Windows 10 (1607) o posterior, 64 bits,
con el firewall de Windows encendido.

## 1. Antes de instalar

1. Comprueba que puedes entrar al servidor **sin red**: consola de la máquina virtual o acceso físico. Entra una vez por ahí.
2. Pon en esta carpeta `IPBan-Windows-x64_4_1_0.zip`, bajado de la página oficial. El origen, el tamaño y el SHA-256 que debe
   tener están en `ipban.json`; el instalador los comprueba y no baja nada.
3. Escribe en `redes-seguras.txt` la red local del servidor y las direcciones desde donde se administra.

## 2. Instalar (no bloquea a nadie)

```powershell
powershell -ExecutionPolicy Bypass -File .\instalar.ps1 -TengoOtraEntrada
```

Queda en **observación**: registra los intentos fallidos y no bloquea. No se instala si falta tu dirección o la red del
servidor en la lista, si ya hay otro IPBan o si el archivo no es el original. Si algo falla, intenta dejar el servidor como
estaba y dice si algo no se pudo quitar.

Lo que cambia en el servidor:

| Qué | Dónde |
|---|---|
| Carpeta | `C:\Program Files\BeitonIDS`, solo para SYSTEM y administradores |
| Servicio | `BeitonIDS`, como SYSTEM: necesita leer el registro de Seguridad y cambiar el firewall |
| Auditoría de Windows | Se registran los inicios de sesión fallidos. Se anota cómo estaba |
| Reglas del firewall | Solo con el nombre `BeitonIDS_…`, y solo cuando hay bloqueos |

## 3. Revisar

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

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Program Files\BeitonIDS\herramientas\desinstalar.ps1"
```

Quita el servicio, sus reglas y la carpeta, y regresa la auditoría como estaba. No toca las reglas del cliente. Si algo no se
pudo quitar, lo dice y se puede repetir.

## 7. Qué probar en el servidor

Los intentos se hacen desde una conexión que **no** esté en la lista, por ejemplo el celular compartiendo internet. Desde la red
local no sirve: IPBan no cuenta las direcciones privadas.

| # | Prueba | Debe pasar | Resultado |
|---|---|---|---|
| 1 | En observación, 6 intentos fallidos desde fuera | Salen en `logfile.txt` con la dirección correcta; 0 bloqueadas | |
| 2 | `activar.ps1 -Confirmo -MinutosBloqueo 5` y 5 intentos desde fuera | Se bloquea en unos 15 s | |
| 3 | Esperar 5 minutos | Se suelta sola | |
| 4 | 10 intentos fallidos desde una red segura **pública** | Nunca se bloquea | |
| 5 | Lo mismo por IPv6, si el servidor lo tiene | Igual que en IPv4 | |
| 6 | Reiniciar con un bloqueo vigente | El bloqueo sigue | |
| 7 | Quitar los bloqueos desde la consola, con la red desconectada | Queda en 0 y no vuelve al reiniciar | |
| 8 | Conexiones hacia afuera, varias veces: `Get-NetTCPConnection -OwningProcess (Get-CimInstance Win32_Service -Filter "Name='BeitonIDS'").ProcessId` | Solo la consulta a `api.ipban.com` | |
| 9 | Memoria, CPU y tamaño del registro después de un día (`revisar.ps1`) | Se anota | |
| 10 | Desinstalar | `Get-NetFirewallRule -DisplayName BeitonIDS_*` no encuentra nada | |
