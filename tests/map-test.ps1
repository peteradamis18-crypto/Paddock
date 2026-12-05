# map-test.ps1 - offline: dash\www\app\lib\map.js (W4-2), the one track map of REVIEW, in headless Chrome on static files.
# fetch is a stand-in: /trackmap answers with Road Atlanta's outline (dash\maps\t127-roadatlanta-full.json, the shape irdash sends),
# or 404 for the "no outline" case. Every request is counted.
#   1. the outline from the fixture answer, one fetch and no polling   2. colour(): gains green, losses red, zero ink (pixels)
#   3. marks 1-3 at the right places   4. the cursor moves   5. cars, Peter in gold   6. no outline: one retry after 5 s, then
#   NO MAP, nothing after that   7. unmount   8. idle: nothing drawn, no polling
#   9. (1000x R3) the race screen's 912 x 336 map at Okayama with a 24-car field: sector ticks, a number on every dot (read back from
#      the pixels and from Map.drawn), no two overlapping, nothing clipped, Peter gold 44 px, ahead/behind rings, off-track yellow
#      outline, lap outline (red up / blue down, class fill kept), tabular digits, pit cars on the pit lane and dimmed
#      (picture map-numbers.png)
#   10. Snetterton single class (--raise plates, --ink digits, picture map-single.png; no pit lane: pit cars on the racing line,
#       dimmed), sectors() after mount, 480 x 240 and 1600 x 900 boxes
#   13. (W28-B) the start-line arrow (path order; his own lap fraction can turn it), S1 / S2 / S3, and the NO MAP lap bar
#       (pictures map-direction.png, map-fallback-bar.png)
# Pictures: tests\shots\rework\map-<state>.png. Nothing reaches irdash.
#   powershell -ExecutionPolicy Bypass -File tests\map-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'dash\www\app'
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { '  FAIL  Chrome not found'; exit 1 }
'map test (W4-2)'
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; $s }
$tmp = Join-Path $env:TEMP ('map-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
function Url([string]$p) { 'file:///' + ($p -replace '\\', '/') }

$outline = Join-Path $root 'dash\maps\t127-roadatlanta-full.json'
# 1000x R3: Okayama (the library's outline with a 234-point pit lane) for the 24-car field, Snetterton (no pit lane) for the fallback
$okayama = Join-Path $root 'dash\maps\t166-okayama-full.json'
$snetterton = Join-Path $root 'dash\maps\t298-snetterton-200.json'
$html = @"
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="$(Url "$app\design.css")">
<style>body{background:var(--bg);margin:0} #m{position:absolute;left:40px;top:40px;width:1000px;height:1000px;background:var(--bg)} #side{position:absolute;left:1100px;top:60px;font-size:var(--t-read)}
#r{position:absolute;left:24px;top:24px;width:912px;height:336px;background:var(--panel)}</style></head>
<body><div id="m"></div><div id="side"></div><div id="r"></div>
<script>
// the pretend irdash: /trackmap answers with the fixture outline (mode ok) or 404 (mode none); every request is counted
window.__req = []; window.__mode = 'ok';
const get = u => new Promise(res => { const x = new XMLHttpRequest(); x.open('GET', u); x.onload = () => res(x.responseText); x.send(); });
window.__outline = get('$(Url $outline)');
window.__outlines = { 't166-okayama-full': get('$(Url $okayama)'), 't298-snetterton-200': get('$(Url $snetterton)') };
window.fetch = async (url) => {
  window.__req.push(String(url));
  const key = (/key=([^&]+)/.exec(url) || [])[1];
  if (window.__mode === 'ok' && /^\/trackmap\?/.test(url)) { const t = await (window.__outlines[key] || window.__outline); return new Response(t, { status: 200, headers: { 'Content-Type': 'application/json' } }); }
  return new Response('{"error":"no outline"}', { status: 404 });
};
</script>
<script type="module">
import { Map as TrackMap } from '$(Url "$app\lib\map.js")';
import Def from '$(Url "$app\lib\map.js")';
window.TrackMap = TrackMap; window.MapDefault = Def; window.ready = true;
</script></body></html>
"@
[IO.File]::WriteAllText("$tmp\page.html", $html, (New-Object Text.UTF8Encoding($false)))

# ---- cdp: headless Chrome with the DevTools protocol (the corners-test pattern) ----
$script:cdp = $null
function Cdp-Open($url, $w = 1920, $h = 1080) {
  $prof = Join-Path $tmp 'prof'; $port = 9374
  $p = Start-Process -FilePath $chrome -ArgumentList @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$prof", "--remote-debugging-port=$port", '--allow-file-access-from-files', "--window-size=$w,$h", '--hide-scrollbars', 'about:blank') -PassThru -WindowStyle Hidden
  try { $p.PriorityClass = 'BelowNormal' } catch { }
  $page = $null
  for ($i = 0; $i -lt 50 -and -not $page; $i++) { Start-Sleep -Milliseconds 200; try { $arr = Invoke-RestMethod "http://127.0.0.1:$port/json"; foreach ($x in $arr) { if ($x.type -eq 'page') { $page = $x; break } } } catch { } }
  $ws = New-Object System.Net.WebSockets.ClientWebSocket
  $null = $ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
  $script:cdp = @{ ws = $ws; proc = $p; prof = $prof; id = 0 }
  $null = Cdp 'Page.enable' @{}
  $null = Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = "window.__errs = []; window.addEventListener('error', function (e) { window.__errs.push(String(e.message)); });" }
  $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = $w; height = $h; deviceScaleFactor = 1; mobile = $false }
  $null = Cdp 'Page.navigate' @{ url = $url }
}
function Cdp($method, $params) {
  $c = $script:cdp; $c.id++
  $bytes = [Text.Encoding]::UTF8.GetBytes((@{ id = $c.id; method = $method; params = $params } | ConvertTo-Json -Depth 8 -Compress))
  $null = $c.ws.SendAsync([ArraySegment[byte]]$bytes, 'Text', $true, [Threading.CancellationToken]::None).Wait()
  while ($true) {
    $buf = New-Object byte[] 262144; $sb = New-Object Text.StringBuilder
    do { $seg = New-Object ArraySegment[byte] -ArgumentList @(, $buf); $r = $c.ws.ReceiveAsync($seg, [Threading.CancellationToken]::None); $null = $r.Wait(); [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $r.Result.Count)) } while (-not $r.Result.EndOfMessage)
    $o = $sb.ToString() | ConvertFrom-Json
    if ($o.id -eq $c.id) { return $o }
  }
}
function Cdp-Eval($expr) { $r = Cdp 'Runtime.evaluate' @{ expression = $expr; awaitPromise = $true; returnByValue = $true }; if ($r.result.exceptionDetails) { return "FAIL js error: " + $r.result.exceptionDetails.exception.description }; return $r.result.result.value }
function Cdp-Shot($path, $clip) { $p = @{ format = 'png' }; if ($clip) { $p.clip = $clip }; $s = Cdp 'Page.captureScreenshot' $p; [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($s.result.data)) }
function Cdp-Close() {
  $c = $script:cdp; if (-not $c) { return }; $script:cdp = $null
  try { $c.ws.Dispose() } catch { }
  try { $c.proc | Stop-Process -Force } catch { }
  Start-Sleep -Milliseconds 400
  Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | Where-Object { $_.CommandLine -like "*$($c.prof)*" } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }
}
# ---- end cdp ----
function Run-Js([string]$js) {
  $v = Cdp-Eval $js
  foreach ($l in @($v)) { $s = [string]$l; if ($s -match '^ok ') { $script:pass++; "  ok    " + $s.Substring(3) } else { $script:fail++; "  FAIL  " + ($s -replace '^FAIL ', '') } }
}
function Shot([string]$name, $clip) { $png = Join-Path $shots "map-$name.png"; Cdp-Shot $png $clip;if (Test-Path $png) { $script:pass++; "  ok    picture: $png" } else { $script:fail++; "  FAIL  no picture $name" } }

$H = @'
window.T = {
  out: [], ok(name, cond, why) { this.out.push((cond ? 'ok ' : 'FAIL ') + name + (cond || why == null ? '' : ' (' + why + ')')); },
  cv() { return document.querySelector('#m canvas, #r canvas'); },
  px(p) { const d = this.cv().getContext('2d').getImageData(Math.round(p[0]), Math.round(p[1]), 1, 1).data; return [d[0], d[1], d[2], d[3]]; },
  col(name) { const s = getComputedStyle(document.documentElement).getPropertyValue('--' + name).trim(); return [1, 3, 5].map(i => parseInt(s.substr(i, 2), 16)); },
  tok(name) { return getComputedStyle(document.documentElement).getPropertyValue('--' + name).trim(); },
  near(p, c, tol) { return Math.abs(p[0] - c[0]) <= tol && Math.abs(p[1] - c[1]) <= tol && Math.abs(p[2] - c[2]) <= tol; },
  around(p, r, fn) { const g = this.cv().getContext('2d'), d = g.getImageData(Math.round(p[0] - r), Math.round(p[1] - r), 2 * r, 2 * r).data; let n = 0; for (let i = 0; i < d.length; i += 4) if (fn([d[i], d[i + 1], d[i + 2]])) n++; return n; },
  async frame() { await new Promise(r => requestAnimationFrame(() => r())); await new Promise(r => setTimeout(r, 0)); },
  wait: ms => new Promise(r => setTimeout(r, ms)),
  done() { const o = this.out; this.out = []; return o; },
};
'@

Assert-RigFree -Where '1-8. page'
try {
  Cdp-Open ((Url "$tmp\page.html"))
  for ($i = 0; $i -lt 40; $i++) { if ((Cdp-Eval 'window.ready === true') -eq $true) { break }; Start-Sleep -Milliseconds 150 }
  $null = Cdp-Eval $H

  Section '1. the outline'
  Run-Js @'
(async () => {
  TrackMap.mount(document.getElementById('m'), { key: 't127-roadatlanta-full', id: 127 });
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  await T.frame(); await T.frame();
  T.ok('1. Map is the named export and the default', MapDefault === TrackMap);
  T.ok('1. one fetch of /trackmap with the key and the track id', __req.length === 1 && __req[0] === '/trackmap?key=t127-roadatlanta-full&id=127', __req.join(' '));
  T.ok('1. the outline is in (status ready)', TrackMap.status === 'ready');
  const cv = T.cv();
  T.ok('1. the canvas takes the element size (1000 x 1000)', cv.width === 1000 && cv.height === 1000 && cv.clientWidth === 1000);
  const pts = [0.1, 0.3, 0.5, 0.7, 0.9].map(p => TrackMap.where(p));
  T.ok('1. every point on the lap is inside the picture', pts.every(q => q[0] > 20 && q[0] < 980 && q[1] > 20 && q[1] < 980));
  const road4 = T.col('ink-4'), road = pts.map(q => T.px(q));
  T.ok('1. the road is one solid --ink-4 stroke under every point (polish R4)', road.every(p => p[3] === 255 && T.near(p, road4, 6)), road.map(p => p.slice(0, 3).join(',')).join(' '));
  // no casing and no light edge any more (critique-race 2: two 1 px hairlines that vanished at 1 m)
  const q = TrackMap.where(0.3), edge = T.around(q, 14, p => p[0] > 150 && p[1] > 150 && p[2] > 140);
  T.ok('1. no light edge either side of the road (' + edge + ' light pixels near 30 %)', edge === 0);
  const blank = T.px([5, 5]);
  T.ok('1. outside the road nothing is drawn', blank[3] === 0);
  T.ok('1. no page errors', !window.__errs.length, window.__errs.join(' | '));
  return T.done();
})()
'@
  Shot 'outline'

  Section '2-5. colour, marks, cursor, cars'
  Run-Js @'
(async () => {
  const gain = new Array(100).fill(0);
  for (let i = 10; i < 20; i++) gain[i] = 0.02 + (i - 10) * 0.004;      // gains (green)
  for (let i = 50; i < 62; i++) gain[i] = -0.05;                        // losses (red)
  TrackMap.colour(gain); await T.frame(); await T.frame();
  const g = T.px(TrackMap.where(0.15)), l = T.px(TrackMap.where(0.55)), z = T.px(TrackMap.where(0.8));
  T.ok('2. a gain paints the road green (' + g.slice(0, 3) + ')', g[1] > g[0] + 40 && g[1] > 90);
  T.ok('2. a loss paints the road red (' + l.slice(0, 3) + ')', l[0] > l[1] + 60 && l[0] > 110);
  T.ok('2. zero is a quiet ink line (' + z.slice(0, 3) + ')', Math.abs(z[0] - z[1]) < 16 && Math.abs(z[1] - z[2]) < 20 && z[0] > 60 && z[0] < 200);
  T.ok('2. a stronger gain is a stronger green', T.px(TrackMap.where(0.19))[1] > T.px(TrackMap.where(0.105))[1]);
  T.ok('2. colour(null) takes the colours off', (TrackMap.colour(null), await T.frame(), await T.frame(), T.near(T.px(TrackMap.where(0.55)), T.col('ink-4'), 6)));
  TrackMap.colour(gain);
  // card R8 (findings-live-2 item 23): REVIEW's corner marks have the card's look: 3 px --ink rings with --ink digits, the selected
  // corner filled --ink with --bg digits; no gold on the map (gold is the one button)
  TrackMap.marks([{ n: 1, p: 0.555, sel: true }, { n: 2, p: 0.15 }, { n: 3, p: 0.82 }]); await T.frame(); await T.frame();
  const gold = T.col('gold'), isGold = p => T.near(p, gold, 40), inkC = T.col('ink'), isInkM = p => T.near(p, inkC, 30), bgC = T.col('bg'), panC = T.col('panel');
  const ml = TrackMap.markLook, m1 = ml.find(m => m.n === 1), m2 = ml.find(m => m.n === 2), m3 = ml.find(m => m.n === 3);
  T.ok('3. R8 the marks 1, 2, 3 at their places, 3 px --ink rings (' + ml.map(m => m.n + (m.sel ? '*' : '') + ' ' + m.ringW + 'px').join(', ') + ')',
    ml.length === 3 && ml.every(m => m.ringW === 3 && m.ring === T.tok('ink')) && Math.hypot(m2.x - TrackMap.where(0.15)[0], m2.y - TrackMap.where(0.15)[1]) < 1);
  T.ok('3. R8 the selected corner (1) filled --ink with --bg digits, the others a dark centre with --ink digits', m1.sel && m1.fill === T.tok('ink') && m1.digit === T.tok('bg') && !m2.sel && m2.fill === T.tok('panel') && m2.digit === T.tok('ink') && !m3.sel);
  const ringPx = [m2, m3].map(m => T.px([m.x + m.r, m.y]));
  T.ok('3. R8 on the canvas: the ring of 2 and 3 is ink (' + ringPx.map(p => p.slice(0, 3).join(',')).join(' / ') + '), the centre of 1 ink, of 2 the panel', ringPx.every(isInkM) && isInkM(T.px([m1.x - m1.r * 0.7, m1.y])) && T.near(T.px([m2.x - m2.r * 0.7, m2.y]), panC, 12));
  const mk = [0.555, 0.15, 0.82].map(p => T.around(TrackMap.where(p), 42, isGold));
  T.ok('3. R8 no gold in the marks (' + mk.join(', ') + ' gold pixels)', mk.every(n => n < 5));
  TrackMap.marks([{ n: 1, p: 0.555 }, { n: 2, p: 0.15 }, { n: 3, p: 0.82 }]); await T.frame(); await T.frame();
  T.ok('3. R8 no sel: every mark a ring', TrackMap.markLook.every(m => !m.sel && m.fill === T.tok('panel')));
  T.ok('3. ... and not elsewhere', T.around(TrackMap.where(0.35), 42, isInkM) < 10);
  TrackMap.cursor(0.4); await T.frame(); await T.frame();
  const ink = T.col('ink'), isInk = p => T.near(p, ink, 30);
  T.ok('4. the cursor is an ink dot at 40 %', isInk(T.px(TrackMap.where(0.4))));
  TrackMap.cursor(0.45); await T.frame(); await T.frame();
  T.ok('4. cursor(0.45) moves it: one dot, at 45 % and gone from 40 %', isInk(T.px(TrackMap.where(0.45))) && !isInk(T.px(TrackMap.where(0.4))));
  TrackMap.cars([{ p: 0.25 }, { p: 0.27 }, { p: 0.3, me: true }]); await T.frame(); await T.frame();
  const muted = p => p[0] > 110 && p[0] < 170 && Math.abs(p[0] - p[1]) < 12;
  T.ok('5. cars are quiet dots, Peter in gold', muted(T.px(TrackMap.where(0.25))) && muted(T.px(TrackMap.where(0.27))) && isGold(T.px(TrackMap.where(0.3))));
  T.ok('5. still one fetch: the colours, marks, cursor and cars never ask irdash', __req.length === 1);
  document.getElementById('side').textContent = 'gains green at 10-20 %, losses red at 50-62 %';
  return T.done();
})()
'@
  Shot 'colour'
  $null = Cdp-Eval "TrackMap.cars([]); TrackMap.marks([{ n: 1, p: 0.555 }, { n: 2, p: 0.15 }, { n: 3, p: 0.82 }]); T.frame()"

  Section '8. idle'
  Run-Js @'
(async () => {
  const f0 = TrackMap.frames; await T.wait(1200);
  T.ok('8. nothing is drawn while nothing changes', TrackMap.frames === f0);
  T.ok('8. no polling once the outline is in (6 s, still one request)', (await T.wait(5000), __req.length === 1), __req.length);
  return T.done();
})()
'@

  Section '6. no outline'
  Run-Js @'
(async () => {
  TrackMap.unmount();
  T.ok('7. unmount takes the canvas away', !document.querySelector('#m canvas') && !document.querySelector('#m .map-word'));
  TrackMap.cursor(0.3); TrackMap.colour([1]); TrackMap.marks([{ n: 1, p: 0.1 }]);
  T.ok('7. calls after unmount do nothing', !window.__errs.length);
  __mode = 'ok';
  TrackMap.mount(document.getElementById('m'), { key: 't127-roadatlanta-full', id: 127, size: 0 });
  T.ok('6. size 0 means the element size (1000 px), not an invisible map', T.cv().width === 1000 && T.cv().height === 1000, T.cv().width);
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  TrackMap.unmount();
  __req.length = 0; __mode = 'none'; document.getElementById('side').textContent = '';
  TrackMap.mount(document.getElementById('m'), { key: 't999-nowhere', id: 999, size: 700 });
  await T.wait(800);
  T.ok('6. no outline: one fetch, then waiting to try again', __req.length === 1 && TrackMap.status === 'retrying', __req.length + ' ' + TrackMap.status);
  T.ok('6. the size option sets the canvas (700 px)', T.cv().width === 700);
  await T.wait(4800);
  T.ok('6. the one retry comes after 5 s', __req.length === 2, __req.length);
  await T.wait(300);
  const w = document.querySelector('#m .map-word');
  T.ok('6. then the label NO MAP', TrackMap.status === 'missing' && w && !w.hidden && w.textContent === 'NO MAP');
  T.ok('6. the words are a small 24 px corner label (W28-B)', parseFloat(getComputedStyle(w).fontSize) === 24);
  T.ok('6. no invented track is drawn (only the lap bar: a straight line, nothing off it)', !!TrackMap.bar && T.around([350, 120], 100, p => p[0] > 30) === 0);
  await T.wait(6000);
  T.ok('6. nothing more is asked after that (12 s, two requests)', __req.length === 2, __req.length);
  return T.done();
})()
'@
  Shot 'missing'

  # ---- 1000x R3: the race screen's map, 912 x 336, a 24-car field with numbers ----
  $null = Cdp-Eval @'
T.lumOf = p => 0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2];
// read every number back from the pixels: inside its text box there are strokes that stand apart from the plate's own colour
// (only plates with their whole face showing: in a pack a number may be partly hidden by design)
T.unread = d => {
  const out = [], vis = T.shows(d);
  for (const x of d.filter((x, i) => vis[i] > 0.999 && !x.plain)) {
    const g = T.cv().getContext('2d'), w = Math.round(x.textW), h = Math.round(x.font * 0.72);
    const px = g.getImageData(Math.round(x.x - w / 2), Math.round(x.y - h / 2), w, h).data, bg = T.lumOf(T.px([x.x, x.y - x.hh + 4]));
    let n = 0; for (let i = 0; i < px.length; i += 4) if (Math.abs(T.lumOf([px[i], px[i + 1], px[i + 2]]) - bg) > 70) n++;
    if (n < 25) out.push(x.num + ':' + n);
  }
  return out;
};
// Map.drawn is in drawing order (last = on top). How much of each plate's face the plates drawn after it leave showing, worked
// out here from the drawn boxes (not trusting the map's own figure)
T.faceHit = (a, b) => { const ox = Math.min(a.x + a.faceW / 2, b.x + b.faceW / 2) - Math.max(a.x - a.faceW / 2, b.x - b.faceW / 2), oy = Math.min(a.y + a.faceH / 2, b.y + b.faceH / 2) - Math.max(a.y - a.faceH / 2, b.y - b.faceH / 2); return ox > 0 && oy > 0 ? ox * oy : 0; };
T.shows = d => d.map((a, i) => { if (a.plain) return 1; let hid = 0; for (let j = i + 1; j < d.length; j++) if (!d[j].plain) hid += T.faceHit(a, d[j]); return Math.max(0, 1 - hid / (a.faceW * a.faceH)); });
// the pack rule (polish R4, critique-race 3): within the cap of the true place; leader lines 40 px or less, none on an unmoved plate;
// at least 85 % of every numbered face showing, a car that cannot have that a plain 14 px dot; two plates overlap only when their true
// places are too close for the cap to part them
T.packRule = (tag, d0) => {
  const d = d0.filter(x => !x.plain), cap = d.length ? d[0].cap : 0, vis = T.shows(d), bad = [];
  const k24 = (d0.find(y => !y.plain) || { font: 24 }).font / 24;
  T.ok(tag + 'a car that is not numbered is a plain 14 px dot, 10 px when it is far from him in one class (R9) (' + d0.filter(x => x.plain).length + ' of ' + d0.length + ')', d0.filter(x => x.plain).every(x => Math.round(x.faceW) === Math.round((x.why === 'far' ? 10 : 14) * k24)));
  // card R9 (findings-pass-4 item 13): no two numbered discs closer than 36 px, and none touching
  let tight = []; for (let i = 0; i < d.length; i++) for (let j = i + 1; j < d.length; j++) if (Math.hypot(d[i].x - d[j].x, d[i].y - d[j].y) < 36 * k24 - 0.01 || T.faceHit(d[i], d[j]) > 0) tight.push(d[i].num + '/' + d[j].num);
  T.ok(tag + 'R9: no two numbered discs closer than 36 px or touching', !tight.length, tight.join(' '));
  T.ok(tag + 'every plate within 1.5 plates (' + Math.round(cap) + ' px) of its true place', d.every(x => x.moved <= cap + 0.5), d.filter(x => x.moved > cap + 0.5).map(x => x.num + ':' + Math.round(x.moved)).join(' '));
  T.ok(tag + 'leader lines 40 px or less, only on moved plates', d.every(x => x.tail <= 40 && (x.moved >= 1 || x.tail === 0)), d.map(x => Math.round(x.tail)).join(','));
  T.ok(tag + 'every numbered plate shows at least 85 % of its face (least ' + Math.round(Math.min.apply(null, vis) * 100) + ' %)', vis.every(v => v >= 0.85 - 1e-6), d.filter((x, i) => vis[i] < 0.85).map(x => x.num).join(' '));
  for (let i = 0; i < d.length; i++) for (let j = i + 1; j < d.length; j++) if (T.faceHit(d[i], d[j]) > 0 && Math.hypot(d[i].bx - d[j].bx, d[i].by - d[j].by) > 2 * cap + (d[i].faceW + d[j].faceW) / 2) bad.push(d[i].num + '/' + d[j].num);
  T.ok(tag + 'plates overlap only where the cap cannot part them', !bad.length, bad.join(' '));
  return vis;
};
T.css = name => getComputedStyle(document.documentElement).getPropertyValue('--' + name).trim();
// a design token as [r, g, b], or the map's built-in default while design.css does not have it yet
T.tok = (name, def) => { const s = T.css(name) || def; return [1, 3, 5].map(i => parseInt(s.substr(i, 2), 16)); };
T.rgbOf = s => { s = String(s); const h = /^#([0-9a-f]{6})/i.exec(s); return h ? [0, 2, 4].map(i => parseInt(h[1].substr(i, 2), 16)) : [0, 0, 0]; };   // map.js hands out fills as #rrggbb
T.ring = (x, y, rad, fn) => { let n = 0; for (let a = 0; a < 48; a++) if (fn(T.px([x + Math.cos(a * Math.PI / 24) * rad, y + Math.sin(a * Math.PI / 24) * rad]))) n++; return n / 48; };
// a three-class field of 24 as race.js will hand it over (PLAN 1000x section 3): Peter P11 #64, the car ahead and behind close by,
// a pack of seven nose to tail, two in the pits, one off, one a lap up, two a lap down, three-digit numbers
T.field = () => {
  const A = '#EDEDED', B = '#7AD3FF', C = '#C58CFF', L = [];
  const add = (p, num, pos, color, x) => L.push(Object.assign({ p, num, pos, color, me: false, lead: false, near: null, pit: false, off: false, lap: 0 }, x || {}));
  add(0.400, '64', 11, A, { me: true });
  add(0.4075, '37', 10, A, { near: 'ahead' });
  add(0.3930, '18', 12, A, { near: 'behind' });
  ['8', '14', '33', '9', '11', '46', '17'].forEach((n, i) => add(0.600 + i * 0.0022, n, i + 1, i < 3 ? A : B, i === 0 ? { lead: true } : null));
  add(0.975, '118', 13, A, { pit: true });
  add(0.020, '5', 14, C, { pit: true });
  add(0.750, '22', 15, A, { off: true });
  add(0.420, '3', 16, A, { lap: 1 });
  add(0.380, '101', 17, A, { lap: -1 });
  add(0.300, '77', 18, A, { lap: -1 });
  ['4', '12', '27', '50', '88', '91', '2', '44'].forEach((n, i) => add(0.08 + i * 0.105, n, 19 + i, i % 2 ? B : C));
  return L;
};
T.sectors = [0, 0.1679, 0.4423, 0.7871];
'@
  Section '9. numbered dots, 24 cars (Okayama, 912 x 336)'
  Run-Js @'
(async () => {
  TrackMap.unmount(); __mode = 'ok'; __req.length = 0;
  document.getElementById('m').style.display = 'none'; document.getElementById('side').textContent = '';
  TrackMap.mount(document.getElementById('r'), { key: 't166-okayama-full', id: 166, size: { w: 912, h: 336 }, pad: 20, sectors: T.sectors });
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  await T.frame(); await T.frame();
  T.ok('9. Okayama is in, one fetch', TrackMap.status === 'ready' && __req.length === 1, TrackMap.status + ' ' + __req.length);
  T.ok('9. the canvas is 912 x 336', T.cv().width === 912 && T.cv().height === 336, T.cv().width + 'x' + T.cv().height);
  T.ok('9. the outline has a pit lane to put pit cars on', TrackMap.pitLane === true);
  // sector ticks, before any car covers them: at 9.5 road-widths-units out from the centre line the casing is dark, a tick is light
  const k = Math.max(0.7, Math.min(1.9, 336 / 440)), lit = (p) => { const q = TrackMap.where(p), n = TrackMap.normal(p);
    return [1, -1].some(s => T.lumOf(T.px([q[0] + n[0] * 9.8 * k * s, q[1] + n[1] * 9.8 * k * s])) > 60); };
  const tk = T.sectors.slice(1).map(lit), off = T.sectors.slice(1).map(s => lit(s + 0.03));
  T.ok('9. a tick across the road at each sector line (' + T.sectors.slice(1).join(', ') + ')', tk.every(Boolean), tk.join(','));
  T.ok('9. ... and not between them', !off.some(Boolean), off.join(','));
  T.ok('9. the start/finish tick', lit(0));
  const field = T.field();
  TrackMap.cars(field); await T.frame(); await T.frame();
  const d = TrackMap.drawn, by = n => d.find(x => x.num === n);
  T.ok('9. 24 cars in, 24 numbered dots drawn', d.length === 24, d.length);
  T.ok('9. every car is on the map exactly once, numbered or (no room for 85 % of its plate) a plain dot', field.every(c => d.filter(x => x.num === c.num).length === 1), field.filter(c => !by(c.num)).map(c => c.num).join(' '));
  // read every number back from the pixels: inside its text box there are strokes that stand apart from the dot's own colour
  const unread = T.unread(d), nFull = T.shows(d).filter(v => v > 0.999).length;
  T.ok('9. every uncovered number reads back from the pixels (' + nFull + ' of 24 uncovered)', !unread.length && nFull >= 18, unread.join(' '));
  const top = T.shows(d), idx = n => d.findIndex(x => x.num === n);
  T.ok('9. Peter and the cars either side of him are never covered', ['64', '37', '18'].every(n => top[idx(n)] > 0.999), ['64', '37', '18'].map(n => Math.round(top[idx(n)] * 100)).join(','));
  const dn = d.filter(x => !x.plain);
  T.ok('9. the field digits are 24 px, Peter\'s bigger', dn.filter(x => !x.me).every(x => x.font === 24) && by('64').font > 24, dn.map(x => x.font).join(','));
  T.ok('9. field dots are 34 px, Peter\'s 44 px', dn.filter(x => !x.me).every(x => Math.round(x.hh * 2) === 34) && Math.round(by('64').hh * 2) === 44);
  T.ok('9. every number fits inside its dot (three digits make a pill)', dn.every(x => x.textW <= x.hw * 2 - 4) && (by('118').plain || by('118').hw * 2 > 34), dn.filter(x => x.textW > x.hw * 2 - 4).map(x => x.num).join(' '));
  T.packRule('9. ', d);
  T.ok('9. nothing is clipped by the edge', d.every(x => x.x - x.hw >= 0 && x.x + x.hw <= 912 && x.y - x.hh >= 0 && x.y + x.hh <= 336), d.filter(x => x.x - x.hw < 0 || x.x + x.hw > 912 || x.y - x.hh < 0 || x.y + x.hh > 336).map(x => x.num).join(' '));
  const pack = ['8', '14', '33', '9', '11', '46', '17'].map(by), moved = pack.filter(x => x.plain || Math.hypot(x.x - x.bx, x.y - x.by) > 3);
  T.ok('9. the pack of seven fans out or drops to plain dots (' + moved.length + ' moved or plain, ' + pack.filter(x => x.plain).length + ' plain) within the cap', moved.length >= 3 && pack.every(x => x.moved <= x.cap + 0.5), pack.map(x => x.plain ? 'dot' : Math.round(x.moved)).join(','));
  const pv = T.shows(d).filter((v, i) => pack.includes(d[i]) && !d[i].plain);
  T.ok('9. ... each numbered pack plate shows at least 85 % (' + pv.map(v => Math.round(v * 100)).join(',') + ' %)', pv.every(v => v >= 0.85 - 1e-6));
  T.ok('9. in the pack the car nearest Peter is on top (#8 over #17)', d.indexOf(by('8')) > d.indexOf(by('17')), d.indexOf(by('8')) + ' ' + d.indexOf(by('17')));
  const me = by('64'), mp = T.px([me.x, me.y - me.hh + 5]);
  T.ok('9. Peter is gold, on his true spot', T.near(mp, T.col('gold'), 30) && Math.hypot(me.x - me.bx, me.y - me.by) < 1, mp.slice(0, 3).join(','));
  const isInk = p => T.lumOf(p) > 140, ah = by('37'), bh = by('18'), plain = by('27');
  const rA = T.ring(ah.x, ah.y, ah.hh + 5.5, isInk), rB = T.ring(bh.x, bh.y, bh.hh + 5.5, isInk), rP = T.ring(plain.x, plain.y, plain.hh + 5.5, isInk);
  T.ok('9. the car ahead (#37) and the car behind (#18) wear one solid 3 px ring (' + Math.round(rA * 100) + ' %, ' + Math.round(rB * 100) + ' % of the ring light)', rA > 0.5 && rB > 0.5);
  T.ok('9. ... a car not next to him is not (#27, ' + Math.round(rP * 100) + ' %)', rP < 0.4);
  const isYellow = p => p[0] > 180 && p[1] > 160 && p[2] < 90, of = by('22'), ry = T.ring(of.x, of.y, of.hh + 1.5, isYellow);
  T.ok('9. the off-track car (#22) has a yellow outline (' + Math.round(ry * 100) + ' %)', ry > 0.6 && T.ring(plain.x, plain.y, plain.hh + 1.5, isYellow) < 0.1);
  const u3 = by('3'), d1 = by('101'), isRed = p => p[0] > 180 && p[0] > p[2] + 50, isBlue = p => p[2] > 180 && p[2] > p[0] + 50;
  const rU = T.ring(u3.x, u3.y, u3.hh + 1.5, isRed), d2 = by('77'), rD = Math.max(d1.plain ? 0 : T.ring(d1.x, d1.y, d1.hh + 1.5, isBlue), d2.plain ? 0 : T.ring(d2.x, d2.y, d2.hh + 1.5, isBlue));
  T.ok('9. a car a lap up has a red outline (' + Math.round(rU * 100) + ' %), a lap down a blue one (the one of #101 and #77 least covered: ' + Math.round(rD * 100) + ' %)', rU > 0.5 && rD > 0.4);
  T.ok('9. ... and both keep their class colour as the fill', u3.fill === '#ededed' && d1.fill === '#ededed', u3.fill + ' ' + d1.fill);
  // card R5: outside a race the lap colours mean nothing: the same field with { race: false } has no red or blue ring, only ahead/behind/off
  // (the ring's own colour, not "reddish / bluish": the purple class fill of these plates is bluish too)
  const cU = T.rgbOf(u3.ring), cD = T.rgbOf(d1.ring), isU = p => T.near(p, cU, 40), isD = p => T.near(p, cD, 40);
  // the lap-down car whose ring shows most (one of the two may sit half under a neighbour)
  const rd = x => x && !x.plain ? Math.max(T.ring(x.x, x.y, x.hh + 1, isD), T.ring(x.x, x.y, x.hh + 1.5, isD), T.ring(x.x, x.y, x.hh + 2, isD)) : 0;
  const dnN = rd(d1) >= rd(by("77")) ? "101" : "77";
  const rU0 = T.ring(u3.x, u3.y, u3.hh + 1.5, isU), rD0 = rd(by(dnN));
  TrackMap.cars(field, { race: false }); await T.frame(); await T.frame();
  const dq = TrackMap.drawn, byq = n => dq.find(x => x.num === n), u3q = byq('3'), d1q = byq('101'), d2q = byq('77');
  const rUq = T.ring(u3q.x, u3q.y, u3q.hh + 1.5, isU), rDq = rd(byq(dnN));
  T.ok('9. R5 { race: false }: no lap ring (the lap-up car ' + Math.round(rU0 * 100) + ' % -> ' + Math.round(rUq * 100) + ' % in the lap-ahead colour, the lap-down car ' + Math.round(rD0 * 100) + ' % -> ' + Math.round(rDq * 100) + ' % in the lap-behind colour), every drawn lap 0, rings only on ahead/behind/off',
    rU0 > 0.4 && rD0 > 0.4 && rUq < 0.1 && rDq < 0.1 && dq.every(x => x.lap === 0) && dq.filter(x => x.ring && !x.near && !x.off).length === 0 && !u3q.ring && !d1q.ring && !d2q.ring && !!byq('37').ring && !!byq('22').ring);
  TrackMap.cars(field, { race: true }); await T.frame(); await T.frame();
  T.ok('9. R5 { race: true } (and no option, as before): the lap rings are back', !!TrackMap.drawn.find(x => x.num === '3').ring && TrackMap.drawn.find(x => x.num === '3').lap === 1);
  TrackMap.cars(field); await T.frame(); await T.frame();
  T.ok('9. multiclass (R7 item 6a): the plates of his class in its colour, light ones with black digits; another class a plain dot in its colour', by('27').plain && by('27').why === 'class' && by('27').fill === '#c58cff' && by('14').fill === '#ededed' && by('14').digit === T.css('gold-ink'), by('14').fill + ' ' + by('14').digit);
  T.ok('9. tabular digits: 14 and 33 take the same width, one 0 per digit', by('14').textW === by('33').textW && Math.abs(by('118').textW - 3 * by('118').cell) < 0.01, by('14').textW + ' ' + by('33').textW);
  const inkC = T.tok('ink', '#F2EEE4'), rI = T.ring(ah.x, ah.y, ah.hh + 5.5, p => T.near(p, inkC, 45));
  T.ok('9. the ahead/behind rings are --ink (polish R4, critique-race 14) (' + Math.round(rI * 100) + ' %)', rI > 0.5);
  T.ok('9. one ring at most: no dashed leader ring, the leader marked only in the data', !d.some(x => x.lead && x.ringOut));
  const p1 = by('118'), p2 = by('5'), onLine = x => { let best = 1e9; for (let i = 0; i < 400; i++) { const q = TrackMap.where(i / 400); best = Math.min(best, Math.hypot(q[0] - x.bx, q[1] - x.by)); } return best; };
  T.ok('9. pit cars sit on the pit lane, not the racing line (' + Math.round(onLine(p1)) + ' px, ' + Math.round(onLine(p2)) + ' px off it)', p1.onPit && p2.onPit && (onLine(p1) > 4 || onLine(p2) > 4));
  const dimL = T.lumOf(T.px([p1.x, p1.y - p1.hh + 4])), full = T.lumOf(T.rgbOf(p1.fill));
  T.ok('9. pit cars are dimmed (' + Math.round(dimL) + ' against ' + Math.round(full) + ')', dimL < full * 0.7);
  T.ok('9. the leader is still marked', by('8').lead === true);
  T.ok('9. the cars never ask irdash (still one request)', __req.length === 1);
  T.ok('9. no page errors', !window.__errs.length, window.__errs.join(' | '));
  return T.done();
})()
'@
  Shot 'numbers' @{ x = 24; y = 24; width = 912; height = 336; scale = 1 }

  Section '10. no pit lane, small and big boxes'
  Run-Js @'
(async () => {
  TrackMap.unmount();
  TrackMap.mount(document.getElementById('r'), { key: 't298-snetterton-200', id: 298, size: { w: 912, h: 336 }, pad: 20 });
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  // a single-class race (iRacing sends #FFFFFF for every car): no white plates
  TrackMap.cars(T.field().map(c => Object.assign(c, { color: '#FFFFFF' }))); await T.frame(); await T.frame();
  T.ok('10. Snetterton has no pit lane', TrackMap.pitLane === false);
  const raise = '#' + T.tok('raise', '#1A1A1A').map(v => v.toString(16).padStart(2, '0')).join(''), sc = TrackMap.drawn.filter(x => !x.me && !x.plain);   // plates (a plain dot is --ink-3 in one class)
  T.ok('10. single class: every plate is --raise with --ink digits, never white', sc.every(x => x.fill === raise && x.digit === T.css('ink')), sc.filter(x => x.fill !== raise).map(x => x.num + ':' + x.fill).join(' '));
  T.ok('10. ... and no white on the plates (pixels)', sc.filter(x => !x.pit).every(x => T.lumOf(T.px([x.x, x.y - x.hh + 4])) < 60));
  const un = T.unread(TrackMap.drawn);
  T.ok('10. ... every uncovered number still reads back from the pixels', !un.length, un.join(' '));
  T.packRule('10. single class: ', TrackMap.drawn);
  // P5 (findings-pass-5 item 9, pass-4 item 13): retired, his car has no dot; the page names his place ({ me: { pos } }) and the numbers
  // thin out round it as in the race (the cars within 3 places and the leader), not every car
  const sf = T.field().map(c => Object.assign(c, { color: '#FFFFFF', near: null })), mine = sf.find(c => c.me), rest = sf.filter(c => !c.me);
  TrackMap.cars(rest); await T.frame(); await T.frame();
  const all = TrackMap.drawn.filter(x => !x.plain).length;
  TrackMap.cars(rest, { me: { pos: mine.pos, color: '#FFFFFF' } }); await T.frame(); await T.frame();
  const kept = TrackMap.drawn.filter(x => !x.plain), far = TrackMap.drawn.filter(x => x.plain && x.why === 'far'), car = x => rest.find(c => c.num === x.num) || {};
  T.ok('10. P5 his car off the map (retired, P' + mine.pos + '): only the cars within 3 places and the leader keep numbers (' + kept.map(x => car(x).pos).join(' ') + '; ' + all + ' before)',
    kept.length < all && far.length >= 10 && kept.every(x => car(x).lead || Math.abs(car(x).pos - mine.pos) <= 3), kept.map(x => car(x).pos).join(' '));
  return T.done();
})()
'@
  Shot 'single' @{ x = 24; y = 24; width = 912; height = 336; scale = 1 }
  Run-Js @'
(async () => {
  const ok = (tag, w, h) => {
    const d = TrackMap.drawn;
    const inside = d.every(x => x.x - x.hw >= 0 && x.x + x.hw <= w && x.y - x.hh >= 0 && x.y + x.hh <= h);
    T.ok('10. ' + tag + ': 24 numbers, none clipped', d.length === 24 && inside, d.length + ' ' + inside);
    T.packRule('10. ' + tag + ': ', d);
    return d;
  };
  // room to part them: two cars on the same spot and nothing near never overlap (fanned across the track)
  TrackMap.cars([{ p: 0.3, num: '7', color: '#33CEFF' }, { p: 0.3005, num: '12', color: '#33CEFF' }, { p: 0.7, num: '64', me: true, color: '#33CEFF' }]); await T.frame(); await T.frame();
  const two = TrackMap.drawn.filter(x => !x.me);
  T.ok('10. two cars side by side with room around them do not overlap', T.faceHit(two[0], two[1]) === 0 && two.every(x => x.moved <= x.cap + 0.5), two.map(x => Math.round(x.moved)).join(','));
  TrackMap.cars(T.field()); await T.frame(); await T.frame();          // multiclass again: a dimmed coloured plate is measurable
  const d = ok('Snetterton 912 x 336', 912, 336), p = d.find(x => x.num === '118'), q = TrackMap.where(0.975);
  T.ok('10. a pit car goes on the racing line there, dimmed', !p.onPit && Math.hypot(p.bx - q[0], p.by - q[1]) < 1 && T.lumOf(T.px([p.x, p.y - p.hh + 4])) < T.lumOf(T.rgbOf(p.fill)) * 0.7);
  TrackMap.sectors(T.sectors); const f0 = TrackMap.frames; await T.frame(); await T.frame();
  T.ok('10. sectors() after mount redraws once', TrackMap.frames === f0 + 1, TrackMap.frames - f0);
  TrackMap.sectors(T.sectors.slice()); await T.frame(); await T.frame();
  T.ok('10. the same sectors again draw nothing', TrackMap.frames === f0 + 1);
  for (const [w, h] of [[480, 240], [1600, 900]]) {
    TrackMap.unmount(); document.getElementById('r').style.width = w + 'px'; document.getElementById('r').style.height = h + 'px';
    TrackMap.mount(document.getElementById('r'), { key: 't166-okayama-full', id: 166, size: { w, h }, pad: 20, sectors: T.sectors });
    for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
    TrackMap.cars(T.field()); await T.frame(); await T.frame();
    const dd = ok('Okayama ' + w + ' x ' + h, w, h), f = dd.find(x => !x.me && !x.plain).font;
    T.ok('10. ' + w + ' x ' + h + ': digits scale with the box but stay readable (' + f + ' px)', f >= 19 && f <= 32);
  }
  TrackMap.unmount();
  document.getElementById('r').style.width = '912px'; document.getElementById('r').style.height = '336px';
  T.ok('10. no page errors', !window.__errs.length, window.__errs.join(' | '));
  return T.done();
})()
'@

  Section '11. card R7 (findings-live-2 item 6): numbers where he needs them'
  Run-Js @'
(async () => {
  TrackMap.unmount();
  TrackMap.mount(document.getElementById('r'), { key: 't166-okayama-full', id: 166, size: { w: 912, h: 336 }, pad: 20, sectors: T.sectors });
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  const field = T.field(), A = '#ededed';
  TrackMap.cars(field); await T.frame(); await T.frame();
  let d = TrackMap.drawn;
  const other = d.filter(x => x.fill !== A && !x.me && field.find(c => c.num === x.num).color.toLowerCase() !== A);
  T.ok('11a. multiclass: every car of another class is a plain dot (' + other.length + '), 14 px, in its class colour, a 2 px keyline, no number drawn', other.length >= 10 && other.every(x => x.plain && x.why === 'class' && Math.round(x.faceW) === 14 && x.keyline === 2 && (x.fill === '#7ad3ff' || x.fill === '#c58cff')), other.filter(x => !x.plain).map(x => x.num).join(' '));
  // the pixels: inside another class's dot nothing but its fill (no digit strokes)
  const o1 = other.find(x => !x.pit && !x.off && d.every(y => y.plain || Math.hypot(y.x - x.x, y.y - x.y) > 30)) || other[0], ink = p => T.lumOf(p) > 200 || T.lumOf(p) < 30;
  T.ok('11a. ... and the dot has no digits in it (pixels)', T.around([o1.x, o1.y], 4, ink) <= 2, T.around([o1.x, o1.y], 4, ink));
  const mine = d.filter(x => field.find(c => c.num === x.num).color === '#EDEDED');
  T.ok('11a. his own class keeps its numbers (' + mine.filter(x => !x.plain).length + ' of ' + mine.length + ' numbered, the rest only by the overlap rule)', mine.filter(x => x.plain).every(x => x.why === 'overlap') && mine.filter(x => !x.plain).length >= 8);
  const near2 = d.find(x => x.num === '37');
  T.ok('11a. the car ahead, of his class, keeps its number and its ring', !near2.plain && !!near2.ring);
  // 11b. a pack: no numbered plate covers more than 15 % of a plate placed before it; three-digit pills beside two-digit plates
  const L = [{ id: 1, p: 0.400, num: '64', pos: 11, color: '', me: true }];
  for (let i = 0; i < 14; i++) L.push({ id: 10 + i, p: 0.6 + (i % 7) * 0.0011 + (i >= 7 ? 0.0004 : 0), num: String(i % 2 ? 100 + i : 10 + i), pos: 12 + i, color: '' });
  TrackMap.cars(L); await T.frame(); await T.frame();
  d = TrackMap.drawn.filter(x => !x.plain);
  let worst = 0; for (const a of d) for (const b of d) if (a !== b) worst = Math.max(worst, T.faceHit(a, b) / (b.faceW * b.faceH));
  // R9: one class, so only the cars within 3 places of him (P12-P14) may carry numbers; the rest of the pack is 10 px far dots
  T.ok('11b. a pack of 14 with pills: no numbered plate covers more than 15 % of another (worst ' + Math.round(worst * 1000) / 10 + ' %), ' + TrackMap.drawn.filter(x => x.plain && x.why === 'overlap').length + ' plain by overlap, ' + TrackMap.drawn.filter(x => x.why === 'far').length + ' far (R9)',
    worst <= 0.15 + 1e-6 && TrackMap.drawn.filter(x => x.plain).every(x => x.why === 'overlap' || x.why === 'far') && TrackMap.drawn.filter(x => !x.plain && !x.me).every(x => x.id <= 12) && TrackMap.drawn.filter(x => x.id > 12).every(x => x.why === 'far'));
  T.packRule('11b. ', TrackMap.drawn);
  // 11c. the grid: only YOU and the cars directly ahead and behind are numbered
  TrackMap.cars(field.map(c => Object.assign({}, c, { color: '#FFFFFF', lap: 0 })), { start: true }); await T.frame(); await T.frame();
  d = TrackMap.drawn;
  const numd = d.filter(x => !x.plain).map(x => x.num).sort();
  T.ok('11c. { start: true }: numbers only on YOU (#64) and the cars ahead (#37) and behind (#18) (' + numd.join(' ') + '), the other ' + d.filter(x => x.plain).length + ' plain grey dots', numd.join() === ['18', '37', '64'].join() && d.filter(x => x.plain).every(x => x.why === 'start' && String(x.fill).toLowerCase() === T.css('ink-3').toLowerCase()) && d.length === 24);
  const off = d.find(x => x.num === '22');
  T.ok('11c. a plain dot off track keeps its yellow ring', off.plain && off.ring === T.css('chip-off'), off.ring);
  TrackMap.cars(field.map(c => Object.assign({}, c, { color: '#FFFFFF' }))); await T.frame(); await T.frame();
  // card R9 (findings-pass-4 item 13): racing in one class, numbers on YOU, the cars either side, the cars within 3 places and the leader;
  // the rest 10 px far dots (he is P11 in T.field; #8 the leader)
  const fp = field.map(c => Object.assign({}, c, { color: '#FFFFFF' })), meP = 11;
  d = TrackMap.drawn;
  const want = fp.filter(c => c.me || c.lead || c.near === 'ahead' || c.near === 'behind' || Math.abs(c.pos - meP) <= 3).map(c => c.num);
  const wrong = d.filter(x => !x.plain && !want.includes(x.num)).map(x => x.num).concat(d.filter(x => x.plain && x.why !== 'overlap' && want.includes(x.num)).map(x => '!' + x.num));
  T.ok('11c. racing in one class (R9): numbers only on YOU, ahead/behind, within 3 places and the leader (' + d.filter(x => !x.plain).map(x => x.num).join(' ') + '), the other ' + d.filter(x => x.why === 'far').length + ' 10 px far dots',
    !wrong.length && d.filter(x => x.plain && !want.includes(x.num)).every(x => x.why === 'far' && Math.round(x.faceW) === 10) && d.filter(x => x.why === 'far').length >= 10, wrong.join(' '));
  T.ok('11. no page errors', !window.__errs.length, window.__errs.join(' | '));
  return T.done();
})()
'@
  Shot 'r7-rules' @{ x = 24; y = 24; width = 912; height = 336; scale = 1 }

  Section '12. card R9 (findings-pass-4 item 13): the race fixtures timed and black in one class (Road Atlanta, 912 x 336)'
  foreach ($fxName in 'race-timed', 'race-black') {
    $fxJson = [IO.File]::ReadAllText((Join-Path $root "tests\fixtures\race\$fxName.json"))
    Run-Js (@'
(async () => {
  const F = __FIX__, tag = '12. __NAME__: ';
  TrackMap.unmount();
  TrackMap.mount(document.getElementById('r'), { key: 't127-roadatlanta-full', id: 127, size: { w: 912, h: 336 }, pad: 24 });
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  // the cars as race.js hands them over: the position as the label, the leader of his class, ahead/behind from the relative
  const pct = {}; F._track.forEach(t => { pct[t[0]] = t[2]; });
  const rel = F.rel, k = rel.findIndex(x => x.me), near = {}, lap = {};
  if (k > 0) near[rel[k - 1].idx] = 'ahead'; if (k >= 0 && rel[k + 1]) near[rel[k + 1].idx] = 'behind';
  rel.forEach(x => { if (!x.me) lap[x.idx] = x.lap; });
  const cars = F.board.filter(b => b.idx in pct).map(b => ({ id: b.idx, p: pct[b.idx], num: String(b.p), pos: b.p, color: '', me: !!b.me, lead: b.cp === 1, near: near[b.idx] || null,
    pit: b.chip === 'PIT', off: b.chip === 'OFF', lap: b.me ? 0 : lap[b.idx] || 0 }));
  TrackMap.cars(cars); await T.frame(); await T.frame();
  const d = TrackMap.drawn, me = cars.find(c => c.me), n = d.filter(x => !x.plain);
  const ok = c => c.me || c.lead || c.near || Math.abs(c.pos - me.pos) <= 3;
  const extra = n.filter(x => !ok(cars.find(c => c.id === x.id))).map(x => x.num);
  T.ok(tag + 'numbers only on him (P' + me.pos + '), the cars either side, within 3 places and the leader (' + n.map(x => x.num).join(' ') + ')', !extra.length && n.some(x => x.me) && n.some(x => x.lead), extra.join(' '));
  const far = d.filter(x => x.why === 'far');
  T.ok(tag + 'the rest are 10 px dots (' + far.length + ')', far.length >= cars.length - 9 && far.every(x => Math.round(x.faceW) === 10));
  let hit = []; for (let i = 0; i < n.length; i++) for (let j = i + 1; j < n.length; j++) if (T.faceHit(n[i], n[j]) > 0) hit.push(n[i].num + '/' + n[j].num);
  let tight = []; for (let i = 0; i < n.length; i++) for (let j = i + 1; j < n.length; j++) if (Math.hypot(n[i].x - n[j].x, n[i].y - n[j].y) < 36) tight.push(n[i].num + '/' + n[j].num);
  T.ok(tag + 'no two numbered discs overlap', !hit.length, hit.join(' '));
  T.ok(tag + 'no two numbered discs closer than 36 px', !tight.length, tight.join(' '));
  T.ok(tag + 'every car on the map once (' + d.length + ' of ' + cars.length + ')', d.length === cars.length);
  T.ok(tag + 'no page errors', !window.__errs.length, window.__errs.join(' | '));
  return T.done();
})()
'@).Replace('__FIX__', $fxJson).Replace('__NAME__', $fxName)
    Shot ('r9-' + $fxName) @{ x = 24; y = 24; width = 912; height = 336; scale = 1 }
  }

  Section '13. W28-B: the arrow, S1 / S2 / S3 and the NO MAP lap bar (Okayama, 912 x 336)'
  Run-Js @'
(async () => {
  TrackMap.unmount(); __mode = 'ok'; __req.length = 0;
  TrackMap.mount(document.getElementById('r'), { key: 't166-okayama-full', id: 166, size: { w: 912, h: 336 }, pad: 20, sectors: T.sectors });
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  const field = T.field();
  TrackMap.cars(field); await T.frame(); await T.frame();
  const tag = '13. ', ink3 = T.tok('ink-3');
  const boxes = () => TrackMap.drawn.map(d => ({ x: d.x, y: d.y, hw: d.hw, hh: d.hh }));
  const clear = (b) => !boxes().some(o => Math.abs(o.x - b.x) < o.hw + b.hw && Math.abs(o.y - b.y) < o.hh + b.hh);
  const ar = TrackMap.arrow, s0 = TrackMap.where(0), s1 = TrackMap.where(0.004), s9 = TrackMap.where(-0.004);
  T.ok(tag + 'an arrow is drawn, 24 px, in --ink-3', !!ar && ar.size === 24 && T.near(T.rgbOf(ar.color), ink3, 2), JSON.stringify(ar));
  const dot = ((s1[0] - s9[0]) * Math.cos(ar.ang * Math.PI / 180) + (s1[1] - s9[1]) * Math.sin(ar.ang * Math.PI / 180));
  T.ok(tag + 'it points the way the path (the lap fraction) runs, from the path order', dot > 0 && ar.from === 'path', dot + ' ' + ar.from);
  T.ok(tag + 'it stands by the start line (within 70 px) and inside the picture', Math.hypot(ar.x - s0[0], ar.y - s0[1]) < 70 && ar.x > 12 && ar.x < 900 && ar.y > 12 && ar.y < 324, Math.round(ar.x) + ',' + Math.round(ar.y));
  T.ok(tag + 'never on top of a dot', clear({ x: ar.x, y: ar.y, hw: 12, hh: 12 }));
  T.ok(tag + 'its pixels are --ink-3', T.near(T.px([ar.x, ar.y]), ink3, 6), T.px([ar.x, ar.y]).join(','));
  const sl = TrackMap.sectorLook;
  T.ok(tag + 'S1 S2 S3 S4 at the four sector starts (' + sl.map(x => x.text).join(' ') + ')', sl.length === 4 && sl.every((x, i) => x.text === 'S' + (i + 1) && Math.abs(x.p - T.sectors[i]) < 1e-9));
  T.ok(tag + 'the labels are 20 px caps in --ink-3', sl.every(x => x.size === 20 && T.near(T.rgbOf(x.color), ink3, 2)));
  const cen = [0, 0]; for (let i = 0; i < 200; i++) { const q = TrackMap.where(i / 200); cen[0] += q[0] / 200; cen[1] += q[1] / 200; }
  const away = sl.filter(x => { const q = TrackMap.where(x.p); return x.side === 1 && Math.hypot(x.x - cen[0], x.y - cen[1]) > Math.hypot(q[0] - cen[0], q[1] - cen[1]); });
  T.ok(tag + 'outside the line: ' + away.length + ' of 4 on the side away from the centre (the rest where the box edge leaves no room)', away.length >= 2, sl.map(x => x.side).join(','));
  const offRoad = sl.every(x => { for (let i = 0; i < 400; i++) { const q = TrackMap.where(i / 400); if (Math.abs(q[0] - x.x) < x.hw + 3 && Math.abs(q[1] - x.y) < x.hh + 3) return false; } return true; });
  T.ok(tag + 'no label covers the road', offRoad);
  T.ok(tag + 'no label covers a dot', sl.every(x => clear(x)), sl.filter(x => !clear(x)).map(x => x.text).join(' '));
  T.ok(tag + 'no two labels, and none the arrow, overlap', sl.every((x, i) => sl.every((y, j) => i === j || Math.abs(x.x - y.x) >= x.hw + y.hw || Math.abs(x.y - y.y) >= x.hh + y.hh)) && sl.every(x => Math.abs(x.x - ar.x) >= x.hw + 12 || Math.abs(x.y - ar.y) >= x.hh + 12));
  T.ok(tag + 'every label lies inside the picture', sl.every(x => x.x - x.hw >= 0 && x.x + x.hw <= 912 && x.y - x.hh >= 0 && x.y + x.hh <= 336));
  T.ok(tag + 'the numbered dots are the same 24 as before', TrackMap.drawn.length === 24, TrackMap.drawn.length);
  return T.done();
})()
'@
  Shot 'direction' @{ x = 24; y = 24; width = 912; height = 336; scale = 1 }
  Run-Js @'
(async () => {
  // his own lap fraction shrinking over the first frames: the drawing runs the other way round, the arrow turns
  TrackMap.unmount();
  TrackMap.mount(document.getElementById('r'), { key: 't166-okayama-full', id: 166, size: { w: 912, h: 336 }, pad: 20, sectors: T.sectors });
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  const f = T.field(), me = f.find(c => c.me), base = me.p;
  for (let i = 0; i < 7; i++) { me.p = base - i * 0.004; TrackMap.cars(f); await T.frame(); }
  const ar = TrackMap.arrow, s1 = TrackMap.where(0.004), s9 = TrackMap.where(-0.004);
  const dot = ((s1[0] - s9[0]) * Math.cos(ar.ang * Math.PI / 180) + (s1[1] - s9[1]) * Math.sin(ar.ang * Math.PI / 180));
  T.ok('13. his lap fraction shrinking turns the arrow the other way (from his car)', dot < 0 && ar.from === 'car' && ar.dir === -1, dot + ' ' + ar.from);
  TrackMap.unmount();
  TrackMap.mount(document.getElementById('r'), { key: 't166-okayama-full', id: 166, size: { w: 912, h: 336 }, pad: 20, sectors: T.sectors });
  for (let i = 0; i < 40 && TrackMap.status !== 'ready'; i++) await T.wait(50);
  const g = T.field(), m2 = g.find(c => c.me);
  for (let i = 0; i < 7; i++) { m2.p = base + i * 0.004; TrackMap.cars(g); await T.frame(); }
  T.ok('13. his lap fraction growing keeps it pointing the path way (from his car)', TrackMap.arrow.dir === 1 && TrackMap.arrow.from === 'car');
  return T.done();
})()
'@

  Section '13b. NO MAP: the lap bar across the zone'
  Run-Js @'
(async () => {
  TrackMap.unmount(); __mode = 'none'; __req.length = 0;
  TrackMap.mount(document.getElementById('r'), { key: 't999-nowhere', id: 999, size: { w: 912, h: 336 }, pad: 20, sectors: T.sectors });
  await T.wait(5600);
  const f = T.field(); TrackMap.cars(f); await T.frame(); await T.frame();
  const tag = '13b. ', b = TrackMap.bar, w = document.querySelector('#r .map-word'), gold = T.tok('gold'), me = f.find(c => c.me);
  T.ok(tag + 'status missing and a bar is drawn across the zone', TrackMap.status === 'missing' && !!b && b.x0 < 80 && b.x1 > 832 && b.y > 100 && b.y < 240, JSON.stringify(b && [b.x0, b.x1, b.y]));
  T.ok(tag + 'NO MAP stays as a small 24 px label in the corner', !!w && !w.hidden && w.textContent === 'NO MAP' && parseFloat(getComputedStyle(w).fontSize) === 24 && w.getBoundingClientRect().width < 150);
  T.ok(tag + 'the start line is the left end, the sector ticks at their fractions', b.ticks.some(t => t.p === 0 && Math.abs(t.x - b.x0) < 1) && T.sectors.slice(1).every(s => b.ticks.some(t => Math.abs(t.p - s) < 1e-9 && Math.abs(t.x - (b.x0 + s * (b.x1 - b.x0))) < 1)));
  T.ok(tag + 'S1 S2 S3 S4 under the ticks, 20 px', b.sectors.length === 4 && b.sectors.every((s, i) => s.text === 'S' + (i + 1) && s.size === 20));
  T.ok(tag + 'the start-line arrow, 24 px, --ink-3, pointing right', b.arrow.size === 24 && b.arrow.ang === 0 && T.near(T.rgbOf(b.arrow.color), T.tok('ink-3'), 2) && T.near(T.px([b.arrow.x + 6, b.arrow.y]), T.tok('ink-3'), 6));
  T.ok(tag + 'every car has a dot, at its lap fraction', b.dots.length === 24 && b.dots.every(d => Math.abs(d.x - (b.x0 + (((d.p % 1) + 1) % 1) * (b.x1 - b.x0))) < 0.5), b.dots.length);
  const md = b.dots.find(d => d.me);
  T.ok(tag + 'his dot is gold (drawn too)', !!md && T.near(T.rgbOf(md.fill), gold, 2) && T.near(T.px([md.x, md.y]), gold, 4), md && md.fill);
  T.ok(tag + 'one ring at most, same rule as the map: ahead / behind ink, off track yellow, a lap up red, down blue', b.dots.filter(d => d.near).every(d => d.ring) && b.dots.filter(d => !d.near && !d.me).every(d => d.ring === null || [T.tok('lap-ahead', '#ff4d4d'), T.tok('lap-behind', '#4da3ff'), T.tok('chip-off', '#ffb400')].some(c => T.near(T.rgbOf(d.ring), c, 2))));
  T.ok(tag + 'P n on him and the two cars beside him, nobody else (' + b.labels.map(l => l.text).join(' ') + ')', b.labels.length === 3 && b.labels.some(l => l.me && l.text === 'P11') && b.labels.some(l => l.text === 'P10') && b.labels.some(l => l.text === 'P12') && b.labels.every(l => l.size === 20));
  T.ok(tag + 'no label covers a dot or another label', b.labels.every((l, i) => b.dots.every(d => Math.abs(d.x - l.x) >= l.hw + d.r + 5 || Math.abs(d.y - l.y) >= l.hh + d.r + 5) && b.labels.every((m, j) => i === j || Math.abs(l.x - m.x) >= l.hw + m.hw || Math.abs(l.y - m.y) >= 24)));
  T.ok(tag + 'a bar, not a ring: nothing drawn above the bar but labels', T.around([456, 20], 20, p => p[0] > 30) === 0);
  T.ok(tag + 'no page errors', !window.__errs.length, window.__errs.join(' | '));
  return T.done();
})()
'@
  Shot 'fallback-bar' @{ x = 24; y = 24; width = 912; height = 336; scale = 1 }
  Run-Js @'
(async () => {
  const f = T.field(), b = TrackMap.bar; f[0].p = 0.55; TrackMap.cars(f); await T.wait(400);
  T.ok('13b. the dots move with the cars (a second call)', Math.abs(TrackMap.bar.dots.find(d => d.me).x - (b.x0 + 0.55 * (b.x1 - b.x0))) < 1);
  return T.done();
})()
'@
} finally { Cdp-Close }

Section 'source'
$js = [IO.File]::ReadAllText((Join-Path $app 'lib\map.js'))
if ($js -notmatch 'setInterval') { $pass++; '  ok    map.js has no setInterval (no polling)' } else { $fail++; '  FAIL  map.js has a setInterval' }
if (([regex]::Matches($js, 'setTimeout\(')).Count -eq 1) { $pass++; '  ok    map.js has exactly one timer: the one retry' } else { $fail++; '  FAIL  map.js has more than one timer' }

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
