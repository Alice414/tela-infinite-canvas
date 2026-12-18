param(
    [string]$TelaRoot = "",
    [switch]$NoStart,
    [switch]$NoDesktopShortcut,
    [switch]$NoTakeover
)

$ErrorActionPreference = "Stop"
$CanvasVersion = "20261217q"
$PackageRoot = Split-Path -Parent $PSScriptRoot

function Write-Step {
    param([string]$Message)
    Write-Host "[Tela 无限画布] $Message" -ForegroundColor Cyan
}

function Test-TelaRoot {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    $Path = [Environment]::ExpandEnvironmentVariables($Path.Trim('"').Trim())
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    return (Test-Path -LiteralPath (Join-Path $Path "run_tela.py")) -and
           (Test-Path -LiteralPath (Join-Path $Path "studio\static"))
}

function Find-TelaRoot {
    param([string]$ExplicitPath)

    if (Test-TelaRoot $ExplicitPath) {
        return (Resolve-Path -LiteralPath $ExplicitPath).Path
    }

    $candidates = New-Object System.Collections.Generic.List[string]

    if ($env:TELA_ROOT_DIR) { $candidates.Add($env:TELA_ROOT_DIR) }

    foreach ($drive in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        $root = $drive.Root
        $candidates.Add((Join-Path $root "TelaStudio\tela"))
        $candidates.Add((Join-Path $root "Program Files\TelaStudio\tela"))
        $candidates.Add((Join-Path $root "Program Files (x86)\TelaStudio\tela"))
    }

    $desktop = [Environment]::GetFolderPath("Desktop")
    if (Test-Path $desktop) {
        $shell = New-Object -ComObject WScript.Shell
        Get-ChildItem -LiteralPath $desktop -Filter "*.lnk" -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match "Tela" } |
            ForEach-Object {
                try {
                    $shortcut = $shell.CreateShortcut($_.FullName)
                    if ($shortcut.WorkingDirectory) { $candidates.Add($shortcut.WorkingDirectory) }
                    if ($shortcut.TargetPath) {
                        $targetDir = Split-Path -Parent $shortcut.TargetPath
                        $candidates.Add($targetDir)
                        $candidates.Add((Join-Path $targetDir "tela"))
                    }
                } catch {}
            }
    }

    $uninstallKeys = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    foreach ($key in $uninstallKeys) {
        Get-ItemProperty $key -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -match "Tela" -and $_.InstallLocation } |
            ForEach-Object { $candidates.Add($_.InstallLocation) }
    }

    foreach ($candidate in $candidates) {
        if (Test-TelaRoot $candidate) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    Write-Host ""
    Write-Host "没有自动找到 Tela Studio 目录。" -ForegroundColor Yellow
    Write-Host "请输入包含 run_tela.py 和 studio 文件夹的 Tela 目录，例如：D:\TelaStudio\tela" -ForegroundColor Yellow
    $manual = Read-Host "Tela 目录"
    if (Test-TelaRoot $manual) {
        return (Resolve-Path -LiteralPath $manual).Path
    }

    throw "指定的 Tela 目录无效：$manual"
}

Write-Step "开始安装，版本 $CanvasVersion"
$Root = Find-TelaRoot -ExplicitPath $TelaRoot
Write-Step "Tela 目录：$Root"

Write-Step "停止旧画布代理，避免更新后仍运行旧代码"
Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object {
        $_.Name -match '^python' -and
        $_.CommandLine -match 'canvas_inject_proxy\.py'
    } |
    ForEach-Object {
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
    }
Start-Sleep -Seconds 1

$StaticDir = Join-Path $Root "studio\static"
$ExtensionDir = Join-Path $Root "canvas-browser-extension"
New-Item -ItemType Directory -Force -Path $StaticDir, $ExtensionDir | Out-Null

$files = @(
    @{ Source = "canvas\tela-canvas.js"; Destination = "studio\static\tela-canvas.js" },
    @{ Source = "canvas\tela-canvas.css"; Destination = "studio\static\tela-canvas.css" },
    @{ Source = "canvas\canvas.html"; Destination = "studio\static\canvas.html" },
    @{ Source = "canvas\canvas_inject_proxy.py"; Destination = "canvas_inject_proxy.py" },
    @{ Source = "scripts\start_canvas.ps1"; Destination = "start_canvas.ps1" },
    @{ Source = "scripts\launch_tela_canvas.ps1"; Destination = "launch_tela_canvas.ps1" },
    @{ Source = "启动Tela画布桌面端.vbs"; Destination = "启动Tela画布桌面端.vbs" },
    @{ Source = "scripts\takeover_tela_shortcuts.ps1"; Destination = "takeover_tela_shortcuts.ps1" },
    @{ Source = "scripts\restore_tela_shortcuts.ps1"; Destination = "restore_tela_shortcuts.ps1" },
    @{ Source = "scripts\打开无限画布.bat"; Destination = "打开无限画布.bat" },
    @{ Source = "scripts\diagnose_canvas.ps1"; Destination = "diagnose_canvas.ps1" },
    @{ Source = "诊断画布.bat"; Destination = "诊断画布.bat" },
    @{ Source = "scripts\安装浏览器入口.bat"; Destination = "安装浏览器入口.bat" },
    @{ Source = "scripts\接管Tela桌面图标.bat"; Destination = "接管Tela桌面图标.bat" },
    @{ Source = "scripts\恢复Tela原始图标.bat"; Destination = "恢复Tela原始图标.bat" },
    @{ Source = "canvas-browser-extension\content.js"; Destination = "canvas-browser-extension\content.js" },
    @{ Source = "canvas-browser-extension\manifest.json"; Destination = "canvas-browser-extension\manifest.json" }
)

foreach ($item in $files) {
    $source = Join-Path $PackageRoot $item.Source
    $destination = Join-Path $Root $item.Destination
    if (-not (Test-Path -LiteralPath $source)) {
        throw "缺少安装文件：$source"
    }
    Copy-Item -LiteralPath $source -Destination $destination -Force
    Write-Step "已复制 $($item.Destination)"
}

$VbsPath = Join-Path $Root "启动Tela画布桌面端.vbs"
if (-not $NoDesktopShortcut) {
    $desktopPath = [Environment]::GetFolderPath("Desktop")
    $shortcutPath = Join-Path $desktopPath "Tela无限画布.lnk"
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = Join-Path $env:WINDIR "System32\wscript.exe"
    $shortcut.Arguments = "`"$VbsPath`""
    $shortcut.WorkingDirectory = $Root
    $shortcut.Description = "启动 Tela 无限画布 $CanvasVersion"
    $shortcut.Save()
    Write-Step "桌面快捷方式：$shortcutPath"
}

if (-not $NoTakeover) {
    Write-Step "接管桌面 Tela 图标，原快捷方式会自动备份"
    & (Join-Path $Root "takeover_tela_shortcuts.ps1") -TelaRoot $Root
}

Write-Step "安装完成。"
if (-not $NoStart) {
    Write-Step "正在启动画布桌面端..."
    Start-Process -FilePath (Join-Path $env:WINDIR "System32\wscript.exe") -ArgumentList "`"$VbsPath`"" -WorkingDirectory $Root
}

Write-Host ""
Write-Host "以后双击原来的 Tela Studio 图标即可进入画布；如果浏览器没有自动打开，请双击桌面的「Tela无限画布」。" -ForegroundColor Green
Write-Host "如需恢复原 Tela 图标，运行 Tela 目录中的「恢复Tela原始图标.bat」。" -ForegroundColor Green
Write-Host "卸载可运行安装包中的「卸载画布.bat」。" -ForegroundColor Green
