/* chart.js (W4-2): the ONE trace engine of REVIEW. The MoTeC / Delta stack: every row on one distance axis, the delta row first
   in gold (it tells Peter where to look), then speed, pedals, steering, gear; corner bands and names along the top; one cursor line
   across every row; a readout column that always shows the cursor's values in big type (no mouse-only tooltips, he reads from the seat).
     Chart.mount(el, { x: { len, unit: 'm' }, rows: [{ key, label, unit, kind: 'line'|'step', min?, max?, weight?,
                     series: [{ label, color: 'gold'|'ink'|'gain'|'loss'|..., data: Float32Array, alpha?, width? }] }],
                     corners: [{ n, label, p0, pa, p1 }], readout: el2 })      p0/pa/p1 are lap fractions (as /analysis/channels sends them)
     Chart.setCursor(m)  Chart.setRange(a, b)  Chart.zoomCorner(n)  Chart.zoomLap()  Chart.onCursor(fn)  Chart.update(rows)  Chart.unmount()
     Chart.fromPwb(arrayBuffer, { units: 'mph'|'km/h' }) -> rows (rows.x, rows.corners, rows.head ride along)
   The readout element sits beside el with the same top: its blocks are placed at the rows' heights so a value lines up with its trace.
   Drawing: the rows, bands and traces go into one offscreen layer, rebuilt only when the range, the data or the size changes; a
   cursor move copies that layer and draws one line. Nothing is drawn while the page is hidden (it catches up when shown).
   Colours come only from design.css tokens (read once at mount). Data is on the 1 m grid: sample i is at i * len / (n - 1) metres. */

const BAND_H = 56;      // corner names along the top (24 px text)
const AXIS_H = 40;      // distance labels along the bottom (24 px text)
const GAP = 12;         // between rows
const PAD_X = 8;
const MIN_SPAN = 40;    // metres: the closest zoom
const FT_PER_M = 3.28084;   // x.unit 'ft': the axis and the readout in feet (the data stays in metres)
const WEIGHT = { delta: 1.25, speed: 1.15, brake: 0.95, throttle: 0.95, steer: 0.9, gear: 0.6 };

let st = null;          // the one mounted chart (REVIEW shows one stack at a time)

function tok(name) { return getComputedStyle(document.documentElement).getPropertyValue('--' + name).trim(); }
function colourOf(c) {
  const name = String(c || 'ink').replace(/^var\(--|\)$/g, '').replace(/^--/, '');
  return (st && st.col[name]) || (st.col[name] = tok(name)) || st.col.ink;
}
function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }
function fin(v) { return typeof v === 'number' && isFinite(v); }

// a value at metres m (linear between samples; a step row holds its value)
function valueAt(data, m, kind) {
  if (!data || !data.length) return NaN;
  const f = m / st.step;
  if (kind === 'step') return data[clamp(Math.round(f), 0, data.length - 1)];
  const i = Math.floor(f);
  if (i < 0) return data[0];
  if (i >= data.length - 1) return data[data.length - 1];
  const a = data[i], b = data[i + 1];
  return a + (b - a) * (f - i);
}

function fmt(row, v) {
  if (!fin(v)) return '–';
  if (row.fmt) return row.fmt(v);
  const u = row.unit || '';
  if (row.key === 'gear' || row.kind === 'step') return v < -0.5 ? 'R' : Math.round(v) === 0 ? 'N' : String(Math.round(v));
  if (u === 's') return window.Fmt.gap(v);        // the one timing formatter (lib/format.js)
  if (u === 'deg') return (v < 0 ? '−' : '') + Math.abs(Math.round(v));
  return String(Math.round(v));
}

// ---------- layout ----------
// readout lines: two values a line (this lap, reference); a row is never shorter than its values side by side with its name
const VAL_H = 42, LAB_H = 30;
function valLines(r) { return Math.ceil(Math.max(1, r.series.length) / 2); }
function layout() {
  const w = st.size.w, h = st.size.h;
  st.w = w; st.h = h;
  st.x0 = PAD_X; st.x1 = Math.max(PAD_X + 10, w - PAD_X);
  const top = BAND_H, bottom = h - AXIS_H, n = st.rows.length;
  const avail = Math.max(10, bottom - top - GAP * Math.max(0, n - 1));
  const ws = st.rows.map(r => r.weight || WEIGHT[r.key] || 1), hs = ws.map(() => 0), fixed = ws.map(() => false);
  for (let pass = 0; pass <= n; pass++) {
    let free = avail, wsum = 0, changed = false;
    st.rows.forEach((r, i) => { if (fixed[i]) free -= hs[i]; else wsum += ws[i]; });
    st.rows.forEach((r, i) => {
      if (fixed[i]) return;
      hs[i] = Math.max(0, free) * ws[i] / (wsum || 1);
      const need = valLines(r) * VAL_H + 4;
      if (hs[i] < need) { hs[i] = need; fixed[i] = true; changed = true; }
    });
    if (!changed) break;
  }
  let y = top;
  st.box = st.rows.map((r, i) => { const b = { key: r.key, y0: y, y1: y + hs[i], tall: hs[i] >= LAB_H + valLines(r) * VAL_H }; y += hs[i] + GAP; return b; });
  placeReadout();
}

// y range of a row over the whole lap (so zooming never rescales a row under his eyes)
function yRange(r) {
  if (fin(r.min) && fin(r.max)) return [r.min, r.max];
  let lo = Infinity, hi = -Infinity;
  for (const s of r.series) { const d = s.data; if (!d) continue; for (let i = 0; i < d.length; i++) { const v = d[i]; if (v < lo) lo = v; if (v > hi) hi = v; } }
  if (!fin(lo)) { lo = 0; hi = 1; }
  if (r.key === 'delta') { const m = Math.max(Math.abs(lo), Math.abs(hi), 0.05); lo = -m; hi = m; }
  if (r.kind === 'step') { lo -= 0.5; hi += 0.5; }
  if (fin(r.min)) lo = r.min; if (fin(r.max)) hi = r.max;
  const pad = (hi - lo) * 0.08 || 1;
  return [lo - (fin(r.min) ? 0 : pad), hi + (fin(r.max) ? 0 : pad)];
}

function xOf(m) { return st.x0 + (m - st.a) / (st.b - st.a) * (st.x1 - st.x0); }
function mOf(x) { return st.a + (x - st.x0) / (st.x1 - st.x0) * (st.b - st.a); }

// ---------- the static layer: rows, bands, grid, traces ----------
// The plot area is painted straight into a pixel buffer: per pixel column the trace is one vertical span from the lowest to the
// highest value it takes there, widened by half the line width, with soft (partly covered) top and bottom pixels. Canvas paths
// were measured first: a 4000-point lap with sensor noise cost 0.75 ms per trace to stroke or fill on this PC's software canvas,
// 10 ms for the stack; the spans cost a fraction of that and keep every peak. Text (corner names, distances) stays on the canvas.
function rgbaOf(s) {
  s = String(s || '').trim();
  if (s.charAt(0) === '#') { const h = s.length === 4 ? s.charAt(1) + s.charAt(1) + s.charAt(2) + s.charAt(2) + s.charAt(3) + s.charAt(3) : s.slice(1, 7); return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16), 1]; }
  const m = s.match(/[\d.]+/g) || ['0', '0', '0'];
  return [+m[0], +m[1], +m[2], m[3] != null ? +m[3] : 1];
}
function pack(r, g, b) { return (0xff000000 | (b << 16) | (g << 8) | r) >>> 0; }

// the buffer: P = pixels (0xAABBGGRR), PW x PH device pixels starting at (OX, OY) on the layer
let P = null, PW = 0, PH = 0;
// blend colour c (rgba) at alpha a into rows [ya, yb) of column x, the end rows partly (device pixels, clipped to cy0..cy1)
function span(x, ya, yb, c, a, cy0, cy1) {
  if (x < 0 || x >= PW) return;
  if (ya < cy0) ya = cy0; if (yb > cy1) yb = cy1;
  if (!(yb > ya)) return;
  const r0 = Math.floor(ya), r1 = Math.ceil(yb) - 1;
  blend(r0 * PW + x, c, a * (Math.min(yb, r0 + 1) - ya));
  if (r1 > r0) blend(r1 * PW + x, c, a * (yb - r1));
  if (r1 - r0 < 2) return;
  // the fully covered rows: one alpha, so the sums are worked out once
  const q = 1 - a, ar = c[0] * a, ag = c[1] * a, ab = c[2] * a;
  for (let i = (r0 + 1) * PW + x, e = r1 * PW + x; i < e; i += PW) {
    const d = P[i];
    P[i] = (0xff000000 | (((ab + ((d >>> 16) & 255) * q) | 0) << 16) | (((ag + ((d >>> 8) & 255) * q) | 0) << 8) | ((ar + (d & 255) * q) | 0)) >>> 0;
  }
}
function blend(i, c, k) {
  if (!(k > 0)) return;
  const d = P[i], q = 1 - k;
  P[i] = (0xff000000 | (((c[2] * k + ((d >>> 16) & 255) * q) | 0) << 16) | (((c[1] * k + ((d >>> 8) & 255) * q) | 0) << 8) | ((c[0] * k + (d & 255) * q) | 0)) >>> 0;
}
// a rectangle, row by row (the pixels of a row sit together in memory)
function rect(xa, xb, ya, yb, c, a, cy0, cy1) {
  const x0 = Math.max(0, Math.floor(xa)), x1 = Math.min(PW, Math.ceil(xb));
  if (ya < cy0) ya = cy0; if (yb > cy1) yb = cy1;
  if (!(yb > ya) || x1 <= x0) return;
  for (let y = Math.floor(ya), r1 = Math.ceil(yb) - 1; y <= r1; y++) {
    const k = a * (Math.min(yb, y + 1) - Math.max(ya, y)); if (!(k > 0)) continue;
    const q = 1 - k, ar = c[0] * k, ag = c[1] * k, ab = c[2] * k;
    for (let i = y * PW + x0, e = y * PW + x1; i < e; i++) {
      const d = P[i];
      P[i] = (0xff000000 | (((ab + ((d >>> 16) & 255) * q) | 0) << 16) | (((ag + ((d >>> 8) & 255) * q) | 0) << 8) | ((ar + (d & 255) * q) | 0)) >>> 0;
    }
  }
}

// per device column of the plot: the lowest and highest value the lap takes in it (interpolated at the column's edges, every
// sample between); a NaN (a part lap not driven there) leaves the column empty
function columns(d) {
  const W = PW;
  if (!st.cLo || st.cLo.length < W) { st.cLo = new Float32Array(W); st.cHi = new Float32Array(W); }
  const lo = st.cLo, hi = st.cHi, mpp = (st.b - st.a) / W, n = d.length;
  // past the end of this lap's arrays (a shorter lap than the axis) there is nothing: a gap, not the last value held
  const at = f => { if (f < 0) f = 0; if (f > n - 1) return f - (n - 1) < 1e-6 ? d[n - 1] : NaN; const i = f | 0; if (i >= n - 1) return d[n - 1]; const a = d[i]; return a + (d[i + 1] - a) * (f - i); };
  const k = mpp / st.step;
  let fA = st.a / st.step, vA = at(fA);
  for (let c = 0; c < W; c++) {
    const fB = fA + k, vB = at(fB);
    let l = vA < vB ? vA : vB, h = vA < vB ? vB : vA;
    for (let i = fA > 0 ? Math.ceil(fA) : 0, e = fB < n - 1 ? fB | 0 : n - 1; i <= e; i++) { const v = d[i]; if (v < l) l = v; else if (v > h) h = v; else if (v !== v) l = NaN; }
    if (vA !== vA || vB !== vB) l = NaN;
    lo[c] = l; hi[c] = h; fA = fB; vA = vB;
  }
}

function renderLayer() {
  const t0 = performance.now();
  const dpr = window.devicePixelRatio || 1, w = st.w, h = st.h;
  const L = st.layer;
  if (L.width !== Math.round(w * dpr) || L.height !== Math.round(h * dpr)) { L.width = Math.round(w * dpr); L.height = Math.round(h * dpr); }
  const g = L.getContext('2d');
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  g.globalAlpha = 1; g.fillStyle = st.col.bg; g.fillRect(0, 0, w, h);
  const top = BAND_H, bottom = h - AXIS_H, font = st.col.font;
  const C = st.rgba || (st.rgba = {});
  for (const k of ['bg', 'ink', 'line', 'dim', 'gain', 'loss', 'amber', 'cyan', 'gold']) if (!C[k]) C[k] = rgbaOf(st.col[k]);

  // the pixel buffer for the plot area
  const OX = Math.round(st.x0 * dpr), OY = Math.round(top * dpr);
  PW = Math.max(1, Math.round((st.x1 - st.x0) * dpr)); PH = Math.max(1, Math.round((bottom - top) * dpr));
  if (!st.img || st.img.width !== PW || st.img.height !== PH) { st.img = new ImageData(PW, PH); st.pix = new Uint32Array(st.img.data.buffer); }
  P = st.pix;
  const bg = C.bg; P.fill(pack(bg[0], bg[1], bg[2]));
  const X = m => ((m - st.a) / (st.b - st.a)) * PW;            // metres -> buffer column
  const full0 = 0, full1 = PH;

  // corner bands across every row (a flat lighter fill), the corner's name at its apex along the top (canvas text)
  g.font = '600 22px ' + font; g.textAlign = 'center'; g.textBaseline = 'middle';
  const band = pack((bg[0] + (C.ink[0] - bg[0]) * 0.06) | 0, (bg[1] + (C.ink[1] - bg[1]) * 0.06) | 0, (bg[2] + (C.ink[2] - bg[2]) * 0.06) | 0);
  let lastRight = -1e9, lastApexX = -1e9;
  for (const c of st.corners) {
    const d0 = c.p0 * st.len, d1 = (c.p1 > c.p0 ? c.p1 : 1) * st.len, da = c.pa * st.len;
    if (d1 < st.a || d0 > st.b) continue;
    const xa = Math.max(0, Math.round(X(d0))), xb = Math.min(PW, Math.max(xa + 1, Math.round(X(d1))));
    for (let y = 0; y < PH; y++) P.fill(band, y * PW + xa, y * PW + xb);
    const xApex = xOf(da);
    g.globalAlpha = 0.5; g.fillStyle = st.col.ink; g.fillRect(xApex - 0.5, top - 8, 1, 8);
    const text = c.label || ('T' + c.n), tw = g.measureText(text).width, xc = clamp(xApex, st.x0 + tw / 2, st.x1 - tw / 2);
    if (xc - lastApexX >= 38 && xc - tw / 2 > lastRight + 10) {
      g.globalAlpha = 1; g.fillStyle = st.col.muted; g.fillText(text, xc, top / 2);
      lastRight = xc + tw / 2; lastApexX = xc;
    }
  }

  // distance grid: a round step at least 160 px apart. P4 (findings-pass-4 item 9): in feet (x.unit 'ft') round feet, at least 90 px
  // apart (a whole lap: every 1000 ft); a label that would touch the one before it is left out, its line stays
  const ft = st.unit === 'ft', k = ft ? FT_PER_M : 1, span_ = (st.b - st.a) * k;
  const steps = ft ? [25, 50, 100, 250, 500, 1000, 2000, 5000, 10000] : [10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 5000];
  let stepU = steps[steps.length - 1];
  // P5 (findings-pass-5 item 12): feet at least 160 px apart too (a whole lap was 15 ticks of 500 ft; now every 1000 ft), and the unit
  // said once, on the last label (3000 ... 8000 ft), not on every tick
  for (const s of steps) if (s / span_ * (st.x1 - st.x0) >= 160) { stepU = s; break; }
  g.globalAlpha = 1; g.font = '24px ' + font; g.fillStyle = st.col.dim;
  const labels = [];
  for (let u = Math.ceil(st.a * k / stepU) * stepU; u <= st.b * k + 1e-6; u += stepU) {
    const m = u / k, xc = Math.round(X(m));
    rect(Math.min(xc, PW - 1), Math.min(xc, PW - 1) + Math.max(1, Math.round(dpr)), full0, full1, C.line, C.line[3], full0, full1);
    labels.push({ u, x: xOf(m) });
  }
  const place = (lb, text) => { const tw = g.measureText(text).width, align = lb.x < st.x0 + 60 ? 'left' : lb.x > st.x1 - 60 ? 'right' : 'center'; return { text, align, l: align === 'left' ? lb.x : align === 'right' ? lb.x - tw : lb.x - tw / 2, tw }; };
  const shown = labels.map((lb, i) => place(lb, String(lb.u) + (i === labels.length - 1 ? (ft ? ' ft' : ' m') : '')));
  // the last label (with the unit) first, then the others left to right, each kept only clear of the ones kept before it
  const keep = new Array(shown.length).fill(false), clear = (a, b) => a.l + a.tw + 12 <= b.l || b.l + b.tw + 12 <= a.l;
  if (shown.length) keep[shown.length - 1] = true;
  for (let i = 0; i < shown.length - 1; i++) keep[i] = shown.every((o, j) => !keep[j] || j === i || clear(shown[i], o));
  st.axisLabels = shown.filter((o, i) => keep[i]).map(o => o.text);           // tests read what the axis says
  shown.forEach((o, i) => { if (!keep[i]) return; g.textAlign = o.align; g.fillText(o.text, labels[i].x, bottom + AXIS_H / 2 + 2); });

  st.rows.forEach((r, k) => {
    const b = st.box[k], yr = st.yr[k];
    const cy0 = (b.y0 - top) * dpr, cy1 = (b.y1 - top) * dpr;
    const Y = v => (b.y1 - top - (v - yr[0]) / (yr[1] - yr[0]) * (b.y1 - b.y0)) * dpr;   // value -> buffer row
    // the row's floor, and zero where zero means something (delta, steering)
    rect(0, PW, cy1 - dpr, cy1, C.line, C.line[3], cy0, cy1);
    if (yr[0] < 0 && yr[1] > 0) { const z = Y(0); rect(0, PW, z - dpr / 2, z + dpr / 2, C.dim, C.dim[3], cy0, cy1); }
    // the delta row: local delta-slope shading (stronger loss wash where actively losing time dDelta/dm > 0.0012 vs softer carried wash)
    if (r.key === 'delta' && r.series[0] && r.series[0].data) {
      columns(r.series[0].data);
      const z = Y(0), lo = st.cLo, hi = st.cHi;
      const mpp = Math.max(0.05, (st.b - st.a) / Math.max(1, PW));
      const win = Math.max(1, Math.round(6 / mpp));
      for (let c = 0; c < PW; c++) {
        const v = (lo[c] + hi[c]) / 2; if (v !== v) continue;
        const cPrev = Math.max(0, c - win);
        const vPrev = (lo[cPrev] + hi[cPrev]) / 2;
        const slope = (vPrev === vPrev && c > cPrev) ? (v - vPrev) / ((c - cPrev) * mpp) : 0;
        const y = Y(v);
        if (v > 0) span(c, y, z, C.loss, slope > 0.0012 ? 0.44 : 0.16, cy0, cy1);
        else if (v < 0) span(c, z, y, C.gain, slope < -0.0012 ? 0.36 : 0.16, cy0, cy1);
      }
    }
    // Background zone shading bands (e.g. ABS engagement on Brake lane, Coasting dead-zones on Throttle lane)
    if (Array.isArray(r.bands)) {
      for (const bd of r.bands) {
        if (!bd || !bd.mask || !bd.mask.length) continue;
        const bNm = tokName(bd.color || 'amber'), bCol = C[bNm] || (C[bNm] = rgbaOf(colourOf(bNm)));
        const bA = (bd.alpha != null ? bd.alpha : 0.22) * bCol[3];
        const msk = bd.mask, mn = msk.length, mpp = (st.b - st.a) / PW;
        for (let c = 0; c < PW; c++) {
          const idx = Math.round((st.a + (c + 0.5) * mpp) / st.step);
          if (idx >= 0 && idx < mn && msk[idx] > 0.5) span(c, cy0, cy1, bCol, bA, cy0, cy1);
        }
      }
    }
    r.series.forEach((s, j) => {
      if (!s.data) return;
      const nm = tokName(s.color || (j ? 'cyan' : 'gold')), col = C[nm] || (C[nm] = rgbaOf(colourOf(nm)));
      const a = (s.alpha != null ? s.alpha : 1) * col[3];
      const half = (s.width || (r.key === 'delta' ? 3.8 : j % 2 ? 2.2 : 2.8)) / 2 * dpr;
      const dashed = !!s.dash, dashStep = Math.max(4, Math.round(6 * dpr));
      if (r.kind === 'step') { stepTrace(s.data, X, Y, half, col, a, cy0, cy1); return; }
      columns(s.data);
      const lo = st.cLo, hi = st.cHi;
      // each column also takes its neighbours' range, so a steep edge (a pedal going down) is as thick as a flat line
      const rad = Math.max(1, Math.round(half));
      for (let c = 0; c < PW; c++) {
        if (dashed && (((c / dashStep) | 0) & 1) === 1) continue;
        let l = lo[c], hh = hi[c]; if (l !== l) continue;
        for (let q = Math.max(0, c - rad), e = Math.min(PW - 1, c + rad); q <= e; q++) { const v = lo[q]; if (v !== v) continue; if (v < l) l = v; if (hi[q] > hh) hh = hi[q]; }
        span(c, Y(hh) - half, Y(l) + half, col, a, cy0, cy1);
      }
    });
  });
  L.getContext('2d').putImageData(st.img, OX, OY);
  // Subtle left-inset channel watermarks (ΔT, SPD, BRK, THR, STR, GEAR)
  const WM = { delta: 'ΔT', speed: 'SPD', brake: 'BRK', throttle: 'THR', steer: 'STR', gear: 'GEAR', rpm: 'RPM' };
  g.save();
  g.font = '700 14px ' + font;
  g.textAlign = 'left';
  g.textBaseline = 'top';
  g.fillStyle = st.col['ink-3'] || st.col.muted;
  g.globalAlpha = 0.58;
  st.rows.forEach((r, k) => {
    const b = st.box[k];
    const lbl = WM[r.key] || String(r.label || r.key || '').slice(0, 4).toUpperCase();
    if (lbl && b && (b.y1 - b.y0) >= 24) g.fillText(lbl, st.x0 + 8, b.y0 + 5);
  });
  g.restore();
  P = null;
  st.layerDirty = false; st.layers++;
  st.layerMs = performance.now() - t0;
}

// gear: flat runs and upright steps, each a span per column
function stepTrace(d, X, Y, half, col, a, cy0, cy1) {
  const i0 = Math.max(0, Math.floor(st.a / st.step) - 1), i1 = Math.min(d.length - 1, Math.ceil(st.b / st.step) + 1);
  let i = i0;
  while (i <= i1) {
    const v = d[i]; let j = i;
    while (j + 1 <= i1 && d[j + 1] === v) j++;
    if (v === v) {
      const xa = X(i * st.step), xb = X(Math.min(j + 1, i1) * st.step), y = Y(v);
      rect(xa, Math.max(xa + 1, xb), y - half, y + half, col, a, cy0, cy1);
      const nv = d[j + 1];
      if (j + 1 <= i1 && nv === nv) { const y2 = Y(nv); rect(xb - half, xb + half, Math.min(y, y2) - half, Math.max(y, y2) + half, col, a, cy0, cy1); }
    }
    i = j + 1;
  }
}

// ---------- each frame: the layer plus the cursor ----------
function compose() {
  const t0 = performance.now();
  const dpr = window.devicePixelRatio || 1, cv = st.cv;
  if (cv.width !== Math.round(st.w * dpr) || cv.height !== Math.round(st.h * dpr)) { cv.width = Math.round(st.w * dpr); cv.height = Math.round(st.h * dpr); }
  const g = cv.getContext('2d');
  g.setTransform(1, 0, 0, 1, 0, 0);
  g.drawImage(st.layer, 0, 0);
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  // Click-and-drag box zoom selection overlay
  if (st.boxZoom && fin(st.boxA) && fin(st.boxB)) {
    const xa = xOf(Math.min(st.boxA, st.boxB)), xb = xOf(Math.max(st.boxA, st.boxB));
    g.globalAlpha = 0.20; g.fillStyle = st.col.gold; g.fillRect(xa, BAND_H, xb - xa, st.h - AXIS_H - BAND_H);
    g.globalAlpha = 0.9; g.strokeStyle = st.col.gold; g.lineWidth = 2;
    g.beginPath(); g.moveTo(xa, BAND_H); g.lineTo(xa, st.h - AXIS_H); g.moveTo(xb, BAND_H); g.lineTo(xb, st.h - AXIS_H); g.stroke();
    g.globalAlpha = 1;
  }
  if (st.cursor >= st.a && st.cursor <= st.b) {
    const x = Math.round(xOf(st.cursor)) + 0.5;
    g.globalAlpha = 1; g.strokeStyle = st.col.ink; g.lineWidth = 2;
    g.beginPath(); g.moveTo(x, BAND_H - 10); g.lineTo(x, st.h - AXIS_H); g.stroke();
    st.rows.forEach((r, k) => {
      const b = st.box[k], yr = st.yr[k];
      r.series.forEach((s, j) => {
        const v = valueAt(s.data, st.cursor, r.kind); if (!fin(v)) return;
        const y = clamp(b.y1 - (v - yr[0]) / (yr[1] - yr[0]) * (b.y1 - b.y0), b.y0, b.y1);
        g.beginPath(); g.arc(x, y, 5, 0, Math.PI * 2);
        g.globalAlpha = 1; g.fillStyle = colourOf(s.color || (j ? 'ink' : 'gold')); g.fill();
        g.lineWidth = 2; g.strokeStyle = st.col.bg; g.stroke();
      });
    });
  }
  st.dirty = false; st.frames++;
  st.frameMs = performance.now() - t0;
  writeReadout();
}

// ---------- the readout column ----------
const CSS = '.chro{position:relative;font-family:var(--font);font-variant-numeric:tabular-nums}' +
  '.chro-top,.chro-row,.chro-key{position:absolute;left:0;right:0;display:flex;overflow:hidden}' +
  '.chro-top{top:0;align-items:center;column-gap:20px}.chro-m{font-size:var(--t-read);color:var(--ink)}' +
  '.chro-c{font-size:var(--t-body);color:var(--muted);letter-spacing:var(--track)}' +
  '.chro-row{flex-direction:column;justify-content:center}' +
  '.chro-row.flat{flex-direction:row;align-items:center;justify-content:space-between;column-gap:16px}' +
  '.chro-l{font-size:var(--t-body);color:var(--muted);letter-spacing:var(--track);text-transform:uppercase;font-weight:600;line-height:1.2;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;min-width:0}' +
  '.chro-l i{font-style:normal;text-transform:none;letter-spacing:0;font-weight:400;color:var(--dim);margin-left:8px}.chro-row.flat .chro-l i{display:none}' +
  '.chro-vals{display:grid;grid-template-columns:repeat(2,2.4em) auto;column-gap:12px;align-items:baseline;justify-content:end;font-size:var(--t-read);flex:none}' +
  '.chro-v{font-size:var(--t-read);line-height:1.15;text-align:right;white-space:nowrap}.chro-v.wide{grid-column:span 3}' +
  '.chro-diff{font-size:var(--t-micro);font-weight:700;padding:2px 6px;border-radius:4px;background:var(--raise);border:1px solid var(--line);color:var(--ink-3);min-width:52px;text-align:center;white-space:nowrap}' +
  '.chro-diff.gain{color:var(--gain);border-color:var(--gain);background:var(--gain-wash)}' +
  '.chro-diff.loss{color:var(--loss);border-color:var(--loss);background:var(--loss-wash)}' +
  // the key (which column is which lap) sits in the top band beside the cursor's distance, never over a row: rows can run into the axis band when the stack is short
  '.chro-key{top:0;align-items:center;justify-content:flex-end}' +
  '.chro-row.flat .chro-l{white-space:normal;line-height:1.1;text-overflow:clip}' +
  '.chro-k{font-size:var(--t-micro);text-align:right;letter-spacing:var(--track);text-transform:uppercase;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}';
function tokName(c) { return String(c || 'ink').replace(/^var\(--|\)$/g, '').replace(/^--/, ''); }
function placeReadout() {
  const ro = st.readout; if (!ro) return;
  if (!st.roBuilt) {
    if (!document.getElementById('chro-css')) { const s = document.createElement('style'); s.id = 'chro-css'; s.textContent = CSS; document.head.appendChild(s); }
    const mk = (tag, cls, text) => { const e = document.createElement(tag); e.className = cls; if (text != null) e.textContent = text; return e; };
    ro.classList.add('chro'); ro.textContent = '';
    st.ro = { top: mk('div', 'chro-top'), m: mk('span', 'chro-m'), c: mk('span', 'chro-c'), rows: [], key: null };
    st.ro.top.append(st.ro.m, st.ro.c); ro.appendChild(st.ro.top);
    st.rows.forEach(r => {
      const d = mk('div', 'chro-row'); d.dataset.key = r.key;
      const l = mk('span', 'chro-l', r.label || r.key.toUpperCase());
      if (r.unit) l.appendChild(mk('i', '', r.unit));
      const box = mk('div', 'chro-vals');
      const vals = r.series.map((s, j) => {
        const v = mk('span', 'chro-v' + (r.series.length === 1 ? ' wide' : '')); v.dataset.series = String(j);
        v.style.color = 'var(--' + tokName(s.color || (j ? 'ink' : 'gold')) + ')';
        if (s.alpha != null && s.alpha < 1) v.style.opacity = String(Math.max(0.6, s.alpha));
        box.appendChild(v); return v;
      });
      let diffEl = null;
      if (r.series.length === 2) {
        diffEl = mk('span', 'chro-diff', '–');
        box.appendChild(diffEl);
      }
      d.append(l, box); ro.appendChild(d); st.ro.rows.push({ el: d, vals, diffEl });
    });
    // which column is which lap, once, under the values (from the first row that has both laps)
    const pair = st.rows.find(r => r.key !== 'delta' && r.series.length === 2);
    if (pair) {
      const key = mk('div', 'chro-key'), box = mk('div', 'chro-vals');
      pair.series.forEach((s, j) => { const k = mk('span', 'chro-k', s.label || ''); k.style.color = 'var(--' + tokName(s.color || (j ? 'ink' : 'gold')) + ')'; box.appendChild(k); });
      const dk = mk('span', 'chro-k', 'Δ'); dk.style.color = 'var(--ink-3)'; dk.style.minWidth = '52px'; dk.style.textAlign = 'center'; box.appendChild(dk);
      key.appendChild(box); ro.appendChild(key); st.ro.key = key;
    }
    st.roBuilt = true;
  }
  ro.style.height = st.h + 'px';
  st.ro.top.style.height = BAND_H + 'px';
  if (st.ro.key) st.ro.key.style.height = BAND_H + 'px';
  st.box.forEach((b, k) => {
    const e = st.ro.rows[k].el; e.style.top = b.y0 + 'px'; e.style.height = (b.y1 - b.y0) + 'px';
    e.classList.toggle('flat', !b.tall);     // too short for the name over the values: the name goes beside them
  });
}
function writeReadout() {
  if (!st.ro) return;
  const m = st.cursor;
  st.ro.m.textContent = st.unit === 'ft' ? Math.round(m * FT_PER_M) + ' ft' : Math.round(m) + ' m';
  const c = cornerAt(m);
  st.ro.c.textContent = c ? (c.label || 'T' + c.n) : '';
  st.rows.forEach((r, k) => {
    const rowRo = st.ro.rows[k];
    const v0 = r.series[0] ? valueAt(r.series[0].data, m, r.kind) : NaN;
    const v1 = r.series[1] ? valueAt(r.series[1].data, m, r.kind) : NaN;
    r.series.forEach((s, j) => { rowRo.vals[j].textContent = fmt(r, j === 0 ? v0 : j === 1 ? v1 : valueAt(s.data, m, r.kind)); });
    if (rowRo.diffEl) {
      if (fin(v0) && fin(v1)) {
        const d = Math.round(v0 - v1);
        const unitS = r.unit === '%' ? '%' : r.unit === 'deg' ? '°' : '';
        rowRo.diffEl.textContent = d === 0 ? '0' : (d > 0 ? '+' : '−') + Math.abs(d) + unitS;
        let cls = 'chro-diff';
        if (r.key === 'speed' || r.key === 'throttle') cls += d > 0 ? ' gain' : d < 0 ? ' loss' : '';
        else if (r.key === 'brake') cls += d > 2 ? ' loss' : d < -2 ? ' gain' : '';
        rowRo.diffEl.className = cls;
      } else {
        rowRo.diffEl.textContent = '–';
        rowRo.diffEl.className = 'chro-diff';
      }
    }
  });
}
function cornerAt(m) {
  const p = m / st.len;
  for (const c of st.corners) { const p1 = c.p1 > c.p0 ? c.p1 : 1; if (p >= c.p0 && p <= p1) return c; }
  return null;
}

// ---------- scheduling: draw on change only, never while hidden ----------
// the size comes from a ResizeObserver: reading clientWidth here would force a page layout on every frame
function shown() { return !document.hidden && st.cv.isConnected && st.size.w > 0 && st.size.h > 0; }
function schedule() {
  if (!st || st.raf) return;
  st.raf = requestAnimationFrame(() => { if (st) { st.raf = 0; flush(); } });
}
function flush() {
  if (!st) return;
  if (!shown()) { st.waiting = true; return; }
  st.waiting = false;
  if (st.size.w !== st.w || st.size.h !== st.h) { layout(); st.layerDirty = true; }
  if (st.layerDirty) { renderLayer(); st.dirty = true; }
  if (st.dirty) compose();
}
function onVisible() { if (st && st.waiting && !document.hidden) schedule(); }

function setCursorM(m, quiet) {
  if (!st || !fin(m)) return;
  m = clamp(m, 0, st.len);
  if (m === st.cursor) return;
  st.cursor = m; st.dirty = true; schedule();
  if (!quiet) st.listeners.forEach(fn => { try { fn(m); } catch (e) { console.warn('chart cursor', e); } });
}
function setRangeM(a, b) {
  if (!st || !fin(a) || !fin(b)) return;
  if (b < a) { const t = a; a = b; b = t; }
  let span = Math.max(MIN_SPAN, Math.min(st.len, b - a));
  const mid = (a + b) / 2;
  span = Math.min(span, st.len);                       // a stack shorter than the closest zoom shows all of it
  a = clamp(mid - span / 2, 0, Math.max(0, st.len - span)); b = a + span;
  if (a === st.a && b === st.b) return;
  st.a = a; st.b = b; st.layerDirty = true; schedule();
}

function prep(rows) {
  return rows.map(r => Object.assign({ series: [] }, r, { series: (r.series || []).filter(s => s && s.data) }));
}

export const Chart = {
  mount(el, o) {
    if (st) Chart.unmount();
    o = o || {};
    const rows = prep(o.rows || []);
    const n0 = rows.reduce((m, r) => Math.max(m, ...r.series.map(s => s.data.length)), 0) || 2;
    const len = (o.x && o.x.len) || n0 - 1;
    const cv = document.createElement('canvas');
    cv.style.display = 'block'; cv.style.width = '100%'; cv.style.height = '100%'; cv.style.touchAction = 'none';
    el.appendChild(cv);
    st = {
      el, cv, layer: document.createElement('canvas'), readout: o.readout || null, rows, corners: (o.corners || []).slice().sort((a, b) => a.pa - b.pa),
      len, n: n0, step: len / Math.max(1, n0 - 1), a: 0, b: len, cursor: 0, listeners: [], col: {}, raf: 0, unit: o.x && o.x.unit === 'ft' ? 'ft' : 'm',
      layerDirty: true, dirty: true, frames: 0, layers: 0, frameMs: 0, layerMs: 0, w: 0, h: 0, box: [], roBuilt: false,
    };
    for (const k of ['bg', 'ink', 'ink-3', 'muted', 'dim', 'line', 'gold', 'gain', 'loss', 'panel', 'amber', 'cyan']) st.col[k] = tok(k);
    st.col.font = tok('font') || 'sans-serif';
    st.yr = rows.map(yRange);
    // Click-and-drag box zoom (double-click resets full lap), click sets cursor, hover previews cursor, wheel zooms around cursor
    const atX = e => { const r = cv.getBoundingClientRect(); return mOf(clamp(e.clientX - r.left, st.x0, st.x1)); };
    st.down = false; st.boxZoom = false; st.boxA = NaN; st.boxB = NaN; st.downX = 0;
    st.h_down = e => {
      if (e.button !== 0) return;
      st.down = true; st.boxZoom = false; st.downX = e.clientX; st.boxA = atX(e); st.boxB = st.boxA;
      try { cv.setPointerCapture(e.pointerId); } catch (x) { }
    };
    st.h_move = e => {
      const m = atX(e);
      if (st.down) {
        if (!st.boxZoom && Math.abs(e.clientX - st.downX) >= 8) st.boxZoom = true;
        if (st.boxZoom) { st.boxB = m; st.dirty = true; schedule(); return; }
      }
      setCursorM(m);
    };
    st.h_up = e => {
      if (!st.down) return;
      st.down = false;
      if (st.boxZoom) {
        const a = Math.min(st.boxA, st.boxB), b = Math.max(st.boxA, st.boxB);
        st.boxZoom = false; st.boxA = NaN; st.boxB = NaN;
        if (b - a >= 20) { setRangeM(a, b); setCursorM((a + b) / 2); }
        else { st.dirty = true; schedule(); }
      } else {
        setCursorM(atX(e));
      }
    };
    st.h_dbl = () => { Chart.zoomLap(); };
    st.h_wheel = e => {
      e.preventDefault();
      const f = e.deltaY > 0 ? 1.25 : 0.8, m = clamp(st.cursor, st.a, st.b);
      setRangeM(m - (m - st.a) * f, m + (st.b - m) * f);
    };
    cv.addEventListener('pointerdown', st.h_down); cv.addEventListener('pointermove', st.h_move);
    cv.addEventListener('pointerup', st.h_up); cv.addEventListener('pointercancel', st.h_up);
    cv.addEventListener('dblclick', st.h_dbl);
    cv.addEventListener('wheel', st.h_wheel, { passive: false });
    document.addEventListener('visibilitychange', onVisible);
    st.size = { w: cv.clientWidth, h: cv.clientHeight };
    st.ro_obs = new ResizeObserver(es => { const r = es[es.length - 1].contentRect; if (st && (r.width !== st.size.w || r.height !== st.size.h)) { st.size = { w: r.width, h: r.height }; st.layerDirty = true; schedule(); } });
    st.ro_obs.observe(cv);
    layout();
    flush();
    return Chart;
  },
  setCursor(m) { setCursorM(m, false); },
  setRange(a, b) { setRangeM(a, b); },
  zoomCorner(n) {
    if (!st) return;
    const c = st.corners.find(t => t.n === n); if (!c) return;
    const d0 = c.p0 * st.len, d1 = (c.p1 > c.p0 ? c.p1 : 1) * st.len;
    setRangeM(d0 - 60, d1 + 60); setCursorM(c.pa * st.len, false);
  },
  zoomLap() { if (st) setRangeM(0, st.len); },
  onCursor(fn) { if (st && typeof fn === 'function') st.listeners.push(fn); },
  // new data, the same layout (another lap pair): row keys keep their places
  update(rows) {
    if (!st) return;
    const fresh = prep(rows || []);
    st.rows = st.rows.map(r => { const f = fresh.find(x => x.key === r.key); return f ? Object.assign({}, r, { series: f.series, bands: f.bands }) : r; });
    st.rows.forEach((r, k) => { const vals = st.ro && st.ro.rows[k] && st.ro.rows[k].vals; if (vals && vals.length !== r.series.length) st.roBuilt = false; });
    st.yr = st.rows.map(yRange);
    layout();          // a row whose series count changed (no reference -> a reference) needs new heights and readout cells
    st.layerDirty = true; schedule();
  },
  unmount() {
    if (!st) return;
    if (st.raf) cancelAnimationFrame(st.raf);
    document.removeEventListener('visibilitychange', onVisible);
    if (st.ro_obs) st.ro_obs.disconnect();
    st.cv.remove();
    if (st.readout) { st.readout.textContent = ''; st.readout.classList.remove('chro'); }
    st = null;
  },
  // draw now if anything changed (tests, and a page that must show the new state before a screenshot)
  flush() { flush(); },
  // where things are, for a page that lines things up with the stack (and for tests)
  xOf(m) { return st ? xOf(m) : NaN; },
  rowsBox() { return st ? st.box.map(b => ({ key: b.key, y0: b.y0, y1: b.y1 })) : []; },
  get range() { return st ? [st.a, st.b] : null; },
  get cursor() { return st ? st.cursor : NaN; },
  get axis() { return st && st.axisLabels ? st.axisLabels.slice() : null; },      // (tests) the distance labels drawn last frame
  get stats() { return st ? { frames: st.frames, layers: st.layers, frameMs: st.frameMs, layerMs: st.layerMs } : null; },

  // The PWB1 reply of /analysis/channels (and /api/review/traces): "PWB1", int32 header length (padding included), the JSON header,
  // then Float32 little-endian arrays of n samples in the header's "arrays" order (lap.t, lap.<ch>..., ref.t, ref.<ch>...).
  fromPwb(buf, o) {
    o = o || {};
    const dv = new DataView(buf);
    if (String.fromCharCode(dv.getUint8(0), dv.getUint8(1), dv.getUint8(2), dv.getUint8(3)) !== 'PWB1') throw new Error('not a PWB1 reply');
    const hl = dv.getInt32(4, true), head = JSON.parse(new TextDecoder().decode(new Uint8Array(buf, 8, hl)));
    const arr = {}; let pos = 8 + hl;
    for (const k of head.arrays) { arr[k] = new Float32Array(buf, pos, head.n); pos += head.n * 4; }
    const mph = (o.units || 'mph') !== 'km/h', n = head.n;
    const map = (src, f) => { if (!src) return null; const d = new Float32Array(n); for (let i = 0; i < n; i++) d[i] = src[i] * f; return d; };
    const ok = k => head.channels.some(c => c.key === k && c.ok !== false);
    const has = head.ref != null, A = k => arr['lap.' + k], R = k => (has ? arr['ref.' + k] : null);
    // the header names the lap number "lap" (workbench.cs AppendLapInfo); "n" kept for older replies
    const lapNo = info => (info ? (info.lap != null ? info.lap : info.n) : null);
    const lapLabel = (info, word) => word + (lapNo(info) != null ? ' ' + lapNo(info) : '');
    const two = (k, f, extra) => {
      const s = [{ label: lapLabel(head.lap, 'Lap'), color: 'ink', data: map(A(k), f) }];
      if (has) s.push({ label: lapLabel(head.ref, 'Lap'), color: 'cyan', alpha: 0.85, dash: true, data: map(R(k), f) });
      return s.map(x => Object.assign(x, extra || {}));
    };
    const rows = [];
    if (has && arr['lap.t'] && arr['ref.t']) {
      const d = new Float32Array(n), a = arr['lap.t'], r = arr['ref.t'];
      for (let i = 0; i < n; i++) d[i] = a[i] - r[i];
      rows.push({ key: 'delta', label: 'DELTA', unit: 's', kind: 'line', series: [{ label: 'this lap', color: 'gold', data: d }] });
    }
    if (ok('Speed')) rows.push({ key: 'speed', label: 'SPEED', unit: mph ? 'mph' : 'km/h', kind: 'line', series: two('Speed', mph ? 2.236936 : 3.6) });
    if (ok('Brake')) {
      const s = [{ label: lapLabel(head.lap, 'Lap'), color: 'loss', data: map(A('Brake'), 100) }];
      if (has) s.push({ label: lapLabel(head.ref, 'Lap'), color: 'cyan', alpha: 0.8, dash: true, data: map(R('Brake'), 100) });
      const bands = ok('BrakeABSactive') && A('BrakeABSactive') ? [{ mask: A('BrakeABSactive'), color: 'loss', alpha: 0.25 }] : [];
      rows.push({ key: 'brake', label: 'BRAKE', unit: '%', kind: 'line', min: 0, max: 100, series: s, bands });
    }
    if (ok('Throttle')) {
      const s = [{ label: lapLabel(head.lap, 'Lap'), color: 'gain', data: map(A('Throttle'), 100) }];
      if (has) s.push({ label: lapLabel(head.ref, 'Lap'), color: 'cyan', alpha: 0.8, dash: true, data: map(R('Throttle'), 100) });
      const bands = [];
      if (A('Throttle') && A('Brake')) {
        const mask = new Uint8Array(n), ta = A('Throttle'), ba = A('Brake');
        for (let i = 0; i < n; i++) if (ba[i] < 0.02 && ta[i] < 0.05) mask[i] = 1;
        bands.push({ mask, color: 'amber', alpha: 0.24 });
      }
      rows.push({ key: 'throttle', label: 'THROTTLE', unit: '%', kind: 'line', min: 0, max: 100, series: s, bands });
    }
    if (ok('SteeringWheelAngle')) rows.push({ key: 'steer', label: 'STEERING', unit: 'deg', kind: 'line', series: two('SteeringWheelAngle', 57.29578) });
    if (ok('Gear')) rows.push({ key: 'gear', label: 'GEAR', unit: '', kind: 'step', series: two('Gear', 1) });
    if (ok('RPM')) rows.push({ key: 'rpm', label: 'RPM', unit: 'rpm', kind: 'line', series: two('RPM', 1) });
    rows.x = { len: head.lengthM, unit: 'm' };
    rows.corners = (head.corners || []).map(c => ({ n: c.n, label: c.official ? 'T' + String(c.official).toUpperCase() : c.label || 'T' + c.n, p0: c.p0, pa: c.pa, p1: c.p1 }));
    rows.head = head;
    return rows;
  },
};
export default Chart;
