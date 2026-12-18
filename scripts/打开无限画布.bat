@echo off
chcp 65001 >nul
cd /d "%~dp0"
start "" wscript.exe "%~dp0启动Tela画布桌面端.vbs"
exit /b 0
