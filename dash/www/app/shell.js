// PADDOCK V2 SHELL: 5 Doors (HOME, GARAGE, DEBRIEF, STUDIO, COCKPIT), compact 56px header with live Official Protest
// Alert badge, Rig Ready 7/7 pill, and live digital clock & date. Preserves the driving guard, Friends mode, Startup,
// flag edge glow, one-line status banner, and idle/T-10 return to HOME.
import { Flags } from './lib/flags.js';
import { Startup as StartupMod } from './pages/startup.js';
import { ShowroomOverlay } from './lib/showroom.js';

const data = window.data;
const QS = new URLSearchParams(location.search);
const DOORS = ['home', 'garage', 'review', 'races', 'rig'];
const NAV_TO = {
  home: 'home', garage: 'garage', mydrive: 'garage', livery: 'garage', official: 'garage',
  races: 'races', studio: 'races', review: 'review', debrief: 'review', rig: 'rig', cockpit: 'rig',
  sessions: 'review', coach: 'review', vault: 'races', perf: 'rig'
};
const NAV_SERVER = new Set(['home', 'garage', 'races', 'review', 'rig']);
const NAV_PARTS = ['nav', 'vaultNav', 'perfNav'];
const RIG_APPS = ['ui', 'deck', 'cc', 'overlays', 'simhub', 'wheel', 'sensit'];
const STALE_MS = 3000, OFF_WAIT_MS = 5000, KEYMSG_MS = 4000, KEYMSG_NO_MS = 8000, BOOT_GRACE_MS = 3000, ECHO_MS = 3000;

function keyShowMs(m) { const v = +m.showMs; return v >= 1000 && v <= 20000 ? v : m.kind === 'no' ? KEYMSG_NO_MS : KEYMSG_MS; }

const OFFLINE_TEXT = 'PADDOCK OFFLINE · PRESS HOME';
const RESTART_TEXT = 'RESTARTING';
const TOW_TEXT = 'RESET CAR · WAIT';
const KIDS_TEXT = 'KIDS · LOCKED · KIDS THEN HOME';
const DECK_TEXT = 'DECK RESTARTING';
const RESTART_MS = 30000;
const IDLE_VARS = ['SessionFlags', 'IsReplayPlaying', 'IsOnTrack', 'SessionNum'];
const $ = id => document.getElementById(id);
const bootAt = performance.now();

/* ---------------- the router ---------------- */
const pageKey = o => {
  const c = {};
  for (const k in o || {}) if (k !== 'from' && k !== 'why' && k !== 'part' && o[k] !== undefined) c[k] = o[k];
  return JSON.stringify(c);
};

const Shell = {
  cur: '', curKey: '{}', page: null, scope: null, mods: {}, pageBanner: null, openedBy: '', seen: {}, navTo: {},
  block: false, pending: null, echo: [], echoSeq: [],
  told: [], msgs: [], log: [], seenOnline: false,

  note(s) { this.log.push(s); if (this.log.length > 60) this.log.shift(); },

  go(name, opts) {
    opts = opts || {};
    if (!DOORS.includes(name)) name = NAV_TO[name] || 'home';
    if (this.block) { this.note('refused ' + name + ':' + (opts.from || '') + (opts.why ? ':' + opts.why : '')); return false; }
    this.note(name + ':' + (opts.from || '') + (opts.why ? ':' + opts.why : ''));
    if (opts.from !== 'idle') Idle.at = performance.now();
    const key = pageKey(opts);
    if (name === this.cur && key === this.curKey) return true;
    const from = this.cur;
    this.unmount();
    this.cur = name; this.curKey = key;
    this.openedBy = opts.from === 'nav' ? opts.part || 'nav' : opts.from || '';
    document.body.classList.toggle('at-home', name === 'home');
    document.querySelectorAll('link[data-page]').forEach(l => { l.disabled = l.dataset.page !== name; });
    this.doors(name);
    if (location.hash !== '#/' + name) { try { history.replaceState(null, '', '#/' + name); } catch (e) { location.hash = '#/' + name; } }
    if (opts.from === 'press' || opts.from === 'idle') {
      if (NAV_SERVER.has(name)) this.tell('/api/nav?to=' + name, name);
      if (from && from !== name) {
        if (this.navTo.vaultNav && NAV_TO[this.navTo.vaultNav] === from) this.tell('/api/do?c=vkclose');
        if (this.navTo.perfNav && NAV_TO[this.navTo.perfNav] === from) this.tell('/api/do?c=perfclose');
      }
    }
    Idle.opened(opts.from);
    this.mount(name, opts);
    return true;
  },
  close(why) { return this.go('home', { from: 'press', why: why || 'close' }); },
  doors(name) {
    document.querySelectorAll('.door').forEach(b => {
      const on = b.dataset.door === name;
      b.classList.toggle('on', on);
      b.setAttribute('aria-current', on ? 'page' : 'false');
    });
  },

  async mount(name, opts) {
    const scope = this.scope = { live: true, offs: [] };
    const el = $('page');
    let mod;
    try { mod = await this.load(name); }
    catch (e) { console.error(e); if (scope.live) this.message(el, name.toUpperCase() + ' · NOT OPEN · PRESS HOME'); return; }
    if (!scope.live) return;
    const ctx = {
      data: this.scoped(scope), Fmt: window.Fmt, opts: opts || {},
      go: (n, o) => this.go(n, Object.assign({ from: 'press' }, o || {})),
      close: () => this.close('page'),
      banner: t => { if (!scope.live) return; this.pageBanner = t ? String(t) : null; Banner.draw(); },
      kidsOn: () => Banner.kidsOn(),
      driving: () => this.block,
    };
    try {
      mod.mount(el, ctx); this.page = mod;
      if (mod.onState && data.seq >= 0 && data.state) {
        const all = {}; for (const k in data.state) all[k] = true;
        mod.onState(data.state, all);
      }
    } catch (e) { console.error(e); this.message(el, name.toUpperCase() + ' · NOT OPEN · PRESS HOME'); }
  },
  load(name) {
    if (!this.mods[name]) this.mods[name] = import('./pages/' + name + '.js').then(m => m.default, e => { delete this.mods[name]; throw e; });
    return this.mods[name];
  },
  message(el, text) { el.replaceChildren(); const d = document.createElement('div'); d.className = 'shell-msg'; d.textContent = text; el.appendChild(d); },

  unmount() {
    const p = this.page, s = this.scope;
    this.page = null; this.scope = null;
    if (s) s.live = false;
    if (p && p.unmount) { try { p.unmount(); } catch (e) { console.error(e); } }
    if (s) s.offs.forEach(off => { try { off(); } catch (e) { } });
    this.pageBanner = null; document.body.classList.remove('page-bar'); Banner.draw();
    $('page').replaceChildren();
    this.cur = '';
  },

  scoped(scope) {
    const d = Object.create(data);
    const keep = off => { if (typeof off === 'function') scope.offs.push(off); return off; };
    d.on = (n, f) => keep(data.on(n, f));
    d.onList = (n, f) => keep(data.onList ? data.onList(n, f) : null);
    d.telemetry = () => { };
    return d;
  },

  tell(url, door) {
    this.told.push(url); if (this.told.length > 40) this.told.shift();
    const x = door ? { door, at: performance.now(), done: false } : null;
    if (x) this.echo.push(x);
    const done = j => { if (!x) return; x.done = true; if (j && typeof j.seq === 'number') this.echoSeq.push(j.seq); if (this.echoSeq.length > 20) this.echoSeq.shift(); };
    try {
      const p = data.fetch(url);
      if (p && p.then) p.then(r => (r && r.ok && r.json ? r.json() : null)).then(done, () => done(null));
    } catch (e) { done(null); }
  },
  isEcho(door, seq) {
    const i = this.echoSeq.indexOf(seq);
    if (i >= 0) { this.echoSeq.splice(i, 1); this.echo = this.echo.filter(x => !(x.done && x.door === door)); return true; }
    const now = performance.now();
    this.echo = this.echo.filter(x => !x.done && now - x.at < ECHO_MS);
    const k = this.echo.findIndex(x => x.door === door);
    if (k >= 0) { this.echo.splice(k, 1); return true; }
    return false;
  },

  follow(st, ch) {
    for (const part of NAV_PARTS) {
      if (!ch[part]) continue;
      const n = st[part]; if (!n || typeof n.seq !== 'number') continue;
      const first = !(part in this.seen), changed = this.seen[part] !== n.seq;
      this.seen[part] = n.seq; this.navTo[part] = n.to || '';
      if (n.enabled === false || (!first && !changed)) continue;
      const door = n.to ? NAV_TO[n.to] || '' : '';
      const why = part + '#' + n.seq;
      if (!first && part === 'nav' && door && this.isEcho(door, n.seq)) { this.note('echo ' + door + ':' + why); continue; }
      if (this.block) { if (door) { this.pending = door; this.note('pending ' + door + ':' + why); } continue; }
      if (door === 'home') { if (!first) this.go('home', { from: 'nav', part, why }); }
      else if (door) { if (!first || this.cur === 'home') this.go(door, { from: 'nav', part, why }); }
      else if (!first && this.openedBy === part && this.cur !== 'home') this.go('home', { from: 'nav', part, why });
    }
  },

  fromHost(src) {
    const f = $('page').querySelector('iframe.host');
    if (!f || !src) return false;
    try { for (let w = src, i = 0; w && i < 8; w = w.parent, i++) { if (w === f.contentWindow) return true; if (w === window) return false; } } catch (e) { }
    return false;
  },

  init() {
    Race.init();
    ShowroomOverlay.init($('showroomHost'), data);
    TopAppsMenu.init();
    document.querySelectorAll('.door').forEach(b => b.addEventListener('click', () => this.go(b.dataset.door, { from: 'press', why: 'door' })));
    const rigBtn = $('shellRig');
    if (rigBtn) rigBtn.addEventListener('click', () => this.go('rig', { from: 'press', why: 'rig-pill' }));
    const micBtn = $('shellMic');
    if (micBtn) micBtn.addEventListener('click', () => this.go('rig', { from: 'press', why: 'mic-pill', tab: 'hardware' }));
    const prBtn = $('shellProtests');
    if (prBtn) prBtn.addEventListener('click', () => this.go('races', { from: 'press', why: 'protest-badge', tab: 'protests' }));
    window.addEventListener('keydown', e => { if (e.key === 'Escape' && !e.defaultPrevented && this.cur && this.cur !== 'home' && !this.block) this.close('esc'); });
    window.addEventListener('message', e => {
      if (e.origin !== location.origin || !e.data) return;
      const m = e.data, what = m.paddock || m.irdash || '';
      if (what === 'press') { Idle.press(); return; }
      this.msgs.push(what); if (this.msgs.length > 40) this.msgs.shift();
      if (!this.cur || this.cur === 'home') return;
      const f = $('page').querySelector('iframe.host');
      if (m.paddock === 'esc') {
        if (f && m.token && m.token === f.dataset.token) this.close('esc-frame');
        else this.note('ignored esc (not the page up now)');
      } else if (/^(sessions|races|vault|perf|coach)-close$/.test(m.irdash || '')) {
        if (this.fromHost(e.source)) this.close(m.irdash);
        else this.note('ignored ' + m.irdash + ' (not the page up now)');
      }
    });
    ['pointerdown', 'keydown', 'wheel'].forEach(n => window.addEventListener(n, () => Idle.press(), { capture: true, passive: true }));
    window.addEventListener('hashchange', () => { const n = (/^#\/([a-z]+)/.exec(location.hash) || [])[1]; if (n && n !== this.cur) this.go(n, { from: 'press', why: 'hash' }); });
    data.on('state', (st, ch) => {
      if (st && st.settings && st.settings.theme) document.documentElement.dataset.theme = st.settings.theme;
      Guests.state(st, ch);
      if (!ch || ch.showroom || ch.rig) ShowroomOverlay.onState(st);
      this.follow(st, ch);
      Banner.state(st, ch);
      HeaderStatus.state(st, ch);
      Race.look();
      if (this.page && this.page.onState) { try { this.page.onState(st, ch); } catch (e) { console.error(e); } }
    });
    data.on('online', () => {
      if (data.online) this.seenOnline = true;
      Banner.online(data.online);
      HeaderStatus.online(data.online);
      Race.look();
    });
    if (data.onList) data.onList('races', () => HeaderStatus.loadProtests(true));
    data.on('frame', v => Race.frame(v));
    data.on('connect', () => Race.syncSet());
    if (data.online) this.seenOnline = true;
    if (data.reloadOnVersion) data.reloadOnVersion(() => this.block || Race.inCar());
    Dates.start();
    HeaderStatus.loadProtests(false);
    setTimeout(() => Banner.draw(), BOOT_GRACE_MS + 50);
    const first = QS.get('page') || (/^#\/([a-z]+)/.exec(location.hash) || [])[1] || 'home';
    if (!this.block) this.go(first, { from: 'boot' });
    Idle.loadRace();
    Startup.init();
  },
};

/* ---------------- Header Status Cluster: Rig Ready 7/7 pill, subtle NO MIC pill & Official Protest Alert badge ---------------- */
const isParkedNoMic = it => !!it && it.id === 'voice' && /no\s*mic/i.test(String(it.detail || it.short || ''));

const HeaderStatus = {
  protestsAt: 0,
  state(st, ch) {
    if (!ch || ch.health || ch.doctor || ch.rig) this.drawRig(st);
    if (!ch || ch.settings || ch.doctor || ch.keymsg) this.drawMic(st);
    if (ch && ch.rig && st && st.rig && !st.rig.driving && Date.now() - this.protestsAt > 15000) this.loadProtests(true);
  },
  online(on) {
    const btn = $('shellRig'), dot = $('shellRigDot'), txt = $('shellRigTxt');
    if (!btn || !dot || !txt) return;
    if (!on) { btn.className = 'st-pill st-rig bad'; dot.className = 'st-dot bad'; txt.textContent = 'OFFLINE'; }
    else { this.drawRig(data.state); this.drawMic(data.state); }
  },
  drawRig(st) {
    const btn = $('shellRig'), dot = $('shellRigDot'), txt = $('shellRigTxt');
    if (!btn || !dot || !txt) return;
    if (!data.online) { btn.className = 'st-pill st-rig bad'; dot.className = 'st-dot bad'; txt.textContent = 'OFFLINE'; return; }
    const apps = (st && st.health && st.health.apps) || [];
    const by = {}; apps.forEach(a => { if (a && a.id) by[a.id] = a; });
    const seven = RIG_APPS.filter(k => by[k]);
    const okCount = seven.filter(k => by[k].state === 'ok').length;
    const doc = st && st.doctor;
    const docItems = ((doc && doc.items) || []).filter(i => i && !isParkedNoMic(i));
    const hasBad = seven.some(k => by[k].state !== 'ok') || docItems.some(i => i.state === 'bad');
    const hasWarn = !hasBad && docItems.some(i => i.state === 'warn');
    const tone = !seven.length ? '' : hasBad ? 'bad' : hasWarn ? 'warn' : 'ok';
    btn.className = 'st-pill st-rig' + (tone ? ' ' + tone : '');
    dot.className = 'st-dot' + (tone ? ' ' + tone : '');
    txt.textContent = seven.length ? 'RIG ' + okCount + '/' + seven.length : 'RIG';
  },
  drawMic(st) {
    const btn = $('shellMic'), dot = $('shellMicDot'), txt = $('shellMicTxt');
    if (!btn || !dot || !txt) return;
    const bk = Banner.key;
    const keyTxt = bk && bk.text ? String(bk.text).toUpperCase() : '';
    const activeVoice = !!bk && /^(LISTENING|STARTING|THINKING)$/.test(keyTxt);
    const errVoice = !!bk && bk.kind === 'no' && /MIC|VOICE/i.test(keyTxt);
    if (activeVoice) {
      btn.hidden = false;
      btn.className = 'st-pill st-mic warn';
      dot.className = 'st-dot warn';
      txt.textContent = keyTxt;
      return;
    }
    if (errVoice) {
      btn.hidden = false;
      btn.className = 'st-pill st-mic bad';
      dot.className = 'st-dot bad';
      txt.textContent = 'VOICE ERR';
      return;
    }
    const sets = st && st.settings;
    const docItems = (st && st.doctor && st.doctor.items) || [];
    const noMic = (sets && Array.isArray(sets.mics) && sets.mics.length === 0) || docItems.some(isParkedNoMic);
    if (!noMic) { btn.hidden = true; return; }
    btn.hidden = false;
    btn.className = 'st-pill st-mic';
    dot.className = 'st-dot';
    txt.textContent = 'NO MIC';
  },
  async loadProtests(fresh) {
    this.protestsAt = Date.now();
    try {
      const j = await data.json('/api/protests', fresh ? 0 : 30000);
      const n = j ? (typeof j.readyCount === 'number' ? j.readyCount : (typeof j.count === 'number' ? j.count : 0)) : 0;
      const el = $('shellProtests');
      if (!el) return;
      el.hidden = !(n > 0);
      if (n > 0) el.textContent = n + (n === 1 ? ' PROTEST READY' : ' PROTESTS READY');
    } catch (e) { }
  },
};

/* ---------------- P5: idle return to HOME (30 min idle or T-10 before official race) ---------------- */
const IDLE_MS = 30 * 60000, OFFICIAL_MS = 10 * 60000;
const Idle = {
  at: performance.now(), timer: 0, race: 0, pageAt: 0, asked: 0, ms: IDLE_MS,
  press() { this.at = performance.now(); this.arm(); },
  opened(from) { this.pageAt = Date.now(); if (from !== 'idle') this.at = performance.now(); this.arm(); },
  t10For(now) { return !!this.race && this.pageAt < this.race - OFFICIAL_MS && now < this.race; },
  async loadRace() {
    this.asked = Date.now();
    try {
      const o = await data.json('/official', 60000), now = Date.now();
      let best = 0;
      if (o && o.loaded) {
        const rows = [];
        if (o.nextMine) { rows.push(o.next); (o.days || []).forEach(d => (d.rows || []).forEach(r => { if (r && r.his) rows.push(r); })); }
        rows.forEach(r => { const t = r && r.t ? Date.parse(r.t) : NaN; if (isFinite(t) && t > now && (!best || t < best)) best = t; });
      }
      this.race = best;
    } catch (e) { }
    this.arm();
  },
  arm() {
    clearTimeout(this.timer); this.timer = 0;
    if (!Shell.cur || Shell.cur === 'home') return;
    if (Date.now() - this.asked > 15 * 60000) { this.loadRace(); return; }
    let wait = this.ms - (performance.now() - this.at);
    if (this.t10For(Date.now())) wait = Math.min(wait, this.race - OFFICIAL_MS - Date.now());
    this.timer = setTimeout(() => this.fire(), Math.max(20, wait + 20));
  },
  fire() {
    this.timer = 0;
    const now = Date.now(), idle = performance.now() - this.at >= this.ms - 5;
    const t10 = this.t10For(now) && now >= this.race - OFFICIAL_MS;
    if (Shell.block || Race.on || Guests.active) { Shell.note('idle:held'); return; }
    if ((idle || t10) && Shell.cur && Shell.cur !== 'home') Shell.go('home', { from: 'idle', why: t10 ? 'official' : 'idle' });
    if (!this.race || now >= this.race - OFFICIAL_MS) { if (now - this.asked > 60000) { this.loadRace(); return; } }
    this.arm();
  },
};

/* ---------------- the race screen switch and driving block ---------------- */
const Race = {
  on: false, forced: QS.has('race'), offSince: 0, v: null, frameAt: 0, timer: 0, set: '', el: null,

  init() {
    this.el = $('raceHost');
    const f = document.createElement('iframe'); f.id = 'raceFrame'; f.src = '../v2/race.html'; f.title = 'Race screen';
    this.el.appendChild(f);
    this.syncSet();
    this.look();
  },
  fresh(now) { return !!this.v && (now || performance.now()) - this.frameAt < STALE_MS; },
  inCar() { return this.fresh() && !!this.v.IsOnTrack && !this.v.IsReplayPlaying; },
  want(now) {
    if (this.forced) return true;
    return !Guests.active && !!(data.rig && data.rig.driving) && !!data.online && this.fresh(now) && !this.v.IsReplayPlaying;
  },
  frame(v) {
    this.v = v || {}; this.frameAt = performance.now();
    Flags.flags(this.v.SessionFlags >>> 0);
    this.look();
  },
  look() {
    const now = performance.now(), want = this.want(now);
    clearTimeout(this.timer); this.timer = 0;
    if (want) this.offSince = 0;
    else if (this.on && !this.offSince) this.offSince = now;
    const on = want || (this.on && now - this.offSince < OFF_WAIT_MS);
    const fresh = this.fresh(now);
    if (!fresh) Flags.clear();
    if (on !== this.on) {
      this.on = on;
      this.el.hidden = !on;
      document.body.classList.toggle('race-on', on);
      if (on) {
        TopAppsMenu.hide();
        Startup.stop();
        if (ShowroomOverlay.active) ShowroomOverlay.hide();
        try { const f = $('raceFrame'); if (f && f.contentWindow && f.contentWindow.RacePage && f.contentWindow.RacePage.onShow) f.contentWindow.RacePage.onShow(); } catch (e) { }
      }
    }
    const block = on || Guests.driving();
    if (block !== Shell.block) {
      Shell.block = block;
      if (block) { Shell.unmount(); Shell.doors(''); Shell.note('blocked:' + (on ? 'race' : 'guest')); }
      else { const p = Shell.pending; Shell.pending = null; Shell.go(p || 'home', { from: 'drive', why: p ? 'pending' : '' }); }
    }
    Glow.draw(fresh && !this.v.IsReplayPlaying);
    let next = 0;
    if (fresh) next = STALE_MS - (now - this.frameAt) + 20;
    if (on && !want) { const w = OFF_WAIT_MS - (now - this.offSince) + 20; next = next > 0 ? Math.min(next, w) : w; }
    if (next > 0 && !this.forced) this.timer = setTimeout(() => this.look(), next);
    this.syncSet();
  },
  syncSet() {
    let want, vars;
    if (Guests.active) { vars = Guests.vars || IDLE_VARS; want = 'guest:' + vars.length; }
    else if (this.on || (!!data.online && !!(data.rig && data.rig.driving))) want = 'race';
    else { vars = IDLE_VARS; want = 'idle'; }
    if (want === this.set || !data.telemetry) return;
    this.set = want;
    if (want === 'race') data.telemetry('race', 15); else data.telemetry(vars, 15);
  },
};

/* ---------------- Friends mode (#guestHost) ---------------- */
const Guests = {
  active: false, vars: null, celeUntil: 0, frame: null, hideTimer: 0,
  driving() { return this.active && !!(data.rig && data.rig.driving); },
  state(st, ch) {
    if (!ch.guest) return;
    const a = !!(st.guest && st.guest.active);
    if (a === this.active) return;
    this.active = a;
    Shell.note('guest:' + (a ? 'on' : 'off'));
    if (a) this.show(); else { this.maybeHide(); Idle.arm(); }
    Race.syncSet();
  },
  show() {
    clearTimeout(this.hideTimer);
    const host = $('guestHost');
    if (!this.frame) {
      const f = document.createElement('iframe'); f.id = 'guestFrame'; f.src = '../v2/guest.html'; f.title = 'Friends mode';
      host.appendChild(f); this.frame = f;
    }
    host.hidden = false;
    Startup.stop();
  },
  maybeHide() {
    clearTimeout(this.hideTimer);
    const left = this.celeUntil - performance.now();
    if (this.active) return;
    if (left > 0) { this.hideTimer = setTimeout(() => this.maybeHide(), left + 50); return; }
    $('guestHost').hidden = true;
    if (this.frame) { this.frame.remove(); this.frame = null; }
  },
};
window.ShellGuest = {
  ready(vars) { Guests.vars = Array.isArray(vars) ? vars.slice() : null; Race.syncSet(); },
  cele(ms) { Guests.celeUntil = Math.max(Guests.celeUntil, performance.now() + (+ms || 0)); if (!Guests.active) Guests.maybeHide(); },
};

/* ---------------- flag edge glow ---------------- */
const Glow = {
  cur: '',
  draw(live) {
    const f = live ? (Flags.flagName === 'warning' ? 'black' : Flags.flagName || '') : '';
    if (f === this.cur) return;
    this.cur = f; $('flagGlow').className = f ? 'on ' + f : '';
  },
};
Flags.setRace(() => {
  const r = data.state && data.state.race, t = (r && r.type) || sessType();
  return !t || /race/i.test(t);
});
function sessType() {
  const s = data.state && data.state.session, v = Race.v, list = s && s.SessionInfo && s.SessionInfo.Sessions;
  if (!list || !v) return '';
  for (const x of list) if (parseInt(x.SessionNum, 10) === v.SessionNum) return x.SessionType || x.SessionName || '';
  return '';
}

/* ---------------- the one banner ---------------- */
const Banner = {
  kids: null, tow: null, key: null, keySeen: -1, keyTimer: 0, shown: '', deckDown: false,
  offSince: 0, byeAt: 0, restartMs: RESTART_MS, offTimer: 0,
  kidsOn() { return !!(this.kids && this.kids.on); },
  offline() { return !data.online && (Shell.seenOnline || performance.now() - bootAt >= BOOT_GRACE_MS); },
  online(on) {
    if (on) { this.offSince = 0; this.byeAt = 0; }
    else if (!this.offSince) this.offSince = performance.now();
    this.draw();
  },
  restartFrom() {
    if (data.online) return this.byeAt;
    const drop = this.offSince || bootAt;
    return this.byeAt ? Math.min(drop, this.byeAt) : drop;
  },
  state(st, ch) {
    if (ch.kids) this.kids = st.kids || null;
    if (ch.tow) this.tow = st.tow || null;
    if (ch.keymsg) this.takeKey(st.keymsg, st.now);
    if (ch.bye) this.byeAt = st.bye && st.bye.restarting ? performance.now() : 0;
    if (ch.deckDown) this.deckDown = !!(st.deckDown && st.deckDown.down);
    if (ch.kids || ch.tow || ch.keymsg || ch.bye || ch.deckDown) this.draw();
  },
  takeKey(m, now) {
    if (!m) return;
    const s = +m.seq || 0;
    if (s === this.keySeen) return;
    this.keySeen = s;
    if (!s || !m.text) return;
    const kind = m.kind === 'wait' || m.kind === 'no' ? m.kind : 'ok';
    const show = keyShowMs(m);
    const age = m.ageMs != null ? +m.ageMs : (+now && +m.at ? Math.max(0, +now - +m.at) : 0);
    if (age >= show) return;
    this.key = { text: String(m.text).slice(0, 80), kind };
    clearTimeout(this.keyTimer);
    this.keyTimer = setTimeout(() => { this.key = null; this.draw(); HeaderStatus.drawMic(data.state); }, Math.max(600, show - age));
    HeaderStatus.drawMic(data.state);
  },
  draw() {
    let kind = '', text = '';
    const now = performance.now(), from = this.restartFrom(), restarting = !!from && now - from < this.restartMs;
    clearTimeout(this.offTimer); this.offTimer = 0;
    if (restarting && (this.offline() || data.online)) this.offTimer = setTimeout(() => this.draw(), Math.max(50, this.restartMs - (now - from) + 20));
    if (this.offline()) { kind = restarting ? 'restarting' : 'offline'; text = restarting ? RESTART_TEXT : OFFLINE_TEXT; }
    else if (data.online && restarting) { kind = 'restarting'; text = RESTART_TEXT; }
    else if (this.kidsOn()) { kind = 'kids'; text = KIDS_TEXT; }
    else if (this.deckDown) { kind = 'deck'; text = DECK_TEXT; }
    else if (this.key) { kind = this.key.kind === 'ok' ? 'key' : 'key-' + this.key.kind; text = this.key.text; }
    else if (this.tow && this.tow.on) { kind = 'tow'; text = TOW_TEXT; }
    else if (Shell.pageBanner) { kind = 'page'; text = Shell.pageBanner; }
    const el = $('banner'), sig = kind + '|' + text;
    if (sig === this.shown) return;
    this.shown = sig;
    el.textContent = text; el.className = 'banner shell-banner' + (kind ? ' ' + kind : ''); el.dataset.kind = kind; el.hidden = !text;
    el.dataset.listen = kind === 'key-wait' && text === 'LISTENING' ? '1' : '';
    this.drawHint(el, kind === 'key-wait' && (text === 'LISTENING' || text === 'STARTING'));
  },
  drawHint(el, on) {
    const seq = this.hintSeq = (this.hintSeq || 0) + 1;
    if (!on) { delete el.dataset.hint; return; }
    if (this.hint) el.dataset.hint = this.hint;
    try {
      const p = data.fetch('/api/voice');
      if (p && p.then) p.then(r => (r && r.ok && r.json ? r.json() : null)).then(j => {
        if (!j || typeof j.hint !== 'string') return;
        this.hint = j.hint;
        if (seq !== this.hintSeq) return;
        if (j.hint) el.dataset.hint = j.hint; else delete el.dataset.hint;
      }, () => { });
    } catch (e) { }
  },
};

/* ---------------- Top-Screen Apps menu (1-click utility switcher & yield) ---------------- */
const TOP_APP_ITEMS = [
  { act: 'simhub', label: 'SIMHUB ON TOP' },
  { act: 'tuner', label: 'SIMUCUBE ON TOP' },
  { act: 'tradingpaints', label: 'TRADING PAINTS' },
  { sep: true },
  { act: 'rescue', label: 'PULL HIDDEN APP UP' },
  { act: 'yield', label: 'YIELD TOP SCREEN' },
];
const TopAppsMenu = {
  open: false, wrap: null, btn: null, menu: null,
  init() {
    const status = document.querySelector('#shellTop .shell-status');
    if (!status || $('shellAppsWrap')) return;
    const wrap = document.createElement('div');
    wrap.id = 'shellAppsWrap';
    wrap.className = 'apps-wrap';

    const btn = document.createElement('button');
    btn.type = 'button';
    btn.id = 'shellApps';
    btn.className = 'st-pill st-apps';
    btn.setAttribute('aria-haspopup', 'menu');
    btn.setAttribute('aria-expanded', 'false');
    btn.title = 'Top Screen Apps';
    btn.textContent = 'APPS';

    const menu = document.createElement('div');
    menu.id = 'shellAppsMenu';
    menu.className = 'apps-menu';
    menu.setAttribute('role', 'menu');
    menu.hidden = true;

    for (const item of TOP_APP_ITEMS) {
      if (item.sep) {
        const sep = document.createElement('div');
        sep.className = 'apps-sep';
        sep.setAttribute('role', 'separator');
        menu.appendChild(sep);
        continue;
      }
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'apps-item';
      b.setAttribute('role', 'menuitem');
      b.dataset.topapp = item.act;
      b.textContent = item.label;
      b.addEventListener('click', () => this.run(item.act));
      menu.appendChild(b);
    }

    wrap.appendChild(btn);
    wrap.appendChild(menu);
    const clk = status.querySelector('.st-clock');
    if (clk) status.insertBefore(wrap, clk); else status.appendChild(wrap);
    this.wrap = wrap; this.btn = btn; this.menu = menu;

    btn.addEventListener('click', e => { e.stopPropagation(); this.toggle(); });
    document.addEventListener('pointerdown', e => {
      if (this.open && this.wrap && !this.wrap.contains(e.target)) this.hide();
    });
    window.addEventListener('keydown', e => {
      if (e.key === 'Escape' && this.open) { e.preventDefault(); this.hide(); }
    });
    window.addEventListener('blur', () => { if (this.open) this.hide(); });
  },
  toggle() { if (this.open) this.hide(); else this.show(); },
  show() {
    if (!this.menu || !this.btn) return;
    this.open = true;
    this.menu.hidden = false;
    this.btn.setAttribute('aria-expanded', 'true');
    this.btn.classList.add('open');
  },
  hide() {
    if (!this.menu || !this.btn) return;
    this.open = false;
    this.menu.hidden = true;
    this.btn.setAttribute('aria-expanded', 'false');
    this.btn.classList.remove('open');
  },
  run(act) {
    this.hide();
    Shell.tell('/api/do?c=topapp&a=' + encodeURIComponent(act));
  },
};

/* ---------------- Live digital clock & date in header (replaces wasted 720px center watch) ---------------- */
const Dates = {
  lastMin: '',
  start() {
    this.draw();
    setInterval(() => this.draw(), 1000);
  },
  draw() {
    const d = new Date();
    const hm = window.Fmt.timeOfDay(d);
    if (hm !== this.lastMin) {
      this.lastMin = hm;
      const clk = $('shellClock'), dt = $('shellDate');
      if (clk) clk.textContent = hm;
      if (dt) dt.textContent = window.Fmt.date(d, true);
    }
  },
};

/* ---------------- startup intro ---------------- */
const Startup = {
  init() {
    if (QS.get('intro') === '0') return;
    const blocked = () => Shell.block || Race.inCar() || Guests.active;
    try {
      StartupMod.init($('startup'), {
        data, blocked,
        onStart: () => { Shell.note('startup'); if (blocked()) this.stop(); },
        onEnd: r => Shell.note('startup:' + r),
      });
    } catch (e) { console.error(e); }
  },
  stop() { try { if (StartupMod.running) { StartupMod.stop(); Shell.note('startup stopped'); } } catch (e) { } },
};

window.RaceSwitch = { get on() { return Race.on; } };
window.UI = { get flagName() { return Flags.flagName; }, get flagText() { return Flags.flagText; }, live: () => Race.fresh() };
window.Shell = Shell; window.ShellIdle = Idle; window.ShellRace = Race; window.ShellBanner = Banner;
window.ShellGuests = Guests; window.ShellStartup = StartupMod; window.ShellShowroom = ShowroomOverlay; window.ShellStatus = HeaderStatus; window.ShellApps = TopAppsMenu; window.Flags = Flags;
Shell.init();
