# rig-verify.ps1 (Wave 2): 3-Gate Automated Live Rig Verification Harness for Paddock.
#   -Mode Contract : Pure offline contract suites (safe while Peter races):
#                    simvision-test, deck-deploy-parity-test, review-test, phase5-test, design-lint-test, shorts-test.
#   -Mode Smoke    : Live read-only rig diagnostics + safe audio slider step-and-restore (audio step skipped if sim active):
#                    USB VID/PID matrix (dash\rig-devices.json), SendMessageTimeout hung-window check,
#                    HTTP endpoints (/health, /api/audit, /api/room, /api/voice, :4884 Sensit, :8888 SimHub),
#                    non-destructive audio slider step-and-restore, Stream Deck pipe/heartbeat check.
#   -Mode FullSim  : Controlled offline AI Weekend end-to-end button proof (REQUIRES Assert-RigFree -NeedAway):
#                    DRIVE, PIT, PAUSE, EXIT CAR, SKIP, RESTART, QUIT TO MENU.
#   -Mode All      : Runs Contract -> Smoke -> FullSim sequentially.
#
# Writes structured JSON report to tests\last\rig-verify-latest.json (unless -NoWrite).
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\rig-verify.ps1 -Mode Contract
param(
  [ValidateSet('Contract', 'Smoke', 'FullSim', 'All')]
  [string]$Mode = 'Contract',
  [switch]$SkipAudio,
  [switch]$NoWrite
)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$reportPath = Join-Path $root 'tests\last\rig-verify-latest.json'
$results = New-Object Collections.Generic.List[object]
$pass = 0; $fail = 0; $skip = 0

function Record([string]$gate, [string]$name, [bool]$ok, [string]$detail = '', [int]$ms = 0, [bool]$skipped = $false) {
  if ($skipped) {
    $script:skip++
    Write-Output "  skip  [$gate] $name$(if ($detail) { ' -> ' + $detail })"
  } elseif ($ok) {
    $script:pass++
    Write-Output "  ok    [$gate] $name (${ms} ms)$(if ($detail) { ' - ' + $detail })"
  } else {
    $script:fail++
    Write-Output "  FAIL  [$gate] $name (${ms} ms)$(if ($detail) { ' -> ' + $detail })"
  }
  $script:results.Add([ordered]@{
    gate    = $gate
    name    = $name
    ok      = $ok
    skipped = $skipped
    ms      = $ms
    detail  = $detail
  })
}

function Invoke-HttpProbe([string]$url, [hashtable]$headers = $null, [int]$timeoutMs = 2500) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  try {
    $req = [Net.HttpWebRequest]::Create($url)
    $req.Method = 'GET'
    $req.Timeout = $timeoutMs
    $req.ReadWriteTimeout = $timeoutMs
    $req.Proxy = $null
    if ($headers) { foreach ($k in $headers.Keys) { $req.Headers[$k] = [string]$headers[$k] } }
    $resp = $req.GetResponse()
    try {
      $code = [int]$resp.StatusCode
      $body = (New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd()
      $sw.Stop()
      return [pscustomobject]@{ Ok = ($code -ge 200 -and $code -lt 300); Code = $code; Ms = [int]$sw.ElapsedMilliseconds; Body = $body; Error = '' }
    } finally { $resp.Close() }
  } catch {
    $sw.Stop()
    return [pscustomobject]@{ Ok = $false; Code = 0; Ms = [int]$sw.ElapsedMilliseconds; Body = ''; Error = $_.Exception.Message }
  }
}

# ---------------- GATE 1: CONTRACT (Pure Offline) ----------------
function Run-ContractGate {
  Write-Output ''
  Write-Output '=== GATE 1: CONTRACT (offline test suites) ==='
  $suites = @(
    'tests\simvision-test.ps1',
    'tests\deck-deploy-parity-test.ps1',
    'tests\review-test.ps1',
    'tests\phase5-test.ps1',
    'tests\design-lint-test.ps1',
    'tests\shorts-test.ps1'
  )
  foreach ($rel in $suites) {
    $fp = Join-Path $root $rel
    if (-not (Test-Path -LiteralPath $fp)) {
      Record 'Contract' $rel $false 'file not found' 0
      continue
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $out = @(& powershell -NoProfile -ExecutionPolicy Bypass -File $fp 2>&1 | ForEach-Object { "$_" })
    $rc = $LASTEXITCODE
    $sw.Stop()
    $tail = ($out | Where-Object { $_.Trim() } | Select-Object -Last 2) -join ' | '
    if ($rc -eq 3 -and ($out -join "`n") -match 'NOT SAFE TO TEST|NOT RUN') {
      Record 'Contract' $rel $true $tail ([int]$sw.ElapsedMilliseconds) $true
    } else {
      Record 'Contract' $rel ($rc -eq 0) "exit=$rc; $tail" ([int]$sw.ElapsedMilliseconds)
    }
  }
}

# ---------------- GATE 2: SMOKE (Live Hardware, Windows & HTTP) ----------------
function Run-SmokeGate {
  Write-Output ''
  Write-Output '=== GATE 2: SMOKE (USB matrix, hung-window, HTTP endpoints, audio step, Stream Deck heartbeat) ==='

  # 2a. Live USB VID/PID matrix from dash\rig-devices.json
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $manifestPath = Join-Path $root 'dash\rig-devices.json'
  if (-not (Test-Path -LiteralPath $manifestPath)) {
    Record 'Smoke' 'USB VID/PID manifest' $false "missing $manifestPath" 0
  } else {
    $mf = [IO.File]::ReadAllText($manifestPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $pnp = @(Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -like 'USB\*' -or $_.PNPDeviceID -like 'HID\*' })
    $usbDevs = @($mf.devices | Where-Object { $_.vid -and $_.pid })
    foreach ($d in $usbDevs) {
      $pat = "VID_$($d.vid)&PID_$($d.pid)"
      $hit = @($pnp | Where-Object { $_.PNPDeviceID -match [regex]::Escape($pat) -and $_.Status -eq 'OK' })
      Record 'Smoke' "USB $($d.id) ($($d.name) $pat)" ($hit.Count -gt 0) ($(if ($hit.Count -gt 0) { "$($hit.Count) OK" } else { 'not present or error' })) ([int]$sw.ElapsedMilliseconds)
    }
  }

  # 2b. Hung-window check via SendMessageTimeout (SMTO_ABORTIFHUNG = 0x2)
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class RigHungCheck {
  [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
  static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
  public static bool IsResponsive(IntPtr hwnd, uint timeoutMs) {
    if (hwnd == IntPtr.Zero) return true;
    UIntPtr res;
    IntPtr ok = SendMessageTimeout(hwnd, 0, UIntPtr.Zero, IntPtr.Zero, 0x0002, timeoutMs, out res);
    return ok != IntPtr.Zero;
  }
}
'@ -ErrorAction SilentlyContinue

  $apps = @('irdash', 'StreamDeck', 'SimHubWPF', 'sc-tuner', 'iRacingUI')
  foreach ($app in $apps) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $procs = @(Get-Process -Name $app -ErrorAction SilentlyContinue)
    if ($procs.Count -eq 0) {
      Record 'Smoke' "Window responsive: $app" $true 'not running' ([int]$sw.ElapsedMilliseconds) $true
      continue
    }
    $hung = @()
    foreach ($p in $procs) {
      if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
        if (-not [RigHungCheck]::IsResponsive($p.MainWindowHandle, 1500)) { $hung += "PID $($p.Id)" }
      }
    }
    $sw.Stop()
    Record 'Smoke' "Window responsive: $app" ($hung.Count -eq 0) ($(if ($hung.Count -eq 0) { "$($procs.Count) proc(s) responsive" } else { "HUNG: $($hung -join ', ')" })) ([int]$sw.ElapsedMilliseconds)
  }

  # 2c. HTTP Endpoints (/health, /api/audit, /api/room, /api/voice, :4884 Sensit, :8888 SimHub)
  $endpoints = @(
    @{ name = 'irdash /health';     url = 'http://127.0.0.1:8199/health';    hdr = $null },
    @{ name = 'irdash /api/audit';  url = 'http://127.0.0.1:8199/api/audit'; hdr = $null },
    @{ name = 'irdash /api/room';   url = 'http://127.0.0.1:8199/api/room';  hdr = $null },
    @{ name = 'irdash /api/voice';  url = 'http://127.0.0.1:8199/api/voice'; hdr = @{ 'X-Paddock' = '1' } },
    @{ name = 'SensitHaptics :4884'; url = 'http://127.0.0.1:4884/';         hdr = $null },
    @{ name = 'SimHub :8888';       url = 'http://127.0.0.1:8888/';          hdr = $null }
  )
  $healthBody = ''
  foreach ($ep in $endpoints) {
    $r = Invoke-HttpProbe $ep.url $ep.hdr 2500
    if ($ep.name -eq 'irdash /health' -and $r.Ok) { $healthBody = $r.Body }
    Record 'Smoke' "HTTP $($ep.name)" $r.Ok ($(if ($r.Ok) { "HTTP $($r.Code)" } else { $r.Error })) $r.Ms
  }

  # 2d. Non-destructive audio slider step-and-restore (never while sim is running)
  $simRunning = [bool](Get-Process -Name 'iRacingSim64DX11' -ErrorAction SilentlyContinue)
  if ($SkipAudio -or $simRunning) {
    Record 'Smoke' 'Audio slider step-and-restore' $true ($(if ($simRunning) { 'skipped: iRacingSim64DX11 running' } else { 'skipped by -SkipAudio' })) 0 $true
  } else {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $s0 = Invoke-HttpProbe 'http://127.0.0.1:8199/sound' $null 3000
    if (-not $s0.Ok) {
      Record 'Smoke' 'Audio slider step-and-restore' $false "GET /sound failed: $($s0.Error)" ([int]$sw.ElapsedMilliseconds)
    } else {
      $sj = $null; try { $sj = $s0.Body | ConvertFrom-Json } catch { }
      $target = $null
      if ($sj -and $sj.items) {
        $target = @($sj.items | Where-Object { $_.live -and $_.id -in @('speakers', 'sim', 'spotter') }) | Select-Object -First 1
      }
      if (-not $target) {
        Record 'Smoke' 'Audio slider step-and-restore' $true 'no live audio target to step' ([int]$sw.ElapsedMilliseconds) $true
      } else {
        $orig = [int][Math]::Round([double]$target.vol)
        $delta = if ($orig -le 95) { 5 } else { -5 }
        $step1 = if ($delta -gt 0) { "+$delta" } else { "$delta" }
        $step2 = if ($delta -gt 0) { "-$delta" } else { "+$(-$delta)" }
        $a1 = [Uri]::EscapeDataString("$($target.id):$step1")
        $a2 = [Uri]::EscapeDataString("$($target.id):$step2")
        $r1 = Invoke-HttpProbe ("http://127.0.0.1:8199/api/do?c=sndvol&a=$a1") @{ 'X-Paddock' = '1' } 3000
        Start-Sleep -Milliseconds 1400
        $s1 = Invoke-HttpProbe 'http://127.0.0.1:8199/sound' $null 3000
        $v1 = $orig
        try { $v1 = [int][Math]::Round([double](($s1.Body | ConvertFrom-Json).items | Where-Object { $_.id -eq $target.id }).vol) } catch { }
        $r2 = Invoke-HttpProbe ("http://127.0.0.1:8199/api/do?c=sndvol&a=$a2") @{ 'X-Paddock' = '1' } 3000
        Start-Sleep -Milliseconds 1400
        $s2 = Invoke-HttpProbe 'http://127.0.0.1:8199/sound' $null 3000
        $v2 = -1
        try { $v2 = [int][Math]::Round([double](($s2.Body | ConvertFrom-Json).items | Where-Object { $_.id -eq $target.id }).vol) } catch { }
        $sw.Stop()
        $okStep = $r1.Ok -and $r2.Ok -and ($v1 -ne $orig) -and ([Math]::Abs($v2 - $orig) -le 1)
        Record 'Smoke' "Audio slider step-and-restore ($($target.id))" $okStep "orig=$orig stepped=$v1 restored=$v2" ([int]$sw.ElapsedMilliseconds)
      }
    }
  }

  # 2e. Stream Deck pipe / heartbeat check
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $sdProc = @(Get-Process -Name 'StreamDeck' -ErrorAction SilentlyContinue)
  $deckAge = $null
  if ($healthBody) {
    try { $hj = $healthBody | ConvertFrom-Json; if ($null -ne $hj.deckAge) { $deckAge = [double]$hj.deckAge } } catch { }
  }
  $addon = Invoke-HttpProbe 'http://127.0.0.1:8199/api/addon' $null 2500
  $sw.Stop()
  $hbOk = ($sdProc.Count -gt 0) -and ($addon.Ok) -and ($null -eq $deckAge -or ($deckAge -ge 0 -and $deckAge -lt 60))
  $detail = "proc=$($sdProc.Count), deckAge=$(if ($null -ne $deckAge) { [Math]::Round($deckAge,1).ToString() + 's' } else { 'n/a' }), addonHttp=$($addon.Code)"
  Record 'Smoke' 'Stream Deck process & heartbeat' $hbOk $detail ([int]$sw.ElapsedMilliseconds)
}

# ---------------- GATE 3: FULLSIM (Controlled Offline AI Weekend E2E Proof) ----------------
function Run-FullSimGate {
  Write-Output ''
  Write-Output '=== GATE 3: FULLSIM (Controlled AI Weekend E2E button proof) ==='
  . (Join-Path $root 'tests\guard.ps1')
  Assert-RigFree -NeedAway
  Enter-TestLock 'rig-verify-fullsim'
  $deployLock = Join-Path $root 'dash\deploy.lock'
  $ownInput   = Join-Path $root 'tests\last\own-input.txt'
  $cli        = Join-Path $root 'irdeck-cli.exe'
  New-Item -ItemType Directory -Force (Split-Path -Parent $ownInput) | Out-Null

  function Touch-Own { Set-Content -LiteralPath $ownInput -Value (Get-Date).ToString('o') -Encoding ASCII }
  function Run-Cli([string[]]$cliArgs) {
    Touch-Own
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $out = @(& $cli @cliArgs 2>&1 | ForEach-Object { "$_" })
    $rc = $LASTEXITCODE
    $sw.Stop()
    return [pscustomobject]@{ Ok = ($rc -eq 0); Code = $rc; Ms = [int]$sw.ElapsedMilliseconds; Text = (($out | Select-Object -Last 3) -join ' | ') }
  }
  function Get-SimState {
    $o = (& $cli state 2>&1) -join ' '
    $onTrack = $o -match 'onTrack=True'
    $tele    = $o -match 'telemetry=on'
    $sim     = [bool](Get-Process -Name 'iRacingSim64DX11' -ErrorAction SilentlyContinue)
    return [pscustomobject]@{ Sim = $sim; Tele = $tele; OnTrack = $onTrack; Raw = $o }
  }

  try {
    Set-Content -LiteralPath $deployLock -Value "rig-verify-fullsim $(Get-Date -Format s)" -Encoding ASCII
    $env:RIG_TEST_OWNS_SIM = '1'

    # 1. Launch offline AI Weekend via smart/airace
    $rLaunch = Run-Cli @('airace', 'start', '--test')
    $loaded = $false
    for ($i = 0; $i -lt 90; $i++) {
      Start-Sleep -Seconds 2
      $st = Get-SimState
      if ($st.Tele) { $loaded = $true; break }
    }
    Record 'FullSim' 'AI Weekend launch & SDK connect' ($rLaunch.Ok -and $loaded) $rLaunch.Text $rLaunch.Ms
    if (-not $loaded) { return }

    # 2. DRIVE (smart)
    $rDrive = Run-Cli @('smart')
    Start-Sleep -Seconds 3
    $st = Get-SimState
    Record 'FullSim' 'DRIVE (smart -> onTrack)' ($rDrive.Ok -and $st.OnTrack) $st.Raw $rDrive.Ms

    # 3. PIT (tires toggle + clear)
    $rPit1 = Run-Cli @('pittoggle', 'tires')
    Start-Sleep -Milliseconds 600
    $rPit2 = Run-Cli @('pit', 'clear')
    Record 'FullSim' 'PIT (pittoggle tires + pit clear)' ($rPit1.Ok -and $rPit2.Ok) "$($rPit1.Text) | $($rPit2.Text)" ($rPit1.Ms + $rPit2.Ms)

    # 4. PAUSE (pause + unpause)
    $rPause1 = Run-Cli @('pause')
    Start-Sleep -Seconds 1
    $rPause2 = Run-Cli @('pause')
    Record 'FullSim' 'PAUSE (toggle pause & resume)' ($rPause1.Ok -and $rPause2.Ok) "$($rPause1.Text) | $($rPause2.Text)" ($rPause1.Ms + $rPause2.Ms)

    # 5. EXIT CAR (getout)
    $rOut = Run-Cli @('getout')
    Start-Sleep -Seconds 3
    $st = Get-SimState
    Record 'FullSim' 'EXIT CAR (getout -> out of car)' ($rOut.Ok -and -not $st.OnTrack) $st.Raw $rOut.Ms

    # 6. SKIP (skip)
    $rSkip = Run-Cli @('skip')
    Start-Sleep -Seconds 3
    Record 'FullSim' 'SKIP (advance session)' $rSkip.Ok $rSkip.Text $rSkip.Ms

    # 7. RESTART (restartrace)
    $rRest = Run-Cli @('restartrace')
    Start-Sleep -Seconds 3
    Record 'FullSim' 'RESTART (restartrace)' $rRest.Ok $rRest.Text $rRest.Ms

    # 8. QUIT TO MENU (quitmain)
    $rQuit = Run-Cli @('quitmain')
    $closed = $false
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep -Seconds 1
      if (-not (Get-Process -Name 'iRacingSim64DX11' -ErrorAction SilentlyContinue)) { $closed = $true; break }
    }
    Record 'FullSim' 'QUIT TO MENU (quitmain -> sim closed)' ($rQuit.Ok -and $closed) $rQuit.Text $rQuit.Ms
  } finally {
    Remove-Item Env:\RIG_TEST_OWNS_SIM -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $deployLock -Force -ErrorAction SilentlyContinue
    Exit-TestLock
  }
}

Write-Output "Paddock Rig Verification Harness (Mode=$Mode)"
if ($Mode -eq 'Contract' -or $Mode -eq 'All') { Run-ContractGate }
if ($Mode -eq 'Smoke'    -or $Mode -eq 'All') { Run-SmokeGate }
if ($Mode -eq 'FullSim'  -or $Mode -eq 'All') { Run-FullSimGate }

$summary = [ordered]@{
  mode         = $Mode
  timestampUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  passed       = $pass
  failed       = $fail
  skipped      = $skip
  results      = $results
}

if (-not $NoWrite) {
  New-Item -ItemType Directory -Force (Split-Path -Parent $reportPath) | Out-Null
  [IO.File]::WriteAllText($reportPath, ($summary | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
  Write-Output "report written: $reportPath"
}

Write-Output ''
Write-Output "rig-verify ($Mode): $pass ok, $fail FAIL, $skip skipped"
if ($fail -gt 0) { exit 1 }
