/* COCKPIT Door V2 (dash/www/app/pages/rig.js):
   Retires the artificial 8-tab-stop ceiling and nested iframes.
   4 clean modules under a persistent Rig Ready header:
     1. SYSTEM & HARDWARE: 7-app live health + /api/audit Hardware Matrix + Night Check + Quiet PC + Last Race FPS.
     2. ROOM & ATMOSPHERE: Inline Home Assistant Lights (Race/Ignition/Showroom/Bright/Dim/Off), HomePod Music, Midea AC inline controls, Side Gallery, Live Theme Switcher.
     3. HARDWARE & AUDIO: SensitHaptics Class Sync (GT|TCR|FORMULA|OVAL), Sound Mixer, Overlays, Mic/Voice/Garage 61 status.
     4. STORAGE, YOUTUBE & PHONES: Disk & 2-step Empty Trash, YouTube Privacy & inline Titles, Paired Phones & LAN.
   Preserves all exported pure helper functions for unit tests. */
import { rigCount, docFault, docAsk, isParkedNoMic } from './home.js';

const DOT = ' · ';
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const num = x => typeof x === 'number' && isFinite(x);
const up = s => String(s == null ? '' : s).toUpperCase();
const MODES = [[2, 'cool', 'Cool'], [1, 'auto', 'Auto'], [3, 'dry', 'Dry'], [5, 'fan', 'Fan only'], [4, 'heat', 'Heat']];
const FANS = [[40, 'low', 'Low'], [60, 'medium', 'Medium'], [80, 'high', 'High'], [102, 'auto', 'Auto']];

// ---------------------------------------------------------------- pure helpers (kept intact for tests)
const app = (h, id) => ((h && h.apps) || []).find(a => a.id === id) || null;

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
export const rowWord = r => r.dot === 'ok' || (r.id === 'iracing' && r.dot === 'off') || r.word === '–' ? '' : up(r.word);
export const SEVEN = [['ui', 'UI'], ['deck', 'DECK'], ['cc', 'CREWCHIEF'], ['overlays', 'OVERLAYS'], ['simhub', 'LIGHTS'], ['wheel', 'WHEEL'], ['sensit', 'HAPTICS']];
export function seven(h) {
  return SEVEN.map(([id, word]) => {
    const a = app(h, id), s = a ? a.state : '';
    const sm = app(h, 'sim'), ss = sm ? sm.state : '';
    if (id === 'ui' && (ss === 'live' || ss === 'starting' || ss === 'loading')) return { id, word, tone: 'none' };
    return { id, word, tone: !a ? 'none' : s === 'ok' ? 'ok' : s === 'off' || s === 'down' ? 'bad' : 'amber' };
  });
}
const DRIVE = ['deck', 'spotter', 'overlays', 'flags', 'wheel', 'sensit'];
export function ready(h, doctor) {
  if (doctor && doctor.running) return { kind: 'checking', text: 'CHECKING' };
  if (!h || !h.apps) return { kind: 'wait', text: 'READING' };
  const all = rows(h), bad = DRIVE.map(id => all.find(r => r.id === id)).filter(r => r && r.dot === 'bad');
  if (!bad.length) {
    const m = {}; h.apps.forEach(a => { if (a && a.id) m[a.id] = a; });
    const n = rigCount(m), p = n.split('/');
    const docFiltered = doctor && Array.isArray(doctor.items)
      ? Object.assign({}, doctor, { items: doctor.items.filter(i => !isParkedNoMic(i)) })
      : doctor;
    const ask = docAsk(docFiltered);
    if (ask) return { kind: 'fault', text: ask, id: 'ask', fix: false, tone: 'bad', more: 0 };
    const df = docFault(docFiltered);
    if (df) return { kind: 'fault', text: df.label, id: df.id, fix: df.fix, tone: df.tone, more: df.more };
    return { kind: 'ready', text: 'RIG READY', count: n && p[0] === p[1] ? 'APPS ' + n : '' };
  }
  const b = bad[0], a = app(h, b.id === 'flags' ? 'simhub' : b.id === 'spotter' ? 'cc' : b.id);
  const word = b.word === 'not running' ? 'OFF' : up(b.word);
  return { kind: 'fault', text: up(b.name) + ' ' + word, id: b.id, fix: !(a && a.state === 'profile'), more: bad.length - 1 };
}
export function night(n, nowMs) {
  if (!n || !(n.at || n.text || n.time)) return null;
  let t = n.time || (/T(\d\d:\d\d)/.exec(n.at || '') || [])[1] || '';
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
  const v = (word, tone, nm) => ({ value: at + word, time: t, old: old, word: word, tone: tone, names: nm || '' });
  if (n.ok) return v('OK', 'ok');
  if (skipped) return v('SKIPPED', 'off');
  if (failed) return v('NOT DONE', 'bad');
  const nm = (names || []).slice(0, 3).map(up).join(DOT);
  if (found > 0 && fixed >= found) return v(found + ' FIXED', 'amber', nm);
  if (found > 0) return v(found + ' FOUND', 'bad', nm);
  return v('NOT OK', 'bad');
}
export function place(pct) {
  if (!num(pct) || pct < 0) return '';
  if (pct >= 0.97 || pct <= 0.03) return 'start/finish';
  return Math.round(pct * 100) + ' % round the lap';
}
export function verdict(l) {
  if (!l) return null;
  const pc = (w, x) => num(x) ? w + ' ' + Math.round(x) + '%' : '';
  const f = l.freeze;
  if (f && num(f.secs) && f.secs > 0) {
    const p = place(f.pct);
    const detail = [num(f.lap) ? 'LAP ' + Math.round(f.lap) : '', p === 'start/finish' ? 'START/FINISH' : ''].filter(Boolean).join(DOT);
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
const FILL = new Set('circuit circuito raceway international speedway motorsport motorsports park autodromo autodrome'.split(' '));
export function trackShort(name) {
  const F = typeof window !== 'undefined' && window.Fmt;
  if (F && typeof F.trackShort === 'function') { try { const s = F.trackShort(name); if (s) return s; } catch (e) { } }
  const w = String(name || '').split(/\s+/).filter(x => x && !FILL.has(x.toLowerCase()));
  return w.length ? w.join(' ') : String(name || '');
}
export function lastRace(perf) {
  if (!perf) return { kind: 'wait' };
  if (perf.summary && /still being processed/i.test(perf.summary)) return { kind: 'processing' };
  const l = perf.last;
  if (!l || !num(l.avg)) return { kind: 'none' };
  const d = num(l.ts) ? (window.Fmt.whenShort ? window.Fmt.whenShort(l.ts) : window.Fmt.date(l.ts)) : '';
  return { kind: 'race', where: up([trackShort(l.track), d].filter(Boolean).join(DOT)), avg: Math.round(l.avg), low: num(l.worst) ? Math.round(l.worst) : null, verdict: verdict(l), recent: recent(perf.recent) };
}
export function recent(r) {
  if (!r || !num(r.n) || r.n < 2 || !num(r.avg)) return null;
  return { label: 'LAST ' + r.n, avg: Math.round(r.avg), low: num(r.low) ? Math.round(r.low) : null };
}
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
export function voiceText(s) {
  const w = s && typeof s.voice === 'string' && s.voice ? s.voice.toUpperCase() : '';
  if (!w) return { word: '–', tone: ' off' };
  return { word: w, tone: w === 'KEY NEEDED' ? ' amber' : w === 'OFF' ? ' off' : '' };
}
export function pasteKeyShown(s) { return voiceText(s).word === 'KEY NEEDED' && !(s && s.voiceKeyFile === true); }
export function sayText(s) {
  const t = s && typeof s.voiceTrack === 'string' ? s.voiceTrack.trim() : '';
  return 'SAY · GET OUT · VOLUME UP' + (t ? ' · PRACTICE AT ' + t : '');
}
export function sayForms(s) {
  const f = [sayText(s)], t = s && typeof s.voiceTrack === 'string' ? s.voiceTrack.trim() : '';
  if (t) f.push('SAY · GET OUT · VOLUME UP');
  f.push('SAY · GET OUT');
  return f;
}
export function phoneText(s) {
  const p = s && s.phone;
  if (!p || typeof p !== 'object') return { word: '–', tone: ' off' };
  if (!p.allowed) return { word: 'OFF', tone: ' off' };
  if (!p.ip) return { word: 'NO HOME WI-FI', tone: ' amber' };
  return { word: p.ip + DOT + (Number(p.paired) || 0) + ' PAIRED', tone: '' };
}
export const KEY_WORD_MS = 6000;
export function micText(s) {
  if (!s) return { name: '–', isDefault: false, missing: false };
  if (Array.isArray(s.mics) && !s.mics.length) return { name: 'NO MIC', isDefault: false, missing: false, none: true };
  const mics = s.mics || [];
  if (!s.mic) { const d = mics.find(m => m.default); return { name: d ? micShort(d.name) : 'Windows', isDefault: true, missing: false }; }
  return { name: micShort(s.mic), isDefault: false, missing: !mics.some(m => String(m.name).toLowerCase() === String(s.mic).toLowerCase()) };
}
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
export function disk(st) {
  if (!st || !num(st.freeGb)) return null;
  const tr = num(st.trashGb) ? Math.round(st.trashGb) : 0;
  return { value: Math.round(st.freeGb) + ' GB FREE' + (tr >= 1 ? DOT + tr + ' GB TRASH' : ''), low: !!st.lowSpace, trashGb: tr };
}
export const nextMode = m => { const i = MODES.findIndex(x => x[0] === m); return MODES[(i + 1) % MODES.length][1]; };
export const nextFan = f => { const i = FANS.findIndex(x => x[0] === f); return FANS[(i + 1) % FANS.length][1]; };
export function acPreset(a) {
  if (!a || !a.on || a.mode !== 2) return '';
  const f = num(a.target_f) ? a.target_f : num(a.target_c) ? a.target_c * 9 / 5 + 32 : NaN;
  if (!num(f)) return '';
  if (Math.abs(f - 64.4) <= 1.5 && a.fan === 80) return 'max';
  if (Math.abs(f - 72.5) <= 1.5 && a.fan === 102) return 'comfort';
  if (Math.abs(f - 72.5) <= 1.5 && a.fan === 40) return 'quiet';
  return '';
}
const modeWord = m => (MODES.find(x => x[0] === m) || [0, '', '–'])[2];
const fanWord = f => (FANS.find(x => x[0] === f) || [0, '', '–'])[2];

const ROLE_LABELS = {
  'steering-and-brake': 'STEERING & PEDALS',
  'seat-haptics': 'SEAT HAPTICS',
  'dash-display': 'DASHBOARD DDU',
  'flag-matrix': 'FLAG MATRIX',
  switchgear: 'SWITCHGEAR',
  visuals: 'DISPLAY RIG',
  'room-automation': 'ROOM AUTOMATION',
  climate: 'CLIMATE CONTROL'
};
function cleanRole(k) {
  const s = String(k || '').trim().toLowerCase();
  if (ROLE_LABELS[s]) return ROLE_LABELS[s];
  return up(s.replace(/[_-]+/g, ' ') || 'DEVICE');
}
function cleanEndpoint(sub) {
  const s = String(sub || '').trim();
  if (!s) return '';
  if (/^https?:\/\/(127\.0\.0\.1|localhost)\b/i.test(s)) return 'LOCAL · CONNECTED';
  if (/^https?:\/\/(192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.)/i.test(s)) return 'LAN · ONLINE';
  if (/^https?:\/\//i.test(s)) return 'CONNECTED';
  return up(s);
}
function activeOvPreset(ov) {
  if (!ov) return '';
  const hit = Array.isArray(ov.presets) ? ov.presets.find(p => p && p.match) : null;
  if (hit && hit.id) return String(hit.id).toLowerCase();
  return ov.preset ? String(ov.preset).toLowerCase() : '';
}

// ---------------------------------------------------------------- COCKPIT V2 Page
const R = {
  el: null, ctx: null, offs: [], st: {}, tab: 'system', stale: false,
  perf: null, lib: null, audit: null, room: null, haFlags: null, pitRadio: null,
  snd: null, ov: null, gal: null, g61: null, devices: null,
  roomPoll: 0, roomSig: '',
  answer: { fix: '', key: '', mic: '', disk: '', yt: '', room: '' },
  confirmTrash: false, confirmForget: '', inFlight: {}, fixId: '',

  $(s) { return R.el ? R.el.querySelector(s) : null; },
  sessionOn() { const r = R.st.rig || {}; return !!(r.driving || r.sessionOn); },

  mount(el, ctx) {
    R.el = el; R.ctx = ctx; R.offs = []; R.st = {}; R.confirmTrash = false; R.confirmForget = '';
    R.tab = (ctx.opts && ctx.opts.tab) || 'system';
    if (!['system', 'room', 'hardware', 'storage'].includes(R.tab)) R.tab = 'system';
    if (!document.querySelector('link[data-page="rig"]')) {
      const l = document.createElement('link');
      l.rel = 'stylesheet';
      l.href = new URL('./rig.css', import.meta.url).href;
      l.dataset.page = 'rig';
      document.head.appendChild(l);
    }
    el.innerHTML =
      '<div class="rig">' +
        '<header class="rg-top">' +
          '<div class="rg-ready"><i class="dot off"></i><b class="say">READING</b><span class="also"></span><span class="fixsay" hidden></span><button type="button" class="btn gold fix" hidden>FIX</button></div>' +
          '<nav class="rg-tabs" role="tablist">' +
            '<button type="button" class="rg-tab" data-tab="system">SYSTEM &amp; HARDWARE</button>' +
            '<button type="button" class="rg-tab" data-tab="room">ROOM &amp; ATMOSPHERE</button>' +
            '<button type="button" class="rg-tab" data-tab="hardware">HAPTICS, AUDIO &amp; OVERLAYS</button>' +
            '<button type="button" class="rg-tab" data-tab="storage">STORAGE, YOUTUBE &amp; PHONES</button>' +
          '</nav>' +
        '</header>' +
        '<div class="rg-body" id="rgBody"></div>' +
      '</div>';

    R.bindEvents();
    const d = ctx.data;
    R.stale = d.online === false;
    R.offs.push(d.on('state', (st, ch) => R.take(st, ch)));
    R.offs.push(d.on('online', on => { R.stale = !on; if (on) R.loadAll(); R.draw(); }));
    R.offs.push(d.onList('perf', () => R.loadPerf()));
    R.offs.push(d.onList('races', () => R.loadLib()));
    if (!R.stale) R.loadAll();
    R.syncRoomPoll();
    R.draw();
  },

  unmount() {
    clearInterval(R.roomPoll); R.roomPoll = 0;
    R.offs.forEach(f => { try { if (typeof f === 'function') f(); } catch (e) { } }); R.offs = [];
    R.el = null; R.ctx = null;
  },

  syncRoomPoll() {
    clearInterval(R.roomPoll); R.roomPoll = 0;
    if (!R.el || R.stale) return;
    if (R.tab === 'room') {
      R.pollRoom();
      R.roomPoll = setInterval(() => { if (R.el && R.tab === 'room' && !R.stale) R.pollRoom(); }, 3000);
    } else if (R.tab === 'hardware') {
      R.loadPitRadio();
    }
  },

  pollRoom() {
    if (!R.ctx || !R.ctx.data) return;
    const d = R.ctx.data;
    Promise.all([
      d.json('/api/room', 0).catch(() => R.room),
      d.json('/api/ha/flags', 0).catch(() => R.haFlags)
    ]).then(([rm, hf]) => {
      if (!R.el) return;
      if (rm) R.room = rm;
      if (hf) R.haFlags = hf;
      const sig = JSON.stringify([R.room, R.haFlags]);
      if (sig !== R.roomSig) {
        R.roomSig = sig;
        if (R.tab === 'room') R.drawBody();
      }
    });
  },

  loadPitRadio() {
    if (typeof fetch !== 'function') return;
    let ctrl = null, timer = 0;
    try {
      if (typeof AbortController !== 'undefined') {
        ctrl = new AbortController();
        timer = setTimeout(() => { try { ctrl.abort(); } catch (e) { } }, 1500);
      }
      fetch('http://127.0.0.1:8198/health', ctrl ? { signal: ctrl.signal } : {})
        .then(r => (r && r.ok ? r.json() : null))
        .then(j => {
          clearTimeout(timer);
          R.pitRadio = j && j.ok ? j : { ok: false };
          if (R.el && (R.tab === 'hardware' || R.tab === 'system')) R.drawBody();
        }, () => {
          clearTimeout(timer);
          R.pitRadio = { ok: false };
          if (R.el && (R.tab === 'hardware' || R.tab === 'system')) R.drawBody();
        });
    } catch (e) {
      clearTimeout(timer);
      R.pitRadio = { ok: false };
    }
  },

  bindEvents() {
    const root = R.$('.rig'); if (!root) return;
    root.addEventListener('click', e => {
      const tab = e.target.closest('[data-tab]');
      if (tab) { R.tab = tab.dataset.tab; R.confirmTrash = false; R.confirmForget = ''; R.syncRoomPoll(); R.draw(); return; }
      const fix = e.target.closest('.fix');
      if (fix) { R.fix(fix.dataset.fixid || R.fixId); return; }
      const act = e.target.closest('[data-act]');
      if (act && !act.disabled) { R.step(act); return; }
      const cmd = e.target.closest('[data-c]');
      if (cmd && !cmd.disabled) { R.press(cmd); return; }
    });
  },

  take(st, ch) {
    if (!R.el || !st) return;
    let any = false;
    for (const k of ['health', 'doctor', 'rig', 'quiet', 'nightly', 'ac', 'settings', 'showroom']) if (!ch || ch[k]) { R.st[k] = st[k]; any = true; }
    if (any) R.draw();
  },

  loadAll() {
    const d = R.ctx.data;
    R.loadPerf(); R.loadLib(); R.loadPitRadio();
    d.json('/api/audit', 15000).then(j => { R.audit = j; if (j && j.room && !R.room) R.room = j.room; if (R.el) R.drawBody(); }, () => { });
    d.json('/api/room', 0).then(j => { R.room = j; if (R.el && R.tab === 'room') R.drawBody(); }, () => { });
    d.json('/api/ha/flags', 0).then(j => { R.haFlags = j; if (R.el && R.tab === 'room') R.drawBody(); }, () => { });
    d.json('/sound', 5000).then(j => { R.snd = j; if (R.el && R.tab === 'hardware') R.drawBody(); }, () => { });
    d.json('/overlays', 5000).then(j => { R.ov = j; if (R.el && R.tab === 'hardware') R.drawBody(); }, () => { });
    d.json('/gallery', 10000).then(j => { R.gal = j; if (R.el && R.tab === 'room') R.drawBody(); }, () => { });
    d.json('/api/g61', 30000).then(j => { R.g61 = j; if (R.el && R.tab === 'hardware') R.drawBody(); }, () => { });
    d.json('/phone/devices', 15000).then(j => { R.devices = (j && j.devices) || []; if (R.el && R.tab === 'storage') R.drawBody(); }, () => { });
  },
  loadPerf() { R.ctx.data.json('/perf', 0).then(j => { R.perf = j; if (R.el && R.tab === 'system') R.drawBody(); }, () => { }); },
  loadLib() { R.ctx.data.json('/api/library', 0).then(j => { R.lib = j; if (R.el && R.tab === 'storage') R.drawBody(); }, () => { }); },

  draw() {
    if (!R.el) return;
    R.$('.rig').classList.toggle('stale', R.stale);
    R.drawReady();
    R.el.querySelectorAll('.rg-tab').forEach(b => {
      const on = b.dataset.tab === R.tab;
      b.classList.toggle('on', on);
      b.setAttribute('aria-selected', on ? 'true' : 'false');
    });
    R.drawBody();
  },

  drawReady() {
    const r = ready(R.st.health, R.st.doctor), box = R.$('.rg-ready'), b = R.$('.rg-ready .fix');
    if (!box || !b) return;
    const warn = r.tone === 'warn';
    box.className = 'rg-ready ' + r.kind + (warn ? ' warn' : '');
    box.querySelector('.dot').className = 'dot ' + (r.kind === 'ready' ? 'ok' : r.kind === 'fault' ? (warn ? 'amber' : 'bad') : 'off');
    box.querySelector('.say').textContent = r.text;
    box.querySelector('.also').textContent = r.more ? '+' + r.more : r.count || '';
    R.fixId = r.kind === 'fault' ? ({ deck: 'streamdeck', spotter: 'crewchief', flags: 'simhub', overlays: 'overlays_running' }[r.id] || r.id) : '';
    const fs = box.querySelector('.fixsay');
    fs.hidden = !R.answer.fix; fs.textContent = R.answer.fix || '';
    b.hidden = r.kind !== 'fault' || r.fix === false;
    b.textContent = R.sessionOn() ? 'IN SESSION' : 'FIX NOW';
    b.disabled = R.sessionOn() || R.stale || !!R.inFlight.fix;
  },

  drawBody() {
    const body = R.$('#rgBody'); if (!body) return;
    if (R.tab === 'system') R.drawSystem(body);
    else if (R.tab === 'room') R.drawRoom(body);
    else if (R.tab === 'hardware') R.drawHardware(body);
    else R.drawStorage(body);
  },

  // ---------------- TAB 1: SYSTEM HEALTH & HARDWARE ARCHITECTURE ----------------
  drawSystem(body) {
    const apps = rows(R.st.health).concat([{
      id: 'pitradio',
      name: 'Pit Radio',
      dot: R.pitRadio && R.pitRadio.ok ? 'ok' : 'off',
      word: R.pitRadio && R.pitRadio.ok ? (R.pitRadio.state || 'ready') : 'offline'
    }]);
    const nt = night(R.st.nightly), q = quiet(R.st.quiet), lr = lastRace(R.perf);
    const mf = R.audit && R.audit.manifest;
    const devList = [];
    if (mf && typeof mf === 'object') {
      if (Array.isArray(mf.devices)) {
        mf.devices.forEach(d => devList.push({ k: cleanRole(d.role || d.type || d.id), v: d.name || d.model || '', sub: cleanEndpoint(d.endpoint || d.status || d.notes || '') }));
      } else {
        Object.keys(mf).forEach(k => {
          const val = mf[k];
          if (val && typeof val === 'object' && !Array.isArray(val)) devList.push({ k: cleanRole(k), v: val.name || val.model || val.host || '', sub: cleanEndpoint(val.url || val.endpoint || val.status || val.notes || '') });
          else if (typeof val === 'string' || typeof val === 'number') devList.push({ k: cleanRole(k), v: String(val), sub: '' });
        });
      }
    }

    const fixMap = { deck: 'streamdeck', spotter: 'crewchief', overlays: 'overlays_running', flags: 'simhub', wheel: 'wheel', sensit: 'sensit' };
    const recN = lr.recent && lr.recent.label ? lr.recent.label.replace(/^LAST\s+/i, '') : '5';

    body.innerHTML =
      '<div class="rg-grid2">' +
        '<section class="rg-card">' +
          '<div class="rg-ch"><span>RIG APPS &amp; SERVICES</span><button type="button" class="btn ghost sm" data-c="doctorcheck"' + (R.sessionOn() ? ' disabled' : '') + '>RUN DOCTOR</button></div>' +
          '<div class="app-grid">' + apps.map(a => {
            const canFix = a.dot === 'bad' && fixMap[a.id] && !R.sessionOn();
            return '<div class="app-tile ' + a.dot + '">' +
              '<i class="dot ' + a.dot + '"></i>' +
              '<div class="app-m"><b>' + esc(up(a.name)) + '</b><span>' + esc(up(a.word || 'OK')) + '</span></div>' +
              (canFix ? '<button type="button" class="btn sm fix" data-fixid="' + esc(fixMap[a.id]) + '">FIX</button>' : '') +
            '</div>';
          }).join('') + '</div>' +
          '<div class="rg-sub-rows">' +
            (nt ? '<div class="kv-row"><span>NIGHT CHECK</span><b class="' + nt.tone + '">' + esc(nt.value) + (nt.names ? ' · ' + esc(nt.names) : '') + '</b></div>' : '') +
            (q ? '<div class="kv-row"><span>QUIET PC</span><b class="' + (q.on ? 'ok' : '') + '">' + (q.on ? 'ACTIVE' : 'STANDBY') + '</b></div>' : '') +
          '</div>' +
        '</section>' +

        '<section class="rg-card">' +
          '<div class="rg-ch"><span>LAST RACE PERFORMANCE</span>' + (lr.where ? '<em>' + esc(lr.where) + '</em>' : '') + '</div>' +
          (lr.kind === 'race'
            ? '<div class="perf-nums">' +
                '<div class="p-stat"><b>' + lr.avg + '</b><span>AVG FPS</span></div>' +
                '<div class="p-stat"><b>' + (lr.low == null ? '–' : lr.low) + '</b><span>LOW FPS</span></div>' +
                (lr.recent ? '<div class="p-stat"><b>' + lr.recent.avg + '</b><span>' + esc(recN) + '-RACE AVG</span></div>' : '') +
                (lr.recent && lr.recent.low != null ? '<div class="p-stat"><b>' + lr.recent.low + '</b><span>' + esc(recN) + '-RACE LOW</span></div>' : '') +
              '</div>' +
              (lr.verdict ? '<div class="perf-v"><span class="v-w ' + lr.verdict.tone + '">' + esc(lr.verdict.word) + '</span><span>' + esc(lr.verdict.detail || '') + '</span></div>' : '')
            : '<div class="rg-empty">' + (lr.kind === 'none' ? 'NO RACE PERFORMANCE LOG YET' : 'READING PERFORMANCE DATA') + '</div>') +
        '</section>' +

        '<section class="rg-card span2">' +
          '<div class="rg-ch"><span>HARDWARE &amp; SUBSYSTEM ARCHITECTURE</span><button type="button" class="btn ghost sm" data-act="reload">REFRESH</button></div>' +
          '<div class="hw-grid">' +
            '<div class="hw-tile"><span>THEME</span><b>' + esc(up((R.audit && R.audit.theme) || (R.st.settings && R.st.settings.theme) || 'ATELIER')) + '</b></div>' +
            '<div class="hw-tile"><span>ROOM LIGHTS</span><b class="' + (R.room && R.room.configured ? 'ok' : '') + '">' + (R.room && R.room.configured ? up(R.room.scene || 'READY') : 'UNCONFIGURED') + '</b></div>' +
            '<div class="hw-tile"><span>SEAT HAPTICS</span><b>' + esc(up((R.audit && R.audit.haptics && R.audit.haptics.class) || 'GT')) + '</b></div>' +
            '<div class="hw-tile"><span>PROTESTS READY</span><b class="' + (R.audit && R.audit.protests && R.audit.protests.readyCount > 0 ? 'bad' : 'ok') + '">' + ((R.audit && R.audit.protests && R.audit.protests.readyCount) || 0) + '</b></div>' +
            devList.slice(0, 8).map(d => '<div class="hw-tile"><span>' + esc(d.k) + '</span><b>' + esc(d.v) + '</b>' + (d.sub ? '<em>' + esc(d.sub) + '</em>' : '') + '</div>').join('') +
          '</div>' +
        '</section>' +
      '</div>';
  },

  // ---------------- TAB 2: ROOM & ATMOSPHERE (Inline HA Lights, Flag Sync, HomePod, AC, Gallery, Themes) ----------------
  drawRoom(body) {
    const rm = R.room || {}, rawSc = (rm.scene || '').toLowerCase();
    const sc = rawSc.indexOf('theme_') === 0 ? 'ignition' : rawSc;
    const hf = R.haFlags || {};
    const hfOn = hf.enabled !== false;
    const autoOn = rm.auto !== false;
    const ac = R.st.ac || {}, pre = acPreset(ac);
    const theme = ((R.st.settings && R.st.settings.theme) || document.documentElement.dataset.theme || 'atelier').toLowerCase();
    const busy = R.stale || R.sessionOn();
    const scenes = [['race', 'RACE'], ['ignition', 'IGNITION'], ['showroom', 'SHOWROOM'], ['bright', 'BRIGHT'], ['dim', 'DIM'], ['off', 'OFF']];
    const themes = [
      ['atelier', 'ATELIER', 'Motorsport Gold'],
      ['silverstone', 'SILVERSTONE', 'Telemetry Cyan'],
      ['chrono', 'CHRONO', 'Emerald Chrono'],
      ['monza', 'MONZA', 'Scuderia Red']
    ];
    const galOn = R.gal ? (R.gal.enabled !== false && R.gal.on !== false) : true;
    const sr = R.st.showroom || {};
    const srOn = !!sr.active;
    const srIdx = num(sr.actIndex) ? sr.actIndex : -1;
    const srPill = srOn
      ? '<span class="rg-pill ok">LIVE · ACT ' + (srIdx + 1) + '/3 ' + esc(up(sr.actName || '')) + '</span>'
      : '<span class="rg-pill off">STANDBY · 3 ACTS</span>';

    const totalBulbs = 7;
    const unavail = num(rm.unavailableLights) ? rm.unavailableLights : 0;
    const onlineBulbs = Math.max(0, totalBulbs - unavail);
    const bulbPill = !rm.configured
      ? '<span class="rg-pill off">NOT CONFIGURED</span>'
      : unavail > 0
        ? '<span class="rg-pill warn">' + unavail + ' UNAVAILABLE · ' + onlineBulbs + '/' + totalBulbs + '</span>'
        : '<span class="rg-pill ok">' + onlineBulbs + '/' + totalBulbs + ' ONLINE</span>';

    const rawFlag = (hf.flag || (hfOn ? 'idle' : 'off')).toLowerCase();
    const flagMap = {
      idle: ['IDLE', 'off'], off: ['OFF', 'off'], calm: ['CALM', 'ok'],
      green: ['GREEN', 'ok'], yellow: ['YELLOW', 'warn'], checkered: ['CHECKERED', 'warn'],
      pit_limiter: ['PIT', 'cyan'], blue: ['BLUE', 'cyan'],
      red: ['RED', 'bad'], black: ['BLACK', 'bad'], meatball: ['MEATBALL', 'bad']
    };
    const [flagLbl, flagTone] = flagMap[rawFlag] || [up(rawFlag), 'off'];
    const todChip = hf.timeOfDay ? '<span class="rg-pill cyan">TOD: ' + esc(up(hf.timeOfDay)) + '</span>' : '';

    body.innerHTML =
      '<div class="rg-grid2">' +
        '<section class="rg-card">' +
          '<div class="rg-ch"><span>OFFICE LIGHTS (HOME ASSISTANT)</span>' + bulbPill + '</div>' +
          '<div class="btn-grid3">' +
            scenes.map(s => {
              const isSr = s[0] === 'showroom';
              const isOn = isSr ? (srOn || sc === 'showroom') : (sc === s[0]);
              return '<button type="button" class="tile-btn' + (isOn ? ' on' : '') + '" data-c="' + (isSr ? 'showroom' : 'room') + '" data-a="' + (isSr ? 'toggle' : s[0]) + '"' + (isSr && busy ? ' disabled' : '') + '><b>' + s[1] + '</b>' + (isOn ? '<span>ACTIVE</span>' : '') + '</button>';
            }).join('') +
          '</div>' +
          '<div class="rg-ch mt"><span>SHOWROOM REHEARSAL (3-ACT)</span>' + srPill + '</div>' +
          '<div class="sr-ctl-grid">' +
            '<button type="button" class="tile-btn' + (srOn ? ' on' : '') + '" data-c="showroom" data-a="' + (srOn ? 'stop' : 'start') + '"' + (busy ? ' disabled' : '') + '><b>' + (srOn ? 'STOP SHOWROOM' : 'START SHOWROOM') + '</b><span>LIGHTS + VIDEO + .IBT</span></button>' +
            '<button type="button" class="tile-btn' + (srOn && srIdx === 0 ? ' on' : '') + '" data-c="showroom" data-a="act1"' + (busy ? ' disabled' : '') + '><b>01 IGNITION</b><span>HERO + RIG</span></button>' +
            '<button type="button" class="tile-btn' + (srOn && srIdx === 1 ? ' on' : '') + '" data-c="showroom" data-a="act2"' + (busy ? ' disabled' : '') + '><b>02 CINEMA</b><span>1440P60 REEL</span></button>' +
            '<button type="button" class="tile-btn' + (srOn && srIdx === 2 ? ' on' : '') + '" data-c="showroom" data-a="act3"' + (busy ? ' disabled' : '') + '><b>03 PIT WALL</b><span>LIVE .IBT</span></button>' +
          '</div>' +
          '<div class="rg-ch mt"><span>TELEMETRY FLAG SYNC</span><div class="rg-pills"><span class="rg-pill ' + flagTone + '">FLAG: ' + esc(flagLbl) + '</span>' + todChip + '</div></div>' +
          '<div class="btn-grid2">' +
            '<button type="button" class="tile-btn' + (hfOn ? ' on' : '') + '" data-c="haflags" data-a="toggle"><b>TELEMETRY FLAG SYNC: ' + (hfOn ? 'ON' : 'OFF') + '</b><span>DESK WALL-WASH + TOD</span></button>' +
            '<button type="button" class="tile-btn' + (autoOn ? ' on' : '') + '" data-c="room" data-a="auto"><b>AUTO-SCENE: ' + (autoOn ? 'ON' : 'OFF') + '</b><span>AUTO RACE / IGNITION</span></button>' +
          '</div>' +
          (R.answer.room ? '<div class="kv-note">' + esc(R.answer.room) + '</div>' : '') +
          '<div class="rg-ch mt"><span>OFFICE HOMEPOD MUSIC</span></div>' +
          '<div class="btn-grid4">' +
            '<button type="button" class="tile-btn" data-c="room" data-a="music_toggle"><b>PLAY / PAUSE</b></button>' +
            '<button type="button" class="tile-btn" data-c="room" data-a="music_next"><b>NEXT TRACK</b></button>' +
            '<button type="button" class="tile-btn" data-c="room" data-a="music_vol_down"><b>VOL −</b></button>' +
            '<button type="button" class="tile-btn" data-c="room" data-a="music_vol_up"><b>VOL +</b></button>' +
          '</div>' +
        '</section>' +

        '<section class="rg-card">' +
          '<div class="rg-ch"><span>MIDEA ROOM AC</span><em>' + (ac.connected ? (ac.on ? up(modeWord(ac.mode)) + DOT + 'FAN ' + up(fanWord(ac.fan)) : 'OFF') : 'NOT CONNECTED') + '</em></div>' +
          (ac.connected
            ? '<div class="ac-inline">' +
                '<div class="ac-row">' +
                  '<button type="button" class="tile-btn' + (ac.on ? ' on' : '') + '" data-c="acpower"><b>POWER: ' + (ac.on ? 'ON' : 'OFF') + '</b></button>' +
                  '<button type="button" class="tile-btn' + (ac.auto ? ' on' : '') + '" data-c="acauto"><b>AUTO-COOL: ' + (ac.auto ? 'ON' : 'OFF') + '</b></button>' +
                '</div>' +
                '<div class="ac-temp">' +
                  '<button type="button" class="btn" data-c="actemp" data-a="-1">−</button>' +
                  '<div class="ac-tval"><b>' + (num(ac.target_f) ? ac.target_f + '°F' : '–') + '</b><span>ROOM ' + (num(ac.room_f) ? ac.room_f + '°F' : '–') + '</span></div>' +
                  '<button type="button" class="btn" data-c="actemp" data-a="+1">+</button>' +
                '</div>' +
                '<div class="btn-grid3">' +
                  [['max', 'MAX COOL', '64°F HIGH'], ['comfort', 'COMFORT', '72°F AUTO'], ['quiet', 'QUIET', '72°F LOW']].map(p =>
                    '<button type="button" class="tile-btn' + (pre === p[0] ? ' on' : '') + '" data-c="acpreset" data-a="' + p[0] + '"><b>' + p[1] + '</b><span>' + p[2] + '</span></button>').join('') +
                '</div>' +
              '</div>'
            : '<div class="rg-empty">AC bridge offline or reading state.</div>') +
        '</section>' +

        '<section class="rg-card">' +
          '<div class="rg-ch"><span>LIVE THEME SWITCHER</span><em>SYNCED TO LIGHTS &amp; PHONE</em></div>' +
          '<div class="btn-grid4">' +
            themes.map(t => '<button type="button" class="tile-btn' + (theme === t[0] ? ' on' : '') + '" data-c="theme" data-a="' + t[0] + '"><b>' + t[1] + '</b><span>' + t[2] + '</span></button>').join('') +
          '</div>' +
        '</section>' +

        '<section class="rg-card">' +
          '<div class="rg-ch"><span>SIDE-SCREEN GALLERY</span><em>' + (R.gal && num(R.gal.count) ? R.gal.count + ' PHOTOS' : 'TRIPLES SLIDESHOW') + '</em></div>' +
          '<div class="btn-grid4">' +
            '<button type="button" class="tile-btn' + (galOn ? ' on' : '') + '" data-c="galon"><b>GALLERY ON</b></button>' +
            '<button type="button" class="tile-btn' + (!galOn ? ' on' : '') + '" data-c="galoff"><b>GALLERY OFF</b></button>' +
            '<button type="button" class="tile-btn" data-c="galnext"><b>NEXT PAIR</b></button>' +
            '<button type="button" class="tile-btn" data-c="galfetch" data-a="run"' + (busy ? ' disabled' : '') + '><b>REFRESH PHOTOS</b></button>' +
          '</div>' +
        '</section>' +
      '</div>';
  },

  // ---------------- TAB 3: HARDWARE & AUDIO (SensitHaptics, Sound Mixer, Overlays, Voice/G61) ----------------
  drawHardware(body) {
    const hapt = (R.audit && R.audit.haptics) || {}, curClass = (hapt.class || 'gt').toLowerCase();
    const snd = R.snd || {}, ov = R.ov || {}, ovPre = activeOvPreset(ov), s = R.st.settings || {};
    const mic = micText(s), vox = voiceText(s), sndOn = s.startupSound !== false;

    body.innerHTML =
      '<div class="rg-grid2">' +
        '<section class="rg-card">' +
          '<div class="rg-ch"><span>SENSITHAPTICS SEAT CLASS SYNC</span><em>' + esc(hapt.lastCar ? 'AUTO · ' + up(hapt.lastCar) : 'MTC-P EXTREME') + '</em></div>' +
          '<div class="btn-grid4">' +
            [['gt', 'GT / GT3'], ['tcr', 'TCR / FWD'], ['formula', 'FORMULA'], ['oval', 'OVAL']].map(c =>
              '<button type="button" class="tile-btn' + (curClass === c[0] ? ' on' : '') + '" data-c="haptics" data-a="' + c[0] + '"><b>' + up(c[0]) + '</b><span>' + c[1] + '</span></button>').join('') +
          '</div>' +
          '<div class="rg-ch mt"><span>VOICE, MIC &amp; GARAGE 61</span>' +
            '<span class="rg-pill ' + (R.pitRadio && R.pitRadio.ok ? 'ok' : 'off') + '">' +
              (R.pitRadio && R.pitRadio.ok ? 'PIT RADIO: ' + esc(up(R.pitRadio.state || 'READY')) : 'PIT RADIO: OFFLINE') +
            '</span></div>' +
          '<div class="rg-sub-rows">' +
            '<div class="kv-row"><span>MICROPHONE</span><b>' + esc(up(mic.name)) + '</b><div class="kv-acts"><button type="button" class="btn ghost sm" data-c="mic" data-a="next">NEXT MIC</button><button type="button" class="btn ghost sm" data-c="talk" data-a="testmic">TEST MIC</button></div></div>' +
            (R.answer.mic ? '<div class="kv-note">' + esc(R.answer.mic) + '</div>' : '') +
            '<div class="kv-row"><span>VOICE AI</span><b class="' + (vox.tone || '').trim() + '">' + esc(vox.word) + '</b>' +
              (pasteKeyShown(s) ? '<button type="button" class="btn sm" data-c="voicekey" data-a="paste">PASTE KEY</button>' : '') + '</div>' +
            (R.answer.key ? '<div class="kv-note bad">' + esc(R.answer.key) + '</div>' : '') +
            '<div class="kv-row"><span>PIT RADIO VOICE ENGINE</span><b class="' + (R.pitRadio && R.pitRadio.ok ? 'ok' : '') + '">' +
              (R.pitRadio && R.pitRadio.ok
                ? 'READY' + (R.pitRadio.sttBackend ? DOT + esc(up(R.pitRadio.sttBackend)) : '')
                : 'OFFLINE') +
            '</b></div>' +
            '<div class="kv-row"><span>GARAGE 61 API</span><b class="' + (R.g61 && R.g61.configured ? 'ok' : 'amber') + '">' + (R.g61 && R.g61.configured ? 'ACTIVE (' + (R.g61.cachedRefs || 0) + ' CACHED)' : 'NOT CONNECTED · ADD API TOKEN') + '</b></div>' +
          '</div>' +
        '</section>' +

        '<section class="rg-card">' +
          '<div class="rg-ch"><span>SOUND MIXER</span><button type="button" class="btn ghost sm" data-c="startupsound" data-a="' + (sndOn ? 'off' : 'on') + '">START-UP SOUND: ' + (sndOn ? 'ON' : 'OFF') + '</button></div>' +
          '<div class="btn-grid3">' +
            [['race', 'RACE'], ['cruise', 'CRUISE'], ['night', 'NIGHT']].map(p =>
              '<button type="button" class="tile-btn' + (snd.preset === p[0] ? ' on' : '') + '" data-c="sndpreset" data-a="' + p[0] + '"><b>' + p[1] + '</b></button>').join('') +
          '</div>' +
          '<div class="snd-list">' +
            ((snd.items || []).map(it => {
              const live = it.live !== false;
              return '<div class="snd-row' + (it.mute ? ' muted' : '') + '">' +
                '<span class="sn">' + esc(up(it.name)) + '</span>' +
                '<button type="button" class="btn ghost sm" data-c="sndvol" data-a="' + esc(it.id) + ':-10"' + (!live ? ' disabled' : '') + '>−</button>' +
                '<div class="sbar"><i style="width:' + (live ? it.vol : 0) + '%"></i></div>' +
                '<span class="sv">' + (live ? (it.mute ? 'MUTE' : it.vol + '%') : 'IDLE') + '</span>' +
                '<button type="button" class="btn ghost sm" data-c="sndvol" data-a="' + esc(it.id) + ':+10"' + (!live ? ' disabled' : '') + '>+</button>' +
                '<button type="button" class="btn ' + (it.mute ? 'danger' : 'ghost') + ' sm" data-c="sndmute" data-a="' + esc(it.id) + '"' + (!live ? ' disabled' : '') + '>MUTE</button>' +
              '</div>';
            }).join('') || '<div class="rg-empty">Sound mixer initializing.</div>') +
          '</div>' +
        '</section>' +

        '<section class="rg-card span2">' +
          '<div class="rg-ch"><span>IN-SIM OVERLAYS &amp; DELTA BAR</span><em>PRESET: ' + esc(up(ovPre || 'CUSTOM')) + '</em></div>' +
          '<div class="btn-grid5">' +
            ['race', 'practice', 'quali', 'minimal', 'friends'].map(p =>
              '<button type="button" class="tile-btn' + (ovPre === p ? ' on' : '') + '" data-c="ovpreset" data-a="' + p + '"><b>' + up(p) + '</b></button>').join('') +
          '</div>' +
          '<div class="ov-grid">' +
            ((ov.widgets || []).map(w =>
              '<button type="button" class="tile-btn' + (w.on ? ' on' : '') + '" data-c="ovtoggle" data-a="' + esc(w.id) + '"><b>' + esc(up(w.name)) + '</b><span>' + (w.on ? 'ON' : 'OFF') + '</span></button>').join('')) +
            '<button type="button" class="tile-btn' + (ov.delta && ov.delta.on ? ' on' : '') + '" data-c="deltaon"><b>DELTA BAR</b><span>' + (ov.delta && ov.delta.on ? 'ON' : 'OFF') + '</span></button>' +
            '<button type="button" class="tile-btn" data-c="deltaref"><b>DELTA VS</b><span>' + esc(up((ov.delta && ov.delta.ref) || 'NEXT')) + '</span></button>' +
          '</div>' +
        '</section>' +
      '</div>';
  },

  // ---------------- TAB 4: STORAGE, YOUTUBE & PHONES ----------------
  drawStorage(body) {
    const stg = R.lib && R.lib.storage, dsk = disk(stg), busy = R.sessionOn();
    const yt = R.lib && R.lib.youtube, priv = String((yt && yt.privacy) || 'unlisted').toLowerCase();
    const titles = (R.lib && R.lib.titles) || [], curIdx = (yt && yt.template) || 1, curT = titles[curIdx - 1] || '';
    const uniqueTitles = [];
    titles.forEach((t, i) => { if (t && !uniqueTitles.some(x => x.t === t)) uniqueTitles.push({ n: i + 1, t }); });
    const ph = phoneText(R.st.settings);
    const lanIp = (R.st.settings && R.st.settings.phone && R.st.settings.phone.ip) || '192.168.7.13';
    const pairUrl = 'http://' + lanIp + ':8199/phone/';

    // Storage Allocation Bar calculation (freeGb, trashGb, totalGb or vaultGb)
    const freeGb = stg && num(stg.freeGb) ? stg.freeGb : 0;
    const trashGb = stg && num(stg.trashGb) ? stg.trashGb : 0;
    const vaultGb = stg && num(stg.usedGb) ? stg.usedGb : ((R.lib && Array.isArray(R.lib.races)) ? R.lib.races.reduce((a, x) => a + (x.mb || 0), 0) / 1024 : 0);
    const totalGb = stg && num(stg.totalGb) && stg.totalGb > 0 ? stg.totalGb : Math.max(freeGb + trashGb + vaultGb, 1);
    const usedPct = Math.min(100, Math.max(2, Math.round((vaultGb / totalGb) * 100)));
    const trashPct = Math.min(100 - usedPct, Math.round((trashGb / totalGb) * 100));

    body.innerHTML =
      '<div class="rg-grid2">' +
        '<section class="rg-card">' +
          '<div class="rg-ch"><span>RECORDINGS &amp; DISK STORAGE</span><em>' + esc(Math.round(vaultGb) + ' GB VAULT') + '</em></div>' +
          '<div class="kv-row"><span>FREE SPACE</span><b class="' + (dsk && dsk.low ? 'bad' : 'ok') + '">' + esc(dsk ? dsk.value : '–') + '</b></div>' +
          '<div class="dsk-alloc">' +
            '<div class="dsk-bar"><i class="seg-used" style="width:' + usedPct + '%"></i>' + (trashPct > 0 ? '<i class="seg-trash" style="width:' + trashPct + '%"></i>' : '') + '</div>' +
            '<div class="dsk-legend">' +
              '<span><i class="sw used"></i>VAULT ' + vaultGb.toFixed(1) + ' GB</span>' +
              (trashGb >= 0.5 ? '<span><i class="sw trash"></i>TRASH ' + trashGb.toFixed(1) + ' GB</span>' : '') +
              '<span><i class="sw free"></i>FREE ' + Math.round(freeGb) + ' GB</span>' +
            '</div>' +
          '</div>' +
          (R.answer.disk ? '<div class="kv-note">' + esc(R.answer.disk) + '</div>' : '') +
          (dsk && dsk.trashGb >= 1
            ? '<div class="rg-acts">' + (R.confirmTrash
                ? '<button type="button" class="btn danger" data-act="emptyyes"' + (busy ? ' disabled' : '') + '>CONFIRM EMPTY ' + dsk.trashGb + ' GB</button><button type="button" class="btn ghost" data-act="emptyno">CANCEL</button>'
                : '<button type="button" class="btn" data-act="empty"' + (busy ? ' disabled' : '') + '>EMPTY TRASH (' + dsk.trashGb + ' GB)</button>') + '</div>'
            : '<div class="rg-empty">Trash is empty · recordings archive healthy.</div>') +
        '</section>' +

        '<section class="rg-card">' +
          '<div class="rg-ch"><span>PAIRED PHONES &amp; COMPANION LAN</span><em>' + esc(ph.word) + '</em></div>' +
          '<div class="pair-card">' +
            '<div class="pair-meta"><span>QUICK PAIR PHONE COMPANION</span><b>' + esc(pairUrl) + '</b><em>Open on iPhone Safari (same Wi-Fi) → Add to Home Screen</em></div>' +
            '<button type="button" class="btn ghost sm" data-act="copypair" data-url="' + esc(pairUrl) + '">COPY URL</button>' +
          '</div>' +
          (R.devices && R.devices.length
            ? '<div class="ph-list">' + R.devices.map(dv =>
                '<div class="kv-row"><div><b>' + esc(up(dv.name)) + '</b><span class="sub">PAIRED ' + esc(up(dv.since)) + DOT + esc(up(dv.seen)) + '</span></div>' +
                  (R.confirmForget === dv.id
                    ? '<button type="button" class="btn danger sm" data-act="forgetyes" data-id="' + esc(dv.id) + '">CONFIRM FORGET</button>'
                    : '<button type="button" class="btn ghost sm" data-act="forget" data-id="' + esc(dv.id) + '">FORGET</button>') +
                '</div>').join('') + '</div>'
            : '<div class="rg-empty">No paired phones yet · open the URL above on iPhone to pair.</div>') +
        '</section>' +

        '<section class="rg-card span2">' +
          '<div class="rg-ch"><span>YOUTUBE UPLOAD DEFAULTS &amp; TITLE FORMAT</span>' +
            '<div class="kv-acts">' +
              [['unlisted', 'UNLISTED'], ['private', 'PRIVATE'], ['public', 'PUBLIC']].map(p =>
                '<button type="button" class="tile-btn sm' + (priv === p[0] ? ' on' : '') + '" data-c="ytprivacy" data-a="' + p[0] + '"><b>' + p[1] + '</b></button>').join('') +
            '</div>' +
          '</div>' +
          '<div class="yt-list">' +
            (uniqueTitles.map(x =>
              '<button type="button" class="yt-pick' + (x.t === curT ? ' on' : '') + '" data-act="ytpick" data-n="' + x.n + '"><span>' + esc(x.t) + '</span>' + (x.t === curT ? '<b>ACTIVE</b>' : '') + '</button>').join('') || '<div class="rg-empty">No title templates loaded.</div>') +
          '</div>' +
        '</section>' +
      '</div>';
  },

  // ---------------- ACTIONS ----------------
  fix(id) {
    if (R.stale || R.inFlight.fix || R.sessionOn()) return;
    R.inFlight.fix = true; R.drawReady();
    Promise.resolve(R.ctx.data.fetch('/api/do?c=doctorfix&a=' + encodeURIComponent(id || ''))).then(async r => {
      let j = null; try { j = JSON.parse(await r.text()); } catch (e) { }
      R.answer.fix = j && j.say ? up(j.say) : 'SENT';
      setTimeout(() => { R.answer.fix = ''; if (R.el) R.drawReady(); }, 6000);
    }, () => null).then(() => { R.inFlight.fix = false; if (R.el) R.drawReady(); });
  },

  step(b) {
    const a = b.dataset.act;
    if (a === 'reload') { R.loadAll(); return; }
    if (a === 'empty') { R.confirmTrash = true; R.drawBody(); return; }
    if (a === 'emptyno') { R.confirmTrash = false; R.drawBody(); return; }
    if (a === 'emptyyes') {
      R.confirmTrash = false;
      R.ctx.data.fetch('/api/do?c=raceempty').then(r => { R.answer.disk = r.ok ? 'EMPTYING TRASH' : 'NOT NOW'; R.loadLib(); if (R.el) R.drawBody(); }, () => { });
      return;
    }
    if (a === 'ytpick') {
      const n = +b.dataset.n;
      if (R.lib && R.lib.youtube) R.lib.youtube = Object.assign({}, R.lib.youtube, { template: n });
      R.drawBody();
      R.ctx.data.fetch('/api/do?c=yttemplate&a=' + n).then(() => R.loadLib(), () => { });
      return;
    }
    if (a === 'copypair') {
      const u = b.dataset.url || '';
      if (u && navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(u).then(() => {
          if (R.ctx && R.ctx.banner) { R.ctx.banner('COMPANION URL COPIED'); setTimeout(() => R.ctx && R.ctx.banner(''), 3000); }
        }, () => { });
      }
      return;
    }
    if (a === 'forget') { R.confirmForget = b.dataset.id || ''; R.drawBody(); return; }
    if (a === 'forgetyes') {
      const id = b.dataset.id || ''; R.confirmForget = '';
      R.ctx.data.fetch('/phone/revoke?id=' + encodeURIComponent(id)).then(() => {
        R.ctx.data.json('/phone/devices', 0).then(j => { R.devices = (j && j.devices) || []; if (R.el) R.drawBody(); }, () => { });
      }, () => { });
      return;
    }
  },

  press(b) {
    if (R.stale || b.disabled) return;
    const c = b.dataset.c, a = b.dataset.a || '';
    if (c === 'theme' && a) {
      document.documentElement.dataset.theme = a;
      if (!R.st.settings) R.st.settings = {};
      R.st.settings.theme = a;
      R.drawBody();
    }
    if (c === 'haptics' && a && R.audit && R.audit.haptics) {
      R.audit.haptics.class = a;
      R.drawBody();
    }
    if (c === 'room' && a === 'auto') {
      if (!R.room) R.room = {};
      R.room.auto = !(R.room.auto !== false);
      R.drawBody();
    } else if (c === 'room' && a && !/^music_/.test(a)) {
      if (!R.room) R.room = {};
      R.room.scene = a;
      R.drawBody();
    }
    if (c === 'haflags' && a === 'toggle') {
      if (!R.haFlags) R.haFlags = { enabled: true, flag: 'idle' };
      R.haFlags.enabled = !R.haFlags.enabled;
      R.haFlags.flag = R.haFlags.enabled ? 'idle' : 'off';
      R.drawBody();
    }
    if (c === 'ytprivacy' && R.lib && R.lib.youtube) {
      R.lib.youtube = Object.assign({}, R.lib.youtube, { privacy: a });
      R.drawBody();
    }
    const url = '/api/do?c=' + encodeURIComponent(c) + (a ? '&a=' + encodeURIComponent(a) : '');
    Promise.resolve(R.ctx.data.fetch(url)).then(async r => {
      let j = null; try { j = JSON.parse(await r.text()); } catch (e) { }
      if (!r || !r.ok) {
        const say = (j && typeof j.say === 'string' && !/^(no|ok)$/i.test(j.say.trim())) ? up(j.say) : ('ACTION FAILED · ' + up(c));
        if (R.ctx && R.ctx.banner) {
          R.ctx.banner(say);
          setTimeout(() => R.ctx && R.ctx.banner(''), 4000);
        }
      }
      if (c === 'talk' && a === 'testmic') {
        R.answer.mic = j && j.say ? up(j.say) : 'TEST COMPLETE';
        setTimeout(() => { R.answer.mic = ''; if (R.el && R.tab === 'hardware') R.drawBody(); }, 6000);
        if (R.el) R.drawBody();
      } else if (c === 'voicekey') {
        if (r && r.ok && j && j.ok && j.provider) {
          R.answer.key = '';
          R.st.settings = Object.assign({}, R.st.settings || {}, { voice: j.voice || j.provider, voiceKeyFile: true });
        } else {
          R.answer.key = (j && j.say) ? up(j.say) : 'NO KEY ON CLIPBOARD';
          setTimeout(() => { R.answer.key = ''; if (R.el && R.tab === 'hardware') R.drawBody(); }, 6000);
        }
        if (R.el) R.drawBody();
      } else if (j && j.mics) {
        R.st.settings = Object.assign({}, R.st.settings || {}, j);
        if (R.el) R.drawBody();
      }
      if (/^snd/.test(c)) setTimeout(() => R.ctx && R.ctx.data.json('/sound', 0).then(x => { R.snd = x; if (R.el && R.tab === 'hardware') R.drawBody(); }, () => { }), 350);
      if (/^(ov|delta)/.test(c)) setTimeout(() => R.ctx && R.ctx.data.json('/overlays', 0).then(x => { R.ov = x; if (R.el && R.tab === 'hardware') R.drawBody(); }, () => { }), 450);
      if (/^gal/.test(c)) setTimeout(() => R.ctx && R.ctx.data.json('/gallery', 0).then(x => { R.gal = x; if (R.el && R.tab === 'room') R.drawBody(); }, () => { }), 500);
      if (c === 'haflags') setTimeout(() => R.ctx && R.ctx.data.json('/api/ha/flags', 0).then(x => { R.haFlags = x; if (R.el && R.tab === 'room') R.drawBody(); }, () => { }), 300);
      if (c === 'haptics') {
        setTimeout(() => R.ctx && R.ctx.data.json('/api/audit', 0).then(x => { if (x) R.audit = x; if (R.el) R.drawBody(); }, () => { }), 450);
      }
      if (c === 'room' || c === 'theme') {
        setTimeout(() => R.ctx && R.ctx.data.json('/api/room', 0).then(x => { R.room = x; if (R.el && R.tab === 'room') R.drawBody(); }, () => { }), c === 'room' && a === 'auto' ? 350 : 900);
      }
    }, () => {
      if (R.ctx && R.ctx.banner) { R.ctx.banner('PADDOCK NOT ANSWERING'); setTimeout(() => R.ctx && R.ctx.banner(''), 4000); }
    });
  }
};

export default {
  name: 'rig', title: 'COCKPIT',
  mount(el, ctx) { R.mount(el, ctx); },
  unmount() { R.unmount(); },
};
export const Rig = R;
