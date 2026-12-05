# RACES screen test (2026-11-06): the deck add-on's RACES screen (deck-intro\plugin.html, class Races) in headless Chrome with a pretend
# Stream Deck app and a pretend irdash (tests\deck-harness.ps1). OFFLINE: nothing reaches the running irdash, a video or Stream Deck.
#   1. the RACES key opens RigRaces: the races newest first, one key each (twelve a page), SHARE LAST RACE first right after a race, free disk space, EXIT
#   2. a race opens on a press: track, when, length, best lap; SHARE / WATCH / KEEP send their command
#   3. DELETE leaves at once and offers UNDO (W43-A1: it no longer asks twice)
#   4. more than 12 races: pages (OLDER / NEWER); no races: one plain message
# W43-A1 (2026-12-05) brought this suite to the screen as it is now (plugin.html class Races): the list is irdash's /api/library (the fixture
# served the old /api/rec/races, so every check saw PADDOCK RESTARTING); one key per race, twelve a page (D4 I9); DELETE then UNDO (the
# PRESS AGAIN / calm-down checks are retired: the delete is undoable, nothing asks twice); KEEP FOR GOOD / KEPT; no size key any more (retired).
# Pictures: tests\shots\deck-races*.png
#   powershell -ExecutionPolicy Bypass -File tests\races-screen-test.ps1
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'tests\deck-harness.ps1')
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$shots = Join-Path $root 'tests\shots'; New-Item -ItemType Directory -Force $shots | Out-Null
$pass = 0; $fail = 0
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
'RACES screen test'

$now = [DateTimeOffset]::Now.ToUnixTimeMilliseconds()
function Race($id, $track, $type, $agoMin, $min, $laps, $best, $mb, $kept) { @{ id = $id; track = $track; config = ''; car = 'Porsche 718 Cayman GT4'; type = $type; isRace = ($type -eq 'Race'); startMs = $now - $agoMin * 60000; sec = $min * 60; laps = $laps; best = $best; mb = $mb; kept = $kept; thumb = $false; finish = 8; state = @{ kind = 'none' }; talk = @{ kind = 'none'; yt = @{ kind = 'none' } } } }
$three = @((Race 'r-today' 'Road Atlanta' 'Race' 30 20 12 87.102 1175 $true), (Race 'r-quali' 'Road Atlanta' 'Qualify' 60 10 5 87.5 500 $false), (Race 'r-old' 'Road America' 'Race' 21000 19 8 132.4 1106 $false))
$fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/doctor' = @{}; '/showcase' = @{ seq = 0; play = $false; driving = $false }
  '/mydrive' = @{}; '/sound' = @{ ready = $false }; '/deck/state' = @{}; '/debrief/state' = @{ open = $false }; '/ac' = @{ connected = $false }
  '/api/library' = @{ storage = @{ usedGb = 100; freeGb = 298; trashGb = 0; moreRaces = 30; lowSpace = $false }; races = $three } }   # the screen reads /api/library (Races.poll)
$html = Join-Path $env:TEMP 'races-screen-test-harness.html'
$url = Build-DeckHarness (Join-Path $root 'deck-intro\plugin.html') $html
$h = [IO.File]::ReadAllText($html)
$h2 = $h.Replace("['k-mydrive', 'com.peter.rigintro.mydrive', 7, 1]];", "['k-mydrive', 'com.peter.rigintro.mydrive', 7, 1], ['k-races', 'com.peter.rigintro.races', 3, 3]];").Replace("RigMyDrive: 'mydrive',", "RigMyDrive: 'mydrive', RigRaces: 'races',").Replace("return realFetch(url, opt);", "return Promise.resolve(new Response('{}', { headers: { 'Content-Type': 'application/json' } }));")
Check 'the pretend Stream Deck app got the RACES key and the RigRaces profile, and cannot reach the real irdash' ($h2.Contains("'com.peter.rigintro.races'") -and $h2.Contains('RigRaces') -and -not $h2.Contains('return realFetch(url, opt);'))
[IO.File]::WriteAllText($html, $h2, (New-Object Text.UTF8Encoding($false)))

$b = Start-DeckBrowser 9373
try {
  $page = New-DeckPage $b $url -Hidden
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  Start-Sleep -Seconds 3
  $null = Invoke-DeckJs $page "(() => { window.__apis = []; __sd.onApi = p => window.__apis.push(p); return 1; })()"
  function Apis { @(Invoke-DeckJs $page 'window.__apis') }
  function ClearApis { $null = Invoke-DeckJs $page 'window.__apis.length = 0' }
  function Press($c, $r, $wait = 400) { $null = Invoke-DeckJs $page "(async () => { __sd.pressTile($c, $r); await __sd.sleep($wait); return 1; })()" }
  # change the pretend library and make the screen read it at once (Races.poll waits 5 s between lists unless forced)
  function Fx($js, $wait = 400) { $null = Invoke-DeckJs $page "(async () => { const m = __sd.fx['/api/library']; $js; Races.force = true; await Races.poll(); await __sd.sleep($wait); return 1; })()" }
  function Sheet($name) { $null = Invoke-DeckJs $page "(() => { const s=Races; if(s.live) for(const pos of Object.keys(s.tiles)) if(s.looks[pos]) __sd.images[s.tiles[pos]]=s.encode(pos); return 1; })()"; Start-Sleep -Milliseconds 1000; return Save-DeckSheet $page (Join-Path $shots "$name.png") }
  function Reg($c, $r) { Invoke-DeckJs $page "(() => { const r = Races.regions.find(x => $c >= x.c && $c < x.c + x.w && $r >= x.r && $r < x.r + x.h); return r ? { t: String(r.text), s: String(r.sub || ''), st: r.style, a: r.act, g: r.arg, w: r.w, e: String(r.extra || '') } : null; })()" }
  function Sent($re) { @(Apis | Where-Object { $_ -match 'api/do' -and $_ -match $re }).Count }
  function Cur { Invoke-DeckJs $page '__sd.cur' }

  Assert-RigFree -Where '1. list'
  '1. the list'
  $null = Invoke-DeckJs $page "__sd.measureOpen('races')"
  Start-Sleep -Milliseconds 1500
  Check 'RACES opens the RigRaces profile and all 32 keys get a picture' ((Cur) -eq 'RigRaces' -and (Sheet 'deck-races') -eq 32)
  # the race that ended 10 minutes ago and is not on YouTube is right after a race: SHARE LAST RACE is the first key (Races.lastRace), the cards follow
  $r = Reg 0 0; Check 'right after a race the first key is SHARE LAST RACE (gold primary, shareone-style raceshare of that race)' ($r.t -eq 'SHARE' -and $r.s -eq 'LAST RACE' -and $r.a -eq 'sharelast' -and $r.g -eq 'r-today' -and $r.st -eq 'primary') ($r | ConvertTo-Json -Compress)
  $r = Reg 1 0; Check 'newest first: ROAD ATLANTA, TODAY, one key, gold corner because it is kept (extra K), the key opens it' ($r.t -eq 'Road Atlanta' -and $r.s -eq 'TODAY' -and $r.st -eq 'card' -and $r.a -eq 'pick' -and $r.g -eq 'r-today' -and $r.e -cmatch 'K') ($r | ConvertTo-Json -Compress)
  $r = Reg 2 0; Check 'races only: the qualifying is not in the list, the older race is next' ($r.g -eq 'r-old') ($r | ConvertTo-Json -Compress)
  $r = Reg 2 0; Check 'an older one shows its date' ($r.t -eq 'Road America' -and $r.s -match '^[A-Z]{3} \d{1,2}$') ($r | ConvertTo-Json -Compress)
  Check 'ALL SESSIONS, free disk space and EXIT; SELECT bottom left; no page keys for three races' ((Reg 6 1).t -eq 'ALL SESSIONS' -and (Reg 7 1).t -eq '298 GB' -and (Reg 7 3).a -eq 'exit' -and (Reg 0 3).a -eq 'select' -and -not (Reg 6 0) -and -not (Reg 7 0))
  Press 6 1 500
  $r = Reg 2 0; Check 'ALL SESSIONS shows the qualifying too, marked QUALI (the card top), and the key turns into RACES ONLY' ($r.g -eq 'r-quali' -and $r.e -cmatch 'QUALI' -and (Reg 6 1).t -eq 'RACES ONLY') ($r | ConvertTo-Json -Compress)
  $null = Sheet 'deck-races-all'
  Press 6 1 500
  Check 'every key is ONE key (text over two keys is cut by the bezels)' ((Invoke-DeckJs $page "Races.regions.every(x => (x.w === 1 && x.h === 1) || !x.act)") -eq $true)

  Assert-RigFree -Where '2. one race'
  ''; '2. one race'
  ClearApis; Press 1 0 500
  Check 'pressing a race opens it and sends nothing' ((Reg 0 0).a -eq $null -and (Reg 0 0).t -eq 'ROAD ATL' -and (Sent '.') -eq 0)
  Check 'its facts: TODAY, 20 MIN / 12 LAPS, best lap 1:27.102 (the size key is gone, retired)' ((Reg 5 0).t -match '^TODAY' -and (Reg 6 0).t -eq '20 MIN' -and (Reg 6 0).s -eq '12 LAPS' -and (Reg 7 0).t -eq '1:27.102' -and (Reg 7 0).s -eq 'BEST LAP')
  Check 'SHARE TO YOUTUBE first, DELETE (CAN UNDO) next, WATCH third - plain words' ((Reg 0 2).t -eq 'SHARE' -and (Reg 0 2).s -eq 'TO YOUTUBE' -and (Reg 1 2).t -eq 'DELETE' -and (Reg 1 2).s -eq 'CAN UNDO' -and (Reg 2 2).t -eq 'WATCH')
  Check 'a race that is kept shows KEPT FOR GOOD, not a KEEP key' ((Reg 3 2).t -eq 'KEPT' -and (Reg 3 2).a -eq $null)
  $null = Sheet 'deck-races-one'
  ClearApis; Press 2 2 700; Check 'WATCH -> racewatch with its id, and the screen says where' ((Sent 'c=racewatch&a=r-today') -eq 1 -and (Reg 0 3).t -match 'MIDDLE SCREEN')
  Start-Sleep -Milliseconds 800
  ClearApis; Press 0 2 700; Check 'SHARE -> raceshare with its id (the library shares it itself), and the screen says so' ((Sent 'c=raceshare&a=r-today') -eq 1 -and (Reg 0 3).t -eq 'SHARING STARTED')

  Assert-RigFree -Where '3. delete'
  ''; '3. DELETE leaves at once and can be undone'
  Start-Sleep -Milliseconds 800
  $null = Invoke-DeckJs $page "(() => { __sd.apiReply = p => /racetrash/.test(p) ? JSON.stringify({ ok: true, count: 1, batch: 'b1' }) : /raceundo/.test(p) ? JSON.stringify({ ok: true, say: 'RESTORED' }) : 'ok'; return 1; })()"
  ClearApis; Press 1 2 700
  Check 'DELETE -> racetrash with its id at once (no second press), back to the list, the race gone from it' ((Sent 'c=racetrash&a=r-today') -eq 1 -and (Reg 0 0).a -ne $null -and (Reg 1 0).g -ne 'r-today')
  Check 'and the list offers DELETED 1 UNDO for a few seconds' ((Reg 4 2).t -eq 'DELETED 1 · UNDO' -and (Reg 4 2).a -eq 'undo')
  $null = Sheet 'deck-races-deleted-undo'
  ClearApis; Press 4 2 700
  Check 'UNDO -> raceundo with the batch, and the race is back' ((Sent 'c=raceundo&a=b1') -eq 1 -and (Reg 1 0).g -eq 'r-today')
  Start-Sleep -Milliseconds 800
  Press 2 0 500; Start-Sleep -Milliseconds 800
  ClearApis; Press 3 2 700; Check 'KEEP on a race not kept -> recsave with its id' ((Sent 'c=recsave&a=r-old') -eq 1)
  Press 6 3 500; Check 'BACK (6,3) returns to the list' ((Reg 0 0).a -eq 'sharelast' -and (Reg 1 0).a -eq 'pick')

  Assert-RigFree -Where '4. pages'
  ''; '4. pages and empty'
  Fx "m.races = Array.from({length: 30}, (_, i) => ({ id: 'p' + i, track: 'Track ' + i, car: 'Car', type: 'Race', startMs: Date.now() - i * 86400000, min: 20, laps: 10, best: 90, mb: 1000, saved: false, exported: false }))"
  Check '30 races: 12 on the first page (two rows of six), OLDER at 7,0 and no NEWER' ((Reg 0 0).g -eq 'p0' -and (Reg 5 1).g -eq 'p11' -and (Reg 7 0).a -eq 'page' -and (Reg 7 0).t -eq 'OLDER' -and -not (Reg 6 0))
  Press 7 0 500
  Check 'OLDER shows the next 12 and a NEWER key' ((Reg 0 0).g -eq 'p12' -and (Reg 5 1).g -eq 'p23' -and (Reg 6 0).a -eq 'page' -and (Reg 6 0).t -eq 'NEWER' -and (Reg 7 0).t -eq 'OLDER')
  Press 7 0 500
  Check 'the last page has the last 6 and no OLDER' ((Reg 0 0).g -eq 'p24' -and (Reg 5 0).g -eq 'p29' -and -not (Reg 0 1) -and (Reg 6 0).t -eq 'NEWER' -and -not (Reg 7 0))
  $null = Sheet 'deck-races-page2'
  Press 6 0 400
  Fx 'm.races = []'
  Check 'no races: one plain message, EXIT still there' ((Reg 0 0).t -eq 'NO RACES YET' -and (Reg 7 3).a -eq 'exit')
  Press 7 3 700
  Check 'EXIT returns to your own keys' ((Cur) -eq 'main')
}
finally { Stop-DeckBrowser $b }
''; '5. a race missing from Videos\Paddock is marked, never deleted (W0-2; dash\src\recorder.cs SyncExports, run for real in tests\recorder-safety-test.ps1)'
$rec = [IO.File]::ReadAllText((Join-Path $root 'dash\src\recorder.cs'))
$i5 = $rec.IndexOf('static void SyncExports()'); $sync = if ($i5 -ge 0) { $rec.Substring($i5, $rec.IndexOf('static RecSess FindDone', $i5) - $i5) } else { '' }
Check 'only races that were seen in Videos\Paddock before count (vault\exported.txt)' ($sync -match 'if \(there\) \{ seen\.Add\(s\.Id\); continue; \}' -and $sync -match 'if \(seen\.Contains\(s\.Id\)\) missing\.Add\(s\.Id\);')
Check 'a renamed, moved or briefly missing export never deletes the race (2026-11-13: it used to)' ($sync -notmatch 'Delete\(' -and $rec -notmatch 'LinkCount')
Check 'the check runs when the list is read and in the recorder''s housekeeping, at most every 15 s' ($sync -match 'now - lastExportSync < 15000' -and $rec -match 'try \{ SyncExports\(\); \} catch \(Exception ex\)' -and $rec -match 'RetainSessions\(\); \} catch \{ \} try \{ SyncExports\(\); \} catch \{ \}')
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
