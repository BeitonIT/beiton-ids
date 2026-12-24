# Beiton IDS

Detector de intrusos para servidores Windows: bloquea en el firewall las direcciones con muchos intentos fallidos de entrar por
Escritorio remoto, SQL Server, FTP de IIS, FileMaker Server, Active Directory y otros servicios. Usa [IPBan](https://github.com/DigitalRuby/IPBan) como motor y trae un panel propio en cada equipo. **En pruebas:**
todavía no se ha comprobado en un servidor real.

- `paquete/`: lo que se instala. Instrucciones en [`paquete/LEEME.md`](paquete/LEEME.md).
- `docs/ipban-4.1.0.md`: qué hace IPBan por dentro y por qué se configura así.
- `pruebas/`: pruebas con un Windows de mentira.
- `instalador/`: la ventana que instala y la que quita; por dentro corren los scripts de `paquete/`.
- `panel/`: la ventana para ver y soltar bloqueos, redes seguras y ajustes. `Lector.cs` lee; lo que cambia algo lo hace `nucleo.ps1`. `Vigia.cs` e `Icono.cs` son
  el icono junto al reloj.
- `diseno/`: colores y controles que comparten el panel y el instalador (WPF, que ya viene en Windows).
- `armar.ps1`: hace el instalador, un solo `.exe`.

## Licencia

[GPL v3](LICENSE). IPBan no es parte de este código y lleva su propia licencia (MIT): [`TERCEROS.md`](TERCEROS.md).

## Pruebas

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File pruebas\correr.ps1
```

Tardan unos 30 segundos, no piden permisos y no tocan el firewall, los servicios ni la auditoría del equipo. Las de las ventanas compilan el instalador y el panel con el Windows
falso dentro y los abren fuera de la pantalla. El motor de las pruebas
es una **imitación** de IPBan: comprueban este paquete, no IPBan ni las llamadas reales a Windows de `sistema.ps1`.

## Armar el instalador

Usa el compilador que ya trae Windows (.NET Framework 4). La versión está en `paquete/nucleo.ps1`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File armar.ps1 -Zip <ruta>\IPBan-Windows-x64_4_1_0.zip
```
