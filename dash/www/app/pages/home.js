/* HOME (W3-3, docs/rework/PLAN.md 4.1): the top screen between sessions. A page module for the shell (W3-1):
     mount(el, ctx)  ctx = { data, Fmt, go, close, banner, kidsOn(), driving() };  unmount();  onState(state, changed)
   Copied from the Porsche watch face (time first, few complications, empty space on purpose), StartLight / iRacePlan
   (my series only, local time, one countdown) and Formula E's "quiet, then data as it heats up" (the gold ring).
   Zones: the clock (W3-2's Clock) in the middle, the gold ring only (H2: no readout under the hands); NOW / NEXT left (the session
   he is in, or his next races: /official, only rows irdash marks "his"; within the hour the hero is the countdown, GREEN FLAG IN);
   MY RACES right (his last three drives: /api/library, each row the button that opens REVIEW for it, the result first); the RIG
   band at the bottom (RIG READY n/n or the fault and FIX IT, from the doctor's cached result and the apps, never a fresh check from
   the page) with the one button: RIG ON, DRIVE (in the session), DRIVE / DRIVE AGAIN (what irdash's MY DRIVE pick says: the next
   race's car within the hour, else his last car and track, H2 decision 7; the deck's DRIVE key starts the same) or START.
   Nothing here polls: three answers at mount, then only when irdash says something changed (the state push, onList); DRIVE
   follows MY DRIVE's phase in the state push (H1), never by asking /mydrive.
   The offline and kids banners are the shell's (W3-1); HOME only greys its button then.
   The clock is local time. Never shown: the real-world TV schedule, developer text, phone pairing, statistics tiles. */
const DOT = ' · ';
const AFTER_MS = 10 * 60 * 1000;            // the "your race" card stays for ten minutes
const MEM_KEY = 'paddock.home';
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const num = x => typeof x === 'number' && isFinite(x);

let Clock = null;                          // W3-2's clock (app/lib/clock.js), loaded once

// ---------------------------------------------------------------- pure helpers (tests import them)
const HERO_S = 3600;                        // H2: within the hour the left hero is the countdown (GREEN FLAG IN 4:55)
// the next race's countdown: the hero value within the hour, the gold ring over the last 30 minutes (0 at 30 min, 1 at the start).
// P2 (findings-live-2 item 3): "14:17" at 96 px beside a clock face read as a time of day, so above ten minutes the hero is whole
// minutes with a unit (hero "14", unit "MIN", cut: 14:59 is 14) and only the last ten minutes count in seconds ("4:55", no unit).
// The clock has no readout (critique-pages 1.2 / 1.3); its ring runs from the minute hand to the start minute (lib/clock.js).
export function countdown(startMs, nowMs) {
  if (!num(startMs) || !num(nowMs)) return { secs: null, hero: null, unit: '', ring: null };
  const secs = Math.floor((startMs - nowMs) / 1000);
  if (secs <= 0 || secs > HERO_S) return { secs: secs, hero: null, unit: '', ring: null };
  return Object.assign({ secs: secs, ring: secs <= 1800 ? 1 - secs / 1800 : null }, window.Fmt.left(secs));   // R8: Fmt.left, the race screen's form too
}
// the hero's markup: the number, and its unit (MIN, 36 px caps --ink-3) beside it
const heroHtml = cd => esc(cd.hero) + (cd.unit ? '<span class="u">' + esc(cd.unit) + '</span>' : '');
// local wall time and day: 18:15 / Today, Tomorrow, Sat 15 Nov (Fmt's one clock: the PC's zone)
export function localTime(ms) { return window.Fmt.timeOfDay(ms); }
export function localDay(ms, nowMs) {
  const d = new Date(ms), n = new Date(nowMs), key = x => x.getFullYear() + '-' + x.getMonth() + '-' + x.getDate();
  if (key(d) === key(n)) return 'Today';
  const t = new Date(n); t.setDate(t.getDate() + 1); if (key(d) === key(t)) return 'Tomorrow';
  const y = new Date(n); y.setDate(y.getDate() - 1); if (key(d) === key(y)) return 'Yesterday';
  return window.Fmt.date(d, true);
}
// "P4 of 19" (MY RACES) or "P3 from P9" (the after-drive card, from = true); 0 = not known: say nothing about the place
export function place(r, from) {
  if (!r || !(r.finish > 0)) return '';
  const of = r.field > 0 ? ' of ' + r.field : '';
  return 'P' + r.finish + (from && r.start > 0 ? ' from P' + r.start : of);
}
// W8-P (findings-pass-6 idea 2): "GR86 · LIME ROCK · LOW · 12 CARS · 15 LAPS", in that order; a part Paddock does not know is left out.
// car and track: the pick; level: ai\level.json through /ailevel (adaptive: LOW / MEDIUM / HIGH, range: 25-50); cars and laps: only when
// the pick carries them (today it does not, so they are left out, never guessed). Caps are the stylesheet's.
export function aiLine(F, act, ai, pick) {
  const parts = [];
  if (act && act.car) parts.push(F.carShort(act.car));
  if (act && act.track) parts.push(F.trackShort(act.track));
  if (ai && ai.mode === 'range' && num(ai.min) && num(ai.max)) parts.push(ai.min + '-' + ai.max);
  else if (ai && ai.mode === 'adaptive' && /^(low|medium|high)$/.test(ai.level || '')) parts.push(ai.level);
  if (pick && num(pick.cars) && pick.cars > 0) parts.push(pick.cars + ' cars');
  if (pick && num(pick.laps) && pick.laps > 0) parts.push(pick.laps + ' laps');
  return parts.join(DOT);
}
// the same track? the words that name the place, as officialcore.cs SameTrack ("Road Atlanta" / "Michelin Raceway Road Atlanta");
// the filler words live in format.js (Fmt.TRACK_FILLER, shared with Fmt.trackShort)
const placeWords = s => new Set(String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().split(/[^a-z0-9]+/).filter(w => w.length >= 4 && !window.Fmt.TRACK_FILLER.has(w)));
export function sameTrack(a, b) { const B = placeWords(b); for (const w of placeWords(a)) if (B.has(w)) return true; return false; }
// H1 "your best here": his PB (irdash's /home pbs, per car AND track) for a race or session. The car must be the same car (a PB in
// another car is no reference); the layout decides between two layouts of one track. null = no PB here.
const lc = s => String(s || '').trim().toLowerCase();
export function bestHere(pbs, car, track, layout) {
  if (!Array.isArray(pbs) || !car || !track) return null;
  const sameCar = p => lc(p.car) === lc(car) || (lc(p.car).length > 3 && lc(car).length > 3 && (lc(p.car).indexOf(lc(car)) >= 0 || lc(car).indexOf(lc(p.car)) >= 0));
  const hits = pbs.filter(p => p && p.best > 0 && sameCar(p) && sameTrack(p.track + ' ' + (p.config || ''), track + ' ' + (layout || '')));
  if (!hits.length) return null;
  if (!layout) return hits[0];
  // W31-A: the race names a layout: only that layout's PB, or one with no layout named (a single-layout track); another layout's best is no reference
  return hits.find(p => lc(p.config) === lc(layout)) || hits.find(p => !lc(p.config)) || null;
}
// S1/I7: what the night check found and did not fix is a fault on the RIG line (its name and FIX IT) until a FIX IT check after it
// comes back clean, or the next night is clean (its line replaces this one). irdash's "open" (found - fixed) when it sends it; an
// older irdash sends found / fixed, or only its line ("Rig check 03:00: 2 things: Stream Deck, spotter": nothing counted as fixed).
// null = nothing open. { name } = the first thing it found (caps are the stylesheet's).
export function nightFault(n, doc) {
  if (!n || n.ok || n.skipped || n.failed) return null;
  let open = n.open, names = n.names;
  if (!num(open)) {
    if (num(n.found)) open = Math.max(0, n.found - (num(n.fixed) ? n.fixed : 0));
    else {
      const m = /^(\d+) things?:\s*(.*)$/.exec(String(n.text || '').replace(/^Rig check(\s+\d\d:\d\d)?:\s*/, ''));
      open = m ? +m[1] : 0; names = m ? m[2].split(',').map(s => s.trim()).filter(Boolean) : [];
    }
  }
  if (!(open > 0)) return null;
  // a Rig Doctor check that ran after the night and found nothing wrong: fixed
  const at = Date.parse(n.at || ''), ran = doc && doc.ranAt ? Date.parse(doc.ranAt) : NaN;
  if (isFinite(at) && isFinite(ran) && ran > at && !(doc.bad > 0) && !(doc.items || []).some(i => i.state && i.state !== 'ok' && i.state !== 'warn')) return null;
  return { name: (names && names[0]) || 'Night check', more: Math.max(0, open - 1) };
}
// W31-A: the Doctor's findings as labels, one map for HOME and RIG (the Doctor's own names and Ask are sentences: never shown).
// An item's own short label (item.short) wins; else this map by id; else the id in caps.
const DOC_LABEL = { overlays_visible: 'OVERLAYS HIDDEN', overlays_running: 'OVERLAYS OFF', crewchief: 'SPOTTER OFF', simhub: 'FLAG LIGHTS OFF',
  simhub_profile: 'FLAG PROFILE', wheel: 'WHEEL OFF', sensit: 'HAPTICS OFF', streamdeck: 'STREAM DECK OFF', irdash: 'PADDOCK', screens: 'SCREENS',
  graphics: 'GRAPHICS', disk: 'DISK LOW', telemetry: 'TELEMETRY OFF', sim_priority: 'SIM PRIORITY', onedrive: 'ONEDRIVE', timings: 'TIMINGS',
  performance: 'FRAME RATE', schedule: 'SCHEDULE OLD' };
// the fixes the Doctor has (doctor.cs RegFixes); `fixable` from the Doctor JSON wins when it is there
export const DOC_FIXABLE = ['overlays_running', 'crewchief', 'streamdeck', 'onedrive', 'simhub', 'wheel', 'sensit', 'schedule'];
// the app row's id -> the id the Doctor registered its fix under (doctor.cs RegFixesNow); the rest are the same word
export const APP_FIX = { deck: 'streamdeck', cc: 'crewchief', overlays: 'overlays_running' };
export function docLabel(it) {
  if (!it) return '';
  if (typeof it.short === 'string' && it.short) return it.short.toUpperCase();
  if (it.id === 'disk') { const m = /(\d+(?:\.\d+)?)\s*GB free/i.exec(it.detail || ''); if (m) return 'DISK ' + Math.round(+m[1]) + ' GB'; }
  if (it.id === 'voice') { const d = String(it.detail || '').trim().toUpperCase(); return 'VOICE' + DOT + (/^[A-Z ]{3,14}$/.test(d) ? d : 'KEY NEEDED'); }
  return DOC_LABEL[it.id] || String(it.id || 'CHECK').replace(/_/g, ' ').toUpperCase();
}
export function docFixable(it) { return !!it && (typeof it.fixable === 'boolean' ? it.fixable : DOC_FIXABLE.includes(it.id)); }
// the first Doctor item that is not ok: { id, label, tone: 'bad' | 'warn', fix, more } or null; a bad one outranks a warn that came first
export function docFault(doc) {
  const bad = ((doc && doc.items) || []).filter(i => i && i.state && i.state !== 'ok');
  if (!bad.length) return null;
  const f = bad.find(i => i.state === 'bad') || bad[0];
  return { id: f.id, label: docLabel(f), tone: f.state === 'bad' ? 'bad' : 'warn', fix: docFixable(f), more: bad.length - 1 };
}
// doc.ask (the Doctor's help-me sentence) as a label: OVERLAYS WON'T START, DISK 12 GB LEFT; '' when there is none
export function docAsk(doc) {
  const it = ((doc && doc.items) || []).find(i => i && i.ask), t = String((doc && doc.ask) || (it && it.ask) || '');
  if (!t) return '';
  if (t === t.toUpperCase() && /[A-Z]/.test(t) && t.length <= 40) return t;      // already a label (VAULT DISK 12 GB LEFT): only sentences are rewritten
  const g =/(\d+)\s*GB/i.exec(t); if (g) return 'DISK ' + g[1] + ' GB LEFT';
  const w = /^(.*?)\s+would not start/i.exec(t);
  if (it && /OFF$/.test(DOC_LABEL[it.id] || '')) return DOC_LABEL[it.id].replace(/ OFF$/, '') + " WON'T START";
  if (w) return w[1].toUpperCase() + " WON'T START";
  return it ? docLabel(it) : 'CHECK THE RIG';
}
// W31-A: a night that was skipped or did not finish is NIGHT NOT DONE for 24 h (amber, nothing to press)
export function nightNotDone(n, nowMs) {
  if (!n || n.ok) return false;
  const body = String(n.text || '').replace(/^Rig check(\s+\d\d:\d\d)?:\s*/, '');
  if (!(n.skipped || n.failed || /^skipped/.test(body) || /^did not finish/.test(body))) return false;
  const at = Date.parse(n.at || '');
  return isFinite(at) && num(nowMs) && nowMs - at >= 0 && nowMs - at < 24 * 3600e3;
}
// P4 (findings-pass-4 item 6, PLAN 11's decision): from ten minutes before his official race the gold button leads to the race.
// null outside the window; else { secs, left, id: the series id irdash sends }. P5 (findings-pass-5 item 6 of section 1, PLAN 12): ONE
// countdown source: left is the hero's own text (Fmt.left of the same whole seconds, countdown() above), so the hero and the button say
// the same words and flip in the same second: 10:00, 9:59 ... 4:55 (above ten minutes Fmt.left's 14 MIN, where there is no button yet)
const OFFICIAL_S = 600;
export function officialSoon(race, nowMs) {
  if (!race || !race.t || !num(nowMs)) return null;
  const secs = Math.floor((Date.parse(race.t) - nowMs) / 1000);
  if (!(secs > 0 && secs <= OFFICIAL_S)) return null;
  return { secs: secs, left: window.Fmt.left(secs).text, id: race.id || '' };
}
// W49 (findings-pass-39 items 2-5): why NEXT has no race of his, as label parts (each its own chip, at most 5 words): irdash's status
// over (SEASON OVER · NEW SEASON SOON, or NEW SEASON · LOAD when it found the season PDF on this PC), track (TRACK NOT OWNED · ROAD
// AMERICA), off (OFF WEEK · NO RACE); other (none of his series known) = no words, the plain NEXT row says it. An irdash from before
// W49 sends no status: its season.over still says SEASON OVER, else OFF WEEK.
export function offParts(o, F) {
  if (!o || !o.loaded) return ['NO SCHEDULE'];
  const st = o.status || (o.season && o.season.over ? 'over' : 'off');
  if (st === 'over') return o.pdf ? ['NEW SEASON', 'LOAD'] : ['SEASON OVER', 'NEW SEASON SOON'];
  if (st === 'track') { const t = String((F && F.trackShort ? F.trackShort(o.statusTrack || '') : o.statusTrack) || '').toUpperCase(); return t ? ['TRACK NOT OWNED', t] : ['TRACK NOT OWNED']; }
  if (st === 'other' || st === 'race') return [];
  return ['OFF WEEK', 'NO RACE'];
}
// W49: the season is over and irdash found its PDF here: the one button loads it (/official/import, never a download)
export function canLoad(o) { return !!(o && o.loaded && o.pdf && (o.status === 'over' || (!o.status && o.season && o.season.over))); }
// W10-D: AGAIN is irdash's one rule (dash/src/aiagain.cs, /mydrive again {ok, car, track, trackShort, at}), the one the deck's START key reads;
// HOME does not work it out from the library any more, so the two screens cannot disagree.
// RIG READY's count (H2): how many of the seven apps it checked are up, "7/7"; '' when irdash listed none. apps: { id: app }.
// The RIG page's title counts with this same function (W9-B, findings-pass-7 item 9), so the two never disagree.
export const RIG_APPS = ['ui', 'deck', 'cc', 'overlays', 'simhub', 'wheel', 'sensit'];
export function rigCount(apps) {
  const seven = RIG_APPS.filter(k => apps && apps[k]);
  return seven.length ? seven.filter(k => apps[k].state === 'ok').length + '/' + seven.length : '';
}
// W9-B (findings-pass-7 idea 2): the pick's time to find, from irdash's MY DRIVE gain (gain.cs: pb, theoretical, gap): "PB 2:08.346 ·
// OPT 2:07.498 · FIND 0.848". Only when the gain row is the pick's own car and track (and layout when both name one); never the
// global best for another car. '' = nothing to draw.
export function gainLine(F, gain, act) {
  if (!gain || !act || !act.car || !act.track || !(gain.pb > 0) || !(gain.theoretical > 0) || !num(gain.gap) || gain.gap <= 0) return '';
  if (lc(gain.car) !== lc(act.car) || !sameTrack(gain.track, act.track)) return '';
  if (gain.layout && act.layout && lc(gain.layout) !== lc(act.layout)) return '';
  return ['PB ' + F.lap(gain.pb), 'OPT ' + F.lap(gain.theoretical), 'FIND ' + F.time(gain.gap)].join(DOT);
}
// W10-D: the pick's line when irdash has no gain row (no theoretical lap yet): "PB 2:08.346 · 12 DRIVES", "1 DRIVE" with no PB. all = /mydrive all
// (one row per car and track: n drives); the best comes from /home's pbs (bestHere). '' = no drive with this car here: nothing to say.
export function driveLine(F, all, pbs, act) {
  if (!Array.isArray(all) || !act || !act.car || !act.track) return '';
  const row = all.find(r => r && lc(r.car) === lc(act.car) && sameTrack(r.track, act.track));
  if (!row || !(row.n > 0)) return '';
  const pb = bestHere(pbs, act.car, act.track, act.layout);
  const n = row.n + (row.n === 1 ? ' drive' : ' drives');
  return pb ? ['PB ' + F.lap(pb.best), n].join(DOT) : n;   // W12-E: no PB here: just the count, never 'PB –'
}
// H1 the DRIVE button's steps (MY DRIVE's phases, pushed in the state's mydrive part): two words each, and the same word names a failure
// W8-D: skipping = AI RACE's START on its way from the practice car to the race car (SKIPPING)
const STEP = { pick: 'Choosing car', start: 'Opening iRacing', setup: 'Opening iRacing', loading: 'Loading', skipping: 'Skipping', joining: 'In the car' };
const STEP_MS = { pick: 10000, start: 20000, setup: 150000, loading: 240000, skipping: 120000, joining: 90000 };    // no word from irdash this long: that step failed
const RUN_STEPS = ['setup', 'loading', 'skipping', 'joining'];    // the phases irdeck writes (pick and start are HOME's own)

// ---------------------------------------------------------------- what HOME remembers across mounts and a page reload
// (sessionStorage: the 10 minutes of the after-drive card, when the session began; a page reload in those minutes keeps them)
//   driving / driveEnd: the last driving -> not driving edge;  newestId / newestAt: the newest drive in the library and when it
//   first appeared (0 = it was already there);  sessionOn / sessionSince: when the session he is in was loaded (0 = not seen)
const mem = { seen: false, driving: false, driveEnd: 0, newestId: '', newestAt: 0, sessionOn: false, sessionSince: 0 };
function memLoad() { try { const s = JSON.parse(sessionStorage.getItem(MEM_KEY) || 'null'); if (s) Object.assign(mem, s); } catch (e) { } }
function memSave() { try { sessionStorage.setItem(MEM_KEY, JSON.stringify(mem)); } catch (e) { } }
let watching = null;
// one listener for the life of the page (the shell unmounts HOME while he drives, and HOME must still see the drive end)
function watch(data) {
  if (watching === data) return; watching = data;
  data.on('state', observe);
}
// the edges, from any state push (idempotent: the page's onState calls it too, so it never draws with an old answer)
function observe(st) {
  if (!st || !st.rig) return;
  const r = st.rig, now = H.now();
  // the first look of this page: how things are is not an edge (a page opened mid-session does not know when it began)
  if (!mem.seen) { mem.seen = true; mem.driving = !!r.driving; mem.sessionOn = !!r.sessionOn; memSave(); return; }
  let changed = false;
  if (!!r.driving !== mem.driving) {
    mem.driving = !!r.driving; changed = true;
    if (mem.driving) mem.newestAt = 0;                  // a new drive: the card about the last one is over
    else mem.driveEnd = now;
  }
  if (!!r.sessionOn !== mem.sessionOn) { mem.sessionOn = !!r.sessionOn; mem.sessionSince = mem.sessionOn ? now : 0; changed = true; }
  if (changed) memSave();
}

// ---------------------------------------------------------------- the page
const H = {
  el: null, ctx: null, offs: [], tick: 0, wake: 0, st: {}, online: true,
  off: null, lib: null, home: null, rw: null, // /official, /api/library, /home, /api/weekend
  act: null, busyUntil: 0, failUntil: 0, failStep: '', busyWord: '', dry: false, sent: [],
  run: null, runTimer: 0,                    // H1: DRIVE (his last car) in progress: { car, track, step, stale, ran }; one watchdog per step
  shownRing: undefined, shownHero: undefined, offAsked: 0, fixAt: 0, fixSig: '', say: '', fixId: '', fixSay: '', fixSayUntil: 0,
  loadSay: '', loadSayUntil: 0,              // W49: LOAD's refusal (NOT A SEASON PDF) in the NEXT zone for 6 s

  now() { if (Clock && Clock.now) { const v = Clock.now(); return v instanceof Date ? v.getTime() : +v; } return Date.now(); },
  $(c) { return H.el ? H.el.querySelector(c) : null; },
  rig() { return (H.ctx && H.ctx.data.rig) || {}; },

  mount(el, ctx) {
    H.el = el; H.ctx = ctx; H.offs = []; H.shownRing = undefined; H.shownHero = undefined;
    memLoad(); watch(ctx.data); observe(ctx.data.state);
    if (!document.querySelector('link[data-page="home"]')) {
      const l = document.createElement('link'); l.rel = 'stylesheet'; l.href = new URL('./home.css', import.meta.url).href; l.dataset.page = 'home';
      document.head.appendChild(l);
    }
    el.innerHTML =
      '<div class="home">' +
      '<section class="zone now" aria-label="Next race"><h2 class="lbl">Next</h2><div class="rows"></div><div class="rw" hidden></div></section>' +
      '<section class="zone dial" aria-label="Clock"></section>' +
      '<section class="zone mine" aria-label="My drives"><h2 class="lbl">My drives</h2><div class="after" hidden></div><div class="rows"></div></section>' +
      '<section class="zone rig" aria-label="Rig"><span class="dot"></span><p class="line"></p>' +
      '<button type="button" class="btn fix" hidden>Fix</button><span class="fail" hidden></span>' +
      '<span class="go"><button type="button" class="btn gold one" hidden></button><span class="gain" hidden></span></span></section>' +
      '</div>';
    H.$('.fix').addEventListener('click', () => H.fix());
    H.$('.one').addEventListener('click', () => H.go(H.$('.one').homeAct));
    // H2: each MY RACES row and the card's REVIEW open REVIEW for that race (RACES' way: its start time), not "the last one"
    const review = e => { const b = e.target.closest('[data-at]'); if (b) ctx.go('review', { at: +b.dataset.at || 0 }); };
    H.$('.after').addEventListener('click', e => { if (e.target.closest('button')) review(e); });
    H.$('.mine .rows').addEventListener('click', review);
    const d = ctx.data;
    H.st = d.state || {}; H.online = d.online !== false;
    H.offs.push(d.on('online', on => { H.online = !!on; H.draw(); }));
    H.offs.push(d.onList('races', () => H.loadLib()));
    H.offs.push(d.onList('sessions', () => H.loadHome()));
    H.loadClock();
    H.loadOfficial(); H.loadLib(); H.loadHome(); H.loadWeekend();
    H.tick = setInterval(H.second, 1000);      // the countdown and the fade; it asks irdash nothing
    H.draw();
  },

  unmount() {
    clearInterval(H.tick); clearTimeout(H.wake); clearTimeout(H.runTimer); H.tick = 0; H.run = null;
    H.offs.forEach(f => { try { if (typeof f === 'function') f(); } catch (e) { } }); H.offs = [];
    if (Clock && Clock.unmount) { try { Clock.unmount(); } catch (e) { } }
    H.el = null;
  },

  onState(st, ch) {
    H.st = st || {}; observe(H.st);
    // W44-A: the OFFICIAL press now speaks (irdeck --key official): its answer (ok or refused, not the "opening" wait) ends the 25 s OPENING IRACING
    // word, so the button is gold again at once and the top line says what happened
    const km = H.st.keymsg;
    if (H.offSeq != null && km && km.key === 'official' && (+km.seq || 0) > H.offSeq && km.kind !== 'wait') { H.offSeq = null; H.busyUntil = 0; H.drawButton(); }
    if (H.run && (!ch || ch.mydrive || ch.rig)) H.follow();
    if (!ch || ch.health || ch.doctor || ch.rig || ch.kids || ch.session || ch.mydrive || ch.nightly) H.draw();
  },

  // ---- the three answers; each asked once and again only when irdash says it changed ----
  async loadClock() {
    try { const m = await import('../lib/clock.js'); Clock = m.Clock || m.default || window.Clock || null; }
    catch (e) { Clock = window.Clock || null; }
    if (!H.el || !Clock || !Clock.mount) return;
    Clock.mount(H.$('.dial'), { size: 720, ring: null, readout: null });
    H.shownRing = null;
    H.draw();          // Clock.now is the clock from here on (tests fix it)
  },
  async loadOfficial(fresh) {
    H.offAsked = H.now();
    try { H.off = await H.ctx.data.json('/official', fresh ? 0 : 60000); } catch (e) { }
    if (H.el) H.draw();
  },
  async loadLib() { try { H.lib = await H.ctx.data.json('/api/library', 0); } catch (e) { } if (H.el) { H.noteNewest(); H.draw(); } },
  // W8-P (findings-pass-6 idea 2): the saved AI level (irdash /ailevel: the file ai\level.json), asked again at most every 5 s while an
  // AI weekend is the pick, redrawn only when it changed
  loadAi() {
    if (H.aiAsk && Date.now() - H.aiAsk < 5000) return;
    H.aiAsk = Date.now();
    H.ctx.data.json('/ailevel', 0).then(j => {
      const k = j ? [j.mode, j.level, j.min, j.max].join() : '';
      if (k !== H.aiKey) { H.aiKey = k; H.ai = j && j.ready ? j : null; if (H.el) H.drawButton(); }
    }, () => { });
  },
  async loadHome() { try { H.home = await H.ctx.data.json('/home', 30000); } catch (e) { } if (H.el) H.draw(); },
  async loadWeekend() { try { H.rw = await H.ctx.data.json('/api/weekend', 60000); } catch (e) { } if (H.el) H.drawWeekend(); },
  drawWeekend() {
    const box = H.$('.now .rw'); if (!box) return;
    const w = H.rw;
    if (!w || !w.ready || H.rig().sessionOn) { box.hidden = true; box.innerHTML = ''; return; }
    const wx = w.weather ? [w.weather.tempF + '°F', w.weather.sky].filter(Boolean).join(' ') : '';
    const meta = [w.series, w.active ? 'THIS WEEKEND' : w.dates, wx].filter(Boolean).join(DOT);
    box.hidden = false;
    box.innerHTML = '<div class="rw-k">REAL-WORLD WEEKEND</div>' +
      '<div class="rw-n">' + esc(w.event) + '</div>' +
      '<div class="rw-d">' + esc(meta) + '</div>' +
      '<button type="button" class="btn rw-go">Race weekend</button>';
    const b = box.querySelector('.rw-go');
    if (b) b.addEventListener('click', () => {
      if (H.ctx.kidsOn() || H.rig().sessionOn) return;
      b.disabled = true; b.textContent = 'Starting';
      H.ctx.data.fetch('/api/do?c=rwlaunch&a=go').catch(() => { });
      setTimeout(() => { if (b) { b.disabled = false; b.textContent = 'Race weekend'; } }, 5000);
    });
  },

  // ---- NOW / NEXT: his series only ("his" is irdash's flag: favourites and the series of his own races) ----
  races() {
    const o = H.off, rows = [], key = {};
    if (!o || !o.loaded) return rows;
    const add = r => { if (!r || !r.t) return; const k = r.series + '|' + r.t; if (key[k]) return; key[k] = 1; rows.push(r); };
    // W49 (item 5): only his series count down; a "next" that is not his (nextMine false) is plain() below: no hero, no gold button
    if (o.nextMine) { add(o.next); (o.days || []).forEach(d => (d.rows || []).forEach(r => { if (r.his) add(r); })); }
    rows.sort((a, b) => Date.parse(a.t) - Date.parse(b.t));
    return rows.slice(0, 4);
  },
  upcoming() { const now = H.now(); return H.races().find(r => Date.parse(r.t) > now) || null; },
  // W49: the soonest race he can enter when it is not his series: one plain NEXT row
  plain() { const o = H.off; return o && o.loaded && !o.nextMine && o.next && o.next.t && Date.parse(o.next.t) > H.now() ? o.next : null; },

  // the series of the session he is in: only when one of his races starts at this track within an hour of the session (no guessing)
  sessionSeries(track) {
    const at = mem.sessionSince || H.now(), o = H.off;
    if (!o || !o.loaded || !track) return '';
    const all = [o.next].concat(...(o.days || []).map(d => d.rows || [])).filter(r => r && (r.his || (r === o.next && o.nextMine)));
    const hit = all.find(r => Math.abs(Date.parse(r.t) - at) <= 3600000 && sameTrack(r.track + ' ' + (r.layout || ''), track));
    return hit ? hit.series : '';
  },
  drawNow() {
    const z = H.$('.now'); if (!z) return;
    const lbl = z.querySelector('.lbl'), box = z.querySelector('.rows'), s = H.st.session;
    if (H.rig().sessionOn && s && s.WeekendInfo) {
      lbl.textContent = 'Now';
      const wi = s.WeekendInfo, di = s.DriverInfo || {}, me = (di.Drivers || []).find(x => String(x.CarIdx) === String(di.DriverCarIdx)) || {};
      const track = wi.TrackDisplayName || wi.TrackName || '', series = H.sessionSeries(track);
      const pb = bestHere(H.home && H.home.pbs, me.CarScreenName, track, wi.TrackConfigName);
      box.innerHTML = '<div class="nx big"><div class="t">' + esc(H.ctx.Fmt.sessionName(wi.EventType || '')) + '</div>' +
        (series ? '<div class="s">' + esc(H.ctx.Fmt.seriesShort(series)) + '</div>' : '') + '<div class="s">' + esc(H.ctx.Fmt.trackShort(track)) + '</div>' +
        '<div class="d">' + esc(H.ctx.Fmt.carShort(me.CarScreenName || '')) + '</div>' + H.pbLine(pb) +
        (mem.sessionSince ? '<div class="when since">Loaded ' + esc(localTime(mem.sessionSince)) + '</div>' : '') + '</div>';
      return;
    }
    // H2 (critique-pages 1.2, 1.7, 1.8): one label line ("NEXT · TODAY"); within the hour the hero is the countdown
    // (GREEN FLAG IN, 4:55) and the start time drops to a label line under it; the series without its sponsor; the car only when
    // the series does not already name it; later starts of the same series at the same track are a day and a time, nothing else.
    const F = H.ctx.Fmt, rows = H.races(), now = H.now(), up = H.upcoming();
    const cd = up ? countdown(Date.parse(up.t), now) : { hero: null };
    H.shownHero = cd.hero != null;
    const day = t => localDay(t, now);                  // (the caps are the stylesheet's)
    if (!rows.length) {
      // W49: the reason in label chips (SEASON OVER · NEW SEASON SOON, OFF WEEK · NO RACE, TRACK NOT OWNED · ROAD AMERICA); a LOAD
      // answer (NOT A SEASON PDF) in their place for 6 s; then the soonest race of another series as a plain row (a time, no countdown)
      lbl.textContent = 'Next';
      const parts = H.loadSay && Date.now() < H.loadSayUntil ? [H.loadSay] : offParts(H.off, F), pl = H.plain();
      box.innerHTML = (parts.length ? '<div class="none">' + parts.map(p => '<span>' + esc(p) + '</span>').join(DOT) + '</div>' : '') +
        (pl ? '<div class="nx plain" data-t="' + Date.parse(pl.t) + '"><div class="t">' + esc(localTime(Date.parse(pl.t))) + DOT + esc(pl.tiny || F.seriesShort(pl.series)) + '</div>' +
          '<div class="d">' + (localDay(Date.parse(pl.t), now) !== 'Today' ? esc(localDay(Date.parse(pl.t), now)) + DOT : '') + esc(F.trackShort(pl.track)) + '</div></div>' : '');
      return;
    }
    lbl.textContent = cd.hero != null ? 'Green flag in' : up ? 'Next' + DOT + day(Date.parse(up.t)) + (up.est ? DOT + 'Est' : '') : 'Next';
    const name = r => F.seriesShort(r.series), key = r => name(r) + '|' + F.trackShort(r.track);
    box.innerHTML = rows.map(r => {
      const t = Date.parse(r.t), big = r === up, past = t <= now;
      const cls = 'nx' + (big ? ' big' : '') + (past ? ' past' : '') + (big && cd.hero != null ? ' cd' : '');
      if (big) {
        const car = F.carShort(r.car), withCar = car && name(r).toLowerCase().indexOf(car.toLowerCase()) < 0;
        return '<div class="' + cls + '" data-t="' + t + '">' +
          (cd.hero != null ? '<div class="t v" data-v="' + esc(cd.hero + cd.unit) + '">' + heroHtml(cd) + '</div><div class="when">' + esc(F.whenShort(t, now)) + '</div>' : '<div class="t">' + esc(localTime(t)) + '</div>') +
          '<div class="s">' + esc(name(r)) + '</div>' +
          '<div class="d">' + esc(F.trackShort(r.track)) + (withCar ? DOT + esc(car) : '') + '</div>' +
          H.pbLine(bestHere(H.home && H.home.pbs, r.car, r.track, r.layout)) + '</div>';
      }
      // the same series at the same track as the hero: only when (SAT 18:15)
      if (up && key(r) === key(up)) return '<div class="' + cls + ' rep" data-t="' + t + '"><div class="t">' + esc(F.whenShort(t, now)) + '</div></div>';
      // a smaller row on another day says which day ("Tomorrow · Road Atlanta"): a bare 19:15 would read as today
      return '<div class="' + cls + '" data-t="' + t + '"><div class="t">' + esc(localTime(t)) + DOT + esc(r.tiny || name(r)) + '</div>' +
        '<div class="d">' + (localDay(t, now) !== 'Today' ? esc(localDay(t, now)) + DOT : '') + esc(F.trackShort(r.track)) + '</div></div>';
    }).join('');
  },
  // H1 "your best here" under the next race (and the session he is in): "PB 1:33.512"; nothing when he has no lap in that car there
  pbLine(pb) { return pb ? '<div class="d pb">PB <b>' + esc(H.ctx.Fmt.lap(pb.best)) + '</b></div>' : ''; },

  // ---- MY RACES and the after-drive card ----
  // the card's ten minutes start at the later of "he stopped driving" and "the drive first appeared in the library"
  noteNewest() {
    const r = H.lib && H.lib.races && H.lib.races[0]; if (!r || r.id === mem.newestId) return;
    mem.newestAt = mem.newestId ? H.now() : 0;          // the first look ever: what is there is old news
    mem.newestId = r.id; memSave();
  },
  afterDrive() {
    const r = H.lib && H.lib.races && H.lib.races[0];
    if (!r || r.id !== mem.newestId || !mem.newestAt || H.ctx.driving() || H.rig().driving) return null;
    if (!H.counts(r)) return null;          // P2: an abandoned restart or a 0-lap blip gets no card either
    return H.now() - Math.max(mem.driveEnd, mem.newestAt) < AFTER_MS ? r : null;
  },
  // five drives at rest, three while something else sits in the right column: the after-drive card or a run in progress (AGAIN and FAILED live on the button, so they take no room here: lead 2026-12-04)
  mineMax() {
    const now = Date.now();
    return H.afterDrive() || H.run || now < H.busyUntil ? 3 : 5;
  },
  drawMine() {
    const z = H.$('.mine'); if (!z) return;
    const F = H.ctx.Fmt, races = (H.lib && H.lib.races) || [], box = z.querySelector('.rows'), card = z.querySelector('.after'), now = H.now();
    const a = H.afterDrive();
    if (a) { card.innerHTML = H.tile(a); card.hidden = false; }
    else { card.hidden = true; card.innerHTML = ''; }
    // P2 (findings-live-2 items 1 and 4): races that were raced and sessions with a lap; an abandoned restart (Fmt.abandoned: one lap,
    // no lap time, filed last) and a 0-lap blip are not his races. RACES keeps them under ALL.
    const mine = races.filter(r => H.counts(r));
    // W10-D: five at rest; three when the column also holds the after-drive card or the button is AGAIN / FAILED / running (it is the card's three minus itself)
    const list = (a ? mine.filter(r => r !== a) : mine).slice(0, H.mineMax() - (a ? 1 : 0)); H.mineShown = H.mineMax();       // the card is the newest drive: not twice
    // H2 (critique-pages 1.4, 1.5): each row is the button that opens REVIEW for that race; the result leads (P8 /12 ▲4), the short
    // track and the time under it (three rows at one track differ by their time, not their name). No LAST RACE button.
    if (!mine.length) box.innerHTML = '<div class="none">No drives yet</div>';
    else box.innerHTML = list.map(r => {
      // a race whose result is not known yet says RACE (a lone "P–" reads as a fault). P4 (findings-pass-4 item 10): a practice leads
      // with its number as a race leads with its place: the best clean lap at 56 px --ink, PRACTICE · 5 LAPS beside it at 24 px --ink-3
      // (no best lap: PRACTICE 56 px + its laps)
      const nl = (r.laps || 0) + ((r.laps || 0) === 1 ? ' lap' : ' laps');
      const head = r.isRace && r.finish > 0 ? H.resultHtml(r, ['pos', 'of', 'up', 'down', 'same', 'ir'])    // W15-E: the iR change as REVIEW shows it, after FROM Pn
        : r.isRace ? '<b class="kind">Race</b>'
        : r.best > 0 ? '<b class="lapt">' + esc(F.lap(r.best)) + '</b><span class="pl">' + esc(F.sessionName(r.type) + DOT + nl) + '</span>'
        : '<b class="kind pq">' + esc(F.sessionName(r.type)) + '</b><span class="of laps">' + esc(nl) + '</span>';
      // P2 (item 16): the one short form, TODAY 20:54 / YESTERDAY 22:50 / SAT 5 DEC 18:15; no orphan separator when a part is missing
      // (the time is its own label span: "Lime Rock" and "THU 12 NOV 05:00" are two labels, not one six-word line)
      const tr = F.trackShort(r.track), wh = F.whenShort(r.startMs, now), when = wh && wh !== F.none ? '<span class="wh">' + esc(wh) + '</span>' : '';
      const detail = tr && when ? esc(tr) + DOT + when : tr ? esc(tr) : when;
      return '<button type="button" class="mr" data-id="' + esc(r.id) + '" data-at="' + (+r.startMs || 0) + '"><span class="res">' + head + '</span>' +
        '<span class="d">' + detail + '</span></button>';
    }).join('');
  },
  // a drive MY RACES lists: a race he raced (not an abandoned restart) or a session with at least one lap (P2 items 1 and 4)
  counts(r) { const F = H.ctx.Fmt; return !!r && (r.isRace ? !(F.abandoned && F.abandoned(r)) : (r.laps || 0) >= 1); },
  // the one result line (Fmt.result, decision 12) as spans with HOME's classes; kinds: only those listed
  resultHtml(r, kinds) {
    return H.ctx.Fmt.result(r).filter(p => !kinds || kinds.indexOf(p.k.split(' ')[0]) >= 0)
      .map(p => (p.k === 'pos' ? '<b class="pos">' : '<span class="' + p.k + '">') + (p.k.split(' ')[0] === 'ir' ? H.irText(p.t) : esc(p.t)) + (p.k === 'pos' ? '</b>' : '</span>')).join('');
  },
  // W16-E: the sign of an iR change sits in its own box of one fixed width (CSS .sg), so the gap from "iR" to the first digit is the same
  // for + and the wider U+2212 minus. "iR EST +41" stays the text (W46-B: the change is an estimate); a 0 has no sign and no box.
  irText(t) {
    const m = /^(iR (?:EST )?)?([+−])(\d+)$/.exec(t);
    return m ? esc(m[1] || '') + '<span class="sg">' + m[2] + '</span>' + m[3] : esc(t);
  },
  // H1 the result tile after a drive (1000x audit top-20 #10), labels and numbers only: the kind; the finish large with places gained;
  // incidents and the iRating change when known; the best lap against his PB in that car there (green with PB when this drive set it).
  // A practice or qualifying: its laps instead of a finish. Unknown values are left out, a race with no result yet shows P–.
  tile(a) {
    // W46-C: the kind says which race: OFFICIAL · GR86 CUP, AI RACE or RACE (Fmt.raceKind); a practice or qualifying its session name
    const F = H.ctx.Fmt, kind = a.isRace ? F.raceKind(a) : F.sessionName(a.type);
    let h = '<div class="tl">' + esc(kind) + '</div>';
    // H2: the place row is Fmt.result's (P3 /19 ▲6), the same line as RACES and REVIEW; under it SOF 1450 (an official race, W46-C: the
    // place row has no room once it reads P12 · FROM P20), the incidents and iR
    if (a.isRace) h += '<div class="tp">' + H.resultHtml(a, ['pos', 'of', 'up', 'down', 'same']) + '</div>';
    const chips = [];
    if (!a.isRace) chips.push('<span>' + (a.laps || 0) + ' laps</span>');
    F.result(a).filter(p => /^(sof|inc|ir)/.test(p.k)).forEach(p => chips.push(p.k === 'sof' ? '<span class="sof">' + esc(p.t) + '</span>' : p.k === 'inc' ? '<span class="inc">' + esc(p.t) + '</span>'
      : '<span class="' + p.k + '"><i>iR EST</i>' + H.irText(p.t.replace(/^iR (EST )?/, '')) + '</span>'));
    if (chips.length) h += '<div class="tc">' + chips.join('') + '</div>';
    if (a.best > 0) {
      const same = a.pb > 0 && Math.abs(a.pb - a.best) < 0.0005;
      h += '<div class="tb"><span class="best' + (a.pbNew ? ' pb' : '') + '">' + F.lap(a.best) + '</span>' +
        (a.pbNew && (same || !(a.pb > 0)) ? '<span class="pbtag">PB</span>' : a.pb > 0 && !same ? '<span class="pbref">PB ' + F.lap(a.pb) + '</span>' : '') + '</div>';
    }
    return h + '<button type="button" class="btn" data-at="' + (+a.startMs || 0) + '">Review</button>';
  },

  // ---- the RIG band: one line from the doctor's cached result and the apps ----
  apps() { const m = {}; ((H.st.health && H.st.health.apps) || []).forEach(x => { m[x.id] = x; }); return m; },
  drawRig() {
    const z = H.$('.rig'); if (!z) return;
    const dot = z.querySelector('.dot'), line = z.querySelector('.line'), fix = z.querySelector('.fix');
    const apps = H.apps(), doc = H.st.doctor || null;
    // H2 (critique-pages 1.6): all good is RIG READY and how many of the seven it checked (7/7), no app list; a fault is its name in
    // the loss colour (FLAG LIGHTS OFF) with FIX IT. Words in caps, no sentences.
    let say = null, bad = false, canFix = false, warn = false;   // (the caps are the stylesheet's: the words stay plain here)
    if (!H.online) { dot.className = 'dot off'; fix.hidden = true; line.innerHTML = '<span class="w">Dashboard off</span>'; return; }
    if (doc && doc.running) { dot.className = 'dot off'; line.innerHTML = '<span class="w">Checking</span>'; fix.hidden = false; fix.disabled = true; fix.textContent = 'Fix'; return; }
    const df = docFault(doc), ask = docAsk(doc);
    if (apps.ui && apps.ui.state !== 'ok') { say = '<span class="bad">Rig off</span>'; bad = true; }
    else if (ask) { say = '<span class="bad" data-copy="doctor">' + esc(ask) + '</span>'; bad = true; }          // only he can do this one: the label, no FIX
    else {
      // G1: the flag lights (SimHub), the wheel and the ButtKicker apps count too: no RIG READY while one is down
      const offApp = ['deck', 'cc', 'overlays', 'simhub', 'wheel', 'sensit'].map(k => apps[k]).find(x => x && x.state !== 'ok');
      if (offApp) { say = '<span class="bad">' + esc(offApp.name) + ' ' + (offApp.state === 'profile' ? 'profile' : 'off') + '</span>'; bad = true; canFix = offApp.state !== 'profile'; H.fixId = APP_FIX[offApp.id] || offApp.id; }
      else if (df) {
        // W31-A: the first Doctor finding that is not ok in its label: warn amber, bad red; FIX only when the Doctor can mend it
        say = '<span class="' + (df.tone === 'bad' ? 'bad' : 'warn') + '" data-doc="' + esc(df.id) + '">' + esc(df.label) + '</span>' + (df.more ? ' <span class="n">+' + df.more + '</span>' : '');
        bad = df.tone === 'bad'; warn = !bad; canFix = df.fix; H.fixId = df.id;
      } else {
        // S1/I7: the night check's unfixed finding (an older irdash without the nightly part: nothing changes)
        const nf = nightFault(H.st.nightly, doc);
        if (nf) { say = '<span class="bad" data-night="1">' + esc(nf.name) + '</span>' + (nf.more ? ' <span class="n">+' + nf.more + '</span>' : ''); bad = true; canFix = true; H.fixId = ''; }
        else if (nightNotDone(H.st.nightly, Date.now())) { say = '<span class="warn" data-night="skip">Night not done</span>'; warn = true; }
      }
    }
    if (!say) { const n = rigCount(apps); say = '<span class="ok">Rig ready</span>' + (n ? ' <span class="n">APPS ' + n + '</span>' : ''); }
    // the Doctor's answer to the FIX press (its own `say`: FIXING, CHECKING, NOT FIXED, WAITING · PC IN USE) shows on the button for 6 s
    const answer = H.fixSay && Date.now() < H.fixSayUntil ? H.fixSay : '';
    dot.className = 'dot' + (bad ? ' bad' : warn ? ' warn' : '');
    line.innerHTML = say; H.say = say;
    fix.hidden = !canFix; fix.textContent = answer || 'Fix';
    fix.disabled = H.ctx.kidsOn() || !!H.rig().sessionOn || !!answer || Date.now() - H.fixAt < 6000;
  },
  // FIX: the doctor checks again and makes the fixes it safely can (it never acts while a session is on); it says "Checking the rig" on
  // its own push while it runs. W31-A: one route, /api/do doctorfix with the item's id (doctorcheck only for a night finding, which has no
  // item); irdash answers JSON at once with its `say`, which the button shows for 6 s (a throttled or refused fix is never silent)
  async fix() {
    const b = H.$('.fix'); if (!b || b.disabled) return;
    H.fixAt = Date.now(); b.disabled = true;
    const c = H.fixId ? 'doctorfix' : 'doctorcheck', a = H.fixId || '';
    H.sent.push({ c: c, a: a });
    let say = '';
    if (!H.dry) {
      try {
        const r = await H.ctx.data.fetch('/api/do?c=' + c + (a ? '&a=' + encodeURIComponent(a) : ''));
        const j = JSON.parse(await r.text()); say = j && typeof j.say === 'string' ? j.say.toUpperCase() : '';
      } catch (e) { say = ''; }
    }
    if (!say || !H.el) return;
    H.fixSay = say; H.fixSayUntil = Date.now() + 6000; H.drawRig();
    setTimeout(() => { if (H.el) H.drawRig(); }, 6100);
  },

  // ---- the one button: RIG ON when the iRacing UI is off; DRIVE (the deck's GO) once a session is loaded; else what irdash's MY DRIVE
  // pick says (H2, decision 7, the same as the deck's DRIVE key): DRIVE with the next race's car and track (within the hour, he owns
  // them) or DRIVE AGAIN with his last ones, short names under it; else START (test drive the last one). H1: no polling and no
  // sentence. While DRIVE runs, the button says the step it is on in two words (CHOOSING CAR, OPENING IRACING, LOADING, IN THE CAR),
  // read from MY DRIVE's phase in the state push; a failure names that step in red beside the same gold button, which says RETRY. ----
  // "GR86 · Road America": never longer than 28 characters (the car gives way, then the track)
  sub(car, track) {
    const F = H.ctx.Fmt, t = F.trackShort(track).slice(0, 28);
    let c = F.carShort(car); const room = 28 - DOT.length - t.length;
    if (c.length > room) c = room >= 4 ? c.slice(0, room).trim() : '';
    return c ? c + DOT + t : t;
  },
  pick() {
    const apps = H.apps(), rig = H.rig(), p = (H.st.mydrive || {}).pick;
    // W8-D: a run HOME did not start (the deck's START, DRIVE, RACE in a Test Drive): MY DRIVE's own last phase (irdash's mydrive.run,
    // with when irdeck wrote it) is the busy word while it is newer than its step time; a failure names its step in red for a minute;
    // an older phase is ignored. HOME's own run (H.run) is follow()'s, as before. Without mydrive.run (an older irdash) nothing changes.
    const run = (H.st.mydrive || {}).run, again = (H.st.mydrive || {}).again, now = Date.now();
    if (run && num(run.at)) {
      if (H.run) H.failAt = run.at;                       // a failure in HOME's own run is follow()'s, never counted twice
      // W9-B (findings-pass-7 item 4): whether he is driving or not; START's SKIPPING 1/2 and 2/2 happen in the practice car
      else if (RUN_STEPS.includes(run.phase) && now - run.at < STEP_MS[run.phase]) {
        H.busyUntil = run.at + STEP_MS[run.phase]; H.busyWord = STEP[run.phase]; H.deckAt = run.at; H.deckStep = run.phase;
      } else {
        if (H.deckAt) { H.busyUntil = 0; H.deckAt = 0; }
        if (run.phase === 'failed' && now - run.at < 60000 && run.at !== H.failAt) {
          const m = String(run.msg || ''), guess = /race/i.test(m) ? 'skipping' : /car/i.test(m) ? 'joining' : /load/i.test(m) ? 'loading' : 'setup';
          // W8-E: iRacing's Summary named another race (or Last Settings had none): FAILED · SUMMARY, the deck's own word for it
          H.failAt = run.at; H.failStep = /summary/i.test(m) ? 'Summary' : STEP[H.deckStep || guess]; H.failUntil = run.at + 60000;
        }
        H.deckStep = '';
      }
    }
    if (!H.online) return { key: 'rig-on', label: 'Rig on', off: 'Dashboard off' };
    if (!H.st.health) return null;
    let act;
    const up = H.upcoming(), soon = officialSoon(up, H.now()), F = H.ctx.Fmt;
    // P4: in a session that is not the official one (a Test Drive) inside the ten minutes, DRIVE goes grey (the deck's OFFICIAL key
    // quits and opens the series); in the official session itself DRIVE stays the way in
    // (iRacing's WeekendInfo.Official says which; without it, a session at the track of one of his races within the hour is that race's)
    const wi = H.st.session && H.st.session.WeekendInfo;
    const official = !!wi && (wi.Official != null && wi.Official !== '' ? +wi.Official === 1 : !!H.sessionSeries(wi.TrackDisplayName || wi.TrackName || ''));
    if (apps.ui && apps.ui.state !== 'ok') act = { key: 'rig-on', label: 'Rig on', busy: 'Turning on' };
    else if ((apps.sim && apps.sim.state === 'live') || rig.sessionOn)
      act = soon && !official ? { key: 'go', label: 'Drive', off: 'Official' + DOT + soon.left } : { key: 'go', label: 'Drive', busy: 'Getting in' };
    // W10-D: while the big number counts down (GREEN FLAG IN) the button does not say the time again: OFFICIAL over series · track
    // P4: OFFICIAL · 7 MIN opens iRacing's Official page on that series (irdash's ofdry: irdeck official register --dry, which only
    // finds the series and never registers); the practice pick returns once the race's start has passed
    else if (soon)
      act = { official: true, series: soon.id, label: countdown(Date.parse(up.t), H.now()).hero != null ? 'Official' : 'Official' + DOT + soon.left, sub: [F.seriesShort(up.series), F.trackShort(up.track)].filter(Boolean).join(DOT).slice(0, 40), busy: 'Opening iRacing' };
    // W49: the season is over and its new PDF is on this PC (Downloads or data\official): LOAD reads it (irdash /official/import)
    else if (canLoad(H.off)) act = { load: true, label: 'Load', sub: 'New season', busy: 'Loading' };
    // W8-E: his newest drive is the AI weekend he just quit (under 12 h, nothing since, no failure since): AGAIN runs it once more
    // (irdeck airace again: Single Race, Last Settings, Race, on to the race car). No line of its own: W8-P's aiLine names it.
    // a fresh failure shows on this same button (RETRY, Failed · step: drawButton), so FAILED comes before AGAIN as on the deck
    else if (again && again.ok === true) act = { again: true, mode: 'aiagain', label: 'Again', car: again.car, track: again.track, busy: STEP.setup };
    else if (p &&(p.mode === 'race' || p.mode === 'again') && p.car && p.track)
      // P3 (findings-pass-3 item 16): inside the race hour DRIVE practises the race's car there, and its line says so first
      act = { drive: true, mode: p.mode, label: p.mode === 'race' ? 'Drive' : 'Drive again', car: p.car, track: p.track, layout: p.layout || '', pre: p.mode === 'race' ? 'Practice' : '', sub: H.sub(p.car, p.track), busy: STEP.pick };
    else act = { key: 'test-drive-last', label: 'Start', busy: 'Loading' };
    if (H.ctx.kidsOn()) act.off = 'Kids mode on';
    return act;
  },
  drawButton() {
    const b = H.$('.one'), f = H.$('.rig .fail'), g = H.$('.rig .gain'); if (!b) return;
    const act = H.pick(); H.act = act;
    if (g) { g.hidden = true; g.textContent = ''; }
    if (!act) { b.hidden = true; if (f) f.hidden = true; return; }
    b.homeAct = act;
    const now = Date.now(), busy = !!H.run || now < H.busyUntil, failed = !busy && !act.off && now < H.failUntil;
    // offline or kids mode: flat grey, saying why, so it never looks half pressable
    b.hidden = false; b.className = 'btn gold one' + (act.off ? ' off' : busy ? ' busy' : failed ? ' failed' : '');
    b.disabled = !!act.off || busy;
    b.setAttribute('data-car', act.car || ''); b.setAttribute('data-track', act.track || ''); b.setAttribute('data-mode', act.mode || '');
    b.setAttribute('data-step', H.run ? H.run.step : '');
    const word = H.run ? STEP[H.run.step] : (H.busyWord || act.busy || '');
    const label = act.off ? act.label : busy ? word : failed ? 'Retry' : act.label;
    // an AI weekend pick without a line of its own: what Paddock knows of the race he is about to start (aiLine)
    let own = act.sub || '';
    if (!own && !act.off && act.mode === 'aiagain') { H.loadAi(); own = aiLine(H.ctx.Fmt, act, H.ai, (H.st.mydrive || {}).pick); }
    const sub = act.off ? act.off : busy ? '' : own;
    // P3: the race hour's PRACTICE is its own word ahead of the car and track (a label, then the names)
    const pre = !act.off && !busy && act.pre ? '<b class="pre">' + esc(act.pre) + '</b>' + DOT : '';
    b.innerHTML = esc(label) + (sub ? '<span>' + pre + esc(sub) + '</span>' : '');
    if (f) { f.hidden = !failed; f.textContent = failed ? 'Failed' + DOT + H.failStep : ''; }
    if (H.mineShown !== H.mineMax()) H.drawMine();
    // W9-B (idea 2): the pick's PB · OPT · FIND under the button, only for a DRIVE pick at rest (never with the AI line, a step word,
    // a reason it is grey or RETRY)
    // irdash's gainPick is the pick's own row (mydrive.cs GainPickJson); "gain" (the overall best) counts only when it is the pick's car and track
    const md = H.st.mydrive || {};
    const calm = act.drive && !act.off && !busy && !failed;
    // W10-D: no gain row: PB <best or –> · <n> DRIVES from the pick's row in /mydrive all (never a blank line once he has a drive here)
    const gl = calm ? gainLine(H.ctx.Fmt, md.gainPick, act) || gainLine(H.ctx.Fmt, md.gain, act) || driveLine(H.ctx.Fmt, md.all, H.home && H.home.pbs, act) : '';
    if (g && gl) { g.textContent = gl; g.hidden = false; }
    // the label changes back by itself when the busy or failed time is over (no timer while nothing happens)
    clearTimeout(H.wake);
    const until = H.run ? 0 : busy ? H.busyUntil : failed ? H.failUntil : 0;
    if (until) H.wake = setTimeout(() => { if (H.el) H.drawButton(); }, until - now + 20);
  },

  // W49: the newest season PDF on this PC into the schedule (tests: dry = recorded, not sent)
  async importPdf() {
    H.sent.push({ c: 'import', a: '' });
    if (H.dry) return null;
    try { const r = await H.ctx.data.fetch('/official/import'); return JSON.parse(await r.text()); } catch (e) { return null; }
  },
  // one irdash call, the same ones the deck makes (tests: dry = recorded, not sent)
  async send(c, a) {
    H.sent.push({ c: c, a: a || '' });
    if (H.dry) return true;
    try { await H.ctx.data.fetch('/api/do?c=' + encodeURIComponent(c) + (a ? '&a=' + encodeURIComponent(a) : '')); return true; } catch (e) { return false; }
  },
  async go(pressedAct) {
    const act = pressedAct || H.act;
    if (!act || act.off || H.ctx.kidsOn() || H.run || Date.now() < H.busyUntil) return;
    H.failUntil = 0; H.failStep = '';
    if (act.official) {
      H.busyUntil = Date.now() + 25000; H.busyWord = act.busy; H.offSeq = +((H.st.keymsg || {}).seq) || 0; H.drawButton();
      // the series page when irdash named the series; else the OFFICIAL key's own press (the Official page)
      if (/^o[0-9a-f]{8}$/.test(act.series || '')) await H.send('ofdry', act.series); else await H.send('key', 'official');
      return;
    }
    // W49 LOAD: one GET; irdash answers at once (LOADED, NOT A SEASON PDF, NO PDF); the schedule is read again fresh
    if (act.load) {
      H.busyUntil = Date.now() + 20000; H.busyWord = act.busy; H.drawButton();
      const j = await H.importPdf();
      H.busyUntil = 0; H.loadSay = j && j.ok === false && j.say ? String(j.say).toUpperCase() : ''; H.loadSayUntil = Date.now() + 6000;
      await H.loadOfficial(true);
      if (H.el) { H.drawButton(); setTimeout(() => { if (H.el) H.drawNow(); }, 6100); }
      return;
    }
    // W8-E AGAIN: one call; irdeck's phases (mydrive.run) carry the button's words from there (OPENING IRACING ... IN THE CAR)
    if (act.again) { H.busyUntil = Date.now() + STEP_MS.start; H.busyWord = act.busy; H.drawButton(); await H.send('airace', 'again'); return; }
    if (!act.drive) { H.busyUntil = Date.now() + 25000; H.busyWord = act.busy; H.drawButton(); await H.send('key', act.key); return; }
    // DRIVE / DRIVE AGAIN: one call; irdash's MY DRIVE pick chooses the car and track and starts it (the deck's DRIVE key the same).
    // An old failure still on show (MY DRIVE keeps it 20 s) must not count as this press's result.
    const m = H.st.mydrive || {};
    H.run = { car: act.car, track: act.track, step: '', stale: m.phase === 'failed' ? (m.msg || '') : null, ran: false };
    H.step('pick');
    await H.send('mddrive', '');
  },
  // one step: its word on the button and its own watchdog (one timer, reset by every step; a step irdash never leaves has failed)
  step(s) {
    if (!H.run) return;
    H.run.step = s; clearTimeout(H.runTimer);
    H.runTimer = setTimeout(() => H.runFail(), STEP_MS[s] || 60000);
    H.drawButton();
  },
  // every mydrive (or rig) push while DRIVE runs
  // (a run HOME did not start has no H.run: pick() follows it from mydrive.run, W8-D)
  follow() {
    const r = H.run; if (!r) return;
    const m = H.st.mydrive || {}, rig = H.rig();
    if (m.driving || rig.driving) return H.runDone();
    if (m.phase === 'failed' && (r.ran || (m.msg || '') !== r.stale)) return H.runFail();
    if (/^(setup|loading|skipping|joining)$/.test(m.phase || '')) {
      r.ran = true;
      if (m.phase !== r.step) H.step(m.phase);
      if (m.phase === 'joining' && !m.busy) H.runDone();
      return;
    }
    // irdash has taken it (its START lane is busy: choosing, then starting): OPENING IRACING
    if (m.busy === 'start') { r.ran = true; if (r.step === 'pick') H.step('start'); return; }
    if (r.ran && !m.busy && m.phase !== 'failed') H.runDone();          // finished without a failure
  },
  runDone() { clearTimeout(H.runTimer); H.run = null; H.busyUntil = 0; H.drawButton(); },
  runFail() {
    const s = H.run ? H.run.step : 'start';
    clearTimeout(H.runTimer); H.run = null; H.busyUntil = 0;
    H.failStep = STEP[s] || STEP.start; H.failUntil = Date.now() + 60000;
    H.drawButton();
  },

  // ---- drawing ----
  draw() {
    if (!H.el) return;
    H.drawNow(); H.drawMine(); H.drawRig(); H.drawButton(); H.second();
  },
  // once a second: the clock's ring (none while a session is loaded; never a readout), the countdown hero, rows that have just
  // passed, the end of the card
  second() {
    if (!H.el) return;
    const now = H.now(), up = H.upcoming(), cd = H.rig().sessionOn ? countdown(NaN, now) : countdown(up ? Date.parse(up.t) : NaN, now);
    const ring = cd.ring == null ? null : Math.round(cd.ring * 1000) / 1000;
    // P2 (item 19): the clock draws the ring from its minute hand to the start minute (target), shrinking as the hand arrives
    if (Clock && Clock.set && ring !== H.shownRing) { H.shownRing = ring; Clock.set({ ring: ring, target: ring == null || !up ? null : Date.parse(up.t), readout: null }); }
    const box = H.$('.now .rows');
    if (box && box.querySelector('[data-t]')) {
      const big = box.querySelector('.nx.big'), want = up ? String(Date.parse(up.t)) : '';
      const stale = (big ? big.dataset.t : '') !== want || (cd.hero != null) !== H.shownHero ||
        [...box.querySelectorAll('.nx')].some(x => !x.classList.contains('past') && +x.dataset.t <= now);
      if (stale) H.drawNow();
      else if (cd.hero != null) { const v = box.querySelector('.nx.big .v'); if (v && v.dataset.v !== cd.hero + cd.unit) { v.dataset.v = cd.hero + cd.unit; v.innerHTML = heroHtml(cd); } }
    }
    // P4: the gold button follows the official window (OFFICIAL · 7 MIN, a minute at a time; DRIVE again once the start has passed)
    if (H.act && H.st.health) { const a = H.pick(); if (a && (a.label !== H.act.label || (a.off || '') !== (H.act.off || '') || !!a.official !== !!H.act.official)) H.drawButton(); }
    // retry /official if still unloaded at boot (every 10 s), or after the shown race has started (every 60 s)
    if ((!H.off || !H.off.loaded) && now - H.offAsked > 10000) H.loadOfficial(true);
    else if (H.off && H.off.loaded && !up && H.races().length && now - H.offAsked > 60000) H.loadOfficial();
    const card = H.$('.after');
    if (card && !card.hidden && !H.afterDrive()) H.drawMine();
  }
};

export const Home = H;          // tests reach the button logic and the clock through this
export const Mem = { get: () => Object.assign({}, mem), load: memLoad,       // tests: reset = a fresh page (a reload starts from sessionStorage)
  reset: () => Object.assign(mem, { seen: false, driving: false, driveEnd: 0, newestId: '', newestAt: 0, sessionOn: false, sessionSince: 0 }) };
export default {
  name: 'home', title: 'HOME',
  mount(el, ctx) { H.mount(el, ctx); },
  unmount() { H.unmount(); },
  onState(state, changed) { H.onState(state, changed); }
};
