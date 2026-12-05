# races-page-test.ps1 - offline: the RACES page on the top screen (W1-4; a page module of the shell since W3-1; card V2 of the 1000x polish
# wave: one card per race, critique-pages.md section 2). A copy of the shell (app\index.html?page=races) runs in headless Chrome with a
# pretend irdash (tests\tools\races-v2-fixture.ps1): fetch answers /api/library from a fixture and the /api/do commands the way
# library.cs does, every request is recorded, and window.data is a stand-in whose rig state the test flips.
#   1. the card: content order (date + state / result / best lap / track + car + highlights), sizes, the result line (Fmt.result),
#      short names (Fmt.trackShort), the share-state labels and their colours, practice, nine cards on one screen
#   2. the tabs   3. gold: none in the list, one on the open card, FREE only when the disk is low; every selector starts with .rc
#   4. select mode on demand: no tick boxes until SELECT; the row's keys; SHIFT range; ALL SHARED; SHARE; DELETE + UNDO; CANCEL / Esc
#   5. the open card: six keys in one row, SHARE the one gold, the RACE / HIGHLIGHTS pick, HIGHLIGHTS plays the clip, the moments,
#      COPY LINK only when shared, BACK / Esc   6. DISK FULL only when space is low; storage and YouTube settings are gone (RIG)
#   7. offline, driving, the sign-in banner   8. nothing on a timer (and no setInterval in the page)
# Pictures: tests\shots\rework\races-<state>.png and v2-races-<state>-after.png (the thumbnails are plain grey test pictures).
# Nothing reaches the real irdash.
#   powershell -ExecutionPolicy Bypass -File tests\races-page-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$www = Join-Path $root 'dash\www\app'
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { '  FAIL  Chrome not found'; exit 1 }
'RACES page test (W1-4, V2)'
$pass = 0; $fail = 0

$tmp = Join-Path $env:TEMP ('races-page-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force "$tmp\thumbs" | Out-Null
. (Join-Path $root 'tests\tools\races-v2-fixture.ps1')
New-RacesThumbs "$tmp\thumbs"
$stub = Get-RacesStub

# ---------------- the behaviour test ----------------
$run = @'
<pre id="out"></pre>
<script>
(async () => {
  const out = [], ok = (what, cond, why) => out.push((cond ? 'ok ' : 'FAIL ') + what + (cond || why == null ? '' : ' -> ' + why));
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const $ = id => document.getElementById(id);
  const card = id => document.querySelector('.rc .card[data-id="' + id + '"]');
  const cards = () => [...document.querySelectorAll('.rc .card')].map(c => c.dataset.id);
  const txt = el => el ? el.innerText.replace(/\s+/g, ' ').trim() : '(none)';
  // W27-B: the date word follows the calendar day of the race against today (not "now minus n hours"), so it holds at 00:30 and at 18:30
  const dayRe = id => { const d0 = x => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
    const diff = Math.round((d0(new Date()) - d0(new Date(window.__fx.races.find(r => r.id === id).startMs))) / 86400000);
    return diff === 0 ? /^TODAY \d\d:\d\d$/ : diff === 1 ? /^YESTERDAY \d\d:\d\d$/ : /^(MON|TUE|WED|THU|FRI|SAT|SUN) \d{1,2} [A-Z]{3} \d\d:\d\d$/; };
  const part = (id, s) => txt(card(id) && card(id).querySelector(s));
  const vis = el => !!el && !el.hidden && el.getClientRects().length > 0 && getComputedStyle(el).visibility !== 'hidden';
  const req = () => window.__req.slice();
  const cmds = () => window.__req.filter(u => u.indexOf('/api/do') === 0).map(u => decodeURIComponent(u));
  const click = (el, shift) => el.dispatchEvent(new MouseEvent('click', { bubbles: true, shiftKey: !!shift }));
  const esc = () => document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
  const toast = () => vis($('rcToast')) ? $('rcToast').textContent : '';
  const undoNote = () => vis($('undo')) ? $('undo').querySelector('span').textContent : '';
  const tabOn = () => [...document.querySelectorAll('.tab.on')].map(b => b.dataset.tab).join(',');
  const colour = v => { const p = document.createElement('i'); p.style.color = 'var(' + v + ')'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; };
  const fill = v => { const p = document.createElement('i'); p.style.backgroundColor = 'var(' + v + ')'; document.body.appendChild(p); const c = getComputedStyle(p).backgroundColor; p.remove(); return c; };
  const GOLD = fill('--gold');
  const golds = () => [...document.querySelectorAll('.rc *')].filter(e => vis(e) && getComputedStyle(e).backgroundColor === GOLD).map(e => e.textContent.trim());
  const px = el => getComputedStyle(el).fontSize;
  const DOT = String.fromCharCode(183);
  await sleep(600);
  // headless virtual time does not run CSS transitions: read colours at their end state
  const still = document.createElement('style'); still.textContent = '.rc * { transition: none !important; }'; document.head.appendChild(still);

  // 1. the card
  ok('1. RACES shows the eight races, newest first', cards().join(',') === 'r1,r2,r3,r4,r5,r6,r7,r8', cards().join(','));
  ok('1. each card is ONE button (the whole card opens the race), nothing pressable inside it', cards().every(id => card(id).tagName === 'BUTTON' && !card(id).querySelector('button, a, input')));
  ok('1. each card is 600 x 272', cards().every(id => card(id).offsetWidth === 600 && card(id).offsetHeight === 272), cards().map(id => card(id).offsetWidth + 'x' + card(id).offsetHeight).join(','));
  const order = id => [...card(id).children].filter(e => !/^(pic|scrim|tick)$/.test(e.className)).map(e => e.className.split(' ')[0]).join(',');
  ok('1. content order: date + state, result, best lap, track + car + highlights', cards().every(id => order(id) === 'c-top,res,lap,c-foot'), order('r1'));
  const tops = id => ['.c-top', '.res', '.lap', '.c-foot'].map(s => card(id).querySelector(s).getBoundingClientRect());
  ok('1. the four lines sit top to bottom inside the card, none overlapping', cards().every(id => { const t = tops(id), c = card(id).getBoundingClientRect(); return t.every((b, i) => b.top >= c.top && b.bottom <= c.bottom + 0.5 && (i === 0 || b.top >= t[i - 1].bottom - 0.5)); }));
  ok('1. P leads at 96 px (600), the rest of the result 36 px, tabular digits', px(card('r1').querySelector('.pos')) === '96px' && getComputedStyle(card('r1').querySelector('.pos')).fontWeight === '600' && px(card('r1').querySelector('.res')) === '36px' && getComputedStyle(card('r1').querySelector('.res')).fontVariantNumeric === 'tabular-nums');
  ok('1. P is the biggest text on the card', cards().every(id => [...card(id).querySelectorAll('*')].every(e => parseFloat(px(e)) <= 96)));
  // W9-B (findings-pass-7 item 5): r1 started P12 of 12, the back of the grid (an AI weekend's START skips qualifying): FROM P12, no ▲4
  ok('1. W9-B the result line r1 (started last of 12): P8 · FROM P12 3x iR EST +18, no triangle, FROM in the result\'s green', part('r1', '.res') === 'P8 · FROM P12 3x iR EST +18' && getComputedStyle(card('r1').querySelector('.res .from')).color === colour('--gain'), part('r1', '.res'));
  ok('1. lost places ▼2 (no iR when not official): P7 /20 ▼2 6x', part('r3', '.res') === 'P7 /20 ▼2 6x', part('r3', '.res'));
  ok('1. held the place: = in --ink-3; iR with the real minus: P4 /22 ▲5 2x iR EST −7 / P3 /18 = 0x iR EST +4', part('r2', '.res') === 'P4 /22 ▲5 2x iR EST −7' && part('r4', '.res') === 'P3 /18 = 0x iR EST +4' && getComputedStyle(card('r4').querySelector('.res .same')).color === colour('--ink-3'), part('r2', '.res') + ' / ' + part('r4', '.res'));
  // W46-C: the kind of race at the right of the lap line (the top line's date and share state fill the top); an official card's series
  // takes the car's place on the foot line and SOF sits at its right (the 600 px result line has no room)
  ok('1. W46-C the kind at the right of the lap line: r2 OFFICIAL, r3 AI RACE, r1 RACE (--ink, 24 px caps); every race card has one, a practice card none', part('r2', '.lap .kd') === 'OFFICIAL' && part('r3', '.lap .kd') === 'AI RACE' && part('r1', '.lap .kd') === 'RACE' && cards().every(id => !!card(id).querySelector('.lap .kd') === !!window.__fx.races.find(r => r.id === id).isRace) && getComputedStyle(card('r2').querySelector('.lap .kd')).color === colour('--ink') && px(card('r2').querySelector('.lap .kd')) === '24px' && Math.abs(card('r2').querySelector('.lap .kd').getBoundingClientRect().right - (card('r2').getBoundingClientRect().right - 24)) < 1.5, [part('r2', '.lap .kd'), part('r3', '.lap .kd'), part('r1', '.lap .kd')].join(' / '));
  ok('1. W46-C the official card\'s foot: Road America · GR86 CUP (the series for the car), SOF 1450 at the right (--ink-2, 24 px), on no other card; the result line keeps P4 /22 ▲5 2x iR EST −7', part('r2', '.c-foot .where') === 'Road America ' + DOT + ' GR86 CUP' && part('r2', '.c-foot .sof') === 'SOF 1450' && px(card('r2').querySelector('.c-foot .sof')) === '24px' && getComputedStyle(card('r2').querySelector('.c-foot .sof')).color === colour('--ink-2') && cards().filter(id => card(id).querySelector('.sof')).join() === 'r2' && part('r2', '.res') === 'P4 /22 ▲5 2x iR EST −7' && part('r3', '.c-foot .where') === 'Sebring ' + DOT + ' 718 Cayman GT4', part('r2', '.c-foot') + ' / ' + part('r2', '.res'));
  ok('1. W46-B/C every card\'s top, result, lap and foot lines fit inside the 600 px card (date, share; iR EST; the kind; SOF), the date never cut', cards().every(id => ['.c-top', '.res', '.lap', '.c-foot'].every(s => { const e = card(id).querySelector(s), c = card(id).getBoundingClientRect(); return e.scrollWidth <= e.clientWidth + 1 && [...e.children].every(k => k.getBoundingClientRect().right <= c.right + 0.5); }) && (w => w.scrollWidth <= w.clientWidth + 1)(card(id).querySelector('.c-top .when')) && (l => l.scrollWidth <= l.clientWidth + 1)(card(id).querySelector('.lap .lt'))), cards().map(id => ['.c-top', '.res', '.lap', '.c-foot', '.c-top .when', '.lap .lt'].map(s => card(id).querySelector(s).scrollWidth + '/' + card(id).querySelector(s).clientWidth).join(' ')).join(' | '));
  ok('1. ▲ green, ▼ red', getComputedStyle(card('r1').querySelector('.res .up')).color === colour('--gain') && getComputedStyle(card('r3').querySelector('.res .down')).color === colour('--loss'));
  ok('1. no result yet: P– and nothing made up', part('r6', '.res') === 'P–', part('r6', '.res'));
  ok('1. the best lap 36 px; a new PB: the word PB in --timing-green on no fill (a word, as on the race screen: S1/I15)', part('r1', '.lap .lt') === '1:37.385 PB' && px(card('r1').querySelector('.lap .best')) === '36px' &&
    getComputedStyle(card('r1').querySelector('.lap .pb')).color === colour('--timing-green') && /rgba\(0, 0, 0, 0\)|transparent/.test(getComputedStyle(card('r1').querySelector('.lap .pb')).backgroundColor), part('r1', '.lap .lt'));
  ok('1. not a PB: the PB beside it', part('r2', '.lap .lt') === '2:10.819 PB 2:09.991', part('r2', '.lap .lt'));
  ok('1. no counted lap: BEST – (a label and the no-value mark, no sentence)', part('r5', '.lap .lt') === 'BEST –' && !/clean lap/i.test(card('r5').textContent), part('r5', '.lap .lt'));
  ok('1. the date: TODAY 18:30 / YESTERDAY 18:30 / TUE 1 DEC 18:30 (Fmt.whenShort: caps, no comma, always the time), --ink-2 (P2 item 17), 24 px', dayRe('r1').test(part('r1', '.when')) && dayRe('r2').test(part('r2', '.when')) && dayRe('r3').test(part('r3', '.when')) && !/,/.test(part('r3', '.when')) &&
    getComputedStyle(card('r1').querySelector('.when')).color === colour('--ink-2') && px(card('r1').querySelector('.when')) === '24px', part('r1', '.when') + ' / ' + part('r2', '.when') + ' / ' + part('r3', '.when'));
  const want = { r1: 'ON YOUTUBE ' + DOT + ' PRIVATE', r2: 'SHARING 41 %', r3: 'WAITING', r4: 'SHARE FAILED ' + DOT + ' YOUTUBE', r5: '(none)', r6: '(none)', r7: 'ON YOUTUBE ' + DOT + ' PUBLIC', r8: 'WAITING ' + DOT + ' NO INTERNET' };
  for (const id in want) ok('1. ' + id + ' share state: ' + want[id], part(id, '.share') === want[id], part(id, '.share'));
  // S1/I15: the share state is the one status chip (the race screen's look: black capitals on a colour block)
  const sc = (id, bg, ink) => { const e = card(id).querySelector('.share'); return e.classList.contains('status-chip') && getComputedStyle(e).backgroundColor === fill(bg) && getComputedStyle(e).color === colour(ink); };
  ok('1. state chips: SHARING / WAITING ink on --raise, SHARE FAILED black on --chip-dc; 24 px caps top right', sc('r2', '--raise', '--ink') && sc('r3', '--raise', '--ink') && sc('r4', '--chip-dc', '--chip-ink') && px(card('r1').querySelector('.share')) === '24px' &&
    card('r1').querySelector('.share').getBoundingClientRect().right > card('r1').getBoundingClientRect().right - 40);
  // P3 (findings-pass-3 item 17): ON YOUTUBE is an --ink-2 word with a green dot, not the OUT chip's filled green block
  { const yt = card('r1').querySelector('.share'), dot = yt.querySelector('.ydot'), bg = getComputedStyle(yt).backgroundColor;
    ok('1. P3 ON YOUTUBE: an --ink-2 word with a green (--gain) dot, no fill, not a status chip (r1 and r7)', ['r1', 'r7'].every(id => { const e = card(id).querySelector('.share'); return !e.classList.contains('status-chip') && getComputedStyle(e).color === colour('--ink-2') && (getComputedStyle(e).backgroundColor === 'rgba(0, 0, 0, 0)'); }) &&
      !!dot && getComputedStyle(dot).backgroundColor === fill('--gain') && Math.round(dot.getBoundingClientRect().width) === 16, bg + ' ' + getComputedStyle(yt).color + ' ' + (dot && getComputedStyle(dot).backgroundColor)); }
  ok('1. not shared says nothing on the card (W32-B: a shared race says ON YOUTUBE · PRIVATE or PUBLIC, the feed word with its privacy)', !card('r5').querySelector('.share') && /PRIVATE$/.test(part('r1', '.share')) && /PUBLIC$/.test(part('r7', '.share')));
  ok('1. the foot: short track · short car, HIGHLIGHTS 2:28 at the right', part('r1', '.c-foot .where') === 'Virginia ' + DOT + ' MX-5 Cup' && part('r1', '.c-foot .hl') === 'HIGHLIGHTS 2:28' && part('r3', '.where') === 'Sebring ' + DOT + ' 718 Cayman GT4' && part('r7', '.where') === 'Road Atlanta ' + DOT + ' GR86', part('r1', '.c-foot') + ' / ' + part('r3', '.where'));
  ok('1. no clip: no HIGHLIGHTS on the card; never a separate highlights card', !card('r2').querySelector('.hl') && !document.querySelector('.rc .card.hl') && cards().length === new Set(cards()).size);
  ok('1. track names are never the whole long name, never cut with an ellipsis', cards().every(id => !/International|…/.test(card(id).textContent)));
  ok('1. no file size, no file name, no sentence on a card', cards().every(id => !/\d\s?(GB|MB)\b|\.mp4|\.ibt|Not shared|not shared/.test(card(id).textContent)));
  ok('1. a picture under one flat scrim (no gradient) when thumb is true; none when not', !!card('r1').querySelector('img.pic') && /r1\.jpg$/.test(card('r1').querySelector('img.pic').getAttribute('src')) &&
    getComputedStyle(card('r1').querySelector('.scrim')).backgroundImage === 'none' && !card('r6').querySelector('img') && card('r6').classList.contains('nothumb'));
  ok('1. Fmt.result and Fmt.trackShort (decision 12)', Fmt.resultText({ finish: 8, field: 13, start: 12, inc: 3, ir: 18 }) === 'P8 /13 ▲4 3x iR EST +18' && Fmt.resultText({ finish: 2, field: 9, start: 2, inc: 0, ir: 0 }) === 'P2 /9 = 0x iR EST 0' &&
    Fmt.resultText({ finish: 0, inc: null, ir: null }) === 'P–' && Fmt.trackShort('Virginia International Raceway') === 'Virginia' && Fmt.trackShort('Road America') === 'Road America' && Fmt.trackShort('Lime Rock Park') === 'Lime Rock' &&
    Fmt.trackShort('Circuit de Spa-Francorchamps') === 'Spa' && Fmt.trackShort('Watkins Glen International') === 'Watkins Glen' && Fmt.trackShort('Circuit') === 'Circuit');
  click(document.querySelector('.tab[data-tab="all"]')); await sleep(60);
  ok('1. practice: PRACTICE and 14 LAPS where P goes, the best lap, no result', part('p1', '.res') === 'PRACTICE 14 LAPS' && !card('p1').querySelector('.pos') && part('p1', '.lap .lt') === '1:37.712', part('p1', '.res'));
  const inView = cards().filter(id => { const b = card(id).getBoundingClientRect(); return b.top >= 88 && b.bottom <= 1080; });   // the page area is y 88 to 1080
  ok('1. nine cards on one screen (3 x 3), fully inside 1920 x 1080', inView.length === 9 && new Set(cards().map(id => Math.round(card(id).getBoundingClientRect().left))).size === 3, inView.length + ' in view, viewport ' + innerWidth + 'x' + innerHeight + ', last bottom ' + card(cards()[8]).getBoundingClientRect().bottom);
  ok('1. the grid starts 112 px under the page top (the row at 24, 64 high)', Math.round(card('r1').getBoundingClientRect().top - document.querySelector('.rc').getBoundingClientRect().top) === 112, card('r1').getBoundingClientRect().top);
  click(document.querySelector('.tab[data-tab="races"]')); await sleep(60);

  // 2. tabs
  ok('2. three tabs: RACES PRACTICE ALL (PRACTICE: qualifying too); RACES is on', [...document.querySelectorAll('.tab')].map(txt).join(' ') === 'RACES PRACTICE ALL' && tabOn() === 'races');
  click(document.querySelector('.tab[data-tab="pq"]')); await sleep(50);
  ok('2. PRACTICE shows the practice only', cards().join(',') === 'p1' && tabOn() === 'pq', cards().join(','));
  click(document.querySelector('.tab[data-tab="all"]')); await sleep(400);
  ok('2. ALL shows all nine, newest first', cards().length === 9 && cards()[0] === 'r1' && cards()[1] === 'p1' && tabOn() === 'all', cards().join(','));
  ok('2. P3 the tab on is an ink fill with black text (never gold, never the focus frame)', getComputedStyle(document.querySelector('.tab.on')).backgroundColor === fill('--ink') && getComputedStyle(document.querySelector('.tab.on')).color === colour('--bg'),
    getComputedStyle(document.querySelector('.tab.on')).backgroundColor + ' / ' + fill('--ink') + ' / ' + getComputedStyle(document.querySelector('.tab.on')).color + ' / ' + colour('--bg'));
  { const t = document.querySelector('.tab[data-tab="pq"]'); t.focus(); await sleep(30); const cs = getComputedStyle(t);
    ok('2. P3 focus is the frame: a focused tab that is not on keeps its plain look inside a 3 px ink ring (so focus and selected never look alike)',
      t.matches(':focus-visible') && cs.outlineStyle === 'solid' && cs.outlineWidth === '3px' && cs.outlineColor === colour('--ink') && cs.backgroundColor !== fill('--ink'), cs.outlineStyle + ' ' + cs.outlineWidth + ' ' + cs.outlineColor + ' ' + cs.backgroundColor + ' fv=' + t.matches(':focus-visible'));
    t.blur(); }
  click(document.querySelector('.tab[data-tab="races"]')); await sleep(50);

  // 3. gold
  ok('3. the list has no gold fill at all (gold is SHARE in the open card)', golds().length === 0, golds().join('|'));

  // 4. select mode on demand
  ok('4. no tick boxes and no select keys until SELECT; SELECT ends the row', !document.querySelector('.rc .tick') && !vis($('sel')) && vis($('selBtn')) && txt($('selBtn')) === 'SELECT' &&
    Math.abs($('selBtn').getBoundingClientRect().right - (document.querySelector('.rc').getBoundingClientRect().right - 36)) < 1,[vis($('sel')), vis($('selBtn')), txt($('selBtn')), $('selBtn').getBoundingClientRect().right, card('r3').getBoundingClientRect().right, !!document.querySelector('.rc .tick')].join(','));
  ok('4. SELECT is an outline key, 64 px', getComputedStyle($('selBtn')).backgroundColor !== GOLD && $('selBtn').offsetHeight >= 64);
  window.__req.length = 0;
  click($('selBtn')); await sleep(50);
  ok('4. SELECT: a tick box on every card; the tabs give way to 0 PICKED · SHARE 0 · DELETE 0 · CANCEL', cards().every(id => !!card(id).querySelector('.tick')) && !vis($('tabs')) && vis($('sel')) && !vis($('selBtn')) &&
    txt($('barCount')) === '0 PICKED' && txt($('barShare')) === 'SHARE 0' && $('barShare').disabled && $('barDelete').disabled && vis($('barCancel')), txt($('sel')));
  ok('4. ALL SHARED is there (two races are shared)', vis($('selShared')) && txt($('selShared')) === 'ALL SHARED');
  click(card('r1')); await sleep(50);
  ok('4. in select mode a card press ticks it (does not open it)', card('r1').classList.contains('on') && !vis($('open')) && txt($('barCount')) === '1 PICKED' && txt($('barDelete')) === 'DELETE 1' && txt($('barShare')) === 'SHARE 0', txt($('sel')));
  click(card('r4'), true); await sleep(50);
  ok('4. SHIFT-press ticks the range r1..r4; SHARE counts what can go (r4 failed: yes; r2 sharing, r3 waiting, r1 shared: no)', ['r1', 'r2', 'r3', 'r4'].every(id => card(id).classList.contains('on')) && !card('r5').classList.contains('on') && txt($('barShare')) === 'SHARE 1' && txt($('barDelete')) === 'DELETE 4', txt($('sel')));
  ok('4. a ticked card has the --ink outline and a filled tick', getComputedStyle(card('r1')).outlineColor === colour('--ink') && getComputedStyle(card('r1').querySelector('.tick')).backgroundColor === fill('--ink'));
  ok('4. still no gold in select mode', golds().length === 0, golds().join('|'));
  click(document.querySelector('.rc')); // nothing
  click($('selShared')); await sleep(50);
  ok('4. ALL SHARED ticks exactly r1 and r7', [...document.querySelectorAll('.rc .card.on')].map(c => c.dataset.id).join(',') === 'r1,r7');
  ok('4. NO LAPS chip is hidden when no recording lacks laps', !vis($('selNoLaps')));
  ok('4. nothing was sent while ticking', cmds().length === 0, cmds().join(' '));
  esc(); await sleep(50);
  ok('4. Esc leaves select mode: no ticks, the tabs are back', !document.querySelector('.rc .tick') && vis($('tabs')) && !vis($('sel')));
  click($('selBtn')); click(card('r5')); await sleep(50);
  click($('barCancel')); await sleep(50);
  ok('4. CANCEL leaves select mode', !document.querySelector('.rc .tick') && !document.querySelector('.rc .card.on') && vis($('tabs')));
  click($('selBtn')); click(card('r5')); await sleep(30);
  click(document.querySelector('.tab[data-tab="races"]')); await sleep(30);
  // (the tabs are hidden in select mode; a tab switch from code clears the ticks)
  Races.setTab('all'); await sleep(50);
  ok('4. a tab switch clears the ticks', !document.querySelector('.rc .card.on') && txt($('barCount')) === '0 PICKED');
  Races.setTab('races'); click($('barCancel')); await sleep(50);

  // W12-A: NO LAPS chip: z1 957 MB, z2 kept, z3 2400 MB, all with 0 laps
  window.__addNoLaps(); await Races.load(); Races.setTab('all'); await sleep(50);   // zero-lap races sit under ALL (abandoned), so the chip ticks only what is on screen
  click($('selBtn')); await sleep(50);
  ok('4. NO LAPS 2 ' + DOT + ' 3.3 GB: the chip counts the two unkept zero-lap cards (the kept one is left out)', vis($('selNoLaps')) && txt($('selNoLaps')) === 'NO LAPS 2 ' + DOT + ' 3.3 GB', txt($('selNoLaps')));
  ok('4. NO LAPS is an outline key like ALL SHARED', getComputedStyle($('selNoLaps')).backgroundColor !== GOLD && getComputedStyle($('selNoLaps')).textTransform === 'uppercase');
  window.__req.length = 0;
  click($('selNoLaps')); await sleep(50);
  ok('4. NO LAPS ticks z1 and z3 only; DELETE 2 is enabled; nothing sent', [...document.querySelectorAll('.rc .card.on')].map(c => c.dataset.id).sort().join(',') === 'z1,z3' && !card('z2').classList.contains('on') && !$('barDelete').disabled && txt($('barDelete')) === 'DELETE 2' && cmds().length === 0, txt($('sel')));
  click($('selNoLaps')); await sleep(50);
  ok('4. NO LAPS pressed twice unticks them', !document.querySelector('.rc .card.on') && $('barDelete').disabled);
  click(card('r1')); click($('selNoLaps')); click($('selNoLaps')); await sleep(50);
  ok('4. the second press leaves other ticks alone', [...document.querySelectorAll('.rc .card.on')].map(c => c.dataset.id).join(',') === 'r1');
  click($('barCancel')); await sleep(50);
  window.__fx.races = window.__fx.races.filter(r => !/^z/.test(r.id)); await Races.load(); Races.setTab('races'); await sleep(50);

  // share, not signed in: nothing is cut, the banner asks for the sign-in
  window.__fx.youtube.signedIn = false; await Races.load();
  click($('selBtn')); click(card('r5')); click(card('r6')); await sleep(50);
  ok('4. not signed in and a race ticked: the sign-in line (YOUTUBE · NOT SIGNED IN · SIGN IN)', vis($('rcBanner')) && txt($('rcBanner')) === 'YOUTUBE NOT SIGNED IN SIGN IN', txt($('rcBanner')));
  window.__req.length = 0;
  click($('barShare')); click($('barShare')); await sleep(600);
  ok('4. two quick presses on SHARE send one raceshare a=r5|r6', cmds().join(' ') === '/api/do?c=raceshare&a=r5|r6', cmds().join(' '));
  ok('4. refused (sign in first): the cards stay not shared, select mode stays', /Sign in to YouTube first/.test(toast()) && !card('r5').querySelector('.share') && vis($('sel')), toast());
  window.__req.length = 0; click($('rcBanner').querySelector('.btn')); await sleep(150);
  ok('4. SIGN IN sends ytsignin', cmds().join(' ') === '/api/do?c=ytsignin', cmds().join(' '));
  click($('barCancel')); await sleep(50);
  window.__fx.youtube.signedIn = true; await Races.load();
  click($('selBtn')); click(card('r5')); click(card('r6')); await sleep(50);
  ok('4. signed in: no sign-in line', !vis($('rcBanner')));
  window.__req.length = 0;
  click($('barShare')); await sleep(500);
  ok('4. signed in: SHARE sends raceshare a=r5|r6 once; both say PREPARING; select mode ends', cmds().join(' ') === '/api/do?c=raceshare&a=r5|r6' && part('r5', '.share') === 'PREPARING' && part('r6', '.share') === 'PREPARING' && !vis($('sel')), cmds().join(' '));
  await Races.load();

  click($('selBtn')); click(card('r6')); click(card('r7')); await sleep(50);
  window.__req.length = 0;
  click($('barDelete')); await sleep(10);
  ok('4. DELETE: the cards leave at once, select mode ends', !card('r6') && !card('r7') && !vis($('sel')));
  await sleep(200);
  ok('4. DELETE sends racetrash a=r6|r7, once', cmds().join(' ') === '/api/do?c=racetrash&a=r6|r7', cmds().join(' '));
  ok('4. the note says "Deleted 2 races" with UNDO; no "are you sure"', undoNote() === 'Deleted 2 races' && !!$('undo').querySelector('[data-act="undo"]'), undoNote());
  window.__req.length = 0;
  click($('undo').querySelector('[data-act="undo"]')); await sleep(300);
  ok('4. UNDO sends raceundo a=b1 and the cards come back', cmds()[0] === '/api/do?c=raceundo&a=b1' && !!card('r6') && !!card('r7'), cmds().join(' ') + ' / ' + cards().join(','));
  window.__inUse = ['r7'];
  click($('selBtn')); click(card('r6')); click(card('r7')); click($('barDelete')); await sleep(400);
  ok('4. one in use: it is back on the page, the other is gone; the note says so', !!card('r7') && !card('r6') && undoNote() === 'Deleted 1 race. 1 not deleted: it is in use. Try again in a minute', undoNote());
  window.__inUse = [];
  click($('undo').querySelector('[data-act="undo"]')); await sleep(300);
  click($('selBtn')); click(card('r8')); click($('barDelete')); await sleep(300);
  window.__fx.races = window.__fx.races.concat(window.__trash.b1).sort((x, y) => y.startMs - x.startMs);
  (window.__ls['list:races'] || []).forEach(f => f()); await sleep(200);
  ok('4. an UNDO from the deck shows on the next list', !!card('r8'));
  const t0 = undoNote(); await sleep(8300);
  ok('4. the UNDO note stays 8 s, then goes', /Deleted 1 race/.test(t0) && undoNote() === '', t0 + ' / ' + undoNote());

  // 5. the open card
  window.__req.length = 0;
  click(card('r1')); await sleep(80);
  const o = $('open');
  ok('5. pressing a card opens it (no OPEN key anywhere)', vis(o) && txt(o.querySelector('.o-track')) === 'Virginia International Raceway' && !document.querySelector('[data-act="open"]'));
  const keys = () => [...o.querySelectorAll('.o-keys > *')].map(k => k.classList.contains('slot') ? '(slot)' : txt(k));
  ok('5. six keys in one row: WATCH HIGHLIGHTS SHARE TALK OVER IT REVIEW DELETE', keys().join('|') === 'WATCH|HIGHLIGHTS|SHARE|TALK OVER IT|REVIEW|DELETE', keys().join('|'));
  const kb = [...o.querySelectorAll('.o-keys .btn')], kt = kb.map(b => b.getBoundingClientRect().top);
  ok('5. the keys are 72 px and on one row', kb.length === 6 && kb.every(b => b.offsetHeight === 72) && kt.every(t => Math.abs(t - kt[0]) < 1), kb.map(b => b.offsetHeight).join(','));
  ok('5. SHARE is the one gold on the open card', golds().join('|') === 'Share', golds().join('|'));
  ok('5. BACK (one word), the full track name, the same result line, BEST 1:37.385 PB LAP 3', txt(o.querySelector('[data-act="close"]')) === 'BACK' && txt(o.querySelector('.res')) === 'P8 · FROM P12 3x iR EST +18' && txt(o.querySelector('.o-best')) === 'BEST 1:37.385 PB LAP 3' &&
    px(o.querySelector('.res .pos')) === '96px', txt(o.querySelector('.o-best')));
  const srows = () => [...o.querySelectorAll('.srow')].map(txt).join(' | ');
  ok('5. the state rows: RACE ON YOUTUBE · PRIVATE | HIGHLIGHTS NOT SHARED', srows() === 'RACE ON YOUTUBE ' + DOT + ' PRIVATE | HIGHLIGHTS NOT SHARED', srows());
  ok('5. shared: the link and COPY LINK', !!o.querySelector('[data-act="copy"]') && $('linkField').value === 'https://youtu.be/abc123');
  const chips = [...o.querySelectorAll('.mark')].map(c => c.textContent);      // S1: the moments are .mark (a chip is a status)
  ok('5. the moments: every marker with its time, one dot each', chips.length === 5 && chips[0] === '0:00 START' && o.querySelectorAll('.rail .dot').length === 5, chips.join('|'));
  ok('W27-B the moments are caps: the labels arrive in caps (W29-A: no CSS transform, a lower-case x after a digit stays), every label caps with the middle dot, no em dash, no sentence', getComputedStyle(o.querySelector('.marks')).textTransform === 'none' && chips.every(c => c.replace(/([0-9])x/g, '$1X') === c.toUpperCase() && c.indexOf(String.fromCharCode(0x2014)) < 0) && chips.join('|') === '0:00 START|6:53 INCIDENT +2x|10:55 PIT ' + DOT + ' L6|13:00 BEST LAP 1:37.385 ' + DOT + ' L3|20:48 FINISH', chips.join('|'));
  click(o.querySelector('[data-act="watch"]')); await sleep(120);
  click(o.querySelector('[data-act="watchhl"]')); await sleep(120);
  ok('5. WATCH sends racewatch a=r1, HIGHLIGHTS racewatch a=r1:h (the clip)', cmds().join(' ') === '/api/do?c=racewatch&a=r1 /api/do?c=racewatch&a=r1:h', cmds().join(' '));
  window.__req.length = 0; click(o.querySelector('[data-act="share"]')); await sleep(60);
  ok('5. SHARE with highlights: the pick (race already on YouTube: a label) HIGHLIGHTS 2:28 · CANCEL; nothing sent yet', keys().join('|') === 'RACE ' + DOT + ' ON YOUTUBE ' + DOT + ' PRIVATE|HIGHLIGHTS 2:28|CANCEL' && cmds().length === 0, keys().join('|'));
  esc(); await sleep(50);
  ok('5. Esc closes the pick first (the card stays)', vis(o) && keys()[0] === 'WATCH');
  click(o.querySelector('[data-act="share"]')); await sleep(50);
  click(o.querySelector('[data-act="sharehl"]')); await sleep(500);
  ok('5. HIGHLIGHTS in the pick sends raceshare a=r1:h; the row says PREPARING; the keys are back', cmds().join(' ') === '/api/do?c=raceshare&a=r1:h' && /HIGHLIGHTS PREPARING/.test(srows()) && keys()[0] === 'WATCH', cmds().join(' ') + ' / ' + srows());
  ok('5. nothing left to share: a label in SHARE\'s place (never a dead key)', !o.querySelector('[data-act="share"]') && keys()[2] === 'ON YOUTUBE ' + DOT + ' PRIVATE', keys().join('|'));
  esc(); await sleep(50);
  ok('5. Esc returns to the grid', !vis(o) && cards().length > 0);
  await Races.load();
  click(card('r5')); await sleep(60);
  window.__req.length = 0; click(o.querySelector('[data-act="share"]')); await sleep(50);
  ok('5. neither shared: the pick has RACE 21:08 and HIGHLIGHTS 2:41', keys().join('|') === 'RACE 21:08|HIGHLIGHTS 2:41|CANCEL', keys().join('|'));
  click(o.querySelector('[data-act="sharerace"]')); await sleep(500);
  ok('5. RACE sends raceshare a=r5 (the race only)', cmds().join(' ') === '/api/do?c=raceshare&a=r5', cmds().join(' '));
  click(o.querySelector('[data-act="close"]')); await sleep(50);
  ok('5. BACK closes it', !vis(o));
  await Races.load();
  click(card('r4')); await sleep(60);
  ok('5. no highlights: an empty slot where HIGHLIGHTS goes (the keys never move); SHARE FAILED with its first reason word', keys().join('|') === 'WATCH|(slot)|SHARE|TALK OVER IT|REVIEW|DELETE' &&
    srows() === 'RACE SHARE FAILED ' + DOT + ' YOUTUBE', keys().join('|') + ' / ' + srows());
  window.__req.length = 0; click(o.querySelector('[data-act="share"]')); await sleep(500);
  ok('5. no highlights: SHARE shares the race at once', cmds().join(' ') === '/api/do?c=raceshare&a=r4', cmds().join(' '));
  click(o.querySelector('[data-act="close"]')); await sleep(50); await Races.load();
  click(card('r2')); await sleep(60);
  ok('5. sharing: SHARING 41 % where SHARE was; no COPY LINK yet', keys()[2] === 'SHARING 41 %' && !o.querySelector('[data-act="copy"]'), keys().join('|'));
  click(o.querySelector('[data-act="close"]')); await sleep(50);
  click(card('r8')); await sleep(60);
  ok('5. no internet: RACE WAITING · NO INTERNET (the reason is in the word)', srows() === 'RACE WAITING ' + DOT + ' NO INTERNET', srows());
  // W32-B: every word irdash sends is shown as it comes: the open card's row says it whole, the card's chip says it too (not for a race nothing was pressed on)
  { const r = Races.find('r8'), M = ' ' + DOT + ' '; let bad = [];
    [['none', 'SIGN IN'], ['none', 'NOT SHARED'], ['queued', 'PREPARING'], ['sharing', 'SHARING 42 %'], ['offline', 'WAITING' + M + 'NO INTERNET'], ['queued', 'WAITING' + M + '9 AM'],
     ['shared', 'ON YOUTUBE' + M + 'PUBLIC'], ['shared', 'ON YOUTUBE' + M + 'PRIVATE'], ['failed', 'SHARE FAILED' + M + 'QUOTA'], ['signin', 'SIGN IN']].forEach(([k, w]) => {
      r.state = { kind: k, pct: 42 }; r.shareWord = w; Races.draw();
      const chip = part('r8', '.share');
      if (srows() !== 'RACE ' + w || chip !== (k === 'none' ? '(none)' : w)) bad.push(k + ' ' + w + ' -> ' + srows() + ' / ' + chip);
    });
    ok('5. W32-B each shareWord from the feed shows whole on the open card and the card (' + bad.length + ' wrong)', bad.length === 0, bad.join(' ; '));
    r.hlWord = 'HIGHLIGHTS' + M + 'MAKING'; Races.draw();
    ok('5. W32-B hlWord HIGHLIGHTS · MAKING shows in the card\'s foot for a race with no reel; an empty hlWord shows nothing', part('r8', '.c-foot .hl') === 'HIGHLIGHTS' + M + 'MAKING' && (r.hlWord = '', Races.draw(), part('r8', '.c-foot .hl') === '(none)'), part('r8', '.c-foot .hl'));
    r.state = { kind: 'offline' }; r.shareWord = 'WAITING' + M + 'NO INTERNET'; Races.draw(); }
  window.__req.length = 0; click(o.querySelector('[data-act="delete"]')); await sleep(300);
  ok('5. DELETE on the open card trashes that race and closes the card', cmds().join(' ') === '/api/do?c=racetrash&a=r8' && !vis(o) && !card('r8'), cmds().join(' '));
  click($('undo').querySelector('[data-act="undo"]')); await sleep(300); Races.hideUndo();
  Races.setTab('all'); await sleep(50); click(card('p1')); await sleep(60);
  ok('5. practice: PRACTICE 14 LAPS, no HIGHLIGHTS key (slot)', txt(o.querySelector('.res')) === 'PRACTICE 14 LAPS' && keys()[1] === '(slot)', txt(o.querySelector('.res')) + ' / ' + keys().join('|'));
  esc(); Races.setTab('races'); await sleep(50);

  // 6. the disk
  const gone = ['storeLine', 'emptyNow', 'privBtn', 'titlesBtn', 'titles', 'freeRow'].filter(id => $(id));
  ok('6. storage and YouTube settings are not on RACES (they are on RIG): no storage line, EMPTY NOW, MAKE PUBLIC, YOUTUBE TITLES', gone.length === 0 && !/GB used|Uploads are|Empty now|YouTube titles/i.test(document.querySelector('.rc').textContent), gone.join(','));
  ok('6. space is fine: no disk line', !vis($('disk')));
  window.__fx.storage = { usedGb: 812, freeGb: 6, trashGb: 0, moreRaces: 5, lowSpace: true, freeUp: { count: 6, gb: 7.2 } }; await Races.load();
  ok('6. space is low: DISK FULL (--loss) · 6 GB FREE · gold FREE UP 7 GB, in the row (the grid does not move)', vis($('disk')) && txt($('disk')) === 'DISK FULL 6 GB FREE FREE UP 7 GB' && getComputedStyle($('disk').querySelector('.full')).color === colour('--loss') &&
    Math.round(card('r1').getBoundingClientRect().top - document.querySelector('.rc').getBoundingClientRect().top) === 112, txt($('disk')));
  ok('6. FREE is the one gold on the list', golds().join('|') === 'Free up 7 GB', golds().join('|'));
  window.__req.length = 0; click($('disk').querySelector('.btn')); await sleep(150);
  ok('6. FREE sends racefree', cmds().join(' ') === '/api/do?c=racefree', cmds().join(' '));
  window.__fx.storage.freeUp = { count: 0, gb: 0 }; await Races.load();
  ok('6. nothing shared to free: DISK FULL · 6 GB FREE · NONE TO FREE, no key', !$('disk').querySelector('.btn') && txt($('disk')) === 'DISK FULL 6 GB FREE NONE TO FREE', txt($('disk')));
  window.__fx.storage = { usedGb: 412, freeGb: 280, trashGb: 14, moreRaces: 38, lowSpace: false }; await Races.load();
  ok('6. space again: the disk line goes', !vis($('disk')));
  // W32-C: a race the recorder kept as segments for lack of disk (storage.segments) is one amber chip in the disk row
  window.__fx.storage = { usedGb: 900, freeGb: 42, trashGb: 0, moreRaces: 30, lowSpace: true, segments: 1, freeUp: { count: 0, gb: 0 } }; await Races.load();
  ok('6. W32-C: kept as segments: DISK FULL 42 GB FREE NONE TO FREE and the amber chip SEGMENTS · DISK', txt($('disk')) === 'DISK FULL 42 GB FREE NONE TO FREE SEGMENTS · DISK' && !!$('disk').querySelector('.seg.c-wait'), txt($('disk')));
  window.__fx.storage = { usedGb: 412, freeGb: 280, trashGb: 14, moreRaces: 38, lowSpace: false, segments: 1 }; await Races.load();
  ok('6. W32-C: space back, the race not joined yet: the chip alone', vis($('disk')) && txt($('disk')) === 'SEGMENTS · DISK', txt($('disk')));
  window.__fx.storage = { usedGb: 412, freeGb: 280, trashGb: 14, moreRaces: 38, lowSpace: false, segments: 0 }; await Races.load();
  ok('6. W32-C: joined: the disk line goes', !vis($('disk')));

  // 7. offline, driving, sign-in
  const n7 = cards().length;
  window.__rig.online = false; window.__emit('online'); await sleep(50);
  ok('7. offline: one banner, the shell banner (S1: RESTARTING first, then PADDOCK OFFLINE - PRESS HOME); the cards stay', vis($('banner')) && /^(RESTARTING|PADDOCK OFFLINE . PRESS HOME)$/.test($('banner').textContent) && !vis($('rcBanner')) && cards().length === n7, $('banner').textContent);
  window.__rig.online = true; window.__emit('online'); await sleep(50);
  ok('7. back online: the banner goes', !vis($('banner')));
  window.__rig.driving = true; window.__emit('state'); await sleep(50);
  const shown = [...document.querySelector('.rc').querySelectorAll('button')].filter(vis);
  ok('7. driving: "After the drive" (a label, S1), not one key, no message', vis($('driving')) && shown.length === 0 && !vis($('rcToast')) && !vis($('undo')), shown.map(b => b.textContent).join('|'));
  Races.toast('test'); await sleep(20);
  ok('7. driving: a message that arrives now is not shown', !vis($('rcToast')));
  window.__rig.driving = false; window.__emit('state'); await sleep(50);
  ok('7. after the drive the grid is back', vis($('grid')) && cards().length === n7);
  window.__fx.youtube.signedIn = false; await Races.load();
  ok('7. not signed in, nothing open or ticked: no sign-in line', !vis($('rcBanner')));
  click(card('r5')); await sleep(60);
  ok('7. not signed in and a race open: the sign-in line over the open card', vis($('rcBanner')) && getComputedStyle($('rcBanner')).zIndex > getComputedStyle(o).zIndex);
  esc(); await sleep(50);

  // 8. nothing on a timer
  await sleep(8500); window.__req.length = 0; await sleep(5000);
  ok('8. the open page sends nothing for 5 s', req().length === 0, req().join(' '));
  (window.__ls['list:races'] || []).forEach(f => f()); await sleep(100);
  ok('8. it loads the list again when irdash says it changed (data.onList)', req().join(' ') === '/api/library', req().join(' '));
  out.push('DONE');
  $('out').textContent = out.join('\n');
})();
</script>
'@

$src = [IO.File]::ReadAllText((Join-Path $www 'index.html'))
$base = '<base href="file:///' + ($www -replace '\\', '/') + '/">'
$utf8 = New-Object Text.UTF8Encoding($false)
$thumbs = 'file:///' + ("$tmp\thumbs\" -replace '\\', '/')
$common = @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$tmp\prof", '--allow-file-access-from-files', '--window-size=1920,1080', '--hide-scrollbars')
function Page([string]$name, [string]$head, [string]$body) {
  $h = $src.Replace('<head>', '<head>' + $base + $stub + $(if ($head) { '<script>' + $head + '</script>' } else { '' }))
  if ($body) { $h = $h.Replace('</body>', $body + '</body>') }
  [IO.File]::WriteAllText("$tmp\$name.html", $h, $utf8)
  return 'file:///' + ("$tmp\$name.html" -replace '\\', '/') + '?page=races&intro=0&thumbs=' + [uri]::EscapeDataString($thumbs)
}

Assert-RigFree -Where '1-8. page'
$url = Page 't' '' $run
$p = Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=120000', '--dump-dom', $url)) -NoNewWindow -PassThru -RedirectStandardOutput "$tmp\out.txt" -RedirectStandardError "$tmp\err.txt" -Wait
$dom = Get-Content "$tmp\out.txt" -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
$m = [regex]::Match([string]$dom, '(?s)<pre id="out">(.*?)</pre>')
$text = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
$lines = @($text -split "`n" | Where-Object { $_ -match '^(ok|FAIL) ' })
$lines | ForEach-Object { '  ' + $_ }
$pass += @($lines | Where-Object { $_ -match '^ok' }).Count; $fail += @($lines | Where-Object { $_ -match '^FAIL' }).Count
if ($text -notmatch 'DONE') { '  FAIL  the page test did not finish'; $fail++ }

# ---------------- P2 (findings-live-2 items 1, 7, 16, 17, 18): the cards with real data ----------------
Assert-RigFree -Where 'P2'
$p2Head = @'
(function () { const now = Date.now(), base = window.__fx.races[0];
  const mk = (id, ms, o) => Object.assign(JSON.parse(JSON.stringify(base)), { id: id, startMs: ms, state: { kind: 'none' }, shareWord: 'NOT SHARED', hlWord: '', hl: null, pbNew: false, pb: 0, ir: null }, o);
  window.__fx.races = window.__fx.races.concat([
    mk('nr', now - 11 * 86400000, { laps: 0, counted: 0, best: 0, start: 0, finish: 0, field: 0, inc: null, sec: 256 }),
    mk('ab', now - 360000, { laps: 1, counted: 0, best: 0, start: 12, finish: 12, field: 12, inc: 0, sec: 95, hl: { sec: 10, state: { kind: 'none' } } }),
    mk('nc', now - 2 * 86400000 - 3600000, { laps: 11, counted: 0, best: 0, fastest: 98.112, cleanLaps: 3, totalLaps: 11, start: 8, finish: 6, field: 12, inc: 4, hl: { sec: 131, state: { kind: 'none' } }, hlWord: 'HIGHLIGHTS 2:11' }),
    mk('nm', now - 10 * 86400000, { laps: 11, counted: 0, best: 0, fastest: 99.001, start: 8, finish: 6, field: 12, inc: 4 }),
    mk('lr', now - 9 * 86400000, { track: 'Lime Rock Park', best: 58.571, start: 9, finish: 4, field: 16, inc: 0 })]);
})();
'@
$runP2 = @'
<pre id="out"></pre>
<script>
(async () => {
  const out = [], ok = (what, cond, why) => out.push((cond ? 'ok ' : 'FAIL ') + what + (cond || why == null ? '' : ' -> ' + why));
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const card = id => document.querySelector('.rc .card[data-id="' + id + '"]');
  const cards = () => [...document.querySelectorAll('.rc .card')].map(c => c.dataset.id);
  const txt = el => el ? el.innerText.replace(/\s+/g, ' ').trim() : '(none)';
  const colour = v => { const p = document.createElement('i'); p.style.color = 'var(' + v + ')'; document.body.appendChild(p); const c = getComputedStyle(p).color; p.remove(); return c; };
  await sleep(600);
  const still = document.createElement('style'); still.textContent = '.rc * { transition: none !important; }'; document.head.appendChild(still);
  ok('P2 (item 1) the RACES tab leaves the abandoned restart out', cards().indexOf('ab') < 0 && cards().indexOf('nc') >= 0, cards().join(','));
  document.querySelector('.tab[data-tab="all"]').click(); await sleep(200);
  const ab = card('ab');
  ok('P2 (item 1) ALL keeps it, newest first', !!ab && cards()[0] === 'ab', cards().join(','));
  ok('P2 (item 1) its P row is DNF (96 px, 600, --ink-3) + LAP 1 (36 px --ink-3): no /12, no =, no incidents', !!ab && txt(ab.querySelector('.res')) === 'DNF LAP 1' && getComputedStyle(ab.querySelector('.res .pos')).fontSize === '96px' && getComputedStyle(ab.querySelector('.res .pos')).fontWeight === '600' && getComputedStyle(ab.querySelector('.res .pos')).color === colour('--ink-3') && getComputedStyle(ab.querySelector('.res .lapn')).fontSize === '36px' && getComputedStyle(ab.querySelector('.res .lapn')).color === colour('--ink-3') && !ab.querySelector('.res .of, .res .same, .res .inc'), ab ? txt(ab.querySelector('.res')) : '');
  const nr = card('nr');
  ok('W27-B (pass-23 item 7) a race with no start, no finish and no lap shows NO RESULT, never DNF LAP 1; the real abandoned restart above keeps DNF', !!nr && txt(nr.querySelector('.res')) === 'NO RESULT' && !/DNF|LAP/.test(txt(nr.querySelector('.res'))) && !Fmt.noResult(window.__fx.races.find(r => r.id === 'ab')) && Fmt.noResult(window.__fx.races.find(r => r.id === 'nr')), nr ? txt(nr.querySelector('.res')) : 'no card');
  ok('P2 (item 18) a 10 s highlight reel is not offered (no HIGHLIGHTS 0:10)', !!ab && !ab.querySelector('.hl') && !/HIGHLIGHTS/i.test(txt(ab)), ab ? txt(ab) : '');
  const nc = card('nc');
  ok('P2 (item 7) no clean lap but a timed one: the fastest lap in --timing-invalid + NOT CLEAN 24 px --ink-3 (W19-C: CLEAN 3/11 in place of NOT CLEAN when the counts exist)', !!nc && txt(nc.querySelector('.lap .lt')) === '1:38.112 CLEAN 3/11' && getComputedStyle(nc.querySelector('.best.nc')).color === colour('--timing-invalid') && getComputedStyle(nc.querySelector('.nclbl')).fontSize === '24px' && getComputedStyle(nc.querySelector('.nclbl')).color === colour('--ink-3'), nc ? txt(nc.querySelector('.lap .lt')) : '');
  ok('P2 (item 7) BEST – only when nothing has a time (r5: no best, no fastest)', txt(card('r5').querySelector('.lap .lt')) === 'BEST ' + Fmt.none, txt(card('r5').querySelector('.lap .lt')));
  ok('P2 (item 14) a lap under a minute is 58.571, never 0:58.571', /^58\.571/.test(txt(card('lr').querySelector('.lap .lt'))), txt(card('lr').querySelector('.lap .lt')));
  const w = cards().map(id => txt(card(id).querySelector('.c-top .when')).replace(/ · KEPT$/, ''));
  ok('P2 (item 16) every card\'s date is Fmt.whenShort: TODAY / YESTERDAY / SAT 5 DEC with its time', w.every(x => /^(TODAY|YESTERDAY|[A-Z]{3} \d{1,2} [A-Z]{3}) \d\d:\d\d$/.test(x)) && w[0] === Fmt.whenShort(window.__fx.races.find(r => r.id === 'ab').startMs), w.join(' | '));
  const c1 = card('r1'), sc = c1.querySelector('.scrim'), ft = c1.querySelector('.c-foot');
  ok('P2 (item 17) the scrim is --bg at 78 %', /78%/.test(getComputedStyle(sc).backgroundImage + getComputedStyle(sc).backgroundColor) || (() => { const p = document.createElement('i'); p.style.background = 'color-mix(in srgb, var(--bg) 78%, transparent)'; document.body.appendChild(p); const c = getComputedStyle(p).backgroundColor; p.remove(); return c === getComputedStyle(sc).backgroundColor; })(), getComputedStyle(sc).backgroundColor);
  ok('P2 (item 17) the date is --ink-2', getComputedStyle(c1.querySelector('.c-top .when')).color === colour('--ink-2'));
  const fb = ft.getBoundingClientRect(), cb = c1.getBoundingClientRect();
  ok('P2 (item 17) the foot sits on a flat 56 px band of --panel at 90 % across the whole card, at its bottom', Math.round(fb.height) === 56 && Math.round(fb.left) === Math.round(cb.left) && Math.round(fb.right) === Math.round(cb.right) && Math.round(fb.bottom) === Math.round(cb.bottom) && getComputedStyle(ft).backgroundImage === 'none' && getComputedStyle(ft).backgroundColor !== 'rgba(0, 0, 0, 0)', Math.round(fb.height) + ' ' + getComputedStyle(ft).backgroundColor);
  card('ab').click(); await sleep(200);
  ok('P2 (item 1) the open card of an abandoned restart says DNF LAP 1 too', /DNF LAP 1/.test(txt(document.querySelector('#open .res'))), txt(document.querySelector('#open .res')));
  // W11-E: FIELD +0.026 where the PB chip sits, only when there is no PB chip
  document.querySelector('.tab[data-tab="races"]').click(); await sleep(200);
  const f1 = card('r1'), f5 = card('r7'), f3 = card('r3');
  ok('W11-E a card with a PB keeps its PB chip and draws no FIELD', !!f1 && !!f1.querySelector('.lap .pb') && !f1.querySelector('.fieldref') && !/FIELD/.test(txt(f1.querySelector('.lap .lt'))), txt(f1.querySelector('.lap .lt')));
  ok('W11-E a card with pace only says FIELD +0.026 (mine minus field, three decimals, plus = slower)', !!f5 && !!f5 && /^.+ FIELD \+0\.026$/.test(txt(f5.querySelector('.lap .lt'))), f5 ? txt(f5.querySelector('.lap .lt')) : '');
  ok('W11-E a card with neither says nothing more than its best lap', !!f3 && !f3.querySelector('.pbref, .pb') && !/FIELD/.test(txt(f3.querySelector('.lap .lt'))), txt(f3.querySelector('.lap .lt')));
  const fr = f5 && f5.querySelector('.fieldref'), pbRef = card('r2').querySelector('.pbref'), cs = fr && getComputedStyle(fr), cp = getComputedStyle(pbRef);
  ok('W11-E the FIELD label is the PB reference\'s size, weight and dim tone (not gold, not green)', !!fr && cs.fontSize === cp.fontSize && cs.fontWeight === cp.fontWeight && cs.color === colour('--ink-3') && cs.color !== colour('--gold'), fr ? cs.fontSize + ' ' + cs.color : '');
  ok('W11-E no pace key, no label (r4 has a PB reference, r5 no lap)', !/FIELD/.test(txt(card('r4'))) && !/FIELD/.test(txt(card('r5'))), txt(card('r4')) + ' | ' + txt(card('r5')));
  // W17-E: MEDIAN and CLEAN on the open card only
  const closeOpen = async () => { const b = document.querySelector('#open [data-act="close"]'); if (b) b.click(); await sleep(200); };
  const openBest = async id => { document.querySelector('.tab[data-tab="all"]').click(); await sleep(200); card(id).click(); await sleep(200); return txt(document.querySelector('#open .o-best')); };
  const bestOf = id => txt(card(id).querySelector('.lap .lt'));
  document.querySelector('.tab[data-tab="all"]').click(); await sleep(200);
  const closed7 = bestOf('r7'), closedNc = bestOf('nc');
  const o7 = await openBest('r7');
  ok('W17-E the open card says MEDIAN +0.412 beside FIELD +0.026 (median clean lap minus best, three decimals)', /FIELD \+0\.026 MEDIAN \+0\.412/.test(o7), o7);
  const mr = document.querySelector('#open .medref'), fr7 = document.querySelector('#open .fieldref');
  ok('W17-E MEDIAN is in the dim tone, FIELD\'s size and weight', !!mr && !!fr7 && getComputedStyle(mr).color === colour('--ink-3') && getComputedStyle(mr).fontSize === getComputedStyle(fr7).fontSize && getComputedStyle(mr).fontWeight === getComputedStyle(fr7).fontWeight, mr ? getComputedStyle(mr).color : '');
  ok('W17-E a clean best lap shows no CLEAN count (r7 has cleanLaps but its best is clean)', !/CLEAN/i.test(o7), o7);
  await closeOpen();
  const onc = await openBest('nc');
  ok('W17-E a best lap that is not clean says CLEAN 3/11 in NOT CLEAN\'s place (no MEDIAN: no clean best)', /1:38\.112 CLEAN 3\/11/.test(onc) && !/NOT CLEAN|MEDIAN/i.test(onc), onc);
  await closeOpen();
  const onm = await openBest('nm');
  ok('W17-E not clean and no clean-lap count: NOT CLEAN stays; neither MEDIAN nor CLEAN 3/11', /NOT CLEAN/i.test(onm) && !/MEDIAN|CLEAN \d/i.test(onm), onm);
  await closeOpen();
  const o1 = await openBest('r1');
  ok('W17-E no median in the data: no MEDIAN (r1 has pace without it)', !/MEDIAN/i.test(o1), o1);
  await closeOpen();
  document.querySelector('.tab[data-tab="all"]').click(); await sleep(200);
  ok('W19-C the closed cards: the card with counts says CLEAN 3/11 (no NOT CLEAN), the one without keeps NOT CLEAN, a clean best has no count, no MEDIAN', bestOf('r7') === closed7 && bestOf('nc') === closedNc && /CLEAN 3\/11/i.test(bestOf('nc')) && !/NOT CLEAN/i.test(bestOf('nc')) && !/MEDIAN|CLEAN \d/i.test(bestOf('r7')) && /NOT CLEAN/i.test(bestOf('nm')), closed7 + ' | ' + closedNc);
  // W14-F: exportMissing true shows EXPORT MISSING (amber warning chip, the share chip's slot and size); without it, no chip
  const px = el => getComputedStyle(el).fontSize, fill = v => { const p = document.createElement('i'); p.style.backgroundColor = 'var(' + v + ')'; document.body.appendChild(p); const c = getComputedStyle(p).backgroundColor; p.remove(); return c; };
  window.__markMissing('r5'); window.__markMissing('r4'); await Races.load(); await sleep(50);
  { const e = card('r5').querySelector('.share'), f = card('r4').querySelector('.share'), g = card('r2').querySelector('.share');
    ok('W14-F exportMissing true: the chip EXPORT MISSING, amber (warning), 24 px caps, status chip like SHARE FAILED', !!e && txt(e) === 'EXPORT MISSING' && e.classList.contains('status-chip') && getComputedStyle(e).backgroundColor === fill('--amber') && px(e) === '24px' && getComputedStyle(e).height === getComputedStyle(g).height, e ? txt(e) : 'none');
    ok('W14-F the chip sits in the share slot (top right) and the card stays selectable', !!e && e.getBoundingClientRect().right > card('r5').getBoundingClientRect().right - 40 && card('r5').tagName === 'BUTTON' && !!card('r5').dataset.id && !!f);
    ok('W14-F without exportMissing no such chip (r1, r2, r3, r6)', ['r1', 'r2', 'r3', 'r6'].every(id => !/EXPORT MISSING/.test(txt(card(id)))), cards().filter(id => /EXPORT MISSING/.test(txt(card(id)))).join(',')); }
  out.push('DONE');
  document.getElementById('out').textContent = out.join('\n');
})();
</script>
'@
$url = Page 'p2' $p2Head $runP2
$p = Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=20000', '--dump-dom', $url)) -NoNewWindow -PassThru -RedirectStandardOutput "$tmp\out-p2.txt" -RedirectStandardError "$tmp\err-p2.txt" -Wait
$dom = Get-Content "$tmp\out-p2.txt" -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
$m = [regex]::Match([string]$dom, '(?s)<pre id="out">(.*?)</pre>')
$text = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
$lines = @($text -split "`n" | Where-Object { $_ -match '^(ok|FAIL) ' })
$lines | ForEach-Object { '  ' + $_ }
$pass += @($lines | Where-Object { $_ -match '^ok' }).Count; $fail += @($lines | Where-Object { $_ -match '^FAIL' }).Count
if ($text -notmatch 'DONE') { '  FAIL  the P2 page test did not finish'; $fail++ }

Assert-RigFree -Where 'source'
$js = [IO.File]::ReadAllText((Join-Path $www 'pages\races.js'))
if ($js -notmatch 'setInterval' -and $js.Contains("data.onList('races'")) { $pass++; '  ok    8. races.js has no setInterval and reloads on data.onList(''races'')' } else { $fail++; '  FAIL  8. races.js polls or does not use data.onList' }
if ($js.Contains("ctx.go('review', { at: r.startMs || 0 })")) { $pass++; '  ok    5. REVIEW opens the REVIEW door with at=<startMs>' } else { $fail++; '  FAIL  5. REVIEW link' }
# decision 11: every selector in races.css starts with the page root class
$css = [regex]::Replace([IO.File]::ReadAllText((Join-Path $www 'pages\races.css')), '(?s)/\*.*?\*/', '')
$sels = @([regex]::Matches($css, '(?s)(^|})\s*([^{}@]+?)\s*\{') | ForEach-Object { $_.Groups[2].Value -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$loose = @($sels | Where-Object { $_ -notmatch '^\.rc(\b|[.\s:>\[])' })
if ($sels.Count -gt 20 -and $loose.Count -eq 0) { $pass++; "  ok    3. every one of the $($sels.Count) selectors in races.css starts with .rc" } else { $fail++; "  FAIL  3. selectors without .rc: $($loose -join ' | ')" }
# P2: the user guide's RACES paragraph says what RACES is now (the settings moved to RIG, decision 8)
$guide = [IO.File]::ReadAllText((Join-Path $root 'docs\USER-GUIDE.md'))
$gm = [regex]::Match($guide, '(?s)\*\*On the top screen:\*\* press \*\*RACES\*\*.*?(?=\r?\n\*\*Talk over a race)')
$gr = $gm.Value
if ($gm.Success -and $gr -notmatch 'MAKE PUBLIC|EMPTY NOW|\*\*YOUTUBE TITLES\*\*|Top right:|second card' -and $gr -match 'on RIG' -and $gr -match 'DNF · LAP 1' -and $gr -match 'NOT CLEAN' -and $gr -match 'SELECT') { $pass++; '  ok    P2 USER-GUIDE: the RACES paragraph has no MAKE PUBLIC / EMPTY NOW / YOUTUBE TITLES (they are on RIG), and names DNF · LAP 1, NOT CLEAN and SELECT' } else { $fail++; '  FAIL  P2 USER-GUIDE RACES paragraph still describes the old page (or misses DNF / NOT CLEAN / SELECT / on RIG)' }
if ($js -match 'Fmt\.whenShort' -and $js -match 'Fmt\.abandoned' -and $js -match 'Fmt\.shownLap' -and $js -match 'HL_MIN = 30') { $pass++; '  ok    P2 races.js uses Fmt.whenShort, Fmt.abandoned, Fmt.shownLap and the 30 s reel floor' } else { $fail++; '  FAIL  P2 races.js does not use the shared helpers' }
$gold = @([regex]::Matches($css, 'background(-color)?\s*:\s*var\(--gold\)')).Count
if ($gold -eq 0) { $pass++; '  ok    3. races.css paints no gold fill of its own (the gold keys are design.css .btn.gold)' } else { $fail++; "  FAIL  3. races.css has $gold gold fills" }

# ---------------- pictures ----------------
Assert-RigFree -Where 'pictures'
$at = { param($js) "<script>setTimeout(async () => { const c = (s, sh) => document.querySelector(s).dispatchEvent(new MouseEvent('click', { bubbles: true, shiftKey: !!sh })); $js }, 600);</script>" }
$low = 'window.__fx.storage = { usedGb: 812, freeGb: 6, trashGb: 0, moreRaces: 5, lowSpace: true, freeUp: { count: 6, gb: 7.2 } };'
$states = [ordered]@{
  'v2-races-list-after'    = @('', (& $at "c('.tab[data-tab=""all""]');"))
  'v2-races-select-after'  = @('', (& $at "c('.tab[data-tab=""all""]'); c('#selBtn'); c('.card[data-id=""r1""]'); c('.card[data-id=""r4""]');"))
  'v2-races-open-after'    = @('', (& $at "c('.card[data-id=""r1""]');"))
  'v2-races-lowdisk-after' = @($low, '')
  'races-list'      = @('', '')
  'races-field'     = @('', '')
  'races-median'    = @('', (& $at "c('.tab[data-tab=""all""]'); c('.card[data-id=""r7""]');"))
  'races-nolaps'    = @('window.__addNoLaps();', (& $at "c('.tab[data-tab=""all""]'); c('#selBtn'); c('#selNoLaps');"))
  'races-pq'        = @('', (& $at "c('.tab[data-tab=""pq""]');"))
  'races-empty'     = @('window.__fx.races = [];', '')
  'races-open-pick' = @('', (& $at "c('.card[data-id=""r5""]'); setTimeout(() => c('#open [data-act=""share""]'), 100);"))
  'races-open-practice' = @('', (& $at "c('.tab[data-tab=""all""]'); c('.card[data-id=""p1""]');"))
  'races-export-missing' = @('window.__markMissing("r5");', '')
  'races-open-failed'   = @('', (& $at "c('.card[data-id=""r4""]');"))
  'races-signin'    = @('window.__fx.youtube.signedIn = false;', (& $at "c('#selBtn'); c('.card[data-id=""r5""]');"))
  'races-deleted'   = @('', (& $at "c('#selBtn'); c('.card[data-id=""r2""]'); c('.card[data-id=""r3""]'); c('#barDelete');"))
  'races-offline'   = @('', (& $at "window.__rig.online = false; window.__emit('online');"))
  'races-driving'   = @('', (& $at "window.__rig.driving = true; window.__emit('state');"))
  'races-lowspace-none' = @($low.Replace('count: 6, gb: 7.2', 'count: 0, gb: 0'), '')
  'races-clean-closed' = @('', (& $at "c('.tab[data-tab=""all""]');"))
}
foreach ($s in $states.Keys) {
  $png = Join-Path $shots "$s.png"; Remove-Item $png -ErrorAction SilentlyContinue
  $u = Page "s-$s" $states[$s][0] $states[$s][1]
  $p = Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=2500', "--screenshot=$png", $u)) -NoNewWindow -PassThru -Wait -RedirectStandardError "$tmp\err-$s.txt" -RedirectStandardOutput "$tmp\so-$s.txt"
  if (Test-Path $png) { $pass++; "  ok    picture: $png" } else { $fail++; "  FAIL  no picture for $s" }
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
