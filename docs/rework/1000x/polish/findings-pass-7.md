# Findings, pass 7 (2026-12-04 09:55, everything deployed through wave 8 at 07:44; sim off since 22:54 on 12-03)

Evidence: live pictures `p7-review.png` and `p7-phone.png` (09:50, taken from the live server by the finder, in tests/shots). The scratchpad `live-review.png` was the old 12-03 19:16 review (live-shots.ps1 only shoots home, races and rig), so it was ignored. Fresh pictures also used: `live-home.png`, `live-races.png` and `live-rig.png` (09:47 live), tests/shots/rework `airace-practice-on.png`, `airace-to-the-race.png`, `deck-main.png` and `deck-quit.png` (07:30-07:32), `race-gap-trend.png`, and `race-v3-sheet-1.png` (07:33-07:36). There is no pv-*.png anywhere.
Logs: irdeck.log 14987-15107 and irdash.log 6417-6551. Starred (*) claims the finder could not verify. (Written by the finder agent, Sonnet; saved by the lead. Section 0 is the lead's own live finding, made at the same time.)

## 0. Lead's live finding (09:50-09:58): the iRacing app's accessibility tree is frozen, so START stops at Single Race
- `irdeck-cli airace start --rehearse` behind tests\guard.ps1 (Peter away, PC unlocked) at 09:50:26 and 09:53:23: "Single Race choices did not appear" after 15.5 s, exit 3. The screen irdeck saved (fail-airace.png, kept as docs/research/a1-0950-summary.png) shows the Summary wide open: Toyota GR86, Road America - Full Course, Back, Race.
- A read-only UI Automation watcher polling the iRacing window every second from 09:53:16 to 09:54:06 saw the same 1094 elements the whole time and never a Summary, Back or Race element.
- The page clock inside the tree read "9:53:23 AM" at 09:55:28 and 09:55:33: the tree last updated at the second the rehearsal began and never since. The same shape at 03:31 (chooser not seen) and 03:33 (chooser seen in 185 ms, then the Summary after Last Settings not seen in 10 s).
- 10:01: the whole app is paused, not just its accessibility: its page renderer (pid 18316, 655 MB) used 0 CPU in 5 s, and the primary screen read at 09:50:43 (irdeck), 09:52:01 and 10:01:08 (CopyFromScreen) is pixel-identical, including a "Reconnected to network!" toast that never went away. iRacing UI 8.17.0 is Electron 43.1.0 (Chromium 142). An MSAA request, UIA event subscriptions and a foreground call changed nothing. So irdeck pressed Single Race into a paused app twice (the invoke may even fire when the app resumes), recorded UI CHANGED, and left its Summary (GR86 at Road America, Back / Race) open on the screen; the same shape explains 03:31. Card: before any press in the iRacing app, irdeck must see a live tree (the app clock in the tree within a few seconds of the wall clock), wait a little for it, and otherwise stop with a plain word (IRACING APP PAUSED), never UI CHANGED, never a press. The lead.s live checks wait for a moment with the screens on and Peter away.

## 1. Did wave 8 land? (against pass 6 section 2)

1 **An AI weekend takes three presses.** Yes in code and tests, not run live.
- `src/testdrive.cs:1030-1032` chains `AiToTheRace` (`:1139`) after the practice car, unless PRACTICE FIRST is on.
- `src/deckrules.cs:164` `ChainPlan`; `:190` `ChainHopWords` gives "SKIPPING 1/2". The names-lint rename from TO THE RACE is in place.
- `src/irdeck.cs:1574-1592` puts the hop word on the key line.
- `airace chain --fake "1:practice,2:qualify,3:race" 1` answers "2 skips, then the race car, SKIPPING 1/2, 2/2, joining, done". `mydrive/state.ini` was not touched.
- Tests: airace 76/0, deck-behaviour 180/0. Picture: `airace-to-the-race.png` (START and AI RACE grey, "SKIPPING" under them).
- HOME follows a run it did not start: yes. `home.js:437-441` draws the busy word from `mydrive.run` with no `H.run`, and `RUN_STEPS` and `STEP_MS` are at `:125-126`. Test: home 345/0.
- Caveat: `home.js:439` drops the busy word when `driving` is true. That could blank HOME during the two skips (item 4 below).

2 **No Paddock-started race since 12-03, A1 unproven.** Still no. Neither log has an `airace start` since 12-03 apart from the lead's 09:50 and 09:53 rehearsals (section 0). The first real START is still owed.

3 **Damage "not found" six of six.**
- Partly: the code is yes, the proof is not.
- `src/testdrive.cs:1964-1981` finds the switch by id, checkbox or label, logs its candidates once, and logs "not found / not read / could NOT be set".
- `:1647-1653` says DAMAGE ? once and writes `damageSeen=?`.
- `plugin.html:943-944` draws "OFF ?". /mydrive carries `damageSeen:""` (live).
- No real start has run since, so "does the switch now get found" is unknown.

4 **Phone names the race by the raw id.** Yes. `phone/app.js:602` reads `m.track` first and drops a repeated config. `p7-phone.png` reads RACE / LIME ROCK PARK · GRAND PRIX. RESULT is one card (P11 ▲9 8x), the CLASS row is gone, and times are 3-decimal. Test: phone 273/0.

5 **Tests run against the live irdash.** No (noted, not carded). Down from 23 hook runs to 2 (07:16:45 and 07:38:34), each stopping and restarting the real gallery. See item 7 below.

6 **Half of irdeck.log is state.** Yes. `src/irdeck.cs:2518` keeps `irdeck-state.last`; `deckstate.cs:23` logs only on change. Lines 14987-15107 hold 0 state pairs, against about 50% in pass 6. Tests: state-log 11/0 and deckstate-line 21/0.

7 **Guide stale.** Yes, with one new nit.
- Line 250 reads "LAP 12 · 22:10 · ~14 TO GO" and guide-lint holds it (116/0).
- Line 78 is the PRACTICE row, 81 is the START row (SKIPPING), and 197 is the AGAIN text. The lead's notes call it 196; it is now 197.
- The nit: the START cell (line 81) is 311 words in one table cell, and line 197 is 213 words. That is not "short, plain" for Peter.

8 **Small ones.**
- `(7,0)` is blank by decision.
- `%TEMP%\ird` is moved.
- Fixture naming: `race-out-me` is still the retired picture.
- recaudio length is still unobserved live.

**W8 cards**
- W8-D: yes in code (items 1 and 3). The PRACTICE key is at `plugin.html:946-948`, wired to `mdpractice` (`dash/src/mydrive.cs:26,121`). In `airace-practice-on.png` it reads PRACTICE / FIRST in white; off reads PRACTICE / OFF.
- W8-P: yes.
  - The phone title is fixed (item 4 above).
  - The gap-trend triangles are at `race.js:32` (TREND_MIN 0.05) and `:403-406`. In `race-gap-trend.png` the triangles are small green and red marks after the gap. They are visible, and nothing is drawn under 0.05 s.
  - The AI race line (`aiLine`, home.js:495) is in. Not seen live, because there is no AI weekend finished.
- W8-O: yes (items 6 and 7).
- W8-E: yes in code. `home.js:115-121` `aiAgain`. `irdeck-cli airace again --dry` answers "no AI race finished yet - nothing to repeat". Unproven live.

## 2. What is still wrong (ranked by what Peter feels first; section 0 outranks all of these)

**1. AGAIN exists only on HOME's gold button. The deck has no key for it** (S-M, lead decides). *
- Guide line 197 says HOME's button is "the same thing the deck's DRIVE key does", but that is no longer true.
- DRIVE on the deck is `drivepick.cs`, which starts a Test Drive and never calls `airace again`.
- grep for "again" in `deck-intro/plugin.html` finds nothing for airace.
- Peter's rule is one press on the deck.
- *The lead knows whether the top screen is pressable. If it is not, AGAIN is unreachable for him except through the phone.*
- The deck's AI RACE START repeats the same race too, but through the whole wizard, which is slower and less safe than Last Settings.
- Fix direction: when `mydrive.ai` qualifies (home.js `aiAgain`), the AI RACE key on MAIN shows AGAIN and its press runs `airace again`. Otherwise add AGAIN to `drivepick.cs`.

**2. The gallery starts at picture 1 after every irdash start** (S).
- The same Porsche (`r2-001`), then `r2-002`, `r2-003` and `r2-004`, is logged at 00:03, 00:58, 04:05 and 07:44 today.
- `gallery.cs` saves no position (the `Save(...)` calls only write on/off and mode).
- A full cycle is 118 pictures x 120 s = 3.9 h, so after every deploy or restart he sees the same first few pictures.
- Fix: keep the index in `irdash.ini` (or start at a random offset) and continue from there. `galorder.cs` is already list-ordered, newest first.

**3. A stale failure word sits in `mydrive/ai-status.txt`: "UI CHANGED" since 03:33.**
- Who shows it: only the deck, and only while `phase==="failed"` (`plugin.html:738-756`, `failSig` and `aiFailWord`).
- HOME, the phone and AI RACE do not read `aiStatus`. The grep of `dash/www` and `plugin.html` finds only `NO CHOICE` and the failure path.
- Right now `phase` is "" and `run.phase` is "done" (at 03:33), so Peter sees nothing. A 6-hour-old failure is not on view.
- The latent problem: the file is cleared only by a pick (`mydrive.cs:310,328,347,361,373,401`, `irdeck.cs:687`). It is not cleared when START begins or on `done`, so `/mydrive.aiStatus` stays "UI CHANGED" for days.
- Any later failure that carries no code reuses the old one inside `failSig`. The word falls back to `msg`, so it is harmless today.
- Fix: `MdClearAiStatus()` at the start of `airace start` and `again`, and on `AiDone`. Add one test.

**4. Silent end of a chain, and HOME may blank mid-chain** (S; second half *).
- `testdrive.cs` `AiToTheRace`: plan `none` or `far` calls `AiDone` and logs only. START goes gold with no word although he is in practice. J1 says never silent: phase `failed` "No race in this event" in amber.
- `home.js:439` hides the busy word while `driving` is true, and he is in the practice car during the skips.
- *Live check: what the top screen and HOME show during the two skip hops. The key line should say SKIPPING 1/2.*

**5. "▲9" is an artefact on AI races** (S).
- START skips qualifying, so he starts last every time (P20 in `p7-review.png`; P12 of 12 in all nine restarts on 12-03).
- Yet HOME's MY DRIVES shows P11 /20 ▲9, RACES shows ▲9, and REVIEW shows ▲9.
- The green "gained" number is mostly the grid, not driving. For official races the grid is real.
- Fix: for an AI weekend started from the back, drop the triangle (or show the start as "FROM P20"). The field log has the real grid.

**6. "Most to gain" never reaches Peter's screens** (S). See idea 2 below.
- `gain.cs:7` says the deck's RACE SETUP screen draws it, but that screen is gone.
- The only reader is `phone/app.js:544`. grep finds nothing in `dash/www/app` or `plugin.html`.
- The current answer, Porsche 911 Cup at Road America, 0.848 s, is a car he is not driving now.

**7. Tests on the live hook, residue** (S, lead).
- irdash.log 07:16:45 and 07:38:34: hook on, "gallery: stopped / showing 118", the black box recorded, and the phones listed and forgotten again. Each costs two gallery restarts, and per item 2 each restarts at picture 1.
- irdeck.log 06:26, 06:38 and 07:04 hold test runs of the real key exes: getout, tow, chat say #autofuel, pittoggle, `key --sim ctrl+c`, skip, go. All were refused because the sim was off.
- They rely on `Assert-RigFree`. The foreground guard ("refused: foreground app is iRacingUI") is the second line.
- Fix: gallery index kept across restarts (item 2) removes most of the cost.

**8. PRACTICE OFF looks dimmer than RANGE OFF.** Confirmed in `airace-to-the-race.png`, then dismissed.
- Switch keys use the `off` style: dark face with an edge line (`keyart.js:215`). DAMAGE OFF looks the same.
- RANGE is a stepper, so it is lighter. This is one consistent switch language, so no change.
- Only worry: PRACTICE OFF looks like an empty key. Leave it.

**9. Small and consistent-copy items** (S each).
- RIG page title "RIG READY" has no "7/7" (HOME has it, `live-rig.png`, `live-home.png`).
- "Windows DEFAULT" on the mic row is mixed case.
- HOME's hero rows "Toyota GR86 Cup / Road America" and "Lime Rock · YESTERDAY 20:13" mix proper case with caps. These are proper names, so low value.
- REVIEW and race times are 3-decimal everywhere looked: `p7-review.png` +0.412, `race-gap-trend.png`, the phone.
- Phone-test section 9 flaky: not examined *.

**10. Down states are in good shape.** The deck says RESTARTING for 30 s and then OFFLINE (`plugin.html:103`). The top screen says "OFFLINE · PRESS HOME" after 30 s (`shell.js:41,466`). The CrewChief and iRacing-UI-off wording was not walked *.

**11. Startup.** There is no boot in the logs since 12-03, so a logon-to-first-screen time cannot be measured. From 07:44 on a restart: irdash up in 1 s, gallery at 07:44:06, maps 07:44:07, phone LAN listener only at 07:44:35 (30 s later) *.

## 3. Ideas ripped from the best tools

1. **Gap lap by lap in REVIEW: part of the data already exists. The "waits for per-lap gaps" claim is wrong** (S for the leader line, M for "ahead").
   - Tool: broadcast timing graphics (gap to leader and gap to car ahead per lap) and RaceLab.
   - `debrief.cs:229-236` emits `positionByLap[].gapToLeader` (and `position`, `pitStop`, `pass`) for every lap. Nothing in `dash/www` draws it. grep for `gapToLeader` finds only `debrief.cs`. `review.js:330-360` draws only the position polyline.
   - Draw a second faint line under POSITION, in seconds, with a pit lap marked (`pitStop`).
   - Missing: gap to the car AHEAD per lap. `field.cs` logs every car's line crossings at 10 Hz (header lines 1-20), so it can be computed from `RfData`. It is not emitted yet. Without it, "gap to P1" per lap is possible today.
   - Judgement: numbers only, no press, substance.
2. **TO FIND for the combo on HOME's gold button** (S). Tool: Garage 61 "optimal lap" and iRacing's ideal lap.
   - The numbers exist: `gain.cs` (PB, optimal, gap per combo, 752 files in 2.9 s) and the live /mydrive `gain` (PB 128.346, OPTIMAL 127.498, 0.848).
   - Put `PB 58.571 · OPT 58.2xx · FIND 0.3xx` as one grey line under the hero button, for the pick (GR86 Road America), not the global best (a Porsche he is not in). The phone already has a Stats row at `phone/app.js:544`.
   - Numbers only.
3. **A pit-stop line on the race screen** (M). Tool: F1 TV timing.
   - `pitloss.cs` already computes the rejoin position ("cars within the stop's loss behind him", `racelive.cs:14`). Show "IN PIT -> P9" on the race header only when a pit call is open. `race-r7-pitcall.png` shows it exists. What is already drawn was not verified *.
4. **A first-lap marker** (M). Tool: Crew Chief.
   - The chain makes him start from the back every time. Show positions-up on lap 1 as a number, as Crew Chief calls it. It needs the field log's lap-1 positions, which `positionByLap` has.

## 4. Journeys from the logs

- Nothing new from Peter since pass 6. Both logs hold only agents' state checks, the 07:44 deploy, tests, and background jobs.
- **Noisy or odd things the software did by itself:**
  - Doctor: one line every 30 min, "17 fine, 0 to look at, 0 to fix" (06:10, 06:40, 07:10, 07:40, 07:45, 07:49, 08:19, 08:49, 09:19). About 48 lines a day of nothing. Log on change plus one per day.
  - Maps at start: 6 "not enough track covered yet" lines at each of 4 starts today (07:44:06 and others). They are the same six tracks and never change. Log once per coverage change.
  - Gallery: only the first four pictures are logged (`logged++ < 4`), so it looks as if it stopped after 07:50 but did not. Fine.
  - ac auto: "6 looks" an hour, 3.6 s wall and 1.2 s CPU each. But 08:45:15 says "30 looks" with no 08:07 line before it (07:07 to 08:45). It is not a bug, but it is odd *.
  - 07:44:18-07:44:40: the deck dies twice. First gone 2 s, back, then gone again at 07:44:24 and back at 07:44:40. About 22 s of dead deck during an add-on update *.
  - `gain` ran at 07:47: 11 combos in 2.9 s. Fine.
- No error lines since the deploy.

## 5. Lead's live checks owed

A1's `airace start --rehearse` (ran twice, stopped by section 0), one real START to the race car (timed; also read the damage switch lines, item 3), one AGAIN, and the top screen and HOME during the two skip hops (item 4).
