# f2-shots.ps1 (card F2) - pictures of the phone app and the Friends screens from the pretend irdash (never the real one, never a window).
#   powershell -ExecutionPolicy Bypass -File tests\tools\f2-shots.ps1 -Tag after
# Writes tests\shots\rework\f2-<screen>-<Tag>.png:
#   phone-home / phone-race (HOME out of the car / in the car) at 390 x 844 and 1920 x 1080 (-wide), phone-deck, phone-laps-detail at 390 x 844,
#   friends-setup, friends-drive, friends-podium, friends-record at 1920 x 1080 (guest.html on its own, the states put in from here).
# The phone's data comes from tests\phone-layout.js (its mock answers every request); the Friends data is made up below.
param([string]$Tag = 'after', [int]$Port = 10850, [int]$DevPort = 10861)   # the pretend irdash also takes Port + 1: DevTools stays clear of it
$ErrorActionPreference = 'Stop'
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$here = $PSScriptRoot; $root = Split-Path -Parent (Split-Path -Parent $here)
$out = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $out | Out-Null
. (Join-Path $here 'cdp-lib.ps1')
$null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'pretend-irdash.ps1') -Port $Port -Www (Join-Path $root 'dash\www')
$base = "http://localhost:$Port"
$layoutJs = [IO.File]::ReadAllText((Join-Path $root 'tests\phone-layout.js'), [Text.Encoding]::UTF8)
$written = @()
function Shot($name) { $f = Join-Path $out "f2-$name-$Tag.png"; Cdp-Shot $f; $script:written += $f }
try {
  foreach ($sz in @(@{ w = 390; h = 844; s = '' }, @{ w = 1920; h = 1080; s = '-wide' })) {
    Cdp-Open "$base/phone/index.html?asphone=1" $sz.w $sz.h -Port $DevPort
    $null = Wait-Until "typeof PhoneApp !== 'undefined' && !!document.getElementById('main')" 15
    $null = Cdp-Eval $layoutJs
    foreach ($sc in @(@('home-idle', 'phone-home'), @('home-driving', 'phone-race'), @('drive-keys', 'phone-deck'), @('laps-detail', 'phone-laps-detail'))) {
      if ($sz.s -and $sc[0] -in 'drive-keys', 'laps-detail') { continue }
      $null = Cdp-Eval "window.__setScreen('$($sc[0])').then(() => true)"
      Start-Sleep -Milliseconds 400
      Shot ($sc[1] + $sz.s)
    }
    Cdp-Close
  }
  # Friends: guest.html on its own at the top screen's size
  Cdp-Open "$base/v2/guest.html" 1920 1080 -Port $DevPort
  $null = Wait-Until "typeof Guest !== 'undefined' && typeof Fmt !== 'undefined'" 15
  $g = @'
window.__g = { active: true, session: false, driving: false, event: null, driverId: 'd2', draft: null, voiceDriver: true, voiceDraft: false,
  driver: 'Hayden', car: { key: 'gt4', name: 'BMW GT4', full: 'BMW M4 G82 GT4 Evo', aids: 'abs tc' }, track: { key: 'okayama', name: 'OKAYAMA', full: 'Okayama International Circuit' },
  wheel: 'light', wheelFeel: 8.0, wheelOwn: 20, line: true, lineKey: false, coach: true, board: true, lapsFeed: true,
  times: [{ name: 'Alex', time: 92.871 }, { name: 'Hayden', time: 93.283 }, { name: 'Peter', time: 93.412 }, { name: 'Test', time: 95.004 }] };
true
'@
  $null = Cdp-Eval $g
  $null = Cdp-Eval "UI.live = () => false; Guest.take(window.__g); true"; Start-Sleep -Milliseconds 500
  Shot 'friends-setup'
  $null = Cdp-Eval "L.v = Object.assign(L.v || {}, { IsOnTrack: 1, LapCurrentLapTime: 42.37, LapLastLapTime: 93.283, LapBestLapTime: 93.283, SessionTime: 1234, SessionTimeRemain: 1e9, Brake: 0.3, Throttle: 0.7, LapDistPct: 0.4, LapDeltaToBestLap_OK: 1, LapDeltaToBestLap: -0.412 }); UI.live = () => true; Guest.render(); true"
  Start-Sleep -Milliseconds 700
  Shot 'friends-drive'
  $null = Cdp-Eval "Guest.celebrate({ id: 7, kind: 'record', name: 'Hayden', time: 92.459, car: 'BMW GT4', track: 'OKAYAMA', beat: 'Alex', by: 0.412 }); true"; Start-Sleep -Milliseconds 1200
  Shot 'friends-record'
  $null = Cdp-Eval "Guest.celebrate({ id: 8, kind: 'podium', top: [{ name: 'Alex', time: 92.871, car: 'BMW GT4', track: 'OKAYAMA' }, { name: 'Hayden', time: 93.283, car: 'BMW GT4', track: 'OKAYAMA' }, { name: 'Peter', time: 93.412, car: 'BMW GT4', track: 'OKAYAMA' }] }); true"; Start-Sleep -Milliseconds 1200
  Shot 'friends-podium'
  Cdp-Close
} finally {
  Cdp-Close
  $null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'pretend-irdash.ps1') -Port $Port -Stop
}
$written | ForEach-Object { "  wrote $_" }
