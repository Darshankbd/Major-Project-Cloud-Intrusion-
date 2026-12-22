$ErrorActionPreference = "Stop"

$rootDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$vbsPath = Join-Path $rootDir "start_hidden.vbs"
$currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

$action = New-ScheduledTaskAction -Execute "wscript.exe" -Argument "//B `"$vbsPath`""
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $currentUser
$principal = New-ScheduledTaskPrincipal -UserId $currentUser -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Seconds 0) `
    -MultipleInstances IgnoreNew `
    -StartWhenAvailable
$settings.Priority = 4

Register-ScheduledTask `
    -TaskName "CloudIDS-AutoStart" `
    -Action $action `
    -Trigger $trigger `
    -Principal $principal `
    -Settings $settings `
    -Description "Keeps Cloud Intrusion Detection System backend (8000) and frontend (3000) running continuously and auto-starts on logon." `
    -Force | Out-Null

Start-ScheduledTask -TaskName "CloudIDS-AutoStart"
Write-Output "Registered and started CloudIDS-AutoStart for $currentUser"
