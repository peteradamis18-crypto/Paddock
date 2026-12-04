# deckpower-test.ps1 - SHUT DOWN / SLEEP can only happen through the CONFIRM screen, end to end (W0-1 review, findings 1, 2, 6, 8).
# Runs the REAL rules and the REAL irdeck, never the real power step: every irdeck run here has PADDOCK_POWER_DRYRUN=1, so CmdPower
# logs "dry run - would ..." instead of quitting iRacing, stopping Stream Deck or turning anything off.
# A pretend irdash (C#, compiled with src\deckguard.cs: the same DoMemory + PowerGate the real /api/do uses) listens on port 9397
# (never 8199) and starts the freshly built irdeck-cli in an isolated folder, exactly as irdash's StartIrdeck does
# ("power off --confirmed"). Nothing touches the real irdash, Stream Deck, the real kids lock or the real keys folder.
#   1. the arm window: no arm -> refused; arm without the header -> refused; YES without the header -> refused;
#      arm then YES within 5 s -> ok once (irdeck: power off dry run); the same YES again -> refused (arm used up);
#      arm, wait 6 s, YES -> refused; the old c=key&a=shutdown -> refused
#   2. kids lock: the pretend irdash answers "kids"; irdeck-cli power off --confirmed itself refuses (rc 3)
#   3. irdeck: plain `power off` (no --confirmed) refuses; a key copy (keys\shutdown.exe whose keys.map line says power off --confirmed)
#      refuses too - so a stale key exe or keys.map can never end the PC in one press
#   4. (2026-12-03, after a builder's scratch copy turned the PC off) only the live install acts: a copy outside C:\Users\peter\iRacingDeck
#      (or any run with PADDOCK_TEST set) answers "not from here", exit 2, before any power step, Stream Deck kill or app start
#   powershell -ExecutionPolicy Bypass -File tests\deckpower-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; $s }
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
$env:PADDOCK_POWER_DRYRUN = '1'      # every irdeck started from here (and its children) only says what it would do
$env:PADDOCK_KEYMSG_OFF = '1'        # and never puts words on the real top screen
$env:PADDOCK_TEST = '1'               # and, whatever folder it runs from, never acts on the PC (DeckGuard.LiveExe)
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$tmp = Join-Path $env:TEMP ('deckpower-test-' + $PID); $iso = Join-Path $tmp 'rig'
New-Item -ItemType Directory -Force (Join-Path $iso 'keys'), (Join-Path $iso 'dash') | Out-Null

Section '0. build'
$null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build-irdeck.ps1') -NoDeploy 2>&1
Check 'irdeck builds' ($LASTEXITCODE -eq 0)
Copy-Item (Join-Path $PSScriptRoot '..\.build\ird\irdeck-cli.exe') (Join-Path $iso 'irdeck-cli.exe')
Copy-Item (Join-Path $PSScriptRoot '..\.build\ird\irdeck.exe') (Join-Path $iso 'keys\shutdown.exe')
$pretend = @'
using System; using System.Diagnostics; using System.IO; using System.Net; using System.Text; using IRDeck;
static class P {
  static void Main(string[] a) {
    string cli = a[0]; int port = int.Parse(a[1]);
    if (Environment.GetEnvironmentVariable("PADDOCK_POWER_DRYRUN") != "1") { Console.WriteLine("refusing: not a dry run"); return; }
    DeckGuard.DoMemory mem = new DeckGuard.DoMemory(); DeckGuard.PowerGate gate = new DeckGuard.PowerGate();
    HttpListener l = new HttpListener(); l.Prefixes.Add("http://localhost:" + port + "/"); l.Start();
    while (true) {
      HttpListenerContext ctx = l.GetContext();
      string c = ctx.Request.QueryString["c"] ?? "", ar = ctx.Request.QueryString["a"] ?? "", body;
      bool xp = !string.IsNullOrEmpty(ctx.Request.Headers["X-Paddock"]);   // as irdash: W0-2's Gate has already checked the value
      bool kids = File.Exists(Path.Combine(Path.GetDirectoryName(cli), @"dash\kids.lock"));
      long now = DateTime.UtcNow.Ticks; string sk = ctx.Request.QueryString["skew"]; if (sk != null) now += TimeSpan.FromMilliseconds(double.Parse(sk)).Ticks;   // J1: a pretend later YES (the arm lasts 60 s)
      if (c == "quit") { Reply(ctx, "bye"); return; }
      // the same order as dash\src\irdash.cs /api/do
      if (!mem.Allow(c, ar, now)) body = "ok (repeat ignored)";
      else if (c == "key" && (ar == "shutdown" || ar == "sleep")) body = "no";
      else if (c == "confirmarm") body = xp && gate.Arm(ar, now) ? "ok" : "no";
      else if (DeckGuard.IsPowerCommand(c)) {
        string why = gate.Check(c, xp, true, kids, now);
        if (why != "ok") body = why == "kids" ? "kids" : "no:" + why;
        else {
          ProcessStartInfo psi = new ProcessStartInfo(cli, DeckGuard.PowerArgs(c));   // J1: what irdash runs (--key <c> power ... --confirmed)
          psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.CreateNoWindow = true;
          psi.EnvironmentVariables["PADDOCK_POWER_DRYRUN"] = "1"; psi.EnvironmentVariables["PADDOCK_KEYMSG_OFF"] = "1";
          using (Process p = Process.Start(psi)) { string o = p.StandardOutput.ReadToEnd(); p.WaitForExit(20000); body = "ok|" + p.ExitCode + "|" + o.Replace("\r", "").Replace("\n", " ").Trim(); }
        }
      }
      else body = "unknown";
      Reply(ctx, body);
    }
  }
  static void Reply(HttpListenerContext ctx, string s) { byte[] b = Encoding.UTF8.GetBytes(s); ctx.Response.ContentType = "text/plain; charset=utf-8"; ctx.Response.OutputStream.Write(b, 0, b.Length); ctx.Response.Close(); }
}
'@
$pp = Join-Path $tmp 'pretend.cs'; Set-Content -LiteralPath $pp -Value $pretend -Encoding ASCII
$pexe = Join-Path $tmp 'pretend-irdash.exe'
& $csc -nologo -target:exe "-out:$pexe" (Join-Path $root 'src\deckguard.cs') $pp | Out-Null
Check 'the pretend irdash compiles with the real src\deckguard.cs' ($LASTEXITCODE -eq 0)
$port = 9397
$proc = Start-Process $pexe -ArgumentList "`"$(Join-Path $iso 'irdeck-cli.exe')`"", $port -PassThru -WindowStyle Hidden
Start-Sleep -Milliseconds 1200
function Do_($c, $a, [switch]$H, [int]$Skew = 0) {
  $u = "http://localhost:$port/api/do?c=$c" + $(if ($a) { "&a=$a" } else { '' }) + $(if ($Skew) { "&skew=$Skew" } else { '' })
  $hd = @{}; if ($H) { $hd['X-Paddock'] = '1' }
  try { (Invoke-WebRequest -UseBasicParsing $u -Headers $hd -TimeoutSec 30).Content } catch { "error: $($_.Exception.Message)" }
}
try {
  Section '1. the arm window'
  $r = Do_ shutdown -H; Check "YES with no arm is refused ($r)" ($r -eq 'no:not-armed')
  Start-Sleep -Milliseconds 800
  $r = Do_ confirmarm shutdown; Check "an arm without X-Paddock is refused ($r)" ($r -eq 'no')
  $r = Do_ shutdown -H; Check "... so YES is still refused ($r)" ($r -eq 'no:not-armed')
  Start-Sleep -Milliseconds 800
  $r = Do_ confirmarm shutdown -H; Check "the CONFIRM screen's arm (with X-Paddock) is taken ($r)" ($r -eq 'ok')
  $r = Do_ shutdown; Check "YES without X-Paddock is refused, even when armed (an <img> or a link cannot end the PC) ($r)" ($r -eq 'no:no-header')
  Start-Sleep -Milliseconds 800
  $r = Do_ shutdown -H; Check "arm, then YES: ok, irdash ran irdeck power off --confirmed, and the copy refused to act: not from here, exit 2 ($r)" ($r -match '^ok\|2\|.*power off: not from here' -and $r -notmatch 'dry run|deck page|power off$')
  Start-Sleep -Milliseconds 800
  $r = Do_ shutdown -H; Check "the same YES again: refused, the arm was used up ($r)" ($r -eq 'no:not-armed')
  Start-Sleep -Milliseconds 800
  $r = Do_ confirmarm sleep -H; $r2 = Do_ shutdown -H; Check "an arm for SLEEP does not let SHUT DOWN through ($r2)" ($r -eq 'ok' -and $r2 -eq 'no:not-armed')
  Start-Sleep -Milliseconds 800
  $r = Do_ sleep -H; Check "... but SLEEP itself goes through to irdeck (which, as a copy, does nothing: exit 2) ($r)" ($r -match '^ok\|2\|.*power sleep: not from here')
  Start-Sleep -Milliseconds 800
  # J1 / decision 10: the CONFIRM screen has no count any more; the arm lasts a minute (DeckGuard.ArmMs = 60000)
  $r = Do_ confirmarm shutdown -H; Start-Sleep -Milliseconds 800; $r2 = Do_ shutdown -H -Skew 61000
  Check "arm, YES 61 s later: refused ($r2)" ($r -eq 'ok' -and $r2 -eq 'no:not-armed')
  Start-Sleep -Milliseconds 800
  $r = Do_ confirmarm shutdown -H; Start-Sleep -Milliseconds 800; $r2 = Do_ shutdown -H -Skew 45000
  Check "arm, YES 45 s later: still taken (the screen waits for Peter) ($r2)" ($r -eq 'ok' -and $r2 -match '^ok\|2\|.*power off: not from here')
  $r = Do_ key shutdown -H; $r2 = Do_ key sleep -H; Check "the old one-press path c=key&a=shutdown / sleep is refused ($r, $r2)" ($r -eq 'no' -and $r2 -eq 'no')

  Section '2. kids lock'
  # the same lock file irdeck writes (src\kids.cs): this boot's id and an end time
  $bootSrc = @'
using System; using System.Runtime.InteropServices;
public static class KB {
  [DllImport("ntdll.dll")] static extern int NtQuerySystemInformation(int cls, byte[] info, int len, out int ret);
  [DllImport("kernel32.dll")] static extern void GetSystemTimeAsFileTime(out long t);
  [DllImport("kernel32.dll")] static extern ulong GetTickCount64();
  public static long Id() { byte[] buf = new byte[64]; int ret; int st = NtQuerySystemInformation(3, buf, 48, out ret); if (st != 0) st = NtQuerySystemInformation(3, buf, 64, out ret);
    if (st == 0) { long b = BitConverter.ToInt64(buf, 0); if (b != 0) return b; } long now; GetSystemTimeAsFileTime(out now); long raw = now - (long)GetTickCount64() * 10000L; return raw == 0 ? 0 : raw / 600000000L; }
}
'@
  Add-Type $bootSrc -ErrorAction SilentlyContinue
  $lock = Join-Path $iso 'dash\kids.lock'
  [IO.File]::WriteAllText($lock, "boot=$([KB]::Id())`r`nuntil=$([DateTime]::UtcNow.AddMinutes(5).Ticks)`r`n")
  Start-Sleep -Milliseconds 800
  $r = Do_ confirmarm shutdown -H; $r2 = Do_ shutdown -H
  Check "kids lock on: irdash answers kids (the CONFIRM screen then says KIDS MODE IS ON) ($r2)" ($r -eq 'ok' -and $r2 -eq 'kids')
  $o = (& (Join-Path $iso 'irdeck-cli.exe') power off --confirmed 2>&1 | Out-String).Trim(); $rc = $LASTEXITCODE
  Check "irdeck-cli power off --confirmed with the kids lock, from a copy: exit 2, not from here ($o)" ($rc -eq 2 -and $o -match 'power off: not from here')
  $pw = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs')); $pw = $pw.Substring($pw.IndexOf('static int CmdPower(string[] a)'), $pw.IndexOf('static void DeckToMain(') - $pw.IndexOf('static int CmdPower(string[] a)'))
  Check '... and in the live install the kids lock is still checked before any power step' ($pw.IndexOf('KidsLocked()') -gt 0 -and $pw.IndexOf('KidsLocked()') -lt $pw.IndexOf('Process.Start(psi)'))
  Remove-Item $lock -Force

  Section '3. irdeck refuses everything but the confirmed path'
  $o = (& (Join-Path $iso 'irdeck-cli.exe') power off 2>&1 | Out-String).Trim(); $rc = $LASTEXITCODE
  Check "plain power off (no --confirmed): refused, rc 3 ($o)" ($rc -eq 3 -and $o -match 'refused - only the CONFIRM screen')
  $o = (& (Join-Path $iso 'irdeck-cli.exe') power sleep 2>&1 | Out-String).Trim(); $rc = $LASTEXITCODE
  Check "plain power sleep: refused, rc 3" ($rc -eq 3 -and $o -match 'refused - only the CONFIRM screen')
  [IO.File]::WriteAllText((Join-Path $iso 'keys\keys.map'), "shutdown=power off --confirmed`r`n", (New-Object Text.UTF8Encoding $false))
  Remove-Item (Join-Path $env:TEMP 'irdeck-shutdown.last') -Force -ErrorAction SilentlyContinue
  $log = Join-Path $iso 'irdeck.log'; Remove-Item $log -Force -ErrorAction SilentlyContinue
  $p = Start-Process (Join-Path $iso 'keys\shutdown.exe') -PassThru -WindowStyle Hidden; $p.WaitForExit(20000) | Out-Null
  $t = if (Test-Path $log) { [IO.File]::ReadAllText($log) } else { '' }
  Check 'a key copy (keys\shutdown.exe, even with --confirmed in keys.map) refuses: an old key exe can never end the PC' ($t -match 'power off: refused - only the CONFIRM screen' -and $t -notmatch 'dry run') $t
  Remove-Item (Join-Path $env:TEMP 'irdeck-shutdown.last') -Force -ErrorAction SilentlyContinue
}
finally {
  try { $null = Invoke-WebRequest -UseBasicParsing "http://localhost:$port/api/do?c=quit" -TimeoutSec 3 } catch { }
  try { $proc | Stop-Process -Force -ErrorAction SilentlyContinue } catch { }
}

Section '4b. only the live install acts on the PC (DeckGuard.LiveExe)'
$unit = @'
using System; using IRDeck;
static class U { static int bad;
  static void C(string n, bool ok) { Console.WriteLine((ok ? "ok " : "FAIL ") + n); if (!ok) bad++; }
  static void Main() {
    C("the live folder acts", DeckGuard.LiveExe(@"C:\Users\peter\iRacingDeck", null));
    C("its keys folder acts (trailing slash, other case)", DeckGuard.LiveExe(@"c:\users\PETER\iracingdeck\KEYS\", ""));
    C("PADDOCK_TEST set: nothing acts, even in the live folder", !DeckGuard.LiveExe(@"C:\Users\peter\iRacingDeck", "1") && !DeckGuard.LiveExe(@"C:\Users\peter\iRacingDeck\keys", "1"));
    C("a worktree under the live folder does not act", !DeckGuard.LiveExe(@"C:\Users\peter\iRacingDeck\.claude\worktrees\agent-x", null));
    C("a scratch or TEMP folder does not act", !DeckGuard.LiveExe(@"C:\Users\peter\AppData\Local\Temp\claude\x\scratchpad\man", null) && !DeckGuard.LiveExe(@"C:\Users\peter\AppData\Local\Temp\ird", null));
    C("a folder under keys, a look-alike name, empty: no", !DeckGuard.LiveExe(@"C:\Users\peter\iRacingDeck\keys\x", null) && !DeckGuard.LiveExe(@"C:\Users\peter\iRacingDeck2", null) && !DeckGuard.LiveExe("", null));
    Console.WriteLine("UNIT-DONE " + bad);
  } }
'@
$up = Join-Path $tmp 'live-unit.cs'; $ux = Join-Path $tmp 'live-unit.exe'; New-Item -ItemType Directory -Force $tmp | Out-Null
Set-Content -LiteralPath $up -Value $unit -Encoding ASCII
& $csc -nologo -target:exe "-out:$ux" (Join-Path $root 'src\deckguard.cs') $up | Out-Null
foreach ($l in @(& $ux)) { if ($l -match '^ok ') { $pass++; "  $l" } elseif ($l -match '^FAIL ') { $fail++; "  $l" } }
# a copy of irdeck-cli in a temp folder without PADDOCK_TEST: the folder alone stops it. The dry-run setting stays on as a second net
# (if the live check ever failed, the copy would only log "dry run"), and the check below proves the copy never even got that far
$cp = Join-Path $tmp 'copy'; New-Item -ItemType Directory -Force $cp | Out-Null; Copy-Item (Join-Path $PSScriptRoot '..\.build\ird\irdeck-cli.exe') $cp
$psi = New-Object Diagnostics.ProcessStartInfo((Join-Path $cp 'irdeck-cli.exe'), 'power off --confirmed'); $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
$psi.EnvironmentVariables.Remove('PADDOCK_TEST'); $psi.EnvironmentVariables['PADDOCK_POWER_DRYRUN'] = '1'; $psi.EnvironmentVariables['PADDOCK_KEYMSG_OFF'] = '1'
$pp2 = [Diagnostics.Process]::Start($psi); $po = $pp2.StandardOutput.ReadToEnd(); $null = $pp2.WaitForExit(20000)
Check "a copy in a temp folder (no PADDOCK_TEST) running power off --confirmed: exit 2, not from here, and nothing after it ($($po.Trim() -replace '\r?\n', ' | '))" ($pp2.ExitCode -eq 2 -and $po -match 'power off: not from here' -and $po -notmatch 'dry run|deck page|(?m)^power off\s*$')
$ir = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs'))
$cpw = $ir.Substring($ir.IndexOf('static int CmdPower(string[] a)'), $ir.IndexOf('static void DeckToMain(') - $ir.IndexOf('static int CmdPower(string[] a)'))
Check 'CmdPower: the live check comes before the dry run, the iRacing quit, the Stream Deck kill and every power step' ($cpw -match 'if \(\(ends \|\| c == "lock"\) && !LiveOnly\("power " \+ c\)\) return 2;' -and $cpw.IndexOf('LiveOnly(') -lt $cpw.IndexOf('PADDOCK_POWER_DRYRUN') -and $cpw.IndexOf('LiveOnly(') -lt $cpw.IndexOf('DeckToMain(') -and $cpw.IndexOf('LiveOnly(') -lt $cpw.IndexOf('new ProcessStartInfo("shutdown.exe"') -and $cpw.IndexOf('LiveOnly(') -lt $cpw.IndexOf('LockWorkStation') -and $cpw.IndexOf('LiveOnly(') -lt $cpw.IndexOf('SetSuspendState'))
Check 'Stream Deck kill (DeckToMain), every app start (StartApp), RIG ON, OVERLAYS, the irdashies restart and the CrewChief restart start with the live check' ($ir -match 'static void DeckToMain\(bool startAgain\)\s*\{\s*if \(!LiveOnly\(' -and $ir -match 'static void StartApp\(string proc, string path, bool evenIfRunning, string args\)\s*\{\s*if \(!LiveOnly\(' -and $ir -match 'if \(!pretendNav && !LiveOnly\("rigon"\)\) return 2;' -and $ir -match 'static int CmdOverlays\(\)\s*\{\s*if \(!LiveOnly\(' -and (Get-Content (Join-Path $root 'src\overlays.cs') -Raw) -match 'LiveOnly\("ovl: restart irdashies"\)' -and (Get-Content (Join-Path $root 'src\guest.cs') -Raw) -match 'LiveOnly\("guest: CrewChief name"\)')
$km2 = [IO.File]::ReadAllText((Join-Path $root 'src\keymsg.cs'))
Check 'the live check is DeckGuard.LiveExe on the exe''s own folder and PADDOCK_TEST; a copy outside the live install talks only to a pretend irdash' ($km2 -match 'DeckGuard\.LiveExe\(d, Environment\.GetEnvironmentVariable\("PADDOCK_TEST"\)\)' -and $km2 -match 'if \(!IsLiveExe\(\) && string\.IsNullOrEmpty\(Environment\.GetEnvironmentVariable\("IRDECK_DASH"\)\)\) return;')

Section '4. the real irdash uses the same rules'
$dash = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
Check 'irdash /api/do: W0-2 Gate first (header rule), key shutdown|sleep refused, confirmarm only from this PC with the header, shutdown/sleep through PowerGate.Check, irdeck started with --confirmed' ($dash -match 'dc == "key" && \(da == "shutdown" \|\| da == "sleep"\)' -and $dash -match 'bool ak = here && xpOk && PowerGate\.Arm' -and $dash -match 'PowerGate\.Check\(dc, xpOk, here, KidsLockOn\(\)' -and $dash -match 'bool here = !asPhone;' -and $dash -match 'StartIrdeck\(IRDeck\.DeckGuard\.PowerArgs\(dc\)\)' -and (Get-Content (Join-Path $root 'src\deckguard.cs') -Raw) -match '" power " \+ verb \+ " --confirmed"' -and $dash.IndexOf('Gate.HeaderRefusal(hdr') -lt $dash.IndexOf('PowerGate.Check(dc') -and $dash -notmatch 'method == "OPTIONS" && path == "/api/do"')
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
