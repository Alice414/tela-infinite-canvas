@echo off
chcp 65001 >nul
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0takeover_tela_shortcuts.ps1" %*
echo.
pause
