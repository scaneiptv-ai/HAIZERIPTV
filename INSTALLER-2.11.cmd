@echo off
title HAIZER IPTV 2.11 - installation Apple TV
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_v211.ps1"
echo.
echo Fenetre terminee. Regarde le fichier build_v211.log en cas de souci.
pause
