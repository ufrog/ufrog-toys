@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0hg_stop.ps1"
timeout /t 2 /nobreak >nul
