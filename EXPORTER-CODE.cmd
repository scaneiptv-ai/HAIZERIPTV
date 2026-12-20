@echo off
chcp 65001 >nul
title HAIZER IPTV - export du code source
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0exporter-code.ps1"
