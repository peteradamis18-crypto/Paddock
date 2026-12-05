# rig-test.ps1 - offline (W5-1, G2 finesse): the RIG page (dash\www\app\pages\rig.js + rig.css) in headless Chrome inside a fixture shell
# (tests\fixtures\rig\rig-shell.html: the shell's header and page box, the W3-1 page contract, a pretend irdash behind fetch, a stand-in
# for data.js whose state parts the test pushes). The /perf answers are tests\fixtures\rig\perf-*.json (PerfJson.Overview's keys); the
# /api/library answers (DISK, YOUTUBE) are in the fixture shell. Nothing reaches the real irdash.
#   1. the ready band and the seven rows: RIG READY in ink with a green dot (never gold), one fault in red + gold FIX, two faults (the
#      first wins, +1), iRacing closed or open is not a fault, a session (FIX greyed NOT WHILE DRIVING, not gold), not installed, the
#      Doctor running (CHECKING), FIX asks /api/doctor/run?quiet=1 once; the compact 2 x 4 list (fine rows show no word, a fault row
#      is filled with its word in red); the shell header's separator is not restyled (decision 11)
#  1b. G1: Flag lights, Wheel, ButtKicker down / wrong profile / not installed
#   2. LAST RACE: AVG FPS and LOW FPS, the verdict as a label (FROZE 4 S red, SMOOTH green) with its numbers, PC DETAIL under it
#   3. NIGHT CHECK from the structured part (03:00 · OK / 2 FIXED / 1 FOUND / SKIPPED from an older irdash's line); QUIET PC only when set up
#   4. the AC in the three looks: AC status, POWER switch, TARGET stepper, AUTO-COOL switch, PRESET actions; no cycling MODE / FAN buttons;
#      each press once; the switch's current side sends nothing; not connected = one status
#   5. START-UP SOUND switch, MIC (name + DEFAULT, NEXT MIC), VOICE (W13-V1: a status; W14-B: PASTE KEY while KEY NEEDED, NO KEY ON CLIPBOARD for 6 s), DISK (free + trash, EMPTY TRASH asks once with EMPTY 6 GB / CANCEL),
#      YOUTUBE (PRIVATE│PUBLIC switch, TITLES picks one of the looks), the same /api/do presses RACES sends
#   6. the control model on every state: every control is a switch segment, an outlined action or FIX; nothing else filled; the
#      tab stops (counted, in reading order)
#   7. offline, PC DETAIL hosts v2/perf.html?embed=1, no timers, unmount leaves nothing
#   8. on every state: nothing under 24 px, nothing spills out of 1920 x 992, no gold except FIX on a fault
#   9. source: a page module, no timers, no own fetch, no colour literal, every rig.css selector starts with .rig
# Pictures: tests\shots\rework\rig-<state>.png, 1920 x 1080 (look at every one).
#   powershell -ExecutionPolicy Bypass -File tests\rig-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'dash\www\app'
$fix = Join-Path $root 'tests\fixtures\rig'
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { '  FAIL  Chrome not found'; exit 1 }
'RIG page test (W5-1, G2)'
$pass = 0; $fail = 0
function Section($t) { Assert-RigFree -Where $t; $t }

$tmp = Join-Path $env:TEMP ('rig-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
Copy-Item -Recurse $app "$tmp\app"
Copy-Item -Recurse (Join-Path $root 'dash\www\v2') "$tmp\v2"
# PC DETAIL's frame: the old Performance page asks the fixture's pretend irdash (its parent's fetch) for /perf
$ph = [IO.File]::ReadAllText("$tmp\v2\perf.html")
$ph = $ph.Replace('<head>', '<head><script>try { window.fetch = parent.__fetch || window.fetch; } catch (e) { }</script>')
$utf8 = New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText("$tmp\v2\perf.html", $ph, $utf8)
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }
$fx = (@('perf-12nov', 'perf-smooth', 'perf-processing', 'perf-lime') | ForEach-Object { "'$_': " + (& $read "$_.json") }) -join ",`n"
$shellSrc = & $read 'rig-shell.html'
$common = @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$tmp\prof", '--allow-file-access-from-files', '--window-size=1920,1080', '--hide-scrollbars', '--force-device-scale-factor=1')
function Page([string]$name, [string]$setup, [string]$run) {
  $h = $shellSrc.Replace('/*FX*/', $fx).Replace('/*SETUP*/', $setup).Replace('<!--RUN-->', $run)
  [IO.File]::WriteAllText("$tmp\app\$name.html", $h, $utf8)
  return 'file:///' + ("$tmp\app\$name.html" -replace '\\', '/')
}

$run = @'
<script>
window.__run = async () => {
  const out = [], ok = (what, cond, why) => out.push((cond ? 'ok ' : 'FAIL ') + what + (cond || why == null ? '' : ' -> ' + why));
  // a check that throws ends the run: say where, with the checks so far
  window.addEventListener('unhandledrejection', e => { const o = document.getElementById('out'); o.textContent = out.concat(['FAIL the run stopped after "' + (out[out.length - 1] || '') + '": ' + (e.reason && e.reason.stack || e.reason)]).join('\n'); o.hidden = false; });
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const M = window.__M;
  const q = s => document.querySelector('#page ' + s), qa = s => [...document.querySelectorAll('#page ' + s)];
  const txt = e => { e = typeof e === 'string' ? q(e) : e; return e ? e.textContent.replace(/\s+/g, ' ').trim() : ''; };
  const vis = e => !!e && !e.closest('[hidden]') && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden';
  const probe = document.createElement('div'); document.body.appendChild(probe);
  const col = v => { probe.style.background = 'var(' + v + ')'; return getComputedStyle(probe).backgroundColor; };
  const GOLD = col('--gold'), RED = col('--loss'), GREEN = col('--gain'), INK = col('--ink'), AMBER = col('--amber'), RAISE = col('--raise'); probe.remove();
  const inPage = () => [...document.querySelectorAll('#page *')].filter(vis);
  const ownText = e => [...e.childNodes].some(n => n.nodeType === 3 && n.textContent.trim());
  const golds = () => inPage().filter(e => getComputedStyle(e).backgroundColor === GOLD);
  const goldWords = () => inPage().filter(e => ownText(e) && getComputedStyle(e).color === GOLD && !e.closest('.btn'));
  const small = () => inPage().filter(e => ownText(e) && parseFloat(getComputedStyle(e).fontSize) < 24).map(e => e.className + ' ' + getComputedStyle(e).fontSize);
  const PAGE = { l: 0, t: 88, r: 1920, b: 1080 };
  const spill = () => inPage().filter(e => { const r = e.getBoundingClientRect(); return r.width && (r.left < PAGE.l - 1 || r.right > PAGE.r + 1 || r.top < PAGE.t - 1 || r.bottom > PAGE.b + 1); }).map(e => e.className || e.tagName);
  // a box spilling out of its own row (the compact list, the right column's rows)
  const overRow = () => qa('.rg-row, .rg-set').filter(vis).filter(r => { const b = r.getBoundingClientRect(); return [...r.querySelectorAll('*')].filter(vis).some(c => { const x = c.getBoundingClientRect(); return x.width && (x.right > b.right + 1 || x.left < b.left - 1); }); }).map(r => r.dataset.id || r.dataset.row);
  const row = id => q('.rg-row[data-id="' + id + '"]');
  // P4 (findings-pass-4 item 14): only failures have a row; a fine or absent app has none (rowDot 'none')
  const rowWord = id => row(id) ? txt(row(id).querySelector('.wd')) : '', rowDot = id => row(id) ? row(id).querySelector('.dot').className.replace('dot ', '') : 'none';
  // S1: the AC row is on the main screen and on the AC's own screen: the one in sight
  const setRow = id => qa('.rg-set[data-row="' + id + '"]').find(vis) || q('.rg-set[data-row="' + id + '"]');
  const doReq = () => window.__req.filter(u => u.indexOf('/api/do') === 0 || u.indexOf('/api/doctor') === 0);
  // tab stops: what Tab can land on, in the page's order
  const stops = () => inPage().filter(e => e.tabIndex >= 0 && !e.disabled && /^(BUTTON|A|INPUT|SELECT)$/.test(e.tagName));
  const use = async (state, perf, opts, extra, lib) => {
    window.__unmount();
    window.__libs = JSON.parse(window.__libs0);
    window.__setup.perf = perf || 'perf-12nov'; window.__setup.lib = lib || 'normal'; window.__fail = false; window.data.online = true;
    window.__use(state); window.__req.length = 0; window.__go.length = 0; window.__timers.length = 0;
    if (extra) extra();
    window.__mount(opts || {}); await sleep(250);
  };
  const look = (st, wantFix) => {
    const g = golds();
    ok('8. ' + st + ': ' + (wantFix ? 'the only gold fill is FIX' : 'no gold fill (all is well, or FIX cannot be pressed)'), wantFix ? g.length === 1 && g[0].matches('.fix') : g.length === 0, g.map(e => e.className).join(','));
    const gw = goldWords(); ok('8. ' + st + ': no gold words', gw.length === 0, gw.map(e => txt(e)).join(','));
    const sm = small(); ok('8. ' + st + ': no text under 24 px', sm.length === 0, sm.join('; '));
    const sp = spill(); ok('8. ' + st + ': nothing spills out of the page area (1920 x 992 under the header)', sp.length === 0, sp.join(','));
    const ov = overRow(); ok('8. ' + st + ': nothing spills out of its row', ov.length === 0, ov.join(','));
    // 6. the control model: every control is a switch segment, an outlined action, a title pick or FIX; nothing but a switch's current side is filled in ink
    const ctl = qa('button').filter(vis);
    const odd = ctl.filter(b => !(b.matches('.sw > .seg') || b.matches('.btn.act') || b.matches('.fix') || b.matches('.pick')));
    ok('6. ' + st + ': every control is one of the three looks (switch segment, outlined action, FIX)', odd.length === 0, odd.map(b => b.className + ':' + txt(b)).join(','));
    const inkFill = inPage().filter(e => getComputedStyle(e).backgroundColor === INK && !e.matches('.sw > .seg.on'));
    ok('6. ' + st + ': nothing is filled in ink but a switch\'s current side (no lone filled button)', inkFill.length === 0, inkFill.map(e => e.className).join(','));
    const acts = qa('.btn.act').filter(vis).filter(b => !b.matches('.danger'));
    ok('6. ' + st + ': every action is an outline (no fill)', acts.every(b => /rgba\(0, 0, 0, 0\)|transparent/.test(getComputedStyle(b).backgroundColor)), acts.map(b => getComputedStyle(b).backgroundColor).join(','));
    const sws = qa('.sw').filter(vis);
    ok('6. ' + st + ': every switch is one pill with at most one side on and one tab stop', sws.every(s => s.querySelectorAll('.seg.on').length <= 1 && [...s.children].filter(b => b.tabIndex >= 0).length === 1 && s.getAttribute('role') === 'radiogroup'), sws.map(s => txt(s)).join(','));
    const tg = ctl.filter(b => b.getBoundingClientRect().height < 68);
    ok('6. ' + st + ': every target is at least 68 px tall (72 for buttons, 68 inside the switch pill)', tg.length === 0, tg.map(b => txt(b) + ' ' + b.getBoundingClientRect().height).join(','));
  };

  ok('0. the page is the top screen\'s size (1920 x 1080; ' + innerWidth + ' x ' + innerHeight + ')', innerWidth === 1920 && innerHeight === 1080);
  // ---------------- 1. the ready band and the rows ----------------
  await use('ready');
  ok('1. ready: "RIG READY" in ink (not gold) with a green dot, no FIX', txt('.rg-ready .say') === 'RIG READY' && getComputedStyle(q('.rg-ready .say')).color === INK && getComputedStyle(q('.rg-ready .dot')).backgroundColor === GREEN && q('.fix').hidden, txt('.rg-ready') + ' ' + getComputedStyle(q('.rg-ready .say')).color);
  // W9-B (findings-pass-7 item 9): the title reads RIG READY n/n like HOME, from HOME's own count (home.js rigCount over the same apps)
  {
    const HM = await import('./pages/home.js');
    ok('1. W9-B ready with the iRacing UI closed (HOME says RIG OFF then): RIG READY with no part count', txt('.rg-ready .say') === 'RIG READY' && txt('.rg-ready .also') === '', txt('.rg-ready'));
    await use('iracing-open');
    const apps = {}; (window.data.state.health.apps || []).forEach(a => { apps[a.id] = a; });
    const want = HM.rigCount(apps);
    ok('1. W9-B ready, iRacing open: RIG READY APPS ' + want + ', HOME\'s own count (home.js rigCount), --ink-3 beside the title', /^(\d+)\/\1$/.test(want) && txt('.rg-ready .also') === 'APPS ' + want && txt('.rg-ready .say') + ' ' + txt('.rg-ready .also') === 'RIG READY APPS ' + want && getComputedStyle(q('.rg-ready .also')).color !== INK, txt('.rg-ready') + ' / ' + want);
    ok('1. W9-B ready() carries the count (pure)', M.ready({ apps: [{ id: 'deck', state: 'ok' }, { id: 'ui', state: 'ok' }, { id: 'cc', state: 'ok' }] }).count === 'APPS 3/3' && M.ready({ apps: [{ id: 'deck', state: 'ok' }, { id: 'ui', state: 'off' }] }).count === '');
    await use('ready');
  }
  // P4 (findings-pass-4 item 14): all well = RIG READY and nothing under it (seven green dots said RIG READY seven more times)
  ok('1. P4 ready: no rows under RIG READY (no green dots, no iRacing grey dot), the rows box hidden', qa('.rg-row').length === 0 && q('.rg-rows').hidden && qa('.rg-main .dot').length === 0, qa('.rg-row').map(r => txt(r)).join(' | '));
  ok('1. P4 ready: LAST RACE sits right under the band (nothing in between)', q('.rg-last').getBoundingClientRect().top - q('.rg-ready').getBoundingClientRect().bottom < 80, q('.rg-last').getBoundingClientRect().top + ' ' + q('.rg-ready').getBoundingClientRect().bottom);
  ok('1. ready: no night check when the part is absent, no Quiet PC when it is absent', q('.rg-night').hidden && q('.rg-quiet').hidden);
  // decision 11: rig.css no longer restyles the shell header's "·" separator (it was a 20 px grey disc)
  const hdot = document.querySelector('.shell-top .dot');
  ok('1. the shell header\'s separator is untouched by rig.css (no disc: no background, not 20 px wide)', !!document.querySelector('link[data-page="rig"]') && getComputedStyle(hdot).backgroundColor === 'rgba(0, 0, 0, 0)' && Math.round(hdot.getBoundingClientRect().width) !== 20, getComputedStyle(hdot).backgroundColor + ' ' + hdot.getBoundingClientRect().width);
  look('ready', false);
  // ---- W10-E (findings-pass-8 item 7): the seven apps named in one row under RIG READY ----
  {
    const sv = id => q('.rg-seven .sv[data-id="' + id + '"]'), words = () => qa('.rg-seven .sv').map(e => txt(e)).join(' ');
    const dotC = id => getComputedStyle(sv(id).querySelector('.dot')).backgroundColor, wordC = id => getComputedStyle(sv(id)).color;
    const WANT = 'UI DECK CREWCHIEF OVERLAYS LIGHTS WHEEL BUTTKICKER';
    await use('iracing-open');
    ok('1. W10-E all ok: the row reads ' + WANT + ', each with its own dot, all green', words() === WANT && qa('.rg-seven .sv .dot').length === 7 && ['ui', 'deck', 'cc', 'overlays', 'simhub', 'wheel', 'bk'].every(i => dotC(i) === GREEN), words());
    ok('1. W10-E all ok: the words are the small grey label (24 px, not ink), on one line, under the title', ['ui', 'bk'].every(i => wordC(i) !== INK && wordC(i) !== RED && wordC(i) !== AMBER && getComputedStyle(sv(i)).fontSize === '24px') &&
      q('.rg-seven').getBoundingClientRect().top >= q('.rg-ready').getBoundingClientRect().top + 40 && q('.rg-seven').getBoundingClientRect().height < 40 && sv('ui').getBoundingClientRect().top === sv('bk').getBoundingClientRect().top, q('.rg-seven').getBoundingClientRect().height);
    ok('1. W10-E the row sits above NIGHT CHECK and LAST RACE and below nothing of theirs (no overlap)', q('.rg-seven').getBoundingClientRect().bottom <= q('.rg-main').getBoundingClientRect().top + 1 && q('.rg-seven').getBoundingClientRect().bottom <= q('.rg-last').getBoundingClientRect().top, q('.rg-seven').getBoundingClientRect().bottom + ' ' + q('.rg-last').getBoundingClientRect().top);
    ok('1. W10-E the row is a status: no buttons, no tab stops in it', qa('.rg-seven button, .rg-seven a').length === 0);
    await use('flags-profile');
    ok('1. W10-E one amber (a wrong flag profile): LIGHTS and its dot amber, the other six green', dotC('simhub') === AMBER && wordC('simhub') === AMBER && ['ui', 'deck', 'cc', 'overlays', 'wheel', 'bk'].every(i => dotC(i) === GREEN && wordC(i) !== AMBER && wordC(i) !== RED), words());
    await use('bk-off');
    ok('1. W10-E one off (the ButtKicker app): BUTTKICKER and its dot red, the other six green', dotC('bk') === RED && wordC('bk') === RED && ['ui', 'deck', 'cc', 'overlays', 'simhub', 'wheel'].every(i => dotC(i) === GREEN && wordC(i) !== RED), words());
    await use('deck-down');
    ok('1. W10-E deck down: DECK red; iRacing UI closed: UI red too', dotC('deck') === RED && wordC('deck') === RED && dotC('ui') === RED);
    await use('devices-absent');
    ok('1. W10-E apps not installed: their words stay, grey dots (not red, not amber)', words() === WANT && ['simhub', 'wheel', 'bk'].every(i => dotC(i) !== RED && dotC(i) !== GREEN && dotC(i) !== AMBER));
    ok('1. W10-E seven() is pure: no health = seven grey words; amber for a state that is neither ok nor off', M.seven(null).length === 7 && M.seven(null).every(s => s.tone === 'none') && M.seven({ apps: [{ id: 'simhub', state: 'profile' }, { id: 'bk', state: 'off' }, { id: 'ui', state: 'ok' }] }).map(s => s.tone).join() === 'ok,none,none,none,amber,none,bad');
    // the mic's device name in caps by CSS (the text keeps its case; the badge stays)
    await use('iracing-open');
    const mic = setRow('mic').querySelector('.mic');
    ok('1. W10-E the mic device name is drawn in caps (text-transform), the DEFAULT badge stays', getComputedStyle(mic).textTransform === 'uppercase' && txt(mic) === 'Arctis 7P+' && txt(setRow('mic').querySelector('.tag')) === 'DEFAULT', getComputedStyle(mic).textTransform);
    const mt = M.micText({ mics: [{ name: 'Headset (Arctis 7P+)', default: true }], mic: '' });
    ok('1. W10-E the badge is still there when the name is Windows\' default', mt.isDefault === true);
    // every label on RIG is caps as drawn (its text, or its text-transform); data (a track name, a drive's time) is not a label
    const labelSel = '.k, .sv, .btn, .seg, .tag, .say, .nm, .wd, .ttl, .acst, .val, .mic, .it, .n span, .verdict .word, .cause, .room, .names, .use, .line';
    for (const st of ['iracing-open', 'seven', 'deck-down', 'quiet-on', 'night-fixed']) {
      await use(st);
      const low = inPage().filter(e => e.matches(labelSel) && !e.matches('.where, .tt') && ownText(e)).filter(e => {
        const t = [...e.childNodes].filter(n => n.nodeType === 3).map(n => n.textContent).join('').trim();
        const eff = getComputedStyle(e).textTransform === 'uppercase' ? t.toUpperCase() : t;
        return eff !== eff.toUpperCase();
      }).map(e => e.className + ':' + txt(e));
      ok('1. W10-E copy: every RIG label is caps as drawn on ' + st, low.length === 0, low.join(' | '));
    }
    await use('iracing-open'); look('seven ok', false);
  }
  await use('deck-down');
  ok('1. one fault: "STREAM DECK OFF" in red with a red dot, FIX gold and pressable', txt('.rg-ready .say') === 'STREAM DECK OFF' && getComputedStyle(q('.rg-ready .say')).color === RED && getComputedStyle(q('.rg-ready .dot')).backgroundColor === RED &&
    !q('.fix').hidden && !q('.fix').disabled && txt('.fix') === 'FIX' && getComputedStyle(q('.fix')).backgroundColor === GOLD, txt('.rg-ready'));
  ok('1. one fault: the Stream Deck row is filled (--raise), its name in ink, "NOT RUNNING" in red, across both columns', rowWord('deck') === 'NOT RUNNING' && getComputedStyle(row('deck').querySelector('.wd')).color === RED &&
    getComputedStyle(row('deck')).backgroundColor === RAISE && getComputedStyle(row('deck').querySelector('.nm')).color === INK && row('deck').getBoundingClientRect().width > 700, txt(row('deck')));
  look('one fault', true);
  q('.fix').click(); q('.fix').click(); await sleep(150);
  ok('1. FIX asks the Doctor once (/api/do?c=doctorfix&a=streamdeck), then the band says "CHECKING"', doReq().join() === '/api/do?c=doctorfix&a=streamdeck' && txt('.rg-ready .say') === 'CHECKING' && q('.fix').hidden, doReq().join(' ') + ' / ' + txt('.rg-ready'));
  await use('two-faults');
  ok('1. two faults (Spotter and Overlays off): the first one wins with "+1", one FIX', txt('.rg-ready .say') === 'SPOTTER OFF' && txt('.rg-ready .also') === '+1' && rowWord('spotter') === 'OFF' && rowWord('overlays') === 'OFF' && qa('.fix').length === 1, txt('.rg-ready'));
  look('two faults', true);
  await use('iracing-open');
  ok('1. iRacing open: still "RIG READY" and no row for it (P4: only failures)', rowDot('iracing') === 'none' && qa('.rg-row').length === 0 && txt('.rg-ready .say') === 'RIG READY');
  await use('in-session');
  ok('1. in a session: the overlays fault shows; FIX greyed "NOT WHILE DRIVING", not gold', txt('.rg-ready .say') === 'OVERLAYS OFF' && q('.fix').disabled && txt('.fix') === 'NOT WHILE DRIVING' && getComputedStyle(q('.fix')).backgroundColor !== GOLD, txt('.rg-ready') + ' ' + getComputedStyle(q('.fix')).backgroundColor);
  look('in a session', false);
  q('.fix').click(); await sleep(100);
  ok('1. in a session: pressing the greyed FIX asks nothing', doReq().length === 0, doReq().join(' '));
  ok('1. in a session: EMPTY TRASH is greyed too (irdash refuses it in a session)', q('.rg-disk button[data-act="empty"]').disabled);
  await use('not-installed');
  ok('1. Spotter and Overlays not installed: not a fault, no row (P4: only failures), "RIG READY"', rowDot('spotter') === 'none' && rowDot('overlays') === 'none' && txt('.rg-ready .say') === 'RIG READY');
  await use('checking');
  ok('1. the Doctor running: "CHECKING" in grey, no FIX', txt('.rg-ready .say') === 'CHECKING' && q('.fix').hidden);
  window.__push({ doctor: { running: false }, health: window.__states.ready.health }); await sleep(50);
  ok('1. a push with the deck back turns the band into "RIG READY"', txt('.rg-ready .say') === 'RIG READY');

  // ---------------- 1b. G1: flag lights (SimHub), wheel (Simucube Tuner), ButtKicker (HaptiConnect) ----------------
  const label = s => s.split(/\s+/).filter(w => /[\p{L}\p{N}]/u.test(w)).length <= 4 && !/\.(?!\d)|\byou\b|\bis\b|\bare\b/i.test(s);
  const dev = [['flags-off', 'flags', 'FLAG LIGHTS OFF', 'NOT RUNNING', true], ['flags-profile', 'flags', 'FLAG LIGHTS WRONG PROFILE', 'WRONG PROFILE', false],
    ['wheel-off', 'wheel', 'WHEEL OFF', 'NOT RUNNING', true], ['bk-off', 'bk', 'BUTTKICKER OFF', 'NOT RUNNING', true]];
  for (const [st, id, say, word, fx] of dev) {
    await use(st);
    ok('1b. ' + st + ': no "RIG READY"; the band is "' + say + '" (a label)', txt('.rg-ready .say') === say && q('.rg-ready').classList.contains('fault') && label(txt('.rg-ready .say')) && !/RIG READY/.test(txt('.rig')), txt('.rg-ready'));
    ok('1b. ' + st + ': the ' + id + ' row says "' + word + '" in red, the only row (P4: the fine apps have none)', rowWord(id) === word && getComputedStyle(row(id).querySelector('.dot')).backgroundColor === RED &&
      qa('.rg-row').length === 1, qa('.rg-row').map(r => txt(r)).join(' | '));
    ok('1b. ' + st + ': ' + (fx ? 'FIX shown (the Doctor starts the app)' : 'no FIX (the Doctor never changes SimHub\'s settings)'), fx ? !q('.fix').hidden && !q('.fix').disabled : q('.fix').hidden, txt('.rg-ready'));
    look(st, fx);
  }
  await use('flags-off'); q('.fix').click(); await sleep(150);
  ok('1b. flags-off: FIX asks the Doctor once (/api/do?c=doctorfix&a=simhub), nothing else', doReq().join() === '/api/do?c=doctorfix&a=simhub', doReq().join(' '));
  await use('devices-off');
  ok('1b. all three device apps down: the flag lights come first, "+2", all three rows red', txt('.rg-ready .say') === 'FLAG LIGHTS OFF' && txt('.rg-ready .also') === '+2' && ['flags', 'wheel', 'bk'].every(x => rowDot(x) === 'bad'), txt('.rg-ready') + ' / ' + qa('.rg-row').map(r => txt(r)).join(' | '));
  look('devices-off', true);
  await use('deck-and-bk');
  ok('1b. deck down and the ButtKicker app off: the deck wins', txt('.rg-ready .say') === 'STREAM DECK OFF' && rowDot('bk') === 'bad');
  await use('devices-absent');
  ok('1b. the device apps not installed: not a fault, no rows (P4), "RIG READY"', ['flags', 'wheel', 'bk'].every(x => rowDot(x) === 'none') && qa('.rg-row').length === 0 && txt('.rg-ready .say') === 'RIG READY', qa('.rg-row').map(r => txt(r)).join(' | '));
  await use('bk-off');
  window.__push({ health: window.__states.ready.health }); await sleep(50);
  ok('1b. a push with the ButtKicker app back turns the band into "RIG READY" and its row goes', txt('.rg-ready .say') === 'RIG READY' && rowDot('bk') === 'none' && qa('.rg-row').length === 0);

  // ---------------- 2. LAST RACE ----------------
  await use('ready', 'perf-12nov');
  ok('2. 12 Nov: AVG FPS 114 and LOW FPS 24 (both whole numbers)', txt('.rg-last .avg b') === '114' && txt('.rg-last .avg span') === 'AVG FPS' && txt('.rg-last .low b') === '24' && txt('.rg-last .low span') === 'LOW FPS', txt('.rg-last'));
  ok('2. 12 Nov: the verdict as a label "FROZE 4 S" in red, then "LAP 9 · START/FINISH"; no cause line (none recorded)', txt('.rg-last .verdict .word') === 'FROZE 4 S' && getComputedStyle(q('.rg-last .verdict .word')).color === RED && txt('.rg-last .verdict .detail') === 'LAP 9 · START/FINISH' && !q('.rg-last .cause'), txt('.rg-last .verdict'));
  ok('2. 12 Nov: the verdict once on the page, no sentence', (txt('.rig').match(/FROZE/g) || []).length === 1 && !/thing to look at|the picture froze|Worst second|Average fps/.test(txt('.rig')));
  ok('2. 12 Nov: the short track and when beside LAST RACE (P2 item 16: Fmt.whenShort, THU 12 NOV with its time)', q('.rg-last .k').firstChild.textContent === 'LAST RACE' && /^ROAD ATLANTA · (THU 12 NOV|WED 11 NOV|FRI 13 NOV) \d\d:\d\d$/.test(txt('.rg-last .k .where')), txt('.rg-last .k'));
  ok('2. PC DETAIL is LAST RACE\'s own action, right under it (no MORE at the page foot)', !!q('.rg-last .foot .btn.more') && txt('.rg-last .btn.more') === 'PC DETAIL' && q('.rg-last .btn.more').getBoundingClientRect().top - q('.rg-last .verdict').getBoundingClientRect().bottom < 60 && !/\bMORE\b/.test(txt('.rig')), txt('.rg-last'));
  ok('2. W11-D: an answer without "recent" (an older irdash): no LAST row', !q('.rg-last .recent'), txt('.rg-last'));
  ok('2. at mount: /perf and /api/library, once each', window.__req.slice().sort().join() === '/api/library,/perf', window.__req.join(' '));
  window.__req.length = 0; window.__setup.perf = 'perf-smooth'; window.__emit('list:perf'); await sleep(150);
  ok('2. the perf list changed: /perf asked again; the smooth race: LOW 71, "SMOOTH" green, "GPU 50%  CPU 37%"', window.__req.join() === '/perf' && txt('.rg-last .low b') === '71' && txt('.rg-last .verdict .word') === 'SMOOTH' && getComputedStyle(q('.rg-last .verdict .word')).color === GREEN && q('.rg-last .verdict .detail').textContent === 'GPU 50%  CPU 37%', txt('.rg-last'));
  ok('2. P2 (item 20) SMOOTH is a 24 px caps label beside GPU / CPU, not a 36 px headline', getComputedStyle(q('.rg-last .verdict .word')).fontSize === '24px' && getComputedStyle(q('.rg-last .verdict .word')).textTransform === 'uppercase' && Math.abs(q('.rg-last .verdict .word').getBoundingClientRect().top - q('.rg-last .verdict .detail').getBoundingClientRect().top) < 12, getComputedStyle(q('.rg-last .verdict .word')).fontSize);
  ok('2. W12-E the smooth race reports hold three races: LAST 3, 105 and 73 (no LAST 3 RACES line)', txt('.rg-last .l5k') === 'LAST 3' && txt('.rg-last .l5.avg') === '105' && txt('.rg-last .l5.low') === '73' && !q('.rg-last .recent'), txt('.rg-last'));
  look('smooth race', false);
  // P4 (findings-pass-4 item 2): irdash's last (PerfJson.LastRow follows Review.Last: review-last-test 8) with the 20:54 restart (213 s)
  // and the 20:13 race: LAST RACE is the race, yesterday at 20:13
  await use('ready', 'perf-lime', null, () => { const d = new Date(); d.setDate(d.getDate() - 1); d.setHours(20, 13, 55, 0); window.__fx['perf-lime'].last.ts = d.getTime(); });
  ok('2. P4 the 20:54 and 20:13 rows: LAST RACE · LIME ROCK · YESTERDAY 20:13 (not the Virginia restart)', txt('.rg-last .k .where') === 'LIME ROCK · YESTERDAY 20:13' && !/VIRGINIA/.test(txt('.rg-last')) && txt('.rg-last .avg b') === '104', txt('.rg-last'));
  // W12-E: the LAST 5 figures are a second row under AVG FPS and LOW FPS, dim, the label LAST 5 at the left (no LAST 5 RACES line)
  await use('ready', 'perf-lime', null, () => { window.__fx['perf-lime'].recent = { n: 5, avg: 122.2, low: 96.8 }; });
  {
    const rc = q('.rg-last .l5k'), a5 = q('.rg-last .l5.avg'), l5 = q('.rg-last .l5.low'), a = q('.rg-last .n.avg b'), l = q('.rg-last .n.low b'), where = q('.rg-last .k .where');
    const X = e => Math.round(e.getBoundingClientRect().left * 10) / 10;
    ok('2. W12-E LAST 5 row: the label LAST 5 and the figures 122 and 97 (recent 122.2 / 96.8, whole numbers), no LAST 5 RACES line', !!rc && txt(rc) === 'LAST 5' && !!a5 && txt(a5) === '122' && !!l5 && txt(l5) === '97' && !q('.rg-last .recent') && !/LAST 5 RACES/.test(txt('.rg-last')), txt('.rg-last'));
    ok('2. W13-B LAST 5 row: 122 sits under the AVG figure and 97 under the LOW figure (same left edge by x), the word LAST 5 trails after both figures on the same line, both figures on one line below the captions', !!a5 && !!a && Math.abs(X(a5) - X(a)) < 1.5 && Math.abs(X(l5) - X(l)) < 1.5 && l5.getBoundingClientRect().right <= rc.getBoundingClientRect().left && Math.abs(rc.getBoundingClientRect().top - a5.getBoundingClientRect().top) < 12 && a5.getBoundingClientRect().top >= q('.rg-last .n.avg span').getBoundingClientRect().bottom - 1 && Math.abs(a5.getBoundingClientRect().top - l5.getBoundingClientRect().top) < 10, a5 ? X(a5) + ' ' + X(a) + ' ' + X(l5) + ' ' + X(l) + ' word ' + X(rc) : 'no row');
    const lk = q('.rg-last .k'), sm = q('.rg-last .verdict .word');
    ok('2. W13-B the big AVG figure, LAST RACE, SMOOTH and the LAST 5 figures share one left edge by x (not 200)', !!a && !!lk && !!sm && Math.abs(X(a) - X(lk)) < 1.5 && Math.abs(X(sm) - X(lk)) < 1.5 && Math.abs(X(a5) - X(lk)) < 1.5, [X(a), X(lk), X(sm), X(a5), X(a5.nextElementSibling)].join(' '));
    ok('2. W13-B LAST 5 word is dimmer than the figures and not a new label line (nothing left of the figures in that row)', getComputedStyle(rc).color !== getComputedStyle(a5).color && getComputedStyle(rc).color !== INK && X(a5) <= X(lk) + 1.5, getComputedStyle(rc).color);
    ok('2. W15-E LAST 5 word sits 24 px (at most 32) after the second figure, same baseline, dim', (rc.getBoundingClientRect().left - l5.getBoundingClientRect().right) >= 20 && (rc.getBoundingClientRect().left - l5.getBoundingClientRect().right) <= 32 && Math.abs(rc.getBoundingClientRect().bottom - l5.getBoundingClientRect().bottom) < 8, String(rc.getBoundingClientRect().left - l5.getBoundingClientRect().right));
    ok('2. W12-E LAST 5 row: the dim tone (ink-2 as the place, never ink) and smaller than the big figures', !!a5 && getComputedStyle(a5).color === getComputedStyle(where).color && getComputedStyle(a5).color !== INK && getComputedStyle(l5).color === getComputedStyle(a5).color && parseFloat(getComputedStyle(a5).fontSize) < parseFloat(getComputedStyle(a).fontSize), a5 ? getComputedStyle(a5).color : '');
    ok('2. W12-E LAST 5 row: before the verdict and above PC DETAIL', !!a5 && a5.getBoundingClientRect().bottom <= q('.rg-last .verdict').getBoundingClientRect().top + 1 && a5.getBoundingClientRect().bottom <= q('.rg-last .btn.more').getBoundingClientRect().top, '');
    ok('2. W11-D: no chip and no count of things to check', !/TO CHECK|THINGS|LOOK AT/i.test(txt('.rig')) && !q('.rg-last .chip'), txt('.rg-last'));
  }
  look('last five', false);
  await use('ready', 'perf-lime', null, () => { window.__fx['perf-lime'].recent = { n: 1, avg: 104.1, low: 78.2 }; });
  ok('2. W12-E one race held: no LAST row (LAST RACE says it already)', !q('.rg-last .l5k') && !q('.rg-last .l5'), txt('.rg-last'));
  await use('ready', 'perf-lime', null, () => { window.__fx['perf-lime'].recent = { n: 4, avg: 101.5, low: null }; });
  ok('2. W12-E four races, no worst second known: LAST 4, 102 and the none dash', txt('.rg-last .l5k') === 'LAST 4' && txt('.rg-last .l5.avg') === '102' && txt('.rg-last .l5.low') === '–', txt('.rg-last'));
  await use('ready', 'perf-lime', null, () => { window.__fx['perf-lime'].recent = null; });
  ok('2. W12-E no race in the reports (recent null): no row', !q('.rg-last .l5k'), txt('.rg-last'));
  window.__fx['perf-lime'].recent = { n: 5, avg: 122.2, low: 96.8 };
  // W12-E: the sim is live and the UI app closed (a session is on): the UI dot is grey, not red; the headline stays RIG READY
  await use('iracing-open', null, null, () => { const ap = window.data.state.health.apps; ap.find(x => x.id === 'ui').state = 'off'; ap.find(x => x.id === 'sim').state = 'live'; });
  ok('2. W12-E sim live + UI off: RIG READY, the UI dot grey (tone none, not red)', /RIG READY/.test(txt('.rg-ready')) && q('.rg-seven .sv[data-id="ui"]').classList.contains('none') && getComputedStyle(q('.rg-seven .sv[data-id="ui"] .dot')).backgroundColor !== RED, txt('.rg-ready') + ' ' + q('.rg-seven .sv[data-id="ui"]').className);
  ok('2. W12-E seven() pure: UI none while the sim is live, starting or loading; red when the sim is off', ['live', 'starting', 'loading'].every(s => M.seven({ apps: [{ id: 'ui', state: 'off' }, { id: 'sim', state: s }] })[0].tone === 'none') && M.seven({ apps: [{ id: 'ui', state: 'off' }, { id: 'sim', state: 'off' }] })[0].tone === 'bad', '');
  await use('ready', 'perf-processing');
  ok('2. "still being processed": "READING", no numbers, no older verdict', txt('.rg-last .line') === 'READING' && !q('.rg-last .nums') && !/processed/.test(txt('.rig')), txt('.rg-last'));
  await use('ready', 'fail');
  ok('2. /perf failing: "NOT READ"', txt('.rg-last .line') === 'NOT READ', txt('.rg-last'));

  // ---------------- 3. NIGHT CHECK and QUIET PC ----------------
  await use('quiet-on');
  ok('3. night check ok: "NIGHT CHECK" + "03:00 · OK" in green (no sentence)', txt('.rg-night .k') === 'NIGHT CHECK' && txt('.rg-night .val') === '03:00 · OK' && getComputedStyle(q('.rg-night .w')).color === GREEN && !/Rig check|all good/.test(txt('.rig')), txt('.rg-night'));
  ok('3. P2 (item 20) 03:00 in --ink, only OK in --gain, and no dot', getComputedStyle(q('.rg-night .tm')).color === INK && getComputedStyle(q('.rg-night .w')).color === GREEN && !q('.rg-night .dot'), q('.rg-night').innerHTML);
  ok('3. quiet on: "QUIET PC ● ON" and four items with green dots, no words', txt('.rg-quiet .qhead .k') === 'QUIET PC' && txt('.rg-quiet .qhead .val') === 'ON' && getComputedStyle(q('.rg-quiet .qhead .dot')).backgroundColor === GREEN && qa('.rg-quiet .it').length === 4 && qa('.rg-quiet .it .dot').every(d => getComputedStyle(d).backgroundColor === GREEN) && qa('.rg-quiet em').length === 0, txt('.rg-quiet'));
  ok('3. quiet on: the items read "WINDOWS UPDATE | SEARCH INDEXING | ONEDRIVE | SIM PRIORITY"', qa('.rg-quiet .it').map(txt).join(' | ') === 'WINDOWS UPDATE | SEARCH INDEXING | ONEDRIVE | SIM PRIORITY', qa('.rg-quiet .it').map(txt).join(' | '));
  ok('3. Quiet PC is a status, never a switch (irdash switches it by itself)', !q('.rg-quiet button') && !q('.rg-quiet .sw'));
  look('quiet on', false);
  window.__push({ quiet: Object.assign({}, window.__states['quiet-on'].quiet, { items: [{ id: 'update', name: 'Windows Update', state: 'running' }] }), nightly: null }); await sleep(50);
  ok('3. quiet on but Windows Update running: an amber dot and "RUNNING"; the nightly part gone: no night check', q('.rg-quiet .it .dot').classList.contains('amber') && txt('.rg-quiet .it em') === 'RUNNING' && q('.rg-night').hidden);
  await use('quiet-off');
  ok('3. quiet setup:false: nothing at all (no "not set up" note)', q('.rg-quiet').hidden && !/not set up/i.test(txt('.rig')));
  await use('night-fixed');
  ok('3. night check found 2 and fixed 2: "03:00 · 2 FIXED" in amber, the names "STREAM DECK · SPOTTER"', txt('.rg-night .val') === '03:00 · 2 FIXED' && getComputedStyle(q('.rg-night .w')).color === AMBER && getComputedStyle(q('.rg-night .tm')).color === INK && txt('.rg-night .names') === 'STREAM DECK · SPOTTER', txt('.rg-night'));
  await use('night-found');
  ok('3. night check found 1 it could not fix: "03:00 · 1 FOUND" in red, "DISK"', txt('.rg-night .val') === '03:00 · 1 FOUND' && getComputedStyle(q('.rg-night .w')).color === RED && txt('.rg-night .names') === 'DISK', txt('.rg-night'));
  await use('night-old');
  ok('3. an older irdash (the line only): "03:00 · SKIPPED" read from it', txt('.rg-night .val') === '03:00 · SKIPPED', txt('.rg-night'));

  // ---------------- 4. the AC ----------------
  await use('ready');
  // S1/I14: on the main screen the AC is one row: its status and one AC button; its controls are the AC's own screen
  ok('4. main screen: the AC row says "COOL · FAN AUTO" with one button, CHANGE (P4: it says what it does); POWER / TARGET / AUTO-COOL / PRESET not on it', txt(setRow('ac').querySelector('.val')) === 'COOL · FAN AUTO' && qa('.rg-acrow button').map(txt).join() === 'CHANGE' &&!qa('.rg-ac .rg-set').some(vis) && q('.rg-acview').hidden, txt(q('.rg-acrow')));
  look('ready', false);
  q('.acopen').click(); await sleep(60);
  ok('4. AC pressed: the AC screen (AC, BACK), RIG\'s main screen hidden, nothing sent, the first control focused', !q('.rg-acview').hidden && q('.rg-main').hidden && txt(q('.rg-acview .thead .ttl')) === 'AC' && txt(q('.rg-acview .thead .btn')) === 'BACK' && doReq().length === 0 && document.activeElement === q('.rg-ac .sw .seg.on'), txt(q('.rg-acview .thead')));
  look('AC screen', false);
  // P3 (findings-pass-3 item 12): the title row is AC (the screen's title, RIG READY steps aside) with BACK at that row's right margin
  { const th = q('.rg-acview .thead').getBoundingClientRect(), bk = q('.rg-acview .thead .btn').getBoundingClientRect(), tt = q('.rg-acview .thead .ttl');
    ok('4. P3 AC screen: the title is AC (title size), RIG READY is not shown, BACK sits at the right margin of the title row (1856 px)',
      !vis(q('.rg-ready')) && getComputedStyle(tt).fontSize === getComputedStyle(q('.rg-ready .say')).fontSize && Math.abs(bk.right - 1856) <= 2 && bk.top >= th.top - 1 && bk.bottom <= th.bottom + 1,
      'ready ' + vis(q('.rg-ready')) + ' back ' + Math.round(bk.left) + '-' + Math.round(bk.right) + ' title ' + getComputedStyle(tt).fontSize); }
  ok('4. AC screen: 7 tab stops, BACK then the AC\'s own six (PRESET is one switch: its current side)', stops().map(txt).join(',') === 'BACK,ON,−,+,ON,COMFORT', stops().map(txt).join(','));
  ok('4. P3 AC: the rows POWER, TARGET, AUTO-COOL, PRESET in that order; the label AC is said once (the title), not again as a row', qa('.rg-ac .rg-set').map(r => r.dataset.row).join() === 'power,target,auto,preset' && qa('.rg-ac .rg-set .k').map(txt).join() === 'POWER,TARGET,AUTO-COOL,PRESET' && qa('.rg-acview *').filter(e => vis(e) && txt(e) === 'AC').length === 1, qa('.rg-ac .rg-set .k').map(txt).join());
  ok('4. AC is a STATUS "COOL · FAN AUTO" beside the title (not a button); no cycling MODE or FAN button on the page', txt(q('.rg-acview .thead .acst')) === 'COOL · FAN AUTO' && txt(setRow('ac').querySelector('.val')) === 'COOL · FAN AUTO' && !q('.rg-acview .thead .acst button') && !q('button[data-c="acmode"]') && !q('button[data-c="acfan"]'), txt(q('.rg-acview .thead')));
  ok('4. POWER and AUTO-COOL are switches, ON lit (ink fill, dark text), OFF not', ['power', 'auto'].every(id => { const s = setRow(id).querySelector('.sw'), on = s.querySelector('.seg.on'); return s && on && txt(on) === 'ON' && getComputedStyle(on).backgroundColor === INK && [...s.children].map(txt).join('|') === 'ON|OFF'; }), txt(setRow('power')) + ' / ' + txt(setRow('auto')));
  ok('4. TARGET is a stepper: [−] 72°F [+] with ROOM 75°F', qa('.rg-set[data-row="target"] .btn').map(txt).join() === '−,+' && txt(setRow('target').querySelector('.temp')) === '72°F' && txt(setRow('target').querySelector('.room')) === 'ROOM 75°F', txt(setRow('target')));
  ok('4. P3 PRESET: one switch MAX COOL | COMFORT | QUIET, the one the AC is on (cool, 72°F, fan auto = COMFORT) drawn selected in the SWITCH look',
    [...setRow('preset').querySelectorAll('.sw .seg')].map(txt).join() === 'MAX COOL,COMFORT,QUIET' && txt(setRow('preset').querySelector('.seg.on')) === 'COMFORT' && getComputedStyle(setRow('preset').querySelector('.seg.on')).backgroundColor === INK && !setRow('preset').querySelector('.btn.act'), txt(setRow('preset')));
  ok('4. P3 acPreset: MAX COOL 64°F fan high, COMFORT 72°F fan auto, QUIET 72°F fan low; anything else (or off, or not cool) is none',
    M.acPreset({ on: true, mode: 2, target_f: 64, fan: 80 }) === 'max' && M.acPreset({ on: true, mode: 2, target_f: 73, fan: 102 }) === 'comfort' && M.acPreset({ on: true, mode: 2, target_c: 22.5, fan: 40 }) === 'quiet' &&
    M.acPreset({ on: true, mode: 2, target_f: 70, fan: 102 }) === '' && M.acPreset({ on: true, mode: 2, target_f: 72, fan: 60 }) === '' && M.acPreset({ on: false, mode: 2, target_f: 72, fan: 102 }) === '' && M.acPreset({ on: true, mode: 1, target_f: 72, fan: 102 }) === '' && M.acPreset(null) === '');
  const seg = (row, label) => [...setRow(row).querySelectorAll('.seg')].find(b => txt(b) === label);
  seg('power', 'ON').click(); seg('auto', 'ON').click(); seg('preset', 'COMFORT').click(); await sleep(80);
  ok('4. pressing the side a switch is already on sends nothing (COMFORT, the preset it is on, included)', doReq().length === 0, doReq().join(' '));
  const presses = [() => seg('power', 'OFF'), () => qa('.rg-set[data-row="target"] .btn')[0], () => qa('.rg-set[data-row="target"] .btn')[1], () => seg('auto', 'OFF'), () => seg('preset', 'MAX COOL'), () => seg('preset', 'QUIET')];
  for (const p of presses) { const b = p(); b.click(); b.click(); await sleep(80); }
  const want = ['/api/do?c=acpower', '/api/do?c=actemp&a=-1', '/api/do?c=actemp&a=%2B1', '/api/do?c=acauto', '/api/do?c=acpreset&a=max', '/api/do?c=acpreset&a=quiet'];
  ok('4. every AC control sends its own command once, the deck\'s /api/do (a double press is one)', JSON.stringify(doReq()) === JSON.stringify(want), doReq().join(' '));
  ok('4. the answer: the AC status says "SENT"', txt(setRow('ac').querySelector('.val')) === 'SENT', txt(setRow('ac')));
  window.__push({ ac: Object.assign({}, window.__states.ready.ac, { busy: true }) }); await sleep(50);
  ok('4. the AC part says busy: "SENDING"', txt(setRow('ac').querySelector('.val')) === 'SENDING');
  window.__push({ ac: Object.assign({}, window.__states.ready.ac, { busy: false, mode: 1, on: false, auto: false }) }); await sleep(50);
  ok('4. then the AC\'s own state: off reads "OFF", POWER and AUTO-COOL switch to OFF', txt(setRow('ac').querySelector('.val')) === 'OFF' && txt(setRow('power').querySelector('.seg.on')) === 'OFF' && txt(setRow('auto').querySelector('.seg.on')) === 'OFF', txt(q('.rg-ac')));
  window.__push({ ac: Object.assign({}, window.__states.ready.ac, { mode: 1 }) }); await sleep(50);
  ok('4. on in auto mode: "AUTO · FAN AUTO"', txt(setRow('ac').querySelector('.val')) === 'AUTO · FAN AUTO');
  { const e = new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }); document.dispatchEvent(e);
    await sleep(50);
    ok('4. Esc on the AC screen: back to RIG\'s main screen, the AC button focused; the shell\'s Esc is stopped (the page used it)', q('.rg-acview').hidden && !q('.rg-main').hidden && e.defaultPrevented && document.activeElement === q('.acopen'), String(e.defaultPrevented)); }
  q('.acopen').click(); await sleep(50); q('.rg-acview .thead .btn').click(); await sleep(50);
  ok('4. BACK on the AC screen: RIG\'s main screen, the AC button focused, nothing sent', q('.rg-acview').hidden && !q('.rg-main').hidden && document.activeElement === q('.acopen'), doReq().join(' '));
  await use('ac-off');
  ok('4. AC not connected: one status "NOT CONNECTED" in grey, no POWER / TARGET / AUTO-COOL / PRESET, no button (no AC button either)', txt(setRow('ac').querySelector('.val')) === 'NOT CONNECTED' && qa('.rg-ac .rg-set').length === 0 && !q('.rg-ac button') && !q('.acopen'), txt(q('.rg-ac')));
  look('AC not connected', false);

  // ---------------- 5. START-UP SOUND, MIC, DISK, YOUTUBE ----------------
  await use('ready');
  const sOn = () => seg('sound', 'ON'), sOff = () => seg('sound', 'OFF');
  ok('5. START-UP SOUND: a switch, ON lit (ink), OFF not', sOn().classList.contains('on') && getComputedStyle(sOn()).backgroundColor === INK && !sOff().classList.contains('on') && sOn().getAttribute('aria-checked') === 'true');
  ok('5. MIC: the device name (P2: short, Arctis 7P+), then "DEFAULT" as a grey label (no dot), NEXT MIC beside it', txt(setRow('mic').querySelector('.mic')) === 'Arctis 7P+' && txt(setRow('mic').querySelector('.tag')) === 'DEFAULT' && !setRow('mic').querySelector('.dot') && txt(setRow('mic').querySelector('.btn')) === 'NEXT MIC', txt(setRow('mic')));
  // W13-V1: the VOICE row under MIC, a status with no button: irdash's word, KEY NEEDED amber, OFF dim, an older irdash the one dash
  {
    const vr = () => setRow('voice'), vv = () => vr() ? vr().querySelector('.val') : null;
    const rows = qa('.rg-sw .rg-set').map(r => r.dataset.row).join(',');
    ok('5. VOICE: a row right under MIC, PHONE under it (' + rows + ')', rows === 'sound,mic,voice,phone', rows);
    // W34-C: the PHONE row: where the phone finds the PC and how many are paired, a status with no button
    const pr = () => setRow('phone');
    ok('5. PHONE: label PHONE, 192.168.7.13 · 2 PAIRED in ink, no button', pr() && txt(pr().querySelector('.k')) === 'PHONE' && txt(pr().querySelector('.val')) === '192.168.7.13 · 2 PAIRED' && getComputedStyle(pr().querySelector('.val')).color === INK && !pr().querySelector('button'), pr() ? txt(pr()) : 'no row');
    const pt = M.phoneText;
    ok('5. phoneText: OFF before the permission, NO HOME WI-FI without an address (amber), an older irdash the one dash, 0 PAIRED', pt({ phone: { allowed: false } }).word === 'OFF' && pt({ phone: { allowed: true, ip: '' } }).word === 'NO HOME WI-FI' && pt({ phone: { allowed: true, ip: '' } }).tone === ' amber' && pt({}).word === '–' && pt(null).word === '–' && pt({ phone: { allowed: true, ip: '10.0.0.5', paired: 0 } }).word === '10.0.0.5 · 0 PAIRED');
    ok('5. VOICE: label VOICE, no button, an older irdash (no word) shows the one dash', vr() && txt(vr().querySelector('.k')) === 'VOICE' && !vr().querySelector('button') && txt(vv()) === '–', vr() ? txt(vr()) : 'no row');
    const words = [];
    for (const w of ['OPENAI', 'GEMINI', 'KEY NEEDED', 'OFF']) {
      window.__push({ settings: Object.assign({}, window.__server.settings, { voice: w }) }); await sleep(60);
      words.push([txt(vv()), getComputedStyle(vv()).color]);
    }
    ok('5. VOICE: OPENAI and GEMINI in ink', words[0][0] === 'OPENAI' && words[1][0] === 'GEMINI' && words[0][1] === INK && words[1][1] === INK, JSON.stringify(words));
    ok('5. VOICE: KEY NEEDED in amber (a wait, not a red fault)', words[2][0] === 'KEY NEEDED' && words[2][1] === AMBER, JSON.stringify(words[2]));
    ok('5. VOICE: OFF dimmed (not ink, not red)', words[3][0] === 'OFF' && words[3][1] !== INK && words[3][1] !== RED, JSON.stringify(words[3]));
    ok('5. VOICE: nothing pressed by showing it', doReq().length === 0, doReq().join(' '));
    const vt = M.voiceText;
    ok('5. voiceText: lowercase from irdash is shown in caps, nothing = the one dash', vt({ voice: 'openai' }).word === 'OPENAI' && vt(null).word === '–' && vt({}).word === '–');
    // W25-C: the SAY line, dim, beside the word: his newest track in its own case, the rest caps; no track yet = the first three phrases
    {
      const sv = () => vr().querySelector('.say'), base = Object.assign({}, window.__server.settings, { voice: 'OPENAI' });
      window.__push({ settings: Object.assign({}, base, { voiceTrack: '' }) }); await sleep(60);
      ok('5. VOICE: SAY line without a drive yet: SAY · GET OUT · VOLUME UP', sv() && txt(sv()) === 'SAY · GET OUT · VOLUME UP', sv() ? txt(sv()) : 'no line');
      window.__push({ settings: Object.assign({}, base, { voiceTrack: 'Road America' }) }); await sleep(60);
      ok('5. VOICE: SAY line with his newest track in its own case (W38-A: sayText has it; the row shows the longest whole form that fits)', M.sayText(Object.assign({}, base, { voiceTrack: 'Road America' })) === 'SAY · GET OUT · VOLUME UP · PRACTICE AT Road America' && M.sayForms(Object.assign({}, base, { voiceTrack: 'Road America' }))[0] === 'SAY · GET OUT · VOLUME UP · PRACTICE AT Road America' && txt(sv()) !== '' && 'SAY · GET OUT · VOLUME UP · PRACTICE AT Road America'.startsWith(txt(sv())), txt(sv()));
      ok('5. VOICE: the SAY line is dim (ink-3, not ink), no sentence, no em dash, text-transform none (the name keeps its case)', getComputedStyle(sv()).color !== INK && getComputedStyle(sv()).textTransform === 'none' && !/—|[.!?]/.test(txt(sv())), getComputedStyle(sv()).color);
      ok('5. VOICE: the word is still first and the SAY line adds no button', txt(vv()) === 'OPENAI' && !vr().querySelector('button') && vr().querySelector('.val').nextElementSibling === sv());
      window.__push({ settings: Object.assign({}, base, { voice: 'KEY NEEDED', voiceKeyFile: false, voiceTrack: 'Road America' }) }); await sleep(60);
      ok('5. VOICE: next to PASTE KEY the SAY line stays, the button stays at the right end', !!sv() && !!vr().querySelector('.btn.pastekey') && vr().querySelector('.btn.pastekey').getBoundingClientRect().left > sv().getBoundingClientRect().right - 1);
      // W38-A: wide and narrow rows: the line is one of the three whole forms (or hidden), never a cut word or an ellipsis
      {
        const forms = ['SAY · GET OUT · VOLUME UP · PRACTICE AT Road America', 'SAY · GET OUT · VOLUME UP', 'SAY · GET OUT'], clean = t => t === '' || forms.includes(t);
        const seen = [];
        for (const w of [1500, 900, 700, 600, 500, 420, 340, 260, 120]) {
          vr().style.width = w + 'px'; window.dispatchEvent(new Event('resize')); await sleep(40);
          const t = txt(sv()), fits = sv().scrollWidth <= sv().clientWidth;
          seen.push(w + ':' + (sv().hidden ? 'hidden' : t.length));
          if (!(clean(t) && fits && !/…|\.\.\./.test(t) && (!sv().hidden || t === ''))) { ok('5. W38-A: SAY line whole at row width ' + w, false, t + ' fits=' + fits); break; }
        }
        vr().style.width = '1500px'; window.dispatchEvent(new Event('resize')); await sleep(40);
        const wide = txt(sv()); vr().style.width = '420px'; window.dispatchEvent(new Event('resize')); await sleep(40);
        const narrow = txt(sv()), nh = sv().hidden;
        vr().style.width = '';
        ok('5. W38-A: SAY line is always a whole form (or hidden), never cut or an ellipsis; wide shows the full line, narrow a shorter one', wide === forms[0] && (nh || (narrow.length < wide.length && forms.includes(narrow))), seen.join(' ') + ' / ' + wide + ' / ' + narrow);
        ok('5. W38-A: the PASTE KEY button stays on the row at any width', !!vr().querySelector('.btn.pastekey'));
        // W38-B: at the real 1920 px page, once the fonts are in and a frame ran: the span does not overflow and its text is exactly one form
        {
          await Promise.race([document.fonts.ready, sleep(1500)]); await sleep(150);
          const chk = () => { const t = txt(sv()); return (t === '' && sv().hidden) || (forms.includes(t) && sv().scrollWidth <= sv().clientWidth && vr().scrollWidth <= vr().clientWidth); };
          ok('5. W38-B: at 1920 px with the fonts loaded the SAY line does not overflow and is exactly one of the three forms (' + innerWidth + ' px)', innerWidth === 1920 && chk(), txt(sv()) + ' ' + sv().scrollWidth + '/' + sv().clientWidth);
          window.__push({ settings: Object.assign({}, base, { voice: 'OPENAI', voiceTrack: 'Road America' }) }); await sleep(60);
          ok('5. W38-B: after a state change (word and button change) it still fits as a whole form', chk(), txt(sv()) + ' ' + sv().scrollWidth + '/' + sv().clientWidth);
          window.__push({ settings: Object.assign({}, base, { voice: 'KEY NEEDED', voiceKeyFile: false, voiceTrack: 'Road America' }) }); await sleep(60);
          vr().style.width = '420px'; window.dispatchEvent(new Event('resize')); await sleep(40);
          ok('5. W38-B: narrow row, same rule: a whole form or hidden, never overflowing', chk(), txt(sv()) + ' ' + sv().scrollWidth + '/' + sv().clientWidth);
          vr().style.width = ''; window.dispatchEvent(new Event('resize')); await sleep(40);
          // W42-A: the row overflows by itself (a stand-in for a long word, chip or button) while the span fits: the shortest form stays
          {
            const junk = document.createElement('span'); junk.style.cssText = 'position:absolute;left:3000px;top:0;width:10px;height:1px'; vr().style.position = 'relative'; vr().appendChild(junk);
            window.dispatchEvent(new Event('resize')); await sleep(60);
            const t = txt(sv()), rowOver = vr().scrollWidth > vr().clientWidth;
            ok('5. W42-A: a row that overflows by itself, the span fitting: the shortest SAY form stays (not hidden)', rowOver && !sv().hidden && t === forms[2] && sv().scrollWidth <= sv().clientWidth, t + ' hidden=' + sv().hidden + ' rowOver=' + rowOver);
            junk.remove(); vr().style.position = ''; window.dispatchEvent(new Event('resize')); await sleep(60);
            ok('5. W42-A: and when the overflow is gone the line is still a whole form', !sv().hidden && forms.includes(txt(sv())), txt(sv()));
          }
        }
        window.dispatchEvent(new Event('resize')); await sleep(40);
      }
      ok('5. sayText: the track alone, trimmed; nothing = the three phrases', M.sayText({ voiceTrack: ' Spa ' }) === 'SAY · GET OUT · VOLUME UP · PRACTICE AT Spa' && M.sayText(null) === 'SAY · GET OUT · VOLUME UP');
    }
    window.__push({ settings: JSON.parse(JSON.stringify(window.__server.settings)) }); await sleep(60);
  }
  // W22-B: TEST MIC on the MIC row; irdash opens the mic for 2 s (here the fixture's window.__testmic answer) and the say shows 6 s
  {
    const tb = () => setRow('mic').querySelector('.btn.testmic'), sy = () => setRow('mic').querySelector('.micsay'), nb = () => setRow('mic').querySelector('.btn:not(.testmic)');
    ok('5. TEST MIC: on the MIC row after NEXT MIC, in NEXT MIC\'s look (outlined action, same height and type size)', !!tb() && txt(tb()) === 'TEST MIC' && tb().matches('.btn.act') && tb().getBoundingClientRect().height === nb().getBoundingClientRect().height && getComputedStyle(tb()).fontSize === getComputedStyle(nb()).fontSize && !sy());
    for (const [code, say, good] of [[200, 'MIC OK · 34 %', true], [409, 'MIC · TOO QUIET · 1 %', false], [409, 'VOICE · NO MIC', false], [409, 'NOT NOW · SESSION ON', false], [409, 'BUSY · TRY AGAIN', false]]) {
      window.__testmic = { code, say }; window.__req.length = 0;
      tb().click(); await sleep(150);
      ok('5. TEST MIC answered "' + say + '": one /api/do?c=talk&a=testmic, the say beside the button (' + (good ? 'plain' : 'red') + '), NEXT MIC and the mic name still there', doReq().join() === '/api/do?c=talk&a=testmic' && !!sy() && vis(sy()) && txt(sy()) === say && sy().matches('.status-chip') && sy().matches('.c-bad') === !good && !!tb() && !!setRow('mic').querySelector('.mic'), doReq().join(' ') + ' / ' + txt(setRow('mic')));
    }
    const an = getComputedStyle(sy());
    ok('5. ... the say goes after 6 s by the CSS animation (rig-gone, delay ' + an.animationDelay + '), no timer in rig.js', an.animationName === 'rig-gone' && Math.abs(parseFloat(an.animationDelay) - 6) < 0.3, an.animationName + ' ' + an.animationDelay);
    const anim = sy().getAnimations()[0];
    if (anim) anim.currentTime = 5900;
    const at59 = vis(sy());
    if (anim) anim.currentTime = 6100;
    ok('5. ... still there at 5.9 s, gone at 6.1 s, the button stays', !!anim && at59 && !vis(sy()) && !!tb() && vis(tb()), anim ? at59 + '' : 'no animation');
    window.__testmic = null; window.__req.length = 0;
    window.__push({ settings: JSON.parse(JSON.stringify(window.__server.settings)) }); await sleep(6300);
    window.__push({ settings: JSON.parse(JSON.stringify(window.__server.settings)) }); await sleep(60);
    ok('5. ... a redraw after the 6 s leaves the say out', !sy(), txt(setRow('mic')));
  }  // W14-B: PASTE KEY on the VOICE row (only while KEY NEEDED); irdash reads the PC's clipboard (here the fixture's window.__clip)
  {
    const vr = () => setRow('voice'), pk = () => vr().querySelector('.btn.pastekey'), nk = () => vr().querySelector('.nokey');
    const S0 = JSON.parse(JSON.stringify(window.__server.settings));
    const need = async () => { window.__server.settings = Object.assign(JSON.parse(JSON.stringify(S0)), { voice: 'KEY NEEDED', voiceKeyFile: false }); window.__push({ settings: JSON.parse(JSON.stringify(window.__server.settings)) }); await sleep(60); };
    const shownFor = [];
    for (const w of ['OPENAI', 'GEMINI', 'OFF', '']) { window.__push({ settings: Object.assign({}, S0, { voice: w }) }); await sleep(40); shownFor.push(w + ':' + !!pk()); }
    ok('5. PASTE KEY: no button for OPENAI, GEMINI, OFF or an older irdash', shownFor.every(x => /:false$/.test(x)), shownFor.join(' '));
    await need();
    const mb = setRow('mic').querySelector('.btn');
    ok('5. PASTE KEY: shown while the word is KEY NEEDED, after the word, in NEXT MIC\'s look (outlined action, same height and type size)', !!pk() && vis(pk()) && txt(pk()) === 'PASTE KEY' && pk().matches('.btn.act') &&
      pk().getBoundingClientRect().height === mb.getBoundingClientRect().height && getComputedStyle(pk()).fontSize === getComputedStyle(mb).fontSize &&
      txt(vr().querySelector('.val')) === 'KEY NEEDED', pk() ? txt(vr()) + ' ' + pk().className : txt(vr()));
    ok('5. pasteKeyShown: KEY NEEDED without a key file only', M.pasteKeyShown({ voice: 'KEY NEEDED' }) && !M.pasteKeyShown({ voice: 'KEY NEEDED', voiceKeyFile: true }) && !M.pasteKeyShown({ voice: 'OPENAI', voiceKeyFile: true }) && !M.pasteKeyShown(null));
    for (const clip of ['Please paste your key here, thanks', '']) {
      window.__req.length = 0; window.__clip = clip;
      pk().click(); await sleep(150);
      ok('5. PASTE KEY with ' + (clip ? 'a sentence' : 'nothing') + ' on the clipboard: one /api/do?c=voicekey&a=paste', doReq().join() === '/api/do?c=voicekey&a=paste', doReq().join(' '));
      ok('5. ... NO KEY ON CLIPBOARD as a red chip beside KEY NEEDED, the button still there', !!nk() && vis(nk()) && txt(nk()) === 'NO KEY ON CLIPBOARD' && nk().matches('.status-chip.c-bad') && !/rgba\(0, 0, 0, 0\)|transparent/.test(getComputedStyle(nk()).backgroundColor) && txt(vr().querySelector('.val')) === 'KEY NEEDED' && !!pk(), txt(vr()));
    }
    look('VOICE KEY NEEDED with NO KEY ON CLIPBOARD', false);
    const an = getComputedStyle(nk());
    ok('5. ... the word goes after 6 s by a CSS animation (no timer in rig.js): rig-gone, delay ' + an.animationDelay, an.animationName === 'rig-gone' && Math.abs(parseFloat(an.animationDelay) - 6) < 0.3, an.animationName + ' ' + an.animationDelay);
    // headless Chrome renders no frames here, so the animation's clock is moved by hand: still shown at 5.9 s, gone at 6.1 s
    const anim = nk().getAnimations()[0];
    if (anim) anim.currentTime = 5900;
    const at59 = vis(nk());
    if (anim) anim.currentTime = 6100;
    ok('5. ... still there at 5.9 s; at 6.1 s NO KEY ON CLIPBOARD is gone, KEY NEEDED and PASTE KEY stay', !!anim && at59 && !vis(nk()) && txt(vr().querySelector('.val')) === 'KEY NEEDED' && !!pk() && vis(pk()), anim ? at59 + ' ' + getComputedStyle(nk()).visibility : 'no animation');
    await sleep(6300);
    window.__push({ settings: JSON.parse(JSON.stringify(window.__server.settings)) }); await sleep(60);
    ok('5. ... a redraw after the 6 s leaves the word out', !nk(), txt(vr()));
    const SK = 'sk-proj-TESTONLY0123456789abcdefXYZ', AI = 'AIzaSyTESTONLY0123456789abcdefghijk';
    for (const [key, word] of [[SK, 'OPENAI'], [AI, 'GEMINI']]) {
      await need(); window.__req.length = 0; window.__clip = '  ' + key + '\n';
      pk().click(); await sleep(150);
      ok('5. PASTE KEY with ' + (word === 'OPENAI' ? 'an sk-' : 'an AIza') + ' key on the clipboard: one press, the row says ' + word + ' at once, the button and any red word gone',
        doReq().join() === '/api/do?c=voicekey&a=paste' && txt(vr().querySelector('.val')) === word && getComputedStyle(vr().querySelector('.val')).color === INK && !pk() && !nk(), doReq().join(' ') + ' / ' + txt(vr()));
      ok('5. ... the key is nowhere on the page', document.getElementById('page').innerHTML.indexOf('TESTONLY') < 0);
    }
    window.__clip = ''; window.__req.length = 0; window.__server.settings = S0; window.__push({ settings: JSON.parse(JSON.stringify(S0)) }); await sleep(60);
  }
  sOff().click(); await sleep(150);
  ok('5. OFF: /api/do?c=startupsound&a=off once; read back: OFF lit, no sentence', doReq().join() === '/api/do?c=startupsound&a=off' && sOff().classList.contains('on') && !sOn().classList.contains('on') && !/Start-up sound off/.test(txt('.rig')), doReq().join(' ') + ' / ' + txt(setRow('sound')));
  const next = async () => { setRow('mic').querySelector('.btn').click(); await sleep(150); return txt(setRow('mic').querySelector('.mic')) + (setRow('mic').querySelector('.tag') ? ' ' + txt(setRow('mic').querySelector('.tag')) : ''); };
  const m1 = await next(), m2 = await next(), m3 = await next();
  ok('5. NEXT MIC: Headset, then the Realtek mic, then round to Windows\' default (P2: short names)', m1 === 'Arctis 7P+' && m2 === 'Realtek USB2.0 Audio' && m3 === 'Arctis 7P+ DEFAULT', [m1, m2, m3].join(' | '));
  // P2 (findings-live-2 item 10): a long Windows name is shortened to 24 characters; the right column stays inside the 64 px margin
  window.__push({ settings: Object.assign({}, window.__server.settings, { mic: 'Headset (Peter\'s AirPods Max Hands-Free)', mics: [{ name: 'Headset (Peter\'s AirPods Max Hands-Free)', default: false }] }) }); await sleep(80);
  ok('5. P2 a long mic name: "Headset (Peter\'s AirPods Max Hands-Free)" shows as AirPods Max', txt(setRow('mic').querySelector('.mic')) === 'AirPods Max', txt(setRow('mic')));
  const shorts = ['Microphone (Realtek(R) High Definition Audio Device With Extra Words)', 'Speakers (Steinberg UR22mkII)', 'Hands-Free', 'Headset Earphone (Logitech G PRO X Wireless Gaming Headset)'].map(M.micShort);
  ok('5. P2 micShort: every name 24 characters at most, cut at a word, never empty (' + shorts.join(' | ') + ')', shorts.every(s => s.length > 0 && s.length <= 24 && s === s.trim()) && shorts[1] === 'Steinberg UR22mkII', shorts.join(' | '));
  const rightEdge = Math.max(...[...document.querySelectorAll('.rig .rg-right *')].filter(vis).map(e => e.getBoundingClientRect().right));
  ok('5. P2 the right column ends inside the margin (at most 1856 px: NEXT MIC, EMPTY TRASH and the rules)', rightEdge <= 1856 + 1 && getComputedStyle(q('.rg-main')).gridTemplateColumns.split(' ').length === 2, rightEdge + ' / ' + getComputedStyle(q('.rg-main')).gridTemplateColumns);
  ok('5. each NEXT MIC is one /api/do?c=mic&a=next', doReq().filter(u => u === '/api/do?c=mic&a=next').length === 3, doReq().join(' '));
  window.__push({ settings: Object.assign({}, window.__server.settings, { mic: 'Old USB mic' }) }); await sleep(50);
  ok('5. a chosen mic that is not plugged in says so in red', txt(setRow('mic').querySelector('.mic')) === 'Old USB mic' && txt(setRow('mic').querySelector('.tag.bad')) === 'NOT PLUGGED IN', txt(setRow('mic')));

  // DISK (decision 8: moved from RACES)
  await use('ready');
  ok('5. DISK: a status "236 GB FREE · 6 GB TRASH" and the action EMPTY TRASH', txt(setRow('disk').querySelector('.val')) === '236 GB FREE · 6 GB TRASH' && txt(setRow('disk').querySelector('.btn')) === 'EMPTY TRASH', txt(setRow('disk')));
  setRow('disk').querySelector('.btn').click(); await sleep(50);
  ok('5. EMPTY TRASH asks once: "EMPTY 6 GB" (red outline) and CANCEL, CANCEL focused, nothing asked yet', qa('.rg-set[data-row="disk"] .btn').map(txt).join() === 'EMPTY 6 GB,CANCEL' && q('.rg-disk .danger') && document.activeElement === q('.rg-disk .cancel') && doReq().length === 0, qa('.rg-set[data-row="disk"] .btn').map(txt).join() + ' ' + doReq().join(' '));
  q('.rg-disk .cancel').click(); await sleep(50);
  ok('5. CANCEL: back to EMPTY TRASH, nothing sent', txt(setRow('disk').querySelector('.btn')) === 'EMPTY TRASH' && doReq().length === 0);
  window.__req.length = 0;
  setRow('disk').querySelector('.btn').click(); await sleep(50); q('.rg-disk .danger').click(); q('.rg-disk .danger') && q('.rg-disk .danger').click(); await sleep(200);
  ok('5. EMPTY 6 GB: /api/do?c=raceempty once (RACES\' own press), then /api/library read again: "243 GB FREE", no EMPTY TRASH, "EMPTYING"', doReq().join() === '/api/do?c=raceempty' && window.__req.filter(u => u === '/api/library').length === 1 &&
    txt(setRow('disk').querySelector('.val')) === '243 GB FREE' && !setRow('disk').querySelector('.btn') && txt(setRow('disk').querySelector('.tag')) === 'EMPTYING', window.__req.join(' ') + ' / ' + txt(setRow('disk')));
  await use('ready', null, null, null, 'low');
  ok('5. low disk: the free figure in red, no trash: no EMPTY TRASH', txt(setRow('disk').querySelector('.val')) === '7 GB FREE' && getComputedStyle(setRow('disk').querySelector('.val')).color === RED && !setRow('disk').querySelector('.btn'), txt(setRow('disk')));
  await use('ready', null, null, null, 'fail');
  ok('5. /api/library failing: DISK "–", the YOUTUBE switch greyed with neither side lit, TITLES greyed', txt(setRow('disk').querySelector('.val')) === '–' && qa('.rg-set[data-row="youtube"] .seg').every(b => b.disabled && !b.classList.contains('on')) && setRow('youtube').querySelector('.btn').disabled, txt(setRow('youtube')));

  // YOUTUBE (decision 8: moved from RACES)
  await use('ready');
  ok('5. YOUTUBE: a switch PRIVATE│PUBLIC with PRIVATE lit, and TITLES', [...setRow('youtube').querySelector('.sw').children].map(txt).join('|') === 'PRIVATE|PUBLIC' && txt(setRow('youtube').querySelector('.seg.on')) === 'PRIVATE' && txt(setRow('youtube').querySelector('.btn.act')) === 'TITLES', txt(setRow('youtube')));
  window.__req.length = 0;
  seg('youtube', 'PRIVATE').click(); await sleep(50);
  ok('5. YOUTUBE: pressing PRIVATE (already on) sends nothing', doReq().length === 0);
  seg('youtube', 'PUBLIC').click(); seg('youtube', 'PUBLIC').click(); await sleep(200);
  ok('5. PUBLIC: /api/do?c=ytprivacy&a=public once (RACES\' own press), PUBLIC lit, /api/library read again', doReq().join() === '/api/do?c=ytprivacy&a=public' && txt(setRow('youtube').querySelector('.seg.on')) === 'PUBLIC' && window.__req.includes('/api/library'), window.__req.join(' '));
  setRow('youtube').querySelector('.btn.act').click(); await sleep(50);
  ok('5. TITLES: the titles screen, five looks, the one in use marked IN USE, BACK; the main screen hidden', !q('.rg-titles').hidden && q('.rg-main').hidden && qa('.rg-titles .pick').length === 5 && txt(q('.rg-titles .pick.on .use')) === 'IN USE' && /^Road Atlanta · Toyota GR86 · P8/.test(txt(q('.rg-titles .pick.on'))) && txt(q('.rg-titles .btn')) === 'BACK', txt(q('.rg-titles')));
  look('titles', false);
  ok('6. titles: at most 7 tab stops (5 looks + BACK)', stops().length === 6, stops().length);
  window.__req.length = 0;
  qa('.rg-titles .pick')[2].click(); await sleep(200);
  ok('5. a look pressed: /api/do?c=yttemplate&a=3 once, back on the main screen', doReq().join() === '/api/do?c=yttemplate&a=3' && q('.rg-titles').hidden && !q('.rg-main').hidden, doReq().join(' '));
  setRow('youtube').querySelector('.btn.act').click(); await sleep(50);
  ok('5. TITLES again: the third look is now IN USE; BACK returns without a press', /Toyota GR86 at Road Atlanta/.test(txt(q('.rg-titles .pick.on'))), txt(q('.rg-titles .pick.on')));
  window.__req.length = 0; q('.rg-titles .btn').click(); await sleep(50);
  ok('5. BACK: the main screen, nothing sent', q('.rg-titles').hidden && doReq().length === 0);

  // ---------------- 6. tab stops (ergonomics rule 24: at most 7; RIG holds more, see the card's report) ----------------
  await use('ready');
  {
    const S0k = JSON.parse(JSON.stringify(window.__server.settings));
    window.__push({ settings: Object.assign({}, S0k, { voice: 'OPENAI', voiceKeyFile: true }) }); await sleep(60);
    const withKey = stops().length;
    window.__push({ settings: Object.assign({}, S0k, { voice: 'KEY NEEDED', voiceKeyFile: false }) }); await sleep(60);
    const noKey = stops().map(b => txt(b));
    ok('6. W15-E tab stops of the main view: 8 with a key kept (W22-B: TEST MIC), 9 while PASTE KEY shows', withKey === 8 && noKey.length === 9 && noKey.indexOf('PASTE KEY') >= 0 && noKey.indexOf('TEST MIC') >= 0, withKey + ' / ' + noKey.join(','));
    window.__push({ settings: S0k }); await sleep(60);
  }
  const names = stops().map(b => txt(b));
  ok('6. all good: 8 tab stops (S1/I14: the AC controls are their own screen; W22-B: TEST MIC), in reading order (left column, then the right column top to bottom); each switch is one stop', names.join(',') === 'PC DETAIL,CHANGE,ON,NEXT MIC,TEST MIC,EMPTY TRASH,PRIVATE,TITLES', names.length + ': ' + names.join(','));
  await use('deck-down');
  ok('6. one fault: FIX is the first tab stop', stops()[0] === q('.fix'), stops().map(b => txt(b)).join(','));
  // the arrows move a switch (the ARIA radio group), one press
  await use('ready'); window.__req.length = 0;
  q('.acopen').click(); await sleep(50);
  const pOn = seg('power', 'ON'); pOn.focus(); pOn.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true })); await sleep(120);
  ok('6. an arrow on a switch picks the other side (one /api/do?c=acpower)', doReq().join() === '/api/do?c=acpower', doReq().join(' '));

  // ---------------- 7. offline, PC DETAIL, timers, unmount ----------------
  window.__unmount(); window.__use('deck-down'); window.__req.length = 0; window.data.online = false; window.__mount({}); await sleep(200);
  ok('7. offline at mount: greyed, every button off, nothing asked', q('.rig').classList.contains('stale') && qa('button').every(b => b.disabled) && window.__req.length === 0, window.__req.join(' '));
  qa('button').forEach(b => b.click()); q('.fix').disabled = false; q('.fix').click(); await sleep(100);
  ok('7. offline: presses send nothing', window.__req.length === 0, window.__req.join(' '));
  window.data.online = true; window.__emit('online', true); await sleep(150);
  ok('7. Paddock back: no longer greyed, /perf and /api/library asked', !q('.rig').classList.contains('stale') && window.__req.slice().sort().join() === '/api/library,/perf' && !q('.more').disabled, window.__req.join(' '));
  window.data.online = false; window.__emit('online', false); await sleep(50);
  ok('7. offline after: what was on screen stays, greyed (the 12 Nov numbers, the disk still there)', q('.rig').classList.contains('stale') && txt('.rg-last .low b') === '24' && /236 GB FREE/.test(txt(q('.rg-disk'))) && qa('.rig button').every(b => b.disabled));
  await use('ready');
  q('.more').click();
  ok('7. PC DETAIL: the shell is asked for RIG\'s screen "more"', JSON.stringify(window.__go) === '[["rig",{"screen":"more"}]]', JSON.stringify(window.__go));
  window.__unmount(); window.__mount({ screen: 'more' }); await sleep(100);
  const f = q('iframe.host');
  ok('7. PC DETAIL hosts the old Performance page in the shell\'s frame (v2/perf.html?embed=1)', !!f && f.getAttribute('src') === '../v2/perf.html?embed=1' && !!f.dataset.token, f ? f.getAttribute('src') : 'no frame');
  await use('ready'); await sleep(100);
  ok('7. no timers started by rig.js (W38-B: the one-shot frame after the fonts is not a timer)', window.__timers.filter(k => k !== 'requestAnimationFrame').length === 0, window.__timers.join(','));
  window.__unmount();
  const left = Object.keys(window.__ls).reduce((s, k) => s + window.__ls[k].length, 0);
  ok('7. unmount: no listener left (state, online, the perf and races lists)', left === 0, JSON.stringify(Object.keys(window.__ls).map(k => k + ':' + window.__ls[k].length)));
  window.__req.length = 0; window.__emit('list:perf'); window.__emit('list:races'); window.__emit('online', true); await sleep(150);
  ok('7. after unmount nothing is asked', window.__req.length === 0, window.__req.join(' '));

  // ---------------- 9. the helpers ----------------
  ok('9. place: 0.986 = start/finish, 0.5 = 50 % round the lap', M.place(0.986) === 'start/finish' && M.place(0.5) === '50 % round the lap');
  ok('9. nextMode / nextFan follow the deck\'s order and wrap', M.nextMode(2) === 'auto' && M.nextMode(4) === 'cool' && M.nextFan(102) === 'low' && M.nextFan(80) === 'auto');
  ok('9. verdict: a named cause "LIKELY: COACH DAVE DELTA"', (() => { const v = M.verdict({ worst: 23.7, freeze: { lap: 9, pct: 0.986, secs: 4 }, text: 'Lap 9, start/finish: the picture froze for 4 s (worst second 23.7 fps). Likely cause: Coach Dave Delta (3× its usual CPU).' }); return v.word === 'FROZE 4 S' && v.detail === 'LAP 9 · START/FINISH' && v.cause === 'LIKELY: COACH DAVE DELTA'; })());
  ok('9. verdict: the processor the limit = "CPU LIMIT" amber with "CPU 91%"; nothing known = null', (() => { const v = M.verdict({ verdict: 'cpu', gpu: 60, cpu: 91 }); return v.word === 'CPU LIMIT' && v.tone === 'amber' && v.detail === 'CPU 91%'; })() && M.verdict({ verdict: 'close' }) === null);
  ok('9. ready: deck down wins over spotter off, "+1"', (() => { const r = M.ready({ apps: [{ id: 'deck', state: 'down' }, { id: 'cc', state: 'off' }] }); return r.text === 'STREAM DECK OFF' && r.more === 1; })());
  ok('9. ready (G1): a wrong flag profile is a fault without FIX; the device apps left out are not a fault', (() => { const r = M.ready({ apps: [{ id: 'deck', state: 'ok' }, { id: 'simhub', state: 'profile', why: 'wrong profile' }] }); return r.kind === 'fault' && r.text === 'FLAG LIGHTS WRONG PROFILE' && r.fix === false; })() && M.ready({ apps: [{ id: 'deck', state: 'ok' }] }).kind === 'ready');
  // ---------------- W31-A: the Doctor's findings, the day on an old night, NO MIC, FIX ----------------
  await use('ready');
  const dI = (id, state, detail, x) => Object.assign({ id: id, name: 'A sentence', state: state, detail: detail || '', fix: '', done: '', ask: '' }, x || {});
  window.__push({ doctor: { running: false, items: [dI('telemetry', 'warn', 'not saving telemetry')] } }); await sleep(60);
  ok('W31-A a warn Doctor item is the fault line: TELEMETRY OFF in amber, an amber dot, no FIX (not fixable)', txt('.rg-ready .say') === 'TELEMETRY OFF' && getComputedStyle(q('.rg-ready .say')).color === AMBER && q('.rg-ready .dot').classList.contains('amber') && q('.fix').hidden, txt('.rg-ready'));
  window.__push({ doctor: { running: false, items: [dI('disk', 'bad', 'C: has 12 GB free; telemetry files take 3.0 GB'), dI('telemetry', 'warn', 'x')] } }); await sleep(60);
  ok('W31-A a bad item is red and first: DISK 12 GB +1, red dot, no FIX', txt('.rg-ready .say') === 'DISK 12 GB' && txt('.rg-ready .also') === '+1' && getComputedStyle(q('.rg-ready .say')).color === RED && q('.rg-ready .dot').classList.contains('bad') && q('.fix').hidden, txt('.rg-ready'));
  window.__push({ doctor: { running: false, items: [dI('voice', 'warn', 'KEY NEEDED')] } }); await sleep(60);
  ok('W31-A the voice finding: VOICE · KEY NEEDED', txt('.rg-ready .say') === 'VOICE · KEY NEEDED', txt('.rg-ready .say'));
  window.__push({ doctor: { running: false, ask: 'Overlays would not start: ask Claude', items: [dI('overlays_running', 'bad', '', { ask: 'Overlays would not start: ask Claude' })] } }); await sleep(60);
  ok('W31-A the Doctor\'s ask is a label, never a sentence: OVERLAYS WON\'T START, no FIX', txt('.rg-ready .say') === 'OVERLAYS WON\'T START' && q('.fix').hidden && !/claude/i.test(txt('.rig')), txt('.rg-ready .say'));
  window.__push({ doctor: { running: false, items: [dI('onedrive', 'warn', 'x')] } }); await sleep(60);
  ok('W31-A a fixable item (onedrive): FIX shown, the word FIX, a gold button', !q('.fix').hidden && q('.fix').textContent === 'FIX' && txt('.rg-ready .say') === 'ONEDRIVE', txt('.rg-ready'));
  window.__push({ doctor: { running: false, items: [dI('onedrive', 'warn', 'x', { fixable: false })] } }); await sleep(60);
  ok('W31-A the Doctor\'s fixable:false wins over the id list: no FIX', q('.fix').hidden);
  window.__push({ doctor: { running: false, items: [dI('onedrive', 'warn', 'x')] } }); await sleep(60);
  window.__req.length = 0; q('.fix').click(); await sleep(100);
  ok('W31-A FIX is the doctorfix route with the item id, once', doReq().join() === '/api/do?c=doctorfix&a=onedrive', doReq().join(' '));
  window.__push({ doctor: { running: false, items: [dI('onedrive', 'warn', 'x')] } }); await sleep(60);
  const fsay = () => q('.rg-ready .fixsay');
  ok('W31-A irdash\'s own say (FIXING) shows beside the FIX button after the press, in amber', !fsay().hidden && fsay().textContent === 'FIXING' && getComputedStyle(fsay()).color === AMBER, fsay().textContent);
  ok('W31-A the say leaves by a CSS clock after 6 s (rig.js has no timer)', getComputedStyle(fsay()).animationName === 'rig-gone' && getComputedStyle(fsay()).animationDelay === '6s', getComputedStyle(fsay()).animationDelay);
  window.__fixSay = 'WAITING · PC IN USE'; window.__push({ doctor: { running: false, items: [dI('onedrive', 'warn', 'x')] } }); await sleep(60);
  q('.fix').click(); await sleep(150); window.__push({ doctor: { running: false, items: [dI('onedrive', 'warn', 'x')] } }); await sleep(60);
  ok('W31-A a waiting say is shown as irdash sends it, never a label of ours: WAITING · PC IN USE', fsay().textContent === 'WAITING · PC IN USE', fsay().textContent);
  window.__fixSay = undefined;
  // W49 (findings-pass-39 item 2): the season is over: SCHEDULE OLD in amber with FIX (doctor.cs fixable); with no season PDF on the PC
  // the press answers NOT FIXED · NO PDF, shown as irdash sends it
  window.__push({ doctor: { running: false, items: [dI('schedule', 'warn', 'SCHEDULE OLD', { fixable: true })] } }); await sleep(60);
  ok('W49 the season is over: SCHEDULE OLD in amber, an amber dot, a gold FIX', txt('.rg-ready .say') === 'SCHEDULE OLD' && getComputedStyle(q('.rg-ready .say')).color === AMBER && q('.rg-ready .dot').classList.contains('amber') && !q('.fix').hidden && q('.fix').textContent === 'FIX', txt('.rg-ready'));
  window.__fixSay = 'NOT FIXED · NO PDF'; window.__req.length = 0; q('.fix').click(); await sleep(150);
  window.__push({ doctor: { running: false, items: [dI('schedule', 'warn', 'SCHEDULE OLD', { fixable: true })] } }); await sleep(60);
  ok('W49 FIX is doctorfix with the item id schedule, once; no PDF here: NOT FIXED · NO PDF beside it', doReq().join() === '/api/do?c=doctorfix&a=schedule' && fsay().textContent === 'NOT FIXED · NO PDF', doReq().join(' ') + ' / ' + fsay().textContent);
  window.__fixSay = undefined;
  window.__push({ doctor: { running: false, items: [] } }); await sleep(60);
  const old3 =new Date(Date.now() - 72 * 3600e3), dd = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'][old3.getDay()], p2 = x => String(x).padStart(2, '0');
  const oldAt = old3.getFullYear() + '-' + p2(old3.getMonth() + 1) + '-' + p2(old3.getDate()) + 'T03:00';
  window.__push({ nightly: { at: oldAt, ok: true, time: '03:00', found: 0, fixed: 0 } }); await sleep(60);
  ok('W31-A a night older than 30 h shows its day: ' + dd + ' 03:00 in amber, then OK', txt('.rg-night .val') === dd + ' 03:00 · OK' && getComputedStyle(q('.rg-night .tm')).color === AMBER, txt('.rg-night .val'));
  const AT3_ = (() => { const d = new Date(); return d.getFullYear() + '-' + p2(d.getMonth() + 1) + '-' + p2(d.getDate()) + 'T03:00'; })();
  window.__push({ nightly: { at: AT3_, ok: true, time: '03:00', found: 0, fixed: 0 } }); await sleep(60);
  ok('W31-A a fresh night keeps the bare time in ink', txt('.rg-night .val') === '03:00 · OK' && getComputedStyle(q('.rg-night .tm')).color === INK, txt('.rg-night .val'));
  window.__push({ settings: Object.assign({}, window.data.state.settings, { mic: '', mics: [] }) }); await sleep(60);
  ok('W31-A no microphone: the MIC row says NO MIC in red, TEST MIC greyed', txt('.rg-set[data-row="mic"] .mic') === 'NO MIC' && getComputedStyle(q('.rg-set[data-row="mic"] .mic')).color === RED && !/DEFAULT/.test(txt('.rg-set[data-row="mic"]')) && q('.testmic').disabled, txt('.rg-set[data-row="mic"]'));
  ok('W31-A micText pure: an empty list is none; a list is not', M.micText({ mic: '', mics: [] }).none === true && !M.micText({ mic: '', mics: [{ name: 'X', default: true }] }).none);
  ok('9. night: ok / fixed / found / skipped / failed / the line only', M.night({ at: '2026-11-15T03:00', ok: true, time: '03:00', found: 0, fixed: 0 }, Date.parse('2026-11-15T12:00')).value === '03:00 · OK' &&
    M.night({ at: 'x', ok: false, time: '03:04', found: 2, fixed: 2, names: ['a', 'b'] }).value === '03:04 · 2 FIXED' && M.night({ ok: false, time: '03:00', found: 2, fixed: 1, names: [] }).value === '03:00 · 2 FOUND' &&
    M.night({ ok: false, time: '03:00', found: 0, fixed: 0, skipped: true }).tone === 'off' && M.night({ ok: false, time: '03:00', found: 0, fixed: 0, failed: true }).value === '03:00 · NOT DONE' &&
    M.night({ at: '2026-11-15T03:00', ok: false, text: 'Rig check 03:00: 2 things: Stream Deck, spotter' }, Date.parse('2026-11-15T12:00')).value === '03:00 · 2 FOUND' && M.night(null) === null);
  ok('9. disk: "236 GB FREE · 6 GB TRASH"; under 1 GB of trash it is not said', M.disk({ freeGb: 236.4, trashGb: 6.2 }).value === '236 GB FREE · 6 GB TRASH' && M.disk({ freeGb: 236.4, trashGb: 0.3 }).value === '236 GB FREE' && M.disk(null) === null);
  ok('9. trackShort: "Virginia International Raceway" -> "Virginia", "Road America" stays', M.trackShort('Virginia International Raceway') === 'Virginia' && M.trackShort('Road America') === 'Road America');
  out.push('DONE');
  const o = document.getElementById('out'); o.textContent = out.join('\n'); o.hidden = false;
};
</script>
'@

Section '1-8. the page'
$url = Page 't' '' $run
# headless Chrome's window has a 16 x 95 px frame: this window size gives the page the top screen's 1920 x 1080 (checked in 0.)
$null = Start-Process -FilePath $chrome -ArgumentList (($common -replace '^--window-size=.*', '--window-size=1936,1175') + @('--virtual-time-budget=90000', '--dump-dom', $url)) -NoNewWindow -PassThru -RedirectStandardOutput "$tmp\out.txt" -RedirectStandardError "$tmp\err.txt" -Wait
$dom = Get-Content "$tmp\out.txt" -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
$m = [regex]::Match([string]$dom, '(?s)<pre id="out"[^>]*>(.*?)</pre>')
$text = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
$lines = @($text -split [char]10 | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ -match '^(ok|FAIL) ' })
$lines | ForEach-Object { '  ' + $_ }
$pass += @($lines | Where-Object { $_ -match '^ok' }).Count; $fail += @($lines | Where-Object { $_ -match '^FAIL' }).Count
if ($text -notmatch 'DONE') { '  FAIL  the page test did not finish'; $fail++; Get-Content "$tmp\err.txt" -ErrorAction SilentlyContinue | Select-Object -Last 8 }

Section '9. source'
function Src($what, $cond) { if ($cond) { $script:pass++; "  ok    9. $what" } else { $script:fail++; "  FAIL  9. $what" } }
$js = [IO.File]::ReadAllText((Join-Path $app 'pages\rig.js'))
$cs = [IO.File]::ReadAllText((Join-Path $app 'pages\rig.css'))
$code = [regex]::Replace($js, '(?m)//.*$|(?s)/\*.*?\*/', '')
Src 'rig.js is a page module (export default with name, title, mount, unmount)' ($js -match "export default \{\s*name: 'rig', title: 'RIG'" -and $js -match 'mount\(el, ctx\)' -and $js -match 'unmount\(\)')
Src 'no timers in rig.js (setInterval, setTimeout), no EventSource, no own fetch: data.json / data.fetch only' ($code -notmatch 'setInterval|setTimeout|EventSource' -and $code -notmatch '(?<![.\w])fetch\(' -and $code -match 'data\.json\(' -and $code -match 'data\.fetch\(')
Src 'every state part through data.on(''state''): health, doctor, rig, quiet, nightly, ac, settings' ($code -match "d\.on\('state'" -and $code -match "\['health', 'doctor', 'rig', 'quiet', 'nightly', 'ac', 'settings'\]")
Src 'DISK and YOUTUBE use RACES'' endpoints unchanged: /api/library, raceempty, ytprivacy, yttemplate' ($code.Contains("'/api/library'") -and $code.Contains("'raceempty'") -and $code.Contains("'ytprivacy'") -and $code.Contains("'yttemplate'"))
Src 'no colour literal in rig.js or rig.css' (($js + $cs) -notmatch '(?i)#[0-9a-f]{3,8}\b(?![\w-])\s*[;,)]|\brgba?\(|\bhsla?\(')
Src 'PC DETAIL uses the shell''s host frame (lib/host.js) on v2/perf.html?embed=1' ($js.Contains("from '../lib/host.js'") -and $js.Contains("'../v2/perf.html?embed=1'"))
# decision 11: every selector in rig.css starts with the page's root class (the unscoped .dot rule restyled the shell header)
$css = [regex]::Replace($cs, '(?s)/\*.*?\*/', '')
$css = [regex]::Replace($css, '(?s)@keyframes[^{]*\{(?:[^{}]*\{[^{}]*\})*[^{}]*\}', '')      # W14-B: keyframe steps are not selectors
Src 'W22-B TEST MIC: the one press /api/do?c=talk&a=testmic through data.fetch, its say animated away by rig-gone' ($code.Contains("data.fetch('/api/do?c=talk&a=testmic')") -and $cs -match 'micsay\s*\{\s*animation: rig-gone')
Src 'W14-B PASTE KEY: the one press /api/do?c=voicekey&a=paste through data.fetch, the word NO KEY ON CLIPBOARD, its keyframes named rig-*' ($code.Contains("data.fetch('/api/do?c=voicekey&a=paste')") -and $code.Contains("'NO KEY ON CLIPBOARD'") -and $cs -match '@keyframes rig-gone')
$sels = @(); foreach ($mm in [regex]::Matches($css, '(?s)([^{}]+)\{[^{}]*\}')) { foreach ($s in $mm.Groups[1].Value.Split(',')) { $t = $s.Trim(); if ($t) { $sels += $t } } }
$bad = @($sels | Where-Object { $_ -notmatch '^\.rig(?![\w-])' })
Src "every selector in rig.css starts with .rig ($($sels.Count) selectors$(if ($bad.Count) { '; not: ' + ($bad -join ' | ') }))" ($sels.Count -gt 20 -and $bad.Count -eq 0)
Src 'no .filled look left in rig.js / rig.css (a state is a switch side, never a lone filled button)' (($js + $cs) -notmatch '\.filled|''filled''|" filled"')

# ---------------- one picture per state ----------------
Section 'pictures'
$shotsList = @(
  @('ready', "window.__setup = { state: 'ready', perf: 'perf-12nov', online: true, opts: {} };"),
  @('seven', "window.__setup = { state: 'seven', perf: 'perf-12nov', online: true, opts: {} };"),
  @('one-fault', "window.__setup = { state: 'deck-down', perf: 'perf-12nov', online: true, opts: {} };"),
  @('two-faults', "window.__setup = { state: 'two-faults', perf: 'perf-12nov', online: true, opts: {} };"),
  @('in-session', "window.__setup = { state: 'in-session', perf: 'perf-12nov', online: true, opts: {} };"),
  @('checking', "window.__setup = { state: 'checking', perf: 'perf-12nov', online: true, opts: {} };"),
  @('not-installed', "window.__setup = { state: 'not-installed', perf: 'perf-smooth', online: true, opts: {} };"),
  @('last-smooth', "window.__setup = { state: 'iracing-open', perf: 'perf-smooth', online: true, opts: {} };"),
  @('last5', "window.__setup = { state: 'ready', perf: 'perf-lime', online: true, opts: {} };"),
  @('last-processing', "window.__setup = { state: 'ready', perf: 'perf-processing', online: true, opts: {} };"),
  @('quiet-on', "window.__setup = { state: 'quiet-on', perf: 'perf-12nov', online: true, opts: {} };"),
  @('quiet-off', "window.__setup = { state: 'quiet-off', perf: 'perf-12nov', online: true, opts: {} };"),
  @('night-fixed', "window.__setup = { state: 'night-fixed', perf: 'perf-12nov', online: true, opts: {} };"),
  @('ac-off', "window.__setup = { state: 'ac-off', perf: 'perf-12nov', online: true, opts: {} };"),
  @('low-disk', "window.__setup = { state: 'ready', perf: 'perf-smooth', online: true, opts: {}, lib: 'low' };"),
  @('offline', "window.__setup = { state: 'deck-down', perf: 'perf-12nov', online: false, opts: {} };"),
  @('offline-stale', "window.__setup = { state: 'ready', perf: 'perf-12nov', online: true, opts: {}, stale: true };"),
  @('more', "window.__setup = { state: 'ready', perf: 'perf-12nov', online: true, opts: { screen: 'more' } };"),
  @('flags-off', "window.__setup = { state: 'flags-off', perf: 'perf-12nov', online: true, opts: {} };"),
  @('flags-profile', "window.__setup = { state: 'flags-profile', perf: 'perf-12nov', online: true, opts: {} };"),
  @('wheel-off', "window.__setup = { state: 'wheel-off', perf: 'perf-12nov', online: true, opts: {} };"),
  @('bk-off', "window.__setup = { state: 'bk-off', perf: 'perf-12nov', online: true, opts: {} };"),
  @('devices-off', "window.__setup = { state: 'devices-off', perf: 'perf-12nov', online: true, opts: {} };"),
  @('devices-absent', "window.__setup = { state: 'devices-absent', perf: 'perf-12nov', online: true, opts: {} };"))
Add-Type -AssemblyName System.Drawing
foreach ($s in $shotsList) {
  $png = Join-Path $shots ('rig-' + $s[0] + '.png'); Remove-Item $png -ErrorAction SilentlyContinue
  $u = Page ('s-' + $s[0]) $s[1] ''
  $null = Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=4000', "--screenshot=$png", $u)) -NoNewWindow -PassThru -Wait -RedirectStandardError "$tmp\err-$($s[0]).txt" -RedirectStandardOutput "$tmp\so-$($s[0]).txt"
  if (Test-Path $png) {
    $img = [Drawing.Image]::FromFile($png); $w = $img.Width; $h = $img.Height; $img.Dispose()
    if ($w -eq 1920 -and $h -eq 1080) { $pass++; "  ok    picture ($w x $h): $png" } else { $fail++; "  FAIL  picture $png is $w x $h, not 1920 x 1080" }
  } else { $fail++; "  FAIL  no picture for $($s[0])" }
}
# G1 contact sheet: ready and the device-app states side by side, each labelled with its state (tests\shots\rework\rig-g1-sheet.png)
$sheetNames = @('ready', 'flags-off', 'flags-profile', 'wheel-off', 'bk-off', 'devices-off', 'devices-absent', 'one-fault')
$sheet = Join-Path $shots 'rig-g1-sheet.png'; Remove-Item $sheet -ErrorAction SilentlyContinue
try {
  $tw = 960; $th = 540; $cols = 2; $rowsN = [Math]::Ceiling($sheetNames.Count / $cols)
  $bmp = New-Object Drawing.Bitmap ($tw * $cols), (($th + 40) * $rowsN)
  $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::Black); $g.InterpolationMode = 'HighQualityBicubic'
  $font = New-Object Drawing.Font 'Segoe UI', 18; $brush = [Drawing.Brushes]::White
  for ($i = 0; $i -lt $sheetNames.Count; $i++) {
    $f = Join-Path $shots ('rig-' + $sheetNames[$i] + '.png'); if (-not (Test-Path $f)) { continue }
    $x = ($i % $cols) * $tw; $y = [Math]::Floor($i / $cols) * ($th + 40)
    $img = [Drawing.Image]::FromFile($f); $g.DrawImage($img, $x, $y + 40, $tw, $th); $img.Dispose()
    $g.DrawString($sheetNames[$i], $font, $brush, $x + 8, $y + 6)
  }
  $g.Dispose(); $bmp.Save($sheet); $bmp.Dispose()
} catch { }
if (Test-Path $sheet) { $pass++; "  ok    G1 contact sheet: $sheet" } else { $fail++; "  FAIL  no G1 contact sheet" }
# W13-V1: the VOICE row as irdash sends it with an OpenAI key (rig-voice.png)
$png = Join-Path $shots 'rig-voice.png'; Remove-Item $png -ErrorAction SilentlyContinue
$u = Page 's-voice' "window.__setup = { state: 'ready', perf: 'perf-12nov', online: true, opts: {} };" "<script>window.__run = () => window.__push({ settings: Object.assign({}, window.data.state.settings, { voice: 'OPENAI' }) });</script>"
$null = Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=4000', "--screenshot=$png", $u)) -NoNewWindow -PassThru -Wait -RedirectStandardError "$tmp\err-voice.txt" -RedirectStandardOutput "$tmp\so-voice.txt"
if (Test-Path $png) { $pass++; "  ok    picture: $png" } else { $fail++; "  FAIL  no picture rig-voice.png" }
# W14-B: the VOICE row with no key (KEY NEEDED and PASTE KEY), then after a paste that found no key (rig-pastekey.png, rig-pastekey-nokey.png)
$pk = "window.__setup = { state: 'ready', perf: 'perf-12nov', online: true, opts: {} };"
$pkNeed = "window.__server.settings.voice = 'KEY NEEDED'; window.__push({ settings: Object.assign({}, window.data.state.settings, { voice: 'KEY NEEDED' }) });"
foreach ($v in @(@('rig-pastekey', "<script>window.__run = () => { $pkNeed };</script>"),
                 @('rig-pastekey-nokey', "<script>window.__run = () => { $pkNeed window.__clip = 'not a key'; setTimeout(() => document.querySelector('#page .pastekey').click(), 100); };</script>"))) {
  $png = Join-Path $shots ($v[0] + '.png'); Remove-Item $png -ErrorAction SilentlyContinue
  $u = Page ('s-' + $v[0]) $pk $v[1]
  $null = Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=3000', "--screenshot=$png", $u)) -NoNewWindow -PassThru -Wait -RedirectStandardError "$tmp\err-$($v[0]).txt" -RedirectStandardOutput "$tmp\so-$($v[0]).txt"
  if (Test-Path $png) { $pass++; "  ok    picture: $png" } else { $fail++; "  FAIL  no picture $($v[0]).png" }
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
