# journeys-test.ps1 - J1 (critique-journeys.md): every press answers on the top screen, every press finishes the job.
# OFFLINE: irdeck-cli runs only in forms that cannot touch the sim (--dry, --fake, --dash-only, a dry-run power step), against a
# pretend irdash on a spare port (IRDECK_DASH); nothing reaches the running irdash, the deck, the sim or any window.
#   1. presses irdash runs carry a key id (--key): AI RACE START, SHUT DOWN / SLEEP / LOCK after YES, MY DRIVE and FRIENDS keys,
#      and the message that results reaches /api/keymsg with that key
#   2. RESTART's outcomes: in the car / in the car on the second try / "Restarted · press DRIVE" (amber, rc 0) / did not restart
#   3. the one bring-iRacing-forward step: every key path uses it, irdash is the fallback (/api/focus), no "press again"
#   4. RACE (and SKIP) in a Test Drive start the AI race with the same car and track; RACE after the flag = FINISH
#   5. a doubled EXIT never opens RIG (the add-on in headless Chrome, a pretend Stream Deck app)
#   6. the message lint: every key named in a message exists; no "Ask Claude", no "press again"
#   7. the CONFIRM arm lasts 60 s
#   powershell -ExecutionPolicy Bypass -File tests\journeys-test.ps1 [-NoBrowser]
param([switch]$NoBrowser)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; ''; $s }
function Check($n, $ok, $why) { if ($ok) { $script:pass++; "  ok    $n" } else { $script:fail++; "  FAIL  $n$(if ($why) { ' -> ' + $why })" } }
function Src($p) { [IO.File]::ReadAllText((Join-Path $root $p)) }
function Body($src, $sig) { $i = $src.IndexOf($sig); if ($i -lt 0) { return '' }; $o = $src.IndexOf('{', $i); $d = 0; for ($j = $o; $j -lt $src.Length; $j++) { if ($src[$j] -eq '{') { $d++ } elseif ($src[$j] -eq '}') { $d--; if ($d -eq 0) { return $src.Substring($i, $j - $i + 1) } } }; return '' }
$ir = Src 'src\irdeck.cs'; $km = Src 'src\keymsg.cs'; $td = Src 'src\testdrive.cs'; $act = Src 'src\actions.cs'; $dg = Src 'src\deckguard.cs'
$dash = Src 'dash\src\irdash.cs'; $ail = Src 'dash\src\ailevel.cs'; $mdd = Src 'dash\src\mydrive.cs'; $fore = Src 'src\foreground.cs'

# ---------------------------------------------------------------- build + the pretend irdash
Section '0. build irdeck (no deploy) and a pretend irdash'
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$tmp = Join-Path $env:TEMP ('journeys-test-' + $PID); $iso = Join-Path $tmp 'rig'
New-Item -ItemType Directory -Force (Join-Path $iso 'mydrive'), (Join-Path $iso 'dash') | Out-Null
$null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build-irdeck.ps1') -NoDeploy 2>&1
Check 'irdeck builds' ($LASTEXITCODE -eq 0)
$cli = Join-Path $iso 'irdeck-cli.exe'
Copy-Item (Join-Path $PSScriptRoot '..\.build\ird\irdeck-cli.exe') $cli
# a pretend MY DRIVE choice for the AI race (the real one is never read: the cli's root is this folder)
[IO.File]::WriteAllText((Join-Path $iso 'mydrive\state.ini'), "car=Toyota GR86`r`ntrack=Road Atlanta`r`nlayout=`r`n")
$pretend = @'
using System; using System.IO; using System.Net; using System.Net.Sockets; using System.Text;
static class P {
  // every request line (+ its X-Paddock header) goes to the log file; /api/focus answers 409 "behind" (irdash could not either)
  static void Main(string[] a) {
    string logf = a[0]; TcpListener l = new TcpListener(IPAddress.Loopback, 0); l.Start();
    File.WriteAllText(logf + ".port", ((IPEndPoint)l.LocalEndpoint).Port.ToString());
    while (true) {
      using (TcpClient c = l.AcceptTcpClient()) {
        try {
          NetworkStream ns = c.GetStream(); ns.ReadTimeout = 3000; byte[] buf = new byte[8192]; int n = ns.Read(buf, 0, buf.Length);
          string req = Encoding.ASCII.GetString(buf, 0, n); string first = req.Split('\n')[0].Trim();
          bool xp = req.IndexOf("\nX-Paddock: 1", StringComparison.OrdinalIgnoreCase) >= 0;
          if (first.StartsWith("GET /quit")) return;
          File.AppendAllText(logf, Uri.UnescapeDataString(first.Replace('+', ' ')) + (xp ? " [xp]" : "") + "\r\n");
          bool focus = first.StartsWith("GET /api/focus");
          string body = focus ? "behind" : "ok"; string code = focus ? "409 Conflict" : "200 OK";
          byte[] r = Encoding.ASCII.GetBytes("HTTP/1.1 " + code + "\r\nContent-Type: text/plain\r\nContent-Length: " + body.Length + "\r\nConnection: close\r\n\r\n" + body);
          ns.Write(r, 0, r.Length); ns.Flush();
        } catch { }
      }
    }
  }
}
'@
$pp = Join-Path $tmp 'pretend.cs'; Set-Content -LiteralPath $pp -Value $pretend -Encoding ASCII
$pexe = Join-Path $tmp 'pretend-irdash.exe'
& $csc -nologo -target:exe "-out:$pexe" $pp | Out-Null
Check 'the pretend irdash compiles' ($LASTEXITCODE -eq 0)
$plog = Join-Path $tmp 'requests.log'
$proc = Start-Process $pexe -ArgumentList "`"$plog`"" -PassThru -WindowStyle Hidden
for ($i = 0; $i -lt 50 -and -not (Test-Path "$plog.port"); $i++) { Start-Sleep -Milliseconds 100 }
$port = [int](Get-Content "$plog.port")
$env:IRDECK_DASH = "http://127.0.0.1:$port"
Remove-Item Env:\PADDOCK_KEYMSG_OFF -ErrorAction SilentlyContinue
$env:PADDOCK_POWER_DRYRUN = '1'
$env:PADDOCK_TEST = '1'   # 2026-12-03: nothing run from here ever acts on the PC (power, Stream Deck, app starts: DeckGuard.LiveExe)
function Clear-Log { if (Test-Path $plog) { Remove-Item $plog -Force } }
function Reqs { if (Test-Path $plog) { @(Get-Content $plog -Encoding UTF8) } else { @() } }
function Msgs { @(Reqs | Where-Object { $_ -match '^GET /api/keymsg\?' } | ForEach-Object { if ($_ -match 'key=([^&]*)&kind=(\w+)&text=(.*?)(?:&ms=\d+)? HTTP') { $Matches[1] + '|' + $Matches[2] + '|' + $Matches[3] } }) }
function Ir { $o = & $cli @args 2>&1 | ForEach-Object { "$_" }; Start-Sleep -Milliseconds 150; [pscustomobject]@{ rc = $LASTEXITCODE; out = ($o -join "`n") } }

try {
  # ---------------------------------------------------------------- 1. key ids
  Section '1. presses irdash runs carry a key id, and their words reach the top screen'
  Check 'AI RACE START: irdash runs "--key ai-race airace start" and says "STARTING AI RACE" at once' ($ail -match 'StartArgs = "--key ai-race airace start"' -and (Body $ail 'static bool Start()') -match 'Start\(StartArgs, "STARTING AI RACE"\)' -and (Body $ail 'static bool Start(string args, string first)') -match 'new ProcessStartInfo\(Watch\.IrdeckPath, args\)' -and (Body $ail 'static bool Start(string args, string first)') -match 'KeyMsg\.Set\("ai-race", first, "wait"\)')
  Check 'SHUT DOWN / SLEEP / LOCK after YES: irdash runs DeckGuard.PowerArgs (--key shutdown|sleep|lock ... --confirmed)' ($dash -match 'StartIrdeck\(IRDeck\.DeckGuard\.PowerArgs\(dc\)\)' -and $dg -match '"--key " \+ \(c == "lock"')
  Check 'FRIENDS GET OUT and MY DRIVE GET OUT / RESET CAR / START carry a key id' ($dash -match 'case "getout": args = "--key friends-getout getout"' -and $mdd -match 'fast\.Add\("--key mydrive-getout getout"' -and $mdd -match 'fast\.Add\("--key mydrive-tow tow"' -and $mdd -match 'slow\.Add\("--key mydrive-start mydrive start')
  Check 'irdeck takes --key <id> before the verb: KeyId set, the key-copy flag stays off (a keys.map copy still cannot end the PC)' ($ir -match 'else if \(a\.Length >= 3 && a\[0\] == "--key"\)' -and $ir -match 'KeyId = kid; tag = "\[" \+ kid \+ "\] "' -and $ir -match 'if \(ends && \(KeyFromMap \|\| Array\.IndexOf\(a, "--confirmed"\) < 0\)\)')
  Check 'AI RACE start reports its steps to HOME''s button (MdPhase setup / loading / joining / done / failed)' ($td -match 'MdPhase\("setup"' -and $td -match 'MdPhase\("loading"' -and $td -match 'MdPhase\("joining"' -and $td -match 'MdPhase\("done"' -and $td -match 'MdPhase\("failed", AiStopWords')
  Clear-Log; $r = Ir --key ai-race airace start --dry
  $m = @(Msgs)
  Check "irdeck --key ai-race airace start --dry posts ONE /api/keymsg with key=ai-race ($($m -join ' / '))" (($r.rc -eq 0 -or $r.rc -eq 3) -and $m.Count -eq 1 -and $m[0] -like 'ai-race|*') $r.out
  Clear-Log; $r = Ir --key shutdown power off --confirmed
  $m = @(Msgs)
  Check "the YES run (--key shutdown power off --confirmed) is not refused as a key copy, the top screen hears key=shutdown, and a test copy never acts: exit 2, not from here ($($m -join ' / '))" ($r.rc -eq 2 -and $r.out -match 'power off: not from here' -and $r.out -notmatch 'only the CONFIRM screen|dry run' -and $m.Count -eq 1 -and $m[0] -eq 'shutdown|no|Not from here') $r.out
  Clear-Log; $r = Ir power off
  Check 'a plain "power off" (no --confirmed) is still refused, and says nothing (no key id)' ($r.rc -eq 3 -and $r.out -match 'only the CONFIRM screen' -and (Msgs).Count -eq 0) $r.out
  Clear-Log; $r = Ir airace start --dry
  Check 'without --key the same command stays silent (irdeck-cli, tests)' ( (Msgs).Count -eq 0)
  Clear-Log; $r = Ir --key BAD!id airace start --dry
  Check 'a key id that is not [a-z0-9_-] is ignored (silent), the command still runs' ((Msgs).Count -eq 0 -and $r.out -match 'airace start') $r.out

  # ---------------------------------------------------------------- 2. RESTART
  Section '2. RESTART: RESTARTING at once, GETTING IN once it started over (S2: not "Session restarted"), one more try to get in, then PRESS DRIVE - never "did not work"'
  $cases = @(
    @{ a = @('1', '0', '1'); rc = 0; last = 'restart-race|ok|Restarted · in the car'; what = 'restarted, in the car on the first try' },
    @{ a = @('1', '1', '0'); rc = 0; last = 'restart-race|ok|Restarted · in the car'; what = 'restarted, the first try failed, the second got in' },
    @{ a = @('1', '1', '1'); rc = 0; last = 'restart-race|wait|Restarted · press DRIVE'; what = 'restarted, both tries failed: amber PRESS DRIVE, rc 0 (no beep)' },
    @{ a = @('1', '3', '3'); rc = 0; last = 'restart-race|wait|Restarted · press DRIVE'; what = 'restarted, iRacing stayed behind a window on both tries: still PRESS DRIVE, not a refusal' },
    @{ a = @('0', '0', '0'); rc = 1; last = 'restart-race|no|Restart did not happen'; what = 'the session did not start over: red, says so' })
  foreach ($c in $cases) {
    Clear-Log; $r = Ir --key restart-race restartrace --fake $c.a[0] $c.a[1] $c.a[2]
    $m = @(Msgs)
    $started = $c.a[0] -eq '1'
    $order = $m.Count -ge 1 -and $m[0] -eq 'restart-race|wait|RESTARTING' -and ((-not $started) -or ($m.Count -ge 3 -and $m[1] -eq 'restart-race|wait|GETTING IN'))
    $held = @(Reqs | Where-Object { $_ -match '^GET /api/keymsg\?' -and $_ -match 'text=(RESTARTING|GETTING IN)' }); $held = $held.Count -ge 1 -and @($held | Where-Object { $_ -notmatch '&ms=20000 HTTP' }).Count -eq 0
    Check "$($c.what): rc $($c.rc), says '$($c.last.Split('|')[2])' last ($($m -join ' / '))" ($r.rc -eq $c.rc -and $order -and $held -and $m[-1] -eq $c.last -and -not ($m -match 'did not work')) $r.out
  }
  $rr = Body $ir 'static int CmdRestartRaceBody()'
  Check 'the real key (S2): RESTARTING is said right after the refusing checks (W47-A: a press that is refused never says RESTARTING), again after the car stopped and after the Prev click; GETTING IN the moment it started over, before CmdGo; then RestartFinish; no "Session restarted" left' ($rr.IndexOf('Say("wait", RestartSay, RestartShowMs);') -ge 0 -and $rr.IndexOf('Say("wait", RestartSay, RestartShowMs);') -gt $rr.IndexOf('ONLY AI RACES RESTART') -and ([regex]::Matches($rr, 'Say\("wait", RestartSay, RestartShowMs\)')).Count -eq 3 -and $rr -match 'Say\("wait", RestartGetInSay, RestartShowMs\)' -and $rr.IndexOf('RestartGetInSay') -lt $rr.LastIndexOf('rc = CmdGo()') -and ([regex]::Matches($rr, 'RestartFinish\(')).Count -eq 2 -and $ir -notmatch 'Session restarted' -and $km -notmatch '"Session restarted"')
  Check 'S2: the words are RESTARTING, CAR STOPPING (while the car is waited for), GETTING IN, held 20 s each until the next line; irdash takes ms' ($km -match 'RestartSay = "RESTARTING"' -and $km -match 'RestartStopSay = "CAR STOPPING"' -and $km -match 'RestartGetInSay = "GETTING IN"' -and $km -match 'RestartShowMs = 20000' -and $km -match '"&ms=" \+ showMs' -and (Body $ir 'static int WaitCarStopped(') -match 'if \(tag == "restartrace"\) Say\("wait", RestartStopSay, RestartShowMs\)' -and $dash -match 'KeyMsg\.Set\(kk, kt, kd, kmsN\)')
  $rf = Body $ir 'static int RestartFinish('
  Check 'RestartFinish: one more try (RestartRetryGo: fresh look at the screen), then logs "restart: NOT in the car yet" and returns 0' ($rf -match 'retry\(\)' -and $rf -match 'Log\("restart: NOT in the car yet"\);\s*return 0;' -and (Body $ir 'static int RestartRetryGo()') -match 'return CmdGo\(\)')

  # ---------------------------------------------------------------- 3. bring iRacing forward
  Section '3. one bring-iRacing-forward step for every key, irdash as the fallback'
  $bare = @(Get-ChildItem (Join-Path $root 'src') -Filter *.cs | Select-String -Pattern 'FocusWindow\(SimWindow\(\)\)' | Where-Object { $_.Line -notmatch '^\s*//' -and $_.Line -notmatch '// .*FocusWindow\(SimWindow' } | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
  Check "no key path calls a bare FocusWindow(SimWindow()) any more ($($bare -join ', '))" ($bare.Count -eq 0)
  $front = @(Get-ChildItem (Join-Path $root 'src') -Filter *.cs | Select-String -Pattern 'could not bring the sim to the front' | Where-Object { $_.Line -notmatch 'BringSimForward\(\)\) return Refuse\(|FocusSimFor\(FocusRetryMs\)\) return Refuse\(|"forward: could not bring|Regex|new\[\]' } | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
  Check "every 'could not bring the sim to the front' comes after BringSimForward and says why on the top screen ($($front -join ', '))" ($front.Count -eq 0)
  $bring = Body $fore 'public static string Bring('
  Check 'Fore.Bring tries all four steps in a loop until the time is up: Alt tap, AttachThreadInput, a private hotkey, SwitchToThisWindow' ($bring -match 'AltTap\(h\)' -and $bring -match 'Attach\(h\)' -and $bring -match 'Hotkey\(h, hotVk\)' -and $bring -match 'SwitchToThisWindow\(h, true\)' -and $bring -match 'sw\.ElapsedMilliseconds >= ms')
  Check 'the hotkey step registers F24 (irdeck) / F22 (irdash), always unregisters, and only calls SetForegroundWindow on its own WM_HOTKEY' ($fore -match 'HotVk = 0x87' -and $fore -match 'HotVkDash = 0x85' -and $fore -match 'finally \{ UnregisterHotKey' -and $fore -match 'm\.message == WM_HOTKEY')
  $bsf = Body $ir 'static bool BringSimForward(int ms)'
  Check 'BringSimForward: Fore.Bring for 3 s, then asks irdash (/api/focus?w=sim), then checks the window really is in front' ($bsf -match 'Fore\.Bring\(h, ms, Fore\.HotVk\)' -and $bsf -match 'AskDashForward\("sim"\)' -and $bsf -match 'Fore\.InFront\(SimWindow\(\)\)' -and $ir -match 'const int FocusRetryMs = 3000;' -and $ir -match 'static bool FocusSimFor\(int ms\) \{ return BringSimForward\(ms\); \}')
  Check 'GET OUT, QUIT TO MENU, chat, SAVE SPOT / BACK TO SPOT / PAUSE and GO use it (GO never clicks while iRacing is behind)' ((Body $ir 'static int CmdGetOut()') -match 'BringSimForward\(\)' -and (Body $act 'static int CmdQuitMain()') -match 'BringSimForward\(\)' -and $ir -match 'if \(!BringSimForward\(\)\) return Refuse\("chat say' -and ([regex]::Matches((Src 'src\spot.cs'), 'BringSimForward\(\)')).Count -eq 3 -and (Body $ir 'static int CmdGo()') -match 'if \(!Fore\.InFront\(SimWindow\(\)\) && !BringSimForward\(1500\)\) \{ Thread\.Sleep\(500\); continue; \}')
  $fr = $dash.Substring([Math]::Max(0, $dash.IndexOf('path == "/api/focus"')), 1600)
  Check 'irdash /api/focus: this PC only, X-Paddock, only the sim or the iRacing app window, Fore.Bring with its own hotkey' ($dash -match 'path == "/api/focus"' -and $fr -match '!local \|\| asPhone \|\| string\.IsNullOrEmpty\(fxp\)' -and $fr -match 'fw == "ui"' -and $fr -match 'fw == "sim"' -and $fr -match 'IRDeck\.Fore\.Bring\(fh, 2000, IRDeck\.Fore\.HotVkDash\)' -and (Src 'dash\build.ps1') -match 'foreground\.cs' -and (Src 'build-irdeck.ps1') -match 'foreground\.cs')
  Clear-Log; $r = Ir forward --dash-only
  $q = @(Reqs | Where-Object { $_ -match '^GET /api/focus' })
  Check "the fallback request: GET /api/focus?w=sim with X-Paddock: 1 ($($q -join ' / '))" ($q.Count -eq 1 -and $q[0] -match '^GET /api/focus\?w=sim HTTP' -and $q[0] -match '\[xp\]$' -and $r.out -match 'irdash says 409 behind') $r.out
  Check 'the words come only after all of that, and never say "press again"' ($km -match 'NotInFrontWords = "IRACING BEHIND ANOTHER WINDOW"' -and @([regex]::Matches($km, 'new\[\] \{ @"(?:[^"]|"")*", "\w+", "([^"]*)" \}') | Where-Object { $_.Groups[1].Value -match 'press again' }).Count -eq 0 -and $km -match 'MovingWords = "CAR STILL MOVING · 15 S"')

  # ---------------------------------------------------------------- 4. RACE in a Test Drive, FINISH after the flag
  Section '4. RACE (and SKIP) in a Test Drive start the AI race; RACE after the flag finishes'
  $r = Ir to-the-race --fake '0:Testing' 0 0 1
  Check 'to-the-race --fake: a Test Drive -> AI RACE with the same car and track (no refusal)' ($r.rc -eq 0 -and $r.out -match 'to-the-race \(fake\): AI RACE with the same car and track') $r.out
  $r = Ir to-the-race --fake '0:Practice,1:Qualify,2:Race' 2 1 0 5
  Check 'to-the-race --fake: an AI race at the checkered flag (SessionState 5) -> FINISH (menu, then REVIEW)' ($r.rc -eq 0 -and $r.out -match 'FINISH \(menu, then REVIEW\)') $r.out
  $r = Ir to-the-race --fake '0:Practice,1:Race' 1 0 0 6
  Check 'to-the-race --fake: an official race in cool-down (6) -> FINISH too' ($r.out -match 'FINISH') $r.out
  $r = Ir to-the-race --fake '0:Practice,1:Qualify,2:Race' 2 1 0 4
  Check 'to-the-race --fake: the race still running (4) -> not FINISH (RACE NOW gets him in, as before)' ($r.out -match 'RACE NOW' -and $r.out -notmatch 'FINISH') $r.out
  $ttr = Body $ir 'static int CmdToTheRace(string[] a)'
  Check 'the real key: the same plan (DeckRules.ToTheRacePlan with RaceOver), airace -> TestDriveToAiRace, finish -> FinishToReview; no "has no race" refusal left' ($ttr -match 'DeckRules\.ToTheRacePlan\(s\.Ai, DeckRules\.RaceAhead\(s\.Sessions\.ToArray\(\), s\.Num\), test, DeckRules\.RaceOver\(s\.Type, s\.State\)\)' -and $ttr -match 'if \(plan == "airace"\) return TestDriveToAiRace\(s\)' -and $ttr -match 'if \(plan == "finish"\) return FinishToReview\(\)' -and $ttr -notmatch 'has no race')
  $tda = Body $ir 'static int TestDriveToAiRace('
  Check 'Test Drive -> AI race: the car and track of the session now (MdCurrent), leaves with QUIT TO MENU, waits for the sim to close, then the AI RACE start path' ($tda -match 'MdCurrent\(\) \?\? AiCombo\(\)' -and $tda -match 'CmdQuitMain\(\)' -and $tda -match 'iRacingSim64DX11' -and $tda -match 'CmdAiraceStart\(false\)' -and $tda.IndexOf('CmdQuitMain()') -lt $tda.IndexOf('CmdAiraceStart(false)') -and $tda -match 'MarkStart\("airace start"\)')
  Check '... and MY DRIVE''s pick (what DRIVE starts, irdash''s one place) is not changed: the car and track are an in-memory override only' ($tda -match 'aiComboOverride = c;' -and $tda -match 'finally \{ aiComboOverride = null; \}' -and $tda -notmatch 'MdSet|MdWrite|MdUpdate|"pick"' -and $td -match 'if \(aiComboOverride != null\) return aiComboOverride;')
  $sk = Body $ir 'static int CmdSkip()'
  Check 'SKIP in a Test Drive does the same (the AI race) and never quits to the menu by itself' ($sk -match 'testSession && !s0\.Ai\) \{ Log\("skip: [^"]*"\); return TestDriveToAiRace\(s0\); \}' -and $sk -notmatch 'CmdQuitMain')
  $fin = Body $ir 'static int FinishToReview()'
  Check 'FINISH: QUIT TO MENU, then the top screen''s REVIEW page (/api/nav?to=review), and says so' ($fin -match 'CmdQuitMain\(\)' -and $fin -match 'NavTo\("review"\)' -and $fin -match 'to-the-race: finish - back at the menu' -and $km -match 'to-the-race: finish - back at the menu", "ok", "Race over · REVIEW open"')

  # ---------------------------------------------------------------- 6. message lint
  Section '6. the message lint: every key a message names exists'
  $lay = Get-Content (Join-Path $root 'deck\layout.json') -Raw -Encoding UTF8 | ConvertFrom-Json
  $labels = New-Object System.Collections.Generic.HashSet[string]
  foreach ($pn in $lay.pages.PSObject.Properties.Name) { foreach ($k in $lay.pages.$pn) { $w = (@($k.label) -join ' ').Trim().ToUpperInvariant(); if ($w) { $null = $labels.Add($w) } } }
  # the add-on screens' own keys (START on AI RACE, YES on CONFIRM, ...): quoted capital words in the add-on and the AI LEVEL key list
  foreach ($t in @((Src 'deck-intro\plugin.html'), $ail)) { foreach ($x in [regex]::Matches($t, "['""]([A-Z][A-Z0-9 ]{1,20})['""]")) { $null = $labels.Add($x.Groups[1].Value.Trim()) } }
  # the words the top screen shows: SayTable rows, Say / SayNo / Refuse words, the *Words constants, irdash's KeyMsg.Set lines
  $words = @()
  $words += @([regex]::Matches($km, 'new\[\] \{ @"(?:[^"]|"")*", "\w+", "([^"]*)" \}') | ForEach-Object { $_.Groups[1].Value })
  foreach ($f in Get-ChildItem (Join-Path $root 'src') -Filter *.cs) {
    $t = [IO.File]::ReadAllText($f.FullName)
    $words += @([regex]::Matches($t, '\bSay\("\w+", "([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    $words += @([regex]::Matches($t, '\bSayNo\("([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    $words += @([regex]::Matches($t, '\bRefuse\("[^"]*",\s*"([^"]+)"\)') | ForEach-Object { $_.Groups[1].Value })
    $words += @([regex]::Matches($t, 'const string \w+Words = "([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
  }
  $words += @([regex]::Matches((Body $td 'static string AiStopWords('), 'return "([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
  foreach ($t in @($dash, $ail)) { $words += @([regex]::Matches($t, 'KeyMsg\.Set\([^,]+, "([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) }
  $ok = @('PC', 'AC', 'AI', 'MB', 'GB', 'KB', 'OK', 'UI', 'TV', 'FFB', 'SDK', 'IR', 'NEXT', 'NEXT AI RACE', 'L', 'CAR STOPPING', 'IRACING APP PAUSED')   # not keys: units and short names; S2: RESTART's CAR STOPPING is a state, like RESTARTING and GETTING IN; W9-A: IRACING APP PAUSED is the app's state (AiStopWords)
  $bad = @()
  foreach ($w in $words) {
    # W24-B: a label is all caps, so only the key it names is checked: the words after PRESS ("PRESS SAVE SPOT FIRST" -> SAVE SPOT)
    $scan = if ($w -ceq $w.ToUpperInvariant()) { [regex]::Matches($w, 'PRESS ([A-Z][A-Z0-9]*(?: [A-Z][A-Z0-9]*)*?)(?= AGAIN| FIRST|$)') } else { [regex]::Matches($w, '\b[A-Z][A-Z0-9]+(?: [A-Z][A-Z0-9]+)*\b') }
    foreach ($x in $scan) {
      $p = if ($x.Groups.Count -gt 1) { $x.Groups[1].Value } else { $x.Value }
      if ($ok -contains $p) { continue }
      $hit = $labels.Contains($p) -or @($labels | Where-Object { $_ -like "*$p*" }).Count -gt 0
      if (-not $hit) { $bad += "$p (in '$w')" }
    }
  }
  Check "every capitalised key word in the messages ($($words.Count) of them) is a real key ($($bad.Count) not: $($bad -join '; '))" ($words.Count -ge 60 -and $bad.Count -eq 0)
  $claude = @($words | Where-Object { $_ -match 'Ask Claude' })
  $again = @($words | Where-Object { $_ -match 'press again|Press AI RACE' })
  Check "no message says 'Ask Claude' ($($claude -join '; '))" ($claude.Count -eq 0)
  Check "no message says 'press again' or names AI RACE as the key that starts ($($again -join '; '))" ($again.Count -eq 0)
  Check 'the AI race''s stop words are short and name nothing to ask (AiStopWords), the big update says its size' ($td -match 'case "UPDATE NEEDED": return "IRACING NEEDS UPDATE" \+ size;' -and $td -match 'SayNo\(AiStopWords\(code, reason\)\)')
  Check 'HOME in a session says NOT DURING A SESSION' ($km -match '@"rigon: a session is running", "wait", "NOT DURING A SESSION"')

  # ---------------------------------------------------------------- 7. CONFIRM arm
  Section '7. the CONFIRM arm lasts a minute (the screen has no count any more, decision 10)'

  # ---------------------------------------------------------------- 8. W47-A: an official race is never touched by a key that is only for fun
  Section '8. W47-A: an official race refuses FRIENDS, KIDS, PAUSE, LOCK, GET OUT / RESET CAR before the green, an early TO RACE finish; a loading sim refuses DRIVE and OFFICIAL'
  $dot = [string][char]0xB7
  $fxFile = Join-Path $tmp 'session-fixture.txt'
  # a pretend session (PADDOCK_TEST=1 only): telemetry numbers, then the session info the way iRacing publishes it
  function Fx([int]$state, [int]$official, [string]$type = 'Race', [double]$speed = 0, [int]$pit = 0, [int]$ai = 0, [string]$evt = 'Race') {
    $num = @{ 'Practice' = 0; 'Open Qualify' = 1; 'Race' = 2 }[$type]
    $y = "WeekendInfo:`n TrackName: road america`n EventType: $evt`n Official: $official`n"
    if ($ai) { $y += "DriverInfo:`n Drivers:`n - CarIsAI: 1`n" }
    $y += "SessionInfo:`n Sessions:`n - SessionNum: 0`n   SessionType: Practice`n - SessionNum: 1`n   SessionType: Open Qualify`n - SessionNum: 2`n   SessionType: Race`n"
    Set-Content -LiteralPath $fxFile -Value ("state=$state`nnum=$num`nspeed=$speed`nontrack=1`nonpit=$pit`n---`n" + $y) -Encoding ASCII
    $env:PADDOCK_SESSION_FIXTURE = $fxFile
  }
  function FxOff { Remove-Item Env:\PADDOCK_SESSION_FIXTURE -ErrorAction SilentlyContinue }
  function Last { $m = @(Msgs); if ($m.Count) { $m[-1] } else { '' } }
  # before the green (warmup 2, parade laps 3) of an official Race: GET OUT and RESET CAR refuse, nothing sent
  foreach ($st in 2, 3) {
    Fx $st 1; Clear-Log; $r = Ir --key getout getout
    Check "official Race, SessionState ${st}: GET OUT refused NOT BEFORE THE GREEN, rc 3 ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'getout|no|NOT BEFORE THE GREEN' -and $r.out -match 'getout: refused - not before the green flag') $r.out
    Clear-Log; $r = Ir --key tow tow
    Check "official Race, SessionState ${st}: RESET CAR refused NOT BEFORE THE GREEN, rc 3 ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'tow|no|NOT BEFORE THE GREEN') $r.out
  }
  foreach ($c in @(@{ s = 4; o = 1; t = 'Race'; w = 'official Race at the green (state 4)' }, @{ s = 3; o = 1; t = 'Open Qualify'; w = 'official Qualify in state 3' }, @{ s = 3; o = 1; t = 'Practice'; w = 'official Practice in state 3' }, @{ s = 3; o = 0; t = 'Race'; w = 'an AI / Test race (Official: 0) in state 3' })) {
    Fx $c.s $c.o $c.t; Clear-Log; $r = Ir --key getout getout
    Check "$($c.w): GET OUT is not refused as before-the-green (the test copy then finds no real sim: rc 3 'no sim session')" ((Last) -notlike '*NOT BEFORE THE GREEN*' -and $r.out -notmatch 'not before the green' -and $r.out -match 'getout: no sim session running') $r.out
    Clear-Log; $r = Ir --key tow tow
    Check "$($c.w): RESET CAR is not refused as before-the-green" ((Last) -notlike '*NOT BEFORE THE GREEN*' -and $r.out -notmatch 'not before the green') $r.out
  }
  # KIDS and FRIENDS (every guest command): refused in an official session, nothing locked, no state file touched
  Fx 4 1; Clear-Log; $r = Ir --key kids kids on
  Check "official: KIDS refused NOT IN AN OFFICIAL RACE, nothing locked ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'kids|no|NOT IN AN OFFICIAL RACE' -and $r.out -notmatch 'kids: locked') $r.out
  Clear-Log; $r = Ir --key kids kids
  Check "official: the plain KIDS key (a toggle while unlocked) is refused too ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'kids|no|NOT IN AN OFFICIAL RACE') $r.out
  Check 'official: guest off, restore and voice are never refused in the source (a wheel left light by a guest drive must come back)' ((Get-Content "$root\src\guest.cs" -Raw) -match 'if \(v0 != "off" && v0 != "restore" && v0 != "voice" && SessOfficial\(\)\) return Refuse') ''
  Clear-Log; $r = Ir --key friends guest voice
  Check "W50 official: guest voice is not refused (Guest.Tick runs it every 15 s) ($(Last))" ($r.rc -eq 0 -and (Last) -ne 'friends|no|NOT IN AN OFFICIAL RACE') $r.out
  foreach ($g in @('on', 'hold', 'next', 'car')) {
    Clear-Log; $r = Ir --key friends guest $g
    Check "official: guest $g refused NOT IN AN OFFICIAL RACE, friends mode not switched on ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'friends|no|NOT IN AN OFFICIAL RACE' -and $r.out -notmatch 'friends mode on') $r.out
  }
  Clear-Log; $r = Ir --key pause pause
  Check "official: PAUSE refused NO PAUSE $dot OFFICIAL RACE, nothing sent ($(Last))" ($r.rc -eq 3 -and (Last) -eq "pause|no|NO PAUSE $dot OFFICIAL RACE" -and $r.out -match 'pause: refused - an official race is on') $r.out
  Fx 4 0 'Race' 0 0 0 'Test'; Clear-Log; $r = Ir --key pause pause
  Check "a Test Drive: PAUSE is not refused as an official race (this copy then finds no real sim) ($(Last))" ($r.out -notmatch 'official race' -and $r.out -match 'pause: refused - iRacing is not in a session') $r.out
  # LOCK: any session
  foreach ($c in @(@{ o = 1; ev = 'Race'; w = 'an official race' }, @{ o = 0; ev = 'Test'; w = 'a Test Drive' })) {
    Fx 4 $c.o 'Race' 0 0 0 $c.ev; Clear-Log; $r = Ir --key lock power lock --confirmed
    Check "$($c.w): LOCK refused NOT DURING A SESSION, Windows not locked ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'lock|no|NOT DURING A SESSION' -and $r.out -match 'power lock: refused - a session is on') $r.out
  }
  FxOff; Clear-Log; $r = Ir --key lock power lock --confirmed
  Check "no session: LOCK is not refused as a session (the test copy stops at 'not from here': PADDOCK_TEST) ($(Last))" ($r.out -notmatch 'refused - a session is on' -and $r.out -match 'power lock: not from here') $r.out
  # TO RACE's finish (--dry says it without doing it): the leader's flag with him racing refuses; his own flag lets it through
  $fin = @(
    @{ s = 5; sp = 40; pit = 0; o = 1; ai = 0; ev = 'Race'; ok = $false; w = 'official, checkered (5), car at 40 m/s' },
    @{ s = 5; sp = 2.0; pit = 0; o = 1; ai = 0; ev = 'Race'; ok = $false; w = 'official, checkered (5), car at 2.0 m/s' },
    @{ s = 5; sp = 0.4; pit = 0; o = 1; ai = 0; ev = 'Race'; ok = $true; w = 'official, checkered (5), car stopped' },
    @{ s = 5; sp = 30; pit = 1; o = 1; ai = 0; ev = 'Race'; ok = $true; w = 'official, checkered (5), on pit road' },
    @{ s = 6; sp = 40; pit = 0; o = 1; ai = 0; ev = 'Race'; ok = $true; w = 'official, cool-down (6)' },
    @{ s = 5; sp = 40; pit = 0; o = 0; ai = 1; ev = 'Race'; ok = $true; w = 'an AI race (Official: 0), checkered, car at 40 m/s' })
  foreach ($c in $fin) {
    Fx $c.s $c.o 'Race' $c.sp $c.pit $c.ai $c.ev; Clear-Log; $r = Ir --key to-the-race to-the-race --dry
    if ($c.ok) { Check "TO RACE finish, $($c.w): allowed (the dry run says FINISH) ($(Last))" ($r.rc -eq 0 -and $r.out -match 'to-the-race --dry: Race -> FINISH' -and (Last) -notlike '*FINISH YOUR LAP*') $r.out }
    else { Check "TO RACE finish, $($c.w): refused FINISH YOUR LAP, nothing quit ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'to-the-race|no|FINISH YOUR LAP' -and $r.out -match 'to-the-race: refused - his own flag has not come yet') $r.out }
  }
  FxOff
  # the sim process runs but the SDK is not connected: DRIVE and OFFICIAL say IRACING LOADING and start / move nothing
  $env:PADDOCK_PRETEND_SIM_LOADING = '1'
  Clear-Log; $r = Ir smart --dry
  Check 'a loading sim: the get-in plan is "loading" (a dry look)' ($r.out -match 'get in plan = loading') $r.out
  Clear-Log; $r = Ir --key drive smart
  Check "a loading sim: DRIVE refused IRACING LOADING, no Test Drive started ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'drive|no|IRACING LOADING' -and $r.out -match 'smart: refused - iRacing is loading' -and $r.out -notmatch 'starting|testdrive|mydrive') $r.out
  Clear-Log; $r = Ir --key official official
  Check "a loading sim: OFFICIAL refused IRACING LOADING before it touches the iRacing screen ($(Last))" ($r.rc -eq 3 -and (Last) -eq 'official|no|IRACING LOADING' -and $r.out -match 'official: refused - iRacing is loading' -and $r.out -notmatch 'opening the rig') $r.out
  Remove-Item Env:\PADDOCK_PRETEND_SIM_LOADING -ErrorAction SilentlyContinue
  # every new log line has its word in the table (and the lines a generic row could grab first do not)
  $kmt = Src 'src\keymsg.cs'
  Check 'the SayTable has a row for each new refusal line, placed before the generic rows (still moving / has no / press HOME)' ($kmt.IndexOf('refused - an official race is on') -lt $kmt.IndexOf('did not stop|never stopped|still moving') -and $kmt.IndexOf('refused - iRacing is loading') -lt $kmt.IndexOf('is not in the list|has no ') -and $kmt.IndexOf('the window over iRacing') -lt $kmt.IndexOf('press HOME"'))
  Check 'DeckGuard.ArmMs = 60000' ($dg -match 'public const int ArmMs = 60000;')

  # ---------------------------------------------------------------- 5. doubled EXIT, in the add-on
  Section '5. a doubled EXIT never opens RIG'
  $ph = Src 'deck-intro\plugin.html'
  Check 'the add-on: an opener key is deaf for 1.1 s after it appears on a native page change; the wrong "no opener sits at 7,3" comment is gone' ($ph -match 'const OPENER_DEAF_MS = 1100;' -and $ph -match 'if \(keyScreen && openerDeaf\(e\.context\)\)' -and $ph -notmatch 'no opener sits at 7,3 any more')
  if ($NoBrowser) { Check 'headless part skipped (-NoBrowser)' $true }
  else {
    . (Join-Path $PSScriptRoot 'deck-harness.ps1')
    $html = Join-Path $tmp 'journeys-harness.html'
    $url = Build-DeckHarness (Join-Path $root 'deck-intro\plugin.html') $html
    $h = [IO.File]::ReadAllText($html)
    # MAIN's RIG opener at 7,3 (the cell of EXIT on MORE and LEAVE); the pretend app never reaches the real irdash
    $h = $h.Replace("OPEN.push(['k-shutdown'", "OPEN.push(['k-rig', 'com.peter.rigintro.rig', 7, 3], ['k-shutdown'").Replace("return realFetch(url, opt);", "return Promise.resolve(new Response('{}', { headers: { 'Content-Type': 'application/json' } }));")
    [IO.File]::WriteAllText($html, $h, (New-Object Text.UTF8Encoding($false)))
    $fx = @{ '/guest' = @{}; '/overlays' = @{ onCount = 0; widgets = @(); presets = @() }; '/replay' = @{ ready = $false }; '/doctor' = @{}; '/showcase' = @{ seq = 0; play = $false; driving = $false }
      '/mydrive' = @{}; '/sound' = @{ ready = $false }; '/debrief/state' = @{ open = $false }; '/ac' = @{ connected = $false }; '/api/rec/races' = @{ freeGb = 1; races = @() } }
    $b = Start-DeckBrowser 9383
    try {
      $page = New-DeckPage $b $url -Hidden
      Start-Sleep -Milliseconds 600
      Start-DeckAddon $page $fx
      Start-Sleep -Seconds 3
      function RigNavs { [int](Invoke-DeckJs $page "__sd.fetchLog.filter(f => /\/api\/nav\?to=rig/.test(f.u)).length") }
      $n0 = RigNavs
      # EXIT on MORE (a native page key): MAIN's keys appear again; the deck's repeat of that EXIT press lands on 7,3 900 ms later
      $null = Invoke-DeckJs $page "(async () => { __sd.show('main'); await __sd.sleep(900); __sd.pressOpener('rig'); await __sd.sleep(300); return 1; })()"
      $n1 = RigNavs
      Check "a press on RIG 900 ms after MAIN came back (a doubled EXIT) opens nothing ($($n1 - $n0) RIG requests)" ($n1 -eq $n0)
      $null = Invoke-DeckJs $page "(async () => { await __sd.sleep(400); __sd.pressOpener('rig'); await __sd.sleep(300); return 1; })()"
      $n2 = RigNavs
      Check "a real RIG press 1.6 s after the page change opens RIG ($($n2 - $n1) request)" ($n2 -eq $n1 + 1)
    }
    finally { Stop-DeckBrowser $b }
  }
}
finally {
  try { $null = Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$port/quit" -TimeoutSec 2 } catch { }
  try { if (-not $proc.HasExited) { $proc | Stop-Process -Force } } catch { }
  Remove-Item Env:\IRDECK_DASH -ErrorAction SilentlyContinue; Remove-Item Env:\PADDOCK_POWER_DRYRUN -ErrorAction SilentlyContinue; Remove-Item Env:\PADDOCK_TEST -ErrorAction SilentlyContinue
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
''
"$pass ok, $fail FAIL"
if ($fail) { exit 1 }
