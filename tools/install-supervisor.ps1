# install-supervisor.ps1 (Wave 2): External 60-second Windows Scheduled Task supervisor for Paddock (irdash.exe).
# Checks every 1 minute in Peter's interactive session:
#   1. Skips cleanly if dash\deploy.lock (< 15 min) or dash\deck-build.lock (< 5 min) is active.
#   2. Checks that irdash.exe is running AND http://127.0.0.1:8199/health responds HTTP 200 within 3 s.
#   3. If dead or hung (2 consecutive failed probes 3 s apart), restarts cleanly via Scheduled Task "iRacing Rig"
#      (fallback: Start-Process explorer.exe dash\irdash.exe). Never kills a running irdash while iRacingSim64DX11 is active.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\install-supervisor.ps1            # register task
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\install-supervisor.ps1 -CheckOnly # read-only probe
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\install-supervisor.ps1 -Status    # inspect task
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\install-supervisor.ps1 -Uninstall # remove task
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\install-supervisor.ps1 -Tick      # single watchdog pass (task target)
param(
  [switch]$Tick,
  [switch]$CheckOnly,
  [switch]$Status,
  [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'
$taskName = 'PaddockSupervisor'
$rigTask  = 'iRacing Rig'
$root     = Split-Path -Parent $PSScriptRoot
$dashDir  = Join-Path $root 'dash'
$logFile  = Join-Path $dashDir 'supervisor.log'
$healthUrl = 'http://127.0.0.1:8199/health'

function Write-SupLog([string]$msg) {
  try {
    if ((Test-Path -LiteralPath $logFile) -and (Get-Item -LiteralPath $logFile).Length -gt 524288) {
      $bak = $logFile + '.old'
      if (Test-Path -LiteralPath $bak) { Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue }
      Move-Item -LiteralPath $logFile -Destination $bak -Force -ErrorAction SilentlyContinue
    }
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $msg"
    Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8
  } catch { }
}

function Test-LockFresh([string]$relPath, [double]$maxMinutes) {
  $p = Join-Path $root $relPath
  if (-not (Test-Path -LiteralPath $p)) { return $false }
  try { return ((Get-Date) - (Get-Item -LiteralPath $p).LastWriteTime).TotalMinutes -lt $maxMinutes } catch { return $false }
}

function Test-IrDashHealth([int]$timeoutMs = 3000) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  try {
    $req = [Net.HttpWebRequest]::Create($healthUrl)
    $req.Method = 'GET'
    $req.Timeout = $timeoutMs
    $req.ReadWriteTimeout = $timeoutMs
    $req.Proxy = $null
    $resp = $req.GetResponse()
    try {
      $code = [int]$resp.StatusCode
      $sw.Stop()
      return [pscustomobject]@{ Ok = ($code -eq 200); Code = $code; Ms = [int]$sw.ElapsedMilliseconds; Error = '' }
    } finally { $resp.Close() }
  } catch {
    $sw.Stop()
    return [pscustomobject]@{ Ok = $false; Code = 0; Ms = [int]$sw.ElapsedMilliseconds; Error = $_.Exception.Message }
  }
}

function Start-PaddockViaTask {
  $started = $false
  try {
    $t = Get-ScheduledTask -TaskName $rigTask -ErrorAction SilentlyContinue
    if ($t) {
      Start-ScheduledTask -TaskName $rigTask -ErrorAction Stop
      Write-SupLog "restarted via Scheduled Task '$rigTask'"
      $started = $true
    }
  } catch {
    Write-SupLog "Start-ScheduledTask '$rigTask' failed: $($_.Exception.Message)"
  }
  if (-not $started) {
    $exe = Join-Path $dashDir 'irdash.exe'
    if (Test-Path -LiteralPath $exe) {
      Start-Process explorer.exe -ArgumentList "`"$exe`""
      Write-SupLog "restarted via explorer.exe fallback ($exe)"
    } else {
      Write-SupLog "cannot restart: $exe not found"
    }
  }
}

function Invoke-SupervisorPass([switch]$ReadOnly) {
  if (Test-LockFresh 'dash\deploy.lock' 15) {
    if ($ReadOnly) { Write-Host 'SKIP: dash\deploy.lock is active (< 15 min)' }
    return 0
  }
  if (Test-LockFresh 'dash\deck-build.lock' 5) {
    if ($ReadOnly) { Write-Host 'SKIP: dash\deck-build.lock is active (< 5 min)' }
    return 0
  }

  $proc = @(Get-Process -Name 'irdash' -ErrorAction SilentlyContinue)
  $simOn = [bool](Get-Process -Name 'iRacingSim64DX11' -ErrorAction SilentlyContinue)
  $h1 = Test-IrDashHealth 3000

  if ($proc.Count -gt 0 -and $h1.Ok) {
    if ($ReadOnly) { Write-Host "OK: irdash.exe alive (PID $($proc[0].Id)), /health HTTP $($h1.Code) in $($h1.Ms) ms" }
    return 0
  }

  # Second probe 3 s later so a transient GC pause never triggers a restart
  Start-Sleep -Seconds 3
  if (Test-LockFresh 'dash\deploy.lock' 15) { return 0 }
  $proc = @(Get-Process -Name 'irdash' -ErrorAction SilentlyContinue)
  $h2 = Test-IrDashHealth 3000
  if ($proc.Count -gt 0 -and $h2.Ok) {
    if ($ReadOnly) { Write-Host "OK (2nd probe): irdash.exe alive (PID $($proc[0].Id)), /health HTTP $($h2.Code) in $($h2.Ms) ms" }
    return 0
  }

  if ($ReadOnly) {
    Write-Host "UNHEALTHY: procs=$($proc.Count), simOn=$simOn, probe1=$($h1.Error), probe2=$($h2.Error)"
    return 1
  }

  if ($proc.Count -eq 0) {
    Write-SupLog "irdash.exe not running (simOn=$simOn) -> starting Paddock"
    Start-PaddockViaTask
    return 0
  }

  if ($simOn) {
    Write-SupLog "irdash.exe (PID $($proc[0].Id)) failed /health twice ($($h2.Error)) while iRacingSim64DX11 is running -> NOT killing during active session"
    return 0
  }

  Write-SupLog "irdash.exe hung (PID $($proc[0].Id), /health failed twice: $($h2.Error)) -> stopping and restarting"
  foreach ($p in $proc) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { } }
  Start-Sleep -Milliseconds 600
  Start-PaddockViaTask
  return 0
}

if ($Tick) {
  exit (Invoke-SupervisorPass)
}

if ($CheckOnly) {
  exit (Invoke-SupervisorPass -ReadOnly)
}

if ($Status) {
  $t = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
  if (-not $t) { "Task '$taskName' is NOT installed."; exit 1 }
  $info = Get-ScheduledTaskInfo -TaskName $taskName -ErrorAction SilentlyContinue
  "Task '$taskName': State=$($t.State), LastRun=$($info.LastRunTime), LastResult=$($info.LastTaskResult), NextRun=$($info.NextRunTime)"
  exit 0
}

if ($Uninstall) {
  $t = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
  if ($t) {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
    "Unregistered Scheduled Task '$taskName'."
  } else {
    "Scheduled Task '$taskName' was not installed."
  }
  exit 0
}

# Default: install / update PaddockSupervisor scheduled task (every 1 minute in Peter's interactive session)
$scriptPath = $MyInvocation.MyCommand.Path
$user = "$env:USERDOMAIN\$env:USERNAME"
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$scriptPath`" -Tick" -WorkingDirectory $root
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1) -RepetitionDuration ([TimeSpan]::FromDays(3650))
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 1)

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'External 60-second supervisor for Paddock (irdash.exe): restarts via iRacing Rig if dead or hung, skips during deploys and never kills mid-race.' -Force | Out-Null
Write-SupLog "registered Scheduled Task '$taskName' (every 1 minute as $user)"
"Registered Scheduled Task '$taskName' (1-minute interval, interactive session: $user)."
