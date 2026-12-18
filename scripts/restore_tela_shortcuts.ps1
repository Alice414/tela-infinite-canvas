param(
    [string]$TelaRoot = ""
)

$ErrorActionPreference = "Stop"

function Test-TelaRoot {
    param([string]$Path)
    return $Path -and (Test-Path -LiteralPath $Path) -and
           (Test-Path -LiteralPath (Join-Path $Path "run_tela.py")) -and
           (Test-Path -LiteralPath (Join-Path $Path "studio\static"))
}

if (-not $TelaRoot) {
    if (Test-TelaRoot $PSScriptRoot) { $TelaRoot = $PSScriptRoot }
    elseif ($PSScriptRoot -and (Test-TelaRoot (Split-Path -Parent $PSScriptRoot))) {
        $TelaRoot = Split-Path -Parent $PSScriptRoot
    }
}

if (-not (Test-TelaRoot $TelaRoot)) {
    $candidates = @(
        $env:TELA_ROOT_DIR,
        "C:\TelaStudio\tela",
        "D:\TelaStudio\tela",
        "E:\TelaStudio\tela",
        "F:\TelaStudio\tela",
        "H:\TelaStudio\tela"
    )
    foreach ($drive in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        $candidates += Join-Path $drive.Root "TelaStudio\tela"
        $candidates += Join-Path $drive.Root "Tela\tela-windows-x86_64-cu134-0.5.22-50系"
    }
    $TelaRoot = $candidates | Where-Object { Test-TelaRoot $_ } | Select-Object -First 1
}

if (-not (Test-TelaRoot $TelaRoot)) {
    throw "没有找到 Tela 目录，请使用 -TelaRoot 指定。"
}

$backupRoot = Join-Path $TelaRoot "canvas-backups\shortcuts"
$latest = Get-ChildItem -LiteralPath $backupRoot -Directory -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1

if (-not $latest) {
    Write-Host "没有找到桌面图标备份。" -ForegroundColor Yellow
    exit 0
}

$manifestPath = Join-Path $latest.FullName "shortcuts-manifest.csv"
if (Test-Path -LiteralPath $manifestPath) {
    $rows = Import-Csv -LiteralPath $manifestPath
    foreach ($row in $rows) {
        if ((Test-Path -LiteralPath $row.BackupPath) -and $row.OriginalPath) {
            Copy-Item -LiteralPath $row.BackupPath -Destination $row.OriginalPath -Force
            Write-Host "已恢复：$($row.OriginalPath)" -ForegroundColor Green
        }
    }
} else {
    Get-ChildItem -LiteralPath $latest.FullName -Filter "*.lnk" -File | ForEach-Object {
        $destination = Join-Path ([Environment]::GetFolderPath("Desktop")) $_.Name
        Copy-Item -LiteralPath $_.FullName -Destination $destination -Force
        Write-Host "已恢复：$destination" -ForegroundColor Green
    }
}

Write-Host "恢复完成，备份目录：$($latest.FullName)" -ForegroundColor Cyan
