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
Check 'gallery: no hourly line at 59 minutes' ($o.g1 -eq 'False')
Check 'gallery: the hourly line at 60 minutes' ($o.g2 -eq 'True')
Check 'gallery: no hourly line with no pictures' ($o.g3 -eq 'False')
Check 'gallery: the hourly line reads "30 pictures in the last hour, now <file>"' ($o.g4 -eq 'gallery: 30 pictures in the last hour, now r2-065-x.jpg')
Check 'gallery: WARN not before an hour without a change' ($o.w1 -eq 'False')
Check 'gallery: WARN after an hour without a change' ($o.w2 -eq 'True')
Check 'gallery: WARN again only an hour after the last one' (($o.w3 -eq 'False') -and ($o.w4 -eq 'True'))
Check 'ac auto: first line written, same room and decision quiet' (($o.a1 -eq 'True') -and ($o.a2 -eq 'False'))
Check 'ac auto: a changed room temperature or decision is written' (($o.a3 -eq 'True') -and ($o.a4 -eq 'True'))
Check 'ac auto: one line a day when nothing changed' ($o.a5 -eq 'True')
$galSrc = Get-Content (Join-Path $root 'dash\src\gallery.cs') -Raw
$acSrc = Get-Content (Join-Path $root 'dash\src\ac.cs') -Raw
Check 'gallery.cs logs through HourlyDue, GalleryHourLine and StaleWarnDue' (($galSrc -match 'LogQuiet\.HourlyDue') -and ($galSrc -match 'LogQuiet\.GalleryHourLine') -and ($galSrc -match 'LogQuiet\.StaleWarnDue'))
Check 'ac.cs writes the quiet-looks line through LogQuiet.AcLineDue' ($acSrc -match 'LogQuiet\.AcLineDue')
$doc = Get-Content (Join-Path $root 'dash\src\doctor.cs') -Raw
$irs = Get-Content (Join-Path $root 'dash\src\irdash.cs') -Raw
Check 'doctor.cs logs through LogQuiet.DoctorChanged' ($doc -match 'LogQuiet\.DoctorChanged')
Check 'irdash.cs logs map coverage through MapFigureChanged and the unchanged line' (($irs -match 'MapFigureChanged\(key, fig\)') -and ($irs -match 'LogQuiet\.UnchangedLine'))
Check 'dash\build.ps1 lists logquiet.cs' ((Get-Content (Join-Path $root 'dash\build.ps1') -Raw) -match 'logquiet\.cs')
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"log quiet: $script:pass ok, $script:fail FAIL"
if ($script:fail -gt 0) { exit 1 }
