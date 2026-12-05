# race-page-test.ps1 - offline: THE RACE SCREEN, version 3 (docs\rework\1000x\PLAN.md section 2; dash\www\v2\race.html, race.css,
# dash\www\app\pages\race.js, dash\www\app\lib\format.js) and the switch that puts it over every page (dash\www\app\shell.js).
# Headless Chrome only; the pretend irdash on 8311 (never 8199).
#   1. every state from fixtures (tests\fixtures\race\*.json, the PLAN 3 contract, written by tests\tools\race-fixture-gen.ps1): one picture
#      each in tests\shots\rework\race-<state>.png; nothing under 24 px, nothing outside 1920 x 1080, no text cut or out of its zone,
#      tabular digits on every number; the zones where PLAN 2 puts them
#   2. cadence: with every gap, interval and the delta moving 20x faster than real, every digit may change on a draw, but no text changes
#      more than 4 times in a second and never twice inside one draw (no flicker between two values)
#   3. the standings columns (P, number, name, chip, LAST, GAP, INT), purple/green, +1L, class headers; the relative's seven rows and F3
#      colours; the sectors row; the strip's lap counter and TO GO; the fuel chip's states; places gained; the window round YOU in a big
#      field; the ▲/▼ mark after a move; chips as black letters on a fill; plates plain in one class, class colours in multiclass
#   5. on the 12 Nov replay through the pretend irdash at 20x: requests besides the stream at most 1 a second
#   6. the switch: rig.driving true -> the race screen covers HOME; 5 s after it ends HOME is back; ?race=1 shows it directly
#   powershell -ExecutionPolicy Bypass -File tests\race-page-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $root 'tests\tools'
. (Join-Path $tools 'cdp-lib.ps1')
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$fxDir = Join-Path $root 'tests\fixtures\race'
$page = 'file:///' + ((Join-Path $root 'dash\www\v2\race.html') -replace '\\', '/')
'RACE SCREEN test (1000x, version 3)'

$fx = @{}
foreach ($f in Get-ChildItem $fxDir -Filter *.json) { $fx[$f.BaseName] = [IO.File]::ReadAllText($f.FullName) }
$fxJs = '{' + (($fx.Keys | Sort-Object | ForEach-Object { '"' + $_ + '":' + $fx[$_] }) -join ',') + '}'
$stub = [IO.File]::ReadAllText((Join-Path $tools 'race-stub.js'), [Text.Encoding]::UTF8)
$stub = $stub.Replace('__FX__', $fxJs).Replace('__OUTLINE__', ('file:///' + ((Join-Path $root 'dash\maps\t127-roadatlanta-full.json') -replace '\\', '/')))

function Open-Page() {
  $null = Cdp 'Page.navigate' @{ url = 'about:blank' }; Start-Sleep -Milliseconds 200
  $null = Cdp 'Page.navigate' @{ url = $page }
  for ($i = 0; $i -lt 40; $i++) { Start-Sleep -Milliseconds 100; if ((Cdp-Eval '!!(window.RacePage && RacePage.eSlots.length > 30 && RacePage.bSlots.length === 7)') -eq $true) { return } }
  throw 'race.html did not start'
}
function Show($name, $sess = 'session-single', $run = '{}') {
  Open-Page
  $null = Cdp-Eval "__push({ session: __fx['$sess'], race: __fx['race-$name'], rig: { driving: true } }); __run($run); 1"
  Start-Sleep -Milliseconds 1100
  return Cdp-Json '__look()'
}
function Shot($state) { $p = Join-Path $shots "race-$state.png"; Cdp-Shot $p; ok "picture tests\shots\rework\race-$state.png" (Test-Path $p) }
# W28-C (findings-pass-24 item 4): the interval the page shows for his row and the rows right next to him in his class: the relative's
# live figure (that car's rel gap minus the gap of the car ahead of it, both on the relative on his lap), else the board's int
function LiveInts($f) {
  $m = @{}; $g = @{}; $me = @($f.board | Where-Object { $_.me })[0]; if (-not $me) { return $m }
  foreach ($x in @($f.rel)) { if ($x.me) { $g[[int]$x.idx] = 0.0 } elseif ($x.lap -eq 0 -and $null -ne $x.gap) { $g[[int]$x.idx] = [double]$x.gap } }
  if (-not $g.ContainsKey([int]$me.idx)) { return $m }
  $by = @{}; foreach ($b in @($f.board)) { if ([string]$b.cls -eq [string]$me.cls) { $by[[int]$b.cp] = $b } }
  foreach ($cp in ([int]$me.cp - 1), [int]$me.cp, ([int]$me.cp + 1)) {
    $c = $by[$cp]; $a = $by[$cp - 1]
    if (-not $c -or -not $a -or -not $g.ContainsKey([int]$c.idx) -or -not $g.ContainsKey([int]$a.idx) -or $c.down -ne $a.down) { continue }
    $v = [math]::Round($g[[int]$c.idx] - $g[[int]$a.idx], 3); if ($v -ge 0) { $m[[int]$c.idx] = $v }
  }
  return $m
}
function IntOf($f, $row) { $L = LiveInts $f; if ($row -and $L.ContainsKey([int]$row.idx)) { return $L[[int]$row.idx] }; return $row.int }
function Common($state, $l) {
  ok "$state : nothing on screen under 24 px" ($l.small.Count -eq 0) ($l.small -join '; ')
  ok "$state : nothing outside 1920 x 1080, nothing cut or out of its zone" ($l.out.Count -eq 0 -and $l.clip.Count -eq 0) (($l.out + $l.clip) -join '; ')
  ok "$state : every number in tabular digits" ($l.prop.Count -eq 0) ($l.prop -join '; ')
}
function Fx($name) { return ($fx[$name] | ConvertFrom-Json) }
$M = [string][char]0x2212; $dash = [string][char]0x2013
function G([double]$s) { $a = [math]::Round([math]::Abs($s), 3); if ($a -eq 0) { return ([string][char]0xB1 + '0.000') }; return $(if ($s -lt 0) { $M } else { '+' }) + $a.ToString('0.000', [Globalization.CultureInfo]::InvariantCulture) }
function T([double]$s) { $m = [math]::Floor($s / 60); $r = $s - 60 * $m; if ($m -eq 0) { return $r.ToString('0.000', [Globalization.CultureInfo]::InvariantCulture) }; return "$m`:" + $r.ToString('00.000', [Globalization.CultureInfo]::InvariantCulture) }

$pret = $null
function Get-J($u) { try { Invoke-RestMethod -Uri $u -TimeoutSec 5 } catch { $null } }
function Push-Part($part, $json) { $null = Get-J ("http://localhost:8312/__push?part=$part&json=" + [uri]::EscapeDataString($json)) }
$driveOn = '{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'; $driveOff = '{"driving":false,"sessionOn":true,"simRunning":true,"online":true}'
try {
  Cdp-Open 'about:blank' -Extra @('--allow-file-access-from-files')      # the map is an ES module (lib/map.js): file:// needs this
  $null = Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = $stub }

  # ------------------------------------------------------------------ 1 + 3. every state from fixtures
  Section '1. every state from the fixtures, with 3. what each zone says'
  $l = Show 'green'
  $g = Fx 'race-green'
  Common 'green' $l
  ok "green: the zones sit where PLAN 2 puts them (A 24,24,1872,96 / B 24,136,912,312 / C 24,464,912,336 / D 24,816,912,240 / E 952,136,944,920)" `
    ($l.boxes.A -eq '24,24,1872,96' -and $l.boxes.B -eq '24,136,912,312' -and $l.boxes.C -eq '24,464,912,336' -and $l.boxes.D -eq '24,816,912,240' -and $l.boxes.E -eq '952,136,944,920') ($l.boxes | ConvertTo-Json -Compress)
  ok "3. strip: P4 in gold, /19 (R7 item 15: the form of Fmt.result) in --ink-2, no class in one class ($($l.A.pos) $($l.A.of) '$($l.A.cls)')" ($l.A.pos -eq 'P4' -and $l.A.posColor -eq $l.tok.gold -and $l.A.of -eq '/19' -and $l.A.ofColor -eq $l.tok.ink2 -and $l.A.cls -eq '')
  ok "3. strip: the lap counter LAP 31/52 with the lap number at 56 px ($($l.A.lap), $($l.A.lapNumFs) px)" ($l.A.lap -eq 'LAP 31/52' -and $l.A.lapNumFs -eq 56)
  ok "3. strip: places gained since the start (grid 7, P4: ▲3 in green, beside the position) ($($l.A.gain))" ($l.A.gain -eq ([string][char]0x25B2 + '3') -and $l.A.gainColor -eq $l.tok.gain)
  ok "3. strip: incidents INC 4x / 17, no box, not amber (critique 9) ($($l.A.inc), border $($l.A.incBorder))" ($l.A.inc -eq 'INC 4x / 17' -and -not $l.A.incNear -and $l.A.incBorder -eq '0px' -and $l.A.incNumColor -eq $l.tok.ink)
  ok "3. fuel: FUEL 55.0 LAPS 23.8 / 22 (two label/value pairs, R6 I16; laps of fuel against laps to go), plain when enough ($($l.A.fuel))" ($l.A.fuel -eq 'FUEL 55.0 LAPS 23.8 / 22' -and $l.A.fuelLastColor -eq $l.tok.ink)
  ok "3. strip: no elapsed clock any more ($($l.texts.Substring(0, [math]::Min(160, $l.texts.Length))))" ($l.texts -notmatch '1:02:33')
  # B: the relative
  $vis = @($l.B | Where-Object { -not $_.hidden })
  ok "3. relative: seven rows of 44 px, YOU gold in the middle one ($(($vis | ForEach-Object { $_.p + ' ' + $_.pl }) -join ' | '))" ($vis.Count -eq 7 -and @($vis | Where-Object { $_.h -eq 44 }).Count -eq 7 -and $l.B[3].cls -match '\bme\b' -and $l.B[3].pColor -eq $l.tok.gold -and $l.B[3].nmColor -eq $l.tok.gold)
  $rel = @($g.rel)
  $relOk = $true; for ($i = 0; $i -lt 7; $i++) { $want = $rel[$i]; $got = $l.B[$i]; if ($got.p -ne ('P' + $want.p) -or $got.pl -ne ('#' + $want.num) -or $got.nm -ne $want.name -or $got.lt -ne (T $want.last) -or ($i -ne 3 -and $got.gp -ne (G $want.gap))) { $relOk = $false } }
  ok "3. relative: P, number, name, LAST m:ss.mmm and the live signed gap in thousandths, from irdash's rel ($(($l.B | ForEach-Object { $_.gp }) -join ' '))" $relOk
  ok "3. relative: negative ahead, positive behind" ($l.B[0].gp.StartsWith($M) -and $l.B[2].gp.StartsWith($M) -and $l.B[4].gp.StartsWith('+'))
  $blue = @($l.B | Where-Object { $_.cls -match 'behind' })
  ok "3. relative F3 (R7 item 12): the cars a lap down on him in blue on the position, the plate and the name only; LAST and the gap keep their own colours ($(($blue | ForEach-Object { $_.pl + ' lt ' + $_.ltColor + ' gp ' + $_.gpColor }) -join ' | '))" ($blue.Count -eq 2 -and @($blue | Where-Object { $_.pColor -ne $l.tok.behind -or $_.nmColor -ne $l.tok.behind -or $_.plColor -ne $l.tok.behind -or $_.gpColor -ne $l.tok.ink -or ($_.ltColor -ne $l.tok.ink -and $_.ltColor -ne $l.tok.green -and $_.ltColor -ne $l.tok.purple) }).Count -eq 0)
  $lapE = @($l.rows | Where-Object { $_.pl -eq '#61' -or $_.pl -eq '#64' })
  ok "R7 item 12: the same two cars in the standings: blue on the position, the plate and the name, LAST / GAP / INT not ($(($lapE | ForEach-Object { $_.pl + ' ' + $_.pColor + ' ' + $_.ltColor + ' ' + $_.gpColor }) -join ' | '))" ($lapE.Count -eq 2 -and @($lapE | Where-Object { $_.cls -notmatch '\blapdn\b' -or $_.pColor -ne $l.tok.behind -or $_.nmColor -ne $l.tok.behind -or $_.plColor -ne $l.tok.behind -or $_.gpColor -ne $l.tok.ink -or $_.ivColor -ne $l.tok.ink -or $_.ltColor -eq $l.tok.behind }).Count -eq 0 -and @($l.rows | Where-Object { $_.cls -match '\b(lapup|lapdn)\b' }).Count -eq 2)
  ok "3. relative F3: same-lap cars plain ink / ink-2 ($($l.B[0].pColor) $($l.B[0].nmColor))" ($l.B[0].pColor -eq $l.tok.ink -and $l.B[0].nmColor -eq $l.tok.ink2)
  # C: the map gets one object per car
  ok "C: the map has every car, each with its number, YOU once, the class leader once ($($l.C.cars) cars, $($l.C.numbered) numbered)" ($l.C.map -eq 'ready' -and $l.C.canvas -and $l.C.cars -eq 19 -and $l.C.numbered -eq 19 -and $l.C.me -eq 1 -and $l.C.lead -eq 1)
  ok "C: the car ahead and the car behind on track (the relative's neighbours) marked for their rings (ahead P$($l.C.ahead), behind P$($l.C.behind))" (($l.C.ahead -join ',') -eq [string]$rel[2].p -and ($l.C.behind -join ',') -eq [string]$rel[4].p)
  ok "C: lap tint from the relative (a lap down: P$($l.C.lapDown -join ' P'))" ((($l.C.lapDown | Sort-Object) -join ',') -eq ((@($g.board | Where-Object { $_.num -eq '61' -or $_.num -eq '64' } | ForEach-Object { [string]$_.p }) | Sort-Object) -join ','))
  ok "C: the map box is 912 x 336 ($($l.C.w) x $($l.C.h))" ($l.C.w -eq 912 -and $l.C.h -eq 336)
  # D: delta, LAST/BEST, sectors, lap clock
  ok "3. D: the delta to the session best in thousandths, 96 px, green ($($l.D.num) $($l.D.ref), $($l.D.numFs) px)" ($l.D.num -eq ($M + '0.342') -and $l.D.ref -eq 'Best' -and $l.D.numFs -eq 96 -and $l.D.numColor -eq $l.tok.gain -and $l.D.bar)
  ok "3. D: LAST and BEST m:ss.mmm; the last lap is his best: green ($($l.D.last) / $($l.D.best))" ($l.D.last -eq (T $g.lap.last) -and $l.D.best -eq (T $g.lap.best) -and $l.D.lastColor -eq $l.tok.green)
  $sec = @($l.D.sec)
  ok "3. D: the sectors row S1-S4: S1 purple (class best), S2 green (his best), S3 S4 still to come; under a crossed sector its delta to his best; P5 (findings-pass-5 item 8): one to come shows his best grey IN the number slot and nothing under it ($(($sec | ForEach-Object { $_.l + ' ' + $_.v + ' (' + $_.last + ')' }) -join '  '))" `
    ($sec.Count -eq 4 -and $sec[0].l -eq 'S1' -and $sec[0].v -eq (T $g.sectors.cur[0]) -and $sec[0].vColor -eq $l.tok.purple -and $sec[1].vColor -eq $l.tok.green -and $sec[2].v -eq (T $g.sectors.best[2]) -and $sec[3].v -eq (T $g.sectors.best[3]) -and $sec[2].vColor -eq $l.tok.ink3 -and $sec[2].last -eq '' -and $sec[3].last -eq '' -and $sec[0].last -eq (G ($g.sectors.cur[0] - $g.sectors.best[0])) -and $sec[0].subColor -eq $l.tok.gain)
  ok "3. D: the running lap clock m:ss.m ($($l.D.clk))" ($l.D.clk -match '^\d:\d\d\.\d$')
  # E: the standings
  $cars = @($l.rows | Where-Object { $_.cls -match '^row( me)?' -and $_.cls -notmatch 'head|gap|ghost|empty' })
  $head = @($l.rows | Where-Object { $_.cls -match '\bhead\b' })
  ok "3. E: every car (19) under one header with the column labels, no cut in a field of 24 or fewer ($($head[0].p) | $($head[0].lt) $($head[0].gp) $($head[0].iv))" ($cars.Count -eq 19 -and $head.Count -eq 1 -and $head[0].p -eq 'TEST CAR' -and $head[0].lt -eq 'Last' -and @($l.rows | Where-Object { $_.cls -match '\bgap\b' }).Count -eq 0)
  $bOk = $true; $bad = ''
  for ($i = 0; $i -lt 19; $i++) {
    $b = $g.board[$i]; $c = $cars[$i]
    $gp = $(if ($b.cp -eq 1) { 'LAP ' + [int]$g.lapNum } elseif ($b.down -ge 1) { '+' + $b.down + 'L' } else { G $b.gap })
    $iv = $(if ($b.cp -eq 1) { $dash } elseif ($i -gt 0 -and $b.down -gt $g.board[$i - 1].down) { '+' + ($b.down - $g.board[$i - 1].down) + 'L' } else { G (IntOf $g $b) })
    if ($c.p -ne [string]$b.cp -or $c.pl -ne ('#' + $b.num) -or $c.nm -ne $b.name -or $c.lt -ne (T $b.last) -or $c.gp -ne $gp -or $c.iv -ne $iv) { $bOk = $false; $bad += "[$i $($c.p) $($c.pl) $($c.nm) $($c.lt) $($c.gp) $($c.iv) want $gp $iv] " }
  }
  ok "3. E: the columns P, number, name, LAST, GAP to the class leader (+12.407 / +1L; the leader the lap he is on, LAP 31 under the strip's LAP 31, R8 item 4 and R9 item 3), INT to the car ahead, from irdash's board" $bOk $bad
  $pu = @($cars | Where-Object { $_.ltColor -eq $l.tok.purple }); $fast = @($g.board | Where-Object { $_.fast })[0]
  ok "3. E: purple on the class fastest lap only (#$($fast.num) $($fast.last)) ($(($pu | ForEach-Object { $_.pl }) -join ' '))" ($pu.Count -eq 1 -and $pu[0].pl -eq ('#' + $fast.num))
  $grWant = @($g.board | Where-Object { -not $_.fast -and $_.last -eq $_.best } | ForEach-Object { '#' + $_.num }) | Sort-Object
  $grGot = @($cars | Where-Object { $_.ltColor -eq $l.tok.green } | ForEach-Object { $_.pl }) | Sort-Object
  ok "3. E: green on a car's own best, plain ink otherwise ($($grGot -join ' '))" ((($grWant -join ',') -eq ($grGot -join ',')) -and @($cars | Where-Object { $_.ltColor -ne $l.tok.purple -and $_.ltColor -ne $l.tok.green -and $_.ltColor -ne $l.tok.ink }).Count -eq 0)
  $me = @($cars | Where-Object { $_.cls -match '\bme\b' })
  ok "3. E: YOU is the one gold row, at P4 like the strip ($($me.Count), P$($me[0].p))" ($me.Count -eq 1 -and $me[0].p -eq '4' -and $me[0].pColor -eq $l.tok.gold -and $me[0].nmColor -eq $l.tok.gold)
  ok "3. E: one class: plain number plates (--raise, ink digits), no class colour ($($cars[0].plBg) $($cars[0].plColor))" ($cars[0].plBg -eq $l.tok.raise -and $cars[0].plColor -eq $l.tok.ink)
  ok "3. E: 19 cars: 44 px rows (decision 4), the first header 44 px too, nothing past the bottom ($($cars[0].h) px, header $($head[0].h) px, last row ends at $($l.rows[-1].bottom))" ($cars[0].h -eq 44 -and $head[0].h -eq 44 -and $l.rows[-1].bottom -le 1056)
  # PLAN 2 puts D and E down to y 1056 (every car of a 24-car field with no cut), so the key message's place is no longer kept clear
  "  info the key message's place (x 540-1380, y 1012-1070) has under it: $($l.km -join ', ')"
  ok "green: the page asked irdash for nothing but the map's one /trackmap ($($l.req) other, $($l.mapReq) map)" ($l.req -eq 0 -and $l.mapReq -eq 1)
  ok "green: its own connection would ask for the race set ('$($l.set)')" ($l.set -eq 'race')
  # polish R4 (PLAN 7, critique-race.md): the header grid, the map's position labels, FL, the YOU row, baselines
  $c1 = $cars[1]
  ok "R4 5. header LAST sits over the lap-time column, GAP over the gaps, INT over the intervals (right edges, 2 px: LAST $($head[0].ltR)/$($c1.ltR), GAP $($head[0].gpR)/$($c1.gpR), INT $($head[0].ivR)/$($c1.ivR))" `
    ([math]::Abs($head[0].ltR - $c1.ltR) -le 2 -and [math]::Abs($head[0].gpR - $c1.gpR) -le 2 -and [math]::Abs($head[0].ivR - $c1.ivR) -le 2)
  ok "R4 22. the standings' first header lines up with the relative's first row (tops $($head[0].top) / $($l.B[0].top))" ($head[0].top -eq $l.B[0].top)
  $lab = @($l.C.labels); $bad = @(); foreach ($x in $lab) { $b = @($g.board | Where-Object { $_.idx -eq $x.id })[0]; if ($x.num -ne [string]$b.p) { $bad += "$($x.id):$($x.num)/$($b.p)" } }
  ok "R4 1. the map labels are POSITIONS, the standings' first column (decision 1) ($(($lab | Sort-Object { [int]$_.num } | ForEach-Object { $_.num }) -join ' '))" ($lab.Count -eq 19 -and $bad.Count -eq 0) ($bad -join ' ')
  $fl = @($cars | Where-Object { $_.mk -eq 'FL' })
  ok "R4 13. a purple FL on the row holding the class's fastest lap (#$($fast.num)), one only ($(($fl | ForEach-Object { $_.pl }) -join ' '))" ($fl.Count -eq 1 -and $fl[0].pl -eq ('#' + $fast.num) -and $fl[0].mkColor -eq $l.tok.purple)
  $meBg = Cdp-Eval "getComputedStyle(document.querySelector('#eRows .row.me')).backgroundColor"
  $alpha = [double]([regex]::Match($meBg, ',\s*([\d.]+)\)$').Groups[1].Value)
  ok "R4 overlays 1: the player row wash is at most 20 % ($meBg)" ($alpha -gt 0 -and $alpha -le 0.2)
  ok "R4 overlays: YOU's relative gap cell holds the grey dash, not a hole ($($l.B[3].gp))" ($l.B[3].gp -eq $dash -and $l.B[3].gpColor -eq $l.tok.ink3)
  $bl = @($l.B | Where-Object { -not $_.hidden -and $_.cls -notmatch '\bme\b' } | ForEach-Object { [math]::Abs($_.ltBase - $_.gpBase) })
  ok "R4 overlays: the relative's gap sits on the lap time's baseline (worst $([math]::Round(($bl | Measure-Object -Maximum).Maximum, 1)) px)" (@($bl | Where-Object { $_ -gt 1 }).Count -eq 0)
  ok "R4 12. the leader's INT is the grey dash; his GAP his laps done in grey ($($cars[0].gp) $($cars[0].iv))" ($cars[0].iv -eq $dash -and $cars[0].ivColor -eq $l.tok.ink3 -and $cars[0].gp -match '^LAP \d+$' -and $cars[0].gpColor -eq $l.tok.ink3)
  ok "R4 2. the map fills its zone: $([math]::Round($l.C.view.fill[0] * 100)) % x $([math]::Round($l.C.view.fill[1] * 100)) % (85 % or more one way), turned $($l.C.view.ang) degrees" ([math]::Max($l.C.view.fill[0], $l.C.view.fill[1]) -ge 0.85)
  $rings = @($l.C.drawn | Where-Object { $_.ring }); $near = @($l.C.drawn | Where-Object { $_.ringOut })
  $tk = Cdp-Json "['ink','lap-behind','lap-ahead','chip-off'].map(k => getComputedStyle(document.documentElement).getPropertyValue('--' + k).trim())"
  # in this fixture the car ahead (#61) and behind (#64) on track are both a lap down: their one ring is the F3 blue, outside the plate
  ok "R4 14. one ring at most: the cars ahead and behind ringed outside the plate (here a lap down: blue), no dashed leader ring ($($near.Count) near: $(($near | ForEach-Object { $_.ring }) -join ' '), $($rings.Count) ringed)" `
    ($near.Count -eq 2 -and @($near | Where-Object { $_.ring -ne $tk[1] }).Count -eq 0 -and @($rings | Where-Object { $tk -notcontains $_.ring }).Count -eq 0)
  ok "green (W19-C): once a session is running the four panels show again" ((Cdp-Eval "(() => ['zB','zC','zD','zE'].every(i => getComputedStyle(document.getElementById(i)).visibility === 'visible'))()") -eq $true)
  Shot 'green'

  # fuel states
  foreach ($fs in 'short', 'save', 'restale') {
    $l = Show $fs; Common "fuel $fs" $l
    switch ($fs) {
      'short' { ok "3. fuel short (the window not open yet): the laps of fuel in red ($($l.A.fuel))" ($l.A.fuel -eq 'FUEL 22.4 LAPS 9.7 / 22' -and $l.A.fuelLastColor -eq $l.tok.loss)
        ok "3. short: a delta behind is red digits, never a filled block ($($l.D.num))" ($l.D.num -eq '+0.187' -and $l.D.numColor -eq $l.tok.loss)
        ok "3. short: last lap not his best: plain ink ($($l.D.last))" ($l.D.lastColor -eq $l.tok.ink) }
      'save' { ok "3. fuel save (within a lap): the laps of fuel in amber ($($l.A.fuel))" ($l.A.fuel -eq 'FUEL 49.9 LAPS 21.6 / 22' -and $l.A.fuelLastColor -eq $l.tok.amber) }
      'restale' { ok "3. after a refuel (fuel.stale): the old numbers, greyed ($($l.A.fuel))" ($l.A.fuel -eq 'FUEL 55.0 LAPS 23.8 / 22' -and $l.A.fuelCls -match 'restale' -and $l.A.fuelLastColor -eq $l.tok.ink3) }
    }
    Shot "fuel-$fs"
  }
  $l = Show 'measuring'; Common 'measuring' $l
  ok "3. fuel measuring: FUEL and the litres only ($($l.A.fuel))" ($l.A.fuel -eq 'FUEL 60.1')
  ok "3. measuring: lap 2, held the grid place: = in grey ($($l.A.lap) $($l.A.gain))" ($l.A.lap -eq 'LAP 2/52' -and $l.A.gain -eq '=' -and $l.A.gainColor -eq $l.tok.ink3)
  Shot 'fuel-measuring'

  # caution
  $l = Show 'caution'; Common 'caution' $l
  ok "caution: CAUTION in amber before the lap counter ($($l.A.lap))" ($l.A.lap -eq 'Caution · LAP 33/52' -and $l.raceCls -match 'caution')
  ok "caution: the incident chip turns amber within 3 of the limit ($($l.A.inc))" ($l.A.inc -eq 'INC 15x / 17' -and $l.A.incNear -and $l.A.incNumColor -eq $l.tok.amber)
  ok "3. fuel chip under caution when short: PIT and the litres to add, amber ($($l.A.fuel))" ($l.A.fuel -eq 'PIT · 24 L' -and $l.A.fuelCls -match '\bnow\b' -and $l.A.fuelLastColor -eq $l.tok.amber)
  # W28-A (item 2): caution laps have no delta; the hero is the interval to the car ahead (his board int), and D is not dimmed any more
  $cm = @((Fx 'race-caution').board | Where-Object { $_.me })[0]
  ok "caution: D has no delta, so its hero is the interval to the car ahead, not dimmed ($($l.D.op) $($l.D.num) $($l.D.ref))" ([double]$l.D.op -eq 1 -and $l.D.num -eq (G (-(IntOf (Fx 'race-caution') $cm))) -and $l.D.ref -eq 'Ahead')
  $pits = @($l.rows | Where-Object { $_.ch -eq 'PIT' } | ForEach-Object { $_.pl })
  ok "caution: PIT chips on the cars on pit road, black letters on amber ($($pits -join ' '))" ($pits.Count -eq 2 -and @($l.rows | Where-Object { $_.ch -eq 'PIT' })[0].chBg -eq $l.tok.chips.PIT -and @($l.rows | Where-Object { $_.ch -eq 'PIT' })[0].chColor -eq $l.tok.chipInk)
  $l = Show 'lap1'      # lap 1 before irdash has any gap: the board's intervals are all null, so the grey dash stays
  ok "R4 4. no delta and no interval either: a grey dash at 56 px, no BEST label, no bar (critique 4) ($($l.D.deltaCls), $($l.D.numFs) px, label shown $($l.D.refShown))" ($l.D.deltaCls -match '\bnone\b' -and $l.D.numColor -eq (Cdp-Eval "(() => { const e = document.createElement('i'); e.style.color = 'var(--ink-4)'; document.body.appendChild(e); const c = getComputedStyle(e).color; e.remove(); return c; })()") -and $l.D.numFs -eq 56 -and -not $l.D.refShown -and -not $l.D.bar)
  $l = Show 'caution'
  $pr = @($l.rows | Where-Object { $_.ch -eq 'PIT' })[0]
  ok "R4 overlays 3: a car in the pit lane at half strength in the standings, its chip full ($($pr.op))" ([double]$pr.op -eq 0.5)
  Shot 'caution'

  # pit road: the limiter in the strip, PIT and the litres to add, the rejoin row
  foreach ($ps in 'pit', 'pit-rejoin', 'pit-rejoin-far', 'gallons') {
    $l = Show $ps; Common $ps $l
    $f = Fx "race-$ps"
    $lim = $(if ($f.pit.limiter) { 'LIMITER' } else { 'LIMITER OFF' })
    ok "$ps : the strip says the limiter ($($l.A.lim)) and PIT with the litres to add ($($l.A.fuel))" ($l.A.lim -eq $lim -and $l.A.fuel -eq $(if ($ps -eq 'gallons') { 'PIT · 6 GAL' } else { 'PIT · 21 L' }))
    $ghost = @($l.rows | Where-Object { $_.cls -match 'ghost' }); $flags = @($l.rows | ForEach-Object { $_.cls -match 'ghost' }); $i = [array]::IndexOf($flags, $true)
    $order = @($l.rows | ForEach-Object { if ($_.cls -match 'ghost') { 'R' } elseif ($_.cls -match 'head') { 'H' } else { $_.p } }) -join ' '
    switch ($ps) {
      'pit' { ok 'pit: no rejoin row before the pit loss is measured (rejoin null)' ($ghost.Count -eq 0) }
      'gallons' { ok 'gallons (units imperial): GAL' ($ghost.Count -eq 0) }
      'pit-rejoin' { ok "pit-rejoin: 'Rejoin P7' sits between P6 and P7 ($order)" ($ghost.Count -eq 1 -and $ghost[0].nm -eq 'Rejoin P7' -and $l.rows[$i + 1].p -eq '7' -and $l.rows[$i - 1].p -eq '6') }
      'pit-rejoin-far' { ok "pit-rejoin-far: all 19 cars and the rejoin row before P17 ($order)" ($ghost.Count -eq 1 -and $l.rows[$i + 1].p -eq '17' -and @($l.rows | Where-Object { $_.cls -notmatch 'head|ghost' }).Count -eq 19) }
    }
    ok "$ps : his own rows carry the PIT chip (relative and standings)" (@($l.rows | Where-Object { $_.cls -match '\bme\b' -and $_.ch -eq 'PIT' }).Count -eq 1 -and $l.B[3].ch -eq 'PIT')
    Shot $ps
  }

  # practice and qualifying: the same layout; the strip says the session and the time left
  $l = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 1214.5 }'; Common 'practice' $l
  ok "practice: the strip says PRACTICE and the time left, 20 MIN above ten minutes (R8 item 6: 20:14 read as the wall clock) ($($l.A.lap)), no places chip ($($l.A.gain))" ($l.A.lap -eq 'PRACTICE · 20 MIN' -and $l.A.gain -eq '')
  ok "practice: the fuel chip has the laps of fuel, plain ($($l.A.fuel))" ($l.A.fuel -eq 'FUEL 52.4 LAPS 22.7' -and $l.A.fuelLastColor -eq $l.tok.ink)
  ok "practice: the standings by best lap, gaps in thousandths ($(@($l.rows)[2].gp))" (@($l.rows)[2].gp -match '^\+\d+\.\d{3}$')
  $pf = Fx 'race-practice'; $pcars = @($l.rows | Where-Object { $_.cls -notmatch 'head' }); $ph = @($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0]
  $bOk = $true; for ($i = 0; $i -lt $pcars.Count; $i++) { if ($pcars[$i].lt -ne (T $pf.board[$i].best)) { $bOk = $false } }
  $ppu = @($pcars | Where-Object { $_.ltColor -eq $l.tok.purple }); $pgr = @($pcars | Where-Object { $_.ltColor -eq $l.tok.green })
  ok "R4 8. outside a race the column is BEST: every car's best lap, purple only on the fastest, no green ($($ph.lt): $($pcars[0].lt) $($pcars[1].lt) ...)" ($ph.lt -eq 'Best' -and $bOk -and $ppu.Count -eq 1 -and $ppu[0].p -eq '1' -and $pgr.Count -eq 0)
  ok "R4 8. the relative keeps LAST in practice (traffic is live) ($($l.B[0].lt))" ($l.B[0].lt -eq (T @($pf.rel)[0].last))
  Shot 'practice'
  $l = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 252 }'; Common 'qualifying' $l
  ok "qualifying: the strip shows the time left ($($l.A.lap); $($l.A.pos))" ($l.A.lap -eq 'QUALIFYING · 4:12' -and $l.A.pos -eq 'P3')
  Shot 'qualifying'

  # card R5: the first live picture (20:09, a GR86 practice at Lime Rock): lap colours, marks, order and signs, the header, the sectors
  Section 'R5. outside a race: no lap colours, no marks, best-lap order and signs, the car name, the sector against the old best'
  $mapLaps = "(() => { const d = (RacePage.map && RacePage.map.drawn) || []; return { n: d.length, lap: d.filter(x => x.lap).length, ring: d.filter(x => x.ring && !x.near && !x.off).length, mc: RacePage.mapCars.filter(c => c.lap).length }; })()"
  foreach ($cs in @(@('practice', '{ sessNum: 0, timeRemain: 1214.5 }'), @('qualifying', '{ sessNum: 1, timeRemain: 252 }'), @('practice-best', '{ sessNum: 0, timeRemain: 1214.5 }'))) {
    $l = Show $cs[0] 'session-single' $cs[1]; $ml = Cdp-Json $mapLaps; $rf = Fx ('race-' + $cs[0])
    $had = @($rf.rel | Where-Object { $_.lap -ne 0 }).Count
    $lapRows = @($l.B | Where-Object { $_.cls -match '\b(ahead|behind)\b' -or ($_.cls -notmatch '\bme\b' -and ($_.nmColor -eq $l.tok.loss -or $_.nmColor -eq $l.tok.cyan)) })
    ok "R5 1. $($cs[0]): no relative row in a lap colour though the part says lap +-1 on $had (an older irdash; irdash now sends 0) ($(($l.B | ForEach-Object { $_.cls }) -join ';'))" ($lapRows.Count -eq 0 -and ($had -ge 1 -or $cs[0] -eq 'qualifying'))
    ok "R5 1. $($cs[0]): no lap ring on the map: $($ml.n) dots, $($ml.lap) with a lap, $($ml.ring) rings besides ahead/behind/off, $($ml.mc) cars handed over with a lap" ($ml.n -ge 15 -and $ml.lap -eq 0 -and $ml.ring -eq 0 -and $ml.mc -eq 0 -and $l.C.lapUp.Count -eq 0 -and $l.C.lapDown.Count -eq 0)
  }
  $l = Show 'green'; $ml = Cdp-Json $mapLaps
  ok "R5 1. a race keeps the F3 colours: lapped rows blue in the relative ($(@($l.B | Where-Object { $_.cls -match 'behind' }).Count)), lapped cars ringed on the map ($($l.C.lapDown -join ' '))" (@($l.B | Where-Object { $_.cls -match '\bbehind\b' }).Count -ge 1 -and $l.C.lapDown.Count -ge 1 -and $ml.lap -ge 1)
  # 2. the marks: the same swap in practice (none) and in a race (shown)
  $swap = "(() => { const r = JSON.parse(JSON.stringify(data.state.race)); const a = r.board[7], b = r.board[8]; a.cp = 9; a.p = 9; b.cp = 8; b.p = 8; r.board[7] = b; r.board[8] = a; __push({ race: r }); return 1; })()"
  $null = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 1214.5 }'; $null = Cdp-Eval $swap; Start-Sleep -Milliseconds 600; $l = Cdp-Json '__look()'
  $mk = @($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' })
  ok "R5 2. practice: two cars swap places, no ▲/▼ mark (the order reshuffles every lap) ($(($mk | ForEach-Object { $_.p + $_.mk }) -join ' '))" ($mk.Count -eq 0 -and @($l.rows | Where-Object { $_.p -eq '8' })[0].nm -eq (Fx 'race-practice').board[8].name)
  $null = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 252 }'; $null = Cdp-Eval $swap; Start-Sleep -Milliseconds 600; $l = Cdp-Json '__look()'
  ok "R5 2. qualifying: the same, no mark" (@($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' }).Count -eq 0)
  # card R6 (I4): in a race only within 3 places of him (P4): the swap of P6 and P7
  $swapNear = $swap.Replace('board[7]', 'board[5]').Replace('board[8]', 'board[6]').Replace('a.cp = 9; a.p = 9; b.cp = 8; b.p = 8', 'a.cp = 7; a.p = 7; b.cp = 6; b.p = 6').Replace('r.board[7] = b; r.board[8] = a', 'r.board[5] = b; r.board[6] = a')
  $null = Show 'green'; $null = Cdp-Eval $swapNear; Start-Sleep -Milliseconds 600; $l = Cdp-Json '__look()'
  $mk = @($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' })
  ok "R5 2. a race: the same swap (P6 and P7, near him) shows ▲1 / ▼1 ($(($mk | ForEach-Object { $_.p + $_.mk }) -join ' '))" ($mk.Count -eq 2 -and ($mk | ForEach-Object { $_.mk }) -contains ([string][char]0x25B2 + '1') -and ($mk | ForEach-Object { $_.mk }) -contains ([string][char]0x25BC + '1'))
  # 3. order and signs: a car whose last lap (1:50.301, thrown out) beats its best (1:53.750), three cars with no lap
  $l = Show 'practice-best' 'session-single-gr86' '{ sessNum: 0, timeRemain: 1214.5 }'; Common 'practice-best' $l
  $bf = Fx 'race-practice-best'; $rows = @($l.rows | Where-Object { $_.cls -notmatch 'head' }); $hd = @($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0]
  $ordOk = $rows.Count -eq 19; for ($i = 0; $i -lt $rows.Count; $i++) { if ($rows[$i].p -ne [string]($i + 1) -or $rows[$i].nm -ne $bf.board[$i].name) { $ordOk = $false } }
  $neg = @($rows | Where-Object { $_.gp.StartsWith($M) -or $_.iv.StartsWith($M) })
  $ok3 = @($rows | Where-Object { $_.nm -eq 'Okafor' })[0]; $none = @($rows | Select-Object -Last 3)
  ok "R5 3. the order is iRacing's best-lap order, the no-lap cars last ($(($rows | ForEach-Object { $_.p + ' ' + $_.nm }) -join ', '))" ($ordOk -and @($none | Where-Object { $_.lt -eq $dash -and $_.gp -eq $dash -and $_.iv -eq $dash }).Count -eq 3)
  ok "R5 3. Okafor (last 1:50.301 thrown out, best 1:53.750) sits by his best: P$($ok3.p), BEST $($ok3.lt), GAP $($ok3.gp), INT $($ok3.iv)" ($ok3.p -eq '16' -and $ok3.lt -eq (T 113.75) -and $ok3.gp -eq (G 3.261) -and $ok3.iv -eq (G 0.978))
  ok "R5 3. no GAP or INT below zero anywhere outside a race ($($neg.Count) negative)" ($neg.Count -eq 0 -and @($rows | Where-Object { $_.gp -match '^\+' }).Count -eq 15)
  # 4. the header: one class of one car shows the car's name (the session's class name empty, the live case); a GT3 field of two cars its class
  ok "R5 4. one class, class name empty, every car a Toyota GR86: the header reads the car ($($hd.p)), never CLASS" ($hd.p -eq 'TOYOTA GR86' -and $l.texts -notmatch '\bCLASS\b')
  $l2 = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 1214.5 }'
  ok "R5 4. one class named GT3, every car 'Test car': the car's name ($(@($l2.rows | Where-Object { $_.cls -match '\bhead\b' })[0].p))" (@($l2.rows | Where-Object { $_.cls -match '\bhead\b' })[0].p -eq 'TEST CAR')
  Open-Page
  $null = Cdp-Eval "(() => { const s = JSON.parse(JSON.stringify(__fx['session-single'])); s.DriverInfo.Drivers.forEach((d, i) => { if (i % 2) { d.CarScreenName = 'Ferrari 296 GT3'; d.CarScreenNameShort = 'Ferrari 296'; } }); __push({ session: s, race: __fx['race-practice'] }); __run({ sessNum: 0 }); return 1; })()"
  Start-Sleep -Milliseconds 900; $l2 = Cdp-Json '__look()'
  ok "R5 4. one class of several cars: the class's name ($(@($l2.rows | Where-Object { $_.cls -match '\bhead\b' })[0].p))" (@($l2.rows | Where-Object { $_.cls -match '\bhead\b' })[0].p -eq 'GT3')
  # 5. the sectors: S1 just became his best (18.571; irdash's prev, his best before this lap, 18.658): -0.087 in green, not ±0.000
  $sec = @($l.D.sec)
  ok "R5 5. S1 against his best before this lap: $($sec[0].v) ($($sec[0].last)); S2 $($sec[1].v) ($($sec[1].last)); S3 to come: his best in the slot (P5) ($($sec[2].v), '$($sec[2].last)')" ($sec[0].v -eq '18.571' -and $sec[0].last -eq ($M + '0.087') -and $sec[0].subColor -eq $l.tok.gain -and $sec[1].last -eq '+0.063' -and $sec[2].v -eq (T 38.425) -and $sec[2].last -eq '')
  $null = Cdp-Eval "(() => { const r = JSON.parse(JSON.stringify(data.state.race)); r.sectors.prev = [null, null, null, null]; __push({ race: r }); return 1; })()"; Start-Sleep -Milliseconds 600; $l2 = Cdp-Json '__look()'
  ok "R5 5. no best before (his first timed sector): nothing under it, not ±0.000 ($($l2.D.sec[0].last))" ($l2.D.sec[0].last -eq '' -and $l2.D.sec[0].v -eq '18.571')
  $null = Show 'practice-best' 'session-single-gr86' '{ sessNum: 0, timeRemain: 1214.5 }'
  Shot 'practice-best'

  # a timed race: P5 (findings-pass-5 item 11, PLAN 1.5): LAP 12 · 22:10 · ~14 TO GO (the race clock m:ss, laps to go with the tilde); the PB delta
  $l = Show 'timed' 'session-single' '{ timeRemain: 1330 }'; Common 'timed' $l
  $tf = Fx 'race-timed'
  ok "3. P5 timed race: LAP 12 · 22:10 · ~n TO GO from irdash's toGo, 14 said once in the strip as LAPS (the fuel pair's / n) ($($l.A.lap) | $($l.A.fuel))" ($l.A.lap -eq ('LAP 12 · 22:10 · ~' + $tf.toGo + ' TO GO') -and ($l.A.fuel -match ('/ ' + $tf.toGo + '$')) -and ([regex]::Matches($l.A.lap, '\bLAPS\b')).Count -eq 0)
  ok "3. D: an all-time PB exists: the label says PB and the delta is to it ($($l.D.num) $($l.D.ref))" ($l.D.ref -eq 'PB' -and $l.D.num -eq (G $tf.lap.deltaPb))
  Shot 'timed'

  # positions unknown (grid, formation, early lap 1): P from the distance order, never the dash
  $l = Show 'unknown'; Common 'unknown' $l
  ok "3. positions not posted: the strip's P comes from irdash's distance order ($($l.A.pos))" ($l.A.pos -eq 'P7')
  $cars = @($l.rows | Where-Object { $_.cls -notmatch 'head' })
  ok "3. positions not posted: every row numbered 1-19, gaps the dash, the leader's cell his lap as the strip counts it (R9 item 3: $($cars[0].gp) under $($l.A.lap)) ($((@($cars | ForEach-Object { $_.p })) -join ' '))" ((@($cars | ForEach-Object { $_.p }) -join ',') -eq ((1..19) -join ',') -and $cars[0].gp -eq 'LAP 1' -and $l.A.lap -match '^LAP 1/' -and @($cars | Select-Object -Skip 1 | Where-Object { $_.gp -ne $dash }).Count -eq 0)
  ok "3. positions not posted: the relative still has live gaps from the track ($($l.B[2].gp))" ($l.B[2].gp -match "^$M\d\.\d{3}$" -and $l.B[3].p -eq 'P7')
  ok "3. no lap yet: LAST, BEST, the delta and every sector the dash" ($l.D.last -eq $dash -and $l.D.best -eq $dash -and $l.D.num -eq $dash -and @($l.D.sec | Where-Object { $_.v -ne $dash }).Count -eq 0)
  Shot 'unknown'

  # every status chip
  $l = Show 'chips'; Common 'chips' $l
  $want = @{ OUT = '#28'; OFF = '#31'; PIT = '#34'; TOW = '#40'; DC = '#55' }
  $chOk = $true; $why = ''
  foreach ($k in $want.Keys) { $r = @($l.rows | Where-Object { $_.ch -eq $k }); if ($r.Count -ne 1 -or $r[0].pl -ne $want[$k] -or $r[0].chBg -ne $l.tok.chips.$k -or $r[0].chColor -ne $l.tok.chipInk) { $chOk = $false; $why += "$k " } }
  ok "3. chips: PIT OUT TOW OFF DC each on its car, black letters on its own fill" $chOk $why
  ok "3. chips in the relative: OUT, OFF, PIT, TOW; the car in the pit lane at half strength, its chip full (overlays.md 3) ($(($l.B | ForEach-Object { $_.ch }) -join ','))" ((($l.B | ForEach-Object { $_.ch }) -join ',') -eq 'OUT,,OFF,,PIT,,TOW' -and [double]$l.B[4].op -eq 0.5 -and [double]$l.B[4].chOp -eq 1 -and $l.B[4].cls -match 'inpit')
  $outE = @($l.rows | Where-Object { $_.ch -eq 'OUT' })[0]
  ok "broadcast 16: an out-lap shows the dash, not the stale in-lap, in the relative and the standings ($($l.B[0].lt) | $($outE.lt))" ($l.B[0].lt -eq $dash -and $l.B[0].ltColor -eq $l.tok.ink3 -and $outE.lt -eq $dash -and $outE.ltColor -eq $l.tok.ink3)
  $cf = Fx 'race-chips'; $posOf = { param($n) [string](@($cf.board | Where-Object { $_.num -eq $n })[0].p) }
  ok "C: the map marks the pit-lane car (#34) and the off-track car (#31), and leaves the gone car off (pit P$($l.C.pit -join ','), off P$($l.C.off -join ','), $($l.C.cars) cars)" (($l.C.pit -join ',') -eq (& $posOf '34') -and ($l.C.off -join ',') -eq (& $posOf '31') -and $l.C.cars -eq 18)
  Shot 'chips'

  # multiclass: 3 classes, 24 cars
  $l = Show 'multiclass' 'session-multi3'; Common 'multiclass' $l
  $mf = Fx 'race-multiclass'
  $heads = @($l.rows | Where-Object { $_.cls -match '\bhead\b' } | ForEach-Object { $_.p })
  $cars = @($l.rows | Where-Object { $_.cls -notmatch 'head' })
  ok "3. multiclass: three class headers, every car of the 24, no cut ($($heads -join ' | '))" (($heads -join '|') -eq 'GTP|LMP2|GT3' -and $cars.Count -eq 24 -and @($l.rows | Where-Object { $_.cls -match '\bgap\b' }).Count -eq 0)
  ok "3. multiclass: rows of at least 34 px, all inside the zone ($($cars[0].h) px, ends $($l.rows[-1].bottom))" ($cars[0].h -ge 34 -and $l.rows[-1].bottom -le 1056)
  ok "3. multiclass: the strip leads with the class place, gold, of the class size, then the class plate, then OVERALL P17 small (critique 6) ($($l.A.pos) $($l.A.of) [$($l.A.clsPl)] OVERALL $($l.A.ovr)), places gained in his class ($($l.A.gain))" ($l.A.pos -eq ('P' + $mf.classPos) -and $l.A.posColor -eq $l.tok.gold -and $l.A.of -eq '/12' -and $l.A.clsPl -eq 'GT3' -and $l.A.clsPlBg -eq 'rgb(255, 88, 136)' -and $l.A.ovr -eq ('P' + $mf.pos) -and $l.A.gain -eq ([string][char]0x25B2 + '2'))
  ok "3. multiclass: number plates in the class colour (GTP plate $($cars[0].plBg))" ($cars[0].plBg -eq 'rgb(255, 218, 89)' -and $cars[0].plColor -eq $l.tok.chipInk)
  ok "3. multiclass: YOU hold the class fastest lap: LAST purple in D, the reference on the right is the PB the delta is against (critique 17), purple on the board ($($l.D.last) $($l.D.lastColor) | $($l.D.bestK) $($l.D.best))" ($l.D.lastColor -eq $l.tok.purple -and $l.D.bestK -eq 'PB' -and $l.D.best -eq (T $mf.lap.pb) -and @($cars | Where-Object { $_.cls -match '\bme\b' })[0].ltColor -eq $l.tok.purple)
  ok "3. multiclass: each class has its own purple ($(@($cars | Where-Object { $_.ltColor -eq $l.tok.purple }).Count))" (@($cars | Where-Object { $_.ltColor -eq $l.tok.purple }).Count -eq 3)
  $red = @($l.B | Where-Object { $_.cls -match '\bahead\b' }); $blue = @($l.B | Where-Object { $_.cls -match '\bbehind\b' })
  ok "3. relative F3 in multiclass: faster classes a lap up in red ($(($red | ForEach-Object { $_.pl }) -join ' ')), a lapped GT3 in blue ($(($blue | ForEach-Object { $_.pl }) -join ' '))" ($red.Count -ge 2 -and $red[0].pColor -eq $l.tok.ahead -and $red[0].nmColor -eq $l.tok.ahead -and $blue.Count -ge 1)
  # R7 item 12 (the lead's tightening): in the standings the lap colour only in his class; other classes' rows plain
  $gt3Idx = @($mf.board | Where-Object { $_.cls -eq 4083 } | ForEach-Object { '#' + $_.num })
  $lapRowsE = @($cars | Where-Object { $_.cls -match '\b(lapup|lapdn)\b' })
  $wantE = @($mf.board | Where-Object { $_.cls -eq 4083 -and -not $_.me -and $_.down -ge 1 } | ForEach-Object { '#' + $_.num }) | Sort-Object
  $otherCol = @($cars | Where-Object { $gt3Idx -notcontains $_.pl -and ($_.pColor -eq $l.tok.ahead -or $_.pColor -eq $l.tok.behind -or $_.nmColor -eq $l.tok.ahead -or $_.nmColor -eq $l.tok.behind) })
  ok "R7 item 12 multiclass standings: lap colour only on his class (lapped GT3 $((@($lapRowsE | ForEach-Object { $_.pl }) | Sort-Object) -join ' ')); GTP and LMP2 rows plain though a lap up ($($otherCol.Count) coloured); the relative still red on them ($($red.Count))" `
    ((((@($lapRowsE | ForEach-Object { $_.pl }) | Sort-Object) -join ',') -eq ($wantE -join ',')) -and $wantE.Count -ge 1 -and @($lapRowsE | Where-Object { $gt3Idx -notcontains $_.pl }).Count -eq 0 -and $otherCol.Count -eq 0 -and @($lapRowsE | Where-Object { $_.pColor -ne $l.tok.behind }).Count -eq 0 -and $red.Count -ge 2)
  ok "3. multiclass: the PB delta ($($l.D.num) $($l.D.ref))" ($l.D.ref -eq 'PB' -and $l.D.num -eq (G $mf.lap.deltaPb))
  ok "C: red / blue tint for the map from the relative (up $($l.C.lapUp -join ','), down $($l.C.lapDown -join ','))" ($l.C.lapUp.Count -ge 2 -and $l.C.lapDown.Count -ge 1)
  $mrel = @($mf.rel); $bad = @()
  for ($i = 0; $i -lt $mrel.Count; $i++) { $b = @($mf.board | Where-Object { $_.idx -eq $mrel[$i].idx })[0]; if ($l.B[$i].p -ne ('P' + $b.cp)) { $bad += "$($l.B[$i].p)/$($b.cp)" } }
  ok "R4 7. multiclass relative: class positions on class-coloured plates (decision 6) ($(($l.B | ForEach-Object { $_.p + ' ' + $_.pl }) -join ' | '))" ($bad.Count -eq 0 -and $l.B[1].plBg -eq 'rgb(255, 218, 89)') ($bad -join ' ')
  $lab = @($l.C.labels); $bad = @(); foreach ($x in $lab) { $b = @($mf.board | Where-Object { $_.idx -eq $x.id })[0]; if ($x.num -ne [string]$b.cp) { $bad += "$($x.id):$($x.num)/$($b.cp)" } }
  ok "R4 1. multiclass map labels are class positions ($($lab.Count) cars)" ($lab.Count -eq 24 -and $bad.Count -eq 0) ($bad -join ' ')
  $mh = @($l.rows | Where-Object { $_.cls -match '\bhead\b' })
  ok "R4 15. class headers name the class only, 24 px --ink-2; column labels once, over the first class ($(($mh | ForEach-Object { $_.p + ':' + $_.lt }) -join ' | '))" ($mh[0].lt -eq 'Last' -and $mh[1].lt -eq '' -and $mh[2].lt -eq '' -and $mh[0].pColor -eq $l.tok.ink2 -and $mh[0].pFs -eq 24)
  $fl = @($cars | Where-Object { $_.mk -eq 'FL' })
  ok "R4 13. multiclass: one FL per class ($(($fl | ForEach-Object { $_.pl }) -join ' '))" ($fl.Count -eq 3)
  ok "R4 23. multiclass 24 cars and 3 headers: rows of 34 px with a 28 px P (decision 4's 36 px does not fit three headers) ($($cars[0].h) px, P $($cars[0].pFs) px)" ($cars[0].h -eq 34 -and $cars[0].pFs -eq 28)
  Shot 'multiclass'
  $l = Show 'pit-rejoin-multi' 'session-multi'; Common 'pit-rejoin-multi' $l
  $flags = @($l.rows | ForEach-Object { $_.cls -match 'ghost' }); $i = [array]::IndexOf($flags, $true)
  ok "multiclass on pit road: two headers, the rejoin row before class P10 in his class ($(@($l.rows | ForEach-Object { if ($_.cls -match 'ghost') { 'R' } elseif ($_.cls -match 'head') { 'H' } else { $_.p } }) -join ' '))" ($i -gt 0 -and $l.rows[$i + 1].p -eq '10' -and @($l.rows | Where-Object { $_.cls -match '\bhead\b' }).Count -eq 2)
  ok "multiclass on pit road: fewer relative rows when nobody is there (3 ahead, YOU, 1 behind) ($(@($l.B | Where-Object { -not $_.hidden }).Count))" (@($l.B | Where-Object { -not $_.hidden }).Count -eq 5 -and $l.B[3].cls -match '\bme\b')
  Shot 'pit-rejoin-multi'

  # a field too big for the zone: 40 cars in one class, YOU P30: the leader pinned, an 8 px gap, a window round YOU at 40 px
  Section '3. a big field, a move'
  Open-Page
  $null = Cdp-Eval @'
(() => { const s = JSON.parse(JSON.stringify(__fx['session-single'])), r = JSON.parse(JSON.stringify(__fx['race-green'])), d = s.DriverInfo.Drivers, b = [];
  for (let i = 19; i < 40; i++) d.splice(i, 0, Object.assign({}, d[0], { CarIdx: String(i + 1), UserName: 'Driver Number' + i, CarNumber: String(100 + i) }));
  d.forEach(x => { if (x.CarIsPaceCar === '1') x.CarIdx = '63'; });
  for (let k = 0; k < 40; k++) { const idx = k === 29 ? 2 : k < 2 ? k : k + 1; b.push({ idx: idx, p: k + 1, cp: k + 1, num: String(idx === 2 ? 3 : 100 + k), name: idx === 2 ? 'Adamis' : 'Car' + k, cls: 4083, chip: null, down: 0, gap: k * 1.234, int: k ? 1.234 : null, last: 111.1 + k / 100, best: 110.9, fast: k === 0, me: idx === 2 }); }
  r.board = b; r.pos = 30; r.of = 40; r.classPos = 30; r.classOf = 40;
  __push({ session: s, race: r }); __run({}); return 1; })()
'@
  Start-Sleep -Milliseconds 900
  $l = Cdp-Json '__look()'; Common 'big field' $l
  $cars = @($l.rows | Where-Object { $_.cls -notmatch 'head|gap' })
  $ps = @($cars | ForEach-Object { $_.p }) -join ' '
  ok "3. 40 cars: P1 pinned, an 8 px gap (no '···'), then a window round YOU P30 at 36 px ($ps)" ($cars[0].p -eq '1' -and $l.rows[2].cls -match '\bgap\b' -and $l.rows[2].h -eq 8 -and ($cars | Where-Object { $_.cls -match '\bme\b' }).p -eq '30' -and $cars[1].h -eq 36 -and $l.texts -notmatch [regex]::Escape('···') -and $l.rows[-1].bottom -le 1056)
  Shot 'big-field'
  # a move: two cars swap; the one that gained shows ▲1 in green for 3 s, the other ▼1 in red; no sliding
  # P31 and P32 (in the window round YOU) swap
  $null = Cdp-Eval "(() => { const r = JSON.parse(JSON.stringify(data.state.race)); const a = r.board[30], b = r.board[31]; a.cp = 32; a.p = 32; b.cp = 31; b.p = 31; r.board[30] = b; r.board[31] = a; __push({ race: r }); return 1; })()"
  Start-Sleep -Milliseconds 600
  $l = Cdp-Json '__look()'
  $up = @($l.rows | Where-Object { $_.mk -eq ([string][char]0x25B2 + '1') }); $dn = @($l.rows | Where-Object { $_.mk -eq ([string][char]0x25BC + '1') })
  ok "3. a swap: the car that gained shows ▲1 at P31, the other ▼1 at P32, both arrows in the ink (R6 I4), the rows already in their new order" ($up.Count -eq 1 -and $up[0].p -eq '31' -and $up[0].nm -eq 'Car31' -and $up[0].mkColor -eq $l.tok.ink -and $dn.Count -eq 1 -and $dn[0].p -eq '32' -and $dn[0].mkColor -eq $l.tok.ink)
  Start-Sleep -Milliseconds 3000
  $l = Cdp-Json '__look()'
  ok '3. the marks go after 3 s (only the FL mark is left)' (@($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' }).Count -eq 0)

  # polish R4: 24 cars in one class at 36 px (decision 4), a long name condensed, never cut
  Section 'R4. 24 cars, a long name, the label ranking, the glide, stale gaps'
  Open-Page
  $null = Cdp-Eval @'
(() => { const s = JSON.parse(JSON.stringify(__fx['session-single'])), r = JSON.parse(JSON.stringify(__fx['race-green'])), d = s.DriverInfo.Drivers, b = [];
  for (let i = 19; i < 24; i++) d.splice(i, 0, Object.assign({}, d[0], { CarIdx: String(i + 1), UserName: 'Driver Number' + i, CarNumber: String(100 + i) }));
  d.forEach(x => { if (x.CarIsPaceCar === '1') x.CarIdx = '63'; });
  for (let k = 0; k < 24; k++) { const idx = k === 9 ? 2 : k < 2 ? k : k + 1; b.push({ idx: idx, p: k + 1, cp: k + 1, num: String(idx === 2 ? 3 : 100 + k), name: idx === 2 ? 'Adamis' : k === 5 ? 'Featherstonehaugh' : 'Car' + k, cls: 4083, chip: null, down: 0, gap: k * 1.234, int: k ? 1.234 : null, last: 111.1 + k / 100, best: 110.9, fast: k === 0, me: idx === 2 }); }
  r.board = b; r.pos = 10; r.of = 24; r.classPos = 10; r.classOf = 24;
  __push({ session: s, race: r }); __run({}); return 1; })()
'@
  Start-Sleep -Milliseconds 900
  $l = Cdp-Json '__look()'; Common '24 cars' $l
  $cars = @($l.rows | Where-Object { $_.cls -notmatch 'head|gap' })
  ok "R4 decision 4: 24 cars in one class: every car at 36 px with 30 px digits, no gap, inside the zone ($($cars.Count) cars, $($cars[0].h) px, P $($cars[0].pFs) px, LAST $($cars[0].ltFs) px, ends $($l.rows[-1].bottom))" `
    ($cars.Count -eq 24 -and @($cars | Where-Object { $_.h -ne 36 }).Count -eq 0 -and $cars[0].pFs -eq 30 -and $cars[0].ltFs -eq 30 -and @($l.rows | Where-Object { $_.cls -match '\bgap\b' }).Count -eq 0 -and $l.rows[-1].bottom -le 1056)
  $long = @($cars | Where-Object { $_.nm -like 'Featherston*' })[0]
  ok "R4 overlays 13: a long name is condensed, never an ellipsis ('$($long.nm)', condensed $($long.cond))" ($long -and $long.cond -and $long.nm -notmatch '…')
  Shot '24-cars'

  # the label ranking (critique 3): a pack round Peter; a plate that cannot show 85 % of its face is a plain dot; Peter and the cars
  # either side of him are never demoted; no plate shows less than 85 %
  $rk = (Cdp-Eval @'
(async () => {
  const M = RacePage.map; RacePage.map = null;                        // the page stops feeding the map; this test feeds it
  const L = [{ id: 2, p: 0.400, num: '10', pos: 10, color: '', me: true }, { id: 3, p: 0.4012, num: '9', pos: 9, color: '', near: 'ahead' }, { id: 4, p: 0.3990, num: '11', pos: 11, color: '', near: 'behind' }];
  for (let i = 0; i < 12; i++) L.push({ id: 10 + i, p: 0.4003 + (i % 6) * 0.0004 - (i >= 6 ? 0.0018 : 0), num: String(12 + i), pos: 12 + i, color: '' });
  L.push({ id: 40, p: 0.8, num: '1', pos: 1, color: '', lead: true });
  M.cars(L); await new Promise(r => setTimeout(r, 120));
  const d = M.drawn, shows = d.map((a, i) => { let hid = 0; for (let j = i + 1; j < d.length; j++) { const b = d[j]; if (a.plain || b.plain) continue;
    const ox = Math.min(a.x + a.faceW / 2, b.x + b.faceW / 2) - Math.max(a.x - a.faceW / 2, b.x - b.faceW / 2), oy = Math.min(a.y + a.faceH / 2, b.y + b.faceH / 2) - Math.max(a.y - a.faceH / 2, b.y - b.faceH / 2);
    if (ox > 0 && oy > 0) hid += ox * oy; } return a.plain ? 1 : 1 - hid / (a.faceW * a.faceH); });
  window.__mapM = M;
  return JSON.stringify({ n: d.length, plain: d.filter(x => x.plain).map(x => x.num), plainR: d.filter(x => x.plain).map(x => x.rank), top: d.filter(x => !x.plain && [2, 3, 4].includes(x.id)).length,
    least: Math.min.apply(null, shows.filter((v, i) => !d[i].plain)), plainW: d.filter(x => x.plain).map(x => Math.round(x.faceW)),
    badW: d.filter(x => x.plain && Math.round(x.faceW) !== (x.why === 'far' ? 10 : 14)).map(x => x.num), far: d.filter(x => x.why === 'far').map(x => x.num) });
})()
'@) | ConvertFrom-Json
  # card R9 (findings-pass-4 item 13): one class, so the cars more than 3 places from him (P14-P23) are 10 px far dots; the rest of the
  # demoted ones 14 px
  ok "R4 3. a pack of 15 round him: the plates that cannot show 85 % of their face become plain dots (no number), 14 px; R9: P14-P23 10 px far dots ($($rk.plain.Count) plain: $($rk.plain -join ' '), $($rk.plainW -join ' ') px)" ($rk.n -eq 16 -and $rk.plain.Count -ge 1 -and $rk.badW.Count -eq 0 -and (@($rk.far | Sort-Object { [int]$_ }) -join ',') -eq ((14..23) -join ','))
  ok "R4 3. Peter and the cars either side of him keep their numbers; demoted ones rank after them ($($rk.top) of 3 numbered, demoted ranks $($rk.plainR -join ','))" ($rk.top -eq 3 -and @($rk.plainR | Where-Object { $_ -lt 2 }).Count -eq 0)
  ok "R4 3. every numbered plate shows at least 85 % of its face (least $([math]::Round($rk.least * 100)) %)" ($rk.least -ge 0.85 - 1e-6)
  Cdp-Shot (Join-Path $shots 'race-r4-pack.png'); ok 'picture tests\shots\rework\race-r4-pack.png' $true

  # the glide (decision 5): two calls 250 ms apart; at the midpoint the dot is between the two places
  $gl = (Cdp-Eval @'
(async () => {
  const M = window.__mapM, car = p => [{ id: 7, p: p, num: '5', pos: 5, color: '' }, { id: 2, p: 0.9, num: '10', pos: 10, color: '', me: true }];
  M.cars(car(0.200)); await new Promise(r => setTimeout(r, 250));
  M.cars(car(0.212)); const t0 = performance.now(); await new Promise(r => setTimeout(r, 125));
  await new Promise(r => requestAnimationFrame(() => r()));
  const mid = M.drawn.find(x => x.id === 7), at = performance.now() - t0;
  await new Promise(r => setTimeout(r, 300));
  const end = M.drawn.find(x => x.id === 7), a = M.where(0.200), b = M.where(0.212);
  return JSON.stringify({ midP: mid.p, endP: end.p, at: Math.round(at), x: mid.bx, y: mid.by, ax: a[0], ay: a[1], bx: b[0], by: b[1], frames: M.frames });
})()
'@) | ConvertFrom-Json
  $between = ($gl.x - $gl.ax) * ($gl.x - $gl.bx) -le 0 -or ($gl.y - $gl.ay) * ($gl.y - $gl.by) -le 0
  ok "R4 decision 5: two pushes 250 ms apart: at the midpoint ($($gl.at) ms) the dot is between them (lap $([math]::Round($gl.midP, 4)) between 0.2 and 0.212; x $([math]::Round($gl.x)) between $([math]::Round($gl.ax)) and $([math]::Round($gl.bx)))" `
    ($gl.midP -gt 0.2005 -and $gl.midP -lt 0.2115 -and $between)
  ok "R4 decision 5: then it settles on the new place ($([math]::Round($gl.endP, 4)))" ([math]::Abs($gl.endP - 0.212) -lt 1e-6)

  # a stale estimate dims (broadcast.md 12, 30): the race part stops coming for over 2 s while frames still do: the gaps grey
  Open-Page
  $null = Cdp-Eval "__push({ session: __fx['session-single'], race: __fx['race-green'] }); __run({ hold: true }); 1"
  Start-Sleep -Milliseconds 600
  $l0 = Cdp-Json '__look()'
  Start-Sleep -Milliseconds 2200
  $l = Cdp-Json '__look()'
  ok "R4 broadcast 12: fresh gaps are ink; a race part older than 2 s greys the gaps (relative $($l0.B[0].gpColor) -> $($l.B[0].gpColor), standings $($l0.rows[2].gpColor) -> $($l.rows[2].gpColor))" `
    ($l0.raceCls -notmatch '\bold\b' -and $l0.B[0].gpColor -eq $l.tok.ink -and $l.raceCls -match '\bold\b' -and $l.B[0].gpColor -eq $l.tok.ink3 -and $l.rows[2].gpColor -eq $l.tok.ink3 -and $l.rows[2].ivColor -eq $l.tok.ink3)

  # ------------------------------------------------------------------ card R6: phases, penalties, marks, strip pairs, the new fixtures
  Section 'R6. phases (grid, formation, lap 1, final lap, finished), penalties, the marks, the 3-car and 60-car fields'
  $pen = "(() => { const e = document.getElementById('aPen'), m = document.getElementById('aLim'), cs = getComputedStyle(e); return { t: e.textContent, vis: !e.hidden && cs.display !== 'none', bg: cs.backgroundColor, c: cs.color, h: Math.round(e.getBoundingClientRect().height), w: Math.round(e.getBoundingClientRect().width), fw: cs.fontWeight, top: Math.round(e.getBoundingClientRect().top), bottom: Math.round(e.getBoundingClientRect().bottom), lapHidden: document.getElementById('aLap').hidden || getComputedStyle(document.getElementById('aLap')).display === 'none', lapX: Math.round(document.getElementById('aLap').getBoundingClientRect().left), x: Math.round(e.getBoundingClientRect().left), fs: parseFloat(cs.fontSize), mh: parseFloat(getComputedStyle(m).height), fuelHidden: document.getElementById('aFuel').hidden }; })()"
  $edit = { param($js) $null = Cdp-Eval "(() => { const r = JSON.parse(JSON.stringify(data.state.race)); $js; __push({ race: r }); return 1; })()"; Start-Sleep -Milliseconds 700; Cdp-Json '__look()' }
  $cars = { param($l) @($l.rows | Where-Object { $_.cls -match '^row' -and $_.cls -notmatch 'head|gap|ghost|empty' }) }
  # the grid and the parade (I3, N3)
  $l = Show 'grid' 'session-single' '{ timeRemain: 42 }'; Common 'grid' $l
  $gc = & $cars $l
  ok "R6 I3/N3 grid: the strip says GRID and GREEN 0:42 from the session clock, the position from the distance order ($($l.A.pos) $($l.A.of) | $($l.A.lap))" ($l.A.lap -eq 'GRID GREEN 0:42' -and $l.A.pos -eq 'P7' -and $l.A.of -eq '/19')
  # card R9 (findings-pass-4 item 14): the relative's gap slot holds each car's QUAL time there (R8 11 below)
  ok "R6 I3 grid: no gaps in the standings (every GAP and INT the dash), no distances in the relative (R9: QUAL times), no lap clock ($(@($gc | Where-Object { $_.gp -ne $dash -or $_.iv -ne $dash }).Count) rows with a gap; rel $($l.B[0].gp) $($l.B[0].gpColor); clock $($l.D.clk))" `
    (@($gc | Where-Object { $_.gp -ne $dash -or $_.iv -ne $dash }).Count -eq 0 -and $gc.Count -eq 19 -and @($l.B | Where-Object { -not $_.hidden -and $_.gp -match "^[+$M]\d+\.\d{3}$" }).Count -eq 0 -and $l.raceCls -match 'ph-grid' -and $l.D.clk -eq '')
  $myQ = @((Fx 'race-grid').board | Where-Object { $_.me })[0].q
  ok "P5 (findings-pass-5 item 12) grid: his own relative row shows his QUAL time ($($l.B[3].p) $($l.B[3].gp))" ($l.B[3].cls -match '\bme\b' -and $l.B[3].gp -eq (T $myQ))
  Shot 'r6-grid'
  $l = Show 'grid' 'session-single' '{}'
  ok "R6 N3 grid with no usable session clock (iRacing's unlimited): GRID alone ($($l.A.lap))" ($l.A.lap -eq 'GRID')
  $l = Show 'formation' 'session-single' '{ timeRemain: 95 }'; Common 'formation' $l
  ok "R6 I3/N3 formation: FORMATION and GREEN 1:35 ($($l.A.lap))" ($l.A.lap -eq 'FORMATION GREEN 1:35' -and $l.raceCls -match 'ph-formation')
  Shot 'r6-formation'
  # lap 1 (I4: no marks until the leader has finished lap 1)
  $l = Show 'lap1'; Common 'lap1' $l
  ok "R6 lap 1: LAP 1/52, the delta the dash, gaps the dash ($($l.A.lap) | $($l.D.num))" ($l.A.lap -eq 'LAP 1/52' -and $l.D.num -eq $dash)
  Shot 'r6-lap1'
  $swap56 = "const a = r.board[5], b = r.board[6]; a.cp = 7; a.p = 7; b.cp = 6; b.p = 6; r.board[5] = b; r.board[6] = a"
  $l = & $edit $swap56
  ok "R6 I4 lap 1 (the class leader has 0 laps done): a swap next to him shows no mark ($(@($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' }).Count))" (@($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' }).Count -eq 0)
  $null = Cdp-Eval "(() => { const r = JSON.parse(JSON.stringify(data.state.race)); r._track.forEach(c => { c[1] += 1; }); r.lapNum = 2; __push({ race: r }); __run({}); return 1; })()"; Start-Sleep -Milliseconds 600
  $l = & $edit $swap56
  $mk = @($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' })
  ok "R6 I4 the leader has finished lap 1: the same swap marks both cars, arrows in the ink ($(($mk | ForEach-Object { $_.p + $_.mk }) -join ' '))" ($mk.Count -eq 2 -and @($mk | Where-Object { $_.mkColor -ne $l.tok.ink }).Count -eq 0)
  # I4: within 3 places of him only; never for a pit move
  $l = Show 'green'; Start-Sleep -Milliseconds 300
  $l = & $edit "const a = r.board[9], b = r.board[10]; a.cp = 11; a.p = 11; b.cp = 10; b.p = 10; r.board[9] = b; r.board[10] = a"
  ok "R6 I4 a swap of P10 and P11 (6 places behind him): no mark ($(@($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' }).Count))" (@($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' }).Count -eq 0)
  $l = Show 'green'; Start-Sleep -Milliseconds 300
  $l = & $edit "const a = r.board[4], b = r.board[5]; a.chip = 'PIT'; a.cp = 6; a.p = 6; b.cp = 5; b.p = 5; r.board[4] = b; r.board[5] = a"
  ok "R6 I4 P5 dives into the pits and P6 goes by: no mark on either ($(($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' } | ForEach-Object { $_.p + $_.mk }) -join ' '))" (@($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' }).Count -eq 0)
  $l = Show 'green'; Start-Sleep -Milliseconds 300
  $l = & $edit "r.board[5].chip = 'OUT'"
  $l = & $edit "const a = r.board[4], b = r.board[5]; a.cp = 6; a.p = 6; b.cp = 5; b.p = 5; r.board[4] = b; r.board[5] = a"
  $outRow = @($l.rows | Where-Object { $_.ch -eq 'OUT' })
  ok "R6 I4 a car on its out-lap moves up: no mark on it ($($outRow.Count) OUT row, mark '$($outRow[0].mk)')" ($outRow.Count -eq 1 -and $outRow[0].p -eq '5' -and (-not $outRow[0].mk -or $outRow[0].mk -eq 'FL'))
  # the final lap, the capped lap, an irdash from before R6
  $l = Show 'final' 'session-single' '{ flags: 2 }'; Common 'final' $l
  ok "R6 I3 the white flag: FINAL LAP in the strip ($($l.A.lap)); fuel still shown ($($l.A.fuel))" ($l.A.lap -eq 'FINAL LAP' -and $l.A.fuel -eq 'FUEL 55.0 LAPS 23.8 / 1')
  Shot 'r6-final'
  $l = & $edit "r.phase = 'green'; r.lapNum = 53"
  ok "R6 I3 the lap never past the race's laps (lap 53 of 52 reads $($l.A.lap))" ($l.A.lap -eq 'LAP 52/52')
  $l = & $edit "delete r.phase; delete r.pen; r.lapNum = 52"
  ok "R6 an irdash without phase: his last lap of a lap race still says FINAL LAP ($($l.A.lap))" ($l.A.lap -eq 'FINAL LAP')
  $l = Show 'green'
  ok "R6 an irdash without phase, mid-race: the old look ($($l.A.lap))" ($l.A.lap -eq 'LAP 31/52' -and $l.raceCls -notmatch 'ph-')
  # the finish (I3, N4)
  $l = Show 'finished' 'session-single' '{ flags: 1 }'; Common 'finished' $l
  $fz = Fx 'race-finished'; $meB = @($fz.board | Where-Object { $_.me })[0]; $p = Cdp-Json $pen
  ok "R6 I3 finished: FINISHED in the strip, the position P4 stays gold, the fuel gone ($($l.A.lap) | $($l.A.pos))" ($l.A.lap -eq 'FINISHED' -and $l.A.pos -eq 'P4' -and $l.A.posColor -eq $l.tok.gold -and $p.fuelHidden)
  $dsec = Cdp-Eval "document.getElementById('dSec').textContent.replace(/\s+/g, ' ').trim()"
  $fwords = @($l.texts -split ' \| ' | Where-Object { $_ -ceq 'FINISHED' })
  ok "R6 N4 zone D: the gap to the winner 96 px in the ink ($($l.D.num) $($l.D.ref)); R7 item 11: no finish line under it ('$dsec'), FINISHED said once on the screen ($($fwords.Count)), the right label PB (his best is his PB here) ($($l.D.bestK) $($l.D.best))" `
    ($l.D.num -eq (G $meB.gap) -and $l.D.ref -eq 'Gap to winner' -and $l.D.numFs -eq 96 -and $l.D.numColor -eq $l.tok.ink -and -not $l.D.bar -and $dsec -eq '' -and $fwords.Count -eq 1 -and $l.D.bestK -eq 'PB' -and $l.D.best -eq (T $fz.lap.best))
  $null = & $edit "r.lap.pb = r.lap.best - 0.5"; $l2 = Cdp-Json '__look()'
  ok "R7 item 11: his best today not his PB: the right label says BEST ($($l2.D.bestK))" ($l2.D.bestK -eq 'Best')
  $null = & $edit "r.lap.pb = r.lap.best"; $l = Cdp-Json '__look()'
  $fc = & $cars $l; $head = @($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0]
  $gOk = $true; $gCol = $true
  foreach ($b in $fz.board) { $c = @($fc | Where-Object { $_.pl -eq ('#' + $b.num) })[0]; $d = [int]$b.g - [int]$b.cp; $w = $(if ($d -gt 0) { [string][char]0x25B2 + $d } elseif ($d -lt 0) { [string][char]0x25BC + (-$d) } else { '=' }); if (-not $c -or $c.iv -ne $w) { $gOk = $false }
    $wc = $(if ($d -gt 0) { $l.tok.gain } elseif ($d -lt 0) { $l.tok.loss } else { $l.tok.ink3 }); if ($c -and $c.ivColor -ne $wc) { $gCol = $false } }
  ok "R6 I3 finished: the standings' last column is the places won from the grid (header $($head.iv); $(($fc | Select-Object -First 5 | ForEach-Object { $_.p + ':' + $_.iv }) -join ' '))" ($head.iv -eq '+/-' -and $gOk)      # R9 (item 14): +/- over the arrows, not GRID
  ok "R7 item 21: the GRID column in result colours: ▲ --gain, ▼ --loss, = --ink-3 ($(($fc | Select-Object -First 4 | ForEach-Object { $_.iv + ' ' + $_.ivColor }) -join ' | '))" $gCol
  Shot 'r6-finished'
  $before = ($fc | ForEach-Object { $_.p + $_.nm + $_.gp + $_.ch }) -join ','
  $l = & $edit "r.board.forEach(b => { if (b.gap != null) b.gap += 3.21; b.chip = 'PIT'; })"
  $after = ((& $cars $l) | ForEach-Object { $_.p + $_.nm + $_.gp + $_.ch }) -join ','
  ok "R6 I3 the board frozen after his flag: new gaps and pit chips in the cool-down change nothing" ($before -eq $after)
  $l = & $edit "const a = r.board[5], b = r.board[6]; a.cp = 7; a.p = 7; b.cp = 6; b.p = 6; r.board[5] = b; r.board[6] = a"
  $fc2 = & $cars $l
  ok "R6 I3 a car behind him takes the flag at a new place: the frozen board follows that order (P6 $($fc2[5].nm), P7 $($fc2[6].nm)), still no ▲/▼ mark" ($fc2[5].nm -eq $fz.board[6].name -and $fc2[6].nm -eq $fz.board[5].name -and @($l.rows | Where-Object { $_.mk -and $_.mk -ne 'FL' }).Count -eq 0)
  $l = & $edit "r.phase = 'green'; r.lapNum = 30"
  ok "R6 back to racing (a new session): the delta panel and INT return ($($l.D.ref) | $(@($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0].iv))" ($l.D.ref -ne 'Gap to winner' -and @($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0].iv -eq 'Int')
  # penalties (I2): set, cleared, each kind, and the older irdash
  $lapX = (Cdp-Json $pen).lapX      # where the lap counter sits on a clean green (Show 'black' replaces the page)
  $l = Show 'black'; Common 'black' $l; $p = Cdp-Json $pen
  ok "R6 I2 his black flag: BLACK · PIT filled red, black letters ($($p.t), $($p.bg))" ($p.vis -and $p.t -eq ('BLACK ' + [char]0xB7 + ' PIT') -and $p.bg -eq $l.tok.chips.DC -and $p.c -eq $l.tok.chipInk)
  # card R9 (findings-pass-4 item 5, ergonomics.md 8 and 9): an alarm: at least 320 x 72 px, 40 px weight 700, inside the strip, and in the
  # lap counter's place (the counter hidden while it shows: one alert in one fixed place)
  ok "R9 5. the penalty chip is alarm size: $($p.w) x $($p.h) px (320 x 72 at least), $($p.fs) px weight $($p.fw), inside the strip ($($p.top)-$($p.bottom))" ($p.w -ge 320 -and $p.h -eq 72 -and $p.fs -eq 40 -and [int]$p.fw -eq 700 -and $p.top -ge 24 -and $p.bottom -le 120)
  ok "R9 5. while it shows the lap counter is gone and the chip sits where it was (counter hidden $($p.lapHidden), chip at x $($p.x), the counter at $lapX on green)" ($p.lapHidden -and [math]::Abs($p.x - $lapX) -le 40)
  Shot 'r6-black'
  Start-Sleep -Milliseconds 2500; $p = Cdp-Json $pen
  ok "R6 I2 the chip stays (3 s later, no 2 s flash) ($($p.t))" ($p.vis -and $p.t -eq ('BLACK ' + [char]0xB7 + ' PIT'))
  $null = & $edit "r.pen = 'repair'"; $p = Cdp-Json $pen
  ok "R6 I2 the meatball: REPAIR · PIT filled orange ($($p.t), $($p.bg))" ($p.vis -and $p.t -eq ('REPAIR ' + [char]0xB7 + ' PIT') -and $p.bg -eq $l.tok.chips.TOW)
  $null = & $edit "r.pen = 'dq'"; $p = Cdp-Json $pen
  ok "R6 I2 disqualified: DQ filled red ($($p.t), $($p.bg))" ($p.vis -and $p.t -eq 'DQ' -and $p.bg -eq $l.tok.chips.DC)
  $null = & $edit "r.pen = null; r.flags.raw = 268697604"; $p = Cdp-Json $pen
  ok "R6 I2 iRacing clears the flag: the chip goes, the lap counter is back (R9) ($($p.vis), counter hidden $($p.lapHidden))" (-not $p.vis -and -not $p.lapHidden)
  $null = & $edit "delete r.pen; r.flags.raw = 268697604 | 0x10000"; $p = Cdp-Json $pen
  ok "R6 I2 an irdash without pen: his SessionFlags in flags.raw still give BLACK · PIT ($($p.t))" ($p.vis -and $p.t -eq ('BLACK ' + [char]0xB7 + ' PIT'))
  $null = & $edit "delete r.pen; r.flags.raw = 268697604"; $p = Cdp-Json $pen
  ok "R6 I2 an irdash without pen, flag cleared: no chip" (-not $p.vis)
  # the 3-car field and the 60-car, 4-class field (I17)
  $l = Show 'three' 'session-three'; Common 'three' $l
  $vis = @($l.B | Where-Object { -not $_.hidden }); $tc = & $cars $l
  ok "R6 I17 three cars: the relative has the three rows (ahead, YOU, behind), the standings three cars, one class, no class plate ($(($vis | ForEach-Object { $_.p }) -join ' ') | $($tc.Count) | '$($l.A.cls)')" ($vis.Count -eq 3 -and @($vis | Where-Object { $_.cls -match '\bme\b' }).Count -eq 1 -and $tc.Count -eq 3 -and $l.A.cls -eq '' -and $l.A.pos -eq 'P2' -and $l.A.of -eq '/3')
  Shot 'r6-three'
  $l = Show 'sixty' 'session-multi4'; Common 'sixty' $l
  $sc = & $cars $l; $heads = @($l.rows | Where-Object { $_.cls -match '\bhead\b' })
  ok "R6 I17 sixty cars in four classes: four class headers, YOU in the window, nothing below the zone, seven relative rows, 60 map dots ($($heads.Count) heads, $($sc.Count) rows, last bottom $($l.rows[-1].bottom), map $($l.C.cars))" `
    ($heads.Count -eq 4 -and @($sc | Where-Object { $_.cls -match '\bme\b' }).Count -eq 1 -and $l.rows[-1].bottom -le 1056 -and @($l.B | Where-Object { -not $_.hidden }).Count -eq 7 -and $l.C.cars -eq 60 -and $l.A.pos -eq 'P8' -and $l.A.of -eq '/20')
  Shot 'r6-sixty'

  # ------------------------------------------------------------------ card R7: findings-live-2 items 5, 6, 13 and findings-next N1, N2, N5, N7, N11
  Section 'R7. rows that grow, the map numbers where he needs them, BEST HERE, TO BEAT, the pit call, the gap trend, the last five laps, the last stop'
  $drawn = "(() => { const d = (RacePage.map && RacePage.map.drawn) || []; return d.map(x => ({ id: x.id, num: x.num, plain: !!x.plain, why: x.why || '', me: !!x.me, near: x.near, fill: x.fill, w: Math.round(x.faceW), key: x.keyline || 0, x: x.x, y: x.y, fw: x.faceW, fh: x.faceH })); })()"
  # item 5: 12 cars -> 72 px rows in the xl look; 3 cars too; the relative keeps its 7 rows of 44 px
  $l = Show 'twelve' 'session-twelve'; Common 'twelve' $l
  $tw = & $cars $l; $c0 = $tw[1]
  $plate = Cdp-Json "(() => { const e = document.querySelectorAll('#eRows .row:not(.head) .pl')[1].getBoundingClientRect(); return [Math.round(e.width), Math.round(e.height)]; })()"
  ok "R7 item 5: 12 cars: every row 72 px in the xl look, 32 px names, 40 px positions, 72 x 48 plates, nothing past the zone ($($tw.Count) rows, $($c0.h) px, $(Cdp-Eval "document.getElementById('eRows').className"), name $($c0.fs) px, P $($c0.pFs) px, plate $($plate -join ' x '), ends $($l.rows[-1].bottom))" `
    ($tw.Count -eq 12 -and @($tw | Where-Object { $_.h -ne 72 }).Count -eq 0 -and (Cdp-Eval "document.getElementById('eRows').className") -eq 'xl' -and $c0.fs -eq 32 -and $c0.pFs -eq 40 -and $plate[0] -eq 72 -and $plate[1] -eq 48 -and $l.rows[-1].bottom -le 1056)
  ok "R7 item 5: the relative keeps seven rows of 44 px ($(@($l.B | Where-Object { -not $_.hidden -and $_.h -eq 44 }).Count))" (@($l.B | Where-Object { -not $_.hidden -and $_.h -eq 44 }).Count -eq 7)
  Shot 'r7-twelve'
  $l = Show 'three' 'session-three'
  ok "R7 item 5: 3 cars: 72 px rows ($(((& $cars $l) | ForEach-Object { $_.h }) -join ' '))" (@((& $cars $l) | Where-Object { $_.h -ne 72 }).Count -eq 0)
  $l = Show 'green'
  ok "R7 item 5: 19 cars unchanged: 44 px rows, the big look ($((& $cars $l)[0].h) px, $(Cdp-Eval "document.getElementById('eRows').className"))" ((& $cars $l)[0].h -eq 44 -and (Cdp-Eval "document.getElementById('eRows').className") -eq 'big')
  # item 6a: multiclass: his class numbered, the others 14 px plain dots in their class colour, a 2 px keyline
  $l = Show 'multiclass' 'session-multi3'; Start-Sleep -Milliseconds 300; $d = Cdp-Json $drawn; $mf = Fx 'race-multiclass'
  $gt3 = @($mf.board | Where-Object { $_.cls -eq 4083 } | ForEach-Object { $_.idx })
  $mine = @($d | Where-Object { $gt3 -contains $_.id }); $other = @($d | Where-Object { $gt3 -notcontains $_.id })
  ok "R7 item 6a: multiclass: only his class (GT3) carries numbers (numbered $(@($mine | Where-Object { -not $_.plain }).Count) of $($mine.Count) GT3; the overlap rule may make a plain dot), the other $($other.Count) are plain 14 px dots in their class colour with a 2 px keyline ($(($other | Select-Object -First 3 | ForEach-Object { $_.fill }) -join ' '))" `
    ($other.Count -eq 12 -and @($other | Where-Object { -not $_.plain -or $_.why -ne 'class' -or $_.w -ne 14 -or $_.key -ne 2 -or ($_.fill -ne '#ffda59' -and $_.fill -ne '#33ceff') }).Count -eq 0 -and @($mine | Where-Object { -not $_.plain }).Count -ge 9 -and @($mine | Where-Object { $_.plain -and $_.why -ne 'overlap' }).Count -eq 0)
  Shot 'r7-multiclass'
  # item 6b: no numbered plate covers more than 15 % of another (the 60-car field: a pack round him)
  $l = Show 'sixty' 'session-multi4'; Start-Sleep -Milliseconds 300; $d = Cdp-Json $drawn; $d = @($d | Where-Object { -not $_.plain }); $worst = 0
  for ($i = 0; $i -lt $d.Count; $i++) { for ($j = 0; $j -lt $d.Count; $j++) { if ($i -eq $j) { continue }; $a = $d[$i]; $b = $d[$j]
    $ox = [math]::Min($a.x + $a.fw / 2, $b.x + $b.fw / 2) - [math]::Max($a.x - $a.fw / 2, $b.x - $b.fw / 2); $oy = [math]::Min($a.y + $a.fh / 2, $b.y + $b.fh / 2) - [math]::Max($a.y - $a.fh / 2, $b.y - $b.fh / 2)
    if ($ox -gt 0 -and $oy -gt 0) { $f = $ox * $oy / ($b.fw * $b.fh); if ($f -gt $worst) { $worst = $f } } } }
  ok "R7 item 6b: the 60-car field: $($d.Count) numbered plates (his class), none covering more than 15 % of another (worst $([math]::Round($worst * 100, 1)) %)" ($d.Count -ge 10 -and $worst -le 0.15 + 1e-6)
  Shot 'r7-sixty'
  # items 6c and 13: on the grid only YOU and the cars either side carry numbers; zone D: BEST HERE and his PB here, sectors grey, no clock
  $l = Show 'grid' 'session-single' '{ timeRemain: 42 }'; Start-Sleep -Milliseconds 300; $d = Cdp-Json $drawn; $gf = Fx 'race-grid'
  $num = @($d | Where-Object { -not $_.plain })
  ok "R7 item 6c: on the grid only YOU and the cars directly ahead and behind are numbered ($(($num | ForEach-Object { $_.num + $(if ($_.me) { '*' } else { '' }) }) -join ' ')); $(@($d | Where-Object { $_.why -eq 'start' }).Count) plain dots" `
    ($num.Count -eq 3 -and @($num | Where-Object { $_.me }).Count -eq 1 -and @($num | Where-Object { $_.near -eq 'ahead' -or $_.near -eq 'behind' }).Count -eq 2 -and @($d | Where-Object { $_.why -eq 'start' }).Count -eq 16)
  ok "R7 item 13: on the grid zone D's hero is BEST HERE with his PB here, 56 px ink, no bar ($($l.D.num) $($l.D.ref), $($l.D.numFs) px)" ($l.D.ref -eq 'Best here' -and $l.D.num -eq (T $gf.lap.pb) -and $l.D.numFs -eq 56 -and $l.D.numColor -eq $l.tok.ink -and -not $l.D.bar)
  ok "R7 item 13: the sectors his best there in --ink-3 (none yet: the grey dash), the clock slot empty ('$($l.D.clk)')" ($l.D.clk -eq '' -and @($l.D.sec | Where-Object { $_.vColor -ne $l.tok.ink3 }).Count -eq 0 -and @($l.D.sec | Where-Object { $_.last -ne '' }).Count -eq 0)
  Shot 'r7-grid'
  $null = & $edit "r.sectors.best = [18.611, 30.402, 38.297, 23.705]"; $l = Cdp-Json '__look()'
  ok "R7 item 13: with best sectors: S1 $($l.D.sec[0].v) in --ink-3" ($l.D.sec[0].v -eq '18.611' -and $l.D.sec[0].vColor -eq $l.tok.ink3)
  $null = & $edit "r.lap.pb = null"; $l = Cdp-Json '__look()'
  ok "R7 item 13: no PB here: the grey dash, no label ($($l.D.num), label shown $($l.D.refShown))" ($l.D.num -eq $dash -and -not $l.D.refShown)
  $l = Show 'formation' 'session-single' '{ timeRemain: 95 }'; $d = Cdp-Json $drawn
  ok "R7 items 6c/13 formation: three numbers, BEST HERE ($(@($d | Where-Object { -not $_.plain }).Count), $($l.D.ref) $($l.D.num))" (@($d | Where-Object { -not $_.plain }).Count -eq 3 -and $l.D.ref -eq 'Best here')
  $l = Show 'green'; $d = Cdp-Json $drawn
  # card R9 (findings-pass-4 item 13): one class: numbers only on YOU (P4), the cars either side, within 3 places and the leader; the
  # rest 10 px far dots; the overlap rule may still demote one of the numbered ones (14 px)
  $num = @($d | Where-Object { -not $_.plain }); $wrongN = @($num | Where-Object { -not ($_.me -or $_.near -or [int]$_.num -eq 1 -or [math]::Abs([int]$_.num - 4) -le 3) })
  $far = @($d | Where-Object { $_.why -eq 'far' }); $wrongF = @($far | Where-Object { $_.near -or [int]$_.num -eq 1 -or [math]::Abs([int]$_.num - 4) -le 3 -or $_.w -ne 10 })
  ok "R9 13. green, one class: numbers on $(($num | ForEach-Object { $_.num }) -join ' ') (him, either side, within 3 places, the leader), $($far.Count) far 10 px dots, the rest overlap ($(@($d | Where-Object { $_.plain -and $_.why -ne 'far' -and $_.why -ne 'overlap' }).Count) other)" `
    ($wrongN.Count -eq 0 -and $wrongF.Count -eq 0 -and $far.Count -ge 9 -and @($d | Where-Object { $_.plain -and $_.why -ne 'far' -and $_.why -ne 'overlap' }).Count -eq 0 -and @($num | Where-Object { $_.me }).Count -eq 1)
  $tight = @(); for ($i = 0; $i -lt $num.Count; $i++) { for ($j = $i + 1; $j -lt $num.Count; $j++) { if ([math]::Sqrt([math]::Pow($num[$i].x - $num[$j].x, 2) + [math]::Pow($num[$i].y - $num[$j].y, 2)) -lt 36) { $tight += $num[$i].num + '/' + $num[$j].num } } }
  ok "R9 13. green: no two numbered discs closer than 36 px ($($tight -join ' '))" ($tight.Count -eq 0)
  # N5: TO BEAT in practice
  $l = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 1214.5 }'; $pf = Fx 'race-practice'
  $meP = @($pf.board | Where-Object { $_.me })[0]; $tgt = @($pf.board | Where-Object { $_.cp -eq $meP.cp - 1 })[0]
  $barCls = Cdp-Eval "document.getElementById('dBar').className"; $want = [double]$pf.lap.delta + [double]$pf.lap.best - [double]$tgt.best
  $sc = [double](Cdp-Eval "parseFloat(getComputedStyle(document.getElementById('dFill')).transform.split('(')[1])")
  ok "R7 N5 practice: the right side says TO BEAT with the best lap of the car one place ahead in his class (P$($tgt.cp) $($tgt.name)) ($($l.D.bestK) $($l.D.best)); the 96 px number stays on his best ($($l.D.num) $($l.D.ref))" ($l.D.bestK -eq 'To beat' -and $l.D.best -eq (T $tgt.best) -and $l.D.ref -eq 'Best' -and $l.D.num -eq (G $pf.lap.delta))
  ok "R7 N5: the bar is the delta to that lap ($([math]::Round($want, 3)) s: '$barCls', scale $([math]::Round($sc, 3)))" ($barCls -match '\btb\b' -and $(if ($want -lt 0) { $barCls -match 'ahead' } else { $barCls -notmatch 'ahead' }) -and [math]::Abs($sc - [math]::Min(1.0, [math]::Abs($want) / 2)) -lt 0.002)
  Shot 'r7-practice'
  $l = & $edit "r.board.forEach(b => { if (b.me) { b.cp = 1; } else if (b.cp < 7) b.cp += 1; })"
  ok "R7 N5: P1 in his class: nothing to beat, BEST as before ($($l.D.bestK))" ($l.D.bestK -eq 'Best')
  $l = Show 'green'
  ok "R7 N5: in a race no TO BEAT ($($l.D.bestK))" ($l.D.bestK -eq 'Best')
  # N2, N1, N7, N11: the long race with a pit call
  $l = Show 'pitcall'; Common 'pitcall' $l; $pc = Fx 'race-pitcall'
  $k = [array]::IndexOf(@($pc.fuel.window), 'green')
  ok "R7 N2: a stop needed: PIT LAP $([int]$pc.lapNum + $k) (the window's first green line) and +1 STOP (two stops) in place of the laps ($($l.A.fuel))" ($l.A.fuel -eq ('FUEL 22.4 PIT LAP ' + ([int]$pc.lapNum + $k) + ' +1 STOP'))
  $rel = @($pc.rel); $mi = 3
  # card R8 (findings-pass-3 item 5): LAST keeps lap times on every row; CATCH n L (gain) beside the car ahead, CAUGHT n L (loss) beside the
  # car behind while it closes; no /L rate anywhere
  $cxOf = { param($i) Cdp-Json "(() => { const e = document.querySelectorAll('#bRows .rr')[$i].querySelector('.cx'); return { t: e.textContent.replace(/\s+/g, ' ').trim(), c: getComputedStyle(e).color, k: e.querySelector('.k') ? getComputedStyle(e.querySelector('.k')).color : '', nmR: e.parentElement.querySelector('.nm').getBoundingClientRect().right, l: e.getBoundingClientRect().left, ltL: e.parentElement.querySelector('.lt').getBoundingClientRect().left, r: e.getBoundingClientRect().right }; })()" }
  $ca = & $cxOf 2; $cb = & $cxOf 4; $c1 = & $cxOf 1
  ok "R8 5. the car right ahead: LAST a lap time ($($l.B[2].lt)), CATCH $($rel[2].catch) L beside the name in the gain colour ('$($ca.t)' $($ca.c))" ($l.B[2].lt -eq (T $rel[2].last) -and $ca.t -eq ('CATCH ' + $rel[2].catch + ' L') -and $ca.c -eq $l.tok.gain -and $ca.k -eq $l.tok.gain -and $ca.l -ge $ca.nmR - 1 -and $ca.r -le $ca.ltL + 1)
  ok "R8 5. the car right behind closing: LAST a lap time ($($l.B[4].lt)), CAUGHT $($rel[4].catch) L in the loss colour ('$($cb.t)' $($cb.c))" ($l.B[4].lt -eq (T $rel[4].last) -and $cb.t -eq ('CAUGHT ' + $rel[4].catch + ' L') -and $cb.c -eq $l.tok.loss -and $cb.k -eq $l.tok.loss)
  ok "R8 5. every relative row's LAST is a lap time or the dash, no /L rate on the screen; the other rows carry no mark ($(($l.B | Where-Object { -not $_.hidden } | ForEach-Object { $_.lt }) -join ' '); '$($c1.t)')" (@($l.B | Where-Object { -not $_.hidden -and $_.lt -ne $dash -and $_.lt -notmatch '^(\d:)?\d{1,2}\.\d{3}$' }).Count -eq 0 -and $l.texts -notmatch '/L' -and $c1.t -eq '')
  $l = & $edit "r.rel[4].trend = 0.087; r.rel[4].catch = null"
  ok "R8 5. the car behind dropping back: no CAUGHT (W28-A: the label BEHIND instead), LAST stays ($((& $cxOf 4).t) | $($l.B[4].lt))" ((& $cxOf 4).t -notmatch 'CAUGHT' -and $l.B[4].lt -eq (T $rel[4].last))
  $l = & $edit "r.rel[4].trend = -0.38; r.rel[4].catch = 99"
  ok "R8 5. a car behind that would only close after the flag (99 laps, 34 to go): no CAUGHT ('$((& $cxOf 4).t)')" ((& $cxOf 4).t -notmatch 'CAUGHT')
  $l = Show 'pitcall'
  # W8-P (findings-pass-6 idea 1): a triangle after the gap to the car right ahead and right behind: up = closing, down = opening; green when
  # that is good for him (closing on the car ahead, the car behind falling back), red when not; nothing under 0.05 s a lap; no column moves
  $tri = { param($i) Cdp-Json "(() => { const row = document.querySelectorAll('#bRows .rr')[$i], g = row.querySelector('.gp'), a = getComputedStyle(g, '::after'), r = g.getBoundingClientRect(), rr = row.getBoundingClientRect(); return { c: g.className, shown: a.content !== 'none' && a.content !== 'normal', bb: a.borderBottomColor, bt: a.borderTopColor, gl: r.left, gr: r.right, tx: g.textContent, out: r.right + 2 + 16 - rr.right }; })()" }
  $t2 = & $tri 2; $t4 = & $tri 4; $t1 = & $tri 1
  ok "W8-P gap trend: both gaps closing (-0.214, -0.380 s a lap): an up triangle after each, green on the car ahead (he catches it), red on the car behind (it catches him) ('$($t2.c)' / '$($t4.c)')" ($t2.c -match '\btup\b' -and $t2.shown -and $t2.bb -eq $l.tok.gain -and $t4.c -match '\btup\b' -and $t4.shown -and $t4.bb -eq $l.tok.loss)
  ok "W8-P gap trend: only the two rows beside him carry one ('$($t1.c)'), and the triangle sits inside the row ($([math]::Round($t2.out, 1)) px spare)" ($t1.c -notmatch 'tup|tdn' -and -not $t1.shown -and $t2.out -le 0 -and $t4.out -le 0)
  $l = & $edit "r.rel[2].trend = 0.2; r.rel[2].catch = null; r.rel[4].trend = 0.2; r.rel[4].catch = null"
  $d2 = & $tri 2; $d4 = & $tri 4
  ok "W8-P gap trend: both gaps opening: a down triangle, red on the car ahead (it pulls away), green on the car behind ('$($d2.c)' / '$($d4.c)')" ($d2.c -match '\btdn\b' -and $d2.bt -eq $l.tok.loss -and $d4.c -match '\btdn\b' -and $d4.bt -eq $l.tok.gain)
  ok "W8-P gap trend: no column moves (the gap cell keeps its left and right edges, the number its place): $($t2.gl)-$($t2.gr) / $($d2.gl)-$($d2.gr)" ([math]::Abs($t2.gl - $d2.gl) -lt 0.5 -and [math]::Abs($t2.gr - $d2.gr) -lt 0.5 -and $t2.tx -eq $d2.tx -and [math]::Abs($t4.gl - $d4.gl) -lt 0.5)
  $l = & $edit "r.rel[2].trend = 0.03; r.rel[4].trend = -0.04"
  $q2 = & $tri 2; $q4 = & $tri 4
  ok "W8-P gap trend: a change under 0.05 s a lap draws nothing ('$($q2.c)' / '$($q4.c)')" ($q2.c -notmatch 'tup|tdn' -and -not $q2.shown -and $q4.c -notmatch 'tup|tdn' -and -not $q4.shown)
  $l = & $edit "delete r.rel[2].trend; delete r.rel[4].trend"
  $q2 = & $tri 2
  ok "W8-P gap trend: an irdash without a trend: nothing drawn ('$($q2.c)')" ($q2.c -notmatch 'tup|tdn' -and -not $q2.shown)
  $l = & $edit "r.rel[2].trend = -0.3; r.rel[4].trend = 0.3"
  Shot 'gap-trend'
  $l = Show 'pitcall'
  # card R8 (item 15): the last five laps on their own line under the sectors, 30 px, 16 px gaps, oldest on the left
  $five = Cdp-Json "[].map.call(document.querySelectorAll('#dSec .clk.five .lv'), e => { const r = e.getBoundingClientRect(); return { t: e.textContent, c: getComputedStyle(e).color, fs: parseFloat(getComputedStyle(e).fontSize), l: r.left, r: r.right, top: r.top, b: r.bottom }; })"; $five = @($five | ForEach-Object { $_ })
  $secB = [double](Cdp-Eval "Math.max(...[].map.call(document.querySelectorAll('#dSec .sc:not(.clk)'), e => e.getBoundingClientRect().bottom))")
  $gaps = @(for ($i = 1; $i -lt $five.Count; $i++) { [math]::Round($five[$i].l - $five[$i - 1].r, 1) })
  $wantF = @($pc.recent | ForEach-Object { G ([double]$_ - [double]$pc.lap.best) })
  ok "R7 N7 + R8 15: his last five laps as deltas to his best, oldest on the left, the best one green, 30 px with 16 px gaps, under the sectors ($(($five | ForEach-Object { $_.t }) -join ' '); $($five[0].fs) px, gaps $($gaps -join ' '), top $([math]::Round($five[0].top)) below $([math]::Round($secB)), bottom $([math]::Round($five[0].b)))" `
    ($five.Count -eq 5 -and (($five | ForEach-Object { $_.t }) -join ',') -eq ($wantF -join ',') -and $five[2].c -eq $l.tok.green -and $five[0].c -eq $l.tok.ink -and @($five | Where-Object { $_.fs -ne 30 }).Count -eq 0 -and
     @($gaps | Where-Object { [math]::Abs($_ - 16) -gt 1 }).Count -eq 0 -and $five[0].top -ge $secB - 1 -and $five[4].b -le 1056 -and $l.D.clk -notmatch '^\d:\d\d\.\d$')
  # card R8 (item 15): no prev, nothing under a crossed sector (pitcall has none: never a comparison with itself)
  ok "R8 15. no prev in the race part: nothing under the crossed S1 ('$($l.D.sec[0].last)'), S2 to come shows his best in its number slot, nothing under it (P5) ($($l.D.sec[1].v) / '$($l.D.sec[1].last)')" ($l.D.sec[0].last -eq '' -and $l.D.sec[0].v -eq (T $pc.sectors.cur[0]) -and $l.D.sec[1].v -eq (T $pc.sectors.best[1]) -and $l.D.sec[1].last -eq '')
  # card R8 (item 4): the last stop PIT 14 (20 px, 600, --ink-3), the leader's GAP LAP 18
  $stp = @($l.rows | Where-Object { $_.ch -match '^PIT \d+$' })
  $wantS = @($pc.board | Where-Object { $_.stop } | ForEach-Object { '#' + $_.num + ' PIT ' + $_.stop }) | Sort-Object
  $stCol = Cdp-Eval "(() => { const e = document.querySelector('#eRows .ch.stop'); const s = e ? getComputedStyle(e) : null; return s ? s.color + '|' + s.backgroundColor + '|' + s.fontSize + '|' + s.fontWeight : ''; })()"
  ok "R7 N11 + R8 4. in a 52-lap race each car's last stop beside its chip, PIT n, plain grey 20 px 600 ($(($stp | ForEach-Object { $_.pl + ' ' + $_.ch }) -join ', '); $stCol)" (((@($stp | ForEach-Object { $_.pl + ' ' + $_.ch }) | Sort-Object) -join ',') -eq ($wantS -join ',') -and $stCol -eq ($l.tok.ink3 + '|rgba(0, 0, 0, 0)|20px|600'))
  $lead = (& $cars $l)[0]
  ok "R8 4. the leader's GAP cell reads LAP $([int]$pc.lapNum), the strip's lap (R9 item 3) (never L18 beside L14) ($($lead.gp)); no L-number left in the standings" ($lead.gp -eq ('LAP ' + [int]$pc.lapNum) -and @($l.rows | Where-Object { $_.ch -match '^L\d+$' -or $_.gp -match '^L\d+$' }).Count -eq 0)
  Shot 'r7-pitcall'
  $l = & $edit "r.board[2].chip = 'PIT'"
  ok "R7 N11: a car in the pits shows PIT, not its last stop ($(@($l.rows | Where-Object { $_.p -eq '3' })[0].ch))" (@($l.rows | Where-Object { $_.p -eq '3' })[0].ch -eq 'PIT')
  $l = & $edit "r.laps = 15; r.toGo = 5"
  ok "R7 N11: a race of 20 laps or fewer: no last-stop marks ($(@($l.rows | Where-Object { $_.ch -match '^PIT \d+$' }).Count))" (@($l.rows | Where-Object { $_.ch -match '^PIT \d+$' }).Count -eq 0)
  $l = Show 'pitcall'
  $l = & $edit "r.fuel.stops = 1"
  ok "R7 N2: one stop: PIT LAP alone ($($l.A.fuel))" ($l.A.fuel -eq ('FUEL 22.4 PIT LAP ' + ([int]$pc.lapNum + $k)))
  $l = & $edit "r.fuel.save = 0.12; r.fuel.state = 'save'"
  ok "R7 N2: a save gets him home: SAVE 0.12 in amber in place of the laps ($($l.A.fuel))" ($l.A.fuel -eq 'FUEL 22.4 SAVE 0.12' -and (Cdp-Eval "getComputedStyle(document.querySelector('#aFuel .sav')).color") -eq $l.tok.amber)
  $l = & $edit "r.fuel = Object.assign({}, __fx['race-green'].fuel, { stops: 0 })"
  ok "R7 N2: no stop needed: NO STOP after the laps ($($l.A.fuel))" ($l.A.fuel -eq 'FUEL 55.0 LAPS 23.8 / 34 NO STOP')
  $l = & $edit "delete r.trend; r.rel.forEach(x => { delete x.trend; delete x.catch; }); delete r.recent; r.board.forEach(b => delete b.stop); r.fuel = __fx['race-green'].fuel"
  ok "R7: an irdash without the R7 fields: the old look (LAST on every relative row, no CATCH, the lap clock, no stop marks, the laps figure) ($($l.B[2].lt) | $($l.D.clk) | $($l.A.fuel))" ($l.B[2].lt -eq (T $rel[2].last) -and (& $cxOf 2).t -notmatch 'CATCH' -and $l.D.clk -match '^(\d:)?\d{1,2}\.\d$' -and @($l.rows | Where-Object { $_.ch -match '^PIT \d+$' }).Count -eq 0 -and $l.A.fuel -eq 'FUEL 55.0 LAPS 23.8 / 34')
  $l = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 1214.5 }'
  $l = & $edit "r.rel[2].trend = -0.3; r.rel[2].catch = 3; r.recent = [111.2, 110.9]"
  ok "R7 N1 outside a race: no CATCH, LAST ($($l.B[2].lt) '$((& $cxOf 2).t)'); N7: his recent laps there too ($(Cdp-Eval "document.querySelectorAll('#dSec .clk.five .lv').length"))" ($l.B[2].lt -notmatch '/L' -and (& $cxOf 2).t -eq '' -and [int](Cdp-Eval "document.querySelectorAll('#dSec .clk.five .lv').length") -eq 2)
  # card R8 (item 6): practice and timed races say the time left as 20 MIN above ten minutes, 4:55 from ten down; the text changes once a minute
  $tl = { param($s) $null = Cdp-Eval "__run({ sessNum: 0, timeRemain: $s }); 1"; Start-Sleep -Milliseconds 700; (Cdp-Json '__look()').A.lap }
  $a1 = & $tl 1214.5; $a2 = & $tl 1201.2; $a3 = & $tl 1199.9; $a4 = & $tl 600.4; $a5 = & $tl 600; $a6 = & $tl 295.9
  ok "R8 6. practice: 20:14 left reads 20 MIN, 20:01 still 20 MIN, 19:59 reads 19 MIN, 10:00 and under m:ss, cut ($a1 | $a2 | $a3 | $a4 | $a5 | $a6)" ($a1 -eq 'PRACTICE · 20 MIN' -and $a2 -eq $a1 -and $a3 -eq 'PRACTICE · 19 MIN' -and $a4 -eq 'PRACTICE · 10 MIN' -and $a5 -eq 'PRACTICE · 10:00' -and $a6 -eq 'PRACTICE · 4:55')
  $null = & $tl 1214.5
  $mn = Cdp-Json "(() => { const k = [].filter.call(document.querySelectorAll('#aLap .k'), e => e.textContent === 'MIN')[0], p = document.querySelector('#aLap .k'); return k ? { c: getComputedStyle(k).color, fs: parseFloat(getComputedStyle(k).fontSize), pc: getComputedStyle(p).color, pfs: parseFloat(getComputedStyle(p).fontSize) } : null; })()"
  ok "R8 6. MIN is a grey label beside the number, the strip's label look (PRACTICE's) ($($mn.c) $($mn.fs) px)" ($null -ne $mn -and $mn.c -eq $l.tok.ink3 -and $mn.c -eq $mn.pc -and $mn.fs -eq $mn.pfs)
  $l = Show 'timed' 'session-single' '{ timeRemain: 295 }'; $tf = Fx 'race-timed'
  ok "R8 6 / P5. a timed race under ten minutes: LAP 12 · 4:55 · ~n TO GO ($($l.A.lap))" ($l.A.lap -eq ('LAP 12 · 4:55 · ~' + $tf.toGo + ' TO GO'))
  $l = & $edit "r.toGo = 1"
  ok "R8 6 / P5. one lap to go: ~1 TO GO ($($l.A.lap))" ($l.A.lap -eq 'LAP 12 · 4:55 · ~1 TO GO')
  $fl = Cdp-Json "(() => { const F = window.Fmt; return [F.left(1214.5).text, F.left(601).text, F.left(600).text, F.left(59.9).text, F.left(-1).text, F.left(null).text, F.left(3600).hero, F.left(3600).unit]; })()"
  ok "R8 6. Fmt.left, the one helper HOME's countdown uses too ($($fl -join ' | '))" ((@($fl) -join '|') -eq ('20 MIN|10 MIN|10:00|0:59|' + $dash + '|' + $dash + '|60|MIN'))
  $hm = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\home.js'))
  ok "R8 6. home.js's countdown calls Fmt.left (no second copy of the rule)" ($hm -match 'window\.Fmt\.left\(secs\)' -and $hm -notmatch 'MIN_MS')

  # ------------------------------------------------------------------ card R8: grid QUAL, the class plate, the sectors' prev
  Section 'R8. the grid''s QUAL column and dashes, the class plate in capitals, a white class plate, sectors with prev'
  $l = Show 'grid' 'session-single' '{ timeRemain: 42 }'; $gf = Fx 'race-grid'; $gc = & $cars $l; $gh = @($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0]
  $qBad = @(); for ($i = 0; $i -lt $gc.Count; $i++) { $b = @($gf.board)[$i]; $want = $(if ($null -ne $b.q) { T $b.q } else { $dash }); if ($gc[$i].lt -ne $want) { $qBad += "$($gc[$i].p):$($gc[$i].lt)/$want" } }
  ok "R8 11. grid: the standings' LAST column is QUAL, each car's qualifying time from irdash's q, the dash when it has none ($($gh.lt): $(($gc | Select-Object -First 4 | ForEach-Object { $_.lt }) -join ' ') ...)" ($gh.lt -eq 'Qual' -and $qBad.Count -eq 0 -and @($gc | Where-Object { $_.lt -eq $dash }).Count -eq 1) ($qBad -join ' ')
  ok "R8 11. grid: QUAL times plain ink (no purple or green before a lap is run) ($(@($gc | Where-Object { $_.lt -ne $dash -and $_.ltColor -ne $l.tok.ink }).Count) coloured)" (@($gc | Where-Object { $_.lt -ne $dash -and $_.ltColor -ne $l.tok.ink }).Count -eq 0)
  # card R9 (findings-pass-4 item 14): the relative's gap slot holds each car's QUAL time (irdash's board q), 28 px ink like a lap time;
  # YOU the grey dash; a car with no q the dash
  $rg = @($l.B | Where-Object { -not $_.hidden }); $byIdx = @{}; foreach ($b in $gf.board) { $byIdx[[int]$b.idx] = $b }
  $rBad = @(); for ($i = 0; $i -lt $rg.Count; $i++) { $x = @($gf.rel)[$i]; $q = $byIdx[[int]$x.idx].q; $want = $(if ($null -eq $q) { $dash } else { T $q })
    $wantC = $(if ($want -eq $dash) { $l.tok.ink3 } else { $l.tok.ink }); if ($rg[$i].gp -ne $want -or $rg[$i].gpColor -ne $wantC) { $rBad += "$($rg[$i].p):$($rg[$i].gp)/$want" } }
  ok "R9 14. grid: the relative shows each car's QUAL time where the gap was, ink; P5: YOU your own QUAL too ($(($rg | ForEach-Object { $_.gp }) -join ' '))" ($rBad.Count -eq 0 -and $rg.Count -eq 7) ($rBad -join ' ')
  $qfs = Cdp-Eval "(() => { const e = [].filter.call(document.querySelectorAll('#bRows .gp.q'), x => x.offsetParent)[0]; return e ? parseFloat(getComputedStyle(e).fontSize) : 0; })()"
  ok "R9 14. grid: the QUAL time is set as a lap time, 28 px ($qfs px)" ([double]$qfs -eq 28)
  $l = Show 'formation' 'session-single' '{ timeRemain: 95 }'; $fh = @($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0]
  ok "R8 11 + R9 14. formation: QUAL in the standings, QUAL times in the relative ($($fh.lt); rel $(@($l.B | Where-Object { -not $_.hidden -and $_.gp -match '^\d:\d\d\.\d{3}$' }).Count) times)" ($fh.lt -eq 'Qual' -and @($l.B | Where-Object { -not $_.hidden -and $_.gp -match '^\d:\d\d\.\d{3}$' }).Count -ge 5)
  $l = & $edit "r.board.forEach(b => delete b.q)"
  ok "R8 11. an irdash without q: QUAL still, the dash (no best lap yet) ($(((& $cars $l) | Select-Object -First 2 | ForEach-Object { $_.lt }) -join ' ')); R9: the relative the dashes ($(@($l.B | Where-Object { -not $_.hidden -and $_.gp -ne $dash }).Count) not)" (@((& $cars $l) | Where-Object { $_.lt -ne $dash }).Count -eq 0 -and @($l.B | Where-Object { -not $_.hidden -and $_.gp -ne $dash }).Count -eq 0)
  $l = Show 'lap1'
  ok "R8 11. once green: LAST again ($(@($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0].lt))" (@($l.rows | Where-Object { $_.cls -match '\bhead\b' })[0].lt -eq 'Last')
  # item 15: the class plate in capitals; a white class: the plain plate (--raise, ink digits) in the strip, the relative and the standings
  $l = Show 'multiclass' 'session-multi3'
  ok "R8 15. multiclass: the strip's class plate and the headers in capitals ($($l.A.clsPl) | $((@($l.rows | Where-Object { $_.cls -match '\bhead\b' }) | ForEach-Object { $_.p }) -join ' '))" ($l.A.clsPl -ceq $l.A.clsPl.ToUpper() -and @($l.rows | Where-Object { $_.cls -match '\bhead\b' -and $_.p -cne $_.p.ToUpper() }).Count -eq 0)
  $sec = @($l.D.sec); $mf = Fx 'race-multiclass'
  ok "R8 15. multiclass with prev: S2 a new best reads against the old best ($($sec[1].last)), not ±0.000" ($sec[1].last -eq (G ($mf.sectors.cur[1] - $mf.sectors.prev[1])) -and $sec[1].last -ne ([string][char]0xB1 + '0.000'))
  Open-Page
  $null = Cdp-Eval "(() => { const s = JSON.parse(JSON.stringify(__fx['session-multi3'])); s.DriverInfo.Drivers.forEach(d => { if (d.CarClassID === '4083' || d.CarClassID === 4083) { d.CarClassColor = '0xffffff'; d.CarClassShortName = 'Test car'; } }); __push({ session: s, race: __fx['race-multiclass'], rig: { driving: true } }); __run({}); return 1; })()"
  Start-Sleep -Milliseconds 1100; $l = Cdp-Json '__look()'
  $mineE = @((& $cars $l) | Where-Object { $_.cls -match '\bme\b' })[0]
  ok "R8 15. a white class: the strip plate TEST CAR on --raise with ink, the relative and standings plates too ($($l.A.clsPl) $($l.A.clsPlBg) | rel $($l.B[3].plBg) $($l.B[3].plColor) | E $($mineE.plBg) $($mineE.plColor))" `
    ($l.A.clsPl -ceq 'TEST CAR' -and $l.A.clsPlBg -eq $l.tok.raise -and $l.B[3].plBg -eq $l.tok.raise -and $l.B[3].plColor -eq $l.tok.ink -and $mineE.plBg -eq $l.tok.raise -and $mineE.plColor -eq $l.tok.ink)
  $l = Show 'green'; $g = Fx 'race-green'; $sec = @($l.D.sec)
  ok "R8 15. green with prev: S1 against his best before ($($sec[0].last)), S2 a new best against the old ($($sec[1].last))" ($sec[0].last -eq (G ($g.sectors.cur[0] - $g.sectors.prev[0])) -and $sec[1].last -eq (G ($g.sectors.cur[1] - $g.sectors.prev[1])) -and $sec[1].subColor -eq $l.tok.gain)
  $l = & $edit "delete r.sectors.prev"
  ok "R8 15. an irdash without prev: nothing under a crossed sector, never ±0.000 ($($l.D.sec[0].last)|$($l.D.sec[1].last))" ($l.D.sec[0].last -eq '' -and $l.D.sec[1].last -eq '' -and $l.texts -notmatch [regex]::Escape([string][char]0xB1 + '0.000'))
  $l = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 1214.5 }'; $pf = Fx 'race-practice'
  ok "R8 15. practice with prev: S1 $($l.D.sec[0].last)" ($l.D.sec[0].last -eq (G ($pf.sectors.cur[0] - $pf.sectors.prev[0])))

  # ------------------------------------------------------------------ card R9: the leader's lap, a tow, a retirement
  Section 'R9. the leader''s lap cell follows the strip in every race fixture; TOW counting down; OUT · LAP 23'
  # item 3: his class leader's GAP cell reads the strip's lap (LAP 31 under LAP 31/52; FINAL LAP and FINISHED: the race's laps)
  $sessOf = @{ 'multiclass' = 'session-multi3'; 'pit-rejoin-multi' = 'session-multi'; 'three' = 'session-three'; 'sixty' = 'session-multi4'; 'twelve' = 'session-twelve' }
  $lapBad = @(); $lapSeen = @()
  foreach ($fn in ($fx.Keys | Where-Object { $_ -like 'race-*' } | Sort-Object)) {
    $nm = $fn.Substring(5)
    if ($nm -match '^(practice|practice-best|qualifying|grid|formation)$') { continue }
    $s = $(if ($sessOf.ContainsKey($nm)) { $sessOf[$nm] } else { 'session-single' })
    $f = Fx $fn; $l = Show $nm $s
    # W28-A (item 10): on the last lap and after the flag the leader's cell is his lead over P2, not the lap
    if ($f.phase -eq 'final' -or $f.phase -eq 'finished') { $lapSeen += "$nm lead"; continue }
    $meB = @($f.board | Where-Object { $_.me })[0]; $ld = @($f.board | Where-Object { [string]$_.cls -eq [string]$meB.cls -and $_.cp -eq 1 })[0]
    $row = @($l.rows | Where-Object { $_.pl -eq ('#' + $ld.num) })[0]
    $hdr = $(if ($l.A.lap -match '^(FINAL LAP|FINISHED)$') { [string]$f.laps } elseif ($l.A.lap -match 'LAP (\d+)') { $Matches[1] } else { '?' })
    $lapSeen += "$nm $($row.gp)/$hdr"
    if (-not $row -or $row.gp -ne ('LAP ' + $hdr)) { $lapBad += "$nm : cell '$($row.gp)' strip '$($l.A.lap)'" }
  }
  ok "R9 3. in every race fixture his class leader's cell equals the strip's lap ($($lapSeen.Count) fixtures: $($lapSeen -join ', '))" ($lapBad.Count -eq 0 -and $lapSeen.Count -ge 20) ($lapBad -join ' | ')
  # item 12: a tow, TOW 1:12 counting down at 96 px in zone D (the stream's PlayerCarTowTime; the race part's towS without it)
  $l = Show 'tow-me'; Common 'tow-me' $l; $tw = Fx 'race-tow-me'
  ok "R9 12. towed: zone D's hero is TOW m:ss at 96 px in the ink, no label, no bar, no sectors ($($l.D.num), $($l.D.numFs) px, label shown $($l.D.refShown), bar $($l.D.bar), $($l.D.sec.Count) sectors)" `
    ($l.D.num -match '^TOW 1:1\d$' -and $l.D.numFs -eq 96 -and $l.D.numColor -eq $l.tok.ink -and -not $l.D.refShown -and -not $l.D.bar -and @($l.D.sec).Count -eq 0 -and $l.D.last -eq (T $tw.lap.last))
  $t1 = $l.D.num; Start-Sleep -Milliseconds 2100; $t2 = (Cdp-Json '__look()').D.num
  ok "R9 12. the tow counts down ($t1 then $t2)" ($t1 -ne $t2 -and $t2 -match '^TOW 1:\d\d$')
  ok "R9 12. his rows say TOW (the relative and the standings) ($(@($l.B | Where-Object { $_.cls -match '\bme\b' })[0].ch), $(@($l.rows | Where-Object { $_.cls -match '\bme\b' })[0].ch))" (@($l.B | Where-Object { $_.cls -match '\bme\b' })[0].ch -eq 'TOW' -and @($l.rows | Where-Object { $_.cls -match '\bme\b' })[0].ch -eq 'TOW')
  Shot 'r9-tow-me'
  $null = Cdp-Eval "__run({ noTow: true }); 1"; Start-Sleep -Milliseconds 700; $l = Cdp-Json '__look()'
  ok "R9 12. an irdash whose stream has no PlayerCarTowTime: the race part's towS ($($l.D.num))" ($l.D.num -eq 'TOW 1:12')
  $l = & $edit "r.towS = 0"
  ok "R9 12. the tow over: the delta panel again ($($l.D.num) $($l.D.ref))" ($l.D.num -notmatch '^TOW' -and $l.D.deltaCls -notmatch '\bgone\b')
  # a retirement: RETIRED · LAP 23 (P5, findings-pass-5 item 9: OUT is the out-lap chip only)
  $l = Show 'out-me'; Common 'out-me' $l
  ok "R9 12. out of the race: RETIRED · LAP 23 at 72 px (P5: the longer word fits zone D), no label, no bar, no sectors ($($l.D.num), $($l.D.numFs) px)" ($l.D.num -eq ('RETIRED ' + [char]0xB7 + ' LAP 23') -and $l.D.numFs -eq 72 -and -not $l.D.refShown -and -not $l.D.bar -and @($l.D.sec).Count -eq 0)
  ok "P5 12. ... his row has no DC chip (DC is a disconnect; he retired), no dot of his on the map ('$(@($l.rows | Where-Object { $_.cls -match '\bme\b' })[0].ch)', $($l.C.cars) cars, me $($l.C.me))" (@($l.rows | Where-Object { $_.cls -match '\bme\b' })[0].ch -eq '' -and $l.C.cars -eq 18 -and $l.C.me -eq 0)
  # P5 (findings-pass-5 item 9): the relative keeps its seven rows round his place (the board's order), names and places, no gaps
  $rb = @($l.B | Where-Object { -not $_.hidden })
  ok "P5 12. the relative keeps its rows: 7, his in the middle (P6), P3-P9, no gaps ($(($rb | ForEach-Object { $_.p + ':' + $_.gp }) -join ' '))" ($rb.Count -eq 7 -and $l.B[3].cls -match '\bme\b' -and (($rb | ForEach-Object { $_.p }) -join ',') -eq 'P3,P4,P5,P6,P7,P8,P9' -and @($rb | Where-Object { $_.gp -ne $dash }).Count -eq 0 -and @($rb | Where-Object { $_.ch -eq 'DC' }).Count -eq 0)
  # P5 (pass-4 item 13): the map numbers thin out as in a race (him P6: the cars within 3 places and the leader), not all 18
  $nd = @($l.C.drawn | Where-Object { -not $_.plain })
  ok "P5 13. out-me keeps the race numbering on the map: $($nd.Count) of 18 numbered ($(($nd | ForEach-Object { $_.num }) -join ' '))" ($nd.Count -ge 3 -and $nd.Count -le 7 -and @($nd | Where-Object { [int]$_.num -ne 1 -and ([int]$_.num -lt 3 -or [int]$_.num -gt 9) }).Count -eq 0)
  Shot 'r9-out-me'
  $l = & $edit "r.towS = 30"
  ok "R9 12. a tow wins over out (the tow first, then out) ($($l.D.num))" ($l.D.num -match '^TOW 0:\d\d$')
  $l = & $edit "delete r.towS; delete r.out"
  ok "R9 12. an irdash without towS and out: the old look ($($l.D.num) $($l.D.ref))" ($l.D.num -notmatch '^(TOW|OUT)' -and $l.D.deltaCls -notmatch '\bgone\b')
  $l = Show 'finished' 'session-single' '{ flags: 1 }'; $l = & $edit "r.out = 40"
  ok "R9 12. after his flag out means nothing: the gap to the winner stays ($($l.D.num) $($l.D.ref))" ($l.D.ref -eq 'Gap to winner')

  # ------------------------------------------------------------------ W12-F: an AI race's no-limit qualifying (the 18:27 live picture)
  Section 'W12-F. no-limit sessions say no time, the lap count or the word alone; no reference lap: the dash, never 0.0'
  # iRacing reports a day or more (1438 MIN = 86280 s) as the time left of a session with no limit
  $l = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 86280 }'; $l = & $edit "r.timeLeft = 86280; r.laps = null; r.lap = { last: null, best: null, pb: null, cur: null, delta: null, deltaPb: null }"
  ok "W12-F 1. a no-limit qualifying with no lap count: the head says QUALIFYING alone, no MIN ($($l.A.lap))" ($l.A.lap -eq 'QUALIFYING' -and $l.A.lap -notmatch 'MIN')
  $null = & $edit "r.lap.cur = 0"
  $null = Cdp-Eval "__stop(); __frame(Object.assign(__field({ t: 0, sessNum: 1, timeRemain: 86280 }), { LapCurrentLapTime: 0 })); 1"; Start-Sleep -Milliseconds 500
  $l = Cdp-Json '__look()'
  ok "W12-F 3. no reference lap and no lap being timed: the delta and the lap clock show the dash, never 0.0 (delta $($l.D.num), clock $($l.D.clk))" ($l.D.num -eq $dash -and $l.D.clk -eq $dash -and (Cdp-Eval "document.getElementById('aLap').textContent.indexOf('0.0') < 0 && document.getElementById('dSec').textContent.indexOf('0.0') < 0") -eq $true)
  Shot 'noref'
  $l = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 86280 }'; $l = & $edit "r.timeLeft = 86280; r.laps = null; r.lap = { last: null, best: null, pb: null, cur: null, delta: null, deltaPb: null }"
  Shot 'quali-nolimit'
  $l = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 86280 }'; $l = & $edit "r.timeLeft = 86280"
  ok "W12-F 1. a no-limit qualifying with a lap count: the lap count in place of the time ($($l.A.lap))" ($l.A.lap -match '^QUALIFYING · LAP 2/2$')
  $l = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 252 }'
  ok "W12-F 1. a timed qualifying stays as it was ($($l.A.lap))" ($l.A.lap -eq 'QUALIFYING · 4:12')
  $l = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 1214.5 }'
  ok "W12-F 1. a timed practice under 12 hours reads ... MIN ($($l.A.lap))" ($l.A.lap -eq 'PRACTICE · 20 MIN')
  $l = Show 'timed' 'session-single' '{ timeRemain: 295 }'
  ok "W12-F 1. a timed race is unchanged ($($l.A.lap))" ($l.A.lap -match '^LAP 12 · 4:55 · ~\d+ TO GO$')
  $l = Show 'green'
  ok "W12-F 1. a lap-count race keeps LAP n/m ($($l.A.lap))" ($l.A.lap -eq 'LAP 31/52')
  $l = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 604800 }'; $l = & $edit "r.timeLeft = 604800"
  ok "W12-F 1. a week of time left (unlimited) says no time ($($l.A.lap))" ($l.A.lap -notmatch 'MIN|\d:\d\d')
  $l = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 252 }'; $l = & $edit "r.lap = { last: 110.719, best: 110.719, pb: null, cur: 20.5, delta: -0.087, deltaPb: null }"
  $null = Cdp-Eval "__stop(); __frame(Object.assign(__field({ t: 0, sessNum: 1, timeRemain: 252 }), { LapCurrentLapTime: 20.5, LapDeltaToSessionBestLap: -0.087, LapDeltaToSessionBestLap_OK: 1, LapDeltaToBestLap: -0.087, LapDeltaToBestLap_OK: 1 })); 1"; Start-Sleep -Milliseconds 500
  $l = Cdp-Json '__look()'
  ok "W12-F 3. with a reference lap the delta has three decimals and the clock runs ($($l.D.num), clock $($l.D.clk))" ($l.D.num -match '^[+\u2212]\d\.\d{3}$' -and $l.D.clk -eq '20.5')

  # W28-A (findings-pass-24 item 1): the flag is a chip in one fixed slot, in the flag's colour, for as long as R.flag() names it (the shell's
  # flag with the light box's 3 s minimum); the strip no longer flashes; the lap counter never moves for it
  Section '1. flag chip, no data, feed frozen'
  $chipJs = "(() => { const e = document.getElementById('aFlag'), cs = getComputedStyle(e), r = e.getBoundingClientRect(), lap = document.getElementById('aLap').getBoundingClientRect(), z = document.getElementById('zA').getBoundingClientRect();" +
    " return { t: e.textContent, vis: cs.visibility === 'visible', bg: cs.backgroundColor, c: cs.color, x: Math.round(r.left), w: Math.round(r.width), h: Math.round(r.height), fs: cs.fontSize, lapL: Math.round(lap.left), lapR: Math.round(lap.right), zR: Math.round(z.right), strip: document.getElementById('zA').className }; })()"
  $l = Show 'yellow-local'
  $c0 = Cdp-Json $chipJs; $lap0 = $l.A.lap
  ok "W28-A flag chip: no flag, no chip; the slot is reserved (200 x 64 px) ($($c0.vis) $($c0.w)x$($c0.h))" (-not $c0.vis -and $c0.t -eq '' -and $c0.w -eq 200 -and $c0.h -eq 64)
  $null = Cdp-Eval "window.__flag = 'yellow'; 1"; Start-Sleep -Milliseconds 700
  $l = Cdp-Json '__look()'; Common 'flag-yellow' $l; $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: a local yellow is YELLOW in amber, black letters, 40 px ($($c1.t) $($c1.bg) $($c1.c) $($c1.fs))" ($c1.t -eq 'YELLOW' -and $c1.vis -and $c1.bg -eq $l.tok.amber -and $c1.c -eq $l.tok.chipInk -and $c1.fs -eq '40px')
  ok "W28-A flag chip: the strip does not flash or change colour, the lap counter says what it said ($($c1.strip) '$($l.A.lap)')" ($c1.strip -eq 'zone strip' -and $l.A.lap -eq $lap0 -and $lap0 -eq 'LAP 31/52')
  ok "W28-A flag chip: the slot and the lap counter do not move for the chip ($($c0.x) -> $($c1.x), lap $($c0.lapL)-$($c0.lapR) -> $($c1.lapL)-$($c1.lapR))" ($c1.x -eq $c0.x -and $c1.w -eq $c0.w -and $c1.lapL -eq $c0.lapL -and $c1.lapR -eq $c0.lapR -and $c1.x + $c1.w -lt $c1.zR)
  Shot 'w28-flag-yellow'
  Start-Sleep -Milliseconds 3500
  $c2 = Cdp-Json $chipJs
  ok "W28-A flag chip: 3.5 s later (the 2 s flash is gone) the chip is still there while R.flag() names the flag ($($c2.t))" ($c2.t -eq 'YELLOW' -and $c2.vis)
  $null = Cdp-Eval "window.__flag = ''; 1"; Start-Sleep -Milliseconds 700
  $c3 = Cdp-Json $chipJs; $l = Cdp-Json '__look()'
  ok "W28-A flag chip: the flag goes, the chip goes, the slot and the lap counter stay ($($c3.t) | $($c3.x) $($c3.lapL))" ($c3.t -eq '' -and -not $c3.vis -and $c3.x -eq $c0.x -and $c3.lapL -eq $c0.lapL -and $l.A.lap -eq $lap0)
  # debris: the yellow's kind is read from iRacing's own bit (0x40) while it is up and kept for the minimum
  $null = Cdp-Eval "window.__flag = 'yellow'; 1"; $l = & $edit "r.flags.raw = r.flags.raw | 0x40"
  $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: debris is DEBRIS ($($c1.t))" ($c1.t -eq 'DEBRIS' -and $c1.bg -eq $l.tok.amber)
  $l = & $edit "r.flags.raw = r.flags.raw & ~0x40"; $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: the debris bit gone but the flag held by the 3 s minimum: still DEBRIS ($($c1.t))" ($c1.t -eq 'DEBRIS')
  $null = Cdp-Eval "window.__flag = ''; 1"
  # blue
  $l = Show 'blue'
  $null = Cdp-Eval "window.__flag = 'blue'; 1"; Start-Sleep -Milliseconds 700
  $l = Cdp-Json '__look()'; Common 'flag-blue' $l; $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: blue is BLUE in cyan ($($c1.t) $($c1.bg))" ($c1.t -eq 'BLUE' -and $c1.bg -eq $l.tok.cyan -and $c1.vis -and $l.A.lap -eq 'LAP 31/52')
  Shot 'w28-flag-blue'
  Start-Sleep -Milliseconds 3500
  ok "W28-A flag chip: blue is still named 3.5 s later, the one he must act on ($((Cdp-Json $chipJs).t))" ((Cdp-Json $chipJs).t -eq 'BLUE')
  # red, white, black, and the ones with no chip
  $l = Show 'green'
  $want = [ordered]@{ red = @('RED', $l.tok.loss); white = @('WHITE', $l.tok.ink); black = @('BLACK', $null); orange = @('', $null); checkered = @('', $null); green = @('', $null); warning = @('', $null) }
  foreach ($k in $want.Keys) {
    $null = Cdp-Eval "window.__flag = '$k'; 1"; Start-Sleep -Milliseconds 600
    $c1 = Cdp-Json $chipJs
    $good = $c1.t -eq $want[$k][0] -and $c1.vis -eq ($want[$k][0] -ne '') -and ($null -eq $want[$k][1] -or $c1.bg -eq $want[$k][1])
    ok "W28-A flag chip: flag '$k' -> '$($want[$k][0])' ($($c1.t) $($c1.bg))" $good
  }
  # W46-D: iRacing's start lights. SET is a red chip; GREEN only while the start-go bit (0x80000000) is up (the plain green above has none: no chip)
  $null = Cdp-Eval "window.__flag = 'set'; 1"; Start-Sleep -Milliseconds 600
  $c1 = Cdp-Json $chipJs
  ok "W46-D start lights: SET is a red chip ($($c1.t) $($c1.bg))" ($c1.t -eq 'SET' -and $c1.vis -and $c1.bg -eq $l.tok.loss)
  $null = Cdp-Eval "window.__flag = 'green'; 1"; $l = & $edit "r.flags.raw = 2147483652"; Start-Sleep -Milliseconds 600
  $c1 = Cdp-Json $chipJs
  ok "W46-D start lights: GREEN is a chip while the start-go bit is up ($($c1.t))" ($c1.t -eq 'GREEN' -and $c1.vis)
  $l = & $edit "r.flags.raw = 4"; Start-Sleep -Milliseconds 600
  $c1 = Cdp-Json $chipJs
  ok "W46-D start lights: the start-go bit gone, the green flag has no chip ($($c1.t))" ($c1.t -eq '' -and -not $c1.vis)
  $null = Cdp-Eval "window.__flag = ''; 1"
  $null = Cdp-Eval "window.__flag = 'black'; 1"; Start-Sleep -Milliseconds 600
  $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: black is the page's own black with a 2 px ink outline and ink letters ($($c1.bg) $($c1.c))" ($c1.c -eq $l.tok.ink -and (Cdp-Eval "getComputedStyle(document.getElementById('aFlag')).boxShadow") -match '2px')
  $l = Show 'black'; $null = Cdp-Eval "window.__flag = 'black'; 1"; Start-Sleep -Milliseconds 600
  $l = Cdp-Json '__look()'; $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: his penalty chip already says BLACK · PIT, so no second black chip ($($c1.t))" ($c1.t -eq '' -and -not $c1.vis)
  # grid: before the green
  $l = Show 'grid'; $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: GRID before the green, in the quiet raise colour ($($c1.t) $($c1.bg))" ($c1.t -eq 'GRID' -and $c1.vis -and $c1.bg -eq $l.tok.raise)
  Shot 'w28-flag-grid'
  # a full-course caution: no chip, the strip keeps the CAUTION prefix
  $l = Show 'caution'; $null = Cdp-Eval "window.__flag = 'yellow'; 1"; Start-Sleep -Milliseconds 700
  $l = Cdp-Json '__look()'; $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: a full-course caution keeps the CAUTION prefix and has no chip ($($l.A.lap) | '$($c1.t)')" ($l.A.lap -match '^CAUTION . LAP 33/52$' -and $c1.t -eq '' -and -not $c1.vis)
  # the worst strip: multiclass, a flag, the fuel call
  $l = Show 'multiclass' 'session-multi3'; $null = Cdp-Eval "window.__flag = 'blue'; 1"; Start-Sleep -Milliseconds 700
  $l = Cdp-Json '__look()'; Common 'flag-multiclass' $l
  ok "W28-A flag chip: in multiclass the strip still holds everything ($($l.A.lap) | $((Cdp-Json $chipJs).t))" ((Cdp-Json $chipJs).t -eq 'BLUE')
  $null = Cdp-Eval "window.__flag = ''; 1"
  # a flag already out when the screen comes up is shown at once (the chip is a state, not an event)
  $l = Show 'green'
  $null = Cdp-Eval "window.__shown = false; RacePage.shownFrom = () => window.__shown; window.__flag = 'yellow'; 1"; Start-Sleep -Milliseconds 700
  $null = Cdp-Eval "window.__shown = true; 1"; Start-Sleep -Milliseconds 700
  $l = Cdp-Json '__look()'; $c1 = Cdp-Json $chipJs
  ok "W28-A flag chip: a flag already out when the screen comes up shows at once ($($c1.t) $($l.stripCls))" ($c1.t -eq 'YELLOW' -and $l.stripCls -eq 'zone strip')
  $null = Cdp-Eval "RacePage.shownFrom = null; window.__flag = ''; 1"

  # ---- W28-A (findings-pass-24 items 2, 3, 4, 10): the interval hero, the 44 px gaps, AHEAD / BEHIND, the leader's lead
  Section 'W28-A. no delta: the interval hero; the 44 px gaps beside him; AHEAD / BEHIND; the leader''s lead over P2'
  $heroJs = "(() => { const q = id => document.getElementById(id), cs = e => getComputedStyle(e), two = q('dTwo'), n = q('dNum'), n2 = q('dNum2');" +
    " return { num: n.textContent, ref: q('dRef').textContent, fs: cs(n).fontSize, color: cs(n).color, cls: q('dDelta').className, twoVis: !two.hidden && cs(two).display !== 'none', num2: n2.textContent, ref2: q('dRef2').textContent, fs2: cs(n2).fontSize," +
    " op: cs(q('zD')).opacity, zcls: q('zD').className, refVis: cs(q('dRef')).display !== 'none' && cs(q('dRef')).visibility !== 'hidden', secs: document.querySelectorAll('#dSec .sc').length }; })()"
  $nb = { param($f) $b = @($f.board); $me = @($b | Where-Object { $_.me })[0]; $a = @($b | Where-Object { [string]$_.cls -eq [string]$me.cls -and $_.cp -eq $me.cp - 1 })[0]; $c = @($b | Where-Object { [string]$_.cls -eq [string]$me.cls -and $_.cp -eq $me.cp + 1 })[0]; @{ me = $me; a = $a; c = $c } }
  foreach ($nm in 'lap1', 'caution') {      # W28-C: on pit road the hero is the pit speed (section W28-C)
    $l = Show $nm
    # lap 1 has no gaps yet in the recorded frame: give the board its intervals (his row 0.80, the others 0.70 + 0.01 a place)
    if ($nm -eq 'lap1') { $l = & $edit "r.board.forEach((b, i) => { b.gap = i * 0.7; b.int = i ? Math.round((0.7 + i * 0.01) * 1000) / 1000 : null; })" }
    Common "w28-$nm" $l; $h = Cdp-Json $heroJs; $f = Cdp-Json 'data.state.race'; $x = & $nb $f
    ok "W28-A hero ($nm): no delta, the hero is AHEAD and the interval to the car ahead, signed, three decimals: $($h.num) $($h.ref)" ($h.num -eq (G (-(IntOf $f $x.me))) -and $h.ref -eq 'Ahead' -and $h.cls -eq 'd-delta iv' -and $h.color -eq $l.tok.ink -and $h.refVis)
    ok "W28-A hero ($nm): the car behind on the second line, BEHIND: $($h.num2) $($h.ref2) ($($h.fs2))" ($h.twoVis -and $h.num2 -eq (G (IntOf $f $x.c)) -and $h.ref2 -eq 'Behind' -and $h.fs2 -eq '36px')
    ok "W28-A hero ($nm): the hero is big, the zone is not dimmed, the sectors stay ($($h.fs), opacity $($h.op), $($h.secs) sectors)" ([double]($h.fs -replace 'px', '') -ge 72 -and $h.op -eq '1' -and $h.zcls -match 'iv' -and $h.secs -ge 3)
  }
  Shot 'w28-ahead-lap1'
  $l = Show 'caution'; Shot 'w28-ahead-caution'
  # the delta stays the hero when there is one; the interval line is gone
  $l = Show 'green'; $h = Cdp-Json $heroJs
  ok "W28-A hero: with a delta the delta is the hero, 96 px, no second line ($($h.num) $($h.ref) $($h.fs) two $($h.twoVis))" ($h.num -eq ($M + '0.342') -and $h.ref -eq 'Best' -and $h.fs -eq '96px' -and -not $h.twoVis -and $h.cls -notmatch '\biv\b')
  # the leader: BEHIND alone
  $l = Show 'lap1'
  $l = & $edit "r.board.forEach((b, i) => { b.gap = i * 0.7; b.int = i ? Math.round((0.7 + i * 0.01) * 1000) / 1000 : null; })"
  $l = & $edit "const me = r.board.find(x => x.me), old = r.board.find(x => x.cp === 1); old.cp = me.cp; old.p = me.p; me.cp = 1; me.p = 1; me.int = null; me.gap = 0"
  $h = Cdp-Json $heroJs; $c2 = @((Cdp-Json 'data.state.race').board | Where-Object { $_.cp -eq 2 })[0]
  ok "W28-A hero: when he is P1 the hero is the car behind, BEHIND, alone ($($h.num) $($h.ref) two $($h.twoVis))" ($h.ref -eq 'Behind' -and $h.num -eq (G (IntOf (Cdp-Json 'data.state.race') $c2)) -and -not $h.twoVis)
  # last lap with no delta
  $l = Show 'final'
  $l = & $edit "r.lap.delta = null; r.lap.deltaPb = null"; Start-Sleep -Milliseconds 400
  $h = Cdp-Json $heroJs; $f = Fx 'race-final'; $x = & $nb $f; Common 'w28-final' $l
  ok "W28-A hero (last lap, no delta): AHEAD and BEHIND ($($h.num) $($h.ref) | $($h.num2) $($h.ref2))" ($h.num -eq (G (-(IntOf $f $x.me))) -and $h.ref -eq 'Ahead' -and $h.twoVis -and $h.num2 -eq (G (IntOf $f $x.c)))
  # the leader's cell on the last lap: the lead over P2, signed (minus: ahead of him)
  $ldr = @($f.board | Where-Object { $_.cp -eq 1 })[0]; $p2 = @($f.board | Where-Object { $_.cp -eq 2 })[0]
  $row = @($l.rows | Where-Object { $_.pl -eq ('#' + $ldr.num) })[0]
  ok "W28-A leader (W28-C: a lead is a plus): on the last lap his GAP cell is the lead over P2, $($row.gp) (want $(G $p2.gap))" ($row.gp -eq (G $p2.gap) -and $row.gpColor -eq $l.tok.ink)
  Shot 'w28-final'
  $l = Show 'finished'; $f = Fx 'race-finished'
  $ldr = @($f.board | Where-Object { $_.cp -eq 1 })[0]; $p2 = @($f.board | Where-Object { $_.cp -eq 2 })[0]; $row = @($l.rows | Where-Object { $_.pl -eq ('#' + $ldr.num) })[0]
  ok "W28-A leader: after the flag the same, $($row.gp) (want $(G $p2.gap))" ($row.gp -eq (G $p2.gap))
  $l = Show 'green'; $ldr = @((Fx 'race-green').board | Where-Object { $_.cp -eq 1 })[0]; $row = @($l.rows | Where-Object { $_.pl -eq ('#' + $ldr.num) })[0]
  ok "W28-A leader: mid-race it is still the lap he is on ($($row.gp))" ($row.gp -eq 'LAP 31')
  # the 44 px gaps beside him, the labels
  $relJs = "(() => [].slice.call(document.querySelectorAll('#bRows .rr')).map(r => { const g = r.querySelector('.gp'), x = r.querySelector('.cx'), cs = getComputedStyle(g), cx = getComputedStyle(x), rg = document.createRange(); rg.selectNodeContents(g); const b = rg.getBoundingClientRect(), gb = g.getBoundingClientRect();" +
    " return { fs: cs.fontSize, h: Math.round(r.getBoundingClientRect().height), t: g.textContent, w: Math.round(b.width), colW: Math.round(gb.width), over: b.left < gb.left - 0.5 || b.right > gb.right + 0.5, cx: x.textContent, cxFs: cx.fontSize, cxColor: cx.color, cxCls: x.className, cxTT: cx.textTransform, hid: r.hidden }; }))()"
  $l = Show 'green'; $rj = (Cdp-Json "({ rows: $relJs })").rows
  ok "W28-A gaps: the two rows beside him are 44 px, the other gaps 32 px, every row still 44 px high ($(($rj | ForEach-Object { $_.fs }) -join ' '))" ($rj[2].fs -eq '44px' -and $rj[4].fs -eq '44px' -and @($rj | Where-Object { $_.h -ne 44 }).Count -eq 0 -and @(0, 1, 5, 6 | Where-Object { $rj[$_].fs -ne '32px' }).Count -eq 0)
  ok "W28-A gaps: the column holds them, nothing runs out of it ($($rj[2].t) $($rj[2].w) of $($rj[2].colW) px)" (@($rj | Where-Object { $_.over }).Count -eq 0 -and $rj[2].colW -ge 190)
  ok "W28-A labels: AHEAD and BEHIND in the CATCH slot, 20 px grey caps; none on the other rows ($($rj[2].cx) / $($rj[4].cx))" ($rj[2].cx -eq 'AHEAD' -and $rj[4].cx -eq 'BEHIND' -and $rj[2].cxFs -eq '20px' -and $rj[2].cxColor -eq $l.tok.ink3 -and $rj[4].cxColor -eq $l.tok.ink3 -and $rj[2].cxCls -match 'lbl' -and @(0, 1, 3, 5, 6 | Where-Object { $rj[$_].cx -ne '' }).Count -eq 0)
  Common 'w28-gaps' $l
  Shot 'w28-gaps'
  # a CATCH mark takes the slot's label place
  $l = & $edit "r.rel[2].trend = -0.3; r.rel[2].catch = 5; r.rel[4].trend = -0.3; r.rel[4].catch = 4"; $rj = (Cdp-Json "({ rows: $relJs })").rows
  ok "W28-A labels: with a CATCH / CAUGHT mark the label is not there ($($rj[2].cx) / $($rj[4].cx))" ($rj[2].cx -match '^CATCH 5 L$' -and $rj[4].cx -match '^CAUGHT 4 L$' -and $rj[2].cxCls -notmatch 'lbl')
  # a big gap still fits the column; the grid and the parade have no labels
  $l = & $edit "r.rel[2].trend = null; r.rel[4].trend = null; r.rel[2].gap = -99.999; r.rel[4].gap = 99.999"; $rj = (Cdp-Json "({ rows: $relJs })").rows
  ok "W28-A gaps: $($rj[2].t) / $($rj[4].t) at 44 px fit the column ($($rj[2].w) / $($rj[4].w) of $($rj[2].colW) px)" (@($rj | Where-Object { $_.over }).Count -eq 0)
  $l = Show 'grid'; $rj = (Cdp-Json "({ rows: $relJs })").rows
  ok "W28-A labels: none on the grid ($($rj[2].cx) / $($rj[4].cx)) and the QUAL times keep their size ($($rj[2].fs))" ($rj[2].cx -eq '' -and $rj[4].cx -eq '' -and $rj[2].fs -eq '28px')

  # ---- W28-C (findings-pass-24 items 4, 7, 8): one truth for the intervals, practice and the pits
  Section 'W28-C. the near rows'' INT is the relative''s figure, held figures grey; the practice hero and LAP VALID / CUT; the pit speed and clock'
  # item 4: race-relint, the relative's live gaps apart from the board's timing-point INT by tenths
  $l = Show 'relint'; Common 'relint' $l; $ri = Fx 'race-relint'
  $rowOf = { param($l, $cp) @($l.rows | Where-Object { $_.cls -notmatch 'head' -and $_.p -eq [string]$cp })[0] }
  $bOf = { param($cp) @($ri.board | Where-Object { $_.cp -eq $cp })[0] }
  $p3 = & $rowOf $l 3; $p4 = & $rowOf $l 4; $p5 = & $rowOf $l 5; $p2 = & $rowOf $l 2
  ok "W28-C 4. the board and the relative disagree in this fixture (INT P3 $((& $bOf 3).int) / P4 $((& $bOf 4).int) / P5 $((& $bOf 5).int); relative P3 -2.531, P5 +1.402, P2 -4.950)" ((& $bOf 4).int -eq 2.216 -and (& $bOf 3).int -eq 2.375 -and (& $bOf 5).int -eq 1.219)
  ok "W28-C 4. his row's INT is the relative's gap to the car ahead ($($p4.iv), the relative's P3 row $($l.B[1].gp))" ($p4.iv -eq (G 2.531) -and $l.B[1].gp -eq (G -2.531) -and $p4.ivColor -eq $l.tok.ink)
  ok "W28-C 4. the car behind him: INT = its relative gap ($($p5.iv), relative $($l.B[5].gp)); live, so its held mark does not dim it ($($p5.ivColor))" ($p5.iv -eq (G 1.402) -and $l.B[5].gp -eq (G 1.402) -and $p5.ivColor -eq $l.tok.ink)
  ok "W28-C 4. the car ahead of him: INT = its relative gap minus the gap of the car ahead of it, -2.531 - -4.950 ($($p3.iv))" ($p3.iv -eq (G 2.419))
  ok "W28-C 4. a row not next to him keeps the board's INT (P2 $($p2.iv)) and every GAP stays the board's (P4 $($p4.gp))" ($p2.iv -eq (G 3.622) -and $p4.gp -eq (G (& $bOf 4).gap))
  $held = @(8..12 | ForEach-Object { & $rowOf $l $_ }); $live6 = & $rowOf $l 6
  ok "W28-C 4. held figures (gOld / iOld, P8-P12): GAP and INT grey like the OLD rule; P6 not held stays ink ($(($held | ForEach-Object { $_.gpColor + '/' + $_.ivColor }) -join ' ') | $($live6.gpColor))" `
    (@($held | Where-Object { $_.gpColor -ne $l.tok.ink3 -or $_.ivColor -ne $l.tok.ink3 }).Count -eq 0 -and $live6.gpColor -eq $l.tok.ink -and $live6.ivColor -eq $l.tok.ink)
  ok "W28-C 4. the held rows keep their figures (P8 $($held[0].gp) $($held[0].iv))" ($held[0].gp -eq (G (& $bOf 8).gap) -and $held[0].iv -eq (G (& $bOf 8).int))
  $l = & $edit "r.lap.delta = null; r.lap.deltaPb = null"; Start-Sleep -Milliseconds 400; $h = Cdp-Json $heroJs
  ok "W28-C 4. D's hero says the same: AHEAD $($h.num), BEHIND $($h.num2) (the relative's -2.531 / +1.402)" ($h.num -eq (G -2.531) -and $h.ref -eq 'Ahead' -and $h.num2 -eq (G 1.402) -and $h.ref2 -eq 'Behind')
  Shot 'w28c-relint'
  $l = Show 'final' 'session-single' '{ flags: 2 }'; $l = & $edit "r.board.find(x => x.cp === 9).gOld = true"
  ok "W28-C 4. on the last lap a held GAP still dims; the leader's lead is never dimmed" (@($l.rows | Where-Object { $_.p -eq '9' })[0].gpColor -eq $l.tok.ink3 -and @($l.rows | Where-Object { $_.p -eq '1' })[0].gpColor -eq $l.tok.ink)

  # item 7: practice and qualifying, the hero slot and the lap chip
  $aJs = "(() => { const q = id => document.getElementById(id), cs = e => getComputedStyle(e), f = q('aFlag'), b = q('aBest');" +
    " return { posFs: cs(q('aPos')).fontSize, bestVis: !b.hidden && cs(b).display !== 'none', best: q('aBestT').textContent, bestFs: cs(q('aBestT')).fontSize, bestColor: cs(q('aBestT')).color," +
    " chip: f.textContent, chipVis: cs(f).visibility === 'visible', chipBg: cs(f).backgroundColor, chipFits: f.scrollWidth <= f.clientWidth + 1, chipW: Math.round(f.getBoundingClientRect().width), chipFs: cs(f).fontSize }; })()"
  $l = Show 'practice' 'session-single' '{ sessNum: 0, timeRemain: 1214.5 }'; Common 'w28c-practice' $l; $a = Cdp-Json $aJs; $pf = Fx 'race-practice'
  $pme = @($pf.board | Where-Object { $_.me })[0]; $ptb = @($pf.board | Where-Object { $_.cp -eq $pme.cp - 1 })[0]
  ok "W28-C 7. practice: the rank shrinks to 36 px ($($l.A.pos) $($a.posFs)); the 56 px slot is his best lap ($($a.best) $($a.bestFs))" ($l.A.pos -eq 'P6' -and $a.posFs -eq '36px' -and $a.bestVis -and $a.best -eq (T $pf.lap.best) -and $a.bestFs -eq '56px')
  ok "W28-C 7. practice: TO BEAT stays on zone D's right, the best lap of the car one place ahead ($($l.D.bestK) $($l.D.best), P$($ptb.cp) $(T $ptb.best))" ($l.D.bestK -eq 'To beat' -and $l.D.best -eq (T $ptb.best))
  ok "W28-C 7. practice, a flying lap that still counts: LAP VALID in green in the flag's slot, fitting it ($($a.chip) $($a.chipBg) $($a.chipW) px, $($a.chipFs))" ($a.chip -eq 'LAP VALID' -and $a.chipVis -and $a.chipBg -eq $l.tok.gain -and $a.chipFits -and $a.chipW -eq 200)
  Shot 'w28c-practice-hero'
  $l = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 252 }'; Common 'w28c-qualifying' $l; $a = Cdp-Json $aJs; $qf = Fx 'race-qualifying'
  $qtb = @($qf.board | Where-Object { $_.cp -eq 2 })[0]
  ok "W28-C 7. qualifying: P3 at 36 px, his best $($a.best) at 56 px, TO BEAT $($l.D.best) in D" ($l.A.pos -eq 'P3' -and $a.posFs -eq '36px' -and $a.best -eq (T $qf.lap.best) -and $l.D.bestK -eq 'To beat' -and $l.D.best -eq (T $qtb.best))
  ok "W28-C 7. qualifying, off track since the line: LAP CUT in red ($($a.chip) $($a.chipBg))" ($a.chip -eq 'LAP CUT' -and $a.chipVis -and $a.chipBg -eq $l.tok.loss -and $a.chipFits)
  Shot 'w28c-qualifying-cut'
  $null = Cdp-Eval "RacePage.flagFrom = () => 'blue'; 1"; Start-Sleep -Milliseconds 400; $a = Cdp-Json $aJs
  ok "W28-C 7. on a flying lap the lap chip keeps the slot under a blue flag (the light box and the glow show the flag) ($($a.chip))" ($a.chip -eq 'LAP CUT')
  $l = & $edit "delete r.lapOk"; $a = Cdp-Json $aJs
  ok "W28-C 7. not on a flying lap (no lapOk): the flag chip as before ($($a.chip))" ($a.chip -eq 'BLUE')
  $null = Cdp-Eval "RacePage.flagFrom = null; 1"
  $l = Show 'qualifying' 'session-single' '{ sessNum: 1, timeRemain: 252 }'; $l = & $edit "r.board.forEach(b => { if (b.cp === 2) b.cp = 3; else if (b.me) b.cp = 1; }); r.fastest = { idx: r.me.idx, t: r.lap.best }"; $a = Cdp-Json $aJs
  ok "W28-C 7. P1 with the class's fastest lap: the best lap purple, no TO BEAT ($($a.bestColor) $($l.D.bestK))" ($a.bestColor -eq $l.tok.purple -and $l.D.bestK -ne 'To beat')
  $l = Show 'green'; $a = Cdp-Json $aJs
  ok "W28-C 7. in a race nothing changes: P4 at 56 px, no best-lap slot ($($a.posFs) $($a.bestVis))" ($a.posFs -eq '56px' -and -not $a.bestVis)
  $l = & $edit "r.lapOk = false"; $a = Cdp-Json $aJs
  ok "W28-C 7. a race ignores lapOk (no LAP chip) ('$($a.chip)')" ($a.chip -eq '')

  # item 8: pit road (race-pit: made-up irdash pit object, no recorded frame set has him on pit road)
  $l = Show 'pit'; Common 'w28c-pit' $l; $h = Cdp-Json $heroJs; $pt = (Fx 'race-pit').pit
  ok "W28-C 8. on pit road the hero is his speed against the limit, whole km/h: $($h.num) $($h.ref) (71.8 / 72.42)" ($h.num -eq '72 / 72' -and $h.ref -eq 'KM/H' -and $h.cls -match '\bpitd\b' -and $h.cls -notmatch '\bover\b' -and $h.color -eq $l.tok.ink -and [double]($h.fs -replace 'px', '') -ge 72)
  ok "W28-C 8. the pit clock on the second line, s.s: $($h.num2) $($h.ref2)" ($h.twoVis -and $h.num2 -eq '12.4' -and $h.ref2 -eq 'Pit time')
  ok "W28-C 8. no AHEAD / BEHIND while on pit road" ($h.ref -ne 'Ahead' -and $h.ref2 -ne 'Behind')
  Shot 'w28c-pit-hero'
  $l = & $edit "r.pit.kmh = 79.2; r.pit.t = 3.06"; $h = Cdp-Json $heroJs
  ok "W28-C 8. over the limit: red ($($h.num) $($h.color), clock $($h.num2))" ($h.num -eq '79 / 72' -and $h.cls -match '\bover\b' -and $h.color -eq $l.tok.loss -and $h.num2 -eq '3.1')
  Common 'w28c-pit-over' $l; Shot 'w28c-pit-over'
  $l = & $edit "r.pit.limit = null; r.pit.t = null"; $h = Cdp-Json $heroJs
  ok "W28-C 8. no limit in the session text and no clock yet: the speed alone, no second line ($($h.num) two $($h.twoVis))" ($h.num -eq '79' -and $h.ref -eq 'KM/H' -and -not $h.twoVis)
  $l = & $edit "r.pit = { onRoad: false, limiter: false, loss: null, rejoin: null }"; $h = Cdp-Json $heroJs; $pm = Fx 'race-pit'; $x = & $nb $pm
  ok "W28-C 8. off pit road: the hero rule again, AHEAD ($($h.num) $($h.ref), $($h.ref2))" ($h.ref -eq 'Ahead' -and $h.num -eq (G (-(IntOf $pm $x.me))) -and $h.ref2 -eq 'Behind' -and $h.cls -notmatch 'pitd')
  $l = Show 'pit-rejoin'; $h = Cdp-Json $heroJs
  ok "W28-C 8. an irdash without the pit speed: the hero rule as before ($($h.num) $($h.ref))" ($h.ref -eq 'Ahead')

  Open-Page
  Start-Sleep -Milliseconds 700
  $l = Cdp-Json '__look()'; Common 'nodata' $l
  ok "no data: every zone shows the dash in its place; the strip says 'Waiting' ($($l.A.pos) | $($l.A.lap) | $($l.D.num))" ($l.A.pos -eq $dash -and $l.A.lap -eq 'Waiting' -and $l.A.fuel -eq 'FUEL' -and $l.D.last -eq $dash -and $l.D.num -eq $dash -and $l.raceCls -match 'nodata')
  ok "no data: E says so in its place ($(@($l.rows).Count) row)" (@($l.rows).Count -ge 1 -and $l.rows[0].nm -eq $dash)
  Shot 'nodata'

  # W11-D (findings-pass-9 item 9): WAITING names the drive in the strip: MY DRIVE's pick (the state push's mydrive part), or the
  # session's car and track when iRacing already knows them; short forms in caps, ink-2 beside the word; nothing else changes
  $wjs = "(() => { const q = s => document.querySelector(s), t = s => q(s) ? q(s).textContent : null, cs = s => q(s) ? getComputedStyle(q(s)) : {};" +
    " return { word: t('#aLap .word'), car: t('#aLap .dv .dc'), trk: t('#aLap .dv .dt'), dv: t('#aLap .dv'), col: cs('#aLap .dv').color, fs: cs('#aLap .dv').fontSize," +
    " tt: cs('#aLap .dv').textTransform, ink2: (() => { const p = document.createElement('i'); p.style.color = 'var(--ink-2)'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; })()," +
    " wordTop: q('#aLap .word').getBoundingClientRect().bottom, dvTop: q('#aLap .dv') ? q('#aLap .dv').getBoundingClientRect().bottom : 0 }; })()"
  $null = Cdp-Eval "__push({ mydrive: { pick: { mode: 'race', car: 'Toyota GR86', track: 'Road America', layout: 'Full Course', series: 'Toyota GR86 Cup by SIMAGIC' } } }); 1"; Start-Sleep -Milliseconds 700
  $l = Cdp-Json '__look()'; Common 'waiting' $l
  $w = Cdp-Json $wjs
  ok "waiting: the pick in the strip after WAITING: '$($w.word)' + '$($w.dv)' (GR86 · ROAD AMERICA)" ($w.word -eq 'Waiting' -and $w.car -eq 'GR86' -and $w.trk -eq 'ROAD AMERICA' -and $w.dv -eq "GR86 $([char]0xB7) ROAD AMERICA")
  ok "waiting: the drive is a quiet label: ink-2, 36 px, caps, on the word's line ($($w.col) / $($w.fs) / bottoms $([math]::Round($w.wordTop)) $([math]::Round($w.dvTop)))" ($w.col -eq $w.ink2 -and $w.fs -eq '36px' -and $w.tt -eq 'uppercase' -and [math]::Abs($w.wordTop - $w.dvTop) -lt 12)
  ok "waiting: nothing else changes (the dashes, FUEL, the empty standings, nodata) ($($l.A.pos) | $($l.D.last) | $($l.rows[0].nm))" ($l.A.pos -eq $dash -and $l.A.fuel -eq 'FUEL' -and $l.D.last -eq $dash -and $l.D.num -eq $dash -and $l.rows[0].nm -eq $dash -and $l.raceCls -match 'nodata')
  ok "waiting: the drive is inside the strip (zone A)" ((Cdp-Eval "(() => { const a = document.getElementById('zA').getBoundingClientRect(), d = document.querySelector('#aLap .dv').getBoundingClientRect(); return d.left >= a.left && d.right <= a.right && d.top >= a.top && d.bottom <= a.bottom; })()") -eq $true)
  ok "waiting (W19-C): the relative, the map, the lap panel and the right board are hidden; the head with WAITING and the drive stays" ((Cdp-Eval "(() => ['zB','zC','zD','zE'].every(i => getComputedStyle(document.getElementById(i)).visibility === 'hidden') && getComputedStyle(document.getElementById('zA')).visibility === 'visible' && document.querySelector('#aLap .dv') !== null)()") -eq $true)
  Shot 'waiting'
  $null = Cdp-Eval "__push({ session: __fx['session-single-gr86'] }); 1"; Start-Sleep -Milliseconds 700
  $w = Cdp-Json $wjs
  ok "waiting: iRacing already knows the session: its car and track win over the pick ('$($w.dv)')" ($w.word -eq 'Waiting' -and $w.dv -eq "GR86 $([char]0xB7) ROAD ATLANTA")
  $null = Cdp-Eval "__push({ session: null, mydrive: { pick: { mode: 'test', car: '', track: 'Virginia International Raceway' } } }); 1"; Start-Sleep -Milliseconds 700
  $w = Cdp-Json $wjs
  ok "waiting: a pick with a track only: the track alone, no separator ('$($w.dv)')" ($w.dv -eq 'VIRGINIA' -and $w.car -eq $null)
  $null = Cdp-Eval "__push({ mydrive: null }); 1"; Start-Sleep -Milliseconds 700
  $w = Cdp-Json $wjs
  ok "waiting: no pick and no session: WAITING alone, as before ('$($w.dv)')" ($w.word -eq 'Waiting' -and $w.dv -eq $null)

  $null = Cdp-Eval "__push({ session: __fx['session-single'], race: __fx['race-green'] }); __run({}); 1"; Start-Sleep -Milliseconds 1000
  $null = Cdp-Eval "__stop(); RacePage.frameAt = performance.now() - 11500; 1"; Start-Sleep -Milliseconds 600
  $l = Cdp-Json '__look()'; Common 'frozen' $l
  ok "frozen: the screen stays, greyed, and says 'NO DATA 12 S' (caps, R6 I16) ($($l.A.stale))" ($l.raceCls -match 'stale' -and $l.A.stale -eq 'NO DATA 12 S' -and $l.A.pos -eq 'P4' -and @($l.rows).Count -eq 20)
  Shot 'frozen'

  # ------------------------------------------------------------------ 2. cadence
  Section '2. cadence (10 s, every gap and the delta moving 20x)'
  Open-Page
  $null = Cdp-Eval "__push({ session: __fx['session-single'] }); __live('race-green', { wobble: 0.6, rate: 20 }); __run({ wobble: 0.4, rate: 20, move: true }); 1"
  Start-Sleep -Milliseconds 800
  $null = Cdp-Eval @'
(() => { window.__mut = {}; window.__draws = []; let d0 = RacePage.drawn;
  const watch = (key, el) => { window.__mut[key] = []; let last = el.textContent;
    new MutationObserver(() => { const t = el.textContent; if (t !== last) { window.__mut[key].push({ at: performance.now(), from: last, to: t, draw: RacePage.drawn }); last = t; } }).observe(el, { childList: true, characterData: true, subtree: true }); };
  watch('delta', document.getElementById('dNum')); watch('clock', document.querySelector('#dSec .clk'));
  document.querySelectorAll('#bRows .rr .gp').forEach((el, i) => watch('rel' + i, el));
  document.querySelectorAll('#eRows .row .gp').forEach((el, i) => watch('gap' + i, el));
  document.querySelectorAll('#eRows .row .iv').forEach((el, i) => watch('int' + i, el));
  return 1; })()
'@
  Start-Sleep -Seconds 10
  $mut = Cdp-Json "(() => { __stop(); return window.__mut; })()"
  $worst = 0; $twice = 0; $total = 0; $keys = 0; $thou = 0; $back = 0
  foreach ($p in $mut.PSObject.Properties) {
    $ev = @($p.Value); if (-not $ev.Count) { continue }; $keys++; $total += $ev.Count
    for ($i = 0; $i -lt $ev.Count; $i++) {
      $n = 1; for ($j = $i + 1; $j -lt $ev.Count -and ($ev[$j].at - $ev[$i].at) -lt 1000; $j++) { $n++ }
      if ($n -gt $worst) { $worst = $n }
      if ($i -gt 0 -and $ev[$i].draw -eq $ev[$i - 1].draw) { $twice++ }
      if ($i -gt 0 -and $ev[$i].to -eq $ev[$i - 1].from -and ($ev[$i].at - $ev[$i - 1].at) -lt 200) { $back++ }
      $a = $ev[$i].from -replace '[^\d.]', ''; $b = $ev[$i].to -replace '[^\d.]', ''
      if ($a -match '^\d+\.\d{3}$' -and $b -match '^\d+\.\d{3}$' -and $a.Substring(0, $a.Length - 1) -eq $b.Substring(0, $b.Length - 1)) { $thou++ }
    }
  }
  "  info $total text changes over $keys cells in 10 s; $thou of them only in the thousandth"
  ok "2. every digit may change: $total changes in 10 s, $thou of them in the thousandth alone (the old tenths rule held those back)" ($total -gt 200 -and $thou -gt 10)
  ok "2. no text changed more than 4 times in any second (worst $worst)" ($worst -le 4)
  ok "2. never twice inside one draw ($twice) and never A-B-A inside 200 ms ($back): no flicker" ($twice -eq 0 -and $back -eq 0)
  ok "2. the relative and the delta were written on most draws (delta $(@($mut.delta).Count), the first relative gap $(@($mut.rel0).Count) in 10 s)" (@($mut.delta).Count -ge 20 -and @($mut.rel0).Count -ge 20)
  Cdp-Close

  # contact sheets: the state pictures four to a 1920 x 1080 sheet (half size), so all of them can be looked at together
  Add-Type -AssemblyName System.Drawing
  $pics = @('green', 'multiclass', 'chips', 'unknown', 'timed', 'caution', 'pit-rejoin', 'pit-rejoin-far', 'pit-rejoin-multi', 'practice', 'qualifying', 'practice-best', 'big-field',
    'fuel-short', 'fuel-save', 'fuel-restale', 'fuel-measuring', 'pit', 'gallons', 'flag', 'nodata', 'waiting', 'frozen', '24-cars', 'r4-pack') | ForEach-Object { Join-Path $shots "race-$_.png" } | Where-Object { Test-Path $_ }
  $n = 0
  for ($s = 0; $s -lt $pics.Count; $s += 4) {
    $n++; $bmp = New-Object Drawing.Bitmap 1920, 1080; $gr = [Drawing.Graphics]::FromImage($bmp); $gr.Clear([Drawing.Color]::Black)
    for ($k = 0; $k -lt 4 -and $s + $k -lt $pics.Count; $k++) {
      $im = [Drawing.Image]::FromFile($pics[$s + $k]); $gr.DrawImage($im, ($k % 2) * 960, [math]::Floor($k / 2) * 540, 960, 540); $im.Dispose()
      $gr.DrawString([IO.Path]::GetFileNameWithoutExtension($pics[$s + $k]), (New-Object Drawing.Font 'Segoe UI', 14), [Drawing.Brushes]::Magenta, ($k % 2) * 960 + 6, [math]::Floor($k / 2) * 540 + 4)
    }
    $gr.Dispose(); $bmp.Save((Join-Path $shots "race-v3-sheet-$n.png")); $bmp.Dispose()
  }
  ok "contact sheets of the $($pics.Count) state pictures: tests\shots\rework\race-v3-sheet-1..$n.png" ($n -ge 5)

  # ------------------------------------------------------------------ 5 + 6. the pretend irdash: the replay and the switch
  Section '5-6. the 12 Nov replay through the pretend irdash'
  $race = Join-Path $root 'tests\fixtures\race-12nov.ibt'
  if (-not (Test-Path $race)) { '  skip tests\fixtures\race-12nov.ibt is not here (tests\tools-test.ps1 builds it)' }
  else {
    & (Join-Path $tools 'pretend-irdash.ps1') -Port 8311 -Stop | Out-Null
    $null = & (Join-Path $tools 'pretend-irdash.ps1') -Port 8311 -Ibt $race -Speed 20 -Www (Join-Path $root 'dash\www') -Loop
    $pret = $true
    $racing = 'ShellRace.on && !document.getElementById("raceHost").hidden && Shell.cur === ""'
    $atHome = '!ShellRace.on && document.getElementById("raceHost").hidden && Shell.cur === "home"'
    Cdp-Open 'http://localhost:8311/app/index.html?intro=0' -Port 9393
    ok 'the shell is up on the pretend irdash (one stream, the session from the 12 Nov file)' (Wait-Until 'window.Shell && data.online && !!data.state.session' 15)
    ok 'not driving: HOME shows, the race screen does not' ((Cdp-Eval $atHome) -eq $true)
    ok 'the race page is loaded in its frame and borrows HOME''s connection' (Wait-Until '(() => { const w = document.getElementById("raceFrame").contentWindow; return !!(w.RacePage && w.data && w.data.__borrowed); })()' 10)
    Push-Part 'rig' $driveOn
    $t0 = Get-Date
    $on = Wait-Until $racing 5
    $took = [math]::Round(((Get-Date) - $t0).TotalMilliseconds)
    ok "6. rig.driving true with fresh frames: the race screen covers HOME ($took ms after the push)" ($on -and $took -lt 1500)
    ok "6. the one stream now asks for the race set ($(Cdp-Eval 'data.url'))" (Wait-Until '/[?&]set=race/.test(data.url) && data.set === "race"' 5)
    ok '6. the race page gets the race set''s frames through HOME (CarIdxClassPosition and SessionNum in, Speed not; the .ibt has no IsReplayPlaying)' (Wait-Until '(() => { const v = document.getElementById("raceFrame").contentWindow.RacePage.v; return !!(v && "CarIdxClassPosition" in v && "SessionNum" in v && !("Speed" in v)); })()' 6)
    Start-Sleep -Seconds 3
    $null = Cdp-Eval '(() => { const w = document.getElementById("raceFrame").contentWindow; w.__mut = {}; w.document.querySelectorAll("#race b, #race span").forEach((el, i) => { let last = el.textContent; w.__mut[i] = []; new w.MutationObserver(() => { if (el.textContent !== last) { last = el.textContent; w.__mut[i].push(performance.now()); } }).observe(el, { childList: true, characterData: true, subtree: true }); }); return 1; })()'
    $null = Get-J 'http://localhost:8312/__reset'
    Start-Sleep -Seconds 20
    $s = Get-J 'http://localhost:8312/__stats'
    $n = 0; $by = @(); foreach ($p in $s.routes.PSObject.Properties) { if ($p.Name -eq '/stream') { continue }; $n += $p.Value.count; $by += "$($p.Name) x$($p.Value.count)" }
    $opens = $(if ($s.routes.'/stream') { $s.routes.'/stream'.count } else { 0 }); $n += $opens
    $rate = [math]::Round($n / 20, 2)
    "  info driving on the replay: $n requests in 20 s besides the open stream ($($by -join ', ')), $opens stream opens, $($s.frames) frames"
    ok "5. requests besides the stream while driving: $rate / s (ceiling 1)" ($rate -le 1)
    $worst = Cdp-Eval '(() => { const w = document.getElementById("raceFrame").contentWindow; let worst = 0; for (const k in w.__mut) { const a = w.__mut[k]; for (let i = 0; i < a.length; i++) { let n = 1; for (let j = i + 1; j < a.length && a[j] - a[i] < 1000; j++) n++; if (n > worst) worst = n; } } return worst; })()'
    ok "2. on the 20x replay no text on the race screen changed more than 4 times in a second (worst $worst)" ([int]$worst -le 4)
    Cdp-Shot (Join-Path $shots 'race-replay.png'); ok 'picture tests\shots\rework\race-replay.png' $true
    $rp = Cdp-Json '(() => { const d = document.getElementById("raceFrame").contentDocument; return { pos: d.getElementById("aPos").textContent, of: d.getElementById("aOf").textContent, lap: d.getElementById("aLap").textContent }; })()'
    ok "the replay (only his own car in the file's arrays, an older irdash race part): his position, the entry list and the lap counter ($($rp.pos) $($rp.of) | $($rp.lap))" ($rp.of -eq '/19' -and $rp.pos -match '^P\d+$' -and $rp.lap -match '^LAP')

    $null = Cdp-Eval 'window.__realOnFrame = ShellRace.frame; ShellRace.frame = function () { }; 1'          # frames stop reaching the shell (a hung sim)
    ok '6. a stale frame (hung sim) with rig.driving still true: HOME is back (3 s stale + 5 s)' (Wait-Until $atHome 12)
    $null = Cdp-Eval 'ShellRace.frame = window.__realOnFrame; 1'
    ok '6. frames again: the race screen is back' (Wait-Until $racing 5)
    $null = Cdp-Eval 'ShellRace.frame = function (v) { window.__realOnFrame.call(ShellRace, Object.assign({}, v, { IsReplayPlaying: 1 })); }; 1'
    ok '6. a replay in the sim (IsReplayPlaying): HOME is back after 5 s' (Wait-Until $atHome 9)
    $null = Cdp-Eval 'ShellRace.frame = window.__realOnFrame; 1'
    ok '6. out of the replay: the race screen is back' (Wait-Until $racing 5)
    $null = Get-J 'http://localhost:8312/__fault?mode=down'
    ok '6. irdash down: HOME is back after 5 s (it can say "Paddock program not running")' (Wait-Until "$atHome && !data.online" 12)
    $null = Get-J 'http://localhost:8312/__fault?mode=ok'
    ok '6. irdash back: the race screen is back' (Wait-Until $racing 20)

    Push-Part 'rig' $driveOff
    Start-Sleep -Seconds 3
    ok '6. 3 s after driving ends: still the race screen (a tow or a reset does not flick it)' ((Cdp-Eval 'ShellRace.on && !document.getElementById("raceHost").hidden') -eq $true)
    ok '6. about 5 s after it ends HOME is back' (Wait-Until $atHome 4)
    ok "6. and the stream asks for the shell's four channels again ($(Cdp-Eval 'data.set + "|" + (data.vars || []).join()'))" (Wait-Until 'data.set === "" && (data.vars || []).join() === "SessionFlags,IsReplayPlaying,IsOnTrack,SessionNum"' 5)
    Cdp-Close
    Cdp-Open 'http://localhost:8311/app/index.html?intro=0&race=1' -Port 9394
    ok '6. ?race=1 shows the race screen with rig.driving false' (Wait-Until 'window.ShellRace && ShellRace.on && !document.getElementById("raceHost").hidden' 8)
    Cdp-Close
    Push-Part 'rig' $driveOn
    $null = Get-J 'http://localhost:8312/__reset'
    Cdp-Open 'http://localhost:8311/app/index.html?intro=0' -Port 9396
    $null = Wait-Until $racing 10
    Start-Sleep -Seconds 3
    $s = Get-J 'http://localhost:8312/__stats'
    $opens = $(if ($s.routes.'/stream') { $s.routes.'/stream'.count } else { 0 })
    ok "6. driving at the first frame: the stream opened $opens times (idle, then the race set; no HOME-variables stream in between) ($(Cdp-Eval 'data.url'))" ($opens -eq 2 -and (Cdp-Eval 'data.set') -eq 'race')
    Cdp-Close
    Push-Part 'guest' '{"active":true}'
    Cdp-Open 'http://localhost:8311/app/index.html?intro=0' -Port 9395
    Start-Sleep -Seconds 4
    ok '6. Friends mode on: no race screen (the guest view is theirs)' ((Cdp-Eval '!ShellRace.on && data.rig.driving && !!(data.state.guest && data.state.guest.active)') -eq $true)
    Cdp-Close
  }
} catch {
  $script:fail++; "  FAIL  the test stopped: $($_.Exception.Message) ($($_.InvocationInfo.PositionMessage))"
} finally {
  Cdp-Close
  if ($pret) { & (Join-Path $tools 'pretend-irdash.ps1') -Port 8311 -Stop | Out-Null }
}
"$($script:pass) passed, $($script:fail) failed."
if ($script:fail -gt 0 -or $script:pass -eq 0) { exit 1 }
