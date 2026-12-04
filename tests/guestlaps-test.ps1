# guestlaps-test.ps1 (F2, 2026-12-03) - Friends mode's laps are recorded by irdash from its own lap feed (dash\src\guestlaps.cs), not by
# the top screen's frame, so a lap that ends while the frame reloads is kept (findings-next I12, audit item 18).
#   1-5  guestlaps.cs compiled with fuel.cs + lapstore.cs + ibtfile.cs and tests\guestlaps-main.cs: made-up frames, the clean-lap rules
#   6    the wiring (source): the SDK reader feeds it, Guest records from it off the reader thread, /guest says lapsFeed and keeps the last lap,
#        /api/guest/lap no longer records (an older frame would count each lap twice), build.ps1 compiles it
# OFFLINE: no irdash, no rig, no window, no file read but the sources. Safe while Peter races.
#   powershell -ExecutionPolicy Bypass -File tests\guestlaps-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP "guestlaps-test-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
$pass = 0; $fail = 0
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }
try {
  'Section 0. build'
  $out = & $csc /nologo /target:exe "/out:$tmp\guestlaps-main.exe" /r:System.dll /r:System.Core.dll `
    (Join-Path $root 'dash\src\guestlaps.cs') (Join-Path $root 'dash\src\fuel.cs') (Join-Path $root 'dash\src\lapstore.cs') (Join-Path $root 'dash\src\ibtfile.cs') (Join-Path $PSScriptRoot 'guestlaps-main.cs') 2>&1
  Check 'guestlaps.cs compiles on its own with the lap judge (C# 5, Windows csc)' ((Test-Path "$tmp\guestlaps-main.exe") -and -not ($out | Where-Object { $_ -match 'error' }))
  if (Test-Path "$tmp\guestlaps-main.exe") {
    Assert-RigFree -Where 'guest lap rules'
    $p = New-Object Diagnostics.ProcessStartInfo "$tmp\guestlaps-main.exe"
    $p.UseShellExecute = $false; $p.RedirectStandardOutput = $true; $p.CreateNoWindow = $true
    $pr = [Diagnostics.Process]::Start($p); try { $pr.PriorityClass = 'BelowNormal'; $pr.ProcessorAffinity = [IntPtr]3 } catch { }
    $lines = $pr.StandardOutput.ReadToEnd() -split "`r?`n"; $pr.WaitForExit()
    foreach ($l in $lines) {
      if ($l -match '^\s+ok\s') { $script:pass++; $l } elseif ($l -match '^\s+FAIL\s') { $script:fail++; $l } elseif ($l -match '\S' -and $l -notmatch 'passed, .* failed') { $l }
    }
    Check 'the test main ran to the end' (($lines | Where-Object { $_ -match 'passed, .* failed' }).Count -eq 1)
  } else { $out }

  'Section 6. the wiring'
  $src = { param($n) [IO.File]::ReadAllText((Join-Path $root $n), [Text.Encoding]::UTF8) }
  $g = [regex]::Replace((& $src 'dash\src\guestlaps.cs'), '(?m)//.*$', ''); $sdk = & $src 'dash\src\sdkreader.cs'; $ir = & $src 'dash\src\irdash.cs'; $b = & $src 'dash\build.ps1'; $gj = & $src 'dash\www\v2\guest.js'
  Check 'guestlaps.cs is pure and C# 5 (no File, Thread, DateTime.Now, Sdk; no $", ?., nameof, out var)' ($g -cnotmatch 'File\.|Thread\.|DateTime\.Now|Sdk\.' -and $g -notmatch '(^|[\s(=,+])\$"|\?\.[A-Za-z]|nameof\(|out var ')
  Check 'build.ps1 compiles guestlaps.cs' ($b -match 'src\\guestlaps\.cs')
  Check 'the SDK reader gives every frame to the guest lap feed and resets it when the sim goes' ($sdk -match 'double gl = GuestLaps\.Live\.Feed\(s\); if \(gl > 0\) Guest\.FromFeed\(gl\);' -and $sdk -match 'GuestLaps\.Live\.Reset\(\);')
  Check 'Guest records a feed lap off the reader thread and tells the screens at once (state part guest)' ($ir -match '(?s)public static void FromFeed\(double t\).{0,300}ThreadPool\.QueueUserWorkItem.{0,300}if \(Lap\(t\)\).{0,200}StateBuilder\.Changed\("guest"\)')
  Check 'only an active guest gets a lap on the board (Lap answers false otherwise)' ($ir -match 'if \(Sv\(st, "active"\) != "1"\) return false;')
  Check '/api/guest/lap no longer records (a frame from before F2 still calls it; the feed already has the lap)' ($ir -match '(?s)path == "/api/guest/lap"\)\s*\{(?:(?!Guest\.Lap).){0,500}Send\(s, 204')
  Check '/guest says lapsFeed and keeps the last recorded lap (lastLap), so a reloaded frame has it' ($ir -match '\\"lapsFeed\\":true,\\"lastLap\\":" \+ lastLapJson' -and $ir -match 'lastLapJson = "\{" \+ common \+ "\}";')
  Check 'the frame sends a lap only to an irdash without the feed (no lapsFeed: the old way until the deploy)' ($gj -match "if \(!this\.g\.lapsFeed && this\.g\.active && lap\.clean")
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
''
"$pass passed, $fail failed."
if ($fail -gt 0) { exit 1 }
