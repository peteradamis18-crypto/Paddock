# Builds irdash.exe (and the tiny probe.exe Rig Doctor uses) with the C# compiler that ships with Windows
# (no SDK install needed). Compiles first; only a good build stops a running irdash and puts the new exe in place.
#   build.ps1              build, replace, restart irdash if it was running (never while a sim session is running)
#   build.ps1 -NoDeploy    only compile (to %TEMP%\irdash-build), changes nothing else
# New .cs file for irdash? Add it to $src below. probe.cs is a separate program (its own Main).
param([switch]$NoDeploy)
$d = Split-Path -Parent $MyInvocation.MyCommand.Path
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
# one build folder per run: several agents may compile at the same time
$tmp = Join-Path $env:TEMP "irdash-build-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
$src = @("$d\src\irdash.cs", "$d\src\deltabar.cs", "$d\src\overlays.cs", "$d\src\doctor.cs", "$d\src\data.cs", "$d\src\mydrive.cs",
         "$d\src\replay.cs", "$d\src\gallery.cs", "$d\src\galorder.cs", "$d\src\logquiet.cs", "$d\src\aiagain.cs", "$d\src\perf.cs", "$d\src\refs.cs", "$d\src\bench.cs", "$d\src\corners.cs", "$d\src\gpsmap.cs", "$d\src\vault.cs", "$d\src\wheel.cs", "$d\src\officialcore.cs", "$d\src\official.cs", "$d\src\realworld.cs", "$d\src\coverage.cs", "$d\src\analysis.cs", "$d\src\coach.cs", "$d\src\workbench.cs", "$d\src\sessionreview.cs", "$d\src\deepdive.cs", "$d\src\sound.cs", "$d\src\recorder.cs", "$d\src\recaudio.cs", "$d\src\sessmatch.cs", "$d\src\field.cs", "$d\src\debrief.cs", "$d\src\career.cs", "$d\src\gain.cs", "$d\src\rigwin.cs", "$d\src\protools.cs", "$d\src\phone.cs", "$d\src\home.cs", "$d\src\share.cs", "$d\src\replayjump.cs", "$d\src\cars.cs", "$d\src\rawdata.cs", "$d\src\partial.cs", "$d\src\keymsg.cs", "$d\src\spotcore.cs", "$d\src\spot.cs", "$d\src\ailevel.cs", "$d\src\ac.cs", "$d\src\rigpage.cs","$d\src\deckwatch.cs", "$d\src\spotterguard.cs", "$d\src\ibtfile.cs", "$d\src\lapstore.cs",(Join-Path $d "..\src\deckstate.cs"), (Join-Path $d "..\src\deckguard.cs"), (Join-Path $d "..\src\deckprofile.cs"), (Join-Path $d "..\src\foreground.cs"))
$src += @("$d\src\blackbox.cs", "$d\src\simsettings.cs")   # W0-9: the black box, iRacing's settings read in one place
$src += @("$d\src\nvml.cs", "$d\src\perfdelta.cs")   # W5-3: the graphics card from its driver; the Coach Dave Delta comparison
$src += @("$d\src\rigstate.cs", "$d\src\log.cs")   # W0-2: the one rig state and the session guards; the log queue and the crash handler
$src += @("$d\src\jobs.cs", "$d\src\proc.cs", "$d\src\pending.cs", "$d\src\zorder.cs")       # W0-3: heavy work waits for the session to end; the counted process lookups
$src += @("$d\src\drivepick.cs")   # 1000x H2: what DRIVE starts, one decision for HOME and the deck (decision 7)
$src += @("$d\src\statebuilder.cs")   # W0-5: the one state push (/state, /stream?state=1, /deck/summary)
$src += @("$d\src\racelive.cs")   # 1000x R1: the race screen's board, relative, sectors, fastest, grid, rejoin
$src += @("$d\src\library.cs", "$d\src\youtube.cs", "$d\src\cuts.cs")   # W1: the RACES library, YouTube sign-in + upload, the trim/chapters/titles rules
$src += @("$d\src\thumb.cs", "$d\src\highlights.cs", "$d\src\words.cs")   # W1-11: the YouTube pack (thumbnail, highlights, the model hook)
$src += @("$d\src\commentary.cs", "$d\src\addon.cs")   # W1-6 TALK OVER IT; W1-8 the add-on installs itself (no Install click)
$src += @("$d\src\sdkreader.cs", "$d\src\fuel.cs", "$d\src\pitloss.cs", "$d\src\guestlaps.cs")   # W2: the SDK reader on its own, the fuel / pit-window maths, time lost in the pits; F2: Friends laps from the lap feed
$src += @("$d\src\nightlyrules.cs", "$d\src\nightly.cs")   # W5-4: the nightly self-check started by irdash's own clock
$src += @("$d\src\review.cs", "$d\src\placerule.cs")   # W4-1: the Review engine behind one API (/api/review, traces, corners, progress)
$src += @("$d\src\quietpc.cs")   # W5-2: Quiet PC (Windows Update, search and OneDrive paused while a session is on)
$src += @("$d\src\rigapps.cs")   # G1: SimHub (+ its DF-8 flag profile), Simucube Tuner and the ButtKicker app in health and Rig Doctor
$src += @("$d\src\timefmt.cs")   # 1000x F1: the one lap / gap / clock formatter (same rules as www\app\lib\format.js)
$src += @("$d\src\voice.cs")   # W13-V1: TALK (the mic, one cheap model request, the deck's own presses, Windows' voice)
$src += @("$d\src\voicekey.cs")   # W14-B: PASTE KEY on RIG (the clipboard once, into dash\voice.key)
$src += @("$d\src\acrules.cs")   # O1: auto-cool's interval (10 min when nobody is about or 23:00-07:00) and its hourly log line
$src += @("$d\src\homeassistant.cs")   # Local LAN Home Assistant room lighting & scenes (race, ignition, bright, dim, off, toggle)
$src += @("$d\src\protest.cs")         # Official race auto-incident protest packets (offender ID, .rpy timestamp, MP4 clip, Sporting Code text)
$src += @("$d\src\shorts.cs")          # Phase 3 Viral 9:16 vertical Shorts renderer (NVENC) and LosslessCut .llc marker exporter
$src += @("$d\src\sensitsync.cs")      # Phase 4 Per-car automatic SensitHaptics sync & unified /api/audit rig supervisor
$src += @("$d\src\engineer.cs", "$d\src\coaching.cs", "$d\src\galfetch.cs", "$d\src\realweekend.cs", "$d\src\airosters.cs", "$d\src\tvdirector.cs", "$d\src\livery.cs", "$d\src\garage61.cs")   # Phase 5-6 Live AI Race Engineer, 60 Hz Physics Coach, Real-Car Daily Gallery, Real-World Weekend, AI Rosters, TV Director, Livery Garage, Garage 61
$src += @("$d\src\ha_flags.cs", "$d\src\livery_pack.cs")   # Wave 4: HA telemetry flag sync & Pro Livery downloader
$src += @("$d\src\setups.cs")   # Wave 7: Setup Vault & automatic .ibt CarSetup YAML diff engine
$src += @("$d\src\hudburn.cs", "$d\src\showroom.cs")   # Wave 8: 60 fps NVENC Broadcast HUD burn-in & Synchronized 3-act Showroom Rehearsal
$src += @("$d\src\audiosync.cs", "$d\src\topapps.cs")   # Reliability: Auto-Audio Sync, Truthful Preflight & Top-Screen App Freedom
# W13-V1: Windows' own voice (no install). voice.cs loads it by name, so the test harnesses that compile dash\src need no reference;
# naming it here makes the build fail loudly on a PC without it.
$speech = Join-Path $env:WINDIR 'Microsoft.NET\assembly\GAC_MSIL\System.Speech\v4.0_4.0.0.0__31bf3856ad364e35\System.Speech.dll'
& $csc /nologo /target:winexe /optimize+ /platform:anycpu "/out:$tmp\irdash.exe" `
  /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll "/r:$speech" `
  @src
if ($LASTEXITCODE -ne 0) { Write-Host 'build failed (irdash.exe)'; exit 1 }
& $csc /nologo /target:winexe /optimize+ /platform:anycpu "/out:$tmp\probe.exe" "$d\src\probe.cs"
if ($LASTEXITCODE -ne 0) { Write-Host 'build failed (probe.exe)'; exit 1 }
if ($NoDeploy) { Write-Host "built in $tmp (not deployed)"; exit 0 }
# 2026-10-11: an irdash restarted from inside a Codex job could not capture the screen (0 frames) - Codex jobs compile only; the lead deploys
if ($env:PADDOCK_NO_DEPLOY -eq '1') {
  # ask the deploy broker (tools\deploy-broker.ps1, normal context) and wait for its answer
  $req = Join-Path $d 'deploy.request'; $res = Join-Path $d 'deploy.result'
  Remove-Item $res -Force -ErrorAction SilentlyContinue; Set-Content $req "codex job $(Get-Date -Format s)"
  for ($i = 0; $i -lt 120 -and -not (Test-Path $res); $i++) { Start-Sleep 2 }
  if (Test-Path $res) { $r = Get-Content $res -Raw; Write-Host "deploy broker: $r"; if ($r -match '^exit 0') { exit 0 } else { exit 2 } }
  Write-Host "built in $tmp - no deploy broker answered (the lead deploys)"; exit 2
}
# never restart irdash while Peter races or is about to (tests\guard.ps1 has the same rules), nor while a test holds the lock
. (Join-Path (Split-Path -Parent $d) 'tests\guard.ps1')
$busy = Get-RigBusy
if ($busy) { Write-Host "not deployed: $busy - built in $tmp; run build.ps1 again later."; exit 2 }
$lock = Join-Path $d 'deploy.lock'
if ((Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 15) { Write-Host "not deployed: a test holds the deploy lock ($(Get-Content $lock)) - run build.ps1 again later."; exit 2 }
# one deploy at a time: two agents deploying together once left the exe locked and the copy failed without a word
$mx = New-Object Threading.Mutex($false, 'Local\paddock-irdash-deploy')
if (-not $mx.WaitOne(120000)) { Write-Host 'not deployed: another deploy is in progress - run build.ps1 again.'; exit 2 }
try {
  $busy = Get-RigBusy; if ($busy) { Write-Host "not deployed: $busy - built in $tmp; run build.ps1 again later."; exit 2 }   # re-check after waiting
  $wasRunning = [bool](Get-Process irdash -ErrorAction SilentlyContinue)
  # S1/I5: tell the running copy first, so the top screen says RESTARTING at once (an older irdash has no /api/bye: nothing happens)
  if ($wasRunning) { try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 'http://localhost:8199/api/bye' | Out-Null } catch { } }
  Get-Process irdash -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep -Milliseconds 300
  try {
    Copy-Item "$tmp\irdash.exe" "$d\irdash.exe" -Force -ErrorAction Stop
    Copy-Item "$tmp\probe.exe" "$d\probe.exe" -Force -ErrorAction Stop
  } catch {
    Write-Host "deploy FAILED: $($_.Exception.Message)"
    if ($wasRunning) { Start-Process explorer.exe -ArgumentList "`"$d\irdash.exe`"" }   # bring the old one back
    exit 1
  }
  Write-Host "built $d\irdash.exe and probe.exe"
  # start through Explorer so irdash is not tied to whatever window or tool ran this script
  if ($wasRunning) { Start-Process explorer.exe -ArgumentList "`"$d\irdash.exe`"" }
} finally { $mx.ReleaseMutex() }
