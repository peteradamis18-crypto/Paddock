# install-supervisor.ps1 (Wave 2 + Wave 5): External 60-second Windows Scheduled Task supervisor for Paddock (irdash.exe + voice sidecar).
# Checks every 1 minute in Peter's interactive session:
#   1. Skips cleanly if dash\deploy.lock (< 15 min) or dash\deck-build.lock (< 5 min) is active.
#   2. Checks that irdash.exe is running AND http://127.0.0.1:8199/health responds HTTP 200 within 3 s.
#   3. If dead or hung (2 consecutive failed probes 3 s apart), restarts cleanly via Scheduled Task "iRacing Rig"
#      (fallback: Start-Process explorer.exe dash\irdash.exe). Never kills a running irdash while iRacingSim64DX11 is active.
#   4. Also checks Live AI Pit Radio sidecar http://127.0.0.1:8198/health (timeout 2 s). If unreachable and
#      voice\paddock_voice.py exists (and deploy.lock is not active), starts tools\python\python.exe voice\paddock_voice.py
#      detached via Win32_Process Create so the <550 ms voice sidecar stays persistent across reboots and crashes.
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
$taskName       = 'PaddockSupervisor'
$rigTask        = 'iRacing Rig'
$root           = Split-Path -Parent $PSScriptRoot
$dashDir        = Join-Path $root 'dash'
$logFile        = Join-Path $dashDir 'supervisor.log'
$healthUrl      = 'http://127.0.0.1:8199/health'
$voiceHealthUrl = 'http://127.0.0.1:8198/health'
$voiceScript    = Join-Path $root 'voice\paddock_voice.py'
$voicePython    = Join-Path $root 'tools\python\python.exe'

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

function Test-HttpHealth([string]$url, [int]$timeoutMs = 3000) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  try {
    $req = [Net.HttpWebRequest]::Create($url)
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

function Test-IrDashHealth([int]$timeoutMs = 3000) {
  return (Test-HttpHealth $healthUrl $timeoutMs)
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

function Get-VoiceSidecarProcs {
  try {
    return @(Get-CimInstance Win32_Process -Filter "Name LIKE 'python%'" -ErrorAction SilentlyContinue |
      Where-Object { $_.CommandLine -and ($_.CommandLine -match 'paddock_voice\.py') })
  } catch {
    return @()
  }
}

function Start-VoiceSidecar {
  if (-not (Test-Path -LiteralPath $voiceScript)) {
    Write-SupLog "cannot start voice sidecar: $voiceScript not found"
    return $false
  }
  $pyExe = if (Test-Path -LiteralPath $voicePython) { $voicePython } else { 'python.exe' }
  $cmdLine = "`"$pyExe`" `"$voiceScript`""
  try {
    $startup = New-CimInstance -ClientOnly -ClassName Win32_ProcessStartup -Property @{ ShowWindow = [uint16]0 }
    $res = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
      CommandLine               = $cmdLine
      CurrentDirectory          = $root
      ProcessStartupInformation = $startup
    }
    if ($res -and $res.ReturnValue -eq 0) {
      Write-SupLog "started voice sidecar detached via Win32_Process Create (PID $($res.ProcessId)): $cmdLine"
      return $true
    }
    $rv = if ($res) { $res.ReturnValue } else { 'null' }
    Write-SupLog "Win32_Process Create for voice sidecar returned $rv ($cmdLine)"
    return $false
  } catch {
    Write-SupLog "Win32_Process Create for voice sidecar failed: $($_.Exception.Message)"
    return $false
  }
}

function Invoke-VoiceSidecarCheck([switch]$ReadOnly, [bool]$SimOn = $false) {
  if (-not (Test-Path -LiteralPath $voiceScript)) {
    if ($ReadOnly) { Write-Host 'SKIP: voice\paddock_voice.py not found' }
    return 0
  }
  if (Test-LockFresh 'dash\deploy.lock' 15) {
    if ($ReadOnly) { Write-Host 'SKIP: voice sidecar check skipped (dash\deploy.lock active)' }
    return 0
  }

  $vh1 = Test-HttpHealth $voiceHealthUrl 2000
  if ($vh1.Ok) {
    if ($ReadOnly) { Write-Host "OK: paddock_voice.py (:8198) /health HTTP $($vh1.Code) in $($vh1.Ms) ms" }
    return 0
  }

  if ($ReadOnly) {
    Write-Host "UNHEALTHY: paddock_voice.py (:8198) unreachable ($($vh1.Error))"
    return 1
  }

  # Re-check deploy.lock before taking action
  if (Test-LockFresh 'dash\deploy.lock' 15) { return 0 }

  # Avoid spawning duplicate instances if a fresh paddock_voice.py is still warming up ONNX/Whisper models (< 45 s)
  $vProcs = Get-VoiceSidecarProcs
  if ($vProcs.Count -gt 0) {
    $young = $false
    foreach ($vp in $vProcs) {
      try {
        if ($vp.CreationDate -and ((Get-Date) - $vp.CreationDate).TotalSeconds -lt 45) { $young = $true }
      } catch { }
    }
    if ($young) {
      Write-SupLog "paddock_voice.py (:8198) still starting up (PID $($vProcs[0].ProcessId)) -> waiting"
      return 0
    }
    # Second probe 2 s later before declaring an older process hung
    Start-Sleep -Seconds 2
    if (Test-LockFresh 'dash\deploy.lock' 15) { return 0 }
    $vh2 = Test-HttpHealth $voiceHealthUrl 2000
    if ($vh2.Ok) { return 0 }

    if ($SimOn) {
      Write-SupLog "paddock_voice.py (PID $($vProcs[0].ProcessId)) failed :8198/health twice ($($vh2.Error)) while iRacingSim64DX11 is running -> NOT killing during active session"
      return 0
    }
    Write-SupLog "paddock_voice.py hung (PID $($vProcs[0].ProcessId), :8198/health failed twice: $($vh2.Error)) -> stopping and restarting"
    foreach ($vp in $vProcs) { try { Stop-Process -Id $vp.ProcessId -Force -ErrorAction SilentlyContinue } catch { } }
    Start-Sleep -Milliseconds 500
  } else {
    Write-SupLog "paddock_voice.py (:8198) unreachable ($($vh1.Error)) and not running -> starting voice sidecar"
  }

  [void](Start-VoiceSidecar)
  return 0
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
  $dashRc = 0

  if ($proc.Count -gt 0 -and $h1.Ok) {
    if ($ReadOnly) { Write-Host "OK: irdash.exe alive (PID $($proc[0].Id)), /health HTTP $($h1.Code) in $($h1.Ms) ms" }
  } else {
    # Second probe 3 s later so a transient GC pause never triggers a restart
    Start-Sleep -Seconds 3
    if (Test-LockFresh 'dash\deploy.lock' 15) { return 0 }
    $proc = @(Get-Process -Name 'irdash' -ErrorAction SilentlyContinue)
    $h2 = Test-IrDashHealth 3000
    if ($proc.Count -gt 0 -and $h2.Ok) {
      if ($ReadOnly) { Write-Host "OK (2nd probe): irdash.exe alive (PID $($proc[0].Id)), /health HTTP $($h2.Code) in $($h2.Ms) ms" }
    } elseif ($ReadOnly) {
      Write-Host "UNHEALTHY: procs=$($proc.Count), simOn=$simOn, probe1=$($h1.Error), probe2=$($h2.Error)"
      $dashRc = 1
    } elseif ($proc.Count -eq 0) {
      Write-SupLog "irdash.exe not running (simOn=$simOn) -> starting Paddock"
      Start-PaddockViaTask
    } elseif ($simOn) {
      Write-SupLog "irdash.exe (PID $($proc[0].Id)) failed /health twice ($($h2.Error)) while iRacingSim64DX11 is running -> NOT killing during active session"
    } else {
      Write-SupLog "irdash.exe hung (PID $($proc[0].Id), /health failed twice: $($h2.Error)) -> stopping and restarting"
      foreach ($p in $proc) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { } }
      Start-Sleep -Milliseconds 600
      Start-PaddockViaTask
    }
  }

  # Also supervise the <550 ms Live AI Pit Radio sidecar (127.0.0.1:8198)
  $voiceRc = Invoke-VoiceSidecarCheck -ReadOnly:$ReadOnly -SimOn:$simOn
  if ($dashRc -ne 0 -or $voiceRc -ne 0) { return 1 }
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

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'External 60-second supervisor for Paddock (irdash.exe :8199 + voice\paddock_voice.py :8198): restarts cleanly if dead or hung, skips during deploys and never kills mid-race.' -Force | Out-Null
Write-SupLog "registered Scheduled Task '$taskName' (every 1 minute as $user)"
"Registered Scheduled Task '$taskName' (1-minute interval, interactive session: $user)."
