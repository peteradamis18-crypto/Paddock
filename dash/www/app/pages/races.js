// STUDIO / RACES on the top screen (Wave 3C Unified Broadcast Studio V2):
//   - 3 top sub-tabs: RACE VAULT | TV DIRECTOR | STEWARD PROTESTS
//   - RACE VAULT: 3x3 race cards (with bottom-weighted scrim so thumbnails pop) + Select / Free Up / Delete+Undo.
//   - Open Race 2-Column Broadcast Studio:
//       Left Stage: Embedded HTML5 <video controls> (Full Race / Highlights / 9:16 Short / Commentary switcher),
//         Clickable Race Story Marker Rail (seeks to sec - 5s), In/Out Trim + Cut 9:16 Short from Here + Export .LLC, live /api/shorts polling.
//       Right Pre-Flight Publish Drawer: Brand Thumbnail Preview + 3-frame picker + Grab Current Frame,
//         Editable Title with 70-char CTR counter + AI Rewrite Hook, Visibility Pills (Unlisted | Private | Public | Schedule),
//         Collapsible Auto-Chapters Preview, Broadcast Telemetry HUD (60fps NVENC) toggle,
//         Primary Gold UPLOAD TO YOUTUBE CTA -> live % · MB/s · ETA progress bar -> Copy Link + Open in YouTube Studio.
//   - TV DIRECTOR sub-tab: live SessionYaml camera grid + storyboard selector + AUTO-SHOOT BROADCAST CUT + UI Hide/Show + Stop.
//   - STEWARD PROTESTS sub-tab: interactive protest queue, inline incident-review.mp4 player, Suspect Card,
//       1-click COPY SPORTING CODE, OPEN FOLDER, DISMISS.
const Q = new URLSearchParams(location.search), DRY = Q.get('dry') === '1', FIXTURE = Q.get('fixture') || '', THUMBS = Q.get('thumbs') || '';
window.racesDone = [];
const $ = id => document.getElementById(id);
let data = null, ctx = null, root = null, offKey = null;
const OWN_LINE = 'OFFLINE · OLD DATA';

const MARKUP =
  '<header class="bar">' +
    '<div class="studio-tabs" id="studioTabs" role="tablist">' +
      '<button type="button" class="tab on" role="tab" aria-selected="true" data-sub="vault">Race Vault</button>' +
      '<button type="button" class="tab" role="tab" aria-selected="false" data-sub="tvdir">TV Director</button>' +
      '<button type="button" class="tab" role="tab" aria-selected="false" data-sub="protests" id="protestsTab">Steward Protests</button>' +
    '</div>' +
    '<span class="bar-sep" id="barSep"></span>' +
    '<div class="tabs" id="tabs" role="tablist">' +
      '<button type="button" class="tab on" role="tab" aria-selected="true" data-tab="races">Races</button>' +
      '<button type="button" class="tab" role="tab" aria-selected="false" data-tab="pq">Practice</button>' +
      '<button type="button" class="tab" role="tab" aria-selected="false" data-tab="all">All</button>' +
    '</div>' +
    '<div class="sel" id="sel" hidden>' +
      '<span class="count" id="barCount"></span>' +
      '<button type="button" class="btn" id="selShared" hidden>All shared</button>' +
      '<button type="button" class="btn" id="selNoLaps" hidden></button>' +
      '<button type="button" class="btn" id="barShare"></button>' +
      '<button type="button" class="btn danger" id="barDelete"></button>' +
      '<button type="button" class="btn" id="barCancel">Cancel</button>' +
    '</div>' +
    '<div class="disk" id="disk" hidden></div>' +
    '<button type="button" class="btn" id="selBtn">Select</button>' +
  '</header>' +
  '<div id="grid" class="grid"></div>' +
  '<section id="tvPanel" class="subpanel" hidden></section>' +
  '<section id="protestPanel" class="subpanel" hidden></section>' +
  '<div id="driving" class="driving" hidden>After the drive</div>' +
  '<div id="rcBanner" class="banner" role="status" hidden></div>' +
  '<section id="open" class="opencard" hidden></section>' +
  '<div id="undo" class="toast undo-toast" role="status" hidden></div>' +
  '<div id="rcToast" class="toast" role="status" hidden></div>';

const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const plural = (n, w) => n + ' ' + w + (n === 1 ? '' : 's');
const mmss = s => Fmt.clock(Math.max(0, Math.round(s || 0)));
const TOAST_MS = 8000, DOT = ' · ';
const whenLabel = ms => Fmt.whenShort ? Fmt.whenShort(ms) : Fmt.whenRel(ms).replace(',', '').toUpperCase();
const abandoned = r => !!(Fmt.abandoned && Fmt.abandoned(r));
const HL_MIN = 30;
const carShort = c => {
  const s = String(c || '').replace(/\s*\([^)]*\)/g, '').trim();
  if (!s) return '';
  if (/^Mercedes-AMG\s+/i.test(s)) return 'AMG ' + s.slice(13);
  if (/^(Street Stock|BMW\s+[ZM]\d|Mini Stock|Dirt\s|Legends\s|Formula\s|Ray\s|Skip\s|Super Formula)/i.test(s)) return s;
  return (window.Fmt && window.Fmt.carShort) ? window.Fmt.carShort(s) : s;
};

const SHARE_CLS = { shared: 'done', sharing: 'busy', queued: 'wait', offline: 'wait', failed: 'bad', signin: 'ask' };
function shareLabel(s, word) {
  const cls = SHARE_CLS[(s || {}).kind];
  return cls && word ? { t: word, cls } : null;
}
const shareRow = (s, word) => shareLabel(s, word) || { t: word || '', cls: word === SHARE_ASK ? 'ask' : 'wait' };
const SHARE_ASK = 'SIGN IN';
const SHARE_NOW = 'PREPARING';
const chipCls = c => 'status-chip' + (c === 'done' ? ' c-ok' : c === 'bad' ? ' c-bad' : c === 'ask' ? ' c-wait' : '');
const sizeLabel = mb => mb >= 1024 ? (mb / 1024).toFixed(1) + ' GB' : Math.round(mb) + ' MB';
const isShared = r => r.state && r.state.kind === 'shared';
const busySharing = r => r.state && /^(queued|sharing|offline|signin)$/.test(r.state.kind);
const canShare = r => !isShared(r) && !busySharing(r);
const hlOf = r => (r.isRace && r.hl && r.hl.sec >= HL_MIN ? r.hl : null);
const talkOf = r => r.talk || { kind: 'none' };
const talkBusy = r => /^(preparing|talking|mixing)$/.test(talkOf(r).kind);

function resultHtml(r, card) {
  if (!r.isRace) return '<span class="res pq"><span class="kind">' + esc(Fmt.sessionName(r.type)) + '</span><b class="laps">' + plural(r.laps || 0, 'lap') + '</b></span>';
  if (Fmt.noResult && Fmt.noResult(r)) return '<span class="res pq"><span class="kind">NO RESULT</span></span>';
  if (abandoned(r)) return '<span class="res dnf"><b class="pos">DNF</b><span class="lapn">Lap ' + Math.max(1, r.laps || 0) + '</span></span>';
  return '<span class="res">' + Fmt.result(r)
    .filter(p => !(card && p.k === 'sof') && p.k !== 'same' && p.k !== 'same from')
    .map(p => p.k === 'pos' ? '<b class="pos">' + esc(p.t) + '</b>'
      : '<span class="' + p.k + (p.cls ? ' ' + p.cls : '') + '">' + esc(p.t) + '</span>').join('') + '</span>';
}

function cleanOf(r) {
  return typeof r.cleanLaps === 'number' && r.totalLaps > 0 && r.cleanLaps >= 0 && r.cleanLaps <= r.totalLaps ? 'Clean ' + r.cleanLaps + '/' + r.totalLaps : '';
}
function medianHtml(r) {
  const m = r.pace && r.pace.median;
  if (!(m > 0) || !(r.best > 0)) return '';
  return '<span class="pbref medref"><i>MEDIAN</i> ' + Fmt.gap(m - r.best) + '</span>';
}
function fieldHtml(r) {
  const p = r.pace;
  if (!r.isRace || !p || !(p.mine > 0) || !(p.field > 0)) return '';
  return '<span class="pbref fieldref"><i>FIELD</i> ' + Fmt.gap(p.mine - p.field) + '</span>';
}
function lapHtml(r, open) {
  const s = Fmt.shownLap ? Fmt.shownLap(r) : (r.best > 0 ? { s: r.best, t: Fmt.lap(r.best), clean: true } : null);
  if (!s) return '<span class="lbl">Best</span><span class="best none">' + Fmt.none + '</span>';
  if (!s.clean) return '<span class="best nc">' + esc(s.t) + '</span><span class="nclbl">' + (cleanOf(r) || 'Not clean') + '</span>';
  const same = r.pb > 0 && Math.abs(r.pb - r.best) < 0.0005;
  return '<span class="best">' + Fmt.lap(r.best) + '</span>' +
    (r.pbNew && (same || !(r.pb > 0)) ? '<span class="pb">PB</span>' : r.pb > 0 && !same ? '<span class="pbref"><i>PB</i> ' + Fmt.lap(r.pb) + '</span>' : fieldHtml(r)) + (open ? medianHtml(r) : '');
}
const thumbUrl = r => THUMBS ? THUMBS + encodeURIComponent(r.id) + '.jpg' : '/api/library/thumb?id=' + encodeURIComponent(r.id) + '&w=600';
const picHtml = r => r.thumb ? '<img class="pic" alt="" loading="lazy" src="' + esc(thumbUrl(r)) + '" onerror="this.parentNode.classList.add(\'nothumb\');this.remove()"><i class="scrim"></i><i class="scrim-top"></i>' : '';

function cardHtml(r, on, selecting) {
  const sl = r.exportMissing ? { t: 'Export missing', cls: 'ask' } : shareLabel(r.state, r.shareWord);
  return '<button type="button" class="card' + (on ? ' on' : '') + (r.thumb ? '' : ' nothumb') + '" data-id="' + esc(r.id) + '"' +
    (selecting ? ' aria-pressed="' + on + '"' : '') + '>' + picHtml(r) +
    (selecting ? '<i class="tick"></i>' : '') +
    '<span class="c-top"><span class="when">' + esc(whenLabel(r.startMs)) + (r.kept ? DOT + 'Kept' : '') + '</span>' +
      (sl ? (isShared(r) ? '<span class="share yt"><i class="ydot"></i>' + esc(sl.t) + '</span>' : '<span class="share ' + chipCls(sl.cls) + ' ' + sl.cls + '">' + esc(sl.t) + '</span>') : '') + '</span>' +
    resultHtml(r, true) +
    '<span class="lap"><span class="lt">' + lapHtml(r) + '</span>' + (r.isRace ? '<span class="kd">' + esc(Fmt.raceKind({ official: r.official, ai: r.ai })) + '</span>' : '') + '</span>' +
    '<span class="c-foot"><span class="where">' + esc(Fmt.trackShort(r.track)) + (r.official && r.series ? DOT + esc(r.series) : r.car ? DOT + esc(carShort(r.car)) : '') + '</span>' +
      (r.official && r.sof > 0 ? '<span class="sof">SOF ' + esc(r.sof) + '</span>' : '') +
      (r.hlWord ? '<span class="hl">' + esc(r.hlWord) + '</span>' : '') + '</span>' +
    '</button>';
}

function defaultTitleFor(r, variant) {
  if (!r) return '';
  let head = '';
  if (r.isRace && r.finish === 1) head = r.start > 1 ? ('P' + r.start + ' to the win') : 'Win';
  else if (r.isRace && r.start > 0 && r.finish > 0 && r.start > r.finish) head = 'P' + r.start + ' to P' + r.finish;
  else if (r.isRace && r.finish > 0) head = 'P' + r.finish;
  else head = Fmt.sessionName(r.type || 'Race');
  const track = Fmt.trackShort(r.track || '');
  const car = carShort(r.car || '');
  let t = head + (track ? ' at ' + track : '') + (car ? DOT + car : '');
  if (variant === 'hl') t = 'Highlights: ' + t;
  else if (variant === 'talk') t = t + ' (with commentary)';
  else if (variant === 'short' && t.indexOf('#Shorts') < 0) t = t + ' #Shorts';
  return t.slice(0, 100);
}

const DEFAULT_CAMS = ['Chopper', 'TV1', 'TV2', 'TV3', 'Chase', 'Far Chase', 'Rear Chase', 'Cockpit', 'Roll Bar', 'Nose', 'Blimp', 'Gyro'];
const CAM_ROLES = {
  chopper: 'AERIAL CHOPPER', tv1: 'TRACKSIDE TV1', tv2: 'TRACKSIDE TV2', tv3: 'TRACKSIDE TV3',
  chase: 'CLOSE CHASE', 'far chase': 'WIDE CHASE', 'rear chase': 'REAR BUMPER',
  cockpit: 'COCKPIT ONBOARD', 'roll bar': 'T-CAM ROLL BAR', nose: 'FRONT SPLITTER',
  blimp: 'STADIUM BLIMP', gyro: 'GYRO HORIZON', scenic: 'SCENIC PANORAMA',
  pitlane: 'PIT LANE', 'pit lane': 'PIT LANE', gearbox: 'GEARBOX REAR',
  'left front': 'SUSPENSION LF', 'right front': 'SUSPENSION RF'
};
const camRole = g => {
  const k = String((g && g.name) || '').trim().toLowerCase();
  if (CAM_ROLES[k]) return CAM_ROLES[k];
  if (g && g.scenic) return 'SCENIC TRACKSIDE';
  return 'BROADCAST ANGLE';
};
const STORYBOARD_SHOTS = [
  ['01', 'AERIAL CHOPPER', '6S'],
  ['02', 'TRACKSIDE TV1', '8S'],
  ['03', 'CLOSE CHASE', '6S'],
  ['04', 'COCKPIT ONBOARD', '8S']
];

const Races = {
  data: null, failed: false, subTab: 'vault', tab: 'races', ticks: new Set(), lastTick: '', openId: '', selecting: false, pick: false,
  deleting: new Set(), goneDry: new Set(),
  seenOnline: false, wasDriving: null, wasOffline: null, toastTimer: 0, undoTimer: 0, undoIds: null, signinWanted: false, sharing: false,
  // Studio V2 state
  variant: 'race', trimIn: null, trimOut: null, videoCur: 0,
  preflight: null, shortsState: null, hudState: null, hudLayout: '16x9', ytState: null, tvState: null, protestData: null, protestId: '', tvRaceId: '',
  draftTitle: '', draftDesc: '', draftPrivacy: 'unlisted', draftPublishAt: '', draftHud: false, draftThumbSec: -1, draftThumbUrl: '',
  shortsTimer: 0, hudTimer: 0, ytTimer: 0, tvTimer: 0, talkTimer: 0, rewriting: false, publishing: false,

  init() {
    root.querySelectorAll('#studioTabs .tab').forEach(b => b.addEventListener('click', () => this.setSubTab(b.dataset.sub)));
    root.querySelectorAll('#tabs .tab').forEach(b => b.addEventListener('click', () => this.setTab(b.dataset.tab)));
    $('grid').addEventListener('click', e => this.gridClick(e));
    $('tvPanel').addEventListener('click', e => this.tvClick(e));
    $('tvPanel').addEventListener('change', e => { if (e.target && e.target.id === 'tvRaceSel') this.tvRaceId = e.target.value; });
    $('protestPanel').addEventListener('click', e => this.protestClick(e));
    $('selBtn').addEventListener('click', () => this.setSelecting(true));
    $('selShared').addEventListener('click', () => this.selectShared());
    $('selNoLaps').addEventListener('click', () => this.selectNoLaps());
    $('barShare').addEventListener('click', () => this.share([...this.ticks]));
    $('barDelete').addEventListener('click', () => this.del([...this.ticks]));
    $('barCancel').addEventListener('click', () => this.setSelecting(false));
    $('disk').addEventListener('click', e => { if (e.target.closest('[data-act="free"]')) this.freeUp(); });
    $('rcBanner').addEventListener('click', e => { if (e.target.closest('[data-act="signin"]')) this.signIn(); });
    $('open').addEventListener('click', e => this.openClick(e));
    $('open').addEventListener('input', e => this.openInput(e));
    $('open').addEventListener('change', e => this.openChange(e));
    $('undo').addEventListener('click', e => { const b = e.target.closest('[data-act="undo"]'); if (b) this.undo(b.dataset.batch); });
    offKey = e => {
      if (e.key !== 'Escape') return;
      if (this.openId) this.openRace('');
      else if (this.selecting) this.setSelecting(false);
      else if (this.subTab !== 'vault') this.setSubTab('vault');
      else return;
      e.stopPropagation(); e.preventDefault();
    };
    document.addEventListener('keydown', offKey);
    data.onList('races', () => this.load());
    data.on('state', () => this.rigChanged());
    data.on('online', () => this.rigChanged());
    this.rigChanged();
    this.load();
    this.loadProtests();
    this.loadShorts();
  },

  rig() { return data && data.rig ? data.rig : { driving: false, online: true }; },
  rigChanged() {
    const r = this.rig();
    if (r.online) this.seenOnline = true;
    const driving = !!r.driving, offline = this.failed || (this.seenOnline && !r.online);
    if (driving === this.wasDriving && offline === this.wasOffline) return;
    this.wasDriving = driving; this.wasOffline = offline;
    if (driving) { this.hideToast(); this.hideUndo(); }
    this.draw();
  },

  async load() {
    const me = root;
    try {
      const j = await data.json(FIXTURE || '/api/library', 0);
      if (root !== me) return;
      this.data = j; this.failed = false; this.loadedAt = performance.now();
    } catch (e) { if (root !== me) return; this.failed = true; }
    const ids = new Set(this.races().map(r => r.id));
    [...this.ticks].forEach(id => { if (!ids.has(id)) this.ticks.delete(id); });
    this.wasOffline = null; this.rigChanged();
    this.draw();
  },

  async loadShorts() {
    if (DRY) return;
    try {
      const j = await data.json('/api/shorts', 0);
      if (!root) return;
      this.shortsState = j;
      if (this.openId) this.updateShortsUi();
      if (j && j.busy) {
        clearTimeout(this.shortsTimer);
        this.shortsTimer = setTimeout(() => this.loadShorts(), 1400);
      }
    } catch (e) { }
  },

  async loadHud() {
    if (DRY) return;
    try {
      const j = await data.json('/api/hud', 0);
      if (!root) return;
      this.hudState = j;
      if (this.openId) this.updateHudUi();
      if (j && j.state === 'running') {
        clearTimeout(this.hudTimer);
        this.hudTimer = setTimeout(() => this.loadHud(), 900);
      }
    } catch (e) { }
  },

  async loadYoutube() {
    if (DRY) return;
    try {
      const j = await data.json('/api/youtube', 0);
      if (!root) return;
      this.ytState = j;
      if (this.openId) this.updatePublishUi();
      const st = this.variantState();
      if (this.openId && st && (st.kind === 'sharing' || st.kind === 'queued')) {
        clearTimeout(this.ytTimer);
        this.ytTimer = setTimeout(() => this.loadYoutube(), 1500);
      }
    } catch (e) { }
  },

  async loadPreflight(id, variant) {
    const r = this.find(id);
    if (!r) return;
    this.preflight = null;
    this.draftTitle = defaultTitleFor(r, variant);
    this.draftDesc = '';
    this.draftPrivacy = (this.youtube().privacy || 'unlisted');
    if (this.draftPrivacy !== 'public' && this.draftPrivacy !== 'private') this.draftPrivacy = 'unlisted';
    this.draftPublishAt = '';
    this.draftThumbSec = -1;
    this.draftThumbUrl = thumbUrl(r);
    if (!DRY) {
      try {
        const j = await data.json('/api/youtube/preflight?id=' + encodeURIComponent(id) + '&variant=' + encodeURIComponent(variant), 0);
        if (root && this.openId === id && this.variant === variant && j && j.ok) {
          this.preflight = j;
          if (j.title) this.draftTitle = j.title;
          if (j.description != null) this.draftDesc = j.description;
          if (j.privacy) this.draftPrivacy = j.privacy;
        }
      } catch (e) { }
    }
    if (root && this.openId === id) {
      this.drawOpen();
      this.loadYoutube();
    }
  },

  async loadDirector() {
    if (DRY) return;
    try {
      const j = await data.json('/api/director', 0);
      if (!root) return;
      this.tvState = j;
      if (this.subTab === 'tvdir') this.drawTvDirector();
    } catch (e) { }
    clearTimeout(this.tvTimer);
    if (root && this.subTab === 'tvdir') {
      this.tvTimer = setTimeout(() => this.loadDirector(), this.tvState && this.tvState.directing ? 1200 : 3000);
    }
  },

  async loadProtests() {
    if (DRY) return;
    try {
      const j = await data.json('/api/protests', 0);
      if (!root) return;
      this.protestData = j;
      const pk = (j && j.packets) || [];
      if (!this.protestId && pk.length) this.protestId = pk[0].id;
      this.drawProtestBadge();
      if (this.subTab === 'protests') this.drawProtests();
    } catch (e) { }
  },

  races() { return ((this.data && this.data.races) || []).filter(r => !this.deleting.has(r.id) && !this.goneDry.has(r.id)).sort((a, b) => (b.startMs || 0) - (a.startMs || 0)); },
  shown() {
    const all = this.races();
    return this.tab === 'all' ? all : this.tab === 'pq' ? all.filter(r => !r.isRace) : all.filter(r => r.isRace && !abandoned(r));
  },
  find(id) { return this.races().find(r => r.id === id); },
  youtube() { return (this.data && this.data.youtube) || { signedIn: false, privacy: 'unlisted', template: 1 }; },

  setSubTab(st) {
    this.subTab = st;
    if (st !== 'vault') this.selecting = false;
    root.querySelectorAll('#studioTabs .tab').forEach(b => {
      const on = b.dataset.sub === st;
      b.classList.toggle('on', on);
      b.setAttribute('aria-selected', on);
    });
    clearTimeout(this.tvTimer);
    if (st === 'tvdir') this.loadDirector();
    if (st === 'protests') this.loadProtests();
    this.draw();
  },

  setTab(t) {
    this.tab = t; this.ticks.clear(); this.lastTick = '';
    root.querySelectorAll('#tabs .tab').forEach(b => { const on = b.dataset.tab === t; b.classList.toggle('on', on); b.setAttribute('aria-selected', on); });
    this.draw();
  },
  setSelecting(on) { this.selecting = !!on; this.ticks.clear(); this.lastTick = ''; if (!on) this.signinWanted = false; this.draw(); },

  draw() {
    if (!root) return;
    const driving = !!this.wasDriving;
    $('driving').hidden = !driving;
    root.querySelector('header.bar').hidden = driving;
    $('grid').hidden = driving || this.subTab !== 'vault';
    $('tvPanel').hidden = driving || this.subTab !== 'tvdir';
    $('protestPanel').hidden = driving || this.subTab !== 'protests';
    if (driving) { $('rcBanner').hidden = true; ctx.banner(null); $('open').hidden = true; return; }
    this.drawBar();
    this.drawProtestBadge();
    if (this.subTab === 'vault') this.drawGrid();
    else if (this.subTab === 'tvdir') this.drawTvDirector();
    else if (this.subTab === 'protests') this.drawProtests();
    this.drawBanner();
    this.drawOpen();
    $('rcToast').classList.toggle('up', !$('undo').hidden);
  },

  drawProtestBadge() {
    const btn = $('protestsTab');
    if (!btn) return;
    const n = (this.protestData && this.protestData.readyCount) || 0;
    btn.innerHTML = 'Steward Protests' + (n > 0 ? '<span class="tbadge">' + n + '</span>' : '');
  },

  drawBar() {
    const isVault = this.subTab === 'vault', sel = isVault && this.selecting, n = this.ticks.size;
    $('studioTabs').hidden = sel;
    $('barSep').hidden = !isVault || sel;
    $('tabs').hidden = !isVault || sel;
    $('sel').hidden = !sel;
    $('selBtn').hidden = !isVault || sel || !this.shown().length;
    root.classList.toggle('selecting', sel);
    if (sel) {
      const picked = [...this.ticks].map(id => this.find(id)).filter(Boolean);
      const shareable = picked.filter(canShare).length;
      $('barCount').textContent = n ? n + ' picked' : '0 picked';
      $('selShared').hidden = !this.shown().some(isShared);
      const nl = this.noLaps(); $('selNoLaps').hidden = nl.length === 0;
      if (nl.length) $('selNoLaps').textContent = 'No laps ' + nl.length + DOT + sizeLabel(nl.reduce((a, r) => a + (r.mb || 0), 0));
      $('barShare').textContent = 'Share ' + shareable; $('barShare').disabled = shareable === 0;
      $('barDelete').textContent = 'Delete ' + n; $('barDelete').disabled = n === 0;
    }
    const st = (this.data || {}).storage, d = $('disk');
    const seg = st && st.segments > 0 ? '<span class="' + chipCls('ask') + ' seg">Segments' + DOT + 'Disk</span>' : '';
    if (isVault && st && st.lowSpace) {
      const fu = st.freeUp || { count: 0, gb: 0 };
      d.innerHTML = '<span class="full">Disk full</span><span class="left">' + (st.freeGb | 0) + ' GB free</span>' +
        (fu.count > 0 ? '<button type="button" class="btn gold" data-act="free">Free up ' + Math.max(1, Math.round(fu.gb)) + ' GB</button>' : '<span class="left">None to free</span>') + seg;
      d.hidden = false;
    } else if (isVault && seg) { d.innerHTML = seg; d.hidden = false; }
    else { d.hidden = true; d.innerHTML = ''; }
  },

  drawGrid() {
    const g = $('grid'), show = this.shown();
    if (!this.data) { g.innerHTML = ''; return; }
    if (!show.length) {
      g.innerHTML = '<div class="empty">' + (this.tab === 'pq' ? 'No practice yet' : this.tab === 'all' && this.races().length === 0 ? 'Nothing recorded' : 'No races yet') + '</div>';
      return;
    }
    g.innerHTML = show.map(r => cardHtml(r, this.ticks.has(r.id), this.selecting)).join('');
  },

  // ---------------- TV DIRECTOR SUB-TAB ----------------
  drawTvDirector() {
    const el = $('tvPanel');
    const tv = this.tvState || { connected: false, driving: false, directing: false, uiHidden: false, status: 'idle', groups: [] };
    const statusChip = tv.directing ? '<span class="' + chipCls('ask') + '">DIRECTING ' + (tv.shotIdx || 1) + '/' + (tv.shotTotal || 4) + '</span>'
      : tv.driving ? '<span class="' + chipCls('bad') + '">DRIVING</span>'
      : tv.connected ? '<span class="' + chipCls('done') + '">REPLAY READY</span>'
      : '<span class="' + chipCls('wait') + '">REPLAY OFFLINE</span>';
    const groups = (tv.groups && tv.groups.length) ? tv.groups : DEFAULT_CAMS.map((name, i) => ({ num: i + 1, name, scenic: false }));
    const raceOpts = '<option value="">Live Replay (Current Timeline)</option>' +
      this.races().filter(r => r.isRace).slice(0, 15).map(r => '<option value="' + esc(r.id) + '"' + (this.tvRaceId === r.id ? ' selected' : '') + '>' +
        esc(whenLabel(r.startMs) + DOT + Fmt.trackShort(r.track) + DOT + carShort(r.car)) + '</option>').join('');
    el.innerHTML =
      '<div class="sub-hdr">' +
        statusChip +
        '<div class="sub-title">Multi-Cam TV Director</div>' +
        '<div class="sub-meta">' + esc(tv.status || 'Idle') + (tv.activeGroup ? DOT + 'Active: ' + esc(tv.activeGroup) : '') + '</div>' +
        '<div class="sub-actions">' +
          '<button type="button" class="btn" data-tv="ui:' + (tv.uiHidden ? 'show' : 'hide') + '">' + (tv.uiHidden ? 'Show Replay UI' : 'Hide Replay UI') + '</button>' +
          (tv.directing
            ? '<button type="button" class="btn danger" data-tv="stop">Stop Shoot</button>'
            : '<button type="button" class="btn gold" data-tv="shoot">Auto-Shoot Broadcast Cut</button>') +
        '</div>' +
      '</div>' +
      '<div class="tv-story">' +
        '<span class="dr-lbl">Storyboard Source</span>' +
        '<select id="tvRaceSel" class="tv-select pdk-select">' + raceOpts + '</select>' +
      '</div>' +
      '<div class="cam-grid">' +
        groups.map(g => '<button type="button" class="cam-btn' + (tv.activeGroup && tv.activeGroup.toLowerCase() === g.name.toLowerCase() ? ' on' : '') +
          '" data-tv="cam:' + esc(g.name) + '"><span class="cn">' + esc(g.name) + '</span><span class="cm">' + esc(camRole(g)) + '</span></button>').join('') +
      '</div>' +
      '<div class="tv-cadence">' +
        '<span class="dr-lbl">Broadcast Cut Cadence</span>' +
        '<div class="cadence-row">' +
          STORYBOARD_SHOTS.map((sh, i) => {
            const on = tv.directing && (tv.shotIdx || 1) === i + 1;
            return '<div class="cad-step' + (on ? ' on' : '') + '"><b>' + sh[0] + '</b><span>' + sh[1] + '</span><em>' + sh[2] + '</em></div>';
          }).join('') +
        '</div>' +
      '</div>';
  },

  async tvClick(e) {
    const b = e.target.closest('[data-tv]');
    if (!b) return;
    let act = b.dataset.tv;
    if (act === 'shoot' && this.tvRaceId) act = 'shoot:' + this.tvRaceId;
    const r = await this.cmd('tvdir', act);
    this.toast(r.ok ? ('TV Director: ' + esc(act)) : esc(r.json.say || 'Open an iRacing replay first'), !r.ok);
    this.loadDirector();
  },

  // ---------------- STEWARD PROTESTS SUB-TAB ----------------
  drawProtests() {
    const el = $('protestPanel');
    const pk = (this.protestData && this.protestData.packets) || [];
    if (!pk.length) {
      el.innerHTML =
        '<div class="protest-empty">' +
          '<svg class="pe-crest" viewBox="0 0 64 72" fill="none" aria-hidden="true">' +
            '<path d="M32 4L8 14v20c0 16.2 10.2 30.8 24 34 13.8-3.2 24-17.8 24-34V14L32 4z" stroke="currentColor" stroke-width="2.5" fill="currentColor" fill-opacity="0.08"/>' +
            '<path d="M22 36l7 7 14-16" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>' +
          '</svg>' +
          '<h2>CLEAN DRIVING · NO CONTACT INCIDENTS QUEUED</h2>' +
          '<p>Official 4x race contact packets with replay video and Sporting Code reports will appear here automatically.</p>' +
          '<button type="button" class="btn gold" data-sub-jump="vault">Browse Race Vault</button>' +
        '</div>';
      return;
    }
    const sel = pk.find(p => p.id === this.protestId) || pk[0];
    this.protestId = sel.id;
    const sus = sel.suspect;
    const clipSrc = sel.hasClip ? ('/api/protest/clip?id=' + encodeURIComponent(sel.id)) : '';
    el.innerHTML =
      '<div class="protest-wrap">' +
        '<div class="protest-list">' +
          pk.map(p => '<button type="button" class="protest-item' + (p.id === sel.id ? ' on' : '') + '" data-pid="' + esc(p.id) + '">' +
            '<span class="pi-top"><span>' + esc(Fmt.trackShort(p.track || 'Official Race')) + DOT + 'Lap ' + esc(p.lap) + '</span>' +
              '<span class="' + chipCls(p.status === 'dismissed' ? 'wait' : 'bad') + '">' + (p.status === 'dismissed' ? 'DISMISSED' : '+' + esc(p.incidentPoints) + 'X') + '</span></span>' +
            '<span class="pi-sub">' + (p.suspect ? ('#' + esc(p.suspect.carNum) + ' ' + esc(p.suspect.userName) + DOT + esc(p.suspect.distM) + 'm ' + esc(p.suspect.side)) : 'No car within 45m') +
              DOT + esc(p.sessionTimeFmt || '') + '</span>' +
          '</button>').join('') +
        '</div>' +
        '<div class="protest-detail">' +
          '<div class="dr-row">' +
            '<div class="sub-title">' + esc(sel.track || 'Official Race') + DOT + 'Lap ' + esc(sel.lap) + DOT + '+' + esc(sel.incidentPoints) + 'x</div>' +
            '<span class="' + chipCls(sel.status === 'dismissed' ? 'wait' : 'bad') + '">' + esc((sel.status || 'ready').toUpperCase()) + '</span>' +
          '</div>' +
          (sel.hasClip
            ? '<video class="protest-video" controls preload="metadata" src="' + esc(clipSrc) + '"></video>'
            : '<div class="sub-meta">Incident clip pending or open folder to view incident-review.mp4</div>') +
          '<div class="suspect-card">' +
            '<div class="suspect-kv"><span class="k">Suspect Driver</span><span class="v">' + esc(sus ? ('#' + sus.carNum + ' ' + sus.userName) : 'Verify in Replay') + '</span></div>' +
            '<div class="suspect-kv"><span class="k">Customer ID / iR</span><span class="v">' + esc(sus ? ((sus.userId || 'N/A') + DOT + (sus.iRating || 0) + ' iR') : 'N/A') + '</span></div>' +
            '<div class="suspect-kv"><span class="k">Proximity</span><span class="v">' + esc(sus ? (sus.distM + 'm (' + sus.side + ')') : 'N/A') + '</span></div>' +
            '<div class="suspect-kv"><span class="k">Replay Time</span><span class="v">' + esc(sel.sessionTimeFmt || '0:00') + '</span></div>' +
            '<div class="suspect-kv"><span class="k">SubSession ID</span><span class="v">' + esc(sel.subSessionId || 'Check Results') + '</span></div>' +
            '<div class="suspect-kv"><span class="k">Suspect Car</span><span class="v">' + esc(sus ? (sus.carName || 'Unknown') : 'Unknown') + '</span></div>' +
          '</div>' +
          '<textarea id="protestDesc" class="protest-text" readonly>' + esc(sel.description || '') + '</textarea>' +
          '<div class="sub-actions">' +
            '<button type="button" class="btn gold" data-pact="copy">Copy Sporting Code</button>' +
            '<button type="button" class="btn" data-pact="open">Open Folder</button>' +
            '<button type="button" class="btn danger" data-pact="dismiss">Dismiss</button>' +
          '</div>' +
        '</div>' +
      '</div>';
  },

  async protestClick(e) {
    const jump = e.target.closest('[data-sub-jump]');
    if (jump) { this.setSubTab(jump.dataset.subJump); return; }
    const item = e.target.closest('[data-pid]');
    if (item) { this.protestId = item.dataset.pid; this.drawProtests(); return; }
    const actBtn = e.target.closest('[data-pact]');
    if (!actBtn || !this.protestId) return;
    const act = actBtn.dataset.pact;
    if (act === 'copy') return this.copy('protestDesc', 'Sporting Code copied');
    if (act === 'open') {
      const r = await this.cmd('protest', 'open:' + this.protestId);
      this.toast(r.ok ? 'Opened protest folder' : 'Could not open folder', !r.ok);
      return;
    }
    if (act === 'dismiss') {
      const r = await this.cmd('protest', 'dismiss:' + this.protestId);
      this.toast(r.ok ? 'Protest dismissed' : 'Dismiss failed', !r.ok);
      this.loadProtests();
    }
  },

  drawBanner() {
    const b = $('rcBanner'), yt = this.youtube();
    ctx.banner(this.wasOffline && this.failed ? OWN_LINE : null);
    if (this.wasOffline) { b.hidden = true; return; }
    const wantShare = this.ticks.size > 0 || !!this.openId || this.signinWanted;
    if (this.data && !yt.signedIn && wantShare) {
      b.className = 'banner signin';
      b.innerHTML = '<span class="lbl">YouTube</span><span class="val">Not signed in</span>' +
        '<button type="button" class="btn gold" data-act="signin">' + (yt.signingIn ? 'Show sign-in' : 'Sign in') + '</button>';
      b.hidden = false;
      return;
    }
    b.hidden = true;
  },

  // ---------------- OPEN RACE: 2-COLUMN BROADCAST STUDIO ----------------
  hasShortFor(id) {
    if (this.preflight && this.preflight.available && this.preflight.available.short) return true;
    const items = (this.shortsState && this.shortsState.items) || [];
    return items.some(x => x.id === id && x.hasShort);
  },

  variantKey(id, v) {
    if (v === 'hl') return id + ':h';
    if (v === 'short') return id + ':s';
    if (v === 'talk') return id + ':c';
    if (v === 'multicam') return id + ':m';
    return id;
  },

  variantState() {
    const r = this.find(this.openId);
    if (!r) return { kind: 'none' };
    const k = this.variantKey(r.id, this.variant);
    if (this.ytState && this.ytState.uploads && this.ytState.uploads[k]) return this.ytState.uploads[k];
    if (this.preflight && this.preflight.states && this.preflight.states[this.variant]) return this.preflight.states[this.variant];
    if (this.variant === 'race') return r.state || { kind: 'none' };
    if (this.variant === 'hl') return (r.hl && r.hl.state) || { kind: 'none' };
    if (this.variant === 'talk') return (r.talk && r.talk.yt) || { kind: 'none' };
    return { kind: 'none' };
  },

  videoSrcFor(r, v) {
    if (v === 'race') return '/api/library/video?id=' + encodeURIComponent(r.id);
    return '/api/youtube/video?id=' + encodeURIComponent(r.id) + '&variant=' + encodeURIComponent(v);
  },

  framePicksFor(r) {
    const marks = (r.markers || []).slice().sort((a, b) => a.sec - b.sec);
    const total = Math.max(30, r.sec || 120);
    const picks = [];
    const startM = marks.find(m => m.kind === 'start');
    const actionM = marks.find(m => m.kind === 'lead' || m.kind === 'pass' || m.kind === 'battle');
    const bestM = marks.find(m => m.kind === 'best' || m.kind === 'finish');
    picks.push({ label: 'Start', sec: Math.round(startM ? startM.sec + 6 : total * 0.1) });
    picks.push({ label: 'Action', sec: Math.round(actionM ? actionM.sec : total * 0.5) });
    picks.push({ label: 'Finish', sec: Math.round(bestM ? Math.max(0, bestM.sec - 2) : total * 0.85) });
    return picks;
  },

  drawOpen() {
    const o = $('open'), r = this.openId ? this.find(this.openId) : null;
    if (!r) { o.hidden = true; if (this.openId) { this.openId = ''; this.pick = false; } return; }
    const h = hlOf(r), t = talkOf(r);
    const hasShort = this.hasShortFor(r.id);
    const hasTalk = t.kind === 'ready' || t.kind === 'shared';
    const total = r.sec > 0 ? r.sec : Math.max(1, ...(r.markers || []).map(m => m.sec));
    const marks = (r.markers || []).slice().sort((a, b) => a.sec - b.sec);
    const dots = marks.map(m => '<i class="dot k-' + esc(m.kind) + '" style="left:' + Math.max(0, Math.min(100, 100 * m.sec / total)).toFixed(2) + '%"></i>').join('');
    const markBtns = marks.map(m => '<button type="button" class="mark-btn k-' + esc(m.kind) + '" data-seek="' + esc(Math.max(0, m.sec - 5).toFixed(1)) + '">' +
      '<i class="mdot"></i><b>' + mmss(m.sec) + '</b><span>' + esc(m.label) + '</span></button>').join('');
    const picks = this.framePicksFor(r);
    const chaps = (this.preflight && this.preflight.chapters && this.preflight.chapters.length)
      ? this.preflight.chapters
      : marks.map(m => ({ sec: m.sec, clock: mmss(m.sec), label: m.label }));
    const titleLen = (this.draftTitle || '').length;
    const ctrCls = titleLen > 70 ? 'over' : titleLen > 60 ? 'warn' : '';
    const vSrc = this.videoSrcFor(r, this.variant);
    const trimDur = (this.trimIn != null && this.trimOut != null && this.trimOut > this.trimIn) ? Math.min(180, Math.round(this.trimOut - this.trimIn)) : null;

    o.innerHTML =
      '<div class="o-top">' +
        '<button type="button" class="btn" data-act="close">Back</button>' +
        '<div class="o-head">' +
          '<div class="o-head-title">' + esc(r.track) + (r.car ? DOT + esc(carShort(r.car)) : '') + (r.isRace && r.finish > 0 ? DOT + 'P' + r.finish : '') + '</div>' +
          '<div class="o-head-sub">' + esc(whenLabel(r.startMs)) + DOT + plural(r.laps || 0, 'lap') + DOT + Fmt.dur(r.sec) + (r.best > 0 ? DOT + 'Best ' + Fmt.lap(r.best) : '') + '</div>' +
        '</div>' +
        '<div class="o-top-acts">' +
          '<button type="button" class="btn" data-act="watch">Rig Player</button>' +
          (t.kind === 'shared' ? '' : '<button type="button" class="btn" data-act="talk">Talk Over It</button>') +
          '<button type="button" class="btn" data-act="review">Review</button>' +
          '<button type="button" class="btn danger" data-act="delete">Delete</button>' +
        '</div>' +
      '</div>' +
      (talkBusy(r) ? this.talkBar(r) : '') +
      '<div class="studio-grid">' +
        // LEFT STAGE
        '<div class="studio-stage">' +
          '<div class="fmt-row">' +
            '<button type="button" class="pill' + (this.variant === 'race' ? ' on' : '') + '" data-var="race">Full Race</button>' +
            '<button type="button" class="pill' + (this.variant === 'hl' ? ' on' : '') + '" data-var="hl"' + (h ? '' : ' disabled') + '>Highlights' + (h ? ' ' + mmss(h.sec) : '') + '</button>' +
            '<button type="button" class="pill' + (this.variant === 'short' ? ' on' : '') + '" data-var="short"' + (hasShort ? '' : ' disabled') + '>9:16 Short</button>' +
            '<button type="button" class="pill' + (this.variant === 'talk' ? ' on' : '') + '" data-var="talk"' + (hasTalk ? '' : ' disabled') + '>Commentary</button>' +
          '</div>' +
          '<div class="player-box' + (this.variant === 'short' ? ' portrait' : '') + '">' +
            '<video id="studioVid" controls preload="metadata" poster="' + esc(thumbUrl(r)) + '" src="' + esc(vSrc) + '"></video>' +
          '</div>' +
          '<div class="trim-bar">' +
            '<span class="trim-read" id="trimRead">IN <b>' + (this.trimIn != null ? mmss(this.trimIn) : 'AUTO') + '</b>' + DOT +
              'OUT <b>' + (this.trimOut != null ? mmss(this.trimOut) : 'AUTO') + '</b>' + (trimDur ? DOT + trimDur + 's' : '') + '</span>' +
            '<button type="button" class="btn" data-act="setin">Set In</button>' +
            '<button type="button" class="btn" data-act="setout">Set Out</button>' +
            '<button type="button" class="btn" data-act="cutshort">Cut 9:16 Short</button>' +
            '<button type="button" class="btn" data-act="exportllc">Export .LLC</button>' +
          '</div>' +
          '<div class="hud-bar">' +
            '<span class="dr-lbl">60 FPS NVENC HUD</span>' +
            '<div class="hud-lay-grp" role="group" aria-label="HUD layout">' +
              '<button type="button" class="pill sm' + (this.hudLayout === '16x9' ? ' on' : '') + '" data-hudlay="16x9">16:9</button>' +
              '<button type="button" class="pill sm' + (this.hudLayout === '9x16' ? ' on' : '') + '" data-hudlay="9x16">9:16</button>' +
            '</div>' +
            this.hudBtnHtml(r.id) +
          '</div>' +
          '<div id="hudBox">' + this.hudBoxHtml(r.id) + '</div>' +
          '<div id="shortsBox">' + this.shortsBoxHtml(r.id) + '</div>' +
          (marks.length ? '<div class="o-time"><div class="rail">' + dots + '</div><div class="marks">' + markBtns + '</div></div>' : '') +
        '</div>' +
        // RIGHT PRE-FLIGHT PUBLISH DRAWER
        '<div class="studio-drawer">' +
          '<div class="dr-sec">' +
            '<div class="dr-row"><span class="dr-lbl">Brand Thumbnail Preview</span><span class="dr-lbl">' + (this.draftThumbSec >= 0 ? 'Frame ' + mmss(this.draftThumbSec) : 'Auto Best Moment') + '</span></div>' +
            '<div class="thumb-box">' +
              '<div class="thumb-prev"><img id="thumbPrevImg" alt="" src="' + esc(this.draftThumbUrl || thumbUrl(r)) + '" onerror="this.src=\'' + esc(thumbUrl(r)) + '\'"></div>' +
              '<div class="thumb-picks">' +
                picks.map(p => '<button type="button" class="btn" data-tsec="' + p.sec + '">' + esc(p.label) + ' ' + mmss(p.sec) + '</button>').join('') +
                '<button type="button" class="btn" data-act="grabframe">Grab Frame</button>' +
              '</div>' +
            '</div>' +
          '</div>' +
          '<div class="dr-sec">' +
            '<div class="dr-row">' +
              '<span class="dr-lbl">YouTube Title</span>' +
              '<div class="dr-title-meta">' +
                '<span id="ctrCnt" class="ctr-cnt ' + ctrCls + '">' + titleLen + '/70</span>' +
                '<button type="button" class="btn sm" data-act="rewrite"' + (this.rewriting ? ' disabled' : '') + '>' + (this.rewriting ? 'Rewriting' : 'AI Rewrite Hook') + '</button>' +
              '</div>' +
            '</div>' +
            '<input id="pubTitle" class="dr-input" maxlength="100" value="' + esc(this.draftTitle) + '" aria-label="YouTube title">' +
          '</div>' +
          '<div class="dr-sec">' +
            '<span class="dr-lbl">Visibility</span>' +
            '<div class="vis-row">' +
              ['unlisted', 'private', 'public', 'schedule'].map(v => '<button type="button" class="pill' + (this.draftPrivacy === v ? ' on' : '') + '" data-vis="' + v + '">' + esc(v) + '</button>').join('') +
            '</div>' +
            (this.draftPrivacy === 'schedule'
              ? '<input id="pubSchedule" type="datetime-local" class="dr-input" value="' + esc(this.draftPublishAt) + '" aria-label="Schedule publish date and time">'
              : '') +
          '</div>' +
          '<details class="chap-box">' +
            '<summary>Auto-Chapters Preview (' + chaps.length + ')</summary>' +
            '<ul class="chap-list">' + chaps.map(c => '<li class="chap-item"><b>' + esc(c.clock || mmss(c.sec)) + '</b><span>' + esc(c.label) + '</span></li>').join('') + '</ul>' +
          '</details>' +
          '<div id="pubActionBox">' + this.publishBoxHtml() + '</div>' +
        '</div>' +
      '</div>';

    o.hidden = false;
    const vid = $('studioVid');
    if (vid) {
      vid.addEventListener('timeupdate', () => { this.videoCur = vid.currentTime || 0; });
    }
    this.talkTick();
  },

  shortsBoxHtml(id) {
    const sh = this.shortsState;
    if (!sh) return '';
    if (sh.busy && (!sh.current || sh.current === id)) {
      const p = Math.max(5, Math.min(100, sh.pct || 10));
      return '<div class="shorts-prog">' +
        '<div class="shorts-prog-top"><span>' + esc(sh.message || 'Rendering 9:16 Short') + '</span><span>' + p + '%</span></div>' +
        '<div class="prog-track"><div class="prog-fill" style="width:' + p + '%"></div></div></div>';
    }
    const item = (sh.items || []).find(x => x.id === id);
    if (item && item.hasShort) {
      return '<div class="shorts-prog"><div class="shorts-prog-top"><span>9:16 Short Ready' + (item.shortMb ? DOT + esc(item.shortMb) + ' MB' : '') + '</span>' +
        '<button type="button" class="btn" data-var="short">Preview 9:16</button></div></div>';
    }
    return '';
  },

  updateShortsUi() {
    const box = $('shortsBox');
    if (box && this.openId) box.innerHTML = this.shortsBoxHtml(this.openId);
    if (root && this.openId) {
      const shortPill = root.querySelector('.fmt-row [data-var="short"]');
      if (shortPill) shortPill.disabled = !this.hasShortFor(this.openId);
    }
  },

  hudBtnHtml(id) {
    const h = this.hudState;
    const runningHere = h && h.state === 'running' && (!h.raceId || h.raceId === id);
    const runningOther = h && h.state === 'running' && h.raceId && h.raceId !== id;
    if (runningHere) {
      const p = Math.max(1, Math.min(99, h.progressPct || 1));
      return '<button type="button" class="btn sm hud-go busy" id="hudBurnBtn" disabled>HUD ' + p + '%</button>' +
        '<button type="button" class="btn sm danger" data-act="hudcancel">Cancel</button>';
    }
    return '<button type="button" class="btn sm hud-go" id="hudBurnBtn" data-act="hudburn"' + (runningOther ? ' disabled' : '') + '>' +
      (runningOther ? 'HUD Busy' : 'Broadcast HUD') + '</button>';
  },

  hudBoxHtml(id) {
    const h = this.hudState;
    if (!h) return '';
    if (h.state === 'running' && (!h.raceId || h.raceId === id)) {
      const p = Math.max(2, Math.min(100, h.progressPct || 2));
      const fpsTxt = h.fps > 0 ? (DOT + Number(h.fps).toFixed(0) + ' FPS') : '';
      const layTxt = h.layout === '9x16' ? '9:16' : '16:9';
      return '<div class="hud-prog">' +
        '<div class="hud-prog-top"><span>HUD ' + p + '%' + DOT + layTxt + fpsTxt + '</span><span>' + esc((h.encoder || 'NVENC').toUpperCase()) + '</span></div>' +
        '<div class="prog-track"><div class="prog-fill" style="width:' + p + '%"></div></div></div>';
    }
    if (h.state === 'done' && h.raceId === id && h.outUrl) {
      const layTxt = h.layout === '9x16' ? '9:16' : '16:9';
      const fpsTxt = h.fps > 0 ? (DOT + Number(h.fps).toFixed(0) + ' FPS') : '';
      return '<div class="hud-prog done">' +
        '<div class="hud-prog-top"><span>HUD Ready' + DOT + layTxt + fpsTxt + '</span>' +
        '<div class="hud-done-acts">' +
          '<button type="button" class="btn sm" data-hudplay="' + esc(h.outUrl) + '" data-hudlay-play="' + esc(h.layout || '16x9') + '">Play</button>' +
          '<a class="btn sm" href="' + esc(h.outUrl) + '" target="_blank" rel="noopener">Open</a>' +
        '</div></div></div>';
    }
    if (h.state === 'error' && h.raceId === id && h.error) {
      return '<div class="hud-prog err"><div class="hud-prog-top"><span>HUD Error</span><span>' + esc(h.error) + '</span></div></div>';
    }
    return '';
  },

  updateHudUi() {
    const box = $('hudBox');
    if (box && this.openId) box.innerHTML = this.hudBoxHtml(this.openId);
    const bar = root && root.querySelector('.hud-bar');
    if (bar && this.openId) {
      const oldBtns = bar.querySelectorAll('#hudBurnBtn, [data-act="hudcancel"]');
      oldBtns.forEach(n => n.remove());
      bar.insertAdjacentHTML('beforeend', this.hudBtnHtml(this.openId));
    }
  },

  publishBoxHtml() {
    const st = this.variantState() || { kind: 'none' };
    if (st.kind === 'sharing' || st.kind === 'queued') {
      const pct = Math.max(0, Math.min(99, st.pct || 0));
      const mbps = st.mbps > 0 ? (Number(st.mbps).toFixed(1) + ' MB/s') : 'Queued';
      const eta = st.etaSec > 0 ? ('ETA ' + mmss(st.etaSec)) : 'Waiting';
      return '<div class="pub-prog">' +
        '<div class="pub-prog-line"><span>Uploading to YouTube</span><span>' + pct + '%' + DOT + esc(mbps) + DOT + esc(eta) + '</span></div>' +
        '<div class="prog-track"><div class="prog-fill" style="width:' + Math.max(3, pct) + '%"></div></div>' +
      '</div>';
    }
    if (st.kind === 'shared') {
      const url = st.url || '';
      const stu = st.studioUrl || (st.videoId ? ('https://studio.youtube.com/video/' + st.videoId + '/edit') : 'https://studio.youtube.com');
      return '<div class="pub-done">' +
        '<div class="dr-row"><span class="' + chipCls('done') + '">ON YOUTUBE' + (st.privacy ? DOT + esc(st.privacy.toUpperCase()) : '') + '</span></div>' +
        (url ? '<div class="o-link"><input id="linkField" readonly value="' + esc(url) + '" aria-label="YouTube link"></div>' : '') +
        '<div class="pub-done-row">' +
          '<button type="button" class="btn" data-act="copy">Copy Link</button>' +
          '<button type="button" class="btn gold" data-studio="' + esc(stu) + '">Open in YouTube Studio</button>' +
        '</div>' +
      '</div>';
    }
    const errLine = st.error ? '<div class="dr-lbl">' + esc(st.error) + '</div>' : '';
    return errLine + '<button type="button" class="pub-cta btn gold" data-act="publish"' + (this.publishing ? ' disabled' : '') + '>' +
      (this.publishing ? 'Starting Upload' : 'Upload to YouTube') + '</button>';
  },

  updatePublishUi() {
    const box = $('pubActionBox');
    if (box && this.openId) box.innerHTML = this.publishBoxHtml();
  },

  talkBar(r) {
    const t = talkOf(r);
    if (t.kind === 'mixing') return '<div class="talkbar mixing"><div class="t-main">Mixing</div>' +
      '<div class="t-sub">' + (/session/i.test(t.note || '') ? 'Session started' + DOT + 'kept' : '') + '</div></div>';
    if (t.kind === 'preparing') return '<div class="talkbar"><div class="t-main">Getting ready</div>' +
      '<div class="t-sub">Middle screen</div><button type="button" class="btn stop" data-act="talkstop">Stop</button></div>';
    return '<div class="talkbar talking"><i class="rec"></i><div class="t-main" id="talkClock">Talking ' + mmss(this.talkSec(t)) + '</div>' +
      '<div class="t-sub">' + esc(t.mic || 'Microphone') + (t.silent ? '<b class="t-warn">Mic silent</b>' : '') + '</div>' +
      '<button type="button" class="btn stop" data-act="talkstop">Stop</button></div>';
  },
  talkSec(t) { return (t.sec || 0) + (this.loadedAt ? (performance.now() - this.loadedAt) / 1000 : 0); },
  talkTick() {
    clearTimeout(this.talkTimer);
    if (!root) return;
    const r = this.openId && this.find(this.openId);
    if (!r || talkOf(r).kind !== 'talking') return;
    const c = $('talkClock'); if (c) c.textContent = 'Talking ' + mmss(this.talkSec(talkOf(r)));
    this.talkTimer = setTimeout(() => this.talkTick(), 1000);
  },

  // ---------------- EVENTS & ACTIONS ----------------
  gridClick(e) {
    const card = e.target.closest('.card'); if (!card) return;
    if (this.selecting) return this.tick(card.dataset.id, e.shiftKey);
    this.openRace(card.dataset.id);
  },
  tick(id, range) {
    const show = this.shown().map(r => r.id);
    if (range && this.lastTick && show.indexOf(this.lastTick) >= 0 && show.indexOf(id) >= 0) {
      const a = show.indexOf(this.lastTick), b = show.indexOf(id);
      for (let i = Math.min(a, b); i <= Math.max(a, b); i++) this.ticks.add(show[i]);
    } else if (this.ticks.has(id)) this.ticks.delete(id);
    else this.ticks.add(id);
    this.lastTick = id;
    this.draw();
  },
  selectShared() { this.ticks = new Set(this.shown().filter(isShared).map(r => r.id)); this.lastTick = ''; this.draw(); },
  noLaps() { return this.shown().filter(r => !r.laps && !r.kept && !isShared(r)); },
  selectNoLaps() {
    const ids = this.noLaps().map(r => r.id), all = ids.length > 0 && ids.every(id => this.ticks.has(id));
    ids.forEach(id => { if (all) this.ticks.delete(id); else this.ticks.add(id); });
    this.lastTick = ''; this.draw();
  },
  clearTicks() { this.setSelecting(false); },

  openRace(id) {
    this.openId = id || '';
    this.pick = false;
    this.variant = 'race';
    this.trimIn = null;
    this.trimOut = null;
    this.videoCur = 0;
    clearTimeout(this.ytTimer);
    clearTimeout(this.hudTimer);
    if (!id) { this.signinWanted = false; this.draw(); return; }
    this.draw();
    this.loadShorts();
    this.loadHud();
    this.loadPreflight(id, 'race');
  },

  openInput(e) {
    if (e.target && e.target.id === 'pubTitle') {
      this.draftTitle = e.target.value;
      const c = $('ctrCnt');
      if (c) {
        const len = this.draftTitle.length;
        c.textContent = len + '/70';
        c.className = 'ctr-cnt ' + (len > 70 ? 'over' : len > 60 ? 'warn' : '');
      }
    }
    if (e.target && e.target.id === 'pubSchedule') this.draftPublishAt = e.target.value;
  },

  openChange(e) {
    if (e.target && e.target.id === 'pubSchedule') this.draftPublishAt = e.target.value;
  },

  openClick(e) {
    const r = this.find(this.openId);
    if (!r) return;

    const seekEl = e.target.closest('[data-seek]');
    if (seekEl) {
      const sec = parseFloat(seekEl.dataset.seek) || 0;
      const vid = $('studioVid');
      if (vid) { vid.currentTime = Math.max(0, sec); vid.play().catch(() => { }); }
      return;
    }
    const varEl = e.target.closest('[data-var]');
    if (varEl && !varEl.disabled) {
      this.variant = varEl.dataset.var;
      this.loadPreflight(r.id, this.variant);
      return;
    }
    const visEl = e.target.closest('[data-vis]');
    if (visEl) {
      this.draftPrivacy = visEl.dataset.vis;
      this.drawOpen();
      return;
    }
    const tsecEl = e.target.closest('[data-tsec]');
    if (tsecEl) {
      const sec = parseFloat(tsecEl.dataset.tsec) || 0;
      this.selectThumbFrame(r, sec);
      return;
    }
    const stuEl = e.target.closest('[data-studio]');
    if (stuEl) {
      window.open(stuEl.dataset.studio, '_blank', 'noopener');
      return;
    }
    const hudLayEl = e.target.closest('[data-hudlay]');
    if (hudLayEl) {
      this.hudLayout = hudLayEl.dataset.hudlay === '9x16' ? '9x16' : '16x9';
      root.querySelectorAll('[data-hudlay]').forEach(p => p.classList.toggle('on', p.dataset.hudlay === this.hudLayout));
      return;
    }
    const hudPlayEl = e.target.closest('[data-hudplay]');
    if (hudPlayEl) {
      const vid = $('studioVid');
      const pbox = root && root.querySelector('.player-box');
      if (pbox) pbox.classList.toggle('portrait', hudPlayEl.dataset.hudlayPlay === '9x16');
      if (vid) { vid.src = hudPlayEl.dataset.hudplay; vid.load(); vid.play().catch(() => { }); }
      this.toast('Playing Broadcast HUD clip');
      return;
    }

    const b = e.target.closest('[data-act]'); if (!b || b.disabled) return;
    switch (b.dataset.act) {
      case 'close': return this.openRace('');
      case 'watch': return this.watch(this.variant === 'hl' ? r.id + ':h' : r.id);
      case 'review': return this.review(r);
      case 'delete': return this.del([r.id]);
      case 'talk': return this.talk(r);
      case 'talkstop': return this.talkStop(r);
      case 'copy': return this.copy('linkField', 'Link copied');
      case 'setin': return this.setTrimIn();
      case 'setout': return this.setTrimOut();
      case 'cutshort': return this.makeShort(r.id);
      case 'exportllc': return this.exportLlc(r.id);
      case 'hudburn': return this.startHudBurn(r);
      case 'hudcancel': return this.cancelHudBurn();
      case 'grabframe': return this.selectThumbFrame(r, Math.max(0, Math.round(this.videoCur || 0)));
      case 'rewrite': return this.rewriteHook(r);
      case 'publish': return this.publishStudio(r);
    }
  },

  setTrimIn() {
    const vid = $('studioVid');
    const cur = vid ? (vid.currentTime || 0) : this.videoCur;
    this.trimIn = Math.max(0, Math.round(cur));
    if (this.trimOut != null && this.trimOut <= this.trimIn) this.trimOut = Math.min(this.trimIn + 59, this.trimIn + 180);
    this.updateTrimRead();
  },

  setTrimOut() {
    const vid = $('studioVid');
    const cur = vid ? (vid.currentTime || 0) : this.videoCur;
    let out = Math.max(5, Math.round(cur));
    if (this.trimIn == null) this.trimIn = Math.max(0, out - 59);
    if (out - this.trimIn > 180) out = this.trimIn + 180;
    if (out <= this.trimIn + 4) out = this.trimIn + 15;
    this.trimOut = out;
    this.updateTrimRead();
  },

  updateTrimRead() {
    const el = $('trimRead');
    if (!el) return;
    const dur = (this.trimIn != null && this.trimOut != null && this.trimOut > this.trimIn) ? Math.min(180, Math.round(this.trimOut - this.trimIn)) : null;
    el.innerHTML = 'IN <b>' + (this.trimIn != null ? mmss(this.trimIn) : 'AUTO') + '</b>' + DOT +
      'OUT <b>' + (this.trimOut != null ? mmss(this.trimOut) : 'AUTO') + '</b>' + (dur ? DOT + dur + 's' : '');
  },

  selectThumbFrame(r, sec) {
    this.draftThumbSec = Math.max(0, Math.round(sec));
    this.draftThumbUrl = '/api/youtube/frame?id=' + encodeURIComponent(r.id) + '&sec=' + this.draftThumbSec;
    const img = $('thumbPrevImg');
    if (img) img.src = this.draftThumbUrl;
    this.toast('Thumbnail frame ' + mmss(this.draftThumbSec));
  },

  async rewriteHook(r) {
    if (this.rewriting) return;
    this.rewriting = true;
    this.drawOpen();
    try {
      if (DRY) {
        this.draftTitle = defaultTitleFor(r, this.variant);
        this.toast('Hook rewritten');
      } else {
        const res = await data.fetch('/api/youtube/rewrite?id=' + encodeURIComponent(r.id), { cache: 'no-store' });
        if (res.ok) {
          const j = await res.json();
          if (j && j.ok && j.title) {
            this.draftTitle = j.title;
            if (j.description) this.draftDesc = j.description;
            this.toast(esc(j.note || 'Hook rewritten'));
          } else this.toast('Keeping current title', true);
        } else {
          // Clean local fallback if endpoint not wired yet
          this.draftTitle = defaultTitleFor(r, this.variant);
          this.toast('Factual broadcast hook applied');
        }
      }
    } catch (e) { this.toast('Rewrite unavailable', true); }
    finally { this.rewriting = false; this.drawOpen(); }
  },

  async publishStudio(r) {
    if (this.publishing) return;
    if (!this.youtube().signedIn && !DRY) { this.signinWanted = true; this.drawBanner(); this.toast('Sign in to YouTube first', true); return; }
    let privacy = this.draftPrivacy || 'unlisted';
    let publishAt = '';
    if (privacy === 'schedule') {
      if (!this.draftPublishAt) { this.toast('Pick a schedule date and time', true); return; }
      const dt = new Date(this.draftPublishAt);
      if (isNaN(dt.getTime())) { this.toast('Invalid schedule date', true); return; }
      publishAt = dt.toISOString().replace(/\.\d{3}Z$/, 'Z');
      privacy = 'private';
    }
    const payload = {
      raceId: r.id,
      variant: this.variant,
      title: (this.draftTitle || '').trim(),
      description: this.draftDesc || '',
      tags: (this.preflight && this.preflight.tags) || [],
      privacy,
      publishAt,
      thumbFrameSec: this.draftThumbSec,
    };
    this.publishing = true;
    this.updatePublishUi();
    try {
      if (DRY) {
        window.racesDone.push('/api/youtube/publish:' + r.id + ':' + this.variant);
        this.toast('Queued for YouTube');
        return;
      }
      const res = await data.fetch('/api/youtube/publish', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });
      if (res.status === 404 || res.status === 405) {
        // Graceful fallback to /api/do?c=raceshare if coordinator has not wired /api/youtube/publish yet
        const suffix = this.variant === 'hl' ? ':h' : this.variant === 'talk' ? ':c' : '';
        const fb = await this.cmd('raceshare', r.id + suffix);
        this.toast(esc(fb.json.say || (fb.ok ? 'Queued for YouTube' : 'Upload failed')), !fb.ok);
        return;
      }
      const j = await res.json().catch(() => ({}));
      this.toast(esc(j.message || (j.ok ? 'Uploading to YouTube' : 'Upload failed')), !j.ok);
      this.loadYoutube();
      this.load();
    } catch (e) { this.toast('Upload request failed', true); }
    finally { this.publishing = false; this.updatePublishUi(); }
  },

  // ---------------- COMMANDS ----------------
  async cmd(c, a) {
    const url = '/api/do?c=' + c + (a != null && a !== '' ? '&a=' + encodeURIComponent(a) : '');
    if (DRY) {
      window.racesDone.push(url);
      const n = String(a || '').split('|').filter(Boolean).length;
      if (c === 'racetrash') return { ok: true, json: { batch: 'dry-' + window.racesDone.length, count: n, say: 'Deleted ' + plural(n, 'race') } };
      if (c === 'raceundo') return { ok: true, json: { ok: true, say: 'Restored' } };
      return { ok: true, json: { ok: true, say: '' } };
    }
    try {
      const r = await data.fetch(url, { cache: 'no-store' }), t = await r.text();
      const cleanSay = s => (!s || /^(no|ok)$/i.test(String(s).trim())) ? '' : String(s).trim();
      let j = null;
      try {
        j = JSON.parse(t);
        if (j && typeof j.say === 'string') j.say = cleanSay(j.say);
      } catch (e) {
        j = { say: r.status === 409 ? 'Not during a session' : (t.length < 200 ? cleanSay(t) : '') };
      }
      return { ok: r.ok, status: r.status, json: j || {} };
    } catch (e) { return { ok: false, status: 0, json: { say: 'Not answering' } }; }
  },

  async del(ids) {
    ids = ids.filter(id => this.find(id)); if (!ids.length) return;
    ids.forEach(id => this.deleting.add(id));
    this.ticks.clear(); this.selecting = false; this.openId = ''; this.pick = false; this.draw();
    const r = await this.cmd('racetrash', ids.join('|'));
    ids.forEach(id => this.deleting.delete(id));
    if (DRY && r.ok) ids.forEach(id => this.goneDry.add(id));
    if (r.ok && r.json.batch) {
      this.showUndo(r.json.say || ('Deleted ' + plural(ids.length, 'race')), r.json.batch, ids);
      if (/not deleted/i.test(r.json.say || '')) this.toast(esc(r.json.say), true);
    } else this.toast(esc(r.json.say || 'Not deleted'), true);
    if (!DRY) await this.load(); else this.draw();
  },
  async undo(batch) {
    const ids = this.undoIds || [];
    this.hideUndo();
    const r = await this.cmd('raceundo', batch);
    if (r.ok) { ids.forEach(id => this.goneDry.delete(id)); this.toast(esc(r.json.say || 'Restored')); }
    else this.toast(esc(r.json.say || 'Undo failed'), true);
    if (!DRY) await this.load(); else this.draw();
  },

  async share(ids) {
    if (this.sharing) return;
    ids = ids.filter(id => { const r = this.find(id); return r && canShare(r); });
    if (!ids.length) return this.toast('NOTHING TO SHARE');
    this.sharing = true;
    try {
      const r = await this.cmd('raceshare', ids.join('|'));
      if (r.json.signin) this.signinWanted = true;
      if (r.ok && !r.json.signin) {
        ids.forEach(id => { const x = this.find(id); if (x && canShare(x)) { x.state = { kind: 'queued', pct: 0 }; x.shareWord = SHARE_NOW; } });
        this.ticks.clear(); this.selecting = false;
      }
      this.draw();
      this.toast(esc(r.json.say || (r.ok ? 'SHARING ' + ids.length : 'Share failed')), !r.ok && !r.json.signin);
    } finally { this.sharing = false; }
  },

  async watch(id) {
    const r = await this.cmd('racewatch', id);
    this.toast(r.ok ? 'Playing' : esc(r.json.say || 'Did not play'), !r.ok);
  },
  review(r) { ctx.go('review', { at: r.startMs || 0 }); },

  async talk(r) {
    const was = r.talk;
    r.talk = { kind: 'preparing', sec: 0 }; this.draw();
    const a = await this.cmd('racetalk', r.id);
    if (!a.ok) { r.talk = was; this.draw(); this.toast(esc(a.json.say || 'DID NOT START'), true); }
  },
  async talkStop(r) {
    const a = await this.cmd('racetalkstop', r.id);
    if (a.ok && talkOf(r).kind !== 'mixing') { r.talk = Object.assign({}, talkOf(r), { kind: talkOf(r).kind === 'preparing' ? 'none' : 'mixing' }); this.draw(); }
    if (!a.ok) this.toast(esc(a.json.say || 'Did not stop'), true);
  },

  async makeShort(id) {
    let arg = 'render:' + id;
    if (this.trimIn != null && this.trimOut != null && this.trimOut > this.trimIn + 4) {
      arg = 'render:' + id + ':' + this.trimIn + ':' + this.trimOut;
    }
    const a = await this.cmd('shorts', arg);
    this.toast(esc(a.json.say || (a.ok ? 'Rendering 9:16 Short' : 'Short busy or unavailable')), !a.ok);
    if (a.ok) {
      this.shortsState = Object.assign({}, this.shortsState || {}, { busy: true, pct: 8, current: id, message: 'Queued 9:16 Short' });
      this.updateShortsUi();
      clearTimeout(this.shortsTimer);
      this.shortsTimer = setTimeout(() => this.loadShorts(), 1000);
    }
  },

  async exportLlc(id) {
    const a = await this.cmd('shorts', 'llc:' + id);
    this.toast(esc(a.json.say || (a.ok ? 'LosslessCut .LLC exported' : 'Export failed')), !a.ok);
  },

  async startHudBurn(r) {
    const startSec = this.trimIn != null ? String(this.trimIn) : '';
    const durSec = (this.trimIn != null && this.trimOut != null && this.trimOut > this.trimIn + 2)
      ? String(Math.min(120, Math.round(this.trimOut - this.trimIn))) : '';
    const lay = this.hudLayout || '16x9';
    const lbl = r.isRace && r.finish > 0 ? ('P' + r.finish) : '';
    const arg = [r.id, startSec, durSec, lay, lbl].join('|');
    const a = await this.cmd('hudburn', arg);
    this.toast(esc(a.json.say || (a.ok ? ('Rendering ' + (lay === '9x16' ? '9:16' : '16:9') + ' Broadcast HUD') : 'HUD render busy or unavailable')), !a.ok);
    if (a.ok) {
      this.hudState = { state: 'running', progressPct: 2, raceId: r.id, layout: lay, fps: 0, encoder: 'h264_nvenc', error: '' };
      this.updateHudUi();
      clearTimeout(this.hudTimer);
      this.hudTimer = setTimeout(() => this.loadHud(), 800);
    }
  },

  async cancelHudBurn() {
    await this.cmd('hudcancel');
    this.toast('Broadcast HUD cancelled');
    this.loadHud();
  },

  copy(field, okMsg) {
    const f = $(field || 'linkField'); if (!f) return;
    const done = () => this.toast(okMsg || 'Copied');
    const pick = () => { f.focus(); f.select(); try { if (document.execCommand('copy')) return done(); } catch (e) { } this.toast('Selected · Ctrl+C'); };
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(f.value).then(done, pick); else pick();
  },

  async signIn() {
    const r = await this.cmd('ytsignin');
    if (this.data && this.data.youtube && r.ok) this.data.youtube.signingIn = true;
    this.draw();
    this.toast(esc(r.json.say || (r.ok ? 'Sign-in opened' : 'Sign-in failed')), !r.ok);
  },
  async freeUp() {
    const r = await this.cmd('racefree');
    this.toast(esc(r.json.say || (r.ok ? 'Space freed' : 'Nothing freed')), !r.ok);
  },

  showUndo(say, batch, ids) {
    if (this.wasDriving) return;
    const u = $('undo');
    u.innerHTML = '<span>' + esc(say) + '</span><button type="button" class="undo" data-act="undo" data-batch="' + esc(batch) + '">Undo</button>';
    u.hidden = false; this.undoIds = ids;
    clearTimeout(this.undoTimer); this.undoTimer = setTimeout(() => this.hideUndo(), TOAST_MS);
    $('rcToast').classList.add('up');
  },
  hideUndo() { clearTimeout(this.undoTimer); this.undoIds = null; if (!root) return; $('undo').hidden = true; $('rcToast').classList.remove('up'); },
  toast(html, bad) {
    if (this.wasDriving || !root) return;
    const t = $('rcToast');
    t.innerHTML = html; t.className = 'toast' + (bad ? ' bad' : '') + ($('undo').hidden ? '' : ' up'); t.hidden = false;
    clearTimeout(this.toastTimer); this.toastTimer = setTimeout(() => this.hideToast(), TOAST_MS);
  },
  hideToast() { clearTimeout(this.toastTimer); if (root) $('rcToast').hidden = true; },
};

const FRESH = { data: null, failed: false, subTab: 'vault', tab: 'races', lastTick: '', openId: '', selecting: false, pick: false,
  seenOnline: false, wasDriving: null, wasOffline: null, undoIds: null, signinWanted: false, sharing: false, loadedAt: 0,
  variant: 'race', trimIn: null, trimOut: null, videoCur: 0, preflight: null, shortsState: null, hudState: null, hudLayout: '16x9', ytState: null, tvState: null,
  protestData: null, protestId: '', tvRaceId: '', draftTitle: '', draftDesc: '', draftPrivacy: 'unlisted', draftPublishAt: '',
  draftHud: false, draftThumbSec: -1, draftThumbUrl: '', rewriting: false, publishing: false };
window.Races = Races;

export default {
  name: 'races', title: 'STUDIO',
  mount(el, c) {
    ctx = c; data = c.data;
    if (!document.querySelector('link[data-page="races"]')) {
      const l = document.createElement('link'); l.rel = 'stylesheet'; l.href = new URL('races.css', import.meta.url).href; l.dataset.page = 'races';
      document.head.appendChild(l);
    }
    Object.assign(Races, FRESH, { ticks: new Set(), deleting: new Set(), goneDry: new Set() });
    root = document.createElement('div'); root.className = 'rc'; root.innerHTML = MARKUP;
    el.appendChild(root);
    Races.init();
    if (c && c.opts && (c.opts.tab === 'protests' || c.opts.tab === 'tvdir')) {
      Races.setSubTab(c.opts.tab);
    }
  },
  unmount() {
    if (offKey) document.removeEventListener('keydown', offKey);
    offKey = null;
    [Races.toastTimer, Races.undoTimer, Races.talkTimer, Races.shortsTimer, Races.hudTimer, Races.ytTimer, Races.tvTimer].forEach(t => clearTimeout(t));
    document.body.classList.remove('page-bar');
    root = null; ctx = null;
  },
};
