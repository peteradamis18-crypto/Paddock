// keyart.js (W3-4): the ONE drawing of a Stream Deck key, shared by deck\render.html (the static key pictures build-deck.ps1
// packages) and deck-intro\plugin.html (the add-on's opener keys and its live screens). Before this there were six copied colour
// tables in the add-on and a different renderer (System.Drawing) for the deck pages, so the preview never looked like the deck.
// The key language (docs\rework\PLAN.md 4.6, Elgato's own guidance): a black key, one glyph at about 60 % of the key height,
// one label of at most 8 characters a line (2 lines at most) at 20 px or more on the 96 px key, the colour says the job:
//   gold  = the one thing he most likely wants now    green = starts something    red = ends something
//   grey  = settings                                   white = a plain key (black, white glyph)
// D6 (findings-pass-4 item 7): on a deck page green is only "starts a session" (MAIN's AI RACE, OFFICIAL, FRIENDS, RACE); an add-on screen's
// action key is its one gold primary (AI RACE's START), and keys that only show or play something (WATCH) or lock the PC (LOCK) are grey.
// Plain script (no module): it sets the global KEYART. Every colour of the deck lives here; plugin.html has no hex colour of its own.
'use strict';
var KEYART = (function () {
  var FONT = 'Bahnschrift, "Segoe UI", sans-serif';
  // D3 (deck.md 3.1): the type floor on a 96 px add-on tile: a word 20 px, a note 16 px (12-13 px notes were decoration, not information).
  // Text that does not fit at the floor is narrowed (fillText's maxWidth) instead of shrunk below it.
  var FLOOR_WORD = 20, FLOOR_NOTE = 16;

  // the colour tokens (C) - nothing else in the deck code names a colour
  var C = {
    black: '#000000', key: '#0b0b0b', tile: '#1b1b1b', dark: '#101010', grey: '#2a2a2a', edge: '#3a3a3a', sheet: '#262626',
    ink: '#f4f1ea', white: '#ffffff', muted: '#8d8a82', soft: '#a8a59d', faint: '#6d6a63', fainter: '#55524c', stone: '#8a867d',
    card: '#141414', goldTick: '#2a2208',
    gold: '#c9a24b', goldBright: '#e6c36a', goldDeep: '#8a6d17', goldDark: '#3a2f08', goldDarker: '#1e1904', goldInk: '#111111',
    green: '#1fbf5f', greenBright: '#4be38a', greenInk: '#03140a', greenNight: '#04150a', greenDot: '#2fe07a',
    red: '#c62f2f', redText: '#e0493f', redSoft: '#ff6b6b', redDot: '#ff4d4d',
    amber: '#d98b2b', amberInk: '#140b00', amberDot: '#ffb21e',
    // Bosch RaceCon functional anodized switchgear accents (dark matte #0E1014 keycap + 3 px lit bezel + tinted glyph)
    anodized: '#0e1014', pitOrange: '#e06c1f', audioBlue: '#2f7cf6', techCyan: '#3ccbea', mediaPurple: '#b36bff'
  };

  // Explicit 4-Zone Motorsport Bezel Discipline (pit, radio, sys, media, gold, red, none)
  var ZONES = {
    pit: C.pitOrange,
    radio: C.audioBlue,
    sys: C.techCyan,
    media: C.mediaPurple,
    gold: C.gold,
    red: C.red,
    none: null
  };

  // Backwards-compatibility fallback accent by glyph when no explicit zone/bezel is provided
  var ZONE_ACCENT = {
    pump: C.pitOrange, pump_plus: C.pitOrange, tire: C.pitOrange, wrench: C.pitOrange, clear: C.pitOrange, haptics: C.pitOrange, seat: C.pitOrange, bolt: C.pitOrange,
    voldown: C.audioBlue, volup: C.audioBlue, headset: C.audioBlue, sliders: C.audioBlue, mic: C.audioBlue, chat: C.audioBlue, music: C.audioBlue,
    chart: C.techCyan, eye: C.techCyan, snow: C.techCyan, gauge: C.techCyan, home: C.techCyan, watch: C.techCyan,
    thermo: C.techCyan, pitdelta: C.techCyan, shield: C.techCyan, doctor: C.techCyan, wheel: C.techCyan, garage: C.techCyan,
    film: C.mediaPurple, replay: C.mediaPurple, skip: C.mediaPurple, restart: C.mediaPurple, pause: C.mediaPurple, pin: C.mediaPurple, back: C.mediaPurple, camera: C.mediaPurple, rec: C.mediaPurple,
    bulb: C.gold, sun: C.gold, star: C.gold, palette: C.gold
  };

  // Cache explicit zone/bezel from window.DECK_LAYOUT so render.html (which passes label/glyph/role/show) gets exact layout zones
  var _layoutRef = null, _layoutZones = null;
  function layoutKeySig(label, glyph, role, show) {
    return (label || []).join('\n') + '|' + (glyph || '') + '|' + (role || '') + '|' + (show || '');
  }
  function resolveLayoutZone(spec) {
    if (typeof window === 'undefined' || !window.DECK_LAYOUT || !window.DECK_LAYOUT.pages) return undefined;
    if (_layoutRef !== window.DECK_LAYOUT) {
      _layoutRef = window.DECK_LAYOUT;
      _layoutZones = {};
      for (var p in _layoutRef.pages) {
        var ks = _layoutRef.pages[p];
        for (var i = 0; i < ks.length; i++) {
          var k = ks[i];
          if (k.bezel !== undefined || k.zone !== undefined) {
            _layoutZones[layoutKeySig(k.label, k.glyph, k.role, k.show)] = k.bezel !== undefined ? k.bezel : k.zone;
          }
        }
      }
    }
    var sig = layoutKeySig(spec.label, spec.glyph, spec.role, spec.show);
    return _layoutZones.hasOwnProperty(sig) ? _layoutZones[sig] : undefined;
  }

  // ONE table of looks for the add-on's screen keys: style name -> [fill, text]. (Was FCOLORS, OCOLORS, MCOLORS, RCOLORS, ACOLORS, SNDCOLORS.)
  // D3 (deck.md rule 8): a toggle shows its state by two cues. on = a filled key + a lit mark (top-right dot); off = a dark key with a thin
  // outline and soft words. sel (filled, no mark) stays the chosen one of a list.
  // D5 (findings-pass-3 item 13, PLAN 10): gold meant five things (selected, on, busy, the primary key, titles). Now selected and on are an
  // ink fill with black words, titles are ink, busy is amber, and gold is only the screen's ONE primary key (primary) and RACES' kept corner.
  // grey is --raise (C.grey #2a2a2a): settings, and EXIT.
  var STYLE = {
    sel: [C.ink, C.goldInk], go: [C.green, C.greenInk], stop: [C.red, C.white], amber: [C.amber, C.amberInk],
    primary: [C.gold, C.goldInk], primaryBright: [C.goldBright, C.goldInk], grey: [C.grey, C.ink], banner: [C.key, C.ink], label: [C.black, C.soft],
    on: [C.ink, C.goldInk], off: [C.key, C.soft], dim: [C.dark, C.fainter], stepOn: [C.ink, C.goldInk], stepOn2: [C.grey, C.ink],
    goBright: [C.greenBright, C.greenInk], strip: [C.key, C.ink], watch: [C.grey, C.ink], card: [C.key, C.ink], hint: [C.dark, C.muted],
    '': [C.tile, C.ink]
  };

  // a deck key's role -> [fill, glyph and label]
  var ROLE = {
    gold: [C.gold, C.goldInk], green: [C.green, C.greenInk], red: [C.red, C.white], grey: [C.grey, C.ink], white: [C.key, C.ink],
    amber: [C.amber, C.amberInk],   // D3: a softer end (SLEEP); never gold for a warning
    dead: [C.key, C.fainter]   // an opener key while irdash is not answering (Health), or a key the sim state makes impossible
  };
  var DOT = { ok: C.greenDot, warn: C.amberDot, bad: C.redDot, none: C.fainter };

  // ---------------- the glyphs: drawn in a 100 x 100 box around (0, 0), stroke 9 ----------------
  function P(g, pts, close) { g.beginPath(); g.moveTo(pts[0], pts[1]); for (var i = 2; i < pts.length; i += 2) g.lineTo(pts[i], pts[i + 1]); if (close) g.closePath(); }
  function S(g) { g.stroke(); }
  function F(g) { g.fill(); }
  function circle(g, x, y, r) { g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); }
  function speaker(g) { P(g, [-40, -14, -22, -14, 0, -34, 0, 34, -22, 14, -40, 14], true); F(g); }
  var GLYPHS = {
    home: function (g) { P(g, [-40, -2, 0, -38, 40, -2]); S(g); P(g, [-28, -12, -28, 36, 28, 36, 28, -12]); S(g); },
    play: function (g) { P(g, [-24, -36, -24, 36, 36, 0], true); F(g); },
    chip: function (g) { g.strokeRect(-26, -26, 52, 52); for (var i = -14; i <= 14; i += 14) { P(g, [i, -26, i, -40]); S(g); P(g, [i, 26, i, 40]); S(g); P(g, [-26, i, -40, i]); S(g); P(g, [26, i, 40, i]); S(g); } g.fillRect(-10, -10, 20, 20); },
    globe: function (g) { circle(g, 0, 0, 38); S(g); g.beginPath(); g.ellipse(0, 0, 16, 38, 0, 0, Math.PI * 2); S(g); P(g, [-38, 0, 38, 0]); S(g); },
    people: function (g) { circle(g, -16, -14, 13); S(g); circle(g, 18, -14, 13); S(g); g.beginPath(); g.arc(-16, 34, 24, Math.PI, 0); S(g); g.beginPath(); g.arc(18, 34, 24, Math.PI, 0); S(g); },
    lock: function (g) { g.beginPath(); g.arc(0, -10, 18, Math.PI, 0); S(g); P(g, [-18, -10, -18, 0]); S(g); P(g, [18, -10, 18, 0]); S(g); g.fillRect(-30, 0, 60, 40); },
    snow: function (g) { for (var a = 0; a < 3; a++) { var t = a * Math.PI / 3, c = Math.cos(t) * 40, s = Math.sin(t) * 40; P(g, [-c, -s, c, s]); S(g); } circle(g, 0, 0, 7); F(g); },
    more: function (g) { P(g, [-30, -30, 0, 0, -30, 30]); S(g); P(g, [6, -30, 36, 0, 6, 30]); S(g); },
    left: function (g) { P(g, [20, -34, -18, 0, 20, 34]); S(g); },
    exit: function (g) { P(g, [-6, -36, -36, -36, -36, 36, -6, 36]); S(g); P(g, [-14, 0, 30, 0]); S(g); P(g, [16, -16, 34, 0, 16, 16]); S(g); },
    restart: function (g) { g.beginPath(); g.arc(0, 4, 32, -Math.PI * 0.35, Math.PI * 1.45); S(g); P(g, [4, -44, 26, -28, 4, -14], true); F(g); },
    flag: function (g) { P(g, [-34, 40, -34, -40]); S(g); for (var r = 0; r < 3; r++) for (var q = 0; q < 4; q++) if ((r + q) % 2 === 0) g.fillRect(-30 + q * 16, -38 + r * 16, 16, 16); g.strokeRect(-30, -38, 64, 48); },
    skip: function (g) { P(g, [-30, -34, -30, 34, 18, 0], true); F(g); g.fillRect(22, -34, 12, 68); },   // SKIP: next session (play + bar, not REPLAY's two triangles)
    pause: function (g) { g.fillRect(-26, -34, 18, 68); g.fillRect(8, -34, 18, 68); },
    pin: function (g) { g.beginPath(); g.arc(0, -10, 24, Math.PI * 0.8, Math.PI * 2.2); g.lineTo(0, 40); g.closePath(); S(g); circle(g, 0, -10, 8); F(g); },
    back: function (g) { g.beginPath(); g.arc(4, 4, 26, -Math.PI / 2, Math.PI / 2); S(g); P(g, [4, -22, -30, -22]); S(g); P(g, [-16, -38, -32, -22, -16, -6]); S(g); P(g, [4, 30, -10, 30]); S(g); },
    pump: function (g) { g.strokeRect(-32, -36, 40, 74); g.fillRect(-24, -26, 24, 18); P(g, [8, -20, 24, -20, 24, 18, 34, 18, 34, -10]); S(g); },
    tire: function (g) { circle(g, 0, 0, 38); S(g); circle(g, 0, 0, 16); S(g); },
    wrench: function (g, fg, bg) { g.lineWidth = 16; P(g, [-30, 30, 4, -4]); S(g); circle(g, 14, -14, 24); F(g); g.save(); g.translate(14, -14); g.rotate(-Math.PI / 4); g.fillStyle = bg; g.fillRect(-9, -30, 18, 24); g.restore(); },
    garage: function (g) { P(g, [-40, -8, 0, -38, 40, -8]); S(g); P(g, [-30, -14, -30, 38]); S(g); P(g, [30, -14, 30, 38]); S(g); P(g, [-18, 2, 18, 2]); S(g); P(g, [-18, 18, 18, 18]); S(g); P(g, [-18, 34, 18, 34]); S(g); },
    clear: function (g) { circle(g, 0, 0, 36); S(g); P(g, [-25, 25, 25, -25]); S(g); },
    watch: function (g) { circle(g, 0, 6, 32); S(g); P(g, [0, -38, 0, -26]); S(g); P(g, [-10, -40, 10, -40]); S(g); P(g, [0, 6, 14, -8]); S(g); },
    replay: function (g) { P(g, [36, -30, 36, 30, 4, 0], true); F(g); P(g, [4, -30, 4, 30, -28, 0], true); F(g); g.fillRect(-38, -30, 9, 60); },
    voldown: function (g) { speaker(g); P(g, [14, 0, 40, 0]); S(g); },
    volup: function (g) { speaker(g); P(g, [14, 0, 40, 0]); S(g); P(g, [27, -13, 27, 13]); S(g); },
    headset: function (g) { g.beginPath(); g.arc(0, 6, 32, Math.PI, 0); S(g); g.fillRect(-40, 4, 16, 30); g.fillRect(24, 4, 16, 30); },
    mic: function (g) { g.beginPath(); g.arc(0, -12, 17, Math.PI, 0); g.lineTo(17, 6); g.arc(0, 6, 17, 0, Math.PI); g.closePath(); F(g); g.beginPath(); g.arc(0, 4, 29, 0, Math.PI); S(g); P(g, [0, 33, 0, 42]); S(g); P(g, [-16, 42, 16, 42]); S(g); },
    sliders: function (g) { var xs = [-26, 0, 26], ys = [10, -16, 4]; for (var i = 0; i < 3; i++) { P(g, [xs[i], -38, xs[i], 38]); S(g); g.fillRect(xs[i] - 11, ys[i] - 7, 22, 14); } },
    eye: function (g) { g.beginPath(); g.moveTo(-42, 0); g.quadraticCurveTo(0, -40, 42, 0); g.quadraticCurveTo(0, 40, -42, 0); g.closePath(); S(g); circle(g, 0, 0, 12); F(g); },
    film: function (g) { g.strokeRect(-36, -28, 72, 56); for (var x = -28; x <= 24; x += 13) { g.fillRect(x, -24, 6, 7); g.fillRect(x, 17, 6, 7); } P(g, [-6, -10, -6, 10, 12, 0], true); F(g); },
    chart: function (g) { P(g, [-38, -38, -38, 38, 38, 38]); S(g); g.fillRect(-26, 6, 12, 24); g.fillRect(-6, -14, 12, 44); g.fillRect(14, -30, 12, 60); },
    gauge: function (g) { g.beginPath(); g.arc(0, 14, 38, Math.PI, 0); S(g); P(g, [0, 14, 22, -10]); S(g); circle(g, 0, 14, 7); F(g); },
    chat: function (g) { g.strokeRect(-38, -30, 76, 48); P(g, [-14, 18, -26, 38, 4, 18], true); F(g); for (var dx = -18; dx <= 18; dx += 18) { circle(g, dx, -6, 5); F(g); } },
    down: function (g) { P(g, [0, 38, -30, 0, 30, 0], true); F(g); P(g, [0, 0, 0, -38]); S(g); },
    up: function (g) { P(g, [0, -38, -30, 0, 30, 0], true); F(g); P(g, [0, 0, 0, 38]); S(g); },
    menu: function (g) { P(g, [-34, -26, 34, -26]); S(g); P(g, [-34, 0, 34, 0]); S(g); P(g, [-34, 26, 34, 26]); S(g); },
    power: function (g) { g.beginPath(); g.arc(0, 4, 32, -Math.PI * 0.3, Math.PI * 1.3); S(g); P(g, [0, -40, 0, -6]); S(g); },
    door: function (g, fg, bg) { P(g, [-30, 40, -30, -40, 22, -40, 22, 40]); S(g); P(g, [-30, -40, 2, -30, 2, 46, -30, 40], true); F(g); g.fillStyle = bg; circle(g, -6, 6, 5); F(g); g.fillStyle = fg; P(g, [-44, 40, 36, 40]); S(g); },
    child: function (g) { circle(g, 0, -28, 12); F(g); P(g, [0, -14, 0, 14]); S(g); P(g, [-22, -6, 0, -2, 22, -6]); S(g); P(g, [0, 14, -14, 40]); S(g); P(g, [0, 14, 14, 40]); S(g); },
    moon: function (g, fg, bg) { circle(g, 0, 0, 34); F(g); g.fillStyle = bg; circle(g, 18, -14, 30); F(g); g.fillStyle = fg; },
    shield: function (g) { P(g, [0, -38, 32, -24, 28, 10, 0, 40, -28, 10, -32, -24], true); S(g); P(g, [0, -16, 0, 8]); S(g); circle(g, 0, 22, 5); F(g); },
    thermo: function (g) { P(g, [0, -36, 0, 12]); S(g); g.lineWidth = 14; P(g, [0, -28, 0, 12]); S(g); g.lineWidth = 9; circle(g, 0, 22, 16); F(g); },
    pitdelta: function (g) { circle(g, 0, 4, 30); S(g); P(g, [0, -36, 0, -26]); S(g); P(g, [-14, -36, 14, -36]); S(g); P(g, [-10, 12, 0, -12, 10, 12]); S(g); },
    rec: function (g) { circle(g, 0, 0, 34); S(g); circle(g, 0, 0, 18); F(g); },
    bulb: function (g) { g.beginPath(); g.arc(0, -10, 24, Math.PI * 0.78, Math.PI * 2.22); S(g); P(g, [-12, 12, -12, 24, 12, 24, 12, 12]); S(g); P(g, [-10, 34, 10, 34]); S(g); },
    seat: function (g) { P(g, [-22, -34, -10, 12, 28, 12]); S(g); P(g, [-10, 12, -20, 36]); S(g); P(g, [18, 12, 26, 36]); S(g); },
    bolt: function (g) { P(g, [8, -38, -22, 4, 2, 4, -8, 38, 22, -4, -2, -4], true); F(g); },
    camera: function (g) { g.strokeRect(-38, -22, 54, 44); P(g, [16, -10, 38, -24, 38, 24, 16, 10], true); F(g); circle(g, -11, 0, 10); F(g); },
    star: function (g) { var pts = []; for (var i = 0; i < 10; i++) { var r = i % 2 === 0 ? 38 : 16, a = -Math.PI / 2 + i * Math.PI / 5; pts.push(Math.cos(a) * r, Math.sin(a) * r); } P(g, pts, true); F(g); },
    music: function (g) { P(g, [-12, 24, -12, -28, 28, -36, 28, 16]); S(g); circle(g, -20, 24, 11); F(g); circle(g, 20, 16, 11); F(g); },
    palette: function (g) { circle(g, 0, 0, 34); S(g); circle(g, -14, -10, 6); F(g); circle(g, 4, -16, 6); F(g); circle(g, 16, -2, 6); F(g); circle(g, -8, 14, 7); F(g); },
    doctor: function (g) { P(g, [0, -38, 32, -24, 28, 10, 0, 40, -28, 10, -32, -24], true); S(g); g.lineWidth = 7; P(g, [-20, 2, -10, 2, -4, -14, 4, 16, 10, 2, 20, 2]); S(g); },
    wheel: function (g, fg, bg) { g.beginPath(); g.arc(-13, 0, 27, Math.PI * 0.5, Math.PI * 1.5); g.lineTo(13, -27); g.arc(13, 0, 27, -Math.PI * 0.5, Math.PI * 0.5); g.closePath(); S(g); P(g, [-38, 0, -12, 0]); S(g); P(g, [12, 0, 38, 0]); S(g); P(g, [0, 10, 0, 27]); S(g); g.fillRect(-13, -11, 26, 20); g.fillStyle = bg; g.fillRect(-7, -6, 14, 8); g.fillStyle = fg; },
    pump_plus: function (g) { g.strokeRect(-36, -30, 36, 68); g.fillRect(-29, -21, 22, 16); P(g, [0, 2, 14, 2, 14, 28, 24, 28, 24, 10]); S(g); g.lineWidth = 8; P(g, [11, -22, 37, -22]); S(g); P(g, [24, -35, 24, -9]); S(g); },
    haptics: function (g) { P(g, [0, -34, -8, -18, 0, 16, 30, 16, 36, 8]); S(g); P(g, [0, 28, 28, 28]); S(g); g.lineWidth = 7; g.beginPath(); g.arc(4, -6, 26, Math.PI * 0.78, Math.PI * 1.28); S(g); g.beginPath(); g.arc(4, -6, 40, Math.PI * 0.80, Math.PI * 1.26); S(g); },
    lock_shield: function (g, fg, bg) { P(g, [0, -38, 34, -24, 30, 10, 0, 40, -30, 10, -34, -24], true); S(g); g.lineWidth = 6; g.beginPath(); g.arc(0, -8, 10, Math.PI, 0); S(g); P(g, [-10, -8, -10, -1]); S(g); P(g, [10, -8, 10, -1]); S(g); g.fillRect(-16, -1, 32, 22); g.fillStyle = bg; circle(g, 0, 9, 4); F(g); g.fillStyle = fg; },
    sun: function (g) { circle(g, 0, 0, 16); F(g); g.lineWidth = 7; for (var a = 0; a < 8; a++) { var t = a * Math.PI / 4; P(g, [Math.cos(t) * 25, Math.sin(t) * 25, Math.cos(t) * 37, Math.sin(t) * 37]); S(g); } }
  };
  GLYPHS['pump-plus'] = GLYPHS.pump_plus;
  GLYPHS['lock-shield'] = GLYPHS.lock_shield;
  function glyphNames() { return Object.keys(GLYPHS); }
  function drawGlyph(g, name, cx, cy, size, fg, bg) {
    var f = GLYPHS[name]; if (!f) return false;
    g.save(); g.translate(cx, cy); g.scale(size / 100, size / 100);
    g.strokeStyle = fg; g.fillStyle = fg; g.lineWidth = 9; g.lineCap = 'round'; g.lineJoin = 'round';
    f(g, fg, bg); g.restore(); return true;
  }

  // the font, condensed when the browser can (Bahnschrift has a width axis)
  function font(g, weight, px) { g.font = weight + ' ' + px + 'px ' + FONT; try { g.fontStretch = 'condensed'; } catch (e) { } }

  // ---------------- one deck key: spec = { label: [line1, line2?], glyph, role, dot, note, noteColor, pressed, inset } ----------------
  // x, y, s: where and how big (144 for a deck picture, 96 for a key of an add-on screen). Returns what it drew (the label size, for the test).
  function drawKey(g, x, y, s, spec) {
    var k = s / 144, inset = (spec.inset || 0), role = ROLE[spec.role] || ROLE.white;
    var bg = role[0], fg = role[1];
    var isSolid = (spec.role === 'gold' || spec.role === 'green' || spec.role === 'red' || spec.role === 'amber');
    var accent = null;
    if (!spec.pressed && !isSolid) {
      if (spec.bezel) {
        accent = ZONES.hasOwnProperty(spec.bezel) ? ZONES[spec.bezel] : (C[spec.bezel] || spec.bezel);
      } else if (spec.zone !== undefined && spec.zone !== null) {
        accent = ZONES.hasOwnProperty(spec.zone) ? ZONES[spec.zone] : (C[spec.zone] || null);
      } else {
        var lz = resolveLayoutZone(spec);
        if (lz !== undefined) {
          accent = ZONES.hasOwnProperty(lz) ? ZONES[lz] : (C[lz] || null);
        } else if ((spec.role === 'white' || spec.role === 'grey' || !ROLE[spec.role]) && spec.glyph && ZONE_ACCENT[spec.glyph]) {
          accent = ZONE_ACCENT[spec.glyph];
        }
      }
      // Consistent machined anodized fill across all dark keys (fixes grey role override mismatch)
      bg = C.anodized;
    }
    if (spec.pressed) { bg = C.white; fg = C.black; }
    g.save();
    g.fillStyle = C.black; g.fillRect(x, y, s, s);
    var bx = x + inset, by = y + inset, bw = s - 2 * inset, bh = s - 2 * inset;
    g.fillStyle = bg; g.fillRect(bx, by, bw, bh);
    // machined motorsport switchgear bevel: subtle vertical anodized sheen + lit 3 px Bosch RaceCon zone bezel
    if (!spec.pressed && bg !== C.black) {
      var grad = g.createLinearGradient(bx, by, bx, by + bh);
      grad.addColorStop(0, 'rgba(255,255,255,0.09)');
      grad.addColorStop(0.45, 'rgba(255,255,255,0.00)');
      grad.addColorStop(1, 'rgba(0,0,0,0.22)');
      g.fillStyle = grad; g.fillRect(bx, by, bw, bh);
      if (accent) {
        var rim = Math.max(2, Math.round(3 * k));
        g.strokeStyle = accent;
        g.lineWidth = rim;
        g.strokeRect(bx + rim / 2, by + rim / 2, bw - rim, bh - rim);
        // subtle top accent glow bar
        g.fillStyle = accent;
        g.fillRect(bx + rim, by + rim, bw - rim * 2, Math.max(2, Math.round(3 * k)));
      } else {
        g.strokeStyle = isSolid ? 'rgba(0,0,0,0.4)' : C.edge;
        g.lineWidth = Math.max(1, Math.round(1.5 * k));
        g.strokeRect(bx + 0.75, by + 0.75, bw - 1.5, bh - 1.5);
      }
    }
    // show: 'glyph' / 'label' = one half of a key two cells wide (QUIT TO MENU): the picture on one key, the words on the other
    var lines = spec.show === 'glyph' ? [] : (spec.label || []).filter(function (l) { return l; }).slice(0, 2), note = spec.note ? String(spec.note) : '';
    var glyph = spec.show === 'label' ? '' : spec.glyph;
    var n = lines.length + (note ? 1 : 0), two = n >= 2;
    // one line: 30 px words and the glyph at 60 % of the key; two lines: 2 x 26 px with tighter margins, the glyph still at 50 % or more
    var pad = (two ? 5 : 10) * k, gap = (two ? 2 : 5) * k;
    var px = (two ? 26 : 30) * k, lh = px * 1.06, notePx = 24 * k;   // W30-B: 24 px on the 144 picture is 16 px on a key shown at 96 (the floor; 20 px showed as 13)
    if (!glyph && n > 0) { px = (two ? 34 : 38) * k; lh = px * 1.08; }   // words only: bigger
    var textH = lines.length * lh + (note ? notePx * 1.1 : 0);
    var gh = n === 0 ? 0.6 * s : s - 2 * pad - gap - textH;
    var hpad = (accent ? 18 : 12) * k;
    var drew = { labelPx: [], notePx: [], fits: true, glyph: false, glyphPct: 0 };
    // D7 (findings-pass-5 item 6): a countdown face (the OFFICIAL key): the word small on top, the number big, the unit small under it
    // ("14" over "MIN"; "4:55" alone). Same form as HOME's hero (Fmt.left). A glyph, when given, stays out of the way (the key says QUIT instead).
    if (spec.count && spec.count.main) {
      var cw = String(lines[0] || '').toUpperCase(), cm = String(spec.count.main), cu = spec.count.unit ? String(spec.count.unit).toUpperCase() : '';
      var cmax = s - 2 * inset - hpad, cpx = (cu ? 66 : 56) * k;
      g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillStyle = fg;
      font(g, '600', 24 * k); g.fillText(cw, x + s / 2, y + 26 * k, cmax); drew.labelPx.push(24); drew.notePx.push(24);
      do { font(g, '700', cpx); cpx -= 2 * k; } while (g.measureText(cm).width > cmax && cpx > 30 * k);
      g.fillText(cm, x + s / 2, y + s * (cu ? 0.53 : 0.6), cmax);
      if (cu) { font(g, '600', 24 * k); g.fillText(cu, x + s / 2, y + s - 24 * k, cmax); drew.notePx.push(24); }
      drew.countPx = Math.round((cpx + 2 * k) * 144 / s);
      if (spec.dot) { g.fillStyle = DOT[spec.dot] || DOT.none; circle(g, x + s - 20 * k, y + 20 * k, 10 * k); g.fill(); }
      g.restore();
      return drew;
    }
    if (glyph) { var gs = n === 0 ? gh : gh; var gfg = spec.role === 'dead' ? fg : (accent || fg); drew.glyph = drawGlyph(g, glyph, x + s / 2, y + (n === 0 ? s / 2 : pad + gh / 2), gs, gfg, bg); drew.glyphPct = Math.round(gs / s * 100); }
    g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillStyle = fg;
    var ty = n === 0 ? 0 : (glyph ? y + pad + gh + gap : y + (s - textH) / 2);
    var maxW = s - 2 * inset - hpad;
    for (var i = 0; i < lines.length; i++) {
      var t = String(lines[i]).toUpperCase();
      font(g, '600', px); if (g.measureText(t).width > maxW) drew.fits = false;   // never smaller than 20 px on the key: layout.json keeps labels to 8 characters
      g.fillText(t, x + s / 2, ty + lh / 2, maxW); ty += lh; drew.labelPx.push(Math.round(px * 144 / s * 10) / 10);   // px on the 144 px picture (the size keys are made at)
    }
    if (note) {
      font(g, '400', notePx); g.fillStyle = spec.noteColor ? (C[spec.noteColor] || spec.noteColor) : (fg === C.ink ? C.soft : fg);   // D5: a plain note is ink-2, never gold
      g.fillText(note.toUpperCase(), x + s / 2, ty + notePx * 0.55, maxW); drew.notePx.push(Math.round(notePx * 144 / s * 10) / 10);
    }
    if (spec.dot) { g.fillStyle = DOT[spec.dot] || DOT.none; circle(g, x + s - 20 * k, y + 20 * k, 10 * k); g.fill(); }
    g.restore();
    return drew;
  }
  // a key as a PNG data URL (canvas made here)
  function keyPng(spec, s) {
    var c = document.createElement('canvas'); c.width = c.height = s || 144;
    drawKey(c.getContext('2d'), 0, 0, s || 144, spec);
    return c.toDataURL('image/png');
  }

  // ---------------- a tile of an add-on screen (a region of one or more keys; was Screen.drawCanvas) ----------------
  function textLines(x, text, maxW) {
    var words = text.split(' '), out = [], cur = '';
    for (var i = 0; i < words.length; i++) { var w = words[i], t = cur ? cur + ' ' + w : w; if (cur && x.measureText(t).width > maxW) { out.push(cur); cur = w; } else cur = t; }
    if (cur) out.push(cur);
    return out.length ? out : [''];
  }
  // Words on a tile of several keys: the picture of each key is cut out of one sheet and the bezel hides the gap between keys, so a word
  // drawn across a gap loses letters ("NA|ME"). The text is split into short runs, one run per key, each centred in its own key (W1-5).
  function splitRuns(text, n, maxc) {
    var words = String(text == null ? '' : text).replace(/\s*·\s*/g, ' ').trim().split(/\s+/).filter(Boolean);
    if (!words.length) return [];
    for (var m = maxc || 9; ; m++) {
      var out = [], cur = '';
      for (var i = 0; i < words.length; i++) { var w = words[i]; if (cur && (cur + ' ' + w).length > m) { out.push(cur); cur = w; } else cur = cur ? cur + ' ' + w : w; }
      out.push(cur);
      if (out.length <= n || m > 40) { out.length = Math.min(out.length, n); return out; }
    }
  }
  // a paint hook for a tile w x h keys (pitch = one key with its gap): parts = { main: [one run per key], sub: [...] }, centred as a group
  function span(parts, w, h, size, pitch) {
    return function (g, px, py, pw, ph, bg, fg) {
      var cell = pitch - 6, rowMain = h < 3 ? 0 : 1;
      var row = function (arr, rw, weight, sz, alpha, dy) {
        var off = Math.floor((w - arr.length) / 2);
        g.globalAlpha = alpha; g.fillStyle = fg; g.textAlign = 'center'; g.textBaseline = 'middle';
        arr.forEach(function (t, i) {
          // D3: never under the floor (FLOOR_WORD 20 px for a word, FLOOR_NOTE 16 px for a note); a word still too wide is narrowed, not shrunk
          var s = sz, floor = weight === '400' ? FLOOR_NOTE : Math.min(sz, FLOOR_WORD); do { g.font = weight + ' ' + s + 'px ' + FONT; s--; } while (g.measureText(t).width > cell - 12 && s > floor);
          g.fillText(t, px + (off + i) * pitch + cell / 2, py + rw * pitch + cell / 2 + dy, cell - 8);
        });
        g.globalAlpha = 1;
      };
      var sub = parts.sub || [];
      if (h === 1) { row(parts.main, 0, '600', Math.min(size || 24, 24), 1, sub.length ? -12 : 0); if (sub.length) row(sub, 0, '400', FLOOR_NOTE, .85, 16); }
      else { row(parts.main, rowMain, '600', Math.min(size || 28, 28), 1, 0); if (sub.length) row(sub, rowMain + 1, '400', 18, .85, 0); }
    };
  }

  // r = { c, r, w, h, text, sub, style, wrap, single, size, strip, paint, key }; px..ph = its rectangle on the screen's canvas
  function drawRegion(x, r, px, py, pw, ph, pressed) {
    var col = STYLE[r.style] || STYLE[''], bg = col[0], fg = col[1];
    if (pressed) { bg = C.white; fg = C.black; }
    x.fillStyle = bg; x.fillRect(px, py, pw, ph);
    if (r.style === 'label') { x.fillStyle = C.edge; x.fillRect(px, py + ph - 4, pw, 2); }   // D5: a title's rule in grey, not gold
    if (r.strip) { x.fillStyle = r.strip; x.fillRect(px, py, 6, ph); }
    // D3: the toggle look's second cue: a lit dot top-right when ON, a thin outline when OFF (deck.md rule 8; colour is never the only cue)
    if (r.style === 'on' && !pressed) { x.fillStyle = C.goldInk; circle(x, px + pw - 12, py + 12, 6); x.fill(); }
    if (r.style === 'off' && !pressed) { x.strokeStyle = C.edge; x.lineWidth = 2; x.strokeRect(px + 1, py + 1, pw - 2, ph - 2); }
    if (r.paint) { r.paint(x, px, py, pw, ph, bg, fg); return; }                   // the screen draws this one itself
    if (r.w > 1) {
      // several keys wide: one run of words per key, never across a gap (W3-4: every screen, not only RACES)
      var mt = String(r.text == null ? '' : r.text).toUpperCase(), st = r.sub ? String(r.sub) : '', pitch = (pw + 6) / r.w;
      var mr = splitRuns(mt, r.w, 7), sr = st && r.h === 1 && r.w - mr.length >= 1 ? splitRuns(st, r.w - mr.length, 6) : null;
      if (sr && sr.length && sr.every(function (t) { return t.length <= 10; })) {   // only when every small run still fits one key
        // one row of keys: the big words first, then the small ones in the keys after them, so it reads left to right
        var all = mr.concat(sr), off = Math.floor((r.w - all.length) / 2), cell = pitch - 6;
        x.textAlign = 'center'; x.textBaseline = 'middle'; x.fillStyle = fg;
        all.forEach(function (t, i) {
          var small = i >= mr.length, s = small ? FLOOR_NOTE : Math.min(r.size || 24, 24), floor = small ? FLOOR_NOTE : Math.min(s, FLOOR_WORD);
          do { x.font = (small ? '400 ' : '600 ') + s + 'px ' + FONT; s--; } while (x.measureText(t).width > cell - 12 && s > floor);
          x.globalAlpha = small ? .85 : 1; x.fillText(t, px + (off + i) * pitch + cell / 2, py + cell / 2, cell - 8);
        });
        x.globalAlpha = 1;
        return;
      }
      span({ main: mr, sub: splitRuns(st, r.w, 6) }, r.w, r.h, r.size, pitch)(x, px, py, pw, ph, bg, fg);
      return;
    }
    x.fillStyle = fg; x.textAlign = 'center'; x.textBaseline = 'middle';
    var big = r.w * r.h > 1, cx = px + pw / 2, cy = py + ph / 2, main = String(r.text == null ? '' : r.text).toUpperCase(), sub = r.sub ? String(r.sub) : '';
    var lh, sh, y, i, lines, subLines;
    if (r.wrap) {
      // text over up to r.wrap lines (long car and track names), the small line under it
      // D3: shrinks to the floor (20 px words, 16 px notes) and no further; lines past the limit join the last line, which is narrowed
      var size = Math.max(r.size || (big ? 22 : 20), FLOOR_WORD), keep = function (a, n) { return a.length <= n ? a : a.slice(0, n - 1).concat([a.slice(n - 1).join(' ')]); };
      for (;;) { x.font = '600 ' + size + 'px ' + FONT; lines = r.single ? [main] : textLines(x, main, pw - 12); if ((lines.length <= r.wrap && lines.every(function (l) { return x.measureText(l).width <= pw - 8; })) || size <= FLOOR_WORD) break; size--; }
      lines = keep(lines, r.wrap);
      var subSize = big ? 18 : FLOOR_NOTE; subLines = [];
      if (sub) for (;;) { x.font = '400 ' + subSize + 'px ' + FONT; subLines = r.single ? [sub] : textLines(x, sub, pw - 8); if ((subLines.length <= 2 && subLines.every(function (l) { return x.measureText(l).width <= pw - 6; })) || subSize <= FLOOR_NOTE) break; subSize--; }
      subLines = keep(subLines, lines.length > 1 ? 1 : 2);   // two lines of words leave room for one line of note
      lh = size * 1.12; sh = subSize * 1.15;
      var total = lines.length * lh + (sub ? 4 + subLines.length * sh : 0);
      y = cy - total / 2 + lh / 2;
      x.font = '600 ' + size + 'px ' + FONT;
      for (i = 0; i < lines.length; i++) { x.fillText(lines[i], cx, y, pw - 8); y += lh; }
      if (sub) { x.globalAlpha = .85; x.font = '400 ' + subSize + 'px ' + FONT; y += 4 - lh / 2 + sh / 2; for (i = 0; i < subLines.length; i++) { x.fillText(subLines[i], cx, y, pw - 6); y += sh; } x.globalAlpha = 1; }
    } else {
      var fit = function (text, sz, weight, maxW, floor) { var s2 = sz; do { x.font = weight + ' ' + s2 + 'px ' + FONT; s2--; } while (x.measureText(text).width > maxW && s2 > floor); };
      fit(main, r.size || (big ? 30 : 20), '600', pw - 10, Math.min(r.size || FLOOR_WORD, FLOOR_WORD));
      x.fillText(main, cx, sub ? cy - (big ? 14 : 11) : cy, pw - 8);
      if (sub) { x.globalAlpha = .85; fit(sub, big ? 18 : FLOOR_NOTE, '400', pw - 8, FLOOR_NOTE); x.fillText(sub, cx, cy + (big ? 20 : 16), pw - 6); x.globalAlpha = 1; }
    }
  }

  // ---------------- the layout contract (deck\layout.json, loaded as window.DECK_LAYOUT by layout.js) ----------------
  // the deck key that opens an add-on screen: its spec, found by the screen's name (and its "what" for CONFIRM)
  function openerSpec(layout, name, what) {
    if (!layout || !layout.pages) return null;
    for (var p in layout.pages) {
      var ks = layout.pages[p];
      for (var i = 0; i < ks.length; i++) {
        var a = ks[i].action || {};
        if ((a.screen === name || a.plugin === name) && (!what || !a.what || a.what === what)) {
          var sp = { label: ks[i].label, glyph: ks[i].glyph, role: ks[i].role };
          if (ks[i].zone !== undefined) sp.zone = ks[i].zone;
          if (ks[i].bezel !== undefined) sp.bezel = ks[i].bezel;
          return sp;
        }
      }
    }
    return null;
  }
  function exitAt(layout) { var e = layout && layout.exitAt; return e && e.length === 2 ? [e[0], e[1]] : [7, 3]; }
  // the EXIT key of every add-on screen: same place, same grey, same word (one spec, so render.html draws it byte for byte the same).
  // D5 (findings-pass-3 item 10): EXIT was the red of SHUT DOWN, GET OUT and YES; going back ends nothing, so it is grey (--raise, ink).
  var EXIT = { label: ['EXIT'], glyph: 'exit', role: 'grey', inset: 3 };
  // the only keys that may be red on the deck (red ends something): SHUT DOWN, GET OUT and QUIT TO MENU on the pages, YES on CONFIRM
  var RED_KEYS = ['SHUT DOWN', 'GET OUT', 'EXIT CAR', 'QUIT TO MENU', 'YES'];

  return { FONT: FONT, C: C, ZONES: ZONES, STYLE: STYLE, ROLE: ROLE, DOT: DOT, GLYPHS: GLYPHS, glyphNames: glyphNames, drawGlyph: drawGlyph, drawKey: drawKey, keyPng: keyPng,
           drawRegion: drawRegion, textLines: textLines, splitRuns: splitRuns, span: span, openerSpec: openerSpec, exitAt: exitAt, EXIT: EXIT, RED_KEYS: RED_KEYS };
})();
