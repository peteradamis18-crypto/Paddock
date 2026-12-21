// RACES on the top screen (W1-4; a page module of the shell since W3-1; card V2 of the 1000x polish wave, critique-pages.md section 2).
// One card per race, nine on a screen (3 x 3, 600 x 272): the date, the share state, the result (P at 96 px leads), the best lap, the
// short track and car, the highlights' length. The whole card is the button: it opens the race. SELECT (top right) turns on ticking:
// the row then shares or deletes the ticked races (no "are you sure": DELETE moves them to the trash, UNDO brings them back for 8 s).
// The open card: WATCH / HIGHLIGHTS / SHARE (the page's one gold key: race or highlights) / TALK OVER IT / REVIEW / DELETE and the moments.
// Storage and YouTube settings live on RIG (decision 8); RACES keeps only DISK FULL with one FREE key when space is low.
// irdash does the work (library.cs: racetrash, raceundo, racefree, raceshare a=<id> | <id>:h | <id>:c, ytsignin; vault.cs: racewatch
// a=<id> | <id>:h; commentary.cs (W1-6): racetalk, racetalkstop). The list is /api/library, loaded again only when irdash says it changed.
// Tests: ?fixture=<url> reads the list from a file, ?dry=1 records every command in window.racesDone instead of sending it,
// ?thumbs=<url prefix> takes the pictures from <prefix><id>.jpg.
// The shell (app/shell.js) owns Esc at the top level (this page takes Esc only to close its own pick, open card or select mode) and
// shows "not running" in its banner; this page's own line goes through ctx.banner.
const Q = new URLSearchParams(location.search), DRY = Q.get('dry') === '1', FIXTURE = Q.get('fixture') || '', THUMBS = Q.get('thumbs') || '';
window.racesDone = [];
const $ = id => document.getElementById(id);
let data = null, ctx = null, root = null, offKey = null;
const OWN_LINE = 'OFFLINE · OLD DATA';     // S1/I6: a label, not a sentence
// #rcBanner, #rcToast and #undo are this page's; #banner is the shell's
const MARKUP =
  '<header class="bar">' +
    '<div class="tabs" id="tabs" role="tablist">' +
      '<button type="button" class="tab on" role="tab" aria-selected="true" data-tab="races">Races</button>' +
      '<button type="button" class="tab" role="tab" aria-selected="false" data-tab="pq">Practice</button>' +
      '<button type="button" class="tab" role="tab" aria-selected="false" data-tab="all">All</button>' +
    '</div>' +
    // select mode: the same row, the tabs give way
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
  '<div id="driving" class="driving" hidden>After the drive</div>' +
  '<div id="rcBanner" class="banner" role="status" hidden></div>' +
  '<section id="open" class="opencard" hidden></section>' +
  '<div id="undo" class="toast undo-toast" role="status" hidden></div>' +
  '<div id="rcToast" class="toast" role="status" hidden></div>';
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const plural = (n, w) => n + ' ' + w + (n === 1 ? '' : 's');
const mmss = s => Fmt.clock(Math.max(0, Math.round(s || 0)));      // 2:41, 1:02:33 (lib/format.js)
const TOAST_MS = 8000, DOT = ' · ';
// TODAY 20:43 / YESTERDAY 22:50 / SAT 5 DEC 18:15: the one short form (Fmt.whenShort, P2 item 16; a label, never prose)
const whenLabel = ms => Fmt.whenShort ? Fmt.whenShort(ms) : Fmt.whenRel(ms).replace(',', '').toUpperCase();
// P2 (findings-live-2 item 1): an abandoned restart (one lap, no lap time, filed last by the sim) is not a finish
const abandoned = r => !!(Fmt.abandoned && Fmt.abandoned(r));
const HL_MIN = 30;                          // P2 (item 18): no highlight reel under 30 s (highlights.cs makes none now; an old one stays hidden)
// the model, not the maker: Mazda MX-5 Cup -> MX-5 Cup, Porsche 718 Cayman GT4 Clubsport MR -> 718 Cayman GT4
const carShort = c => { const w = String(c || '').trim().split(/\s+/).filter(Boolean); return w.length < 2 ? w.join(' ') : w.slice(1, 4).join(' '); };

// ---------------- the share state: ONE word from irdash (W32-B, library.cs ShareWordOf), shown as it comes ----------------
// The words (SHARING 42 %, WAITING · NO INTERNET, ON YOUTUBE · PRIVATE, SHARE FAILED · QUOTA, ...) are the server's, the same on the
// deck and in the voice; this file only picks the chip's colour from the state's kind. cls: done | busy | wait | bad | ask
// (S1/I15, design.css .status-chip: done green, ask amber, bad red, busy and wait plain). null = nothing said on the card.
const SHARE_CLS = { shared: 'done', sharing: 'busy', queued: 'wait', offline: 'wait', failed: 'bad', signin: 'ask' };
function shareLabel(s, word) {
  const cls = SHARE_CLS[(s || {}).kind];
  return cls && word ? { t: word, cls } : null;
}
// the open card's row: the word whatever the state (a race nothing was pressed on says NOT SHARED, or SIGN IN)
const shareRow = (s, word) => shareLabel(s, word) || { t: word || '', cls: word === SHARE_ASK ? 'ask' : 'wait' };
const SHARE_ASK = 'SIGN IN';                  // the server's word for "not signed in" (library.cs WordSignIn): only its colour is picked here
const SHARE_NOW = 'PREPARING';              // what a press says until the next list: the server's word for "the second copy is being cut"
const chipCls = c => 'status-chip' + (c === 'done' ? ' c-ok' : c === 'bad' ? ' c-bad' : c === 'ask' ? ' c-wait' : '');
// MB as a size: one decimal GB from 1 GB up
const sizeLabel = mb => mb >= 1024 ? (mb / 1024).toFixed(1) + ' GB' : Math.round(mb) + ' MB';
const isShared = r => r.state && r.state.kind === 'shared';
const busySharing = r => r.state && /^(queued|sharing|offline|signin)$/.test(r.state.kind);
const canShare = r => !isShared(r) && !busySharing(r);
const hlOf = r => (r.isRace && r.hl && r.hl.sec >= HL_MIN ? r.hl : null);
const hlCan = h => !!h && !/^(shared|queued|sharing|offline|signin)$/.test((h.state || {}).kind || '');

// W1-6 TALK OVER IT: the race's "talk" (commentary.cs): none | preparing | talking | mixing | ready | shared | failed
const talkOf = r => r.talk || { kind: 'none' };
const talkBusy = r => /^(preparing|talking|mixing)$/.test(talkOf(r).kind);
// the TALK row of the open card (null = nothing to say yet); share = SHARE TALK goes beside it
function talkLine(r) {
  const t = talkOf(r), yt = t.yt || { kind: 'none' };
  switch (t.kind) {
    case 'ready':
      // the talk-over video's word is irdash's too (r.talkWord, the same list as the race's)
      if (yt.kind === 'sharing') return { t: r.talkWord || '', cls: 'busy' };
      if (yt.kind === 'queued' || yt.kind === 'offline' || yt.kind === 'signin') return { t: r.talkWord || '', cls: 'wait' };
      if (yt.kind === 'failed') return { t: r.talkWord || '', cls: 'bad', share: true };
      return { t: 'Ready', cls: 'done', share: true };       // a stall figure goes to irdash's log, not on the screen
    case 'shared': return { t: r.talkWord || '', cls: 'done' };
    case 'failed': return t.error ? { t: 'Failed', cls: 'bad', why: t.error.split(/\.\s/)[0].replace(/\.$/, '') } : t.note ? { t: 'Stopped', cls: 'wait' } : null;
  }
  return null;
}

// H1 data, decision 12 form: P8 /12 ▲4 3x iR EST +18 (Fmt.result); practice and qualifying: the kind and the laps instead
function resultHtml(r, card) {      // card: the 600 px card, whose SOF sits on the foot line (W46-C), not in the result
  if (!r.isRace) return '<span class="res pq"><span class="kind">' + esc(Fmt.sessionName(r.type)) + '</span><b class="laps">' + plural(r.laps || 0, 'lap') + '</b></span>';
  // P2: an abandoned restart is DNF (96 px, --ink-3) and the lap it stopped on; no /12, no =, no incidents
  // W27-B: no start, no finish, no lap time: NO RESULT (the label of a practice row, --ink-3), never DNF · LAP 1
  if (Fmt.noResult && Fmt.noResult(r)) return '<span class="res pq"><span class="kind">NO RESULT</span></span>';
  if (abandoned(r)) return '<span class="res dnf"><b class="pos">DNF</b><span class="lapn">Lap ' + Math.max(1, r.laps || 0) + '</span></span>';
  return '<span class="res">' + Fmt.result(r).filter(p => !(card && p.k === 'sof')).map(p => p.k === 'pos' ? '<b class="pos">' + esc(p.t) + '</b>'
    : '<span class="' + p.k + (p.cls ? ' ' + p.cls : '') + '">' + esc(p.t) + '</span>').join('') + '</span>';
}
// the best lap: 1:37.385 with a PB chip when this session set it, else the PB beside it. P2 (item 7): no clean lap but a timed one:
// the fastest timed lap in --timing-invalid with NOT CLEAN beside it; BEST – only when nothing has a time
// W19-C: CLEAN 18/21 takes NOT CLEAN's place on every card that has the counts. W17-E: open = true on the open card only: MEDIAN +0.412 sits beside FIELD (closed cards never change)
function lapHtml(r, open) {
  const s = Fmt.shownLap ? Fmt.shownLap(r) : (r.best > 0 ? { s: r.best, t: Fmt.lap(r.best), clean: true } : null);
  if (!s) return '<span class="lbl">Best</span><span class="best none">' + Fmt.none + '</span>';
  if (!s.clean) return '<span class="best nc">' + esc(s.t) + '</span><span class="nclbl">' + (cleanOf(r) || 'Not clean') + '</span>';
  const same = r.pb > 0 && Math.abs(r.pb - r.best) < 0.0005;
  return '<span class="best">' + Fmt.lap(r.best) + '</span>' +
    (r.pbNew && (same || !(r.pb > 0)) ? '<span class="pb">PB</span>' : r.pb > 0 && !same ? '<span class="pbref"><i>PB</i> ' + Fmt.lap(r.pb) + '</span>' : fieldHtml(r)) + (open ? medianHtml(r) : '');
}
// W17-E: CLEAN 18/21 (clean laps of total, the debrief's cleanLaps and totalLaps); '' when either is missing
function cleanOf(r) {
  return typeof r.cleanLaps === 'number' && r.totalLaps > 0 && r.cleanLaps >= 0 && r.cleanLaps <= r.totalLaps ? 'Clean ' + r.cleanLaps + '/' + r.totalLaps : '';
}
// W17-E: MEDIAN +0.412 (his median clean lap minus his best, the debrief's pace median and best; plus = slower); '' when either is missing
function medianHtml(r) {
  const m = r.pace && r.pace.median;
  if (!(m > 0) || !(r.best > 0)) return '';
  return '<span class="pbref medref"><i>MEDIAN</i> ' + Fmt.gap(m - r.best) + '</span>';
}
// W11-E: where the PB chip would sit and there is none: FIELD +0.026 (his average lap minus the field's, review's pace pair; plus = slower).
// The PB chip wins; no pace (no review for this race yet) draws nothing. A label and a number, in the dim tone.
function fieldHtml(r) {
  const p = r.pace;
  if (!r.isRace || !p || !(p.mine > 0) || !(p.field > 0)) return '';
  return '<span class="pbref fieldref"><i>FIELD</i> ' + Fmt.gap(p.mine - p.field) + '</span>';
}
const thumbUrl = r => THUMBS ? THUMBS + encodeURIComponent(r.id) + '.jpg' : '/api/library/thumb?id=' + encodeURIComponent(r.id) + '&w=600';
const picHtml = r => r.thumb ? '<img class="pic" alt="" loading="lazy" src="' + esc(thumbUrl(r)) + '" onerror="this.parentNode.classList.add(\'nothumb\');this.remove()"><i class="scrim"></i>' : '';

// one race, one card: date · state / result / best lap / track · car · highlights. The card is the button.
function cardHtml(r, on, selecting) {
  // W14-F: a race whose exported video left Videos\Paddock says EXPORT MISSING in the share chip's slot (warning tone); the card stays as it is
  const sl = r.exportMissing ? { t: 'Export missing', cls: 'ask' } : shareLabel(r.state, r.shareWord);
  return '<button type="button" class="card' + (on ? ' on' : '') + (r.thumb ? '' : ' nothumb') + '" data-id="' + esc(r.id) + '"' +
    (selecting ? ' aria-pressed="' + on + '"' : '') + '>' + picHtml(r) +
    (selecting ? '<i class="tick"></i>' : '') +
    '<span class="c-top"><span class="when">' + esc(whenLabel(r.startMs)) + (r.kept ? DOT + 'Kept' : '') + '</span>' +
      // P3 (findings-pass-3 item 17): ON YOUTUBE is a quiet word with a green dot, not the OUT chip's filled block
      (sl ? (isShared(r) ? '<span class="share yt"><i class="ydot"></i>' + esc(sl.t) + '</span>' : '<span class="share ' + chipCls(sl.cls) + ' ' + sl.cls + '">' + esc(sl.t) + '</span>') : '') + '</span>' +
    resultHtml(r, true) +
    // W46-C: the kind of race (OFFICIAL, AI RACE, RACE) at the right of the lap line, the one free place on a 600 px card (the top
    // line's date and share state fill it); an official race's series takes the car's place on the foot line, SOF at its right
    '<span class="lap"><span class="lt">' + lapHtml(r) + '</span>' + (r.isRace ? '<span class="kd">' + esc(Fmt.raceKind({ official: r.official, ai: r.ai })) + '</span>' : '') + '</span>' +
    '<span class="c-foot"><span class="where">' + esc(Fmt.trackShort(r.track)) + (r.official && r.series ? DOT + esc(r.series) : r.car ? DOT + esc(carShort(r.car)) : '') + '</span>' +
      (r.official && r.sof > 0 ? '<span class="sof">SOF ' + esc(r.sof) + '</span>' : '') +
      (r.hlWord ? '<span class="hl">' + esc(r.hlWord) + '</span>' : '') + '</span>' +
    '</button>';
}

const Races = {
  data: null, failed: false, tab: 'races', ticks: new Set(), lastTick: '', openId: '', selecting: false, pick: false,
  deleting: new Set(), goneDry: new Set(),      // cards hidden while their DELETE is on its way (and, in ?dry=1, for good)
  seenOnline: false, wasDriving: null, wasOffline: null, toastTimer: 0, undoTimer: 0, undoIds: null, signinWanted: false, sharing: false,

  init() {
    root.querySelectorAll('.tab').forEach(b => b.addEventListener('click', () => this.setTab(b.dataset.tab)));
    $('grid').addEventListener('click', e => this.gridClick(e));
    $('selBtn').addEventListener('click', () => this.setSelecting(true));
    $('selShared').addEventListener('click', () => this.selectShared());
    $('selNoLaps').addEventListener('click', () => this.selectNoLaps());
    $('barShare').addEventListener('click', () => this.share([...this.ticks]));
    $('barDelete').addEventListener('click', () => this.del([...this.ticks]));
    $('barCancel').addEventListener('click', () => this.setSelecting(false));
    $('disk').addEventListener('click', e => { if (e.target.closest('[data-act="free"]')) this.freeUp(); });
    $('rcBanner').addEventListener('click', e => { if (e.target.closest('[data-act="signin"]')) this.signIn(); });
    $('open').addEventListener('click', e => this.openClick(e));
    $('undo').addEventListener('click', e => { const b = e.target.closest('[data-act="undo"]'); if (b) this.undo(b.dataset.batch); });
    // Esc closes this page's own layer first (and stops there); with nothing open it goes on to the shell, which goes HOME
    offKey = e => {
      if (e.key !== 'Escape') return;
      if (this.pick) { this.pick = false; this.draw(); }
      else if (this.openId) this.openRace('');
      else if (this.selecting) this.setSelecting(false);
      else return;
      e.stopPropagation(); e.preventDefault();
    };
    document.addEventListener('keydown', offKey);
    // W0-5: no timer. The list loads again when irdash says it changed; the rig's state (driving, online) comes on the push.
    data.onList('races', () => this.load());
    data.on('state', () => this.rigChanged());
    data.on('online', () => this.rigChanged());
    this.rigChanged();
    this.load();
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
      if (root !== me) return;                       // the page went meanwhile
      this.data = j; this.failed = false; this.loadedAt = performance.now();
    } catch (e) { if (root !== me) return; this.failed = true; }
    // ticks of races that are gone (deleted from the deck, say) go too
    const ids = new Set(this.races().map(r => r.id));
    [...this.ticks].forEach(id => { if (!ids.has(id)) this.ticks.delete(id); });
    this.wasOffline = null; this.rigChanged();
    this.draw();
  },

  // newest first (the server sends them so; sorted again so a card put back by UNDO lands in its place). The list is what irdash
  // says, minus only the cards whose DELETE is still on its way: a refusal or an UNDO from the deck shows on the next load.
  races() { return ((this.data && this.data.races) || []).filter(r => !this.deleting.has(r.id) && !this.goneDry.has(r.id)).sort((a, b) => (b.startMs || 0) - (a.startMs || 0)); },
  shown() {
    const all = this.races();
    // P2 (item 1): RACES holds the races he raced; an abandoned restart shows under ALL only
    return this.tab === 'all' ? all : this.tab === 'pq' ? all.filter(r => !r.isRace) : all.filter(r => r.isRace && !abandoned(r));
  },
  find(id) { return this.races().find(r => r.id === id); },
  youtube() { return (this.data && this.data.youtube) || { signedIn: false, privacy: 'private', template: 1 }; },

  // a tab shows other cards: the ticks go, so DELETE never takes a race he cannot see
  setTab(t) {
    this.tab = t; this.ticks.clear(); this.lastTick = '';
    root.querySelectorAll('.tab').forEach(b => { const on = b.dataset.tab === t; b.classList.toggle('on', on); b.setAttribute('aria-selected', on); });
    this.draw();
  },
  setSelecting(on) { this.selecting = !!on; this.ticks.clear(); this.lastTick = ''; if (!on) this.signinWanted = false; this.draw(); },

  // ---------------- drawing ----------------
  draw() {
    if (!root) return;                             // an answer that came after the page went
    const driving = !!this.wasDriving;
    $('driving').hidden = !driving;
    root.querySelector('header.bar').hidden = driving;
    $('grid').hidden = driving;
    if (driving) { $('rcBanner').hidden = true; ctx.banner(null); $('open').hidden = true; return; }
    this.drawBar();
    this.drawGrid();
    this.drawBanner();
    this.drawOpen();
    $('rcToast').classList.toggle('up', !$('undo').hidden);
  },

  // the row: tabs or (select mode) the count and its keys; DISK FULL only when space is low; SELECT at the end
  drawBar() {
    const sel = this.selecting, n = this.ticks.size;
    $('tabs').hidden = sel; $('sel').hidden = !sel; $('selBtn').hidden = sel || !this.shown().length;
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
    // W32-C: a race the recorder kept as segments for lack of disk (storage.segments) is one amber chip, low space or not
    const seg = st && st.segments > 0 ? '<span class="' + chipCls('ask') + ' seg">Segments' + DOT + 'Disk</span>' : '';
    if (st && st.lowSpace) {
      const fu = st.freeUp || { count: 0, gb: 0 };
      d.innerHTML = '<span class="full">Disk full</span><span class="left">' + (st.freeGb | 0) + ' GB free</span>' +
        (fu.count > 0 ? '<button type="button" class="btn gold" data-act="free">Free up ' + Math.max(1, Math.round(fu.gb)) + ' GB</button>' : '<span class="left">None to free</span>') + seg;
      d.hidden = false;
    } else if (seg) { d.innerHTML = seg; d.hidden = false; }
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

  // offline is the shell's banner ("Paddock offline"); a list that would not load while irdash answers is this page's one
  // line (ctx.banner). Here only the sign-in that sharing needs (once a race is ticked or opened).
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

  drawOpen() {
    const o = $('open'), r = this.openId ? this.find(this.openId) : null;
    if (!r) { o.hidden = true; if (this.openId) { this.openId = ''; this.pick = false; } return; }
    const h = hlOf(r), t = talkOf(r), tl = talkLine(r);
    const total = r.sec > 0 ? r.sec : Math.max(1, ...(r.markers || []).map(m => m.sec));
    const marks = (r.markers || []).slice().sort((a, b) => a.sec - b.sec);
    const dots = marks.map(m => '<i class="dot k-' + esc(m.kind) + '" style="left:' + Math.max(0, Math.min(100, 100 * m.sec / total)).toFixed(2) + '%"></i>').join('');
    const chips = marks.map(m => '<li class="mark k-' + esc(m.kind) + '"><b>' + mmss(m.sec) + '</b> ' + esc(m.label) + '</li>').join('');
    const url = isShared(r) && r.state.url ? r.state.url : '', turl = t.kind === 'shared' && t.url ? t.url : '';
    // the state rows: RACE, HIGHLIGHTS, TALK (a label and a value; the reason under it in a few words)
    const row = (lbl, v, why, extra) => '<div class="srow"><span class="lbl">' + lbl + '</span><span class="val ' + v.cls + '">' + esc(v.t) + '</span>' + (extra || '') +
      (why ? '<span class="why">' + esc(why) + '</span>' : '') + '</div>';
    // W32-B: the server's word says it all (the reason is in it: WAITING · 9 AM, SHARE FAILED · QUOTA), so the open card has no second line
    const rows = row('Race', shareRow(r.state, r.shareWord)) + (h ? row('Highlights', shareRow(h.state, h.shareWord)) : '') +
      (tl ? row('Talk', tl, tl.why, tl.share ? '<button type="button" class="btn" data-act="sharetalk">Share talk</button>' : '') : '');
    o.innerHTML =
      '<div class="o-top"><button type="button" class="btn" data-act="close">Back</button></div>' +
      '<div class="o-main">' +
        '<div class="o-pic' + (r.thumb ? '' : ' nothumb') + '">' + (r.thumb ? '<img alt="" src="' + esc(thumbUrl(r)) + '" onerror="this.parentNode.classList.add(\'nothumb\');this.remove()">' : '') + '<div class="ghost">' + esc(Fmt.trackShort(r.track)) + '</div></div>' +
        '<div class="o-facts">' +
          (r.isRace ? '<div class="o-kind">' + esc(Fmt.raceKind(r)) + '</div>' : '') +
          '<div class="when">' + esc(whenLabel(r.startMs)) + (r.kept ? DOT + 'Kept' : '') + '</div>' +
          '<div class="o-track">' + esc(r.track) + '</div>' +
          (r.config ? '<div class="o-config">' + esc(r.config) + '</div>' : '') +
          '<div class="o-car">' + esc(r.car) + '</div>' +
          resultHtml(r) +
          '<div class="o-best">' + (r.best > 0 ? '<span class="lbl">Best</span>' + lapHtml(r, true) + (r.bestLap ? '<span class="lbl">Lap</span><span class="n">' + r.bestLap + '</span>' : '') : lapHtml(r, true)) + '</div>' +
          '<div class="o-line">' + plural(r.laps || 0, 'lap') + (r.counted ? DOT + r.counted + ' clean' : '') + DOT + Fmt.dur(r.sec) + '</div>' +
          '<div class="o-state">' + rows + '</div>' +
          (url ? '<div class="o-link"><input id="linkField" readonly value="' + esc(url) + '" aria-label="YouTube link"><button type="button" class="btn" data-act="copy">Copy link</button></div>' : '') +
          (turl ? '<div class="o-link"><input id="talkLink" readonly value="' + esc(turl) + '" aria-label="YouTube link with commentary"><button type="button" class="btn" data-act="copytalk">Copy link</button></div>' : '') +
        '</div>' +
      '</div>' +
      (talkBusy(r) ? this.talkBar(r) : this.pick ? this.pickRow(r) : this.keys(r)) +
      (marks.length ? '<div class="o-time"><div class="rail">' + dots + '</div><ul class="marks">' + chips + '</ul></div>' : '');
    o.hidden = false;
    this.talkTick();
  },

  // six keys, 72 px, one row. HIGHLIGHTS only with a clip (its slot stays, so the keys never move). SHARE is the one gold key:
  // with highlights it opens the pick (RACE / HIGHLIGHTS), without it shares the race; nothing left to share: a label in its place.
  keys(r) {
    const h = hlOf(r), t = talkOf(r), raceOk = canShare(r), hlOk = hlCan(h);
    const st = shareRow(r.state, r.shareWord);
    const share = raceOk || hlOk ? '<button type="button" class="btn gold" data-act="share">Share</button>'
      : '<div class="keylabel ' + st.cls + '">' + esc(st.t) + '</div>';
    return '<div class="o-keys">' +
      '<button type="button" class="btn" data-act="watch">Watch</button>' +
      (h ? '<button type="button" class="btn" data-act="watchhl">Highlights</button>' : '<div class="slot"></div>') +
      share +
      // on YouTube with his commentary already: a label in its place (a press would only be refused)
      (t.kind === 'shared' ? '<div class="keylabel done">Talk on YouTube</div>' : '<button type="button" class="btn" data-act="talk">Talk over it</button>') +
      '<button type="button" class="btn" data-act="review">Review</button>' +
      '<button type="button" class="btn danger" data-act="delete">Delete</button>' +
    '</div>';
  },
  // SHARE with highlights: which video (+ 9:16 vertical Short & LosslessCut markers).
  pickRow(r) {
    const h = hlOf(r), one = (ok, act, name, s, word) => ok ? '<button type="button" class="btn pickkey" data-act="' + act + '">' + name + '</button>'
      : '<div class="keylabel ' + shareRow(s, word).cls + '">' + name.split(' ')[0] + DOT + esc(shareRow(s, word).t) + '</div>';
    return '<div class="o-keys pick">' + one(canShare(r), 'sharerace', 'Race ' + mmss(r.sec), r.state, r.shareWord) +
      (h ? one(hlCan(h), 'sharehl', 'Highlights ' + mmss(h.sec), h.state, h.shareWord) : '') +
      '<button type="button" class="btn pickkey" data-act="short916">Short 9:16</button>' +
      '<button type="button" class="btn pickkey" data-act="exportllc">Export .LLC</button>' +
      '<button type="button" class="btn" data-act="pickcancel">Cancel</button></div>';
  },

  // W1-6: while he talks the keys give way to one bar: TALKING 3:12, the microphone, one red STOP (the deck shows the same)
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
  // the counter runs on the page from the server's seconds (no request: the list reloads only when irdash says it changed)
  talkTick() {
    clearTimeout(this.talkTimer);
    if (!root) return;
    const r = this.openId && this.find(this.openId);
    if (!r || talkOf(r).kind !== 'talking') return;
    const c = $('talkClock'); if (c) c.textContent = 'Talking ' + mmss(this.talkSec(talkOf(r)));
    this.talkTimer = setTimeout(() => this.talkTick(), 1000);
  },

  // ---------------- pressing ----------------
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
  // recordings with no lap at all (not kept, not on YouTube): the space they hold is the reason; DELETE does the rest
  noLaps() { return this.shown().filter(r => !r.laps && !r.kept && !isShared(r)); },
  // a second press unticks exactly those
  selectNoLaps() {
    const ids = this.noLaps().map(r => r.id), all = ids.length > 0 && ids.every(id => this.ticks.has(id));
    ids.forEach(id => { if (all) this.ticks.delete(id); else this.ticks.add(id); });
    this.lastTick = ''; this.draw();
  },
  clearTicks() { this.setSelecting(false); },

  openRace(id) { this.openId = id || ''; this.pick = false; if (!id) this.signinWanted = false; this.draw(); },
  openClick(e) {
    const b = e.target.closest('[data-act]'); if (!b || b.disabled) return;
    const r = this.find(this.openId); if (!r) return;
    switch (b.dataset.act) {
      case 'close': return this.openRace('');
      case 'watch': return this.watch(r.id);
      case 'watchhl': return this.watch(r.id + ':h');
      case 'share':
        if (hlOf(r)) { this.pick = true; return this.draw(); }
        return this.share([r.id]);
      case 'sharerace': this.pick = false; return this.share([r.id]);
      case 'sharehl': this.pick = false; return this.shareHl(r.id);
      case 'short916': this.pick = false; return this.makeShort(r.id);
      case 'exportllc': this.pick = false; return this.exportLlc(r.id);
      case 'pickcancel': this.pick = false; return this.draw();
      case 'review': return this.review(r);
      case 'delete': return this.del([r.id]);
      case 'copy': return this.copy('linkField');
      case 'copytalk': return this.copy('talkLink');
      case 'talk': return this.talk(r);
      case 'talkstop': return this.talkStop(r);
      case 'sharetalk': return this.shareTalk(r);
    }
  },

  // ---------------- commands ----------------
  // every command goes through /api/do (data.fetch adds the X-Paddock header); the library answers JSON with "say", the session
  // guard answers 409 in plain text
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
      const f = data.fetch;
      const r = await f(url, { cache: 'no-store' }), t = await r.text();
      let j = null; try { j = JSON.parse(t); } catch (e) { j = { say: r.status === 409 ? this.notNow(c) : t.length < 200 ? t : '' }; }
      return { ok: r.ok, status: r.status, json: j || {} };
    } catch (e) { return { ok: false, status: 0, json: { say: 'Not answering' } }; }
  },

  // the session guard (W0-2) answers 409 in plain text: in a few words, after the session
  notNow() { return 'Not during a session'; },

  async del(ids) {
    ids = ids.filter(id => this.find(id)); if (!ids.length) return;
    // the cards leave at once; what irdash then lists decides (a race it could not move comes back)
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
    if (this.sharing) return;                       // a second click before the answer is the same press
    ids = ids.filter(id => { const r = this.find(id); return r && canShare(r); });
    if (!ids.length) return this.toast('NOTHING TO SHARE');   // the server's own label for it (library.cs); the page holds no share word of its own (copy-lint D)
    this.sharing = true;
    try {
      const r = await this.cmd('raceshare', ids.join('|'));
      if (r.json.signin) this.signinWanted = true;   // not signed in: nothing was cut; the banner's key comes first
      if (r.ok && !r.json.signin) {
        // the card says PREPARING at once; the next list from irdash carries the real state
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

  // REVIEW opens the REVIEW door at this race (at=<startMs>)
  review(r) { ctx.go('review', { at: r.startMs || 0 }); },

  // W1-6 TALK OVER IT: irdash plays the race on the middle screen and records the microphone; STOP ends it and mixes
  async talk(r) {
    const was = r.talk;
    r.talk = { kind: 'preparing', sec: 0 }; this.draw();       // the bar at once; the next list from irdash carries the real state
    const a = await this.cmd('racetalk', r.id);
    if (!a.ok) { r.talk = was; this.draw(); this.toast(esc(a.json.say || 'DID NOT START'), true); }
  },
  async talkStop(r) {
    const a = await this.cmd('racetalkstop', r.id);
    if (a.ok && talkOf(r).kind !== 'mixing') { r.talk = Object.assign({}, talkOf(r), { kind: talkOf(r).kind === 'preparing' ? 'none' : 'mixing' }); this.draw(); }
    if (!a.ok) this.toast(esc(a.json.say || 'Did not stop'), true);
  },
  async shareTalk(r) {
    const a = await this.cmd('raceshare', r.id + ':c');
    if (a.json.signin) this.signinWanted = true;
    if (a.ok && !a.json.signin) { r.talk = Object.assign({}, talkOf(r), { yt: { kind: 'queued', pct: 0 } }); r.talkWord = SHARE_NOW; }
    this.draw();
    this.toast(esc(a.json.say || (a.ok ? 'Sharing talk' : 'Share failed')), !a.ok && !a.json.signin);
  },

  // W1-11: the highlights are their own YouTube video (raceshare a=<id>:h); the full race is not touched
  async shareHl(id) {
    const r = this.find(id); if (!r || !r.hl) return;
    const a = await this.cmd('raceshare', id + ':h');
    if (a.json.signin) this.signinWanted = true;
    if (a.ok && !a.json.signin) r.hl = Object.assign({}, r.hl, { state: { kind: 'queued', pct: 0 }, shareWord: SHARE_NOW });
    this.draw();
    this.toast(esc(a.json.say || (a.ok ? 'Sharing highlights' : 'Share failed')), !a.ok && !a.json.signin);
  },

  async makeShort(id) {
    const a = await this.cmd('short', id);
    this.toast(esc(a.json.say || (a.ok ? 'Rendering 9:16 Short' : 'Short failed')), !a.ok);
  },

  async exportLlc(id) {
    const a = await this.cmd('llc', id);
    this.toast(esc(a.json.say || (a.ok ? 'LosslessCut exported' : 'Export failed')), !a.ok);
  },

  copy(field) {
    const f = $(field || 'linkField'); if (!f) return;
    const done = () => this.toast('Link copied');
    const pick = () => { f.focus(); f.select(); try { if (document.execCommand('copy')) return done(); } catch (e) { } this.toast('Link selected · Ctrl+C'); };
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

  // ---------------- messages: the UNDO note keeps its own 8 s; other messages sit above it; none while driving ----------------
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
const FRESH = { data: null, failed: false, tab: 'races', lastTick: '', openId: '', selecting: false, pick: false, seenOnline: false, wasDriving: null, wasOffline: null,
  undoIds: null, signinWanted: false, sharing: false, loadedAt: 0 };
window.Races = Races;                              // tests drive it (Races.load, Races.hideUndo)

// the page module (W3-1 contract): mount into the shell's page area, unmount leaves nothing behind
export default {
  name: 'races', title: 'RACES',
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
  },
  unmount() {
    if (offKey) document.removeEventListener('keydown', offKey);
    offKey = null;
    [Races.toastTimer, Races.undoTimer, Races.talkTimer].forEach(t => clearTimeout(t));
    document.body.classList.remove('page-bar');
    root = null; ctx = null;                         // the shell ends the subscriptions (ctx.data) and empties the page area
  },
};
