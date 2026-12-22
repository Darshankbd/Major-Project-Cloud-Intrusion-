$ErrorActionPreference = "SilentlyContinue"

# Stop scheduled task if running
schtasks.exe /End /TN "CloudIDS-AutoStart" | Out-Null

# Stop watchdog PowerShell processes running keep_services_alive.ps1
Get-CimInstance Win32_Process -Filter "Name LIKE 'powershell%'" |
    Where-Object { $_.CommandLine -like "*keep_services_alive.ps1*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# Stop any backend uvicorn or frontend vite processes
Get-CimInstance Win32_Process -Filter "Name LIKE 'python%'" |
    Where-Object { $_.CommandLine -like "*backend.app.main:app*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

Get-CimInstance Win32_Process -Filter "Name LIKE 'node%'" |
    Where-Object { $_.CommandLine -like "*vite*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# Stop backend (port 8000) and frontend (port 3000) listeners
foreach ($port in @(8000, 3000)) {
    Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty OwningProcess -Unique |
        ForEach-Object { Stop-Process -Id $_ -Force }
}

Write-Host "Stopped Cloud Intrusion Detection System persistent services."
