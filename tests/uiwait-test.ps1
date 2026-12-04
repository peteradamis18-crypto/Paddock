# uiwait-test.ps1 (card D5): the patience for iRacing's UI (src\uiwait.cs), which TdLookup and EnsurePanel (src\testdrive.cs) now use.
# 2026-12-03 22:12 the AI RACE search stopped with "no search box" under load: TdLookup looked once. OFFLINE: uiwait.cs is compiled on its
# own and run against a fake element list; nothing touches iRacing, the deck or Windows.
#   1. a fake element list that gains the Search box after 2 s: found (real clock), after about 2 s, with a look every 300 ms; the log line
#   2. a box that never comes: gives up after 6 s (pretend clock: 21 looks), the log line says so; stop (the dialog closed) gives up at once
#   3. testdrive.cs: TdLookup, EnsurePanel's cards and panel go through UiWait; build-irdeck.ps1 compiles uiwait.cs
#   powershell -ExecutionPolicy Bypass -File tests\uiwait-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; $s }
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$tmp = Join-Path $env:TEMP ('uiwait-test-' + $PID); New-Item -ItemType Directory -Force $tmp | Out-Null

Section '1-2. the waits (uiwait.cs compiled on its own)'
$unit = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using IRDeck;
static class T {
  static int bad;
  static void C(string what, bool ok, string why) { Console.WriteLine((ok ? "ok " : "FAIL ") + what + (ok || why == null ? "" : " -> " + why)); if (!ok) bad++; }
  // a fake UI: the elements iRacing shows; the Search box is drawn 2 s after the panel was asked for
  sealed class El { public string Type, Name; public El(string t, string n) { Type = t; Name = n; } }
  static void Main() {
    Stopwatch sw = Stopwatch.StartNew(); int looks = 0;
    Func<List<El>> uiAll = delegate {
      looks++;
      var l = new List<El> { new El("Text", "Set Car"), new El("Button", "Back") };
      if (sw.ElapsedMilliseconds >= 2000) l.Add(new El("Edit", "Search"));
      return l;
    };
    int waited;
    El box = UiWait.Until<El>(delegate { return uiAll().Find(e => e.Type == "Edit" && e.Name == "Search"); }, out waited);
    C("the Search box that appears after 2 s is found (it was 'no search box' at once)", box != null, null);
    C("... after about 2 s (" + waited + " ms), not 6", waited >= 1900 && waited < 2700, waited.ToString());
    C("... looking about every 300 ms (" + looks + " looks)", looks >= 6 && looks <= 9, looks.ToString());
    string said = UiWait.Said("tdfind: the search box", waited, true);
    C("the wait is logged: " + said, said != null && said.StartsWith("tdfind: the search box appeared after 2."), said);
    C("an instant find logs nothing", UiWait.Said("x", 0, true) == null, null);

    // pretend clock: a box that never comes
    long now = 0; int n = 0; var sleeps = new List<int>();
    El none = UiWait.Until<El>(delegate { n++; return null; }, UiWait.MaxMs, UiWait.StepMs, out waited, delegate (int ms) { sleeps.Add(ms); now += ms; }, delegate { return now; }, null);
    C("a box that never comes: given up after 6 s (" + waited + " ms, " + n + " looks)", none == null && waited == 6000 && n == 21, waited + " / " + n);
    C("the limits are 6 s and 300 ms", UiWait.MaxMs == 6000 && UiWait.StepMs == 300, null);
    string gone = UiWait.Said("tdsetup: the Set Car panel", waited, false);
    C("the give-up is logged: " + gone, gone == "tdsetup: the Set Car panel did not appear in 6.0 s", gone);
    // the dialog closed: stop gives up at once (no 6 s of looking at nothing)
    now = 0; n = 0; bool closed = false;
    El st = UiWait.Until<El>(delegate { n++; if (n == 2) closed = true; return null; }, UiWait.MaxMs, UiWait.StepMs, out waited, delegate (int ms) { now += ms; }, delegate { return now; }, delegate { return closed; });
    C("the dialog closed on the 2nd look: it gives up then (" + n + " looks, " + waited + " ms)", st == null && n == 2 && waited == 300, n + " / " + waited);
    Environment.Exit(bad);
  }
}
'@
$uf = Join-Path $tmp 'unit.cs'; [IO.File]::WriteAllText($uf, $unit)
$out = & $csc /nologo /target:exe "/out:$tmp\unit.exe" /r:System.dll /r:System.Core.dll (Join-Path $root 'src\uiwait.cs') $uf 2>&1
Check 'uiwait.cs compiles on its own (C# 5, Windows'' csc)' ($LASTEXITCODE -eq 0) ($out -join ' ')
if ($LASTEXITCODE -eq 0) {
  foreach ($l in (& "$tmp\unit.exe")) { if ($l -match '^ok (.*)') { Check $Matches[1] $true } elseif ($l -match '^FAIL (.*)') { Check $Matches[1] $false } }
}

Section '3. the callers'
$td = [IO.File]::ReadAllText((Join-Path $root 'src\testdrive.cs'))
$i = $td.IndexOf('static List<string> TdLookup('); $look = if ($i -ge 0) { $td.Substring($i, 2500) } else { '' }
Check 'TdLookup waits for the Search box through UiWait (up to 6 s) and logs the wait' ($look -match 'UiWait\.Until<UEl>' -and $look -match 'UiWait\.Said\("tdfind: the search box"')
$i = $td.IndexOf('static List<UEl> EnsurePanel('); $ens = if ($i -ge 0) { $td.Substring($i, 3200) } else { '' }
Check 'EnsurePanel waits for the cards and for the panel through UiWait, logs both, and stops at once when the dialog closes' ($ens -match 'UiWait\.Until<Cards>' -and $ens -match 'UiWait\.Until<List<UEl>>' -and $ens -match 'UiWait\.Said\("tdsetup: the " \+ title \+ " panel"' -and @([regex]::Matches($ens, 'delegate \{ return closed; \}')).Count -eq 2 -and $ens -notmatch 'for \(int i = 0; i < 12; i\+\+\)')
$bi = [IO.File]::ReadAllText((Join-Path $root 'build-irdeck.ps1'))
Check 'build-irdeck.ps1 compiles src\uiwait.cs into irdeck' ($bi -match [regex]::Escape('"$r\src\uiwait.cs"'))

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
