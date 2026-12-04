# ac-test.ps1 - the rig room's Midea AC: ac\ac.py (msmart-ng in tools\python), irdeck's `ac` command (src\ac.cs), the four
# MORE keys, auto-cool in irdash (dash\src\ac.cs) and the secret key file staying out of the public repo.
#   1. offline: the auto-cool rule and the °F/°C steps, run from ac.py itself
#   2. offline: ac.py and irdeck without a key say "not connected" and change nothing
#   3. offline: wiring (builds, command, irdash start, deck keys, .gitignore)
#   4. live, only once ac\ac.json exists (after "ac\Connect AC.cmd"): `ac status` reads the real AC. Read-only.
#   powershell -ExecutionPolicy Bypass -File tests\ac-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$py = Join-Path $root 'tools\python\python.exe'
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; $s }
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }

Section '1. the auto-cool rule'
Check 'portable Python and msmart-ng are in tools\python' ((Test-Path $py) -and (Test-Path (Join-Path $root 'tools\python\Lib\site-packages\msmart\device\AC\device.py')))
$probe = @'
import runpy, sys
m = runpy.run_path(sys.argv[1])
d, f2c, c2f = m["auto_decision"], m["f2c"], m["c2f"]
s = dict(m["DEFAULTS"])
cases = [
 ("warm room, AC off -> on",               d(False, False, 77, s, False), "on"),
 ("exactly 76 F -> on",                    d(False, False, 76, s, False), "on"),
 ("75 F, AC off -> leave it",              d(False, False, 75, s, False), None),
 ("cool room, auto turned it on -> off",   d(True, True, 72, s, False), "off"),
 ("cool room, Peter turned it on -> leave",d(True, False, 70, s, False), None),
 ("warm room, already on -> leave",        d(True, True, 80, s, False), None),
 ("paused after a manual OFF -> leave",    d(False, False, 85, s, True), None),
 ("no room reading -> leave",              d(False, False, None, s, False), None),
 ("auto switched off -> leave",            d(False, False, 85, dict(s, auto=False), False), None),
 ("70 F is 21.0 C", f2c(70), 21.0),
 ("76 F is 24.5 C (nearest half degree)", f2c(76), 24.5),
 ("21 C shows as 70 F", c2f(21.0), 70),
 ("no reading shows as nothing", c2f(None), None),
]
for name, got, want in cases:
    print(("ok " if got == want else "FAIL ") + name + ("" if got == want else " (got %r)" % (got,)))
'@
$pf = Join-Path $env:TEMP ('ac-probe-' + $PID + '.py'); [IO.File]::WriteAllText($pf, $probe)
$out = & $py -I -X utf8 $pf (Join-Path $root 'ac\ac.py') 2>&1 | ForEach-Object { "$_" }
Remove-Item $pf -ErrorAction SilentlyContinue
foreach ($l in $out) { if ($l -match '^ok (.+)') { Check $Matches[1] $true } elseif ($l -match '^FAIL (.+)') { Check $Matches[1] $false } else { Check "probe line: $l" $false } }

Section '1b. a dropped command is retried safely (pretend AC)'
$probe2 = @'
import asyncio, runpy, sys
m = runpy.run_path(sys.argv[1]); g = m["apply_retry"].__globals__
class Fake:
    def __init__(s, real): s.real = real; s.power_state, s.operational_mode, s.target_temperature, s.fan_speed = real["v"]
    async def apply(s):
        s.real["applies"] += 1
        if s.real["fail"] > 0:
            s.real["fail"] -= 1
            if s.real["lost_answer"]: s.real["v"] = (s.power_state, s.operational_mode, s.target_temperature, s.fan_speed)
            raise RuntimeError("CloudRequestError")
        s.real["v"] = (s.power_state, s.operational_mode, s.target_temperature, s.fan_speed)
def case(fail, lost, connect_fails=0):
    real = {"v": (True, 2, 23.0, 102), "applies": 0, "fail": fail, "lost_answer": lost, "cf": connect_fails}
    async def connect():
        if real["cf"] > 0:
            real["cf"] -= 1; raise RuntimeError("CloudRequestError")
        return Fake(real)
    g["connect"] = connect
    async def go():
        d = await g["connect_retry"](); d.target_temperature = 22.5      # COOLER
        await g["apply_retry"](d)
    asyncio.run(go())
    return real
r = case(1, False); print(("ok " if r["applies"] == 2 and r["v"][2] == 22.5 else "FAIL ") + "a dropped command that did NOT reach the AC is sent again (applies=%d)" % r["applies"])
r = case(1, True);  print(("ok " if r["applies"] == 1 and r["v"][2] == 22.5 else "FAIL ") + "a command that reached the AC but lost its answer is NOT sent twice (applies=%d)" % r["applies"])
r = case(0, False, 2); print(("ok " if r["applies"] == 1 else "FAIL ") + "reading the AC is retried (2 failures, then it works)")
'@
$pf2 = Join-Path $env:TEMP ('ac-probe2-' + $PID + '.py'); [IO.File]::WriteAllText($pf2, $probe2)
$out2 = & $py -I -X utf8 $pf2 (Join-Path $root 'ac\ac.py') 2>&1 | ForEach-Object { "$_" }
Remove-Item $pf2 -ErrorAction SilentlyContinue
foreach ($l in $out2) { if ($l -match '^ok (.+)') { Check $Matches[1] $true } elseif ($l -match '^FAIL (.+)') { Check $Matches[1] $false } else { Check "probe line: $l" $false } }

Section '1c. O1: auto-cool backs off (10 min when nobody is about and 23:00-07:00) and logs once an hour'
$acTmp = Join-Path $env:TEMP ('ac-o1-' + $PID); New-Item -ItemType Directory -Force $acTmp | Out-Null
$acDrv = @'
using System; using IRDash;
static class M {
  static int fail;
  static void T(string w, bool c) { Console.WriteLine((c ? "ok " : "FAIL ") + w); if (!c) fail++; }
  static int Main() {
    T("a session on: 10 min (W0-3, unchanged)", AcRules.EveryMs(true, true, 15, 0) == 600000);
    T("15:00, Peter at the PC (2 min idle), no sim: 2 min", AcRules.EveryMs(false, false, 15, 2) == 120000);
    T("15:00, nobody about for 61 min, no sim: 10 min", AcRules.EveryMs(false, false, 15, 61) == 600000);
    T("15:00, nobody at the keyboard for 2 hours but the sim is running (menu, about to race): 2 min", AcRules.EveryMs(false, true, 15, 120) == 120000);
    T("03:00 (the log: 86-116 calls every hour, the same at 03:00 as at 15:00): 10 min even with input", AcRules.EveryMs(false, false, 3, 0) == 600000);
    T("23:00 is quiet, 22:59 is not; 06:59 is quiet, 07:00 is not", AcRules.QuietHour(23) && !AcRules.QuietHour(22) && AcRules.QuietHour(6) && !AcRules.QuietHour(7));
    T("exactly 60 idle minutes counts as away", AcRules.EveryMs(false, false, 12, 60) == 600000 && AcRules.EveryMs(false, false, 12, 59.9) == 120000);
    T("a plain auto look that changed nothing gets no line of its own", !AcRules.LogCall("auto", 4.0, false));
    T("S2: an auto look that switched the AC has no timing line (Tick's ac auto line says the change); a slow one (15 s+) keeps its line", !AcRules.LogCall("auto", 4.0, true) && AcRules.LogCall("auto", 23.5, false) && AcRules.LogCall("auto", 23.5, true));
    T("presses and status reads keep their line", AcRules.LogCall("set", 7.0, false) && AcRules.LogCall("status", 3.0, false));
    DateTime t = new DateTime(2026, 12, 3, 12, 0, 0);
    T("the hourly line: due after 60 min with looks counted, not at 59 min, not with none", AcRules.SummaryDue(t, t.AddMinutes(60), 30) && !AcRules.SummaryDue(t, t.AddMinutes(59), 30) && !AcRules.SummaryDue(t, t.AddMinutes(90), 0));
    // a night of it: 23:00 to 07:00 with nobody about = 48 looks, not 240
    int looks = 0; for (double m = 0; m < 480; m += AcRules.EveryMs(false, false, (23 + (int)(m / 60)) % 24, 300) / 60000.0) looks++;
    T("a night (23:00-07:00): " + looks + " looks (2 min all night was 240)", looks == 48);
    // a summary line an hour: the 3.7 days of the log (2,524 no-session lines) become at most 89 hourly lines plus the actions
    return fail;
  }
}
'@
Set-Content -Encoding utf8 (Join-Path $acTmp 'drv.cs') $acDrv
$acExe = Join-Path $acTmp 'acrules.exe'
$cout = & "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:exe "/out:$acExe" (Join-Path $root 'dash\src\acrules.cs') (Join-Path $acTmp 'drv.cs') 2>&1 | Out-String
Check 'dash\src\acrules.cs compiles on its own' (Test-Path $acExe) $cout
if (Test-Path $acExe) { foreach ($l in (& $acExe)) { Check ('O1 rule: ' + ($l -replace '^(ok|FAIL) ', '')) ($l -like 'ok *') } }
Remove-Item $acTmp -Recurse -Force -ErrorAction SilentlyContinue
$dac1 = [IO.File]::ReadAllText((Join-Path $root 'dash\src\ac.cs'))
Check 'O1: the auto loop takes its next look from AcRules.EveryMs (session, sim, hour, idle input or deck press)' ($dac1 -match 'AcRules\.EveryMs\(RigState\.SessionOn, RigState\.SimRunning, DateTime\.Now\.Hour, IdleMinutes\(\)\)' -and $dac1 -match 'GetLastInputInfo')
Check 'O1: a deck or page press (/api/do) pokes it, and the first press after an hour away brings the next look within 2 min' ([IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs')) -match 'AcAuto\.Poke\(\);' -and $dac1 -match 'if \(soon < nextAuto\) nextAuto = soon;')
Check 'O1: the per-call line goes through AcRules.LogCall; quiet looks are counted into one "N looks with no change in the last hour" line with the room temperature' ($dac1 -match 'if \(AcRules\.LogCall\(verb, wall, res\.StartsWith\("AUTO "' -and $dac1 -match 'quietLooks\+\+' -and $dac1 -match 'with no change in the last hour' -and $dac1 -match 'room_f')
Check 'O1: acrules.cs is in dash\build.ps1' ([IO.File]::ReadAllText((Join-Path $root 'dash\build.ps1')) -match 'src\\acrules\.cs')

Section '2. without a key nothing is touched'
$tmp = Join-Path $env:TEMP ('ac-nokey-' + $PID); New-Item -ItemType Directory -Force $tmp | Out-Null
Copy-Item (Join-Path $root 'ac\ac.py') $tmp
$o = & $py -I -X utf8 (Join-Path $tmp 'ac.py') on 2>&1 | ForEach-Object { "$_" }
Check 'ac.py with no ac.json says so and exits 2 (no AC traffic)' ($LASTEXITCODE -eq 2 -and ($o -join ' ') -match 'not connected yet') ($o -join ' ')
Check 'and writes no state file' (-not (Test-Path (Join-Path $tmp 'state.json')))
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
$cli = Join-Path $root 'irdeck-cli.exe'
$null = & $cli ac bogus 2>&1; Check 'irdeck ac with an unknown word refuses (exit 1)' ($LASTEXITCODE -eq 1)

Section '3. wiring'
$bi = [IO.File]::ReadAllText((Join-Path $root 'build-irdeck.ps1')); $ir = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs'))
$db = [IO.File]::ReadAllText((Join-Path $root 'dash\build.ps1')); $id = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
$bd = [IO.File]::ReadAllText((Join-Path $root 'build-deck.ps1')); $gi = [IO.File]::ReadAllText((Join-Path $root '.gitignore'))
$acs = [IO.File]::ReadAllText((Join-Path $root 'src\ac.cs')); $dac = [IO.File]::ReadAllText((Join-Path $root 'dash\src\ac.cs'))
Check 'irdeck builds src\ac.cs and has the ac command' ($bi -match 'src\\ac\.cs' -and $ir -match 'case "ac": return CmdAc')
Check 'irdeck waits at most 30 s for the AC and never blocks on its output' ($acs -match 'WaitForExit\(30000\)' -and $acs -match 'BeginOutputReadLine' -and $acs -notmatch 'ReadToEnd')
Check 'SLEEP / SHUT DOWN stop the cooling auto-cool started' ($ir -match '"pcoff"')
Check 'irdash builds dash\src\ac.cs and starts auto-cool' ($db -match 'src\\ac\.cs' -and $id -match 'AcAuto\.Init\(RootDir\); AcAuto\.Start\(\)')
Check 'auto-cool runs every 2 min, BelowNormal, idle until the AC is connected' ($dac -match 'EveryMs = 120000' -and $dac -match 'BelowNormal' -and $dac -match 'ac\\ac\.json' -and $dac -match 'ac\\cloud\.bin')
Check 'irdash serves /ac and takes the AC screen''s commands, checked one by one' ($id -match 'path == "/ac"' -and $id -match 'AcAuto\.Handles\(dc\) \? AcAuto\.Do\(dc, da\)' -and $dac -match '"acpower", "actemp", "acmode", "acfan", "acpreset", "acauto", "acstart"')
Check 'the AC screen''s presses go out as one command (a burst waits 600 ms, one ac.py at a time)' ($dac -match 'Thread\.Sleep\(600\)' -and $dac -match 'Interlocked\.CompareExchange\(ref running, 1, 0\)' -and $dac -match 'StringBuilder\("set"\)')
$ins = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\install.ps1'))
Check 'the add-on installs the RigAC profile and the AC opener action' ($ins -match "Build-Profile 'RigAC' 'ac'" -and $ins -match 'uuid\.ac"')
$lay = [IO.File]::ReadAllText((Join-Path $root 'deck\layout.json')) | ConvertFrom-Json   # W3-4: the deck layout lives in deck\layout.json
Check 'AC is on MAIN (opens the AC screen, with its own COOLER / WARMER keys); D6: MORE no longer repeats them as AC COOLER / AC WARMER' (@($lay.pages.MAIN | Where-Object { $_.action.screen -eq 'ac' }).Count -eq 1 -and @($lay.pages.MORE | Where-Object { $_.action.args -match '^ac (cooler|warmer)$' }).Count -eq 0)
Check 'the AC key file, the saved Midea Air login and portable Python are kept out of the public repo' ($gi -match '(?m)^/ac/ac\.json' -and $gi -match '(?m)^/ac/cloud\.bin' -and $gi -match '(?m)^/tools/python/')
$git = 'C:\Users\peter\AppData\Local\grok\git\2.55.0.windows.5\cmd\git.exe'
if (Test-Path $git) { $tracked = & $git -C $root ls-files ac/ac.json ac/cloud.bin tools/python; Check 'git tracks neither' ([string]::IsNullOrEmpty(($tracked -join ''))) ($tracked -join ', ') }
$ct = [IO.File]::ReadAllText((Join-Path $root 'ac\cloudtry.py'))
Check 'Connect AC saves the Midea Air login only after the AC answered, DPAPI-encrypted, never in plain text' ($ct -match 'CryptProtectData' -and $ct.IndexOf('AC answered through Midea Air') -lt $ct.IndexOf('protect(json.dumps'))
$ap = [IO.File]::ReadAllText((Join-Path $root 'ac\ac.py'))
Check 'an OFF with the remote or the app pauses auto-cool for an hour (it never fights Peter)' ($ap -match 'st\.get\("last_on"\) and not dev\.power_state' -and $ap -match 'manual_pause_min')
Check 'FAN leaves Auto mode for Cool (Midea locks the fan in Auto)' ($ap -match 'in \(MODE_AUTO, MODE_DRY\)')

Section '4. live (read-only)'
if (-not (Test-Path (Join-Path $root 'ac\ac.json')) -and -not (Test-Path (Join-Path $root 'ac\cloud.bin'))) { '  (skipped: the AC is not connected yet - run ac\Connect AC.cmd)' }
else {
  $o = & $py -I -X utf8 (Join-Path $root 'ac\ac.py') status 2>&1 | ForEach-Object { "$_" }
  $last = @($o)[-1]   # one line comes back as a string; @() keeps it whole
  Check 'the real AC answers status with its state and the room temperature' ($LASTEXITCODE -eq 0 -and $last -match '^AC (on|off)' -and $last -match 'room \d+[^\d\s]{1,3}F') $last   # the degree sign by any encoding: this file has no UTF-8 marker, so PowerShell 5.1 read a literal one as two other letters (2026-12-03 live FAIL on "room 68°F")
  Check 'state.json written for the top screen' ((Get-Item (Join-Path $root 'ac\state.json')).LastWriteTime -gt (Get-Date).AddMinutes(-1))
}
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
