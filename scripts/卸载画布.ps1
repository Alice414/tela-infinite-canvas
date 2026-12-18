param(
    [string]$TelaRoot = ""
)

$ErrorActionPreference = "SilentlyContinue"

function Test-TelaRoot {
    param([string]$Path)
    return $Path -and (Test-Path -LiteralPath $Path) -and
           (Test-Path -LiteralPath (Join-Path $Path "run_tela.py")) -and
           (Test-Path -LiteralPath (Join-Path $Path "studio\static"))
}

if (-not (Test-TelaRoot $TelaRoot)) {
    $candidates = @(
        $env:TELA_ROOT_DIR,
        "C:\TelaStudio\tela",
        "D:\TelaStudio\tela",
        "E:\TelaStudio\tela",
        "F:\TelaStudio\tela"
    )
    foreach ($drive in (Get-PSDrive -PSProvider FileSystem)) {
        $candidates += (Join-Path $drive.Root "TelaStudio\tela")
    }
    $TelaRoot = $candidates | Where-Object { Test-TelaRoot $_ } | Select-Object -First 1
}

if (-not (Test-TelaRoot $TelaRoot)) {
    Write-Host "未找到 Tela 目录，请手动传入：-TelaRoot `"C:\path\to\tela`"" -ForegroundColor Yellow
    exit 1
}

$TelaRoot = (Resolve-Path -LiteralPath $TelaRoot).Path
Write-Host "将从 $TelaRoot 移除无限画布文件。" -ForegroundColor Cyan

Get-CimInstance Win32_Process |
    Where-Object {
        $_.Name -match "^python" -and
        $_.CommandLine -match "canvas_inject_proxy\.py" -and
        $_.CommandLine -like "*$TelaRoot*"
    } |
    ForEach-Object {
        Write-Host "停止画布代理进程 $($_.ProcessId)"
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
    }

$restoreScript = Join-Path $TelaRoot "restore_tela_shortcuts.ps1"
if (Test-Path -LiteralPath $restoreScript) {
    Write-Host "恢复原始 Tela 桌面图标..." -ForegroundColor Cyan
    & $restoreScript -TelaRoot $TelaRoot
}

$files = @(
    "studio\static\tela-canvas.js",
    "studio\static\tela-canvas.css",
    "studio\static\canvas.html",
    "canvas_inject_proxy.py",
    "start_canvas.ps1",
    "launch_tela_canvas.ps1",
    "启动Tela画布桌面端.vbs",
    "takeover_tela_shortcuts.ps1",
    "restore_tela_shortcuts.ps1",
    "打开无限画布.bat",
    "diagnose_canvas.ps1",
    "诊断画布.bat",
    "安装浏览器入口.bat",
    "接管Tela桌面图标.bat",
    "恢复Tela原始图标.bat",
    "canvas-browser-extension\content.js",
    "canvas-browser-extension\manifest.json"
)

foreach ($relative in $files) {
    $path = Join-Path $TelaRoot $relative
    if (Test-Path -LiteralPath $path) {
        Remove-Item -LiteralPath $path -Force
        Write-Host "已删除 $relative"
    }
}

$desktopShortcut = Join-Path ([Environment]::GetFolderPath("Desktop")) "Tela无限画布.lnk"
if (Test-Path -LiteralPath $desktopShortcut) {
    Remove-Item -LiteralPath $desktopShortcut -Force
    Write-Host "已删除桌面快捷方式"
}

Write-Host "卸载完成。用户素材、任务记录和 Tela 本体未删除。" -ForegroundColor Green
