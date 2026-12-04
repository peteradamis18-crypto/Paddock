# pages-lint-test.ps1 (W11-B) - offline: one house style for the words on the four door pages (HOME, RACES, REVIEW, RIG).
# Peter, 14 Nov: "numbers and labels, not sentences". copy-lint-test.ps1 / copy-lint-offtrack-test.ps1 look for sentences
# (over 3 / 8 words); this one is the typography of every visible text node, PLAN section 16:
#   1. no full stop at the end of a text node
#   2. no node over six words (a word = a token with a letter or digit; the dots between labels do not count), unless on the allowlist
#   3. one dash only: the en dash (U+2013), the one "no value" mark (Fmt.none). No U+2014, no U+2012, no U+2015, no spaced hyphen, no "--"
#   4. the middle dot (U+00B7) is the only separator: no " | ", " / ", bullets, no en dash between two words
#   5. a lap time has exactly three decimals (m:ss.fff)
#   6. a label node (what Peter sees in capitals) has no lowercase letter, except the allowlist: the x on incidents (8x), iR, and the
#      units after a number (s, m, L, mph, fps, ...)
#   7. source: no U+2014 anywhere under dash\www\app (js and css), neither the character nor its backslash-u escape
# The pages are drawn exactly as copy-lint-offtrack-test.ps1 draws them (their fixtures, headless Chrome, a pretend irdash behind fetch;
# nothing reaches the real irdash, no port is opened). A page node is read from the DOM after it has drawn; the rules run here.
# An allowlisted case in a file this card does not own is marked  W11-B: carry to the owner  and listed in the report.
# Bite check: a copy of a fixture with a sentence injected must fail on exactly that node.
#   powershell -ExecutionPolicy Bypass -File tests\pages-lint-test.ps1 [-Dump]     (-Dump writes every node to tests\last\pages-lint-nodes.txt)
param([switch]$Dump)
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'dash\www\app'
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { '  FAIL  Chrome not found'; exit 1 }
'Pages lint (W11-B: HOME, RACES, REVIEW, RIG)'
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$utf8 = New-Object Text.UTF8Encoding($false)
$tmp = Join-Path $env:TEMP ('pages-lint-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
$lastDir = Join-Path $root 'tests\last'; New-Item -ItemType Directory -Force $lastDir | Out-Null
$allNodes = New-Object System.Collections.Generic.List[string]
# headless Chrome's window has a 16 x 95 px frame: this window size gives the page the top screen's 1920 x 1080
$common = @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$tmp\prof", '--allow-file-access-from-files', '--window-size=1936,1175', '--hide-scrollbars', '--force-device-scale-factor=1', '--virtual-time-budget=8000', '--dump-dom')

$DOT = [string][char]0x00B7; $EN = [string][char]0x2013; $EM = [string][char]0x2014
# figure dash, em dash, horizontal bar; the bullets and the pipe are not separators here either (kept as char codes: this file stays ASCII)
$BadDashRx = '[' + [char]0x2012 + [char]0x2014 + [char]0x2015 + ']'
$BulletRx = '[|' + [char]0x2022 + [char]0x25CF + [char]0x2023 + ']'

# ---------------- the rules (on a node's text; rendered = what Peter sees, after CSS text-transform) ----------------
# the lowercase a label may keep: the x of "8x", iR, and a unit right after a number
$UnitRx = '(?<=\d)\s?(?:s|m|L|h|min|mph|kph|fps|ms|GB|MB|kg|km|km/h|st|nd|rd|th|x)(?![A-Za-z])'
function Words([string]$t) { @(($t -split '\s+') | Where-Object { $_ -match '[A-Za-z0-9]' }) }
function Rules($n) {
  $t = [string]$n.t; $r = [string]$n.r; $why = New-Object System.Collections.Generic.List[string]
  if ($t -match '\.$') { $why.Add('full-stop') }
  if ((Words $t).Count -gt 6) { $why.Add('over-six-words') }
  if ($r -match $BadDashRx -or $r -match '(^|\s)-(\s|$)|--|[A-Za-z]-$') { $why.Add('wrong-dash') }   # a lone or spaced hyphen, a doubled one, "P-" (a hyphen as "no value")
  if ($r -match '\s[|/\\]\s' -or $r -match $BulletRx -or $r -match "[A-Za-z0-9\)]\s$EN\s[A-Za-z0-9\(]") { $why.Add('wrong-separator') }
  foreach ($m in [regex]::Matches($r, '\d+:\d\d\.(\d+)')) { if ($m.Groups[1].Value.Length -ne 3) { $why.Add('lap-decimals'); break } }
  if ($n.label) {
    $x = [regex]::Replace($r, $UnitRx, ''); $x = [regex]::Replace($x, '\biR\b', '')
    if ($x -cmatch '[a-z]') { $why.Add('label-lowercase') }
  }
  return $why
}
# the allowlist: page, the node's rendered text (regex, whole node), the rules it may break, and why. Nothing else is let be.
$Allow = @(
  @{ page = 'RIG'; text = '.*'; cls = 'rg-night'; rules = 'full-stop,over-six-words,label-lowercase'; why = "RIG's nightly log line is irdash's own report" }
  # W11-B: carry to the owner (review.js): the header line of the card has the car, the kind and the date as ONE node, 7 tokens
  @{ page = 'REVIEW'; text = "[A-Z0-9 ]+ $DOT (PRACTICE|RACE|TEST DRIVE) $DOT [A-Z]{3} \d+ [A-Z]{3} \d\d:\d\d"; rules = 'over-six-words'; why = 'review.js head line: car, kind, date in one node (7 tokens)' }
  # W11-B: carry to the owner (review.js): the "vs" line of the card: best lap, date, track temperature, fuel as ONE node
  @{ page = 'REVIEW'; text = "VS \d:\d\d\.\d{3} $DOT \d+ [A-Z]{3} $DOT TRACK .* $DOT \d+ L FUEL"; rules = 'over-six-words'; why = 'review.js comparison line: lap, date, track temperature, fuel in one node' }
  @{ page = '*'; text = '.*'; cls = 'doctor'; rules = 'full-stop,over-six-words,label-lowercase'; why = "the Doctor's own words (data-copy=doctor)" }
)
function Allowed($page, $n, $rule) {
  foreach ($a in $Allow) {
    if ($a.page -ne '*' -and $a.page -ne $page) { continue }
    if ((',' + $a.rules + ',') -notlike "*,$rule,*") { continue }
    if ($a.cls -and -not ($n.c -split ' ' -contains $a.cls) -and -not ($a.cls -eq 'doctor' -and $n.doc)) { continue }
    if ($n.t -notmatch ('^(?:' + $a.text + ')$')) { continue }
    return $true
  }
  return $false
}

# ---------------- the collector, run inside each page once it has drawn ----------------
# one record per visible text node: t (the text), r (rendered: text-transform applied), c (the element's classes), label (it shows as
# capitals: a label, not a name or a figure), doc (the Doctor's words)
$collect = @'
<script>
window.__run = async () => {
  await new Promise(r => setTimeout(r, 1500));
  const recs = [];
  const roots = [...document.querySelectorAll(window.__lintRoot || '#page')];
  for (const rt of roots) {
    const w = document.createTreeWalker(rt, NodeFilter.SHOW_TEXT);
    while (w.nextNode()) {
      const n = w.currentNode, el = n.parentElement; if (!el) continue;
      if (/^(SCRIPT|STYLE|PRE)$/.test(el.tagName) || el.closest('[hidden]') || el.closest('#out')) continue;
      const t = n.nodeValue.replace(/\s+/g, ' ').trim(); if (!t) continue;
      const cs = getComputedStyle(el); if (cs.visibility === 'hidden' || cs.display === 'none') continue;
      if (!el.getClientRects().length) continue;
      const tt = cs.textTransform, r = tt === 'uppercase' ? t.toUpperCase() : tt === 'lowercase' ? t.toLowerCase() : t;
      // a label shows in capitals (its CSS or its own text) and holds letters: names (Road Atlanta, a driver) keep their case
      const letters = r.replace(/[^A-Za-z]/g, ''), caps = letters.replace(/[^A-Z]/g, '');
      const label = (tt === 'uppercase') || (letters.length >= 2 && caps.length / letters.length >= 0.6);
      recs.push({ t, r, c: (typeof el.className === 'string' ? el.className : (el.className.baseVal || '')), label, doc: !!el.closest('[data-copy]') });
    }
  }
  const o = document.getElementById('out'); o.textContent = 'NODES ' + JSON.stringify(recs) + '\nDONE'; o.hidden = false;
};
</script>
'@

function Collect([string]$file, [string]$query = '') {
  $null = Start-Process -FilePath $chrome -ArgumentList ($common + @('file:///' + ($file -replace '\\', '/') + $query)) -NoNewWindow -PassThru -Wait -RedirectStandardOutput "$file.out" -RedirectStandardError "$file.err"
  $dom = Get-Content "$file.out" -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
  $m = [regex]::Match([string]$dom, '(?s)<pre id="out"[^>]*>(.*?)</pre>')
  $text = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
  if ($text -notmatch 'DONE') { return $null }
  $j = [regex]::Match($text, '(?s)NODES (.*?)\nDONE').Groups[1].Value
  # Windows PowerShell 5.1 hands a JSON array back as ONE object: walk it into a list
  try { $list = New-Object System.Collections.ArrayList; foreach ($x in (ConvertFrom-Json $j)) { [void]$list.Add($x) }; return , $list } catch { return $null }
}
# one page state: draw it, read the nodes, apply the rules; the allowlisted cases of each page are counted and listed at the end
$script:allowed = New-Object System.Collections.Generic.List[string]
function CheckPage([string]$page, [string]$state, [string]$file, [string]$query = '') {
  $nodes = Collect $file $query
  if ($null -eq $nodes) { $script:fail++; Write-Host "  FAIL  $page $state`: the page did not finish drawing"; return }
  $bad = New-Object System.Collections.Generic.List[string]
  foreach ($n in $nodes) {
    $script:allNodes.Add("$page $state | $($n.c) | $($n.t)")
    foreach ($rule in (Rules $n)) {
      if (Allowed $page $n $rule) { $key = "$page | $($n.t) | $rule"; if (-not $script:allowed.Contains($key)) { $script:allowed.Add($key) }; continue }
      $bad.Add("$rule`: `"$($n.t)`"")
    }
  }
  if ($nodes.Count -eq 0) { $bad.Add('no text on the page') }
  if ($bad.Count -eq 0) { $script:pass++; Write-Host "  ok    $page $state ($($nodes.Count) text nodes, all in house style)" }
  else { $script:fail++; Write-Host ("  FAIL  $page $state`: " + (($bad | Select-Object -Unique) -join ' | ')) }
}

# ---------------- 0. the rules themselves ----------------
Section '0. the rules bite'
function Probe($t, $label = $false, $r = $null) { if ($null -eq $r) { $r = $t }; return ((Rules @{ t = $t; r = $r; label = $label; c = ''; doc = $false }) -join ',') }
ok '0. a full stop at the end' ((Probe 'Press START.') -eq 'full-stop')
ok '0. over six words' ((Probe 'ONE TWO THREE FOUR FIVE SIX SEVEN') -like '*over-six-words*' -and (Probe 'ONE TWO THREE FOUR FIVE SIX') -eq '')
ok '0. the em dash and a spaced hyphen, not the en dash' ((Probe "PB $EM") -eq 'wrong-dash' -and (Probe 'PB - 3') -eq 'wrong-dash' -and (Probe "PB $EN $DOT 3 drives") -eq '' -and (Probe $EN) -eq '')
ok '0. only the middle dot separates' ((Probe 'A | B') -eq 'wrong-separator' -and (Probe 'A / B') -eq 'wrong-separator' -and (Probe "ROAD ATLANTA $EN GR86") -eq 'wrong-separator' -and (Probe "ROAD ATLANTA $DOT GR86" $true) -eq '')
ok '0. a lap time has three decimals' ((Probe '1:33.83') -eq 'lap-decimals' -and (Probe '1:33.8321') -eq 'lap-decimals' -and (Probe '1:33.832') -eq '' -and (Probe '+6.3 S') -eq '')
ok '0. a label has no lowercase, but 8x, iR and units' ((Probe 'Last race' $true) -eq 'label-lowercase' -and (Probe 'INCIDENTS 8x' $true) -eq '' -and (Probe '+12 iR' $true) -eq '' -and (Probe 'AVG FPS 104 fps' $true) -eq '' -and (Probe 'RACE 14 laps' $true) -eq 'label-lowercase')

# ---------------- 7. source: no em dash anywhere under dash\www\app ----------------
Section '7. source: no U+2014 under dash\www\app'
$srcBad = @()
foreach ($f in (Get-ChildItem $app -Recurse -Include *.js, *.css)) {
  $s = [IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8); $i = 0
  foreach ($line in ($s -split "`n")) { $i++; if ($line.Contains($EM) -or $line -match '\\u2014' -or $line -match '&mdash;|&#8212;|&#x2014;') { $srcBad += ($f.FullName.Replace($root + '\', '') + ':' + $i) } }
}
ok '7. no em dash (the character, the backslash-u escape or an entity) in any js or css under dash\www\app' ($srcBad.Count -eq 0) ($srcBad -join ', ')

# ---------------- the pages ----------------
Section '2a. RIG'
$fix = Join-Path $root 'tests\fixtures\rig'
$d = "$tmp\rig"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse $app "$d\app"
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }
$fxRig = (@('perf-12nov', 'perf-smooth', 'perf-processing') | ForEach-Object { "'$_': " + (& $read "$_.json") }) -join ",`n"
$shellRig = & $read 'rig-shell.html'
$rigStates = [ordered]@{
  'ready' = "{ state: 'ready', perf: 'perf-12nov', online: true, opts: {} }"; 'one-fault' = "{ state: 'deck-down', perf: 'perf-12nov', online: true, opts: {} }"
  'two-faults' = "{ state: 'two-faults', perf: 'perf-12nov', online: true, opts: {} }"; 'in-session' = "{ state: 'in-session', perf: 'perf-12nov', online: true, opts: {} }"
  'checking' = "{ state: 'checking', perf: 'perf-12nov', online: true, opts: {} }"; 'not-installed' = "{ state: 'not-installed', perf: 'perf-smooth', online: true, opts: {} }"
  'last-smooth' = "{ state: 'iracing-open', perf: 'perf-smooth', online: true, opts: {} }"; 'last-processing' = "{ state: 'ready', perf: 'perf-processing', online: true, opts: {} }"
  'quiet-on' = "{ state: 'quiet-on', perf: 'perf-12nov', online: true, opts: {} }"; 'night-found' = "{ state: 'night-found', perf: 'perf-12nov', online: true, opts: {} }"
  'low-disk' = "{ state: 'ready', perf: 'perf-smooth', online: true, opts: {}, lib: 'low' }"; 'offline' = "{ state: 'deck-down', perf: 'perf-12nov', online: false, opts: {} }"
}
foreach ($s in $rigStates.Keys) {
  $f = "$d\app\lint-$s.html"
  [IO.File]::WriteAllText($f, $shellRig.Replace('/*FX*/', $fxRig).Replace('/*SETUP*/', 'window.__setup = ' + $rigStates[$s] + ';').Replace('<!--RUN-->', $collect), $utf8)
  $null = CheckPage 'RIG' $s $f
}

Section '2b. REVIEW (the card)'
$fix = Join-Path $root 'tests\fixtures\review'
$d = "$tmp\review"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse $app "$d\app"
Copy-Item -Force (Join-Path $fix 'map-stub.js') "$d\app\lib\map.js"
Copy-Item -Force (Join-Path $fix 'sub-stub.js') "$d\app\pages\review-laps.js"
Copy-Item -Force (Join-Path $fix 'sub-stub.js') "$d\app\pages\review-progress.js"
$read = { param($n) [IO.File]::ReadAllText((Join-Path $fix $n), [Text.Encoding]::UTF8).Trim() }
$fxRv = (@('card-practice-8', 'card-practice-2', 'card-race', 'card-nolap', 'card-working') | ForEach-Object { "'$_': " + (& $read "$_.json") }) -join ",`n"
$shellRv = & $read 'card-shell.html'
$rvStates = [ordered]@{
  'practice-8' = "window.__setup = { fx: 'card-practice-8', online: true, opts: {} };"; 'practice-2' = "window.__setup = { fx: 'card-practice-2', online: true, opts: {} };"
  'race' = "window.__setup = { fx: 'card-race', online: true, opts: {} };"; 'race-watch' = "window.__setup = { fx: 'card-race', online: true, opts: {}, watch: '.cr-watch' };"
  'nolap' = "window.__setup = { fx: 'card-nolap', online: true, opts: {} };"; 'working' = "window.__setup = { fx: 'card-working', online: true, opts: {} };"
  'offline' = "window.__setup = { fx: 'card-practice-8', online: false, opts: {} };"
  'race-no-clips' = "window.__setup = { fx: 'card-race', online: true, opts: {} }; window.__fx['card-race'].race.corners.forEach(c => { c.clip = null; }); window.__fx['card-race'].race.cleanAir.clip = null;"
}
foreach ($s in $rvStates.Keys) {
  $f = "$d\app\lint-$s.html"
  [IO.File]::WriteAllText($f, $shellRv.Replace('/*FX*/', $fxRv).Replace('/*SETUP*/', $rvStates[$s]).Replace('<!--RUN-->', $collect), $utf8)
  $null = CheckPage 'REVIEW' $s $f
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
$homeFx = ''
if ($ofJson -notmatch '"loaded":true') { $script:fail++; '  FAIL  HOME: /official could not be made from the server code' }
else {
  $homeFx = 'official: ' + $ofJson + ', library: ' + (& $read 'library.json') + ', home: ' + (& $read 'home.json') + ', state: ' + (& $read 'state.json')
  $shellHome = & $read 'shell.html'
  $statesJs = & $read 'states.js'
  foreach ($s in 'rig-off', 'rig-on-idle', 'race-soon', 'session-garage', 'offline', 'kids', 'after-drive', 'after-practice', 'rig-problem') {
    $setup = $statesJs + "`nwindow.__base = JSON.stringify(window.__fx);`ntry { sessionStorage.clear(); } catch (e) { }`nwindow.__setups['$s'](window.__fx);"
    $f = "$d\app\lint-$s.html"
    [IO.File]::WriteAllText($f, $shellHome.Replace('/*FX*/', $homeFx).Replace('/*SETUP*/', $setup).Replace('<!--RUN-->', $collect), $utf8)
    $null = CheckPage 'HOME' $s $f
  }
}

Section '2d. RACES'
. (Join-Path $root 'tests\tools\races-v2-fixture.ps1')
$d = "$tmp\races"; New-Item -ItemType Directory -Force "$d\thumbs" | Out-Null
New-RacesThumbs "$d\thumbs"
$rstub = Get-RacesStub
$isrc = [IO.File]::ReadAllText((Join-Path $app 'index.html'))
$base = '<base href="file:///' + ($app -replace '\\', '/') + '/">'
$thumbs = 'file:///' + ("$d\thumbs\" -replace '\\', '/')
$click = { param($js) "setTimeout(() => { const c = s => document.querySelector(s).dispatchEvent(new MouseEvent('click', { bubbles: true })); $js }, 600);" }
$raceStates = [ordered]@{
  'list' = ''
  'practice-tab' = (& $click "c('.tab[data-tab=""pq""]');")
  'open-card' = (& $click "c('.card[data-id=""r1""]');")
  'open-practice' = (& $click "c('.tab[data-tab=""all""]'); c('.card[data-id=""p1""]');")
  'select' = (& $click "c('#selBtn'); c('.card[data-id=""r1""]'); c('.card[data-id=""r4""]');")
  'sign-in' = "window.__fx.youtube.signedIn = false; " + (& $click "c('#selBtn'); c('.card[data-id=""r5""]');")
  'empty' = 'window.__fx.races = [];'
}
function RacesFile([string]$s, [string]$name, [string]$stubExtra = '') {
  $f = "$d\$name.html"
  $h = $isrc.Replace('<head>', '<head>' + $base + $rstub + '<script>window.__lintRoot = "#page, #banner";' + $stubExtra + $(if ($s -notmatch 'setTimeout') { $s } else { '' }) + '</script>')
  $h = $h.Replace('</body>', '<pre id="out" hidden></pre>' + $collect + '<script>' + $(if ($s -match 'setTimeout') { $s } else { '' }) + 'window.__run();</script></body>')
  [IO.File]::WriteAllText($f, $h, $utf8); return $f
}
foreach ($s in $raceStates.Keys) {
  $f = RacesFile $raceStates[$s] "lint-$s"
  $null = CheckPage 'RACES' $s $f ('?page=races&intro=0&thumbs=' + [uri]::EscapeDataString($thumbs))
}

# ---------------- the allowlist, as it was used ----------------
Section 'the allowlist as used'
"  allowlisted cases that fired ($($script:allowed.Count)):"
foreach ($a in $script:allowed) { "    $a" }

# ---------------- bite check: a sentence injected into a copy of a fixture fails on exactly that node ----------------
Section 'bite check'
$sentence = 'Your last lap was slower because you braked too early.'
if ($homeFx) {
  # a copy of HOME's pretend /official: the first series name (shown as it is, one node under NEXT) becomes a sentence
  $needle = [regex]::Match($homeFx, '"series":"[^"]*"').Value
  $inj = "$tmp\bite"; New-Item -ItemType Directory -Force $inj | Out-Null; Copy-Item -Recurse $app "$inj\app"
  Copy-Item -Force (Join-Path $root 'tests\fixtures\home\clock-stub.js') "$inj\app\lib\clock.js"
  $setup = $statesJs + "`nwindow.__base = JSON.stringify(window.__fx);`ntry { sessionStorage.clear(); } catch (e) { }`nwindow.__setups['rig-on-idle'](window.__fx);"
  $fxCopy = (New-Object Text.RegularExpressions.Regex ([regex]::Escape($needle))).Replace($homeFx, '"series":"' + $sentence + '"', 1)
  ok 'bite: the fixture copy really holds the sentence' ($fxCopy -ne $homeFx)
  $f = "$inj\app\bite-home.html"
  [IO.File]::WriteAllText($f, $shellHome.Replace('/*FX*/', $fxCopy).Replace('/*SETUP*/', $setup).Replace('<!--RUN-->', $collect), $utf8)
  $nodes = Collect $f
  $hit = @(); $total = 0
  if ($nodes) { $total = $nodes.Count; foreach ($n in $nodes) { foreach ($rule in (Rules $n)) { if (-not (Allowed 'HOME' $n $rule)) { $hit += "$rule`: $($n.t)" } } } }
  $hitNodes = @($hit | ForEach-Object { ($_ -split ': ', 2)[1] } | Select-Object -Unique)
  ok "bite: HOME ($total nodes) fails on exactly the node that holds the sentence" ($hitNodes.Count -eq 1 -and $hitNodes[0] -like '*braked too early.') ($hit -join ' | ')
  ok 'bite: it fails for the sentence''s own faults (a full stop, over six words)' (($hit -join '|') -match 'full-stop' -and ($hit -join '|') -match 'over-six-words')
}

Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
if ($Dump) { [IO.File]::WriteAllLines((Join-Path $lastDir 'pages-lint-nodes.txt'), $allNodes, $utf8) }
"$($script:pass) passed, $($script:fail) failed."
if ($script:fail -gt 0) { exit 1 }
