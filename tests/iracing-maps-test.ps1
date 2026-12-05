# iracing-maps-test.ps1 - are iRacing's drawings (tools\extract-iracing-maps.ps1) the right shape AND do cars land in the right
# place on them? Compares each drawing, point by point at the same lap percentage, with the map built from Peter's own
# telemetry (dash\maps). Offline: reads files, touches nothing, safe while he races.
#   powershell -ExecutionPolicy Bypass -File tests\iracing-maps-test.ps1
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Check($what, $ok, $detail = '') { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what"; if ($detail) { "        $detail" } } }
Add-Type -AssemblyName System.Web.Extensions
$ser = New-Object Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = 50000000
$dir = Join-Path $root 'data\iracing-maps'
# a builder's worktree has no data\ (git-ignored): read the drawings from the main checkout instead
if (-not (Test-Path $dir)) { $alt = 'C:\Users\peter\iRacingDeck\data\iracing-maps'; if (Test-Path $alt) { $dir = $alt } }
Add-Type -TypeDefinition @'
using System;
public static class MapFit {
  // similarity fit (move + turn + scale) of the drawing q onto the telemetry map p, q read from a start shift (0..1 of the lap).
  // y of the drawing runs down the page, so it is flipped. Returns rms, worst, scale.
  public static double[] Fit(double[] p, double[] q, double shift) {
    int np = p.Length / 2, nq = q.Length / 2, n = Math.Min(np, nq), off = (int)Math.Round(shift * nq);
    double[] u = new double[n * 2];
    double mx = 0, my = 0, wx = 0, wy = 0;
    for (int i = 0; i < n; i++) {
      int j = (i + off) % nq;
      u[2*i] = q[2*j]; u[2*i+1] = -q[2*j+1];
      mx += p[2*i]; my += p[2*i+1]; wx += u[2*i]; wy += u[2*i+1];
    }
    mx /= n; my /= n; wx /= n; wy /= n;
    double re = 0, im = 0, den = 0;
    for (int i = 0; i < n; i++) {
      double zx = p[2*i] - mx, zy = p[2*i+1] - my, ux = u[2*i] - wx, uy = u[2*i+1] - wy;
      re += ux * zx + uy * zy; im += ux * zy - uy * zx; den += ux * ux + uy * uy;
    }
    re /= den; im /= den;
    double err = 0, worst = 0;
    for (int i = 0; i < n; i++) {
      double ux = u[2*i] - wx, uy = u[2*i+1] - wy;
      double dx = re * ux - im * uy - (p[2*i] - mx), dy = im * ux + re * uy - (p[2*i+1] - my);
      double d = dx * dx + dy * dy; err += d; if (d > worst) worst = d;
    }
    return new double[] { Math.Sqrt(err / n), Math.Sqrt(worst), Math.Sqrt(re * re + im * im) };
  }
}
'@
$files = @(Get-ChildItem $dir -Filter *.json -ErrorAction SilentlyContinue)
Check "iRacing drawings on disk: $($files.Count)" ($files.Count -ge 100)
Check 'Laguna Seca (586) is there' (Test-Path (Join-Path $dir '586.json'))
Check 'the drawings are kept out of the public repo (/data/ is ignored)' ((Get-Content (Join-Path $root '.gitignore')) -contains '/data/')
foreach ($f in (Get-ChildItem (Join-Path $root 'dash\maps') -Filter 't*.json' | Where-Object { $_.Name -notmatch '\.gps\.' })) {
  $id = [regex]::Match($f.Name, '^t(\d+)-').Groups[1].Value; $shape = Join-Path $dir "$id.json"
  if (-not (Test-Path $shape)) { "  info  $($f.Name): no drawing"; continue }
  $a = $ser.DeserializeObject([IO.File]::ReadAllText($f.FullName)); $b = $ser.DeserializeObject([IO.File]::ReadAllText($shape))
  if ($a['source'] -eq 'iracing') { "  info  $($f.Name): already the drawing, nothing to compare"; continue }
  $p = $a['pts']; $q = $b['pts']
  # fit at every start shift (0.5 % steps over the whole lap): the drawing's zero may not be iRacing's lap-percent zero
  $pa = New-Object 'double[]' ($p.Count * 2); $qa = New-Object 'double[]' ($q.Count * 2)
  for ($i = 0; $i -lt $p.Count; $i++) { $pa[2*$i] = [double]$p[$i][0]; $pa[2*$i+1] = [double]$p[$i][1] }
  for ($i = 0; $i -lt $q.Count; $i++) { $qa[2*$i] = [double]$q[$i][0]; $qa[2*$i+1] = [double]$q[$i][1] }
  $best = $null; $bk = 0
  for ($k = 0; $k -lt 200; $k++) {
    $r = [MapFit]::Fit($pa, $qa, $k / 200.0)
    if ($null -eq $best -or $r[0] -lt $best[0]) { $best = $r; $bk = $k }
  }
  $rms = $best[0]; $worst = $best[1]; $scale = $best[2]; $off = $bk * 0.5
  Check ("{0}: typical miss {1:n0} m, worst {2:n0} m, scale {3:n2}, start offset {4:n1} %" -f $f.BaseName, $rms, $worst, $scale, $off) ($rms -lt 40) 'the drawing and the real laps do not line up'
  if ($off -gt 1 -and $off -lt 99) { "  info  $($f.BaseName): the drawing's zero is $off % from iRacing's lap-percent zero" }
}
$src = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
Check 'a track with no map file gets iRacing''s drawing first' ($src -match 'json = FromIracing\(key, name\) \?\? FromLibrary\(key, name, true\)')
Check 'clean laps still replace the drawing (builder only keeps source ibt)' ($src -match 'have\.Contains\("\\"source\\":\\"ibt\\""\)')
# (D2 2026-12-03: the wind-arrow check went with the old HOME, v2\ui.js; no page draws a wind arrow now)
Check 'no top-screen page draws a wind arrow (the old HOME''s went with v2\ui.js, D2)' (-not (Test-Path (Join-Path $root 'dash\www\v2\ui.js')) -and -not (((Get-ChildItem (Join-Path $root 'dash\www') -Recurse -Include *.js | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join ' ') -match 'windArrow|wind-arrow'))
# 2026-12-04 lead (pass 10): the Charlotte Roval AI race had no map. The app's map.js asked /trackmap without the track's name and the
# server's Json.Str threw on the null inside the drawing writer, so every track without a telemetry map had no map since D2.
$mapJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\lib\map.js'))
$raceJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\race.js'))
Check 'Json.Str takes a null (a /trackmap with no name must not throw)' ($src -match 'public static string Str\(string s\)\s*\{\s*if \(s == null\) s = "";')
Check 'the app''s map.js sends the track name with /trackmap when it has one' ($mapJs -match "\(st\.name \? '&name=' \+ encodeURIComponent\(st\.name\) : ''\)" -and $mapJs -match "name: o\.name \|\| ''")
Check 'the race page hands the map the track''s display name' ($raceJs -match "name: wi\.TrackDisplayName \|\| wi\.TrackName \|\| ''")
"$pass passed, $fail failed."
if ($fail -gt 0) { exit 1 }
