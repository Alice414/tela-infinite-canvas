param(
    [string]$TelaRoot = ""
)

$ErrorActionPreference = "Stop"

function Test-TelaRoot {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    $Path = [Environment]::ExpandEnvironmentVariables($Path.Trim('"').Trim())
    return (Test-Path -LiteralPath $Path) -and
           (Test-Path -LiteralPath (Join-Path $Path "run_tela.py")) -and
           (Test-Path -LiteralPath (Join-Path $Path "studio\static"))
}

function Find-TelaRoot {
    param([string]$ExplicitPath)

    if (Test-TelaRoot $ExplicitPath) {
        return (Resolve-Path -LiteralPath $ExplicitPath).Path
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    if ($PSScriptRoot) {
        $candidates.Add($PSScriptRoot)
        $parent = Split-Path -Parent $PSScriptRoot
        if ($parent) { $candidates.Add($parent) }
    }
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

    foreach ($candidate in $candidates) {
        if (Test-TelaRoot $candidate) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    throw "没有找到 Tela 目录，请使用 -TelaRoot 指定包含 run_tela.py 的目录。"
}

$Root = Find-TelaRoot $TelaRoot
$VbsPath = Join-Path $Root "启动Tela画布桌面端.vbs"
if (-not (Test-Path -LiteralPath $VbsPath)) {
    throw "缺少启动脚本：$VbsPath"
}

$backupRoot = Join-Path $Root "canvas-backups\shortcuts"
$backupDir = Join-Path $backupRoot (Get-Date -Format "yyyyMMdd-HHmmss")
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null

$shell = New-Object -ComObject WScript.Shell
$desktopDirs = @(
    [Environment]::GetFolderPath("Desktop"),
    [Environment]::GetFolderPath("CommonDesktopDirectory")
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique

$manifest = New-Object System.Collections.Generic.List[object]
$changed = 0
$skipped = 0

foreach ($desktopDir in $desktopDirs) {
    Get-ChildItem -LiteralPath $desktopDir -Filter "*.lnk" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "Tela" } |
        ForEach-Object {
            $shortcutPath = $_.FullName
            $shortcut = $shell.CreateShortcut($shortcutPath)
            $alreadyCanvas = ($shortcut.Arguments -match "启动Tela画布桌面端\.vbs") -or
                             ($shortcut.TargetPath -match "wscript\.exe" -and $shortcut.Arguments -match "launch_tela_canvas\.ps1")

            if ($alreadyCanvas) {
                $skipped++
                Write-Host "已接管，跳过：$($_.Name)" -ForegroundColor DarkGray
                return
            }

            $backupPath = Join-Path $backupDir $_.Name
            Copy-Item -LiteralPath $shortcutPath -Destination $backupPath -Force

            $manifest.Add([PSCustomObject]@{
                OriginalPath = $shortcutPath
                BackupPath = $backupPath
                OriginalTarget = $shortcut.TargetPath
                OriginalArguments = $shortcut.Arguments
                OriginalWorkingDirectory = $shortcut.WorkingDirectory
                OriginalIconLocation = $shortcut.IconLocation
            }) | Out-Null

            $iconLocation = $shortcut.IconLocation
            $shortcut.TargetPath = Join-Path $env:WINDIR "System32\wscript.exe"
            $shortcut.Arguments = "`"$VbsPath`""
            $shortcut.WorkingDirectory = $Root
            if ($iconLocation) { $shortcut.IconLocation = $iconLocation }
            $shortcut.Description = "启动 Tela 无限画布桌面端"
            $shortcut.Save()

            $changed++
            Write-Host "已接管桌面图标：$($_.Name)" -ForegroundColor Green
        }
}

$manifestPath = Join-Path $backupDir "shortcuts-manifest.csv"
$manifest | Export-Csv -LiteralPath $manifestPath -NoTypeInformation -Encoding UTF8

$canvasShortcutPath = Join-Path ([Environment]::GetFolderPath("Desktop")) "Tela无限画布.lnk"
$canvasShortcut = $shell.CreateShortcut($canvasShortcutPath)
$canvasShortcut.TargetPath = Join-Path $env:WINDIR "System32\wscript.exe"
$canvasShortcut.Arguments = "`"$VbsPath`""
$canvasShortcut.WorkingDirectory = $Root
$canvasShortcut.Description = "启动 Tela 无限画布桌面端"
$canvasShortcut.Save()
Write-Host "已创建/更新桌面快捷方式：Tela无限画布.lnk" -ForegroundColor Green

Write-Host ""
Write-Host "接管完成：修改 $changed 个图标，跳过 $skipped 个已接管图标。" -ForegroundColor Cyan
Write-Host "原快捷方式备份目录：$backupDir" -ForegroundColor Cyan
Write-Host "如需恢复，运行 Tela 目录中的“恢复Tela原始图标.bat”。" -ForegroundColor Cyan
