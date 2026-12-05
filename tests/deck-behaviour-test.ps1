# One-press deck keys (2026-10-23): GET IN from any state, GET OUT waits for the car, RESTART in one press, NEXT SESSION / RACE NOW,
# the chat repeat guard, OFFICIAL as a hyperlink, the damage-switch fallback and kids mode that works while the sim runs.
# Offline: it compiles src\deckrules.cs on its own and runs every rule, reads the source for what the keys must do, and runs the
# irdeck CLI only in forms that cannot touch the sim (no session -> refusals, --dry, --fake). No clicks, no keys, no sim.
#   powershell -ExecutionPolicy Bypass -File tests\deck-behaviour-test.ps1
param([switch]$NoCli)   # -NoCli: stop before section 6 (it builds irdeck and runs irdeck-cli, which a builder worktree must not)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; Write-Host $s }
function Check($n, $yes, $why) { if ($yes) { $script:pass++; Write-Host "  ok    $n" } else { $script:fail++; Write-Host "  FAIL  $n$(if ($why) { ' -> ' + $why })" } }
function Src($p) { [IO.File]::ReadAllText((Join-Path $root $p)) }
function Body($src, $sig) {   # from a method signature to the next 8-space-indented member
  $i = $src.IndexOf($sig); if ($i -lt 0) { return '' }
  $m = [regex]::Match($src.Substring($i + $sig.Length), "\r?\n        (static|// ----|const)")
  if ($m.Success) { return $src.Substring($i, $sig.Length + $m.Index) }
  return $src.Substring($i)
}
$ir = Src 'src\irdeck.cs'; $kids = Src 'src\kids.cs'; $td = Src 'src\testdrive.cs'; $rules = Src 'src\deckrules.cs'

# ---------------------------------------------------------------- 1. the rules, compiled and run
Section '1. the pure rules (src\deckrules.cs compiled on its own)'
$tmp = Join-Path $env:TEMP ('deck-behaviour-' + $PID)
New-Item -ItemType Directory -Force $tmp | Out-Null
$driver = Join-Path $tmp 'driver.cs'; $exe = Join-Path $tmp 'driver.exe'
@'
using System;
using System.Globalization;
using IRDeck;
class Driver {
  static bool B(string s) { return s == "1" || s == "true"; }
  static string S(string s) { return s == "<empty>" ? "" : s; }
  static void Main(string[] a) {
    CultureInfo c = CultureInfo.InvariantCulture;
    switch (a[0]) {
      case "plan": Console.WriteLine(DeckRules.GetInPlan(B(a[1]), B(a[2]), B(a[3]), B(a[4]), B(a[5]))); break;
      case "stop": Console.WriteLine(DeckRules.StopWait(B(a[1]), double.Parse(a[2], c), int.Parse(a[3]), int.Parse(a[4]))); break;
      case "kids": { string[] w = new string[a.Length - 1]; Array.Copy(a, 1, w, 0, w.Length); Console.WriteLine(DeckRules.KidsAllows(w)); break; }
      case "hook": Console.WriteLine(DeckRules.HookPasses(uint.Parse(a[1], c), B(a[2]), B(a[3]))); break;
      case "chat": Console.WriteLine(DeckRules.ChatIsRepeat(S(a[1]).Replace("<T>", "\t"), a[2], long.Parse(a[3], c), int.Parse(a[4]))); break;
      case "stamp": Console.WriteLine(DeckRules.ChatStamp(a[1], long.Parse(a[2], c)).Replace("\t", "<T>")); break;
      case "stilldue": Console.WriteLine(DeckRules.SecondNextStillDue(int.Parse(a[1]), int.Parse(a[2]), B(a[3]))); break;
      case "next": Console.WriteLine(DeckRules.SecondNextDue(B(a[1]), int.Parse(a[2]), int.Parse(a[3]), B(a[4]), a.Length > 5 ? int.Parse(a[5]) : 1)); break;
      case "qual": Console.WriteLine(DeckRules.IsQualify(a[1])); break;
      case "race": Console.WriteLine(DeckRules.IsRaceType(S(a[1]))); break;
      case "ahead": Console.WriteLine(DeckRules.RaceAhead(S(a[1]).Length == 0 ? new string[0] : a[1].Split('|'), int.Parse(a[2]))); break;
      case "totherace": Console.WriteLine(DeckRules.ToTheRacePlan(B(a[1]), B(a[2]), a.Length > 3 && B(a[3]))); break;
      case "chain": { int h; string p = DeckRules.ChainPlan(a[1].Split('|'), int.Parse(a[2]), B(a[3]), out h); Console.WriteLine(p + " " + h); break; }
      case "chainend": { int h; string p = DeckRules.ChainPlan(a[1].Split('|'), int.Parse(a[2]), B(a[3]), out h); Console.WriteLine("[" + DeckRules.ChainEndWords(p, h) + "]"); break; }
      case "bar": Console.WriteLine(DeckRules.BarReady(B(a[1]), B(a[2]), B(a[3]), int.Parse(a[4]), int.Parse(a[5]))); break;
      case "drive": Console.WriteLine(DeckRules.DriveReady(int.Parse(a[1]), int.Parse(a[2]), int.Parse(a[3]))); break;
      case "official": Console.WriteLine(DeckRules.IsOfficialInfo(a[1].Replace("<N>", "\n"))); break;
      case "green": Console.WriteLine(DeckRules.BeforeGreen(B(a[1]), S(a[2]), int.Parse(a[3]))); break;
      case "finish": Console.WriteLine(DeckRules.FinishAllowed(B(a[1]), int.Parse(a[2]), double.Parse(a[3], c), B(a[4]))); break;
    }
  }
}
'@ | Set-Content -LiteralPath $driver -Encoding ASCII
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" -nologo -target:exe "-out:$exe" (Join-Path $root 'src\deckrules.cs') $driver
if ($LASTEXITCODE -ne 0) { throw 'could not compile src\deckrules.cs standalone' }
function Rule { (& $exe @args | Out-String).Trim() }

# GET IN plan: ui, simProcess, session, onTrack, startedRecently
Check 'GET IN: in the car -> already' ((Rule plan 1 1 1 1 0) -eq 'already')
Check 'GET IN: session screen, car not on track -> go (press Drive)' ((Rule plan 1 1 1 0 0) -eq 'go')
Check 'GET IN: a session with a replay behind it is still go (the replay no longer says WAIT)' ((Rule plan 1 1 1 0 0) -eq 'go')
Check 'GET IN: no sim at all, UI open -> start the last drive' ((Rule plan 1 0 0 0 0) -eq 'start')
Check 'GET IN: sim loading after a start a moment ago -> wait-load, never a second start' ((Rule plan 1 1 0 0 1) -eq 'wait-load')
Check 'GET IN: iRacing app not open -> open it first' ((Rule plan 0 0 0 0 0) -eq 'open-then-start')
Check 'GET IN: recent start mark but no sim process does not wait' ((Rule plan 1 0 0 0 1) -eq 'start')
# W47-A (findings-pass-38): the pure rules behind the official-race refusals
Check 'W47-A GET IN: sim process up, no session, no recent start -> loading (refused: IRACING LOADING), never a Test Drive start' ((Rule plan 1 1 0 0 0) -eq 'loading' -and (Rule plan 0 1 0 0 0) -eq 'loading')
Check 'W47-A official: "Official: 1" under WeekendInfo is an official session; 0, a missing line and an empty text are not' ((Rule official 'WeekendInfo:<N> TrackName: road america<N> Official: 1<N> EventType: Race<N>') -eq 'True' -and (Rule official 'WeekendInfo:<N> Official: 0<N> EventType: Test<N>') -eq 'False' -and (Rule official 'WeekendInfo:<N> EventType: Test<N>') -eq 'False' -and (Rule official 'x') -eq 'False' -and (Rule official 'WeekendInfo:<N> Official: 10<N>') -eq 'False')
Check 'W47-A before the green: W50: only an official RACE in state 1 (gridding), 2 (warmup) or 3 (parade laps) refuses GET OUT / RESET CAR' ((Rule green 1 Race 2) -eq 'True' -and (Rule green 1 Race 3) -eq 'True' -and (Rule green 1 Race 4) -eq 'False' -and (Rule green 1 Race 1) -eq 'True' -and (Rule green 1 Race 0) -eq 'False' -and (Rule green 1 Race 5) -eq 'False' -and (Rule green 1 'Open Qualify' 3) -eq 'False' -and (Rule green 1 Practice 2) -eq 'False' -and (Rule green 0 Race 3) -eq 'False')
Check 'W47-A TO RACE finish in an official race: his own flag only (cool-down 6, or checkered 5 with the car stopped or on pit road); the leader''s flag with him racing refuses' ((Rule finish 1 6 40 0) -eq 'True' -and (Rule finish 1 5 0.5 0) -eq 'True' -and (Rule finish 1 5 40 1) -eq 'True' -and (Rule finish 1 5 40 0) -eq 'False' -and (Rule finish 1 5 2.0 0) -eq 'False' -and (Rule finish 1 4 0 0) -eq 'False')
Check 'W47-A TO RACE finish outside an official race keeps the old rule (a Test Drive or an AI race finishes whenever it is over)' ((Rule finish 0 5 40 0) -eq 'True' -and (Rule finish 0 6 0 0) -eq 'True')

# waiting for a rolling car: inCar, speed, elapsedMs, limitMs
Check 'GET OUT wait: stopped car -> go on' ((Rule stop 1 0.4 0 15000) -eq '0')
Check 'GET OUT wait: exactly 1 m/s counts as stopped' ((Rule stop 1 1.0 0 15000) -eq '0')
Check 'GET OUT wait: rolling at 12 m/s -> keep waiting' ((Rule stop 1 12 3000 15000) -eq '1')
Check 'GET OUT wait: still rolling at 15 s -> time is up (refusal)' ((Rule stop 1 5 15000 15000) -eq '2')
Check 'GET OUT wait: out of the car already -> go on whatever the speed' ((Rule stop 0 30 0 15000) -eq '0')

# kids allow-list
$allowed = @(@('smart'), @('tow'), @('restartrace'), @('kids'), @('kids', 'off'), @('appvol', 'game', '-5'), @('appvol', 'game', '+5'), @('appvol', 'game', '-10'), @('appvol', 'game', '+10'))
$blocked = @(@('state'), @('getout'), @('confirm', 'restart-race', 'restartrace'), @('confirm', 'quit-main', 'quitmain'), @('confirm', 'sleep', 'power', 'sleep'), @('key', '--sim', 'f1'), @('chat', 'say', 'GG'), @('appvol', 'game', '+25'), @('appvol', 'music', '+10'),
             @('media', 'mute'), @('skip'), @('rigon'), @('startlast', 'td'), @('mydrive', 'start'), @('confirm', 'restart-race', 'quitmain'), @('confirm', 'restart-race'), @('power', 'off'))
foreach ($k in $allowed) { Check "kids lock lets '$($k -join ' ')' through" ((Rule kids @k) -eq 'True') }
foreach ($k in $blocked) { Check "kids lock still blocks '$($k -join ' ')'" ((Rule kids @k) -eq 'False') }

# injected-input test of the hooks (KBDLLHOOKSTRUCT.flags & 0x10, MSLLHOOKSTRUCT.flags & 0x01)
Check 'keyboard hook: injected key (flags 0x10) passes' ((Rule hook 16 0 0) -eq 'True')
Check 'keyboard hook: injected + lower-integrity (0x12) passes' ((Rule hook 18 0 0) -eq 'True')
Check 'keyboard hook: real key (flags 0) is swallowed' ((Rule hook 0 0 0) -eq 'False')
Check 'keyboard hook: extended-key bit alone (0x01) is not "injected"' ((Rule hook 1 0 0) -eq 'False')
Check 'mouse hook: injected click (flags 0x01) passes' ((Rule hook 1 1 0) -eq 'True')
Check 'mouse hook: real mouse (flags 0) is swallowed' ((Rule hook 0 1 0) -eq 'False')
Check 'mouse hook: the keyboard injected bit (0x10) is not the mouse one' ((Rule hook 16 1 0) -eq 'False')
Check 'test switch: injected input is swallowed too when asked' ((Rule hook 16 0 1) -eq 'False' -and (Rule hook 1 1 1) -eq 'False')

# chat repeat guard: ticks are 100 ns; 3 s = 30,000,000
$t0 = 639000000000000000
$stamp = Rule stamp '  Thanks! ' $t0
Check 'chat stamp is ticks, a tab and the lower-case trimmed text' ($stamp -eq "$t0<T>thanks!")
Check 'chat: the same text 0.96 s later is a repeat (THANKS sent twice)' ((Rule chat $stamp 'Thanks!' ($t0 + 9600000) 3000) -eq 'True')
Check 'chat: the same text in other letters/spacing is the same message' ((Rule chat $stamp ' THANKS! ' ($t0 + 9600000) 3000) -eq 'True')
Check 'chat: 2.9 s later is still a repeat' ((Rule chat $stamp 'Thanks!' ($t0 + 29000000) 3000) -eq 'True')
Check 'chat: 3.0 s later is a new message' ((Rule chat $stamp 'Thanks!' ($t0 + 30000000) 3000) -eq 'False')
Check 'chat: a different message right away goes out' ((Rule chat $stamp 'GG' ($t0 + 1000000) 3000) -eq 'False')
Check 'chat: no stamp yet goes out' ((Rule chat '<empty>' 'GG' $t0 3000) -eq 'False')
Check 'chat: a stamp from the future (clock change) does not block' ((Rule chat $stamp 'Thanks!' ($t0 - 5000000) 3000) -eq 'False')

# NEXT SESSION second click: qualify, clicks, ms since click, advanced
Check 'NEXT: AI Qualify, one click, nothing moved after 15 s -> click again (S2: was 10 s, the same as iRacing''s own switch to the race)' ((Rule next 1 1 15000 0) -eq 'True')
Check 'NEXT: not yet 15 s -> wait (S2: 10 s and 14.9 s wait now; 20:37:04 the second Next at 10 s ended the weekend)' ((Rule next 1 1 10000 0) -eq 'False' -and (Rule next 1 1 14900 0) -eq 'False')
Check 'NEXT (S2): right before the second Next, the same SessionNum and the sim there -> click; the session moved on (or the sim left) -> no click' ((Rule stilldue 1 1 1) -eq 'True' -and (Rule stilldue 1 2 1) -eq 'False' -and (Rule stilldue 1 1 0) -eq 'False')
Check 'NEXT: already advanced -> no second click' ((Rule next 1 1 12000 1) -eq 'False')
Check 'NEXT: only one extra click, never a third' ((Rule next 1 2 30000 0) -eq 'False')
Check 'NEXT: practice is not retried when the sim did ask (a question was answered)' ((Rule next 0 1 30000 0 1) -eq 'False')
Check 'NEXT: a click that never brought up the sim''s question is repeated after 6 s, in any session type' ((Rule next 0 1 6000 0 0) -eq 'True' -and (Rule next 1 1 6000 0 0) -eq 'True')
Check 'NEXT: ... but not before 6 s, not after it advanced, and never a fourth click' ((Rule next 0 1 5000 0 0) -eq 'False' -and (Rule next 0 1 9000 1 0) -eq 'False' -and (Rule next 0 3 30000 0 0) -eq 'False')
Check 'qualify names: Open Qualify / Lone Qualify / Qualify' ((Rule qual 'Open Qualify') -eq 'True' -and (Rule qual 'Lone Qualify') -eq 'True' -and (Rule qual 'Qualify') -eq 'True')
Check 'qualify names: Practice and Race are not' ((Rule qual 'Practice') -eq 'False' -and (Rule qual 'Race') -eq 'False')
Check 'RACE NOW: Race is the race; Practice, Open Qualify, Warmup are not' ((Rule race 'Race') -eq 'True' -and (Rule race ' race ') -eq 'True' -and (Rule race 'Practice') -eq 'False' -and (Rule race 'Open Qualify') -eq 'False' -and (Rule race 'Warmup') -eq 'False' -and (Rule race '<empty>') -eq 'False')
# TO THE RACE (W3-4): NEXT SESSION and RACE NOW on one key
Check 'TO THE RACE: an AI weekend in practice with its race still to come -> race now' ((Rule ahead '0:Practice|1:Qualify|2:Race' 0) -eq 'True' -and (Rule totherace 1 1) -eq 'racenow')
Check 'TO THE RACE: already in the race session -> race now (it only gets him in the car)' ((Rule ahead '0:Practice|1:Race' 1) -eq 'True')
Check 'TO THE RACE: the race is over (a session after it is on) -> no race ahead -> next session' ((Rule ahead '0:Practice|1:Race|2:Heat' 2) -eq 'False' -and (Rule totherace 1 0) -eq 'skip')
Check 'TO THE RACE: a Test Drive (no race in the event) -> airace: the AI race with the same car and track, never a refusal (J1, critique-journeys #2)' ((Rule ahead '0:Testing' 0) -eq 'False' -and (Rule totherace 0 0 1) -eq 'airace')
Check 'TO THE RACE: an AI race weekend is never treated as a Test Drive' ((Rule totherace 1 1 1) -eq 'racenow')
Check 'TO THE RACE: an official race is not an AI weekend -> next session, which refuses it in plain words' ((Rule totherace 0 1) -eq 'skip')
Check 'TO THE RACE: no session list at all -> next session' ((Rule ahead '<empty>' 0) -eq 'False')
# W8-D: AI RACE's START from the practice car (DeckRules.ChainPlan): sessions, the one now, PRACTICE FIRST
Check 'START chain: 0 hops - the event starts with its race (already the race car)' ((Rule chain '0:Race' 0 0) -eq 'race 0')
Check 'START chain: 1 hop - practice then race' ((Rule chain '0:Practice|1:Race' 0 0) -eq 'skip 1')
Check 'START chain: 2 hops - practice, qualify, race' ((Rule chain '1:Practice|2:Lone Qualify|3:Race' 1 0) -eq 'skip 2')
Check 'START chain: 3 hops - practice, practice, qualify, race (RaceHopsMax)' ((Rule chain '0:Practice|1:Practice|2:Open Qualify|3:Race' 0 0) -eq 'skip 3')
Check 'START chain: 4 hops is further than the RACE key goes -> stays (far)' ((Rule chain '0:Practice|1:Practice|2:Warmup|3:Open Qualify|4:Race' 0 0) -eq 'far 4')
Check 'START chain: no race in the event -> stays (none)' ((Rule chain '0:Practice|1:Open Qualify' 0 0) -eq 'none 0')
Check 'START chain: PRACTICE FIRST on -> stays in practice whatever comes' ((Rule chain '0:Practice|1:Race' 0 1) -eq 'practice 0')
# W9-A: a chain that finds no race is never silent: its words in numbers and labels (none, far); a chain that goes on has none
Check 'START chain end: no race -> NO RACE IN THIS EVENT' ((Rule chainend '0:Practice|1:Open Qualify' 0 0) -eq '[NO RACE IN THIS EVENT]')
Check 'START chain end: 4 sessions before the race -> RACE 4 SESSIONS AWAY' ((Rule chainend '0:Practice|1:Practice|2:Warmup|3:Open Qualify|4:Race' 0 0) -eq '[RACE 4 SESSIONS AWAY]')
Check 'START chain end: skip, race and PRACTICE FIRST say nothing here' ((Rule chainend '0:Practice|1:Race' 0 0) -eq '[]' -and (Rule chainend '0:Race' 0 0) -eq '[]' -and (Rule chainend '0:Practice|1:Race' 0 1) -eq '[]')
# O1: RESTART / SKIP click the session bar only when it is ready (args: coloured barVisible glyphLit stableMs waitedMs)
Check 'O1 bar: the coloured button showing -> click at once' ((Rule bar 1 0 0 0 0) -eq 'click')
Check 'O1 bar: the bar up, the Prev glyph lit and steady for 1 s -> click (the log: 47 of 47 clicks found no coloured button)' ((Rule bar 0 1 1 1000 1200) -eq 'click')
Check 'O1 bar: lit but steady only 0.75 s -> wait' ((Rule bar 0 1 1 750 900) -eq 'wait')
Check 'O1 bar: the glyph not lit yet -> wait' ((Rule bar 0 1 0 3000 3000) -eq 'wait')
Check 'O1 bar: the bar not on screen -> wait, however steady the glyph' ((Rule bar 0 0 1 5000 5000) -eq 'wait')
Check 'O1 bar: never ready after 10 s -> late: click anyway (the 3-click retry stays)' ((Rule bar 0 0 0 0 10000) -eq 'late' -and (Rule bar 0 1 0 0 9999) -eq 'wait')
Check 'O1 bar: the ceiling is 10 s, steady 1 s, the confirm wait 6 s' ($rules -match 'BarReadyMaxMs = 10000' -and $rules -match 'BarStableMs = 1000' -and $rules -match 'ConfirmWaitMs = 6000')
# O1: after a restart / a load, GO looks for the Drive button at once instead of a fixed sleep (args: sinceMs greenInRow maxMs)
Check 'O1 drive: seen twice in a row after 1 s -> go on (was a fixed 2.5 s)' ((Rule drive 1000 2 2500) -eq 'True' -and (Rule drive 1250 3 2500) -eq 'True')
Check 'O1 drive: never before 1 s, never on one look' ((Rule drive 750 2 2500) -eq 'False' -and (Rule drive 2000 1 2500) -eq 'False')
Check 'O1 drive: at the old wait it goes on anyway (CmdGo looks itself)' ((Rule drive 2500 0 2500) -eq 'True' -and (Rule drive 3000 0 3000) -eq 'True' -and (Rule drive 2999 0 3000) -eq 'False')
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue

# ---------------------------------------------------------------- 2. the source does what the rules say
Section '2. GET IN (smart)'
$smart = Body $ir 'static int CmdSmart(string[] args)'
$getIn = Body $ir 'static int SmartGetIn()'
$plan = Body $ir 'static string SmartPlan()'
Check 'smart real path does not use the deck-face resolver (a replay can no longer say WAIT)' ($smart -notmatch 'CurrentDeckState|CurrentDeckSnapshot|DeckStateResolver' -and $getIn -notmatch 'CurrentDeckState|CurrentDeckSnapshot|DeckStateResolver|\.Replay' -and $plan -notmatch 'Replay|CurrentDeckState')
Check 'smart plan comes from DeckRules.GetInPlan with the sim process, session and on-track facts' ($plan -match 'DeckRules\.GetInPlan\(ui, simProc, session' -and $plan -match 'SessionActive\(\)' -and $plan -match 'OnTrack\(\)')
Check 'smart: already in the car -> logs and returns 0' ($getIn -match 'if \(plan == "already"\) \{ Log\("smart: already in the car"\); return 0; \}')
Check 'smart: a session on any screen -> CmdGo (presses the sim''s green button until on track)' ($getIn -match 'plan == "go"' -and $getIn -match 'CmdGo\(\)')
Check 'smart: no session -> MY DRIVE start (mydrive start) with the chosen car and track, else startlast td' ($getIn -match 'MdStart\(new string\[\] \{ "start" \}\)' -and $getIn -match 'CmdStartLast\(new string\[\] \{ "td" \}\)' -and $getIn -match 'c\.Car\.Length > 0 && c\.Track\.Length > 0')
Check 'smart: waits for a session that is already loading instead of starting twice' ($getIn -match 'plan == "wait-load"' -and $getIn -match 'SessionActive\(\)')
Check 'smart: iRacing app closed -> RIG ON first' ($getIn -match 'plan == "open-then-start"' -and $getIn -match 'CmdRigOn\(new string\[0\]\)')
Check 'the dead deck paths are gone (W0-1): no smart --fake, no deck-face resolver, no CmdConfirm / ConfirmArmedFresh, no GoDriveOnly' ($ir -notmatch 'SmartFake|DeckStateResolver|CmdConfirm|ConfirmArmedFresh|GoDriveOnly|CurrentDeckSnapshot' -and (Src 'src\deckstate.cs') -notmatch 'DeckStateResolver')
Check 'smart runs one at a time (a doubled press finds the lock taken)' ($smart -match 'WithNamedLock\("Local\\\\irdeck-getin"')
Check 'smart never arms a confirm and has no moving-car refusal that could block a GET IN' ($smart + $getIn -notmatch 'CmdConfirm|GoDriveOnly')

Section '3. GET OUT, RESTART, NEXT SESSION, RACE NOW'
$out = Body $ir 'static int CmdGetOut()'
Check 'GET OUT waits for a rolling car (15 s) instead of refusing at once, logs it, then holds Esc' ($out -match 'WaitCarStopped\("getout", DeckRules\.StopWaitMs' -and $out -match 'SendCombo\("esc", 1800\)' -and $out.IndexOf('WaitCarStopped') -lt $out.IndexOf('SendCombo'))
Check 'GET OUT: a car that does not stop in 15 s gets a plain refusal (rc 3)' ($out -match 'getout refused: the car is still moving' -and $out -match 'slow down and press again')
$wait = Body $ir 'static int WaitCarStopped('
Check 'the wait polls every 200 ms, logs "waiting for the car to stop", shows the top-screen line, uses DeckRules.StopWait' ($wait -match 'Thread\.Sleep\(200\)' -and $wait -match 'waiting for the car to stop' -and $wait -match 'TowWaitFlag\(true\)' -and $wait -match 'DeckRules\.StopWait\(' -and $wait -match 'finally \{ TowWaitFlag\(false\)')
Check 'the stop limit is 15 s' ($rules -match 'StopWaitMs = 15000')
$rr = Body $ir 'static int CmdRestartRaceBody()'
Check 'restartrace is one-at-a-time and the doubled press is dropped' ((Body $ir 'static int CmdRestartRace(string[] a)') -match 'WithNamedLock\("Local\\\\irdeck-restartrace"')
Check 'restartrace with no session says so in plain words (rc 3, and on the top screen: D1)' ($rr -match '!SessionActive\(\)\) return Refuse\("restartrace: no session is running[^"]*", "NO RACE [^"]+ GET IN"\);')
Check 'restartrace, Test Drive: tow (waits for a rolling car), then makes sure he is in the car' ($rr -match 'EventType:\\s\*Test' -and $rr -match 'CmdTow\(\)' -and $rr -match 'trc = CmdGo\(\)' -and $rr -match 'return RestartFinish\(trc, RestartRetryGo, OnTrack, true\)' -and $ir -match 'restart: test drive - back in the car in the pits')
Check 'restartrace, AI race: waits for a rolling car, Prev + confirm dialogs, waits for the start over, then CmdGo and logs "restart: back in the car"' ($rr -match 'WaitCarStopped\("restartrace"' -and $rr -match 'ClickPrevNext\(-1, "restartrace"\)' -and $rr -match 'ConfirmDialogs\(restarted' -and $rr -match 'rc = CmdGo\(\)' -and $rr -match 'RestartFinish\(rc, RestartRetryGo, OnTrack, false\)' -and (Body $ir 'static int RestartFinish(') -match 'restart: back in the car')
Check 'restartrace falls back to the whole relaunch (CmdRestart) when Prev is not measured, and still ends in the car' ($rr -match 'rc = CmdRestart\(new string\[0\]\)' -and (Body $ir 'static int CmdRestart(string[] a)') -match 'return CmdGo\(\)')
$pn = Body $ir 'static int ClickPrevNext('
Check 'the session-bar click waits for a rolling car (GET OUT rule) instead of refusing at once' ($pn -match 'WaitCarStopped\(tag' -and $pn -notmatch 'refused: the car is moving')
$act = [IO.File]::ReadAllText((Join-Path $root 'src\actions.cs'))
$wb = $act.Substring($act.IndexOf('static void WaitBarReady('), 2600)
Check 'O1: the session-bar click waits for the bar to be ready (WaitBarReady) after EnsureBar and before the picture and the click; a retry from the fixed place does not wait again' ($pn -match 'if \(!fixedPlace\) WaitBarReady\(tag, ref cx, ref cy, ref s, ref green' -and $pn.IndexOf('EnsureBar(cx, cy, s)') -lt $pn.IndexOf('WaitBarReady') -and $pn.IndexOf('WaitBarReady') -lt $pn.IndexOf('ShotSim(tag + "-bar")') -and $pn.IndexOf('WaitBarReady') -lt $pn.IndexOf('Click(cx'))
Check 'O1: WaitBarReady looks every 250 ms with DeckRules.BarReady, keeps the bar up (4 px wiggle), never clicks, and logs how long it took or that it clicked anyway' ($wb -match 'DeckRules\.BarReady\(coloured, vis, bright >= 12, stableMs, now\)' -and $wb -match 'Thread\.Sleep\(250\)' -and $wb -match 'SetCursorPos' -and $wb -notmatch '\bClick\(' -and $wb -match 'the bar was ready after' -and $wb -match 'clicking anyway')
Check 'O1: the first confirm wait after Prev is DeckRules.ConfirmWaitMs (6 s); the retry clicks stay (up to 3)' ($rr -match 'int seen = ConfirmDialogs\(restarted, DeckRules\.ConfirmWaitMs, "restartrace"\)' -and $rr -match 'for \(int k = 2; k <= 3 && seen == 0 && !restarted\(\); k\+\+\)')
Check 'O1: after the start over the fixed 2.5 s sleep is gone (WaitDriveButton, then CmdGo); GO from the menu likewise (was 3 s)' ($rr -match 'WaitDriveButton\("restartrace", 2500\);' -and $rr.IndexOf('WaitDriveButton("restartrace"') -lt $rr.IndexOf(' rc = CmdGo();') -and (Body $ir 'static int GoUi()') -match 'WaitDriveButton\("go", 3000\);' -and (Body $ir 'static void WaitDriveButton(') -match 'DeckRules\.DriveReady\(ms, inRow, maxMs\)')
$sk = Body $ir 'static int CmdSkip()'
Check 'NEXT SESSION in an AI Qualify: a second Next after 10 s, then up to 40 s; logs which Next did it' ($sk -match 'DeckRules\.IsQualify\(s0\.Type\)' -and $sk -match 'DeckRules\.SecondNextDue\(qualify, clicks' -and $sk -match 'clicking Next once more' -and $sk -match 'AddSeconds\(40\)' -and $sk -match 'the second Next did it' -and $sk -match 'the first Next did it')
Check 'SKIP (S2): the second Next re-reads SessionNum from telemetry right before its click (ClickPrevNext''s stillDue, after the bar wait); moved on = not clicked and no Next after it' ($sk -match 'ClickPrevNext\(1, "skip", false, delegate \{ SessSnap n2 = Snap\(\); return DeckRules\.SecondNextStillDue\(s0\.Num, n2\.Num, n2\.Live\); \}\)' -and $sk -match 'if \(rc2 == NotClickedRc\) \{ noMoreNext = true; continue; \}' -and $sk -match '!noMoreNext && DeckRules\.SecondNextDue' -and $pn -match 'if \(stillDue != null && !stillDue\(\)\)' -and $pn.IndexOf('stillDue()') -gt $pn.IndexOf('WaitBarReady') -and $pn.IndexOf('stillDue()') -lt $pn.IndexOf('Click(cx') -and $rules -match 'SecondNextMs = 15000')
Check 'SKIP in a Test Drive makes the AI race with the same car and track, like RACE (J1, critique-journeys #9: it no longer quits by itself)' ($sk -match 'testSession && !s0\.Ai' -and $sk -match 'return TestDriveToAiRace\(s0\)' -and $sk -notmatch 'CmdQuitMain')
Check 'NEXT SESSION still refuses official sessions, and waits for a rolling car instead of refusing it' ($sk -match 'official sessions cannot be skipped' -and $sk -match 'WaitCarStopped\("skip"' -and $sk -notmatch 'skip refused: the car is moving"')
$qm = [IO.File]::ReadAllText((Join-Path $root 'src\actions.cs')); $qm = $qm.Substring($qm.IndexOf('static int CmdQuitMain()'), 1500)
Check 'QUIT TO MENU waits for a rolling car (15 s) instead of refusing at once' ($qm -match 'WaitCarStopped\("quitmain"' -and $qm -notmatch 'quitmain refused: the car is moving"')
$rn = Body $ir 'static int CmdRaceNowBody(int chainHops)'   # W8-D: the RACE key calls it with 0 (static int CmdRaceNowBody() { return CmdRaceNowBody(0); })
Check 'W8-D: the RACE key''s own press is the body with no chain' ($ir -match 'static int CmdRaceNowBody\(\) \{ return CmdRaceNowBody\(0\); \}')
Check 'racenow is a command' ($ir -match 'case "racenow": return CmdRaceNow\(\)')
# W47-A (findings-pass-38): the source refuses in an official race BEFORE it sends or says anything
$g47 = Src 'src\guest.cs'; $sp47 = Src 'src\spot.cs'; $ac47 = Src 'src\actions.cs'; $km47 = Src 'src\keymsg.cs'
$cc53 = Body $g47 'static bool SetCrewChiefName(string voice, Dictionary<string, string> st)'
Check 'W54: SetCrewChiefName clears cc_pending when CrewChief already has the name, holds for an official race / the car on track / a loading sim (reason in the one throttled line, never "once the car stops"), and only then kills or restarts CrewChief' ($cc53 -match 'if \(cur == voice\) \{ st\["cc_pending"\] = ""; return true; \}' -and $cc53 -match 'SessOfficial\(\)' -and $cc53 -match 'OnTrack\(\) \|\| CarMoving\(\)' -and $cc53 -match 'SimLoading\(\)' -and $cc53 -notmatch 'SessionActive' -and $cc53 -notmatch 'once the car stops' -and $cc53 -match 'the CrewChief name waits - ' -and $cc53 -match 'cc_wait_log' -and $cc53 -match 'TicksPerMinute' -and $cc53.IndexOf('SessOfficial()') -lt $cc53.IndexOf('p.Kill()') -and $cc53.IndexOf('SimLoading()') -lt $cc53.IndexOf('Process.Start'))
$tow47 = Body $ir 'static int CmdTowBody()'; $pow47 = Body $ir 'static int CmdPower(string[] a)'; $ttr47 = Body $ir 'static int CmdToTheRace(string[] a)'; $ck47 = Body $kids 'static int CmdKids(string[] a)'; $cg47 = Body $g47 'static int CmdGuest(string[] a)'; $rg47 = Body $ir 'static int CmdRigOn(string[] a)'; $pa47 = Body $sp47 'static int CmdPause()'
Check 'W47-A helpers: SessOfficial (a session is on and the info says Official: 1) and SessState (SessionState and the sub-session type) read one Snap; the YAML test is DeckRules.IsOfficialInfo' ($ac47 -match 'static bool SessOfficial\(\) \{ SessSnap s = Snap\(\); return s\.Live && SessSimUp\(\) && DeckRules\.IsOfficialInfo\(s\.Info\); \}' -and $ac47 -match 'static int SessState\(out string type\)' -and $rules -match 'IsOfficialInfo\(string yaml\)' -and $rules -match '\^\\s\*Official:\\s\*1\\b')
Check 'W47-A: the test seam reads a pretend session only with PADDOCK_TEST=1 (PADDOCK_SESSION_FIXTURE, PADDOCK_PRETEND_SIM_LOADING)' ($ac47 -match 'GetEnvironmentVariable\("PADDOCK_TEST"\) != "1"\) return false;' -and $ac47 -match 'GetEnvironmentVariable\("PADDOCK_TEST"\) == "1" && Environment\.GetEnvironmentVariable\("PADDOCK_PRETEND_SIM_LOADING"\) == "1"')
Check 'W47-A GET OUT and RESET CAR (tow): refused NOT BEFORE THE GREEN as the first thing, before the telemetry read, any wait, any key' ($out -match '^static int CmdGetOut\(\)\s*\{\s*//[^\r\n]*\r?\n\s*if \(SessBeforeGreen\(\)\) return Refuse\("getout: refused - not before the green flag of an official race", BeforeGreenWords\);' -and $tow47 -match '^static int CmdTowBody\(\)\s*\{\s*//[^\r\n]*\r?\n\s*if \(SessBeforeGreen\(\)\) return Refuse\("tow: refused - not before the green flag of an official race", BeforeGreenWords\);' -and $ac47 -match 'DeckRules\.BeforeGreen\(DeckRules\.IsOfficialInfo\(s\.Info\), s\.Type, s\.State\)')
Check 'W47-A KIDS: refused in an official race when it would lock (on, or a toggle while unlocked), before KidsTurnOn; off, status and the unlock are never refused; KIDS then HOME still unlocks before any session check (Main, before Run)' ($ck47 -match 'if \(\(verb == "on" \|\| !KidsLocked\(\)\) && SessOfficial\(\)\) return Refuse\("kids: refused - an official race is on - nothing locked", OfficialNoWords\);' -and $ck47.IndexOf('SessOfficial()') -gt $ck47.IndexOf('verb == "off"') -and $ck47.IndexOf('SessOfficial()') -lt $ck47.IndexOf('return KidsTurnOn(') -and $ir.IndexOf('KidsUnlockByHome(); Say("ok", "KIDS OFF")') -gt 0 -and $ir.IndexOf('KidsUnlockByHome(); Say("ok", "KIDS OFF")') -lt $ir.IndexOf('try { rc = Run(a); }'))
Check 'W50 SessBeforeGreen needs the sim process too (SessSimUp: the test fixture or SimProcRunning), and HOME''s results-page close waits while the sim is loading' ($ac47 -match 'static bool SessBeforeGreen\(\) \{ SessSnap s = Snap\(\); return s\.Live && SessSimUp\(\) &&' -and $ac47 -match 'static bool SessSimUp\(\) \{ return SessFixtureOn\(\) \|\| SimProcRunning\(\); \}' -and ([IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs')) -match 'if \(!boot && UiWindow\(\) != IntPtr\.Zero && !SimLoading\(\)\)'))
Check 'W47-A FRIENDS / every guest command: refused NOT IN AN OFFICIAL RACE before the state file is read or anything is sent' ($cg47 -match 'if \(v0 != "off" && v0 != "restore" && v0 != "voice" && SessOfficial\(\)\) return Refuse\("guest " \+ a\[0\]\.ToLowerInvariant\(\) \+ ": refused - an official race is on[^"]*", OfficialNoWords\);' -and $cg47.IndexOf('SessOfficial()') -lt $cg47.IndexOf('GuestIni()') -and $cg47.IndexOf('SessOfficial()') -lt $cg47.IndexOf('GuestState()'))
Check 'W47-A PAUSE: refused NO PAUSE · OFFICIAL RACE before the sim is brought forward or a key sent' ($pa47 -match 'if \(SessOfficial\(\)\) return Refuse\("pause: refused - an official race is on[^"]*", NoPauseWords\);' -and $pa47.IndexOf('SessOfficial()') -lt $pa47.IndexOf('BringSimForward'))
Check 'W47-A LOCK: refused NOT DURING A SESSION in any session (or a loading sim), before the live-install check and before Windows is locked' ($pow47 -match 'if \(c == "lock" && \(SessionActive\(\) \|\| SimLoading\(\)[^\r\n]*return Refuse\("power lock: refused - a session is on", NotDuringWords\);' -and $pow47.IndexOf('power lock: refused') -lt $pow47.IndexOf('LiveOnly("power " + c)') -and $pow47.IndexOf('power lock: refused') -lt $pow47.IndexOf('LockWorkStation'))
Check 'W47-A RESTART: every refusal (no session, not a Test Drive or AI race) comes BEFORE RESTARTING is said' ($rr.IndexOf('ONLY AI RACES RESTART') -gt 0 -and $rr.IndexOf('ONLY AI RACES RESTART') -lt $rr.IndexOf('Say("wait", RestartSay, RestartShowMs);') -and $rr.IndexOf('NO RACE') -lt $rr.IndexOf('Say("wait", RestartSay, RestartShowMs);'))
Check 'W47-A TO RACE: "finish" in an official race is refused FINISH YOUR LAP unless DeckRules.FinishAllowed (his flag), before FinishToReview, also in --dry' ($ttr47 -match 'if \(plan == "finish" && !DeckRules\.FinishAllowed\(DeckRules\.IsOfficialInfo\(s\.Info\), s\.State, s\.Speed, s\.OnPit\)\)\s*return Refuse\([^\r\n]*FinishLapWords\);' -and $ttr47.IndexOf('FinishLapWords') -lt $ttr47.IndexOf('if (dry) return 0;') -and $ttr47.IndexOf('FinishLapWords') -lt $ttr47.IndexOf('FinishToReview()'))
Check 'W47-A DRIVE: the plan "loading" (sim process, no SDK, no recent start) refuses IRACING LOADING before any start; the process fact comes from SimProcRunning' ($getIn -match 'if \(plan == "loading"\) return Refuse\("smart: refused - iRacing is loading[^"]*", LoadingSay\);' -and $getIn.IndexOf('plan == "loading"') -lt $getIn.IndexOf('plan == "already"') -and $plan -match 'bool simProc = SimProcRunning\(\);' -and $rules -match 'if \(simProcess\) return startedRecently \? "wait-load" : "loading";' -and $km47 -match 'LoadingSay = "IRACING LOADING"')
Check 'W47-A HOME: out of a session, with the results page up, HOME calls LeaveToHome("rigon", ...) after the session check and the live-install check, before it starts anything' ($rg47.IndexOf('UiResultsUp(rr0)') -gt $rg47.IndexOf('!boot && SessionActive()') -and $rg47.IndexOf('UiResultsUp(rr0)') -gt $rg47.IndexOf('LiveOnly("rigon")') -and $rg47 -match 'LeaveToHome\("rigon", 3\)' -and $rg47.IndexOf('LeaveToHome("rigon", 3)') -lt $rg47.IndexOf('StartApp("StreamDeck"'))
Check 'racenow: skips until the session is the race (at most DeckRules.RaceHopsMax = 3), then CmdGo' ($rn -match 'hop <= DeckRules\.RaceHopsMax' -and $rn -match 'CmdSkip\(\)' -and $rn -match 'DeckRules\.IsRaceType\(s\.Type\)' -and $rn -match 'CmdGo\(\)' -and $rules -match 'RaceHopsMax = 3')
Check 'racenow: refuses test drives and official sessions in plain words; waits for a rolling car' ($rn -match '!s\.Ai' -and $rn -match 'Test Drive has no race' -and $rn -match 'WaitCarStopped\("racenow"')
Check 'racenow runs one at a time' ((Body $ir 'static int CmdRaceNow()') -match 'WithNamedLock\("Local\\\\irdeck-racenow"')
$ttr = Body $ir 'static int CmdToTheRace(string[] a)'
Check 'to-the-race is a command: the plan from DeckRules on the loaded event''s sessions, then the existing RACE NOW or NEXT SESSION path' ($ir -match 'case "to-the-race": return CmdToTheRace\(Slice\(a, 1\)\)' -and $ttr -match 'DeckRules\.ToTheRacePlan\(s\.Ai, DeckRules\.RaceAhead\(s\.Sessions\.ToArray\(\), s\.Num\), test, DeckRules\.RaceOver\(s\.Type, s\.State\)\)' -and $ttr -match 'if \(plan == "airace"\) return TestDriveToAiRace\(s\);' -and $ttr -match 'plan == "racenow" \? CmdRaceNow\(\) : CmdSkip\(\)')
Check 'spotter-tap is a command: the spotter mute toggle (CrewChief''s own mixer entry), with a dry form' ($ir -match 'case "spotter-tap": return CmdSpotterTap\(Slice\(a, 1\)\)' -and (Body $ir 'static int CmdSpotterTap(string[] a)') -match 'AppMuteToggle\("spotter", Array\.IndexOf\(a, "--dry"\) >= 0\)' -and $ir -match 'if \(!dry\) \{ Guid g = Guid\.Empty; v\.SetMute\(target, ref g\); \}')
# W30-C part 2: TIRES and FAST REPAIR are the add-on's live keys; the press is the exe's own route through irdash, and out of the car sends nothing
$plW = Src 'deck-intro\plugin.html'; $layW = (Src 'deck\layout.json') | ConvertFrom-Json
$pitK = @($layW.pages.MAIN | Where-Object { $_.label[0] -eq 'TIRES' -or ($_.label -join ' ') -eq 'FAST REPAIR' })
Check 'W30-C part 2: TIRES and FAST REPAIR are plugin live keys (tires, repair) with no key exe on the deck; the phone keeps the exes (phoneOnly pit-tires, pit-fr)' (@($pitK).Count -eq 2 -and (($pitK | ForEach-Object { $_.action.plugin + ':' + $_.action.what }) -join ',') -eq 'live:tires,live:repair' -and @($layW.phoneOnly | Where-Object { $_.exe -match '^pit-(tires|fr)$' }).Count -eq 2)
Check 'W30-C part 2: a press sends /api/do?c=key&a=pit-tires / pit-fr, flips at once, asks the summary now; a refusal says NOT NOW; out of the car it sends nothing and says NOT IN THE CAR' ($plW.Contains("'/api/do?c=key&a=' + encodeURIComponent(w.arg)") -and $plW.Contains("arg: 'pit-tires'") -and $plW.Contains("arg: 'pit-fr'") -and $plW.Contains("if (!this.pit) { say('NOT IN THE CAR'); return; }") -and $plW.Contains("say(r ? 'NOT NOW' : 'NO ANSWER')") -and $plW -match 'askNow = true;\s+// the real flag')
# 2026-11-14 deck-v2-live: the refusal said "iRacing could not find that car" because the "has no " car rule matched "has no race" first
$km = [IO.File]::ReadAllText((Join-Path $root 'src\keymsg.cs'))
Check 'to-the-race''s refusal has its own top-screen words, listed before the "has no " car rule' ($km.IndexOf('to-the-race refused: a Test Drive has no race') -ge 0 -and $km.IndexOf('to-the-race refused: a Test Drive has no race') -lt $km.IndexOf('is not in the list|has no '))
# 2026-11-14 deck-v2-live: iRacing's AI wizard ends its steps with Next and closes with Update (Continue is gone); the layout menu pops up outside the modal
$td = [IO.File]::ReadAllText((Join-Path $root 'src\testdrive.cs'))
Check 'AI RACE presses Next while it is enabled, else Update, and logs the candidates when neither is there' ($td -match 'Same\(u\.Name, "Continue"\) \|\| Same\(u\.Name, "Next"\)' -and $td -match 'Same\(u\.Name, "Update"\)' -and $td -match 'AiLogCandidates\(window, "step "' -and $td -match 'aiAllowRace && \(Same\(name, "Race"\) \|\| Same\(name, "Update"\)\)')
# 2026-11-15 (journey run 7, Peter "Yes, small updates"): Update is the launch; iRacing's Update window is its content check. Small = download, big = stop with words.
Check 'AI RACE accepts iRacing''s small content update before the launch (Download under the 50 MB cap), stops with words on a big one, and waits for the sim' ($td.Contains('const double AiUpdateCapMb = 50;') -and $td.Contains('static int AiAcceptUpdater(AutomationElement window)') -and $td.Contains('if (!aiUpdaterAccepted) { if (AiAcceptUpdater(window) == 2) { tooBig = true; return true; } return false; }') -and $td.Contains('iRacing asks to download a big update first (') -and $td.Contains('aiAllowDownload && name.StartsWith("Download "') -and $td.Contains('if (launched) { Log("airace start: iRacing launched the race after Update"'))
Check 'AI RACE still closes a stale Update window at the start (nothing downloaded) and the cli keeps airace dismiss' ($td.Contains('static bool AiDismissUpdater(AutomationElement window)') -and $td.Contains('pressing its Close, nothing is downloaded') -and $td.Contains('if (AiDismissUpdater(window)) { Thread.Sleep(1500); aiUpdaterSeen = ""; }') -and $td.Contains('if (op == "dismiss")'))
Check 'the top screen says a big update needs Peter, and a race that did not start after the update' ($km.Contains('"IRACING NEEDS UPDATE · $1"') -and $km.Contains('"IRACING UPDATED · PRESS START AGAIN"') -and $td.Contains('case "UPDATE NEEDED": return "IRACING NEEDS UPDATE" + size;'))   # J1: no "Ask Claude", START is the key
# journey run 8 (2026-11-15 08:22): iRacing's updater answered "Download failed. Please check that iRacing is running and try again." and the key waited 4 min
Check 'AI RACE stops at once with its own words when iRacing''s window says Download failed' ($td.Contains('u.Name.IndexOf("Download failed", StringComparison.OrdinalIgnoreCase) >= 0)) { dlFailed = true; return true; }') -and $td.Contains('if (dlFailed) return AiStop("UPDATE FAILED", "iRacing''s own download failed ("') -and $km.Contains('"DOWNLOAD FAILED · $1"'))
Check 'AI RACE looks for the track layout menu in the whole window, not only the wizard modal' ($td -match 'TdMenuItems\(AiElements\(window\), row\)')

Section '4. chat, OFFICIAL, Test Drive setup'
$chat = Body $ir 'static int CmdChat(string[] a)'
$rep = Body $ir 'static bool ChatRepeat('
Check 'chat say drops the same message within 3 s (file stamp, mutex around check+write)' ($chat -match 'if \(ChatRepeat\(string\.Join\(" ", Slice\(a, 1\)\)\)\) return 0;' -and $rep -match 'irdeck-chat-say\.last' -and $rep -match 'DeckRules\.ChatIsRepeat\(' -and $rep -match 'irdeck-chat-stamp' -and $rules -match 'ChatRepeatMs = 3000')
Check 'the repeat check comes after the no-session check and before the sim is focused' ($chat.IndexOf('no sim session running') -lt $chat.IndexOf('ChatRepeat(') -and $chat.IndexOf('ChatRepeat(') -lt $chat.IndexOf('BringSimForward'))   # J1: the one bring-forward step
$nav = Body $ir 'static int CmdNav(string[] a)'
Check 'nav --button X: with no Button, the same exact name as a Hyperlink, then a TabItem; says which' ($nav -match '"hyperlink", "tabitem"' -and $nav -match '--type=" \+ alt' -and $nav -match 'is a " \+ alt \+ " in this iRacing, not a button')
Check 'nav never falls back for "Test Drive" (inside its dialog that Hyperlink launches the drive)' ($nav -match 'Equals\("Test Drive"' -and $nav -match 'names\.Clear\(\)')
Check 'OFFICIAL still goes through nav --button Official' ((Src 'src\official.cs') -match 'CmdNav\(new string\[\] \{ "--button", "--hyperlink-first", "Official" \}\)')
$tds = Body $td 'static int CmdTdSetup(string[] a)'
Check 'tdsetup: the damage switch panel failing no longer stops the start; it logs and goes on to the track' ($tds -match "damage switch not reachable - starting with iRacing's current damage setting" -and $tds -match '3\. damage off / on' -and $tds.IndexOf('damage switch not reachable') -lt $tds.IndexOf('// 4. track and layout'))
Check 'tdsetup: it still stops when the Test Drive window itself is gone (not just the switch)' ($tds -match 'if \(!DialogOpen\(els\) \|\| ReadCards\(els\) == null\) return 1;')
Check 'tdsetup: the CAR step and the track step still stop on failure' ($tds -match 'if \(EnsurePanel\(root, true\) == null\) return 1;' -and $tds -match 'if \(EnsurePanel\(root, false\) == null\) return 1;')

$rc = Body $td 'static Cards ReadCards('
Check 'Test Drive cards: the name is the text NEAREST each info button (a news headline behind the dialog was read as the car, 2026-10-23)' ($rc -match 'u\.R\.X > c\.CarName\.R\.X' -and $rc -match 'u\.R\.X > c\.TrackName\.R\.X' -and $rc -notmatch 'c\.CarName == null\) c\.CarName = u')
Check 'AI RACE saves a picture of the screen when it stops' ((Body $td 'static int AiStop(') -match 'SaveSimArea\("fail-airace"\)')

$ap = Body $td 'static UEl AiPickRow('
Check 'AI RACE opens the car list with Add a Car when the car step shows that button instead (2nd AI race in a row, 2026-10-23)' ($ap -match 'Same\(u\.Name, "Add a Car"\)' -and $td -match 'Same\(name, "Add a Car"\)')
Check 'AI RACE tells the top screen when it starts and why it stopped' ((Body $td 'static int AiStop(') -match 'SayNo\(AiStopWords\(code, reason\)\)' -and $td -match 'return "AI RACE STOPPED · " \+ \(\(reason' -and $td -match 'Say\("wait", "STARTING AI RACE · "')
Check 'HOME after KIDS says KIDS OFF on the top screen' ($ir -match 'KidsUnlockByHome\(\); Say\("ok", "KIDS OFF"\)')

Section '5. kids mode while the sim runs'
Check 'kids: KidsDriving is gone, arming never checks the sim or the car' ($kids -notmatch 'KidsDriving' -and (Body $kids 'static int KidsTurnOn(') -notmatch 'iRacingSim64DX11|IsOnTrack|refused')
Check 'kids: the keyboard and mouse hooks let injected input through (DeckRules.HookPasses with the hook flags)' ($kids -match 'DeckRules\.HookPasses\(k\.flags, false' -and $kids -match 'DeckRules\.HookPasses\(m\.flags, true' -and $kids -match 'struct KidsMouse' -and $rules -match 'KbdInjected = 0x10' -and $rules -match 'MouseInjected = 0x01')
Check 'kids: the mouse hook struct is MSLLHOOKSTRUCT (pt, mouseData, flags, time, extra)' ($kids -match '(?s)struct KidsMouse.*?int x, y;.*?uint mouseData, flags, time;.*?IntPtr extra;')
Check 'kids: real input is still swallowed (return 1) and the wheel is still not hooked' ($kids -match '\(IntPtr\)1' -and $kids -notmatch 'BlockInput|RegisterRawInputDevices')
Check 'kids: deck keys use the allow-list; ignored keys still log "kids mode: ignored"' ($ir -match 'KidsLocked\(\) && !DeckRules\.KidsAllows\(a\)' -and $ir -match 'kids mode: ignored')
Check 'kids: the injected-input test switch is an environment variable, off by default' ($kids -match 'IRDECK_KIDS_BLOCK_INJECTED' -and $kids -match 'kidsBlockInjected = !string\.IsNullOrEmpty')
Check 'kids: irdeck sends all of its own input through injected APIs only (SendInput, keybd_event, mouse_event)' (($ir -match 'Native\.SendInput') -and ($ir -match 'Native\.mouse_event') -and ($ir -match 'Native\.keybd_event') -and ($ir -notmatch 'SendMessage|PostMessage|WriteFile'))

# ---------------------------------------------------------------- 6. offline CLI (no session => nothing to click)
# ---------------------------------------------------------------- 5b. W30-A: the add-on's press rules, read from the page (the runtime proof is tests\deck-polish-test.ps1 section 11)
Section '5b. the add-on''s press rules (W30-A): steppers take a second tap, a dim key says why, EXIT is deaf for 1.1 s'
$plg = Src 'deck-intro\plugin.html'
Check 'W30-A: SWITCH_DEAF_MS is 1100 (the deck repeats a press up to 1.06 s later: a doubled EXIT must not reach RIG at 7,3)' ($plg -match 'const SWITCH_DEAF_MS = 1100;' -and $plg -match 'const OPENER_DEAF_MS = 1100;')
Check 'W30-A: the steppers (AC -/+, START -/+, RACES NEWER / OLDER, REVIEW PREV / NEXT CORNER and DRIVE) have a 0.25 s floor, everything else keeps 0.7 s' ($plg -match "STEP_ACTS = new Set\(\['actemp', 'acstart', 'page', 'step', 'drive', 'more', 'pickmore'\]\)" -and $plg -match 'const STEP_GAP_MS = 250;' -and $plg -match 'STEP_ACTS\.has\(r\.act\) \? STEP_GAP_MS : 700')
Check 'W32-B: the MORE and PICK-MORE keys (once: true) page on a second tap after 0.25 s: both are in STEP_ACTS and both keys keep their act names' ($plg -match "STEP_ACTS = new Set\([^)]*'more', 'pickmore'" -and $plg -match "act: 'more', arg: id, style: 'grey', once: true" -and $plg -match "'pickmore', null, 'grey', 0, false, \{ once: true \}")
Check 'W32-B: the REPLAY key asks /replay now before it picks RACES or iRacing''s replay (never the summary up to a minute old); no answer = iRacing''s replay' ($plg -match "fresh = await this\.get\('/replay'\)" -and $plg -match 'if \(fresh && fresh\.ready !== false && fresh\.inSession === false\) \{ Races\.open\(\); return; \}' -and $plg -notmatch 'this\.r && this\.r\.ready !== false && this\.r\.inSession === false\) \{ Races\.open')
Check 'W30-A: a press on a dim key (no action) sends its text and sub to /api/keymsg as a wait line, and nothing else' ($plg -match "r && !r\.act && r\.style === 'dim' && !r\.key\) \{ this\.dimSay\(r\); return; \}" -and $plg -match "dimSay\(r\) \{[\s\S]{0,600}'&kind=wait'")
Check 'W30-A: BACK sits at 6,3 (AI picker, REPLAY car list, RACES race) and nowhere at 0,0 or 0,3' ($plg -match "add\(6, 3, 1, 1, 'BACK', 'AI RACE'" -and $plg -match "add\(6, 3, 1, 1, 'BACK', 'TO CONTROLS'" -and $plg -match "add\(6, 3, 1, 1, 'BACK', 'ALL RACES'" -and $plg -notmatch "add\(0, [03], 1, 1, 'BACK'")

Section '6. irdeck-cli, forms that cannot touch the sim'
if ($NoCli) { Write-Host '  (section 6 skipped: -NoCli, a builder worktree never runs irdeck-cli or build-irdeck.ps1)'; Write-Host "$pass ok, $fail FAIL"; if ($fail) { exit 1 }; exit 0 }
$build = & powershell -ExecutionPolicy Bypass -File (Join-Path $root 'build-irdeck.ps1') -NoDeploy 2>&1
if ($LASTEXITCODE -ne 0) { throw ('irdeck no-deploy compile failed: ' + ($build -join ' ')) }
$cli = Join-Path $PSScriptRoot '..\.build\ird\irdeck-cli.exe'
function Ir { $o = & $cli @args 2>&1 | ForEach-Object { "$_" }; [pscustomobject]@{ rc = $LASTEXITCODE; out = ($o -join "`n") } }
$state = (Ir state).out
# 2026-11-15: the size read from iRacing's Update window decides: download (50 MB or less, Peter's yes) or stop
$r = Ir airace cap Download 23 KB;   Check 'airace cap: "Download 23 KB" = 0.022 MB -> download' ($r.rc -eq 0 -and $r.out -match 'airace cap: Download 23 KB = 0\.022 MB -> download \(cap 50 MB\)') $r.out
$r = Ir airace cap Download 49.5 MB; Check 'airace cap: 49.5 MB -> download' ($r.out -match '= 49\.5 MB -> download')
$r = Ir airace cap Download 50.1 MB; Check 'airace cap: 50.1 MB -> stop' ($r.out -match '= 50\.1 MB -> stop')
$r = Ir airace cap Download 1.2 GB;  Check 'airace cap: 1.2 GB -> stop' ($r.out -match '= 1228\.8 MB -> stop')
$r = Ir airace cap Download;         Check 'airace cap: no size -> stop (nothing is downloaded blind)' ($r.out -match '= no size -> stop')
# W8-D: START's way from the practice car to the race car, from given facts (no sim): 0, 1, 3 hops and the event ending on the way
$r = Ir airace chain --fake '0:Race' 0 0
Check 'START chain (fake) 0 hops: the race already - done in the race car, nothing skipped' ($r.rc -eq 0 -and $r.out -match 'already the race' -and $r.out -match 'phase done in the race car' -and $r.out -notmatch 'TO THE RACE') $r.out
$r = Ir airace chain --fake '0:Practice,1:Race' 0 0
Check 'START chain (fake) 1 hop: SKIPPING 1/1, then the race car' ($r.rc -eq 0 -and $r.out -match '1 skip, then the race car' -and $r.out -match 'SKIPPING 1/1' -and $r.out -match 'phase joining, then done in the race car') $r.out
$r = Ir airace chain --fake '0:Practice,1:Practice,2:Open Qualify,3:Race' 0 0
Check 'START chain (fake) 3 hops: SKIPPING 1/3, 2/3, 3/3, then the race car' ($r.rc -eq 0 -and $r.out -match '3 skips' -and $r.out -match 'SKIPPING 1/3' -and $r.out -match 'SKIPPING 2/3' -and $r.out -match 'SKIPPING 3/3' -and $r.out -match 'done in the race car') $r.out
$r = Ir airace chain --fake '0:Practice,1:Open Qualify,2:Race' 0 0 2
Check 'START chain (fake) event over on the way (GET OUT / QUIT, the sim left after skip 2): done, no word' ($r.rc -eq 0 -and $r.out -match 'SKIPPING 2/2' -and $r.out -match 'the event ended before the race - phase done, no word' -and $r.out -notmatch 'done in the race car') $r.out
Check 'the rig is free (state shows sim=False)' ($state -match 'sim=False') $state
if ($state -match 'sim=False') {
  Assert-RigFree -Where 'offline CLI'
  $r = Ir smart --dry
  Check 'smart --dry names a plan and does nothing else' ($r.rc -eq 0 -and $r.out -match 'smart --dry: get in plan = (start|open-then-start)') $r.out
  $r = Ir restartrace
  Check 'restartrace with no session: plain message, rc 3, nothing clicked' ($r.rc -eq 3 -and $r.out -match 'restartrace: no session is running') $r.out
  Check 'no armed-restart-race.txt was written' (-not (Test-Path (Join-Path (Split-Path $cli) 'armed-restart-race.txt')))
  $r = Ir confirm quit-main quitmain
  Check 'the old x2 `confirm` verb is gone (W0-1): unknown command, nothing armed' ($r.rc -ne 0 -and $r.out -match 'unknown command confirm' -and -not (Test-Path (Join-Path (Split-Path $cli) 'armed-quit-main.txt'))) $r.out
  $r = Ir racenow
  Check 'racenow with no session: plain message, rc 3' ($r.rc -eq 3 -and $r.out -match 'racenow: no session is running') $r.out
  $r = Ir getout
  Check 'getout with no session: rc 3 and says so' ($r.rc -eq 3 -and $r.out -match 'getout: no sim session running') $r.out
  $r = Ir skip
  Check 'skip with no session: rc 3 and says so' ($r.rc -eq 3 -and $r.out -match 'skip: no session is running') $r.out
  $r = Ir chat say 'Thanks!'
  Check 'chat say with no session: rc 3, nothing typed, no stamp written' ($r.rc -eq 3 -and $r.out -match 'chat say: no sim session running') $r.out
  $r = Ir to-the-race
  Check 'to-the-race with no session: rc 3 and says so' ($r.rc -eq 3 -and $r.out -match 'to-the-race: no session is running') $r.out
  $r = Ir to-the-race --dry
  Check 'to-the-race --dry with no session: rc 3 too, nothing done' ($r.rc -eq 3 -and $r.out -match 'no session is running') $r.out
  $r = Ir to-the-race --fake '0:Practice,1:Qualify,2:Race' 0 1
  Check 'to-the-race --fake: an AI weekend in practice -> RACE NOW' ($r.rc -eq 0 -and $r.out -match 'to-the-race \(fake\): RACE NOW') $r.out
  $r = Ir to-the-race --fake '0:Testing' 0 0 1
  Check 'to-the-race --fake: a Test Drive -> the AI race with the same car and track (J1)' ($r.rc -eq 0 -and $r.out -match 'to-the-race \(fake\): AI RACE with the same car and track') $r.out
  $r = Ir to-the-race --fake '0:Practice,1:Race' 1 0 0
  Check 'to-the-race --fake: an official race (not AI, not a Test Drive) -> NEXT SESSION, which refuses it' ($r.rc -eq 0 -and $r.out -match 'to-the-race \(fake\): NEXT SESSION') $r.out
  $r = Ir spotter-tap --dry
  Check 'spotter-tap --dry says what a tap would do and changes nothing (or that the spotter is not making sound)' (($r.rc -eq 0 -and $r.out -match 'a tap would (mute|turn the sound back on for) CrewChiefV4.*nothing changed') -or ($r.rc -eq 3 -and $r.out -match 'CrewChiefV4 is not making sound right now')) $r.out
  # HOME (rigon) tells the top screen to go HOME (W3-4 review): a pretend dashboard on a spare port records the request
  $tl = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $tl.Start(); $port = $tl.LocalEndpoint.Port
  $env:IRDECK_DASH = "http://127.0.0.1:$port"
  $psi = New-Object Diagnostics.ProcessStartInfo($cli, 'rigon --nav-only'); $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
  $proc = [Diagnostics.Process]::Start($psi)
  $req = ''; $sw = [Diagnostics.Stopwatch]::StartNew()
  while (-not $tl.Pending() -and $sw.ElapsedMilliseconds -lt 8000) { Start-Sleep -Milliseconds 50 }
  if ($tl.Pending()) {
    $cl = $tl.AcceptTcpClient(); $ns = $cl.GetStream(); $ns.ReadTimeout = 3000; $buf = New-Object byte[] 4096; $n = $ns.Read($buf, 0, $buf.Length); $req = [Text.Encoding]::ASCII.GetString($buf, 0, $n)
    $resp = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: 11`r`nConnection: close`r`n`r`n{`"ok`":true}"); $ns.Write($resp, 0, $resp.Length); $ns.Flush(); $cl.Close()
  }
  $null = $proc.WaitForExit(8000); $nout = $proc.StandardOutput.ReadToEnd(); $tl.Stop(); Remove-Item Env:\IRDECK_DASH -ErrorAction SilentlyContinue
  Check 'HOME (rigon) asks the dashboard for /api/nav?to=home with X-Paddock, and logs it' ($req -match '^GET /api/nav\?to=home HTTP' -and $req -match '(?im)^X-Paddock: 1' -and $proc.ExitCode -eq 0 -and $nout -match 'rigon: the top screen goes HOME') ($req.Split("`n")[0] + ' | ' + $nout)
  $rg = Body $ir 'static int CmdRigOn(string[] a)'
  Check 'HOME never tells the top screen anything in a session (the session check comes first)' ($rg.IndexOf('!boot && SessionActive()') -ge 0 -and $rg.IndexOf('!boot && SessionActive()') -lt $rg.IndexOf('NavHome()'))
  $r = Ir tow --pretend 0.4
  Check 'tow --pretend still works (the tow wait is untouched)' ($r.rc -eq 0 -and $r.out -match 'stationary') $r.out
}
Write-Host "$pass ok, $fail FAIL"
if ($fail) { exit 1 }
