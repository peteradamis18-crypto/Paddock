# log-quiet-test.ps1 - offline: the doctor and maps log lines are written on change only (dash\src\logquiet.cs, W9-C).
# Compiles logquiet.cs on its own and checks the shape; also that doctor.cs and irdash.cs use it.
#   powershell -ExecutionPolicy Bypass -File tests\log-quiet-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP ("log-quiet-" + $PID); New-Item -ItemType Directory -Force $tmp | Out-Null
$script:pass = 0; $script:fail = 0
function Check($what, $cond) { if ($cond) { $script:pass++; "  ok   $what" } else { $script:fail++; "  FAIL $what" } }
'log quiet test'
& $csc /nologo /target:exe "/out:$tmp\dump.exe" /r:System.dll /r:System.Core.dll (Join-Path $root 'dash\src\logquiet.cs') (Join-Path $PSScriptRoot 'log-quiet-dump.cs')
Check 'logquiet.cs compiles on its own' ($LASTEXITCODE -eq 0)
$o = @{}; foreach ($l in @(& "$tmp\dump.exe")) { $k, $v = $l -split '=', 2; $o[$k] = $v }
Check 'doctor: the first counts line is written' ($o.d1 -eq 'True')
Check 'doctor: the same counts on the same day are not' ($o.d2 -eq 'False')
Check 'doctor: changed counts are written' ($o.d3 -eq 'True')
Check 'doctor: one line a day even when nothing changed' ($o.d4 -eq 'True')
Check 'maps: an unchanged figure is not logged' ($o.m1 -eq 'False')
Check 'maps: a changed figure is logged' ($o.m2 -eq 'True')
Check 'maps: a new track is logged' ($o.m3 -eq 'True')
Check 'maps: the figures file round-trips' ($o.rt -eq 'True')
Check 'maps: the one-line summary' ($o.u -eq 'maps: 6 tracks not covered enough yet (unchanged)')
$doc = Get-Content (Join-Path $root 'dash\src\doctor.cs') -Raw
$irs = Get-Content (Join-Path $root 'dash\src\irdash.cs') -Raw
Check 'doctor.cs logs through LogQuiet.DoctorChanged' ($doc -match 'LogQuiet\.DoctorChanged')
Check 'irdash.cs logs map coverage through MapFigureChanged and the unchanged line' (($irs -match 'MapFigureChanged\(key, fig\)') -and ($irs -match 'LogQuiet\.UnchangedLine'))
Check 'dash\build.ps1 lists logquiet.cs' ((Get-Content (Join-Path $root 'dash\build.ps1') -Raw) -match 'logquiet\.cs')
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"log quiet: $script:pass ok, $script:fail FAIL"
if ($script:fail -gt 0) { exit 1 }
