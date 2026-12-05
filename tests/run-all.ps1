# Runs every test that is safe without the real sim, one after the other, and writes a summary.
#   powershell -ExecutionPolicy Bypass -File tests\run-all.ps1            (waits for a free rig, then runs everything)
#   powershell -ExecutionPolicy Bypass -File tests\run-all.ps1 -Only corners,perf
# Waits (up to -WaitMinutes, default 90) while the sim runs, a START was pressed in the last 10 minutes, or another test
# or deploy holds dash\deploy.lock. Tests that need Peter away (gallery live part) run only when he has had no input
# for 10 minutes. friends-live's real Test Drive is in that script and only runs when he is away.
#   powershell -ExecutionPolicy Bypass -File tests\run-all.ps1 -List     (prints the plan and the live list, runs nothing)
# Left out on purpose (the $live table below, each with its reason): tests that start the real sim, click the iRacing app,
# run the key exes or irdeck-cli, or hold the test hook; run those by hand with Peter away. The self-test checks that
# every tests\*-test.ps1 is registered or in $live.
# Output of each test: tests\last\<name>.txt. Summary: tests\run-all.last.txt (one line per test, FAIL lines listed).
param([string[]]$Only, [int]$WaitMinutes = 90, [switch]$SelfTest, [switch]$List)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'guard.ps1')

# The test's own "N passed, M failed" line is the count. ok/FAIL text is not: a Check inside a
# function that returns a value used to vanish from that text while the exit code was still 1.
function Get-TestTally($text, $rc) {
  # "N ok, M FAIL" too: corners-test ends that way and was read as "no summary line" (lead 2026-10-10)
  $rows = @($text | Where-Object { $_ -match '\d+\s+(?:passed|ok),\s+\d+\s+fail(?:ed)?\b' })
  $line = $null
  if ($rows.Count -gt 0) { $line = ("$($rows[$rows.Count - 1])").Trim() }
  $okN = 0; $failN = 0; $have = $false
  if ($line -match '(\d+)\s+(?:passed|ok),\s+(\d+)\s+fail(?:ed)?\b') {
    $okN = [int]$Matches[1]; $failN = [int]$Matches[2]; $have = $true
  }
  $bumped = $false
  if ([int]$rc -ne 0 -and $failN -lt 1) { $failN = 1; $bumped = $true }
  return @{ ok = $okN; fail = $failN; line = $line; have = $have; bumped = $bumped }
}
# name, script, extra arguments, needs Peter away (10 min without input). Order: the fast lints, the fast offline checks, the old suites, the page suites (headless Chrome),
# the long ones (real .ibt copies, compiles, ffmpeg), then the two that wait for Peter to be away. Every tests\*-test.ps1 is here or in $live below (the self-test checks).
$all = @(
  @{ n = 'bom-lint'; f = 'bom-lint-test.ps1'; a = @(); away = $false },        # every script with non-ASCII text carries the BOM
  @{ n = 'names'; f = 'names-test.ps1'; a = @(); away = $false },              # one name per job, deck titles vs GLOSSARY
  @{ n = 'design-lint'; f = 'design-lint-test.ps1'; a = @(); away = $false },  # design rules by reading files
  @{ n = 'dead-code'; f = 'dead-code-test.ps1'; a = @(); away = $false },      # deleted files stay deleted
  @{ n = 'guide-lint'; f = 'guide-lint-test.ps1'; a = @(); away = $false },    # every key the guide names exists
  @{ n = 'ignore'; f = 'ignore-test.ps1'; a = @(); away = $false },            # .gitignore keeps rig-only files out
  @{ n = 'voice'; f = 'voice-test.ps1'; a = @(); away = $false },              # W15: offline, compiles voice.cs's pure parts, pretend backend on 127.0.0.1
  @{ n = 'voicekey'; f = 'voicekey-test.ps1'; a = @(); away = $false },        # W15: offline, PASTE KEY with a fixture clipboard; the key never reaches a log
  @{ n = 'bugsweep-static'; f = 'bugsweep-static-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'log-bugs'; f = 'log-bugs-test.ps1'; a = @(); away = $false },        # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'log-quiet'; f = 'log-quiet-test.ps1'; a = @(); away = $false },      # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'log-roll'; f = 'log-roll-test.ps1'; a = @(); away = $false },        # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'crash-handler'; f = 'crash-handler-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'units-source'; f = 'units-source-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'timefmt'; f = 'timefmt-test.ps1'; a = @(); away = $false },          # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'fuel'; f = 'fuel-test.ps1'; a = @(); away = $false },                # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'pitloss'; f = 'pitloss-test.ps1'; a = @(); away = $false },          # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'laprules'; f = 'laprules-test.ps1'; a = @(); away = $false },        # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'placerule'; f = 'placerule-test.ps1'; a = @(); away = $false },      # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'identity'; f = 'identity-test.ps1'; a = @(); away = $false },        # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'mydrive-again'; f = 'mydrive-again-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'drivepick'; f = 'drivepick-test.ps1'; a = @(); away = $false },      # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'photo-order'; f = 'photo-order-test.ps1'; a = @(); away = $false },  # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'pickname'; f = 'pickname-test.ps1'; a = @(); away = $false },        # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'jobs'; f = 'jobs-test.ps1'; a = @(); away = $false },                # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'rigstate'; f = 'rigstate-test.ps1'; a = @(); away = $false },        # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'sdkreader'; f = 'sdkreader-test.ps1'; a = @(); away = $false },      # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'state-push'; f = 'state-push-test.ps1'; a = @(); away = $false },    # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'rigpage'; f = 'rigpage-test.ps1'; a = @(); away = $false },          # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'spot'; f = 'spot-test.ps1'; a = @(); away = $false },                # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'spotter-guard'; f = 'spotter-guard-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'session-guards'; f = 'session-guards-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'uiwait'; f = 'uiwait-test.ps1'; a = @(); away = $false },            # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'deckwatch'; f = 'deckwatch-test.ps1'; a = @(); away = $false },      # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'deckprofile'; f = 'deckprofile-test.ps1'; a = @(); away = $false },  # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'deck-refresh'; f = 'deck-refresh-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'build-irdeck'; f = 'build-irdeck-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'addon-install'; f = 'addon-install-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'hud-flag'; f = 'hud-flag-test.ps1'; a = @(); away = $false },        # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'df8-flags'; f = 'df8-flags-test.ps1'; a = @(); away = $false },      # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'df8-simhub-engine'; f = 'df8-simhub-engine-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'quietpc'; f = 'quietpc-test.ps1'; a = @(); away = $false },          # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'nvml'; f = 'nvml-test.ps1'; a = @(); away = $false },                # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'ops-o1'; f = 'ops-o1-test.ps1'; a = @(); away = $false },            # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'youtube-guide'; f = 'youtube-guide-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'cuts'; f = 'cuts-test.ps1'; a = @(); away = $false },                # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'restart-spotter'; f = 'restart-spotter-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'keymsg'; f = 'keymsg-test.ps1'; a = @(); away = $false },            # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'rig-apps'; f = 'rig-apps-test.ps1'; a = @(); away = $false },        # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'doctor-deck'; f = 'doctor-deck-test.ps1'; a = @(); away = $false },  # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'perf-verdict'; f = 'perf-verdict-test.ps1'; a = @(); away = $false }, # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'ailevel'; f = 'ailevel-test.ps1'; a = @(); away = $false },          # offline: source reading, a compile of one .cs, or a throw-away copy
  @{ n = 'corners';   f = 'corners-test.ps1';   a = @();                  away = $false },
  @{ n = 'gpsmap';    f = 'gpsmap-test.ps1';    a = @();                  away = $false },   # P0-05: real GPS track maps from .ibt Lat/Lon/Alt (offline copies + the measured line in map.js headless; needs the deployed irdash for its live route check)
  @{ n = 'perf';      f = 'perf-test.ps1';      a = @();                  away = $false },
  @{ n = 'pbdelta';   f = 'pbdelta-test.ps1';   a = @();                  away = $false },
  @{ n = 'data';      f = 'data-test.ps1';      a = @();                  away = $false },
  @{ n = 'overlays';  f = 'overlays-test.ps1';  a = @();                  away = $false },
  @{ n = 'dialog';    f = 'dialog-links-test.ps1'; a = @();               away = $false },
  @{ n = 'friends';   f = 'friends-test.ps1';   a = @();                  away = $false },
  @{ n = 'tow-wait';  f = 'tow-wait-test.ps1';  a = @();                  away = $false },
  @{ n = 'harness';   f = 'harness-check-test.ps1'; a = @();               away = $false },
  @{ n = 'guard-lock'; f = 'guard-lock-test.ps1'; a = @();                 away = $false },   # the cross-test lock (guard.ps1 Enter-TestLock): child copies take turns on a private mutex, no rig
  @{ n = 'replay';    f = 'replay-test.ps1';    a = @();                  away = $false },
  @{ n = 'mydrive';   f = 'mydrive-test.ps1';   a = @('-DeckOnly');       away = $false },
  @{ n = 'deckspeed'; f = 'deck-speed-test.ps1'; a = @();                 away = $false },
  @{ n = 'doctor';    f = 'doctor-test.ps1';    a = @();                  away = $false },
  @{ n = 'official';  f = 'official-test.ps1';  a = @();                  away = $false },
  @{ n = 'vault';     f = 'vault-test.ps1';     a = @();                  away = $false },
  @{ n = 'recorder';  f = 'recorder-test.ps1';  a = @();                  away = $false },   # C-06: made-up screen through the real recorder; its real-screen section skips itself unless Peter has been away 10 min
  @{ n = 'review';    f = 'review-test.ps1';    a = @();                  away = $false },
  @{ n = 'quickwins'; f = 'quickwins-test.ps1';  a = @();                  away = $false },
  @{ n = 'analysis';  f = 'analysis-test.ps1';  a = @();                  away = $false },   # C-30/C-34: analysis engines on real .ibt copies
  @{ n = 'workbench'; f = 'workbench-test.ps1';  a = @();                  away = $false },   # W1: channel endpoint on copies + the page headless
  @{ n = 'review-more'; f = 'review-more-test.ps1'; a = @();              away = $false },   # W4-5: REVIEW > MORE DATA (the trimmed workbench in the shell's frame; pretend irdash + headless Chrome, offline)
  @{ n = 'race-field'; f = 'race-field-test.ps1'; a = @();                  away = $false },   # W6: the race field log (a pretend 20-car race through the test hook, every number against the simulation), /analysis/race, the RACE page headless (needs the deployed irdash)
  @{ n = 'career';    f = 'career-test.ps1';    a = @();                  away = $false },   # W6c: the CAREER page - every session of a car + track (copies of real Corvette files, checked against iRacing's own lap times and the Session Review engine), the cache, 503 while driving, the page headless (the live part needs the deployed irdash)
  @{ n = 'keys';      f = 'keys-test.ps1';     a = @();                  away = $false },   # C-32: every deck key answers (its output is tests\last\keys.txt, the key table)
  @{ n = 'session-review'; f = 'session-review-test.ps1'; a = @();         away = $false },   # C-40: Session Review data on copies (the page went in D2)
  @{ n = 'deckscreens'; f = 'deck-screens-test.ps1'; a = @();              away = $false },   # C-42: ANALYSIS, SOUND, RACE SETUP deck screens + irdeck sound + irdash side (all pretend, offline)
  @{ n = 'home';      f = 'home-test.ps1';      a = @();                  away = $false },   # P1: Paddock HOME on the top screen (real data, headless 1920x1080, hidden while a pretend session runs; needs the deployed irdash)
  @{ n = 'copy-lint-offtrack'; f = 'copy-lint-offtrack-test.ps1'; a = @();                 away = $false },   # W5-6: no sentences on RIG, REVIEW's card and HOME (every fixture state, headless, offline); W2-5 adds the race page's mode
  @{ n = 'phone';     f = 'phone-test.ps1';     a = @();                  away = $false },   # P1: the iPhone app (pairing gate, QR decode, the app headless at 393x852, driving mode; needs the deployed irdash)
  @{ n = 'share';     f = 'share-test.ps1';     a = @();                  away = $false },   # P2: SHARE STUDIO - a pretend clip tied to real lap 7 gets the broadcast overlay (ffmpeg + NVENC), every number read back from the video against the .ibt, queue / driving refusal, the workbench chip and the phone clip screen headless (needs the deployed irdash)
  @{ n = 'copy-audit'; f = 'copy-audit-test.ps1'; a = @();                  away = $false },   # AU-1: every screen's visible text and every served text string against the banned patterns of docs\COPY-RULES.md (headless Chrome, real data; needs the deployed irdash)
  @{ n = 'copy-lint'; f = 'copy-lint-test.ps1'; a = @();                   away = $false },   # W2-5: no sentences on the race screen (over 3 words outside a name, full stops, you / your / will / please; the one fuel line), every fixture state + Peter's real 14 Nov race, headless, offline; the sibling of design-lint-test.ps1
  @{ n = 'pages-lint'; f = 'pages-lint-test.ps1'; a = @();                 away = $false },   # W11-B: the typography of HOME, RACES, REVIEW and RIG (no full stop, six words at most, the one dash, the middle dot, three-decimal laps, caps labels) + no U+2014 in dash\www\app; bite check
  @{ n = 'race-real'; f = 'race-real-test.ps1'; a = @();                   away = $false },   # W2-5: the race screen fed with Peter's real 14 Nov race (his .ibt + irdash's field log), standings, split, map and fuel line at every race minute, headless, offline
  @{ n = 'replay-jump'; f = 'replay-jump-test.ps1'; a = @();              away = $false },   # P2: SEE IN iRACING - the replay jump through the pretend SDK path (exact broadcast messages, refusals), the workbench buttons headless (needs the deployed irdash)
  @{ n = 'nightly';   f = 'nightly-test.ps1';   a = @();                  away = $false },   # W5-4: the 03:00 night check (offline: the script against a pretend irdash and a stand-in irdeck-cli, the clock rules with fake clocks, the wiring); the real night run is tests\nightly.ps1 by irdash's own clock
  @{ n = 'rig-leftovers'; f = 'rig-leftovers-test.ps1'; a = @();            away = $false },   # P5: the Simucube Tuner's blank box hidden (stand-in programs), MOST TO GAIN (scratch copies vs an independent computation), the iRacing UI window finder (the live part needs the deployed irdash)
  @{ n = 'cars';      f = 'cars-test.ps1';      a = @();                  away = $false },   # CP-1: iRacing's own car pictures (paddock\cars): the files and manifest, his cars' mapping from his .ibt files, served by irdash, the on-demand fetch refused during a session (sandbox), the pictures in a browser (needs the deployed irdash)
  @{ n = 'ac-screen'; f = 'ac-screen-test.ps1'; a = @(); away = $false },      # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'chart'; f = 'chart-test.ps1'; a = @(); away = $false },              # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'clock'; f = 'clock-test.ps1'; a = @(); away = $false },              # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-airace'; f = 'deck-airace-test.ps1'; a = @(); away = $false },  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-confirm'; f = 'deck-confirm-test.ps1'; a = @(); away = $false }, # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-hung'; f = 'deck-hung-test.ps1'; a = @(); away = $false },      # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-layout'; f = 'deck-layout-test.ps1'; a = @(); away = $false },  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-polish'; f = 'deck-polish-test.ps1'; a = @(); away = $false },  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-races'; f = 'deck-races-test.ps1'; a = @(); away = $false },    # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-reconnect'; f = 'deck-reconnect-test.ps1'; a = @(); away = $false }, # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-render'; f = 'deck-render-test.ps1'; a = @(); away = $false },  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'deck-review'; f = 'deck-review-test.ps1'; a = @(); away = $false },  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'friends-page'; f = 'friends-page-test.ps1'; a = @(); away = $false }, # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'format'; f = 'format-test.ps1'; a = @(); away = $false },            # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'map'; f = 'map-test.ps1'; a = @(); away = $false },                  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'races-page'; f = 'races-page-test.ps1'; a = @(); away = $false },    # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'races-screen'; f = 'races-screen-test.ps1'; a = @(); away = $false }, # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'races-hl'; f = 'races-hl-test.ps1'; a = @(); away = $false },        # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'review-card'; f = 'review-card-test.ps1'; a = @(); away = $false },  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'review-laps'; f = 'review-laps-test.ps1'; a = @(); away = $false },  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'review-last'; f = 'review-last-test.ps1'; a = @(); away = $false },  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'review-progress'; f = 'review-progress-test.ps1'; a = @(); away = $false }, # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'rig'; f = 'rig-test.ps1'; a = @(); away = $false },                  # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'race-page'; f = 'race-page-test.ps1'; a = @(); away = $false },      # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'racelive'; f = 'racelive-test.ps1'; a = @(); away = $false },        # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'shell'; f = 'shell-test.ps1'; a = @(); away = $false },              # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'startup'; f = 'startup-test.ps1'; a = @(); away = $false },          # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'page-audit'; f = 'page-audit-test.ps1'; a = @(); away = $false },    # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'reload'; f = 'reload-test.ps1'; a = @(); away = $false },            # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'request-rate'; f = 'request-rate-test.ps1'; a = @(); away = $false }, # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'contract-old-irdash'; f = 'contract-old-irdash-test.ps1'; a = @(); away = $false }, # offline: headless Chrome on static files or a pretend irdash on its own port
  @{ n = 'coach'; f = 'coach-test.ps1'; a = @(); away = $false },              # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'debrief'; f = 'debrief-test.ps1'; a = @(); away = $false },          # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'commentary'; f = 'commentary-test.ps1'; a = @(); away = $false },    # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'brakepoint'; f = 'brakepoint-test.ps1'; a = @(); away = $false },    # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'lockup'; f = 'lockup-test.ps1'; a = @(); away = $false },            # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'data-truth'; f = 'data-truth-test.ps1'; a = @(); away = $false },    # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'race-truth'; f = 'race-truth-test.ps1'; a = @(); away = $false },    # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'lap-truth'; f = 'lap-truth-test.ps1'; a = @(); away = $false },      # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'raw-data'; f = 'raw-data-test.ps1'; a = @(); away = $false },        # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'realworld'; f = 'realworld-test.ps1'; a = @(); away = $false },      # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'library'; f = 'library-test.ps1'; a = @(); away = $false },          # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'blackbox'; f = 'blackbox-test.ps1'; a = @(); away = $false },        # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'cpu-growth'; f = 'cpu-growth-test.ps1'; a = @(); away = $false },    # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'tools'; f = 'tools-test.ps1'; a = @(); away = $false },              # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'trackmap'; f = 'trackmap-test.ps1'; a = @(); away = $false },        # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'recorder-owner'; f = 'recorder-owner-test.ps1'; a = @(); away = $false }, # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'recorder-safety'; f = 'recorder-safety-test.ps1'; a = @(); away = $false }, # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'youtube'; f = 'youtube-test.ps1'; a = @(); away = $false },          # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'youtube-pack'; f = 'youtube-pack-test.ps1'; a = @(); away = $false }, # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'pi-check'; f = 'pi-check-test.ps1'; a = @(); away = $false },        # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'iracing-maps'; f = 'iracing-maps-test.ps1'; a = @(); away = $false }, # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'units'; f = 'units-test.ps1'; a = @(); away = $false },              # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'guestlaps'; f = 'guestlaps-test.ps1'; a = @(); away = $false },      # offline: real .ibt copies, a compile or ffmpeg; slower
  @{ n = 'friends-live'; f = 'friends-live-test.ps1'; a = @();             away = $true },
  @{ n = 'gallery';   f = 'gallery-test.ps1';   a = @('-PeterIsAway');    away = $true }
)

# Not run by run-all (start the real sim, click the iRacing app, run the key exes or irdeck-cli, or hold the test hook): run by hand with Peter away. n, file, why.
$live = @(
  @{ n = 'airace'; f = 'airace-test.ps1'; why = 'real AI RACE: -NeedAway, clicks the iRacing app through irdeck-cli, starts the sim' },
  @{ n = 'audio'; f = 'audio-test.ps1'; why = 'Enter-TestLock + irdash test hook, real loopback capture and windows' },
  @{ n = 'cosworth'; f = 'cosworth-test.ps1'; why = 'Enter-TestLock, opens the real Pi Toolbox on this PC' },
  @{ n = 'kids'; f = 'kids-test.ps1'; why = 'Enter-TestLock, a real keyboard and mouse hook (kids mode) and key exes' },
  @{ n = 'server-load'; f = 'server-load-test.ps1'; why = 'starts a real irdash copy in test mode and drives the test hook' },
  @{ n = 'deckguard'; f = 'deckguard-test.ps1'; why = 'starts real key exe copies of irdeck twice' },
  @{ n = 'deckpower'; f = 'deckpower-test.ps1'; why = 'runs the real irdeck-cli and irdeck (power step dry-run only)' },
  @{ n = 'deckstate-line'; f = 'deckstate-line-test.ps1'; why = 'runs the real irdeck-cli state' },
  @{ n = 'deck-behaviour'; f = 'deck-behaviour-test.ps1'; why = 'section 6 runs the real irdeck-cli' },
  @{ n = 'journeys'; f = 'journeys-test.ps1'; why = 'runs irdeck-cli forms against the running irdash' },
  @{ n = 'state-log'; f = 'state-log-test.ps1'; why = 'runs a copy of the real irdeck-cli' },
  @{ n = 'ac'; f = 'ac-test.ps1'; why = 'runs the real irdeck-cli and may reach the real AC unit' }
)

if ($SelfTest) {
  $bad = 0
  function Expect($name, $text, $rc, $ok, $fail) {
    $t = Get-TestTally $text $rc
    if ($t.ok -ne $ok -or $t.fail -ne $fail) { Write-Host "  FAIL  $name (got $($t.ok) passed, $($t.fail) failed)"; $script:bad++ }
    else { Write-Host "  ok    $name" }
  }
  Expect 'a non-zero exit with 0 failed counts as a failure' @('31 passed, 0 failed') 1 31 1
  Expect 'FAIL text is not the count' @('  FAIL  swallowed', '4 passed, 0 failed') 0 4 0
  Expect 'the script''s own failure count is kept' @('5 passed, 2 failed') 1 5 2
  Expect 'the ok, failed form is kept' @('3 ok, 1 failed') 0 3 1
  Expect 'the ok, FAIL form is kept (corners-test)' @('75 ok, 0 FAIL') 0 75 0
  Expect 'a FAIL line alone is still not a count' @('  FAIL  12 ok, x') 1 0 1
  # the table knows every test file (2026-12-04, W13-A): registered, or in $live with a reason
  function Account($name, $okNow, $detail) {
    if (-not $okNow) { Write-Host "  FAIL  $name $detail"; $script:bad++ } else { Write-Host "  ok    $name" }
  }
  $files = @(Get-ChildItem (Join-Path $PSScriptRoot '*-test.ps1') | ForEach-Object { $_.Name })
  $known = @(@($all | ForEach-Object { $_.f }) + @($live | ForEach-Object { $_.f }))
  $names = @(@($all | ForEach-Object { $_.n }) + @($live | ForEach-Object { $_.n }))
  $miss = @($files | Where-Object { $known -notcontains $_ })
  Account 'no test file is unaccounted for' ($miss.Count -eq 0) ('(' + ($miss -join ', ') + ')')
  $dupN = @($names | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
  Account 'no name is listed twice' ($dupN.Count -eq 0) ('(' + ($dupN -join ', ') + ')')
  $dupF = @($known | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
  Account 'no file is listed twice (registered and live)' ($dupF.Count -eq 0) ('(' + ($dupF -join ', ') + ')')
  $gone = @($known | Where-Object { $files -notcontains $_ })
  Account 'every listed file exists' ($gone.Count -eq 0) ('(' + ($gone -join ', ') + ')')
  $noWhy = @($live | Where-Object { -not $_.why })
  Account 'every live test has a reason' ($noWhy.Count -eq 0) ('(' + (($noWhy | ForEach-Object { $_.n }) -join ', ') + ')')
  Write-Host ("  plan: registered {0} of {1} test files ({2} live or manual)" -f $all.Count, $files.Count, $live.Count)
  if ($bad -gt 0) { exit 1 }
  Write-Host 'selftest ok'
  exit 0
}
$testFileCount = @(Get-ChildItem (Join-Path $PSScriptRoot '*-test.ps1')).Count
$planLine = 'registered {0} of {1} ({2} live or manual: {3})' -f $all.Count, $testFileCount, $live.Count, (($live | ForEach-Object { $_.n }) -join ', ')
if ($List) {   # the plan, nothing runs
  $planLine
  ''
  'run in this order:'
  foreach ($t in $all) { '  {0,-20} {1}{2}{3}' -f $t.n, $t.f, $(if ($t.a.Count) { ' ' + ($t.a -join ' ') } else { '' }), $(if ($t.away) { '   [waits for Peter away]' } else { '' }) }
  ''
  'live or manual (not run by run-all):'
  foreach ($t in $live) { '  {0,-20} {1}: {2}' -f $t.n, $t.f, $t.why }
  exit 0
}
New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot 'last') | Out-Null
[Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal'
$mx = New-Object Threading.Mutex($false, 'Local\paddock-run-all'); if (-not $mx.WaitOne(0)) { 'run-all is already running.'; exit 0 }

if ($Only) { $Only = @($Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }); $all = @($all | Where-Object { $Only -contains $_.n }) }   # -File passes 'a,b' as one string

function Rig-Wait($needAway) {
  $until = (Get-Date).AddMinutes($WaitMinutes)
  while ((Get-Date) -lt $until) {
    $why = Get-RigBusy
    $lock = Join-Path $root 'dash\deploy.lock'
    if (-not $why -and (Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 15) { $why = 'a test or deploy holds the lock (' + (Get-Content $lock) + ')' }
    if (-not $why -and (Test-Path (Join-Path $root 'dash\test-hook.on'))) { $why = 'the test hook is on (another test is running)' }
    if (-not $why -and $needAway -and [RigGuard]::IdleMinutes() -lt 10) { $why = 'Peter used the PC less than 10 minutes ago' }
    if (-not $why) { return $null }
    Start-Sleep -Seconds 30
  }
  return $why
}

$env:PADDOCK_RUN_ALL = '1'   # tests that write their own tests\last file (keys-test) leave it to this redirect
$sum = New-Object Collections.Generic.List[string]
$sum.Add("run-all started $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
$sum.Add($planLine); $planLine
foreach ($t in $all) {
  $skip = Rig-Wait $t.away
  if ($skip) { $sum.Add(('{0,-10} SKIPPED: {1}' -f $t.n, $skip)); continue }
  $out = Join-Path $PSScriptRoot "last\$($t.n).txt"
  $t0 = Get-Date
  $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot $t.f)) + $t.a
  & powershell.exe @args *> $out
  $rc = $LASTEXITCODE
  $text = Get-Content $out -ErrorAction SilentlyContinue
  $tally = Get-TestTally $text $rc
  $secs = ((Get-Date) - $t0).TotalSeconds
  $sum.Add(('{0,-12} {1} passed, {2} failed  (exit {3}, {4:N0} s)' -f $t.n, $tally.ok, $tally.fail, $rc, $secs))
  if ($tally.line) { $sum.Add('             ' + $tally.line) }
  if ($tally.bumped) { $sum.Add('             non-zero exit counted as a failure') }
  if (-not $tally.have) { $sum.Add('             (no "N passed, M failed" line: ' + (($text | Select-Object -First 2) -join ' / ') + ')') }
  if ($tally.fail -gt 0) { foreach ($f in @($text | Where-Object { $_ -match '^\s+FAIL\s' })) { $sum.Add('             ' + $f.Trim()) } }
}
$sum.Add("run-all finished $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
$sum | Set-Content (Join-Path $PSScriptRoot 'run-all.last.txt') -Encoding UTF8
$sum
