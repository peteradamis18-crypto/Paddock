/* RIG (W5-1, G2 finesse: docs/rework/1000x/polish/critique-pages.md section 4). A car's warning line and its switches, not a console.
   Three looks, each with one meaning (the control model, decision 9):
     STATUS  label + value (+ a dot), never pressable: the apps, the night check, the AC's mode and fan, the room, LAST RACE, DISK
     SWITCH  one connected pill, pick one of two; the current segment is filled in ink: POWER, AUTO-COOL, START-UP SOUND, YOUTUBE
     ACTION  an outlined button that does something once: the presets, NEXT MIC, PASTE KEY, EMPTY TRASH, TITLES, PC DETAIL; the stepper is an
             action pair around a status ([−] 72°F [+]). Gold only for FIX when something is wrong (the page's one primary).
   Layout (1920 x 992 under the header): the ready band (dot + RIG READY, or the first fault in red + gold FIX); left column: only the
   apps that are wrong (P4: none when all is well), NIGHT CHECK, QUIET PC (only when set up), LAST RACE with PC DETAIL; right
   column, one row of 88 px each with a 240 px label: AC (its status and one CHANGE button), START-UP SOUND, MIC, VOICE, DISK, YOUTUBE. The AC
   button opens the AC's own screen (S1/I14: POWER, TARGET, AUTO-COOL, PRESET there, BACK or Esc back), so the main screen has at
   most 8 tab stops with a key kept (W22-B: TEST MIC is the eighth; PASTE KEY makes 9 while it shows: no key yet; FIX adds one while something is wrong, it is the
   primary, focused first). tests/rig-test.ps1 counts the main view's stops in both states.
   DISK and YOUTUBE moved here from RACES (decision 8): the same /api/library facts and the same /api/do presses RACES used
   (raceempty, ytprivacy, yttemplate). EMPTY TRASH cannot be undone, so it asks once with a differently named key (EMPTY 6 GB · CANCEL).
   A page module for the shell (W3-1): mount(el, ctx), unmount(). Every part comes through ctx.data.on('state'); /perf and /api/library
   are asked at mount and again only when irdash says their list changed (onList 'perf' / 'races') or after a press here. No timers.
   Offline (data.online false): what is on screen greys and nothing is pressed or asked. */
import { hostFrame } from '../lib/host.js';
import { rigCount, docFault, docAsk } from './home.js';          // W9-B: RIG READY 7/7, HOME's own count; W31-A: the Doctor's findings as HOME reads them

const DOT = ' · ';
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const num = x => typeof x === 'number' && isFinite(x);
const up = s => String(s == null ? '' : s).toUpperCase();
// the deck's AC screen order (deck-intro/plugin.html ACMODES / ACFANS); the page shows them, the deck's AC screen cycles them
const MODES = [[2, 'cool', 'Cool'], [1, 'auto', 'Auto'], [3, 'dry', 'Dry'], [5, 'fan', 'Fan only'], [4, 'heat', 'Heat']];
const FANS = [[40, 'low', 'Low'], [60, 'medium', 'Medium'], [80, 'high', 'High'], [102, 'auto', 'Auto']];

// ---------------------------------------------------------------- pure helpers (the test imports them)
const app = (h, id) => ((h && h.apps) || []).find(a => a.id === id) || null;

// the seven rows: { id, name, dot: ok|bad|off|amber, word } (word in irdash's lower case; the page shows it in caps, and only when
// the row is not fine)
export function rows(h) {
  const out = [];
  const ui = app(h, 'ui'), sim = app(h, 'sim');
  const ss = sim ? sim.state : '';
  out.push(ss === 'live' ? { id: 'iracing', name: 'iRacing', dot: 'ok', word: 'in a session' }
    : ss === 'starting' || ss === 'loading' ? { id: 'iracing', name: 'iRacing', dot: 'ok', word: 'starting' }
    : ss === 'stuck' ? { id: 'iracing', name: 'iRacing', dot: 'amber', word: 'stuck loading' }
    : ui && ui.state === 'ok' ? { id: 'iracing', name: 'iRacing', dot: 'ok', word: 'open' }
    : { id: 'iracing', name: 'iRacing', dot: 'off', word: h ? 'closed' : '–' });
  const one = (id, key, name, on, off) => {
    const a = app(h, key);
    if (!h) return { id, name, dot: 'off', word: '–' };
    if (!a) return { id, name, dot: 'off', word: 'not installed' };
    return a.state === 'ok' ? { id, name, dot: 'ok', word: on } : { id, name, dot: 'bad', word: off };
  };
  out.push(one('deck', 'deck', 'Stream Deck', 'running', 'not running'));
  out.push(one('spotter', 'cc', 'Spotter', 'running', 'off'));
  out.push(one('overlays', 'overlays', 'Overlays', 'running', 'off'));
  // G1: the device apps (irdash rigapps.cs): SimHub drives the DF-8 flag lights ("profile" = SimHub up but another flag profile saved),
  // Simucube Tuner the wheel, HaptiConnect the ButtKicker. irdash's own 2-3 words ("why") are the row's word.
  const dev = (id, key, name) => {
    const a = app(h, key), r = one(id, key, name, 'running', 'not running');
    if (a && a.state !== 'ok' && a.why) r.word = a.why;
    return r;
  };
  out.push(dev('flags', 'simhub', 'Flag lights'));
  out.push(dev('wheel', 'wheel', 'Wheel'));
  out.push(dev('sensit', 'sensit', 'Haptics'));
  return out;
}
// the word a row shows: none when it is fine (a green dot says it), "NOT INSTALLED" grey, a fault in caps
export const rowWord = r => r.dot === 'ok' || (r.id === 'iracing' && r.dot === 'off') || r.word === '–' ? '' : up(r.word);

// W10-E (findings-pass-8 item 7): the seven apps named in one row under the title, each with its own dot: ok green, off red, anything
// else (a wrong profile) amber, not installed / not read grey. Words are the short caps names; the dot and the word share the colour.
export const SEVEN = [['ui', 'UI'], ['deck', 'DECK'], ['cc', 'CREWCHIEF'], ['overlays', 'OVERLAYS'], ['simhub', 'LIGHTS'], ['wheel', 'WHEEL'], ['sensit', 'HAPTICS']];
export function seven(h) {
  return SEVEN.map(([id, word]) => {
    const a = app(h, id), s = a ? a.state : '';
    // W12-E: the iRacing UI app is closed while a session loads or runs (sim live, starting or loading): not a fault, no colour
    const sm = app(h, 'sim'), ss = sm ? sm.state : '';
    if (id === 'ui' && (ss === 'live' || ss === 'starting' || ss === 'loading')) return { id, word, tone: 'none' };
    return { id, word, tone: !a ? 'none' : s === 'ok' ? 'ok' : s === 'off' || s === 'down' ? 'bad' : 'amber' };
  });
}

// the ready band: { kind: ready|fault|checking|wait, text, id, fix, more }; labels, not sentences: "STREAM DECK OFF".
// "RIG READY" only when every row that matters for driving is up; the first fault wins (deck, spotter, overlays, flags, wheel,
// ButtKicker), "+1" when there is another. A wrong flag profile has no FIX: the Doctor never changes SimHub's settings.
const DRIVE = ['deck', 'spotter', 'overlays', 'flags', 'wheel', 'sensit'];
export function ready(h, doctor) {
  if (doctor && doctor.running) return { kind: 'checking', text: 'CHECKING' };
  if (!h || !h.apps) return { kind: 'wait', text: 'READING' };
  const all = rows(h), bad = DRIVE.map(id => all.find(r => r.id === id)).filter(r => r && r.dot === 'bad');
  // W9-B (findings-pass-7 item 9): RIG READY 7/7 like HOME, from the same count (home.js rigCount). HOME only ever shows it full (the
  // iRacing UI closed is RIG OFF there, any app down is its fault), so a part count (the UI closed: 4/5) is left off here too
  if (!bad.length) {
    const m = {}; h.apps.forEach(a => { if (a && a.id) m[a.id] = a; });
    const n = rigCount(m), p = n.split('/');
    // W31-A: the Doctor's first finding that is not ok is the fault (warn amber, bad red), in HOME's labels; a help-me (ask) has no FIX
    const ask = docAsk(doctor);
    if (ask) return { kind: 'fault', text: ask, id: 'ask', fix: false, tone: 'bad', more: 0 };
    const df = docFault(doctor);
    if (df) return { kind: 'fault', text: df.label, id: df.id, fix: df.fix, tone: df.tone, more: df.more };
    return { kind: 'ready', text: 'RIG READY', count: n && p[0] === p[1] ? 'APPS ' + n : '' };
  }
  const b = bad[0], a = app(h, b.id === 'flags' ? 'simhub' : b.id === 'spotter' ? 'cc' : b.id);
  const word = b.word === 'not running' ? 'OFF' : up(b.word);
  return { kind: 'fault', text: up(b.name) + ' ' + word, id: b.id, fix: !(a && a.state === 'profile'), more: bad.length - 1 };
}

// the night check (nightlyrules.cs: {at, time, ok, found, fixed, names, skipped, failed}): { value, tone, names } or null.
// An older irdash sends only {at, text, ok}: the same fields are read from its line.
export function night(n, nowMs) {
  if (!n || !(n.at || n.text || n.time)) return null;
  let t = n.time || (/T(\d\d:\d\d)/.exec(n.at || '') || [])[1] || '';
  // W31-A: a run older than 30 h shows its day (THU 03:00) in amber: a 3-day-old OK must not look fresh
  const ran = Date.parse(n.at || ''), now = typeof nowMs === 'number' ? nowMs : Date.now();
  const old = isFinite(ran) && now - ran > 30 * 3600e3;
  if (old && t) t = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'][new Date(ran).getDay()] + ' ' + t;
  let found = n.found, fixed = n.fixed, names = n.names, skipped = n.skipped, failed = n.failed;
  if (!num(found)) {
    const body = String(n.text || '').replace(/^Rig check(\s+\d\d:\d\d)?:\s*/, ''), m = /^(\d+) things?:\s*(.*)$/.exec(body);
    found = m ? +m[1] : 0; fixed = 0; names = m ? m[2].split(',').map(s => s.trim()).filter(Boolean) : [];
    skipped = /^skipped/.test(body); failed = /^did not finish/.test(body);
  }
  const at = t ? t + DOT : '';
  // P2 (findings-live-2 item 20): the time is a fact (--ink), only the word carries the state colour: { time, word } beside value
  const v = (word, tone, nm) => ({ value: at + word, time: t, old: old, word: word, tone: tone, names: nm || '' });
  if (n.ok) return v('OK', 'ok');
  if (skipped) return v('SKIPPED', 'off');
  if (failed) return v('NOT DONE', 'bad');
  const nm = (names || []).slice(0, 3).map(up).join(DOT);
  if (found > 0 && fixed >= found) return v(found + ' FIXED', 'amber', nm);
  if (found > 0) return v(found + ' FOUND', 'bad', nm);
  return v('NOT OK', 'bad');
}

// where on the lap a fraction is, in the black box's words (blackbox.cs Place, without the corner list)
export function place(pct) {
  if (!num(pct) || pct < 0) return '';
  if (pct >= 0.97 || pct <= 0.03) return 'start/finish';
  return Math.round(pct * 100) + ' % round the lap';
}
// the verdict as labels and numbers (no sentence): { word, tone, detail, cause } or null
//   a freeze  -> FROZE 4 S (loss) · LAP 9 · START/FINISH (+ LIKELY: COACH DAVE DELTA when the black box named a cause)
//   else      -> SMOOTH (gain) / NEAR LIMIT, GPU LIMIT, CPU LIMIT, HELD LIMIT (amber) · GPU 50%  CPU 37%
export function verdict(l) {
  if (!l) return null;
  const pc = (w, x) => num(x) ? w + ' ' + Math.round(x) + '%' : '';
  const f = l.freeze;
  if (f && num(f.secs) && f.secs > 0) {
    const p = place(f.pct);
    const detail = [num(f.lap) ? 'LAP ' + Math.round(f.lap) : '', p === 'start/finish' ? 'START/FINISH' : ''].filter(Boolean).join(DOT);
    // blackbox.cs Sentence ends "Likely cause: Coach Dave Delta (3× its usual CPU)." -> the name only
    const m = /Likely cause:\s*([^(.]+)/.exec(l.text || '');
    return { word: 'FROZE ' + Math.max(1, Math.round(f.secs)) + ' S', tone: 'bad', detail, cause: m ? 'LIKELY: ' + up(m[1].trim().replace(/^the /, '')) : '' };
  }
  const v = l.verdict, both = num(l.gpu) && num(l.cpu);
  const word = v === 'held' ? 'HELD LIMIT' : v === 'gpu' ? 'GPU LIMIT' : v === 'cpu' ? 'CPU LIMIT'
    : both ? (l.gpu < 70 && l.cpu < 70 ? 'SMOOTH' : 'NEAR LIMIT') : v === 'smooth' || /smooth/i.test(l.text || '') ? 'SMOOTH' : '';
  if (!word) return null;
  const detail = [v === 'cpu' ? '' : pc('GPU', l.gpu), v === 'gpu' ? '' : pc('CPU', l.cpu), num(l.dip) && l.dip >= 10 ? pc('DIPS', l.dip) : ''].filter(Boolean).join('  ');
  return { word, tone: word === 'SMOOTH' ? 'ok' : 'amber', detail, cause: '' };
}
// short track names: the shared one when format.js has it (H2), else the long filler words dropped ("Virginia International Raceway" -> "Virginia")
const FILL = new Set('circuit circuito raceway international speedway motorsport motorsports park autodromo autodrome'.split(' '));
export function trackShort(name) {
  const F = typeof window !== 'undefined' && window.Fmt;
  if (F && typeof F.trackShort === 'function') { try { const s = F.trackShort(name); if (s) return s; } catch (e) { } }
  const w = String(name || '').split(/\s+/).filter(x => x && !FILL.has(x.toLowerCase()));
  return w.length ? w.join(' ') : String(name || '');
}
// LAST RACE: { kind: wait|none|processing|race, where, avg, low, verdict }
export function lastRace(perf) {
  if (!perf) return { kind: 'wait' };
  if (perf.summary && /still being processed/i.test(perf.summary)) return { kind: 'processing' };
  const l = perf.last;
  if (!l || !num(l.avg)) return { kind: 'none' };
  // P2 (item 16): a drive reference carries its time, in the one short form (TODAY 20:54 / SAT 5 DEC 18:15)
  const d = num(l.ts) ? (window.Fmt.whenShort ? window.Fmt.whenShort(l.ts) : window.Fmt.date(l.ts)) : '';
  return { kind: 'race', where: up([trackShort(l.track), d].filter(Boolean).join(DOT)), avg: Math.round(l.avg), low: num(l.worst) ? Math.round(l.worst) : null, verdict: verdict(l), recent: recent(perf.recent) };
}
// W11-D (findings-pass-9 item 8): LAST 5 RACES 108 · 76, the same two figures averaged over the last five races the reports hold, up to
// and with LAST RACE (irdash's /perf "recent" {n, avg, low}, PerfJson.Recent). Fewer: LAST 3 RACES; one: LAST RACE says it already;
// none (or an older irdash): no line. { label, avg, low } or null
export function recent(r) {
  if (!r || !num(r.n) || r.n < 2 || !num(r.avg)) return null;
  return { label: 'LAST ' + r.n, avg: Math.round(r.avg), low: num(r.low) ? Math.round(r.low) : null };
}

// QUIET PC: null when not set up (absent or setup:false); else { on, items: [{ id, name, dot, word }] }. irdash switches it by
// itself when a session starts and ends (quietpc.cs: "nothing to press"), so it is a STATUS, never a switch.
export function quiet(q) {
  if (!q || !q.setup) return null;
  return {
    on: !!q.on,
    items: (q.items || []).map(i => {
      const quietNow = i.state === 'paused' || (i.id === 'simprio' && i.state === 'on');
      const dot = quietNow ? 'ok' : q.on && i.state === 'running' ? 'amber' : 'off';
      return { id: i.id, name: i.name || i.id, dot, word: dot === 'amber' ? 'RUNNING' : '' };
    }),
  };
}

// W13-V1 the VOICE row: irdash's word (OPENAI, GEMINI, KEY NEEDED, OFF); KEY NEEDED amber (a wait for the lead, not a fault), OFF dim,
// an older irdash without the word the one dash
export function voiceText(s) {
  const w = s && typeof s.voice === 'string' && s.voice ? s.voice.toUpperCase() : '';
  if (!w) return { word: '–', tone: ' off' };
  return { word: w, tone: w === 'KEY NEEDED' ? ' amber' : w === 'OFF' ? ' off' : '' };
}
// W14-B PASTE KEY: only while irdash says KEY NEEDED (no key in irdash.ini, none in dash\voice.key); gone once a key is kept
export function pasteKeyShown(s) { return voiceText(s).word === 'KEY NEEDED' && !(s && s.voiceKeyFile === true); }
// W25-C: what he can say, dim beside the word; the track keeps its own case (the others are labels in caps), never spoken
export function sayText(s) {
  const t = s && typeof s.voiceTrack === 'string' ? s.voiceTrack.trim() : '';
  return 'SAY · GET OUT · VOLUME UP' + (t ? ' · PRACTICE AT ' + t : '');
}
// W38-A: the same line in whole parts, longest first; the row picks the longest that fits (fitSay), never a cut word
export function sayForms(s) {
  const f = [sayText(s)], t = s && typeof s.voiceTrack === 'string' ? s.voiceTrack.trim() : '';
  if (t) f.push('SAY · GET OUT · VOLUME UP');
  f.push('SAY · GET OUT');
  return f;
}
// W34-C the PHONE row: the address the phone app uses now and how many phones are paired (192.168.7.13 · 2 PAIRED); OFF until
// tools\phone-allow.cmd ran; NO HOME WI-FI when allowed but no home adapter has an address; an older irdash the one dash
export function phoneText(s) {
  const p = s && s.phone;
  if (!p || typeof p !== 'object') return { word: '–', tone: ' off' };
  if (!p.allowed) return { word: 'OFF', tone: ' off' };
  if (!p.ip) return { word: 'NO HOME WI-FI', tone: ' amber' };
  return { word: p.ip + DOT + (Number(p.paired) || 0) + ' PAIRED', tone: '' };
}
export const KEY_WORD_MS = 6000;          // NO KEY ON CLIPBOARD stays this long
// the mic: { name, isDefault, missing } (Windows' default is the word DEFAULT after the name, never a dot: one symbol, one meaning)
export function micText(s) {
  if (!s) return { name: '–', isDefault: false, missing: false };
  // W31-A: Windows lists no microphone at all: NO MIC in red, not the word DEFAULT (TEST MIC is greyed)
  if (Array.isArray(s.mics) && !s.mics.length) return { name: 'NO MIC', isDefault: false, missing: false, none: true };
  const mics = s.mics || [];
  if (!s.mic) { const d = mics.find(m => m.default); return { name: d ? micShort(d.name) : 'Windows', isDefault: true, missing: false }; }
  return { name: micShort(s.mic), isDefault: false, missing: !mics.some(m => String(m.name).toLowerCase() === String(s.mic).toLowerCase()) };
}
// P2 (findings-live-2 item 10): Windows' device name made short enough for the row: "Headset (Peter's AirPods Max Hands-Free)" ->
// "AirPods Max". A leading Headset / Microphone / Speakers goes, the brackets open up, an owner's "Peter's" and a trailing Hands-Free go;
// at most 24 characters, cut at a word. Only what is shown: NEXT MIC and irdash still use the full name.
export const MIC_MAX = 24;
export function micShort(name) {
  const full = String(name == null ? '' : name).trim();
  let s = full.replace(/^(headset|headphones|microphone|mic|speakers?)\b\s*/i, '').replace(/[()[\]]/g, ' ')
    .replace(/(^|\s)[A-Z][\w.-]*['’]s\s+/g, ' ').replace(/\s*\bhands[- ]?free\b\s*/ig, ' ').replace(/\s+/g, ' ').trim();
  if (!s) s = full;
  if (s.length <= MIC_MAX) return s;
  const cut = s.slice(0, MIC_MAX + 1), sp = cut.lastIndexOf(' ');
  return (sp >= 8 ? cut.slice(0, sp) : s.slice(0, MIC_MAX)).trim();
}
// DISK from /api/library's storage: { value, low, trashGb } or null
export function disk(st) {
  if (!st || !num(st.freeGb)) return null;
  const tr = num(st.trashGb) ? Math.round(st.trashGb) : 0;
  return { value: Math.round(st.freeGb) + ' GB FREE' + (tr >= 1 ? DOT + tr + ' GB TRASH' : ''), low: !!st.lowSpace, trashGb: tr };
}
export const nextMode = m => { const i = MODES.findIndex(x => x[0] === m); return MODES[(i + 1) % MODES.length][1]; };
export const nextFan = f => { const i = FANS.findIndex(x => x[0] === f); return FANS[(i + 1) % FANS.length][1]; };
// P3 (findings-pass-3 item 12): which preset the AC is on now, or '' (irdash's ac.cs: MAX COOL = cool 18 °C / 64 °F fan high,
// COMFORT = cool 22.5 °C / 72 °F fan auto, QUIET = cool 22.5 °C fan low); a degree either way (the unit's own rounding)
export function acPreset(a) {
  if (!a || !a.on || a.mode !== 2) return '';
  const f = num(a.target_f) ? a.target_f : num(a.target_c) ? a.target_c * 9 / 5 + 32 : NaN;
  if (!num(f)) return '';
  if (Math.abs(f - 64.4) <= 1.5 && a.fan === 80) return 'max';
  if (Math.abs(f - 72.5) <= 1.5 && a.fan === 102) return 'comfort';
  if (Math.abs(f - 72.5) <= 1.5 && a.fan === 40) return 'quiet';
  return '';
}
const modeWord = m =>(MODES.find(x => x[0] === m) || [0, '', '–'])[2];
const fanWord = f => (FANS.find(x => x[0] === f) || [0, '', '–'])[2];

// ---------------------------------------------------------------- the three looks
const dotI = tone => '<i class="dot ' + tone + '"></i>';
// SWITCH: one connected pill; segs = [[label, c, a, current]]. A press on the current segment sends nothing. One stop for the keys
// (the current segment; the first when none is known), the arrows pick the other side: an ARIA radio group.
const sw = (name, segs, off) => '<div class="sw" role="radiogroup" aria-label="' + esc(name) + '">' + segs.map(([label, c, a, cur], i) =>
  '<button type="button" role="radio" class="seg' + (cur ? ' on' : '') + '" aria-checked="' + (cur ? 'true' : 'false') + '"' + (cur ? ' data-cur="1"' : '') +
  ' tabindex="' + (cur || (i === 0 && !segs.some(s => s[3])) ? '0' : '-1') + '"' +
  ' data-c="' + c + '"' + (a ? ' data-a="' + esc(a) + '"' : '') + (off ? ' disabled' : '') + '>' + esc(label) + '</button>').join('') + '</div>';
// ACTION: an outlined button; act = a page-only step (no command), c/a = an /api/do press
const act = (label, o) => '<button type="button" class="btn act' + (o.cls ? ' ' + o.cls : '') + '"' + (o.c ? ' data-c="' + o.c + '"' : '') +
  (o.a != null && o.a !== '' ? ' data-a="' + esc(o.a) + '"' : '') + (o.act ? ' data-act="' + o.act + '"' : '') + (o.n != null ? ' data-n="' + o.n + '"' : '') +
  (o.off ? ' disabled' : '') + '>' + label + '</button>';
// one settings row: label column + what it holds
const setRow = (id, label, inner) => '<div class="rg-set" data-row="' + id + '"><span class="k">' + esc(label) + '</span><div class="v">' + inner + '</div></div>';

// ---------------------------------------------------------------- the page
const R = {
  el: null, ctx: null, offs: [], frame: null, st: {}, perf: null, perfFailed: false, lib: null, libFailed: false, gen: 0, libGen: 0, stale: false,
  answer: { ac: '', sw: '', disk: '', yt: '', key: null, fix: null }, inFlight: {}, confirm: false, view: 'main', fixId: '',

  $(c) { return R.el ? R.el.querySelector(c) : null; },

  mount(el, ctx) {
    R.el = el; R.ctx = ctx; R.offs = []; R.st = {}; R.perf = null; R.perfFailed = false; R.lib = null; R.libFailed = false;
    R.answer = { ac: '', sw: '', disk: '', yt: '', key: null, fix: null }; R.inFlight = {}; R.confirm = false; R.view = 'main';
    if ((ctx.opts || {}).screen === 'more') { R.frame = hostFrame(el, '../v2/perf.html?embed=1', 'Performance'); return; }
    if (!document.querySelector('link[data-page="rig"]')) {
      const l = document.createElement('link'); l.rel = 'stylesheet'; l.href = new URL('./rig.css', import.meta.url).href; l.dataset.page = 'rig';
      document.head.appendChild(l);
    }
    el.innerHTML = '<div class="rig">' +
      '<section class="rg-ready"><i class="dot off"></i><p class="say"></p><span class="also"></span><span class="fixsay" hidden></span><button type="button" class="btn gold fix" hidden>FIX</button></section>' +
      '<section class="rg-seven"></section>' +
      '<div class="rg-main"><div class="rg-left"><section class="rg-rows"></section><section class="rg-night" hidden></section>' +
      '<section class="rg-quiet" hidden></section><section class="rg-last"></section></div>' +
      '<div class="rg-right"><section class="rg-acrow"></section><section class="rg-sw"></section><section class="rg-disk"></section><section class="rg-yt"></section></div></div>' +
      // P3 (findings-pass-3 item 12): the AC screen's title row is AC, its status, and BACK at the row's right margin (RIG READY goes)
      '<section class="rg-acview" hidden><div class="thead"><span class="ttl">AC</span><span class="acst"></span>' + act('BACK', { act: 'back' }) + '</div><section class="rg-ac"></section></section>' +
      '<section class="rg-titles" hidden></section></div>';
    // the AC and TITLES screens use Esc themselves: back to RIG's main screen (the shell's Esc goes HOME only from there)
    R.onKey = e => { if (e.key === 'Escape' && !e.defaultPrevented && R.el && R.view !== 'main') { e.preventDefault(); R.back(); } };
    document.addEventListener('keydown', R.onKey);
    R.$('.fix').addEventListener('click', () => R.fix());
    // one listener for every other press: a command (data-c) or a page step (data-act)
    R.$('.rig').addEventListener('click', e => {
      const b = e.target.closest('button'); if (!b || b.classList.contains('fix')) return;
      if (b.dataset.act) R.step(b); else if (b.dataset.c) R.press(b);
    });
    // a switch is one stop for the keys: the arrows pick the other side (the ARIA radio group)
    R.$('.rig').addEventListener('keydown', e => {
      const b = e.target.closest && e.target.closest('.sw .seg'); if (!b || !/^Arrow(Left|Right|Up|Down)$/.test(e.key)) return;
      // the next segment (Right / Down) or the one before (Left / Up), round the ends: two sides or the three presets alike
      const segs = [...b.parentNode.children], i = segs.indexOf(b), step = /Right|Down/.test(e.key) ? 1 : -1;
      const other = segs[(i + step + segs.length) % segs.length]; if (other && other !== b && !other.disabled) { e.preventDefault(); other.focus(); R.press(other); }
    });
    const d = ctx.data;
    R.stale = d.online === false;
    R.offs.push(d.on('state', (st, ch) => R.take(st, ch)));
    R.offs.push(d.on('online', on => { R.stale = !on; if (on) { if (!R.perf || R.perfFailed) R.loadPerf(); if (!R.lib || R.libFailed) R.loadLib(); } R.drawAll(); }));
    R.offs.push(d.onList('perf', () => R.loadPerf()));
    R.offs.push(d.onList('races', () => R.loadLib()));
    if (!R.stale) { R.loadPerf(); R.loadLib(); }
    R.onSize = () => R.fitNow(); window.addEventListener('resize', R.onSize);      // W38-A: a new width picks the form again
    R.drawAll();
  },

  unmount() {
    R.gen++; R.libGen++;
    if (R.onKey) { document.removeEventListener('keydown', R.onKey); R.onKey = null; }
    if (R.onSize) { window.removeEventListener('resize', R.onSize); R.onSize = null; }
    R.offs.forEach(f => { try { if (typeof f === 'function') f(); } catch (e) { } }); R.offs = [];
    R.el = null; R.ctx = null; R.frame = null;
  },

  take(st, ch) {
    if (!R.el || !st) return;
    let any = false;
    for (const k of ['health', 'doctor', 'rig', 'quiet', 'nightly', 'ac', 'settings']) if (!ch || ch[k]) { R.st[k] = st[k]; any = true; }
    if (ch && ch.ac && st.ac && st.ac.busy) R.answer.ac = '';      // the AC has the press: from now on its own state says what it does
    if (any) R.drawAll();
  },

  async loadPerf() {
    const gen = ++R.gen;
    let j = null;
    try { j = await R.ctx.data.json('/perf', 0); } catch (e) { j = null; }
    if (gen !== R.gen || !R.el) return;
    if (j) { R.perf = j; R.perfFailed = false; } else R.perfFailed = true;
    R.drawLast();
  },
  // DISK and YOUTUBE read what RACES reads: /api/library's storage, youtube and titles
  async loadLib() {
    const gen = ++R.libGen;
    let j = null;
    try { j = await R.ctx.data.json('/api/library', 0); } catch (e) { j = null; }
    if (gen !== R.libGen || !R.el) return;
    if (j) { R.lib = j; R.libFailed = false; } else R.libFailed = true;
    R.drawDisk(); R.drawYt(); R.drawTitles(); R.greyIfStale();
  },

  sessionOn() { const r = R.st.rig || {}; return !!(r.driving || r.sessionOn); },
  greyIfStale() { if (R.stale && R.el) R.el.querySelectorAll('.rig button').forEach(b => { b.disabled = true; }); },

  drawAll() {
    if (!R.$('.rig')) return;
    R.$('.rig').classList.toggle('stale', R.stale);
    R.drawReady(); R.drawSeven(); R.drawRows(); R.drawNight(); R.drawQuiet(); R.drawLast(); R.drawAc(); R.drawSw(); R.drawDisk(); R.drawYt(); R.drawView();
    R.greyIfStale();
  },

  drawReady() {
    const r = ready(R.st.health, R.st.doctor), box = R.$('.rg-ready'), b = R.$('.fix'), warn = r.tone === 'warn';
    box.className = 'rg-ready ' + r.kind + (warn ? ' warn' : ''); box.dataset.fault = r.id || '';
    box.querySelector('.dot').className = 'dot ' + (r.kind === 'ready' ? 'ok' : r.kind === 'fault' ? (warn ? 'amber' : 'bad') : 'off');
    R.$('.rg-ready .say').textContent = r.text;
    R.$('.rg-ready .also').textContent = r.more ? '+' + r.more : r.count || '';
    b.hidden = r.kind !== 'fault' || r.fix === false;
    const why = R.sessionOn() ? 'NOT WHILE DRIVING' : '';      // the Doctor refuses for the whole session (doctor.cs Run)
    // W31-A: irdash's answer to the FIX press (its own say: FIXING, CHECKING, NOT FIXED, WAITING · PC IN USE) beside the button for 6 s
    // (the CSS clock hides it on time: rig.js has no timer); R.fixId is the item the press was for (fix() below)
    R.fixId = r.kind === 'fault' ? ({ deck: 'streamdeck', spotter: 'crewchief', flags: 'simhub', overlays: 'overlays_running' }[r.id] || r.id) : '';
    const fs = R.$('.rg-ready .fixsay'), fa = R.answer.fix, fage = fa ? Date.now() - fa.at : 1e9;
    fs.hidden = !(fa && fage < 6000 && r.kind === 'fault'); fs.textContent = fs.hidden ? '' : fa.word;
    b.textContent = why || 'FIX';
    b.disabled = !!why || R.stale || !!R.inFlight.fix;
    b.classList.toggle('gold', !b.disabled);                    // gold is "press this one": a key that cannot be pressed is not gold
  },

  drawSeven() {
    const box = R.$('.rg-seven'); if (!box) return;
    box.innerHTML = seven(R.st.health).map(s => '<span class="sv ' + s.tone + '" data-id="' + s.id + '">' + dotI(s.tone) + esc(s.word) + '</span>').join('');
  },

  // P4 (findings-pass-4 item 14): only what is wrong under RIG READY (a fault red, a stuck iRacing amber); all well = no rows at all
  // (seven green dots said RIG READY seven more times)
  drawRows() {
    const bad = rows(R.st.health).filter(r => r.dot === 'bad' || r.dot === 'amber'), box = R.$('.rg-rows');
    box.hidden = !bad.length;
    box.innerHTML = bad.map(r => {
      const w = rowWord(r);
      return '<div class="rg-row ' + r.dot + '" data-id="' + r.id + '">' + dotI(r.dot) + '<span class="nm">' + esc(up(r.name)) + '</span>' +
        (w ? '<span class="wd ' + r.dot + '">' + esc(w) + '</span>' : '') + '</div>';
    }).join('');
  },

  drawNight() {
    const v = night(R.st.nightly), box = R.$('.rg-night');
    box.hidden = !v;
    // P2 (item 20): 03:00 in --ink, the word (OK) in its state colour, no dot: the word says it, colour only on the word
    box.innerHTML = v ? '<span class="k">NIGHT CHECK</span><span class="val">' + (v.time ? '<span class="tm' + (v.old ? ' amber' : '') + '">' + esc(v.time) + '</span> <span class="sep">' + DOT.trim() + '</span> ' : '') +
      '<span class="w ' + v.tone + '">' + esc(v.word) + '</span></span>' +
      (v.names ? '<span class="names">' + esc(v.names) + '</span>' : '') : '';
  },

  drawQuiet() {
    const v = quiet(R.st.quiet), box = R.$('.rg-quiet');
    box.hidden = !v;                                    // not set up: nothing at all (the setup is a one-click file, rule 5)
    if (!v) { box.innerHTML = ''; return; }
    box.innerHTML = '<div class="qhead"><span class="k">QUIET PC</span>' + dotI(v.on ? 'ok' : 'off') + '<span class="val">' + (v.on ? 'ON' : 'OFF') + '</span></div>' +
      '<div class="items">' + v.items.map(i => '<span class="it" data-id="' + esc(i.id) + '">' + dotI(i.dot) + esc(up(i.name)) + (i.word ? ' <em>' + i.word + '</em>' : '') + '</span>').join('') + '</div>';
  },

  drawLast() {
    const box = R.$('.rg-last'); if (!box) return;
    const v = lastRace(R.perf);
    let h = '<p class="k">LAST RACE' + (v.where ? '<span class="where">' + esc(v.where) + '</span>' : '') + '</p>';
    if (v.kind === 'wait') h += '<p class="line">' + (R.stale ? '–' : R.perfFailed ? 'NOT READ' : 'READING') + '</p>';
    else if (v.kind === 'processing') h += '<p class="line">READING</p>';
    else if (v.kind === 'none') h += '<p class="line">NO RACE YET</p>';
    else {
      const rc = v.recent;
      h += '<div class="nums"><div class="n avg"><b>' + v.avg + '</b><span>AVG FPS</span></div>' +
        '<div class="n low"><b>' + (v.low == null ? '–' : v.low) + '</b><span>LOW FPS</span></div>' +
        (rc ? '<b class="l5 avg">' + rc.avg + '</b><span class="l5w"><b class="l5 low">' + (rc.low == null ? '–' : rc.low) + '</b><span class="l5k">' + rc.label + '</span></span>' : '') + '</div>';
      if (v.verdict) h += '<p class="verdict"><span class="word ' + v.verdict.tone + '">' + esc(v.verdict.word) + '</span>' +
        (v.verdict.detail ? '<span class="detail">' + esc(v.verdict.detail) + '</span>' : '') + '</p>' +
        (v.verdict.cause ? '<p class="cause">' + esc(v.verdict.cause) + '</p>' : '');
    }
    box.innerHTML = h + '<div class="foot">' + act('PC DETAIL', { act: 'more', cls: 'more', off: R.stale }) + '</div>';
  },

  // S1/I14: the AC's controls are their own screen (seven targets of their own), reached by the one AC button on RIG's main screen,
  // which shows only the AC's status: RIG keeps at most 7 tab stops (ergonomics.md rule 24)
  drawAc() {
    const a = R.st.ac, box = R.$('.rg-ac'), row = R.$('.rg-acrow');
    if (!a || !a.connected || !a.read) {
      const w = !a || !a.connected ? 'NOT CONNECTED' : 'READING';
      row.innerHTML = setRow('ac', 'AC', '<span class="val off">' + w + '</span>');
      box.innerHTML = ''; R.acStatus(w, ' off');
      if (R.view === 'ac' && w === 'NOT CONNECTED') { R.view = 'main'; R.drawView(); }
      return;
    }
    const status = a.busy ? 'SENDING' : R.answer.ac || (a.on ? up(modeWord(a.mode)) + DOT + 'FAN ' + up(fanWord(a.fan)) : 'OFF');
    const tone = a.busy || !R.answer.ac ? '' : R.answer.ac === 'SENT' ? '' : ' bad';
    row.innerHTML = setRow('ac', 'AC', '<span class="val' + tone + '">' + esc(status) + '</span>' + act('CHANGE', { act: 'ac', cls: 'acopen' }));     // P4 (findings-pass-4 item 14): the button says what it does
    R.acStatus(status, tone);
    const pre = acPreset(a);
    box.innerHTML =
      setRow('power', 'POWER', sw('POWER', [['ON', 'acpower', '', !!a.on], ['OFF', 'acpower', '', !a.on]])) +
      setRow('target', 'TARGET', act('−', { c: 'actemp', a: '-1', cls: 'pm' }) + '<b class="temp">' + (num(a.target_f) ? a.target_f + '°F' : '–') + '</b>' +
        act('+', { c: 'actemp', a: '+1', cls: 'pm' }) + '<span class="room">ROOM ' + (num(a.room_f) ? a.room_f + '°F' : '–') + '</span>') +
      setRow('auto', 'AUTO-COOL', sw('AUTO-COOL', [['ON', 'acauto', '', !!a.auto], ['OFF', 'acauto', '', !a.auto]])) +
      // P3 (item 12): the preset the AC is on drawn selected (the SWITCH look), or none
      setRow('preset', 'PRESET', sw('PRESET', [['MAX COOL', 'acpreset', 'max', pre === 'max'], ['COMFORT', 'acpreset', 'comfort', pre === 'comfort'], ['QUIET', 'acpreset', 'quiet', pre === 'quiet']]));
  },
  // the AC screen's title row: AC, then its status (COOL · FAN AUTO, OFF, SENDING, NOT CONNECTED) once
  acStatus(text, tone) { const s = R.$('.rg-acview .acst'); if (s) { s.className = 'acst val' + (tone || ''); s.textContent = text; } },

  drawSw() {
    const s = R.st.settings, box = R.$('.rg-sw'), snd = s ? s.startupSound !== false : null, mic = micText(s);
    box.innerHTML =
      setRow('sound', 'START-UP SOUND', sw('START-UP SOUND', [['ON', 'startupsound', 'on', snd === true], ['OFF', 'startupsound', 'off', snd === false]], !s) +
        (R.answer.sw ? '<span class="val bad">' + esc(R.answer.sw) + '</span>' : '')) +
      setRow('mic', 'MIC', '<span class="mic' + (mic.none ? ' none' : '') + '">' + esc(mic.name) + '</span>' + (mic.isDefault ? '<span class="tag status-chip">DEFAULT</span>' : '') +
        (mic.missing ? '<span class="tag status-chip c-bad bad">NOT PLUGGED IN</span>' : '') + act('NEXT MIC', { c: 'mic', a: 'next', off: !s }) + R.testMicBits(s)) +
      // W13-V1: TALK's row, a status: which model answers, or why it cannot; W14-B: PASTE KEY while the word is KEY NEEDED
      setRow('voice', 'VOICE', R.voiceRow(s)) +
      // W34-C: where the phone finds the PC (after a new DHCP address this is the one to scan again), a status, no button
      setRow('phone', 'PHONE', '<span class="val' + phoneText(s).tone + '">' + esc(phoneText(s).word) + '</span>');
    R.fitSay();
  },
  // W38-B: the SAY line drops its tail in whole parts until it fits, hides when even SAY · GET OUT does not.
  // W38-A measured in the same task that wrote the row: before the web fonts loaded (the fallback font is narrower, so the
  // long form "fit" and the real font then cut it) and before the row had a layout (0 <= 0 "fits"). Now it also measures
  // after document.fonts.ready and one frame; every draw of the row and every resize measures again.
  fitSay() {
    if (!R.$('.rg-sw .say')) return;
    R.fitNow();
    if (R.fitWait && Date.now() - R.fitWait < 3000) return;      // W42-A: a frame that never came (a hidden tab) frees the wait after 3 s, no timer
    R.fitWait = Date.now();
    const again = () => { R.fitWait = 0; if (R.el) R.fitNow(); };
    const frame = () => { if (typeof requestAnimationFrame === 'function') requestAnimationFrame(again); else again(); };
    const fr = typeof document !== 'undefined' && document.fonts && document.fonts.ready;
    if (fr && fr.then) fr.then(frame, frame); else frame();
  },
  fitNow() {
    const el = R.$('.rg-sw .say'); if (!el) return;
    const row = el.closest('.rg-set') || el.parentNode, forms = sayForms(R.st.settings);
    el.hidden = false; el.textContent = forms[0];      // un-hide first: a hidden span has no layout to measure
    if (!el.offsetParent) return;     // not laid out (or the 6 s chip has the room): nothing to measure, the next run will
    for (let i = 0; i < forms.length; i++) {
      el.textContent = forms[i];
      // the span's own clip, and the whole row's content (the gaps between word, line, chip and button count here)
      if (el.scrollWidth <= el.clientWidth && row.scrollWidth <= row.clientWidth) return;
    }
    // W42-A: the shortest form that fails only the row test (the word, the chip or the button overflows by itself) is kept while the
    // span itself fits: an unrelated overflow must not hide the line
    el.textContent = forms[forms.length - 1];
    if (el.scrollWidth <= el.clientWidth) return;
    el.textContent = ''; el.hidden = true;
  },
  // the VOICE row's inside: the word, NO KEY ON CLIPBOARD for 6 s after a paste that found none (a CSS animation hides it on time,
  // no timer here; a redraw after the 6 s leaves it out), PASTE KEY in the NEXT MIC look while no key is kept
  // W22-B TEST MIC: after NEXT MIC; irdash opens the picked mic for 2 s (no model, no key) and answers MIC OK · 34 %, MIC · TOO QUIET · 1 %,
  // VOICE · NO MIC ...; the answer's say shows 6 s beside the button the way NO KEY ON CLIPBOARD does (a CSS animation hides it on time)
  testMicBits(s) {
    const m = R.answer.mic, age = m ? Date.now() - m.at : 1e9;
    let h = act('TEST MIC', { c: 'talk', a: 'testmic', cls: 'testmic', off: !s || micText(s).none || !!R.inFlight['talk|testmic'] });
    if (age < KEY_WORD_MS) h += '<span class="tag status-chip micsay' + (m.good ? '"' : ' c-bad bad"') + ' style="animation-delay:' + (KEY_WORD_MS - age) + 'ms">' + esc(m.word) + '</span>';
    return h;
  },
  voiceRow(s) {
    const v = voiceText(s), k = R.answer.key, age = k ? Date.now() - k.at : 1e9;
    let h = '<span class="val' + v.tone + '">' + esc(v.word) + '</span>';
    if (age < KEY_WORD_MS) h += '<span class="tag status-chip c-bad bad nokey" style="animation-delay:' + (KEY_WORD_MS - age) + 'ms">' + esc(k.word) + '</span>';
    h += '<span class="say">' + esc(sayText(s)) + '</span>';
    if (pasteKeyShown(s)) h += act('PASTE KEY', { c: 'voicekey', a: 'paste', cls: 'pastekey', off: !s || !!R.inFlight['voicekey|paste'] });
    return h;
  },

  drawDisk() {
    const box = R.$('.rg-disk'); if (!box) return;
    const v = disk(R.lib && R.lib.storage), busy = R.sessionOn();
    let h = '<span class="val' + (v && v.low ? ' bad' : '') + '">' + esc(v ? v.value : '–') + '</span>';
    if (R.answer.disk) h += '<span class="tag status-chip">' + esc(R.answer.disk) + '</span>';
    if (v && v.trashGb >= 1) {
      // emptying the trash cannot be undone: one more, differently named key, CANCEL beside it (ergonomics rule 28)
      h += R.confirm ? act('EMPTY ' + v.trashGb + ' GB', { act: 'emptyyes', cls: 'danger', off: busy }) + act('CANCEL', { act: 'emptyno', cls: 'cancel' })
        : act('EMPTY TRASH', { act: 'empty', off: busy });
    }
    box.innerHTML = setRow('disk', 'DISK', h);
  },

  drawYt() {
    const box = R.$('.rg-yt'); if (!box) return;
    const y = R.lib && R.lib.youtube, pub = !!y && y.privacy === 'public';
    box.innerHTML = setRow('youtube', 'YOUTUBE', sw('YOUTUBE', [['PRIVATE', 'ytprivacy', 'private', !!y && !pub], ['PUBLIC', 'ytprivacy', 'public', pub]], !y) +
      act('TITLES', { act: 'titles', off: !(R.lib && (R.lib.titles || []).some(Boolean)) }) + (R.answer.yt ? '<span class="tag status-chip c-bad bad">' + esc(R.answer.yt) + '</span>' : ''));
  },

  // TITLES: the five ways a shared race is named on YouTube; press one (the same yttemplate press RACES' picker sent)
  // BACK or Esc on the AC or TITLES screen: RIG's main screen, the button that opened it focused
  back() { const was = R.view; R.view = 'main'; R.drawView(); const f = R.$(was === 'ac' ? '.acopen' : '.rg-yt .btn.act'); if (f) f.focus(); },
  // one screen at a time: main, the AC's own screen, or the titles
  drawView() {
    if (!R.$('.rig')) return;
    R.$('.rg-main').hidden = R.view !== 'main'; R.$('.rg-acview').hidden = R.view !== 'ac';
    R.$('.rig').classList.toggle('on-ac', R.view === 'ac');      // P3 (item 12): the AC screen's title is AC, not RIG READY
    R.drawTitles(); R.greyIfStale();
  },
  drawTitles() {
    const box = R.$('.rg-titles'), main = R.$('.rg-main'); if (!box) return;
    const on = R.view === 'titles';
    box.hidden = !on; main.hidden = R.view !== 'main';
    if (!on) { box.innerHTML = ''; return; }
    const t = (R.lib && R.lib.titles) || [], cur = ((R.lib && R.lib.youtube) || {}).template || 1, curT = t[cur - 1] || '';
    const list = []; t.forEach((x, i) => { if (x && !list.some(r => r.t === x)) list.push({ n: i + 1, t: x }); });     // each look once
    box.innerHTML = '<div class="thead"><span class="k">YOUTUBE TITLES</span>' + act('BACK', { act: 'back' }) + '</div>' +
      '<div class="tlist">' + list.map(x => '<button type="button" class="pick' + (x.t === curT ? ' on' : '') + '" data-act="pick" data-n="' + x.n + '"><span class="tt">' +
        esc(x.t) + '</span>' + (x.t === curT ? '<span class="use">IN USE</span>' : '') + '</button>').join('') + '</div>';
  },

  // ---- presses: one request each, the same /api/do the deck and RACES send; a second press while the first is on its way is the same press ----
  fix() {
    if (R.stale || R.inFlight.fix || R.sessionOn()) return;
    R.inFlight.fix = true; R.drawReady();
    // W31-A: the one route, doctorfix with the item's id; irdash answers JSON at once and its say shows beside the button for 6 s
    const id = R.fixId;
    Promise.resolve(R.ctx.data.fetch('/api/do?c=doctorfix&a=' + encodeURIComponent(id))).then(async r => {
      let j = null; try { j = JSON.parse(await r.text()); } catch (e) { j = null; }
      if (j && typeof j.say === 'string' && j.say) R.answer.fix = { word: j.say.toUpperCase(), at: Date.now() };
      const sp = R.$('.rg-ready .fixsay'); if (sp) { sp.style.animation = 'none'; void sp.offsetWidth; sp.style.animation = ''; }       // restarts the 6 s CSS clock
    }, () => null).then(() => { R.inFlight.fix = false; if (R.el) R.drawReady(); });
  },
  step(b) {
    if (R.stale || b.disabled) return;
    const a = b.dataset.act;
    if (a === 'more') return R.ctx.go('rig', { screen: 'more' });
    if (a === 'empty') { R.confirm = true; R.answer.disk = ''; R.drawDisk(); const c = R.$('.rg-disk .cancel'); if (c) c.focus(); return; }
    if (a === 'emptyno') { R.confirm = false; R.drawDisk(); return; }
    if (a === 'emptyyes') { R.confirm = false; return R.lib_('raceempty', '', 'disk'); }
    if (a === 'titles') { R.view = 'titles'; R.drawView(); return; }
    if (a === 'ac') { R.view = 'ac'; R.drawView(); const f = R.$('.rg-ac .sw .seg[tabindex="0"]') || R.$('.rg-acview .btn'); if (f) f.focus(); return; }
    if (a === 'back') return R.back();
    if (a === 'pick') { R.view = 'main'; const n = +b.dataset.n; if (R.lib && R.lib.youtube) R.lib.youtube = Object.assign({}, R.lib.youtube, { template: n }); R.drawView(); return R.lib_('yttemplate', String(n), 'yt'); }
  },
  // a library press (RACES' own commands): the answer is a tag on the row, then /api/library is read again
  lib_(c, a, slot) {
    const key = c + '|' + a; if (R.inFlight[key]) return; R.inFlight[key] = true;
    const url = '/api/do?c=' + c + (a ? '&a=' + encodeURIComponent(a) : '');
    Promise.resolve(R.ctx.data.fetch(url)).then(r => {
      R.answer[slot] = r.ok ? (c === 'raceempty' ? 'EMPTYING' : '') : r.status === 409 ? 'NOT NOW' : 'NOT DONE';
    }, () => { R.answer[slot] = 'NO ANSWER'; })
      .then(() => { delete R.inFlight[key]; if (R.el) { R.drawDisk(); R.drawYt(); R.loadLib(); } });
  },
  press(b) {
    if (R.stale || b.disabled || b.dataset.cur) return;       // the side a switch is already on: nothing to send
    const c = b.dataset.c, a = b.dataset.a || '', key = c + '|' + a;
    if (c === 'ytprivacy') {
      if (R.lib && R.lib.youtube) R.lib.youtube = Object.assign({}, R.lib.youtube, { privacy: a });     // the switch moves at once; the read-back settles it
      R.answer.yt = ''; R.drawYt();
      return R.lib_('ytprivacy', a, 'yt');
    }
    if (R.inFlight[key]) return;
    R.inFlight[key] = true;
    if (c === 'voicekey') return R.pasteKey(key);
    if (c === 'talk' && a === 'testmic') return R.testMic(key);
    const ac = /^ac/.test(c);
    const url = '/api/do?c=' + encodeURIComponent(c) + (a ? '&a=' + encodeURIComponent(a) : '');
    Promise.resolve(R.ctx.data.fetch(url)).then(async r => {
      let j = null, t = '';
      try { t = await r.text(); j = JSON.parse(t); } catch (e) { j = null; }
      if (ac) R.answer.ac = r.ok ? 'SENT' : r.status === 409 ? 'NOT NOW' : 'NOT DONE';
      else {
        if (j && j.mics) R.st.settings = { startupSound: j.startupSound, mic: j.mic, mics: j.mics, voice: j.voice, voiceKeyFile: j.voiceKeyFile, voiceTrack: j.voiceTrack, phone: j.phone };      // the answer carries the settings as they are now
        R.answer.sw = r.ok ? '' : 'NOT DONE';
      }
    }, () => { if (ac) R.answer.ac = 'NO ANSWER'; else R.answer.sw = 'NO ANSWER'; })
      .then(() => { delete R.inFlight[key]; if (R.el) { R.drawAc(); R.drawSw(); R.greyIfStale(); } });
  },
  // W22-B TEST MIC: one press, the button greys while the mic is open (2 s); the answer's say is shown for 6 s
  testMic(key) {
    R.drawSw();
    Promise.resolve(R.ctx.data.fetch('/api/do?c=talk&a=testmic')).then(async r => {
      let j = null;
      try { j = JSON.parse(await r.text()); } catch (e) { j = null; }
      R.answer.mic = { word: (j && j.say) ? j.say : 'NOT DONE', good: !!(r.ok && j && j.ok), at: Date.now() };
    }, () => { R.answer.mic = { word: 'NO ANSWER', good: false, at: Date.now() }; })
      .then(() => { delete R.inFlight[key]; if (R.el) { R.drawSw(); R.greyIfStale(); } });
  },
  // W14-B PASTE KEY: irdash reads the PC's clipboard once (voicekey.cs); its answer names the provider, so the row changes at once
  // (OPENAI / GEMINI, the button gone); no key there: NO KEY ON CLIPBOARD for 6 s, nothing kept
  pasteKey(key) {
    R.drawSw();      // the button greys while irdash looks
    Promise.resolve(R.ctx.data.fetch('/api/do?c=voicekey&a=paste')).then(async r => {
      let j = null;
      try { j = JSON.parse(await r.text()); } catch (e) { j = null; }
      if (r.ok && j && j.ok && j.provider) {
        R.answer.key = null;
        R.st.settings = Object.assign({}, R.st.settings || {}, { voice: j.voice || j.provider, voiceKeyFile: true });
      } else R.answer.key = { word: (j && j.say) ? j.say : (r.status === 409 ? 'NO KEY ON CLIPBOARD' : 'NOT DONE'), at: Date.now() };   // W19-A: KEY WRONG, BUSY · TRY AGAIN, NO ANSWER come as the answer's say
    }, () => { R.answer.key = { word: 'NO ANSWER', at: Date.now() }; })
      .then(() => { delete R.inFlight[key]; if (R.el) { R.drawSw(); R.greyIfStale(); } });
  },
};

export default {
  name: 'rig', title: 'RIG',
  mount(el, ctx) { R.mount(el, ctx); },
  unmount() { R.unmount(); },
};
export const Rig = R;                    // the test looks inside
