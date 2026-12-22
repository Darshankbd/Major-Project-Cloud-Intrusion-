$ErrorActionPreference = "SilentlyContinue"
try { [System.Diagnostics.Process]::GetCurrentProcess().PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal } catch {}

$rootDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$logDir = Join-Path $rootDir "logs"
if (-not (Test-Path $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$watchdogLog = Join-Path $logDir "watchdog.log"

function Write-WatchdogLog {
    param([string]$Message)
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    if ((Test-Path $watchdogLog) -and ((Get-Item $watchdogLog).Length -gt 524288)) {
        Set-Content -Path $watchdogLog -Value "[$ts] Log rotated."
    }
    Add-Content -Path $watchdogLog -Value "[$ts] $Message"
}

function Test-PortListening {
    param([int]$Port)
    foreach ($addr in @("127.0.0.1", "::1")) {
        $ip = [System.Net.IPAddress]::Parse($addr)
        $client = New-Object System.Net.Sockets.TcpClient($ip.AddressFamily)
        try {
            $task = $client.ConnectAsync($ip, $Port)
            $connected = $task.Wait(300)
            if ($connected -and $client.Connected) {
                return $true
            }
        } catch {
        } finally {
            $client.Dispose()
        }
    }
    return $false
}

# Single-instance mutex so duplicate supervisors never run concurrently
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, "Local\CloudIDS_Persistent_Supervisor", [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

$pythonExe = Join-Path $rootDir "venv\Scripts\python.exe"
if (-not (Test-Path $pythonExe)) {
    $pythonExe = (Get-Command python -ErrorAction SilentlyContinue).Source
}

$nodeCmd = Get-Command node -ErrorAction SilentlyContinue
$nodeExe = if ($nodeCmd) { $nodeCmd.Source } else { "C:\Program Files\nodejs\node.exe" }
$viteBin = Join-Path $rootDir "frontend\node_modules\vite\bin\vite.js"
$frontendDir = Join-Path $rootDir "frontend"

$backendProc = $null
$frontendProc = $null

Write-WatchdogLog "Supervisor started (PID $PID)."

try {
    while ($true) {
        # Ensure FastAPI backend (port 8000) stays active
        if (($null -eq $backendProc -or $backendProc.HasExited) -and -not (Test-PortListening -Port 8000)) {
            Write-WatchdogLog "Backend on port 8000 is down. Starting uvicorn..."
            $backendOut = Join-Path $logDir "backend.out.log"
            $backendErr = Join-Path $logDir "backend.err.log"
            if ((Test-Path $backendErr) -and ((Get-Item $backendErr).Length -gt 2097152)) {
                Clear-Content -Path $backendErr
            }
            $backendProc = Start-Process -FilePath $pythonExe `
                -ArgumentList "-u", "-W", "ignore::UserWarning", "-m", "uvicorn", "backend.app.main:app", "--host", "127.0.0.1", "--port", "8000" `
                -WorkingDirectory $rootDir `
                -WindowStyle Hidden `
                -RedirectStandardOutput $backendOut `
                -RedirectStandardError $backendErr `
                -PassThru
            try { $backendProc.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal } catch {}
            Write-WatchdogLog "Started backend (PID $($backendProc.Id))."
            Start-Sleep -Seconds 3
        }

        # Ensure Vite React frontend (port 3000) stays active
        if (($null -eq $frontendProc -or $frontendProc.HasExited) -and -not (Test-PortListening -Port 3000)) {
            Write-WatchdogLog "Frontend on port 3000 is down. Starting Vite..."
            $frontendOut = Join-Path $logDir "frontend.out.log"
            $frontendErr = Join-Path $logDir "frontend.err.log"
            $frontendProc = Start-Process -FilePath $nodeExe `
                -ArgumentList "`"$viteBin`"" `
                -WorkingDirectory $frontendDir `
                -WindowStyle Hidden `
                -RedirectStandardOutput $frontendOut `
                -RedirectStandardError $frontendErr `
                -PassThru
            Write-WatchdogLog "Started frontend (PID $($frontendProc.Id))."
            Start-Sleep -Seconds 2
        }

        Start-Sleep -Seconds 5
    }
} finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
