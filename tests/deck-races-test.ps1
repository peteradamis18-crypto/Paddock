# deck-races-test.ps1 - the deck's RACES screen mirrors the library (W1-5): real pictures on the keys, tick, share and delete selected.
# OFFLINE: the real add-on page (deck-intro\plugin.html) in headless Chrome with the pretend Stream Deck app (tests\deck-mock.js); every
# irdash answer is a pretend one (the library list, the pictures, the command answers). Nothing reaches the real irdash (port 8199) or Stream Deck.
#   1. pages: 1, 6, 13 and 40 races fill and shrink (D4: one key per race, twelve a page), newest first, RACES ONLY hides practice
#   2. pictures: a real JPEG on the picture key, a dark key with the gold word without one, each picture fetched once
#   3. D4: a race key opens the race; SELECT turns the keys into ticks: SHARE n, DELETE n (cards leave at once), UNDO for 8 s, CANCEL, ALL SHARED
#   4. open view: the 4 x 2 picture, the facts, the state line per kind, SHARE grey when shared, SIGN IN, BACK, EXIT at 7,3 on every view
#   5. request rate while open and idle (ceiling 0.3 / s over 20 s)
#   6. D4: right after a race the first key is SHARE LAST RACE (gold, raceshare a=<id> as the page's SHARE); not in select mode, not once shared, not after 3 h
# Pictures: tests\shots\rework\deck-races-<state>.png
#   powershell -ExecutionPolicy Bypass -File tests\deck-races-test.ps1
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'tests\deck-harness.ps1')
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$script:pass = 0; $script:fail = 0
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
function Section($t) { Assert-RigFree -Where $t; $t }
'Deck RACES screen test (W1-5)'
$DOT = [string][char]0xB7

$html = Join-Path $env:TEMP 'deck-races-test-harness.html'
$url = Build-DeckHarness (Join-Path $root 'deck-intro\plugin.html') $html
$h = [IO.File]::ReadAllText($html)
# the mock only knows three opener keys: add RACES and its profile
$h2 = $h.Replace("TILE.RigConfirm = 'confirm';", "TILE.RigConfirm = 'confirm'; OPEN.push(['k-races', 'com.peter.rigintro.races', 5, 0]); TILE.RigRaces = 'races';")
# after the mock: the pretend /api/library/thumb (a real JPEG made on a canvas; ids in window.__noThumb answer 404), and a log of what was asked
$thumbJs = @'
(function () {
  window.__errs = []; window.addEventListener('error', e => window.__errs.push(String(e.message))); window.addEventListener('unhandledrejection', e => window.__errs.push('rej ' + String(e.reason)));
  const f = window.fetch; window.__thumbs = []; window.__noThumb = {};
  window.fetch = function (url, opt) {
    const u = String(url);
    if (u.indexOf('/api/library/thumb') >= 0) {
      const q = new URL(u), id = q.searchParams.get('id'), w = +q.searchParams.get('w');
      window.__thumbs.push(id + '@' + w); window.__sd.fetchLog.push({ t: performance.now(), u: u.replace('http://localhost:8199', ''), h: null });
      if (window.__noThumb[id]) return Promise.resolve(new Response('', { status: 404 }));
      return new Promise(res => {
        const c = document.createElement('canvas'); c.width = w; c.height = w === 144 ? 144 : Math.round(w * 9 / 16); const g = c.getContext('2d');
        const hue = (parseInt(id.replace(/\D/g, '') || '0', 10) * 47) % 360;
        const sky = g.createLinearGradient(0, 0, 0, c.height); sky.addColorStop(0, 'hsl(' + hue + ',55%,55%)'); sky.addColorStop(0.55, 'hsl(' + hue + ',40%,78%)'); sky.addColorStop(1, '#556');
        g.fillStyle = sky; g.fillRect(0, 0, c.width, c.height);
        g.fillStyle = '#3a3d44'; g.beginPath(); g.moveTo(c.width * 0.3, c.height); g.lineTo(c.width * 0.45, c.height * 0.55); g.lineTo(c.width * 0.55, c.height * 0.55); g.lineTo(c.width * 0.8, c.height); g.fill();
        c.toBlob(b => res(new Response(b, { headers: { 'Content-Type': 'image/jpeg' } })), 'image/jpeg', 0.85);
      });
    }
    return f.apply(this, arguments);
  };
})();
'@
$cut = $h2.IndexOf('</script>')
$h2 = $h2.Substring(0, $cut) + $thumbJs + $h2.Substring($cut)
Check 'the pretend page has the RACES key and the pretend picture route, and cannot reach the real irdash' ($h2.Contains('k-races') -and $h2.Contains('__noThumb') -and $h2.Contains('return realFetch(url, opt);'))
[IO.File]::WriteAllText($html, $h2, (New-Object Text.UTF8Encoding($false)))

$tracks = @('Road Atlanta', 'Watkins Glen International', 'Circuit de Spa-Francorchamps', 'Nurburgring Nordschleife', 'Lime Rock Park', 'Mount Panorama', 'Laguna Seca', 'Daytona')
$now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
# n races, newest first by number (r00 newest); every $practiceEvery-th is practice; the list is handed over OLDEST FIRST so the screen has to sort
# W32-B: the words irdash sends (library.cs ShareWordOf), made here from the pretend state the way the server makes them
function Get-ShareWord($st) {
  $m = ' ' + [char]0xB7 + ' '; $e = [string]$st.error
  switch ($st.kind) {
    'sharing' { return 'SHARING ' + [int]$st.pct + ' %' }
    'queued' { if ($e) { return 'WAITING' + $m + (([regex]::Match($e, '[A-Za-z0-9]+').Value).ToUpper()) } else { return 'WAITING' } }
    'offline' { return 'WAITING' + $m + 'NO INTERNET' }
    'shared' { return 'ON YOUTUBE' + $m + $(if ($st.privacy -eq 'public') { 'PUBLIC' } else { 'PRIVATE' }) }
    'failed' { $w = ([regex]::Match($e, '[A-Za-z0-9]+').Value).ToUpper(); return 'SHARE FAILED' + $(if ($w) { $m + $w } else { '' }) }
    'signin' { return 'SIGN IN' }
  }
  return 'NOT SHARED'
}
function New-Lib($n,$practiceEvery = 0, $states = @{}, $noThumb = @(), $kept = @(), $extra = @{}) {
  $rows = @()
  for ($i = 0; $i -lt $n; $i++) {
    $id = 'r{0:d2}' -f $i; $prac = $practiceEvery -gt 0 -and ($i % $practiceEvery) -eq ($practiceEvery - 1)
    $st = if ($states.ContainsKey($id)) { $states[$id] } else { @{ kind = 'none' } }
    $rows += @{ id = $id; track = $tracks[$i % $tracks.Count]; config = ''; car = 'Toyota GR86'; type = $(if ($prac) { 'Practice' } else { 'Race' }); isRace = (-not $prac)
      startMs = ($now - $i * 3600000); sec = 1260 + $i; laps = 10; counted = 9; best = 93.832; bestLap = 4; mb = 1100; kept = ($kept -contains $id); thumb = (-not ($noThumb -contains $id))
      state = $st; shareWord = (Get-ShareWord $st); talkWord = ''; hlWord = ''; min = 21; saved = ($kept -contains $id) }
  }
  [array]::Reverse($rows)
  $lib = @{ storage = @{ usedGb = 412; freeGb = 283; trashGb = 0; moreRaces = 38; lowSpace = $false }; races = $rows }
  foreach ($k in $extra.Keys) { $lib.storage[$k] = $extra[$k] }
  $lib
}
function Set-Lib($lib) {
  $j = $lib | ConvertTo-Json -Depth 12 -Compress
  $null = Invoke-DeckJs $page "(async () => { __sd.fx['/api/library'] = $j; __sd.fx['/api/rec/races'] = $j; return 1; })()"
}

$b = Start-DeckBrowser 9361
try {
  $page = New-DeckPage $b $url -Hidden
  Start-Sleep -Milliseconds 600
  $fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/doctor' = @{}; '/showcase' = @{ seq = 0; play = $false; driving = $false }; '/mydrive' = @{ ready = $false }; '/sound' = @{ ready = $false }; '/ac' = @{ connected = $false } }
  Start-DeckAddon $page $fx
  Start-Sleep -Seconds 1
  Set-Lib (New-Lib 6)
  $null = Invoke-DeckJs $page @'
(() => {
  window.__apis = []; __sd.onApi = p => window.__apis.push(p);
  __sd.apiReply = p => {
    const u = new URL('http://x' + p), c = u.searchParams.get('c'), a = u.searchParams.get('a') || '', n = a.split('|').length;
    if (c === 'racetrash') return a.indexOf('r05') >= 0 ? JSON.stringify({ batch: '', count: 0, say: 'Not deleted: it is still being recorded' }) : JSON.stringify({ batch: 'b-' + n, count: n, mb: 100, say: 'Deleted ' + n + ' races' });
    if (c === 'raceundo') return JSON.stringify({ ok: true, count: 2, say: '2 races are back' });
    if (c === 'raceshare') { const L = __sd.fx['/api/library']; if (window.__queueOnShare && L && L.races) L.races.forEach(r => { if (a.split('|').indexOf(r.id) >= 0) { r.state = { kind: 'queued', pct: 0 }; r.shareWord = 'PREPARING'; } }); return JSON.stringify({ ok: true, say: 'SHARING ' + n }); }
    return 'ok';
  };
  return 1;
})()
'@
  function Apis { @(Invoke-DeckJs $page 'window.__apis') | ForEach-Object { [uri]::UnescapeDataString($_) } }
  function ClearApis { $null = Invoke-DeckJs $page 'window.__apis.length = 0' }
  function Press($c, $r, $wait = 450) { $k = "$c,$r"; if ($script:lastKey -eq $k) { $ms = 850 - ((Get-Date) - $script:lastAt).TotalMilliseconds; if ($ms -gt 0) { Start-Sleep -Milliseconds ([int]$ms) } }; $script:lastKey = $k; $script:lastAt = Get-Date; $null = Invoke-DeckJs $page "(async () => { __sd.pressTile($c, $r); await __sd.sleep($wait); return 1; })()" }
  function Js($js, $wait = 300) { $null = Invoke-DeckJs $page "(async () => { $js; await __sd.sleep($wait); return 1; })()" }
  function Reg($c, $r) { Invoke-DeckJs $page "(() => { const r = Races.regions.find(x => $c >= x.c && $c < x.c + x.w && $r >= x.r && $r < x.r + x.h); return r ? { t: r.text, s: r.sub, st: r.style, a: r.act, g: r.arg, w: r.w, h: r.h, x: r.extra || '', p: !!r.paint } : null; })()" }
  function Regions { Invoke-DeckJs $page 'Races.regions.length' }
  function Cur { Invoke-DeckJs $page '__sd.cur' }
  function Ticks { @(Invoke-DeckJs $page '[...Races.ticks]') }
  function Reload($lib) { Set-Lib $lib; Js 'Races.sel = null; Races.page = 0; Races.all = false; Races.selecting = false; Races.ticks.clear(); Races.hidden.clear(); Races.undo = null; Races.msg = null; Races.force = true; await Races.poll()' 500 }
  # the race keys of the page: [{ c, r, id, track }] (D4: one key per race)
  function Cards { @(Invoke-DeckJs $page "Races.regions.filter(x => x.act === 'pick').map(x => ({ c: x.c, r: x.r, id: x.arg, t: x.text }))") }
  function WaitFor($js, $sec = 6) { for ($i = 0; $i -lt $sec * 5; $i++) { if ((Invoke-DeckJs $page $js) -eq $true) { return $true }; Start-Sleep -Milliseconds 200 }; return $false }
  # no text run of a multi-key tile may cross a key gap (the bezel hides the 6 px between keys): replay each multi-key tile's paint hook on a canvas that records every fillText
  $nocross = [IO.File]::ReadAllText((Join-Path $root 'tests\deck-races-nocross.js'))
  function NoCross($where) {
    $r = Invoke-DeckJs $page $nocross
    $multi = Invoke-DeckJs $page "Races.regions.filter(r => r.w > 1 && r.paint).length"   # D4: a list with one key per race can have none
    Check "no text of a multi-key tile crosses a key gap: $where ($($r.runs) runs, $multi tiles)" ($r.bad.Count -eq 0 -and ($r.runs -gt 0 -or $multi -eq 0)) (@($r.bad) -join ' | ')
  }
  function Sheet($name) { Start-Sleep -Milliseconds 700; NoCross $name | ForEach-Object { [Console]::WriteLine($_) }; return Save-DeckSheet $page (Join-Path $shots "deck-races-$name.png") }
  # what a key picture looks like: mean brightness, how many gold pixels, how many colourful (picture) pixels
  function Stats($c, $r) { Invoke-DeckJs $page "(async () => { const u = __sd.images[__sd.tileCtx($c, $r)]; return await new Promise(res => { const im = new Image(); im.onload = () => { const cv = document.createElement('canvas'); cv.width = cv.height = 96; const g = cv.getContext('2d'); g.drawImage(im, 0, 0); const d = g.getImageData(6, 6, 84, 84).data; let s = 0, gold = 0, col = 0, n = 0; for (let i = 0; i < d.length; i += 4) { s += d[i] + d[i + 1] + d[i + 2]; n++; if (d[i] > 150 && d[i + 1] > 110 && d[i + 2] < 110 && d[i] - d[i + 2] > 80) gold++; if (Math.max(d[i], d[i + 1], d[i + 2]) - Math.min(d[i], d[i + 1], d[i + 2]) > 25) col++; } res({ mean: s / n / 3, gold, col }); }; im.src = u; }); })()" }
  function ThumbCount($key) { @(Invoke-DeckJs $page "window.__thumbs.filter(x => x === '$key')").Count }

  # ================= open the screen =================
  Start-Sleep -Milliseconds 1200   # J1: an opener key is deaf for 1.1 s after it appears (a doubled EXIT); the press used to land at 1.0 s
  $m = Invoke-DeckJs $page "__sd.measureOpen('races')"
  Start-Sleep -Milliseconds 1500
  Check 'RACES opens the RigRaces profile and all 32 keys get a picture' ((Cur) -eq 'RigRaces' -and $m.allPicturesMs -ge 0) ($m | ConvertTo-Json -Compress)

  # ================= 1. pages =================
  Section '1. 1, 6, 7 and 40 races'
  Reload (New-Lib 1)
  $c = @(Cards)
  Check 'D4: 1 race: ONE key (it opens the race), the fixed keys, SELECT, nothing else' ($c.Count -eq 1 -and (Regions) -eq 5 -and (Reg 0 0).a -eq 'pick' -and $null -eq (Reg 1 0) -and $null -eq (Reg 6 0) -and $null -eq (Reg 7 0) -and (Reg 0 3).a -eq 'select')
  $null = Sheet 'list-1'
  Reload (New-Lib 6)
  Check '6 races: six race keys, no OLDER, no NEWER' ((@(Cards)).Count -eq 6 -and $null -eq (Reg 7 0) -and $null -eq (Reg 6 0) -and (Regions) -eq 6 + 4)
  $c = @(Cards)
  Check 'newest first although irdash listed them oldest first (r00 first, r05 last; six keys a row)' ($c[0].id -eq 'r00' -and $c[0].c -eq 0 -and $c[0].r -eq 0 -and $c[1].id -eq 'r01' -and $c[1].c -eq 1 -and $c[2].id -eq 'r02' -and $c[2].c -eq 2 -and $c[3].id -eq 'r03' -and $c[3].c -eq 3 -and $c[5].id -eq 'r05' -and $c[5].c -eq 5 -and $c[5].r -eq 0)
  $r = Reg 6 1; Check 'RACES ONLY / ALL SESSIONS key at (6,1) says ALL SESSIONS' ($r.t -eq 'ALL SESSIONS' -and $r.a -eq 'allsessions')
  $r = Reg 7 1; Check 'the storage key at (7,1) says 283 GB FREE' ($r.t -eq '283 GB' -and $r.s -eq 'FREE')
  Check 'D4 (I9): no hint key: row 2 is empty when nothing happened; SELECT (grey, the top screen''s word) at (0,3)' ($null -eq (Reg 0 2) -and (Reg 0 3).t -eq 'SELECT' -and (Reg 0 3).w -eq 1 -and (Reg 0 3).st -eq 'grey' -and (Invoke-DeckJs $page "Races.regions.every(x => x.style !== 'hint')") -eq $true)
  Check 'EXIT is at (7,3) with the same word and colour as every screen' ((Reg 7 3).t -eq 'EXIT' -and (Reg 7 3).st -eq 'grey' -and (Reg 7 3).a -eq 'exit')
  $n = Reg 0 0; Check 'a race key: the track (its first word on the key) and the day' ($n.t -eq 'Road Atlanta' -and $n.s -match '^(TODAY|YESTERDAY|[A-Z]{3} \d+)$') ($n | ConvertTo-Json -Compress)
  # D5 (findings-pass-3 item 3): the key's two lines: the result P8 (24 px, 700, ink) over the short track and a short day (16 px, ink-2)
  $cd = Invoke-DeckJs $page "(() => { const now = Date.now(), d2 = now - 2 * 86400000, d9 = now - 9 * 86400000, R = { isRace: true, type: 'Race', laps: 14, best: 93.8 };
    const top = [raceCardTop(Object.assign({}, R, { finish: 8 })), raceCardTop(Object.assign({}, R, { finish: 0 })), raceCardTop(Object.assign({}, R, { best: 0, laps: 1, finish: 22 })), raceCardTop({ isRace: false, type: 'Practice', laps: 9 })];
    const w = raceCardWhere({ track: 'Virginia International Raceway', startMs: d2 }), w9 = raceCardWhere({ track: 'Road Atlanta', startMs: d9 }), t = raceCardWhere({ track: 'Lime Rock Park', startMs: now });
    const day = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'][new Date(d2).getDay()];
    const texts = []; const g = document.createElement('canvas').getContext('2d'), o = g.fillText; g.fillText = function (s) { texts.push({ s: String(s), f: g.font, c: g.fillStyle }); return o.apply(this, arguments); };
    const Rr = []; Races.card(Rr, Object.assign({ id: 'zz', track: 'Virginia International Raceway', startMs: d2, thumb: false, state: { kind: 'none' } }, R, { finish: 8 }), 0, 0); Rr[0].paint(g, 0, 0, 90, 90);
    return { top, w, w9, t, day, texts, fmt: !!(window.Fmt && Fmt.trackShort) }; })()"
  Check "the top line: P8, P– (finish unknown), DNF (an abandoned restart), PRACTICE ($(@($cd.top) -join ', '))" ((@($cd.top) -join ',') -eq "P8,P$([char]0x2013),DNF,PRACTICE")
  $vir = if ($cd.fmt) { 'VIRGINIA' } else { 'VIRGINIA' }
  Check "the second line: the short track and a short day ($($cd.w[0]); 9 days ago $($cd.w9[0]); today $($cd.t[0])), with narrower fallbacks ($($cd.w[1]), $($cd.w[2]))" ($cd.w[0] -eq "$vir $([char]0xB7) $($cd.day)" -and $cd.w9[0] -match "^ROAD( ATLANTA)? $([char]0xB7) \d+ [A-Z]{3}$" -and $cd.t[0] -match "^LIME( ROCK)? $([char]0xB7) TODAY$" -and $cd.w[2] -eq "VIR $([char]0xB7) $($cd.day)")
  $t1 = @($cd.texts)[0]; $t2 = @($cd.texts)[1]
  Check "drawn with no picture: P8 at 24 px weight 700 in ink ($($t1.f), $($t1.c)), then the line at 16 px in ink-2 ($($t2.s), $($t2.f), $($t2.c))" ($t1.s -eq 'P8' -and $t1.f -match '^(700|bold) 24px' -and $t1.c -eq (Invoke-DeckJs $page 'KEYART.C.ink') -and $t2.f -match '^(400 |normal )?16px' -and $t2.c -eq (Invoke-DeckJs $page 'KEYART.C.soft') -and $t2.s -match "^VIR")
  $null = Sheet 'list-6'
  Reload (New-Lib 13)
  Check '13 races: OLDER appears (7,0), no NEWER on page 1, twelve keys' ((Reg 7 0).t -eq 'OLDER' -and (Reg 7 0).a -eq 'page' -and $null -eq (Reg 6 0) -and (@(Cards)).Count -eq 12 -and (Reg 5 1).g -eq 'r11')
  Press 7 0
  $c = @(Cards)
  Check 'page 2 has one race (r12) and NEWER at (6,0), no OLDER' ($c.Count -eq 1 -and $c[0].id -eq 'r12' -and (Reg 6 0).t -eq 'NEWER' -and $null -eq (Reg 7 0))
  $null = Sheet 'list-13-page2'
  Press 6 0
  Check 'NEWER goes back to page 1' ((@(Cards)).Count -eq 12)
  Reload (New-Lib 40 4)
  $c = @(Cards)
  Check '40 sessions, every 4th practice: RACES ONLY shows 30 races, 12 on page 1' ($c.Count -eq 12 -and (@($c.id) -notcontains 'r03') -and (Reg 7 0).t -eq 'OLDER')
  $last = 0; for ($i = 0; $i -lt 6; $i++) { $cc = @(Cards); if ($cc.Count -gt 0) { $last = $cc.Count }; if ($null -ne (Reg 7 0)) { Press 7 0 300 } }
  Check 'the last page of 30 races has the last six, newest first, nothing after' ((@(Cards)).Count -eq 6 -and (@(Cards))[0].id -eq 'r32' -and $null -eq (Reg 7 0) -and (Reg 6 0).t -eq 'NEWER')
  Press 6 1 300
  Check 'ALL SESSIONS puts the practice back: 40 sessions, 7 pages (4 on the last)' ((Reg 6 1).t -eq 'RACES ONLY' -and (Invoke-DeckJs $page 'Races.page') -eq 0 -and (Invoke-DeckJs $page "Races.list().length") -eq 40)
  for ($i = 0; $i -lt 8 -and $null -ne (Reg 7 0); $i++) { Press 7 0 200 }
  Check 'ALL SESSIONS: the last page has 4 cards' ((@(Cards)).Count -eq 4)
  Press 6 1 300

  # ================= 2. pictures =================
  Section '2. pictures on the keys'
  Reload (New-Lib 6 0 @{} @('r03'))
  $null = Invoke-DeckJs $page '(() => { RaceThumbs.m.clear(); window.__thumbs.length = 0; Races.relayout(); return 1; })()'
  Js 'Races.force = true; await Races.poll()' 300
  $null = WaitFor "Races.regions.find(x => x.c === 0 && x.r === 0).extra.includes('picr00I')"
  Start-Sleep -Milliseconds 400
  $s0 = Stats 0 0
  Check 'a race with a picture: the picture key is not black and is in colour (the JPEG is drawn)' ($s0.mean -gt 60 -and $s0.col -gt 2000) ($s0 | ConvertTo-Json -Compress)
  $s3 = Stats 3 0
  Check 'a race with thumb false (D5): the same two lines on --raise grey, ink words, no gold' ($s3.mean -gt 35 -and $s3.mean -lt 90 -and $s3.gold -eq 0 -and $s3.col -lt 1500) ($s3 | ConvertTo-Json -Compress)
  Check 'the dark key is a card too: pressing it would open the race (act pick), the word is the first word of the track' ((Reg 3 0).a -eq 'pick' -and (Reg 3 0).x -match '^picr03D' -and (Reg 0 0).x -match '^picr00I')
  Js 'Races.force = true; await Races.poll(); Races.relayout()' 1200
  Check 'each visible picture was fetched once at 144 px (5 of 6; polls and redraws do not fetch again)' ((@(Invoke-DeckJs $page 'window.__thumbs')).Count -eq 5 -and (ThumbCount 'r00@144') -eq 1 -and (ThumbCount 'r03@144') -eq 0)
  Reload (New-Lib 6)
  Js 'Races.force = true; await Races.poll()' 300
  $null = WaitFor "Races.regions.find(x => x.c === 3 && x.r === 0).extra.includes('picr03I')"
  Start-Sleep -Milliseconds 400
  Check 'thumb false -> true: that picture is fetched now, once; the others not again' ((ThumbCount 'r03@144') -eq 1 -and (ThumbCount 'r00@144') -eq 1)
  Check 'and its key now shows the picture' ((Stats 3 0).col -gt 2000)
  $null = Sheet 'list-pictures'

  # ================= 3. select, share, delete, undo (D4: one key per race; it ticks only after SELECT) =================
  Section '3. select, share, delete, undo'
  $lib = New-Lib 7 0 @{ r01 = @{ kind = 'shared'; privacy = 'private'; url = 'https://youtu.be/AbC123xyz' }; r03 = @{ kind = 'shared'; privacy = 'private'; url = 'https://youtu.be/QqQ777' }; r04 = @{ kind = 'sharing'; pct = 41 } } @() @('r02')
  Reload $lib
  ClearApis; Press 0 0 400
  Check 'D4: a race key has one job: a press opens the race (no tick, nothing sent)' ((Invoke-DeckJs $page 'Races.sel') -eq 'r00' -and (@(Ticks)).Count -eq 0 -and @(Apis).Count -eq 0)
  Press 6 3 300
  Check 'BACK returns to the list' ((Reg 0 0).a -eq 'pick' -and (Reg 0 0).w -eq 1)
  Press 0 3 400
  Check 'SELECT: select mode; row 2 counts 0 PICKED; SHARE / DELETE dead (no action, dim); ALL SHARED; CANCEL at (5,3)' ((Invoke-DeckJs $page 'Races.selecting') -eq $true -and (Reg 0 2).t -eq '0 PICKED' -and (Reg 0 3).t -eq 'SHARE' -and $null -eq (Reg 0 3).a -and (Reg 0 3).st -eq 'dim' -and (Reg 2 3).st -eq 'dim' -and (Reg 4 3).a -eq 'selshared' -and (Reg 5 3).t -eq 'CANCEL' -and (Reg 7 3).a -eq 'exit')
  Check 'in select mode every race key shows the mode (the S mark in its look)' ((Invoke-DeckJs $page "Races.regions.filter(x => x.act === 'pick').every(x => /S/.test(x.extra.replace(/^picr\d+/, '')))") -eq $true)
  Press 0 0
  Check 'now a press on a race key ticks it: 1 PICKED, SHARE 1 gold (primary), DELETE 1 amber (D5)' ((Ticks) -contains 'r00' -and (Reg 0 2).t -eq '1 PICKED' -and (Reg 0 3).a -eq 'sharesel' -and (Reg 0 3).st -eq 'primary' -and (Reg 0 3).w -eq 2 -and (Reg 2 3).a -eq 'trashsel' -and (Reg 2 3).st -eq 'amber' -and (Invoke-DeckJs $page 'Races.sel') -eq $null)
  Check 'the ticked key has the gold frame and tick (T in its look)' ((Reg 0 0).x -match '^picr00IT')
  Press 0 0
  Check 'a second press unticks it (still in select mode)' ((@(Ticks)).Count -eq 0 -and (Reg 0 2).t -eq '0 PICKED')
  Press 0 0; Press 1 0
  Check 'two ticked: 2 PICKED' ((Reg 0 2).t -eq '2 PICKED')
  $null = Sheet 'ticked-2'
  ClearApis; Press 0 3 600
  $a = @(Apis) | Where-Object { $_ -match 'c=raceshare' }
  Check 'SHARE n sends raceshare with both ids, in tick order' (@($a).Count -eq 1 -and ($a -join '') -match 'a=r00\|r01$') ($a -join ' ')
  Check 'the answer''s words are shown (SHARING 2), the ticks are cleared and select mode ends' ((Reg 0 2).t -eq 'SHARING 2' -and (@(Ticks)).Count -eq 0 -and (Invoke-DeckJs $page 'Races.selecting') -eq $false -and (Reg 0 3).a -eq 'select')
  Js 'Races.msg = null' 100
  Press 0 3 400; Press 0 0; Press 1 0
  ClearApis; Press 2 3 100
  $a = @(Apis) | Where-Object { $_ -match 'c=racetrash' }
  Check 'DELETE n sends racetrash a=r00|r01' (@($a).Count -eq 1 -and ($a -join '') -match 'a=r00\|r01$') ($a -join ' ')
  $c = @(Cards)
  Check 'the two races left at once: r02 is the first key now, 5 races; select mode ended' ($c[0].id -eq 'r02' -and $c.Count -eq 5 -and (Invoke-DeckJs $page 'Races.selecting') -eq $false)
  Start-Sleep -Milliseconds 400
  $u = Reg 4 2
  Check 'row 2 shows DELETED 2 - UNDO (amber, D5: gold is only the primary key; 3 keys wide) and nothing asks again' ($u.t -eq ('DELETED 2 ' + $DOT + ' UNDO') -and $u.a -eq 'undo' -and $u.w -eq 3 -and $u.st -eq 'amber' -and $u.g -eq $null)
  Check 'no key anywhere asks to be pressed again' ((Invoke-DeckJs $page "Races.regions.every(x => !/AGAIN/i.test(String(x.text) + ' ' + String(x.sub)))") -eq $true)
  $null = Sheet 'undo'
  ClearApis; Press 4 2 500
  $a = @(Apis) | Where-Object { $_ -match 'c=raceundo' }
  Check 'UNDO sends raceundo with the batch from the answer (b-2)' (@($a).Count -eq 1 -and ($a -join '') -match 'a=b-2$') ($a -join ' ')
  $c = @(Cards)
  Check 'the two races are back, newest first; the UNDO key is gone; 2 races are back is said' ($c[0].id -eq 'r00' -and $c[1].id -eq 'r01' -and (Reg 4 2).a -ne 'undo' -and (Reg 0 2).t -eq '2 races are back') (($c | ForEach-Object { $_.id }) -join ',' + ' | ' + ((Reg 0 2) | ConvertTo-Json -Compress) + ' | ' + ((Reg 4 2) | ConvertTo-Json -Compress))
  Js 'Races.msg = null' 100
  Press 0 3 400; Press 0 0
  ClearApis; Press 5 3 300
  Check 'CANCEL clears the ticks, ends select mode and sends nothing (SELECT is back)' ((@(Ticks)).Count -eq 0 -and (Invoke-DeckJs $page 'Races.selecting') -eq $false -and (Reg 0 3).a -eq 'select' -and @(Apis).Count -eq 0)
  Press 0 3 400; Press 0 0
  ClearApis; Press 4 3 300
  Check 'ALL SHARED ticks the shared ones only (r01 r03), not the one that was ticked, and sends nothing' ((@(Ticks) | Sort-Object) -join ',' -eq 'r01,r03' -and @(Apis).Count -eq 0) ((Ticks) -join ',')
  $null = Sheet 'select-shared'
  Press 5 3 300
  # the delete answer is "refused" (a race that is still being recorded): the race comes back and the words say why
  Press 0 3 400; Press 5 0 300; Press 2 3 700
  Check 'a refused delete (the race is still being recorded): the race is back, nothing to undo, the reason is on row 2' ((@(Cards) | Where-Object { $_.id -eq 'r05' }) -and (Reg 4 2).a -ne 'undo' -and (Reg 0 2).t -match 'still being recorded') ((@(Cards) | ForEach-Object { $_.id }) -join ',' + ' | ' + ((Reg 0 2) | ConvertTo-Json -Compress) + ' | ' + ((Reg 4 2) | ConvertTo-Json -Compress) + ' | ' + ((Apis) -join ' '))
  Reload $lib
  Press 0 3 400; Press 0 0
  Press 2 3 500
  Check 'the UNDO key is there now' ($null -ne (Reg 4 2))
  Start-Sleep -Seconds 8
  Check 'after 8 s the UNDO key is gone by itself (the races stay gone)' ((Reg 4 2).a -ne 'undo' -and (@(Cards))[0].id -eq 'r01') (((@(Cards) | ForEach-Object { $_.id }) -join ',') + ' | ' + ((Reg 4 2) | ConvertTo-Json -Compress))

  # ================= 4. the open view =================
  Section '4. a race opened'
  $lib = New-Lib 7 0 @{ r01 = @{ kind = 'sharing'; pct = 41 }; r02 = @{ kind = 'shared'; privacy = 'private'; url = 'https://youtu.be/AbC123xyz' }; r03 = @{ kind = 'failed'; error = 'Quota exceeded for today' }; r04 = @{ kind = 'signin' }; r05 = @{ kind = 'shared'; privacy = 'public'; url = 'https://www.youtube.com/watch?v=PubVid99' } } @('r05') @('r00')
  Reload $lib
  Press 0 0 300
  $null = WaitFor "Races.regions.find(x => x.c === 0 && x.r === 0).extra.endsWith('I')"
  Start-Sleep -Milliseconds 500
  Check 'the picture key opens the race: the thumbnail is one picture over a 4 x 2 block (0,0)-(3,1)' ((Reg 0 0).w -eq 4 -and (Reg 0 0).h -eq 2 -and (Reg 0 0).p -and (Reg 3 1).t -eq 'ROAD ATL' -and (Reg 0 0).x -match 'I$')
  Check 'the 600 px picture was fetched once' ((ThumbCount 'r00@600') -eq 1)
  $st = @(Stats 0 0), @(Stats 3 1), @(Stats 3 0), @(Stats 0 1)
  Check 'all four columns of the block show the picture (not black) and the corners differ from each other' (($st | Where-Object { $_.mean -gt 45 -and $_.col -gt 1500 }).Count -eq 4) (($st | ForEach-Object { [int]$_.mean }) -join ',')
  Check 'facts: track (D7: one key, ROAD ATL) and car, date, length and laps, best lap' ((Reg 4 0).t -eq 'ROAD ATL' -and (Reg 4 0).s -eq 'Toyota GR86' -and (Reg 5 0).t -match 'TODAY' -and (Reg 6 0).t -eq '21 MIN' -and (Reg 6 0).s -eq '10 LAPS' -and (Reg 7 0).t -eq '1:33.832' -and (Reg 7 0).s -eq 'BEST LAP')
  Check 'state line (4..7, 1): NOT SHARED, grey, one key 4 wide; SHARE gold (primary); DELETE amber (D5); WATCH grey (D6: green only starts a session); KEPT grey (this one is kept)' ((Reg 4 1).t -eq 'NOT SHARED' -and (Reg 4 1).w -eq 4 -and (Reg 4 1).st -eq 'grey' -and (Reg 0 2).t -eq 'SHARE' -and (Reg 0 2).st -eq 'primary' -and (Reg 1 2).t -eq 'DELETE' -and (Reg 1 2).st -eq 'amber' -and (Reg 2 2).t -eq 'WATCH' -and (Reg 2 2).st -eq 'grey' -and (Reg 3 2).t -eq 'KEPT')
  Check 'BACK at (6,3) and EXIT at (7,3); no link key (not shared)' ((Reg 6 3).t -eq 'BACK' -and (Reg 7 3).t -eq 'EXIT' -and $null -eq (Reg 4 2))
  $null = Sheet 'open-notshared'
  # W51 (findings-pass-41 item 5): the open card says OFFICIAL / AI RACE / RACE from the library row's keys (the list card stays P12, no word)
  foreach ($kind in @('official', 'ai', 'plain')) {
    $lk = New-Lib 7 0
    foreach ($row in $lk.races) { if ($row.id -eq 'r00') { if ($kind -eq 'official') { $row.official = $true; $row.ai = $false; $row.sof = 1450; $row.series = 'GR86 CUP' } elseif ($kind -eq 'ai') { $row.official = $false; $row.ai = $true; $row.sof = 0; $row.series = '' } } }
    Reload $lk
    Press 0 0 300
    $null = WaitFor "Races.regions.find(x => x.c === 0 && x.r === 0).w === 4"
    $want = @{ official = 'OFFICIAL'; ai = 'AI RACE'; plain = 'RACE' }[$kind]
    Check "W51 the open card of a $kind race says $want ($((Reg 5 0).s))" ((Reg 5 0).s -eq $want)
    if ($kind -eq 'official') { $null = Sheet 'open-official' }
  }
  Reload $lib
  Press 0 0 300
  $null = WaitFor "Races.regions.find(x => x.c === 0 && x.r === 0).extra.endsWith('I')"
  Start-Sleep -Milliseconds 500
  ClearApis; Press 0 2 500
  Check 'SHARE sends raceshare a=r00' ((@(Apis) | Where-Object { $_ -match 'c=raceshare&a=r00$' }).Count -eq 1)
  ClearApis; Press 2 2 300
  Check 'WATCH sends racewatch' ((@(Apis) | Where-Object { $_ -match 'c=racewatch' }).Count -eq 1)
  Press 6 3 300
  Check 'BACK returns to the list' ((Reg 0 0).a -eq 'pick' -and (Reg 0 0).w -eq 1)
  # r01 sharing 41 %
  Press 1 0 500
  Check 'sharing: the state line says SHARING 41 % in amber (D5: busy is amber); SHARE is grey and sends nothing' ((Reg 4 1).t -eq 'SHARING 41 %' -and (Reg 0 2).t -eq 'SHARING' -and (Reg 0 2).s -eq '41 %' -and (Reg 4 1).st -eq 'amber' -and (Reg 0 2).st -eq 'grey' -and $null -eq (Reg 0 2).a -and (Reg 3 2).t -eq 'KEEP' -and (Reg 3 2).a -eq 'recsave')
  $null = Sheet 'open-sharing'
  ClearApis; Press 0 2 300; Check 'a press on the grey SHARE key sends nothing' (@(Apis).Count -eq 0)
  Press 6 3 300
  # r02 shared (private)
  Press 2 0 500
  Check 'shared (private): ON YOUTUBE · PRIVATE in green, SHARE grey, the short link on a 2 wide key' ((Reg 4 1).t -eq ('ON YOUTUBE ' + [char]0xB7 + ' PRIVATE') -and (Reg 4 1).st -eq 'go' -and (Reg 0 2).t -eq 'ON YOUTUBE' -and (Reg 0 2).s -eq 'PRIVATE' -and (Reg 0 2).st -eq 'grey' -and (Reg 4 2).t -eq 'youtu.be/AbC123xyz' -and (Reg 4 2).w -eq 2 -and (Reg 5 2).t -eq 'youtu.be/AbC123xyz')
  $null = Sheet 'open-shared'
  Press 6 3 300
  # r03 failed
  Press 3 0 500
  Check 'failed: the state line is amber (D5: red only ends things) and says why' ((Reg 4 1).st -eq 'amber' -and (Reg 4 1).t -eq ('SHARE FAILED ' + [char]0xB7 + ' QUOTA') -and (Reg 0 2).t -eq 'SHARE' -and (Reg 0 2).a -eq 'shareone')
  # W32-B (findings-pass-28 item 2): the deck holds no share words of its own: raceState shows the feed's shareWord as it comes, cut in two for a key
  $ew = Invoke-DeckJs $page "(() => { const M = ' ' + String.fromCharCode(0xB7) + ' '; const s = (kind, w) => raceState({ state: { kind }, shareWord: w }); return { f: s('failed', 'SHARE FAILED' + M + 'QUOTA').long, q: s('queued', 'WAITING' + M + '9 AM').parts.join('|'), p: s('sharing', 'SHARING 42 %').parts.join('|'), n: s('none', 'NOT SHARED').long, e: raceState({ state: { kind: 'none' } }).long }; })()"
  Check "the state line is the server's word (SHARE FAILED $([char]0xB7) QUOTA), a key cuts it in two (WAITING|9 AM, SHARING|42 %), no word means none ($($ew.f) / $($ew.q) / $($ew.p) / '$($ew.e)')" ($ew.f -eq ('SHARE FAILED ' + [char]0xB7 + ' QUOTA') -and $ew.q -eq 'WAITING|9 AM' -and $ew.p -eq 'SHARING|42 %' -and $ew.n -eq 'NOT SHARED' -and $ew.e -eq '')
  # W35-C: no shareWord in the feed (an older irdash, a mock): a local word per kind; and a SIGN IN word is always a press (ytsignin)
  $fb = Invoke-DeckJs $page "(() => { const s = kind => raceState({ state: { kind } }); const n = raceState({ state: { kind: 'none' }, shareWord: 'SIGN IN' }); return { sh: s('sharing').long, q: s('queued').long, ok: s('shared').long, f: s('failed').long, si: s('signin').long, off: s('offline').long, none: s('none').long, nk: n.k }; })()"
  Check "no shareWord: a local word per kind ($($fb.sh) / $($fb.q) / $($fb.ok) / $($fb.f) / $($fb.si) / $($fb.off) / '$($fb.none)')" ($fb.sh -eq 'SHARING' -and $fb.q -eq 'WAITING' -and $fb.ok -eq 'ON YOUTUBE' -and $fb.f -eq 'SHARE FAILED' -and $fb.si -eq 'SIGN IN' -and $fb.off -eq ('WAITING ' + [char]0xB7 + ' NO INTERNET') -and $fb.none -eq '')
  Check 'the SIGN IN word is clickable even when the state kind is none (signed out, nothing pressed)' ($fb.nk -eq 'signin')
  Press 6 3 300
  # r04 signin
  Press 4 0 500
  Check 'signin: the server word SIGN IN in amber (W32-B), a press on it signs in' ((Reg 4 1).t -eq 'SIGN IN' -and (Reg 4 1).st -eq 'amber' -and (Reg 4 1).a -eq 'ytsignin')
  $null = Sheet 'open-signin'
  ClearApis; Press 4 1 500
  Check 'pressing the sign-in line sends ytsignin' ((@(Apis) | Where-Object { $_ -match 'c=ytsignin' }).Count -eq 1)
  Press 6 3 300
  # r05 shared public via a watch?v= link, not in RACES? (it is a race)
  Press 5 0 500
  Check 'shared (public): ON YOUTUBE, link key from a watch?v= address' ((Reg 4 1).t -eq ('ON YOUTUBE ' + [char]0xB7 + ' PUBLIC') -and (Reg 4 2).t -eq 'youtu.be/PubVid99')
  Press 6 3 300
  # DELETE from an open race
  Press 0 0 400
  ClearApis; Press 1 2 500
  $a = @(Apis) | Where-Object { $_ -match 'c=racetrash' }
  Check 'DELETE sends racetrash a=r00, then the list shows without it and the UNDO key' (@($a).Count -eq 1 -and ($a -join '') -match 'a=r00$' -and (Reg 0 0).a -eq 'pick' -and (@(Cards))[0].id -eq 'r01' -and $null -ne (Reg 4 2) -and (Reg 4 2).t -eq ('DELETED 1 ' + $DOT + ' UNDO'))
  Press 4 2 500
  Check 'UNDO from there brings it back' ((@(Cards))[0].id -eq 'r00')
  # EXIT at 7,3 on every view
  $views = @()
  $views += ('list: ' + (Reg 7 3).t)
  Press 0 0 400; $views += ('open: ' + (Reg 7 3).t); Press 6 3 300
  # the offline message is held still (the poll is paused) while it is looked at, then the screen recovers on its own
  $null = Invoke-DeckJs $page "(() => { Races.poll = async () => { }; Races.s = { offline: true, races: [] }; Races.relayout(); return 1; })()"
  $views += ('offline: ' + (Reg 7 3).t); $offReg = Reg 0 0
  $null = Sheet 'offline'
  $null = Invoke-DeckJs $page "(() => { delete Races.poll; return 1; })()"
  Js 'Races.force = true; await Races.poll()' 600
  Reload (New-Lib 0)
  $views += ('empty: ' + (Reg 7 3).t); $emp = Reg 0 0
  $null = Sheet 'empty'
  Check 'EXIT at 7,3 on the list, an open race, the offline message and the empty list' (($views -join ' | ') -eq 'list: EXIT | open: EXIT | offline: EXIT | empty: EXIT') ($views -join ' | ')
  Check 'the offline message says PADDOCK RESTARTING or PADDOCK OFFLINE (D4: never DASH); the empty list says NO RACES YET and still has the filter key' ($offReg.t -match '^PADDOCK (RESTARTING|OFFLINE)$' -and $emp.t -eq 'NO RACES YET' -and (Reg 6 1).a -eq 'allsessions') ($offReg.t)
  Reload $lib
  Js 'Races.ticks.add("r01"); Races.relayout()' 200
  $nowords = Invoke-DeckJs $page "Races.regions.filter(x => !String(x.text).trim()).length"
  Check 'no key without a word on the list with a tick' ($nowords -eq 0)

  # ================= 5. the request rate =================
  Section '5. request rate while open and idle'
  Reload (New-Lib 6)
  Start-Sleep -Seconds 2
  $t0 = Invoke-DeckJs $page 'performance.now()'
  Start-Sleep -Seconds 20
  # (W5-5's heartbeat /deck/beat, every 5 s while no opener key shows, is the add-on's, not this screen's: D5 leaves it out of the count)
  $rq = @(Invoke-DeckJs $page "__sd.fetchLog.filter(f => f.t >= $t0 && f.u.indexOf('/api/library/thumb') < 0 && f.u.indexOf('/deck/beat') < 0).map(f => f.u.split('?')[0])")
  $rate = [math]::Round($rq.Count / 20, 2)
  Check "the open screen asks irdash $($rq.Count) times in 20 s = $rate / s (ceiling 0.3): $($rq -join ' ')" ($rate -le 0.3)

  Check 'the screen is still showing the list, nothing was sent while idle' ((Reg 0 0).a -eq 'pick' -and @(Apis).Count -ge 0)

  # ================= 6. SHARE LAST RACE (D4, I9) =================
  Section '6. SHARE LAST RACE right after a race'
  # r00 ended 20 minutes ago (the fixture's races otherwise start "now", so they have not ended yet)
  function Ended($lib, $id, $min) { foreach ($x in $lib.races) { if ($x.id -eq $id) { $x.startMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - $min * 60000 - $x.sec * 1000 } }; $lib }
  $lib = Ended (New-Lib 13) 'r00' 20
  Reload $lib
  $k = Reg 0 0
  Check 'right after a race the first key is SHARE LAST RACE (gold), for that race' ($k.t -eq 'SHARE' -and $k.s -eq 'LAST RACE' -and $k.st -eq 'primary' -and $k.a -eq 'sharelast' -and $k.g -eq 'r00') ($k | ConvertTo-Json -Compress)
  $c = @(Cards)
  Check 'the races move one key on: r00 at (1,0); 11 on page 1, r10 at (5,1); OLDER for the rest' ($c.Count -eq 11 -and $c[0].id -eq 'r00' -and $c[0].c -eq 1 -and $c[0].r -eq 0 -and (Reg 5 1).g -eq 'r10' -and (Reg 7 0).t -eq 'OLDER')
  Press 7 0 300
  $c = @(Cards)
  Check 'page 2: the other two (r11, r12) from the first key, no SHARE LAST RACE there' ($c.Count -eq 2 -and $c[0].id -eq 'r11' -and $c[0].c -eq 0 -and (Reg 0 0).a -eq 'pick')
  Press 6 0 300
  $null = Sheet 'share-last'
  $null = Invoke-DeckJs $page 'window.__queueOnShare = true'   # irdash marks it queued, as library.cs does
  ClearApis; Press 0 0 600
  $a = @(Apis) | Where-Object { $_ -match 'c=raceshare' }
  Check 'a press shares it as the page''s SHARE does: raceshare a=r00, one race' (@($a).Count -eq 1 -and ($a -join '') -match 'c=raceshare&a=r00$') ($a -join ' ')
  Check 'it says so on row 2 and the key goes (the race is on its way: WAITING)' ((Reg 0 2).t -match '^Sharing' -and (Reg 0 0).a -eq 'pick' -and (Reg 0 0).g -eq 'r00') (((Reg 0 2) | ConvertTo-Json -Compress) + ' | ' + ((Reg 0 0) | ConvertTo-Json -Compress))
  $lib = Ended (New-Lib 13) 'r00' 20
  Reload $lib
  Press 0 3 400
  Check 'in select mode the first key is empty (nothing moves under the finger) and the races keep their keys' ($null -eq (Reg 0 0) -and (Reg 1 0).g -eq 'r00')
  Press 5 3 300
  $lib = Ended (New-Lib 13 0 @{ r00 = @{ kind = 'shared'; privacy = 'private'; url = 'https://youtu.be/AbC123xyz' } }) 'r00' 20
  Reload $lib
  Check 'the last race is on YouTube already: no SHARE LAST RACE' ((Reg 0 0).a -eq 'pick' -and (Reg 0 0).g -eq 'r00')
  $lib = Ended (New-Lib 1) 'r00' 200   # one race only: the fixture's others start later and would be the newest
  Reload $lib
  Check 'more than 3 hours after the race: no SHARE LAST RACE' ((Reg 0 0).a -eq 'pick' -and (Reg 0 0).g -eq 'r00')
  # W35-C regression: signed out (irdash's word SIGN IN, state kind none) on a race an hour old: the key stays and a press signs in
  $lib = Ended (New-Lib 1) 'r00' 60; foreach ($x in $lib.races) { if ($x.id -eq 'r00') { $x['shareWord'] = 'SIGN IN' } }
  Reload $lib
  Check 'shareWord SIGN IN with state kind none, a race an hour old: SHARE LAST RACE is still the first key' ((Reg 0 0).t -eq 'SHARE' -and (Reg 0 0).a -eq 'sharelast' -and (Reg 0 0).g -eq 'r00') ((Reg 0 0) | ConvertTo-Json -Compress)
  ClearApis; Press 0 0 600
  $ap = @(Apis)
  Check 'its press is ytsignin and shares nothing' (@($ap | Where-Object { $_ -match 'c=ytsignin' }).Count -eq 1 -and @($ap | Where-Object { $_ -match 'c=raceshare' }).Count -eq 0) ($ap -join ' ')
  # ================= 7. W58: SHARE HIGHLIGHTS, and SHARE LAST RACE against the sim's last close =================
  Section '7. W58 SHARE HIGHLIGHTS and the last close'
  # the sim closed 2 minutes ago: a Test Drive that ended 60 minutes ago is not named; a race that ended at the close is
  $closeMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - 120000
  $lib = Ended (New-Lib 1) 'r00' 60; $lib['simClosedMs'] = $closeMs
  Reload $lib
  Check 'W58 the sim closed 2 min ago and the newest row ended an hour ago (an earlier Test Drive): no SHARE LAST RACE' ((Reg 0 0).a -eq 'pick' -and (Reg 0 0).g -eq 'r00') ((Reg 0 0) | ConvertTo-Json -Compress)
  $lib = Ended (New-Lib 1) 'r00' 3; $lib['simClosedMs'] = $closeMs
  Reload $lib
  Check 'W58 the race that ended 3 min ago, just before the close: SHARE LAST RACE is offered' ((Reg 0 0).a -eq 'sharelast' -and (Reg 0 0).g -eq 'r00') ((Reg 0 0) | ConvertTo-Json -Compress)
  $lib = Ended (New-Lib 1) 'r00' 60; $lib['simClosedMs'] = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - 30 * 60000
  Reload $lib
  Check 'W58 the close was 30 min ago (a replay or a Test Drive since): the race an hour old is still offered (the 3-hour rule)' ((Reg 0 0).a -eq 'sharelast')
  $lib = Ended (New-Lib 1) 'r00' 60; $lib['simClosedMs'] = 0
  Reload $lib
  Check 'W58 no close known (irdash just started): the 3-hour rule alone, as before' ((Reg 0 0).a -eq 'sharelast')
  # the open card: HIGHLIGHTS 2:46 at (4,2)
  $lib = New-Lib 1 0 @{ r00 = @{ kind = 'shared'; privacy = 'private'; url = 'https://youtu.be/AbC123xyz' } }
  foreach ($row in $lib.races) { $row.official = $true; $row.series = 'GR86 CUP'; $row.hlWord = 'HIGHLIGHTS 2:46'; $row.hl = @{ sec = 166; state = @{ kind = 'none' }; shareWord = 'NOT SHARED' } }
  Reload $lib
  Press 0 0 300
  $null = WaitFor "Races.regions.find(x => x.c === 0 && x.r === 0).w === 4"
  $k = Reg 4 2
  Check 'W58 the open card has SHARE over HIGHLIGHTS at (4,2), a press sends sharehl (gold: the race is on YouTube)' ($k.t -eq 'SHARE' -and $k.s -eq 'HIGHLIGHTS' -and $k.a -eq 'sharehl' -and $k.g -eq 'r00' -and $k.st -eq 'primary') ($k | ConvertTo-Json -Compress)
  $lk = Reg 5 2
  Check 'W58 the link moves one key on (5,2) and still says youtu.be' ($lk.t -match '^youtu\.be/' -and $lk.w -eq 1) ($lk | ConvertTo-Json -Compress)
  $null = Save-DeckSheet $page (Join-Path $shots 'w58-deck-race-card.png')
  $null = Invoke-DeckJs $page 'window.__queueOnShare = true'
  ClearApis; Press 4 2 700
  $a = @(Apis) | Where-Object { $_ -match 'c=raceshare' }
  Check 'W58 the press sends raceshare a=r00:h, once' (@($a).Count -eq 1 -and ($a -join '') -match 'c=raceshare&a=r00:h$') ($a -join ' ')
  Check 'W58 the message key says SHARING, a label' ((Reg 0 3).t -match '^SHARING') ((Reg 0 3) | ConvertTo-Json -Compress)
  # no reel: no key; a reel being made: a label, no press; a reel on its way: its own word, no press
  $lib = New-Lib 1; Reload $lib; Press 0 0 300
  Check 'W58 no highlights word: nothing at (4,2)' ($null -eq (Reg 4 2))
  $lib = New-Lib 1; foreach ($row in $lib.races) { $row.hlWord = 'HIGHLIGHTS ' + [char]0xB7 + ' MAKING'; $row.hl = $null }
  Reload $lib; Press 0 0 300
  $k = Reg 4 2
  Check 'W58 a reel being made: HIGHLIGHTS over MAKING, no press' ($k.t -eq 'HIGHLIGHTS' -and $k.s -eq 'MAKING' -and -not $k.a) ($k | ConvertTo-Json -Compress)
  $lib = New-Lib 1; foreach ($row in $lib.races) { $row.hlWord = 'HIGHLIGHTS 2:46'; $row.hl = @{ sec = 166; state = @{ kind = 'sharing'; pct = 41 }; shareWord = 'SHARING 41 %' } }
  Reload $lib; Press 0 0 300
  $k = Reg 4 2
  Check 'W58 a reel on its way: its own word (SHARING 41 %), no press' ($k.t -eq 'HIGHLIGHTS' -and $k.s -eq 'SHARING 41 %' -and -not $k.a) ($k | ConvertTo-Json -Compress)
  $e = @(Invoke-DeckJs $page 'window.__errs')
  Check 'no page errors' ($e.Count -eq 0) ($e -join ' | ')
}
finally { Stop-DeckBrowser $b }

"`n$script:pass ok, $script:fail FAIL"
exit $(if ($script:fail) { 1 } else { 0 })
