# rigstate-test.ps1 (W0-2) - the ONE "is Peter busy?" answer (dash\src\rigstate.cs): the truth table of SimRunning / SessionOn /
# Driving / StartPressed -> Busy and BusyWhy, the test hook's own rule (RealBusyWhy), freshness, the /rig/state JSON, and that the old
# helpers are now forwarders to it. OFFLINE: compiles rigstate.cs alone with a pretend SDK frame, sim process and clock
# (tests\rigstate-unit.cs). Touches no irdash, no sim, no screen. Safe while Peter races.
#   powershell -ExecutionPolicy Bypass -File tests\rigstate-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP "rigstate-test-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
$pass = 0; $fail = 0
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }
try {
  '0. build'
  $out = & $csc /nologo /target:exe "/out:$tmp\rigstate-unit.exe" /r:System.dll /r:System.Core.dll /r:System.Web.Extensions.dll (Join-Path $root 'dash\src\rigstate.cs') (Join-Path $root 'dash\src\proc.cs') (Join-Path $PSScriptRoot 'rigstate-unit.cs') 2>&1
  Check 'rigstate.cs compiles on its own (C# 5, Windows csc, only Log from irdash)' ((Test-Path "$tmp\rigstate-unit.exe") -and -not ($out | Where-Object { $_ -match 'error' }))
  if (Test-Path "$tmp\rigstate-unit.exe") {
    $lines = & "$tmp\rigstate-unit.exe" $tmp
    foreach ($l in $lines) {
      if ($l -match '^\s+ok\s') { $script:pass++; $l } elseif ($l -match '^\s+FAIL\s') { $script:fail++; $l } elseif ($l -notmatch 'passed, .* failed') { $l }
    }
  } else { $out }

  ''; '5. everyone asks RigState (source)'
  $src = @{}; foreach ($f in 'irdash', 'official', 'realworld', 'overlays', 'spotterguard', 'doctor', 'vault', 'recorder') { $src[$f] = [IO.File]::ReadAllText((Join-Path $root "dash\src\$f.cs")) }
  $src.irdash += [IO.File]::ReadAllText((Join-Path $root 'dash\src\sdkreader.cs'))   # W2-1: the Sdk class (Publish, RealBusy) moved to sdkreader.cs
  $build = [IO.File]::ReadAllText((Join-Path $root 'dash\build.ps1'))
  Check 'rigstate.cs and log.cs are in dash\build.ps1' ($build -match 'src\\rigstate\.cs' -and $build -match 'src\\log\.cs')
  Check 'every SDK frame feeds it (Sdk.Publish), with its replay flag (W35-B)' ($src.irdash -match 'RigState\.Feed\(f\.Connected, f\.Connected && f\.Num\("IsOnTrack"\) != 0, fakeUp, f\.Connected && f\.Num\("IsReplayPlaying"\) != 0\)')
  Check 'its prober is started with irdash' ($src.irdash -match 'RigState\.Start\(\);')
  Check 'Program.IsDriving is a one-line forwarder (dozens of callers)' ($src.irdash -match 'public static bool IsDriving \{ get \{ return RigState\.Driving; \} \}')
  Check 'Sdk.RealBusy is a one-line forwarder (more than five callers)' ($src.irdash -match 'public static string RealBusy\(\) \{ return RigState\.RealBusyWhy\(\); \}')
  Check 'CarMoving is gone (overlays asks SessionOn)' ($src.irdash -notmatch 'CarMoving' -and $src.overlays -notmatch 'CarMoving' -and $src.overlays -match 'if \(RigState\.SessionOn\) \{ Jobs\.Run\("overlays apply"')
  Check 'official: no reflection, Busy() is the rig state' ($src.official -notmatch 'GetMethod\("RealBusy"' -and $src.official -match 'static bool Busy\(\) \{ return RigState\.SessionOn; \}')
  Check 'realworld: no reflection' ($src.realworld -notmatch 'GetMethod\("RealBusy"' -and $src.realworld -match 'return Sdk\.RealBusy\(\);')
  Check 'the spotter guard asks the rig state' ($src.spotterguard -match 'RigState\.SimRunning' -and $src.spotterguard -match 'RigState\.SessionOn')
  Check 'irdash.cs has no inline "is the sim running" scan left' ($src.irdash -notmatch 'GetProcessesByName\("iRacingSim64DX11"\)\.Length > 0')
  Check 'the map builder asks once per build, not a scan per .ibt file (W0-3)' ($src.irdash -match 'bool simUp = RigState\.SimRunning;' -and $src.irdash -match 'return simUp && \(DateTime\.Now - fi\.LastWriteTime\)\.TotalMinutes < 30;')
  Check '/rig/state is served, read-only, to any caller' ($src.irdash -match 'path == "/rig/state"\) \{ Send\(s, 200, "application/json", Encoding\.UTF8\.GetBytes\(RigState\.Json\(\)\), "Access-Control-Allow-Origin: \*\\r\\n"\)')
  $rs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\rigstate.cs'))
  # W18-A: no held handle any more: every probe reads the kernel's process list by name (SimWatch, about 1 ms), so a reused process id cannot keep SimRunning true
  Check 'the sim is looked for by name in the kernel''s process list on every probe (SimWatch.AnyRunning), so a reused process id cannot keep SimRunning true' ($rs -match 'return SimWatch\.AnyRunning\(simNames, SimReuseMs\);' -and $rs -match 'static readonly string\[\] simNames = \{ SimProcess \};' -and $rs -notmatch 'HasExited')
  # W21-A: the rig probe and the rig apps never use the .NET process scan (GetProcessesByName, about 4 ms a name); one kernel pass answers every name
  $ra = [IO.File]::ReadAllText((Join-Path $root 'dash\src\rigapps.cs'))
  $rsCode = [regex]::Replace($rs, '(?m)//.*$', ''); $raCode = [regex]::Replace($ra, '(?m)//.*$', '')
  Check 'W21-A: rigstate.cs and rigapps.cs never call GetProcessesByName, Proc.ByName, Proc.Running or Proc.Held' ($rsCode -notmatch 'GetProcessesByName|Proc\.ByName|Proc\.Running|Proc\.Held' -and $raCode -notmatch 'GetProcessesByName|Proc\.ByName|Proc\.Running|Proc\.Held' -and $raCode -match 'ProcLook = SimWatch\.Each;')
  Check 'W21-A: a free sim answer looks again at most once a second (FreeSimMs = 1000), the START mark on every free look' ($rs -match 'public const int FreeSimMs = 1000;' -and $rs -match 'if \(\(now - lastSimLook\)\.TotalMilliseconds >= FreeSimMs\) Probe\(\); else ProbeMark\(\);')
  # O1: no Rig Doctor alarm in the minute after the sim closes (2026-12-02 20:11:21 "the process (51652) has exited")
  $doc = Get-Content -Raw (Join-Path $root 'dash\src\doctor.cs'); $tk = $doc.Substring($doc.IndexOf('public static void Tick()'), 2500)
  Check 'O1: the Doctor''s own looks (Tick: first checks, the 30-minute one, the missing-app one) wait out RigState.JustClosed, right after the session test' ($tk -match 'if \(RigState\.SessionOn\) return;[^\n]*\n\s+if \(RigState\.JustClosed\) return;' -and $tk.IndexOf('RigState.JustClosed') -lt $tk.IndexOf('Run(false)'))
  Check 'O1: the quiet minute is 60 s' ($rs -match 'AfterSimQuietSec = 60;')
  $dat = Get-Content -Raw (Join-Path $root 'dash\src\data.cs')
  Check 'O1: a sim that exited between the lookup and the priority read is "not running", not a problem (InvalidOperationException or no sim any more)' ($dat -match 'bool gone = ex is InvalidOperationException;' -and $dat -match 'if \(gone\) return "On: the sim is not running \(it just closed\)";' -and $dat.IndexOf('if (gone) return') -lt $dat.IndexOf('problem = true; return "On, but the sim''s priority cannot be read'))
  Check 'one constant for the sim program name' ([IO.File]::ReadAllText((Join-Path $root 'dash\src\rigstate.cs')) -match 'public const string SimProcess = "iRacingSim64DX11";' -and $src.spotterguard -match 'SimName = RigState\.SimProcess')
}
finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
"$pass passed, $fail failed."
if ($fail -gt 0) { exit 1 }
