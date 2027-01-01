/* HOME V2 (Telemetry Precision): 3-column motorsport command deck without 720px analog clock.
   Left (32%): Next Official Race Hero + Real-World Motorsport Weekend Card (weather + AI Race / Practice).
   Center (38%): Studio Car Showcase + Active Livery & Trading Paints pill + PB/OPT/FIND telemetry + Career Strip + Launch Bar.
   Right (30%): Post-Drive Hero & 60 Hz Physics Coach Card + Steward Protest Alert Card + Last 5 Drives Feed.
   Exports all pure helpers used by rig.js and tests. */
const DOT = ' · ';
const AFTER_MS = 10 * 60 * 1000;
const MEM_KEY = 'paddock.home';
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const num = x => typeof x === 'number' && isFinite(x);

// Repair double-encoded UTF-8 mojibake (e.g. "AutÃ³dromo" -> "Autódromo", "NÃ¼rburgring" -> "Nürburgring")
const CP1252_REV = { 0x20AC: 0x80, 0x201A: 0x82, 0x0192: 0x83, 0x201E: 0x84, 0x2026: 0x85, 0x2020: 0x86, 0x2021: 0x87, 0x02C6: 0x88, 0x2030: 0x89, 0x0160: 0x8A, 0x2039: 0x8B, 0x0152: 0x8C, 0x017D: 0x8E, 0x2018: 0x91, 0x2019: 0x92, 0x201C: 0x93, 0x201D: 0x94, 0x2022: 0x95, 0x2013: 0x96, 0x2014: 0x97, 0x02DC: 0x98, 0x2122: 0x99, 0x0161: 0x9A, 0x203A: 0x9B, 0x0153: 0x9C, 0x017E: 0x9E, 0x0178: 0x9F };
export function fixUtf8(s) {
  if (s == null) return '';
  const str = String(s);
  if (!/[\u00C2\u00C3\u00E2\u00F0]/.test(str)) return str;
  try {
    const bytes = new Uint8Array(str.length);
    for (let i = 0; i < str.length; i++) {
      const code = str.charCodeAt(i);
      if (code <= 0xFF) bytes[i] = code;
      else if (CP1252_REV[code] != null) bytes[i] = CP1252_REV[code];
      else return str;
    }
    const out = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
    return out && out.length < str.length ? out : str;
  } catch (e) { return str; }
}

// ---------------------------------------------------------------- pure helpers (shared with rig.js & tests)
const HERO_S = 3600;
export function countdown(startMs, nowMs) {
  if (!num(startMs) || !num(nowMs)) return { secs: null, hero: null, unit: '', ring: null };
  const secs = Math.floor((startMs - nowMs) / 1000);
  if (secs <= 0 || secs > HERO_S) return { secs: secs, hero: null, unit: '', ring: null };
  return Object.assign({ secs: secs, ring: secs <= 1800 ? 1 - secs / 1800 : null }, window.Fmt.left(secs));
}
const heroHtml = cd => esc(cd.hero) + (cd.unit ? '<span class="u">' + esc(cd.unit) + '</span>' : '');
export function localTime(ms) { return window.Fmt.timeOfDay(ms); }
export function localDay(ms, nowMs) {
  const d = new Date(ms), n = new Date(nowMs), key = x => x.getFullYear() + '-' + x.getMonth() + '-' + x.getDate();
  if (key(d) === key(n)) return 'Today';
  const t = new Date(n); t.setDate(t.getDate() + 1); if (key(d) === key(t)) return 'Tomorrow';
  const y = new Date(n); y.setDate(y.getDate() - 1); if (key(d) === key(y)) return 'Yesterday';
  return window.Fmt.date(d, true);
}
export function place(r, from) {
  if (!r || !(r.finish > 0)) return '';
  const of = r.field > 0 ? ' of ' + r.field : '';
  return 'P' + r.finish + (from && r.start > 0 ? ' from P' + r.start : of);
}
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
const placeWords = s => new Set(String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().split(/[^a-z0-9]+/).filter(w => w.length >= 4 && !window.Fmt.TRACK_FILLER.has(w)));
export function sameTrack(a, b) { const B = placeWords(b); for (const w of placeWords(a)) if (B.has(w)) return true; return false; }
const lc = s => String(s || '').trim().toLowerCase();
export function bestHere(pbs, car, track, layout) {
  if (!Array.isArray(pbs) || !car || !track) return null;
  const sameCar = p => lc(p.car) === lc(car) || (lc(p.car).length > 3 && lc(car).length > 3 && (lc(p.car).indexOf(lc(car)) >= 0 || lc(car).indexOf(lc(p.car)) >= 0));
  const hits = pbs.filter(p => p && p.best > 0 && sameCar(p) && sameTrack(p.track + ' ' + (p.config || ''), track + ' ' + (layout || '')));
  if (!hits.length) return null;
  if (!layout) return hits[0];
  return hits.find(p => lc(p.config) === lc(layout)) || hits.find(p => !lc(p.config)) || null;
}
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
  const at = Date.parse(n.at || ''), ran = doc && doc.ranAt ? Date.parse(doc.ranAt) : NaN;
  if (isFinite(at) && isFinite(ran) && ran > at && !(doc.bad > 0) && !(doc.items || []).some(i => i.state && i.state !== 'ok' && i.state !== 'warn')) return null;
  return { name: (names && names[0]) || 'Night check', more: Math.max(0, open - 1) };
}
const DOC_LABEL = {
  overlays_visible: 'OVERLAYS HIDDEN', overlays_running: 'OVERLAYS OFF', crewchief: 'SPOTTER OFF', simhub: 'FLAG LIGHTS OFF',
  simhub_profile: 'FLAG PROFILE', wheel: 'WHEEL OFF', sensit: 'HAPTICS OFF', streamdeck: 'STREAM DECK OFF', irdash: 'PADDOCK', screens: 'SCREENS',
  graphics: 'GRAPHICS', disk: 'DISK LOW', telemetry: 'TELEMETRY OFF', sim_priority: 'SIM PRIORITY', onedrive: 'ONEDRIVE', timings: 'TIMINGS',
  performance: 'FRAME RATE', schedule: 'SCHEDULE OLD'
};
export const DOC_FIXABLE = ['overlays_running', 'crewchief', 'streamdeck', 'onedrive', 'simhub', 'wheel', 'sensit', 'schedule'];
export const APP_FIX = { deck: 'streamdeck', cc: 'crewchief', overlays: 'overlays_running' };
export function docLabel(it) {
  if (!it) return '';
  if (typeof it.short === 'string' && it.short) return it.short.toUpperCase();
  if (it.id === 'disk') { const m = /(\d+(?:\.\d+)?)\s*GB free/i.exec(it.detail || ''); if (m) return 'DISK ' + Math.round(+m[1]) + ' GB'; }
  if (it.id === 'voice') { const d = String(it.detail || '').trim().toUpperCase(); return 'VOICE' + DOT + (/^[A-Z ]{3,14}$/.test(d) ? d : 'KEY NEEDED'); }
  return DOC_LABEL[it.id] || String(it.id || 'CHECK').replace(/_/g, ' ').toUpperCase();
}
export function docFixable(it) { return !!it && (typeof it.fixable === 'boolean' ? it.fixable : DOC_FIXABLE.includes(it.id)); }
export function isParkedNoMic(it) { return !!it && it.id === 'voice' && /no\s*mic/i.test(String(it.detail || it.short || '')); }
export function docFault(doc) {
  const bad = ((doc && doc.items) || []).filter(i => i && i.state && i.state !== 'ok');
  if (!bad.length) return null;
  const f = bad.find(i => i.state === 'bad') || bad[0];
  return { id: f.id, label: docLabel(f), tone: f.state === 'bad' ? 'bad' : 'warn', fix: docFixable(f), more: bad.length - 1 };
}
export function docAsk(doc) {
  const it = ((doc && doc.items) || []).find(i => i && i.ask), t = String((doc && doc.ask) || (it && it.ask) || '');
  if (!t) return '';
  if (t === t.toUpperCase() && /[A-Z]/.test(t) && t.length <= 40) return t;
  const g = /(\d+)\s*GB/i.exec(t); if (g) return 'DISK ' + g[1] + ' GB LEFT';
  const w = /^(.*?)\s+would not start/i.exec(t);
  if (it && /OFF$/.test(DOC_LABEL[it.id] || '')) return DOC_LABEL[it.id].replace(/ OFF$/, '') + " WON'T START";
  if (w) return w[1].toUpperCase() + " WON'T START";
  return it ? docLabel(it) : 'CHECK THE RIG';
}
export function nightNotDone(n, nowMs) {
  if (!n || n.ok) return false;
  const body = String(n.text || '').replace(/^Rig check(\s+\d\d:\d\d)?:\s*/, '');
  if (!(n.skipped || n.failed || /^skipped/.test(body) || /^did not finish/.test(body))) return false;
  const at = Date.parse(n.at || '');
  return isFinite(at) && num(nowMs) && nowMs - at >= 0 && nowMs - at < 24 * 3600e3;
}
const OFFICIAL_S = 600;
export function officialSoon(race, nowMs) {
  if (!race || !race.t || !num(nowMs)) return null;
  const secs = Math.floor((Date.parse(race.t) - nowMs) / 1000);
  if (!(secs > 0 && secs <= OFFICIAL_S)) return null;
  return { secs: secs, left: window.Fmt.left(secs).text, id: race.id || '' };
}
export function offParts(o, F) {
  if (!o || !o.loaded) return ['NO SCHEDULE'];
  const st = o.status || (o.season && o.season.over ? 'over' : 'off');
  if (st === 'over') return o.pdf ? ['NEW SEASON', 'LOAD'] : ['SEASON OVER', 'NEW SEASON SOON'];
  if (st === 'track') { const t = String((F && F.trackShort ? F.trackShort(o.statusTrack || '') : o.statusTrack) || '').toUpperCase(); return t ? ['TRACK NOT OWNED', t] : ['TRACK NOT OWNED']; }
  if (st === 'other' || st === 'race') return [];
  return ['OFF WEEK', 'NO RACE'];
}
export function canLoad(o) { return !!(o && o.loaded && o.pdf && (o.status === 'over' || (!o.status && o.season && o.season.over))); }
export const RIG_APPS = ['ui', 'deck', 'cc', 'overlays', 'simhub', 'wheel', 'sensit'];
export function rigCount(apps) {
  const seven = RIG_APPS.filter(k => apps && apps[k]);
  return seven.length ? seven.filter(k => apps[k].state === 'ok').length + '/' + seven.length : '';
}
export function gainLine(F, gain, act) {
  if (!gain || !act || !act.car || !act.track || !(gain.pb > 0) || !(gain.theoretical > 0) || !num(gain.gap) || gain.gap <= 0) return '';
  if (lc(gain.car) !== lc(act.car) || !sameTrack(gain.track, act.track)) return '';
  if (gain.layout && act.layout && lc(gain.layout) !== lc(act.layout)) return '';
  return ['PB ' + F.lap(gain.pb), 'OPT ' + F.lap(gain.theoretical), 'FIND ' + F.time(gain.gap)].join(DOT);
}
export function driveLine(F, all, pbs, act) {
  if (!Array.isArray(all) || !act || !act.car || !act.track) return '';
  const row = all.find(r => r && lc(r.car) === lc(act.car) && sameTrack(r.track, act.track));
  if (!row || !(row.n > 0)) return '';
  const pb = bestHere(pbs, act.car, act.track, act.layout);
  const n = row.n + (row.n === 1 ? ' drive' : ' drives');
  return pb ? ['PB ' + F.lap(pb.best), n].join(DOT) : n;
}

const STEP = { pick: 'Choosing car', start: 'Opening iRacing', setup: 'Opening iRacing', loading: 'Loading', skipping: 'Skipping', joining: 'In the car' };
const STEP_MS = { pick: 10000, start: 20000, setup: 150000, loading: 240000, skipping: 120000, joining: 90000 };
const RUN_STEPS = ['setup', 'loading', 'skipping', 'joining'];

// Resolve studio car image from /cars/manifest.json (iRacing CarPath or car screen name -> /cars/<key>.jpg)
const CAR_KEY_HINTS = [
  [/corvette.*z06|z06.*gt3/i, 'chevyvettez06rgt3'],
  [/mercedes.*amg.*gt3.*(evo|2020)/i, 'mercedesamgevogt3'],
  [/mercedes.*amg.*gt3/i, 'mercedesamggt3'],
  [/mercedes.*amg.*gt4/i, 'mercedesamggt4'],
  [/ferrari.*296.*gt3/i, 'ferrari296gt3'],
  [/ferrari.*296.*challenge/i, 'ferrari296challenge'],
  [/ferrari.*488.*gt3/i, 'ferrari488gt3'],
  [/ferrari.*499p/i, 'ferrari499p'],
  [/bmw.*m4.*gt3/i, 'bmwm4gt3'],
  [/bmw.*m4.*gt4/i, 'bmwm4evogt4'],
  [/bmw.*m2/i, 'bmwm2g87'],
  [/bmw.*z4/i, 'bmwz4gt3'],
  [/bmw.*(lmdh|hybrid.*v8)/i, 'bmwlmdh'],
  [/mustang.*gt3/i, 'fordmustanggt3'],
  [/mustang.*gt4/i, 'fordmustanggt4'],
  [/porsche.*992.*cup|911.*cup|911.*gt3.*cup/i, 'porsche9922cup'],
  [/porsche.*992.*gt3\s*r|911.*gt3\s*r/i, 'porsche992rgt3'],
  [/porsche.*rsr/i, 'porsche991rsr'],
  [/porsche.*718|cayman.*gt4/i, 'porsche718'],
  [/porsche.*963/i, 'porsche963gtp'],
  [/porsche.*mission/i, 'porschemissionr'],
  [/lamborghini.*gt3/i, 'lamborghinievogt3'],
  [/audi.*r8.*gt3/i, 'audir8lmsevo2gt3'],
  [/audi.*rs3/i, 'audirs3lmsgen2'],
  [/mclaren.*720s/i, 'mclaren720sgt3'],
  [/mclaren.*570s/i, 'mclaren570sgt4'],
  [/acura.*nsx.*gt3/i, 'acuransxevo22gt3'],
  [/acura.*arx/i, 'acuraarx06gtp'],
  [/aston.*vantage.*gt3/i, 'amvantageevogt3'],
  [/aston.*vantage.*gt4/i, 'amvantagegt4'],
  [/cadillac.*v-?series/i, 'cadillacvseriesrgtp'],
  [/gr86/i, 'toyotagr86'],
  [/mx-?5|miata/i, 'globalmazdamx5cup'],
  [/civic.*type\s*r|honda.*civic/i, 'hondacivictyper'],
  [/elantra/i, 'hyundaielantracn7'],
  [/clio/i, 'renaultcliocup'],
  [/dirt.*street.*stock/i, 'dirtstreetstock'],
  [/street.*stock/i, 'streetstock'],
  [/dirt.*mini.*stock/i, 'dirtministock'],
  [/mini.*stock/i, 'ministock'],
  [/micro.*sprint/i, 'dirtmicrosprint'],
  [/legends.*ford|34.*coupe/i, 'legendsford34coupe'],
  [/pro[- ]?2\b|pro[- ]?2\s*(lite|truck)/i, 'pro2truck'],
  [/pro[- ]?4\b|pro[- ]?4\s*truck/i, 'pro4truck'],
  [/cross\s*car/i, 'crosscartn11'],
  [/formula\s*vee/i, 'formulavee'],
  [/ff\s*1600|ray.*1600/i, 'rayff1600'],
  [/super\s*formula\s*lights/i, 'superformulalights'],
  [/dallara.*dw12/i, 'dallaradw12'],
  [/dallara.*ir[- ]?01/i, 'dallarair01'],
  [/dallara.*ir18/i, 'dallarair18'],
  [/dallara.*f3/i, 'dallaraf3'],
  [/modified.*sk/i, 'modifiedsk'],
  [/spec\s*racer\s*ford/i, 'sccaspecracerford'],
  [/beetle/i, 'vwbeetlegrc']
];
export function resolveCarImage(carName, carPath, manifestKeys) {
  const have = new Set(Array.isArray(manifestKeys) ? manifestKeys : []);
  const norm = s => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '');
  const compact = s => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, '');
  if (carPath) {
    const k1 = norm(carPath), k2 = compact(carPath);
    if (!have.size || have.has(k1)) return '/cars/' + k1 + '.jpg';
    if (have.has(k2)) return '/cars/' + k2 + '.jpg';
  }
  if (carName) {
    for (const [rx, key] of CAR_KEY_HINTS) {
      if (rx.test(carName) && (!have.size || have.has(key))) return '/cars/' + key + '.jpg';
    }
    const c = compact(carName);
    if (have.size) {
      if (have.has(c)) return '/cars/' + c + '.jpg';
      const tokens = String(carName).toLowerCase().split(/[^a-z0-9]+/).filter(w => w.length >= 2);
      let best = '', bestScore = 0;
      for (const k of have) {
        let sc = 0;
        for (const t of tokens) if (k.indexOf(t) >= 0) sc += t.length;
        if (sc > bestScore && sc >= 6) { bestScore = sc; best = k; }
      }
      if (best) return '/cars/' + best + '.jpg';
    }
  }
  return '';
}

// Clean motorsport studio silhouette SVG fallback (strictly currentColor, zero raw color literals)
export function carFallbackSvg(carName) {
  const s = String(carName || '').toLowerCase();
  if (/pro[- ]?[24]|truck|off[- ]?road|f-?150|tundra|ram/.test(s)) {
    return '<svg class="car-sil" viewBox="0 0 180 64" fill="none" aria-hidden="true">' +
      '<path d="M18 42 L26 24 L74 20 L108 20 L124 30 L160 32 L164 42 Z" stroke="currentColor" stroke-width="2.5" fill="currentColor" fill-opacity="0.14"/>' +
      '<circle cx="48" cy="46" r="11" stroke="currentColor" stroke-width="3"/><circle cx="136" cy="46" r="11" stroke="currentColor" stroke-width="3"/>' +
      '<line x1="12" y1="58" x2="168" y2="58" stroke="currentColor" stroke-opacity="0.28" stroke-width="1.5"/></svg>';
  }
  if (/formula|dallara|indy|vee|1600|open|skip|usf|lotus\s*(49|79)/.test(s)) {
    return '<svg class="car-sil" viewBox="0 0 180 64" fill="none" aria-hidden="true">' +
      '<path d="M16 42 L32 34 L76 30 L104 28 L156 38 L166 42 L18 42 Z M22 24 L38 24 L36 34" stroke="currentColor" stroke-width="2.4" fill="currentColor" fill-opacity="0.14"/>' +
      '<circle cx="46" cy="45" r="10" stroke="currentColor" stroke-width="3"/><circle cx="138" cy="45" r="9.5" stroke="currentColor" stroke-width="3"/>' +
      '<line x1="12" y1="58" x2="168" y2="58" stroke="currentColor" stroke-opacity="0.28" stroke-width="1.5"/></svg>';
  }
  if (/sprint|midget|dirt|modified|cross/.test(s)) {
    return '<svg class="car-sil" viewBox="0 0 180 64" fill="none" aria-hidden="true">' +
      '<path d="M52 14 L120 12 L114 22 L58 22 Z M32 42 L56 26 L122 26 L148 38 L148 44 L32 44 Z" stroke="currentColor" stroke-width="2.4" fill="currentColor" fill-opacity="0.14"/>' +
      '<circle cx="52" cy="46" r="10" stroke="currentColor" stroke-width="3"/><circle cx="130" cy="46" r="11" stroke="currentColor" stroke-width="3"/>' +
      '<line x1="12" y1="58" x2="168" y2="58" stroke="currentColor" stroke-opacity="0.28" stroke-width="1.5"/></svg>';
  }
  return '<svg class="car-sil" viewBox="0 0 180 64" fill="none" aria-hidden="true">' +
    '<path d="M16 42 L26 30 L56 24 L104 22 L134 30 L162 34 L166 42 Z M20 26 L34 26 L30 32" stroke="currentColor" stroke-width="2.4" fill="currentColor" fill-opacity="0.14"/>' +
    '<circle cx="50" cy="45" r="9.5" stroke="currentColor" stroke-width="3"/><circle cx="134" cy="45" r="9.5" stroke="currentColor" stroke-width="3"/>' +
    '<line x1="12" y1="58" x2="168" y2="58" stroke="currentColor" stroke-opacity="0.28" stroke-width="1.5"/></svg>';
}

function parseDesignSwatches(designStr) {
  if (!designStr) return [];
  const parts = String(designStr).split(',').slice(1, 4);
  return parts.map(x => x.trim().replace(/^0x/i, '').replace(/^#/, '')).filter(x => /^[0-9a-f]{6}$/i.test(x));
}

// ---------------------------------------------------------------- memory across mounts
const mem = { seen: false, driving: false, driveEnd: 0, newestId: '', newestAt: 0, sessionOn: false, sessionSince: 0 };
function memLoad() { try { const s = JSON.parse(sessionStorage.getItem(MEM_KEY) || 'null'); if (s) Object.assign(mem, s); } catch (e) { } }
function memSave() { try { sessionStorage.setItem(MEM_KEY, JSON.stringify(mem)); } catch (e) { } }
let watching = null;
function watch(data) {
  if (watching === data) return; watching = data;
  data.on('state', observe);
}
function observe(st) {
  if (!st || !st.rig) return;
  const r = st.rig, now = H.now();
  if (!mem.seen) { mem.seen = true; mem.driving = !!r.driving; mem.sessionOn = !!r.sessionOn; memSave(); return; }
  let changed = false;
  if (!!r.driving !== mem.driving) {
    mem.driving = !!r.driving; changed = true;
    if (mem.driving) mem.newestAt = 0;
    else mem.driveEnd = now;
  }
  if (!!r.sessionOn !== mem.sessionOn) { mem.sessionOn = !!r.sessionOn; mem.sessionSince = mem.sessionOn ? now : 0; changed = true; }
  if (changed) memSave();
}

// ---------------------------------------------------------------- HOME V2 page
const H = {
  el: null, ctx: null, offs: [], tick: 0, wake: 0, st: {}, online: true,
  off: null, lib: null, home: null, rw: null, career: null, liveries: null, coaching: null, protests: null, carKeys: [],
  act: null, busyUntil: 0, failUntil: 0, failStep: '', busyWord: '', dry: false, sent: [],
  run: null, runTimer: 0, offAsked: 0, fixAt: 0, fixId: '', fixSay: '', fixSayUntil: 0,
  loadSay: '', loadSayUntil: 0, shownHero: undefined,

  now() { return Date.now(); },
  $(c) { return H.el ? H.el.querySelector(c) : null; },
  rig() { return (H.ctx && H.ctx.data.rig) || {}; },

  mount(el, ctx) {
    H.el = el; H.ctx = ctx; H.offs = []; H.shownHero = undefined;
    memLoad(); watch(ctx.data); observe(ctx.data.state);
    if (!document.querySelector('link[data-page="home"]')) {
      const l = document.createElement('link');
      l.rel = 'stylesheet';
      l.href = new URL('./home.css', import.meta.url).href;
      l.dataset.page = 'home';
      document.head.appendChild(l);
    }
    el.innerHTML =
      '<div class="home">' +
        '<div class="hm-col hm-left">' +
          '<section class="hm-card hm-next" aria-label="Next Official Race">' +
            '<div class="hm-head"><span class="hm-lbl" id="hmNextLbl">NEXT OFFICIAL</span><button type="button" class="hm-link" data-nav="garage:official">SCHEDULE →</button></div>' +
            '<div class="hm-next-body"></div>' +
          '</section>' +
          '<section class="hm-card hm-rw" aria-label="Real-World Weekend" hidden></section>' +
        '</div>' +
        '<div class="hm-col hm-center">' +
          '<section class="hm-fault" hidden><i class="dot bad"></i><p class="f-line"></p><button type="button" class="btn gold fix" hidden>FIX</button></section>' +
          '<section class="hm-card hm-hero" aria-label="Active Garage">' +
            '<div class="hm-stage">' +
              '<div class="hm-car-media"></div>' +
              '<div class="hm-stage-top">' +
                '<span class="hm-tag" id="hmComboKind">ACTIVE COMBO</span>' +
                '<div class="hm-stage-acts">' +
                  '<button type="button" class="hm-sr-pill" data-showroom="start" title="Showroom">SHOWROOM</button>' +
                  '<button type="button" class="hm-livery-pill" data-nav="garage:livery"></button>' +
                '</div>' +
              '</div>' +
              '<div class="hm-stage-foot">' +
                '<div class="hm-car-title"></div>' +
                '<div class="hm-track-sub"></div>' +
              '</div>' +
            '</div>' +
            '<div class="hm-telem"></div>' +
            '<div class="hm-career"></div>' +
            '<div class="hm-launch">' +
              '<button type="button" class="btn gold one"></button>' +
              '<span class="hm-fail" hidden></span>' +
              '<div class="hm-sub-acts">' +
                '<button type="button" class="btn hm-ai-go">AI RACE</button>' +
                '<button type="button" class="btn hm-of-go">OFFICIAL</button>' +
                '<button type="button" class="btn ghost hm-chg" data-nav="garage:mydrive">CHANGE COMBO →</button>' +
              '</div>' +
            '</div>' +
          '</section>' +
        '</div>' +
        '<div class="hm-col hm-right">' +
          '<section class="hm-card hm-protest" aria-label="Steward Protest Alert" hidden></section>' +
          '<section class="hm-card hm-coach" aria-label="Post-Drive and Physics Coach"></section>' +
          '<section class="hm-card hm-recent" aria-label="Last Sessions">' +
            '<div class="hm-head"><span class="hm-lbl">LAST SESSIONS</span><button type="button" class="hm-link" data-nav="review">DEBRIEF →</button></div>' +
            '<div class="hm-drives"></div>' +
          '</section>' +
        '</div>' +
      '</div>';

    H.bindEvents();
    const d = ctx.data;
    H.st = d.state || {}; H.online = d.online !== false;
    H.offs.push(d.on('online', on => { H.online = !!on; H.draw(); }));
    H.offs.push(d.onList('races', () => { H.loadLib(); H.loadCoaching(); H.loadProtests(true); }));
    H.offs.push(d.onList('sessions', () => { H.loadHome(); H.loadCareer(); H.loadCoaching(); }));
    H.loadAll();
    H.tick = setInterval(H.second, 1000);
    H.draw();
  },

  bindEvents() {
    const root = H.$('.home'); if (!root) return;
    root.addEventListener('click', e => {
      const nav = e.target.closest('[data-nav]');
      if (nav) {
        const [door, tab] = nav.dataset.nav.split(':');
        H.ctx.go(door, tab ? { tab } : {});
        return;
      }
      const rev = e.target.closest('[data-at]');
      if (rev) { H.ctx.go('review', { at: +rev.dataset.at || 0 }); return; }
      const ofOpen = e.target.closest('[data-of-open]');
      if (ofOpen) {
        if (H.ctx.kidsOn() || H.rig().sessionOn) return;
        const id = ofOpen.dataset.ofOpen;
        if (/^o[0-9a-f]{8}$/.test(id)) H.send('ofdry', id); else H.send('key', 'official');
        return;
      }
      const ofPrac = e.target.closest('[data-of-prac-id], [data-of-prac]');
      if (ofPrac) {
        if (H.ctx.kidsOn() || H.rig().sessionOn) return;
        const sid = ofPrac.dataset.ofPracId || '';
        H.send('mddrive', sid ? 'series:' + sid : '');
        return;
      }
      const rwBtn = e.target.closest('[data-rw]');
      if (rwBtn) {
        if (H.ctx.kidsOn() || H.rig().sessionOn || rwBtn.disabled) return;
        const mode = rwBtn.dataset.rw;
        const orig = rwBtn.textContent;
        rwBtn.disabled = true; rwBtn.textContent = 'STARTING';
        H.send('rwlaunch', mode);
        setTimeout(() => { if (rwBtn) { rwBtn.disabled = false; rwBtn.textContent = orig; } }, 5000);
        return;
      }
      const prAct = e.target.closest('[data-protest]');
      if (prAct) {
        const val = prAct.dataset.protest;
        H.send('protest', val).then(() => { if (val.indexOf('dismiss:') === 0) setTimeout(() => H.loadProtests(true), 400); });
        return;
      }
      const srBtn = e.target.closest('[data-showroom]');
      if (srBtn) {
        if (H.ctx.kidsOn() || H.rig().sessionOn || H.rig().driving) return;
        H.send('showroom', srBtn.dataset.showroom || 'start');
        return;
      }
    });
    H.$('.fix').addEventListener('click', () => H.fix());
    H.$('.one').addEventListener('click', () => H.go(H.$('.one').homeAct));
    H.$('.hm-ai-go').addEventListener('click', async () => {
      if (H.ctx.kidsOn() || H.rig().sessionOn) return;
      const c = H.activeCombo();
      const md = H.st.mydrive || {};
      const match = c && Array.isArray(md.all) ? md.all.find(r => r && lc(r.car) === lc(c.car) && sameTrack(r.track, c.track)) : null;
      H.busyUntil = Date.now() + 18000; H.busyWord = 'Starting AI race'; H.drawButton();
      if (match && match.id) await H.send('mdpick', match.id);
      await H.send('ailevel', 'start');
    });
    H.$('.hm-of-go').addEventListener('click', () => {
      if (H.ctx.kidsOn() || H.rig().sessionOn) return;
      const up = H.upcoming();
      if (up && /^o[0-9a-f]{8}$/.test(up.id || '')) H.send('ofdry', up.id);
      else H.send('ofrace', '');
    });
  },

  unmount() {
    clearInterval(H.tick); clearTimeout(H.wake); clearTimeout(H.runTimer); H.tick = 0; H.run = null;
    H.offs.forEach(f => { try { if (typeof f === 'function') f(); } catch (e) { } }); H.offs = [];
    H.el = null;
  },

  onState(st, ch) {
    H.st = st || {}; observe(H.st);
    const km = H.st.keymsg;
    if (H.offSeq != null && km && km.key === 'official' && (+km.seq || 0) > H.offSeq && km.kind !== 'wait') { H.offSeq = null; H.busyUntil = 0; H.drawButton(); }
    if (H.run && (!ch || ch.mydrive || ch.rig)) H.follow();
    if (!ch || ch.health || ch.doctor || ch.rig || ch.kids || ch.session || ch.mydrive || ch.nightly) H.draw();
  },

  loadAll() {
    H.loadOfficial(); H.loadLib(); H.loadHome(); H.loadWeekend();
    H.loadCareer(); H.loadLiveries(); H.loadCoaching(); H.loadProtests(); H.loadCarManifest();
  },
  async loadOfficial(fresh) {
    H.offAsked = H.now();
    try { H.off = await H.ctx.data.json('/official', fresh ? 0 : 60000); } catch (e) { }
    if (H.el) H.drawNow();
  },
  async loadLib() {
    try { H.lib = await H.ctx.data.json('/api/library', 0); } catch (e) { }
    if (H.el) { H.noteNewest(); H.drawRight(); H.loadCoaching(); }
  },
  async loadHome() {
    try { H.home = await H.ctx.data.json('/home', 30000); } catch (e) { }
    if (H.el) { H.drawNow(); H.drawHero(); }
  },
  async loadWeekend() {
    try { H.rw = await H.ctx.data.json('/api/weekend', 60000); } catch (e) { }
    if (H.el) H.drawWeekend();
  },
  async loadCareer() {
    try { H.career = await H.ctx.data.json('/career', 60000); } catch (e) { }
    if (H.el) H.drawCareer();
  },
  async loadLiveries() {
    try { H.liveries = await H.ctx.data.json('/api/liveries', 30000); } catch (e) { }
    if (H.el) H.drawLiveryPill();
  },
  async loadCoaching() {
    const races = ((H.lib && H.lib.races) || []).filter(r => H.counts(r));
    const latest = H.afterDrive() || races[0] || null;
    const q = latest && latest.id ? ('/api/coaching?id=' + encodeURIComponent(latest.id)) : '/api/coaching';
    try { H.coaching = await H.ctx.data.json(q, 30000); } catch (e) { }
    if (H.el) H.drawCoach();
  },
  async loadProtests(fresh) {
    try { H.protests = await H.ctx.data.json('/api/protests', fresh ? 0 : 30000); } catch (e) { }
    if (H.el) H.drawProtests();
  },
  async loadCarManifest() {
    try { const m = await H.ctx.data.json('/cars/manifest.json', 300000); H.carKeys = (m && m.keys) || []; } catch (e) { }
    if (H.el) H.drawHero();
  },
  loadAi() {
    if (H.aiAsk && Date.now() - H.aiAsk < 5000) return;
    H.aiAsk = Date.now();
    H.ctx.data.json('/ailevel', 0).then(j => {
      const k = j ? [j.mode, j.level, j.min, j.max].join() : '';
      if (k !== H.aiKey) { H.aiKey = k; H.ai = j && j.ready ? j : null; if (H.el) H.drawButton(); }
    }, () => { });
  },

  // ---- LEFT COLUMN: Next Official Race + Real-World Weekend ----
  races() {
    const o = H.off, rows = [], key = {};
    if (!o || !o.loaded) return rows;
    const add = r => { if (!r || !r.t) return; const k = r.series + '|' + r.t; if (key[k]) return; key[k] = 1; rows.push(r); };
    if (o.nextMine) { add(o.next); (o.days || []).forEach(d => (d.rows || []).forEach(r => { if (r.his) add(r); })); }
    rows.sort((a, b) => Date.parse(a.t) - Date.parse(b.t));
    return rows.slice(0, 4);
  },
  startingSoon(big, now) {
    const o = H.off;
    if (!o || !o.loaded) return [];
    const pool = [], seenKey = {};
    const bigId = big ? (big.id || '') : '';
    const bigSer = big ? lc(big.series) : '';
    const push = r => {
      if (!r || !r.t) return;
      const rt = Date.parse(r.t);
      if (!isFinite(rt) || rt <= now) return;
      if (r.ownedCar === false || r.ownedTrack === false) return;
      if (big && ((bigId && r.id === bigId && Math.abs(rt - Date.parse(big.t)) < 120000) || (bigSer && lc(r.series) === bigSer))) return;
      const k = lc(r.series || r.id);
      if (!k || seenKey[k]) return;
      seenKey[k] = 1;
      pool.push(r);
    };
    const cand = [];
    (o.deck || []).forEach(r => cand.push(r));
    (o.days || []).forEach(d => (d.rows || []).forEach(r => cand.push(r)));
    cand.sort((a, b) => (Date.parse(a.t) || 0) - (Date.parse(b.t) || 0));
    cand.forEach(push);
    return pool.slice(0, 4);
  },
  soonTimeText(rt, now, F) {
    const secs = Math.floor((rt - now) / 1000);
    if (secs > 0 && secs <= 3600) {
      const m = Math.max(1, Math.ceil(secs / 60));
      return m + ' MIN';
    }
    if (secs > 3600 && secs < 12 * 3600) {
      const h = Math.floor(secs / 3600), m = Math.floor((secs % 3600) / 60);
      return h + 'H ' + (m < 10 ? '0' : '') + m + 'M';
    }
    const dayLbl = localDay(rt, now);
    const tm = localTime(rt);
    if (dayLbl === 'Today') return tm;
    if (dayLbl === 'Tomorrow') return 'TOM ' + tm;
    const d = new Date(rt);
    const wk = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'][d.getDay()] || '';
    return wk ? (wk + ' ' + tm) : tm;
  },
  upcoming() { const now = H.now(); return H.races().find(r => Date.parse(r.t) > now) || null; },
  plain() { const o = H.off; return o && o.loaded && !o.nextMine && o.next && o.next.t && Date.parse(o.next.t) > H.now() ? o.next : null; },
  sessionSeries(track) {
    const at = mem.sessionSince || H.now(), o = H.off;
    if (!o || !o.loaded || !track) return '';
    const all = [o.next].concat(...(o.days || []).map(d => d.rows || [])).filter(r => r && (r.his || (r === o.next && o.nextMine)));
    const hit = all.find(r => Math.abs(Date.parse(r.t) - at) <= 3600000 && sameTrack(r.track + ' ' + (r.layout || ''), track));
    return hit ? hit.series : '';
  },

  drawNow() {
    const box = H.$('.hm-next-body'), lbl = H.$('#hmNextLbl');
    if (!box || !lbl) return;
    const F = H.ctx.Fmt, s = H.st.session, busy = H.ctx.kidsOn() || !!H.rig().sessionOn;
    if (H.rig().sessionOn && s && s.WeekendInfo) {
      lbl.textContent = 'LIVE SESSION';
      const wi = s.WeekendInfo, di = s.DriverInfo || {}, me = (di.Drivers || []).find(x => String(x.CarIdx) === String(di.DriverCarIdx)) || {};
      const track = wi.TrackDisplayName || wi.TrackName || '', series = H.sessionSeries(track);
      const pb = bestHere(H.home && H.home.pbs, me.CarScreenName, track, wi.TrackConfigName);
      box.innerHTML =
        '<div class="nx-hero">' +
          '<div class="nx-time live">' + esc(F.sessionName(wi.EventType || 'Session')) + '</div>' +
          (series ? '<div class="nx-ser">' + esc(F.seriesShort(series)) + '</div>' : '') +
          '<div class="nx-trk">' + esc(F.trackShort(track)) + '</div>' +
          '<div class="nx-meta"><span>' + esc(F.carShort(me.CarScreenName || '')) + '</span>' +
            (pb ? '<span class="nx-pb">PB ' + esc(F.lap(pb.best)) + '</span>' : '') + '</div>' +
        '</div>';
      return;
    }

    const rows = H.races(), now = H.now(), up = H.upcoming();
    const cd = up ? countdown(Date.parse(up.t), now) : { hero: null };
    H.shownHero = cd.hero != null;

    if (!rows.length) {
      lbl.textContent = 'NEXT OFFICIAL';
      const parts = H.loadSay && Date.now() < H.loadSayUntil ? [H.loadSay] : offParts(H.off, F), pl = H.plain();
      box.innerHTML =
        (parts.length ? '<div class="nx-empty">' + parts.map(p => '<span>' + esc(p) + '</span>').join(DOT) + '</div>' : '') +
        (pl ? '<div class="nx-hero" data-t="' + Date.parse(pl.t) + '">' +
          '<div class="nx-time">' + esc(localTime(Date.parse(pl.t))) + '</div>' +
          '<div class="nx-when">' + esc(F.whenShort(Date.parse(pl.t), now)) + '</div>' +
          '<div class="nx-ser">' + esc(F.seriesShort(pl.series)) + '</div>' +
          '<div class="nx-trk">' + esc(F.trackShort(pl.track)) + (pl.car ? DOT + esc(F.carShort(pl.car)) : '') + '</div>' +
          '<div class="nx-acts"><button type="button" class="btn" data-of-open="' + esc(pl.id || '') + '"' + (busy ? ' disabled' : '') + '>OPEN SERIES</button>' +
            '<button type="button" class="btn ghost" data-nav="garage:official">ALL SERIES</button></div>' +
        '</div>' : '');
      return;
    }

    lbl.textContent = cd.hero != null ? 'GREEN FLAG IN' : up ? 'NEXT · ' + localDay(Date.parse(up.t), now).toUpperCase() : 'NEXT OFFICIAL';
    const big = up || rows[0], t = Date.parse(big.t);
    const pb = bestHere(H.home && H.home.pbs, big.car, big.track, big.layout);
    const badges = [];
    if (big.licName) badges.push(big.licName);
    if (big.week) badges.push('WK ' + big.week);
    if (big.every || big.pattern) badges.push(big.every || big.pattern);
    if (big.weather) badges.push(big.weather);
    if (big.simDate) badges.push(big.simDate);

    let html = '<div class="nx-hero' + (cd.hero != null ? ' cd' : '') + '" data-t="' + t + '">' +
      '<div class="nx-top-row">' +
        (cd.hero != null
          ? '<div class="nx-time v" data-v="' + esc(cd.hero + cd.unit) + '">' + heroHtml(cd) + '</div><span class="nx-when">' + esc(F.whenShort(t, now)) + '</span>'
          : '<div class="nx-time">' + esc(localTime(t)) + '</div><span class="nx-when">' + esc(F.whenShort(t, now)) + '</span>') +
      '</div>' +
      '<div class="nx-ser">' + esc(F.seriesShort(big.series)) + '</div>' +
      '<div class="nx-trk">' + esc(F.trackShort(big.track)) + (big.car ? DOT + esc(F.carShort(big.car)) : '') + '</div>' +
      '<div class="nx-badges">' +
        badges.slice(0, 4).map(b => '<span class="nx-b">' + esc(b) + '</span>').join('') +
        (pb ? '<span class="nx-b pb">PB ' + esc(F.lap(pb.best)) + '</span>' : '') +
      '</div>' +
      '<div class="nx-acts">' +
        '<button type="button" class="btn" data-of-open="' + esc(big.id || '') + '"' + (busy ? ' disabled' : '') + '>OPEN SERIES</button>' +
        '<button type="button" class="btn ghost" data-of-prac-id="' + esc(big.id || '') + '"' + (busy ? ' disabled' : '') + '>PRACTICE</button>' +
      '</div></div>';

    const soonList = H.startingSoon(big, now);
    if (soonList.length) {
      html += '<div class="nx-soon">' +
        '<div class="nx-soon-h"><span>STARTING SOON</span><em>NEXT ' + soonList.length + ' OWNED</em></div>' +
        '<div class="nx-soon-list">' + soonList.map(r => {
          const rt = Date.parse(r.t), cdTxt = H.soonTimeText(rt, now, F);
          const hot = rt - now <= 1800000;
          return '<div class="nx-soon-row">' +
            '<button type="button" class="nx-soon-go" data-of-open="' + esc(r.id || '') + '"' + (busy ? ' disabled' : '') + '>' +
              '<span class="nx-soon-cd' + (hot ? ' hot' : '') + '" data-cd-t="' + rt + '">' + esc(cdTxt) + '</span>' +
              '<span class="nx-soon-info">' +
                '<b>' + esc(fixUtf8(r.tiny || F.seriesShort(r.series))) + '</b>' +
                '<em>' + esc(fixUtf8(F.trackShort(r.track))) + '</em>' +
              '</span>' +
            '</button>' +
            '<button type="button" class="nx-soon-prac" data-of-prac-id="' + esc(r.id || '') + '" title="Practice"' + (busy ? ' disabled' : '') + '>PRAC</button>' +
          '</div>';
        }).join('') + '</div></div>';
    } else {
      const more = rows.filter(r => r !== big).slice(0, 3);
      if (more.length) {
        html += '<div class="nx-more">' + more.map(r => {
          const rt = Date.parse(r.t), past = rt <= now;
          return '<div class="nx-sub' + (past ? ' past' : '') + '" data-t="' + rt + '">' +
            '<span class="st">' + esc(F.whenShort(rt, now)) + '</span>' +
            '<span class="sn">' + esc(fixUtf8(r.tiny || F.seriesShort(r.series))) + '</span>' +
            '<span class="sk">' + esc(fixUtf8(F.trackShort(r.track))) + '</span>' +
          '</div>';
        }).join('') + '</div>';
      }
    }
    box.innerHTML = html;
  },

  drawWeekend() {
    const box = H.$('.hm-rw'); if (!box) return;
    const w = H.rw;
    if (!w || !w.ready || H.rig().sessionOn) { box.hidden = true; box.innerHTML = ''; return; }
    const busy = H.ctx.kidsOn() || !!H.rig().sessionOn;
    const wx = w.weather;
    const wxChips = wx ? [
      wx.tempF != null ? wx.tempF + '°F' : '',
      wx.sky || '',
      wx.windMph != null ? wx.windMph + ' MPH' : ''
    ].filter(Boolean) : [];
    box.hidden = false;
    box.innerHTML =
      '<div class="hm-head">' +
        '<span class="hm-lbl">' + esc(w.series || 'REAL-WORLD') + (w.active ? ' · LIVE WEEKEND' : ' · ' + esc(w.dates || '')) + '</span>' +
        (w.daysUntil > 0 && !w.active ? '<span class="rw-days">IN ' + w.daysUntil + 'D</span>' : '') +
      '</div>' +
      '<div class="rw-title">' + esc(w.event) + '</div>' +
      '<div class="rw-combo">' + esc(H.ctx.Fmt.trackShort(w.track || '')) + DOT + esc(H.ctx.Fmt.carShort(w.car || '')) + '</div>' +
      (wxChips.length ? '<div class="rw-wx">' + wxChips.map(c => '<span>' + esc(c) + '</span>').join('') + '</div>' : '') +
      '<div class="rw-acts">' +
        '<button type="button" class="btn" data-rw="go"' + (busy ? ' disabled' : '') + '>AI RACE</button>' +
        '<button type="button" class="btn ghost" data-rw="practice"' + (busy ? ' disabled' : '') + '>PRACTICE</button>' +
      '</div>';
  },

  // ---- CENTER COLUMN: Studio Car Showcase + Active Livery + Telemetry + Career + Launchpad ----
  activeCombo() {
    const md = H.st.mydrive || {}, s = H.st.session;
    if (H.rig().sessionOn && s && s.WeekendInfo) {
      const wi = s.WeekendInfo, di = s.DriverInfo || {}, me = (di.Drivers || []).find(x => String(x.CarIdx) === String(di.DriverCarIdx)) || {};
      return { kind: 'IN SESSION', car: me.CarScreenName || '', carPath: me.CarPath || '', num: me.CarNumber || '', track: wi.TrackDisplayName || wi.TrackName || '', layout: wi.TrackConfigName || '' };
    }
    const pk = md.pick, ch = md.choice, me = H.home && H.home.me, last = H.home && H.home.last;
    if (pk && pk.car && pk.track) {
      return { kind: pk.mode === 'race' ? 'NEXT RACE COMBO' : 'ACTIVE GARAGE', car: pk.car, carPath: me && lc(me.car) === lc(pk.car) ? me.path : '', num: me ? me.num : '', track: pk.track, layout: pk.layout || '' };
    }
    if (ch && ch.has && ch.car && ch.track) {
      return { kind: 'SELECTED COMBO', car: ch.car, carPath: '', num: me ? me.num : '', track: ch.track, layout: ch.layout || '' };
    }
    if (last && last.car && last.track) {
      return { kind: 'LAST DRIVEN', car: last.car, carPath: me ? me.path : '', num: me ? me.num : '', track: last.track, layout: last.config || '' };
    }
    return { kind: 'GARAGE READY', car: (H.home && H.home.car) || 'SELECT CAR', carPath: me ? me.path : '', num: (H.home && H.home.num) || '', track: 'SELECT TRACK', layout: '' };
  },

  drawHero() {
    const media = H.$('.hm-car-media'), title = H.$('.hm-car-title'), sub = H.$('.hm-track-sub'), tag = H.$('#hmComboKind');
    if (!media || !title || !sub) return;
    const F = H.ctx.Fmt, c = H.activeCombo();
    if (tag) tag.textContent = c.kind;
    title.textContent = fixUtf8(c.car || 'SELECT CAR');
    sub.textContent = fixUtf8([F.trackShort(c.track) || c.track, c.layout].filter(Boolean).join(DOT));
    const imgSrc = resolveCarImage(c.car, c.carPath, H.carKeys) || (H.home && H.home.hero && H.home.hero.src) || '';
    const sig = imgSrc + '|' + c.num + '|' + c.car;
    if (media.dataset.sig !== sig) {
      media.dataset.sig = sig;
      const fbHtml = '<div class="car-fallback">' + carFallbackSvg(c.car) + '<b>' + esc(F.carShort(c.car || 'PADDOCK')) + '</b><span>' + (c.num ? '#' + esc(c.num) : 'STUDIO') + '</span></div>';
      if (imgSrc) {
        media.innerHTML = '<div class="car-pedestal"><img class="car-img" src="' + esc(imgSrc) + '" alt="' + esc(c.car) + '"><i class="car-vignette" aria-hidden="true"></i></div>' +
          (c.num ? '<span class="car-num">#' + esc(c.num) + '</span>' : '');
        const img = media.querySelector('img');
        if (img) img.onerror = () => { media.innerHTML = fbHtml; };
      } else {
        media.innerHTML = fbHtml;
      }
    }
    H.drawLiveryPill();
    H.drawTelem(c);
    H.drawCareer();
  },

  drawLiveryPill() {
    const el = H.$('.hm-livery-pill'); if (!el) return;
    const lv = H.liveries, act = lv && lv.active, me = H.home && H.home.me;
    const swatches = parseDesignSwatches((act && act.design) || (me && me.dz) || '');
    const swHtml = swatches.map(hx => '<i class="sw-dot" style="background:#' + hx + '"></i>').join('');
    const tgas = lv ? (lv.tgaCount || 0) : 0;
    const lbl = tgas > 0 ? (tgas + ' PAINTS') : 'PAINTS';
    el.innerHTML = swHtml + '<span>' + esc(lbl) + '</span>';
  },

  drawTelem(c) {
    const box = H.$('.hm-telem'); if (!box) return;
    const F = H.ctx.Fmt, md = H.st.mydrive || {};
    const g = md.gainPick || (md.gain && c && lc(md.gain.car) === lc(c.car) && sameTrack(md.gain.track, c.track) ? md.gain : null);
    const pb = bestHere(H.home && H.home.pbs, c.car, c.track, c.layout);
    const allRow = Array.isArray(md.all) ? md.all.find(r => r && lc(r.car) === lc(c.car) && sameTrack(r.track, c.track)) : null;
    const pbVal = g && g.pb > 0 ? F.lap(g.pb) : pb && pb.best > 0 ? F.lap(pb.best) : F.none;
    const optVal = g && g.theoretical > 0 ? F.lap(g.theoretical) : F.none;
    const gapVal = g && g.gap > 0 ? F.time(g.gap) + ' S' : allRow && allRow.n > 0 ? allRow.n + (allRow.n === 1 ? ' DRIVE' : ' DRIVES') : F.none;
    const gapLbl = g && g.gap > 0 ? 'TIME TO FIND' : 'OUTINGS HERE';
    if (pbVal === F.none && optVal === F.none && gapVal === F.none) {
      const trk = fixUtf8(F.trackShort(c.track) || c.track || 'THIS CIRCUIT').toUpperCase();
      box.className = 'hm-telem first-out';
      box.innerHTML = '<div class="tm-first"><span>FIRST OUTING AT ' + esc(trk) + '</span></div>';
      return;
    }
    box.className = 'hm-telem';
    box.innerHTML =
      '<div class="tm-cell"><span>PERSONAL BEST</span><b>' + esc(pbVal) + '</b></div>' +
      '<div class="tm-cell"><span>OPTIMAL LAP</span><b class="opt">' + esc(optVal) + '</b></div>' +
      '<div class="tm-cell"><span>' + gapLbl + '</span><b class="' + (g && g.gap > 0 ? 'find' : '') + '">' + esc(gapVal) + '</b></div>';
  },

  drawCareer() {
    const box = H.$('.hm-career'); if (!box) return;
    const c = H.career, F = H.ctx.Fmt;
    if (!c) { box.innerHTML = ''; return; }
    const ir = c.ir > 0 ? String(c.ir) : F.none;
    let lic = c.lic ? String(c.lic) : F.none;
    const offRoad = H.off && H.off.profile && H.off.profile.road;
    if (offRoad && /^R\b/i.test(lic) && !/^R\b/i.test(offRoad)) lic = 'ROAD ' + offRoad;
    const laps = num(c.laps) ? c.laps.toLocaleString() : F.none;
    const hrs = num(c.hours) ? c.hours.toFixed(1) + 'H' : F.none;
    const races = num(c.races) ? String(c.races) : F.none;
    box.innerHTML =
      '<div class="cr-item"><span>LICENSE</span><b>' + esc(lic) + '</b></div>' +
      '<div class="cr-item"><span>IRATING</span><b class="gold">' + esc(ir) + '</b></div>' +
      '<div class="cr-item"><span>LAPS</span><b>' + esc(laps) + '</b></div>' +
      '<div class="cr-item"><span>SEAT TIME</span><b>' + esc(hrs) + '</b></div>' +
      '<div class="cr-item"><span>RACES</span><b>' + esc(races) + '</b></div>';
  },

  // ---- RIGHT COLUMN: Protest Alert + Post-Drive & 60 Hz Coach + Last 5 Drives ----
  noteNewest() {
    const r = H.lib && H.lib.races && H.lib.races[0]; if (!r || r.id === mem.newestId) return;
    mem.newestAt = mem.newestId ? H.now() : 0;
    mem.newestId = r.id; memSave();
  },
  afterDrive() {
    const r = H.lib && H.lib.races && H.lib.races[0];
    if (!r || r.id !== mem.newestId || !mem.newestAt || H.ctx.driving() || H.rig().driving) return null;
    if (!H.counts(r)) return null;
    return H.now() - Math.max(mem.driveEnd, mem.newestAt) < AFTER_MS ? r : null;
  },
  counts(r) { const F = H.ctx.Fmt; return !!r && (r.isRace ? !(F.abandoned && F.abandoned(r)) : (r.laps || 0) >= 1); },
  resultHtml(r, kinds) {
    return H.ctx.Fmt.result(r).filter(p => !kinds || kinds.indexOf(p.k.split(' ')[0]) >= 0)
      .map(p => (p.k === 'pos' ? '<b class="pos">' : '<span class="' + p.k + '">') + esc(p.t) + (p.k === 'pos' ? '</b>' : '</span>')).join('');
  },

  drawProtests() {
    const box = H.$('.hm-protest'); if (!box) return;
    const p = H.protests, ready = (p && p.packets || []).filter(x => x && x.status === 'ready');
    if (!ready.length) { box.hidden = true; box.innerHTML = ''; return; }
    const top = ready[0], sus = top.suspect;
    const who = sus ? ('#' + sus.carNum + ' ' + sus.userName) : 'Verify in replay';
    box.hidden = false;
    box.innerHTML =
      '<div class="hm-head"><span class="hm-lbl bad">PROTEST PACKET' + (ready.length > 1 ? 'S (' + ready.length + ')' : '') + '</span><button type="button" class="hm-link" data-nav="races:protests">STUDIO →</button></div>' +
      '<div class="pr-who">' + esc(who) + ' <span class="pr-x">+' + (top.incidentPoints || 4) + 'x</span></div>' +
      '<div class="pr-meta">' + esc(H.ctx.Fmt.trackShort(top.track || '')) + ' · LAP ' + (top.lap || 0) + ' · ' + esc(top.sessionTimeFmt || '') + '</div>' +
      '<div class="pr-acts">' +
        '<button type="button" class="btn" data-protest="open:' + esc(top.id) + '">OPEN FOLDER</button>' +
        '<button type="button" class="btn ghost" data-protest="dismiss:' + esc(top.id) + '">DISMISS</button>' +
      '</div>';
  },

  drawCoach() {
    const box = H.$('.hm-coach'); if (!box) return;
    const F = H.ctx.Fmt, c = H.coaching, a = H.afterDrive();
    const races = ((H.lib && H.lib.races) || []).filter(r => H.counts(r));
    const latest = a || races[0] || null;

    let h = '<div class="hm-head"><span class="hm-lbl">' + (a ? 'FINISHED' : 'LAST DRIVE') + '</span>' +
      (latest ? '<button type="button" class="hm-link" data-at="' + (+latest.startMs || 0) + '">DEBRIEF →</button>' : '') + '</div>';

    if (latest) {
      const kind = latest.isRace ? F.raceKind(latest) : F.sessionName(latest.type);
      const res = latest.isRace && latest.finish > 0
        ? H.resultHtml(latest, ['pos', 'of', 'up', 'down', 'same', 'inc', 'ir'])
        : (latest.best > 0 ? '<b class="pos">' + esc(F.lap(latest.best)) + '</b><span class="of">' + (latest.laps || 0) + ' LAPS</span>' : '<b class="pos">' + esc(kind) + '</b>');
      h += '<div class="co-drive"><div class="co-res">' + res + '</div><div class="co-sub">' + esc(F.trackShort(latest.track || '')) + DOT + esc(F.carShort(latest.car || '')) + '</div></div>';
    }

    const sessionMatch = !!(c && c.available && (!latest || !c.track || sameTrack(c.track, latest.track) || (c.sessionId && latest.id && c.sessionId === latest.id)));
    if (sessionMatch) {
      const disc = String(c.discipline || '').toLowerCase();
      const isOval = disc === 'oval' || disc === 'dirt_oval' ||
        (!disc && /oval|speedway|daytona.*oval|charlotte.*oval|talladega|martinsville|bristol|richmond|lanier|usa international|south boston|thompson|oswego|concord|myrtle|five flags|lakeland/i.test((c.track || '') + ' ' + (latest && latest.track || '')));
      const cells = [];
      if (isOval) {
        const rfPsi = num(c.rfPressGainPsi) ? c.rfPressGainPsi : num(c.rfBuildPsi) ? c.rfBuildPsi : null;
        const fallOff = num(c.falloffPer10LapsSec) ? c.falloffPer10LapsSec : num(c.stintFallOff) ? c.stintFallOff : null;
        const sigma = num(c.paceSigmaSec) ? c.paceSigmaSec : num(c.paceSigma) ? c.paceSigma : null;
        if (num(c.peakG) && c.peakG > 0) cells.push({ k: 'PEAK G', v: c.peakG.toFixed(2) + 'G', cls: '' });
        if (rfPsi != null) cells.push({ k: 'RF BUILD', v: (rfPsi >= 0 ? '+' : '') + rfPsi.toFixed(1) + ' PSI', cls: rfPsi >= 3.5 ? 'warn' : '' });
        if (fallOff != null) cells.push({ k: 'FALL-OFF', v: (fallOff >= 0 ? '+' : '') + fallOff.toFixed(2) + 'S', cls: fallOff >= 0.4 ? 'warn' : '' });
        if (sigma != null) cells.push({ k: 'PACE σ', v: sigma.toFixed(2) + 'S', cls: '' });
        if (!cells.length) {
          cells.push({ k: 'FULL THR', v: Math.round(c.fullThrottlePct || 0) + '%', cls: '' });
          cells.push({ k: 'STINT', v: F.dur(c.drivingSec || 0).toUpperCase(), cls: '' });
        }
      } else {
        if (num(c.gripUtilPct) && c.gripUtilPct > 0) cells.push({ k: 'GRIP UTIL', v: Math.round(c.gripUtilPct) + '%', cls: '' });
        if (num(c.peakG) && c.peakG > 0) cells.push({ k: 'PEAK G', v: c.peakG.toFixed(2) + 'G', cls: '' });
        if (cells.length < 2 && num(c.trailBrakePct)) cells.push({ k: 'TRAIL ARC', v: Math.round(c.trailBrakePct) + '%', cls: '' });
        if (num(c.coastPct)) cells.push({ k: 'COAST', v: Number(c.coastPct).toFixed(1) + '%', cls: c.coastPct >= 14 ? 'warn' : '' });
        const hasAbs = c.hasAbsSystem === true || (c.hasAbsSystem !== false && (c.absDial != null || (c.absActivePct || 0) > 0));
        if (hasAbs && cells.length < 4) cells.push({ k: 'ABS', v: Math.round(c.absActivePct || 0) + '%', cls: (c.absActivePct || 0) >= 30 ? 'warn' : '' });
        else if (cells.length < 3 && num(c.fullThrottlePct)) cells.push({ k: 'FULL THR', v: Math.round(c.fullThrottlePct) + '%', cls: '' });
      }
      if (cells.length) {
        h += '<div class="co-grid cols-' + Math.min(4, cells.length) + '">' +
          cells.slice(0, 4).map(m => '<div><span>' + esc(m.k) + '</span><b' + (m.cls ? ' class="' + m.cls + '"' : '') + '>' + esc(m.v) + '</b></div>').join('') +
        '</div>';
      }
      const dials = [];
      if (c.tc1 != null) dials.push('TC1 ' + c.tc1);
      if (c.tc2 != null) dials.push('TC2 ' + c.tc2);
      if (c.hasAbsSystem !== false && c.absDial != null) dials.push('ABS ' + c.absDial);
      if (c.brakeBias != null) dials.push('BB ' + c.brakeBias + '%');
      if (dials.length) h += '<div class="co-dials">' + dials.map(d => '<span>' + esc(d) + '</span>').join('') + '</div>';
    } else if (!latest) {
      h += '<div class="co-empty">NO STINT DATA</div>';
    }
    if (latest) {
      h += '<button type="button" class="btn co-btn" data-at="' + (+latest.startMs || 0) + '">OPEN DEBRIEF</button>';
    }
    box.innerHTML = h;
  },

  drawRight() {
    H.drawProtests();
    H.drawCoach();
    const box = H.$('.hm-drives'); if (!box) return;
    const F = H.ctx.Fmt, now = H.now();
    const mine = ((H.lib && H.lib.races) || []).filter(r => H.counts(r)).slice(0, 5);
    if (!mine.length) { box.innerHTML = '<div class="dr-none">NO SESSIONS YET</div>'; return; }
    box.innerHTML = mine.map(r => {
      const nl = (r.laps || 0) + ((r.laps || 0) === 1 ? ' LAP' : ' LAPS');
      const trk = fixUtf8(F.trackShort(r.track || '') || 'TRACK');
      const car = fixUtf8(r.car ? F.carShort(r.car) : '');
      const kind = r.isRace ? F.raceKind(r).toUpperCase() : F.sessionName(r.type).toUpperCase();
      const head = r.isRace && r.finish > 0
        ? H.resultHtml(r, ['pos', 'of', 'up', 'down', 'ir'])
        : r.best > 0
          ? '<b class="pos">' + esc(F.lap(r.best)) + '</b>'
          : '<b class="pos">' + esc(kind) + '</b>';
      const subLeft = [car, kind, nl].filter(Boolean).join(DOT);
      const wh = F.whenShort(r.startMs, now);
      return '<button type="button" class="dr-row" data-id="' + esc(r.id) + '" data-at="' + (+r.startMs || 0) + '">' +
        '<span class="dr-top"><b class="dr-trk">' + esc(trk) + '</b><span class="dr-res">' + head + '</span></span>' +
        '<span class="dr-meta"><span class="dr-sub">' + esc(subLeft) + '</span><span class="dr-when">' + esc(wh !== F.none ? wh : '') + '</span></span>' +
      '</button>';
    }).join('');
  },

  // ---- RIG FAULT STRIP (only shown when something needs attention; healthy 7/7 lives in 56px top bar) ----
  apps() { const m = {}; ((H.st.health && H.st.health.apps) || []).forEach(x => { m[x.id] = x; }); return m; },
  drawRig() {
    const z = H.$('.hm-fault'); if (!z) return;
    const dot = z.querySelector('.dot'), line = z.querySelector('.f-line'), fix = z.querySelector('.fix');
    const apps = H.apps(), doc = H.st.doctor || null;
    if (!H.online) { z.hidden = false; dot.className = 'dot bad'; fix.hidden = true; line.textContent = 'DASHBOARD OFFLINE'; return; }
    if (doc && doc.running) { z.hidden = false; dot.className = 'dot warn'; fix.hidden = false; fix.disabled = true; fix.textContent = 'CHECKING'; line.textContent = 'RIG DOCTOR RUNNING'; return; }

    let say = '', tone = '', canFix = false;
    const docFiltered = doc && Array.isArray(doc.items) ? Object.assign({}, doc, { items: doc.items.filter(i => !isParkedNoMic(i)) }) : doc;
    const df = docFault(docFiltered), ask = docAsk(docFiltered);
    if (apps.ui && apps.ui.state !== 'ok') { say = 'IRACING UI OFF'; tone = 'bad'; }
    else if (ask) { say = ask; tone = 'bad'; }
    else {
      const offApp = ['deck', 'cc', 'overlays', 'simhub', 'wheel', 'sensit'].map(k => apps[k]).find(x => x && x.state !== 'ok');
      if (offApp) { say = (offApp.name + ' ' + (offApp.state === 'profile' ? 'PROFILE' : 'OFF')).toUpperCase(); tone = 'bad'; canFix = offApp.state !== 'profile'; H.fixId = APP_FIX[offApp.id] || offApp.id; }
      else if (df) { say = df.label + (df.more ? ' +' + df.more : ''); tone = df.tone; canFix = df.fix; H.fixId = df.id; }
      else {
        const nf = nightFault(H.st.nightly, doc);
        if (nf) { say = nf.name.toUpperCase() + (nf.more ? ' +' + nf.more : ''); tone = 'bad'; canFix = true; H.fixId = ''; }
        else if (nightNotDone(H.st.nightly, Date.now())) { say = 'NIGHT CHECK NOT DONE'; tone = 'warn'; }
      }
    }
    if (!say) { z.hidden = true; return; }
    z.hidden = false;
    z.className = 'hm-fault' + (tone === 'warn' ? ' warn' : '');
    dot.className = 'dot ' + tone;
    line.className = 'f-line ' + tone;
    line.textContent = say;
    const answer = H.fixSay && Date.now() < H.fixSayUntil ? H.fixSay : '';
    fix.hidden = !canFix; fix.textContent = answer || 'FIX IT';
    fix.disabled = H.ctx.kidsOn() || !!H.rig().sessionOn || !!answer || Date.now() - H.fixAt < 6000;
  },

  async fix() {
    const b = H.$('.fix'); if (!b || b.disabled) return;
    H.fixAt = Date.now(); b.disabled = true;
    const c = H.fixId ? 'doctorfix' : 'doctorcheck', a = H.fixId || '';
    H.sent.push({ c, a });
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

  // ---- PRIMARY LAUNCH BUTTON STATE MACHINE ----
  sub(car, track) {
    const F = H.ctx.Fmt, t = F.trackShort(track).slice(0, 28);
    let c = F.carShort(car); const room = 28 - DOT.length - t.length;
    if (c.length > room) c = room >= 4 ? c.slice(0, room).trim() : '';
    return c ? c + DOT + t : t;
  },
  pick() {
    const apps = H.apps(), rig = H.rig(), p = (H.st.mydrive || {}).pick;
    const run = (H.st.mydrive || {}).run, again = (H.st.mydrive || {}).again, now = Date.now();
    if (run && num(run.at)) {
      if (H.run) H.failAt = run.at;
      else if (RUN_STEPS.includes(run.phase) && now - run.at < STEP_MS[run.phase]) {
        H.busyUntil = run.at + STEP_MS[run.phase]; H.busyWord = STEP[run.phase]; H.deckAt = run.at; H.deckStep = run.phase;
      } else {
        if (H.deckAt) { H.busyUntil = 0; H.deckAt = 0; }
        if (run.phase === 'failed' && now - run.at < 60000 && run.at !== H.failAt) {
          const m = String(run.msg || ''), guess = /race/i.test(m) ? 'skipping' : /car/i.test(m) ? 'joining' : /load/i.test(m) ? 'loading' : 'setup';
          H.failAt = run.at; H.failStep = /summary/i.test(m) ? 'Summary' : STEP[H.deckStep || guess]; H.failUntil = run.at + 60000;
        }
        H.deckStep = '';
      }
    }
    if (!H.online) return { key: 'rig-on', label: 'Rig on', off: 'Dashboard off' };
    if (!H.st.health) return { key: 'test-drive-last', label: 'Drive · Practice', busy: 'Loading' };
    let act;
    const up = H.upcoming(), soon = officialSoon(up, H.now()), F = H.ctx.Fmt;
    const wi = H.st.session && H.st.session.WeekendInfo;
    const official = !!wi && (wi.Official != null && wi.Official !== '' ? +wi.Official === 1 : !!H.sessionSeries(wi.TrackDisplayName || wi.TrackName || ''));
    if (apps.ui && apps.ui.state !== 'ok') act = { key: 'rig-on', label: 'Rig on', busy: 'Turning on' };
    else if ((apps.sim && apps.sim.state === 'live') || rig.sessionOn)
      act = soon && !official ? { key: 'go', label: 'Drive', off: 'Official' + DOT + soon.left } : { key: 'go', label: 'Get in car', busy: 'Getting in' };
    else if (soon)
      act = { official: true, series: soon.id, label: 'Join Official · ' + soon.left, sub: [F.seriesShort(up.series), F.trackShort(up.track)].filter(Boolean).join(DOT).slice(0, 40), busy: 'Opening iRacing' };
    else if (canLoad(H.off)) act = { load: true, label: 'Load New Season', sub: 'Import schedule PDF', busy: 'Loading' };
    else if (again && again.ok === true) act = { again: true, mode: 'aiagain', label: 'Race Again', car: again.car, track: again.track, busy: STEP.setup };
    else if (p && (p.mode === 'race' || p.mode === 'again') && p.car && p.track)
      act = { drive: true, mode: p.mode, label: p.mode === 'race' ? 'Practice Next Race' : 'Drive · Practice', car: p.car, track: p.track, layout: p.layout || '', sub: H.sub(p.car, p.track), busy: STEP.pick };
    else act = { key: 'test-drive-last', label: 'Drive · Practice', busy: 'Loading' };
    if (H.ctx.kidsOn()) act.off = 'Kids mode on';
    return act;
  },
  drawButton() {
    const b = H.$('.one'), f = H.$('.hm-fail'); if (!b) return;
    const act = H.pick(); H.act = act;
    b.homeAct = act;
    const now = Date.now(), busy = !!H.run || now < H.busyUntil, failed = !busy && !act.off && now < H.failUntil;
    b.className = 'btn gold one' + (act.off ? ' off' : busy ? ' busy' : failed ? ' failed' : '');
    b.disabled = !!act.off || busy;
    const word = H.run ? STEP[H.run.step] : (H.busyWord || act.busy || '');
    const label = act.off ? act.label : busy ? word : failed ? 'Retry' : act.label;
    let own = act.sub || '';
    if (!own && !act.off && act.mode === 'aiagain') { H.loadAi(); own = aiLine(H.ctx.Fmt, act, H.ai, (H.st.mydrive || {}).pick); }
    const sub = act.off ? act.off : busy ? '' : own;
    b.innerHTML = '<b>' + esc(label) + '</b>' + (sub ? '<span>' + esc(sub) + '</span>' : '');
    if (f) { f.hidden = !failed; f.textContent = failed ? 'FAILED · ' + H.failStep.toUpperCase() : ''; }

    const aiBtn = H.$('.hm-ai-go'), ofBtn = H.$('.hm-of-go'), srBtn = H.$('.hm-sr-pill');
    const dis = !!act.off || busy || !!H.rig().sessionOn;
    if (aiBtn) aiBtn.disabled = dis;
    if (ofBtn) ofBtn.disabled = dis;
    if (srBtn) srBtn.hidden = !!(H.rig().driving || H.rig().sessionOn || H.ctx.kidsOn());

    clearTimeout(H.wake);
    const until = H.run ? 0 : busy ? H.busyUntil : failed ? H.failUntil : 0;
    if (until) H.wake = setTimeout(() => { if (H.el) H.drawButton(); }, until - now + 20);
  },

  async importPdf() {
    H.sent.push({ c: 'import', a: '' });
    if (H.dry) return null;
    try { const r = await H.ctx.data.fetch('/official/import'); return JSON.parse(await r.text()); } catch (e) { return null; }
  },
  async send(c, a) {
    H.sent.push({ c: c, a: a || '' });
    if (H.dry) return true;
    try {
      const r = await H.ctx.data.fetch('/api/do?c=' + encodeURIComponent(c) + (a ? '&a=' + encodeURIComponent(a) : ''));
      if (r && r.ok) return true;
      let say = '';
      if (r) {
        try {
          const t = await r.text();
          try { const j = JSON.parse(t); if (j && typeof j.say === 'string') say = j.say; } catch (e2) { if (t && t.length < 90 && !/^(no|ok)$/i.test(t.trim())) say = t.trim(); }
        } catch (e3) { }
      }
      const msg = (say || 'UNAVAILABLE').toUpperCase();
      if (H.ctx && H.ctx.banner) {
        H.ctx.banner(msg);
        setTimeout(() => { if (H.ctx && H.ctx.banner) H.ctx.banner(''); }, 4500);
      }
      return false;
    } catch (e) {
      if (H.ctx && H.ctx.banner) {
        H.ctx.banner('OFFLINE');
        setTimeout(() => { if (H.ctx && H.ctx.banner) H.ctx.banner(''); }, 4500);
      }
      return false;
    }
  },
  async go(pressedAct) {
    const act = pressedAct || H.act;
    if (!act || act.off || H.ctx.kidsOn() || H.run || Date.now() < H.busyUntil) return;
    H.failUntil = 0; H.failStep = '';
    if (act.official) {
      H.busyUntil = Date.now() + 25000; H.busyWord = act.busy; H.offSeq = +((H.st.keymsg || {}).seq) || 0; H.drawButton();
      if (/^o[0-9a-f]{8}$/.test(act.series || '')) await H.send('ofdry', act.series); else await H.send('key', 'official');
      return;
    }
    if (act.load) {
      H.busyUntil = Date.now() + 20000; H.busyWord = act.busy; H.drawButton();
      const j = await H.importPdf();
      H.busyUntil = 0; H.loadSay = j && j.ok === false && j.say ? String(j.say).toUpperCase() : ''; H.loadSayUntil = Date.now() + 6000;
      await H.loadOfficial(true);
      if (H.el) { H.drawButton(); setTimeout(() => { if (H.el) H.drawNow(); }, 6100); }
      return;
    }
    if (act.again) { H.busyUntil = Date.now() + STEP_MS.start; H.busyWord = act.busy; H.drawButton(); await H.send('airace', 'again'); return; }
    if (!act.drive) { H.busyUntil = Date.now() + 25000; H.busyWord = act.busy; H.drawButton(); await H.send('key', act.key); return; }
    const m = H.st.mydrive || {};
    H.run = { car: act.car, track: act.track, step: '', stale: m.phase === 'failed' ? (m.msg || '') : null, ran: false };
    H.step('pick');
    await H.send('mddrive', '');
  },
  step(s) {
    if (!H.run) return;
    H.run.step = s; clearTimeout(H.runTimer);
    H.runTimer = setTimeout(() => H.runFail(), STEP_MS[s] || 60000);
    H.drawButton();
  },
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
    if (m.busy === 'start') { r.ran = true; if (r.step === 'pick') H.step('start'); return; }
    if (r.ran && !m.busy && m.phase !== 'failed') H.runDone();
  },
  runDone() { clearTimeout(H.runTimer); H.run = null; H.busyUntil = 0; H.drawButton(); },
  runFail() {
    const s = H.run ? H.run.step : 'start';
    clearTimeout(H.runTimer); H.run = null; H.busyUntil = 0;
    H.failStep = STEP[s] || STEP.start; H.failUntil = Date.now() + 60000;
    H.drawButton();
  },

  draw() {
    if (!H.el) return;
    H.drawNow(); H.drawWeekend(); H.drawHero(); H.drawRig(); H.drawButton(); H.drawRight();
  },
  second() {
    if (!H.el) return;
    const now = H.now(), up = H.upcoming(), cd = H.rig().sessionOn ? countdown(NaN, now) : countdown(up ? Date.parse(up.t) : NaN, now);
    const box = H.$('.hm-next-body');
    if (box && box.querySelector('[data-t]')) {
      const big = box.querySelector('.nx-hero'), want = up ? String(Date.parse(up.t)) : '';
      const stale = (big ? big.dataset.t : '') !== want || (cd.hero != null) !== H.shownHero;
      if (stale) H.drawNow();
      else if (cd.hero != null) { const v = box.querySelector('.nx-hero .v'); if (v && v.dataset.v !== cd.hero + cd.unit) { v.dataset.v = cd.hero + cd.unit; v.innerHTML = heroHtml(cd); } }
      box.querySelectorAll('.nx-soon-cd[data-cd-t]').forEach(el => {
        const rt = +el.dataset.cdT;
        if (!rt) return;
        if (rt <= now) { H.drawNow(); return; }
        const txt = H.soonTimeText(rt, now, H.ctx.Fmt);
        if (el.textContent !== txt) el.textContent = txt;
        el.classList.toggle('hot', rt - now <= 1800000);
      });
    }
    if (H.act && H.st.health) { const a = H.pick(); if (a && (a.label !== H.act.label || (a.off || '') !== (H.act.off || ''))) H.drawButton(); }
    if ((!H.off || !H.off.loaded) && now - H.offAsked > 10000) H.loadOfficial(true);
    else if (H.off && H.off.loaded && !up && H.races().length && now - H.offAsked > 60000) H.loadOfficial();
  }
};

export const Home = H;
export const Mem = {
  get: () => Object.assign({}, mem), load: memLoad,
  reset: () => Object.assign(mem, { seen: false, driving: false, driveEnd: 0, newestId: '', newestAt: 0, sessionOn: false, sessionSince: 0 })
};
export default {
  name: 'home', title: 'HOME',
  mount(el, ctx) { H.mount(el, ctx); },
  unmount() { H.unmount(); },
  onState(state, changed) { H.onState(state, changed); }
};
