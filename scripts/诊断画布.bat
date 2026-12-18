@echo off
chcp 65001 >nul
cd /d "%~dp0"

set "DIAG_PS1=%~dp0diagnose_canvas.ps1"
if not exist "%DIAG_PS1%" set "DIAG_PS1=%~dp0scripts\diagnose_canvas.ps1"

if not exist "%DIAG_PS1%" (
    echo [Tela Canvas] 未找到 diagnose_canvas.ps1，请确认画布文件已完整安装。
    pause
    exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%DIAG_PS1%" %*
echo.
pause
