# racelive-test.ps1 (1000x R1, docs\rework\1000x\PLAN.md section 3) - the race part's timing keys (dash\src\racelive.cs, the live view in
# dash\src\field.cs, statebuilder.cs RacePart) on Peter's REAL race of 14 Nov 21:27 (Road Atlanta, 19 GR86s).
# OFFLINE: a throw-away exe built from dash\src (the build.ps1 list) + tests\racelive-main.cs. No port, no SDK, no iRacing, no live irdash.
# The feed: every car from irdash's field log of that night (tests\fixtures\f20261114-212650-2.json), interpolated between its logged
# crossings; his lap clock and session-best delta from the .ibt when it is on this PC; the session YAML tests\fixtures\race-14nov-sessioninfo.yaml.
# Checks: board gap/int within 3 ms of the log (with F2Time, and without = field.cs's line crossings), the board's shape, fastest, grid,
# gained, rejoin, the relative's rows / lap relationship / gaps next to a lapped car, a stale F2Time never moves the relative, sectors
# against SplitTimeInfo, practice and qualifying null-safety, the race part under 8 KB for 24 cars.
#   powershell -ExecutionPolicy Bypass -File tests\racelive-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { $me = [Diagnostics.Process]::GetCurrentProcess(); $me.PriorityClass = 'BelowNormal'; $me.ProcessorAffinity = [IntPtr]3 } catch { }
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok   $what" } else { $script:fail++; "  FAIL $what $why" } }
$tmp = Join-Path $env:TEMP ('racelive-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
$fx = Join-Path $root 'tests\fixtures'
$log = Join-Path $fx 'f20261114-212650-2.json'; $yaml = Join-Path $fx 'race-14nov-sessioninfo.yaml'
$ibt = 'C:\Users\peter\OneDrive\Documents\iRacing\telemetry\toyotagr86_roadatlanta full 2026-11-14 21-27-47.ibt'

'1000x R1 race live (offline)'
try {
  Assert-RigFree -Where '0. compile'
  'Section 0. the harness and the source'
  $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  $b = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
  $srcs = @([regex]::Matches($b, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) })
  $srcs += @([regex]::Matches($b, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) })
  $srcs += (Join-Path $PSScriptRoot 'racelive-main.cs')
  $exe = Join-Path $tmp 'racelive.exe'
  $cout = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.RaceLiveMain "/out:$exe" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll @srcs 2>&1 | Out-String
  ok "the harness (dash\src + tests\racelive-main.cs, $($srcs.Count) files) compiles" (Test-Path $exe) ($cout -split "`n" | Select-String 'error' | Select-Object -First 5 | Out-String)
  ok 'racelive.cs is in the build list' ($b -match '"\$d\\src\\racelive\.cs"')
  $rl = [IO.File]::ReadAllText((Join-Path $root 'dash\src\racelive.cs'))
  $sb = [IO.File]::ReadAllText((Join-Path $root 'dash\src\statebuilder.cs'))
  $sdk = [IO.File]::ReadAllText((Join-Path $root 'dash\src\sdkreader.cs'))
  ok 'racelive.cs stays C# 5 (no $", ?., nameof, out var) and writes JSON by hand (Json_.S, no serializer)' (-not ($rl -match '(^|[\s(=,+])\$"|\?\.[A-Za-z]|nameof\(|out var |JavaScriptSerializer'))
  ok 'the relative never reads CarIdxF2Time (only the board''s RaceGap does)' ($rl -match '(?s)static double RaceGap.*CarIdxF2Time.*static void Relative' -and -not ($rl -match '(?s)static void Relative.*CarIdxF2Time'))
  ok 'the SDK reader feeds RaceLive every frame, after the session parse and the fuel tracker' ($sdk -match '(?s)ParseSession\(f\);\s*FeedFuel\(f\);\s*try \{ RaceLive\.Feed\(f, Session\);')
  ok 'RacePart appends RaceLive''s keys and fills pit.rejoin from it' ($sb -match 'live = RaceLive\.Json\(f, s, me, lossS, out rejoin\)' -and $sb -match '"rejoin\\":"\)\.Append\(rejoin\)')
  ok 'board lap times come from field.cs''s live view first (the one source of lap times)' ($rl -match 'RaceField\.LiveView' -and $rl -match 'fl != null && fl\.Last > 0 \? fl\.Last')
  ok 'the fixtures are here (field log, session YAML)' ((Test-Path $log) -and (Test-Path $yaml))

  if ((Test-Path $exe) -and (Test-Path $log)) {
    Assert-RigFree -Where '1-5. run'
    $ibtArg = if (Test-Path $ibt) { $ibt } else { '-' }
    $p = New-Object Diagnostics.ProcessStartInfo $exe
    $p.Arguments = "`"$log`" `"$yaml`" `"$ibtArg`" `"$tmp`""; $p.UseShellExecute = $false; $p.RedirectStandardOutput = $true; $p.CreateNoWindow = $true
    $pr = [Diagnostics.Process]::Start($p); try { $pr.PriorityClass = 'BelowNormal'; $pr.ProcessorAffinity = [IntPtr]3 } catch { }
    $lines = $pr.StandardOutput.ReadToEnd() -split "`r?`n"; $pr.WaitForExit()
    foreach ($l in $lines) {
      if ($l -match '^\s+ok\s+(.*)') { ok $Matches[1] $true } elseif ($l -match '^\s+FAIL\s+(.*)') { ok $Matches[1] $false } elseif ($l -match '^(Section|\s+info)') { $l }
    }
    ok 'the harness ran to the end' ($lines -contains 'DONE') (($lines | Select-Object -Last 8) -join ' | ')
  }
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
"`n$($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0) { exit 1 }
