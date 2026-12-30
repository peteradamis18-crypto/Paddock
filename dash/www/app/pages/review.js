/* REVIEW (W4-3, docs/rework/PLAN.md 4.4 "Screen 1: the card"): what to change next time, on one screen, after every drive.
   A page module for the shell (W3-1):  mount(el, ctx)  ctx = { data, Fmt, go, close, banner, kidsOn(), driving(), opts };  unmount();  onState
   Copied from Coach Dave Delta's screen shape (the map is the hero, a few insights you can press), LapBrain's four-line card (where,
   what happened, the seconds, one thing to try; evidence 12) and the engineering debrief's one next-session plan.
   Screens (ctx.opts.screen): 'card' (this file, the default), 'laps' (W4-4, review-laps.js) and 'more' (W4-5, review-more.js), handed over
   by name. Progress (W4-6, review-progress.js) is a band under the plan.
   Which drive: ctx.opts.id (a telemetry file id), else ctx.opts.at (a string = an id; a number = RACES' race start in ms, sent along as
   &at= for /api/review to pick), else "last" (HOME's after-drive card and the deck's REVIEW key).
   Requests: one data.json('/api/review?id=…') at mount, the map's one outline fetch, the clip only when WATCH is pressed. Nothing on a
   timer: a review still being built ("working") is asked for again when irdash says the review list changed (data.onList('review')),
   and an answer that failed is asked for again when Paddock is back (data.on('online')).
   W2 (1000x polish, critique-pages section 3): ONE subject for the bottom bar and both its buttons (a race: its clean-air card, else the
   first card, else the costliest corner); no WATCH without a clip; the result row leads; seconds in thousandths; labels and numbers
   only, laid out from the engine's structured fields (value, unit, board, hit / of, onLap, noteCode: review.cs) and never parsed from
   its sentences (audit item 16).
   D4 (findings-next I8): the deck's REVIEW screen drives this page through the "workbench" state part (rv-subject / rv-show / rv-watch,
   R.deck): the page follows the deck's subject (subjectFor), so the bar, SHOW and WATCH stay one subject on both. */
const DOT = ' · ';
const SUB = { laps: './review-laps.js', more: './review-more.js' };
const CLIP_SECONDS = 10;                    // WATCH plays this much of the corner, then holds the picture
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const num = x => typeof x === 'number' && isFinite(x);
const MINUS = '−';
const memo = {};                            // the last ready answer per drive: shown greyed while Paddock is offline

// ---------------------------------------------------------------- pure helpers (the test imports them)
// One corner-name form on the map, the list and the bar: "T5" -> "Turn 5", "T9a" -> "Turn 9a"; a name from the corner list follows
// ("Turn 5 · Tower Hairpin"); a free label stays as it is. A corner whose label IS its name ("Left Hook") shows the name once
// (live 2026-12-03 21:00: "Left Hook · Left Hook").
export function cornerName(c) {
  if (!c) return '';
  const label = String(c.label || '').trim(), name = String(c.name || '').trim();
  const m = /^T(\d+)([a-z]?)$/i.exec(label);
  const base = m ? 'Turn ' + m[1] + m[2].toLowerCase() : label || (c.n ? 'Turn ' + c.n : name);
  // P4 (findings-pass-4 item 4): caps everywhere on REVIEW (the bar's caps said UPHILL beside the card's Uphill): TURN 5 · UPHILL
  return (base + (name && name.toLowerCase() !== base.toLowerCase() ? DOT + name : '')).toUpperCase();
}
// seconds lost, in thousandths with the loss's sign: 0.31 -> "+0.310". P3 (findings-pass-3 item 8): the same +0.374 in --loss on
// the card, the race corners, the bar and WATCH's caption (the deck's rvSecs follows in D5)
export function secs(x) { return num(x) ? '+' + window.Fmt.gap(Math.abs(x)).replace(/^[+−-]/, '') : ''; }      // Fmt's thousandths (S1)
// a race pace in thousandths (1000x F1: one decimal is not how racing is): 94.1 -> "1:34.100"; none -> ''
export function lap1(s) { return num(s) && s > 0 ? window.Fmt.lap(s) : ''; }
// local day, as the shell's header writes it: "Thu 13 Nov" (long) or "6 Nov" (short)
export function day(ms, long) {
  if (!num(ms)) return '';
  return window.Fmt.date(ms, long);
}
// the top line's result, one line everywhere (Fmt.result, decision 12; RACES draws the same parts): P4 /19 ▲3 3x iR EST +41 as
// [{k:'pos',t:'P4'},{k:'of',t:'/19'},{k:'up',t:'▲3'},{k:'inc',t:'3x'},{k:'ir',cls:'up',t:'iR EST +41'}]. review.cs: irating is the change.
export function resultParts(r, F) {
  if (!r || !(r.finish > 0)) return [];
  F = F || window.Fmt;
  return F.result({ finish: r.finish, field: r.field, start: r.start, inc: r.inc, ir: r.irating, incLimit: r.incLimit, official: r.official, sof: r.sof });      // W46-B/C: 4x / 17, SOF 1450
}
// W18-C: what his incident laps cost, as the head's tail: 8x · +4.2 S. One decimal because it is an axis-style figure (the S as the gap
// axis writes it, +4.2 S), not a timing; '' when review.cs v7 sent none (a v6 answer, null) or it is under 0.1 s.
export function incidentCostText(r) {
  const c = r && r.incidentCost;
  return num(c) && c >= 0.1 ? '+' + c.toFixed(1) + ' S' : '';
}
// the result slot when the drive has no result (P2, findings-live-2 item 9): an abandoned restart is DNF and the lap it stopped on,
// anything else its laps ("1 LAP", "14 LAPS"); [] when the drive has a result or nothing to say
export function noResultParts(s, F) {
  F = F || window.Fmt;
  if (!s || (s.result && s.result.finish > 0)) return [];
  const laps = num(s.laps) ? s.laps : 0, best = s.best && typeof s.best === 'object' ? s.best.time : s.best;
  if (F.abandoned && F.abandoned({ isRace: /race/i.test(s.type || '') && !/\bai\b/i.test(s.type || ''), best: best, laps: laps }))
    return [{ k: 'dnf', t: 'DNF' }, { k: 'lapn', t: 'LAP ' + Math.max(1, laps) }];
  return laps > 0 ? [{ k: 'laps', t: laps + (laps === 1 ? ' LAP' : ' LAPS') }] : [];
}
// a track temperature with its unit: irdash wrote "track 75°" before P2; the fuel says which units ("gal" = imperial) -> 75°F
export function withUnit(cond) {
  const c = String(cond || ''), u = /\bgal\b/i.test(c) ? 'F' : /\bL fuel\b/i.test(c) ? 'C' : '';
  return u ? c.replace(/(\d)°(?![CF])/g, '$1°' + u) : c;
}
// which lap the card is measured against, as a label and numbers: "VS LAP 7 · 1:34.424"; his best here (P2 item 9) the time and its
// day first: "VS 1:37.385 · 2 DEC · TRACK 75°F · 5.8 GAL FUEL"
export function refLine(ref, F) {
  if (!ref) return '';
  if (ref.kind === 'ever') return ['VS ' + (num(ref.time) && ref.time > 0 ? F.time(ref.time) : 'BEST HERE'), num(ref.date) ? day(ref.date).toUpperCase() : '',
    withUnit(ref.conditions).toUpperCase().split(/,\s*/).join(DOT)].filter(Boolean).join(DOT);
  return 'VS LAP ' + ref.lap + (num(ref.time) ? DOT + F.lap(ref.time) : '');
}
// review.cs phases are brake/entry/apex/throttle/exit (older answers: min/pickup)
const PHASE = { brake: 'brake', entry: 'entry', apex: 'min', min: 'min', throttle: 'throttle', pickup: 'throttle', exit: 'exit' };
const UNIT = { m: 'M', mph: 'MPH', 'km/h': 'KM/H' };
// what happened: 60 Hz causal physics root cause FIRST, then structured brake/throttle delta (never generic speed platitudes)
export function whatShort(c) {
  if (c && c.deep && c.deep.label) return c.deep.label;
  const p = PHASE[c && c.phase] || '', v = c && num(c.value) ? Math.round(c.value) : null, u = c ? UNIT[c.unit] || '' : '';
  if (!p || v == null || !u) return 'COMPARE PEDAL TRACES';
  return { brake: 'BRAKE ' + v + ' M EARLY', entry: 'ENTRY ' + MINUS + v + ' ' + u, min: 'APEX ' + MINUS + v + ' ' + u,
    throttle: 'THROTTLE ' + v + ' M LATE', exit: 'EXIT ' + MINUS + v + ' ' + u }[p];
}
// the one tip: concrete physics action only (zero platitudes, zero fake brake boards)
export function tipShort(c) {
  if (!c || !c.advice) return '';
  if (c.deep && c.deep.try) return c.deep.try;
  const p = PHASE[c.phase] || '', v = c && num(c.value) ? Math.round(c.value) : null;
  if (p === 'brake') return v ? ('DELAY BRAKE ' + v + ' M') : 'DELAY BRAKE POINT';
  if (p === 'throttle') return v ? ('PICKUP ' + v + ' M EARLIER') : 'COMMIT THROTTLE EARLIER';
  return 'COMPARE PEDAL TRACES';
}
// Physics Evidence Strip per corner (from review.cs v10 c.evidence)
export function evidenceItems(c, unit) {
  const ev = c && c.evidence; if (!ev) return [];
  const u = unit === 'metric' ? 'KM/H' : 'MPH';
  const out = [];
  if (num(ev.peakBrk) && num(ev.refPeakBrk) && (ev.peakBrk > 5 || ev.refPeakBrk > 5))
    out.push({ k: 'PEAK BRK', v: Math.round(ev.peakBrk) + '/' + Math.round(ev.refPeakBrk) + '%', cls: ev.refPeakBrk - ev.peakBrk >= 12 ? 'loss' : '' });
  if (num(ev.trailMs) && (ev.trailMs > 20 || (num(ev.refTrailMs) && ev.refTrailMs > 20)))
    out.push({ k: 'TRAIL', v: Math.round(ev.trailMs) + (num(ev.refTrailMs) ? '/' + Math.round(ev.refTrailMs) : '') + ' MS', cls: num(ev.refTrailMs) && ev.refTrailMs - ev.trailMs >= 150 ? 'loss' : '' });
  if (num(ev.coastMs) && ev.coastMs >= 60)
    out.push({ k: 'COAST', v: Math.round(ev.coastMs) + ' MS', cls: ev.coastMs >= 180 ? 'amber' : '' });
  if (num(ev.apexOffM) && Math.abs(ev.apexOffM) >= 0.3)
    out.push({ k: 'APEX', v: Math.abs(ev.apexOffM).toFixed(1) + ' M ' + (ev.apexOffM > 0 ? 'L' : 'R'), cls: Math.abs(ev.apexOffM) >= 1.5 ? 'loss' : '' });
  if (num(ev.thrOnDeltaM) && Math.abs(ev.thrOnDeltaM) >= 3)
    out.push({ k: 'THR-ON', v: (ev.thrOnDeltaM > 0 ? '+' : MINUS) + Math.round(Math.abs(ev.thrOnDeltaM)) + ' M', cls: ev.thrOnDeltaM >= 8 ? 'loss' : ev.thrOnDeltaM <= -5 ? 'gain' : '' });
  if (num(ev.exitDeltaMph) && Math.abs(ev.exitDeltaMph) >= 0.5)
    out.push({ k: 'EXIT', v: (ev.exitDeltaMph > 0 ? '+' : MINUS) + Math.abs(ev.exitDeltaMph).toFixed(1) + ' ' + u, cls: ev.exitDeltaMph <= -1.5 ? 'loss' : ev.exitDeltaMph >= 1.0 ? 'gain' : '' });
  return out.slice(0, 6);
}
// how many laps the card speaks for: "6 OF 8 LAPS", or the one lap it is from: "LAP 12"
export function sampleShort(c) {
  if (!c) return '';
  if (c.hit > 0 && c.of > 0) return c.hit + ' OF ' + c.of + ' LAPS';
  return c.onLap > 0 ? 'LAP ' + c.onLap : '';
}
// W11-C (findings-pass-9 finding 3): a race's TIME LOST row counts clean laps, so it says so: "10 OF 10 CLEAN" (LAPS alone read
// as a contradiction under a LAP 16 axis)
// W27-A (findings-pass-23 item 6, the lead's ruling): per corner, how many of ALL his laps were clean there (review.cs v8 cleanHere OF
// cleanOf, the 11 laps RACES counts): 9 OF 11 CLEAN HERE; not the coach's within-2 % sample (3 OF 4). An older answer: hit OF of
export function rowSample(c) {
  if (!c) return '';
  if (num(c.cleanHere) && c.cleanOf > 0 && c.cleanHere <= c.cleanOf) return c.cleanHere + ' OF ' + c.cleanOf + ' CLEAN HERE';
  if (c.hit > 0 && c.of > 0) return c.hit + ' OF ' + c.of + ' CLEAN';
  return c.onLap > 0 ? 'LAP ' + c.onLap : '';
}
// the bottom bar, about the ONE subject its buttons act on: ['NEXT TIME', 'Turn 12b', 'MORE MIN SPEED', '0.060']
export function planParts(s) {
  if (!s) return [];
  return ['NEXT TIME', cornerName(s.corner || s), tipShort(s), secs(s.lost)].filter(Boolean);
}
// W9-B (findings-pass-7 idea 1): the gap to the leader lap by lap, from the race story's positionByLap (debrief.cs: {lap, gapToLeader,
// pitStop}) or its flat form (gaps[] per lap from lap 1, pits[] as lap numbers). { gaps: [{lap, g}], pits: [lap] }; both empty when
// fewer than 3 laps have a gap (nothing is drawn then)
export function gapSeries(r) {
  const gaps = [], pits = [];
  if (!r) return { gaps, pits };
  if (Array.isArray(r.positionByLap)) r.positionByLap.forEach((x, i) => {
    if (!x) return;
    const lap = x.lap > 0 ? x.lap : i + 1;
    if (num(x.gapToLeader) && x.gapToLeader >= 0) gaps.push({ lap, g: x.gapToLeader });
    if (x.pitStop) pits.push(lap);
  });
  else {
    (r.gaps || []).forEach((g, i) => { if (num(g) && g >= 0) gaps.push({ lap: i + 1, g }); });
    (r.pits || []).forEach(l => { if (num(l) && l > 0) pits.push(l); });
  }
  return gaps.length >= 3 ? { gaps, pits } : { gaps: [], pits: [] };
}
// the gap axis: 0 at the top (the leader, as P1 is), the largest gap rounded up to a tenth at the bottom. W11-C (finding 4): two
// gridline ticks, the middle and the foot, each with its sign and unit: ['+4.2 S', '+8.4 S'] (a scale; the end label is the time)
export function gapAxis(gaps) {
  const hi = Math.max.apply(null, gaps.map(x => x.g)), top = Math.max(0.2, Math.ceil(hi * 10 - 1e-9) / 10);
  // W15-D (finding 11a): when the largest gap is under 0.5 s the scale is noise beside a flat line: no ticks
  return { top, labels: hi < 0.5 ? [] : ['+' + (top / 2).toFixed(1) + ' S', '+' + top.toFixed(1) + ' S'] };
}
// W11-C: the gap to the car directly ahead at his crossing, lap by lap (review.cs v5 race.ahead; null = he led or not known):
// [{lap, g}], empty under 3 laps or when the answer has none (no field log: the line is not drawn)
export function aheadSeries(r) {
  const out = [];
  ((r && r.ahead) || []).forEach((g, i) => { if (num(g) && g >= 0) out.push({ lap: i + 1, g }); });
  return out.length >= 3 ? out : [];
}
// W12-B (findings-pass-10 finding 2): the strip's label names it at its end: AHEAD and the last lap's gap; a last lap he led has no
// car ahead, so the none dash (AHEAD –); no series, no label
// W14-C (findings-pass-12 finding 6): when he is P1 at the end the words are LEADER (never +0.000, never the none dash); the strip reads
// LED FROM L10 or LEADER when he led every lap; the gap chart's end label reads LEADER.
// W27-A (the lead's ruling): the lap is the one he FIRST crossed the line in P1, as RACES' LEAD · L10: review.cs v8 sends it from the
// field log (race.ledFrom = Debrief.FirstLeadLap); only without it (no field log) the positions say it: the first crossing in P1.
// (W14-C took the first lap of his final leading run, and posChart handed it the laps without the grid slot it skips, so tonight's
// Road America read L9: positions[i] is his place at the end of lap i + 1, P1 first at index 9 = lap 10.)
// pos = the place by lap (the grid slot first when grid is set); at = race.ledFrom: { from, every } or null when he did not finish P1
export function ledFrom(pos, grid, at) {
  const p = (pos || []).slice(grid ? 1 : 0);
  if (p.length < 2 || p[p.length - 1] !== 1) return null;
  const first = p.indexOf(1), every = p.every(x => x === 1);
  return { from: num(at) && at > 0 ? at : first + 1, every: every && !(num(at) && at > 1) };
}
export const ledLabel = led => !led ? '' : led.every ? 'LEADER' : 'LED FROM L' + led.from;
export const aheadLabel = (s, laps, led) => { if (led) return ledLabel(led); if (!s || !s.length) return ''; const e = laps == null || s[s.length - 1].lap === laps ? endLabel(s) : ''; return 'AHEAD ' + (e || window.Fmt.none); };
// W12-B: the AHEAD strip's own scale: 0 at the bottom, the largest gap rounded up to a whole second at the top (1 s at least)
export const aheadTop = s => Math.max(1, Math.ceil(Math.max.apply(null, (s || []).map(v => v.g).concat([0])) - 1e-9));
// W11-C (finding 7): the laps with an incident (review.cs v5 race.incidents [{lap, corner}]), each once: one tick per lap
export function incidentLaps(r) {
  const s = new Set(); ((r && r.incidents) || []).forEach(x => { if (x && num(x.lap) && x.lap >= 1) s.add(x.lap); });
  return [...s].sort((a, b) => a - b);
}
// W27-A (findings-pass-23 item 9): a lap's incident with its turn (review.cs v8 names it from the review's own corners when the field log
// has none): 'INCIDENT · L7 · T3', two turns 'INCIDENT · L7 · T3 · T4'; '' when no incident of that lap has a turn
export function incidentText(r, lap) {
  const ts = [];
  ((r && r.incidents) || []).forEach(x => { const t = x && x.lap === lap ? String(x.corner || '').trim().toUpperCase() : ''; if (t && ts.indexOf(t) < 0) ts.push(t); });
  return ts.length ? ['INCIDENT', 'L' + lap].concat(ts).join(DOT) : '';
}
// W11-C: his best lap of the race and the optimal lap as stat pairs [['BEST','58.571'],['OPTIMAL','57.694']]; the optimal only when it
// is made of this race's own sectors (an "ever" reference mixes in another day) and is not slower than the best.
// W12-B (finding 8): with race.bestRank (review.cs v6) the BEST pair carries its place in his class [..., ['10 OF 20 · +0.486'] (W27-A)] and the class's
// fastest best lap follows OPTIMAL [..., ['FASTEST', '58.085']], or stands in its place when there is no optimal. Neither: null
export function bestPairs(best, opt, date, F, br) {
  const bt = best && typeof best === 'object' ? best.time : best;
  if (!num(bt)) return null;
  const optOk = !!opt && num(opt.time) && opt.time <= bt + 0.0005 && !(opt.from || []).some(f => f && num(f.date) && num(date) && f.date !== date);
  const rk = br && num(br.rank) && br.rank > 0 && num(br.of) && br.of >= br.rank ? br : null;
  if (!optOk && !rk) return null;
  // W14-C (finding 7): his gap to the fastest (his best minus it, thousandths, a plus sign); nothing when he is the fastest.
  // W27-A (findings-pass-23 items 1, 2): the gap is measured from BEST, so it sits on BEST's tail after the rank (20 OF 20 · +1.748;
  // no P: P is a race position everywhere else) and FASTEST stands alone
  const fg = rk && num(rk.fastest) && bt - rk.fastest > 0.0005 ? DOT + F.gap(bt - rk.fastest) : '';
  // W15-D (finding 11b): he holds the fastest lap (gap under 0.0005): BEST already says so by its rank, the pair is omitted
  const fast = rk && num(rk.fastest) && bt - rk.fastest >= 0.0005 ? ['FASTEST', F.lap(rk.fastest)] : null;
  const out = [rk ? ['BEST', F.lap(bt), [rk.rank + ' OF ' + rk.of + fg]] : ['BEST', F.lap(bt)]];
  if (optOk) out.push(fast ? ['OPTIMAL', F.lap(opt.time), fast] : ['OPTIMAL', F.lap(opt.time)]);
  else if (fast) out.push(fast);
  return out;
}
// W10-C (findings-pass-8 finding 5): the chart's two numbers. Lap 1 when the start moved him 2 places or more: 'P20 › P12' (else '');
// the end of the gap line in thousandths: '+12.653' (the axis keeps one decimal: it is a scale, this is the number)
export function lapOneLabel(grid, laps) {
  const p1 = laps && laps[0];
  return grid > 0 && p1 > 0 && Math.abs(grid - p1) >= 2 && laps.length >= 3 ? 'P' + grid + ' › P' + p1 : '';
}
export function endLabel(gaps) {
  const g = gaps && gaps.length ? gaps[gaps.length - 1].g : null;
  return num(g) ? window.Fmt.gap(g).replace(/^0\.000$/, '+0.000') : '';
}
// a free spot for a chart label: the box (w x h) that touches no point of the lines, its top nearest `want` and its left nearest
// the first of `ls` (the lefts to try, best first: a line that dives through the last lap pushes the end label a little left).
// pts are [x, y, pad] (pad: how near counts as touching); tops are tried every 2 px inside `box`; if every spot touches, the fewest hits.
export function labelSpot(ls, w, h, want, pts, box) {
  let best = null, bh = Infinity, bd = Infinity;
  for (const l of [].concat(ls)) {
    if (l < box.l || l + w > box.r) continue;
    for (let t = box.t; t + h <= box.b; t += 2) {
      const hits = pts.filter(p => p[0] > l - p[2] && p[0] < l + w + p[2] && p[1] > t - p[2] && p[1] < t + h + p[2]).length;
      const d = Math.abs(t - want) + Math.abs(l - [].concat(ls)[0]);
      if (hits < bh || hits === bh && d < bd) { best = { l, t, w, h }; bh = hits; bd = d; }
    }
  }
  return best && Object.assign(best, { hits: bh });
}
const steps = (from, by, n) => Array.from({ length: n }, (_, i) => from + i * by);
// a polyline as points every 3 px (for labelSpot), each with its pad
function along(pts, pad) {
  const out = [];
  pts.forEach((b, i) => {
    if (i) { const a = pts[i - 1], n = Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / 3); for (let k = 1; k < n; k++) out.push([a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n, pad]); }
    out.push([b[0], b[1], pad]);
  });
  return out;
}
// the race's TIME LOST rows: under 0.020 s is noise (live: ESSES +0.011, not on the map) and is not drawn; review.cs v4 drops them too
export const ROW_MIN = 0.020;
// W11-C: the gap chart's right-hand column, wide enough for +12.7 S at 24 px (the chart without a gap keeps 72)
export const AXIS_W = 112;
// W12-B: the AHEAD strip's height, and its label's width at 24 px (caps with tracking, digits tabular: about 15 px a character)
export const STRIP_H = 24;
export const stripLabelW = t => Math.ceil(String(t || '').length * 15);
export const raceRows = race => ((race && race.corners) || []).filter(c => !(num(c.lost) && c.lost < ROW_MIN));
// the race's pace against the field as stat pairs: [['MEDIAN','1:38.112'],['FIELD','1:37.703']] and the difference (+0.409).
// W27-A (findings-pass-23 item 3): review.cs v8 sends the median of his counted laps (RACES' MEDIAN), so the label says MEDIAN
export function pacePairs(p, F) {
  if (!p || !num(p.mine)) return null;
  return { pairs: [['MEDIAN', F.lap(p.mine)]].concat(num(p.field) ? [['FIELD', F.lap(p.field)]] : []), d: num(p.field) ? p.mine - p.field : null };
}
// the engine's note as its label (review.cs noteCode): one short label, never the sentence
export function noteLabel(code, clean) {
  return { 'no-loss': 'NO TIME LOST', 'no-map': 'NO CORNER MAP', first: 'FIRST DRIVE HERE', 'few-clean': (clean > 0 ? clean : 'FEW') + ' CLEAN LAPS',
    'no-clean': 'NO CLEAN LAP', 'no-lap': 'NO FULL LAP' }[code] || '';
}
// the subject of the bottom bar, SHOW and WATCH (3.1: one object for all three): a race's clean-air card, else the first card,
// else the race's costliest corner
// P4 (findings-pass-4 item 4): one corner, one number. The race's TIME LOST rows are the three it shows; when the clean-air card's corner
// is one of them the card is not drawn (cleanAirShown) and the bar takes TIME LOST's number for it (asRaced), not the one lap's.
export const raceTop = race => raceRows(race).slice(0, 3);
// a race's map marks are numbered as its TIME LOST rows (review.cs: one coach row list, rank n = row n): a dropped row's mark goes too
export function raceMarks(marks, race) {
  const rows = (race && race.corners) || [], gone = new Set(rows.map((c, i) => num(c.lost) && c.lost < ROW_MIN ? String(i + 1) : '').filter(Boolean));
  return (marks || []).filter(m => !gone.has(String(m.n)));
}
export function cleanAirShown(race) {
  const ca = race && race.cleanAir; if (!ca || !ca.corner) return false;
  return !raceTop(race).some(c => String(c.n) === String(ca.corner.n));
}
function asRaced(race) {
  const ca = race.cleanAir, rc = raceTop(race).find(c => String(c.n) === String(ca.corner.n));
  return rc ? Object.assign({}, ca, { lost: rc.lost, clip: ca.clip || rc.clip || null }) : ca;
}
export function subject(j) {
  const race = j && j.race, cards = ((j && j.cards) || []).slice().sort((a, b) => (a.rank || 0) - (b.rank || 0));
  if (race && race.cleanAir) return asRaced(race);
  if (cards[0]) return cards[0];
  if (race && race.corners && race.corners[0]) { const c = race.corners[0]; return { corner: { n: c.n, label: c.label, name: c.name || '' }, lost: c.lost, clip: c.clip || null }; }
  return null;
}
// D4: the deck's REVIEW screen picks the subject by corner number: that corner's clean-air card, card or race corner; none = subject(j)
export function subjectFor(j, n) {
  if (n == null || n === '') return subject(j);
  const race = j && j.race, same = c => c && String(c.n) === String(n);
  if (race && race.cleanAir && same(race.cleanAir.corner)) return asRaced(race);
  const card = ((j && j.cards) || []).find(c => same(c.corner)); if (card) return card;
  const rc = ((race && race.corners) || []).find(same);
  if (rc) return { corner: { n: rc.n, label: rc.label, name: rc.name || '' }, lost: rc.lost, clip: rc.clip || null };
  return subject(j);
}
// the drive this page asks for (see the header)
export function reviewUrl(o) {
  o = o || {};
  if (o.id) return '/api/review?id=' + encodeURIComponent(o.id);
  if (typeof o.at === 'string' && o.at && !/^\d+$/.test(o.at)) return '/api/review?id=' + encodeURIComponent(o.at);
  if (o.at && +o.at > 0) return '/api/review?id=last&at=' + Math.round(+o.at);
  return '/api/review?id=last';
}
// the card's never-say list, as Review.Lint on the server (PLAN 4.4 "Card wording"): the first rule broken, or null
export function lint(text) {
  const t = String(text || '').trim();
  if (!t) return null;
  if (/%/.test(t)) return 'a percentage';
  if (/\b(mistakes?|errors?|bad|wasted?)\b/i.test(t)) return 'scolding';
  if (/\byou should\b/i.test(t)) return '"you should"';
  if (t.split(/\s+/).length > 14) return 'over 14 words';
  return null;
}
// W12-B: a stat pair of the race card's grid: label, number, then its tail cell (ready html, or ['10 OF 20 · +0.486'] / ['FASTEST', '58.085']
// after a dot); the tail cell is always there (empty when nothing follows) so the columns stay columns
const tail = r => !r ? '' : typeof r === 'string' ? r : '<span class="r-s">·</span> ' + (r.length > 1 ? '<span class="r-k">' + esc(r[0]) + '</span> <span class="r-v">' + esc(r[1]) + '</span>' : '<span class="r-v">' + esc(r[0]) + '</span>');
const pair = (k, v, r) => '<span class="sp"><span class="k">' + esc(k) + '</span> <span class="v">' + esc(v) + '</span> <span class="r">' + tail(r) + '</span></span> ';

// ---------------------------------------------------------------- the page
const R = {
  el: null, ctx: null, offs: [], url: '', j: null, stale: false, gen: 0, screen: 'card',
  map: null, mapMod: null, sub: null, prog: null, vid: null, keyOff: null,
  deckSeq: null, pickN: null, wantWatch: false,     // D4: the deck's REVIEW screen (the last workbench seq seen; its subject; WATCH asked before the card was drawn)
  mapLens: 'delta', refPick: 'session', g61: null, g61Status: '', coach: null, setupDiff: null, setupOpen: false, sessions: [],

  $(c) { return R.el ? R.el.querySelector(c) : null; },

  mount(el, ctx) {
    R.el = el; R.ctx = ctx; R.offs = []; R.j = null; R.stale = false; R.sub = null; R.prog = null; R.map = null; R.mapMod = null;
    R.mapLens = 'delta'; R.refPick = (ctx.opts && ctx.opts.ref) || 'session'; R.g61 = null; R.g61Status = ''; R.setupDiff = null; R.setupOpen = false;
    const o = ctx.opts || {};
    let l = document.querySelector('link[data-sheet="review"], link[data-page="review"]:not([data-sheet])');
    if (!l) {
      l = document.createElement('link'); l.rel = 'stylesheet'; l.href = new URL('./review.css', import.meta.url).href;
      document.head.appendChild(l);
    }
    l.dataset.page = 'review'; l.dataset.sheet = 'review'; l.disabled = false;
    // Esc closes an open clip first; arrows frame-step and Space pauses when WATCH V2 is open
    const key = e => {
      if (!R.vid) return;
      if (e.key === 'Escape') { e.preventDefault(); R.closeWatch(); }
      else if (e.key === 'ArrowLeft') { e.preventDefault(); R.stepFrame(-1); }
      else if (e.key === 'ArrowRight') { e.preventDefault(); R.stepFrame(1); }
      else if (e.key === ' ') { e.preventDefault(); if (R.vid.v.paused) R.vid.v.play().catch(() => { }); else R.vid.v.pause(); }
    };
    document.addEventListener('keydown', key, true); R.keyOff = () => document.removeEventListener('keydown', key, true);
    R.screen = SUB[o.screen] ? o.screen : 'card';
    // D4: the deck's REVIEW screen sends wb-rv-subject / wb-rv-show / wb-rv-watch (the "workbench" state part); the first look only
    // learns the seq, so an old press is never replayed
    R.pickN = o.subject != null ? o.subject : null; R.wantWatch = !!o.watch;
    if (R.deckSeq === null && ctx.data.state && ctx.data.state.workbench) R.deckSeq = ctx.data.state.workbench.seq;
    if (ctx.data.on) R.offs.push(ctx.data.on('state', (st, ch) => { if (ch && ch.workbench && st && st.workbench) R.deck(st.workbench); }));
    if (R.screen !== 'card') { R.mountSub(R.screen, o); return; }
    R.url = reviewUrl(o);
    el.innerHTML = '<div class="rv"></div>';
    const d = ctx.data;
    R.offs.push(d.onList('review', () => { if (!R.j || R.j.state !== 'ready') R.load(); }));
    R.offs.push(d.on('online', on => { if (on && (R.stale || !R.j)) R.load(); else if (!on) { R.stale = true; R.draw(); } }));     // off: what is on screen greys, nothing more is asked
    if (d.online === false) { R.stale = true; R.draw(); }     // nothing to ask: the answer comes when Paddock is back
    else { R.load(); R.loadExtras(); }
  },

  async loadExtras() {
    const gen = R.gen;
    try {
      const lib = await R.ctx.data.json('/api/library', 30000).catch(() => null);
      if (gen !== R.gen || !R.el) return;
      if (lib && Array.isArray(lib.races)) {
        R.sessions = lib.races.filter(x => x && !x.inTrash).slice(0, 25);
        R.populateSessions();
      }
    } catch (e) { }
  },

  async loadSessionCoaching(session) {
    const gen = R.gen;
    const sid = (session && (session.id || session.file)) || '';
    const q = sid ? ('/api/coaching?id=' + encodeURIComponent(sid)) : '/api/coaching';
    try {
      const coach = await R.ctx.data.json(q, 15000).catch(() => null);
      if (gen !== R.gen || !R.el) return;
      R.coach = coach && coach.available ? coach : null;
      R.renderCoachCard();
    } catch (e) {
      if (gen === R.gen && R.el) { R.coach = null; R.renderCoachCard(); }
    }
  },

  async loadSetupDiff(session) {
    const gen = R.gen;
    const sid = (session && (session.id || session.file)) || '';
    const q = sid ? ('/api/setups/diff?id=' + encodeURIComponent(sid)) : '/api/setups/diff?id=last';
    try {
      const diff = await R.ctx.data.json(q, 15000).catch(() => null);
      if (gen !== R.gen || !R.el) return;
      R.setupDiff = diff && diff.available ? diff : null;
      R.setupOpen = false;
      R.renderSetupDiff();
    } catch (e) {
      if (gen === R.gen && R.el) { R.setupDiff = null; R.renderSetupDiff(); }
    }
  },

  setupDiffHtml() {
    const d = R.setupDiff;
    if (!d || !d.available) return '';
    const rawName = d.setupName || d.driverSetupName || d.name || (d.current && (d.current.DriverSetupName || d.current.name)) || 'CUSTOM';
    const name = String(rawName).replace(/\.sto$/i, '').trim().toUpperCase();
    const diffs = Array.isArray(d.diffs) ? d.diffs : [];
    if (!diffs.length) {
      const tailTxt = d.hasRef === false ? '' : (DOT + 'IDENTICAL TO PB');
      return '<div class="rv-sdiff quiet"><span class="sd-quiet">SETUP: ' + esc(name) + tailTxt + '</span></div>';
    }
    const chgWord = diffs.length + (diffs.length === 1 ? ' CHANGE VS PB' : ' CHANGES VS PB');
    const cleanVal = v => { const s = String(v == null ? '' : v).trim(); return (!s || s === '-') ? window.Fmt.none : s.toUpperCase(); };
    const rows = diffs.map(it => {
      const p = String(it.param || it.label || it.name || it.key || '').toUpperCase();
      const u = it.unit ? ' ' + String(it.unit).toUpperCase() : '';
      const tv = cleanVal(it.today != null ? it.today : it.current);
      const pv = cleanVal(it.pb != null ? it.pb : it.ref);
      return '<tr><td class="sd-p">' + esc(p) + '</td><td class="num sd-today">' + esc(tv + (tv !== window.Fmt.none ? u : '')) + '</td><td class="num sd-pb">' + esc(pv + (pv !== window.Fmt.none ? u : '')) + '</td></tr>';
    }).join('');
    return '<div class="rv-sdiff' + (R.setupOpen ? ' open' : '') + '">' +
      '<button type="button" class="sd-toggle" aria-expanded="' + (R.setupOpen ? 'true' : 'false') + '">' +
        '<span class="sd-lbl">SETUP: ' + esc(name) + DOT + esc(chgWord) + '</span>' +
        '<span class="sd-chev">' + (R.setupOpen ? '▲' : '▼') + '</span>' +
      '</button>' +
      (R.setupOpen
        ? '<div class="sd-panel"><table class="tbl sd-tbl"><thead><tr><th>PARAMETER</th><th class="num">TODAY</th><th class="num">PB</th></tr></thead><tbody>' + rows + '</tbody></table></div>'
        : '') +
    '</div>';
  },

  renderSetupDiff() {
    const slot = R.$('.rv-setup-slot'); if (!slot) return;
    slot.innerHTML = R.setupDiffHtml();
    const btn = slot.querySelector('.sd-toggle');
    if (btn) btn.addEventListener('click', () => { R.setupOpen = !R.setupOpen; R.renderSetupDiff(); });
  },

  populateSessions() {
    const sel = R.$('.rv-sess-pick'); if (!sel || !R.sessions.length) return;
    const cur = (R.j && R.j.session) || {}, F = R.ctx.Fmt, o = (R.ctx && R.ctx.opts) || {};
    const curMs = num(cur.date) ? cur.date : (num(+o.at) && +o.at > 0 ? +o.at : 0);
    const curId = String(cur.id || o.id || '').trim().toLowerCase();
    let matchedIdx = -1;
    R.sessions.forEach((x, idx) => {
      if (matchedIdx >= 0) return;
      if (curId && x.id && String(x.id).toLowerCase() === curId) matchedIdx = idx;
      else if (curMs && num(x.startMs) && Math.abs(x.startMs - curMs) < 300000) matchedIdx = idx;
    });
    const opts = R.sessions.map((x, idx) => {
      const trk = String(F.trackShort ? F.trackShort(x.track || '') : (x.track || '')).toUpperCase();
      const car = String(F.carShort ? F.carShort(x.car || '') : (x.car || '')).toUpperCase();
      const dt = num(x.startMs) ? day(x.startMs).toUpperCase() : '';
      const best = num(x.best) && x.best > 0 ? F.lap(x.best) : '';
      const lbl = [trk, car, dt, best].filter(Boolean).join(DOT);
      return '<option value="' + esc(String(Math.round(x.startMs || 0))) + '"' + (idx === matchedIdx ? ' selected' : '') + '>' + esc(lbl) + '</option>';
    });
    sel.innerHTML = opts.join('');
    if (matchedIdx >= 0) sel.selectedIndex = matchedIdx;
    sel.hidden = false;
  },

  coachHtml() {
    const c = R.coach, s = (R.j && R.j.session) || null;
    if (!c || !c.available || !s) return '';
    // Session-lock guard: hide cleanly if telemetry does not belong to the displayed session
    if (c.sessionId && s.id && String(c.sessionId).toLowerCase() !== String(s.id).toLowerCase()) return '';
    if (!c.sessionId && c.track && s.track) {
      const a = String(c.track).toLowerCase().replace(/[^a-z0-9]+/g, '');
      const b = String(s.track).toLowerCase().replace(/[^a-z0-9]+/g, '');
      if (a && b && a.indexOf(b.slice(0, 6)) < 0 && b.indexOf(a.slice(0, 6)) < 0) return '';
    }
    const disc = String(c.discipline || '').toLowerCase();
    const isOval = disc === 'oval' || disc === 'dirt_oval' ||
      (!disc && /oval|speedway|daytona.*oval|charlotte.*oval|talladega|martinsville|bristol|richmond|lanier|usa international|south boston|thompson|oswego|concord|myrtle|five flags|lakeland/i.test(String(s.track || '') + ' ' + String(s.config || '')));
    const items = [];
    if (isOval) {
      const rfPsi = num(c.rfPressGainPsi) ? c.rfPressGainPsi : num(c.rfBuildPsi) ? c.rfBuildPsi : null;
      const fallOff = num(c.falloffPer10LapsSec) ? c.falloffPer10LapsSec : num(c.stintFallOff) ? c.stintFallOff : null;
      const sigma = num(c.paceSigmaSec) ? c.paceSigmaSec : num(c.paceSigma) ? c.paceSigma : null;
      if (num(c.peakG) && c.peakG > 0) items.push({ k: 'PEAK G', v: c.peakG.toFixed(2) + 'G', cls: '' });
      if (rfPsi != null) items.push({ k: 'RF BUILD', v: (rfPsi >= 0 ? '+' : '') + rfPsi.toFixed(1) + ' PSI', cls: rfPsi >= 3.5 ? 'amber' : '' });
      if (fallOff != null) items.push({ k: 'STINT FALL-OFF', v: (fallOff >= 0 ? '+' : '') + fallOff.toFixed(2) + 'S', cls: fallOff >= 0.4 ? 'loss' : '' });
      if (sigma != null) items.push({ k: 'PACE σ', v: sigma.toFixed(2) + 'S', cls: '' });
      if (!items.length) return '';
    } else {
      if (num(c.gripUtilPct) && c.gripUtilPct > 0) items.push({ k: 'GRIP UTIL', v: Math.round(c.gripUtilPct) + '%', cls: c.gripUtilPct >= 88 ? 'gain' : '' });
      if (num(c.peakG) && c.peakG > 0) items.push({ k: 'PEAK G', v: c.peakG.toFixed(2) + 'G', cls: '' });
      if (num(c.trailBrakePct)) items.push({ k: 'TRAIL ARC', v: Math.round(c.trailBrakePct) + '%', cls: '' });
      if (num(c.coastPct)) items.push({ k: 'COAST', v: Number(c.coastPct).toFixed(1) + '%', cls: c.coastPct >= 14 ? 'amber' : '' });
      const hasAbs = c.hasAbsSystem === true || (c.hasAbsSystem !== false && (c.absDial != null || (c.absActivePct || 0) > 0));
      if (hasAbs) items.push({ k: 'ABS', v: Math.round(c.absActivePct || 0) + '%', cls: (c.absActivePct || 0) >= 30 ? 'loss' : '' });
    }
    if (!items.length) return '';
    const dials = [];
    if (c.tc1 != null) dials.push('TC1 ' + c.tc1);
    if (c.tc2 != null) dials.push('TC2 ' + c.tc2);
    if (c.hasAbsSystem !== false && c.absDial != null) dials.push('ABS ' + c.absDial);
    if (c.brakeBias != null) dials.push('BB ' + Number(c.brakeBias).toFixed(1) + '%');
    return '<div class="rv-coach"><div class="cg-head"><span class="lbl">' + (isOval ? 'OVAL STINT TELEMETRY' : 'SESSION TELEMETRY') + '</span>' +
      (dials.length ? '<span class="cg-dials">' + dials.map(d => '<span class="cg-d">' + esc(d) + '</span>').join('') + '</span>' : '') + '</div>' +
      '<div class="cg-strip">' +
        items.map(it => '<div class="cg-cell"><span class="cg-k">' + esc(it.k) + '</span><b class="cg-v' + (it.cls ? ' ' + it.cls : '') + '">' + esc(it.v) + '</b></div>').join('') +
      '</div></div>';
  },
  renderCoachCard() {
    const slot = R.$('.rv-coach-slot'); if (slot) slot.innerHTML = R.coachHtml();
  },

  unmount() {
    R.gen++;
    R.closeWatch();
    R.offs.forEach(f => { try { if (typeof f === 'function') f(); } catch (e) { } }); R.offs = [];
    if (R.keyOff) { R.keyOff(); R.keyOff = null; }
    R.dropMap();
    for (const m of [R.sub, R.prog]) if (m && m.unmount) { try { m.unmount(); } catch (e) { console.error(e); } }
    R.sub = null; R.prog = null; R.el = null; R.ctx = null;
    document.body.classList.remove('page-bar');
  },

  // screens 2 and 3 get the state pushes (they read the deck's REVIEW arrows from the "workbench" part themselves: one path only)
  onState(st, ch) {
    const s = R.sub; if (!s || !st) return;
    if (s.onState) { try { s.onState(st, ch); } catch (e) { console.error(e); } }
  },

  async load() {
    const gen = ++R.gen, url = R.url;
    let j = null;
    try { j = await R.ctx.data.json(url, 0); } catch (e) { j = null; }
    if (gen !== R.gen || !R.el) return;
    if (!j) { R.stale = true; R.draw(); return; }
    R.stale = false; R.j = j; R.coach = null; R.setupDiff = null; R.setupOpen = false;
    if (j.state === 'ready') memo[url] = j;
    R.draw();
    if (j.state === 'ready' && j.session) { R.loadSessionCoaching(j.session); R.loadSetupDiff(j.session); }
  },

  // ---- what shows: offline (the last answer greyed, or one label), working (one label), the card, the race story, no full lap ----
  draw() {
    const box = R.$('.rv'); if (!box) return;
    const j = R.stale ? memo[R.url] || null : R.j;
    R.closeWatch(); R.dropMap();
    document.body.classList.remove('page-bar');
    box.classList.toggle('stale', R.stale && !!j);
    // nothing seen before: Paddock off (the shell's banner says so) or Paddock on but the answer failed (asked again on the list's change)
    if (!j) { box.innerHTML = !R.stale ? '' : R.line(R.ctx.data.online === false ? 'PADDOCK OFFLINE' : 'REVIEW NOT READ'); return; }
    if (j.state === 'working') { box.innerHTML = R.line('READING LAPS'); return; }
    if (j.state !== 'ready' || !j.session) { box.innerHTML = R.line('DRIVE NOT READ'); return; }
    const s = j.session, race = j.race || null, F = R.ctx.Fmt;
    const cards = (j.cards || []).slice().sort((a, b) => (a.rank || 0) - (b.rank || 0)).slice(0, 3);
    const noLap = !(j.laps && j.laps.length) && !cards.length && !race;
    const subj = noLap ? null : subjectFor(j, R.pickN);       // D4: the deck's subject when it picked one
    const subjN = subj && subj.corner ? subj.corner.n : null, subjClip = subj ? subj.clip || null : null;
    const isRace = !!race || /race/i.test(s.type || '');
    // W46-C: SOF rides on the sub line with the kind (the result line at 48 px would push the track name out)
    let res = isRace ? resultParts(s.result, F).filter(x => x.k !== 'sof') : [];
    if (!res.length) res = noResultParts(s, F);          // P2 item 9: DNF · LAP 1, or 1 LAP, in the result slot
    const sof = isRace ? (resultParts(s.result, F).find(x => x.k === 'sof') || {}).t || '' : '';
    // the sub line: TOYOTA GR86 · RACE (or AI RACE) · when; an official race OFFICIAL · GR86 CUP · SOF 1450 · when (the series names
    // the car), or TOYOTA GR86 · OFFICIAL · SOF 1450 · when when no series matched
    const kindParts = !isRace ? [s.car, F.sessionName(s.type)] : s.result && s.result.official && s.result.series ? [F.raceKind(s.result), sof] : [s.car, F.raceKind(s.result), sof];
    const incCost = race ? incidentCostText(race) : '';
    const plan = planParts(subj);
    // P2 (item 9 / 16): the sub line ends with the kind and the one short time: Mazda MX-5 Cup · RACE · TODAY 20:54
    const when = num(s.date) ? (F.whenShort ? F.whenShort(s.date) : day(s.date, true)) : '';
    const lensBar = noLap ? '' : '<div class="rv-lenses" role="group" aria-label="Track map lens">' +
      [['delta', 'TIME DELTA'], ['pedal', 'PEDAL MAP'], ['speed', 'SPEED'], ['corner', 'CORNER GPS']].map(x =>
        '<span role="button" tabindex="0" class="rv-lens' + (R.mapLens === x[0] ? ' on' : '') + '" data-lens="' + x[0] + '">' + x[1] + '</span>').join('') + '</div>';
    // P5 (findings-pass-4 item 4, pass-5 1.4): the title in caps like every label on REVIEW: LIME ROCK PARK, TOYOTA GR86 · RACE · TODAY 20:54
    box.innerHTML =
      '<header class="rv-top"><div class="what"><span class="trk">' + esc(String(s.track || '').toUpperCase()) + '</span>' + (s.config ? '<span class="cfg">' + esc(String(s.config).toUpperCase()) + '</span>' : '') +
      '<span class="sub">' + esc(kindParts.concat([when]).filter(Boolean).join(DOT).toUpperCase()) + '</span>' +
      '<select class="rv-sess-pick pdk-select" aria-label="Select session" hidden></select></div>' +
      (res.length ? '<div class="res">' + res.map(x => '<span class="r-' + esc(x.k) + (x.cls ? ' ' + esc(x.cls) : '') + '">' + esc(x.k === 'inc' && incCost ? x.t + DOT + incCost : x.t) + '</span>').join('') + '</div>' : '') + '</header>' +
      '<div class="rv-main"><section class="rv-map" aria-label="Track map">' + lensBar + '<div class="map-host"></div>' + R.mapKey(j, noLap) + '</section>' +
      '<section class="rv-right">' + (noLap ? R.noLap() : race ? R.story(race, s.result, subjN, bestPairs(s.best, j.optimal, s.date, F, race.bestRank)) : R.cardsHtml(cards, j, subjN)) +
      (noLap ? '' : '<div class="rv-setup-slot">' + R.setupDiffHtml() + '</div><div class="rv-coach-slot">' + R.coachHtml() + '</div>') + '</section></div>' +
      (noLap ? '' :
        '<footer class="rv-bottom"><div class="plan-box">' + (plan.length ? '<p class="plan">' + plan.map((t, i) => '<span class="' + (i === 0 ? 'pl-k' : i === plan.length - 1 && /^\+?\d/.test(t) ? 'pl-v' : 'pl-t') + '">' + esc(t) + '</span>').join(' ') + '</p>' : '') +
        '<p class="ref">' + esc(refLine(s.ref, F)) + '</p></div><div class="acts">' +
        '<button type="button" class="btn laps">Laps</button>' +
        (subjN != null ? '<button type="button" class="btn gold show" data-n="' + esc(subjN) + '">Show ' + esc(cornerName({ label: subj.corner.label, n: subjN })) + '</button>' : '') +
        R.watchBtn('watch', subjClip, subj ? cornerName(subj.corner) + DOT + secs(subj.lost) : '', subj && subj.lap ? subj.lap : (s.best ? s.best.lap : 0)) + '</div></footer>') +
      '<section class="rv-progress" hidden></section>';
    // Session picker dropdown wiring
    R.populateSessions();
    const sessPick = R.$('.rv-sess-pick');
    if (sessPick) sessPick.addEventListener('change', () => { const at = +sessPick.value; if (at > 0 && !R.stale) R.ctx.go('review', { at }); });
    // Map lens switcher wiring
    box.querySelectorAll('.rv-lens').forEach(el => {
      const fire = () => {
        R.mapLens = el.dataset.lens;
        box.querySelectorAll('.rv-lens').forEach(b => b.classList.toggle('on', b.dataset.lens === R.mapLens));
        if (R.map && R.map.setLens) {
          if (R.mapLens === 'corner' && subjN != null && R.map.zoomCorner) R.map.zoomCorner(subjN);
          else R.map.setLens(R.mapLens);
        }
        const keyEl = R.$('.map-key');
        if (keyEl) keyEl.outerHTML = R.mapKey(j, noLap);
      };
      el.addEventListener('click', fire);
      el.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); fire(); } });
    });
    // presses: SHOW, a card or a race corner (that corner on screen 2), WATCH, LAPS (screen 2 at the whole lap)
    R.renderSetupDiff();
    box.querySelectorAll('[data-n]').forEach(b => b.addEventListener('click', e => { if (!e.target.closest('.cr-watch')) R.showMe(+b.dataset.n); }));
    box.querySelectorAll('.watch, .cr-watch').forEach(b => b.addEventListener('click', e => { e.stopPropagation(); R.watch(b); }));
    const lp = R.$('.acts .laps');
    if (lp) lp.addEventListener('click', () => {
      if (R.stale) return;
      const o = (R.ctx && R.ctx.opts) || {};
      R.ctx.go('review', { screen: 'laps', id: s.id || undefined, at: s.id || o.at || undefined, ref: R.refPick !== 'session' ? R.refPick : undefined });
    });
    document.body.classList.toggle('page-bar', !!R.$('.rv-bottom'));    // the shell's banner then sits above the plan and its buttons
    if (R.stale) box.querySelectorAll('button').forEach(b => { b.disabled = true; });   // the last answer, greyed: nothing to press until Paddock is back
    const selMk = R.$('.sel .mk'); R.mountMap(j.map, race, selMk ? selMk.textContent : null, subjN);   // R8: the subject's mark filled on the map too
    if (!noLap && !R.stale) R.mountProgress(j, cards, !!race);   // Progress now shown after Race sessions too!
    if (R.wantWatch && !R.stale) { R.wantWatch = false; R.watch(R.$('.acts .watch')); }     // D4: the deck's WATCH, asked from another screen
  },
  // D4: a press on the deck's REVIEW screen (dash/src/workbench.cs: rv-subject | rv-show | rv-watch, arg = the corner number).
  // On the card: the bar, SHOW and WATCH take that subject (and SHOW / WATCH run). On the laps or more screen: back to the card for a
  // subject or WATCH, the laps screen at that corner for SHOW.
  deck(w) {
    if (!w) return false;
    const fresh = R.deckSeq !== null && w.seq !== R.deckSeq;
    R.deckSeq = w.seq;
    if (!fresh || !/^rv-(subject|show|watch|laps|drive)$/.test(w.cmd || '') || !R.ctx || R.stale) return false;
    const n = String(w.arg || ''), o = R.ctx.opts || {}, id = (R.j && R.j.session && R.j.session.id) || o.id || (typeof o.at === 'string' ? o.at : '') || '';
    // D5: the deck's DRIVE keys open another of the last ten drives (arg = its start, as RACES opens one); LAPS = this page's LAPS button
    if (w.cmd === 'rv-drive') { const at = +n; if (!(at > 0)) return false; R.ctx.go('review', { at }); return true; }
    if (w.cmd === 'rv-laps') { R.ctx.go('review', { screen: 'laps', id: id || undefined, at: id || o.at }); return true; }
    if (R.screen !== 'card') {
      if (w.cmd === 'rv-show') R.ctx.go('review', { screen: 'laps', corner: +n, id, at: id });
      else R.ctx.go('review', { id: id || undefined, at: id || o.at, subject: n, watch: w.cmd === 'rv-watch' });
      return true;
    }
    R.pickN = n;
    if (w.cmd === 'rv-show') { R.showMe(+n); return true; }
    R.draw();
    if (w.cmd === 'rv-watch') R.watch(R.$('.acts .watch'));
    return true;
  },
  line(t) { return '<div class="rv-line"><p>' + esc(t) + '</p></div>'; },
  // WATCH only where there is a clip (3.2: no dead buttons); the caller keeps the slot when a row must stay aligned
  watchBtn(cls, clip, what, lapNo) {
    if (!clip) return '';
    const ls = num(clip.lapStart) ? clip.lapStart : num(clip.lapStartOffset) ? clip.lapStartOffset : null;
    return '<button type="button" class="btn ' + cls + '" data-clip="' + esc(clip.id) + '" data-at="' + (+clip.at || 0) + '"' +
      (ls != null ? ' data-lap-start="' + ls + '"' : '') +
      ' data-what="' + esc(what) + '" data-lap="' + esc(lapNo || 0) + '">Watch</button>';
  },
  // the map's key (3.10): adapts to active map lens (delta / pedal / speed / corner GPS)
  mapKey(j, noLap) {
    if (noLap) return '<div class="map-key"><span class="mk-i sf"><i></i>S/F</span></div>';
    if (R.mapLens === 'pedal')
      return '<div class="map-key"><span class="mk-i loss"><i></i>BRAKE</span><span class="mk-i amb"><i></i>COAST</span><span class="mk-i gain"><i></i>THROTTLE</span><span class="mk-i cyn"><i></i>OVERLAP</span></div>';
    if (R.mapLens === 'speed')
      return '<div class="map-key"><span class="mk-i loss"><i></i>SLOW</span><span class="mk-i amb"><i></i>MID</span><span class="mk-i cyn"><i></i>FAST</span><span class="mk-i gain"><i></i>TOP</span></div>';
    if (R.mapLens === 'corner')
      return '<div class="map-key"><span class="mk-i you"><i></i>YOU (SOLID)</span><span class="mk-i cyn"><i></i>REF (DASHED)</span></div>';
    const coloured = j.map && ((j.map.delta5m && j.map.delta5m.length) || (j.map.gain && j.map.gain.length));
    return '<div class="map-key">' + (coloured ? '<span class="mk-i gain"><i></i>GAIN</span><span class="mk-i amb"><i></i>MILD LOSS</span><span class="mk-i loss"><i></i>HEAVY LOSS</span>' : '') +
      '<span class="mk-i sf"><i></i>S/F</span></div>';
  },
  // sel: this card's corner is the bar's subject (its mark filled, as the map's selected corner: P2 item 23); nc: the lap it is from
  // was not clean (LAP 1 · NOT CLEAN on the card's lap line, P2 item 9)
  card(c, tag, sel, nc) {
    const tip = tipShort(c), sample = [sampleShort(c), nc ? 'NOT CLEAN' : ''].filter(Boolean).join(DOT);
    const what = whatShort(c);
    const chips = (c && c.deep && Array.isArray(c.deep.chips) ? c.deep.chips : []).filter(x => x && x !== what).slice(0, 3);
    const ev = evidenceItems(c, R.j && R.j.units);
    return '<article class="card' + (sel ? ' sel' : '') + '" data-n="' + esc(c.corner.n) + '" data-rank="' + esc(c.rank || '') + '">' +
      '<div class="c-text"><div class="c-head"><span class="mk">' + esc(c.rank || '') + '</span><span class="c-name">' + esc(cornerName(c.corner)) + '</span>' +
      (tag ? '<span class="c-tag">' + esc(tag) + '</span>' : '') + '</div>' +
      '<p class="c-what">' + esc(what) + '</p>' +
      (ev.length ? '<p class="c-ev">' + ev.map(x => '<span class="ev-i' + (x.cls ? ' ' + x.cls : '') + '"><span class="ev-k">' + esc(x.k) + '</span> ' + esc(x.v) + '</span>').join('') + '</p>' : '') +
      (chips.length ? '<p class="c-chips">' + chips.map(ch => '<span class="c-chip">' + esc(ch) + '</span>').join('') + '</p>' : '') +
      (tip ? '<p class="c-try"><span class="try">TRY</span> <span class="tip">' + esc(tip) + '</span></p>' : '') + '</div>' +
      '<div class="c-num"><span class="lost">' + esc(secs(c.lost)) + '</span><span class="c-sample">' + esc(sample) + '</span></div></article>';
  },
  cardsHtml(cards, j, subjN) {
    // P2 (item 9): NO CLEAN LAP above a card it shows anyway contradicts the card: the words move onto the card's lap line instead
    const s = j.session || {}, noClean = j.noteCode === 'no-clean' || (!j.noteCode && s.clean === 0 && num(s.laps) && s.laps > 0);
    const note = noClean && cards.length ? '' : noteLabel(j.noteCode, s.clean);
    return '<span class="lbl">TIME LOST</span>' + (note ? '<p class="note">' + esc(note) + '</p>' : '') +
      (cards.length ? '<div class="cards">' + cards.map(c => R.card(c, '', subjN != null && String(c.corner.n) === String(subjN), noClean)).join('') + '</div>' : note ? '' : '<p class="note">NO TIME LOST</p>');
  },
  noLap() {
    return '<div class="nolap"><p class="big">NO FULL LAP</p><p class="say">CORNERS AFTER 1 LAP</p></div>';
  },
  // the race story (PLAN 4.4): position by lap from the grid, pace against the field, the three costliest corners with their clips, one clean-air card
  story(r, result, subjN, bests) {
    const pos = (r.positions || []).filter(p => p > 0), F = R.ctx.Fmt;
    const grid = result && result.start > 0 ? result.start : null;
    const corners = raceTop(r), pace = pacePairs(r.pace, F);
    const gs = gapSeries(r), gap = gs.gaps.some(x => x.lap <= pos.length) ? gs : null;     // W9-B: the gap line only under a drawn chart
    // W11-C: the pace pair and BEST · OPTIMAL share one grid, so the labels and the numbers stand in columns like a timing tower.
    // W12-B: each pair has a tail column (10 OF 20 · +0.486 after BEST, FASTEST 58.085 after OPTIMAL); the pace row's +0.026 is FIELD's tail
    const pd = pace && pace.d != null ? '<span class="pd ' + (pace.d > 0.0005 ? 'loss' : pace.d < -0.0005 ? 'gain' : '') + '">' + esc(F.delta(pace.d)) + '</span>' : '';
    const paces = pace || bests ? '<div class="paces">' +
      (pace ? '<p class="pace">' + pace.pairs.map((p, i) => pair(p[0], p[1], i === pace.pairs.length - 1 ? pd : '')).join('') + '</p>' : '') +
      (bests ? '<p class="bests">' + bests.map(p => pair(p[0], p[1], p[2])).join('') + '</p>' : '') + '</div>' : '';
    // W12-B (finding 2): the gap to the car ahead has its own strip under the lap labels (posChart), never on the gap chart's axes
    const ah = pos.length >= 3 ? aheadSeries(r).filter(v => v.lap <= pos.length) : [];
    const head = '<div class="st-head" style="width:' + (872 - AXIS_W) + 'px"><span class="lbl">POSITION' + (gap ? DOT + 'GAP TO P1' : '') + '</span></div>';
    return '<div class="story">' +
      (pos.length ? '<div class="st-pos">' + head + R.posChart(pos, grid, gap, ah, incidentLaps(r), corners.length >= 3 && cleanAirShown(r), n => incidentText(r, n), r.ledFrom) + '</div>' : '') +
      paces +
      (corners.length ? '<div class="costly"><span class="lbl">TIME LOST</span>' + corners.map((c, i) =>
        '<div class="cr' + (subjN != null && String(c.n) === String(subjN) ? ' sel' : '') + '" data-n="' + esc(c.n) + '"><span class="mk">' + (i + 1) + '</span><span class="c-name">' + esc(cornerName(c)) + '</span>' +
        (rowSample(c) ? '<span class="c-sample cr-n">' + esc(rowSample(c)) +'</span>' : '') +      // W11-C: 10 OF 10 CLEAN (W10-C: n OF m)
        '<span class="cr-lost">' + esc(secs(c.lost)) + '</span><span class="cr-slot">' + R.watchBtn('cr-watch', c.clip, cornerName(c) + DOT + secs(c.lost)) + '</span></div>').join('') + '</div>' : '') +
      (cleanAirShown(r) ? '<div class="cards">' + R.card(Object.assign({}, r.cleanAir, { rank: '' }), 'CLEAN AIR') + '</div>' : '') +
      '</div>';
  },
  // plain SVG, no library: P1 at the top; point 0 is the grid slot (START), then one point per lap; a label at every distinct place
  // full: the race card also holds three TIME LOST rows and a clean-air card (the one case with no height to spare)
  posChart(laps, grid, gap, ahead, incs, full, incText, ledAt) {
    const pos = grid ? [grid].concat(laps) : laps.slice();
    // W11-C: the right-hand axis column is wider when it carries seconds with their unit (+12.7 S)
    // and the top is lower when an incident tick may stand above a place at the top (the tick stays inside the chart)
    const tl = (incs || []).filter(n => n >= 1 && n <= laps.length);
    // W12-B: with the AHEAD strip under the lap labels a full card's chart gives up the strip's height (the card must still fit, the
    // map never shrinks; with room to spare the chart keeps it), and the right column widens to hold the strip's label (AHEAD +5.176)
    // so the strip keeps the chart's laps
    const led = laps.length >= 3 ? ledFrom(pos, grid, ledAt) : null, ah = (ahead || []).filter(v => v.lap <= laps.length), al = led ? ledLabel(led) : ah.length ? aheadLabel(ah, laps.length) : '';
    // W15-D (finding 11a): the gap chart's end label already says LEADER, so the strip does not say it again (LED FROM L10 stays)
    const alShow = gap && led && led.every ? '' : al;
    const W = 872, H = al && full ? 104 - STRIP_H : 104, padL = 72, padR = Math.max(gap ? AXIS_W : 72, alShow ? stripLabelW(alShow) + 8 : 0), padT = tl.length ? 20 : 12, padB = 12;
    const lo = Math.min.apply(null, pos), hi = Math.max.apply(null, pos), span = Math.max(1, hi - lo);
    const x = i => pos.length === 1 ? (padL + W - padR) / 2 : padL + i * (W - padL - padR) / (pos.length - 1);
    const y = p => padT + (p - lo) / span * (H - padT - padB);
    const pts = pos.map((p, i) => x(i).toFixed(1) + ',' + y(p).toFixed(1)).join(' ');
    // the y labels: every place the line visits, top down, dropping one that would touch the label above it
    const places = pos.slice().sort((a, b) => a - b).filter((p, i, a) => i === 0 || p !== a[i - 1]);
    let lastY = -1e9; const ys = [];
    places.forEach((p, i) => { const yy = y(p); if (yy - lastY >= 26 || i === places.length - 1 && !ys.length) { ys.push(p); lastY = yy; } });
    if (ys.indexOf(hi) < 0 && ys.length) { ys[ys.length - 1] = hi; }
    // W9-B (findings-pass-7 idea 1): the gap to the leader, a fainter line drawn behind the places, seconds on a small right-hand axis
    // (0 at the top, as P1 is), the pit lap a short tick at the foot with PIT under it
    let gl = '', ga = '', gp = '', pl = '', gx = '', ti = '';
    // W10-C: what the labels must not touch: the places (line and dots) and the gap line; they stay between the P column and the axis
    const obst = along(pos.map((p, i) => [x(i), y(p)]), 3).concat(pos.map((p, i) => [x(i), y(p), 9]));
    const inner = { l: padL, r: W - padR, t: 0, b: H }, LH = 24, cw = t => t.length * 14, xl = n => x(grid ? n : n - 1);
    // W11-C (finding 7): one small gold tick above the place of each lap with an incident (several in a lap: one tick)
    tl.forEach(n => {
      const tx = xl(n), ty = y(laps[n - 1]);
      ti += '<line class="inc" data-lap="' + n + '" x1="' + tx.toFixed(1) + '" x2="' + tx.toFixed(1) + '" y1="' + (ty - 21).toFixed(1) + '" y2="' + (ty - 11).toFixed(1) + '"/>';
      obst.push([tx, ty - 16, 7]);
    });
    if (gap) {
      const ax = gapAxis(gap.gaps), gy = g => padT + Math.min(1, g / ax.top) * (H - padT - padB);
      const on = gap.gaps.filter(v => v.lap <= laps.length);
      gl = '<polyline class="gp" points="' + on.map(v => xl(v.lap).toFixed(1) + ',' + gy(v.g).toFixed(1)).join(' ') + '"/>';
      obst.push.apply(obst, along(on.map(v => [xl(v.lap), gy(v.g)]), 4));
      // the end of the gap line: its number left of the last point, above it when there is room (never into the axis on the right)
      const et = laps.length >= 3 ? (led ? 'LEADER' : endLabel(on)) : '', last = on[on.length - 1];
      if (et && last) {
        const w = cw(et), ex = xl(last.lap), ey = gy(last.g), s = labelSpot(steps(ex - 12 - w, -8, 16), w, LH, ey - 6 - LH, obst, inner);
        if (s) {
          gx += '<span class="gx ge" style="left:' + s.l.toFixed(0) + 'px;top:' + s.t.toFixed(0) + 'px;width:' + w + 'px">' + esc(et) + '</span>';
          for (let a = s.l; a <= s.l + w; a += 4) for (let b = s.t; b <= s.t + LH; b += 7) obst.push([a, b, 1]);     // the lap-1 label keeps off it
        }
      }
      // the two ticks: the middle and the foot of the scale (0 is the leader's line, the top, and needs no number)
      ga = ax.labels.map((t, i) => '<span class="gl" style="top:' + ((i === 0 ? (padT + H - padB) / 2 : H - padB) - 14).toFixed(0) + 'px">' + esc(t) + '</span>').join('');
      const pits = gap.pits.filter(n => n >= 1 && n <= laps.length), ends = [x(0), x(pos.length - 1)];
      gp = pits.map(n => '<line class="pit" data-lap="' + n + '" x1="' + xl(n).toFixed(1) + '" x2="' + xl(n).toFixed(1) + '" y1="' + (H - padB + 4) + '" y2="' + H + '"/>').join('');
      // PIT under its tick, unless START or the last LAP label is already there
      pl = pits.filter(n => ends.every(e => Math.abs(xl(n) - e) >= 80)).map(n => '<i class="pit" style="left:' + xl(n).toFixed(0) + 'px">PIT</i>').join('');
    }
    // lap 1 from the grid (P20 › P12), right of the lap-1 dot, as near the middle of the jump as the lines allow
    const ft = lapOneLabel(grid, laps);
    if (ft) {
      const w = cw(ft), s = labelSpot(steps(x(1) + 14, 8, 16), w, LH, (y(grid) + y(laps[0]) - LH) / 2, obst, inner);
      if (s) {
        gx += '<span class="gx g1" style="left:' + s.l.toFixed(0) + 'px;top:' + s.t.toFixed(0) + 'px;width:' + w + 'px">' + esc(ft) + '</span>';
        for (let a = s.l; a <= s.l + w; a += 4) for (let b = s.t; b <= s.t + LH; b += 7) obst.push([a, b, 1]);     // an incident's turn keeps off it
      }
    }
    // W27-A (findings-pass-23 item 9): an incident's turn beside its tick (INCIDENT · L7 · T3), only where it touches nothing
    if (incText) tl.forEach(n => {
      const it = incText(n); if (!it) return;
      const w = cw(it), tx = xl(n), ty = y(laps[n - 1]);
      const s = labelSpot(steps(tx + 12, 8, 12).concat(steps(tx - 12 - w, -8, 12)), w, LH, ty - 16 - LH / 2, obst, inner);
      if (!s || s.hits) return;
      gx += '<span class="gx gi" data-lap="' + n + '" style="left:' + s.l.toFixed(0) + 'px;top:' + s.t.toFixed(0) + 'px;width:' + w + 'px">' + esc(it) + '</span>';
      for (let a = s.l; a <= s.l + w; a += 4) for (let b = s.t; b <= s.t + LH; b += 7) obst.push([a, b, 1]);
    });
    // W12-B (finding 2): the gap to the car directly ahead at his crossing, in its own strip under START / LAP n: 0 at the bottom, the
    // largest gap (whole seconds) at the top, the chart's laps; one thin line in the dim tone, broken on the laps he led (no car ahead)
    let strip = '';
    if (al) {
      const top = aheadTop(ah), sy = g => STRIP_H - 2 - Math.min(1, g / top) * (STRIP_H - 4);
      const runs = ah.reduce((rs, v, i) => { if (i && v.lap === ah[i - 1].lap + 1) rs[rs.length - 1].push(v); else rs.push([v]); return rs; }, []);
      strip = '<div class="ah-strip" style="height:' + STRIP_H + 'px"><svg class="ah-s" width="' + W + '" height="' + STRIP_H + '" viewBox="0 0 ' + W + ' ' + STRIP_H + '" aria-label="Gap to the car ahead by lap">' +
        runs.map(run => { const p = run.map(v => [xl(v.lap), sy(v.g)]); return '<polyline class="ah" points="' + (p.length === 1 ? [p[0], p[0]] : p).map(a => a[0].toFixed(1) + ',' + a[1].toFixed(1)).join(' ') + '"/>'; }).join('') +
        '</svg><span class="ae">' + (!alShow ? '' : led ? (led.every ? '' : '<span class="k">LED FROM</span> ') + '<span class="v">' + esc(led.every ? al : al.slice(9)) + '</span>' : '<span class="k">AHEAD</span> <span class="v">' + esc(al.slice(6)) + '</span>') + '</span></div>';
    }
    return '<div class="pos-wrap" style="height:' + H + 'px"><svg class="pos" width="' + W + '" height="' + H + '" viewBox="0 0 ' + W + ' ' + H + '" aria-label="Position by lap">' + gl + gp +
      '<polyline class="ln" points="' + pts + '"/>' + ti + pos.map((p, i) => '<circle class="pt' + (grid && i === 0 ? ' grid' : '') + '" data-lap="' + (grid ? i : i + 1) + '" data-p="' + p + '" cx="' + x(i).toFixed(1) + '" cy="' + y(p).toFixed(1) + '" r="6"/>').join('') +
      '</svg>' + ys.map(p => '<span class="yl" style="top:' + (y(p) - 14).toFixed(0) + 'px">P' + p + '</span>').join('') + ga + gx + '</div>' +
      '<div class="pos-x"><span style="left:' + x(0).toFixed(0) + 'px">' + (grid ? 'START' : 'LAP 1') + '</span>' +
      (pos.length > 1 ? '<span style="left:' + x(pos.length - 1).toFixed(0) + 'px">LAP ' + laps.length + '</span>' : '') + pl + '</div>' + strip;
  },

  showMe(n) {
    const s = R.j && R.j.session; if (!s || R.stale) return;
    const o = (R.ctx && R.ctx.opts) || {};
    R.ctx.go('review', { screen: 'laps', corner: n, id: s.id || undefined, at: s.id || o.at || undefined, ref: R.refPick !== 'session' ? R.refPick : undefined });      // at: the session, so screen 2 opens this drive
  },

  // ---- the map (W4-2's lib/map.js): V2 lenses + dual-GPS corner zoom + interactive corner markers ----
  async mountMap(m, race, sel, subjN) {
    const host = R.$('.map-host'); if (!host || !m) { if (host) host.innerHTML = '<p class="no-map">NO MAP</p>'; return; }
    const gen = R.gen;
    let M = null;
    try { const mod = await import('../lib/map.js'); M = mod.Map || mod.TrackMap || mod.default || null; } catch (e) { M = null; }
    if (gen !== R.gen || !R.el || R.$('.map-host') !== host) return;
    if (!M || !M.mount) { host.innerHTML = '<p class="no-map">NO MAP</p>'; return; }
    try {
      const r = host.getBoundingClientRect();
      const mapSize = r.width > 120 && r.height > 120 ? { w: Math.floor(r.width), h: Math.floor(r.height) } : { w: 820, h: 440 };
      let inst = M.mount(host, { key: m.key, id: m.id, size: mapSize });
      if (inst && typeof inst.then === 'function') inst = await inst;
      const api = inst && typeof inst.colour === 'function' ? inst : M;
      R.map = api; R.mapMod = M;
      if (api.setData) api.setData({ delta5m: m.delta5m, pedal5m: m.pedal5m, speed5m: m.speed5m, corners: m.corners, gps: m.gps });
      if (m.gain && m.gain.length && api.colour) api.colour(m.gain);
      const marks = raceMarks(m.marks, race);
      if (marks.length && api.marks) api.marks(marks.map(x => Object.assign({}, x, { sel: sel != null && String(x.n) === String(sel) })));
      if (api.setLens) {
        if (R.mapLens === 'corner' && subjN != null && api.zoomCorner) api.zoomCorner(subjN);
        else api.setLens(R.mapLens);
      }
      if (api.onCornerClick) api.onCornerClick(hc => {
        if (!hc) {
          R.mapLens = 'delta';
          R.el.querySelectorAll('.rv-lens').forEach(b => b.classList.toggle('on', b.dataset.lens === 'delta'));
          return;
        }
        R.pickN = hc.n;
        R.mapLens = 'corner';
        R.el.querySelectorAll('.rv-lens').forEach(b => b.classList.toggle('on', b.dataset.lens === 'corner'));
        if (api.zoomCorner) api.zoomCorner(hc.n);
      });
    } catch (e) { console.error(e); host.innerHTML = '<p class="no-map">NO MAP</p>'; R.map = null; }
  },
  dropMap() {
    const a = R.map, M = R.mapMod; R.map = null; R.mapMod = null;
    try { if (a && a.unmount) a.unmount(); else if (M && M.unmount) M.unmount(); } catch (e) { console.error(e); }
  },

  // ---- progress (W4-6): always a clean dedicated band strictly below the NEXT TIME action bar (never colliding with right column) ----
  async mountProgress(j, cards, isRace) {
    const gen = R.gen;
    if (R.prog && R.prog.unmount) { try { R.prog.unmount(); } catch (e) { } R.prog = null; }
    let P = null;
    try { const mod = await import('./review-progress.js'); P = mod.default && mod.default.mount ? mod.default : mod; } catch (e) { P = null; }
    const band = R.$('.rv-progress');
    if (gen !== R.gen || !band || !P || !P.mount) return;
    try {
      band.hidden = false;
      const root = R.$('.rv'); if (root) root.classList.add('has-prog');
      const s = j.session;
      P.mount(band, R.ctx, { id: s.id, car: s.car, track: s.track, carId: s.carId || '', trackId: s.trackId || '', carName: s.car, trackName: s.track, config: s.config, corners: cards.map(c => c.corner.n) });
      R.prog = P;
    } catch (e) { console.error(e); band.hidden = true; const root = R.$('.rv'); if (root) root.classList.remove('has-prog'); }
  },

  // ---- screens 2 and 3: their own modules, by name ----
  async mountSub(screen, o) {
    const el = R.el;
    el.innerHTML = '<div class="rv rv-sub"></div>';
    const host = el.querySelector('.rv-sub'), gen = R.gen;
    let mod = null;
    try { const m = await import(SUB[screen]); mod = m.default && m.default.mount ? m.default : m.mount ? m : null; } catch (e) { mod = null; }
    if (gen !== R.gen || R.el !== el) return;
    if (!mod) { host.innerHTML = R.line('NOT AVAILABLE'); return; }
    try { mod.mount(host, R.ctx, o); R.sub = mod; }
    catch (e) { console.error(e); host.innerHTML = R.line('DID NOT OPEN'); }
  },

  // ---- WATCH V2: unmuted by default, 0.25x/0.5x/1.0x speed, <- / -> frame step, live synced Telemetry Canvas HUD ----
  watch(b) {
    if (!b || b.disabled || !b.dataset.clip || !R.el) return;
    R.closeWatch();
    const at = +b.dataset.at || 0, lapNo = +b.dataset.lap || (R.j && R.j.session && R.j.session.best ? R.j.session.best.lap : 0);
    const lsRaw = b.dataset.lapStart;
    const lapStart = lsRaw != null && lsRaw !== '' && isFinite(+lsRaw) ? +lsRaw : null;
    const src = '/vault/video?id=' + encodeURIComponent(b.dataset.clip) + '#t=' + at.toFixed(2);
    const w = document.createElement('div'); w.className = 'rv-watch';
    w.innerHTML = '<div class="w-cap">' + esc(b.dataset.what || '') + '</div>' +
      '<div class="w-stage"><video playsinline preload="auto"></video><canvas class="w-hud" width="960" height="120"' + (lapStart == null ? ' hidden' : '') + '></canvas></div>' +
      '<div class="w-acts">' +
      '<button type="button" class="btn w-mute">Mute</button>' +
      '<span role="button" tabindex="0" class="w-spd" data-spd="0.25">0.25X</span>' +
      '<span role="button" tabindex="0" class="w-spd" data-spd="0.5">0.5X</span>' +
      '<span role="button" tabindex="0" class="w-spd on" data-spd="1">1.0X</span>' +
      '<span role="button" tabindex="0" class="w-step" data-step="-1">◀ -1F</span>' +
      '<span role="button" tabindex="0" class="w-step" data-step="1">+1F ▶</span>' +
      '<button type="button" class="btn replay">Replay</button>' +
      '<button type="button" class="btn close">Back</button></div>';
    R.el.querySelector('.rv').appendChild(w);
    const v = w.querySelector('video'), hud = w.querySelector('.w-hud'), muteBtn = w.querySelector('.w-mute');
    v.muted = false; // Unmuted by default per WATCH V2 spec
    const syncMuteLabel = () => { muteBtn.textContent = v.muted ? 'Unmute' : 'Mute'; };
    const play = () => {
      try { v.currentTime = at; } catch (e) { }
      const p = v.play();
      if (p && p.catch) p.catch(() => { v.muted = true; syncMuteLabel(); v.play().catch(() => { }); });
    };
    muteBtn.addEventListener('click', () => { v.muted = !v.muted; syncMuteLabel(); });
    w.querySelectorAll('.w-spd').forEach(sp => {
      const setSpd = () => { v.playbackRate = +sp.dataset.spd || 1; w.querySelectorAll('.w-spd').forEach(x => x.classList.toggle('on', x === sp)); };
      sp.addEventListener('click', setSpd);
    });
    w.querySelectorAll('.w-step').forEach(sb => sb.addEventListener('click', () => R.stepFrame(+sb.dataset.step)));
    v.addEventListener('timeupdate', () => { if (v.currentTime >= at + CLIP_SECONDS) v.pause(); });
    v.addEventListener('loadedmetadata', play, { once: true });
    v.addEventListener('error', () => { const n = document.createElement('p'); n.className = 'w-none'; n.textContent = 'NO VIDEO'; v.replaceWith(n); w.querySelector('.replay').disabled = true; }, { once: true });
    w.querySelector('.replay').addEventListener('click', play);
    w.querySelector('.close').addEventListener('click', () => R.closeWatch());
    v.src = src;
    const vidObj = { w, v, hud, src, at, lapStart, trace: null, raf: 0, mph: !(R.j && R.j.units === 'metric') };
    R.vid = vidObj;
    if (lapStart != null) {
      R.loadWatchTrace(vidObj, lapNo);
      R.startWatchHud(vidObj);
    }
  },
  stepFrame(dir) {
    const x = R.vid; if (!x || !x.v) return;
    try { x.v.pause(); x.v.currentTime = Math.max(0, x.v.currentTime + dir / 60); } catch (e) { }
  },
  async loadWatchTrace(vidObj, lapNo) {
    const s = R.j && R.j.session; if (!s || !s.id || !lapNo) return;
    try {
      const r = await fetch('/api/review/traces?id=' + encodeURIComponent(s.id) + '&lap=' + lapNo, { cache: 'no-store' });
      if (r.status !== 200 || R.vid !== vidObj) return;
      const buf = await r.arrayBuffer();
      const dv = new DataView(buf);
      if (buf.byteLength < 8 || String.fromCharCode(dv.getUint8(0), dv.getUint8(1), dv.getUint8(2), dv.getUint8(3)) !== 'PWB1') return;
      const hl = dv.getInt32(4, true), head = JSON.parse(new TextDecoder().decode(new Uint8Array(buf, 8, hl)));
      const arr = {}; let pos = 8 + hl;
      (head.arrays || []).forEach(k => { arr[k] = new Float32Array(buf, pos, head.n); pos += head.n * 4; });
      vidObj.trace = { head, arr, n: head.n };
    } catch (e) { }
  },
  startWatchHud(vidObj) {
    const cs = getComputedStyle(document.documentElement);
    const col = {
      bg: cs.getPropertyValue('--bg').trim(), panel: cs.getPropertyValue('--panel').trim(),
      ink: cs.getPropertyValue('--ink').trim(), ink3: cs.getPropertyValue('--ink-3').trim(),
      gain: cs.getPropertyValue('--gain').trim(), loss: cs.getPropertyValue('--loss').trim(),
      cyan: cs.getPropertyValue('--cyan').trim(), gold: cs.getPropertyValue('--gold').trim(),
      line: cs.getPropertyValue('--line').trim(), font: cs.getPropertyValue('--font').trim() || 'sans-serif',
    };
    const drawHud = () => {
      if (R.vid !== vidObj) return;
      vidObj.raf = requestAnimationFrame(drawHud);
      const cv = vidObj.hud, g = cv.getContext('2d'), W = cv.width, H = cv.height;
      g.clearRect(0, 0, W, H);
      const tr = vidObj.trace;
      if (vidObj.lapStart == null || !tr || !tr.arr['lap.t']) return;
      const tArr = tr.arr['lap.t'], n = tr.n, tEnd = tArr[n - 1] || 1;
      const lapT = vidObj.v.currentTime - vidObj.lapStart;
      if (!isFinite(lapT) || lapT < 0 || lapT > tEnd + 1) return;
      let lo = 0, hi = n - 1;
      while (lo + 1 < hi) { const mid = (lo + hi) >> 1; if (tArr[mid] <= lapT) lo = mid; else hi = mid; }
      const i = lo;
      const a = tr.arr, hasRef = !!a['ref.t'];
      const spd = (a['lap.Speed'] ? a['lap.Speed'][i] : 0) * (vidObj.mph ? 2.236936 : 3.6);
      const gear = a['lap.Gear'] ? Math.round(a['lap.Gear'][i]) : 0;
      const brk = a['lap.Brake'] ? Math.max(0, Math.min(1, a['lap.Brake'][i])) : 0;
      const thr = a['lap.Throttle'] ? Math.max(0, Math.min(1, a['lap.Throttle'][i])) : 0;
      const str = a['lap.SteeringWheelAngle'] ? a['lap.SteeringWheelAngle'][i] : 0;
      const rBrk = hasRef && a['ref.Brake'] ? Math.max(0, Math.min(1, a['ref.Brake'][i])) : null;
      const rThr = hasRef && a['ref.Throttle'] ? Math.max(0, Math.min(1, a['ref.Throttle'][i])) : null;
      const rStr = hasRef && a['ref.SteeringWheelAngle'] ? a['ref.SteeringWheelAngle'][i] : null;
      const dt = hasRef ? (a['lap.t'][i] - a['ref.t'][i]) : null;

      // Translucent broadcast HUD deck
      g.globalAlpha = 0.88; g.fillStyle = col.panel; g.fillRect(0, 0, W, H);
      g.globalAlpha = 1; g.strokeStyle = col.line; g.lineWidth = 2; g.strokeRect(1, 1, W - 2, H - 2);

      // Speed + Gear
      g.font = '700 44px ' + col.font; g.fillStyle = col.ink; g.textAlign = 'right'; g.textBaseline = 'middle';
      g.fillText(String(Math.round(spd)), 130, 52);
      g.font = '600 20px ' + col.font; g.fillStyle = col.ink3; g.fillText(vidObj.mph ? 'MPH' : 'KM/H', 130, 92);
      g.fillStyle = col.bg; g.fillRect(156, 20, 68, 80); g.strokeStyle = col.gold; g.lineWidth = 2; g.strokeRect(156, 20, 68, 80);
      g.font = '700 44px ' + col.font; g.fillStyle = col.gold; g.textAlign = 'center';
      g.fillText(gear < 0 ? 'R' : gear === 0 ? 'N' : String(gear), 190, 62);

      // Delta-T
      if (dt != null && isFinite(dt)) {
        g.font = '700 32px ' + col.font; g.textAlign = 'left';
        g.fillStyle = dt > 0.005 ? col.loss : dt < -0.005 ? col.gain : col.ink;
        g.fillText((dt >= 0 ? '+' : MINUS) + Math.abs(dt).toFixed(3) + 'S', 252, 60);
        g.font = '600 18px ' + col.font; g.fillStyle = col.ink3; g.fillText('DELTA', 252, 92);
      }

      // Brake & Throttle bars + Ghost Ref shadow
      const drawBar = (x, label, val, refVal, fillCol) => {
        const bw = 44, bh = 74, by = 14;
        g.fillStyle = col.bg; g.fillRect(x, by, bw, bh);
        const h1 = Math.round(val * bh);
        g.fillStyle = fillCol; g.fillRect(x + 4, by + bh - h1, bw - 8, h1);
        if (refVal != null) {
          const ry = by + bh - Math.round(refVal * bh);
          g.strokeStyle = col.cyan; g.lineWidth = 3;
          g.beginPath(); g.moveTo(x - 3, ry); g.lineTo(x + bw + 3, ry); g.stroke();
        }
        g.strokeStyle = col.line; g.lineWidth = 1.5; g.strokeRect(x, by, bw, bh);
        g.font = '600 18px ' + col.font; g.fillStyle = col.ink3; g.textAlign = 'center';
        g.fillText(label, x + bw / 2, 104);
      };
      drawBar(480, 'BRK', brk, rBrk, col.loss);
      drawBar(548, 'THR', thr, rThr, col.gain);

      // Steering wheel arc + Ghost Ref marker
      const sx = 720, sy = 60, sr = 38;
      g.beginPath(); g.arc(sx, sy, sr, 0, Math.PI * 2); g.strokeStyle = col.line; g.lineWidth = 4; g.stroke();
      const ang = -Math.PI / 2 - str;
      g.beginPath(); g.moveTo(sx, sy); g.lineTo(sx + Math.cos(ang) * sr, sy + Math.sin(ang) * sr);
      g.strokeStyle = col.ink; g.lineWidth = 4; g.stroke();
      if (rStr != null) {
        const rAng = -Math.PI / 2 - rStr;
        g.beginPath(); g.arc(sx + Math.cos(rAng) * sr, sy + Math.sin(rAng) * sr, 5, 0, Math.PI * 2);
        g.fillStyle = col.cyan; g.fill();
      }
      g.font = '700 22px ' + col.font; g.fillStyle = col.ink; g.textAlign = 'left';
      g.fillText(Math.round(str * 57.2958) + '°', 780, 52);
      g.font = '600 18px ' + col.font; g.fillStyle = col.cyan;
      g.fillText(hasRef ? '--- REF GHOST' : 'LIVE TELEMETRY', 780, 84);
    };
    vidObj.raf = requestAnimationFrame(drawHud);
  },
  closeWatch() {
    const x = R.vid; R.vid = null; if (!x) return;
    if (x.raf) cancelAnimationFrame(x.raf);
    try { x.v.pause(); x.v.removeAttribute('src'); x.v.load(); } catch (e) { }
    x.w.remove();
  },
};

export default {
  name: 'review', title: 'REVIEW',
  mount(el, ctx) { R.mount(el, ctx); },
  unmount() { R.unmount(); },
  onState(state, changed) { R.onState(state, changed); },
};
R.memo = memo;
export const Review = R;                   // the test looks inside
