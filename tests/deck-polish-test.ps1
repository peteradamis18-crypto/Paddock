# deck-polish-test.ps1 (D3, 2026-12-03): the add-on's finesse, in headless Chrome with the pretend Stream Deck app and a pretend irdash
# (tests\deck-harness.ps1, tests\deck-mock.js). OFFLINE: nothing reaches the running irdash, Stream Deck or Windows.
#   1. the type floor (deck.md 3.1): every word drawn on every add-on screen, from fixtures, is 16 px or more
#   2. no sentences on the screens: the words are labels (upper case, a few words, no full stop), the offline screen too
#   3. the toggle look (deck.md rule 8): ON = gold fill + a lit mark, OFF = a dark key with an outline; the toggles use it
#   4. REPLAY: the two step keys have their own pictures (two triangles = a speed, a bar and a triangle = one frame)
#   5. the startup animation is 3.5 s at most and the spaced "G R E E N" is gone
#   6. lap times: Fmt's rule (thousandths, the rounding carries: 59.9996 is 1:00.000), from irdash's format.js when it loads, the same by hand
#   7. the live keys VOL -, VOL +, SPOTTER: the level on the key, a press shows at once and sends the SOUND screen's command, a doubled press
#      is one, a dead key (game not running) looks dead and answers on the top screen instead, irdash away = grey
#   8. D5: the race countdown on the OFFICIAL key (14 MIN, 4:55, whole minutes in the car), AI RACE plain, a press runs the official key exe; DRIVE stays the key exe
#   9. W15-B: TALK is a live key: the state words from a fixture /api/voice (TALK, LISTENING with the seconds left in red, THINKING, KEY NEEDED
#      amber), the seconds count down from 10, a press is /api/do?c=talk&a=toggle once (1.5 s floor), irdash away = TALK and a press harms nothing
#      (picture tests\shots\rework\deck-talk-live.png: LISTENING 7)
# Pictures: tests\shots\rework\d3-test-*.png
#   powershell -ExecutionPolicy Bypass -File tests\deck-polish-test.ps1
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
'deck polish test (D3)'

$snd = New-SoundFixture
$md = New-MyDriveFixture; $md.choice.layout = 'Full Course'
$fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/doctor' = @{}; '/showcase' = @{ seq = 0; play = $false; driving = $false }; '/mydrive' = @{ ready = $false }; '/sound' = $snd; '/ac' = @{ connected = $false }; '/api/voice' = @{ state = 'ready'; heard = ''; plan = ''; say = ''; provider = 'openai' } }
$html = Join-Path $env:TEMP 'deck-polish-test-harness.html'
$url = Build-DeckHarness (Join-Path $root 'deck-intro\plugin.html') $html
# the live keys on the pretend main page (VOL -, VOL +, SPOTTER, TALK, as on MAIN); nothing reaches the real irdash
$h = [IO.File]::ReadAllText($html).Replace("TILE.RigConfirm = 'confirm';", "TILE.RigConfirm = 'confirm'; OPEN.push(['k-voldown', 'com.peter.rigintro.live', 0, 0, { what: 'vol-down' }], ['k-volup', 'com.peter.rigintro.live', 1, 0, { what: 'vol-up' }], ['k-spotter', 'com.peter.rigintro.live', 2, 0, { what: 'spotter' }], ['k-talk', 'com.peter.rigintro.live', 7, 0, { what: 'talk' }], ['k-tires', 'com.peter.rigintro.live', 1, 2, { what: 'tires' }], ['k-repair', 'com.peter.rigintro.live', 2, 2, { what: 'repair' }], ['k-official', 'com.peter.rigintro.official', 3, 1]);").Replace("return realFetch(url, opt);", "return Promise.resolve(new Response('{}', { headers: { 'Content-Type': 'application/json' } }));")
Check 'the pretend deck has the four live keys and cannot reach the real irdash' ($h.Contains("'k-volup', 'com.peter.rigintro.live'") -and -not $h.Contains('return realFetch(url, opt);'))
[IO.File]::WriteAllText($html, $h, (New-Object Text.UTF8Encoding($false)))
$fmtFile = 'file:///' + ((Join-Path $root 'dash\www\app\lib\format.js') -replace '\\', '/')
$sndJ = $snd | ConvertTo-Json -Depth 8 -Compress
$mdJ = $md | ConvertTo-Json -Depth 8 -Compress

$b = Start-DeckBrowser 10331
try {
  $page = New-DeckPage $b $url
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  Start-Sleep -Seconds 3
  $null = Invoke-DeckJs $page @"
(async () => {
  try { await document.fonts.load('600 30px Bahnschrift'); } catch (e) { }
  window.__apis = []; __sd.onApi = p => window.__apis.push(p);
  const now = Date.now();
  // every text drawn: its size, weight and words (canvas fillText / strokeText), while window.__rec is on
  window.__texts = []; window.__rec = false;
  for (const fn of ['fillText', 'strokeText']) { const o = CanvasRenderingContext2D.prototype[fn]; CanvasRenderingContext2D.prototype[fn] = function (t) { if (window.__rec && String(t).trim()) { const m = /(\d+)px/.exec(this.font); window.__texts.push({ t: String(t), px: m ? +m[1] : 0, f: this.font }); } return o.apply(this, arguments); }; }
  window.__fx = {
    friends: { drivers: ['PETER', 'SAM', 'ALEX'], driverId: 'peter', driver: 'Peter', car: { key: 'gt3', name: 'BMW M4 GT3' }, track: { key: 'rbr', name: 'Red Bull Ring' },
      carList: [{ key: 'gt3', name: 'BMW M4 GT3', aids: 'abs tc' }, { key: 'mx5', name: 'MX-5 CUP', aids: '' }], trackList: [{ key: 'rbr', name: 'Red Bull Ring' }, { key: 'lag', name: 'Laguna Seca' }],
      wheel: 'medium', line: true, coach: false, board: true, session: false, driving: false },
    overlays: { widgets: [{ id: 'standings', name: 'STANDINGS', on: true, known: true }, { id: 'fuel', name: 'FUEL', on: false, known: true }, { id: 'radar', name: 'RADAR', on: false, known: false }],
      presets: [{ id: 'race', name: 'RACE', match: true, exists: true }, { id: 'practice', name: 'PRACTICE', match: false, exists: true }], saveTo: 'race', running: true, onCount: 1,
      delta: { on: true, ref: 'best' }, editing: false, driving: false, msg: '', msgAge: null },
    mydrive: $mdJ,
    replay: { ready: true, inSession: true, driving: false, live: false, mode: 'paused', raw: 0, session: { name: 'RACE', lap: 5, laps: 20, frac: 0.4, fromLive: 95, time: 600 },
      watch: { idx: 3, pos: 4, num: '44', name: 'PETER' }, me: { idx: 3, num: '44' }, leader: { idx: 1, num: '7', name: 'SMITH' }, ahead: { pos: 3, num: '12' }, behind: { pos: 5, num: '9' },
      nextSession: { name: 'QUALIFY' }, cars: [{ idx: 1, pos: 1, num: '7', name: 'SMITH' }, { idx: 3, pos: 4, num: '44', name: 'PETER', me: true }], multiClass: false,
      camera: { group: 1, name: 'TV1', count: 3, camera: 1, tv: true, cockpit: true, chase: true, onTv: true, autoTv: true, uiHidden: false }, photo: { state: 'idle', capture: 1 } },
    sound: $sndJ,
    ac: { connected: true, read: true, on: true, room_f: 74, target_f: 72, mode: 2, fan: 60, auto: true, paused: false, off_below_f: 70, on_above_f: 76, busy: false },
    races: { races: [ { id: 'a', track: 'Road Atlanta', car: 'BMW M4 GT3', startMs: now - 3600e3, sec: 2400, type: 'Race', isRace: true, laps: 20, best: 59.9996, state: { kind: 'none' }, thumb: false },
      { id: 'b', track: 'Sebring International', car: 'BMW M4 GT3', startMs: now - 86400e3, sec: 1800, type: 'Race', isRace: true, laps: 14, best: 119.9996, state: { kind: 'failed', error: 'quota' }, thumb: false } ],
      storage: { freeGb: 280 } }
  };
  // every screen state the test draws: [name, set-up]
  window.__states = [
    ['friends', () => { Friends.g = __fx.friends; Friends.kb = null; return Friends; }],
    ['friends-session', () => { Friends.g = Object.assign({}, __fx.friends, { session: true, driving: true }); return Friends; }],
    ['friends-keyboard', () => { Friends.g = __fx.friends; Friends.kb = 'SA'; return Friends; }],
    ['friends-official', () => { Friends.g = Object.assign({}, __fx.friends, { session: true, official: true }); Friends.kb = null; return Friends; }],
    ['overlays', () => { Overlays.o = __fx.overlays; return Overlays; }],
    ['overlays-waiting', () => { Overlays.o = Object.assign({}, __fx.overlays, { waiting: true }); return Overlays; }],
    ['mydrive', () => { MyDrive.m = __fx.mydrive; MyDrive.lvl = { ready: true, level: 'medium', mode: 'fixed', kids: false }; MyDrive.view = 'home'; return MyDrive; }],
    ['mydrive-kids', () => { MyDrive.m = __fx.mydrive; MyDrive.lvl = { ready: true, level: 'medium', mode: 'fixed', kids: true }; MyDrive.view = 'home'; return MyDrive; }],
    ['mydrive-starting', () => { MyDrive.m = Object.assign({}, __fx.mydrive, { busy: 'start', msg: 'LOADING' }); return MyDrive; }],
    ['mydrive-session', () => { MyDrive.m = Object.assign({}, __fx.mydrive, { session: true, driving: true, current: { carShort: 'CORVETTE GT3', trackShort: 'ROAD ATLANTA', layout: 'Full Course', fav: false } }); return MyDrive; }],
    ['replay-paused', () => { Replay.r = __fx.replay; Replay.pick = null; return Replay; }],
    ['replay-playing', () => { Replay.r = Object.assign({}, __fx.replay, { mode: 'play', raw: 1 }); Replay.pick = null; return Replay; }],
    ['replay-rewind', () => { Replay.r = Object.assign({}, __fx.replay, { mode: 'rewind', raw: -2 }); Replay.pick = null; return Replay; }],
    ['replay-driving', () => { Replay.r = Object.assign({}, __fx.replay, { driving: true }); Replay.pick = null; return Replay; }],
    ['replay-pick', () => { Replay.r = __fx.replay; Replay.pick = { page: 0 }; return Replay; }],
    ['replay-saved', () => { Replay.r = Object.assign({}, __fx.replay, { inSession: false, replays: { count: 0, items: [] } }); Replay.pick = null; return Replay; }],
    ['replay-photo-off', () => { Replay.r = Object.assign({}, __fx.replay, { photo: { state: 'idle', capture: 0 } }); Replay.pick = null; return Replay; }],
    ['sound', () => { Sound.s = __fx.sound; Sound.local = {}; return Sound; }],
    ['sound-notready', () => { Sound.s = { ready: false, off: true }; return Sound; }],
    ['ac', () => { Ac.s = __fx.ac; return Ac; }],
    ['ac-offline', () => { Ac.s = { connected: false, offline: true }; return Ac; }],
    ['ac-notconnected', () => { Ac.s = { connected: false }; return Ac; }],
    ['races', () => { Races.s = __fx.races; Races.sel = null; Races.ticks.clear(); Races.msg = null; return Races; }],
    ['races-one', () => { Races.s = __fx.races; Races.sel = 'a'; return Races; }],
    ['races-offline', () => { Races.s = { offline: true, races: [] }; Races.sel = null; return Races; }],
    ['confirm', () => { Confirm.what = 'shutdown'; Confirm.sentAt = 0; Confirm.answer = ''; return Confirm; }],
    ['confirm-kids', () => { Confirm.what = 'sleep'; Confirm.sentAt = performance.now(); Confirm.answer = 'kids'; return Confirm; }],
    ['confirm-sent', () => { Confirm.what = 'lock'; Confirm.sentAt = performance.now(); Confirm.answer = ''; return Confirm; }],
  ];
  window.__draw = s => { s.regions = s.build(); s.dirty = true; s.drawCanvas(); for (const r of s.regions) if (r.key) KEYART.drawKey(s.tileCv.getContext('2d'), 0, 0, PX, r.key); return s.regions; };
  return 1;
})()
"@

  Assert-RigFree -Where '1. floor'
  ''; '1. the type floor: 16 px or more for every word on every screen'
  $r = Invoke-DeckJs $page "(() => { const out = []; for (const [n, f] of __states) { window.__texts = []; window.__rec = true; __draw(f()); window.__rec = false; const small = __texts.filter(x => x.px < 16).map(x => x.t + '@' + x.px); out.push({ n, count: __texts.length, small, words: [] }); } return out; })()"
  foreach ($s in $r) { Check "$($s.n): $($s.count) words drawn, none under 16 px" ($s.count -gt 0 -and @($s.small).Count -eq 0 -and @($s.words).Count -eq 0) ((@($s.small) + @($s.words)) -join ', ') }
  $off = Invoke-DeckJs $page "(() => { window.__texts = []; window.__rec = true; const s = Sound; s.tiles = { '0,0': 'X' }; s.shown = {}; s.showOffline(); window.__rec = false; s.tiles = {}; s.shown = {}; return __texts.map(x => x.t + '@' + x.px); })()"
  Check "the offline screen: words only (D4: PADDOCK RESTARTING or OFFLINE, never DASH), 16 px or more ($(@($off) -join ', '))" (@($off).Count -ge 2 -and @($off | Where-Object { [int]($_ -split '@')[1] -lt 16 }).Count -eq 0 -and (@($off) -join ' ') -match 'PADDOCK' -and (@($off) -join ' ') -match 'RESTARTING|OFFLINE' -and (@($off) -join ' ') -notmatch 'DASH')

  Assert-RigFree -Where '2. sentences'
  ''; '2. no sentences on the screens'
  $w = Invoke-DeckJs $page "(() => { const out = []; for (const [n, f] of __states) { const R = __draw(f()); for (const r of R) for (const t of [r.text, r.sub]) if (t != null && String(t).trim()) out.push({ n, t: String(t) }); } return out; })()"
  $allow = '^youtu\.be/'
  # a label: no lower-case word of its own (names such as "Red Bull Ring" are capitalised), no full stop, six words at most (a dot is not a word)
  $sent = @($w | Where-Object { $_.t -notmatch $allow -and ($_.t -cmatch '\b[a-z]{2,}\b' -or $_.t -match '[a-z]\.\s*$' -or @($_.t.Trim() -split '\s+' | Where-Object { $_ -match '\w' }).Count -gt 6) } | ForEach-Object { "$($_.n): $($_.t)" })
  Check "every word on $(@($w).Count) keys is a label (no lower-case word, six words at most, no full stop)" ($sent.Count -eq 0) ($sent -join ' | ')
  $pl = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'))
  $gone = @('Wait a moment', 'Please wait', 'Unlock first', 'car must be stopped', 'One moment', 'Run Connect AC', 'Save one in the sim', "Open it from the sim", 'TAP TO RETRY', 'TURN ON IN IRACING', 'Press YES within', 'The dashboard did not take it', 'iRacing is closed first', 'up to date', 'for the car to stop', 'no output device found', 'LENGTH UNKNOWN') | Where-Object { $pl.Contains($_) }
  Check 'the old sentences are gone from plugin.html' (@($gone).Count -eq 0) ($gone -join ' | ')

  Assert-RigFree -Where '3. toggles'
  ''; '3. the toggle look'
  $t = Invoke-DeckJs $page "(() => ({ on: KEYART.STYLE.on, sel: KEYART.STYLE.sel, off: KEYART.STYLE.off, gold: KEYART.C.gold, ink: KEYART.C.goldInk, paper: KEYART.C.ink }))()"
  Check 'ON and the chosen one (sel) are an ink fill with black words (D5: gold is only the primary key); OFF is a dark key' ($t.on[0] -eq $t.paper -and $t.on[1] -eq $t.ink -and $t.sel[0] -eq $t.paper -and $t.sel[1] -eq $t.ink -and $t.off[0] -ne $t.gold -and $t.off[0] -ne $t.paper)
  $px = Invoke-DeckJs $page "(() => { const c = document.createElement('canvas'); c.width = c.height = 96; const g = c.getContext('2d'); const at = (x, y) => Array.from(g.getImageData(x, y, 1, 1).data.slice(0, 3)).join(','); const out = {}; for (const st of ['on', 'off', 'sel']) { g.fillStyle = '#000'; g.fillRect(0, 0, 96, 96); KEYART.drawRegion(g, { c: 0, r: 0, w: 1, h: 1, text: 'LINE', sub: 'ON', style: st }, 3, 3, 90, 90, false); out[st] = { mark: at(81, 15), edge: at(4, 48), mid: at(10, 48) }; } return out; })()"
  Check "ON has a lit mark top-right ($($px.on.mark)) that the chosen look (sel) has not ($($px.sel.mark)); OFF has an outline ($($px.off.edge)) on a dark key ($($px.off.mid))" ($px.on.mark -ne $px.sel.mark -and $px.off.edge -ne $px.off.mid)
  $tg = Invoke-DeckJs $page "(() => { const st = (s, c, r) => { const x = s.regions.find(q => c >= q.c && c < q.c + q.w && r >= q.r && r < q.r + q.h); return x ? x.style : ''; }; Overlays.o = __fx.overlays; __draw(Overlays); const ov = [st(Overlays, 0, 0), st(Overlays, 1, 0), st(Overlays, 2, 3)]; Friends.g = __fx.friends; Friends.kb = null; __draw(Friends); const fr = [st(Friends, 7, 0)]; Replay.r = __fx.replay; Replay.pick = null; __draw(Replay); const rp = [st(Replay, 5, 3), st(Replay, 6, 3)]; return { ov, fr, rp }; })()"
  Check "the toggles use it: OVERLAYS on/off ($($tg.ov -join ', ')), FRIENDS LINE ($($tg.fr -join ', ')), REPLAY AUTO TV / HIDE UI ($($tg.rp -join ', '))" ((($tg.ov) -join ',') -eq 'on,off,on' -and (($tg.fr) -join ',') -eq 'on' -and (($tg.rp) -join ',') -eq 'on,off')

  Assert-RigFree -Where '4. replay'
  ''; '4. REPLAY: the step keys have their own pictures'
  $st = Invoke-DeckJs $page "(() => { const pic = (s, c, r) => { const reg = s.regions.find(q => q.c === c && q.r === r); return { t: reg.text, s: reg.sub, x: reg.extra || '', png: s.encode(c + ',' + r) }; }; const out = {}; for (const [m, raw] of [['play', 1], ['paused', 0]]) { Replay.r = Object.assign({}, __fx.replay, { mode: m, raw }); Replay.pick = null; __draw(Replay); out[m] = [pic(Replay, 2, 1), pic(Replay, 4, 1)]; } return out; })()"
  Check "playing: REWIND and FAST with a speed picture ($($st.play[0].x), $($st.play[1].x))" ($st.play[0].t -eq 'REWIND' -and $st.play[1].t -eq 'FAST' -and $st.play[0].x -match '^steprewind' -and $st.play[1].x -match '^stepfast')
  Check "paused: one-frame steps with a frame picture ($($st.paused[0].x), $($st.paused[1].x))" ($st.paused[0].t -eq 'FRAME' -and $st.paused[1].t -eq 'FRAME' -and $st.paused[0].x -match '^stepframeback' -and $st.paused[1].x -match '^stepframeon')
  Check 'the same key looks different (not only another word) when it changes job: 2,1 and 4,1 differ playing vs paused, and back vs on' ($st.play[0].png -ne $st.paused[0].png -and $st.play[1].png -ne $st.paused[1].png -and $st.paused[0].png -ne $st.paused[1].png -and $st.play[0].png -ne $st.play[1].png)
  Check 'every step key still says what a tap does: REWIND / FAST name the next speed' ($st.play[0].s -match 'BACK' -and $st.play[1].s -match '2')

  Assert-RigFree -Where '5. intro'
  ''; '5. the startup animation'
  $intro = Invoke-DeckJs $page "(() => { const c = document.createElement('canvas'); c.width = W; c.height = H; const g = c.getContext('2d'); window.__texts = []; window.__rec = true; for (let t = 0; t <= INTRO_S + 0.001; t += 0.05) draw(g, t); window.__rec = false; draw(g, INTRO_S - 0.01); const d = g.getImageData(0, 0, W, H).data; let lit = 0; for (let i = 0; i < d.length; i += 16) if (d[i] + d[i + 1] + d[i + 2] > 60) lit++; return { len: INTRO_S, words: [...new Set(__texts.map(x => x.t))], litEnd: lit / (d.length / 16) }; })()"
  Check "the sequence is $($intro.len) s (3.5 at most; it was 7.2), and play() runs for INTRO_S" ($intro.len -le 3.5 -and $intro.len -gt 2 -and $pl -match 'const start = performance\.now\(\), length = INTRO_S;')
  Check "no spaced G R E E N on the flag; the words drawn are $(@($intro.words) -join ', ')" (@($intro.words | Where-Object { $_ -match 'G R E E N' }).Count -eq 0 -and @($intro.words) -contains 'PETER')
  Check "the last frame has faded to black ($([math]::Round($intro.litEnd * 100, 1)) % of the keys lit)" ($intro.litEnd -lt 0.05)
  $f = @(); foreach ($tt in 0.3, 0.9, 1.5, 2.1, 2.7, 3.3) { $f += $tt }
  $null = Invoke-DeckJs $page "(() => { const ts = [$($f -join ',')]; const cv = document.createElement('canvas'); cv.width = 3 * 778; cv.height = 2 * 394; const g = cv.getContext('2d'); g.fillStyle = '#333'; g.fillRect(0, 0, cv.width, cv.height); const fr = document.createElement('canvas'); fr.width = W; fr.height = H; ts.forEach((t, i) => { draw(fr.getContext('2d'), t); g.drawImage(fr, (i % 3) * 778 + 5, Math.floor(i / 3) * 394 + 5); }); window.__introPng = cv.toDataURL('image/png'); return 1; })()"
  Save-DataUrlPng (Invoke-DeckJs $page 'window.__introPng') (Join-Path $shots 'd3-test-intro.png')

  Assert-RigFree -Where '6. laps'
  ''; '6. lap times'
  $hand = Invoke-DeckJs $page "[59.9996, 119.9996, 93.8326, 23.4124, 0, -1, NaN].map(v => lapTimeHand(v))"
  Check "by hand (irdash away): $(@($hand) -join ' ')" ((@($hand) -join ' ') -eq "1:00.000 2:00.000 1:33.833 23.412 $([char]0x2013) $([char]0x2013) $([char]0x2013)")
  Check 'raceLap and fmtTime are gone; RACES BEST LAP and the record flash use lapTime' ($pl -notmatch 'const raceLap = ' -and $pl -notmatch 'const fmtTime = ' -and $pl -match 'lapTime\(race\.best\)' -and $pl -match "lapTime\(f\.time\)")
  $sl = Invoke-DeckJs $page '__sd.scriptLog'
  Check "once irdash answered, the add-on asked irdash for format.js ($(@($sl) -join ', ')); it failed here (irdash away) and the fallback holds" (@($sl | Where-Object { $_ -eq 'http://localhost:8199/app/lib/format.js' }).Count -ge 1 -and (Invoke-DeckJs $page '!window.Fmt') -eq $true)
  $fm = Invoke-DeckJs $page "(async () => { __sd.fmtSrc = '$fmtFile'; fmtLoad.at = -1e9; fmtLoad.state = 'none'; loadFmt(); for (let i = 0; i < 40 && !(window.Fmt && Fmt.lap); i++) await __sd.sleep(50); const vs = [59.9996, 119.9996, 93.8326, 23.4124, 0, 3599.9999]; return { ok: !!(window.Fmt && Fmt.lap), same: vs.every(v => lapTime(v) === Fmt.lap(v) && lapTimeHand(v) === Fmt.lap(v)), state: fmtLoad.state }; })()"
  Check "with irdash's format.js loaded, lapTime is Fmt.lap, and the hand-made fallback gives the same text for every case (state $($fm.state))" ($fm.ok -and $fm.same -and $fm.state -eq 'ok')
  $rl = Invoke-DeckJs $page "(() => { Races.s = __fx.races; Races.sel = 'a'; const R = __draw(Races); const r = R.find(q => q.c === 7 && q.r === 0); return r.text; })()"
  Check "the RACES card's best lap of 59.9996 s reads $rl (never 0:60.000)" ($rl -eq '1:00.000')

  Assert-RigFree -Where '7. live keys'
  ''; '7. the live keys VOL -, VOL +, SPOTTER'
  $null = Invoke-DeckJs $page "(async () => { Live.take(JSON.parse(JSON.stringify(__fx.sound))); Live.held = {}; Live.shown = {}; Live.paint(true); return 1; })()"
  $sp = Invoke-DeckJs $page "(() => ({ dn: Live.spec('vol-down'), up: Live.spec('vol-up'), sp: Live.spec('spotter'), keys: [...Live.keys.values()] }))()"
  Check "the six live keys are known (W30-C part 2: TIRES and FAST REPAIR) to the add-on ($($sp.keys -join ', '))" ((($sp.keys | Sort-Object) -join ',') -eq 'repair,spotter,talk,tires,vol-down,vol-up')
  Check "VOL - and VOL + show the game's level ($($sp.dn.count.main) / $($sp.up.count.main)), their own words and glyphs from layout.json" ($sp.dn.count.main -eq '70' -and $sp.up.count.main -eq '70' -and ($sp.up.label -join ' ') -eq 'VOL +' -and $sp.up.glyph -eq 'volup' -and $sp.dn.role -eq 'grey')
  Check "SPOTTER shows its level while on ($($sp.sp.count.main) $($sp.sp.count.unit), $($sp.sp.role))" ($sp.sp.count.main -eq '90' -and $sp.sp.count.unit -eq 'ON' -and $sp.sp.role -eq 'grey')
  Check 'each key got its own picture' ((Invoke-DeckJs $page "!!(__sd.images['k-voldown'] && __sd.images['k-volup'] && __sd.images['k-spotter'])") -eq $true)
  $null = Invoke-DeckJs $page "(async () => { window.__apis.length = 0; await __sd.sleep(900); __sd.pressOpener('volup'); await __sd.sleep(30); __sd.pressOpener('volup'); await __sd.sleep(60); return 1; })()"
  $up = Invoke-DeckJs $page "(() => ({ note: Live.spec('vol-up').count.main, dn: Live.spec('vol-down').count.main, apis: window.__apis.slice(), hdr: __sd.fetchLog.filter(f => /c=sndvol/.test(f.u)).map(f => (f.h && f.h['X-Paddock']) || '') }))()"
  Check "VOL + pressed (twice within 30 ms): the key shows 75 at once on both VOL keys ($($up.note) / $($up.dn))" ($up.note -eq '75' -and $up.dn -eq '75')
  Check "one press reached irdash: /api/do?c=sndvol&a=sim:+5 with X-Paddock ($(@($up.apis) -join ', '))" (@($up.apis | Where-Object { $_ -eq '/api/do?c=sndvol&a=sim%3A%2B5' }).Count -eq 1 -and @($up.apis).Count -eq 1 -and @($up.hdr) -contains '1')
  $null = Invoke-DeckJs $page "(async () => { await __sd.sleep(200); window.__apis.length = 0; __sd.pressOpener('voldown'); await __sd.sleep(200); __sd.pressOpener('voldown'); await __sd.sleep(100); return 1; })()"
  $dn = Invoke-DeckJs $page "(() => ({ note: Live.spec('vol-down').count.main, apis: window.__apis.slice() }))()"
  Check "VOL - tapped twice on purpose (200 ms apart): two steps down, 75 -> 65 ($($dn.note); $(@($dn.apis) -join ', '))" ($dn.note -eq '65' -and @($dn.apis | Where-Object { $_ -eq '/api/do?c=sndvol&a=sim%3A-5' }).Count -eq 2)
  $null = Invoke-DeckJs $page "(async () => { window.__apis.length = 0; __sd.pressOpener('spotter'); await __sd.sleep(300); __sd.pressOpener('spotter'); await __sd.sleep(100); return 1; })()"
  $so = Invoke-DeckJs $page "(() => ({ s: Live.spec('spotter'), apis: window.__apis.slice() }))()"
  Check "SPOTTER pressed (doubled 0.3 s later): MUTED on an amber key at once, one sndmute spotter, and the top screen line says so ($($so.s.count.main), $($so.s.role); $(@($so.apis) -join ', '))" ($so.s.count.main -eq 'MUTED' -and $so.s.role -eq 'amber' -and @($so.apis | Where-Object { $_ -eq '/api/do?c=sndmute&a=spotter' }).Count -eq 1 -and @($so.apis | Where-Object { $_ -match '^/api/keymsg\?key=spotter-tap&text=SPOTTER%20MUTED&kind=ok$' }).Count -eq 1)

  $null = Invoke-DeckJs $page "(async () => { const cv = document.createElement('canvas'); cv.width = 3 * 150; cv.height = 150; const g = cv.getContext('2d'); g.fillStyle = '#333'; g.fillRect(0, 0, cv.width, cv.height); let i = 0; for (const k of ['k-voldown', 'k-volup', 'k-spotter']) { await new Promise(res => { const im = new Image(); im.onload = () => { g.drawImage(im, i * 150 + 6, 6, 138, 138); res(); }; im.src = __sd.images[k]; }); i++; } window.__livePng = cv.toDataURL('image/png'); return 1; })()"
  Save-DataUrlPng (Invoke-DeckJs $page 'window.__livePng') (Join-Path $shots 'd3-test-live-keys.png')
  # the game is not running (a fresh state says so): the VOL keys look dead and a press answers on the top screen instead
  $null = Invoke-DeckJs $page "(async () => { await __sd.sleep(3600); const s = JSON.parse(JSON.stringify(__fx.sound)); s.items[0].live = false; s.age = 1; __sd.fx['/sound'] = s; Live.held = {}; Live.take(s); window.__apis.length = 0; __sd.pressOpener('volup'); await __sd.sleep(150); return 1; })()"
  $dd = Invoke-DeckJs $page "(() => ({ s: Live.spec('vol-up'), apis: window.__apis.slice() }))()"
  Check "the game not running: VOL + is dead ($($dd.s.role)), a press sends no volume step but a refusal line ($(@($dd.apis) -join ', '))" ($dd.s.role -eq 'dead' -and @($dd.apis | Where-Object { $_ -match 'sndvol' }).Count -eq 0 -and @($dd.apis | Where-Object { $_ -match '^/api/keymsg\?key=vol-up&text=GAME%20%C2%B7%20NOT%20RUNNING&kind=no$' }).Count -eq 1)
  # W30-A (findings-pass-26 item 1): the sound state is up to a minute old and says the game is off; the game started since. One press reads
  # the state afresh (once) and acts: the volume step goes out and no refusal line does
  $null = Invoke-DeckJs $page "(async () => { await __sd.sleep(1600); const dead = JSON.parse(JSON.stringify(__fx.sound)); dead.items[0].live = false; dead.age = 1; Live.held = {}; Live.take(dead); __sd.fx['/sound'] = JSON.parse(JSON.stringify(__fx.sound)); window.__apis.length = 0; window.__t0 = __sd.fetchLog.length; __sd.pressOpener('volup'); await __sd.sleep(400); return 1; })()"
  $sd = Invoke-DeckJs $page "(() => ({ s: Live.spec('vol-up'), apis: window.__apis.slice(), reads: __sd.fetchLog.slice(window.__t0).filter(f => /^\/sound\??$/.test(f.u)).length }))()"
  Check "W30-A: a stale-dead VOL + (the game started since): one fresh /sound read ($($sd.reads)), then the step goes out ($(@($sd.apis) -join ', ')) and no refusal line" ($sd.reads -eq 1 -and @($sd.apis | Where-Object { $_ -eq '/api/do?c=sndvol&a=sim%3A%2B5' }).Count -eq 1 -and @($sd.apis | Where-Object { $_ -match 'keymsg' }).Count -eq 0 -and $sd.s.role -ne 'dead')
  # the count face: the small word on top, the big number under it; never the 13 px note. MUTED is one word in the same place, amber
  $cf = Invoke-DeckJs $page "(() => { const o = {}; for (const w of ['vol-down', 'spotter']) { const s = Live.spec(w); o[w] = { note: s.note || '', main: s.count && s.count.main, label: s.label.join(' ') }; } const m = JSON.parse(JSON.stringify(__fx.sound)); m.items[0].mute = true; m.items[1].mute = true; Live.held = {}; Live.take(m); const v = Live.spec('vol-up'), p = Live.spec('spotter'); o.vm = { main: v.count && v.count.main, note: v.note || '', role: v.role }; o.sm = { main: p.count && p.count.main, note: p.note || '', role: p.role }; Live.take(JSON.parse(JSON.stringify(__fx.sound))); return o; })()"
  Check "W30-A: VOL and SPOTTER show the level in the count face, no note ($($cf.'vol-down'.main) under $($cf.'vol-down'.label); $($cf.spotter.main) under $($cf.spotter.label))" ($cf.'vol-down'.main -match '^\d+$' -and $cf.'vol-down'.note -eq '' -and $cf.spotter.main -match '^\d+$' -and $cf.spotter.note -eq '')
  Check "W30-A: muted reads MUTED in the same place on an amber SPOTTER ($($cf.sm.main), $($cf.sm.role)) and on VOL ($($cf.vm.main), $($cf.vm.role)); no note" ($cf.vm.main -eq 'MUTED' -and $cf.sm.main -eq 'MUTED' -and $cf.sm.role -eq 'amber' -and $cf.vm.note -eq '' -and $cf.sm.note -eq '')
  $null = Invoke-DeckJs $page "(async () => { Live.shown = {}; Live.paint(true); await __sd.sleep(50); const cv = document.createElement('canvas'); cv.width = 3 * 150; cv.height = 150; const g = cv.getContext('2d'); g.fillStyle = '#333'; g.fillRect(0, 0, cv.width, cv.height); let i = 0; for (const k of ['k-voldown', 'k-volup', 'k-spotter']) { await new Promise(res => { const im = new Image(); im.onload = () => { g.drawImage(im, i * 150 + 6, 6, 138, 138); res(); }; im.src = __sd.images[k]; }); i++; } window.__livePng2 = cv.toDataURL('image/png'); return 1; })()"
  Save-DataUrlPng (Invoke-DeckJs $page 'window.__livePng2') (Join-Path $shots 'w30a-vol-count-face.png')
  Check 'picture w30a-vol-count-face.png saved (VOL -, VOL +, SPOTTER as count faces)' (Test-Path (Join-Path $shots 'w30a-vol-count-face.png'))
  $null = Invoke-DeckJs $page "(() => { const s = JSON.parse(JSON.stringify(__fx.sound)); s.items[0].live = false; s.age = 600; __sd.fx['/sound'] = s; Live.take(s); return 1; })()"
  Check 'an old state (10 minutes) cannot say the game is off: the key is not dimmed by it' ((Invoke-DeckJs $page "Live.spec('vol-up').role") -ne 'dead')
  # (one call: the add-on's own summary pass, every 5 s, would bring the keys back in between)
  $gr = Invoke-DeckJs $page "(() => { Health.grey = false; Health.failed = 0; Health.tick(false); const one = Health.grey; Health.tick(false); return { one, grey: Health.grey, same: __sd.images['k-volup'] === Health.greyPic('vol-up', Health.greyWord, Live.base('vol-up')), word: Health.greyWord }; })()"
  Check 'one missed tick is not enough to grey the keys' ($gr.one -eq $false)
  Check "irdash away for 2 ticks (D3: was 3): the live keys go grey with RESTARTING or OFFLINE (D4) ($($gr.grey), $($gr.same), $($gr.word))" ($gr.grey -eq $true -and $gr.same -eq $true -and $gr.word -match '^(RESTARTING|OFFLINE)$')
  $null = Invoke-DeckJs $page "(() => { Health.tick(true); return 1; })()"

  Assert-RigFree -Where '8. OFFICIAL countdown'
  ''; '8. D5 (findings-pass-3 item 2): the race countdown is on the OFFICIAL key in HOME''s form; AI RACE is plain; DRIVE stays the key exe'
  $rc = Invoke-DeckJs $page "(() => { const o = Official, at = ms => new Date(Date.now() + ms).toISOString(), out = {}; const pic = n => { o.keyIcon(true); return { note: o.note(), same: __sd.images['k-official'] === KEYART.keyPng(Object.assign({}, o.openerSpec('k-official'), { note: '', noteColor: '', count: officialCount(n) })) }; }; o.driving = false; o.pick = { mode: 'race', raceAt: at(14 * 60000 + 59000) }; out.big = pic('14 MIN'); o.pick = { mode: 'race', raceAt: at(295500) }; out.small = pic('4:55'); o.driving = true; out.car = pic('4 MIN'); o.driving = false; o.pick = { mode: 'race', raceAt: at(75 * 60000) }; out.far = pic(''); o.pick = { mode: 'again' }; out.none = pic(''); return out; })()"
  Check "OFFICIAL 14:59 before the race reads $($rc.big.note) (HOME's form: whole minutes above ten)" ($rc.big.note -eq '14 MIN' -and $rc.big.same) ($rc.big | ConvertTo-Json -Compress)
  Check "... under ten minutes $($rc.small.note); in the car whole minutes only ($($rc.car.note))" ($rc.small.note -eq '4:55' -and $rc.small.same -and $rc.car.note -eq '4 MIN' -and $rc.car.same) ($rc | ConvertTo-Json -Compress)
  # D7 (findings-pass-5 item 6): the deck flips from minutes to m:ss at the same second as HOME's hero (Fmt.left: above 600 s whole minutes cut)
  $fl = Invoke-DeckJs $page "(() => { const ss = [1, 59, 60, 299, 300, 599, 600, 601, 659, 660, 3599]; return { fmt: !!(window.Fmt && Fmt.left), pairs: ss.map(s => [s, officialLeft(s * 1000 + 999, false), window.Fmt && Fmt.left ? Fmt.left(s).text : '']) }; })()"
  Check "D7: OFFICIAL's countdown is HOME's form at every second I tried (601 s is 10 MIN, 600 s is 10:00; $(@($fl.pairs | Where-Object { $_[0] -in 600, 601 } | ForEach-Object { $_[1] }) -join ', '))" ($fl.fmt -and @($fl.pairs | Where-Object { $_[1] -ne $_[2] }).Count -eq 0 -and (@($fl.pairs | Where-Object { $_[0] -eq 601 } | ForEach-Object { $_[1] })[0] -eq '10 MIN') -and (@($fl.pairs | Where-Object { $_[0] -eq 600 } | ForEach-Object { $_[1] })[0] -eq '10:00'))
  Check 'an hour and more away, or no race picked: the plain OFFICIAL key' ($rc.far.note -eq '' -and $rc.far.same -and $rc.none.note -eq '' -and $rc.none.same)
  # W49 (findings-pass-39 item 2): irdash's /official/race says over: the key says NEW SEASON while no race of his is within the hour
  $ns = Invoke-DeckJs $page "(() => { const o = Official, at = ms => new Date(Date.now() + ms).toISOString(), out = {}; const pic = spec => { o.keyIcon(true); return { note: o.note(), same: __sd.images['k-official'] === KEYART.keyPng(Object.assign({}, o.openerSpec('k-official'), { note: '', noteColor: '' }, spec)) }; }; o.driving = false; o.over = true; o.pick = { mode: 'again' }; out.none = pic({ label: ['NEW', 'SEASON'] }); o.pick = { mode: 'race', raceAt: at(75 * 60000) }; out.far = pic({ label: ['NEW', 'SEASON'] }); o.pick = { mode: 'race', raceAt: at(14 * 60000 + 59000) }; out.soon = pic({ count: officialCount('14 MIN') }); o.over = false; o.pick = { mode: 'again' }; out.back = pic({ count: null }); return out; })()"
  Check "W49: the season over, no race within the hour (none picked, or 75 min away): the OFFICIAL key says NEW SEASON ($($ns | ConvertTo-Json -Compress))" ($ns.none.same -and $ns.none.note -eq '' -and $ns.far.same)
  Check 'W49: a race of his within the hour still shows its countdown (14 MIN), not NEW SEASON; not over: the plain OFFICIAL key' ($ns.soon.same -and $ns.soon.note -eq '14 MIN' -and $ns.back.same)
  $plugW49 = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'))
  Check 'W49: with no race within the hour the key asks irdash''s /official/race for over every 5 minutes (not every tick); NEW, SEASON fit the key (8 characters a line)' ($plugW49 -match "if \(performance\.now\(\) - this\.overAskedAt > 300000\)" -and $plugW49 -match "this\.over = !!\(j && j\.over\)" -and $plugW49 -match "label: \['NEW', 'SEASON'\]")
  $ai = Invoke-DeckJs $page "(() => { const m = MyDrive; m.m = m.m || { ready: true }; m.m.aiStatus = ''; m.keyIcon(true); return { same: __sd.images['k-mydrive'] === KEYART.keyPng(Object.assign({}, m.openerSpec('k-mydrive'), { note: '', noteColor: '' })), gone: typeof m.raceNote === 'undefined' }; })()"
  Check 'AI RACE is the plain key again (no countdown, no raceNote)' ($ai.same -and $ai.gone)
  $null = Invoke-DeckJs $page "(async () => { window.__apis.length = 0; Official.openedAt = 0; __sd.pressOpener('official'); await __sd.sleep(250); __sd.pressOpener('official'); await __sd.sleep(250); return 1; })()"
  $op = @(Invoke-DeckJs $page 'window.__apis.slice()')
  Check "a press (doubled 0.25 s later) runs the same key exe once, through irdash: $($op -join ', ')" (@($op | Where-Object { $_ -eq '/api/do?c=key&a=official' }).Count -eq 1 -and $op.Count -eq 1)
  $lay = Get-Content (Join-Path $root 'deck\layout.json') -Raw | ConvertFrom-Json
  Check 'layout.json: OFFICIAL is the add-on key (screen official) and its exe stays in keys.map (phoneOnly official)' ((($lay.pages.MAIN | Where-Object { $_.label[0] -eq 'OFFICIAL' }).action.screen) -eq 'official' -and @($lay.phoneOnly | Where-Object { $_.exe -eq 'official' -and $_.args -eq 'official' }).Count -eq 1)
  Check 'DRIVE is the plain key exe (smart), not an add-on key: it works while irdash restarts' ((($lay.pages.MAIN | Where-Object { $_.label[0] -eq 'DRIVE' }).action.exe) -eq 'smart' -and [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html')) -notmatch "drive: \{ drive: true")

  Assert-RigFree -Where '9. TALK'
  ''; '9. W15-B (findings-pass-13 item 4): TALK is a live key from irdash /api/voice'
  # the state words, each from a fixture /api/voice answer read the add-on's own way (Talk.fetch)
  $tw = Invoke-DeckJs $page "(async () => { const out = {}; for (const s of ['ready', 'listening', 'thinking', 'key', 'confirm', 'done', 'failed', 'off']) { __sd.fx['/api/voice'] = { state: s, heard: '', plan: '', say: '', provider: 'openai' }; await Talk.fetch(); const p = Live.spec('talk'); out[s] = { w: p.label.join(' ') + (p.count ? ' ' + p.count.main : ''), role: p.role, glyph: p.glyph }; } __sd.fx['/api/voice'] = { state: 'ready', heard: '', plan: '', say: '', provider: 'openai' }; await Talk.fetch(); return out; })()"
  Check "ready: TALK with the mic, the dark key of layout.json ($($tw.ready.w), $($tw.ready.role), $($tw.ready.glyph))" ($tw.ready.w -eq 'TALK' -and $tw.ready.role -eq 'white' -and $tw.ready.glyph -eq 'mic')
  Check "listening: LISTENING 10 in red words ($($tw.listening.w), $($tw.listening.role))" ($tw.listening.w -eq 'LISTENING 10' -and $tw.listening.role -eq 'listen')
  Check "thinking: THINKING ($($tw.thinking.w)); key: KEY NEEDED on amber ($($tw.key.w), $($tw.key.role))" ($tw.thinking.w -eq 'THINKING' -and $tw.key.w -eq 'KEY NEEDED' -and $tw.key.role -eq 'amber')
  Check "back to TALK otherwise (done $($tw.done.w), off $($tw.off.w))" (@('done', 'off' | Where-Object { $tw.$_.w -ne 'TALK' -or $tw.$_.role -ne 'white' }).Count -eq 0)
  # W16-A: confirm shows CANCEL on the amber role (a press cancels the waiting plan), failed shows TRY AGAIN on the dark key
  Check "confirm: CANCEL on amber ($($tw.confirm.w), $($tw.confirm.role)); failed: TRY AGAIN ($($tw.failed.w), $($tw.failed.role))" ($tw.confirm.w -eq ('CANCEL ' + [char]0xB7 + ' 3') -and $tw.confirm.role -eq 'amber' -and $tw.failed.w -eq 'TRY AGAIN' -and $tw.failed.role -eq 'white')
  $cp = Invoke-DeckJs $page "(async () => { __sd.fx['/api/voice'] = { state: 'confirm', heard: '', plan: '', say: '', provider: 'openai' }; Talk.st = ''; await Talk.fetch(); Live.shown = {}; Live.paint(true); const url = __sd.images['k-talk']; __sd.fx['/api/voice'] = { state: 'ready', heard: '', plan: '', say: '', provider: 'openai' }; await Talk.fetch(); return { url, same: url === KEYART.keyPng(Object.assign(Live.spec('talk'), { label: ['CANCEL \u00b7 3'], role: 'amber' })) }; })()"
  Save-DataUrlPng $cp.url (Join-Path $shots 'deck-talk-cancel.png')
  Check 'picture deck-talk-cancel.png saved (the key reading CANCEL)' ($cp.url -and (Test-Path (Join-Path $shots 'deck-talk-cancel.png')))
  # W21-B: STARTING (irdash says "starting", or the key's own 0.5 s after a press) on the dark key, no countdown; then LISTENING 10 (below)
  $sg = Invoke-DeckJs $page "(async () => { __sd.fx['/api/voice'] = { state: 'starting', heard: '', plan: '', say: '', provider: 'openai' }; Talk.st = ''; Talk.pressAt = -1e9; await Talk.fetch(); const a = Live.spec('talk'); Live.shown = {}; Live.paint(true); const url = __sd.images['k-talk']; const same = url === KEYART.keyPng(a); __sd.fx['/api/voice'] = { state: 'ready', heard: '', plan: '', say: '', provider: 'openai' }; await Talk.fetch(); return { w: a.label.join(' '), role: a.role, count: !!a.count, url, same }; })()"
  Save-DataUrlPng $sg.url (Join-Path $shots 'deck-talk-starting.png')
  Check "irdash says starting: the key reads $($sg.w) on the dark key ($($sg.role)), no countdown; picture deck-talk-starting.png saved" ($sg.w -eq 'STARTING' -and $sg.role -eq 'white' -and -not $sg.count -and $sg.same -and (Test-Path (Join-Path $shots 'deck-talk-starting.png')))
  # W16-A: the pretend irdash answers like the real gate: GET /api/voice is 403 without X-Paddock, 200 with it
  $gt = Invoke-DeckJs $page "(async () => { const a = await fetch('http://localhost:8199/api/voice'); const b = await fetch('http://localhost:8199/api/voice', { headers: { 'X-Paddock': PADDOCK_SECRET } }); return { a: a.status, b: b.status }; })()"
  Check "pretend gate: GET /api/voice without the header $($gt.a), with it $($gt.b)" ($gt.a -eq 403 -and $gt.b -eq 200)
  Check 'the red is the add-on''s listen role: red words on the dark key, not a red fill (red fills are for keys that end something)' ((Invoke-DeckJs $page "KEYART.ROLE.listen.join(',')") -eq "$((Invoke-DeckJs $page 'KEYART.C.key')),$((Invoke-DeckJs $page 'KEYART.C.redSoft'))")
  # the seconds: counted on the key from the moment listening started, 10 s cap (voice.cs stops there)
  $cd = Invoke-DeckJs $page "(async () => { __sd.fx['/api/voice'] = { state: 'listening', heard: '', plan: '', say: '', provider: 'openai' }; Talk.st = ''; await Talk.fetch(); const at = ms => { Talk.since = performance.now() - ms; return Live.spec('talk').count.main; }; return { s0: at(0), s1: at(1100), s3: at(3200), s9: at(9500), s30: at(30000) }; })()"
  Check "the seconds count down from the start: 10, 9 after 1.1 s, 7 after 3.2 s, 1 at 9.5 s, never 0 or past the cap ($($cd.s0) $($cd.s1) $($cd.s3) $($cd.s9) $($cd.s30))" ($cd.s0 -eq '10' -and $cd.s1 -eq '9' -and $cd.s3 -eq '7' -and $cd.s9 -eq '1' -and $cd.s30 -eq '1')
  # the picture: LISTENING 7 as the deck gets it (the key's own setImage), and how much of it is red
  $pic = Invoke-DeckJs $page "(async () => { Talk.since = performance.now() - 3200; Live.shown = {}; Live.paint(true); const url = __sd.images['k-talk'], same = url === KEYART.keyPng(Live.spec('talk')); const im = new Image(); await new Promise(r => { im.onload = r; im.src = url; }); const c = document.createElement('canvas'); c.width = im.width; c.height = im.height; const g = c.getContext('2d'); g.drawImage(im, 0, 0); const d = g.getImageData(0, 0, c.width, c.height).data; let red = 0, gold = 0; for (let i = 0; i < d.length; i += 4) { if (d[i] > 200 && d[i + 1] < 150 && d[i + 2] < 150) red++; if (d[i] > 150 && d[i + 1] > 120 && d[i + 2] < 100) gold++; } return { url, same, red, w: c.width }; })()"
  Save-DataUrlPng $pic.url (Join-Path $shots 'deck-talk-live.png')
  Check "the deck got the LISTENING 7 picture ($($pic.w) px, $($pic.red) red pixels), saved as deck-talk-live.png" ($pic.same -and $pic.red -gt 300 -and $pic.w -eq 144 -and (Test-Path (Join-Path $shots 'deck-talk-live.png')))
  # a press: the exe key's own call, once for a doubled press (1.5 s floor), the answer's state shows at once
  $pr = Invoke-DeckJs $page "(async () => { const v = s => ({ state: s, heard: '', plan: '', say: '', provider: 'openai' }); __sd.fx['/api/voice'] = v('ready'); await Talk.fetch(); await __sd.sleep(1600); __sd.fx['/api/voice'] = v('starting'); __sd.apiReply = p => /c=talk/.test(p) ? JSON.stringify({ ok: true, say: 'STARTING', voice: v('starting') }) : 'ok'; window.__apis.length = 0; const t0 = __sd.fetchLog.length; __sd.pressOpener('talk'); await __sd.sleep(150); const w0 = Live.spec('talk').label.join(' '); __sd.fx['/api/voice'] = v('listening'); await __sd.sleep(450); const w = Live.spec('talk'); await __sd.sleep(100); __sd.pressOpener('talk'); await __sd.sleep(700); __sd.pressOpener('talk'); await __sd.sleep(150); __sd.fx['/api/voice'] = v('thinking'); await __sd.sleep(800); const th = Live.spec('talk').label.join(' '); __sd.fx['/api/voice'] = v('ready'); await __sd.sleep(800); const back = Live.spec('talk').label.join(' '); const hdr = __sd.fetchLog.slice(t0).filter(f => /c=talk/.test(f.u)).map(f => (f.h && f.h['X-Paddock']) || ''); __sd.apiReply = null; return { w0, apis: window.__apis.slice(), w: w.label.join(' ') + ' ' + (w.count ? w.count.main : ''), th, back, hdr }; })()"
  Check "TALK pressed three times in 1 s: one /api/do?c=talk&a=toggle with X-Paddock ($(@($pr.apis) -join ', '))" (@($pr.apis | Where-Object { $_ -eq '/api/do?c=talk&a=toggle' }).Count -eq 1 -and @($pr.apis).Count -eq 1 -and @($pr.hdr) -contains '1')
  Check "the key follows irdash: $($pr.w0) at the press, $($pr.w) once irdash says listening, then $($pr.th), then $($pr.back)" ($pr.w0 -eq 'STARTING' -and $pr.w -match '^LISTENING (10|9)$' -and $pr.th -eq 'THINKING' -and $pr.back -eq 'TALK')
  $ky = Invoke-DeckJs $page "(async () => { const v = s => ({ state: s, heard: '', plan: '', say: '', provider: 'none' }); await __sd.sleep(1600); __sd.fx['/api/voice'] = v('key'); __sd.apiReply = p => /c=talk/.test(p) ? JSON.stringify({ ok: false, say: 'VOICE · KEY NEEDED', voice: v('key') }) : 'ok'; __sd.pressOpener('talk'); await __sd.sleep(200); const s = Live.spec('talk'); __sd.apiReply = null; return { w: s.label.join(' '), role: s.role }; })()"
  Check "no voice key: a press answers KEY NEEDED and the key turns amber ($($ky.w), $($ky.role))" ($ky.w -eq 'KEY NEEDED' -and $ky.role -eq 'amber')
  # irdash away: a press fails quietly and the key reads TALK; grey (like every live key) with the TALK label kept
  $aw = Invoke-DeckJs $page "(async () => { await __sd.sleep(1600); const of = window.fetch; window.fetch = (u, o) => /localhost:8199\/api\//.test(String(u)) ? Promise.reject(new TypeError('Failed to fetch')) : of(u, o); let err = ''; try { __sd.pressOpener('talk'); await __sd.sleep(200); } catch (e) { err = String(e); } window.fetch = of; const s = Live.spec('talk'); return { w: s.label.join(' '), role: s.role, err, grey: Health.greyPic('talk', 'OFFLINE', Live.base('talk')) === KEYART.keyPng(Object.assign({}, Live.base('talk'), { role: 'dead', note: 'OFFLINE', noteColor: 'faint', dot: null })), base: Live.base('talk').label.join(' ') }; })()"
  Check "irdash away: a press does nothing harmful and the key reads $($aw.w) ($($aw.role)); its grey picture keeps the word $($aw.base)" ($aw.w -eq 'TALK' -and $aw.role -eq 'white' -and $aw.err -eq '' -and $aw.grey -and $aw.base -eq 'TALK')
  # the request budget: idle, /api/voice is asked once a minute at most (the summary pass), never every 5 s
  $ib = Invoke-DeckJs $page "(async () => { __sd.fx['/api/voice'] = { state: 'ready', heard: '', plan: '', say: '', provider: 'openai' }; await Talk.fetch(); await __sd.sleep(1200); const t = performance.now(); await __sd.sleep(6000); return __sd.fetchLog.filter(f => f.u === '/api/voice' && f.t >= t).length; })()"
  Check "idle for 6 s (a summary pass in it): /api/voice asked $ib times (once a minute at most)" ($ib -eq 0)
  # W24-A: a refusal (409) or a dead irdash clears what a press showed early: VOL and SPOTTER go back to the last real level, no ON after a refusal;
  # SPOTTER's ON / OFF word goes to the top screen after the command's answer and only when it worked
  Assert-RigFree -Where '9b. W24-A held states'
  $hd = Invoke-DeckJs $page "(async () => { await __sd.sleep(1600); await Live.fetch(true); const o = {}; const note = w => { const s = Live.spec(w); return s.count ? s.count.main + (s.count.unit ? ' ' + s.count.unit : '') : (s.note || ''); }; const km = () => window.__apis.filter(p => /keymsg/.test(p)).length;
    o.base = note('vol-up') + '|' + note('spotter');
    __sd.cfg.apiMs = 300; __sd.apiStatus = p => /c=sndvol|c=sndmute/.test(p) ? 409 : 200; window.__apis.length = 0;
    __sd.pressOpener('volup'); await __sd.sleep(100); o.volEarly = note('vol-up'); await __sd.sleep(500); o.vol409 = note('vol-up');
    await __sd.sleep(1600); __sd.pressOpener('spotter'); await __sd.sleep(60); o.spEarly = note('spotter'); await __sd.sleep(500); o.sp409 = note('spotter'); o.km409 = km();
    __sd.apiStatus = null; await __sd.sleep(1600); window.__apis.length = 0; __sd.pressOpener('spotter'); await __sd.sleep(60); o.kmEarly = km(); await __sd.sleep(800); o.spOk = note('spotter'); o.kmOk = km(); o.order = window.__apis.map(p => /c=sndmute/.test(p) ? 'do' : /keymsg/.test(p) ? 'msg' : '').filter(Boolean).join(',');
    await Live.fetch(true); await __sd.sleep(1600);
    const of = window.fetch; window.fetch = (u, p) => /localhost:8199\/api\//.test(String(u)) ? Promise.reject(new TypeError('Failed to fetch')) : of(u, p); __sd.pressOpener('volup'); await __sd.sleep(300); window.fetch = of; o.volDead = note('vol-up');
    await __sd.sleep(1600); __sd.apiStatus = p => 409; Overlays.o = { onCount: 1, widgets: [{ id: 'wx', name: 'WX', known: true, on: false }], presets: [], saveTo: 'race', running: true, delta: { on: false, ref: 'pb' }, driving: false }; Overlays.held = {}; await Overlays.act({ act: 'ovtoggle', arg: 'wx' }); o.ov409 = Object.keys(Overlays.held).length;
    Friends.g = { drivers: [], carList: [], trackList: [], car: { key: 'a', name: 'A' }, track: { key: 'b', name: 'B' }, driverId: 'guest', driver: 'Guest', wheel: 'light', line: false, coach: false, board: false }; Friends.local = {}; await Friends.act({ act: 'line', arg: '' }); o.fr409 = Object.keys(Friends.local).length;
    __sd.apiStatus = null; __sd.cfg.apiMs = 15; return JSON.stringify(o); })()"
  $hdo = $hd | ConvertFrom-Json
  Check "the last real levels are VOL $($hdo.base)" ($hdo.base -eq '70|90 ON')
  Check "VOL: the level shows at once ($($hdo.volEarly)), a 409 puts the real one back ($($hdo.vol409)), a dead irdash too ($($hdo.volDead))" ($hdo.volEarly -eq '75' -and $hdo.vol409 -eq '70' -and $hdo.volDead -eq '70')
  Check "SPOTTER: MUTED shows at once ($($hdo.spEarly)), a 409 puts 90 ON back ($($hdo.sp409)) and no top-screen word goes out ($($hdo.km409))" ($hdo.spEarly -eq 'MUTED' -and $hdo.sp409 -eq '90 ON' -and $hdo.km409 -eq 0)
  Check "SPOTTER works: no word before the answer ($($hdo.kmEarly)), one after it ($($hdo.kmOk)), in the order $($hdo.order)" ($hdo.kmEarly -eq 0 -and $hdo.kmOk -eq 1 -and $hdo.order -eq 'do,msg' -and $hdo.spOk -eq 'MUTED')
  Check "OVERLAYS and FRIENDS drop their shown press after a 409 (held $($hdo.ov409), local $($hdo.fr409))" ($hdo.ov409 -eq 0 -and $hdo.fr409 -eq 0)
  $pl2 = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'))
  Check 'the RACES words are labels: TALK / SHARED, SHARE / TALK, MIC MUTED, FILMED (no COMMENT., SHARE COMMENTARY, MUTED?, EVERY DRIVE IS FILMED)' ($pl2 -match "'TALK', 'SHARED'" -and $pl2 -match "'SHARE', 'TALK', 'sharetalk'" -and $pl2 -match "'MIC MUTED'" -and $pl2 -match "'FILMED'" -and $pl2 -notmatch "'COMMENT\.'|'COMMENTARY'|MUTED\?|EVERY DRIVE IS FILMED")

  # W30-C part 2: TIRES and FAST REPAIR are live keys with a lit state from /deck/summary's pit part
  Assert-RigFree -Where '9c. W30-C pit keys'
  ''; '9c. W30-C part 2: TIRES and FAST REPAIR (dim out of the car, plain when not asked for, lit green ON when asked for)'
  $pf = Invoke-DeckJs $page "(() => { const o = {}; const f = (p, w) => { Live.pit = p; Live.held = {}; const s = Live.spec(w); return s.role + '|' + (s.note || '') + '|' + s.label.join(' '); };
    o.out = [f(null, 'tires'), f(null, 'repair')]; o.off = [f({ tires: false, fr: false, fuel: false, onRoad: false }, 'tires'), f({ tires: false, fr: false, fuel: false, onRoad: false }, 'repair')];
    o.on = [f({ tires: true, fr: false, fuel: false, onRoad: false }, 'tires'), f({ tires: true, fr: false, fuel: false, onRoad: false }, 'repair')]; o.fr = [f({ tires: false, fr: true, fuel: false, onRoad: true }, 'tires'), f({ tires: false, fr: true, fuel: false, onRoad: true }, 'repair')];
    return o; })()"
  Check "out of the car: both keys are the bare dim picture with their word ($($pf.out -join ', '))" ($pf.out[0] -eq 'dead||TIRES' -and $pf.out[1] -eq 'dead||FAST REPAIR')
  Check "not asked for: the plain keys, no ON ($($pf.off -join ', '))" ($pf.off[0] -eq 'white||TIRES' -and $pf.off[1] -eq 'white||FAST REPAIR')
  Check "asked for: lit green with ON, each key on its own flag ($($pf.on -join ', ') / $($pf.fr -join ', '); on the pit road the state stays)" ($pf.on[0] -eq 'green|ON|TIRES' -and $pf.on[1] -eq 'white||FAST REPAIR' -and $pf.fr[0] -eq 'white||TIRES' -and $pf.fr[1] -eq 'green|ON|FAST REPAIR')
  # the press: the same call as the key exe, flips at once, asks the summary now, the real state takes over; a doubled press is one
  $pp = Invoke-DeckJs $page "(async () => { await __sd.sleep(1600); const o = {}; const pit = (t, r, n) => ({ tires: t, fr: r, fuel: false, onRoad: !!n });
    __sd.fx['/pit'] = pit(false, false); Live.pit = pit(false, false); Live.held = {}; Live.paint(true); window.__apis.length = 0; const t0 = __sd.fetchLog.length;
    __sd.pressOpener('tires'); await __sd.sleep(40); o.early = Live.spec('tires').role; __sd.pressOpener('tires'); await __sd.sleep(30);
    __sd.fx['/pit'] = pit(true, false); await __sd.sleep(900);
    o.apis = window.__apis.filter(p => /c=key/.test(p)); o.hdr = __sd.fetchLog.slice(t0).filter(f => /c=key/.test(f.u)).map(f => (f.h && f.h['X-Paddock']) || '');
    o.sums = __sd.fetchLog.slice(t0).filter(f => /^[/]deck[/]summary/.test(f.u)).length; o.real = Live.pit && Live.pit.tires; o.after = Live.spec('tires').role; o.held = Object.keys(Live.held).length;
    return o; })()"
  Check "TIRES pressed (doubled 30 ms later): lit at once ($($pp.early)), one /api/do?c=key&a=pit-tires with X-Paddock ($(@($pp.apis) -join ', ')), the summary asked now ($($pp.sums)), the real flag takes over ($($pp.after))" ($pp.early -eq 'green' -and @($pp.apis).Count -eq 1 -and @($pp.apis)[0] -eq '/api/do?c=key&a=pit-tires' -and @($pp.hdr) -contains '1' -and $pp.sums -ge 1 -and $pp.real -eq $true -and $pp.after -eq 'green')
  # a 409 or a dead irdash puts the last real state back and the top screen says why
  $p4 = Invoke-DeckJs $page "(async () => { await __sd.sleep(1600); const o = {}; const pit = { tires: false, fr: false, fuel: false, onRoad: false };
    __sd.fx['/pit'] = pit; Live.pit = pit; Live.held = {}; Live.paint(true); __sd.cfg.apiMs = 300; __sd.apiStatus = p => /c=key/.test(p) ? 409 : 200; window.__apis.length = 0;
    __sd.pressOpener('repair'); await __sd.sleep(100); o.early = Live.spec('repair').role; await __sd.sleep(900); o.back = Live.spec('repair').role; o.msg = window.__apis.filter(p => /keymsg/.test(p));
    __sd.apiStatus = null; await __sd.sleep(1600); window.__apis.length = 0;
    const of = window.fetch; window.fetch = (u, p) => /localhost:8199\/api\//.test(String(u)) ? Promise.reject(new TypeError('Failed to fetch')) : of(u, p); __sd.pressOpener('repair'); await __sd.sleep(400); window.fetch = of; o.dead = Live.spec('repair').role;
    __sd.cfg.apiMs = 15; return o; })()"
  Check "FAST REPAIR refused (409): lit at once ($($p4.early)), the last real state back ($($p4.back)), and the top screen says NOT NOW ($(@($p4.msg) -join ', ')); a dead irdash puts it back too ($($p4.dead))" ($p4.early -eq 'green' -and $p4.back -eq 'white' -and @($p4.msg).Count -eq 1 -and @($p4.msg)[0] -match 'key=pit-fr&text=NOT%20NOW&kind=no' -and $p4.dead -eq 'white')
  # out of the car: nothing is sent, the top screen says NOT IN THE CAR
  $p5 = Invoke-DeckJs $page "(async () => { await __sd.sleep(1600); __sd.fx['/pit'] = null; Live.pit = null; Live.held = {}; window.__apis.length = 0; __sd.pressOpener('tires'); await __sd.sleep(250); return { apis: window.__apis.slice(), role: Live.spec('tires').role }; })()"
  Check "out of the car: no pit command goes out and the top screen says NOT IN THE CAR ($(@($p5.apis) -join ', '))" (@($p5.apis | Where-Object { $_ -match 'c=key' }).Count -eq 0 -and @($p5.apis | Where-Object { $_ -match '^/api/keymsg\?key=pit-tires&text=NOT%20IN%20THE%20CAR&kind=no$' }).Count -eq 1 -and $p5.role -eq 'dead')
  $null = Invoke-DeckJs $page "(async () => { const pits = [null, { tires: false, fr: false, fuel: false, onRoad: false }, { tires: true, fr: true, fuel: false, onRoad: false }]; const cv = document.createElement('canvas'); cv.width = 6 * 150; cv.height = 150; const g = cv.getContext('2d'); g.fillStyle = '#333'; g.fillRect(0, 0, cv.width, cv.height); let i = 0;
    for (const p of pits) { Live.pit = p; Live.held = {}; Live.shown = {}; Live.paint(true); await __sd.sleep(60); for (const k of ['k-tires', 'k-repair']) { await new Promise(res => { const im = new Image(); im.onload = () => { g.drawImage(im, i * 150 + 6, 6, 138, 138); res(); }; im.src = __sd.images[k]; }); i++; } }
    window.__pitPng = cv.toDataURL('image/png'); Live.pit = null; return 1; })()"
  Save-DataUrlPng (Invoke-DeckJs $page 'window.__pitPng') (Join-Path $shots 'w30c-pit-keys.png')
  Check 'picture w30c-pit-keys.png saved (TIRES and FAST REPAIR: out of the car dim, not asked for, both lit green ON)' (Test-Path (Join-Path $shots 'w30c-pit-keys.png'))

  # W17-A (findings-pass-15 section 1): the deck's other screens speak one vocabulary
  Assert-RigFree -Where '10. W17-A words'
  ''; '10. W17-A: no question mark or arrow on a key, SOUND offline = offWords(), AC ON is a toggle, the select keys'
  $pl10 = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'))
  $dotc = [string][char]0xB7
  # every add(c, r, w, h, 'WORD', 'SUB', ...) call with literal words: the word and the sub
  $lits = @([regex]::Matches($pl10, "\badd\(\s*[^,()]+,\s*[^,()]+,\s*[^,()]+,\s*[^,()]+,\s*'([^'\r\n]*)'(?:\s*,\s*'([^'\r\n]*)')?") | ForEach-Object { $_.Groups[1].Value; $_.Groups[2].Value } | Where-Object { $_ })
  # the REPLAY step glyphs (triangles, a bar and a triangle) are the only arrows a key may hold; an arrow (U+2190-2193) never
  $tri = '[' + [char]0x25C0 + [char]0x25B6 + ']'
  $arr = '[' + [char]0x2190 + '-' + [char]0x2193 + ']'
  $bad = @($lits | Where-Object { $_ -match '\?' -or $_ -match $arr -or ($_ -match $tri -and $_ -notmatch ('^(' + $tri + '+ ?)?(LAP|FRAME|[0-9A-Z ]*)?( ?' + $tri + '+)?$')) })
  Check "no key word or sub holds a question mark or an arrow ($(@($lits).Count) literal words read)" (@($lits).Count -gt 150 -and $bad.Count -eq 0) ($bad -join ' | ')
  $subs = @("KIDS $dotc THEN HOME", 'START TO CAR', 'LAST INCIDENT', "WATCH $dotc IRACING", 'AC OFFLINE', 'AC READING', 'PAIR AC', "PAUSED $dotc 1 H", 'ENDS TALK', "LINK $dotc PAGE", 'MIDDLE SCREEN', "NONE $dotc ALL", "PRACTICE $dotc QUALI")
  $miss = @($subs | Where-Object { -not $pl10.Contains("'" + $_) })
  Check 'the words of the table are in plugin.html' ($miss.Count -eq 0) ($miss -join ' | ')
  $oldw = @('UNLOCK: KIDS THEN HOME', 'AC NOT CONNECTED', 'READING THE AC', 'CONNECT AC ONCE', 'PAUSED 1 HOUR', 'ENDS AND MIXES', 'LINK ON THE PAGE', 'ON MIDDLE SCREEN', 'TRY ALL SESSIONS', 'PRACTICE, QUALI', 'OFF IN IRACING', 'REPLAY TAB', "'MY LAST INCIDENT'", 'Fix: not while driving', "'Spotter on'", "'Spotter off'", 'TICKED', 'SHARE SELECTED', 'DELETE SELECTED', "'SELECT ALL'") | Where-Object { $pl10.Contains($_) }
  Check 'the old words are gone' (@($oldw).Count -eq 0) (@($oldw) -join ' | ')
  Check 'the toasts are labels: NOT WHILE DRIVING, SPOTTER MUTED, SPOTTER ON' ($pl10.Contains("'NOT WHILE DRIVING'") -and $pl10.Contains("'SPOTTER MUTED' : 'SPOTTER ON'"))
  Check 'DAMAGE says OFF / ON, then NOT SET when the state was not set' ($pl10.Contains("' $dotc NOT SET'"))
  $dw = Invoke-DeckJs $page "(() => { Sound.s = { ready: false, off: true }; const R = __draw(Sound); const o = offWords(); return { t: R[0].text, s: R[0].sub, wt: o.text, ws: o.sub }; })()"
  Check "SOUND under a dead irdash says what RACES and AC say: offWords() ($($dw.t) / $($dw.s))" ($dw.t -eq $dw.wt -and $dw.s -eq $dw.ws -and $dw.t -match '^PADDOCK (RESTARTING|OFFLINE)$')
  $acon = Invoke-DeckJs $page "(() => { const f = Object.assign({}, __fx.ac, { connected: true, read: true, on: true }); Ac.s = f; const R = __draw(Ac); const r = R.find(x => x.c === 0 && x.r === 0); return { t: r.text, st: r.style }; })()"
  Check "AC ON takes the toggle look (on), never green ($($acon.t) $($acon.st))" ($acon.t -eq 'AC ON' -and $acon.st -eq 'on')
  $sel = Invoke-DeckJs $page "(() => { Races.s = __fx.races; Races.sel = null; Races.msg = null; Races.selecting = true; const out = {}; for (const n of [0, 2]) { Races.ticks.clear(); for (let i = 0; i < n; i++) Races.ticks.add('t' + i); const R = __draw(Races); out['n' + n] = R.filter(x => x.r === 2 || x.r === 3).map(x => x.text).join('|'); } Races.selecting = false; Races.ticks.clear(); return out; })()"
  Check "the select keys say what the page says: n PICKED, SHARE n, DELETE n, ALL SHARED ($($sel.n2))" ($sel.n2 -match '2 PICKED' -and $sel.n2 -match 'SHARE 2' -and $sel.n2 -match 'DELETE 2' -and $sel.n2 -match 'ALL SHARED' -and $sel.n0 -match '0 PICKED' -and $sel.n0 -match '(^|\|)SHARE(\||$)')

  # ================= 11. W30-A (findings-pass-26 items 5, 7, 9, 11, 12): behaviour of the screens, run in the page =================
  Assert-RigFree -Where '11. W30-A behaviour'
  ''; '11. W30-A: steppers, dim keys, the deaf time, FRIENDS MORE and a steady lit state'
  $null = Invoke-DeckJs $page "(() => { window.__apis.length = 0; switchedAt = -1e9; __sd.fx['/ac'] = __fx.ac; Ac.s = __fx.ac; Ac.offline = false; Ac.relayout(); return 1; })()"
  $st = Invoke-DeckJs $page "(async () => { const n = re => window.__apis.filter(p => re.test(p)).length; window.__apis.length = 0;
    Ac.press(2, 0); await __sd.sleep(100); Ac.press(2, 0); await __sd.sleep(400); const fast = n(/c=actemp/);
    window.__apis.length = 0; Ac.press(4, 0); await __sd.sleep(300); Ac.press(4, 0); await __sd.sleep(400); const slow = n(/c=actemp&a=%2B1/);
    window.__apis.length = 0; Ac.press(1, 3); await __sd.sleep(300); Ac.press(1, 3); await __sd.sleep(400); const start = n(/c=acstart/);
    window.__apis.length = 0; Ac.press(0, 0); await __sd.sleep(300); Ac.press(0, 0); await __sd.sleep(400); const power = n(/c=acpower/);
    return { fast, slow, start, power }; })()"
  Check "steppers: AC - tapped twice 0.1 s apart is one step ($($st.fast)), AC + and START - tapped again after 0.3 s are two ($($st.slow), $($st.start)); the AC power toggle keeps its 0.7 s rule ($($st.power))" ($st.fast -eq 1 -and $st.slow -eq 2 -and $st.start -eq 2 -and $st.power -eq 1)
  # a dim key does nothing and says why on the top screen, once for a doubled press
  $dk = Invoke-DeckJs $page "(async () => { Sound.s = JSON.parse(JSON.stringify(__fx.sound)); Sound.s.items[1].live = false; Sound.s.items[1].vol = 0; Sound.local = {}; Sound.relayout(); const r = Sound.regionAt(1, 1); window.__apis.length = 0; await Sound.press(1, 1); await __sd.sleep(80); await Sound.press(1, 1); await __sd.sleep(300); return { style: r.style, act: r.act, apis: window.__apis.slice() }; })()"
  Check "a dim key (SPOTTER + with the spotter not running): no command, its words as a wait line on the top screen, once for a doubled press ($(@($dk.apis) -join ', '))" ($dk.style -eq 'dim' -and -not $dk.act -and @($dk.apis).Count -eq 1 -and $dk.apis[0] -match '^/api/keymsg\?key=sound&text=.*SPOTTER.*&kind=wait$' -and $dk.apis[0] -notmatch 'sndvol')
  # EXIT is deaf for 1.1 s after the deck changes page (a doubled EXIT arrives up to 1.06 s later)
  $dd2 = Invoke-DeckJs $page "(async () => { Sound.s = JSON.parse(JSON.stringify(__fx.sound)); Sound.local = {}; Sound.relayout(); const out = { ms: SWITCH_DEAF_MS }; window.__apis.length = 0; switchedAt = performance.now() - 1000; await Sound.press(0, 1); out.at1000 = window.__apis.length; switchedAt = performance.now() - 1150; await Sound.press(0, 1); await __sd.sleep(100); out.at1150 = window.__apis.length; switchedAt = -1e9; return out; })()"
  Check "a press 1.0 s after a page change is ignored, one at 1.15 s goes through (SWITCH_DEAF_MS $($dd2.ms): $($dd2.at1000) / $($dd2.at1150) requests)" ($dd2.ms -eq 1100 -and $dd2.at1000 -eq 0 -and $dd2.at1150 -eq 1)
  # FRIENDS: a MORE key when the names, cars or tracks exceed the grid; the step label and START stay lit and steady
  $fr = Invoke-DeckJs $page "(async () => { window.__apis.length = 0; const g = JSON.parse(JSON.stringify(__fx.friends)); g.drivers = ['PETER', 'SAM', 'ALEX', 'JO', 'MIA', 'KAI'];
    g.carList = []; for (let i = 1; i <= 9; i++) g.carList.push({ key: 'c' + i, name: 'CAR ' + i, aids: '' });
    g.trackList = []; for (let i = 1; i <= 6; i++) g.trackList.push({ key: 't' + i, name: 'TRACK ' + i });
    Friends.g = g; Friends.kb = null; Friends.more = {}; Friends.local = {}; Friends.step = 'who'; const o = {};
    const reg = (c, r) => { const x = Friends.regions.find(q => c >= q.c && c < q.c + q.w && r >= q.r && r < q.r + q.h); return x ? { t: x.text, s: x.sub, a: x.act } : null; };
    Friends.relayout();
    o.more = [reg(4, 0), reg(7, 1), reg(4, 2)]; o.names1 = [1, 2, 3].map(c => reg(c, 0).t).join(','); o.guest = reg(5, 0).t;
    await Friends.press(4, 0); await __sd.sleep(50); o.names2 = [1, 2, 3].map(c => (reg(c, 0) || {}).t || '').join(',');
    o.apis = window.__apis.filter(p => /guest[/]do/.test(p)).length;
    g.drivers = ['PETER', 'SAM', 'ALEX', 'JO']; g.carList = g.carList.slice(0, 7); g.trackList = g.trackList.slice(0, 4); Friends.more = {}; Friends.relayout();
    o.fits = [reg(4, 0).t, reg(7, 1).t, reg(4, 2).t].join(',');
    const styles = at => { const d = Date.now; Date.now = () => at; const R = Friends.build(); Date.now = d; return R.filter(x => (x.c === 0 && x.r < 3) || x.act === 'start').map(x => x.c + ',' + x.r + ':' + x.style).join(' '); };
    Friends.step = 'car'; const a = styles(0), b = styles(700), c = styles(1400); o.steady = a === b && b === c; o.styles = a;
    Friends.step = 'start'; o.startStyle = styles(0); o.startSame = o.startStyle === styles(700);
    g.drivers = ['PETER', 'SAM', 'ALEX', 'JO', 'MIA', 'KAI']; g.carList = []; for (let i = 1; i <= 9; i++) g.carList.push({ key: 'c' + i, name: 'CAR ' + i, aids: '' }); g.trackList = []; for (let i = 1; i <= 6; i++) g.trackList.push({ key: 't' + i, name: 'TRACK ' + i }); Friends.more = {}; Friends.step = 'car'; Friends.pressedKey = null; Friends.relayout(); Friends.drawCanvas(); o.png = Friends.canvas.toDataURL('image/png');
    return o; })()"
  Check "FRIENDS with 6 names, 9 cars and 6 tracks: MORE at the end of each row ($(($fr.more | ForEach-Object { $_.t + ' ' + $_.s }) -join ' / ')), GUEST stays at 5,0 ($($fr.guest))" ($fr.more[0].t -eq 'MORE' -and $fr.more[0].s -eq '1/2' -and $fr.more[1].t -eq 'MORE' -and $fr.more[1].s -eq '1/2' -and $fr.more[2].t -eq 'MORE' -and $fr.more[2].s -eq '1/2' -and $fr.guest -eq 'GUEST' -and $fr.names1 -eq 'PETER,SAM,ALEX')
  Check "MORE shows the next names (JO, MIA, KAI: $($fr.names2)) and sends nothing to irdash ($($fr.apis))" ($fr.names2 -eq 'JO,MIA,KAI' -and $fr.apis -eq 0)
  Check "exactly what fits (4 names, 7 cars, 4 tracks) has no MORE key ($($fr.fits))" ($fr.fits -notmatch 'MORE')
  Check "the step label and START do not blink: the same styles 0, 0.7 and 1.4 s apart ($($fr.styles)); START is the same gold when it is the step ($($fr.startStyle))" ($fr.steady -eq $true -and $fr.startSame -eq $true -and $fr.startStyle -match 'primary' -and $fr.styles -match '0,1:stepOn' -and $fr.styles -match '0,0:label' -and $fr.styles -match 'primary')
  Save-DataUrlPng $fr.png (Join-Path $shots 'w30a-friends-steady-more.png')
  Check 'picture w30a-friends-steady-more.png saved (FRIENDS with MORE on WHO, CAR and TRACK, CAR lit steady)' (Test-Path (Join-Path $shots 'w30a-friends-steady-more.png'))

  # ================= 12. W47-B (findings-pass-38): FRIENDS in an official race =================
  Assert-RigFree -Where '12. W47-B FRIENDS official'
  ''; '12. W47-B: FRIENDS in an official race refuses and sends no guest on'
  $of = Invoke-DeckJs $page "(async () => { const o = {}; const guestDo = () => window.__apis.filter(p => /guest[/]do/.test(p));
    Friends.g = Object.assign({}, __fx.friends, { session: true, driving: true, official: true }); __sd.fx['/guest'] = Friends.g; Friends.kb = null; Friends.local = {};
    window.__apis.length = 0; await Friends.open(); await __sd.sleep(300);
    o.openApis = window.__apis.slice(); o.on = guestDo().length;
    Friends.relayout(); o.regions = Friends.regions.map(r => r.c + ',' + r.r + ' ' + r.w + 'x' + r.h + ' ' + r.text + ' ' + (r.act || '-') + ' ' + r.style);
    window.__apis.length = 0; for (const [c, r] of [[0, 0], [3, 1], [6, 2], [0, 3], [4, 3]]) { switchedAt = -1e9; await Friends.press(c, r); } await __sd.sleep(300); o.pressApis = window.__apis.slice();
    Friends.pressedKey = null; Friends.drawCanvas(); o.png = Friends.canvas.toDataURL('image/png');
    window.__apis.length = 0; switchedAt = -1e9; Friends.exit(); await __sd.sleep(300); o.off = guestDo().length;
    Friends.g = Object.assign({}, __fx.friends, { session: true, driving: true, official: false }); __sd.fx['/guest'] = Friends.g; Friends.relayout(); o.normal = Friends.regions.map(r => r.text).join('|');
    window.__apis.length = 0; switchedAt = -1e9; await Friends.open(); await __sd.sleep(300); o.onNormal = guestDo().filter(p => /c=on/.test(p)).length;
    Friends.exit({ test: true }); await __sd.sleep(300); __sd.fx['/guest'] = {}; return o; })()"
  Check "official: opening FRIENDS sends no guest on, and puts NOT IN AN OFFICIAL RACE on the top screen ($(@($of.openApis) -join ', '))" ($of.on -eq 0 -and @($of.openApis | Where-Object { $_ -match '^/api/keymsg\?key=friends&text=NOT%20IN%20AN%20OFFICIAL%20RACE&kind=no$' }).Count -eq 1)
  Check "official: the screen is the refusal over three rows and EXIT, nothing else ($(@($of.regions) -join ' | '))" (@($of.regions).Count -eq 2 -and $of.regions[0] -eq '0,0 8x3 NOT IN AN OFFICIAL RACE - amber' -and $of.regions[1] -match '^7,3 1x1 EXIT exit')
  Check "official: presses on the refusal and the empty row send nothing ($(@($of.pressApis) -join ', '))" (@($of.pressApis).Count -eq 0)
  Check "official: EXIT still sends guest off (a wheel left light must come back) ($($of.off))" ($of.off -eq 1)
  Check "not official (an AI race, a Test Drive): the usual in-car keys and guest on when it opens ($($of.onNormal))" ($of.normal -match 'NEXT DRIVER' -and $of.normal -match 'GET OUT' -and $of.onNormal -eq 1)
  Save-DataUrlPng $of.png (Join-Path $shots 'w47b-friends-official.png')
  Check 'picture w47b-friends-official.png saved (FRIENDS: NOT IN AN OFFICIAL RACE, EXIT)' (Test-Path (Join-Path $shots 'w47b-friends-official.png'))
  $insV = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'deck-intro\install.ps1')), "\$ver = '([0-9.]+)'").Groups[1].Value
  Check "the add-on's version is 1.17.14 ($insV; W58 SHARE HIGHLIGHTS, the share labels): the lead installs it with tools\addon-update.ps1" ($insV -eq '1.17.14')
}
finally { Stop-DeckBrowser $b }
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
