'use strict';
// Paddock on the iPhone. Five tabs, one fixed shell (index.html): status strip, ONE scroll area (#scroll), the page's main button (#dock), tab bar.
// Every rig action is the same irdash call the Stream Deck makes (/api/do, phone.cs for the MAIN/MORE keys: c=key&a=<key name> runs keys\<name>.exe),
// so the phone can never do what the deck cannot, and while he is in the car it offers only what the deck offers then.
// State is a 2 s poll of /phone/state while the page is visible. Pages are drawn in parts (part / setDock): a poll replaces a part only when its
// text changed and never while a finger is down, so the button under his thumb, the search box and the scroll position stay put.
// Pairing: /phone/pair (the code scanned from the top screen) sets an HttpOnly cookie that carries the token; no script ever sees it,
// and it is never in the address (W0-2). The Home Screen app has its own cookies, so it pairs once by code. Commands send X-Paddock: 1.
// Tests (tests\phone-test.ps1): PhoneApp.dry = true records commands instead of sending; PhoneApp.mock = function (url) answers every request
// from the test (undefined = go to the PC, null = 404); ?asphone=1 makes irdash treat this PC as a phone.
const PhoneApp = {
  tok: null, asPhone: false, dry: false, mock: null, sent: [], page: 'home', st: null, lost: false, snd: null, md: null, ov: null, rp: null,
  sessions: null, detail: null, clips: null, clip: null, busyUntil: 0, again: {}, timer: null, paired: false, pairErr: '', devId: '', autoId: '',
  lapSeg: 'sessions', driveSeg: 'keys', q: '', touchAt: 0, later: false, skelName: '', phones: null, phonesOpen: false, listY: 0, polling: false,
  db: null, wasConnected: false, dbWaitUntil: 0,

  // ---------- the deck's MAIN / MORE keys: group, key name (keys\keys.map), label (the deck's own word, docs\GLOSSARY.md), small line, tone, x2 ----------
  // F2: only keys the deck has (plus LOCK, which the deck asks for on its CONFIRM screen and the phone with a second press). The black-box,
  // wipe, seat, sorry / good race, mute-PC and showcase keys went with the phone-only exes in deck\layout.json; tyres are pit service only.
  KEYS: [
    ['car', 'rig-on', 'HOME', '', 'go'],
    ['car', 'smart', 'DRIVE', '', 'go'],
    ['ses', 'get-out', 'GET OUT', ''],
    ['ses', 'tow', 'RESET CAR', ''],
    ['ses', 'spot-save', 'SAVE SPOT', ''],      // the deck's SAVE SPOT and BACK TO SPOT keys (keys.map names)
    ['ses', 'spot-back', 'BACK TO SPOT', ''],
    ['ses', 'restart-race', 'RESTART', '', 'stop', 1],
    ['ses', 'skip-session', 'SKIP', '', 'stop', 1],
    ['ses', 'quit-main', 'QUIT TO MENU', '', 'stop', 1],
    ['pit', 'fuel-finish', 'FUEL TO FINISH', ''],
    ['pit', 'pit-tires', 'TIRES', ''],
    ['pit', 'pit-fr', 'FAST REPAIR', ''],
    ['pit', 'pit-clear', 'CLEAR PIT', ''],
    ['talk', 'say-thanks', 'THANKS', ''],
    ['pc', 'lock', 'LOCK', '', 'stop', 1]
  ],
  // the deck's live VOL −, VOL + and SPOTTER keys (D3): the SOUND screen's own commands, not key exes
  VOL: [['sndvol', 'sim:-5', 'VOL −'], ['sndvol', 'sim:+5', 'VOL +'], ['sndmute', 'spotter', 'SPOTTER']],
  GROUPS: { car: 'Start', ses: 'Session', pit: 'Pit', talk: 'Chat', vol: 'Sound', pc: 'PC' },
  GROUP_ORDER: ['car', 'ses', 'pit', 'talk', 'vol', 'pc'],
  // the REPLAY deck screen (replay.cs), six keys a row of two lines; dim while he drives, as the deck does
  REPLAY: [
    ['Play', [['rpplay', 'Play / pause'], ['rpback10', 'Back 10 S'], ['rprew', 'Rewind'], ['rpfast', 'Fast'], ['rpslow', 'Slow mo'], ['rplive', 'Live']]],
    ['Jump', [['rplapprev', '◀ Lap'], ['rplapnext', 'Lap ▶'], ['rpincprev', 'Incident ‹'], ['rpincnext', 'Incident ›'], ['rpmyinc', 'My last incident'], ['rpphoto', 'Photo']]],
    ['Camera', [['rpmycar', 'My car'], ['rpahead', 'Car ahead'], ['rpbehind', 'Car behind'], ['rpleader', 'Leader'], ['rpcamnext', 'Next camera'], ['rphideui', 'Hide UI']]]
  ],
  PRESETS: ['race', 'practice', 'quali', 'minimal', 'friends'],
  SND_PRESETS: [['race', 'Race'], ['cruise', 'Cruise'], ['night', 'Night']],
  ICON_NEXT: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9.5 5.5L16 12l-6.5 6.5"/></svg>',
  ICON_BACK: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M14.5 5.5L8 12l6.5 6.5"/></svg>',

  // ---------- start ----------
  async init() {
    const q = new URLSearchParams(location.search), $ = id => document.getElementById(id);
    this.asPhone = q.get('asphone') === '1';
    this.forget();      // a token from an older version (localStorage, the address) goes; the cookie stays and irdash makes it HttpOnly
    $('tabs').addEventListener('click', e => { const b = e.target.closest('[data-nav]'); if (b) this.tab(b.dataset.nav); });
    $('main').addEventListener('click', e => this.tap(e));
    $('dock').addEventListener('click', e => this.tap(e));
    $('main').addEventListener('input', e => { if (e.target.id === 'findText') { this.q = e.target.value; this.autoId = ''; this.renderFound(); } });
    // a touch handler on the page is what makes iOS show :active at all; the same handlers tell the app a finger is down (no repaint then)
    document.addEventListener('touchstart', () => { this.touchAt = Date.now(); }, { passive: true });
    const up = () => { this.touchAt = 0; if (this.later) { this.later = false; this.render(); } };
    document.addEventListener('touchend', up, { passive: true }); document.addEventListener('touchcancel', up, { passive: true });
    // W34-A: the tab bar steps aside while the search field has focus (landscape with the keyboard open had no room left)
    document.addEventListener('focusin', e => { if (e.target && e.target.id === 'findText') document.body.classList.add('typing'); });
    document.addEventListener('focusout', e => { if (e.target && e.target.id === 'findText') document.body.classList.remove('typing'); });
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') this.poll(); });
    window.addEventListener('popstate', () => this.closeDetail());
    this.fitKeyboard();
    if (q.get('pair')) { await this.pair(q.get('pair')); }
    this.show(this.page);
    this.poll(); setInterval(() => this.poll(), 2000);
  },
  touching() { return this.touchAt > 0 && Date.now() - this.touchAt < 3000; },

  // the on-screen keyboard shrinks the visible area but not the page: the shell follows the visible area so the strip and the field stay in view
  fitKeyboard() {
    const vv = window.visualViewport, app = document.getElementById('app'); if (!vv || !app) return;
    const fit = () => {
      const kb = vv.scale < 1.02 && window.innerHeight - vv.height > 120;
      if (kb) { app.style.height = vv.height + 'px'; app.style.bottom = 'auto'; app.style.transform = 'translateY(' + vv.offsetTop + 'px)'; }
      else { app.style.height = ''; app.style.bottom = ''; app.style.transform = ''; }
    };
    vv.addEventListener('resize', fit); vv.addEventListener('scroll', fit);
  },

  // the token lives only in the HttpOnly cookie irdash sets: nothing in localStorage, nothing in the address (it leaked into history)
  forget() {
    try { localStorage.removeItem('pt'); } catch (e) { }
    const q = new URLSearchParams(location.search);
    if (q.has('t') || q.has('pair')) { try { history.replaceState(null, '', '/phone/' + (this.asPhone ? '?asphone=1' : '')); } catch (e) { } }
  },

  // ms: give up after this long (default 10 s). Why: after the phone sleeps or leaves the Wi-Fi, iOS can hold a request for a minute or more,
  // and poll() skips every beat while one is pending, so the screen would sit on stale data with no "PC not found". 0 = no limit (video downloads).
  async api(url, ms) {
    const u = url + (this.asPhone ? (url.indexOf('?') >= 0 ? '&' : '?') + 'asphone=1' : '');
    if (this.mock) {
      const v = this.mock(url);
      if (v !== undefined) return { ok: v !== null, status: v === null ? 404 : 200, json: async () => v, blob: async () => new Blob(['x']) };
    }
    const h = { 'X-Paddock': '1' };      // a same-origin custom header: a page elsewhere cannot send it (irdash's header rule)
    const ac = (ms === 0 || typeof AbortController === 'undefined') ? null : new AbortController();
    const tm = ac ? setTimeout(() => ac.abort(), ms || 10000) : 0;
    let r;
    try { r = await fetch(u, ac ? { cache: 'no-store', headers: h, signal: ac.signal } : { cache: 'no-store', headers: h }); }
    finally { if (tm) clearTimeout(tm); }
    // W35-B: the 401 body first: its code says whether the PC forgot this phone, which a cold open cannot know any other way
    if (r.status === 401) { let j = null; try { j = await r.json(); } catch (e) { } this.needPair(j && j.code); throw new Error('pair'); }
    return r;
  },
  async json(url) { return (await this.api(url)).json(); },

  // a phone the PC forgot (the server's code revoked, W34-C) or one paired a moment ago that now gets a 401 says so; a phone that never paired gets a bare pairing screen
  needPair(code) { if (this.paired !== 'need') { if (this.paired === true || code === 'revoked') this.pairErr = 'FORGOTTEN BY THE PC'; this.paired = 'need'; this.skelName = ''; this.render(); } },
  // the refusal as a label: the server's code when it sends one (W34-C), else its sentence (phone.cs says one sentence for wrong and expired today)
  pairWhy(j) {
    const c = String((j && j.code) || '').toLowerCase(), w = String((j && j.why) || '').toLowerCase();
    if (c === 'locked' || /locked|too many|try again in/.test(w)) return 'LOCKED · TRY IN 60 S';
    if (c === 'revoked' || /forgot|revoked/.test(w)) return 'FORGOTTEN BY THE PC';
    if (c === 'expired') return 'CODE EXPIRED · SCAN AGAIN';
    if (c === 'wrong') return 'WRONG CODE';
    return /expired/.test(w) && !/not right/.test(w) ? 'CODE EXPIRED · SCAN AGAIN' : 'WRONG CODE';
  },

  async pair(code) {
    this.pairErr = '';
    try {
      const u = '/phone/pair?code=' + encodeURIComponent(code) + (this.asPhone ? '&asphone=1' : '');
      const ac = typeof AbortController === 'undefined' ? null : new AbortController(), tm = ac ? setTimeout(() => ac.abort(), 10000) : 0;
      let r; try { r = await fetch(u, ac ? { cache: 'no-store', signal: ac.signal } : { cache: 'no-store' }); } finally { if (tm) clearTimeout(tm); }
      const j = await r.json();
      if (!r.ok || !j.ok) { this.pairErr = this.pairWhy(j); this.paired = 'need'; this.skelName = ''; this.render(); return false; }
      this.forget(); this.devId = j.id; this.paired = true; this.skelName = ''; this.toast('PAIRED');
      this.render(); this.poll(); return true;
    } catch (e) { this.pairErr = 'PC NOT FOUND · HOME WI-FI'; this.paired = 'need'; this.skelName = ''; this.render(); return false; }
  },

  // ---------- the 2 s heartbeat ----------
  async poll() {
    if (document.visibilityState !== 'visible' || this.polling) return;
    this.polling = true;
    try {
      try { this.st = await this.json('/phone/state'); this.lost = false; if (this.st && this.st.theme) document.documentElement.dataset.theme = this.st.theme; if (this.paired !== true) { this.paired = true; this.skelName = ''; this.render(); } }
      catch (e) { if (e.message !== 'pair') { this.st = null; this.lost = true; this.paintStrip(); if (this.page === 'home') this.renderHome(); } return; }
      this.paintStrip();
      // D-05: a session just ended (the PC was connected and now is not): show the debrief mirror within 60 s
      const conn = !!(this.st && this.st.connected);
      // W34-A: a cold open (the first poll finds no session) stays on HOME; only connected true -> false opens the debrief
      if (conn && this.db) { clearTimeout(this.dbTimer); this.db = null; if (this.page === 'laps') this.renderLaps(); }
      if (this.wasConnected && !conn && !this.st.driving) this.startDebrief();
      this.wasConnected = conn;
      const pg = this.page;
      if (pg === 'home') this.renderHome();
      else if (pg === 'drive') await this.drivePoll();
      else if (pg === 'sound') { try { const j = await this.json('/sound'); if (this.page === 'sound' && JSON.stringify(j) !== JSON.stringify(this.snd)) { this.snd = j; this.render(); } } catch (e) { } }
      else if (pg === 'setup') { try { const j = await this.json('/mydrive'); if (this.page === 'setup' && JSON.stringify(j) !== JSON.stringify(this.md)) { this.md = j; this.render(); } } catch (e) { } }
    } finally { this.polling = false; }
  },
  apps() { const a = {}; if (this.st && this.st.health) (this.st.health.apps || []).forEach(x => a[x.id] = x.state); return a; },

  // rig, sim, car: always on screen
  paintStrip() {
    const s = this.st, a = this.apps(), el = document.getElementById('strip');
    const c = (cls, t) => '<div class="c ' + cls + '"><i></i>' + t + '</div>';
    let h;
    if (!s) h = this.lost ? c('bad', 'PC NOT FOUND') : c('', 'CONNECTING');
    else h = c(a.ui === 'ok' ? 'ok' : 'warn', a.ui === 'ok' ? 'RIG READY' : 'RIG OFF') +
      c(a.sim === 'live' ? 'ok' : a.sim === 'stuck' ? 'bad' : '', a.sim === 'live' ? 'SIM ON' : a.sim === 'stuck' ? 'SIM STUCK' : 'SIM OFF') +
      c(s.onTrack ? 'gold' : s.connected ? 'ok' : '', s.onTrack ? 'IN CAR' : s.replay ? 'REPLAY' : s.connected ? 'SESSION' : 'NO SESSION');
    if (el._h !== h) { el._h = h; el.innerHTML = h; }
  },

  // ---------- commands ----------
  async send(c, a, el) {
    const url = '/api/do?c=' + encodeURIComponent(c) + (a != null && a !== '' ? '&a=' + encodeURIComponent(a) : '');
    this.sent.push(url);
    this.flash(el, true);
    if (this.dry) return true;
    try {
      const r = await this.api(url);
      if (!r.ok) { this.flash(el, false); this.toast(this.st && this.st.onTrack ? 'NOT WHILE DRIVING' : 'NOT NOW', true); }
      this.after(c);
      return r.ok;
    } catch (e) { if (e.message !== 'pair') { this.flash(el, false); this.toast('PC NOT FOUND', true); } return false; }
  },
  // right after a press: the press shows at once (before the PC answers); a refusal flashes red
  flash(el, ok) { if (!el) return; el.classList.add(ok ? 'fl-ok' : 'fl-no'); setTimeout(() => el.classList.remove('fl-ok', 'fl-no'), 500); },
  after(c) {
    if (/^(ovpreset|ovtoggle|deltaon|deltaref)$/.test(c)) setTimeout(() => this.loadDeck(), 500);
    else if (/^(snd|md)/.test(c)) { this.polling = false; setTimeout(() => this.poll(), 450); }
  },
  toast(msg, bad) {
    const t = document.getElementById('toast'); t.textContent = msg; t.className = bad ? 'bad' : ''; t.hidden = false;
    clearTimeout(this.timer); this.timer = setTimeout(() => t.hidden = true, bad ? 2500 : 3000);
  },
  // the deck's x2: the first press arms it (irdeck beeps twice), the second within 3 s does it. Same two presses here.
  arm(b) {
    const lab = b.querySelector('.arm') || b.querySelector('b'); if (!lab) return;
    b.classList.add('again'); b._old = lab.textContent; lab.textContent = 'AGAIN';
    clearTimeout(b._t); b._t = setTimeout(() => this.disarm(b), 3000);
  },
  disarm(b) { clearTimeout(b._t); if (!b.classList.contains('again')) return; b.classList.remove('again'); const lab = b.querySelector('.arm') || b.querySelector('b'); if (lab && b._old != null) lab.textContent = b._old; },

  tab(p) {
    if (p !== this.page) { this.show(p); return; }
    if (this.detail || this.clip) { this.from = ''; this.back(); } else document.getElementById('scroll').scrollTop = 0;
  },

  tap(e) {
    const b = e.target.closest('button, a');
    if (!b || b.disabled) return;
    const d = b.dataset;
    if (d.seg) { this.setSeg(d.of, d.seg); return; }
    if (d.pick) { this.openDetail(d.pick); return; }
    if (d.clipId) { this.openClip(d.clipId); return; }
    if (d.back) { this.back(); return; }
    if (d.pairGo) { const inp = document.getElementById('pairCode'); this.pair((inp && inp.value || '').trim()); return; }
    if (d.share) { this.share(d.share, d.name); return; }
    if (d.recsave) { this.recSave(d.recsave, b); return; }
    if (d.db) { this.dbAct(d.db, d.dbid, b); return; }
    if (d.shareMake) { this.makeShare(d.shareMake); return; }
    if (d.shareSend) { this.shareSend(d.shareSend, d.name); return; }
    if (d.phones) { this.togglePhones(); return; }
    if (d.c === 'mdpick' && d.a) { this.pickDrive(d.a, b); return; }
    if (d.forget) {
      const k = 'forget|' + d.forget, t = Date.now(), prev = this.again[k] || 0;
      if (prev && t - prev < 750) return;
      if (!prev || t - prev > 3000) { this.again[k] = t; this.arm(b); return; }
      this.again[k] = 0; this.disarm(b);
      this.json('/phone/revoke?id=' + encodeURIComponent(d.forget)).then(() => { this.toast('FORGOTTEN'); this.loadPhones(); });
      return;
    }
    if (d.find) { const inp = document.getElementById('findText'); const v = (inp && inp.value || '').trim(); if (v) this.send(d.find, v, b); return; }
    if (d.c == null) return;
    const c = d.c, a = d.a || '';
    if (d.x2) {
      const k = c + '|' + a, t = Date.now(), prev = this.again[k] || 0;
      if (prev && t - prev < 750) return;                       // a bounce of the same press
      if (prev && t - prev <= 3000) { this.again[k] = 0; this.disarm(b); this.send(c, a, b); return; }
      this.again[k] = t; this.send(c, a, b); this.arm(b);
      return;
    }
    if (d.busy) { this.busyUntil = Date.now() + 20000; }
    this.send(c, a, b);
    if (d.busy) this.renderHome();
  },

  // ---------- pages ----------
  show(p) {
    if (p === 'clips') { p = 'laps'; this.lapSeg = 'videos'; }       // the old name of the Videos part of Laps
    if (this.page === 'setup' && p !== 'setup') this.send('mdclose', '');
    clearTimeout(this.dbTimer); this.dbTimer = 0; this.dbBusy = false;      // W36-A: a left page never fetches the debrief again
    if (this.page === 'laps' && p !== 'laps' && this.db && !this.db.data) this.db = null;   // W39-B: and one with nothing in it is dropped, so no skeleton waits for a fetch that will not come
    this.page = p; this.detail = null; this.clip = null; this.from = ''; this.skelName = '';
    document.body.classList.remove('typing');
    clearTimeout(this.shareTimer);
    document.querySelectorAll('#tabs button').forEach(b => { const on = b.dataset.nav === p; b.classList.toggle('on', on); if (on) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current'); });
    document.getElementById('scroll').scrollTop = 0;
    this.render();
    if (p === 'setup') { this.send('mdopen', ''); }   // the top screen shows the My Drive card, as it does for the deck
    if (p === 'sound' || p === 'setup' || p === 'drive') this.poll();
    if (p === 'home') { this.loadSessions(); }
    if (p === 'laps') { this.loadSessions(); if (this.lapSeg === 'videos') this.loadClips(); }
    if (p === 'drive') this.loadDeck();
  },
  setSeg(of, v) {
    if (of === 'drive') { this.driveSeg = v; this.skelName = ''; this.renderDrive(); this.loadDeck(); }
    else if (of === 'laps') { this.lapSeg = v; this.detail = null; this.clip = null; this.skelName = ''; this.render(); if (v === 'videos') this.loadClips(); }
    document.getElementById('scroll').scrollTop = 0;
  },

  render() {
    document.body.classList.toggle('pairing', this.paired === 'need');
    this.drawnOnTrack = undefined;
    if (this.paired === 'need') { this.skel('pair' + this.pairErr, this.pairHtml()); this.setDock(''); return; }
    switch (this.page) {
      case 'home': this.renderHome(); break;
      case 'drive': this.renderDrive(); break;
      case 'sound': this.renderSound(); break;
      case 'setup': this.renderSetup(); break;
      case 'laps': this.renderLaps(); break;
    }
  },

  // ---- drawing helpers ----
  // skel: the page's frame is made once per page (and again when the page changes); part: a piece of it is replaced only when its text changed
  skel(name, html) { if (this.skelName !== name) { this.skelName = name; document.getElementById('main').innerHTML = html; } },
  part(id, html) {
    const el = document.getElementById(id); if (!el || el._h === html) return;
    if (this.touching()) { this.later = true; return; }
    const sc = document.getElementById('scroll'), y = sc.scrollTop;
    el._h = html; el.innerHTML = html; if (sc.scrollTop !== y) sc.scrollTop = y;
  },
  setDock(html) {
    const d = document.getElementById('dock'); if (d._h === html) return;
    if (this.touching()) { this.later = true; return; }
    d._h = html; d.innerHTML = html; d.hidden = !html;
  },
  skeleton(heights) { return heights.map(h => '<div class="sk" style="height:' + h + 'px"></div>').join(''); },
  seg(of, items, cur) { return '<div class="seg" role="group">' + items.map(i => '<button type="button" data-seg="' + i[0] + '" data-of="' + of + '" data-local="1" class="' + (i[0] === cur ? 'on' : '') + '" aria-pressed="' + (i[0] === cur) + '">' + i[1] + '</button>').join('') + '</div>'; },
  // Back sits in the dock, under the thumb (swiping back and pressing the tab again do the same)
  backDock(label) { return '<button type="button" class="big two" data-back="1" data-local="1">' + this.ICON_BACK + '<b>' + label + '</b></button>'; },
  big(c, a, label, o) {
    o = o || {};
    return '<button type="button" class="big' + (o.cls ? ' ' + o.cls : '') + '" data-c="' + c + '"' + (a ? ' data-a="' + a + '"' : '') + (o.busy ? ' data-busy="1"' : '') + (o.off ? ' disabled' : '') + '><b>' + label + '</b>' + (o.next === false ? '' : this.ICON_NEXT) + '</button>';
  },

  pairHtml() {
    return '<div class="pair"><img class="q" src="icon.png" alt=""><h1>Pair phone</h1><p class="hint">SCAN THE CODE ON THE TOP SCREEN</p>' +
      '<input id="pairCode" inputmode="numeric" pattern="[0-9]*" maxlength="6" placeholder="000000" autocomplete="one-time-code" aria-label="Pairing code">' +
      '<button type="button" class="go" data-pair-go="1" data-local="1">PAIR</button>' + (this.pairErr ? '<div class="err">' + this.esc(this.pairErr) + '</div>' : '') + '</div>';
  },

  // ---------- HOME: what the rig is doing, and the one button that fits the moment (the same choice the top screen makes) ----------
  renderHome() {
    if (this.page !== 'home' || this.paired === 'need') return;
    const s = this.st, apps = this.apps();
    this.skel('home', '<div id="hBody"></div>');
    if (!s) {
      this.part('hBody', this.lost ? '<div class="card"><span class="lbl">PC</span><b class="big2">NOT FOUND</b><div class="sub">HOME WI-FI</div></div>' : this.skeleton([150, 120]));
      this.setDock(''); return;
    }
    const inCar = !!s.onTrack, sess = !!s.connected, e = x => this.esc(x);
    let act;
    if (inCar) act = ['tow', 'RESET CAR'];
    else if (sess) act = ['smart', 'DRIVE'];
    else if (apps.ui && apps.ui !== 'ok') act = ['rig-on', 'HOME'];
    else act = ['smart', 'DRIVE'];   // the deck's DRIVE key sends smart; test-drive left keys.map
    const busy = Date.now() < this.busyUntil;
    let h = '';
    if (sess) {
      h += '<div class="card"><span class="lbl">' + (inCar ? 'In car' : s.replay ? 'Replay' : 'Session') + '</span><b class="big2">' + e(this.track(s.track) || 'iRacing') + '</b>' +
        '<div class="sub">' + [this.car(s.car), s.session, s.pits ? 'PIT' : '', s.towWait ? 'RESET WAITING' : ''].filter(Boolean).map(e).join(' · ') + '</div>' +
        '<div class="stats"><div><b>' + (s.pos > 0 ? 'P' + s.pos : this.none()) + '</b><span>POS</span></div><div><b>' + (s.lap > 0 ? s.lap : this.none()) + '</b><span>Lap</span></div><div><b>' + this.inc(s.inc) + '</b><span>INCIDENTS</span></div><div><b>' + this.lap(s.best) + '</b><span>Best</span></div></div></div>';
    }
    if (inCar) {
      h += '<h2>Pit</h2><div class="grid">' + this.keyTiles(['fuel-finish', 'pit-tires', 'pit-fr', 'pit-clear']) + '</div>';
      h += '<h2>Session</h2><div class="grid">' + this.keyTiles(['get-out']) + '</div>';
    }
    h += '<div class="card" style="margin-top:' + (inCar ? 24 : 0) + 'px"><span class="lbl">Rig</span><div class="sys">' + (s.health && s.health.apps || []).map(a => '<div class="' + e(a.state) + '"><i></i><b>' + e(a.name) + '</b><em>' + ({ ok: 'On', live: 'Live', off: 'Off', down: 'Down', stuck: 'Stuck' }[a.state] || e(a.state)) + '</em></div>').join('') + '</div></div>';
    // S2 + P5: the race REVIEW opens (irdash's /sessions "last" = Review.Last); an irdash without it: the first drive that counts() (no abandoned restart, no session without a clean lap)
    const last = !inCar && this.sessions && ((this.lastFile && this.sessions.find(x => x.file === this.lastFile)) || this.sessions.filter(x => this.counts(x))[0]);
    if (last) h += '<h2>Last session</h2><button type="button" class="row' + (last.pb ? ' pb' : '') + '" data-pick="' + e(last.file) + '" data-local="1"><div><b>' + e(this.track(last.track)) + '</b><span>' + e(this.car(last.car)) + ' · ' + e(this.kind1(last.type)) + ' · ' + e(this.when(last.ts)) + '</span></div><em>' + (last.best ? this.lap(last.best) : '') + '</em></button>';
    const n = s.phone && s.phone.paired != null ? s.phone.paired : '';
    h += '<button type="button" class="row phones" data-phones="1" data-local="1"><div><b>PAIRED PHONES</b></div><em>' + (this.phonesOpen ? 'HIDE' : n) + '</em></button>';
    if (this.phonesOpen) h += '<div class="list" style="margin-top:8px">' + (this.phones ? this.phones.map(x => '<button type="button" class="row" data-forget="' + e(x.id) + '" data-local="1"><div><b>' + e(x.name) + '</b><span>' + e(x.since) + ' · ' + e(String(x.seen).replace(/^\w+ now$/, 'now')) + '</span></div><em class="arm">FORGET</em></button>').join('') : this.skeleton([64])) + '</div>';
    this.part('hBody', h);
    this.setDock(this.big('key', act[0], busy ? 'STARTING' : act[1], { cls: busy ? 'busy' : '', busy: !inCar, next: !busy }));
  },
  async togglePhones() { this.phonesOpen = !this.phonesOpen; if (this.phonesOpen) { this.phones = null; this.renderHome(); await this.loadPhones(); } else this.renderHome(); },
  async loadPhones() { try { const d = await this.json('/phone/devices'); this.phones = d.devices || []; } catch (e) { this.phones = []; } if (this.page === 'home') this.renderHome(); },

  key(name) { return this.KEYS.find(k => k[1] === name); },
  keyTiles(names) { return names.map(n => this.tile(this.key(n))).join(''); },
  tile(k) {
    if (!k) return '';
    return '<button type="button" class="tile' + (k[4] ? ' ' + k[4] : '') + '" data-c="key" data-a="' + k[1] + '"' + (k[5] ? ' data-x2="1"' : '') + '><b>' + k[2] + '</b>' + (k[3] ? '<span>' + k[3] + '</span>' : '') + (k[5] ? '<i class="x">×2</i>' : '') + '</button>';
  },
  volTiles() { return this.VOL.map(v => '<button type="button" class="tile" data-c="' + v[0] + '" data-a="' + v[1] + '"><b>' + v[2] + '</b></button>').join(''); },

  // ---------- DECK (page name 'drive'): the whole deck, grouped like the deck. What cannot be done now is not there (or dim, like the deck). ----------
  async loadDeck() {
    try { this.ov = await this.json('/overlays'); } catch (e) { }
    try { this.rp = await this.json('/replay'); } catch (e) { }
    if (this.page === 'drive') this.renderDrive();
  },
  async drivePoll() {
    const s = this.st || {};
    if (this.drawnOnTrack !== !!s.onTrack) { this.renderDrive(); return; }
    if (this.driveSeg === 'replay') { try { const j = await this.json('/replay'); if (this.page === 'drive' && JSON.stringify(j) !== JSON.stringify(this.rp)) { this.rp = j; this.renderDrive(); } } catch (e) { } }
    else if (this.driveSeg === 'overlays') { try { const j = await this.json('/overlays'); if (this.page === 'drive' && JSON.stringify(j) !== JSON.stringify(this.ov)) { this.ov = j; this.renderDrive(); } } catch (e) { } }
  },
  renderDrive() {
    if (this.page !== 'drive' || this.paired === 'need') return;
    const onTrack = !!(this.st || {}).onTrack;
    this.drawnOnTrack = onTrack;
    this.skel('drive', '<div id="dSeg"></div><div id="dBody"></div>');
    this.part('dSeg', this.seg('drive', [['keys', 'Keys'], ['room', 'Room'], ['replay', 'Replay'], ['overlays', 'Overlays']], this.driveSeg));
    this.part('dBody', this.driveSeg === 'room' ? this.roomHtml(onTrack) : this.driveSeg === 'replay' ? this.replayHtml(onTrack) : this.driveSeg === 'overlays' ? this.overlaysHtml() : this.keysHtml(onTrack));
    this.setDock('');
  },
  roomHtml(onTrack) {
    const curTheme = (this.st && this.st.theme) || 'atelier';
    const protests = (this.st && this.st.protestsReady) || 0;
    const themes = [['atelier', 'Atelier'], ['silverstone', 'Silverstone'], ['chrono', 'Chrono'], ['monza', 'Monza']];
    const lights = [['race', 'Race'], ['bright', 'Bright'], ['dim', 'Dim'], ['off', 'Off'], ['toggle', 'Toggle']];
    const music = [['music_toggle', 'Play / Pause'], ['music_next', 'Next Track'], ['music_vol_down', 'Vol −'], ['music_vol_up', 'Vol +']];
    const eng = [['fuel', 'Fuel'], ['gaps', 'Gaps'], ['pace', 'Pace'], ['status', 'Brief']];
    const chair = [['gt', 'GT'], ['tcr', 'TCR'], ['formula', 'Formula'], ['oval', 'Oval']];
    let h = '<h2>Showroom</h2><div class="grid">' +
      '<button type="button" class="tile mid go' + (onTrack ? ' dim' : '') + '" data-c="room" data-a="showroom"' + (onTrack ? ' disabled' : '') + '><b>Showroom Mode</b><span>Lights · Music · Ignition</span></button>' +
      '<button type="button" class="tile mid" data-c="theme" data-a="next"><b>Next Theme</b><span>' + this.esc(curTheme.toUpperCase()) + '</span></button>' +
      '<button type="button" class="tile mid' + (onTrack ? ' dim' : '') + '" data-c="galfetch" data-a="run"' + (onTrack ? ' disabled' : '') + '><b>Refresh Photos</b><span>Daily + Race Stills</span></button>' +
      '<button type="button" class="tile mid" data-c="acpreset" data-a="max"><b>Max Cool AC</b><span>64°F · High Fan</span></button></div>';
    h += '<h2>Room Temp</h2><div class="grid">' +
      '<button type="button" class="tile mid" data-c="actemp" data-a="68"><b>68°F</b><span>Race Cool</span></button>' +
      '<button type="button" class="tile mid" data-c="actemp" data-a="70"><b>70°F</b><span>Comfort</span></button>' +
      '<button type="button" class="tile mid" data-c="actemp" data-a="72"><b>72°F</b><span>Office</span></button>' +
      '<button type="button" class="tile mid" data-c="acpower" data-a=""><b>AC Power</b><span>Toggle</span></button></div>';
    h += '<h2>Race Engineer</h2><div class="grid">' + eng.map(e => '<button type="button" class="tile mid" data-c="engineer" data-a="' + e[0] + '"><b>' + e[1] + '</b></button>').join('') + '</div>';
    h += '<h2>Seat Haptics</h2><div class="grid">' + chair.map(c => '<button type="button" class="tile mid" data-c="haptics" data-a="' + c[0] + '"><b>' + c[1] + '</b></button>').join('') + '</div>';
    h += '<h2>Theme</h2><div class="grid">' + themes.map(t => '<button type="button" class="tile mid' + (curTheme === t[0] ? ' on' : '') + '" data-c="theme" data-a="' + t[0] + '"><b>' + t[1] + '</b></button>').join('') + '</div>';
    h += '<h2>Office Lights</h2><div class="grid">' + lights.map(l => '<button type="button" class="tile mid" data-c="room" data-a="' + l[0] + '"><b>' + l[1] + '</b></button>').join('') + '</div>';
    h += '<h2>HomePod Music</h2><div class="grid">' + music.map(m => '<button type="button" class="tile mid" data-c="room" data-a="' + m[0] + '"><b>' + m[1] + '</b></button>').join('') + '</div>';
    if (protests > 0) h += '<h2>Official Protests</h2><div class="card"><span class="lbl">Ready to review</span><b class="big2">' + protests + ' PACKET' + (protests === 1 ? '' : 'S') + '</b></div>';
    return h;
  },
  keysHtml(onTrack) {
    let h = '';
    for (const g of this.GROUP_ORDER) {
      if (onTrack && (g === 'car' || g === 'pc')) continue;
      h += '<h2>' + this.GROUPS[g] + '</h2><div class="grid">' + (g === 'vol' ? this.volTiles() : this.KEYS.filter(k => k[0] === g).map(k => this.tile(k)).join('')) + '</div>';
    }
    return h;
  },
  replayHtml(onTrack) {
    const r = this.rp;
    if (!r) return this.skeleton([64, 64, 64, 64]);
    if (!r.ready) return '<div class="empty">No replay</div>';
    const dim = !!(r.driving || onTrack);
    let h = dim ? '<div class="card"><span class="lbl">Replay</span><b class="big2">IN CAR</b></div>' : '';
    this.REPLAY.forEach((grp, i) => {
      h += '<h2>' + grp[0] + (i === 0 && !dim && r.mode ? ' <small>' + this.esc(r.mode) + '</small>' : '') + '</h2><div class="grid">' +
        grp[1].map(x => '<button type="button" class="tile mid' + (dim ? ' dim' : '') + '" data-c="' + x[0] + '"' + (dim ? ' disabled' : '') + '><b>' + x[1] + '</b></button>').join('') + '</div>';
    });
    return h;
  },
  overlaysHtml() {
    const o = this.ov;
    if (!o) return this.skeleton([64, 64, 64, 64]);
    if (!o.widgets) return '<div class="empty">No overlays</div>';
    const on = x => x ? 'On' : 'Off';
    let h = '<h2>Preset</h2><div class="grid">' + this.PRESETS.map(p => '<button type="button" class="tile mid' + (o.preset === p ? ' on' : '') + '" data-c="ovpreset" data-a="' + p + '"><b>' + p + '</b></button>').join('') + '</div>';
    h += '<h2>Widgets</h2><div class="grid">' + o.widgets.map(w => '<button type="button" class="tile' + (w.on ? ' on' : '') + '" data-c="ovtoggle" data-a="' + this.esc(w.id) + '"><b>' + this.esc(w.name) + '</b><span>' + on(w.on) + '</span></button>').join('') +
      '<button type="button" class="tile' + (o.delta && o.delta.on ? ' on' : '') + '" data-c="deltaon"><b>Delta bar</b><span>' + on(o.delta && o.delta.on) + '</span></button>' +
      '<button type="button" class="tile" data-c="deltaref"><b>VS</b><span>' + this.esc(o.delta && o.delta.ref ? o.delta.ref : 'Next') + '</span></button></div>';
    return h;
  },

  // ---------- SOUND: the SOUND deck screen (sound.cs): each level up / down, mute, the three presets ----------
  renderSound() {
    this.skel('sound', '<div id="sBody"></div>');
    this.part('sBody', this.soundHtml()); this.setDock('');
  },
  soundHtml() {
    const s = this.snd;
    if (!s) return this.skeleton([64, 110, 110, 110, 110]);
    if (!s.ok) return '<div class="empty">No sound</div>';
    let h = '<h2>Presets</h2><div class="grid three">' + this.SND_PRESETS.map(p => '<button type="button" class="tile mid' + (s.preset === p[0] ? ' on' : '') + '" data-c="sndpreset" data-a="' + p[0] + '"><b>' + p[1] + '</b></button>').join('') + '</div>';
    h += '<h2>Levels</h2>';
    for (const it of s.items || []) {
      const live = it.live !== false, nm = this.esc(it.name), off = live ? '' : ' disabled';
      h += '<div class="snd' + (it.mute ? ' muted' : '') + '"><div class="nm"><b>' + nm + '</b><span>' + (live ? (it.mute ? 'Muted' : it.vol) : 'Idle') + '</span></div>' +
        '<div class="ctl"><button type="button" data-c="sndvol" data-a="' + it.id + ':-10" aria-label="' + nm + ' down"' + off + '>−</button><div class="bar"><i style="width:' + (live ? it.vol : 0) + '%"></i></div>' +
        '<button type="button" data-c="sndvol" data-a="' + it.id + ':+10" aria-label="' + nm + ' up"' + off + '>+</button>' +
        '<button type="button" class="m' + (it.mute ? ' on' : '') + '" data-c="sndmute" data-a="' + it.id + '"' + off + '>Mute</button></div></div>';
    }
    return h;
  },

  // ---------- SETUP: the deck's MY DRIVE (mydrive.cs): recent drives, search a car or a track, damage, START ----------
  renderSetup() {
    const d = this.md;
    if (!d || !d.ready) { this.skel('setup-wait', '<div id="uBody"></div>'); this.part('uBody', this.skeleton([116, 64, 52, 64, 64, 64]));
      // P5: the dock is there from the first frame (a grey START), so the scroll area does not shrink under him when the lists arrive
      this.setDock(this.big('mdstart', '', 'START', { off: true })); return; }
    const wasSearch = document.activeElement && document.activeElement.id === 'findText';
    const searchStart = document.getElementById('findText');
    const searchPos = searchStart ? searchStart.selectionStart : null;
    this.skel('setup', '<div id="uChoice"></div><div id="uOpts"></div><h2>Search</h2>' +
      '<input id="findText" class="field" type="text" maxlength="24" placeholder="Car or track" autocapitalize="characters" autocomplete="off" autocorrect="off" enterkeyhint="search" aria-label="Search" value="' + this.esc(this.q) + '">' +
      '<div id="uFound"></div><div id="uLists"></div>');
    const c = d.choice || {}, e = x => this.esc(x);
    let h = '<div class="card"><span class="lbl">' + (d.phase ? e(d.phase) : 'AI race') + '</span>';
    if (d.msg) h += '<b class="big2">' + e(d.msg) + '</b>';
    else if (c.has) h += '<b class="big2">' + e(c.car) + '</b><div class="sub">' + e(c.track) + (c.layout ? ' · ' + e(c.layout) : '') + '</div>';
    else h += '<b class="big2">NO DRIVE</b>';
    if (d.busy) h += '<div class="sub">' + e(d.busy) + '</div>';
    this.part('uChoice', h + '</div>');
    this.part('uOpts', '<div class="opts"><button type="button" class="tile' + (c.damage === 'off' ? '' : ' on') + '" data-c="mddamage"><b>Damage</b><span>' + (c.damage === 'off' ? 'Off' : 'On') + '</span></button>' +
      '<button type="button" class="tile' + (c.fav ? ' on' : '') + '" data-c="mdstar"><b>Favourite</b><span>' + (c.fav ? 'Yes' : 'No') + '</span></button>' +
      '<button type="button" class="tile" data-c="mdclear"><b>Clear</b></button></div>');
    this.renderFound();
    this.renderLists();
    const searchNow = document.getElementById('findText');
    if (searchNow && wasSearch && searchNow !== searchStart) {
      searchNow.focus();
      if (searchPos != null) searchNow.setSelectionRange(searchPos, searchPos);
    }
    this.setDock(d.driving ? this.big('mdgetout', '', 'GET OUT', { cls: 'two', next: false }) + this.big('mdtow', '', 'RESET CAR', { cls: 'two', next: false })
      : d.busy ? this.big('mdcancel', '', 'CANCEL', { cls: 'stop', next: false })
      : this.big('mdstart', '', 'START', { off: !this.hasStartableChoice() }));
  },

  // the drives /mydrive offers to start (every one carries a car AND a track, so a picked row can always reach START): all, newest first, then recent, then favourites
  startable(r) { return !!r && /^[rfs][0-9a-f]{8}$/.test(r.id || '') && !!r.car && !!r.track; },
  comboList() {
    const d = this.md; if (!d) return [];
    const seen = {}, out = [];
    const add = r => { if (!this.startable(r) || seen[r.id]) return; seen[r.id] = 1; out.push(r); };
    (d.all || []).forEach(add); (d.recent || []).forEach(add); (d.favs || []).forEach(add);
    return out;
  },
  // START is valid only while the selected pair still has a live /mydrive pick row.
  hasStartableChoice() {
    const c = this.md && this.md.choice;
    if (!c || !c.has || !c.car || !c.track) return false;
    return this.comboList().some(r => r.car.toLowerCase() === c.car.toLowerCase() && r.track.toLowerCase() === c.track.toLowerCase());
  },
  // Show the picked pair at once; clear it again if the PC refuses the command.
  async pickDrive(id, el) {
    const row = this.comboList().find(r => r.id === id);
    if (!row) return false;
    if (!this.md.choice) this.md.choice = {};
    this.md.choice.has = true; this.md.choice.car = row.car; this.md.choice.track = row.track;
    this.md.choice.carShort = row.carShort || row.car; this.md.choice.trackShort = row.trackShort || row.track;
    this.md.choice.layout = row.layout || ''; row.chosen = true;
    this.renderSetup();
    const ok = await this.send('mdpick', id, el);
    if (!ok && this.md) {
      this.md.choice.has = false; this.md.choice.car = ''; this.md.choice.track = '';
      row.chosen = false; this.renderSetup();
    }
    return ok;
  },
  // case-insensitive fragment match on the phone: 0 = the name starts with it, 1 = it is in the name, 2 = its letters appear in order (atl finds Road Atlanta), -1 = no match
  matchRank(name, q) {
    const n = (name || '').toLowerCase(), f = (q || '').toLowerCase();
    if (!f) return -1;
    if (n.indexOf(f) === 0) return 0;
    if (n.indexOf(f) >= 0) return 1;
    let i = 0;
    for (let k = 0; k < n.length && i < f.length; k++) if (n.charAt(k) === f.charAt(i)) i++;
    return i === f.length ? 2 : -1;
  },
  // the matching drives, substring matches before loose ones, /mydrive's own order kept inside a rank; no request is made here
  filterCombos(q) {
    const list = this.comboList(), out = [];
    for (let i = 0; i < list.length; i++) {
      const r = list[i], rank = this.matchRank((r.car || '') + ' · ' + (r.track || ''), q);
      if (rank >= 0) out.push({ r: r, rank: rank, i: i });
    }
    out.sort((a, b) => a.rank - b.rank || a.i - b.i);
    return out.map(x => x.r);
  },
  // the result rows while a fragment is typed; a single match is picked for him, several wait for a tap
  renderFound() {
    const q = (this.q || '').trim(), e = x => this.esc(x);
    if (!q) { this.part('uFound', ''); return; }
    const rows = this.filterCombos(q);
    let h;
    if (rows.length) {
      h = '<div class="list found">' + rows.slice(0, 20).map(r => {
        const t = e(r.carShort || r.car) + ' · ' + e(r.trackShort || r.track), full = e(r.car) + ' · ' + e(r.track);
        return '<button type="button" class="row hit' + (r.chosen ? ' sel' : '') + '" data-c="mdpick" data-a="' + e(r.id) + '"><div><b>' + t + '</b>' + (full !== t ? '<span>' + full + '</span>' : '') + '</div><em>Pick</em></button>';
      }).join('') + '</div>';
    } else h = '<div class="nomatch">No match</div>';
    this.part('uFound', h);
    if (rows.length === 1 && rows[0].id !== this.autoId && !rows[0].chosen) {
      this.autoId = rows[0].id;
      this.pickDrive(rows[0].id, null).then(ok => {
        if (!ok) {
          if (this.md) {
            if (!this.md.choice) this.md.choice = {};
            this.md.choice.has = false; this.md.choice.car = ''; this.md.choice.track = '';
          }
          this.renderSetup();
        }
      });
    }
  },
  renderLists() {
    const d = this.md, e = x => this.esc(x);
    const rows = l => (l || []).map(r => { const t = e(r.carShort || r.car) + ' · ' + e(r.trackShort || r.track), full = e(r.car) + ' · ' + e(r.track);
      return '<button type="button" class="row' + (r.chosen ? ' sel' : '') + '" data-c="mdpick" data-a="' + e(r.id) + '"><div><b>' + t + '</b>' + (full !== t ? '<span>' + full + '</span>' : '') + '</div><em class="ago">' + e(r.ago || '') + '</em></button>'; }).join('');
    const favs = (d.favs || []).filter(r => this.startable(r)), recent = (d.recent || []).filter(r => this.startable(r));
    let l = '';
    if (favs.length) l += '<h2>Favourites</h2><div class="list">' + rows(favs) + '</div>';
    if (recent.length) l += '<h2>Recent</h2><div class="list">' + rows(recent) + '</div>';
    // the drive with the most time left in it: PB, the best sectors joined (OPTIMAL) and what lies between, as stat pairs (no sentence)
    if (d.gain && d.gain.pb) l += '<h2>Most to gain</h2><div class="card"><b class="big2">' + e(d.gain.carShort) + ' · ' + e(d.gain.trackShort) + '</b>' +
      '<div class="stats"><div><b>' + this.lap(d.gain.pb) + '</b><span>PB</span></div><div><b>' + this.lap(d.gain.theoretical) + '</b><span>OPTIMAL</span></div><div><b>' + this.secs(d.gain.gap) + '</b><span>TO FIND</span></div></div></div>';
    this.part('uLists', l);
  },

  // ---------- LAPS: Session Review, laps, best lap, race and career numbers, made readable on a phone; and the lap videos ----------
  async loadSessions() {
    if (!this.sessions || Date.now() - this.sessionsAt > 60000) {
      try { const sj = await this.json('/sessions'); this.sessions = sj.sessions || []; this.lastFile = sj.last || ''; this.sessionsAt = Date.now(); } catch (e) { if (!this.sessions) this.sessions = []; this.sessionsAt = 0; }
    }
    if (this.page === 'laps' || this.page === 'home') this.render();
  },
  renderLaps() {
    if (this.detail) { this.skel('laps-detail', '<div id="lBody"></div>'); this.part('lBody', this.detailHtml()); this.setDock(this.backDock(this.from ? 'Home' : 'Sessions')); return; }
    if (this.clip) { this.skel('laps-clip', '<div id="lBody"></div>'); this.part('lBody', this.clipHtml()); this.setDock(this.backDock('Videos')); this.paintShare(); return; }
    // W39-B: a debrief still loading with no fetch pending (its page was left and came back) starts the load again, so a skeleton never stays
    if (this.db && this.db.loading && !this.db.data && !this.db.failed && !this.dbBusy && !this.dbTimer) this.loadDebrief();
    if (this.db) { this.skel('laps-debrief', '<div id="lBody"></div>'); this.part('lBody', this.debriefHtml()); this.setDock(this.backDock('Sessions')); return; }
    this.skel('laps', '<div id="lSeg"></div><div id="lBody"></div>');
    this.part('lSeg', this.seg('laps', [['sessions', 'Sessions'], ['videos', 'Videos']], this.lapSeg));
    this.part('lBody', this.lapSeg === 'videos' ? this.clipsHtml() : this.sessionsHtml());
    this.setDock('');
  },

  // ---------- D-05: the debrief mirror. A session just ended: fetch /debrief for the newest session and draw the same
  // numbers the top screen shows (result or pace, corners, incidents) with the same four one-press buttons. It stays
  // up until he closes it or gets back on the PC; the load keeps trying for a minute while the new file is read ----------
  startDebrief() {
    if (this.db) return;
    this.detail = null; this.clip = null; this.from = '';
    this.db = { loading: true }; this.dbWaitUntil = Date.now() + 60000;
    this.enterLaps(); this.skelName = ''; this.render();
    this.loadDebrief();
  },
  async loadDebrief() {
    const d = this.db; if (!d) return;
    this.dbTimer = 0; this.dbBusy = true;      // W39-B: renderLaps re-arms only when none is running or waiting
    try {
      if (!this.sessions || Date.now() - this.sessionsAt > 8000) { const sj = await this.json('/sessions'); this.sessions = sj.sessions || []; this.lastFile = sj.last || ''; this.sessionsAt = Date.now(); }
      const newest = (this.lastFile && (this.sessions || []).find(s => s.file === this.lastFile)) || (this.sessions || []).filter(s => this.counts(s))[0];
      if (newest) {
        const j = await this.json('/debrief?id=' + encodeURIComponent(newest.file));
        if (j && j.ok) {
          d.data = j; d.file = newest.file; d.loading = false;
          try { const v = await this.json('/vault'); d.cw = !!(v && v.cosworth && v.cosworth.installed); } catch (e) { }
          // W34-B: the rows are REVIEW's: the same JSON the top screen reads; none (no race, still working, offline) = today's /debrief rows
          try { const rv = await this.json('/api/review?id=' + encodeURIComponent(newest.file)); d.rv = rv && rv.state === 'ready' && rv.race ? rv : null; } catch (e) { if (e.message === 'pair') { this.dbBusy = false; return; } d.rv = null; }
          this.dbBusy = false;
          if (this.db === d && this.page === 'laps') this.render();
          return;
        }
      }
    } catch (e) { if (e.message === 'pair') { this.dbBusy = false; return; } }
    this.dbBusy = false;
    if (this.db === d && Date.now() < this.dbWaitUntil) this.dbTimer = setTimeout(() => this.loadDebrief(), 3000);
    // W35-B: one more try 5 s after the minute is up (the Wi-Fi back, the file read late) before it says Not ready
    else if (this.db === d && !d.data && !d.retried) { d.retried = true; this.dbTimer = setTimeout(() => this.loadDebrief(), 5000); }
    else if (this.db === d && !d.data) { d.loading = false; d.failed = true; if (this.page === 'laps') this.render(); }
  },
  dbRow(k, v, cls) { return '<div class="row static"><div><b>' + this.esc(k) + '</b></div><em class="' + (cls || '') + '">' + this.esc(v) + '</em></div>'; },
  debriefHtml() {
    const d = this.db; if (!d) return '';
    // never a blank page: say what happened (this used to return '' and leave only a Back button)
    if (d.failed) return '<div class="empty">Not ready</div>';
    if (d.loading || !d.data) return this.skeleton([120, 260, 200]);
    const j = d.data, m = j.meta || {}, e = x => this.esc(x);
    // W8-P item 4: the track by its name (as REVIEW says it); the layout only when the name does not already hold it
    const tn = String(m.track || m.trackName || ''), cfgIn = m.config && tn.toLowerCase().indexOf(String(m.config).toLowerCase()) < 0;
    let h = '<div class="card"><span class="lbl">' + e(d.rv && d.rv.race && d.rv.session && d.rv.session.result && window.Fmt && window.Fmt.raceKind ? window.Fmt.raceKind(d.rv.session.result) : this.kind(m.type)) + '</span><b class="big2">' + e(tn) + (cfgIn ? ' \u00b7 ' + e(m.config) : '') + '</b><div class="sub">' + e(this.when(m.startMs)) + '</div></div>';
    if (d.rv && d.rv.race) return h + this.reviewRows(d.rv, j) + this.debriefBar(j, d);
    if (j.race && j.result) {
      const r = j.result, rows = [];
      // the one result line (PLAN 7 decision 12): P8 /12 \u25b24 3x iR +18, drawn from Fmt.result's parts
      if (r.finishPosition > 0) h += '<div class="card"><span class="lbl">Result</span>' + this.resultHtml({ finish: r.finishPosition, field: r.fieldSize || r.field, start: r.startPosition, inc: r.incidents, incLimit: r.incLimit, official: r.official, sof: r.sof, ir: r.iratingChange }) + '</div>';
      // one class: CLASS would only repeat the result's position
      if (r.classPosition > 0 && r.classPosition !== r.finishPosition) rows.push(['CLASS', 'P' + r.classPosition]);
      if (typeof r.gapToWinner === 'number') rows.push(['GAP TO P1', this.gap(r.gapToWinner)]);
      if (typeof r.cleanLaps === 'number') rows.push(['CLEAN LAPS', r.cleanLaps + ' /' + r.totalLaps]);
      if (rows.length) h += '<div class="card"><span class="lbl">Detail</span><div class="list" style="margin-top:6px">' + rows.map(x => this.dbRow(x[0], x[1])).join('') + '</div></div>';
      const positions = (j.positionByLap || []).filter(x => x && x.lap > 0 && x.position > 0);
      if (positions.length) h += this.lapStrip(positions);
    } else if (j.practice) {
      const p = j.practice, rows = [];
      if (typeof p.best === 'number') rows.push(['BEST', this.lap(p.best)]);
      if (typeof p.pb === 'number') rows.push(['PB', this.lap(p.pb)]);
      if (typeof p.optimal === 'number') rows.push(['OPTIMAL', this.lap(p.optimal)]);
      if (typeof p.median === 'number') rows.push(['MEDIAN', this.lap(p.median)]);
      if (typeof p.n === 'number') rows.push(['LAPS', String(p.n)]);
      if (rows.length) h += '<div class="card"><span class="lbl">Pace</span><div class="list" style="margin-top:6px">' + rows.map(x => this.dbRow(x[0], x[1])).join('') + '</div></div>';
    }
    const p = j.pace;
    if (p) {
      const rows = [];
      if (typeof p.hisBest === 'number') rows.push(['BEST', this.lap(p.hisBest)]);
      if (typeof p.classBest === 'number') rows.push(['CLASS BEST', this.lap(p.classBest)]);
      if (typeof p.hisMedian === 'number') rows.push(['MEDIAN', this.lap(p.hisMedian)]);
      if (typeof p.classMedian === 'number') rows.push(['FIELD MEDIAN', this.lap(p.classMedian)]);
      if (typeof p.top5 === 'number') rows.push(['TOP 5 %', this.lap(p.top5)]);
      if (rows.length) h += '<div class="card"><span class="lbl">Pace vs field</span><div class="list" style="margin-top:6px">' + rows.map(x => this.dbRow(x[0], x[1])).join('') + '</div></div>';
    }
    const cs = j.corners || [];
    // time lost in a corner is +0.310 (slower, in the loss colour), gained is \u22120.120: thousandths, no unit
    if (cs.length) h += '<div class="card"><span class="lbl">Where time went</span><div class="list" style="margin-top:6px">' + cs.map(c => this.dbRow(c.label || ('T' + c.n), typeof c.loss === 'number' ? this.gap(c.loss) : '', typeof c.loss === 'number' ? (c.loss > 0 ? 'loss' : c.loss < 0 ? 'gain' : '') : '')).join('') + '</div></div>';
    const inc = (j.incidents || []).filter(r => r.lap > 0);
    if (inc.length) h += '<div class="card"><span class="lbl">Incidents</span><div class="list" style="margin-top:6px">' + inc.map(r => this.dbRow([r.lap ? 'LAP ' + r.lap : '', r.corner, r.type].filter(Boolean).join(' \u00b7 '), '')).join('') + '</div></div>';
    return h + this.debriefBar(j, d);
  },
  // W34-B: the debrief as REVIEW's race card reads it (review.js: story, bestPairs, pacePairs, rowSample, incidentText, ledLabel). The words
  // are RV; tests\phone-test.ps1 checks each is one review.js also shows, so the two cannot drift. Time in thousandths, gaps signed.
  RV: { median: 'MEDIAN', field: 'FIELD', best: 'BEST', optimal: 'OPTIMAL', fastest: 'FASTEST', clean: 'CLEAN HERE', incident: 'INCIDENT', led: 'LED FROM' },
  reviewRows(rv, j) {
    const e = x => this.esc(x), W = this.RV, DOT = ' · ', num = x => typeof x === 'number' && isFinite(x), r = rv.race, s = rv.session || {};
    // a row: the label, an optional tail under it (with its colour), the figure at the right; the 64 px row is the tap target size
    const row = (k, tail, v, cls, tcls) => '<div class="row static"><div><b>' + e(k) + '</b>' + (tail ? '<span class="' + (tcls || '') + '">' + e(tail) + '</span>' : '') + '</div><em class="' + (cls || '') + '">' + e(v) + '</em></div>';
    const card = (t, rows) => rows.length ? '<div class="card"><span class="lbl">' + t + '</span><div class="list" style="margin-top:6px">' + rows.join('') + '</div></div>' : '';
    let h = '';
    // the header: P1 · FROM P20 8x · +0.8 S (the result line, then what the incident laps cost, one decimal as REVIEW writes it)
    const rs = s.result || {}, F = window.Fmt;
    if (rs.finish > 0 && F && F.result) {
      const cost = num(r.incidentCost) && r.incidentCost >= 0.1 ? ['+' + Math.floor(Math.round(r.incidentCost * 10) / 10) + '.' + (Math.round(r.incidentCost * 10) % 10), 'S'].join(' ') : '';
      h += '<div class="card"><span class="lbl">' + 'Result' + '</span><div class="res">' + F.result({ finish: rs.finish, field: rs.field, start: rs.start, inc: rs.inc, incLimit: rs.incLimit, official: rs.official, sof: rs.sof, ir: rs.irating }).map(x =>
        '<span class="' + x.k + '">' + e(x.t) + '</span>' + (x.k === 'inc' && cost ? '<span class="inc">' + e(cost) + '</span>' : '')).join('') + '</div></div>';
    } else if (j.result && j.result.finishPosition > 0) {
      h += '<div class="card"><span class="lbl">Result</span>' + this.resultHtml({ finish: j.result.finishPosition, field: j.result.fieldSize, start: j.result.startPosition, inc: j.result.incidents, incLimit: j.result.incLimit, official: j.result.official, sof: j.result.sof, ir: j.result.iratingChange }) + '</div>';
    }
    const p = r.pace, bt = s.best && typeof s.best === 'object' ? s.best.time : s.best, pace = [];
    if (p && num(p.mine)) {
      pace.push(row(W.median, '', this.lap(p.mine)));
      if (num(p.field)) pace.push(row(W.field, this.gap(p.mine - p.field), this.lap(p.field), '', p.mine - p.field > 0.0005 ? 'loss' : p.mine - p.field < -0.0005 ? 'gain' : ''));
    }
    // BEST carries its place in the class and the gap to the fastest; OPTIMAL only when this race's own sectors made it and it is not slower than BEST
    const rk = r.bestRank && num(r.bestRank.rank) && r.bestRank.rank > 0 && num(r.bestRank.of) && r.bestRank.of >= r.bestRank.rank ? r.bestRank : null;
    const opt = rv.optimal, optOk = num(bt) && !!opt && num(opt.time) && opt.time <= bt + 0.0005 && !(opt.from || []).some(f => f && num(f.date) && num(s.date) && f.date !== s.date);
    if (num(bt)) {
      const gap = rk && num(rk.fastest) && bt - rk.fastest > 0.0005 ? DOT + this.gap(bt - rk.fastest) : '';
      if (rk || optOk) pace.push(row(W.best, rk ? rk.rank + ' OF ' + rk.of + gap : '', this.lap(bt)));
      if (optOk) pace.push(row(W.optimal, '', this.lap(opt.time)));
      if (rk && num(rk.fastest) && bt - rk.fastest >= 0.0005) pace.push(row(W.fastest, '', this.lap(rk.fastest)));
    }
    h += card('Pace', pace);
    // TIME LOST: the corners that cost 0.020 s or more, the three costliest, each with the laps it was clean on
    const lost = (r.corners || []).filter(c => num(c.lost) && c.lost >= 0.020).slice(0, 3).map(c => {
      const lb = String(c.label || '').trim(), nm = String(c.name || '').trim(), m = /^T(\d+)([a-z]?)$/i.exec(lb);
      const base = m ? 'Turn ' + m[1] + m[2].toLowerCase() : lb || (c.n ? 'Turn ' + c.n : nm);
      const name = (base + (nm && nm.toLowerCase() !== base.toLowerCase() ? DOT + nm : '')).toUpperCase();
      const tail = num(c.cleanHere) && c.cleanOf > 0 && c.cleanHere <= c.cleanOf ? c.cleanHere + ' OF ' + c.cleanOf + ' ' + W.clean : '';
      return row(name, tail, this.gap(Math.abs(c.lost)), 'loss');
    });
    h += card('Time lost', lost);
    // INCIDENT · L2 · T3: one row per lap with an incident, its turns after the lap
    const laps = [], turns = {};
    (r.incidents || []).forEach(x => { if (x && num(x.lap) && x.lap >= 1) { if (laps.indexOf(x.lap) < 0) laps.push(x.lap); const t = String(x.corner || '').trim().toUpperCase(); (turns[x.lap] = turns[x.lap] || []); if (t && turns[x.lap].indexOf(t) < 0) turns[x.lap].push(t); } });
    h += card('Incidents', laps.sort((a, b) => a - b).map(l => row([W.incident, 'L' + l].concat(turns[l]).join(DOT), '', '')));
    const pos = (r.positions || []).map((q, i) => ({ lap: i + 1, position: q })).filter(x => x.position > 0);
    if (pos.length) h += this.lapStrip(pos, num(r.ledFrom) && r.ledFrom > 0 ? r.ledFrom : 0);
    return h;
  },
  // POSITION BY LAP as one strip: a bar per lap (P1 the tallest, gold), START and FINISH under the ends, LED FROM under it when he led
  // (ledAt: the lap REVIEW says he first led, W34-B; 0 = the first lap in P1)
  // W35-B: one bar per lap from L1 to the last, so the strip stays to scale: a lap with no position draws dim; the gap shrinks with
  // the lap count (2 px up to 40 laps, 1 px up to 100, none beyond) so 200 laps still fit 375 px
  lapStrip(pos, ledAt) {
    const worst = Math.max.apply(null, pos.map(x => x.position)), led = ledAt > 0 ? { lap: ledAt } : pos.filter(x => x.position === 1)[0];
    const byLap = {}; pos.forEach(x => { byLap[x.lap] = x; });
    const last = Math.min(1000, Math.max.apply(null, pos.map(x => x.lap))), all = [];
    for (let l = 1; l <= last; l++) all.push(byLap[l] || { lap: l, position: 0 });
    // W36-A: over 300 laps one bar covers N laps (its best position), so FINISH's bars are never clipped by the strip's width
    const per = Math.max(1, Math.ceil(all.length / 300)), bars = [];
    for (let i = 0; i < all.length; i += per) {
      const g = all.slice(i, i + per), ps = g.map(x => x.position).filter(x => x > 0);
      bars.push(per === 1 ? g[0] : { lap: g[0].lap, to: g[g.length - 1].lap, position: ps.length ? Math.min.apply(null, ps) : 0 });
    }
    const gap = bars.length <= 40 ? 2 : bars.length <= 100 ? 1 : 0;
    const bar = x => x.position > 0
      ? '<i class="' + (x.position === 1 ? 'p1' : '') + '" style="height:' + (worst > 1 ? Math.round(100 - (x.position - 1) / (worst - 1) * 78) : 100) + '%" title="L' + x.lap + (x.to && x.to !== x.lap ? '-' + x.to : '') + ' P' + x.position + '"></i>'
      : '<i class="nopos" style="height:22%" title="L' + x.lap + (x.to && x.to !== x.lap ? '-' + x.to : '') + '"></i>';
    return '<div class="card"><span class="lbl">Position by lap</span><div class="bars strip" style="gap:' + gap + 'px" role="img" aria-label="Position by lap">' + bars.map(bar).join('') + '</div>' +
      '<div class="ends"><span>START · P' + pos[0].position + '</span><span>FINISH · P' + pos[pos.length - 1].position + '</span></div>' +
      (led ? '<div class="led">LED FROM L' + led.lap + '</div>' : '') + '</div>';
  },
  debriefBar(j, d) {
    const b = j.bar || {}, dd = b.deepDive || {}, id = j.id || d.file || '', e = x => this.esc(x);
    // P5 (findings-pass-5 item 7): SAVE and SHARE only; COSWORTH and DEEP DIVE open things on the PC's screens, not on the phone
    const canSave = !!b.recId, canShare = !!b.shareId;
    const btn = (what, label, on) => on ? '<button type="button" class="btn" data-db="' + what + '" data-dbid="' + e(id) + '" data-local="1">' + label + '</button>' : '';
    const any = canSave || canShare;
    if (!any) return '';
    return '<div class="card"><div class="row2">' + btn('save', b.saved ? 'SAVED' : 'SAVE', canSave) + btn('share', 'SHARE', canShare) + '</div></div>';
  },
  async dbAct(what, id, el) {
    const c = { save: 'db-save', share: 'db-share', cosworth: 'db-cosworth', deepdive: 'db-deepdive' }[what];
    if (!c || !id) return;
    const url = '/api/do?c=' + c + '&a=' + encodeURIComponent(id);
    this.sent.push(url);
    this.flash(el, true);
    if (this.dry) return true;
    // The deck's db-* commands only work while the TOP SCREEN shows this same debrief (a 15 s lease, debrief.cs Do), so from the phone they
    // answered "Not now" whenever the top screen was elsewhere. SAVE, SHARE and COSWORTH go to the plain routes the top screen itself calls.
    const bar = (this.db && this.db.data && this.db.data.bar) || {}, dd = bar.deepDive || {};
    let go = url;
    if (what === 'save' && bar.recId) { await this.recSave(bar.recId, el); return true; }
    if (what === 'share' && bar.shareId) go = '/share/make?id=' + encodeURIComponent(bar.shareId) + '&ref=&stripe=0';
    if (what === 'cosworth' && dd.id) go = '/vault/open?how=cosworth&id=' + encodeURIComponent(dd.id);
    try {
      const r = await this.api(go);
      if (!r.ok) {
        this.flash(el, false);
        let msg = what === 'deepdive' ? 'OPEN ON TOP SCREEN' : 'FAILED';
        if (r.status === 409 || (this.st && this.st.driving)) msg = 'NOT WHILE DRIVING';
        else if (r.status === 404) msg = 'FILE GONE';
        this.toast(msg, true); return false;
      }
      this.toast({ save: 'SAVED', share: 'QUEUED', cosworth: 'COSWORTH', deepdive: 'TOP SCREEN' }[what] || 'SENT');
      return true;
    } catch (e) { if (e.message !== 'pair') { this.flash(el, false); this.toast('PC NOT FOUND', true); } return false; }
  },
  sessionsHtml() {
    if (!this.sessions) return this.skeleton([68, 68, 68, 68, 68, 68]);
    const l = this.sessions.filter(s => this.counts(s)).slice(0, 25), e = x => this.esc(x);
    if (!l.length) return '<div class="empty">No sessions</div>';
    return '<div class="list">' + l.map(s => '<button type="button" class="row' + (s.pb ? ' pb' : '') + '" data-pick="' + e(s.file) + '" data-local="1"><div><b>' + e(this.track(s.track)) + '</b><span>' + e(this.car(s.car)) + ' · ' + e(this.kind1(s.type)) + ' · ' + e(this.when(s.ts)) + ' · ' + s.laps + ' LAPS</span></div><em>' + (s.best ? this.lap(s.best) : '') + '</em></button>').join('') + '</div>';
  },
  async openDetail(file) {
    const sc = document.getElementById('scroll');
    clearTimeout(this.dbTimer); this.db = null;
    this.listY = this.detail || this.clip ? this.listY : sc.scrollTop;
    const d = this.detail = { file: file, loading: true };
    this.enterLaps();
    this.skelName = ''; this.render(); sc.scrollTop = 0;
    try { history.pushState({ d: 1 }, ''); } catch (e) { }
    try { d.s = await this.json('/analysis/session?id=' + encodeURIComponent(file)); } catch (e) { d.err = 'No data'; }
    d.loading = false; if (this.detail === d) this.render();
    try { const r = await this.api('/analysis/race?id=' + encodeURIComponent(file)); if (r.ok) d.race = await r.json(); } catch (e) { }
    try { d.career = await this.json('/analysis/career?id=' + encodeURIComponent(file)); } catch (e) { }
    // the session's recording (S1): irdash names the verified one for this telemetry file (/api/rec/for); none = no button
    try {
      const rf = await this.json('/api/rec/for?id=' + encodeURIComponent(file));
      d.rec = rf && rf.ok && rf.id ? { id: rf.id, saved: !!rf.saved, state: rf.state, saveBlocked: rf.saveBlocked || '' } : null;
    } catch (e) { }
    if (this.detail === d) this.render();
  },
  // a session opened from HOME (Last session) moves to the Laps tab; Back returns to where it came from
  enterLaps() {
    if (this.page !== 'laps') this.from = this.page;
    if (this.page !== 'laps') { this.page = 'laps'; document.querySelectorAll('#tabs button').forEach(b => b.classList.toggle('on', b.dataset.nav === 'laps')); }
  },
  back() { if (this.db) { clearTimeout(this.dbTimer); this.db = null; this.render(); return; } if (history.state && history.state.d) history.back(); else this.closeDetail(); },
  closeDetail() {
    if (!this.detail && !this.clip) return;
    this.detail = null; this.clip = null; clearTimeout(this.shareTimer); this.skelName = '';
    if (this.from) { const f = this.from; this.from = ''; this.show(f); return; }
    this.render();
    document.getElementById('scroll').scrollTop = this.listY || 0;
  },
  detailHtml() {
    const d = this.detail, s = d.s, e = x => this.esc(x);
    let h = '';
    if (d.loading) return h + this.skeleton([190, 300]);
    if (!s) return h + '<div class="empty">' + e(d.err || 'No data') + '</div>';
    h += '<div class="card"><span class="lbl">' + e(this.kind(s.type)) + '</span><b class="big2">' + e(s.track) + '</b>' + (s.config && s.config !== s.track ? '<div class="sub">' + e(s.config) + '</div>' : '') + '<div class="sub">' + e(s.car) + ' · ' + e(this.when(s.startMs)) + (s.carNumber ? ' · #' + e(s.carNumber) : '') + '</div>' +
      '<div class="stats"><div><b>' + this.lap(s.best && s.best.time) + '</b><span>Best</span></div><div><b>' + (s.validLaps || 0) + '</b><span>Valid laps</span></div><div><b>' + this.secs(s.consistency && s.consistency.sd) + '</b><span>Spread</span></div><div><b>' + this.lap(s.prev && s.prev.time) + '</b><span>PB before</span></div></div></div>';
    const best = s.best ? s.best.time : 0;
    h += '<div class="card"><span class="lbl">Laps</span><div style="margin-top:6px">' + (s.laps || []).map(l => '<div class="lap' + (s.best && l.n === s.best.lap ? ' best' : '') + (l.valid === false ? ' bad' : '') + '"><span class="n">' + l.n + '</span><span class="t">' + this.lap(l.time) + (l.flag || l.valid === false ? '<i>' + e(l.flag || 'Invalid') + '</i>' : '') + '</span><span class="d">' + (best && l.valid !== false && l.time > best ? this.gap(l.time - best) : '') + '</span></div>').join('') + '</div></div>';
    // where the time went: the place and its time (+ = lost); the cause sentence stays on the top screen's REVIEW (no sentences here)
    if (s.notes && s.notes.length) h += '<div class="card"><span class="lbl">Where time went</span><div class="where" style="margin-top:8px">' + s.notes.map(n => '<div><div class="a"><b>' + e(n.label) + '</b><em class="' + (n.dTime > 0 ? 'loss' : n.dTime < 0 ? 'gain' : '') + '">' + (n.dTime != null ? this.gap(n.dTime) : '') + '</em></div></div>').join('') + '</div></div>';
    if (d.rec) h += '<div class="card"><span class="lbl">Recording</span><button type="button" class="btn fill" style="width:100%"' + (d.rec.saved ? ' disabled' : '') + ' data-recsave="' + e(d.rec.id) + '" data-local="1">' + (d.rec.saved ? 'SAVED' : 'SAVE') + '</button></div>';
    if (d.race) h += this.raceHtml(d.race);
    if (d.career) h += this.careerHtml(d.career);
    return h;
  },
  raceHtml(r) {
    const sum = r.summary || r, order = sum.order || sum.final || sum.cars || [], e = x => this.esc(x);
    if (!order.length) return '';
    return '<div class="card"><span class="lbl">Race</span><div class="list order">' + order.slice(0, 12).map((c, i) => '<div class="row static' + (c.me ? ' me' : '') + '"><span class="p">' + (c.pos || i + 1) + '</span><div><b>' + e(c.name || c.driver || '') + '</b><span>' + [e(this.car(c.car || '')), c.best ? 'Best ' + this.lap(c.best) : '', c.gap != null && c.gap !== '' ? (typeof c.gap === 'number' ? this.gap(c.gap) : e(c.gap)) : ''].filter(Boolean).join(' · ') + '</span></div></div>').join('') + '</div></div>';
  },
  careerHtml(c) {
    if (c.building) return '<div class="card"><span class="lbl">Career</span><b class="big2">Building ' + (c.done || 0) + ' /' + (c.of || this.none()) + '</b></div>';
    const ses = c.sessions || [], pb = c.pb || {}, t = c.totals || {};
    const bests = ses.map(x => x.best && x.best.time ? x.best.time : x.best).filter(x => x > 0);
    const mn = Math.min.apply(null, bests), mx = Math.max.apply(null, bests);
    let h = '<div class="card"><span class="lbl">Career</span>' +
      '<div class="stats"><div><b>' + (pb.time ? this.lap(pb.time) : (bests.length ? this.lap(mn) : this.none())) + '</b><span>PB</span></div><div><b>' + (t.sessions || ses.length) + '</b><span>Sessions</span></div><div><b>' + (t.laps || this.none()) + '</b><span>Laps</span></div><div><b>' + (t.seconds ? this.dur(t.seconds) : this.none()) + '</b><span>Driven</span></div></div>';
    if (bests.length > 1) h += '<div class="bars">' + bests.map(b => '<i class="' + (b === mn ? 'pb' : '') + '" style="height:' + Math.round(20 + 80 * (1 - (b - mn) / Math.max(0.001, mx - mn))) + '%"></i>').join('') + '</div>';
    return h + '</div>';
  },

  // VIDEOS: his lap videos from the Vault (/vault/video with Range, so the player seeks); save = the download, share = the iPhone share sheet
  async loadClips() {
    let list = [];
    try { const v = await this.json('/vault/list'); list = (v.moments || []).filter(m => m.video); } catch (e) { }
    // Paddock's own lap videos (recorder.cs) are not Vault moments: they come from the recorder's clip list
    try { const r = await this.json('/vault/recorder'); (r.clipList || []).forEach(c => list.push({ id: c.id, track: c.track, car: c.car, lap: c.lap, lapTime: c.lapTime, created: c.created, keeper: c.keep || c.pb, rec: true })); } catch (e) { }
    this.clips = list.sort((a, b) => (b.ts || b.created || 0) - (a.ts || a.created || 0));
    if (this.page === 'laps' && !this.clip && !this.detail) this.render();
  },
  clipsHtml() {
    if (!this.clips) return this.skeleton([260, 260]);
    if (!this.clips.length) return '<div class="empty">No lap videos</div>';
    return '<div class="clips">' + this.clips.map(m => '<button type="button" class="clip' + (m.rec ? ' nothumb' : '') + '" data-clip-id="' + this.esc(m.id) + '" data-local="1">' + (m.rec ? '' : '<span class="th" style="background-image:url(' + this.esc('/vault/thumb?id=' + encodeURIComponent(m.id)) + ')"></span>') + '<div class="cap"><b>' + this.esc(this.track(m.track || '')) + (m.lapTime ? ' · ' + this.lap(m.lapTime) : '') + '</b><span>' + [this.esc(this.car(m.car || '')), m.lap ? 'Lap ' + m.lap : '', this.esc(this.when(m.ts || m.created)), m.keeper ? 'Kept' : ''].filter(Boolean).join(' · ') + '</span></div>' + (m.rec ? '<i class="pl"></i>' : '') + '</button>').join('') + '</div>';
  },
  openClip(id) {
    const sc = document.getElementById('scroll');
    clearTimeout(this.dbTimer); this.db = null;
    this.listY = this.detail || this.clip ? this.listY : sc.scrollTop;
    this.clip = (this.clips || []).find(m => m.id === id) || { id: id };
    this.enterLaps();
    this.lapSeg = 'videos'; this.skelName = ''; this.render(); sc.scrollTop = 0;
    try { history.pushState({ d: 1 }, ''); } catch (e) { }
    this.shareStart(id);
  },
  clipHtml() {
    const m = this.clip, src = '/vault/video?id=' + encodeURIComponent(m.id), e = x => this.esc(x);
    const name = ('paddock-' + (m.track || 'lap') + '-' + (m.lapTime ? this.lap(m.lapTime) : m.id)).replace(/[^A-Za-z0-9.-]+/g, '-') + '.mp4';
    return '<div class="player"><video controls playsinline preload="metadata" src="' + e(src) + '"></video></div>' +
      '<div class="card"><b class="big2" style="margin-top:0">' + e(m.track || '') + (m.lapTime ? ' · ' + this.lap(m.lapTime) : '') + '</b><div class="sub">' + [e(m.car || ''), m.lap ? 'Lap ' + m.lap : '', e(this.when(m.ts || m.created))].filter(Boolean).join(' · ') + '</div></div>' +
      '<div id="shareBox" class="card"></div>' +
      '<div class="card"><span class="lbl">Original</span><div class="row2"><a class="btn" href="' + e(src) + '" download="' + e(name) + '" data-local="1">SAVE</a>' + (this.canShare() ? '<button type="button" class="btn" data-share="' + e(src) + '" data-name="' + e(name) + '" data-local="1">SHARE</button>' : '') + '</div></div>';
  },
  // the iPhone share sheet exists only on https (and the PC's own address); on plain http Save is the only way
  canShare() { return !!navigator.canShare; },

  // SHARE VIDEO (P2, dash\src\share.cs): the PC burns speed, gear, pedals, lap time, the gap and a map into a copy of the lap; made when he is out of the car.
  shareStart(id) { this.shareFor = id; this.shareSt = null; this.paintShare(); this.sharePoll(); },
  async sharePoll() {
    clearTimeout(this.shareTimer);
    const id = this.shareFor;
    if (!this.clip || this.clip.id !== id || this.page !== 'laps') return;
    try { this.shareSt = await this.json('/share/status?id=' + encodeURIComponent(id)); } catch (e) { if (e.message === 'pair') return; this.shareSt = { state: 'none' }; }
    this.paintShare();
    const s = this.shareSt && this.shareSt.state;
    this.shareTimer = setTimeout(() => this.sharePoll(), s === 'queued' || s === 'making' || s === 'waiting' ? 1500 : 6000);
  },
  paintShare() {
    const box = document.getElementById('shareBox'); if (!box) return;
    const st = this.shareSt || { state: 'none' }, id = this.shareFor, src = '/share/video?id=' + encodeURIComponent(id), e = x => this.esc(x);
    let h = '<span class="lbl">Share video</span>';
    if (st.state === 'done') {
      const nm = e(st.name || 'paddock-share.mp4');
      h += '<b class="h big2">READY TO SHARE</b><div class="sub num">' + this.size(st.size) + '</div>' +
        '<div class="row2"><a class="btn fill" href="' + e(src) + '" download="' + nm + '" data-local="1">SAVE</a>' + (this.canShare() ? '<button type="button" class="btn gold" data-share-send="' + e(src) + '" data-name="' + nm + '" data-local="1">SHARE</button>' : '') + '</div>';
    } else if (st.state === 'queued' || st.state === 'waiting' || st.state === 'making') {
      const pct = Math.max(0, Math.min(100, st.pct || 0));
      h += '<b class="h big2">' + (st.state === 'making' ? 'MAKING ' + pct + ' %' : st.state === 'waiting' ? 'WAITING' : 'IN LINE') + '</b><div class="prog"><i style="width:' + pct + '%"></i></div>' + (st.reason ? '<div class="sub">' + e(st.reason) + '</div>' : '');
    } else {
      h += '<b class="h big2">' + (st.state === 'error' ? 'FAILED' : 'NOT MADE') + '</b>' + (st.state === 'error' && (st.reason || st.error) ? '<div class="sub">' + e(st.reason || st.error) + '</div>' : '') +
        '<button type="button" class="btn fill" style="width:100%;margin-top:12px" data-share-make="' + e(id) + '" data-local="1">' + (st.state === 'error' ? 'TRY AGAIN' : 'MAKE SHARE VIDEO') + '</button>';
    }
    if (box.dataset.h !== h) { box.dataset.h = h; box.innerHTML = h; }
  },
  // SAVE keeps this session's recording for good (S1, dash\src\recorder.cs). Words: SAVE, SAVED, SAVED FULL only.
  async recSave(id, el) {
    this.sent.push('/api/rec/save?id=' + id);
    // GET, through api(): irdash hides every non-GET request from a phone (Phone.Hidden), so the old POST was always answered "not found" and SAVE never worked from the phone
    try {
      const r = await this.api('/api/rec/save?id=' + encodeURIComponent(id));
      let x = null; try { x = await r.json(); } catch (e) { }
      const st = x && x.state;
      if (!r.ok || !st) { this.flash(el, false); this.toast('SAVE FAILED', true); return; }
      if (el) { el.textContent = st === 'SAVED' ? 'SAVED' : st === 'SAVED FULL' ? 'SAVED FULL' : st === 'SAVE FAILED' ? 'SAVE FAILED' : 'SAVE'; if (st === 'SAVED') el.disabled = true; }
      if (this.detail && this.detail.rec && this.detail.rec.id === id) this.detail.rec.saved = st === 'SAVED';
      if (st === 'SAVE FAILED') this.toast('SAVE FAILED', true);
      if (st === 'SESSION') this.toast('NOT NOW · SESSION ON', true);
    } catch (e) { if (e.message !== 'pair') this.toast('PC NOT FOUND', true); }
  },
  async makeShare(id) {
    this.sent.push('/share/make?id=' + id);
    let j = null; try { j = await this.json('/share/make?id=' + encodeURIComponent(id)); } catch (e) { if (e.message === 'pair') return; }
    this.shareSt = j && j.state ? j : { state: 'error', reason: (j && j.error) || 'Failed' };
    this.paintShare(); this.sharePoll();
  },
  async shareSend(src, name) {
    try {
      this.toast('PREPARING');
      const b = await (await this.api(src, 0)).blob();
      const f = new File([b], name, { type: 'video/mp4' });
      if (navigator.canShare && navigator.canShare({ files: [f] })) await navigator.share({ files: [f], title: 'Lap' });
      else { const a = document.createElement('a'); a.href = URL.createObjectURL(b); a.download = name; a.click(); this.toast('IN FILES'); }
    } catch (e) { if (!/abort/i.test(String(e))) this.toast('SHARE FAILED', true); }
  },
  async share(src, name) {
    try {
      this.toast('PREPARING');
      const b = await (await this.api(src, 0)).blob();
      const f = new File([b], name, { type: 'video/mp4' });
      if (navigator.canShare && navigator.canShare({ files: [f] })) await navigator.share({ files: [f], title: 'Lap' });
      else { const a = document.createElement('a'); a.href = URL.createObjectURL(b); a.download = name; a.click(); this.toast('IN FILES'); }
    } catch (e) { if (!/abort/i.test(String(e))) this.toast('SHARE FAILED', true); }
  },

  // ---------- helpers ----------
  esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])); },
  // F2: every number goes through Fmt (../app/lib/format.js, the top screen's own formatter): laps 1:19.549, gaps and losses +0.338 / −0.120
  // in thousandths with the real minus and no unit, one clock. An irdash older than F2 does not let a phone fetch /app/lib/format.js; then
  // the raw value shows (never a second home-made format) until the deploy.
  fmt(name, a, b) { const F = window.Fmt; if (F && F[name]) return F[name](a, b); return a == null || a === '' || (typeof a === 'number' && !isFinite(a)) ? '–' : String(a); },
  none() { return window.Fmt ? window.Fmt.none : '–'; },
  lap(t) { return this.fmt('lap', Number(t)); },             // 1:19.549 (always with minutes); none –
  gap(s) { return this.fmt('gap', Number(s)); },             // +0.338 / −0.120 / 0.000
  secs(s) { return this.fmt('time', Number(s)); },           // 0.612 (a spread, a gap to find: unsigned thousandths)
  dur(s) { return this.fmt('dur', Number(s)); },             // 11 h 23
  size(b) { return this.fmt('size', Number(b)); },           // 85 MB
  inc(n) { return n == null ? this.none() : this.fmt('inc', Number(n)); },   // 3x
  when(ms) { return ms ? this.fmt('whenShort', Number(ms)) : ''; },          // TODAY 21:05 / YESTERDAY 22:50 / WED 12 NOV 09:28 (P5: the top screen's one short form)
  // P5 (findings-pass-5 item 7): a drive the phone offers as LAST SESSION and lists under LAPS: the way HOME's MY DRIVES and RACES count
  // (Fmt.abandoned: a race restart filed last after one lap with no lap time is not one), and a session with a clean lap or a best lap
  counts(s) {
    if (!s || !(s.laps > 0)) return false;
    const race = /race/i.test(String(s.type || '')), F = window.Fmt;
    if (race && F && F.abandoned && F.abandoned({ isRace: true, best: s.best, laps: s.laps })) return false;
    return race || s.best > 0 || s.counted > 0;
  },
  // a list row's kind in one word (copy-lint-offtrack: a row stays within 8 words: short car, kind, date, laps): TEST, AI, QUAL
  kind1(t) { const k = this.kind(t); return ({ 'Test drive': 'TEST', 'AI race': 'AI', 'Qualifying': 'QUAL' })[k] || k; },
  kind(t) { return this.fmt('sessionName', t || ''); },      // Practice / Qualifying / Race / AI race / Test drive
  track(n) { return n ? this.fmt('trackShort', n) : ''; },   // Road Atlanta, Nordschleife (full names on a session's own card)
  car(n) { return n ? this.fmt('carShort', n) : ''; },       // Corvette Z06 GT3.R
  // the one result line, Fmt.result's parts each with its colour: P8 /12 ▲4 3x iR +18
  resultHtml(r) {
    const F = window.Fmt;
    if (!F || !F.result) return '<div class="res"><span class="pos">P' + this.esc(r.finish) + '</span></div>';
    return '<div class="res">' + F.result(r).map(x => '<span class="' + x.k + '">' + this.esc(x.t) + '</span>').join('') + '</div>';
  },

  // for tests: every command the app can send, and the ones a tap could send on the page as drawn now
  allActions() {
    const out = this.KEYS.map(k => ({ c: 'key', a: k[1], label: k[2] }));
    this.VOL.forEach(v => out.push({ c: v[0], a: v[1], label: v[2] }));
    this.REPLAY.forEach(g => g[1].forEach(x => out.push({ c: x[0], a: '', label: x[1] })));
    this.PRESETS.forEach(p => out.push({ c: 'ovpreset', a: p, label: p }));
    out.push({ c: 'ovtoggle', a: 'relative', label: 'overlay' }, { c: 'deltaon', a: '', label: 'Delta bar' }, { c: 'deltaref', a: '', label: 'VS' });
    this.SND_PRESETS.forEach(p => out.push({ c: 'sndpreset', a: p[0], label: p[1] }));
    out.push({ c: 'sndvol', a: 'sim:+10', label: '+' }, { c: 'sndvol', a: 'sim:-10', label: '-' }, { c: 'sndmute', a: 'sim', label: 'Mute' });
    ['mdopen', 'mdclose', 'mdpick', 'mdstar', 'mddamage', 'mdclear', 'mdstart', 'mdcancel', 'mdgetout', 'mdtow'].forEach(c => out.push({ c: c, a: '', label: c }));
    return out;
  },
  visibleActions() { return Array.from(document.querySelectorAll('#main [data-c], #dock [data-c]')).map(b => ({ c: b.dataset.c, a: b.dataset.a || '', disabled: b.disabled, dim: b.classList.contains('dim') })); }
};
PhoneApp.init();
