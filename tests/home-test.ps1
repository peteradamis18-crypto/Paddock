# home-test.ps1 - offline (W3-3): HOME on the top screen, dash\www\app\pages\home.js + home.css.
# The page runs in headless Chrome inside a fixture shell (tests\fixtures\home\shell.html: the W3-1 page contract in 30 lines),
# with a pretend irdash behind fetch, a stand-in for data.js and, until W3-2 lands, a stand-in clock (clock-stub.js, the same API).
# /official is made by irdash's own code (tests\official-unit.cs homefx: the server decides which rows are "his"); the library,
# /home and the state push are tests\fixtures\home\*.json. Nothing reaches the real irdash.
#   1. the states (rig off; rig on, idle; race within 30 min; session loaded; offline; kids; after a drive; after a practice; a rig
#      problem): one gold fill at most (none when the button cannot be pressed), no text under 24 px, the zones where PLAN 4.1 puts
#      them and not overlapping, never a banner from HOME (the shell owns them), his series only
#   2. countdown maths against a fixed clock: the 24 h boundary, the 30-minute ring, local time
#   H2 (1000x polish): the countdown hero inside the hour, DRIVE (his race's car) or DRIVE AGAIN from irdash's pick (state.mydrive.pick),
#      MY RACES rows that lead with Fmt.result and open REVIEW for their race, no LAST RACE, RIG READY n/n or the fault in words
#   3. the one button: RIG ON / DRIVE / DRIVE AGAIN / START; the DRIVE flow: one mddrive (H2), then MY DRIVE's pushed phases as two-word steps
#      on the button (no /mydrive poll), a failure names its step in red and the button says RETRY; each step's watchdog
#   H1 also: the result tile after a race (finish, places gained, incidents, iR, best lap vs PB; a new PB; no result yet) and "PB" under
#      the next race (his best in that car at that track)
#   4. the after-drive card's ten minutes, the session's "loaded at", request rate idle <= 2/s, onList, unmount
#   5. source: no real-world block anywhere, no banner calls, no New York clock
# Pictures: tests\shots\rework\home-<state>.png (look at every one).
#   powershell -ExecutionPolicy Bypass -File tests\home-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'dash\www\app'
$fix = Join-Path $root 'tests\fixtures\home'
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { '  FAIL  Chrome not found'; exit 1 }
'HOME test (W3-3)'
$pass = 0; $fail = 0
function Section($t) { Assert-RigFree -Where $t; $t }

$tmp = Join-Path $env:TEMP ('home-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
Copy-Item -Recurse $app "$tmp\app"
Copy-Item -Force (Join-Path $fix 'clock-stub.js') "$tmp\app\lib\clock.js"      # the real clock is W3-2's; the stand-in keeps the test fixed
$utf8 = New-Object Text.UTF8Encoding($false)
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }

# /official from irdash's own code (official.cs + officialcore.cs through tests\official-unit.cs), as of Sat 14 Nov 12:30 UTC
Section '0. /official from the server code'
$fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$ou = Join-Path $tmp 'official-unit.exe'
$null = & "$fw\csc.exe" -nologo -nowarn:0649 -r:System.Web.Extensions.dll "-out:$ou" "$root\tests\official-unit.cs" "$root\dash\src\officialcore.cs" "$root\dash\src\official.cs" 2>&1
$ofJson = ''
if (Test-Path $ou) { New-Item -ItemType Directory -Force "$tmp\ofroot" | Out-Null; $ofJson = ((& $ou homefx "$tmp\ofroot" '2026-11-14T12:30:00Z') | Where-Object { $_ -like 'JSON *' } | Select-Object -First 1) -replace '^JSON ', '' }
if ($ofJson -match '"loaded":true') { $pass++; '  ok    0. /official made by official.cs for the fixture (his series flagged by the server)' } else { $fail++; '  FAIL  0. /official could not be made from the server code'; exit 1 }

# W49: /official through the season rollover, from the same server code (official-unit rollfx: his GR86 Cup by SIMAGIC; S4 week 12 at Road
# America he does not own, no week 13 for him, the MX-5 Cup (not his) running to 15 Dec; pdf = a 2027 S1 PDF waits in Downloads)
$w49 = @()
foreach ($k in @(@('race', '2026-11-25T12:00:00Z', ''), @('track', '2026-12-02T12:00:00Z', ''), @('off', '2026-12-09T12:00:00Z', ''), @('over', '2026-12-16T00:00:00Z', ''), @('load', '2026-12-16T00:00:00Z', 'pdf'))) {
  $d = Join-Path $tmp ('roll-' + $k[0]); New-Item -ItemType Directory -Force $d | Out-Null
  $jw = ((& $ou rollfx $d $k[1] $k[2]) | Where-Object { $_ -like 'JSON *' } | Select-Object -First 1) -replace '^JSON ', ''
  if ($jw -match '"loaded":true') { $pass++; "  ok    0. W49 /official for $($k[0]) ($($k[1])) made by official.cs" } else { $fail++; "  FAIL  0. W49 /official for $($k[0]) could not be made"; $jw = '{}' }
  $w49 += ($k[0] + ': ' + $jw)
}
$fx = 'official: ' + $ofJson + ', w49: { ' + ($w49 -join ', ') + ' }, library: ' + (& $read 'library.json') + ', home: ' + (& $read 'home.json') + ', state: ' + (& $read 'state.json')
$shellSrc = & $read 'shell.html'
$statesJs = & $read 'states.js'
# W49: the rollover states (the fixture's own clock moved to that moment; the rest of HOME as at rest)
$statesJs += "`nwindow.__setups['w49-track'] = fx => { window.__setups['rig-on-idle'](fx); fx.official = fx.w49.track; window.__now = Date.parse(fx.official.next.t) - 7 * 60000; };"
$statesJs += "`nwindow.__setups['w49-off'] = fx => { window.__setups['rig-on-idle'](fx); fx.official = fx.w49.off; window.__now = Date.parse(fx.official.next.t) - 7 * 60000; };"
$statesJs += "`nwindow.__setups['w49-over'] = fx => { window.__setups['rig-on-idle'](fx); fx.official = fx.w49.over; window.__now = Date.parse('2026-12-16T12:00:00Z'); };"
$statesJs += "`nwindow.__setups['w49-load'] = fx => { window.__setups['rig-on-idle'](fx); fx.official = fx.w49.load; window.__now = Date.parse('2026-12-16T12:00:00Z'); };"
# W12-E: the picture state for a pick with drives and no PB: the line under DRIVE is just the count
$statesJs += "`nwindow.__setups['nopb'] = fx => { window.__setups['rig-on-idle'](fx); fx.state.mydrive.all = [{ id: 'r1', car: 'Toyota GR86', carShort: 'GR86', track: 'Road Atlanta', trackShort: 'Road Atlanta', n: 1, ago: 'yesterday', chosen: true }]; fx.home.pbs = []; };"
# W15-E: the picture state for the iR change on the MY DRIVES race rows (with the countdown and its three upcoming rows at one size)
$statesJs += "`nwindow.__setups['ir'] = fx => { window.__setups['race-owned'](fx); const rs = fx.library.races.filter(r => r.isRace && r.finish > 0); rs.forEach((r, i) => { r.ir = i === 0 ? 41 : i === 1 ? -23 : null; }); };"
# W46-C: the tile after tomorrow's official race (OFFICIAL · GR86 CUP, SOF 1450, iR EST)
$statesJs += "`nwindow.__setups['official'] = fx => { window.__setups['after-drive'](fx); Object.assign(fx.library.races[0], { official: true, ai: false, sof: 1450, series: 'GR86 CUP', start: 20, field: 20, finish: 12 }); };"
$common = @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$tmp\prof", '--allow-file-access-from-files', '--window-size=1920,1080', '--hide-scrollbars', '--force-device-scale-factor=1')
function Page([string]$name, [string]$state, [string]$run) {
  $setup = $statesJs + "`nwindow.__base = JSON.stringify(window.__fx);" + $(if ($state) { "`ntry { sessionStorage.clear(); } catch (e) { }`nwindow.__setups['$state'](window.__fx);" } else { '' })
  $h = $shellSrc.Replace('/*FX*/', $fx).Replace('/*SETUP*/', $setup).Replace('<!--RUN-->', $run)
  [IO.File]::WriteAllText("$tmp\app\$name.html", $h, $utf8)
  return 'file:///' + ("$tmp\app\$name.html" -replace '\\', '/')
}


# ---------------- the behaviour test (one page; every state is a fresh mount, as the shell does it) ----------------
$run = @'
<script>
window.__run = async () => {
  const out = [], ok = (what, cond, why) => out.push((cond ? 'ok ' : 'FAIL ') + what + (cond || why == null ? '' : ' -> ' + why));
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const M = window.__M, H = M.Home, F = window.Fmt, q = s => document.querySelector('#page ' + s), txt = s => { const e = q(s); return e ? e.textContent.replace(/\s+/g, ' ').trim() : ''; };
  const DOT = ' \u00b7 ';
  const vis = e => !!e && !e.closest('[hidden]') && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden';
  const probe = document.createElement('div'); probe.style.background = 'var(--gold)'; document.body.appendChild(probe); const GOLD = getComputedStyle(probe).backgroundColor; probe.remove();
  const golds = () => [...document.querySelectorAll('#page *')].filter(e => vis(e) && getComputedStyle(e).backgroundColor === GOLD);
  const small = () => [...document.querySelectorAll('#page *')].filter(e => vis(e) && [...e.childNodes].some(n => n.nodeType === 3 && n.textContent.trim()) && parseFloat(getComputedStyle(e).fontSize) < 24)
    .map(e => e.className + ' ' + getComputedStyle(e).fontSize);
  const box = s => { const r = q(s).getBoundingClientRect(); return { l: Math.round(r.left), t: Math.round(r.top), r: Math.round(r.right), b: Math.round(r.bottom) }; };
  const meet = (a, b) => a.l < b.r && b.l < a.r && a.t < b.b && b.t < a.b;
  const spill = s => { const z = q(s).getBoundingClientRect(); return [...q(s).querySelectorAll('*')].filter(e => vis(e)).filter(e => { const r = e.getBoundingClientRect(); return r.left < z.left - 1 || r.right > z.right + 1 || r.top < z.top - 1 || r.bottom > z.bottom + 1; }).map(e => e.className || e.tagName); };
  const sends = () => window.__req.filter(u => u.indexOf('/api/do') === 0 || u === '/mydrive');
  const one = () => q('.rig .one');
  const label = () => [...one().childNodes].filter(x => x.nodeType === 3).map(x => x.textContent).join('').trim();
  const colour = v => { const p = document.createElement('i'); p.style.color = 'var(' + v + ')'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; };
  const LOSS = (() => { const p = document.createElement('i'); p.style.color = 'var(--loss)'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; })();
  const lastSet = () => { const c = window.__clockCalls().filter(x => x[0] === 'set'); return c.length ? c[c.length - 1][1] : null; };
  const allRows = () => [window.__fx.official.next].concat(...window.__fx.official.days.map(d => d.rows));
  const hisOf = series => allRows().some(r => r.series === series && r.his);
  // H2: the hero shows the series without its sponsor, and a later start of the same series at the same track only its time
  const shownSeries = () => [...document.querySelectorAll('#page .now .nx')].map(e => (allRows().find(r => String(Date.parse(r.t)) === e.dataset.t && (e.classList.contains('rep') || e.textContent.indexOf(F.seriesShort(r.series)) >= 0 || (r.tiny && e.textContent.indexOf(r.tiny) >= 0))) || {}).series || '?');
  const mem = () => JSON.parse(sessionStorage.getItem('paddock.home') || '{}');
  const push = (parts) => window.__emit('state', window.data.state, parts || { rig: true });
  const use = async (name, extra) => {
    window.__unmount();
    window.__now = window.__now0; try { sessionStorage.clear(); } catch (e) { } M.Mem.reset();
    window.__fx = JSON.parse(window.__base); window.__setups[name](window.__fx); if (extra) extra(window.__fx);
    window.data.state = window.__fx.state; window.data.online = window.__fx.online !== false;
    window.__req.length = 0; window.__banners.length = 0; window.__go.length = 0; H.busyUntil = 0; H.failUntil = 0; H.fixAt = 0;
    window.__mount(); await sleep(400);
  };
  const clock = await import('./lib/clock.js'); window.__clockCalls = () => clock.Clock.calls;

  // ---------------- 1. the states ----------------
  for (const st of ['rig-off', 'rig-on-idle', 'race-soon', 'session-garage', 'offline', 'kids', 'after-drive', 'after-race-pb', 'after-race-noresult', 'after-practice', 'rig-problem', 'pb-here', 'drive-loading', 'drive-failed', 'race-owned', 'race-notowned', 'flag-lights-off', 'night-found']) {
    await use(st);
    if (/^drive-/.test(st)) await sleep(1500);        // the press and MY DRIVE's pushes (states.js __drive)
    const g = golds(), pressable = !['offline', 'kids'].includes(st);
    ok('1. ' + st + ': ' + (pressable ? 'exactly one gold fill (the one button)' : 'no gold fill (the button cannot be pressed)'), pressable ? g.length === 1 && g[0] === one() : g.length === 0, g.map(e => e.className).join(','));
    const sm = small(); ok('1. ' + st + ': no text under 24 px', sm.length === 0, sm.join('; '));
    // H2 copy: numbers and labels, never sentences (the Doctor's own words, data-copy="doctor", are its lint's business)
    const words = [...document.querySelectorAll('#page *')].filter(e => vis(e) && !e.closest('[data-copy]')).flatMap(e => [...e.childNodes].filter(n => n.nodeType === 3 && n.textContent.trim()).map(n => n.textContent.trim()));
    const prose = words.filter(w => /[a-z]\.(\s|$)|\b(you|your|please|will|press)\b/i.test(w) || w.split(/\s+/).filter(x => /[A-Za-z0-9]/.test(x)).length > 5);
    ok('1. ' + st + ': no sentence on HOME (no full stop, no "you / please / press", nothing over 5 words)', prose.length === 0, prose.join(' | '));
    const Z = { now: box('.now'), dial: box('.dial'), mine: box('.mine'), rig: box('.rig') }, names = Object.keys(Z);
    const hits = []; for (let i = 0; i < 4; i++) for (let j = i + 1; j < 4; j++) if (meet(Z[names[i]], Z[names[j]])) hits.push(names[i] + '/' + names[j]);
    ok('1. ' + st + ': the four zones do not overlap', hits.length === 0, hits.join(','));
    const sp = ['.now', '.mine', '.rig'].map(s => spill(s)).flat(); ok('1. ' + st + ': nothing spills out of its zone', sp.length === 0, sp.join(','));
    ok('1. ' + st + ': HOME never calls ctx.banner (the shell owns the offline and kids banners)', window.__banners.length === 0, JSON.stringify(window.__banners));
    ok('1. ' + st + ': the Mazda Cup (a car he has driven, not his series) is never shown', !/Mazda/.test(txt('.now')));
    if (st === 'rig-on-idle') {
      ok('1. zones at PLAN 4.1: clock 600-1320 x 120-840, NOW 96-560, MY RACES 1360-1824, RIG 96-1824 x 900-1000', JSON.stringify(Z) === JSON.stringify({ now: { l: 96, t: 120, r: 560, b: 840 }, dial: { l: 600, t: 120, r: 1320, b: 840 }, mine: { l: 1360, t: 120, r: 1824, b: 840 }, rig: { l: 96, t: 900, r: 1824, b: 1000 } }), JSON.stringify(Z));
      const pk = window.__fx.state.mydrive.pick;
      ok('1. H2 rig on, idle (no race within the hour): DRIVE AGAIN with irdash\'s pick (his last car and track) short under it: GR86 · Road Atlanta', /^Drive again/.test(one().textContent) && txt('.rig .one span') === 'GR86' + DOT + 'Road Atlanta' && one().dataset.car === pk.car && one().dataset.mode === 'again' && !one().disabled, one().textContent);
      ok('1. H2 rig on, idle: RIG READY and how many it checked (4/4 here), no app list; green dot; the words in --ink', txt('.rig .line') === 'Rig ready APPS 4/4' && q('.rig .dot').className === 'dot' && getComputedStyle(q('.rig .line .ok')).color === getComputedStyle(document.body).color && getComputedStyle(q('.rig .line .ok')).textTransform === 'uppercase', txt('.rig .line'));
      ok('1. a doctor warning (frame rate) does not nag on HOME; no FIX IT', !vis(q('.rig .fix')));
      ok('1. the clock is mounted at 720 px in the centre zone', window.__clockCalls().some(c => c[0] === 'mount' && c[1].size === 720) && q('.dial canvas') !== null);
      const nt = Date.parse(window.__fx.official.next.t);
      ok('1. H2 NEXT: one label line (NEXT · TODAY); the server\'s next race large at its local start time, its series without the sponsor; no countdown hero (90 min away), the clock has no readout and no ring', txt('.now .lbl') === 'Next' + DOT + 'Today' && txt('.now .nx.big .s') === F.seriesShort(window.__fx.official.next.series) && !/ by /.test(txt('.now')) && txt('.now .nx.big .t') === M.localTime(nt) && !q('.now .nx.big.cd') && lastSet() && lastSet().readout === null && lastSet().ring === null, txt('.now .lbl') + ' / ' + txt('.now .nx.big') + ' / ' + JSON.stringify(lastSet()));
      const rows = [...document.querySelectorAll('#page .now .nx')], ts = rows.map(r => +r.dataset.t), ser = shownSeries();
      ok('1. NEXT RACE: at most 4 rows, in time order, every one a series irdash marks "his" (' + ser.join(', ') + ')', rows.length >= 2 && rows.length <= 4 && ts.every((t, i) => !i || ts[i - 1] <= t) && ser.every(hisOf), ser.join(', '));
      ok('1. the next one is 96 px, the others 36 px', getComputedStyle(q('.now .nx.big .t')).fontSize === '96px' && rows.filter(r => !r.classList.contains('big')).every(r => getComputedStyle(r.querySelector('.t')).fontSize === '36px'));
      const mr = [...document.querySelectorAll('#page .mine .mr')], lib = window.__fx.library.races;
      ok('1. MY DRIVES at rest: his last five drives, newest first', mr.length === 5 && mr.map(r => r.dataset.id).join() === lib.slice(0, 5).map(r => r.id).join(), mr.map(r => r.dataset.id).join());
      const res = e => e.querySelector('.res').textContent.replace(/\s+/g, ' ').trim();
      ok('1. H2 MY RACES: the result leads (Fmt.result: ' + F.resultText({ finish: lib[0].finish, field: lib[0].field, start: lib[0].start }) + '), a practice leads with its best lap then PRACTICE · its laps (P4), an unknown result says RACE', res(mr[0]) === 'P4/19▲3' && res(mr[1]) === F.lap(lib[1].best) + 'Practice' + DOT + lib[1].laps + ' laps' && res(mr[2]) === 'Race', mr.map(res).join(' | '));
      ok('1. P4 (item 10) the zone\'s header reads MY DRIVES (practice rows are drives, not races)', txt('.mine .lbl') === 'My drives' && getComputedStyle(q('.mine .lbl')).textTransform === 'uppercase', txt('.mine .lbl'));
      ok('1. H2 MY RACES: P 56 px --ink, /19 36 px --ink-2, ▲3 36 px --gain; the short track and the time 24 px under it', getComputedStyle(mr[0].querySelector('.pos')).fontSize === '56px' && getComputedStyle(mr[0].querySelector('.of')).fontSize === '36px' && getComputedStyle(mr[0].querySelector('.up')).fontSize === '36px' && getComputedStyle(mr[0].querySelector('.d')).fontSize === '24px' && txt('.mine .mr .d') === F.trackShort(lib[0].track) + DOT + F.whenShort(lib[0].startMs, window.__now), txt('.mine .mr .d'));
      ok('1. H2 MY RACES rows are buttons at least 112 px tall, 16 px apart, no gold', mr.every(r => r.tagName === 'BUTTON' && r.offsetHeight >= 112 && getComputedStyle(r).backgroundColor !== GOLD) && Math.round(mr[1].getBoundingClientRect().top - mr[0].getBoundingClientRect().bottom) === 16, mr.map(r => r.offsetHeight).join(','));
      ok('1. H2 no LAST RACE button any more', !q('.last') && ![...document.querySelectorAll('#page button')].some(b => /last race/i.test(b.textContent)));
      window.__go.length = 0; mr[1].click(); mr[0].click();
      ok('1. H2 a row opens REVIEW for that race (its start time, as RACES does)', window.__go.join() === 'review@' + lib[1].startMs + ',review@' + lib[0].startMs, window.__go.join());
      ok('1. the one button is 240 x 96 or wider, gold', one().offsetHeight === 96 && one().offsetWidth >= 240 && getComputedStyle(one()).backgroundColor === GOLD, one().offsetWidth + 'x' + one().offsetHeight);
    }
    if (st === 'rig-off') ok('1. rig off: RIG ON, a red dot, and RIG OFF on the line', /^Rig on/.test(one().textContent) && txt('.rig .line') === 'Rig off' && q('.rig .dot').className === 'dot bad', one().textContent + ' / ' + txt('.rig .line'));
    if (st === 'race-soon') {
      const nt = Date.parse(window.__fx.official.next.t), s = lastSet();
      ok('1. race within 30 min: the ring closes (754 s left = 0.581); the dial has no readout (H2)', s && Math.abs(s.ring - (1 - 754 / 1800)) < 0.002 && s.readout === null, JSON.stringify(s));
      ok('1. P2 (item 19) the ring is given its target: the race start (the clock draws it from the minute hand to the start minute)', s && s.target === nt, JSON.stringify(s));
      const uEl = q('.now .nx.big .v .u');
      ok('1. P2 (item 3) race within the hour, above 10 min: the hero is whole minutes, 12 at 96 px 600 --ink, MIN beside it 36 px caps --ink-3; its start TODAY hh:mm a label line under it', txt('.now .lbl') === 'Green flag in' && txt('.now .nx.big .v') === '12MIN' && getComputedStyle(q('.now .nx.big .v')).fontSize === '96px' && getComputedStyle(q('.now .nx.big .v')).fontWeight === '600' && !!uEl && getComputedStyle(uEl).fontSize === '36px' && getComputedStyle(uEl).textTransform === 'uppercase' && getComputedStyle(uEl).color === colour('--ink-3') && txt('.now .nx.big .when') === F.whenShort(nt, window.__now) && /^TODAY \d\d:\d\d$/.test(txt('.now .nx.big .when')) && !/\d:\d\d:\d\d/.test(txt('.now')), txt('.now .lbl') + ' / ' + txt('.now .nx.big'));
      window.__now += 4000; await sleep(1100);
      ok('1. P2 four seconds later the minutes have not changed: 12 MIN still, nothing redrawn', txt('.now .nx.big .v') === '12MIN' && M.countdown(nt, window.__now).hero === '12', txt('.now .nx.big .v'));
      window.__now = nt - 599000; await sleep(1100);
      ok('1. P2 under ten minutes the hero counts minutes and seconds with no unit: 9:59', txt('.now .nx.big .v') === '9:59' && !q('.now .nx.big .v .u'), txt('.now .nx.big .v'));
      window.__now += 760000; await sleep(1100);
      const up = allRows().filter(r => r.his && Date.parse(r.t) > window.__now).sort((a, b) => Date.parse(a.t) - Date.parse(b.t))[0];
      ok('1. once it has started its row fades and the next of his races takes over (row, countdown hero)', q('.now .nx[data-t="' + nt + '"]').classList.contains('past') && txt('.now .nx.big .s') === F.seriesShort(up.series) && txt('.now .nx.big .v') === M.countdown(Date.parse(up.t), window.__now).hero + M.countdown(Date.parse(up.t), window.__now).unit, txt('.now .nx.big') + ' ' + JSON.stringify(lastSet()));
    }
    if (st === 'race-owned' || st === 'race-notowned') {
      const n = window.__fx.official.next, nt = Date.parse(n.t);
      ok('1. H2/P2 ' + st + ': 55 minutes before: GREEN FLAG IN 55 MIN, TODAY ' + M.localTime(nt) + ' under it; the clock keeps the ring off (over 30 min) and has no readout', txt('.now .lbl') === 'Green flag in' && txt('.now .nx.big .v') === '55MIN' && txt('.now .nx.big .when') === 'TODAY ' + M.localTime(nt) && lastSet().readout === null && lastSet().ring === null, txt('.now') + ' ' + JSON.stringify(lastSet()));
      { const sz = [q('.now .nx.big .when')].concat([...document.querySelectorAll('#page .now .nx:not(.big) .t')]).filter(Boolean).map(e => getComputedStyle(e).fontSize);
        ok('1. W15-E the upcoming rows under GREEN FLAG IN (TODAY 21:15, TOMORROW, SUN) share one computed font size', sz.length >= 2 && sz.every(s => s === sz[0]), sz.join(',')); }
      if (st === 'race-owned') {
        ok('1. H2/P3 a race he owns: the button is DRIVE and its line says it will practise: PRACTICE · ' + F.carShort(n.car) + DOT + F.trackShort(n.track) + ' (car and track 28 characters at most)', label() === 'Drive' && txt('.rig .one span') === 'Practice' + DOT + F.carShort(n.car) + DOT + F.trackShort(n.track) && txt('.rig .one span').length <= 28 + ('Practice' + DOT).length && one().dataset.mode === 'race' && one().dataset.car === n.car, one().textContent);
        { const sp = q('.rig .one span'); ok('1. P3 the DRIVE line fits the button on one line (nothing cut)', !!sp && sp.scrollWidth <= sp.clientWidth + 1 && sp.getBoundingClientRect().right <= one().getBoundingClientRect().right && sp.getClientRects().length === 1, sp && sp.scrollWidth + '/' + sp.clientWidth); }
      }
      else ok('1. H2 a race he does not own: the button is DRIVE AGAIN with his last car and track (GR86 · Road Atlanta)', label() === 'Drive again' && txt('.rig .one span') === 'GR86' + DOT + 'Road Atlanta' && one().dataset.mode === 'again', one().textContent);
      window.__req.length = 0; one().click(); await sleep(50);
      ok('1. H2 ' + st + ': the press is one call, mddrive (irdash decides; the deck\'s DRIVE key asks the same pick)', sends().join(' ') === '/api/do?c=mddrive', sends().join(' '));
      ok('1. H2 the hero\'s second line: the short track, and the car only where the series does not name it', txt('.now .nx.big .d') === F.trackShort(n.track) + DOT + F.carShort(n.car), txt('.now .nx.big .d'));
    }
    if (st === 'flag-lights-off') {
      ok('1. H2 a fault: FLAG LIGHTS OFF in the loss colour (caps), a red dot, FIX IT 72 px, outlined, not gold', txt('.rig .line') === 'Flag lights off' && getComputedStyle(q('.rig .line .bad')).color === LOSS && getComputedStyle(q('.rig .line .bad')).textTransform === 'uppercase' && q('.rig .dot').className === 'dot bad' && vis(q('.rig .fix')) && q('.rig .fix').offsetHeight >= 72 && getComputedStyle(q('.rig .fix')).backgroundColor !== GOLD, txt('.rig .line'));
    }
    if (st === 'session-garage') {
      ok('1. session loaded: NOW with the session type, the track and his car (short)', txt('.now .lbl') === 'Now' && txt('.now .nx .t') === F.sessionName('Race') && /Road Atlanta/.test(txt('.now')) && /GR86/.test(txt('.now')), txt('.now'));
      ok('1. session loaded: the series only because one of his races (the GR Cup) starts at this track within the hour', /Toyota GR Cup/.test(txt('.now')), txt('.now'));
      ok('1. session loaded: "loaded at" the moment the session was loaded (14:00 UTC, local ' + M.localTime(Date.parse('2026-11-14T14:00:00Z')) + ')', txt('.now .since').indexOf(M.localTime(Date.parse('2026-11-14T14:00:00Z'))) > 0, txt('.now .since'));
      ok('1. session loaded: no NEXT GREEN FLAG and no ring on the clock', lastSet() && lastSet().readout === null && lastSet().ring === null, JSON.stringify(lastSet()));
      ok('1. session loaded: the button is DRIVE', /^Drive/.test(one().textContent) && !one().disabled, one().textContent);
      const was = txt('.now .since'); window.__now += 120000; push({ rig: true, session: true }); await sleep(100);
      ok('1. "loaded at" does not move with the next state push', txt('.now .since') === was, txt('.now .since'));
    }
    if (st === 'offline') {
      ok('1. offline: RIG ON, flat grey, not pressable, labelled "Dashboard off"', /^Rig on/.test(one().textContent) && one().disabled && one().classList.contains('off') && /Dashboard off/.test(one().textContent) && getComputedStyle(one()).opacity === '1', one().textContent);
      window.__req.length = 0; one().click(); await sleep(50);
      ok('1. offline: pressing it sends nothing', sends().length === 0);
      window.data.online = true; window.__emit('online', true); await sleep(1000);
      one().style.transition = 'none';      // the press flash fades over 0.7 s; the end colour is what counts
      ok('1. back online: the gold button is back and pressable', !one().disabled && !one().classList.contains('off') && getComputedStyle(one()).backgroundColor === GOLD, one().className + ' ' + one().disabled + ' ' + getComputedStyle(one()).backgroundColor + ' vs ' + GOLD);
    }
    if (st === 'kids') {
      ok('1. kids mode: the button is grey, not pressable, labelled "Kids mode on"', one().disabled && one().classList.contains('off') && /Kids mode on/.test(one().textContent));
      window.__req.length = 0; one().click(); await sleep(50);
      ok('1. kids mode: pressing it sends nothing', sends().length === 0);
    }
    if (st === 'after-drive') {
      const a = window.__fx.library.races[0];
      const tile = 'kind ' + txt('.after .tl') + ' | ' + txt('.after .pos') + ' ' + txt('.after .tp .of') + ' ' + txt('.after .tp .up') + ' | ' + txt('.after .inc') + ' ' + txt('.after .ir') + ' | ' + txt('.after .best') + ' ' + txt('.after .pbref');
      ok('1. after a race: the result tile in Fmt.result\'s form: RACE, P3 /19 ▲6 (green), 2x, iR EST +18 (green), 1:33.512 against PB 1:33.012, REVIEW (' + tile + ')',
        vis(q('.after')) && tile === 'kind RACE | P3 /19 ▲6 | 2x iR EST+18 | 1:33.512 PB 1:33.012' && q('.after .ir').classList.contains('up') && !q('.after .best').classList.contains('pb') && /review/i.test(txt('.after button')), tile);
      ok('1. after a race: the finish is the 96 px number, the rest 36 px or 24 px', getComputedStyle(q('.after .pos')).fontSize === '96px' && getComputedStyle(q('.after .tp .up')).fontSize === '36px' && getComputedStyle(q('.after .best')).fontSize === '36px', getComputedStyle(q('.after .pos')).fontSize);
      ok('1. after a race: no sentence and no file size in the tile', !/\bGB\b|\bMB\b|\.\s/.test(txt('.after')) && txt('.after').split(/\s+/).length <= 14, txt('.after'));
      ok('1. after a drive: MY RACES does not repeat the card\'s race (two rows, the older ones)', [...document.querySelectorAll('#page .mine .mr')].map(r => r.dataset.id).join() === window.__fx.library.races.slice(1, 3).map(r => r.id).join());
      q('.after button').click();
      ok('1. REVIEW opens REVIEW for this race (its start time)', window.__go.join() === 'review@' + a.startMs, window.__go.join());
      ok('1. the card\'s start is kept in sessionStorage (the drive appeared now)', mem().newestId === a.id && mem().newestAt === window.__now, JSON.stringify(mem()));
      window.__unmount(); M.Mem.reset(); window.__mount(); await sleep(300);
      ok('1. a reload (unmount, mount from sessionStorage) keeps the card', vis(q('.after')));
      window.__now += 11 * 60000; await sleep(1100);
      ok('1. ten minutes later the card goes by itself (five rows again)', !vis(q('.after')) && document.querySelectorAll('#page .mine .mr').length === 5);
    }
    if (st === 'after-practice') { const a = window.__fx.library.races[0]; ok('1. after a practice: PRACTICE, 14 laps, 1x, ' + F.lap(a.best) + ' against PB 1:33.012, no finish', txt('.after .tl') === 'Practice' && txt('.after .tc') === '14 laps1x' && txt('.after .best') === F.lap(a.best) && txt('.after .pbref') === 'PB 1:33.012' && !q('.after .pos'), txt('.after')); }
    if (st === 'after-race-pb') {
      ok('1. a race that set a new PB: P4 /22, ▼2 in red, 0x, no iR, 1:32.875 in green with PB', txt('.after .pos') === 'P4' && txt('.after .tp .of') === '/22' && txt('.after .tp .down') === '▼2' && txt('.after .inc') === '0x' && !q('.after .ir') && txt('.after .best') === '1:32.875' && q('.after .best').classList.contains('pb') && txt('.after .pbtag') === 'PB' && !q('.after .pbref'), txt('.after'));
      ok('1. places lost are drawn red (the loss colour)', getComputedStyle(q('.after .tp .down')).color === LOSS, getComputedStyle(q('.after .tp .down')).color);
      ok('1. the new PB is green (the gain colour), the old best is not', getComputedStyle(q('.after .best')).color === (() => { const p = document.createElement('i'); p.style.color = 'var(--gain)'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; })());
    }
    if (st === 'after-race-noresult') ok('1. a race with no result yet: P– and nothing made up (no places gained, no incidents, no iR); the lap against the PB', txt('.after .pos') === 'P–' && !q('.after .tp .of') && !q('.after .tp .up, .after .tp .down, .after .tp .same') && !q('.after .inc') && !q('.after .ir') && txt('.after .best') === '1:33.900' && txt('.after .pbref') === 'PB 1:33.012', txt('.after'));
    if (st === 'pb-here') {
      const n = window.__fx.official.next;
      ok('1. your best here: the next race shows his PB in that car at that track (PB 1:41.234), not another car\'s or another track\'s', txt('.now .nx.big .pb') === 'PB 1:41.234', txt('.now .nx.big') + ' / ' + n.car + ' @ ' + n.track);
      ok('1. only the next race carries it (one PB line)', document.querySelectorAll('#page .now .pb').length === 1);
      ok('1. bestHere: same car and track only; two layouts need the layout', M.bestHere([{ car: 'A', track: 'Road Atlanta', config: 'Full', best: 90 }], 'A', 'Michelin Raceway Road Atlanta', 'Full').best === 90 &&
        M.bestHere([{ car: 'B', track: 'Road Atlanta', config: 'Full', best: 90 }], 'A', 'Road Atlanta', 'Full') === null &&
        M.bestHere([{ car: 'A', track: 'Road Atlanta', config: 'Full', best: 90 }, { car: 'A', track: 'Road Atlanta', config: 'Short', best: 60 }], 'A', 'Road Atlanta', 'Short').best === 60 &&
        M.bestHere([], 'A', 'Road Atlanta', '') === null);
    }
    if (st === 'rig-on-idle') ok('1. no PB for the next race\'s car there: no PB line', !q('.now .pb'));
    if (st === 'drive-loading') ok('1. DRIVE mid-way: the gold button says LOADING, cannot be pressed, no failure line', txt('.rig .one') === 'Loading' && one().disabled && !vis(q('.rig .fail')), txt('.rig'));
    if (st === 'drive-failed') ok('1. DRIVE failed while loading: FAILED · LOADING beside the button, which says RETRY and can be pressed', txt('.rig .fail') === 'Failed' + DOT + 'Loading' && vis(q('.rig .fail')) && /^Retry/.test(one().textContent) && !one().disabled, txt('.rig'));
    if (st === 'rig-problem') {
      ok('1. a rig problem: its name and the state in words (OVERLAYS OFF, no sentence), a red dot and FIX IT (outlined, not gold)', txt('.rig .line') === 'Overlays off' && q('.rig .dot').className === 'dot bad' && vis(q('.rig .fix')) && getComputedStyle(q('.rig .fix')).backgroundColor !== GOLD, txt('.rig .line'));
      window.data.state.health.apps.find(a => a.id === 'overlays').state = 'ok'; push({ health: true }); await sleep(50);
      ok('1. H2 a fault only the Doctor sees: its label (OVERLAYS OFF), FIX', /^OVERLAYS OFF/.test(txt('.rig .line')) && vis(q('.rig .fix')), txt('.rig .line'));
      window.data.state.health.apps.find(a => a.id === 'overlays').state = 'off';
      window.__req.length = 0; q('.rig .fix').click(); await sleep(50); q('.rig .fix').click(); await sleep(50);
      ok('1. FIX IT asks the doctor once, the way that does not put the old list on screen (doctorfix with the item id)', sends().join(' ') === '/api/do?c=doctorfix&a=overlays_running', sends().join(' '));
      window.data.state.doctor.running = true; push({ doctor: true }); await sleep(50);
      ok('1. while the doctor runs: CHECKING, FIX IT shown but not pressable', /^Checking$/.test(txt('.rig .line')) && vis(q('.rig .fix')) && q('.rig .fix').disabled, txt('.rig .line'));
      window.data.state.doctor.running = false; window.data.state.doctor.items = window.data.state.doctor.items.filter(i => i.state !== 'bad');
      window.data.state.health.apps.find(a => a.id === 'overlays').state = 'ok'; window.data.state.doctor.ask = 'Overlays would not start: ask Claude'; push({ doctor: true, health: true }); await sleep(50);
      ok('1. something only he can do (the doctor\'s ask): its label OVERLAYS WONT START, no FIX', txt('.rig .line') === "OVERLAYS WON'T START" && !vis(q('.rig .fix')), txt('.rig .line'));
    }
  }

  // ---------------- W8-P (findings-pass-6 idea 2): an AI weekend's one line under the gold button ----------------
  {
    const realPick = H.pick;
    // the pick as W8-D's AGAIN gives it (mode aiagain, car and track, no line of its own); until it lands pick() cannot make one
    const aiPick = () => ({ drive: true, mode: 'aiagain', label: 'Again', car: 'Toyota GR86', track: 'Lime Rock Park', busy: 'Choosing car' });
    const lineNow = async () => { H.drawButton(); await sleep(300); return txt('.rig .one span'); };
    await use('ai-again'); H.pick = aiPick; H.aiAsk = 0; H.ai = null; H.aiKey = ''; window.__req.length = 0;   // W8-E: the mount's own AGAIN already asked once
    let l = await lineNow();
    ok('W8-P an AI weekend: GR86 · Lime Rock · Low · 12 Cars · 15 Laps (the pick, the saved level, the pick\'s cars and laps), in that order', l === 'GR86' + DOT + 'Lime Rock' + DOT + 'low' + DOT + '12 cars' + DOT + '15 laps', l);
    ok('W8-P the line is in capitals on screen and fits the button', getComputedStyle(q('.rig .one span')).textTransform === 'uppercase' && q('.rig .one span').scrollWidth <= q('.rig .one').clientWidth, q('.rig .one span').scrollWidth + '/' + q('.rig .one').clientWidth);
    ok('W8-P the line takes one /ailevel read, not one per redraw', window.__req.filter(u => u === '/ailevel').length === 1, window.__req.filter(u => u === '/ailevel').length);
    await use('ai-again', fx => { delete fx.state.mydrive.pick.cars; delete fx.state.mydrive.pick.laps; fx.ailevel = { ready: true, mode: 'range', level: 'low', min: 25, max: 50 }; }); H.pick = aiPick; H.aiAsk = 0; H.ai = null; H.aiKey = '';
    l = await lineNow();
    ok('W8-P a pick without cars or laps, a skill range: they are left out, the range stands in for the level (GR86 · Lime Rock · 25-50)', l === 'GR86' + DOT + 'Lime Rock' + DOT + '25-50', l);
    await use('ai-again', fx => { delete fx.state.mydrive.pick.cars; delete fx.state.mydrive.pick.laps; delete fx.ailevel; }); H.pick = aiPick; H.aiAsk = 0; H.ai = null; H.aiKey = '';
    l = await lineNow();
    ok('W8-P no /ailevel answer: car and track only, nothing guessed', l === 'GR86' + DOT + 'Lime Rock', l);
    H.pick = realPick; H.aiAsk = 0;
    await use('rig-on-idle');
    ok('W8-P the ordinary DRIVE AGAIN keeps its own line and never asks /ailevel', txt('.rig .one span') === 'GR86' + DOT + 'Road Atlanta' && !window.__req.includes('/ailevel'), txt('.rig .one span'));
  }

  // ---------------- P2 (findings-live-2 items 1, 4, 16): MY RACES with real data ----------------
  const blipAt = window.__now0 - 1200000, abAt = window.__now0 - 600000, pAt = window.__now0 - 2400000;
  await use('rig-on-idle', fx => {
    fx.library.races = [
      { id: 'ab', track: 'Virginia International Raceway', car: 'Mazda MX-5 Cup', type: 'Race', isRace: true, startMs: abAt, sec: 95, laps: 1, counted: 0, best: 0, start: 12, finish: 12, field: 12, state: { kind: 'none' } },
      { id: 'blip', track: 'Virginia International Raceway', car: 'Mazda MX-5 Cup', type: 'Practice', isRace: false, startMs: blipAt, sec: 40, laps: 0, counted: 0, best: 0, start: 0, finish: 0, field: 0, state: { kind: 'none' } },
      { id: 'pq', track: 'Virginia International Raceway', car: 'Mazda MX-5 Cup', type: 'Practice', isRace: false, startMs: pAt, sec: 1500, laps: 14, counted: 12, best: 97.712, start: 0, finish: 0, field: 0, state: { kind: 'none' } },
      { id: 'r6', track: 'Virginia International Raceway', car: 'Mazda MX-5 Cup', type: 'Race', isRace: true, startMs: window.__now0 - 86400000, sec: 1500, laps: 12, counted: 10, best: 97.385, start: 12, finish: 6, field: 12, state: { kind: 'none' } },
      { id: 'ab2', track: 'Virginia International Raceway', car: 'Mazda MX-5 Cup', type: 'Race', isRace: true, startMs: window.__now0 - 2 * 86400000, sec: 90, laps: 1, counted: 0, best: 0, start: 11, finish: 12, field: 12, state: { kind: 'none' } },
      { id: 'old', track: 'Lime Rock Park', car: 'Mazda MX-5 Cup', type: 'Race', isRace: true, startMs: window.__now0 - 5 * 86400000, sec: 1500, laps: 14, counted: 14, best: 58.571, start: 9, finish: 4, field: 16, state: { kind: 'none' } }];
  });
  {
    const mr = [...document.querySelectorAll('#page .mine .mr')], res = e => e.querySelector('.res').textContent.replace(/\s+/g, ' ').trim();
    ok('P2 (item 1) MY RACES leaves out the abandoned restarts (one lap, no lap time, filed P12 /12) and (item 4) the 0-lap session: practice, P6, P4', mr.map(r => r.dataset.id).join() === 'pq,r6,old', mr.map(r => r.dataset.id).join());
    ok('P2 Fmt.abandoned: laps 1 + no best + a race = yes; a practice, a race with a lap time, a 12-lap race = no', F.abandoned({ isRace: true, laps: 1, best: 0 }) && F.abandoned({ isRace: true, laps: 0, best: null }) && !F.abandoned({ isRace: false, laps: 1, best: 0 }) && !F.abandoned({ isRace: true, laps: 1, best: 97.1 }) && !F.abandoned({ isRace: true, laps: 12, best: 0 }));
    // P4 (findings-pass-4 item 10): a practice row leads with its best clean lap, as a race leads with its place
    const pk = mr[0] && mr[0].querySelector('.lapt'), pl = mr[0] && mr[0].querySelector('.pl');
    ok('P4 (item 10) a practice row: the best clean lap 1:37.712 at 56 px --ink, PRACTICE · 14 LAPS beside it at 24 px caps --ink-3', !!pk && !!pl && pk.textContent.trim() === F.lap(97.712) && getComputedStyle(pk).fontSize === '56px' && getComputedStyle(pk).color === colour('--ink') &&
      pl.textContent.trim() === 'Practice' + DOT + '14 laps' && getComputedStyle(pl).fontSize === '24px' && getComputedStyle(pl).color === colour('--ink-3') && getComputedStyle(pl).textTransform === 'uppercase' && Math.round(pl.getBoundingClientRect().right) <= 1824, mr[0] ? res(mr[0]) + ' ' + (pl && pl.getBoundingClientRect().right) : '');
    ok('P4 (item 10) the practice row\'s time sits where a race row\'s place sits (same left, same size)', !!pk && Math.abs(pk.getBoundingClientRect().left - mr[1].querySelector('.pos').getBoundingClientRect().left) < 1 && getComputedStyle(pk).fontSize === getComputedStyle(mr[1].querySelector('.pos')).fontSize);
    const ds = mr.map(r => r.querySelector('.d').textContent);
    ok('P2 (items 4, 16) every row\'s line is the short track · Fmt.whenShort (TODAY 12:30 / YESTERDAY / SAT 9 NOV): no orphan separator', ds.every(d => !/^\s*·|·\s*$/.test(d) && /(TODAY|YESTERDAY|[A-Z]{3} \d{1,2} [A-Z]{3}) \d\d:\d\d$/.test(d)) && ds[0] === 'Virginia' + DOT + F.whenShort(pAt, window.__now), ds.join(' | '));
  }
  await use('rig-on-idle', fx => { fx.library.races.forEach(r => { r.track = ''; }); });
  ok('P2 (item 4) a row with no track name has no orphan separator: just the time', [...document.querySelectorAll('#page .mine .mr .d')].every(d => !/·/.test(d.textContent) && /\d\d:\d\d$/.test(d.textContent)), [...document.querySelectorAll('#page .mine .mr .d')].map(d => d.textContent).join(' | '));
  // W15-E: the iRating change after FROM Pn / the position, as REVIEW shows it (sign, gain and loss colours); absent when the library has none
  await use('rig-on-idle', fx => { const rs = fx.library.races.filter(r => r.isRace && r.finish > 0); rs.forEach(r => { r.ir = null; }); if (rs[0]) rs[0].ir = 41; if (rs[1]) rs[1].ir = -23; if (rs[2]) rs[2].ir = 0; });
  {
    const rows = [...document.querySelectorAll('#page .mine .mr')].filter(r => r.querySelector('.pos')), ir = r => r.querySelector('.ir');
    const t = r => ir(r) ? ir(r).textContent.trim() : '';
    ok('1. W15-E a race row carries the iR change after the place: iR EST +41 in the gain colour, iR EST −23 in the loss colour, iR EST 0 dim', rows.length >= 3 && t(rows[0]) === 'iR EST +41' && getComputedStyle(ir(rows[0])).color === colour('--gain') && t(rows[1]) === 'iR EST −23' && getComputedStyle(ir(rows[1])).color === colour('--loss') && t(rows[2]) === 'iR EST 0' && getComputedStyle(ir(rows[2])).color === colour('--ink-2'), rows.map(t).join('|'));
    ok('1. W15-E the iR text sits after the place and its FROM / arrow on the same line; a practice row has none', rows.every(r => !ir(r) || (ir(r).previousElementSibling && ir(r).getBoundingClientRect().left >= ir(r).previousElementSibling.getBoundingClientRect().right - 1 && Math.abs(ir(r).getBoundingClientRect().bottom - r.querySelector('.pos').getBoundingClientRect().bottom) < 14)) && ![...document.querySelectorAll('#page .mine .mr .lapt')].some(l => l.closest('.mr').querySelector('.ir')));
    // W16-E: the gap from the end of "iR" to the first number is the same for + and the wider minus (within 2 px)
    const gap = e => { const a = e.firstChild, d = e.lastChild, r1 = document.createRange(), r2 = document.createRange(); r1.setStart(a, 0); r1.setEnd(a, 2); r2.setStart(d, 0); r2.setEnd(d, 1); return r2.getBoundingClientRect().left - r1.getBoundingClientRect().right; };
    const gp = gap(ir(rows[0])), gm = gap(ir(rows[1]));
    ok('1. W16-E the gap after iR to the first number is the same for iR EST +41 and iR EST −23 (within 2 px)', gp > 0 && Math.abs(gp - gm) <= 2, gp.toFixed(1) + ' vs ' + gm.toFixed(1));
  }
  await use('rig-on-idle', fx => { fx.library.races.forEach(r => { r.ir = null; }); });
  // W46-C: the tile names the kind of race; W46-B: its iR is an estimate (iR EST)
  await use('after-drive', fx => { Object.assign(fx.library.races[0], { official: true, ai: false, sof: 1450, series: 'GR86 CUP', start: 20, field: 20, finish: 12 }); });
  ok('1. W46-C an official race: the tile says OFFICIAL · GR86 CUP over P12 · FROM P20, then SOF 1450 (36 px --ink-2), 2x, iR EST', txt('.after .tl') === 'OFFICIAL · GR86 CUP' && txt('.after .tc .sof') === 'SOF 1450' && txt('.after .tc') === 'SOF 14502xiR EST+18' && getComputedStyle(q('.after .tc .sof')).fontSize === '36px' && getComputedStyle(q('.after .tc .sof')).color === colour('--ink-2') && txt('.after .tc .ir i') === 'iR EST' && txt('.after .tl').split(' · ').every(p => p.split(' ').length <= 5), txt('.after .tl') + ' / ' + txt('.after .tp') + ' / ' + txt('.after .tc'));
  ok('1. W46-C the tile stays inside its box: the place row (P12 · FROM P20) and the facts row (SOF, 2x, iR EST)', ['.after .tp', '.after .tc'].every(s => q(s).scrollWidth <= q(s).clientWidth + 1 && [...q(s).children].every(k => k.getBoundingClientRect().right <= q('.after').getBoundingClientRect().right - 20)), ['.after .tp', '.after .tc'].map(s => q(s).scrollWidth + '/' + q(s).clientWidth).join(' '));
  await use('after-drive', fx => { Object.assign(fx.library.races[0], { official: true, ai: false, sof: 0, series: '' }); });
  ok('1. W46-C official with no series and no SOF: OFFICIAL alone, no SOF', txt('.after .tl') === 'OFFICIAL' && !q('.after .sof'), txt('.after .tl') + ' / ' + txt('.after .tc'));
  await use('after-drive', fx => { Object.assign(fx.library.races[0], { official: false, ai: true, sof: 1450, series: '' }); });
  ok('1. W46-C a race with AI cars: AI RACE, no SOF', txt('.after .tl') === 'AI RACE' && !q('.after .sof'), txt('.after .tl') + ' / ' + txt('.after .tc'));
  ok('1. W46-C Fmt.raceKind: OFFICIAL · GR86 CUP / OFFICIAL / AI RACE / RACE; Fmt.inc 4, 17 = 4x / 17, 4 = 4x',
    F.raceKind({ official: true, series: 'gr86 cup' }) === 'OFFICIAL · GR86 CUP' && F.raceKind({ official: true, series: '' }) === 'OFFICIAL' && F.raceKind({ ai: true }) === 'AI RACE' && F.raceKind({}) === 'RACE' && F.raceKind(null) === 'RACE' &&
    F.inc(4, 17) === '4x / 17' && F.inc(4) === '4x' && F.inc(4, 0) === '4x' && F.inc(null, 17) === F.none &&
    F.resultText({ finish: 12, field: 20, start: 14, inc: 4, incLimit: 17, ir: 18, official: true, sof: 1450 }) === 'P12 /20 ▲2 SOF 1450 4x / 17 iR EST +18' && F.resultText({ finish: 12, field: 20, start: 14, sof: 1450 }) === 'P12 /20 ▲2',
    F.resultText({ finish: 12, field: 20, start: 14, inc: 4, incLimit: 17, ir: 18, official: true, sof: 1450 }));
  await use('rig-on-idle', fx => { fx.library.races.forEach(r => { r.ir = null; }); });
  ok('1. W15-E no iR change in the library: no iR text on any row', document.querySelectorAll('#page .mine .mr').length >= 3 && !document.querySelector('#page .mine .mr .ir'), String(document.querySelectorAll('#page .mine .mr .ir').length));
  // Fmt.whenShort (item 16): the one short form of a drive's time
  {
    const N = new Date(2026, 11, 3, 21, 0).getTime(), at = (dd, h, m) => new Date(2026, 11, 3 + dd, h, m).getTime();
    const w = [F.whenShort(at(0, 20, 43), N), F.whenShort(at(-1, 22, 50), N), F.whenShort(new Date(2026, 11, 5, 18, 15).getTime(), N), F.whenShort(at(1, 19, 15), N), F.whenShort(null, N)];
    ok('P2 Fmt.whenShort: TODAY 20:43 / YESTERDAY 22:50 / SAT 5 DEC 18:15 / TOMORROW 19:15 / – (' + w.join(' | ') + ')', w.join('|') === 'TODAY 20:43|YESTERDAY 22:50|SAT 5 DEC 18:15|TOMORROW 19:15|' + F.none);
  }

  // ---------------- 2. countdown maths ----------------
  const T0 = Date.parse('2026-11-14T12:00:00Z');
  ok('2. P2 one hour ahead exactly: the hero shows 60 MIN (whole minutes above ten), no ring', M.countdown(T0 + 3600000, T0).hero === '60' && M.countdown(T0 + 3600000, T0).unit === 'MIN' && M.countdown(T0 + 3600000, T0).ring === null, JSON.stringify(M.countdown(T0 + 3600000, T0)));
  ok('2. P2 the minutes are cut (14:59 left is 14), ten minutes exactly is 10:00 with no unit, 10:01 is 10 MIN', M.countdown(T0 + 899000, T0).hero === '14' && M.countdown(T0 + 600000, T0).hero === '10:00' && M.countdown(T0 + 600000, T0).unit === '' && M.countdown(T0 + 601000, T0).hero === '10' && M.countdown(T0 + 601000, T0).unit === 'MIN');
  ok('2. H2 one second more than an hour: no hero (the start time leads)', M.countdown(T0 + 3601000, T0).hero === null && M.countdown(T0 + 6129000, T0).hero === null);
  ok('2. H2 4:55 ahead: "4:55" (minutes and seconds, no hour)', M.countdown(T0 + 295000, T0).hero === '4:55');
  ok('2. the ring: 30:01 null, 30:00 = 0, 15:00 = 0.5, 0:01 near 1', M.countdown(T0 + 1801000, T0).ring === null && M.countdown(T0 + 1800000, T0).ring === 0 && M.countdown(T0 + 900000, T0).ring === 0.5 && M.countdown(T0 + 1000, T0).ring > 0.999);
  ok('2. started or past: no hero, no ring', M.countdown(T0, T0).hero === null && M.countdown(T0 - 5000, T0).ring === null);
  ok('2. W9-B Fmt.result from the back of the grid (start = field): P8 · FROM P12 3x iR EST +18 (no triangle, no /12); last from last P12 · FROM P12; a field of one keeps the old form',
    F.resultText({ finish: 8, field: 12, start: 12, inc: 3, ir: 18 }) === 'P8 · FROM P12 3x iR EST +18' && F.result({ finish: 8, field: 12, start: 12 }).map(p => p.k).join() === 'pos,up from' &&
    F.resultText({ finish: 12, field: 12, start: 12 }) === 'P12 · FROM P12' && F.result({ finish: 12, field: 12, start: 12 })[1].k === 'same from' && F.resultText({ finish: 1, field: 1, start: 1 }) === 'P1 /1 =',
    F.resultText({ finish: 8, field: 12, start: 12, inc: 3, ir: 18 }));
  ok('2. a part second rounds down (4:55.9 = 4:55; 12:34.9 = 12 MIN)', M.countdown(T0 + 295900, T0).hero === '4:55' && M.countdown(T0 + 754900, T0).hero === '12');
  ok('2. H2 Fmt.result: P8 /12 ▲4 3x iR EST +18; held =; lost ▼2; unknown finish P– and nothing else about the place; unknown incidents and iR left out',
    F.resultText({ finish: 8, field: 13, start: 12, inc: 3, ir: 18 }) === 'P8 /13 ▲4 3x iR EST +18' && F.resultText({ finish: 5, field: 9, start: 5 }) === 'P5 /9 =' && F.resultText({ finish: 7, start: 5, inc: 0, ir: -7 }) === 'P7 ▼2 0x iR EST −7' && F.resultText({ finish: 0, field: 12, start: 3, inc: 1 }) === 'P– 1x' && F.resultText({ finish: 2, field: 0, start: 0, inc: null, ir: null }) === 'P2',
    [F.resultText({ finish: 8, field: 13, start: 12, inc: 3, ir: 18 }), F.resultText({ finish: 5, field: 9, start: 5 }), F.resultText({ finish: 7, start: 5, inc: 0, ir: -7 }), F.resultText({ finish: 0, field: 12, start: 3, inc: 1 })].join(' | '));
  ok('2. H2 Fmt.result parts carry their kinds (pos, of, up / down / same, inc, ir up)', JSON.stringify(F.result({ finish: 8, field: 13, start: 12, inc: 3, ir: 18 }).map(p => p.k)) === '["pos","of","up","inc","ir up"]');
  const shorts = ['Virginia International Raceway', 'Road America', 'Sebring International Raceway', 'Michelin Raceway Road Atlanta', 'Lime Rock Park - Full Course', 'Okayama International Circuit', 'Circuit de Spa-Francorchamps', 'Daytona International Speedway', 'Brands Hatch Circuit', 'Watkins Glen International'].map(F.trackShort);
  ok('2. H2 Fmt.trackShort: ' + shorts.join(', '), shorts.join('|') === 'Virginia|Road America|Sebring|Road Atlanta|Lime Rock|Okayama|Spa|Daytona|Brands Hatch|Watkins Glen');
  ok('2. H2 Fmt.carShort / seriesShort / gained: GR86, 911 GT3 Cup, MX-5 Cup; Porsche Cup; ▲5 ▼3 =', F.carShort('Toyota GR86') === 'GR86' && F.carShort('Porsche 911 GT3 Cup (992.1)') === '911 GT3 Cup' && F.carShort('Global Mazda MX-5 Cup') === 'MX-5 Cup' && F.seriesShort('Porsche Cup by Fanatec') === 'Porsche Cup' && F.gained(9, 4) === '▲5' && F.gained(2, 5) === '▼3' && F.gained(4, 4) === '=' && F.gained(0, 4) === F.none);
  ok('2. H2 the button\'s second line is 28 characters at most, the car giving way first', H.sub('Porsche 911 GT3 Cup (992.1) Clubsport Edition', 'Hockenheimring Baden-Württemberg').length <= 28 && H.sub('Toyota GR86', 'Road America') === 'GR86' + DOT + 'Road America', H.sub('Porsche 911 GT3 Cup (992.1) Clubsport Edition', 'Hockenheimring Baden-Württemberg'));
  const d = new Date(T0 + 4500000);
  ok('2. local time: 13:15 UTC shows as this PC\'s own clock (' + M.localTime(T0 + 4500000) + ')', M.localTime(T0 + 4500000) === String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0'));
  ok('2. local days: Today / Tomorrow / Yesterday / a date', M.localDay(T0, T0) === 'Today' && M.localDay(T0 + 86400000, T0) === 'Tomorrow' && M.localDay(T0 - 86400000, T0) === 'Yesterday' && /^[A-Z][a-z]{2} \d{1,2} [A-Z][a-z]{2}$/.test(M.localDay(T0 + 4 * 86400000, T0)), M.localDay(T0 + 4 * 86400000, T0));
  ok('2. place: P4 of 19, P3 from P9, unknown says nothing, no grid = P5 of 20', M.place({ finish: 4, field: 19, start: 7 }) === 'P4 of 19' && M.place({ finish: 3, start: 9, field: 19 }, true) === 'P3 from P9' && M.place({ finish: 0, start: 9 }) === '' && M.place({ finish: 5, start: 0, field: 20 }, true) === 'P5 of 20');
  ok('2. sameTrack as officialcore: Road Atlanta = Michelin Raceway Road Atlanta, not Road America', M.sameTrack('Road Atlanta - Full Course', 'Michelin Raceway Road Atlanta') && !M.sameTrack('Road America', 'Road Atlanta'));

  // ---------------- 3. the one button ----------------
  await use('rig-off'); window.__req.length = 0; one().click(); await sleep(50); one().click(); await sleep(50);
  ok('3. RIG ON sends key rig-on once (a second press while busy is ignored) and says what it is doing', sends().join(' ') === '/api/do?c=key&a=rig-on' && /Turning on/.test(one().textContent) && one().disabled, sends().join(' ') + ' / ' + one().textContent);
  await use('session-garage'); window.__req.length = 0; one().click(); await sleep(50);
  ok('3. DRIVE in a session sends key go (the deck\'s GO)', sends().join(' ') === '/api/do?c=key&a=go' && /Getting in/.test(one().textContent), sends().join(' '));

  // P4 (findings-pass-4 item 6, PLAN 11's decision): from ten minutes before his official race the gold button leads to the race
  {
    const at = fx => Date.parse(fx.official.next.t);
    await use('race-owned', fx => { window.__now = at(fx) - 7 * 60000; });
    const n = H.upcoming(), sp = q('.rig .one span');
    ok('P4 (item 6) 7 minutes before his race: the gold button reads OFFICIAL · 7:00 (P5: the form of the hero) over the series and track (caps), pressable', label() === 'Official' && txt('.rig .one span') === F.seriesShort(n.series) + DOT + F.trackShort(n.track) &&
      getComputedStyle(one()).textTransform === 'uppercase' && !!sp && getComputedStyle(sp).textTransform === 'uppercase' && !one().disabled && golds().length === 1 && golds()[0] === one(), one().textContent);
    window.__req.length = 0; one().click(); await sleep(50);
    ok('P4 the press opens iRacing\'s Official page on that series: ofdry with the series id (irdeck official register --dry finds it, never registers); OPENING IRACING', /^o[0-9a-f]{8}$/.test(n.id || '') && sends().join(' ') === '/api/do?c=ofdry&a=' + n.id && /Opening iRacing/.test(one().textContent), sends().join(' ') + ' / ' + n.id);
    // W44-A: irdeck now speaks for the press (key "official"): OPENING IRACING (wait) keeps the word, the answer (ok or refused) ends it
    const seq0 = (window.data.state.keymsg || {}).seq || 0;
    window.data.state.keymsg = { seq: seq0 + 1, key: 'official', text: 'OPENING IRACING', kind: 'wait', at: Date.now() }; push({ keymsg: true }); await sleep(50);
    const keptWord = /Opening iRacing/.test(one().textContent);
    window.data.state.keymsg = { seq: seq0 + 2, key: 'official', text: 'IRACING APP PAUSED', kind: 'no', at: Date.now() }; push({ keymsg: true }); await sleep(50);
    ok('W44-A the button keeps OPENING IRACING while irdeck says it is opening, and goes back to OFFICIAL the moment the press answers (page open or refused)', keptWord && label() === 'Official' && !one().disabled, one().textContent);
    H.busyUntil = 0; H.drawButton(); window.__now = at(window.__fx) - 6 * 60000 - 30000; await sleep(1100);
    ok('P5 W10-D the hero counts down alone: OFFICIAL without the time, the hero 6:30', label() === 'Official' && txt('.now .nx.big .v') === '6:30', label() + ' / ' + txt('.now .nx.big .v'));
    // P5 (findings-pass-5 section 1 item 6, PLAN 12): one countdown source, the hero and the button flip in the same second
    window.__now = at(window.__fx) - 601000; await sleep(1100);
    ok('P5 at 10:01 the hero reads 10 MIN and the button still DRIVE (no window yet)', txt('.now .nx.big .v') === '10MIN' && label() === 'Drive', txt('.now .nx.big .v') + ' / ' + label());
    window.__now = at(window.__fx) - 600000; await sleep(1100);
    ok('P5 at 10:00 both flip together: the hero 10:00 and OFFICIAL · 10:00', txt('.now .nx.big .v') === '10:00' && label() === 'Official', txt('.now .nx.big .v') + ' / ' + label());
    window.__now = at(window.__fx) - 295000; await sleep(1100);
    ok('P5 at 4:55 the same words in both places: 4:55', txt('.now .nx.big .v') === '4:55' && label() === 'Official', txt('.now .nx.big .v') + ' / ' + label());
    window.__now = at(window.__fx) - 45000; await sleep(1100);
    ok('P4 the last minute in seconds: OFFICIAL · 0:45', label() === 'Official', label());
    window.__now = at(window.__fx) + 5000; await sleep(1100);
    ok('P4 once the start has passed the practice pick returns (DRIVE · PRACTICE ...)', label() === 'Drive' && /^Practice/.test(txt('.rig .one span')), one().textContent);
    await use('race-owned', fx => { window.__now = at(fx) - 11 * 60000; });
    ok('P4 eleven minutes before: still DRIVE (the window is ten minutes)', label() === 'Drive', one().textContent);
    await use('race-owned', fx => { window.__now = at(fx) - 7 * 60000; fx.official.next.id = ''; });
    window.__req.length = 0; one().click(); await sleep(50);
    ok('P4 no series id from irdash: the press is the OFFICIAL key\'s own (key official: the Official page)', sends().join(' ') === '/api/do?c=key&a=official', sends().join(' '));
    // in a session: a Test Drive (WeekendInfo.Official 0) inside the ten minutes greys DRIVE; the official session keeps it
    await use('session-garage', fx => { fx.state.session.WeekendInfo.Official = 0; });
    ok('P4 in a Test Drive 10 minutes before his race: DRIVE goes grey (OFFICIAL · 10:00 under it), not gold, not pressable', label() === 'Drive' && one().disabled && one().classList.contains('off') && txt('.rig .one span') === 'Official' + DOT + '10:00' && golds().length === 0, one().textContent);
    window.__req.length = 0; one().click(); await sleep(50);
    ok('P4 ... a press on the grey DRIVE sends nothing', sends().length === 0, sends().join(' '));
    await use('session-garage', fx => { fx.state.session.WeekendInfo.Official = 1; });
    ok('P4 in the official session itself: DRIVE stays gold and pressable', label() === 'Drive' && !one().disabled && golds().length === 1, one().textContent);
    ok('P4/P5 officialSoon (pure): 600 s in, 601 s out, 0 out; the hero form (Fmt.left): 6:59, 0:45',!!M.officialSoon({ t: new Date(1e12 + 600000).toISOString() }, 1e12) && !M.officialSoon({ t: new Date(1e12 + 601000).toISOString() }, 1e12) && !M.officialSoon({ t: new Date(1e12).toISOString() }, 1e12) &&
      M.officialSoon({ t: new Date(1e12 + 419000).toISOString() }, 1e12).left === '6:59' && M.officialSoon({ t: new Date(1e12 + 45000).toISOString() }, 1e12).left === '0:45');
  }
  await use('no-pick');
  ok('3. rig on, irdash\'s pick knows no car (no drives, nothing chosen): START (test drive the last one)', /^Start/.test(one().textContent), one().textContent);
  window.__req.length = 0; one().click(); await sleep(50);
  ok('3. START sends key test-drive-last', sends().join(' ') === '/api/do?c=key&a=test-drive-last', sends().join(' '));

  // H2 DRIVE / DRIVE AGAIN: one call (mddrive: irdash's MY DRIVE pick chooses and starts, the deck's DRIVE key the same); MY DRIVE's
  // pushed state (the state's mydrive part) moves the button; the page never asks /mydrive and never picks the car itself
  const PRESS = '/api/do?c=mddrive';
  const RED = (() => { const p = document.createElement('i'); p.style.color = 'var(--danger)'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; })();
  const md = o => { const pick = window.data.state.mydrive && window.data.state.mydrive.pick; window.data.state.mydrive = Object.assign({ choice: { has: true, car: 'Toyota GR86', track: 'Road Atlanta' }, busy: '', phase: '', msg: '', pick: pick }, o); push({ mydrive: true }); };
  await use('rig-on-idle');
  window.__req.length = 0; one().click(); await sleep(100);
  ok('3. DRIVE AGAIN: CHOOSING CAR on the button, not pressable; one mddrive, nothing else (no mdpick, no mdstart from the page)', label() === 'Choosing car' && one().disabled && sends().join(' ') === PRESS, label() + ' / ' + sends().join(' '));
  push({ mydrive: true }); await sleep(50);
  ok('3. nothing from irdash yet: still CHOOSING CAR, nothing more sent', sends().join(' ') === PRESS && label() === 'Choosing car', sends().join(' '));
  md({ busy: 'start' }); await sleep(50);
  ok('3. irdash has taken it (its START lane busy): OPENING IRACING, still one call', sends().join(' ') === PRESS && label() === 'Opening iRacing', sends().join(' ') + ' / ' + label());
  md({ busy: 'start' }); await sleep(50);
  ok('3. the same push again sends nothing more', sends().join(' ') === PRESS, sends().join(' '));
  const seen = [];
  for (const ph of ['setup', 'loading', 'joining']) { md({ busy: 'start', phase: ph }); await sleep(50); seen.push(label() + (one().disabled ? '' : ' (pressable!)')); }
  ok('3. the steps on the button: OPENING IRACING, LOADING, IN THE CAR, never pressable', seen.join(' | ') === 'Opening iRacing | Loading | In the car', seen.join(' | '));
  ok('3. every step is two words or fewer and no sentence', ['Choosing car', 'Opening iRacing', 'Loading', 'In the car'].every(w => w.split(' ').length <= 3 && !/\./.test(w)));
  md({ phase: 'failed', msg: "Loaded, but couldn't get in the car." }); await sleep(50);
  ok('3. a failure names the step in red beside the button: FAILED · IN THE CAR', vis(q('.rig .fail')) && txt('.rig .fail') === 'Failed' + DOT + 'In the car' && getComputedStyle(q('.rig .fail')).color === RED, txt('.rig .fail') + ' ' + getComputedStyle(q('.rig .fail')).color);
  one().style.transition = 'none';
  ok('3. the same gold button says RETRY and can be pressed; MY DRIVE\'s sentence is not shown', label() === 'Retry' && !one().disabled && getComputedStyle(one()).backgroundColor === GOLD && txt('.rig').indexOf("couldn't") < 0, label() + ' / ' + txt('.rig'));
  window.__req.length = 0; one().click(); await sleep(100);
  ok('3. RETRY starts again (mddrive, CHOOSING CAR) and the failure line goes', sends().join(' ') === PRESS && label() === 'Choosing car' && !vis(q('.rig .fail')), sends().join(' ') + ' / ' + label());
  md({ phase: 'failed', msg: "Loaded, but couldn't get in the car." }); await sleep(50);
  ok('3. the old failure still on show (MY DRIVE keeps it 20 s) does not count as this press\'s result', label() === 'Choosing car' && !vis(q('.rig .fail')), label());
  md({ busy: 'start' }); await sleep(50);
  ok('3. then irdash takes it: OPENING IRACING', label() === 'Opening iRacing' && !vis(q('.rig .fail')), label());
  md({ busy: 'start', phase: 'setup' }); await sleep(50); md({ busy: '', phase: 'joining' }); await sleep(50);
  ok('3. in the car (MY DRIVE finished): the button is done, DRIVE AGAIN', label() === 'Drive again' && !one().disabled && !vis(q('.rig .fail')), label());
  ok('3. the page never asked /mydrive (no poll)', window.__req.indexOf('/mydrive') < 0, window.__req.join(' '));
  await use('rig-on-idle'); window.__req.length = 0; one().click(); await sleep(10500);
  ok('3. irdash never takes it: after 10 s FAILED · CHOOSING CAR and RETRY, one call, no poll', txt('.rig .fail') === 'Failed' + DOT + 'Choosing car' && label() === 'Retry' && sends().join(' ') === PRESS && window.__req.indexOf('/mydrive') < 0, txt('.rig') + ' / ' + sends().join(' '));
  ok('3. the failure stays a minute, then the button is DRIVE AGAIN', (await sleep(60500), label() === 'Drive again' && !vis(q('.rig .fail'))), label());
  await use('race-owned'); window.__req.length = 0; one().click(); await sleep(100);
  ok('3. H2 DRIVE before his race is the same one call (irdash knows which car)', sends().join(' ') === PRESS && label() === 'Choosing car', sends().join(' '));
  md({ busy: 'start' }); await sleep(20500);
  ok('3. START never answered (no phase in 20 s): FAILED · OPENING IRACING', txt('.rig .fail') === 'Failed' + DOT + 'Opening iRacing' && label() === 'Retry', txt('.rig'));

  // W8-D (findings-pass-6 item 1): a run HOME did not start (the deck's START on the AI RACE screen): no H.run, only MY DRIVE's own
  // phase and when irdeck wrote it (irdash's mydrive.run). Newer than its step time = the busy word; older = ignored; failed = the red step.
  await use('rig-on-idle');
  const mdr = (phase, ago, msg) => { window.data.state.mydrive = Object.assign({}, window.data.state.mydrive, { busy: '', phase: '', msg: '', run: { phase: phase, msg: msg || '', at: Date.now() - ago } }); push({ mydrive: true }); };
  mdr('setup', 1000); await sleep(50);
  ok('3. W8-D a run the deck started (no H.run): OPENING IRACING on the gold button, greyed busy, not pressable, nothing sent', !H.run && label() === 'Opening iRacing' && one().disabled && one().classList.contains('busy') && sends().length === 0, label() + ' / ' + one().className + ' / ' + sends().join(' '));
  const seen2 = [];
  for (const ph of ['loading', 'skipping', 'joining']) { mdr(ph, 1000); await sleep(50); seen2.push(label() + (one().disabled ? '' : ' (pressable!)')); }
  ok('3. W8-D its steps: LOADING, SKIPPING, IN THE CAR, never pressable', seen2.join(' | ') === 'Loading | Skipping | In the car', seen2.join(' | '));
  mdr('done', 500); await sleep(50);
  ok('3. W8-D done (in the race car): the button is DRIVE AGAIN again, pressable, no failure', label() === 'Drive again' && !one().disabled && !vis(q('.rig .fail')), label());
  mdr('loading', 241000); await sleep(50);
  ok('3. W8-D a phase older than its step time (LOADING written 241 s ago, its time 240 s) is ignored', label() === 'Drive again' && !one().disabled && !vis(q('.rig .fail')), label());
  mdr('skipping', 119000); await sleep(50);
  ok('3. W8-D SKIPPING holds for its 120 s (written 119 s ago: still busy)', label() === 'Skipping' && one().disabled, label());
  mdr('skipping', 121000); await sleep(50);
  ok('3. W8-D ... and not after (121 s ago: DRIVE AGAIN)', label() === 'Drive again' && !one().disabled, label());
  mdr('skipping', 2000); await sleep(50); mdr('failed', 500, 'In practice, not at the race'); await sleep(50);
  ok('3. W8-D a skip that stopped: FAILED · SKIPPING in red beside the gold button, which can be pressed', vis(q('.rig .fail')) && txt('.rig .fail') === 'Failed' + DOT + 'Skipping' && getComputedStyle(q('.rig .fail')).color === RED && !one().disabled, txt('.rig'));
  push({ mydrive: true }); await sleep(50);
  ok('3. W8-D the same failure pushed again is the same one (still there, not restarted)', vis(q('.rig .fail')) && H.failUntil === window.data.state.mydrive.run.at + 60000, txt('.rig'));
  await use('rig-on-idle'); mdr('failed', 2000, 'Loaded, but not in the car yet'); await sleep(50);
  ok('3. W8-D a failure seen without its step (HOME opened late): the step from its words, FAILED · IN THE CAR', txt('.rig .fail') === 'Failed' + DOT + 'In the car', txt('.rig'));
  await use('rig-on-idle'); mdr('failed', 61000, 'In practice, not at the race'); await sleep(50);
  ok('3. W8-D a failure over a minute old is ignored', !vis(q('.rig .fail')) && label() === 'Drive again', txt('.rig'));
  await use('rig-on-idle'); window.__req.length = 0; one().click(); await sleep(50); mdr('loading', 1000); await sleep(50);
  ok('3. W8-D HOME\'s own DRIVE (H.run) still follows its own steps (the deck\'s run code leaves it alone)', !!H.run && label() === 'Choosing car', label());
  // W9-B (findings-pass-7 item 4): the deck's START skips in the practice car, so driving is true while the run says SKIPPING
  await use('rig-on-idle'); window.data.state.rig.driving = true; window.data.state.mydrive.driving = true; mdr('skipping', 2000); await sleep(50);
  ok('3. W9-B driving true and a run on SKIPPING: the button stays grey with SKIPPING, not pressable', label() === 'Skipping' && one().disabled && one().classList.contains('busy') && getComputedStyle(one()).textTransform === 'uppercase', label() + ' / ' + one().className);
  mdr('skipping', 121000); await sleep(50);
  ok('3. W9-B ... until its step time is over (121 s): the pick again', label() === 'Drive again' && !one().disabled, label());
  await use('rig-on-idle'); window.data.state.rig.driving = true; window.data.state.mydrive.driving = true; push({ mydrive: true, rig: true }); await sleep(50);
  ok('3. W9-B driving true with no run: today\'s button (DRIVE AGAIN, no busy word)', label() === 'Drive again' && !one().classList.contains('busy'), label() + ' / ' + one().className);
  window.data.state.rig.driving = false; window.data.state.mydrive.driving = false; push({ mydrive: true, rig: true });

  // W9-B (findings-pass-7 idea 2): PB · OPT · FIND under the gold button, for the pick's own car and track only
  {
    const GAIN = { id: 'r1', car: 'Toyota GR86', carShort: 'GR86', track: 'Road Atlanta', trackShort: 'Road Atlanta', layout: 'Full Course', chosen: true, pb: 128.346, theoretical: 127.498, gap: 0.848 };
    const gl = () => vis(q('.rig .gain')) ? txt('.rig .gain') : '';
    const INK3 = (() => { const p = document.createElement('i'); p.style.color = 'var(--ink-3)'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; })();
    await use('rig-on-idle', fx => { fx.state.mydrive.gain = Object.assign({}, GAIN); });
    const gb = q('.rig .gain') && q('.rig .gain').getBoundingClientRect(), ob = one().getBoundingClientRect();
    ok('3. W9-B the pick has the numbers: one grey line under the button, PB 2:08.346 · OPT 2:07.498 · FIND 0.848 (24 px caps, --ink-3, flush with the button\'s right edge, inside the 96 px margin, on screen)',
      gl() === 'PB 2:08.346' + DOT + 'OPT 2:07.498' + DOT + 'FIND 0.848' && getComputedStyle(q('.rig .gain')).fontSize === '24px' && getComputedStyle(q('.rig .gain')).color === INK3 &&
      getComputedStyle(q('.rig .gain')).textTransform === 'uppercase' && gb.top >= ob.bottom && Math.abs(gb.right - ob.right) < 1.5 && gb.right <= 1824 + 1 && gb.bottom <= 1080 && gb.left >= 96,
      gl() + ' / ' + JSON.stringify([gb && gb.top, gb && gb.bottom, ob.bottom]));
    ok('3. W9-B the line is not gold and adds no gold', getComputedStyle(q('.rig .gain')).color !== GOLD && golds().length === 1);
    await use('rig-on-idle', fx => { delete fx.state.mydrive.gain; });
    ok('3. W9-B no gain numbers: no line', gl() === '' && !!q('.rig .gain') && q('.rig .gain').hidden, gl());
    await use('rig-on-idle', fx => { fx.state.mydrive.gain = Object.assign({}, GAIN, { car: 'Porsche 911 Cup (992.2)', carShort: '911 CUP', track: 'Road America' }); });
    ok('3. W9-B the gain is another car and track (the global best): no line', gl() === '', gl());
    await use('rig-on-idle', fx => { fx.state.mydrive.gain = Object.assign({}, GAIN, { car: 'Porsche 911 Cup (992.2)', track: 'Road America' }); fx.state.mydrive.gainPick = { car: 'Toyota GR86', track: 'Road Atlanta', layout: 'Full Course', pb: 90.512, theoretical: 89.97, gap: 0.542 }; });
    ok('3. W9-B irdash\'s gainPick (the pick\'s own row) wins over the overall best: PB 1:30.512 · OPT 1:29.970 · FIND 0.542', gl() === 'PB 1:30.512' + DOT + 'OPT 1:29.970' + DOT + 'FIND 0.542', gl());
    await use('rig-on-idle', fx => { fx.state.mydrive.gain = Object.assign({}, GAIN); });
    mdr('loading', 1000); await sleep(50);
    ok('3. W9-B a run step word on the button: no line', label() === 'Loading' && gl() === '', label() + ' / ' + gl());
    await use('ai-again', fx => { fx.state.mydrive.gain = Object.assign({}, GAIN, { track: 'Lime Rock Park', layout: '' }); }); H.aiAsk = 0; H.ai = null; H.aiKey = ''; H.drawButton(); await sleep(300);
    ok('3. W9-B the AI line is under AGAIN: no PB line', label() === 'Again' && gl() === '', label() + ' / ' + gl());
    H.ai = null; H.aiKey = '';          // the saved level this fixture read stays out of the sections below
    // W9-B (findings-pass-7 item 5): an AI weekend started from the back of the grid (start = field) is P4 · FROM P19, not ▲15
    const GREEN = (() => { const p = document.createElement('i'); p.style.color = 'var(--gain)'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; })();
    const rres = e => e.querySelector('.res').textContent.replace(/\s+/g, ' ').trim();
    await use('rig-on-idle', fx => { fx.library.races[0].start = fx.library.races[0].field; });
    let mr9 = [...document.querySelectorAll('#page .mine .mr')];
    ok('5. W9-B MY DRIVES: started last of 19, finished P4: P4 · FROM P19 in the result\'s green, no triangle, no /19', rres(mr9[0]) === 'P4· FROM P19' && !/▲/.test(rres(mr9[0])) && getComputedStyle(mr9[0].querySelector('.from')).color === GREEN && !mr9[0].querySelector('.of'), rres(mr9[0]));
    await use('rig-on-idle');
    mr9 = [...document.querySelectorAll('#page .mine .mr')];
    ok('5. W9-B MY DRIVES: started P7 of 19 (not the back): the triangle as before, P4 /19 ▲3', rres(mr9[0]) === 'P4/19▲3' && !mr9[0].querySelector('.from'), rres(mr9[0]));
    ok('3. W9-B gainLine (pure): the pick\'s layout must match when both name one; no gap, no line',
      M.gainLine(F, GAIN, { car: 'Toyota GR86', track: 'Road Atlanta', layout: 'Full Course' }) === 'PB 2:08.346' + DOT + 'OPT 2:07.498' + DOT + 'FIND 0.848' &&
      M.gainLine(F, GAIN, { car: 'Toyota GR86', track: 'Road Atlanta', layout: 'Short' }) === '' && M.gainLine(F, Object.assign({}, GAIN, { gap: 0 }), { car: 'Toyota GR86', track: 'Road Atlanta' }) === '' &&
      M.gainLine(F, null, { car: 'Toyota GR86', track: 'Road Atlanta' }) === '');
  }

  // W10-D (findings-pass-8 findings 3 and 4): the pick's line is never blank once he has a drive here; five drives at rest, three beside a panel;
  // the button does not say the time while the big number does
  {
    const GAINR = { id: 'r1', car: 'Toyota GR86', carShort: 'GR86', track: 'Road Atlanta', trackShort: 'Road Atlanta', layout: 'Full Course', chosen: true, pb: 128.346, theoretical: 127.498, gap: 0.848 };
    const ALLR = n => [{ id: 'r1', car: 'Toyota GR86', carShort: 'GR86', track: 'Road Atlanta', trackShort: 'Road Atlanta', n: n, ago: 'yesterday', chosen: true },
      { id: 'r2', car: 'Mazda MX-5 Cup', carShort: 'MX-5 Cup', track: 'Virginia International Raceway', trackShort: 'Virginia', n: 43, ago: 'yesterday', chosen: false }];
    const PBS = [{ track: 'Road Atlanta', config: '', car: 'Toyota GR86', best: 93.832 }];
    const gl = () => vis(q('.rig .gain')) ? txt('.rig .gain') : '';
    await use('rig-on-idle', fx => { fx.state.mydrive.all = ALLR(24); fx.home.pbs = PBS; });
    ok('3. W10-D no gain row: PB 1:33.832 · 24 drives under the button (never blank), the same grey 24 px label', gl() === 'PB 1:33.832' + DOT + '24 drives' && getComputedStyle(q('.rig .gain')).fontSize === '24px', gl());
    await use('rig-on-idle', fx => { fx.state.mydrive.all = ALLR(1); fx.home.pbs = []; });
    ok('3. W12-E no best lap yet and one drive: the line is 1 drive (no PB part)', gl() === '1 drive', gl());
    await use('rig-on-idle', fx => { fx.state.mydrive.all = ALLR(24); fx.home.pbs = PBS; fx.state.mydrive.gain = Object.assign({}, GAINR); });
    ok('3. W10-D with a gain row the line is PB · OPT · FIND (no drive count)', gl() === 'PB 2:08.346' + DOT + 'OPT 2:07.498' + DOT + 'FIND 0.848', gl());
    await use('rig-on-idle', fx => { fx.state.mydrive.all = ALLR(24).slice(1); fx.home.pbs = PBS; });
    ok('3. W10-D no drive with the pick\'s car here: no line', gl() === '', gl());
    await use('rig-on-idle', fx => { fx.state.mydrive.all = ALLR(24); fx.home.pbs = PBS; });
    mdr('loading', 1000); await sleep(50);
    ok('3. W10-D a step word on the button: no line', label() === 'Loading' && gl() === '', label() + ' / ' + gl());
    ok('3. W10-D driveLine (pure): the pick\'s car and track row; none = empty', M.driveLine(F, ALLR(3), PBS, { car: 'Toyota GR86', track: 'Road Atlanta' }) === 'PB 1:33.832' + DOT + '3 drives' &&
      M.driveLine(F, ALLR(3), PBS, { car: 'Mazda MX-5 Cup', track: 'Road Atlanta' }) === '' && M.driveLine(F, null, PBS, { car: 'Toyota GR86', track: 'Road Atlanta' }) === '');
    ok('3. W12-E driveLine with no PB is the count alone, never PB and a dash', M.driveLine(F, ALLR(3), [], { car: 'Toyota GR86', track: 'Road Atlanta' }) === '3 drives' && M.driveLine(F, ALLR(1), [], { car: 'Toyota GR86', track: 'Road Atlanta' }) === '1 drive', M.driveLine(F, ALLR(3), [], { car: 'Toyota GR86', track: 'Road Atlanta' }));
    // five at rest, three beside a panel or a run; AGAIN and FAILED sit on the button and take no room (lead)
    await use('rig-on-idle');
    ok('3. W10-D MY DRIVES at rest: five drives, no panel', document.querySelectorAll('#page .mine .mr').length === 5 && !vis(q('.after')), String(document.querySelectorAll('#page .mine .mr').length));
    await use('rig-on-idle', fx => { fx.state.mydrive.again = { ok: true, car: 'Toyota GR86', track: 'Lime Rock Park', trackShort: 'Lime Rock', at: Date.now() - 20 * 60000 }; });
    ok('3. W10-D AGAIN on the button: still five drives (AGAIN takes no room in the column)', document.querySelectorAll('#page .mine .mr').length === 5, String(document.querySelectorAll('#page .mine .mr').length));
    await use('rig-on-idle');
    mdr('failed', 500, 'The session did not load'); await sleep(50);
    ok('3. W10-D a FAILED line: still five drives (it sits on the button), and a minute later', document.querySelectorAll('#page .mine .mr').length === 5 && (window.__now += 0, (H.failUntil = 1, H.draw(), document.querySelectorAll('#page .mine .mr').length === 5)), String(document.querySelectorAll('#page .mine .mr').length));
    await use('after-drive');
    ok('3. W10-D the after-drive card (a run panel): the card and two rows, three things in all', vis(q('.after')) && document.querySelectorAll('#page .mine .mr').length === 2, String(document.querySelectorAll('#page .mine .mr').length));
    await use('rig-on-idle');
    one().click(); await sleep(50);
    ok('3. W10-D DRIVE running (a step on the button): three drives', document.querySelectorAll('#page .mine .mr').length === 3, String(document.querySelectorAll('#page .mine .mr').length));
    // the OFFICIAL face: the big number counts down on the left, so the button does not repeat the time
    await use('race-owned', fx => { window.__now = Date.parse(fx.official.next.t) - 7 * 60000; });
    ok('3. W10-D OFFICIAL over series · track while the big number counts down: no time on the button', label() === 'Official' && !/\d:\d\d/.test(one().textContent) && /\d:\d\d/.test(txt('.now .nx.big .v')) && txt('.rig .one span') !== '', one().textContent + ' / ' + txt('.now .nx.big .v'));
  }

  // W8-E / W10-D: AGAIN after a quit. The rule is irdash's (dash/src/aiagain.cs, checked in mydrive-again-test); HOME's button follows
  // /mydrive again {ok, car, track, trackShort, at}.
  {
    const againFx = (ok, more) => fx => { fx.state.mydrive.again = { ok: ok, car: ok ? 'Toyota GR86' : '', track: ok ? 'Lime Rock Park' : '', trackShort: ok ? 'Lime Rock' : '', at: ok ? Date.now() - 20 * 60000 : 0 }; if (more) more(fx); };
    const aiSub = typeof M.aiLine === 'function' ? 'GR86' + DOT + 'Lime Rock' : '';      // W8-P's line under it (no /ailevel here)
    await use('rig-on-idle', againFx(true));
    ok('3. HOME\'s button follows /mydrive again: ok true: the gold button says AGAIN (mode aiagain, his car and track), pressable', label() === 'Again' && one().dataset.mode === 'aiagain' && one().dataset.car === 'Toyota GR86' && one().dataset.track === 'Lime Rock Park' && !one().disabled && golds().length === 1, label() + ' / ' + one().dataset.mode);
    ok('3. W8-E the label is AGAIN alone (the track is not repeated in it); the line under it is W8-P\'s aiLine or nothing (' + (aiSub || 'none') + ')', !/lime/i.test(label()) && txt('.rig .one span') === aiSub, txt('.rig .one'));
    window.__req.length = 0; one().click(); await sleep(50); one().click(); await sleep(50);
    ok('3. W8-E one press sends airace again once (a second press while busy is ignored), the button says OPENING IRACING greyed', sends().join(' ') === '/api/do?c=airace&a=again' && label() === 'Opening iRacing' && one().disabled, sends().join(' ') + ' / ' + label());
    const seenA = [];
    for (const ph of ['setup', 'loading', 'skipping', 'joining']) { mdr(ph, 1000); await sleep(50); seenA.push(label()); }
    ok('3. W8-E then irdeck\'s own steps: OPENING IRACING, LOADING, SKIPPING, IN THE CAR', seenA.join(' | ') === 'Opening iRacing | Loading | Skipping | In the car', seenA.join(' | '));
    mdr('failed', 500, 'AI race stopped: the Summary shows another race (Mazda MX-5 at Okayama), not Toyota GR86 at Lime Rock Park'); await sleep(50);
    ok('3. HOME\'s button follows /mydrive again: ai failed + ok true: FAILED · SUMMARY in red, the gold button says RETRY (FAILED before AGAIN)', vis(q('.rig .fail')) && txt('.rig .fail') === 'Failed' + DOT + 'Summary' && getComputedStyle(q('.rig .fail')).color === RED && label() === 'Retry' && one().classList.contains('failed') && !one().disabled, txt('.rig') + ' / ' + label());
    await use('rig-on-idle', againFx(false));
    ok('3. HOME\'s button follows /mydrive again: ok false: not AGAIN, the pick\'s way (DRIVE AGAIN)', label() === 'Drive again' && one().dataset.mode === 'again' && !one().disabled, label());
    await use('no-pick', againFx(false));
    ok('3. HOME\'s button follows /mydrive again: ok false and no pick: START', label() === 'Start', label());
    await use('rig-on-idle', againFx(false));
    mdr('failed', 500, 'AI race stopped: Summary did not show the chosen car and track'); await sleep(50);
    ok('3. W8-E ok false (irdash saw the failure): FAILED · SUMMARY shows, the button is not AGAIN', vis(q('.rig .fail')) && one().dataset.mode === 'again' && label() === 'Retry', txt('.rig') + ' / ' + label());
    await use('rig-on-idle', fx => { delete fx.state.mydrive.again; });
    ok('3. W8-E no again from irdash (an older irdash): never AGAIN', label() === 'Drive again', label());
    await use('session-garage', againFx(true));
    ok('3. W8-E in a session the button is DRIVE (the deck\'s GO), never AGAIN', label() === 'Drive' && one().dataset.mode !== 'aiagain', label());
    window.__req.length = 0; one().click(); await sleep(50);
    ok('3. W8-E ... and its press is GO, not airace again', sends().join(' ') === '/api/do?c=key&a=go', sends().join(' '));
    await use('race-owned', againFx(true, fx => { window.__now = Date.parse(fx.official.next.t) - 7 * 60000; }));
    ok('3. W8-E his official race inside ten minutes: OFFICIAL, not AGAIN', /^Official/.test(label()) && one().dataset.mode !== 'aiagain', label());
    await use('kids', againFx(true));
    ok('3. W8-E kids mode: AGAIN greyed and not pressable', label() === 'Again' && one().disabled && one().classList.contains('off'), label() + ' / ' + one().className);
    await use('ai-again'); H.aiAsk = 0; H.ai = null; H.aiKey = ''; H.drawButton(); await sleep(300);
    ok('3. W8-E the ai-again fixture through the real pick(): AGAIN with W8-P\'s line GR86 · Lime Rock · low · 12 cars · 15 laps', label() === 'Again' && one().dataset.mode === 'aiagain' && txt('.rig .one span') === 'GR86' + DOT + 'Lime Rock' + DOT + 'low' + DOT + '12 cars' + DOT + '15 laps', label() + ' / ' + txt('.rig .one span'));
  }

  // ---------------- 4. the card's ten minutes, the session edge, requests, clean-up ----------------
  await use('rig-on-idle');
  const newRace = r => Object.assign({}, window.__fx.library.races[0], { id: r, startMs: window.__now - 1800000, finish: 6, start: 0, field: 22 });
  window.data.state.rig.driving = true; push(); window.data.state.rig.driving = false; push();
  ok('4. the drive ending is remembered (driving -> not driving at ' + M.localTime(window.__now) + ')', mem().driveEnd === window.__now, JSON.stringify(mem()));
  window.__now += 15 * 60000; window.__fx.library.races.unshift(newRace('late-1')); window.__emit('list:races'); await sleep(200);
  ok('4. a race that reaches the library 15 minutes after the drive still gets its card ("P6 /22", no places gained: no grid known)', vis(q('.after')) && txt('.after .pos') === 'P6' && txt('.after .tp .of') === '/22' && !q('.after .tp .up, .after .tp .down, .after .tp .same'), txt('.after'));
  window.__now += 9 * 60000; await sleep(1100);
  ok('4. its ten minutes run from when it appeared (still there 9 minutes later)', vis(q('.after')));
  window.__now += 2 * 60000; await sleep(1100);
  ok('4. and end 10 minutes after it appeared', !vis(q('.after')));
  window.__fx.library.races.unshift(newRace('late-2')); window.__emit('list:races'); await sleep(200);
  window.data.state.rig.driving = true; push(); await sleep(50);
  ok('4. a new drive starting puts the old card away', !vis(q('.after')) && mem().newestAt === 0, JSON.stringify(mem()));
  window.data.state.rig.driving = false; push();
  await use('rig-on-idle');
  window.data.state.rig.sessionOn = true; window.data.state.health.apps.find(a => a.id === 'sim').state = 'live';
  window.data.state.session = { WeekendInfo: { TrackDisplayName: 'Snetterton Circuit', EventType: 'Practice' }, DriverInfo: { DriverCarIdx: '2', Drivers: [{ CarIdx: '2', CarScreenName: 'BMW M4 GT4' }] } };
  push({ rig: true, session: true, health: true }); await sleep(50);
  const t1 = window.__now;
  ok('4. a session loading while HOME is up: NOW "loaded at" that moment, no series (none of his races there), no readout', txt('.now .since').indexOf(M.localTime(t1)) > 0 && !/Cup/.test(txt('.now')) && /Snetterton/.test(txt('.now')) && lastSet().readout === null, txt('.now') + ' ' + JSON.stringify(lastSet()));
  window.__now += 5 * 60000; push({ rig: true, session: true }); await sleep(50);
  ok('4. it stays "loaded at" the first moment', txt('.now .since').indexOf(M.localTime(t1)) > 0, txt('.now .since'));
  await use('rig-on-idle', fx => { fx.state.rig.sessionOn = true; fx.state.session = { WeekendInfo: { TrackDisplayName: 'Road Atlanta', EventType: 'Race' }, DriverInfo: {} }; });
  ok('4. a page opened in the middle of a session does not make up when it was loaded', txt('.now .lbl') === 'Now' && !q('.now .since'), txt('.now'));

  await use('rig-on-idle'); window.__unmount(); window.__req.length = 0; window.__mount(); await sleep(10000);
  const idle = window.__req.slice();
  ok('4. idle for 10 s: ' + idle.length + ' requests (' + (idle.length / 10).toFixed(1) + '/s, budget 2/s): /official, /api/library, /home once each', idle.length <= 20 && idle.slice().sort().join(' ') === '/api/library /home /official', idle.join(' '));
  ok('4. it never asks for the real-world calendar, the phone, the career or the TV pages', !idle.some(u => /realworld|phone|career|watch/.test(u)));
  window.__req.length = 0; window.__emit('list:races'); await sleep(100);
  ok('4. the races list changed (onList): /api/library once', window.__req.join(' ') === '/api/library', window.__req.join(' '));
  window.__req.length = 0; window.data.state.health.apps[0].state = 'down'; push({ health: true }); await sleep(50);
  ok('4. a state push redraws without asking anything (STREAM DECK OFF, FIX IT)', window.__req.length === 0 && txt('.rig .line') === 'Stream Deck off' && vis(q('.rig .fix')), txt('.rig .line'));
  // G1: the device apps count for "Rig ready" too (irdash rigapps.cs); a wrong flag profile has no FIX IT (the Doctor never changes SimHub)
  window.data.state.health.apps[0].state = 'ok'; window.data.state.health.apps.push({ id: 'bk', name: 'ButtKicker', state: 'off', why: 'not running' }); push({ health: true }); await sleep(50);
  ok('4. G1: the ButtKicker app off: BUTTKICKER OFF with FIX IT, no RIG READY', txt('.rig .line') === 'ButtKicker off' && !/Rig ready/.test(txt('.rig .line')) && vis(q('.rig .fix')), txt('.rig .line'));
  window.data.state.health.apps.pop(); window.data.state.health.apps.push({ id: 'simhub', name: 'Flag lights', state: 'profile', why: 'wrong profile' }); push({ health: true }); await sleep(50);
  ok('4. G1: a wrong flag profile: FLAG LIGHTS PROFILE, no FIX IT', txt('.rig .line') === 'Flag lights profile' && !vis(q('.rig .fix')), txt('.rig .line'));
  window.data.state.health.apps.pop(); window.data.state.health.apps.push({ id: 'simhub', name: 'Flag lights', state: 'ok', why: 'running' }); push({ health: true }); await sleep(50);
  ok('4. G1: the flag lights up again: RIG READY 5/5 (the flag lights counted)', txt('.rig .line') === 'Rig ready APPS 5/5', txt('.rig .line'));
  // S1/I7: an unfixed night finding is a fault on the RIG line until a FIX IT check after it, or the next clean night
  await use('night-found');
  ok('4. S1 night check found the spotter off and could not start it: SPOTTER in the loss colour, red dot, FIX IT (no RIG READY)', txt('.rig .line') === 'spotter' && getComputedStyle(q('.rig .line .bad')).textTransform === 'uppercase' && q('.rig .dot').className === 'dot bad' && vis(q('.rig .fix')) && !!q('.rig .line [data-night]'), txt('.rig .line'));
  H.fixAt = 0; H.fixSig = ''; H.drawRig(); window.__req.length = 0; q('.rig .fix').click(); await sleep(100);
  ok('4. S1 FIX IT on a night finding asks the Doctor (doctorcheck), the same press as any fault', window.__req.some(u => u === '/api/do?c=doctorcheck'), window.__req.join(' '));
  window.data.state.doctor = Object.assign({}, window.data.state.doctor, { ranAt: '2026-11-14T12:20:00', bad: 0 }); push({ doctor: true }); await sleep(50);
  ok('4. S1 a Doctor check after the night with nothing wrong: fixed, RIG READY again', /^Rig ready/.test(txt('.rig .line')) && !vis(q('.rig .fix')), txt('.rig .line'));
  window.data.state.doctor = Object.assign({}, window.data.state.doctor, { ranAt: '2026-11-13T20:00:00' });
  window.data.state.nightly = { at: '2026-11-14T03:00', text: 'Rig check 03:00: 2 things: Stream Deck, spotter', ok: false }; push({ nightly: true, doctor: true }); await sleep(50);
  ok('4. S1 an older irdash (the line only): the first thing it names, +1 for the other, FIX IT', txt('.rig .line') === 'Stream Deck +1' && vis(q('.rig .fix')), txt('.rig .line'));
  window.data.state.nightly = { at: '2026-11-14T03:00', text: 'Rig check 03:00: 2 things: Stream Deck, spotter', ok: false, found: 2, fixed: 2, names: ['Stream Deck', 'spotter'] }; push({ nightly: true }); await sleep(50);
  ok('4. S1 the night fixed both itself (found 2, fixed 2, no "open" field): no fault', /^Rig ready/.test(txt('.rig .line')), txt('.rig .line'));
  window.data.state.nightly = { at: '2026-11-15T03:00', text: 'Rig check 03:00: all good', ok: true, found: 0, fixed: 0, open: 0 }; push({ nightly: true }); await sleep(50);
  ok('4. S1 the next night is clean: no fault', /^Rig ready/.test(txt('.rig .line')), txt('.rig .line'));
  window.data.state.nightly = null; push({ nightly: true }); await sleep(50);
  ok('4. S1 no night part at all (an irdash before W5-4): the old look, RIG READY', /^Rig ready/.test(txt('.rig .line')), txt('.rig .line'));
  ok('4. S1 nightFault: open from irdash wins; skipped / failed are no fault', M.nightFault({ ok: false, open: 0, found: 1, fixed: 0 }, null) === null && M.nightFault({ ok: false, skipped: true, text: 'Rig check 03:00: skipped, Peter was at the PC' }, null) === null && M.nightFault({ ok: false, open: 1, names: ['Disk'] }, null).name === 'Disk');
  // W31-A: the Doctor's findings as labels on the rig line; FIX only when fixable; NOT FIXED; NIGHT NOT DONE; a PB from another layout
  ok('4. W31-A bestHere: a single PB on another layout gives no line; the same layout, or a PB that names none, does', M.bestHere([{ car: 'A', track: 'Road America', config: 'Short West', best: 84.499 }], 'A', 'Road America', 'Full Course') === null &&
    M.bestHere([{ car: 'A', track: 'Road America', config: 'Full Course', best: 90 }], 'A', 'Road America', 'Full Course').best === 90 && M.bestHere([{ car: 'A', track: 'Road America', config: '', best: 91 }], 'A', 'Road America', 'Full Course').best === 91);
  const di = (id, state, detail, extra) => Object.assign({ id: id, name: 'A sentence name', state: state, detail: detail || '', fix: '', done: '', ask: '' }, extra || {});
  const keep = window.data.state.doctor.items.slice();
  window.data.state.doctor.items = keep.concat([di('telemetry', 'warn', 'iRacing is not saving telemetry')]); push({ doctor: true }); await sleep(50);
  ok('4. W31-A a warn item: its label TELEMETRY OFF, amber (not red), amber dot, no FIX (the Doctor cannot mend it)', txt('.rig .line') === 'TELEMETRY OFF' && !!q('.rig .line .warn') && getComputedStyle(q('.rig .line .warn')).color !== LOSS && q('.rig .dot').className === 'dot warn' && !vis(q('.rig .fix')), txt('.rig .line') + ' / ' + q('.rig .dot').className);
  window.data.state.doctor.items = keep.concat([di('disk', 'bad', 'C: has 12 GB free; telemetry files take 3.0 GB (4 files)')]); push({ doctor: true }); await sleep(50);
  ok('4. W31-A a bad item: DISK 12 GB in red, a red dot, no FIX (disk is not fixable)', txt('.rig .line') === 'DISK 12 GB' && !!q('.rig .line .bad') && getComputedStyle(q('.rig .line .bad')).color === LOSS && q('.rig .dot').className === 'dot bad' && !vis(q('.rig .fix')), txt('.rig .line'));
  window.data.state.doctor.items = keep.concat([di('onedrive', 'warn', 'x')]); push({ doctor: true }); await sleep(50);
  ok('4. W31-A a fixable item (onedrive): ONEDRIVE amber and the one word FIX', txt('.rig .line') === 'ONEDRIVE' && vis(q('.rig .fix')) && q('.rig .fix').textContent === 'Fix', txt('.rig .line') + ' / ' + q('.rig .fix').textContent);
  window.data.state.doctor.items = keep.concat([di('disk', 'warn', 'C: has 30 GB free', { fixable: true })]); push({ doctor: true }); await sleep(50);
  ok('4. W31-A the Doctor\'s own `fixable` flag wins over the id list', vis(q('.rig .fix')));
  window.data.state.doctor.items = keep.concat([di('onedrive', 'warn', 'x', { fixable: false })]); push({ doctor: true }); await sleep(50);
  ok('4. W31-A fixable:false on a known id: no FIX', !vis(q('.rig .fix')));
  window.data.state.doctor.items = keep.concat([di('onedrive', 'warn', 'x')]); push({ doctor: true }); await sleep(50);
  H.fixAt = 0; H.fixSay = ''; H.drawRig(); window.__fixSay = 'NOT FIXED'; window.__req.length = 0; q('.rig .fix').click(); await sleep(150);
  ok('4. W31-A FIX presses doctorfix with the item id (onedrive), the same on both pages', window.__req.join(' ') === '/api/do?c=doctorfix&a=onedrive', window.__req.join(' '));
  ok('4. W31-A the Doctor\'s own say (NOT FIXED) is the button for 6 s, greyed', q('.rig .fix').textContent.toUpperCase() === 'NOT FIXED' && q('.rig .fix').disabled, q('.rig .fix').textContent);
  await sleep(6300);
  ok('4. W31-A after 6 s the say is gone: FIX again', q('.rig .fix').textContent === 'Fix' && !q('.rig .fix').disabled, q('.rig .fix').textContent);
  window.__fixSay = undefined;
  window.data.state.doctor.items = keep; push({ doctor: true }); await sleep(50);
  const lt = ms => { const d = new Date(Date.now() - ms), p = x => String(x).padStart(2, '0'); return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + 'T' + p(d.getHours()) + ':' + p(d.getMinutes()); };
  window.data.state.nightly = { at: lt(5 * 3600e3), text: 'Rig check 03:00: skipped, Peter was at the PC', ok: false, skipped: true }; push({ nightly: true }); await sleep(50);
  ok('4. W31-A a skipped night (5 h ago): NIGHT NOT DONE in amber, no FIX', txt('.rig .line') === 'Night not done' && getComputedStyle(q('.rig .line .warn')).textTransform === 'uppercase' && !!q('.rig .line .warn') && !vis(q('.rig .fix')), txt('.rig .line'));
  window.data.state.nightly = { at: lt(30 * 3600e3), text: 'Rig check 03:00: did not finish', ok: false, failed: true }; push({ nightly: true }); await sleep(50);
  ok('4. W31-A a failed night older than 24 h: back to RIG READY', /^Rig ready/.test(txt('.rig .line')), txt('.rig .line'));
  window.data.state.nightly = null; push({ nightly: true }); await sleep(50);
  const ask = (id, t) => M.docAsk({ ask: t, items: [di(id, 'bad', '', { ask: t })] });
  ok('4. W31-A docAsk labels: OVERLAYS WON\'T START, DISK 12 GB LEFT, SPOTTER WON\'T START, FLAG LIGHTS WON\'T START, never "ask Claude"', ask('overlays_running', 'Overlays would not start: ask Claude') === "OVERLAYS WON'T START" &&
    ask('disk', 'Disk nearly full: 12 GB left') === 'DISK 12 GB LEFT' && ask('crewchief', 'Spotter would not start: ask Claude') === "SPOTTER WON'T START" && ask('simhub', 'Flag lights would not start: ask Claude') === "FLAG LIGHTS WON'T START" && !/claude/i.test(ask('bk', 'ButtKicker app would not start: ask Claude')), ask('bk', 'ButtKicker app would not start: ask Claude'));
  ok('4. W33-B docAsk leaves a label alone (VAULT DISK 12 GB LEFT), still rewrites a sentence', ask('disk', 'VAULT DISK 12 GB LEFT') === 'VAULT DISK 12 GB LEFT' && ask('disk', 'Disk nearly full: 12 GB left') === 'DISK 12 GB LEFT', ask('disk', 'VAULT DISK 12 GB LEFT'));
  ok('4. W31-A docLabel: item.short wins; voice reads VOICE · KEY NEEDED; an unknown id is its id in caps', M.docLabel({ id: 'x', short: 'Own words' }) === 'OWN WORDS' && M.docLabel({ id: 'voice', detail: 'KEY NEEDED' }) === 'VOICE' + DOT + 'KEY NEEDED' && M.docLabel({ id: 'new_thing' }) === 'NEW THING');
  window.__unmount();
  const left = Object.keys(window.__ls).filter(k => k !== 'state').reduce((s, k) => s + window.__ls[k].length, 0);
  ok('4. unmount: no listeners left (online, onList; one state watcher stays for the drive edge), the second timer stopped, the clock unmounted', left === 0 && (window.__ls.state || []).length <= 2 && H.tick === 0 && window.__clockCalls().slice(-1)[0][0] === 'unmount', left + ' ' + (window.__ls.state || []).length + ' ' + H.tick);
  window.__req.length = 0; await sleep(3000);
  ok('4. after unmount nothing runs (no requests in 3 s)', window.__req.length === 0);

  // ---------------- W49 (findings-pass-39): the season rollover ----------------
  const prose49 = () => [...document.querySelectorAll('#page *')].filter(e => vis(e) && !e.closest('[data-copy]')).flatMap(e => [...e.childNodes].filter(n => n.nodeType === 3 && n.textContent.trim()).map(n => n.textContent.trim()))
    .filter(w => /[a-z]\.(\s|$)|\b(you|your|please|will|press)\b/i.test(w) || w.split(/\s+/).filter(x => /[A-Za-z0-9]/.test(x)).length > 5);
  for (const [st, words, plain] of [['w49-track', 'TRACK NOT OWNED · ROAD AMERICA', true], ['w49-off', 'OFF WEEK · NO RACE', true], ['w49-over', 'SEASON OVER · NEW SEASON SOON', false]]) {
    await use(st);
    const o = window.__fx.official;
    ok('W49 ' + st + ': NEXT says ' + words + ' (each part its own label, caps)', txt('.now .none') === words && [...document.querySelectorAll('#page .now .none span')].every(s => s.textContent === s.textContent.toUpperCase()) && getComputedStyle(q('.now .none')).textTransform === 'uppercase', txt('.now'));
    ok('W49 ' + st + ': the server said ' + o.status + (o.status === 'track' ? ' (' + o.statusTrack + ')' : ''), o.status === st.slice(4) && (st !== 'w49-track' || o.statusTrack === 'Road America'), o.status);
    ok('W49 ' + st + ': not "NO RACE THIS WEEK" any more', !/NO RACE THIS WEEK/i.test(txt('.now')));
    if (plain) {
      ok('W49 ' + st + ': the race that is not his (MX-5 Cup, 7 min away) is one plain NEXT row: a time and its name, no hero, no countdown, no GREEN FLAG IN', o.nextMine === false && o.next.his === false && !!q('.now .nx.plain') && !q('.now .nx.big') && !q('.now .nx.cd') && txt('.now .lbl') === 'Next' && txt('.now .nx.plain .t').indexOf(M.localTime(Date.parse(o.next.t))) === 0, txt('.now'));
      ok('W49 ' + st + ': no gold OFFICIAL button for it (officialSoon only for his races); one gold fill', !/^Official/.test(label()) && golds().length === 1 && H.upcoming() === null, label());
    } else ok('W49 ' + st + ': nothing to count down to: no row, no hero, the button is not OFFICIAL or LOAD (no PDF found)', !q('.now .nx') && !/^(Official|Load)/.test(label()) && golds().length === 1, label());
    ok('W49 ' + st + ': no sentence on HOME', prose49().length === 0, prose49().join(' | '));
  }
  await use('w49-load');
  ok('W49 w49-load: NEXT says NEW SEASON · LOAD; the one gold button is LOAD over NEW SEASON', txt('.now .none') === 'NEW SEASON · LOAD' && label() === 'Load' && txt('.rig .one span') === 'New season' && golds().length === 1 && golds()[0] === one() && !one().disabled, txt('.now') + ' / ' + one().textContent);
  ok('W49 w49-load: no sentence on HOME', prose49().length === 0, prose49().join(' | '));
  window.__importAnswer = { ok: false, say: 'NOT A SEASON PDF', file: 'x.pdf', season: '' }; window.__req.length = 0;
  one().click(); await sleep(300);
  ok('W49 LOAD refused: one GET /official/import (never /api/do, never a download), then NOT A SEASON PDF in the NEXT zone; /official read again', window.__req.filter(u => u === '/official/import').length === 1 && !window.__req.some(u => /download|http/i.test(u)) && txt('.now .none') === 'NOT A SEASON PDF' && window.__req.indexOf('/official') > window.__req.indexOf('/official/import'), window.__req.join(' ') + ' / ' + txt('.now'));
  window.__importAnswer = undefined; await use('w49-load'); window.__req.length = 0;
  window.__onImport = () => { window.__fx.official = window.__fx.w49.race; window.__now = Date.parse(window.__fx.w49.race.next.t) - 50 * 60000; };
  one().click(); await sleep(300); window.__onImport = null;
  ok('W49 LOAD loaded: the schedule is read again and NEXT counts down to his race (the hero), the button is no longer LOAD', window.__req.filter(u => u === '/official/import').length === 1 && !!q('.now .nx.big') && !/^Load/.test(label()) && txt('.now .nx.big .s') === F.seriesShort(window.__fx.w49.race.next.series), txt('.now') + ' / ' + label());
  ok('W49 offParts (pure): an irdash without status still says SEASON OVER from season.over, else OFF WEEK; not loaded NO SCHEDULE; other = no words',
    M.offParts({ loaded: true, season: { over: true } }).join('|') === 'SEASON OVER|NEW SEASON SOON' && M.offParts({ loaded: true, season: { over: false } }).join('|') === 'OFF WEEK|NO RACE' && M.offParts({ loaded: false }).join('|') === 'NO SCHEDULE' &&
    M.offParts({ loaded: true, status: 'other' }).length === 0 && M.offParts({ loaded: true, status: 'over', pdf: 'a.pdf' }).join('|') === 'NEW SEASON|LOAD' && M.offParts({ loaded: true, status: 'track', statusTrack: 'Road America' }, F).join('|') === 'TRACK NOT OWNED|ROAD AMERICA' &&
    M.canLoad({ loaded: true, status: 'over', pdf: 'a.pdf' }) && !M.canLoad({ loaded: true, status: 'off', pdf: 'a.pdf' }) && !M.canLoad({ loaded: true, status: 'over', pdf: '' }));

  out.push('DONE');
  const o = document.getElementById('out'); o.textContent = out.join('\n'); o.hidden = false;
};
</script>
'@

Section '1-4. the page'
$url = Page 't' '' $run
$p = Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=400000', '--dump-dom', $url)) -NoNewWindow -PassThru -RedirectStandardOutput "$tmp\out.txt" -RedirectStandardError "$tmp\err.txt" -Wait
$dom = Get-Content "$tmp\out.txt" -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
$m = [regex]::Match([string]$dom, '(?s)<pre id="out"[^>]*>(.*?)</pre>')
$text = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
$lines = @($text -split [char]10 | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ -match '^(ok|FAIL) ' })
$lines | ForEach-Object { '  ' + $_ }
$pass += @($lines | Where-Object { $_ -match '^ok' }).Count; $fail += @($lines | Where-Object { $_ -match '^FAIL' }).Count
if ($text -notmatch 'DONE') { '  FAIL  the page test did not finish'; $fail++; Get-Content "$tmp\err.txt" -ErrorAction SilentlyContinue | Select-Object -Last 5 }

Section '5. source'
function Src($what, $cond) { if ($cond) { $script:pass++; "  ok    5. $what" } else { $script:fail++; "  FAIL  5. $what" } }
$js = [IO.File]::ReadAllText((Join-Path $app 'pages\home.js'))
$ir = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
$ov = [IO.File]::ReadAllText((Join-Path $root 'dash\src\overlays.cs'))
$v2p = Join-Path $root 'dash\www\v2\home.js'; $v2 = if (Test-Path $v2p) { [IO.File]::ReadAllText($v2p) } else { '' }   # D2 deleted the old HOME
Src 'home.js is a page module (export default with mount, unmount, onState)' ($js -match 'export default \{' -and $js -match 'mount\(el, ctx\)' -and $js -match 'unmount\(\)' -and $js -match 'onState\(state, changed\)')
# W33-B: the ids HOME and RIG can send are the ids the Doctor registered (the fixture is the registered list; doctor.cs must still match it)
$regFix = @([IO.File]::ReadAllLines((Join-Path $root 'tests\fixtures\doctor-fixes.lst')) | Where-Object { $_ })
$dcs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\doctor.cs'))
$regNow = [regex]::Match($dcs, '(?s)static void RegFixesNow\(\)(.*?)\r?\n        \}').Groups[1].Value
$regSrc = @([regex]::Matches($regNow, 'fixes\["(\w+)"\]') | ForEach-Object { $_.Groups[1].Value })
Src 'W33-B: the fixture is the Doctor''s registered list (doctor.cs RegFixesNow)' (($regSrc -join ',') -eq ($regFix -join ','))
$dfx = @([regex]::Matches([regex]::Match($js, "DOC_FIXABLE = \[([^\]]*)\]").Groups[1].Value, "'(\w+)'") | ForEach-Object { $_.Groups[1].Value })
Src 'W33-B: DOC_FIXABLE is exactly the registered list' ((( $dfx | Sort-Object) -join ',') -eq (($regFix | Sort-Object) -join ','))
$afx = @{}; [regex]::Matches([regex]::Match($js, "APP_FIX = \{([^}]*)\}").Groups[1].Value, "(\w+): '(\w+)'") | ForEach-Object { $afx[$_.Groups[1].Value] = $_.Groups[2].Value }
$rj = [IO.File]::ReadAllText((Join-Path $app 'pages\rig.js'))
$rigMap = @{}; [regex]::Matches([regex]::Match($rj, "R\.fixId = r\.kind === 'fault' \? \(\{([^}]*)\}").Groups[1].Value, "(\w+): '(\w+)'") | ForEach-Object { $rigMap[$_.Groups[1].Value] = $_.Groups[2].Value }
$appRows = @('deck', 'cc', 'overlays', 'simhub', 'wheel', 'bk'); $rigRows = @('deck', 'spotter', 'overlays', 'flags', 'wheel', 'bk')
$badH = @($appRows | Where-Object { $id = $(if ($afx.ContainsKey($_)) { $afx[$_] } else { $_ }); $regFix -notcontains $id })
$badR = @($rigRows | Where-Object { $id = $(if ($rigMap.ContainsKey($_)) { $rigMap[$_] } else { $_ }); $regFix -notcontains $id })
Src ('W33-B: every app row HOME can send maps to a registered fix id (bad: ' + ($badH -join ',') + ')') ($badH.Count -eq 0 -and $js.Contains('APP_FIX[offApp.id]'))
Src ('W33-B: every row RIG can send maps to a registered fix id (bad: ' + ($badR -join ',') + ')') ($badR.Count -eq 0)
Src 'home.js has no real-world block, no phone pairing, no New York clock, no statistics tiles' ($js -notmatch '(?i)realworld|/phone|America/New_York|/career' -and $js -notmatch "'starting'")
Src 'home.js never calls ctx.banner (the shell owns the offline and kids banners)' ($js -notmatch 'banner\(')
Src 'home.js trusts only the server''s "his" flag for his series (not "mine", the car-familiarity flag)' ($js -match 'r\.his' -and $js -notmatch 'r\.mine\b')
Src 'home.js has one timer (the second of the countdown), asks nothing on it and uses only data.json / onList / on / fetch' (([regex]::Matches($js, 'setInterval\(')).Count -eq 1 -and $js -notmatch 'EventSource')
Src 'H1: DRIVE never polls (no /mydrive request, no raw fetch, no wait loop of setTimeout promises)' ($js -notmatch "/mydrive'" -and $js -notmatch '[^.]\bfetch\(' -and $js -notmatch 'new Promise\(r => setTimeout')
Src 'FIX IT is doctorcheck: Doctor.Run(false), which does not put the old list on screen' ($js.Contains("'doctorcheck'") -and $ov.Contains('case "doctorcheck": Doctor.Run(false)'))
Src 'irdash no longer routes /realworld or starts the real-world fetch; the old HOME (v2) no longer asks for it' (-not $ir.Contains('path == "/realworld"') -and -not $ir.Contains('RealWorld.Init(') -and $v2 -notmatch 'realworld|drawWatch')
Src 'the one button: key rig-on / go / test-drive-last, and mddrive (H2: what DRIVE starts is irdash''s pick, not the page''s; no mdpick / mdstart here)' ($js.Contains("'rig-on'") -and $js.Contains("'go'") -and $js.Contains("'test-drive-last'") -and $js.Contains("'mddrive'") -and -not $js.Contains("'mdpick'") -and -not $js.Contains("'mdstart'"))
Src 'H2: no LAST RACE button and no clock readout from HOME' ($js -notmatch 'btn last|>Last race<|''\.last''' -and $js -notmatch 'NEXT GREEN FLAG' -and $js -match 'readout: null')
Src 'H2: the result line, short tracks and cars come from Fmt (format.js), not from HOME' ($js -match 'Fmt\.result\(' -and $js -match 'F\.trackShort\(' -and $js -match 'F\.carShort\(' -and $js -notmatch 'const FILLER')
$shellCss = [regex]::Replace([IO.File]::ReadAllText((Join-Path $app 'shell.css')), '(?s)/\*.*?\*/', '')
Src 'P2 (item 22): the header draws the same 2 px rule on HOME too (.shell-top has the border; no at-home exception for it)' ($shellCss -match '(?m)^\.shell-top \{ border-bottom: 2px solid var\(--line\); \}' -and $shellCss -notmatch 'body:not\(\.at-home\) \.shell-top \{[^}]*border')
Src 'P2 (item 16): the header date is a label (600, caps, --ink-3)' ($shellCss -match '\.shell-top \.date \{[^}]*font-weight: 600[^}]*color: var\(--ink-3\)[^}]*text-transform: uppercase')
$ck = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\lib\clock.js'))
Src 'P2 (item 19): the seconds hand and hub are --ink-2 (gold on HOME: the ring, the door, the one button); the ring takes a target' ($ck -match 'g\.fillStyle = T\.ink2;\s*g\.fillRect\(-2 \* k' -and $ck -notmatch 'fillStyle = T\.gold;\s*g\.fillRect\(-2' -and $ck -match "'target' in o")
Src 'W10-D: HOME has no aiAgain( (irdash decides AGAIN) and reads again.ok from /mydrive; FAILED (failUntil) is read on the same button' ($js -notmatch 'aiAgain\(' -and $js -match 'again\.ok' -and $js -notmatch 'AGAIN_MS' -and $js -match 'now < H\.failUntil')
Src 'P2: MY RACES filters with Fmt.abandoned and laps >= 1, and writes every time with Fmt.whenShort' ($js -match 'F\.abandoned' -and $js -match '\(r\.laps \|\| 0\) >= 1' -and $js -match 'F\.whenShort\(r\.startMs')

# ---------------- one picture per state ----------------
Section 'pictures'
foreach ($s in 'rig-off', 'rig-on-idle', 'race-soon', 'session-garage', 'offline', 'kids', 'after-drive', 'after-race-pb', 'after-race-noresult', 'after-practice', 'rig-problem', 'pb-here', 'drive-loading', 'drive-failed', 'race-owned', 'race-notowned', 'flag-lights-off', 'night-found', 'ai-again', 'rest', 'again', 'gain-from', 'nopb', 'ir', 'official', 'w49-track', 'w49-off', 'w49-over', 'w49-load') {
  $png = Join-Path $shots "home-$s.png"; Remove-Item $png -ErrorAction SilentlyContinue
  # W8-E: the AI weekend's AGAIN is pick()'s own now (the fixture's mydrive.ai), with W8-P's line under it
  $u = Page "s-$s" $s ''
  $p = Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=3000', "--screenshot=$png", $u)) -NoNewWindow -PassThru -Wait -RedirectStandardError "$tmp\err-$s.txt" -RedirectStandardOutput "$tmp\so-$s.txt"
  if (Test-Path $png) { $pass++; "  ok    picture: $png" } else { $fail++; "  FAIL  no picture for $s" }
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
