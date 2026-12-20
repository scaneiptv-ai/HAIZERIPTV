@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo ============================================================
echo   HAIZER IPTV 2.13 - compilation et installation Apple TV
echo   Lecture fiabilisee / zapping / menus appui long / image
echo ============================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_v213.ps1"
pause
