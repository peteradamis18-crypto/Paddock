# p2-shots.ps1 (card P2, findings-live-2) - before/after pictures of HOME, RACES, REVIEW and RIG with real-data shapes, from the test
# fixture shells (never the real irdash, never a window). The data is what Peter's library holds tonight: an abandoned restart (laps 1, no
# lap time, filed last), a session with 0 laps, a practice, a race whose only timed lap is not clean, a one-lap drive in REVIEW, a long mic.
#   powershell -ExecutionPolicy Bypass -File tests\tools\p2-shots.ps1 -Tag after
#   powershell -ExecutionPolicy Bypass -File tests\tools\p2-shots.ps1 -Tag before -App <a copy of main's dash\www\app>
# Writes tests\shots\rework\p2-<state>-<Tag>.png. REVIEW's map is the test stand-in (map-stub.js: the real map's outline for Virginia is
# not in the repo, and map.js belongs to card R7), so the map half shows the stand-in's plain box.
param([string]$Tag = 'after', [string]$App = '', [int]$Port = 11061)
$ErrorActionPreference = 'Stop'
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
try { [Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity = 3 } catch { }
$env:PADDOCK_TEST = '1'
$here = $PSScriptRoot; $root = Split-Path -Parent (Split-Path -Parent $here)
if (-not $App) { $App = Join-Path $root 'dash\www\app' }
$out = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $out | Out-Null
. (Join-Path $here 'cdp-lib.ps1')
$fixH = Join-Path $root 'tests\fixtures\home'; $fixR = Join-Path $root 'tests\fixtures\review'; $fixG = Join-Path $root 'tests\fixtures\rig'
$read = { param($d, $n) [IO.File]::ReadAllText((Join-Path $d $n), [Text.Encoding]::UTF8).Trim() }
$utf8 = New-Object Text.UTF8Encoding($false)
$tmp = Join-Path $env:TEMP ('p2-shots-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
Copy-Item -Recurse $App "$tmp\app"
$written = @()
function Shot($name) { $f = Join-Path $out "p2-$name-$Tag.png"; Cdp-Shot $f; $script:written += $f }
function Show($file, $name, $wait = 1500) {
  Cdp-Open ('file:///' + ("$tmp\app\$file" -replace '\\', '/') + $(if ($file -eq 'races-p2.html') { '?page=races&intro=0&thumbs=' + [uri]::EscapeDataString('file:///' + ("$tmp\thumbs\" -replace '\\', '/')) } else { '' })) 1920 1080 -Port $Port -Extra @('--allow-file-access-from-files', '--force-device-scale-factor=1')
  Start-Sleep -Milliseconds $wait
  Shot $name
  Cdp-Close
}

# ---------------- the drives (tonight's shapes): now = Thu 3 Dec 2026 21:00 local ----------------
$now = [DateTimeOffset]::new((Get-Date '2026-12-03 21:00:00')).ToUnixTimeMilliseconds(); $m = 60000; $h = 3600000; $d = 86400000
function Lib-Race($id, $ms, $type, $track, $laps, $best, $res, $extra = '') {
  $isRace = if ($type -eq 'Race') { 'true' } else { 'false' }
  '{"id":"' + $id + '","track":"' + $track + '","config":"North","car":"Mazda MX-5 Cup","type":"' + $type + '","isRace":' + $isRace + ',"startMs":' + $ms +
  ',"sec":' + $(if ($laps -le 1) { 95 } else { 1268 }) + ',"laps":' + $laps + ',"counted":' + $(if ($best -gt 0) { [Math]::Max(1, $laps - 2) } else { 0 }) + ',"best":' + $best + ',"bestLap":3,"mb":300,"kept":false,"thumb":true,"state":{"kind":"none"},"markers":[]' + $res + $extra + '}'
}
$vir = 'Virginia International Raceway'
$lib = @(
  (Lib-Race 'a1' ($now - 6 * $m) 'Race' $vir 1 0 ',"start":12,"finish":12,"field":12,"inc":0,"pb":97.385,"pbNew":false,"ir":null' ',"hl":{"sec":10,"state":{"kind":"none"}}'),
  (Lib-Race 's0' ($now - 23 * $m) 'Practice' $vir 0 0 ''),
  (Lib-Race 'p1' ($now - 40 * $m) 'Practice' $vir 14 97.712 ''),
  (Lib-Race 'r1' ($now - 1 * $d + 50 * $m) 'Race' $vir 12 97.385 ',"start":12,"finish":6,"field":12,"inc":2,"pb":97.385,"pbNew":true,"ir":31' ',"hl":{"sec":148,"state":{"kind":"none"}}'),
  (Lib-Race 'r2' ($now - 1 * $d - 2 * $h) 'Race' $vir 11 0 ',"start":8,"finish":6,"field":12,"inc":4,"pb":97.385,"pbNew":false,"ir":-5' ',"fastest":98.112,"hl":{"sec":131,"state":{"kind":"none"}}'),
  (Lib-Race 'a2' ($now - 2 * $d) 'Race' $vir 1 0 ',"start":11,"finish":12,"field":12,"inc":0,"pb":0,"pbNew":false,"ir":null' ',"hl":{"sec":11,"state":{"kind":"none"}}'),
  (Lib-Race 'r3' ($now - 4 * $d - 3 * $h) 'Race' 'Lime Rock Park' 14 58.571 ',"start":9,"finish":4,"field":16,"inc":0,"pb":58.571,"pbNew":true,"ir":22' '')
)
$libJson = '{"storage":{"usedGb":412,"freeGb":280,"trashGb":0,"moreRaces":38,"lowSpace":false},"youtube":{"signedIn":true,"privacy":"private","template":1},"titles":[],"races":[' + ($lib -join ',') + '],"trash":[]}'

# ---------------- HOME: idle (his next race in 3 h), within the hour (14 min), under ten minutes (4:55) ----------------
$shellH = & $read $fixH 'shell.html'
$homeJson = & $read $fixH 'home.json'; $stateJson = & $read $fixH 'state.json'
foreach ($s in @(@('home-idle', (3 * $h)), @('home-hour', (14 * $m + 17000)), @('home-fivemin', (4 * $m + 55000)))) {
  $t = [DateTimeOffset]::FromUnixTimeMilliseconds($now + $s[1]).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
  $off = '{"loaded":true,"nextMine":true,"next":{"t":"' + $t + '","series":"Global Mazda MX-5 Cup","track":"' + $vir + '","layout":"North","car":"Mazda MX-5 Cup","his":true},"days":[]}'
  $fx = 'official: ' + $off + ', library: ' + $libJson + ', home: ' + $homeJson + ', state: ' + $stateJson
  $setup = "window.__now0 = window.__now = $now;"
  # the real clock (the ring), held at the fixture's time
  $run = "<script type=""module"">import { Clock } from './lib/clock.js'; Clock.now = () => new Date(window.__now);</script>"
  $page = $shellH.Replace('/*FX*/', $fx).Replace('/*SETUP*/', $setup).Replace('<!--RUN-->', $run).Replace('<span>Sat 14 Nov</span>', '<span>THU 3 DEC</span>')
  [IO.File]::WriteAllText("$tmp\app\$($s[0]).html", $page, $utf8)
  Show "$($s[0]).html" $s[0] 2000
}

# ---------------- RACES: the RACES tab and ALL (DNF · LAP 1, NOT CLEAN), from the real shell ----------------
. (Join-Path $root 'tests\tools\races-v2-fixture.ps1')
New-Item -ItemType Directory -Force "$tmp\thumbs" | Out-Null
New-RacesThumbs "$tmp\thumbs"
foreach ($id in 'a1', 's0', 'a2') { Copy-Item "$tmp\thumbs\r1.jpg" "$tmp\thumbs\$id.jpg" }
$stub = (Get-RacesStub).Replace('window.__req = [];', "window.__fx.races = $('[' + ($lib -join ',') + ']'); window.__req = [];")
$src = [IO.File]::ReadAllText((Join-Path "$tmp\app" 'index.html'))
$base = '<base href="file:///' + ("$tmp\app" -replace '\\', '/') + '/">'
foreach ($tab in @(@('races-races', ''), @('races-all', "setTimeout(() => document.querySelector('.tab[data-tab=""all""]').click(), 700);"))) {
  $pg = $src.Replace('<head>', '<head>' + $base + $stub)
  if ($tab[1]) { $pg = $pg.Replace('</body>', '<script>' + $tab[1] + '</script></body>') }
  [IO.File]::WriteAllText("$tmp\app\races-p2.html", $pg, $utf8)
  Show 'races-p2.html' $tab[0] 2200
}

# ---------------- REVIEW: tonight's one-lap race (no result, no clean lap) and a race with a result ----------------
Copy-Item -Force (Join-Path $fixR 'map-stub.js') "$tmp\app\lib\map.js"
$shellR = & $read $fixR 'card-shell.html'
$fxR = "'card-onelap': " + (& $read $fixR 'card-onelap.json') + ",`n'card-race': " + (& $read $fixR 'card-race.json') + ",`n'progress': " + (& $read $fixR 'progress-four.json')
foreach ($s in @(@('review-onelap', 'card-onelap'), @('review-race', 'card-race'))) {
  $pg = $shellR.Replace('/*FX*/', $fxR).Replace('/*SETUP*/', "window.__setup = { fx: '$($s[1])', online: true, opts: {} };").Replace('<!--RUN-->', '').Replace('Sat 14 Nov', 'THU 3 DEC')
  [IO.File]::WriteAllText("$tmp\app\$($s[0]).html", $pg, $utf8)
  Show "$($s[0]).html" $s[0] 1800
}

# ---------------- RIG: the night check, SMOOTH and a long mic name ----------------
$shellG = & $read $fixG 'rig-shell.html'
$fxG = (@('perf-12nov', 'perf-smooth', 'perf-processing') | ForEach-Object { "'$_': " + (& $read $fixG "$_.json") }) -join ",`n"
$mic = "window.__states['quiet-on'].settings = { startupSound: true, mic: 'Headset (Peter\'s AirPods Max Hands-Free)', mics: [{ name: 'Headset (Peter\'s AirPods Max Hands-Free)', default: false }, { name: 'Headset (Arctis 7P+)', default: true }] };"
$pg = $shellG.Replace('/*FX*/', $fxG).Replace('/*SETUP*/', $mic + " window.__setup = { state: 'quiet-on', perf: 'perf-smooth', online: true, opts: {} };").Replace('<!--RUN-->', '').Replace('Sat 14 Nov', 'THU 3 DEC')
[IO.File]::WriteAllText("$tmp\app\rig-p2.html", $pg, $utf8)
Show 'rig-p2.html' 'rig-mic' 1800

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
$written | ForEach-Object { "  wrote $_" }
