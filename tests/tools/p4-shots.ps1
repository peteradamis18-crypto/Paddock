# p4-shots.ps1 (card P4, findings-pass-4 items 2, 4, 6, 8, 9, 10, 14) - before/after pictures from the test fixture shells (never the real
# irdash, never a window): HOME 7 minutes before his official race (OFFICIAL · 7 MIN) and 23 minutes before it (the practice pick), HOME
# with a practice row on top of MY DRIVES, REVIEW's main screen with Peter's real Lime Rock race review (dash\data\review, read only),
# the LAPS screen with 16 and with 40 laps, RIG with everything fine.
#   powershell -ExecutionPolicy Bypass -File tests\tools\p4-shots.ps1 -Tag after
#   powershell -ExecutionPolicy Bypass -File tests\tools\p4-shots.ps1 -Tag before -App <a copy of main's dash\www\app>
# Writes tests\shots\rework\p4-<state>-<Tag>.png. REVIEW's map is the test stand-in (map-stub.js).
param([string]$Tag = 'after', [string]$App = '', [int]$Port = 11941)
$ErrorActionPreference = 'Stop'
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
try { [Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity = 3 } catch { }
$env:PADDOCK_TEST = '1'
$here = $PSScriptRoot; $root = Split-Path -Parent (Split-Path -Parent $here)
if (-not $App) { $App = Join-Path $root 'dash\www\app' }
$out = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $out | Out-Null
. (Join-Path $here 'cdp-lib.ps1')
$fixH = Join-Path $root 'tests\fixtures\home'; $fixR = Join-Path $root 'tests\fixtures\review'; $fixG = Join-Path $root 'tests\fixtures\rig'; $fixL = Join-Path $fixR 'laps'
$read = { param($d, $n) [IO.File]::ReadAllText((Join-Path $d $n), [Text.Encoding]::UTF8).Trim() }
$utf8 = New-Object Text.UTF8Encoding($false)
$tmp = Join-Path $env:TEMP ('p4-shots-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
Copy-Item -Recurse $App "$tmp\app"
$written = @()
function Shot($name) { $f = Join-Path $out "p4-$name-$Tag.png"; Cdp-Shot $f; $script:written += $f }
function Show($file, $name, $wait = 1500, $query = '') {
  Cdp-Open ('file:///' + ("$tmp\app\$file" -replace '\\', '/') + $query) 1920 1080 -Port $Port -Extra @('--allow-file-access-from-files', '--force-device-scale-factor=1')
  Start-Sleep -Milliseconds $wait
  Shot $name
  Cdp-Close
}
$now = [DateTimeOffset]::new((Get-Date '2026-12-04 18:08:00')).ToUnixTimeMilliseconds(); $m = 60000; $h = 3600000; $d = 86400000

# ---------------- HOME: 7 minutes and 23 minutes before his official race; a practice on top of MY DRIVES ----------------
$shellH = & $read $fixH 'shell.html'
$homeJson = & $read $fixH 'home.json'
$stateRace = (& $read $fixH 'state.json').Replace('"pick":{"mode":"again","car":"Toyota GR86","track":"Road Atlanta"', '"pick":{"mode":"race","car":"Toyota GR86","track":"Lime Rock Park"')
$libJson = & $read $fixH 'library.json'
$run = "<script type=""module"">import { Clock } from './lib/clock.js'; Clock.now = () => new Date(window.__now);</script>"
function HomePage($name, $startIn, $state, $lib, $extra) {
  $t = [DateTimeOffset]::FromUnixTimeMilliseconds($now + $startIn).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
  $off = '{"loaded":true,"nextMine":true,"next":{"id":"o1a2b3c4d","t":"' + $t + '","series":"GR86 Cup","track":"Lime Rock Park","layout":"Grand Prix","car":"Toyota GR86","his":true},"days":[]}'
  $fx = 'official: ' + $off + ', library: ' + $lib + ', home: ' + $homeJson + ', state: ' + $state
  $pg = $shellH.Replace('/*FX*/', $fx).Replace('/*SETUP*/', "window.__now0 = window.__now = $now; $extra").Replace('<!--RUN-->', $run).Replace('<span>Sat 14 Nov</span>', '<span>FRI 4 DEC</span>')
  [IO.File]::WriteAllText("$tmp\app\$name.html", $pg, $utf8)
  Show "$name.html" $name 2000
}
HomePage 'home-official' (7 * $m) $stateRace $libJson ''
HomePage 'home-hour' (23 * $m) $stateRace $libJson ''
# a practice on top: MY DRIVES' first row is the practice (the library fixture's second row moved up)
HomePage 'home-practice' (5 * $h) (& $read $fixH 'state.json') $libJson "window.__fx.library.races.unshift(window.__fx.library.races.splice(1, 1)[0]); window.__fx.library.races[0].startMs = $now - 40 * 60000; window.__fx.library.races[0].laps = 5; window.__fx.library.races[0].best = 58.912;"

# ---------------- REVIEW: the real Lime Rock race review (Uphill in TIME LOST and as the clean-air card) ----------------
$lime = Join-Path 'C:\Users\peter\iRacingDeck\dash\data\review' 'toyotagr86_limerock 2019 gp 2026-12-03 20-13-55.json'
$limeJson = if (Test-Path $lime) { [IO.File]::ReadAllText($lime, [Text.Encoding]::UTF8).Trim() } else { & $read $fixR 'card-race.json' }
Copy-Item -Force (Join-Path $fixR 'map-stub.js') "$tmp\app\lib\map.js"
$shellR = & $read $fixR 'card-shell.html'
$pg = $shellR.Replace('/*FX*/', "'lime': " + $limeJson).Replace('/*SETUP*/', "window.__setup = { fx: 'lime', online: true, opts: {} };").Replace('<!--RUN-->', '').Replace('Sat 14 Nov', 'THU 3 DEC')
[IO.File]::WriteAllText("$tmp\app\review-main.html", $pg, $utf8)
Show 'review-main.html' 'review-main' 2000

# ---------------- LAPS: 16 laps (lap 12, a pit lap 8) and 40 laps (lap 20, pit laps 14 and 29) ----------------
Copy-Item -Force (Join-Path $App 'lib\map.js') "$tmp\app\lib\map.js"
Copy-Item (Join-Path $fixL 'make-pwb.js') "$tmp\app\make-pwb.js"
$fxL = 'two: ' + (& $read $fixL 'review-two.json') + ', one: ' + (& $read $fixL 'review-one.json') + ', ever: ' + (& $read $fixL 'review-ever.json') +
  ', nolap: ' + (& $read $fixL 'review-nolap.json') + ', working: ' + (& $read $fixL 'review-working.json') + ', corners: ' + (& $read $fixL 'corners.json')
$outline = [IO.File]::ReadAllText((Join-Path $root 'dash\maps\t127-roadatlanta-full.json'), [Text.Encoding]::UTF8).Trim()
$shellL = (& $read $fixL 'shell.html').Replace('/*OUTLINE*/ null', $outline)
function LapsPage($name, $n, $lap, $pits) {
  $grow = "(() => { const r = window.__fx.two, base = r.laps.slice(1); for (let k = r.laps.length + 1; k <= $n; k++) { const b = JSON.parse(JSON.stringify(base[(k - 2) % base.length])); b.n = k; b.time = +(94 + ((k * 37) % 23) / 10).toFixed(3); b.counted = true; b.why = ''; b.whyCode = ''; b.pb = false; r.laps.push(b); }" +
    " [$pits].forEach(p => { const l = r.laps[p - 1]; if (l) { l.counted = false; l.whyCode = 'pit'; l.why = 'went through the pits'; } }); r.session.laps = $n; })();"
  $pg = $shellL.Replace('/*FX*/', $fxL).Replace('/*SETUP*/', "$grow window.__state = 'two'; window.__opts = { lap: $lap };").Replace('<!--RUN-->', '')
  [IO.File]::WriteAllText("$tmp\app\$name.html", $pg, $utf8)
  Show "$name.html" $name 2500
}
LapsPage 'laps-16' 16 12 '8'
LapsPage 'laps-40' 40 20 '14, 29'

# ---------------- RIG: everything fine ----------------
$shellG = & $read $fixG 'rig-shell.html'
$fxG = (@('perf-12nov', 'perf-smooth', 'perf-processing') | ForEach-Object { "'$_': " + (& $read $fixG "$_.json") }) -join ",`n"
$pg = $shellG.Replace('/*FX*/', $fxG).Replace('/*SETUP*/', "window.__setup = { state: 'iracing-open', perf: 'perf-smooth', online: true, opts: {} };").Replace('Sat 14 Nov', 'FRI 4 DEC').Replace('<!--RUN-->', '')
[IO.File]::WriteAllText("$tmp\app\rig-good.html", $pg, $utf8)
Show 'rig-good.html' 'rig-good' 1800

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
$written | ForEach-Object { "  wrote $_" }
