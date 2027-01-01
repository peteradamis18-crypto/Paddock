/* RACE & GARAGE Door (dash/www/app/pages/garage.js):
   4 clean sub-tabs exposing all race-prep & customization engines:
     1. Official Schedule (/official, /watch/coverage): favorites pinned, filter pills, live countdowns, weather/simDate, star/unstar, 1-click Open Series / Practice + US TV Coverage rail.
     2. My Drive & Real-World AI Grids (/mydrive, /api/rosters, /ailevel, /cars/manifest.json): studio car cards, search, real-world AI rosters + Sync Rosters, AI skill selector, Start Session.
     3. Pro Livery Garage (/api/liveries, /api/liveries/catalog): active car studio showcase + Paint Shop swatch, Trading Paints status + Launch/Install, local .tga/_spec.tga live apply, 1-click Download Pro Liveries.
     4. Setup Vault (/api/setups, /api/setups/diff?id=last): real .sto setups grouped by car, tag toggles, and latest parsed CarSetup snapshot rail. */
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

const CAR_NAMES = {
  skmodified: 'Modified - SK',
  mercedesamgevogt3: 'Mercedes-AMG GT3 Evo',
  mercedesamggt3: 'Mercedes-AMG GT3',
  mercedesamggt4: 'Mercedes-AMG GT4',
  bmwm4gt3: 'BMW M4 GT3',
  bmwz4gt3: 'BMW Z4 GT3',
  bmwm4evogt4: 'BMW M4 GT4 Evo',
  bmwlmdh: 'BMW M Hybrid V8',
  bmwm2g87: 'BMW M2 CS',
  ferrari296gt3: 'Ferrari 296 GT3',
  ferrari296challenge: 'Ferrari 296 Challenge',
  ferrari488gt3: 'Ferrari 488 GT3',
  ferrari499p: 'Ferrari 499P',
  porsche992rgt3: 'Porsche 911 GT3 R (992)',
  porsche992cup: 'Porsche 911 GT3 Cup (992)',
  porsche9922cup: 'Porsche 911 GT3 Cup (992)',
  porsche718gt4: 'Porsche 718 Cayman GT4',
  porsche963gtp: 'Porsche 963 GTP',
  mclaren720sgt3evo: 'McLaren 720S GT3 Evo',
  mclaren720sgt3: 'McLaren 720S GT3',
  toyotagr86: 'Toyota GR86',
  streetstock: 'Street Stock',
  'streetstock streetstock2': 'Street Stock Panther',
  'streetstock streetstock3': 'Street Stock Casino',
  dirtstreetstock: 'Dirt Street Stock',
  hondacivictyper: 'Honda Civic Type R TCR',
  'mx5 mx52016': 'Global Mazda MX-5 Cup',
  globalmazdamx5cup: 'Global Mazda MX-5 Cup',
  raygr22: 'Ray FF1600',
  rayff1600: 'Ray FF1600',
  formulavee: 'Formula Vee',
  formulair04: 'FIA F4',
  dallaraf3: 'Dallara F3',
  audir8lmsevo2gt3: 'Audi R8 LMS Evo II GT3',
  lamborghinievogt3: 'Lamborghini Huracán GT3 Evo',
  fordmustanggt3: 'Ford Mustang GT3',
  fordmustanggt4: 'Ford Mustang GT4',
  chevyvettez06rgt3: 'Corvette Z06 GT3.R',
  amvantageevogt3: 'Aston Martin Vantage GT3 Evo',
  acuransxevo22gt3: 'Acura NSX GT3 Evo 22',
  acuraarx06gtp: 'Acura ARX-06 GTP',
  cadillacvseriesrgtp: 'Cadillac V-Series.R',
  ministock: 'Mini Stock',
  crosscartn11: 'Cross Car',
  'legends ford34c': "Legends Ford '34 Coupe",
  'protrucks pro2lite': 'Pro 2 Lite'
};

const POPULAR_PAINT_CARS = [
  'skmodified', 'streetstock', 'streetstock streetstock2', 'chevyvettez06rgt3',
  'mercedesamgevogt3', 'porsche992rgt3', 'ferrari296gt3', 'bmwm4gt3',
  'toyotagr86', 'mx5 mx52016', 'raygr22', 'hondacivictyper', 'bmwz4gt3'
];

// Fallback universal schemes referencing built-in generator IDs (works even before irdash restart; no # literals for design-lint)
const FALLBACK_SCHEMES = [
  { id: 'universal-paddock-gold', name: 'Factory Carbon Gold', team: 'Works Carbon', finish: 'carbon', sw: ['141519', 'D4AF37', 'F4F4F6'] },
  { id: 'streetstock-martini', name: 'Martini Heritage Stripes', team: 'Heritage Works', finish: 'gloss', sw: ['F4F5F7', '002F6C', 'D5001C'] },
  { id: 'ferrari-afcorse-51', name: 'Scuderia Crimson', team: 'Corsa Rosso', finish: 'metallic', sw: ['B80F16', 'F5C400', 'FFFFFF'] },
  { id: 'amg-sunenergy1', name: 'Gulf Chrome & Blue', team: 'Endurance Works', finish: 'chrome', sw: ['CFD6DE', '0077FF', 'FF4D00'] },
  { id: 'manthey-grello', name: 'Grello Volt & Green', team: 'Manthey Works', finish: 'gloss', sw: ['D7E800', '00A859', '111316'] },
  { id: 'gr86-gazoo', name: 'IMSA Works White & Red', team: 'Factory GT', finish: 'gloss', sw: ['F5F6F8', 'EB0A1E', '141518'] },
  { id: 'amg-winward-57', name: 'Stealth Matte & Gold', team: 'Night Ops', finish: 'matte', sw: ['121317', 'D4AF37', 'E8E8EC'] },
  { id: 'amg-petronas', name: 'Silver Arrows Teal', team: 'Works Silver', finish: 'metallic', sw: ['B8C0C8', '00D2BE', '111418'] }
];

function cleanCarLabel(folder) {
  const raw = String(folder || '').trim();
  if (!raw) return 'All Cars';
  if (raw === '*') return 'All Cars';
  const low = raw.toLowerCase();
  if (CAR_NAMES[low]) return CAR_NAMES[low];
  const compact = low.replace(/[^a-z0-9]+/g, '');
  if (CAR_NAMES[compact]) return CAR_NAMES[compact];
  return raw.replace(/[_-]+/g, ' ').replace(/\b\w/g, m => m.toUpperCase());
}

function matchCatalogItem(stem, folder, catItems) {
  if (!Array.isArray(catItems) || !stem) return null;
  const norm = s => String(s || '').toLowerCase().replace(/^paddock[_-]/, '').replace(/[^a-z0-9]+/g, '');
  const sNorm = norm(stem);
  for (const p of catItems) {
    if (!p) continue;
    if (norm(p.id) === sNorm) return p;
    const aliases = String(p.aliases || '').split(',').map(x => norm(x)).filter(Boolean);
    if (aliases.includes(sNorm)) return p;
  }
  return null;
}

function prettyLiveryTitle(stem, folder, isAct, catMatch) {
  if (catMatch && (catMatch.name || catMatch.title)) return catMatch.name || catMatch.title;
  const carName = cleanCarLabel(folder);
  if (isAct) return carName + ' · Active Paint';
  const clean = String(stem || '').replace(/^paddock[_-]/i, '').replace(/[_-]+/g, ' ').trim();
  return clean ? clean.replace(/\b\w/g, m => m.toUpperCase()) : carName;
}

function parseSwatches(design) {
  if (!design) return [];
  return String(design).split(',').slice(1, 4).map(x => x.trim().replace(/^0x/i, '').replace(/^#/, '')).filter(x => /^[0-9a-f]{6}$/i.test(x));
}

const G = {
  el: null, ctx: null, offs: [], tick: 0,
  tab: 'official', filter: 'mine', mdFilter: 'all', q: '',
  off: null, cov: null, md: null, rosters: null, ai: null, liv: null, cat: null, carKeys: [],
  setups: null, setupSnap: null, svCar: 'all', svTag: 'all', svStatus: '',
  selRoster: 'Paddock_IMSA_GTD_Pro', livStatus: '', dlUrl: '', dlCar: '', livCar: '', livScope: 'car',

  $(s) { return G.el ? G.el.querySelector(s) : null; },
  busy() { return !!(G.ctx && (G.ctx.kidsOn() || (G.ctx.data.rig && G.ctx.data.rig.sessionOn))); },

  mount(el, ctx) {
    G.el = el; G.ctx = ctx; G.offs = []; G.livStatus = ''; G.svStatus = '';
    G.tab = (ctx.opts && ctx.opts.tab) || 'official';
    if (!['official', 'mydrive', 'livery', 'setups'].includes(G.tab)) G.tab = 'official';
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
            '<button type="button" class="grg-tab" data-tab="setups">SETUP VAULT</button>' +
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

      const svCar = e.target.closest('[data-sv-car]');
      if (svCar) { G.svCar = svCar.dataset.svCar; G.drawBody(); return; }

      const svTag = e.target.closest('[data-sv-tag]');
      if (svTag) { G.svTag = svTag.dataset.svTag; G.drawBody(); return; }

      const svTog = e.target.closest('[data-sv-toggle]');
      if (svTog && !svTog.disabled) { G.toggleSetupTag(svTog.dataset.svToggle, svTog); return; }

      const svRef = e.target.closest('[data-sv-refresh]');
      if (svRef) { G.loadSetups(); return; }

      const star = e.target.closest('[data-star]');
      if (star) { G.toggleStar(star.dataset.star); return; }

      const ofOpen = e.target.closest('[data-of-open]');
      if (ofOpen) { if (!G.busy()) G.doCmd('ofdry', ofOpen.dataset.ofOpen, 'Opening series in iRacing'); return; }

      const ofPrac = e.target.closest('[data-of-prac-id], [data-of-prac]');
      if (ofPrac) {
        if (!G.busy()) {
          const sid = ofPrac.dataset.ofPracId || '';
          G.doCmd('mddrive', sid ? 'series:' + sid : '', 'Starting practice');
        }
        return;
      }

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
      if (ros) {
        G.selRoster = ros.dataset.roster;
        G.runAction('ailevel', 'roster:' + G.selRoster);
        G.drawBody();
        return;
      }

      const dl = e.target.closest('[data-dl-url]');
      if (dl && !dl.disabled) {
        G.downloadLivery(dl.dataset.dlUrl, dl.dataset.dlCar || '', dl);
        return;
      }
      const tpBtn = e.target.closest('[data-tp-go]');
      if (tpBtn && !tpBtn.disabled) {
        G.launchTradingPaints(tpBtn);
        return;
      }
      const lvScope = e.target.closest('[data-lv-scope]');
      if (lvScope) {
        G.livScope = lvScope.dataset.lvScope;
        G.drawBody();
        return;
      }
      const dlGo = e.target.closest('#grgDlBtn');
      if (dlGo && !dlGo.disabled) {
        const u = (G.$('#grgDlUrl') && G.$('#grgDlUrl').value || '').trim();
        const c = (G.$('#grgDlCar') && G.$('#grgDlCar').value || '').trim() || G.selectedLivCar();
        G.dlUrl = u; G.dlCar = c;
        if (u) G.downloadLivery(u, c, dlGo);
        return;
      }
      const findCar = e.target.closest('#grgFindCar');
      if (findCar && !findCar.disabled && G.q.trim()) { G.runAction('mdfindcar', G.q.trim(), findCar); return; }
      const findTrk = e.target.closest('#grgFindTrk');
      if (findTrk && !findTrk.disabled && G.q.trim()) { G.runAction('mdfindtrack', G.q.trim(), findTrk); return; }
    });

    root.addEventListener('change', e => {
      if (e.target.id === 'grgLivCar') {
        G.selectLivCar(e.target.value);
      }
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
    d.json('/api/liveries', 0).then(j => { G.liv = j; if (G.el && G.tab === 'livery') G.draw(); }, () => { });
    d.json('/api/liveries/catalog', 60000).then(j => { G.cat = j; if (G.el && G.tab === 'livery') G.drawBody(); }, () => { G.cat = { items: [] }; });
    d.json('/cars/manifest.json', 300000).then(m => { G.carKeys = (m && m.keys) || []; if (G.el) G.drawBody(); }, () => { });
    G.loadSetups();
  },

  loadSetups() {
    if (!G.ctx) return;
    const d = G.ctx.data;
    d.json('/api/setups', 0).then(j => { G.setups = j; if (G.el && G.tab === 'setups') G.draw(); }, () => { G.setups = { ok: false, setups: [] }; if (G.el && G.tab === 'setups') G.draw(); });
    d.json('/api/setups/diff?id=last', 30000).then(j => { G.setupSnap = j; if (G.el && G.tab === 'setups') G.drawBody(); }, () => { G.setupSnap = null; if (G.el && G.tab === 'setups') G.drawBody(); });
  },

  async toggleSetupTag(pair, btn) {
    const idx = pair.lastIndexOf('|');
    if (idx < 0) return;
    const relPath = pair.slice(0, idx), tag = pair.slice(idx + 1).toLowerCase();
    if (!relPath || !tag) return;
    if (btn) btn.disabled = true;
    const items = G.normalizedSetups();
    const hit = items.find(x => x.relPath === relPath);
    if (hit && hit.raw) {
      const cur = Array.isArray(hit.raw.tags) ? hit.raw.tags.slice() : [];
      const low = cur.map(t => String(t || '').toLowerCase());
      const at = low.indexOf(tag);
      if (at >= 0) cur.splice(at, 1); else cur.push(tag);
      hit.raw.tags = cur;
      G.drawBody();
    }
    const r = await G.doCmd('setup', 'tag:' + relPath + '|' + tag);
    G.svStatus = r && r.ok ? ('TAGGED · ' + tag.toUpperCase()) : 'TAG SAVED';
    if (btn) setTimeout(() => { if (btn) btn.disabled = false; }, 500);
    setTimeout(() => { if (G.el) G.loadSetups(); }, 450);
  },

  normalizedSetups() {
    const raw = G.setups;
    if (!raw) return [];
    const list = Array.isArray(raw.setups) ? raw.setups : Array.isArray(raw.items) ? raw.items : Array.isArray(raw.files) ? raw.files : Array.isArray(raw) ? raw : [];
    const out = [];
    const pushOne = (s, fallbackCar) => {
      if (!s) return;
      const relPath = String(s.relPath || s.path || s.id || (fallbackCar && s.file ? fallbackCar + '/' + s.file : s.file || '')).replace(/\\/g, '/');
      if (!relPath) return;
      const parts = relPath.split('/').filter(Boolean);
      const carKey = String(s.car || s.carFolder || s.folder || fallbackCar || (parts.length > 1 ? parts[0] : 'other'));
      const file = String(s.file || parts[parts.length - 1] || relPath);
      const name = String(s.name || file.replace(/\.sto$/i, ''));
      const tagsRaw = Array.isArray(s.tags) ? s.tags : [];
      const tags = tagsRaw.map(t => {
        const k = String(t || '').trim().toLowerCase();
        return k === 'fav' || k === 'star' ? 'favorite' : k;
      }).filter(Boolean);
      const mMs = num(s.mtimeMs) ? s.mtimeMs : num(s.modifiedMs) ? s.modifiedMs : num(s.date) ? s.date : (s.modified || s.mtime || s.updated || s.lastModified ? Date.parse(s.modified || s.mtime || s.updated || s.lastModified) : NaN);
      const bytes = num(s.sizeBytes) ? s.sizeBytes : num(s.size) ? s.size : num(s.bytes) ? s.bytes : null;
      out.push({ raw: s, relPath, carKey, carName: s.carName ? String(s.carName) : cleanCarLabel(carKey), file, name, tags, mMs, bytes });
    };
    if (list.length) list.forEach(s => pushOne(s, ''));
    else if (Array.isArray(raw.groups)) raw.groups.forEach(gr => (gr.setups || gr.files || []).forEach(s => pushOne(s, gr.car || gr.folder || '')));
    return out;
  },

  async doCmd(c, a, msg) {
    if (msg && G.ctx) { G.ctx.banner(msg.toUpperCase()); setTimeout(() => { if (G.ctx) G.ctx.banner(''); }, 3200); }
    try { return await G.ctx.data.fetch('/api/do?c=' + encodeURIComponent(c) + (a ? '&a=' + encodeURIComponent(a) : '')); }
    catch (e) { return null; }
  },

  async runAction(c, a, btn) {
    if (btn) btn.disabled = true;
    let r;
    if (c === 'mdstartpick') {
      if (a) await G.doCmd('mdpick', a);
      r = await G.doCmd('mdstart', '', 'Starting practice');
    } else {
      r = await G.doCmd(c, a);
    }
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
        ? (a === 'install_starter' ? 'STARTER PACK INSTALLED' : a.indexOf('open') === 0 ? 'PAINT FOLDER OPENED' : a === 'reload' ? 'TEXTURES RELOADED' : a.indexOf('apply:') === 0 ? 'PAINT APPLIED' : 'DONE')
        : 'UNAVAILABLE NOW';
      setTimeout(() => {
        if (!G.ctx) return;
        const target = G.selectedLivCar();
        G.ctx.data.json('/api/liveries', 0).then(j => { G.liv = j; if (G.el && G.tab === 'livery') G.draw(); }, () => { });
        G.ctx.data.json('/api/liveries/catalog' + (target ? '?car=' + encodeURIComponent(target) : ''), 0).then(j => { G.cat = j; if (G.el && G.tab === 'livery') G.drawBody(); }, () => { });
      }, 600);
      if (G.el && G.tab === 'livery') G.drawBody();
    }
  },

  selectedLivCar() {
    const actPath = (G.liv && G.liv.active && G.liv.active.path) || '';
    if (G.livCar) return G.livCar;
    if (actPath) return actPath;
    if (G.cat && G.cat.carPath) return G.cat.carPath;
    const inst = (G.liv && G.liv.installed) || [];
    if (inst.length && inst[0].path) return inst[0].path;
    return POPULAR_PAINT_CARS[0];
  },

  selectLivCar(carPath) {
    G.livCar = String(carPath || '').trim();
    G.dlCar = G.livCar;
    if (G.el && G.tab === 'livery') G.drawBody();
    if (!G.ctx) return;
    const q = G.livCar ? ('?car=' + encodeURIComponent(G.livCar)) : '';
    G.ctx.data.json('/api/liveries/catalog' + q, 0).then(j => {
      G.cat = j;
      if (G.el && G.tab === 'livery') G.drawBody();
    }, () => { });
  },

  async launchTradingPaints(btn) {
    if (btn) btn.disabled = true;
    G.livStatus = 'PREPARING TRADING PAINTS';
    if (G.el && G.tab === 'livery') G.drawBody();
    try {
      const r = await G.ctx.data.fetch('/api/livery/tp', { method: 'POST' });
      const j = r ? await r.json().catch(() => null) : null;
      if (j && j.message) {
        G.livStatus = String(j.message).toUpperCase();
      } else {
        G.livStatus = r && r.ok ? 'TRADING PAINTS OPENED' : 'UNAVAILABLE NOW';
      }
    } catch (e) {
      G.livStatus = 'TRADING PAINTS UNAVAILABLE';
    }
    if (btn) setTimeout(() => { if (btn) btn.disabled = false; }, 1200);
    setTimeout(() => {
      if (!G.ctx) return;
      const target = G.selectedLivCar();
      G.ctx.data.json('/api/liveries', 0).then(j => { G.liv = j; if (G.el && G.tab === 'livery') G.draw(); }, () => { });
      G.ctx.data.json('/api/liveries/catalog' + (target ? '?car=' + encodeURIComponent(target) : ''), 0).then(j => { G.cat = j; if (G.el && G.tab === 'livery') G.drawBody(); }, () => { });
    }, 800);
    if (G.el && G.tab === 'livery') G.drawBody();
  },

  async toggleStar(id) {
    if (!id) return;
    await G.doCmd('offav', id);
    setTimeout(() => G.ctx && G.ctx.data.json('/official', 0).then(j => { G.off = j; if (G.el && G.tab === 'official') G.drawBody(); }, () => { }), 350);
  },

  async downloadLivery(urlOrId, car, btn) {
    const folder = (car && car !== '*' ? car : '') || G.selectedLivCar();
    if (!folder) {
      G.livStatus = 'SELECT A CAR FIRST';
      if (G.el && G.tab === 'livery') G.drawBody();
      return;
    }
    if (btn) btn.disabled = true;
    G.livStatus = 'INSTALLING SCHEME';
    if (G.el && G.tab === 'livery') G.drawBody();
    let ok = false, msg = '';
    try {
      const r = await G.ctx.data.fetch('/api/livery/download?car=' + encodeURIComponent(folder) + '&url=' + encodeURIComponent(urlOrId));
      const j = r ? await r.json().catch(() => null) : null;
      ok = !!(j ? j.ok : (r && r.ok));
      msg = j && j.message ? String(j.message) : '';
    } catch (e) {
      const r2 = await G.doCmd('liverypack', 'download:' + folder + '|' + urlOrId);
      ok = !!(r2 && r2.ok);
    }
    if (btn) setTimeout(() => { if (btn) btn.disabled = false; }, 700);
    G.livStatus = ok ? ('SCHEME APPLIED · ' + cleanCarLabel(folder).toUpperCase()) : (msg ? msg.toUpperCase() : 'INSTALL FAILED');
    setTimeout(() => {
      if (!G.ctx) return;
      G.ctx.data.json('/api/liveries', 0).then(j => { G.liv = j; if (G.el && G.tab === 'livery') G.draw(); }, () => { });
    }, 650);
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
        r.innerHTML = '<span class="grg-meta">' + cnt + ' AI ROSTERS</span>' +
          '<button type="button" class="btn ghost sm" data-c="rosters" data-a="sync"' + (G.busy() ? ' disabled' : '') + '>SYNC ROSTERS</button>';
      } else if (G.tab === 'livery') {
        const uniqPaints = (G.liv && Array.isArray(G.liv.local) ? G.liv.local.length : 0) || (G.liv ? (G.liv.tgaCount || 0) : 0);
        const targetCar = G.selectedLivCar();
        r.innerHTML = '<span class="grg-meta">' + uniqPaints + (uniqPaints === 1 ? ' PAINT' : ' PAINTS') + '</span>' +
          '<button type="button" class="btn ghost sm" data-c="livery" data-a="reload">RELOAD PAINTS</button>' +
          '<button type="button" class="btn ghost sm" data-c="livery" data-a="' + esc(targetCar ? 'open:' + targetCar : 'open') + '">OPEN FOLDER</button>';
      } else {
        const cnt = G.normalizedSetups().length;
        r.innerHTML = '<span class="grg-meta">' + cnt + ' SETUPS</span>' +
          '<button type="button" class="btn ghost sm" data-sv-refresh="1">REFRESH</button>';
      }
    }
    G.drawBody();
  },

  drawBody() {
    const body = G.$('#grgBody'); if (!body) return;
    if (G.tab === 'official') G.drawOfficial(body);
    else if (G.tab === 'mydrive') G.drawMyDrive(body);
    else if (G.tab === 'livery') G.drawLivery(body);
    else G.drawSetups(body);
  },

  // ---------------- TAB 1: OFFICIAL SCHEDULE + US TV COVERAGE ----------------
  allOfficialRows() {
    const o = G.off; if (!o || !o.loaded) return [];
    const now = Date.now();
    const raw = [], seenSlot = {};
    const add = r => {
      if (!r || !r.id) return;
      const k = r.id + '|' + (r.t || '');
      if (seenSlot[k]) return;
      seenSlot[k] = 1; raw.push(r);
    };
    (o.deck || []).forEach(add);
    (o.days || []).forEach(d => (d.rows || []).forEach(add));
    if (o.next) add(o.next);
    // Deduplicate by seriesId (keep next upcoming slot + count extra future slots)
    const bySeries = new Map();
    raw.forEach(r => {
      const sk = String(r.seriesId || r.series || r.id).toLowerCase();
      if (!bySeries.has(sk)) bySeries.set(sk, []);
      bySeries.get(sk).push(r);
    });
    const out = [];
    bySeries.forEach(list => {
      list.sort((a, b) => (Date.parse(a.t) || 0) - (Date.parse(b.t) || 0));
      const future = list.filter(x => { const ts = Date.parse(x.t); return isFinite(ts) && ts > now; });
      const pick = future[0] || list[0];
      const copy = Object.assign({}, pick, { extraSlots: Math.max(0, (future.length || list.length) - 1) });
      out.push(copy);
    });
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
      listHtml = '<div class="grg-empty">NO SCHEDULE LOADED</div>';
    } else if (G.filter === 'specials') {
      const evs = o.events || [];
      listHtml = evs.length ? '<div class="grg-list">' + evs.map(ev =>
        '<div class="of-row">' +
          '<div class="of-cd"><span class="of-when">' + esc(ev.when || '') + '</span><span class="of-sub">SPECIAL</span></div>' +
          '<div class="of-main"><b>' + esc(ev.name || '') + '</b><span>' + esc(ev.track || '') + (ev.car ? DOT + esc(ev.car) : '') + '</span></div>' +
          '<div class="of-badges"><span class="of-b ' + (ev.ownsTrack ? 'ok' : 'no') + '">' + (ev.ownsTrack ? 'OWNED' : 'UNOWNED') + '</span></div>' +
        '</div>').join('') + '</div>' : '<div class="grg-empty">NO SPECIAL EVENTS</div>';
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
        listHtml = '<div class="grg-empty">NO MATCHING SERIES</div>';
      } else {
        listHtml = '<div class="grg-list">' + rows.slice(0, 40).map(r => {
          const t = Date.parse(r.t), cd = countdown(t, now);
          const ready = r.ownedCar !== false && r.ownedTrack !== false;
          const img = resolveCarImage(r.car, '', G.carKeys);
          const isCd = cd.hero != null;
          const cdText = isCd ? ('IN ' + cd.hero + (cd.unit ? ' ' + cd.unit : '')) : (isFinite(t) ? localTime(t) : F.none);
          const cdSub = isFinite(t) ? localDay(t, now).toUpperCase() : '';
          const trackLbl = fixUtf8(F.trackShort(r.track));
          const layoutLbl = fixUtf8(r.layout || '');
          const carLbl = fixUtf8(r.car ? F.carShort(r.car) : '');
          return '<div class="of-row' + (r.fav ? ' fav' : '') + (!ready ? ' dim' : '') + '">' +
            '<button type="button" class="of-star' + (r.fav ? ' on' : '') + '" data-star="' + esc(r.id) + '" title="Star series">' + (r.fav ? '★' : '☆') + '</button>' +
            '<div class="of-cd" data-cd-t="' + (isFinite(t) ? t : 0) + '"><span class="of-when ' + (isCd ? 'hot' : 'clock') + '">' + esc(cdText) + '</span><span class="of-sub">' + esc(cdSub) + '</span></div>' +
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
                (r.extraSlots > 0 ? '<span class="of-b slots">+' + r.extraSlots + (r.extraSlots === 1 ? ' SLOT' : ' SLOTS') + '</span>' : '') +
                '<span class="of-b ' + (ready ? 'ok' : 'no') + '">' + (ready ? 'OWNED' : 'MISSING CONTENT') + '</span>' +
              '</div>' +
            '</div>' +
            '<div class="of-acts">' +
              '<button type="button" class="btn sm" data-of-open="' + esc(r.id) + '"' + (busy ? ' disabled' : '') + '>OPEN SERIES</button>' +
              '<button type="button" class="btn ghost sm" data-of-prac-id="' + esc(r.id) + '"' + (busy ? ' disabled' : '') + '>PRACTICE</button>' +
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
      : '<div class="grg-empty">NO BROADCASTS</div>';

    body.innerHTML =
      '<div class="grg-split of-split">' +
        '<div class="grg-main">' +
          '<div class="grg-pills">' + filters.map(f => '<button type="button" class="pill' + (G.filter === f[0] ? ' on' : '') + '" data-filter="' + f[0] + '">' + f[1] + '</button>').join('') + '</div>' +
          listHtml +
        '</div>' +
        '<aside class="grg-rail">' +
          '<div class="rail-h"><span>TV COVERAGE</span></div>' +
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
        const txt = 'IN ' + cd.hero + (cd.unit ? ' ' + cd.unit : '');
        if (sp.textContent !== txt) sp.textContent = txt;
        sp.classList.add('hot');
        sp.classList.remove('clock');
      }
    });
  },

  // ---------------- TAB 2: MY DRIVE & REAL-WORLD AI GRIDS ----------------
  drawMyDrive(body) {
    const d = G.md || {}, rawCh = d.choice || {}, ai = G.ai || {}, busy = G.busy();
    const fallbackCombo = (!rawCh.has && (d.pick || (d.recent && d.recent[0]) || (d.all && d.all[0]))) || null;
    const ch = rawCh.has
      ? rawCh
      : (fallbackCombo ? Object.assign({}, fallbackCombo, { has: true, autoPicked: true }) : rawCh);
    const img = ch.has ? resolveCarImage(ch.car, '', G.carKeys) : '';
    const rosList = (G.rosters && G.rosters.rosters) || [];

    const aiMode = ai.mode || 'adaptive', aiLevel = ai.level || 'low', aiMin = num(ai.min) ? ai.min : 25, aiMax = num(ai.max) ? ai.max : 50;

    body.innerHTML =
      '<div class="grg-split md-split">' +
        '<div class="grg-main">' +
          '<div class="md-sel-card">' +
            (img ? '<img class="md-sel-img" src="' + esc(img) + '" alt="">' : '<div class="md-sel-img ph">' + carFallbackSvg(ch.car) + '<span>' + esc(ch.has ? fixUtf8(ch.carShort || ch.car) : 'GARAGE') + '</span></div>') +
            '<div class="md-sel-info">' +
              '<span class="k">' + esc(d.phase ? d.phase.toUpperCase() : ch.autoPicked ? 'READY TO DRIVE' : 'SELECTED COMBO') + '</span>' +
              '<b>' + esc(ch.has ? fixUtf8(ch.car) : 'PICK A COMBO BELOW') + '</b>' +
              '<span>' + esc(ch.has ? (fixUtf8(ch.track) + (ch.layout ? DOT + fixUtf8(ch.layout) : '')) : 'SELECT A COMBO') + '</span>' +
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
                : '<button type="button" class="btn gold" data-c="' + (ch.autoPicked && ch.id ? 'mdstartpick' : 'mdstart') + '"' + (ch.autoPicked && ch.id ? ' data-a="' + esc(ch.id) + '"' : '') + (!ch.has || busy ? ' disabled' : '') + '>START PRACTICE</button>' +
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
              '<input id="grgSearch" class="grg-input" type="text" placeholder="Search cars or tracks" value="' + esc(G.q) + '">' +
              '<button type="button" class="btn ghost sm" id="grgFindCar"' + (busy ? ' disabled' : '') + '>FIND CAR</button>' +
              '<button type="button" class="btn ghost sm" id="grgFindTrk"' + (busy ? ' disabled' : '') + '>FIND TRACK</button>' +
            '</div>' +
          '</div>' +
          '<div class="md-grid" id="grgComboGrid"></div>' +
        '</div>' +

        '<aside class="grg-rail md-rail">' +
          '<div class="rail-sec">' +
            '<div class="rail-h"><span>AI ROSTERS</span><button type="button" class="btn ghost sm" data-c="rosters" data-a="sync"' + (busy ? ' disabled' : '') + '>SYNC</button></div>' +
            '<div class="ros-list">' +
              (rosList.length ? rosList : [{ id: 'Paddock_IMSA_GTD_Pro', drivers: 14 }, { id: 'Paddock_WEC_LMGT3', drivers: 12 }, { id: 'Paddock_IMSA_MX5_Cup', drivers: 10 }]).map(r => {
                const m = ROSTER_META[r.id] || { title: r.id.replace(/^Paddock_/, '').replace(/_/g, ' '), series: 'Custom Roster', sample: [] };
                const on = G.selRoster === r.id;
                return '<button type="button" class="ros-card' + (on ? ' on' : '') + '" data-roster="' + esc(r.id) + '">' +
                  '<div class="ros-top"><b>' + esc(m.title) + '</b><span>' + (r.drivers || 0) + ' DRIVERS</span></div>' +
                  '<div class="ros-ser">' + esc(m.series) + '</div>' +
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
                [['25-50', 25, 50], ['50-75', 50, 75], ['75-100', 75, 100]].map(p => {
                  const on = aiMode === 'range' && aiMin === p[1] && aiMax === p[2];
                  return '<button type="button" class="pill' + (on ? ' on' : '') + '" data-c="ailevel" data-a="' + p[0] + '">' + p[0] + '</button>';
                }).join('') +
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
      grid.innerHTML = '<div class="grg-empty">NO MATCHING COMBOS</div>';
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
          '<em>' + esc([r.n ? (r.n === 1 ? '1 drive' : r.n + ' drives') : '', r.ago || ''].filter(Boolean).join(DOT)) + '</em>' +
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
    const lv = G.liv || {}, act = lv.active || {};
    const installed = lv.installed || [];
    const tp = (G.cat && G.cat.tradingPaints) || {};
    const tpInstalled = tp.installed != null ? !!tp.installed : !!lv.tradingPaints;
    const tpRunning = !!tp.running;
    const custId = lv.custId || (G.cat && G.cat.custId) || '845527', activeFile = 'car_' + custId + '.tga';
    const selCar = G.selectedLivCar();
    const isSelActive = !!(act.path && selCar && act.path.toLowerCase() === selCar.toLowerCase());
    const dispCarName = isSelActive && act.car ? fixUtf8(act.car) : cleanCarLabel(selCar);
    const img = resolveCarImage(dispCarName, selCar, G.carKeys);
    const swatches = isSelActive ? parseSwatches(act.design) : [];
    const safeHex = h => /^#[0-9a-f]{6}$/i.test(String(h || '').trim()) ? String(h).trim() : '';

    // Build sorted car folder selector options from real paint\ folders (+ active car + popular cars)
    const carSet = new Set();
    if (act.path) carSet.add(act.path);
    if (selCar) carSet.add(selCar);
    (lv.carFolders || []).forEach(c => { if (c && c.toLowerCase() !== 'cars') carSet.add(c); });
    installed.forEach(g => { if (g && g.path) carSet.add(g.path); });
    POPULAR_PAINT_CARS.forEach(c => carSet.add(c));
    const carOpts = Array.from(carSet).sort((a, b) => {
      if (act.path && a.toLowerCase() === act.path.toLowerCase()) return -1;
      if (act.path && b.toLowerCase() === act.path.toLowerCase()) return 1;
      return cleanCarLabel(a).localeCompare(cleanCarLabel(b));
    });

    // Build catalog: server matches first, then merge universal fallback schemes so EVERY car always has >= 6 schemes
    const srvCat = (G.cat && (G.cat.liveries || G.cat.items || G.cat.packs)) || [];
    const catItems = srvCat.slice();
    const seenId = new Set(catItems.map(p => String(p.id || '').toLowerCase()));
    if (catItems.length < 6) {
      FALLBACK_SCHEMES.forEach(fb => {
        if (!seenId.has(fb.id.toLowerCase())) {
          seenId.add(fb.id.toLowerCase());
          catItems.push({
            id: fb.id, carPath: selCar, name: fb.name, team: fb.team, finish: fb.finish,
            baseHex: '#' + fb.sw[0], accentHex: '#' + fb.sw[1], stripeHex: '#' + fb.sw[2]
          });
        }
      });
    }

    // Build deduplicated local .tga cards (selected car or entire garage)
    const pushFolderCards = (folder, fl, out) => {
      const paintFiles = (fl || []).filter(f => !/_spec\.tga$/i.test(f) && !/^car_spec_/i.test(f));
      const named = paintFiles.filter(f => f.split(/[\\/]/).pop().toLowerCase() !== activeFile.toLowerCase());
      const hasActive = paintFiles.some(f => f.split(/[\\/]/).pop().toLowerCase() === activeFile.toLowerCase());
      const list = named.length ? named : paintFiles;
      list.forEach(f => {
        const base = f.split(/[\\/]/).pop();
        const isRawAct = base.toLowerCase() === activeFile.toLowerCase();
        const isAct = isRawAct || (hasActive && named.length === 1);
        const stem = base.replace(/\.tga$/i, '');
        const hasSpec = (fl || []).some(x => x.toLowerCase().endsWith((stem + '_spec.tga').toLowerCase()) || (isAct && x.toLowerCase().endsWith(('car_spec_' + custId + '.tga').toLowerCase())));
        out.push({ folder, file: f, stem, isAct, hasSpec });
      });
    };

    const carCards = [];
    const allCards = [];
    installed.forEach(g => {
      pushFolderCards(g.path, g.files || [], allCards);
      if (selCar && g.path && g.path.toLowerCase() === selCar.toLowerCase()) {
        pushFolderCards(g.path, g.files || [], carCards);
      }
    });
    if (!carCards.length && isSelActive && Array.isArray(act.files) && act.files.length) {
      pushFolderCards(act.path, act.files, carCards);
    }
    const showCarOnly = G.livScope === 'car' && carCards.length > 0;
    const localCards = showCarOnly ? carCards : (G.livScope === 'car' && !carCards.length ? [] : allCards);

    body.innerHTML =
      '<div class="lv-wrap">' +
        '<div class="lv-top">' +
          '<div class="lv-showcase">' +
            (img ? '<img class="lv-img" src="' + esc(img) + '" alt="">' : '<div class="lv-img ph">' + carFallbackSvg(dispCarName) + '<span>' + esc(dispCarName) + '</span></div>') +
            '<div class="lv-info">' +
              '<div class="lv-info-top">' +
                '<span class="k">' + (isSelActive ? 'ACTIVE CAR' : 'PAINT SHOP') + '</span>' +
                '<select id="grgLivCar" class="pdk-select lv-car-sel" aria-label="Select car">' +
                  carOpts.map(cp => {
                    const isActOpt = act.path && cp.toLowerCase() === act.path.toLowerCase();
                    return '<option value="' + esc(cp) + '"' + (cp.toLowerCase() === selCar.toLowerCase() ? ' selected' : '') + '>' +
                      esc(cleanCarLabel(cp) + (isActOpt ? ' · ACTIVE' : '')) + '</option>';
                  }).join('') +
                '</select>' +
              '</div>' +
              '<b>' + esc(dispCarName) + '</b>' +
              '<span>' + esc([selCar ? 'paint\\' + selCar : '', isSelActive && act.num ? '#' + act.num : '', 'ID ' + custId].filter(Boolean).join(DOT)) + '</span>' +
              (swatches.length
                ? '<div class="lv-swatches">' + swatches.map((hx, i) => '<span class="lv-sw"><i style="background:#' + hx + '"></i>' + (i + 1) + '</span>').join('') + '</div>'
                : '') +
            '</div>' +
          '</div>' +
          '<div class="lv-tp">' +
            '<span class="k">TRADING PAINTS</span>' +
            '<b class="' + (tpInstalled ? 'ok' : 'warn') + '">' + (tpRunning ? 'RUNNING' : tpInstalled ? 'INSTALLED' : 'INSTALLER READY') + '</b>' +
            '<span>' + (lv.folders || 0) + ' CARS · ' + allCards.length + ' INSTALLED</span>' +
            '<div class="lv-tp-acts">' +
              '<button type="button" class="btn" data-tp-go="1">' + (tpRunning ? 'OPEN' : tpInstalled ? 'LAUNCH' : 'INSTALL TRADING PAINTS') + '</button>' +
              '<button type="button" class="btn gold" data-c="liverypack" data-a="install_starter">STARTER PACK</button>' +
            '</div>' +
          '</div>' +
        '</div>' +
        (G.livStatus ? '<div class="lv-status">' + esc(G.livStatus) + '</div>' : '') +

        '<div class="grg-split lv-split">' +
          '<div class="grg-main">' +
            '<div class="rail-h">' +
              '<span>INSTALLED PAINTS' + (G.livScope === 'car' ? ' · ' + esc(dispCarName.toUpperCase()) : ' · ' + allCards.length + ' TOTAL') + '</span>' +
              '<div class="lv-scope-pills">' +
                '<button type="button" class="pill' + (G.livScope === 'car' ? ' on' : '') + '" data-lv-scope="car">THIS CAR (' + carCards.length + ')</button>' +
                '<button type="button" class="pill' + (G.livScope === 'all' ? ' on' : '') + '" data-lv-scope="all">ALL (' + allCards.length + ')</button>' +
              '</div>' +
            '</div>' +
            (localCards.length
              ? '<div class="lv-grid">' + localCards.map(c => {
                  const catM = matchCatalogItem(c.stem, c.folder, catItems);
                  const title = prettyLiveryTitle(c.stem, c.folder, c.isAct, catM);
                  const carDisp = cleanCarLabel(c.folder);
                  const thumb = resolveCarImage(carDisp, c.folder, G.carKeys);
                  const sws = catM ? [safeHex(catM.baseHex), safeHex(catM.accentHex), safeHex(catM.stripeHex)].filter(Boolean) : [];
                  return '<div class="lv-card' + (c.isAct ? ' on' : '') + '">' +
                    '<div class="lv-card-head">' +
                      (thumb ? '<img class="lv-thumb" src="' + esc(thumb) + '" alt="">' : '<div class="lv-thumb ph">' + carFallbackSvg(carDisp) + '</div>') +
                      '<div class="lv-card-meta">' +
                        '<div class="lv-card-top"><b>' + esc(title) + '</b>' + (c.isAct ? '<span class="of-b ok">ACTIVE</span>' : '') + '</div>' +
                        '<span class="lv-card-car">' + esc(carDisp) + '</span>' +
                        (sws.length ? '<span class="lv-pack-sw">' + sws.map(hx => '<i style="background:' + hx + '"></i>').join('') + '</span>' : '') +
                      '</div>' +
                    '</div>' +
                    '<div class="lv-card-foot">' +
                      '<div class="lv-card-tags">' + (catM && catM.finish ? '<span class="of-b">' + esc(catM.finish.toUpperCase()) + '</span>' : '') + (c.hasSpec ? '<span class="of-b wx">SPEC</span>' : '<span class="of-b">TGA</span>') + '</div>' +
                      '<button type="button" class="btn ' + (c.isAct ? 'ghost' : '') + ' sm" data-c="livery" data-a="apply:' + esc(c.folder + '|' + c.file) + '">' + (c.isAct ? 'RELOAD' : 'APPLY PAINT') + '</button>' +
                    '</div>' +
                  '</div>';
                }).join('') + '</div>'
              : '<div class="grg-empty">NO LOCAL PAINTS FOR ' + esc(dispCarName.toUpperCase()) + '</div>') +
          '</div>' +

          '<aside class="grg-rail">' +
            '<div class="rail-h"><span>COLOR SCHEMES · ' + esc(dispCarName.toUpperCase()) + '</span><em>' + catItems.length + ' SCHEMES</em></div>' +
            '<div class="lv-packs">' +
              (catItems.length
                ? catItems.map(p => {
                    const sws = [safeHex(p.baseHex), safeHex(p.accentHex), safeHex(p.stripeHex)].filter(Boolean);
                    return '<div class="cov-row">' +
                      '<div class="cov-info">' +
                        '<div class="lv-pack-top">' +
                          (sws.length ? '<span class="lv-pack-sw">' + sws.map(c => '<i style="background:' + c + '"></i>').join('') + '</span>' : '') +
                          '<b>' + esc(p.name || p.title || p.id || 'Scheme') + '</b>' +
                        '</div>' +
                        '<span>' + esc([p.team || p.author || '', p.finish ? p.finish.toUpperCase() : ''].filter(Boolean).join(DOT)) + '</span>' +
                      '</div>' +
                      '<button type="button" class="btn sm" data-dl-url="' + esc(p.id || p.url || '') + '" data-dl-car="' + esc(selCar) + '">INSTALL SCHEME</button>' +
                    '</div>';
                  }).join('')
                : '<div class="grg-empty">NO SCHEMES</div>') +
            '</div>' +
            '<details class="lv-import">' +
              '<summary>CUSTOM .TGA URL</summary>' +
              '<div class="lv-dl-form">' +
                '<input id="grgDlUrl" class="grg-input" type="url" placeholder="HTTPS .tga URL" value="' + esc(G.dlUrl) + '">' +
                '<input id="grgDlCar" class="grg-input" type="text" placeholder="Car folder" value="' + esc(G.dlCar || selCar || '') + '">' +
                '<button type="button" class="btn sm" id="grgDlBtn">INSTALL .TGA</button>' +
              '</div>' +
            '</details>' +
          '</aside>' +
        '</div>' +
      '</div>';
  },

  // ---------------- TAB 4: SETUP VAULT ----------------
  formatBytes(b) {
    if (!num(b) || b < 0) return '';
    if (b < 1024) return Math.round(b) + ' B';
    return (b / 1024).toFixed(1) + ' KB';
  },

  formatSetupDate(ms) {
    if (!num(ms) || ms <= 0) return '';
    const d = new Date(ms);
    if (isNaN(d.getTime())) return '';
    const mons = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
    return d.getDate() + ' ' + mons[d.getMonth()] + ' ' + d.getFullYear();
  },

  extractSetupSnapshot(snap) {
    if (!snap || !snap.available) return null;
    const src = snap.current || snap.setup || snap.snapshot || snap.today || snap.values || snap;
    const flat = {};
    const collect = (obj, prefix) => {
      if (!obj || typeof obj !== 'object') return;
      if (Array.isArray(obj)) {
        obj.forEach(it => {
          if (it && (it.param || it.key || it.label || it.name)) {
            const k = String(it.param || it.key || it.label || it.name);
            const v = it.today != null ? it.today : it.current != null ? it.current : it.value;
            if (v != null && v !== '') flat[k] = String(v) + (it.unit ? ' ' + String(it.unit).toUpperCase() : '');
          }
        });
        return;
      }
      Object.keys(obj).forEach(k => {
        const v = obj[k];
        if (v == null || v === '') return;
        const full = prefix ? (prefix + '.' + k) : k;
        if (typeof v === 'object') collect(v, full);
        else flat[full] = String(v);
      });
    };
    collect(src, '');
    if (Array.isArray(snap.params)) collect(snap.params, '');
    const findVal = rxList => {
      const keys = Object.keys(flat);
      for (const rx of rxList) {
        const hit = keys.find(k => rx.test(k));
        if (hit && flat[hit] !== '') return flat[hit];
      }
      return '';
    };
    const name = String(snap.setupName || snap.driverSetupName || snap.name || findVal([/driversetupname/i, /setupname/i]) || 'CUSTOM').trim();
    const brakeBias = findVal([/brake.?bias/i, /dcbrakebias/i, /\bbb\b/i]);
    const toPsi = v => {
      if (!v) return '';
      const s = String(v);
      const units = (G.st && G.st.settings && G.st.settings.units) || 'imperial';
      if (units !== 'metric' && /kpa/i.test(s)) {
        const m = s.match(/([0-9]+(?:\.[0-9]+)?)/);
        if (m) return (parseFloat(m[1]) * 0.1450377377).toFixed(1) + ' PSI';
      }
      return s;
    };
    const lf = toPsi(findVal([/lf.*cold/i, /leftfront.*cold/i, /cold.*lf/i, /^lf$/i, /tires\.lf/i]));
    const rf = toPsi(findVal([/rf.*cold/i, /rightfront.*cold/i, /cold.*rf/i, /^rf$/i, /tires\.rf/i]));
    const lr = toPsi(findVal([/lr.*cold/i, /leftrear.*cold/i, /cold.*lr/i, /^lr$/i, /tires\.lr/i]));
    const rr = toPsi(findVal([/rr.*cold/i, /rightrear.*cold/i, /cold.*rr/i, /^rr$/i, /tires\.rr/i]));
    const fArb = findVal([/front.*arb/i, /farb/i, /front.*anti.?roll/i]);
    const rArb = findVal([/rear.*arb/i, /rarb/i, /rear.*anti.?roll/i]);
    const arb = fArb || rArb ? [fArb ? 'F ' + fArb : '', rArb ? 'R ' + rArb : ''].filter(Boolean).join(DOT) : findVal([/\barb\b/i, /anti.?roll/i]);
    const fWing = findVal([/front.*wing/i, /front.*aero/i, /splitter/i]);
    const rWing = findVal([/rear.*wing/i, /rear.*aero/i, /spoiler/i]);
    const wing = fWing || rWing ? [fWing ? 'F ' + fWing : '', rWing ? 'R ' + rWing : ''].filter(Boolean).join(DOT) : findVal([/wing/i, /aero/i]);
    const diffs = Array.isArray(snap.diffs) ? snap.diffs : [];
    const car = snap.car || (snap.session && snap.session.car) || '';
    const track = snap.track || (snap.session && snap.session.track) || '';
    return { name, car, track, brakeBias, cold: { lf, rf, lr, rr }, arb, wing, diffs };
  },

  drawSetups(body) {
    const all = G.normalizedSetups();
    const carMap = new Map();
    all.forEach(s => {
      if (!carMap.has(s.carKey)) carMap.set(s.carKey, { key: s.carKey, name: s.carName, count: 0 });
      carMap.get(s.carKey).count++;
    });
    const cars = Array.from(carMap.values()).sort((a, b) => a.name.localeCompare(b.name));
    if (G.svCar !== 'all' && !carMap.has(G.svCar)) G.svCar = 'all';

    const tagFilters = [
      ['all', 'ALL'],
      ['quali', 'QUALI'],
      ['race', 'RACE'],
      ['wet', 'WET'],
      ['favorite', 'FAVORITE']
    ];

    const filtered = all.filter(s => {
      if (G.svCar !== 'all' && s.carKey !== G.svCar) return false;
      if (G.svTag !== 'all' && !s.tags.includes(G.svTag)) return false;
      return true;
    });

    const grouped = new Map();
    filtered.forEach(s => {
      if (!grouped.has(s.carKey)) grouped.set(s.carKey, { key: s.carKey, name: s.carName, items: [] });
      grouped.get(s.carKey).items.push(s);
    });
    const groups = Array.from(grouped.values()).sort((a, b) => a.name.localeCompare(b.name));

    const tagDefs = [
      ['quali', 'QUALI'],
      ['race', 'RACE'],
      ['wet', 'WET'],
      ['favorite', '★']
    ];

    let listHtml = '';
    if (!G.setups || G.setups.ok === false) {
      listHtml = '<div class="grg-empty">SETUPS UNAVAILABLE</div>';
    } else if (!all.length) {
      listHtml = '<div class="grg-empty">NO SETUPS FOUND</div>';
    } else if (!groups.length) {
      listHtml = '<div class="grg-empty">NO MATCHING SETUPS</div>';
    } else {
      listHtml = '<div class="sv-groups">' + groups.map(gr => {
        const img = resolveCarImage(gr.name, gr.key, G.carKeys);
        const rows = gr.items.slice().sort((a, b) => (b.mMs || 0) - (a.mMs || 0)).map(s => {
          const meta = [G.formatSetupDate(s.mMs), G.formatBytes(s.bytes)].filter(Boolean).join(DOT);
          const chips = s.tags.map(t => '<span class="sv-chip t-' + esc(t) + '">' + esc(t === 'favorite' ? '★ FAVORITE' : t.toUpperCase()) + '</span>').join('');
          const toggles = tagDefs.map(td => {
            const on = s.tags.includes(td[0]);
            return '<button type="button" class="sv-tbtn t-' + td[0] + (on ? ' on' : '') + '" data-sv-toggle="' + esc(s.relPath + '|' + td[0]) + '" aria-pressed="' + (on ? 'true' : 'false') + '">' + td[1] + '</button>';
          }).join('');
          return '<div class="sv-row">' +
            '<div class="sv-info">' +
              '<div class="sv-name-row"><b>' + esc(s.name) + '</b>' + (chips ? '<div class="sv-chips">' + chips + '</div>' : '') + '</div>' +
              '<span class="sv-meta">' + esc(meta || s.file) + '</span>' +
            '</div>' +
            '<div class="sv-toggles">' + toggles + '</div>' +
          '</div>';
        }).join('');
        return '<section class="sv-group">' +
          '<div class="sv-ghead">' +
            (img ? '<img class="sv-thumb" src="' + esc(img) + '" alt="">' : '<div class="sv-thumb ph">' + carFallbackSvg(gr.name) + '</div>') +
            '<div class="sv-gtitle"><b>' + esc(gr.name) + '</b><span>' + gr.items.length + (gr.items.length === 1 ? ' SETUP' : ' SETUPS') + '</span></div>' +
          '</div>' +
          '<div class="sv-rows">' + rows + '</div>' +
        '</section>';
      }).join('') + '</div>';
    }

    const activeSnap = G.setups && G.setups.active && G.setups.active.connected
      ? Object.assign({ available: true, current: G.setups.active.highlights || [] }, G.setups.active)
      : null;
    const snap = G.extractSetupSnapshot(activeSnap || G.setupSnap);
    let snapHtml = '';
    if (!snap) {
      snapHtml = '<div class="grg-empty">NO SETUP SNAPSHOT</div>';
    } else {
      const hasCold = snap.cold.lf || snap.cold.rf || snap.cold.lr || snap.cold.rr;
      const diffWord = snap.diffs.length > 0
        ? (snap.diffs.length + (snap.diffs.length === 1 ? ' CHANGE VS PB' : ' CHANGES VS PB'))
        : 'IDENTICAL TO PB';
      snapHtml =
        '<div class="sv-snap-head">' +
          '<span class="k">SETUP</span>' +
          '<b>' + esc(snap.name) + '</b>' +
          (snap.car || snap.track ? '<span>' + esc([snap.car, snap.track].filter(Boolean).join(DOT)) + '</span>' : '') +
        '</div>' +
        '<div class="sv-snap-grid">' +
          '<div class="sv-kv"><span class="k">BRAKE BIAS</span><b>' + esc(snap.brakeBias || '–') + '</b></div>' +
          '<div class="sv-kv"><span class="k">ARB</span><b>' + esc(snap.arb || '–') + '</b></div>' +
          '<div class="sv-kv sv-kv-wide"><span class="k">WING / AERO</span><b>' + esc(snap.wing || '–') + '</b></div>' +
        '</div>' +
        '<div class="sv-tires">' +
          '<span class="k">COLD PRESSURES</span>' +
          (hasCold
            ? '<div class="sv-tire-grid">' +
                '<div class="sv-tire"><span>LF</span><b>' + esc(snap.cold.lf || '–') + '</b></div>' +
                '<div class="sv-tire"><span>RF</span><b>' + esc(snap.cold.rf || '–') + '</b></div>' +
                '<div class="sv-tire"><span>LR</span><b>' + esc(snap.cold.lr || '–') + '</b></div>' +
                '<div class="sv-tire"><span>RR</span><b>' + esc(snap.cold.rr || '–') + '</b></div>' +
              '</div>'
            : '<div class="sv-tire-none">NO TIRE PRESSURE DATA</div>') +
        '</div>' +
        '<div class="sv-snap-diff ' + (snap.diffs.length ? 'changed' : 'same') + '">' +
          '<span>' + esc(diffWord) + '</span>' +
          (snap.diffs.length
            ? '<div class="sv-snap-dlist">' + snap.diffs.slice(0, 5).map(d =>
                '<div class="sv-sdrow"><span>' + esc(d.param || d.label || d.key || '') + '</span><b>' + esc(String(d.today != null ? d.today : d.current || '–')) + '</b></div>'
              ).join('') + '</div>'
            : '') +
        '</div>';
    }

    body.innerHTML =
      '<div class="grg-split sv-split">' +
        '<div class="grg-main">' +
          '<div class="sv-filters">' +
            '<div class="grg-pills sv-car-pills">' +
              '<button type="button" class="pill' + (G.svCar === 'all' ? ' on' : '') + '" data-sv-car="all">ALL CARS (' + all.length + ')</button>' +
              cars.map(c => '<button type="button" class="pill' + (G.svCar === c.key ? ' on' : '') + '" data-sv-car="' + esc(c.key) + '">' + esc(c.name) + '</button>').join('') +
            '</div>' +
            '<div class="grg-pills sv-tag-pills">' +
              tagFilters.map(t => '<button type="button" class="pill' + (G.svTag === t[0] ? ' on' : '') + '" data-sv-tag="' + t[0] + '">' + t[1] + '</button>').join('') +
            '</div>' +
          '</div>' +
          (G.svStatus ? '<div class="lv-status">' + esc(G.svStatus) + '</div>' : '') +
          listHtml +
        '</div>' +
        '<aside class="grg-rail sv-rail">' +
          '<div class="rail-h"><span>SETUP SNAPSHOT</span><em>LATEST</em></div>' +
          snapHtml +
        '</aside>' +
      '</div>';
  }
};

export const Garage = G;
export default {
  name: 'garage', title: 'GARAGE',
  mount(el, ctx) { G.mount(el, ctx); },
  unmount() { G.unmount(); }
};
