@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo.
echo ============================================================
echo   HAIZER IPTV 2.14 - compilation + installation Apple TV
echo ============================================================
echo.
echo   VOD, appui long, relance du direct, Stalker, bascule playlist
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_v214.ps1"
echo.
pause
