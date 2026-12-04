# state-log-test.ps1 - irdeck.log is not half `state` lines any more (findings-pass-6 item 6).
#   1. the rules (src\deckstate.cs on its own): same line = not logged, changed line = logged, the uilist dump file name
#   2. the real irdeck-cli.exe, copied into its own folder (own log): `state` twice logs one pair and prints the line both times;
#      a changed line (the .last file edited) logs again
#   3. the uilist code writes its dump to docs\research and logs one line naming it (source check; the live list needs the iRacing UI)
#   powershell -ExecutionPolicy Bypass -File tests\state-log-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$env:PADDOCK_TEST = '1'; $env:PADDOCK_KEYMSG_OFF = '1'
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; $s }
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$tmp = Join-Path $env:TEMP ('state-log-test-' + $PID); New-Item -ItemType Directory -Force $tmp | Out-Null

Section '1. the rules'
$unit = @'
using System;
using IRDeck;
static class T {
  static void Main() {
    string l = "state: sim=False ui=True telemetry=off fresh=False replay=False event=none";
    Console.WriteLine("same|" + RigState.StateChanged(l, l));
    Console.WriteLine("sameCrlf|" + RigState.StateChanged(l + "\r\n", l));
    Console.WriteLine("changed|" + RigState.StateChanged(l, l.Replace("sim=False", "sim=True")));
    Console.WriteLine("first|" + RigState.StateChanged("", l) + "," + RigState.StateChanged(null, l));
    Console.WriteLine("name|" + RigState.UiDumpName(new DateTime(2026, 12, 4, 7, 5, 9)));
  }
}
'@
$unitPath = Join-Path $tmp 'unit.cs'; Set-Content -LiteralPath $unitPath -Value $unit -Encoding ASCII
$exe = Join-Path $tmp 'unit.exe'
& $csc -nologo -target:exe "-out:$exe" (Join-Path $root 'src\deckstate.cs') $unitPath | Out-Null
Check 'deckstate.cs compiles on its own' ($LASTEXITCODE -eq 0)
$L = @{}; if (Test-Path $exe) { foreach ($ln in & $exe) { $p = $ln.Split('|', 2); $L[$p[0]] = $p[1] } }
Check 'the same line is not a change (a trailing newline does not count)' ($L.same -eq 'False' -and $L.sameCrlf -eq 'False')
Check 'a changed line is a change; the first ever line is a change' ($L.changed -eq 'True' -and $L.first -eq 'True,True')
Check 'the dump file name carries the date and time' ($L.name -eq 'uilist-20261204-070509.txt') $L.name

Section '2. the real irdeck-cli.exe, own folder, own log'
$built = Join-Path $root '.build\ird\irdeck-cli.exe'
if (-not (Test-Path $built)) { & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build-irdeck.ps1') -NoDeploy | Out-Null }
Check 'irdeck-cli.exe is built' (Test-Path $built)
if (Test-Path $built) {
  $iso = Join-Path $tmp 'rig'; New-Item -ItemType Directory -Force $iso | Out-Null
  Copy-Item $built (Join-Path $iso 'irdeck-cli.exe')
  $cli = Join-Path $iso 'irdeck-cli.exe'; $log = Join-Path $iso 'irdeck.log'; $last = Join-Path $iso 'irdeck-state.last'
  $o1 = @(& $cli state); $o2 = @(& $cli state); $s1 = @($o1 | Where-Object { $_ -match '^state: ' }); $s2 = @($o2 | Where-Object { $_ -match '^state: ' })
  $t = if (Test-Path $log) { [IO.File]::ReadAllText($log) } else { '' }
  $pairs = ([regex]::Matches($t, '(?m)^\S+ \S+  > state\r?$')).Count; $lines = ([regex]::Matches($t, '(?m)  state: sim=')).Count
  Check "state twice with nothing changed: one '> state' and one 'state:' in the log ($pairs / $lines)" ($pairs -eq 1 -and $lines -eq 1) $t
  Check 'both calls still print the same output, the state line included' ($s1.Count -eq 1 -and $s2.Count -eq 1 -and $s1[0] -eq $s2[0] -and ($o1 -join '|') -eq ($o2 -join '|')) (($o1 + $o2) -join ' / ')
  Check 'the last logged line is kept next to the log' ((Test-Path $last) -and ([IO.File]::ReadAllText($last).Trim() -eq $s1[0].Trim()))
  [IO.File]::WriteAllText($last, 'state: sim=True ui=True telemetry=on something else')
  $o3 = @(& $cli state)
  $t = [IO.File]::ReadAllText($log)
  $pairs = ([regex]::Matches($t, '(?m)  > state\r?$')).Count
  Check "a changed line logs again ($pairs pairs now)" ($pairs -eq 2 -and @($o3 | Where-Object { $_ -match '^state: sim=' }).Count -eq 1)
}

Section '3. the uilist dump'
$src = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs'))
Check 'uilist writes the element list to docs\research and logs one line naming the file' ($src -match 'Path\.Combine\(Root, "docs\\\\research"\)' -and $src -match 'Log\("uilist: " \+ dump\.Count \+ " elements written to " \+ dumpFile\)' -and $src -match 'RigState\.UiDumpName')
$ign = [IO.File]::ReadAllText((Join-Path $root '.gitignore'))
Check 'docs/research is ignored by git' ($ign -match '(?m)^/docs/research/')

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"state-log: $pass ok, $fail FAIL"
if ($fail -gt 0) { exit 1 }
