# friends-page-test.ps1 (F2, 2026-12-03) - the Friends screens on the top screen (dash\www\v2\guest.*) to the standard, offline.
# guest.html on its own in headless Chrome, served by the pretend irdash (tests\tools\pretend-irdash.ps1 -Www dash\www); every state is put in
# from here (Guest.take), nothing reaches the real irdash, the sim or Peter's screens.
#   1-5  setup (aids on / no aids), a name being typed, in the car, a track record, a personal best, the podium: labels not sentences
#        (8 words at most, one sentence at most, no "you"), the deck's words (AIDS ON, NO AIDS, SPOTTER · NAME), every lap m:ss.mmm,
#        every difference in signed thousandths with no " s" (−0.412), nothing under the top screen's 20 px floor
#   6    the laps: with an irdash that records them (/guest lapsFeed) the frame sends none, and after a reload the lap is still on the board
#        (it comes from /guest); an irdash from before F2 (no lapsFeed) still gets each clean lap from the frame, once
#   7    the source: no number formatted by hand in guest.js
# Pictures: tests\shots\rework\f2-friends-<state>-test.png.   powershell -ExecutionPolicy Bypass -File tests\friends-page-test.ps1
param([int]$Port = 10870, [int]$DevPort = 10881)
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$pass = 0; $fail = 0
function Check($what, $ok, $detail = '') { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $detail" } }
function Section($t) { Assert-RigFree -Where $t; ''; $t }
. (Join-Path $PSScriptRoot 'tools\cdp-lib.ps1')
$minus = [string][char]0x2212
$null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'tools\pretend-irdash.ps1') -Port $Port -Www (Join-Path $root 'dash\www')
$base = "http://localhost:$Port"

# the page's text, read the way the copy lint reads it: every element with its own words, under the Friends layers
$read = @'
(() => {
  const vis = e => e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden' && getComputedStyle(e).display !== 'none';
  const own = e => [...e.childNodes].some(n => n.nodeType === 3 && n.textContent.trim());
  const out = [];
  for (const e of document.querySelectorAll('#guest *, #gcele *')) {
    if (/^(SCRIPT|STYLE|CANVAS)$/.test(e.tagName) || !own(e) || !vis(e)) continue;
    out.push({ t: e.textContent.replace(/\s+/g, ' ').trim(), px: parseFloat(getComputedStyle(e).fontSize) });
  }
  return out;
})()
'@
function Texts { @(Cdp-Json $read) }
$UNITS = '^(s|m|L|Nm|mph|km/h|fps|GB|ms)$'
function Lint($state, $texts) {
  $bad = @()
  foreach ($x in $texts) {
    $t = [string]$x.t
    $words = @($t -split '\s+' | ForEach-Object { $_ -replace '^[^A-Za-z0-9]+|[^A-Za-z0-9]+$', '' } | Where-Object { $_ -match '[A-Za-z]' -and $_ -notmatch $UNITS }).Count
    if ($words -gt 8) { $bad += "over 8 words: '$t'" }
    if (([regex]::Matches($t, '[A-Za-z0-9)][.!?](?=\s|$)')).Count -ge 2) { $bad += "two sentences: '$t'" }
    if ($t -match '(?i)\byou(r|rs)?\b') { $bad += "you: '$t'" }
    if ($t -match '\d s\b') { $bad += "a unit s after a number: '$t'" }
    if ($t -match '(?<![\d:])\d+\.\d\d(?!\d)') { $bad += "two decimals: '$t'" }
    if ($x.px -lt 19.5) { $bad += "under 20 px ($($x.px) px): '$t'" }
  }
  Check "$state`: labels and numbers only ($($texts.Count) pieces of text; 8 words at most, no sentences, no ' s', nothing under 20 px)" ($texts.Count -gt 0 -and $bad.Count -eq 0) (($bad | Select-Object -First 5) -join ' | ')
}
function Has($texts, $rx) { return @($texts | Where-Object { [string]$_.t -cmatch $rx }).Count -gt 0 }
function Shot($name) { Cdp-Shot (Join-Path $shots "f2-friends-$name-test.png") }

$g = @'
window.__g = (o) => Object.assign({ active: true, session: false, driving: false, event: null, driverId: 'd2', draft: null, voiceDriver: true, voiceDraft: false,
  driver: 'Hayden', car: { key: 'gt4', name: 'BMW GT4', full: 'BMW M4 G82 GT4 Evo', aids: 'abs tc' }, track: { key: 'okayama', name: 'OKAYAMA', full: 'Okayama International Circuit' },
  wheel: 'light', wheelFeel: 8.0, wheelOwn: 20, line: true, lineKey: false, coach: true, board: true, lapsFeed: true, lastLap: null,
  times: [{ name: 'Alex', time: 92.871 }, { name: 'Hayden', time: 93.283 }, { name: 'Peter', time: 93.412 }, { name: 'Test', time: 95.004 }] }, o || {});
window.__fetched = []; const f0 = window.fetch; window.fetch = function (u) { window.__fetched.push(String(u)); return f0.apply(this, arguments); };
UI.live = () => false; true
'@
function Open-Frame {
  Cdp-Open "$base/v2/guest.html" 1920 1080 -Port $DevPort
  $null = Wait-Until "typeof Guest !== 'undefined' && typeof Fmt !== 'undefined' && typeof L !== 'undefined'" 15
  $null = Cdp-Eval $g
}
try {
  Section '1. setup: the car''s aids in the deck''s words, the spotter''s name as a label'
  Open-Frame
  $null = Cdp-Eval "Guest.take(window.__g()); true"; Start-Sleep -Milliseconds 400
  $t = Texts; Shot 'setup'
  Lint 'setup (aids on)' $t
  Check 'a car with ABS and traction control says AIDS ON (the deck''s word)' (Has $t '^AIDS ON$')
  Check 'the spotter line is SPOTTER · HAYDEN (no "Spotter says")' ((Has $t '^Spotter · Hayden$') -and -not (Has $t 'says'))
  Check 'the leaderboard shows laps as m:ss.mmm (1:32.871)' ((Has $t '^1:32\.871$') -and (Has $t '^1:35\.004$'))
  Check 'no instruction sentence at the top (DECK · START)' ((Has $t '^Deck · ') -and -not (Has $t '(?i)choose on|then press'))
  $null = Cdp-Eval "Guest.take(window.__g({ car: { key: 'mx5', name: 'MX-5 CUP', full: 'Global Mazda MX-5 Cup', aids: 'none' }, voiceDriver: false, times: [] })); true"; Start-Sleep -Milliseconds 300
  $t = Texts; Shot 'setup-noaids'
  Lint 'setup (no aids, no laps)' $t
  Check 'a car without aids says NO AIDS; a name CrewChief cannot say is SPOTTER · DRIVER; an empty board says NO LAPS' ((Has $t '^NO AIDS$') -and (Has $t '^Spotter · driver$') -and (Has $t '^No laps$'))

  Section '2. a new name being typed'
  $null = Cdp-Eval "Guest.take(window.__g({ draft: 'SAM', voiceDraft: true })); true"; Start-Sleep -Milliseconds 300
  $t = Texts
  Lint 'typing a name' $t
  Check 'typing: SPOTTER · SAM, and the deck''s DONE as a label (no "Type on the Stream Deck")' ((Has $t '^Spotter · SAM$') -and -not (Has $t '(?i)type on'))

  Section '3. in the car'
  $null = Cdp-Eval "L.v = Object.assign(L.v || {}, { IsOnTrack: 1, LapCurrentLapTime: 42.37, LapLastLapTime: 93.283, LapBestLapTime: 92.871, SessionTime: 1234, SessionTimeRemain: 1e9, Brake: 0.3, Throttle: 0.7, LapDistPct: 0.4 }); UI.live = () => true; Guest.take(window.__g()); Guest.frame(); true"
  Start-Sleep -Milliseconds 500
  $t = Texts; Shot 'drive'
  Lint 'in the car' $t
  Check 'LAST and BEST are m:ss.mmm (1:33.283, 1:32.871); the running clock is to the tenth (42.3)' ((Has $t '^1:33\.283$') -and (Has $t '^1:32\.871$') -and (Has $t '^42\.3$'))

  Section '4. a track record and a personal best: −0.412, no " s"'
  $null = Cdp-Eval "Guest.celebrate({ id: 7, kind: 'record', name: 'Hayden', time: 92.459, car: 'BMW GT4', track: 'OKAYAMA', beat: 'Alex', by: 0.412 }); true"; Start-Sleep -Milliseconds 900
  $t = Texts; Shot 'record'
  Lint 'track record' $t
  Check "the record line is BMW GT4 · OKAYAMA · ${minus}0.412 · Alex (no 'Beat', no ' s')" ((Has $t ("^BMW GT4 · OKAYAMA · " + $minus + "0\.412 · Alex$")) -and (Has $t '^1:32\.459$'))
  $null = Cdp-Eval "Guest.celebrate({ id: 8, kind: 'pb', name: 'Hayden', time: 93.001, car: 'BMW GT4', track: 'OKAYAMA', by: 0.282 }); true"; Start-Sleep -Milliseconds 900
  $t = Texts; Shot 'pb'
  Lint 'personal best' $t
  Check "a personal best: ${minus}0.282" (Has $t ($minus + '0\.282$'))
  $null = Cdp-Eval "Guest.celebrate({ id: 9, kind: 'record', name: 'Sam', time: 99.5, car: 'BMW GT4', track: 'OKAYAMA', beat: '', by: 0 }); true"; Start-Sleep -Milliseconds 900
  $t = Texts
  Check 'the first time anyone drives this car here: FIRST TIME (no "First entry" sentence)' (Has $t 'First time$')

  Section '5. the podium'
  $null = Cdp-Eval "Guest.celebrate({ id: 10, kind: 'podium', top: [{ name: 'Alex', time: 92.871, car: 'BMW GT4', track: 'OKAYAMA' }, { name: 'Hayden', time: 93.283, car: 'BMW GT4', track: 'OKAYAMA' }, { name: 'Peter', time: 93.412, car: 'BMW GT4', track: 'OKAYAMA' }] }); true"
  Start-Sleep -Milliseconds 900
  $t = Texts; Shot 'podium'
  Lint 'podium' $t
  Check 'the podium''s laps are m:ss.mmm' ((Has $t '^1:32\.871$') -and (Has $t '^1:33\.283$') -and (Has $t '^1:33\.412$'))
  Check 'no JS errors on the Friends screens' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
  Cdp-Close

  Section '6. the laps: irdash records them; a reload keeps the guest''s lap'
  Open-Frame
  # an irdash with the lap feed (lapsFeed): the frame watches its own lap list but sends nothing
  $sent = Cdp-Eval "(async () => { Guest.take(window.__g()); Guest.frame(); L.laps.push({ lap: 3, clean: true, time: 92.459 }); Guest.frame(); await new Promise(r => setTimeout(r, 300)); return window.__fetched.filter(u => u.indexOf('/api/guest/lap') >= 0).length; })()"
  Check 'with lapsFeed the frame sends no lap (irdash records it from its own feed)' ($sent -eq 0) "sent $sent"
  # the frame reloads (the shell reloads it on a www change, the stream drops): irdash already has the lap; /guest brings it back
  $null = Cdp 'Page.reload' @{ ignoreCache = $true }; Start-Sleep -Milliseconds 800
  $null = Wait-Until "typeof Guest !== 'undefined' && typeof Fmt !== 'undefined'" 15
  $null = Cdp-Eval $g
  $null = Cdp-Eval "Guest.take(window.__g({ times: [{ name: 'Hayden', time: 92.459 }, { name: 'Alex', time: 92.871 }], lastLap: { name: 'Hayden', time: 92.459, car: 'BMW GT4', track: 'OKAYAMA' } })); true"; Start-Sleep -Milliseconds 300
  $t = Texts
  Check 'after the reload the lap is on the board, first (1:32.459), from /guest' ((Has $t '^1:32\.459$') -and (Cdp-Eval "document.querySelector('.gb-row b').textContent") -eq 'Hayden')
  $re = Cdp-Eval "(async () => { Guest.frame(); await new Promise(r => setTimeout(r, 300)); return window.__fetched.filter(u => u.indexOf('/api/guest/lap') >= 0).length; })()"
  Check 'the reloaded frame does not send the lap again' ($re -eq 0) "sent $re"
  # an irdash from before F2 (no lapsFeed): the frame still sends each clean lap, once, as before the deploy
  $old = Cdp-Eval "(async () => { window.__fetched.length = 0; const g = window.__g(); delete g.lapsFeed; Guest.take(g); Guest.frame(); L.laps.push({ lap: 4, clean: true, time: 93.1 }); L.laps.push({ lap: 5, clean: false, time: 99 }); Guest.frame(); Guest.frame(); await new Promise(r => setTimeout(r, 300)); return window.__fetched.filter(u => u.indexOf('/api/guest/lap') >= 0); })()"
  Check 'an irdash without lapsFeed still gets the clean lap from the frame, once (not the unclean one)' (@($old).Count -eq 1 -and "$old" -match 't=93\.1$') "$old"
  Cdp-Close

  Section '7. the source: no number by hand'
  $gj = [regex]::Replace([IO.File]::ReadAllText((Join-Path $root 'dash\www\v2\guest.js'), [Text.Encoding]::UTF8), '(?m)//.*$', '')
  $hand = @('\.toFixed\(', "' s'", "\+ ' s", 'Math\.round\((?:n|g\.wheelOwn|ev\.by)\)', 'fmtLap\(', "'Beat '", "says", 'ABS \+ traction', 'No driver aids' | Where-Object { $gj -match $_ })
  Check 'guest.js: every lap through Fmt.lap, every difference through Fmt.gap, the wheel through Fmt.fixed; no " s", no "says", no sentence words' ($hand.Count -eq 0) ($hand -join ', ')
} catch { "  FAIL  $($_.Exception.Message) $($_.ScriptStackTrace)"; $fail++ }
finally {
  Cdp-Close
  $null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'tools\pretend-irdash.ps1') -Port $Port -Stop
}
''
"$pass passed, $fail failed."
if ($fail -gt 0) { exit 1 }
