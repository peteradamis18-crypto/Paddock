# Findings, pass 6 (2026-12-04 06:30, everything deployed through wave 7; sim off since 22:54 on 12-03)

Evidence: live pictures 06:19 (live-home/-races/-rig; the scratchpad's live-review.png is the 12-03 19:16 one, so I took p6-review.png
and p6-phone.png 06:23 from the live server), fixture pictures pv-green/timed/out-me/tow-me 06:22 (no fixture "retired": out-me is the
retired one), tests/shots/rework deck pictures 04:40, irdeck.log 13600-14987 (03:34-06:23), irdash.log 5205-6417 (12-03 21:22 to 06:10).
Peter did not touch the rig: irdeck.log holds only agents' "state" lines and the 03:34 UI walk; irdash.log is tests and the 22:40
and 22:52 runs. S = under an hour, M = an evening. (Written by the finder agent; saved by the lead, who checked the starred claims.)

## 1. Did pass 5 land? (numbered against pass 5's section 2)
1 no: no `airace` or `mydrive` start in either log since 12-03 (last real start 22:51:54 DRIVE, 55.4 s to the car); A1's rehearsal waits.
2 yes in code and tests: irdeck.cs:1345 RESTARTING at once, :900 CAR STOPPING, :1392 GETTING IN, keymsg.cs:49-51,115; not run live since.
3 yes in code: deckrules.cs:15 SecondNextMs 15000; irdeck.cs:1449 re-reads SessionNum right before the second click. Not run live.
4 yes: d7-screens-colours.png has NEXT DRIVER, DRIVE, PLAY gold, GET OUT red on MY DRIVE and FRIENDS, SAVE, ALL OFF, RESET CAR grey.
5 yes: no "keepers alone are over the budget" line since 21:22 (it was 125 on 12-03); vault.cs:1072 logs a fruitless run once.
6 yes: shell.js:241-281 one timer, 30 min or T-10, held while Race.on or a guest (shell-idle-home.png); live HOME is up at 06:19.
7 mostly: phone is on design tokens, caps, 24 px times, LAST SESSION = Review.Last (p6-phone.png says Lime Rock 20:13 P11); but its
  race title is the raw id LIMEROCK 2019 GP · GRAND PRIX (item 4 below).
8 yes: pv-green S1 -0.087 S2 -0.021, S3 38.340 and S4 23.723 in grey with nothing under them; pv-timed the same.
9 yes: pv-out-me hero RETIRED · LAP 23, no DC chip on his row, left relative and map keep rows 3-9 numbered.
10 yes: deck-review-race.png draws SHOW TURN 1 +0.624 under TURN 1 +0.624 (same number).
11 yes: LAP 12 · 22:10 · ~14 TO GO (pv-timed); the fuel pair keeps LAPS 18.2 / 14.
12 mostly: THANKS is on MAIN (7,2) and LOCK on QUIT (deck-main.png, deck-quit.png); AC auto 6 lines in 7 h (was 598); taskbar lines 0;
  HOME hero and button 24 MIN both; grid relative shows QUAL (race.js:396). Not seen live: the doubled sound length (recaudio) - last
  logged "155.5 s captured in 77.8 s" at 22:54, before the fix; MAIN (7,0) is still a blank key.
Also landed and seen: DECK RESTARTING banner (shell-deck-restarting.png), watchdog lines (irdash.log 04:05), OFFICIAL in HOME's form.

## 2. What is still wrong (ranked by what Peter feels first)
**1. An AI weekend still takes three presses and HOME is blind to it** (M, builder + lead live): START ends in practice (testdrive.cs
987-1000: loaded, CmdGo, "done"); the race is a second key (RACE/SKIP, irdeck.cs:1560 CmdRaceNowBody) and a second wait; 12-03 20:36 shows
the cost (58 s and a second press). HOME's gold button only follows a DRIVE it pressed itself: home.js:474 follow() returns at once with
no H.run, and pick() (home.js:411-420) has no phase at all, so START from the deck shows nothing on HOME although USER-GUIDE:80 says
it follows. Fix: Idea D below (chain RACE NOW into START) and make HOME read mydrive.phase without H.run (a phase newer than its
STEP_MS wait).
**2. No Paddock-started race has been seen since 12-03 20:04, and A1 is unproven** (M, lead live): the 04:10 walk stopped at the chooser
with the display off (STATUS 04:10). Until `airace start --rehearse` passes with the display on, every other AI claim is code only.
Fix: the lead's ten-minute rehearsal, then one real HOME -> AI RACE -> START -> car with the log kept in docs/tasks/log.
**3. "Damage off" is never confirmed** (M): "tdsetup: car damage switch not found" on every real start in the log, 6 of 6 since 11-15
(22:40:02 asked ON, 22:51:56 asked OFF, both "not found"). testdrive.cs:1668-1677 finds `toggle-switch*` and reads its green; null
means nothing was set and START goes on. For FRIENDS and kids the guide promises damage off (USER-GUIDE:166). Fix: log the switch's
element names when null, find it by its label, and if it cannot be read say DAMAGE ? in the key message once; the deck's DAMAGE key
must not show a state that was not set (mydrive state.ini damage=off is what Paddock believes).
**4. The phone names the race by iRacing's raw id** (S): p6-phone.png "LIMEROCK 2019 GP · GRAND PRIX", the review page says LIME ROCK PARK ·
GRAND PRIX. Cause: phone/app.js:601 `m.trackName || m.track` takes the internal name first, and the config repeats words. Fix:
`m.track || m.trackName`, drop the config when the track already contains it; also CLASS P11 repeats RESULT P11 (app.js:604+), one row.
**5. Tests run against the live irdash and leave traces** (M, lead): irdash.log has 23 "test hook: pretending a session" and 38 "phone:
forgot" lines since 21:22 (05:05-05:09 the last), each stopping and restarting the real gallery (30 "gallery: showing" lines) and starting the
recorder with a test picture (23); a real session at that moment would be refused, but the real phones list is touched. Cause: suites
point at :8199 instead of pretend-irdash. Fix: list the suites that do and move them to the pretend server (tests\tools).
**6. Half of irdeck.log is "state"** (S): 690 of 1387 lines since 13600 are `> state` + `state:` (345 pairs, 53-124 an hour), same as
pass 5's 67 %. Fix: `state` logs only when the facts change (irdeck.cs state command), and `uilist` dumps go to their own file.
**7. USER-GUIDE is stale on two claims** (S): line 250 says "Lap 12 · 9:58 left" (now LAP 12 · 22:10 · ~14 TO GO); line 80 says HOME's
button follows START (item 1). Fix with the cards; guide-lint should grep the timed header words.
**8. Small** (S each): MAIN (7,0) blank (a key for nothing: PHOTO or leave the grid whole); `%TEMP%\ird` shared build folder (done 06:40,
B1 ab229ed); no `race-retired` fixture (the picture name in docs says retired, the file is race-out-me); recaudio length unobserved live.

## 3. Ideas
**D. START does the whole AI weekend** (M; builder card "W8-D", lead verifies live after A1).
What the key does: AI RACE screen START (also irdash's `ailevel start`, `--key ai-race airace start`, dash/src/ailevel.cs:115) runs today's
path (launch, update window, Summary Race, sim up, CmdGo into practice, testdrive.cs:987-1000) and then, where it now writes `done`,
chains the proven RACE key body: `MdPhase("skipping","To the race"); Say("wait","To the race"); rn = CmdRaceNowBody();`. Qualifying is
skipped by the same CmdSkip (deckrules.cs SecondNextMs 15 s, only if SessionNum has not moved, irdeck.cs:1449), up to RaceHopsMax 3 hops,
then CmdRaceNowBody's own CmdGo puts him in the race car; `done` only then. The car sits stopped in the pits so WaitCarStopped passes;
chaining after CmdGo (not before) keeps to the one path that has run live (the RACE key). Cost: about 45 s load + 4 s in + 2 skips of
15-25 s + 3 s = under two minutes, one press, and no second wait. Qualifying skipped means he starts last of the field (P12 of 12 in all
nine restarts on 12-03): accepted, AI Level adapts; stated here so nobody is surprised.
One setting, not a question: `PRACTICE FIRST` off by default, a key on the AI RACE screen at (4,3) (`PRACTICE` / `OFF`, white when on,
dark when off, the screen's usual switch look; mydrive state.ini `practice=1`). On = START stops in practice as today and RACE or SKIP
continue. Nothing else is asked.
What each screen shows: deck START key and MAIN's AI RACE key carry the phase word under the icon (OPENING, LOADING, TO THE RACE, IN THE
CAR) in grey and go back to gold when done; the top screen's key line says `Starting AI race · GR86 · Lime Rock`, `AI race loading`, `To
the race` (kept up, `TO THE RACE 1/2` and `2/2` per skip), `In the car` (irdeck Say, keymsg.cs table gets the two new rows); HOME's gold
button shows the busy word in grey (OPENING IRACING, LOADING, TO THE RACE, IN THE CAR; STEP and STEP_MS in home.js:98-99 gain
`skipping: 120000`) for any mydrive.phase set within its step time, with or without H.run (item 1).
Failures and what he sees: (a) a skip refused or the bar not found: `MdPhase("failed","In practice, not at the race")`, no beep,
START reads FAILED · PRACTICE, HOME's button says DRIVE (he is in a session) and the RACE key on MAIN is the one finishing it; (b) the
race session is up but he is not in the car: the existing "Loaded, but not in the car yet" (:996), HOME DRIVE; (c) he presses GET OUT or
QUIT mid-chain: each hop re-reads Snap(); `!Live` ends the chain quietly (irdeck.cs:1559 already does) and phase becomes `done` with no
word; (d) the sim dies or never loads: the existing UI CHANGED / "session did not load" stop; (e) a repeat START press: the named lock
`irdeck-racenow`/airace refuses it and deckguard drops it (rule 6); (f) iRacing's small update: unchanged (accepted, up to 4 min).
Tests: tests/airace-test.ps1 `--fake "1:practice,2:qualify,3:race" 1` returns the chain plan (hops 2, then go) and with `practice=1` no
chain; deck-behaviour fake cases for 0, 1, 3 hops and "event over"; keymsg rows; home-test (a deck-started run with no H.run draws the
busy word, a phase older than its step time does not, failed draws the red step); deck-airace-test (the (4,3) key face and state);
guide-lint on lines 30, 42, 80; bom-lint; live acceptance by the lead: one START to the race car, timed, log kept.

**E. AGAIN · LIME ROCK after a quit** (M; builder card "W8-E", after D).
Record: when an AI weekend reaches `done` irdeck writes `lastAiCar`, `lastAiTrack`, `lastAiLayout`, `lastAiAt` to mydrive/state.ini
(mydrive.cs:94-97 MdUpdate); the state push adds an optional `mydrive.ai {car, track, layout, at}`.
HOME: no session, no official race inside ten minutes, and the newest drive is that AI weekend (lastAiAt after lastAt, under 12 h): the
gold button reads `AGAIN · LIME ROCK` (home.js pick() gets a mode `aiagain`, label 'Again' + DOT + trackShort, no sub line; Fmt names).
One press sends `/api/do?c=airace&a=again` (rigstate.cs:233 allows it like `ailevel start`).
irdeck `airace again`: needs the iRacing app (opens it first like START), no session; says `Again · Lime Rock`, MdPhase setup; presses
Single Race, then the chooser's Last Settings, which is exactly AiFinish's rescue branch (testdrive.cs:1015-1075): add one argument that
starts `quietSince` eight seconds in the past so the rescue fires at once, then AiFinish checks the Summary names lastAiCar and
lastAiTrack (AiSummaryShows), presses Race, and the D chain runs to the race car. No wizard, no AI level re-apply (iRacing keeps them).
Failures: no record -> the button never shows (DRIVE as today); the Summary names another race, or no Last Settings -> `AiStop` words
(SUMMARY) and HOME shows the red `Failed · SUMMARY` with the gold button back to START, which runs the full wizard path; iRacing update
-> as START. Press during a session: the button is DRIVE then, not AGAIN.
Tests: airace-test fake (record written on done; none on a rehearsal or a failure), home-test (AGAIN shows only under those conditions,
its label and its call, back to DRIVE after 12 h, failed -> START), statebuilder optional field test, guide-lint line 196 and 80.

**%TEMP%\ird, exactly** (done 06:40 as B1, ab229ed; kept for the record): build-irdeck.ps1:38, tests/airace-test.ps1:6,
deck-behaviour-test.ps1:241, deck-screens-test.ps1:180-181 and 293-296 (also `\ird\sound\state.json`, a state file irdeck writes next to
itself), deckguard-test.ps1:78, deckpower-test.ps1:32-33 (and a path check at :160); docs: OPERATIONS.md:32 and 48, SPEC-next.md:33.

**Three things the best tools have that Paddock lacks** (substance only):
1. Gap trend on the relative (F1 timing, RaceLabs) (S): a small triangle after the gap to the car ahead and behind, closing or
   opening against the last lap (race.js relative rows near :380, the board already has each car's gap per lap). He sees at a glance
   who is catching him without reading two numbers; nothing new on screen when nothing changes.
2. The settings of the race he is about to start (iRacing's session screen) (S-M): HOME and the AI RACE screen show one line,
   `GR86 · LIME ROCK · LOW · 12 CARS · 15 LAPS`, from the pick and the saved AI level (ai\level.json), so he checks it without opening the
   iRacing app; the deck START key stays the only button. Places: home.js hero sub line when the pick is an AI weekend; deck AI RACE title key.
3. Gap to the car ahead, lap by lap, in REVIEW's race page (broadcast "gap to leader" chart, RaceLabs) (M): a second line under POSITION
   BY LAP in review.js (the chart already draws position by lap), gap seconds on the lap line, labelled by number only; it shows where
   the race was won or lost besides the position. Needs per-lap gaps from the telemetry file (CarIdxF2Time at the line).

## 4. Journeys from the logs (12-03 21:22 to 12-04 06:23)
- No journey of Peter's: the last real ones are 22:40 (a 14 s Test Drive, `timing: start_to_car 43.3 s`) and 22:51:54 DRIVE ->
  Test Drive Road America -> in the car 55.4 s (sim to session 39.7 s, session to car 4.3 s; one `spotter` press, a RESTART at 22:53:11
  back in the car in the pits in 4.2 s); the session ended 22:54 (4 min), laps read by the vault at 22:55 with "0 clean laps".
- 22:52 and 22:40: "tdsetup: car damage switch not found" (item 3). 22:54: sound "155.5 s captured in 77.8 s" (fixed 04:05, unseen).
- 04:05 deploy: Stream Deck gone and back in 16 s, add-on 1.14.0 running, doctor 17 fine at 04:07, 05:10, 05:40, 06:10 (one line each).
- Noise now: irdeck.log state lines 50 %; 224 "Button View" and 130 other UI-walk lines at 03:34 (the lead's walk, a one-off);
  irdash.log: delta-bar focus check 36, gallery showing 30, doctor 27 (a line per half hour is fine), test hook 23, black box 20.
- Errors seen once: Doctor closed a launcher error (irdashies updating, handled); recorder "could not probe segment" (a test folder);
  "SAVE refused - the saved video would pass N GB" and "the recording is BLACK" (both test cases); none from a real drive.
