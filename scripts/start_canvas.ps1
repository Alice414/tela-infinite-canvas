$ErrorActionPreference = 'SilentlyContinue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Python = Join-Path $Root 'python_embeded\python.exe'
$ProxyScript = Join-Path $Root 'canvas_inject_proxy.py'
$LogDir = Join-Path $Root 'outputs\logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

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
$ListeningPorts = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
    Where-Object { $_.LocalPort -ge 17860 -and $_.LocalPort -le 17899 } |
    Select-Object -ExpandProperty LocalPort -Unique

foreach ($Port in $ListeningPorts) {
    if (Test-CanvasEntry -Port $Port) {
        $CanvasPort = $Port
        break
    }
}

if (-not $CanvasPort) {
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

    $env:TELA_CANVAS_PROXY_PORT = "$ProxyPort"
    $OutLog = Join-Path $LogDir "canvas-proxy-run-$ProxyPort.out.log"
    $ErrLog = Join-Path $LogDir "canvas-proxy-run-$ProxyPort.err.log"
    Start-Process -FilePath $Python -ArgumentList $ProxyScript -WorkingDirectory $Root `
        -WindowStyle Hidden -RedirectStandardOutput $OutLog -RedirectStandardError $ErrLog | Out-Null

    for ($i = 0; $i -lt 90; $i++) {
        Start-Sleep -Seconds 1
        if (Test-CanvasEntry -Port $ProxyPort) {
            $CanvasPort = $ProxyPort
            break
        }
    }
}

if ($CanvasPort) {
    Start-Process "http://127.0.0.1:$CanvasPort/?canvas=launcher"
    exit 0
}

Start-Process "http://127.0.0.1:17860/"
exit 1
