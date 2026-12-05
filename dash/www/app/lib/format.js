'use strict';
// One way to write a lap, a gap, a length of time, a date, a session name and a file size, so every page agrees.
// Plain script: window.Fmt (also module.exports; easy to wrap as an ES module later). Pure functions, no DOM.
(function (root) {
  const none = '–';                       // the one "no value" mark (en dash)
  const num = x => (typeof x === 'number' && isFinite(x));
  const pad2 = n => (n < 10 ? '0' : '') + n;
  const pad3 = n => (n < 10 ? '00' : n < 100 ? '0' : '') + n;
  // every timing figure is rounded ONCE to whole thousandths and then split into minutes and seconds, so the rounding
  // carries: 59.9996 is 1:00.000 (never 0:60.000), 119.9996 is 2:00.000. dash/src/timefmt.cs (TimeFmt) is the same
  // rule in C#; tests/timefmt-test.ps1 runs the same cases through both and fails on hand-rolled time formats elsewhere.
  const msOf = s => Math.round(s * 1000);
  const secMs = ms => Math.floor(ms / 1000) + '.' + pad3(ms % 1000);          // 23412 -> 23.412
  const minMs = ms => { const m = Math.floor(ms / 60000), r = ms - m * 60000; return m + ':' + pad2(Math.floor(r / 1000)) + '.' + pad3(r % 1000); };

  // a lap: the same form as Fmt.time (P2, findings-live-2 item 14: one lap, one format everywhere): 1:33.832, under a minute
  // 58.571 (never 0:58.571); no lap -> none. dash/src/timefmt.cs TimeFmt.Lap follows.
  function lap(s) { return time(s); }
  // +0.123, or -0.123 with the real minus sign (U+2212); zero is plain 0.000; a minute or more +1:02.345
  function delta(s) {
    if (!num(s)) return none;
    const ms = msOf(Math.abs(s));
    if (ms === 0) return '0.000';
    return (s < 0 ? '−' : '+') + (ms >= 60000 ? minMs(ms) : secMs(ms));
  }
  // 720 -> 12 min, 3720 -> 1 h 02, 45 -> 45 s
  function dur(s) {
    if (!num(s) || s < 0) return none;
    if (s < 60) return Math.round(s) + ' s';
    const mins = Math.round(s / 60);
    return mins < 60 ? mins + ' min' : Math.floor(mins / 60) + ' h ' + pad2(mins % 60);
  }
  // ONE CLOCK (audit item 13): every time of day and date on every page is in the PC's own zone. Times reach the pages as
  // UTC instants (iRacing's schedule, .ibt files, irdash), so the browser's local conversion is the only one needed. Windows
  // on the rig is set to New York, where Peter lives; the old fixed New York zone only ever disagreed with the shell's
  // own clock. 24-hour, as the header shows it: Wed 12 Nov, 09:28
  const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  function parts(v) {
    if (v == null || v === '') return null;
    const d = v instanceof Date ? v : new Date(v);
    if (isNaN(d.getTime())) return null;
    return { weekday: DAYS[d.getDay()], day: String(d.getDate()), month: MONTHS[d.getMonth()], year: String(d.getFullYear()),
      hour: pad2(d.getHours()), minute: pad2(d.getMinutes()) };
  }
  // a time of day: 18:15
  function timeOfDay(v) { const p = parts(v); return p ? p.hour + ':' + p.minute : none; }
  // a date: "13 Nov", or long: "Thu 13 Nov"
  function date(v, long) { const p = parts(v); return p ? (long ? p.weekday + ' ' : '') + p.day + ' ' + p.month : none; }
  function when(v) {
    const p = parts(v);
    return p ? p.weekday + ' ' + p.day + ' ' + p.month + ', ' + p.hour + ':' + p.minute : none;
  }
  // Today, 09:28 / Yesterday, 09:28 / Wed 12 Nov, 09:28 (nowV is only for tests)
  function whenRel(v, nowV) {
    const p = parts(v);
    if (!p) return none;
    const now = nowV == null ? Date.now() : new Date(nowV).getTime();
    const n = parts(now), y = parts(now - 86400000), key = q => q.day + q.month + q.year;
    const t = p.hour + ':' + p.minute;
    return key(p) === key(n) ? 'Today, ' + t : key(p) === key(y) ? 'Yesterday, ' + t : when(v);
  }
  // P2 (findings-live-2 item 16): the ONE short form of a drive's time, a label (caps, no comma), always with its time of day:
  // TODAY 20:43 / YESTERDAY 22:50 / SAT 5 DEC 18:15; a day ahead TOMORROW 19:15 (nowV is only for tests)
  function whenShort(v, nowV) {
    const p = parts(v);
    if (!p) return none;
    const now = nowV == null ? Date.now() : new Date(nowV).getTime();
    const key = q => q.day + q.month + q.year, k = key(p), t = p.hour + ':' + p.minute;
    // whole days by the calendar (noon of the day before and after, so a clock change never moves a day)
    const nd = new Date(now), noon = d => parts(new Date(nd.getFullYear(), nd.getMonth(), nd.getDate() + d, 12));
    if (k === key(noon(0))) return 'TODAY ' + t;
    if (k === key(noon(-1))) return 'YESTERDAY ' + t;
    if (k === key(noon(1))) return 'TOMORROW ' + t;
    return (p.weekday + ' ' + p.day + ' ' + p.month + ' ' + t).toUpperCase();
  }
  // order matters: "AI race" before "race"
  function sessionName(type) {
    const t = String(type == null ? '' : type);
    if (/\bai\b/i.test(t)) return 'AI race';
    if (/test/i.test(t)) return 'Test drive';
    if (/qual/i.test(t)) return 'Qualifying';
    if (/prac|warm/i.test(t)) return 'Practice';
    if (/race/i.test(t)) return 'Race';
    return t || 'Session';
  }
  // 1.3 GB / 536 MB
  function size(bytes) {
    if (!num(bytes) || bytes < 0) return none;
    if (bytes >= 1073741824) return (bytes / 1073741824).toFixed(1) + ' GB';
    if (bytes >= 1048576) return Math.round(bytes / 1048576) + ' MB';
    return Math.max(1, Math.round(bytes / 1024)) + ' KB';
  }
  /* ---- the timing standard (docs/rework/1000x/PLAN.md section 1): thousandths everywhere, the real minus sign ---- */
  const MINUS = '−';
  // a gap, interval, relative or delta in thousandths, always signed: +1.234 / −0.842 / +12.407; exactly level is 0.000
  function gap(s) {
    if (!num(s)) return none;
    const ms = msOf(Math.abs(s));
    return ms === 0 ? '0.000' : (s < 0 ? MINUS : '+') + secMs(ms);
  }
  // laps behind: +1L, +2L (under a lap: none)
  function lapsDown(n) { return num(n) && n >= 1 ? '+' + Math.floor(n) + 'L' : none; }
  // a lap or sector time: 1:50.819; under a minute 23.412 (never 0:23.412); unknown none
  function time(s) {
    if (!num(s) || s <= 0) return none;
    const ms = msOf(s);
    return ms < 60000 ? secMs(ms) : minMs(ms);
  }
  // a running lap clock to the tenth, cut (never rounded up): 1:12.4, 8.7 (only the live lap clock has one decimal)
  function lapClock(s) {
    if (!num(s) || s < 0) return none;
    const t = Math.floor(s * 10 + 1e-6), m = Math.floor(t / 600), r = t - m * 600, body = Math.floor(r / 10) + '.' + (r % 10);
    return m ? m + ':' + (r < 100 ? '0' : '') + body : body;
  }
  // a clock in whole seconds, cut: 9:03, 1:02:33
  function clock(s) {
    if (!num(s) || s < 0) return none;
    s = Math.floor(s + 1e-6); const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, x = s % 60;
    return h ? h + ':' + pad2(m) + ':' + pad2(x) : m + ':' + pad2(x);
  }
  // the session clock, always with hours, cut: 0:12:34, 1:00:00, 24:00:00
  function hms(s) {
    if (!num(s) || s < 0) return none;
    s = Math.floor(s + 1e-6); const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, x = s % 60;
    return h + ':' + pad2(m) + ':' + pad2(x);
  }
  // a race's total time in thousandths: 47:12.345, over an hour 1:02:03.456 (rounded once, so 3599.9996 is 1:00:00.000)
  function total(s) {
    if (!num(s) || s <= 0) return none;
    const ms = msOf(s);
    if (ms < 3600000) return minMs(ms);
    const h = Math.floor(ms / 3600000);
    return h + ':' + pad2(Math.floor(ms / 60000) % 60) + ':' + pad2(Math.floor(ms / 1000) % 60) + '.' + pad3(ms % 1000);
  }
  // one decimal (fuel litres, laps of fuel); d decimals when asked
  function fixed(x, d) { return num(x) ? x.toFixed(d == null ? 1 : d) : none; }
  // places gained (+2), lost (−1), held (±0)
  function places(n) { return !num(n) ? none : n > 0 ? '+' + n : n < 0 ? MINUS + (-n) : '±0'; }
  // a car's status chip: PIT (in the pit lane), OUT (out-lap), TOW, OFF (off track), DC (gone); anything else none of them
  const CHIPS = { PIT: 1, OUT: 1, TOW: 1, OFF: 1, DC: 1 };
  function chip(c) { const k = String(c == null ? '' : c).toUpperCase(); return CHIPS[k] ? k : ''; }
  const api = { none: none, lap: lap, delta: delta, dur: dur, when: when, whenRel: whenRel, whenShort: whenShort, timeOfDay: timeOfDay, date: date, sessionName: sessionName, size: size,
    MINUS: MINUS, gap: gap, lapsDown: lapsDown, time: time, lapClock: lapClock, clock: clock, hms: hms, total: total, fixed: fixed, places: places, chip: chip };
  root.Fmt = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})(typeof window !== 'undefined' ? window : globalThis);

// ---- H1 (RACES cards, HOME result tile): a finishing place, places gained, incidents, a whole-number change (iRating). Kept apart
// from the timing helpers above (builder R2 extends those). Unknown is the one "no value" mark, never 0x or P0.
(function (root) {
  const F = root.Fmt, none = F.none;
  const int = x => (typeof x === 'number' && isFinite(x)) ? Math.round(x) : NaN;
  const signed = n => n === 0 ? '0' : (n < 0 ? '−' : '+') + Math.abs(n);       // the real minus sign (U+2212), as Fmt.delta
  // 4, 22 -> P4 of 22; 4 -> P4; 0 or unknown -> –
  F.place = (finish, field) => { const p = int(finish), n = int(field); return p > 0 ? 'P' + p + (n > 0 ? ' of ' + n : '') : none; };
  // (F.gained, places gained from the start, is in the H2 block below: the arrow form, ▲5 ▼3 =)
  // incident points: 2 -> 2x; unknown (null) -> –. W46-B: with the session's limit, 4, 17 -> 4x / 17 (no limit or unknown: 4x)
  F.inc = (n, limit) => { const v = int(n), l = int(limit); return v >= 0 ? v + 'x' + (l > 0 ? ' / ' + l : '') : none; };
  // a whole-number change: 18 -> +18, -7 -> −7; unknown -> –
  F.change = n => { const v = int(n); return isNaN(v) ? none : signed(v); };
})(typeof window !== 'undefined' ? window : globalThis);

// ---- H2 (PLAN 7 decision 12, critique-pages 0.2 / 0.3): one result line everywhere and short names. Kept apart from the timing
// helpers (builder F1) and the H1 block above. Pages draw the parts with their own classes (the kinds below), or the text.
(function (root) {
  const F = root.Fmt, none = F.none;
  const int = x => (typeof x === 'number' && isFinite(x)) ? Math.round(x) : NaN;
  // places gained as an arrow: 5 -> ▲5, -3 -> ▼3, 0 -> = (held); unknown -> –
  F.arrow = n => { const v = int(n); return isNaN(v) ? none : v > 0 ? '▲' + v : v < 0 ? '▼' + (-v) : '='; };
  // places gained from the start (replaces H1's signed form, "0" read as a score): 9 -> 4 is ▲5, 2 -> 5 is ▼3, held is =; unknown -> –
  F.gained = (start, finish) => { const s = int(start), f = int(finish); return s > 0 && f > 0 ? F.arrow(s - f) : none; };
  // One race, one line: P8 /12 ▲4 3x iR EST +18. The parts, each with its kind:
  //   pos (--ink), of (--ink-2), up (--gain) / down (--loss) / same (--ink-3), sof, inc, ir up / ir down / ir.
  // Unknown values are left out; an unknown finish is P– and nothing else about the place. r: { finish, field, start, inc, ir }
  // and, W46-B/C, incLimit (4x / 17), official and sof (SOF 1450 after the place, official races only).
  // W46-B: the iRating change is the community formula's estimate (debrief.cs), never iRacing's own number: iR EST +18, as the
  // progress page's iR EST.
  F.result = r => {
    r = r || {};
    const p = int(r.finish), n = int(r.field), s = int(r.start), parts = [];
    parts.push({ k: 'pos', t: p > 0 ? 'P' + p : 'P' + none });
    // W9-B (findings-pass-7 item 5): started from the back of the grid (the start is the field size: an AI weekend's START skips
    // qualifying) is P11 · FROM P20, not ▲9: the places are mostly the grid, not the driving. Its colour is the result's as before
    // (kind 'up from' / 'same from', so every page's up / same colour and filter still apply); the field is in FROM P20, so no /20.
    if (p > 0 && n > 1 && s === n) parts.push({ k: (s > p ? 'up' : 'same') + ' from', t: '· FROM P' + s });
    else {
      if (p > 0 && n > 0) parts.push({ k: 'of', t: '/' + n });
      if (p > 0 && s > 0) parts.push({ k: s > p ? 'up' : s < p ? 'down' : 'same', t: F.arrow(s - p) });
    }
    const sof = int(r.sof); if (r.official && p > 0 && sof > 0) parts.push({ k: 'sof', t: 'SOF ' + sof });
    const i = int(r.inc); if (r.inc != null && i >= 0) parts.push({ k: 'inc', t: F.inc(i, r.incLimit) });
    const ir = int(r.ir); if (r.ir != null && !isNaN(ir)) parts.push({ k: 'ir' + (ir > 0 ? ' up' : ir < 0 ? ' down' : ''), t: 'iR EST ' + F.change(ir) });
    return parts;
  };
  // W46-C: what kind of race, as the label before the result: OFFICIAL · GR86 CUP (the series when irdash matched one), AI RACE (AI cars
  // in the field), else RACE. r: { official, series, ai } (a library row or REVIEW's result)
  F.raceKind = r => {
    r = r || {};
    if (r.official) return 'OFFICIAL' + (r.series ? ' · ' + String(r.series).toUpperCase() : '');
    return r.ai ? 'AI RACE' : 'RACE';
  };
  F.resultText = r => F.result(r).map(x => x.t).join(' ');
  // Short track names: "Virginia International Raceway" -> Virginia, "Road America" stays, "Sebring International Raceway" -> Sebring.
  // The layout after " - " goes; filler words go from the end (and "Circuit de" style words from the front); a few names the rule
  // cannot reach are listed. Full names stay for REVIEW's top line and RACES' open card.
  // the words that do not name the place: the same set as officialcore.cs TrackFiller (HOME's sameTrack uses it as is), and for
  // short names a few more that only ever trail a name
  const TRACK_FILLER = new Set(('circuit circuito raceway racing race international speedway motorsport motorsports motor park the at of de du des la le' +
    ' and road course full grand prix gp track national ring autodromo autodrome oval layout config short long north south east west club').split(' '));
  const FILLER = new Set([...TRACK_FILLER, 'internazionale', 'street', 'sports', 'car']);
  const KNOWN = { 'michelin raceway road atlanta': 'Road Atlanta', 'road atlanta': 'Road Atlanta', 'weathertech raceway laguna seca': 'Laguna Seca',
    'autodromo nazionale monza': 'Monza', 'circuit de spa-francorchamps': 'Spa', 'mount panorama circuit': 'Bathurst',
    'circuit des 24 heures du mans': 'Le Mans', 'canadian tire motorsport park': 'Mosport', 'mid-ohio sports car course': 'Mid-Ohio',
    'suzuka international racing course': 'Suzuka', 'watkins glen international': 'Watkins Glen', 'nurburgring grand-prix-strecke': 'Nürburgring',
    'nurburgring nordschleife': 'Nordschleife', 'circuit of the americas': 'COTA', 'long beach street circuit': 'Long Beach', 'red bull ring': 'Red Bull Ring',
    'autodromo internazionale enzo e dino ferrari': 'Imola', 'twin ring motegi': 'Motegi', 'hockenheimring baden-wurttemberg': 'Hockenheim' };
  const low = x => String(x).normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
  F.TRACK_FILLER = TRACK_FILLER;
  F.trackShort = name => {
    let s = String(name == null ? '' : name).trim();
    if (!s) return '';
    s = s.split(/\s+[-–]\s+/)[0].trim();
    if (KNOWN[low(s)]) return KNOWN[low(s)];
    const w = s.split(/\s+/);
    // the end: drop filler ("International Raceway"); "Road America" keeps Road (America is not filler, so it is never reached)
    while (w.length > 1 && FILLER.has(low(w[w.length - 1]))) w.pop();
    // the front: "Circuit de", "Autodromo", only while a word that is not filler is left after it; never "Road"
    while (w.length > 1 && FILLER.has(low(w[0])) && low(w[0]) !== 'road' && w.slice(1).some(x => !FILLER.has(low(x)))) w.shift();
    return w.join(' ');
  };
  // Short car names: the brand goes when four letters or more are left ("Toyota GR86" -> GR86), a bracket goes ("(992)")
  const BRANDS = ['Chevrolet', 'Ford', 'Toyota', 'Porsche', 'Ferrari', 'Mercedes-AMG', 'Audi', 'McLaren', 'Lamborghini', 'Aston Martin', 'Acura', 'Cadillac',
    'Dallara', 'Honda', 'Hyundai', 'Global Mazda', 'Mazda', 'Nissan', 'Subaru', 'Volkswagen', 'Lotus', 'Pontiac', 'Radical', 'Renault', 'Ruf', 'Skip Barber',
    'Williams', 'Ligier', 'Kia', 'BMW'];
  F.carShort = name => {
    let s = String(name == null ? '' : name).replace(/\s*\([^)]*\)/g, '').trim();
    for (const b of BRANDS) if (s.toLowerCase().indexOf(b.toLowerCase() + ' ') === 0 && s.length - b.length - 1 >= 4) { s = s.slice(b.length + 1); break; }
    return s;
  };
  // a series without its sponsor: "Porsche Cup by Fanatec" -> Porsche Cup
  F.seriesShort = name => String(name == null ? '' : name).replace(/\s+by\s+.+$/i, '').trim();
})(typeof window !== 'undefined' ? window : globalThis);

// ---- P2 (findings-live-2 items 1 and 7): drives with real data. An abandoned restart (the sim files him last after one lap with no
// lap time) is not a finish: RACES shows DNF · LAP 1, HOME's MY RACES leaves it out. The lap a card shows: the best clean lap, else the
// fastest timed one marked NOT CLEAN (a library row's optional "fastest", irdash after P2), else nothing (the page draws –).
(function (root) {
  const F = root.Fmt;
  const pos = x => typeof x === 'number' && isFinite(x) && x > 0;
  F.abandoned = r => !!r && !!r.isRace && !pos(r.best) && (r.laps || 0) <= 1;
  // W27-B (findings-pass-23 item 7): a race with no data at all (start AND finish both 0, no lap time, at most one lap: a recovered
  // file, a session that never got going) has NO RESULT. DNF is for the real abandoned restart: the sim listed him (a start or a
  // finish place) and the race ended early. A row that does not carry start and finish (review's) is not told apart: still DNF.
  F.noResult = r => !!r && F.abandoned(r) && typeof r.start === 'number' && typeof r.finish === 'number' && !(r.start > 0) && !(r.finish > 0);
  // { s, t, clean } or null when nothing has a time
  F.shownLap = r => {
    if (!r) return null;
    if (pos(r.best)) return { s: r.best, t: F.time(r.best), clean: true };
    if (pos(r.fastest)) return { s: r.fastest, t: F.time(r.fastest), clean: false };
    return null;
  };
})(typeof window !== 'undefined' ? window : globalThis);

// ---- R8 (findings-pass-3 item 6, findings-live-2 item 3): the ONE way to say how long is left, on HOME's countdown and the race
// screen's practice and timed-race clock. "20:14" read as a time of day, so above ten minutes it is whole minutes, cut, with the unit
// (20 MIN: 20:59 is 20; it changes once a minute); from ten minutes down minutes and seconds, cut (4:55, no unit).
// { hero: '20', unit: 'MIN', text: '20 MIN' } / { hero: '4:55', unit: '', text: '4:55' }; unknown or below 0: the dash.
(function (root) {
  const F = root.Fmt, none = F.none;
  const LEFT_MIN_S = 600;
  F.left = s => {
    if (typeof s !== 'number' || !isFinite(s) || s < 0) return { hero: none, unit: '', text: none };
    if (s > LEFT_MIN_S) { const m = String(Math.floor(s / 60 + 1e-9)); return { hero: m, unit: 'MIN', text: m + ' MIN' }; }
    const c = F.clock(s); return { hero: c, unit: '', text: c };
  };
})(typeof window !== 'undefined' ? window : globalThis);
