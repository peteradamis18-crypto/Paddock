// race-stub.js - the stand-in for data.js the race screen's offline tests load before the page (tests\race-page-test.ps1,
// tests\copy-lint-test.ps1): fixtures pushed as state parts, the stream's frames made from the pushed race part, and __look() for the checks.
// __FX__ = the fixtures; __OUTLINE__ = file URL of Road Atlanta's outline, the one thing the page may fetch (the map's /trackmap).
// The fixtures (tests\fixtures\race\*.json, written by tests\tools\race-fixture-gen.ps1) carry the 1000x race part (board, rel, sectors ...)
// and "_track" [[CarIdx, CarIdxLap, CarIdxLapDistPct]]: where each car is, so the frames put the map dots where the board says.
(function () {
  var ls = { state: [], frame: [], online: [], status: [] };
  window.__fx = __FX__;
  window.__req = [];
  window.fetch = function (u) {
    window.__req.push(String(u));
    if (/^\/trackmap\?/.test(String(u))) return new Promise(function (res) { var x = new XMLHttpRequest(); x.open('GET', '__OUTLINE__'); x.onload = function () { res(new Response(x.responseText, { status: 200, headers: { 'Content-Type': 'application/json' } })); }; x.onerror = function () { res(new Response('{}', { status: 404 })); }; x.send(); });
    return Promise.reject(new Error('no network in this test'));
  };
  window.data = { __paddock: true, state: {}, seq: 0, online: true, set: '',
    get rig() { var r = window.data.state.rig || {}; return { driving: !!r.driving, sessionOn: !!r.sessionOn, simRunning: !!r.simRunning, online: true }; },
    at: function () { return 0; },
    on: function (n, f) { (ls[n] = ls[n] || []).push(f); return function () { }; },
    telemetry: function (v) { window.data.set = typeof v === 'string' ? v : ''; },
    json: function (u) { return window.fetch(u); }, fetch: function (u) { return window.fetch(u); }, reloadOnVersion: function () { }, onList: function () { } };
  window.__push = function (m) { var ch = {}; for (var k in m) { window.data.state[k] = m[k]; ch[k] = true; } window.data.seq++; ls.state.forEach(function (f) { f(window.data.state, ch); }); };
  window.__frame = function (v) { ls.frame.forEach(function (f) { f(v); }); };
  var copy = function (x) { return JSON.parse(JSON.stringify(x)); };

  // one frame of the race set from the race part now pushed: o.t seconds since __run, o.move = the cars drive on (1 lap / 110 s),
  // o.lap, o.lc, o.sessNum, o.timeRemain, o.wobble = the live delta moves (seconds), o.rate, o.flags = the stream's SessionFlags (card R6)
  window.__field = function (o) {
    var r = window.data.state.race || {}, t = o.t || 0, v = {}, me = 2;
    ['CarIdxClassPosition', 'CarIdxPosition', 'CarIdxF2Time', 'CarIdxLap', 'CarIdxLapDistPct', 'CarIdxOnPitRoad', 'CarIdxEstTime', 'CarIdxClass',
      'CarIdxLastLapTime', 'CarIdxBestLapTime', 'CarIdxLapCompleted', 'CarIdxTrackSurface'].forEach(function (k) {
      v[k] = []; for (var i = 0; i < 64; i++) v[k].push(k === 'CarIdxLap' || k === 'CarIdxLapDistPct' || k === 'CarIdxLapCompleted' || k === 'CarIdxTrackSurface' ? -1 : 0); });
    (r._track || []).forEach(function (c) {
      var pct = c[2] + (o.move ? t / 110 : 0), lap = c[1] + Math.floor(pct); pct -= Math.floor(pct);
      v.CarIdxLap[c[0]] = lap; v.CarIdxLapDistPct[c[0]] = pct; v.CarIdxLapCompleted[c[0]] = lap - 1; v.CarIdxEstTime[c[0]] = pct * 110; v.CarIdxTrackSurface[c[0]] = 3;
    });
    (r.board || []).forEach(function (b) {
      v.CarIdxPosition[b.idx] = b.p || 0; v.CarIdxClassPosition[b.idx] = b.cp || 0; v.CarIdxF2Time[b.idx] = b.gap || 0; v.CarIdxClass[b.idx] = b.cls;
      v.CarIdxLastLapTime[b.idx] = b.last == null ? -1 : b.last; v.CarIdxBestLapTime[b.idx] = b.best == null ? -1 : b.best;
      v.CarIdxOnPitRoad[b.idx] = b.chip === 'PIT' ? 1 : 0; if (b.chip === 'PIT') v.CarIdxTrackSurface[b.idx] = 2; if (b.chip === 'OFF') v.CarIdxTrackSurface[b.idx] = 0;
    });
    var lp = r.lap || {}, lap = o.lap || r.lapNum || 31;
    v.PlayerCarIdx = me; v.IsOnTrack = 1; v.OnPitRoad = v.CarIdxOnPitRoad[me]; v.Lap = lap; v.LapCompleted = o.lc != null ? o.lc : lap - 1;
    v.SessionFlags = o.flags != null ? o.flags : 0; v.SessionTime = 3753 + t; v.FuelLevel = 22.4; v.LapLastLapTime = lp.last || -1; v.LapBestLapTime = lp.best || -1;
    v.LapCurrentLapTime = lp.cur == null ? -1 : lp.cur + t;
    v.LapDeltaToSessionBestLap = (lp.delta == null ? 0 : lp.delta) + (o.wobble || 0) * Math.sin(t * (o.rate || 1) * 1.3);
    v.LapDeltaToSessionBestLap_OK = lp.delta == null ? 0 : 1;
    v.LapDeltaToBestLap = v.LapDeltaToSessionBestLap; v.LapDeltaToBestLap_OK = v.LapDeltaToSessionBestLap_OK;
    v.PlayerCarMyIncidentCount = r.inc ? r.inc.n : 0; v.SessionLapsRemainEx = r.toGo || 0;
    // card R9: the tow counts down on the stream (o.noTow: an irdash before R9, no such channel)
    if (!o.noTow) v.PlayerCarTowTime = r.towS > 0 ? Math.max(0, r.towS - t) : 0;
    v.SessionTimeRemain = o.timeRemain != null ? o.timeRemain : 604800; v.SessionNum = o.sessNum != null ? o.sessNum : 2; v.IsReplayPlaying = 0; v.DisplayUnits = 1; v.EngineWarnings = 0;
    return v;
  };
  // o.hold: the race part is not pushed again (irdash pushes it every 250 ms while driving; without that the page greys the gaps after 2 s)
  window.__run = function (o) { clearInterval(window.__timer); clearInterval(window.__raceT); var t0 = performance.now(); window.__o = o || {};
    var go = function () { window.__frame(window.__field(Object.assign({ t: (performance.now() - t0) / 1000 }, window.__o))); };
    go(); window.__timer = setInterval(go, 66);
    if (!window.__o.hold) window.__raceT = setInterval(function () { if (window.data.state.race && !window.__liveT) window.__push({ race: copy(window.data.state.race) }); }, 250); };
  window.__stop = function () { clearInterval(window.__timer); clearInterval(window.__liveT); clearInterval(window.__raceT); window.__liveT = 0; };
  // irdash's race part every 250 ms with every gap, interval and relative gap moving (o.wobble seconds, o.rate times faster than real)
  window.__live = function (name, o) {
    clearInterval(window.__liveT); clearInterval(window.__raceT); var base = window.__fx[name], t0 = performance.now(), w = o.wobble || 0.6, rate = o.rate || 1;
    var go = function () {
      var t = (performance.now() - t0) / 1000, r = copy(base), m = function (idx) { return w * Math.sin(t * rate * (0.7 + idx * 0.13)); };
      var byCls = {};
      (r.board || []).forEach(function (b) { if (b.gap != null && b.cp > 1) b.gap = Math.round((b.gap + Math.abs(m(b.idx)) + 0.001) * 1000) / 1000; });
      (r.board || []).forEach(function (b) { var a = byCls[b.cls]; if (a && b.gap != null && a.gap != null && b.down === a.down) b.int = Math.round((b.gap - a.gap) * 1000) / 1000; byCls[b.cls] = b; });
      (r.rel || []).forEach(function (x) { if (!x.me && x.gap != null) x.gap = Math.round((x.gap + m(x.idx) * 0.3) * 1000) / 1000; });
      if (r.lap && r.lap.cur != null) r.lap.cur = Math.round((r.lap.cur + t) * 1000) / 1000;
      window.__push({ race: r });
    };
    go(); window.__liveT = setInterval(go, 250);
  };
  window.__flag = '';
  document.addEventListener('DOMContentLoaded', function () { if (window.RacePage) window.RacePage.flagFrom = function () { return window.__flag; }; });

  // what the screen shows, for the checks
  window.__look = function () {
    var vis = function (el) { if (!el || el.hidden) return false; var r = el.getBoundingClientRect(); if (r.width < 1 || r.height < 1) return false; var cs = getComputedStyle(el); return cs.visibility !== 'hidden' && cs.display !== 'none' && +cs.opacity > 0.05; };
    var shown = function (el) { var a = el; while (a && a !== document.body) { if (!vis(a)) return false; a = a.parentElement; } return true; };
    var small = [], out = [], texts = [], km = [], clip = [], prop = [];
    var zones = [].slice.call(document.querySelectorAll('.zone'));
    var walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    while (walk.nextNode()) {
      var n = walk.currentNode, el = n.parentElement, t = n.nodeValue.trim(); if (!t || !shown(el)) continue;
      var cs = getComputedStyle(el), fs = parseFloat(cs.fontSize), rg = document.createRange(); rg.selectNodeContents(n); var r = rg.getBoundingClientRect();
      if (fs < 24 && !(fs === 20 && (el.closest('.row .ch.stop') || el.closest('.rr .cx.lbl')))) small.push(t + ' ' + fs);     // card R8: the last-stop mark; W28-A: AHEAD / BEHIND (the two 20 px texts)
      if (r.left < 1380 && r.right > 540 && r.bottom > 1012 && r.top < 1070) km.push(t);
      if (r.left < 0 || r.top < 0 || r.right > 1920.5 || r.bottom > 1080.5) out.push(t);
      // clipped: the text runs past its own box (ellipsis) or out of its zone
      var z = el.closest('.zone');
      if (z) { var zr = z.getBoundingClientRect(); if (r.left < zr.left - 0.5 || r.right > zr.right + 0.5 || r.top < zr.top - 0.5 || r.bottom > zr.bottom + 0.5) clip.push(t + ' (out of ' + z.id + ')'); }
      if (el.scrollWidth > el.clientWidth + 1 && cs.overflow === 'hidden') clip.push(t + ' (cut)');
      if (/\d/.test(t) && cs.fontVariantNumeric.indexOf('tabular-nums') < 0) prop.push(t);
      texts.push(t);
    }
    var $ = function (id) { return document.getElementById(id); };
    var box = function (id) { var r = $(id).getBoundingClientRect(); return [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)].join(','); };
    var txt = function (el) { return el ? el.textContent.replace(/ /g, ' ').replace(/\s+/g, ' ').trim() : ''; };
    var col = function (el) { return el ? getComputedStyle(el).color : ''; };
    var bg = function (el) { return el ? getComputedStyle(el).backgroundColor : ''; };
    var q = function (el, s) { return el.querySelector(s); };
    // the right edge of an element's text, and its baseline (a zero-size inline-block marker at the end of the text sits on it)
    var textR = function (el) { if (!el || !el.firstChild) return null; var rg = document.createRange(); rg.selectNodeContents(el); var b = rg.getBoundingClientRect(); return b.width ? Math.round(b.right) : null; };
    var base = function (el) { if (!el || !el.textContent) return null; var m = document.createElement('i'); m.style.cssText = 'display:inline-block;width:0;height:0;vertical-align:baseline'; el.appendChild(m); var y = m.getBoundingClientRect().top; m.remove(); return Math.round(y * 10) / 10; };
    var B = [].slice.call(document.querySelectorAll('#bRows .rr')).map(function (r, i) {
      return { slot: i, hidden: r.hidden, cls: r.className, p: txt(q(r, '.p')), pl: txt(q(r, '.pl')), nm: txt(q(r, '.nm')), ch: vis(q(r, '.ch')) ? txt(q(r, '.ch')) : '', lt: txt(q(r, '.lt')), gp: txt(q(r, '.gp')),
        pColor: col(q(r, '.p')), nmColor: col(q(r, '.nm')), plColor: col(q(r, '.pl')), plBg: bg(q(r, '.pl')), ltColor: col(q(r, '.lt')), gpColor: col(q(r, '.gp')), chBg: bg(q(r, '.ch')), chColor: col(q(r, '.ch')), h: Math.round(r.getBoundingClientRect().height),
        top: Math.round(r.getBoundingClientRect().top), ltBase: base(q(r, '.lt')), gpBase: base(q(r, '.gp')), op: getComputedStyle(q(r, '.nm')).opacity, chOp: getComputedStyle(q(r, '.ch')).opacity }; });
    var E = [].slice.call(document.querySelectorAll('#eRows .row')).filter(function (r) { return !r.hidden; }).map(function (r) {
      return { cls: r.className, p: txt(q(r, '.p')), mk: txt(q(r, '.mk')), mkColor: col(q(r, '.mk')), pl: txt(q(r, '.pl')), nm: txt(q(r, '.nm')), ch: vis(q(r, '.ch')) ? txt(q(r, '.ch')) : '', lt: txt(q(r, '.lt')), gp: txt(q(r, '.gp')), iv: txt(q(r, '.iv')),
        h: Math.round(r.getBoundingClientRect().height), pColor: col(q(r, '.p')), nmColor: col(q(r, '.nm')), ltColor: col(q(r, '.lt')), plBg: bg(q(r, '.pl')), plColor: col(q(r, '.pl')), chBg: bg(q(r, '.ch')), chColor: col(q(r, '.ch')),
        fs: parseFloat(getComputedStyle(q(r, '.nm')).fontSize), bottom: Math.round(r.getBoundingClientRect().bottom), top: Math.round(r.getBoundingClientRect().top),
        ltR: textR(q(r, '.lt')), gpR: textR(q(r, '.gp')), ivR: textR(q(r, '.iv')), ltBase: base(q(r, '.lt')), gpBase: base(q(r, '.gp')),
        gpColor: col(q(r, '.gp')), ivColor: col(q(r, '.iv')), ltFs: parseFloat(getComputedStyle(q(r, '.lt')).fontSize), pFs: parseFloat(getComputedStyle(q(r, '.p')).fontSize),
        op: getComputedStyle(q(r, '.nm')).opacity, cond: q(r, '.nm').className.indexOf('cond') >= 0 }; });
    var tok = function (k) { var e = document.createElement('i'); e.style.color = 'var(' + k + ')'; document.body.appendChild(e); var c = getComputedStyle(e).color; e.remove(); return c; };
    var M = window.RacePage && window.RacePage.map, cars = window.RacePage.mapCars || [];
    var fuel = $('aFuel'), fs = fuel.querySelectorAll('span'), lastF = fuel.querySelector('.lv') || fs[fs.length - 1];
    return { small: small, out: out, km: km, clip: clip, prop: prop, texts: texts.join(' | '), raceCls: $('race').className, stripCls: $('zA').className, stripBg: bg($('zA')),
      boxes: { A: box('zA'), B: box('zB'), C: box('zC'), D: box('zD'), E: box('zE') },
      A: { pos: txt($('aPos')), posColor: col($('aPos')), of: txt($('aOf')), cls: vis($('aCls')) ? txt($('aCls')) : '', lap: txt($('aLap')), lapNumFs: (function () { var b = q($('aLap'), 'b'); return b ? parseFloat(getComputedStyle(b).fontSize) : 0; })(),
        gain: vis($('aGain')) ? txt($('aGain')) : '', gainColor: col($('aGain')), ofColor: col($('aOf')),
        clsPl: $('aClsPl') && vis($('aCls')) ? txt($('aClsPl')) : '', clsPlBg: $('aClsPl') ? bg($('aClsPl')) : '', ovr: $('aOvr') && vis($('aCls')) ? txt($('aOvr')) : '',
        incBorder: getComputedStyle($('aInc')).borderTopWidth, incNumColor: col($('aIncN')), lim: vis($('aLim')) ? txt($('aLim')) : '', inc: txt($('aInc')), incNear: $('aInc').className.indexOf('near') >= 0,
        stale: vis($('aStale')) ? txt($('aStale')) : '', fuel: txt(fuel), fuelCls: fuel.className, fuelLastColor: col(lastF), fuelFirstColor: col(fs[0]) },
      B: B,
      C: { map: M ? M.status : 'none', canvas: !!document.querySelector('#cMap canvas'), cars: cars.length, me: cars.filter(function (c) { return c.me; }).length, lead: cars.filter(function (c) { return c.lead; }).length,
        ahead: cars.filter(function (c) { return c.near === 'ahead'; }).map(function (c) { return c.num; }), behind: cars.filter(function (c) { return c.near === 'behind'; }).map(function (c) { return c.num; }),
        pit: cars.filter(function (c) { return c.pit; }).map(function (c) { return c.num; }), off: cars.filter(function (c) { return c.off; }).map(function (c) { return c.num; }),
        lapUp: cars.filter(function (c) { return c.lap === 1; }).map(function (c) { return c.num; }), lapDown: cars.filter(function (c) { return c.lap === -1; }).map(function (c) { return c.num; }),
        numbered: cars.filter(function (c) { return !!c.num; }).length, labels: cars.map(function (c) { return { id: c.id, num: c.num, pos: c.pos, me: !!c.me }; }),
        drawn: M ? M.drawn.map(function (d) { return { id: d.id, num: d.num, plain: !!d.plain, vis: d.vis, me: d.me, x: Math.round(d.x), y: Math.round(d.y), w: d.faceW, h: d.faceH, ring: d.ring || '', ringOut: !!d.ringOut, edge: d.edge || '', rank: d.rank }; }) : [],
        view: M ? M.view : null, w: $('cMap').getBoundingClientRect().width, h: $('cMap').getBoundingClientRect().height },
      D: { num: txt($('dNum')), numColor: col($('dNum')), numFs: parseFloat(getComputedStyle($('dNum')).fontSize), ref: txt($('dRef')), refShown: vis($('dRef')),
        deltaCls: $('dDelta').className, bestK: $('dBestK') ? txt($('dBestK')) : '', last: txt($('dLast')), lastColor: col($('dLast')), best: txt($('dBest')), bestColor: col($('dBest')),
        bar: vis($('dBar')), vis: vis($('zD')), op: getComputedStyle($('zD')).opacity,
        sec: [].slice.call(document.querySelectorAll('#dSec .sc:not(.clk)')).map(function (c) { return { l: txt(q(c, '.sl')), v: txt(q(c, '.sv')), vColor: col(q(c, '.sv')), last: txt(q(c, '.sp')), subColor: col(q(c, '.sp')) }; }),
        clk: txt(q($('dSec'), '.clk')) },
      rows: E,
      tok: { gold: tok('--gold'), gain: tok('--gain'), loss: tok('--loss'), amber: tok('--amber'), ink: tok('--ink'), ink2: tok('--ink-2'), ink3: tok('--ink-3'), purple: tok('--timing-purple'), green: tok('--timing-green'),
        cyan: tok('--cyan'), raise: (function () { var e = document.createElement('i'); e.style.background = 'var(--raise)'; document.body.appendChild(e); var c = getComputedStyle(e).backgroundColor; e.remove(); return c; })(),
        ahead: tok('--lap-ahead'), behind: tok('--lap-behind'), lpit: tok('--lap-pit'), chipInk: tok('--chip-ink'),
        chips: ['pit', 'out', 'tow', 'off', 'dc'].reduce(function (a, k) { var e = document.createElement('i'); e.style.background = 'var(--chip-' + k + ')'; document.body.appendChild(e); a[k.toUpperCase()] = getComputedStyle(e).backgroundColor; e.remove(); return a; }, {}) },
      req: window.__req.filter(function (u) { return !/^\/trackmap\?/.test(u); }).length, mapReq: window.__req.filter(function (u) { return /^\/trackmap\?/.test(u); }).length, set: window.data.set };
  };
})();
