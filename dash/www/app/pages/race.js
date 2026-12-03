/* THE RACE SCREEN, version 3 (docs/rework/1000x/PLAN.md section 2; design rules docs/rework/1000x/design-system.md).
   Peter, 2 Dec 2026, from the sim: split times at 1 decimal are "not at all how racing is"; no lap numbers; no numbers on the map.
   The broadcast timing standard (PLAN 1): thousandths on every gap, interval, delta and sector; lap times m:ss.mmm; P and the lap counter
   always; purple = class fastest, green = own best, plain ink otherwise; iRacing's F3 lap colours on the relative; 3-letter status chips.
   Zones: A the strip (P, class P, lap counter or laps to go, places gained, incidents, one fuel chip), B the relative (three ahead on
   track, YOU, three behind), C the map (lib/map.js draws it; this page only hands it one object per car, PLAN 3 last paragraph),
   D the delta to the session best (PB when an all-time best exists) with the sectors and the running lap clock, E the standings
   (every car, grouped by class).
   Where the numbers come from (nothing is asked for besides the one stream and the map's one /trackmap):
     - irdash's state push, the "race" part (every 250 ms while driving; PLAN 3): board, rel, sectors, fastest, grid, gained, rejoin, lap,
       and the older keys (pos, of, classPos, classOf, lapNum, laps, toGo, inc, fuel, pit, flags). irdash is the one truth: this page never
       works out a gap, a best lap or a position itself. Every value may be null: the page shows the dash.
     - the stream's race set (15 Hz): the map positions (CarIdxLapDistPct), the live delta (LapDeltaToSessionBestLap) and lap clock
       (LapCurrentLapTime), the time left.
     - the session part: class names and colours, car numbers and names when the board has none, the sector lines.
   Cadence: drawn 4 times a second; every digit may change on a draw, a value is written only when its text changed (never twice in a draw).
   The flag itself is the shell's (the same table as the light box and the edge glow); here it is only a 2 s flash of the strip. */
(function () {
  'use strict';
  var F = window.Fmt, NONE = F.none;
  var $ = function (id) { return document.getElementById(id); };
  var num = function (x) { return typeof x === 'number' && isFinite(x); };
  var arr = function (x) { return Array.isArray(x) ? x : []; };
  var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
  var same = function (a, b) { return num(a) && num(b) && Math.abs(a - b) < 0.0005; };
  var TICK = 260;                 // a little over 250 ms: never 5 draws inside one second
  var FLASH_MS = 2000, STALE_MS = 3000, MARK_MS = 3000, GAL = 3.785412;
  var E_ROOM = 920, HEAD_H = 32, GAP_H = 8, ROW_MIN = 34, ROW_WIN = 40, ROW_MAX = 72, E_SLOTS = 34, REL_ROWS = 7;

  var R = window.RacePage = {
    v: null, frameAt: 0, sessRef: null, drivers: {}, classes: {}, nClasses: 0, sessKey: null,
    flagSeen: false, flagWas: '', flashName: '', flashUntil: 0, wasShown: false,
    flagFrom: null, shownFrom: null,     // tests: where the flag and "shown" come from when the page runs on its own
    bSlots: [], eSlots: [], drawn: 0, marks: {},
    map: null, mapKey: '', mapCars: [],  // lib/map.js (an ES module, loaded once at start); the track it shows; the cars last given to it

    shown: function () {
      if (R.shownFrom) return !!R.shownFrom();
      try { if (window.parent !== window && window.parent.RaceSwitch) return !!window.parent.RaceSwitch.on; } catch (e) { }
      return true;
    },

    init: function () {
      // B: seven fixed rows; E: enough rows for a 24-car, 3-class field and a window round YOU in a bigger one
      var cells = '<span class="p"></span><span class="pl"></span><span class="nm"></span><span class="ch"></span><span class="lt"></span><span class="gp"></span>';
      for (var i = 0; i < REL_ROWS; i++) R.bSlots.push(R.makeRow($('bRows'), 'rr', cells));
      var ecells = '<span class="p"></span><span class="mk"></span><span class="pl"></span><span class="nm"></span><span class="ch"></span><span class="lt"></span><span class="gp"></span><span class="iv"></span>';
      for (var j = 0; j < E_SLOTS; j++) R.eSlots.push(R.makeRow($('eRows'), 'row', ecells));
      data.on('frame', function (v) { R.frame(v); });
      data.telemetry('race', 15);         // its own connection asks for the race set; inside HOME, HOME asks
      try { import('../lib/map.js').then(function (m) { R.map = m.Map || m.default || null; }, function () { R.map = null; }); } catch (e) { R.map = null; }
      setInterval(R.tick, TICK);
      R.tick();
    },
    makeRow: function (box, cls, cells) {
      var el = document.createElement('div'); el.className = cls; el.hidden = true; el.innerHTML = cells; box.appendChild(el);
      var s = { el: el, car: -1 }; [].forEach.call(el.children, function (c) { s[c.className] = c; });
      return s;
    },

    tick: function () {
      if (document.hidden) return;
      var sh = R.shown();
      if (sh && !R.wasShown) R.flagSeen = false;          // coming up: a flag already out is not new
      R.wasShown = sh;
      if (!sh) return;
      try { R.draw(performance.now()); } catch (e) { console.error(e); }
    },

    frame: function (v) {
      R.v = v; R.frameAt = performance.now();
      var s = data.state && data.state.session, key = v.SessionNum + '|' + (s ? s.ver : '');
      if (key !== R.sessKey) { R.sessKey = key; R.marks = {}; }
    },

    /* ---------------- the session part: names, numbers, class names and colours ---------------- */
    session: function () {
      var s = data.state && data.state.session;
      if (s === R.sessRef) return;
      R.sessRef = s; R.drivers = {}; R.classes = {};
      var list = (s && s.DriverInfo && s.DriverInfo.Drivers) || [];
      for (var i = 0; i < list.length; i++) {
        var d = list[i], idx = parseInt(d.CarIdx, 10);
        if (!(idx >= 0)) continue;
        var cls = String(d.CarClassID || ''), pace = d.CarIsPaceCar === '1', spec = d.IsSpectator === '1';
        R.drivers[idx] = { idx: idx, num: d.CarNumber || '', name: shortName(d.UserName), cls: cls, pace: pace, spec: spec };
        if (!pace && !spec && !R.classes[cls]) { var col = classColor(d.CarClassColor); R.classes[cls] = { name: d.CarClassShortName || '', color: col, dark: isDark(col), n: 0 }; }
        if (!pace && !spec) R.classes[cls].n++;
      }
      R.nClasses = Object.keys(R.classes).length;
    },
    multi: function (r) { return R.nClasses > 1 || !!(r && r.multiclass); },
    cls: function (id) { return R.classes[String(id)] || { name: '', color: 'var(--raise)', dark: true, n: 0 }; },

    meIdx: function () {
      var r = R.race(), v = R.v;
      if (r && r.me && num(r.me.idx)) return r.me.idx;
      if (v && num(v.PlayerCarIdx)) return v.PlayerCarIdx;
      var s = R.sessRef; return s && s.DriverInfo ? parseInt(s.DriverInfo.DriverCarIdx, 10) : -1;
    },
    race: function () { return data.state ? data.state.race || null : null; },
    board: function (r) { return arr(r && r.board); },
    meRow: function (r) { var b = R.board(r); for (var i = 0; i < b.length; i++) if (b[i] && b[i].me) return b[i]; return null; },
    lapNo: function (r) { if (r && num(r.lapNum)) return r.lapNum; var v = R.v; return v && num(v.Lap) ? v.Lap : null; },
    sessType: function (r) {
      if (r && r.type) return r.type;
      var s = R.sessRef, v = R.v, list = s && s.SessionInfo && s.SessionInfo.Sessions;
      if (!list || !v || !num(v.SessionNum)) return '';
      for (var i = 0; i < list.length; i++) if (parseInt(list[i].SessionNum, 10) === v.SessionNum) return list[i].SessionType || list[i].SessionName || '';
      return '';
    },
    isRace: function (r) { var t = R.sessType(r); if (!t) return true; var n = F.sessionName(t); return n === 'Race' || n === 'AI race'; },
    timeLeft: function (r, fresh) {
      var ok = function (t) { return num(t) && t >= 0 && t < 7 * 86400; }, v = R.v;   // iRacing says 604800 (a week) for "unlimited"
      if (fresh && v && ok(v.SessionTimeRemain)) return v.SessionTimeRemain;
      return r && ok(r.timeLeft) ? r.timeLeft : null;
    },
    flag: function () {
      if (R.flagFrom) return R.flagFrom() || '';
      try { if (window.parent !== window && window.parent.UI) return window.parent.UI.flagName || ''; } catch (e) { }
      return '';
    },
    // a car's name and number: the board's, else the session's
    who: function (row) {
      var d = R.drivers[row.idx] || {};
      return { num: row.num != null && row.num !== '' ? String(row.num) : d.num || '', name: row.name || d.name || '' };
    },
    // a lap time's colour (PLAN 1.6): purple = the class's fastest lap, green = that car's own best, plain otherwise
    lapTone: function (last, best, fast) { return !num(last) ? '' : fast && same(last, best) ? ' pu' : same(last, best) ? ' gr' : ''; },

    /* ---------------- drawing, 4 times a second ---------------- */
    draw: function (now) {
      R.session(); R.drawn++;
      var r = R.race(), v = R.v, root = $('race');
      var fresh = !!v && now - R.frameAt < STALE_MS, any = !!v || !!r;
      var pit = !!(r && r.pit && r.pit.onRoad) || !!(fresh && v.OnPitRoad);
      var caution = !!(r && r.flags && r.flags.caution);
      var race = R.isRace(r);
      put(root, 'race' + (any ? '' : ' nodata') + (v && !fresh ? ' stale' : '') + (pit ? ' pit' : '') + (caution && !pit ? ' caution' : '') + (race ? '' : ' practice') + (R.multi(r) ? ' multi' : ''), 'className');
      R.drawA(r, v, now, fresh, caution, race, any, pit);
      R.drawB(r, any);
      R.drawMap(r);
      R.drawD(r, v, fresh);
      R.drawE(r, now, pit, any);
    },

    /* A: P11 of 12 · CLASS P3 · LAP 12/25 (or LAP 12 · 9:03 · ~6 TO GO) · +2 · 1x / 17 · FUEL 22.5 L · 8.1 LAPS */
    drawA: function (r, v, now, fresh, caution, race, any, pit) {
      var me = R.meRow(r), cpos = v && v.CarIdxPosition ? v.CarIdxPosition[R.meIdx()] : 0;
      // the position never says "–" once cars move: before iRacing posts one, irdash numbers the distance order (board p)
      var pos = r && r.pos > 0 ? r.pos : me && me.p > 0 ? me.p : cpos > 0 ? cpos : 0;
      var of = r && r.of > 0 ? r.of : R.board(r).length || R.entries();
      put($('aPos'), pos ? 'P' + pos : NONE);
      put($('aOf'), pos && of ? 'of ' + of : '');
      var cp = r && r.classPos > 0 ? r.classPos : me && me.cp > 0 ? me.cp : 0;
      var clsOn = R.multi(r) && cp > 0;
      $('aCls').hidden = !clsOn; put($('aCls'), clsOn ? 'CLASS P' + cp : '');
      // the lap counter: always; a timed race says the time left and irdash's laps to go
      var h = '', ln = R.lapNo(r);
      if (any) {
        if (race) {
          var laps = r && num(r.laps) && r.laps > 0 ? r.laps : 0, tl = R.timeLeft(r, fresh);
          h = '<span class="k">LAP</span> <b>' + (num(ln) && ln > 0 ? ln : NONE) + '</b>' + (laps ? '<span class="of">/' + laps + '</span>' : '');
          if (!laps) {
            if (tl !== null) h += '<span class="sep"> · </span><span>' + F.clock(tl) + '</span>';
            if (r && num(r.toGo) && r.toGo >= 0) h += '<span class="sep"> · </span><span>~' + Math.round(r.toGo) + ' TO GO</span>';
          }
        } else {
          var t2 = R.timeLeft(r, fresh);
          h = '<span class="k">' + esc(F.sessionName(R.sessType(r)).toUpperCase()) + '</span>' + (t2 !== null ? '<span class="sep"> · </span><span>' + F.clock(t2) + '</span>' : '');
        }
      }
      // a new flag: the strip takes its colour and its name for 2 s (the light box and the edge glow carry it after that)
      var f = R.flag();
      if (!R.flagSeen) { R.flagSeen = true; R.flagWas = f; }      // a flag already out when the screen comes up is not new
      if (f && f !== R.flagWas) { R.flashName = f; R.flashUntil = now + FLASH_MS; }
      R.flagWas = f;
      var flash = now < R.flashUntil;
      put($('zA'), 'zone strip' + (flash ? ' flash f-' + R.flashName : ''), 'className');
      if (flash) h = '<span class="word">' + esc(R.flagWords(R.flashName)) + '</span>';
      else if (!any) h = '<span class="word">Waiting</span>';
      else if (caution) h = '<span class="word">Caution</span><span class="sep"> · </span>' + h;
      put($('aLap'), h, 'innerHTML');
      // places gained since the start, once the grid is known
      var g = race && r && num(r.gained) && num(r.grid) ? r.gained : null;
      $('aGain').hidden = g === null;
      put($('aGain'), g === null ? '' : F.places(g));
      put($('aGain'), 'a-gain' + (g > 0 ? ' up' : g < 0 ? ' down' : ''), 'className');
      // on pit road: the limiter
      var lim = pit && r && r.pit ? r.pit.limiter : null;
      $('aLim').hidden = !(pit && (lim === true || lim === false));
      put($('aLim'), lim === true ? 'LIMITER' : 'LIMITER OFF');
      put($('aLim'), 'a-lim' + (lim === true ? ' on' : ' off'), 'className');
      var inc = r && r.inc, n = inc && num(inc.n) ? inc.n : (fresh && num(v.PlayerCarMyIncidentCount) ? v.PlayerCarMyIncidentCount : null);
      var lm = inc && inc.limit > 0 ? inc.limit : 0;
      put($('aIncN'), n === null ? NONE : n + 'x' + (lm ? ' / ' + lm : ''));
      put($('aInc'), 'a-inc' + (n !== null && lm && lm - n <= 3 ? ' near' : ''), 'className');
      var stale = v && !fresh;
      $('aStale').hidden = !stale;
      put($('aStale'), stale ? 'No data ' + Math.round((now - R.frameAt) / 1000) + 's' : '');
      R.drawFuel(r, pit, caution, race);
    },
    flagWords: function (name) {
      return { black: 'Black flag', orange: 'Repair', warning: 'Warning', checkered: 'Finish', red: 'Red flag', yellow: 'Yellow', blue: 'Blue flag', white: 'Last lap', green: 'Green' }[name] || name;
    },
    entries: function () { var n = 0; for (var k in R.classes) n += R.classes[k].n; return n; },

    // the fuel chip, one of these shapes (tests\copy-lint-test.ps1):
    //   FUEL 22.5 L · 8.1 LAPS   laps of fuel: plain when enough, amber when it is a save, red when short
    //   FUEL 22.5 L              still measuring (3 clean laps first), or no laps figure yet
    //   PIT · 24 L               amber: stop now (the window is open and he is short, under caution, or on pit road): litres to add
    // GAL when his iRacing is set to imperial
    drawFuel: function (r, pit, caution, race) {
      var f = r && r.fuel, gal = !!(r && r.units === 'imperial'), el = $('aFuel'), cls = 'a-fuel';
      var vol = function (l, d) { return F.fixed(gal ? l / GAL : l, d) + (gal ? ' GAL' : ' L'); };
      var S = function (c, t) { return '<span' + (c ? ' class="' + c + '"' : '') + '>' + esc(t) + '</span>'; };
      var h;
      var now = race && f && num(f.toEnd) && f.toEnd > 0 && (pit || caution || (f.state === 'short' && arr(f.window)[0] === 'green'));
      if (!f) h = S('k', 'FUEL');
      else if (now) { h = S('k', 'PIT') + ' · ' + S('', vol(f.toEnd, 0)); cls += ' now'; }
      else if (!num(f.level)) h = S('k', 'FUEL');
      else if (f.state === 'measuring' || !num(f.lapsOfFuel)) h = S('k', 'FUEL') + ' ' + S('', vol(f.level));
      else h = S('k', 'FUEL') + ' ' + S('', vol(f.level)) + ' · ' + S(race ? (f.state === 'short' ? 'short' : f.state === 'save' ? 'save' : '') : '', F.fixed(f.lapsOfFuel) + ' LAPS');
      if (f && f.stale) cls += ' restale';
      put(el, h, 'innerHTML');
      put(el, cls, 'className');
    },

    /* B: the relative. Seven rows, YOU always in the middle one; F3 colours on the position, number and name */
    drawB: function (r, any) {
      var rel = arr(r && r.rel), k = -1;
      for (var i = 0; i < rel.length; i++) if (rel[i] && rel[i].me) { k = i; break; }
      var bmap = R.boardMap(r), multi = R.multi(r), meI = R.meIdx();
      if (k < 0 && any) { var m = R.meRow(r) || { idx: meI, me: true, p: r && r.pos }; rel = [m]; k = 0; }
      for (var s = 0; s < REL_ROWS; s++) {
        var slot = R.bSlots[s], row = k < 0 ? null : rel[s - 3 + k];
        if (!row) { slot.el.hidden = true; slot.car = -1; continue; }
        slot.el.hidden = false;
        var w = R.who(row), b = bmap[row.idx] || {}, chip = F.chip(row.chip), me = !!row.me;
        var tone = me ? ' me' : chip === 'PIT' ? ' inpit' : row.lap === 1 ? ' ahead' : row.lap === -1 ? ' behind' : '';
        put(slot.el, 'rr' + tone + (chip === 'DC' ? ' gone' : ''), 'className');
        put(slot.p, num(row.p) && row.p > 0 ? 'P' + row.p : NONE);
        R.plate(slot.pl, w.num, row.cls != null ? row.cls : b.cls, multi);
        put(slot.nm, w.name || NONE);
        R.chipCell(slot.ch, chip);
        var last = num(row.last) ? row.last : b.last;
        put(slot.lt, F.time(last)); put(slot.lt, 'lt' + R.lapTone(last, b.best, b.fast), 'className');
        put(slot.gp, me ? '' : F.gap(row.gap));
      }
    },
    boardMap: function (r) { var m = {}, b = R.board(r); for (var i = 0; i < b.length; i++) if (b[i]) m[b[i].idx] = b[i]; return m; },
    // the number plate: the class colour in a multiclass race (black or light digits), a plain plate in a one-class race
    plate: function (el, n, clsId, multi) {
      put(el, n ? '#' + n : NONE);
      var c = multi ? R.cls(clsId) : null, bg = c ? c.color : '';
      put(el, 'pl' + (c ? (c.dark ? ' cl light' : ' cl') : ''), 'className');
      if (el._bg !== bg) { el._bg = bg; if (bg) el.style.setProperty('--cls', bg); else el.style.removeProperty('--cls'); }
    },
    chipCell: function (el, chip) { put(el, chip); put(el, 'ch' + (chip ? ' on c-' + chip.toLowerCase() : ''), 'className'); },

    /* C: the map. lib/map.js draws it (R3); this page hands it one object per car (PLAN 3): { p, num, pos, color, me, lead, near, pit, off, lap } */
    drawMap: function (r) {
      var M = R.map, s = R.sessRef, wi = s && s.WeekendInfo;
      if (!M || !wi) return;
      var key = ('t' + (wi.TrackID || '0') + '-' + (wi.TrackName || 'track')).toLowerCase().replace(/[^a-z0-9_-]+/g, '-').slice(0, 80);
      if (key !== R.mapKey) {
        R.mapKey = key;
        var st = (s.SplitTimeInfo && s.SplitTimeInfo.Sectors) || [], starts = [];
        for (var q = 0; q < st.length; q++) { var x = parseFloat(st[q].SectorStartPct); if (isFinite(x)) starts.push(x); }
        M.mount($('cMap'), { key: key, id: String(wi.TrackID || ''), size: { w: 912, h: 336 }, pad: 24, sectors: starts });
      }
      var v = R.v, pct = (v && v.CarIdxLapDistPct) || [], lapA = (v && v.CarIdxLap) || [], onPit = (v && v.CarIdxOnPitRoad) || [], me = R.meIdx();
      var rel = arr(r && r.rel), relLap = {}, near = {}, k = -1, list = [];
      for (var i = 0; i < rel.length; i++) { if (!rel[i]) continue; relLap[rel[i].idx] = rel[i].lap; if (rel[i].me) k = i; }
      if (k > 0 && rel[k - 1]) near[rel[k - 1].idx] = 'ahead';
      if (k >= 0 && rel[k + 1]) near[rel[k + 1].idx] = 'behind';
      var mine = (R.meRow(r) || {}).cls, rows = R.board(r);
      if (!rows.length) for (var d in R.drivers) { var dv = R.drivers[d]; if (!dv.pace && !dv.spec) rows.push({ idx: dv.idx, cls: dv.cls, me: dv.idx === me }); }
      var myDist = num(lapA[me]) && num(pct[me]) ? lapA[me] + pct[me] : null;
      for (var j = 0; j < rows.length; j++) {
        var row = rows[j], p = pct[row.idx];
        if (!(num(p) && p >= 0)) continue;
        var chip = F.chip(row.chip), c = R.cls(row.cls != null ? row.cls : (R.drivers[row.idx] || {}).cls), lap = relLap[row.idx];
        if (lap == null && myDist !== null && num(lapA[row.idx])) { var dd = lapA[row.idx] + p - myDist; lap = dd > 0.5 ? 1 : dd < -0.5 ? -1 : 0; }
        list.push({ p: p, num: R.who(row).num, pos: num(row.p) ? row.p : null, color: c.color.charAt(0) === '#' ? c.color : '',
          me: row.idx === me, lead: row.cp === 1 && String(row.cls) === String(mine), near: near[row.idx] || null,
          pit: chip === 'PIT' || !!onPit[row.idx], off: chip === 'OFF', lap: row.idx === me ? 0 : lap || 0 });
      }
      R.mapCars = list;
      M.cars(list);
    },

    /* D: the delta (96 px) to the session best, or to the all-time PB when there is one; LAST and BEST; the sectors; the lap clock */
    drawD: function (r, v, fresh) {
      var lp = r && r.lap && typeof r.lap === 'object' ? r.lap : null, fst = r && r.fastest, me = R.meIdx();
      var pb = !!(lp && num(lp.pb) && num(lp.deltaPb)), d = null;
      if (pb) d = lp.deltaPb;
      else if (fresh && v && 'LapDeltaToSessionBestLap' in v) d = v.LapDeltaToSessionBestLap_OK && num(v.LapDeltaToSessionBestLap) ? v.LapDeltaToSessionBestLap : null;
      else if (lp && num(lp.delta)) d = lp.delta;
      put($('dRef'), pb ? 'PB' : 'Best');
      put($('dNum'), F.gap(d));
      put($('dDelta'), 'd-delta' + (d === null ? '' : d < 0 ? ' ahead' : d > 0 ? ' behind' : ''), 'className');
      put($('dBar'), 'd-bar' + (d === null ? ' off' : d < 0 ? ' ahead' : ''), 'className');
      var sx = 'scaleX(' + Math.min(1, Math.abs(d || 0) / 2).toFixed(3) + ')', fill = $('dFill');
      if (fill._s !== sx) { fill._s = sx; fill.style.transform = sx; }
      var mineFast = !!(fst && fst.idx === me);
      var last = lp ? lp.last : null, best = lp ? lp.best : null;
      put($('dLast'), F.time(last)); put($('dLast'), R.lapTone(last, best, mineFast && same(best, fst.t)).trim(), 'className');
      put($('dBest'), F.time(best)); put($('dBest'), mineFast && same(best, fst.t) ? 'pu' : '', 'className');
      // the sectors: this lap's as they are crossed (purple = class best, green = his best), last lap's dim underneath
      var s = r && r.sectors, n = arr(s && s.starts).length || R.sectorCount() || 3, h = '';
      for (var i = 0; i < n; i++) {
        var cur = s ? arr(s.cur)[i] : null, tone = '';
        if (num(cur)) tone = same(cur, arr(s.fast)[i]) || cur < arr(s.fast)[i] ? ' pu' : same(cur, arr(s.best)[i]) || cur < arr(s.best)[i] ? ' gr' : '';
        h += '<div class="sc"><span class="sl">S' + (i + 1) + '</span><b class="sv' + tone + '">' + F.time(cur) + '</b><span class="sp">' + F.time(s ? arr(s.last)[i] : null) + '</span></div>';
      }
      var clk = fresh && v && num(v.LapCurrentLapTime) && v.LapCurrentLapTime >= 0 ? v.LapCurrentLapTime : lp && num(lp.cur) ? lp.cur : null;
      h += '<div class="sc clk"><b class="sv">' + F.lapClock(clk) + '</b></div>';
      put($('dSec'), h, 'innerHTML');
      put($('dSec'), 'd-sec n' + n, 'className');
    },
    sectorCount: function () { var s = R.sessRef; return s && s.SplitTimeInfo ? arr(s.SplitTimeInfo.Sectors).length : 0; },

    /* E: every car, grouped by class with a header; rows 34-72 px to fit; when the field does not fit at 34 px: the class leaders,
       an 8 px gap, and a window round YOU (or round where he rejoins, on pit road) at 40 px. Columns: P, ▲/▼ (3 s after a move),
       number, name, chip, LAST, GAP to the class leader, INT to the car ahead in class. */
    drawE: function (r, now, pit, any) {
      var board = R.board(r), items = [], multi = R.multi(r);
      R.moves(board, now);
      if (!board.length) items = [{ kind: 'empty' }];
      else {
        var groups = [], by = {};
        for (var i = 0; i < board.length; i++) {
          var row = board[i]; if (!row) continue;
          var key = String(row.cls);
          if (!by[key]) { by[key] = { cls: row.cls, rows: [] }; groups.push(by[key]); }
          by[key].rows.push(row);
        }
        // on pit road: where he would come out (irdash's rejoin, once the pit loss is measured)
        var rj = r && num(r.rejoin) ? r.rejoin : r && r.pit && num(r.pit.rejoin) ? r.pit.rejoin : null, ghost = pit && rj > 0;
        var cars = board.length + (ghost ? 1 : 0), h = Math.min(ROW_MAX, Math.floor((E_ROOM - 4 - groups.length * HEAD_H) / cars));
        var full = h >= ROW_MIN;
        if (!full) h = ROW_WIN;
        var room = Math.floor((E_ROOM - 4 - groups.length * HEAD_H) / h);   // rows that fit, before gaps
        groups.forEach(function (g) {
          var mineG = g.rows.some(function (x) { return x.me; }), list = g.rows.slice(), at = -1;
          if (ghost && mineG) {
            at = list.length;
            for (var q = 0; q < list.length; q++) if (!list[q].me && (list[q].cp || list[q].p) >= rj) { at = q; break; }
            list.splice(at, 0, { ghost: true, pos: rj });
          }
          items.push({ kind: 'head', g: g });
          if (full) { list.forEach(function (x, q) { items.push(x.ghost ? { kind: 'ghost', pos: x.pos } : { kind: 'car', r: x, ahead: g.rows[g.rows.indexOf(x) - 1] }); }); return; }
          g.show = list; g.mine = mineG; g.at = at;
        });
        if (!full) items = R.windowed(groups, room, h);
        E_LAYOUT.h = h;
      }
      $('eRows').style.setProperty('--rh', (E_LAYOUT.h || ROW_WIN) + 'px');
      put($('eRows'), (E_LAYOUT.h || ROW_WIN) >= 44 ? 'big' : 'small', 'className');
      for (var s = 0; s < R.eSlots.length; s++) R.eSlot(R.eSlots[s], items[s], multi, now);
    },
    // a field too big for the zone: every class leader, then a window round the focus in his class
    windowed: function (groups, room, h) {
      var items = [], gaps = 0, others = 0, mine = null;
      groups.forEach(function (g) { if (g.mine) mine = g; else others++; });
      var left = room - others - (mine ? 1 : 0) - Math.ceil((GAP_H * (mine ? 1 : 0)) / h);
      groups.forEach(function (g) {
        items.push({ kind: 'head', g: g });
        var list = g.show, carItem = function (x) { return x.ghost ? { kind: 'ghost', pos: x.pos } : { kind: 'car', r: x, ahead: g.rows[g.rows.indexOf(x) - 1] }; };
        if (!g.mine) { items.push(carItem(list[0])); return; }
        var f = g.at >= 0 ? g.at : list.findIndex(function (x) { return x.me; }); if (f < 0) f = 0;
        if (list.length <= left + 1) { list.forEach(function (x) { items.push(carItem(x)); }); return; }
        var start = Math.max(1, Math.min(list.length - left, f - Math.floor((left - 1) / 2)));
        items.push(carItem(list[0]));
        if (start > 1) { items.push({ kind: 'gap' }); gaps++; } else start = 1;
        list.slice(start, start + left).forEach(function (x) { items.push(carItem(x)); });
      });
      return items;
    },
    // a car that moved up or down its class keeps a small ▲2 / ▼1 beside its position for 3 s (rows re-sort at once, nothing slides)
    moves: function (board, now) {
      for (var i = 0; i < board.length; i++) {
        var b = board[i]; if (!b || !num(b.cp)) continue;
        var m = R.marks[b.idx];
        if (m && m.cp !== b.cp) { m.d = m.cp - b.cp; m.until = now + MARK_MS; }
        if (!m) R.marks[b.idx] = m = { d: 0, until: 0 };
        m.cp = b.cp;
      }
    },
    eSlot: function (s, it, multi, now) {
      if (!it) { s.el.hidden = true; s.car = -1; return; }
      s.el.hidden = false;
      var o = { cls: 'row', p: '', mk: '', mkCls: 'mk', pl: '', nm: '', ch: '', lt: '', ltCls: 'lt', gp: '', iv: '', plCls: null };
      if (it.kind === 'car') {
        var x = it.r, w = R.who(x), chip = F.chip(x.chip), a = it.ahead, mark = R.marks[x.idx];
        o.cls += (x.me ? ' me' : '') + (chip === 'PIT' ? ' inpit' : '') + (chip === 'DC' ? ' gone' : '');
        o.p = num(x.cp) && x.cp > 0 ? String(x.cp) : num(x.p) && x.p > 0 ? String(x.p) : NONE;
        if (mark && mark.d && now < mark.until) { o.mk = (mark.d > 0 ? '▲' : '▼') + Math.abs(mark.d); o.mkCls = 'mk ' + (mark.d > 0 ? 'up' : 'down'); }
        o.nm = w.name || NONE; o.ch = chip;
        o.lt = F.time(x.last); o.ltCls = 'lt' + R.lapTone(x.last, x.best, x.fast);
        var lead = x.cp === 1;
        o.gp = lead ? NONE : x.down >= 1 ? F.lapsDown(x.down) : F.gap(x.gap);
        o.iv = lead ? NONE : a && num(x.down) && num(a.down) && x.down > a.down ? F.lapsDown(x.down - a.down) : F.gap(x.int);
        R.plate(s.pl, w.num, x.cls, multi); o.plCls = true;
        s.car = x.idx;
      } else if (it.kind === 'head') {
        var c = R.cls(it.g.cls);
        o.cls += ' head'; o.p = (c.name || 'Class') + ' · ' + it.g.rows.length; o.lt = 'Last'; o.gp = 'Gap'; o.iv = 'Int';
        if (s.el._band !== c.color) { s.el._band = c.color; s.el.style.setProperty('--cls', c.color); }
        s.car = -1;
      } else if (it.kind === 'ghost') { o.cls += ' ghost'; o.nm = 'Rejoin P' + it.pos; s.car = -1; }
      else if (it.kind === 'gap') { o.cls += ' gap'; s.car = -1; }
      else { o.cls += ' empty-row'; o.nm = NONE; s.car = -1; }
      put(s.el, o.cls + (multi ? ' multi' : ''), 'className');
      put(s.p, o.p); put(s.mk, o.mk); put(s.mk, o.mkCls, 'className'); put(s.nm, o.nm);
      if (!o.plCls) { put(s.pl, ''); put(s.pl, 'pl', 'className'); }
      R.chipCell(s.ch, o.ch);
      put(s.lt, o.lt); put(s.lt, o.ltCls, 'className'); put(s.gp, o.gp); put(s.iv, o.iv);
    },
  };
  var E_LAYOUT = { h: 0 };

  /* ---------------- small helpers ---------------- */
  // write to the page only when it changed (so a value is written at most once a draw, 4 times a second)
  function put(el, s, prop) { if (!el) return; prop = prop || 'textContent'; var k = '_' + prop; if (el[k] !== s) { el[k] = s; el[prop] = s; } }
  // iRacing's surname is enough at a glance ("Peter Adamis" -> Adamis); iRacing adds digits to a duplicate name ("Santos11" -> Santos),
  // the same rule as irdash's Session.ShortName
  function shortName(n) { var w = String(n || '').trim().split(/\s+/); var s = (w[w.length - 1] || '').replace(/\d+$/, '') || w[w.length - 1] || ''; return s.length > 14 ? s.slice(0, 13) + '.' : s; }
  // iRacing writes 0xffda59
  function classColor(c) {
    var h = String(c || '').replace(/^0x/i, '').replace(/^#/, '');
    if (!/^[0-9a-f]{1,6}$/i.test(h)) return 'var(--raise)';
    h = ('000000' + h).slice(-6); return '#' + h;
  }
  var darkCache = {};
  function isDark(col) {
    if (col in darkCache) return darkCache[col];
    var m = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(col), y = 0;
    if (m) y = (0.2126 * parseInt(m[1], 16) + 0.7152 * parseInt(m[2], 16) + 0.0722 * parseInt(m[3], 16)) / 255;
    return (darkCache[col] = y < 0.45);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', R.init); else R.init();
})();
