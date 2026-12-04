# d5-pictures.ps1 (card D5): the deck pictures before / after, through tests\deck-harness.ps1 (headless Chrome, the pretend Stream Deck app,
# pretend irdash answers; nothing reaches the real irdash, Stream Deck or Windows).
#   -Root  the tree whose add-on is drawn (a copy of main for "before"; this tree for "after")   -Tag  before | after
# Writes tests\shots\rework\d5-<screen>-<tag>.png of THIS tree: every add-on screen D5 touched (the colour roles changed all of them),
# RACES and REVIEW through their real opening, and the opener keys (OFFICIAL's countdown, AI RACE, REVIEW's note).
#   powershell -ExecutionPolicy Bypass -File tests\tools\d5-pictures.ps1 -Tag after
param([string]$Root = '', [ValidateSet('before', 'after')][string]$Tag = 'after', [int]$Port = 11531)
$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
if (-not $Root) { $Root = $here }
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal'; [Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity = 3 } catch { }
. (Join-Path $Root 'tests\deck-harness.ps1')
. (Join-Path $here 'tests\deck-d4-lib.ps1')
. (Join-Path $here 'tests\deck-fixtures.ps1')
$shots = Join-Path $here 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
function Shot($name) { Join-Path $shots "d5-$name-$Tag.png" }

$html = Join-Path $env:TEMP "d5-pictures-$Tag.html"
$url = Build-D4Harness (Join-Path $Root 'deck-intro\plugin.html') $html
# the OFFICIAL key (D5: an add-on key that paints the race countdown); a "before" tree has no such action, the key then stays unpainted
$h = [IO.File]::ReadAllText($html).Replace("['k-rig', 'com.peter.rigintro.rig', 4, 0]", "['k-rig', 'com.peter.rigintro.rig', 4, 0], ['k-official', 'com.peter.rigintro.official', 3, 0]")
[IO.File]::WriteAllText($html, $h, (New-Object Text.UTF8Encoding($false)))
$raceAt = [DateTime]::UtcNow.AddMinutes(14).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
$md = @{ ready = $true; pick = @{ mode = 'race'; car = 'Toyota GR86'; track = 'Road America'; layout = 'Full Course'; series = 'GR86 Cup'; raceAt = $raceAt } }
$fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/showcase' = @{ seq = 0; play = $false; driving = $false }; '/sound' = @{ ready = $false }; '/ac' = @{ connected = $false }
  '/mydrive' = $md; '/doctor' = @{ ranAt = '2026-12-03T20:00:00'; running = $false; ok = 9; warn = 0; bad = 1 } }
$snd = (New-SoundFixture) | ConvertTo-Json -Depth 8 -Compress
$mdf = New-MyDriveFixture; $mdf.choice.layout = 'Full Course'; $mdJ = $mdf | ConvertTo-Json -Depth 8 -Compress
$b = Start-DeckBrowser $Port
try {
  $page = New-DeckPage $b $url -Hidden
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  $rv = Read-D4Review $here 'card-practice-8'; $rvRace = Read-D4Review $here 'card-race'
  # the RACES list: results, two without a picture, one practice; the newest ended 20 minutes ago (SHARE LAST RACE)
  $libO = New-D4Library 8 20
  $fin = @(8, 3, 11, 1, 14, 6, 2, 9)
  for ($i = 0; $i -lt $libO.races.Count; $i++) { $libO.races[$i].finish = $fin[$i]; $libO.races[$i].field = 18; $libO.races[$i].start = 12 }
  $libO.races[1].track = 'Virginia International Raceway'; $libO.races[1].thumb = $false; $libO.races[4].thumb = $false; $libO.races[4].track = 'Virginia International Raceway'
  $lib = $libO | ConvertTo-Json -Depth 10 -Compress
  $fmtFile = 'file:///' + ((Join-Path $here 'dash\www\app\lib\format.js') -replace '\\', '/')
  $null = Invoke-DeckJs $page "(() => { window.__rv = $rv; window.__rvRace = $rvRace; __sd.fx['/api/review'] = () => window.__rv; __sd.fx['/api/library'] = $lib; __sd.fx['/api/rec/races'] = $lib; return 1; })()"
  Start-Sleep -Seconds 3
  # irdash's format.js (Fmt.trackShort), as the add-on loads it once irdash answers
  $null = Invoke-DeckJs $page "(async () => { __sd.fmtSrc = '$fmtFile'; fmtLoad.at = -1e9; fmtLoad.state = 'none'; loadFmt(); for (let i = 0; i < 40 && !(window.Fmt && Fmt.lap); i++) await __sd.sleep(50); return 1; })()"

  # ---- the screens drawn from a state (no profile switch needed): a 8 x 4 sheet from the screen's own canvas ----
  $null = Invoke-DeckJs $page @"
(async () => {
  try { await document.fonts.load('600 30px Bahnschrift'); } catch (e) { }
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
      nextSession: { name: 'QUALIFY' }, cars: [{ idx: 1, pos: 1, num: '7', name: 'SMITH' }, { idx: 3, pos: 4, num: '44', name: 'PETER', me: true }, { idx: 5, pos: 2, num: '12', name: 'JONES', watch: true }], multiClass: false,
      camera: { group: 1, name: 'TV1', count: 3, camera: 1, tv: true, cockpit: true, chase: true, onTv: true, autoTv: true, uiHidden: false }, photo: { state: 'idle', capture: 1 } },
    sound: $snd,
    ac: { connected: true, read: true, on: true, room_f: 74, target_f: 72, mode: 2, fan: 60, auto: true, paused: false, off_below_f: 70, on_above_f: 76, busy: false }
  };
  window.__states = [
    ['friends', () => { Friends.g = __fx.friends; Friends.kb = null; return Friends; }],
    ['friends-session', () => { Friends.g = Object.assign({}, __fx.friends, { session: true, driving: true }); return Friends; }],
    ['overlays', () => { Overlays.o = __fx.overlays; return Overlays; }],
    ['mydrive', () => { MyDrive.m = __fx.mydrive; MyDrive.lvl = { ready: true, level: 'medium', mode: 'fixed', kids: false }; MyDrive.view = 'home'; return MyDrive; }],
    ['mydrive-pick', () => { MyDrive.m = __fx.mydrive; MyDrive.view = 'pick'; MyDrive.pickPage = 'cars'; MyDrive.lists = MyDrive.lists || { recent: [], cars: [], tracks: [] }; return MyDrive; }],
    ['replay', () => { Replay.r = __fx.replay; Replay.pick = null; return Replay; }],
    ['replay-pick', () => { Replay.r = __fx.replay; Replay.pick = { page: 0 }; return Replay; }],
    ['sound', () => { Sound.s = __fx.sound; Sound.local = {}; return Sound; }],
    ['ac', () => { Ac.s = __fx.ac; return Ac; }],
    ['confirm', () => { Confirm.what = 'shutdown'; Confirm.sentAt = 0; Confirm.answer = ''; return Confirm; }],
  ];
  window.__sheet = async s => {
    s.regions = s.build(); s.dirty = true; s.drawCanvas();
    const cv = document.createElement('canvas'); cv.width = 1212; cv.height = 612; const g = cv.getContext('2d'); g.fillStyle = '#333'; g.fillRect(0, 0, cv.width, cv.height);
    for (let r = 0; r < 4; r++) for (let c = 0; c < 8; c++) {
      const reg = s.regionAt(c, r); let src = s.canvas, sx = c * PX, sy = r * PX;
      if (reg && reg.key && reg.w === 1 && reg.h === 1) { const t = document.createElement('canvas'); t.width = t.height = PX; KEYART.drawKey(t.getContext('2d'), 0, 0, PX, reg.key); src = t; sx = 0; sy = 0; }
      g.drawImage(src, sx, sy, PX, PX, c * 150 + 6, r * 150 + 6, 138, 138);
    }
    return cv.toDataURL('image/png');
  };
  return 1;
})()
"@
  $names = Invoke-DeckJs $page '__states.map(x => x[0])'
  foreach ($n in $names) {
    $png = Invoke-DeckJs $page "(async () => { const f = __states.find(x => x[0] === '$n')[1]; return await __sheet(f()); })()"
    Save-DataUrlPng $png (Shot $n); "  $n"
  }

  # ---- RACES and REVIEW through their real opening (pictures load while the screen is open) ----
  $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('races'); await __sd.sleep(3000); return 1; })()"
  $n = Save-DeckSheet $page (Shot 'races'); "  races ($n keys)"
  $null = Invoke-DeckJs $page "(async () => { const s = Races.regions.find(x => x.act === 'select'); if (s) { __sd.pressTile(s.c, s.r); await __sd.sleep(900); const c = Races.regions.filter(x => x.act === 'pick'); __sd.pressTile(c[0].c, c[0].r); await __sd.sleep(400); __sd.pressTile(c[2].c, c[2].r); await __sd.sleep(1200); } return 1; })()"
  $n = Save-DeckSheet $page (Shot 'races-select'); "  races select ($n keys)"
  $null = Invoke-DeckJs $page "(async () => { const s = Races.regions.find(x => x.act === 'done'); if (s) { __sd.pressTile(s.c, s.r); await __sd.sleep(900); } const c = Races.regions.filter(x => x.act === 'pick'); __sd.pressTile(c[0].c, c[0].r); await __sd.sleep(1500); return 1; })()"
  $n = Save-DeckSheet $page (Shot 'races-one'); "  races one race ($n keys)"
  $null = Invoke-DeckJs $page "(async () => { __sd.pressTile(7, 3); await __sd.sleep(1200); if (__sd.cur !== 'main') { __sd.pressTile(7, 3); await __sd.sleep(1200); } return 1; })()"
  $null = Invoke-DeckJs $page "(async () => { await __sd.sleep(900); __sd.pressOpener('review'); await __sd.sleep(2200); return 1; })()"
  $n = Save-DeckSheet $page (Shot 'review'); "  review ($n keys)"
  $null = Invoke-DeckJs $page "(async () => { window.__rv = window.__rvRace; Review.force = true; await Review.poll(); await __sd.sleep(900); return 1; })()"
  $n = Save-DeckSheet $page (Shot 'review-race'); "  review race ($n keys)"
  $null = Invoke-DeckJs $page "(async () => { __sd.pressTile(7, 3); await __sd.sleep(1500); return 1; })()"

  # ---- the opener keys: OFFICIAL with the race 14 min away / 4:55 away / in the car / none, AI RACE, REVIEW after a race ----
  $null = Invoke-DeckJs $page @"
(async () => {
  const at = ms => new Date(Date.now() + ms).toISOString(), keep = (k, as) => { __sd.images[as] = __sd.images[k]; };
  const O = typeof SCREENS.official !== 'undefined' ? SCREENS.official : null, M = MyDrive;
  M.m = M.m || { ready: true }; M.m.aiStatus = '';
  if (O) {
    for (const [ms, drv, as] of [[14 * 60000 + 500, false, 'k-o1'], [295000, false, 'k-o2'], [14 * 60000 + 500, true, 'k-o3'], [0, false, 'k-o4']]) {
      O.pick = ms ? { mode: 'race', raceAt: at(ms) } : null; O.driving = drv; O.keyIcon(true); keep('k-official', as);
    }
    M.pick = { mode: 'race', raceAt: at(14 * 60000) }; M.keyIcon(true); keep('k-mydrive', 'k-ai');
  } else {
    __sd.images['k-o1'] = KEYART.keyPng(KEYART.openerSpec(DECK, 'x', null) || { label: ['OFFICIAL'], glyph: 'globe', role: 'green' });
    for (const k of ['k-o2', 'k-o3', 'k-o4']) __sd.images[k] = __sd.images['k-o1'];
    for (const [ms, drv, as] of [[14 * 60000 + 500, false, 'k-ai']]) { M.pick = { mode: 'race', raceAt: at(ms) }; M.driving = drv; M.keyIcon(true); keep('k-mydrive', as); }
  }
  if (Review.lastLoss !== undefined) { window.__rv = window.__rvRace; await Review.keyTick({ showcase: { driving: false } }, true); }
  keep('k-review', 'k-rv');
  return 1;
})()
"@
  Start-Sleep -Milliseconds 600
  $n = Save-D4Keys $page @('k-o1', 'k-o2', 'k-o3', 'k-o4', 'k-ai', 'k-rv') @('OFFICIAL 14 MIN', 'OFFICIAL 4:55', 'IN THE CAR', 'NO RACE', 'AI RACE', 'REVIEW AFTER RACE') (Shot 'keys'); "  keys ($n)"
  $e = @(Invoke-DeckJs $page 'window.__errs')
  if ($e.Count) { '  page errors: ' + ($e -join ' | ') }
}
finally { Stop-DeckBrowser $b }
