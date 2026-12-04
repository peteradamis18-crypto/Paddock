# deck-review-test.ps1 (card D4): the deck's REVIEW screen, the RIG key's fix press, the live DRIVE key and the offline words.
# OFFLINE: the real add-on page (deck-intro\plugin.html with deck\keyart.js and deck\layout.json) in headless Chrome with the pretend Stream
# Deck app (tests\deck-mock.js, tests\deck-d4-lib.ps1). Every irdash answer is a pretend one; the review answers are the page test's own
# fixtures (tests\fixtures\review\card-practice-8.json, card-race.json). Nothing reaches the real irdash, Stream Deck or Windows.
#   1. REVIEW opens the page (/api/nav?to=review) and the RigReview screen; it reads /api/review?id=last
#   2. the keys: the track, three cards TURN n | 0.xxx, the subject's card marked, SHOW (gold), WATCH only with a clip, PREV / NEXT, EXIT 7,3
#   3. presses: a card, NEXT / PREV, SHOW, WATCH send wb-rv-subject / wb-rv-show / wb-rv-watch with the corner; a doubled press is one
#   4. a race: the clean-air card is the subject (as on the page), the three costliest corners on the keys
#   5. no lap, reading, irdash away: words only, EXIT still at 7,3 and still leaves
#   6. RIG: a press with a red or amber dot runs the fix (/api/doctor/run?quiet=1, the page's FIX) and says FIXING...; green does not;
#      not while driving; a doubled press is one fix; FIXING ends when the check has run again
#   7. DRIVE: RACE m:ss on gold within 60 min of the picked race, plain DRIVE outside it or with no race, whole minutes while driving;
#      a press sends the same key exe as before (key smart) once; nothing is sent without a press
#   8. the offline words: PADDOCK RESTARTING for 30 s, then OFFLINE (PRESS HOME on a screen); never DASH
# Pictures: tests\shots\rework\deck-review-*.png
#   powershell -ExecutionPolicy Bypass -File tests\deck-review-test.ps1
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'tests\deck-harness.ps1')
. (Join-Path $root 'tests\deck-d4-lib.ps1')
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$script:pass = 0; $script:fail = 0
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
function Section($t) { Assert-RigFree -Where $t; $t }
'Deck REVIEW screen, RIG fix, DRIVE countdown test (D4)'

$html = Join-Path $env:TEMP 'deck-review-test-harness.html'
$url = Build-D4Harness (Join-Path $root 'deck-intro\plugin.html') $html
Check 'the pretend page has the REVIEW, RACES, RIG and DRIVE keys and cannot reach the real irdash' (([IO.File]::ReadAllText($html)).Contains("'k-review'") -and -not ([IO.File]::ReadAllText($html)).Contains('return realFetch(url, opt);'))
$plug = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'))
$wbSrc = [IO.File]::ReadAllText((Join-Path $root 'dash\src\workbench.cs'))
Check 'irdash lets the three REVIEW commands through its workbench channel (rv-subject, rv-show, rv-watch)' ($wbSrc -match '"rv-subject", "rv-show", "rv-watch"')

$raceAt = [DateTime]::UtcNow.AddMinutes(14).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
$fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/showcase' = @{ seq = 0; play = $false; driving = $false }; '/sound' = @{ ready = $false }; '/ac' = @{ connected = $false }
  '/mydrive' = @{ ready = $true; pick = @{ mode = 'race'; car = 'Toyota GR86'; track = 'Road America'; layout = 'Full Course'; series = 'GR86 Cup'; raceAt = $raceAt } }
  '/doctor' = @{ ranAt = '2026-12-03T20:00:00'; running = $false; ok = 9; warn = 0; bad = 1 } }
$b = Start-DeckBrowser 10741
try {
  $page = New-DeckPage $b $url -Hidden
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  $rv8 = Read-D4Review $root 'card-practice-8'; $rvRace = Read-D4Review $root 'card-race'; $rvNolap = Read-D4Review $root 'card-nolap'
  $null = Invoke-DeckJs $page "(() => { window.__rv8 = $rv8; window.__rvRace = $rvRace; window.__rvNolap = $rvNolap; __sd.fx['/api/review'] = () => window.__rv; window.__rv = window.__rv8; window.__apis = []; __sd.onApi = p => window.__apis.push(p); return 1; })()"
  Start-Sleep -Seconds 2
  function Apis { @(Invoke-DeckJs $page 'window.__apis') | ForEach-Object { [uri]::UnescapeDataString($_) } }
  function ClearApis { $null = Invoke-DeckJs $page 'window.__apis.length = 0' }
  function Press($c, $r, $wait = 450) { $k = "$c,$r"; if ($script:lastKey -eq $k) { $ms = 850 - ((Get-Date) - $script:lastAt).TotalMilliseconds; if ($ms -gt 0) { Start-Sleep -Milliseconds ([int]$ms) } }; $script:lastKey = $k; $script:lastAt = Get-Date; $null = Invoke-DeckJs $page "(async () => { __sd.pressTile($c, $r); await __sd.sleep($wait); return 1; })()" }
  function Js($js, $wait = 300) { $null = Invoke-DeckJs $page "(async () => { $js; await __sd.sleep($wait); return 1; })()" }
  function Reg($c, $r) { Invoke-DeckJs $page "(() => { const r = Review.regions.find(x => $c >= x.c && $c < x.c + x.w && $r >= x.r && $r < x.r + x.h); return r ? { t: r.text, s: r.sub, st: r.style, a: r.act, g: r.arg, w: r.w, x: r.extra || '' } : null; })()" }
  function Cur { Invoke-DeckJs $page '__sd.cur' }
  function Use($name) { Js "window.__rv = window.$name; Review.force = true; await Review.poll()" 400 }
  function Sheet($name) { Start-Sleep -Milliseconds 600; return Save-DeckSheet $page (Join-Path $shots "deck-review-$name.png") }

  # ================= 1. opening =================
  Section '1. REVIEW opens the page and the screen'
  ClearApis
  $m = Invoke-DeckJs $page "__sd.measureOpen('review')"
  Start-Sleep -Milliseconds 1500
  $a = @(Apis)
  Check 'the REVIEW key asks irdash for the REVIEW page (/api/nav?to=review), as the old key did' (@($a | Where-Object { $_ -eq '/api/nav?to=review' }).Count -eq 1) ($a -join ' ')
  Check 'and opens the RigReview screen: all 32 keys get a picture' ((Cur) -eq 'RigReview' -and $m.allPicturesMs -ge 0) ($m | ConvertTo-Json -Compress)
  $rq = @(Invoke-DeckJs $page "__sd.fetchLog.map(f => f.u)" | Where-Object { $_ -like '/api/review*' })
  Check 'it reads the same answer as the page: /api/review?id=last' ($rq.Count -ge 1 -and @($rq | Where-Object { $_ -ne '/api/review?id=last' }).Count -eq 0) ($rq -join ' ')

  # ================= 2. the keys =================
  Section '2. the keys (practice, three cards)'
  $DOT = [string][char]0xB7
  Check 'row 0: the track over four keys (ROAD | ATLANTA)' ((Reg 0 0).t -eq 'ROAD ATLANTA' -and (Reg 0 0).w -eq 4 -and $null -eq (Reg 0 0).a)
  $c1 = Reg 0 1; $c2 = Reg 2 1; $c3 = Reg 4 1
  Check "the three cards in rank order with their time, two keys each: $($c1.t) / $($c2.t) / $($c3.t)" ($c1.t -eq "TURN 5 $DOT 0.312" -and $c2.t -eq "TURN 1 $DOT 0.221" -and $c3.t -eq "TURN 12 $DOT 0.138" -and $c1.w -eq 2 -and $c1.a -eq 'subject' -and $c1.g -eq '5')
  Check 'the subject (card 1, as the page) is marked: dark gold with a frame; the others plain' ($c1.st -eq 'stepOn' -and $c1.x -eq 'on' -and $c2.st -eq 'card' -and $c3.st -eq 'card')
  $sh = Reg 0 2; $wa = Reg 3 2
  Check "SHOW is the one gold key, three keys wide, on the subject: $($sh.t)" ($sh.t -eq 'SHOW TURN 5' -and $sh.st -eq 'sel' -and $sh.w -eq 3 -and $sh.a -eq 'show' -and $sh.g -eq '5' -and (Invoke-DeckJs $page "Review.regions.filter(x => x.style === 'sel').length") -eq 1)
  Check 'WATCH (green) is there: the subject has a clip' ($wa.t -eq 'WATCH TURN 5' -and $wa.st -eq 'go' -and $wa.a -eq 'watch' -and $wa.g -eq '5')
  Check 'PREV CORNER and NEXT CORNER on row 3 (two keys each), EXIT at 7,3' ((Reg 0 3).a -eq 'step' -and (Reg 0 3).g -eq -1 -and (Reg 2 3).a -eq 'step' -and (Reg 2 3).g -eq 1 -and (Reg 7 3).t -eq 'EXIT' -and (Reg 7 3).a -eq 'exit')
  Check 'no sentence and no word under the floor: every key text is 3 words at most' ((Invoke-DeckJs $page "Review.regions.every(r => String(r.text).split(/\s+/).filter(w => /[A-Z]/i.test(w)).length <= 3)") -eq $true)
  $null = Sheet 'practice'

  # ================= 3. presses =================
  Section '3. presses drive the page'
  ClearApis; Press 2 1
  $a = @(Apis)
  Check 'a card press makes it the subject and tells the page (wb-rv-subject a=1)' (@($a | Where-Object { $_ -match 'c=wb-rv-subject&a=1$' }).Count -eq 1 -and (Reg 2 1).st -eq 'stepOn' -and (Reg 0 1).st -eq 'card') ($a -join ' ')
  Check 'SHOW and WATCH follow the subject (SHOW TURN 1, WATCH TURN 1)' ((Reg 0 2).t -eq 'SHOW TURN 1' -and (Reg 3 2).t -eq 'WATCH TURN 1')
  ClearApis; Press 4 1
  Check 'card 3 has no clip: no WATCH key at all (no dead key), SHOW TURN 12' ($null -eq (Reg 3 2) -and $null -eq (Reg 4 2) -and (Reg 0 2).t -eq 'SHOW TURN 12')
  ClearApis; Press 2 3
  Check 'NEXT CORNER from the last goes round to the first (TURN 5) and tells the page' ((Reg 0 1).st -eq 'stepOn' -and @(Apis | Where-Object { $_ -match 'c=wb-rv-subject&a=5$' }).Count -eq 1) ((Apis) -join ' ')
  ClearApis; Press 0 3
  Check 'PREV CORNER goes back (TURN 12)' ((Reg 4 1).st -eq 'stepOn' -and @(Apis | Where-Object { $_ -match 'c=wb-rv-subject&a=12$' }).Count -eq 1)
  ClearApis
  $null = Invoke-DeckJs $page "(async () => { __sd.pressTile(2, 3); await __sd.sleep(60); __sd.pressTile(2, 3); await __sd.sleep(500); return 1; })()"
  $a = @(Apis | Where-Object { $_ -match 'wb-rv-subject' })
  Check 'a doubled NEXT press (60 ms apart) is one step' ($a.Count -eq 1 -and (Reg 0 1).st -eq 'stepOn') ($a -join ' ')
  ClearApis; Press 0 2
  Check 'SHOW sends wb-rv-show with the subject (a=5)' (@(Apis | Where-Object { $_ -match 'c=wb-rv-show&a=5$' }).Count -eq 1) ((Apis) -join ' ')
  ClearApis; Press 3 2
  Check 'WATCH sends wb-rv-watch with the subject (a=5)' (@(Apis | Where-Object { $_ -match 'c=wb-rv-watch&a=5$' }).Count -eq 1) ((Apis) -join ' ')
  Check 'every press carries the add-on''s secret (X-Paddock)' ((Invoke-DeckJs $page "__sd.fetchLog.filter(f => /wb-rv-/.test(f.u)).every(f => f.h && f.h['X-Paddock'])") -eq $true)

  # ================= 4. a race =================
  Section '4. a race review'
  Use '__rvRace'
  Js 'Review.n = null; Review.relayout()' 200
  Check 'a race: the three costliest corners on the card keys (TURN 1, TURN 5, TURN 12)' ((Reg 0 1).t -match '^TURN 1 ' -and (Reg 2 1).t -match '^TURN 5 ' -and (Reg 4 1).t -match '^TURN 12 ')
  $sub = Invoke-DeckJs $page "(() => { const j = window.__rvRace, c = Review.cur(); return { n: c && c.n, clean: String(j.race.cleanAir.corner.n) }; })()"
  Check "the subject is the clean-air card, as on the page (corner $($sub.clean)), SHOW names it" ($sub.n -eq $sub.clean -and (Reg 0 2).t -eq ('SHOW TURN ' + $sub.clean))
  $null = Sheet 'race'
  Use '__rvNolap'
  Check 'no full lap: one label, NO FULL LAP; no SHOW, no arrows; EXIT' ((Reg 0 1).t -eq 'NO FULL LAP' -and (Invoke-DeckJs $page "Review.regions.filter(r => r.act && r.act !== 'exit').length") -eq 0 -and (Reg 7 3).a -eq 'exit')
  $null = Sheet 'nolap'

  # ================= 5. reading, away =================
  Section '5. reading, irdash away, EXIT'
  Js "window.__rv = { state: 'working' }; Review.force = true; await Review.poll()" 300
  Check 'still reading: READING LAPS (amber), EXIT' ((Reg 0 0).t -eq 'READING LAPS' -and (Reg 0 0).st -eq 'amber' -and (Reg 7 3).a -eq 'exit')
  Js "window.__rv = window.__rv8; Review.force = true; await Review.poll()" 300
  $null = Invoke-DeckJs $page "(async () => { window.__okFetch = window.fetch; window.fetch = () => Promise.reject(new Error('irdash away')); Review.force = true; Health.lastOk = performance.now(); await __sd.sleep(3500); return 1; })()"
  Check 'irdash away: the screen says so within 3.5 s' ((Invoke-DeckJs $page 'Review.offline') -eq $true)
  $w1 = Invoke-DeckJs $page "Object.values(Review.shown)[0]"
  Check "the first 30 s it is PADDOCK RESTARTING (the look is $w1)" ($w1 -eq 'offline:RESTARTING')
  $null = Sheet 'restarting'
  $null = Invoke-DeckJs $page "(async () => { Health.lastOk = performance.now() - 31000; await __sd.sleep(1600); return 1; })()"
  $w2 = Invoke-DeckJs $page "Object.values(Review.shown)[0]"
  Check "after 30 s it is PADDOCK OFFLINE with PRESS HOME (the look is $w2)" ($w2 -eq 'offline:OFFLINE')
  $null = Sheet 'offline'
  Check 'the add-on never says DASH on a key (the offline words are PADDOCK)' ($plug -notmatch "'DASH OFFLINE'|\['DASH'" -and $plug -match "main: \['PADDOCK', 'RESTARTING'\]" -and $plug -match "main: \['PADDOCK', 'OFFLINE'\], sub: \['PRESS', 'HOME'\]")
  $null = Invoke-DeckJs $page "(async () => { window.fetch = window.__okFetch; await __sd.sleep(2500); return 1; })()"
  Check 'irdash back: the screen comes back by itself' ((Invoke-DeckJs $page 'Review.offline') -eq $false -and (Reg 0 1).a -eq 'subject')
  Press 7 3 1500
  Check 'EXIT at 7,3 leaves the screen (the page stays on REVIEW)' ((Cur) -eq 'main')

  # ================= 6. RIG =================
  Section '6. RIG: a press with an amber or red dot runs the fix'
  # the 5 s summary would put the pretend doctor and pick back between two steps: it is held still here (section 7 calls it itself)
  $null = Invoke-DeckJs $page "(() => { window.__rigTick = Rig.keyTick; Rig.keyTick = async () => { }; window.__liveTick = Live.tick; Live.tick = async () => { }; return 1; })()"
  Start-Sleep -Milliseconds 1300
  $null = Invoke-DeckJs $page "(async () => { Rig.d = { ranAt: '2026-12-03T20:00:00', running: false, ok: 9, warn: 0, bad: 1 }; Rig.driving = false; Rig.fixAt = 0; Rig.openedAt = 0; Rig.keyIcon(true); return 1; })()"
  ClearApis
  $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('rig'); await __sd.sleep(80); __sd.pressOpener('rig'); await __sd.sleep(500); return 1; })()"
  $a = @(Apis)
  Check 'red dot: one press runs the page''s FIX (/api/doctor/run?quiet=1) and opens the RIG page; the doubled press is one' (@($a | Where-Object { $_ -eq '/api/doctor/run?quiet=1' }).Count -eq 1 -and @($a | Where-Object { $_ -eq '/api/nav?to=rig' }).Count -eq 1) ($a -join ' ')
  Check 'the key says FIXING... at once (amber words, the dot unchanged)' ((Invoke-DeckJs $page 'Rig.keyShown') -eq ('bad' + 'FIXING' + [char]0x2026))
  $null = Save-D4Keys $page @('k-rig') @('RIG PRESSED') (Join-Path $shots 'deck-review-rig-fixing.png')
  $null = Invoke-DeckJs $page "(async () => { Rig.d = { ranAt: '2026-12-03T20:00:00', running: true, ok: 9, warn: 0, bad: 1 }; Rig.keyIcon(false); return 1; })()"
  Check 'while the check runs (same ranAt, running) it still says FIXING...' ((Invoke-DeckJs $page 'Rig.keyShown') -match 'FIXING')
  $null = Invoke-DeckJs $page "(async () => { Rig.d = { ranAt: '2026-12-03T20:00:40', running: false, ok: 10, warn: 0, bad: 0 }; Rig.keyIcon(false); return 1; })()"
  Check 'the check ran again: FIXING... goes, the key shows the new state (ALL GOOD, green dot)' ((Invoke-DeckJs $page 'Rig.keyShown') -eq 'okALL GOOD')
  ClearApis; $null = Invoke-DeckJs $page "(async () => { Rig.d = { ranAt: '2026-12-03T20:00:40', running: false, ok: 10, warn: 0, bad: 0 }; Rig.openedAt = 0; __sd.pressOpener('rig'); await __sd.sleep(400); return 1; })()"
  $a = @(Apis)
  Check 'green dot: a press only opens the RIG page (no fix)' (@($a | Where-Object { $_ -match 'doctor/run' }).Count -eq 0 -and @($a | Where-Object { $_ -eq '/api/nav?to=rig' }).Count -eq 1) ($a -join ' ')
  $null = Invoke-DeckJs $page "(async () => { Rig.d = { ranAt: '2026-12-03T21:00:00', running: false, ok: 9, warn: 1, bad: 0 }; Rig.fixAt = 0; Rig.openedAt = 0; Rig.keyIcon(true); return 1; })()"
  ClearApis; $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('rig'); await __sd.sleep(400); return 1; })()"
  Check 'amber dot: a press runs the fix too' (@(Apis | Where-Object { $_ -eq '/api/doctor/run?quiet=1' }).Count -eq 1)
  $null = Invoke-DeckJs $page "(async () => { Rig.fixAt = 0; Rig.openedAt = 0; Rig.driving = true; Rig.keyIcon(true); return 1; })()"
  ClearApis; $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('rig'); await __sd.sleep(400); return 1; })()"
  $a = @(Apis)
  Check 'while he drives: no fix is asked for (the Doctor refuses in a session); the top screen says why' (@($a | Where-Object { $_ -match 'doctor/run' }).Count -eq 0 -and @($a | Where-Object { $_ -match '^/api/keymsg\?key=rig&text=Fix: not while driving&kind=no$' }).Count -eq 1) ($a -join ' ')
  $null = Invoke-DeckJs $page "(async () => { Rig.driving = false; Rig.fixAt = performance.now() - 31000; Rig.fixFrom = '2026-12-03T21:00:00'; Rig.keyIcon(false); return 1; })()"
  Check 'FIXING... never stays: 30 s at most' ((Invoke-DeckJs $page 'Rig.keyShown') -notmatch 'FIXING')

  # ================= 7. DRIVE =================
  Section '7. DRIVE: the race countdown'
  $null = Invoke-DeckJs $page "(async () => { Live.pick = { mode: 'race', raceAt: '$raceAt' }; Live.driving = false; Live.paint(true); await __sd.sleep(200); return 1; })()"
  $sp = Invoke-DeckJs $page 'Live.driveSpec()'
  Check "within the hour: RACE and m:ss on the gold fill, no glyph ($($sp.label -join ' '))" ($sp.label[0] -eq 'RACE' -and $sp.label[1] -match '^1[34]:\d\d$' -and $sp.role -eq 'gold' -and -not $sp.glyph)
  Check 'the key shows exactly that picture' ((Invoke-DeckJs $page "(() => { Live.paint(false); return __sd.images['k-drive'] === KEYART.keyPng(Live.driveSpec()); })()") -eq $true)   # paint and look in the same tick: the countdown moves every second
  $t0 = Invoke-DeckJs $page 'performance.now()'; $t1 = (Invoke-DeckJs $page 'Live.driveSpec()').label[1]; Start-Sleep -Milliseconds 2300; $t2 = (Invoke-DeckJs $page 'Live.driveSpec()').label[1]
  $img = (Invoke-DeckJs $page "__sd.imgLog.filter(x => x.ctx === 'k-drive' && x.t >= $t0).length") -ge 2
  Check "it counts down by itself, once a second ($t1 -> $t2), and the key follows" ($t1 -ne $t2 -and $img -eq $true)
  $null = Save-D4Keys $page @('k-drive') @('RACE IN 14 MIN') (Join-Path $shots 'deck-review-drive-race.png')
  Js "Live.driving = true" 50
  Check 'while he drives: whole minutes (14 MIN), no seconds ticking on a key in the car' ((Invoke-DeckJs $page 'Live.driveSpec()').label[1] -match '^1[45] MIN$')
  Js "Live.driving = false; Live.pick = { mode: 'race', raceAt: new Date(Date.now() + 61 * 60000).toISOString() }" 50
  Check '61 minutes away: the plain DRIVE' ((Invoke-DeckJs $page 'Live.driveSpec()').label -join ' ' -eq 'DRIVE' -and (Invoke-DeckJs $page 'Live.driveSpec()').glyph -eq 'play')
  Js "Live.pick = { mode: 'race', raceAt: new Date(Date.now() - 60000).toISOString() }" 50
  Check 'a race that has started: the plain DRIVE' ((Invoke-DeckJs $page 'Live.driveSpec()').label -join ' ' -eq 'DRIVE')
  Js "Live.pick = { mode: 'again', car: 'Toyota GR86', track: 'Road America', raceAt: '' }" 50
  Check 'DRIVE AGAIN (no race in the hour): the plain DRIVE' ((Invoke-DeckJs $page 'Live.driveSpec()').label -join ' ' -eq 'DRIVE')
  Js "Live.pick = null" 50
  Check 'an older irdash without the pick: the plain DRIVE' ((Invoke-DeckJs $page 'Live.driveSpec()').label -join ' ' -eq 'DRIVE')
  $sum = Invoke-DeckJs $page "(async () => { const s = await (await fetch('http://localhost:8199/deck/summary')).json(); await window.__liveTick.call(Live, s); return Live.pick; })()"
  Check 'the pick comes from /deck/summary (mydrive.pick: mode race, raceAt)' ($sum.mode -eq 'race' -and $sum.raceAt -eq $raceAt)
  ClearApis; Start-Sleep -Milliseconds 3000
  Check 'nothing is sent without a press (nothing starts by itself)' (@(Apis | Where-Object { $_ -match 'c=key' }).Count -eq 0)
  ClearApis
  $null = Invoke-DeckJs $page "(async () => { const k = { action: 'com.peter.rigintro.live', context: 'k-drive', payload: { settings: { what: 'drive' }, coordinates: { column: 1, row: 0 } } }; const d = () => __sd.ws.onmessage({ data: JSON.stringify(Object.assign({ event: 'keyDown' }, k)) }); d(); await __sd.sleep(90); d(); await __sd.sleep(600); return 1; })()"
  $a = @(Apis)
  Check 'a press runs the same key exe as before (/api/do?c=key&a=smart); the doubled press is one' (@($a | Where-Object { $_ -eq '/api/do?c=key&a=smart' }).Count -eq 1) ($a -join ' ')
  Check 'irdash runs keys\smart.exe for it (phone.cs key, keys.map from layout.json phoneOnly)' ((Get-Content (Join-Path $root 'dash\src\phone.cs') -Raw) -match 'public static bool Handles\(string c\) \{ return c == "key"; \}' -and ((Get-Content (Join-Path $root 'deck\layout.json') -Raw | ConvertFrom-Json).phoneOnly | Where-Object { $_.exe -eq 'smart' -and $_.args -eq 'smart' }))

  # ================= 8. the offline words on the opener keys =================
  Section '8. the opener keys while irdash is away'
  $gw = Invoke-DeckJs $page "(() => { Health.lastOk = performance.now() - 8000; const a = Health.word(); Health.lastOk = performance.now() - 31000; const b = Health.word(); Health.lastOk = 0; const c = Health.word(); Health.lastOk = performance.now(); return [a, b, c]; })()"
  Check "Health.word: 8 s after the last answer RESTARTING, after 30 s OFFLINE, never answered OFFLINE ($($gw -join ', '))" (($gw -join ',') -eq 'RESTARTING,OFFLINE,OFFLINE')
  $g = Invoke-DeckJs $page "(async () => { Health.grey = false; Health.failed = 0; Health.lastOk = performance.now() - 6000; Health.tick(false); Health.tick(false); const r = { grey: Health.grey, w: Health.greyWord, same: __sd.images['k-review'] === Health.greyPic('REVIEW', 'RESTARTING', Review.openerSpec('k-review')) }; Health.lastOk = performance.now() - 40000; Health.tick(false); r.w2 = Health.greyWord; r.same2 = __sd.images['k-review'] === Health.greyPic('REVIEW', 'OFFLINE', Review.openerSpec('k-review')); return r; })()"
  Check 'two failed summaries: the opener keys grey with RESTARTING (amber), then OFFLINE once 30 s have passed' ($g.grey -eq $true -and $g.w -eq 'RESTARTING' -and $g.same -eq $true -and $g.w2 -eq 'OFFLINE' -and $g.same2 -eq $true) ($g | ConvertTo-Json -Compress)
  $null = Save-D4Keys $page @('k-review', 'k-drive', 'k-rig') @('REVIEW AWAY', 'DRIVE AWAY', 'RIG AWAY') (Join-Path $shots 'deck-review-keys-offline.png')
  $o = Invoke-DeckJs $page "(() => { Health.lastOk = performance.now() - 5000; const a = offWords(); Health.lastOk = performance.now() - 40000; const b = offWords(); Health.lastOk = performance.now(); return [a, b]; })()"
  Check 'the RACES and AC screens say PADDOCK RESTARTING, then PADDOCK OFFLINE with PRESS HOME' ($o[0].text -eq 'PADDOCK RESTARTING' -and $o[0].sub -eq '' -and $o[1].text -eq 'PADDOCK OFFLINE' -and $o[1].sub -eq 'PRESS HOME')
  $e = @(Invoke-DeckJs $page 'window.__errs')
  Check 'no page errors' ($e.Count -eq 0) ($e -join ' | ')
}
finally { Stop-DeckBrowser $b }

"`n$script:pass ok, $script:fail FAIL"
exit $(if ($script:fail) { 1 } else { 0 })
