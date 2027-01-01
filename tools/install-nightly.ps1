# install-nightly.ps1 — Registers/verifies the 03:00 AM daily Windows Scheduled Task "PaddockNightlyMaintenance"
# PowerShell 5.1 compatible. Non-elevated (runs in Peter's interactive session, matching PaddockSupervisor).
#
# Usage:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tools\install-nightly.ps1
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tools\install-nightly.ps1 -CheckOnly
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tools\install-nightly.ps1 -Uninstall

param(
    [switch]$CheckOnly,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

$TaskName     = 'PaddockNightlyMaintenance'
$RootDir      = Split-Path -Parent $PSScriptRoot
$TargetScript = Join-Path $PSScriptRoot 'nightly-maintenance.ps1'

if (-not (Test-Path -LiteralPath $TargetScript)) {
    Write-Error "Target script not found: $TargetScript"
    exit 1
}

if ($CheckOnly) {
    $t = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if (-not $t) {
        Write-Output "MISSING: Scheduled Task '$TaskName' is NOT registered."
        exit 1
    }
    $info = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction SilentlyContinue
    $act  = $t.Actions | Select-Object -First 1
    $trig = $t.Triggers | Select-Object -First 1
    Write-Output "OK: Scheduled Task '$TaskName'"
    Write-Output "  State      : $($t.State)"
    Write-Output "  NextRun    : $($info.NextRunTime)"
    Write-Output "  LastRun    : $($info.LastRunTime)"
    Write-Output "  LastResult : $($info.LastTaskResult)"
    Write-Output "  Trigger    : Daily at $(if ($trig -and $trig.StartBoundary) { $trig.StartBoundary } else { '03:00' })"
    Write-Output "  Command    : $($act.Execute) $($act.Arguments)"
    if ($t.State -eq 'Disabled') { exit 1 }
    exit 0
}

if ($Uninstall) {
    $t = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($t) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Output "Unregistered Scheduled Task '$TaskName'."
    } else {
        Write-Output "Scheduled Task '$TaskName' was not installed."
    }
    exit 0
}

$user = "$env:USERDOMAIN\$env:USERNAME"
$taskArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$TargetScript`""
$action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $taskArgs -WorkingDirectory $RootDir
$trigger   = New-ScheduledTaskTrigger -Daily -At '03:00'
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings  = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 20)

$desc = '3:00 AM daily Paddock Pit Crew Maintenance & Auto-Update System (disk guard, app update audit/safe upgrades, audio & app.ini hygiene, hardware/HA truth report). Always aborts if iRacingSim64DX11 is running or a race is within 60 min.'

Register-ScheduledTask `
    -TaskName $TaskName `
    -Action $action `
    -Trigger $trigger `
    -Principal $principal `
    -Settings $settings `
    -Description $desc `
    -Force | Out-Null

$t = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
$info = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction SilentlyContinue
Write-Output "Registered Scheduled Task '$TaskName' for $user."
Write-Output "  State   : $($t.State)"
Write-Output "  NextRun : $($info.NextRunTime)"
Write-Output "  Command : powershell.exe $taskArgs"
exit 0
