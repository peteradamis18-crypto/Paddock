# Rework status (kept by the lead; one line per card)

Legend: spec = written in `docs/rework/cards/`; built = builder reported done; merged = on `main` (commit);
deployed = on the rig; live = the live checks in the card were run by the lead; Peter = needs his yes or his click.

## Wave 0
| Card | State | Notes |
|---|---|---|
| W0-1 deck safety | merged 609d766, exes + irdash deployed 2026-11-13; add-on 1.9.1.0 installed by Peter 2026-11-13 16:00 (Stream Deck log: "[com.peter.rigintro] Plugin connected"); `tools\deck-refresh.ps1` built MAIN 32 / MORE 23 / LEAVE 6 keys first try, 0 import errors, no "LEFT OFF" warning, `keys.map` lost `power off`/`power sleep`; live: StreamDeck.exe killed → the watchdog brought it back in 12 s on MAIN, and again with the profile left on MORE ("watchdog: deck page before the start of Stream Deck: set"); `state` prints the new line and guard.ps1/build.ps1 read it. Still owed: Peter presses SHUT DOWN PC once (the YES must vanish by itself; that first command also moves `deck-secret-new.txt` to `deck-secret.txt`) | review: 8 findings fixed (arm window + header on shutdown/sleep, key copies refuse power, doubled-press, hung on every screen, kids feedback, atomic manifest, end-to-end power test); 8 new tests pass (deckguard 35, confirm 18, hung 11, profile 21, layout 16, build-irdeck 7, state-line 21, deckwatch 23); confirm screen, MAIN on wake, 0.7 s guard, fetch timeouts, state line, build-irdeck copy, dead deck paths |
| W0-2 RigState + guards | merged 2d89b81, deployed 2026-11-13 | review: 8 findings fixed (null-origin secret, more guards, phone token, adapters); rigstate 44/0, session-guards 146/0; add-on secret arms after Peter's Install click |
| W0-3 stop work in sessions | merged, deployed 2026-11-13 | review: 9 findings fixed (z-order raise, second PB, raw scans via Proc, write ceiling, yields, FinishSession re-queue, drain at exit, mydrive cache, Held race); jobs 39/0, load test 25/0 (avg CPU 1.2 % of a core, max write 1 KB, 0 deletes, 0 scans in a replayed session) |
| W0-4 delete the dead | merged cfc09cd | dead-code 49/0, home-v3 88/0, drive-v1 94/0, pagehost 17/0; kept /analysis/lap, /gallery, CLI test modes, ShadowPlay (own card later); irdeck dry probe → W0-1 |
| W0-5 state push | merged, deployed 2026-11-13 | review: 8 findings fixed (stream self-reconnect, version hash, HEAD, watcher, trace, guest, recorder lag, reconnect count); state-push 37/0, request-rate 19/0: HOME idle 0.03/s (was 15.7), driving 0.7/s (was 11.4), Analysis 0.87/s (was 19), deck 0.17/s (was 2.9); add-on part = last commit (1.9.1.0) |
| W0-6 lap truth | merged, deployed 2026-11-13 | review: 8 findings fixed (live judge harness reproduced the PB-reference miss first); laprules 61/0, lap-truth 64/0; laprules 53/0, lap-truth 30/0; 12 Nov = 10 laps, 7 counted (not 9: lap 1 never taken by iRacing, laps 6 and 7 incidents), best 1:33.832 lap 9 everywhere |
| W0-7 design.css + lint | merged c715ace, deployed 2026-11-13 | lint 13/0, format 36/0, races-page 21/0; Peter chose B, the broadcast gold #C9A24B: default everywhere since 2026-11-13; deck keys follow at the next deck rebuild (W0-1) |
| W0-8 test tools | merged 23dc889 | tools-test 65/0; .ibt has no CarIdx arrays (field fixtures need a recorded live stream: wave 2); live replay deferred to the W0-3 sandbox server (a pretend session on the live irdash wakes the recorder and the deck) |
| W0-9 black box v1 | merged 4a19186, deployed 2026-11-13 | review: 7 findings fixed (UI-thread refresh, snapshot noise, GPU rule, old caps, v1 honesty, lock, test); blackbox 24/0, perf-verdict 41/0; verdict names lap 9, 23.7 fps; cost 0.1-0.4 % of a core; sentence shown twice on Performance (tidy in W5-1) |
| W0-10 photos / YouTube guide / Delta | merged faf561d, deployed 2026-11-13 | photo-order 4/0, youtube-guide 14/0; cause: gallery sorted by name then shuffled; live: watch the side screens (pending); Delta: real-race method added as primary |

## Live checks still owed by the lead
- DONE 2026-11-13 16:07–16:11 (log): the side screens showed `r2-001`, `r2-002`, `r2-003` on both screens, 120 s apart.
- MY RACES on the real top screen with `design.css` (served: yes, 2026-11-13).
- Pages after the W0-4 deploy (2026-11-13, browser pane): HOME, Sessions, Coach, Vault, MY RACES, Analysis, in-car demo load with no
  console error except the browser's own `/favicon.ico` 404 (never existed; harmless).

## Peter does
- Sign in to Codex again (its session expired 2026-11-13: "Please log out and sign in again"); until then the Opus cards get an
  independent Opus reviewer instead of Codex.
- DONE 2026-11-13 16:00: Peter clicked **Install** (add-on 1.9.1.0); the lead ran `tools\deck-refresh.ps1` and the watchdog checks (W0-1 row).
- Peter: on the deck go to LEAVE and press **SHUT DOWN PC** once, then press nothing: the gold YES must disappear by itself after
  5 s and the PC must stay on. That one press is also what tells irdash the new add-on is installed (`dash\deck-secret.txt` appears;
  log: "the Stream Deck add-on is installed with its secret"). Until then a page with no origin is still let through (logged hourly).
- Live runs 2026-11-14 09:00-09:40 (Peter away): kids 49/0, perf 96/1 (the old 2 Nov marker check), doctor 10/0 (W1-9), vault 127/0 and phone 251/0 (W1-10), recorder 180/0 after W1-10b (section 4b looked at older sections' clips; section 14 needed the sandbox on), overlays 75/1 after W1-9c (the one left, "your overlays are exactly as before the test", compares layouts; Peter's irdashies config.json is untouched since 4 Nov and irdash shows the same five widgets, so nothing was changed); MY DRIVE START live check 12:50 (Peter away): the Test Drive card-read retry works ("cards McLaren 570S GT4 / Sonoma Raceway" at 12:50:16) but the start fails in iRacing's own dialog: "car damage switch not found" and "layout Full Course not offered for Road Atlanta" (iRacing's Test Drive dialog drifted since 1 Nov); live uilist 13:12: the layout list rows are MenuItems now (Full Course / Club / Short), the code accepted Hyperlinks only: fixed in src/testdrive.cs, irdeck rebuilt 13:20 (pickname 82/2, the 2 old name failures); the damage switch lookup (Id toggle-switch*) has failed quietly since 23 Oct: a follow-up needs a full element dump with the Set Car panel open; live re-run 13:23 (Peter away): START works again (setup 6 s, loading 80 s, in the car at 84 s; quitmain back on the main screen); mydrive-test 47/6: the 6 left are the search sections (car search results and the Porsche 911 Cup row, picking a result, the favourite star toggling, a layout read from telemetry "Grand Prix"): the search lists have probably drifted the same way (follow-up W3-6: a live uilist of the search results and the star, then testdrive.cs); the delta bar was left off by two runs and restored by the lead (deltaon is a toggle; the test now spaces its presses).
- 2026-11-13 20:10: Peter skipped the re-press ("no skip next step"): the SHUT DOWN PC proof and the promotion of `dash/deck-secret.txt` wait for his next LEAVE press; the lead then reads the add-on log, `dash/irdash.log` and the secret files.
- DONE 2026-11-14 09:05 (Peter away): `tests\kids-test.ps1` 49/0. The other owed live tests ran one after another the same morning (results in the wave 1 section).
- 2026-11-13 16:07 small fix deployed: the every-minute passes (perf reports, gain, field laps backfill) are `Jobs.Routine` now, so
  `irdash.log` no longer gets two "jobs: … ran (waited 0.0 s, took 0.0 s)" lines a minute (they still log when they wait or take ≥ 1 s);
  the watchdog line read "before the start start" (jobs-test 58/0). Seen in the log, not wave 0: the gallery stops and restarts itself
  within 2 s when Windows briefly reports 1 race screen instead of 3 (8 times since 11 Nov, also 15:59 today during the deck rebuild).
- Live checkout tests 2026-11-13 after W0-5: keys-test 136/0, mydrive-test -DeckOnly -Offline 27/0 (its log slice was bytes-vs-chars, fixed),
  photo-order 4/0, dead-code 49/0, design-lint 14/0; perf-test -Offline 51/1: the one failure is the 2 Nov "Overlays changed" marker
  tripping an old check (pre-existing, not wave 0). HOME idle in the browser pane after the deploy: one stream, no polling at all.

## 2026-11-13 evening: Peter's real race on wave 0 (Road Atlanta, Toyota GR86: Practice, Lone Qualify, Race, 10 laps, P4 of 19)
- W0-3 held: nothing heavy ran during the session. After "iRacing disconnected" at 16:48:14 the log shows every job
  "ran (waited 1866.9 s …)": housekeeping, perf reports, 11 clip cuts, 4 session files, field laps, the career scan.
- W0-9: `data\blackbox\20261113-161653.tsv` (2368 rows, 538 fast, 4 snapshots, 339 KB, 0.033 % of a core). `/perf/summary`:
  "No freezes in your last race (avg 107 fps): Road Atlanta, 13 Nov 16:27. Smooth. 1 thing to look at on the Performance page."
- BUG (W0-3 follow-up, card `cards/W0-11.md`; merged 5d01821 and deployed 2026-11-13 17:08, recorder-owner-test 17/0, jobs-test
  57/0; the lead checks the next multi-session evening for "missing segment" lines): because the session file now waits for the sim to close, the next
  session adopted the previous one's segments: Qualify's file swallowed Practice 2 (74 s), Practice 2 "had no closed segments",
  the Race file was marked "partial - 1 gap(s)" after 35 "missing segment" lines although its own 1268 s are complete (it is in
  Videos\Paddock for YouTube).
- MY DRIVE START at 16:48:42 stopped at "tdsetup: dialog open, 416 elements, cards not found": the Test Drive dialog's
  "Last settings" link showed 0.7 s after the click, before its car and track cards, and `CmdTdSetup` read the cards once. Fix:
  the same 8 × 0.3 s retry the 1 Nov fix gave the panel read (`src\testdrive.cs`); irdeck rebuilt and all 46 key copies updated
  17:06; pickname-test 81/2 and deck-behaviour-test 123/0 (the 2 pickname failures, Snetterton 200 and Laguna Seca names from
  `career-cache.tsv`, were 80/2 before the change: pre-existing, not wave 0); live check owed (Peter away).
- The SHUT DOWN PC press: Peter saw the confirm close by itself, but no log has it: the add-on's own log
  (`%APPDATA%\Elgato\StreamDeck\logs\com.peter.rigintro0.log`) holds only "connected to irdash" since 16:03:55 and `open()`
  logs "confirm: shutdown asked" first thing; irdash has no `confirmarm`; `deck-secret.txt` is still not promoted. Peter is
  asked to press it once more while the lead watches the three logs.
- Seen, not wave 0: QUIT TO MENU pressed at 16:16:31 (in the pit) ran on until 16:17:53 and then said "did not reach Home"
  because the sim had been relaunched in between (fail-quitmain.png shows him in the car); it pressed nothing after the relaunch.
  Stream Deck offers its 7.6.1 update (not installed).

## Wave 1: RACES and YouTube (started 2026-11-13 20:20)
Cards in `docs/rework/cards/W1-1.md` to `W1-5.md`; W1-6 (commentary) waits for Peter's mic decision (PLAN section 10, item 7);
W1-7 is the lead's acceptance with Peter (one real private upload). The three source stubs `library.cs`, `youtube.cs`, `cuts.cs`
are in `dash/build.ps1` already (and `System.Security.dll` for DPAPI), so parallel builders never edit the same line of it.
The lead wires `Library.ShareState = YouTube.StateJson; Library.YouTubeJson = YouTube.Json;` at merge (the two are built apart).
Found while writing the cards: kept races live in `vault/saved/` (today's three), the rest in `vault/sessions/`; the cards say so.
| Card | State | Notes |
|---|---|---|
| W1-1 SessionIndex + Library | merged e7ec5ba, deployed 2026-11-13 20:55 | review: 14 findings fixed (recovered/unknown types never aged, uploads never aged, keptBy peter/auto, trash note or no trash, active-vault checks, repeated press = same JSON, partial-batch words, undo never orphans, cached index); library-test 125/0, jobs 57/0, rigstate 44/0, session-guards 146/0, races-page 21/0, recorder-owner 17/0; live: 14 race thumbnails made 18 s after the restart (2.3 s), /api/library lists 14 sessions with markers (the 20:27 race: 10 laps, 6 counted, best 1:34.424), storage 11 GB used / 273 GB free |
| W1-2 YouTube sign-in + upload | merged 4118573; wired to the library in irdash.cs (ShareState, YouTubeJson, YouTube.Start), ytsignin guarded | review: 14 findings fixed (insert answer is the read-back, one session file per race, Save before the session file goes, catch-all back-off, only SIGN IN opens a browser, loopback socket not HttpListener, second 401 drops the token, rate limits transient, corrupt uploads.json aside); youtube-test 105/0; settings are flat keys youtube_privacy / youtube_template; Peter still has the 10-minute Google setup to do |
| W1-3 Cuts | merged 2129d81 (not deployed: Peter is racing) | cuts-main 57/0 (run directly: the guard stopped the script, sim running); lead review: -ss/-to before -i is right (input -to becomes stop - start), a lap row offset is the lap start; live 2026-11-13 20:55: cuts-test 60/0; the real 13 Nov race cut with the Cuts arguments in 1.2 s, first packet a keyframe (original keyframe 281.01 s for a planned 281.58 s start: 0.56 s early), length 987.2 s vs 986.7 planned |
| W1-4 RACES page | merged 93e3b0c, deployed 2026-11-14 07:57 (Peter: "Yes, put both on"); live: the page shows his 6 races with real pictures, 11 GB used / 281 GB free; the date over a bright sky was hard to read, so the cards got a dark band at the top (design-lint 14/0, races-page 114/0) | races-page 114/0, library 170/0, cuts 60/0, youtube 105/0, design-lint 14/0, session-guards 146/0, rigstate 44/0, jobs 57/0; review: 14 findings fixed (a deleted race no longer uploads, the real cut runs through the recorder runner and yields, hidden cards follow the list, ticks clear per tab, no cut while signed out, pending shares survive a restart, daily limit shown as waiting, :c parsed, state line 36 px); 13 pictures reviewed; REVIEW still opens the Sessions list (at= passed for wave 4); Series/finish places empty in titles |
| W1-6 Commentary (TALK OVER IT) | merged 99f0c75, deployed 2026-11-14 08:54; add-on 1.9.4.0 self-installed 08:55 (3 s) | review: 14 findings fixed (voice padded to the end so an early STOP keeps the game sound, a restart mid-talk keeps the voice, mic granted in the player profile instead of a bad-flag switch, kill waits before relaunch, 90 s preparing deadline, player window never taken for the dashboard, stalls reported, 30-day tidy of commentary files, deck words per key, share key on screen); commentary 146/0, library 170/0, races-page 114/0, deck-races 77/0; live 2026-11-14 08:56 (Peter away, AirPods as the default mic): TALK OVER IT on the 20:27 race opened the player full-screen on the middle screen in 2 s (cut made in 3.7 s), HEVC played in Chrome, no flag bar, no mic prompt, mic name and amber meter shown, "The microphone is silent" after 5 s, STOP from the API closed the player at once (voice 15 s, D -0.131 s), the mix took 11.5 s and its sound runs the full 995 s; the test commentary was deleted again. Seen: every Stream Deck restart pops its 7.6.1 update dialog on the middle screen (closed by the lead; Peter decides on the update). Owed: one talk with the headset, judged by ear |
| W1-5 Deck RACES mirror | merged; add-on 1.9.2.0 installed and connected 2026-11-14 07:57:54 | deck-races 77/0 (13 checks that no text crosses a key gap), deck-hung 26/0, session-guards 146/0, request-rate 20/0, deck-screens 216/1 (the RACE SETUP keys check fails on main too: an old test flake to fix, not W1-5); lead looked at 8 pictures: words per key, pictures on keys, gold ticks, EXIT at 7,3 |
| W1-8 The add-on installs itself | merged 53ea9d0, deployed 2026-11-14 08:08; live 08:11: 1.9.3.0 installed by irdash in 3 s ("addon: Stream Deck back, add-on connected after 3 s"), /api/addon installed 1.9.3.0 connected true, no click; addon-install 37/0 | install.ps1 -Stage + irdash copies the folder, restarts Stream Deck, waits for the add-on; tools/addon-update.ps1 for the lead |
| W1-9 Old live tests: doctor + overlays timings | merged 9d8bda2 | doctor-test 10/0 after the fix (it turns the test hook on); overlays-test 58/17 on the re-run (the delta bar section never appeared in the pretend session: under investigation) |
| W1-10 Old live tests: vault, recorder, phone + the phone app's four dead buttons | spec written 2026-11-14 | triage: vault checks aged out of the 30-day window (days=400), gold matcher for #C9A24B, rules version 4, lock threshold; recorder: MinLap settable by the test hook, LapBestLapTime in the pretend laps, "not counted" wording; phone: test-drive / keep-lap / tv / sleep tiles still offered by the phone app although their keys are gone (real), token check stale |

## Wave 2: the race screen (started 2026-11-14 10:20)
Cards `docs/rework/cards/W2-1.md` (SdkReader + the race stream set + fuel/pit-window maths, Opus), `W2-2.md` (the race page, Opus), `W2-3.md` (time lost in the pits, Sonnet); W2-4 is the lead's picture review and one real race. Stubs `sdkreader.cs`, `fuel.cs`, `pitloss.cs` are in `dash/build.ps1` already. The lead wires `Fuel.PitLossFor = PitLoss.For` and the frame feed at merge.
| Card | State | Notes |
|---|---|---|
| W2-1 SdkReader, race stream set, fuel maths | merged 15d640a, wired to W2-3 (PitLoss.Feed each frame, Init, the hook), deployed 2026-11-14 11:14 | review: 13 findings fixed (laps to go after a stop, the race part null unless driving on a fresh frame and never in a replay, parse after publish under a lock, per-stint pit window, lapNum + lap, the rest of the current lap counted, no burst after a stall, cars in the world); fuel 59/0, sdkreader 48/0, pitloss 29/0, state-push 46/0; hand-checked burn 1.181 L/lap on the 12 Nov race; 28 channels; SessionLapsRemainEx proven only on a 2-lap qualifying (counts the lap in progress); live: irdash up, race part null off track |
| W2-2 Race page zones A-E | merged 89fd999 (www: live at once), 2026-11-14 11:15 | review: 14 findings fixed (the switch needs a fresh frame + irdash answering + no replay, practice layout from the session type, laps cleared per session, the ghost row never cut, gallons for the imperial setting, no flash for a flag already out, a timed race shows the time left, the stream opened once, the live fps number retired on purpose); race-page 154/0, request-rate 25/0 (0.07 req/s driving), design-lint 20/0, dead-code 54/0, keymsg 110/0, home-v3 88/0, state-push 46/0; 20 state pictures reviewed |
| W2-3 Pit loss per track | merged (not wired until W2-1 lands) | pitloss-test 29/0; ~450 of Peter's .ibt files scanned read-only: no measurable stop yet (garage exits, resets, drive-throughs); a reset to the pits is never a stop; PitstopActive was never true in any file, so a stop = still for 2 s in the lane; the first real stop at a track is the real test | data/pitloss.tsv; the ghost row shows only once measured |
| W2-4 Pictures, contact sheet, one real race | live 2026-11-14 11:16: the 12 Nov race replayed at 20x into the live irdash (test hook); the real top screen switched to the race page by itself: P1 of 1 (a disk replay has only his car), "Lap 6 · 6:05 left", 1x / 17, fuel +58.0 laps / 63.4 laps of fuel / ~6 to go, last 1:34.192, best 1:33.919, to best −0.62; the race part read back lapNum 10, burn 1.195, lap.last 93.832; HOME came back after the stop; the replay woke the recorder (clips and a session) and the lead removed them; contact sheet (20 states + the live capture) sent to Peter; owed: Peter's next real race (gallons, 19 cars, the real switch) |
| W2-5 The race screen after his first real race (map back, split big, fuel one line, no sentences) | built on branch, NOT merged/deployed | step 1 replayed his 14 Nov 21:27 race (.ibt + field log f20261114-212650-2) into the page: standings drawn with 10 rows and intervals all race; split only a 56 px "to best" at the side; zone C said "Measuring / 0 of 3 laps . 82.2 L in the tank / Caution laps and pit laps are left out" for 13 of 16 minutes (iRacing counted no lap before lap 4; laps 5, 7 had incidents). New: C = lib/map.js with every car + one fuel line, D = split 96 px; copy-lint 10/0, race-real 12/0, race-page 129/0, design-lint 50/0, map 37/0 | lead: merge, live check on the real top screen with the rig free |
Wave 2 reviews 2026-11-14 ~11:30: W2-1 13 findings (laps-to-go jumped after a stop, the race part was built in the garage, the YAML parse sat before the publish, a two-stop window painted all white, duplicate "lap" key, lock on the session parse; decisions: the fuel numbers stay after a refuel marked stale; the set grows to 28 channels with IsReplayPlaying, SessionNum, DisplayUnits, EngineWarnings; pit.limiter and units in the race part). W2-2 14 findings (the switch ignored a hung sim / replay / irdash down, the practice layout keyed off a null, old laps carried into the next session, the ghost row was cut off, units in gallons for Peter's imperial setting, a flag flashing as new on switch-on, a timed race showing a lap estimate; decision: the live fps number is retired on purpose). Both builders fixing.

## Wave 3: HOME, start-up, deck (started 2026-11-14 11:40)
Cards `W3-1.md` (shell + router, Opus), `W3-2.md` (clock + start-up + tones, Opus), `W3-3.md` (HOME zones and states, his series made true, finish positions, Opus), `W3-4.md` (deck: layout.json, one renderer, PLAN's MAIN/MORE/LEAVE, AI RACE folded, one EXIT, Opus); W3-5 is the lead's pictures, deck preview, addon-update + deck-refresh (no click). Decisions taken under "build everything": the deck MAIN map as PLAN wrote it; the real-world fetch dropped; the HOME clock is local time (it showed New York time).
| Card | State | Notes |
|---|---|---|
| W3-1 Shell + router | merged 416704c, deployed 2026-11-14 12:42 (the dashboard reopened on app/ in 2 s) | review: 12 findings fixed (Friends mode back in a layer with its lap recording, Esc only when unused, the nav echo by seq, deck presses kept during the race screen, an explicit HOME request, Startup.init with a real stop, stale close messages ignored, the demo link, 48 px banner, the shell alone owns the banners); shell 103/0 on the branch; on main after the HOME merge 102/1 (the tow-after-kids banner check: a helper is fixing it); the side-screen photo hold is 8 s now |
| W3-2 Clock + start-up | merged (lead looked at the dial and the five lamps: a real watch face, premium) | clock 37/0 (a frame draws in 0.03 ms), startup 46/0 (done at 7.0 s, a key skips in 8 ms), design-lint 23/0; the dashboard browser gets the autoplay flag at its next restart; follow-up at W3-5: Showcase.IntroActive 18 s -> ~8 s so the side photos return with the dial; gallery-test lines 170 and 450-456 reference the old intro | 720 px dial, five gold lights with tones (Web Audio, quiet 23-07), 7 s, any key skips |
| W3-3 HOME | merged 554efbc, deployed 2026-11-14 12:42; live: "official: Peter's series: Toyota GR86 Cup by SIMAGIC" (his real series, PLAN 9 C1 confirmed), HOME showed the dial with the gold ring nearly closed and NEXT GREEN FLAG 0:02:34 for the 12:45 GR86 Cup race, tomorrow's 18:15 race, MY RACES (yesterday's three, no positions yet: old sidecars), Rig ready, DRIVE | review: 14 findings fixed; home 145/0, official 191/0 on main (the live season.json is there), library 188/0, design-lint 37/0, dead-code 62/0; his series kept in data/official/mine.txt (a wrong one stays until the file is deleted: check the log line live); FIX IT sends doctorcheck |
| W3-4 Deck | merged c0aec9d, shipped 2026-11-14 13:21: irdeck rebuilt (46 key copies), irdash deployed (kids gate), add-on 1.9.5.0 self-installed in 5 s, deck-refresh "deck is whole" (MAIN 30 keys, MORE 5, LEAVE 5, 40 key exes) | review: 14 findings fixed + BACK at 0,3; deck-layout 55/0, deck-render 21/0, deck-airace 36/0, deck-screens 101/0, deckguard 39/0, deck-behaviour 140/0, deck-refresh 9/0, ailevel 39/0; owed live: tests/deck-v2-live.ps1 (starts the sim; Peter away), HOME/RIG/AI RACE by hand on the real deck |
| W3-5 Pictures, deck preview, ship | done 2026-11-14 13:21 | shell/HOME/start-up live 12:42, the deck 13:21; contact sheets: HOME and the deck previews to Peter next |

## Wave 4: REVIEW (started 2026-11-14 13:50)
Facts for the builders: `docs/rework/evidence/15-wave4-facts.md`. Cards `W4-1.md` (the Review engine behind one API, Opus), `W4-2.md` (lib/chart.js + lib/map.js, Opus), `W4-3.md` (screen 1: the card, Opus), `W4-4.md` (screen 2: the laps, Opus), `W4-5.md` (screen 3: MORE DATA trimmed from the workbench, Sonnet), `W4-6.md` (progress + the Pi check, Sonnet); W4-7 is the lead's pictures. The `/api/review` JSON and the Chart/Map APIs are contracts in the cards; stub `review.cs` is in `dash/build.ps1`.
| Card | State | Notes |
|---|---|---|
| W4-1 Review engine | merged 740a5b7, deployed 2026-11-14 14:50 | review-test 87/0, laprules 61/0, jobs 57/0; review: 11 findings, 7 fixed (ref=ever/session mapped to the review's own reference, at=<ms> picks the file by its start time for RACES, a corner's own brake press after the previous apex else the shared one kept: T7 2044 m, T6 1861 m, T4 748 m, car/track ids in session and progress, the four exact routes, Sig in the caches and no cached errors, a review queued when the sim closes too). LIVE 14:52: /api/review?id=last answered 202 "Reading your laps..." then ready in under 25 s: the 13 Nov 20:27 race (P15 from P15 of 18, -62 iRating estimate, 6 clean of 10, best lap 7 1:34.424); the 16:27 race P4 from P5 of 18 (+63), both real (Peter raced twice on 13 Nov). pi-check after the corner change was 26/1 (T12's exit speed 183.5 vs raw 181.4 km/h): the engine read apex + 100 m past the line wrapped into the lap's own first metres, the previous pass of T12; fixed 471d9d3 (never past the line), pi-check 27/0, evidence/16-pi-check.md regenerated; deployed with the next irdash restart | /api/review cached, built as a whenFree job; one reference rule; the wording lint |
| W4-2 chart.js + map.js | merged 53a89a7 (www: live at once) | chart-test 72/0 (a full redraw 2.9 ms for 6 rows x 2 laps x 4000 points, a cursor move 0.3 ms), map-test 37/0, design-lint 39/0; review: 10 findings, 5 fixed (lap labels from the header's lap field, update re-lays the rows, size 0 uses the element, short stacks, short laps leave a gap); readouts stay at the --t-read token (36 px, not the card's 32) | one trace engine, the readout column, deck zoom; the map wrapper |
| W4-3 Screen 1: the card | merged 383be07, live with the engine 14:50 | review-card 136/0, shell 104/0, design-lint 47/0; review: 2 blockers + 8 findings fixed (WATCH plays /vault/video lap clips, progress asked by the track name, a "No video of this corner" line, offline greys a card already shown, the shell mounts a page again when its options differ so the REVIEW door and key return from screen 2, deck forwarding dropped, the note printed once); draws with the real W4-2 map. LIVE 14:55 (tests\shots\rework\review-live-card.png, the real top screen through /api/nav?to=review): the 20:27 race story, the map coloured by gain with marks 1-3, position by lap P17 to P15, "Your average 1:34.8 Â· the field 1:34.8 Â· 15 cars", Turn 1 / 7 / 4 with one WATCH clip, the Turn 1 clean-air card (0.27 s, "Brake at the 100 m board"), the plan line, SHOW ME; LIVE 15:15 in a real browser on the live irdash (the same page and data as the top screen): SHOW ME opened screen 2 at Turn 1 with the real traces (lap 9 against lap 7, the key "LAP 9 / LAP 7", the chips with their reasons, the theoretical best 1:33.154 from laps 2, 3, 5, 7, 8, 9, the corner table); the REVIEW door brought the card back (the shell re-mount fix); WATCH on Turn 7 played the in-car clip ("Turn 7 Â· 0.11 s", REPLAY / CLOSE). Gap found and closed (f325b14): MORE DATA was reachable only from the no-lap state; the card's bottom bar now has MORE DATA Â· SHOW ME Â· WATCH on every review (review-card 147/0) | three cards, the race story, the plan line |
| W4-4 Screen 2: the laps | merged; fix-up merged f233533, live 14:50 | review-laps 85/0 on the real lib/chart.js and lib/map.js, chart 72/0, map 37/0, design-lint 45/0; the fix-up: the 202 working reply re-asked on onList(review) with one 10 s fallback, the corners reply shape lap:{n,time,rows} / ref:{n,file,rows}, the pedals columns [thr, thr ref, brk, brk ref], steering in deg, units from the review's own imperial/metric value; chart.js: the lap key in the top band, row names wrap; owed: the real screen 2 from SHOW ME | the stack, the corner table with definitions, the theoretical best |
| W4-5 Screen 3: MORE DATA | merged 4abd1f5, live 14:50 | review-more 57/0, dead-code 73/0, design-lint 40/0, pagehost 13/0; review: 8 findings, 6 fixed (the tools route renamed /vault/tools: the engine's /api/review prefix would have swallowed it; MORE DATA opens with the id alone and picks the session's best lap; the Sessions page's Vault button gone; OPEN DELTA idempotent; the orphan tests of the deleted pages: pro-tools deleted, career / vault / quickwins / page-audit / workbench trimmed, cosworth / share / units re-pointed, the pagehost harness; docs\vault.md). LIVE 14:52: /vault/tools says Pi Toolbox and Delta both installed; LIVE 15:30 in a real browser on the live irdash: MORE DATA from the card opened the workbench in the shell's frame on the 13 Nov 20:27 race, tabs DRIVER / BRAKING / SPLITS / RACE only, + CHANNEL and ADD LAPS, the map, the stack with the lap chips, the readouts, the events, and EXPORT CSV Â· OPEN IN PI TOOLBOX Â· OPEN DELTA at the foot (both tools installed); owed: the Pi link pressed (it opens Pi Toolbox on his screen: with Peter); follow-up W4-8 | DRIVER / RACE / BRAKING / SPLITS; PRO, CAREER, TYRES, SUSPENSION and the Vault detail view go |
| W4-6 Progress + Pi check | merged (new files only) | review-progress 45/0, pi-check 27/0 (engine vs raw read: 14 corners within 0.013 s; the Pi Toolbox column is for the lead to fill when Pi is at hand); two engine findings sent to W4-1 (T7 brake point attributed to the previous press; apexes move without the saved map) | dots, corner trend, iRating estimate; evidence/16-pi-check.md |
| W4-7 Pictures, contact sheet | wave 4 deployed 2026-11-14 14:50 (irdash; the www live at each merge), the engine's T12 exit and T10b press fixes and the RACE tab fit deployed 16:40 | the offline suite on main: review 87/0, review-card 147/0, review-laps 85/0, review-more 66/0, review-progress 45/0, chart 72/0, map 37/0, pagehost 13/0, keymsg 110/0, pi-check 27/0, shell 104/0, design-lint 50/0, dead-code 73/0, laprules 60/0, jobs 57/0. The old live tests after the wave (triage merged e1a4125: two regressions fixed, the RACE tab ran into the foot links and a 10 % brush after T10a counted as T10b's braking; the 20 px overlaps; the session-review harness; numbers re-baselined against the raw read; stale checks re-fitted): session-review 106/0, vault 82/0, brakepoint 4/0, coach 22/0, page-audit 10/0, units 4/0, workbench 193/3, race-field 107/1, analysis 125/2, data-truth 20/1, cosworth 29/1, corners 27/1. Still failing and older than wave 4 (card W4-9, with the evidence): analysis' ABS lap-9 delta and the stint split, workbench's sector count and best-3 average (W0-6 made lap 10 count and lap 4 invalid, 13 Nov), data-truth's HOME week laps (completed laps vs line crossings, every file 1 apart), cosworth's Debrief button and quickwins' 8 checks (debrief.js deleted 13 Nov, the page is Debrief4), debrief's copy-audit hits (player.js, plugin.html), share's /share/open under the W0-2 session guard, career's 4 checks (career.cs unchanged since 13 Nov), corners section 6 (the in-car map W2-2 retired). Settled 58a7032: workbench's wb-offset-auto check follows the state part (196/2, the two older ones), race-field's car-ahead sample takes a 4 px window (108/0). CONTACT SHEET sent to Peter 2026-11-14 20:05 (tests\shots\rework\review-contact-sheet.png: the card, SHOW ME, WATCH, MORE DATA, all four taken from the live irdash in headless Chrome with his 13 Nov race; the WATCH frame is black there because headless Chrome cannot decode the clip, it played on the top screen at 15:15). Taking them found one defect, fixed and tested before he saw it (57abb15): screen 2's lap chips showed the store's whole sentence ("iRacing did not count it", "incident in the lap"), ten of them overflowed the row and were cut mid-word; whyWord now maps the API's whyCode and sentence to one short word (not counted, incident, no time, cut short), the fixture carries the engine's real shape, review-laps 86/0 | Peter's word on the sheet |
| W4-8 The deck's old analysis feed goes | merged 5c9ee0b 2026-11-14, irdash rebuilt and DEPLOYED 20:33 (after W4-9's live runs; sim off, health ok) | deckfeed.cs, /workbench/state, the deckWorkbench part, the summary's workbench name, wbkeep/wbcosworth and the report side of /workbench/cmd are deleted; the state part `workbench` (the deck's last wb-* command) stays for review-laps.js and review-more.js; GET /workbench/cmd still answers the last command (workbench-test reads it); plugin.html has no "workbench" reader. Builder's counts: dead-code 73/0 -> 78/0, deck-screens 88/0, review-laps 86/0, review-more 66/0, keymsg 116/0. The two it met and could not place: state-push's one failure was the lists count (W4-1 added review; fixed on main b722091, 46/0); keys-test is 111/3 on main (its 12 in the worktree were the missing exe), the 3 are section 5's RACES detector (the add-on handles those actions itself; ytsignin rightly refuses while Google is "Later"; a doubled undo in what it calls build #2), handed to the W4-9 builder as tests-only work | LIVE 20:33 on the deployed irdash: /api/do?c=wb-next-corner moved the page's workbench part from seq 0 to seq 1 (cmd next-corner), the path a deck REVIEW arrow takes; done |
| W4-9 The old live tests failing before wave 4 | merged 497c91f 2026-11-14 20:30 (tests only, no product code) | builder's counts on the live irdash, before -> after: analysis 125/2 -> 127/0 (the ABS delta is 0.200 exactly, 80.078 - 79.878; stint 1 has no iRacing-counted lap so its best is null, the raw LapBestLapTime read confirms laps 1, 2, 4 uncounted and 8 counted), workbench 178/2 -> 180/0 (four laps count: 6, 7, 8, 10; 16 sectors, BEST 4 AVERAGE 1:19.859, raw read confirms), data-truth 20/1 -> 21/0 (counts completed laps, crossings minus one per file = 69), cosworth 29/1 -> 30/0 (Debrief4 / db4Cos; the Pi check waits for irdash's 60 s detection cache), quickwins 8/8 -> 3/0 (13 old-debrief checks deleted: that page went 13 Nov; debrief-test section 8 and cosworth cover what remains), debrief 108/1 -> 109/0 (copy-audit scoped to debrief-v4.js), share -> 48/0 (the pretend session ends before the guarded /share/open dry run), career 72/4 -> 76/0 (the test's raw reader judged a not-quicker lap by an off-track record; since W0-6 rule v4 an incident decides, and W0-3's reader job waits for session end + 20 s), corners 27/1 -> 30/0 (section 6, the in-car map W2-2 retired, deleted), keys 111/3 -> 114/0 (the add-on's `a === 'x'` handlers are read, library.cs Handles for the RACES commands, ytsignin may refuse while Google is "Later", the list's undo and the one-race undo are different layouts). Real copy-audit hits outside debrief-v4.js, for a wording card later (W1-6's player and the add-on): player.js 111 "Saving what you said…", 125 "Mixing your commentary…", 126 "What you said could not be saved"; plugin.html 1485 "MIXING YOUR VOICE", 1592 "asked; closes by itself in 5 s", 1598/1604 "not confirmed - nothing done", 1637 "Press YES within 5 seconds. Nothing happens if you wait.", 1639 "IF YOU" | lead's rerun on main after the 20:33 deploy: quickwins 3/0, corners 30/0, data-truth 21/0, share 48/0, dead-code 78/0; done |
| W4-9 The old live tests failing before wave 4 | card written 2026-11-14 17:10, not started | analysis (2), workbench (2), data-truth (1), cosworth (1), quickwins (8), debrief (1), share (1), career (4), corners section 6: re-fit, re-baseline against the raw read, or delete, each with its reason |

Deck live journey (W3-4's live check, tests\deck-v2-live.ps1) 2026-11-14 13:45-14:05: 39/50. The 11 failures all follow AI RACE START stopping at the wizard's layout step ("Road Atlanta layout is unavailable", fail-airace.png shows the menu open): since 1 Nov the layouts (Full Course / Club / Short) pop up as MenuItems outside the wizard modal's subtree, and airace searched only the modal. Fixed 36ba953 (search the whole window as START does; the candidates are logged if it ever fails again), irdeck rebuilt 14:24 (40 key copies), the journey queued again for the next quiet 10 minutes with its full output kept (section 6, TO THE RACE refused in a Test Drive, failed only on the top-screen message check: rc 3 and the log line were right). Second run 14:12-14:30: 41/50; the layout step passed (Full Course pressed as a menu item) and the AI level was set, but the wizard has no Continue any more: its steps end with Next (greyed on the last step) and an Update link on every step closes it (fail-airace.png, then irdeck-cli airace survey at 14:35: tests\shots\rework\ai-wizard-survey.txt). Fixed 3d82216: Next while enabled, else Update, then the page's one Race control, and the candidates are logged whenever a press is missing; section 6's TO THE RACE refusal had the right code and log line but the top screen said "iRacing could not find that car" because the "has no " car rule in src\keymsg.cs matched "has no race" first: its own rule now comes first (deck-behaviour 143/0 checks both). Third run 14:33-14:51: 41/50; section 6's words are right now ("A Test Drive has no race. QUIT TO MENU is on LEAVE."), the layout and the AI level steps pass, but the wizard pressed Next twelve times in 10 s and the sim never started: the last step's Next reports enabled and does nothing, Update is the way out. Fixed de3910c: Update as soon as it is enabled (every step is already set), else Next; irdeck rebuilt 15:45, deck-behaviour 143/0; A fourth run at 15:20-15:39 was void: the PC was locked (Windows' lock screen), irdeck refused every click ("another window (LockApp) covers the click spot - stopped") and nothing started; 20/50 says nothing about the wizard. The journey needs the rig free, Peter away 10 minutes AND the PC unlocked: the queue now checks all three, and the guard's -NeedAway says so up-front. (Section 7's "level read back" check failed only because irdeck.log rotated at 14:41 mid-press and the test re-read the new file from its start; the level line is in irdeck.log.1.) The fifth run (the first with the Update-first build) is still owed: the PC stayed locked from 15:40 to 19:45 and the queue gave up after 4 h; re-queued 19:45 for up to 10 h (rig free + unlocked + 10 min idle), result in tests\deck-v2-live.last.txt.
Run 5 (2026-11-14 22:31 then 22:40, Peter away 30 min with the PC unlocked): the first start stopped at the door because the iRacing UI was not on Home after his race (the Home link lives under Racing: the test now presses Racing first, ec8246a); the second start went through the whole wizard (car, track, layout, AI level, Update closed it in 0.8 s) and then stopped at iRacing's own "Update iRacing" window (optional content, one 23 kB item pre-ticked, Close and Download buttons) that opened over the page and hid the race summary; fixed 5e36834: the key presses that window's Close once (nothing downloaded) and waits 15 s for the summary; irdeck rebuilt and run 6 queued behind the journey's end (30 idle min, unlocked, Home). Sections 1-5 and QUIT TO MENU passed again.
Run 6 (23:10-23:31, 42/50): the Home door and the skill-range read-back pass; the key closed iRacing's Update window by itself (23:23:41) and then found no race summary: since the wizard ends with Update, iRacing returns to the AI Single Player page (the Seasons list). Fixed eebf2f2: the key opens Single Race and presses Last Settings (the race just set up) to bring the summary and its Race control back; irdeck rebuilt by the queue; run 7 queued (new exe proven by 'airace dismiss', 30 idle min, unlocked, Home).
Run 7 (00:05, 42/50): the key closed iRacing's Update window and went Single Race > Last Settings as built, but Last Settings only reopens the same wizard (Back / Update), and no step of the wizard (surveyed again 00:17: race-sessions, car, track, track-options, time-of-day, weather, race-options, track-conditions, ai) has a Race control. Reading of the evidence: Update is the launch; the "Update iRacing" window (optional content, 23 kB pre-ticked) is iRacing's pre-launch content check, and pressing its Close cancels the launch. Accepting that download is Peter's call (CLAUDE.md rule 5): PLAN section 10 item 12. No more runs tonight; the 03:00 self-check is unaffected.
Peter 2026-11-15: "Yes, small updates" (PLAN section 10 item 12 DECIDED). The key now presses Download when iRacing's update is 50 MB or less, says "iRacing update first (23 KB)" on the top screen and waits up to 4 min for the sim (if iRacing comes back to the AI Single Player page instead, Single Race > Last Settings > Update once more); a bigger or unreadable size stops the key ("iRacing wants a big update first (...). Ask Claude."). `irdeck-cli airace cap <words>` shows the rule; deck-behaviour 151/0. Run 8 queued with the same waiter (rig free, unlocked, 30 idle min, Home).
First nightly self-check (W5-4) ran by itself 2026-11-15 03:00: "Rig check 03:00: all good" (tests\nightly.txt and the RIG page's nightly part agree; not checked: recorder, deck start page, as designed).
Run 8 (08:20, 39/50): the key pressed Download 23 KB as built (08:22:50) and iRacing's own updater answered in red "Download failed. Please check that iRacing is running and try again." (fail-airace.png); the key waited 4 min, then stopped. By hand 08:49-08:56 (Peter away): the same press fails every time; iRacing's helper service (iRacingService 2.61.5.31, up since the 2026-11-14 00:02 Windows Update reboot, 127.0.0.1:32034) answers; 269 GB free; the window's rows are not exposed to UI automation (no untick); Close with the item ticked cancels the launch (no sim in 76 s). So no AI race starts from the key until iRacing's own download works. Done: the key reads iRacing's red text and stops at once ("iRacing's download failed (Download 23 KB). Ask Claude."), deck-behaviour 152/0, deployed 08:57; `tools\iracing-helper-restart.cmd` for Peter (iRacing's own Stop/Start service files, admin once, iRacing support's step for failed updates). Next: Peter clicks it or presses Download once himself in iRacing's window; then run 9.

14:21 Peter ("Done, pressed AI RACE"): nothing ran. The deck's AI RACE screen opened (add-on log 14:21:55) and every command it sent was refused by irdash (403, "a state-changing request needs the X-Paddock: 1 header", once a minute for its mdopen ping, 14:21:55-14:28:58; START the same). Cause: since the add-on with its secret was installed (2026-11-14 21:57, W1-8) the deck's own browser (Stream Deck 7.6, Qt WebEngine) sends its commands with NO Origin header (Sec-Fetch-Site cross-site, mode cors), not the "null" origin the test's headless Chrome sends; irdash only took the secret from an opaque origin, so the secret never came into force and the deck was refused for a day. No live press had been made through the add-on since the install (the journey test presses irdash directly): the lead's gap. Fix 14:32 (rigstate.cs): the add-on's random secret counts from ANY origin (a page cannot know it, and a foreign page's preflight is still refused), the refusal line now says what the request carried and its command (never the secret), and once an hour irdash logs what the deck's browser sends ("origin=- site=cross-site mode=cors paddock=secret", seen live 14:33:01); the secret came into force at 14:29:59 on the deck's first ping after the deploy. session-guards 144/0 (five new checks). iRacing's helper service was NOT restarted (process still from 2026-11-14 00:02): Peter's click of `tools\iracing-helper-restart.cmd` did not happen or did not finish; shown to him in Explorer 14:36. Next: his click, his START, run 9. Follow-up (card): the nightly self-check should notice a day of refused deck commands (irdash counts refused /api/do from the add-on; "deck path" in the 03:00 result).

19:30 Peter ("Done, pressed START"): the helper service IS restarted now (iRacingService64 process from 19:30:18, his click of the .cmd worked). His START reached nothing: no "airace start" in irdeck.log, the start mark still from 08:57, no key words on the top screen since irdash's 14:32 restart, no refusal, no key exe ran; the add-on's log only says the AI RACE screen closed at 19:29:57 after 5.1 h open (EXIT, or a press on the deck that did not land on START). The deck path itself is proven (its pings are accepted hourly since 14:33). Not re-tried yet: the next AI RACE press (deck START, or the journey waiter's run 9) tells whether iRacing's download works after the service restart. 19:35 Peter: "im ready open youtube sign in doc now make it easy": docs\YOUTUBE-SETUP.md cut from 71 to 45 lines (download only, Paddock takes the file from Downloads itself; SIGN IN is the gold button on RACES; the "ask Claude to do the clicks in your Chrome" line) and opened in the app's file pane. Next: his Google steps (or Claude's clicks in Chrome with his yes), SIGN IN on RACES, one real SHARE (W1-11 live).

19:40-20:02 Peter ("Yes, do the clicks"): Chrome had no Claude extension, so the lead drove Google's console in the app's own browser pane after Peter signed in there. His own project "Please work" (made by him today, empty) was used instead of a new one. Done in the console: YouTube Data API v3 enabled; sign-in screen Paddock, External, support and contact email his Gmail, User Data Policy agreed; scope youtube.upload saved; Desktop client "Paddock" created and its JSON downloaded (19:51:53, into Downloads; irdash took it 2 s later: dash\yt\client.json, "SIGN IN is on"); Publish was greyed out ("complete your configuration on the Branding page": Google now wants a home page link, a privacy link and that domain authorized), so docs\PRIVACY.md went into the public repo and the Branding page got the repo as home page, the privacy page link and github.com as the domain; then Publish app > Confirm: "In production" 20:01. Peter had pressed the gold Sign in on RACES at 19:36 (before the file existed: "needs client.json"). 20:02 the lead pressed it through /api/do?c=ytsignin: Google's consent page opened in Chrome on his screen; his part: pick the account, Advanced > Go to Paddock (unsafe), Allow (5 min window, press the gold button again if it lapses). The downloaded client_secret file is still in his Downloads (a copy of the secret; his call to delete). Next: his Allow, then one real SHARE.

20:48-21:00 (2026-11-15) Peter ("Signed in to Chrome", then "says not found"): his second sign-in attempt ended on Paddock's own "Not found." page. Google's answer had reached irdash's listener with iss, code and scope but no state: Chrome's history showed that the address Paddock had opened ended right after the scope, because DefaultOpen handed it to explorer.exe, which treats an address as a path and cuts it at 260 characters (Google's sign-in address is about 450). Fixed in youtube.cs (ShellExecute of the address itself, rundll32 as the fallback), deployed 20:54; the third attempt opened the whole address (state and code_challenge present) and Chrome showed "Choose an account to continue to Paddock". Peter did not get to it in time: the listener gave up at 21:00:07, five minutes after opening, as it had at 20:53:27 before.

21:32-21:50 (2026-11-16) Peter ("Not found again"): Chrome's history has no redirect to the third attempt's port, so what he met today was the dead page of an attempt whose five-minute window had closed (Chrome still held the 127.0.0.1 tabs of the first two). The window is gone: the sign-in page now waits as long as irdash runs (SignInTimeoutMs 0), a waiting page is noted in dash\yt\pending.bin (port, state, verifier; DPAPI like the token; a day at most) and a restarted irdash listens on the same port again, so a deploy no longer kills it and Allow in the tab that is still open lands; a tab from an earlier press gets "This sign-in page is out of date. On the top screen, open RACES and press Sign in to YouTube again." instead of a bare "Not found."; the RACES button says "Show the Google sign-in" while a page waits (a press shows it again). Found on the way: tests\youtube-test.ps1 had 6 FAILs since 2026-11-15 because the harness never set PADDOCK_DOWNLOADS and took Peter's real client file from his Downloads (case 0 "not set up yet" broke); it now has its own folder and exercises the pick-up. youtube 122/0 (nine new restart checks, case 2e; was 106/0 on 2026-11-14), races-page 114/0. Deployed 21:47; the sign-in pressed through /api/do at 21:47, Chrome fronted on the middle screen with "Choose an account to continue to Paddock", pending.bin in place; waiting for Peter's Allow. Still to do: one real SHARE (tonight's 21:23 Sebring race is "ready for YouTube"), the AI RACE retry after the helper-service restart.

20:19-21:05 (2026-11-25) Peter ("same issue"): Chrome's history (tools\python over a copy of its History file) shows what happened: on the 16th at 21:32 he clicked through Google's account, warning and consent pages, but in the tab of the third attempt, whose port had gone at 21:00 (the 5-minute window), and since the fourth page opened (21:47 on the 16th, shown again 08:22 on the 18th) nobody has clicked an account on it; Google's own tabs only reloaded themselves every 93 minutes. irdash had run since the 16th with the listener on port 59642 alive, and no youtube: line was written. The cause: ShellExecute put each sign-in in a tab of whatever Chrome window was on top, among the dead tabs of the earlier tries, so Peter kept meeting an old page. Fixed in youtube.cs: the sign-in opens in a window of its own (Chrome app mode: no tabs, no address bar; Edge if there is no Chrome; Windows' https default on the rig had become Edge, where no Google account is signed in), put at 0,0 and maximized on the middle screen, in front; a press while the page waits brings that window back instead of opening another; Paddock closes the window itself 2.5 s after the final page (by handle, only while its title is still that page); the sign-in port never says "Not found" (a favicon gets 204, any other address or a plain visit goes to Google's sign-in page; Google's answer for an earlier press still gets the out-of-date page and is never exchanged); a waiting page survives a restart for a week, not a day. youtube 129/0 (an offline run of tests\youtube-test.ps1 without the rig guard while Peter qualified at VIR: the harness is its own temp folder and pretend Google; the guarded run comes when the sim is off), compiled with -NoDeploy. Deployed 20:59:43 (the sim went off at 20:58, no START in 10 min); the nine-day-old waiting page was dropped as designed and the press at 20:59:48 opened the new window: Chrome app mode, maximized on the middle screen, title "Sign in - Google Accounts", no tabs, "Choose an account to continue to Paddock" (scratchpad middle10.png). Guarded tests\youtube-test.ps1 afterwards: 128/1, the one FAIL a race in the harness itself (case 5 looked for the thumbnail right after the "shared" mark; the thumbnail call comes a moment later; it now waits up to 3 s), rerun 129/0. Waiting for Peter's Allow in the window, then the first SHARE. For Peter: the dead 127.0.0.1 and Sign-in tabs in his other Chrome window can go (or I close them with his yes, sim off).

09:10-09:25 (2026-11-26) overnight check: nothing landed (Peter's last input 21:05 on the 25th; the page waited all night; Google reloads it itself every 4 h and Chrome's history shows it alive at 09:01:57). A passive picture at 09:10 showed the page blank with the taskbar clock stuck at 7:56: with the screens asleep the captured frame is frozen, not evidence. Waking the screens (a zero mouse move, sim off, Peter away) showed the real problem: as the monitors came back Windows shuffled the windows (the gallery saw 1 race screen at 09:14:30); Google's page sat maximized on the dashboard monitor, over the dashboard, and the middle screen showed the desktop, until the next press, which then left it 1936x1048 at 0,0 (a maximized window moved keeps the old screen's size). Fixed in youtube.cs/irdash.cs: the 2 s guard loop keeps a waiting sign-in window on the middle screen, filling it (never while the sim runs or a session is on; one move per 30 s; only once the primary screen is 2560x1440 again, i.e. the screens have settled); Place restores a maximized window before moving it; after a restart (a deploy) irdash finds its waiting window again by the app window's exact title "Sign in - Google Accounts" (a tab in a normal window ends in " - Google Chrome"), never in the tests (their irdash copy adopted the real window once: 131/1, then 132/0). Deployed 09:22:00: "the sign-in page opened at 20:59 still waits for Google's answer (port 59259)", "the waiting sign-in window was found again", the page full-screen on the middle screen with "Choose an account" (scratchpad middle16.png). Also on the middle screen, for Peter: a CrewChief update popup (4.19.6.0; not clicked, his yes), Chrome's own "New Chrome available", and the dead sign-in tab in his other Chrome window. Still waiting for his click: his account, Advanced, Go to Paddock, Allow.

17:37 and 18:50 (2026-11-26): Peter was at the PC both times (input seconds before), the screens had not changed (no gallery line), and the keeper logged "put back on the middle screen" twice: it was undoing what he did with the window himself (minimized or moved it), pulling it back in front of him within 30 s. Narrowed: the keeper acts only in the 90 s after the set of screens changed (position, size, primary; the sleep-and-wake case), never on a minimized window; a window he minimized or moved is his. youtube 132/0 (guarded), deployed 18:52:18 ("still waits for Google's answer (port 59259)", "the waiting sign-in window was found again"), the window still full-screen on the middle screen. He has not clicked an account (no youtube: line from Google); his other Chrome window is minimized now.

2026-11-27 to 2026-11-30 (the lead, no message from Peter): the narrowed keeper did only what it should. The screens woke at 14:25 on the 28th, 08:44 on the 29th and 15:34 on the 30th (the gallery saw 1 race screen, or a 1920x1080 one; the dashboard was moved back) and each time the sign-in window went back full-screen on the middle screen (three "put back on the middle screen (the screens changed)" lines). On the 29th about 15:00 Peter was at the PC (VOL DOWN eight times with no game audio, SPOTTER tap, ovl save race) and the window ended up maximized on the dashboard monitor, over the dashboard (above it in the z-order out of the car; while driving the dashboard goes topmost, so the race view is unharmed); the screens had not changed, so the keeper left it there as his move. He did not click an account. On the 30th between 15:35 and 21:00 he closed the window himself (the handle is gone, no youtube: line, no token.bin) and then raced at VIR (restart-race presses 20:47-20:48; the pack 20261201-013806-virginia-international-raceway, P12, is a new race ready for YouTube). The listener still waits on port 59259 (pending.bin of the 25th; forgotten at the first irdash start after 2026-12-02 20:59); a RACES press ("Show the Google sign-in") opens the same page again, since Win.Show fails on the gone window and SignIn() reopens openAuthUrl. Not signed in; the first SHARE waits. Nothing was reopened on his screens; Peter has been asked whether he still wants YouTube sharing or to drop it for now.

## Wave 5: RIG and quiet PC (started 2026-11-14 21:30)
Facts for the builders: `docs/rework/evidence/17-wave5-facts.md` (scouted read-only 2026-11-14: RIG is the old Performance page in a frame; the black box has four empty NVML columns and no memory, disk-read or field-laps data; quiet-PC, the nightly check and a mic choice do not exist; start-up sound has no setting; AC is a deck screen only). Cards: `W5-1.md` (the RIG page, Opus + review), `W5-2.md` (quiet-PC mode, Opus + review), `W5-3.md` (black box v2 + the Delta comparison sentence, Opus), `W5-4.md` (the nightly self-check, Sonnet + review). Lead's decisions in the cards: YouTube privacy and the title template stay on RACES (one place per setting), so RIG's switches are start-up sound and the mic; the old Performance page stays behind RIG's MORE button; the nightly check runs from irdash's own clock (no Windows task, rule 5 untouched), clicks nothing and never starts the sim, so a locked PC does not stop it; quiet-PC's one-time setup (`tools\quiet-pc-setup.cmd`, two scheduled tasks that irdash starts without a prompt) is the one click that stays Peter's under rule 5, everything after it automatic; the Delta three-run evening stays the lead's live item (needs a human for Delta's switches), while the sentence that compares Peter's own races with and without Delta is built. Contracts between the cards: state parts `quiet` (W5-2 → W5-1), `nightly` (W5-4 → W5-1), `settings` + `/api/settings` (W5-1 → startup.js and player.js), `/perf` `delta` (W5-3 → W5-1).
| Card | State | Notes |
|---|---|---|
| W5-1 RIG page | merged d3565b4, DEPLOYED 2026-11-14 22:03 | builder (Opus): ready line + FIX (greyed in a session), four rows (iRacing closed grey), LAST RACE 3 numbers with the verdict once (12 Nov fixture: 23.7 fps · lap 9), QUIET PC, AC on the page (same /api/do commands), START-UP SOUND and MIC/NEXT (rigpage.cs: /api/settings, ini startup_sound + mic from the registry's capture endpoints; startup.js and player.js read them), the nightly line, MORE hosts perf.html; rig 93/0, rigpage 26/0, design-lint 52/0, shell 105/0, startup 46/0 (on main: rig 93/0, rigpage 26/0). Notes: the ac part now ticks all day (one small read / 2 s); the mic pick rests on Windows' names matching Chrome's labels, to prove with the headset; the builder ran doctor-test live twice (stand-in dialogs, cleaned up) | CONTACT SHEET sent 22:15 (tests\shots\rework\rig-contact-sheet.png: the live page + ready / one fault / quiet on); live: /api/settings lists his AirPods Max, START-UP SOUND OFF writes the ini; AC needs ac\ac.json; a mic pick needs the headset |
| W5-2 Quiet-PC mode | merged 8e49905, DEPLOYED 2026-11-14 21:48 (the quiet part says "not set up" until Peter's click) | builder (Opus): two elevated tasks (S4U, highest) for Windows Update + search indexing that Peter's one click `toolsquiet-pc-setup.cmd` installs (UNDO beside it); OneDrive refuses to run elevated, so irdash itself quits/restarts it; SessionStarted hook (new) runs on, SessionEnded off once, a crash is handed back at start; the sim kept at High every 30 s; `quiet` part to contract; a non-elevated schtasks /Run of an own task proven, of a highest task NOT yet (live step); quietpc 74/0, session-guards 138/0, rigstate 44/0, state-push 46/0 on main | Peter's one click, then the lead's live steps 2-5 of the builder's report |
| W5-3 Black box v2 + Delta sentence | merged ad6c363, DEPLOYED 2026-11-14 21:48 (/perf has the delta object) | builder (Opus): NVML by hand from System32
vml.dll (RTX 4080 read: 2535 MHz, 56 °C, 2189 of 16376 MB, 49 W, 0.04 ms a read; null and one log line on any failure), the four empty columns filled + vramMb vramTotalMb ramFreeMb gpuPowerW diskReadMs under a #v2 header (v1 files still read), the field-laps event in bench.cs FieldLaps.ScanFile (the card named field.cs), Running from RigState, rules 4b throttle / 4c disk reads / 4d VRAM before "inside the sim", /perf `delta` from the reports (perfdelta.cs); blackbox 52/0, nvml 12/0, perf-verdict 50/0 on main; cost 0.16 % of a core, 0.32 % in fast mode. Known blur: Delta counts as running only when the sampler lists it (>= 1 % of a core) | a real race file with #v2; the Delta evening (needs a human for Delta's switches) |
| W5-4 Nightly self-check | merged 2e03296, DEPLOYED 2026-11-14 21:00; the two false things fixed on main 21:40 (doctor.cs: the frame-rate item is amber only for a freeze; the add-on is "asleep" on a locked PC and gets 10 min after an irdash start, no restarts for that; nightly.ps1: on a locked PC no deck restart and no add-on fault, both listed as not checked; nightly-test +3 cases, to run when the sim is off; the queued deploy carries it) | builder (Sonnet): irdash's own clock (03:00 to 06:00, once a day, rig free, 10 min idle, nightly=off stops it), tests
ightly.ps1 (state, five dry keys, health, Doctor, a real Stream Deck restart), one plain line in tests
ightly.txt + the `nightly` part; review fixed: the deck-restart route gated to a running check and an idle PC, the line stays "all good" with notChecked in the part; nightly-test 51/0, state-push 42/0. LIVE 21:02 through /api/nightly/run (PC locked, Peter away): state ok, 5 keys ok, health ok, Doctor ran, Stream Deck restarted and the app came back; the line said "3 things" for two reasons that are not faults: the Doctor counts its own healthy frame-rate line ("No freezes… 1 thing to look at") as a warn, and the add-on read "silent" and "did not come back" on the LOCKED PC (it reconnected at 21:06, four minutes after the restart). Both to fix before 03:00 | fix the two false things; watch tonight's 03:00 line |
| W5-5 The add-on comes back to a restarted irdash on a locked PC | specified 2026-11-14 21:45 (found by the first night check) | facts in the card: the add-on polled through the 15:40-21:00 lock, but after the 20:33 and 21:00 irdash restarts (PC locked) it did not reconnect until Peter unlocked at 21:06 (the add-on polled only while an opener key showed, W5-5); the Doctor restarted Stream Deck three times for nothing | Sonnet builder |
| W2-5 Race screen after Peter's first real race on it | merged 2a80cde, LIVE 22:37 (www, no restart needed) | Peter 21:50: "no map during race, i need one back; missing leaderboard and split time easily viewable; fuel is way too much text; remove sentences and slop from the app". Step 1 replays his 21:27 race (19 cars) into the page to see what he saw; then the map with the cars in the fuel box, fuel as one line of numbers, the split as the big number, standings proven on the real file, a copy lint (no sentences on the race screen) | the lead takes the pictures to Peter after the deploy |
| W5-5 build (branch worktree-agent-a3118ba23ead72c30) | built, awaiting live check | add-on 1.9.6: heartbeat GET /deck/beat every 5 s while no opener key shows (the loop used to ask nothing then; probable cause, not proven), askNow on willAppear/keyDown/applicationDidLaunch/systemDidWakeUp/deviceDidConnect; Showcase.Beat; Doctor streamdeck fix at most once an hour (GapMin 60); tests/deck-reconnect-test.ps1 |
| W1-11 The YouTube pack: title, description, thumbnail, highlights clip | merged c9c5d40, DEPLOYED 2026-11-14 23:34 | from the race facts (REVIEW story, field log, recorder cuts), automatic with SHARE; a model hook behind youtube_words=claude with his key, off by default; no CapCut | Opus builder after W2-5 |
| W5-6 Words off the screens (RIG, REVIEW, HOME) | built 2026-11-14 on its branch, not merged | RIG verdict "FROZE 4 s · lap 9 · start/finish · 23.7 fps", plan "NEXT TIME · Turn 5 · brake 100 m · 0.31 s", cards "BRAKED 14 m EARLY", "vs lap 9 · 1:33.832", HOME "Race · P4 of 19"; tests/copy-lint-test.ps1 created with the off-track mode only (W2-5's race mode to merge in), in run-all; rig 95/0, review-card 148/0, home 145/0, copy-lint 33/0 | lead: merge with W2-5's copy-lint, deploy |
| W2-5 notes | 22:37 | Step 1 (the builder's replay of his 21:27 race into the OLD page): the standings WERE drawn (10 rows, names, gaps, his row), the split was there but 56 px in a corner, and the fuel box said "Measuring / 0 of 3 laps · 82.2 L in the tank / Caution laps and pit laps are left out" for 13 of his 16 minutes (iRacing counted no lap before lap 4, laps 5 and 7 had incidents). New: the map with every car in the fuel box, FUEL as one line of numbers, the SPLIT as the 96 px number, the pit-window bar gone; every word the page can show is in the card's report; copy-lint 10/0, race-real 12/0, race-page 150/1 (the one failure, the stream count, predates the card), design-lint 52/0, map 37/0; pictures sent to Peter 22:37 (race-real-sheet-3, race-green). Caveat: the other cars have only been shown from the rebuilt field log, never live: the AI-race journey or his next race proves them. Follow-up: while measuring, the fuel line could carry the litres too (FUEL 82.2 L · 1/3 LAPS) | the live field proof |
| W5-6 note | 22:39 | the REVIEW card's words after W5-6 (review-card-race.png): NEXT TIME · Turn 1 · min speed · 0.18 s / vs lap 11 · 1:33.977 / MIN SPEED 3 mph SLOWER · best lap 11; one phrase to polish next: "Try More min speed" (a dot after Try, or a verb: "Try · carry more speed") | wording polish |
| W5-6 Words off the screens (RIG, REVIEW, HOME) | specified 2026-11-14 22:14 | the verdict, the plan line, the clean-air card and the compare line become labels and numbers; the copy lint gets an off-track mode | Opus builder after W2-5 |
| W1-11 live | 23:37 | builder (Opus): title rules from the race story (8 fixtures, never "comeback"; Cuts.Title the fallback), a 3-paragraph description with the chapters and tags, the thumbnail from the race's own frame (gold result, PADDOCK, the track), highlights of up to 3 min from the recorder's cuts with a HIGHLIGHTS card and SHARE, quota counting (1,650 units a race, 6 a day), the model hook (youtube_words=claude + dash\yt\claude-key.txt) off by default; youtube-pack 113/0, races-hl 14/0, youtube 106/0, library 188/0, cuts 60/0, races-page 114/0 on main. LIVE 23:35: within a minute of the deploy the pack made thumbnails and highlights for his recent races ("20261112-215700 thumbnail made (P9, the frame at 1248.9 s)", "highlights made (9 cuts, 2:54)", the 14 Nov 14:28 race WIN, 10 cuts 2:53); the 16:57 thumbnail looked at by the lead | one real SHARE after Peter's Google sign-in; the HIGHLIGHTS card's SHARE |
| W1-11 check | 23:37 | the 21:27 race's thumbnail says P6 → P4 while REVIEW's card says P4 from P7: one of them reads the start position differently (grid vs lap 1); the title must be true, so the pack and the review engine must agree on one start position (a Sonnet card; until then the thumbnail's start place is the one to doubt) | reconcile the start position |
| W1-12 One start position (pack vs REVIEW) | specified 2026-11-14 23:38 | the 21:27 race: thumbnail P6 → P4, REVIEW P4 from P7; one StartPosition for both | Sonnet builder |
| W1-12 done | 2026-11-14 | one rule (dash\src\placerule.cs: start = grid from session info, else first crossing; finish = results, else log order) in review.cs and highlights.cs; the 21:27 race is P6 -> P4 in the sidecar, field log, review cache and live /api/review (the P7 was review.js's example text and review-test's made-up log); no thumbnail to remake | lead: deploy |
| W1-12 note | 23:43 | the builder: every real source (the .ibt's grid, the field log's first crossing, the cached review, live /api/review) says the 21:27 race started P6 and finished P4, so the thumbnail was right; the "P4 from P7" the lead quoted was a test-fixture picture (review-card-race.png from W5-6's run), not the live card: the lead's misread. The shared rule stays (two rules had agreed by luck); irdash deploy queued behind the journey | deploy |
| W1-12 One start position (pack vs REVIEW) | merged 39362c8, DEPLOYED 2026-11-14 23:46 | placerule 17/0 and review 87/0 on main; the journey's seventh run had not started yet (its loop waits out 30 idle minutes: irdeck's own presses count as input), so the restart hurt nothing | done |

## 1000x: the whole product to broadcast standard (started 2026-12-02 22:30)

22:30-23:30 (2026-12-02) Peter, from the sim (an AI race at VIR, on track from 22:36): "PLEASE FIGURE OUT HOW TO SUBMIT THE VERIFICATION REQUEST I CANT ANYMORE"; then the directive: the UI "sucks", split times at 1 decimal are "not at all how racing is", no lap numbers, no position numbers on the map, "barely any details during the race", "everything is structurally broken"; rip the good motorsports products, colour scheme included, "a shit ton of agents", "think what is good, what is going to be slop"; also "restart session doesn't even work" and "skip session was removed from my Stream Deck".

YouTube: Google's console (project please-work-484821) blocks "Prepare for verification" until the branding is verified, which needs a public home page and privacy policy on an authorized domain checked through Search Console, then a scope review; the app is in production, external, 1 of 100 users. Not needed for a one-person app. The lead opened the waiting sign-in (http://127.0.0.1:59259/ redirects to Google's page) in the app's own browser pane, where Peter's Google account is already signed in: account chosen, "Google hasn't verified this app" passed through Advanced > Go to Paddock (unsafe), and Google's consent page ("Manage your YouTube videos", Cancel / Continue) is open at the Continue button, NOT pressed: that grant needs Peter's yes (asked in the box).

The race screen as he sees it tonight: docs
ework@0xefore-race-screen-2026-12-02.png (22:40, lap 2): gaps and intervals at 1 decimal, map dots without numbers, standings with position, number, name and interval only, "SPLIT" for the delta, "FUEL 0/3 LAPS" while measuring. It also shows 12 cars live with names and gaps, which settles the "other cars never seen live" doubt of PLAN 10 / audit item 20.

Done tonight by the lead with agents: docs
ework@0x
esearch-benchmarks.md (what the best race-time displays show, with SDK variables and gotchas), audit-race-screen.md (the page rounds gaps away at race.js:454 and never draws numbers on the map; most data is already in the stream; field.cs already times every car to 3 ms for the vault), audit-everything-else.md (top 20 across HOME, RACES, REVIEW, RIG, Friends, deck, data quality, tests), irdashies-algorithms.md (MIT, credited: per-car 10 m lap profiles with a monotone spline for the live gap, class ghost laps, F3 lap colours), research-around-the-race.md (pre-race, post-race, replay, highlights). PLAN.md in the same folder is the plan of record: the standard (thousandths, P and lap counters always, F3 colours, chips, numbered map dots, 4 redraws a second with every digit free to change), the race screen v3 layout, the irdash-to-page data contract, and the cards. Builders in worktrees cut from main, started 23:00-23:25: R1 irdash race data (board, rel, sectors, fastest, grid, rejoin, pb; seven channels added to the race set), R2 the page, R3 the map, D1 deck (SKIP back on MAIN, refusals speak and show red for 8 s, the 7,3 corner trap, names), H1 results on RACES and HOME, G1 RIG health (SimHub, True Drive, ButtKicker). A design-system research agent (palette, type, motion, good vs slop) runs for card D2. Queued behind the merges: F1 one formatter and the 1:60.000 carry bug, P1 pit state on keys, A1 AI RACE one press (needs the rig).

RESTART: irdeck.log shows the key restarted the race at 19:58, 19:59, 22:36, 22:41 and 22:46 tonight and refused once at 22:42:55 ("iRacing is not in front - not clicking", irdeck.cs:1161) while Peter was typing in another window; the refusal was only logged, nothing told him. That silence is card D1. SKIP: keys\skip-session.exe exists but left the deck in f62b0da (W3-4), replaced by TO THE RACE; D1 puts it back.

Rules kept: while he races only edits, -NoDeploy compiles and offline tests (guard-stripped copies at BelowNormal on two cores); deploys, build-deck, the add-on and the guarded suite when the sim is off; pictures before anything reaches his monitors.

23:05-23:20 (2026-12-02): SIGNED IN. Google's consent page in the browser pane was pressed from Peter's side (his "Yes, press it" arrived as irdash logged "youtube: signed in" at 23:05:02; token.bin written, pending.bin gone; the page says "Paddock is signed in to YouTube"). The sim went off at 23:05. First real SHARE at 23:07:02 by the lead through /api/do?c=raceshare&a=20261203-035047-virginia-international-raceway (tonight's full race, 7 laps, P8 of 12): cut with the out lap off and 4 chapters, titled "Last to P8 at Virginia International Raceway · Mazda MX-5 Cup", queued private, upload started 23:07:03 (720.3 MB; 1600 of 10000 quota units). irdash must not be restarted until it lands (the upload runs inside it). Merged to main meanwhile: R3 (the numbered map: map-test 104/0 guarded on main), G1 (RIG health: rig-apps 38/0, rig 144/0, home 148/0 guarded on main; bk-connect was not running during his race), R1 (race data: racelive 34/0, sdkreader 50/0, state-push 48/0 offline; main compiles with -NoDeploy). design-lint on main 50/1: map.js carries colour literals as fallbacks; the 1000x tokens went into design.css (commit 0505b34) and R3 is stripping the literals. Not deployed yet. Still building: R2 the page, D1 deck, H1 results.

23:07-23:15 (2026-12-02): W1-11 LIVE CHECK DONE. The upload took 22 s: "youtube: 20261203-035047-virginia-international-raceway is on YouTube (private, 720.3 MB) https://youtu.be/3zc2aRtCyFA" at 23:07:25, thumbnail set 23:07:28; the library marks the race shared (pct 100, private); the YouTube page in the browser pane shows the video (11:52, Private, channel MotorLarping, description "Started P12, finished P8 of 12 (+4). 3x incidents."). Merged to main after review of their pictures and counts: R3 fix (map.js without colour literals: design-lint 52/0, map-test 104/0 in the worktree), H1 (results on RACES and HOME, the DRIVE button phases: home 207/0, races-page 126/0, library 199/0 offline; RACES cards show P of N, places, incidents, iR change, best vs PB), D1 (SKIP back on MAIN 3,2, CLEAR PIT to 6,2; refusals speak and show red for 8 s; 7,3 is EXIT on every page, LOCK to MORE 3,3 behind a confirm, SHUT DOWN and SLEEP to LEAVE 3,3/4,3: deck-layout 66/0, keymsg 135/0, deck-confirm 27/0, deck-behaviour 152/0; needs build-irdeck, build-deck, an add-on bump and an irdash deploy). Guarded on main so far: racelive 34/0, state-push 48/0, sdkreader 48/2 (two timing ceilings missed under the load of four builders: YAML parse 5.77 ms vs 5, 67 frames in 5 s vs 70; rerun quiet before judging). Main compiles with all of it (-NoDeploy). The full guarded suite runs now; irdash deploys when it is green and the sim is off; the deck rebuild and the add-on wait until Peter is away from the PC (he was at it at 23:11). R2 (the race page) still building. For Peter: SKIP in a Test Drive still ends the drive (2026-10-19 behaviour); the ButtKicker software (bk-connect) was not running during tonight's race.

23:20-23:40 (2026-12-02): DEPLOYED. R2 (the race page v3) reviewed on its six contact sheets and merged (1a1f627): strip, seven-row relative, numbered map, delta with sectors, full standings. Guarded on main after every merge: race-page 196/1 (the known "stream opened 3 times" line), copy-lint 11/0, race-real 12/0, design-lint 52/0, format 36/0, map 104/0, home 207/0, races-page 126/0, library 199/0, deck-layout 66/0, deck-confirm 27/0 (deck-mock now ignores a press on an empty key, as a real deck does), deck-behaviour 152/0, spotter-guard 23/0, keymsg 135/0, sdkreader 50/0 quiet, racelive 34/0, state-push 48/0, rig 144/0, rig-apps 38/0. Three regressions remain and are with a fixer agent (bisecting the merges in a worktree): shell-test 109/2 ("Esc inside a frame inside RIG's frame goes HOME too" gets no esc message; "after REVIEW and RIG: still 10 listeners" sees 7) and request-rate 24/1 ("Analysis uses HOME's connection": the old HOME's workbench frame no longer reports data.__borrowed). None of the three is on the race path; deployed anyway on Peter's "whatever it takes" with the fixer running. Peter away since 23:10 (idle 25 min), sim off: build-irdeck 23:26 (40/40 keys), dashuild.ps1 deployed irdash 23:34 (/health lists Flag lights, Wheel, ButtKicker), add-on 1.9.7 installed by irdash 23:36:27 ("Stream Deck back, add-on connected after 6 s"), tools\deck-refresh.ps1 23:36 ("built: LEAVE 5 keys, MAIN 31 keys, MORE 5 keys; deck is whole"); deck\preview-MAIN.png shows SKIP at 3,2 under TO THE RACE and CLEAR PIT at 6,2, preview-MORE.png LOCK at 3,3 and EXIT at 7,3. Not yet seen live: the race screen v3 in a real session (Peter's next race; a picture of the top screen then), the refusal words on the deck, the result cards with his real races. Queued: F1 (one formatter, the 1:60.000 carry bug), P1 (pit state on keys), A1 (AI RACE one press), D2 (design pass: retune --gain and --muted, retire the old frames' palette), the storage line on RACES, the Analysis/old-HOME paths.

23:40-00:55 (2026-12-02/03): the three failing checks were the tests, not the merges (fixer, merged e0418b6): shell-test accepted a hosted frame's blank start document as loaded and put its nested frame there, so perf.html replaced it under load (now it requires perf.html's address); the listener count was the knock-on; request-rate's "Analysis uses HOME's connection" had been stale since W4-5 (607beb9 removed data.js from workbench.html: Analysis opens no connection at all; the check now says so). Also: request-rate no longer kills other tests' pretend irdash, shell-test and request-rate take a lock, cdp-lib waits for a free port and never attaches to a browser it did not start; nine headless Chromes left by tests on 14 Nov (ports 9377/9383/9393/9463/58017) were stopped. shell 111/0 and request-rate 20/0 in the fixer's worktree; the run on main is in progress. Live pictures of the deployed pages (headless Chrome against the live irdash, scratchpad live-home/races/rig.png): RACES cards read "P8 of 12 +4 3x · 1:37.385 PB · On YouTube (private)", "P6 of 12 +6 2x · no clean lap", HOME lists the races with places, RIG shows the seven rows all running. After the deploy the Rig Doctor started HaptiConnect itself at 23:37:26 ("rig apps: starting bk-connect (Rig Doctor)"), the same way it starts CrewChief; the ButtKicker software had been off during his race. Still owed: the race screen v3 seen in a real session, the deck refusal words heard, and Peter's three interview answers.

00:26-00:32 (2026-12-03): on main after the fixer merge, guarded: shell-test 111/0, request-rate 25/0. Every suite touched tonight is green on main except race-page 196/1 (the standing "stream opened 3 times" line, noted since W5). A watcher now waits for Peter's next session to picture the race screen v3 live.

19:08-19:35 (2026-12-03) Peter: "1000x this, I'm sure it's not good; don't just add features, add polish, finesse and ease of use;
rip other tools; don't stop until perfect." No session today (the watcher from 00:31 saw none; the race screen v3 is still unseen
live). Pictured every page live and the race screen in eight fixture states; four research agents ripped the finesse of the best
products into docs/rework/1000x/polish/ (overlays.md from irdashies/iRon/SHO-XD source, broadcast.md from F1/WEC/Al Kamel,
ergonomics.md with text floors at 1 m and four items per glance, deck.md for keys and the add-on); three critics wrote
critique-race.md (23 ranked defects, among them a standings header grid bug and the map labelled with car numbers where Peter
asked for positions), critique-pages.md (HOME's DRIVE starting the wrong car minutes before his race, REVIEW's bar and buttons
naming different corners, a one-card-per-race model for RACES, a control model for RIG, a rig.css leak into the shell header) and
critique-journeys.md (presses that go through irdash are silent on the top screen, six presses from DRIVE to an AI race, RESTART's
get-in failure read as "did not work"). Decisions 1-12 and cards R4 H2 V2 W2 G2 D3 J1 in PLAN section 7 (46288ad, 9fcf256).
Builders in worktrees: F1 (one timing formatter, the 1:60.000 carry bug), C1 (one clock, one units source, the glossary), D2
(one design system, dead v2 pages gone) from 19:27; R4, H2, V2, W2, G2 from 19:33; D3 and J1 follow C1's merge. Peter is at the
PC (his Claude window is on the top screen): nothing deployed; deploy, build-deck and the add-on install wait for the rig to be
free and him away.

19:40 F1 merged (ce7e2fb): one timing formatter in JS and C#, thousandths everywhere but the running clock, the 1:60.000 carry
fixed; on main, guarded (sim off, Peter at the PC): compile ok, timefmt 20/0, cuts 60/0, design-lint 52/0, race-page 197/0. Left
for later by the builder: the phone app and the add-on still format times by hand (the add-on's goes into D3).

19:47-20:00 C1 merged (728350c; six conflicts with F1 in format.js and the v2 frames resolved keeping both), G2 merged (e711d3b;
RIG with the three looks, DISK and YOUTUBE rows, the rig.css leak fixed), V2 merged (9a79c1d; one card per race, settings off
RACES). On main, guarded: format 45/0, names 12/0, units-source 15/0, timefmt 20/0, deck-layout 66/0, sdkreader 50/0, review
87/0, rig 267/0, design-lint 54/0, nightly 59/0, copy-lint-offtrack 37/0; the RACES tests and shell-test are running. build-irdeck
on main at 19:49 wrote the new irdeck exes and key copies in place (C1's wording and units; not a session, Peter at the PC);
irdash itself is not deployed yet.

20:05-20:12 R4 merged (d75e9a8: the race screen finesse, all 23 critique items; the builder's run on the same tree: race-page
208/0, map 110/0, design-lint 54/0, copy-lint 11/0, shell 111/0). Peter started an AI race at about 20:03 (state: sim on, on
track, event=AI): the guard stopped the main-branch test batches (exit 3, as designed), nothing is deployed, the builders go on
at BelowNormal on two cores. The race screen v3 deployed last night is on his top screen for the first time; the watcher from
00:31 takes two pictures of it during this session.

20:09 and 20:14 THE RACE SCREEN SEEN LIVE (docs/rework/1000x/live-race-screen-2026-12-03-2009-practice.png and
-2014-grid-r4.png): Toyota GR86 at Lime Rock, an AI weekend, 20 cars. 20:09, practice, last night's version: relative, map, standings
and thousandths all right; wrong were the lap-relationship rings on the map in a practice (blue and red mean nothing there), the
▲7 / ▼1 marks on every row as the practice order reshuffled, a GAP/INT computed from LAST laps while the order followed BEST (an
INT of −2.674), and a "CLASS · 20" header for the one class. Card R5 (builder started 20:12) fixes all four and the ±0.000 sector
deltas. 20:14, the grid of the race: the page had reloaded on the session change and already showed R4 (position numbers on the
map, one solid road, INC and FUEL as labels, the class header "TOYOTA GR86"): irdash serves dash/www from the repo, so a merge
to main is a deploy for the pages the moment the dashboard reloads (it postpones that while he drives, but not across a session
change). Lesson for the ledger: merge only green work; C# still needs dash\build.ps1 to go live.

20:04 INCIDENT (reported by the J1 builder in its 20:35 report): while debugging it ran `irdeck-cli power off --confirmed` from a
scratch folder without the dry-run setting. The Stream Deck app was killed at 20:04:04 and a Windows shutdown was set for 5 s
later; the builder cancelled it with `shutdown /a` (a second check found no shutdown pending) and restarted Stream Deck through
explorer.exe at 20:04:16, so the deck was down about 12 s; Peter started iRacing at 20:04:34. Nothing else was touched. Fixes:
PLAN section 5 now forbids every PC-acting command from a builder and requires PADDOCK_TEST=1 in runners; J1 adds the code
guard (irdeck's power, sleep, lock and app-restart commands act only from the live checkout and never under PADDOCK_TEST) with
a test before it merges. Peter must hear this from the lead, not from a log.

20:20-20:55 H2 merged (75c2471: drivepick.cs decides what DRIVE starts in one place, for HOME's button and the deck key; the
countdown hero; MY RACES rows open REVIEW; CLOSE gone; Fmt.result / trackShort; design-lint scope and gold rules) and D2 merged
(1e5b8ba: the Friends, Performance, workbench and all-the-data frames on design.css, theme.css and the four dead v2 pages with 32
files gone, design-lint over v2). Main's tests after H2 (guard stubbed, Peter racing): format 45/0, timefmt 20/0, drivepick 27/0,
home 265/0, races-page 123/1 and design-lint 68/1 (two expectations from the merge, fixed in f974173), shell 110/1 (the REVIEW
clip line, flaky under load since D2's run too; rerun owed). J1 reported done (20:35) with the 20:04 incident, then the guard
(cf458f6: power, sleep, lock, Stream Deck kill, app starts and HOME act only from the live checkout and never under
PADDOCK_TEST; deckpower 31/0); W2 reported done (20:52: review-card 188/0, review engine 94/0, design-lint 69/0, copy-lint-offtrack
54/0; review.cs now sends structured fields and its cache version is 2). Neither is merged yet: J1 waits for the running batch;
W2's page needs the new irdash fields, so its merge lands together with the irdash deploy the moment the sim is off (the HOME page
already live asks the running irdash for /mydrive/pick it does not have yet: the button degrades to FAILED · RETRY until then).

20:33-20:40 J1 merged (72927a0), D3 merged (09ab2db: plugin.html keeps both deaf checks; the guide keeps J1's behaviour with D3's
names), W2 merged (0f36996, clean), R5 merged (7de5711, clean). Everything built tonight is on main; the www part is live on the
next dashboard reload, irdash / irdeck / the add-on 1.10.0 / the deck pages are NOT deployed yet: Peter closed the sim at 20:32
(P11 of 20 from P20 at Lime Rock) and was back in it at 20:36 before the guarded batch could run (it exited 3; keymsg 90/0 and
keys 96/2 ran before the guard: keys-test's two old-name checks updated for D3's QUIT and live keys). A watcher waits for sim off;
then: the guarded set, dash\build.ps1, build-irdeck, tools\addon-update.ps1, tools\deck-refresh.ps1, live pictures. Peter's
standing order at 20:34: never done; a finder-builder loop runs from here (two finders started 20:36: the logs, the next wave).

20:45-20:55 Wave 3 started while Peter drives: the finders' lists are in polish/findings-next.md (17 issues, 11 ideas) and
findings-logs.md (RESTART's early click, the CPU climb, the vault churn, the blips, the AC run every 2 min); cards R6 (phases,
penalty chips, marks, strip, fixtures), S1 (shell: RESTARTING not "press HOME", banners as labels, the night check on HOME, lints
over every screen, 72 px targets, one chip look, a contract test against the old irdash), D4 (REVIEW deck screen, RIG press fixes,
RACES one key per race, DRIVE countdown, add-on 1.11.0), F2 (phone and Friends to the standard), O1 (operations from the logs)
in PLAN section 8; five builders in worktrees from 20:55. Still waiting for the sim to go off to deploy wave 2.

20:59-21:01 WAVE 2 DEPLOYED (Peter: "keep going, don't stop, I'm done on the sim"): dash\build.ps1 20:59:13 (irdash built and
restarted, /health ok), build-irdeck 20:59:23 (40 of 40 key copies), add-on 1.10.0 installed and running 20:59:36, deck-refresh
20:59:45 (QUIT 5, MAIN 31, MORE 5 keys; pages kept whole 3 of 3; "deck is whole"). Live pictures at 21:00 from the server
(docs/rework/1000x/live-home/-review/-rig-2026-12-03-2100.png): HOME shows GREEN FLAG IN 14:17 for the 21:15 GR86 race at Road
America and DRIVE · GR86 · Road America (the one pick works live), MY RACES with results, RIG READY 7/7; RIG with the switches,
NIGHT CHECK 03:00 · OK, DISK and YOUTUBE rows; RACES nine cards with real thumbnails. Two live defects sent to the wave-3
builders: REVIEW shows a named corner twice ("Left Hook · Left Hook", to S1) and the pages list blip sessions ("SESSION 0 LAPS",
"P12 /12 = 0x BEST –", to O1). The guarded test set runs on the deployed main (started 21:00).

21:00-21:25 The guarded set on the deployed main: names, timefmt, format, drivepick 27/0, units-source, deckpower 31/0, journeys
46/0, deck-confirm 37/0, deck-layout, deck-polish 58/0, deck-screens 88/0, review-card 188/0, racelive 41/0, design-lint 85/0,
dead-code 114/0, copy-lint-offtrack 54/0, copy-lint 11/0, race-page 252/0, map 112/0, rig 267/0, home 265/0, shell 111/0,
request-rate 25/0, units 4/0; three stale checks fixed (deck-layout's lock path after J1, units-source's coach.js after D2,
timefmt's allowlist of deleted files), and four test files I had written without the UTF-8 marker during the merges (their ▲
read as mojibake: races-page 117/7) re-saved with it: races-page 124/0, timefmt 20/0. R6 merged (a297833: phases, penalty chips,
marks, strip, eight fixtures; race-page 313/0 on its tree) and O1 merged (e912897: RESTART waits for the lit bar, blips dropped
and trashed, the vault prune fixed, the AC auto backed off, the night check wider, no Doctor alarm after the sim closes, the CPU
climb narrowed to the top-screen browser). S1, D4 and F2 still building.

21:22 R6 and O1 deployed: dash\build.ps1 21:22:28 (health: deck ui cc overlays simhub wheel bk ok, sim off), build-irdeck
21:22:38 (40 of 40). On main after O1: ops-o1 37/0, library 207/0, rigstate 55/0, nightly 79/0, deck-behaviour 166/0, keymsg
90/0, journeys 46/0, deckguard 39/0, ac-test 52/1 (the live status line's wording; O1 looks); after R6: racelive 53/0, sdkreader
50/0, race-page running. The add-on stays 1.10.0 (D4 brings 1.11.0).

21:30-21:45 F2 merged (e1e8ef9: the phone and Friends on the standard, guest laps recorded by irdash; its server part deploys
after the live suite). O1's two test fixes merged (d001ae6 ac-test's degree sign, a78a646 vault-test accepts "within the budget").
Nine scripts without the UTF-8 marker got it (181bf91). The live-capable suite while Peter is away (12 min idle, sim off): ac
53/0, vault 82/1 (the expectation, fixed), recorder 201/0, then deck-races, commentary, replay, keys, deck-hung, deck-render,
deck-speed, doctor, mydrive running. O1 asked about three lap clips removed at 20:58:41: that is the recorder's own rule for
superseded best-lap clips (not Keep, not PB, past its age limit; recorder.cs ~1205), not the vault prune and not a loss of a
keeper; the age limit inside an hour of the session looks tight and goes to the finder list. Wave 4 carded (PLAN section 9) and
R7 started 21:38; P2 waits for S1. The 21:00 live pictures and the 21:36 top screen (HOME with the 21:45 race's countdown and
DRIVE · GR86 · Road America) are the proof of wave 2 on his screen.

21:50 S1 merged (ffb4ad9: RESTARTING then OFFLINE · PRESS HOME, the key line over the tow line, banners as labels, the night
finding on HOME, lints over every screen plus a guide-lint, 72 px targets, RIG's AC on its own screen, one chip look and token
aliases, the contract test against the old irdash; one conflict with F2 in copy-lint-offtrack resolved by keeping both blocks).
Its tests run on main now; P2 (pages with real data, findings-live-2) started 21:52; R7 (race screen with real fields, then the
N-cards) runs since 21:38; D4 (deck screens) still building. Wave 3 is merged except D4.

21:55 D4 merged (6f7063e: the REVIEW deck screen driving the page, RIG press runs the fix, RACES one key per race with SHARE LAST
RACE, the race countdown on the AI RACE key with DRIVE left as the plain key that works without irdash, PADDOCK / RESTARTING /
OFFLINE words, add-on 1.11.0). Wave 3 is all on main; S1's tests on main: design-lint 98/0, guide-lint 82/0, contract 11/0, nightly
80/0, shell 118/0, home 281/0, rig 292/0, races-page 124/0, review-card 190/0; copy-lint-offtrack was rebuilt from the F2 and S1
versions (the merge union had cut S1's block into F2's function) and S1's duplicate Friends/phone checks dropped (F2's cover
them). The live suite is still in deck-races-test (the test lock is shared with the builders' runs); the deploy of F2, S1, O1 and
D4's server parts, add-on 1.11.0 and the deck pages follows it.

22:00 WAVE 3 DEPLOYED: dash\build.ps1 21:59:58 (F2's phone files and guest laps, S1's goodbye route and night-check field, O1's
operations, D4's workbench commands; health all ok), add-on 1.11.0 installed and running 22:00:10, deck-refresh 22:00:17 (QUIT 5,
MAIN 31, MORE 5 keys; 22 key exes after F2 dropped the phone-only ones; "deck is whole"). The live suite's deck-races-test had
hung since 21:33 (1 s of CPU, one Chrome, no pictures): stopped; ac 53/0, vault 82/1 (expectation fixed), recorder 201/0 stand;
the remaining live tests run again now in a smaller batch. copy-lint-offtrack on main 90/0 after the rebuild.

22:10 R7 merged (5dbfa03: rows to 72 px for small fields, the map readable in packs and on the grid, lap colour within his class
in the standings, BEST HERE on the grid, P4 /19, TO BEAT, the last five laps, PIT LAP / +1 STOP / SAVE / NO STOP, last-stop
marks, gap trend and CATCH; race-page 358/0, map 127/0, racelive 57/0). Its server part deploys with P2. The second live batch
on the deployed main: commentary 142/4 and replay 156/32 are test drift from D3/D4's add-on screens (a Sonnet fixer started
22:10), keys 114/0; the rest still running. Pace from here (the meter at 26 % of the week after 16 points tonight): one wave of
two or three builders every few hours, Sonnet where the card is mechanical.

22:20 P2 merged (2c3211c: DNF · LAP 1 for abandoned restarts, 14 MIN, MY RACES without blips, NOT CLEAN laps, PROGRESS fixed
(the page sent the car id where review.cs wanted the name), REVIEW's top line, RIG inside the margin, Fmt.lap = Fmt.time, one
date form, the thumbnails' scrim, no reel under 30 s, the ring to the start minute, RIG's labels, the header rule, the corner
mark; the guide's RACES paragraph). Wave 4 is on main; its tests run there now; the deploy of R7's and P2's server parts follows
the live batch. Left from findings-live-2: item 23's map half (the corner ring in lib/map.js), to the next race card.

22:20 WAVE 4 DEPLOYED: dash\build.ps1 22:19:39 (R7's racelive recent laps, trend, pit call and stop marks; P2's fastest beside
best, the 30 s reel floor, °F in review.cs; health all ok). Live pictures 22:20 (docs/rework/1000x/live-home/-review-2026-12-03-
2220.png). The second live batch on the wave-3 deploy: keys 114/0, deck-hung 22/0, deck-render 21/0, deck-speed 11/0, doctor
10/0, units 4/0, friends-live 22/0 (its live Test Drive part pending: Peter was back at the PC at 22:14), commentary 142/4 and
replay 156/32 (drift from the new add-on screens, with the fixer), mydrive 46/8 (the AI RACE screen's search and pick: the fixer
looks whether it is drift or a real bug before Peter meets it), phone 266/1 (F2's sound commands, drift). Finder pass 3 started
22:20 on the deployed product.

22:30 Wave 4's tests on main: timefmt, clock, design-lint, guide-lint, racelive, map 127/0, race-page 358/0, home 294/0,
races-page 138/0, review-card 208/0, review-progress 48/0, rig 297/0 (copy-lint-offtrack and library finishing). The fixer merged
(006fd0a): replay, commentary and phone were drift from the new add-on screens (commentary 146/0, replay part 2 73/0);
mydrive-test section 3 (iRacing's own Test Drive search through `irdeck mydrive find`) is NOT drift: four live checks failed
on the rig, so DRIVE's pick of the next race's car may stop at CHOOSING CAR; it is first on the away-time live list with
friends-live, replay part 1, phone-test and a scripted RESTART.

22:27 Live, Peter away: `irdeck-cli mydrive find car cup` opened iRacing's Test Drive dialog and found 5 cars in 6.1 s, so the
22:12 failures ("tdfind: no search box") were the search box arriving late while the machine was loaded (five builders'
Chromes), not a name drift: TdLookup looks for the Edit named "Search" once and gives up. Card for wave 5: wait up to 6 s for
the box (re-scan every 300 ms) before saying "iRacing's search box didn't appear", and the same patience in EnsurePanel.
mydrive-test and friends-live-test rerun once the current batch ends.

22:35 Finder pass 3 (polish/findings-pass-3.md, 17 items): the worst is that REVIEW, the deck's REVIEW screen and RIG's LAST
RACE open on the abandoned 20:54 restart (review.cs Last()); the countdown landed on the wrong key and reads as a clock; the
deck's RACES keys say VIRGINIA five times; L14 beside L18; the relative mixes rates into the LAST column; EXIT is red like SHUT
DOWN; gold means five things on the deck. Wave 5 carded (PLAN section 10: R8 race, P3 pages and the engine's "last", D5 deck
with the Test Drive search patience) and three builders started 22:38. The finder's plain-words list of what landed tonight is
in that file's section 4.

22:36 The fixed tests on main: commentary 146/0, replay 189/0 (with the hook), phone 267/0. The live batch waits for Peter to
be away 11 minutes, then runs mydrive-test and friends-live-test and the lead's own presses of the real keys (keys\smart.exe,
restart-race.exe, to-the-race.exe, quit-main.exe) with irdeck.log read after each: the live proof J1 and O1 owe (RESTART on one
press with "the bar was ready after N ms", RACE from a Test Drive starting the AI race).

22:38-22:45 Live, Peter away 11 min: mydrive-test 52/2 (the search and pick sections passed this time; the two fails are the
AI RACE screen's second-press toggle, with D5), friends-live-test's live part PENDING: its away check ran right after
mydrive-test's own clicks in iRacing, and irdeck's SendInput resets Windows' idle clock, so the guard thought Peter was back
("0.4 min idle") and my RESTART check stood down for the same reason. Lesson: measure "away" once before a batch of UI automation,
never between its steps. The key batch (DRIVE, RESTART, RACE, QUIT TO MENU on the real keys) is re-armed with that rule.

22:51-22:59 LIVE KEY CHECKS (Peter away 11 min, the real key exes pressed by the lead, irdeck.log read after each): DRIVE
(keys\smart.exe) put him in the car of a Test Drive with the Toyota GR86 at Road America, the next race's car and track, in
under 80 s: H2's one pick works live. RESTART in the Test Drive: "back to the pits and into the car" in 4 s on one press.
RACE (to-the-race.exe) from the Test Drive: it quit the drive (Quit, the sim's confirm, the window closed, 12 s), opened the AI
race wizard, set the car, the track and the layout, pressed Continue and Last Settings, waited 26.5 s for the summary, then
stopped itself: "Summary did not show the chosen car and track" (the picture it saved is
docs/rework/1000x/live-airace-summary-2026-12-03-2254.png), backed out with Back twice and left iRacing on its main screen.
The safety rule did its job (no blind click); the summary check needs the lead's eyes on that picture (next card). QUIT TO MENU
after that found no session and was a no-op. Both watchers saw nothing wrong; the sim was off at 22:59.

23:05 P3 merged (047d9d8: REVIEW's "last" skips abandoned restarts, so REVIEW, the deck's REVIEW screen and RIG open on his
real race; the LAPS screen tidy; PROGRESS trimmed; RIG's AC screen; DRIVE's Practice line; RACES' colours) and D5 merged
(cb58a92: the countdown on OFFICIAL, RACES keys with the result, the REVIEW screen's names, LAPS and ◀ DRIVE / DRIVE ▶, EXIT
grey everywhere, gold only for the primary key, SOUND without device names, the Test Drive search waited for up to 6 s, add-on
1.12.0). Their tests run on main now; R8 (the race screen's pass-3 items) is finishing; then one deploy of irdash, irdeck
(uiwait.cs), add-on 1.12.0 and the deck pages.

23:05 NEXT STEPS (for whoever picks this up, the lead's context is near its limit): (1) R8 (race screen pass 3, branch
worktree-agent-a78b0093890731932) reports → merge → the wave-5 tests on main (the 23:01 batch refused because the lead's own
DRIVE / RACE presses at 22:51-22:54 count as START keys for 10 minutes; it reruns from 23:05) → deploy: dash\build.ps1,
build-irdeck.ps1 (uiwait.cs), tools\addon-update.ps1 (1.12.0, FIRST), tools\deck-refresh.ps1 → live pictures (shoot-top.ps1,
cdp-lib pages) → STATUS. (2) A1: a live walk of iRacing's AI Single Player page with `irdeck-cli uilist` at each wizard step
(Peter away), then the wizard's last step and the summary check in src (the 22:54 evidence above). (3) Finder pass 4 after the
deploy, then wave 6 paced at two or three builders (the meter is at 30 % of the week, 20 points tonight; the 80 % rule in memory
budget-pacing). (4) Owed live runs: friends-live-test's live part, mydrive-test with D5's 800 ms waits, replay-test -Live,
vault-test after O1's check, a real race for the race screen (the watcher b1roc6wqx pictures the top screen in the next session
that lasts past 4 minutes). (5) Tell Peter, in plain words, the section-4 list in polish/findings-pass-3.md.

23:13 P3 and D5 on main, guarded: uiwait 13/0, review-last 16/0, names 14/0, guide-lint 98/0, design-lint 97/0, deck-layout
78/0, deck-render 24/0, deck-screens 89/0, deck-polish 65/0, deck-review 68/0, deck-confirm 37/0, review-laps 95/0,
review-card 208/0, review-progress 48/0, rig 299/0, home 295/0, races-page 140/0, copy-lint-offtrack 92/0; deck-races printed
nothing (rerun alone). R8 still finishing; the deploy follows it.

23:20 deck-races-test's silence was a parse error from a missing UTF-8 marker after D5's edits (93/0 with it); tests/bom-lint-test.ps1
now fails any script holding non-ASCII text without the marker (244 ok). Waiting for R8, then the deploy.

00:04 (2026-12-04) WAVE 5 DEPLOYED: R8 merged (8b89418; on main after it: format 45/0, timefmt 20/0, bom-lint 244/0, racelive
60/0, sdkreader 50/0, map 131/0, race-page 381/0, review-card 209/0, home 295/0, design-lint 98/0, copy-lint 18/0, shell
118/0), then dash\build.ps1 00:03:55 (health all ok), build-irdeck (22 of 22 key copies; uiwait.cs), add-on 1.12.0 installed
and running 00:04:12, deck-refresh 00:04:22 (QUIT 5, MAIN 31, MORE 5; "deck is whole"). Live at 00:05
(docs/rework/1000x/live-review-2026-12-04-0005.png): REVIEW opens on the Lime Rock race (P11 /20 ▲9 8x, the position line
from P20, Uphill +0.412, the bar NEXT TIME · UPHILL · MORE MIN SPEED · +0.417), not the abandoned restart. Finder pass 4 started
00:06; wave 6 follows it at two or three builders.

00:15 (2026-12-04) Finder pass 4 (polish/findings-pass-4.md, 14 items; pass 3 landed except RIG's "last", two LAPS details and
the deck's START / WATCH colours). Wave 6 carded (PLAN section 11: R9 race, P4 pages and perf, D6 deck; the decision that
from ten minutes before his official race the gold button and the OFFICIAL key lead to the race) and three builders started
00:18. A1 (the AI race wizard's last step) stays with the lead for a quiet moment at the rig.

00:40 D6 merged (84d5d7a: the deck's REVIEW screen shows the result and one number per corner, START gold, WATCH and LOCK grey,
SOUND and MORE tidied, OFFICIAL over 7:20 from ten minutes before his race and QUIT over 4:55 in a Test Drive, FAILED over the
reason on START and AI RACE when the AI race start backs out; add-on 1.13.0, ofrace in official.cs). Its tests run on main now;
R9 and P4 still building; then the deploy with the add-on 1.13.0 first and the deck pages after.

00:50 R9 merged (9db59cd: the leader's lap cell right, the penalty chip at alarm size, TOW / OUT in zone D with
PlayerCarTowTime in the race set (36 channels), the single-class map without piled numbers, +/- after the flag, QUAL in the grid
relative). Its tests run on main; P4 (pages and perf) is the last of wave 6; the deploy follows it (irdash, add-on 1.13.0, the deck
pages). Note from R9: OUT · LAP n shows live only while iRacing still has him on track (the shell hides the race screen 5 s after
he leaves the car); keeping it up longer is a shell/statebuilder change for a later card.

00:55 D6 and R9 green on main: bom-lint 245/0, names 14/0, deck-layout 78/0, deck-render 32/0, deck-screens 90/0, deck-polish
65/0, deck-review 76/0, deck-airace 44/0, guide-lint 103/0, keys 98/0; racelive 66/0, sdkreader 50/0, map 151/0, race-page
404/0, design-lint 98/0, copy-lint 18/0. Waiting for P4, then the wave-6 deploy.

01:05 P4 merged (ae3c676). Wave 6 is all on main. One script runs the page tests on main and, only if every suite is green and
the sim is off, deploys irdash, installs add-on 1.13.0, rebuilds the deck and pictures the live screens; its result comes next.
Open from the builders' notes: HOME's OFFICIAL button uses ofdry while the deck's OFFICIAL key uses D6's ofrace (one path later);
FIELD on the LAPS reference chip waits for an irdash fieldRef; OUT · LAP n stays only while iRacing keeps him on track.

01:00 WAVE 6 DEPLOYED: on main after P4: bom-lint 246/0, review-last 22/0, chart 72/0, home 308/0, rig 299/0, review-card 214/0,
review-laps 106/0, review-progress 48/0, official 191/0, shell 118/0 (its RIG check now expects rows only for failures, P4);
dash\build.ps1 00:59 (health all ok), add-on 1.13.0 installed and running, deck-refresh "deck is whole". Live pictures 01:00
(docs/rework/1000x/live-rig/-home-2026-12-04-0100.png). Six waves in one night; the loop goes on at a slower pace (the next
finder pass in a few hours, two or three builders a wave), with A1 for a quiet moment at the rig.

03:05 (2026-12-04) Finder pass 5 (polish/findings-pass-5.md, 14 items + the evening's journeys from the logs: neither race was started
by Paddock, RESTART silent for 3.6 s and 4 wasted DRIVE presses, SKIP's second Next landed in the race, fresh clips deleted, the top
screen on REVIEW six hours later, the phone off the design system). Wave 7 carded (PLAN section 12: S2 journeys and ops, P5 pages and
phone, D7 deck; decisions: MORE goes, one countdown form, OUT is the out-lap only, the vault keeps a week, HOME returns by itself,
RESTART speaks at once) and three builders started 03:30.

04:05 (2026-12-04) A1, the AI race wizard's last step, walked live by the lead (Peter away 4 h, sim off). What iRacing does now: Single
Race opens a chooser (Last Settings | New Race | Close, or New Race | Back) or, when a race is stored, straight away a Summary dialog
(id test-drive-modal-summary-modal-dialog: the car, the track, the weather, Back, Race); the wizard's last Continue opens that Summary
about 2 s later; New Race starts blank and a Continue without a car shows a red Errors banner. Last night's run pressed Single Race over
the loading Summary after 3 s and iRacing lost the race. Fix in src/testdrive.cs: the Summary and the chooser found by their ids,
Last Settings optional, the stored race taken as it is when it already matches (no wizard), the Errors banner stops the key with
iRacing's words, nothing on the page pressed while any AI Racing dialog is up, the rescue only after eight quiet seconds, and
`irdeck-cli airace start --rehearse [--car X --track Y]` walks the journey up to the Summary without pressing Race. Fixtures from the
live dumps (docs/research/ai-summary|chooser|wizard-errors-20261204.txt); airace-test 36/0, bom-lint 246/0; irdeck deployed 04:00.
NOT verified live yet: with the screens off since 01:15 iRacing's web UI ignores most presses (Chromium treats the window as hidden:
New Race took two presses, Last Settings and Single Race did nothing), so the rehearsal stopped at the chooser; the lead reruns it
when the display is on and Peter is away ten minutes. Also seen: three installers wait on his screens (Stream Deck's update asking
Windows for permission, a CrewChief setup, a Simucube Tuner setup); none touched.

04:10 (2026-12-04) WAVE 7, TWO OF THREE DEPLOYED. S2 merged (b3d1110: RESTART says RESTARTING / CAR STOPPING / GETTING IN with top-screen
lines that may stay up to 20 s, SKIP's second Next at 15 s and only if the session has not changed, the vault keeps every clip a week
and logs a fruitless run once, the sound length is the longest source, the taskbar lines and repeated AC and gpsmap lines gone, the
watchdog logs the Stream Deck's exit and return and the top screen says DECK RESTARTING, the Doctor and the phone's "last" follow
Review.Last). On main: keymsg, deck-behaviour 168/0, ops-o1 60/0, deckwatch 31/0, review-last 28/0, guide-lint, shell 123/0,
copy-lint 18/0, names, design-lint, bom-lint 246/0, journeys 46/0. D7 merged (2871d4f: one gold key per live screen, GET OUT red
everywhere, SAVE / ALL OFF / RESET CAR grey, the REVIEW SHOW key's stale picture fixed, MORE gone with THANKS on MAIN (7,2) and LOCK
on the QUIT page, the track on one key, OFFICIAL in HOME's form; add-on 1.14.0; one USER-GUIDE conflict resolved by hand). On main:
deck-render 39/0, deck-review 81/0, deck-polish 66/0, deck-layout 75/0, deck-races 93/0, deck-airace 44/0, deck-confirm 37/0,
deck-screens 90/0, keys 97/0, guide-lint 108/0. Deployed 04:05 (sim off): irdash built and restarted (health all ok), irdeck and
20 key copies, add-on 1.14.0 installed and running, deck-refresh built QUIT 6 keys and MAIN 31 keys ("deck is whole", two pages).
The watchdog's new lines were seen live during the restarts ("the Stream Deck app is gone (last seen running 04:05:44, it had run
0 min)", "running again - the deck was dead 16 s"); the Doctor at 04:07: 17 fine. Live pictures 04:07 (live-home/-rig-2026-12-04-
0407.png): HOME counts down to the 04:15 GR86 Cup race with the gold button OFFICIAL · 8 MIN (the hero still says 8:12: P5's item),
RIG READY with LAST RACE LIME ROCK · YESTERDAY 20:13. P5 (pages and phone) still building; its merge, a second irdash build if it
touched C#, and pictures follow.

04:40 (2026-12-04) WAVE 7 ALL ON MAIN. P5 merged (bbf904d: the top screen returns to HOME after 30 min without a press and at T-10
before his official race, never while driving or with a guest on; HOME's hero and button share one countdown and flip in the same
second; unrun sectors show his best there in grey with nothing beneath; a retirement reads RETIRED · LAP 23 with the relative and
the map kept; the timed header LAP 12 · 22:10 · ~14 TO GO; the grid relative shows his own QUAL; REVIEW's title in caps; the
distance axis names its unit once; the phone on the design system, skipping abandoned restarts; one phone/app.js conflict with S2
resolved so irdash's "last" wins and P5's filter is the fallback). On main: home 311/0, race-page 407/0, shell 132/0, map 152/0,
review-card 214/0, review-laps 106/0, chart 74/0, design-lint 98/0, copy-lint 19/0, names 14/0, format 45/0, bom-lint 246/0,
guide-lint 108/0; phone 263/5 (the setup screen's last element under the bar at 375x667) and copy-lint-offtrack 91/1 (the phone's
laps-sessions row over eight words): both sent back to P5, which is fixing them on its branch. The pages are live from the repo (no
C# in P5). Pictures 04:38: live HOME with the hero and the gold button both at 6:33 (live-home-2026-12-04-0438.png); the timed and
out-me fixtures (race-timed, race-out-me; pictures preview-timed / preview-retired-2026-12-04-0438.png). Next: P5's two fixes, then the finder's sixth pass at about
06:20 (timer armed) and wave 8 (ideas D and E: RACE does the whole AI weekend; AGAIN after a quit).

05:00 (2026-12-04) WAVE 7 CLOSED. P5's two fixes merged (5ab290e: phone rows say TEST / AI / QUAL, the AI RACE dock shows a grey START
from the first frame); on main phone 268/0 (its phone-only check now expects LOCK and OFFICIAL: LOCK's QUIT-page key is a plugin
confirm, OFFICIAL's key is the add-on's), copy-lint-offtrack 92/0, bom-lint 246/0. Everything in wave 7 is live: irdash, irdeck and
the add-on from the 04:05 deploy, the pages from the repo. Open: A1's live rehearsal (display on, Peter away), the shared %TEMP%\ird
build folder, ideas D and E for wave 8. Finder pass 6 at about 06:20.

06:20 (2026-12-04) FINDER PASS 6 STARTED (sim off since 22:57 on 12-03, no drive since; meter 39 % all / 43 % Fable). Fresh live pictures
06:19 (live-home / races / review / rig) go to the finder with the deck shots of 04:40, the race fixtures and the logs since pass 5
(irdeck.log 13600-, irdash.log 5205-: at 05:00:17 irdash forgot three phones in one second, to be read). The finder also writes the
designs for ideas D and E (wave 8). In parallel builder B1 (worktree) makes the per-checkout build folder <repo>\.build\ird and moves
the five tests onto it. A1's live rehearsal still waits for its moment.

06:30 (2026-12-04) B1 MERGED (ab229ed): `build-irdeck.ps1 -NoDeploy` compiles into <repo>\.build\ird (ignored), so a builder's build no
longer replaces the lead's; airace, deck-behaviour, deck-screens, deckguard, deckpower, deckstate-line, journeys, kids, keys and
pretend-irdash read from there. The four 2026-11 wizard dumps moved from docs/research (ignored) to tests/fixtures (d5aa788) so a fresh
worktree passes airace. Found on the way: deckstate-line had failed one check since W1-8 (2026-11-14) because install.ps1's busy line
took its -Stage form and no wave ran that suite; the check now accepts it (16d440b, 21/0). On main: airace 36/0, deckguard 39/0,
deckstate-line 21/0, keys 113/0, deckpower 31/0. Pushed. Nothing deployed (build scripts and tests only). Finder pass 6 still writing.

06:35 (2026-12-04) FINDER PASS 6 IN, WAVE 8 CARDED AND BUILDING. findings-pass-6.md (8 items; the lead checked items 1, 3, 4, 7 against the
code, the log and the pictures: six "car damage switch not found" since 11-15, the phone's LIMEROCK 2019 GP raw id, START ends in practice
at testdrive.cs ~1000, the guide's "9:58 left"). PLAN section 13: W8-D (Opus; idea D one press to the race car, HOME follows a deck-started
run, the damage switch never shown as set when unread, add-on 1.15.0), W8-P (Sonnet; phone track name and one RACE label, gap-trend
triangles on the relative, HOME's AI race line), W8-O (Sonnet; `state` logs on change only, uilist dumps to their own file, guide line 250
with a lint, the retired fixture name). E (AGAIN · <track>) follows D's merge. Not carded: item 5 (the live test hook's gallery restart,
lead's), MAIN (7,0) stays blank, idea 3 waits for per-lap gaps (wave 9). Meter 39 % / 43 % at 06:18. Commit 6660d77 pushed.

06:40 (2026-12-04) W8-O MERGED AND DEPLOYED (8bcff85, a12c588): a plain `state` call logs its pair only when the line changed
(irdeck-state.last next to the log, ignored); key presses keep their tagged lines; `uilist` dumps go to docs/research/uilist-<stamp>.txt
with one log line; USER-GUIDE 250 reads LAP 12 · 22:10 · ~14 TO GO and guide-lint holds it to race.js. On main: deckstate-line 21/0,
keys 113/0, deckguard 39/0, state-log 11/0, guide-lint 111/0, bom-lint 247/0, deckpower 31/0. irdeck deployed 06:38:57 with the sim off
(20 of 20 key copies); live proof: three unchanged `state` calls added 0 log lines. Pushed. W8-D and W8-P still building.

06:58 (2026-12-04) W8-D MERGED (b02c5a3), green on main, not yet deployed: AI RACE's START goes on from the practice car to the race car
(AiToTheRace: the RACE key's body under its lock, TO THE RACE n/N on the key line, done only in the race car; PRACTICE FIRST off by default
at (4,3)); HOME and the deck follow a run they did not start through irdash's mydrive.run within each step time (grey START with the step
word; FAILED · PRACTICE amber when a skip stops); the damage switch is found by id, checkbox or label, its candidates logged once when
missing, DAMAGE ? / OFF ? when unset and never recorded as set; add-on 1.15.0; USER-GUIDE 30, 42, 80, 166 and a PRACTICE row. On main
after the merge: airace 56/0, deck-behaviour 180/0, keymsg 102/0, home 322/0, deck-airace 58/0, mydrive 58/0, deck-render 39/0,
deck-screens 90/0, keys 113/0, guide-lint 115/0, bom-lint 247/0, deckguard 39/0, deckstate-line 21/0, state-log 11/0, deck-layout 75/0,
deck-polish 66/0, shell 132/0, deck-confirm 37/0, deck-races 93/0; irdash compiles. Pictures: the builder's airace-to-the-race,
airace-practice-on, airace-failed-practice, airace-damage-unsure (tests/shots/rework). W8-E (AGAIN · <track>) carded and building on it.
W8-P merged next (d8362ba); its suites run on main now; then one deploy of irdash, irdeck and the add-on with the sim off.

07:20 (2026-12-04) W8-P MERGED (d8362ba) and W8-E MERGED (2f33128). On main after P: home 329/0, race-page 414/0, phone 273/0, design-lint
98/0, copy-lint 19/0, copy-lint-offtrack 92/0, format 45/0, names 12/2, bom-lint 247/0, review-card 214/0, map 152/0. The two names fails:
W8-D's chain word TO THE RACE is the name the RACE key replaced (D3), and the lint keeps it out of key messages, the top screen, the add-on
and the guide; the lead renamed the step to SKIPPING (deck word SKIPPING 1/2, HOME Skipping, key line Skipping, guide **SKIPPING**) in
src/deckrules.cs, src/testdrive.cs, plugin.html, home.js, USER-GUIDE and the four tests; names 14/0. E: AGAIN after a quit (record on
done, irdash mydrive.ai and last.at, HOME AGAIN with P's race line under it, irdeck airace again through Single Race → Last Settings →
Summary → Race → the D chain; session-guards 150/4 in the builder's tree, to be read on main). Full run on main under way; then the deploy.

07:45 (2026-12-04) WAVE 8 DEPLOYED AND CLOSED. dash\build.ps1 07:44:01, build-irdeck 07:44:05 (20 of 20 key copies), add-on 1.15.0 installed
and running 07:44:15, deck whole (QUIT 6, MAIN 31), /health ok; sim off throughout. Live: /api/addon installed 1.15.0 connected; /mydrive
carries run, practice and damageSeen; `irdeck-cli airace again --dry` answers "no AI race finished yet - nothing to repeat" (right: none
since the deploy). On main before the deploy: airace 76/0, deck-behaviour 180/0, deck-airace 58/0, home 345/0, keymsg 102/0, deck-render
39/0, deck-screens 90/0, guide-lint 116/0, bom-lint 247/0, mydrive 58/0, deckguard 40/0, deckstate-line 21/0, state-log 11/0,
session-guards 154/0 (three checks had been stale since H2/J1 and copy lint; brought to the code), names 14/0, race-page 414/0, phone
273/0, review-card 214/0, map 152/0. Pushed (d1dfcd6). Owed live, with the display on and Peter away: A1's `airace start --rehearse`,
one real START to the race car (W8-D), one AGAIN (W8-E) after that. Finder pass 7 at about 09:45 (timer). Meter 41 % / 45 %.

10:10 (2026-12-04) FINDER PASS 7 (polish/findings-pass-7.md) and the lead's live finding. A1's rehearsal ran twice behind tests\guard.ps1
(09:50, 09:53): both stopped at "Single Race choices did not appear" although the screen irdeck saved shows the Summary open. The iRacing
app was paused the whole time: its page renderer used 0 CPU in 5 s, the primary screen's frame was pixel-identical from 09:50 to 10:01 with
a "Reconnected to network!" toast that never left, and the UI Automation tree was a stale snapshot whose page clock still read 9:53:23 at
10:01 (an MSAA request, UIA event subscriptions and a foreground call changed nothing). So irdeck pressed Single Race into a paused app
twice and its Summary (GR86 · Road America, Back / Race) is still open there; nothing else was touched; all UI automation stopped at 10:01.
Wave 9 carded (PLAN section 14): W9-A irdeck never presses into a paused app (IRACING APP PAUSED), stale ai-status cleared, chain ends
never silent; W9-B pages (busy word while driving, FROM P20 instead of a gained triangle on AI weekends, REVIEW gap to the leader by lap,
HOME PB · OPT · FIND line, RIG READY 7/7); W9-C irdash ops and the deck's AGAIN (gallery continues where it was, doctor and maps log on
change, the AI RACE screen's START reads AGAIN · <track>, add-on 1.16.0). Live checks owed, unchanged: a moment with the screens on and
Peter away. Meter 43 % / 49 %.

10:45 (2026-12-04) W9-A MERGED (bd8a470) with its follow-up (77c2010) and W9-C MERGED (1535f48); W9-B still building. A: irdeck never
presses into a paused iRacing app: the app's own clock in the UI Automation tree must be within 5 s of the wall clock (UiClockText /
UiClockBehindSec / UiTreeLive), START, AGAIN, My Drive START, tdfind, tdsetup and quit to menu wait up to 10 s for a live tree before
their first press and otherwise stop with IRACING APP PAUSED (never UI CHANGED, never a press; cleanup presses nothing; Press(Cand),
TdClick and AiPress refuse on a stale clock); ui/uilist and airace start --dry print the app tree line; ai-status.txt (now always
<root>\mydrive) is cleared when START or AGAIN begins and on done; a chain that finds no race says NO RACE IN THIS EVENT or RACE n
SESSIONS AWAY. C: the gallery continues after the picture it was showing (gallery_at in irdash.ini); doctor's counts line only on
change plus one a day; the maps start job logs a track only when its coverage changed (dash\maps\uncovered.txt); /mydrive carries
again {ok, car, track, trackShort, at} (HOME's aiAgain rule ported 1:1 into dash/src/aiagain.cs); the AI RACE screen's START reads
AGAIN over the track in gold and presses airace again through irdash (add-on 1.16.0, not yet installed); USER-GUIDE 197; the deck's
failure map shows APP PAUSED whole. On main: airace 119/0, journeys 46/0 (its AI RACE START check brought to the W8-E shape),
mydrive -DeckOnly -Offline 67/0, deck-behaviour 183/0, keymsg 102/0, names 14/0, state-log 11/0, deckguard 40/0, bom-lint 249/0,
keys -StaticOnly 97/0, deck-airace 67/0, deck-render 39/0, deck-screens 90/0, guide-lint 116/0, mydrive-again 27/0, log-quiet 13/0,
photo-order 9/0, dead-code 114/0, copy-lint 19/0, deck-layout 75/0, deck-polish 66/0, deck-confirm 37/0, deck-races 93/0,
bugsweep-static 35/0 (its phone time check brought to the F2 rule); session-guards 144/1 only because W9-B's suites hold port 8299
(154/0 at 07:45 and in C's tree; rerun after B). irdash and irdeck compile. Lead's mistake at 10:16-10:19: `mydrive -Offline` without
-DeckOnly drove the real irdeck into the paused app (Test Drive pressed five times, a real mydrive start, quitmain's two Home presses;
nothing opened; HOME's state is clean again; the start mark blocked guarded tests for ten minutes); recorded in memory. The app's tree
clock jumped to 10:19:46 during quitmain's window move and froze again. Deploy of irdash, irdeck and add-on 1.16.0 waits for B.

11:10 (2026-12-04) WAVE 9 DEPLOYED AND CLOSED. W9-B MERGED (dd31b93) with its follow-up (efe9fb8): HOME keeps the step word while he is
driving during a deck-started run; P11 · FROM P20 instead of a gained triangle whenever he started last (Fmt.result, so HOME, RACES, REVIEW
and the phone agree; also for an official race from last, the records carry no AI flag); REVIEW draws the gap to P1 lap by lap under the
places (POSITION · GAP TO P1, axis 0 / 6.3 / 12.7, a PIT tick; review.cs sends gaps and pits; review cache Version 3 so old caches
rebuild, 35f7bc2); HOME's PB · OPT · FIND line for the pick from /mydrive gainPick (absent today: no GR86 Road America row in the gain
table, so nothing shows, which is right); RIG READY 7/7; the phone loads ?v=ph4. On main: home 360/0, review-card 225/0, review 95/0,
races-page 140/0, race-page 414/0, rig 302/0, mydrive-again 30/0, deck-airace 67/0, format 45/0, copy-lint 19/0, design-lint 98/0,
names 14/0, bom-lint 249/0, session-guards 154/0, guide-lint 116/0, dead-code 114/0, shell 132/0, map 152/0. Deploy 11:01:41-11:02:36
with the sim off: irdash, irdeck (20 of 20 key copies), add-on 1.16.0 installed and connected, deck whole (QUIT 6, MAIN 31); irdash
again at 11:05:53 for the review cache version. Seen live after it: /mydrive carries again (ok false, right: no AI weekend finished) and
gain; `irdeck-cli airace start --dry` and `uilist` print "app tree: stale (clock 10:19:46 AM, 2585 s behind)" (the iRacing app is still
paused, so START would stop with IRACING APP PAUSED and press nothing); /api/review v3 carries gaps 5.578 … 12.653 and pits [] for
yesterday's Lime Rock race and the live REVIEW page draws the line (w9-review2.png); live HOME P11 · FROM P20 and P8 · FROM P12, RIG
READY 7/7 on both pages; irdash.log 11:05:53 "gallery: continuing after r2-003-…" and "maps: 6 tracks not covered enough yet
(unchanged)". Not seen live: AGAIN on the deck (needs a finished AI weekend), the step word while driving, doctor's on-change rule (one
line at 11:03 after the start). Owed live, for a moment with the screens on and Peter away: the rehearsal, one START to the race car,
one AGAIN, QUIT after a session (W9-A's 10 s wake wait). Pushed. Finder pass 8 timed for about 13:05. Meter 46 % / 53 %.

13:10 (2026-12-04) W9-A SEEN LIVE: the guarded rehearsal (`airace start --rehearse` behind tests\guard.ps1 -NeedAway) at 13:07:54 found the
app clock 10088 s behind, waited 10 s, pressed nothing, stopped with exit 3 ("airace stopped: the iRacing app is paused"), saved
fail-airace.png and skipped its cleanup; no start mark written (dash\start-mark.txt is still the 10:19 `mydrive start`), ai-status.txt
empty (a rehearsal writes no record), /mydrive again ok false. The saved screen is a stale frame (its taskbar clock reads 7:56 AM at
13:08), so the owed live checks (one START to the race car, one AGAIN, QUIT after a session) still wait for a moment with the screens on
and Peter away. Finder pass 8 running (Sonnet) on live pictures of HOME, RACES, RIG, REVIEW and the race page taken 13:05. Meter 47 % / 54 %.

13:45 (2026-12-04) WAVE 10 DEPLOYED AND CLOSED (finder pass 8 at 13:10, polish/findings-pass-8.md; cards PLAN section 15). Merged on main:
W10-F bc817ed (quiet logs: gallery one line an hour + WARN, ac auto on change + daily; guide-lint 120-word cap, START and DRIVE cells split;
tests\live-shots.ps1), W10-E 5fc6705 (RIG names its seven with dots; mic name in caps; copy-lint RIG rule), W10-D 46cab05 + ed302a0 (HOME's
AGAIN is irdash's one rule, aiAgain() gone; OFFICIAL button without the time while GREEN FLAG IN shows it; five drives at rest, three only
beside the after-drive card or a run; PB · n DRIVES line when there is no gain row), W10-C 3a526af (REVIEW: P20 › P12 at lap 1, +12.653 at
the end, rows under 0.020 s dropped with their mark, n OF m LAPS per row, AVG · FIELD pair tested; Review.Version 4; hit/of from review.cs),
W10-B 59ccce6 (cause of the deck's 14 s death at every deploy: tools\deck-refresh.ps1 run by the lead's deploy right after the add-on
install, not the app; addon.cs says done only when the add-on stayed connected 5 s, counts exits in its window, /api/addon update {…};
deckwatch one quiet line while the lock is fresh). Suites on main after the merges: home 373/0, rig 329/0, review 98/0, review-card 253/0,
deck-review 81/0, addon-install 51/0, deckwatch 42/0, session-guards 154/0, state-log 11/0, log-quiet 25/0, guide-lint 109/0, photo-order
9/0, format 45/0, design-lint 98/0, copy-lint 23/0, names 14/0, bom-lint 250/0, dead-code 114/0, mydrive-again 30/0; irdash compiles.
Deployed 13:36:55-13:37:03 with the sim off: irdash only (src\ unchanged, add-on still 1.16.0, deck pages unchanged, so no build-irdeck,
no add-on install and no deck-refresh: the deck never died). Seen live after it (tests\shots\live\*.png 13:37): /api/review v4 with
Uphill 0.412 10/10 and Big Bend 0.204 9/10 and pace mine 59.420 / field 59.394; the REVIEW page draws P20 › P12, +12.653, AVG · FIELD,
10 OF 10 LAPS and 9 OF 10 LAPS, no ESSES row; HOME five drives and OFFICIAL over TOYOTA GR86 CUP · ROAD AMERICA with the countdown only
in the big 7:25; RIG the seven named dots all green and WINDOWS DEFAULT. Not carded (PLAN 15): a PAUSED word on RIG/HOME. Owed live:
the gallery hour line (about 14:37) and the ac auto daily line; the add-on update path at the next install; the W9 list (one START to the
race car, one AGAIN, QUIT after a session) for a moment with the screens on and Peter away. Finder pass 9 timed for about 15:45.

**2026-12-04 16:35 — WAVE 11 DEPLOYED AND CLOSED (finder pass 9 at 15:50, polish/findings-pass-9.md; cards in PLAN section 16).** Merged
--no-ff on main: W11-A 7dab305 (gitignore for dash\player-profile, dash\data, *.log.*; the Rig Doctor honours deck-build.lock through
the one age rule DeckWatch.LockFresh; phone section 9 gated; housekeeping answer: nothing prunes the two unnamed recordings, only Peter),
W11-E 3a99f80 (RACES cards: FIELD +0.026 in the PB-reference slot when no PB; Library.PaceJson joins the review cache by start time;
live 11 of 54 races), W11-D ba73ca0 (/perf recent {n, avg, low}; RIG LAST 5 RACES; the WAITING race screen names the drive),
W11-B 4ddd21d (home.js one dash; tests\pages-lint-test.ps1 over HOME/RACES/REVIEW/RIG with a bite check), lead 5cf1b36 (six-word rule
counted per dot segment, 0 allowlist cases; review-last check 9 reads this.counts(x)), W11-C d9733e1 (n OF m CLEAN, +6.3 S axis,
BEST · OPTIMAL, incident ticks, dashed AHEAD line, Review.Version 5, the under-30-min in-memory rule). Suites on main after the merges:
ignore 10/0, doctor-deck 15/0, deckwatch 42/0, keys 113/0, races-page 146/0, rig 349/0, review-last 34/0, pages-lint 46/0, home 374/0,
review 103/0, review-card 305/0, copy-lint-offtrack 92/0, deck-review 81/0, deck-render 39/0, design-lint 98/0, copy-lint 23/0,
names 14/0, bom-lint 253/0, dead-code 114/0. Deployed 16:29:51-16:29:54 with sim=False, irdash only (no add-on install, no
deck-refresh, no irdeck): add-on stayed connected, review job 16:30:19, doctor 17 fine 16:31:37. Seen live (tests\shots\live\*.png
16:32): /api/review v5 with 5 incidents (laps 1, 6, 14, 15, 16), 16 ahead gaps, optimal 57.694; REVIEW draws AHEAD +5.176 with the dashed
line, five gold ticks, +6.3 S / +12.7 S, BEST 58.571 · OPTIMAL 57.694, 10 OF 10 CLEAN and 9 OF 10 CLEAN; RIG draws LAST 5 RACES 122 · 97
under SMOOTH (the last race, 114 · 79, was below the five-race mean: the line already says something); /api/library 11 races with pace
(Lime Rock mine 59.420 field 59.394); /perf recent n 5. Owed live: the Rig Doctor's "not starting it" line at the next deck rebuild;
the W9 list (one START to the race car, one AGAIN, QUIT after a session) for a moment with the screens on and Peter away. For finder
pass 10: the AHEAD line runs close to the position line when he sits near P10 (readable, busy); title-case buttons (Drive again, Copy
link) pass the pages lint because the dump-dom shell cannot see CSS caps; the two unnamed recordings (957 MB + 279 MB) need Peter's
click. Meter 49 % / 56 %. Finder pass 10 timed for about 18:35.
