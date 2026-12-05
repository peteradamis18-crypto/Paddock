# races-hl-test.ps1 - offline: the highlights on RACES (W1-11; since card V2 a line inside the race card and a key in the open card,
# dash\www\app\pages\races.js + races.css). Same harness as
# tests\races-page-test.ps1: a copy of the shell in headless Chrome, a pretend irdash answering /api/library from a fixture and /api/do.
#   one card per race (no highlights card); HIGHLIGHTS 2:41 inside it; the open card's HIGHLIGHTS key plays the clip (racewatch a=<id>:h);
#   SHARE > HIGHLIGHTS sends raceshare a=<id>:h; its state row; none for practice.
# Picture: tests\shots\rework\races-highlights.png. Nothing reaches the real irdash.
#   powershell -ExecutionPolicy Bypass -File tests\races-hl-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$www = Join-Path $root 'dash\www\app'
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { '  FAIL  Chrome not found'; exit 1 }
'RACES highlights test (W1-11, V2)'
$pass = 0; $fail = 0
$tmp = Join-Path $env:TEMP ('races-hl-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force "$tmp\thumbs" | Out-Null
Add-Type -AssemblyName System.Drawing
$bmp = New-Object Drawing.Bitmap 600, 338
$g = [Drawing.Graphics]::FromImage($bmp)
$br = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Rectangle 0, 0, 600, 338), [Drawing.Color]::FromArgb(70, 72, 76), [Drawing.Color]::FromArgb(24, 25, 28), 60)
$g.FillRectangle($br, 0, 0, 600, 338); $g.Dispose()
foreach ($id in 'r1', 'r2', 'r3', 'p1') { $bmp.Save("$tmp\thumbs\$id.jpg", [Drawing.Imaging.ImageFormat]::Jpeg) }
$bmp.Dispose()

$now = [DateTimeOffset]::Now.ToUnixTimeMilliseconds(); $h = 3600000; $d = 86400000
$M = [string][char]0xB7
# W32-B: the server sends the words (shareWord for the race and for the reel, hlWord for the card's foot); the page only shows them
function Race($id, $ms, $hl, $type = 'Race', $track = 'Road Atlanta', $hlw = '') {
  $isRace = if ($type -match 'race' -and $type -notmatch 'qual|prac') { 'true' } else { 'false' }
  '{"id":"' + $id + '","track":"' + $track + '","config":"","car":"Toyota GR86","type":"' + $type + '","isRace":' + $isRace + ',"startMs":' + $ms +
  ',"sec":1268,"laps":10,"counted":7,"best":93.832,"bestLap":9,"mb":1101,"kept":false,"thumb":true,"state":{"kind":"none"},"shareWord":"NOT SHARED","hlWord":"' + $hlw + '","markers":[],"hl":' + $hl + '}'
}
$races = @(
  (Race 'r1' ($now - $h) '{"sec":161,"state":{"kind":"none"},"shareWord":"NOT SHARED"}' -hlw 'HIGHLIGHTS 2:41'),
  (Race 'r2' ($now - $d) ('{"sec":95,"state":{"kind":"shared","pct":100,"privacy":"private","url":"https://youtu.be/x"},"shareWord":"ON YOUTUBE ' + $M + ' PRIVATE"}') -track 'Spa' -hlw 'HIGHLIGHTS 1:35'),
  (Race 'r3' ($now - 2 * $d) 'null' -track 'Monza'),
  (Race 'p1' ($now - 2 * $h) '{"sec":60,"state":{"kind":"none"},"shareWord":"NOT SHARED"}' -type 'Practice'))
$fixture = '{"storage":{"usedGb":412,"freeGb":280,"trashGb":0,"moreRaces":38,"lowSpace":false},"youtube":{"signedIn":true,"privacy":"private","template":1,"queue":0},"titles":[],"races":[' + ($races -join ',') + '],"trash":[]}'

$stub = @"
<script>
window.__fx = $fixture;
window.__req = []; window.__rig = { online: true, driving: false }; window.__ls = {};
window.data = { __paddock: true, state: {}, seq: -1, telemetry() {}, reloadOnVersion() {}, get rig() { return window.__rig; }, get online() { return window.__rig.online; },
  on(n, f) { (window.__ls[n] = window.__ls[n] || []).push(f); return () => {}; },
  onList(n, f) { (window.__ls['list:' + n] = window.__ls['list:' + n] || []).push(f); },
  fetch(u, o) { return window.fetch(u, o); }, json(u) { return window.fetch(u).then(r => r.json()); } };
window.fetch = (url) => { url = String(url); window.__req.push(url);
  const j = (o, code) => Promise.resolve(new Response(typeof o === 'string' ? o : JSON.stringify(o), { status: code || 200 }));
  if (/^\/api\/library$/.test(url)) return j(JSON.parse(JSON.stringify(window.__fx)));
  if (/^\/api\/do\?c=raceshare/.test(url)) return j({ ok: true, count: 1, signin: false, say: 'Sharing the highlights' });
  return j({ ok: true, say: 'ok' }); };
</script>
"@

$run = @'
<pre id="out"></pre>
<script>
(async () => {
  const out = [], ok = (what, cond, why) => out.push((cond ? 'ok ' : 'FAIL ') + what + (cond || why == null ? '' : ' -> ' + why));
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const card = id => document.querySelector('.rc .card[data-id="' + id + '"]');
  const order = () => [...document.querySelectorAll('#grid .card')].map(c => c.dataset.id);
  const cmds = () => window.__req.filter(u => u.indexOf('/api/do') === 0).map(u => decodeURIComponent(u));
  const click = el => el.dispatchEvent(new MouseEvent('click', { bubbles: true }));
  const txt = el => el ? el.innerText.replace(/\s+/g, ' ').trim() : '(none)';
  const o = () => document.getElementById('open');
  const keys = () => [...o().querySelectorAll('.o-keys > *')].map(k => k.classList.contains('slot') ? '(slot)' : txt(k));
  await sleep(600);
  ok('one card per race: no highlights card between the races (V2)', order().join(',') === 'r1,r2,r3' && !document.querySelector('.card.hl'), order().join(','));
  ok('the highlights are a line inside the race card: HIGHLIGHTS 2:41 (161 s)', txt(card('r1').querySelector('.hl')) === 'HIGHLIGHTS 2:41', txt(card('r1').querySelector('.hl')));
  ok('a race without highlights has no such line', !card('r3').querySelector('.hl'));
  ok('the card has no SHARE of its own (gold is SHARE in the open card)', !card('r1').querySelector('button') && !card('r1').querySelector('[data-act="sharehl"]'));
  click(card('r1')); await sleep(80);
  ok('the open card has a HIGHLIGHTS key (it plays the clip) and its state row', keys()[1] === 'HIGHLIGHTS' && /HIGHLIGHTS NOT SHARED/.test(txt(o().querySelector('.o-state'))), keys().join('|'));
  window.__req.length = 0; click(o().querySelector('[data-act="watchhl"]')); await sleep(150);
  ok('HIGHLIGHTS sends racewatch a=r1:h', cmds().join(' ') === '/api/do?c=racewatch&a=r1:h', cmds().join(' '));
  click(o().querySelector('[data-act="share"]')); await sleep(60);
  window.__req.length = 0; click(o().querySelector('[data-act="sharehl"]')); await sleep(200);
  ok('SHARE > HIGHLIGHTS sends raceshare a=r1:h, nothing else', cmds().join(' ') === '/api/do?c=raceshare&a=r1:h', cmds().join(' '));
  ok('then its row says PREPARING (W32-B); the race row is not touched (NOT SHARED)', /HIGHLIGHTS PREPARING/.test(txt(o().querySelector('.o-state'))) && /RACE NOT SHARED/.test(txt(o().querySelector('.o-state'))), txt(o().querySelector('.o-state')));
  click(o().querySelector('[data-act="close"]')); await sleep(50);
  click(card('r2')); await sleep(80);
  ok('highlights already on YouTube: the row says so', /HIGHLIGHTS ON YOUTUBE/.test(txt(o().querySelector('.o-state'))), txt(o().querySelector('.o-state')));
  click(o().querySelector('[data-act="close"]')); await sleep(50);
  click(document.querySelector('.tab[data-tab="pq"]')); await sleep(50);
  ok('practice: no highlights line (only races have them)', !document.querySelector('.rc .card .hl'));
  click(card('p1')); await sleep(80);
  ok('practice open: an empty slot, no HIGHLIGHTS key', keys()[1] === '(slot)', keys().join('|'));
  out.push('DONE');
  document.getElementById('out').textContent = out.join('\n');
})();
</script>
'@

$src = [IO.File]::ReadAllText((Join-Path $www 'index.html'))
$base = '<base href="file:///' + ($www -replace '\\', '/') + '/">'
$utf8 = New-Object Text.UTF8Encoding($false)
$thumbs = 'file:///' + ("$tmp\thumbs\" -replace '\\', '/')
$common = @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$tmp\prof", '--allow-file-access-from-files', '--window-size=1920,1080', '--hide-scrollbars')
function Page([string]$name, [string]$body) {
  $h = $src.Replace('<head>', '<head>' + $base + $stub)
  if ($body) { $h = $h.Replace('</body>', $body + '</body>') }
  [IO.File]::WriteAllText("$tmp\$name.html", $h, $utf8)
  return 'file:///' + ("$tmp\$name.html" -replace '\\', '/') + '?page=races&intro=0&thumbs=' + [uri]::EscapeDataString($thumbs)
}
try {
  Assert-RigFree -Where 'page'
  $url = Page 't' $run
  Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=20000', '--dump-dom', $url)) -NoNewWindow -Wait -RedirectStandardOutput "$tmp\out.txt" -RedirectStandardError "$tmp\err.txt"
  $dom = Get-Content "$tmp\out.txt" -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
  $m = [regex]::Match([string]$dom, '(?s)<pre id="out">(.*?)</pre>')
  $text = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
  $lines = @($text -split "`n" | Where-Object { $_ -match '^(ok|FAIL) ' })
  $lines | ForEach-Object { '  ' + $_ }
  $pass += @($lines | Where-Object { $_ -match '^ok' }).Count; $fail += @($lines | Where-Object { $_ -match '^FAIL' }).Count
  if ($text -notmatch 'DONE') { '  FAIL  the page test did not finish'; $fail++ }
  Assert-RigFree -Where 'picture'
  $png = Join-Path $shots 'races-highlights.png'; Remove-Item $png -ErrorAction SilentlyContinue
  Start-Process -FilePath $chrome -ArgumentList ($common + @('--virtual-time-budget=2500', "--screenshot=$png", (Page 's' ''))) -NoNewWindow -Wait -RedirectStandardError "$tmp\err-s.txt" -RedirectStandardOutput "$tmp\so-s.txt"
  if (Test-Path $png) { $pass++; "  ok    picture: $png" } else { $fail++; '  FAIL  no picture' }
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
