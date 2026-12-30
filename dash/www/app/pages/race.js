/* THE RACE SCREEN, version 3 (docs/rework/1000x/PLAN.md section 2; design rules docs/rework/1000x/design-system.md), with the polish
   wave's finesse (PLAN section 7, card R4: docs/rework/1000x/polish/critique-race.md items 1-23, overlays.md, broadcast.md).
   Peter, 2 Dec 2026, from the sim: split times at 1 decimal are "not at all how racing is"; no lap numbers; no position numbers on the map.
   The broadcast timing standard (PLAN 1): thousandths on every gap, interval, delta and sector; lap times m:ss.mmm; P and the lap counter
   always; purple = class fastest, green = own best, plain ink otherwise (PLAN 7 decision 3: no other timing colours); iRacing's F3 lap
   colours on the whole relative row; 3-letter status chips in one fixed slot.
   Zones: A the strip (P, places gained, the class plate and the overall place in multiclass, the lap counter or laps to go, incidents,
   one fuel line), B the relative (three ahead on track, YOU, three behind), C the map (lib/map.js draws it; this page hands it one object
   per car, labelled with the POSITION, PLAN 7 decision 1), D the delta to the session best (PB when an all-time best exists) with the
   sectors and the running lap clock, E the standings (every car, grouped by class; 44 px rows to 20 cars, then 36 px, never a scroll).
   Where the numbers come from (nothing is asked for besides the one stream and the map's one /trackmap):
     - irdash's state push, the "race" part (every 250 ms while driving; PLAN 3): board, rel, sectors, fastest, grid, gained, rejoin, lap,
       and the older keys (pos, of, classPos, classOf, lapNum, laps, toGo, inc, fuel, pit, flags). irdash is the one truth: this page never
       works out a gap, a best lap or a position itself. Every value may be null: the page shows the dash. A race part older than 2 s
       greys the gaps (broadcast.md 12: an estimate that is not fresh says so).
     - the stream's race set (15 Hz): the map positions (CarIdxLapDistPct), the leader's laps (CarIdxLapCompleted), the live delta
       (LapDeltaToSessionBestLap) and lap clock (LapCurrentLapTime), the time left.
     - the session part: class names and colours, car numbers and names when the board has none, the sector lines.
   Cadence: drawn 4 times a second; every digit may change on a draw, a value is written only when its text changed (never twice in a draw).
   Only the map dots glide between draws (lib/map.js); nothing else moves but the 3 s ▲/▼ marks.
   The flag itself is the shell's (the same table as the light box and the edge glow, 3 s minimum); here it is a chip in its own fixed slot
   in the strip, shown as long as R.flag() says it (W28-A). */
(function () {
  'use strict';
  var F = window.Fmt, NONE = F.none;
  var $ = function (id) { return document.getElementById(id); };
  var num = function (x) { return typeof x === 'number' && isFinite(x); };
  var arr = function (x) { return Array.isArray(x) ? x : []; };
  var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
  var same = function (a, b) { return num(a) && num(b) && Math.abs(a - b) < 0.0005; };
  // a gap or delta: Fmt.gap, with the sign slot kept when it is exactly level (critique-race 21: 0.000 sat one sign-width off its column)
  var G = function (s) { var t = F.gap(s); return t === '0.000' ? '±0.000' : t; };
  var TREND_MIN = 0.05;           // seconds a lap the gap must change before the relative draws a triangle
  var TICK = 260;                // a little over 250 ms: never 5 draws inside one second
  var STALE_MS = 3000, OLD_MS = 2000, MARK_MS = 3000, GAL = 3.785412;
  // E: 920 px of room; class headers 32 px (the first one 44 px when there is room, so it lines up with the relative's first row);
  // rows 44 px to 20 cars, else 36 px, else what fits down to 32 px; a bigger field: the leaders and a window round YOU at 36 px
  // card R7 (findings-live-2 item 5): a small field grows its rows (12 cars 72 px, 3 cars 72 px) in 4 px steps up to ROW_MAX, so 19 and
  // 20 cars keep 44 px; 64 px and up is the xl look (32 px names, 40 px positions, 72 x 48 plates)
  var E_ROOM = 944, HEAD_H = 32, HEAD_TALL = 44, GAP_H = 8, ROW_BIG = 44, ROW_MID = 36, ROW_MIN = 32, ROW_WIN = 36, BIG_MAX = 20, E_SLOTS = 34, REL_ROWS = 7;
  var ROW_MAX = 72, ROW_XL = 64, LONG_RACE = 20, ENG_HOLD_MS = 12000;
  var WET_NAMES = ['', 'DRY', 'M.DAMP', 'V.DAMP', 'L.WET', 'M.WET', 'V.WET', 'SOAKED'];

  var R = window.RacePage = {
    v: null, frameAt: 0, raceAt: 0, sessRef: null, drivers: {}, classes: {}, nClasses: 0, sessKey: null,
    flagWas: '', fDebris: false, fCaut: false, wasShown: false,
    flagFrom: null, shownFrom: null,     // tests: where the flag and "shown" come from when the page runs on its own
    bSlots: [], eSlots: [], drawn: 0, marks: {},
    map: null, mapKey: '', mapCars: [],
    engLastAt: 0, engShowUntil: 0, engTag: '', engTxt: '', engChair: '', keySeen: -1,

    shown: function () {
      if (R.shownFrom) return !!R.shownFrom();
      try { if (window.parent !== window && window.parent.RaceSwitch) return !!window.parent.RaceSwitch.on; } catch (e) { }
      return true;
    },

    init: function () {
      // B: seven fixed rows; E: enough rows for a 24-car, 3-class field and a window round YOU in a bigger one
      var cells = '<span class="p"></span><span class="pl"></span><span class="nm"></span><span class="cx"></span><span class="ch"></span><span class="lt"></span><span class="gp"></span>';
      for (var i = 0; i < REL_ROWS; i++) R.bSlots.push(R.makeRow($('bRows'), 'rr', cells));
      var ecells = '<span class="p"></span><span class="mk"></span><span class="pl"></span><span class="nm"></span><span class="ch"></span><span class="lt"></span><span class="gp"></span><span class="iv"></span>';
      for (var j = 0; j < E_SLOTS; j++) R.eSlots.push(R.makeRow($('eRows'), 'row', ecells));
      data.on('frame', function (v) { R.frame(v); });
      data.on('state', function (st, ch) {
        if (ch && ch.race) R.raceAt = performance.now();
        if (st && st.haptics) {
          var hc = typeof st.haptics === 'string' ? st.haptics : (st.haptics.class || st.haptics.profile || '');
          if (hc) R.engChair = String(hc);
        }
        if (st && st.engineer && st.engineer.lastAnswer && num(st.engineer.lastAtMs) && st.engineer.lastAtMs > R.engLastAt) {
          var age = Date.now() - st.engineer.lastAtMs;
          R.engLastAt = st.engineer.lastAtMs;
          if (age < ENG_HOLD_MS + 3000) R.showEngineer(st.engineer.lastTopic || 'ENGINEER', st.engineer.lastAnswer);
        }
        if (ch && ch.keymsg && st.keymsg && st.keymsg.text) {
          var s = +st.keymsg.seq || 0;
          if (s && s !== R.keySeen && /engineer|talk|voice/i.test(String(st.keymsg.key || ''))) {
            R.keySeen = s;
            R.showEngineer('VOICE', String(st.keymsg.text));
          }
        }
      });
      data.telemetry('race', 15);
      try { import('../lib/map.js').then(function (m) { R.map = m.Map || m.default || null; }, function () { R.map = null; }); } catch (e) { R.map = null; }
      document.addEventListener('visibilitychange', function () { if (!document.hidden) R.onShow(); });
      setInterval(R.tick, TICK);
      R.tick();
    },
    onShow: function () {
      if (document.hidden || !R.shown()) return;
      R.wasShown = true;
      try { R.draw(performance.now()); } catch (e) { console.error(e); }
    },
    showEngineer: function (tag, text) {
      if (!text) return;
      R.engTag = String(tag || 'ENGINEER').toUpperCase();
      R.engTxt = String(text);
      R.engShowUntil = performance.now() + ENG_HOLD_MS;
    },
    makeRow: function (box, cls, cells) {
      var el = document.createElement('div'); el.className = cls; el.hidden = true; el.innerHTML = cells; box.appendChild(el);
      var s = { el: el, car: -1 }; [].forEach.call(el.children, function (c) { s[c.className] = c; });
      return s;
    },

    tick: function () {
      if (document.hidden) return;
      var sh = R.shown();
      R.wasShown = sh;
      if (!sh) return;
      try { R.draw(performance.now()); } catch (e) { console.error(e); }
    },

    frame: function (v) {
      R.v = v; R.frameAt = performance.now();
      var s = data.state && data.state.session, key = v.SessionNum + '|' + (s ? s.ver : '');
      if (key !== R.sessKey) {
        R.sessKey = key;
        R.marks = {};
        R.frozen = null;
        R.flagWas = '';
        R.fDebris = false;
        R.fCaut = false;
        R.engTxt = '';
        R.engShowUntil = 0;
      }
      if (!R.wasShown && R.shown()) R.onShow();
    },

    /* ---------------- the session part: names, numbers, class names and colours ---------------- */
    // class names: iRacing's short name, else the first car's short name (cut to 14), else CLASS 1/2/3 by speed; class colours:
    // iRacing's, else its palette slot by speed (--cls-1..4 in design.css). Never the bare word "Class" (critique-race 15).
    // One class of one car (card R5: his GR86 practice read "CLASS · 20", the session's class name empty): the car's name ("Toyota
    // GR86"), whatever the class is called; one class of several cars (a GT3 field): the class's name.
    session: function () {
      var s = data.state && data.state.session;
      if (s === R.sessRef) return;
      R.sessRef = s; R.drivers = {}; R.classes = {};
      var list = (s && s.DriverInfo && s.DriverInfo.Drivers) || [], order = [];
      for (var i = 0; i < list.length; i++) {
        var d = list[i], idx = parseInt(d.CarIdx, 10);
        if (!(idx >= 0)) continue;
        var cls = String(d.CarClassID || ''), pace = d.CarIsPaceCar === '1', spec = d.IsSpectator === '1';
        R.drivers[idx] = { idx: idx, num: d.CarNumber || '', name: shortName(d.UserName), cls: cls, pace: pace, spec: spec };
        if (pace || spec) continue;
        var car = String(d.CarScreenNameShort || d.CarScreenName || '').trim();
        car = car.length > 14 ? car.slice(0, 14) : car;
        if (!R.classes[cls]) {
          var col = classColor(d.CarClassColor);
          var speed = parseFloat(d.CarClassRelSpeed), est = parseFloat(d.CarClassEstLapTime);
          R.classes[cls] = { id: cls, car: car, oneCar: true, name: String(d.CarClassShortName || '').trim() || car, color: col, n: 0,
            speed: isFinite(speed) && speed > 0 ? -speed : isFinite(est) && est > 0 ? est : 1e9 + order.length };
          order.push(R.classes[cls]);
        }
        if (car && car !== R.classes[cls].car) R.classes[cls].oneCar = false;
        R.classes[cls].n++;
      }
      order.sort(function (a, b) { return a.speed - b.speed; });
      if (order.length === 1 && order[0].car && order[0].oneCar) order[0].name = order[0].car;
      order.forEach(function (c, k) { R.fillClass(c, k); });
      R.nClasses = order.length;
    },
    // a class with no name or colour gets the slot of its speed order
    fillClass: function (c, k) {
      if (!c.name) c.name = 'CLASS ' + (k + 1);
      if (!c.color) c.color = tokHex('--cls-' + (k % 4 + 1)) || 'var(--raise)';
      c.dark = isDark(c.color); c.white = isWhite(c.color);
    },
    multi: function (r) { return R.nClasses > 1 || !!(r && r.multiclass); },
    // a class the session does not name (a board row from a class the session part has not got yet): the next slot
    cls: function (id) {
      var k = String(id);
      if (!R.classes[k]) { R.classes[k] = { id: k, name: '', color: '', n: 0 }; R.fillClass(R.classes[k], Object.keys(R.classes).length - 1); }
      return R.classes[k];
    },

    meIdx: function () {
      var r = R.race(), v = R.v;
      if (r && r.me && num(r.me.idx)) return r.me.idx;
      if (v && num(v.PlayerCarIdx)) return v.PlayerCarIdx;
      var s = R.sessRef; return s && s.DriverInfo ? parseInt(s.DriverInfo.DriverCarIdx, 10) : -1;
    },
    race: function () { return data.state ? data.state.race || null : null; },
    board: function (r) { return arr(r && r.board); },
    // P5 (findings-pass-5 item 9): his race is over (irdash's "out", racelive.cs OutLap: his car left the world after being in it)
    retired: function (r) { return !!r && num(r.out) && r.out > 0 && R.phase(r) !== 'finished'; },
    // a row's status chip; DC is a disconnect, so his own row says nothing once he has retired (RETIRED · LAP 23 is in zone D)
    chipOf: function (row, r) { var c = F.chip(row && row.chip); return c === 'DC' && row.me && R.retired(r) ? '' : c; },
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
      // iRacing says 604800 (a week) for "unlimited" and a day or more (1438 MIN in an AI race's qualifying) for a no-limit session:
      // over 12 hours is no time at all
      var ok = function (t) { return num(t) && t >= 0 && t < 12 * 3600; }, v = R.v;
      if (fresh && v && ok(v.SessionTimeRemain)) return v.SessionTimeRemain;
      return r && ok(r.timeLeft) ? r.timeLeft : null;
    },
    flag: function () {
      if (R.flagFrom) return R.flagFrom() || '';
      try { if (window.parent !== window && window.parent.UI) return window.parent.UI.flagName || ''; } catch (e) { }
      return '';
    },
    // W11-D (findings-pass-9 item 9): WAITING names the drive he is about to start, short forms in caps: the session's car and track when
    // iRacing already knows them, else MY DRIVE's pick (the state push's mydrive part, what HOME's DRIVE starts). Neither: nothing.
    drive: function () {
      var s = R.sessRef, car = '', trk = '';
      if (s) {
        var wi = s.WeekendInfo || {}, di = s.DriverInfo || {}, me = parseInt(di.DriverCarIdx, 10), list = di.Drivers || [];
        trk = wi.TrackDisplayName || wi.TrackName || '';
        for (var i = 0; i < list.length; i++) if (parseInt(list[i].CarIdx, 10) === me) car = list[i].CarScreenName || list[i].CarScreenNameShort || '';
      }
      if (!car && !trk) { var p = data.state && data.state.mydrive && data.state.mydrive.pick; if (p) { car = p.car || ''; trk = p.track || ''; } }
      car = String(F.carShort ? F.carShort(car) : car).toUpperCase(); trk = String(F.trackShort ? F.trackShort(trk) : trk).toUpperCase();
      if (!car && !trk) return '';
      return '<span class="dv">' + (car ? '<span class="dc">' + esc(car) + '</span>' : '') + (car && trk ? '<span class="sep"> · </span>' : '') +
        (trk ? '<span class="dt">' + esc(trk) + '</span>' : '') + '</span>';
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
      var race = R.isRace(r), old = !!r && R.raceAt > 0 && now - R.raceAt > OLD_MS;
      var ph = race ? R.phase(r) : '';
      // card R6: keep .caution frame on pit road too so caution awareness never vanishes when entering the pits
      put(root, 'race' + (any ? '' : ' nodata') + (v && !fresh ? ' stale' : '') + (old ? ' old' : '') + (pit ? ' pit' : '') + (caution ? ' caution' : '') +
        (race ? '' : ' practice') + (R.multi(r) ? ' multi' : '') + (ph ? ' ph-' + ph : ''), 'className');
      if (ph !== 'finished') R.frozen = null;
      var start = ph === 'grid' || ph === 'formation';
      R.laps = R.lapRel(r, race && !start && ph !== 'finished');
      R.live = race && !start && ph !== 'finished' ? R.liveInts(r) : {};
      R.drawA(r, v, now, fresh, caution, race, any, pit, ph);
      R.drawB(r, any, race, start);
      R.drawMap(r, race, start);
      R.drawRejoin(r);
      R.drawEngineer(now);
      var gone = ph !== 'finished' ? R.gone(r, v, fresh) : null;
      if (ph === 'finished') R.drawFinish(r); else if (gone) R.drawGone(r, gone); else R.drawD(r, v, fresh, start, race);
      R.drawE(r, now, pit, any, race, fresh, ph);
    },
    /* card R6 (findings-next I3): where the race is. irdash's "phase" (racelive.cs, from SessionState, his flags and the lap counts):
       grid, formation, green, final (the whole last lap), finished (he has taken the flag). An irdash from before R6 sends none: the lap
       counts of a lap race say final and finished on their own; anything else is the old look (''). */
    phase: function (r) {
      if (!r) return '';
      if (typeof r.phase === 'string') return r.phase;
      var laps = num(r.laps) && r.laps > 0 ? r.laps : 0, ln = num(r.lapNum) ? r.lapNum : 0;
      return laps && ln > laps ? 'finished' : laps && ln === laps ? 'final' : '';
    },
    /* card R6 (I2): his black flag, meatball or disqualification, for as long as iRacing shows it: irdash's "pen" (CarIdxSessionFlags for
       his car with his SessionFlags, racelive.cs); an older irdash: the race part's flags.raw (his SessionFlags); no race part: the stream's. */
    pen: function (r, v, fresh) {
      if (r && 'pen' in r) return r.pen === 'black' || r.pen === 'repair' || r.pen === 'dq' || r.pen === 'slowdown' ? r.pen : '';
      var raw = r && r.flags && num(r.flags.raw) ? r.flags.raw : fresh && v && num(v.SessionFlags) ? v.SessionFlags : 0;
      return raw & 0x220000 ? 'dq' : raw & 0x10000 ? 'black' : raw & 0x100000 ? 'repair' : raw & 0x80000 ? 'slowdown' : '';
    },

    /* A: P4 /19 ▲3 · LAP 31/52 (or LAP 12 · 22:10 · ~14 TO GO) · INC 4x / 17 · FUEL 55.0 L · 23.8 / 22 LAPS
       multiclass (critique-race 6): P5 of 12 ▲2 [GT3] OVERALL P17 · LAP ... (he races his class; the overall place is the small pair) */
    drawA: function (r, v, now, fresh, caution, race, any, pit, ph) {
      var me = R.meRow(r), cpos = v && v.CarIdxPosition ? v.CarIdxPosition[R.meIdx()] : 0, multi = R.multi(r);
      // the position never says "–" once cars move: before iRacing posts one, irdash numbers the distance order (board p)
      var pos = r && r.pos > 0 ? r.pos : me && me.p > 0 ? me.p : cpos > 0 ? cpos : 0;
      var of = r && r.of > 0 ? r.of : R.board(r).length || R.entries();
      var cp = r && r.classPos > 0 ? r.classPos : me && me.cp > 0 ? me.cp : 0;
      var cof = r && r.classOf > 0 ? r.classOf : 0;
      if (!cof && me) { var c0 = R.cls(me.cls); cof = R.board(r).filter(function (x) { return x && String(x.cls) === String(me.cls); }).length || c0.n; }
      var clsOn = multi && cp > 0;
      var head = clsOn ? cp : pos, headOf = clsOn ? cof : of;
      put($('aPos'), head ? 'P' + head : NONE); put($('aPos'), head ? '' : 'none', 'className');
      // card R7 (findings-live-2 item 15): P4 /19, the form of Fmt.result on HOME, RACES and REVIEW (the /19 36 px --ink-2)
      put($('aOf'), head && headOf ? '/' + headOf : '');
      // W28-C (findings-pass-24 item 7): outside races the best-lap rank matters little; the 56 px slot is his best lap (purple when it is
      // the class's fastest) and the rank shrinks to --t-read (race.css). The lap to beat stays on zone D's right, where BEST would be: the
      // pair reads BEST here, TO BEAT there, and the strip keeps room for the qualifying clock and the fuel
      var prac = any && !race;
      $('aBest').hidden = !prac;
      if (prac) {
        var lpA = r && r.lap && typeof r.lap === 'object' ? r.lap : null, myBest = lpA && num(lpA.best) && lpA.best > 0 ? lpA.best : null;
        var fA = r && r.fastest, bt = F.time(myBest);
        put($('aBestT'), bt);
        put($('aBestT'), bt === NONE ? 'none' : fA && fA.idx === R.meIdx() && same(myBest, fA.t) ? 'pu' : '', 'className');
      }
      $('aCls').hidden = !clsOn;
      if (clsOn) {
        var c = R.cls(me ? me.cls : ''), pl = $('aClsPl');
        // card R8 (findings-pass-3 item 15): the class name in capitals like every label; a white class is the plain plate (--raise, ink)
        put(pl, c.name ? String(c.name).toUpperCase() : NONE);
        put(pl, 'pl' + (c.white ? '' : ' cl' + (c.dark ? ' light' : '')), 'className');
        if (pl._bg !== c.color) { pl._bg = c.color; pl.style.setProperty('--cls', c.color); }
        put($('aOvr'), pos ? 'P' + pos : NONE);
      }
      // the lap counter: always; a timed race says the time left and irdash's laps to go. Card R6: one word per phase instead (GRID,
      // FORMATION, FINAL LAP, FINISHED); on the grid and in the parade the time to the green from the session clock (N3: GREEN 0:42);
      // the lap never past the race's laps (the cool-down lap read LAP 11/10)
      var h = '', ln = R.lapNo(r);
      if (any) {
        if (race) {
          var laps = r && num(r.laps) && r.laps > 0 ? r.laps : 0, tl = R.timeLeft(r, fresh);
          if (laps && num(ln) && ln > laps) ln = laps;
          h = '<span class="k">LAP</span> <b>' + (num(ln) && ln > 0 ? ln : NONE) + '</b>' + (laps ? '<span class="of">/' + laps + '</span>' : '');
          if (ph === 'grid' || ph === 'formation') {
            h = '<span class="word">' + (ph === 'grid' ? 'GRID' : 'FORMATION') + '</span> ';
            if (ph === 'grid' && tl !== null && tl > 0 && tl < 600) h += '<span class="k go">GREEN</span> <span class="gt">' + F.clock(tl) + '</span>';
          } else if (ph === 'final') h = '<span class="word">FINAL LAP</span>';
          else if (ph === 'finished') h = '<span class="word">FINISHED</span>';
          else if (!laps) {
            // P5 (findings-pass-5 item 11, PLAN 1.5): LAP 12 · 22:10 · ~14 TO GO. The race clock m:ss beside the lap, then irdash's laps
            // to go with the tilde (an estimate) and TO GO, so 14 is not said twice as LAPS (the fuel pair keeps its plain / 14)
            if (tl !== null) h += '<span class="sep"> · </span><span class="tc">' + F.clock(tl) + '</span>';
            if (r && num(r.toGo) && r.toGo >= 0) h += '<span class="sep"> · </span><span class="tg">~' + Math.round(r.toGo) + '</span> <span class="k">TO GO</span>';
          }
        } else {
          // Show Lone Quali lap cap (LAP 1/2) alongside the session clock when both exist
          var t2 = R.timeLeft(r, fresh), lps = r && num(r.laps) && r.laps > 0 ? r.laps : 0;
          h = '<span class="k">' + esc(F.sessionName(R.sessType(r)).toUpperCase()) + '</span>' + (t2 !== null ? '<span class="sep"> · </span>' + leftHtml(t2) : '');
          if (lps && num(ln) && ln > 0) h += '<span class="sep"> · </span><span class="k">LAP</span> <b>' + Math.min(ln, lps) + '</b><span class="of">/' + lps + '</span>';
        }
      }
      // the strip keeps its look under every flag: the flag is the chip in its own slot (R.drawFlag), the lap counter never moves for it
      if (!any) h = '<span class="word">Waiting</span>' + R.drive();
      else if (caution) h = '<span class="word">Caution</span><span class="sep"> · </span>' + h;
      put($('aLap'), h, 'innerHTML');
      // Penalties (Slowdown, Black, Repair, DQ) show in every session type (Race, Quali, Practice)
      var pn = R.pen(r, v, fresh);
      $('aLap').hidden = !!pn;
      $('aPen').hidden = !pn;
      put($('aPen'), pn === 'black' ? 'BLACK · PIT' : pn === 'repair' ? 'REPAIR · PIT' : pn === 'slowdown' ? 'SLOW DOWN' : pn === 'dq' ? 'DQ' : '');
      put($('aPen'), 'a-pen' + (pn ? ' p-' + pn : ''), 'className');
      R.drawFlag(r, v, fresh, ph, pn, race);
      // places gained since the start, once the grid is known: ▲3 / ▼1 / = right after the position (the standings' marks: one sign, one meaning)
      var g = race && r && num(r.gained) && num(r.grid) ? r.gained : null;
      $('aGain').hidden = g === null;
      put($('aGain'), g === null ? '' : g > 0 ? '▲' + g : g < 0 ? '▼' + (-g) : '=');
      put($('aGain'), 'a-gain' + (g > 0 ? ' up' : g < 0 ? ' down' : ''), 'className');
      // on pit road: the limiter
      var lim = pit && r && r.pit ? r.pit.limiter : null;
      $('aLim').hidden = !(pit && (lim === true || lim === false));
      put($('aLim'), lim === true ? 'LIMITER' : 'LIMITER OFF');
      put($('aLim'), 'a-lim' + (lim === true ? ' on' : ' off'), 'className');
      // incidents: INC 4x / 17, no box; the digits amber within 3 of the limit (critique-race 9)
      var inc = r && r.inc, n = inc && num(inc.n) ? inc.n : (fresh && num(v.PlayerCarMyIncidentCount) ? v.PlayerCarMyIncidentCount : null);
      var lm = inc && inc.limit > 0 ? inc.limit : 0;
      put($('aIncN'), n === null ? NONE : n + 'x' + (lm ? ' / ' + lm : '')); put($('aIncN'), n === null ? 'none' : '', 'className');
      put($('aInc'), 'a-inc' + (n !== null && lm && lm - n <= 3 ? ' near' : ''), 'className');
      var stale = v && !fresh;
      $('aStale').hidden = !stale;
      // caps like every label (I16): the label and the seconds, two texts (a 4-word text reads as a sentence)
      put($('aStale'), stale ? '<span>NO DATA</span> <span>' + Math.round((now - R.frameAt) / 1000) + ' S</span>' : '', 'innerHTML');
      R.drawWeather(r, v, fresh);
      R.drawHaptics();
      R.drawFuel(r, pit, caution, race, ph);
    },
    drawWeather: function (r, v, fresh) {
      var el = $('aWx'); if (!el) return;
      var imp = !(r && r.units === 'metric');
      var trkC = (fresh && v && num(v.TrackTempCrew) && v.TrackTempCrew > 0) ? v.TrackTempCrew
        : (fresh && v && num(v.TrackTemp) && v.TrackTemp > 0) ? v.TrackTemp
        : (r && r.weather && num(r.weather.trackC)) ? r.weather.trackC : null;
      var airC = (fresh && v && num(v.AirTemp) && v.AirTemp > -50) ? v.AirTemp
        : (r && r.weather && num(r.weather.airC)) ? r.weather.airC : null;
      var wet = (fresh && v && num(v.TrackWetness)) ? Math.round(v.TrackWetness)
        : (r && r.weather && num(r.weather.wetness)) ? Math.round(r.weather.wetness) : 0;
      var trk = trkC !== null ? Math.round(imp ? trkC * 9 / 5 + 32 : trkC) : null;
      var air = airC !== null ? Math.round(imp ? airC * 9 / 5 + 32 : airC) : null;
      var unit = imp ? '°F' : '°C';
      if (trk === null && air === null && wet <= 1) { el.hidden = true; return; }
      el.hidden = false;
      var h = '';
      if (trk !== null) h += '<span class="wx-k">TRK</span><span class="wx-v">' + trk + unit + '</span>';
      if (air !== null) h += '<span class="wx-k">AIR</span><span class="wx-v">' + air + unit + '</span>';
      if (wet >= 2 && WET_NAMES[wet]) h += '<span class="wx-wet">' + WET_NAMES[wet] + '</span>';
      else if (trk !== null) h += '<span class="wx-wet dry">DRY</span>';
      put(el, h, 'innerHTML');
    },
    drawHaptics: function () {
      var el = $('aHapt'); if (!el) return;
      var cls = R.engChair || '';
      if (!cls) { el.hidden = true; return; }
      el.hidden = false;
      put(el, '<span class="hk">SEAT</span> ' + esc(cls.toUpperCase()), 'innerHTML');
    },
    drawEngineer: function (now) {
      var el = $('cEng'); if (!el) return;
      var on = !!R.engTxt && now < R.engShowUntil;
      el.hidden = !on;
      if (on) { put($('cEngTag'), R.engTag); put($('cEngTxt'), R.engTxt); }
    },
    drawRejoin: function (r) {
      var el = $('cRejoin');
      if (!el) {
        var zc = $('zC');
        if (!zc) return;
        el = document.createElement('div');
        el.id = 'cRejoin';
        el.className = 'c-rejoin';
        el.hidden = true;
        zc.appendChild(el);
      }
      var rj = r && r.rejoinInfo && num(r.rejoinInfo.pct) ? r.rejoinInfo : null;
      if (!rj) { el.hidden = true; return; }
      var stRaw = String(rj.status || '').toLowerCase();
      var gap = num(rj.gap) ? rj.gap : num(rj.clearGap) ? rj.clearGap : num(rj.minGap) ? rj.minGap : num(rj.gapAhead) ? rj.gapAhead : null;
      var status = stRaw === 'traffic' || stRaw === 'blocked' ? 'traffic'
        : stRaw === 'tight' || stRaw === 'close' ? 'tight'
        : stRaw === 'clear' ? 'clear'
        : (gap !== null && gap < 0.8 ? 'traffic' : gap !== null && gap < 2.0 ? 'tight' : 'clear');
      var stWord = status === 'traffic' ? 'TRAFFIC' : status === 'tight' ? 'TIGHT' : 'CLEAR AIR';
      var pos = num(rj.pos) && rj.pos > 0 ? rj.pos : num(rj.rejoinPos) && rj.rejoinPos > 0 ? rj.rejoinPos : (num(r.rejoin) && r.rejoin > 0 ? r.rejoin : null);
      var gapTxt = gap !== null ? (' (+' + Math.abs(gap).toFixed(1) + 's)') : '';
      var mainTxt = (pos ? 'REJOIN P' + pos : 'PIT REJOIN') + ' · ' + stWord + gapTxt;
      var uc = num(rj.undercut) ? rj.undercut : num(rj.undercutSec) ? rj.undercutSec : num(rj.undercutDelta) ? rj.undercutDelta : null;
      var h = '<span class="rj-pill ' + status + '"><i class="rj-dot"></i>' + esc(mainTxt) + '</span>';
      if (uc !== null) {
        var ucCls = uc < -0.05 ? ' gain' : uc > 0.05 ? ' loss' : '';
        var ucSign = uc < 0 ? '−' : '+';
        h += '<span class="rj-uc' + ucCls + '">UNDERCUT ' + ucSign + Math.abs(uc).toFixed(2) + 's</span>';
      }
      el.hidden = false;
      put(el, h, 'innerHTML');
    },
    /* W28-A (findings-pass-24 item 1): the flag as a chip in its own fixed slot (200 x 64 px, right after the lap counter, so nothing moves
       for it), in the flag's colour, for as long as R.flag() names it (the shell's flag with the light box's 3 s minimum, flags.js: one
       table). Words: YELLOW (a local yellow), DEBRIS, BLUE, RED, BLACK (unless his penalty chip already says it), WHITE (last lap), GRID
       (before the green). A full-course caution has no chip: the strip's CAUTION prefix and the amber frame say it. Repair, warning,
       the chequered flag and green have their own words elsewhere (the penalty chip, FINISHED, the phase words).
       W28-C (findings-pass-24 item 7): in practice and qualifying, on a flying lap, the slot says whether iRacing will count the lap:
       LAP VALID (green) or LAP CUT (red, he has been off track since the line), irdash's lapOk (racelive.cs; iRacing sends no such
       channel). It wins over a flag there: the light box and the edge glow still show the flag, nothing else says the lap is gone. */
    drawFlag: function (r, v, fresh, ph, pn, race) {
      var el = $('aFlag');
      if (!race && r && typeof r.lapOk === 'boolean') {
        put(el, r.lapOk ? 'LAP VALID' : 'LAP CUT');
        put(el, 'a-flag on lapv f-' + (r.lapOk ? 'valid' : 'cut'), 'className');
        return;
      }
      var f = R.flag();
      var raw = r && r.flags && num(r.flags.raw) ? r.flags.raw : fresh && v && num(v.SessionFlags) ? v.SessionFlags : 0;
      var caut = !!(r && r.flags && r.flags.caution) || (raw & 0xC000) !== 0;
      if (f !== R.flagWas) { R.flagWas = f; R.fDebris = false; R.fCaut = false; }       // the yellow's kind is read while it is up, kept for the minimum
      if (f === 'yellow') { if (caut) R.fCaut = true; else if (raw & 0x40) R.fDebris = true; }
      var w = '', name = f;
      if (caut && r && r.pitsOpen === false) { w = 'PITS CLOSED'; name = 'red'; }
      else if (caut && r && r.paceFlag === 'free') { w = 'FREE PASS'; name = 'green'; }
      else if (caut && r && r.paceFlag === 'wave') { w = 'WAVE AROUND'; name = 'blue'; }
      else if (f === 'yellow') w = R.fCaut ? '' : R.fDebris ? 'DEBRIS' : 'YELLOW';
      else if (f === 'blue') w = 'BLUE';
      else if (f === 'red') w = 'RED';
      else if (f === 'set') w = 'SET';
      else if (f === 'green') w = (raw & 0x80000000) ? 'GREEN' : '';      // the chip only while iRacing's start-go bit is up
      else if (f === 'black') w = pn ? '' : 'BLACK';
      else if (f === 'white') w = 'WHITE';
      else if (!f && (ph === 'grid' || ph === 'formation')) { w = 'GRID'; name = 'grid'; }
      put(el, w);
      put(el, 'a-flag' + (w ? ' on' + (w.length > 6 ? ' lapv' : '') + ' f-' + name : ''), 'className');
    },
    entries: function () { var n = 0; for (var k in R.classes) n += R.classes[k].n; return n; },

    // the fuel, two label/value pairs (card R6, findings-next I16: overlays.md 10, a broadcast form, not a mini sentence), one of these
    // shapes (tests\copy-lint-test.ps1); labels 24 px grey, numbers 36 px:
    //   FUEL 22.5  LAPS 8.1 / 21   litres, then laps of fuel against laps to go: plain when enough, amber when it is a save, red when short
    //   FUEL 22.5  LAPS 8.1        the same outside a race (no laps to go)
    //   FUEL 22.5                  still measuring (3 clean laps first), or no laps figure yet
    //   PIT · 24 L                 amber: stop now (the window is open and he is short, under caution, or on pit road): litres to add
    // litres need no unit; GAL after the number when his iRacing is set to imperial. After his flag (card R6) the fuel goes: it is over.
    drawFuel: function (r, pit, caution, race, ph) {
      var f = r && r.fuel, gal = !!(r && r.units === 'imperial'), el = $('aFuel'), cls = 'a-fuel';
      var S = function (c, t) { return '<span' + (c ? ' class="' + c + '"' : '') + '>' + esc(t) + '</span>'; };
      var vol = function (l, d, c, unit) { return S('v' + (c ? ' ' + c : ''), F.fixed(gal ? l / GAL : l, d)) + (gal ? S('u', ' GAL') : unit ? S('u', ' L') : ''); };
      var h;
      var pitsClosed = !!(caution && r && r.pitsOpen === false);
      var now = race && f && num(f.toEnd) && f.toEnd > 0 && !pitsClosed && (pit || caution || (f.state === 'short' && arr(f.window)[0] === 'green'));
      var toGo = race && r && num(r.toGo) && r.toGo >= 0 ? Math.round(r.toGo) : null;
      el.hidden = ph === 'finished';
      if (!f) h = S('k', 'FUEL');
      else if (now) { h = S('k', 'PIT') + S('sep', ' · ') + vol(f.toEnd, 0, 'lv', true); cls += ' now'; }
      else if (!num(f.level)) h = S('k', 'FUEL');
      else if (f.state === 'measuring' || !num(f.lapsOfFuel)) h = S('k', 'FUEL') + ' ' + vol(f.level, 1, 'lv');
      else {
        var call = race && toGo !== null ? R.pitCall(r, f, gal, S) : '';
        if (call) h = S('k', 'FUEL') + ' ' + vol(f.level, 1) + call;
        else h = S('k', 'FUEL') + ' ' + vol(f.level, 1) + ' ' + S('k pair', 'LAPS') + ' ' +
          S('v lv' + (race ? (f.state === 'short' ? ' short' : f.state === 'save' ? ' save' : '') : ''), F.fixed(f.lapsOfFuel)) +
          (toGo !== null ? S('of', ' / ' + toGo) : '') +
          (race && toGo !== null && f.stops === 0 && f.state === 'ok' ? ' ' + S('k pair vd', 'NO STOP') : '');
      }
      if (f && f.stale) cls += ' restale';
      put(el, h, 'innerHTML');
      put(el, cls, 'className');
      R.drawFuelBar(f, toGo, race, ph);
    },
    drawFuelBar: function (f, toGo, race, ph) {
      var bar = $('aFuelBar'); if (!bar) return;
      if (ph === 'finished' || !f || !num(f.lapsOfFuel)) { bar.hidden = true; return; }
      var win = arr(f.window);
      if (race && win.length > 0) {
        bar.hidden = false;
        var cells = win.slice(0, 16).map(function (c) { return '<i class="' + esc(c || '') + '"></i>'; }).join('');
        put(bar, cells, 'innerHTML');
        return;
      }
      if (toGo !== null && toGo > 0) {
        bar.hidden = false;
        var pct = Math.max(4, Math.min(100, Math.round((f.lapsOfFuel / toGo) * 100)));
        var tone = f.state === 'short' ? ' short' : f.state === 'save' ? ' save' : '';
        put(bar, '<div class="f-fill' + tone + '" style="width:' + pct + '%"></div>', 'innerHTML');
        return;
      }
      bar.hidden = true;
    },
    /* card R7 (findings-next N2): the pit call in one number, from irdash's fuel window (fuel.cs Window / WindowStops: "window" one colour
       per line still to cross, "stops" the stops still needed). When a stop is needed it takes the laps figure's place:
         SAVE 0.12            a save of that many litres a lap gets him home (fuel.save; GAL in imperial)
         PIT LAP 37 [+1 STOP] the lap to come in on (the first green cell: the stop at the k-th line from here is on lap now + k - 1), and the
                              stops after that one
       No stop needed: NO STOP after the laps pair. An irdash without "stops" (before R7's fixtures): the old look, nothing guessed. */
    pitCall: function (r, f, gal, S) {
      if (!num(f.stops) || f.stops < 1) return '';
      if (num(f.save) && f.save > 0) return ' ' + S('k pair', 'SAVE') + ' ' + S('v sav', F.fixed(gal ? f.save / GAL : f.save, 2));
      var k = arr(f.window).indexOf('green'), ln = R.lapNo(r);
      if (k < 0 || !num(ln) || ln < 1) return '';
      return ' ' + S('k pair', 'PIT LAP') + ' ' + S('v pc', String(ln + k)) + (f.stops > 1 ? ' ' + S('k more', '+' + (f.stops - 1) + ' STOP') : '');
    },

    /* B: the relative. Seven rows, YOU always in the middle one. F3 colour on the position, the plate and the name (card R7,
       findings-live-2 item 12: never the times, and the same three cells in the standings, so one car has one look; red a lap ahead of
       him, blue a lap behind); a car in the pit lane at half strength (overlays.md 3, its F3 colour kept); in multiclass the class position
       (critique-race 7); an out-lap's LAST is the dash, not the stale in-lap (broadcast.md 16); YOU's gap cell holds the grey dash.
       Outside a race no lap colour at all (card R5: a lap up or down means nothing in practice or qualifying).
       Card R7 (findings-next N1) with card R8 (findings-pass-3 item 5): on the rows right ahead and right behind, irdash's gap trend
       (racelive.cs, the gap at each of his line crossings) becomes one mark beside the name while the gap closes within the race: CATCH 4 L
       on the car ahead, CAUGHT 6 L on the car behind; LAST stays a lap time on every row. An irdash without "trend": no mark. */
    drawB: function (r, any, race, start) {
      var rel = arr(r && r.rel), k = -1;
      for (var i = 0; i < rel.length; i++) if (rel[i] && rel[i].me) { k = i; break; }
      var bmap = R.boardMap(r), multi = R.multi(r), meI = R.meIdx();
      // P5 (findings-pass-5 item 9): his car has left the world (a retirement: irdash sends no relative without him in it). The rows stay:
      // the board's order round his place, the cars' names and places; no gaps (on-track gaps to a car that is not there mean nothing)
      var still = false;
      if (k < 0 && any) {
        var bo = R.board(r), at = -1;
        for (var q = 0; q < bo.length; q++) if (bo[q] && bo[q].me) { at = q; break; }
        if (at >= 0 && R.retired(r)) { var mc = bo[at].cls; rel = bo.filter(function (x) { return x && (!multi || String(x.cls) === String(mc)); }); for (q = 0; q < rel.length; q++) if (rel[q].me) k = q; still = true; }
        else { var m = R.meRow(r) || { idx: meI, me: true, p: r && r.pos }; rel = [m]; k = 0; }
      }
      for (var s = 0; s < REL_ROWS; s++) {
        var slot = R.bSlots[s], row = k < 0 ? null : rel[s - 3 + k];
        if (!row) { slot.el.hidden = true; slot.car = -1; continue; }
        slot.el.hidden = false;
        var w = R.who(row), b = bmap[row.idx] || {}, chip = R.chipOf(row, r), me = !!row.me;
        var tone = me ? ' me' : !race ? '' : row.lap === 1 ? ' ahead' : row.lap === -1 ? ' behind' : '';
        put(slot.el, 'rr' + tone + (!me && chip === 'PIT' ? ' inpit' : '') + (chip === 'DC' ? ' gone' : ''), 'className');
        var pp = multi && num(b.cp) && b.cp > 0 ? b.cp : num(row.p) && row.p > 0 ? row.p : 0;
        put(slot.p, pp ? 'P' + pp : NONE);
        R.plate(slot.pl, w.num, row.cls != null ? row.cls : b.cls, multi);
        put(slot.nm, w.name || NONE); fitName(slot.nm, 'b');
        R.chipCell(slot.ch, chip);
        var last = chip === 'OUT' ? null : num(row.last) ? row.last : b.last;
        var lt = F.time(last), tr = race && !start && !me && (s === 2 || s === 4) && num(row.trend) ? row.trend : null;
        put(slot.lt, lt); put(slot.lt, 'lt' + (lt === NONE ? ' none' : R.lapTone(last, b.best, b.fast)), 'className');
        // card R8 (findings-pass-3 item 5): LAST keeps lap times on every row; the closing is one word beside the name, no /L rates:
        // the car right ahead CATCH 9 L (--gain, he reaches it), the car right behind CAUGHT 6 L (--loss) only while it closes; within the race
        var toGo = r && num(r.toGo) && r.toGo >= 0 ? r.toGo : null;
        var cx = tr !== null && tr < 0 && num(row.catch) && row.catch >= 1 && (toGo === null || row.catch <= toGo) ? Math.round(row.catch) : 0;
        // W28-A (items 3 and 4): the two rows next to him have the big gap (class nb, 44 px); with no CATCH mark the cx slot says which side
        // the sign means: AHEAD (minus) / BEHIND (plus), 20 px grey
        var near = !me && (s === 2 || s === 4), lbl = !cx && near && race && !start && !still && num(row.gap) ? (s === 2 ? 'AHEAD' : 'BEHIND') : '';
        put(slot.cx, cx ? '<span class="k">' + (s === 2 ? 'CATCH' : 'CAUGHT') + '</span> ' + cx + ' L' : lbl, 'innerHTML');
        put(slot.cx, 'cx' + (cx ? (s === 2 ? ' gain' : ' loss') : lbl ? ' lbl' : ''), 'className');
        // card R8 (item 11): on the grid and in the parade the distances mean nothing. Card R9 (findings-pass-4 item 14): each car's
        // QUAL time takes the gap's place there (irdash's board "q", as in the standings), the dash only without one
        // P5 (findings-pass-5 item 12): his own row too (the board's "q" for his car), the dash only without one
        var qt = start ? (num(row.q) && row.q > 0 ? row.q : num(b.q) && b.q > 0 ? b.q : null) : null;
        var gp = qt !== null ? F.time(qt) : me || start || still ? NONE : G(row.gap);
        // W8-P (findings-pass-6 idea 1): a small triangle after the gap to the car right ahead / behind, up while the gap closes, down while
        // it opens. irdash's trend is the gap's change a lap in seconds, read over up to his last 4 line crossings (racelive.cs), so one
        // odd lap cannot flip it. Under TREND_MIN s a lap nothing is drawn: gaps jitter by a few hundredths from lap to lap and a mark
        // that flickers is worse than none. 0.05 s a lap is above that jitter and still small enough to show a real fight (the CATCH mark needs 0.005).
        var tcls = '';
        if (tr !== null && gp !== NONE && qt === null && Math.abs(tr) >= TREND_MIN) tcls = (tr < 0 ? ' tup' : ' tdn') + ((tr < 0) === (s === 2) ? ' good' : ' bad');
        put(slot.gp, gp); put(slot.gp, 'gp' + (near ? ' nb' : '') + (gp === NONE ? ' none' : qt !== null ? ' q' : '') + tcls, 'className');
      }
    },
    /* W28-C (findings-pass-24 item 4): one interval, two sources. The board's GAP and INT are iRacing's timing-point figures (CarIdxF2Time,
       renewed only when a car crosses a timing line, racelive.cs RaceGap); the relative's gap is irdash's live estimate between the two
       cars' lap profiles (racelive.cs Gap()), so between timing points they part by tenths. For his row and the rows right ahead of and
       right behind him in his class the INT is the relative's figure (B, the standings and D's hero say the same number): the gap of
       that car minus the gap of the car ahead of it, both on the relative on his lap. { idx: interval }; a row not covered keeps the board's. */
    liveInts: function (r) {
      var m = {}, me = R.meRow(r), rel = arr(r && r.rel), g = {}, byCp = {};
      if (!me || !num(me.cp)) return m;
      for (var i = 0; i < rel.length; i++) { var x = rel[i]; if (x && (x.me || (x.lap === 0 && num(x.gap)))) g[x.idx] = x.me ? 0 : x.gap; }
      if (!(me.idx in g)) return m;
      R.board(r).forEach(function (b) { if (b && String(b.cls) === String(me.cls) && num(b.cp)) byCp[b.cp] = b; });
      [me.cp - 1, me.cp, me.cp + 1].forEach(function (cp) {
        var c = byCp[cp], a = byCp[cp - 1];
        // only where the board has an interval: before irdash has timed one (lap 1) the dash stays, the relative alone says the distance
        if (!c || !a || !num(c.int) || !(c.idx in g) || !(a.idx in g) || c.down !== a.down) return;
        var v = Math.round((g[c.idx] - g[a.idx]) * 1000) / 1000;
        if (v >= 0) m[c.idx] = v;          // the order on track says otherwise (a pass the positions have not caught up with): the board's
      });
      return m;
    },
    boardMap: function (r) { var m = {}, b = R.board(r); for (var i = 0; i < b.length; i++) if (b[i]) m[b[i].idx] = b[i]; return m; },
    // the F3 lap relationship of every car to him (1 a lap or more ahead, -1 behind, 0 racing him), once a draw, for the relative's,
    // the standings' and the map's colours alike: irdash's rel "lap" for the cars near him, the stream's laps and lap fractions for the
    // rest (the same rounding as racelive.cs). Races only (card R5), and not on the grid nor after his flag: an empty map then.
    lapRel: function (r, on) {
      var m = {}; if (!on) return m;
      var rel = arr(r && r.rel), v = R.v, pct = (v && v.CarIdxLapDistPct) || [], lapA = (v && v.CarIdxLap) || [], me = R.meIdx();
      for (var i = 0; i < rel.length; i++) if (rel[i] && !rel[i].me && (rel[i].lap === 1 || rel[i].lap === -1 || rel[i].lap === 0)) m[rel[i].idx] = rel[i].lap;
      var my = num(lapA[me]) && num(pct[me]) && lapA[me] >= 0 && pct[me] >= 0 ? lapA[me] + pct[me] : null, b = R.board(r);
      if (my !== null) for (var j = 0; j < b.length; j++) {
        var x = b[j]; if (!x || x.idx === me || x.idx in m || !num(lapA[x.idx]) || !num(pct[x.idx]) || pct[x.idx] < 0 || lapA[x.idx] < 0) continue;
        var dd = lapA[x.idx] + pct[x.idx] - my; m[x.idx] = dd > 0.5 ? 1 : dd < -0.5 ? -1 : 0;
      }
      return m;
    },
    // the number plate: the class colour in a multiclass race (black or light digits), a plain plate in a one-class race
    plate: function (el, n, clsId, multi) {
      put(el, n ? '#' + n : NONE);
      var c = multi ? R.cls(clsId) : null;
      if (c && c.white) c = null;          // card R8 (item 15): a white class plate is the plain one, --raise with ink digits
      var bg = c ? c.color : '';
      put(el, 'pl' + (c ? (c.dark ? ' cl light' : ' cl') : ''), 'className');
      if (el._bg !== bg) { el._bg = bg; if (bg) el.style.setProperty('--cls', bg); else el.style.removeProperty('--cls'); }
    },
    chipCell: function (el, chip, stop) {
      if (!chip && stop) { put(el, stop); put(el, 'ch stop', 'className'); return; }      // N11 + R8: PIT 12, plain grey text in the chip's slot
      put(el, chip); put(el, 'ch' + (chip ? ' on c-' + chip.toLowerCase() : ''), 'className');
    },

    /* C: the map. lib/map.js draws it; this page hands it one object per car (PLAN 3): { id, p, num, pos, color, me, lead, near, pit,
       off, lap }. The label (num) is the POSITION (PLAN 7 decision 1): the class position in multiclass, else the overall one, the same
       number as the standings' first column; no position yet: no label (map.js draws a plain dot). id lets map.js glide the dot.
       Outside a race every lap is 0 and map.js is told so ({ race: false }, its own guard). */
    drawMap: function (r, race, start) {
      var M = R.map, s = R.sessRef, wi = s && s.WeekendInfo;
      if (!M || !wi) return;
      var key = ('t' + (wi.TrackID || '0') + '-' + (wi.TrackName || 'track')).toLowerCase().replace(/[^a-z0-9_-]+/g, '-').slice(0, 80);
      if (key !== R.mapKey) {
        R.mapKey = key;
        var st = (s.SplitTimeInfo && s.SplitTimeInfo.Sectors) || [], starts = [];
        for (var q = 0; q < st.length; q++) { var x = parseFloat(st[q].SectorStartPct); if (isFinite(x)) starts.push(x); }
        M.mount($('cMap'), { key: key, id: String(wi.TrackID || ''), name: wi.TrackDisplayName || wi.TrackName || '', size: { w: 912, h: 346 }, pad: 24, sectors: starts });
      }
      var v = R.v, pct = (v && v.CarIdxLapDistPct) || [], lapA = (v && v.CarIdxLap) || [], onPit = (v && v.CarIdxOnPitRoad) || [], me = R.meIdx();
      var rel = arr(r && r.rel), near = {}, k = -1, list = [], multi = R.multi(r), laps = R.laps || {};
      for (var i = 0; i < rel.length; i++) { if (rel[i] && rel[i].me) k = i; }
      if (k > 0 && rel[k - 1]) near[rel[k - 1].idx] = 'ahead';
      if (k >= 0 && rel[k + 1]) near[rel[k + 1].idx] = 'behind';
      var mine = (R.meRow(r) || {}).cls, rows = R.board(r);
      if (!rows.length) for (var d in R.drivers) { var dv = R.drivers[d]; if (!dv.pace && !dv.spec) rows.push({ idx: dv.idx, cls: dv.cls, me: dv.idx === me }); }
      for (var j = 0; j < rows.length; j++) {
        var row = rows[j], p = pct[row.idx];
        if (!(num(p) && p >= 0)) continue;
        var chip = R.chipOf(row, r), c = R.cls(row.cls != null ? row.cls : (R.drivers[row.idx] || {}).cls), lap = race ? laps[row.idx] : 0;
        var pos = multi && num(row.cp) && row.cp > 0 ? row.cp : num(row.p) && row.p > 0 ? row.p : null;
        list.push({ id: row.idx, p: p, num: pos ? String(pos) : '', pos: pos, color: c.color.charAt(0) === '#' ? c.color : '',
          me: row.idx === me, lead: row.cp === 1 && String(row.cls) === String(mine), near: near[row.idx] || null,
          pit: chip === 'PIT' || !!onPit[row.idx], off: chip === 'OFF', lap: row.idx === me ? 0 : lap || 0 });
      }
      R.mapCars = list;
      // card R7 (findings-live-2 item 6): on the grid and in the formation lap map.js numbers only YOU and the cars either side of him
      // P5 (findings-pass-5 item 9, pass-4 item 13): retired, his car has no dot, but the numbers stay thinned round his place as in the
      // race (map.js's "me" option: his position and class colour when he is not on the map)
      var meR = R.meRow(r), onMap = list.some(function (x) { return x.me; }), mp = meR && (multi && num(meR.cp) && meR.cp > 0 ? meR.cp : num(meR.p) && meR.p > 0 ? meR.p : null);
      var o = { race: race !== false, start: !!start };
      if (!onMap && mp) { var mcl = R.cls(meR.cls); o.me = { pos: mp, color: mcl.color && mcl.color.charAt(0) === '#' ? mcl.color : '' }; }
      var rj = r && r.rejoinInfo && num(r.rejoinInfo.pct) ? r.rejoinInfo : null;
      if (rj) {
        var rjSt = String(rj.status || 'clear').toLowerCase();
        o.ghost = { pct: rj.pct, label: 'PIT', status: rjSt === 'traffic' || rjSt === 'blocked' ? 'traffic' : rjSt === 'tight' || rjSt === 'close' ? 'tight' : 'clear' };
      } else {
        o.ghost = null;
      }
      M.cars(list, o);
    },

    /* D: the delta (96 px) to the session best, or to the all-time PB when there is one, with its reference on the right (LAST, then
       BEST or PB: the word under the delta and the word on the right are the same, critique-race 17); no delta: a grey dash at 56 px and
       no label (critique-race 4). The sectors: this lap's as they are crossed (purple = class best, green = his best); under a crossed
       sector its delta to his best sector, under one to come his best as the target (critique-race 18); the running lap clock, grey. */
    drawD: function (r, v, fresh, start, race) {
      var lp = r && r.lap && typeof r.lap === 'object' ? r.lap : null, fst = r && r.fastest, me = R.meIdx(), meRow = R.meRow(r);
      var pb = !!(lp && num(lp.pb) && num(lp.deltaPb)), d = null;
      if (pb) d = lp.deltaPb;
      else if (fresh && v && 'LapDeltaToSessionBestLap' in v) d = v.LapDeltaToSessionBestLap_OK && num(v.LapDeltaToSessionBestLap) ? v.LapDeltaToSessionBestLap : null;
      else if (lp && num(lp.delta)) d = lp.delta;
      // card R7 (findings-live-2 item 13): on the grid and in the formation lap there is no delta: the hero is the target, his PB in this
      // car at this track (the race part's lap.pb, irdash's PbRef), BEST HERE; no PB: the grey dash
      var here = start ? (lp && num(lp.pb) && lp.pb > 0 ? lp.pb : null) : null;
      // W28-C (findings-pass-24 item 8): on pit road the hero is his speed against the pit limit (72 / 80 KM/H, whole km/h, red over it)
      // with the pit clock on the second line (s.s since he drove onto pit road): irdash's pit object (racelive.cs PitJson)
      var pr = !start && r && r.pit && r.pit.onRoad && num(r.pit.kmh) ? r.pit : null;
      if (pr) d = null;
      // W28-A (findings-pass-24 item 2): in a race with no delta (lap 1, pit road, caution, the last lap) the hero is the interval to the car
      // ahead (AHEAD, signed like the relative: minus, he is behind it) with the car behind on the second line (BEHIND); the leader: BEHIND alone
      var iv = race && !start && !pr && d === null ? R.intervals(r, meRow) : null;
      put($('zD'), 'zone split' + (iv || pr ? ' iv' : ''), 'className');
      var two = pr ? (num(pr.t) && pr.t >= 0 ? pr.t.toFixed(1) : null) : iv ? iv.two : null;
      $('dTwo').hidden = two === null;
      put($('dNum2'), two !== null ? two : '');
      put($('dRef2'), pr ? 'Pit time' : 'Behind');
      if (pr) {
        var imp = !!(r && r.units === 'imperial'), mult = imp ? 0.621371 : 1;
        var spd = (pr.kmh * mult).toFixed(1), limS = num(pr.limit) && pr.limit > 0 ? (pr.limit * mult).toFixed(1) : null;
        var over = num(pr.limit) && pr.limit > 0 && pr.kmh > pr.limit;
        put($('dRef'), imp ? 'MPH' : 'KM/H'); put($('dNum'), spd + (limS !== null ? ' / ' + limS : ''));
        put($('dDelta'), 'd-delta iv pitd' + (over ? ' over' : ''), 'className');
      } else if (start) {
        put($('dRef'), 'Best here'); put($('dNum'), F.time(here));
        put($('dDelta'), 'd-delta here' + (here === null ? ' none' : ''), 'className');
      } else if (iv) {
        put($('dRef'), iv.one.k); put($('dNum'), iv.one.t);
        put($('dDelta'), 'd-delta iv', 'className');
      } else {
        put($('dRef'), pb ? 'PB' : 'Best');
        put($('dNum'), G(d));
        put($('dDelta'), 'd-delta' + (d === null ? ' none' : d < 0 ? ' ahead' : d > 0 ? ' behind' : ''), 'className');
      }
      // card R7 (findings-next N5): outside races the right side's second line is TO BEAT, the best lap of the car one place ahead in his
      // class, and the bar is the live delta against that lap (the 96 px number stays against his own best, its label says which)
      var tb = !race && !start ? R.toBeat(r, meRow) : null, refT = pb ? lp.pb : lp ? lp.best : null;
      var bd = start ? null : tb ? (d !== null && num(refT) ? d + refT - tb.best : null) : d;
      put($('dBar'), 'd-bar' + (bd === null ? ' off' : bd < 0 ? ' ahead' : '') + (tb ? ' tb' : ''), 'className');
      var sx = 'scaleX(' + Math.min(1, Math.abs(bd || 0) / 2).toFixed(3) + ')', fill = $('dFill');
      if (fill._s !== sx) { fill._s = sx; fill.style.transform = sx; }
      var mineFast = !!(fst && fst.idx === me);
      var out = !!(meRow && F.chip(meRow.chip) === 'OUT');
      var last = lp && !out ? lp.last : null, best = lp ? lp.best : null;
      var lt = F.time(last);
      put($('dLast'), lt); put($('dLast'), lt === NONE ? 'none' : R.lapTone(last, best, mineFast && same(best, fst.t)).trim(), 'className');
      if (tb) {
        put($('dBestK'), 'To beat'); put($('dBest'), F.time(tb.best)); put($('dBest'), 'tb', 'className');
      } else {
        put($('dBestK'), pb ? 'PB' : 'Best');
        var ref = pb ? lp.pb : best, rt = F.time(ref);
        put($('dBest'), rt); put($('dBest'), rt === NONE ? 'none' : !pb && mineFast && same(best, fst.t) ? 'pu' : '', 'className');
      }
      var s = r && r.sectors, n = arr(s && s.starts).length || R.sectorCount() || 3, h = '';
      for (var i = 0; i < n; i++) {
        var cur = s ? arr(s.cur)[i] : null, bs = s ? arr(s.best)[i] : null, tone = '', sub = '', subCls = 'sp';
        // the comparison target: his best BEFORE this crossing (irdash's prev, card R5), so a new best reads -0.087 and not ±0.000
        // against itself; no prev (his first timed sector, or an irdash without prev): nothing under it (card R8, findings-pass-3
        // item 15: the best alone may be this very sector, a comparison with itself)
        var cmp = s && Array.isArray(s.prev) ? s.prev[i] : null;
        if (start) cur = null;
        if (num(cur)) {
          tone = same(cur, arr(s.fast)[i]) || cur < arr(s.fast)[i] ? ' pu' : same(cur, bs) || cur < bs ? ' gr' : '';
          if (num(cmp)) { var dl = cur - cmp; sub = G(dl); subCls += same(cur, cmp) ? '' : dl < 0 ? ' up' : ' down'; }
        }
        // P5 (findings-pass-5 item 8): one meaning per slot. A sector still to run shows the reference (his best there) grey in the number
        // slot and nothing under it (the grid's way too, R7 item 13); a run sector shows its time with the gain or loss under it
        var ahead = !num(cur), sv = ahead ? F.time(bs) : F.time(cur);
        h += '<div class="sc' + (ahead ? ' ref' : '') + '"><span class="sl">S' + (i + 1) + '</span><b class="sv' + (sv === NONE ? ' none' : ahead ? ' tg' : tone) + '">' + sv + '</b><span class="' + subCls + '">' + (sub || '') + '</span></div>';
      }
      // no lap is being timed on the grid or in the parade (card R6): the clock slot stays empty (R7 item 13). Card R7 (findings-next N7):
      // once irdash keeps his last laps ("recent", oldest first) the slot shows the last five as deltas to his best in the timing colours
      // (purple the class's fastest lap, green his best, ink otherwise); an irdash without them: the running lap clock, grey
      // card R8 (findings-pass-3 item 15): the five on their own line under the sectors, 30 px with 16 px gaps, oldest on the left
      var five = start ? [] : arr(r && r.recent).filter(function (t) { return num(t) && t > 0; }).slice(-5), fv = five.length && num(best) && best > 0;
      if (start) h += '<div class="sc clk"><b class="sv"></b></div>';
      else if (fv) {
        h += '<div class="sc clk five"><span class="sl">LAPS</span>';
        five.forEach(function (t) { h += '<b class="lv' + (mineFast && same(t, fst.t) ? ' pu' : same(t, best) ? ' gr' : '') + '">' + G(t - best) + '</b>'; });
        h += '</div>';
      } else {
        var clk = fresh && v && num(v.LapCurrentLapTime) && v.LapCurrentLapTime >= 0 ? v.LapCurrentLapTime : lp && num(lp.cur) ? lp.cur : null;
        if (clk !== null && clk <= 0) clk = null;     // no lap is being timed (the 0.0 of a qualifying that has not started one): the dash
        h += '<div class="sc clk"><b class="sv">' + F.lapClock(clk) + '</b></div>';
      }
      put($('dSec'), h, 'innerHTML');
      put($('dSec'), 'd-sec n' + n + (fv ? ' has5' : ''), 'className');
    },
    // W28-A: the intervals for D's hero when there is no delta: the board's int on his row (the car ahead in his class) and on the next
    // row (the car behind him). { one: the hero, two: the second line or null }; null when the board has neither figure.
    intervals: function (r, me) {
      if (!me || !num(me.cp) || me.cp < 1) return null;
      var b = R.board(r), a = null, c = null;
      for (var i = 0; i < b.length; i++) { var x = b[i]; if (!x || String(x.cls) !== String(me.cls)) continue; if (x.cp === me.cp - 1) a = x; else if (x.cp === me.cp + 1) c = x; }
      // a car a lap or more away has no interval to speak of (the standings say +1L there). W28-C: the live figure where the relative has
      // it (R.liveInts), so D says what B and the standings say
      var L = R.live || {}, mi = me.idx in L ? L[me.idx] : me.int, ci = c && c.idx in L ? L[c.idx] : c ? c.int : null;
      var ah = a && num(mi) && !(me.down > a.down) ? G(-mi) : null, bh = c && num(ci) && !(c.down > me.down) ? G(ci) : null;
      if (ah !== null) return { one: { k: 'Ahead', t: ah }, two: bh };
      return bh !== null ? { one: { k: 'Behind', t: bh }, two: null } : null;
    },
    // N5: the car one place ahead of him in his class with a best lap (the board's order outside races is iRacing's best-lap order)
    toBeat: function (r, meRow) {
      if (!meRow || !num(meRow.cp) || meRow.cp < 2) return null;
      var b = R.board(r);
      for (var i = 0; i < b.length; i++) { var x = b[i]; if (x && !x.me && String(x.cls) === String(meRow.cls) && x.cp === meRow.cp - 1) return num(x.best) && x.best > 0 ? x : null; }
      return null;
    },
    /* D after his flag (card R6: findings-next I3 and N4, broadcast.md 2): the gap to the winner of his class 96 px (P1 when he won, +1L
       a lap down), LAST and BEST (or PB) on the right. Nothing moves. */
    drawFinish: function (r) {
      var lp = r && r.lap && typeof r.lap === 'object' ? r.lap : null, rows = R.frozen ? R.frozen.rows : R.board(r), me = null, multi = R.multi(r);
      for (var i = 0; i < rows.length; i++) if (rows[i] && rows[i].me) { me = rows[i]; break; }
      var cp = me && num(me.cp) && me.cp > 0 ? me.cp : r && r.classPos > 0 ? r.classPos : r && r.pos > 0 ? r.pos : 0;
      var pos = multi ? cp : me && num(me.p) && me.p > 0 ? me.p : r && r.pos > 0 ? r.pos : cp;
      var won = cp === 1, gap = won ? 'P1' : me && me.down >= 1 ? F.lapsDown(me.down) : me && num(me.gap) && me.gap > 0 ? F.gap(me.gap) : NONE;
      put($('zD'), 'zone split', 'className'); $('dTwo').hidden = true;
      put($('dNum'), gap); put($('dRef'), won ? 'Winner' : 'Gap to winner');
      put($('dDelta'), 'd-delta fin' + (gap === NONE ? ' none' : ''), 'className');
      put($('dBar'), 'd-bar off', 'className');
      var last = lp ? lp.last : null, best = lp ? lp.best : null, lt = F.time(last), bt = F.time(best);
      put($('dLast'), lt); put($('dLast'), lt === NONE ? 'none' : '', 'className');
      // card R7 (findings-live-2 item 11): FINISHED is said once, in the strip. Zone D's finish line went; the right label reads PB when
      // his best today is his all-time best here (lap.pb, irdash's PbRef)
      var isPb = num(best) && best > 0 && lp && num(lp.pb) && best <= lp.pb + 0.0005;
      put($('dBestK'), isPb ? 'PB' : 'Best'); put($('dBest'), bt); put($('dBest'), bt === NONE ? 'none' : '', 'className');
      put($('dSec'), '', 'innerHTML');
      put($('dSec'), 'd-sec done', 'className');
    },
    /* card R9 (findings-pass-4 item 12): a tow or a retirement is not silent. irdash's racelive.cs sends "towS" (PlayerCarTowTime, the
       seconds of the tow left) and "out" (the lap his car left the race on); the stream's PlayerCarTowTime wins while it comes (it counts
       down 15 times a second). An irdash without them: undefined, the old look. */
    gone: function (r, v, fresh) {
      var tow = fresh && v && 'PlayerCarTowTime' in v ? v.PlayerCarTowTime : r ? r.towS : null;
      if (num(tow) && tow > 0) return { tow: tow };
      if (r && num(r.out) && r.out > 0) return { out: r.out };
      return null;
    },
    // D while he is towed: TOW 1:12 counting down at 96 px; once he is out of the race: RETIRED · LAP 23 (P5: OUT is the out-lap chip only). No delta, no bar, no sectors
    // (no lap is being timed); LAST and BEST stay on the right
    drawGone: function (r, g) {
      var lp = r && r.lap && typeof r.lap === 'object' ? r.lap : null;
      put($('zD'), 'zone split', 'className'); $('dTwo').hidden = true;
      put($('dNum'), g.tow ? 'TOW ' + F.clock(g.tow) : 'RETIRED · LAP ' + g.out);
      put($('dRef'), '');
      put($('dDelta'), 'd-delta gone' + (g.tow ? ' tow' : ' out'), 'className');
      put($('dBar'), 'd-bar off', 'className');
      var lt = F.time(lp ? lp.last : null), bt = F.time(lp ? lp.best : null);
      put($('dLast'), lt); put($('dLast'), lt === NONE ? 'none' : '', 'className');
      put($('dBestK'), 'Best'); put($('dBest'), bt); put($('dBest'), bt === NONE ? 'none' : '', 'className');
      put($('dSec'), '', 'innerHTML');
      put($('dSec'), 'd-sec done', 'className');
    },
    sectorCount: function () { var s = R.sessRef; return s && s.SplitTimeInfo ? arr(s.SplitTimeInfo.Sectors).length : 0; },

    /* E: every car, grouped by class under its name (critique-race 15); 44 px rows to 20 cars, 36 px above (30 px digits), down to
       32 px when class headers need the room; a field that still does not fit: the class leaders, an 8 px gap, and a window round YOU
       (or round where he rejoins, on pit road) at 36 px. Columns: P, the mark slot (▲/▼ for 3 s after a move in a race, else FL on the class's
       fastest-lap holder), number, name, chip, LAST (BEST outside a race, critique-race 8), GAP to the class leader (the leader: the
       laps done, LAP 31), INT to the car ahead in class. */
    drawE: function (r, now, pit, any, race, fresh, ph) {
      var done = ph === 'finished', board = done ? R.freeze(r) : R.board(r), items = [], multi = R.multi(r), h = ROW_WIN, tall = false;
      // the ▲/▼ marks (card R6, I4): races only, once his class leader has finished lap 1 (the start reshuffle is noise), never after the flag
      R.moves(board, now, race && !done && ph !== 'grid' && ph !== 'formation' && R.leaderLap1(r, board));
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
        var cars = board.length + (ghost ? 1 : 0), heads = groups.length * HEAD_H;
        h = cars <= BIG_MAX && heads + cars * ROW_BIG <= E_ROOM ? ROW_BIG : heads + cars * ROW_MID <= E_ROOM ? ROW_MID : Math.floor((E_ROOM - heads) / cars);
        // R7 item 5: room to spare (the tall first header kept): rows grow in 4 px steps, at most ROW_MAX
        if (h === ROW_BIG) { var grow = Math.floor((E_ROOM - heads - (HEAD_TALL - HEAD_H)) / cars / 4) * 4; if (grow > ROW_BIG) h = Math.min(ROW_MAX, grow); }
        var full = h >= ROW_MIN;
        if (!full) h = ROW_WIN;
        tall = full && h >= ROW_BIG && heads + cars * h + (HEAD_TALL - HEAD_H) <= E_ROOM;
        var room = Math.floor((E_ROOM - heads) / h);   // rows that fit, before gaps
        groups.forEach(function (g) {
          var mineG = g.rows.some(function (x) { return x.me; }), list = g.rows.slice(), at = -1;
          if (ghost && mineG) {
            at = list.length;
            for (var q = 0; q < list.length; q++) if (!list[q].me && (list[q].cp || list[q].p) >= rj) { at = q; break; }
            list.splice(at, 0, { ghost: true, pos: rj });
          }
          items.push({ kind: 'head', g: g });
          if (full) { list.forEach(function (x) { items.push(x.ghost ? { kind: 'ghost', pos: x.pos } : { kind: 'car', r: x, ahead: g.rows[g.rows.indexOf(x) - 1] }); }); return; }
          g.show = list; g.mine = mineG; g.at = at;
        });
        if (!full) items = R.windowed(groups, room, h);
      }
      $('eRows').style.setProperty('--rh', h + 'px');
      var look = h >= ROW_XL ? 'xl' : h >= ROW_BIG ? 'big' : h >= ROW_MID ? 'mid' : 'small';
      put($('eRows'), look, 'className');
      // N11: a long race (over 20 laps, or a timed race whose laps done and to go add up to more): each car's last stop, PIT 12, beside its chip
      var ln = R.lapNo(r), long = race && r && ((num(r.laps) && r.laps > LONG_RACE) || (!(r.laps > 0) && num(r.toGo) && num(ln) && ln + r.toGo > LONG_RACE));
      var p2 = {}; board.forEach(function (x) { if (x && x.cp === 2) p2[String(x.cls)] = x; });
      var ctx = { live: R.live || {}, p2: p2, final: race && (ph === 'final' || done), r: r, multi: multi, now: now, race: race, v: fresh ? R.v : null, look: look, me: R.meRow(r), lapNo: ln, done: done, laps: R.laps || {}, long: !!long,
        total: r && num(r.laps) && r.laps > 0 ? r.laps : 0,
        start: ph === 'grid' || ph === 'formation', grid: done && board.some(function (x) { return x && num(x.g); }) }, firstHead = true;
      for (var s = 0; s < R.eSlots.length; s++) {
        var it = items[s];
        if (it && it.kind === 'head') { it.tall = firstHead && tall; it.first = firstHead; firstHead = false; }
        R.eSlot(R.eSlots[s], it, ctx);
      }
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
    // a car that moved up or down its class keeps a small ▲2 / ▼1 beside its position for 3 s (rows re-sort at once, nothing slides).
    // Card R6 (findings-next I4): only when ok (see drawE); only in his class within 3 places of him; never for a move a pit stop made:
    // the car is in or out of the pits (now or at the last draw), or it gained only on a car that went into the pits.
    moves: function (board, now, ok) {
      var prev = {}, me = null, i, b, m;
      for (i = 0; i < board.length; i++) { b = board[i]; if (!b) continue; if (b.me) me = b; m = R.marks[b.idx]; if (m) prev[b.idx] = { cp: m.cp, pit: m.pit }; }
      var inPit = function (x) { var c = F.chip(x.chip); return c === 'PIT' || c === 'OUT'; };
      for (i = 0; i < board.length; i++) {
        b = board[i]; if (!b || !num(b.cp)) continue;
        m = R.marks[b.idx];
        var pitNow = inPit(b);
        if (m && m.cp !== b.cp) {
          var d = m.cp - b.cp, why = ok && me && String(b.cls) === String(me.cls) && num(me.cp) && Math.abs(b.cp - me.cp) <= 3 && !pitNow && !m.pit;
          // a gain: was any car it passed (ahead of it at the last draw, behind it now, same class) in or out of the pits?
          if (why && d > 0) for (var j = 0; j < board.length; j++) {
            var o = board[j], po = o && prev[o.idx];
            if (o && o !== b && po && String(o.cls) === String(b.cls) && po.cp < m.cp && o.cp > b.cp && (inPit(o) || po.pit)) { why = false; break; }
          }
          if (why) { m.d = d; m.until = now + MARK_MS; } else { m.d = 0; m.until = 0; }
        }
        if (!m) R.marks[b.idx] = m = { d: 0, until: 0 };
        m.cp = b.cp; m.pit = pitNow;
      }
    },
    // his class leader has finished lap 1: the stream's CarIdxLapCompleted for that car, else his own lap number (2 or more)
    leaderLap1: function (r, board) {
      var me = R.meRow(r), v = R.v, lead = null;
      for (var i = 0; i < board.length; i++) { var b = board[i]; if (b && b.cp === 1 && (!me || String(b.cls) === String(me.cls))) { lead = b; break; } }
      var lc = lead && v && v.CarIdxLapCompleted ? v.CarIdxLapCompleted[lead.idx] : null;
      if (num(lc) && lc >= 0) return lc >= 1;
      var ln = R.lapNo(r); return num(ln) && ln >= 2;
    },
    // after his flag (card R6, broadcast.md 2: standings frozen): the board as it was when he finished, taken again only when the order
    // changes (a car behind him takes its flag at a new place); chips go (the cool-down's pit lane is not news); DC stays
    freeze: function (r) {
      var b = R.board(r), key = b.map(function (x) { return x ? x.idx + ':' + x.cp : ''; }).join(',');
      if (!R.frozen || (b.length && R.frozen.key !== key)) {
        R.frozen = { key: key, rows: b.map(function (x) { if (!x) return x; var y = {}; for (var k in x) y[k] = x[k]; if (y.chip !== 'DC') y.chip = null; return y; }) };
      }
      return R.frozen.rows;
    },
    eSlot: function (s, it, ctx) {
      if (!it) { s.el.hidden = true; s.car = -1; return; }
      s.el.hidden = false;
      var o = { cls: 'row', p: '', mk: '', mkCls: 'mk', pl: '', nm: '', ch: '', lt: '', ltCls: 'lt', gp: '', gpCls: 'gp', iv: '', ivCls: 'iv', plCls: null };
      if (it.kind === 'car') {
        var x = it.r, w = R.who(x), chip = R.chipOf(x, ctx.r), a = it.ahead, mark = R.marks[x.idx], lr = x.me || (ctx.multi && !(ctx.me && String(x.cls) === String(ctx.me.cls))) ? 0 : ctx.laps[x.idx];
        // R7 item 12: the F3 lap colour on position, plate and name, as in the relative; in the standings only for his own class (a
        // faster class a lap up is not a rival, and a column of red rows is noise; the relative keeps it on every row)
        o.cls += (x.me ? ' me' : '') + (lr === 1 ? ' lapup' : lr === -1 ? ' lapdn' : '') + (!x.me && chip === 'PIT' ? ' inpit' : '') + (chip === 'DC' ? ' gone' : '');
        // N11: the lap of its last stop (irdash's "stop") in the chip's slot while it has no chip
        if (ctx.long && !chip && num(x.stop) && x.stop > 0) o.stop = 'PIT ' + x.stop;      // card R8 (item 4): PIT 14, 20 px --ink-3
        o.p = num(x.cp) && x.cp > 0 ? String(x.cp) : num(x.p) && x.p > 0 ? String(x.p) : NONE;
        // the ▲/▼ marks in races only (card R5: practice and qualifying reshuffle on every lap, a mark there is noise)
        if (ctx.race && mark && mark.d && ctx.now < mark.until) { o.mk = (mark.d > 0 ? '▲' : '▼') + Math.abs(mark.d); o.mkCls = 'mk ' + (mark.d > 0 ? 'up' : 'down'); }
        else if (x.fast) { o.mk = 'FL'; o.mkCls = 'mk fl'; }
        o.nm = w.name || NONE; o.ch = chip;
        // card R8 (findings-pass-3 item 11): on the grid and in the parade the column is QUAL, each car's qualifying time (irdash's "q":
        // QualifyResultsInfo, else its best lap in this event): who is fast behind him at the start
        if (ctx.start) { var qt = num(x.q) && x.q > 0 ? x.q : x.best; o.lt = F.time(qt); o.ltCls = 'lt'; }
        else if (ctx.race) {
          var last = chip === 'OUT' ? null : x.last;
          o.lt = F.time(last); o.ltCls = 'lt' + R.lapTone(last, x.best, x.fast);
        } else { o.lt = F.time(x.best); o.ltCls = 'lt' + (x.fast && num(x.best) ? ' pu' : ''); }
        var lead = x.cp === 1;
        if (lead) {
          // card R8 (findings-pass-3 item 4): LAP 18, so it is never read as the last-stop mark (PIT 14) one column away; card R9
          // (findings-pass-4 item 3): the lap he is on, counted as the strip counts (LAP 31 under LAP 31/52, not his laps done)
          var lc = ctx.race ? R.leaderLap(x, ctx) : null;
          o.gp = lc !== null ? 'LAP ' + lc : NONE; o.gpCls = 'gp' + (lc !== null ? ' lc' : '');
          // W28-A (item 10): on the last lap and after the flag the leader's cell is his lead over P2; W28-C: a lead is a plus (+4.213)
          var s2 = ctx.final ? ctx.p2[String(x.cls)] : null;
          if (s2 && !(s2.down >= 1) && num(s2.gap) && s2.gap > 0) { o.gp = G(s2.gap); o.gpCls = 'gp'; }
        } else o.gp = x.down >= 1 ? F.lapsDown(x.down) : G(x.gap);
        // W28-C (item 4): his row and the rows next to him take the relative's live interval (R.liveInts says why the two differ)
        var li = !lead && ctx.live && x.idx in ctx.live ? ctx.live[x.idx] : null;
        var lapIv = a && num(x.down) && num(a.down) && x.down > a.down;
        o.iv = lead ? NONE : lapIv ? F.lapsDown(x.down - a.down) : G(li !== null ? li : x.int);
        // a timing-point figure unmoved for 3 s (irdash's gOld / iOld) is held, not live: grey, as the OLD rule greys a late part
        if (ctx.race && !ctx.done && !lead) {
          if (x.gOld && !(x.down >= 1)) o.gpCls += ' held';
          if (x.iOld && li === null && !lapIv) o.ivCls += ' held';
        }
        // card R6: on the grid and in the parade no gaps (broadcast.md 2: they mean nothing yet); after the flag the places won from the
        // grid in place of INT (▲3 / ▼2 / =, irdash's "g")
        if (ctx.start) { o.gp = NONE; o.iv = NONE; }
        // R7 item 21: after the flag the column is a result: --gain / --loss / --ink-3 as Fmt.result (the live 3 s marks stay ink)
        if (ctx.grid) { var gd = num(x.g) && x.g > 0 && num(x.cp) && x.cp > 0 ? x.g - x.cp : null; o.iv = gd === null ? NONE : F.arrow(gd); o.ivCls = 'iv pg' + (gd === null ? '' : gd > 0 ? ' up' : gd < 0 ? ' down' : ' same'); }
        R.plate(s.pl, w.num, x.cls, ctx.multi); o.plCls = true;
        s.car = x.idx;
      } else if (it.kind === 'head') {
        var c = R.cls(it.g.cls);
        // the column labels once, over the first class (broadcast.md 3: not repeated per class)
        o.cls += ' head' + (it.tall ? ' tall' : ''); o.p = String(c.name || '').toUpperCase();      // R8 item 15: capitals, as drawn
        if (it.first) { o.lt = ctx.start ? 'Qual' : ctx.race ? 'Last' : 'Best'; o.gp = 'Gap'; o.iv = ctx.grid ? '+/-' : 'Int'; }      // R9 (item 14): +/- over ▲18, not GRID
        if (s.el._band !== c.color) { s.el._band = c.color; s.el.style.setProperty('--cls', c.color); }
        s.car = -1;
      } else if (it.kind === 'ghost') { o.cls += ' ghost'; o.nm = 'Rejoin P' + it.pos; s.car = -1; }
      else if (it.kind === 'gap') { o.cls += ' gap'; s.car = -1; }
      else { o.cls += ' empty-row'; o.nm = NONE; s.car = -1; }
      if (it.kind === 'car' || it.kind === 'empty') {
        if (o.lt === NONE) o.ltCls = 'lt none';
        if (o.gp === NONE) o.gpCls = 'gp none';
        if (o.iv === NONE) o.ivCls = 'iv none';
      }
      put(s.el, o.cls + (ctx.multi ? ' multi' : ''), 'className');
      put(s.p, o.p); put(s.mk, o.mk); put(s.mk, o.mkCls, 'className'); put(s.nm, o.nm);
      if (!o.plCls) { put(s.pl, ''); put(s.pl, 'pl', 'className'); }
      R.chipCell(s.ch, o.ch, o.stop);
      put(s.lt, o.lt); put(s.lt, o.ltCls, 'className'); put(s.gp, o.gp); put(s.gp, o.gpCls, 'className'); put(s.iv, o.iv); put(s.iv, o.ivCls, 'className');
      if (it.kind === 'car') fitName(s.nm, ctx.look);
    },
    // the class leader's lap (design-system 4: the leader's gap cell holds the lap count), card R9 (findings-pass-4 item 3): the lap
    // he is on, as the strip counts his: his laps done (the stream's CarIdxLapCompleted, or the strip's own lap when he leads) + 1,
    // never past the race's laps; after the flag the race's laps (a timed race: the laps he did)
    leaderLap: function (x, ctx) {
      var v = ctx.v, lc = v && v.CarIdxLapCompleted ? v.CarIdxLapCompleted[x.idx] : null;
      if (!(num(lc) && lc >= 0) && x.me && num(ctx.lapNo)) lc = ctx.lapNo - 1;
      if (!(num(lc) && lc >= 0)) return null;                                  // no count: the dash
      var total = ctx.total;
      if (ctx.done) return total > 0 ? total : lc > 0 ? lc : null;
      return total > 0 ? Math.min(total, lc + 1) : lc + 1;
    },
  };

  /* ---------------- small helpers ---------------- */
  // the time left (card R8, Fmt.left, HOME's countdown form): 20 MIN above ten minutes (the unit a grey label), then 4:55
  function leftHtml(s) { var L = F.left(s); return '<span>' + esc(L.hero) + '</span>' + (L.unit ? ' <span class="k">' + esc(L.unit) + '</span>' : ''); }
  // write to the page only when it changed (so a value is written at most once a draw, 4 times a second)
  function put(el, s, prop) { if (!el) return; prop = prop || 'textContent'; var k = '_' + prop; if (el[k] !== s) { el[k] = s; el[prop] = s; } }
  // a name too long for its column is set condensed, never cut with an ellipsis (overlays.md 13, broadcast.md 21); measured only when
  // the name or the row size changed
  function fitName(el, look) {
    var key = el.textContent + '|' + look;
    if (el._fit === key) return;
    el._fit = key;
    el.classList.remove('cond');
    if (el.scrollWidth > el.clientWidth + 1) el.classList.add('cond');
  }
  // iRacing's surname is enough at a glance ("Peter Adamis" -> Adamis); iRacing adds digits to a duplicate name ("Santos11" -> Santos),
  // the same rule as irdash's Session.ShortName
  function shortName(n) { var w = String(n || '').trim().split(/\s+/); var s = (w[w.length - 1] || '').replace(/\d+$/, '') || w[w.length - 1] || ''; return s.length > 14 ? s.slice(0, 13) + '.' : s; }
  // iRacing writes 0xffda59; nothing usable: '' (the class then takes its palette slot)
  function classColor(c) {
    var h = String(c || '').replace(/^0x/i, '').replace(/^#/, '');
    if (!/^[0-9a-f]{1,6}$/i.test(h)) return '';
    h = ('000000' + h).slice(-6); return '#' + h;
  }
  // a design.css colour token as #rrggbb (the map wants a real colour)
  function tokHex(name) {
    var s = getComputedStyle(document.documentElement).getPropertyValue(name).trim();
    return /^#[0-9a-f]{6}$/i.test(s) ? s : '';
  }
  var darkCache = {};
  function isDark(col) {
    if (col in darkCache) return darkCache[col];
    var m = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(col), y = 0;
    if (m) y = (0.2126 * parseInt(m[1], 16) + 0.7152 * parseInt(m[2], 16) + 0.0722 * parseInt(m[3], 16)) / 255;
    return (darkCache[col] = y < 0.45);
  }
  // a white (or nearly white) class colour: every channel f0 or more
  function isWhite(col) { var m = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(col || ''); return !!m && parseInt(m[1], 16) >= 240 && parseInt(m[2], 16) >= 240 && parseInt(m[3], 16) >= 240; }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', R.init); else R.init();
})();
