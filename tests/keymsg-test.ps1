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
  foreach ($r in $rows) { $m = [regex]::Match($line, $r[0], 'IgnoreCase'); if ($m.Success) { $t = $r[2]; for ($g = 1; $g -lt $m.Groups.Count; $g++) { $t = $t.Replace('$' + $g, $m.Groups[$g].Value.Trim()) }; return $r[1] + '|' + $t } }
  return ''
}
Check "the table was read ($($rows.Count) rows)" ($rows.Count -ge 30)
# from a fresh process "localhost" tries IPv6 first: 2.1 s per request, so every key message was lost (live 2026-10-23)
$lh = @(Get-ChildItem (Join-Path $root 'src') -Filter *.cs | Select-String -Pattern 'http://localhost:8199' | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
Check "irdeck talks to irdash at 127.0.0.1, never localhost ($($lh -join ', '))" ($lh.Count -eq 0 -and $say -match '"http://127\.0\.0\.1:8199"' -and $say -match 'DashBase\(\) \+ "/api/keymsg\?key="')   # J1: IRDECK_DASH points a test at a pretend irdash
Check 'the last message gets up to 800 ms to leave before the key exe exits' ($say -match 'int ms = 800 - ')
$cases = [ordered]@{
  'go: in the car (press 2)' = 'ok|In the car'
  'smart: in the car' = 'ok|In the car'
  'airace wait: IsOnTrack ready in 0 ms' = 'ok|In the car'
  'smart: already in the car' = 'ok|Already in the car'
  'tow: back in the car in the pits' = 'ok|Car reset to the pits'
  'mydrive: START -> in the car in 34 s' = 'ok|In the car'
  'chat say sent' = 'ok|Sent'
  'pit: fast repair on' = 'ok|Pit: fast repair on'
  'pit clear sent' = 'ok|Pit stop cleared'
  'getout: held Esc' = 'ok|Out of the car'
  'getout: you are not in the car' = 'ok|Already out of the car'
  'skip refused: the car is still moving - slow down and press again' = 'no|The car did not stop'
  'getout refused: the car is still moving (6.1 m/s) after 15 s - slow down and press again' = 'no|The car did not stop'
  'tow refused: the car is moving (4.2 m/s)' = 'no|Stop the car first'
  'quitmain refused: the car is still moving - slow down and press again' = 'no|The car did not stop'
  'skip: now in session 2 (Race) - the first Next did it' = 'ok|Next session: Race'
  'restart: back in the car' = 'ok|Restarted · in the car'
  'restart: NOT in the car yet' = 'wait|Restarted · press DRIVE'   # J1: amber, the key to press; never "That did not work"
  'airace start: loaded, NOT in the car yet' = 'wait|AI race loaded · press DRIVE'
  # W8-D: START from the practice car to the race car (the two new rows), and what its other last lines say
  'airace start: in the race car' = 'ok|In the car'
  'airace start: in the race car (the event starts with its race)' = 'ok|In the car'
  'airace start: in practice, not at the race - RACE finishes it (rc 1)' = 'wait|In practice, not at the race'
  'airace start: in qualifying, not at the race - RACE finishes it (rc 1)' = 'wait|In qualifying, not at the race'
  'airace start: loaded, NOT in the car yet (the race session is up)' = 'wait|AI race loaded · press DRIVE'
  'airace start: START -> in the car (PRACTICE FIRST: stays in practice)' = 'ok|In the car'
  'to-the-race: finish - back at the menu, REVIEW open' = 'ok|Race over · REVIEW open'
  'rigon: a session is running - not moving the iRacing UI over the sim' = 'wait|Not during a session'
  'pause: ok - Paused' = 'ok|Paused · PAUSE to carry on'
  'iRacing asks to download a big update first (Download 1.2 GB)' = 'no|iRacing needs an update (Download 1.2 GB)'
  'restartrace: the session started over' = 'wait|GETTING IN'
  'restartrace: the session did not start over (screen saved to x.png)' = 'no|Restart did not happen'
  'restart: test drive - back in the car in the pits' = 'ok|Back in the pits, in the car'
  'restartrace: iRacing is not in front - not clicking' = 'no|iRacing behind another window'
  'skip: could not bring the sim to the front' = 'no|iRacing behind another window'
  'tow: could not bring the sim to the front' = 'no|iRacing behind another window'
  'skip refused: official sessions cannot be skipped' = 'no|Official races cannot skip'
  'skip: the session did not advance after 2 Next clicks (screen saved to x.png)' = 'no|Session did not skip'
  'to-the-race refused: a Test Drive has no race (QUIT TO MENU is on LEAVE)' = 'no|Test Drive has no race'
  'racenow: in the race, in the car' = 'ok|Race starting'
  'racenow: only an AI race can be fast-forwarded to its race (a Test Drive has no race, official sessions cannot be skipped)' = 'no|Only AI races jump ahead'
  'racenow: still in Practice after 4 skips - stopped' = 'no|Could not reach the race'
  'racenow: no session is running' = 'no|No session running'
  'power lock' = 'ok|PC locked'
  'appvol game: 40% (3 session(s))' = 'ok|Game volume 40 %'
  'appvol spotter: 35% (1 session(s))' = 'ok|Spotter volume 35 %'
  'appvol mute: CrewChiefV4 muted (1 session(s))' = 'ok|Spotter muted'
  'appvol mute: CrewChiefV4 sound back on (1 session(s))' = 'ok|Spotter on'
  'appvol mute: CrewChiefV4 is not making sound right now' = 'no|No game sound right now'
  'kids: press HOME within 4 seconds to unlock' = 'wait|Press HOME within 4 seconds to unlock'
  'power off' = 'ok|PC turning off in 5 seconds'
  'power sleep' = 'ok|PC going to sleep'
  'ac: AC on - cooling to 70°F - fan auto - room 75°F' = 'ok|AC on - cooling to 70°F - fan auto - room 75°F'
  'ac: AC off - room 71°F' = 'ok|AC off - room 71°F'
  "ac: AC not connected yet - run 'Connect AC' once" = "no|AC not connected yet - run 'Connect AC' once"
  'ac: AC did not answer (timed out)' = 'no|AC did not answer (timed out)'
  'power off: cancelled because iRacing did not quit' = 'no|Stopped: iRacing did not quit'
}
foreach ($k in $cases.Keys) { $w = Words $k; Check "'$k' -> '$($cases[$k])'" ($w -eq $cases[$k]) }
Check 'a line nobody planned for falls through to the result code (no row matches it)' ((Words 'zz unrelated text 123') -eq '')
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
$sm = BodyOf $irs 'static int SmartGetIn()'
Check 'DRIVE: a failed start keeps the start''s own reason (an iRacing download, no car chosen), else says "Drive did not start"' ($sm -match 'string why = LastLog;' -and $sm -match 'LastLog = why; if \(!KeySaysSomething\(why\)\) SayNo\("Drive did not start"\)')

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
