/* map.js (W4-2, 1000x R3, polish R4): the ONE track map, as a module. The outline is fitted as big as the box allows (a quarter
   turn, then up to 30 degrees either way, each kept only when 8 % bigger), drawn once into an offscreen layer as one solid road
   stroke with the sector and start/finish ticks and the pit lane dashed; colours from design.css; REVIEW and the race screen draw on top.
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
     Map.marks([{ n, p, sel }])        the numbered marks 1, 2, 3 at lap fractions p: 3 px --ink rings, sel (the selected corner) filled
                                       --ink with --bg digits (card R8, findings-live-2 item 23: the card's look)
     Map.markLook                      (tests) the marks of the last frame: { n, p, x, y, r, sel, ring, ringW, fill, digit }
     Map.cursor(p)                     the one cursor dot (the chart's cursor, as a lap fraction)
     Map.cars([{ id, p, num, pos, color, me, lead, near, pit, off, lap }], { race, start, me })   me: { pos, color } when his car is not on the map
                                       Card R7 (findings-live-2 item 6): in multiclass only his class carries numbers, the other classes
                                       are 14 px plain dots in their class colour (2 px --bg keyline); { start: true } (the grid and the
                                       formation lap) numbers only YOU and the cars ahead and behind; a plate may not cover more than 15 %
                                       of a plate placed before it (else a plain dot). Map.drawn's plain dots say why: class/start/overlap/far.
                                       Card R9 (findings-pass-4 item 13): in a single class only YOU, the cars ahead/behind, the cars
                                       within 3 places of him and the leader are numbered, the rest 10 px dots ('far'); no two numbered
                                       discs closer than 36 px (the later, further from him, a plain dot).
                                       the race screen (PLAN 1000x section 3; polish R4): one dot per car carrying the label it is given
                                       (the race page gives the POSITION, PLAN 7 decision 1; 24 px digits on a 34 px plate, a pill when
                                       wider; tabular digits). Plates (design-system.md): multiclass = iRacing's class colour with black or
                                       --ink digits by contrast; single class = --raise with --ink digits and a quiet 1.5 px --ink-4 edge;
                                       me --gold with --gold-ink digits, 44 px. ONE ring at most (critique-race 14, overlays "one ring
                                       max"): off track --chip-off, else a lap up / down --lap-ahead / --lap-behind (F3), else the car
                                       ahead / behind a solid 3 px --ink; the ahead/behind car wears it outside the plate, the others as
                                       the plate's 3 px outline. Pit cars on the dashed pit lane (else the racing line), at half strength.
                                       Packs: placed by rank (me, the cars ahead/behind, cars within 3 places in his class, the class
                                       leader, then the rest by distance from him); a plate fans out across the track, then along it,
                                       never more than 1.5 plates from its true place (with a line of at most 40 px back to it); a car
                                       whose plate cannot show 85 % of its face there becomes a plain 14 px dot (no number) under the
                                       plates: a half-hidden number is worse than none (critique-race 3). A car with an id glides: its
                                       lap fraction is interpolated on every animation frame between two calls (the gap between the last
                                       two calls, at most 250 ms; PLAN 7 decision 5), the labels change only when the page calls.
                                       A car with no num is a small plain dot (REVIEW's race story; 14 px for a race car with an id).
     Map.unmount()
     Map.drawn                         (tests) the dots of the last frame: { id, p, num, x, y, hw, hh, bx, by, me, near, pit, onPit, off, lap,
                                       plain, ring, vis ... }
     Map.view                          (tests) how the outline was fitted: { ang (degrees), gain (scale over the unturned fit), fill [w, h] }
   The v2 copy keeps the race pages' live behaviour (retries, cars from telemetry); this one draws whatever it is given. */

const RETRY_MS = 5000;
// every colour is a design.css token (design-lint rule 1: no colour literal outside design.css); when a token is missing, the next
// token on its line stands in for it
const TOKENS = {
  bg: [], panel: ['bg'], raise: ['panel', 'bg'], ink: [], 'ink-2': ['ink'], 'ink-3': ['muted', 'ink'], 'ink-4': ['dim', 'muted', 'ink'], muted: ['ink'], dim: ['muted', 'ink'],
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
// the outline turned by ang (radians; y up in the outline, down on screen): its scale in a w x h box and the centre of its bounds
function fitAt(w, h, pad, ang) {
  const c = Math.cos(ang), s = Math.sin(ang);
  let x0 = Infinity, x1 = -Infinity, y0 = Infinity, y1 = -Infinity;
  for (const p of st.pts) {
    const x = p[0] * c + p[1] * s, y = p[0] * s - p[1] * c;
    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
  }
  const tw = x1 - x0 || 1, th = y1 - y0 || 1, sc = Math.min((w - 2 * pad) / tw, (h - 2 * pad) / th);
  return { ang, c, s, sc, mx: (x0 + x1) / 2, my: (y0 + y1) / 2, fill: [tw * sc / w, th * sc / h] };
}
// the biggest picture: unturned, or a quarter turn when that is 8 % bigger (as before); then every 5 degrees within 30 of that, so the
// track still looks the way he knows it, kept only when it is 8 % bigger again (critique-race 2: the box's empty edges)
function fit(w, h) {
  // never less than half a numbered dot, so a car on the outermost corner is not cut by the edge
  const pad = Math.max(fin(st.pad) ? st.pad : 46, Math.round(19 * st.dk));
  const a0 = fitAt(w, h, pad, 0), a90 = fitAt(w, h, pad, Math.PI / 2), base = a90.sc > a0.sc * 1.08 ? a90 : a0;
  let best = base;
  for (let d = -30; d <= 30; d += 5) { if (!d) continue; const b = fitAt(w, h, pad, base.ang + d * Math.PI / 180); if (b.sc > best.sc) best = b; }
  const v = best.sc >= base.sc * 1.08 ? best : base;
  return { w, h, s: v.sc, c: v.c, sn: v.s, mx: v.mx, my: v.my, ang: v.ang, rot: v.ang !== 0, gain: v.sc / a0.sc, fill: v.fill };
}
function toScreen(p) {
  const vw = st.view;
  return [vw.w / 2 + (p[0] * vw.c + p[1] * vw.sn - vw.mx) * vw.s, vw.h / 2 + (p[0] * vw.sn - p[1] * vw.c - vw.my) * vw.s];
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

// the road, once, with the sector ticks. One solid stroke (critique-race 2: the old casing + edge + surface left two 1 px hairlines
// that vanish at 1 m). At the race screen's box (k = 0.76): road 7 px --ink-4, pit lane 3 px dashed 6/6 at 60 %, sector ticks 3 px
// --ink-3 12 px each side, the start/finish 4 px --ink 16 px each side.
function buildOutline() {
  const g = canvasFor(st.layer), k = sc(), col = st.col;
  st.scr = st.pts.map(toScreen);
  st.pitScr = null;
  if (st.pit) {
    st.pitScr = pitPath();
    g.setLineDash([8 * k, 8 * k]); g.strokeStyle = col['ink-4']; g.globalAlpha = 0.6; g.lineWidth = 4 * k;
    for (const piece of pitPieces(st.pitScr.map(q => q.s))) { line(g, piece, false); g.stroke(); }
    g.setLineDash([]); g.globalAlpha = 1;
  }
  line(g, st.scr, true); g.strokeStyle = col['ink-4']; g.lineWidth = 9 * k; g.stroke();
  // sector lines (SplitTimeInfo's fractions; 0 is the start/finish)
  for (const s of st.sectorList) if (s > 0.0005 && s < 0.9995) tick(g, s, 16 * k, 4 * k, col['ink-3'], 1);
  tick(g, 0, 21 * k, 5.2 * k, col.ink, 1);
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

// the numbered dots: size, colours, then a place for each where no two touch, by rank (critique-race 3): Peter, the cars either
// side of him, the cars within 3 places of him in his class, the class leader, then the rest by distance from him round the lap.
// Each goes on its true spot when that is free, else the spot it had last frame, else fanned across the track (outside first), then
// along it, within the cap; else the spot within the cap that shows most of it, if that is 85 % of its face; else it is a plain dot.
function layout(g, list, single) {
  const col = st.col, dk = st.dk, D = 34 * dk, gap = 2, items = [];
  const fs = Math.round(24 * dk), fsMe = Math.round(30 * dk);
  const meC = list.find(c => c.me);
  for (const c of list) {
    const me = !!c.me, d = me ? 44 * dk : D, num = String(c.num), font = me ? fsMe : fs;
    g.font = '700 ' + font + 'px ' + col.font;
    const cell = g.measureText('0').width, tw = cell * num.length, w = Math.max(d, tw + 12 * dk);  // tabular: one '0' wide per digit
    const near = c.near === 'ahead' || c.near === 'behind';
    // one ring at most: off track yellow, else the F3 lap colour (the class fill stays readable), else ahead/behind ink.
    // The lap colours mean something only in a race (card R5: a practice map wore blue and red rings): { race: false } drops them.
    const lap = lapOf(c);
    const ring = c.off ? col['chip-off'] : lap === 1 ? col['lap-ahead'] : lap === -1 ? col['lap-behind'] : near ? col.ink : null;
    const room = near ? 7 * dk : 3 * dk;
    const pl = place(c);
    // fill: gold for Peter; the class colour (iRacing's own) in a multiclass race; --raise in a single-class race
    const fill = me ? toRGB(col.gold) : !single && parseColour(c.color) ? parseColour(c.color) : toRGB(col.raise);
    // digits against what the eye sees: a pit car's plate is drawn at half strength over the dark map
    const seen = !me && c.pit ? mix(toRGB(col.bg), fill, 0.5) : fill;
    const digit = me ? col['gold-ink'] : lum(seen) > 0.3 ? col['gold-ink'] : col.ink;
    const edge = !ring && single && !me ? col['ink-4'] : null;
    const sameCls = meC && String(c.color || '') === String(meC.color || '');
    const rank = me ? 0 : near ? 1 : meC && sameCls && fin(c.pos) && fin(meC.pos) && Math.abs(c.pos - meC.pos) <= 3 ? 2 : c.lead ? 3 : 4;
    // the plain dot it becomes when it cannot be numbered: its class colour, or --ink-3 in one class (a --raise dot would vanish)
    const dotFill = !single && parseColour(c.color) ? css(parseColour(c.color)) : col['ink-3'];
    items.push({ c, num, me, w, h: d, hw: w / 2 + room, hh: d / 2 + room, font, cell, tw, fill: css(fill), digit, ring, ringOut: near && !!ring,
      edge, rank, dotFill, key: c.id != null ? 'i' + c.id : 'n' + num, bx: pl.b[0], by: pl.b[1], n: pl.n, onPit: pl.onPit });
  }
  const gapTo = it => { if (!meC) return fin(it.c.pos) ? it.c.pos : 999; const d = Math.abs(it.c.p - meC.p) % 1; return Math.min(d, 1 - d); };
  const order = items.slice().sort((a, b) => a.rank - b.rank || gapTo(a) - gapTo(b) || (fin(a.c.pos) ? a.c.pos : 999) - (fin(b.c.pos) ? b.c.pos : 999) || a.c.p - b.c.p);
  const placed = [], W = st.w, H = st.h, cx = W / 2, cy = H / 2, cap = 1.5 * D, spots = {};
  // card R9 (findings-pass-4 item 13): no two numbered discs closer than 36 px centre to centre (and never touching: a bigger or wider
  // plate needs its own half width more); a plate placed later (further from him) that finds no such spot becomes a plain dot
  const apart = (it, x, y) => {
    for (const o of placed) if (Math.hypot(o.x - x, o.y - y) < Math.max(36 * dk, (Math.max(o.w, o.h) + Math.max(it.w, it.h)) / 2 + gap)) return false;
    return true;
  };
  const free = (it, x, y) => {
    for (const o of placed) if (Math.abs(o.x - x) < o.hw + it.hw + gap && Math.abs(o.y - y) < o.hh + it.hh + gap) return false;
    return apart(it, x, y);
  };
  // how much of a plate's face the plates above it leave showing (0..1)
  const over = (it, x, y, o) => {
    const ox = Math.min(x + it.w / 2, o.x + o.w / 2) - Math.max(x - it.w / 2, o.x - o.w / 2), oy = Math.min(y + it.h / 2, o.y + o.h / 2) - Math.max(y - it.h / 2, o.y - o.h / 2);
    return ox > 0 && oy > 0 ? ox * oy : 0;
  };
  const shows = (it, x, y) => {
    let hid = 0;
    for (const o of placed) hid += over(it, x, y, o);
    return Math.max(0, 1 - hid / (it.w * it.h));
  };
  // card R7 (findings-live-2 item 6b): the most of any plate already placed that this one would cover there (0..1): a plate may not
  // cover more than 15 % of another (a small plate under a three-digit pill lost its number although the pill showed 85 %)
  const covers = (it, x, y) => { let m = 0; for (const o of placed) m = Math.max(m, over(it, x, y, o) / (o.w * o.h)); return m; };
  for (const it of order) {
    const bx = clamp(it.bx, it.hw, W - it.hw), by = clamp(it.by, it.hh, H - it.hh);
    let n = it.n;
    if (n[0] * (it.bx - cx) + n[1] * (it.by - cy) < 0) n = [-n[0], -n[1]];   // outside of the track first
    const t = [n[1], -n[0]], step = D * 0.5, cand = [];
    // across the track first (0, out, in, further out ...), then staggered along it, never further than the cap
    for (let s = 0; s <= 3; s++) for (const sg of s ? [1, -1] : [1]) cand.push([0, s * sg]);
    for (let a = 1; a <= 3; a++) for (const ag of [1, -1]) for (let s = 0; s <= 3; s++) for (const sg of s ? [1, -1] : [1]) if (Math.hypot(a, s) * step <= cap + 0.01) cand.push([a * ag, s * sg]);
    // last frame's spot second (after the true spot), so a pack does not reshuffle while it glides round
    const prev = st.spots && st.spots[it.key];
    if (prev && (prev[0] || prev[1])) cand.splice(1, 0, prev);
    let spot = null, best = null;
    for (const [a, s] of cand) {
      const x = clamp(bx + (n[0] * s + t[0] * a) * step, it.hw, W - it.hw), y = clamp(by + (n[1] * s + t[1] * a) * step, it.hh, H - it.hh);
      if (free(it, x, y)) { spot = [x, y, a, s]; break; }
      if (covers(it, x, y) > 0.15 + 1e-9 || !apart(it, x, y)) continue;
      const v = shows(it, x, y);
      if (!best || v > best.v + 1e-6) best = { v, x, y, a, s };
    }
    if (!spot && best && best.v >= 0.85 - 1e-9) spot = [best.x, best.y, best.a, best.s];
    if (!spot) {
      // no room: a plain dot on its true spot, under every plate, no number (never a plate over another plate's digits)
      it.plain = true; it.why = 'overlap'; it.x = it.bx; it.y = it.by; it.vis = 1; it.moved = 0;
      continue;
    }
    it.x = spot[0]; it.y = spot[1]; it.vis = shows(it, it.x, it.y); it.moved = Math.hypot(it.x - bx, it.y - by);
    spots[it.key] = [spot[2], spot[3]];
    placed.push(it);
  }
  st.spots = spots;
  st.cap = cap;
  return order;                                                                // top first
}

// a car's lap relationship as drawn: 0 outside a race (the second guard; irdash already sends 0 there)
function lapOf(c) { return st.lapOn === false ? 0 : c.lap === 1 || c.lap === -1 ? c.lap : 0; }

function drawCars(g, list) {
  const col = st.col, k = sc(), dk = st.dk;
  const plain = list.filter(c => c.num == null || c.num === ''), numbered = list.filter(c => !(c.num == null || c.num === ''));
  // REVIEW's race story: small plain dots, Peter in gold on top. A race car with no label (position not known): a 14 px dot
  for (const c of plain.slice().sort((a, b) => (!!a.me) - (!!b.me))) {
    const race = c.id != null, [x, y] = race ? place(c).b : where(c.p), r = race ? (c.me ? 11 : 7) * dk : (c.me ? 13 : 9) * Math.max(1, k * 0.8);
    g.globalAlpha = race && c.pit && !c.me ? 0.5 : 1;
    g.beginPath(); g.arc(x, y, r + (race ? 2 * dk : 3), 0, Math.PI * 2); g.fillStyle = col.bg; g.fill();
    g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fillStyle = c.me ? col.gold : race ? (c.color || col['ink-3']) : c.color || col.muted; g.fill();
    g.globalAlpha = 1;
    if (c.lead && !race) { g.beginPath(); g.arc(x, y, r + 7, 0, Math.PI * 2); g.lineWidth = 3; g.strokeStyle = col.ink; g.stroke(); }
  }
  st.drawnList = [];
  if (!numbered.length) return;
  // single class (every car the same class colour, or none): no class colour at all, every plate --raise with --ink digits
  const key = c => (parseColour(c.color) || []).join();
  const single = new Set(numbered.filter(c => !c.me).map(key)).size <= 1;
  // card R7 (findings-live-2 item 6, the live grid picture): numbers only where he needs them. In multiclass only his class carries
  // numbers (the other classes are 14 px plain dots in their class colour); on the grid and in the formation lap only YOU and the cars
  // directly ahead and behind. Everyone else is a plain dot under the plates, never a half-hidden number.
  // P5 (findings-pass-5 item 9, pass-4 item 13): retired, his car has no dot; the page names his place ({ me: { pos, color } }) so the
  // numbers still thin out round it as in the race (not all 18)
  const meOn = numbered.find(c => c.me), meC = meOn || (st.meOff && fin(st.meOff.pos) ? { pos: st.meOff.pos, color: st.meOff.color || '' } : null), mine = meC ? key(meC) : null;
  // card R9 (findings-pass-4 item 13): a single-class pack piled its numbers up; there only YOU, the cars either side of him, the cars
  // within 3 places of him and the leader carry numbers, every other car is a 10 px dot ('far')
  const focus = single && meC && fin(meC.pos);
  const close = c => c.near === 'ahead' || c.near === 'behind' || c.lead || (fin(c.pos) && Math.abs(c.pos - meC.pos) <= 3);
  const why = c => c.me ? '' : st.start && c.near !== 'ahead' && c.near !== 'behind' ? 'start' : !single && meC && key(c) !== mine ? 'class' : focus && !close(c) ? 'far' : '';
  const kept = numbered.filter(c => !why(c));
  const all = layout(g, kept, single).reverse();                              // bottom first: the higher rank ends on top
  const demoted = numbered.filter(c => why(c)).map(c => {
    const pl = place(c);
    return { c, num: String(c.num), me: false, why: why(c), x: pl.b[0], y: pl.b[1], bx: pl.b[0], by: pl.b[1], onPit: pl.onPit, rank: 9,
      dotFill: !single && parseColour(c.color) ? css(parseColour(c.color)) : col['ink-3'],
      ring: c.off ? col['chip-off'] : c.near ? col.ink : null };       // a plain dot: no lap ring (a whole faster class wore red)
  });
  const dots = demoted.concat(all.filter(it => it.plain)), items = all.filter(it => !it.plain);
  // the cars without a number: plain 14 px dots in their fill colour with a 2 px dark keyline, under the plates (a demoted car next to
  // him or off track keeps its one ring round the dot)
  for (const it of dots) {
    const r = (it.why === 'far' ? 5 : 7) * dk;                                 // R9: the far cars of one class 10 px, the rest 14 px
    g.globalAlpha = it.c.pit && !it.me ? 0.5 : 1;
    g.beginPath(); g.arc(it.x, it.y, r + 2 * dk, 0, Math.PI * 2); g.fillStyle = col.bg; g.fill();
    g.beginPath(); g.arc(it.x, it.y, r, 0, Math.PI * 2); g.fillStyle = it.dotFill; g.fill();
    if (it.why !== 'overlap' && it.ring) { g.beginPath(); g.arc(it.x, it.y, r + 4 * dk, 0, Math.PI * 2); g.lineWidth = 2.5 * dk; g.strokeStyle = it.ring; g.stroke(); }
    g.globalAlpha = 1;
    st.drawnList.push({ id: it.c.id, p: it.c.p, num: it.num, plain: true, why: it.why || 'overlap', x: it.x, y: it.y, hw: r, hh: r, bx: it.bx, by: it.by, me: it.me, near: it.c.near || null, pit: !!it.c.pit,
      onPit: it.onPit, off: !!it.c.off, lap: lapOf(it.c), lead: !!it.c.lead, fill: it.dotFill, ring: it.why !== 'overlap' && it.ring ? it.ring : null, keyline: 2 * dk, faceW: 2 * r, faceH: 2 * r, vis: 1, moved: 0, tail: 0, cap: st.cap, rank: it.rank });
  }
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
    // the one ring: the car ahead / behind wears it 3 px outside the plate (in its lap or off colour when it has one), every other
    // ringed car as its 3 px outline; a single-class plate with none a quiet 1.5 px --ink-4 edge so its shape reads
    if (it.ring && it.ringOut) { ringPath(5.5 * dk); g.lineWidth = 3 * dk; g.strokeStyle = it.ring; g.globalAlpha = 1; g.stroke(); }
    else if (it.ring) { ringPath(1.5 * dk); g.lineWidth = 3 * dk; g.strokeStyle = it.ring; g.stroke(); }
    else if (it.edge) { ringPath(0.75 * dk); g.lineWidth = 1.5 * dk; g.strokeStyle = it.edge; g.stroke(); }
    g.globalAlpha = c.pit && !it.me ? 0.85 : 1;                               // the plate dims, the number stays readable
    // tabular digits: canvas has no font-variant-numeric and Bahnschrift's digits are proportional, so each digit sits centred
    // in a cell one '0' wide (a 1 and an 8 take the same room, numbers never jiggle)
    g.font = '700 ' + it.font + 'px ' + col.font; g.textAlign = 'center'; g.textBaseline = 'alphabetic';
    const m = g.measureText('0'), asc = m.actualBoundingBoxAscent || it.font * 0.7, dsc = m.actualBoundingBoxDescent || 0;
    g.fillStyle = it.digit;
    for (let q = 0; q < it.num.length; q++) g.fillText(it.num[q], x - it.tw / 2 + it.cell * (q + 0.5), y + (asc - dsc) / 2);
    g.globalAlpha = 1;
    st.drawnList.push({ id: c.id, p: c.p, num: it.num, plain: false, x, y, hw: it.w / 2, hh: r, bx: it.bx, by: it.by, me: it.me, near: c.near || null, pit: !!c.pit, onPit: it.onPit,
      off: !!c.off, lap: lapOf(c), lead: !!c.lead, font: it.font, fill: it.fill, digit: it.digit, edge: it.edge, ring: it.ring, ringOut: it.ringOut, cell: it.cell, textW: it.tw,
      faceW: it.w, faceH: it.h, vis: it.vis, moved: it.moved, tail: it.tail, cap: st.cap, rank: it.rank });
  }
}

// the glide (PLAN 7 decision 5): each car with an id moves from where it was drawn to its new lap fraction over the time between the
// page's last two calls (16 to 250 ms), the shortest way round the lap; a jump of more than 5 % of a lap (a tow, a reset) or into or
// out of the pit lane is not glided
const GLIDE_MAX = 250, GLIDE_SNAP = 0.05;
function glideP(a, now) { return a.dur ? a.from + (a.to - a.from) * clamp((now - a.t0) / a.dur, 0, 1) : a.to; }
function glideIn(list) {
  const now = performance.now(), seen = new Set();
  for (const c of list) {
    if (c.id == null) continue;
    seen.add(c.id);
    const a = st.glide.get(c.id), pit = !!c.pit;
    if (!a) { st.glide.set(c.id, { from: c.p, to: c.p, t0: now, dur: 0, at: now, pit }); continue; }
    const cur = glideP(a, now);
    let d = c.p - cur; d -= Math.round(d);
    if (Math.abs(d) > GLIDE_SNAP || pit !== a.pit) { a.from = a.to = c.p; a.dur = 0; }
    else { a.from = cur; a.to = cur + d; a.dur = clamp(now - a.at, 16, GLIDE_MAX); }
    a.t0 = now; a.at = now; a.pit = pit;
  }
  for (const id of Array.from(st.glide.keys())) if (!seen.has(id)) st.glide.delete(id);
}
// the cars as they stand at this frame, and whether any is still gliding
function glideNow(now) {
  let moving = false;
  const list = st.carList.map(c => {
    const a = c.id != null ? st.glide.get(c.id) : null;
    if (!a) return c;
    if (a.dur && now < a.t0 + a.dur) moving = true;
    const p = glideP(a, now);
    return Object.assign({}, c, { p: ((p % 1) + 1) % 1 });
  });
  return { list, moving };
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
  const gl = glideNow(performance.now());
  drawCars(g, gl.list);
  if (gl.moving) schedule();                                                 // still gliding: the next animation frame draws again
  // the numbered marks (REVIEW's corners), big enough from the seat. Card R8 (findings-live-2 item 23): the card's look, not gold (gold is
  // the one button): a 3 px --ink ring round a dark centre with --ink digits; the selected corner (the bottom bar's subject, { sel: true })
  // filled --ink with --bg digits
  const R = Math.round(20 * Math.max(1, k * 0.85));
  st.markDrawn = [];
  for (const m of st.markList) {
    if (!fin(m.p)) continue;
    const [x, y] = where(m.p), sel = !!m.sel;
    g.beginPath(); g.arc(x, y, R + 3, 0, Math.PI * 2); g.fillStyle = col.bg; g.fill();
    g.beginPath(); g.arc(x, y, R, 0, Math.PI * 2); g.fillStyle = sel ? col.ink : col.panel; g.fill();
    g.lineWidth = 3; g.strokeStyle = col.ink; g.stroke();
    g.fillStyle = sel ? col.bg : col.ink; g.font = '700 ' + Math.max(26, Math.round(R * 1.3)) + 'px ' + col.font; g.textAlign = 'center'; g.textBaseline = 'middle';
    g.fillText(String(m.n), x, y + 1);
    st.markDrawn.push({ n: m.n, p: m.p, x, y, r: R, sel, ring: col.ink, ringW: 3, fill: sel ? col.ink : col.panel, digit: sel ? col.bg : col.ink });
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
    const r = await fetch('/trackmap?key=' + encodeURIComponent(st.key) + '&id=' + encodeURIComponent(st.id) + (st.name ? '&name=' + encodeURIComponent(st.name) : ''), { cache: 'no-store' });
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
    st = { el, cv, word, key: o.key || '', id: o.id != null ? String(o.id) : '', name: o.name || '', size: o.size, pad: o.pad, pts: null, pit: null, pitScr: null, source: '', view: null,
      layer: document.createElement('canvas'), paint: document.createElement('canvas'), layerDirty: true, paintDirty: true, sectorList: sectorList(o.sectors),
      gain: null, markList: [], carList: [], drawnList: [], glide: new Map(), spots: {}, cur: NaN, raf: 0, timer: 0, tries: 0, status: 'loading', frames: 0, token: {}, col: {}, dk: 1 };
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
  cars(list, o) { if (!st) return; st.lapOn = !(o && o.race === false); st.start = !!(o && o.start); st.meOff = (o && o.me) || null; st.carList = (list || []).filter(c => c && fin(c.p)); glideIn(st.carList); schedule(); },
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
  get markLook() { return st && st.markDrawn ? st.markDrawn.map(d => Object.assign({}, d)) : []; },   // (tests) the marks of the last frame
  get pitLane() { return !!(st && st.pitScr); },
  get view() { const v = st && st.view; return v ? { ang: Math.round(v.ang * 180 / Math.PI), gain: v.gain, fill: v.fill.slice() } : null; },
  get status() { return st ? st.status : ''; },
  get frames() { return st ? st.frames : 0; },
};
export { TrackMapView as Map };
export default TrackMapView;
