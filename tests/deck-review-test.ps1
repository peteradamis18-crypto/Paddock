# deck-review-test.ps1 (card D4): the deck's REVIEW screen, the RIG key's fix press, the race countdown on the AI RACE key and the offline words.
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
#   7. D5: OFFICIAL shows the race countdown within 60 min of the picked race (14 MIN, then 9:30; whole minutes while driving), plain outside
#      it; a press runs the official key exe; AI RACE plain, a press still opens its screen; DRIVE stays the key exe; nothing sent without a press
#   7b. D5: corner names (LEFT HOOK) and +0.374, LAPS at 5,3, ◀ DRIVE / DRIVE ▶ through the last ten drives (abandoned skipped), the REVIEW
#      key's +0.624 after a race and its press opening that corner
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
'Deck REVIEW screen, RIG fix, AI RACE countdown test (D4)'

$html = Join-Path $env:TEMP 'deck-review-test-harness.html'
$url = Build-D4Harness (Join-Path $root 'deck-intro\plugin.html') $html
# D5: the OFFICIAL key (an add-on key now: it paints the race countdown)
[IO.File]::WriteAllText($html, ([IO.File]::ReadAllText($html)).Replace("['k-rig', 'com.peter.rigintro.rig', 4, 0]", "['k-rig', 'com.peter.rigintro.rig', 4, 0], ['k-official', 'com.peter.rigintro.official', 3, 0]"), (New-Object Text.UTF8Encoding($false)))
Check 'the pretend page has the REVIEW, RACES, RIG and AI RACE keys and cannot reach the real irdash' (([IO.File]::ReadAllText($html)).Contains("'k-review'") -and -not ([IO.File]::ReadAllText($html)).Contains('return realFetch(url, opt);'))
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
  $k0 = Reg 0 0; $tr = Reg 1 0; $dy = Reg 2 0
  Check "D6 (item 11): row 0 is the result at key 0 (a practice: $($k0.t) / $($k0.s)), D7: the track on ONE key, key 1 ($($tr.t)), the day at key 2 ($($dy.t) / $($dy.s))" ($k0.t -eq 'PRACTICE' -and $k0.s -eq '10 LAPS' -and $k0.w -eq 1 -and $tr.t -eq 'ROAD ATL' -and $tr.w -eq 1 -and $null -eq $tr.a -and $null -eq (Reg 3 0) -and $dy.t -match '^(TODAY|MON|TUE|WED|THU|FRI|SAT|SUN|\d+ [A-Z]{3})$' -and $dy.s -match '^\d\d:\d\d$')
  $c1 = Reg 0 1; $c2 = Reg 2 1; $c3 = Reg 4 1
  Check "the three cards in rank order with their time, two keys each: $($c1.t) / $($c2.t) / $($c3.t)" ($c1.t -eq "TURN 5 $DOT +0.312" -and $c2.t -eq "TURN 1 $DOT +0.221" -and $c3.t -eq "TURN 12 $DOT +0.138" -and $c1.w -eq 2 -and $c1.a -eq 'subject' -and $c1.g -eq '5')
  Check 'the subject (card 1, as the page) is marked: an ink fill (D5: selected = ink); the others plain' ($c1.st -eq 'stepOn' -and $c1.x -eq 'on' -and $c2.st -eq 'card' -and $c3.st -eq 'card')
  $sh = Reg 0 2; $wa = Reg 3 2
  Check "SHOW is the one gold key, three keys wide, on the subject: $($sh.t)" ($sh.t -eq 'SHOW TURN 5' -and $sh.st -eq 'primary' -and $sh.w -eq 3 -and $sh.a -eq 'show' -and $sh.g -eq '5' -and (Invoke-DeckJs $page "Review.regions.filter(x => x.style === 'primary' || x.style === 'sel').length") -eq 1)
  Check 'WATCH (grey since D6: green only starts a session) is there: the subject has a clip' ($wa.t -eq 'WATCH TURN 5' -and $wa.st -eq 'grey' -and $wa.a -eq 'watch' -and $wa.g -eq '5' -and (Invoke-DeckJs $page "Review.regions.filter(x => x.style === 'go' || x.style === 'goBright').length") -eq 0)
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
  # D6 (findings-pass-4 item 4): the clean-air card's corner (TURN 1, its own +0.183) is the costliest corner's card key (+0.624): one number
  $one = Invoke-DeckJs $page "(() => { const sh = Review.regions.find(r => r.act === 'show'), card = Review.regions.find(r => r.act === 'subject' && r.arg === sh.arg), wa = Review.regions.find(r => r.act === 'watch'); return { show: sh.parts.main.join(' '), card: card.text, watch: !!wa, clean: window.__rvRace.race.cleanAir.lost }; })()"
  Check "D6: SHOW carries the card key's number, never the clean-air card's ($($one.show) under the key $($one.card); clean air alone was +$($one.clean)); WATCH keeps the clean-air clip" ($one.show -eq 'SHOW TURN 1 +0.624' -and $one.card -eq "TURN 1 $DOT +0.624" -and $one.watch -eq $true) ($one | ConvertTo-Json -Compress)
  # D7 (findings-pass-5 item 10): the region and the pixels once disagreed (SHOW TURN 1 +0.221 was drawn under TURN 1 · +0.624: the cached
  # picture's look ignored the key's span text). So the picture is part of the check: what the deck was SENT for the three SHOW keys must be
  # exactly what the region draws now (a fresh drawing of each key), and the number must be in the region the test just read.
  $pix = Invoke-DeckJs $page "(() => { const same = [0, 1, 2].map(c => Review.encode(c + ',2') === __sd.images[__sd.tileCtx(c, 2)]); const sh = Review.regions.find(r => r.act === 'show'); return { same, main: sh.parts.main.join(' '), look: Review.looks['0,2'] }; })()"
  Check "D7: the three SHOW keys' pictures are the ones the region draws now (sent = fresh: $(@($pix.same) -join '/')), and the look carries its number ($($pix.main))" ((@($pix.same) -join ',') -eq 'True,True,True' -and $pix.look -match '\+0\.624')
  $stale = Invoke-DeckJs $page "(async () => { const old = Review.looks['0,2'], orig = Review.build; Review.build = function () { const R = orig.call(Review); const s = R.find(r => r.act === 'show'); s.parts = { main: ['SHOW', s.parts.main[1], '+0.221'], sub: [] }; return R; }; Review.relayout(); const fresh = Review.looks['0,2']; Review.build = orig; Review.relayout(); return { changed: old !== fresh }; })()"
  Check 'D7: the same words with another number is another picture (the look includes the span text, so a cached picture cannot go stale)' ($stale.changed -eq $true)
  Js 'Review.relayout()' 200
  # D7 (findings-pass-5 item 11): a track name is one key, never ROAD | ATLANTA over two keys with a blank third
  $tn = Invoke-DeckJs $page "['Road Atlanta', 'Virginia International Raceway', 'Lime Rock Park', 'Road America', 'Watkins Glen International', 'Circuit de Spa-Francorchamps', 'Nurburgring Nordschleife', 'Red Bull Ring', 'Daytona International Speedway', ''].map(x => raceKeyTrack(x))"
  Check "D7: the short track names (one key: at most two words of 8 letters): $(@($tn) -join ' / ')" ((@($tn)[0..2] -join '/') -eq 'ROAD ATL/VIR/LIME ROCK' -and @($tn | Where-Object { @($_ -split ' ').Count -gt 2 -or @($_ -split ' ' | Where-Object { $_.Length -gt 8 -or $_.Length -lt 1 }).Count -gt 0 }).Count -eq 0)
  $spans = Invoke-DeckJs $page "Review.regions.filter(r => r.w > 1 && r.r === 0).map(r => r.text)"
  Check 'D7: the REVIEW screen draws no word run over several keys on its top row (the track name is on key 1 alone)' (@($spans).Count -eq 0 -and (Reg 1 0).t -eq 'ROAD ATL')
  $k0 = Reg 0 0
  Check "D6 (item 11): a race's key 0 is the result, P4 over ▲3 (started 7th): $($k0.t) / $($k0.s)" ($k0.t -eq 'P4' -and $k0.s -eq ([string][char]0x25B2 + '3'))
  $rr = Invoke-DeckJs $page "[rvResult({ type: 'Race', result: { finish: 11, start: 2 } }), rvResult({ type: 'Race', result: { finish: 5, start: 5 } }), rvResult({ type: 'Race', result: { finish: 0 } }), rvResult({ type: 'Qualify', laps: 3 })].map(x => x.main + '/' + x.sub)"
  Check "the result's forms: $(@($rr) -join ', ')" ((@($rr) -join ',') -eq ('P11/' + [char]0x25BC + '9,P5/=,P' + [char]0x2013 + '/,QUALI/3 LAPS'))
  $r1 = Invoke-DeckJs $page "[rvResult({ type: 'Race', result: { finish: 1, start: 1, field: 1 } }), rvResult({ type: 'Race', result: { finish: 12, start: 20, field: 20 } })].map(x => x.main + '/' + x.sub)"
  Check "W54 FROM P1 is absent in a one-car race, FROM P20 stays when he started last ($(@($r1) -join ', '))" ((@($r1) -join ',') -eq 'P1/=,P12/FROM P20')
  $null = Sheet 'race'
  # W51 (findings-pass-41 items 3-4): FROM P20 on key 0 when he started last; key 3 says OFFICIAL over SOF 1450 (AI RACE over nothing; nothing for a plain race)
  $offJ = Read-D4Review $root 'card-race-official'
  $null = Invoke-DeckJs $page "(() => { window.__rvOff = $offJ; const a = JSON.parse(JSON.stringify(window.__rvOff)); a.session.result.official = false; a.session.result.ai = true; window.__rvAi = a; const p = JSON.parse(JSON.stringify(window.__rvOff)); p.session.result.official = false; p.session.result.ai = false; window.__rvPlain = p; return 1; })()"
  Use '__rvOff'
  $k0 = Reg 0 0; $k3 = Reg 3 0
  Check "W51 key 0 of a race that started last says P12 over FROM P20 ($($k0.t) / $($k0.s))" ($k0.t -eq 'P12' -and $k0.s -eq 'FROM P20')
  Check "W51 key 3 says OFFICIAL over SOF 1450 ($($k3.t) / $($k3.s)); never on key 0" ($k3.t -eq 'OFFICIAL' -and $k3.s -eq 'SOF 1450' -and $k0.t -notmatch 'OFFICIAL')
  $null = Sheet 'official'
  $k3sz = Invoke-DeckJs $page "(() => { const r = Review.regions.find(x => x.c === 3 && x.r === 0); return r && r.size; })()"
  Check "W51 key 3 is drawn at 16 px ($k3sz)" ($k3sz -eq 16)
  Use '__rvAi'; $k3 = Reg 3 0
  Check "W51 an AI race: key 3 says AI RACE over nothing ($($k3.t) / $($k3.s))" ($k3.t -eq 'AI RACE' -and -not $k3.s)
  Use '__rvPlain'; $k3 = Reg 3 0
  Check 'W51 a plain race: key 3 says nothing' ($k3 -eq $null -or -not $k3.t)
  Use '__rvRace'; $k3 = Reg 3 0
  Check 'W51 the old race fixture (started 7th of an unknown field): key 3 says nothing, key 0 keeps the arrow' (($k3 -eq $null -or -not $k3.t) -and (Reg 0 0).s -eq ([string][char]0x25B2 + '3'))
  Use '__rv8'; $k3 = Reg 3 0
  Check 'W51 a practice: key 3 says nothing' ($k3 -eq $null -or -not $k3.t)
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
  $null = Invoke-DeckJs $page "(() => { window.__rigTick = Rig.keyTick; Rig.keyTick = async () => { }; return 1; })()"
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
  Check 'while he drives: no fix is asked for (the Doctor refuses in a session); the top screen says why (plugin.html Rig.open: the word is NOT WHILE DRIVING since the labels went to capitals)' (@($a | Where-Object { $_ -match 'doctor/run' }).Count -eq 0 -and @($a | Where-Object { $_ -match '^/api/keymsg\?key=rig&text=NOT WHILE DRIVING&kind=no$' }).Count -eq 1) ($a -join ' ')
  $null = Invoke-DeckJs $page "(async () => { Rig.driving = false; Rig.fixAt = performance.now() - 31000; Rig.fixFrom = '2026-12-03T21:00:00'; Rig.keyIcon(false); return 1; })()"
  Check 'FIXING... never stays: 30 s at most' ((Invoke-DeckJs $page 'Rig.keyShown') -notmatch 'FIXING')

  # ================= 7. the race countdown on the OFFICIAL key (D5: it was on AI RACE; DRIVE stays the key exe) =================
  Section '7. OFFICIAL: the race countdown (D5)'
  $L = Get-Content (Join-Path $root 'deck\layout.json') -Raw | ConvertFrom-Json
  $drv = $L.pages.MAIN | Where-Object { $_.label[0] -eq 'DRIVE' }
  Check 'DRIVE is the plain key exe it was (smart): it works while irdash restarts' ($drv.action.exe -eq 'smart' -and $drv.action.args -eq 'smart' -and -not $drv.action.plugin -and @($L.phoneOnly | Where-Object { $_.exe -eq 'smart' }).Count -eq 0)
  function Note($js) { Invoke-DeckJs $page "(() => { $js; Official.keyIcon(true); return { note: Official.note(), shown: Official.keyShown, same: __sd.images['k-official'] === KEYART.keyPng(Object.assign({}, Official.openerSpec('k-official'), { note: '', noteColor: '', count: officialCount(Official.note()) })) }; })()" }
  $n = Note "Official.pick = { mode: 'race', raceAt: '$raceAt' }; Official.driving = false"
  Check "within the hour: the OFFICIAL key's note reads whole minutes above ten ($($n.note)), the key otherwise the OFFICIAL key" ($n.note -match '^1[34] MIN$' -and $n.same -eq $true)
  $null = Save-D4Keys $page @('k-official') @('OFFICIAL 13 MIN') (Join-Path $shots 'deck-review-official-minutes.png')   # D7: the number big, the unit small
  $cnt = Invoke-DeckJs $page "(() => ({ a: officialCount('13 MIN'), b: officialCount('4:55'), c: officialCount('') }))()"
  Check "D7: the face draws the number big and the unit small (13 over MIN; 4:55 alone; no countdown: nothing)" ($cnt.a.main -eq '13' -and $cnt.a.unit -eq 'MIN' -and $cnt.b.main -eq '4:55' -and $cnt.b.unit -eq '' -and $null -eq $cnt.c)
  $u = Note "Official.pick = { mode: 'race', raceAt: new Date(Date.now() + 9 * 60000 + 30500).toISOString() }"
  $t0 = Invoke-DeckJs $page 'performance.now()'; $t1 = $u.note; Start-Sleep -Milliseconds 2300; $t2 = (Note '1').note
  $img = (Invoke-DeckJs $page "__sd.imgLog.filter(x => x.ctx === 'k-official' && x.t >= $t0).length") -ge 2
  Check "under ten minutes m:ss ($t1), counting down by itself once a second ($t1 -> $t2), the key follows" ($t1 -match '^9:[23]\d$' -and $t1 -ne $t2 -and $img -eq $true)
  $null = Save-D4Keys $page @('k-official') @('RACE IN 9 MIN') (Join-Path $shots 'deck-review-official-race.png')
  Check 'while he drives: whole minutes (9 MIN), no seconds ticking on a key in the car' ((Note 'Official.driving = true').note -eq '9 MIN')
  Check '61 minutes away: the plain OFFICIAL (no note)' ((Note "Official.driving = false; Official.pick = { mode: 'race', raceAt: new Date(Date.now() + 61 * 60000).toISOString() }").note -eq '')
  Check 'a race that has started: the plain OFFICIAL' ((Note "Official.pick = { mode: 'race', raceAt: new Date(Date.now() - 60000).toISOString() }").note -eq '')
  Check 'DRIVE AGAIN (no race in the hour): the plain OFFICIAL' ((Note "Official.pick = { mode: 'again', car: 'Toyota GR86', track: 'Road America', raceAt: '' }").note -eq '')
  Check 'an older irdash without the pick: the plain OFFICIAL' ((Note 'Official.pick = null').note -eq '')
  # D6 (findings-pass-4 item 6, PLAN 11's decision): from T-10 the key leads to the race; in a Test Drive from T-5 it reads QUIT · 4:55
  function Ofc($js) { Invoke-DeckJs $page "(async () => { $js; Official.keyIcon(true); const quitPic = KEYART.keyPng(Object.assign({}, Official.openerSpec('k-official'), { note: '', noteColor: '', label: ['QUIT'], glyph: 'menu', count: officialCount(Official.note()) })); const r = { mode: Official.mode(), note: Official.note(), shown: Official.keyShown, quitPic: __sd.images['k-official'] === quitPic }; window.__apis.length = 0; Official.openedAt = 0; await Official.open(); await __sd.sleep(100); r.apis = window.__apis.slice(); return r; })()" }
  $go = Ofc "Official.pick = { mode: 'race', raceAt: new Date(Date.now() + 7 * 60000 + 20500).toISOString() }; Official.session = false; Official.race = {}; Official.driving = false"
  Check "D6: seven minutes before, out of a session: OFFICIAL over the countdown ($($go.note)), and a press opens the Official page on that series (ofrace), not the plain page" ($go.mode -eq 'go' -and $go.note -match '^7:[12]\d$' -and $go.shown -eq ('k' + $go.note) -and @($go.apis | Where-Object { $_ -eq '/api/do?c=ofrace' }).Count -eq 1 -and @($go.apis | Where-Object { $_ -match 'c=key' }).Count -eq 0) ($go | ConvertTo-Json -Compress)
  $null = Save-D4Keys $page @('k-official') @('OFFICIAL 7 MIN') (Join-Path $shots 'deck-review-official-go.png')
  $q = Ofc "Official.pick = { mode: 'race', raceAt: new Date(Date.now() + 4 * 60000 + 55500).toISOString() }; Official.session = true; Official.race = { session: true, test: true, id: 'o12345678' }; Official.driving = true"
  Check "D6: in a Test Drive at T-5 the key reads QUIT over $($q.note) (m:ss even in the car: the time left to act), and one press is ofrace (irdash quits to the menu, then opens the series)" ($q.mode -eq 'quit' -and $q.note -match '^4:5\d$' -and $q.shown -eq ('kQ' + $q.note) -and $q.quitPic -eq $true -and @($q.apis | Where-Object { $_ -eq '/api/do?c=ofrace' }).Count -eq 1) ($q | ConvertTo-Json -Compress)
  $null = Save-D4Keys $page @('k-official') @('QUIT 4:55') (Join-Path $shots 'deck-review-official-quit.png')
  $q8 = Ofc "Official.pick = { mode: 'race', raceAt: new Date(Date.now() + 8 * 60000 + 30000).toISOString() }; Official.session = true; Official.race = { session: true, test: true }; Official.driving = true"
  $ai = Ofc "Official.pick = { mode: 'race', raceAt: new Date(Date.now() + 3 * 60000 + 30000).toISOString() }; Official.session = true; Official.race = { session: true, test: false }; Official.driving = true"
  Check "a Test Drive eight minutes before ($($q8.note)) and any other session three minutes before ($($ai.note)): the plain countdown, a press as before" ($q8.mode -eq '' -and $q8.note -eq '8 MIN' -and $ai.mode -eq '' -and $ai.note -eq '3 MIN' -and @($q8.apis + $ai.apis | Where-Object { $_ -eq '/api/do?c=key&a=official' }).Count -eq 2 -and @($q8.apis + $ai.apis | Where-Object { $_ -match 'ofrace' }).Count -eq 0)
  $tk = Invoke-DeckJs $page "(async () => { __sd.fx['/official/race'] = { session: true, test: true, id: 'o12345678' }; const n0 = __sd.fetchLog.filter(f => f.u === '/official/race').length; Official.raceAskedAt = -1e9; await Official.keyTick({ mydrive: { pick: { mode: 'race', raceAt: new Date(Date.now() + 30 * 60000).toISOString() }, session: true }, showcase: { driving: true } }); const n1 = __sd.fetchLog.filter(f => f.u === '/official/race').length; Official.raceAskedAt = -1e9; await Official.keyTick({ mydrive: { pick: { mode: 'race', raceAt: new Date(Date.now() + 4 * 60000).toISOString() }, session: true }, showcase: { driving: true } }); const n2 = __sd.fetchLog.filter(f => f.u === '/official/race').length; return { far: n1 - n0, near: n2 - n1, mode: Official.mode(), shown: Official.keyShown }; })()"
  Check "irdash's /official/race is asked only inside the ten minutes (30 min away: $($tk.far) asks; 4 min away: $($tk.near)); a Test Drive there makes the key QUIT ($($tk.shown))" ($tk.far -eq 0 -and $tk.near -eq 1 -and $tk.mode -eq 'quit' -and $tk.shown -match '^kQ') ($tk | ConvertTo-Json -Compress)
  $ofc = [IO.File]::ReadAllText((Join-Path $root 'dash\src\official.cs'))
  Check 'irdash: ofrace runs "official register --dry <id>" out of a session, quitmain first in a Test Drive, refuses any other session; /official/race answers session, test, id' ($ofc -match '"ofscan", "ofdry", "ofrace"' -and $ofc -match 'if \(!RigState\.SessionOn\) \{ RunIrdeck\(open\); return true; \}' -and $ofc -match 'if \(!InTestDrive\(\)\) return false;' -and $ofc -match 'RunIrdeck\("--key official-quit quitmain", open\)' -and $ofc -match 'path == "/official/race"' -and $ofc -match '"EventType"\), "Test"')
  $null = Invoke-DeckJs $page "(() => { Official.session = false; Official.race = null; Official.driving = false; Official.pick = null; Official.keyIcon(true); return 1; })()"
  $ai = Invoke-DeckJs $page "(() => { MyDrive.m = MyDrive.m || { ready: true }; MyDrive.m.aiStatus = ''; MyDrive.keyIcon(true); return { shown: MyDrive.keyShown, same: __sd.images['k-mydrive'] === KEYART.keyPng(Object.assign({}, MyDrive.openerSpec('k-mydrive'), { note: '', noteColor: '' })) }; })()"
  Check 'AI RACE is the plain key again (no countdown)' ($ai.shown -eq 'ok' -and $ai.same)
  $sum = Invoke-DeckJs $page "(async () => { const s = await (await fetch('http://localhost:8199/deck/summary')).json(); await Official.keyTick(s); return Official.pick; })()"
  Check 'the pick comes from /deck/summary (mydrive.pick: mode race, raceAt)' ($sum.mode -eq 'race' -and $sum.raceAt -eq $raceAt)
  ClearApis; Start-Sleep -Milliseconds 3000
  Check 'nothing is sent without a press (nothing starts by itself)' (@(Apis | Where-Object { $_ -match 'c=key|mdstart|mddrive|ailevel' }).Count -eq 0) ((Apis) -join ' ')
  ClearApis; $null = Invoke-DeckJs $page "(async () => { Official.openedAt = 0; __sd.pressOpener('official'); await __sd.sleep(800); return 1; })()"
  Check 'an OFFICIAL press opens iRacing''s Official page as before (the official key exe, through irdash) and the deck stays on MAIN' ((Cur) -eq 'main' -and @(Apis | Where-Object { $_ -eq '/api/do?c=key&a=official' }).Count -eq 1) ((Cur) + ' ' + ((Apis) -join ' '))
  ClearApis; $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('mydrive'); await __sd.sleep(800); return 1; })()"
  Check 'an AI RACE press still opens the AI RACE screen and starts nothing' ((Cur) -eq 'RigMyDrive' -and @(Apis | Where-Object { $_ -match 'mdstart|mddrive|c=key' }).Count -eq 0) ((Cur) + ' ' + ((Apis) -join ' '))
  $null = Invoke-DeckJs $page "(async () => { MyDrive.exit(); await __sd.sleep(1500); return 1; })()"

  # ================= 7b. D5: corner names, LAPS, the drives, the key's note after a race =================
  Section '7b. D5: corner names, LAPS, ◀ DRIVE / DRIVE ▶, the REVIEW key after a race'
  $nm = Invoke-DeckJs $page "[rvCorner({ n: 5, label: 'T5', name: 'Left Hook' }), rvCorner({ n: 5, label: 'T5', name: '' }), rvCorner({ n: 9, label: 'T9a' }), rvCorner({ n: 3 }), rvSecs(0.374), rvSecs(-0.12)]"
  Check "a corner with a name is named (review.js cornerName): $($nm[0]); else the number: $($nm[1]), $($nm[2]), $($nm[3]); a loss reads $($nm[4])" ($nm[0] -eq 'LEFT HOOK' -and $nm[1] -eq 'TURN 5' -and $nm[2] -eq 'TURN 9A' -and $nm[3] -eq 'TURN 3' -and $nm[4] -eq '+0.374' -and $nm[5] -eq '+0.120')
  # the library: 12 drives, the 3rd newest an abandoned restart (race, no lap time, 1 lap), the 5th has no lap at all
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); $rows = @()
  for ($i = 0; $i -lt 12; $i++) { $rows += @{ id = "d$i"; track = 'Lime Rock Park'; type = 'Race'; isRace = $true; startMs = $now - 3600000 * ($i + 1); laps = $(if ($i -eq 2) { 1 } elseif ($i -eq 4) { 0 } else { 14 }); best = $(if ($i -eq 2 -or $i -eq 4) { 0 } else { 61.2 }); thumb = $false; state = @{ kind = 'none' } } }
  $libJ = (@{ races = $rows; storage = @{ freeGb = 280 } } | ConvertTo-Json -Depth 6 -Compress)
  $dr = Invoke-DeckJs $page "rvDrives($libJ.races).map(x => x.id)"
  Check "the drives: the last ten, newest first, without the abandoned restart (d2) or the drive with no lap (d4): $($dr -join ' ')" ((@($dr) -join ' ') -eq 'd0 d1 d3 d5 d6 d7 d8 d9 d10 d11')
  Js "__sd.fx['/api/library'] = $libJ; window.__rv = window.__rv8; __sd.fx['/api/review'] = () => window.__rv" 50
  ClearApis; $null = Invoke-DeckJs $page "(async () => { await __sd.sleep(900); Review.lastLoss = null; Review.lossAt = performance.now(); __sd.pressOpener('review'); await __sd.sleep(2200); return 1; })()"
  Check "the REVIEW screen asks for the drive list (/api/library): $((Invoke-DeckJs $page 'Review.drives.length')) drives" ((Cur) -eq 'RigReview' -and (Invoke-DeckJs $page 'Review.drives.length') -eq 10)
  $lp = Reg 5 3; $o = Reg 6 0; $nw = Reg 7 0; $day = Reg 2 0
  Check "LAPS at 5,3 ($($lp.t), $($lp.st)), ◀ DRIVE at 6,0 ($($o.t), live) and DRIVE ▶ at 7,0 ($($nw.t), dead on the newest); the day at 2,0 ($($day.t) $($day.s))" ($lp.t -eq 'LAPS' -and $lp.a -eq 'laps' -and $lp.st -eq 'grey' -and $o.a -eq 'drive' -and $o.g -eq 1 -and $nw.st -eq 'dim' -and -not $nw.a -and $day.t -match '^(TODAY|MON|TUE|WED|THU|FRI|SAT|SUN|\d+ [A-Z]{3})$')
  ClearApis; Press 5 3
  Check 'LAPS sends the page''s LAPS (wb-rv-laps with the drive)' (@(Apis | Where-Object { $_ -match '^/api/do\?c=wb-rv-laps&a=.+' }).Count -eq 1) ((Apis) -join ' ')
  ClearApis; Press 6 0 900
  $a = @(Apis); $rq = @(Invoke-DeckJs $page "__sd.fetchLog.map(f => f.u)" | Where-Object { $_ -like '/api/review?at=*' })
  Check "◀ DRIVE: the next older drive (d1); the page follows (wb-rv-drive) and the screen reads that drive (/api/review?at=)" (@($a | Where-Object { $_ -eq "/api/do?c=wb-rv-drive&a=$($rows[1].startMs)" }).Count -eq 1 -and @($rq | Where-Object { $_ -eq "/api/review?at=$($rows[1].startMs)" }).Count -ge 1 -and (Invoke-DeckJs $page 'Review.drive') -eq 1) (($a + $rq) -join ' ')
  ClearApis; Press 6 0 900
  Check 'again: it skips the abandoned restart (d2) and goes to d3' (@(Apis | Where-Object { $_ -eq "/api/do?c=wb-rv-drive&a=$($rows[3].startMs)" }).Count -eq 1) ((Apis) -join ' ')
  ClearApis; Press 7 0 900
  Check 'DRIVE ▶ goes back to the newer one (d1)' (@(Apis | Where-Object { $_ -eq "/api/do?c=wb-rv-drive&a=$($rows[1].startMs)" }).Count -eq 1) ((Apis) -join ' ')
  $null = Sheet 'd5-drives'
  $wb = [IO.File]::ReadAllText((Join-Path $root 'dash\src\workbench.cs')); $rjs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\review.js'))
  Check 'irdash lets rv-laps and rv-drive through, and the REVIEW page follows both (review.js deck())' ($wb -match '"rv-laps", "rv-drive"' -and $rjs -match 'rv-\(subject\|show\|watch\|laps\|drive\)' -and $rjs -match "w\.cmd === 'rv-drive'" -and $rjs -match "w\.cmd === 'rv-laps'")
  Press 7 3 1500
  # idea C: after a race (3 h) the REVIEW key shows the costliest corner's loss; one press opens REVIEW on it
  $rr = Invoke-DeckJs $page "(() => { const j = JSON.parse(JSON.stringify(window.__rvRace)); j.session.date = Date.now() - 20 * 60000; window.__rvRaceNow = j; return 1; })()"
  $k = Invoke-DeckJs $page "(async () => { window.__rv = window.__rvRaceNow; await Review.keyTick({ showcase: { driving: false } }, true); return { l: Review.lastLoss, shown: Review.keyShown, same: __sd.images['k-review'] === KEYART.keyPng(Object.assign({}, Review.openerSpec('k-review'), { note: '+0.624', noteColor: 'redSoft' })) }; })()"
  Check "20 minutes after a race the REVIEW key reads $($k.shown.Substring(1)) (the costliest corner, TURN 1), in the loss colour" ($k.l.n -eq '1' -and $k.shown -eq 'k+0.624' -and $k.same) ($k | ConvertTo-Json -Compress)
  $null = Save-D4Keys $page @('k-review') @('REVIEW AFTER A RACE') (Join-Path $shots 'deck-review-key-after-race.png')
  ClearApis; $null = Invoke-DeckJs $page "(async () => { await __sd.sleep(900); __sd.pressOpener('review'); await __sd.sleep(2300); return 1; })()"
  Check 'one press opens REVIEW on that corner: the screen''s subject is TURN 1 and the page hears it (wb-rv-subject a=1)' ((Invoke-DeckJs $page 'Review.cur() && Review.cur().n') -eq '1' -and @(Apis | Where-Object { $_ -match 'c=wb-rv-subject&a=1$' }).Count -eq 1) ((Apis) -join ' ')
  Press 7 3 1500
  $k2 = Invoke-DeckJs $page "(async () => { const j = JSON.parse(JSON.stringify(window.__rvRaceNow)); j.session.date = Date.now() - 4 * 3600000; window.__rv = j; await Review.keyTick({ showcase: { driving: false } }, true); const a = Review.keyShown; window.__rv = window.__rv8; await Review.keyTick({ showcase: { driving: false } }, true); const b = Review.keyShown; Review.lossAt = -1e9; window.__rv = window.__rvRaceNow; await Review.keyTick({ showcase: { driving: true } }); return { a, b, c: Review.keyShown }; })()"
  Check "four hours later, or after a practice, the plain REVIEW key ($($k2.a) / $($k2.b)); while driving it asks nothing" ($k2.a -eq 'k' -and $k2.b -eq 'k' -and $k2.c -eq 'k')

  # ================= 8. the offline words on the opener keys =================
  Section '8. the opener keys while irdash is away'
  $gw = Invoke-DeckJs $page "(() => { Health.lastOk = performance.now() - 8000; const a = Health.word(); Health.lastOk = performance.now() - 31000; const b = Health.word(); Health.lastOk = 0; const c = Health.word(); Health.lastOk = performance.now(); return [a, b, c]; })()"
  Check "Health.word: 8 s after the last answer RESTARTING, after 30 s OFFLINE, never answered OFFLINE ($($gw -join ', '))" (($gw -join ',') -eq 'RESTARTING,OFFLINE,OFFLINE')
  $g = Invoke-DeckJs $page "(async () => { Health.grey = false; Health.failed = 0; Health.lastOk = performance.now() - 6000; Health.tick(false); Health.tick(false); const r = { grey: Health.grey, w: Health.greyWord, same: __sd.images['k-review'] === Health.greyPic('REVIEW', 'RESTARTING', Review.openerSpec('k-review')) }; Health.lastOk = performance.now() - 40000; Health.tick(false); r.w2 = Health.greyWord; r.same2 = __sd.images['k-review'] === Health.greyPic('REVIEW', 'OFFLINE', Review.openerSpec('k-review')); return r; })()"
  Check 'two failed summaries: the opener keys grey with RESTARTING (amber), then OFFLINE once 30 s have passed' ($g.grey -eq $true -and $g.w -eq 'RESTARTING' -and $g.same -eq $true -and $g.w2 -eq 'OFFLINE' -and $g.same2 -eq $true) ($g | ConvertTo-Json -Compress)
  $null = Save-D4Keys $page @('k-review', 'k-mydrive', 'k-rig') @('REVIEW AWAY', 'AI RACE AWAY', 'RIG AWAY') (Join-Path $shots 'deck-review-keys-offline.png')
  $o = Invoke-DeckJs $page "(() => { Health.lastOk = performance.now() - 5000; const a = offWords(); Health.lastOk = performance.now() - 40000; const b = offWords(); Health.lastOk = performance.now(); return [a, b]; })()"
  Check 'the RACES and AC screens say PADDOCK RESTARTING, then PADDOCK OFFLINE with PRESS HOME' ($o[0].text -eq 'PADDOCK RESTARTING' -and $o[0].sub -eq '' -and $o[1].text -eq 'PADDOCK OFFLINE' -and $o[1].sub -eq 'PRESS HOME')
  $e = @(Invoke-DeckJs $page 'window.__errs')
  Check 'no page errors' ($e.Count -eq 0) ($e -join ' | ')
}
finally { Stop-DeckBrowser $b }

"`n$script:pass ok, $script:fail FAIL"
exit $(if ($script:fail) { 1 } else { 0 })
