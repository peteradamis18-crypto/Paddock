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
  const bn = s.best && num(s.best.lap) ? s.best.lap : ref && ref.kind === 'session' && num(ref.lap) ? ref.lap : null;
  const b = laps.find(l => l.n === bn);
  if (b && b.n !== lap) out.push({ mode: 'SESSION BEST', v: String(b.n), n: b.n, time: b.time });
  if (ref && ref.kind === 'ever' && num(ref.time)) out.push({ mode: 'ALL-TIME PB', v: 'ever', n: 0, time: ref.time, ever: true });
  const prev = laps.filter(l => l.n < lap && isFlying(l) && !/^(pit|in)$/i.test(String(l.whyCode || '')) && l.pit !== true).pop();
  if (prev && !out.some(o => o.v === String(prev.n))) out.push({ mode: 'PREV LAP', v: String(prev.n), n: prev.n, time: prev.time });
  const f = rv && rv.fieldRef;
  if (f && num(f.time) && f.time > 0) out.push({ mode: 'FIELD', v: 'field', n: num(f.lap) ? f.lap : 0, time: f.time, field: true });
  out.push({ mode: 'G61 TARGET', v: 'g61-target', n: 0, time: null, g61: 'target' });
  out.push({ mode: 'G61 PRO', v: 'g61-pro', n: 0, time: null, g61: 'pro' });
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
// the corner-table rows from the engine's one shape (dash/src/review.cs CornersRoute) + V2 physics columns
export function cornerRows(j) {
  if (!j || !j.lap || !Array.isArray(j.lap.rows)) return [];
  const keys = ['brakeM', 'minSpeed', 'pickupM', 'time', 'thrOnM', 'peakBrakePct', 'rampToPeakMs', 'trailBrakeMs', 'coastMs', 'overlapMs', 'exitSpeed', 'apexOffM', 'thrLifts'];
  const other = j.ref && Array.isArray(j.ref.rows) ? j.ref.rows : [];
  const pick = (o, k) => (o && num(o[k])) ? o[k] : null;
  return j.lap.rows.map(r => {
    const q = other.find(x => x.n === r.n), row = { n: r.n, label: r.label || ('T' + r.n), name: r.name || '', detected: !!r.detected, lap: {}, ref: {} };
    keys.forEach(k => { row.lap[k] = pick(r, k); row.ref[k] = pick(q, k); });
    return row;
  });
}
// the difference and whether it is a gain: a later brake point, a higher minimum/exit speed, an earlier throttle and a shorter time are quicker
export const BETTER = { brakeM: +1, minSpeed: +1, exitSpeed: +1, pickupM: -1, thrOnM: -1, time: -1 };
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
  recVideo: null, sv: null, svNoticeTimer: 0, hudState: null, hudTimer: 0,
  $(s) { return P.el ? P.el.querySelector(s) : null; },

  mount(el, ctx, opts) {
    P.unmount();
    P.el = el; P.ctx = ctx; P.opts = Object.assign({}, (ctx && ctx.opts) || {}, opts || {}); P.live = true; P.offs = [];
    P.rv = null; P.err = false; P.tr = null; P.rows = []; P.cursorM = 0; P.range = null; P.active = null; P.deckSeq = null;
    P.sel = { lap: null, ref: null }; P.zoomedAtMount = false; P.pending = false; P.retryT = 0; P.fallbackUsed = false;
    P.recVideo = null; P.sv = null; P.svNoticeTimer = 0; P.hudState = null; clearTimeout(P.hudTimer); P.hudTimer = 0;
    let l = document.querySelector('link[data-sheet="review-laps"], link[data-page="review-laps"]');
    if (!l) {
      l = document.createElement('link'); l.rel = 'stylesheet'; l.href = new URL('./review-laps.css', import.meta.url).href;
      document.head.appendChild(l);
    }
    l.dataset.page = 'review'; l.dataset.sheet = 'review-laps'; l.disabled = false;
    el.innerHTML =
      '<div class="rl" id="rl">' +
      '<section class="rl-map" aria-label="Track map">' +
      '<div class="rl-map-host"><div class="rl-map-canvas"></div><canvas class="rl-gg" hidden></canvas></div>' +
      '<div class="rl-map-lenses">' +
      [['delta', 'ΔT'], ['pedal', 'PEDAL'], ['speed', 'SPD'], ['corner', 'GPS'], ['gg', 'G-G']].map(x =>
        '<span role="button" tabindex="0" class="rl-lens' + (x[0] === 'delta' ? ' on' : '') + '" data-lens="' + x[0] + '">' + x[1] + '</span>').join('') +
      '</div></section>' +
      '<section class="rl-top">' +
      '<div class="rl-bar"><button type="button" class="btn rl-back">← OVERVIEW</button><span class="rl-sess-title"></span>' +
      '<span class="rl-hint">DRAG TO ZOOM · DBL-CLICK RESET</span><button type="button" class="btn ghost rl-split-btn">SPLIT VIDEO</button><button type="button" class="btn ghost rl-hud-btn">HUD EXPORT</button><span class="rl-hud-pill" hidden></span><button type="button" class="btn ghost rl-reset" hidden>FULL LAP</button></div>' +
      '<div class="rl-pick" aria-label="Laps"></div><div class="rl-sum"><span class="rl-vs"></span><span class="rl-opt"></span></div></section>' +
      '<section class="rl-msect" aria-label="Micro-sectors"></section>' +
      '<section class="rl-stack" aria-label="Traces"><div class="rl-chart"></div><div class="rl-readout" aria-live="off"></div><p class="rl-noref" hidden>NO REFERENCE</p></section>' +
      '<section class="rl-corners" aria-label="Corners"><div class="rl-tblbox"><table class="tbl rl-tbl"></table></div></section>' +
      '<div class="rl-msg" hidden></div>' +
      '</div>';
    P.stripFrom = null; P.refMode = null; P.mapLens = 'delta'; P.g61Ref = null; P.g61Note = '';
    const goOverview = () => {
      const sid = (P.session && P.session().id) || P.opts.id || undefined;
      const at = P.opts.at || sid || undefined;
      P.ctx.go('review', sid ? { id: sid } : at ? { at } : {});
    };
    P.$('.rl-back').addEventListener('click', goOverview);
    P.$('.rl-msg').addEventListener('click', e => { if (e.target.closest('.rl-back-msg')) goOverview(); });
    P.$('.rl-reset').addEventListener('click', () => P.wholeLap());
    const svBtn = P.$('.rl-split-btn');
    if (svBtn) svBtn.addEventListener('click', () => P.openSplitVideo());
    const hudBtn = P.$('.rl-hud-btn');
    if (hudBtn) hudBtn.addEventListener('click', () => P.exportHudLap());
    const hudPill = P.$('.rl-hud-pill');
    if (hudPill) hudPill.addEventListener('click', e => { if (e.target.closest('[data-hudcancel]')) P.cancelHudLap(); });
    const setLens = b => {
      if (!b) return;
      P.mapLens = b.dataset.lens;
      P.el.querySelectorAll('.rl-lens').forEach(x => x.classList.toggle('on', x.dataset.lens === P.mapLens));
      const mapBox = P.$('.rl-map-canvas'), ggCv = P.$('.rl-gg');
      const isGG = P.mapLens === 'gg';
      if (mapBox) mapBox.hidden = isGG;
      if (ggCv) ggCv.hidden = !isGG;
      if (isGG) {
        P.drawGG();
      } else if (P.M && P.M.setLens) {
        if (P.mapLens === 'corner' && P.active != null && P.M.zoomCorner) P.M.zoomCorner(P.active);
        else P.M.setLens(P.mapLens);
      }
    };
    P.$('.rl-map-lenses').addEventListener('click', e => setLens(e.target.closest('.rl-lens')));
    P.$('.rl-map-lenses').addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { const b = e.target.closest('.rl-lens'); if (b) { e.preventDefault(); setLens(b); } } });
    const msBox = P.$('.rl-msect');
    if (msBox) {
      const zoomMs = pill => {
        if (!pill || !P.tr) return;
        const m0 = parseFloat(pill.dataset.m0), m1 = parseFloat(pill.dataset.m1);
        if (!num(m0) || !num(m1) || m1 <= m0) return;
        P.range = [m0, m1];
        try { if (P.C && P.C.setRange) P.C.setRange(m0, m1); } catch (e) { }
        P.cursor((m0 + m1) / 2);
      };
      msBox.addEventListener('click', e => zoomMs(e.target.closest('.ms-pill')));
      msBox.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { const b = e.target.closest('.ms-pill'); if (b) { e.preventDefault(); zoomMs(b); } } });
    }
    P.$('.rl-pick').addEventListener('click', e => {
      const rp = e.target.closest('.rl-ref-pill');
      if (rp && rp.dataset.ref) { P.pick('ref', rp.dataset.ref); return; }
      const b = e.target.closest('button'); if (!b || b.disabled) return;
      if (b.dataset.page) return P.page(b.dataset.page);
      if (b.dataset.row === 'ref') return P.cycleRef();
      if (b.dataset.lap) P.pick(b.dataset.row, b.dataset.lap);
    });
    P.$('.rl-pick').addEventListener('keydown', e => {
      if (e.key !== 'Enter' && e.key !== ' ') return;
      const rp = e.target.closest('.rl-ref-pill');
      if (rp && rp.dataset.ref) { e.preventDefault(); P.pick('ref', rp.dataset.ref); }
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
    P.closeSplitVideo();
    clearTimeout(P.svNoticeTimer); P.svNoticeTimer = 0;
    clearTimeout(P.hudTimer); P.hudTimer = 0;
    P.live = false; P.token++; P.pending = false; clearTimeout(P.retryT); P.retryT = 0;
    P.offs.forEach(f => { try { f(); } catch (e) { } }); P.offs = [];
    try { if (P.C && P.C.unmount) P.C.unmount(); } catch (e) { }
    try { if (P.M && P.M.unmount) P.M.unmount(); } catch (e) { }
    P.chart = P.map = P.C = P.M = null;
    if (P.el) P.el.replaceChildren();
    P.el = null;
  },

  id() { return P.opts.id || (typeof P.opts.at === 'string' && P.opts.at && !/^\d+$/.test(P.opts.at) ? P.opts.at : '') || 'last'; },
  reviewUrl() {
    if (P.opts.id) return '/api/review?id=' + encodeURIComponent(P.opts.id);
    if (typeof P.opts.at === 'string' && P.opts.at && !/^\d+$/.test(P.opts.at)) return '/api/review?id=' + encodeURIComponent(P.opts.at);
    if (P.opts.at && +P.opts.at > 0) return '/api/review?id=last&at=' + Math.round(+P.opts.at);
    return '/api/review?id=last';
  },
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
    try { rv = await P.ctx.data.json(P.reviewUrl(), ttl); }
    catch (e) { if (t !== P.token || !P.live) return; P.err = true; P.draw(); return; }
    if (t !== P.token || !P.live) return;
    P.err = false; P.rv = rv || {};
    P.draw();
    if (P.rv.state === 'ready' && P.laps().length) {
      P.loadRecVideo();
      const s = P.choose();
      P.sel = s; P.drawPick(); await P.loadPair();
    }
  },
  async loadRecVideo() {
    const sid = (P.session() && P.session().id) || P.id();
    if (!sid || sid === 'last') return;
    const rt = (P.recToken = (P.recToken || 0) + 1);
    try {
      const rec = await P.ctx.data.json('/api/rec/for?id=' + encodeURIComponent(sid), 30000).catch(() => null);
      if (rt !== P.recToken || !P.live) return;
      P.recVideo = rec && rec.ok && rec.id ? rec : null;
      P.syncSplitBtn();
    } catch (e) {
      if (rt === P.recToken && P.live) { P.recVideo = null; P.syncSplitBtn(); }
    }
  },
  videoInfo() {
    const rv = P.rv || {}, laps = P.laps(), s = P.sel || {};
    const lapNo = num(s.lap) ? s.lap : null;
    const refNo = s.ref && /^\d+$/.test(String(s.ref)) ? +s.ref : null;
    const rec = P.recVideo;
    let clipId = (rec && rec.id) || (rv.clip && rv.clip.id) || (rv.video && rv.video.id) || '';
    const startMap = {};
    if (rec && Array.isArray(rec.laps)) {
      rec.laps.forEach(x => {
        if (x && num(x.n) && num(x.offset)) startMap[x.n] = x.offset;
        else if (x && num(x.n) && num(x.lapStart)) startMap[x.n] = x.lapStart;
      });
    }
    if (rv.clip && rv.clip.lapStarts && typeof rv.clip.lapStarts === 'object') {
      Object.keys(rv.clip.lapStarts).forEach(k => { const v = +rv.clip.lapStarts[k]; if (isFinite(v) && !(k in startMap)) startMap[+k] = v; });
    }
    if (rv.clip && Array.isArray(rv.clip.laps)) {
      rv.clip.laps.forEach(x => {
        const off = num(x && x.lapStart) ? x.lapStart : num(x && x.offset) ? x.offset : null;
        if (x && num(x.n) && off != null && !(x.n in startMap)) startMap[x.n] = off;
      });
    }
    laps.forEach(l => {
      if (!l || !num(l.n)) return;
      const c = l.clip;
      if (c && c.id && !clipId) clipId = c.id;
      const ls = num(l.lapStart) ? l.lapStart : (c && num(c.lapStart) ? c.lapStart : c && num(c.lapStartOffset) ? c.lapStartOffset : null);
      if (ls != null && !(l.n in startMap)) startMap[l.n] = ls;
    });
    const scanClips = arr => {
      (arr || []).forEach(c => {
        const cl = c && c.clip;
        if (!cl || !cl.id) return;
        if (!clipId) clipId = cl.id;
        const ln = num(c.lap) && c.lap > 0 ? c.lap : num(c.onLap) && c.onLap > 0 ? c.onLap : null;
        const ls = num(cl.lapStart) ? cl.lapStart : num(cl.lapStartOffset) ? cl.lapStartOffset : null;
        if (ln != null && ls != null && !(ln in startMap)) startMap[ln] = ls;
      });
    };
    scanClips(rv.cards);
    if (rv.race) { scanClips(rv.race.corners); if (rv.race.cleanAir) scanClips([rv.race.cleanAir]); }
    const lapStart = lapNo != null && num(startMap[lapNo]) ? startMap[lapNo] : null;
    const refStart = refNo != null && num(startMap[refNo]) ? startMap[refNo] : null;
    const hasTraces = !!(P.tr && P.tr.A && P.tr.A.t && P.tr.R && P.tr.R.t);
    let reason = '';
    if (!clipId) reason = 'NO RECORDED VIDEO FOR THIS SESSION';
    else if (refNo == null) reason = 'SELECT A SESSION LAP AS REFERENCE';
    else if (lapStart == null || refStart == null) reason = 'VIDEO MISSING LAP TIMESTAMPS';
    else if (!hasTraces) reason = 'WAITING FOR LAP TRACES';
    return { ready: !reason, clipId, lapNo, refNo, lapStart, refStart, reason };
  },
  syncSplitBtn() {
    const info = P.videoInfo();
    const btn = P.$('.rl-split-btn');
    if (btn) {
      btn.classList.toggle('ready', info.ready);
      btn.classList.toggle('dim', !info.ready);
      btn.title = info.ready ? 'Open distance-synced split-screen corner video comparator' : info.reason;
    }
    const hbtn = P.$('.rl-hud-btn');
    if (hbtn) {
      const canHud = info.ready || !!(info.clipId && info.lapNo != null && info.lapStart != null);
      const running = !!(P.hudState && P.hudState.state === 'running');
      hbtn.classList.toggle('ready', canHud && !running);
      hbtn.classList.toggle('dim', !canHud && !running);
      hbtn.disabled = running;
      hbtn.textContent = running ? ('HUD ' + Math.max(1, Math.min(99, P.hudState.progressPct || 1)) + '%') : 'HUD EXPORT';
      hbtn.title = canHud ? ('Burn 60 fps NVENC Broadcast HUD for Lap ' + info.lapNo) : (info.reason || 'NO RECORDED VIDEO FOR THIS LAP');
    }
  },
  async exportHudLap() {
    const info = P.videoInfo();
    const canHud = info.ready || !!(info.clipId && info.lapNo != null && info.lapStart != null);
    if (!canHud) {
      P.showSplitNotice(info.reason || 'NO RECORDED VIDEO FOR THIS LAP');
      return;
    }
    const targetId = P.session().id || info.clipId;
    const arg = targetId + '|lap=' + info.lapNo + '|layout=16x9';
    try {
      const res = await fetch('/api/do?c=hudburn&a=' + encodeURIComponent(arg), { cache: 'no-store' });
      if (!res.ok) {
        P.showSplitNotice('HUD EXPORT BUSY OR UNAVAILABLE');
        return;
      }
      P.hudState = { state: 'running', progressPct: 2, lap: info.lapNo, outUrl: '', error: '' };
      P.syncSplitBtn();
      P.drawHudPill();
      P.pollHud();
    } catch (e) {
      P.showSplitNotice('HUD EXPORT REQUEST FAILED');
    }
  },
  async cancelHudLap() {
    try { await fetch('/api/do?c=hudcancel', { cache: 'no-store' }); } catch (e) { }
    clearTimeout(P.hudTimer); P.hudTimer = 0;
    P.hudState = null;
    P.syncSplitBtn();
    P.drawHudPill();
  },
  async pollHud() {
    clearTimeout(P.hudTimer); P.hudTimer = 0;
    if (!P.live) return;
    try {
      const j = await P.ctx.data.json('/api/hud', 0);
      if (!P.live) return;
      P.hudState = j || null;
      P.syncSplitBtn();
      P.drawHudPill();
      if (j && j.state === 'running') {
        P.hudTimer = setTimeout(() => P.pollHud(), 900);
      }
    } catch (e) { }
  },
  drawHudPill() {
    const pill = P.$('.rl-hud-pill');
    if (!pill) return;
    const h = P.hudState;
    if (!h || h.state === 'idle') { pill.hidden = true; pill.innerHTML = ''; pill.className = 'rl-hud-pill'; return; }
    if (h.state === 'running') {
      const p = Math.max(1, Math.min(99, h.progressPct || 1));
      pill.className = 'rl-hud-pill busy';
      pill.innerHTML = '<span>HUD ' + p + '%' + (h.fps > 0 ? DOT + Math.round(h.fps) + ' FPS' : '') + '</span>' +
        '<button type="button" class="btn ghost rl-hud-x" data-hudcancel="1">STOP</button>';
      pill.hidden = false;
      return;
    }
    if (h.state === 'done' && h.outUrl) {
      pill.className = 'rl-hud-pill done';
      pill.innerHTML = '<span>HUD READY</span><a class="rl-hud-link" href="' + esc(h.outUrl) + '" target="_blank" rel="noopener">OPEN MP4</a>';
      pill.hidden = false;
      return;
    }
    if (h.state === 'error') {
      pill.className = 'rl-hud-pill err';
      pill.innerHTML = '<span>' + esc((h.error || 'HUD FAILED').toUpperCase()) + '</span>';
      pill.hidden = false;
      return;
    }
    pill.hidden = true;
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
    const modes = refModes(P.rv, lap.n);
    // Resolve symbolic ref ('prev', 'session') to the actual lap number
    if (refSel === 'prev') {
      const pm = modes.find(o => o.mode === 'PREV LAP');
      refSel = pm ? pm.v : null;
    } else if (refSel === 'session') {
      const sm = modes.find(o => o.mode === 'SESSION BEST');
      refSel = sm ? sm.v : null;
    }
    if (refSel === String(lap.n)) refSel = null;
    const m = modes.find(o => o.v === refSel);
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
    const isG61 = s.ref === 'g61-target' || s.ref === 'g61-pro';
    const g61Tier = s.ref === 'g61-pro' ? 'pro' : 'target';
    const trRefParam = isG61 ? '' : (s.ref ? '&ref=' + encodeURIComponent(s.ref) : '');
    const q = 'id=' + encodeURIComponent(id) + '&lap=' + s.lap + trRefParam;
    clearTimeout(P.retryT); P.retryT = 0;
    P.g61Ref = null; P.g61Note = '';
    P.busy(true);
    let buf = null, cj = null, libs = null, g61Res = null, working = false;
    try {
      const sess = P.session();
      const g61Prom = isG61
        ? P.ctx.data.json('/api/g61/ref?car=' + encodeURIComponent(sess.car || '') + '&track=' + encodeURIComponent(sess.track || '')
            + '&tier=' + g61Tier + (sess.best && num(sess.best.time) ? '&best=' + sess.best.time.toFixed(3) : '')
            + (sess.carId ? '&carId=' + encodeURIComponent(sess.carId) : '') + (sess.trackId ? '&trackId=' + encodeURIComponent(sess.trackId) : ''), 0).catch(() => null)
        : Promise.resolve(null);
      [buf, cj, libs, g61Res] = await Promise.all([
        fetch('/api/review/traces?' + q, { cache: 'no-store' }).then(r => { if (r.status === 202) { working = true; return null; } if (!r.ok) throw new Error('HTTP ' + r.status); return r.arrayBuffer(); }),
        P.ctx.data.json('/api/review/corners?' + q, P.pending ? 0 : 60000).catch(() => null),
        P.libsLoad(),
        g61Prom]);
    } catch (e) { if (t !== P.token || !P.live) return; P.busy(false); P.pending = false; P.tr = null; P.msgStack('TRACES NOT READ'); return; }
    if (t !== P.token || !P.live) return;
    if (working || (cj && cj.state === 'working')) {
      P.busy(false); P.pending = true; P.tr = null; P.msgStack('READING LAPS');
      if (!P.fallbackUsed) P.retryT = setTimeout(() => { P.retryT = 0; P.fallbackUsed = true; if (P.live && P.pending && t === P.token) P.loadPair(); }, 10000);
      return;
    }
    P.pending = false;
    P.busy(false);
    if (isG61) {
      const pick = g61Res && (g61Res[g61Tier] || g61Res.target || g61Res.pro);
      if (g61Res && g61Res.ok && pick && pick.trace) P.g61Ref = pick;
      else if (g61Res && g61Res.configured === false) P.g61Note = 'ADD G61 API TOKEN';
      else P.g61Note = (g61Res && g61Res.error ? String(g61Res.error) : 'NO G61 TRACE').toUpperCase();
    }
    try { P.tr = P.traces(readPwb(buf), s, P.g61Ref); } catch (e) { P.tr = null; P.msgStack('TRACES NOT READ'); return; }
    P.tbl = cj || null;
    P.unit = speedUnit(P.rv, cj);
    P.rows = cornerRows(cj);
    P.drawMicroSectors(); P.drawStack(libs); P.drawMap(libs); P.drawTable(); P.drawSum();
    P.syncSplitBtn();
    if (P.mapLens === 'gg') P.drawGG();
    if (!P.zoomedAtMount && num(+P.opts.corner) && P.opts.corner !== '' && P.opts.corner != null) { P.zoomedAtMount = true; P.toCorner(+P.opts.corner); }
    else P.cursor(P.cursorM);
  },

  // Resample a Garage 61 JSON trace array onto Paddock's 1 m Float32Array grid of length n
  resampleG61(src, n, stepMode) {
    if (!Array.isArray(src) || !src.length) return null;
    const out = new Float32Array(n), m = src.length;
    for (let i = 0; i < n; i++) {
      const f = i / Math.max(1, n - 1) * (m - 1);
      if (stepMode) { out[i] = src[Math.min(m - 1, Math.round(f))]; continue; }
      const lo = Math.floor(f), hi = Math.min(m - 1, lo + 1);
      out[i] = src[lo] + (src[hi] - src[lo]) * (f - lo);
    }
    return out;
  },

  // Separated 5 visual lanes: Delta, Speed, Brake % (with ABS shading), Throttle % (with amber Coasting bands), Steering (+ Gear)
  traces(pwb, s, g61Pick) {
    const h = pwb.head, a = pwb.arr, n = h.n, L = h.lengthM || h.metres || n - 1, step = L / Math.max(1, n - 1);
    const chans = h.channels || [];
    const key = rx => { const c = chans.find(c => rx.test(c.key)); return c ? c : null; };
    const cS = key(/^speed$/i), cT = key(/^throttle$/i), cB = key(/^brake$/i), cAbs = key(/^brakeabsactive$/i), cW = key(/^steer/i), cG = key(/^gear/i), cLat = key(/^lataccel$/i), cLon = key(/^longaccel$/i);
    const has = p => !!a[p + '.t'];
    const lap = p => {
      if (!has(p)) return null;
      const o = { t: a[p + '.t'] };
      o.speed = cS ? a[p + '.' + cS.key] : null; o.thr = cT ? a[p + '.' + cT.key] : null; o.brk = cB ? a[p + '.' + cB.key] : null;
      o.abs = cAbs ? a[p + '.' + cAbs.key] : null; o.steer = cW ? a[p + '.' + cW.key] : null; o.gear = cG ? a[p + '.' + cG.key] : null;
      o.lat = cLat ? a[p + '.' + cLat.key] : null; o.lon = cLon ? a[p + '.' + cLon.key] : null;
      return o;
    };
    const A = lap('lap');
    let R = null;
    if (g61Pick && g61Pick.trace) {
      const gt = g61Pick.trace;
      R = {
        t: P.resampleG61(gt.t, n, false),
        speed: P.resampleG61(gt.Speed, n, false),
        thr: P.resampleG61(gt.Throttle, n, false),
        brk: P.resampleG61(gt.Brake, n, false),
        abs: null,
        steer: P.resampleG61(gt.SteeringWheelAngle, n, false),
        gear: P.resampleG61(gt.Gear, n, true),
      };
    } else if (s.ref && s.ref !== 'g61-target' && s.ref !== 'g61-pro') {
      R = lap('ref');
    }
    const sp = String(cS && cS.unit || 'm/s').toLowerCase(), unit = speedUnit(P.rv);
    const toU = v => sp === 'm/s' ? v * MS_TO[unit] : (sp === unit ? v : sp === 'km/h' ? v / 3.6 * MS_TO[unit] : v / 2.2369363 * MS_TO[unit]);
    const map = (arr, f) => { if (!arr) return null; const o = new Float32Array(arr.length); for (let i = 0; i < arr.length; i++) o[i] = f(arr[i]); return o; };
    const pct = v => v <= 1.001 ? v * 100 : v, deg = v => v * 57.29578;
    const steerDeg = cW && /deg/i.test(cW.unit || '') ? (v => v) : deg;
    const lbl = {
      lap: 'LAP ' + s.lap,
      ref: s.ref === 'ever' ? 'PB' : s.ref === 'field' ? 'FIELD' : s.ref === 'g61-target' ? 'G61 TGT' : s.ref === 'g61-pro' ? 'G61 PRO' : 'LAP ' + s.ref,
    };
    const two = (f, mainCol) => [{ label: lbl.lap, color: mainCol || 'ink', data: f(A) }]
      .concat(R ? [{ label: lbl.ref, color: 'cyan', alpha: 0.85, dash: true, data: f(R) }] : []);
    let delta = null;
    if (R && R.t) { delta = new Float32Array(n); for (let i = 0; i < n; i++) delta[i] = A.t[i] - R.t[i]; }
    // Coasting dead-zone mask (Brake < 2% && Throttle < 5%) for amber shading on Throttle lane
    const coastMask = new Uint8Array(n);
    if (A.thr && A.brk) {
      for (let i = 0; i < n; i++) if (A.brk[i] < 0.02 && A.thr[i] < 0.05) coastMask[i] = 1;
    }
    const rows = [
      { key: 'delta', label: 'DELTA', unit: 's', kind: 'line', series: delta ? [{ label: lbl.lap + ' VS ' + lbl.ref, color: 'gold', data: delta }] : [], note: delta ? '' : 'NO REFERENCE' },
      { key: 'speed', label: 'SPEED', unit: unit, series: two(l => map(l.speed, toU), 'ink') },
      { key: 'brake', label: 'BRAKE', unit: '%', min: 0, max: 100, series: two(l => map(l.brk, pct), 'loss'), bands: A.abs ? [{ mask: A.abs, color: 'loss', alpha: 0.28 }] : [] },
      { key: 'throttle', label: 'THROTTLE', unit: '%', min: 0, max: 100, series: two(l => map(l.thr, pct), 'gain'), bands: [{ mask: coastMask, color: 'amber', alpha: 0.24 }] },
      { key: 'steer', label: 'STEERING', unit: 'deg', series: two(l => map(l.steer, steerDeg), 'ink') },
      { key: 'gear', label: 'GEAR', unit: '', kind: 'step', series: two(l => l.gear, 'ink') },
    ].map(r => { r.series = r.series.filter(x => x.data); return r; });
    const corners = (h.corners || []).map(c => ({ n: c.n, label: String(c.label || (c.official ? 'T' + c.official : 'T' + c.n)).toUpperCase(), name: c.name || '',
      p0: c.p0, pa: c.pa, p1: c.p1 > c.p0 ? c.p1 : 1, m0: c.p0 * L, ma: c.pa * L, m1: (c.p1 > c.p0 ? c.p1 : 1) * L }));
    const gg = P.buildGG(A, R, n, step, sp);
    return { L, n, step, A, R, rows, corners, delta, gg, head: h };
  },

  // Compute LatG / LonG friction-circle arrays from telemetry (LatAccel/LongAccel if present, else exact kinematics)
  buildGG(A, R, n, step, spUnit) {
    const toMs = spUnit === 'km/h' ? (1 / 3.6) : spUnit === 'mph' ? (1 / 2.2369363) : 1;
    const calc = L => {
      if (!L || !L.speed) return null;
      const lat = new Float32Array(n), lon = new Float32Array(n);
      const hasRaw = !!(L.lat && L.lon);
      const G_ACC = 9.80665;
      for (let i = 0; i < n; i++) {
        if (hasRaw) {
          lat[i] = Math.max(-2.6, Math.min(2.6, L.lat[i] / G_ACC));
          lon[i] = Math.max(-2.6, Math.min(2.6, L.lon[i] / G_ACC));
        } else {
          const i0 = Math.max(0, i - 2), i1 = Math.min(n - 1, i + 2);
          const v0 = L.speed[i0] * toMs, v1 = L.speed[i1] * toMs, vm = L.speed[i] * toMs;
          const ds = Math.max(1, (i1 - i0) * step);
          // Exact kinematic longitudinal acceleration: a = d(v^2 / 2) / ds
          lon[i] = Math.max(-2.4, Math.min(1.6, ((v1 * v1 - v0 * v0) / (2 * ds)) / G_ACC));
          const stRad = L.steer ? L.steer[i] : 0;
          // Smooth lateral G estimate from steering angle * v^2 (calibrated for GT/Formula steering ratios)
          lat[i] = Math.max(-2.4, Math.min(2.4, -(stRad * vm * vm) / 480));
        }
      }
      // 5-sample smoothing to eliminate differentiation jitter
      const sLat = new Float32Array(n), sLon = new Float32Array(n);
      for (let i = 0; i < n; i++) {
        let a = 0, b = 0, k = 0;
        for (let j = Math.max(0, i - 2); j <= Math.min(n - 1, i + 2); j++) { a += lat[j]; b += lon[j]; k++; }
        sLat[i] = a / k; sLon[i] = b / k;
      }
      return { lat: sLat, lon: sLon };
    };
    return { lap: calc(A), ref: calc(R) };
  },

  drawGG() {
    const cv = P.$('.rl-gg'), host = P.$('.rl-map-host');
    if (!cv || !host || !P.tr || !P.tr.gg || !P.tr.gg.lap) return;
    const w = Math.max(180, Math.floor(host.clientWidth || 278)), h = Math.max(140, Math.floor(host.clientHeight || 176));
    const dpr = window.devicePixelRatio || 1;
    if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(h * dpr)) {
      cv.width = Math.round(w * dpr); cv.height = Math.round(h * dpr);
      cv.style.width = w + 'px'; cv.style.height = h + 'px';
    }
    const g = cv.getContext('2d');
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    const cs = getComputedStyle(document.documentElement);
    const tok = k => cs.getPropertyValue('--' + k).trim();
    const col = { bg: tok('panel'), line: tok('line-strong'), rule: tok('line'), ink: tok('ink'), ink3: tok('ink-3'), gold: tok('gold'), gain: tok('gain'), loss: tok('loss'), amber: tok('amber'), cyan: tok('cyan'), font: tok('font') || 'sans-serif' };
    g.fillStyle = col.bg; g.fillRect(0, 0, w, h);
    const cx = w / 2, cy = h / 2, maxR = Math.min(w, h) * 0.43, maxG = 2.0;
    const px = lat => cx + (lat / maxG) * maxR;
    const py = lon => cy - (lon / maxG) * maxR;

    // 0.5g / 1.0g / 1.5g / 2.0g friction rings
    g.strokeStyle = col.rule; g.lineWidth = 1;
    [0.5, 1.0, 1.5, 2.0].forEach(ring => {
      const r = (ring / maxG) * maxR;
      g.beginPath(); g.arc(cx, cy, r, 0, Math.PI * 2); g.stroke();
    });
    g.beginPath(); g.moveTo(cx - maxR, cy); g.lineTo(cx + maxR, cy); g.moveTo(cx, cy - maxR); g.lineTo(cx, cy + maxR); g.stroke();
    g.font = '700 10px ' + col.font; g.fillStyle = col.ink3; g.textAlign = 'left'; g.textBaseline = 'middle';
    g.fillText('1G', cx + (1 / maxG) * maxR + 3, cy - 8);
    g.fillText('2G', cx + maxR + 3, cy - 8);
    g.textAlign = 'center'; g.fillText('THR', cx, 10); g.fillText('BRK', cx, h - 10);

    // Reference friction hull (prefer server refGg [latG, lonG, mode] if present, else trace kinematic ref)
    const srvRef = P.tbl && Array.isArray(P.tbl.refGg) && P.tbl.refGg.length ? P.tbl.refGg : null;
    const refGG = P.tr.gg.ref;
    if (srvRef || refGG) {
      const bins = 36, maxRad = new Float32Array(bins);
      if (srvRef) {
        for (let i = 0; i < srvRef.length; i++) {
          const pt = srvRef[i]; if (!Array.isArray(pt) || pt.length < 2) continue;
          const lx = +pt[0], ly = +pt[1], r = Math.hypot(lx, ly);
          if (!isFinite(r) || r < 0.05) continue;
          const ang = Math.atan2(ly, lx);
          const bi = ((Math.floor((ang + Math.PI) / (2 * Math.PI) * bins) % bins) + bins) % bins;
          if (r > maxRad[bi]) maxRad[bi] = r;
        }
      } else {
        for (let i = 0; i < P.tr.n; i++) {
          const lx = refGG.lat[i], ly = refGG.lon[i], r = Math.hypot(lx, ly);
          if (!isFinite(r) || r < 0.05) continue;
          const ang = Math.atan2(ly, lx);
          const bi = ((Math.floor((ang + Math.PI) / (2 * Math.PI) * bins) % bins) + bins) % bins;
          if (r > maxRad[bi]) maxRad[bi] = r;
        }
      }
      g.save();
      g.setLineDash([4, 3]); g.strokeStyle = col.cyan; g.lineWidth = 1.6; g.globalAlpha = 0.85;
      g.beginPath();
      let started = false;
      for (let b = 0; b <= bins; b++) {
        const bi = b % bins, r = Math.min(maxG, maxRad[bi]);
        if (r <= 0.05) continue;
        const ang = -Math.PI + (bi + 0.5) / bins * 2 * Math.PI;
        const x = px(Math.cos(ang) * r), y = py(Math.sin(ang) * r);
        if (!started) { g.moveTo(x, y); started = true; } else g.lineTo(x, y);
      }
      if (started) g.closePath();
      g.stroke(); g.restore();
    }

    // Lap scatter trace colored by pedal state (prefer server gg [latG, lonG, mode] when available)
    const srvLap = P.tbl && Array.isArray(P.tbl.gg) && P.tbl.gg.length ? P.tbl.gg : null;
    const lapGG = P.tr.gg.lap, A = P.tr.A;
    g.globalAlpha = 0.68;
    if (srvLap) {
      for (let i = 0; i < srvLap.length; i++) {
        const pt = srvLap[i]; if (!Array.isArray(pt) || pt.length < 2) continue;
        const x = px(+pt[0]), y = py(+pt[1]), mode = pt[2] | 0;
        g.fillStyle = (mode === 1 || mode === 4) ? col.loss : (mode === 2 || mode === 3) ? col.gain : col.amber;
        g.fillRect(x - 1.3, y - 1.3, 2.6, 2.6);
      }
    } else {
      const stepI = Math.max(1, Math.floor(P.tr.n / 420));
      for (let i = 0; i < P.tr.n; i += stepI) {
        const x = px(lapGG.lat[i]), y = py(lapGG.lon[i]);
        const br = A.brk ? A.brk[i] : 0, th = A.thr ? A.thr[i] : 0;
        g.fillStyle = br >= 0.05 ? col.loss : th >= 0.1 ? col.gain : col.amber;
        g.fillRect(x - 1.2, y - 1.2, 2.4, 2.4);
      }
    }
    g.globalAlpha = 1;

    // Live cursor dot synced with trace cursor
    let curLat = 0, curLon = 0;
    if (srvLap && P.tr.L > 0) {
      const si = Math.max(0, Math.min(srvLap.length - 1, Math.round((P.cursorM / P.tr.L) * (srvLap.length - 1))));
      curLat = +srvLap[si][0] || 0; curLon = +srvLap[si][1] || 0;
    } else {
      const ci = Math.max(0, Math.min(P.tr.n - 1, Math.round(P.cursorM / P.tr.step)));
      curLat = lapGG.lat[ci]; curLon = lapGG.lon[ci];
    }
    const curX = px(curLat), curY = py(curLon);
    g.beginPath(); g.arc(curX, curY, 7, 0, Math.PI * 2); g.fillStyle = col.bg; g.fill();
    g.beginPath(); g.arc(curX, curY, 4.5, 0, Math.PI * 2); g.fillStyle = col.gold; g.fill();
    const mag = Math.hypot(curLat, curLon);
    g.font = '700 11px ' + col.font; g.textAlign = 'right'; g.textBaseline = 'top'; g.fillStyle = col.ink;
    g.fillText(mag.toFixed(2) + 'G', w - 8, 6);
  },

  // 24-Micro-Sector Timing Ribbon directly above the trace stack (prefers server microSectors when present)
  drawMicroSectors() {
    const box = P.$('.rl-msect'); if (!box || !P.tr) return;
    const N = 24, tr = P.tr, L = tr.L || 1, segM = L / N;
    const srv = P.tbl && Array.isArray(P.tbl.microSectors) && P.tbl.microSectors.length === N ? P.tbl.microSectors : null;
    const pills = [];
    for (let i = 0; i < N; i++) {
      const m0 = i * segM, m1 = (i + 1) * segM;
      const i0 = Math.min(tr.n - 1, Math.round(m0 / tr.step));
      const i1 = Math.min(tr.n - 1, Math.round(m1 / tr.step));
      let cls = 'nt', tip = 'S' + (i + 1);
      const dd = srv && num(srv[i]) ? srv[i] : (tr.delta && i1 > i0 ? (tr.delta[i1] - tr.delta[i0]) : null);
      if (dd != null) {
        if (dd <= -0.025) cls = 'pu';
        else if (dd < -0.005) cls = 'gn';
        else if (dd > 0.035) cls = 'ls';
        else if (dd > 0.008) cls = 'am';
        tip += ' ' + Fmt().delta(dd) + 's';
      }
      pills.push('<span role="button" tabindex="0" class="ms-pill ' + cls + '" data-ms="' + i + '" data-m0="' + m0.toFixed(1) + '" data-m1="' + m1.toFixed(1) + '" title="' + esc(tip) + '"></span>');
    }
    box.innerHTML = '<span class="ms-lbl">24 MICRO-SECTORS</span><div class="ms-bar">' + pills.join('') + '</div>';
  },

  // ---------------------------------------------------------------- the cursor, zoom and the deck
  corner(n) { return P.tr ? P.tr.corners.find(c => c.n === n) || null : null; },
  cornerAt(m) { if (!P.tr) return null; const c = P.tr.corners; return c.find(x => m >= x.m0 && m <= x.m1) || null; },
  // the chart's cursor moved (its drag, its wheel, our deck): the map dot and the table follow
  syncZoomBtn() {
    const btn = P.$('.rl-reset'); if (!btn || !P.tr) return;
    const rg = (P.C && P.C.range) || P.range;
    const zoomed = !!(rg && (rg[1] - rg[0]) < P.tr.L - 2);
    btn.hidden = !zoomed;
  },
  follow(m) {
    if (!P.tr) return;
    P.cursorM = Math.max(0, Math.min(P.tr.L, m));
    try { if (P.M && P.M.cursor) P.M.cursor(P.cursorM / P.tr.L); } catch (e) { }
    if (P.mapLens === 'gg') P.drawGG();
    const c = P.cornerAt(P.cursorM); P.mark(c ? c.n : null);
    P.deltaTone();
    P.syncZoomBtn();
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
    if (P.M && P.mapLens === 'corner' && P.M.zoomCorner) { try { P.M.zoomCorner(n); } catch (e) { } }
    P.cursor(c.ma);
    const r = P.$('.rl-tbl tr[data-n="' + n + '"]'), box = P.$('.rl-tblbox');
    if (r && box) {
      const head = (P.$('.rl-tbl thead') || {}).offsetHeight || 0, top = r.offsetTop - head, bot = r.offsetTop + r.offsetHeight;
      if (top < box.scrollTop) box.scrollTop = top; else if (bot > box.scrollTop + box.clientHeight) box.scrollTop = bot - box.clientHeight;
    }
  },
  wholeLap() { if (!P.tr) return; P.range = null; try { if (P.C && P.C.zoomLap) P.C.zoomLap(); else if (P.C && P.C.setRange) P.C.setRange(0, P.tr.L); } catch (e) { } P.syncZoomBtn(); },
  zoomBy(f) {
    if (!P.tr) return;
    const L = P.tr.L, cur = P.range || [0, L], w = Math.min(L, Math.max(40, (cur[1] - cur[0]) * f));
    if (w >= L - 1) return P.wholeLap();
    let a = P.cursorM - w / 2; a = Math.max(0, Math.min(L - w, a));
    P.range = [a, a + w];
    try { if (P.C && P.C.setRange) P.C.setRange(a, a + w); } catch (e) { }
    P.syncZoomBtn();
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
    m.hidden = !text; m.innerHTML = text ? '<p class="rl-say">' + esc(text) + '</p>' + (sub ? '<p class="rl-sub">' + esc(sub) + '</p>' : '') + '<button type="button" class="btn rl-back-msg">← OVERVIEW</button>' : '';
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
    if (P.err && !rv) return P.msg('PADDOCK OFFLINE');
    if (P.err) return;                                // offline with a review on screen: it stays, greyed
    if (!rv || rv.state === 'working') return P.msg('READING LAPS');
    if (!P.laps().length) return P.msg('NO FULL LAP', 'TRACES AFTER 1 LAP');
    P.msg(null);
    const titleEl = P.$('.rl-sess-title'), s = P.session();
    if (titleEl) titleEl.textContent = [s.track, s.car, s.type].filter(Boolean).join(DOT).toUpperCase();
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
    const modes = refModes(P.rv, P.sel.lap);
    const refPills = modes.map(o => {
      const on = o.v === P.sel.ref;
      const tStr = num(o.time) ? ' ' + F.lap(o.time) : '';
      return '<span role="button" tabindex="0" class="rl-ref-pill' + (on ? ' on' : '') + (o.g61 ? ' g61' : '') + '" data-ref="' + esc(o.v) + '">' + esc(o.mode + tStr) + '</span>';
    }).join('');
    box.innerHTML = '<div class="row"><span class="lbl">THIS LAP</span><div class="laps">' + lapRow + '</div></div>' +
      '<div class="row ref-row"><span class="lbl">REFERENCE</span><div class="laps rl-refs">' + (refPills || '<span class="rl-noref-lbl">NO REFERENCE</span>') + '</div></div>';
  },
  // stat pairs (W2): LAP 7 1:34.210 · VS LAP 9 1:33.832 · +0.378, and OPTIMAL 1:33.412
  drawSum() {
    const vs = P.$('.rl-vs'), op = P.$('.rl-opt'); if (!vs) return;
    const F = Fmt(), laps = P.laps(), a = laps.find(l => l.n === P.sel.lap), ref = P.refInfo();
    const fr = P.rv && P.rv.fieldRef;
    const isG61 = P.sel.ref === 'g61-target' || P.sel.ref === 'g61-pro';
    const r = isG61 ? (P.g61Ref ? { n: 0, time: P.g61Ref.lapTime, g61: true, driver: P.g61Ref.driver, tier: P.sel.ref === 'g61-pro' ? 'PRO' : 'TARGET' } : null)
      : P.sel.ref === 'ever' ? { n: 0, time: ref && ref.time, ever: true }
      : P.sel.ref === 'field' ? (fr ? { n: 0, time: fr.time, field: true } : null)
      : laps.find(l => String(l.n) === P.sel.ref);
    let h = '';
    if (a && noTime(a)) h = pairHtml('LAP ' + a.n, 'NO TIME');
    else if (a) {
      h = pairHtml('LAP ' + a.n, F.lap(a.time)) + (a.counted ? '' : pairHtml('', lapWord(a), 'why'));
      if (r) {
        const rLbl = r.g61 ? ('VS G61 ' + r.tier + (r.driver ? ' · ' + String(r.driver).toUpperCase() : ''))
          : r.ever ? 'VS PB' + (ref && num(ref.date) ? ' ' + dayWord(ref.date).toUpperCase() : '')
          : r.field ? 'VS FIELD' : 'VS LAP ' + r.n;
        h += pairHtml(rLbl, noTime(r) ? 'NO TIME' : F.lap(r.time));
        if (num(a.time) && num(r.time) && !noTime(r)) { const d = a.time - r.time; h += '<b class="' + (d > 0.0005 ? 'loss' : d < -0.0005 ? 'gain' : '') + '">' + esc(F.delta(d)) + '</b>'; }
      } else if (isG61 && P.g61Note) {
        h += '<span class="k">' + esc(P.g61Note) + '</span>';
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
    const box = P.$('.rl-map-canvas'); if (!box || !P.tr) return;
    const Map = libs && libs.Map, mp = (P.rv && P.rv.map) || {};
    if (!Map || !Map.mount) { if (!box.firstChild) { const p = document.createElement('p'); p.className = 'rl-chartmsg'; p.textContent = 'NO MAP'; box.appendChild(p); } return; }
    try {
      if (!P.M) {
        box.replaceChildren();
        const host = P.$('.rl-map-host');
        const mw = Math.max(200, Math.floor((host && host.clientWidth) || 280)), mh = Math.max(140, Math.floor((host && host.clientHeight) || 170));
        P.map = Map.mount(box, { key: mp.key || '', id: mp.id, size: { w: mw, h: mh }, hideLabels: true });
        P.M = P.map && typeof P.map.cursor === 'function' ? P.map : Map;
        if (P.M.onHover) P.M.onHover(p => { if (P.tr) P.cursor(p * P.tr.L); });
        if (P.M.onCornerClick) P.M.onCornerClick(c => { if (c && c.n != null) P.toCorner(c.n); });
      }
      if (P.M.setData) P.M.setData(P.liveMapData(mp));
      if (P.M.colour) P.M.colour(P.gain());
      if (P.M.setLens && P.mapLens !== 'gg') P.M.setLens(P.mapLens || 'delta');
    } catch (e) { console.error(e); }
  },
  // Live 5m fixed-scale delta5m, pedal5m, speed5m derived from the active lap pair + review GPS & corners
  liveMapData(mp) {
    const tr = P.tr, L = tr.L || 1, bins = Math.max(1, Math.ceil(L / 5));
    const delta5m = new Array(bins).fill(0), pedal5m = new Array(bins).fill(0), speed5m = new Array(bins).fill(0);
    const toU = P.unit === 'km/h' ? 3.6 : 2.2369363;
    for (let k = 0; k < bins; k++) {
      const i0 = Math.min(tr.n - 1, Math.round((k * 5) / tr.step));
      const i1 = Math.min(tr.n - 1, Math.round(((k + 1) * 5) / tr.step));
      const im = Math.min(tr.n - 1, (i0 + i1) >> 1);
      if (tr.delta && i1 > i0) {
        const rate = -(tr.delta[i1] - tr.delta[i0]) / Math.max(1, (i1 - i0) * tr.step);
        delta5m[k] = Math.max(-0.004, Math.min(0.004, rate));
      }
      const br = tr.A.brk ? tr.A.brk[im] : 0, th = tr.A.thr ? tr.A.thr[im] : 0;
      pedal5m[k] = (br >= 0.02 && th >= 0.05) ? 4 : (br >= 0.02 ? 1 : (th >= 0.85 ? 2 : (th >= 0.05 ? 3 : 0)));
      speed5m[k] = tr.A.speed ? Math.round(tr.A.speed[im] * toU) : 0;
    }
    return { delta5m, pedal5m, speed5m, corners: mp.corners || tr.corners, gps: mp.gps || null };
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
  // Upgraded 10-column Corner Breakdown Table:
  // CORNER | Δ TIME | Δ BRAKE (m/ft) | PEAK BRK | TRAIL (ms) | COAST (ms) | V-MIN (Δ) | Δ THR-ON (m/ft) | EXIT +100M (Δ) | LINE OFFSET
  drawTable() {
    const t = P.$('.rl-tbl'); if (!t) return;
    const hasRef = !!P.sel.ref, u = P.unit, du = distUnit(u), F = Fmt(), MINUS = '−';
    const showLineOffset = P.rows.some(r => r && r.lap && num(r.lap.apexOffM));
    const colSpan = showLineOffset ? 10 : 9;
    const dM = v => { if (!num(v)) return F.none; const r = Math.round(dist(v, u)); return (r > 0 ? '+' : r < 0 ? MINUS : '') + Math.abs(r); };
    const head = '<tr><th>CORNER</th><th class="num">Δ TIME</th><th class="num">Δ BRAKE (' + du.toUpperCase() + ')</th>' +
      '<th class="num">PEAK BRK</th><th class="num">TRAIL (MS)</th><th class="num">COAST (MS)</th>' +
      '<th class="num">V-MIN (' + esc(u.toUpperCase()) + ')</th><th class="num">Δ THR-ON (' + du.toUpperCase() + ')</th>' +
      '<th class="num">EXIT +100M</th>' + (showLineOffset ? '<th class="num">LINE OFFSET (' + du.toUpperCase() + ')</th>' : '') + '</tr>';
    const body = P.rows.map(r => {
      const L = r.lap, R = r.ref;
      const dt = diff('time', L.time, R.time);
      const dBrk = diff('brakeM', L.brakeM, R.brakeM);
      const dMin = diff('minSpeed', L.minSpeed, R.minSpeed);
      const dThr = diff('thrOnM', L.thrOnM != null ? L.thrOnM : L.pickupM, R.thrOnM != null ? R.thrOnM : R.pickupM);
      const dEx = diff('exitSpeed', L.exitSpeed, R.exitSpeed);
      const pkCls = num(L.peakBrakePct) && num(R.peakBrakePct) && R.peakBrakePct - L.peakBrakePct >= 12 ? 'loss' : '';
      const pkTxt = num(L.peakBrakePct) && L.peakBrakePct > 2 ? (Math.round(L.peakBrakePct) + '%' + (hasRef && num(R.peakBrakePct) ? ' <span class="ref">/' + Math.round(R.peakBrakePct) + '</span>' : '')) : F.none;
      const trlCls = num(L.trailBrakeMs) && num(R.trailBrakeMs) && R.trailBrakeMs - L.trailBrakeMs >= 150 ? 'loss' : '';
      const trlTxt = num(L.trailBrakeMs) ? Math.round(L.trailBrakeMs) + (hasRef && num(R.trailBrakeMs) ? ' <span class="ref">/' + Math.round(R.trailBrakeMs) + '</span>' : '') : F.none;
      const cstCls = num(L.coastMs) && L.coastMs >= 200 ? 'loss' : num(L.coastMs) && L.coastMs >= 120 ? 'amb' : '';
      const cstTxt = num(L.coastMs) ? String(Math.round(L.coastMs)) : F.none;
      const vminTxt = num(L.minSpeed) ? (L.minSpeed.toFixed(1) + (hasRef && num(dMin.d) ? ' <span class="d ' + dMin.cls + '">(' + (dMin.d > 0 ? '+' : dMin.d < 0 ? MINUS : '') + Math.abs(dMin.d).toFixed(1) + ')</span>' : '')) : F.none;
      const exitTxt = num(L.exitSpeed) ? (L.exitSpeed.toFixed(1) + (hasRef && num(dEx.d) ? ' <span class="d ' + dEx.cls + '">(' + (dEx.d > 0 ? '+' : dEx.d < 0 ? MINUS : '') + Math.abs(dEx.d).toFixed(1) + ')</span>' : '')) : F.none;
      const offCls = num(L.apexOffM) && Math.abs(L.apexOffM) >= 1.5 ? 'loss' : num(L.apexOffM) && Math.abs(L.apexOffM) >= 0.8 ? 'amb' : '';
      const offVal = num(L.apexOffM) ? Math.abs(dist(L.apexOffM, u)) : null;
      const offTxt = num(L.apexOffM) ? (Math.abs(L.apexOffM) >= 0.2 ? offVal.toFixed(1) + ' ' + du.toUpperCase() + ' ' + (L.apexOffM > 0 ? 'L' : 'R') : 'ON LINE') : F.none;
      const cnLabel = String(r.label).toUpperCase() + (r.name && r.name.toUpperCase() !== String(r.label).toUpperCase() ? ' · ' + String(r.name).toUpperCase() : '');
      return '<tr data-n="' + r.n + '"><td class="cn">' + esc(cnLabel) + '</td>' +
        '<td class="num d ' + dt.cls + '">' + (hasRef && num(dt.d) ? esc(F.delta(dt.d)) : (num(L.time) ? esc(F.time(L.time)) : F.none)) + '</td>' +
        '<td class="num d ' + dBrk.cls + '">' + (hasRef && num(dBrk.d) ? esc(dM(dBrk.d)) : F.none) + '</td>' +
        '<td class="num d ' + pkCls + '">' + pkTxt + '</td>' +
        '<td class="num d ' + trlCls + '">' + trlTxt + '</td>' +
        '<td class="num d ' + cstCls + '">' + cstTxt + '</td>' +
        '<td class="num">' + vminTxt + '</td>' +
        '<td class="num d ' + dThr.cls + '">' + (hasRef && num(dThr.d) ? esc(dM(dThr.d)) : F.none) + '</td>' +
        '<td class="num">' + exitTxt + '</td>' +
        (showLineOffset ? '<td class="num d ' + offCls + '">' + esc(offTxt) + '</td>' : '') + '</tr>';
    }).join('');
    t.innerHTML = '<thead>' + head + '</thead><tbody>' + (body || '<tr><td colspan="' + colSpan + '" class="none">NO CORNER MAP</td></tr>') + '</tbody>';
    P.mark(P.active);
  },
  mark(n) {
    P.active = n;
    if (!P.el) return;
    P.el.querySelectorAll('.rl-tbl tr.on').forEach(r => r.classList.remove('on'));
    if (n != null) { const r = P.$('.rl-tbl tr[data-n="' + n + '"]'); if (r) r.classList.add('on'); }
  },

  // ---------------------------------------------------------------- Distance-Synced Split-Screen Corner Video Comparator
  showSplitNotice(text) {
    const root = P.$('.rl'); if (!root) return;
    let el = root.querySelector('.rl-sv-notice');
    if (!el) {
      el = document.createElement('div');
      el.className = 'rl-sv-notice';
      root.appendChild(el);
    }
    el.innerHTML = '<span>' + esc(text) + '</span><button type="button" class="btn ghost sv-nclose">DISMISS</button>';
    el.querySelector('.sv-nclose').addEventListener('click', () => { clearTimeout(P.svNoticeTimer); el.remove(); });
    clearTimeout(P.svNoticeTimer);
    P.svNoticeTimer = setTimeout(() => { if (el.parentNode) el.remove(); }, 4200);
  },

  openSplitVideo() {
    const info = P.videoInfo();
    if (!info.ready) {
      P.showSplitNotice(info.reason || 'NO RECORDED VIDEO FOR THIS SESSION');
      return;
    }
    P.closeSplitVideo();
    const root = P.$('.rl'), tr = P.tr, F = Fmt(), laps = P.laps();
    if (!root || !tr) return;
    const lapRec = laps.find(l => l.n === info.lapNo), refRec = laps.find(l => l.n === info.refNo);
    const lapTimeTxt = lapRec && num(lapRec.time) ? F.lap(lapRec.time) : '';
    const refTimeTxt = refRec && num(refRec.time) ? F.lap(refRec.time) : '';
    const s = P.session(), du = distUnit(P.unit), uSpd = P.unit.toUpperCase();
    const L = tr.L || 1, corners = tr.corners || [];
    const srcPrimary = '/api/rec/session-video?id=' + encodeURIComponent(info.clipId);
    const srcFallback = '/api/library/video?id=' + encodeURIComponent(info.clipId);

    const modal = document.createElement('div');
    modal.className = 'rl-sv';
    modal.setAttribute('role', 'dialog');
    modal.setAttribute('aria-label', 'Split-Screen Corner Video Comparator');
    const cornerPills = '<button type="button" class="sv-cpill on" data-cn="all">FULL LAP</button>' +
      corners.map(c => '<button type="button" class="sv-cpill" data-cn="' + esc(c.n) + '">' + esc(c.label) + '</button>').join('');

    const telDeck = (side) =>
      '<div class="sv-tel sv-tel-' + side + '">' +
        '<div class="sv-stat"><span class="k">SPEED</span><b class="v sv-spd-' + side + '">0</b><em class="u">' + esc(uSpd) + '</em></div>' +
        '<div class="sv-barbox"><div class="sv-bar-h"><span class="k">BRAKE</span><b class="sv-brk-v-' + side + '">0%</b></div><div class="sv-track"><i class="sv-fill brk sv-brk-b-' + side + '"></i></div></div>' +
        '<div class="sv-barbox"><div class="sv-bar-h"><span class="k">THROTTLE</span><b class="sv-thr-v-' + side + '">0%</b></div><div class="sv-track"><i class="sv-fill thr sv-thr-b-' + side + '"></i></div></div>' +
        '<div class="sv-stat"><span class="k">STEER</span><b class="v sv-str-' + side + '">0°</b></div>' +
        '<div class="sv-stat"><span class="k">' + (side === 'ref' ? 'LAP TIME' : 'ΔT') + '</span><b class="v sv-dt-' + side + '">–</b></div>' +
      '</div>';

    modal.innerHTML =
      '<div class="sv-head">' +
        '<div class="sv-title-box">' +
          '<span class="sv-title">SPLIT-SCREEN CORNER COMPARATOR</span>' +
          '<span class="sv-sub">' + esc([s.track, s.car].filter(Boolean).join(DOT).toUpperCase()) + '</span>' +
        '</div>' +
        '<div class="sv-corners">' + cornerPills + '</div>' +
        '<button type="button" class="btn sv-close">CLOSE</button>' +
      '</div>' +
      '<div class="sv-stage">' +
        '<div class="sv-pane ref">' +
          '<div class="sv-phead"><span class="sv-badge ref">REFERENCE</span><b>LAP ' + esc(info.refNo) + (refTimeTxt ? DOT + esc(refTimeTxt) : '') + '</b></div>' +
          '<div class="sv-vwrap"><video class="sv-vid sv-vid-ref" playsinline muted preload="auto"></video><div class="sv-verr" hidden>VIDEO UNAVAILABLE</div></div>' +
          telDeck('ref') +
        '</div>' +
        '<div class="sv-pane lap">' +
          '<div class="sv-phead"><span class="sv-badge lap">YOUR LAP</span><b>LAP ' + esc(info.lapNo) + (lapTimeTxt ? DOT + esc(lapTimeTxt) : '') + '</b></div>' +
          '<div class="sv-vwrap"><video class="sv-vid sv-vid-lap" playsinline muted preload="auto"></video><div class="sv-verr" hidden>VIDEO UNAVAILABLE</div></div>' +
          telDeck('lap') +
        '</div>' +
      '</div>' +
      '<div class="sv-ctrl">' +
        '<button type="button" class="btn sv-play">PLAY</button>' +
        '<div class="sv-spds">' +
          '<button type="button" class="sv-spdb" data-spd="0.25">0.25×</button>' +
          '<button type="button" class="sv-spdb" data-spd="0.5">0.5×</button>' +
          '<button type="button" class="sv-spdb on" data-spd="1">1.0×</button>' +
        '</div>' +
        '<div class="sv-scrub">' +
          '<span class="sv-dist-cur">0 ' + esc(du.toUpperCase()) + '</span>' +
          '<input type="range" class="sv-slider" min="0" max="' + L.toFixed(1) + '" step="0.5" value="0" aria-label="Track distance scrubber">' +
          '<span class="sv-dist-end">' + Math.round(dist(L, P.unit)) + ' ' + esc(du.toUpperCase()) + '</span>' +
        '</div>' +
      '</div>';

    root.appendChild(modal);
    const vRef = modal.querySelector('.sv-vid-ref'), vLap = modal.querySelector('.sv-vid-lap');
    const slider = modal.querySelector('.sv-slider'), playBtn = modal.querySelector('.sv-play');
    const curLbl = modal.querySelector('.sv-dist-cur'), endLbl = modal.querySelector('.sv-dist-end');

    const wireVideo = (vid, errEl) => {
      vid.addEventListener('error', () => {
        if (!vid.dataset.fb) {
          vid.dataset.fb = '1';
          vid.src = srcFallback;
          vid.load();
        } else if (errEl) {
          errEl.hidden = false;
        }
      });
      vid.addEventListener('loadedmetadata', () => { if (P.sv) P.syncSplitAt(P.sv.distM, true); });
      vid.src = srcPrimary;
    };
    wireVideo(vRef, modal.querySelector('.sv-pane.ref .sv-verr'));
    wireVideo(vLap, modal.querySelector('.sv-pane.lap .sv-verr'));

    const spChan = (tr.head && tr.head.channels || []).find(c => /^speed$/i.test(c.key));
    const spUnit = String((spChan && spChan.unit) || 'm/s').toLowerCase();
    const toDispSpd = v => {
      if (!num(v)) return 0;
      return spUnit === 'm/s' ? v * MS_TO[P.unit] : (spUnit === P.unit ? v : spUnit === 'km/h' ? v / 3.6 * MS_TO[P.unit] : v / 2.2369363 * MS_TO[P.unit]);
    };
    const stChan = (tr.head && tr.head.channels || []).find(c => /^steer/i.test(c.key));
    const toDeg = stChan && /deg/i.test(stChan.unit || '') ? (v => v) : (v => v * 57.29578);

    const onKey = e => {
      if (!P.sv) return;
      if (e.key === 'Escape') { e.preventDefault(); P.closeSplitVideo(); }
      else if (e.key === ' ') { e.preventDefault(); P.toggleSplitPlay(); }
      else if (e.key === 'ArrowLeft') { e.preventDefault(); P.setSplitPlaying(false); P.syncSplitAt(Math.max(P.sv.dMin, P.sv.distM - 10), true); }
      else if (e.key === 'ArrowRight') { e.preventDefault(); P.setSplitPlaying(false); P.syncSplitAt(Math.min(P.sv.dMax, P.sv.distM + 10), true); }
    };
    document.addEventListener('keydown', onKey, true);

    P.sv = {
      modal, vRef, vLap, slider, playBtn, curLbl, endLbl,
      tr, L, du: du.toUpperCase(),
      lapStart: info.lapStart, refStart: info.refStart,
      dMin: 0, dMax: L, distM: 0, speed: 1, playing: false,
      raf: 0, lastTs: 0, lastSeekTs: 0, activeCorner: 'all',
      toDispSpd, toDeg,
      keyOff: () => document.removeEventListener('keydown', onKey, true),
      els: {
        spdRef: modal.querySelector('.sv-spd-ref'), spdLap: modal.querySelector('.sv-spd-lap'),
        brkVRef: modal.querySelector('.sv-brk-v-ref'), brkVLap: modal.querySelector('.sv-brk-v-lap'),
        brkBRef: modal.querySelector('.sv-brk-b-ref'), brkBLap: modal.querySelector('.sv-brk-b-lap'),
        thrVRef: modal.querySelector('.sv-thr-v-ref'), thrVLap: modal.querySelector('.sv-thr-v-lap'),
        thrBRef: modal.querySelector('.sv-thr-b-ref'), thrBLap: modal.querySelector('.sv-thr-b-lap'),
        strRef: modal.querySelector('.sv-str-ref'), strLap: modal.querySelector('.sv-str-lap'),
        dtRef: modal.querySelector('.sv-dt-ref'), dtLap: modal.querySelector('.sv-dt-lap'),
      }
    };

    modal.querySelector('.sv-close').addEventListener('click', () => P.closeSplitVideo());
    playBtn.addEventListener('click', () => P.toggleSplitPlay());
    modal.querySelectorAll('.sv-spdb').forEach(b => b.addEventListener('click', () => {
      if (!P.sv) return;
      P.sv.speed = parseFloat(b.dataset.spd) || 1;
      modal.querySelectorAll('.sv-spdb').forEach(x => x.classList.toggle('on', x === b));
    }));
    modal.querySelectorAll('.sv-cpill').forEach(b => b.addEventListener('click', () => {
      P.jumpSplitCorner(b.dataset.cn);
    }));
    slider.addEventListener('input', () => {
      if (!P.sv) return;
      P.setSplitPlaying(false);
      P.syncSplitAt(parseFloat(slider.value) || 0, true);
    });

    if (P.active != null && corners.some(c => String(c.n) === String(P.active))) {
      P.jumpSplitCorner(String(P.active));
    } else {
      P.syncSplitAt(Math.max(0, Math.min(L, P.cursorM || 0)), true);
    }
  },

  jumpSplitCorner(cn) {
    const sv = P.sv; if (!sv) return;
    sv.activeCorner = String(cn || 'all');
    sv.modal.querySelectorAll('.sv-cpill').forEach(x => x.classList.toggle('on', x.dataset.cn === sv.activeCorner));
    if (sv.activeCorner === 'all') {
      sv.dMin = 0; sv.dMax = sv.L;
    } else {
      const c = (sv.tr.corners || []).find(x => String(x.n) === sv.activeCorner);
      if (!c) return;
      const startM = Math.max(0, c.p0 * sv.L - 50);
      const endM = Math.min(sv.L, Math.max(c.p1 * sv.L + 50, startM + 100));
      sv.dMin = startM; sv.dMax = endM;
    }
    sv.slider.min = sv.dMin.toFixed(1);
    sv.slider.max = sv.dMax.toFixed(1);
    sv.endLbl.textContent = Math.round(dist(sv.dMax, P.unit)) + ' ' + sv.du;
    P.syncSplitAt(sv.dMin, true);
  },

  sampleTrace(arr, distM) {
    const sv = P.sv; if (!sv || !arr || !arr.length) return NaN;
    const f = Math.max(0, Math.min(sv.tr.n - 1, distM / sv.tr.step));
    const i0 = Math.floor(f), i1 = Math.min(sv.tr.n - 1, i0 + 1);
    return arr[i0] + (arr[i1] - arr[i0]) * (f - i0);
  },

  syncSplitAt(distM, forceSeek) {
    const sv = P.sv; if (!sv) return;
    const d = Math.max(sv.dMin, Math.min(sv.dMax, distM));
    sv.distM = d;
    sv.slider.value = d.toFixed(1);
    sv.curLbl.textContent = Math.round(dist(d, P.unit)) + ' ' + sv.du;

    const A = sv.tr.A, R = sv.tr.R, e = sv.els;
    const tLap = P.sampleTrace(A.t, d), tRef = P.sampleTrace(R.t, d);
    const now = performance.now();
    if (forceSeek || now - sv.lastSeekTs >= 32) {
      sv.lastSeekTs = now;
      const seekTo = (vid, target) => {
        if (!vid || !isFinite(target) || vid.readyState < 1) return;
        const clamped = Math.max(0, isFinite(vid.duration) && vid.duration > 0 ? Math.min(vid.duration - 0.02, target) : target);
        if (forceSeek || (!vid.seeking && Math.abs(vid.currentTime - clamped) > 0.02)) {
          try { vid.currentTime = clamped; } catch (err) { }
        }
      };
      if (isFinite(tRef)) seekTo(sv.vRef, tRef + sv.refStart);
      if (isFinite(tLap)) seekTo(sv.vLap, tLap + sv.lapStart);
    }

    const normPct = v => !isFinite(v) ? 0 : Math.max(0, Math.min(100, v <= 1.001 ? v * 100 : v));
    const fillSide = (Lobj, side) => {
      const spd = sv.toDispSpd(P.sampleTrace(Lobj.speed, d));
      const brk = normPct(P.sampleTrace(Lobj.brk, d));
      const thr = normPct(P.sampleTrace(Lobj.thr, d));
      const str = P.sampleTrace(Lobj.steer, d);
      const deg = isFinite(str) ? Math.round(sv.toDeg(str)) : 0;
      if (side === 'ref') {
        e.spdRef.textContent = String(Math.round(spd));
        e.brkVRef.textContent = Math.round(brk) + '%'; e.brkBRef.style.width = brk.toFixed(1) + '%';
        e.thrVRef.textContent = Math.round(thr) + '%'; e.thrBRef.style.width = thr.toFixed(1) + '%';
        e.strRef.textContent = (deg > 0 ? '+' : deg < 0 ? '−' : '') + Math.abs(deg) + '°';
        e.dtRef.textContent = isFinite(tRef) ? Fmt().lap(tRef) : Fmt().none;
      } else {
        e.spdLap.textContent = String(Math.round(spd));
        e.brkVLap.textContent = Math.round(brk) + '%'; e.brkBLap.style.width = brk.toFixed(1) + '%';
        e.thrVLap.textContent = Math.round(thr) + '%'; e.thrBLap.style.width = thr.toFixed(1) + '%';
        e.strLap.textContent = (deg > 0 ? '+' : deg < 0 ? '−' : '') + Math.abs(deg) + '°';
        if (isFinite(tLap) && isFinite(tRef)) {
          const dt = tLap - tRef;
          e.dtLap.textContent = Fmt().delta(dt) + 'S';
          e.dtLap.className = 'v sv-dt-lap' + (dt > 0.005 ? ' loss' : dt < -0.005 ? ' gain' : '');
        } else {
          e.dtLap.textContent = Fmt().none;
          e.dtLap.className = 'v sv-dt-lap';
        }
      }
    };
    fillSide(R, 'ref');
    fillSide(A, 'lap');
  },

  toggleSplitPlay() {
    if (!P.sv) return;
    P.setSplitPlaying(!P.sv.playing);
  },

  setSplitPlaying(on) {
    const sv = P.sv; if (!sv) return;
    sv.playing = !!on;
    sv.playBtn.textContent = sv.playing ? 'PAUSE' : 'PLAY';
    sv.playBtn.classList.toggle('on', sv.playing);
    if (sv.raf) { cancelAnimationFrame(sv.raf); sv.raf = 0; }
    if (!sv.playing) return;
    if (sv.distM >= sv.dMax - 0.5) sv.distM = sv.dMin;
    sv.lastTs = performance.now();
    const stepFrame = now => {
      if (!P.sv || !P.sv.playing) return;
      const dtReal = Math.min(0.1, Math.max(0, (now - P.sv.lastTs) / 1000));
      P.sv.lastTs = now;
      const t0 = P.sampleTrace(P.sv.tr.A.t, P.sv.distM);
      const t1 = P.sampleTrace(P.sv.tr.A.t, Math.min(P.sv.L, P.sv.distM + 2));
      const dtPerM = (isFinite(t0) && isFinite(t1) && t1 > t0) ? (t1 - t0) / 2 : 0.025;
      const speedMs = Math.max(6, Math.min(110, 1 / Math.max(0.008, dtPerM)));
      const nextD = P.sv.distM + dtReal * P.sv.speed * speedMs;
      if (nextD >= P.sv.dMax) {
        if (P.sv.activeCorner !== 'all') {
          P.syncSplitAt(P.sv.dMin, true);
        } else {
          P.syncSplitAt(P.sv.dMax, true);
          P.setSplitPlaying(false);
          return;
        }
      } else {
        P.syncSplitAt(nextD, false);
      }
      P.sv.raf = requestAnimationFrame(stepFrame);
    };
    sv.raf = requestAnimationFrame(stepFrame);
  },

  closeSplitVideo() {
    const sv = P.sv; P.sv = null;
    if (!sv) return;
    if (sv.raf) cancelAnimationFrame(sv.raf);
    if (sv.keyOff) sv.keyOff();
    [sv.vRef, sv.vLap].forEach(v => {
      try { v.pause(); v.removeAttribute('src'); v.load(); } catch (e) { }
    });
    if (sv.modal && sv.modal.parentNode) sv.modal.remove();
  },
};

export const Laps = P;              // the test reaches the state through this
export function mount(el, ctx, opts) { P.mount(el, ctx, opts); }
export function unmount() { P.unmount(); }
export function onDeck(cmd, arg) { return P.onDeck(cmd, arg); }
export default { name: 'review-laps', title: 'REVIEW', mount, unmount, onDeck };
