'use strict';
// One way to write a lap, a gap, a length of time, a date, a session name and a file size, so every page agrees.
// Plain script: window.Fmt (also module.exports; easy to wrap as an ES module later). Pure functions, no DOM.
(function (root) {
  const none = '–';                       // the one "no value" mark (en dash)
  const num = x => (typeof x === 'number' && isFinite(x));
  const pad2 = n => (n < 10 ? '0' : '') + n;

  // 93.832 -> 1:33.832; no lap -> none
  function lap(s) {
    if (!num(s) || s <= 0) return none;
    let m = Math.floor(s / 60), r = Math.round((s - m * 60) * 1000) / 1000;
    if (r >= 60) { m += 1; r = 0; }
    return m + ':' + (r < 10 ? '0' : '') + r.toFixed(3);
  }
  // +0.123, or -0.123 with the real minus sign (U+2212); zero is plain 0.000
  function delta(s) {
    if (!num(s)) return none;
    const a = Math.round(Math.abs(s) * 1000) / 1000;
    if (a === 0) return '0.000';
    return (s < 0 ? '−' : '+') + (a >= 60 ? lap(a) : a.toFixed(3));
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
    const a = Math.round(Math.abs(s) * 1000) / 1000;
    return a === 0 ? '0.000' : (s < 0 ? MINUS : '+') + a.toFixed(3);
  }
  // laps behind: +1L, +2L (under a lap: none)
  function lapsDown(n) { return num(n) && n >= 1 ? '+' + Math.floor(n) + 'L' : none; }
  // a lap or sector time: 1:50.819; under a minute 23.412 (never 0:23.412); unknown none
  function time(s) {
    if (!num(s) || s <= 0) return none;
    const r = Math.round(s * 1000) / 1000;
    return r < 60 ? r.toFixed(3) : lap(r);
  }
  // a running lap clock to the tenth, cut (never rounded up): 1:12.4, 8.7
  function lapClock(s) {
    if (!num(s) || s < 0) return none;
    const t = Math.floor(s * 10 + 1e-6) / 10, m = Math.floor(t / 60), r = t - m * 60;
    return m ? m + ':' + (r < 10 ? '0' : '') + r.toFixed(1) : r.toFixed(1);
  }
  // a clock in whole seconds, cut: 9:03, 1:02:33
  function clock(s) {
    if (!num(s) || s < 0) return none;
    s = Math.floor(s); const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, x = s % 60;
    return h ? h + ':' + pad2(m) + ':' + pad2(x) : m + ':' + pad2(x);
  }
  // one decimal (fuel litres, laps of fuel); d decimals when asked
  function fixed(x, d) { return num(x) ? x.toFixed(d == null ? 1 : d) : none; }
  // places gained (+2), lost (−1), held (±0)
  function places(n) { return !num(n) ? none : n > 0 ? '+' + n : n < 0 ? MINUS + (-n) : '±0'; }
  // a car's status chip: PIT (in the pit lane), OUT (out-lap), TOW, OFF (off track), DC (gone); anything else none of them
  const CHIPS = { PIT: 1, OUT: 1, TOW: 1, OFF: 1, DC: 1 };
  function chip(c) { const k = String(c == null ? '' : c).toUpperCase(); return CHIPS[k] ? k : ''; }
  const api = { none: none, lap: lap, delta: delta, dur: dur, when: when, whenRel: whenRel, timeOfDay: timeOfDay, date: date, sessionName: sessionName, size: size,
    MINUS: MINUS, gap: gap, lapsDown: lapsDown, time: time, lapClock: lapClock, clock: clock, fixed: fixed, places: places, chip: chip };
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
  // places gained from the start: 9 -> 4 is +5, 2 -> 5 is −3; either unknown -> –
  F.gained = (start, finish) => { const s = int(start), f = int(finish); return s > 0 && f > 0 ? signed(s - f) : none; };
  // incident points: 2 -> 2x; unknown (null) -> –
  F.inc = n => { const v = int(n); return v >= 0 ? v + 'x' : none; };
  // a whole-number change: 18 -> +18, -7 -> −7; unknown -> –
  F.change = n => { const v = int(n); return isNaN(v) ? none : signed(v); };
})(typeof window !== 'undefined' ? window : globalThis);
