# Runs every test that is safe without the real sim, one after the other, and writes a summary.
#   powershell -ExecutionPolicy Bypass -File tests\run-all.ps1            (waits for a free rig, then runs everything)
#   powershell -ExecutionPolicy Bypass -File tests\run-all.ps1 -Only corners,perf
# Waits (up to -WaitMinutes, default 90) while the sim runs, a START was pressed in the last 10 minutes, or another test
# or deploy holds dash\deploy.lock. Tests that need Peter away (gallery live part) run only when he has had no input
# for 10 minutes. friends-live's real Test Drive is in that script and only runs when he is away.
#   powershell -ExecutionPolicy Bypass -File tests\run-all.ps1 -List     (prints the plan and the live list, runs nothing)
#   powershell -ExecutionPolicy Bypass -File tests\run-all.ps1 -Changed  (a card's run, W17-D: the fast lints plus every suite whose
#        $touches match a file changed since origin/main or changed in the working tree; prints which suites and why. -Changed -List: plan only)
#   powershell -ExecutionPolicy Bypass -File tests\run-all.ps1 -Nightly  (the away slot: the six fast lints, worktree-guard, voice, voicekey, the long suites with the recorder last, then the rest; -Nightly -List shows the order)
# The default run (no switch) is the full registered set: the lead runs it once before a deploy.
# Left out on purpose (the $live table below, each with its reason): tests that start the real sim, click the iRacing app,
# run the key exes or irdeck-cli, or hold the test hook; run those by hand with Peter away. The self-test checks that
# every tests\*-test.ps1 is registered or in $live.
# Output of each test: tests\last\<name>.txt. Summary: tests\run-all.last.txt (one line per test, FAIL lines listed).
param([string[]]$Only, [int]$WaitMinutes = 90, [switch]$SelfTest, [switch]$List, [switch]$Changed, [switch]$Nightly, [string]$Base = 'origin/main')
$env:PADDOCK_TEST = '1'; $env:PADDOCK_KEYMSG_OFF = '1'   # every suite it starts inherits these: no key message reaches the top screen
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
  @{ n = 'worktree-guard'; f = 'worktree-guard-test.ps1'; a = @(); away = $false },   # W20-A: tests find the live root; NOT RUN: worktree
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
  @{ n = 'career-sessions'; f = 'career-sessions-test.ps1'; a = @(); away = $false },   # W46-E: a lap is (session, lap number): a made-up two-session .ibt keeps the race's lap 3 as well as practice lap 3
  @{ n = 'keys';      f = 'keys-test.ps1';    a = @();                  away = $false },   # C-32: every deck key answers (its output is tests\last\keys.txt, the key table)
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

# what each suite covers (W17-D): path globs from the repo root, forward slashes, matched with -like against the files changed since
# origin/main. Read from each test's own paths, its helpers and fixtures; generous on purpose (a miss is worse than an extra run).
# A new suite needs a line here (the self-test checks). tests/fixtures/* and tests/tools/* are shared, so a change there picks many.
$touches = [ordered]@{
  'bom-lint' = 'tests/bom-lint-test.ps1 tests/tools/* tests/guard.ps1 tests/*.ps1 tools/*.ps1 *.ps1'
  'names' = 'tests/names-test.ps1 deck/layout.json src/keymsg.cs docs/GLOSSARY.md dash/src/keymsg.cs deck-intro/plugin.html dash/www/v2/perf.html dash/www/app/* docs/USER-GUIDE.md tests/guard.ps1'
  'design-lint' = 'tests/design-lint-test.ps1 dash/www/app/* dash/www/v2/*'
  'dead-code' = 'tests/dead-code-test.ps1 dash/www/app/* dash/src/irdash.cs dash/build.ps1 docs/ARCHITECTURE.md docs/OPERATIONS.md docs/USER-GUIDE.md docs/rework/evidence/15-wave4-facts.md deck-intro/plugin.html build-deck.ps1 dash/src/statebuilder.cs dash/www/v2/* src/s* tests/run-all.ps1 tests/fixtures/*'
  'guide-lint' = 'tests/guide-lint-test.ps1 deck/layout.json deck-intro/plugin.html docs/USER-GUIDE.md src/keymsg.cs dash/www/app/pages/race.js dash/www/app/pages/home.js dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html dash/src/voice.cs docs/GLOSSARY.md'
  'worktree-guard' = 'tests/worktree-guard-test.ps1 tests/guard.ps1 tests/gallery-test.ps1'
  'ignore' = 'tests/ignore-test.ps1 .gitignore dash/player-profile/* dash/data/* irdeck.log.1 dash/irdash.log.1 dash/maps/* overlays/presets/* dash/www/app/pages/home.js dash/src/doctor.cs'
  'voice' = 'tests/voice-test.ps1 dash/src/voice.cs dash/build.ps1 dash/src/irdash.cs dash/src/rigpage.cs dash/www/app/pages/rig.js dash/www/app/pages/rig.css docs/USER-GUIDE.md tests/voice-main.cs tests/fixtures/* tests/tools/* dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html dash/src/mydrive.cs dash/src/library.cs deck-intro/plugin.html'
  'voicekey' = 'tests/voicekey-test.ps1 dash/src/voicekey.cs dash/build.ps1 dash/src/irdash.cs dash/src/rigpage.cs dash/src/voice.cs dash/www/app/pages/rig.js dash/www/app/pages/rig.css docs/USER-GUIDE.md tests/voicekey-main.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'bugsweep-static' = 'tests/bugsweep-static-test.ps1 dash/www/phone/app.js dash/src/phone.cs dash/src/vault.cs dash/src/irdash.cs dash/www/v2/*'
  'log-bugs' = 'tests/log-bugs-test.ps1 dash/src/irdash.cs dash/src/phone.cs'
  'log-quiet' = 'tests/log-quiet-test.ps1 dash/src/logquiet.cs dash/src/gallery.cs dash/src/ac.cs dash/src/doctor.cs dash/src/irdash.cs dash/build.ps1 tests/log-quiet-dump.cs'
  'log-roll' = 'tests/log-roll-test.ps1 dash/src/log.cs dash/src/irdash.cs tests/log-roll-harness.cs'
  'crash-handler' = 'tests/crash-handler-test.ps1 dash/src/log.cs dash/src/irdash.cs dash/src/ac.cs dash/src/recaudio.cs tests/crash-harness.cs'
  'units-source' = 'tests/units-source-test.ps1 dash/src/statebuilder.cs dash/src/irdash.cs dash/src/review.cs dash/src/coach.cs dash/src/phone.cs dash/www/v2/core.js dash/www/app/lib/data.js dash/www/v2/workbench.js dash/www/app/pages/race.js tests/fixtures/* dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'timefmt' = 'tests/timefmt-test.ps1 dash/src/timefmt.cs dash/www/app/* dash/www/v2/* dash/build.ps1 tests/timefmt-main.cs dash/src/*.cs'
  'fuel' = 'tests/fuel-test.ps1 dash/src/fuel.cs dash/src/lapstore.cs dash/src/ibtfile.cs dash/build.ps1 tests/fuel-main.cs'
  'pitloss' = 'tests/pitloss-test.ps1 dash/src/pitloss.cs dash/src/log.cs dash/src/ibtfile.cs dash/build.ps1 tests/pitloss-ibt.cs tests/pitloss-main.cs'
  'laprules' = 'tests/laprules-test.ps1 dash/src/lapstore.cs dash/www/v2/* dash/build.ps1 dash/www/app/pages/* tests/lapstore-unit.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'placerule' = 'tests/placerule-test.ps1 dash/src/placerule.cs dash/build.ps1 dash/src/review.cs dash/src/highlights.cs tests/placerule-main.cs tests/fixtures/*'
  'identity' = 'tests/identity-test.ps1 dash/src/sessmatch.cs'
  'mydrive-again' = 'tests/mydrive-again-test.ps1 dash/src/aiagain.cs dash/src/officialcore.cs dash/src/mydrive.cs dash/www/app/pages/home.js tests/mydrive-again-dump.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'drivepick' = 'tests/drivepick-test.ps1 dash/src/drivepick.cs dash/src/officialcore.cs dash/src/mydrive.cs dash/src/irdash.cs src/irdeck.cs dash/www/app/pages/home.js dash/build.ps1 src/mydrive.cs tests/drivepick-unit.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'photo-order' = 'tests/photo-order-test.ps1 dash/src/galorder.cs dash/src/gallery.cs tests/photo-order-dump.cs'
  'pickname' = 'tests/pickname-test.ps1 src/testdrive.cs dash/src/officialcore.cs dash/www/app/pages/home.js src/mydrive.cs dash/src/mydrive.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'jobs' = 'tests/jobs-test.ps1 dash/src/jobs.cs dash/src/proc.cs dash/src/pending.cs dash/src/zorder.cs dash/src/log.cs dash/build.ps1 dash/src/recaudio.cs dash/src/deltabar.cs dash/src/spotterguard.cs tests/jobs-unit.cs'
  'rigstate' = 'tests/rigstate-test.ps1 dash/src/rigstate.cs dash/src/sdkreader.cs dash/build.ps1 dash/src/doctor.cs dash/src/data.cs tests/rigstate-unit.cs'
  'sdkreader' = 'tests/sdkreader-test.ps1 dash/src/sdkreader.cs dash/build.ps1 dash/src/irdash.cs tests/sdkreader-main.cs tests/fixtures/* tests/tools/*'
  'state-push' = 'tests/state-push-test.ps1 dash/build.ps1 dash/src/irdash.cs dash/www/v2/core.js tests/state-push-main.cs tests/fixtures/* tests/tools/*'
  'rigpage' = 'tests/rigpage-test.ps1 dash/src/rigpage.cs dash/build.ps1 dash/www/app/pages/startup.js dash/www/v2/player.js dash/src/doctor.cs tests/rigpage-main.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'spot' = 'tests/spot-test.ps1 dash/src/spotcore.cs dash/src/timefmt.cs dash/src/irdash.cs dash/src/spot.cs dash/build.ps1 build-irdeck.ps1 src/irdeck.cs src/spot.cs src/keymsg.cs tests/spot-unit.cs'
  'spotter-guard' = 'tests/spotter-guard-test.ps1 dash/src/spotterguard.cs src/irdeck.cs dash/src/irdash.cs dash/build.ps1 build-deck.ps1 deck/layout.json deck-intro/plugin.html src/deckrules.cs dash/www/app/* dash/www/v2/race.html dash/www/v2/core.js overlays/presets/* src/overlays.cs'
  'session-guards' = 'tests/session-guards-test.ps1 dash/src/rigstate.cs dash/src/irdash.cs dash/src/phone.cs dash/src/vault.cs dash/src/recorder.cs dash/src/doctor.cs deck-intro/plugin.html src/irdeck.cs src/spot.cs src/keymsg.cs src/overlays.cs src/official.cs deck-intro/install.ps1 dash/src/debrief.cs dash/www/app/pages/races.js dash/www/phone/app.js tests/session-guards-unit.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'uiwait' = 'tests/uiwait-test.ps1 src/uiwait.cs src/testdrive.cs build-irdeck.ps1'
  'deckwatch' = 'tests/deckwatch-test.ps1 dash/src/deckwatch.cs dash/src/irdash.cs dash/build.ps1'
  'deckprofile' = 'tests/deckprofile-test.ps1 src/deckprofile.cs dash/src/irdash.cs src/irdeck.cs build-deck.ps1 build-irdeck.ps1 dash/build.ps1'
  'deck-refresh' = 'tests/deck-refresh-test.ps1 tools/deck-refresh.ps1 build-deck.ps1 tools/deck-render.ps1'
  'build-irdeck' = 'tests/build-irdeck-test.ps1 build-irdeck.ps1 build-deck.ps1 deck/layout.json'
  'addon-install' = 'tests/addon-install-test.ps1 dash/src/addon.cs tools/addon-update.ps1 deck-intro/install.ps1 dash/build.ps1 dash/src/rigstate.cs dash/src/irdash.cs tests/addon-install-main.cs'
  'hud-flag' = 'tests/hud-flag-test.ps1 tools/hud-flag.ps1 tools/digital-flag-back-on.cmd'
  'df8-flags' = 'tests/df8-flags-test.ps1 tools/df8-flags.js dash/www/app/lib/flags.js dash/www/app/shell.js dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'df8-simhub-engine' = 'tests/df8-simhub-engine-test.ps1 tools/df8-flags.js'
  'quietpc' = 'tests/quietpc-test.ps1 tools/quiet-pc.ps1 tools/quiet-pc-setup.cmd tools/quiet-pc-setup-UNDO.cmd tools/quiet-pc-hidden.vbs dash/src/irdash.cs dash/src/statebuilder.cs dash/build.ps1 tests/quietpc-main.cs'
  'nvml' = 'tests/nvml-test.ps1 dash/src/nvml.cs tests/tools/*'
  'ops-o1' = 'tests/ops-o1-test.ps1 dash/build.ps1 dash/src/recorder.cs dash/src/vault.cs dash/src/recaudio.cs dash/src/irdash.cs dash/src/acrules.cs dash/src/gpsmap.cs tests/ops-o1-main.cs'
  'youtube-guide' = 'tests/youtube-guide-test.ps1 docs/YOUTUBE-SETUP.md .gitignore'
  'cuts' = 'tests/cuts-test.ps1 dash/src/cuts.cs dash/src/proc.cs dash/src/timefmt.cs dash/build.ps1 tests/cuts-main.cs tests/fixtures/*'
  'restart-spotter' = 'tests/restart-spotter-test.ps1 src/irdeck.cs'
  'keymsg' = 'tests/keymsg-test.ps1 dash/src/keymsg.cs dash/www/app/shell.js dash/www/v2/* dash/src/irdash.cs dash/build.ps1 src/keymsg.cs src/irdeck.cs src/foreground.cs tests/keymsg-unit.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'rig-apps' = 'tests/rig-apps-test.ps1 dash/src/rigapps.cs dash/build.ps1 dash/src/doctor.cs dash/src/irdash.cs src/irdeck.cs tests/rigapps-main.cs'
  'doctor-deck' = 'tests/doctor-deck-test.ps1 dash/src/deckwatch.cs dash/src/doctor.cs dash/src/irdash.cs tests/doctor-deck-main.cs'
  'perf-verdict' = 'tests/perf-verdict-test.ps1 dash/build.ps1 src/deckstate.cs dash/www/v2/* dash/src/perf.cs tests/tools/*'
  'ailevel' = 'tests/ailevel-test.ps1 dash/src/ailevel.cs dash/src/irdash.cs dash/build.ps1 deck-intro/plugin.html deck-intro/install.ps1 build-deck.ps1 deck/layout.json src/testdrive.cs tests/ailevel-unit.cs'
  'corners' = 'tests/corners-test.ps1 dash/src/corners.cs dash/www/v2/corners.js dash/www/v2/map.js dash/www/app/lib/map.js dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'gpsmap' = 'tests/gpsmap-test.ps1 dash/src/gpsmap.cs dash/build.ps1 dash/www/v2/map.js tests/fixtures/*'
  'perf' = 'tests/perf-test.ps1 dash/src/perf.cs tools/perf-tools.ps1 dash/www/v2/perf.* dash/src/perfdelta.cs dash/src/bench.cs'
  'pbdelta' = 'tests/pbdelta-test.ps1 dash/build.ps1 dash/src/deltabar.cs dash/src/refs.cs'
  'data' = 'tests/data-test.ps1 dash/src/irdash.cs tools/keep-iracing-local.cmd tools/keep-iracing-local-UNDO.cmd dash/src/data.cs'
  'overlays' = 'tests/overlays-test.ps1 deck-intro/plugin.html overlays/presets/quali.json overlays/presets/friends.json overlays/presets/* tests/deck-harness.ps1'
  'dialog' = 'tests/dialog-links-test.ps1 src/testdrive.cs src/irdeck.cs src/actions.cs'
  'friends' = 'tests/friends-test.ps1 dash/src/irdash.cs src/guest.cs dash/www/v2/guest.* deck-intro/plugin.html'
  'tow-wait' = 'tests/tow-wait-test.ps1 src/irdeck.cs src/guest.cs dash/www/app/shell.js dash/www/app/shell.css dash/www/v2/guest.css dash/src/deltabar.cs deck-intro/plugin.html dash/src/irdash.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'harness' = 'tests/harness-check-test.ps1 tests/run-all.ps1 tests/guard.ps1'
  'guard-lock' = 'tests/guard-lock-test.ps1 tests/guard.ps1'
  'replay' = 'tests/replay-test.ps1 dash/build.ps1 deck-intro/plugin.html docs/replay.md tests/deck-fixtures.ps1 tests/deck-harness.ps1 tests/deck-mock.js tests/fixtures/*'
  'mydrive' = 'tests/mydrive-test.ps1 tests/deck-fixtures.ps1 tests/deck-harness.ps1 tests/fixtures/* deck-intro/plugin.html dash/src/mydrive.cs src/mydrive.cs'
  'deckspeed' = 'tests/deck-speed-test.ps1 deck-intro/plugin.html tests/deck-fixtures.ps1 tests/deck-harness.ps1 tests/deck-mock.js tests/fixtures/*'
  'doctor' = 'tests/doctor-test.ps1 dash/src/doctor.cs dash/src/rigapps.cs dash/src/rigstate.cs dash/src/deckwatch.cs'
  'official' = 'tests/official-test.ps1 dash/src/officialcore.cs dash/src/official.cs build-irdeck.ps1 src/official.cs data/official/* dash/www/* dash/build.ps1 docs/official.md tests/official-unit.cs tests/fixtures/*'
  'vault' = 'tests/vault-test.ps1 dash/build.ps1 dash/src/vault.cs dash/src/recorder.cs dash/www/v2/*'
  'recorder' = 'tests/recorder-test.ps1 dash/src/recorder.cs tests/fixtures/* dash/src/recaudio.cs'
  'review' = 'tests/review-test.ps1 dash/src/review.cs dash/build.ps1 dash/src/irdash.cs dash/src/statebuilder.cs dash/src/analysis.cs docs/design/drive-v1/data/corners-127.json tests/review-main.cs tests/fixtures/* tests/tools/*'
  'quickwins' = 'tests/quickwins-test.ps1 dash/www/v2/* dash/src/debrief.cs dash/src/vault.cs'
  'analysis' = 'tests/analysis-test.ps1 dash/src/deepdive.cs dash/build.ps1 dash/src/analysis.cs dash/src/protools.cs'
  'workbench' = 'tests/workbench-test.ps1 dash/src/workbench.cs dash/build.ps1 dash/www/v2/workbench.js dash/www/app/pages/review-more.js tests/fixtures/* dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html dash/www/v2/workbench.html'
  'review-more' = 'tests/review-more-test.ps1 dash/www/app/pages/review-more.js dash/www/v2/* dash/src/vault.cs tests/run-all.ps1 tests/fixtures/* tests/tools/* dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'race-field' = 'tests/race-field-test.ps1 dash/src/field.cs dash/www/v2/workbench-race.js dash/build.ps1 tests/race-field-gen.cs'
  'career' = 'tests/career-test.ps1 dash/src/career.cs dash/build.ps1 dash/www/v2/workbench*'
  'career-sessions' = 'tests/career-sessions-test.ps1 dash/src/career.cs dash/src/analysis.cs dash/build.ps1'
  'keys' = 'tests/keys-test.ps1 build-deck.ps1 deck-intro/plugin.html src/irdeck.cs dash/src/*.cs deck-intro/install.ps1 deck/layout.json tools/deck-refresh.ps1 src/official.cs docs/COPY-RULES.md src/sound.cs build-irdeck.ps1 docs/USER-GUIDE.md'
  'session-review' = 'tests/session-review-test.ps1 dash/src/sessionreview.cs dash/www/v2/* dash/build.ps1 dash/src/irdash.cs src/deckguard.cs tests/sr-main.cs'
  'deckscreens' = 'tests/deck-screens-test.ps1 dash/src/sound.cs deck-intro/plugin.html build-irdeck.ps1 deck-intro/install.ps1 tests/deck-fixtures.ps1 tests/deck-harness.ps1 tests/fixtures/*'
  'home' = 'tests/home-test.ps1 dash/www/app/* dash/src/officialcore.cs dash/src/official.cs dash/src/irdash.cs dash/src/overlays.cs tests/official-unit.cs tests/fixtures/* dash/src/aiagain.cs'
  'copy-lint-offtrack' = 'tests/copy-lint-offtrack-test.ps1 dash/www/app/* dash/maps/t127-roadatlanta-full.json dash/src/review.cs dash/src/officialcore.cs dash/src/official.cs dash/www/phone/* dash/www/phone/index.html dash/www/v2/* tests/official-unit.cs tests/phone-layout.js tests/fixtures/* tests/tools/*'
  'phone' = 'tests/phone-test.ps1 dash/src/phone.cs dash/www/phone/* build-deck.ps1 deck/layout.json deck-intro/plugin.html tools/phone-allow.cmd docs/COPY-RULES.md dash/www/phone/app.css docs/GLOSSARY.md dash/src/rigstate.cs dash/www/phone/app.js tests/phone-layout.js tests/fixtures/* tests/tools/*'
  'share' = 'tests/share-test.ps1 dash/src/share.cs dash/build.ps1 dash/www/v2/workbench-share.js'
  'copy-audit' = 'tests/copy-audit-test.ps1 dash/www/v2/* dash/www/phone/* deck-intro/plugin.html dash/www/app/* dash/src/* src/*.cs tools/*.cmd docs/USER-GUIDE.md docs/rework/NIGHT-*.md docs/COPY-RULES.md'
  'copy-lint' = 'tests/copy-lint-test.ps1 dash/www/v2/race.html dash/maps/t127-roadatlanta-full.json dash/src/fuel.cs dash/src/lapstore.cs dash/src/ibtfile.cs dash/www/app/pages/rig.js dash/www/app/pages/rig.css tests/fixtures/* tests/tools/* dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'pages-lint' = 'tests/pages-lint-test.ps1 dash/www/app/* dash/src/officialcore.cs dash/src/official.cs tests/official-unit.cs tests/fixtures/* tests/tools/*'
  'race-real' = 'tests/race-real-test.ps1 dash/www/v2/race.html dash/src/fuel.cs dash/maps/t127-roadatlanta-full.json dash/src/lapstore.cs dash/src/ibtfile.cs tests/tools/*'
  'replay-jump' = 'tests/replay-jump-test.ps1 dash/src/replayjump.cs dash/build.ps1 dash/www/v2/workbench-race.js'
  'nightly' = 'tests/nightly-test.ps1 dash/src/nightlyrules.cs dash/src/irdash.cs dash/src/nightly.cs dash/build.ps1 src/deckprofile.cs dash/src/recorder.cs tests/nightly.ps1'
  'rig-leftovers' = 'tests/rig-leftovers-test.ps1 dash/build.ps1 build-irdeck.ps1 src/irdeck.cs dash/src/*.cs'
  'cars' = 'tests/cars-test.ps1 dash/src/cars.cs dash/www/v2/carpics.js tools/cars-build.ps1 dash/build.ps1'
  'ac-screen' = 'tests/ac-screen-test.ps1 deck-intro/plugin.html tests/deck-harness.ps1'
  'chart' = 'tests/chart-test.ps1 dash/src/workbench.cs dash/www/app/* tests/fixtures/*'
  'clock' = 'tests/clock-test.ps1 dash/www/app/* tests/tools/*'
  'deck-airace' = 'tests/deck-airace-test.ps1 deck-intro/plugin.html deck/keyart.js deck/layout.json src/deckguard.cs dash/src/irdash.cs tests/deck-fixtures.ps1 tests/deck-harness.ps1 tests/deck-mock.js tests/fixtures/*'
  'deck-confirm' = 'tests/deck-confirm-test.ps1 deck-intro/plugin.html tests/deck-harness.ps1 tests/deck-mock.js'
  'deck-hung' = 'tests/deck-hung-test.ps1 deck-intro/plugin.html deck/layout.json tests/deck-harness.ps1 tests/deck-mock.js'
  'deck-layout' = 'tests/deck-layout-test.ps1 deck/layout.json build-deck.ps1 deck/preview-*.png deck-intro/plugin.html deck-intro/install.ps1 deck/keyart.js src/irdeck.cs dash/www/phone/app.js src/deckguard.cs dash/src/irdash.cs src/keymsg.cs'
  'deck-polish' = 'tests/deck-polish-test.ps1 deck-intro/plugin.html dash/www/app/lib/format.js deck/layout.json tests/deck-fixtures.ps1 tests/deck-harness.ps1 tests/deck-mock.js tests/fixtures/* dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'deck-races' = 'tests/deck-races-test.ps1 deck-intro/plugin.html tests/deck-harness.ps1 tests/deck-mock.js tests/deck-races-nocross.js'
  'deck-reconnect' = 'tests/deck-reconnect-test.ps1 deck-intro/plugin.html dash/src/irdash.cs dash/src/doctor.cs tests/deck-harness.ps1 tests/deck-mock.js'
  'deck-render' = 'tests/deck-render-test.ps1 deck/preview-*.png tools/deck-render.ps1 deck/layout.json build-deck.ps1 deck-intro/plugin.html tests/deck-d4-lib.ps1 tests/deck-fixtures.ps1 tests/deck-harness.ps1 tests/fixtures/*'
  'deck-review' = 'tests/deck-review-test.ps1 deck-intro/plugin.html deck/keyart.js deck/layout.json dash/src/workbench.cs dash/src/official.cs dash/www/app/pages/review.js tests/deck-d4-lib.ps1 tests/deck-harness.ps1 tests/deck-mock.js tests/fixtures/* dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'friends-page' = 'tests/friends-page-test.ps1 dash/www/v2/guest.* dash/www/v2/guest.js tests/tools/* dash/src/irdash.cs'
  'format' = 'tests/format-test.ps1 dash/www/app/lib/format.js dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'map' = 'tests/map-test.ps1 dash/maps/t127-roadatlanta-full.json dash/www/app/* dash/maps/t166-okayama-full.json dash/maps/t298-snetterton-200.json tests/fixtures/*'
  'races-page' = 'tests/races-page-test.ps1 dash/www/app/* docs/USER-GUIDE.md tests/tools/*'
  'races-screen' = 'tests/races-screen-test.ps1 deck-intro/plugin.html dash/src/recorder.cs tests/deck-harness.ps1'
  'races-hl' = 'tests/races-hl-test.ps1 dash/www/app/*'
  'review-card' = 'tests/review-card-test.ps1 dash/www/app/* dash/maps/t127-roadatlanta-full.json dash/src/review.cs dash/src/debrief.cs tests/fixtures/* tests/tools/*'
  'review-laps' = 'tests/review-laps-test.ps1 dash/src/workbench.cs dash/maps/t127-roadatlanta-full.json dash/www/app/* tests/fixtures/* dash/src/review.cs'
  'review-last' = 'tests/review-last-test.ps1 dash/build.ps1 dash/src/review.cs dash/src/perf.cs dash/src/data.cs dash/src/sessionreview.cs dash/www/phone/app.js tests/review-last-main.cs tests/fixtures/* dash/www/app/pages/review.js dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'review-progress' = 'tests/review-progress-test.ps1 dash/www/app/* tests/fixtures/*'
  'rig' = 'tests/rig-test.ps1 dash/www/app/* dash/www/v2/* tests/fixtures/*'
  'race-page' = 'tests/race-page-test.ps1 dash/www/v2/race.html dash/www/app/pages/race.js dash/www/app/lib/format.js dash/www/app/shell.js dash/maps/t127-roadatlanta-full.json dash/www/app/pages/home.js tests/fixtures/* tests/tools/* dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'racelive' = 'tests/racelive-test.ps1 dash/src/racelive.cs dash/src/field.cs dash/build.ps1 dash/src/statebuilder.cs dash/src/sdkreader.cs tests/racelive-main.cs tests/fixtures/*'
  'shell' = 'tests/shell-test.ps1 tests/fixtures/* tests/tools/* dash/www/app/*'
  'startup' = 'tests/startup-test.ps1 dash/www/app/* tests/tools/*'
  'page-audit' = 'tests/page-audit-test.ps1 dash/www/* dash/src/irdash.cs'
  'reload' = 'tests/reload-test.ps1 dash/www/v2/core.js dash/src/irdash.cs'
  'request-rate' = 'tests/request-rate-test.ps1 dash/build.ps1 dash/www/v2/workbench.js deck-intro/plugin.html tests/deck-harness.ps1 tests/fixtures/* tests/tools/*'
  'contract-old-irdash' = 'tests/contract-old-irdash-test.ps1 tests/fixtures/* tests/tools/* dash/www/app/*'
  'coach' = 'tests/coach-test.ps1 dash/src/coach.cs dash/build.ps1'
  'debrief' = 'tests/debrief-test.ps1 dash/src/debrief.cs dash/build.ps1 dash/www/v2/* tests/fixtures/*'
  'commentary' = 'tests/commentary-test.ps1 dash/src/commentary.cs dash/www/v2/player.* deck-intro/plugin.html dash/build.ps1 dash/src/irdash.cs dash/www/v2/player.js dash/www/v2/player.css dash/www/app/* tests/commentary-main.cs tests/deck-harness.ps1 tests/deck-races-nocross.js'
  'brakepoint' = 'tests/brakepoint-test.ps1 dash/src/coach.cs dash/src/deepdive.cs dash/src/analysis.cs'
  'lockup' = 'tests/lockup-test.ps1 dash/src/deepdive.cs dash/src/analysis.cs'
  'data-truth' = 'tests/data-truth-test.ps1 tests/fixtures/* dash/src/sessionreview.cs dash/src/coach.cs dash/src/deepdive.cs dash/src/analysis.cs dash/src/review.cs'
  'race-truth' = 'tests/race-truth-test.ps1 tests/fixtures/* dash/src/vault.cs dash/src/debrief.cs dash/src/recorder.cs'
  'lap-truth' = 'tests/lap-truth-test.ps1 dash/build.ps1 dash/src/ibtfile.cs dash/src/lapstore.cs tests/lap-truth-main.cs tests/live-judge-harness.cs tests/fixtures/* tests/tools/*'
  'raw-data' = 'tests/raw-data-test.ps1 dash/build.ps1 tests/shot.ps1 tests/fixtures/* dash/src/rawdata.cs dash/www/v2/rawdata.*'
  'realworld' = 'tests/realworld-test.ps1 dash/src/realworld.cs tests/fixtures/*'
  'library' = 'tests/library-test.ps1 dash/src/library.cs dash/build.ps1 dash/src/irdash.cs dash/src/rigstate.cs dash/src/vault.cs dash/src/recorder.cs tests/library-main.cs'
  'blackbox' = 'tests/blackbox-test.ps1 dash/src/blackbox.cs dash/src/irdash.cs dash/src/bench.cs dash/src/perf.cs dash/src/nvml.cs dash/src/perfdelta.cs tests/fixtures/* tests/tools/*'
  'cpu-growth' = 'tests/cpu-growth-test.ps1 tests/fixtures/* tests/tools/* dash/www/app/*'
  'tools' = 'tests/tools-test.ps1 dash/src/irdash.cs dash/build.ps1 tests/fixtures/* tests/tools/*'
  'trackmap' = 'tests/trackmap-test.ps1 dash/build.ps1 dash/www/v2/map.js dash/src/gpsmap.cs dash/src/irdash.cs'
  'recorder-owner' = 'tests/recorder-owner-test.ps1 dash/build.ps1 dash/src/recorder.cs tests/recorder-owner-main.cs'
  'recorder-safety' = 'tests/recorder-safety-test.ps1 dash/src/recorder.cs dash/src/vault.cs dash/www/app/pages/races.js dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'youtube' = 'tests/youtube-test.ps1 dash/src/youtube.cs dash/build.ps1 dash/src/irdash.cs .gitignore tests/youtube-google.cs tests/youtube-main.cs'
  'youtube-pack' = 'tests/youtube-pack-test.ps1 dash/src/cuts.cs dash/build.ps1 docs/youtube-words.md dash/src/words.cs .gitignore dash/src/youtube.cs dash/src/library.cs dash/www/app/pages/races.js docs/USER-GUIDE.md tests/youtube-pack-main.cs dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'pi-check' = 'tests/pi-check-test.ps1 dash/build.ps1 docs/rework/evidence/16-pi-check.md tests/fixtures/*'
  'iracing-maps' = 'tests/iracing-maps-test.ps1 tools/extract-iracing-maps.ps1 .gitignore dash/src/irdash.cs dash/www/app/lib/map.js dash/www/app/pages/race.js dash/www/app/lib/* dash/www/app/shell.* dash/www/app/design.css dash/www/app/index.html'
  'units' = 'tests/units-test.ps1 dash/www/v2/workbench* dash/src/workbench.cs'
  'guestlaps' = 'tests/guestlaps-test.ps1 dash/src/guestlaps.cs dash/src/fuel.cs dash/src/lapstore.cs dash/src/ibtfile.cs dash/src/sdkreader.cs dash/src/irdash.cs dash/build.ps1 dash/www/v2/guest.js tests/guestlaps-main.cs'
  'friends-live' = 'tests/friends-live-test.ps1 dash/www/v2/guest.* src/guest.cs dash/src/irdash.cs'
  'gallery' = 'tests/gallery-test.ps1 dash/src/gallery.cs dash/src/irdash.cs dash/src/jobs.cs dash/build.ps1 tests/gallery-settle-main.cs tests/gallery-simwatch-main.cs'
}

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

# W17-D: the cadence. The fast lints run in every -Changed run; the long suites (over two minutes each, findings-pass-15 section 5,
# seconds measured 2026-12-04) run in -Changed only when their files change, and every night with -Nightly.
$fast = @('bom-lint', 'names', 'design-lint', 'dead-code', 'guide-lint', 'ignore')
$long = [ordered]@{ 'recorder' = 545; 'race-page' = 288; 'shell' = 155; 'deck-airace' = 107; 'mydrive' = 107; 'review-card' = 74; 'copy-lint' = 71 }

# W22-B the nightly order: the six fast lints first (a typo costs seconds, not an hour), then the worktree guard, then voice and voicekey
# (the suites a card most often breaks), then the long suites with the recorder LAST (545 s; the most likely to hit a lock or a busy rig),
# then everything else in the table's order. Every registered suite appears once.
function Get-NightlyOrder($table) {
  $seq = @($fast) + @('worktree-guard', 'voice', 'voicekey') + @($long.Keys | Where-Object { $_ -ne 'recorder' }) + @('recorder')
  $out = New-Object Collections.Generic.List[object]
  foreach ($n in $seq) { $e = @($table | Where-Object { $_.n -eq $n }) | Select-Object -First 1; if ($e -and -not $out.Contains($e)) { $out.Add($e) } }
  foreach ($e in $table) { if (-not $out.Contains($e)) { $out.Add($e) } }
  return $out.ToArray()
}

# W42-A: the phone suite runs its checks last to first (-Reverse) on odd days of the month, so order-dependence shows within two nights
function Test-ReverseNight([datetime]$d) { return ($d.Day % 2) -eq 1 }
function Get-NightlyArgs($table, [datetime]$d) {
  $out = New-Object Collections.Generic.List[object]
  foreach ($e in $table) {
    if ($e.n -eq 'phone' -and (Test-ReverseNight $d)) { $c = @{}; foreach ($k in $e.Keys) { $c[$k] = $e[$k] }; $c.a = @($e.a) + '-Reverse'; $out.Add($c) } else { $out.Add($e) }
  }
  return $out.ToArray()
}

# the files changed since $Base (the merge base, so main moving on does not count) plus the working tree's changed and new files
function Get-ChangedFiles {
  $set = New-Object Collections.Generic.List[string]
  $lists = @(
    @(git -C $root diff --name-only "$Base...HEAD" 2>$null),
    @(git -C $root diff --name-only HEAD 2>$null),
    @(git -C $root ls-files --others --exclude-standard 2>$null))
  foreach ($l in $lists) { foreach ($f in $l) { $g = ([string]$f).Trim() -replace '\\', '/'; if ($g -and -not $set.Contains($g)) { $set.Add($g) } } }
  return $set.ToArray()
}
# the -Changed plan: every fast lint, then each registered suite (in table order) whose touches match a changed file; why = the first match
function Get-Picked($changedFiles) {
  $rows = New-Object Collections.Generic.List[object]
  foreach ($t in $all) {
    $why = $null
    if ($fast -contains $t.n) { $why = 'fast lint (always)' }
    elseif ($touches.Contains($t.n)) {
      foreach ($g in ($touches[$t.n] -split '\s+' | Where-Object { $_ })) {
        $hit = @($changedFiles | Where-Object { $_ -like $g }) | Select-Object -First 1
        if ($hit) { $why = "$hit (matches $g)"; break }
      }
    }
    if ($why) { $rows.Add([pscustomobject]@{ n = $t.n; why = $why; t = $t }) }
  }
  return $rows.ToArray()
}
# a literal count in a check's title (W17-D: "a test does not carry a number the code owns"): '(11: ...' or '(32)' in the words of a Check or ok call
function Get-LiteralCounts {
  $hits = New-Object Collections.Generic.List[object]
  foreach ($file in Get-ChildItem (Join-Path $PSScriptRoot '*-test.ps1')) {
    $lines = [IO.File]::ReadAllLines($file.FullName)
    for ($i = 0; $i -lt $lines.Count; $i++) {
      foreach ($m in [regex]::Matches($lines[$i], "(?<![\w\$-])(?:Check|ok)\s+(?:'((?:[^']|'')*)'|""((?:[^""``]|``.)*)"")")) {
        $title = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
        if ($title -match '\((?![1-5]\d\d\))\d+(?:\)|:(?!\d))') { $hits.Add([pscustomobject]@{ file = $file.Name; line = $i + 1; text = $Matches[0] }) }
      }
    }
  }
  return $hits.ToArray()
}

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
  # W17-D: the touches table, the cadence lists, the -Changed picker and the literal-count lint
  $regN = @($all | ForEach-Object { $_.n })
  $noT = @($regN | Where-Object { -not $touches.Contains($_) -or -not ([string]$touches[$_]).Trim() })
  Account 'every registered suite has a touches entry' ($noT.Count -eq 0) ('(' + ($noT -join ', ') + ')')
  $strayT = @($touches.PSBase.Keys | Where-Object { $regN -notcontains $_ })
  Account 'every touches entry is a registered suite' ($strayT.Count -eq 0) ('(' + ($strayT -join ', ') + ')')
  $noSelf = @($all | Where-Object { $touches.Contains($_.n) -and @($touches[$_.n] -split '\s+') -notcontains ('tests/' + $_.f) } | ForEach-Object { $_.n })
  Account 'every touches entry names its own test file' ($noSelf.Count -eq 0) ('(' + ($noSelf -join ', ') + ')')
  $badList = @(@($fast) + @($long.Keys) | Where-Object { $regN -notcontains $_ })
  Account 'the fast and long lists name registered suites' ($badList.Count -eq 0) ('(' + ($badList -join ', ') + ')')
  $pk = @(Get-Picked @('dash/src/recorder.cs') | ForEach-Object { $_.n })
  Account 'bite: a pretend change to dash/src/recorder.cs picks the fast lints and recorder, not shell' ((@($fast | Where-Object { $pk -notcontains $_ }).Count -eq 0) -and $pk -contains 'recorder' -and $pk -notcontains 'shell') ('(' + ($pk -join ', ') + ')')
  $pk = @(Get-Picked @('docs/rework/1000x/PLAN.md') | ForEach-Object { $_.n })
  Account 'bite: a plan-only change picks the fast lints and nothing else' ($pk.Count -eq $fast.Count) ('(' + ($pk -join ', ') + ')')
  $lc = @(Get-LiteralCounts)
  $fixed = @($lc | Where-Object { $_.file -in 'session-guards-test.ps1', 'keys-test.ps1' })
  Account 'no literal count in a check title of session-guards or keys-test (the code owns the number)' ($fixed.Count -eq 0) ('(' + (($fixed | ForEach-Object { "$($_.file):$($_.line) $($_.text)" }) -join '; ') + ')')
  $lcRx = '\((?![1-5]\d\d\))\d+(?:\)|:(?!\d))'   # an HTTP status (403) and a lap time (1:23.4) are not counts
  Account 'bite: the literal-count pattern sees (11: and (32), not ($n), (403) or (1:23.456)' (('x (11: y' -match $lcRx) -and ('x (32) y' -match $lcRx) -and ('x ($n) y' -notmatch $lcRx) -and ('x (403) y' -notmatch $lcRx) -and ('x (1:23.456) y' -notmatch $lcRx))
  foreach ($h in @($lc | Where-Object { $_.file -notin 'session-guards-test.ps1', 'keys-test.ps1' })) { Write-Host ("  info  literal count in a check title: {0}:{1} {2}" -f $h.file, $h.line, $h.text) }
  # W22-B the nightly order
  $no = @(Get-NightlyOrder $all | ForEach-Object { $_.n })
  $firstN = @($fast) + @('worktree-guard', 'voice', 'voicekey')
  Account 'nightly: the six fast lints, then worktree-guard, voice, voicekey, first and in that order' (($no[0..($firstN.Count - 1)] -join ',') -eq ($firstN -join ',') -and $fast.Count -eq 6) ('(' + ($no[0..8] -join ',') + ')')
  $ri = $no.IndexOf('recorder'); $lastLong = @($long.Keys | ForEach-Object { $no.IndexOf($_) } | Measure-Object -Maximum).Maximum
  Account 'nightly: the recorder is the last of the long suites, and the long suites follow voicekey' ($ri -eq $lastLong -and @($long.Keys | Where-Object { $no.IndexOf($_) -lt $firstN.Count }).Count -eq 0 -and @($long.Keys | Where-Object { $no.IndexOf($_) -gt $ri }).Count -eq 0) ("(recorder at $ri, the last long at $lastLong)")
  Account 'nightly: every registered suite once, none lost' ($no.Count -eq $all.Count -and @($no | Group-Object | Where-Object { $_.Count -gt 1 }).Count -eq 0 -and @($regN | Where-Object { $no -notcontains $_ }).Count -eq 0) ("(" + $no.Count + " of " + $all.Count + ")")
  # W42-A: the alternate-night rule: odd days of the month run phone-test -Reverse, even days in order
  $ph = @($all | Where-Object { $_.n -eq 'phone' } | Select-Object -First 1)[0]
  $odd = @(Get-NightlyArgs $all ([datetime]'2026-12-05') | Where-Object { $_.n -eq 'phone' })[0]; $even = @(Get-NightlyArgs $all ([datetime]'2026-12-06') | Where-Object { $_.n -eq 'phone' })[0]
  Account 'nightly: phone-test runs with -Reverse on odd days of the month and in order on even days (31st odd, 1st odd)' (($odd.a -contains '-Reverse') -and -not ($even.a -contains '-Reverse') -and (Test-ReverseNight ([datetime]'2026-12-31')) -and (Test-ReverseNight ([datetime]'2026-12-01')) -and -not (Test-ReverseNight ([datetime]'2026-12-30'))) ('(odd: ' + ($odd.a -join ' ') + '; even: ' + ($even.a -join ' ') + ')')
  Account 'nightly: the alternate-night rule leaves the table itself alone and only phone changes' ($ph.a.Count -eq 0 -and @(Get-NightlyArgs $all ([datetime]'2026-12-05') | Where-Object { $_.n -ne 'phone' -and $_.a -contains '-Reverse' }).Count -eq 0) ''
  Write-Host ("  plan: registered {0} of {1} test files ({2} live or manual)" -f $all.Count, $files.Count, $live.Count)
  if ($bad -gt 0) { exit 1 }
  Write-Host 'selftest ok'
  exit 0
}
$testFileCount = @(Get-ChildItem (Join-Path $PSScriptRoot '*-test.ps1')).Count
$planLine = 'registered {0} of {1} ({2} live or manual: {3})' -f $all.Count, $testFileCount, $live.Count, (($live | ForEach-Object { $_.n }) -join ', ')
if ($Changed) {   # a card's run: the fast lints plus the suites its files touch
  $cf = @(Get-ChangedFiles)
  $picked = @(Get-Picked $cf)
  $planLine = 'changed: {0} file(s) since {1} or in the working tree; picked {2} of {3} registered suites' -f $cf.Count, $Base, $picked.Count, $all.Count
  $planLine
  foreach ($f in $cf) { '  changed  ' + $f }
  foreach ($p in $picked) { '  run      {0,-20} {1}{2}' -f $p.n, $p.why, $(if ($long.Contains($p.n)) { "   [long, about $($long[$p.n]) s]" } else { '' }) }
  $liveHit = @($live | Where-Object { $cf -contains ('tests/' + $_.f) } | ForEach-Object { $_.n })
  if ($liveHit.Count) { '  by hand  ' + ($liveHit -join ', ') + ' (live or manual: changed, not run here)' }
  $loose = @($cf | Where-Object { $c = $_; -not @($all | Where-Object { $touches.Contains($_.n) -and @($touches[$_.n] -split '\s+' | Where-Object { $_ -and $c -like $_ }).Count }).Count })
  foreach ($f in $loose) { '  info     no suite touches ' + $f }
  if ($List) { exit 0 }
  $all = @($picked | ForEach-Object { $_.t })
}
elseif ($Nightly) {   # the away slot (W22-B): the lints, then voice, then the long suites with the recorder last, then the rest
  $all = @(Get-NightlyArgs @(Get-NightlyOrder $all) (Get-Date))
  $planLine = 'nightly: six fast lints, worktree-guard, voice, voicekey, then the long suites ({0}, about {1} min), then the rest; {2}' -f ((@($long.Keys | Where-Object { $_ -ne 'recorder' }) + 'recorder') -join ', '), [Math]::Round((@($long.Values) | Measure-Object -Sum).Sum / 60), $planLine
  if ($List) { $planLine; foreach ($t in $all) { '  {0,-20} {1}{2}' -f $t.n, ($t.f + $(if ($t.a.Count) { ' ' + ($t.a -join ' ') } else { '' })), $(if ($long.Contains($t.n)) { "   [long, about $($long[$t.n]) s]" } elseif ($t.away) { '   [waits for Peter away]' } else { '' }) }; exit 0 }
}
if ($List) {   # the plan, nothing runs
  $planLine
  ''
  'run in this order:'
  foreach ($t in $all) { '  {0,-20} {1}{2}{3}' -f $t.n, $t.f, $(if ($t.a.Count) { ' ' + ($t.a -join ' ') } else { '' }), $(if ($t.away) { '   [waits for Peter away]' } elseif ($long.Contains($t.n)) { "   [long, about $($long[$t.n]) s]" } else { '' }) }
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
    $lock = Join-Path $script:LiveRoot 'dash\deploy.lock'
    if (-not $why -and (Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 15) { $why = 'a test or deploy holds the lock (' + (Get-Content $lock) + ')' }
    if (-not $why -and (Test-Path (Join-Path $script:LiveRoot 'dash\test-hook.on'))) { $why = 'the test hook is on (another test is running)' }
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
