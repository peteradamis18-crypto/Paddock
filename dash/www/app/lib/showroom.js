/* PADDOCK Showroom Mode V2 Overlay (dash/www/app/lib/showroom.js):
   Full-screen 3-Act Synchronized Showroom Rehearsal mounted inside shell.js:
     Act 1 (IGNITION)  : Full-bleed real motorsport photography + career telemetry + live hardware strip
     Act 2 (CINEMA)    : Full-bleed muted autoplaying 1440p60 race MP4 + F1 broadcast lower-third (graceful real-photo fallback)
     Act 3 (PIT WALL)  : 60 fps live animated .ibt telemetry rehearsal (circuit map + pulsing gold PIT rejoin ghost +
                         live Speed / Gear / Throttle / Brake / Steer bars + live G-G friction circle + micro-sectors)
   Zero raw colour literals (reads tokens via getComputedStyle). Zero emojis. Zero Loading... text. */

const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const num = x => typeof x === 'number' && isFinite(x);
const up = s => String(s == null ? '' : s).toUpperCase();
const clamp = (v, a, b) => (v < a ? a : v > b ? b : v);

const ACT_META = [
  { id: 'ignition', label: '01 IGNITION', name: 'IGNITION', title: 'GARAGE' },
  { id: 'cinema', label: '02 CINEMA', name: 'CINEMA', title: 'HIGHLIGHT REEL' },
  { id: 'telemetry', label: '03 PIT WALL', name: 'PIT WALL', title: 'LIVE TELEMETRY' }
];

function tok(name) {
  return getComputedStyle(document.documentElement).getPropertyValue('--' + name).trim();
}

function readPwb(buf) {
  const dv = new DataView(buf);
  if (buf.byteLength < 8 || String.fromCharCode(dv.getUint8(0), dv.getUint8(1), dv.getUint8(2), dv.getUint8(3)) !== 'PWB1') {
    throw new Error('not PWB1');
  }
  const hl = dv.getInt32(4, true);
  const head = JSON.parse(new TextDecoder().decode(new Uint8Array(buf, 8, hl)));
  let pos = 8 + hl;
  const arr = {};
  (head.arrays || []).forEach(k => {
    arr[k] = new Float32Array(buf, pos, head.n);
    pos += head.n * 4;
  });
  return { head, arr };
}

function parseGpsStrings(list) {
  if (!Array.isArray(list) || list.length < 8) return null;
  const out = [];
  for (let i = 0; i < list.length; i++) {
    const it = list[i];
    if (Array.isArray(it) && it.length >= 2 && num(+it[0]) && num(+it[1])) {
      out.push([+it[0], +it[1]]);
    } else if (typeof it === 'string') {
      const p = it.trim().split(/\s+/);
      if (p.length >= 2) {
        const x = parseFloat(p[0]), y = parseFloat(p[1]);
        if (isFinite(x) && isFinite(y)) out.push([x, y]);
      }
    }
  }
  return out.length >= 8 ? out : null;
}

function smoothClosedPts(pts, passes) {
  if (!Array.isArray(pts) || pts.length < 16) return pts;
  let cur = pts.map(p => [p[0], p[1]]);
  const n = cur.length;
  for (let pass = 0; pass < (passes || 3); pass++) {
    const nxt = new Array(n);
    for (let i = 0; i < n; i++) {
      const a = cur[(i - 1 + n) % n], b = cur[i], c = cur[(i + 1) % n];
      nxt[i] = [a[0] * 0.25 + b[0] * 0.5 + c[0] * 0.25, a[1] * 0.25 + b[1] * 0.5 + c[1] * 0.25];
    }
    cur = nxt;
  }
  return cur;
}

function fmtCircuitLen(m, unit) {
  if (!num(m) || m <= 0) return '–';
  if (unit !== 'km/h') return (m / 1609.344).toFixed(2) + ' MI';
  return Math.round(m).toLocaleString() + ' M';
}

function fmtLap(sec) {
  if (!num(sec) || sec <= 0) return '–';
  const mins = Math.floor(sec / 60);
  const rem = sec - mins * 60;
  return mins > 0 ? mins + ':' + (rem < 10 ? '0' : '') + rem.toFixed(3) : rem.toFixed(3);
}

const ShowroomOverlay = {
  host: null,
  data: null,
  active: false,
  state: null,
  curAct: -1,
  rafId: 0,
  keyHandler: null,
  videoSig: '',
  telemKey: '',
  telemData: null,
  telemRetry: 0,
  simStartMs: 0,
  lastDrawAct: -1,

  init(hostEl, dataClient) {
    this.host = hostEl;
    this.data = dataClient;
    if (!this.host) return;
    this.keyHandler = e => {
      if (this.active && e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
        this.send('stop');
      }
    };
    window.addEventListener('keydown', this.keyHandler, true);
  },

  send(arg) {
    if (!this.data || !this.data.fetch) return;
    try {
      const p = this.data.fetch('/api/do?c=showroom&a=' + encodeURIComponent(arg || 'toggle'));
      if (p && p.catch) p.catch(() => { });
    } catch (e) { }
  },

  onState(st) {
    if (!this.host) return;
    const sr = st && st.showroom ? st.showroom : null;
    const driving = !!(st && st.rig && st.rig.driving);
    const want = !!(sr && sr.active && !driving);
    this.state = sr;

    if (!want) {
      if (this.active) this.hide();
      return;
    }

    if (!this.active) {
      this.show(sr);
    } else {
      this.update(sr);
    }
  },

  show(sr) {
    this.active = true;
    this.curAct = -1;
    this.lastDrawAct = -1;
    this.hasHero = false;
    this.videoSig = '';
    this.host.hidden = false;
    document.body.classList.add('showroom-on');
    this.renderShell();
    this.update(sr);
    this.startLoop();
  },

  hide() {
    this.active = false;
    this.curAct = -1;
    this.lastDrawAct = -1;
    this.hasHero = false;
    this.stopLoop();
    clearTimeout(this.telemRetry);
    this.telemRetry = 0;
    const vid = this.host ? this.host.querySelector('video') : null;
    if (vid) { try { vid.pause(); vid.removeAttribute('src'); vid.load(); } catch (e) { } }
    if (this.host) {
      this.host.hidden = true;
      this.host.replaceChildren();
    }
    document.body.classList.remove('showroom-on');
  },

  renderShell() {
    this.host.innerHTML =
      '<div class="sr">' +
        '<header class="sr-top">' +
          '<div class="sr-brand">' +
            '<span class="sr-mark" aria-hidden="true"></span>' +
            '<span class="sr-brand-txt">SHOWROOM</span>' +
            '<span class="sr-act-meta" id="srActMeta">ACT 1/3 · IGNITION</span>' +
          '</div>' +
          '<nav class="sr-acts" aria-label="Showroom Acts">' +
            ACT_META.map((a, i) =>
              '<button type="button" class="sr-pill" data-sr-act="act' + (i + 1) + '" data-idx="' + i + '">' +
                '<span>' + esc(a.label) + '</span>' +
                '<i class="sr-pill-bar"></i>' +
              '</button>'
            ).join('') +
          '</nav>' +
          '<div class="sr-ctrl">' +
            '<div class="sr-lights" id="srLights"><i></i><span id="srLightsTxt">LIGHTS: IGNITION</span></div>' +
            '<button type="button" class="btn ghost sr-exit" data-sr-act="next">NEXT ACT</button>' +
            '<button type="button" class="btn danger sr-exit" data-sr-act="stop">EXIT SHOWROOM</button>' +
          '</div>' +
        '</header>' +
        '<div class="sr-stage">' +
          '<section class="sr-panel sr-p1" id="srPanel0" hidden></section>' +
          '<section class="sr-panel sr-p2" id="srPanel1" hidden></section>' +
          '<section class="sr-panel sr-p3" id="srPanel2" hidden></section>' +
        '</div>' +
      '</div>';

    this.host.querySelector('.sr').addEventListener('click', e => {
      const btn = e.target.closest('[data-sr-act]');
      if (!btn) return;
      this.send(btn.dataset.srAct);
    });
  },

  update(sr) {
    if (!this.host || !sr) return;
    const idx = clamp(typeof sr.actIndex === 'number' ? sr.actIndex : 0, 0, 2);
    const meta = ACT_META[idx] || ACT_META[0];

    const metaEl = this.host.querySelector('#srActMeta');
    if (metaEl) metaEl.textContent = 'ACT ' + (idx + 1) + '/3 · ' + (sr.actName || meta.name);

    const lightsEl = this.host.querySelector('#srLights');
    const lightsTxt = this.host.querySelector('#srLightsTxt');
    const ls = String(sr.lightsScene || (idx === 0 ? 'ignition' : idx === 1 ? 'dim' : 'race')).toLowerCase();
    if (lightsEl) lightsEl.className = 'sr-lights ' + ls;
    if (lightsTxt) lightsTxt.textContent = 'LIGHTS: ' + up(ls);

    this.host.querySelectorAll('.sr-pill').forEach(p => {
      const on = +p.dataset.idx === idx;
      p.classList.toggle('on', on);
      if (!on) {
        const bar = p.querySelector('.sr-pill-bar');
        if (bar) bar.style.width = '0%';
      }
    });

    const actChanged = idx !== this.curAct;
    this.curAct = idx;

    for (let i = 0; i < 3; i++) {
      const pan = this.host.querySelector('#srPanel' + i);
      if (pan) pan.hidden = i !== idx;
    }

    const heroReady = !!(sr.hero && (sr.hero.photoUrl || (sr.hero.stats && sr.hero.stats.sessions > 0)));
    if (idx === 0 && (actChanged || this.lastDrawAct !== 0 || (heroReady && !this.hasHero))) {
      this.pauseVideo();
      this.drawAct1(sr);
      this.lastDrawAct = 0;
      this.hasHero = heroReady;
    } else if (idx === 1 && (actChanged || this.lastDrawAct !== 1)) {
      this.drawAct2(sr);
      this.lastDrawAct = 1;
    } else if (idx === 2 && (actChanged || this.lastDrawAct !== 2)) {
      this.pauseVideo();
      this.drawAct3(sr);
      this.lastDrawAct = 2;
    }
  },

  pauseVideo() {
    const vid = this.host ? this.host.querySelector('.sr-video') : null;
    if (vid) { try { vid.pause(); } catch (e) { } }
  },

  // ---------------- ACT 1: GARAGE HERO & RIG STATUS ----------------
  drawAct1(sr) {
    const pan = this.host.querySelector('#srPanel0');
    if (!pan) return;
    const h = sr.hero || {};
    const st = h.stats || {};
    const photos = Array.isArray(h.photos) ? h.photos : [];
    const pickIdx = photos.length > 0 ? ((sr.loopCount || 0) % photos.length) : -1;
    const ph = pickIdx >= 0 ? photos[pickIdx] : { url: h.photoUrl || '', title: h.photoTitle || '', credit: h.photoCredit || '' };

    const driver = up(h.driver || 'PETER ADAMIS');
    const rigName = up(h.rigName || 'RIG 01');
    const carLine = [h.car ? up(h.car) : '', h.carNum ? '#' + h.carNum : '', h.track ? up(h.track) : ''].filter(Boolean).join(' · ');
    const theme = up(h.theme || 'ATELIER');

    const winsPods = (st.wins || 0) + 'W / ' + (st.podiums || 0) + 'P';
    const hw = Array.isArray(h.hardware) && h.hardware.length ? h.hardware : [
      { name: 'Simucube 25 Nm', role: 'DIRECT DRIVE', ok: true },
      { name: 'ActivePedals', role: 'FORCE FEEDBACK', ok: true },
      { name: 'SensitHaptics', role: 'MTC-P EXTREME', ok: true },
      { name: 'SSG DV-8', role: 'FLAG MATRIX', ok: true },
      { name: 'Stream Deck XL', role: 'SWITCHGEAR', ok: true },
      { name: 'Home Assistant', role: '3-ZONE LIGHTS', ok: true }
    ];

    pan.innerHTML =
      '<div class="sr-a1-bg">' +
        (ph.url ? '<img class="sr-a1-photo" src="' + esc(ph.url) + '" alt="' + esc(ph.title || h.car || 'Motorsport') + '">' : '') +
        '<div class="sr-a1-scrim-top"></div>' +
        '<div class="sr-a1-scrim"></div>' +
      '</div>' +
      '<div class="sr-a1-content enter">' +
        '<div class="sr-a1-head">' +
          '<div class="sr-a1-hero">' +
            '<div class="sr-a1-eyebrow">' +
              '<span class="sr-badge">ACT 01 / 03 · IGNITION</span>' +
              '<span class="sr-badge sub">' + esc(theme) + ' SUITE</span>' +
              (st.lic ? '<span class="sr-badge sub">' + esc(up(st.lic)) + '</span>' : '') +
            '</div>' +
            '<h1 class="sr-a1-title">' + esc(driver + ' · ' + rigName) + '</h1>' +
            (carLine ? '<div class="sr-a1-sub">' + esc(carLine) + '</div>' : '') +
          '</div>' +
          (ph.title ? '<div class="sr-a1-credit"><b>' + esc(ph.title) + '</b><span>' + esc(ph.credit || 'MOTORSPORT') + '</span></div>' : '') +
        '</div>' +
        '<div class="sr-stats">' +
          '<div class="sr-stat"><span>IRATING</span><b class="gold">' + esc(st.ir > 0 ? String(st.ir) : '–') + '</b><em>' + esc(st.lic ? up(st.lic) : 'LICENSE') + '</em></div>' +
          '<div class="sr-stat"><span>SESSIONS</span><b>' + esc(num(st.sessions) ? st.sessions.toLocaleString() : '–') + '</b><em>' + esc(num(st.hours) ? st.hours.toFixed(1) + 'H SEAT TIME' : 'CAREER') + '</em></div>' +
          '<div class="sr-stat"><span>LAPS</span><b>' + esc(num(st.laps) ? st.laps.toLocaleString() : '–') + '</b><em>' + esc(num(st.races) ? st.races + ' RACES' : 'ALL CLASSES') + '</em></div>' +
          '<div class="sr-stat"><span>RECORDS</span><b>' + esc(num(st.pbCount) ? String(st.pbCount) : '–') + '</b><em>' + esc(st.bestLapFmt ? st.bestLapFmt + ' · ' + up(st.bestTrack || '') : 'TRACK BESTS') + '</em></div>' +
          '<div class="sr-stat"><span>WINS / PODIUMS</span><b class="gold">' + esc(winsPods) + '</b><em>CAREER</em></div>' +
        '</div>' +
        '<div class="sr-hw-strip">' +
          hw.slice(0, 6).map(x =>
            '<div class="sr-hw">' +
              '<i class="sr-hw-dot' + (x.ok ? ' ok' : '') + '"></i>' +
              '<div class="sr-hw-meta"><b>' + esc(x.name) + '</b><span>' + esc(x.role) + '</span></div>' +
            '</div>'
          ).join('') +
        '</div>' +
      '</div>';
  },

  // ---------------- ACT 2: 1440P60 BROADCAST HIGHLIGHT REEL ----------------
  drawAct2(sr) {
    const pan = this.host.querySelector('#srPanel1');
    if (!pan) return;
    const c = sr.cinema || {};
    const hasVid = !!(c.available && c.videoUrl);
    const title = [c.track ? up(c.track) : 'RACE BROADCAST', c.config ? up(c.config) : ''].filter(Boolean).join(' · ');
    const sub = c.car ? up(c.car) : 'RACE ARCHIVE';
    const posStr = c.finish > 0 ? ('P' + c.finish + (c.field > 0 ? ' / ' + c.field : '')) : (c.laps > 0 ? c.laps + ' LAPS' : 'HIGHLIGHT');
    const lapStr = c.bestLapFmt || fmtLap(c.bestLap);
    const typeStr = c.isRace ? 'RACE REPLAY' : (c.type ? up(c.type) + ' REPLAY' : 'ONBOARD REPLAY');
    const fbUrl = c.photoFallbackUrl || (sr.hero && sr.hero.photoUrl) || '';

    pan.innerHTML =
      '<div class="sr-a2-media" id="srA2Media">' +
        (hasVid
          ? '<video class="sr-video" autoplay muted playsinline loop preload="auto" src="' + esc(c.videoUrl) + '"></video>'
          : (fbUrl ? '<img class="sr-a2-fallback" src="' + esc(fbUrl) + '" alt="Race Highlight">' : '')) +
        '<div class="sr-a1-scrim-top"></div>' +
      '</div>' +
      '<div class="sr-a2-bug"><i></i><span>' + esc(hasVid ? 'BROADCAST REEL' : 'SHOWCASE') + '</span></div>' +
      '<div class="sr-lower-third enter">' +
        '<div class="sr-lt-left">' +
          '<span class="sr-lt-kicker">ACT 02 / 03 · ' + esc(typeStr) + '</span>' +
          '<div class="sr-lt-title">' + esc(title) + '</div>' +
          '<div class="sr-lt-sub">' + esc(sub) + '</div>' +
        '</div>' +
        '<div class="sr-lt-pills">' +
          '<div class="sr-lt-stat"><span>BEST LAP</span><b class="gold">' + esc(lapStr) + '</b></div>' +
          '<div class="sr-lt-stat"><span>RESULT</span><b class="gain">' + esc(posStr) + '</b></div>' +
          (c.laps > 0 ? '<div class="sr-lt-stat"><span>DISTANCE</span><b>' + esc(c.laps + ' LAPS') + '</b></div>' : '') +
        '</div>' +
      '</div>';

    if (hasVid) {
      const vid = pan.querySelector('.sr-video');
      if (vid) {
        const startSec = num(c.startSec) ? c.startSec : 0;
        vid.muted = true;
        vid.addEventListener('loadedmetadata', () => {
          try {
            if (startSec > 0 && isFinite(vid.duration) && startSec < vid.duration - 5) {
              vid.currentTime = startSec;
            }
            const p = vid.play();
            if (p && p.catch) p.catch(() => { });
          } catch (e) { }
        }, { once: true });
        vid.addEventListener('error', () => {
          const media = pan.querySelector('#srA2Media');
          if (media && fbUrl) {
            media.innerHTML = '<img class="sr-a2-fallback" src="' + esc(fbUrl) + '" alt="Race Highlight"><div class="sr-a1-scrim-top"></div>';
          }
        }, { once: true });
        try {
          const p = vid.play();
          if (p && p.catch) p.catch(() => { });
        } catch (e) { }
      }
    }
  },

  // ---------------- ACT 3: LIVE PIT-WALL TELEMETRY REHEARSAL ----------------
  drawAct3(sr) {
    const pan = this.host.querySelector('#srPanel2');
    if (!pan) return;
    const t = sr.telemetry || {};
    const track = t.track ? up(t.track) : 'TELEMETRY ARCHIVE';
    const car = t.car ? up(t.car) : 'RACE CAR';
    const bestFmt = t.bestLapFmt || fmtLap(t.bestLapTime);
    const pitSec = num(t.pitLossSec) ? t.pitLossSec : 34.0;
    const speedUnit = t.units === 'metric' ? 'KM/H' : 'MPH';
    const lenStr = fmtCircuitLen(t.trackLenM, t.units === 'metric' ? 'km/h' : 'mph');

    pan.innerHTML =
      '<div class="sr-a3 enter">' +
        '<section class="sr-a3-map-card">' +
          '<div class="sr-a3-map-hdr">' +
            '<b>' + esc(track + ' · ' + car) + '</b>' +
            '<span>' + esc(t.bestLap > 0 ? 'LAP ' + t.bestLap + ' · ' + bestFmt : 'LAP TRACE') + '</span>' +
          '</div>' +
          '<div class="sr-map-wrap"><canvas class="sr-map-cv" id="srMapCv"></canvas></div>' +
          '<div class="sr-a3-map-foot">' +
            '<div class="sr-legend">' +
              '<span class="sr-leg-item"><i class="sr-leg-dot car"></i>CAR</span>' +
              '<span class="sr-leg-item"><i class="sr-leg-dot pit"></i>PIT REJOIN (' + esc(pitSec.toFixed(1) + 'S') + ')</span>' +
            '</div>' +
            '<span id="srMapStatus">LIVE TRACE</span>' +
          '</div>' +
        '</section>' +

        '<section class="sr-a3-deck">' +
          '<div class="sr-a3-topnums">' +
            '<div class="sr-kpi">' +
              '<span>SPEED</span>' +
              '<div class="sr-kpi-val"><b id="srSpd">0</b><em id="srSpdU">' + esc(speedUnit) + '</em></div>' +
              '<div class="sr-kpi-sub" id="srDistSub">0 M · 0% LAP</div>' +
            '</div>' +
            '<div class="sr-kpi">' +
              '<span>GEAR</span>' +
              '<div class="sr-kpi-val"><b class="gold" id="srGear">N</b></div>' +
              '<div class="sr-kpi-sub" id="srLapClock">0:00.0</div>' +
            '</div>' +
            '<div class="sr-kpi">' +
              '<span>DELTA VS REF</span>' +
              '<div class="sr-kpi-val"><b class="delta" id="srDelta">+0.000</b><em>S</em></div>' +
              '<div class="sr-kpi-sub" id="srCornerNow">ON CIRCUIT</div>' +
            '</div>' +
          '</div>' +

          '<div class="sr-bars">' +
            '<div class="sr-bar-row">' +
              '<div class="sr-bar-lbl">THROTTLE</div>' +
              '<div class="sr-track"><div class="sr-fill" id="srThrBar"></div></div>' +
              '<div class="sr-bar-num" id="srThrVal">0%</div>' +
            '</div>' +
            '<div class="sr-bar-row">' +
              '<div class="sr-bar-lbl">BRAKE <span class="sr-abs-tag" id="srAbsTag" hidden>ABS</span></div>' +
              '<div class="sr-track"><div class="sr-fill brk" id="srBrkBar"></div></div>' +
              '<div class="sr-bar-num" id="srBrkVal">0%</div>' +
            '</div>' +
            '<div class="sr-bar-row">' +
              '<div class="sr-bar-lbl">STEERING</div>' +
              '<div class="sr-track"><i class="sr-steer-mid"></i><div class="sr-steer-fill" id="srStrBar"></div></div>' +
              '<div class="sr-bar-num" id="srStrVal">0°</div>' +
            '</div>' +
          '</div>' +

          '<div class="sr-a3-bot">' +
            '<div class="sr-gg-card">' +
              '<div class="sr-subhdr"><span>G-G FRICTION CIRCLE</span><b id="srGgVal">0.0G / 0.0G</b></div>' +
              '<div class="sr-gg-wrap"><canvas class="sr-gg-cv" id="srGgCv"></canvas></div>' +
            '</div>' +
            '<div class="sr-ms-card">' +
              '<div class="sr-subhdr"><span>SECTORS</span><b id="srMsIdx">S 01 / 24</b></div>' +
              '<div class="sr-ms-grid" id="srMsGrid">' +
                Array.from({ length: 24 }, (_, i) => '<div class="sr-ms-cell" data-ms="' + i + '"></div>').join('') +
              '</div>' +
              '<div class="sr-ms-stats">' +
                '<div class="sr-mini"><span>BEST LAP</span><b class="gold">' + esc(bestFmt) + '</b></div>' +
                '<div class="sr-mini"><span>CIRCUIT</span><b id="srCircuitLen">' + esc(lenStr) + '</b></div>' +
                '<div class="sr-mini"><span>PIT LOSS</span><b class="gold">' + esc(pitSec.toFixed(1) + ' S') + '</b></div>' +
                '<div class="sr-mini"><span>REJOIN OFFSET</span><b id="srRejoinPct">–</b></div>' +
              '</div>' +
            '</div>' +
          '</div>' +
        '</section>' +
      '</div>';

    this.simStartMs = performance.now();
    this.ensureTelemetryData(t);
  },

  async ensureTelemetryData(t) {
    if (!t || !t.reviewId) return;
    const key = t.reviewId + '|' + t.bestLap;
    if (this.telemKey === key && this.telemData && this.telemData.hasPwb) return;
    this.telemKey = key;
    clearTimeout(this.telemRetry);
    this.telemRetry = 0;

    // Fetch review JSON first (instant cache hit) for GPS outline + fallback 5m arrays + corners
    let rv = null;
    try {
      if (t.reviewUrl) rv = await this.data.json(t.reviewUrl, 30000);
    } catch (e) { }

    let pts = rv && rv.map && rv.map.gps ? (parseGpsStrings(rv.map.gps.lap) || parseGpsStrings(rv.map.gps.ref)) : null;
    if (!pts && (t.trackKey || t.trackId)) {
      try {
        const q = t.trackKey ? ('key=' + encodeURIComponent(t.trackKey)) : ('id=' + encodeURIComponent(t.trackId));
        const tm = await this.data.json('/trackmap?' + q, 60000);
        if (tm && Array.isArray(tm.points) && tm.points.length >= 8) pts = tm.points;
        else if (tm && Array.isArray(tm.pts) && tm.pts.length >= 8) pts = tm.pts;
      } catch (e) { }
    }

    const lapTime = (num(t.bestLapTime) && t.bestLapTime > 5) ? t.bestLapTime : 90.0;
    const lengthM = (num(t.trackLenM) && t.trackLenM > 100) ? t.trackLenM : 4000.0;
    const unit = t.units === 'metric' ? 'km/h' : 'mph';

    this.telemData = {
      key,
      hasPwb: false,
      pts: smoothClosedPts(pts || this.fallbackOvalPts(), 3),
      corners: (rv && rv.map && Array.isArray(rv.map.corners)) ? rv.map.corners : [],
      delta5m: (rv && rv.map && Array.isArray(rv.map.delta5m)) ? rv.map.delta5m : null,
      speed5m: (rv && rv.map && Array.isArray(rv.map.speed5m)) ? rv.map.speed5m : null,
      pedal5m: (rv && rv.map && Array.isArray(rv.map.pedal5m)) ? rv.map.pedal5m : null,
      lapTime,
      lengthM,
      pitLossSec: num(t.pitLossSec) ? t.pitLossSec : 34.0,
      unit,
      pwb: null,
      ggScatter: []
    };

    // Upgrade to real 1-metre PWB1 binary channels from /api/review/traces
    if (t.tracesUrl) {
      this.fetchPwb(t.tracesUrl, key, unit, 0);
    }
  },

  async fetchPwb(url, key, unit, attempt) {
    if (!this.active || this.telemKey !== key) return;
    try {
      const r = await fetch(url, { cache: 'no-store' });
      if (r.status === 202 && attempt < 3) {
        this.telemRetry = setTimeout(() => this.fetchPwb(url, key, unit, attempt + 1), 2200);
        return;
      }
      if (!r.ok) return;
      const buf = await r.arrayBuffer();
      if (!this.active || this.telemKey !== key) return;
      const pwb = readPwb(buf);
      const h = pwb.head, a = pwb.arr, n = h.n;
      const chans = h.channels || [];
      const findCh = rx => chans.find(c => rx.test(c.key)) || null;
      const cS = findCh(/^speed$/i), cT = findCh(/^throttle$/i), cB = findCh(/^brake$/i),
        cAbs = findCh(/^brakeabsactive$/i), cW = findCh(/^steer/i), cG = findCh(/^gear$/i),
        cLat = findCh(/^lataccel$/i), cLon = findCh(/^longaccel$/i);

      const lapT = a['lap.t'], refT = a['ref.t'];
      const spd = cS ? a['lap.' + cS.key] : null;
      const thr = cT ? a['lap.' + cT.key] : null;
      const brk = cB ? a['lap.' + cB.key] : null;
      const abs = cAbs ? a['lap.' + cAbs.key] : null;
      const str = cW ? a['lap.' + cW.key] : null;
      const gear = cG ? a['lap.' + cG.key] : null;
      const lat = cLat ? a['lap.' + cLat.key] : null;
      const lon = cLon ? a['lap.' + cLon.key] : null;

      const spUnit = String((cS && cS.unit) || 'm/s').toLowerCase();
      const spMult = spUnit === 'm/s' ? (unit === 'km/h' ? 3.6 : 2.2369363) : (spUnit === unit ? 1 : (spUnit === 'km/h' ? 0.621371 : 1.609344));
      const strMult = (cW && /deg/i.test(cW.unit || '')) ? 1 : 57.29578;

      const delta = (lapT && refT) ? new Float32Array(n) : null;
      if (delta) { for (let i = 0; i < n; i++) delta[i] = lapT[i] - refT[i]; }

      // Pre-sample G-G scatter (up to 360 points for silky 60fps rendering)
      const ggScatter = [];
      if (lat && lon) {
        const step = Math.max(1, Math.floor(n / 360));
        for (let i = 0; i < n; i += step) {
          const lx = lat[i] / 9.80665, ly = lon[i] / 9.80665;
          if (isFinite(lx) && isFinite(ly)) ggScatter.push([lx, ly]);
        }
      }

      if (this.telemData && this.telemData.key === key) {
        this.telemData.hasPwb = true;
        this.telemData.pwb = { n, lapT, spd, thr, brk, abs, str, gear, lat, lon, delta, spMult, strMult };
        if (num(h.lengthM) && h.lengthM > 100) {
          this.telemData.lengthM = h.lengthM;
          const clEl = this.host ? this.host.querySelector('#srCircuitLen') : null;
          if (clEl) clEl.textContent = fmtCircuitLen(h.lengthM, unit);
        }
        if (lapT && lapT.length > 2 && lapT[lapT.length - 1] > 5) this.telemData.lapTime = lapT[lapT.length - 1];
        this.telemData.ggScatter = ggScatter;
        const stEl = this.host ? this.host.querySelector('#srMapStatus') : null;
        if (stEl) stEl.textContent = 'LIVE TRACE';
      }
    } catch (e) { }
  },

  fallbackOvalPts() {
    const pts = [];
    for (let i = 0; i < 120; i++) {
      const a = (i / 120) * Math.PI * 2;
      pts.push([Math.cos(a) * 160, Math.sin(a) * 90]);
    }
    return pts;
  },

  // ---------------- 60 FPS Animation Loop (Header Progress + Act 3 Live Telemetry) ----------------
  startLoop() {
    this.stopLoop();
    const step = now => {
      if (!this.active) return;
      this.tickProgress();
      if (this.curAct === 2) this.renderTelemetryFrame(now);
      this.rafId = requestAnimationFrame(step);
    };
    this.rafId = requestAnimationFrame(step);
  },

  stopLoop() {
    if (this.rafId) {
      cancelAnimationFrame(this.rafId);
      this.rafId = 0;
    }
  },

  tickProgress() {
    const sr = this.state;
    if (!sr || !this.host) return;
    const dur = num(sr.actDur) && sr.actDur > 0 ? sr.actDur : 12;
    let sec = num(sr.actSec) ? sr.actSec : 0;
    if (num(sr.actStartMs) && sr.actStartMs > 0) {
      sec = Math.max(0, (Date.now() - sr.actStartMs) / 1000);
    }
    const pct = clamp((sec / dur) * 100, 0, 100);
    const activePill = this.host.querySelector('.sr-pill.on .sr-pill-bar');
    if (activePill) activePill.style.width = pct.toFixed(1) + '%';
  },

  sampleTelemetry(td, pct) {
    const p = ((pct % 1) + 1) % 1;
    if (td.hasPwb && td.pwb) {
      const w = td.pwb;
      const idx = clamp(Math.floor(p * (w.n - 1)), 0, w.n - 1);
      const speed = w.spd ? Math.max(0, w.spd[idx] * w.spMult) : 0;
      const thr = w.thr ? clamp(w.thr[idx] <= 1.001 ? w.thr[idx] * 100 : w.thr[idx], 0, 100) : 0;
      const brk = w.brk ? clamp(w.brk[idx] <= 1.001 ? w.brk[idx] * 100 : w.brk[idx], 0, 100) : 0;
      const abs = w.abs ? (w.abs[idx] > 0.5) : false;
      const steer = w.str ? (w.str[idx] * w.strMult) : 0;
      const gear = w.gear ? Math.round(w.gear[idx]) : 0;
      const latG = w.lat ? (w.lat[idx] / 9.80665) : 0;
      const lonG = w.lon ? (w.lon[idx] / 9.80665) : 0;
      const delta = w.delta ? w.delta[idx] : 0;
      const tSec = w.lapT ? w.lapT[idx] : p * td.lapTime;
      return { speed, thr, brk, abs, steer, gear, latG, lonG, delta, tSec };
    }

    // Instant fallback from cached review 5m arrays while binary traces load
    const spdArr = td.speed5m, pedArr = td.pedal5m, d5 = td.delta5m;
    const speed = spdArr && spdArr.length ? spdArr[Math.min(spdArr.length - 1, Math.floor(p * spdArr.length))] : 112;
    const ped = pedArr && pedArr.length ? pedArr[Math.min(pedArr.length - 1, Math.floor(p * pedArr.length))] : 2;
    const thr = ped === 2 ? 100 : ped === 3 ? 62 : ped === 4 ? 35 : 0;
    const brk = ped === 1 ? 82 : ped === 4 ? 48 : 0;
    const gear = speed < 42 ? 1 : speed < 72 ? 2 : speed < 102 ? 3 : speed < 132 ? 4 : speed < 160 ? 5 : 6;
    const delta = d5 && d5.length ? d5[Math.min(d5.length - 1, Math.floor(p * d5.length))] * td.lengthM * 0.15 : 0;
    return {
      speed, thr, brk, abs: false,
      steer: Math.sin(p * Math.PI * 10) * 38,
      gear,
      latG: Math.sin(p * Math.PI * 10) * 1.4,
      lonG: brk > 10 ? -1.2 : thr > 60 ? 0.45 : 0,
      delta,
      tSec: p * td.lapTime
    };
  },

  renderTelemetryFrame(now) {
    const td = this.telemData;
    if (!td || !this.host) return;

    // Gentle time-warp for long circuits (> 45s) so friends see multiple corners & braking zones in 16s
    const playbackRate = td.lapTime > 45 ? Math.min(2.6, td.lapTime / 28.0) : 1.0;
    const elapsedSec = ((now - this.simStartMs) / 1000.0) * playbackRate;
    const lapSec = Math.max(5, td.lapTime);
    const lapPct = ((elapsedSec / lapSec) % 1 + 1) % 1;
    const pitLaps = Math.floor(td.pitLossSec / lapSec);
    const pitFrac = (td.pitLossSec - pitLaps * lapSec) / lapSec;
    const rejoinPct = ((lapPct - pitFrac) % 1 + 1) % 1;

    const sample = this.sampleTelemetry(td, lapPct);

    // Update live DOM readouts
    const spdEl = this.host.querySelector('#srSpd');
    const distEl = this.host.querySelector('#srDistSub');
    const gearEl = this.host.querySelector('#srGear');
    const clkEl = this.host.querySelector('#srLapClock');
    const deltaEl = this.host.querySelector('#srDelta');
    const cornerEl = this.host.querySelector('#srCornerNow');
    const thrBar = this.host.querySelector('#srThrBar');
    const thrVal = this.host.querySelector('#srThrVal');
    const brkBar = this.host.querySelector('#srBrkBar');
    const brkVal = this.host.querySelector('#srBrkVal');
    const absTag = this.host.querySelector('#srAbsTag');
    const strBar = this.host.querySelector('#srStrBar');
    const strVal = this.host.querySelector('#srStrVal');
    const ggVal = this.host.querySelector('#srGgVal');
    const msIdxEl = this.host.querySelector('#srMsIdx');
    const rejEl = this.host.querySelector('#srRejoinPct');

    if (spdEl) spdEl.textContent = Math.round(sample.speed);
    if (distEl) {
      const distTxt = td.unit === 'km/h'
        ? Math.round(lapPct * td.lengthM).toLocaleString() + ' M'
        : Math.round(lapPct * td.lengthM * 3.28084).toLocaleString() + ' FT';
      distEl.textContent = distTxt + ' · ' + Math.round(lapPct * 100) + '% LAP';
    }
    if (gearEl) gearEl.textContent = sample.gear <= 0 ? (sample.gear < 0 ? 'R' : 'N') : String(sample.gear);
    if (clkEl) clkEl.textContent = fmtLap(sample.tSec);
    if (deltaEl) {
      const d = sample.delta;
      deltaEl.textContent = (d >= 0 ? '+' : '') + d.toFixed(3);
      deltaEl.className = 'delta ' + (d < -0.02 ? 'gain' : d > 0.02 ? 'loss' : '');
    }
    if (cornerEl) {
      let cLbl = 'ON STRAIGHT';
      for (let i = 0; i < td.corners.length; i++) {
        const cn = td.corners[i];
        if (lapPct >= cn.p0 && lapPct <= cn.p1) {
          cLbl = up((cn.label || ('T' + cn.n)) + (cn.name ? ' · ' + cn.name : ''));
          break;
        }
      }
      cornerEl.textContent = cLbl;
    }

    if (thrBar) thrBar.style.width = sample.thr.toFixed(1) + '%';
    if (thrVal) thrVal.textContent = Math.round(sample.thr) + '%';
    if (brkBar) brkBar.style.width = sample.brk.toFixed(1) + '%';
    if (brkVal) brkVal.textContent = Math.round(sample.brk) + '%';
    if (absTag) absTag.hidden = !sample.abs;

    const strNorm = clamp(sample.steer / 180.0, -1, 1);
    if (strBar) {
      const w = Math.abs(strNorm) * 50;
      strBar.style.left = (strNorm >= 0 ? 50 : 50 - w).toFixed(1) + '%';
      strBar.style.width = w.toFixed(1) + '%';
    }
    if (strVal) strVal.textContent = Math.round(sample.steer) + '°';
    if (ggVal) ggVal.textContent = sample.latG.toFixed(1) + 'G LAT · ' + sample.lonG.toFixed(1) + 'G LON';
    if (rejEl) {
      const distStr = td.unit === 'km/h'
        ? Math.round(rejoinPct * td.lengthM).toLocaleString() + ' M'
        : Math.round(rejoinPct * td.lengthM * 3.28084).toLocaleString() + ' FT';
      rejEl.textContent = (pitLaps > 0 ? '-' + pitLaps + 'L · ' : '') + Math.round(rejoinPct * 100) + '% LAP (' + distStr + ')';
    }

    // Micro-sector 24-cell sweep
    const curMs = clamp(Math.floor(lapPct * 24), 0, 23);
    if (msIdxEl) msIdxEl.textContent = 'S ' + (curMs + 1 < 10 ? '0' : '') + (curMs + 1) + ' / 24';
    const cells = this.host.querySelectorAll('.sr-ms-cell');
    for (let i = 0; i < cells.length; i++) {
      let cls = 'sr-ms-cell';
      if (i === curMs) cls += ' cur';
      else if (i < curMs) {
        let segTone = 'done-flat';
        if (td.delta5m && td.delta5m.length) {
          const dVal = td.delta5m[Math.min(td.delta5m.length - 1, Math.floor((i + 0.5) / 24 * td.delta5m.length))];
          segTone = dVal > 0.0004 ? 'done-gain' : dVal < -0.0004 ? 'done-loss' : 'done-flat';
        } else {
          segTone = 'done-gain';
        }
        cls += ' ' + segTone;
      }
      if (cells[i].className !== cls) cells[i].className = cls;
    }

    // Draw Circuit Map Canvas + Live Car Dot + Pulsing Gold PIT Rejoin Ghost
    this.drawTrackCanvas(td, lapPct, rejoinPct, now);
    // Draw Live G-G Friction Circle
    this.drawGGCanvas(td, sample.latG, sample.lonG);
  },

  drawTrackCanvas(td, lapPct, rejoinPct, now) {
    const cv = this.host.querySelector('#srMapCv');
    if (!cv || !td.pts || td.pts.length < 4) return;
    const rect = cv.getBoundingClientRect();
    const w = Math.max(200, Math.round(rect.width)), h = Math.max(200, Math.round(rect.height));
    const dpr = window.devicePixelRatio || 1;
    if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(h * dpr)) {
      cv.width = Math.round(w * dpr);
      cv.height = Math.round(h * dpr);
    }
    const g = cv.getContext('2d');
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    g.clearRect(0, 0, w, h);

    const cInk = tok('ink'), cInk3 = tok('ink-3'), cInk4 = tok('ink-4'),
      cGold = tok('gold'), cGoldInk = tok('gold-ink'), cCyan = tok('cyan'),
      cGain = tok('gain'), cLoss = tok('loss'), cBg = tok('bg'), font = tok('font');

    // Fit track points cleanly into canvas with generous 48px margin
    const pts = td.pts, N = pts.length;
    let x0 = Infinity, x1 = -Infinity, y0 = Infinity, y1 = -Infinity;
    for (let i = 0; i < N; i++) {
      const x = pts[i][0], y = pts[i][1];
      if (x < x0) x0 = x; if (x > x1) x1 = x;
      if (y < y0) y0 = y; if (y > y1) y1 = y;
    }
    const pad = 54;
    const tw = Math.max(1, x1 - x0), th = Math.max(1, y1 - y0);
    const sc = Math.min((w - pad * 2) / tw, (h - pad * 2) / th);
    const mx = (x0 + x1) / 2, my = (y0 + y1) / 2;
    const toScr = p => [w / 2 + (p[0] - mx) * sc, h / 2 - (p[1] - my) * sc];
    const atPct = f => {
      const pos = ((f % 1) + 1) % 1 * N;
      const i = Math.floor(pos) % N, j = (i + 1) % N, t = pos - Math.floor(pos);
      const a = pts[i], b = pts[j];
      return toScr([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]);
    };

    // Base road asphalt stroke
    g.lineJoin = 'round'; g.lineCap = 'round';
    g.beginPath();
    for (let i = 0; i < N; i++) {
      const s = toScr(pts[i]);
      if (i === 0) g.moveTo(s[0], s[1]); else g.lineTo(s[0], s[1]);
    }
    g.closePath();
    g.strokeStyle = cInk4;
    g.lineWidth = 11;
    g.stroke();

    // Delta5m subtle gain/loss ribbon over road
    if (td.delta5m && td.delta5m.length > 8) {
      const d5 = td.delta5m;
      g.lineWidth = 5;
      for (let i = 0; i < N; i++) {
        const v = d5[Math.min(d5.length - 1, Math.floor((i / N) * d5.length))];
        if (!isFinite(v) || Math.abs(v) < 0.0005) continue;
        const a = toScr(pts[i]), b = toScr(pts[(i + 1) % N]);
        g.beginPath(); g.moveTo(a[0], a[1]); g.lineTo(b[0], b[1]);
        g.strokeStyle = v > 0 ? cGain : cLoss;
        g.globalAlpha = 0.65;
        g.stroke();
      }
      g.globalAlpha = 1;
    }

    // Start / Finish bar
    const sf0 = atPct(0), sfA = atPct(0.995), sfB = atPct(0.005);
    const sdx = sfB[0] - sfA[0], sdy = sfB[1] - sfA[1], sm = Math.hypot(sdx, sdy) || 1;
    const nx = -sdy / sm, ny = sdx / sm;
    g.beginPath();
    g.moveTo(sf0[0] - nx * 16, sf0[1] - ny * 16);
    g.lineTo(sf0[0] + nx * 16, sf0[1] + ny * 16);
    g.strokeStyle = cInk;
    g.lineWidth = 4;
    g.stroke();

    // Corner labels (sparse so zero clutter)
    g.font = '700 15px ' + font;
    g.textAlign = 'center'; g.textBaseline = 'middle';
    const stepC = td.corners.length > 12 ? 2 : 1;
    for (let i = 0; i < td.corners.length; i += stepC) {
      const cn = td.corners[i];
      if (!num(cn.pa)) continue;
      const p = atPct(cn.pa);
      g.fillStyle = cInk3;
      g.fillText(up(cn.label || ('T' + cn.n)), p[0], p[1] - 18);
    }

    // Trailing cyan speed ribbon behind live car
    g.beginPath();
    const trailSteps = 22;
    for (let k = 0; k <= trailSteps; k++) {
      const q = atPct(lapPct - (trailSteps - k) * 0.003);
      if (k === 0) g.moveTo(q[0], q[1]); else g.lineTo(q[0], q[1]);
    }
    g.strokeStyle = cCyan;
    g.lineWidth = 5;
    g.globalAlpha = 0.85;
    g.stroke();
    g.globalAlpha = 1;

    // Live Pulsing Gold PIT Rejoin Ghost Marker
    const pitPt = atPct(rejoinPct);
    const pulse = (Math.sin(now / 260) + 1) * 0.5;
    g.beginPath();
    g.arc(pitPt[0], pitPt[1], 14 + pulse * 11, 0, Math.PI * 2);
    g.strokeStyle = cGold;
    g.lineWidth = 2.5;
    g.globalAlpha = 0.8 - pulse * 0.55;
    g.stroke();
    g.globalAlpha = 1;

    g.beginPath();
    g.arc(pitPt[0], pitPt[1], 13, 0, Math.PI * 2);
    g.fillStyle = cBg;
    g.fill();
    g.beginPath();
    g.arc(pitPt[0], pitPt[1], 10, 0, Math.PI * 2);
    g.fillStyle = cGold;
    g.fill();
    g.font = '700 14px ' + font;
    g.fillStyle = cGold;
    g.textAlign = 'left'; g.textBaseline = 'middle';
    g.fillText('PIT', pitPt[0] + 18, pitPt[1]);

    // Live Telemetry Car Marker
    const carPt = atPct(lapPct);
    g.beginPath();
    g.arc(carPt[0], carPt[1], 14, 0, Math.PI * 2);
    g.fillStyle = cBg;
    g.fill();
    g.beginPath();
    g.arc(carPt[0], carPt[1], 10, 0, Math.PI * 2);
    g.fillStyle = cCyan;
    g.fill();
    g.beginPath();
    g.arc(carPt[0], carPt[1], 4, 0, Math.PI * 2);
    g.fillStyle = cGoldInk;
    g.fill();
  },

  drawGGCanvas(td, latG, lonG) {
    const cv = this.host.querySelector('#srGgCv');
    if (!cv) return;
    const rect = cv.getBoundingClientRect();
    const w = Math.max(140, Math.round(rect.width)), h = Math.max(140, Math.round(rect.height));
    const dpr = window.devicePixelRatio || 1;
    if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(h * dpr)) {
      cv.width = Math.round(w * dpr);
      cv.height = Math.round(h * dpr);
    }
    const g = cv.getContext('2d');
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    g.clearRect(0, 0, w, h);

    const cx = w / 2, cy = h / 2;
    const rad = Math.min(w, h) * 0.43;
    const maxG = 2.5;
    const cLine = tok('line-strong'), cInk3 = tok('ink-3'), cInk4 = tok('ink-4'),
      cGold = tok('gold'), cBg = tok('bg'), font = tok('font');

    // Crosshair & 1G / 2G rings
    g.strokeStyle = cLine;
    g.lineWidth = 1;
    for (const gv of [1, 2]) {
      g.beginPath();
      g.arc(cx, cy, (gv / maxG) * rad, 0, Math.PI * 2);
      g.stroke();
    }
    g.beginPath();
    g.moveTo(cx - rad, cy); g.lineTo(cx + rad, cy);
    g.moveTo(cx, cy - rad); g.lineTo(cx, cy + rad);
    g.stroke();

    // Historical G-G scatter cloud
    const sc = td.ggScatter || [];
    g.fillStyle = cInk4;
    for (let i = 0; i < sc.length; i++) {
      const px = cx + clamp(sc[i][0] / maxG, -1, 1) * rad;
      const py = cy - clamp(sc[i][1] / maxG, -1, 1) * rad;
      g.fillRect(px - 1.5, py - 1.5, 3, 3);
    }

    // Ring label
    g.font = '600 14px ' + font;
    g.fillStyle = cInk3;
    g.textAlign = 'left'; g.textBaseline = 'top';
    g.fillText('2G', cx + (2 / maxG) * rad * 0.72, cy - (2 / maxG) * rad * 0.72);

    // Live G-G telemetry dot
    const dx = cx + clamp(latG / maxG, -1, 1) * rad;
    const dy = cy - clamp(lonG / maxG, -1, 1) * rad;
    g.beginPath();
    g.moveTo(cx, cy); g.lineTo(dx, dy);
    g.strokeStyle = cGold;
    g.lineWidth = 2;
    g.stroke();

    g.beginPath();
    g.arc(dx, dy, 8, 0, Math.PI * 2);
    g.fillStyle = cBg;
    g.fill();
    g.beginPath();
    g.arc(dx, dy, 5.5, 0, Math.PI * 2);
    g.fillStyle = cGold;
    g.fill();
  }
};

export { ShowroomOverlay };
export default ShowroomOverlay;
