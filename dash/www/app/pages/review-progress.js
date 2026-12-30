/* Progress inside REVIEW (W4-6, docs/rework/cards/W4-6.md, PLAN 4.4 "Progress"). A SECTION, not a page: W4-3's card screen mounts it
   under the plan line:   import * as Progress from './review-progress.js';  Progress.mount(el, ctx, opts);  ...  Progress.unmount();
     opts = { car: <car id for the query>, track: <track id for the query>, carName: 'GR86', trackName: 'Road Atlanta',
              corners: [5, 7, 12]  (the corner numbers of this review's cards: n, as in /api/review) }
   One request at mount (GET /api/review/progress?car&track) and again only when irdash says the review list changed
   (ctx.data.onList('review')); no timer. Three things in one band:
     1. the dots: the best lap and the average of the best five, one dot per session on one time axis, the latest one bright
     2. the corner trend: "Turn 5 · 0.310 → 0.220 → 0.120" (seconds lost per session, thousandths), green when it falls
     3. the iRating line from his own race log, labelled estimate, only with two or more races
   Nothing here is under 24 px, there is no gold fill; colours come from design.css through classes. */
const num = x => typeof x === 'number' && isFinite(x);
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const DAY = 86400000;
const W = 860, H = 120, PADL = 124, PADR = 28, PADT = 14, PADB = 28;   // compact SVG progress band (zero overlap at 1920x1024)

// ---------------------------------------------------------------- pure helpers (the test imports them)
// a date from ms or text; NaN when it is neither
const ms = d => (num(d) ? d : Date.parse(d));
// "6 Nov" (Fmt's one clock: the PC's zone)
export function dayLabel(d) {
  const t = ms(d); if (!num(t)) return '';
  return window.Fmt.date(t);
}
// 93.832 -> 1:33.832 (Fmt when it is there)
const lap = s => (window.Fmt ? window.Fmt.lap(s) : String(s));
// Turn names: "T5" -> "TURN 5", "T10a" -> "TURN 10A", anything else as it is in caps ("THE ESSES"). P4 (findings-pass-4 item 4): caps
// everywhere on REVIEW, as the card and the bar
export function cornerName(c) {
  const l = String((c && c.label) || (c && c.n) || '');
  const m = /^T(\d+[a-z]?)$/i.exec(l);
  if (m) return ('Turn ' + m[1]).toUpperCase();
  return (/^\d+$/.test(l) ? 'Turn ' + l : l).toUpperCase();
}
// the sessions in date order, only those with a best lap (keeping trackTempF, airTempF, fuelGal, sessionType, id)
export function sessionsByDate(list) {
  return (Array.isArray(list) ? list : []).filter(s => s && num(ms(s.date)) && num(s.best) && s.best > 0)
    .map(s => ({
      date: ms(s.date), best: s.best, avg5: num(s.avg5) && s.avg5 > 0 ? s.avg5 : null,
      id: s.id || '', sessionType: s.sessionType || '',
      trackTempF: num(s.trackTempF) ? s.trackTempF : null,
      airTempF: num(s.airTempF) ? s.airTempF : null,
      fuelGal: num(s.fuelGal) ? s.fuelGal : null,
    }))
    .sort((a, b) => a.date - b.date);
}
// one corner's story: uses ABSOLUTE medianTime across sessions when present (faster absolute corner time = lower = gain/green,
// slower = higher = loss/red (permanently eliminates the inverted "slower = green" self-delta bug!).
export function trend(c) {
  const dates = (c && Array.isArray(c.dates)) ? c.dates : [];
  const med = (c && Array.isArray(c.medianTime)) ? c.medianTime : [];
  const lost = (c && Array.isArray(c.lost)) ? c.lost : [];
  const useAbs = med.some(v => num(v) && v > 0);
  const src = useAbs ? med : lost;
  const rows = src.map((v, i) => ({ v: v, d: ms(dates[i]), i: i })).filter(r => num(r.v) && (!useAbs || r.v > 0));
  if (rows.length && rows.every(r => num(r.d))) rows.sort((a, b) => a.d - b.d);
  const v = rows.slice(-5).map(r => r.v);
  const n = v.length;
  let dir = 'flat', delta = 0;
  if (n >= 2) {
    const a = Math.round(v[0] * 1000), b = Math.round(v[n - 1] * 1000);
    delta = (b - a) / 1000;
    dir = b < a - 5 ? 'gain' : b > a + 5 ? 'loss' : 'flat';
  }
  const name = n ? cornerName(c) : '';
  const nums = useAbs
    ? v.map(x => x.toFixed(2) + 's').join(' → ') + (n >= 2 ? ' (' + window.Fmt.gap(delta) + ')' : '')
    : v.map(x => window.Fmt.gap(x).replace(/^\+/, '')).join(' → ');
  return { n: n, values: v, dir: dir, delta: delta, absolute: useAbs, name: name, nums: nums, text: n ? name + ' · ' + nums : '' };
}
// ALL corners with a trend: card corners first, then remaining corners with biggest absolute movement
export function trendsFor(progress, corners) {
  const all = (progress && Array.isArray(progress.corners)) ? progress.corners : [];
  const want = (Array.isArray(corners) ? corners : []).map(n => String((n && typeof n === 'object') ? n.n : n));
  const picked = [];
  const seen = new Set();
  for (const key of want) {
    const found = all.find(c => c && String(c.n) === key);
    if (found && !seen.has(String(found.n))) { seen.add(String(found.n)); picked.push(trend(found)); }
  }
  const rest = all.filter(c => c && !seen.has(String(c.n))).map(trend).filter(t => t.n >= 2)
    .sort((a, b) => Math.abs(b.delta || 0) - Math.abs(a.delta || 0));
  return picked.concat(rest).filter(t => t.n > 0);
}
// the iRating rows in date order; two or more races, or nothing
export function iratingRows(progress) {
  const r = (progress && Array.isArray(progress.irating)) ? progress.irating : [];
  const rows = r.filter(x => x && num(x.value) && num(ms(x.date))).map(x => ({ date: ms(x.date), value: x.value, estimate: x.estimate !== false })).sort((a, b) => a.date - b.date);
  return rows.length >= 2 ? rows : [];
}
const thousands = n => String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ',');
// P2 (item 8): the library's drives in this car at this track (names as irdash writes them): { races, drives, best } or null
export function libCount(lib, car, track) {
  const rows = (lib && Array.isArray(lib.races)) ? lib.races : null;
  if (!rows) return null;
  const same = (a, b) => String(a || '').trim().toLowerCase() === String(b || '').trim().toLowerCase();
  const here = rows.filter(r => r && same(r.car, car) && same(r.track, track)), races = here.filter(r => r.isRace);
  // the best of what the line counts: his races when there are any, else every drive
  const bests = (races.length ? races : here).map(r => r.best).filter(x => num(x) && x > 0);
  return { races: races.length, drives: here.length, best: bests.length ? Math.min.apply(null, bests) : null };
}
// the empty state's one line: FIRST DRIVE HERE / 8 RACES · BEST 1:37.385 / 3 DRIVES; READING while the library is asked; – when unreadable
export function libLine(c) {
  if (c === undefined) return 'READING';
  if (c === null) return '–';
  if (!c.drives) return 'FIRST DRIVE HERE';
  const n = c.races ? c.races + (c.races === 1 ? ' RACE' : ' RACES') : c.drives + (c.drives === 1 ? ' DRIVE' : ' DRIVES');
  return n + (c.best ? ' · BEST ' + lap(c.best) : '');
}
function libAsk() {
  const my = tok, opts = optsRef || {};
  let pr; try { pr = ctxRef.data.json('/api/library', 0); } catch (e) { pr = Promise.reject(e); }
  Promise.resolve(pr).then(l => libCount(l, opts.carName || opts.car, opts.trackName || opts.track), () => null)
    .then(c => { if (my !== tok || !host) return; libSeen = c; const el = host.querySelector('.rp-lib'); if (el) el.textContent = libLine(c); });
}

function sessionEnvLine(q) {
  if (!q) return '';
  const parts = [];
  if (q.sessionType) parts.push(String(q.sessionType).toUpperCase());
  parts.push(dayLabel(q.date).toUpperCase());
  parts.push('BEST ' + lap(q.best));
  if (num(q.trackTempF)) parts.push('TRK ' + Math.round(q.trackTempF) + '°F');
  if (num(q.airTempF)) parts.push('AIR ' + Math.round(q.airTempF) + '°F');
  if (num(q.fuelGal)) parts.push(q.fuelGal.toFixed(1) + ' GAL');
  return parts.join(' · ');
}

// ---------------------------------------------------------------- the dots (SVG, real pixels)
function dotsSvg(rawSessions) {
  const sessions = rawSessions.slice().sort((a, b) => a.date - b.date);
  const t0 = sessions[0].date, t1 = sessions[sessions.length - 1].date, span = Math.max(t1 - t0, DAY);
  const all = []; sessions.forEach(s => { all.push(s.best); if (s.avg5 != null) all.push(s.avg5); });
  let lo = Math.min.apply(null, all), hi = Math.max.apply(null, all); if (hi - lo < 0.4) { lo -= 0.2; hi += 0.2; }
  const pad = (hi - lo) * 0.12; lo -= pad; hi += pad;
  const iw = W - PADL - PADR, ih = H - PADT - PADB;
  const rawX = d => PADL + (sessions.length === 1 ? iw / 2 : (d - t0) / span * iw);
  // Enforce strictly monotonic X with minimum horizontal separation for same-day sessions (never zig-zags backward!)
  const xs = sessions.map(q => rawX(q.date));
  const MIN_SEP = Math.min(20, iw / Math.max(1, sessions.length));
  for (let i = 1; i < xs.length; i++) if (xs[i] < xs[i - 1] + MIN_SEP) xs[i] = xs[i - 1] + MIN_SEP;
  if (xs.length > 1 && xs[xs.length - 1] > W - PADR) {
    const over = xs[xs.length - 1] - (W - PADR);
    const total = xs[xs.length - 1] - xs[0];
    if (total > 0) for (let i = 0; i < xs.length; i++) xs[i] = PADL + ((xs[i] - xs[0]) / total) * iw;
    else xs[xs.length - 1] -= over;
  }
  const Y = v => PADT + (v - lo) / (hi - lo) * ih;   // faster = higher
  let s = '<svg class="dots" width="' + W + '" height="' + H + '" viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="Best lap and average of the best five, by session">';
  // two guide lines with the lap times at the left: the fastest and the slowest shown
  [lo + pad, hi - pad].forEach(v => {
    s += '<line class="grid" x1="' + PADL + '" x2="' + (W - PADR) + '" y1="' + Y(v).toFixed(1) + '" y2="' + Y(v).toFixed(1) + '"/>' +
      '<text class="ylab" x="' + (PADL - 12) + '" y="' + (Y(v) + 5).toFixed(1) + '" text-anchor="end">' + esc(lap(v)) + '</text>';
  });
  // the dates under the axis: the first, the last and any that keep 110 px from the one before
  let lastX = -1e9;
  sessions.forEach((q, i) => {
    const x = xs[i], edge = i === 0 || i === sessions.length - 1;
    if (i > 0 && x - lastX < 110) return;
    if (!edge && W - PADR - x < 110) return;
    lastX = x;
    const lastOne = i === sessions.length - 1 && i > 0, lx = lastOne ? Math.min(x + 36, W - 2) : x;
    s += '<text class="xlab" x="' + lx.toFixed(1) + '" y="' + (H - 6) + '" text-anchor="' + (lastOne ? 'end' : 'middle') + '">' + esc(dayLabel(q.date).toUpperCase()) + '</text>';
  });
  // the average of the best five (a thin line joins its dots), then the best lap
  const a5Pts = [];
  sessions.forEach((q, i) => { if (q.avg5 != null) a5Pts.push(xs[i].toFixed(1) + ',' + Y(q.avg5).toFixed(1)); });
  if (a5Pts.length > 1) s += '<polyline class="join avg" points="' + a5Pts.join(' ') + '"/>';
  if (sessions.length > 1) s += '<polyline class="join best" points="' + sessions.map((q, i) => xs[i].toFixed(1) + ',' + Y(q.best).toFixed(1)).join(' ') + '"/>';
  sessions.forEach((q, i) => {
    const latest = i === sessions.length - 1;
    const tip = esc(sessionEnvLine(q));
    if (q.avg5 != null) s += '<circle class="dot avg' + (latest ? ' latest' : '') + '" data-idx="' + i + '" data-d="' + q.date + '" cx="' + xs[i].toFixed(1) + '" cy="' + Y(q.avg5).toFixed(1) + '" r="' + (latest ? 6.5 : 4.5) + '"><title>' + tip + '</title></circle>';
    s += '<circle class="dot best' + (latest ? ' latest' : '') + '" data-idx="' + i + '" data-d="' + q.date + '" cx="' + xs[i].toFixed(1) + '" cy="' + Y(q.best).toFixed(1) + '" r="' + (latest ? 8 : 5.5) + '"><title>' + tip + '</title></circle>';
  });
  return s + '</svg>';
}

// ---------------------------------------------------------------- the iRating line (a small line, the last value and the change)
function iratingHtml(rows) {
  const w = 164, h = 40, vs = rows.map(r => r.value), lo = Math.min.apply(null, vs), hi = Math.max.apply(null, vs), span = Math.max(hi - lo, 1);
  const t0 = rows[0].date, tt = Math.max(rows[rows.length - 1].date - t0, 1);
  const pts = rows.map(r => [((r.date - t0) / tt * (w - 20) + 10).toFixed(1), (h - 10 - (r.value - lo) / span * (h - 20)).toFixed(1)]);
  const last = rows[rows.length - 1], first = rows[0], diff = Math.round(last.value - first.value);
  const est = rows.some(r => r.estimate);
  const dir = diff > 0 ? 'gain' : diff < 0 ? 'loss' : 'flat';
  return '<div class="irating"><div class="irtext"><span class="k">' + (est ? 'iR EST' : 'iR') + '</span> <span class="v">' + thousands(last.value) + '</span> ' +
    '<span class="chg ' + dir + '">' + (diff > 0 ? '+' : diff < 0 ? '−' : '') + Math.abs(diff) + '</span> <span class="k">' + rows.length + ' RACES</span></div>' +
    '<svg class="irline" width="' + w + '" height="' + h + '" viewBox="0 0 ' + w + ' ' + h + '" role="img" aria-label="iRating by race">' +
    '<polyline class="join ir ' + dir + '" points="' + pts.map(p => p.join(',')).join(' ') + '"/>' +
    pts.map((p, i) => '<circle class="dot ir' + (i === pts.length - 1 ? ' latest' : '') + '" cx="' + p[0] + '" cy="' + p[1] + '" r="' + (i === pts.length - 1 ? 6 : 4) + '"/>').join('') + '</svg></div>';
}

// ---------------------------------------------------------------- the section
let host = null, tok = 0, offs = [], ctxRef = null, optsRef = null, libSeen, libAsked = false;     // libSeen: the library's count here (undefined = not asked)

// labels and numbers only (W2, audit item 12): the car and track are on REVIEW's top line already
function head() { return '<h2 class="rp-title">PROGRESS</h2>'; }
const pair = (k, v, cls) => '<span class="sp"><span class="k">' + esc(k) + '</span> <span class="v' + (cls ? ' ' + cls : '') + '">' + esc(v) + '</span></span> ';
function draw(p, opts) {
  if (!host) return;
  const sessions = sessionsByDate(p && p.sessions);
  let h = head(opts);
  if (sessions.length === 0) {
    // P2 (findings-live-2 item 8): FIRST DRIVE HERE only when the library holds no drive in this car here; else what it holds
    // (8 RACES · BEST 1:37.385). The library is asked only for this case.
    h += '<p class="rp-empty rp-lib">' + esc(libLine(libSeen)) + '</p>';
    if (libSeen === undefined && !libAsked) libAsked = 'now';        // asked once, below, when .rp-lib is on the page
  } else if (sessions.length === 1) {
    h += '<p class="rp-empty">FIRST SESSION HERE</p><p class="rp-first">' + pair('BEST', lap(sessions[0].best)) + '</p>';
  } else {
    const first = sessions[0], last = sessions[sessions.length - 1], diff = last.best - first.best;
    const temps = sessions.map(q => q.trackTempF).filter(num);
    let tempChip = '';
    if (temps.length >= 2) {
      const spanT = Math.max.apply(null, temps) - Math.min.apply(null, temps);
      if (spanT >= 10) {
        const dtF = num(last.trackTempF) && num(first.trackTempF) ? Math.round(last.trackTempF - first.trackTempF) : Math.round(spanT);
        tempChip = ' <span class="rp-temp-chip">ΔTRK TEMP ' + (dtF > 0 ? '+' : dtF < 0 ? '−' : '±') + Math.abs(dtF) + '°F</span>';
      }
    }
    h += '<div class="rp-grid"><div class="rp-dots">' + dotsSvg(sessions) +
      '<div class="rp-foot"><p class="rp-key"><span class="sw best"></span>BEST LAP <span class="sw avg"></span>AVG BEST 5</p>' +
      '<p class="rp-env">' + esc(sessionEnvLine(last)) + '</p></div></div>';
    const tr = trendsFor(p, opts && opts.corners);
    // BEST 1:35.106 · −0.798 · SINCE 6 NOV (the change in thousandths, green when quicker)
    h += '<div class="rp-side">' +
      '<p class="rp-sum">' + pair('BEST', lap(last.best)) + '<span class="chg ' + (diff < -0.0005 ? 'gain' : diff > 0.0005 ? 'loss' : 'flat') + '">' +
      esc(window.Fmt.gap(diff)) + '</span> ' + pair('SINCE', dayLabel(first.date).toUpperCase()) + tempChip + '</p><div class="rp-trend">';
    const row = (t, dir) => '<p class="trend ' + dir + '"><span class="cn">' + esc(t.name) + '</span> <span class="nums">' + esc(t.nums) + '</span></p>';
    const moving = tr.filter(t => t.n >= 2).slice(0, 4);
    if (moving.length) h += '<p class="rp-lbl">' + (moving[0].absolute ? 'MEDIAN CORNER TIME' : 'TIME LOST') + '</p>' + moving.map(t => row(t, t.dir)).join('');
    h += '</div>';
    const ir = iratingRows(p);
    if (ir.length) h += iratingHtml(ir);
    h += '</div></div>';
  }
  host.innerHTML = '<section class="rprog" aria-label="Progress">' + h + '</section>';
  // Hover/click session dots to inspect that session's conditions (trackTempF, airTempF, fuelGal, sessionType)
  if (sessions.length > 1) {
    const envEl = host.querySelector('.rp-env');
    host.querySelectorAll('.dot[data-idx]').forEach(el => {
      const show = () => { const q = sessions[+el.dataset.idx]; if (q && envEl) envEl.textContent = sessionEnvLine(q); };
      el.addEventListener('pointerenter', show);
      el.addEventListener('click', show);
    });
  }
  if (libAsked === 'now') { libAsked = true; libAsk(); }
}
function failed(opts) {
  if (!host) return;
  host.innerHTML = '<section class="rprog" aria-label="Progress">' + head(opts) + '<p class="rp-empty">PROGRESS NOT READ</p></section>';
}
function load() {
  const my = ++tok, opts = optsRef || {};
  const q = '/api/review/progress?car=' + encodeURIComponent(opts.car == null ? '' : opts.car) + '&track=' + encodeURIComponent(opts.track == null ? '' : opts.track) +
    (opts.carId ? '&carId=' + encodeURIComponent(opts.carId) : '') + (opts.trackId ? '&trackId=' + encodeURIComponent(opts.trackId) : '');
  let pr; try { pr = ctxRef.data.json(q, 0); } catch (e) { failed(opts); return; }
  Promise.resolve(pr).then(p => { if (my === tok) draw(p, opts); }, () => { if (my === tok) failed(opts); });
}

export function mount(el, ctx, opts) {
  unmount();
  host = el; ctxRef = ctx; optsRef = opts || {}; libSeen = undefined; libAsked = false;
  let l = document.querySelector('link[data-sheet="review-progress"], link[data-page="review-progress"]');
  if (!l) {
    l = document.createElement('link'); l.rel = 'stylesheet'; l.href = new URL('./review-progress.css', import.meta.url).href;
    document.head.appendChild(l);
  }
  l.dataset.page = 'review'; l.dataset.sheet = 'review-progress'; l.disabled = false;
  host.innerHTML = '<section class="rprog" aria-label="Progress">' + head(optsRef) + '<p class="rp-empty">READING SESSIONS</p></section>';
  if (ctx.data && ctx.data.onList) offs.push(ctx.data.onList('review', () => load()));
  load();
}
export function unmount() {
  tok++;
  offs.forEach(f => { try { f(); } catch (e) { } }); offs = [];
  if (host) host.innerHTML = '';
  host = null; ctxRef = null; optsRef = null;
}
export default { name: 'review-progress', mount, unmount };
