# review-card-test.ps1 - offline (W4-3): REVIEW screen 1, the card (dash\www\app\pages\review.js + review.css).
# The page runs in headless Chrome inside a fixture shell (tests\fixtures\review\card-shell.html: the shell's header and page box, the
# W3-1 page contract, a pretend irdash behind fetch, a stand-in for data.js). The /api/review answers are tests\fixtures\review\card-*.json
# (W4-1's contract, name for name). Until W4-2, W4-4 and W4-6 land, their modules are stand-ins (map-stub.js, sub-stub.js) with the
# same API. Nothing reaches the real irdash.
#   1. the states: practice with 8 clean laps, practice with 2 laps, a race (with and without clips), no full lap, working, offline
#      (empty and greyed); the card lines as caps labels from the engine's fields, no gold words, SHOW TURN n the only gold fill, the
#      plan bar, the reference line, labels 3 words at most in caps (names apart), every time in thousandths, no dead button, the key
#      under the map, the wording lint on every line, nothing under 24 px, the zones not overlapping or spilling
#   2. the race story: the result row (Fmt.result), the position chart from the grid slot, MEDIAN / FIELD stat pairs, three clips, WATCH
#      plays the clip route, the clean-air card
#   3. W2 (critique-pages 3): ONE subject for the bar, SHOW and WATCH (3.1, the live race T9a / T12b), no WATCH without a clip and a
#      fixed slot instead (3.2), LAPS in place of MORE DATA (3.11); SHOW and a card press -> ctx.go('review', {screen:'laps', corner});
#      Esc closes the clip, then goes HOME; screens 2 and 3 by name; no timers; 2 requests at mount; unmount leaves nothing; opts.at / opts.id
#   4. source: a page module, no setInterval, no polling, no colours
# Runs on the clock through tests\tools\cdp-lib.ps1 (port 10133), not under --virtual-time-budget (W2: the dynamic imports stalled there).
# Pictures: tests\shots\rework\review-card-<state>.png (look at every one).
#   powershell -ExecutionPolicy Bypass -File tests\review-card-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'dash\www\app'
$fix = Join-Path $root 'tests\fixtures\review'
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { '  FAIL  Chrome not found'; exit 1 }
'REVIEW card test (W4-3)'
$pass = 0; $fail = 0
function Section($t) { Assert-RigFree -Where $t; $t }

$tmp = Join-Path $env:TEMP ('review-card-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
Copy-Item -Recurse $app "$tmp\app"
# the stand-ins: the map always (the test needs its call log); screen 2 and progress always; screen 3 left out (its "coming" line)
Copy-Item -Force (Join-Path $fix 'map-stub.js') "$tmp\app\lib\map.js"
Copy-Item -Force (Join-Path $fix 'sub-stub.js') "$tmp\app\pages\review-laps.js"
Copy-Item -Force (Join-Path $fix 'sub-stub.js') "$tmp\app\pages\review-progress.js"
Remove-Item "$tmp\app\pages\review-more.js" -ErrorAction SilentlyContinue
$utf8 = New-Object Text.UTF8Encoding($false)
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }
$states = 'card-practice-8', 'card-practice-2', 'card-race', 'card-nolap', 'card-working', 'card-onelap', 'card-race-ra', 'card-race-official'
$fx = ($states | ForEach-Object { "'$_': " + (& $read "$_.json") }) -join ",`n"
$shellSrc = & $read 'card-shell.html'
# the pictures (and section 5) draw with the real map (W4-2) when it is in the tree: Road Atlanta's outline as irdash sends it
$outlineFile = Join-Path $root 'dash\maps\t127-roadatlanta-full.json'
$fxP = $fx + $(if (Test-Path $outlineFile) { ",`n'outline': " + [IO.File]::ReadAllText($outlineFile).Trim() } else { '' })
$realMap = Test-Path (Join-Path $app 'lib\map.js')
$common = @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$tmp\prof", '--allow-file-access-from-files', '--window-size=1920,1080', '--hide-scrollbars', '--force-device-scale-factor=1')
function Page([string]$name, [string]$setup, [string]$run, [string]$dir = 'app', [string]$fxs = $fx) {
  $h = $shellSrc.Replace('/*FX*/', $fxs).Replace('/*SETUP*/', $setup).Replace('<!--RUN-->', $run)
  [IO.File]::WriteAllText("$tmp\$dir\$name.html", $h, $utf8)
  return 'file:///' + ("$tmp\$dir\$name.html" -replace '\\', '/')
}

# ---------------- the behaviour test (one page; every state is a fresh mount, as the shell does it) ----------------
$run = @'
<script>
window.__run = async () => {
  const out = [], ok = (what, cond, why) => out.push((cond ? 'ok ' : 'FAIL ') + what + (cond || why == null ? '' : ' -> ' + why));
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const until = async (f, ms) => { for (let i = 0; i < (ms || 3000) / 50 && !f(); i++) await sleep(50); return f(); };
  const M = window.__M, F = window.Fmt, FX = window.__fx;
  const q = s => document.querySelector('#page ' + s), qa = s => [...document.querySelectorAll('#page ' + s)];
  const txt = e => (typeof e === 'string' ? q(e) : e) ? (typeof e === 'string' ? q(e) : e).textContent.replace(/\s+/g, ' ').trim() : '';
  const vis = e => !!e && !e.closest('[hidden]') && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden';
  const probe = document.createElement('div'); probe.style.background = 'var(--gold)'; document.body.appendChild(probe); const GOLD = getComputedStyle(probe).backgroundColor; probe.style.background = 'var(--loss)'; const LOSS = getComputedStyle(probe).backgroundColor; probe.remove();
  const inPage = () => [...document.querySelectorAll('#page *')].filter(vis);
  const golds = () => inPage().filter(e => getComputedStyle(e).backgroundColor === GOLD);
  const ownText = e => [...e.childNodes].some(n => n.nodeType === 3 && n.textContent.trim());
  const goldWords = () => inPage().filter(e => ownText(e) && getComputedStyle(e).color === GOLD && !e.closest('.btn'));
  const small = () => inPage().filter(e => ownText(e) && parseFloat(getComputedStyle(e).fontSize) < 24).map(e => e.className + ' ' + getComputedStyle(e).fontSize);
  const box = e => { const r = (typeof e === 'string' ? q(e) : e).getBoundingClientRect(); return { l: r.left, t: r.top, r: r.right, b: r.bottom }; };
  const meet = (a, b) => a.l < b.r - 1 && b.l < a.r - 1 && a.t < b.b - 1 && b.t < a.b - 1;
  const PAGE = { l: 0, t: 88, r: 1920, b: 1080 };
  const spill = () => inPage().filter(e => !e.closest('.rv-watch')).filter(e => { const r = e.getBoundingClientRect(); return r.width && (r.left < PAGE.l - 1 || r.right > PAGE.r + 1 || r.top < PAGE.t - 1 || r.bottom > PAGE.b + 1); }).map(e => e.className || e.tagName);
  // every line of words on the card screen, as Peter reads them
  const lines = () => ['.rv-top .trk', '.rv-top .sub', '.rv-top .res', '.c-name', '.c-what', '.c-try', '.c-sample', '.note', '.plan', '.ref', '.pace', '.bests', '.cr', '.nolap .big', '.nolap .say', '.rv-line p']
    .flatMap(s => qa(s)).filter(vis).map(e => txt(e));
  const mapCalls = () => window.__mapCalls();
  const sub = () => window.__subLog || [];
  const use = async (fx, opts, extra) => {
    window.__unmount();
    window.__setup.fx = fx; window.__fail = false; window.__offline(false);
    window.__req.length = 0; window.__go.length = 0; window.__timers.length = 0; window.__mapStub.calls.length = 0; (window.__subLog || []).length = 0;
    if (extra) extra();
    window.__mount(opts || {}); await sleep(400);
  };
  const mapMod = await import('./lib/map.js'); window.__mapStub = mapMod.Map; window.__mapCalls = () => mapMod.Map.calls.map(c => c[0]);
  // W2: what counts as a name (may be any length and case): the track, its line, a corner's name, the clip's caption
  const NAME = '.trk, .sub, .c-name, .w-cap, .cr .c-name';
  const lettersOf = t => t.split(/\s+/).filter(w => /[A-Za-z]/.test(w));
  // a label is 3 words at most per " · " part, in caps (iR and 3x are the result line's own forms)
  const labelBad = () => inPage().filter(e => ownText(e) && !e.closest(NAME) && !e.closest('svg') && !e.closest('.rv-progress')).map(e => {
    const t = txt(e), tt = getComputedStyle(e).textTransform === 'uppercase' ? t.toUpperCase() : t, why = [];
    if (t.split(' · ').some(p => lettersOf(p).length > 3)) why.push('over 3 words');
    if (tt.replace(/\biR\b/g, '').replace(/\b\d+x\b/g, '') !== tt.replace(/\biR\b/g, '').replace(/\b\d+x\b/g, '').toUpperCase()) why.push('mixed case');
    if (/[.!?](\s|$)/.test(t)) why.push('a full stop');
    return why.length ? '"' + t + '" ' + why.join('+') : '';
  }).filter(Boolean);
  // thousandths: every seconds number on the card screen has three decimals (no "0.31 s", no "1:34.1")
  const notMilli = () => inPage().filter(e => ownText(e) && e.closest('.lost, .cr-lost, .plan .pl-v, .pace, .bests, .ref, .w-cap, .ge, .ae')).map(txt).filter(t => /\d\.\d(?!\d\d)|\d\.\d\d(?!\d)|\d s\b/.test(t));
  const checkLook = (st, wantGoldFill) => {
    const g = golds();
    ok('1. ' + st + ': ' + (wantGoldFill ? 'exactly one gold fill (' + wantGoldFill + ')' : 'no gold fill'), wantGoldFill ? g.length === 1 && g[0].matches(wantGoldFill) : g.length === 0, g.map(e => e.className).join(','));
    const gw = goldWords();
    ok('1. ' + st + ': no gold words (gold is the one button; 3.3)', gw.length === 0, gw.map(e => e.className + ':' + txt(e)).join(','));
    const sm = small(); ok('1. ' + st + ': no text under 24 px', sm.length === 0, sm.join('; '));
    const sp = spill(); ok('1. ' + st + ': nothing spills out of the page area (1920 x 992 under the header)', sp.length === 0, sp.join(','));
    const bad = lines().map(l => [l, M.lint(l)]).filter(x => x[1]);
    ok('1. ' + st + ': every line passes the wording lint (no %, no "mistake", 14 words at most)', bad.length === 0, bad.map(x => x[0] + ' [' + x[1] + ']').join(' | '));
    const lb = labelBad(); ok('1. ' + st + ': every label is 3 words at most, in caps, no full stop (names apart)', lb.length === 0, lb.join(' | '));
    const nm = notMilli(); ok('1. ' + st + ': every time is in thousandths', nm.length === 0, nm.join(' | '));
    const dead = inPage().filter(e => e.matches('button') && e.disabled && !e.closest('.rv-watch'));
    ok('1. ' + st + ': no dead button (a greyed button only while Paddock is off)', R_stale() || dead.length === 0, dead.map(e => e.className + ':' + txt(e)).join(','));
    if (q('.rv-main')) {
      const z = [box('.rv-top'), box('.rv-map'), box('.rv-right')].concat(q('.rv-bottom') ? [box('.rv-bottom')] : []), hits = [];
      for (let i = 0; i < z.length; i++) for (let j = i + 1; j < z.length; j++) if (meet(z[i], z[j])) hits.push(i + '/' + j);
      ok('1. ' + st + ': the top line, the map, the right half and the bottom do not overlap', hits.length === 0, hits.join(','));
      const inner = qa('.rv-right *').filter(vis).filter(e => { const r = e.getBoundingClientRect(), R = box('.rv-right'); return r.top < R.t - 1 || r.bottom > R.b + 1; });
      ok('1. ' + st + ': everything on the right fits its half', inner.length === 0, inner.map(e => e.className + ' +' + Math.round(e.getBoundingClientRect().bottom - box('.rv-right').b)).join(','));
    }
  };
  const R_stale = () => !!(q('.rv') && q('.rv').classList.contains('stale'));
  // 3.1: the bar's corner, SHOW's corner and WATCH's clip are the same subject
  const oneSubject = (st, n, clipId) => {
    const pc = qa('.plan span')[1], sh = q('.acts .show'), w = q('.acts .watch');
    ok('3.1 ' + st + ': one subject: the bar names ' + M.cornerName({ label: 'T' + n }) + ', SHOW opens it and says it, WATCH plays its clip' + (clipId ? '' : ' (none: no WATCH)'),
      !!pc && !!sh && txt(pc) === M.cornerName({ label: 'T' + n }).replace(/^T(\d)/, 'Turn $1') && +sh.dataset.n === n && txt(sh) === 'Show ' + txt(pc) &&
      (clipId ? !!w && w.dataset.clip === clipId : !w), JSON.stringify([pc && txt(pc), sh && sh.dataset.n, sh && txt(sh), w && w.dataset.clip]));
  };

  ok('0. the page is the top screen\'s size (1920 x 1080; ' + innerWidth + ' x ' + innerHeight + ')', innerWidth === 1920 && innerHeight === 1080);
  // ---------------- 1. the states ----------------
  // practice with 8 clean laps: three cards
  await use('card-practice-8');
  let j = FX['card-practice-8'];
  checkLook('practice, 8 clean laps', '.show');
  const cards = qa('.card');
  ok('1. practice: three cards, ranked 1 2 3, at the corners of the fixture', cards.length === 3 && cards.map(c => c.dataset.rank + ':' + c.dataset.n).join() === j.cards.map(c => c.rank + ':' + c.corner.n).join(), cards.map(c => c.dataset.rank + ':' + c.dataset.n).join());
  const WHAT = ['BRAKE 14 M EARLY', 'MIN SPEED −4 MPH', 'THROTTLE 9 M LATE'], TIP = ['BRAKE AT 100 M', 'MORE MIN SPEED', 'THROTTLE EARLIER'], SAMPLE = ['6 OF 8 LAPS', '5 OF 8 LAPS', '4 OF 8 LAPS'];
  j.cards.forEach((c, i) => {
    const e = cards[i];
    ok('1. card ' + (i + 1) + ': the lines as caps labels from the engine\'s fields (corner, "' + WHAT[i] + '", TRY "' + TIP[i] + '", the seconds +' + c.lost.toFixed(3) + ', "' + SAMPLE[i] + '")',
      txt(e.querySelector('.c-name')) === 'TURN ' + c.corner.n && txt(e.querySelector('.c-what')) === WHAT[i] && txt(e.querySelector('.lost')) === '+' + c.lost.toFixed(3) &&
      txt(e.querySelector('.c-try .try')) === 'TRY' && txt(e.querySelector('.c-try .tip')) === TIP[i] && txt(e.querySelector('.c-sample')) === SAMPLE[i], txt(e));
    ok('1. card ' + (i + 1) + ': its number (' + txt(e.querySelector('.mk')) + ') is the map mark', txt(e.querySelector('.mk')) === String(c.rank));
  });
  ok('1. card 3 (a corner found by Paddock, not Lovely\'s list) says DETECTED; the others do not', txt(cards[2].querySelector('.c-tag')) === 'DETECTED' && !cards[0].querySelector('.c-tag'));
  ok('1. the seconds are 36 px; P3: +0.374 in --loss (time lost), never gold', getComputedStyle(cards[0].querySelector('.lost')).fontSize === '36px' && getComputedStyle(cards[0].querySelector('.lost')).color === LOSS && /^\+\d\.\d{3}$/.test(txt(cards[0].querySelector('.lost'))), getComputedStyle(cards[0].querySelector('.lost')).color + ' ' + txt(cards[0].querySelector('.lost')));
  ok('1. the cards sit under a TIME LOST label', txt(q('.rv-right .lbl')) === 'TIME LOST');
  ok('1. the plan bar as labels and numbers: NEXT TIME | TURN 5 | BRAKE AT 100 M | +0.312 (P3: in --loss)', qa('.plan span').map(txt).join('|') === 'NEXT TIME|TURN 5|BRAKE AT 100 M|+0.312' && getComputedStyle(q('.plan .pl-v')).color === LOSS, qa('.plan span').map(txt).join('|'));
  oneSubject('practice', 5, j.cards[0].clip.id);
  ok('1. the reference line: "VS LAP 9 · 1:33.832"', txt('.ref') === 'VS LAP 9 · 1:33.832', txt('.ref'));
  ok('1. P5 (findings-pass-4 item 4) the top line in caps: the track, its config, car, PRACTICE, the day; no result', txt('.rv-top .trk') === 'ROAD ATLANTA' && txt('.rv-top .cfg') === 'FULL COURSE' && txt('.rv-top .sub') === 'TOYOTA GR86 · PRACTICE · ' + Fmt.whenShort(j.session.date) && (!q('.rv-top .res') || /^\d+ LAPS?$/.test(txt('.rv-top .res'))), txt('.rv-top'));
  ok('1. the left half: the map mounted with its key and id, coloured by the gain (100 values), the three marks', window.__mapStub.calls[0][1].key === 't127-roadatlanta-full' && window.__mapStub.calls[0][1].id === 127 && window.__mapCalls().join() === 'mount,colour,marks' && window.__mapStub.calls[2][1] === '1@0.33 2@0.05 3@0.93', JSON.stringify(window.__mapStub.calls));
  // 3.10: the key under the map
  const keyOk = () => { const k = q('.rv-map .map-key'); if (!k || !vis(k)) return false; const items = qa('.map-key .mk-i').map(txt).join('|'), sw = s => getComputedStyle(q('.map-key ' + s + ' i')).backgroundColor;
    const probe2 = document.createElement('i'); probe2.style.color = 'var(--gain)'; document.body.appendChild(probe2); const G = getComputedStyle(probe2).color; probe2.style.color = 'var(--loss)'; const L = getComputedStyle(probe2).color; probe2.remove();
    return items === 'GAIN|LOSS|S/F' && sw('.gain') === G && sw('.loss') === L && box(k).t >= box('.rv-map .map-host').b - 1 && box(k).r <= 960 && parseFloat(getComputedStyle(k).fontSize) >= 24; };
  ok('1. a key under the map: GAIN in green, LOSS in red, S/F (3.10), 24 px, inside the left half', keyOk(), q('.map-key') ? txt('.map-key') : 'no key');
  ok('1. the map host is aligned top-left (3.0: no empty top-left box)', getComputedStyle(q('.map-host')).justifyContent === 'flex-start' && getComputedStyle(q('.map-host')).alignItems === 'flex-start');
  ok('1. the plan and its buttons are a bottom bar: the shell\'s banner sits above it (body.page-bar)', document.body.classList.contains('page-bar'));
  ok('1. the map is the left half, the cards the right half', box('.rv-map').r <= 960 + 1 && box('.rv-right').l >= 960 - 1, JSON.stringify([box('.rv-map'), box('.rv-right')]));
  ok('1. SHOW TURN 5 and WATCH are 64 px buttons; WATCH (card 1 has a clip) is pressable, outlined', q('.show').offsetHeight >= 64 && q('.watch').offsetHeight >= 64 && !q('.watch').disabled && getComputedStyle(q('.watch')).backgroundColor !== GOLD);
  ok('1. two requests at mount: the review and the map\'s outline (' + window.__req.join(' ') + ')', window.__req.length === 2 && window.__req[0] === '/api/review?id=last' && /^\/trackmap\?key=t127-roadatlanta-full&id=127$/.test(window.__req[1]), window.__req.join(' '));
  ok('1. progress (W4-6) mounted in its band under the plan, told the car and the track by name (the engine matches the trend by name) and the three corners', (() => { const m = sub().find(x => x[0] === 'review-progress.js' && x[1] === 'mount'); if (!m) return false; const o = JSON.parse(m[2]); return o.carName === 'Toyota GR86' && o.trackName === 'Road Atlanta' && o.track === 'Road Atlanta' && o.corners.join() === '5,1,12' && box('.rv-progress').t >= box('.rv-bottom').b - 1; })(), JSON.stringify(sub()));
  // with a progress band of 160 px the three cards still fit
  await use('card-practice-8', {}, () => { window.__progH = 160; });
  ok('1. with a 160 px progress band the three cards still fit their half and nothing spills', spill().length === 0 && qa('.card').every(c => c.getBoundingClientRect().bottom <= box('.rv-right').b + 1) && box('.rv-progress').b <= 1080 + 1, JSON.stringify([box('.rv-right'), box('.rv-progress'), spill()]));
  window.__progH = 0;

  // practice with 2 laps: one card, numbers, no advice, the note
  await use('card-practice-2'); j = FX['card-practice-2'];
  checkLook('practice, 2 laps', '.show');
  ok('1. 2 laps: one card with its numbers ("BRAKE 19 M EARLY", +0.418, 2 OF 2 LAPS) and no TRY', qa('.card').length === 1 && !q('.c-try') && txt('.c-what') === 'BRAKE 19 M EARLY' && txt('.lost') === '+0.418' && txt('.c-sample') === '2 OF 2 LAPS', txt('.rv-right'));
  ok('1. 2 laps: the note as its label from noteCode ("2 CLEAN LAPS"), not the engine\'s sentence', txt('.note') === '2 CLEAN LAPS', txt('.note'));
  ok('1. 2 laps: the bar still names the one card (no advice: no tip): NEXT TIME | TURN 5 | +0.418', qa('.plan span').map(txt).join('|') === 'NEXT TIME|TURN 5|+0.418', qa('.plan span').map(txt).join('|'));
  oneSubject('2 laps', 5, j.cards[0].clip.id);
  ok('1. P2 2 laps: "VS 1:33.412 · ' + M.day(j.session.ref.date).toUpperCase() + ' · TRACK 31°C · 42 L FUEL" (his best here: the time first; the unit with the degrees)', txt('.ref') === 'VS 1:33.412 · ' + M.day(j.session.ref.date).toUpperCase() + ' · TRACK 31°C · 42 L FUEL', txt('.ref'));

  // P2 (findings-live-2 items 8, 9, 16, 23): tonight's drive as irdash wrote it: a one-lap race (an abandoned restart), no result,
  // no clean lap, one card, his best here from 2 Dec
  await use('card-onelap'); j = FX['card-onelap'];
  ok('P2 (item 9) the top line ends RACE · TODAY/… 20:54 (Fmt.whenShort) and the result slot says DNF · LAP 1', txt('.rv-top .sub') === 'MAZDA MX-5 CUP · RACE · ' + Fmt.whenShort(j.session.date) && qa('.rv-top .res span').map(txt).join(' ') === 'DNF LAP 1' && getComputedStyle(q('.res .r-dnf')).color === getComputedStyle(q('.res .r-lapn')).color, txt('.rv-top'));
  ok('P2 (item 9) NO CLEAN LAP is not above the card it shows anyway: the card\'s lap line says LAP 1 · NOT CLEAN in --ink-3', !q('.note') && txt('.c-sample') === 'LAP 1 · NOT CLEAN' && !/NO CLEAN LAP/.test(txt('.rv-right')), txt('.rv-right'));
  ok('P2 (item 9) the bar\'s sub line: VS 1:37.385 · 2 DEC · TRACK 75°F · 5.8 GAL FUEL', txt('.ref') === 'VS 1:37.385 · ' + M.day(j.session.ref.date).toUpperCase() + ' · TRACK 75°F · 5.8 GAL FUEL', txt('.ref'));
  ok('P2 (item 8) one card: Progress mounts under the cards in the right half (not under the plan, below the fold)', (() => { const b = q('.rv-right .rv-progress.in-right'); return !!b && !q('.rv > .rv-progress:not([hidden])') && box('.rv-right .rv-progress').b <= box('.rv-bottom').t + 1; })(), JSON.stringify([q('.rv-right .rv-progress') ? box('.rv-right .rv-progress') : null, box('.rv-bottom')]));
  ok('P2 (item 8) Progress is asked by NAME (car Mazda MX-5 Cup, not the id 67: that matched nothing and said NO SESSIONS YET)', (() => { const m = sub().filter(x => x[0] === 'review-progress.js' && x[1] === 'mount').pop(); if (!m) return false; const o = JSON.parse(m[2]); return o.car === 'Mazda MX-5 Cup' && o.track === 'Virginia International Raceway'; })(), JSON.stringify(sub().slice(-2)));
  ok('P2 (item 23) the corner mark: a 3 px --ink ring; the bar\'s subject (card 1) filled --ink with --bg digits', (() => { const mk = q('.card .mk'), cs = getComputedStyle(mk); const p = document.createElement('i'); p.style.color = 'var(--ink)'; p.style.backgroundColor = 'var(--ink)'; document.body.appendChild(p); const ink = getComputedStyle(p).color, inkBg = getComputedStyle(p).backgroundColor; p.style.color = 'var(--bg)'; const bg = getComputedStyle(p).color; p.remove();
    return q('.card').classList.contains('sel') && cs.borderTopWidth === '3px' && cs.borderTopColor === ink && cs.backgroundColor === inkBg && cs.color === bg; })(), q('.card') ? q('.card').className : '');
  // card R8 (findings-live-2 item 23, the map half): the map gets the same subject: its mark sel (lib/map.js fills it --ink, --bg digits)
  ok('R8 (item 23) the map\'s marks carry the subject: the card that is selected (' + (q('.sel .mk') ? txt(q('.sel .mk')) : '?') + ') is the one sel mark (' + (window.__mapStub.mk || []).map(m => m.n + (m.sel ? '*' : '')).join(' ') + ')',
    (() => { const mk = window.__mapStub.mk || [], s = q('.sel .mk'); return !!s && mk.length >= 1 && mk.filter(m => m.sel).length === 1 && String(mk.find(m => m.sel).n) === txt(s); })());
  ok('P2 noResultParts / withUnit: a practice of 14 laps says 14 LAPS; a result says nothing; "track 31°, 42 L fuel" is 31°C', M.noResultParts({ type: 'Practice', laps: 14 }).map(x => x.t).join() === '14 LAPS' && M.noResultParts({ type: 'Race', laps: 12, result: { finish: 4 } }).length === 0 && M.noResultParts({ type: 'Race', laps: 1, best: { time: 98.1 } }).map(x => x.t).join() === '1 LAP' && M.withUnit('track 31°, 42 L fuel') === 'track 31°C, 42 L fuel' && M.withUnit('track 75°F, 5.8 gal fuel') === 'track 75°F, 5.8 gal fuel');

  // the race: the story instead of the cards (RACE0: the fixture as read, for the variants below)
  const RACE0 = JSON.stringify(FX['card-race']);
  await use('card-race'); j = FX['card-race'];
  checkLook('race', '.show');
  ok('1. race: the result row leads the top line, Fmt.result\'s one line: P4 /19 ▲3 3x · +4.2 S iR EST +41, 48 px, P in ink', qa('.rv-top .res span').map(txt).join(' ') === 'P4 /19 ▲3 3x · +4.2 S iR EST +41' && getComputedStyle(q('.res .r-pos')).fontSize === '48px' && getComputedStyle(q('.res .r-pos')).color !== GOLD && box('.rv-top .res').r >= 1920 - 64 - 1, qa('.rv-top .res span').map(txt).join(' '));
  ok('1. P2 race: RACE and the one short time end the top line (MAZDA... · RACE · FRI 13 NOV 20:27)', txt('.rv-top .sub').endsWith('· RACE · ' + Fmt.whenShort(j.session.date)), txt('.rv-top .sub'));
  ok('2. race story: point 0 is the grid slot (P7, START), then one point per lap (' + j.race.positions.length + '), P1 side up (3.9)', (() => { const p = qa('.pos .pt'); if (p.length !== j.race.positions.length + 1) return false; if (p.map(x => +x.dataset.p).join() !== [j.session.result.start].concat(j.race.positions).join()) return false; if (!p[0].classList.contains('grid')) return false; const y7 = +p[0].getAttribute('cy'), y4 = +p[p.length - 1].getAttribute('cy'); return y4 < y7; })(), qa('.pos .pt').map(x => x.dataset.p).join());
  ok('2. race story: START under the first point, LAP 15 under the last, a P label at every place (P4 P5 P6 P7)', qa('.pos-x span').map(txt).join('|') === 'START|LAP 15' && qa('.pos-wrap .yl').map(txt).join(' ') === 'P4 P5 P6 P7' &&
    Math.abs((box(qa('.pos-x span')[1]).l + box(qa('.pos-x span')[1]).r) / 2 - (box(qa('.pos .pt').pop()).l + box(qa('.pos .pt').pop()).r) / 2) < 2 &&
    Math.abs((box(qa('.pos-x span')[0]).l + box(qa('.pos-x span')[0]).r) / 2 - (box(qa('.pos .pt')[0]).l + box(qa('.pos .pt')[0]).r) / 2) < 2, qa('.pos-x span').map(txt).join('|') + ' / ' + qa('.pos-wrap .yl').map(txt).join(' '));
  // W9-B (findings-pass-7 idea 1): the gap to the leader by lap, a fainter line under the places, its seconds on the right, the pit lap marked
  {
    const gp = q('.pos .gp'), ln = q('.pos .ln'), pts = gp ? gp.getAttribute('points').trim().split(/\s+/) : [], dots = qa('.pos .pt');
    const sameX = pts.length === 15 && pts.every((p, i) => Math.abs(+p.split(',')[0] - +dots[i + 1].getAttribute('cx')) < 0.2);
    ok('2. W9-B race story: the gap line, one point per lap (15) under each lap\'s place, drawn before (behind) the places line, fainter (--ink-3, 2 px)', !!gp && sameX && gp.compareDocumentPosition(ln) === Node.DOCUMENT_POSITION_FOLLOWING &&
      getComputedStyle(gp).stroke !== getComputedStyle(ln).stroke && parseFloat(getComputedStyle(gp).strokeWidth) < parseFloat(getComputedStyle(ln).strokeWidth), pts.length + ' ' + (gp && getComputedStyle(gp).stroke));
    const ys = pts.map(p => +p.split(',')[1]);
    ok('2. W9-B the gap line: 0 at the top like P1, the largest gap (8.4, lap 15) at the foot (W12-B: the chart keeps its 124 px over the AHEAD strip while the card has room)', Math.abs(ys[14] - (124 - 16)) < 0.2 && ys[0] < ys[14] && q('.pos').getAttribute('height') === '124', ys.join(' '));
    ok('2. W11-C the right-hand axis: two ticks with sign and unit, +4.2 S / +8.4 S, 24 px --ink-3, at the right edge', qa('.pos-wrap .gl').map(txt).join(' / ') === '+4.2 S / +8.4 S' && qa('.pos-wrap .gl').every(e => getComputedStyle(e).fontSize === '24px') && Math.abs(box(qa('.pos-wrap .gl')[0]).r - box('.pos-wrap').r) < 1.5, qa('.pos-wrap .gl').map(txt).join(' / '));
    const pit = q('.pos line.pit'), pl = q('.pos-x .pit');
    ok('2. W9-B the pit lap (7) marked: a short tick at its lap and PIT under it', !!pit && pit.dataset.lap === '7' && Math.abs(+pit.getAttribute('x1') - +dots[7].getAttribute('cx')) < 0.2 && txt(pl) === 'PIT' &&
      Math.abs((box(pl).l + box(pl).r) / 2 - (box(dots[7]).l + box(dots[7]).r) / 2) < 2 && qa('.pos-x span').map(txt).join('|') === 'START|LAP 15', txt(pl));
    ok('2. W9-B the label says what the faint line is: POSITION · GAP TO P1', txt('.st-pos .lbl') === 'POSITION · GAP TO P1', txt('.st-pos .lbl'));
    ok('2. W9-B gapSeries (pure): the debrief form (positionByLap with gapToLeader / pitStop) is read the same; 2 laps or all missing = nothing',
      JSON.stringify(M.gapSeries({ positionByLap: [{ lap: 1, gapToLeader: 1.5, pitStop: false }, { lap: 2, gapToLeader: 2, pitStop: true }, { lap: 3, gapToLeader: null }, { lap: 4, gapToLeader: 3.25 }] })) === JSON.stringify({ gaps: [{ lap: 1, g: 1.5 }, { lap: 2, g: 2 }, { lap: 4, g: 3.25 }], pits: [2] }) &&
      M.gapSeries({ gaps: [1, 2], pits: [1] }).gaps.length === 0 && M.gapSeries({ gaps: [null, null, null, null] }).gaps.length === 0 && M.gapSeries({ positions: [3, 2, 1] }).gaps.length === 0 &&
      JSON.stringify(M.gapAxis([{ g: 0 }, { g: 8.4 }]).labels) === '["+4.2 S","+8.4 S"]');
  }
  ok('2. race story: the pace as stat pairs, MEDIAN 1:34.112 · FIELD 1:33.703 and +0.409 in red (3.4)', qa('.pace .sp').map(e => txt(e.querySelector('.k')) + ' ' + txt(e.querySelector('.v'))).join('|') === 'MEDIAN 1:34.112|FIELD 1:33.703' && txt('.pace .pd') === '+0.409' && q('.pace .pd').classList.contains('loss'), txt('.pace'));
  // ---------------- W10-C (findings-pass-8 findings 5, 6 and the RACES rip): the numbers that existed but were not drawn ----------------
  {
    // a chart label is clear when its text touches no line, no dot, no other label, and stays between the P column and the axis
    const clearOf = sel => {
      const e = typeof sel === 'string' ? q(sel) : sel; if (!e) return 'none';
      const rg = document.createRange(); rg.selectNodeContents(e); const r = rg.getBoundingClientRect(), ink = { l: r.left + 1, r: r.right - 1, t: r.top + 3, b: r.bottom - 3 };
      const sv = q('.pos').getBoundingClientRect(), why = [], inB = (px, py, pad) => px > ink.l - pad && px < ink.r + pad && py > ink.t - pad && py < ink.b + pad;
      qa('.pos polyline').forEach(pl => { const p = pl.getAttribute('points').trim().split(/\s+/).map(s => s.split(',').map(Number)); let hit = false;
        for (let i = 1; i < p.length && !hit; i++) for (let k = 0; k <= 30; k++) if (inB(sv.left + p[i - 1][0] + (p[i][0] - p[i - 1][0]) * k / 30, sv.top + p[i - 1][1] + (p[i][1] - p[i - 1][1]) * k / 30, 1.5)) { hit = true; break; }
        if (hit) why.push(pl.getAttribute('class') + ' line'); });
      qa('.pos .pt').forEach(c => { if (meet(box(c), ink)) why.push('dot ' + c.dataset.lap); });
      qa('.pos-wrap .gl, .pos-wrap .yl, .pos-wrap .gx').forEach(o => { if (o !== e && meet(box(o), { l: r.left, r: r.right, t: r.top, b: r.bottom })) why.push('label ' + txt(o)); });
      const W = box('.pos-wrap'); if (r.right > W.r - (q('.pos-wrap .gl') ? M.AXIS_W : 72) + 1 || r.left < W.l + 72 - 1 || r.top < W.t - 1 || r.bottom > W.b + 1) why.push('outside ' + JSON.stringify([r.left, r.right, r.top, r.bottom]));
      return why.join(',');
    };
    const lastGap = () => { const p = q('.pos .gp').getAttribute('points').trim().split(/\s+/).pop().split(',').map(Number), sv = q('.pos').getBoundingClientRect(); return [sv.left + p[0], sv.top + p[1]]; };
    // near: right beside the last point (a line that dives through the last lap may push it up to 120 px further left)
    const endOk = (near = true) => { const e = q('.ge'); if (!e) return false; const rg = document.createRange(); rg.selectNodeContents(e); const r = rg.getBoundingClientRect(), [lx, ly] = lastGap();
      return r.right <= lx - 6 && r.right >= lx - (near ? 48 : 150) && Math.abs((r.top + r.bottom) / 2 - ly) <= (near ? 48 : 96); };
    const n3 = qa('.cr .cr-n'), INK3 = getComputedStyle(q('.pos-x span')).color;
    ok('2. W11-C TIME LOST rows of a v7 answer (no cleanHere) say the laps are clean: 12 OF 14 CLEAN | 9 OF 14 CLEAN | 6 OF 14 CLEAN, 24 px --ink-3, between the name and the seconds',
      n3.map(txt).join('|') === '12 OF 14 CLEAN|9 OF 14 CLEAN|6 OF 14 CLEAN' && n3.every(e => getComputedStyle(e).fontSize === '24px' && getComputedStyle(e).color === INK3 && e.classList.contains('c-sample')) &&
      qa('.cr').every(c => box(c.querySelector('.c-name')).r <= box(c.querySelector('.cr-n')).l + 1 && box(c.querySelector('.cr-n')).r <= box(c.querySelector('.cr-lost')).l + 1), n3.map(txt).join('|'));
    ok('2. W10-C the end of the gap line: +8.400 (3 decimals; the axis ticks +4.2 S / +8.4 S), left of the last point', txt('.ge') === '+8.400' && endOk() && qa('.pos-wrap .gl').map(txt).join(' / ') === '+4.2 S / +8.4 S', txt('.ge'));
    ok('2. W10-C the end label touches no line, dot or label and is not clipped at the chart\'s right edge (the axis column)', clearOf('.ge') === '', clearOf('.ge'));
    ok('2. W10-C started P7, P7 after lap 1: no lap-1 label', !q('.g1'), txt('.g1'));
    // tonight's Lime Rock race as /api/review sends it: P20 start, P12 after lap 1, gaps 5.578 .. 12.653, no pit, pace 59.420 / 59.394
    const LIVE = () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.session.result.start = 20; r.session.result.field = 20; r.session.result.finish = 11;
      r.race.positions = [12, 11, 10, 10, 10, 12, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11]; r.race.gaps = [5.578, 5.463, 5.730, 5.698, 5.845, 7.924, 8.383, 8.588, 7.968, 8.241, 9.634, 10.909, 11.158, 11.792, 11.921, 12.653]; r.race.pits = [];
      r.race.pace = { mine: 59.420, field: 59.394, cars: 20 };
      // W11-C: the same race as review.cs v5 builds it from the rig's field log and recording (read offline by the builder)
      r.race.ahead = [0.879, 0.094, 2.654, 2.118, 2.283, 0.673, 0.944, 0.857, 0.527, 1.043, 2.002, 3.069, 3.536, 4.875, 4.486, 5.176];
      r.race.incidents = [{ lap: 1, corner: 'Uphill' }, { lap: 6, corner: 'Diving Turn' }, { lap: 14, corner: 'West Bend' }, { lap: 15, corner: 'Big Bend' }, { lap: 16, corner: 'Big Bend' }];
      r.session.best = { lap: 9, time: 58.571 }; r.session.date = 1796346835000; r.optimal = { time: 57.694, from: [{ sector: 1, lap: 9, date: 1796346835000 }] };
      r.race.corners = [{ n: 3, label: 'Uphill', name: 'Uphill', lost: 0.412, hit: 10, of: 10, clip: null }, { n: 1, label: 'Big Bend', name: 'Big Bend', lost: 0.204, hit: 9, of: 10, clip: null }, { n: 2, label: 'Esses', name: 'Esses', lost: 0.011, hit: 1, of: 10, clip: null }];
      r.race.cleanAir = null; r.map = Object.assign({}, r.map, { marks: [{ n: 1, p: 0.5375 }, { n: 2, p: 0.148 }, { n: 3, p: 0.30 }] }); delete r.race.bestRank; };
    await use('card-race', {}, LIVE);
    checkLook('W10-C the live Lime Rock race', '.show');
    ok('2. W10-C live race: lap 1 labelled P20 › P12, right of the lap-1 dot, clear of both lines', txt('.g1') === 'P20 › P12' && clearOf('.g1') === '' && box('.g1').l >= box(qa('.pos .pt')[1]).r, txt('.g1') + ' ' + clearOf('.g1'));
    ok('2. W10-C live race: the end label +12.653 at the last point, clear, inside the chart', txt('.ge') === '+12.653' && endOk() && clearOf('.ge') === '' && qa('.pos-wrap .gl').map(txt).join(' / ') === '+6.3 S / +12.7 S', txt('.ge') + ' ' + clearOf('.ge') + ' ' + qa('.pos-wrap .gl').map(txt).join(' / '));
    ok('2. W10-C live race: ESSES +0.011 (under 0.020 s) is dropped: two TIME LOST rows, 10 OF 10 CLEAN and 9 OF 10 CLEAN', qa('.cr').length === 2 && qa('.cr .cr-n').map(txt).join('|') === '10 OF 10 CLEAN|9 OF 10 CLEAN' && !/ESSES|\+0\.011/.test(txt('.rv-right')), qa('.cr').map(txt).join(' | '));
    ok('2. W10-C ... and its map mark goes with it (marks 1 and 2 drawn, 3 not)', (window.__mapStub.mk || []).map(m => m.n).join() === '1,2', JSON.stringify(window.__mapStub.mk));
    ok('2. W10-C live race: the pace pair as labels and numbers, MEDIAN 59.420 · FIELD 59.394 and +0.026 in red', qa('.pace .sp').map(e => txt(e.querySelector('.k')) + ' ' + txt(e.querySelector('.v'))).join('|') === 'MEDIAN 59.420|FIELD 59.394' && txt('.pace .pd') === '+0.026' && q('.pace .pd').classList.contains('loss'), txt('.pace'));
    // the start 1 place off is not a story; 2 places is
    await use('card-race', {}, () => { window.__fx['card-race'] = JSON.parse(RACE0); window.__fx['card-race'].session.result.start = 8; });
    ok('2. W10-C started P8, P7 after lap 1 (1 place): no lap-1 label', !q('.g1'), txt('.g1'));
    await use('card-race', {}, () => { window.__fx['card-race'] = JSON.parse(RACE0); window.__fx['card-race'].session.result.start = 9; });
    ok('2. W10-C started P9, P7 after lap 1 (2 places): P9 › P7, clear', txt('.g1') === 'P9 › P7' && clearOf('.g1') === '', txt('.g1') + ' ' + clearOf('.g1'));
    await use('card-race', {}, () => { window.__fx['card-race'] = JSON.parse(RACE0); window.__fx['card-race'].session.result.start = 19; });
    ok('2. W10-C from the back (P19): P19 › P7 and +8.400, both clear of the lines, the axis and each other', txt('.g1') === 'P19 › P7' && clearOf('.g1') === '' && clearOf('.ge') === '', clearOf('.g1') + ' / ' + clearOf('.ge'));
    // a gap line that falls at the end (he closes on the leader): the end label still finds a clear spot
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.gaps = [3.1, 4.0, 4.6, 5.2, 5.9, 6.3, 7.9, 7.2, 6.8, 6.5, 6.9, 7.4, 7.8, 4.1, 0.6]; r.session.result.start = 15; });
    ok('2. W10-C a gap that falls to +0.600 at the end: the end label clear, the lap-1 label clear', txt('.ge') === '+0.600' && endOk(false) && clearOf('.ge') === '' && clearOf('.g1') === '', txt('.ge') + ' ' + JSON.stringify(box('.ge')) + ' last ' + lastGap().join() + ' ' + clearOf('.ge') + ' / ' + clearOf('.g1'));
    // an answer from before v4 (no hit / of): the rows as before, no empty space
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.corners.forEach(c => { delete c.hit; delete c.of; }); });
    ok('2. W10-C an older answer without hit / of: no n OF m, the seconds still in one column', qa('.cr .cr-n').length === 0 && qa('.cr').length === 3 && new Set(qa('.cr-lost').map(e => Math.round(e.getBoundingClientRect().right))).size === 1);
    // under 3 laps: nothing new (no gap line, no labels), as before
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.positions = [5, 4]; r.race.gaps = [1.2, 2.3]; r.session.result.start = 9; });
    ok('2. W10-C a 2-lap race: no lap-1 label, no end label, no gap line', !q('.gx') && !q('.pos .gp'), qa('.gx').map(txt).join('|'));
    ok('4. W10-C helpers: lapOneLabel / endLabel / raceRows / raceMarks', M.lapOneLabel(20, [12, 11, 10]) === 'P20 › P12' && M.lapOneLabel(8, [7, 7, 7]) === '' && M.lapOneLabel(9, [7, 7, 7]) === 'P9 › P7' && M.lapOneLabel(20, [12, 11]) === '' && M.lapOneLabel(null, [12, 11, 10]) === '' &&
      M.endLabel([{ lap: 1, g: 5.5 }, { lap: 2, g: 12.653 }]) === '+12.653' && M.endLabel([]) === '' &&
      M.raceRows({ corners: [{ lost: 0.4 }, { lost: 0.02 }, { lost: 0.019 }, { lost: null }] }).length === 3 &&
      M.raceMarks([{ n: 1 }, { n: 2 }, { n: 3 }], { corners: [{ lost: 0.4 }, { lost: 0.2 }, { lost: 0.011 }] }).map(m => m.n).join() === '1,2' && M.raceMarks([{ n: 1 }], null).length === 1,
      [M.lapOneLabel(20, [12, 11, 10]), M.endLabel([{ g: 12.653 }])].join(' '));
    // ---------------- W11-C (findings-pass-9 3, 4, 7 and section 3): CLEAN, the axis unit, OPTIMAL, incident ticks, the AHEAD line ----------------
    window.__fx['card-race'] = JSON.parse(RACE0);
    await use('card-race');
    const dotAt = n => qa('.pos .pt').find(c => c.dataset.lap === String(n));
    {
      const gls = qa('.pos-wrap .gl'), axR = box('.pos-wrap').r, plotR = box('.pos').l + 872 - M.AXIS_W;
      ok('2. W11-C the axis: exactly two ticks, each "+n.n S", right-aligned to the chart edge, inside the axis column (clear of the plot)', gls.length === 2 && gls.every(e => /^\+\d+\.\d S$/.test(txt(e)) && Math.abs(box(e).r - axR) < 1.5 && box(e).l >= plotR + 8), gls.map(e => txt(e) + '@' + Math.round(box(e).l)).join(' '));
      // W12-B (findings-pass-10 finding 2): AHEAD leaves the gap chart for its own 28 px strip under START / LAP 15
      const gp = q('.pos .gp'), ln = q('.pos .ln'), strip = q('.ah-strip'), ah = q('.ah-strip .ah'), pts = ah ? ah.getAttribute('points').trim().split(/\s+/) : [];
      ok('2. W12-B no AHEAD line on the gap chart and no dashed key in the head row (the head row is POSITION · GAP TO P1 alone)', !q('.pos .ah') && !q('.st-head .ae') && !q('.st-head svg') && txt('.st-head') === 'POSITION · GAP TO P1', txt('.st-head'));
      const sb = strip ? box(strip) : null, px = box('.pos-x');
      ok('2. W12-B the strip: 28 px tall, right under START / LAP 15, the right half\'s full width', !!strip && Math.abs(sb.b - sb.t - 28) < 0.6 && Math.abs(sb.t - px.b) < 1.5 && Math.abs(sb.l - box('.pos-wrap').l) < 1 && Math.abs(sb.r - box('.pos-wrap').r) < 1, JSON.stringify(sb) + ' x ' + JSON.stringify(px));
      ok('2. W12-B one thin line in the dim tone (the gap line\'s), not dashed, one point per lap (15) at each lap\'s x', qa('.ah-strip .ah').length === 1 && pts.length === 15 &&
        pts.every((p, i) => Math.abs(+p.split(',')[0] - +dotAt(i + 1).getAttribute('cx')) < 0.2) && parseFloat(getComputedStyle(ah).strokeWidth) < parseFloat(getComputedStyle(ln).strokeWidth) &&
        getComputedStyle(ah).strokeDasharray === 'none' && getComputedStyle(ah).stroke === getComputedStyle(gp).stroke, pts.length + ' ' + (ah && getComputedStyle(ah).strokeDasharray));
      // its own scale: 0 at the bottom, ceil(max) whole seconds at the top: the fixture's largest is 2.431 -> 3 s
      const sys = pts.map(p => +p.split(',')[1]), want = g => 28 - 2 - g / 3 * 24;
      ok('2. W12-B the strip\'s own scale: 0 at the foot, 3 s (2.431 rounded up) at the top; 0.812 at lap 15, 2.431 at lap 7 highest', M.aheadTop([{ g: 2.431 }, { g: 0.812 }]) === 3 && Math.abs(sys[14] - want(0.812)) < 0.2 && Math.abs(sys[6] - want(2.431)) < 0.2 && Math.min.apply(null, sys) === sys[6], sys.join(' '));
      // no AHEAD point within 6 px (page y) of any position point: they live in different boxes
      const sv = q('.pos').getBoundingClientRect(), ss = q('.ah-strip svg').getBoundingClientRect(), pys = qa('.pos .pt').map(c => sv.top + +c.getAttribute('cy'));
      const ays = pts.map(p => ss.top + +p.split(',')[1]), near = ays.filter(a => pys.some(p => Math.abs(a - p) < 6));
      ok('2. W12-B no AHEAD point shares a y within 6 px with any position point (page y from the drawn paths)', ays.length === 15 && near.length === 0 && Math.min.apply(null, ays) - Math.max.apply(null, pys) >= 6, 'lowest place ' + Math.max.apply(null, pys).toFixed(1) + ', highest ahead ' + Math.min.apply(null, ays).toFixed(1));
      // AHEAD +0.812 right-aligned at the strip's end in the same tone, clear of the line
      const ae = box('.ah-strip .ae'), lastAh = ss.left + +pts[14].split(',')[0];
      ok('2. W12-B AHEAD +0.812 right-aligned at the strip\'s end, --ink-3 like the line, inside the strip, right of the last point', txt('.ah-strip .ae') === 'AHEAD +0.812' && Math.abs(ae.r - sb.r) < 1.5 && ae.t >= sb.t - 1 && ae.b <= sb.b + 1 &&
        ae.l >= lastAh + 8 && getComputedStyle(q('.ah-strip .ae .k')).color === getComputedStyle(q('.pos-x span')).color && getComputedStyle(q('.ah-strip .ae .v')).color === getComputedStyle(q('.pos-x span')).color, JSON.stringify(ae) + ' last point ' + lastAh.toFixed(1));
      ok('2. W11-C the leader\'s +8.400 stays clear at its own end', clearOf('.ge') === '', clearOf('.ge'));
      const ticks = qa('.pos line.inc'), G = GOLD;
      ok('2. W11-C incident ticks: one per lap with an incident (laps 3 and 10; two in lap 3 = one tick; lap 0 none), gold, above that lap\'s dot', ticks.map(t => t.dataset.lap).join() === '3,10' &&
        ticks.every(t => { const d = dotAt(+t.dataset.lap); return Math.abs(+t.getAttribute('x1') - +d.getAttribute('cx')) < 0.2 && +t.getAttribute('y2') < +d.getAttribute('cy') - 7 && getComputedStyle(t).stroke === G; }), ticks.map(t => t.dataset.lap + '@' + t.getAttribute('y1')).join(' '));
      ok('2. W11-C a tick touches no label (P column, axis, end labels) and stays inside the chart box', ticks.every(t => { const b = box(t); return !qa('.pos-wrap .gl, .pos-wrap .yl, .pos-wrap .gx').some(o => meet(box(o), b)) && b.t >= box('.pos-wrap').t - 1; }), ticks.map(t => JSON.stringify(box(t))).join(' '));
      // W27-A (findings-pass-23 item 9): an incident's turn beside its tick where it touches nothing (INCIDENT · L3 · T5 · T7), never a
      // sentence; a lap with no turn keeps its tick alone; 3x stays in the result
      const gi = qa('.pos-wrap .gi');
      ok('2. W27-A incident turns: each label is INCIDENT · L<lap> · <turns> of a ticked lap, caps, clear of lines, dots and labels', gi.length >= 1 &&
        gi.every(e => ['INCIDENT · L3 · T5 · T7', 'INCIDENT · L10 · T1'].indexOf(txt(e)) >= 0 && clearOf(e) === '' && ticks.some(t => t.dataset.lap === e.dataset.lap)) &&
        qa('.rv-top .res span').map(txt).some(t => t === '3x · +4.2 S'), gi.map(e => txt(e) + ' ' + clearOf(e)).join(' | '));
      const pk = qa('.pace .sp'), bk = qa('.bests .sp');
      ok('2. W11-C BEST 1:33.977 · OPTIMAL 1:33.412 under the pace pair, as stat pairs', bk.map(e => txt(e.querySelector('.k')) + ' ' + txt(e.querySelector('.v'))).join('|') === 'BEST 1:33.977|OPTIMAL 1:33.412' && box('.bests').t >= box('.pace').b - 1, txt('.bests'));
      const col = (a, b) => Math.abs(box(a).l - box(b).l) < 1.5;
      ok('2. W11-C the two rows stand in columns: BEST under MEDIAN, OPTIMAL under FIELD, each number under a number', col(pk[0].querySelector('.k'), bk[0].querySelector('.k')) && col(pk[0].querySelector('.v'), bk[0].querySelector('.v')) && col(pk[1].querySelector('.k'), bk[1].querySelector('.k')) && col(pk[1].querySelector('.v'), bk[1].querySelector('.v')),
        [pk[0], bk[0], pk[1], bk[1]].map(e => Math.round(box(e.querySelector('.k')).l) + '/' + Math.round(box(e.querySelector('.v')).l)).join(' '));
      ok('2. W11-C ... and the pace pair keeps its look: MEDIAN 1:34.112 · FIELD 1:33.703, +0.409 in red', pk.map(e => txt(e.querySelector('.k')) + ' ' + txt(e.querySelector('.v'))).join('|') === 'MEDIAN 1:34.112|FIELD 1:33.703' && txt('.pace .pd') === '+0.409' && q('.pace .pd').classList.contains('loss'), txt('.pace'));
      // W12-B (finding 8): race.bestRank {rank 5, of 19, fastest 93.521}: BEST 1:33.977 · 5 OF 19 · +0.456, then OPTIMAL 1:33.412 · FASTEST 1:33.521 (W27-A)
      ok('2. W12-B the BEST row: BEST 1:33.977 · 5 OF 19 · +0.456 | OPTIMAL 1:33.412 · FASTEST 1:33.521 (W27-A: the gap on BEST, no P)', bk.map(txt).join('|') === 'BEST 1:33.977 · 5 OF 19 · +0.456|OPTIMAL 1:33.412 · FASTEST 1:33.521', bk.map(txt).join('|'));
      ok('2. W12-B the rank and FASTEST are the tails (24 px), FIELD still over OPTIMAL, +0.409 over FASTEST\'s column, the row inside the right half',
        bk.every(e => getComputedStyle(e.querySelector('.r')).fontSize === '24px') && col(pk[1].querySelector('.r'), bk[1].querySelector('.r')) && box('.bests').r <= box('.rv-right').r + 1 && box('.pace').r <= box('.rv-right').r + 1 &&
        qa('.paces .r-v, .paces .v, .paces .pd').every(e => box(e).r <= box('.rv-right').r + 1), JSON.stringify(box('.bests')) + ' right ' + box('.rv-right').r);
      checkLook('W11-C race with AHEAD, ticks and OPTIMAL', '.show');
    }
    // an answer from before v5 (no ahead, no incidents, no optimal): nothing new is drawn, and the chart is as W10-C left it
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); delete r.race.ahead; delete r.race.incidents; delete r.race.bestRank; r.optimal = null; });
    ok('2. W11-C a v4 answer: no AHEAD strip, no tick, no BEST row; the gap line and +8.400 as before, the chart 124 px', !q('.ah-strip') && !q('.ae') && !q('.pos .inc') && !q('.bests') && !!q('.pos .gp') && txt('.ge') === '+8.400' && qa('.pace .sp').length === 2 && q('.pos').getAttribute('height') === '124' && qa('.pos-wrap .yl').map(txt).join(' ') === 'P4 P5 P6 P7', [!!q('.ah-strip'), !!q('.ae'), !!q('.pos .inc'), !!q('.bests')].join());
    // W12-B: a v5 answer (no bestRank): BEST · OPTIMAL as W11-C drew it, no rank, no FASTEST, empty tails
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); delete r.race.bestRank; r.v = 5; });
    ok('2. W12-B a v5 answer without bestRank: BEST 1:33.977 | OPTIMAL 1:33.412, no rank, no FASTEST', qa('.bests .sp').map(txt).join('|') === 'BEST 1:33.977|OPTIMAL 1:33.412' && !/ OF |FASTEST/.test(txt('.paces')) && qa('.bests .r').every(e => e.textContent === ''), txt('.bests'));
    // W12-B: a rank but no optimal of this race: FASTEST stands where OPTIMAL sits
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.optimal = null; });
    ok('2. W12-B bestRank and no optimal: BEST 1:33.977 · 5 OF 19 · +0.456 | FASTEST 1:33.521 (in OPTIMAL\'s place)', qa('.bests .sp').map(txt).join('|') === 'BEST 1:33.977 · 5 OF 19 · +0.456|FASTEST 1:33.521' && txt(qa('.bests .sp')[1].querySelector('.k')) === 'FASTEST', txt('.bests'));
    // the field file missing (ahead null, bestRank null), no verified recording (incidents null)
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.ahead = null; r.race.incidents = null; r.race.bestRank = null; });
    ok('2. W11-C ahead null and incidents null: no AHEAD strip, no tick; W12-B bestRank null: no rank', !q('.ah-strip') && !q('.ae') && !q('.pos .inc') && !/ OF |FASTEST/.test(txt('.paces')));
    // W18-C: the head's 8x grows its cost (8x · +4.2 S: one decimal, the axis form); a v6 answer, a null or under 0.1 s keeps 8x alone;
    // a long track name gives way (ellipsis) and the head's right edge stays inside the card
    const head = () => qa('.rv-top .res span').map(txt).join(' ');
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.session.result.inc = 8; r.race.incidentCost = 4.2; r.session.track = 'Autodromo Internazionale Enzo e Dino Ferrari'; r.session.config = 'Grand Prix Circuit'; });
    ok('2. W18-C the head says 8x · +4.2 S in the 8x\'s own span and size, its right edge inside the card at 1920 px with a long track name', head() === 'P4 /19 ▲3 8x · +4.2 S iR EST +41' && txt('.res .r-inc') === '8x · +4.2 S' && getComputedStyle(q('.res .r-inc')).fontSize === getComputedStyle(q('.res .r-ir')).fontSize &&
      box('.rv-top .res').r <= box('.rv-top').r + 1 && box('.rv-top').r <= 1920 && box('.rv-top .what').r <= box('.rv-top .res').l + 1, head() + ' ' + JSON.stringify(box('.rv-top .res')) + ' top ' + box('.rv-top').r);
    checkLook('W18-C the head with the incident cost', '.show');
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.session.result.inc = 8; delete r.race.incidentCost; r.v = 6; });
    ok('2. W18-C a v6 answer (no incidentCost): 8x alone', head() === 'P4 /19 ▲3 8x iR EST +41', head());
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.session.result.inc = 8; r.race.incidentCost = null; });
    ok('2. W18-C incidentCost null: 8x alone', head() === 'P4 /19 ▲3 8x iR EST +41', head());
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.session.result.inc = 8; r.race.incidentCost = 0.06; });
    ok('2. W18-C incidentCost under 0.1 s: 8x alone', head() === 'P4 /19 ▲3 8x iR EST +41', head());
    // every value null (he led every lap): no strip
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.ahead = r.race.positions.map(() => null); });
    ok('2. W12-B ahead all null: no AHEAD strip, the chart keeps its 124 px', !q('.ah-strip') && q('.pos').getAttribute('height') === '124');
    // he led laps 9-12 and the last lap: the line breaks where no car was ahead, and the label says the last lap had none (AHEAD –)
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.ahead = [1.2, 0.9, 1.6, 0.6, 1.1, 1.8, 2.4, 0.4, null, null, null, null, 0.3, 0.6, null]; });
    ok('2. W12-B laps led break the AHEAD line (two pieces) and a last lap led reads AHEAD – (the none dash)', qa('.ah-strip .ah').length === 2 && qa('.ah-strip .ah').map(e => e.getAttribute('points').trim().split(/\s+/).length).join() === '8,2' && txt('.ah-strip .ae') === 'AHEAD ' + F.none && !q('.pos .ah'), qa('.ah-strip .ah').map(e => e.getAttribute('points')).join(' | ') + ' ' + txt('.ah-strip .ae'));
    // W14-C (findings-pass-12 finding 6): he finished P1. First in P1 at the end of lap 10 (W27-A: positions[9], no field log here): the strip reads LED FROM L10 and the gap chart's end label LEADER
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.positions = [7, 6, 5, 4, 3, 3, 2, 2, 2, 1, 1, 1, 1, 1, 1]; r.race.gaps = [3, 2.5, 2, 1.8, 1.5, 1.2, 0.9, 0.7, 0.5, 0, 0, 0, 0, 0, 0]; r.race.ahead = [1.2, 0.9, 1.6, 0.6, 1.1, 1.8, 2.4, 0.4, 0.5, null, null, null, null, null, null]; });
    ok('2. W14-C led from lap 10 to the end: strip LED FROM L10, gap end label LEADER, no +0.000 and no none dash', txt('.ah-strip .ae') === 'LED FROM L10' && txt('.ge') === 'LEADER' && !/\+0\.000/.test(txt('.story')) && !txt('.ah-strip .ae').includes(F.none), txt('.ah-strip .ae') + ' / ' + txt('.ge'));
    // he led every lap: LEADER on both, the strip kept for its label (no line: nobody was ahead)
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.session.result.start = 1; r.session.result.finish = 1; r.race.positions = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]; r.race.gaps = r.race.positions.map(() => 0); r.race.ahead = r.race.positions.map(() => null); });
    // W15-D (finding 11a): LEADER once, as the gap chart's end label; the strip has no label of its own; the gaps are all under 0.5 s: no ticks
    ok('2. W15-D led every lap (gaps 0): LEADER once (the chart\'s end label), the strip says nothing, no axis ticks, no +0.000', txt('.ge') === 'LEADER' && txt('.ah-strip .ae') === '' && qa('.pos-wrap .gl').length === 0 && (txt('.story').match(/LEADER/g) || []).length === 1 && !/\+0\.000|\+0\.1 S|\+0\.2 S/.test(txt('.story')), txt('.ah-strip .ae') + ' / ' + txt('.ge') + ' / ' + qa('.pos-wrap .gl').length);
    // a largest gap of 0.4 s: still no ticks; of 0.5 s or more the two ticks come back
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.positions = [3, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]; r.race.gaps = [0.4, 0.3, 0.2, 0.1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]; r.race.ahead = r.race.positions.map(() => null); });
    ok('2. W15-D a largest gap of 0.4 s: no ticks; the helper agrees (0.5 s keeps its two)', qa('.pos-wrap .gl').length === 0 && M.gapAxis([{ g: 0.4 }]).labels.length === 0 && M.gapAxis([{ g: 0.5 }]).labels.length === 2, qa('.pos-wrap .gl').length);
    // W15-D (finding 11c): the FASTEST gap never leaves the card: +12.456 stays inside the card's right padding (64 px)
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.bestRank = { rank: 20, of: 20, fastest: r.session.best.time - 12.456 }; });
    {
      const card = box('.rv'), pad = parseFloat(getComputedStyle(q('.rv')).paddingRight), lim = card.r - pad + 1, rows = qa('.bests .sp, .bests .sp *, .pace .sp, .pace .sp *');
      const worst = Math.max.apply(null, rows.map(e => box(e).r));
      ok('2. W15-D FASTEST with +12.456 (W27-A: on BEST): the text reads BEST 1:33.977 · 20 OF 20 · +12.456 and FASTEST 1:21.521 and its right edge stays inside the card\'s right padding', /^BEST 1:33\.977 · 20 OF 20 · \+12\.456 OPTIMAL 1:33\.412 · FASTEST 1:21\.521$/.test(txt('.bests')) && worst <= lim, txt('.bests') + ' right ' + worst + ' limit ' + lim);
    }
    // W15-D (finding 11b): he holds the fastest lap: BEST keeps its rank, FASTEST is omitted
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.bestRank = { rank: 1, of: 20, fastest: r.session.best.time }; });
    ok('2. W15-D best equals fastest: BEST keeps its rank (1 OF 20, no gap), no FASTEST pair', !/FASTEST/.test(txt('.paces')) && txt(qa('.bests .sp')[0]) === 'BEST 1:33.977 · 1 OF 20', txt('.bests'));
    // he never led at the end (the fixture as read): the words are today's
    await use('card-race', {}, () => { window.__fx['card-race'] = JSON.parse(RACE0); });
    ok('2. W14-C never P1 at the end: the strip keeps AHEAD +5.176 and the end label its number, no LEADER', /^AHEAD \+\d+\.\d{3}$/.test(txt('.ah-strip .ae')) && !/LEADER|LED FROM/.test(txt('.story')), txt('.ah-strip .ae') + ' / ' + txt('.ge'));
    ok('2. W14-C ledFrom / ledLabel / aheadLabel: W27-A: the first lap he crossed in P1 (race.ledFrom when the field log gave it), grid slot skipped, null unless P1 at the end',
      JSON.stringify(M.ledFrom([7, 6, 2, 1, 1, 1], 7)) === '{"from":3,"every":false}' && JSON.stringify(M.ledFrom([1, 1, 1, 1], 1)) === '{"from":1,"every":true}' && JSON.stringify(M.ledFrom([1, 1, 2, 1, 1], null)) === '{"from":1,"every":false}' && JSON.stringify(M.ledFrom([20, 16, 15, 12, 8, 8, 8, 9, 9, 3, 1, 1], 20)) === '{"from":10,"every":false}' && JSON.stringify(M.ledFrom([20, 16, 15, 12, 8, 8, 8, 9, 9, 3, 1, 1], 20, 10)) === '{"from":10,"every":false}' && JSON.stringify(M.ledFrom([3, 2, 1, 1], 3, 2)) === '{"from":2,"every":false}' && M.ledFrom([3, 2, 2], 3, 2) === null &&
      M.ledFrom([7, 6, 2], 7) === null && M.ledFrom([1], null) === null && M.ledFrom(null, null) === null && M.ledLabel({ from: 10, every: false }) === 'LED FROM L10' && M.ledLabel({ every: true }) === 'LEADER' && M.ledLabel(null) === '' &&
      M.aheadLabel([{ lap: 3, g: 0.5 }], 3, { from: 2, every: false }) === 'LED FROM L2' && M.aheadLabel([{ lap: 3, g: 0.5 }], 3) === 'AHEAD +0.500');
    // W14-C (finding 7): FASTEST carries his gap to it; nothing when he is the fastest; a hair under the half-millisecond is nothing too
    ok('2. W14-C the gap to FASTEST: his best minus the fastest, thousandths, a plus sign, on BEST\'s tail (W27-A: 20 OF 20 · +1.748); none when he is the fastest',
      JSON.stringify(M.bestPairs({ time: 84.499 }, null, 5, F, { rank: 20, of: 20, fastest: 82.751 })) === '[["BEST","1:24.499",["20 OF 20 · +1.748"]],["FASTEST","1:22.751"]]' &&
      JSON.stringify(M.bestPairs({ time: 82.751 }, { time: 82.7 }, 5, F, { rank: 1, of: 20, fastest: 82.751 })) === '[["BEST","1:22.751",["1 OF 20"]],["OPTIMAL","1:22.700"]]' &&
      JSON.stringify(M.bestPairs({ time: 82.7514 }, null, 5, F, { rank: 1, of: 20, fastest: 82.751 })) === '[["BEST","1:22.751",["1 OF 20"]]]');
    // an optimal made with another day's sectors (an "ever" reference) is not this race's: no row
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.optimal.from[1].date = 1794000000000; });
    ok('2. W11-C an optimal built partly from another day: no OPTIMAL (W12-B: the rank row stays, FASTEST in OPTIMAL\'s place)', !/OPTIMAL/.test(txt('.paces')) && qa('.bests .sp').map(txt).join('|') === 'BEST 1:33.977 · 5 OF 19 · +0.456|FASTEST 1:33.521', txt('.bests'));
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.optimal.from[1].date = 1794000000000; delete r.race.bestRank; });
    ok('2. W11-C ... and without a rank (v5): no BEST row at all', !q('.bests'), txt('.bests'));
    // the live Lime Rock race with all of it: the labels and ticks find clear spots
    await use('card-race', {}, LIVE);
    ok('2. W11-C live race: ticks on laps 1, 6, 14, 15, 16; W12-B AHEAD +5.176 in the strip under the chart and +12.653 clear; BEST 58.571 · OPTIMAL 57.694 (a v5 answer: no rank)', qa('.pos line.inc').map(t => t.dataset.lap).join() === '1,6,14,15,16' && txt('.ae') === 'AHEAD +5.176' && box('.ae').t >= box('.pos-x').b - 1 && clearOf('.ge') === '' && clearOf('.g1') === '' &&
      qa('.bests .sp').map(e => txt(e)).join('|') === 'BEST 58.571|OPTIMAL 57.694', [qa('.pos line.inc').map(t => t.dataset.lap).join(), txt('.ae'), clearOf('.ge'), clearOf('.g1'), txt('.bests')].join(' / '));
    checkLook('W11-C the live Lime Rock race, v5', '.show');
    // W12-B: the same race as v6 sends it, with the field log's rank (his 58.571 P10 of 20, the fastest 58.085)
    await use('card-race', {}, () => { LIVE(); window.__fx['card-race'].race.bestRank = { rank: 10, of: 20, fastest: 58.085 }; });
    ok('2. W12-B live race v6: BEST 58.571 · 10 OF 20 · +0.486 | OPTIMAL 57.694 · FASTEST 58.085; AHEAD +5.176; the strip\'s top 6 s (5.176 rounded up)', qa('.bests .sp').map(txt).join('|') === 'BEST 58.571 · 10 OF 20 · +0.486|OPTIMAL 57.694 · FASTEST 58.085' && txt('.ah-strip .ae') === 'AHEAD +5.176' &&
      M.aheadTop(M.aheadSeries(window.__fx['card-race'].race)) === 6 && clearOf('.ge') === '' && clearOf('.g1') === '', [txt('.bests'), txt('.ah-strip .ae'), clearOf('.ge'), clearOf('.g1')].join(' / '));
    checkLook('W12-B the live Lime Rock race, v6', '.show');
    // the fullest race card: three rows, a clean-air card at another corner, AHEAD, ticks and BEST · OPTIMAL: all of it fits the right half
    await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.cleanAir.corner = { n: 7, label: 'T7', name: '', detected: false, p0: 0.4, pa: 0.42, p1: 0.44 }; });
    ok('2. W11-C the fullest race card shows the clean-air card too; W12-B with the rank row and the AHEAD strip', !!q('.story .cards .card') && qa('.cr').length === 3 && !!q('.ah-strip') && / OF 19/.test(txt('.bests')) && qa('.pos line.inc').length > 0, txt('.story'));
    ok('2. W12-B the fullest race card: the chart gives up the strip\'s 28 px (96), the clean-air card ends inside the right half, above the plan bar', q('.pos').getAttribute('height') === '96' && box('.story .cards .card').b <= box('.rv-right').b + 1 && box('.rv-right').b <= box('.rv-bottom').t, q('.pos').getAttribute('height') + ' ' + JSON.stringify(box('.story .cards .card')) + ' right ' + JSON.stringify(box('.rv-right')));
    checkLook('W11-C the fullest race card', '.show');
    ok('4. W11-C helpers: rowSample / gapAxis / aheadSeries / aheadLabel / incidentLaps / bestPairs',
      M.rowSample({ hit: 10, of: 10 }) === '10 OF 10 CLEAN' && M.rowSample({ onLap: 5 }) === 'LAP 5' && M.rowSample({}) === '' && M.sampleShort({ hit: 6, of: 8 }) === '6 OF 8 LAPS' &&
      JSON.stringify(M.gapAxis([{ g: 12.653 }]).labels) === '["+6.3 S","+12.7 S"]' &&
      JSON.stringify(M.aheadSeries({ ahead: [0.5, null, 1.25, 2] })) === JSON.stringify([{ lap: 1, g: 0.5 }, { lap: 3, g: 1.25 }, { lap: 4, g: 2 }]) && M.aheadSeries({ ahead: [1, 2] }).length === 0 && M.aheadSeries({ ahead: null }).length === 0 && M.aheadSeries({}).length === 0 &&
      M.aheadLabel([{ g: 0.812 }]) === 'AHEAD +0.812' && M.aheadLabel([]) === '' && M.aheadLabel([{ lap: 3, g: 0.5 }], 3) === 'AHEAD +0.500' && M.aheadLabel([{ lap: 3, g: 0.5 }], 4) === 'AHEAD ' + F.none &&
      M.aheadTop([{ g: 5.176 }]) === 6 && M.aheadTop([{ g: 2 }]) === 2 && M.aheadTop([{ g: 0.3 }]) === 1 &&
      JSON.stringify(M.bestPairs({ time: 58.571 }, { time: 57.694, from: [{ date: 5 }] }, 5, F, { rank: 10, of: 20, fastest: 58.085 })) === '[["BEST","58.571",["10 OF 20 · +0.486"]],["OPTIMAL","57.694",["FASTEST","58.085"]]]' &&
      JSON.stringify(M.bestPairs({ time: 58.571 }, null, 5, F, { rank: 10, of: 20, fastest: 58.085 })) === '[["BEST","58.571",["10 OF 20 · +0.486"]],["FASTEST","58.085"]]' &&
      M.bestPairs({ time: 58.571 }, null, 5, F, null) === null && M.bestPairs({ time: 58.571 }, null, 5, F, { rank: 0, of: 20 }) === null &&
      M.incidentLaps({ incidents: [{ lap: 3 }, { lap: 3 }, { lap: 0 }, { lap: 10 }, { lap: 2 }] }).join() === '2,3,10' && M.incidentLaps({ incidents: null }).length === 0 &&
      M.incidentCostText({ incidentCost: 4.2 }) === '+4.2 S' && M.incidentCostText({ incidentCost: 4.249 }) === '+4.2 S' && M.incidentCostText({ incidentCost: 0.099 }) === '' && M.incidentCostText({ incidentCost: null }) === '' && M.incidentCostText({}) === '' && M.incidentCostText(null) === '' &&
      JSON.stringify(M.bestPairs({ lap: 9, time: 58.571 }, { time: 57.694, from: [{ date: 5 }] }, 5, F)) === '[["BEST","58.571"],["OPTIMAL","57.694"]]' &&
      M.bestPairs({ time: 58.571 }, null, 5, F) === null && M.bestPairs(null, { time: 57.694 }, 5, F) === null && M.bestPairs({ time: 58.571 }, { time: 57.694, from: [{ date: 4 }] }, 5, F) === null && M.bestPairs({ time: 58.571 }, { time: 58.9 }, 5, F) === null,
      [M.rowSample({ hit: 10, of: 10 }), JSON.stringify(M.gapAxis([{ g: 12.653 }]).labels), M.aheadLabel([{ g: 0.812 }])].join(' '));
    // ---------------- W27-A (findings-pass-23): tonight's Road America GR86 race, won from P20. card-race-ra is /api/review as the live
    // irdash sent it (v7), with what v8 changes: pace.mine the median of the counted laps (85.501, RACES' MEDIAN), laps 2, 3, 4 incident,
    // the incident turns (T1, T4, T3 are made up from the card's own turn list: the field log has none)
    ok('4. W27-A helpers: rowSample says how many of all his laps were clean at the corner (cleanHere OF cleanOf), incidentText names the turns of one lap, caps',
      M.rowSample({ hit: 3, of: 4, cleanHere: 9, cleanOf: 11 }) === '9 OF 11 CLEAN HERE' && M.rowSample({ hit: 3, of: 4 }) === '3 OF 4 CLEAN' && M.rowSample({ hit: 3, of: 4, cleanHere: 12, cleanOf: 11 }) === '3 OF 4 CLEAN' &&
      M.rowSample({ cleanHere: 0, cleanOf: 11 }) === '0 OF 11 CLEAN HERE' &&
      M.incidentText({ incidents: [{ lap: 7, corner: 'T3' }, { lap: 7, corner: 'T3' }, { lap: 2, corner: '' }] }, 7) === 'INCIDENT · L7 · T3' && M.incidentText({ incidents: [{ lap: 7, corner: 't3' }, { lap: 7, corner: 'Left Hook' }] }, 7) === 'INCIDENT · L7 · T3 · LEFT HOOK' &&
      M.incidentText({ incidents: [{ lap: 2, corner: '' }] }, 2) === '' && M.incidentText({ incidents: null }, 2) === '' && M.incidentText(null, 2) === '',
      [M.rowSample({ hit: 3, of: 4, cleanHere: 9, cleanOf: 11 }), M.incidentText({ incidents: [{ lap: 7, corner: 'T3' }] }, 7)].join(' / '));
    const RA0 = JSON.stringify(FX['card-race-ra']);
    await use('card-race-ra'); j = FX['card-race-ra'];
    checkLook('W27-A Road America', '.show');
    ok('2. W27-A Road America: BEST 1:24.499 · 20 OF 20 · +1.748 | OPTIMAL 1:23.653 · FASTEST 1:22.751 (the gap measured from BEST, on BEST; no P on a lap rank)',
      qa('.bests .sp').map(txt).join('|') === 'BEST 1:24.499 · 20 OF 20 · +1.748|OPTIMAL 1:23.653 · FASTEST 1:22.751', qa('.bests .sp').map(txt).join('|'));
    ok('2. W27-A Road America: MEDIAN 1:25.501 · FIELD 1:24.584 and +0.917 in red (his counted laps\' median, RACES\' figure)',
      qa('.pace .sp').map(e => txt(e.querySelector('.k')) + ' ' + txt(e.querySelector('.v'))).join('|') === 'MEDIAN 1:25.501|FIELD 1:24.584' && txt('.pace .pd') === '+0.917' && q('.pace .pd').classList.contains('loss'), txt('.pace'));
    await use('card-race-ra', {}, () => { delete window.__fx['card-race-ra'].race.ledFrom; });
    ok('2. W27-A no field log (no race.ledFrom): the positions say it, the first crossing in P1 (positions[9] = lap 10): LED FROM L10', txt('.ah-strip .ae') === 'LED FROM L10', txt('.ah-strip .ae'));
    await use('card-race-ra', {}, () => { window.__fx['card-race-ra'] = JSON.parse(RA0); });
    // the counts per corner (8, 7, 9 of 11) are made up: the real ones need the rig's corner data, which this test does not have
    ok('2. W27-A Road America: each TIME LOST row says how many of his 11 laps were clean at that corner (8 | 7 | 9 OF 11 CLEAN HERE), not the coach\'s 3 OF 4',
      qa('.cr .cr-n').map(txt).join('|') === '8 OF 11 CLEAN HERE|7 OF 11 CLEAN HERE|9 OF 11 CLEAN HERE', qa('.cr .cr-n').map(txt).join('|'));
    ok('2. W27-A Road America: the head keeps 8x · +0.8 S (IncidentCost unchanged tonight); ticks on laps 2, 3, 4, 7; LED FROM L10 (race.ledFrom, RACES\' LEAD · L10)',
      qa('.rv-top .res span').map(txt).some(t => t === '8x · +0.8 S') && qa('.pos line.inc').map(t => t.dataset.lap).join() === '2,3,4,7' && txt('.ah-strip .ae') === 'LED FROM L10',
      [qa('.rv-top .res span').map(txt).join(' '), qa('.pos line.inc').map(t => t.dataset.lap).join(), txt('.ah-strip .ae')].join(' / '));
    {
      const gi = qa('.pos-wrap .gi'), want = { 2: 'INCIDENT · L2 · T1', 4: 'INCIDENT · L4 · T4', 7: 'INCIDENT · L7 · T3' };
      ok('2. W27-A Road America: an incident turn shows beside its lap where it has room, each clear of lines, dots and labels; lap 3 (no turn) none',
        gi.every(e => want[e.dataset.lap] === txt(e) && clearOf(e) === '') && !gi.some(e => e.dataset.lap === '3'), gi.map(e => txt(e) + ' ' + clearOf(e)).join(' | ') || 'no label');
    }
    // ---------------- W46-B/C: tomorrow's official GR86 Cup at Road America (card-race-official: card-race-ra with an official result,
    // P12 from P20 of 20, 4x of a 17x limit, iR EST +18, SOF 1450, the series GR86 CUP)
    const OF0 = JSON.stringify(FX['card-race-official']);
    await use('card-race-official'); j = FX['card-race-official'];
    checkLook('W46 official', '.show');
    ok('2. W46-C official: the top line says OFFICIAL · GR86 CUP · SOF 1450 · ' + Fmt.whenShort(j.session.date) + ' (the series names the car)', txt('.rv-top .sub') === 'OFFICIAL · GR86 CUP · SOF 1450 · ' + Fmt.whenShort(j.session.date), txt('.rv-top .sub'));
    ok('2. W46-B/C official: the result line P12 · FROM P20 4x / 17 · +0.8 S iR EST +18 (the limit after the count, iR an estimate; SOF on the sub line)', head() === 'P12 · FROM P20 4x / 17 · +0.8 S iR EST +18' && !q('.res .r-sof'), head());
    ok('2. W46-C official: the result line stays inside the card at 1920 px and clear of the title; ROAD AMERICA is not cut', box('.rv-top .res').r <= 1920 - 64 + 1 && box('.rv-top .what').r <= box('.rv-top .res').l + 1 && q('.rv-top .trk').scrollWidth <= q('.rv-top .trk').clientWidth + 1, JSON.stringify([box('.rv-top .what'), box('.rv-top .res'), q('.rv-top .trk').scrollWidth, q('.rv-top .trk').clientWidth]));
    await use('card-race-official', {}, () => { const r = window.__fx['card-race-official'].session.result; r.series = ''; });
    ok('2. W46-C official with no series match: TOYOTA GR86 · OFFICIAL · SOF 1450 · when', txt('.rv-top .sub') === 'TOYOTA GR86 · OFFICIAL · SOF 1450 · ' + Fmt.whenShort(j.session.date), txt('.rv-top .sub'));
    await use('card-race-official', {}, () => { window.__fx['card-race-official'] = JSON.parse(OF0); const r = window.__fx['card-race-official'].session.result; r.series = ''; r.sof = null; });
    ok('2. W46-C official with no series match and no SOF: OFFICIAL alone, no SOF part', txt('.rv-top .sub') === 'TOYOTA GR86 · OFFICIAL · ' + Fmt.whenShort(j.session.date) && !q('.res .r-sof'), txt('.rv-top .sub') + ' / ' + head());
    await use('card-race-official', {}, () => { window.__fx['card-race-official'] = JSON.parse(OF0); const r = window.__fx['card-race-official'].session.result; r.official = false; r.ai = true; r.series = ''; r.irating = null; });
    ok('2. W46-C a race with AI cars: AI RACE, no SOF even with a figure, no iR', txt('.rv-top .sub') === 'TOYOTA GR86 · AI RACE · ' + Fmt.whenShort(j.session.date) && !q('.res .r-sof') && !/iR/.test(head()), txt('.rv-top .sub') + ' / ' + head());
    await use('card-race-official', {}, () => { window.__fx['card-race-official'] = JSON.parse(OF0); const r = window.__fx['card-race-official'].session.result; r.official = false; r.ai = false; r.series = ''; r.incLimit = null; });
    ok('2. W46-B/C a plain race: RACE, and with no limit the count alone (4x · +0.8 S)', txt('.rv-top .sub') === 'TOYOTA GR86 · RACE · ' + Fmt.whenShort(j.session.date) && txt('.res .r-inc') === '4x · +0.8 S', txt('.rv-top .sub') + ' / ' + head());
    window.__fx['card-race-official'] = JSON.parse(OF0);
    window.__fx['card-race'] = JSON.parse(RACE0);
    await use('card-race'); j = FX['card-race'];
  }
  const crs = qa('.cr');
  ok('2. race story: TIME LOST, the three costliest corners in thousandths, each with a WATCH that has its clip', txt(q('.costly .lbl')) === 'TIME LOST' && crs.length === 3 && crs.map(c => c.dataset.n).join() === '1,5,12' && crs.every((c, i) => { const b = c.querySelector('.cr-watch'); return b && !b.disabled && b.dataset.clip === j.race.corners[i].clip.id && +b.dataset.at === j.race.corners[i].clip.at; }) && txt(crs[0].querySelector('.cr-lost')) === '+0.624' && getComputedStyle(crs[0].querySelector('.cr-lost')).color === LOSS, crs.map(txt).join(' | '));
  // P4 (findings-pass-4 item 4): the clean-air corner (T1) is already TIME LOST's first row: no card for it, and the bar says TIME
  // LOST's number (+0.624), never the one lap's (+0.183, LAPS shows that one)
  ok('2. P4 race story: the clean-air corner is in TIME LOST (TURN 1): no CLEAN AIR card', qa('.card').length === 0 && !/CLEAN AIR/.test(txt('.rv-right')), txt('.rv-right'));
  ok('2. P4 race story: the bar NEXT TIME | TURN 1 | MORE MIN SPEED | +0.624 (TIME LOST\'s number; the tip from the clean-air lap)', qa('.plan span').map(txt).join('|') === 'NEXT TIME|TURN 1|MORE MIN SPEED|+0.624', qa('.plan span').map(txt).join('|'));
  ok('2. P4 one corner, one number: TURN 1 shows +0.624 everywhere on the card screen, +0.183 nowhere', !/\+0\.183/.test(document.querySelector('#page').textContent) && (document.querySelector('#page').textContent.match(/\+0\.624/g) || []).length === 2, (document.querySelector('#page').textContent.match(/\+0\.\d{3}/g) || []).join(' '));
  ok('2. P4 caps everywhere on REVIEW: every corner name in TIME LOST and the bar is in capitals', qa('.c-name, .plan .pl-t').every(e => txt(e) === txt(e).toUpperCase()), qa('.c-name').map(txt).join('|'));
  oneSubject('race', 1, j.race.cleanAir.clip.id);
  window.__req.length = 0;
  crs[1].querySelector('.cr-watch').click(); await sleep(100);
  const vsrc = () => (M.Review.vid || {}).src || '', want = '/vault/video?id=' + encodeURIComponent(j.race.corners[1].clip.id) + '#t=' + j.race.corners[1].clip.at.toFixed(2);
  ok('2. WATCH on TURN 5 opens the one-lap clip (/vault/video) at its second in that clip (' + want + ')', !!q('.rv-watch') && vsrc() === want && txt('.rv-watch .w-cap') === 'TURN 5 · +0.409', vsrc() + ' ' + txt('.rv-watch .w-cap'));
  await until(() => q('.rv-watch .w-none'), 2000);
  ok('2. a clip that will not play (none here: file://) says NO VIDEO, REPLAY greyed', txt('.rv-watch .w-none') === 'NO VIDEO' && !q('.rv-watch video') && q('.rv-watch .replay').disabled, txt('.rv-watch'));
  const wg = golds().filter(e => e.closest('.rv-watch')), wb = box('.rv-watch');
  ok('2. the clip covers the page (SHOW under it), REPLAY and CLOSE, nothing gold on it', vis(q('.rv-watch .replay')) && vis(q('.rv-watch .close')) && wg.length === 0 && wb.t <= 88 + 1 && wb.b >= 1080 - 1 && wb.l <= 1 && wb.r >= 1919 &&
    document.elementFromPoint((box('.show').l + box('.show').r) / 2, (box('.show').t + box('.show').b) / 2).closest('.rv-watch') !== null, JSON.stringify(wb));
  ok('2. the clip ends itself after 10 s on the video\'s own clock (no timer)', window.__timers.length === 0, window.__timers.join());
  const goN = window.__go.length;
  document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }));
  await sleep(50);
  ok('3. Esc with the clip open closes the clip and stays on REVIEW', !q('.rv-watch') && window.__go.length === goN, JSON.stringify(window.__go));
  document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }));
  ok('3. the next Esc goes HOME (the shell)', window.__go.length === goN + 1 && window.__go[goN][0] === 'home', JSON.stringify(window.__go));
  q('.watch').click(); await sleep(50);
  ok('2. race: the bottom WATCH plays the clean-air card\'s clip', !!q('.rv-watch') && vsrc() === '/vault/video?id=clip-20261113-202708-lap12#t=5.50', vsrc());
  q('.rv-watch .close').click(); await sleep(20);
  ok('2. CLOSE puts the clip away', !q('.rv-watch'));
  q('.show').click();
  ok('3. race: SHOW TURN 1 opens screen 2 at the clean-air corner (Turn 1)', JSON.stringify(window.__go.slice(-1)[0]) === JSON.stringify(['review', { screen: 'laps', corner: 1, id: j.session.id, at: j.session.id }]), JSON.stringify(window.__go.slice(-1)[0]));
  // 3.1, the live bug: a race whose first card (T9a) is not the clean-air corner (T12b): the bar, SHOW and WATCH all follow the clean-air card
  await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.cards = JSON.parse(JSON.stringify(FX['card-practice-8'].cards)); r.cards[0].corner = { n: 9, label: 'T9a', name: '', detected: false, p0: 0.5, pa: 0.52, p1: 0.55 }; r.race.cleanAir.corner = { n: 14, label: 'T14b', name: '', detected: false, p0: 0.9, pa: 0.93, p1: 0.95 }; r.race.cleanAir.lost = 0.06; });
  // (P4: T14b is not one of TIME LOST's three, so its card stays, with its own number)
  ok('2. race story: a clean-air corner outside TIME LOST keeps its card: tag CLEAN AIR, no rank number, "MIN SPEED −3 MPH", TRY "MORE MIN SPEED", LAP 12', qa('.card').length === 1 && txt('.card .c-tag') === 'CLEAN AIR' && !vis(q('.card .mk')) && txt('.card .c-what') === 'MIN SPEED −3 MPH' && txt('.card .c-try .tip') === 'MORE MIN SPEED' && txt('.card .c-sample') === 'LAP 12' && txt('.card .c-name') === 'TURN 14B', txt('.card'));
  ok('3.1 the live race (first card T9a, clean air T14b): the bar reads NEXT TIME | TURN 14B | MORE MIN SPEED | +0.060', qa('.plan span').map(txt).join('|') === 'NEXT TIME|TURN 14B|MORE MIN SPEED|+0.060', qa('.plan span').map(txt).join('|'));
  ok('3.1 ... SHOW TURN 14B opens corner 14, WATCH plays the clean-air clip', +q('.show').dataset.n === 14 && txt('.show') === 'Show TURN 14B' && q('.acts .watch').dataset.clip === 'clip-20261113-202708-lap12' && (q('.show').click(), window.__go.slice(-1)[0][1].corner === 14), txt('.show'));
  // a race with no clips: no WATCH anywhere, the numbers still in one column (the empty 200 px slot)
  await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.corners.forEach(c => { c.clip = null; }); r.race.cleanAir.clip = null; });
  checkLook('race without clips', '.show');
  ok('3.2 race without clips: no WATCH button at all (no dead controls)', qa('button').filter(b => /watch/i.test(b.className)).length === 0, qa('button').map(b => b.className).join(','));
  ok('3.2 ... the corners keep a fixed 200 px slot, so the seconds stay in one column', qa('.cr-slot').length === 3 && qa('.cr-slot').every(s => Math.round(s.getBoundingClientRect().width) === 200) && new Set(qa('.cr-lost').map(e => Math.round(e.getBoundingClientRect().right))).size === 1, qa('.cr-lost').map(e => Math.round(e.getBoundingClientRect().right)).join());
  oneSubject('race without clips', 1, null);
  window.__fx['card-race'] = JSON.parse(RACE0);
  await use('card-race', {}, () => { window.__fx['card-race'].session.result.irating = null; });
  ok('1. race without the iRating change: P4 /19 ▲3 3x · +4.2 S', qa('.rv-top .res span').map(txt).join(' ') === 'P4 /19 ▲3 3x · +4.2 S', qa('.rv-top .res span').map(txt).join(' '));
  await use('card-race', {}, () => { window.__fx['card-race'].session.result.irating = -12; });
  ok('1. race with a loss: P4 /19 ▲3 3x · +4.2 S iR EST −12', qa('.rv-top .res span').map(txt).join(' ') === 'P4 /19 ▲3 3x · +4.2 S iR EST −12', qa('.rv-top .res span').map(txt).join(' '));
  window.__fx['card-race'].session.result.irating = 41;
  // W9-B (findings-pass-7 item 5): started last of 19 (START skips qualifying) is P4 · FROM P19, not ▲15; started P7 keeps ▲3 (above)
  await use('card-race', {}, () => { window.__fx['card-race'].session.result.start = 19; });
  ok('1. W9-B race from the back of the grid: P4 · FROM P19 3x · +4.2 S iR EST +41, no triangle, no /19, FROM in the result\'s green', qa('.rv-top .res span').map(txt).join(' ') === 'P4 · FROM P19 3x · +4.2 S iR EST +41' && !/▲/.test(txt('.rv-top .res')) && getComputedStyle(q('.res .from')).color === getComputedStyle(q('.res .r-up')).color && q('.res .from').classList.contains('r-up'), qa('.rv-top .res span').map(txt).join(' '));
  window.__fx['card-race'] = JSON.parse(RACE0);
  // W9-B: fewer than 3 laps with a gap, or none at all: no gap line, no axis, the label is POSITION
  await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); r.race.gaps = [null, 2.1, null, null, 3.0]; });
  ok('2. W9-B only 2 laps with a gap: no gap line, no right axis, no PIT, the label POSITION', !q('.pos .gp') && qa('.pos-wrap .gl').length === 0 && !q('.pos .pit') && txt('.st-pos .lbl') === 'POSITION', txt('.st-pos .lbl'));
  await use('card-race', {}, () => { const r = window.__fx['card-race'] = JSON.parse(RACE0); delete r.race.gaps; delete r.race.pits; });
  ok('2. W9-B no gaps at all (today\'s review.cs answer): the chart as before', !q('.pos .gp') && qa('.pos-wrap .gl').length === 0 && txt('.st-pos .lbl') === 'POSITION' && qa('.pos .pt').length === 16, txt('.st-pos .lbl'));
  window.__fx['card-race'] = JSON.parse(RACE0);

  // no complete lap
  await use('card-nolap'); j = FX['card-nolap'];
  checkLook('no full lap', '');
  ok('1. no full lap: NO FULL LAP big, CORNERS AFTER 1 LAP; no cards, no button to a screen with nothing on it, no plan', txt('.nolap .big') === 'NO FULL LAP' && txt('.nolap .say') === 'CORNERS AFTER 1 LAP' && !q('.card') && !document.querySelector('#page button') && !q('.plan'), txt('.rv-right'));
  ok('1. no full lap: the top line still says where and what (TEST DRIVE)', /· TEST DRIVE ·/.test(txt('.rv-top .sub')), txt('.rv-top'));
  ok('1. no full lap: the map shows the track, uncoloured, unmarked; its key shows only S/F', window.__mapCalls().join() === 'mount' && qa('.map-key .mk-i').map(txt).join('|') === 'S/F', window.__mapCalls().join() + ' ' + txt('.map-key'));

  // working: one label, asked again when irdash says the review list changed
  await use('card-working');
  checkLook('working', '');
  ok('1. working: one label, READING LAPS, nothing else', txt('.rv') === 'READING LAPS' && qa('.rv *').filter(vis).length === 2, txt('.rv'));
  ok('1. working: one request (the review), no map yet', window.__req.join(' ') === '/api/review?id=last', window.__req.join(' '));
  await sleep(1500);
  ok('1. working: nothing asked again by itself (no timer)', window.__req.length === 1 && window.__timers.length === 0, window.__req.join(' ') + ' ' + window.__timers.join());
  window.__setup.fx = 'card-practice-8'; window.__req.length = 0; window.__emit('list:review'); await sleep(300);
  ok('1. the review list changes (onList "review"): asked once more, and the card is there', window.__req[0] === '/api/review?id=last' && qa('.card').length === 3, window.__req.join(' '));
  window.__req.length = 0; window.__emit('list:review'); await sleep(200);
  ok('1. a ready card is not asked again when the list changes', window.__req.length === 0, window.__req.join(' '));

  // offline: no answer yet -> one label; then the last answer greyed
  await use('card-practice-8', {}, () => { for (const k in M.Review.memo) delete M.Review.memo[k]; window.__offline(true); });
  ok('1. offline at mount, nothing seen yet: one label, no request (the shell\'s banner says why)', txt('.rv') === 'PADDOCK OFFLINE' && window.__req.length === 0 && window.__banners.length === 0, txt('.rv') + ' / ' + window.__req.join(' '));
  window.__offline(false); await sleep(300);
  ok('1. Paddock back: the review is asked for once and shown', qa('.card').length === 3 && window.__req.filter(u => u === '/api/review?id=last').length === 1, window.__req.join(' '));
  window.__unmount(); window.__fail = true; window.__offline(true); window.__req.length = 0; window.__mount({}); await sleep(300);
  ok('1. offline with a review seen before: it shows greyed, nothing pressable', qa('.card').length === 3 && q('.rv').classList.contains('stale') && parseFloat(getComputedStyle(q('.rv')).opacity) < 0.6 && qa('.rv button').every(b => b.disabled), q('.rv').className);
  q('.card').click();
  ok('1. offline: a card press does nothing', window.__go.length === 0, JSON.stringify(window.__go));
  window.__fail = false; window.__offline(false); await sleep(300);
  ok('1. back online: asked again, no longer grey, pressable', !q('.rv').classList.contains('stale') && !q('.show').disabled, q('.rv').className);
  await use('card-practice-8', {}, () => { window.__fail = true; });
  ok('1. the answer fails while online (irdash restarting): the last answer greyed', q('.rv').classList.contains('stale') && qa('.card').length === 3);
  await use('card-practice-8', {}, () => { for (const k in M.Review.memo) delete M.Review.memo[k]; window.__fail = true; });
  ok('1. the answer fails while online, nothing seen before: REVIEW NOT READ', txt('.rv') === 'REVIEW NOT READ', txt('.rv'));
  window.__fail = false; window.__req.length = 0; window.__emit('list:review'); await sleep(300);
  ok('1. ... and the review list changing asks again', qa('.card').length === 3 && window.__req[0] === '/api/review?id=last', window.__req.join(' '));

  await use('card-practice-8'); window.__req.length = 0; window.__subLog.length = 0;
  window.__offline(true); await sleep(200);
  ok('1. online at mount, then Paddock goes: the card on screen greys, nothing pressable, nothing asked', q('.rv').classList.contains('stale') && qa('.card').length === 3 && qa('.rv button').every(b => b.disabled) && window.__req.filter(u => u.indexOf('/api/') === 0).length === 0 && !sub().some(x => x[0] === 'review-progress.js' && x[1] === 'mount'), q('.rv').className + ' ' + window.__req.join(' '));
  window.__offline(false); await sleep(300);
  ok('1. ... and back: asked again, no longer grey', !q('.rv').classList.contains('stale') && window.__req.indexOf('/api/review?id=last') >= 0, window.__req.join(' '));

  // LAPS (3.11: the button names its result; it replaced MORE DATA) on every state that has a session: left of SHOW, outlined, opens screen 2 at the whole lap
  for (const st of ['card-practice-8', 'card-practice-2', 'card-race']) {
    await use(st); const jj = FX[st], mb = q('.acts .laps'), sb = q('.acts .show');
    ok('3. ' + st + ': LAPS is on the bottom bar, left of SHOW, 64 px, outlined (not gold), 24 px type, still one gold fill; no MORE DATA', !!mb && vis(mb) && txt(mb) === 'Laps' && !!sb && box(mb).r <= box(sb).l && mb.offsetHeight >= 64 && getComputedStyle(mb).backgroundColor !== GOLD && parseFloat(getComputedStyle(mb).fontSize) >= 24 && golds().length === 1 && !q('.more'));
    ok('3. ' + st + ': the buttons fit the bar, and the plan and reference lines stop before them', (() => { const a = box('.acts'), pb = box('.plan-box'); return a.r <= 1920 - 63 && pb.r <= a.l + 1; })());
    mb.click();
    const gm = window.__go.filter(g => g[0] === 'review' && g[1] && g[1].screen === 'laps');
    ok('3. ' + st + ': LAPS calls ctx.go("review", {screen:"laps", id and at = the session}, no corner)', gm.length === 1 && gm[0][1].at === jj.session.id && gm[0][1].id === jj.session.id && gm[0][1].corner == null, JSON.stringify(window.__go));
  }
  await use('card-practice-8', {}, () => { window.__fail = true; });
  ok('3. the greyed (stale) card still shows LAPS, not pressable', !!q('.acts .laps') && q('.acts .laps').disabled && q('.rv').classList.contains('stale'));
  await use('card-working');
  ok('3. working: no LAPS', !q('.laps'));

  // ---------------- 3. the presses ----------------
  await use('card-practice-8'); j = FX['card-practice-8'];
  q('.show').click();
  ok('3. SHOW TURN 5: ctx.go(\'review\', {screen:\'laps\', corner:5}) (with the session, so the shell mounts screen 2)', JSON.stringify(window.__go.slice(-1)[0]) === JSON.stringify(['review', { screen: 'laps', corner: 5, id: j.session.id, at: j.session.id }]), JSON.stringify(window.__go));
  qa('.card')[1].click();
  ok('3. a press on card 2: screen 2 at its corner (Turn 1)', window.__go.slice(-1)[0][1].screen === 'laps' && window.__go.slice(-1)[0][1].corner === 1, JSON.stringify(window.__go.slice(-1)[0]));
  q('.watch').click(); await sleep(50);
  ok('3. WATCH: card 1\'s clip', !!q('.rv-watch') && (M.Review.vid || {}).src === '/vault/video?id=clip-20261112-092807-lap6#t=31.40', (M.Review.vid || {}).src);
  window.__unmount();
  ok('3. unmount stops the clip and takes it away', !document.querySelector('.rv-watch'));
  await use('card-practice-8', {}, () => { window.__fx['card-practice-8'] = JSON.parse(JSON.stringify(FX['card-practice-8'])); window.__fx['card-practice-8'].cards[0].clip = null; });
  ok('3.2 the subject has no clip: no WATCH button (not a greyed one), SHOW still there', !q('.watch') && !!q('.show'), qa('.acts button').map(txt).join('|'));
  window.__fx['card-practice-8'].cards[0].clip = { id: 'clip-20261112-092807-lap6', at: 31.4 };
  ok('3. no timer started by the page in any of this', window.__timers.length === 0, window.__timers.join());

  // ---------------- D4: the deck's REVIEW screen drives the card (the "workbench" state part: rv-subject / rv-show / rv-watch) ----------------
  try {
  await use('card-practice-8'); j = FX['card-practice-8'];
  const wb = (cmd, arg, seq) => window.__emit('state', { workbench: { cmd, arg: String(arg), seq } }, { workbench: true });
  M.Review.deckSeq = 100;
  wb('rv-subject', 12, 101); await sleep(60);
  oneSubject('D4 the deck picked card 3 (T12, no clip)', 12, null);
  wb('rv-subject', 1, 101); await sleep(60);
  ok('D4 the same seq again is not run twice (no replay of an old press)', +q('.show').dataset.n === 12, q('.show').dataset.n);
  wb('rv-subject', 1, 102); await sleep(60);
  oneSubject('D4 the deck picked card 2 (T1)', 1, 'clip-20261112-092807-lap4');
  window.__go.length = 0; wb('rv-show', 1, 103); await sleep(30);
  ok('D4 rv-show: the laps screen at that corner, as the page\'s own SHOW', JSON.stringify(window.__go.slice(-1)[0]) === JSON.stringify(['review', { screen: 'laps', corner: 1, id: j.session.id, at: j.session.id }]), JSON.stringify(window.__go));
  wb('rv-watch', 5, 104); await sleep(60);
  ok('D4 rv-watch on card 1: the subject is T5 and its clip plays', +q('.show').dataset.n === 5 && !!q('.rv-watch') && (M.Review.vid || {}).src === '/vault/video?id=clip-20261112-092807-lap6#t=31.40', (M.Review.vid || {}).src);
  wb('rv-next-thing', 5, 105); await sleep(30);
  ok('D4 a workbench command that is not the deck\'s REVIEW screen\'s changes nothing', +q('.show').dataset.n === 5);
  await use('card-practice-8', { subject: '12' });
  oneSubject('D4 mounted with opts.subject (the deck pressed from screen 2)', 12, null);
  await use('card-practice-8', { subject: '1', watch: true }); await until(() => !!q('.rv-watch'));
  ok('D4 mounted with opts.subject and opts.watch: the clip of that corner plays', !!q('.rv-watch') && (M.Review.vid || {}).src === '/vault/video?id=clip-20261112-092807-lap4#t=6.10', (M.Review.vid || {}).src);
  await use('card-practice-8', { screen: 'laps', corner: 5, id: 'x.ibt' }); await until(() => q('.rv-sub') && q('.rv-sub').children.length, 10000);
  M.Review.deckSeq = 200; window.__go.length = 0;
  wb('rv-subject', 12, 201); await sleep(30);
  ok('D4 on screen 2 a card press on the deck goes back to the card with that subject', JSON.stringify(window.__go.slice(-1)[0]) === JSON.stringify(['review', { id: 'x.ibt', at: 'x.ibt', subject: '12', watch: false }]), JSON.stringify(window.__go));
  wb('rv-show', 1, 202); await sleep(30);
  ok('D4 on screen 2 SHOW moves the laps screen to that corner', JSON.stringify(window.__go.slice(-1)[0]) === JSON.stringify(['review', { screen: 'laps', corner: 1, id: 'x.ibt', at: 'x.ibt' }]), JSON.stringify(window.__go));
  window.__unmount();
  ok('D4 no timer started by the page for the deck', window.__timers.length === 0, window.__timers.join());
  } catch (e) { ok('D4 the deck block ran to its end', false, String(e && e.stack || e)); }

  // which drive
  await use('card-practice-8', { at: 1794493687000 });
  ok('3. RACES\' REVIEW (opts.at = the race start): /api/review?id=last&at=1794493687000', window.__req[0] === '/api/review?id=last&at=1794493687000', window.__req[0]);
  await use('card-practice-8', { id: 'a b.ibt' });
  ok('3. opts.id: /api/review?id=a%20b.ibt', window.__req[0] === '/api/review?id=a%20b.ibt', window.__req[0]);
  await use('card-practice-8', { at: 'x.ibt' });
  ok('3. SHOW\'s own at (a file id): /api/review?id=x.ibt', window.__req[0] === '/api/review?id=x.ibt', window.__req[0]);

  // screens 2 and 3 by name
  await use('card-practice-8', { screen: 'laps', corner: 5, id: 'x.ibt' }); await until(() => q('.rv-sub') && q('.rv-sub').children.length, 10000);
  const lm = sub().find(x => x[0] === 'review-laps.js' && x[1] === 'mount');
  ok('3. opts.screen laps: review-laps.js (W4-4) mounted with the same opts, nothing asked by this page', !!lm && JSON.parse(lm[2]).corner === 5 && JSON.parse(lm[2]).id === 'x.ibt' && window.__req.length === 0 && !q('.rv:not(.rv-sub)'), JSON.stringify(sub()) + ' ' + window.__req.join(' ') + ' / ' + txt('.rv-sub') + ' / ' + (document.getElementById('page').innerHTML.slice(0, 200)));
  window.__emit('state', { workbench: { cmd: 'wb-next', seq: 3 } }, { workbench: true }); await sleep(20);
  ok('3. the deck\'s REVIEW arrows are screen 2\'s own business (it reads the workbench part itself): the card never calls its onDeck', !sub().some(x => x[1] === 'deck'), JSON.stringify(sub()));
  window.__unmount();
  ok('3. unmount unmounts screen 2', sub().some(x => x[0] === 'review-laps.js' && x[1] === 'unmount'));
  await use('card-practice-8', { screen: 'more' }); await until(() => q('.rv-sub') && q('.rv-sub').children.length);
  ok('3. opts.screen more with its module missing: one label, NOT AVAILABLE', txt('.rv-sub') === 'NOT AVAILABLE' && window.__req.length === 0, txt('.rv-sub'));
  await use('card-practice-8', {}, () => { window.__noMap = true; });
  ok('3. the map cannot draw: NO MAP, the cards still there', txt('.rv-map .map-host') === 'NO MAP' && qa('.card').length === 3, txt('.rv-map'));
  window.__noMap = false;

  // unmount leaves nothing
  await use('card-practice-8'); q('.watch').click(); await sleep(50); window.__unmount();
  const left = Object.keys(window.__ls).filter(k => k !== 'state').reduce((s, k) => s + window.__ls[k].length, 0);
  ok('3. unmount: no listener left (onList, online), the map unmounted, progress unmounted', left === 0 && window.__mapCalls().slice(-1)[0] === 'unmount' && sub().some(x => x[0] === 'review-progress.js' && x[1] === 'unmount'), left + ' ' + window.__mapCalls().join());
  const e = new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }); document.dispatchEvent(e);
  ok('3. after unmount the page no longer takes Esc', !e.defaultPrevented);
  window.__req.length = 0; window.__emit('list:review'); window.__emit('online', true); await sleep(300);
  ok('3. after unmount nothing is asked', window.__req.length === 0, window.__req.join(' '));

  // ---------------- the helpers ----------------
  ok('4. lint: a percentage, "mistake", "you should", 15 words fail; the fixture lines pass', M.lint('Pace 96.5 %') && M.lint('A mistake at Turn 5') && M.lint('You should brake later') && M.lint('one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen') && !M.lint(FX['card-practice-8'].plan));
  ok('4. secs (P3): thousandths with the loss sign, no unit: 0.31 = +0.310, −0.0604 = +0.060, 1.2345 = +1.235', M.secs(0.31) === '+0.310' && M.secs(-0.0604) === '+0.060' && M.secs(1.2345) === '+1.235' && M.secs(null) === '', [M.secs(0.31), M.secs(-0.0604), M.secs(1.2345)].join());
  ok('4. cornerName, one form in caps (P4): T5 = TURN 5, T9a = TURN 9A, T12B = TURN 12B; a named one = TURN 10 · ESSES; a free label in caps (3.5)', M.cornerName({ label: 'T5' }) === 'TURN 5' && M.cornerName({ label: 'T9a' }) === 'TURN 9A' && M.cornerName({ label: 'T12B' }) === 'TURN 12B' && M.cornerName({ label: 'T10', name: 'Esses' }) === 'TURN 10 · ESSES' && M.cornerName({ label: 'Hairpin' }) === 'HAIRPIN');
  ok('4. P4 cleanAirShown: no card when its corner is one of TIME LOST\'s three; a card when it is not; none without a clean-air card', !M.cleanAirShown({ corners: [{ n: 3 }, { n: 1 }], cleanAir: { corner: { n: 3 } } }) && M.cleanAirShown({ corners: [{ n: 3 }, { n: 1 }, { n: 2 }, { n: 7 }], cleanAir: { corner: { n: 7 } } }) && !M.cleanAirShown({ corners: [{ n: 3 }] }));
  ok('4. P4 subject: a clean-air corner in TIME LOST takes TIME LOST\'s number (Uphill +0.412, not the lap\'s +0.417), keeps its tip and clip', (() => { const s = M.subject({ race: { corners: [{ n: 3, label: 'Uphill', lost: 0.412, clip: { id: 'a', at: 1 } }], cleanAir: { corner: { n: 3, label: 'Uphill' }, lost: 0.417, phase: 'apex', advice: true, clip: { id: 'b', at: 2 } } } }); return s.lost === 0.412 && s.clip.id === 'b' && M.tipShort(s) === 'MORE MIN SPEED'; })());
  // S1 (live 2026-12-03 21:00): a corner whose label is its name showed "Left Hook · Left Hook"; a named corner shows its name once
  ok('4. cornerName: a named corner once (label Left Hook, name Left Hook = LEFT HOOK); a numbered one TURN 9A; no label = TURN n · name', M.cornerName({ label: 'Left Hook', name: 'Left Hook' }) === 'LEFT HOOK' && M.cornerName({ label: 'Left Hook', name: 'left hook' }) === 'LEFT HOOK' && M.cornerName({ label: 'T9a', name: '' }) === 'TURN 9A' && M.cornerName({ n: 4, name: 'Left Hook' }) === 'TURN 4 · LEFT HOOK', M.cornerName({ label: 'Left Hook', name: 'Left Hook' }));
  { const keep = JSON.stringify(window.__fx['card-practice-8']);
    await use('card-practice-8', {}, () => { const c = window.__fx['card-practice-8'].cards[0].corner; c.label = 'Left Hook'; c.name = 'Left Hook'; });
    const cn = txt(q('.card .c-name')), bar = qa('.plan span').map(txt).join('|');
    ok('4. the fixture corner "Left Hook": the TIME LOST card and the NEXT TIME bar say it once', cn === 'LEFT HOOK' && /^NEXT TIME\|LEFT HOOK\|/.test(bar) && !/LEFT HOOK · LEFT HOOK/i.test(document.querySelector('#page').textContent), cn + ' / ' + bar);
    window.__fx['card-practice-8'] = JSON.parse(keep); }
  ok('4. resultParts (Fmt.result): P4 /19 ▲3 3x iR EST +41 / P9 /12 ▼2 / P5 = / nothing without a finish', M.resultParts({ finish: 4, start: 7, field: 19, inc: 3, irating: 41 }).map(x => x.t).join(' ') === 'P4 /19 ▲3 3x iR EST +41' && M.resultParts({ finish: 9, start: 7, field: 12 }).map(x => x.k).join() === 'pos,of,down' && M.resultParts({ finish: 5, start: 5 }).map(x => x.t).join(' ') === 'P5 =' && M.resultParts({ finish: 0 }).length === 0);
  ok('4. whatShort reads the fields, not the sentence: brake 14 m = BRAKE 14 M EARLY; entry 4 km/h = ENTRY −4 KM/H; no phase = NO SINGLE CAUSE', M.whatShort({ phase: 'brake', value: 14, unit: 'm', happened: 'You braked 99 m earlier' }) === 'BRAKE 14 M EARLY' && M.whatShort({ phase: 'entry', value: 4, unit: 'km/h' }) === 'ENTRY −4 KM/H' && M.whatShort({ phase: '', value: null }) === 'NO SINGLE CAUSE');
  ok('4. tipShort from advice + board: BRAKE AT 150 M / BRAKE LATER / nothing without advice', M.tipShort({ phase: 'brake', board: 150, advice: true }) === 'BRAKE AT 150 M' && M.tipShort({ phase: 'brake', board: null, advice: true }) === 'BRAKE LATER' && M.tipShort({ phase: 'brake', board: 150, advice: false }) === '');
  ok('4. subject: a race\'s clean-air card, else the first card, else the costliest corner (3.1)', M.subject({ cards: [{ rank: 1, corner: { n: 9 } }], race: { cleanAir: { corner: { n: 12 } } } }).corner.n === 12 && M.subject({ cards: [{ rank: 2, corner: { n: 3 } }, { rank: 1, corner: { n: 9 } }] }).corner.n === 9 && M.subject({ cards: [], race: { corners: [{ n: 4, label: 'T4', lost: 0.2, clip: null }] } }).corner.n === 4);
  ok('4. lap1 (thousandths, Fmt.lap): 94.1 = 1:34.100, 59.9996 = 1:00.000, none = empty', M.lap1(94.1) === '1:34.100' && M.lap1(59.9996) === '1:00.000' && M.lap1(null) === '', M.lap1(94.1) + ' ' + M.lap1(59.9996));

  out.push('DONE');
  const o = document.getElementById('out'); o.textContent = out.join('\n'); o.hidden = false;
};
</script>
'@

Section '1-3. the page'
$url = Page 't' '' $run
# real time through DevTools at the top screen's 1920 x 1080 (W2, 2026-12-03): under --virtual-time-budget the page's dynamic imports
# (screen 2, the progress band) resolved late or never on a busy PC, so checks that wait on them failed by chance
. (Join-Path $PSScriptRoot 'tools\cdp-lib.ps1')
function Run-Cdp([string]$u, [int]$sec) {
  try {
    Cdp-Open $u 1920 1080 -Port 10133 -Extra @('--allow-file-access-from-files')
    $null = Wait-Until "/DONE/.test((document.getElementById('out') || {}).textContent || '')" $sec
    return [string](Cdp-Eval "(document.getElementById('out') || {}).textContent || ''")
  } finally { Cdp-Close }
}
function Shots-Cdp($list) {     # $list: @(@(png, url), ...); one Chrome, a few seconds on each
  try {
    Cdp-Open 'about:blank' 1920 1080 -Port 10133 -Extra @('--allow-file-access-from-files')
    foreach ($x in $list) { Remove-Item $x[0] -ErrorAction SilentlyContinue; $null = Cdp 'Page.navigate' @{ url = $x[1] }; Start-Sleep -Seconds 3; Cdp-Shot $x[0]
      if (Test-Path $x[0]) { $script:pass++; "  ok    picture: $($x[0])" } else { $script:fail++; "  FAIL  no picture $($x[0])" } }
  } finally { Cdp-Close }
}
$text = Run-Cdp $url 240
$lines = @($text -split [char]10 | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ -match '^(ok|FAIL) ' })
$lines | ForEach-Object { '  ' + $_ }
$pass += @($lines | Where-Object { $_ -match '^ok' }).Count; $fail += @($lines | Where-Object { $_ -match '^FAIL' }).Count
if ($text -notmatch 'DONE') { '  FAIL  the page test did not finish'; $fail++; Get-Content "$tmp\err.txt" -ErrorAction SilentlyContinue | Select-Object -Last 8 }

Section '4. source'
function Src($what, $cond) { if ($cond) { $script:pass++; "  ok    4. $what" } else { $script:fail++; "  FAIL  4. $what" } }
$js = [IO.File]::ReadAllText((Join-Path $app 'pages\review.js'))
$cs = [IO.File]::ReadAllText((Join-Path $app 'pages\review.css'))
$code = [regex]::Replace($js, '(?m)//.*$|(?s)/\*.*?\*/', '')
Src 'review.js is a page module (export default with name, title, mount, unmount, onState)' ($js -match "export default \{\s*name: 'review', title: 'REVIEW'" -and $js -match 'mount\(el, ctx\)' -and $js -match 'unmount\(\)' -and $js -match 'onState\(state, changed\)')
Src 'no timers in review.js (setInterval, setTimeout), no EventSource, no own fetch: data.json only' ($code -notmatch 'setInterval|setTimeout|EventSource' -and $code -notmatch '(?<![.\w])fetch\(' -and $code -match 'data\.json\(')
Src 'no banner calls (the shell owns the offline banner)' ($code -notmatch 'banner\(')
# W9-B: review.cs's race JSON carries what the gap line reads (gaps per lap from positionByLap.gapToLeader, pits from pitStop); review-test runs it on a race
$rcs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\review.cs'))
$ar = [regex]::Match($rcs, '(?s)static void AppendRace\(.*?\r?\n        \}').Value
Src 'W9-B review.cs AppendRace emits "gaps" (gapToLeader per lap, null where missing) and "pits" (the laps with pitStop) beside positions' ($ar -match '\\"gaps\\":\[' -and $ar -match '\\"pits\\":\[' -and $ar -match '"gapToLeader"' -and $ar -match '"pitStop"' -and $ar -match 'Append\("null"\)')
Src 'W10-C review.cs AppendRace emits "hit" and "of" per corner, drops rows under RaceRowMin (0.020), and the signature line says what r and v are' ($ar -match '\\"hit\\":' -and $ar -match '\\"of\\":' -and $ar -match 'med < RaceRowMin' -and $rcs -match 'const double RaceRowMin = 0\.020' -and $rcs -match '// r = LapRules\.Version .*v = Review\.Version')
Src 'W11-C review.cs AppendRace emits "ahead" (null without a field log) and "incidents" (null without a verified recording); W12-B "bestRank" (null without a field log), Review.Version 8 (W27-A), the answer shape in one comment at AppendRace' ($ar -match '\\"ahead\\":' -and $ar -match '\\"incidents\\":' -and $ar -match '\\"bestRank\\":' -and $rcs -match 'public const int Version = 8;' -and $rcs -match '(?s)// The race record of /api/review \(v 8\).*?ahead \[s\].*?incidents \[\{lap, corner\}\].*?bestRank \{rank, of, fastest\}.*?static void AppendRace' -and $rcs.Contains('Debrief.RaceIncidents(file, bestLap, track, corners)') -and $rcs.Contains('internal static string BestRank(RfData d)'))
Src 'W18-C review.cs AppendRace emits "incidentCost" (null without one) and RaceExtras sums IncidentCost over the incident laps' ($ar -match '\\"incidentCost\\":' -and $rcs.Contains('internal static double IncidentCost(List<KeyValuePair<int, string>> inc, List<LapRec> laps)') -and $rcs.Contains('double cost = IncidentCost(inc, laps);'))
Src 'W12-B review.css: no AHEAD line on the gap chart, no dashed key; the strip has its own rule' ($cs -notmatch '\.pos \.ah\b' -and $cs -notmatch 'ae-k' -and $cs -notmatch 'stroke-dasharray' -and $cs -match '\.rv \.ah-strip \{')
$dcs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\debrief.cs'))
Src 'W11-C debrief.cs: one accessor for the race incidents, verified recordings only, and the debrief''s own incident list uses the same lap rule (W32-C: the debrief list, RaceIncidents and IncidentWall, three callers)' ($dcs -match 'internal static List<KeyValuePair<int, string>> RaceIncidents\(' -and $dcs -match 'if \(sess == null \|\| assoc != "verified"\) return null;' -and ([regex]::Matches($dcs, 'IncidentLap\(laps, ')).Count -eq 3)
Src 'no colour literal in review.js or review.css' (($js + $cs) -notmatch '(?i)#[0-9a-f]{3,8}\b(?![\w-])\s*[;,)]|\brgba?\(|\bhsla?\(')
Src 'the screens by name: review-laps.js, review-more.js, review-progress.js; the map from lib/map.js' ($js.Contains("'./review-laps.js'") -and $js.Contains("'./review-more.js'") -and $js.Contains("'./review-progress.js'") -and $js.Contains("'../lib/map.js'"))
Src 'WATCH uses the recorder''s one-lap clip route (/vault/video), not the whole-session one' ($js.Contains("'/vault/video?id='") -and -not $js.Contains('/api/rec/session-video?id='))

# ---------------- 5. with the real W4-4 and W4-6 modules (when they are in the tree): the hand-over and the progress band's fit ----------------
Section '5. the real screen 2 and progress band'
$realLaps = Test-Path (Join-Path $app 'pages\review-laps.js'); $realProg = Test-Path (Join-Path $app 'pages\review-progress.js')
if ($realLaps -and $realProg) {
  Copy-Item -Recurse $app "$tmp\app2"
  if (-not (Test-Path "$tmp\app2\lib\map.js")) { Copy-Item -Force (Join-Path $fix 'map-stub.js') "$tmp\app2\lib\map.js" }   # the real W4-2 map when it is in the tree
  $fx2 = $fxP + ",`n'progress': " + (& $read 'progress-four.json')
  function Page2([string]$name, [string]$setup, [string]$run) {
    $h = $shellSrc.Replace('/*FX*/', $fx2).Replace('/*SETUP*/', $setup).Replace('<!--RUN-->', $run)
    [IO.File]::WriteAllText("$tmp\app2\$name.html", $h, $utf8)
    return 'file:///' + ("$tmp\app2\$name.html" -replace '\\', '/')
  }
  $run2 = @'
<script>
window.__run = async () => {
  const out = [], ok = (what, cond, why) => out.push((cond ? 'ok ' : 'FAIL ') + what + (cond || why == null ? '' : ' -> ' + why));
  const sleep = ms => new Promise(r => setTimeout(r, ms)), q = s => document.querySelector('#page ' + s);
  // the band's own stylesheet loads after its words: measure once it has drawn its grid with its css (W2: a race under load)
  for (let i = 0; i < 200 && !(q('.rv-progress .rp-grid') && getComputedStyle(q('.rv-progress .rp-grid')).display === 'grid'); i++) await sleep(50);
  const band = q('.rv-progress'), R = q('.rv-right').getBoundingClientRect(), B = band.getBoundingClientRect();
  ok('5. the real progress band (W4-6) mounts under the plan and shows its section', !band.hidden && band.textContent.trim().length > 0 && B.top >= q('.rv-bottom').getBoundingClientRect().bottom - 1, band.textContent.slice(0, 80));
  ok('5. with it, the three cards still fit their half and the band ends on screen (band ' + Math.round(B.height) + ' px)', [...document.querySelectorAll('#page .card')].every(c => c.getBoundingClientRect().bottom <= R.bottom + 1 && c.getBoundingClientRect().top >= R.top - 1) && B.bottom <= 1080 + 1, JSON.stringify({ R: [R.top, R.bottom], B: [B.top, B.bottom] }));
  ok('5. it asked /api/review/progress with the track\'s name (the engine matches by name)', window.__req.some(u => /^\/api\/review\/progress\?car=Toyota%20GR86&track=Road%20Atlanta$/.test(u)), window.__req.join(' '));
  window.__unmount(); window.__mount({ screen: 'laps', corner: 5, id: 'x.ibt', at: 'x.ibt' });
  const pg = document.getElementById('page'); for (let i = 0; i < 100 && !/THIS LAP/i.test(pg.textContent); i++) await sleep(50);
  ok('5. SHOW ME\'s screen: the real review-laps.js (W4-4) takes over inside REVIEW (its lap chips)', !q('.rv:not(.rv-sub)') && /THIS LAP/i.test(pg.textContent) && !/Coming with the next update/.test(pg.textContent), pg.textContent.slice(0, 120));
  window.__unmount();
  out.push('DONE'); const o = document.getElementById('out'); o.textContent = out.join('\n'); o.hidden = false;
};
</script>
'@
  $u2 = Page2 't2' '' $run2
  $t2 = Run-Cdp $u2 90
  $l2 = @($t2 -split [char]10 | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ -match '^(ok|FAIL) ' }); $l2 | ForEach-Object { '  ' + $_ }
  $pass += @($l2 | Where-Object { $_ -match '^ok' }).Count; $fail += @($l2 | Where-Object { $_ -match '^FAIL' }).Count
  if ($t2 -notmatch 'DONE') { '  FAIL  the real-module test did not finish'; $fail++ }
  Shots-Cdp @(foreach ($s in @(@('practice-8-progress', "window.__setup = { fx: 'card-practice-8', online: true, opts: {} };"), @('show-me-laps', "window.__setup = { fx: 'card-practice-8', online: true, opts: { screen: 'laps', corner: 5, id: 'x.ibt', at: 'x.ibt' } };"))) {
    , @((Join-Path $shots ('review-card-' + $s[0] + '.png')), (Page2 ('s-' + $s[0]) $s[1] '')) })
} else { '  (W4-4 / W4-6 not in this tree: section 5 skipped)' }

# ---------------- one picture per state ----------------
Section 'pictures'
# the pictures: the stand-ins for screen 2 and progress (progress kept out), the real map when W4-2 is in the tree
Copy-Item -Recurse "$tmp\app" "$tmp\appP"
if ($realMap) { Copy-Item -Force (Join-Path $app 'lib\map.js') "$tmp\appP\lib\map.js" }
$shotsList = @(
  @('practice-8', "window.__setup = { fx: 'card-practice-8', online: true, opts: {} };"),
  @('practice-2', "window.__setup = { fx: 'card-practice-2', online: true, opts: {} };"),
  @('race', "window.__setup = { fx: 'card-race', online: true, opts: {} };"),
  @('race-from-back', "window.__setup = { fx: 'card-race', online: true, opts: {} }; window.__fx['card-race'].session.result.start = 19;"),
  # W10-C: tonight's Lime Rock race as /api/review sends it (P20 start, gaps to +12.653, ESSES +0.011 dropped)
  @('race-limerock', "window.__setup = { fx: 'card-race', online: true, opts: {} }; (r => { r.session.result.start = 20; r.session.result.field = 20; r.session.result.finish = 11; r.race.positions = [12,11,10,10,10,12,11,11,11,11,11,11,11,11,11,11]; r.race.gaps = [5.578,5.463,5.730,5.698,5.845,7.924,8.383,8.588,7.968,8.241,9.634,10.909,11.158,11.792,11.921,12.653]; r.race.pits = []; r.race.pace = { mine: 59.420, field: 59.394, cars: 20 }; r.race.corners = [{ n: 3, label: 'Uphill', name: 'Uphill', lost: 0.412, hit: 10, of: 10, clip: null }, { n: 1, label: 'Big Bend', name: 'Big Bend', lost: 0.204, hit: 9, of: 10, clip: null }, { n: 2, label: 'Esses', name: 'Esses', lost: 0.011, hit: 1, of: 10, clip: null }]; r.race.cleanAir = null; r.race.ahead = [0.879,0.094,2.654,2.118,2.283,0.673,0.944,0.857,0.527,1.043,2.002,3.069,3.536,4.875,4.486,5.176]; r.race.incidents = [{ lap: 1, corner: 'Uphill' }, { lap: 6, corner: 'Diving Turn' }, { lap: 14, corner: 'West Bend' }, { lap: 15, corner: 'Big Bend' }, { lap: 16, corner: 'Big Bend' }]; r.session.best = { lap: 9, time: 58.571 }; r.session.date = 1796346835000; r.optimal = { time: 57.694, from: [{ sector: 1, lap: 9, date: 1796346835000 }] }; })(window.__fx['card-race']);"),
  # W11-C: a hard case for the new marks: he leads laps 9-12 (no car ahead there), incidents on a lap he leads and on lap 1, a pit
  @('race-ahead-ticks', "window.__setup = { fx: 'card-race', online: true, opts: {} }; (r => { r.session.result.start = 6; r.session.result.finish = 2; r.race.positions = [4,3,3,2,2,2,3,2,1,1,1,1,2,2,2]; r.race.gaps = [2.1,1.6,1.9,0.9,0.7,0.4,2.6,0.8,0,0,0,0,0.3,0.6,0.9]; r.race.ahead = [0.6,0.4,1.2,0.9,0.7,0.4,0.5,0.8,null,null,null,null,0.3,0.6,0.9]; r.race.incidents = [{ lap: 1, corner: 'T1' }, { lap: 10, corner: 'T10a' }, { lap: 10, corner: 'T12' }, { lap: 13, corner: 'T7' }]; })(window.__fx['card-race']);"),
  # W12-B: the fullest card (three rows, clean air, BEST · 5 OF 19 · +0.456, OPTIMAL · FASTEST, the AHEAD strip, ticks) and tonight's Lime Rock as v6 sends it
  @('full', "window.__setup = { fx: 'card-race', online: true, opts: {} }; window.__fx['card-race'].race.cleanAir.corner = { n: 7, label: 'T7', name: '', detected: false, p0: 0.4, pa: 0.42, p1: 0.44 };"),
  @('ahead-strip', "window.__setup = { fx: 'card-race', online: true, opts: {} }; (r => { r.session.result.start = 20; r.session.result.field = 20; r.session.result.finish = 11; r.race.positions = [12,11,10,10,10,12,11,11,11,11,11,11,11,11,11,11]; r.race.gaps = [5.578,5.463,5.730,5.698,5.845,7.924,8.383,8.588,7.968,8.241,9.634,10.909,11.158,11.792,11.921,12.653]; r.race.pits = []; r.race.pace = { mine: 59.420, field: 59.394, cars: 20 }; r.race.corners = [{ n: 3, label: 'Uphill', name: 'Uphill', lost: 0.412, hit: 10, of: 10, clip: null }, { n: 1, label: 'Big Bend', name: 'Big Bend', lost: 0.204, hit: 9, of: 10, clip: null }]; r.race.cleanAir = null; r.race.ahead = [0.879,0.094,2.654,2.118,2.283,0.673,0.944,0.857,0.527,1.043,2.002,3.069,3.536,4.875,4.486,5.176]; r.race.incidents = [{ lap: 1, corner: 'Uphill' }, { lap: 6, corner: 'Diving Turn' }, { lap: 14, corner: 'West Bend' }, { lap: 15, corner: 'Big Bend' }, { lap: 16, corner: 'Big Bend' }]; r.race.bestRank = { rank: 10, of: 20, fastest: 58.085 }; r.session.best = { lap: 9, time: 58.571 }; r.session.date = 1796346835000; r.optimal = { time: 57.694, from: [{ sector: 1, lap: 9, date: 1796346835000 }] }; })(window.__fx['card-race']);"),
  # W14-C: he won. Led from lap 10 (LED FROM L10, LEADER at the chart's end), and led every lap (LEADER)
  @('led-from', "window.__setup = { fx: 'card-race', online: true, opts: {} }; (r => { r.session.result.start = 20; r.session.result.field = 20; r.session.result.finish = 1; r.race.positions = [20,16,12,9,8,8,7,5,3,2,1,1,1,1,1]; r.race.gaps = [12.9,11,9.5,8,7,6.5,5,4,2.5,1,0,0,0,0,0]; r.race.ahead = [1.2,0.9,1.6,0.6,1.1,1.8,2.4,0.4,0.5,0.3,null,null,null,null,null]; r.race.bestRank = { rank: 20, of: 20, fastest: 93.521 }; })(window.__fx['card-race']);"),
  @('leader', "window.__setup = { fx: 'card-race', online: true, opts: {} }; (r => { r.session.result.start = 1; r.session.result.field = 20; r.session.result.finish = 1; r.race.positions = [1,1,1,1,1,1,1,1,1,1,1,1,1,1,1]; r.race.gaps = r.race.positions.map(() => 0); r.race.ahead = r.race.positions.map(() => null); r.race.bestRank = { rank: 1, of: 20, fastest: 93.977 }; })(window.__fx['card-race']);"),
  @('fastest-wide', "window.__setup = { fx: 'card-race', online: true, opts: {} }; (r => { r.race.bestRank = { rank: 20, of: 20, fastest: r.session.best.time - 12.456 }; })(window.__fx['card-race']);"),
  @('race-watch', "window.__setup = { fx: 'card-race', online: true, opts: {}, watch: '.cr-watch' };"),
  # W27-A: tonight's Road America GR86 race (won from P20) as review.cs v8 answers it
  @('race-roadamerica', "window.__setup = { fx: 'card-race-ra', online: true, opts: {} };"),
  # W46-C: the official race (OFFICIAL · GR86 CUP, SOF 1450, 4x / 17, iR EST +18)
  @('race-official', "window.__setup = { fx: 'card-race-official', online: true, opts: {} };"),
  @('nolap', "window.__setup = { fx: 'card-nolap', online: true, opts: {} };"),
  @('working', "window.__setup = { fx: 'card-working', online: true, opts: {} };"),
  @('offline', "window.__setup = { fx: 'card-practice-8', online: false, opts: {} };"),
  @('offline-stale', "window.__setup = { fx: 'card-practice-8', online: true, opts: {}, stale: true };"),
  @('no-clip', "window.__setup = { fx: 'card-practice-8', online: true, opts: {} }; window.__fx['card-practice-8'].cards[0].clip = null;"),
  @('race-no-clips', "window.__setup = { fx: 'card-race', online: true, opts: {} }; window.__fx['card-race'].race.corners.forEach(c => { c.clip = null; }); window.__fx['card-race'].race.cleanAir.clip = null;"))
Shots-Cdp @(foreach ($s in $shotsList) { , @((Join-Path $shots ('review-card-' + $s[0] + '.png')), (Page ('s-' + $s[0]) ($s[1] + ' window.__noProg = true;') '' 'appP' $fxP)) })
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
