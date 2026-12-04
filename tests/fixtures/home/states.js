// HOME's states for tests\home-test.ps1: each one changes a fresh copy of the fixtures (official, library, home, state, online),
// the pretend clock (window.__now) and what HOME remembers in sessionStorage (as the page would after a reload).
// /official is made by irdash's own code (official-unit homefx, 14 Nov 12:30 UTC): his series are the Porsche Cup (14:00) and the GR Cup
// (14:15); the Mazda Cup (13:10) is a car he has driven but not his series and must never show.
const seedMem = o => { try { sessionStorage.setItem('paddock.home', JSON.stringify(Object.assign({ seen: true, driving: false, driveEnd: 0, newestId: '', newestAt: 0, sessionOn: false, sessionSince: 0 }, o))); } catch (e) { } };
const nextT = fx => Date.parse(fx.official.next.t);
// H1: press DRIVE (his last car), MY DRIVE says it is chosen, then the given phases arrive on the state push 150 ms apart
window.__drive = phases => setTimeout(async () => {
  const st = window.data.state, ch = { has: true, car: 'Toyota GR86', track: 'Road Atlanta' }, pick = st.mydrive && st.mydrive.pick;
  st.mydrive = { choice: ch, busy: '', phase: '', msg: '', pick: pick };
  document.querySelector('#page .rig .one').click();
  for (const p of phases) {
    await new Promise(r => setTimeout(r, 150));
    st.mydrive = { choice: ch, busy: p === 'failed' ? '' : 'start', phase: p, msg: p === 'failed' ? 'The session did not load' : '', pick: pick };
    window.__emit('state', st, { mydrive: true });
  }
}, 700);
window.__setups = {
  'rig-off': fx => { fx.state.health.apps.find(a => a.id === 'ui').state = 'off'; },
  'rig-on-idle': fx => { },
  // W9-B: the pick's PB · OPT · FIND under the gold button (live /mydrive gain numbers), and the newest race started from the back (FROM P19)
  'gain-from': fx => { fx.state.mydrive.gain = { id: 'r1', car: 'Toyota GR86', carShort: 'GR86', track: 'Road Atlanta', trackShort: 'Road Atlanta', layout: '', chosen: true, pb: 128.346, theoretical: 127.498, gap: 0.848 };
    fx.library.races[0].start = fx.library.races[0].field; },
  // W8-E: the AI weekend he quit 20 minutes ago (irdash's mydrive.ai) makes pick() say AGAIN; W8-P's line under it reads the pick and /ailevel
  'ai-again': fx => { Object.assign(fx.state.mydrive.pick, { mode: 'aiagain', car: 'Toyota GR86', track: 'Lime Rock Park', cars: 12, laps: 15 }); fx.ailevel = { ready: true, mode: 'adaptive', level: 'low', min: 25, max: 50 };
    fx.state.mydrive.again = { ok: true, car: 'Toyota GR86', track: 'Lime Rock Park', trackShort: 'Lime Rock', at: Date.now() - 20 * 60000 }; },
  // W10-D pictures: home-rest (five drives, OFFICIAL over series and track with the big number counting) and home-again (AGAIN, three drives)
  'rest': fx => { window.__now = nextT(fx) - 7 * 60000; },
  'again': fx => { window.__setups['ai-again'](fx); },
  'race-soon': fx => { window.__now = nextT(fx) - 754000; },            // the Porsche Cup starts in 12:34: the ring
  'session-garage': fx => {                             // a GR Cup session loaded at 14:00, he is in the garage at 14:05: NOW and DRIVE
    window.__now = Date.parse('2026-11-14T14:05:00Z');
    fx.state.rig.sessionOn = true; fx.state.rig.simRunning = true;
    fx.state.health.apps.find(a => a.id === 'sim').state = 'live';
    fx.state.session = { ver: 3, WeekendInfo: { TrackName: 'roadatlanta full', TrackDisplayName: 'Road Atlanta', EventType: 'Race' },
      DriverInfo: { DriverCarIdx: '4', Drivers: [{ CarIdx: '0', UserName: 'Pace Car', CarScreenName: 'Safety Car' }, { CarIdx: '4', UserName: 'Peter', CarScreenName: 'Toyota GR86' }] } };
    seedMem({ sessionOn: true, sessionSince: Date.parse('2026-11-14T14:00:00Z') });
  },
  'offline': fx => { fx.online = false; },
  'kids': fx => { fx.state.kids = { on: true, text: 'KIDS MODE - keyboard and deck locked - to unlock press KIDS, then HOME' }; },
  'after-drive': fx => {                                // a race that ended five minutes ago and has just reached the library: P3 from P9
    seedMem({ newestId: fx.library.races[0].id, driveEnd: window.__now - 300000 });
    fx.library.races.unshift({ id: '20261114-1200-road-atlanta', track: 'Road Atlanta', config: 'Full Course', car: 'Toyota GR86', type: 'Race', isRace: true,
      startMs: window.__now - 1800000, sec: 1500, laps: 12, counted: 11, best: 93.512, bestLap: 8, mb: 1100, kept: true, start: 9, finish: 3, field: 19,
      inc: 2, pb: 93.012, pbNew: false, ir: 18, thumb: false, state: { kind: 'none' }, markers: [] });
  },
  'after-race-pb': fx => {                              // H1: a race that set a new PB: P4 of 22 from P2 (-2), clean, no iRating (an AI race)
    seedMem({ newestId: fx.library.races[0].id, driveEnd: window.__now - 300000 });
    fx.library.races.unshift({ id: '20261114-1200-pb', track: 'Road Atlanta', config: 'Full Course', car: 'Toyota GR86', type: 'Race', isRace: true,
      startMs: window.__now - 1800000, sec: 1500, laps: 12, counted: 11, best: 92.875, bestLap: 9, mb: 1100, kept: false, start: 2, finish: 4, field: 22,
      inc: 0, pb: 92.875, pbNew: true, ir: null, thumb: false, state: { kind: 'none' }, markers: [] });
  },
  'after-race-noresult': fx => {                        // H1: a race whose result is not known yet (no place, no incidents kept)
    seedMem({ newestId: fx.library.races[0].id, driveEnd: window.__now - 300000 });
    fx.library.races.unshift({ id: '20261114-1200-nores', track: 'Road Atlanta', config: 'Full Course', car: 'Toyota GR86', type: 'Race', isRace: true,
      startMs: window.__now - 1800000, sec: 1500, laps: 12, counted: 11, best: 93.9, bestLap: 9, mb: 1100, kept: false, start: 0, finish: 0, field: 0,
      inc: null, pb: 93.012, pbNew: false, ir: null, thumb: false, state: { kind: 'none' }, markers: [] });
  },
  'after-practice': fx => {
    seedMem({ newestId: fx.library.races[0].id, driveEnd: window.__now - 300000 });
    fx.library.races.unshift({ id: '20261114-1200-practice', track: 'Road Atlanta', config: 'Full Course', car: 'Toyota GR86', type: 'Practice', isRace: false,
      startMs: window.__now - 1800000, sec: 1500, laps: 14, counted: 12, best: 93.8, bestLap: 8, mb: 900, kept: false, start: 0, finish: 0, field: 0,
      inc: 1, pb: 93.012, pbNew: false, ir: null, thumb: false, state: { kind: 'none' }, markers: [] });
  },
  'pb-here': fx => {                                    // H1: his PB in the next race's car at its track ("your best here")
    const n = fx.official.next;
    fx.home.pbs = [{ track: 'Lime Rock Park', config: '', car: n.car, best: 55.5 }, { track: n.track, config: n.layout || '', car: 'Mazda MX-5 Cup', best: 80.1 },
      { track: n.track, config: n.layout || '', car: n.car, best: 101.234 }];
  },
  // H1 the DRIVE button mid-way and after a failure (pictures): press it, then MY DRIVE's pushed phases
  'drive-loading': fx => { window.__drive(['loading']); },
  'drive-failed': fx => { window.__drive(['setup', 'loading', 'failed']); },
  // H2 (decision 7): irdash's MY DRIVE pick says what DRIVE starts; 55 minutes before the Porsche Cup (09:00 local in the pictures)
  'race-owned': fx => {                                 // he owns the race's car and track: DRIVE, the race's car there, the countdown hero
    window.__now = nextT(fx) - 55 * 60000; const n = fx.official.next;
    fx.state.mydrive.pick = { mode: 'race', car: n.car, track: n.track, layout: n.layout || '', series: n.series, raceAt: n.t };
  },
  'race-notowned': fx => { window.__now = nextT(fx) - 55 * 60000; },          // not his car there: DRIVE AGAIN (his last), the countdown hero
  'flag-lights-off': fx => { fx.state.health.apps.push({ id: 'simhub', name: 'Flag lights', state: 'off', why: 'not running' }); },
  'no-pick': fx => { fx.state.mydrive.pick = { mode: 'none', car: '', track: '' }; },
  // S1/I7: the night check found the spotter off at 03:00 and could not start it; no Rig Doctor check since: SPOTTER and FIX IT
  'night-found': fx => {
    fx.state.doctor.ranAt = '2026-11-13T20:00:00';
    fx.state.nightly = { at: '2026-11-14T03:00', text: 'Rig check 03:00: 1 thing: spotter', ok: false, time: '03:00', found: 1, fixed: 0, names: ['spotter'], skipped: false, failed: false, open: 1 };
  },
  'rig-problem': fx => {                                // the doctor found something a fix can mend: one sentence and FIX IT
    fx.state.health.apps.find(a => a.id === 'overlays').state = 'off';
    fx.state.doctor.items = fx.state.doctor.items.filter(i => i.id !== 'overlays_running');
    fx.state.doctor.items.push({ id: 'overlays_running', name: 'Overlays running', state: 'bad', detail: 'Overlays app not running: no overlays on the race screens', fix: 'Press OVERLAYS on the deck', done: '', ask: '' });
  }
};
