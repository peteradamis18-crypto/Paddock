# timefmt-test.ps1 (1000x F1) - offline: the ONE timing formatter, in JavaScript and in C#, and a lint against any other.
#   a. the cases below run through the real dash\www\app\lib\format.js (Fmt) in headless Chrome (a file:// page, --dump-dom)
#   b. the same cases run through dash\src\timefmt.cs (TimeFmt) in a tiny exe built with Windows' csc (tests\timefmt-main.cs)
#      -> both must give the expected text, so the top screen, the deck pages and irdash's own text always agree
#   c. a grep lint: no hand-rolled time formatting (minutes by /60 or %60, zero padding, a sign glued to toFixed, "+0.00;-0.00",
#      TimeSpan text) in dash\www\app, dash\www\v2, dash\src or src outside format.js / timefmt.cs, except the allowlist below
#      (each line has its reason); every v2 page whose scripts call Fmt loads format.js first; timefmt.cs is in dash\build.ps1
# Nothing touches the rig: no irdash, no window (Chrome runs headless on a file).
#   powershell -ExecutionPolicy Bypass -File tests\timefmt-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($n) { Assert-RigFree -Where $n; $n }
function ok($what, $cond, $detail = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" + $(if ($detail) { "  [$detail]" } else { '' }) } }
$MINUS = [string][char]0x2212; $NONE = [string][char]0x2013
$utf8 = New-Object Text.UTF8Encoding($false)
'timefmt test'

# ---------------- the cases: function, input ("null" / "NaN" = no number), expected ({-} is the real minus U+2212, {none} the en dash) ----------------
$cases = @(
  # lap: m:ss.mmm, always with minutes, rounding CARRIES into the minute
  @('lap', '0', '{none}'), @('lap', '59.9996', '1:00.000'), @('lap', '60', '1:00.000'), @('lap', '119.9996', '2:00.000'),
  @('lap', '95.123456', '1:35.123'), @('lap', '93.832', '1:33.832'), @('lap', '59.5', '0:59.500'), @('lap', '125.04', '2:05.040'),
  @('lap', '3599.9996', '60:00.000'), @('lap', 'null', '{none}'), @('lap', 'NaN', '{none}'), @('lap', '-1', '{none}'),
  # time: a lap or sector; under a minute without the 0:
  @('time', '59.9996', '1:00.000'), @('time', '119.9996', '2:00.000'), @('time', '95.123456', '1:35.123'), @('time', '23.4123', '23.412'),
  @('time', '9.9996', '10.000'), @('time', '60', '1:00.000'), @('time', '0', '{none}'), @('time', '-1', '{none}'), @('time', 'null', '{none}'), @('time', 'NaN', '{none}'),
  # gap: always signed, thousandths, the real minus, never -0.000
  @('gap', '0', '0.000'), @('gap', '-0.0001', '0.000'), @('gap', '0.0004', '0.000'), @('gap', '0.0005', '+0.001'), @('gap', '0.873', '+0.873'),
  @('gap', '-0.342', '{-}0.342'), @('gap', '-0.3424', '{-}0.342'), @('gap', '1.9996', '+2.000'), @('gap', '-59.9996', '{-}60.000'),
  @('gap', '75.5', '+75.500'), @('gap', '-1', '{-}1.000'), @('gap', 'null', '{none}'), @('gap', 'NaN', '{none}'), @('gap', '-Infinity', '{none}'),
  # delta: as gap, a minute or more with minutes (and the carry)
  @('delta', '0.123', '+0.123'), @('delta', '-0.123', '{-}0.123'), @('delta', '-0.0001', '0.000'), @('delta', '0', '0.000'),
  @('delta', '-62.5', '{-}1:02.500'), @('delta', '59.9996', '+1:00.000'), @('delta', 'null', '{none}'),
  # laps down
  @('lapsDown', '1', '+1L'), @('lapsDown', '2.7', '+2L'), @('lapsDown', '0.5', '{none}'), @('lapsDown', 'null', '{none}'),
  # the running lap clock: tenths, CUT (never rounded up)
  @('lapClock', '8.75', '8.7'), @('lapClock', '72.49', '1:12.4'), @('lapClock', '59.99', '59.9'), @('lapClock', '60', '1:00.0'),
  @('lapClock', '0', '0.0'), @('lapClock', '605.05', '10:05.0'), @('lapClock', '-1', '{none}'), @('lapClock', 'NaN', '{none}'),
  # whole-second clocks, cut
  @('clock', '0', '0:00'), @('clock', '59.9996', '0:59'), @('clock', '543', '9:03'), @('clock', '3600', '1:00:00'), @('clock', '3753.9', '1:02:33'),
  @('clock', '-1', '{none}'), @('clock', 'null', '{none}'),
  @('hms', '754.9', '0:12:34'), @('hms', '3600', '1:00:00'), @('hms', '3753', '1:02:33'), @('hms', '86400', '24:00:00'), @('hms', '-1', '{none}'),
  # a race's total time
  @('total', '2832.345', '47:12.345'), @('total', '3723.4567', '1:02:03.457'), @('total', '3599.9996', '1:00:00.000'), @('total', '0', '{none}')
)
$want = @($cases | ForEach-Object { $_[2].Replace('{-}', $MINUS).Replace('{none}', $NONE) })
$tmp = Join-Path $env:TEMP ('timefmt-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
function Compare-Side($side, $got) {
  $bad = @()
  for ($i = 0; $i -lt $cases.Count; $i++) {
    $g = if ($i -lt $got.Count) { [string]$got[$i] } else { '<missing>' }
    if ($g -cne $want[$i]) { $bad += ($cases[$i][0] + '(' + $cases[$i][1] + ') = "' + $g + '", want "' + $want[$i] + '"') }
  }
  ok "$side gives the expected text for all $($cases.Count) cases" ($bad.Count -eq 0) ($bad -join ' | ')
  # the carry cases, written out so the report shows them
  foreach ($c in @(@('lap', '59.9996'), @('lap', '119.9996'), @('gap', '-0.0001'), @('total', '3599.9996'))) {
    $i = -1; for ($k = 0; $k -lt $cases.Count; $k++) { if ($cases[$k][0] -eq $c[0] -and $cases[$k][1] -eq $c[1]) { $i = $k; break } }
    ok "$side carry: $($c[0])($($c[1])) = $($want[$i])" ($i -ge 0 -and $i -lt $got.Count -and [string]$got[$i] -ceq $want[$i]) $(if ($i -lt $got.Count) { [string]$got[$i] })
  }
}

try {
  # ---------------- a. JavaScript: the real format.js in headless Chrome ----------------
  Section 'a. format.js (Fmt) in headless Chrome'
  $chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $chrome) { ok 'Chrome is installed' $false }
  else {
    $js = Join-Path $root 'dash\www\app\lib\format.js'
    $pairs = ($cases | ForEach-Object { '["' + $_[0] + '","' + $_[1] + '"]' }) -join ','
    $page = '<meta charset="utf-8"><pre id="out"></pre><script src="' + ('file:///' + ($js -replace '\\', '/')) + '"></script><script>' +
      'var C=[' + $pairs + '],R=[];try{C.forEach(function(c){var v=c[1]==="null"?null:Number(c[1]);R.push(String(window.Fmt[c[0]](v)))})}catch(e){R.push("error "+e.message)}' +
      'document.getElementById("out").textContent=JSON.stringify(R);</script>'
    [IO.File]::WriteAllText("$tmp\t.html", $page, $utf8)
    Start-Process -FilePath $chrome -ArgumentList @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$tmp\prof", '--allow-file-access-from-files', '--virtual-time-budget=5000', '--dump-dom', ('file:///' + ("$tmp\t.html" -replace '\\', '/'))) -NoNewWindow -RedirectStandardOutput "$tmp\out.txt" -Wait
    $dom = [IO.File]::ReadAllText("$tmp\out.txt", [Text.Encoding]::UTF8)
    $m = [regex]::Match($dom, '(?s)<pre id="out">(.*?)</pre>')
    $jsOut = @()
    if ($m.Success -and $m.Groups[1].Value.Length -gt 0) { $arr = ConvertFrom-Json ([Net.WebUtility]::HtmlDecode($m.Groups[1].Value)); $jsOut = @($arr | ForEach-Object { [string]$_ }) }   # PS 5.1 hands a JSON array over as one object: enumerate it
    ok 'the page ran format.js and answered every case' ($jsOut.Count -eq $cases.Count) ("got $($jsOut.Count) of $($cases.Count)")
    Compare-Side 'JS Fmt' $jsOut
  }

  # ---------------- b. C#: timefmt.cs on its own in a tiny exe ----------------
  Section 'b. timefmt.cs (TimeFmt) compiled with csc'
  $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  $exe = Join-Path $tmp 'timefmt-main.exe'
  $cout = & $csc /nologo /target:exe "/out:$exe" /r:System.dll (Join-Path $root 'dash\src\timefmt.cs') (Join-Path $PSScriptRoot 'timefmt-main.cs') 2>&1 | Out-String
  ok 'timefmt.cs compiles on its own (C# 5, Windows csc, no other irdash file)' (Test-Path $exe) $cout
  if (Test-Path $exe) {
    [IO.File]::WriteAllText("$tmp\cases.txt", (($cases | ForEach-Object { $_[0] + "`t" + $_[1] }) -join "`n"), $utf8)
    & $exe "$tmp\cases.txt" "$tmp\cs-out.txt" | Out-Null
    $csOut = @(); if (Test-Path "$tmp\cs-out.txt") { $csOut = @([IO.File]::ReadAllText("$tmp\cs-out.txt", [Text.Encoding]::UTF8) -split "`n" | Select-Object -First $cases.Count) }
    ok 'the exe answered every case' ($csOut.Count -eq $cases.Count) ("got $($csOut.Count) of $($cases.Count)")
    Compare-Side 'C# TimeFmt' $csOut
    if ($jsOut) { $diff = @(); for ($i = 0; $i -lt $cases.Count; $i++) { if ([string]$jsOut[$i] -cne [string]$csOut[$i]) { $diff += ($cases[$i][0] + '(' + $cases[$i][1] + ') JS "' + $jsOut[$i] + '" C# "' + $csOut[$i] + '"') } }
      ok 'JS and C# agree on every case, character for character' ($diff.Count -eq 0) ($diff -join ' | ') }
  }

  # ---------------- c. the lint: no other place formats a time by hand ----------------
  Section 'c. lint: hand-rolled time formatting'
  $jsRules = @(
    @{ n = 'minutes by /60'; r = '/\s*60(\.0)?\b(?![\d.])' },
    @{ n = 'seconds by %60'; r = '%\s*60\b' },
    @{ n = 'hours by /3600'; r = '/\s*3600\b' },
    @{ n = 'zero padding (x < 10 ? ''0'')'; r = '<\s*10\s*\?\s*[''"]0[''"]' },
    @{ n = 'padStart(2, ''0'')'; r = 'padStart\(\s*2\s*,\s*[''"]0[''"]\s*\)' },
    @{ n = 'a sign glued to toFixed'; r = ('[''"](\+|' + $MINUS + '|\\u2212)[''"][^;]{0,80}\.toFixed\(') }
  )
  $csRules = @(
    @{ n = 'minutes by /60'; r = '/\s*60(\.0)?\b(?![\d.])' },
    @{ n = 'seconds by %60'; r = '%\s*60\b' },
    @{ n = 'hours by /3600'; r = '/\s*3600(\.0)?\b' },
    @{ n = 'padded seconds ToString("00...")'; r = 'ToString\("00(\.0+)?"' },
    @{ n = 'zero padding (x < 10 ? "0")'; r = '<\s*10\s*\?\s*"0"' },
    @{ n = 'signed custom format "+0.00;-0.00"'; r = '"\+0(\.0+)?;-0(\.0+)?"' },
    @{ n = 'TimeSpan written as text'; r = 'TimeSpan\.From\w+\([^;]*\)\.ToString\(' }
  )
  # the lint must catch the formatters this card removed (taken from the old code)
  $oldJs = @("const m = Math.floor(t / 60), s = t - m * 60; return m + ':' + (s < 10 ? '0' : '') + s.toFixed(3);",
    ("return (d >= 0 ? '+' : '" + $MINUS + "') + Math.abs(d).toFixed(digits == null ? 2 : digits);"),
    "'On ' + Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0')")
  $oldCs = @('int m = (int)(s / 60); double r = s - m * 60;', 'return m.ToString(Inv) + ":" + r.ToString("00.000", Inv);',
    'r.Delta.ToString("+0.00;-0.00", System.Globalization.CultureInfo.InvariantCulture)', 'return (m > 0 ? m + ":" + (s < 10 ? "0" : "") : "")')
  $missed = @($oldJs | Where-Object { $l = $_; -not ($jsRules | Where-Object { $l -match $_.r }) }) + @($oldCs | Where-Object { $l = $_; -not ($csRules | Where-Object { $l -match $_.r }) })
  ok 'the lint flags every old hand-rolled formatter (3 JS, 4 C# lines from before this card)' ($missed.Count -eq 0) ($missed -join ' | ')
  # file (forward slashes, from the repo root), a regex the LINE must match, and why it is not a timing figure
  $allow = @(
    @{ f = 'dash/www/app/lib/clock.js'; m = 'rotate\('; why = 'the analogue clock face: an angle (TAU / 60), not a time as text' },
    @{ f = 'dash/www/app/lib/clock.js'; m = 'm = now\.getMinutes\(\) \+ s / 60'; why = 'the analogue clock face: where the hands point, not a time as text' },
    @{ f = 'dash/www/v2/rawdata.js'; m = 'n\(d\.longG,'; why = 'acceleration in g with its sign, not a time' },
    @{ f = 'dash/www/v2/sessionreview.js'; m = 'const mins = Math\.round\(\(M\.seconds'; why = 'whole minutes on track for the "17 min on track" label, not a timing figure' },
    @{ f = 'dash/src/officialcore.cs'; m = 'p\.Minutes\[i\]\.ToString\("00"'; why = 'minutes past the hour in a race schedule ("every hour at :15"), not a time of a lap' },
    @{ f = 'dash/src/rawdata.cs'; m = '/ 3600\.0 \* dt'; why = 'mph times hours = miles (distance), not a time as text' },
    @{ f = 'dash/www/app/lib/map.js'; m = 'toString\(16\)\.padStart'; why = 'a colour as hex (#rrggbb), not a time' },
    @{ f = 'dash/www/app/pages/home.js'; m = '^const pad = '; why = 'the wall clock (18:15, local time of day from a Date), not a lap or a gap' },
    @{ f = 'dash/www/v2/debrief-v4.js'; m = 'function clock\(ms\)'; why = 'the wall clock of the race start (a Date), not a lap or a gap' },
    @{ f = 'dash/www/v2/home.js'; m = 'const eta = '; why = 'a countdown in words ("in 12 min", "in 1 h 05"), cut to whole minutes; not a timing figure' },
    @{ f = 'dash/www/v2/sessions.js'; m = '\(secs / 3600\)\.toFixed\(1\)'; why = 'hours driven this week as a decimal (3.4 h), not a clock' },
    @{ f = 'dash/www/v2/workbench.js'; m = 'Math\.floor\(\(s\.h - 30\) / 60\)'; why = 'rows that fit at 60 px each: pixels, not seconds' },
    @{ f = 'dash/www/v2/player.js'; m = '\(db \+ 60\) \* 100 / 60'; why = 'the microphone level: decibels to a percentage, not a time' },
    @{ f = 'dash/src/doctor.cs'; m = 'static string Fmt\(double s\)'; why = 'a wait in words ("1 min 5 s"), rounded to whole seconds first (no 60 s carry bug)' },
    @{ f = 'dash/src/deepdive.cs'; m = '"minutes\\":'; why = 'a JSON number of minutes, not text' },
    @{ f = 'dash/src/home.cs'; m = '"mins\\":'; why = 'a JSON number of minutes, not text' },
    @{ f = 'dash/src/irdash.cs'; m = '"todayMin\\":|\{\\"hours\\":'; why = 'JSON numbers of hours and minutes, not text' },
    @{ f = 'dash/src/library.cs'; m = '"min\\":'; why = 'a JSON number of minutes, not text' },
    @{ f = 'dash/src/recorder.cs'; m = '"min\\":'; why = 'a JSON number of minutes, not text' },
    @{ f = 'dash/src/data.cs'; m = '"(hours|lastHours|hoursCar)\\":'; why = 'JSON numbers of hours, not text' },
    @{ f = 'dash/src/bench.cs'; m = '"hours\\":'; why = 'a JSON number of hours, not text' },
    @{ f = 'dash/src/replay.cs'; m = 'FramesEnd / 60\.0'; why = 'replay frames to seconds (the tape runs at 60 frames a second), a number not text' },
    @{ f = 'dash/src/highlights.cs'; m = '"c" \+ i\.ToString\("00"'; why = 'a file name (c00.mp4), not a time' }
  )
  $files = @()
  $files += Get-ChildItem (Join-Path $root 'dash\www\app') -Recurse -Include *.js, *.html
  $files += Get-ChildItem (Join-Path $root 'dash\www\v2') -Include *.js, *.html -Recurse
  $files += Get-ChildItem (Join-Path $root 'dash\src') -Filter *.cs
  $files += Get-ChildItem (Join-Path $root 'src') -Filter *.cs
  $hits = @(); $used = @{}
  foreach ($fi in $files) {
    $rel = $fi.FullName.Substring($root.Length + 1).Replace('\', '/')
    if ($rel -eq 'dash/www/app/lib/format.js' -or $rel -eq 'dash/src/timefmt.cs') { continue }
    $rules = if ($fi.Extension -eq '.cs') { $csRules } else { $jsRules }
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($fi.FullName, [Text.Encoding]::UTF8)) {
      $n++
      $t = $line.Trim()
      if ($t.StartsWith('//') -or $t.StartsWith('*') -or $t.StartsWith('/*') -or $t.StartsWith('#') -or $t.StartsWith('<!--')) { continue }
      $code = [regex]::Replace($line, '\s//\s.*$', '')          # a trailing "// why" comment is not code
      foreach ($rule in $rules) {
        if ($code -notmatch $rule.r) { continue }
        $ok = $false
        foreach ($a in $allow) { if ($a.f -eq $rel -and $code -match $a.m) { $ok = $true; $used[$a.f + '|' + $a.m] = 1; break } }
        if (-not $ok) { $hits += ($rel + ':' + $n + ' ' + $rule.n + ': ' + $t.Substring(0, [Math]::Min(140, $t.Length))) }
      }
    }
  }
  ok "no hand-rolled time formatting outside format.js / timefmt.cs ($($files.Count) files, $($allow.Count) allowed lines with reasons)" ($hits.Count -eq 0) ($hits -join ' || ')
  $stale = @($allow | Where-Object { -not $used.ContainsKey($_.f + '|' + $_.m) } | ForEach-Object { $_.f + ' /' + $_.m + '/' })
  ok 'every allowlist line still matches something (no stale exemptions)' ($stale.Count -eq 0) ($stale -join ' | ')

  # every v2 page whose own scripts call Fmt loads ../app/lib/format.js before them
  $v2 = Join-Path $root 'dash\www\v2'; $miss = @()
  foreach ($h in Get-ChildItem $v2 -Filter *.html) {
    $html = [IO.File]::ReadAllText($h.FullName)
    $srcs = @([regex]::Matches($html, '<script src="([^"?]+)') | ForEach-Object { $_.Groups[1].Value })
    $fmtAt = [array]::IndexOf($srcs, '../app/lib/format.js')
    for ($i = 0; $i -lt $srcs.Count; $i++) {
      $p = Join-Path $v2 ($srcs[$i] -replace '/', '\')
      if (-not (Test-Path $p) -or $srcs[$i] -like '*format.js') { continue }
      if ((Get-Content $p -Raw) -match '\bFmt\.' -and ($fmtAt -lt 0 -or $fmtAt -gt $i)) { $miss += ($h.Name + ' -> ' + $srcs[$i]) }
    }
  }
  ok 'every v2 page that calls Fmt loads ../app/lib/format.js first' ($miss.Count -eq 0) ($miss -join ' | ')

  $build = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
  ok 'timefmt.cs is in dash\build.ps1''s $src list' ($build -match '\$src \+= @\("\$d\\src\\timefmt\.cs"\)')
  $tf = [IO.File]::ReadAllText((Join-Path $root 'dash\src\timefmt.cs'))
  ok 'timefmt.cs stays C# 5 (no $", ?., nameof, out var, =>)' (-not ($tf -match '\$"|\?\.[A-Za-z]|nameof\(|out var |=>'))
}
finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }

"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
