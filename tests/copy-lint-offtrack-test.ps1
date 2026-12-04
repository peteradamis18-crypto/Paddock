# copy-lint-offtrack-test.ps1 - the OFF-TRACK mode of the copy lint (W5-6: RIG, REVIEW, HOME); the race page's mode is testspy-lint-test.ps1 (W2-5). Kept as two files at the merge.
﻿# copy-lint-test.ps1 - offline: no sentences on Peter's screens (docs/rework/PLAN.md section 10 item 10, Peter 2026-11-14: "remove
# sentences and slop from the app"). Headless Chrome draws every fixture state of a page inside its own test's fixture shell and the
# lint reads every visible piece of text on the page. Nothing reaches the real irdash.
#   Mode 1, the race page (screens he sees while driving: numbers and one-word labels only): card W2-5 adds it to this file.
#   Mode 2, off-track pages (W5-6): RIG, REVIEW (W2: every REVIEW file: the card, the laps screen, the progress band, MORE DATA) and HOME;
#   F2: the iPhone app (every screen of tests\phone-layout.js) and Friends on the top screen (setup, typing, in the car, record, best, podium).
#   S1/I13: RACES (its states and the shell's banners: RESTARTING, OFFLINE, OLD DATA, KIDS, the tow wait), Friends mode (v2/guest.*) and
#   the phone (dash/www/phone), the last two through the pretend irdash on 10641 (DevTools 10643).
#   On every state of each:
#     - no text over 8 words (a word has a letter in it; numbers, their units (s, m, mph, fps, ...) and the dots between labels do not count)
#     - no element with two sentences (two full stops)
#     - no "you" / "your"
#     Let be: the Doctor's own words (HOME marks them data-copy="doctor") and RIG's nightly log line (.rg-night). REVIEW's pace line is no
#     longer let be (W2: it is AVG / FIELD stat pairs now).
# Prints one ok / FAIL line per page state, then the count.
#   powershell -ExecutionPolicy Bypass -File tests\copy-lint-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'dash\www\app'
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { '  FAIL  Chrome not found'; exit 1 }
'Copy lint (W5-6: off-track pages)'
$pass = 0; $fail = 0
function Section($t) { Assert-RigFree -Where $t; $t }
$utf8 = New-Object Text.UTF8Encoding($false)
$tmp = Join-Path $env:TEMP ('copy-lint-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
# headless Chrome's window has a 16 x 95 px frame: this window size gives the page the top screen's 1920 x 1080
$common = @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$tmp\prof", '--allow-file-access-from-files', '--window-size=1936,1175', '--hide-scrollbars', '--force-device-scale-factor=1', '--virtual-time-budget=8000', '--dump-dom')

# the lint, run inside each page once it has drawn
$lint = @'
<script>
window.__run = async () => {
  await new Promise(r => setTimeout(r, 1500));
  const out = [];
  const vis = e => !e.closest('[hidden]') && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden';
  const UNITS = /^(s|m|L|mph|km\/h|fps|°F|°C|GB|ms)$/;      // numbers and their units are not words
  const words = t => t.split(/\s+/).map(w => w.replace(/^[^A-Za-z0-9°]+|[^A-Za-z0-9°]+$/g, '')).filter(w => /[A-Za-z]/.test(w) && !UNITS.test(w)).length;
  const own = e => [...e.childNodes].some(n => n.nodeType === 3 && n.textContent.trim());
  let seen = 0;
  for (const e of document.querySelectorAll('#page *')) {
    if (/^(SCRIPT|STYLE)$/.test(e.tagName) || e.closest('svg') || !own(e) || !vis(e)) continue;
    if (e.closest('[data-copy], .rg-night')) continue;               // the Doctor's own words, the nightly log line
    const t = e.textContent.replace(/\s+/g, ' ').trim(); seen++;
    if (words(t) > 8) out.push('over 8 words: "' + t + '"');
    if ((t.match(/[A-Za-z0-9)…][.!?](?=\s|$)/g) || []).length >= 2) out.push('two sentences: "' + t + '"');
    if (/\byou(r|rs|'re)?\b/i.test(t)) out.push('"you": "' + t + '"');
  }
  if (!seen) out.push('no text on the page');
  const o = document.getElementById('out'); o.textContent = 'LINT ' + seen + '\n' + out.join('\n') + '\nDONE'; o.hidden = false;
};
</script>
'@

function Lint([string]$page, [string]$state, [string]$file) {
  $null = Start-Process -FilePath $chrome -ArgumentList ($common + @('file:///' + ($file -replace '\\', '/'))) -NoNewWindow -PassThru -Wait -RedirectStandardOutput "$file.out" -RedirectStandardError "$file.err"
  $dom = Get-Content "$file.out" -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
  $m = [regex]::Match([string]$dom, '(?s)<pre id="out"[^>]*>(.*?)</pre>')
  $text = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
  if ($text -notmatch 'DONE') { $script:fail++; "  FAIL  $page $state`: the page did not finish drawing"; return }
  $bad = @($text -split [char]10 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^(LINT \d+|DONE)$' })
  $n = [regex]::Match($text, 'LINT (\d+)').Groups[1].Value
  if ($bad.Count -eq 0) { $script:pass++; "  ok    $page $state ($n lines of text, none a sentence)" }
  else { $script:fail++; "  FAIL  $page $state`: " + ($bad -join ' | ') }
}
# W2: pages that load modules on demand (REVIEW's laps screen and MORE DATA) are read on the clock through DevTools: under
# --virtual-time-budget their dynamic imports stalled and the page never drew. Same lint, same verdict lines.
. (Join-Path $PSScriptRoot 'tools\cdp-lib.ps1')
function LintCdp([string]$page, [string]$state, [string]$file) {
  $text = ''
  try {
    Cdp-Open ('file:///' + ($file -replace '\\', '/')) 1920 1080 -Port 10135 -Extra @('--allow-file-access-from-files')
    $null = Wait-Until "/DONE/.test((document.getElementById('out') || {}).textContent || '')" 60
    $text = [string](Cdp-Eval "(document.getElementById('out') || {}).textContent || ''")
  } finally { Cdp-Close }
  if ($text -notmatch 'DONE') { $script:fail++; "  FAIL  $page $state`: the page did not finish drawing"; return }
  $bad = @($text -split [char]10 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^(LINT \d+|DONE)$' })
  $n = [regex]::Match($text, 'LINT (\d+)').Groups[1].Value
  if ($bad.Count -eq 0) { $script:pass++; "  ok    $page $state ($n lines of text, none a sentence)" }
  else { $script:fail++; "  FAIL  $page $state`: " + ($bad -join ' | ') }
}

Section '0. the lint itself'
# the old words must fail it, the Doctor's own words must not
$f = "$tmp\self.html"
[IO.File]::WriteAllText($f, '<!doctype html><html><head><meta charset="utf-8"></head><body><main id="page"><p>You braked 14 m earlier than your best lap</p>' +
  '<p>The rig is off. Press RIG ON.</p><p>Turn in at the one hundred metre board and keep it flat</p><p>NEXT TIME · Turn 5 · brake 100 m · 0.31 s</p>' +
  '<p data-copy="doctor">Your spotter is muted. Press SPOTTER to hear it again, then try once more.</p></main><pre id="out" hidden></pre>' + $lint + '<script>window.__run();</script></body></html>', $utf8)
$null = Start-Process -FilePath $chrome -ArgumentList ($common + @('file:///' + ($f -replace '\\', '/'))) -NoNewWindow -PassThru -Wait -RedirectStandardOutput "$f.out" -RedirectStandardError "$f.err"
$t = [Net.WebUtility]::HtmlDecode([regex]::Match([string](Get-Content "$f.out" -Raw -Encoding UTF8), '(?s)<pre id="out"[^>]*>(.*?)</pre>').Groups[1].Value)
$got = @($t -split [char]10 | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^(over|two|")' })
if ($got.Count -eq 3 -and $t -match '"you": "You braked' -and $t -match 'two sentences: "The rig is off' -and $t -match 'over 8 words: "Turn in at' -and $t -notmatch 'spotter|NEXT TIME') { $pass++; '  ok    0. the lint catches "you", two sentences and 9+ words; lets the Doctor''s words and "NEXT TIME · Turn 5 · brake 100 m · 0.31 s" be' }
else { $fail++; '  FAIL  0. the lint itself: ' + ($got -join ' | ') }

# ---------------- mode 1: the race page (card W2-5 writes it here) ----------------

# ---------------- mode 2: off-track pages ----------------
Section '2a. RIG'
$fix = Join-Path $root 'tests\fixtures\rig'
$d = "$tmp\rig"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse $app "$d\app"
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }
$fx = (@('perf-12nov', 'perf-smooth', 'perf-processing') | ForEach-Object { "'$_': " + (& $read "$_.json") }) -join ",`n"
$shell = & $read 'rig-shell.html'
$rigStates = [ordered]@{
  'ready' = "{ state: 'ready', perf: 'perf-12nov', online: true, opts: {} }"; 'one-fault' = "{ state: 'deck-down', perf: 'perf-12nov', online: true, opts: {} }"
  'two-faults' = "{ state: 'two-faults', perf: 'perf-12nov', online: true, opts: {} }"; 'in-session' = "{ state: 'in-session', perf: 'perf-12nov', online: true, opts: {} }"
  'checking' = "{ state: 'checking', perf: 'perf-12nov', online: true, opts: {} }"; 'not-installed' = "{ state: 'not-installed', perf: 'perf-smooth', online: true, opts: {} }"
  'last-smooth' = "{ state: 'iracing-open', perf: 'perf-smooth', online: true, opts: {} }"; 'last-processing' = "{ state: 'ready', perf: 'perf-processing', online: true, opts: {} }"
  'perf-fails' = "{ state: 'ready', perf: 'fail', online: true, opts: {} }"; 'quiet-on' = "{ state: 'quiet-on', perf: 'perf-12nov', online: true, opts: {} }"
  'quiet-off' = "{ state: 'quiet-off', perf: 'perf-12nov', online: true, opts: {} }"; 'ac-off' = "{ state: 'ac-off', perf: 'perf-12nov', online: true, opts: {} }"
  'offline' = "{ state: 'deck-down', perf: 'perf-12nov', online: false, opts: {} }"; 'offline-stale' = "{ state: 'ready', perf: 'perf-12nov', online: true, opts: {}, stale: true }"
  # G2: the structured night check, the disk and YouTube rows from /api/library (a low disk, a failed read)
  'night-fixed' = "{ state: 'night-fixed', perf: 'perf-12nov', online: true, opts: {} }"; 'night-found' = "{ state: 'night-found', perf: 'perf-12nov', online: true, opts: {} }"
  'low-disk' = "{ state: 'ready', perf: 'perf-smooth', online: true, opts: {}, lib: 'low' }"; 'library-fails' = "{ state: 'ready', perf: 'perf-12nov', online: true, opts: {}, lib: 'fail' }"
}
foreach ($s in $rigStates.Keys) {
  $f = "$d\app\lint-$s.html"
  [IO.File]::WriteAllText($f, $shell.Replace('/*FX*/', $fx).Replace('/*SETUP*/', 'window.__setup = ' + $rigStates[$s] + ';').Replace('<!--RUN-->', $lint), $utf8)
  Lint 'RIG' $s $f
}

Section '2b. REVIEW (the card)'
$fix = Join-Path $root 'tests\fixtures\review'
$d = "$tmp\review"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse $app "$d\app"
Copy-Item -Force (Join-Path $fix 'map-stub.js') "$d\app\lib\map.js"
Copy-Item -Force (Join-Path $fix 'sub-stub.js') "$d\app\pages\review-laps.js"
Copy-Item -Force (Join-Path $fix 'sub-stub.js') "$d\app\pages\review-progress.js"
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }
$fx = (@('card-practice-8', 'card-practice-2', 'card-race', 'card-nolap', 'card-working') | ForEach-Object { "'$_': " + (& $read "$_.json") }) -join ",`n"
$shell = & $read 'card-shell.html'
$rvStates = [ordered]@{
  'practice-8' = "window.__setup = { fx: 'card-practice-8', online: true, opts: {} };"; 'practice-2' = "window.__setup = { fx: 'card-practice-2', online: true, opts: {} };"
  'race' = "window.__setup = { fx: 'card-race', online: true, opts: {} };"; 'race-watch' = "window.__setup = { fx: 'card-race', online: true, opts: {}, watch: '.cr-watch' };"
  'nolap' = "window.__setup = { fx: 'card-nolap', online: true, opts: {} };"; 'working' = "window.__setup = { fx: 'card-working', online: true, opts: {} };"
  'offline' = "window.__setup = { fx: 'card-practice-8', online: false, opts: {} };"; 'offline-stale' = "window.__setup = { fx: 'card-practice-8', online: true, opts: {}, stale: true };"
  'no-clip' = "window.__setup = { fx: 'card-practice-8', online: true, opts: {} }; window.__fx['card-practice-8'].cards[0].clip = null;"
  # W2: a race with no clips, the race the live 3.1 bug came from (first card T9a, clean air T12b), MORE DATA's two labels
  'race-no-clips' = "window.__setup = { fx: 'card-race', online: true, opts: {} }; window.__fx['card-race'].race.corners.forEach(c => { c.clip = null; }); window.__fx['card-race'].race.cleanAir.clip = null;"
  'race-cards' = "window.__setup = { fx: 'card-race', online: true, opts: {} }; window.__fx['card-race'].cards = window.__fx['card-practice-8'].cards; window.__fx['card-race'].race.cleanAir.corner.label = 'T12b';"
  'more-no-lap-open' = "window.__setup = { fx: 'card-practice-8', online: true, opts: { screen: 'more' } };"
  'more-no-full-lap' = "window.__setup = { fx: 'card-nolap', online: true, opts: { screen: 'more', id: 'x.ibt' } };"
}
foreach ($s in $rvStates.Keys) {
  $f = "$d\app\lint-$s.html"
  [IO.File]::WriteAllText($f, $shell.Replace('/*FX*/', $fx).Replace('/*SETUP*/', $rvStates[$s]).Replace('<!--RUN-->', $lint), $utf8)
  if ($s -like 'more-*') { LintCdp 'REVIEW' $s $f } else { Lint 'REVIEW' $s $f }
}

Section '2b2. REVIEW: the laps screen (W2)'
$lf = Join-Path $root 'tests\fixtures\review\laps'
$d = "$tmp\laps"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse $app "$d\app"
Copy-Item (Join-Path $lf 'make-pwb.js') "$d\app\make-pwb.js"
$read = { param($n) [IO.File]::ReadAllText((Join-Path $lf $n), [Text.Encoding]::UTF8).Trim() }
$fx = 'two: ' + (& $read 'review-two.json') + ', one: ' + (& $read 'review-one.json') + ', ever: ' + (& $read 'review-ever.json') +
  ', nolap: ' + (& $read 'review-nolap.json') + ', working: ' + (& $read 'review-working.json') + ', corners: ' + (& $read 'corners.json')
$shell = (& $read 'shell.html').Replace('/*OUTLINE*/ null', [IO.File]::ReadAllText((Join-Path $root 'dash\maps\t127-roadatlanta-full.json'), [Text.Encoding]::UTF8).Trim())
$lapStates = [ordered]@{ 'two-laps' = "window.__state = 'two';"; 'show-turn-5' = "window.__state = 'two'; window.__opts = { corner: 5 };"; 'this-lap-only' = "window.__state = 'one';"
  'best-here' = "window.__state = 'ever';"; 'no-full-lap' = "window.__state = 'nolap';"; 'working' = "window.__state = 'working';"; 'offline' = "window.__state = 'two'; window.__offline = true;"
  'pair-working' = "window.__state = 'two'; window.__pairWorking = true;" }
foreach ($s in $lapStates.Keys) {
  $f = "$d\app\lint-$s.html"
  [IO.File]::WriteAllText($f, $shell.Replace('/*FX*/', $fx).Replace('/*SETUP*/', $lapStates[$s]).Replace('<!--RUN-->', $lint), $utf8)
  LintCdp 'REVIEW LAPS' $s $f
}

Section '2b3. REVIEW: the progress band (W2)'
$d = "$tmp\prog"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse $app "$d\app"
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }
$fx = "four: $(& $read 'progress-four.json'), two: $(& $read 'progress-two.json'), first: $(& $read 'progress-first.json'), none: $(& $read 'progress-none.json')"
# the lint reads #page: the band's host goes inside one (the shell's stand-in plan line above it is not the band's own words)
$shell = (& $read 'progress-shell.html').Replace('<div id="host"></div>', '<main id="page"><div id="host"></div></main>')
foreach ($s in 'four', 'two', 'first', 'none', 'fail') {
  $f = "$d\app\lint-$s.html"
  [IO.File]::WriteAllText($f, $shell.Replace('/*FX*/', $fx).Replace("(location.hash || '#four').slice(1)", "'$s'").Replace('<!--RUN-->', $lint + '<script>{ const r = window.__run; window.__run = () => { window.__mount(window.__name); return r(); }; }</script>'), $utf8)
  Lint 'REVIEW PROGRESS' $s $f
}

Section '2c. HOME'
$fix = Join-Path $root 'tests\fixtures\home'
$d = "$tmp\home"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse $app "$d\app"
Copy-Item -Force (Join-Path $fix 'clock-stub.js') "$d\app\lib\clock.js"
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }
# /official from irdash's own code, as tests\home-test.ps1 makes it (Sat 14 Nov 12:30 UTC)
$fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$ou = Join-Path $tmp 'official-unit.exe'
$null = & "$fw\csc.exe" -nologo -nowarn:0649 -r:System.Web.Extensions.dll "-out:$ou" "$root\tests\official-unit.cs" "$root\dash\src\officialcore.cs" "$root\dash\src\official.cs" 2>&1
$ofJson = ''
if (Test-Path $ou) { New-Item -ItemType Directory -Force "$tmp\ofroot" | Out-Null; $ofJson = ((& $ou homefx "$tmp\ofroot" '2026-11-14T12:30:00Z') | Where-Object { $_ -like 'JSON *' } | Select-Object -First 1) -replace '^JSON ', '' }
if ($ofJson -notmatch '"loaded":true') { $fail++; '  FAIL  HOME: /official could not be made from the server code' }
else {
  $fx = 'official: ' + $ofJson + ', library: ' + (& $read 'library.json') + ', home: ' + (& $read 'home.json') + ', state: ' + (& $read 'state.json')
  $shell = & $read 'shell.html'
  $statesJs = & $read 'states.js'
  foreach ($s in 'rig-off', 'rig-on-idle', 'race-soon', 'session-garage', 'offline', 'kids', 'after-drive', 'after-practice', 'rig-problem') {
    $setup = $statesJs + "`nwindow.__base = JSON.stringify(window.__fx);`ntry { sessionStorage.clear(); } catch (e) { }`nwindow.__setups['$s'](window.__fx);"
    $f = "$d\app\lint-$s.html"
    [IO.File]::WriteAllText($f, $shell.Replace('/*FX*/', $fx).Replace('/*SETUP*/', $setup).Replace('<!--RUN-->', $lint), $utf8)
    Lint 'HOME' $s $f
  }
}

# ---------------- F2 (2026-12-03): the phone and Friends (findings-next I11, I12; I13 lists them for S1: whichever merges second keeps one block) ----------------
# The same lint, read through DevTools on the clock (the phone's screens are drawn by tests\phone-layout.js's fixtures, Friends by Guest.take).
# The phone's root is #app (its whole shell: strip, page, main button, tabs); Friends draws into #guest and its celebrations into #gcele.
function LintF2([string]$page, [string]$state, [string]$file) {
  $text = ''
  try {
    # a busy PC can be slow to start a headless Chrome: one more try before the state counts as not drawn
    try { Cdp-Open ('file:///' + ($file -replace '\\', '/')) 1920 1080 -Port 10882 -Extra @('--allow-file-access-from-files') }
    catch { Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | Where-Object { $_.CommandLine -like '*--remote-debugging-port=10882*' } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }; Start-Sleep -Seconds 2; Cdp-Open ('file:///' + ($file -replace '\\', '/')) 1920 1080 -Port 10882 -Extra @('--allow-file-access-from-files') }
    $null = Wait-Until "/DONE/.test((document.getElementById('out') || {}).textContent || '')" 60
    $text = [string](Cdp-Eval "(document.getElementById('out') || {}).textContent || ''")
  } finally { Cdp-Close }
  if ($text -notmatch 'DONE') { $script:fail++; "  FAIL  $page $state`: the page did not finish drawing"; return }
  $bad = @($text -split [char]10 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^(LINT \d+|DONE)$' })
  $n = [regex]::Match($text, 'LINT (\d+)').Groups[1].Value
  if ($bad.Count -eq 0) { $script:pass++; "  ok    $page $state ($n lines of text, none a sentence)" }
  else { $script:fail++; "  FAIL  $page $state`: " + ($bad -join ' | ') }
}
Section '2d. the phone (F2)'
$d = "$tmp\f2"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse $app "$d\app"; Copy-Item -Recurse (Join-Path $root 'dash\www\phone') "$d\phone"
Copy-Item (Join-Path $root 'tests\phone-layout.js') "$d\phone\phone-layout.js"
$phIndex = [IO.File]::ReadAllText((Join-Path $root 'dash\www\phone\index.html'), [Text.Encoding]::UTF8)
$phLint = $lint.Replace("'#page *'", "'#app *'")
foreach ($s in 'home-idle', 'home-off', 'home-lost', 'home-session', 'home-driving', 'drive-keys', 'drive-replay-driving', 'drive-overlays', 'sound', 'setup', 'setup-driving', 'laps-sessions', 'laps-detail', 'laps-videos', 'clip-done', 'pair') {
  $run = '<script src="phone-layout.js"></script>' + $phLint + "<script>window.addEventListener('load', () => setTimeout(async () => { await window.__setScreen('$s'); window.__run(); }, 300));</script></body>"
  $f = "$d\phone\lint-$s.html"
  [IO.File]::WriteAllText($f, $phIndex.Replace('</body>', '<pre id="out" hidden></pre>' + $run), $utf8)
  LintF2 'PHONE' $s $f
}
Section '2e. Friends on the top screen (F2)'
Copy-Item -Recurse (Join-Path $root 'dash\www\v2') "$d\v2"
$gIndex = [IO.File]::ReadAllText((Join-Path $root 'dash\www\v2\guest.html'), [Text.Encoding]::UTF8)
$gLint = $lint.Replace("'#page *'", "'#guest *, #gcele *'")
$gBase = "{ active: true, driverId: 'd2', draft: null, voiceDriver: true, voiceDraft: false, driver: 'Hayden', car: { key: 'gt4', name: 'BMW GT4', full: 'BMW M4 G82 GT4 Evo', aids: 'abs tc' }, track: { key: 'okayama', name: 'OKAYAMA', full: 'Okayama International Circuit' }, wheel: 'light', wheelFeel: 8, wheelOwn: 20, line: true, lineKey: false, coach: true, board: true, lapsFeed: true, times: [{ name: 'Alex', time: 92.871 }, { name: 'Hayden', time: 93.283 }] }"
$gStates = [ordered]@{
  'setup' = "UI.live = () => false; Guest.take($gBase);"
  'setup-no-aids' = "UI.live = () => false; Guest.take(Object.assign($gBase, { car: { key: 'mx5', name: 'MX-5 CUP', full: 'Global Mazda MX-5 Cup', aids: 'none' }, voiceDriver: false, times: [] }));"
  'typing' = "UI.live = () => false; Guest.take(Object.assign($gBase, { draft: 'SAM', voiceDraft: true }));"
  'drive' = "L.v = Object.assign(L.v || {}, { IsOnTrack: 1, LapCurrentLapTime: 42.37, LapLastLapTime: 93.283, LapBestLapTime: 92.871, SessionTime: 1234, SessionTimeRemain: 1e9 }); UI.live = () => true; Guest.take($gBase); Guest.frame();"
  'record' = "UI.live = () => false; Guest.take($gBase); Guest.celebrate({ id: 7, kind: 'record', name: 'Hayden', time: 92.459, car: 'BMW GT4', track: 'OKAYAMA', beat: 'Alex', by: 0.412 });"
  'personal-best' = "UI.live = () => false; Guest.take($gBase); Guest.celebrate({ id: 8, kind: 'pb', name: 'Hayden', time: 93.001, car: 'BMW GT4', track: 'OKAYAMA', by: 0.282 });"
  'podium' = "UI.live = () => false; Guest.take($gBase); Guest.celebrate({ id: 9, kind: 'podium', top: [{ name: 'Alex', time: 92.871, car: 'BMW GT4', track: 'OKAYAMA' }, { name: 'Hayden', time: 93.283, car: 'BMW GT4', track: 'OKAYAMA' }, { name: 'Peter', time: 93.412, car: 'BMW GT4', track: 'OKAYAMA' }] });"
}
foreach ($s in $gStates.Keys) {
  $run = $gLint + "<script>window.addEventListener('load', () => setTimeout(() => { " + $gStates[$s] + " setTimeout(() => window.__run(), 900); }, 300));</script></body>"
  $f = "$d\v2\lint-$s.html"
  [IO.File]::WriteAllText($f, $gIndex.Replace('</body>', '<pre id="out" hidden></pre>' + $run), $utf8)
  LintF2 'FRIENDS' $s $f
}

Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
""

# ---------------- S1 (2026-12-03): RACES, the shell banners, Friends and the phone through the pretend irdash (I13) ----------------
Section '2d. RACES and the shell''s banners (S1/I13)'
# the real shell (app\index.html?page=races) over the RACES fixture of tests\races-page-test.ps1 (tests\tools\races-v2-fixture.ps1:
# a stand-in data and a pretend irdash behind fetch); the banners are the shell's own words, set through ShellBanner
. (Join-Path $root 'tests\tools\races-v2-fixture.ps1')
$d = "$tmp\races"; New-Item -ItemType Directory -Force "$d\thumbs" | Out-Null
New-RacesThumbs "$d\thumbs"
$rstub = Get-RacesStub
$isrc = [IO.File]::ReadAllText((Join-Path $app 'index.html'))
$base = '<base href="file:///' + ($app -replace '\\', '/') + '/">'
$thumbs = 'file:///' + ("$d\thumbs\" -replace '\\', '/')
$click = { param($js) "setTimeout(() => { const c = s => document.querySelector(s).dispatchEvent(new MouseEvent('click', { bubbles: true })); $js }, 600);" }
$raceStates = [ordered]@{
  'list'            = ''
  'practice-tab'    = (& $click "c('.tab[data-tab=""pq""]');")
  'open-card'       = (& $click "c('.card[data-id=""r1""]');")
  'open-practice'   = (& $click "c('.tab[data-tab=""all""]'); c('.card[data-id=""p1""]');")
  'select'          = (& $click "c('#selBtn'); c('.card[data-id=""r1""]'); c('.card[data-id=""r4""]');")
  'sign-in'         = "window.__fx.youtube.signedIn = false; " + (& $click "c('#selBtn'); c('.card[data-id=""r5""]');")
  'empty'           = 'window.__fx.races = [];'
  'driving'         = (& $click "window.__rig.driving = true; window.__emit('state');")
  # the shell's banners over RACES (I5, I6): restarting, offline after 30 s, the page's own line, kids, the tow wait
  'banner-restarting' = (& $click "window.__rig.online = false; ShellBanner.online(false);")
  'banner-offline'    = (& $click "ShellBanner.restartMs = 0; window.__rig.online = false; ShellBanner.online(false);")
  'banner-old-data'   = (& $click "Shell.pageBanner = 'OFFLINE · OLD DATA'; ShellBanner.draw();")
  'banner-kids'       = (& $click "ShellBanner.kids = { on: true, text: 'KIDS MODE  -  keyboard and deck locked  -  to unlock press KIDS, then HOME' }; ShellBanner.draw();")
  'banner-tow'        = (& $click "ShellBanner.tow = { on: true }; ShellBanner.draw();")
}
foreach ($s in $raceStates.Keys) {
  $f = "$d\lint-$s.html"
  $h = $isrc.Replace('<head>', '<head>' + $base + $rstub + '<script>window.__lintRoot = "#page *, #banner";' + $(if ($s -notlike 'banner-*' -and $raceStates[$s] -notmatch 'setTimeout') { $raceStates[$s] } else { '' }) + '</script>')
  $h = $h.Replace('</body>', '<pre id="out" hidden></pre>' + $lint + '<script>' + $(if ($raceStates[$s] -match 'setTimeout') { $raceStates[$s] } else { '' }) + 'window.__run();</script></body>')
  [IO.File]::WriteAllText($f, $h, $utf8)
  $null = Start-Process -FilePath $chrome -ArgumentList ($common + @('file:///' + ($f -replace '\\', '/') + '?page=races&intro=0&thumbs=' + [uri]::EscapeDataString($thumbs))) -NoNewWindow -PassThru -Wait -RedirectStandardOutput "$f.out" -RedirectStandardError "$f.err"
  $dom = Get-Content "$f.out" -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
  $text = [Net.WebUtility]::HtmlDecode([regex]::Match([string]$dom, '(?s)<pre id="out"[^>]*>(.*?)</pre>').Groups[1].Value)
  if ($text -notmatch 'DONE') { $fail++; "  FAIL  RACES $s`: the page did not finish drawing"; continue }
  $bad = @($text -split [char]10 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^(LINT \d+|DONE)$' })
  $n = [regex]::Match($text, 'LINT (\d+)').Groups[1].Value
  if ($bad.Count -eq 0) { $pass++; "  ok    RACES $s ($n lines of text, none a sentence)" } else { $fail++; "  FAIL  RACES $s`: " + ($bad -join ' | ') }
}

# 2e / 2f: Friends mode (dash\www\v2\guest.*) and the phone (dash\www\phone) are served by the pretend irdash (tests\tools\pretend-irdash,
# never 8199) and read through DevTools: the lint runs in the page's own document. Their cards (F2) own the words; this lists what it finds.
$PPORT = 10641; $PCTL = $PPORT + 1; $PCDP = 10643
$pfx = "$tmp\pfix"; Copy-Item -Recurse (Join-Path $root 'tests\fixtures\irdash') $pfx
$pexe = Join-Path $root 'tests\tools\bin\pretend-irdash.exe'
& (Join-Path $root 'tests\tools\pretend-irdash.ps1') -Port $PPORT -Stop | Out-Null
$null = & (Join-Path $root 'tests\tools\pretend-irdash.ps1') -Port $PPORT -Www (Join-Path $root 'dash\www'); & (Join-Path $root 'tests\tools\pretend-irdash.ps1') -Port $PPORT -Stop | Out-Null
$pret = Start-Process -FilePath $pexe -ArgumentList @("$PPORT", '--fixtures', "`"$pfx`"", '--www', "`"$(Join-Path $root 'dash\www')`"") -WindowStyle Hidden -PassThru
try { $pret.PriorityClass = 'BelowNormal' } catch { }
function PGet($u) { try { return Invoke-RestMethod -Uri $u -TimeoutSec 5 } catch { return $null } }
for ($i = 0; $i -lt 40 -and -not (PGet "http://localhost:$PCTL/__stats"); $i++) { Start-Sleep -Milliseconds 150 }
$lintJs = [regex]::Match($lint, '(?s)<script>(.*)</script>').Groups[1].Value
function LintLive([string]$page, [string]$state, [string]$prep, [string]$rootSel) {
  $text = ''
  try {
    $null = Cdp-Eval $prep
    Start-Sleep -Milliseconds 1500
    $null = Cdp-Eval ("(() => { " + $lintJs + " window.__lintRoot = '" + $rootSel + "'; if (!document.getElementById('out')) { const p = document.createElement('pre'); p.id = 'out'; p.hidden = true; document.body.appendChild(p); } window.__run(); return 1; })()")
    $null = Wait-Until "/DONE/.test((document.getElementById('out') || {}).textContent || '')" 20
    $text = [string](Cdp-Eval "(document.getElementById('out') || {}).textContent || ''")
    $null = Cdp-Eval "(() => { const o = document.getElementById('out'); if (o) { o.hidden = true; o.textContent = ''; } return 1; })()"
  } catch { $text = '' }
  if ($text -notmatch 'DONE') { $script:fail++; "  FAIL  $page $state`: the page did not finish drawing"; return }
  $bad = @($text -split [char]10 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^(LINT \d+|DONE)$' })
  $n = [regex]::Match($text, 'LINT (\d+)').Groups[1].Value
  if ($bad.Count -eq 0) { $script:pass++; "  ok    $page $state ($n lines of text, none a sentence)" }
  else { $script:fail++; "  FAIL  $page $state`: " + ($bad -join ' | ') }
}
try {
  Section '2e. Friends mode (v2/guest.*)'
  $g = '{"active":true,"driver":"Sam","driverId":"sam","voiceDriver":true,"car":{"name":"GR86","full":"Toyota GR86","aids":""},"track":{"name":"Road Atlanta","full":"Road Atlanta Full Course"},"wheel":"light","line":true,"lineKey":true,"coach":true,"board":true,"times":[{"name":"Alex","time":93.2},{"name":"Sam","time":94.1}]}'
  [IO.File]::WriteAllText((Join-Path $pfx 'guest.json'), $g, $utf8)
  $null = PGet ("http://localhost:$PCTL/__push?part=guest&json=" + [uri]::EscapeDataString($g))
  Cdp-Open "http://localhost:$PPORT/v2/guest.html" 1920 1080 -Port $PCDP
  $null = Wait-Until "!!document.getElementById('guest') && document.getElementById('guest').className === 'setup'" 10
  LintLive 'FRIENDS' 'setup' '1' 'body *'
  $null = Cdp-Eval "(() => { const f = { SessionFlags: 4, IsReplayPlaying: 0, IsOnTrack: 1, SessionNum: 0, LapCurrentLapTime: 42.3, SessionTime: 500, Lap: 3, LapDistPct: 0.4, Throttle: 0.8, Brake: 0, LapLastLapTime: 94.1, LapBestLapTime: 93.9 }; window.__fr = setInterval(() => data.emit('frame', Object.assign({}, f)), 66); return 1; })()"
  $null = PGet ("http://localhost:$PCTL/__push?part=rig&json=" + [uri]::EscapeDataString('{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'))
  $null = PGet ("http://localhost:$PCTL/__push?part=guest&json=" + [uri]::EscapeDataString($g.Replace('"coach":true', '"coach":false')))
  $null = Wait-Until "document.getElementById('guest') && document.getElementById('guest').className === 'drive'" 8
  LintLive 'FRIENDS' 'drive' '1' 'body *'
  Cdp-Close
  $null = PGet ("http://localhost:$PCTL/__push?part=rig&json=" + [uri]::EscapeDataString('{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'))

  Section '2f. the phone (dash/www/phone)'
  Cdp-Open "http://localhost:$PPORT/phone/" 393 852 -Port $PCDP
  Start-Sleep -Seconds 2
  LintLive 'PHONE' 'not paired (the pretend irdash has no phone routes)' '1' 'body *'
  Cdp-Close
} finally {
  Cdp-Close
  if ($pret) { Stop-Process -Id $pret.Id -Force -ErrorAction SilentlyContinue }
}

Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
""
"$pass passed, $fail failed."
if ($fail -gt 0) { exit 1 }
