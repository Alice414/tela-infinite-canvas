$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProxyScript = Join-Path $Root 'canvas_inject_proxy.py'
$ExtensionDir = Join-Path $Root 'canvas-browser-extension'
$EdgeProfile = Join-Path $Root 'edge-profile'
$LogDir = Join-Path $Root 'outputs\logs'
$LaunchLog = Join-Path $LogDir 'canvas-desktop-launch.log'
$DefaultTelaPort = 17862
$CanvasPort = 17860
$StartedAt = Get-Date

New-Item -ItemType Directory -Force -Path $LogDir, $EdgeProfile | Out-Null

function Write-LaunchLog {
    param([string]$Message)
    $elapsed = [int]((Get-Date) - $StartedAt).TotalSeconds
    $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] +${elapsed}s $Message"
    Add-Content -LiteralPath $LaunchLog -Value $line -Encoding UTF8
    Write-Host $line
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
    $candidates = @($DefaultTelaPort, 17860)
    foreach ($port in 17861..17899) { $candidates += $port }
    foreach ($port in ($candidates | Select-Object -Unique)) {
        if (Test-TelaBackend -Port $port) { return $port }
    }
    return $DefaultTelaPort
}

function Test-CanvasReady {
    param([int]$Port)
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/" -UseBasicParsing -TimeoutSec 3
        return ($response.StatusCode -eq 200 -and $response.Content -match 'tela-canvas\.js')
    } catch {
        return $false
    }
}

function Find-CanvasPort {
    $ports = @(
        Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
            Where-Object { $_.LocalPort -ge 17860 -and $_.LocalPort -le 17899 } |
            Select-Object -ExpandProperty LocalPort -Unique
    )
    foreach ($port in $ports) {
        if (Test-CanvasReady -Port $port) { return $port }
    }
    return $null
}

function Start-CanvasProxy {
    $existing = Find-CanvasPort
    if ($existing) { return $existing }

    $Python = Find-TelaPython
    if (-not $Python) {
        Write-LaunchLog '未找到 Python：请确认 Tela 已安装 Python 运行环境，或重新运行完整画布安装包。'
        try {
            Add-Type -AssemblyName System.Windows.Forms
            [System.Windows.Forms.MessageBox]::Show(
                '未找到 Python 运行环境，画布代理无法启动。请重新安装 Tela 或运行完整画布安装包。',
                'Tela 无限画布启动失败'
            ) | Out-Null
        } catch {}
        exit 1
    }

    $telaPort = Find-TelaBackendPort
    Write-LaunchLog "使用 Python：$Python"
    Write-LaunchLog "Tela 后端端口：$telaPort"

    $port = 17860
    if (Get-NetTCPConnection -State Listen -LocalPort 17860 -ErrorAction SilentlyContinue) {
        foreach ($candidate in 17870..17899) {
            if (-not (Get-NetTCPConnection -State Listen -LocalPort $candidate -ErrorAction SilentlyContinue)) {
                $port = $candidate
                break
            }
        }
    }

    $env:TELA_CANVAS_PROXY_PORT = "$port"
    $env:TELA_INTERNAL_PORT = "$telaPort"
    $env:TELA_PORT = "$telaPort"
    $env:PYTHONUNBUFFERED = '1'

    $outLog = Join-Path $LogDir "canvas-proxy-run-$port.out.log"
    $errLog = Join-Path $LogDir "canvas-proxy-run-$port.err.log"
    Write-LaunchLog "starting canvas proxy on port $port"
    Start-Process -FilePath $Python -ArgumentList "`"$ProxyScript`"" -WorkingDirectory $Root `
        -WindowStyle Hidden -RedirectStandardOutput $outLog -RedirectStandardError $errLog | Out-Null

    for ($i = 0; $i -lt 180; $i++) {
        Start-Sleep -Seconds 1
        if (Test-CanvasReady -Port $port) {
            Write-LaunchLog "canvas proxy ready on port $port"
            return $port
        }
        if ($i -gt 0 -and $i % 15 -eq 0) {
            Write-LaunchLog "waiting for Tela backend and canvas proxy, ${i}s"
        }
    }

    Write-LaunchLog "canvas proxy did not become ready within 180s; opening browser anyway"
    Write-LaunchLog "error log: $errLog"
    return $port
}

$CanvasPort = Start-CanvasProxy
$Url = "http://127.0.0.1:$CanvasPort/"
Write-LaunchLog "opening Tela canvas desktop window: $Url"

$edgeCandidates = @(
    (Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Microsoft\Edge\Application\msedge.exe'),
    (Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft\Edge\Application\msedge.exe')
)
$Edge = $edgeCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $Edge) {
    Start-Process $Url
    exit 0
}

$edgeArguments = @(
    "--user-data-dir=$EdgeProfile",
    "--app=$Url",
    '--window-size=1600,1000'
)
if (Test-Path -LiteralPath (Join-Path $ExtensionDir 'manifest.json')) {
    $edgeArguments += "--load-extension=$ExtensionDir"
    $edgeArguments += "--disable-extensions-except=$ExtensionDir"
}

Start-Process -FilePath $Edge -ArgumentList $edgeArguments
Write-LaunchLog 'browser launch requested'
