# Beiton IDS

[![Descargar para Windows](docs/descargar.svg)](https://github.com/BeitonIT/beiton-ids/releases/latest/download/Beiton-IDS-Instalar.exe)

Fase beta · 15 MB · un solo archivo, se instala con doble clic. El botón verde «Code» de GitHub baja el código, no el instalador.

> **Fase beta: puede contener errores.** Todavía no se ha comprobado en un servidor real. Pruébalo primero en un equipo que no sea crítico y al que
> puedas entrar de otra forma.

Detector de intrusos para Windows. Vigila los intentos fallidos de entrar y bloquea la dirección en el firewall. Es libre, se maneja desde un panel en
el propio equipo y usa [IPBan](https://github.com/DigitalRuby/IPBan) como motor.

## Qué hace

- Vigila Escritorio remoto, Active Directory, SQL Server, FTP de IIS, FileMaker Server, Exchange, MySQL, PostgreSQL y otros servicios.
- Bloquea después de los intentos que elijas, y más tiempo a quien insiste.
- Nunca bloquea tus redes seguras. Si activas el bloqueo y nadie confirma en 10 minutos, se quita solo.
- Muestra bloqueos, avisos y registro, y da sugerencias para proteger el equipo.
- Avisa cuando hay una actualización y qué mejora. Tú decides si la instalas.
- No abre puertos ni manda datos.

## Cómo se instala

1. [Descarga el instalador](https://github.com/BeitonIT/beiton-ids/releases/latest/download/Beiton-IDS-Instalar.exe) y ábrelo con doble clic. Todavía no va firmado, así que Windows avisa que el editor es desconocido:
   presiona **Más información** y luego **Ejecutar de todas formas**.
2. Escribe las redes desde donde administras el equipo.
3. Empieza en observación, sin bloquear a nadie. Cuando estés listo, activa el bloqueo en Ajustes.

Las instrucciones completas están en [`paquete/LEEME.md`](paquete/LEEME.md).

## Ayuda

[soporte.beiton.mx](https://soporte.beiton.mx)

## Licencia

[GPL v3](LICENSE). IPBan no es parte de este código y lleva su propia licencia (MIT): [`TERCEROS.md`](TERCEROS.md).

Hecho por Beiton IT · [beiton.mx](https://beiton.mx)

## Para programadores

- `paquete/`: lo que se instala. Instrucciones en [`paquete/LEEME.md`](paquete/LEEME.md).
- `docs/ipban-4.1.0.md`: qué hace IPBan por dentro y por qué se configura así.
- `pruebas/`: pruebas con un Windows de mentira.
- `instalador/`: la ventana que instala y la que quita; por dentro corren los scripts de `paquete/`.
- `panel/`: la ventana para ver y soltar bloqueos, redes seguras y ajustes. `Lector.cs` lee; lo que cambia algo lo hace `nucleo.ps1`. `Vigia.cs` e `Icono.cs` son
  el icono junto al reloj.
- `diseno/`: colores y controles que comparten el panel y el instalador (WPF, que ya viene en Windows).
- `armar.ps1`: hace el instalador, un solo `.exe`.

### Pruebas

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File pruebas\correr.ps1
```

Tardan unos 30 segundos, no piden permisos y no tocan el firewall, los servicios ni la auditoría del equipo. Las de las ventanas compilan el instalador y el panel con el Windows
falso dentro y los abren fuera de la pantalla. El motor de las pruebas
es una **imitación** de IPBan: comprueban este paquete, no IPBan ni las llamadas reales a Windows de `sistema.ps1`.

### Armar el instalador

Usa el compilador que ya trae Windows (.NET Framework 4). La versión está en `paquete/nucleo.ps1`. La llave se hace una vez con `llave.ps1`; quien
haga su propia versión necesita la suya y cambiar la dirección de donde se actualiza.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File armar.ps1 -Zip <ruta>\IPBan-Windows-x64_4_1_0.zip -Llave <ruta>\beiton-ids.llave
```

Deja tres archivos en `Despliegue\v<versión>`: `Beiton-IDS-Instalar.exe`, `actualizar.json` y `actualizar.firma`. Los tres se suben a la versión
`v<versión>` de GitHub, marcada como la última. Los equipos instalados avisan en menos de un día,
con las mejoras escritas en `paquete/novedades.json`.
