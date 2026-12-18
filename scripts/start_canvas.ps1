$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProxyScript = Join-Path $Root 'canvas_inject_proxy.py'
$LogDir = Join-Path $Root 'outputs\logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

function Write-CanvasStatus {
    param([string]$Message)
    $line = "[Tela无限画布] $Message"
    Write-Host $line -ForegroundColor Cyan
    Add-Content -LiteralPath (Join-Path $LogDir 'canvas-launch.log') -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message" -Encoding UTF8
}

function Find-TelaPython {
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

function Test-TelaBackend {
    param([int]$Port)
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/api/status" -UseBasicParsing -TimeoutSec 2
        return ($response.StatusCode -eq 200)
    } catch {
        return $false
    }
}

function Find-TelaBackendPort {
    $candidates = @(17862, 17860)
    foreach ($port in 17861..17899) { $candidates += $port }
    foreach ($port in ($candidates | Select-Object -Unique)) {
        if (Test-TelaBackend -Port $port) { return $port }
    }
    return 17862
}

function Test-CanvasEntry {
    param([int]$Port)
    try {
        $Response = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/" -UseBasicParsing -TimeoutSec 3
        return ($Response.StatusCode -eq 200 -and $Response.Content -match 'tela-canvas\.js')
    } catch {
        return $false
    }
}

function Test-PortListening {
    param([int]$Port)
    return [bool](Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue)
}

$CanvasPort = $null
$ListeningPorts = @(
    Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
        Where-Object { $_.LocalPort -ge 17860 -and $_.LocalPort -le 17899 } |
        Select-Object -ExpandProperty LocalPort -Unique
)

foreach ($Port in $ListeningPorts) {
    if (Test-CanvasEntry -Port $Port) {
        $CanvasPort = $Port
        break
    }
}

if (-not $CanvasPort) {
    $Python = Find-TelaPython
    if (-not $Python) {
        Write-CanvasStatus '未找到 Python 运行环境，无法启动画布代理。'
        if ($Host.Name -eq 'ConsoleHost') { Read-Host '按回车键关闭' }
        exit 1
    }

    if (-not (Test-PortListening -Port 17860)) {
        $ProxyPort = 17860
    } else {
        $ProxyPort = $null
        foreach ($Candidate in 17870..17899) {
            if (-not (Test-PortListening -Port $Candidate)) {
                $ProxyPort = $Candidate
                break
            }
        }
        if (-not $ProxyPort) { $ProxyPort = 17860 }
    }

    $TelaPort = Find-TelaBackendPort
    $env:TELA_CANVAS_PROXY_PORT = "$ProxyPort"
    $env:TELA_INTERNAL_PORT = "$TelaPort"
    $env:TELA_PORT = "$TelaPort"
    $env:PYTHONUNBUFFERED = '1'

    $OutLog = Join-Path $LogDir "canvas-proxy-run-$ProxyPort.out.log"
    $ErrLog = Join-Path $LogDir "canvas-proxy-run-$ProxyPort.err.log"
    Write-CanvasStatus "使用 Python：$Python"
    Write-CanvasStatus "Tela 后端端口：$TelaPort"
    Write-CanvasStatus "正在启动画布代理，端口 $ProxyPort；首次启动 Tela 后端可能需要 1-3 分钟。"
    Start-Process -FilePath $Python -ArgumentList "`"$ProxyScript`"" -WorkingDirectory $Root `
        -WindowStyle Hidden -RedirectStandardOutput $OutLog -RedirectStandardError $ErrLog | Out-Null

    for ($i = 0; $i -lt 180; $i++) {
        Start-Sleep -Seconds 1
        if (Test-CanvasEntry -Port $ProxyPort) {
            $CanvasPort = $ProxyPort
            break
        }
        if ($i -gt 0 -and $i % 15 -eq 0) {
            Write-CanvasStatus "仍在等待 Tela 后端就绪，已等待 $i 秒。"
        }
    }

    if (-not $CanvasPort) {
        Write-CanvasStatus "画布页面尚未完全就绪，仍会尝试打开浏览器；如显示无法连接，请等待 1 分钟后按 Ctrl+F5 刷新。"
        Write-CanvasStatus "错误日志：$ErrLog"
        $CanvasPort = $ProxyPort
    }
}

if ($CanvasPort) {
    $Url = "http://127.0.0.1:$CanvasPort/static/canvas.html"
    Write-CanvasStatus "正在打开画布：$Url"
    Start-Process $Url
    Start-Sleep -Seconds 2
    exit 0
}

Write-CanvasStatus "未能确定画布端口，请运行“诊断画布.bat”并把 outputs\logs 中的日志发给作者。"
if ($Host.Name -eq 'ConsoleHost') {
    Read-Host '按回车键关闭'
}
exit 1
