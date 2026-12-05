# races-v2-fixture.ps1 - the RACES list of card V2 (one card per race), dot-sourced by tests\races-page-test.ps1 and the V2 picture runs.
# Nine sessions, every share state a card shows: shared (private, with highlights), sharing 41 %, waiting, failed, not shared with and
# without highlights, shared public, no internet, and a practice. Plus the pretend irdash (fetch) and the stand-in for data.js.
# Test pictures only (plain grey gradients), never shipped.

function New-RacesThumbs([string]$dir) {
  Add-Type -AssemblyName System.Drawing
  $i = 0
  foreach ($id in 'r1', 'r2', 'r3', 'r4', 'r5', 'r6', 'r7', 'r8', 'p1') {
    $bmp = New-Object Drawing.Bitmap 600, 338
    $g = [Drawing.Graphics]::FromImage($bmp)
    $br = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Rectangle 0, 0, 600, 338), [Drawing.Color]::FromArgb(84 - 4 * $i, 86 - 3 * $i, 92 - 4 * $i), [Drawing.Color]::FromArgb(20, 21, 24), (30 + 17 * $i))
    $g.FillRectangle($br, 0, 0, 600, 338); $g.Dispose()
    $bmp.Save((Join-Path $dir "$id.jpg"), [Drawing.Imaging.ImageFormat]::Jpeg); $bmp.Dispose(); $i++
  }
}

function Get-RacesFixture {
  $now = [DateTimeOffset]::Now.ToUnixTimeMilliseconds(); $h = 3600000; $d = 86400000
  $mk = '[{"sec":0,"kind":"start","label":"START"},{"sec":412.5,"kind":"incident","label":"INCIDENT +2x"},{"sec":655,"kind":"pit","label":"PIT \u00B7 L6"},{"sec":780.1,"kind":"best","label":"BEST LAP 1:37.385 \u00B7 L3"},{"sec":1248,"kind":"finish","label":"FINISH"}]'
  function New-Race($id, $ms, $state, $track, $car, $res, $hl = 'null', $type = 'Race', $best = 97.385, [switch]$nothumb, $markers = '[]', $word = 'NOT SHARED', $hlw = '') {
    $isRace = if ($type -match 'race' -and $type -notmatch 'qual|prac') { 'true' } else { 'false' }
    '{"id":"' + $id + '","track":"' + $track + '","config":"Full Course","car":"' + $car + '","type":"' + $type + '","isRace":' + $isRace + ',"startMs":' + $ms +
    ',"sec":1268,"laps":14,"counted":11,"best":' + $best + ',"bestLap":3,"mb":1101,"kept":false,"thumb":' + $(if ($nothumb) { 'false' } else { 'true' }) +
    ',"state":' + $state + ',"shareWord":"' + $word + '","hlWord":"' + $hlw + '","markers":' + $markers + $res + ',"hl":' + $hl + '}'
  }
  $races = @(
    (New-Race 'r1' ($now - $h) '{"kind":"shared","pct":100,"privacy":"private","url":"https://youtu.be/abc123"}' 'Virginia International Raceway' 'Mazda MX-5 Cup' ',"start":12,"finish":8,"field":12,"inc":3,"pb":97.385,"pbNew":true,"ir":18,"pace":{"mine":97.800,"field":97.500}' '{"sec":148,"state":{"kind":"none"},"shareWord":"NOT SHARED"}' -markers $mk -word 'ON YOUTUBE · PRIVATE' -hlw 'HIGHLIGHTS 2:28'),
    (New-Race 'r2' ($now - $d - $h) '{"kind":"sharing","pct":41}' 'Road America' 'Toyota GR86' ',"start":9,"finish":4,"field":22,"inc":2,"pb":129.991,"pbNew":false,"ir":-7,"official":true,"ai":false,"sof":1450,"series":"GR86 CUP"' -best 130.819 -word 'SHARING 41 %'),
    (New-Race 'r3' ($now - 2 * $d) '{"kind":"queued","pct":0}' 'Sebring International Raceway' 'Porsche 718 Cayman GT4 Clubsport MR' ',"start":5,"finish":7,"field":20,"inc":6,"pb":0,"pbNew":false,"ir":null,"official":false,"ai":true,"sof":0,"series":""' '{"sec":95,"state":{"kind":"sharing","pct":12},"shareWord":"SHARING 12 %"}' -best 128.004 -word 'WAITING' -hlw 'HIGHLIGHTS 1:35'),
    (New-Race 'r4' ($now - 3 * $d) '{"kind":"failed","error":"YouTube turned the video down. Press SHARE to try again."}' 'Watkins Glen International' 'Toyota GR86' ',"start":3,"finish":3,"field":18,"inc":0,"pb":104.25,"pbNew":false,"ir":4' -best 104.9 -word 'SHARE FAILED · YOUTUBE'),
    (New-Race 'r5' ($now - 4 * $d) '{"kind":"none"}' 'Lime Rock Park' 'Mazda MX-5 Cup' ',"start":6,"finish":2,"field":14,"inc":1,"pb":0,"pbNew":false,"ir":null' '{"sec":161,"state":{"kind":"none"},"shareWord":"NOT SHARED"}' -best 0 -hlw 'HIGHLIGHTS 2:41'),
    (New-Race 'r6' ($now - 5 * $d) '{"kind":"none"}' 'Okayama International Circuit' 'Toyota GR86' ',"start":0,"finish":0,"field":0,"inc":null,"pb":0,"pbNew":false,"ir":null' -nothumb),
    (New-Race 'r7' ($now - 6 * $d) '{"kind":"shared","pct":100,"privacy":"public","url":"https://youtu.be/def456"}' 'Road Atlanta' 'Toyota GR86' ',"start":4,"finish":6,"field":16,"inc":4,"pb":0,"pbNew":false,"ir":-12,"pace":{"mine":59.420,"field":59.394,"median":94.244},"cleanLaps":18,"totalLaps":21' '{"sec":120,"state":{"kind":"shared","pct":100,"privacy":"public","url":"https://youtu.be/hl789"},"shareWord":"ON YOUTUBE · PUBLIC"}' -best 93.832 -word 'ON YOUTUBE · PUBLIC' -hlw 'HIGHLIGHTS 2:00'),
    (New-Race 'r8' ($now - 7 * $d) '{"kind":"offline","error":"No internet, waiting"}' 'Summit Point Raceway' 'Mazda MX-5 Cup' ',"start":7,"finish":7,"field":10,"inc":0,"pb":0,"pbNew":false,"ir":1' -best 79.5 -word 'WAITING · NO INTERNET'),
    (New-Race 'p1' ($now - 2 * $h) '{"kind":"none"}' 'Virginia International Raceway' 'Mazda MX-5 Cup' '' -type 'Practice' -best 97.712))
  $titles = '["Mazda MX-5 Cup at Virginia · 3 Dec 2026","P8 at Virginia in the MX-5 Cup","Virginia in the Mazda MX-5 Cup","Virginia MX-5 Cup full race · 3 Dec 2026","Full race: Virginia (MX-5 Cup)"]'
  '{"storage":{"usedGb":412,"freeGb":280,"trashGb":14,"moreRaces":38,"lowSpace":false},"youtube":{"signedIn":true,"privacy":"private","template":1,"queue":2},"titles":' + $titles +
    ',"races":[' + ($races -join ',') + '],"trash":[]}'
}

# the pretend irdash: /api/library from window.__fx, /api/do answered the way library.cs answers; every request in window.__req
function Get-RacesStub {
  $fx = Get-RacesFixture
  @"
<script>
window.__fx = $fx;
// W12-A: three recordings with no lap (one kept) on top of the nine
window.__markMissing = id => { const r = window.__fx.races.find(x => x.id === id); if (r) r.exportMissing = true; };
window.__addNoLaps = () => { const b = window.__fx.races.find(r => r.id === 'r5'); const mk = (id, kept, mb) => Object.assign({}, b, { id: id, laps: 0, counted: 0, best: 0, kept: kept, mb: mb, startMs: b.startMs - 1000, state: { kind: 'none' } });
  window.__fx.races.push(mk('z1', false, 957), mk('z2', true, 300), mk('z3', false, 2400)); };
window.__req = []; window.__rig = { online: true, driving: false }; window.__ls = {}; window.__trash = {};
window.data = { __paddock: true, state: {}, seq: -1, telemetry() {}, reloadOnVersion() {}, get rig() { return window.__rig; }, get online() { return window.__rig.online; },
  on(n, f) { (window.__ls[n] = window.__ls[n] || []).push(f); return () => {}; },
  onList(n, f) { (window.__ls['list:' + n] = window.__ls['list:' + n] || []).push(f); },
  fetch(u, o) { return window.fetch(u, o); }, json(u) { return window.fetch(u).then(r => r.json()); } };
window.__emit = n => (window.__ls[n] || []).forEach(f => f(window.data.state || {}, {}));
window.fetch = (url) => { url = String(url); window.__req.push(url);
  const j = (o, code) => Promise.resolve(new Response(typeof o === 'string' ? o : JSON.stringify(o), { status: code || 200 }));
  if (/^\/api\/library$/.test(url)) return j(JSON.parse(JSON.stringify(window.__fx)));
  const m = /^\/api\/do\?c=([a-z]+)(?:&a=(.*))?$/.exec(url); if (!m) return j('{}', 404);
  const c = m[1], a = decodeURIComponent(m[2] || ''), ids = a.split('|').filter(Boolean);
  if (c === 'racetrash') { const busy = ids.filter(id => (window.__inUse || []).includes(id)), go = ids.filter(id => !busy.includes(id));
    const gone = window.__fx.races.filter(r => go.includes(r.id)); window.__fx.races = window.__fx.races.filter(r => !go.includes(r.id)); window.__trash.b1 = gone;
    if (!gone.length) return j({ batch: '', count: 0, mb: 0, say: 'Not deleted: it is in use. Try again in a minute' }, 409);
    return j({ batch: 'b1', count: gone.length, mb: 2202, say: 'Deleted ' + gone.length + ' race' + (gone.length === 1 ? '' : 's') + (busy.length ? '. ' + busy.length + ' not deleted: it is in use. Try again in a minute' : '') }); }
  if (c === 'raceundo') { const back = window.__trash[a] || []; window.__fx.races = window.__fx.races.concat(back).sort((x, y) => y.startMs - x.startMs); delete window.__trash[a];
    return back.length ? j({ ok: true, count: back.length, say: back.length + ' races are back' }) : j({ ok: false, count: 0, say: 'Nothing to undo' }, 409); }
  if (c === 'raceshare') { const ans = window.__fx.youtube.signedIn ? j({ ok: true, count: ids.length, already: 0, signin: false, say: 'Sharing ' + ids.length + ' races' })
      : j({ ok: false, count: 0, already: 0, signin: true, say: 'Sign in to YouTube first' }, 409);
    return new Promise(res => setTimeout(() => res(ans), 300)); }      // a slow answer: a second click lands before it
  if (c === 'ytsignin') return j({ ok: true, say: 'Google sign-in opened in the browser' });
  if (c === 'racefree') return j({ ok: true, count: 6, gb: 7.2, say: 'Freed 7 GB: 6 shared races' });
  return j({ ok: true, say: 'ok' }); };
</script>
"@
}
