# p3-shots.ps1 (card P3, findings-pass-3 items 1, 7, 8, 12, 16, 17) - before/after pictures from the test fixture shells (never the real
# irdash, never a window): REVIEW's main screen with Peter's real Lime Rock race review (dash\data\review, read only; a made-up progress
# whose corner trend has one session, the case that repeated the card), the LAPS screen on a lap iRacing gave no time, PROGRESS, RIG's
# AC screen (the COMFORT setting), HOME inside the race hour, RACES (ALL picked, one race on YouTube).
#   powershell -ExecutionPolicy Bypass -File tests\tools\p3-shots.ps1 -Tag after
#   powershell -ExecutionPolicy Bypass -File tests\tools\p3-shots.ps1 -Tag before -App <a copy of main's dash\www\app>
# Writes tests\shots\rework\p3-<state>-<Tag>.png. REVIEW's map is the test stand-in (map-stub.js).
param([string]$Tag = 'after', [string]$App = '', [int]$Port = 11431)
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
$tmp = Join-Path $env:TEMP ('p3-shots-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
Copy-Item -Recurse $App "$tmp\app"
$written = @()
function Shot($name) { $f = Join-Path $out "p3-$name-$Tag.png"; Cdp-Shot $f; $script:written += $f }
function Show($file, $name, $wait = 1500, $query = '') {
  Cdp-Open ('file:///' + ("$tmp\app\$file" -replace '\\', '/') + $query) 1920 1080 -Port $Port -Extra @('--allow-file-access-from-files', '--force-device-scale-factor=1')
  Start-Sleep -Milliseconds $wait
  Shot $name
  Cdp-Close
}
$now = [DateTimeOffset]::new((Get-Date '2026-12-03 21:00:00')).ToUnixTimeMilliseconds(); $m = 60000; $h = 3600000; $d = 86400000

# ---------------- REVIEW: the real Lime Rock race review, with a progress whose trend has one session per corner ----------------
$lime = Join-Path 'C:\Users\peter\iRacingDeck\dash\data\review' 'toyotagr86_limerock 2019 gp 2026-12-03 20-13-55.json'
$limeJson = if (Test-Path $lime) { [IO.File]::ReadAllText($lime, [Text.Encoding]::UTF8).Trim() } else { & $read $fixR 'card-race.json' }
$prog = '{"car":"Toyota GR86","track":"Lime Rock Park","sessions":[{"date":' + ($now - 8 * $d) + ',"best":59.212,"avg5":59.604},{"date":' + ($now - 3 * $d) + ',"best":58.902,"avg5":59.311},{"date":' + ($now - 47 * $m) + ',"best":58.571,"avg5":58.866}],' +
  '"corners":[{"n":3,"label":"Uphill","lost":[0.41],"dates":[' + ($now - 47 * $m) + ']},{"n":1,"label":"Big Bend","lost":[0.2],"dates":[' + ($now - 47 * $m) + ']}],"irating":[]}'
Copy-Item -Force (Join-Path $fixR 'map-stub.js') "$tmp\app\lib\map.js"
$shellR = & $read $fixR 'card-shell.html'
$fxR = "'lime': " + $limeJson + ",`n'progress': " + $prog
$pg = $shellR.Replace('/*FX*/', $fxR).Replace('/*SETUP*/', "window.__setup = { fx: 'lime', online: true, opts: {} };").Replace('<!--RUN-->', '').Replace('Sat 14 Nov', 'THU 3 DEC')
[IO.File]::WriteAllText("$tmp\app\review-race.html", $pg, $utf8)
Show 'review-race.html' 'review-race' 2000

# ---------------- PROGRESS on its own (four sessions; the trend of the review's corners) ----------------
$shellP = & $read $fixR 'progress-shell.html'
$pg = $shellP.Replace('/*FX*/', "four: $(& $read $fixR 'progress-four.json'), lime: $prog").Replace('<!--RUN-->', '')
[IO.File]::WriteAllText("$tmp\app\progress.html", $pg, $utf8)
Show 'progress.html' 'progress' 1200 '#four'
# Lime Rock: the review's corner (Turn 1 here) has one session's loss: the TIME LOST block repeated the card (and said TREND NEXT SESSION)
Show 'progress.html' 'progress-onesession' 1200 '#lime'

# ---------------- LAPS: lap 1 iRacing gave no time (the chip and the line under it) ----------------
Copy-Item -Force (Join-Path $App 'lib\map.js') "$tmp\app\lib\map.js"
Copy-Item (Join-Path $fixL 'make-pwb.js') "$tmp\app\make-pwb.js"
$fxL = 'two: ' + (& $read $fixL 'review-two.json') + ', one: ' + (& $read $fixL 'review-one.json') + ', ever: ' + (& $read $fixL 'review-ever.json') +
  ', nolap: ' + (& $read $fixL 'review-nolap.json') + ', working: ' + (& $read $fixL 'review-working.json') + ', corners: ' + (& $read $fixL 'corners.json')
$outline = [IO.File]::ReadAllText((Join-Path $root 'dash\maps\t127-roadatlanta-full.json'), [Text.Encoding]::UTF8).Trim()
$shellL = (& $read $fixL 'shell.html').Replace('/*OUTLINE*/ null', $outline)
$setupL = "window.__fx.two.laps[0].whyCode = 'no-time'; window.__fx.two.laps[0].why = 'iRacing gave it no time'; window.__state = 'two'; window.__opts = { lap: 1 };"
$pg = $shellL.Replace('/*FX*/', $fxL).Replace('/*SETUP*/', $setupL).Replace('<!--RUN-->', '')
[IO.File]::WriteAllText("$tmp\app\laps.html", $pg, $utf8)
Show 'laps.html' 'laps' 2500
$setupL2 = "window.__state = 'two'; window.__opts = {};"
$pg = $shellL.Replace('/*FX*/', $fxL).Replace('/*SETUP*/', $setupL2).Replace('<!--RUN-->', '')
[IO.File]::WriteAllText("$tmp\app\laps2.html", $pg, $utf8)
Show 'laps2.html' 'laps-flying' 2500

# ---------------- RIG: the AC screen (COMFORT: cool, 72 °F, fan auto) ----------------
$shellG = & $read $fixG 'rig-shell.html'
$fxG = (@('perf-12nov', 'perf-smooth', 'perf-processing') | ForEach-Object { "'$_': " + (& $read $fixG "$_.json") }) -join ",`n"
$pg = $shellG.Replace('/*FX*/', $fxG).Replace('/*SETUP*/', "window.__setup = { state: 'ready', perf: 'perf-smooth', online: true, opts: {} };").Replace('Sat 14 Nov', 'THU 3 DEC').Replace('<!--RUN-->', "<script>setTimeout(() => { const b = document.querySelector('.acopen'); if (b) b.click(); }, 900);</script>")
[IO.File]::WriteAllText("$tmp\app\rig-ac.html", $pg, $utf8)
Show 'rig-ac.html' 'rig-ac' 1800

# ---------------- HOME: 23 minutes before a race he owns (irdash's pick: practise that car there) ----------------
$shellH = & $read $fixH 'shell.html'
$homeJson = & $read $fixH 'home.json'; $stateJson = (& $read $fixH 'state.json').Replace('"pick":{"mode":"again","car":"Toyota GR86","track":"Road Atlanta"', '"pick":{"mode":"race","car":"Toyota GR86","track":"Road America"')
$libJson = & $read $fixH 'library.json'
$t = [DateTimeOffset]::FromUnixTimeMilliseconds($now + 23 * $m).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$off = '{"loaded":true,"nextMine":true,"next":{"t":"' + $t + '","series":"GR86 Cup","track":"Road America","layout":"Full Course","car":"Toyota GR86","his":true},"days":[]}'
$fx = 'official: ' + $off + ', library: ' + $libJson + ', home: ' + $homeJson + ', state: ' + $stateJson
$run = "<script type=""module"">import { Clock } from './lib/clock.js'; Clock.now = () => new Date(window.__now);</script>"
$pg = $shellH.Replace('/*FX*/', $fx).Replace('/*SETUP*/', "window.__now0 = window.__now = $now;").Replace('<!--RUN-->', $run).Replace('<span>Sat 14 Nov</span>', '<span>THU 3 DEC</span>')
[IO.File]::WriteAllText("$tmp\app\home-hour.html", $pg, $utf8)
Show 'home-hour.html' 'home-hour' 2000

# ---------------- RACES: ALL picked, a race on YouTube ----------------
. (Join-Path $root 'tests\tools\races-v2-fixture.ps1')
New-Item -ItemType Directory -Force "$tmp\thumbs" | Out-Null
New-RacesThumbs "$tmp\thumbs"
$stub = Get-RacesStub
$src = [IO.File]::ReadAllText((Join-Path "$tmp\app" 'index.html'))
$base = '<base href="file:///' + ("$tmp\app" -replace '\\', '/') + '/">'
$pg = $src.Replace('<head>', '<head>' + $base + $stub).Replace('</body>', "<script>setTimeout(() => { const b = document.querySelector('.tab[data-tab=""all""]'); if (b) b.click(); }, 700);</script></body>")
[IO.File]::WriteAllText("$tmp\app\races-p3.html", $pg, $utf8)
Show 'races-p3.html' 'races' 2200 ('?page=races&intro=0&thumbs=' + [uri]::EscapeDataString('file:///' + ("$tmp\thumbs\" -replace '\\', '/')))

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
$written | ForEach-Object { "  wrote $_" }
