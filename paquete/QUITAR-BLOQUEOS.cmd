@echo off
rem Emergencia: clic derecho, "Ejecutar como administrador". No necesita red.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0quitar-bloqueos.ps1"
pause
