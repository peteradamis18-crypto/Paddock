// THE SHELL (W3-1, docs/rework/PLAN.md 3, 4.1 and 5 "Web"): the top screen's one page. It owns
//   - the router: four doors (#/home, #/races, #/review, #/rig), exactly one page mounted at a time, the HOME door and Esc back to HOME
//     (no CLOSE since 1000x H2: it did what the HOME door does)
//     (Esc inside a page's frame too: lib/host.js forwards an Esc nobody used as postMessage({paddock:'esc', token})), the deck's
//     page requests (the "nav" part of irdash's state push, seq rising; to:"home" = the deck's HOME key) and /api/nav?to=<door>
//     so irdash knows which page is up;
//   - the driving guard (W2-2's RaceSwitch, moved here from v2/ui.js): while irdash says he drives AND a fresh frame comes AND it
//     is not a replay, no page is mounted and the race screen covers everything; 5 s after any of that fails, the page the deck
//     asked for meanwhile opens, else HOME. A guest drive (Friends mode) also closes the pages, but shows Friends mode's own view;
//   - Friends mode: v2/guest.html (the old guest.js) in the #guestHost layer while a guest is on;
//   - the one banner: offline, kids mode, DECK RESTARTING (S2, irdash's optional deckDown part), a key message (4 s; a refusal in red 8 s), tow wait - the shell's alone - then the page's own
//     line (ctx.banner, for page-only lines), in that order, one at a time (S1/I6: the newest key line shows over the tow line for its
//     8 s, so a refusal is never hidden). Labels, not sentences. Offline (S1/I5): the first 30 s after the stream drops say RESTARTING
//     in amber with nothing to press (every deploy and watchdog restart is one; irdash says "restarting" in its bye part before a
//     planned exit when it can, and then the word shows at once); only after 30 s PADDOCK OFFLINE · PRESS HOME;
//   - the flag (app/lib/flags.js, the light box's table) and its edge glow; the start-up (W3-2's Startup.init plays in #startup).
// Page modules: app/pages/<name>.js export default { name, title, mount(el, ctx), unmount(), onState(state, changed) }, with
// ctx = { data, Fmt, go, close, banner, kidsOn(), driving(), opts }. ctx.data is the one connection with the page's own
// subscriptions counted, so unmounting removes every one of them. Pages never poll.
//   - P5 (findings-pass-5 item 6, PLAN 12): back to HOME by itself after 30 minutes without a press (a door, a touch, a key, the deck's page
//     request), and at once at T-10 before his next official race (/official, the race HOME counts down to; only a page opened before
//     T-10 goes, so a page he opens after it stays); never while he drives or a guest is on (the drive's end goes HOME or to the deck's page).
// Timers here: none while nothing happens. One-shot only: the 5 s wait after driving, the stale-frame look (only while frames
// come), the key message's 4 s, the 3 s grace before "offline" at load, the date at midnight, a celebration's end, the idle
// return (one timer for the next of: 30 min after the last press, T-10).
// Tests: ?page=<door> opens that door first, ?race=1 shows the race screen whatever the rig says, ?intro=0 never plays the start-up.
// Shell.log says what moved the screen and why ("home:nav:nav#52", "home:press:esc", "home:press:sessions-close").
import { Flags } from './lib/flags.js';
import { Startup as StartupMod } from './pages/startup.js';

const data = window.data;
const QS = new URLSearchParams(location.search);
const DOORS = ['home', 'races', 'review', 'rig'];
// what irdash's page requests say -> the door (old names from the deck keys still work)
const NAV_TO = { home: 'home', races: 'races', review: 'review', rig: 'rig', sessions: 'review', coach: 'review', vault: 'races', perf: 'rig' };
const NAV_PARTS = ['nav', 'vaultNav', 'perfNav'];
const STALE_MS = 3000, OFF_WAIT_MS = 5000, KEYMSG_MS = 4000, KEYMSG_NO_MS = 8000, BOOT_GRACE_MS = 3000, ECHO_MS = 3000;
// how long a key message stays: irdash's showMs when it sends one (1-20 s), else 8 s for a refusal and 4 s for the rest
function keyShowMs(m) { const v = +m.showMs; return v >= 1000 && v <= 20000 ? v : m.kind === 'no' ? KEYMSG_NO_MS : KEYMSG_MS; }
// labels, not sentences (S1/I6; tests\copy-lint-offtrack-test.ps1 reads them): irdash's own kids sentence is not shown
const OFFLINE_TEXT = 'PADDOCK OFFLINE · PRESS HOME';
const RESTART_TEXT = 'RESTARTING';
const TOW_TEXT = 'RESET CAR · WAIT';
const KIDS_TEXT = 'KIDS · LOCKED · KIDS THEN HOME';
// S2: the Stream Deck app is gone or the watchdog is restarting it (irdash's optional "deckDown" part; without it nothing shows)
const DECK_TEXT = 'DECK RESTARTING';
const RESTART_MS = 30000;       // a restart (deploy, watchdog) is back well inside this; after it, he has to do something
// out of the car the stream carries only what the shell reads (the flag, the replay gate); in the car, the race screen's set
const IDLE_VARS = ['SessionFlags', 'IsReplayPlaying', 'IsOnTrack', 'SessionNum'];
const $ = id => document.getElementById(id);
const bootAt = performance.now();

/* ---------------- the router ---------------- */
// a page's own options, without the shell's bookkeeping (from, why, part): {} and none are the same
const pageKey = o => { const c = {}; for (const k in o || {}) if (k !== 'from' && k !== 'why' && k !== 'part' && o[k] !== undefined) c[k] = o[k]; return JSON.stringify(c); };
const Shell = {
  cur: '', curKey: '{}', page: null, scope: null, mods: {}, pageBanner: null, openedBy: '', seen: {}, navTo: {},
  block: false, pending: null, echo: [], echoSeq: [],
  told: [], msgs: [], log: [], seenOnline: false,

  note(s) { this.log.push(s); if (this.log.length > 60) this.log.shift(); },

  // go(name, opts): unmount the current page, then mount that one. opts.from: 'press' (a door, Esc: irdash is told),
  // 'nav' (irdash asked: nothing to tell), 'drive' or 'boot'; opts.why says what did it (the log). Refused while he drives.
  go(name, opts) {
    opts = opts || {};
    if (!DOORS.includes(name)) name = 'home';
    if (this.block) { this.note('refused ' + name + ':' + (opts.from || '') + (opts.why ? ':' + opts.why : '')); return false; }
    this.note(name + ':' + (opts.from || '') + (opts.why ? ':' + opts.why : ''));
    if (opts.from !== 'idle') Idle.at = performance.now();     // a door, Esc, the deck's request, the drive's end: the 30 minutes start again
    // the page already up with the same options stays; other options (SHOW ME's screen 2, the REVIEW door back to the card) mount it again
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
      this.tell('/api/nav?to=' + name, name);
      // the old Vault and Performance requests have their own flags in irdash: close them too when their page goes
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
  doors(name) { document.querySelectorAll('.door').forEach(b => { const on = b.dataset.door === name; b.classList.toggle('on', on); b.setAttribute('aria-current', on ? 'page' : 'false'); }); },

  async mount(name, opts) {
    const scope = this.scope = { live: true, offs: [] };
    const el = $('page');
    let mod;
    try { mod = await this.load(name); }
    catch (e) { console.error(e); if (scope.live) this.message(el, name.toUpperCase() + ' · NOT OPEN · PRESS HOME'); return; }
    if (!scope.live) return;                       // another page was asked for meanwhile
    const ctx = {
      data: this.scoped(scope), Fmt: window.Fmt, opts: opts || {},
      go: (n, o) => this.go(n, Object.assign({ from: 'press' }, o || {})),
      close: () => this.close('page'),
      // the page's own line only: offline, kids, tow and the key message are the shell's
      banner: t => { if (!scope.live) return; this.pageBanner = t ? String(t) : null; Banner.draw(); },
      kidsOn: () => Banner.kidsOn(),
      driving: () => this.block,
    };
    try {
      mod.mount(el, ctx); this.page = mod;
      if (mod.onState && data.seq >= 0 && data.state) { const all = {}; for (const k in data.state) all[k] = true; mod.onState(data.state, all); }
    } catch (e) { console.error(e); this.message(el, name.toUpperCase() + ' · NOT OPEN · PRESS HOME'); }
  },
  // one failed page never stops the shell: each page is its own module, loaded when first asked for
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

  // the page's view of the one connection: every subscription it makes is ended when it unmounts
  scoped(scope) {
    const d = Object.create(data);
    const keep = off => { if (typeof off === 'function') scope.offs.push(off); return off; };
    d.on = (n, f) => keep(data.on(n, f));
    d.onList = (n, f) => keep(data.onList ? data.onList(n, f) : null);
    d.telemetry = () => { };                       // the stream is the shell's
    return d;
  },

  // door = the door this request names. irdash answers /api/nav with the nav seq it made, and pushes that same seq on the nav
  // part: that push is the echo of this press, not a new request. A push that comes before the answer is an echo only if it
  // names a door still on its way (at most 3 s).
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

  // the deck's page requests: followed only when NEW (seq changed); the first one after load is taken as it is (a key pressed
  // before this page loaded still opens its page)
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
      // in the car (or 5 s after): keep the last request; it opens when the race screen goes
      if (this.block) { if (door) { this.pending = door; this.note('pending ' + door + ':' + why); } continue; }
      if (door === 'home') { if (!first) this.go('home', { from: 'nav', part, why }); }        // the deck's HOME: any page closes
      else if (door) { if (!first || this.cur === 'home') this.go(door, { from: 'nav', part, why }); }
      else if (!first && this.openedBy === part && this.cur !== 'home') this.go('home', { from: 'nav', part, why });   // irdash let it go
    }
  },

  // a message from a page is believed only from the page mounted now (its frame or a frame inside it): a late one from a page
  // that has gone must never close the page that replaced it
  fromHost(src) {
    const f = $('page').querySelector('iframe.host');
    if (!f || !src) return false;
    try { for (let w = src, i = 0; w && i < 8; w = w.parent, i++) { if (w === f.contentWindow) return true; if (w === window) return false; } } catch (e) { }
    return false;
  },

  init() {
    Race.init();                                   // first: a state that is already known runs the switch at once
    document.querySelectorAll('.door').forEach(b => b.addEventListener('click', () => this.go(b.dataset.door, { from: 'press', why: 'door' })));
    // Esc goes HOME; a page that used Esc itself (closing its own open card) stops it first
    window.addEventListener('keydown', e => { if (e.key === 'Escape' && !e.defaultPrevented && this.cur && this.cur !== 'home' && !this.block) this.close('esc'); });
    window.addEventListener('message', e => {
      if (e.origin !== location.origin || !e.data) return;
      const m = e.data, what = m.paddock || m.irdash || '';
      if (what === 'press') { Idle.press(); return; }              // a touch or a key inside a page's frame (lib/host.js)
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
    // any touch, click, wheel or key on the top screen is a press (capture: a page that stops one still counts)
    ['pointerdown', 'keydown', 'wheel'].forEach(n => window.addEventListener(n, () => Idle.press(), { capture: true, passive: true }));
    window.addEventListener('hashchange', () => { const n = (/^#\/([a-z]+)/.exec(location.hash) || [])[1]; if (n && n !== this.cur) this.go(n, { from: 'press', why: 'hash' }); });
    data.on('state', (st, ch) => {
      if (st && st.settings && st.settings.theme) document.documentElement.dataset.theme = st.settings.theme;
      Guests.state(st, ch);
      this.follow(st, ch);
      Banner.state(st, ch);
      Race.look();
      if (this.page && this.page.onState) { try { this.page.onState(st, ch); } catch (e) { console.error(e); } }
    });
    data.on('online', () => { if (data.online) this.seenOnline = true; Banner.online(data.online); Race.look(); });
    data.on('frame', v => Race.frame(v));
    data.on('connect', () => Race.syncSet());
    if (data.online) this.seenOnline = true;
    if (data.reloadOnVersion) data.reloadOnVersion(() => this.block || Race.inCar());   // never reload while he is in the car
    Dates.draw();
    setTimeout(() => Banner.draw(), BOOT_GRACE_MS + 50);
    const first = QS.get('page') || (/^#\/([a-z]+)/.exec(location.hash) || [])[1] || 'home';
    if (!this.block) this.go(first, { from: 'boot' });
    Idle.loadRace();
    Startup.init();
  },
};

/* ---------------- P5: back to HOME after 30 minutes without a press, and at T-10 before his official race ---------------- */
const IDLE_MS = 30 * 60000, OFFICIAL_MS = 10 * 60000;
const Idle = {
  at: performance.now(), timer: 0, race: 0, pageAt: 0, asked: 0, ms: IDLE_MS,      // ms: the tests shorten it; race: its start (epoch ms)
  press() { this.at = performance.now(); this.arm(); },
  // a page went up (pageAt: when, on the wall clock, for the T-10 rule); the idle return itself is not a press
  opened(from) { this.pageAt = Date.now(); if (from !== 'idle') this.at = performance.now(); this.arm(); },
  // the T-10 moment is still to come for the page up now (it was opened before T-10)
  t10For(now) { return !!this.race && this.pageAt < this.race - OFFICIAL_MS && now < this.race; },
  // the race HOME counts down to: /official's next race, and his series' rows when irdash marks the next one his (home.js races())
  async loadRace() {
    this.asked = Date.now();
    try {
      const o = await data.json('/official', 60000), now = Date.now();
      let best = 0;
      if (o && o.loaded) {
        const rows = [];          // W49: a "next" that is not his series (nextMine false) is no reason to come back to HOME
        if (o.nextMine) { rows.push(o.next); (o.days || []).forEach(d => (d.rows || []).forEach(r => { if (r && r.his) rows.push(r); })); }
        rows.forEach(r => { const t = r && r.t ? Date.parse(r.t) : NaN; if (isFinite(t) && t > now && (!best || t < best)) best = t; });
      }
      this.race = best;
    } catch (e) { }
    this.arm();
  },
  // one timer: the next of "30 minutes after the last press" and T-10 (only while a page other than HOME is up)
  arm() {
    clearTimeout(this.timer); this.timer = 0;
    if (!Shell.cur || Shell.cur === 'home') return;
    // a schedule older than 15 minutes is asked again (data.json's cache keeps it to one request; loadRace arms again when it answers)
    if (Date.now() - this.asked > 15 * 60000) { this.loadRace(); return; }
    let wait = this.ms - (performance.now() - this.at);
    if (this.t10For(Date.now())) wait = Math.min(wait, this.race - OFFICIAL_MS - Date.now());
    this.timer = setTimeout(() => this.fire(), Math.max(20, wait + 20));
  },
  fire() {
    this.timer = 0;
    const now = Date.now(), idle = performance.now() - this.at >= this.ms - 5;
    const t10 = this.t10For(now) && now >= this.race - OFFICIAL_MS;
    // never while he drives or a guest is on: the drive's end goes HOME (or to the deck's page) by itself
    if (Shell.block || Race.on || Guests.active) { Shell.note('idle:held'); return; }
    if ((idle || t10) && Shell.cur && Shell.cur !== 'home') Shell.go('home', { from: 'idle', why: t10 ? 'official' : 'idle' });
    // the schedule moves on (a race that has started): ask again, at most once a minute
    if (!this.race || now >= this.race - OFFICIAL_MS) { if (now - this.asked > 60000) { this.loadRace(); return; } }
    this.arm();
  },
};

/* ---------------- the race screen (W2-2's switch, moved from v2/ui.js RaceSwitch) and the block on pages ---------------- */
const Race = {
  on: false, forced: QS.has('race'), offSince: 0, v: null, frameAt: 0, timer: 0, set: '', el: null,

  init() {
    this.el = $('raceHost');
    // made after data.js has run, so the race page inside borrows this page's one connection
    const f = document.createElement('iframe'); f.id = 'raceFrame'; f.src = '../v2/race.html'; f.title = 'Race screen';
    this.el.appendChild(f);
    this.syncSet();
    this.look();
  },
  fresh(now) { return !!this.v && (now || performance.now()) - this.frameAt < STALE_MS; },
  // a fresh frame with the car on track (the version reload and the start-up wait for this too)
  inCar() { return this.fresh() && !!this.v.IsOnTrack && !this.v.IsReplayPlaying; },
  want(now) {
    if (this.forced) return true;
    // Friends mode keeps its own drive view (#guestHost); the race screen stays off for a guest
    return !Guests.active && !!(data.rig && data.rig.driving) && !!data.online && this.fresh(now) && !this.v.IsReplayPlaying;
  },

  frame(v) {
    this.v = v || {}; this.frameAt = performance.now();
    Flags.flags(this.v.SessionFlags >>> 0);
    this.look();
  },

  // look again at everything the switch depends on; arms one timer for the next moment the answer can change by itself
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
      if (on) Startup.stop();
    }
    // pages are closed while the race screen is up or a guest drives; then the deck's last request opens, or HOME
    const block = on || Guests.driving();
    if (block !== Shell.block) {
      Shell.block = block;
      if (block) { Shell.unmount(); Shell.doors(''); Shell.note('blocked:' + (on ? 'race' : 'guest')); }
      else { const p = Shell.pending; Shell.pending = null; Shell.go(p || 'home', { from: 'drive', why: p ? 'pending' : '' }); }   // the after-drive card is HOME's (W3-3)
    }
    Glow.draw(fresh && !this.v.IsReplayPlaying);
    let next = 0;
    if (fresh) next = STALE_MS - (now - this.frameAt) + 20;
    if (on && !want) { const w = OFF_WAIT_MS - (now - this.offSince) + 20; next = next > 0 ? Math.min(next, w) : w; }
    if (next > 0 && !this.forced) this.timer = setTimeout(() => this.look(), next);
    this.syncSet();
  },
  // the stream's set: the race set while it shows or as soon as irdash says driving (also at the first frame, data.js 'connect');
  // Friends mode's own variables while a guest is on (its lap timer, pedals and clean-lap call need them)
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

/* ---------------- Friends mode (v2/guest.html in the #guestHost layer while a guest is on) ---------------- */
const Guests = {
  active: false, vars: null, celeUntil: 0, frame: null, hideTimer: 0,
  driving() { return this.active && !!(data.rig && data.rig.driving); },
  state(st, ch) {
    if (!ch.guest) return;
    const a = !!(st.guest && st.guest.active);
    if (a === this.active) return;
    this.active = a;
    Shell.note('guest:' + (a ? 'on' : 'off'));
    if (a) this.show(); else { this.maybeHide(); Idle.arm(); }       // the guest gone: the 30 minutes count again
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
  // gone when the guest is gone and no celebration (the podium at EXIT FRIENDS) is still on
  maybeHide() {
    clearTimeout(this.hideTimer);
    const left = this.celeUntil - performance.now();
    if (this.active) return;
    if (left > 0) { this.hideTimer = setTimeout(() => this.maybeHide(), left + 50); return; }
    $('guestHost').hidden = true;
    if (this.frame) { this.frame.remove(); this.frame = null; }
  },
};
// guest.html calls these
window.ShellGuest = {
  ready(vars) { Guests.vars = Array.isArray(vars) ? vars.slice() : null; Race.syncSet(); },
  cele(ms) { Guests.celeUntil = Math.max(Guests.celeUntil, performance.now() + (+ms || 0)); if (!Guests.active) Guests.maybeHide(); },
};

/* ---------------- the flag glow (was v2/flaglow.js; same flag as the panel and the light box) ---------------- */
const Glow = {
  cur: '',
  draw(live) {
    const f = live ? (Flags.flagName === 'warning' ? 'black' : Flags.flagName || '') : '';
    if (f === this.cur) return;
    this.cur = f; $('flagGlow').className = f ? 'on ' + f : '';
  },
};
// the session type for "Grid" / "Running" before the green: the race part's, else the session list's entry for this SessionNum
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

/* ---------------- the one banner: offline, kids, tow and the key message are the shell's; then the page's own line ---------------- */
const Banner = {
  kids: null, tow: null, key: null, keySeen: -1, keyTimer: 0, shown: '', deckDown: false,
  offSince: 0, byeAt: 0, restartMs: RESTART_MS, offTimer: 0,      // restartMs: the tests shorten it
  kidsOn() { return !!(this.kids && this.kids.on); },
  offline() { return !data.online && (Shell.seenOnline || performance.now() - bootAt >= BOOT_GRACE_MS); },
  // the stream dropped (or came back): the 30 s of RESTARTING count from the drop; a page that never connected counts from its load
  online(on) {
    if (on) { this.offSince = 0; this.byeAt = 0; }
    else if (!this.offSince) this.offSince = performance.now();
    this.draw();
  },
  // when the RESTARTING window began: irdash's goodbye if it said one, else the drop (else this page's load); 0 = no window
  restartFrom() {
    if (data.online) return this.byeAt;
    const drop = this.offSince || bootAt;
    return this.byeAt ? Math.min(drop, this.byeAt) : drop;
  },
  state(st, ch) {
    if (ch.kids) this.kids = st.kids || null;
    if (ch.tow) this.tow = st.tow || null;
    if (ch.keymsg) this.takeKey(st.keymsg, st.now);
    // an irdash without the bye part never sends it: then the drop alone starts the window
    if (ch.bye) this.byeAt = st.bye && st.bye.restarting ? performance.now() : 0;
    if (ch.deckDown) this.deckDown = !!(st.deckDown && st.deckDown.down);
    if (ch.kids || ch.tow || ch.keymsg || ch.bye || ch.deckDown) this.draw();
  },
  // a NEW key message shows for 4 s, a refusal (kind no, red) for 8 s (D1: irdash says showMs; RESTART's "not in front" went unseen);
  // one older than that (irdash says its age; this page's clock is not trusted) never shows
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
    this.keyTimer = setTimeout(() => { this.key = null; this.draw(); }, Math.max(600, show - age));
  },
  draw() {
    let kind = '', text = '';
    const now = performance.now(), from = this.restartFrom(), restarting = !!from && now - from < this.restartMs;
    clearTimeout(this.offTimer); this.offTimer = 0;
    // one timer, only while RESTARTING shows: the moment its 30 s are over
    if (restarting && (this.offline() || data.online)) this.offTimer = setTimeout(() => this.draw(), Math.max(50, this.restartMs - (now - from) + 20));
    if (this.offline()) { kind = restarting ? 'restarting' : 'offline'; text = restarting ? RESTART_TEXT : OFFLINE_TEXT; }
    else if (data.online && restarting) { kind = 'restarting'; text = RESTART_TEXT; }      // irdash said goodbye; the stream is still up
    else if (this.kidsOn()) { kind = 'kids'; text = KIDS_TEXT; }
    else if (this.deckDown) { kind = 'deck'; text = DECK_TEXT; }      // S2: no key can be pressed meanwhile, so it goes over the key line
    else if (this.key) { kind = this.key.kind === 'ok' ? 'key' : 'key-' + this.key.kind; text = this.key.text; }     // over the tow line (I6)
    else if (this.tow && this.tow.on) { kind = 'tow'; text = TOW_TEXT; }
    else if (Shell.pageBanner) { kind = 'page'; text = Shell.pageBanner; }
    const el = $('banner'), sig = kind + '|' + text;
    if (sig === this.shown) return;
    this.shown = sig;
    el.textContent = text; el.className = 'banner shell-banner' + (kind ? ' ' + kind : ''); el.dataset.kind = kind; el.hidden = !text;
    el.dataset.listen = kind === 'key-wait' && text === 'LISTENING' ? '1' : '';      // W18-B: the 10 s bar under the word (CSS only)
    this.drawHint(el, kind === 'key-wait' && (text === 'LISTENING' || text === 'STARTING'));
  },
  // W25-C: the dim hint under the word (irdash's /api/voice `hint`, from his own drives) while the mic starts or listens, nowhere else;
  // a data attribute drawn by CSS, so the banner's text stays the one word, and never spoken
  drawHint(el, on) {
    const seq = this.hintSeq = (this.hintSeq || 0) + 1;      // an answer that comes after the banner moved on is dropped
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

/* ---------------- the date in the header: local, "Fri 14 Nov"; looked at again just after midnight ---------------- */
const Dates = {
  draw() {
    const d = new Date();
    $('shellDate').textContent = window.Fmt.date(d, true);
    const next = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1, 0, 0, 5);
    setTimeout(() => this.draw(), Math.max(1000, next - d));
  },
};

/* ---------------- the start-up (W3-2's app/pages/startup.js: its own triggers; never while he or a guest drives) ---------------- */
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

// the race page in its frame reads these (shown or not, the flag and its words), as it read v2/ui.js before
window.RaceSwitch = { get on() { return Race.on; } };
window.UI = { get flagName() { return Flags.flagName; }, get flagText() { return Flags.flagText; }, live: () => Race.fresh() };
window.Shell = Shell; window.ShellIdle = Idle; window.ShellRace = Race; window.ShellBanner = Banner; window.ShellGuests = Guests; window.ShellStartup = StartupMod; window.Flags = Flags;
Shell.init();
