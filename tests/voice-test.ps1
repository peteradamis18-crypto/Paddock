# voice-test.ps1 - offline (W13-V1): TALK, irdash's voice core (dash\src\voice.cs; PLAN 1000x section 18).
# No real mic, no cloud, no key: PADDOCK_TEST=1 makes the mic a wav file (tests\fixtures\voice\one-second.wav, voice_capture=file:),
# points the one request at the harness's own pretend backend on 127.0.0.1:8298 (8299 if that is taken), keeps Windows' voice silent
# and turns every press into a "voice: would do ..." log line. A throw-away exe built from dash\src + tests\voice-main.cs.
#   1-4. (the harness) the prompt with his lists, both request shapes, the reader, the plan; a whole press for drive (pick now, START
#        after 3 s), a cancel inside the 3 s (TALK again, or cancel), show, unknown, a fenced answer, a timeout, an HTTP error, no key,
#        voice off, no recording; /api/voice, /api/do?c=talk and /api/settings on irdash's real Server (test port 8377); the log
#   W14-A: nothing moves in the window (the picks go with START), a cancel stops the speech, NOT NOW . SESSION ON for drive /
#        restart_race / again while a session is on, press to press with a 10 s cap, the peak level (a quiet capture sends nothing),
#        prompt v2 (rules + a text part with his lists, three examples, the noise rule), KEY WRONG / NO CREDIT
#   W15-C: share, highlights and watch of the last race (tests\fixtures\voice\library-*.json through the Voice.LibraryJson seam): each
#        plans raceshare <id> / raceshare <id>:h / racewatch <id> after the window, a cancel inside it plans nothing, no race =
#        DIDN'T CATCH THAT, not signed in = NOT SIGNED IN for share and highlights (watch still plans), NOT NOW in a session
#   W19-A: the mic from ffmpeg's own device list (tests\fixtures\voice\devices-*.stderr through voice_devices=; the MIC setting's near
#        match, else the first; none = NO MIC), STARTING until the wav grows past its header then LISTENING and the tone, NO MIC after
#        1.5 s with no audio, a 1-byte wav or a press stopped early = DIDN'T CATCH THAT, a quiet wav = TOO QUIET, the provider's error
#        bodies (errors.list) = KEY WRONG / NO CREDIT / BUSY . TRY AGAIN / MODEL . NO ACCESS / NO ANSWER, the last drive's layout
#   W25-B (prompt v3): Pick (exact, any case, Short, a unique part, WHICH for two), the usual (last), the AI level and LEVEL NOT SET, one
#        press per new intent with the session guard (pit keys and pause only in a session, restart_race refused only by a moving car),
#        getout and watch at once, the reprompt say, the lists cap
#   5. source: the wiring, the seams only in test mode, the key in no log line, ffmpeg's arguments, C# 5, no em dash, the guide
#   6. picture: the top-screen word in the shell (pretend irdash, headless Chrome): tests\shots\rework\voice-word.png, voice-notnow.png
#   powershell -ExecutionPolicy Bypass -File tests\voice-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$env:PADDOCK_TEST = '1'; $env:PADDOCK_KEYMSG_OFF = '1'
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$MD = [char]0xB7
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$tmp = Join-Path $env:TEMP ('voice-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
'TALK voice core test (W13-V1, W14-A)'

function PortFree([int]$p) { try { $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $p); $l.Start(); $l.Stop(); return $true } catch { return $false } }

try {
  Section '1-4. the harness (dash\src + tests\voice-main.cs)'
  $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  $b = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
  $srcs = @([regex]::Matches($b, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) })
  $srcs += @([regex]::Matches($b, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) })
  ok 'dash\build.ps1 names voice.cs once' (($srcs -match '\\voice\.cs$').Count -eq 1)
  $srcs += (Join-Path $PSScriptRoot 'voice-main.cs')
  $exe = Join-Path $tmp 'voice.exe'
  # no System.Speech reference here on purpose: voice.cs loads it by name, so every harness that compiles dash\src still builds
  $cout = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.VoiceMain "/out:$exe" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll @srcs 2>&1 | Out-String
  ok "the harness ($($srcs.Count) files) compiles (C# 5) without a System.Speech reference" (Test-Path $exe) ($cout -split "`n" | Select-String 'error' | Select-Object -First 5 | Out-String)
  if (Test-Path $exe) {
    # the pretend backend's port: 8298, else 8299; another builder may hold both for a while
    $bp = 0
    for ($try = 0; $try -lt 3 -and -not $bp; $try++) {
      foreach ($p in 8298, 8299) { if (PortFree $p) { $bp = $p; break } }
      if (-not $bp) { '  waiting: ports 8298 and 8299 are taken, trying again in 2 minutes'; Start-Sleep -Seconds 120 }
    }
    ok "a free port for the pretend backend ($bp)" ($bp -gt 0)
    $sp = 8377
    if ($bp) {
      $psi = New-Object Diagnostics.ProcessStartInfo $exe
      $psi.Arguments = "$sp $bp `"$(Join-Path $root 'tests\fixtures\voice')`" `"$tmp`""
      $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
      $psi.EnvironmentVariables['PADDOCK_TEST'] = '1'; $psi.EnvironmentVariables['PADDOCK_KEYMSG_OFF'] = '1'
      $pr = [Diagnostics.Process]::Start($psi); try { $pr.PriorityClass = 'BelowNormal' } catch { }
      $out = $pr.StandardOutput.ReadToEnd(); $null = $pr.WaitForExit(300000)
      foreach ($l in ($out -split "`r?`n")) {
        if ($l -match '^\s+ok\s+(.*)$') { $script:pass++; "  ok    $($Matches[1])" }
        elseif ($l -match '^\s+FAIL\s+(.*)$') { $script:fail++; "  FAIL  $($Matches[1])" }
        elseif ($l -match '^Section') { $l }
      }
      ok 'the harness ran to the end' ($out -match 'result: \d+ ok') ($out.Substring([Math]::Max(0, $out.Length - 400)))
      ok 'no paddock-voice*.wav left behind (the wav is named per press)' (@(Get-ChildItem $tmp -Filter 'paddock-voice*.wav' -ErrorAction SilentlyContinue).Count -eq 0)
    }
  }

  Section '5. source'
  $v = [IO.File]::ReadAllText((Join-Path $root 'dash\src\voice.cs'))
  $ir = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
  $rp = [IO.File]::ReadAllText((Join-Path $root 'dash\src\rigpage.cs'))
  ok 'irdash.cs: /api/do?c=talk goes to Voice.Do (a JSON answer, before the 0.7 s repeat guard) and GET /api/voice to Voice.Json' ($ir -match 'if \(dc == "talk"\) \{ int vc; string vj = Voice\.Do\(da, out vc\);' -and $ir -match 'path == "/api/voice"\) \{ Send\(s, 200, "application/json; charset=utf-8", Encoding\.UTF8\.GetBytes\(Voice\.Json\(\)\)' -and $ir.IndexOf('if (dc == "talk")') -lt $ir.IndexOf('if (!DeckDo.Allow(dc, da'))
  ok 'rigpage.cs: /api/settings carries the VOICE row''s word from Voice.RigWords' ($rp -match 'Voice\.RigWords\(\)' -and $rp -match '"\],\\"voice\\":"')
  $speech = Join-Path $env:WINDIR 'Microsoft.NET\assembly\GAC_MSIL\System.Speech\v4.0_4.0.0.0__31bf3856ad364e35\System.Speech.dll'
  ok "dash\build.ps1 references System.Speech (Windows' own voice) and it is on this PC" ($b -match '"/r:\$speech"' -and $b -match [regex]::Escape('GAC_MSIL\System.Speech\v4.0_4.0.0.0__31bf3856ad364e35\System.Speech.dll') -and (Test-Path $speech))
  ok 'the test seams (voice_capture, voice_url) are read only with PADDOCK_TEST=1' ($v -match 'string cap = TestMode \? Setting\("voice_capture", ""\) : "";' -and $v -match 'string url = TestMode \? Setting\("voice_url", ""\) : "";' -and $v -match 'Environment\.GetEnvironmentVariable\("PADDOCK_TEST"\) == "1"')
  ok 'test mode presses nothing: Press and Page only log "would do"' ($v -match '(?s)static int Press\(string c, string a\)\s*\{\s*string line[^\n]*\n\s*if \(TestMode\)\s*\{[^}]*voice_press_status[^}]*lock \(WouldDo\) WouldDo\.Add\(line\);[^}]*would do[^}]*\}' -and $v -match 'return "NOT SHARED"' -and $v -match 'return "NOT PLAYED"' -and $v -match 'return "NOT STARTED"' -and $v -match 'if \(TestMode\) \{ lock \(WouldDo\) WouldDo\.Add\("nav=" \+ page\);')
  ok 'the presses are the deck''s own /api/do on 127.0.0.1 with X-Paddock (every guard applies)' ($v -match '"http://127\.0\.0\.1:" \+ port \+ "/api/do\?c="' -and $v -match 'req\.Headers\["X-Paddock"\] = "1"')
  $keyLog = @([regex]::Matches($v, 'Log\.W\([^;]*') | Where-Object { $_.Value -match '\+\s*key\b|\bkey\s*\+|Key\(\)' })
  ok 'no log line is built from the key' ($keyLog.Count -eq 0) ($keyLog -join ' | ')
  ok 'the key only in a header: Bearer for OpenAI, x-goog-api-key for Gemini' ($v -match 'req\.Headers\["x-goog-api-key"\] = key; else req\.Headers\["Authorization"\] = "Bearer " \+ key;' -and $v -notmatch 'key=" \+ key' -and $v -notmatch '\?key=')
  ok 'one request, no retry: Ask is called once per press' (([regex]::Matches($v, '\bAsk\(provider')).Count -eq 1)
  ok 'ffmpeg (W14-A): VoiceCore.FfmpegArgs (dshow, 16 kHz mono, the 10 s cap), press to press, no silence rule, the RIG mic (else Windows'' default), hidden at BelowNormal, "q" to close the wav' ($v -match 'new ProcessStartInfo\(ff, VoiceCore\.FfmpegArgs\(mic, wav\)\)' -and $v -match '-f dshow -audio_buffer_size 50 -i audio=' -and $v -match 'MaxListenSec = 10;' -and $v -match '" -ac 1 -ar 16000 -flush_packets 1 -y' -and $v -notmatch 'silencedetect' -and $v -notmatch '-t 15' -and $v -match 'RigPage\.MicName' -and $v -match 'psi\.CreateNoWindow = true' -and $v -match 'ProcessPriorityClass\.BelowNormal' -and $v -match 'StandardInput\.Write\("q"\)' -and $v -match 'Recorder\.FfmpegExe')
  ok 'W19-A the mic at press time: ffmpeg''s own dshow list (1.5 s at most, read as UTF-8), the wav looked at every 100 ms, test mode never records a real mic' ($v -match 'new ProcessStartInfo\(ff, VoiceCore\.ListDevicesArgs\)' -and $v -match 'string listing = TestMode \? PretendDevices\(\) : DeviceListing\(ff\);' -and $v -match 'if \(p\.WaitForExit\(VoiceCore\.ListCapMs\)\)' -and $v -match 'if \(!pretend && TestMode\) \{ why = "test mode records no real mic"; return "nomic"; \}' -and $v -match '(?s)while \(true\)\s*\{.*?Thread\.Sleep\(100\);' -and $v -match 'if \(toned\) \{ Tone\("start"\); WarmUp\(my\); \}')
  ok 'W22-A the capture hardening: the listing read as UTF-8 and capped (ListCapMs), the want= and matched|fallback log, ffmpeg''s stderr tail kept for NO MIC, immediate presses and pages answer through PressFailWords' ($v -match 'psi\.StandardErrorEncoding = new UTF8Encoding\(false\)' -and $v -match 'want=" \+ want \+ ", " \+ \(VoiceCore\.MicMatched\(devs, want, mic\) \? "matched" : "fallback"\)' -and $v -match 'ffmpeg said: ' -and $v -match 'r\.tail\.Add\(e\.Data\)' -and $v -match 'if \(Press\(c\[0\], c\[1\]\) != 200\) \{ if \(Live\(my\)\) Done\(VoiceCore\.PressFailWords\(p\.Intent\)' -and $v -match '!Page\(p\.Page\)' -and $v -match 'static bool Page\(string page\)' -and $v -match 'Show\(VoiceCore\.Starting, "wait", VoiceCore\.StartingMs\)' -and $v -match 'if \(listMs > 1000\)')
  $tmBody = [regex]::Match($v, '(?s)static string TestMic\(out int code\).*?\r?\n        \}\r?\n        static string TestMicRun.*?\r?\n        \}\r?\n').Value
  ok 'W22-B TEST MIC: talk&a=testmic opens the same ffmpeg for 2 s, asks no model (no Ask, no key), shows no banner, refuses in a session or while TALK listens, test mode only the pretend capture' ($tmBody.Length -gt 500 -and $v -match 'if \(a == "testmic"\) return TestMic\(out code\);' -and $v -match 'TestMicMs = 2000;' -and $tmBody -match 'Rec\.Ffmpeg\(ff, mic, wav\)' -and $tmBody -notmatch '\bAsk\(' -and $tmBody -notmatch 'Key\(\)|Provider\(' -and $tmBody -notmatch '\bShow\(|\bTone\(|\bSpeak\(' -and $tmBody -match 'if \(SessionOn\(\)\) return Answer\(false, VoiceCore\.NotNow\);' -and $tmBody -match 'BUSY \u00b7 TRY AGAIN' -and $tmBody -match 'MIC \u00b7 TOO QUIET' -and $tmBody -match 'if \(!pretend && TestMode\) \{ why = "test mode records no real mic"')
  ok 'Windows'' voice: System.Speech by name, silent in the car and with voice_speak=0; test mode only records (Voice.Spoken)' ($v -match 'System\.Speech\.Synthesis\.SpeechSynthesizer, System\.Speech' -and $v -match 'if \(InCar\) return;' -and $v -match 'if \(Setting\("voice_speak", "1"\) == "0"\) return;' -and $v -match 'static bool InCar \{ get \{ return Program\.IsDriving' -and $v -match 'if \(TestMode\) \{ lock \(gate\) \{ if \(my == gen\) lock \(Spoken\) Spoken\.Add\("say: " \+ text\); \} return; \}')
  ok 'W25-A the start branch silences the last say first (barge-in) and a KEY NEEDED press also opens RIG (Page("rig"))' ($v -match '(?s)if \(state == "listening" \|\| state == "starting"\) \{ stopAsked = true; return Answer\(true, "THINKING"\); \}.{0,260}?\bStopSpeech\(\);\s*\r?\n\s*if \(p == "off"\)' -and $v -match '(?s)if \(p == "none"\)\s*\{.*?Page\("rig"\);.*?VOICE . KEY NEEDED' -and $v -match 'if \(testing\) \{ code = 409; return Answer\(false, "BUSY . TRY AGAIN"\); \}')
  ok 'W25-A earcons for the car: ok = 880 then 1100 Hz 80 ms, no = 330 Hz 120 ms, through Tone(); cues only in the car (InCar), from Fail, Done with a failure word and an accepted plan' ($v -match 'ToneWav\(new\[\] \{ 880, 1100 \}, 80\)' -and $v -match 'ToneWav\(new\[\] \{ 330 \}, 120\)' -and $v -match 'static void Cue\(string which\) \{ if \(InCar\) Tone\(which\); \}' -and $v -match 'Cue\("no"\); \}\s*\r?\n\s*static void Done' -and $v -match 'if \(kind == ""\) Cue\("no"\);' -and $v -match '(?s)Speak\(my, p\.Say\);\s*\r?\n\s*Cue\("ok"\);')
  ok 'W25-A the warm HEAD: a HEAD to the provider''s host during LISTENING, 2 s cap, errors ignored, never in a session, only logged in test mode; the synth is created there too' ($v -match 'if \(toned\) \{ Tone\("start"\); WarmUp\(my\); \}' -and $v -match 'req\.Method = "HEAD"; req\.Timeout = 2000;' -and $v -match '!Live\(my\) \|\| SessionOn\(\)\) return;\s*\r?\n\s*if \(TestMode\) \{ Log\.W\("voice: warm " \+ host\); return; \}' -and $v.IndexOf('Log.W("voice: warm " + host)') -lt $v.IndexOf('req.Method = "HEAD"') -and $v -match 'if \(!InCar && \(TestMode \|\| Setting\("voice_speak", "1"\) != "0"\)\) EnsureSynth\(\);')
  ok 'W25-A the say voice by reflection: SelectVoice(voice_say_voice), Rate 1, a missing name logged once' ($v -match 'GetMethod\("SelectVoice", new\[\] \{ typeof\(string\) \}\)' -and $v -match 'GetProperty\("Rate"\)\.SetValue\(s, 1, null\)' -and $v -match 'if \(badVoice != name\)')
  ok 'W25-A a cancel during the listing starts no capture (Live before the recorder), the wav is per press, the peak skips the beep, voice.key wins, the state fades' ($v -match '(?s)if \(!Live\(my\)\) return "cancelled";\s*\r?\n\s*RecStarts\+\+;\s*\r?\n\s*Rec rec = ' -and $v -match 'static string WavFor\(int my\)' -and $v -match 'PeakPercent\(bytes, VoiceCore\.BeepSkipMs\)' -and $v -match '(?s)string fk = "";.*?return fk\.Length > 0 \? fk : ik;' -and $v -match '\(st == "failed" \|\| st == "done"\) && \(DateTime\.UtcNow - stateAt\)\.TotalMilliseconds >= DecayMs')
  ok 'W25-A the voice log line carries the token usage from VoiceCore.Usage' ($v -match 'VoiceCore\.Usage\(provider, envelope\)' -and $v -match 'usage\.prompt_tokens' -and $v -match 'usageMetadata\.promptTokenCount')
  ok 'a cancel stops the speech: SpeakAsyncCancelAll through the same reflection path, called in the cancel branch under the gate' ($v -match 'GetMethod\("SpeakAsyncCancelAll", Type\.EmptyTypes\)\.Invoke\(s, null\)' -and $v -match 'state = "ready"; plan = "";\s*\n\s*StopSpeech\(\);')
  ok 'nothing moves before the window ends: a drive''s picks are in Later; the window''s end checks the session again' ($v -match 'p\.Later\.Add\(new\[\] \{ "mdpick", Id\(''c'', car\) \}\)' -and $v -notmatch 'p\.Now\.Add\(new\[\] \{ "mdpick"' -and ([regex]::Matches($v, 'NeedsNoSession\(p\.Intent\) && SessionOn\(\)')).Count -eq 2)
  ok 'the session source is the Doctor''s and the deck''s: Watch.SimState (live, starting, loading) or RigState.SessionOn' ($v -match 'sdk = RigState\.SessionOn;' -and $v -match 'VoiceCore\.SessionOn\(Watch\.SimState, sdk\)' -and $v -match 'simState == "live" \|\| simState == "starting" \|\| simState == "loading"')
  ok 'timeouts: 12 s for the request, 3 s for the window; a deck press repeated within 1 s is one press' ($v -match 'TimeoutMs = 12000, ConfirmMs = 3000' -and $v -match 'TotalMilliseconds < 1000\) return Answer')
  ok 'W15-C: the last race from Library.Json in-process (the /api/library route''s own method, no HTTP to itself), read only for share, highlights and watch, after the session check' ($v -match 'return f != null \? f\(\) : Library\.Json\(\);' -and $v -notmatch '"/api/library' -and $v -match '(?s)if \(VoiceCore\.NeedsRace\(ans\.Intent\)\)\s*\{\s*if \(SessionOn\(\)\).*?libJson = SafeLibrary\(\); lastRace = VoiceCore\.LastRaceId\(libJson, out signedIn\);')
  ok 'W15-C: share and highlights check the sign-in before anything is said or pressed' ($v -match 'if \(VoiceCore\.NeedsSignIn\(p\.Intent\) && !signedIn\) \{ Done\(VoiceCore\.NotSignedIn' -and $v.IndexOf('NeedsSignIn(p.Intent) && !signedIn') -lt $v.LastIndexOf('Speak(my, p.Say);'))
  # W25-B: every key press the voice makes is a key the deck has (deck\layout.json: the exe each MAIN / QUIT key runs), and the ailevel route takes the number
  $layoutJson = [IO.File]::ReadAllText((Join-Path $root 'deck\layout.json'), [Text.Encoding]::UTF8)
  $voiceKeys = @('get-out', 'restart-race', 'pause', 'fuel-finish', 'pit-tires', 'pit-fr', 'pit-clear', 'say-thanks', 'skip-session', 'quit-main')
  $missing = @($voiceKeys | Where-Object { $layoutJson -notmatch ('"exe":\s*"' + [regex]::Escape($_) + '"') -or $v -notmatch ('"' + [regex]::Escape($_) + '"') })
  ok 'W25-B the voice presses the deck keys by their layout.json exe names (c=key&a=<exe>): get-out restart-race pause fuel-finish pit-tires pit-fr pit-clear say-thanks skip-session quit-main' ($missing.Count -eq 0) ($missing -join ' ')
  $al = [IO.File]::ReadAllText((Join-Path $root 'dash\src\ailevel.cs'))
  ok 'W25-B the ailevel route takes a number from RangeLo + step to RangeHi - step (5 to 120) and sets the range around it; the voice sends the same 5 to 120' ($al -match 'lv < RangeLo \+ RangeStep \|\| lv > RangeHi - RangeStep' -and $al -match 's\.Min = lv - RangeStep; s\.Max = lv \+ RangeStep' -and $al -match 'AiLevel' -and $v -match 'n >= 5 && n <= 120')
  ok 'W25-B restart_race: the moving-car check mirrors the key (VoiceCore.CarMoving: in the car and over 1 m/s) in both places (before and after the window); the seam voice_moving is test mode only' ($v -match 'speed > 1\.0' -and ([regex]::Matches($v, 'p\.Intent == "restart_race" && CarMoving\(\)')).Count -eq 2 -and $v -match 'if \(TestMode\) return Setting\("voice_moving", "0"\) == "1";')
  ok 'W25-B the unknown path speaks its reprompt (Speak before Done) and the prompt keeps the order rules, lists, audio' ($v -match '(?s)if \(p\.Intent == "unknown"\)\s*\{[^}]*Speak\(my, p\.Say\);[^}]*Done\(p\.Which' -and $v -match 'OpenAiBody\(string model, string rules, string lists, string b64\)' -and $v.IndexOf('{\"role\":\"system\"') -lt $v.IndexOf('\"type\":\"input_audio'))
  $cs5 = @('\$"', '\?\.', 'nameof\(', '\bout var\b', '\basync\b', '\bawait\b', '\)\s*=>')
  $bad = @($cs5 | Where-Object { $v -match $_ -or ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'voice-main.cs')) -match $_) })
  ok 'C# 5 only in voice.cs and voice-main.cs' ($bad.Count -eq 0) ($bad -join ' ')
  $em = [string][char]0x2014
  ok 'no em dash (U+2014) in voice.cs, rig.js, rig.css or the guide section' (-not $v.Contains($em) -and -not ([IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\rig.js'))).Contains($em) -and -not ([IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\rig.css'))).Contains($em))
  $g = [IO.File]::ReadAllText((Join-Path $root 'docs\USER-GUIDE.md'), [Text.Encoding]::UTF8)
  $gs = [regex]::Match($g, '(?s)## TALK.*?(?=\r?\n## |\z)').Value
  ok 'docs\USER-GUIDE.md has a short TALK section (press, speak, it shows and does it; press again to cancel)' ($gs.Length -gt 0 -and $gs -match 'press' -and $gs -match 'cancel' -and -not $gs.Contains($em))

  Section '6. the top-screen word (shell, pretend irdash, headless Chrome)'
  $tools = Join-Path $root 'tests\tools'
  . (Join-Path $tools 'cdp-lib.ps1')
  $PORT = 8384; $CTL = $PORT + 1; $CDP = 9454
  $fx = Join-Path $tmp 'fixtures'; Copy-Item -Recurse (Join-Path $root 'tests\fixtures\irdash') $fx
  $pex = Join-Path $tools 'bin\pretend-irdash.exe'
  & (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Stop | Out-Null
  $null = & (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Www (Join-Path $root 'dash\www'); & (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Stop | Out-Null   # builds it when its source is newer
  $pret = Start-Process -FilePath $pex -ArgumentList @("$PORT", '--fixtures', "`"$fx`"", '--www', "`"$(Join-Path $root 'dash\www')`"") -WindowStyle Hidden -PassThru
  try { $pret.PriorityClass = 'BelowNormal' } catch { }
  function Get-J($url) { try { return Invoke-RestMethod -Uri $url -TimeoutSec 5 } catch { return $null } }
  for ($i = 0; $i -lt 40 -and -not (Get-J "http://localhost:$CTL/__stats"); $i++) { Start-Sleep -Milliseconds 150 }
  try {
    Cdp-Open "http://localhost:$PORT/app/index.html?intro=0" -Port $CDP
    ok 'the shell is up on HOME' (Wait-Until 'window.Shell && Shell.cur === "home" && data.online && document.getElementById("page").children.length > 0' 12)
    $words = "DRIVE $MD PRACTICE $MD GR86 $MD ROAD AMERICA $MD FULL COURSE"
    $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $null = Get-J ("http://localhost:$CTL/__push?part=keymsg&json=" + [uri]::EscapeDataString('{"seq":971,"key":"talk","text":"' + ($words -replace [string]$MD, ([string][char]92 + 'u00b7')) + '","kind":"wait","at":' + $at + ',"ageMs":0,"showMs":4000}'))
    ok "TALK's word on the top screen: $words" (Wait-Until "document.getElementById('banner').textContent === '$words' && !document.getElementById('banner').hidden" 4) (Cdp-Eval 'document.getElementById("banner").textContent')
    Cdp-Shot (Join-Path $shots 'voice-word.png')
    ok 'picture tests\shots\rework\voice-word.png' (Test-Path (Join-Path $shots 'voice-word.png'))
    $null = Wait-Until "document.getElementById('banner').hidden || document.getElementById('banner').textContent !== '$words'" 6
    $no = "DIDN'T CATCH THAT $MD what is the weather like on mars"
    $null = Get-J ("http://localhost:$CTL/__push?part=keymsg&json=" + [uri]::EscapeDataString('{"seq":972,"key":"talk","text":"' + ($no -replace [string]$MD, ([string][char]92 + 'u00b7')) + '","kind":"no","at":' + ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) + ',"ageMs":0,"showMs":6000}'))
    ok "DIDN'T CATCH THAT with his words" (Wait-Until ("document.getElementById('banner').textContent === " + (ConvertTo-Json $no)) 4) (Cdp-Eval 'document.getElementById("banner").textContent')
    Cdp-Shot (Join-Path $shots 'voice-word-unknown.png')
    $null = Wait-Until ("document.getElementById('banner').hidden || document.getElementById('banner').textContent !== " + (ConvertTo-Json $no)) 8
    $nn = "NOT NOW $MD SESSION ON"
    $null = Get-J ("http://localhost:$CTL/__push?part=keymsg&json=" + [uri]::EscapeDataString('{"seq":973,"key":"talk","text":"' + ($nn -replace [string]$MD, ([string][char]92 + 'u00b7')) + '","kind":"no","at":' + ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) + ',"ageMs":0,"showMs":6000}'))
    ok "W14-A: $nn on the top screen (drive, restart or again while a session is on)" (Wait-Until "document.getElementById('banner').textContent === '$nn' && !document.getElementById('banner').hidden" 4) (Cdp-Eval 'document.getElementById("banner").textContent')
    Cdp-Shot (Join-Path $shots 'voice-notnow.png')
    ok 'picture tests\shots\rework\voice-notnow.png' (Test-Path (Join-Path $shots 'voice-notnow.png'))
  } finally {
    Cdp-Close
    try { Stop-Process -Id $pret.Id -Force -ErrorAction SilentlyContinue } catch { }
  }
} finally {
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
"voice-test: $($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0) { exit 1 }
