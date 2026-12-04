# C-40 Session Review v2 (docs\TASKS.md C-40, look = docs\mockups\session-review.png). Everything offline, out of the car only (guard.ps1):
#   1. copies of old sessions (the vault's own copies, never Documents\iRacing, never the newest file) and a compile
#   2. the data (dash\src\sessionreview.cs) against an independent read of the raw .ibt: lap times = iRacing's own figure to 0.001,
#      sectors cut at the file's own split points (SplitTimeInfo), optimal, consistency, flags, reference never the lap itself
#   3. the rules: previous best from other sessions / next best lap when there is no history, notes only by the C-30 thresholds
#   (4 to 6, the page and the old dashboard around it, were deleted with the page in D2, 2026-12-03)
#   powershell -ExecutionPolicy Bypass -File tests\session-review-test.ps1
# Pictures: testsshotssr-review.png, sr-notes.png, sr-empty.png, sr-race.png, sr-30laps.png
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree

$pass = 0; $fail = 0
function Check($what, $ok) { if ($ok) { $script:pass++; Write-Host "  ok    $what" } else { $script:fail++; Write-Host "  FAIL  $what" } }
function Note($what) { Write-Host "  info  $what" }
function Near($a, $b, $tol) { [math]::Abs([double]$a - [double]$b) -le $tol }
function Section($title) { Assert-RigFree -Where $title; Write-Host $title }
$inv = [Globalization.CultureInfo]::InvariantCulture
function F3($x) { ([double]$x).ToString('0.000', $inv) }

$me = Get-Process -Id $PID
$me.PriorityClass = 'BelowNormal'
$cores = [Environment]::ProcessorCount
if ($cores -gt 2) { $mask = [int64]0; for ($i = 0; $i -lt 2; $i++) { $mask = $mask -bor ([int64]1 -shl ($cores - 1 - $i)) }; $me.ProcessorAffinity = [IntPtr]$mask }

$shots = Join-Path $root 'tests\shots'; New-Item -ItemType Directory -Force $shots | Out-Null
$www = Join-Path $root 'dash\www\v2'
$shipped = Join-Path $root 'dash\irdash.exe'
$shippedStamp = (Get-Item -LiteralPath $shipped).LastWriteTimeUtc.Ticks
$vaultDir = Join-Path $root 'vault\telemetry\chevrolet-corvette-z06-gt3-r\road-atlanta-full-course'
$pre = 'chevyvettez06rgt3_roadatlanta full '
$pbName = $pre + '2026-10-10 00-13-18.ibt'         # the PB session (lap 7 = 79.549)
$midName = $pre + '2026-10-10 13-28-11.ibt'        # the afternoon: lap 7 = 79.575, his previous best
$oldName = $pre + '2026-10-09 10-28-32.ibt'       # an older session: lap 8 against the PB has one clear cause (a note)
$smallName = $pre + '2026-10-06 21-20-59.ibt'      # a short real session: 3 laps, 2 of them clean
$work = Join-Path $env:TEMP ('sr-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$dAB = Join-Path $work 'ab'; $dB = Join-Path $work 'b'; $dC = Join-Path $work 'c'

# ---- an independent reader of the raw records (PowerShell, straight from the .ibt) ----
function Read-Raw($file) {
  $b = [IO.File]::ReadAllBytes($file)
  $bl = [BitConverter]::ToInt32($b, 36); $bo = [BitConverter]::ToInt32($b, 52); $nv = [BitConverter]::ToInt32($b, 24); $vho = [BitConverter]::ToInt32($b, 28)
  $vars = @{}
  for ($i = 0; $i -lt $nv; $i++) { $p = $vho + 144 * $i; $vars[[Text.Encoding]::ASCII.GetString($b, $p + 16, 32).Trim([char]0)] = [BitConverter]::ToInt32($b, $p + 4) }
  $n = [int](($b.Length - $bo) / $bl)
  $lap = New-Object 'int[]' $n; $llt = New-Object 'double[]' $n; $pct = New-Object 'double[]' $n; $st = New-Object 'double[]' $n; $on = New-Object 'byte[]' $n
  $surf = New-Object 'int[]' $n; $bst = New-Object 'double[]' $n; $inc = New-Object 'int[]' $n      # W0-6: PlayerCarMyIncidentCount too      # L-1: PlayerTrackSurface (0 = off track) and iRacing's own best lap of the session (LapBestLapTime, -1 = none yet)
  $oL = $vars['Lap']; $oT = $vars['LapLastLapTime']; $oP = $vars['LapDistPct']; $oS = $vars['SessionTime']; $oO = $vars['IsOnTrack']; $oSf = $vars['PlayerTrackSurface']; $oBt = $vars['LapBestLapTime']; $oI = $vars['PlayerCarMyIncidentCount']
  for ($r = 0; $r -lt $n; $r++) {
    $base = $bo + $r * $bl
    $lap[$r] = [BitConverter]::ToInt32($b, $base + $oL); $llt[$r] = [BitConverter]::ToSingle($b, $base + $oT)
    $pct[$r] = [BitConverter]::ToSingle($b, $base + $oP); $st[$r] = [BitConverter]::ToDouble($b, $base + $oS); $on[$r] = $b[$base + $oO]
    $surf[$r] = [BitConverter]::ToInt32($b, $base + $oSf); $bst[$r] = [BitConverter]::ToSingle($b, $base + $oBt); $inc[$r] = [BitConverter]::ToInt32($b, $base + $oI)
  }
  $yaml = $null
  $ilen = [BitConverter]::ToInt32($b, 16); $ioff = [BitConverter]::ToInt32($b, 20); $yaml = [Text.Encoding]::GetEncoding(28591).GetString($b, $ioff, $ilen)
  return @{ n = $n; lap = $lap; llt = $llt; pct = $pct; st = $st; on = $on; surf = $surf; best = $bst; inc = $inc; yaml = $yaml }
}
# the runs of one lap number on track, with the line crossings and iRacing's announced time
function Raw-Laps($raw) {
  $n = $raw.n; $runs = New-Object System.Collections.Generic.List[object]; $k = 0
  while ($k -lt $n) {
    if ($raw.on[$k] -eq 0) { $k++; continue }
    $j = $k + 1
    while ($j -lt $n -and $raw.on[$j] -ne 0 -and $raw.lap[$j] -eq $raw.lap[$k] -and ($raw.st[$j] - $raw.st[$j - 1]) -lt 0.5) { $j++ }
    $runs.Add(@{ n = $raw.lap[$k]; a = $k; b = $j }); $k = $j
  }
  $laps = @{}
  for ($r = 0; $r -lt $runs.Count; $r++) {
    $run = $runs[$r]; $a = $run.a; $b = $run.b
    $pre = $r -gt 0 -and $runs[$r - 1].b -eq $a -and $raw.pct[$a - 1] -gt 0.8 -and $raw.pct[$a] -lt 0.2
    $post = $r + 1 -lt $runs.Count -and $runs[$r + 1].a -eq $b -and $raw.pct[$b - 1] -gt 0.8 -and $raw.pct[$b] -lt 0.2
    if (-not ($pre -and $post)) { continue }
    $cross = { param($i) $p0 = $raw.pct[$i - 1]; $f = (1 - $p0) / ((1 - $p0) + $raw.pct[$i]); $raw.st[$i - 1] + ($raw.st[$i] - $raw.st[$i - 1]) * $f }
    $t0 = & $cross $a; $t1 = & $cross $b
    $computed = $t1 - $t0
    # W0-6: iRacing's time = the first change of LapLastLapTime within 4 s (240 records) after the line, against the last lap it announced
    $hi = [math]::Min($raw.n, $b + 240); $llt = -1.0; $at = -1
    for ($x = $b; $x -lt $hi; $x++) { if ($raw.llt[$x] -gt 1 -and [math]::Abs($raw.llt[$x] - $raw.llt[$b - 1]) -gt 0.0005) { $llt = [double]$raw.llt[$x]; $at = $x; break } }
    if ($llt -lt 0 -and $raw.llt[$b - 1] -gt 1 -and [math]::Abs($raw.llt[$b - 1] - $computed) -lt 0.01) { $llt = [double]$raw.llt[$b - 1]; $at = $b }
    $official = ($llt -gt 1 -and [math]::Abs($llt - $computed) -lt $computed * 0.05)
    # L-1, iRacing's verdict from the raw records (nothing shared with Paddock). iRacing's own best lap of the session (LapBestLapTime) is the evidence: read at the
    # last record of the lap and 1.5 to 2.5 s after the line. A lap quicker than the best so far that BECAME the best was counted (whatever the off-track record says);
    # a quicker lap that left the best unchanged was not. Only a lap that is not quicker than the best so far gives no evidence: then any record of the lap with
    # PlayerTrackSurface 0 (off track) decides.
    $offN = 0; for ($x = $a; $x -lt $b; $x++) { if ($raw.surf[$x] -eq 0) { $offN++ } }
    $off = $offN -gt 0
    $bestAfter = -1.0
    for ($x = [math]::Max($b, $at); $x -lt $hi; $x++) { $v = $raw.best[$x]; if ($v -gt 1 -and ($bestAfter -lt 0 -or $v -lt $bestAfter)) { $bestAfter = $v } }
    $bestBefore = if ($raw.best[$b - 1] -gt 1) { [double]$raw.best[$b - 1] } else { -1.0 }
    $incident = $raw.inc[$b - 1] -gt $raw.inc[$a]
    $faster = ($bestBefore -le 0) -or ($llt -lt $bestBefore - 0.0015)
    # the rule: no time = not counted; quicker than iRacing's best = its best must become the lap; otherwise an incident in the lap = not counted; an off-track record alone never decides
    if (-not $official) { $counted = $false; $by = 'no-time' }
    elseif ($faster) { $counted = ($bestAfter -gt 0) -and ([math]::Abs($bestAfter - $llt) -le 0.0015); $by = if ($counted) { '' } else { 'not-best' } }
    elseif ($incident) { $counted = $false; $by = 'incident' }
    else { $counted = $true; $by = '' }
    $laps[[int]$run.n] = @{ a = $a; b = $b; t0 = $t0; t1 = $t1; computed = $computed; official = $official; llt = $llt; off = $off; offN = $offN; bestBefore = $bestBefore; bestAfter = $bestAfter; counted = $counted; by = $by }
  }
  return $laps
}
# time (s from the lap's start line) at which the lap reached `s` of the lap distance, pinned like iRacing's own figure
function Raw-CrossAt($raw, $lap, $s) {
  for ($i = $lap.a; $i -lt $lap.b; $i++) {
    if ($raw.pct[$i] -ge $s) {
      $p0 = $raw.pct[$i - 1]; $p1 = $raw.pct[$i]
      if ($i -eq $lap.a) { return 0.0 }
      $t = $raw.st[$i - 1] + ($raw.st[$i] - $raw.st[$i - 1]) * (($s - $p0) / ($p1 - $p0))
      return $t - $lap.t0
    }
  }
  return $lap.computed
}
function Raw-Slices($raw, $lap, $bounds) {   # $bounds: the start fractions, the last piece ends at the line
  $scale = if ($lap.official) { $lap.llt / $lap.computed } else { 1.0 }
  $out = @(); $cr = @()
  foreach ($s in $bounds) { $cr += (Raw-CrossAt $raw $lap $s) }
  $cr += $lap.computed
  for ($k = 0; $k -lt $bounds.Count; $k++) { $out += ($cr[$k + 1] - $cr[$k]) * $scale }
  return , $out
}

# ---- headless Chrome with the DevTools protocol (the same harness as workbench-test) ----
$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$script:cdp = $null
function Cdp-Open($url, $w = 1920, $h = 1080, $early = $null) {
  $prof = Join-Path $env:TEMP ('sr-chrome-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); $port = 9371
  $p = Start-Process -FilePath $chrome -ArgumentList @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$prof", "--remote-debugging-port=$port", "--window-size=$w,$h", '--hide-scrollbars', '--allow-file-access-from-files', 'about:blank') -PassThru -WindowStyle Hidden
  $page = $null
  for ($i = 0; $i -lt 50 -and -not $page; $i++) { Start-Sleep -Milliseconds 200; try { $arr = Invoke-RestMethod "http://127.0.0.1:$port/json"; foreach ($x in $arr) { if ($x.type -eq 'page') { $page = $x; break } } } catch { } }
  if (-not $page) { throw 'headless Chrome did not start' }
  $ws = New-Object System.Net.WebSockets.ClientWebSocket
  $null = $ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
  $script:cdp = @{ ws = $ws; proc = $p; prof = $prof; id = 0; errors = New-Object System.Collections.Generic.List[string] }
  $null = Cdp 'Page.enable' @{}
  $null = Cdp 'Runtime.enable' @{}
  $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = $w; height = $h; deviceScaleFactor = 1; mobile = $false }
  if ($early) { $null = Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = $early } }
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
    if ($o.method -eq 'Runtime.exceptionThrown') { $c.errors.Add($o.params.exceptionDetails.exception.description) }
    if ($o.id -eq $c.id) { return $o }
  }
}
function Cdp-Eval($expr) { $r = Cdp 'Runtime.evaluate' @{ expression = $expr; awaitPromise = $true; returnByValue = $true }; if ($r.result.exceptionDetails) { return "js error: " + $r.result.exceptionDetails.exception.description }; return $r.result.result.value }
function Cdp-Json($expr) { return (Cdp-Eval "JSON.stringify($expr)") | ConvertFrom-Json }
function Cdp-Shot($path) { $s = Cdp 'Page.captureScreenshot' @{ format = 'png' }; [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($s.result.data)) }
function Cdp-Wait($cond, $secs = 15) { for ($i = 0; $i -lt ($secs * 4); $i++) { if ((Cdp-Eval "(function(){try{return !!($cond)}catch(e){return false}})()") -eq $true) { return $true }; Start-Sleep -Milliseconds 250 }; return $false }
function Nav-Page($url, $ready = 'document.querySelector(".sr-tbl")') {
  $null = Cdp-Eval 'window.__old = 1; 1'
  $null = Cdp 'Page.navigate' @{ url = $url }
  return (Cdp-Wait ('!window.__old && typeof SessionReview !== "undefined" && SessionReview.ready && ' + $ready) 25)
}# the pretend irdash is writing this file while we read it: open it shared, try again a moment later if it is busy
function Read-Log {
  for ($i = 0; $i -lt 20; $i++) {
    try { $fs = [IO.File]::Open($script:logPath, 'Open', 'Read', 'ReadWrite'); $sr = New-Object IO.StreamReader($fs); $txt = $sr.ReadToEnd(); $sr.Close(); return @($txt -split "`r?`n" | Where-Object { $_ }) }
    catch { Start-Sleep -Milliseconds 100 }
  }
  return @()
}
function Cdp-Close() {
  $c = $script:cdp; if (-not $c) { return }; $script:cdp = $null
  try { $c.ws.Dispose() } catch { }
  try { $c.proc | Stop-Process -Force } catch { }
  Start-Sleep -Milliseconds 400
  Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | Where-Object { $_.CommandLine -like "*$($c.prof)*" } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }
  Start-Sleep -Milliseconds 300; try { Remove-Item -LiteralPath $c.prof -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}
function FileUrl($p) { 'file:///' + ($p -replace '\\', '/') }
# one reply of /analysis/channels: header only (the page reads the arrays itself)
function Read-WbHead($path) {
  $b = [IO.File]::ReadAllBytes($path)
  if ($b.Length -lt 8 -or [Text.Encoding]::ASCII.GetString($b, 0, 4) -ne 'PWB1') { return $null }
  $hl = [BitConverter]::ToInt32($b, 4); return [Text.Encoding]::UTF8.GetString($b, 8, $hl) | ConvertFrom-Json
}
# what is on the page: the table rows (time, sector cells and their classes, the strip as a string of p/n/y/g, gap)
$rowsJs = @'
(function(){return Array.prototype.map.call(document.querySelectorAll('.sr .sr-tbl .sr-row[data-lap]'),function(r){var c=r.children,ms=c[c.length-2],sec=[];for(var i=2;i<c.length-2;i++){if(!c[i].classList.contains('ms'))sec.push({t:c[i].textContent,c:c[i].className})}
return {lap:+r.dataset.lap,best:r.classList.contains('sr-best'),grey:r.classList.contains('grey'),time:c[1].textContent,tcls:c[1].className,sec:sec,mini:ms&&ms.classList.contains('ms')?Array.prototype.map.call(ms.children,function(i){return i.className}).join(''):'',gap:c[c.length-1].textContent}})})()
'@
# the colour rule, written again here from the server's numbers (the page must agree with it)
function Expect-Colours($m) {
  $ns = @($m.sectorAt).Count
  $valid = @($m.laps | Where-Object { $_.valid -and $null -ne $_.time })
  $pureV = @($valid | Where-Object { -not $_.offTrack -and $_.skip -ne 'off' })      # L-1b: the best sectors are joined only from counted laps with no off-track record
  $bs = @(); for ($k = 0; $k -lt $ns; $k++) { $bs += [double](($pureV | ForEach-Object { [double]$_.sectors[$k] } | Measure-Object -Minimum).Minimum) }
  $sm = @(); for ($i = 0; $i -lt 24; $i++) { $sm += [double](($pureV | ForEach-Object { [double]$_.mini[$i] } | Measure-Object -Minimum).Minimum) }
  $hist = ($null -ne $m.prev -and $null -ne $m.ever)
  $best = $valid | Sort-Object { [double]$_.time } | Select-Object -First 1
  $newPb = $hist -and $best -and ([double]$best.time -lt [double]$m.prev.time - 0.0005)
  $out = @{}
  foreach ($l in @($m.laps)) {
    $sec = @()
    for ($k = 0; $k -lt $ns; $k++) {
      if ($null -eq $l.sectors) { $sec += 'sg'; continue }
      $v = [double]$l.sectors[$k]
      $c = if (-not $l.valid) { 'sg' } elseif ($l.offTrack -or $l.skip -eq 'off') { 'sy' } elseif ($hist -and $v -le [math]::Min([double]$m.ever.sectors[$k], $bs[$k]) + 1e-6) { 'sp' } elseif ($v -le $bs[$k] + 1e-6) { 'sn' } else { 'sy' }
      $sec += $c
    }
    $mini = ''
    for ($i = 0; $i -lt 24; $i++) {
      if ($null -eq $l.mini) { $mini += 'g'; continue }
      $v = [double]$l.mini[$i]
      $mini += if (-not $l.valid) { 'g' } elseif ($l.offTrack -or $l.skip -eq 'off') { 'y' } elseif ($hist -and $v -le [math]::Min([double]$m.ever.mini[$i], $sm[$i]) + 1e-6) { 'p' } elseif ($v -le $sm[$i] + 1e-6) { 'n' } else { 'y' }
    }
    $isBest = $best -and $l.n -eq $best.n
    $tc = if (-not $l.valid) { 'sg' } elseif ($isBest) { if ($newPb) { 'sp' } else { 'sn' } } else { 'sy' }
    $out[[int]$l.n] = @{ sec = $sec; mini = $mini; time = $tc }
  }
  return $out
}

# ---- a pretend irdash for the dashboard part: the real www files, canned analysis / review replies, a log of every request ----
$srvScript = {
  param($port, $www, $cfgFile, $logFile)
  $l = New-Object System.Net.HttpListener; $l.Prefixes.Add("http://localhost:$port/"); $l.Start()
  $types = @{ '.html' = 'text/html; charset=utf-8'; '.js' = 'application/javascript; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.png' = 'image/png' }
  while ($l.IsListening) {
    try { $ctx = $l.GetContext() } catch { break }
    $req = $ctx.Request; $res = $ctx.Response; $path = $req.Url.AbsolutePath
    $bytes = $null; $type = 'application/json; charset=utf-8'; $code = 200
    try {
      Add-Content -LiteralPath $logFile -Value ($path + $req.Url.Query) -Encoding UTF8
      $cfg = Get-Content -LiteralPath $cfgFile -Raw | ConvertFrom-Json
      if ($path -eq '/stop') { $bytes = [Text.Encoding]::ASCII.GetBytes('bye'); $l.Stop() }
      elseif ($path -eq '/analysis/session') {
        if ([int]$cfg.sessionCode -ne 200) { $code = [int]$cfg.sessionCode; $bytes = [Text.Encoding]::UTF8.GetBytes('{"error":"pretend"}') }
        else { $bytes = [IO.File]::ReadAllBytes($cfg.session) }
      }
      elseif ($path -eq '/analysis/channels') { $bytes = [IO.File]::ReadAllBytes($cfg.channels); $type = 'application/octet-stream' }
      elseif ($path -eq '/analysis/race') {      # the race log of a session: 200 when the test says there is one, 404 when not (W6b: RACE button)
        $rc = if ($null -ne $cfg.raceCode) { [int]$cfg.raceCode } else { 404 }
        $code = $rc; $bytes = [Text.Encoding]::UTF8.GetBytes($(if ($rc -eq 200) { '{"ok":true}' } else { '{"error":"no field data for this session"}' }))
      }
      elseif ($path -eq '/vault/review') { $bytes = [Text.Encoding]::UTF8.GetBytes($cfg.review) }
      elseif ($path -eq '/vault/nav') { $bytes = [Text.Encoding]::UTF8.GetBytes('{"enabled":false}') }
      elseif ($path -eq '/api/do' -or $path -eq '/api/nav') { $type = 'text/plain'; $bytes = [Text.Encoding]::ASCII.GetBytes('ok') }
      elseif ($path.StartsWith('/v2/') -and -not $path.Contains('..')) {
        $f = Join-Path $www ($path.Substring(4).Replace('/', '\'))
        if (Test-Path -LiteralPath $f -PathType Leaf) { $bytes = [IO.File]::ReadAllBytes($f); $ext = [IO.Path]::GetExtension($f).ToLower(); $type = if ($types.ContainsKey($ext)) { $types[$ext] } else { 'application/octet-stream' } }
        else { $code = 404; $bytes = [Text.Encoding]::ASCII.GetBytes('no') }
      }
      else { $code = 404; $bytes = [Text.Encoding]::UTF8.GetBytes('{}') }
    } catch { $code = 500; $bytes = [Text.Encoding]::UTF8.GetBytes('{"error":"pretend server"}') }
    $res.StatusCode = $code; $res.ContentType = $type; $res.ContentLength64 = $bytes.Length
    try { $res.OutputStream.Write($bytes, 0, $bytes.Length); $res.OutputStream.Close() } catch { }
  }
}
$script:job = $null

try {
  New-Item -ItemType Directory -Force $work, $dAB, $dB, $dC | Out-Null
  Section '1. copies of four old sessions (the vault''s own copies) and a compile'
  $newestDoc = $null
  $docTel = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'iRacing\telemetry'
  if (Test-Path -LiteralPath $docTel) { $newestDoc = Get-ChildItem -LiteralPath $docTel -Filter '*.ibt' | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }
  Check 'none of the copies is the newest telemetry file' (-not $newestDoc -or ($newestDoc.Name -notin @($pbName, $midName, $oldName, $smallName)))
  $plan = @(
    @{ from = '2026-10-10 00-13-18.ibt'; to = $pbName; dirs = @($dAB, $dB) }, @{ from = '2026-10-10 13-28-11.ibt'; to = $midName; dirs = @($dAB) },
    @{ from = '2026-10-09 10-28-32.ibt'; to = $oldName; dirs = @($dB) }, @{ from = '2026-10-06 21-20-59.ibt'; to = $smallName; dirs = @($dC) })
  foreach ($mC in $plan) {
    $from = Join-Path $vaultDir $mC.from
    if (-not (Test-Path -LiteralPath $from)) { $from = Join-Path $docTel ($pre + $mC.from) }      # L-1: the Vault keeps copies only of laps iRacing counted; the same untouched file then comes from the telemetry folder
    Check "the real file is there (the vault's copy, else the original): $($mC.from)" (Test-Path -LiteralPath $from)
    foreach ($d in $mC.dirs) { Copy-Item -LiteralPath $from -Destination (Join-Path $d $mC.to) }
  }
  $build = powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'dash\build.ps1') -NoDeploy | Out-String
  $m = [regex]::Match($build, 'built in (.+?) \(not deployed\)')
  Check 'dash\build.ps1 -NoDeploy compiled (sessionreview.cs is in its list)' ($LASTEXITCODE -eq 0 -and $m.Success -and (Get-Content (Join-Path $root 'dash\build.ps1') -Raw) -match 'sessionreview\.cs')
  if (-not $m.Success) { throw $build }
  $exe = Join-Path $m.Groups[1].Value.Trim() 'irdash.exe'
  Check 'irdash.cs has the /analysis/session route' ((Get-Content (Join-Path $root 'dash\src\irdash.cs') -Raw) -match 'path == "/analysis/session"')
  # a throw-away exe from the same sources with its own Main (tests\sr-main.cs): the Session Review data without irdash
  $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  # every source on build.ps1's $src lines ("$d\src\x.cs" and (Join-Path $d "..\src\x.cs"), the $src += lines too) and its /r: list,
  # so the harness never falls behind a new file (2026-11-14: irdash.cs needed DeckGuard from ..\src\deckguard.cs)
  $buildText = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
  $srcBlock = [regex]::Match($buildText, '(?s)\$src = @\(.*?(?=\r?\n& \$csc)').Value   # the first $src line (two lines long) through the last $src += line
  $srcs = @()
  foreach ($mS in [regex]::Matches($srcBlock, '"(\$d\\|\.\.\\)src\\([A-Za-z0-9_]+\.cs)"')) {
    if ($mS.Groups[1].Value -eq '$d\') { $srcs += Join-Path $root ('dash\src\' + $mS.Groups[2].Value) } else { $srcs += Join-Path $root ('src\' + $mS.Groups[2].Value) }
  }
  $srcs += Join-Path $root 'tests\sr-main.cs'
  $refs = @([regex]::Matches($buildText, '/r:(System[A-Za-z.]*\.dll)') | ForEach-Object { '/r:' + $_.Groups[1].Value } | Select-Object -Unique)
  $harness = Join-Path $work 'srharness.exe'
  $cout = & $csc /nologo /target:winexe /optimize+ /platform:anycpu /main:IRDash.SrMain "/out:$harness" @refs @srcs | Out-String
  Check 'the data harness compiled from the same sources' ($LASTEXITCODE -eq 0 -and (Test-Path $harness))
  if (-not (Test-Path $harness)) { throw $cout }

  function Invoke-Session($dir, $id, $lap, $tag) {
    $out = Join-Path $work "$tag.json"
    $mA = "--root `"$root`" --dir `"$dir`" --id `"$id`" --out `"$out`""; if ($lap) { $mA += " --lap $lap" }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $harness -ArgumentList $mA -PassThru -Wait -WindowStyle Hidden
    $r = @{ exit = $p.ExitCode; ms = $sw.ElapsedMilliseconds; path = $out; text = (Get-Content -LiteralPath $out -Raw) }
    $r.j = $r.text | ConvertFrom-Json
    return $r
  }
  function Invoke-Channels($dir, $id, $lap, $ref, $tag) {
    $out = Join-Path $work "$tag.bin"
    $mA = "--analysis --channels --root `"$root`" --dir `"$dir`" --id `"$id`" --lap $lap --ref `"$ref`" --ch `"Lat,Lon`" --out `"$out`""
    $p = Start-Process -FilePath $exe -ArgumentList $mA -PassThru -Wait -WindowStyle Hidden
    return @{ exit = $p.ExitCode; path = $out; head = (Read-WbHead $out) }
  }

  Section '2. the data against the raw file: lap times, sectors, optimal, consistency (Road Atlanta, the PB session)'
  $runA = Invoke-Session $dAB $pbName 0 'A'
  $mA = $runA.j
  Note "session data: $($runA.text.Length) characters, $($runA.ms) ms (process start, both files read)"
  Check 'the reply is JSON without an error and exit 0' ($runA.exit -eq 0 -and -not $mA.error)
  $raw = Read-Raw (Join-Path $dAB $pbName)
  $rl = Raw-Laps $raw
  $yamlSectors = @([regex]::Matches($raw.yaml, 'SectorStartPct:\s*([0-9.]+)') | ForEach-Object { [double]$_.Groups[1].Value })
  Note "iRacing's own split points in the file (SplitTimeInfo): $($yamlSectors -join ', ')"
  Check 'the sector split points are the ones in the file''s session info (Road Atlanta has four, not three)' (@($mA.sectorAt).Count -eq $yamlSectors.Count -and $yamlSectors.Count -eq 4 -and (Near $mA.sectorAt[1] $yamlSectors[1] 0.000001) -and (Near $mA.sectorAt[3] $yamlSectors[3] 0.000001) -and $mA.sectorFrom -eq 'yaml')
  Check 'identity: the Corvette at Road Atlanta Full Course, 4.06 km, a Race, Peter, car number 64 from the session' ($mA.car -eq 'Chevrolet Corvette Z06 GT3.R' -and $mA.track -eq 'Road Atlanta' -and $mA.config -eq 'Full Course' -and (Near $mA.lengthM 4056.9 0.1) -and $mA.type -eq 'Race' -and $mA.driver -like 'Peter*' -and $mA.carNumber -eq '64')
  $startLocal = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$mA.startMs).ToLocalTime()
  Check 'the session date is the one in the file name (2026-10-10 00:13:18)' ($startLocal.ToString('yyyy-MM-dd HH:mm:ss', $inv) -eq '2026-10-10 00:13:18')
  $laps = @($mA.laps)
  Check 'eleven laps are listed, 1 to 11, once each, in order' ($laps.Count -eq 11 -and (($laps | ForEach-Object { $_.n }) -join ',') -eq '1,2,3,4,5,6,7,8,9,10,11')
  $okTimes = $true; $okFlags = $true; $worst = 0.0; $nOff = 0
  foreach ($l in $laps) {
    $r = $rl[[int]$l.n]
    if ($l.valid) {
      if (-not $r -or -not $r.official -or (F3 $l.time) -ne (F3 $r.llt)) { $okTimes = $false; Note "lap $($l.n): server $($l.time) raw $(F3 $r.llt)" }
    }
  }
  Check 'every valid lap time equals LapLastLapTime, iRacing''s own figure, to 0.001 (4 counted laps: 6, 7, 8, 10)' ($okTimes -and @($laps | Where-Object { $_.valid }).Count -eq 4 -and (($laps | Where-Object { $_.valid } | ForEach-Object { $_.n }) -join ',') -eq '6,7,8,10')
  # L-1: one lap rule, iRacing's. Worked out here from the raw records alone (off-track surface, iRacing's best lap after the line) for every full lap.
  $ruleOk = $true; $nTimedRaw = 0; $nCountedRaw = 0
  foreach ($l in $laps) {
    $r = $rl[[int]$l.n]; if (-not $r) { continue }      # laps 1 and 11 are not full laps: OUT and IN
    if ($r.official) { $nTimedRaw++ }; if ($r.counted) { $nCountedRaw++ }
    if ([bool]$l.valid -ne [bool]$r.counted -or [bool]$l.timed -ne [bool]$r.official) { $ruleOk = $false; Note "lap $($l.n): server valid=$($l.valid) timed=$($l.timed); raw records say counted=$($r.counted) timed=$($r.official) (off track $($r.off), iRacing's best after the line $($r.bestAfter))" }
  }
  # the evidence per lap (the table of the log): lap, time, off-track records, iRacing's best before / after the line, the verdict and what decided it
  foreach ($l in $laps) { $r = $rl[[int]$l.n]; if ($r -and $r.official) { Note ("lap {0,2}  {1}  off-track records {2,2}  iRacing best before {3} after {4}  -> {5}: {6}" -f $l.n, (F3 $r.llt), $r.offN, (F3 $r.bestBefore), (F3 $r.bestAfter), $(if ($r.counted) { 'COUNTED' } else { 'not counted' }), $r.by) } }
  $evOk = $true
  foreach ($l in $laps) { $r = $rl[[int]$l.n]; if (-not $r -or -not $r.official) { continue }
    if ($l.offSamples -ne $r.offN -or $l.why -ne $r.by) { $evOk = $false; Note "lap $($l.n): server off $($l.offSamples) '$($l.why)'; raw off $($r.offN) '$($r.by)'" } }
  Check 'the evidence the server gives for every timed lap (off-track records, the verdict and why) is what the raw records say' $evOk
  Check 'the lap rule (W0-6): laps 6, 7 became iRacing''s best, 8 and 10 are slower with no incident (10 has one off-track record: not fatal) - counted; laps 2 and 5 are quicker than its best so far (it had none) and it did not change - not counted; lap 9 had an incident - not counted' ($ruleOk -and $nTimedRaw -eq 7 -and $nCountedRaw -eq 4 -and $rl[6].by -eq '' -and $rl[7].by -eq '' -and $rl[8].by -eq '' -and $rl[10].by -eq '' -and $rl[10].off -and $rl[2].by -eq 'not-best' -and $rl[5].by -eq 'not-best' -and $rl[9].by -eq 'incident')
  $offTimed = @(2, 5, 9 | ForEach-Object { $laps[$_ - 1] })
  Check 'a timed lap iRacing did not count with a short off-track (laps 2, 5, 9) keeps its time, is NOT valid, has no skip of our own, and is flagged OFF - a fact, iRacing''s verdict' (@($offTimed | Where-Object { $_.valid -or -not $_.timed -or -not $_.offTrack -or $_.flag -ne 'OFF' -or $_.skip -ne '' -or $null -eq $_.time -or $null -eq $_.sectors }).Count -eq 0 -and ($offTimed | ForEach-Object { $rl[[int]$_.n].off }) -notcontains $false)
  # and it is left out of everything that counts: the best lap, the optimal, the best-5, the previous-best history
  $timedAll = @($laps | Where-Object { $_.timed -and $_.sectors })
  $allSec = @(0..3 | ForEach-Object { $k = $_; [double](($timedAll | ForEach-Object { [double]$_.sectors[$k] } | Measure-Object -Minimum).Minimum) })
  $valSec = @(0..3 | ForEach-Object { $k = $_; [double](($laps | Where-Object { $_.valid } | ForEach-Object { [double]$_.sectors[$k] } | Measure-Object -Minimum).Minimum) })
  Check 'left out of the optimal: the optimal joins the best sectors of the 3 counted laps; joining all 7 timed laps would give a different (quicker) lap' ((Near $mA.optimal (($valSec | ForEach-Object { [math]::Round($_, 3, 'AwayFromZero') } | Measure-Object -Sum).Sum) 0.0001) -and (($allSec | Measure-Object -Sum).Sum) -lt (($valSec | Measure-Object -Sum).Sum) - 0.005)
  Check 'left out of the best-5 average and the lap count: 4 laps (the counted ones), not the 7 timed ones' ($mA.consistency.n -eq 4 -and $mA.validLaps -eq 4)
  $untimed = (-not $laps[2].valid) -and (-not $laps[3].valid) -and ($rl[3].llt -lt 1) -and ($rl[4].llt -lt 1)
  Check 'the best lap is lap 7, 1:19.549, and the laps iRacing did not time are not valid (laps 3 and 4: LapLastLapTime -1)' ($mA.best.lap -eq 7 -and (F3 $mA.best.time) -eq '79.549' -and $untimed)
  Check 'flags: lap 1 OUT, lap 3 OFF (our rule saw the car off track), lap 4 INVALID (iRacing gave no time, our rules saw nothing), lap 11 IN, the valid laps have none' ($laps[0].flag -eq 'OUT' -and $laps[2].flag -eq 'OFF' -and $laps[2].skip -eq 'off' -and $laps[3].flag -eq 'INVALID' -and $laps[3].skip -eq '' -and $laps[10].flag -eq 'IN' -and @($laps | Where-Object { $_.valid -and $_.flag -ne '' }).Count -eq 0)
  Check 'only facts in the flag words: every lap that does not count is OUT, IN, PIT, OFF (the off-track seen), or INVALID (nothing seen); OFF only where our skip says off or iRacing timed the lap and the records show the off-track; INVALID only where nothing was seen' (@($laps | Where-Object { -not $_.valid -and $_.flag -notin 'OUT', 'IN', 'PIT', 'OFF', 'INVALID' }).Count -eq 0 -and @($laps | Where-Object { $_.flag -eq 'OFF' -and $_.skip -ne 'off' -and -not ($_.timed -and $_.offTrack) }).Count -eq 0 -and @($laps | Where-Object { $_.flag -eq 'INVALID' -and ($_.skip -ne '' -or $_.offTrack) }).Count -eq 0)
  # sectors: cut at the file's own split points, from the raw records, pinned to iRacing's time
  $maxDiff = 0.0; $sumOk = $true; $cnt = 0
  foreach ($l in $laps | Where-Object { $_.valid }) {
    $r = $rl[[int]$l.n]; $exp = Raw-Slices $raw $r $yamlSectors
    $sum = 0.0
    for ($k = 0; $k -lt 4; $k++) { $d = [math]::Abs([double]$l.sectors[$k] - $exp[$k]); if ($d -gt $maxDiff) { $maxDiff = $d }; $sum += [double]$l.sectors[$k]; $cnt++ }
    if ([math]::Abs($sum - [double]$l.time) -gt 0.0025) { $sumOk = $false }
  }
  Note "HAND CHECK sectors: $cnt sector times of the 4 counted laps, largest difference from the raw records $([math]::Round($maxDiff, 4)) s"
  Check 'every sector time equals the one worked out from the raw records (LapDistPct crossing the split point) within 0.002 s' ($cnt -eq 16 -and $maxDiff -lt 0.002)
  Check 'S1 + S2 + S3 + S4 add up to the lap time (within the rounding of four 3-decimal figures)' $sumOk
  $l7 = $laps[6]; $exp7 = Raw-Slices $raw $rl[7] @(0..23 | ForEach-Object { $_ / 24.0 })
  $md = 0.0; $ms = 0.0; for ($i = 0; $i -lt 24; $i++) { $md = [math]::Max($md, [math]::Abs([double]$l7.mini[$i] - $exp7[$i])); $ms += [double]$l7.mini[$i] }
  Check 'lap 7''s 24 mini-sectors match the raw records within 0.002 s and add up to the lap time' ($md -lt 0.002 -and (Near $ms 79.549 0.003))
  $valid = @($laps | Where-Object { $_.valid })
  $bs = @(0..3 | ForEach-Object { $k = $_; [double](($valid | ForEach-Object { [double]$_.sectors[$k] } | Measure-Object -Minimum).Minimum) })
  Check 'optimal = the best iRacing sectors of the counted laps joined, each at the millisecond it is shown (11.577 + 22.441 + 27.577 + 17.566 = 79.161)' ((Near $mA.optimal (($bs | ForEach-Object { [math]::Round($_, 3, 'AwayFromZero') } | Measure-Object -Sum).Sum) 0.0001) -and (F3 $mA.optimal) -eq '79.161' -and (Near $mA.bestSectors[0] 11.577 0.0006) -and (Near $mA.bestSectors[1] 22.441 0.0006) -and (Near $mA.bestSectors[3] 17.566 0.0006))
  $tt = @($valid | ForEach-Object { [double]$_.time } | Sort-Object | Select-Object -First 5); $avg = ($tt | Measure-Object -Average).Average
  $sd = [math]::Sqrt((($tt | ForEach-Object { ($_ - $avg) * ($_ - $avg) }) | Measure-Object -Sum).Sum / $tt.Count)
  Check 'consistency = the average of the best valid laps (4 counted laps: 1:19.859) and their spread' ($mA.consistency.n -eq 4 -and $tt.Count -eq 4 -and (Near $mA.consistency.avg $avg 0.0006) -and (Near $mA.consistency.sd $sd 0.0006) -and (F3 $mA.consistency.avg) -eq '79.859')
  Check 'seconds on track come from the file: 60508 records at 60 Hz = 1008 s' ((Near $mA.seconds 1008 1) -and $raw.n -eq 60508)
  $modExp = [long]((Get-Item -LiteralPath (Join-Path $dAB $pbName)).LastWriteTimeUtc - (New-Object DateTime 1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc))).TotalMilliseconds
  Check 'the reply says when the file was last written (the page tells this session from an older one with it)' ([math]::Abs([double]$mA.modMs - $modExp) -lt 2000)

  Section '3. the rules: previous best, never itself, history colours, notes by the C-30 thresholds'
  Check 'the reference is his previous best from ANOTHER session: the afternoon lap 7, 1:19.575' ($mA.ref.kind -eq 'previous' -and $mA.ref.file -eq $midName -and $mA.ref.lap -eq 7 -and (F3 $mA.ref.time) -eq '79.575' -and $mA.prev.file -eq $midName -and $mA.prev.laps -eq 1)
  # L-1: the afternoon had six timed laps but iRacing counted only lap 7 (laps 2 to 6 each have an off-track record): only lap 7 is history, so the previous best is a lap iRacing counted
  $rlMid = Raw-Laps (Read-Raw (Join-Path $dAB $midName))
  Check 'the previous best is a lap iRacing counted: in the afternoon laps 2 to 6 are timed but have an off-track record in the raw records, only lap 7 counted - so lap 7 (1:19.575) is the whole history' ((@(2..6 | Where-Object { $rlMid[$_].official -and $rlMid[$_].off -and -not $rlMid[$_].counted }).Count -eq 5) -and $rlMid[7].counted -and (F3 $rlMid[7].llt) -eq '79.575')
  Check 'the lap shown is the best one and it is never its own reference' ($mA.shown.lap -eq 7 -and -not ($mA.ref.file -eq $mA.file -and $mA.ref.lap -eq $mA.shown.lap))
  $S2 = Invoke-Session $dAB $midName 0 'A2'
  $other = $S2.j
  $evS = @(0..3 | ForEach-Object { $k = $_; [double](($other.laps | Where-Object { $_.valid } | ForEach-Object { [double]$_.sectors[$k] } | Measure-Object -Minimum).Minimum) })
  $evM = @(0..23 | ForEach-Object { $k = $_; [double](($other.laps | Where-Object { $_.valid } | ForEach-Object { [double]$_.mini[$k] } | Measure-Object -Minimum).Minimum) })
  $evOk = $true; for ($k = 0; $k -lt 4; $k++) { if (-not (Near $mA.ever.sectors[$k] $evS[$k] 0.0006)) { $evOk = $false } }; for ($k = 0; $k -lt 24; $k++) { if (-not (Near $mA.ever.mini[$k] $evM[$k] 0.0006)) { $evOk = $false } }
  Check 'the history (best ever per sector and per mini-sector) is the minimum over the other session''s valid laps' $evOk
  Check 'the same data with the afternoon as the session: its best is lap 7 at 1:19.575 and the PB session is the history (1:19.549, not a new PB)' ($other.best.lap -eq 7 -and (F3 $other.best.time) -eq '79.575' -and (F3 $other.prev.time) -eq '79.549')
  $runC = Invoke-Session $dC $smallName 0 'C'
  $mC = $runC.j
  $rlC = Raw-Laps (Read-Raw (Join-Path $dC $smallName))
  Check 'a short real session (3 laps) reads without a problem: lap 1 OUT, lap 2 valid, lap 3 timed but with an off-track record = OFF and not counted, no history' ($runC.exit -eq 0 -and @($mC.laps).Count -eq 3 -and $mC.laps[0].flag -eq 'OUT' -and $mC.laps[1].valid -and $mC.laps[2].timed -and -not $mC.laps[2].valid -and $mC.laps[2].flag -eq 'OFF' -and $rlC[3].official -and $rlC[3].off -and $mC.validLaps -eq 1 -and $null -eq $mC.prev -and $null -eq $mC.ever)
  Check 'with no history and no other counted lap there is no reference at all - never the best lap itself, and never a lap iRacing did not count (lap 3 is timed 1:20.352 but not counted)' ($null -eq $mC.ref -and $mC.shown.lap -eq 2 -and (F3 $mC.laps[2].time) -eq '80.352')
  $runB = Invoke-Session $dB $oldName 6 'B'
  $mB = $runB.j
  Check 'a chosen lap: lap 6 of an older session is shown against the PB (lap 7 of the PB session), the best lap (9) stays the best' ($mB.shown.lap -eq 6 -and $mB.best.lap -eq 9 -and $mB.ref.lap -eq 7 -and $mB.ref.file -eq $pbName -and $mB.ref.kind -eq 'previous')
  $runB8 = Invoke-Session $dB $oldName 8 'B8'
  Check 'a lap iRacing did not count cannot be the lap shown: asking for lap 8 of that session (timed 1:20.366, off-track) leaves the best lap (9) on the screen' ($runB8.exit -eq 0 -and $runB8.j.shown.lap -eq 9 -and $runB8.j.best.lap -eq 9 -and -not (@($runB8.j.laps)[7].valid) -and (@($runB8.j.laps)[7].flag -eq 'OFF'))
  $runA6 = Invoke-Session $dAB $pbName 6 'A6'
  $mA6 = $runA6.j
  $notes = @($mA6.notes)
  Check 'a chosen lap with a data note: lap 6 of the PB session against the afternoon lap 7 - C-30 finds one clear cause (T1: braking starts 12 m later, -0.06 s), at most three notes' ($mA6.shown.lap -eq 6 -and $mA6.best.lap -eq 7 -and $mA6.ref.file -eq $midName -and $mA6.ref.lap -eq 7 -and $notes.Count -ge 1 -and $notes.Count -le 3 -and $notes[0].label -eq 'T1' -and $notes[0].code -eq 'brake' -and $notes[0].fact -eq 'braking starts 12 m later')
  $okN = $true
  foreach ($n in $notes) {
    $thr = switch ($n.code) { 'brake' { [math]::Abs([double]$n.dBrakeM) -ge 5 } 'entry' { [math]::Abs([double]$n.dEntryKmh) -ge 3 } 'min' { [math]::Abs([double]$n.dMinKmh) -ge 3 } 'pickup' { [math]::Abs([double]$n.dPickupM) -ge 10 } 'exit' { [math]::Abs([double]$n.dExitKmh) -ge 3 } default { $false } }
    if (-not ([math]::Abs([double]$n.dTime) -ge 0.05 -and $thr -and $n.fact.Length -gt 0)) { $okN = $false; Note "note $($n.label) breaks a threshold" }
  }
  Check 'every note passes the C-30 thresholds: the corner differs by 0.05 s or more and its one cause by 5 m / 3 km/h / 10 m' $okN
  Check 'notes are sorted by the time they are about, biggest first' ((@($notes | ForEach-Object { [math]::Abs([double]$_.dTime) }) -join ',') -eq ((@($notes | ForEach-Object { [math]::Abs([double]$_.dTime) }) | Sort-Object -Descending) -join ','))
  # W4-1 (2026-11-14): T2's apex is Lovely's 712 m; the slowest point is 79 m after it (raw records: 144.80 at 790.7 m vs 139.13 at 790.6 m on the afternoon lap 7),
  # the way out 1.613 vs 1.699 s and the way in 1.435 vs 1.430 s, so the minimum is now the one clear cause (it was within 8 m of the old apex: no note)
  Check 'the PB session against its previous best has corners (14) and one note: T2, the minimum speed 6 km/h higher, 0.09 s gained on the way out' (@($mA.corners).Count -eq 14 -and @($mA.notes).Count -eq 1 -and $mA.notes[0].label -eq 'T2' -and $mA.notes[0].code -eq 'min' -and $mA.notes[0].cause -eq 'Minimum speed 6 km/h higher and gained 0.09 s on the way out.')
  $codes = @($mB.corners | ForEach-Object { $_.dTime })
  Check 'every corner carries its time against the reference (the map labels use them)' (@($mB.corners).Count -eq 14 -and ($mB.corners | Where-Object { $null -eq $_.dTime }).Count -eq 0)

  Section '3b. iRacing''s own best lap is the evidence: a lap with an off-track record that BECAME its best counts, whatever our off-track record says'
  # 2026-10-06 21-10-08: laps 2 (42 off-track records) and 3 (34) were quicker than iRacing's best so far and its LapBestLapTime became each of them - it counted them
  $dD = Join-Path $work 'd'; New-Item -ItemType Directory -Force $dD | Out-Null
  $nameD = $pre + '2026-10-06 21-10-08.ibt'
  Copy-Item -LiteralPath (Join-Path $docTel $nameD) -Destination (Join-Path $dD $nameD)
  $runD = Invoke-Session $dD $nameD 0 'D'; $mD = $runD.j
  $rawD = Raw-Laps (Read-Raw (Join-Path $dD $nameD))
  $lD = @($mD.laps)
  foreach ($ln in 1, 2, 3) { $x = @($lD | Where-Object { $_.n -eq $ln })[0]; if ($x) { $r = $rawD[$ln]; Note ("lap {0}  {1}  off-track records {2,2}  iRacing best before {3} after {4}  -> {5}: {6}" -f $ln, (F3 $r.llt), $r.offN, (F3 $r.bestBefore), (F3 $r.bestAfter), $(if ($r.counted) { 'COUNTED' } else { 'not counted' }), $r.by) } }
  $dOk = $runD.exit -eq 0 -and @($lD | Where-Object { $_.n -in 1, 2, 3 }).Count -eq 3
  foreach ($ln in 2, 3) { $x = @($lD | Where-Object { $_.n -eq $ln })[0]; $r = $rawD[$ln]; if (-not ($x -and $x.valid -and $x.offTrack -and $x.flag -eq '' -and $r.counted -and $r.off -and $x.offSamples -eq $r.offN -and $x.why -eq '')) { $dOk = $false; Note "lap $ln not as expected" } }
  Check 'laps 2 (1:21.380, 42 off-track records) and 3 (1:20.695, 34) are COUNTED: iRacing''s best lap became each of them (82.436 then 81.380 then 80.695), so its evidence beats our off-track record; they carry no flag word' ($dOk -and (F3 $rawD[2].llt) -eq '81.380' -and $rawD[2].offN -eq 42 -and (F3 $rawD[3].llt) -eq '80.695' -and $rawD[3].offN -eq 34 -and (F3 $rawD[3].bestBefore) -eq '81.380' -and (F3 $rawD[3].bestAfter) -eq '80.695')
  Check 'so the best lap of that session is lap 3 (1:20.695, a lap with an off-track record that iRacing counted) and 3 laps are valid' ($mD.best.lap -eq 3 -and (F3 $mD.best.time) -eq '80.695' -and $mD.validLaps -eq 3)
  # a practice session (Ferrari, Road Atlanta): the laps have hundreds of off-track records (our C-30 skip is "off") but iRacing's best became every one of them from lap 1 to 4 -
  # lap 4 (1:44.133) is the reference the live delta bar adopted for this car and track. Lap 5 is not quicker than that and has off-track records: no evidence, the record decides.
  $dF = Join-Path $work 'f'; New-Item -ItemType Directory -Force $dF | Out-Null
  $nameF = 'ferrari296gt3_roadatlanta full 2026-10-10 17-45-41.ibt'
  Copy-Item -LiteralPath (Join-Path $docTel $nameF) -Destination (Join-Path $dF $nameF)
  $runF = Invoke-Session $dF $nameF 0 'F'; $mF = $runF.j
  $rawF = Raw-Laps (Read-Raw (Join-Path $dF $nameF))
  $lF = @($mF.laps)
  foreach ($ln in 1, 2, 3, 4, 5) { $r = $rawF[$ln]; if ($r) { Note ("lap {0}  {1}  off-track records {2,4}  iRacing best before {3} after {4}  -> {5}: {6}" -f $ln, (F3 $r.llt), $r.offN, (F3 $r.bestBefore), (F3 $r.bestAfter), $(if ($r.counted) { 'COUNTED' } else { 'not counted' }), $r.by) } }
  $fOk = $runF.exit -eq 0
  foreach ($ln in 1, 2, 3, 4) { $x = @($lF | Where-Object { $_.n -eq $ln })[0]; $r = $rawF[$ln]; if (-not ($x -and $x.valid -and $x.skip -eq 'off' -and $r.counted -and $r.offN -gt 45 -and $x.why -eq '')) { $fOk = $false; Note "ferrari lap $ln not as expected" } }
  $x5 = @($lF | Where-Object { $_.n -eq 5 })[0]
  Check 'practice: laps 1 to 4 have 3107, 1766, 513 and 686 off-track records (over our 45) but iRacing''s best became each of them: all COUNTED; the best lap is lap 4, 1:44.133' ($fOk -and $mF.best.lap -eq 4 -and (F3 $mF.best.time) -eq '104.133' -and $mF.validLaps -eq 4)
  Check 'lap 5 (1:50.527) is not quicker than iRacing''s best so far (104.133), so its best says nothing; it had an incident: not counted, flagged OFF' ($x5 -and -not $x5.valid -and $x5.flag -eq 'OFF' -and $x5.why -eq 'incident' -and -not $rawF[5].counted)
  # L-1b: the optimal / theoretical best joins sectors only from counted laps with NO off-track record (and not skip "off"). Every counted lap of the Ferrari practice has hundreds of
  # records, so there is nothing to join: no optimal at all (before: 1:30.279 against a best of 1:44.133, built from sectors across the grass). Best lap, best-N stay on iRacing's verdict.
  $pureF = @($lF | Where-Object { $_.valid -and -not $_.offTrack -and $_.skip -ne 'off' })
  Check 'practice Ferrari: no counted lap without an off-track record, so there is NO optimal and no best sectors (null), while the best lap (1:44.133, lap 4) and the best-4 average still follow iRacing''s verdict' ($pureF.Count -eq 0 -and $null -eq $mF.optimal -and $null -eq $mF.bestSectors -and $mF.best.lap -eq 4 -and $mF.consistency.n -eq 4 -and @($lF | Where-Object { $_.valid }).Count -eq 4 -and (@($rawF[1], $rawF[2], $rawF[3], $rawF[4]) | Where-Object { $_.counted -and $_.offN -eq 0 }).Count -eq 0)
  # 21-10-08: laps 2 and 3 are counted but have 42 and 34 records, lap 3 (1:20.695) is the best lap; only lap 1 (1:22.436) is clean, and joining it would give a "best" slower than the best lap: no optimal
  Check '21-10-08: only lap 1 is clean; the best lap (3, 1:20.695) is not, so the optimal that could be joined (from lap 1 alone, 1:22.436) is slower than the best lap: none' ($null -eq $mD.optimal -and $null -eq $mD.bestSectors -and $mD.best.lap -eq 3 -and $mD.validLaps -eq 3)
  # the other practice sessions of the real folder: never an optimal far under the best lap; where one is shown it is joined from clean counted laps only (checked against the reply's own lap list)
  $extra = @(@{ n = 'ferrari296gt3_roadatlanta full 2026-10-10 20-31-24.ibt'; k = 'g' }, @{ n = 'ferrari296gt3_virginia 2022 full 2026-10-10 18-14-24.ibt'; k = 'h' }, @{ n = 'bmwm4gt3_roadatlanta full 2026-10-10 16-40-31.ibt'; k = 'i' })
  foreach ($e in $extra) {
    $dX = Join-Path $work $e.k; New-Item -ItemType Directory -Force $dX | Out-Null
    Copy-Item -LiteralPath (Join-Path $docTel $e.n) -Destination (Join-Path $dX $e.n)
    $rX = Invoke-Session $dX $e.n 0 ('X' + $e.k); $mX = $rX.j
    $pX = @($mX.laps | Where-Object { $_.valid -and -not $_.offTrack -and $_.skip -ne 'off' -and $_.sectors })
    $okX = $rX.exit -eq 0
    if ($null -ne $mX.optimal) {
      $minS = @(0..(@($mX.sectorAt).Count - 1) | ForEach-Object { $k = $_; [double](($pX | ForEach-Object { [math]::Round([double]$_.sectors[$k], 3, 'AwayFromZero') } | Measure-Object -Minimum).Minimum) })
      $okX = $okX -and $pX.Count -gt 0 -and (Near $mX.optimal (($minS | Measure-Object -Sum).Sum) 0.0006) -and ([double]$mX.best.time - [double]$mX.optimal) -lt 1.5 -and ([double]$mX.optimal -le [double]$mX.best.time + 0.0006)
    } else { $okX = $okX -and $null -eq $mX.bestSectors }
    Note ("{0}: {1} counted laps, {2} clean; best {3}; optimal {4}" -f $e.n.Substring($e.n.Length - 23), @($mX.laps | Where-Object { $_.valid }).Count, $pX.Count, (F3 $mX.best.time), $(if ($null -ne $mX.optimal) { F3 $mX.optimal } else { 'none' }))
    Check ("{0}: the optimal is none, or it is the best sectors of the {1} clean counted laps joined and not more than 1.5 s under the best lap" -f $e.n.Substring($e.n.Length - 23), $pX.Count) $okX
  }

  # (4 to 6, the Session Review PAGE, went with D2: v2\sessionreview.html / .js / .css are deleted. The data it showed, /analysis/session
  #  (sessionreview.cs), stays and is checked above; the Workbench's SPLITS tab draws it now, tests\workbench-test.ps1 and review-more-test.ps1.)

  Section '7. nothing on screen changed'
  Check 'dash\irdash.exe was not replaced by this test' ((Get-Item -LiteralPath $shipped).LastWriteTimeUtc.Ticks -eq $shippedStamp)
}
finally {
  Cdp-Close
  if ($script:job) { try { Invoke-WebRequest -UseBasicParsing "http://localhost:8742/stop" -TimeoutSec 3 | Out-Null } catch { }; try { Stop-Job $script:job -ErrorAction SilentlyContinue; Remove-Job $script:job -Force -ErrorAction SilentlyContinue } catch { } }
  if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
  Assert-RigFree -Where 'done'
}

Write-Host "`nsession-review-test: $pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
