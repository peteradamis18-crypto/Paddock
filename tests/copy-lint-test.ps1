# copy-lint-test.ps1 (W2-5) - offline: no sentences on THE RACE SCREEN, enforced. Peter, 14 Nov: "need to remove sentences and slop
# from the app, your thinking becomes slop on the UI". The sibling of tests\design-lint-test.ps1 (that one reads the files for colours
# and sizes; this one reads what the page actually shows).
# Headless Chrome on dash\www\v2\race.html with the stand-in data.js (tests\tools\race-stub.js), never irdash:
#   A. every fixture state (tests\fixtures\race\*.json: green, short, save, measuring, re-measuring, caution, pit road, rejoin, gallons,
#      practice, qualifying, timed, multiclass), every flag flash, no data, the feed frozen;
#   B. Peter's real race of 14 Nov 21:27 (tests\tools\race-real-timeline.cs: his .ibt + irdash's field log) played at 40x.
# Every visible text node on the page is collected while it runs, and:
#   1. no text node has more than 3 words, except a driver's or a class's name (a word = a token with a letter or a digit)
#   2. no full stop (a "." not followed by a digit: 1:33.832 is a number), no "you", "your", "will" or "please" outside a name
#   3. the fuel chip in the strip (1000x, PLAN 2 zone A) is one of: FUEL 22.5 LAPS 8.1 / 21 | FUEL 22.5 | FUEL | PIT · 24 L (card R6: two label/value pairs)
#      (GAL in place of L when his iRacing is set to imperial)
#   4. the lint bites: the old sentences are caught
# Every word the page showed is written to tests\last\race-words.txt.
#   powershell -ExecutionPolicy Bypass -File tests\copy-lint-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $root 'tests\tools'
. (Join-Path $tools 'cdp-lib.ps1')
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$lastDir = Join-Path $root 'tests\last'; New-Item -ItemType Directory -Force $lastDir | Out-Null
$page = 'file:///' + ((Join-Path $root 'dash\www\v2\race.html') -replace '\\', '/')
$outline = Join-Path $root 'dash\maps\t127-roadatlanta-full.json'
$ibt = 'C:\Users\peter\OneDrive\Documents\iRacing\telemetry\toyotagr86_roadatlanta full 2026-11-14 21-27-47.ibt'
$fieldLog = 'C:\Users\peter\iRacingDeck\vault\field\f20261114-212650-2.json'
'COPY LINT on the race screen (W2-5)'

$fx = @{}
foreach ($f in Get-ChildItem (Join-Path $root 'tests\fixtures\race') -Filter *.json) { $fx[$f.BaseName] = [IO.File]::ReadAllText($f.FullName) }
$fxJs = '{' + (($fx.Keys | Sort-Object | ForEach-Object { '"' + $_ + '":' + $fx[$_] }) -join ',') + '}'
$stub = [IO.File]::ReadAllText((Join-Path $tools 'race-stub.js'), [Text.Encoding]::UTF8).Replace('__FX__', $fxJs).Replace('__OUTLINE__', ('file:///' + ($outline -replace '\\', '/')))

# the collector and the rules, in the page: every visible text node of #race, 10 times a second
$lint = @'
(function () {
  window.__seen = {}; window.__fuel = {};
  // a name may be longer than 3 words or end in "." (iRacing's names; shortName cuts a long one with "."): car rows, the gap cells, the class header
  // (1000x: the standings rows, the relative rows, the class header)
  var isName = function (el) { return !!(el.closest('.row:not(.ghost):not(.empty-row):not(.head):not(.gap) .nm') || el.closest('.rr .nm') || el.closest('.row.head .p')); };
  window.__words = function (t) { return t.split(/\s+/).filter(function (w) { return /[A-Za-z0-9]/.test(w); }); };
  window.__bad = function (t, name) {
    var why = [];
    if (!name && __words(t).length > 3) why.push('more than 3 words');
    if (!name && /\.(?!\d)/.test(t)) why.push('a full stop');
    if (!name && /\b(you|your|will|please)\b/i.test(t)) why.push('you / your / will / please');
    return why;
  };
  var vis = function (el) { if (!el || el.hidden) return false; var cs = getComputedStyle(el); return cs.visibility !== 'hidden' && cs.display !== 'none' && +cs.opacity > 0.05; };
  setInterval(function () {
    var root = document.getElementById('race'); if (!root) return;
    var walk = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    while (walk.nextNode()) {
      var n = walk.currentNode, el = n.parentElement, t = n.nodeValue.replace(/\s+/g, ' ').trim();
      if (!t || t === '·') continue;
      var anc = el, ok = true; while (anc && anc !== document.body) { if (!vis(anc)) { ok = false; break; } anc = anc.parentElement; } if (!ok) continue;
      var name = isName(el), key = (name ? 'name:' : '') + t;
      if (!__seen[key]) __seen[key] = { t: t, name: name, why: __bad(t, name), where: (el.id || el.className || el.tagName) };
    }
    var f = document.getElementById('aFuel'); if (f && vis(f)) __fuel[f.innerText.replace(/\s+/g, ' ').trim()] = 1;
  }, 100);
})();
'@

try {
  Cdp-Open 'about:blank' -Port 9398 -Extra @('--allow-file-access-from-files')
  $null = Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = $stub + "`n" + $lint }

  Section 'A. every fixture state, every flag, no data, frozen'
  $null = Cdp 'Page.navigate' @{ url = $page }
  $up = $false; for ($i = 0; $i -lt 40; $i++) { Start-Sleep -Milliseconds 150; if ((Cdp-Eval '!!(window.RacePage && RacePage.eSlots.length && window.__seen)') -eq $true) { $up = $true; break } }
  ok 'race.html started with the stand-in data.js and the collector' $up
  Start-Sleep -Milliseconds 600                      # no data first
  # every fixture (1000x: the frames come from the pushed race part's board and _track, tests\tools\race-stub.js)
  $states = @("__push({ session: __fx['session-single'], race: __fx['race-green'] }); __run({});")
  foreach ($n in 'short', 'save', 'measuring', 'restale', 'caution', 'pit', 'pit-rejoin', 'pit-rejoin-far', 'gallons', 'unknown', 'chips') { $states += "__push({ race: __fx['race-$n'] }); __run({});" }
  $states += "__push({ race: __fx['race-practice'] }); __run({ sessNum: 0, timeRemain: 1214.5 });"
  $states += "__push({ race: __fx['race-qualifying'] }); __run({ sessNum: 1, timeRemain: 252 });"
  $states += "__push({ race: __fx['race-timed'] }); __run({ timeRemain: 1330 });"
  $states += "__push({ session: __fx['session-multi3'], race: __fx['race-multiclass'] }); __run({});"
  $states += "__push({ session: __fx['session-multi'], race: __fx['race-pit-rejoin-multi'] }); __run({});"
  # card R6: the phases, the penalties, the small and the big field
  $states += "__push({ session: __fx['session-single'], race: __fx['race-grid'] }); __run({ timeRemain: 42 });"
  $states += "__push({ race: __fx['race-formation'] }); __run({ timeRemain: 95 });"
  foreach ($n in 'lap1', 'final', 'finished', 'black') { $states += "__push({ race: __fx['race-$n'] }); __run({});" }
  $states += "__push({ race: Object.assign({}, __fx['race-black'], { pen: 'repair' }) }); __run({});"
  $states += "__push({ race: Object.assign({}, __fx['race-black'], { pen: 'dq' }) }); __run({});"
  $states += "__push({ session: __fx['session-three'], race: __fx['race-three'] }); __run({});"
  $states += "__push({ session: __fx['session-multi4'], race: __fx['race-sixty'] }); __run({});"
  # card R7: twelve cars (72 px rows), the long race with a pit call, the gap trend, the last five laps, the last stops; SAVE and NO STOP;
  # the grid's BEST HERE; practice's TO BEAT
  $states += "__push({ session: __fx['session-twelve'], race: __fx['race-twelve'] }); __run({});"
  $states += "__push({ session: __fx['session-single'], race: __fx['race-pitcall'] }); __run({});"
  $states += "__push({ race: Object.assign({}, __fx['race-pitcall'], { fuel: Object.assign({}, __fx['race-pitcall'].fuel, { stops: 1, save: 0.12, state: 'save' }) }) }); __run({});"
  $states += "__push({ race: Object.assign({}, __fx['race-green'], { fuel: Object.assign({}, __fx['race-green'].fuel, { stops: 0 }) }) }); __run({});"
  $states += "__push({ race: __fx['race-grid'] }); __run({ timeRemain: 42 });"
  $states += "__push({ race: __fx['race-practice'] }); __run({ sessNum: 0, timeRemain: 1214.5 });"
  # card R8: the time left under ten minutes (practice, a timed race), the grid's QUAL, a white class plate
  $states += "__push({ race: __fx['race-practice'] }); __run({ sessNum: 0, timeRemain: 295 });"
  $states += "__push({ race: __fx['race-timed'] }); __run({ timeRemain: 295 });"
  $states += "__push({ race: __fx['race-formation'] }); __run({ timeRemain: 95 });"
  $states += "(() => { const s = JSON.parse(JSON.stringify(__fx['session-multi3'])); s.DriverInfo.Drivers.forEach(d => { if (String(d.CarClassID) === '4083') { d.CarClassColor = '0xffffff'; d.CarClassShortName = 'Test car'; } }); __push({ session: s, race: __fx['race-multiclass'] }); })(); __run({});"
  $states += "__push({ session: __fx['session-single'] }); __live('race-green', { wobble: 0.6, rate: 20 }); __run({ wobble: 0.4, rate: 20, move: true });"
  foreach ($s in $states) { $null = Cdp-Eval ($s + ' 1'); Start-Sleep -Milliseconds 700 }
  foreach ($fl in 'black', 'orange', 'warning', 'checkered', 'red', 'yellow', 'blue', 'white', 'green') {
    $null = Cdp-Eval "window.__flag = '$fl'; 1"; Start-Sleep -Milliseconds 450; $null = Cdp-Eval "window.__flag = ''; 1"; Start-Sleep -Milliseconds 300
  }
  $null = Cdp-Eval "__stop(); RacePage.frameAt = performance.now() - 11500; 1"; Start-Sleep -Milliseconds 600
  $nA = [int](Cdp-Eval 'Object.keys(__seen).length')
  ok "A. the fixture states showed $nA different texts" ($nA -gt 60)

  Section 'B. the real race of 14 Nov at 40x'
  if (-not (Test-Path $ibt) -or -not (Test-Path $fieldLog)) { '  skip the 14 Nov race files are not on this PC' }
  else {
    $tmp = Join-Path $env:TEMP "copy-lint-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
    try {
      $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'; $exe = Join-Path $tmp 'timeline.exe'; $tl = Join-Path $tmp 'tl.js'
      $null = & $csc /nologo /target:exe "/out:$exe" /r:System.Web.Extensions.dll (Join-Path $tools 'race-real-timeline.cs') (Join-Path $root 'dash\src\fuel.cs') (Join-Path $root 'dash\src\lapstore.cs') (Join-Path $root 'dash\src\ibtfile.cs') 2>&1
      $p = New-Object Diagnostics.ProcessStartInfo $exe; $p.Arguments = '"' + $ibt + '" "' + $fieldLog + '" "' + $tl + '"'; $p.UseShellExecute = $false; $p.RedirectStandardOutput = $true; $p.CreateNoWindow = $true
      $pr = [Diagnostics.Process]::Start($p); try { $pr.PriorityClass = 'BelowNormal' } catch { }; $null = $pr.StandardOutput.ReadToEnd(); $pr.WaitForExit()
      ok 'the real race feed was built from the .ibt and the field log' (Test-Path $tl)
      $null = Cdp-Eval ("(() => { RacePage.flagFrom = () => ''; const s = document.createElement('script'); s.src = '" + ('file:///' + ($tl -replace '\\', '/')) + "'; document.head.appendChild(s); return 1; })()")
      ok 'the feed is in the page' (Wait-Until '!!window.__tl' 20)
      $before = [int](Cdp-Eval 'Object.keys(__seen).length')
      $null = Cdp-Eval "(() => { const E = __tl.entries; let i = 0; __push({ session: __tl.session }); window.__done = false; const t = setInterval(() => { if (i >= E.length) { clearInterval(t); window.__done = true; return; } __push({ race: E[i].race }); __frame(E[i].v); i++; }, 25); return 1; })()"
      ok 'the race played to the flag' (Wait-Until 'window.__done === true' 90)
      Start-Sleep -Milliseconds 400
      "  info the real race added $([int](Cdp-Eval 'Object.keys(__seen).length') - $before) different texts"
    } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  }

  Section '1-3. the rules over everything the page showed'
  $seen = Cdp-Json 'Object.keys(__seen).map(k => __seen[k])'
  $bad = @($seen | Where-Object { @($_.why).Count -gt 0 })
  ok "1-2. no sentence: nothing over 3 words outside a name, no full stop, no you / your / will / please ($(@($seen).Count) texts)" ($bad.Count -eq 0) (($bad | ForEach-Object { "'$($_.t)' [$($_.where)]: $(@($_.why) -join ', ')" }) -join '; ')
  # 1000x: the fuel in the strip, two label/value pairs since card R6 (findings-next I16): FUEL 22.5 LAPS 8.1 / 21 (in a race: laps of fuel /
  # laps to go) | FUEL 22.5 LAPS 8.1 | FUEL 22.5 (measuring) | FUEL (nothing yet) | PIT · 24 L (stop now: litres to add); GAL after the number in imperial
  # card R7 (N2): the pit call in place of the laps (PIT LAP 37 [+1 STOP] / SAVE 0.12), NO STOP after them
  $fuelRx = '^FUEL( \d+\.\d( GAL)?)?( LAPS \d+\.\d( / \d+)?( NO STOP)?)?$|^FUEL \d+\.\d( GAL)? (PIT LAP \d+( \+\d+ STOP)?|SAVE \d+\.\d\d)$|^PIT · \d+ (L|GAL)$'
  # card R8: a gap rate (−0.21/L), a time left as a wall clock (20:14), a bare lap number (L14 / L18) are not allowed any more
  $rateRx = '/L$'; $wallRx = '^\d{2,}:\d\d$'; $lnumRx = '^L\d+$'
  $fuel = @((Cdp-Json 'Object.keys(__fuel)'))
  $badF = @($fuel | Where-Object { $_ -cnotmatch $fuelRx })
  $shapes = @($fuel | ForEach-Object { $_ -replace '\d+(\.\d)?', 'n' } | Select-Object -Unique)
  ok "3. every fuel line is one of the shapes ($($fuel.Count) lines: $($shapes -join ' | '))" ($badF.Count -eq 0 -and $fuel.Count -ge 5) ($badF -join '; ')
  # card R8 (findings-pass-3 items 4, 5, 6, 15): the rules over every text the page showed
  $txt = @($seen | Where-Object { -not $_.name } | ForEach-Object { $_.t })
  $rate = @($txt | Where-Object { $_ -cmatch $rateRx }); $tilde = @($seen | Where-Object { -not $_.name -and $_.t -match '~' -and -not ($_.where -eq 'tg' -and $_.t -cmatch '^~\d+$') } | ForEach-Object { $_.t }); $wall = @($seen | Where-Object { -not $_.name -and $_.t -cmatch $wallRx -and $_.where -ne 'tc' } | ForEach-Object { $_.t }); $lnum = @($txt | Where-Object { $_ -cmatch $lnumRx })
  ok "R8 5. no gap rate anywhere (no n/L): the relative's LAST is a lap time, the closing is CATCH / CAUGHT n L ($($rate -join ', '))" ($rate.Count -eq 0)
  # P5 (findings-pass-5 item 11, PLAN 1.5): the timed race's strip is LAP 12 · 22:10 · ~14 TO GO: the race clock m:ss (its own span, .tc) and
  # the laps to go with the tilde (.tg, ~ and digits only); anywhere else both rules of R8 stand
  $tg = @($seen | Where-Object { $_.where -eq 'tg' } | ForEach-Object { $_.t }); $tc = @($seen | Where-Object { $_.where -eq 'tc' } | ForEach-Object { $_.t })
  ok "P5 11. the timed race says ~n TO GO and its clock m:ss ($($tg.Count) laps-to-go texts, $($tc.Count) clocks)" ($tg.Count -ge 1 -and $tc.Count -ge 1 -and $txt -ccontains 'TO GO')
  ok "R8 6. no tilde but the timed race's ~n TO GO ($($tilde -join ', '))" ($tilde.Count -eq 0)
  ok "R8 6. no time left that reads as a wall clock but the timed race's clock (10:00 or more as m:ss: n MIN instead) ($($wall -join ', '))" ($wall.Count -eq 0)
  ok "R8 4. no bare L-number (the leader's LAP 18, the last stop PIT 14) ($($lnum -join ', '))" ($lnum.Count -eq 0)
  $heads = @($seen | Where-Object { $_.name -and $_.where -match '^p\b' } | ForEach-Object { $_.t })
  $low = @($heads | Where-Object { (($_ -creplace '(?<=[0-9])x(?![A-Za-z])', 'X') -cne $_.ToUpper()) })
  ok "R8 15. every class header and class plate in capitals ($($heads -join ', '))" ($heads.Count -ge 3 -and $low.Count -eq 0 -and @($txt | Where-Object { $_ -ceq 'Test car' }).Count -eq 0) ($low -join ', ')
  $need = @('MIN', 'LAPS', 'CATCH', 'CAUGHT', 'QUAL', 'TEST CAR', 'PIT')
  $got = @($need | Where-Object { $txt -ccontains $_ -or ($_ -eq 'QUAL' -and $txt -ccontains 'Qual') })
  ok "R8: the new words were on screen ($($got -join ' '))" ($got.Count -eq $need.Count) ((@($need | Where-Object { $got -notcontains $_ })) -join ' ')
  # every word the page can show (numbers folded to n, names left out): the list for the report
  $vocab = @($seen | Where-Object { -not $_.name } | ForEach-Object { ($_.t -replace '[+−-]?\d+([:.]\d+)*(/\d+)?', 'n') } | Sort-Object -Unique)
  $file = Join-Path $lastDir 'race-words.txt'; [IO.File]::WriteAllLines($file, [string[]]$vocab)
  "  info every text the page showed, numbers as n ($($vocab.Count)): $($vocab -join ' | ')"

  Section '4. the lint bites'
  $old = @('Caution laps and pit laps are left out', 'You rejoin P7', 'Waiting for the car', 'Re-measuring after the stop (1 of 3 laps)', 'Pit window: laps 37 to 39', 'Your best', 'Done.')
  $caught = Cdp-Json ("(" + ($old | ConvertTo-Json -Compress) + ").map(t => __bad(t, false).length > 0)")
  ok "the old sentences are caught ($(@($caught | Where-Object { $_ }).Count) of $($old.Count))" (@($caught | Where-Object { $_ }).Count -eq $old.Count)
  ok 'a driver name and a lap time pass (Mcgillivray, 1:33.832, 4x / 17)' ((Cdp-Eval "__bad('Mcgillivray', true).length + __bad('1:33.832', false).length + __bad('4x / 17', false).length") -eq 0)
  ok 'the fuel rule catches the old fuel words and shapes' ('23.8 laps of fuel · ~14 to go' -cnotmatch $fuelRx -and 'PIT NOW · 24 L · HAVE 22 L' -cnotmatch $fuelRx -and 'FUEL 55.0 L · 23.8 LAPS · +2.8' -cnotmatch $fuelRx -and 'FUEL 55.0 L · 23.8 LAPS' -cnotmatch $fuelRx -and 'FUEL 55.0 LAPS 23.8' -cmatch $fuelRx -and 'FUEL 22.4 LAPS 9.7 / 21' -cmatch $fuelRx -and 'FUEL 22.4 GAL LAPS 9.7 / 21' -cmatch $fuelRx -and 'PIT · 24 L' -cmatch $fuelRx -and 'FUEL 22.4 PIT LAP 23 +1 STOP' -cmatch $fuelRx -and 'FUEL 22.4 SAVE 0.12' -cmatch $fuelRx -and 'FUEL 55.0 LAPS 23.8 / 34 NO STOP' -cmatch $fuelRx -and 'FUEL 22.4 PIT IN 3 LAPS' -cnotmatch $fuelRx)
  # the 1000x labels (PLAN 2): each passes the 3-word / no-full-stop rule
  ok 'R8: the rules catch the old shapes (~6 TO GO, −0.21/L, +0.09/L, 20:14, L14, L18) and pass the new (20 MIN, 4:55, 13 LAPS, PIT 14, LAP 18, CATCH 9 L)' `
    ('~6 TO GO' -match '~' -and ([string][char]0x2212 + '0.21/L') -cmatch $rateRx -and '+0.09/L' -cmatch $rateRx -and '20:14' -cmatch $wallRx -and 'L14' -cmatch $lnumRx -and 'L18' -cmatch $lnumRx -and
     '20' -cnotmatch $wallRx -and '4:55' -cnotmatch $wallRx -and '0:42' -cnotmatch $wallRx -and '1:50.819' -cnotmatch $wallRx -and 'PIT 14' -cnotmatch $lnumRx -and 'LAP 18' -cnotmatch $lnumRx -and '6 L' -cnotmatch $rateRx)
  $new = @('LAP', '/52', 'CLASS P5', 'LIMITER OFF', 'Rejoin P7', 'NO DATA', '12 S', 'GRID', 'FORMATION', 'GREEN', '0:42', 'FINAL LAP', 'FINISHED', ('BLACK ' + [char]0xB7 + ' PIT'), ('REPAIR ' + [char]0xB7 + ' PIT'), 'DQ', 'Gap to winner', 'Winner', 'Grid', 'Last', 'Gap', 'Int', 'Best', 'PB', 'S1', '+1L', ([string][char]0x25B2 + '2'), '+12.407', ([string][char]0x2212 + '0.842'), '1:50.819', '23.412', '1:12.4', ([string][char]0xB1 + '0'), 'GT3 · 12', 'INC', '4x / 17', 'OVERALL', 'GT3', 'CLASS 2', 'FL', '=', ([string][char]0x25BC + '1'), ([string][char]0xB1 + '0.000'), '/ 21', 'LAPS', '/19', 'Best here', 'To beat', 'CATCH', '9 L', 'CAUGHT', '6 L', 'PIT LAP', '+1 STOP', 'SAVE', '0.12', 'NO STOP', 'PIT 14', 'LAP 18', '20', 'MIN', '13', 'LAPS', '4:55', 'Qual', 'TEST CAR')
  $passN = Cdp-Json ("(" + ($new | ConvertTo-Json -Compress) + ").filter(t => __bad(t, false).length > 0)")
  ok "the new labels and number shapes pass ($($new.Count))" (@($passN).Count -eq 0) (@($passN) -join ', ')

  # W10-E (findings-pass-8 item 7): RIG's labels are caps. Read from rig.js: the words handed to setRow (the row label), act (a button),
  # a switch's segments and the seven app words. Data (a track name, a mic name, a drive's time) never passes through these, so it is
  # not flagged; the mic's device name is caps by CSS text-transform (rig.css .mic).
  Section 'C. RIG labels are caps (W10-E)'
  $rigJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\rig.js'), [Text.Encoding]::UTF8)
  $rigCss = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\rig.css'), [Text.Encoding]::UTF8)
  $rigCode = [regex]::Replace($rigJs, '(?m)^\s*//.*$|(?s)/\*.*?\*/', '')
  $labels = @()
  $labels += @([regex]::Matches($rigCode, "setRow\('[^']*',\s*'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
  $labels += @([regex]::Matches($rigCode, "\bact\('([^'<]+)'") | ForEach-Object { $_.Groups[1].Value })
  $labels += @([regex]::Matches($rigCode, "\['([A-Z][^']*)',\s*'(?:ac|startup|ytprivacy)[a-z]*'") | ForEach-Object { $_.Groups[1].Value })
  $labels += @([regex]::Matches($rigCode, "SEVEN = \[(.*?)\];") | ForEach-Object { [regex]::Matches($_.Groups[1].Value, "'[a-z]+',\s*'([^']+)'") | ForEach-Object { $_.Groups[1].Value } })
  $labels = @($labels | Sort-Object -Unique)
  $lowL = @($labels | Where-Object { (($_ -creplace '(?<=[0-9])x(?![A-Za-z])', 'X') -cne $_.ToUpper()) })
  ok "C. every RIG label written in rig.js is caps ($($labels.Count) labels: $($labels -join ', '))" ($labels.Count -ge 20 -and $lowL.Count -eq 0) ($lowL -join ', ')
  ok 'C. the seven apps are named UI DECK CREWCHIEF OVERLAYS LIGHTS WHEEL BUTTKICKER' (($labels -contains 'CREWCHIEF') -and ($labels -contains 'BUTTKICKER') -and ($labels -contains 'LIGHTS') -and ($labels -contains 'UI'))
  ok 'C. the mic device name is caps by CSS (text-transform on .mic), its DEFAULT badge stays' ($rigCss -match '\.rig \.rg-set \.mic \{[^}]*text-transform:\s*uppercase' -and $rigCode.Contains('>DEFAULT</span>'))
  ok 'C. the rule bites: a mixed-case label is caught, a track name is not a label' ((@('Stream Deck', 'Mic') | Where-Object { $_ -cne $_.ToUpper() }).Count -eq 2 -and 'ROAD ATLANTA' -ceq 'ROAD ATLANTA'.ToUpper())
  # W29-A: iRacing writes incident counts with a lower-case x right after a digit (8x); only that is let through, a word is not
  $xRule = { param($s) (($s -creplace '(?<=[0-9])x(?![A-Za-z])', 'X') -cne $s.ToUpper()) }
  ok 'C. W29-A the caps rule lets a lower-case x after a digit through (INCIDENT +2x, 8x) and nothing else (3 x, 2xl, Stream deck)' (-not (& $xRule 'INCIDENT +2x') -and -not (& $xRule '8x') -and (& $xRule 'INCIDENT 3 x') -and (& $xRule 'TYRE 2xl') -and (& $xRule 'Stream deck'))

  # W32-B (findings-pass-28 item 5): ONE word list for the share state. The server (library.cs ShareWordOf and its Word* constants) spells
  # every word; the RACES page (races.js) and the deck's RACES screen (plugin.html, from "const isRace" to the REVIEW screen) show what
  # the feed sends and hold no WAITING / ON YT / ON YOUTUBE / OFFLINE string of their own (a comment may name them).
  Section 'D. one share word list (W32-B)'
  $libCs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\library.cs'), [Text.Encoding]::UTF8)
  $serverWords = @([regex]::Matches(($libCs -replace '(?s)^.*?public const string WordSignIn', 'public const string WordSignIn' -replace '(?s)const double HlMinSec.*$', ''), '"([A-Z][A-Z \\u00B7]+)"') | ForEach-Object { $_.Groups[1].Value.Replace(([string][char]92 + 'u00B7'), [string][char]0xB7) })
  ok 'D. the server list holds the share words (SIGN IN, NOT SHARED, PREPARING, WAITING, ON YOUTUBE, SHARE FAILED, HIGHLIGHTS · MAKING)' (($serverWords -contains 'SIGN IN') -and ($serverWords -contains 'NOT SHARED') -and ($serverWords -contains 'PREPARING') -and ($serverWords -contains 'WAITING') -and ($serverWords -contains 'ON YOUTUBE') -and ($serverWords -contains 'SHARE FAILED') -and ($serverWords -contains ('HIGHLIGHTS ' + [char]0xB7 + ' MAKING'))) ($serverWords -join ' | ')
  $strings = {
    param($text)
    $code = [regex]::Replace($text, '(?m)^\s*//.*$|(?m)\s//\s.*$|(?s)/\*.*?\*/|(?s)<!--.*?-->', '')
    @([regex]::Matches($code, "'((?:[^'\\\r\n]|\\.)*)'") | ForEach-Object { $_.Groups[1].Value })
  }
  $own = '^(WAITING|Waiting|ON YT|ON YOUTUBE|On YouTube|OFFLINE)\b|^OFFLINE$'
  $pageJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\races.js'), [Text.Encoding]::UTF8)
  $deckAll = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'), [Text.Encoding]::UTF8)
  $deckRacesFull = [regex]::Match($deckAll, '(?s)const isRace = x =>.*?REVIEW screen \(D4').Value
  $deckRaces = $deckRacesFull -replace '(?m)^const SHARE_FALLBACK = .*$', ''   # W35-C: the one table of fallback words, checked on its own below
  # W35-C: the failed words (one fixed word per Halt message) are on the server list too, and the deck's fallback table holds only server words
  ok 'D. W35-C the server list holds the failed words (FILE GONE, REJECTED, LOST, UNCONFIRMED, QUOTA)' (($serverWords -contains 'FILE GONE') -and ($serverWords -contains 'REJECTED') -and ($serverWords -contains 'LOST') -and ($serverWords -contains 'UNCONFIRMED') -and ($serverWords -contains 'QUOTA')) ($serverWords -join ' | ')
  $fbLine = [regex]::Match($deckRacesFull, '(?m)^const SHARE_FALLBACK = \{.*\};').Value
  $fbWords = @([regex]::Matches($fbLine, "'([A-Z][A-Z ·]+)'") | ForEach-Object { $_.Groups[1].Value })
  $fbBad = @($fbWords | Where-Object { $_ -cne 'SHARING' -and $serverWords -cnotcontains $_ -and $serverWords -cnotcontains ($_ -replace ' . NO INTERNET$', '') })
  ok "D. W35-C the deck's fallback table (SHARE_FALLBACK) holds only words the server spells ($($fbWords -join ', '); not on the list: $($fbBad -join ', '))" ($fbWords.Count -ge 6 -and $fbBad.Count -eq 0)
  $pageOwn = @(& $strings $pageJs | Where-Object { $_ -cmatch $own -and $_ -cnotmatch '^OFFLINE . OLD DATA$' })
  $deckOwn = @(& $strings $deckRaces | Where-Object { $_ -cmatch $own })
  ok "D. races.js holds no WAITING / ON YT / ON YOUTUBE / OFFLINE string of its own ($($pageOwn -join ', '))" ($pageJs.Length -gt 1000 -and $pageOwn.Count -eq 0)
  ok "D. the deck's RACES screen holds none either ($($deckOwn -join ', '))" ($deckRaces.Length -gt 1000 -and $deckOwn.Count -eq 0)
  ok 'D. the lint bites: a made-up literal in either place is caught' (@(& $strings "x = 'WAITING';" | Where-Object { $_ -cmatch $own }).Count -eq 1 -and @(& $strings "y = 'ON YT';" | Where-Object { $_ -cmatch $own }).Count -eq 1 -and @(& $strings "z = 'SHARING';  // WAITING" | Where-Object { $_ -cmatch $own }).Count -eq 0)
  ok 'D. both surfaces read the word the server sends (shareWord / hlWord / talkWord)' ($pageJs.Contains('r.shareWord') -and $pageJs.Contains('r.hlWord') -and $pageJs.Contains('r.talkWord') -and $deckRaces.Contains('x.shareWord') -and $deckRaces.Contains('race.talkWord'))
  $voiceCs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\voice.cs'), [Text.Encoding]::UTF8)
  ok 'D. the voice says the feed''s word for a race on its way (shareWord), keeping WAITING only as its fallback' ($voiceCs.Contains('S(r, "shareWord")') -and $voiceCs.Contains('S(r, "hl.shareWord")'))
} catch {
  $script:fail++; "  FAIL  the test stopped: $($_.Exception.Message) ($($_.InvocationInfo.PositionMessage))"
} finally { Cdp-Close }
"$($script:pass) passed, $($script:fail) failed."
if ($script:fail -gt 0 -or $script:pass -eq 0) { exit 1 }
