/* RACE & GARAGE Door (dash/www/app/pages/garage.js):
   3 clean sub-tabs exposing all race-prep & customization engines:
     1. Official Schedule (/official, /watch/coverage): favorites pinned, filter pills, live countdowns, weather/simDate, star/unstar, 1-click Open Series / Practice + US TV Coverage rail.
     2. My Drive & Real-World AI Grids (/mydrive, /api/rosters, /ailevel, /cars/manifest.json): studio car cards, search, real-world AI rosters + Sync Rosters, AI skill selector, Start Session.
     3. Pro Livery Garage (/api/liveries, /api/liveries/catalog): active car studio showcase + Paint Shop swatch, Trading Paints status + Launch/Install, local .tga/_spec.tga live apply, 1-click Download Pro Liveries. */
import { resolveCarImage, carFallbackSvg, fixUtf8, countdown, localTime, localDay } from './home.js';

const DOT = ' · ';
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const num = x => typeof x === 'number' && isFinite(x);

const ROSTER_META = {
  Paddock_IMSA_GTD_Pro: {
    title: 'IMSA GTD Pro',
    series: 'IMSA WeatherTech',
    sample: ['#3 Antonio Garcia', '#4 Tommy Milner', '#77 Laurin Heinrich', '#64 Mike Rockenfeller', '#62 Daniel Serra', '#75 Maro Engel']
  },
  Paddock_WEC_LMGT3: {
    title: 'FIA WEC LMGT3',
    series: 'World Endurance',
    sample: ['#46 Valentino Rossi', '#31 Augusto Farfus', '#91 Richard Lietz', '#55 Alessio Rovera', '#81 Charlie Eastwood', '#85 Michelle Gatting']
  },
  Paddock_IMSA_MX5_Cup: {
    title: 'IMSA MX-5 Cup',
    series: 'Whelen Mazda Cup',
    sample: ['#96 Jared Thomas', '#5 Gresham Wagner', '#72 Connor Zilisch', '#87 Selin Rollan', '#57 Tyler Gonzalez', '#54 Heather Hadley']
  }
};

function parseSwatches(design) {
  if (!design) return [];
  return String(design).split(',').slice(1, 4).map(x => x.trim().replace(/^0x/i, '').replace(/^#/, '')).filter(x => /^[0-9a-f]{6}$/i.test(x));
}

const G = {
  el: null, ctx: null, offs: [], tick: 0,
  tab: 'official', filter: 'mine', mdFilter: 'all', q: '',
  off: null, cov: null, md: null, rosters: null, ai: null, liv: null, cat: null, carKeys: [],
  selRoster: 'Paddock_IMSA_GTD_Pro', livStatus: '', dlUrl: '', dlCar: '',

  $(s) { return G.el ? G.el.querySelector(s) : null; },
  busy() { return !!(G.ctx && (G.ctx.kidsOn() || (G.ctx.data.rig && G.ctx.data.rig.sessionOn))); },

  mount(el, ctx) {
    G.el = el; G.ctx = ctx; G.offs = []; G.livStatus = '';
    G.tab = (ctx.opts && ctx.opts.tab) || 'official';
    if (!['official', 'mydrive', 'livery'].includes(G.tab)) G.tab = 'official';
    if (!document.querySelector('link[data-page="garage"]')) {
      const l = document.createElement('link');
      l.rel = 'stylesheet';
      l.href = new URL('./garage.css', import.meta.url).href;
      l.dataset.page = 'garage';
      document.head.appendChild(l);
    }
    el.innerHTML =
      '<div class="grg">' +
        '<div class="grg-bar">' +
          '<div class="grg-tabs" role="tablist">' +
            '<button type="button" class="grg-tab" data-tab="official">OFFICIAL SCHEDULE</button>' +
            '<button type="button" class="grg-tab" data-tab="mydrive">MY DRIVE &amp; AI GRIDS</button>' +
            '<button type="button" class="grg-tab" data-tab="livery">PRO LIVERY GARAGE</button>' +
          '</div>' +
          '<div class="grg-bar-r" id="grgBarR"></div>' +
        '</div>' +
        '<div class="grg-body" id="grgBody"></div>' +
      '</div>';

    G.bindEvents();
    G.offs.push(ctx.data.on('state', (st, ch) => {
      if (ch && ch.mydrive && st.mydrive) { G.md = st.mydrive; if (G.tab === 'mydrive') G.drawBody(); }
      if (ch && (ch.rig || ch.kids)) G.draw();
    }));
    G.loadAll();
    G.tick = setInterval(() => { if (G.el && G.tab === 'official') G.tickCountdowns(); }, 1000);
    G.draw();
  },

  unmount() {
    clearInterval(G.tick); G.tick = 0;
    G.offs.forEach(f => { try { if (typeof f === 'function') f(); } catch (e) { } }); G.offs = [];
    G.el = null; G.ctx = null;
  },

  bindEvents() {
    const root = G.$('.grg'); if (!root) return;
    root.addEventListener('click', e => {
      const tabBtn = e.target.closest('[data-tab]');
      if (tabBtn) { G.tab = tabBtn.dataset.tab; G.draw(); return; }

      const fBtn = e.target.closest('[data-filter]');
      if (fBtn) { G.filter = fBtn.dataset.filter; G.drawBody(); return; }

      const mfBtn = e.target.closest('[data-mdfilter]');
      if (mfBtn) { G.mdFilter = mfBtn.dataset.mdfilter; G.drawBody(); return; }

      const star = e.target.closest('[data-star]');
      if (star) { G.toggleStar(star.dataset.star); return; }

      const ofOpen = e.target.closest('[data-of-open]');
      if (ofOpen) { if (!G.busy()) G.doCmd('ofdry', ofOpen.dataset.ofOpen, 'Opening series in iRacing'); return; }

      const ofPrac = e.target.closest('[data-of-prac]');
      if (ofPrac) { if (!G.busy()) G.doCmd('mddrive', '', 'Starting practice'); return; }

      const watch = e.target.closest('[data-watch]');
      if (watch) {
        if (G.busy()) return;
        G.ctx.data.fetch('/api/watch/open?series=' + encodeURIComponent(watch.dataset.watch) + '&session=Race').catch(() => { });
        G.ctx.banner('OPENING ' + watch.dataset.watch.toUpperCase() + ' COVERAGE');
        setTimeout(() => { if (G.ctx) G.ctx.banner(''); }, 3000);
        return;
      }

      const cmd = e.target.closest('[data-c]');
      if (cmd && !cmd.disabled) {
        const c = cmd.dataset.c, a = cmd.dataset.a || '';
        G.runAction(c, a, cmd);
        return;
      }

      const ros = e.target.closest('[data-roster]');
      if (ros) { G.selRoster = ros.dataset.roster; G.drawBody(); return; }

      const dl = e.target.closest('[data-dl-url]');
      if (dl && !dl.disabled) {
        G.downloadLivery(dl.dataset.dlUrl, dl.dataset.dlCar || '');
        return;
      }
      const dlGo = e.target.closest('#grgDlBtn');
      if (dlGo && !dlGo.disabled) {
        const u = (G.$('#grgDlUrl') && G.$('#grgDlUrl').value || '').trim();
        const c = (G.$('#grgDlCar') && G.$('#grgDlCar').value || '').trim();
        if (u) G.downloadLivery(u, c);
        return;
      }
      const findCar = e.target.closest('#grgFindCar');
      if (findCar && !findCar.disabled && G.q.trim()) { G.runAction('mdfindcar', G.q.trim(), findCar); return; }
      const findTrk = e.target.closest('#grgFindTrk');
      if (findTrk && !findTrk.disabled && G.q.trim()) { G.runAction('mdfindtrack', G.q.trim(), findTrk); return; }
    });

    root.addEventListener('input', e => {
      if (e.target.id === 'grgSearch') { G.q = e.target.value; G.drawComboGrid(); }
      if (e.target.id === 'grgDlUrl') G.dlUrl = e.target.value;
      if (e.target.id === 'grgDlCar') G.dlCar = e.target.value;
    });
  },

  async loadAll() {
    const d = G.ctx.data;
    d.json('/official', 30000).then(j => { G.off = j; if (G.el && G.tab === 'official') G.draw(); }, () => { });
    d.json('/watch/coverage', 120000).then(j => { G.cov = j; if (G.el && G.tab === 'official') G.drawBody(); }, () => { });
    d.json('/mydrive', 0).then(j => { G.md = j; if (G.el && G.tab === 'mydrive') G.drawBody(); }, () => { });
    d.json('/api/rosters', 60000).then(j => { G.rosters = j; if (G.el && G.tab === 'mydrive') G.drawBody(); }, () => { });
    d.json('/ailevel', 0).then(j => { G.ai = j; if (G.el && G.tab === 'mydrive') G.drawBody(); }, () => { });
    d.json('/api/liveries', 0).then(j => { G.liv = j; if (G.el && G.tab === 'livery') G.drawBody(); }, () => { });
    d.json('/api/liveries/catalog', 60000).then(j => { G.cat = j; if (G.el && G.tab === 'livery') G.drawBody(); }, () => { G.cat = { items: [] }; });
    d.json('/cars/manifest.json', 300000).then(m => { G.carKeys = (m && m.keys) || []; if (G.el) G.drawBody(); }, () => { });
  },

  async doCmd(c, a, msg) {
    if (msg && G.ctx) { G.ctx.banner(msg.toUpperCase()); setTimeout(() => { if (G.ctx) G.ctx.banner(''); }, 3200); }
    try { return await G.ctx.data.fetch('/api/do?c=' + encodeURIComponent(c) + (a ? '&a=' + encodeURIComponent(a) : '')); }
    catch (e) { return null; }
  },

  async runAction(c, a, btn) {
    if (btn) btn.disabled = true;
    const r = await G.doCmd(c, a);
    if (btn) setTimeout(() => { if (btn) btn.disabled = false; }, 900);
    if (c === 'ofrefresh' || c === 'ofscan') {
      setTimeout(() => G.ctx && G.ctx.data.json('/official', 0).then(j => { G.off = j; if (G.el) G.draw(); }, () => { }), 700);
    } else if (/^md/.test(c)) {
      setTimeout(() => G.ctx && G.ctx.data.json('/mydrive', 0).then(j => { G.md = j; if (G.el && G.tab === 'mydrive') G.drawBody(); }, () => { }), 500);
    } else if (c === 'ailevel') {
      setTimeout(() => G.ctx && G.ctx.data.json('/ailevel', 0).then(j => { G.ai = j; if (G.el && G.tab === 'mydrive') G.drawBody(); }, () => { }), 350);
    } else if (c === 'rosters') {
      G.ctx.banner('SYNCING REAL-WORLD AI ROSTERS');
      setTimeout(() => {
        if (G.ctx) G.ctx.banner('');
        G.ctx && G.ctx.data.json('/api/rosters', 0).then(j => { G.rosters = j; if (G.el && G.tab === 'mydrive') G.drawBody(); }, () => { });
      }, 900);
    } else if (c === 'livery' || c === 'liverypack') {
      G.livStatus = r && r.ok
        ? (a === 'tp_launch' ? 'TRADING PAINTS LAUNCHED' : a.indexOf('apply:') === 0 ? 'LIVERY APPLIED LIVE · SDK RELOAD SENT' : 'COMMAND SENT')
        : 'NOT AVAILABLE NOW';
      setTimeout(() => {
        if (!G.ctx) return;
        G.ctx.data.json('/api/liveries', 0).then(j => { G.liv = j; if (G.el && G.tab === 'livery') G.drawBody(); }, () => { });
        G.ctx.data.json('/api/liveries/catalog', 0).then(j => { G.cat = j; if (G.el && G.tab === 'livery') G.drawBody(); }, () => { });
      }, 600);
      if (G.el && G.tab === 'livery') G.drawBody();
    }
  },

  async toggleStar(id) {
    if (!id) return;
    await G.doCmd('offav', id);
    setTimeout(() => G.ctx && G.ctx.data.json('/official', 0).then(j => { G.off = j; if (G.el && G.tab === 'official') G.drawBody(); }, () => { }), 350);
  },

  async downloadLivery(urlOrId, car) {
    const activePath = (G.liv && G.liv.active && G.liv.active.path) || (G.cat && G.cat.carPath) || '';
    const folder = (car && car !== '*' ? car : '') || G.dlCar.trim() || activePath;
    if (!folder) {
      G.livStatus = 'ENTER A CAR FOLDER OR LOAD A CAR IN IRACING FIRST';
      if (G.el && G.tab === 'livery') G.drawBody();
      return;
    }
    const arg = 'download:' + folder + '|' + urlOrId;
    G.livStatus = 'INSTALLING PRO LIVERY · RELOADING SDK TEXTURES';
    if (G.el && G.tab === 'livery') G.drawBody();
    const r = await G.doCmd('liverypack', arg);
    G.livStatus = r && r.ok ? 'LIVERY INSTALLED & RELOADED LIVE' : 'DOWNLOAD FAILED OR INVALID TGA';
    setTimeout(() => G.ctx && G.ctx.data.json('/api/liveries', 0).then(j => { G.liv = j; if (G.el && G.tab === 'livery') G.drawBody(); }, () => { }), 900);
    if (G.el && G.tab === 'livery') G.drawBody();
  },

  draw() {
    if (!G.el) return;
    G.el.querySelectorAll('.grg-tab').forEach(b => {
      const on = b.dataset.tab === G.tab;
      b.classList.toggle('on', on);
      b.setAttribute('aria-selected', on ? 'true' : 'false');
    });
    const r = G.$('#grgBarR');
    if (r) {
      if (G.tab === 'official') {
        const season = G.off && G.off.season && G.off.season.name ? G.off.season.name : 'SCHEDULE';
        r.innerHTML = '<span class="grg-meta">' + esc(season) + '</span>' +
          '<button type="button" class="btn ghost sm" data-c="ofrefresh">REFRESH</button>' +
          '<button type="button" class="btn ghost sm" data-c="ofscan"' + (G.busy() ? ' disabled' : '') + '>SCAN OWNED</button>';
      } else if (G.tab === 'mydrive') {
        const cnt = G.rosters ? (G.rosters.count || 0) : 0;
        r.innerHTML = '<span class="grg-meta">' + cnt + ' AI ROSTERS INSTALLED</span>' +
          '<button type="button" class="btn ghost sm" data-c="rosters" data-a="sync"' + (G.busy() ? ' disabled' : '') + '>SYNC ROSTERS</button>';
      } else {
        const tgas = G.liv ? (G.liv.tgaCount || 0) : 0;
        r.innerHTML = '<span class="grg-meta">' + tgas + ' LOCAL TGA FILES</span>';
      }
    }
    G.drawBody();
  },

  drawBody() {
    const body = G.$('#grgBody'); if (!body) return;
    if (G.tab === 'official') G.drawOfficial(body);
    else if (G.tab === 'mydrive') G.drawMyDrive(body);
    else G.drawLivery(body);
  },

  // ---------------- TAB 1: OFFICIAL SCHEDULE + US TV COVERAGE ----------------
  allOfficialRows() {
    const o = G.off; if (!o || !o.loaded) return [];
    const out = [], seen = {};
    const add = r => {
      if (!r || !r.id) return;
      const k = r.id + '|' + (r.t || '');
      if (seen[k]) return;
      seen[k] = 1; out.push(r);
    };
    (o.deck || []).forEach(add);
    (o.days || []).forEach(d => (d.rows || []).forEach(add));
    if (o.next) add(o.next);
    // Pin favorites first, then his series, then soonest start
    out.sort((a, b) => {
      if (!!a.fav !== !!b.fav) return a.fav ? -1 : 1;
      if (!!a.his !== !!b.his) return a.his ? -1 : 1;
      return (Date.parse(a.t) || 0) - (Date.parse(b.t) || 0);
    });
    return out;
  },

  drawOfficial(body) {
    const F = G.ctx.Fmt, o = G.off, now = Date.now(), busy = G.busy();
    const filters = [
      ['mine', 'MY SERIES'],
      ['owned', 'OWNED ONLY'],
      ['soon', 'STARTING SOON'],
      ['all', 'ALL SERIES'],
      ['specials', 'SPECIALS']
    ];
    let listHtml = '';
    if (!o || !o.loaded) {
      listHtml = '<div class="grg-empty">No season schedule loaded yet. Click REFRESH or import a season PDF.</div>';
    } else if (G.filter === 'specials') {
      const evs = o.events || [];
      listHtml = evs.length ? '<div class="grg-list">' + evs.map(ev =>
        '<div class="of-row">' +
          '<div class="of-cd"><span class="of-when">' + esc(ev.when || '') + '</span><span class="of-sub">SPECIAL</span></div>' +
          '<div class="of-main"><b>' + esc(ev.name || '') + '</b><span>' + esc(ev.track || '') + (ev.car ? DOT + esc(ev.car) : '') + '</span></div>' +
          '<div class="of-badges"><span class="of-b ' + (ev.ownsTrack ? 'ok' : 'no') + '">' + (ev.ownsTrack ? 'OWNED' : 'UNOWNED') + '</span></div>' +
        '</div>').join('') + '</div>' : '<div class="grg-empty">No special events in the next 3 weeks.</div>';
    } else {
      let rows = G.allOfficialRows();
      if (G.filter === 'mine') {
        const mine = rows.filter(r => r.fav || r.his || r.mine);
        if (mine.length) rows = mine;
      } else if (G.filter === 'owned') {
        rows = rows.filter(r => r.ownedCar !== false && r.ownedTrack !== false);
      } else if (G.filter === 'soon') {
        rows = rows.filter(r => { const t = Date.parse(r.t); return isFinite(t) && t > now && t - now <= 7200000; });
      }
      if (!rows.length) {
        listHtml = '<div class="grg-empty">No matching series for this filter.</div>';
      } else {
        listHtml = '<div class="grg-list">' + rows.slice(0, 40).map(r => {
          const t = Date.parse(r.t), cd = countdown(t, now);
          const ready = r.ownedCar !== false && r.ownedTrack !== false;
          const img = resolveCarImage(r.car, '', G.carKeys);
          const cdText = cd.hero != null ? cd.hero + (cd.unit ? ' ' + cd.unit : '') : (isFinite(t) ? localTime(t) : F.none);
          const cdSub = isFinite(t) ? localDay(t, now).toUpperCase() : '';
          const trackLbl = fixUtf8(F.trackShort(r.track));
          const layoutLbl = fixUtf8(r.layout || '');
          const carLbl = fixUtf8(r.car ? F.carShort(r.car) : '');
          return '<div class="of-row' + (r.fav ? ' fav' : '') + (!ready ? ' dim' : '') + '">' +
            '<button type="button" class="of-star' + (r.fav ? ' on' : '') + '" data-star="' + esc(r.id) + '" title="Star series">' + (r.fav ? '★' : '☆') + '</button>' +
            '<div class="of-cd" data-cd-t="' + (isFinite(t) ? t : 0) + '"><span class="of-when' + (cd.hero != null ? ' hot' : '') + '">' + esc(cdText) + '</span><span class="of-sub">' + esc(cdSub) + '</span></div>' +
            (img ? '<img class="of-thumb" src="' + esc(img) + '" alt="">' : '<div class="of-thumb ph">' + carFallbackSvg(r.car) + '</div>') +
            '<div class="of-main">' +
              '<b>' + esc(fixUtf8(F.seriesShort(r.series))) + '</b>' +
              '<span>' + esc(trackLbl) + (layoutLbl ? ' · ' + esc(layoutLbl) : '') + (carLbl ? DOT + esc(carLbl) : '') + '</span>' +
              '<div class="of-tags">' +
                (r.licName ? '<span class="of-b">' + esc(r.licName) + '</span>' : '') +
                (r.every || r.pattern ? '<span class="of-b">' + esc(r.every || r.pattern) + '</span>' : '') +
                (r.len ? '<span class="of-b">' + esc(r.len) + '</span>' : '') +
                (r.weather ? '<span class="of-b wx">' + esc(r.weather) + '</span>' : '') +
                (r.simDate ? '<span class="of-b wx">' + esc(r.simDate) + '</span>' : '') +
                '<span class="of-b ' + (ready ? 'ok' : 'no') + '">' + (ready ? 'OWNED' : 'MISSING CONTENT') + '</span>' +
              '</div>' +
            '</div>' +
            '<div class="of-acts">' +
              '<button type="button" class="btn sm" data-of-open="' + esc(r.id) + '"' + (busy ? ' disabled' : '') + '>OPEN SERIES</button>' +
              '<button type="button" class="btn ghost sm" data-of-prac="1"' + (busy ? ' disabled' : '') + '>PRACTICE</button>' +
            '</div>' +
          '</div>';
        }).join('') + '</div>';
      }
    }

    // US TV Broadcast Coverage Rail (/watch/coverage)
    const covRows = (G.cov && G.cov.rows) || [];
    const seenSer = {};
    const uniqueCov = [];
    covRows.forEach(c => {
      if (!c || !c.series) return;
      const k = c.series.toUpperCase();
      if (!seenSer[k]) { seenSer[k] = 1; uniqueCov.push(c); }
    });
    const covHtml = uniqueCov.length
      ? uniqueCov.map(c =>
        '<div class="cov-row">' +
          '<div class="cov-info"><b>' + esc(c.series) + '</b><span>' + esc(c.service || '') + (c.sessions && c.sessions.length ? DOT + esc(c.sessions.join(', ').toUpperCase()) : '') + '</span></div>' +
          '<button type="button" class="btn ghost sm" data-watch="' + esc(c.series) + '"' + (busy ? ' disabled' : '') + '>WATCH</button>' +
        '</div>').join('')
      : '<div class="grg-empty">No US broadcast rows in coverage.json</div>';

    body.innerHTML =
      '<div class="grg-split of-split">' +
        '<div class="grg-main">' +
          '<div class="grg-pills">' + filters.map(f => '<button type="button" class="pill' + (G.filter === f[0] ? ' on' : '') + '" data-filter="' + f[0] + '">' + f[1] + '</button>').join('') + '</div>' +
          listHtml +
        '</div>' +
        '<aside class="grg-rail">' +
          '<div class="rail-h"><span>US TV BROADCAST COVERAGE</span>' + (G.cov && G.cov.asOf ? '<em>' + esc(G.cov.asOf) + '</em>' : '') + '</div>' +
          '<div class="cov-list">' + covHtml + '</div>' +
        '</aside>' +
      '</div>';
  },

  tickCountdowns() {
    const now = Date.now();
    G.el.querySelectorAll('[data-cd-t]').forEach(el => {
      const t = +el.dataset.cdT;
      if (!t) return;
      const cd = countdown(t, now);
      const sp = el.querySelector('.of-when');
      if (sp && cd.hero != null) {
        const txt = cd.hero + (cd.unit ? ' ' + cd.unit : '');
        if (sp.textContent !== txt) sp.textContent = txt;
        sp.classList.add('hot');
      }
    });
  },

  // ---------------- TAB 2: MY DRIVE & REAL-WORLD AI GRIDS ----------------
  drawMyDrive(body) {
    const d = G.md || {}, ch = d.choice || {}, ai = G.ai || {}, busy = G.busy();
    const img = ch.has ? resolveCarImage(ch.car, '', G.carKeys) : '';
    const rosList = (G.rosters && G.rosters.rosters) || [];

    const aiMode = ai.mode || 'adaptive', aiLevel = ai.level || 'low', aiMin = num(ai.min) ? ai.min : 25, aiMax = num(ai.max) ? ai.max : 50;

    body.innerHTML =
      '<div class="grg-split md-split">' +
        '<div class="grg-main">' +
          '<div class="md-sel-card">' +
            (img ? '<img class="md-sel-img" src="' + esc(img) + '" alt="">' : '<div class="md-sel-img ph">' + carFallbackSvg(ch.car) + '<span>' + esc(ch.has ? fixUtf8(ch.carShort || ch.car) : 'GARAGE') + '</span></div>') +
            '<div class="md-sel-info">' +
              '<span class="k">' + esc(d.phase ? d.phase.toUpperCase() : 'SELECTED COMBO') + '</span>' +
              '<b>' + esc(ch.has ? fixUtf8(ch.car) : 'PICK A COMBO BELOW') + '</b>' +
              '<span>' + esc(ch.has ? (fixUtf8(ch.track) + (ch.layout ? DOT + fixUtf8(ch.layout) : '')) : 'Use visual cards or search') + '</span>' +
              '<div class="md-toggles">' +
                '<button type="button" class="pill' + (ch.damage !== 'off' ? ' on' : '') + '" data-c="mddamage">DAMAGE: ' + (ch.damage === 'off' ? 'OFF' : 'ON') + '</button>' +
                '<button type="button" class="pill' + (d.practice ? ' on' : '') + '" data-c="mdpractice">PRACTICE FIRST: ' + (d.practice ? 'ON' : 'OFF') + '</button>' +
                '<button type="button" class="pill' + (ch.fav ? ' on' : '') + '" data-c="mdstar">' + (ch.fav ? '★ FAVORITE' : '☆ FAVORITE') + '</button>' +
                '<button type="button" class="pill" data-c="mdclear">CLEAR</button>' +
              '</div>' +
            '</div>' +
            '<div class="md-launch">' +
              (d.busy
                ? '<button type="button" class="btn danger" data-c="mdcancel">CANCEL</button>'
                : '<button type="button" class="btn gold" data-c="mdstart"' + (!ch.has || busy ? ' disabled' : '') + '>START PRACTICE</button>' +
                  '<button type="button" class="btn" data-c="ailevel" data-a="start"' + (busy ? ' disabled' : '') + '>START AI RACE</button>') +
            '</div>' +
          '</div>' +
          '<div class="md-toolbar">' +
            '<div class="grg-pills">' +
              '<button type="button" class="pill' + (G.mdFilter === 'all' ? ' on' : '') + '" data-mdfilter="all">ALL DRIVES</button>' +
              '<button type="button" class="pill' + (G.mdFilter === 'favs' ? ' on' : '') + '" data-mdfilter="favs">FAVORITES</button>' +
              '<button type="button" class="pill' + (G.mdFilter === 'recent' ? ' on' : '') + '" data-mdfilter="recent">RECENT</button>' +
            '</div>' +
            '<div class="md-search-wrap">' +
              '<input id="grgSearch" class="grg-input" type="text" placeholder="Filter combos or search iRacing..." value="' + esc(G.q) + '">' +
              '<button type="button" class="btn ghost sm" id="grgFindCar"' + (busy ? ' disabled' : '') + '>FIND CAR</button>' +
              '<button type="button" class="btn ghost sm" id="grgFindTrk"' + (busy ? ' disabled' : '') + '>FIND TRACK</button>' +
            '</div>' +
          '</div>' +
          '<div class="md-grid" id="grgComboGrid"></div>' +
        '</div>' +

        '<aside class="grg-rail md-rail">' +
          '<div class="rail-sec">' +
            '<div class="rail-h"><span>REAL-WORLD AI ROSTERS</span><button type="button" class="btn ghost sm" data-c="rosters" data-a="sync"' + (busy ? ' disabled' : '') + '>SYNC</button></div>' +
            '<div class="ros-list">' +
              (rosList.length ? rosList : [{ id: 'Paddock_IMSA_GTD_Pro', drivers: 14 }, { id: 'Paddock_WEC_LMGT3', drivers: 12 }, { id: 'Paddock_IMSA_MX5_Cup', drivers: 10 }]).map(r => {
                const m = ROSTER_META[r.id] || { title: r.id.replace(/^Paddock_/, '').replace(/_/g, ' '), series: 'Custom Roster', sample: [] };
                const on = G.selRoster === r.id;
                return '<button type="button" class="ros-card' + (on ? ' on' : '') + '" data-roster="' + esc(r.id) + '">' +
                  '<div class="ros-top"><b>' + esc(m.title) + '</b><span>' + (r.drivers || 0) + ' DRIVERS</span></div>' +
                  '<div class="ros-ser">' + esc(m.series) + ' · ' + esc(r.id) + '</div>' +
                  (on && m.sample.length ? '<div class="ros-drivers">' + m.sample.map(n => '<span>' + esc(n) + '</span>').join('') + '</div>' : '') +
                '</button>';
              }).join('') +
            '</div>' +
          '</div>' +

          '<div class="rail-sec">' +
            '<div class="rail-h"><span>AI SKILL LEVEL</span><em>' + esc(aiMode === 'range' ? (aiMin + '–' + aiMax + '%') : ('ADAPTIVE · ' + aiLevel.toUpperCase())) + '</em></div>' +
            '<div class="ai-block">' +
              '<span class="k">ADAPTIVE AI</span>' +
              '<div class="ai-row3">' +
                ['low', 'medium', 'high'].map(lv => '<button type="button" class="pill' + (aiMode === 'adaptive' && aiLevel === lv ? ' on' : '') + '" data-c="ailevel" data-a="' + lv + '">' + lv.toUpperCase() + '</button>').join('') +
              '</div>' +
              '<span class="k">FIXED SKILL RANGE</span>' +
              '<div class="ai-range">' +
                '<div class="ai-step"><span>MIN</span><button type="button" class="btn ghost sm" data-c="ailevel" data-a="min-">−</button><b>' + aiMin + '%</b><button type="button" class="btn ghost sm" data-c="ailevel" data-a="min+">+</button></div>' +
                '<div class="ai-step"><span>MAX</span><button type="button" class="btn ghost sm" data-c="ailevel" data-a="max-">−</button><b>' + aiMax + '%</b><button type="button" class="btn ghost sm" data-c="ailevel" data-a="max+">+</button></div>' +
              '</div>' +
              '<div class="ai-row3">' +
                [['25-50', '35'], ['50-75', '60'], ['75-100', '85']].map(p => '<button type="button" class="pill" data-c="ailevel" data-a="' + p[1] + '">' + p[0] + '</button>').join('') +
              '</div>' +
            '</div>' +
          '</div>' +
        '</aside>' +
      '</div>';

    G.drawComboGrid();
  },

  drawComboGrid() {
    const grid = G.$('#grgComboGrid'); if (!grid) return;
    const d = G.md || {}, q = G.q.trim().toLowerCase();
    let list = G.mdFilter === 'favs' ? (d.favs || []) : G.mdFilter === 'recent' ? (d.recent || []) : (d.all || d.recent || []);
    if (q) list = list.filter(r => ((r.car || '') + ' ' + (r.track || '') + ' ' + (r.layout || '')).toLowerCase().indexOf(q) >= 0);
    if (!list.length) {
      grid.innerHTML = '<div class="grg-empty">No matching combos. Click FIND CAR or FIND TRACK to search iRacing directly.</div>';
      return;
    }
    grid.innerHTML = list.slice(0, 24).map(r => {
      const carName = fixUtf8(r.car || ''), carShort = fixUtf8(r.carShort || r.car || 'CAR');
      const trackShort = fixUtf8(r.trackShort || r.track || '');
      const img = resolveCarImage(carName, '', G.carKeys);
      return '<button type="button" class="cb-card' + (r.chosen ? ' on' : '') + '" data-c="mdpick" data-a="' + esc(r.id) + '">' +
        (img ? '<img class="cb-img" src="' + esc(img) + '" alt="' + esc(carName) + '">' : '<div class="cb-img ph">' + carFallbackSvg(carName) + '<span>' + esc(carShort) + '</span></div>') +
        '<div class="cb-meta">' +
          '<b>' + esc(carShort) + '</b>' +
          '<span>' + esc(trackShort) + '</span>' +
          '<em>' + esc([r.n ? r.n + ' drives' : '', r.ago || ''].filter(Boolean).join(DOT)) + '</em>' +
        '</div>' +
      '</button>';
    }).join('');
    grid.querySelectorAll('img.cb-img').forEach(im => {
      im.onerror = () => {
        const d2 = document.createElement('div');
        d2.className = 'cb-img ph';
        d2.innerHTML = carFallbackSvg(im.alt) + '<span>' + esc(im.alt || 'CAR') + '</span>';
        im.replaceWith(d2);
      };
    });
  },

  // ---------------- TAB 3: PRO LIVERY GARAGE ----------------
  drawLivery(body) {
    const lv = G.liv || {}, act = lv.active || {}, files = act.files || [];
    const installed = lv.installed || [];
    const tp = (G.cat && G.cat.tradingPaints) || {};
    const tpInstalled = tp.installed != null ? !!tp.installed : !!lv.tradingPaints;
    const tpRunning = !!tp.running;
    const custId = lv.custId || (G.cat && G.cat.custId) || '845527', activeFile = 'car_' + custId + '.tga';
    const img = resolveCarImage(act.car, act.path, G.carKeys);
    const swatches = parseSwatches(act.design);
    const catItems = (G.cat && (G.cat.liveries || G.cat.items || G.cat.packs)) || [];
    const safeHex = h => /^#[0-9a-f]{6}$/i.test(String(h || '').trim()) ? String(h).trim() : '';

    // Build local .tga cards: active car first if loaded, otherwise all installed car folders across Peter's garage.
    const localCards = [];
    if (files.length && act.path) {
      files.filter(f => !/_spec\.tga$/i.test(f) && !/^car_spec_/i.test(f)).forEach(f => {
        const isAct = f.toLowerCase() === activeFile.toLowerCase();
        const stem = f.replace(/\.tga$/i, '');
        const hasSpec = files.some(x => x.toLowerCase() === (stem + '_spec.tga').toLowerCase() || (isAct && x.toLowerCase() === ('car_spec_' + custId + '.tga').toLowerCase()));
        localCards.push({ folder: act.path, file: f, stem, isAct, hasSpec });
      });
    } else if (installed.length) {
      installed.forEach(g => {
        const fl = g.files || [];
        fl.filter(f => !/_spec\.tga$/i.test(f) && !/^car_spec_/i.test(f)).forEach(f => {
          const base = f.split(/[\\/]/).pop();
          const isAct = base.toLowerCase() === activeFile.toLowerCase();
          const stem = base.replace(/\.tga$/i, '');
          const hasSpec = fl.some(x => x.toLowerCase().endsWith((stem + '_spec.tga').toLowerCase()) || (isAct && x.toLowerCase().endsWith(('car_spec_' + custId + '.tga').toLowerCase())));
          localCards.push({ folder: g.path, file: f, stem, isAct, hasSpec });
        });
      });
    }

    body.innerHTML =
      '<div class="lv-wrap">' +
        '<div class="lv-top">' +
          '<div class="lv-showcase">' +
            (img ? '<img class="lv-img" src="' + esc(img) + '" alt="">' : '<div class="lv-img ph">' + carFallbackSvg(act.car) + '<span>' + esc(fixUtf8(act.car || 'NO ACTIVE CAR IN SIM')) + '</span></div>') +
            '<div class="lv-info">' +
              '<span class="k">ACTIVE CAR PAINT SHOP</span>' +
              '<b>' + esc(fixUtf8(act.car || 'Load a car in iRacing or browse local paints')) + '</b>' +
              '<span>' + esc([act.path ? 'paint\\' + act.path : '', act.num ? '#' + act.num : '', 'CUST ID ' + custId].filter(Boolean).join(DOT)) + '</span>' +
              (swatches.length
                ? '<div class="lv-swatches">' + swatches.map((hx, i) => '<span class="lv-sw"><i style="background:#' + hx + '"></i>COLOR ' + (i + 1) + '</span>').join('') + '</div>'
                : '<div class="lv-swatches"><span class="lv-sw">PAINT SHOP READY</span></div>') +
            '</div>' +
          '</div>' +
          '<div class="lv-tp">' +
            '<span class="k">TRADING PAINTS</span>' +
            '<b class="' + (tpInstalled ? 'ok' : 'warn') + '">' + (tpRunning ? 'RUNNING' : tpInstalled ? 'INSTALLED' : 'NOT INSTALLED') + '</b>' +
            '<span>' + (lv.folders || 0) + ' CAR FOLDERS · ' + (lv.tgaCount || 0) + ' TGA FILES</span>' +
            '<div class="lv-tp-acts">' +
              (tpInstalled
                ? '<button type="button" class="btn" data-c="liverypack" data-a="tp_launch">' + (tpRunning ? 'OPEN TRADING PAINTS' : 'LAUNCH TRADING PAINTS') + '</button>'
                : '<button type="button" class="btn gold" data-c="liverypack" data-a="tp_launch">INSTALL TRADING PAINTS</button>') +
            '</div>' +
          '</div>' +
        '</div>' +
        (G.livStatus ? '<div class="lv-status">' + esc(G.livStatus) + '</div>' : '') +

        '<div class="grg-split lv-split">' +
          '<div class="grg-main">' +
            '<div class="rail-h"><span>LOCAL .TGA LIVERIES' + (act.path ? ' · ' + esc(act.path.toUpperCase()) : localCards.length ? ' · ' + localCards.length + ' INSTALLED ACROSS GARAGE' : '') + '</span><em>1-CLICK LIVE SDK RELOAD</em></div>' +
            (localCards.length
              ? '<div class="lv-grid">' + localCards.map(c =>
                  '<div class="lv-card' + (c.isAct ? ' on' : '') + '">' +
                    '<div class="lv-card-top"><b>' + esc(c.isAct ? c.folder : c.stem) + '</b>' + (c.isAct ? '<span class="of-b ok">ACTIVE</span>' : '') + '</div>' +
                    '<div class="lv-card-tags"><span class="of-b">' + esc(c.folder.toUpperCase()) + '</span><span class="of-b">.TGA</span>' + (c.hasSpec ? '<span class="of-b wx">SPEC MAP</span>' : '') + '</div>' +
                    '<button type="button" class="btn ' + (c.isAct ? 'ghost' : 'gold') + ' sm" data-c="livery" data-a="apply:' + esc(c.folder + '|' + c.file) + '">' + (c.isAct ? 'RELOAD LIVE' : 'APPLY LIVE') + '</button>' +
                  '</div>'
                ).join('') + '</div>'
              : '<div class="grg-empty">No .tga files found yet. Drop any .tga into ' + esc(lv.paintDir || 'Documents\\iRacing\\paint') + ' or click APPLY on any Pro Livery on the right.</div>') +
          '</div>' +

          '<aside class="grg-rail">' +
            '<div class="rail-h"><span>1-CLICK DOWNLOAD PRO LIVERIES</span></div>' +
            '<div class="lv-dl-form">' +
              '<input id="grgDlUrl" class="grg-input" type="url" placeholder="Paste HTTPS .tga URL..." value="' + esc(G.dlUrl) + '">' +
              '<input id="grgDlCar" class="grg-input" type="text" placeholder="Car folder (defaults to active car)" value="' + esc(G.dlCar || act.path || '') + '">' +
              '<button type="button" class="btn gold" id="grgDlBtn">DOWNLOAD &amp; APPLY LIVE</button>' +
            '</div>' +
            '<div class="lv-packs">' +
              (catItems.length
                ? catItems.map(p => {
                    const sws = [safeHex(p.baseHex), safeHex(p.accentHex), safeHex(p.stripeHex)].filter(Boolean);
                    const carLabel = p.carPath === '*' ? 'All Cars' : (p.carPath || p.car || p.folder || '');
                    return '<div class="cov-row">' +
                      '<div class="cov-info">' +
                        '<div class="lv-pack-top">' +
                          (sws.length ? '<span class="lv-pack-sw">' + sws.map(c => '<i style="background:' + c + '"></i>').join('') + '</span>' : '') +
                          '<b>' + esc(p.name || p.title || p.id || 'Pro Livery') + '</b>' +
                        '</div>' +
                        '<span>' + esc([p.team || p.author || '', p.series || '', p.finish ? p.finish.toUpperCase() : '', carLabel].filter(Boolean).join(DOT)) + '</span>' +
                      '</div>' +
                      '<button type="button" class="btn sm" data-dl-url="' + esc(p.id || p.url || '') + '" data-dl-car="' + esc(p.carPath || p.folder || '') + '">APPLY</button>' +
                    '</div>';
                  }).join('')
                : '<div class="grg-empty">Paste any direct HTTPS .tga URL above to install straight into your iRacing paint folder and reload live.</div>') +
            '</div>' +
          '</aside>' +
        '</div>' +
      '</div>';
  }
};

export const Garage = G;
export default {
  name: 'garage', title: 'GARAGE',
  mount(el, ctx) { G.mount(el, ctx); },
  unmount() { G.unmount(); }
};
