# AU-1 copy audit: every word on a screen must mean something (docs\COPY-RULES.md).
#   1. every screen in headless Chrome with real data (top-screen pages, Analysis workbench pages, the iPhone app):
#      the visible text is read and checked against the banned patterns
#   2. every text string in the served pages, the phone app, the add-on and the Rig Doctor / share overlay code
#      is checked against the same patterns (the states that are not on screen right now: errors, driving, empty)
#   3. a picture of every screen, tests\shots\audit-<tag>-<screen>.png, and a contact sheet tests\shots\audit-<tag>.png
#   -Tag before   only report (the state before the audit); default 'after' fails on a hit
#   2026-12-06 (Peter: "0 AI tell"): section 2 reads EVERY surface (dash\www app + v2 + phone, the add-on, every dash\src and src .cs
#   string that can reach him, the .cmd windows) against the second table too (first person, reassurance, questions, ellipsis, generic
#   errors, marketing words, hedges, label prefixes, rounding words); 2d reads the docs he reads (USER-GUIDE, NIGHT-*) with the prose
#   table; a soft list (title case, two sentences, Paddock naming itself, a full stop at the end) is written, not failed.
# Needs the deployed irdash (real sessions). Never runs while Peter races (guard.ps1).
param([string]$Tag = 'after', [switch]$NoShots, [switch]$SheetOnly, [switch]$SourceOnly, [switch]$SkipPhone, [string]$OnlyScreen = '')   # -SkipPhone: leave the iPhone app out while its own builder is polishing it
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'guard.ps1')
$needRig = -not $SheetOnly -and -not $SourceOnly
if ($needRig) { Assert-RigFree }
$root = Split-Path -Parent $PSScriptRoot
$api = 'http://localhost:8199'
$shots = Join-Path $PSScriptRoot 'shots'; New-Item -ItemType Directory -Force $shots | Out-Null
$last = Join-Path $PSScriptRoot 'last'; New-Item -ItemType Directory -Force $last | Out-Null
$script:ok = 0; $script:fail = 0
function Check($name, $cond, $detail = '') { if ($cond) { $script:ok++; Write-Output "  ok    $name" } else { $script:fail++; Write-Output "  FAIL  $name $detail" } }
function Section($t) { if ($needRig) { Assert-RigFree -Where $t }; Write-Output ''; Write-Output $t }
function Q($s) { [uri]::EscapeDataString($s) }

# ---- the banned patterns (the table in docs\COPY-RULES.md) ----
$emoji = '[\u2600-\u2604\u2607-\u27BF\u2B50\u2B55]|[\uD83C-\uD83E][\uDC00-\uDFFF]'   # keeps the typographic stars / arrows / triangles used as icons (U+2605, U+2190-21FF, U+25B2-25C0)
$banned = [ordered]@{
  'addresses him'      = "(?i)\byou(?:r|rs|rself|'re|'ve|'ll|’re|’ve|’ll)?\b"
  'greeting'           = '(?i)\bgood (?:morning|afternoon|evening|night)\b|\bwelcome\b|\bready when\b|\bwhen you\b|\bhello\b'
  'filler word'        = '(?i)\b(?:just|simply|quietly|let''s|here''s|insights?|journey|stories|story|by itself|by themselves|automatically)\b'
  'exclamation'        = '[A-Za-z0-9\)\]]!(?:\s|$|["''<])'
  'dash aside'         = '\u2014|[A-Za-z0-9\.\)] \u2013 [A-Za-z]|[a-z]{3,} - [A-Za-z]{3,}'   # a lone en dash is the empty-value mark, not an aside
  'emoji'              = $emoji
  'broken character'   = '[\u00C2\u00C3]'   # raw UTF-8 in a .cs file read as ANSI shows as A-circumflex + dot: write non-ASCII as \u escapes in C#
  'how it is computed' = '(?i)outline from|from your own|sampled \d|explains \d|is the mean|mean over|worked out from|last time here|first time here|as of last'
  # ---- the second table (2026-12-06): Paddock is not a person and does not chat ----
  'first person'       = "(?i)\bI(?:'ll|'m|'ve|'d|â€™ll|â€™m|â€™ve|â€™d)\b|\bI\s+(?:am|will|could|can|cannot|tried|try|found|did|have|had|was|need|think|hope|see|could not|can't|couldn't|won't|don't)\b|\b(?:we|we're|we've|we'll|our|ours|let me|myself)\b"
  'reassurance'        = "(?i)\b(?:one moment|hang on|hold on|please|sorry|don[â€™']t worry|no worries|great|awesome|nice|well done|congrat\w*|enjoy\w*|good luck|happy racing|thank you|thanks for|oops|whoops|uh[- ]oh|hmm+|sure thing|got it|absolutely|of course|certainly|no problem|all done|all set)\b"
  'generic error'      = '(?i)something went wrong|an error occurred|unexpected error|try again later|please try again|contact support|unknown error|\berror:'
  'marketing word'     = '(?i)\b(?:seamless\w*|effortless\w*|elevat\w+|unlock(?:s|ed|ing)? (?:your|the (?:full|true|power|potential)|new|more)|supercharg\w*|delv(?:e|es|ing)|robust|leverag\w+|streamlin\w+|comprehensive|tailored|curated|crafted|stunning|beautiful\w*|powerful|intelligent|AI-powered|powered by|delight\w*|at a glance|next level|game[- ]chang\w+|hassle\w*|in no time|with ease|dive in|explore|discover|empower\w*|personali[sz]ed|customi[sz]ed|your very own|at your fingertips|peace of mind|take control|ultimate|premium|exclusive|immersive|cutting[- ]edge|state[- ]of[- ]the[- ]art|real[- ]time|intuitive|user[- ]friendly|easy to use|more than just|say goodbye|introducing|welcome to|good to go|meet your|experience|smart)\b'
  'hedge'              = '(?i)\b(?:it looks like|looks like|seems?|appears? to|may have|might|possibly|probably|unfortunately|successfully|hopefully|perhaps)\b'
  'label prefix'       = '(?i)^\s*(?:note|tip|pro tip|remember|important|warning|hint|fyi|heads up)\s*[:!-]'
  'ellipsis'           = '\u2026|\.\.\.'
  'etc'                = '(?i)\b(?:etc\.?|and so on|and more|much more)\b'
  'rounding word'      = '(?i)\b(?:about|roughly|approximately|around) \d'
}
# listed in tests\last\copy-audit-soft.txt for a reader's judgment, never a FAIL: the house style is caps for a label or a state and
# sentence case for a word or a line (Leader, Gap to winner), never Title Case; one line is one clause; Paddock does not name itself on
# its own screens (it does on a browser page or a .cmd window, once)
$soft = [ordered]@{
  'title case'      = '^(?:[A-Z][a-z]+ ){2,}[A-Z][a-z]+$'
  'two sentences'   = '[a-z]\.\s+[A-Z][a-z]'
  'names itself'    = '\bPaddock\b'
  'ends in a stop'  = '[a-z]\.$'
}
# exact strings that are right as they are, each with its reason
$allowExact = @{
  'Thanks!'              = "Peter's own chat line (the THANKS key sends it to the other drivers)"
  'Ultimate performance' = "Windows' own name for its power plan (perf.cs reads it back)"
  'High performance'     = "Windows' own name for its power plan"
  'SHUT DOWN?'           = "the YES / NO confirm screen on the deck asks its two-word question; the keys answer it"
  'SSG 8x8 Matrix - Flags Only' = "the SimHub profile's own name (tools\df8-apply.ps1 loads it by name)"
  '"you should"'        = "a detector word in review.js's own copy check (the fault it names), never shown"
}
# strings that are data, never his words: Windows time zone ids, Windows performance counter names (soft notes only)
$softSkipFile = @{ 'realworld.cs' = 'Windows time zone ids'; 'blackbox.cs' = 'Windows performance counter names' }
function Banned-Hits([string]$t) {
  $h = @()
  if ($allowExact.ContainsKey($t.Trim())) { return $h }
  foreach ($k in $banned.Keys) { if ([regex]::IsMatch($t, $banned[$k])) { $h += $k } }
  # a question put to him (Is it muted?) is a tell: state the fact and the action. Only in a text of two words or more that is not a query string
  if ($t -match '\?' -and $t -match '[A-Za-z]{2,}\s+[A-Za-z]{2,}' -and $t -notmatch '[/=&{}\\]') { $h += 'question to him' }
  return $h
}
function Soft-Hits([string]$t) { $h = @(); foreach ($k in $soft.Keys) { if ([regex]::IsMatch($t, $soft[$k])) { $h += $k } }; return $h }
# a string that is code or data, not words he reads: a path, a regex, JSON, an identifier, a file name, a query string, a C# escape
# other than \uXXXX (those are decoded first: "Running \u00B7 all overlays off" is read with its dot)
function Decode-Cs([string]$s) { return [regex]::Replace($s, '\\u([0-9A-Fa-f]{4})', { param($m) [string][char][Convert]::ToInt32($m.Groups[1].Value, 16) }) }
function Code-Like([string]$s) {
  return ($s -match '\\(?!u[0-9A-Fa-f]{4})' -or $s -match '\(\?|://|^[/#.]|^--|^-[a-z]|\.(?:cs|js|json|exe|ps1|cmd|png|jpg|mp4|ibt|ini|txt|md|html|css|dll|log|wav|svg)\b|[A-Za-z0-9]=[A-Za-z0-9"''$]|^\w+(?:/\w+)+$|^[a-z]+(?:[A-Z][a-z0-9]*)+$|^[A-Z][A-Za-z]+(?:\.[A-Z]\w+)+$|\$\d|%[sd]|^\s*[\[\]()]|"\s*:|\{\s*"|^\s*[A-Za-z_]+\s*:\s*\{|\w\|\w.*\|\w|[A-Za-z)] [*/] [A-Za-z(]')
}

# ---- headless Chrome with the DevTools protocol (same harness as home-test, its own port) ----
$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$script:cdp = $null
function Cdp-Open($url, $w = 1920, $h = 1080) {
  $prof = Join-Path $env:TEMP ('audit-test-chrome-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); $port = 9391
  $p = Start-Process -FilePath $chrome -ArgumentList @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$prof", "--remote-debugging-port=$port", "--window-size=$w,$h", '--hide-scrollbars', 'about:blank') -PassThru -WindowStyle Hidden
  try { $p.PriorityClass = 'BelowNormal' } catch { }
  $page = $null
  for ($i = 0; $i -lt 50 -and -not $page; $i++) { Start-Sleep -Milliseconds 200; try { $arr = Invoke-RestMethod "http://127.0.0.1:$port/json"; foreach ($x in $arr) { if ($x.type -eq 'page') { $page = $x; break } } } catch { } }
  if (-not $page) { throw 'headless Chrome did not start' }
  $ws = New-Object System.Net.WebSockets.ClientWebSocket
  $null = $ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
  $script:cdp = @{ ws = $ws; proc = $p; prof = $prof; id = 0; errors = New-Object System.Collections.Generic.List[string] }
  $null = Cdp 'Page.enable' @{}
  $null = Cdp 'Runtime.enable' @{}
  $mob = $w -lt 600
  $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = $w; height = $h; deviceScaleFactor = 1; mobile = $mob }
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
    if ($o.method -eq 'Runtime.exceptionThrown') { $c.errors.Add([string]$o.params.exceptionDetails.exception.description) }
    if ($o.id -eq $c.id) { return $o }
  }
}
function Cdp-Eval($expr) { $r = Cdp 'Runtime.evaluate' @{ expression = $expr; awaitPromise = $true; returnByValue = $true }; if ($r.result.exceptionDetails) { return 'js error: ' + $r.result.exceptionDetails.exception.description }; return $r.result.result.value }
function Cdp-Shot($path) { $s = Cdp 'Page.captureScreenshot' @{ format = 'png' }; [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($s.result.data)) }
function Cdp-Close() {
  $c = $script:cdp; if (-not $c) { return }; $script:cdp = $null
  try { $c.ws.Dispose() } catch { }
  try { $c.proc | Stop-Process -Force } catch { }
  Start-Sleep -Milliseconds 400
  try { Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | Where-Object { $_.CommandLine -like "*$($c.prof)*" } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } } } catch { }   # CIM may be blocked; the owned Chrome process above is already stopped
  Start-Sleep -Milliseconds 300; try { Remove-Item -LiteralPath $c.prof -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}
# every visible text node, SVG text and title / placeholder / aria-label of the page, one string each
$textJs = @'
(() => { const out = []; const vis = e => { for (let p = e; p && p !== document.documentElement; p = p.parentElement) { const cs = getComputedStyle(p); if (cs.display === 'none' || cs.visibility === 'hidden' || +cs.opacity === 0) return false; } const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
  const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); let n;
  while ((n = w.nextNode())) { const t = n.nodeValue.replace(/\s+/g, ' ').trim(); const p = n.parentElement; if (!t || !p || /^(SCRIPT|STYLE|NOSCRIPT)$/.test(p.tagName)) continue; if (vis(p)) out.push(t); }
  document.querySelectorAll('[title],[placeholder],[aria-label]').forEach(e => { if (!vis(e)) return; ['title', 'placeholder', 'aria-label'].forEach(a => { const v = e.getAttribute(a); if (v && v.trim()) out.push('[' + a + '] ' + v.trim()); }); });
  return out; })()
'@
function Get-Texts { $j = Cdp-Eval ('JSON.stringify(' + $textJs + ')'); $a = ConvertFrom-Json $j; if ($a -is [array] -and $a.Count -eq 1 -and $a[0] -is [array]) { $a = $a[0] }; return @($a) }
# wait until the page text stops changing (the pages fetch their data and draw in steps)
function Settle($maxSec = 25) {
  $prev = -1; $same = 0; $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt $maxSec) {
    Start-Sleep -Milliseconds 800
    $len = Cdp-Eval 'document.body ? document.body.innerText.length : 0'
    if ($len -is [string] -or $len -lt 30) { continue }
    if ($len -eq $prev) { $same++ } else { $same = 0 }
    if ($same -ge 3) { break }
    $prev = $len
  }
}

$pb = 'chevyvettez06rgt3_roadatlanta full 2026-10-10 00-13-18.ibt'
$wb = "$api/v2/workbench.html?id=$(Q $pb)&lap=7"
$screens = @(
  @{ n = 'home';          u = "$api/app/index.html?intro=0";                w = 1920; h = 1080 },   # D2: the shell (the old v2 HOME, its ?demo=1 race, Sessions and Session Review are deleted)
  @{ n = 'performance';   u = "$api/v2/perf.html";                             w = 1920; h = 1080 },
  @{ n = 'wb-driver';     u = "$wb&page=driver";                               w = 1920; h = 1080 },
  @{ n = 'wb-braking';    u = "$wb&page=braking";                              w = 1920; h = 1080 },
  @{ n = 'wb-splits';     u = "$wb&page=splits";                               w = 1920; h = 1080 },
  @{ n = 'wb-race';       u = "$wb&page=race";                                 w = 1920; h = 1080 }
)
$phonePages = @('home', 'drive', 'sound', 'setup', 'laps', 'clips')
$lines = New-Object System.Collections.Generic.List[string]
$hitsByScreen = [ordered]@{}
$taken = New-Object System.Collections.Generic.List[string]

try {
  if (-not $SheetOnly) {
  if (-not $SourceOnly) {
  Section '0. every served script still compiles (the audit edits many strings)'
  $jsFiles = @(Get-ChildItem (Join-Path $root 'dash\www\v2') -Filter *.js -File | ForEach-Object { '/v2/' + $_.Name }) + @(Get-ChildItem (Join-Path $root 'dash\www\phone') -Filter *.js -File | ForEach-Object { '/phone/' + $_.Name })
  Cdp-Open "$api/v2/workbench.html"
  Start-Sleep -Seconds 2
  $listJs = ($jsFiles | ForEach-Object { "'$_'" }) -join ','
  $bad = Cdp-Eval "(async () => { const bad = []; for (const u of [$listJs]) { try { const s = await (await fetch(u)).text(); new Function(s); } catch (e) { bad.push(u + ': ' + e.message); } } return bad.join(' | '); })()"
  Check "$($jsFiles.Count) scripts compile" ([string]$bad -eq '') ([string]$bad)
  Cdp-Close
  Section '1. every screen with real data: the visible text'
  foreach ($s in $screens) {
    if ($OnlyScreen -and $s.n -ne $OnlyScreen) { continue }
    Assert-RigFree -Where $s.n
    Cdp-Open $s.u $s.w $s.h
    Settle
    $err = [string](Cdp-Eval 'window.__err || ""')
    $texts = Get-Texts
    $bad = @()
    foreach ($t in $texts) { $lines.Add("$($s.n) | $t"); $h = Banned-Hits ([string]$t); if ($h.Count) { $bad += "'$t' <- $($h -join ', ')" } }
    $hitsByScreen[$s.n] = $bad.Count
    # CAREER draws chart labels into canvas pixels, so visible DOM text can be two captions even with full data.
    $minTexts = if ($s.n -in @('wb-video', 'wb-career')) { 0 } else { 3 }
    Check "$($s.n): $($texts.Count) texts, none banned" (($bad.Count -eq 0) -and $texts.Count -gt $minTexts) (($bad | Select-Object -First 12) -join ' | ')
    if (-not $NoShots) { $f = Join-Path $shots "audit-$Tag-$($s.n).png"; Cdp-Shot $f; $taken.Add($f) }
    Cdp-Close
  }
  if ($SkipPhone) { $phonePages = @() }
  if ($phonePages.Count) {
  Assert-RigFree -Where 'phone'
  Cdp-Open "$api/phone/" 393 852
  $null = Cdp-Eval 'new Promise(r => { const t0 = Date.now(); const f = () => (typeof PhoneApp !== "undefined" && PhoneApp.st) || Date.now() - t0 > 15000 ? r(1) : setTimeout(f, 300); f(); })'
  }
  foreach ($pg in $phonePages) {
    $null = Cdp-Eval "PhoneApp.show('$pg'); true"
    Settle 12
    $texts = Get-Texts
    $bad = @()
    foreach ($t in $texts) { $lines.Add("phone-$pg | $t"); $h = Banned-Hits ([string]$t); if ($h.Count) { $bad += "'$t' <- $($h -join ', ')" } }
    Check "phone $pg`: $($texts.Count) texts, none banned" (($bad.Count -eq 0) -and $texts.Count -gt 2) (($bad | Select-Object -First 12) -join ' | ')
    if (-not $NoShots) { $f = Join-Path $shots "audit-$Tag-phone-$pg.png"; Cdp-Shot $f; $taken.Add($f) }
  }
  Cdp-Close
  [IO.File]::WriteAllLines((Join-Path $last 'copy-audit-text.txt'), $lines, [Text.Encoding]::UTF8)
  }   # end of the screens (a -SourceOnly run reads files only and can run any time)

  Section '2. every text string in the served pages, the phone app, the add-on and the C# texts'
  $files = @()
  $files += Get-ChildItem (Join-Path $root 'dash\www\app') -Recurse -File | Where-Object { $_.Extension -in '.js', '.html' }   # 2026-12-06: the 1000x shell and its pages
  $files += Get-ChildItem (Join-Path $root 'dash\www\v2') -File | Where-Object { $_.Extension -in '.js', '.html' }
  if (-not $SkipPhone) { $files += Get-ChildItem (Join-Path $root 'dash\www\phone') -File | Where-Object { $_.Extension -in '.js', '.html' } }
  $files += Get-Item (Join-Path $root 'deck-intro\plugin.html')
  $files += Get-ChildItem (Join-Path $root 'dash\src') -Filter *.cs -File       # 2026-12-06: every irdash string that is not a log line or code
  $files += Get-ChildItem (Join-Path $root 'src') -Filter *.cs -File            # irdeck: only its Say lines, TdWhy and the SayTable (the rest is UI automation names and logs)
  $deckSrc = (Join-Path $root 'src')
  # exceptions, each with a reason: iRacing's own SDK variable descriptions; fake driver names for the demo
  $skipFile = @{ 'workbench-channels.js' = 'iRacing SDK descriptions'; 'demo.js' = 'demo data'; 'words.cs' = 'the banned-word list and the model prompt, never shown' }
  $strRx = New-Object Text.RegularExpressions.Regex("'((?:[^'\\\r\n]|\\.)*)'|""((?:[^""\\\r\n]|\\.)*)""|``((?:[^``\\]|\\.)*)``", 'Singleline')
  $srcBad = New-Object System.Collections.Generic.List[string]; $nStr = 0; $srcSoft = New-Object System.Collections.Generic.List[string]
  foreach ($f in $files) {
    if ($skipFile.ContainsKey($f.Name)) { continue }
    $txt = [IO.File]::ReadAllText($f.FullName).Replace("`r`n", "`n")
    $txt = [regex]::Replace($txt, '(?s)/\*.*?\*/', { param($m) $m.Value -replace '[^\n]', ' ' })
    $txt = [regex]::Replace($txt, '(?s)<!--.*?-->', { param($m) $m.Value -replace '[^\n]', ' ' })
    $txt = [regex]::Replace($txt, '(?m)^\s*//.*$', '')
    $txt = [regex]::Replace($txt, '(?<=\s)//\s.*$', '', 'Multiline')
    if ($f.Extension -eq '.html' -or $f.Extension -eq '.js') { $txt = [regex]::Replace($txt, '(?m)^\s*<!--.*$', '') }
    $isCs = $f.Extension -eq '.cs'
    foreach ($m in $strRx.Matches($txt)) {
      $g = if ($m.Groups[1].Success) { $m.Groups[1] } elseif ($m.Groups[2].Success) { $m.Groups[2] } else { $m.Groups[3] }
      $s = $g.Value
      if ($s.Length -lt 4 -or $s -notmatch '[A-Za-z]{3}') { continue }
      if ($isCs) {
        $ls = $txt.LastIndexOf("`n", $m.Index) + 1; $le = $txt.IndexOf("`n", $m.Index); if ($le -lt 0) { $le = $txt.Length }; $line = $txt.Substring($ls, $le - $ls)
        if ($line -match 'Log\.|Log\(|LogOnce|LogEvery|Console\.|Debug\.|Trace|throw new|Regex|IsMatch\(|IndexOf\(|StartsWith\(|EndsWith\(|\.Contains\(|\.Equals\(|Path\.Combine|ProcessStartInfo|UserAgent|Environment\.|Registry|\.Headers|ContentType|GetValue\(|Sv\(|Q\(q,') { continue }   # log lines, matching code, paths, headers
        if ($f.DirectoryName -eq $deckSrc -and $line -notmatch 'Say\(|Say[A-Z]\w*\(|TdWhy|\["msg"\]|^\s*new\[\] \{ @"') { continue }   # irdeck: what the top screen shows after a key
        if ($line -match '(?i)banned|clickbait') { continue }                                   # the list of words a model may NOT use is not his words
        if ($m.Index -gt 0 -and $txt[$m.Index - 1] -eq '@') { continue }                         # a verbatim @"..." string: the log pattern a SayTable row matches, not what it shows
        $s = Decode-Cs $s
      }
      $s = [regex]::Replace($s, '<[^>]*>', ' ')
      if (Code-Like $s) { continue }
      if (-not $softSkipFile.ContainsKey($f.Name)) { foreach ($sk in (Soft-Hits $s)) { $srcSoft.Add("$($f.Name) '$($s.Trim())' <- $sk") } }
      $nStr++
      $h = Banned-Hits $s
      if ($h.Count) { $ln = ($txt.Substring(0, $m.Index) -split "`n").Count; $srcBad.Add("$($f.Name):$ln '$($s.Trim())' <- $($h -join ', ')") }
    }
    # the text between tags in html pages
    if ($f.Extension -eq '.html') {
      $body = [regex]::Replace($txt, '(?s)<script.*?</script>|<style.*?</style>', ' ')
      foreach ($m in [regex]::Matches($body, '>([^<>]+)<')) { $s = ($m.Groups[1].Value -replace '\s+', ' ').Trim(); if ($s.Length -ge 3) { $nStr++; $h = Banned-Hits $s; if ($h.Count) { $srcBad.Add("$($f.Name) '$s' <- $($h -join ', ')") } } }
    }
  }
  Check "$nStr text strings in $($files.Count) files, none banned" ($srcBad.Count -eq 0) (($srcBad | Select-Object -First 15) -join ' | ')
  [IO.File]::WriteAllLines((Join-Path $last 'copy-audit-source-hits.txt'), $srcBad, [Text.Encoding]::UTF8)
  Write-Output "  ($($srcBad.Count) source hits listed in tests\last\copy-audit-source-hits.txt)"
  [IO.File]::WriteAllLines((Join-Path $last 'copy-audit-soft.txt'), $srcSoft, [Text.Encoding]::UTF8)
  Write-Output "  info  $($srcSoft.Count) soft notes (title case, two sentences, Paddock naming itself, a stop at the end) in tests\last\copy-audit-soft.txt"

  # 2026-12-06: the .cmd windows Peter double-clicks (tools\*.cmd): every echo line, the same table
  $cmdBad = New-Object System.Collections.Generic.List[string]; $nCmd = 0
  foreach ($c in (Get-ChildItem (Join-Path $root 'tools') -Filter *.cmd -File)) {
    $i = 0
    foreach ($ln in [IO.File]::ReadAllLines($c.FullName)) {
      $i++
      if ($ln -notmatch '^\s*(?:@)?echo\s+(.+)$') { continue }
      $e = $Matches[1] -replace '\s*>>?\s*"[^"]*"\s*$', '' -replace '%[^%]+%', 'X'
      if ($e -match '^(?:off|on|\.)$' -or $e -notmatch '[A-Za-z]{3}') { continue }
      $nCmd++
      $h = Banned-Hits $e
      if ($h.Count) { $cmdBad.Add("$($c.Name):$i '$e' <- $($h -join ', ')") }
    }
  }
  Check "$nCmd .cmd window lines, none banned" ($cmdBad.Count -eq 0) (($cmdBad | Select-Object -First 12) -join ' | ')

  # D3 (2026-12-03): the Stream Deck add-on's keys are labels, never sentences (deck.md 26-27; no-sentences-on-screens). Every string in
  # plugin.html that could reach a key is read (log lines and comments are not): no sentence (a capitalised run of three or more lower-case
  # words, or words ending in a full stop) and no lower-case phrase of three words or more.
  Section '2c. the Stream Deck add-on: words on keys, no sentences (deck-intro\plugin.html)'
  $pTxt = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html')).Replace("`r`n", "`n")
  $pTxt = [regex]::Replace($pTxt, '(?s)/\*.*?\*/', { param($m) $m.Value -replace '[^\n]', ' ' })
  $pHits = New-Object System.Collections.Generic.List[string]; $pN = 0
  $pLines = $pTxt -split "`n"
  for ($i = 0; $i -lt $pLines.Count; $i++) {
    $ln = $pLines[$i]
    if ($ln -match '^\s*//' -or $ln -match '\blog\(|logMessage|console\.|new Error\(|throw |/api/keymsg|dead: ') { continue }   # comments, the plugin log and the top screen's key lines (keymsg) are not on a key
    $code = [regex]::Replace($ln, '(?<=[;,{}()\]])\s*//.*$', '')
    foreach ($m in [regex]::Matches($code, "'((?:[^'\\]|\\.)*)'")) {
      $s = $m.Groups[1].Value
      if ($s -notmatch '[A-Za-z]{2}' -or $s -match '^(https?:|/|#|\w+/|[\w\-]+\.(js|png|json)$)' -or $s -match '^\d{3} |px |^[\w\-]+$') { continue }   # ids, paths, fonts, single code words
      $pN++
      if ($s -cmatch "^[A-Z][a-z]+(\s+[a-z'’]+){2,}" -or $s -cmatch '[a-z]{2,}[.]\s*$' -or $s -cmatch "\b[a-z]{2,}(\s+[a-z'’]{2,}){2,}\b") { $pHits.Add("plugin.html:$($i + 1) '$s'") }
    }
  }
  Check "$pN add-on strings read, no sentence on a key" ($pHits.Count -eq 0) (($pHits | Select-Object -First 12) -join ' | ')

  # 2026-12-06: the docs Peter reads (docs\USER-GUIDE.md, docs\rework\NIGHT-*.md) are prose, so sentences and "you" are right there;
  # the machine-prose habits are not. Fenced code and backtick spans are left out (paths and commands live there).
  Section '2d. the docs Peter reads: no machine prose (USER-GUIDE, NIGHT-*)'
  $docBanned = [ordered]@{
    'em dash'            = '\u2014'
    'filler'             = "(?i)\b(?:simply|ensure\w*|note that|importantly|it[â€™']s worth|worth noting|in short|in other words|that said|keep in mind|make sure|be sure to|feel free|don[â€™']t hesitate|not only|this means|this ensures|in summary|overall,|to sum up|here[â€™']s|let[â€™']s|basically|essentially|actually|of course|obviously|clearly|interestingly|notably|pro tip|did you know|and so on|etc\.|seamless\w*|robust|leverag\w+|streamlin\w+|comprehensive|delv(?:e|es|ing)|elevat\w+|empower\w*|journey|insights?)\b"
    'minimiser just'     = '(?i)\bjust\b(?! (?:before|after|once|then|now|as|like|under|over|past|short|about|in time|yet|this|that|the one|one))'
    'label prefix'       = '(?i)^\s*(?:>\s*)?\*{0,2}(?:note|tip|pro tip|remember|important|warning)\*{0,2}\s*:'
    'exclamation'        = '[A-Za-z0-9\)\]]!(?:\s|$)'
    'emoji'              = $emoji
    'ellipsis'           = '\u2026|\.\.\.'
    'question heading'   = '^#+ .*\?\s*$'
  }
  $docFiles = @(Get-Item (Join-Path $root 'docs\USER-GUIDE.md')) + @(Get-ChildItem (Join-Path $root 'docs\rework') -Filter 'NIGHT-*.md' -File)
  $docBad = New-Object System.Collections.Generic.List[string]; $nDoc = 0
  foreach ($d in $docFiles) {
    $fence = $false; $i = 0
    foreach ($ln in [IO.File]::ReadAllLines($d.FullName, [Text.Encoding]::UTF8)) {
      $i++
      if ($ln -match '^\s*```') { $fence = -not $fence; continue }
      if ($fence) { continue }
      $p = [regex]::Replace($ln, '`[^`]*`', ' ') -replace 'Thanks!', 'Thanks'   # code spans out; his chat line is his
      if ($p -notmatch '[A-Za-z]{3}') { continue }
      $nDoc++
      $h = @(); foreach ($k in $docBanned.Keys) { if ([regex]::IsMatch($p, $docBanned[$k])) { $h += $k } }
      if ($h.Count) { $docBad.Add("$($d.Name):$i <- $($h -join ', '): $($p.Trim().Substring(0, [Math]::Min(110, $p.Trim().Length)))") }
    }
  }
  Check "$nDoc doc lines in $($docFiles.Count) files, no machine prose" ($docBad.Count -eq 0) (($docBad | Select-Object -First 12) -join ' | ')
  [IO.File]::WriteAllLines((Join-Path $last 'copy-audit-doc-hits.txt'), $docBad, [Text.Encoding]::UTF8)
  Write-Output "  ($($docBad.Count) doc hits listed in tests\last\copy-audit-doc-hits.txt)"

  Section '2b. no broken characters in what the server sends (every reply decoded as UTF-8)'
  $api2 = @('/home', '/career', '/brief', '/perf', '/perf/checklist', '/sessions', '/vault/list', '/official', '/health', '/overlays', '/analysis/session?id=' + (Q $pb), '/analysis/career?id=' + (Q $pb), '/vault/review', '/bench?car=x&track=y', '/doctor', '/rig/doctor')
  $moji = @(); $nApi = 0
  foreach ($u in $api2) { try { $r = Invoke-WebRequest -UseBasicParsing ($api + $u) -TimeoutSec 60; $txt = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()); $nApi++; if ($txt -match '[\u00C2\u00C3]') { $moji += $u } } catch { } }
  Check "$nApi server replies read as UTF-8, no broken characters" ($moji.Count -eq 0 -and $nApi -ge 8) ($moji -join ', ')

  Section '3. the cut phrases are gone'
  $gone = @('Outline from your own telemetry', 'Get in when you are ready', 'Last time here', 'Good morning', 'Good evening', 'Good afternoon', 'VS YOUR NEXT BEST', 'Two line crossings', 'the curve explains', 'Surface = mean',
    # second pass (2026-12-06, zero AI tell): first person, questions, ellipsis on progress words, addressing him, chatty lines
    'One moment.', 'Is it muted?', 'I''ll try again', 'I could not read', 'SENDING…', 'FIXING…', 'Reading your laps…', 'Getting the race ready…', 'FINISH YOUR LAP', 'DAMAGE ?', 'Your last session (', 'closes by itself', 'follows your pace', 'Still mixing your', 'What you said')
  $all = ''; if (Test-Path (Join-Path $last 'copy-audit-text.txt')) { $all = [IO.File]::ReadAllText((Join-Path $last 'copy-audit-text.txt')) }
  foreach ($g in $gone) {
    $inSrc = $false
    # 2026-12-06: the files are read as section 2 reads them (comments and log lines out): a cut phrase in a comment or a log line is history, not copy
    foreach ($f in $files) {
      if ($skipFile.ContainsKey($f.Name)) { continue }
      $raw = [IO.File]::ReadAllText($f.FullName).Replace("`r`n", "`n")
      $raw = [regex]::Replace($raw, '(?s)/\*.*?\*/', ' ')
      $raw = [regex]::Replace($raw, '(?m)^\s*//.*$', '')
      $raw = [regex]::Replace($raw, '(?<=\s)//\s.*$', '', 'Multiline')
      if ($f.Extension -eq '.cs') { $raw = [regex]::Replace($raw, '(?m)^.*\b(?:Log\.|Log\(|LogOnce|LogEvery)\b.*$', '') }
      if ($raw -match [regex]::Escape($g)) { $inSrc = $true; break }
    }
    Check "'$g' is not on any screen or in any served file" (-not $inSrc -and $all.IndexOf($g, [StringComparison]::OrdinalIgnoreCase) -lt 0)
  }

  }   # end of the sections that need the rig free
  # the sheet is built from the pictures of this tag, in screen order (a -SheetOnly run builds the 'before' sheet from earlier pictures)
  $taken.Clear()
  foreach ($n in (@($screens | ForEach-Object { $_.n }) + @($phonePages | ForEach-Object { "phone-$_" }))) { $f = Join-Path $shots "audit-$Tag-$n.png"; if (Test-Path $f) { $taken.Add($f) } }
  if (-not $NoShots -and $taken.Count) {
    Section '4. contact sheet'
    Add-Type -AssemblyName System.Drawing
    $cols = 3; $cw = 800; $ch = 450; $lab = 26
    $rows = [math]::Ceiling($taken.Count / $cols)
    $bmp = New-Object Drawing.Bitmap ($cols * $cw), ($rows * ($ch + $lab))
    $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(8, 8, 10)); $g.InterpolationMode = 'HighQualityBicubic'
    $font = New-Object Drawing.Font 'Segoe UI', 11; $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(212, 175, 55))
    $i = 0
    foreach ($f in $taken) {
      $img = [Drawing.Image]::FromFile($f)
      $sc = [math]::Min(($cw - 8) / $img.Width, ($ch - 8) / $img.Height)
      $w2 = [int]($img.Width * $sc); $h2 = [int]($img.Height * $sc)
      $x = ($i % $cols) * $cw + [int](($cw - $w2) / 2); $y = [math]::Floor($i / $cols) * ($ch + $lab) + $lab
      $g.DrawImage($img, $x, $y, $w2, $h2); $g.DrawString(([IO.Path]::GetFileNameWithoutExtension($f) -replace '^audit-\w+-', ''), $font, $br, ($i % $cols) * $cw + 6, [math]::Floor($i / $cols) * ($ch + $lab) + 3)
      $img.Dispose(); $i++
    }
    $g.Dispose(); $sheet = Join-Path $shots "audit-$Tag.png"; $bmp.Save($sheet, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    Check "contact sheet of $($taken.Count) screens written ($sheet)" (Test-Path $sheet)
  }
} finally {
  Cdp-Close
}
Write-Output ''
$total = ($hitsByScreen.Values | Measure-Object -Sum).Sum
Write-Output "copy-audit-test ($Tag): $script:ok passed, $script:fail failed. screen hits: $total, source hits: $($srcBad.Count), doc hits: $($docBad.Count), cmd hits: $($cmdBad.Count), soft notes: $($srcSoft.Count)"
if ($Tag -eq 'before') { exit 0 }
if ($script:fail -gt 0) { exit 1 }
