# deck-airace-test.ps1 (W3-4): the AI RACE screen - MY DRIVE's car / track lists and AI LEVEL folded into one screen (profile RigMyDrive).
# OFFLINE: the real add-on page (deck-intro\plugin.html with deck\keyart.js and deck\layout.json) in headless Chrome with the pretend
# Stream Deck app (tests\deck-mock.js) and pretend irdash answers; anything without a pretend answer gets {} (never the real irdash).
#   1. car / track / level / START on one page, EXIT at 7,3 (the only key that leaves), all 32 keys drawn
#   2. nothing is sent until START: opening, the level keys and the picks never start a drive; START sends one ailevel start
#   3. the level: LOW / MEDIUM / HIGH lit from /ailevel, a press lights at once and a doubled press is one request; a range shows as RANGE
#   4. kids mode: KIDS MODE ON, nothing sent; irdash refuses START while the kids lock is on (W3-4 review)
#   5. a doubled press right after the deck changes page lands on nothing (SOUND, OVERLAYS, FRIENDS, START, the opener itself)
#   6. in a session: the driving keys, EXIT still at 7,3; irdash not answering
#   5. words on the 3 x 2 START tile (and every multi-key tile) sit inside one key each
# Pictures: tests\shots\rework\airace-*.png
#   powershell -ExecutionPolicy Bypass -File tests\deck-airace-test.ps1
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'tests\deck-harness.ps1')
. (Join-Path $root 'tests\deck-fixtures.ps1')
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$pass = 0; $fail = 0
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
function Section($s) { Assert-RigFree -Where $s; ''; $s }
'AI RACE screen test (W3-4)'

$fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/doctor' = @{}; '/showcase' = @{ seq = 0; play = $false; driving = $false } }
$fx['/mydrive'] = New-MyDriveFixture
$fx['/mydrive'].choice.layout = 'Full Course'
# W30-A: the lists as the live server names them (dash\src\mydrive.cs CarClass: GT4, GT3, GTP, CUP, SPORTS), all five classes; his last drive (RECENT first) is a GR86 (SPORTS);
# Road America has two layouts in his lists, Nordschleife one with a long name, Legends Ford a double space in its name
$fx['/mydrive/lists'] = @{ recent = @(
    (New-MyDriveCombo 'r00000001' 'Toyota GR86' 'GR86' 'Road America' 'Road America' 'Short West' $true),
    (New-MyDriveCombo 'r00000002' 'Toyota GR86' 'GR86' 'Road America' 'Road America' 'Full Course' $false),
    (New-MyDriveCombo 'r00000003' 'Legends Ford  34 Coupe' 'Legends Ford  34 Coupe' 'Nordschleife Industriefahrten' 'Nordschleife Industriefahrten' '' $false),
    (New-MyDriveCombo 'r00000004' 'Toyota GR86' 'GR86' 'Lime Rock Park' 'LIME ROCK' 'Grand Prix' $false));
  cars = @(@{ id = 'c00000001'; name = 'Toyota GR86'; short = 'GR86'; class = 'SPORTS' }, @{ id = 'c00000002'; name = 'Mazda MX-5 Cup'; short = 'MX-5 Cup'; class = 'SPORTS' },
    @{ id = 'c00000003'; name = 'Legends Ford  34 Coupe'; short = 'Legends Ford  34 Coupe'; class = 'SPORTS' },
    @{ id = 'c00000004'; name = 'Porsche 911 Cup (992.2)'; short = '911 CUP'; class = 'CUP' }, @{ id = 'c00000005'; name = 'Ferrari 296 Challenge'; short = '296 Challenge'; class = 'CUP' },
    @{ id = 'c00000006'; name = 'Chevrolet Corvette Z06 GT3.R'; short = 'CORVETTE'; class = 'GT3' }, @{ id = 'c00000007'; name = 'BMW M4 GT3 EVO'; short = 'BMW GT3'; class = 'GT3' },
    @{ id = 'c00000008'; name = 'Porsche 718 Cayman GT4'; short = '718 Cayman GT4'; class = 'GT4' },
    @{ id = 'c00000009'; name = 'Cadillac V-Series.R GTP'; short = 'CADILLAC'; class = 'GTP' });
  tracks = @(@{ id = 't00000001'; name = 'Road Atlanta'; short = 'ROAD ATLANTA'; layouts = @('Full Course') }, @{ id = 't00000002'; name = 'Road America'; short = 'Road America'; layouts = @('Short West', 'Full Course') },
    @{ id = 't00000003'; name = 'Nordschleife Industriefahrten'; short = 'Nordschleife Industriefahrten'; layouts = @() }, @{ id = 't00000004'; name = 'Lime Rock Park'; short = 'LIME ROCK'; layouts = @('Grand Prix') }) }
$fx['/ailevel'] = @{ ready = $true; mode = 'adaptive'; level = 'low'; min = 25; max = 50 }
$html = Join-Path $env:TEMP 'deck-airace-test-harness.html'
$url = Build-DeckHarness (Join-Path $root 'deck-intro\plugin.html') $html
$h = [IO.File]::ReadAllText($html).Replace("['k-mydrive', 'com.peter.rigintro.mydrive', 7, 1]];", "['k-mydrive', 'com.peter.rigintro.mydrive', 7, 1], ['k-sound', 'com.peter.rigintro.sound', 3, 3]];").Replace("RigMyDrive: 'mydrive',", "RigMyDrive: 'mydrive', RigSound: 'sound',").Replace("return realFetch(url, opt);", "return Promise.resolve(new Response('{}', { headers: { 'Content-Type': 'application/json' } }));")
Check 'the pretend Stream Deck app cannot reach the real irdash' (-not $h.Contains('return realFetch(url, opt);'))
[IO.File]::WriteAllText($html, $h, (New-Object Text.UTF8Encoding($false)))

$b = Start-DeckBrowser 9371
try {
  $page = New-DeckPage $b $url -Hidden
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  Start-Sleep -Seconds 3
  $null = Invoke-DeckJs $page "(() => { window.__apis = []; __sd.onApi = p => window.__apis.push(p); return 1; })()"
  function Apis { @(Invoke-DeckJs $page 'window.__apis') }
  function ClearApis { $null = Invoke-DeckJs $page 'window.__apis.length = 0' }
  function Press($c, $r, $wait = 400) { $null = Invoke-DeckJs $page "(async () => { __sd.pressTile($c, $r); await __sd.sleep($wait); return 1; })()" }
  function Js($js, $wait = 300) { $null = Invoke-DeckJs $page "(async () => { $js; await __sd.sleep($wait); return 1; })()" }
  function Fx($path, $js, $wait = 300) { $null = Invoke-DeckJs $page "(async () => { const m = __sd.fx['$path']; $js; await __sd.sleep($wait); return 1; })()" }
  function Reg($c, $r) { Invoke-DeckJs $page "(() => { const r = MyDrive.regions.find(x => $c >= x.c && $c < x.c + x.w && $r >= x.r && $r < x.r + x.h); return r ? { t: r.text, s: r.sub, st: r.style, a: r.act, g: r.arg, w: r.w, h: r.h, k: !!r.key } : null; })()" }
  function Cur { Invoke-DeckJs $page '__sd.cur' }
  function Sheet($name) { $null = Invoke-DeckJs $page "(() => { const s=MyDrive; if(s.live) for(const pos of Object.keys(s.tiles)) if(s.looks[pos]) __sd.images[s.tiles[pos]]=s.encode(pos); return 1; })()"; Start-Sleep -Milliseconds 800; return Save-DeckSheet $page (Join-Path $shots "airace-$name.png") }
  function Starts { @(Apis | Where-Object { $_ -match 'c=mdstart|c=airace|c=ailevel&a=start' }) }
  function Deaf { Start-Sleep -Milliseconds 1250 }   # an opener press within 1.1 s of a page change is the doubled press: wait it out

  Section '1. car / track / level / START on one page'
  ClearApis
  $m = Invoke-DeckJs $page "__sd.measureOpen('mydrive')"
  Start-Sleep -Milliseconds 1500
  Check 'AI RACE opens the RigMyDrive screen and all 32 keys get a picture' ((Cur) -eq 'RigMyDrive' -and (Sheet 'home') -eq 32)
  $car = Reg 0 1; $trk = Reg 1 1; $lay = Reg 2 1
  Check "the chosen car, track and layout each have a key ($($car.t) / $($trk.t) / $($lay.s))" ($car.t -match 'CORVETTE' -and $trk.t -eq 'ROAD ATLANTA' -and $lay.t -eq 'LAYOUT' -and $lay.s -eq 'FULL COURSE')
  Check 'the car is on the deck once (no LAST DRIVE key repeating the CAR key: RECENT starts with it)' ((Invoke-DeckJs $page "MyDrive.regions.filter(r => /CORVETTE/.test(r.text)).length") -eq 1)
  Check 'the lists are one press away on the top row: RECENT, CARS, TRACKS, FAVOURITES' ((Reg 0 0).t -eq 'RECENT' -and (Reg 1 0).t -eq 'CARS' -and (Reg 2 0).t -eq 'TRACKS' -and (Reg 3 0).t -eq 'FAVOURITES')
  $lo = Reg 1 2; $me = Reg 2 2; $hi = Reg 3 2; $rg = Reg 3 3
  Check 'the AI LEVEL row: LOW / MEDIUM / HIGH, the saved one (LOW) is gold; RANGE under HIGH says OFF' ((Reg 0 2).t -eq 'AI LEVEL' -and $lo.t -eq 'LOW' -and $lo.st -eq 'sel' -and $me.t -eq 'MEDIUM' -and $me.st -eq '' -and $hi.t -eq 'HIGH' -and $hi.a -eq 'ailevel' -and $hi.g -eq 'high' -and $rg.t -eq 'RANGE' -and $rg.s -eq 'OFF' -and $rg.g -eq 'cycle')
  $st = Reg 4 1
  Check 'START is one big gold key (D6: the screen''s one primary, no longer green), 3 x 2 keys, and it runs AI RACE' ($st.t -eq 'START' -and $st.st -eq 'primary' -and $st.w -eq 3 -and $st.h -eq 2 -and $st.a -eq 'aistart')
  Check 'D6: START is the only gold key and nothing on the AI RACE keys is a green fill' ((Invoke-DeckJs $page "MyDrive.regions.filter(r => r.style === 'primary').length") -eq 1 -and (Invoke-DeckJs $page "MyDrive.regions.filter(r => r.style === 'go' || r.style === 'goBright').length") -eq 0)
  $ex = Reg 7 3
  Check 'EXIT at 7,3, drawn as the red EXIT key of every screen' ($ex.t -eq 'EXIT' -and $ex.a -eq 'exit' -and $ex.k -and (Invoke-DeckJs $page "EXIT_AT.join(',')") -eq '7,3')
  Check 'one EXIT and no other key that leaves (no BACK, no second EXIT)' ((Invoke-DeckJs $page "MyDrive.regions.filter(r => r.act === 'exit' || r.act === 'leave' || r.text === 'BACK').length") -eq 1)
  Check 'opening the screen sent nothing that starts anything (only the screen open / clear notes)' ((Starts).Count -eq 0 -and @(Apis | Where-Object { $_ -notmatch 'c=mdopen|c=mdclear' }).Count -eq 0) ((Apis) -join ' ')

  Section '2. nothing is sent until START'
  ClearApis
  Press 3 2 150; Press 3 2 400
  Check 'HIGH lights at once and a doubled press is one request (c=ailevel&a=high)' ((Reg 3 2).st -eq 'sel' -and (Reg 1 2).st -eq '' -and @(Apis | Where-Object { $_ -match 'c=ailevel&a=high' }).Count -eq 1)
  Press 0 0 400; Press 0 1 400
  Check 'RECENT, then its first drive: picks that drive (mdpick) and comes back to these keys' (@(Apis | Where-Object { $_ -match 'c=mdpick&a=r00000001' }).Count -eq 1 -and (Cur) -eq 'RigMyDrive' -and (Reg 4 1).t -eq 'START')
  Press 3 1 400
  Check 'DAMAGE is a setting, not a start' (@(Apis | Where-Object { $_ -match 'c=mddamage' }).Count -eq 1)
  Check 'after the level, a pick and DAMAGE: nothing has started a drive' ((Starts).Count -eq 0) ((Apis) -join ' ')
  $null = Sheet 'high'
  ClearApis
  $t0 = Invoke-DeckJs $page 'performance.now()'
  Js "__sd.pressTile(5, 2); await __sd.sleep(60); __sd.pressTile(4, 1)" 400
  Check 'START (pressed twice, on two of its keys) sends exactly one ailevel start, nothing else that starts' (@(Apis | Where-Object { $_ -match 'c=ailevel&a=start' }).Count -eq 1 -and (Starts).Count -eq 1) ((Apis) -join ' ')
  Check 'START stays on the screen for 0.8 s (a doubled press must not land on PAUSE / SAVE SPOT / BEST LAP CAR under it)' ((Cur) -eq 'RigMyDrive')
  Start-Sleep -Milliseconds 900
  Check '... then the deck is back on your own keys (TO THE RACE, GET OUT are there)' ((Cur) -eq 'main')

  Section '3. the level from irdash, and the RANGE key'
  Fx '/ailevel' "m.mode = 'range'; m.min = 25; m.max = 50"
  Deaf; Js "__sd.pressOpener('mydrive')" 1500
  Check 'a fixed skill range shows as RANGE 25-50 (on AI LEVEL and lit on RANGE), and none of LOW / MEDIUM / HIGH is lit' ((Reg 0 2).s -eq 'RANGE 25-50' -and (Reg 3 3).s -eq '25-50' -and (Reg 3 3).st -eq 'sel' -and (Reg 1 2).st -eq '' -and (Reg 2 2).st -eq '' -and (Reg 3 2).st -eq '')
  $null = Sheet 'range'
  ClearApis; Press 3 3 150; Press 3 3 400
  Check 'RANGE steps the presets (c=ailevel&a=cycle), once for a doubled press' (@(Apis | Where-Object { $_ -match 'c=ailevel&a=cycle' }).Count -eq 1)
  ClearApis; Press 2 2 400
  Check 'one press on MEDIUM goes back to adaptive MEDIUM (lit at once)' ((Reg 2 2).st -eq 'sel' -and @(Apis | Where-Object { $_ -match 'c=ailevel&a=medium' }).Count -eq 1)
  Press 7 3 700
  Fx '/ailevel' "for (const k of Object.keys(m)) delete m[k]"
  Deaf; Js "MyDrive.lvl = null; MyDrive.lvlAt = 0; __sd.pressOpener('mydrive')" 1500
  Check 'irdash without the AI level (an older dashboard): the level keys are dim and do nothing, START still works' ((Reg 0 2).s -eq 'NOT READY' -and (Reg 1 2).st -eq 'dim' -and -not (Reg 1 2).a -and -not (Reg 3 3).a -and (Reg 4 1).a -eq 'aistart')
  Fx '/ailevel' "Object.assign(m, { ready: true, mode: 'adaptive', level: 'low', min: 25, max: 50 })"
  Fx '/mydrive' "m.choice.has = false; m.recent = []"
  Js "MyDrive.view = 'home'; MyDrive.local = {}; MyDrive.relayout()" 1200
  Check 'no car chosen and no drive before: START is dim and says CHOOSE A CAR; LAYOUT shows a dash, not an old layout' ((Reg 4 1).st -eq 'dim' -and -not (Reg 4 1).a -and (Reg 2 1).s -eq ([string][char]0x2013))
  $null = Sheet 'nochoice'
  Fx '/mydrive' "m.choice.has = true"
  Press 7 3 700

  Section '4. kids mode: the screen says so and sends nothing'
  Fx '/ailevel' "m.kids = true"
  ClearApis
  Deaf; Js "MyDrive.lvlAt = 0; __sd.pressOpener('mydrive')" 1500
  Check 'kids lock on: the screen says KIDS MODE ON, the only key is EXIT' ((Reg 0 0).t -eq 'KIDS MODE ON' -and (Invoke-DeckJs $page "MyDrive.regions.filter(r => r.act && r.act !== 'exit').length") -eq 0)
  $null = Sheet 'kids'
  Press 4 1 300; Press 1 2 300
  Check 'pressing where START and LOW were sends nothing' ((Starts).Count -eq 0 -and @(Apis | Where-Object { $_ -match 'c=ailevel' }).Count -eq 0) ((Apis) -join ' ')
  Press 7 3 700
  Fx '/ailevel' "m.kids = false"
  $null = Invoke-DeckJs $page "(() => { __sd.apiReply = p => /c=ailevel&a=start/.test(p) ? 'kids' : 'ok'; return 1; })()"
  Deaf; Js "MyDrive.lvlAt = 0; __sd.pressOpener('mydrive')" 1500
  ClearApis; Press 4 1 1000
  Check 'kids turned on after the screen opened: irdash answers kids to START, the screen stays and says KIDS MODE ON' ((Cur) -eq 'RigMyDrive' -and (Reg 0 0).t -eq 'KIDS MODE ON')
  $null = Invoke-DeckJs $page "(() => { __sd.apiReply = null; return 1; })()"
  Press 7 3 700
  $dg = [IO.File]::ReadAllText((Join-Path $root 'src\deckguard.cs')); $ird = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
  Check 'irdash refuses ailevel start and mdstart while the kids lock is on, answering kids (DeckGuard.KidsBlocks + KidsLockOn, before any dispatch)' ($dg -match '\(v == "ailevel" && w == "start"\) \|\| \(v == "airace" && w == "again"\) \|\| v == "mdstart"' -and $ird -match 'if \(IRDeck\.DeckGuard\.KidsBlocks\(dc, da\) && KidsLockOn\(\)\) \{[^}]*Send\(s, 409, "text/plain", Encoding\.ASCII\.GetBytes\("kids"\)' -and $ird.IndexOf('DeckGuard.KidsBlocks(dc, da)') -lt $ird.IndexOf('AiLevel.Handles(dc) ? AiLevel.Do') -and $ird -match 'AiLevel\.KidsOn = KidsLockOn;')

  Section '5. a doubled press right after the deck changes page'
  # the pretend app opens SOUND, OVERLAYS and FRIENDS from keys placed where they are on MAIN (the second press lands on the new page's key there)
  foreach ($s in @(@('sound', 3, 3, 'c=sndmute', 'SOUND -> MUTE'), @('overlays', 4, 3, 'c=delta|c=ov', 'OVERLAYS -> MOVE'), @('friends', 4, 0, 'guest/do\?c=(driver|adddriver|newdriver)', 'FRIENDS -> a driver'))) {
    Deaf; ClearApis
    Js "__sd.pressOpener('$($s[0])'); await __sd.sleep(300); __sd.pressTile($($s[1]), $($s[2]))" 600
    $hit = @(Apis | Where-Object { $_ -match $s[3] })
    Check "$($s[4]): the second press 0.3 s after the page changed does nothing" ($hit.Count -eq 0) ($hit -join ' ')
    Js "__sd.pressTile(7, 3); await __sd.sleep(400); if (__sd.cur !== 'main') __sd.show('main')" 500   # (the pretend /guest and /overlays are too thin to draw those screens: back to MAIN by hand)
  }
  Deaf; ClearApis
  Js "__sd.pressOpener('mydrive'); await __sd.sleep(250); __sd.pressOpener('mydrive')" 1200
  Check 'a doubled AI RACE press opens the screen once and presses nothing on it' ((Cur) -eq 'RigMyDrive' -and (Starts).Count -eq 0)
  Press 7 3 300
  Js "__sd.pressOpener('mydrive')" 900
  Check 'the opener press arriving again 0.3 s after EXIT does not reopen the screen' ((Cur) -eq 'main')

  Section '6. in a session, and words inside keys'
  Fx '/mydrive' "m.choice.has = true; m.session = true; m.driving = true; m.current = { carShort: 'CORVETTE GT3', trackShort: 'ROAD ATLANTA', layout: 'Full Course', fav: false }" 300
  Deaf; Js "__sd.pressOpener('mydrive')" 1500
  Check 'in a session the driving keys show; EXIT is still at 7,3 and is the only way out' ((Reg 0 0).w -eq 8 -and (Reg 4 1).t -eq 'GET OUT' -and (Reg 7 3).a -eq 'exit' -and (Invoke-DeckJs $page "MyDrive.regions.filter(r => r.act === 'exit').length") -eq 1)
  $null = Sheet 'session'
  Fx '/mydrive' "m.session = false; m.driving = false" 1200
  $nc = Invoke-DeckJs $page @'
(() => {
  const out = { runs: 0, bad: [] }, cv = document.createElement('canvas'); cv.width = 768; cv.height = 384; const g = cv.getContext('2d');
  let cur = null; const ft = g.fillText.bind(g);
  g.fillText = (t, x, y, mw) => { const w = Math.min(g.measureText(t).width, mw || 1e9); out.runs++; const l = x - w / 2, rr = x + w / 2, k = Math.floor(x / 96), kl = k * 96 + 3, kr = k * 96 + 93; if (l < kl - 0.5 || rr > kr + 0.5) out.bad.push(cur + ': "' + t + '"'); };
  for (const r of MyDrive.regions) { if (r.w < 2) continue; cur = r.c + ',' + r.r + ' ' + r.text; g.textAlign = 'center'; KEYART.drawRegion(g, r, r.c * 96 + 3, r.r * 96 + 3, r.w * 96 - 6, r.h * 96 - 6, false); }
  return out;
})()
'@
  Check "every word on a multi-key tile sits inside one key ($($nc.runs) runs looked at)" ($nc.runs -ge 2 -and @($nc.bad).Count -eq 0) (@($nc.bad) -join '; ')
  Press 7 3 700
  Check 'EXIT returns to your own keys' ((Cur) -eq 'main')

  Section '6b. D6: a start irdeck backed out of says FAILED on START for at least 6 s'
  # irdeck's AiStop writes ai-status.txt (the code) and MdPhase("failed", its words); irdash's /mydrive shows that phase for 20 s
  $fw = Invoke-DeckJs $page "[aiFailWord('UI CHANGED', 'AI race stopped: Summary did not show the chosen car and track'), aiFailWord('CAR NOT FOUND', 'Car not in the list'), aiFailWord('TRACK NOT FOUND', 'x'), aiFailWord('UPDATE NEEDED', 'iRacing needs an update (1.2 GB)'), aiFailWord('UI CHANGED', 'AI race stopped: the wizard closed'), aiFailWord('', 'The Test Drive did not close'), aiFailWord('UI CHANGED', 'AI race stopped: Single Race is unavailable'), aiFailWord('', 'In practice, not at the race'), aiFailWord('', 'In qualifying, not at the race')]"
  Check "the reason in two words: $(@($fw) -join ' / ')" ((@($fw) -join '|') -eq 'SUMMARY|NO CAR|NO TRACK|UPDATE|WIZARD CLOSED|TEST DRIVE|SINGLE RACE|PRACTICE|QUALIFYING')
  Deaf; Js "__sd.pressOpener('mydrive')" 1500
  Fx '/mydrive' "m.phase = 'failed'; m.aiStatus = 'UI CHANGED'; m.msg = 'AI race stopped: Summary did not show the chosen car and track'" 1600
  $f = Reg 4 1
  Check "the AI RACE screen's START reads FAILED over SUMMARY in amber (not silent), still a press to try again ($($f.t) / $($f.s), $($f.st))" ($f.t -eq 'FAILED' -and $f.s -eq 'SUMMARY' -and $f.st -eq 'amber' -and $f.a -eq 'aistart' -and $f.w -eq 3 -and $f.h -eq 2)
  $null = Sheet 'failed'
  Fx '/mydrive' "m.phase = ''; m.msg = ''" 1200
  Check 'irdash dropped the phase 1 s later: FAILED stays (6 s at least from when the deck saw it)' ((Reg 4 1).t -eq 'FAILED')
  Js "MyDrive.fail.at = Date.now() - 6100; MyDrive.relayout()" 400
  Check 'after 6 s with no failed phase: START again, gold' ((Reg 4 1).t -eq 'START' -and (Reg 4 1).st -eq 'primary')
  Fx '/mydrive' "m.phase = 'failed'; m.aiStatus = 'CAR NOT FOUND'; m.msg = 'Car not in the list'" 1200
  Check 'a new failure while irdash still shows it: FAILED NO CAR for as long as irdash shows it' ((Reg 4 1).t -eq 'FAILED' -and (Reg 4 1).s -eq 'NO CAR')
  ClearApis; Press 4 1 300
  Check 'a press on FAILED tries again (one ailevel start) and clears FAILED, even while irdash still shows the old phase' ((Starts).Count -eq 1 -and (Invoke-DeckJs $page "MyDrive.failed() === null") -eq $true) ((Apis) -join ' ')
  Start-Sleep -Milliseconds 1200
  $k = Invoke-DeckJs $page "(() => { MyDrive.failSkip = null; MyDrive.fail = null; MyDrive.m = Object.assign({}, MyDrive.m, { phase: 'failed', aiStatus: 'UI CHANGED', msg: 'AI race stopped: Summary did not show the chosen car and track' }); MyDrive.keyIcon(true); const a = { shown: MyDrive.keyShown, same: __sd.images['k-mydrive'] === KEYART.keyPng(Object.assign({}, MyDrive.openerSpec('k-mydrive'), { note: 'FAILED', noteColor: '' })) }; MyDrive.m = Object.assign({}, MyDrive.m, { phase: '' }); MyDrive.fail.at = Date.now() - 7000; MyDrive.keyIcon(false); a.after = MyDrive.keyShown; return a; })()"
  Check "the AI RACE key on MAIN (where the deck is when the start fails) says FAILED too, in the key's ink ($($k.shown)), then plain ($($k.after))" ($k.shown -eq 'fSUMMARY' -and $k.same -eq $true -and $k.after -eq 'ok') ($k | ConvertTo-Json -Compress)
  Fx '/mydrive' "m.phase = ''; m.aiStatus = ''; m.msg = ''" 300

  Section '6c. W8-D: START to the race car - PRACTICE FIRST, the step under START and on AI RACE, DAMAGE ?'
  Deaf; Js "MyDrive.local = {}; __sd.pressOpener('mydrive')" 1500
  $pf = Reg 4 3
  Check "PRACTICE FIRST at 4,3, off by default: PRACTICE / OFF, dark (the screen's switch look), a flip (mdpractice) ($($pf.t) / $($pf.s), $($pf.st))" ($pf.t -eq 'PRACTICE' -and $pf.s -eq 'OFF' -and $pf.st -eq 'off' -and $pf.a -eq 'mdpractice' -and $pf.w -eq 1 -and $pf.h -eq 1)
  Check 'the switch look is the same as DAMAGE (style on / off)' ((Reg 3 1).st -in 'on', 'off')
  ClearApis; Press 4 3 150; Press 4 3 400
  $pf = Reg 4 3
  Check "a press turns it on at once, white: PRACTICE / FIRST; a doubled press is one request ($($pf.s), $($pf.st))" ($pf.s -eq 'FIRST' -and $pf.st -eq 'on' -and @(Apis | Where-Object { $_ -match 'c=mdpractice' }).Count -eq 1 -and (Starts).Count -eq 0) ((Apis) -join ' ')
  $null = Sheet 'practice-on'
  Fx '/mydrive' "m.practice = true" 300
  Js "MyDrive.local = {}; MyDrive.relayout()" 1200
  Check 'irdash says practice: true -> PRACTICE / FIRST, white' ((Reg 4 3).s -eq 'FIRST' -and (Reg 4 3).st -eq 'on')
  Fx '/mydrive' "m.practice = false" 300
  Js "MyDrive.local = {}; MyDrive.relayout()" 1200
  Check 'irdash says practice: false (or nothing, an older irdash) -> PRACTICE / OFF' ((Reg 4 3).s -eq 'OFF' -and (Reg 4 3).st -eq 'off')
  # the step of a running START, from irdash's mydrive.run (the phase irdeck wrote and when)
  $steps = @()
  foreach ($ph in 'setup', 'loading', 'skipping', 'joining') {
    Fx '/mydrive' "m.run = { phase: '$ph', msg: '', at: Date.now() - 1000 }" 300
    Js "MyDrive.relayout()" 900
    $s = Reg 4 1; $steps += "$($s.t) $($s.s) $($s.st) $(if ($s.a) { 'pressable' } else { 'held' })"
    if ($ph -eq 'skipping') { $null = Sheet 'to-the-race' }
  }
  Check "while START runs: START over OPENING, LOADING, SKIPPING, IN THE CAR, grey, not pressable ($($steps -join ' | '))" (($steps -join '|') -eq 'START OPENING grey held|START LOADING grey held|START SKIPPING grey held|START IN THE CAR grey held')
  Check 'while START runs there is no gold key on the screen (gold again when done)' ((Invoke-DeckJs $page "MyDrive.regions.filter(r => r.style === 'primary').length") -eq 0)
  ClearApis; Press 4 1 400
  Check 'a press on the running START sends nothing (no second start)' ((Starts).Count -eq 0) ((Apis) -join ' ')
  Fx '/mydrive' "m.run = { phase: 'done', msg: '', at: Date.now() - 500 }" 300
  Js "MyDrive.relayout()" 900
  Check 'done (in the race car): START gold again and pressable' ((Reg 4 1).t -eq 'START' -and (Reg 4 1).s -eq 'AI RACE' -and (Reg 4 1).st -eq 'primary' -and (Reg 4 1).a -eq 'aistart')
  Fx '/mydrive' "m.run = { phase: 'loading', msg: '', at: Date.now() - 241000 }" 300
  Js "MyDrive.relayout()" 900
  Check 'a step older than its time (LOADING 241 s ago) is not shown: START gold' ((Reg 4 1).st -eq 'primary' -and (Reg 4 1).s -eq 'AI RACE')
  Fx '/mydrive' "m.run = { phase: 'failed', msg: 'In practice, not at the race', at: Date.now() - 500 }; m.phase = 'failed'; m.aiStatus = ''; m.msg = 'In practice, not at the race'" 300
  Js "MyDrive.failSkip = null; MyDrive.fail = null; MyDrive.relayout()" 900
  Check "a skip that stopped: START reads FAILED · PRACTICE in amber, a press tries again ($((Reg 4 1).t) $((Reg 4 1).s))" ((Reg 4 1).t -eq 'FAILED' -and (Reg 4 1).s -eq 'PRACTICE' -and (Reg 4 1).st -eq 'amber' -and (Reg 4 1).a -eq 'aistart')
  $null = Sheet 'failed-practice'
  Fx '/mydrive' "m.run = null; m.phase = ''; m.msg = ''; m.choice.damage = 'off'; m.choice.damageSeen = '?'" 300
  Js "MyDrive.fail = null; MyDrive.failSkip = null; MyDrive.local = {}; MyDrive.relayout()" 900
  Check "item 3: iRacing's damage switch could not be set at the last start -> DAMAGE / OFF · NOT SET (never a state that was not set) ($((Reg 3 1).s))" ((Reg 3 1).t -eq 'DAMAGE' -and (Reg 3 1).s -eq 'OFF · NOT SET')
  $null = Sheet 'damage-unsure'
  ClearApis; Press 3 1 400
  Check 'a DAMAGE press is a new choice: ON, no question mark (it has not been tried yet)' ((Reg 3 1).s -eq 'ON')
  Fx '/mydrive' "m.choice.damage = 'on'; m.choice.damageSeen = ''" 300
  Press 7 3 700
  # MAIN's AI RACE key (the deck is on MAIN while START runs): grey, the step under its icon; plain again when done
  $k = Invoke-DeckJs $page "(() => { MyDrive.fail = null; MyDrive.m = Object.assign({}, MyDrive.m, { phase: '', msg: '', run: { phase: 'skipping', msg: 'SKIPPING 1/2', at: Date.now() - 1000 } }); MyDrive.keyIcon(true); const a = { shown: MyDrive.keyShown, same: __sd.images['k-mydrive'] === KEYART.keyPng(Object.assign({}, MyDrive.openerSpec('k-mydrive'), { note: 'SKIPPING', noteColor: 'soft' }, { role: 'grey' })) }; MyDrive.m = Object.assign({}, MyDrive.m, { run: { phase: 'done', msg: '', at: Date.now() } }); MyDrive.keyIcon(false); a.after = MyDrive.keyShown; return a; })()"
  Check "MAIN's AI RACE key while START runs: grey with the step under its icon ($($k.shown)), plain again when done ($($k.after))" ($k.shown -eq 'sSKIPPING' -and $k.same -eq $true -and $k.after -eq 'ok') ($k | ConvertTo-Json -Compress)

  Section '6d. W9-C: AGAIN reaches the deck - START reads AGAIN over the short track under HOME''s rule (irdash /mydrive again.ok)'
  Fx '/mydrive' "m.run = null; m.phase = ''; m.msg = ''; m.aiStatus = ''; m.again = { ok: true, car: 'Toyota GR86 Cup', track: 'Lime Rock Park', trackShort: 'Lime Rock', at: Date.now() - 3600000 }" 300
  Deaf; Js "MyDrive.local = {}; MyDrive.fail = null; MyDrive.failSkip = null; __sd.pressOpener('mydrive')" 1500
  $ag = Reg 4 1
  Check "again.ok true: the key reads AGAIN over LIME ROCK, gold like START, 3 x 2 keys, and it runs airace again ($($ag.t) / $($ag.s), $($ag.st))" ($ag.t -eq 'AGAIN' -and $ag.s -eq 'LIME ROCK' -and $ag.st -eq 'primary' -and $ag.a -eq 'aiagain' -and $ag.w -eq 3 -and $ag.h -eq 2)
  Check 'AGAIN is still the screen''s only gold key, and PRACTICE (4,3) is unchanged' ((Invoke-DeckJs $page "MyDrive.regions.filter(r => r.style === 'primary').length") -eq 1 -and (Reg 4 3).t -eq 'PRACTICE')
  $null = Sheet 'again'
  Copy-Item (Join-Path $shots 'airace-again.png') (Join-Path $shots 'deck-airace-again.png') -Force
  ClearApis; Press 4 1 300; Press 4 1 400
  $ap = @(Apis | Where-Object { $_ -match 'c=airace' })
  Check 'a press sends airace again through irdash once (a doubled press is still one), and no ailevel start' ($ap.Count -eq 1 -and $ap[0] -match 'c=airace&a=again' -and @(Apis | Where-Object { $_ -match 'ailevel&a=start|c=mdstart' }).Count -eq 0) ((Apis) -join ' ')
  Start-Sleep -Milliseconds 900
  Check 'the deck went back to MAIN after the press, as it does for START' ((Cur) -eq 'main')
  # a run is on: grey with the step word as today, not pressable
  Fx '/mydrive' "m.run = { phase: 'loading', msg: '', at: Date.now() - 1000 }" 300
  Deaf; Js "MyDrive.local = {}; __sd.pressOpener('mydrive')" 1500
  $ag = Reg 4 1
  Check "while a run is on the key is START over LOADING in grey, not pressable, even with again.ok ($($ag.t) / $($ag.s), $($ag.st))" ($ag.t -eq 'START' -and $ag.s -eq 'LOADING' -and $ag.st -eq 'grey' -and -not $ag.a)
  # a failed run: FAILED in amber stays (a press tries START's way again)
  Fx '/mydrive' "m.run = null; m.phase = 'failed'; m.aiStatus = 'UI CHANGED'; m.msg = 'AI race stopped: Summary did not show the chosen car and track'" 300
  Js "MyDrive.failSkip = null; MyDrive.fail = null; MyDrive.relayout()" 900
  Check 'a failed run beats AGAIN: FAILED over SUMMARY, amber, a press tries again' ((Reg 4 1).t -eq 'FAILED' -and (Reg 4 1).st -eq 'amber' -and (Reg 4 1).a -eq 'aistart')
  # again.ok false (or an older irdash with no field): today's START
  Fx '/mydrive' "m.phase = ''; m.aiStatus = ''; m.msg = ''; m.again = { ok: false, car: '', track: '', trackShort: '', at: 0 }" 1600
  Js "MyDrive.fail = null; MyDrive.failSkip = null; MyDrive.relayout()" 900
  $st0 = Reg 4 1
  Check "again.ok false: START over AI RACE, gold, aistart, as before ($($st0.t) / $($st0.s))" ($st0.t -eq 'START' -and $st0.s -eq 'AI RACE' -and $st0.st -eq 'primary' -and $st0.a -eq 'aistart')
  $null = Sheet 'again-off'
  Fx '/mydrive' "delete m.again" 1600
  Js "MyDrive.relayout()" 900
  Check 'no again field (an older irdash): START as before' ((Reg 4 1).t -eq 'START' -and (Reg 4 1).a -eq 'aistart')
  Fx '/mydrive' "m.again = { ok: true, car: 'x', track: 'Road Atlanta', trackShort: 'Road Atlanta', at: 1 }" 1600
  Js "MyDrive.relayout()" 900
  Check 'a longer track name is cut to fit the key (one line, upper case)' ((Reg 4 1).s -eq 'ROAD ATLANTA')
  Fx '/mydrive' "delete m.again" 1600
  Press 7 3 700

  Section '6c. W30-A (findings-pass-26 items 3, 8): CARS tabs by class, his last car first, MORE; RECENT shows the layout; names cut on a word'
  Deaf; Js "__sd.pressOpener('mydrive')" 1500
  Press 1 0 500
  $tabs = (4..7 | ForEach-Object { (Reg $_ 0).t }) -join ','
  Check "five classes: three tabs and MORE in columns 4-7, in the order SPORTS, CUP, GT3 ($tabs)" ($tabs -eq 'SPORTS,CUP,GT3,MORE')
  Check "his last car (a GR86, SPORTS) opens first: SPORTS is lit, the GR86 and the MX-5 Cup are on the first keys, two presses from AI RACE ($((Reg 4 0).st) / $((Reg 0 1).t) / $((Reg 1 1).t))" ((Reg 4 0).st -eq 'sel' -and (Reg 5 0).st -eq '' -and (Reg 0 1).t -eq 'GR86' -and (Reg 1 1).t -match 'MX-5')
  Check 'BACK is at 6,3 (the AI picker), not 0,0; the tabs sit where the AI RACE keys RECENT, CARS, TRACKS were' ((Reg 6 3).t -eq 'BACK' -and (Reg 6 3).a -eq 'home' -and (Reg 0 0).t -eq 'RECENT' -and (Reg 1 0).t -eq 'CARS' -and (Reg 2 0).t -eq 'TRACKS')
  $null = Sheet 'cars-tabs'
  Press 6 0 400
  Check "a tab press shows that class: GT3 lit, CORVETTE first ($((Reg 6 0).st) / $((Reg 0 1).t))" ((Reg 6 0).st -eq 'sel' -and (Reg 4 0).st -eq '' -and (Reg 0 1).t -eq 'CORVETTE')
  Press 7 0 400
  $tabs2 = (4..7 | ForEach-Object { (Reg $_ 0).t }) -join ','
  Check "MORE pages the tabs: GT4, GTP, then MORE again ($tabs2); GT4 is open ($((Reg 4 0).st) / $((Reg 0 1).t))" ($tabs2 -eq 'GT4,GTP,,MORE' -and (Reg 4 0).st -eq 'sel' -and (Reg 0 1).t -match '718')
  Press 5 0 400
  Check "GTP shows its car ($((Reg 0 1).t))" ((Reg 0 1).t -eq 'CADILLAC')
  Press 7 0 400
  Check "MORE once more goes round to the first tabs (SPORTS open: $((Reg 4 0).t) $((Reg 4 0).st))" ((Reg 4 0).t -eq 'SPORTS' -and (Reg 4 0).st -eq 'sel')
  Press 1 1 500
  Check 'a car press picks it (mdpick of its id) and goes on to the tracks' (@(Apis | Where-Object { $_ -match 'c=mdpick&a=c00000002' }).Count -eq 1 -and (Reg 2 0).st -eq 'sel')
  # the live lists have four classes (no GTP): four tabs, no MORE
  Js "MyDrive.lists.cars = MyDrive.lists.cars.filter(x => x.class !== 'GTP'); MyDrive.listsAt = performance.now(); MyDrive.pickClass = ''; MyDrive.pickPage = 'cars'; MyDrive.relayout()" 500
  $tabs4 = (4..7 | ForEach-Object { (Reg $_ 0).t }) -join ','
  Check "four classes (the live lists): SPORTS, CUP, GT3, GT4 and no MORE ($tabs4)" ($tabs4 -eq 'SPORTS,CUP,GT3,GT4')
  Check 'the class order and the last car are code, not luck: SPORTS, CUP, GT3, GT4, GTP; a class the server adds later goes last' ((Invoke-DeckJs $page "(() => { const l = MyDrive.lists; const keep = l.cars; l.cars = keep.concat([{ id: 'x', name: 'Z', class: 'DIRT' }, { id: 'y', name: 'Cad', class: 'GTP' }]); const k = MyDrive.classKeys().join(','); l.cars = keep; return k; })()") -eq 'SPORTS,CUP,GT3,GT4,GTP,DIRT')
  # RECENT: the layout when the track has more than one in his lists; a cut on a whole word; one space
  Press 0 0 500
  $r1 = Reg 0 1; $r2 = Reg 1 1; $r3 = Reg 2 1; $r4 = Reg 3 1
  Check "RECENT: the layout under the track when the track has more than one (Road America: $($r1.s) / $($r2.s))" ($r1.t -eq 'GR86' -and (($r1.s -replace [char]0xA0, '~') -eq 'ROAD~AMERICA SHORT~WEST') -and (($r2.s -replace [char]0xA0, '~') -eq 'ROAD~AMERICA FULL~COURSE'))
  Check "RECENT: a long name is cut on a word ($($r3.t) / $($r3.s)); one space between words" ($r3.t -eq 'LEGENDS FORD' -and $r3.s -eq 'NORDSCHLEIFE')
  Check "RECENT: a track with one layout shows no layout ($($r4.s))" ($r4.s -eq 'LIME ROCK')
  $sl = Invoke-DeckJs $page "(() => [MyDrive.shortLine('Legends Ford  34 Coupe', 40), MyDrive.shortLine('NORDSCHLEIFE INDUSTRIEFAHRTEN', 14), MyDrive.shortLine('Superlongwordwithoutspaces', 8), MyDrive.shortLine('  a   b ', 10), MyDrive.carLines('Porsche 718 Cayman GT4').join('|')])()"
  Check "shortLine: one space, a whole word, a lone long word cut inside ($(@($sl) -join ' / '))" ($sl[0] -eq 'LEGENDS FORD 34 COUPE' -and $sl[1] -eq 'NORDSCHLEIFE' -and $sl[2] -eq 'SUPERLON' -and $sl[3] -eq 'A B' -and $sl[4] -eq '718 CAYMAN|GT4')
  $null = Sheet 'recent-layout'
  Press 6 3 400
  Check 'BACK returns to the AI RACE keys (START is there again)' ((Reg 4 1).t -eq 'START' -or (Reg 4 1).t -eq 'AGAIN')
  Press 7 3 700

  Section '7. irdash not answering'
  Js "__sd.cfg.fakeFetch = false; window.fetch = (u, o) => new Promise((res, rej) => { if (o && o.signal) o.signal.addEventListener('abort', () => rej(new Error('aborted'))); })" 100
  Deaf; Js "__sd.pressOpener('mydrive')" 3500
  Check 'a hung irdash: DASH OFFLINE on the keys, EXIT at 7,3 still leaves' ((Invoke-DeckJs $page 'MyDrive.offline') -eq $true)
  Start-Sleep -Milliseconds 300
  Press 7 3 700
  Check '... and EXIT took the deck back to your own keys' ((Cur) -eq 'main')
}
finally { Stop-DeckBrowser $b }
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
