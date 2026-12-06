# Corner model test (WS18, docs\corners.md): the offline copy of Lovely Track Data, which owned tracks have numbered corners,
# the /corners endpoint, corners found in real driving, and the real map.js drawing them in headless Chrome with GitHub blocked.
# Telemetry files are only read. Pictures go to tests\shots as c-*.png. Out of the car only (tests\guard.ps1 enforces it).
#   powershell -ExecutionPolicy Bypass -File tests\corners-test.ps1            (irdash on port 8199 must be the current build)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$shots = Join-Path $root 'tests\shots'; New-Item -ItemType Directory -Force $shots | Out-Null
$api = if ($env:CORNERS_TEST_API) { $env:CORNERS_TEST_API } else { 'http://localhost:8199' }
$pass = 0; $fail = 0
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }
function Note($what) { "  info  $what" }
function Near($a, $b, $tol) { [math]::Abs([double]$a - [double]$b) -le $tol }
function J($path) { $r = Invoke-WebRequest -UseBasicParsing "$api$path" -TimeoutSec 30; [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json }
# status code and body of a request that may fail (HttpWebRequest, so the body of a 404 or 503 can be read)
function Get-Raw($path) {
  $rq = [Net.HttpWebRequest]::Create("$api$path"); $rq.Timeout = 30000
  try { $resp = $rq.GetResponse() } catch [Net.WebException] { $resp = $_.Exception.Response; if (-not $resp) { return @{ code = 0; body = $_.Exception.Message } } }
  $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8); $b = $sr.ReadToEnd(); $sr.Dispose(); $c = [int]$resp.StatusCode; $resp.Close()
  return @{ code = $c; body = $b }
}function Q($s) { [uri]::EscapeDataString($s) }
function Fake($q) { $null = Invoke-WebRequest -UseBasicParsing "$api/api/test/frame?$q" -TimeoutSec 8 }

. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
function Section($title) { Assert-RigFree -Where $title; $title }
# a stop before the checks' try (the test lock or the deploy lock not given within its wait, the log unreadable) still prints a count
trap { "  FAIL  the test stopped: $($_.Exception.Message)"; "`n$pass ok, $($fail + 1) FAIL"; exit 1 }

Add-Type -AssemblyName System.Drawing

# ---- cdp: headless Chrome with the DevTools protocol (no window; GitHub and its raw-file host cannot be reached) ----
$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$script:cdp = $null
function Cdp-Open($url, $w = 1920, $h = 1080) {
  $prof = Join-Path $env:TEMP ('corners-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); $port = 9361
  $blocked = '"--host-resolver-rules=MAP raw.githubusercontent.com ~NOTFOUND, MAP github.com ~NOTFOUND, MAP *.github.com ~NOTFOUND"'
  $p = Start-Process -FilePath $chrome -ArgumentList @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$prof", "--remote-debugging-port=$port", "--window-size=$w,$h", '--hide-scrollbars', $blocked, 'about:blank') -PassThru -WindowStyle Hidden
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
function Cdp-Eval($expr) { $r = Cdp 'Runtime.evaluate' @{ expression = $expr; awaitPromise = $true; returnByValue = $true }; if ($r.result.exceptionDetails) { return "js error: " + $r.result.exceptionDetails.exception.description }; return $r.result.result.value }
# a picture of one rectangle of the page (x, y, w, h in page pixels)
function Cdp-Shot($path, $x, $y, $w, $h) {
  $s = Cdp 'Page.captureScreenshot' @{ format = 'png'; clip = @{ x = $x; y = $y; width = $w; height = $h; scale = 1 } }
  [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($s.result.data))
}
function Cdp-Close() {
  $c = $script:cdp; if (-not $c) { return }; $script:cdp = $null
  try { $c.ws.Dispose() } catch { }
  try { $c.proc | Stop-Process -Force } catch { }
  Start-Sleep -Milliseconds 400
  Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | Where-Object { $_.CommandLine -like "*$($c.prof)*" } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }
  Start-Sleep -Milliseconds 300; try { Remove-Item -LiteralPath $c.prof -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}
# gold pixels (the corner discs) in a picture
function Gold-Pixels($path) {
  $bmp = New-Object System.Drawing.Bitmap $path; $n = 0
  for ($yy = 0; $yy -lt $bmp.Height; $yy += 1) { for ($xx = 0; $xx -lt $bmp.Width; $xx += 1) { $c = $bmp.GetPixel($xx, $yy); if ($c.R -gt 215 -and $c.G -gt 165 -and $c.G -lt 215 -and $c.B -lt 90) { $n++ } } }
  $bmp.Dispose(); return $n
}
# ---- end cdp ----

# (Open-Track / Pages-Check opened the old HOME, v2/index.html?demo=1; unused since W4-9 and removed with the page in D2)
# ---- end pages ----

# the deploy lock: nobody rebuilds irdash while this test needs it (same rule as the other tests)
Enter-TestLock 'corners'   # one live test at a time (tests\guard.ps1); released in finally
$lock = Join-Path $script:LiveRoot 'dash\deploy.lock'
for ($i = 0; $i -lt 20 -and (Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 15; $i++) { 'waiting for the deploy lock (' + (Get-Content $lock) + ')'; Start-Sleep -Seconds 60 }
Set-Content $lock ('corners ' + (Get-Date).ToString('HH:mm:ss'))
$hook = Join-Path $script:LiveRoot 'dash\test-hook.on'
$logN = (Get-Content (Join-Path $root 'dash\irdash.log') | Measure-Object).Count
$tel = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'iRacing\telemetry'
$big = 'chevyvettez06rgt3_roadatlanta full 2026-10-09 10-28-32.ibt'      # 11 laps at Road Atlanta
$lovelyDir = Join-Path $root 'data\corners\lovely'; $autoDir = Join-Path $root 'data\corners\auto'
'Corner model test'
try {

Section '1. the offline copy of Lovely Track Data'
$idx = Get-Content (Join-Path $lovelyDir 'index.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$files = @(Get-ChildItem $lovelyDir -Filter *.json | Where-Object { $_.Name -ne 'index.json' })
$bad = @($files | Where-Object { try { $j = Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json; -not $j.trackId } catch { $true } })
$kb = [math]::Round((($files | Measure-Object Length -Sum).Sum) / 1KB, 1)
Check "$($files.Count) Lovely files are kept on this PC ($kb KB), every one valid JSON for a track" ($files.Count -ge 80 -and $bad.Count -eq 0)
Check 'the index lists every iRacing track in Lovely''s manifest and says which are kept' (@($idx.tracks).Count -ge 130 -and @($idx.tracks | Where-Object { $_.folder }).Count -eq $files.Count)
$readme = Get-Content (Join-Path $lovelyDir 'README.txt') -Raw
Check 'the credit and licence note is kept with them (CC BY-NC-SA 4.0, source, no edits)' ($readme -match 'CC BY-NC-SA 4\.0' -and $readme -match 'Lovely-Sim-Racing/lovely-track-data' -and $readme -match 'Lovely Sim Racing')
$ra = Get-Content (Join-Path $lovelyDir 'roadatlanta-full.json') -Raw -Encoding UTF8 | ConvertFrom-Json
# the file is untracked (data/corners/lovely is kept on Peter's PC); its pit lane is whatever the published file says (0.957 / 0.088 on 2026-12-05), so the check reads it and the endpoint is compared with it below
Check 'Road Atlanta is the file as published: 14 corner entries, a pit lane given as two fractions of the lap' (@($ra.turn).Count -eq 14 -and $ra.pitentry -gt 0 -and $ra.pitentry -lt 1 -and $ra.pitexit -gt 0 -and $ra.pitexit -lt 1)

Section '1b. the SIMRacingApps outline copies (Peter said yes to these, 2026-10-10)'
$libDir = Join-Path $root 'data\corners\library'
$lib = @(Get-ChildItem $libDir -Filter *.json)
$libBad = @($lib | Where-Object { $x = [IO.File]::ReadAllText($_.FullName); -not ($x -match 'Apache License 2\.0' -and $x -match 'Jeffrey Gilliam' -and [regex]::Matches($x, '"\d+(\.\d+)?"\s*:\s*\{\s*"Latitude"').Count -ge 300) })
Check "$($lib.Count) outline copies kept ($([math]::Round(($lib | Measure-Object Length -Sum).Sum / 1MB, 2)) MB), each a lap-keyed outline with the Apache licence and credit in it" ($lib.Count -ge 14 -and $libBad.Count -eq 0)
$libReadme = Get-Content (Join-Path $libDir 'README.txt') -Raw
Check 'their README gives the source, the Apache 2.0 licence and the credit' ($libReadme -match 'Apache License 2\.0' -and $libReadme -match 'Jeffrey Gilliam' -and $libReadme -match 'SIMRacingApps')
$tm = Get-Raw '/trackmap?key=t990001-oxford-oval&id=990001&name=oxford%20oval'
$tmj = if ($tm.code -eq 200) { $tm.body | ConvertFrom-Json } else { $null }
Check 'irdash''s map reads the local copy with no internet (oxford oval: 720 points, source library, a closed loop)' ($tm.code -eq 200 -and $tmj.source -eq 'library' -and @($tmj.pts).Count -eq 720 -and ([math]::Abs($tmj.pts[0][0] - $tmj.pts[719][0]) + [math]::Abs($tmj.pts[0][1] - $tmj.pts[719][1])) -lt 40)

Section '2. the endpoint'
$r = J ('/corners?track=' + (Q 'roadatlanta full') + '&config=' + (Q 'Full Course') + '&id=127&key=t127-roadatlanta-full')
Check 'Road Atlanta answers from the local copy: source lovely, 14 turns, the credit line' ($r.source -eq 'lovely' -and @($r.turns).Count -eq 14 -and $r.credit -match 'Lovely Track Data.*CC BY-NC-SA 4\.0' -and $r.lovely -eq 'roadatlanta-full.json')
$t = @($r.turns)
$okShape = $true; $prev = -1
foreach ($x in $t) {
  foreach ($f in 'n', 'name', 'pct0', 'pctApex', 'pct1', 'source') { if ($x.PSObject.Properties.Name -notcontains $f) { $okShape = $false } }
  if ($x.pctApex -le $prev) { $okShape = $false }; $prev = $x.pctApex
  $in = if ($x.pct1 -ge $x.pct0) { $x.pctApex -ge $x.pct0 - 0.001 -and $x.pctApex -le $x.pct1 + 0.001 } else { $x.pctApex -ge $x.pct0 -or $x.pctApex -le $x.pct1 }
  if (-not $in) { $okShape = $false }
}
Check 'each turn has n, name, pct0, pctApex, pct1 and source; the apex lies inside its stretch; the list runs in lap order' ($okShape -and (@($t | ForEach-Object { $_.n }) -join ',') -eq (1..14 -join ','))
Check 'numbers are lap order: The Esses is T5, and "Turn 5" (the circuit''s own number) is T6 with official=5' ($t[4].name -eq 'The Esses' -and $t[5].name -eq '' -and $t[5].official -eq '5' -and $t[10].official -eq '10A')
Check 'pit lane and sectors: pit in and out as in the file itself (pitentry / pitexit), four sectors starting at the line' (Near $r.pitIn $ra.pitentry 0.0001 -and (Near $r.pitOut $ra.pitexit 0.0001) -and @($r.sectors).Count -eq 4 -and $r.sectors[0] -eq 0 -and $r.sf -eq 0)
Check 'with an outline on file the dot goes to the tightest point of Lovely''s stretch (not always the middle)' (@($t | Where-Object { [math]::Abs($_.pctApex - ($_.pct0 + $(if ($_.pct1 -ge $_.pct0) { $_.pct1 - $_.pct0 } else { $_.pct1 + 1 - $_.pct0 }) / 2)) -gt 0.002 }).Count -ge 3)
$o = J ('/corners?track=' + (Q 'Road Atlanta') + '&config=' + (Q 'Full Course'))
Check 'asking by the display name and layout (no id, no key) finds Road Atlanta too' ($o.source -eq 'lovely' -and @($o.turns).Count -eq 14 -and $o.turns[4].name -eq 'The Esses')
$ok = J ('/corners?track=' + (Q 'okayama full') + '&id=166')
Check 'Okayama: 11 turns, "First Corner" is T1, "Last Corner" is T11' ($ok.source -eq 'lovely' -and @($ok.turns).Count -eq 11 -and $ok.turns[0].name -eq 'First Corner' -and $ok.turns[10].name -eq 'Last Corner')
$dy = J ('/corners?track=' + (Q 'daytona 2011 road'))
Check 'files that give each corner as one marker (Daytona, Long Beach) work too: 12 numbered corners' ($dy.source -eq 'lovely' -and @($dy.turns).Count -eq 12 -and $dy.turns[0].n -eq 1 -and $dy.turns[11].n -eq 12)
$s = J ('/corners?track=' + (Q 'sebring international') + '&id=95')
Check 'Sebring: "Turn One" and "T3" become official numbers; "Gurney Bend" is a name' ($s.turns[0].name -eq '' -and $s.turns[0].official -eq '1' -and $s.turns[2].official -eq '3' -and $s.turns[5].name -eq 'Gurney Bend')
$n = J ('/corners?track=' + (Q 'navarra speedmedium'))
Check 'a layout whose first word is misspelt in Lovely''s own data still matches (navara), and one with no corner list is not an error' ($n.lovelyListed -eq $true -and @($n.turns).Count -eq 0 -and $n.source -eq 'none')
$tk = J ('/corners?track=' + (Q 'tsukuba 1kfull'))
Check '1k and 2k Tsukuba are not mixed up: a name one letter apart matches only itself' ((J ('/corners?track=' + (Q 'tsukuba 2kfull'))).lovely -eq 'tsukuba-2kfull.json' -and $tk.lovely -eq 'tsukuba-1kfull.json')
$u = J ('/corners?track=' + (Q 'madeup nowhere') + '&id=99999')
Check 'a track nobody has data for answers source none with an empty list (the map then shows the outline only)' ($u.source -eq 'none' -and @($u.turns).Count -eq 0 -and $u.credit -eq '')
$ov = J ('/corners?track=' + (Q 'oxford oval') + '&id=990001&key=t990001-oxford-oval')
$ovA = @($ov.turns | ForEach-Object { $_.pctApex })
$ovGaps = if ($ovA.Count -eq 4) { @(0..3 | ForEach-Object { $d = $ovA[($_ + 1) % 4] - $ovA[$_]; if ($d -lt 0) { $d += 1 }; $d }) } else { @(9) }
Check 'an oval (no Lovely list) is found from its outline as four turns, T1-T4, about a quarter of a lap apart, no names, no credit line' ($ov.source -eq 'auto' -and $ov.basis -eq 'outline' -and @($ov.turns).Count -eq 4 -and @($ov.turns | Where-Object { $_.name -ne '' }).Count -eq 0 -and $ov.credit -eq '' -and $ov.detail -match 'SIMRacingApps' -and @($ovGaps | Where-Object { $_ -lt 0.15 -or $_ -gt 0.4 }).Count -eq 0)
$ph = J ('/corners?track=' + (Q 'phoenix road') + '&id=990002&key=t990002-phoenix-road')
Check 'a road course with no Lovely list is numbered 1..n from the shape of its outline, marked auto / outline' ($ph.source -eq 'auto' -and $ph.basis -eq 'outline' -and @($ph.turns).Count -ge 6 -and (@($ph.turns | ForEach-Object { $_.n }) -join ',') -eq (1..@($ph.turns).Count -join ','))
Check 'where Lovely has the corners it still wins over the outline (Monza: 8 turns, Prima Variante first)' ((J ('/corners?track=' + (Q 'monza full'))).source -eq 'lovely' -and (J ('/corners?track=' + (Q 'monza full'))).turns[0].name -eq 'Prima Variante')
Check 'rubbish in the query is harmless' ((Get-Raw ('/corners?track=' + (Q ('x' * 400)) + '&key=..\..\x&id=abc')).code -eq 200)
Section '4. a track Lovely has no corners for (Sonoma Long): found from the outline irdash holds'
$autoFile = Join-Path $autoDir 't98-sonoma-long.json'
$b1 = J '/corners?track=sonoma%20long&id=98&build=1'
Check "built from his own data: source auto, basis $($b1.basis), $(@($b1.turns).Count) corners numbered 1..n" ($b1.source -eq 'auto' -and @($b1.turns).Count -ge 8 -and (@($b1.turns | ForEach-Object { $_.n }) -join ',') -eq (1..@($b1.turns).Count -join ','))
Check 'the result is kept in data\corners\auto\t98-sonoma-long.json and asking again gives the same list' ((Test-Path $autoFile) -and (J '/corners?track=sonoma%20long&id=98').turns.Count -eq @($b1.turns).Count)
Check 'there is no credit line for corners we found ourselves' ($b1.credit -eq '')
$ra2 = J '/corners?track=roadatlanta%20full&id=127&build=1'
Check 'Lovely wins where both exist: asking for a build at Road Atlanta keeps Lovely''s list and writes no auto file' ($ra2.source -eq 'lovely' -and -not (Test-Path (Join-Path $autoDir 't127-roadatlanta-full.json')))

# W4-9: section 6 DELETED (the real map.js on v2/index.html?demo=1 with GitHub blocked: corner discs on the in-car map, gold pixels, Corners.at). The in-car map
# of v2/index.html was retired by W2-2 (drive.js, 14 Nov); the race page has its own map tests. Open-Track / Pages-Check above are now unused.
Section '6. (deleted: the in-car map is gone, see the note above)'

Section '7. nothing is read while you drive'
Set-Content $hook 'on for the test'
$null = Invoke-WebRequest -UseBasicParsing "$api/api/test/session?file=$(Q $big)" -TimeoutSec 8
Fake 'IsOnTrack=1&OnPitRoad=0&SessionNum=2&PlayerCarIdx=0&Lap=4&LapDistPct=0.4&Speed=45&Gear=4&SessionFlags=0'
Start-Sleep -Milliseconds 2600
Check 'so is building' ((Get-Raw '/corners?track=sonoma%20long&id=98&build=1').code -eq 503)
Check 'but the corner list itself still answers (it only reads small files)' ((Get-Raw '/corners?track=roadatlanta%20full&id=127').code -eq 200)
Fake 'IsOnTrack=0&Speed=0'; Start-Sleep -Milliseconds 800

Section '8. the log'
$log = @(Get-Content (Join-Path $root 'dash\irdash.log') | Select-Object -Skip $logN)
Check 'irdash logged what it did with "corners:" lines (and nothing failed)' (@($log | Where-Object { $_ -match 'corners: ' }).Count -ge 1 -and @($log | Where-Object { $_ -match 'corners: .*(failed|Exception)' }).Count -eq 0)

} catch {
  # a stop (the guard's NOT SAFE TO GO ON, a dead request) still ends with the count line below (the 2026-11-14 suite got no line at all)
  $fail++; "  FAIL  the test stopped: $($_.Exception.Message)"
} finally {
  Cdp-Close
  # the made-up track ids of this test (990001 ...) leave nothing behind
  # the live irdash saves into the main checkout even when this test runs from a worktree, so both roots are swept (a t990001 map was left behind 2026-12-05)
  foreach ($r in @($root, $script:LiveRoot) | Select-Object -Unique) { Get-ChildItem (Join-Path $r 'dash\maps') -Filter 't99000*.json' -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item -LiteralPath $_.FullName -ErrorAction SilentlyContinue } }
  foreach ($r in @($root, $script:LiveRoot) | Select-Object -Unique) { Get-ChildItem (Join-Path $r 'data\corners\auto') -Filter 't99000*.json' -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item -LiteralPath $_.FullName -ErrorAction SilentlyContinue } }
  try { $null = Invoke-WebRequest -UseBasicParsing "$api/api/test/end" -TimeoutSec 5 } catch { }
  Remove-Item $hook -ErrorAction SilentlyContinue
  Remove-Item $lock -ErrorAction SilentlyContinue
  Exit-TestLock
}
"`n$pass ok, $fail FAIL"
if ($fail) { exit 1 }
