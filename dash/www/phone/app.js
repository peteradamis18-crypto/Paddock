'use strict';
// Paddock iPhone Companion V2: 4 crisp tabs (PIT WALL, CONTROLS, ROOM & RIG, DEBRIEF).
// Replaces the 30-tile Deck->Room junk drawer with live Pocket Race Engineer, TV Director camera grid,
// live-polled Home Assistant Room/AC/Haptics/Themes/Gallery controls, 60 Hz Physics Coaching,
// Interactive Protest Packet review, and Videos/Shorts.
const PhoneApp = {
  tok: null, asPhone: false, dry: false, mock: null, sent: [], page: 'pitwall',
  st: null, lost: false, snd: null, ov: null, rp: null,
  eng: null, engAns: null, room: null, ac: null, hapt: null,
  coaching: null, protests: null, shorts: null,
  sessions: null, detail: null, clips: null, clip: null,
  busyUntil: 0, again: {}, timer: null, paired: false, pairErr: '', devId: '',
  ctrlSeg: 'keys', debSeg: 'sessions', touchAt: 0, later: false, skelName: '',
  phones: null, phonesOpen: false, listY: 0, polling: false,
  db: null, wasConnected: false, dbWaitUntil: 0,

  KEYS: [
    ['car', 'rig-on', 'HOME', '', 'go'],
    ['car', 'smart', 'DRIVE', '', 'go'],
    ['ses', 'get-out', 'GET OUT', ''],
    ['ses', 'tow', 'RESET CAR', ''],
    ['ses', 'spot-save', 'SAVE SPOT', ''],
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
  VOL: [['sndvol', 'sim:-5', 'VOL −'], ['sndvol', 'sim:+5', 'VOL +'], ['sndmute', 'spotter', 'SPOTTER']],
  GROUPS: { car: 'Start', ses: 'Session', pit: 'Pit', talk: 'Chat', vol: 'Sound', pc: 'PC' },
  GROUP_ORDER: ['car', 'ses', 'pit', 'talk', 'vol', 'pc'],
  REPLAY: [
    ['Play', [['rpplay', 'Play / pause'], ['rpback10', 'Back 10 S'], ['rprew', 'Rewind'], ['rpfast', 'Fast'], ['rpslow', 'Slow mo'], ['rplive', 'Live']]],
    ['Jump', [['rplapprev', '◀ Lap'], ['rplapnext', 'Lap ▶'], ['rpincprev', 'Incident ‹'], ['rpincnext', 'Incident ›'], ['rpmyinc', 'My last inc'], ['rpphoto', 'Photo']]],
    ['Camera', [['rpmycar', 'My car'], ['rpahead', 'Car ahead'], ['rpbehind', 'Car behind'], ['rpleader', 'Leader'], ['rpcamnext', 'Next cam'], ['rphideui', 'Hide UI']]]
  ],
  TV_CAMS: ['Chopper', 'TV1', 'TV2', 'Chase', 'Rear Chase', 'Cockpit'],
  PRESETS: ['race', 'practice', 'quali', 'minimal', 'friends'],
  SND_PRESETS: [['race', 'Race'], ['cruise', 'Cruise'], ['night', 'Night']],
  ICON_NEXT: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9.5 5.5L16 12l-6.5 6.5"/></svg>',
  ICON_BACK: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M14.5 5.5L8 12l6.5 6.5"/></svg>',

  // ---------- start ----------
  async init() {
    const q = new URLSearchParams(location.search), $ = id => document.getElementById(id);
    this.asPhone = q.get('asphone') === '1';
    this.forget();
    // Render the 4 crisp V2 companion tabs cleanly without modifying index.html
    const tabsEl = $('tabs');
    if (tabsEl) {
      tabsEl.innerHTML =
        '<button type="button" data-nav="pitwall" class="on"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 12h4l2.5-6 3 12 2.5-6H20"/></svg><span>Pit Wall</span></button>' +
        '<button type="button" data-nav="controls"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="4" width="7" height="7" rx="1.4"/><rect x="13" y="4" width="7" height="7" rx="1.4"/><rect x="4" y="13" width="7" height="7" rx="1.4"/><rect x="13" y="13" width="7" height="7" rx="1.4"/></svg><span>Controls</span></button>' +
        '<button type="button" data-nav="room"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M18.4 5.6l-1.8 1.8M7.4 16.6l-1.8 1.8"/></svg><span>Room &amp; Rig</span></button>' +
        '<button type="button" data-nav="debrief"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="13.5" r="7.5"/><path d="M12 9.5v4.2l2.6 1.6M9.5 3.5h5"/></svg><span>Debrief</span></button>';
    }
    $('tabs').addEventListener('click', e => { const b = e.target.closest('[data-nav]'); if (b) this.tab(b.dataset.nav); });
    $('main').addEventListener('click', e => this.tap(e));
    $('dock').addEventListener('click', e => this.tap(e));
    document.addEventListener('touchstart', () => { this.touchAt = Date.now(); }, { passive: true });
    const up = () => { this.touchAt = 0; if (this.later) { this.later = false; this.render(); } };
    document.addEventListener('touchend', up, { passive: true });
    document.addEventListener('touchcancel', up, { passive: true });
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') this.poll(); });
    window.addEventListener('popstate', () => this.closeDetail());
    this.fitKeyboard();
    if (q.get('pair')) { await this.pair(q.get('pair')); }
    this.show(this.page);
    this.poll(); setInterval(() => this.poll(), 2000);
  },
  touching() { return this.touchAt > 0 && Date.now() - this.touchAt < 3000; },

  fitKeyboard() {
    const vv = window.visualViewport, app = document.getElementById('app'); if (!vv || !app) return;
    const fit = () => {
      const kb = vv.scale < 1.02 && window.innerHeight - vv.height > 120;
      if (kb) { app.style.height = vv.height + 'px'; app.style.bottom = 'auto'; app.style.transform = 'translateY(' + vv.offsetTop + 'px)'; }
      else { app.style.height = ''; app.style.bottom = ''; app.style.transform = ''; }
    };
    vv.addEventListener('resize', fit); vv.addEventListener('scroll', fit);
  },

  forget() {
    try { localStorage.removeItem('pt'); } catch (e) { }
    const q = new URLSearchParams(location.search);
    if (q.has('t') || q.has('pair')) { try { history.replaceState(null, '', '/phone/' + (this.asPhone ? '?asphone=1' : '')); } catch (e) { } }
  },

  async api(url, ms) {
    const u = url + (this.asPhone ? (url.indexOf('?') >= 0 ? '&' : '?') + 'asphone=1' : '');
    if (this.mock) {
      const v = this.mock(url);
      if (v !== undefined) return { ok: v !== null, status: v === null ? 404 : 200, json: async () => v, blob: async () => new Blob(['x']) };
    }
    const h = { 'X-Paddock': '1' };
    const ac = (ms === 0 || typeof AbortController === 'undefined') ? null : new AbortController();
    const tm = ac ? setTimeout(() => ac.abort(), ms || 10000) : 0;
    let r;
    try { r = await fetch(u, ac ? { cache: 'no-store', headers: h, signal: ac.signal } : { cache: 'no-store', headers: h }); }
    finally { if (tm) clearTimeout(tm); }
    if (r.status === 401) { let j = null; try { j = await r.json(); } catch (e) { } this.needPair(j && j.code); throw new Error('pair'); }
    return r;
  },
  async json(url) { return (await this.api(url)).json(); },

  needPair(code) { if (this.paired !== 'need') { if (this.paired === true || code === 'revoked') this.pairErr = 'FORGOTTEN BY THE PC'; this.paired = 'need'; this.skelName = ''; this.render(); } },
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

  // ---------- 2 s poll ----------
  async poll() {
    if (document.visibilityState !== 'visible' || this.polling) return;
    this.polling = true;
    try {
      try {
        this.st = await this.json('/phone/state');
        this.lost = false;
        if (this.st && this.st.theme) document.documentElement.dataset.theme = this.st.theme;
        if (this.paired !== true) { this.paired = true; this.skelName = ''; this.render(); }
      } catch (e) {
        if (e.message !== 'pair') { this.st = null; this.lost = true; this.paintStrip(); if (this.page === 'pitwall') this.renderPitWall(); }
        return;
      }
      this.paintStrip();
      const conn = !!(this.st && this.st.connected);
      if (conn && this.db) { clearTimeout(this.dbTimer); this.db = null; if (this.page === 'debrief') this.renderDebrief(); }
      if (this.wasConnected && !conn && !this.st.driving) this.startDebrief();
      this.wasConnected = conn;

      const pg = this.page;
      if (pg === 'pitwall') {
        if (conn) { try { this.eng = await this.json('/api/engineer'); } catch (e) { } }
        this.renderPitWall();
      } else if (pg === 'controls') {
        await this.controlsPoll();
      } else if (pg === 'room') {
        await this.roomPoll();
      }
    } finally { this.polling = false; }
  },

  apps() { const a = {}; if (this.st && this.st.health) (this.st.health.apps || []).forEach(x => a[x.id] = x.state); return a; },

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
      this.after(c, a);
      return r.ok;
    } catch (e) { if (e.message !== 'pair') { this.flash(el, false); this.toast('PC NOT FOUND', true); } return false; }
  },
  flash(el, ok) { if (!el) return; el.classList.add(ok ? 'fl-ok' : 'fl-no'); setTimeout(() => el.classList.remove('fl-ok', 'fl-no'), 500); },
  after(c, a) {
    if (c === 'theme' && a) { document.documentElement.dataset.theme = a; if (this.st) this.st.theme = a; if (this.page === 'room') this.renderRoom(); }
    if (c === 'room' && a && this.room && !/^music_/.test(a)) { this.room.scene = a; if (this.page === 'room') this.renderRoom(); }
    if (c === 'haptics' && a) { this.hapt = Object.assign({}, this.hapt || {}, { class: a }); if (this.page === 'room') this.renderRoom(); }
    if (/^(ovpreset|ovtoggle|deltaon|deltaref)$/.test(c)) setTimeout(() => this.loadControls(), 450);
    else if (/^(snd|ac|room|haptics)/.test(c)) { this.polling = false; setTimeout(() => this.poll(), 500); }
    else if (c === 'protest') setTimeout(() => this.loadProtests(), 450);
    else if (c === 'shorts') setTimeout(() => this.loadShorts(), 600);
  },
  toast(msg, bad) {
    const t = document.getElementById('toast'); t.textContent = msg; t.className = bad ? 'bad' : ''; t.hidden = false;
    clearTimeout(this.timer); this.timer = setTimeout(() => t.hidden = true, bad ? 2500 : 3000);
  },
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
    if (d.jumpTab) { this.show(d.jumpTab, d.jumpSeg); return; }
    if (d.askEng) { this.askEngineer(d.askEng, b); return; }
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
    if (d.copyPr) { this.copyProtest(d.copyPr, b); return; }
    if (d.forget) {
      const k = 'forget|' + d.forget, t = Date.now(), prev = this.again[k] || 0;
      if (prev && t - prev < 750) return;
      if (!prev || t - prev > 3000) { this.again[k] = t; this.arm(b); return; }
      this.again[k] = 0; this.disarm(b);
      this.json('/phone/revoke?id=' + encodeURIComponent(d.forget)).then(() => { this.toast('FORGOTTEN'); this.loadPhones(); });
      return;
    }
    if (d.c == null) return;
    const c = d.c, a = d.a || '';
    if (d.x2) {
      const k = c + '|' + a, t = Date.now(), prev = this.again[k] || 0;
      if (prev && t - prev < 750) return;
      if (prev && t - prev <= 3000) { this.again[k] = 0; this.disarm(b); this.send(c, a, b); return; }
      this.again[k] = t; if (c === 'key') this.send(c, a, b); this.arm(b);
      return;
    }
    if (d.busy) this.busyUntil = Date.now() + 20000;
    this.send(c, a, b);
    if (d.busy) this.renderPitWall();
  },

  // ---------- navigation ----------
  show(p, subSeg) {
    if (p === 'home' || p === 'setup') p = 'pitwall';
    else if (p === 'drive') p = 'controls';
    else if (p === 'sound') { p = 'controls'; this.ctrlSeg = 'sound'; }
    else if (p === 'laps') p = 'debrief';
    else if (p === 'clips') { p = 'debrief'; this.debSeg = 'videos'; }
    if (subSeg) {
      if (p === 'controls') this.ctrlSeg = subSeg;
      if (p === 'debrief') this.debSeg = subSeg;
    }
    clearTimeout(this.dbTimer); this.dbTimer = 0; this.dbBusy = false;
    if (this.page === 'debrief' && p !== 'debrief' && this.db && !this.db.data) this.db = null;
    this.page = p; this.detail = null; this.clip = null; this.from = ''; this.skelName = '';
    clearTimeout(this.shareTimer);
    document.querySelectorAll('#tabs button').forEach(b => {
      const on = b.dataset.nav === p;
      b.classList.toggle('on', on);
      if (on) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current');
    });
    document.getElementById('scroll').scrollTop = 0;
    this.render();
    if (p === 'pitwall') { this.loadSessions(); this.loadEngineer(); }
    else if (p === 'controls') this.loadControls();
    else if (p === 'room') this.roomPoll();
    else if (p === 'debrief') { this.loadSessions(); this.loadCoaching(); this.loadProtests(); if (this.debSeg === 'videos') { this.loadClips(); this.loadShorts(); } }
  },

  setSeg(of, v) {
    if (of === 'controls') { this.ctrlSeg = v; this.skelName = ''; this.renderControls(); this.loadControls(); }
    else if (of === 'debrief') {
      this.debSeg = v; this.detail = null; this.clip = null; this.skelName = ''; this.render();
      if (v === 'videos') { this.loadClips(); this.loadShorts(); }
      if (v === 'protests') this.loadProtests();
    }
    document.getElementById('scroll').scrollTop = 0;
  },

  render() {
    document.body.classList.toggle('pairing', this.paired === 'need');
    if (this.paired === 'need') { this.skel('pair' + this.pairErr, this.pairHtml()); this.setDock(''); return; }
    switch (this.page) {
      case 'pitwall': this.renderPitWall(); break;
      case 'controls': this.renderControls(); break;
      case 'room': this.renderRoom(); break;
      case 'debrief': this.renderDebrief(); break;
    }
  },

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
  placeholderBlocks(heights) { return heights.map(h => '<div class="sk" style="height:' + h + 'px"></div>').join(''); },
  seg(of, items, cur) {
    return '<div class="seg" role="group">' + items.map(i =>
      '<button type="button" data-seg="' + i[0] + '" data-of="' + of + '" data-local="1" class="' + (i[0] === cur ? 'on' : '') + '" aria-pressed="' + (i[0] === cur) + '">' + i[1] + '</button>').join('') + '</div>';
  },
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

  // ---------- TAB 1: PIT WALL (Pocket Race Engineer in-car; Showroom + Protests + Last Session out-of-car) ----------
  async loadEngineer() {
    try { this.eng = await this.json('/api/engineer'); if (this.page === 'pitwall') this.renderPitWall(); } catch (e) { }
  },
  async askEngineer(topic, btn) {
    this.flash(btn, true);
    try {
      const r = await this.json('/api/engineer/ask?q=' + encodeURIComponent(topic));
      if (r && r.say) { this.engAns = { topic: (r.topic || topic).toUpperCase(), say: r.say, at: Date.now() }; this.renderPitWall(); }
    } catch (e) { }
    // Also trigger rig TTS speak cleanly
    this.send('engineer', topic, null);
  },

  renderPitWall() {
    if (this.page !== 'pitwall' || this.paired === 'need') return;
    const s = this.st, apps = this.apps(), e = x => this.esc(x);
    this.skel('pitwall', '<div id="hBody"></div>');
    if (!s) {
      this.part('hBody', this.lost ? '<div class="card"><span class="lbl">PC</span><b class="big2">NOT FOUND</b><div class="sub">HOME WI-FI</div></div>' : this.placeholderBlocks([150, 120]));
      this.setDock(''); return;
    }
    const inCar = !!s.onTrack, sess = !!s.connected, eng = this.eng || {};
    let act;
    if (inCar) act = ['tow', 'RESET CAR'];
    else if (sess) act = ['smart', 'DRIVE'];
    else if (apps.ui && apps.ui !== 'ok') act = ['rig-on', 'HOME'];
    else act = ['smart', 'DRIVE'];
    const busy = Date.now() < this.busyUntil;

    let h = '';
    if (sess) {
      const fuelTxt = eng.lapsOfFuel != null ? eng.lapsOfFuel + ' L' + (eng.lapsToGo != null ? ' / ' + eng.lapsToGo : '') : (eng.fuelGal != null ? eng.fuelGal + ' GAL' : this.none());
      const gapTxt = eng.gapAhead != null ? '−' + this.secs(eng.gapAhead) : (eng.gapBehind != null ? '+' + this.secs(eng.gapBehind) : this.none());
      const tempTxt = eng.trackTempF > 0 ? Math.round(eng.trackTempF) + '°F' : this.none();
      h += '<div class="card"><span class="lbl">' + (inCar ? 'POCKET PIT WALL · IN CAR' : s.replay ? 'REPLAY' : 'SESSION') + '</span>' +
        '<b class="big2">' + e(this.track(s.track) || 'iRacing') + '</b>' +
        '<div class="sub">' + [this.car(s.car), s.session, eng.chairClass ? 'SEAT ' + eng.chairClass.toUpperCase() : '', s.pits ? 'PIT' : ''].filter(Boolean).map(e).join(' · ') + '</div>' +
        '<div class="stats">' +
          '<div><b>' + (s.pos > 0 ? 'P' + s.pos : this.none()) + '</b><span>POS · LAP ' + (s.lap || 0) + '</span></div>' +
          '<div><b>' + e(fuelTxt) + '</b><span>FUEL' + (eng.fuelState ? ' · ' + e(eng.fuelState.toUpperCase()) : '') + '</span></div>' +
          '<div><b>' + e(gapTxt) + '</b><span>' + (eng.aheadName ? 'TO ' + e(eng.aheadName) : 'GAP') + '</span></div>' +
          '<div><b>' + e(tempTxt) + '</b><span>TRACK · ' + this.inc(s.inc) + '</span></div>' +
        '</div></div>';

      // Pocket Race Engineer Spoken Briefs + Live Text Answer Card
      h += '<h2>Pocket Race Engineer</h2>';
      if (this.engAns && this.engAns.say) {
        h += '<div class="card eng-card"><span class="lbl">ENGINEER · ' + e(this.engAns.topic) + '</span><div class="eng-say">' + e(this.engAns.say) + '</div></div>';
      }
      h += '<div class="grid">' +
        [['fuel', 'FUEL BRIEF'], ['gaps', 'GAPS & BATTLE'], ['pace', 'PACE & DELTA'], ['status', 'FULL STATUS']].map(x =>
          '<button type="button" class="tile mid go" data-ask-eng="' + x[0] + '"><b>' + x[1] + '</b><span>SPEAK + TEXT</span></button>').join('') +
        '</div>';

      if (inCar) {
        h += '<h2>Pit Service</h2><div class="grid">' + this.keyTiles(['fuel-finish', 'pit-tires', 'pit-fr', 'pit-clear']) + '</div>';
        h += '<h2>Car</h2><div class="grid">' + this.keyTiles(['get-out', 'tow']) + '</div>';
      }
    } else {
      // Out of car: Protest Alert + Showroom Mode + Rig summary + Last session
      const pr = s.protestsReady || 0;
      if (pr > 0) {
        h += '<button type="button" class="row protest-alert" data-jump-tab="debrief" data-jump-seg="protests" data-local="1">' +
          '<div><b>' + pr + ' OFFICIAL PROTEST PACKET' + (pr === 1 ? '' : 'S') + '</b><span>TAP TO REVIEW &amp; COPY</span></div><em>OPEN</em></button>';
      }
      h += '<div class="card"><span class="lbl">PADDOCK COMMAND</span>' +
        '<div class="grid" style="margin-top:10px">' +
          '<button type="button" class="tile go" data-c="room" data-a="showroom"><b>SHOWROOM MODE</b><span>LIGHTS · MUSIC · DEMO</span></button>' +
          '<button type="button" class="tile" data-c="room" data-a="ignition"><b>IGNITION LIGHTS</b><span>THEME SCENE</span></button>' +
        '</div></div>';

      const last = this.sessions && ((this.lastFile && this.sessions.find(x => x.file === this.lastFile)) || this.sessions.filter(x => this.counts(x))[0]);
      if (last) {
        h += '<h2>Last Drive</h2><button type="button" class="row' + (last.pb ? ' pb' : '') + '" data-pick="' + e(last.file) + '" data-local="1">' +
          '<div><b>' + e(this.track(last.track)) + '</b><span>' + e(this.car(last.car)) + ' · ' + e(this.kind1(last.type)) + ' · ' + e(this.when(last.ts)) + '</span></div>' +
          '<em>' + (last.best ? this.lap(last.best) : '') + '</em></button>';
      }

      h += '<h2>Rig Status</h2><div class="card"><div class="sys">' +
        (s.health && s.health.apps || []).map(a => '<div class="' + e(a.state) + '"><i></i><b>' + e(a.name) + '</b><em>' + ({ ok: 'On', live: 'Live', off: 'Off', down: 'Down', stuck: 'Stuck' }[a.state] || e(a.state)) + '</em></div>').join('') +
        '</div></div>';
    }

    this.part('hBody', h);
    this.setDock(this.big('key', act[0], busy ? 'STARTING' : act[1], { cls: busy ? 'busy' : '', busy: !inCar, next: !busy }));
  },

  key(name) { return this.KEYS.find(k => k[1] === name); },
  keyTiles(names) { return names.map(n => this.tile(this.key(n))).join(''); },
  tile(k) {
    if (!k) return '';
    return '<button type="button" class="tile' + (k[4] ? ' ' + k[4] : '') + '" data-c="key" data-a="' + k[1] + '"' + (k[5] ? ' data-x2="1"' : '') + '><b>' + k[2] + '</b>' + (k[3] ? '<span>' + k[3] + '</span>' : '') + (k[5] ? '<i class="x">×2</i>' : '') + '</button>';
  },
  volTiles() { return this.VOL.map(v => '<button type="button" class="tile" data-c="' + v[0] + '" data-a="' + v[1] + '"><b>' + v[2] + '</b></button>').join(''); },

  // ---------- TAB 2: CONTROLS (Deck | Replay + TV Director | Overlays | Sound) ----------
  async loadControls() {
    try { if (this.ctrlSeg === 'overlays') this.ov = await this.json('/overlays'); } catch (e) { }
    try { if (this.ctrlSeg === 'replay') this.rp = await this.json('/replay'); } catch (e) { }
    try { if (this.ctrlSeg === 'sound') this.snd = await this.json('/sound'); } catch (e) { }
    if (this.page === 'controls') this.renderControls();
  },
  async controlsPoll() {
    if (this.ctrlSeg === 'replay') { try { const j = await this.json('/replay'); if (JSON.stringify(j) !== JSON.stringify(this.rp)) { this.rp = j; this.renderControls(); } } catch (e) { } }
    else if (this.ctrlSeg === 'overlays') { try { const j = await this.json('/overlays'); if (JSON.stringify(j) !== JSON.stringify(this.ov)) { this.ov = j; this.renderControls(); } } catch (e) { } }
    else if (this.ctrlSeg === 'sound') { try { const j = await this.json('/sound'); if (JSON.stringify(j) !== JSON.stringify(this.snd)) { this.snd = j; this.renderControls(); } } catch (e) { } }
  },
  renderControls() {
    if (this.page !== 'controls' || this.paired === 'need') return;
    const onTrack = !!(this.st || {}).onTrack;
    this.skel('controls', '<div id="cSeg"></div><div id="cBody"></div>');
    this.part('cSeg', this.seg('controls', [['keys', 'Deck'], ['replay', 'Replay'], ['overlays', 'Overlays'], ['sound', 'Sound']], this.ctrlSeg));
    const html = this.ctrlSeg === 'replay' ? this.replayHtml(onTrack)
      : this.ctrlSeg === 'overlays' ? this.overlaysHtml()
      : this.ctrlSeg === 'sound' ? this.soundHtml()
      : this.keysHtml(onTrack);
    this.part('cBody', html);
    this.setDock('');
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
    const dim = !!((r && r.driving) || onTrack);
    let h = '<h2>TV Director Cameras</h2>' +
      '<div class="grid" style="margin-bottom:10px">' +
        '<button type="button" class="tile mid go' + (dim ? ' dim' : '') + '" data-c="tvdir" data-a="shoot"' + (dim ? ' disabled' : '') + '><b>4-ANGLE SHOOT</b><span>AUTO BROADCAST</span></button>' +
        '<button type="button" class="tile mid stop' + (dim ? ' dim' : '') + '" data-c="tvdir" data-a="stop"' + (dim ? ' disabled' : '') + '><b>STOP DIRECTOR</b><span>HOLD CAMERA</span></button>' +
      '</div>' +
      '<div class="grid three">' + this.TV_CAMS.map(cam =>
        '<button type="button" class="tile mid' + (dim ? ' dim' : '') + '" data-c="tvdir" data-a="cam:' + this.esc(cam) + '"' + (dim ? ' disabled' : '') + '><b>' + this.esc(cam) + '</b></button>').join('') + '</div>';
    if (!r) return h + this.placeholderBlocks([64, 64]);
    if (!r.ready) return h + '<div class="empty">No active replay</div>';
    this.REPLAY.forEach((grp, i) => {
      h += '<h2>' + grp[0] + (i === 0 && !dim && r.mode ? ' <small>' + this.esc(r.mode) + '</small>' : '') + '</h2><div class="grid">' +
        grp[1].map(x => '<button type="button" class="tile mid' + (dim ? ' dim' : '') + '" data-c="' + x[0] + '"' + (dim ? ' disabled' : '') + '><b>' + x[1] + '</b></button>').join('') + '</div>';
    });
    return h;
  },
  overlaysHtml() {
    const o = this.ov;
    if (!o) return this.placeholderBlocks([64, 64, 64]);
    if (!o.widgets) return '<div class="empty">No overlays</div>';
    const on = x => x ? 'On' : 'Off';
    const hit = Array.isArray(o.presets) ? o.presets.find(p => p && p.match) : null;
    const curPre = (hit && hit.id) ? String(hit.id).toLowerCase() : (o.preset ? String(o.preset).toLowerCase() : '');
    let h = '<h2>Preset</h2><div class="grid">' + this.PRESETS.map(p => '<button type="button" class="tile mid' + (curPre === p ? ' on' : '') + '" data-c="ovpreset" data-a="' + p + '"><b>' + p + '</b></button>').join('') + '</div>';
    h += '<h2>Widgets</h2><div class="grid">' + o.widgets.map(w => '<button type="button" class="tile' + (w.on ? ' on' : '') + '" data-c="ovtoggle" data-a="' + this.esc(w.id) + '"><b>' + this.esc(w.name) + '</b><span>' + on(w.on) + '</span></button>').join('') +
      '<button type="button" class="tile' + (o.delta && o.delta.on ? ' on' : '') + '" data-c="deltaon"><b>Delta bar</b><span>' + on(o.delta && o.delta.on) + '</span></button>' +
      '<button type="button" class="tile" data-c="deltaref"><b>VS</b><span>' + this.esc(o.delta && o.delta.ref ? o.delta.ref : 'Next') + '</span></button></div>';
    return h;
  },
  soundHtml() {
    const s = this.snd;
    if (!s) return this.placeholderBlocks([64, 100, 100]);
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

  // ---------- TAB 3: ROOM & RIG (Live polled /api/room, /ac, /api/audit haptics, Themes, Gallery) ----------
  async roomPoll() {
    try { this.room = await this.json('/api/room'); } catch (e) { }
    try { this.ac = await this.json('/ac'); } catch (e) { }
    try { const au = await this.json('/api/audit'); if (au && au.haptics) this.hapt = au.haptics; } catch (e) { }
    if (this.page === 'room') this.renderRoom();
  },
  acPreset(a) {
    if (!a || !a.on || a.mode !== 2) return '';
    const f = typeof a.target_f === 'number' && isFinite(a.target_f) ? a.target_f
      : (typeof a.target_c === 'number' && isFinite(a.target_c) ? a.target_c * 9 / 5 + 32 : NaN);
    if (!isFinite(f)) return '';
    if (Math.abs(f - 64.4) <= 1.5 && a.fan === 80) return 'max';
    if (Math.abs(f - 72.5) <= 1.5 && a.fan === 102) return 'comfort';
    if (Math.abs(f - 72.5) <= 1.5 && a.fan === 40) return 'quiet';
    return '';
  },
  renderRoom() {
    if (this.page !== 'room' || this.paired === 'need') return;
    const onTrack = !!(this.st || {}).onTrack, rm = this.room || {}, sc = (rm.scene || '').toLowerCase();
    const ac = this.ac || {}, pre = this.acPreset(ac), curTheme = ((this.st && this.st.theme) || 'atelier').toLowerCase();
    const curChair = ((this.hapt && this.hapt.class) || 'gt').toLowerCase(), e = x => this.esc(x);
    this.skel('room', '<div id="rBody"></div>');

    const lights = [['showroom', 'Showroom'], ['race', 'Race'], ['ignition', 'Ignition'], ['bright', 'Bright'], ['dim', 'Dim'], ['off', 'Off']];
    const music = [['music_toggle', 'Play / Pause'], ['music_next', 'Next Track'], ['music_vol_down', 'Vol −'], ['music_vol_up', 'Vol +']];
    const chair = [['gt', 'GT'], ['tcr', 'TCR'], ['formula', 'Formula'], ['oval', 'Oval']];
    const themes = [['atelier', 'Atelier'], ['silverstone', 'Silverstone'], ['chrono', 'Chrono'], ['monza', 'Monza']];

    let h = '<h2>Office Lights' + (sc ? ' <small>' + e(sc.toUpperCase()) + '</small>' : '') + '</h2><div class="grid three">' +
      lights.map(l => '<button type="button" class="tile mid' + (sc === l[0] ? ' on' : '') + (l[0] === 'showroom' && onTrack ? ' dim' : '') + '" data-c="room" data-a="' + l[0] + '"' + (l[0] === 'showroom' && onTrack ? ' disabled' : '') + '><b>' + l[1] + '</b></button>').join('') + '</div>';

    h += '<h2>HomePod Music</h2><div class="grid">' +
      music.map(m => '<button type="button" class="tile mid" data-c="room" data-a="' + m[0] + '"><b>' + m[1] + '</b></button>').join('') + '</div>';

    h += '<h2>Room AC' + (ac.connected && ac.room_f ? ' <small>ROOM ' + ac.room_f + '°F</small>' : '') + '</h2>';
    if (ac.connected) {
      h += '<div class="card"><div class="ac-bar">' +
        '<button type="button" class="btn" data-c="actemp" data-a="-1">−</button>' +
        '<div class="ac-mid"><b>' + (ac.target_f ? ac.target_f + '°F' : '–') + '</b><span>' + (ac.on ? 'ON' : 'OFF') + (ac.auto ? ' · AUTO' : '') + '</span></div>' +
        '<button type="button" class="btn" data-c="actemp" data-a="+1">+</button></div>' +
        '<div class="grid" style="margin-top:10px">' +
          '<button type="button" class="tile mid' + (ac.on ? ' on' : '') + '" data-c="acpower"><b>POWER</b></button>' +
          '<button type="button" class="tile mid' + (ac.auto ? ' on' : '') + '" data-c="acauto"><b>AUTO-COOL</b></button>' +
          '<button type="button" class="tile mid' + (pre === 'max' ? ' on' : '') + '" data-c="acpreset" data-a="max"><b>MAX COOL</b></button>' +
          '<button type="button" class="tile mid' + (pre === 'comfort' ? ' on' : '') + '" data-c="acpreset" data-a="comfort"><b>COMFORT</b></button>' +
        '</div></div>';
    } else {
      h += '<div class="grid">' +
        '<button type="button" class="tile mid" data-c="acpreset" data-a="max"><b>MAX COOL</b><span>64°F HIGH</span></button>' +
        '<button type="button" class="tile mid" data-c="acpower"><b>AC POWER</b><span>TOGGLE</span></button></div>';
    }

    h += '<h2>Seat Haptics <small>' + e(curChair.toUpperCase()) + '</small></h2><div class="grid">' +
      chair.map(c => '<button type="button" class="tile mid' + (curChair === c[0] ? ' on' : '') + '" data-c="haptics" data-a="' + c[0] + '"><b>' + c[1] + '</b></button>').join('') + '</div>';

    h += '<h2>Theme</h2><div class="grid">' +
      themes.map(t => '<button type="button" class="tile mid' + (curTheme === t[0] ? ' on' : '') + '" data-c="theme" data-a="' + t[0] + '"><b>' + t[1] + '</b></button>').join('') + '</div>';

    h += '<h2>Side Gallery</h2><div class="grid">' +
      '<button type="button" class="tile mid" data-c="galon"><b>GALLERY ON</b></button>' +
      '<button type="button" class="tile mid" data-c="galoff"><b>GALLERY OFF</b></button>' +
      '<button type="button" class="tile mid" data-c="galnext"><b>NEXT PAIR</b></button>' +
      '<button type="button" class="tile mid' + (onTrack ? ' dim' : '') + '" data-c="galfetch" data-a="run"' + (onTrack ? ' disabled' : '') + '><b>REFRESH PHOTOS</b></button></div>';

    const n = this.st && this.st.phone && this.st.phone.paired != null ? this.st.phone.paired : '';
    h += '<button type="button" class="row phones" data-phones="1" data-local="1"><div><b>PAIRED PHONES</b></div><em>' + (this.phonesOpen ? 'HIDE' : n) + '</em></button>';
    if (this.phonesOpen) {
      h += '<div class="list" style="margin-top:8px">' + (this.phones
        ? this.phones.map(x => '<button type="button" class="row" data-forget="' + e(x.id) + '" data-local="1"><div><b>' + e(x.name) + '</b><span>' + e(x.since) + ' · ' + e(String(x.seen).replace(/^\w+ now$/, 'now')) + '</span></div><em class="arm">FORGET</em></button>').join('')
        : this.placeholderBlocks([64])) + '</div>';
    }
    this.part('rBody', h);
    this.setDock('');
  },
  async togglePhones() { this.phonesOpen = !this.phonesOpen; if (this.phonesOpen) { this.phones = null; this.renderRoom(); await this.loadPhones(); } else this.renderRoom(); },
  async loadPhones() { try { const d = await this.json('/phone/devices'); this.phones = d.devices || []; } catch (e) { this.phones = []; } if (this.page === 'room') this.renderRoom(); },

  // ---------- TAB 4: DEBRIEF (Sessions + 60 Hz Physics Coach + Interactive Protests + Videos/Shorts) ----------
  async loadSessions() {
    if (!this.sessions || Date.now() - this.sessionsAt > 60000) {
      try { const sj = await this.json('/sessions'); this.sessions = sj.sessions || []; this.lastFile = sj.last || ''; this.sessionsAt = Date.now(); } catch (e) { if (!this.sessions) this.sessions = []; this.sessionsAt = 0; }
    }
    if (this.page === 'debrief' || this.page === 'pitwall') this.render();
  },
  async loadCoaching() {
    try { this.coaching = await this.json('/api/coaching'); if (this.page === 'debrief') this.renderDebrief(); } catch (e) { }
  },
  async loadProtests() {
    try { this.protests = await this.json('/api/protests'); if (this.page === 'debrief') this.renderDebrief(); } catch (e) { }
  },
  async loadShorts() {
    try { this.shorts = await this.json('/api/shorts'); if (this.page === 'debrief') this.renderDebrief(); } catch (e) { }
  },
  copyProtest(id, btn) {
    const pk = ((this.protests && this.protests.packets) || []).find(x => x.id === id);
    if (!pk || !pk.description) return;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(pk.description).then(() => { this.flash(btn, true); this.toast('PROTEST TEXT COPIED'); }, () => this.toast('COPY BLOCKED', true));
    } else { this.toast('USE OPEN ON PC', true); }
  },

  renderDebrief() {
    if (this.detail) { this.skel('deb-detail', '<div id="lBody"></div>'); this.part('lBody', this.detailHtml()); this.setDock(this.backDock(this.from ? 'Pit Wall' : 'Sessions')); return; }
    if (this.clip) { this.skel('deb-clip', '<div id="lBody"></div>'); this.part('lBody', this.clipHtml()); this.setDock(this.backDock('Videos')); this.paintShare(); return; }
    if (this.db && this.db.loading && !this.db.data && !this.db.failed && !this.dbBusy && !this.dbTimer) this.loadDebrief();
    if (this.db) { this.skel('deb-mirror', '<div id="lBody"></div>'); this.part('lBody', this.debriefHtml()); this.setDock(this.backDock('Sessions')); return; }
    const prN = (this.protests && this.protests.readyCount) || (this.st && this.st.protestsReady) || 0;
    this.skel('debrief', '<div id="lSeg"></div><div id="lBody"></div>');
    this.part('lSeg', this.seg('debrief', [['sessions', 'Sessions'], ['protests', prN > 0 ? 'Protests (' + prN + ')' : 'Protests'], ['videos', 'Videos']], this.debSeg));
    const body = this.debSeg === 'protests' ? this.protestsHtml()
      : this.debSeg === 'videos' ? this.clipsHtml()
      : this.coachingCardHtml() + this.sessionsHtml();
    this.part('lBody', body);
    this.setDock('');
  },

  coachingCardHtml() {
    const c = this.coaching, e = x => this.esc(x);
    if (!c || !c.available) return '';
    const isNum = v => typeof v === 'number' && isFinite(v);
    const disc = String(c.discipline || '').toLowerCase();
    const isOval = disc === 'oval' || disc === 'dirt_oval' ||
      (!disc && /oval|speedway|talladega|martinsville|bristol|richmond|lanier|usa international|south boston|thompson|oswego|concord|myrtle|five flags|lakeland/i.test(String(c.track || '')));
    const stats = [];
    if (isOval) {
      const rfPsi = isNum(c.rfPressGainPsi) ? c.rfPressGainPsi : isNum(c.rfBuildPsi) ? c.rfBuildPsi : null;
      const fallOff = isNum(c.falloffPer10LapsSec) ? c.falloffPer10LapsSec : isNum(c.stintFallOff) ? c.stintFallOff : null;
      const sigma = isNum(c.paceSigmaSec) ? c.paceSigmaSec : isNum(c.paceSigma) ? c.paceSigma : null;
      if (isNum(c.peakG) && c.peakG > 0) stats.push({ k: 'PEAK G', v: c.peakG.toFixed(2) + 'G', cls: '' });
      if (rfPsi != null) stats.push({ k: 'RF BUILD', v: (rfPsi >= 0 ? '+' : '') + rfPsi.toFixed(1) + ' PSI', cls: '' });
      if (fallOff != null) stats.push({ k: 'FALL-OFF', v: (fallOff >= 0 ? '+' : '') + fallOff.toFixed(2) + 'S', cls: fallOff >= 0.4 ? 'loss' : '' });
      if (sigma != null) stats.push({ k: 'PACE σ', v: sigma.toFixed(2) + 'S', cls: '' });
      if (!stats.length) stats.push({ k: 'FULL THR', v: Math.round(c.fullThrottlePct || 0) + '%', cls: '' });
    } else {
      if (isNum(c.gripUtilPct) && c.gripUtilPct > 0) stats.push({ k: 'GRIP UTIL', v: Math.round(c.gripUtilPct) + '%', cls: '' });
      if (isNum(c.peakG) && c.peakG > 0) stats.push({ k: 'PEAK G', v: c.peakG.toFixed(2) + 'G', cls: '' });
      stats.push({ k: 'TRAIL ARC', v: Math.round(c.trailBrakePct || 0) + '%', cls: '' });
      stats.push({ k: 'COASTING', v: Number(c.coastPct || 0).toFixed(1) + '%', cls: (c.coastPct || 0) >= 14 ? 'loss' : '' });
      const hasAbs = c.hasAbsSystem === true || (c.hasAbsSystem !== false && (c.absDial != null || (c.absActivePct || 0) > 0));
      if (hasAbs && stats.length < 4) stats.push({ k: 'ABS ACTIVE', v: Math.round(c.absActivePct || 0) + '%', cls: (c.absActivePct || 0) >= 30 ? 'loss' : '' });
      if (isNum(c.exitCatches) && c.exitCatches >= 3 && stats.length < 4) stats.push({ k: 'EXIT CATCHES', v: String(c.exitCatches), cls: 'loss' });
    }
    const dials = [];
    if (c.tc1 != null) dials.push('TC1 ' + c.tc1);
    if (c.tc2 != null) dials.push('TC2 ' + c.tc2);
    if (c.hasAbsSystem !== false && c.absDial != null) dials.push('ABS ' + c.absDial);
    if (c.brakeBias != null) dials.push('BB ' + c.brakeBias + '%');
    // Deduplicate coaching tips against headline and each other
    const hlNorm = String(c.headline || '').trim().toLowerCase();
    const seenTips = new Set(hlNorm ? [hlNorm] : []);
    const tips = [c.tcAdvice, c.brakeAdvice, c.coastAdvice].filter(t => {
      const s = String(t || '').trim();
      if (!s) return false;
      const k = s.toLowerCase();
      if (seenTips.has(k)) return false;
      seenTips.add(k);
      return true;
    });
    return '<div class="card coach-card">' +
      '<span class="lbl">' + (isOval ? 'OVAL STINT TELEMETRY' : 'SESSION TELEMETRY') + (c.track ? ' · ' + e(this.track(c.track)) : '') + '</span>' +
      (c.headline ? '<div class="coach-hl">' + e(c.headline) + '</div>' : '') +
      '<div class="stats">' +
        stats.slice(0, 4).map(st => '<div><b' + (st.cls ? ' class="' + st.cls + '"' : '') + '>' + e(st.v) + '</b><span>' + e(st.k) + '</span></div>').join('') +
      '</div>' +
      (dials.length ? '<div class="sub">' + e(dials.join(' · ')) + '</div>' : '') +
      (tips.length ? '<div class="coach-tips">' + tips.map(t => '<div>' + e(t) + '</div>').join('') + '</div>' : '') +
      '</div>';
  },

  protestsHtml() {
    const p = this.protests, e = x => this.esc(x);
    if (!p) return this.placeholderBlocks([140, 140]);
    const list = (p.packets || []).filter(x => x && x.status === 'ready');
    if (!list.length) return '<div class="empty">No pending protest packets</div>';
    return list.map(pk => {
      const sus = pk.suspect;
      const who = sus ? ('#' + sus.carNum + ' ' + sus.userName + (sus.userId ? ' (ID ' + sus.userId + ')' : '')) : 'VERIFY IN REPLAY';
      return '<div class="card protest-card">' +
        '<span class="lbl">OFFICIAL PROTEST · +' + (pk.incidentPoints || 4) + 'X</span>' +
        '<b class="big2">' + e(who) + '</b>' +
        '<div class="sub">' + e(this.track(pk.track || '')) + ' · LAP ' + (pk.lap || 0) + ' · ' + e(pk.sessionTimeFmt || '') + (pk.subSessionId ? ' · SUB #' + e(pk.subSessionId) : '') + '</div>' +
        (pk.description ? '<pre class="pr-desc">' + e(pk.description.slice(0, 420)) + '</pre>' : '') +
        '<div class="row3">' +
          '<button type="button" class="btn gold" data-copy-pr="' + e(pk.id) + '" data-local="1">COPY</button>' +
          '<button type="button" class="btn" data-c="protest" data-a="open:' + e(pk.id) + '">PC FOLDER</button>' +
          '<button type="button" class="btn" data-c="protest" data-a="dismiss:' + e(pk.id) + '" data-x2="1"><b class="arm">DISMISS</b></button>' +
        '</div></div>';
    }).join('');
  },

  // ---------- post-session debrief mirror ----------
  startDebrief() {
    if (this.db) return;
    this.detail = null; this.clip = null; this.from = '';
    this.db = { loading: true }; this.dbWaitUntil = Date.now() + 60000;
    this.enterDebrief(); this.skelName = ''; this.render();
    this.loadDebrief();
  },
  async loadDebrief() {
    const d = this.db; if (!d) return;
    this.dbTimer = 0; this.dbBusy = true;
    try {
      if (!this.sessions || Date.now() - this.sessionsAt > 8000) { const sj = await this.json('/sessions'); this.sessions = sj.sessions || []; this.lastFile = sj.last || ''; this.sessionsAt = Date.now(); }
      const newest = (this.lastFile && (this.sessions || []).find(s => s.file === this.lastFile)) || (this.sessions || []).filter(s => this.counts(s))[0];
      if (newest) {
        const j = await this.json('/debrief?id=' + encodeURIComponent(newest.file));
        if (j && j.ok) {
          d.data = j; d.file = newest.file; d.loading = false;
          try { const rv = await this.json('/api/review?id=' + encodeURIComponent(newest.file)); d.rv = rv && rv.state === 'ready' && rv.race ? rv : null; } catch (e) { if (e.message === 'pair') { this.dbBusy = false; return; } d.rv = null; }
          try { this.coaching = await this.json('/api/coaching'); } catch (e) { }
          this.dbBusy = false;
          if (this.db === d && this.page === 'debrief') this.render();
          return;
        }
      }
    } catch (e) { if (e.message === 'pair') { this.dbBusy = false; return; } }
    this.dbBusy = false;
    if (this.db === d && Date.now() < this.dbWaitUntil) this.dbTimer = setTimeout(() => this.loadDebrief(), 3000);
    else if (this.db === d && !d.data && !d.retried) { d.retried = true; this.dbTimer = setTimeout(() => this.loadDebrief(), 5000); }
    else if (this.db === d && !d.data) { d.loading = false; d.failed = true; if (this.page === 'debrief') this.render(); }
  },
  dbRow(k, v, cls) { return '<div class="row static"><div><b>' + this.esc(k) + '</b></div><em class="' + (cls || '') + '">' + this.esc(v) + '</em></div>'; },
  debriefHtml() {
    const d = this.db; if (!d) return '';
    if (d.failed) return '<div class="empty">Not ready</div>';
    if (d.loading || !d.data) return this.placeholderBlocks([120, 220, 180]);
    const j = d.data, m = j.meta || {}, e = x => this.esc(x);
    const tn = String(m.track || m.trackName || ''), cfgIn = m.config && tn.toLowerCase().indexOf(String(m.config).toLowerCase()) < 0;
    let h = '<div class="card"><span class="lbl">' + e(this.kind(m.type)) + '</span><b class="big2">' + e(tn) + (cfgIn ? ' · ' + e(m.config) : '') + '</b><div class="sub">' + e(this.when(m.startMs)) + '</div></div>';
    h += this.coachingCardHtml();
    if (j.race && j.result && j.result.finishPosition > 0) {
      const r = j.result;
      h += '<div class="card"><span class="lbl">Result</span>' + this.resultHtml({ finish: r.finishPosition, field: r.fieldSize || r.field, start: r.startPosition, inc: r.incidents, incLimit: r.incLimit, official: r.official, sof: r.sof, ir: r.iratingChange }) + '</div>';
    }
    const cs = j.corners || [];
    if (cs.length) h += '<div class="card"><span class="lbl">Where time went</span><div class="list" style="margin-top:6px">' + cs.map(c => this.dbRow(c.label || ('T' + c.n), typeof c.loss === 'number' ? this.gap(c.loss) : '', typeof c.loss === 'number' ? (c.loss > 0 ? 'loss' : c.loss < 0 ? 'gain' : '') : '')).join('') + '</div></div>';
    return h + this.debriefBar(j, d);
  },
  debriefBar(j, d) {
    const b = j.bar || {}, id = j.id || d.file || '', e = x => this.esc(x);
    const canSave = !!b.recId, canShare = !!b.shareId;
    if (!canSave && !canShare) return '';
    return '<div class="card"><div class="row2">' +
      (canSave ? '<button type="button" class="btn" data-db="save" data-dbid="' + e(id) + '" data-local="1">' + (b.saved ? 'SAVED' : 'SAVE') + '</button>' : '') +
      (canShare ? '<button type="button" class="btn" data-db="share" data-dbid="' + e(id) + '" data-local="1">SHARE</button>' : '') + '</div></div>';
  },
  async dbAct(what, id, el) {
    const bar = (this.db && this.db.data && this.db.data.bar) || {};
    if (what === 'save' && bar.recId) { await this.recSave(bar.recId, el); return true; }
    const go = what === 'share' && bar.shareId ? '/share/make?id=' + encodeURIComponent(bar.shareId) + '&ref=&stripe=0' : '/api/do?c=db-' + what + '&a=' + encodeURIComponent(id);
    this.sent.push(go); this.flash(el, true);
    if (this.dry) return true;
    try { const r = await this.api(go); if (!r.ok) { this.flash(el, false); this.toast('NOT NOW', true); return false; } this.toast(what === 'share' ? 'QUEUED' : 'SAVED'); return true; }
    catch (e) { if (e.message !== 'pair') { this.flash(el, false); this.toast('PC NOT FOUND', true); } return false; }
  },

  sessionsHtml() {
    if (!this.sessions) return this.placeholderBlocks([68, 68, 68, 68]);
    const l = this.sessions.filter(s => this.counts(s)).slice(0, 25), e = x => this.esc(x);
    if (!l.length) return '<div class="empty">No sessions</div>';
    return '<div class="list">' + l.map(s => '<button type="button" class="row' + (s.pb ? ' pb' : '') + '" data-pick="' + e(s.file) + '" data-local="1"><div><b>' + e(this.track(s.track)) + '</b><span>' + e(this.car(s.car)) + ' · ' + e(this.kind1(s.type)) + ' · ' + e(this.when(s.ts)) + ' · ' + s.laps + '&nbsp;' + (s.laps === 1 ? 'LAP' : 'LAPS') + '</span></div><em>' + (s.best ? this.lap(s.best) : '') + '</em></button>').join('') + '</div>';
  },
  async openDetail(file) {
    const sc = document.getElementById('scroll');
    clearTimeout(this.dbTimer); this.db = null;
    this.listY = this.detail || this.clip ? this.listY : sc.scrollTop;
    const d = this.detail = { file: file, loading: true };
    this.enterDebrief();
    this.skelName = ''; this.render(); sc.scrollTop = 0;
    try { history.pushState({ d: 1 }, ''); } catch (e) { }
    try { d.s = await this.json('/analysis/session?id=' + encodeURIComponent(file)); } catch (e) { d.err = 'No data'; }
    d.loading = false; if (this.detail === d) this.render();
    try { const r = await this.api('/analysis/race?id=' + encodeURIComponent(file)); if (r.ok) d.race = await r.json(); } catch (e) { }
    try {
      const rf = await this.json('/api/rec/for?id=' + encodeURIComponent(file));
      d.rec = rf && rf.ok && rf.id ? { id: rf.id, saved: !!rf.saved, state: rf.state } : null;
    } catch (e) { }
    if (this.detail === d) this.render();
  },
  enterDebrief() {
    if (this.page !== 'debrief') this.from = this.page;
    if (this.page !== 'debrief') { this.page = 'debrief'; document.querySelectorAll('#tabs button').forEach(b => b.classList.toggle('on', b.dataset.nav === 'debrief')); }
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
    if (d.loading) return this.placeholderBlocks([180, 260]);
    if (!s) return '<div class="empty">' + e(d.err || 'No data') + '</div>';
    let h = '<div class="card"><span class="lbl">' + e(this.kind(s.type)) + '</span><b class="big2">' + e(s.track) + '</b><div class="sub">' + e(s.car) + ' · ' + e(this.when(s.startMs)) + '</div>' +
      '<div class="stats"><div><b>' + this.lap(s.best && s.best.time) + '</b><span>Best</span></div><div><b>' + (s.validLaps || 0) + '</b><span>Valid laps</span></div><div><b>' + this.secs(s.consistency && s.consistency.sd) + '</b><span>Spread</span></div><div><b>' + this.lap(s.prev && s.prev.time) + '</b><span>PB before</span></div></div></div>';
    const best = s.best ? s.best.time : 0;
    h += '<div class="card"><span class="lbl">Laps</span><div style="margin-top:6px">' + (s.laps || []).map(l => '<div class="lap' + (s.best && l.n === s.best.lap ? ' best' : '') + (l.valid === false ? ' bad' : '') + '"><span class="n">' + l.n + '</span><span class="t">' + this.lap(l.time) + (l.flag || l.valid === false ? '<i>' + e(l.flag || 'Invalid') + '</i>' : '') + '</span><span class="d">' + (best && l.valid !== false && l.time > best ? this.gap(l.time - best) : '') + '</span></div>').join('') + '</div></div>';
    if (s.notes && s.notes.length) h += '<div class="card"><span class="lbl">Where time went</span><div class="where" style="margin-top:8px">' + s.notes.map(n => '<div><div class="a"><b>' + e(n.label) + '</b><em class="' + (n.dTime > 0 ? 'loss' : n.dTime < 0 ? 'gain' : '') + '">' + (n.dTime != null ? this.gap(n.dTime) : '') + '</em></div></div>').join('') + '</div></div>';
    if (d.rec) h += '<div class="card"><span class="lbl">Recording</span><button type="button" class="btn fill" style="width:100%"' + (d.rec.saved ? ' disabled' : '') + ' data-recsave="' + e(d.rec.id) + '" data-local="1">' + (d.rec.saved ? 'SAVED' : 'SAVE') + '</button></div>';
    return h;
  },

  // ---------- VIDEOS & 9:16 SHORTS ----------
  async loadClips() {
    let list = [];
    try { const v = await this.json('/vault/list'); list = (v.moments || []).filter(m => m.video); } catch (e) { }
    try { const r = await this.json('/vault/recorder'); (r.clipList || []).forEach(c => list.push({ id: c.id, track: c.track, car: c.car, lap: c.lap, lapTime: c.lapTime, created: c.created, keeper: c.keep || c.pb, rec: true })); } catch (e) { }
    this.clips = list.sort((a, b) => (b.ts || b.created || 0) - (a.ts || a.created || 0));
    if (this.page === 'debrief' && !this.clip && !this.detail) this.render();
  },
  clipsHtml() {
    let h = '';
    const sh = this.shorts, e = x => this.esc(x);
    if (sh && (sh.busy || (sh.items && sh.items.length))) {
      h += '<div class="card"><span class="lbl">9:16 VERTICAL SHORTS STUDIO</span>' +
        (sh.busy ? '<div class="sub">RENDERING: ' + e(sh.current || '') + '</div>' : '') +
        '<div class="list">' + (sh.items || []).slice(0, 5).map(it =>
          '<div class="row static"><div><b>' + e(this.track(it.track || it.id || '')) + '</b><span>' + (it.hasShort ? '9:16 READY' : 'NOT RENDERED') + (it.hasLlc ? ' · .LLC READY' : '') + '</span></div>' +
          '<button type="button" class="btn" data-c="shorts" data-a="render:' + e(it.id) + '"' + (sh.busy ? ' disabled' : '') + '>9:16</button></div>').join('') +
        '</div></div>';
    }
    if (!this.clips) return h + this.placeholderBlocks([220, 220]);
    if (!this.clips.length) return h + '<div class="empty">No lap videos</div>';
    return h + '<div class="clips">' + this.clips.map(m => '<button type="button" class="clip' + (m.rec ? ' nothumb' : '') + '" data-clip-id="' + e(m.id) + '" data-local="1">' + (m.rec ? '' : '<span class="th" style="background-image:url(' + e('/vault/thumb?id=' + encodeURIComponent(m.id)) + ')"></span>') + '<div class="cap"><b>' + e(this.track(m.track || '')) + (m.lapTime ? ' · ' + this.lap(m.lapTime) : '') + '</b><span>' + [e(this.car(m.car || '')), m.lap ? 'Lap ' + m.lap : '', e(this.when(m.ts || m.created)), m.keeper ? 'Kept' : ''].filter(Boolean).join(' · ') + '</span></div>' + (m.rec ? '<i class="pl"></i>' : '') + '</button>').join('') + '</div>';
  },
  openClip(id) {
    const sc = document.getElementById('scroll');
    clearTimeout(this.dbTimer); this.db = null;
    this.listY = this.detail || this.clip ? this.listY : sc.scrollTop;
    this.clip = (this.clips || []).find(m => m.id === id) || { id: id };
    this.enterDebrief();
    this.debSeg = 'videos'; this.skelName = ''; this.render(); sc.scrollTop = 0;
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
  canShare() { return !!navigator.canShare; },
  shareStart(id) { this.shareFor = id; this.shareSt = null; this.paintShare(); this.sharePoll(); },
  async sharePoll() {
    clearTimeout(this.shareTimer);
    const id = this.shareFor;
    if (!this.clip || this.clip.id !== id || this.page !== 'debrief') return;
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
      h += '<b class="h big2">' + (st.state === 'making' ? 'MAKING ' + pct + ' %' : st.state === 'waiting' ? 'WAITING' : 'IN LINE') + '</b><div class="prog"><i style="width:' + pct + '%"></i></div>';
    } else {
      h += '<b class="h big2">' + (st.state === 'error' ? 'FAILED' : 'NOT MADE') + '</b>' +
        '<button type="button" class="btn fill" style="width:100%;margin-top:12px" data-share-make="' + e(id) + '" data-local="1">' + (st.state === 'error' ? 'TRY AGAIN' : 'MAKE SHARE VIDEO') + '</button>';
    }
    if (box.dataset.h !== h) { box.dataset.h = h; box.innerHTML = h; }
  },
  async recSave(id, el) {
    this.sent.push('/api/rec/save?id=' + id);
    try {
      const r = await this.api('/api/rec/save?id=' + encodeURIComponent(id));
      let x = null; try { x = await r.json(); } catch (e) { }
      const st = x && x.state;
      if (!r.ok || !st) { this.flash(el, false); this.toast('SAVE FAILED', true); return; }
      if (el) { el.textContent = st === 'SAVED' ? 'SAVED' : st; if (st === 'SAVED') el.disabled = true; }
      if (this.detail && this.detail.rec && this.detail.rec.id === id) this.detail.rec.saved = st === 'SAVED';
    } catch (e) { if (e.message !== 'pair') this.toast('PC NOT FOUND', true); }
  },
  async makeShare(id) {
    this.sent.push('/share/make?id=' + id);
    let j = null; try { j = await this.json('/share/make?id=' + encodeURIComponent(id)); } catch (e) { if (e.message === 'pair') return; }
    this.shareSt = j && j.state ? j : { state: 'error', reason: (j && j.error) || 'Failed' };
    this.paintShare(); this.sharePoll();
  },
  async shareSend(src, name) { return this.share(src, name); },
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
  fmt(name, a, b) { const F = window.Fmt; if (F && F[name]) return F[name](a, b); return a == null || a === '' || (typeof a === 'number' && !isFinite(a)) ? '–' : String(a); },
  none() { return window.Fmt ? window.Fmt.none : '–'; },
  lap(t) { return this.fmt('lap', Number(t)); },
  gap(s) { return this.fmt('gap', Number(s)); },
  secs(s) { return this.fmt('time', Number(s)); },
  dur(s) { return this.fmt('dur', Number(s)); },
  size(b) { return this.fmt('size', Number(b)); },
  inc(n) { return n == null ? this.none() : this.fmt('inc', Number(n)); },
  when(ms) { return ms ? this.fmt('whenShort', Number(ms)) : ''; },
  counts(s) {
    if (!s || !(s.laps > 0)) return false;
    const race = /race/i.test(String(s.type || '')), F = window.Fmt;
    if (race && F && F.abandoned && F.abandoned({ isRace: true, best: s.best, laps: s.laps })) return false;
    return race || s.best > 0 || s.counted > 0;
  },
  kind1(t) { const k = this.kind(t); return ({ 'Test drive': 'TEST', 'AI race': 'AI', 'Qualifying': 'QUAL' })[k] || k; },
  kind(t) { return this.fmt('sessionName', t || ''); },
  track(n) { return n ? this.fmt('trackShort', n) : ''; },
  car(n) { return n ? this.fmt('carShort', n) : ''; },
  resultHtml(r) {
    const F = window.Fmt;
    if (!F || !F.result) return '<div class="res"><span class="pos">P' + this.esc(r.finish) + '</span></div>';
    return '<div class="res">' + F.result(r).map(x => '<span class="' + x.k + '">' + this.esc(x.t) + '</span>').join('') + '</div>';
  },
  allActions() {
    const out = this.KEYS.map(k => ({ c: 'key', a: k[1], label: k[2] }));
    this.VOL.forEach(v => out.push({ c: v[0], a: v[1], label: v[2] }));
    this.REPLAY.forEach(g => g[1].forEach(x => out.push({ c: x[0], a: '', label: x[1] })));
    this.PRESETS.forEach(p => out.push({ c: 'ovpreset', a: p, label: p }));
    out.push({ c: 'ovtoggle', a: 'relative', label: 'overlay' }, { c: 'deltaon', a: '', label: 'Delta bar' }, { c: 'deltaref', a: '', label: 'VS' });
    this.SND_PRESETS.forEach(p => out.push({ c: 'sndpreset', a: p[0], label: p[1] }));
    out.push({ c: 'sndvol', a: 'sim:+10', label: '+' }, { c: 'sndvol', a: 'sim:-10', label: '-' }, { c: 'sndmute', a: 'sim', label: 'Mute' });
    return out;
  },
  visibleActions() { return Array.from(document.querySelectorAll('#main [data-c], #dock [data-c]')).map(b => ({ c: b.dataset.c, a: b.dataset.a || '', disabled: b.disabled, dim: b.classList.contains('dim') })); }
};
PhoneApp.init();
