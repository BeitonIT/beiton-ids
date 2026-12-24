# Beiton IDS

Detector de intrusos para servidores Windows: bloquea en el firewall las direcciones con muchos intentos fallidos de entrar por
Escritorio remoto. Usa [IPBan](https://github.com/DigitalRuby/IPBan) como motor. **En pruebas:** etapa 1, un solo servidor y sin
panel.

- `paquete/`: lo que se instala. Instrucciones en [`paquete/LEEME.md`](paquete/LEEME.md).
- `docs/ipban-4.1.0.md`: qué hace IPBan por dentro y por qué se configura así.
- `pruebas/`: pruebas con un Windows de mentira.
- `instalador/`: la ventana que instala y la que quita; por dentro corren los scripts de `paquete/`.
- `armar.ps1`: hace el instalador, un solo `.exe`.

## Pruebas

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File pruebas\correr.ps1
```

Tardan unos 15 segundos, no piden permisos y no tocan el firewall, los servicios ni la auditoría del equipo. Las de la ventana compilan el instalador con el Windows
falso dentro y lo abren fuera de la pantalla. El motor de las pruebas
es una **imitación** de IPBan: comprueban este paquete, no IPBan ni las llamadas reales a Windows de `sistema.ps1`.

## Armar el instalador

Usa el compilador que ya trae Windows (.NET Framework 4). La versión está en `paquete/nucleo.ps1`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File armar.ps1 -Zip <ruta>\IPBan-Windows-x64_4_1_0.zip
```
