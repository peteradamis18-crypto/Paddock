# keymsg-test.ps1 - the one-line "what that deck key just did" message on the top screen (dash\src\keymsg.cs, the /api/keymsg and
# /keymsg routes in irdash.cs; the shell's banner in dash\www\app\shell.js shows it. D2 deleted the old v2 keymsg.js / keymsg.css / index.html).
#   1. offline, compiled copy of keymsg.cs: sanitising, 80 characters, kind, seq, valid JSON
#   2. offline, static: the route is wired, keymsg.cs is in the build, the shell takes the pushed message, the old v2 page files are gone
#   3. (D2) the page itself is the shell's banner: tests\shell-test.ps1 shows it and pictures it (shell-keymsg.png)
#   4. live, ONLY when the rig is free (sim not running, no START key in the last 10 min) and the running irdash already has the route
#      (answers 404 until the lead deploys): the real route. It shows a message on the top screen for 4 s, hence the guard.
#   powershell -ExecutionPolicy Bypass -File tests\keymsg-test.ps1 [-Offline]     (-Offline: parts 1-3 only, never the running irdash)
# W0-5: the page no longer polls /keymsg; irdash pushes the message (state part "keymsg", app\lib\data.js). Part 3 hands it over
# through a pretend data.js and checks the page makes no request at all.
param([switch]$Offline)
. (Join-Path $PSScriptRoot 'guard.ps1')
$root = Split-Path -Parent $PSScriptRoot
$www = Join-Path $root 'dash\www\v2'
$shots = Join-Path $PSScriptRoot 'shots'; New-Item -ItemType Directory -Force $shots | Out-Null
$pass = 0; $fail = 0
function Section($name) { $name }
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }

# ---------------------------------------------------------------- 1. the C# state, compiled on its own
Section '1. keymsg.cs compiled on its own'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP ('keymsg-unit-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
& $csc /nologo /target:exe "/out:$tmp\unit.exe" /r:System.dll /r:System.Core.dll /r:System.Web.Extensions.dll (Join-Path $root 'dash\src\keymsg.cs') (Join-Path $PSScriptRoot 'keymsg-unit.cs') | Out-Null
if (-not (Test-Path "$tmp\unit.exe")) { Check 'keymsg.cs and tests\keymsg-unit.cs compile' $false }
else {
  $u = & "$tmp\unit.exe"
  foreach ($l in $u) { if ($l -match '^ok ') { $script:pass++; "  $l" } elseif ($l -match '^FAIL ') { $script:fail++; "  $l" } }
  Check 'unit run finished' ($u -contains 'UNIT-DONE')
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------- 2. wiring
Section '2. wiring'
$irdash = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
$build = [IO.File]::ReadAllText((Join-Path $root 'dash\build.ps1'))
$shell = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\shell.js'))   # D2: the shell's one banner shows the message (v2\keymsg.js, .css and index.html are deleted)
Check 'irdash.cs has GET /keymsg and GET /api/keymsg' ($irdash -match 'path == "/keymsg"' -and $irdash -match 'path == "/api/keymsg"')
Check '/api/keymsg answers this PC only (not the phone)' ($irdash -match '(?s)path == "/api/keymsg".{0,300}!local')
Check 'dash\build.ps1 compiles keymsg.cs' ($build -match 'keymsg\.cs')
Check 'the shell takes the message from irdash''s push (state part keymsg) and polls nothing for it' ($shell -match 'ch\.keymsg' -and $shell -match 'takeKey' -and $shell -notmatch 'setInterval')
Check 'the old page files are gone (D2: v2\index.html, keymsg.js, keymsg.css)' (-not (Test-Path (Join-Path $www 'index.html')) -and -not (Test-Path (Join-Path $www 'keymsg.js')) -and -not (Test-Path (Join-Path $www 'keymsg.css')))
Check 'irdash pushes the message the moment it is set (KeyMsg.Set calls its Changed hook; the server points it at StateBuilder.Changed("keymsg"))' ([IO.File]::ReadAllText((Join-Path $root 'dash\src\keymsg.cs')) -match 'changed\(\)' -and $irdash -match 'KeyMsg\.Changed = delegate \(\) \{ StateBuilder\.Changed\("keymsg"\)')

# ---------------------------------------------------------------- 2b. irdeck's words: real log lines -> what the top screen says
# src\keymsg.cs turns the last line a key logged into plain words, first matching row wins. The lines below are copied from the
# Log(...) calls and from irdeck.log, so a row that grabs the wrong line (a refusal shown as success) fails here.
Section '2b. irdeck log line -> top-screen words'
$say = [IO.File]::ReadAllText((Join-Path $root 'src\keymsg.cs'))
$rows = @([regex]::Matches($say, 'new\[\] \{ @"((?:[^"]|"")*)", "(\w+)", "([^"]*)" \}') | ForEach-Object { , @($_.Groups[1].Value.Replace('""', '"'), $_.Groups[2].Value, $_.Groups[3].Value) })
function Words($line) {
  foreach ($r in $rows) { $m = [regex]::Match($line, $r[0], 'IgnoreCase'); if ($m.Success) { $t = $r[2]; for ($g = 1; $g -lt $m.Groups.Count; $g++) { $v = $m.Groups[$g].Value.Trim(); if ($r[0].Contains('(\w+')) { $v = $v.ToUpperInvariant() }; $t = $t.Replace('$' + $g, $v) }; return $r[1] + '|' + $t } }
  return ''
}
Check "the table was read ($($rows.Count) rows)" ($rows.Count -ge 30)
# W24-B: every SayTable row's shown text is a LABEL (the top screen shows numbers and labels, not sentences): caps, no full stop, at most 5
# words. A <placeholder> or $1 (captured from the log line) may be any case and counts as one word; the middle dot is a separator, not a word.
$labelBad = @()
foreach ($r in $rows) {
  $shown = $r[2]
  $bare = [regex]::Replace([regex]::Replace($shown, '<[^>]*>', ''), '\$\d', '')
  $nWords = @($shown -split '\s+' | Where-Object { $_ -and $_ -ne [string][char]0xB7 -and $_ -ne '-' }).Count
  if ($bare -cmatch '[a-z]' -or $shown.Contains('.') -or $nWords -gt 5 -or $shown.Contains([string][char]0x2014)) { $labelBad += $shown }
}
Check "W24-B label lint: every SayTable row is caps, no full stop, at most 5 words ($($labelBad.Count) not: $(($labelBad | Select-Object -First 6) -join ' / '))" ($labelBad.Count -eq 0)
# W24-D: the words irdeck says straight from code are labels too: every Say("kind", "..."), SayNo("..."), Refuse(log, "...") literal, every
# *Words / *Say constant, GoFailWords, AiStopWords' returns, SayResult's fallbacks, ChainHopWords and the "Again" line, read out of src\*.cs
# (and irdash's own Kids refusal). A part of a literal built with + that is not itself a literal counts as one word (<v>). An argument that
# is only a variable is one of the constants above.
$sayLits = New-Object System.Collections.ArrayList
function AddLit($where, $expr) {
  $parts = @($expr -split ' \+ ')
  if (-not (@($parts | Where-Object { $_.Trim().StartsWith('"') }).Count)) { return }
  $t = ''
  foreach ($p in $parts) { $p = $p.Trim(); if ($p.StartsWith('"') -and $p.EndsWith('"') -and $p.Length -ge 2) { $t += $p.Substring(1, $p.Length - 2) } else { $t += '<v>' } }
  [void]$script:sayLits.Add(@($where, $t))
}
foreach ($f in Get-ChildItem (Join-Path $root 'src') -Filter *.cs) {
  $ls = [IO.File]::ReadAllLines($f.FullName)
  for ($i = 0; $i -lt $ls.Count; $i++) {
    $ln = $ls[$i]; $at = "$($f.Name):$($i + 1)"
    foreach ($m in [regex]::Matches($ln, 'Say\("(?:ok|wait|no)",\s*([^;]*?)(?:,\s*[\w.]+)?\)\s*[;}]')) { AddLit $at $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($ln, 'SayNo\(([^;]*?)\)\s*[;}]')) { AddLit $at $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($ln, 'Refuse\(.*,\s*("[^"]*")\)\s*;')) { AddLit $at $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($ln, 'const string \w+(?:Words|Say)\s*=\s*("[^"]*")')) { AddLit $at $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($ln, 'string \w+Words\(\)\s*\{\s*return ("[^"]*")')) { AddLit $at $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($ln, 'string words = ("[^"]*" \+ [^;]*);')) { AddLit $at $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($ln, 'ChainHopWords\(int hop, int hops\)\s*\{\s*return ([^;]*);')) { AddLit $at $m.Groups[1].Value }
    $fb = [regex]::Match($ln, 'rc == 0 \? ("[^"]*") : rc == 3 \? ("[^"]*") : rc == 2 \? ("[^"]*") : ("[^"]*")\)')
    if ($fb.Success) { 1..4 | ForEach-Object { AddLit $at $fb.Groups[$_].Value } }
  }
}
$td0 = [IO.File]::ReadAllText((Join-Path $root 'src\testdrive.cs'))
$a0 = $td0.IndexOf('static string AiStopWords('); $a1 = $td0.IndexOf('static int CmdAiraceStart(', $a0)
foreach ($m in [regex]::Matches($td0.Substring($a0, $a1 - $a0), 'return ("[^"]*"(?: \+ \w+)*);')) { AddLit 'testdrive.cs:AiStopWords' $m.Groups[1].Value }
foreach ($m in [regex]::Matches($irdash, 'KeyMsg\.Set\([^,]+, ("[^"]*"), "no"\)')) { AddLit 'irdash.cs' $m.Groups[1].Value }
$sentenceBad = @()
foreach ($l in $sayLits) {
  $shown = $l[1]
  $bare = [regex]::Replace($shown, '<[^>]*>', '')
  $nWords = @($shown -split '\s+' | Where-Object { $_ -and $_ -ne [string][char]0xB7 -and $_ -ne '-' }).Count
  if ($bare -cmatch '[a-z]' -or $bare.Contains('.') -or $nWords -gt 5 -or $shown.Contains([string][char]0x2014)) { $sentenceBad += "$($l[0]) '$shown'" }
}
Check "W24-D label lint: $($sayLits.Count) Say / SayNo / Refuse literals and *Words constants are caps, no full stop, at most 5 words ($($sentenceBad.Count) not: $(($sentenceBad | Select-Object -First 8) -join ' / '))" ($sayLits.Count -ge 60 -and $sentenceBad.Count -eq 0)
# the Kids refusal is one text in irdeck and irdash (irdash answers it first for a key that goes through /api/do)
$kidsSaid = @($sayLits | Where-Object { $_[1] -match '^KIDS ON · UNLOCK FIRST$|^Kids mode is on' } | ForEach-Object { $_[1] } | Sort-Object -Unique)
Check "W24-D the Kids refusal says the same in irdeck and irdash ($($kidsSaid -join ' / '))" ($kidsSaid.Count -eq 1 -and $kidsSaid[0] -ceq 'KIDS ON · UNLOCK FIRST')
# W29-A: irdash's own words are labels too: every literal that reaches KeyMsg.Set in dash\src\*.cs (voice.cs is W25's own check) is caps, no full
# stop, at most 5 words (a value spliced in counts as one: <v>). Read: the KeyMsg.Set second argument, Start(args, "first line"),
# ac.cs's said, SpotCore.Say's returns and AiLevel.Summary's two returns (the words they hand to KeyMsg.Set).
function KeyMsgLits([string]$name, [string]$text) {
  $out = New-Object System.Collections.ArrayList
  $add = {
    param($expr)
    $t = ''
    foreach ($p in @($expr -split ' \+ ')) { $p = $p.Trim(); if ($p.StartsWith('"') -and $p.EndsWith('"') -and $p.Length -ge 2) { $t += $p.Substring(1, $p.Length - 2) } else { $t += '<v>' } }
    if ($expr.Contains([string][char]34)) { [void]$out.Add(@($name, [regex]::Unescape($t))) }
  }
  $ls = $text -split "`n"
  for ($i = 0; $i -lt $ls.Count; $i++) {
    $ln = $ls[$i]
    foreach ($m in [regex]::Matches($ln, 'KeyMsg\.Set\((?:"[\w-]+"|dc|kk|Regex\.IsMatch\([^)]*\) \? dc : ""), (.+?), (?:"(?:ok|wait|no)"|r\.NewBest|kd)')) { & $add $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($ln, 'Start\(\w+, ("[^"]*")\)')) { & $add $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($ln, 'string said = ("[^;]*);')) { & $add $m.Groups[1].Value.TrimEnd(')', ' ') }
    foreach ($m in [regex]::Matches($ln, 'return ("TRY [^;]*);')) { & $add $m.Groups[1].Value }
    $sm = [regex]::Match($ln, 'return s\.Mode == "range" \? (.+?) : (.+?);')
    if ($sm.Success) { & $add $sm.Groups[1].Value; & $add $sm.Groups[2].Value }
  }
  ,$out
}
function KeyMsgBad($lits) {
  $bad = @()
  foreach ($l in $lits) {
    $shown = $l[1].Replace('·', [string][char]0xB7)
    $bare = $shown.Replace('<v>', '')
    $nWords = @($shown -split '\s+' | Where-Object { $_ -and $_ -ne [string][char]0xB7 }).Count
    if ($bare -cmatch '[a-z]' -or $bare.Contains('.') -or $bare.Contains(':') -or $nWords -gt 5 -or $shown.Contains([string][char]0x2014)) { $bad += "$($l[0]) '$shown'" }
  }
  ,$bad
}
$kmLits = New-Object System.Collections.ArrayList
foreach ($f in Get-ChildItem (Join-Path $root 'dash\src') -Filter *.cs) { if ($f.Name -ne 'voice.cs') { foreach ($l in (KeyMsgLits $f.Name ([IO.File]::ReadAllText($f.FullName)))) { [void]$kmLits.Add($l) } } }
$kmBad = KeyMsgBad $kmLits
Check "W29-A label lint: $($kmLits.Count) KeyMsg literals in dash\src are caps, no full stop, at most 5 words ($($kmBad.Count) not: $(($kmBad | Select-Object -First 8) -join ' / '))" ($kmLits.Count -ge 12 -and $kmBad.Count -eq 0)
# the old words, quoted: the rule must catch every one (it counted 5 on the real source before W29-A)
$oldSrc = 'KeyMsg.Set("ailevel", "Next AI race: " + Summary(s), "ok");' + "`n" + 'KeyMsg.Set("ai-race", "Key program missing", "no"); x' + "`n" + 'KeyMsg.Set("ai-race", "AI race did not start", "no");' + "`n" + 'static bool Start() { return Start(StartArgs, "Starting AI race"); }' + "`n" + 'string said = "AC: " + last.Substring(5);'
$oldBad = KeyMsgBad (KeyMsgLits 'old' $oldSrc)
Check "W29-A the lint bites: the old words are all caught ($($oldBad.Count) of 5)" ($oldBad.Count -eq 5)
Check 'W29-A the words: NEXT AI RACE (twice), KEY PROGRAM MISSING, AI RACE DID NOT START, STARTING AI RACE' (@($kmLits | Where-Object { $_[1] -ceq 'NEXT AI RACE · <v>' -or $_[1] -ceq 'KEY PROGRAM MISSING' -or $_[1] -ceq 'AI RACE DID NOT START' -or $_[1] -ceq 'STARTING AI RACE' }).Count -eq 5)
# from a fresh process "localhost" tries IPv6 first: 2.1 s per request, so every key message was lost (live 2026-10-23)
$lh = @(Get-ChildItem (Join-Path $root 'src') -Filter *.cs | Select-String -Pattern 'http://localhost:8199' | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
Check "irdeck talks to irdash at 127.0.0.1, never localhost ($($lh -join ', '))" ($lh.Count -eq 0 -and $say -match '"http://127\.0\.0\.1:8199"' -and $say -match 'DashBase\(\) \+ "/api/keymsg\?key="')   # J1: IRDECK_DASH points a test at a pretend irdash
Check 'the last message gets up to 800 ms to leave before the key exe exits' ($say -match 'int ms = 800 - ')
$cases = [ordered]@{
  'go: in the car (press 2)' = 'ok|IN THE CAR'
  'smart: in the car' = 'ok|IN THE CAR'
  'airace wait: IsOnTrack ready in 0 ms' = 'ok|IN THE CAR'
  'smart: already in the car' = 'ok|ALREADY IN THE CAR'
  'tow: back in the car in the pits' = 'ok|CAR RESET TO PITS'
  'mydrive: START -> in the car in 34 s' = 'ok|IN THE CAR'
  'chat say sent (Thanks!)' = 'ok|THANKS'
  'chat say sent (#autofuel)' = 'ok|FUEL TO FINISH'
  'chat say: the same message was sent a moment ago - repeat press ignored (Thanks!)' = 'ok|THANKS'
  'chat say: the same message was sent a moment ago - repeat press ignored (#autofuel)' = 'ok|FUEL TO FINISH'
  'chat say: the same message was sent a moment ago - repeat press ignored (GG)' = 'ok|SENT'
  'chat say sent (GG)' = 'ok|SENT'
  'pit: fast repair on' = 'ok|PIT · fast repair on'
  'pit clear sent' = 'ok|PIT STOP CLEARED'
  'getout: held Esc' = 'ok|OUT OF THE CAR'
  'getout: held Esc but still in the car' = 'wait|STILL IN THE CAR'
  'getout: you are not in the car' = 'ok|ALREADY OUT OF THE CAR'
  'skip refused: the car is still moving - slow down and press again' = 'no|CAR DID NOT STOP'
  'getout refused: the car is still moving (6.1 m/s) after 15 s - slow down and press again' = 'no|CAR DID NOT STOP'
  'tow refused: the car is moving (4.2 m/s)' = 'no|STOP THE CAR FIRST'
  'quitmain refused: the car is still moving - slow down and press again' = 'no|CAR DID NOT STOP'
  'skip: now in session 2 (Race) - the first Next did it' = 'ok|NEXT SESSION · Race'
  'restart: back in the car' = 'ok|RESTARTED · IN THE CAR'
  'restart: NOT in the car yet' = 'wait|RESTARTED · PRESS DRIVE'   # J1: amber, the key to press; never "That did not work"
  'airace start: loaded, NOT in the car yet' = 'wait|AI RACE LOADED · PRESS DRIVE'
  # W8-D: START from the practice car to the race car (the two new rows), and what its other last lines say
  'airace start: in the race car' = 'ok|IN THE CAR'
  'airace start: in the race car (the event starts with its race)' = 'ok|IN THE CAR'
  'airace start: in practice, not at the race - RACE finishes it (rc 1)' = 'wait|IN PRACTICE · NOT AT RACE'
  'airace start: in qualifying, not at the race - RACE finishes it (rc 1)' = 'wait|IN QUALIFYING · NOT AT RACE'
  'airace start: loaded, NOT in the car yet (the race session is up)' = 'wait|AI RACE LOADED · PRESS DRIVE'
  'airace start: START -> in the car (PRACTICE FIRST: stays in practice)' = 'ok|IN THE CAR'
  'to-the-race: finish - back at the menu, REVIEW open' = 'ok|RACE OVER · REVIEW OPEN'
  'rigon: a session is running - not moving the iRacing UI over the sim' = 'wait|NOT DURING A SESSION'
  'rigon: iRacing UI is on the centre screen' = 'ok|IRACING ON'
  'rigon: the iRacing UI window did not appear' = 'no|IRACING DID NOT OPEN'
  'pause: ok - Paused' = 'ok|PAUSED · PAUSE TO CARRY ON'
  'iRacing asks to download a big update first (Download 1.2 GB)' = 'no|IRACING NEEDS UPDATE · Download 1.2 GB'
  'restartrace: the session started over' = 'wait|GETTING IN'
  'restartrace: the session did not start over (screen saved to x.png)' = 'no|RESTART DID NOT HAPPEN'
  'restart: test drive - back in the car in the pits' = 'ok|BACK IN THE PITS'
  'restartrace: iRacing is not in front - not clicking' = 'no|IRACING BEHIND ANOTHER WINDOW'
  'skip: could not bring the sim to the front' = 'no|IRACING BEHIND ANOTHER WINDOW'
  'tow: could not bring the sim to the front' = 'no|IRACING BEHIND ANOTHER WINDOW'
  'skip refused: official sessions cannot be skipped' = 'no|OFFICIAL RACES CANNOT SKIP'
  'skip: the session did not advance after 2 Next clicks (screen saved to x.png)' = 'no|SESSION DID NOT SKIP'
  'to-the-race refused: a Test Drive has no race (QUIT TO MENU is on LEAVE)' = 'no|TEST DRIVE HAS NO RACE'
  'racenow: in the race, in the car' = 'ok|RACE STARTING'
  'racenow: only an AI race can be fast-forwarded to its race (a Test Drive has no race, official sessions cannot be skipped)' = 'no|ONLY AI RACES JUMP AHEAD'
  'racenow: still in Practice after 4 skips - stopped' = 'no|COULD NOT REACH THE RACE'
  'racenow: no session is running' = 'no|NO SESSION RUNNING'
  'power lock' = 'ok|PC LOCKED'
  'appvol game: 40% (3 session(s))' = 'ok|GAME VOLUME 40 %'
  'appvol spotter: 35% (1 session(s))' = 'ok|SPOTTER VOLUME 35 %'
  'appvol mute: CrewChiefV4 muted (1 session(s))' = 'ok|SPOTTER MUTED'
  'appvol mute: CrewChiefV4 sound back on (1 session(s))' = 'ok|SPOTTER ON'
  'appvol mute: CrewChiefV4 is not making sound right now' = 'no|NO GAME SOUND NOW'
  'kids: press HOME within 4 seconds to unlock' = 'wait|HOME TO UNLOCK · 4 S'
  'mydrive: START Ferrari 296 GT3 at Spa-Francorchamps (Grand Prix Pits), damage on' = 'wait|STARTING · Ferrari 296 GT3 · Spa-Francorchamps'
  'mydrive: START Mazda MX-5 at Lime Rock Park, damage off' = 'wait|STARTING · Mazda MX-5 · Lime Rock Park'
  'power off' = 'ok|PC TURNING OFF · 5 S'
  'power sleep' = 'ok|PC GOING TO SLEEP'
  'ac: AC on - cooling to 70°F - fan auto - room 75°F' = 'ok|AC on - cooling to 70°F - fan auto - room 75°F'
  'ac: AC off - room 71°F' = 'ok|AC off - room 71°F'
  "ac: AC not connected yet - run 'Connect AC' once" = "no|AC not connected yet - run 'Connect AC' once"
  'ac: AC did not answer (timed out)' = 'no|AC did not answer (timed out)'
  'kids: locked' = 'ok|KIDS ON'
  'kids hook: keyboard and mouse locked' = 'ok|KIDS ON'
  'kids: unlocked' = 'ok|KIDS OFF'
  'quitmain: back on the main screen' = 'ok|BACK AT THE MENU'
  'quitmain: the sim has left the session' = 'ok|BACK AT THE MENU'
  'spot: refused - this is for a Test Drive' = 'no|TEST DRIVE ONLY'
  'spot: refused - get in the car' = 'wait|GET IN THE CAR FIRST'
  'spot: refused - nothing saved' = 'wait|PRESS SAVE SPOT FIRST'
  'spot: refused - iRacing is not in a session' = 'wait|NOT IN A SESSION'
  'spot: iRacing did not move the car' = 'no|NOT SAVED · PRESS SAVE SPOT'
  'spot: ok - back at the spot, timing 1.2 s' = 'ok|BACK AT THE SPOT · 1.2 s'
  'pause: refused - iRacing is not in a session' = 'wait|NOT IN A SESSION'
  'pause: ok - Running' = 'ok|RUNNING AGAIN'
  'pause: the sim did not pause' = 'no|SIM DID NOT PAUSE'
  'power sleep: cancelled because iRacing did not quit' = 'no|STOPPED · IRACING DID NOT QUIT'
  'power off: cancelled because iRacing did not quit' = 'no|STOPPED · IRACING DID NOT QUIT'
}
foreach ($k in $cases.Keys) { $w = Words $k; Check "'$k' -> '$($cases[$k])'" ($w -eq $cases[$k]) }
Check 'a line nobody planned for falls through to the result code (no row matches it)' ((Words 'zz unrelated text 123') -eq '')
# W24-D: HOME's real log tail was the centre-screen line, then HideTunerBox's own "tunerbox: ..." line, which matches no row: the banner kept
# OPENING IRACING. The key keeps LastLog around HideTunerBox (as it does around EnsureSpotter), so the last line SayResult reads is the centre one.
Check 'W24-D the tuner line alone says nothing, the centre-screen line says IRACING ON' ((Words 'tunerbox: no blank box to hide') -eq '' -and (Words 'rigon: iRacing UI is on the centre screen') -eq 'ok|IRACING ON')
$irsW = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs'))
Check 'W24-D HOME restores LastLog after HideTunerBox, so IRACING ON is the word said' ($irsW -match '(?s)string keepLog = LastLog; try \{ HideTunerBox\(false, ""\); \}.*?LastLog = keepLog;')
# the wait is 180 x 500 ms; the word is said again every 30th pass (15 s), so a 60 s wait says it 1 + 3 times (irdash caps a line at 20 s)
$sayAgain = [regex]::Match($say, 'static bool RigOnSayAgain\(int pass\) \{ return pass > 0 && pass % (\d+) == 0; \}')
$nSays = 1; if ($sayAgain.Success) { for ($pass = 0; $pass -lt 120; $pass++) { if ($pass -gt 0 -and $pass % [int]$sayAgain.Groups[1].Value -eq 0) { $nSays++ } } }
Check "W24-D OPENING IRACING is said again every 15 s of HOME's wait ($nSays says over a 60 s wait, at least 4)" ($sayAgain.Success -and $sayAgain.Groups[1].Value -eq '30' -and $nSays -ge 4 -and $irsW -match 'for \(int i = 0; i < 180 && \(ui = UiWindow\(\)\) == IntPtr\.Zero; i\+\+\) \{ if \(!boot && RigOnSayAgain\(i\)\) Say\("wait", "OPENING IRACING", 20000\);')
# W8-D failure c: the sim left on the way to the race (GET OUT / QUIT): no word at all; the in-practice line on the way says nothing either
Check 'W8-D: "the event ended before the race" and "in the Practice car - 2 skips" match no row (silent)' ((Words 'airace start: the event ended before the race - nothing more to do') -eq '' -and (Words 'airace start: in the Practice car - 2 skips, then the race car') -eq '' -and (Words 'airace start: the RACE key is already taking him to the race - left to it') -eq '')
Check 'W8-D: during the chain a skip''s refusal is amber, never red (NoBeep turns kind no into wait)' ($say -match 'if \(NoBeep && kind == "no"\) kind = "wait";')

# ---------------------------------------------------------------- 2c. D1: every refusal of RESTART / SKIP / TO THE RACE / DRIVE says why
# 2026-12-02 22:42:55 RESTART refused ("iRacing is not in front - not clicking") and only logged it; Peter: "restart session doesn't even work".
Section '2c. refusals say why (D1)'
$irs = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs'))
function BodyOf($src, $sig) { $i = $src.IndexOf($sig); if ($i -lt 0) { return '' }; $o = $src.IndexOf('{', $i); $d = 0; for ($j = $o; $j -lt $src.Length; $j++) { if ($src[$j] -eq '{') { $d++ } elseif ($src[$j] -eq '}') { $d--; if ($d -eq 0) { return $src.Substring($i, $j - $i + 1) } } }; return '' }
$bodies = [ordered]@{ restart = 'static int CmdRestartRaceBody()'; skip = 'static int CmdSkip()'; 'to-the-race' = 'static int CmdToTheRace(string[] a)'; racenow = 'static int CmdRaceNowBody(int chainHops)'; 'prev/next click' = 'static int ClickPrevNext('; smart = 'static int SmartGetIn()'; tow = 'static int CmdTowBody()' }
foreach ($n in $bodies.Keys) {
  $b = BodyOf $irs $bodies[$n]
  # a bare "Log(...); return 3;" is a refusal nobody sees; every one goes through Refuse(log, words) now
  $silent = @([regex]::Matches($b, 'Log\([^;]*\);\s*return 3;') | ForEach-Object { $_.Value.Substring(0, [Math]::Min(80, $_.Value.Length)) })
  Check "${n}: found, and no refusal is only logged ($($silent.Count) silent)" ($b.Length -gt 100 -and $silent.Count -eq 0) ($silent -join ' | ')
}
$words = @([regex]::Matches($irs, 'Refuse\("[^"]*",\s*"([^"]+)"\)') | ForEach-Object { $_.Groups[1].Value }) + @([regex]::Matches($irs, 'SayNo\("([^"]+)"\)') | ForEach-Object { $_.Groups[1].Value })
$consts = [regex]::Matches($say, 'const string (\w+Words) = "([^"]+)";'); foreach ($m in $consts) { $words += $m.Groups[2].Value }
$long = @($words | Where-Object { $n = @($_ -split '\s+' | Where-Object { $_ }).Count; $n -lt 3 -or $n -gt 6 })
Check "every refusal says 3-6 plain words ($($words.Count) reasons: $(($words | Select-Object -Unique) -join ' / '))" ($words.Count -ge 12 -and $long.Count -eq 0) ($long -join ' | ')
Check 'Refuse / SayNo say it in red (kind no) and SayResult then adds nothing over it' ($say -match 'static int Refuse\(string logLine, string words\) \{ Log\(logLine\); SayNo\(words\); return 3; \}' -and $say -match 'static void SayNo\(string words\) \{ Say\("no", words\); RefusalSaid = true; \}' -and $say -match '(?s)static void SayResult\(int rc\)\s*\{[^}]*if \(RefusalSaid\) return;')
$cpn = BodyOf $irs 'static int ClickPrevNext('
Check 'not in front: FocusSimFor is BringSimForward (src\foreground.cs for 3 s, then irdash) before saying "iRacing behind another window" (J1: no "press again")' ($irs -match 'const int FocusRetryMs = 3000;' -and $irs -match 'static bool FocusSimFor\(int ms\) \{ return BringSimForward\(ms\); \}' -and $cpn -match 'FocusSimFor\(FocusRetryMs\)\) return Refuse\(tag \+ ": iRacing is not in front - not clicking", NotInFrontWords\)' -and $say -match 'NotInFrontWords = "iRacing behind another window"')
Check 'a successful RESTART says "Restarted · in the car" (and "Restarted · press DRIVE" in amber when not in the car yet; J1)' ((Words 'restart: back in the car') -eq 'ok|Restarted · in the car' -and (Words 'restartrace: the session started over') -eq 'wait|GETTING IN' -and (Words 'restart: NOT in the car yet') -eq 'wait|Restarted · press DRIVE')
# W44-A: the OFFICIAL press's last log lines (src\official.cs OfMap) say their own words; an earlier generic row must not win over them
Check 'W44-A: the row line "controls on it: Register" says OFFICIAL PAGE OPEN, never NOT FOUND / OPENED / COULD NOT FIND (even for a series name with "has no" in it)' ((Words "official register --dry: row 'Fixed GT3 Sprint', controls on it: Register, Details  -> a Register/Join control is there. STOPPED, nothing was clicked.") -eq 'ok|OFFICIAL PAGE OPEN' -and (Words "official register --dry: row 'Cars has no limit pressed [x] not found: a (b', controls on it: none seen  -> no Register/Join control seen. Nothing was clicked.") -eq 'ok|OFFICIAL PAGE OPEN')
Check 'W44-A: the plain press, a missing series, the lock, a short page, a missing sidebar button and a session each have their words' ((Words 'official: the Official page is open') -eq 'ok|OFFICIAL PAGE OPEN' -and (Words "official register --dry: 'Fixed GT3 Sprint' is not on the page that is showing (nothing was clicked)") -eq 'no|SERIES NOT ON PAGE' -and (Words 'official: another step is using iRacing') -eq 'wait|IRACING BUSY' -and (Words 'official: the Official page shows only 7 elements - not reading it') -eq 'no|PAGE DID NOT LOAD' -and (Words 'official: the Official button was not found in the iRacing sidebar') -eq 'no|OFFICIAL BUTTON NOT FOUND' -and (Words 'official: a session is running - not touching iRacing') -eq 'no|NOT DURING A SESSION')
Check 'W44-A: the paused refusal, the rig failing to open and "press HOME" keep their words' ((Words 'official: the iRacing app is paused: its clock is 40 s behind - stopped, nothing pressed') -eq 'no|IRACING APP PAUSED' -and (Words 'rigon: the iRacing UI window did not appear') -eq 'no|IRACING DID NOT OPEN' -and (Words "official: the iRacing screen isn't open (press HOME)") -eq 'no|IRACING IS NOT OPEN')
# W47-A: the official-race refusals, the loading sim and the stuck window: each log line says its own words, and no generic row (still moving, has no, press HOME, a session is running) wins over them
$dot47 = [string][char]0xB7
Check 'W47-A: KIDS, FRIENDS (every guest command) refuse with NOT IN AN OFFICIAL RACE' ((Words 'kids: refused - an official race is on - nothing locked') -eq 'no|NOT IN AN OFFICIAL RACE' -and (Words 'guest on: refused - an official race is on - friends mode stays off') -eq 'no|NOT IN AN OFFICIAL RACE' -and (Words 'guest hold: refused - an official race is on - friends mode stays off') -eq 'no|NOT IN AN OFFICIAL RACE')
Check 'W47-A: PAUSE says NO PAUSE, OFFICIAL RACE (before the generic official-race row)' ((Words 'pause: refused - an official race is on - nothing sent') -eq "no|NO PAUSE $dot47 OFFICIAL RACE")
Check 'W47-A: LOCK in a session says NOT DURING A SESSION' ((Words 'power lock: refused - a session is on') -eq 'no|NOT DURING A SESSION' -and (Words 'power lock') -eq 'ok|PC LOCKED')
Check 'W47-A: GET OUT and RESET CAR before the green say NOT BEFORE THE GREEN' ((Words 'getout: refused - not before the green flag of an official race') -eq 'no|NOT BEFORE THE GREEN' -and (Words 'tow: refused - not before the green flag of an official race') -eq 'no|NOT BEFORE THE GREEN')
Check 'W47-A: TO RACE''s early finish says FINISH YOUR LAP (not the "still moving" row)' ((Words 'to-the-race: refused - his own flag has not come yet (state 5, 30.0 m/s)') -eq 'no|FINISH YOUR LAP')
Check 'W47-A: a loading sim says IRACING LOADING for DRIVE and OFFICIAL (not "a session is running", not "iRacing is not open")' ((Words 'smart: refused - iRacing is loading, nothing started over it') -eq 'no|IRACING LOADING' -and (Words 'official: refused - iRacing is loading, nothing moved or pressed') -eq 'no|IRACING LOADING')
Check 'W47-A: a window over iRacing''s home that did not close says WINDOW OPEN, NOT CLOSED (no "press HOME")' ((Words "official: the window over iRacing's home did not close - stopped, nothing more pressed") -eq "no|WINDOW OPEN $dot47 NOT CLOSED")
Check 'W47-A: the old OFFICIAL word that named a key which does nothing is gone (no DIALOG OPEN / PRESS HOME anywhere in the table or the source)' ($say -notmatch 'DIALOG OPEN' -and ([IO.File]::ReadAllText((Join-Path $root 'src\official.cs'))) -notmatch 'DIALOG OPEN')
$sm = BodyOf $irs 'static int SmartGetIn()'
Check 'DRIVE: a failed start keeps the start''s own reason (an iRacing download, no car chosen), else says "Drive did not start"' ($sm -match 'string why = LastLog;' -and $sm -match 'LastLog = why; if \(!KeySaysSomething\(why\)\) SayNo\("Drive did not start"\)')
# W24-B: the first and last words of the long keys
$act = [IO.File]::ReadAllText((Join-Path $root 'src\actions.cs')); $tdv = [IO.File]::ReadAllText((Join-Path $root 'src\testdrive.cs'))
Check 'W24-B/W26-A HOME says OPENING IRACING first (20 s, only when no iRacing window yet), after the session and nav-only returns' ((BodyOf $irs 'static int CmdRigOn(string[] a)') -match 'if \(!boot && UiWindow\(\) == IntPtr\.Zero\) Say\("wait", "OPENING IRACING", 20000\);')
Check 'W24-B QUIT TO MENU says QUITTING (20 s) before the car-stop wait' ((BodyOf $act 'static int CmdQuitMain()') -match '(?s)static int CmdQuitMain\(\)\s*\{\s*Say\("wait", "QUITTING", 20000\);[^\r\n]*\s*if \(SessionActive\(\)\)')
$go = BodyOf $irs 'static int CmdGetOut()'
Check 'W24-B GET OUT polls IsOnTrack for 2 s (10 x 200 ms) after Esc and says OUT OF THE CAR only when it reads false' ($go -match 'for \(int i = 0; i < 10 && still; i\+\+\) \{ still = OnTrack\(\); if \(still\) Thread\.Sleep\(200\); \}' -and $go -match 'held Esc but still in the car' -and $go.IndexOf('but still in the car') -lt $go.LastIndexOf('getout: held Esc"'))
Check 'W24-B DRIVE''s go path says GETTING IN (20 s) before the press and "In the car"' ((BodyOf $irs 'static int CmdGo()') -match 'Say\("wait", RestartGetInSay, 20000\);')
Check 'W24-B the long waits keep their word 20 s (IRACING LOADING, OPENING IRACING x3)' (([regex]::Matches($irs, 'Say\("wait", "(IRACING LOADING · GETTING IN|OPENING IRACING)", 20000\)')).Count -eq 4 -and ([regex]::Matches($irs, 'RigOnSayAgain\(i\)\) Say\("wait", "OPENING IRACING", 20000\)')).Count -eq 1 -and ([regex]::Matches($tdv, 'Say\("wait", "OPENING IRACING", 20000\)')).Count -eq 2)
Check 'W24-B the chat repeat line keeps LastLog for chat only, and the sent lines carry the text for the FUEL TO FINISH / THANKS rows' ($irs -match 's\.StartsWith\("chat say"\)\)\) LastLog = s;' -and $irs -match 'repeat press ignored \(" \+ text \+ "\)"' -and $irs -match '" sent" \+ \(a\[0\]\.ToLowerInvariant\(\) == "say"')
Check 'W24-B AI level and MY DRIVE words are labels' ($tdv -match 'Say\("wait", "AI LEVEL · IRACING''S"\)' -and [IO.File]::ReadAllText((Join-Path $root 'src\mydrive.cs')) -match 'Say\("wait", "STARTING · " \+ c\.Car \+ " · " \+ c\.Track\)')

# ---------------------------------------------------------------- 3. the page, in headless Chrome
Section '3. the page: the shell''s banner (D2 deleted the old v2 page; tests\shell-test.ps1 shows the message and pictures it, shell-keymsg.png)'

# ---------------------------------------------------------------- 4. the real irdash (only when the rig is free and the route is deployed)
Section '4. live irdash'
$api = 'http://localhost:8199'
function Get-Code($url) { try { $r = Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 5; return @{ code = [int]$r.StatusCode; body = $r.Content } } catch { if ($_.Exception.Response) { return @{ code = [int]$_.Exception.Response.StatusCode; body = '' } } return @{ code = 0; body = '' } } }
if ($Offline) { $probe = @{ code = -1 } } else { $probe = Get-Code "$api/keymsg" }
$busy = Get-RigBusy
if ($Offline) { "  skip  live: -Offline" }
elseif ($probe.code -eq 0) { "  skip  live: irdash does not answer on $api (not running)" }
elseif ($probe.code -eq 404) { "  skip  live: the running irdash has no /keymsg yet (404): deploy first, then run this test again" }
elseif ($busy) { "  skip  live: $busy (a test message would appear on his top screen)" }
else {
  $j0 = $probe.body | ConvertFrom-Json
  $r = Get-Code "$api/api/keymsg?key=keymsg-test&text=Waiting%20for%20the%20car%20to%20stop&kind=wait"
  Check 'GET /api/keymsg answers 200' ($r.code -eq 200)
  $j = (Get-Code "$api/keymsg").body | ConvertFrom-Json
  Check 'GET /keymsg returns the message: seq up by one, key, text, kind, at' ($j.seq -eq $j0.seq + 1 -and $j.key -eq 'keymsg-test' -and $j.text -eq 'Waiting for the car to stop' -and $j.kind -eq 'wait' -and $j.at -gt 1700000000000)
  Check 'ageMs is small right after' ($j.ageMs -ge 0 -and $j.ageMs -lt 3000)
  $null = Get-Code "$api/api/keymsg?key=keymsg-test&text=$([uri]::EscapeDataString('<b>hi</b>  there' + ('x' * 100)))&kind=bogus"
  $j = (Get-Code "$api/keymsg").body | ConvertFrom-Json
  Check 'live: angle brackets removed, 80 characters at most, an unknown kind becomes ok' ($j.text -notmatch '[<>]' -and $j.text.Length -le 80 -and $j.kind -eq 'ok')
  $seq = $j.seq
  $r = Get-Code "$api/api/keymsg?key=keymsg-test&text=&kind=ok"
  Check 'live: no text is refused (400) and changes nothing' ($r.code -eq 400 -and ((Get-Code "$api/keymsg").body | ConvertFrom-Json).seq -eq $seq)
  $r = Get-Code "$api/api/keymsg?key=keymsg-test&text=phone&kind=ok&asphone=1"
  # the phone gate (irdash.cs, before any route) answers 401 to a phone that is not paired; the route itself answers 404: both refuse
Check 'live: treated as a phone it cannot write (401 from the phone gate, or 404)' ((401, 404) -contains $r.code -and ((Get-Code "$api/keymsg").body | ConvertFrom-Json).text -ne 'phone')
}

"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
