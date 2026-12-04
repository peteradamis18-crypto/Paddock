# units-source-test.ps1 - offline: ONE units source (C1, audit item 14). irdash's DisplayUnits (statebuilder.cs) decides
# mph/km/h, °F/°C, gallons/litres, miles/km: iRacing's own DisplayUnits once the sim has said it, else irdash.ini units=,
# default imperial (Peter). Checks the rule itself (compiled with Windows' csc) and that every place that picks units reads it.
#   powershell -ExecutionPolicy Bypass -File tests\units-source-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($title) { Assert-RigFree -Where $title; $title }
function Check($what, $ok, $detail = '') { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what"; if ($detail) { "        $detail" } } }
function Src($rel) { Get-Content -Raw -Encoding UTF8 (Join-Path $root $rel) }
'units-source test'

Section '1. the rule (DisplayUnits from statebuilder.cs, compiled alone)'
$sb = Src 'dash\src\statebuilder.cs'
$m = [regex]::Match($sb, '(?s)    static class DisplayUnits\r?\n    \{.*?\r?\n    \}')
Check 'statebuilder.cs has the one DisplayUnits class' $m.Success
if ($m.Success) {
  $tmp = Join-Path $env:TEMP ('units-source-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
  $code = "using System;`r`nnamespace IRDash {`r`n static class StateBuilder { public static volatile string LiveUnits = `"`"; }`r`n" + $m.Value + "`r`n" + @'
 static class T {
  static int Main() {
   string a = DisplayUnits.Current;                                   // nothing said yet: imperial
   DisplayUnits.Ini = DisplayUnits.Parse("metric"); string b = DisplayUnits.Current;
   DisplayUnits.Ini = DisplayUnits.Parse(" Metric "); string b2 = DisplayUnits.Current;
   DisplayUnits.Ini = DisplayUnits.Parse("kph"); string c = DisplayUnits.Current;    // anything else: imperial
   DisplayUnits.Ini = "metric"; StateBuilder.LiveUnits = "imperial"; string d = DisplayUnits.Current;   // the sim wins
   DisplayUnits.Ini = "imperial"; StateBuilder.LiveUnits = "metric"; string e = DisplayUnits.Current; bool ei = DisplayUnits.Imperial;
   Console.WriteLine(a + "," + b + "," + b2 + "," + c + "," + d + "," + e + "," + ei);
   return 0;
  }
 }
}
'@
  [IO.File]::WriteAllText("$tmp\u.cs", $code)
  $csc = Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
  $null = & $csc /nologo /out:"$tmp\u.exe" "$tmp\u.cs" 2>&1
  $out = if (Test-Path "$tmp\u.exe") { (& "$tmp\u.exe" | Out-String).Trim() } else { 'did not compile' }
  $want = 'imperial,metric,metric,imperial,imperial,metric,False'
  Check "default imperial; irdash.ini units=metric; anything else imperial; the live sim wins ($out)" ($out -eq $want) "want $want"
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Section '2. C#: every place reads the one source'
$ir = Src 'dash\src\irdash.cs'
Check 'irdash.ini units= sets DisplayUnits.Ini' ($ir -match 'case "units": DisplayUnits\.Ini = DisplayUnits\.Parse\(v\)')
Check '/health (and the state push''s health part) carries "units"' ($ir -match '\\"units\\":"\)\.Append\(Json_\.S\(DisplayUnits\.Current\)\)')
Check 'the race part''s units are the one source (not a metric fallback)' ($sb -match '\\"units\\":"\)\.Append\(IRDash\.Json\.Str\(DisplayUnits\.Current\)\)' -and $sb -notmatch '"\\"metric\\"" : "\\"imperial\\""')
Check 'REVIEW''s units are the one source' ((Src 'dash\src\review.cs') -match 'get \{ return DisplayUnits\.Current; \}')
$co = Src 'dash\src\coach.cs'
Check 'the coach says speeds in his units and sends them (no hard-coded "imperial")' ($co -match 'DisplayUnits\.Imperial \?' -and $co -match 'Json_\.S\(DisplayUnits\.Current\)' -and $co -notmatch '\\"units\\":\\"imperial\\"' -and $co -notmatch '" mph " \+')
$ph = Src 'dash\src\phone.cs'
Check 'the phone''s speed and fuel follow his units (no fixed km/h)' ($ph -match 'DisplayUnits\.Imperial' -and $ph -notmatch 'Num\("Speed"\) \* 3\.6\)')

Section '3. pages: imperial until irdash says otherwise'
$core = Src 'dash\www\v2\core.js'
Check 'v2 core.js: Units start imperial (no metric default)' ($core -match "metric: store\.get\('irdash-units'\) === true" -and $core -notmatch "store\.get\('irdash-units'\) !== false")
Check 'v2 core.js: the state push''s health.units sets Units' ($core -match "st\.health\.units === 'metric'")
Check 'data.js keeps this browser''s copy of health.units' ((Src 'dash\www\app\lib\data.js') -match "m\.health\.units === 'metric' \? 'true' : 'false'")
$wb = Src 'dash\www\v2\workbench.js'
Check 'workbench: mph unless metric is known; temperatures follow it' ($wb -match "localStorage\.getItem\('irdash-units'\)\) !== true" -and $wb -notmatch "toFixed\(0\) \+ ' °C'\);")
Check 'coach.js is gone (D2 deleted the coach page; its units rule went with it)' (-not (Test-Path (Join-Path $root 'dash\www\v2\coach.js')))

Section '4. the race screen keeps its gallons and litres from state.race.units'
$rj = Src 'dash\www\app\pages\race.js'
Check "race.js still reads r.units === 'imperial' (behaviour unchanged)" ($rj -match "r\.units === 'imperial'")
Check 'the gallons fixture still says imperial' ((Src 'tests\fixtures\race\race-gallons.json') -match '"units":"imperial"')

''
"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
