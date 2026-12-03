/* map.js (W4-2, 1000x R3): the ONE track map, as a module. The drawing is v2/map.js's TrackMap (fit with a 90 degree turn when
   that makes it bigger, the layered road: dark casing, thin light edge, dark surface, the start/finish tick, the pit lane dashed),
   built once into an offscreen layer; here it takes its colours from design.css and adds what REVIEW and the race screen need on top.
     Map.mount(el, { key, id, size, pad, sectors })
                                       key like "t127-roadatlanta-full", id the track id; size = px (square) or { w, h }, else el's size;
                                       pad = the margin round the track (46 px; the race screen's short box uses less, never less than
                                       half a numbered dot); sectors = SplitTimeInfo's sector start fractions [0, 0.1679, ...]: a tick
                                       across the road at each (0 is the start/finish tick, drawn anyway).
                                       One fetch of /trackmap (irdash answers from Peter's telemetry, else iRacing's own drawing from
                                       data/iracing-maps by track id, else the library). No outline: one retry after 5 s, then the plain
                                       words "Map not available". No polling.
     Map.sectors([0, 0.17, ...])       the sector ticks, if they arrive after mount
     Map.colour(gain)                  gain[] spread over the lap (index = lap fraction * length): + gains green, - losses red, 0 ink
     Map.marks([{ n, p }])             the numbered gold marks 1, 2, 3 at lap fractions p
     Map.cursor(p)                     the one cursor dot (the chart's cursor, as a lap fraction)
     Map.cars([{ p, num, pos, color, me, lead, near, pit, off, lap }])
                                       the race screen (PLAN 1000x section 3): one dot per car carrying its car number (24 px digits on a
                                       34 px plate at the race screen's size, a pill when the number is wider; tabular digits). Plates
                                       (design-system.md): multiclass = iRacing's class colour with black or --ink digits by contrast;
                                       single class = --raise with --ink digits, never white; me --gold with --gold-ink digits, 44 px;
                                       near "ahead"/"behind" a 2 px --ink-2 ring; pit on the dashed pit lane (else the racing line), the
                                       plate at 50 %; off a 3 px --chip-off outline; lap +1/-1 (iRacing's F3 rule) a --lap-ahead/
                                       --lap-behind outline, never the fill; overlapping plates fan out across the track, then stagger
                                       along it, never more than 1.5 plates from the car's true place (with a line of at most 40 px
                                       back to it); past that a pack overlaps, the car nearest Peter on top, every plate showing at
                                       least a third of its face as long as the pack fits round it. A car with no num is a small plain
                                       dot (REVIEW's race story), as before.
     Map.unmount()
     Map.drawn                         (tests) the dots of the last frame: { num, x, y, hw, hh, bx, by, me, near, pit, onPit, off, lap }
   The v2 copy keeps the race pages' live behaviour (retries, cars from telemetry); this one draws whatever it is given. */

const RETRY_MS = 5000;
// every colour is a design.css token (design-lint rule 1: no colour literal outside design.css); when a token is missing, the next
// token on its line stands in for it
const TOKENS = {
  bg: [], panel: ['bg'], raise: ['panel', 'bg'], ink: [], 'ink-2': ['ink'], 'ink-3': ['muted', 'ink'], muted: ['ink'], dim: ['muted', 'ink'],
  gold: [], 'gold-ink': ['bg'], gain: ['ink'], loss: ['ink'],
  'timing-purple': ['purple', 'gold'], 'timing-green': ['gain', 'ink'], 'lap-ahead': ['loss', 'ink'], 'lap-behind': ['cyan', 'ink'],
  'lap-pit': ['ink-3', 'muted', 'ink'], 'chip-off': ['amber', 'gold'], 'chip-pit': ['amber', 'gold'],
};
let st = null;

function tok(name) { return getComputedStyle(document.documentElement).getPropertyValue('--' + name).trim(); }
function tokOr(name) { for (const n of [name].concat(TOKENS[name] || [])) { const v = tok(n); if (v) return v; } return ''; }
function fin(v) { return typeof v === 'number' && isFinite(v); }
function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }

// colours as [r, g, b] (a token's hex or functional value), for the digit contrast; a value it cannot read is mid grey
function toRGB(s) { return parseColour(s) || [128, 128, 128]; }
function parseColour(s) {
  s = String(s || '').trim();
  let m = /^#([0-9a-f]{3})$/i.exec(s);
  if (m) return m[1].split('').map(c => parseInt(c + c, 16));
  m = /^#([0-9a-f]{6})/i.exec(s);
  if (m) return [0, 2, 4].map(i => parseInt(m[1].substr(i, 2), 16));
  m = /^rgba?\(([^)]+)\)/i.exec(s);
  if (m) return m[1].split(',').slice(0, 3).map(x => parseFloat(x) || 0);
  return null;
}
function css(c) { return '#' + c.map(v => clamp(Math.round(v), 0, 255).toString(16).padStart(2, '0')).join(''); }
function mix(a, b, t) { return [0, 1, 2].map(i => a[i] + (b[i] - a[i]) * t); }
function lum(c) { const f = v => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }; return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2]); }

function at(pct) {
  const P = st.pts, N = P.length, f = ((pct % 1) + 1) % 1 * N, i = Math.floor(f) % N, t = f - Math.floor(f);
  const a = P[i], b = P[(i + 1) % N];
  return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
}
function fit(w, h) {
  let x0 = Infinity, x1 = -Infinity, y0 = Infinity, y1 = -Infinity;
  for (const p of st.pts) { if (p[0] < x0) x0 = p[0]; if (p[0] > x1) x1 = p[0]; if (p[1] < y0) y0 = p[1]; if (p[1] > y1) y1 = p[1]; }
  // never less than half a numbered dot, so a car on the outermost corner is not cut by the edge
  const pad = Math.max(fin(st.pad) ? st.pad : 46, Math.round(19 * st.dk)), tw = x1 - x0 || 1, th = y1 - y0 || 1;
  const sA = Math.min((w - 2 * pad) / tw, (h - 2 * pad) / th), sB = Math.min((w - 2 * pad) / th, (h - 2 * pad) / tw);
  const rot = sB > sA * 1.08;
  return { w, h, s: rot ? sB : sA, rot, cx: (x0 + x1) / 2, cy: (y0 + y1) / 2 };
}
function toScreen(p) {
  const vw = st.view;
  let x = (p[0] - vw.cx) * vw.s, y = -(p[1] - vw.cy) * vw.s;
  if (vw.rot) { const t = x; x = -y; y = t; }
  return [vw.w / 2 + x, vw.h / 2 + y];
}
function where(p) { return toScreen(at(p)); }
// the unit normal to the road at a lap fraction, in canvas space
function normal(p) {
  const a = where(p - 0.002), b = where(p + 0.002), dx = b[0] - a[0], dy = b[1] - a[1], m = Math.hypot(dx, dy) || 1;
  return [-dy / m, dx / m];
}

function size() {
  const s = st.size;
  if (fin(s) && s > 0) return [s, s];                 // 0 or less (a page measured an element not laid out yet): use the element's size
  if (s && fin(s.w) && fin(s.h) && s.w > 0 && s.h > 0) return [s.w, s.h];
  return [st.el.clientWidth || 600, st.el.clientHeight || 600];
}
// road width scale (REVIEW's big square map down to the race screen's short box)
function sc() { return Math.max(0.7, Math.min(1.9, Math.min(st.w, st.h) / 440)); }
// numbered dot scale: 1 at the race screen's 336 px tall box (34 px dots, 24 px digits); a little smaller or bigger elsewhere
function dotScale(w, h) { return clamp(Math.min(w, h) / 336, 0.8, 1.3); }
function line(g, pts, closed) { g.beginPath(); pts.forEach((q, i) => (i ? g.lineTo(q[0], q[1]) : g.moveTo(q[0], q[1]))); if (closed) g.closePath(); }
function canvasFor(c) {
  const dpr = window.devicePixelRatio || 1;
  if (c.width !== Math.round(st.w * dpr) || c.height !== Math.round(st.h * dpr)) { c.width = Math.round(st.w * dpr); c.height = Math.round(st.h * dpr); }
  const g = c.getContext('2d'); g.setTransform(dpr, 0, 0, dpr, 0, 0); g.clearRect(0, 0, st.w, st.h);
  g.lineJoin = 'round'; g.lineCap = 'round';
  return g;
}
function tick(g, p, len, width, colour, alpha) {
  const a = where(p), n = normal(p);
  g.beginPath(); g.moveTo(a[0] - n[0] * len, a[1] - n[1] * len); g.lineTo(a[0] + n[0] * len, a[1] + n[1] * len);
  g.globalAlpha = alpha; g.strokeStyle = colour; g.lineWidth = width; g.lineCap = 'butt'; g.stroke(); g.lineCap = 'round'; g.globalAlpha = 1;
}

// the pit lane, each point tagged with the lap fraction of the racing line beside it (iRacing keeps counting the lap fraction down
// pit road), so a pit car goes between the two pit points either side of its fraction. Matching point by point copes with the
// library's pit lines that run either way round, start on the racing line or jump across the infield.
function pitPath() {
  const P = st.pts, N = P.length;
  return st.pit.map(q => {
    let bi = 0, bd = Infinity;
    for (let i = 0; i < N; i++) { const d = (P[i][0] - q[0]) * (P[i][0] - q[0]) + (P[i][1] - q[1]) * (P[i][1] - q[1]); if (d < bd) { bd = d; bi = i; } }
    return { s: toScreen(q), f: bi / N };
  });
}
// the pit lane's pieces: split where the line jumps (a gap many times its usual step), so no dashed line crosses the infield
function pitPieces(s) {
  const L = []; for (let i = 1; i < s.length; i++) L.push(Math.hypot(s[i][0] - s[i - 1][0], s[i][1] - s[i - 1][1]));
  const med = L.slice().sort((a, b) => a - b)[L.length >> 1] || 1, out = [[s[0]]];
  for (let i = 1; i < s.length; i++) { if (L[i - 1] > med * 8) out.push([]); out[out.length - 1].push(s[i]); }
  return out.filter(p => p.length > 1);
}

// the road, once (v2/map.js buildLayer, in design.css colours), with the sector ticks
function buildOutline() {
  const g = canvasFor(st.layer), k = sc(), col = st.col;
  st.scr = st.pts.map(toScreen);
  st.pitScr = null;
  if (st.pit) {
    st.pitScr = pitPath();
    g.setLineDash([5, 6]); g.strokeStyle = col.dim; g.lineWidth = 3 * k;
    for (const piece of pitPieces(st.pitScr.map(q => q.s))) { line(g, piece, false); g.stroke(); }
    g.setLineDash([]);
  }
  line(g, st.scr, true); g.strokeStyle = col.bg; g.lineWidth = 24 * k; g.stroke();
  line(g, st.scr, true); g.globalAlpha = 0.8; g.strokeStyle = col.ink; g.lineWidth = 14 * k; g.stroke();
  g.globalAlpha = 1; line(g, st.scr, true); g.strokeStyle = col.panel; g.lineWidth = 11.4 * k; g.stroke();
  // sector lines: thinner, quieter ticks across the road (SplitTimeInfo's fractions; 0 is the start/finish)
  for (const s of st.sectorList) if (s > 0.0005 && s < 0.9995) tick(g, s, 13 * k, 3 * k, col.ink, 0.6);
  // start / finish: a short white bar across the road
  tick(g, 0, 15 * k, 4 * k, col.ink, 1);
}

// the gain colours along the road: + green, - red, 0 ink; stronger the bigger the number (four steps, so a few strokes do it)
function buildColour() {
  const g = canvasFor(st.paint);
  const gain = st.gain;
  if (!gain || !gain.length) return;
  let max = 0;
  for (let i = 0; i < gain.length; i++) if (fin(gain[i]) && Math.abs(gain[i]) > max) max = Math.abs(gain[i]);
  const N = st.scr.length, k = sc();
  const pick = i => {
    const v = gain[Math.min(gain.length - 1, Math.floor(i / N * gain.length))];
    if (!fin(v) || max === 0 || Math.abs(v) < max * 0.05) return 'z';
    return (v > 0 ? 'g' : 'l') + Math.min(3, Math.floor(Math.abs(v) / max * 4));
  };
  const style = { z: [st.col.ink, 0.35] };
  for (let q = 0; q < 4; q++) { style['g' + q] = [st.col.gain, 0.45 + 0.55 * q / 3]; style['l' + q] = [st.col.loss, 0.45 + 0.55 * q / 3]; }
  g.lineWidth = 7.5 * k;
  let i = 0;
  while (i < N) {
    const s = pick(i); let j = i;
    while (j + 1 < N && pick(j + 1) === s) j++;
    g.beginPath(); g.moveTo(st.scr[i][0], st.scr[i][1]);
    for (let q = i + 1; q <= j + 1; q++) { const P = st.scr[q % N]; g.lineTo(P[0], P[1]); }
    g.strokeStyle = style[s][0]; g.globalAlpha = style[s][1]; g.stroke();
    i = j + 1;
  }
  g.globalAlpha = 1;
}

// where a car sits: on the pit lane when it is in the pits and the outline has one, else on the racing line
function place(c) {
  const ps = st.pitScr;
  if (c.pit && ps) {
    const p = ((c.p % 1) + 1) % 1, dist = f => { const d = Math.abs(f - p) % 1; return Math.min(d, 1 - d); };
    // the pit point nearest the car's fraction
    let i = 0;
    for (let q = 1; q < ps.length; q++) if (dist(ps[q].f) < dist(ps[i].f) - 1e-9) i = q;
    // its neighbour on the far side of the car's fraction, if that neighbour is a step along the lane (not a jump)
    const sgn = f => { const d = ((f - p) % 1 + 1) % 1; return d < 0.5 ? 1 : -1; };
    let j = -1;
    for (const q of [i - 1, i + 1]) if (q >= 0 && q < ps.length && sgn(ps[q].f) !== sgn(ps[i].f) && dist(ps[q].f) < 0.02) { j = q; break; }
    const a = ps[i].s;
    let pos = a, b = ps[i + 1 < ps.length ? i + 1 : i - 1].s;
    if (j >= 0) {
      const t = clamp(dist(ps[i].f) / ((dist(ps[i].f) + dist(ps[j].f)) || 1), 0, 1);
      b = ps[j].s; pos = [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
    }
    const dx = b[0] - a[0], dy = b[1] - a[1], m = Math.hypot(dx, dy) || 1;
    return { b: pos, n: [-dy / m, dx / m], onPit: true };
  }
  return { b: where(c.p), n: normal(c.p), onPit: false };
}

// the numbered dots: size, colours, then a place for each where no two touch. Peter first, then the cars either side of him, then
// the field by position, each on its true spot when that is free, else fanned across the track (outside first), else the nearest
// free spot round it. Deterministic, so a frame that changes nothing moves nothing.
function layout(g, list) {
  const col = st.col, dk = st.dk, D = 34 * dk, gap = 2, items = [];
  const fs = Math.round(24 * dk), fsMe = Math.round(30 * dk);
  // single class (every car the same class colour, or none): no class colour at all, every plate --raise with --ink digits
  const kinds = new Set(list.filter(c => !c.me).map(c => (parseColour(c.color) || []).join()));
  const single = kinds.size <= 1;
  for (const c of list) {
    const me = !!c.me, d = me ? 44 * dk : D, num = String(c.num), font = me ? fsMe : fs;
    g.font = '700 ' + font + 'px ' + col.font;
    const cell = g.measureText('0').width, tw = cell * num.length, w = Math.max(d, tw + 12 * dk);  // tabular: one '0' wide per digit
    const ring = c.near === 'ahead' || c.near === 'behind' || c.lead ? 7 * dk : 3 * dk;
    const pl = place(c);
    // fill: gold for Peter; the class colour (iRacing's own) in a multiclass race; --raise in a single-class race
    const fill = me ? toRGB(col.gold) : !single && parseColour(c.color) ? parseColour(c.color) : toRGB(col.raise);
    // digits against what the eye sees: a pit car's plate is drawn at half strength over the dark map
    const seen = !me && c.pit ? mix(toRGB(col.bg), fill, 0.5) : fill;
    const digit = me ? col['gold-ink'] : lum(seen) > 0.3 ? col['gold-ink'] : col.ink;
    // the F3 lap relationship goes on the outline, so the class colour stays readable; off track (yellow) wins over it
    const edge = c.off ? col['chip-off'] : c.lap === 1 ? col['lap-ahead'] : c.lap === -1 ? col['lap-behind'] : single && !me ? col['ink-3'] : null;
    items.push({ c, num, me, w, h: d, hw: w / 2 + ring, hh: d / 2 + ring, font, cell, tw, fill: css(fill), digit, edge, bx: pl.b[0], by: pl.b[1], n: pl.n, onPit: pl.onPit });
  }
  // placed top first: Peter, then by distance round the lap from him (the car nearest him is drawn on top of a pack); without
  // Peter, by position. A plate placed later lies under every earlier one, so its own visible face is known when it is placed.
  const meIt = items.find(it => it.me), gapTo = it => { if (!meIt) return fin(it.c.pos) ? it.c.pos : 999; const d = Math.abs(it.c.p - meIt.c.p) % 1; return Math.min(d, 1 - d); };
  const order = items.slice().sort((a, b) => (b.me - a.me) || gapTo(a) - gapTo(b) || (fin(a.c.pos) ? a.c.pos : 999) - (fin(b.c.pos) ? b.c.pos : 999) || a.c.p - b.c.p);
  const placed = [], W = st.w, H = st.h, cx = W / 2, cy = H / 2, cap = 1.5 * D;
  const free = (it, x, y) => {
    for (const o of placed) if (Math.abs(o.x - x) < o.hw + it.hw + gap && Math.abs(o.y - y) < o.hh + it.hh + gap) return false;
    return true;
  };
  // how much of a plate's face the plates above it leave showing (0..1)
  const shows = (it, x, y) => {
    let hid = 0;
    for (const o of placed) {
      const ox = Math.min(x + it.w / 2, o.x + o.w / 2) - Math.max(x - it.w / 2, o.x - o.w / 2), oy = Math.min(y + it.h / 2, o.y + o.h / 2) - Math.max(y - it.h / 2, o.y - o.h / 2);
      if (ox > 0 && oy > 0) hid += ox * oy;
    }
    return Math.max(0, 1 - hid / (it.w * it.h));
  };
  for (const it of order) {
    const bx = clamp(it.bx, it.hw, W - it.hw), by = clamp(it.by, it.hh, H - it.hh);
    let n = it.n;
    if (n[0] * (it.bx - cx) + n[1] * (it.by - cy) < 0) n = [-n[0], -n[1]];   // outside of the track first
    const t = [n[1], -n[0]], step = D * 0.5, cand = [];
    // across the track first (0, out, in, further out ...), then staggered along it, never further than the cap
    for (let s = 0; s <= 3; s++) for (const sg of s ? [1, -1] : [1]) cand.push([0, s * sg]);
    for (let a = 1; a <= 3; a++) for (const ag of [1, -1]) for (let s = 0; s <= 3; s++) for (const sg of s ? [1, -1] : [1]) if (Math.hypot(a, s) * step <= cap + 0.01) cand.push([a * ag, s * sg]);
    let spot = null, best = null;
    for (const [a, s] of cand) {
      const x = clamp(bx + (n[0] * s + t[0] * a) * step, it.hw, W - it.hw), y = clamp(by + (n[1] * s + t[1] * a) * step, it.hh, H - it.hh);
      if (free(it, x, y)) { spot = [x, y]; break; }
      const v = shows(it, x, y);
      if (!best || v > best.v + 1e-6) best = { v, x, y };
    }
    // the cap is reached: overlap, at the place within the cap that shows most of this plate
    if (!spot) spot = [best.x, best.y];
    it.x = spot[0]; it.y = spot[1]; it.vis = shows(it, it.x, it.y); it.moved = Math.hypot(it.x - bx, it.y - by);
    placed.push(it);
  }
  st.cap = cap;
  return order;                                                                // top first
}

function drawCars(g) {
  const col = st.col, k = sc(), dk = st.dk;
  const plain = st.carList.filter(c => c.num == null || c.num === ''), numbered = st.carList.filter(c => !(c.num == null || c.num === ''));
  // REVIEW's race story: small plain dots, Peter in gold on top
  for (const c of plain.slice().sort((a, b) => (!!a.me) - (!!b.me))) {
    const [x, y] = where(c.p), r = (c.me ? 13 : 9) * Math.max(1, k * 0.8);
    g.beginPath(); g.arc(x, y, r + 3, 0, Math.PI * 2); g.fillStyle = col.bg; g.fill();
    g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fillStyle = c.me ? col.gold : c.color || col.muted; g.fill();
    if (c.lead) { g.beginPath(); g.arc(x, y, r + 7, 0, Math.PI * 2); g.lineWidth = 3; g.strokeStyle = col.ink; g.stroke(); }
  }
  st.drawnList = [];
  if (!numbered.length) return;
  const items = layout(g, numbered).reverse();                                // bottom first: the car nearest Peter ends on top
  // a moved plate: a short line (at most 40 px) from its edge back to where the car really is
  for (const it of items) {
    const dx = it.bx - it.x, dy = it.by - it.y, dist = Math.hypot(dx, dy);
    it.tail = 0;
    if (dist < 1) continue;
    const ux = dx / dist, uy = dy / dist, edge = Math.min(Math.abs(ux) > 1e-6 ? (it.w / 2) / Math.abs(ux) : Infinity, Math.abs(uy) > 1e-6 ? (it.h / 2) / Math.abs(uy) : Infinity);
    const len = Math.min(40, dist - edge);
    if (len < 2) continue;
    it.tail = len;
    const sx = it.x + ux * edge, sy = it.y + uy * edge;
    g.globalAlpha = it.c.pit ? 0.5 : 0.9;
    g.beginPath(); g.moveTo(sx, sy); g.lineTo(sx + ux * len, sy + uy * len); g.lineWidth = 2 * dk; g.strokeStyle = col['ink-3']; g.stroke();
    if (dist - edge <= 40) { g.beginPath(); g.arc(it.bx, it.by, 3 * dk, 0, Math.PI * 2); g.fillStyle = it.me ? col.gold : col['ink-2']; g.fill(); }
    g.globalAlpha = 1;
  }
  for (const it of items) {
    const c = it.c, x = it.x, y = it.y, r = it.h / 2, hw = it.w / 2 - r;
    const pill = () => { g.beginPath(); if (hw > 0.5) { g.arc(x - hw, y, r, Math.PI / 2, Math.PI * 1.5); g.arc(x + hw, y, r, -Math.PI / 2, Math.PI / 2); g.closePath(); } else g.arc(x, y, r, 0, Math.PI * 2); };
    const ringPath = e => { g.beginPath(); if (hw > 0.5) { g.arc(x - hw, y, r + e, Math.PI / 2, Math.PI * 1.5); g.arc(x + hw, y, r + e, -Math.PI / 2, Math.PI / 2); g.closePath(); } else g.arc(x, y, r + e, 0, Math.PI * 2); };
    const a = c.pit && !it.me ? 0.5 : 1;
    ringPath(2 * dk); g.fillStyle = col.bg; g.globalAlpha = a; g.fill();       // a dark edge so a dot reads against the road and its neighbours
    pill(); g.fillStyle = it.fill; g.fill();
    // the outline: off track 3 px yellow; a lap up / down 3 px red / blue; a single-class plate a quiet 1.5 px edge so its shape reads
    if (it.edge) { const wd = it.edge === col['ink-3'] ? 1.5 * dk : 3 * dk; ringPath(wd / 2); g.lineWidth = wd; g.strokeStyle = it.edge; g.stroke(); }
    if (c.near === 'ahead' || c.near === 'behind') { ringPath(5.5 * dk); g.lineWidth = 2 * dk; g.strokeStyle = col['ink-2']; g.globalAlpha = 1; g.stroke(); }
    else if (c.lead) { ringPath(5.5 * dk); g.lineWidth = 2 * dk; g.setLineDash([4 * dk, 3 * dk]); g.strokeStyle = col['ink-2']; g.stroke(); g.setLineDash([]); }
    g.globalAlpha = c.pit && !it.me ? 0.85 : 1;                               // the plate dims, the number stays readable
    // tabular digits: canvas has no font-variant-numeric and Bahnschrift's digits are proportional, so each digit sits centred
    // in a cell one '0' wide (a 1 and an 8 take the same room, numbers never jiggle)
    g.font = '700 ' + it.font + 'px ' + col.font; g.textAlign = 'center'; g.textBaseline = 'alphabetic';
    const m = g.measureText('0'), asc = m.actualBoundingBoxAscent || it.font * 0.7, dsc = m.actualBoundingBoxDescent || 0;
    g.fillStyle = it.digit;
    for (let q = 0; q < it.num.length; q++) g.fillText(it.num[q], x - it.tw / 2 + it.cell * (q + 0.5), y + (asc - dsc) / 2);
    g.globalAlpha = 1;
    st.drawnList.push({ num: it.num, x, y, hw: it.w / 2, hh: r, bx: it.bx, by: it.by, me: it.me, near: c.near || null, pit: !!c.pit, onPit: it.onPit,
      off: !!c.off, lap: c.lap || 0, lead: !!c.lead, font: it.font, fill: it.fill, digit: it.digit, edge: it.edge, cell: it.cell, textW: it.tw,
      faceW: it.w, faceH: it.h, vis: it.vis, moved: it.moved, tail: it.tail, cap: st.cap });
  }
}

function draw() {
  if (!st) return;
  st.raf = 0;
  if (document.hidden) { st.waiting = true; return; }
  st.waiting = false;
  const dpr = window.devicePixelRatio || 1, cv = st.cv;
  if (cv.width !== Math.round(st.w * dpr) || cv.height !== Math.round(st.h * dpr)) { cv.width = Math.round(st.w * dpr); cv.height = Math.round(st.h * dpr); }
  const g = cv.getContext('2d');
  g.setTransform(1, 0, 0, 1, 0, 0); g.clearRect(0, 0, cv.width, cv.height);
  if (!st.pts) return;
  if (st.layerDirty) { buildOutline(); st.layerDirty = false; st.paintDirty = true; }
  if (st.paintDirty) { buildColour(); st.paintDirty = false; }
  g.drawImage(st.layer, 0, 0); g.drawImage(st.paint, 0, 0);
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  const col = st.col, k = sc();
  drawCars(g);
  // the numbered marks: a gold ring round a dark centre, the number in gold, big enough from the seat
  const R = Math.round(20 * Math.max(1, k * 0.85));
  for (const m of st.markList) {
    if (!fin(m.p)) continue;
    const [x, y] = where(m.p);
    g.beginPath(); g.arc(x, y, R + 3, 0, Math.PI * 2); g.fillStyle = col.bg; g.fill();
    g.beginPath(); g.arc(x, y, R, 0, Math.PI * 2); g.fillStyle = col.panel; g.fill();
    g.lineWidth = 3.5; g.strokeStyle = col.gold; g.stroke();
    g.fillStyle = col.gold; g.font = '700 ' + Math.max(26, Math.round(R * 1.3)) + 'px ' + col.font; g.textAlign = 'center'; g.textBaseline = 'middle';
    g.fillText(String(m.n), x, y + 1);
  }
  // the cursor: one ink dot with a dark ring, the same place as the chart's line
  if (fin(st.cur)) {
    const [x, y] = where(st.cur), r = 9 * Math.max(1, k * 0.8);
    g.beginPath(); g.arc(x, y, r + 4, 0, Math.PI * 2); g.fillStyle = col.bg; g.fill();
    g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fillStyle = col.ink; g.fill();
  }
  st.frames++;
}
function schedule() { if (st && !st.raf) st.raf = requestAnimationFrame(draw); }
function onVisible() { if (st && st.waiting && !document.hidden) schedule(); }

function say(text) { st.word.textContent = text; st.word.hidden = !text; }
function sectorList(a) { return Array.isArray(a) ? a.filter(fin).map(v => ((v % 1) + 1) % 1) : []; }

async function load(key) {
  let data = null;
  try {
    const r = await fetch('/trackmap?key=' + encodeURIComponent(st.key) + '&id=' + encodeURIComponent(st.id), { cache: 'no-store' });
    if (r.status === 200) data = await r.json();
  } catch (e) { data = null; }           // irdash restarting: the one retry covers it
  if (!st || st.token !== key) return;
  const g = data && data.gps && Array.isArray(data.gps.pts) && data.gps.pts.length >= 100 ? data.gps : null;
  const pts = data && Array.isArray(data.pts) && data.pts.length >= 200 ? data.pts : g ? g.pts : null;
  if (pts) {
    st.pts = pts; st.pit = Array.isArray(data.pit) && data.pit.length >= 20 ? data.pit : null;
    st.source = data.pts === pts ? data.source || '' : 'gps';
    st.view = fit(st.w, st.h); st.layerDirty = true; st.status = 'ready'; say(''); schedule();
    return;
  }
  st.tries++;
  if (st.tries < 2) { st.status = 'retrying'; st.timer = setTimeout(() => load(key), RETRY_MS); return; }
  st.status = 'missing'; say('Map not available');
}

const TrackMapView = {
  mount(el, o) {
    if (st) TrackMapView.unmount();
    o = o || {};
    const cv = document.createElement('canvas');
    cv.style.display = 'block';
    const word = document.createElement('div');
    word.className = 'map-word'; word.hidden = true;
    word.style.cssText = 'position:absolute;inset:0;display:flex;align-items:center;justify-content:center;font-size:var(--t-body);color:var(--muted)';
    if (getComputedStyle(el).position === 'static') el.style.position = 'relative';
    el.append(cv, word);
    st = { el, cv, word, key: o.key || '', id: o.id != null ? String(o.id) : '', size: o.size, pad: o.pad, pts: null, pit: null, pitScr: null, source: '', view: null,
      layer: document.createElement('canvas'), paint: document.createElement('canvas'), layerDirty: true, paintDirty: true, sectorList: sectorList(o.sectors),
      gain: null, markList: [], carList: [], drawnList: [], cur: NaN, raf: 0, timer: 0, tries: 0, status: 'loading', frames: 0, token: {}, col: {}, dk: 1 };
    for (const k of Object.keys(TOKENS)) st.col[k] = tokOr(k);
    st.col.font = tok('font') || 'sans-serif';
    [st.w, st.h] = size();
    st.dk = dotScale(st.w, st.h);
    cv.style.width = st.w + 'px'; cv.style.height = st.h + 'px';
    cv.width = Math.round(st.w * (window.devicePixelRatio || 1)); cv.height = Math.round(st.h * (window.devicePixelRatio || 1));
    document.addEventListener('visibilitychange', onVisible);
    load(st.token);
    return TrackMapView;
  },
  sectors(list) {
    if (!st) return;
    const s = sectorList(list);
    if (s.join() === st.sectorList.join()) return;                           // the race page passes them every frame: rebuild only on a change
    st.sectorList = s; st.layerDirty = true; schedule();
  },
  colour(gain) { if (!st) return; st.gain = gain ? Array.from(gain) : null; st.paintDirty = true; schedule(); },
  marks(list) { if (!st) return; st.markList = (list || []).filter(m => m && fin(m.p)); schedule(); },
  cursor(p) { if (!st || p === st.cur) return; st.cur = p; schedule(); },
  cars(list) { if (!st) return; st.carList = (list || []).filter(c => c && fin(c.p)); schedule(); },
  unmount() {
    if (!st) return;
    clearTimeout(st.timer); if (st.raf) cancelAnimationFrame(st.raf);
    document.removeEventListener('visibilitychange', onVisible);
    st.cv.remove(); st.word.remove();
    st = null;
  },
  // for a page that lines things up with the map (and for tests): canvas [x, y] of a lap fraction, null until the outline is in
  where(p) { return st && st.pts ? where(p) : null; },
  normal(p) { return st && st.pts ? normal(p) : null; },
  get drawn() { return st ? st.drawnList.map(d => Object.assign({}, d)) : []; },
  get pitLane() { return !!(st && st.pitScr); },
  get status() { return st ? st.status : ''; },
  get frames() { return st ? st.frames : 0; },
};
export { TrackMapView as Map };
export default TrackMapView;
