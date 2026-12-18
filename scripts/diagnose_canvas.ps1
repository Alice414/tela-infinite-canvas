$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogDir = Join-Path $Root 'outputs\logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

$ReportPath = Join-Path $LogDir 'canvas-diagnose.txt'
$DesktopReport = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Tela画布诊断报告.txt'
$Lines = New-Object System.Collections.Generic.List[string]

function Add-Report {
    param([string]$Text = '')
    $Lines.Add($Text) | Out-Null
    Write-Host $Text
}

function Find-DiagnosePython {
    $candidates = @(
        (Join-Path $Root 'python_embeded\python.exe'),
        (Join-Path $Root 'python\python.exe')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }

    try {
        $workerPython = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
            Where-Object {
                $_.Name -match '^python' -and
                $_.CommandLine -match 'run_tela\.py' -and
                $_.ExecutablePath
            } |
            Select-Object -First 1
        if ($workerPython -and (Test-Path -LiteralPath $workerPython.ExecutablePath)) {
            return $workerPython.ExecutablePath
        }
    } catch {}

    foreach ($commandName in @('python.exe', 'python')) {
        $command = Get-Command $commandName -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command -and $command.Source -and (Test-Path -LiteralPath $command.Source)) {
            return $command.Source
        }
    }

    return $null
}

Add-Report "Tela 无限画布诊断报告"
Add-Report "生成时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Add-Report "Tela 目录：$Root"
Add-Report "PowerShell：$($PSVersionTable.PSVersion)"
$DiagnosePython = Find-DiagnosePython
Add-Report "Python：$(if ($DiagnosePython) { $DiagnosePython } else { '未找到' })"
Add-Report ""

Add-Report "=== 1. 画布相关监听端口 ==="
$Connections = @(
    Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
        Where-Object { $_.LocalPort -ge 17860 -and $_.LocalPort -le 17899 }
)
if ($Connections.Count -eq 0) {
    Add-Report "未发现 17860-17899 范围内的监听端口，画布代理可能没有启动。"
} else {
    foreach ($Conn in $Connections) {
        $Proc = Get-Process -Id $Conn.OwningProcess -ErrorAction SilentlyContinue
        $Cmd = ''
        try {
            $Cmd = (Get-CimInstance Win32_Process -Filter "ProcessId=$($Conn.OwningProcess)" -ErrorAction SilentlyContinue).CommandLine
        } catch {}
        $Role = if ($Cmd -match 'canvas_inject_proxy\.py') { '画布代理' }
                elseif ($Cmd -match 'run_tela\.py') { 'Tela Worker' }
                else { '未知进程' }
        Add-Report ("端口 {0} | PID {1} | {2} | {3}" -f $Conn.LocalPort, $Conn.OwningProcess, $Proc.ProcessName, $Role)
        if ($Cmd) { Add-Report "  命令：$Cmd" }
    }
}
Add-Report ""

Add-Report "=== 2. 画布页面注入检查 ==="
$CanvasPorts = @($Connections | Select-Object -ExpandProperty LocalPort -Unique)
$ReadyPorts = New-Object System.Collections.Generic.List[int]
if ($CanvasPorts.Count -eq 0) {
    Add-Report "没有可检查的画布端口。"
} else {
    foreach ($Port in $CanvasPorts) {
        try {
            $Response = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/" -UseBasicParsing -TimeoutSec 5
            $Csp = $Response.Headers['Content-Security-Policy']
            $CspReport = $Response.Headers['Content-Security-Policy-Report-Only']
            $HasCanvasJs = $Response.Content -match 'tela-canvas\.js'
            $HasFloating = $Response.Content -match 'tc-floating-entry'
            $HasTab = $Response.Content -match 'tab-canvas'
            if ($HasCanvasJs) { $ReadyPorts.Add([int]$Port) | Out-Null }
            Add-Report "端口 $Port：HTTP $($Response.StatusCode)"
            Add-Report "  包含画布脚本：$HasCanvasJs"
            Add-Report "  包含右下角入口：$HasFloating"
            Add-Report "  包含顶部标签：$HasTab"
            if ($Csp) { Add-Report "  CSP：$Csp" }
            if ($CspReport) { Add-Report "  CSP-Report-Only：$CspReport" }
        } catch {
            Add-Report "端口 $Port 请求失败：$($_.Exception.Message)"
        }
    }
}
Add-Report ""

Add-Report "=== 3. Tela 后端状态 ==="
$BackendPorts = @(17862, 17860)
foreach ($port in 17861..17899) { $BackendPorts += $port }
$BackendFound = $false
foreach ($Port in ($BackendPorts | Select-Object -Unique)) {
    try {
        $Status = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/api/status" -TimeoutSec 3
        Add-Report "$Port/api/status 正常，版本：$($Status.version)"
        $BackendFound = $true
    } catch {
        # 只记录默认端口和已监听端口，避免报告被大量失败请求刷屏。
        if ($Port -eq 17862 -or ($CanvasPorts -contains $Port)) {
            Add-Report "$Port/api/status 不可用：$($_.Exception.Message)"
        }
    }
}
if (-not $BackendFound) {
    Add-Report "未发现可响应 /api/status 的 Tela 后端。"
}
Add-Report ""

Add-Report "=== 4. 最近日志 ==="
$LogFiles = @(
    Get-ChildItem -LiteralPath $LogDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match 'canvas-proxy|canvas-launch' } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 6
)
if ($LogFiles.Count -eq 0) {
    Add-Report "未找到画布启动日志。"
}
foreach ($LogFile in $LogFiles) {
    Add-Report "--- $($LogFile.Name)（最后 40 行）---"
    try {
        Get-Content -LiteralPath $LogFile.FullName -Tail 40 -ErrorAction SilentlyContinue | ForEach-Object { Add-Report $_ }
    } catch {
        Add-Report "读取失败：$($_.Exception.Message)"
    }
}

$Lines | Set-Content -LiteralPath $ReportPath -Encoding UTF8
$Lines | Set-Content -LiteralPath $DesktopReport -Encoding UTF8
Add-Report ""
Add-Report "报告已保存：$ReportPath"
Add-Report "桌面副本：$DesktopReport"

$OpenPort = if ($ReadyPorts.Count -gt 0) { $ReadyPorts[0] }
            elseif ($CanvasPorts -contains 17860) { 17860 }
            elseif ($CanvasPorts.Count -gt 0) { $CanvasPorts[0] }
            else { 17860 }
Add-Report "正在打开：http://127.0.0.1:$OpenPort/"
Start-Process "http://127.0.0.1:$OpenPort/"
