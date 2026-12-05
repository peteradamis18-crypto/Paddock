# drivepick-test.ps1 - offline, seconds (1000x H2, PLAN 7 decision 7): what DRIVE starts is decided in ONE place, irdash's MY DRIVE pick.
#   1. the decision itself (dash\src\drivepick.cs through tests\drivepick-unit.cs): the next race's car within the hour when he owns it,
#      else DRIVE AGAIN: his AI RACE screen pick when he picked it after his newest drive began, else that newest drive; none = START
#   2. the wiring, read from the source: irdash's mddrive runs the pick, /mydrive/pick and the state's mydrive.pick come from it, the deck's
#      DRIVE key (irdeck smart) asks /mydrive/pick before it starts, HOME's button sends mddrive and draws state.mydrive.pick
#   powershell -ExecutionPolicy Bypass -File tests\drivepick-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Ok($what, $cond) { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }
'DRIVE pick test (H2)'

Assert-RigFree -Where '1. the decision'
$tmp = Join-Path $env:TEMP ('drivepick-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$out = & $csc /nologo /target:exe "/out:$tmp\unit.exe" (Join-Path $root 'dash\src\officialcore.cs') (Join-Path $root 'dash\src\drivepick.cs') (Join-Path $PSScriptRoot 'drivepick-unit.cs') 2>&1
if (-not (Test-Path "$tmp\unit.exe")) { $fail++; '  FAIL  1. the unit did not compile'; $out | Select-Object -First 8 }
else {
  $lines = @(& "$tmp\unit.exe")
  foreach ($l in $lines) { if ($l -match '^ok ') { $pass++; "  ok    1. " + $l.Substring(6) } elseif ($l -match '^FAIL') { $fail++; "  FAIL  1. " + $l.Substring(6) } }
  Ok '1. the unit ran to the end' ($lines -contains 'DONE')
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue

Assert-RigFree -Where '2. one place'
$md = [IO.File]::ReadAllText((Join-Path $root 'dash\src\mydrive.cs'))
$ir = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
$deck = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs'))
$homeJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\home.js'))
$build = [IO.File]::ReadAllText((Join-Path $root 'dash\build.ps1'))
Ok '2. irdash builds drivepick.cs' ($build -match 'drivepick\.cs')
Ok '2. the only call of DrivePick.Decide in irdash is MY DRIVE''s Pick()' (([regex]::Matches($md + $ir, 'DrivePick\.Decide\(')).Count -eq 1 -and $md -match 'public static DrivePick\.Result Pick\(\)')
Ok '2. mddrive (HOME''s button) runs Pick() and queues the choice and the start in one lane labelled start' ($md -match 'case "mddrive":[\s\S]{0,700}Pick\(\)[\s\S]{0,500}"start"\);[\s\S]{0,300}mydrive start --at')
Ok '2. (W43-A1: Pick() is called once, pk, shared with the W9-B gain line) the state push carries the pick (state.mydrive.pick) and GET /mydrive/pick answers from it' ($md -match 'Append\(",\\"pick\\":"\)\.Append\(PickJson\(pk\)\)' -and $ir -match 'path == "/mydrive/pick"\)[^\r\n]*MyDrive\.PickLine\(\)')
Ok '2. the deck''s DRIVE key (irdeck smart, no session) asks irdash /mydrive/pick before it starts MY DRIVE' ($deck -match 'static int SmartGetIn\(\)[\s\S]{0,4000}DrivePickFromDash\(\)[\s\S]{0,1500}MdStart\(' -and $deck -match '"/mydrive/pick"')
Ok '2. HOME never decides the car: it sends mddrive and draws state.mydrive.pick (no home.last, no mdpick)' ($homeJs.Contains("'mddrive'") -and $homeJs -match 'mydrive[^;\r\n]*\.pick' -and $homeJs -notmatch 'H\.home\.last|home && H\.home\.last' -and $homeJs -notmatch "'mdpick'")
$mdDeck = [IO.File]::ReadAllText((Join-Path $root 'src\mydrive.cs'))
Ok '2. his pick has a time: irdeck stamps pickedAt when the chosen car or track changes, unless DRIVE made the change (MdByDrive)' ($mdDeck -match 'if \(now != was && !MdByDrive\) st\["pickedAt"\]' -and $mdDeck -match '"--drive"')
Ok '2. DRIVE''s own choices are marked --drive (irdash mddrive) or MdByDrive (irdeck smart), so they never count as his pick' ($md -match 'mydrive pick " \+ p\.Id \+ " --drive"' -and $md -match '" --drive", "start"\)' -and $deck -match 'MdByDrive = true;')
Ok '2. the pick reads his pick time from state.ini (pickedAt) into the decision' ($md -match 'Sv\(st, "pickedAt"\)' -and $md -match 'DrivePick\.Decide\(NextRace\(\), rs, [^;]*pickedAt, DateTime\.UtcNow\)')

"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
