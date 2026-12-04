/* REVIEW screen 2: THE LAPS (W4-4, docs/rework/PLAN.md 4.4 "Screen 2"). One trace page in place of three (Sessions' lap view,
   Session Review, the workbench's DRIVER page). Copied from the Delta / MoTeC / Garage 61 stack (evidence 02): the track map top-left
   with the cursor dot, the lap buttons (.lap-btn; S1/I15: a chip is a status, these are buttons; P4: THIS LAP 8 at most with ◀ / ▶ ranges, REFERENCE one chip cycling BEST / PREV / FIELD), the traces on one distance axis (delta-T first, then
   speed, throttle + brake, steering, gear), the readout column always showing both laps at the cursor (no mouse-only tooltips),
   the corner table under it (the unit once in each header), and the theoretical best. P3 (findings-pass-3 item 7): gold is the one
   button only (this lap ink, the reference ink-2, the delta gain / loss), no definition sentences, feet when his units are imperial.
   Hosted by REVIEW's card screen (W4-3): mount(el, ctx, opts) / unmount() / onDeck(cmd). opts = { id, corner, lap, ref }.
   Requests: /api/review once (data.json), then per lap pair /api/review/traces (PWB1, binary) and /api/review/corners. Nothing on a
   timer and nothing posted: the deck's REVIEW arrows arrive as the "workbench" state part (irdash keeps the last wb-* command and
   pushes it; the workbench page's old 300 ms poller is not copied) or through onDeck. A "working" review asks again on data.onList('review').
   Chart and Map are W4-2's app/lib/chart.js and map.js (loaded when first needed; without them the screen says so in one line). */
const DOT = ' · ';
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const num = x => typeof x === 'number' && isFinite(x);
const Fmt = () => window.Fmt;
const MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const NAMES = { brakeM: 'BRAKE POINT', minSpeed: 'MIN SPEED', pickupM: 'THROTTLE ON', time: 'TIME' };
// a lap the store did not count: ONE short word on its chip. The review API sends the store's code (whyCode: lapstore.cs LapRules) and
// its sentence (why: LapRules.Words); ten chips only fit the row with short words (live 2026-11-14 the sentences overflowed and were
// cut mid-word, "g did not count it"). Unknown reasons get the plain word, never the sentence.
// P4 (findings-pass-4 item 8): a lap through the pits, in or through, says PIT
const WHY = { lap0: 'out lap', out: 'out lap', 'in': 'pit', pit: 'pit', off: 'off track', incident: 'incident', 'not-best': 'not counted', invalid: 'not counted',
  'no-time': 'no time', short: 'part lap', partial: 'part lap', cut: 'part lap', 'file-end': 'cut short',
  'formation or out lap': 'out lap', 'went through the pits': 'pit', 'iracing gave it no time': 'no time', 'not a full lap': 'part lap',
  'incident in the lap': 'incident', 'iracing did not count it': 'not counted', 'the recording stopped before iracing gave its time': 'cut short' };
// P3 (item 7): a lap iRacing gave no time has no time on its chip or in the line under it (the computed one is not his lap time)
export const noTime = l => !!l && !l.counted && /^no-time$|gave it no time/i.test(String(l.whyCode || l.why || ''));
// a flying lap: past lap 1, not an out lap or a cut one, with a time of iRacing's
export const isFlying = l => !!l && l.n > 1 && num(l.time) && l.time > 0 && !noTime(l) && !/^(lap0|out|file-end|partial|short|cut)$/i.test(String(l.whyCode || ''));
// P3: feet when his units are imperial (the corner table's distances come in metres)
export const FT = 3.28084;
export const distUnit = speedU => speedU === 'mph' ? 'ft' : 'm';
export const dist = (v, speedU) => num(v) && speedU === 'mph' ? v * FT : v;
export const whyWord = (w, code) => { const c = String(code || '').toLowerCase().trim(), k = String(w || '').toLowerCase().trim(); return WHY[c] || WHY[k] || 'not counted'; };
// a lap's word on its chip: the store's pit flag (when irdash sends it) wins over the reason
const lapWord = l => (l && l.pit === true ? 'pit' : whyWord(l && l.why, l && l.whyCode)).toUpperCase();

// P4 (findings-pass-4 item 8): THIS LAP shows at most 8 chips: the chosen lap and its neighbours, the best lap, and ◀ 1-4 / 17-40 ▶ for
// the laps that do not fit. ns = lap numbers in order; from = the first lap index of the window when the arrows paged it (null: centred
// on the chosen lap). { show: [lap numbers], lo: [first, last] | null, hi: [first, last] | null, from, w }
export const STRIP_MAX = 8;
export function strip(ns, sel, best, from) {
  const N = ns.length;
  if (N <= STRIP_MAX) return { show: ns.slice(), lo: null, hi: null, from: 0, w: N };
  const si = ns.indexOf(sel), bi = ns.indexOf(best);
  let w = STRIP_MAX, a = 0, extra = [];
  for (let k = 0; k < 3; k++) {
    a = from == null ? (si >= 0 ? si - Math.floor((w - 1) / 2) : 0) : from;
    a = Math.max(0, Math.min(N - w, a));
    extra = [si, bi].filter((x, i, arr) => x >= 0 && arr.indexOf(x) === i && (x < a || x >= a + w));
    if (w + extra.length <= STRIP_MAX) break;
    w = STRIP_MAX - extra.length;
  }
  const idx = [];
  for (let i = a; i < a + w; i++) idx.push(i);
  extra.forEach(x => idx.push(x));
  idx.sort((x, y) => x - y);
  return { show: idx.map(i => ns[i]), lo: a > 0 ? [ns[0], ns[a - 1]] : null, hi: a + w < N ? [ns[a + w], ns[N - 1]] : null, from: a, w };
}
// "1-4", or "1" for one lap
export const rangeWord = r => r ? (r[0] === r[1] ? String(r[0]) : r[0] + '-' + r[1]) : '';
// P4 (item 8): REFERENCE is one chip that cycles BEST / PREV / FIELD. BEST: his best here when the review measures against it (ref.kind
// "ever"), else this session's best lap; PREV: the flying lap before this one; FIELD: only when irdash sends a field lap (rv.fieldRef,
// optional: no irdash sends it yet). A mode whose lap is this lap, or the same lap as the mode before it, is left out.
export function refModes(rv, lap) {
  const laps = (rv && Array.isArray(rv.laps)) ? rv.laps : [], s = (rv && rv.session) || {}, ref = s.ref || null, out = [];
  if (ref && ref.kind === 'ever' && num(ref.time)) out.push({ mode: 'BEST', v: 'ever', n: 0, time: ref.time, ever: true });
  else {
    const bn = s.best && num(s.best.lap) ? s.best.lap : ref && num(ref.lap) ? ref.lap : null, b = laps.find(l => l.n === bn);
    if (b && b.n !== lap) out.push({ mode: 'BEST', v: String(b.n), n: b.n, time: b.time });
  }
  const prev = laps.filter(l => l.n < lap && isFlying(l) && !/^(pit|in)$/i.test(String(l.whyCode || '')) && l.pit !== true).pop();
  if (prev && !out.some(o => o.v === String(prev.n))) out.push({ mode: 'PREV', v: String(prev.n), n: prev.n, time: prev.time });
  const f = rv && rv.fieldRef;
  if (f && num(f.time) && f.time > 0) out.push({ mode: 'FIELD', v: 'field', n: num(f.lap) ? f.lap : 0, time: f.time, field: true });
  return out;
}

// ---------------------------------------------------------------- pure helpers (the test imports them)
// "6 Nov" (local day), "6 Nov – 13 Nov" for a spread, one day once
export function dayWord(ms) { const d = new Date(ms); return isNaN(d.getTime()) ? '' : d.getDate() + ' ' + MON[d.getMonth()]; }
// the theoretical best as one stat pair: [['OPTIMAL','1:33.412']]. P3 (findings-pass-3 item 7): the number alone (the laps and days
// it came from put a list where a number belongs)
export function optimalPairs(opt) {
  if (!opt || !num(opt.time)) return [];
  return [['OPTIMAL', Fmt().lap(opt.time)]];
}
export function optimalLine(opt) { return optimalPairs(opt).map(p => (p[0] ? p[0] + ' ' : '') + p[1]).join(DOT); }
const pairHtml = (k, v, cls) => '<span class="sp' + (cls ? ' ' + cls : '') + '">' + (k ? '<span class="k">' + esc(k) + '</span> ' : '') + '<span class="v">' + esc(v) + '</span></span> ';
// PWB1 (dash/src/workbench.cs): "PWB1", int32 header length, the JSON header (padded), then Float32 arrays in "arrays" order
export function readPwb(buf) {
  const dv = new DataView(buf);
  if (buf.byteLength < 8 || String.fromCharCode(dv.getUint8(0), dv.getUint8(1), dv.getUint8(2), dv.getUint8(3)) !== 'PWB1') throw new Error('not a traces reply');
  const hl = dv.getInt32(4, true), head = JSON.parse(new TextDecoder().decode(new Uint8Array(buf, 8, hl)));
  let pos = 8 + hl; const arr = {};
  (head.arrays || []).forEach(k => { arr[k] = new Float32Array(buf, pos, head.n); pos += head.n * 4; });
  return { head, arr };
}
// the speed unit: what W4-1 says for the session (Peter's iRacing setting), else mph (his DisplayUnits is imperial)
// exactly what dash/src/review.cs writes: the review's top-level "units" is "imperial" | "metric" (Peter's iRacing setting, imperial by
// default); the corners answer's "units" is "mph" | "km/h". The session object carries no unit. Anything else is imperial (his setting).
export function speedUnit(rv, corners) {
  if (corners && corners.units === 'km/h') return 'km/h';
  if (corners && corners.units === 'mph') return 'mph';
  return rv && rv.units === 'metric' ? 'km/h' : 'mph';
}
const MS_TO = { mph: 2.2369363, 'km/h': 3.6 };
// the corner-table rows from the engine's one shape (dash/src/review.cs CornersRoute):
//   {state, units, defs, lap:{n, time, rows:[{n,label,detected,brakeM,minSpeed,pickupM,time}]}, ref:{n, file, rows:[same]} | null}
// n and label are the same across /api/review, /corners and /progress; the row's label is shown as given
export function cornerRows(j) {
  if (!j || !j.lap || !Array.isArray(j.lap.rows)) return [];
  const keys = ['brakeM', 'minSpeed', 'pickupM', 'time'], other = j.ref && Array.isArray(j.ref.rows) ? j.ref.rows : [];
  const pick = (o, k) => (o && num(o[k])) ? o[k] : null;
  return j.lap.rows.map(r => {
    const q = other.find(x => x.n === r.n), row = { n: r.n, label: r.label || ('T' + r.n), detected: !!r.detected, lap: {}, ref: {} };
    keys.forEach(k => { row.lap[k] = pick(r, k); row.ref[k] = pick(q, k); });
    return row;
  });
}
// the difference and whether it is a gain: a later brake point, a higher minimum, an earlier throttle and a shorter time are quicker
export const BETTER = { brakeM: +1, minSpeed: +1, pickupM: -1, time: -1 };
export function diff(k, a, b) {
  if (!num(a) || !num(b)) return { d: null, cls: '' };
  const d = a - b, eps = k === 'time' ? 0.0005 : 0.5;
  return { d, cls: Math.abs(d) < eps ? '' : (d * BETTER[k] > 0 ? 'gain' : 'loss') };
}

// ---------------------------------------------------------------- the page
const P = {
  el: null, ctx: null, opts: {}, offs: [], live: false, token: 0,
  rv: null, err: false, sel: { lap: null, ref: null }, tr: null, rows: [], unit: 'mph',
  chart: null, map: null, C: null, M: null, cursorM: 0, range: null, active: null, deckSeq: null, libs: null,
  $(s) { return P.el ? P.el.querySelector(s) : null; },

  mount(el, ctx, opts) {
    P.unmount();
    P.el = el; P.ctx = ctx; P.opts = Object.assign({}, (ctx && ctx.opts) || {}, opts || {}); P.live = true; P.offs = [];
    P.rv = null; P.err = false; P.tr = null; P.rows = []; P.cursorM = 0; P.range = null; P.active = null; P.deckSeq = null;
    P.sel = { lap: null, ref: null }; P.zoomedAtMount = false; P.pending = false; P.retryT = 0; P.fallbackUsed = false;
    if (!document.querySelector('link[data-page="review-laps"]')) {
      const l = document.createElement('link'); l.rel = 'stylesheet'; l.href = new URL('./review-laps.css', import.meta.url).href; l.dataset.page = 'review-laps';
      document.head.appendChild(l);
    }
    el.innerHTML =
      '<div class="rl">' +
      '<section class="rl-map" aria-label="Track map"></section>' +
      '<section class="rl-top"><div class="rl-pick" aria-label="Laps"></div><div class="rl-sum"><span class="rl-vs"></span><span class="rl-opt"></span></div></section>' +
      '<section class="rl-stack" aria-label="Traces"><div class="rl-chart"></div><div class="rl-readout" aria-live="off"></div><p class="rl-noref" hidden>NO REFERENCE</p></section>' +
      '<section class="rl-corners" aria-label="Corners"><div class="rl-tblbox"><table class="tbl rl-tbl"></table></div></section>' +
      '<div class="rl-msg" hidden></div>' +
      '</div>';
    P.stripFrom = null; P.refMode = null;
    P.$('.rl-pick').addEventListener('click', e => {
      const b = e.target.closest('button'); if (!b || b.disabled) return;
      if (b.dataset.page) return P.page(b.dataset.page);
      if (b.dataset.row === 'ref') return P.cycleRef();
      if (b.dataset.lap) P.pick(b.dataset.row, b.dataset.lap);
    });
    P.$('.rl-tbl').addEventListener('click', e => { const r = e.target.closest('tr[data-n]'); if (r) P.toCorner(+r.dataset.n); });
    const d = ctx.data;
    const on = off => { if (typeof off === 'function') P.offs.push(off); };
    on(d.on('state', (st, ch) => { if (ch && ch.workbench) P.deck(st.workbench); }));
    if (d.state && d.state.workbench) P.deckSeq = d.state.workbench.seq;     // the first look only learns the seq: an old command is not replayed
    on(d.onList && d.onList('review', () => { if (P.rv && P.rv.state === 'working') P.load(0); else if (P.pending && P.sel.lap != null) P.loadPair(); }));
    on(d.on('online', v => { if (v && P.err) P.load(0); }));
    P.load(60000);
  },
  unmount() {
    P.live = false; P.token++; P.pending = false; clearTimeout(P.retryT); P.retryT = 0;
    P.offs.forEach(f => { try { f(); } catch (e) { } }); P.offs = [];
    try { if (P.C && P.C.unmount) P.C.unmount(); } catch (e) { }
    try { if (P.M && P.M.unmount) P.M.unmount(); } catch (e) { }
    P.chart = P.map = P.C = P.M = null;
    if (P.el) P.el.replaceChildren();
    P.el = null;
  },

  id() { return P.opts.id || P.opts.at || 'last'; },
  // W4-2's libraries, once; a missing one is null (the screen says so where it would be)
  libsLoad() {
    if (!P.libs) {
      const get = (f, name) => import(new URL('../lib/' + f, import.meta.url).href).then(m => m[name] || m.default || m, () => null);
      P.libs = Promise.all([get('chart.js', 'Chart'), get('map.js', 'Map')]).then(a => ({ Chart: a[0], Map: a[1] }));
    }
    return P.libs;
  },

  async load(ttl) {
    const t = ++P.token;
    let rv = null;
    try { rv = await P.ctx.data.json('/api/review?id=' + encodeURIComponent(P.id()), ttl); }
    catch (e) { if (t !== P.token || !P.live) return; P.err = true; P.draw(); return; }
    if (t !== P.token || !P.live) return;
    P.err = false; P.rv = rv || {};
    P.draw();
    if (P.rv.state === 'ready' && P.laps().length) {
      const s = P.choose();
      P.sel = s; P.drawPick(); await P.loadPair();
    }
  },
  session() { return (P.rv && P.rv.session) || {}; },
  laps() { return (P.rv && Array.isArray(P.rv.laps)) ? P.rv.laps : []; },
  refInfo() { return P.session().ref || null; },
  // THIS LAP: the lap asked for, else the newest counted lap that is not the reference, else the best. REFERENCE: the review's
  // own (this session's best counted lap, or "your best here" when ref.kind is "ever"), never the lap itself
  choose() {
    const laps = P.laps(), ref = P.refInfo(), want = +P.opts.lap;
    let refSel = null;
    if (P.opts.ref) refSel = String(P.opts.ref);
    else if (ref && ref.kind === 'ever') refSel = 'ever';
    else if (ref && num(ref.lap)) refSel = String(ref.lap);
    let lap = laps.find(l => l.n === want) || null;
    if (!lap) { const c = laps.filter(l => l.counted && String(l.n) !== refSel); lap = c.length ? c[c.length - 1] : null; }
    if (!lap) { const b = P.session().best; lap = (b && laps.find(l => l.n === b.lap)) || laps.filter(l => l.counted).pop() || null; }
    // P3 (findings-pass-3 item 1): never lap 1 or an out lap when a flying lap exists: the quickest flying lap, else the last lap
    if (!lap) { const fly = laps.filter(isFlying).sort((x, y) => x.time - y.time); lap = fly[0] || laps[laps.length - 1]; }
    if (refSel === String(lap.n)) refSel = null;
    // P4 (item 8): no reference asked for (this lap is the best): the first of BEST / PREV / FIELD there is
    const modes = refModes(P.rv, lap.n), m = modes.find(o => o.v === refSel);
    if (refSel == null && modes[0]) refSel = modes[0].v;
    P.refMode = m ? m.mode : refSel == null ? null : (modes.find(o => o.v === refSel) || {}).mode || null;
    return { lap: lap.n, ref: refSel };
  },
  pick(row, v) {
    if (row === 'lap') {
      P.sel.lap = +v; P.stripFrom = null;
      // the reference keeps its mode (PREV follows the lap); a lap of its own (or a mode this lap has not) takes the first mode there is
      const modes = refModes(P.rv, P.sel.lap), same = modes.find(o => o.mode === P.refMode);
      if (same) P.sel.ref = same.v;
      else if (P.sel.ref === String(v) || P.refMode) { P.sel.ref = modes[0] ? modes[0].v : null; P.refMode = modes[0] ? modes[0].mode : null; }
    } else if (row === 'ref') {
      const m = refModes(P.rv, P.sel.lap).find(o => o.v === String(v));
      P.sel.ref = v === 'none' ? null : String(v); P.refMode = m ? m.mode : null;
    }
    P.fallbackUsed = false;
    P.drawPick(); P.loadPair();
  },
  // the REFERENCE chip: the next of BEST / PREV / FIELD (a reference that is none of them goes to the first)
  cycleRef() {
    const modes = refModes(P.rv, P.sel.lap); if (!modes.length) return false;
    const i = modes.findIndex(o => o.v === P.sel.ref), nx = modes[(i + 1) % modes.length];
    if (nx.v === P.sel.ref) return false;
    P.pick('ref', nx.v); return true;
  },
  async loadPair() {
    const t = ++P.token, id = P.session().id || P.id(), s = P.sel;
    const q = 'id=' + encodeURIComponent(id) + '&lap=' + s.lap + (s.ref ? '&ref=' + encodeURIComponent(s.ref) : '');
    clearTimeout(P.retryT); P.retryT = 0;
    P.busy(true);
    let buf = null, cj = null, libs = null, working = false;
    try {
      [buf, cj, libs] = await Promise.all([
        // the engine answers 202 {"state":"working"} for a lap pair it has not built yet: not an error, ask again when it says so
        fetch('/api/review/traces?' + q, { cache: 'no-store' }).then(r => { if (r.status === 202) { working = true; return null; } if (!r.ok) throw new Error('HTTP ' + r.status); return r.arrayBuffer(); }),
        P.ctx.data.json('/api/review/corners?' + q, P.pending ? 0 : 60000).catch(() => null),   // 0 after a "working" answer: data.json would hand the same 202 back
        P.libsLoad()]);
    } catch (e) { if (t !== P.token || !P.live) return; P.busy(false); P.pending = false; P.tr = null; P.msgStack('TRACES NOT READ'); return; }
    if (t !== P.token || !P.live) return;
    if (working || (cj && cj.state === 'working')) {
      P.busy(false); P.pending = true; P.tr = null; P.msgStack('READING LAPS');
      // the engine bumps the review list when the job ends (onList in mount); one fallback ask after 10 s in case that event was missed
      // once per press: the ask that fallback makes does not arm another (no polling chain)
      if (!P.fallbackUsed) P.retryT = setTimeout(() => { P.retryT = 0; P.fallbackUsed = true; if (P.live && P.pending && t === P.token) P.loadPair(); }, 10000);
      return;
    }
    P.pending = false;
    P.busy(false);
    try { P.tr = P.traces(readPwb(buf), s); } catch (e) { P.tr = null; P.msgStack('TRACES NOT READ'); return; }
    P.unit = speedUnit(P.rv, cj);
    P.rows = cornerRows(cj);
    P.drawStack(libs); P.drawMap(libs); P.drawTable(); P.drawSum();
    // SHOW ME from the card: that corner, once
    if (!P.zoomedAtMount && num(+P.opts.corner) && P.opts.corner !== '' && P.opts.corner != null) { P.zoomedAtMount = true; P.toCorner(+P.opts.corner); }
    else P.cursor(P.cursorM);
  },

  // the two laps on the 1 m grid, and the rows of the stack in W4-2's shape
  traces(pwb, s) {
    const h = pwb.head, a = pwb.arr, n = h.n, L = h.lengthM || h.metres || n - 1, step = L / Math.max(1, n - 1);
    const chans = h.channels || [];
    const key = rx => { const c = chans.find(c => rx.test(c.key)); return c ? c : null; };
    const cS = key(/^speed$/i), cT = key(/^throttle$/i), cB = key(/^brake$/i), cW = key(/^steer/i), cG = key(/^gear/i);
    const has = p => !!a[p + '.t'];
    const lap = p => {
      if (!has(p)) return null;
      const o = { t: a[p + '.t'] };
      o.speed = cS ? a[p + '.' + cS.key] : null; o.thr = cT ? a[p + '.' + cT.key] : null; o.brk = cB ? a[p + '.' + cB.key] : null;
      o.steer = cW ? a[p + '.' + cW.key] : null; o.gear = cG ? a[p + '.' + cG.key] : null;
      return o;
    };
    const A = lap('lap'), R = s.ref ? lap('ref') : null;
    const sp = String(cS && cS.unit || 'm/s').toLowerCase(), unit = speedUnit(P.rv);
    const toU = v => sp === 'm/s' ? v * MS_TO[unit] : (sp === unit ? v : sp === 'km/h' ? v / 3.6 * MS_TO[unit] : v / 2.2369363 * MS_TO[unit]);
    const map = (arr, f) => { if (!arr) return null; const o = new Float32Array(arr.length); for (let i = 0; i < arr.length; i++) o[i] = f(arr[i]); return o; };
    const pct = v => v <= 1.001 ? v * 100 : v, deg = v => v * 57.29578;
    const steerDeg = cW && /deg/i.test(cW.unit || '') ? (v => v) : deg;
    // P3 (item 7): gold is the one button only: this lap in --ink, the reference in --ink-2, the delta's shading gain / loss; the
    // readout's key fits its column (BEST, not BEST HERE)
    const lbl = { lap: 'LAP ' + s.lap, ref: s.ref === 'ever' ? 'BEST' : s.ref === 'field' ? 'FIELD' : 'LAP ' + s.ref };
    const two = f => [{ label: lbl.lap, color: 'ink', data: f(A) }].concat(R ? [{ label: lbl.ref, color: 'ink-2', data: f(R) }] : []);
    let delta = null;
    if (R) { delta = new Float32Array(n); for (let i = 0; i < n; i++) delta[i] = A.t[i] - R.t[i]; }
    const rows = [
      { key: 'delta', label: 'DELTA', unit: 's', kind: 'line', series: delta ? [{ label: lbl.lap + ' VS ' + lbl.ref, color: 'ink', data: delta }] : [], note: delta ? '' : 'NO REFERENCE' },
      { key: 'speed', label: 'SPEED', unit: unit, series: two(l => map(l.speed, toU)) },
      // the library's pedals row: two values a line, this lap then the reference: [throttle, throttle ref, brake, brake ref]
      { key: 'pedals', label: 'THROTTLE + BRAKE', unit: '%', series: [{ label: 'THROTTLE ' + lbl.lap, color: 'gain', data: map(A.thr, pct) }]
        .concat(R ? [{ label: 'THROTTLE ' + lbl.ref, color: 'ink-2', data: map(R.thr, pct) }] : [])
        .concat([{ label: 'BRAKE ' + lbl.lap, color: 'loss', data: map(A.brk, pct) }])
        .concat(R ? [{ label: 'BRAKE ' + lbl.ref, color: 'ink-2', data: map(R.brk, pct) }] : []) },
      { key: 'steer', label: 'STEERING', unit: 'deg', series: two(l => map(l.steer, steerDeg)) },
      { key: 'gear', label: 'GEAR', unit: '', kind: 'step', series: two(l => l.gear) },
    ].map(r => { r.series = r.series.filter(x => x.data); return r; });
    const corners = (h.corners || []).map(c => ({ n: c.n, label: String(c.label || (c.official ? 'T' + c.official : 'T' + c.n)).toUpperCase(), name: c.name || '',
      p0: c.p0, pa: c.pa, p1: c.p1 > c.p0 ? c.p1 : 1, m0: c.p0 * L, ma: c.pa * L, m1: (c.p1 > c.p0 ? c.p1 : 1) * L }));
    return { L, n, step, A, R, rows, corners, delta, head: h };
  },

  // ---------------------------------------------------------------- the cursor, zoom and the deck
  corner(n) { return P.tr ? P.tr.corners.find(c => c.n === n) || null : null; },
  cornerAt(m) { if (!P.tr) return null; const c = P.tr.corners; return c.find(x => m >= x.m0 && m <= x.m1) || null; },
  // the chart's cursor moved (its drag, its wheel, our deck): the map dot and the table follow
  follow(m) {
    if (!P.tr) return;
    P.cursorM = Math.max(0, Math.min(P.tr.L, m));
    try { if (P.M && P.M.cursor) P.M.cursor(P.cursorM / P.tr.L); } catch (e) { }
    const c = P.cornerAt(P.cursorM); P.mark(c ? c.n : null);
    P.deltaTone();
  },
  // P3: the delta at the cursor in gain (ahead) or loss (behind), never a colour of its own
  deltaTone() {
    const tr = P.tr, v = P.$('.rl-readout .chro-row[data-key="delta"] .chro-v'); if (!v || !tr || !tr.delta) return;
    const d = tr.delta[Math.max(0, Math.min(tr.n - 1, Math.round(P.cursorM / tr.step)))];
    v.style.color = d > 0.0005 ? 'var(--loss)' : d < -0.0005 ? 'var(--gain)' : 'var(--ink)';
  },
  cursor(m) { if (!P.tr) return; P.cursorM = Math.max(0, Math.min(P.tr.L, m)); try { if (P.C && P.C.setCursor) P.C.setCursor(P.cursorM); } catch (e) { } P.follow(P.cursorM); },
  toCorner(n) {
    const c = P.corner(n); if (!c) return;
    P.range = [Math.max(0, c.m0 - 60), Math.min(P.tr.L, c.m1 + 60)];
    try { if (P.C && P.C.zoomCorner) P.C.zoomCorner(n); else if (P.C && P.C.setRange) P.C.setRange(P.range[0], P.range[1]); } catch (e) { }
    P.cursor(c.ma);
    // the table box scrolls itself to the row; never scrollIntoView, which also scrolled the page under the header (SHOW from the card)
    const r = P.$('.rl-tbl tr[data-n="' + n + '"]'), box = P.$('.rl-tblbox');
    if (r && box) {
      const head = (P.$('.rl-tbl thead') || {}).offsetHeight || 0, top = r.offsetTop - head, bot = r.offsetTop + r.offsetHeight;
      if (top < box.scrollTop) box.scrollTop = top; else if (bot > box.scrollTop + box.clientHeight) box.scrollTop = bot - box.clientHeight;
    }
  },
  wholeLap() { if (!P.tr) return; P.range = null; try { if (P.C && P.C.zoomLap) P.C.zoomLap(); else if (P.C && P.C.setRange) P.C.setRange(0, P.tr.L); } catch (e) { } },
  zoomBy(f) {
    if (!P.tr) return;
    const L = P.tr.L, cur = P.range || [0, L], w = Math.min(L, Math.max(40, (cur[1] - cur[0]) * f));
    if (w >= L - 1) return P.wholeLap();
    let a = P.cursorM - w / 2; a = Math.max(0, Math.min(L - w, a));
    P.range = [a, a + w];
    try { if (P.C && P.C.setRange) P.C.setRange(a, a + w); } catch (e) { }
  },
  // the deck's REVIEW keys (the wb-* commands irdash already allows: dash/src/workbench.cs Workbench.Allowed)
  onDeck(cmd, arg) {
    if (cmd && typeof cmd === 'object') return P.deck(cmd);
    const name = String(cmd || '').replace(/^wb-/, ''), a = arg == null ? '' : String(arg);
    if (!P.tr && !/^lap-|^ref-/.test(name)) return false;
    const list = P.tr ? P.tr.corners.slice().sort((x, y) => x.ma - y.ma) : [];
    switch (name) {
      case 'next-corner': { if (!list.length) return false; const c = list.find(x => x.ma > P.cursorM + 2) || list[0]; P.toCorner(c.n); return true; }
      case 'prev-corner': { if (!list.length) return false; const c = list.slice().reverse().find(x => x.ma < P.cursorM - 2) || list[list.length - 1]; P.toCorner(c.n); return true; }
      case 'zoom-corner': { const c = P.cornerAt(P.cursorM) || list.slice().sort((x, y) => Math.abs(x.ma - P.cursorM) - Math.abs(y.ma - P.cursorM))[0]; if (c) P.toCorner(c.n); return !!c; }
      case 'zoom-reset': P.wholeLap(); return true;
      case 'zoom-in': P.zoomBy(0.5); return true;
      case 'zoom-out': P.zoomBy(2); return true;
      case 'step': { const d = parseFloat(a); P.cursor(P.cursorM + (num(d) && d ? d : 25)); return true; }
      case 'cursor': { const d = parseFloat(a); P.cursor(num(d) ? d : 0); return true; }
      case 'lap-next': case 'lap-prev': {
        const laps = P.laps(); if (!laps.length) return false;
        const i = laps.findIndex(l => l.n === P.sel.lap), j = (i + (name === 'lap-next' ? 1 : laps.length - 1)) % laps.length;
        P.pick('lap', laps[j].n); return true;
      }
      case 'ref-cycle': return P.cycleRef();
    }
    return false;
  },
  // the "workbench" state part: { cmd, arg, seq, driving }; one run per new seq (the first look only learns it)
  deck(w) {
    if (!w) return false;
    const fresh = P.deckSeq !== null && w.seq !== P.deckSeq;
    P.deckSeq = w.seq;
    return fresh && w.cmd ? P.onDeck(w.cmd, w.arg) : false;
  },

  // ---------------------------------------------------------------- drawing
  busy(on) { const s = P.$('.rl-stack'); if (s) s.classList.toggle('busy', !!on); },
  msg(text, sub) {
    const m = P.$('.rl-msg'); if (!m) return;
    m.hidden = !text; m.innerHTML = text ? '<p class="rl-say">' + esc(text) + '</p>' + (sub ? '<p class="rl-sub">' + esc(sub) + '</p>' : '') : '';
    P.$('.rl').classList.toggle('only-msg', !!text);
  },
  msgStack(text) {
    const c = P.$('.rl-chart');
    // the word replaces the chart: let the library go first, or a later update() would draw on a canvas that is no longer there
    try { if (P.C && P.C.unmount) P.C.unmount(); } catch (e) { } P.C = null; P.chart = null; P.chartFor = null;
    const ro = P.$('.rl-readout'); if (ro) ro.replaceChildren();
    if (c) { c.replaceChildren(); const p = document.createElement('p'); p.className = 'rl-chartmsg'; p.textContent = text; c.appendChild(p); } },
  draw() {
    if (!P.el) return;
    const rv = P.rv, root = P.$('.rl');
    root.classList.toggle('stale', !!P.err && !!rv);
    // labels, never sentences (W2, audit item 12); the shell's banner says what to press
    if (P.err && !rv) return P.msg('PADDOCK NOT RUNNING');
    if (P.err) return;                                // offline with a review on screen: it stays, greyed
    if (!rv || rv.state === 'working') return P.msg('READING LAPS');
    if (!P.laps().length) return P.msg('NO FULL LAP', 'TRACES AFTER 1 LAP');
    P.msg(null);
    P.drawPick(); P.drawSum();
  },
  // the arrows at the strip's ends: the next eight laps that way (nothing is loaded until a lap is pressed)
  page(dir) {
    const s = strip(P.laps().map(l => l.n), P.sel.lap, P.bestN(), P.stripFrom);
    P.stripFrom = Math.max(0, s.from + (dir === 'lo' ? -s.w : s.w));
    P.drawPick();
  },
  bestN() { const b = P.session().best; return b ? b.lap : null; },
  drawPick() {
    const box = P.$('.rl-pick'); if (!box) return;
    const bestN = P.bestN(), F = Fmt(), laps = P.laps();
    // P4 (item 9): the best lap's time in --timing-green (his own best; purple means the fastest of anyone)
    const chip = l => {
      const on = l.n === P.sel.lap, cls = ['lap-btn', l.counted ? 'counted' : 'dim', l.n === bestN && l.counted ? 'best' : '', on ? 'on' : ''].filter(Boolean).join(' ');
      const bot = l.counted ? F.lap(l.time) : noTime(l) ? 'NO TIME' : lapWord(l);
      return '<button type="button" class="' + cls + '" data-row="lap" data-lap="' + esc(String(l.n)) + '" aria-pressed="' + (on ? 'true' : 'false') + '">' +
        '<span class="c-n">LAP ' + esc(l.n) + '</span><span class="c-t">' + esc(bot) + '</span></button>';
    };
    const s = strip(laps.map(l => l.n), P.sel.lap, bestN, P.stripFrom);
    const arrow = (dir, r) => r ? '<button type="button" class="lap-btn pg ' + dir + '" data-page="' + dir + '" aria-label="Laps ' + esc(rangeWord(r)) + '">' +
      (dir === 'lo' ? '◀ ' + esc(rangeWord(r)) : esc(rangeWord(r)) + ' ▶') + '</button>' : '';
    const lapRow = arrow('lo', s.lo) + s.show.map(n => chip(laps.find(l => l.n === n))).join('') + arrow('hi', s.hi);
    // REFERENCE: one chip, VS LAP 9 58.571 and its mode (BEST / PREV / FIELD); a press goes to the next mode
    const modes = refModes(P.rv, P.sel.lap), m = modes.find(o => o.v === P.sel.ref) || null;
    const rl = P.sel.ref == null ? null : m || laps.find(l => String(l.n) === P.sel.ref) || null;
    let refChip;
    if (!rl) refChip = '<button type="button" class="lap-btn ref none" data-row="ref"' + (modes.length ? '' : ' disabled') + '><span class="c-n">NO REFERENCE</span></button>';
    else {
      const top = rl.ever ? 'VS BEST HERE' : rl.field ? 'VS FIELD' : 'VS LAP ' + rl.n, t = num(rl.time) ? F.lap(rl.time) : F.none;
      refChip = '<button type="button" class="lap-btn ref on' + (rl.ever ? ' ever' : '') + '" data-row="ref" data-ref="' + esc(P.sel.ref) + '">' +
        '<span class="c-n">' + esc(top) + '</span><span class="c-t">' + esc(t) + '</span>' + (m ? '<span class="c-m">' + esc(m.mode) + '</span>' : '') + '</button>';
    }
    box.innerHTML = '<div class="row"><span class="lbl">THIS LAP</span><div class="laps">' + lapRow + '</div></div>' +
      '<div class="row"><span class="lbl">REFERENCE</span><div class="laps">' + refChip + '</div></div>';
  },
  // stat pairs (W2): LAP 7 1:34.210 · VS LAP 9 1:33.832 · +0.378, and OPTIMAL 1:33.412 · LAPS 3, 9 · 6 NOV – 14 NOV
  drawSum() {
    const vs = P.$('.rl-vs'), op = P.$('.rl-opt'); if (!vs) return;
    const F = Fmt(), laps = P.laps(), a = laps.find(l => l.n === P.sel.lap), ref = P.refInfo();
    const fr = P.rv && P.rv.fieldRef;
    const r = P.sel.ref === 'ever' ? { n: 0, time: ref && ref.time, ever: true } : P.sel.ref === 'field' ? (fr ? { n: 0, time: fr.time, field: true } : null) : laps.find(l => String(l.n) === P.sel.ref);
    let h = '';
    // P3 (item 7): the line says what the chip says: NO TIME for a lap iRacing gave no time (no number, no delta); a lap that did not
    // count carries the chip's word beside its time
    if (a && noTime(a)) h = pairHtml('LAP ' + a.n, 'NO TIME');
    else if (a) {
      h = pairHtml('LAP ' + a.n, F.lap(a.time)) + (a.counted ? '' : pairHtml('', lapWord(a), 'why'));
      if (r) {
        h += pairHtml(r.ever ? 'VS BEST' + (ref && num(ref.date) ? ' ' + dayWord(ref.date).toUpperCase() : '') : r.field ? 'VS FIELD' : 'VS LAP ' + r.n, noTime(r) ? 'NO TIME' : F.lap(r.time));
        if (num(a.time) && num(r.time) && !noTime(r)) { const d = a.time - r.time; h += '<b class="' + (d > 0.0005 ? 'loss' : d < -0.0005 ? 'gain' : '') + '">' + esc(F.delta(d)) + '</b>'; }
      } else h += '<span class="k">NO REFERENCE</span>';
    }
    vs.innerHTML = h;
    op.innerHTML = optimalPairs(P.rv && P.rv.optimal).map(p => pairHtml(p[0], p[1])).join('');
  },
  drawStack(libs) {
    const box = P.$('.rl-chart'), ro = P.$('.rl-readout'), noref = P.$('.rl-noref'); if (!box || !P.tr) return;
    noref.hidden = !!P.tr.R;
    const Chart = libs && libs.Chart;
    if (!Chart || !Chart.mount) { P.msgStack('NO TRACES'); return; }
    // P4 (findings-pass-4 item 9): the axis and the readout's distance in feet when his units are imperial (the data stays on its 1 m grid)
    const opts = { x: { len: P.tr.L, unit: distUnit(P.unit) }, rows: P.tr.rows, corners: P.tr.corners, readout: ro };
    try {
      if (P.C && P.C.update && P.chartFor === P.tr.corners.length) P.C.update(P.tr.rows);
      else {
        if (P.C && P.C.unmount) P.C.unmount();
        box.replaceChildren(); ro.replaceChildren();
        P.chart = Chart.mount(box, opts);
        P.C = P.chart && typeof P.chart.setCursor === 'function' ? P.chart : Chart;
        P.chartFor = P.tr.corners.length;
        if (P.C.onCursor) P.C.onCursor(m => P.follow(m));
      }
      if (P.range && P.C.setRange) P.C.setRange(P.range[0], P.range[1]);
    } catch (e) { console.error(e); P.C = null; P.msgStack('TRACES NOT DRAWN'); }
  },
  drawMap(libs) {
    const box = P.$('.rl-map'); if (!box || !P.tr) return;
    const Map = libs && libs.Map, mp = (P.rv && P.rv.map) || {};
    if (!Map || !Map.mount) { if (!box.firstChild) { const p = document.createElement('p'); p.className = 'rl-chartmsg'; p.textContent = 'NO MAP'; box.appendChild(p); } return; }
    try {
      if (!P.M) {
        box.replaceChildren();
        P.map = Map.mount(box, { key: mp.key || '', id: mp.id, size: Math.min(box.clientWidth, box.clientHeight) || 300 });
        P.M = P.map && typeof P.map.cursor === 'function' ? P.map : Map;
      }
      if (P.M.colour) P.M.colour(P.gain());
    } catch (e) { console.error(e); }
  },
  // where this lap gained (+) or lost (−) against the reference, per 1 % of the lap (Map.colour's array); flat without a reference
  gain() {
    const tr = P.tr, g = new Array(100).fill(0);
    if (!tr || !tr.delta) return g;
    for (let k = 0; k < 100; k++) {
      const i0 = Math.round(k / 100 * (tr.n - 1)), i1 = Math.round((k + 1) / 100 * (tr.n - 1));
      g[k] = -(tr.delta[i1] - tr.delta[i0]);
    }
    return g;
  },
  drawTable() {
    const t = P.$('.rl-tbl'); if (!t) return;
    const hasRef = !!P.sel.ref, u = P.unit, du = distUnit(u);
    // P3 (item 7): the unit once, in the column's header (feet when his units are imperial); the rows carry numbers only, and the four
    // definitions live in the guide, not under the table
    const fd = (k, d) => { if (!num(d)) return ''; if (k === 'time') return Fmt().delta(d); const r = Math.round(d); return (r > 0 ? '+' : r < 0 ? '−' : '') + Math.abs(r); };
    const keys = ['brakeM', 'minSpeed', 'pickupM', 'time'];
    const head1 = '<tr><th rowspan="2">CORNER</th>' + keys.map(k => '<th colspan="' + (hasRef ? 3 : 1) + '" class="grp">' + esc(NAMES[k]) + (k === 'minSpeed' ? ' (' + esc(u.toUpperCase()) + ')' : k === 'time' ? '' : ' (' + du.toUpperCase() + ')') + '</th>').join('') + '</tr>';
    const head2 = '<tr>' + keys.map(() => hasRef ? '<th class="num">THIS</th><th class="num">REF</th><th class="num">±</th>' : '<th class="num">THIS</th>').join('') + '</tr>';
    const body = P.rows.map(r => '<tr data-n="' + r.n + '"><td class="cn">' + esc(String(r.label).toUpperCase()) + (r.detected ? ' <span class="det">DETECTED</span>' : '') + '</td>' +
      keys.map(k => {
        const isD = k === 'brakeM' || k === 'pickupM', a = isD ? dist(r.lap[k], u) : r.lap[k], b = isD ? dist(r.ref[k], u) : r.ref[k], df = diff(k, a, b), plain = k === 'time' ? v => Fmt().time(v) : v => num(v) ? String(Math.round(v)) : Fmt().none;
        return '<td class="num">' + plain(a) + '</td>' + (hasRef ? '<td class="num ref">' + plain(b) + '</td><td class="num d ' + df.cls + '">' + fd(k, df.d) + '</td>' : '');
      }).join('') + '</tr>').join('');
    t.innerHTML = '<thead>' + head1 + head2 + '</thead><tbody>' + (body || '<tr><td colspan="13" class="none">NO CORNER MAP</td></tr>') + '</tbody>';
    P.mark(P.active);
  },
  mark(n) {
    P.active = n;
    if (!P.el) return;
    P.el.querySelectorAll('.rl-tbl tr.on').forEach(r => r.classList.remove('on'));
    if (n != null) { const r = P.$('.rl-tbl tr[data-n="' + n + '"]'); if (r) r.classList.add('on'); }
  },
};

export const Laps = P;              // the test reaches the state through this
export function mount(el, ctx, opts) { P.mount(el, ctx, opts); }
export function unmount() { P.unmount(); }
export function onDeck(cmd, arg) { return P.onDeck(cmd, arg); }
export default { name: 'review-laps', title: 'REVIEW', mount, unmount, onDeck };
