# Findings, pass 11 (2026-12-04 20:05, wave 12 live since 18:57; sim off since 18:29)

Finder: Sonnet, read-only. Evidence: the live pictures `tests/shots/rework/rig-live-w12-1857.png`, `review-live-w12-1857.png`, `home-live-w12-1857.png`, `deck-main.png`; GETs on localhost:8199 (/health, /api/library, /api/rec/races, /api/review); irdash.log 6672-6971, irdeck.log 15205-15250; `deck/layout.json`, `deck-intro/plugin.html`, `dash/www/phone/app.js`, `tests/run-all.ps1`. A throwaway shape fit of the iRacing drawings against the telemetry maps (read-only, run from the scratchpad, nothing written to the repo). Starred (*) means not verified. I did not run any test, key or build.

## 0. Log questions
1. **The 18:23 session was not an AI race.** irdash.log 18:23:09 says `(Mazda MX-5 Cup, Charlotte Motor Speedway, Practice)` and 18:25:47 says `session 1 (Lone Qualify)`. /api/library: two cards, `Practice` 99 s and `Lone Qualify` 192 s, both `isRace false`, `laps 0`, `counted 0`, 100 MB and 197 MB. No race was started, so there is no race to review, and nothing was lost. The pass-11 brief called it an AI race; the log disagrees.
2. **Why 0 laps.** The Roval lap is about 1:39. The practice drive lasted 99 s (18:23:10 to 18:24:49, "left the car"), so no lap finished. In the Lone Qualify the one timed lap `lap 0 1:39.847` was `not counted (pits)` at 18:27:33, right after TOW at 18:27:43 (irdeck.log 15228-15229). Both files read `0 clean laps` (18:29:09, 18:29:45, 18:30:59).
3. **GET OUT at 18:28:57 is fine.** irdeck.log 15230-15232: `waiting for the car to stop (1.1 m/s)`, stopped 0.25 s later (0.4 m/s), `held Esc` at 18:28:59.2. The 2 s is the Esc hold itself: `Log("getout: held Esc")` is written after the hold (`src/irdeck.cs:959`). The sim closed at 18:29:05 (`iRacing disconnected`), 6 s after the press, and every follow-up job ran (review last, field laps, gain, thumbnails). No new error.
4. **The maps null reference (18:23:09 and 18:23:14) is gone since the 18:38:12 deploy.** After it: `gpsmap ... no clean full lap`, then `built map t554-charlotte-2025-roval2025 from 3 telemetry files (99% recorded)` at 18:38:18. `dash/maps/t554-charlotte-2025-roval2025.json` is untracked in git (the only `??`); the other 16 maps in `dash/maps` are tracked (*), so the lead decides whether to commit it.
5. **18:29:25 jargon.** `maps: ... not built (no clean lap in telemetry and no library outline) - next try in 1 min`. "Library outline" is the iRacing drawing, which was available (18:23:09 used it). The line means "no telemetry map yet", and the retry then built it. Reads wrongly for a plain reader; log only.
6. **Doctor frame-rate line contradicts the Doctor's count.** 18:30:07 `doctor: frame rate now: No freezes in your last race (avg 114 fps) ... Smooth. 3 things to look at on the Performance page.` and 18:39:53 `doctor: 17 fine, 0 to look at, 0 to fix`. The "3" is `PerfCheck.AttentionCount()` (`perf.cs:175`, `perf.cs:2146`, tuning items), which the Doctor does not count (`doctor.cs:536` state is `ok` unless there was a freeze). The word "Performance page" is also stale: RIG's button is `PC DETAIL` (rig-live-w12-1857.png, y 686).
7. **Test lines in the live logs, all explained:** 18:43:06 the keys test (`> chat say #autofuel` etc. refused with `no sim session running`); 18:59:59 to 19:48:43 the gallery test (`test timing`, stand-in sim `irdash-test-gal`, `repeat press ignored: galnext`). No WARN, no exception anywhere in irdash.log 6757-6971 or irdeck.log 15215-15250. Both logs are quiet.
8. **irdeck.log cannot say which presses are Peter's.** Presses carry `[key-name]` only for the exe keys (`[get-out]`, `[tow]`), the pit and say keys log as `> pittoggle`, `> chat say`, and the test runs press the same keys (restart-race 30 times in 7 days, 29 of them tests). So "a key he never presses" cannot be read from this log (see finding 8).

## 1. Findings

**1. [wave 12 landed] All six cards are on main and live.**
- W12-A: `NO LAPS` chip in `races.js`; /api/library today: 18 recordings with `laps 0` and not kept, 7.5 GB (was 16 and 7.4 GB). The two newest are the Charlotte sessions above (297 MB).
- W12-B: /api/review answers `"v":6`, `bestRank {rank 10, of 20, fastest 58.085}`, optimal 57.694, `ahead` 16 values. review-live-w12-1857.png shows the strip, `BEST 58.571 · P10 OF 20`, `OPTIMAL 57.694 · FASTEST 58.085`.
- W12-C: pages lint is registered and green per STATUS 19:02.
- W12-D: the 19:01 and 19:44 gallery test logs show one stop per real stand-in sim and the 19:48 run ended with the picture back; no `moved dashboard` line since 18:20.
- W12-E: rig-live shows the UI dot green at 7/7 and `LAST 5` under the FPS columns; home-live shows `1 DRIVE`; `src/irdeck.cs:1366` says `NO RACE · GET IN`.
- W12-F: `map.js:514` says `say('NO MAP')`; `race.js:161` treats times of 12 hours or more as none. (The 18:27 RACE picture was not re-taken after the deploy, so the QUALIFYING head is covered by the test only.)

**2. [rough edge] RIG's big FPS figures are indented 120 px from everything else (rig-live-w12-1857.png).**
- `LAST RACE` at x 80, `114` at x 200, `SMOOTH` at x 80, `PC DETAIL` at x 80. The cause is `rig.css:84`: the figure grid has three columns and the first holds the word `LAST 5` on the second row, so the first row's figures are pushed into columns 2 and 3 to line up under it. It reads as a ragged left edge, and the one place the eye starts (the big 114) is not at the gutter.
- One rule: the figure grid starts at the 80 px gutter. `114` and `79` take columns 1 and 2 under `AVG FPS` and `LOW FPS`; the `LAST 5` row puts `122` and `97` in the same two columns and the word `LAST 5` in column 3, trailing the row, in the same dim tone. No text changes.
- Size S. Files `rig.js` (move the `.l5k` node last), `rig.css` (column order only), `tests/rig-test.ps1` (assert the first figure's x equals `LAST RACE` x, and the `122` x equals the `114` x).

**3. [checked, no change] REVIEW's AHEAD strip is readable.**
- review-live-w12-1857.png: the line (2 px, ink-3, `review.css:92`) wiggles over about 15 px at y 395-413 and ends in `AHEAD +5.176`. It is dim by design and clearly apart from the position line (which is 100 px above). The only limit: the strip has no zero or top label, so the shape cannot be read in seconds; the end figure is the number. With a close car (under 1 s) the line will flatten to the floor. Leave it; judge again on a real race with a close car (owed).
- Cosmetic in the same picture: `· P10 OF 20` and `· FASTEST 58.085` start with a dim mid-dot glued to the number; the dot and the words are small caps beside a big number. It reads. Leave it.

**4. [housekeeping, evidence] REVIEW showing yesterday's Lime Rock at 18:57 is right, and says so.**
- `Review.Last` (`review.cs:139-157`) skips files with no laps (`fl.Laps.Count == 0` continue). Both Charlotte files have none, so the newest file with a lap is the Lime Rock race, and the header reads `LIME ROCK PARK GRAND PRIX TOYOTA GR86 · RACE · YESTERDAY 20:13` (review-live-w12-1857.png y 145). The date is on the card, so he can tell it is old. A new label is not needed.
- HOME after GET OUT: `afterDrive()` (`home.js:330-334`) needs `H.counts(r)`, which is false for a 0-lap drive, so no after-drive card; MY DRIVES shows Lime Rock first (home-live-w12-1857.png). RACES shows the two cards only under ALL and PRACTICE+QUALIFY (`races.js:217`), as `LONE QUALIFY 0 LAPS`; `hlOf` needs `isRace`, so no HIGHLIGHTS chip. The race screen has no recap code. So after GET OUT he saw nothing new on the top screen: correct for a 99 s practice, quiet.
- Should a short AI session simply not be a card? It is not a RACES card already (`isRace false`). It is a file: 0-lap files are the biggest waste (7.5 GB, 18 files, now 2 more a day when he practices). The decision that is still open is the automatic trash for them (asked Peter 19:02, not answered).

**5. [real, test side] `iracing-maps-test` two failures: the drawings are right, the START of two of them differs from iRacing's lap-percent zero.**
- I fitted the drawing to the telemetry map with the test's own maths but allowed a circular shift and a reversal: Virginia North 72.5 m rms as tested, 11.0 m at a shift of 3 of 120 points (2.5 % of the lap); Sebring Club 139.1 m as tested, 6.6 m at a shift of 9 of 120 (7.5 % of a lap). Direction is not reversed in either. Lime Rock 5.6 m with no shift; Charlotte Roval 17.4 m with no shift (the drawing the 18:23 race used is on the telemetry line).
- So the shapes are fine, the telemetry maps are fine, and the drawing starts 2.5 % and 7.5 % of a lap away from where iRacing's `LapDistPct` is zero. Impact: only a track with a drawing and no telemetry map draws a car from `LapDistPct`; there the car dot would sit up to 7.5 % of a lap off (Sebring Club about 280 m). Today both tracks have a telemetry map, so nothing on screen is wrong. 2 of 17 drawings carry the offset, so some of the other ~100 unchecked drawings may, too (*).
- Rule: the test checks the SHAPE at the best start shift (fail above 40 m rms), prints the offset as a `START +2.5 %` info line, and fails only when the offset is above 10 %. The real fix (shift the drawing's point list at load by the offset, from a small table written by the test) waits until a track with a drawing and no telemetry map shows a dot off the line.
- Size S. File `tests/iracing-maps-test.ps1` only.

**6. [real, process] `run-all.ps1` registers 42 of 158 test files, and the last summary is from 11 October.**
- `grep -c "@{ n = " tests/run-all.ps1` is 42; `tests/*-test.ps1` is 158. `tests/run-all.last.txt` is dated Oct 11. Not registered, among others: `rig-test`, `races-page-test`, `race-page-test`, `review-card-test`, `review-last-test`, `keymsg-test`, `deck-layout-test`, `ignore-test`, `doctor-deck-test`, `iracing-maps-test`, `copy-lint-test`, `design-lint-test`, `names-test`, `bom-lint-test`, `dead-code-test`. These are the tests each wave's cards name as "Done". The gallery suite is registered with `-PeterIsAway` and `away = $true` (it covers the static part itself); pages-lint is registered (line 90). `ignore-test` and `doctor-deck-test` are not, and no `-StaticOnly` entry exists (not needed, the full gallery run includes it).
- Rule: add the offline ones (every header with "Offline", "touches nothing" or only `Assert-RigFree`) to the `$all` table; add a check at the top of `run-all.ps1` that prints `registered 42 of 158` and lists the left-out ones with a reason column so a new test cannot be forgotten silently.
- Size S for the twelve named in the shortlist; the rest of the 116 is a later sweep.

**7. [rough edge] Small words on the phone and the add-on (one look).**
- `dash/www/phone/app.js:822` `toast('Not while a session is on.', true)` is a sentence with a full stop; the same file already says `NOT WHILE DRIVING` / `NOT NOW` (line 669 area). Phone CSS uppercases the toast (`app.css:49`), so case is fine, the stop and the sentence are not. Rule: `NOT NOW`.
- `app.js:668` `Open on top screen` (the deepdive refusal) is the one lowercase-sentence refusal: rule `TOP SCREEN ONLY`... or drop it, because the 409 branch already covers "driving". I would not touch the other toasts (`SAVED`, `PAIRED`, `PC NOT FOUND`).
- `deck-intro/plugin.html:1190` `PICK CAR` and `:1218` `PICK A CAR` are two words for one idea; use `PICK CAR`.
- `phone/app.js:16` header still says "MAIN / MORE keys" (the MORE page went in D7). Comment only.
- The phone's key list carries no RACE or PAUSE key that the deck has; fine (the phone is the second remote, not a copy).
- Deck labels on the real MAIN page (deck-main.png): every label is one or two words, all caps, glyph on each; no sentence. `FUEL TO FINISH`, `BEST LAP CAR` and `BACK TO SPOT` are the longest (three words) and each already fits on two lines.
- Size S. Files `phone/app.js`, `plugin.html` (needs the add-on version bump `$ver` and `tools\addon-update.ps1`, so bundle with the next add-on change, not alone).

**8. [candidate, no data to decide] Keys that may never be pressed: THANKS, CLEAR PIT, TIRES, FAST REPAIR, FUEL TO FINISH.**
- Only `[fuel-finish]` was ever logged with its own tag (once, 15 Nov); `> chat say Thanks!`, `> pittoggle` and `> pit clear` show up only at 18:43:06 and the other test times. Peter drives AI races of 4 to 16 laps with no pit stops (`/api/library`, `pits []`). On the evidence he does not use these five keys, but the log is mixed with tests (log question 8), so I will not propose removing any.
- To decide it with data: log a key press from the Stream Deck as `[key-name] pressed` the same way for all 20 exe keys, and tag test runs (the test marker already exists as `IRDECK_DASH`) so a 7-day count by name is a real count. Size S, `src/deckguard.cs` and one line in `src/irdeck.cs` (*); needs an irdeck rebuild, deploy outside a session.

## 2. Candidate list
- **Tests: Cpu() steady-state** is already done: commit 1bad4ae (`tests\gallery-test.ps1:238-243`) takes four 3 s slices and compares the median; the STATUS 19:55 text asked for the smallest of three 10 s. Both are fine; one run on a quiet rig to prove it is owed. No new card.
- **Peter's AI practice drives of 2 to 3 minutes and 0 laps:** with the NO LAPS chip they cost two taps. A recording rule "0 laps, under 5 minutes, no kept clip: straight to the trash with the 14-day undo" would cost him nothing at all; it needs his yes (nothing removes a race by itself). Question for the lead.
- **The `recovered-20261204-013748` file (958 MB, no track, no car)** is still in /api/library. It is the same 'needs Peter's click' as before; if the NO LAPS chip ticks it (laps 0) it goes with the others.
- **Two incident clips for a drive with no lap (61 MB)** are kept under a 0-lap card. Harmless; they go with the card when it is deleted (*).
- **`test-hooks` residue:** none seen in the 18:57-20:00 logs.
- **The perf summary's `Performance page`** (log question 6): change `perf.cs:175` to say `PC DETAIL`, or drop the clause unless there was a freeze. S, irdash rebuild.

## 3. Ripped from other tools (nothing decorative; the data each needs is already there)
- **Garage 61, consistency as one number:** `SPREAD 0.412` (average clean lap minus best clean lap) beside AVG on REVIEW. Data: `/api/review` `laps[]` times and `clean` (`review.cs`). Carried from pass 10; there is room (REVIEW's right column is empty below y 700).
- **iRacing results page, gap to the fastest:** next to `FASTEST 58.085` show `+0.486` (his best minus the field's best), in the same dim tone. Data: `race.bestRank.fastest` and `session.best.time` already in /api/review. One short string in `review.js`.
- **Crew Chief and iOverlay, incident cost:** `INCIDENTS COST 4.2 S` from the sidecar already read in `debrief.cs:778-791` plus `laps[]`. M; carried from pass 10.

## 4. Wave 13 shortlist (finder's order: mistakes avoided, then Peter's minutes saved)
1. **Register the offline tests in `run-all` and print the gap (finding 6).** S. Files `tests/run-all.ps1` only. Rule: add `rig`, `races-page`, `race-page`, `review-card`, `review-last`, `keymsg`, `deck-layout`, `ignore`, `doctor-deck`, `iracing-maps`, `copy-lint`, `design-lint` (each `away = $false`; the builder reads each header and leaves out any that starts the sim or clicks) and one top line `registered N of M test files` plus the list of unregistered names to `tests\run-all.last.txt`. Test: `run-all.ps1 -SelfTest` still passes and a fixture test file name not in the table is listed.
2. **RIG: figures flush left, `LAST 5` trails (finding 2).** S. Files `dash/www/app/pages/rig.js`, `rig.css`, `tests/rig-test.ps1`. Rule: grid column 1 and 2 hold the figures, the word is in column 3 of the second row, dim. Test: `114` x equals `LAST RACE` x and `122` x equals `114` x; the picture `rig-last5.png` re-taken (offline, through the pretend irdash).
3. **`iracing-maps-test`: shape at the best start shift, print the offset (finding 5).** S. File `tests/iracing-maps-test.ps1`. Rule: 120-point downsample, try all 120 circular shifts and one reversal, fail above 40 m rms at the best shift, print `START +x.x %`, fail above 10 %. Test: the run itself must give 17 ok with Virginia North `START +2.5 %` and Sebring Club `START +7.5 %` as info, and a fixture with a reversed drawing must fail (bite).
4. **Plain words: the Doctor's frame-rate sentence and the phone toast (log question 6, finding 7).** S. Files `dash/src/perf.cs` (line 175: `" N to look at on PC DETAIL."` only when `look > 0 && froze`, else nothing), `dash/www/phone/app.js` (`'Not while a session is on.'` becomes `'NOT NOW'`), `tests/perf-verdict-test.ps1`, `tests/phone-test.ps1`. Test: perf-verdict asserts no `Performance page` in `Summary()` and no clause without a freeze; phone-test asserts no toast text ends in a full stop. irdash needs `build.ps1`; deploy after the session, not now.

## 5. Owed live (nothing to build)
- A real race with a close car ahead, to judge the AHEAD strip (finding 3), and one AI race through to the end for the QUALIFYING head and NO MAP words on the RACE screen (W12-F, tested but not seen live).
- The gallery suite once more on a quiet rig, to see the median-of-four CPU checks pass (STATUS 19:55).
- The Rig Doctor `not starting it` line at the next deck rebuild; the W9 list (one START to the race car, one AGAIN, QUIT after a session) with the screens on and Peter away.

## 6. Questions only the lead or Peter can answer
- Peter: may a recording with 0 laps, under 5 minutes and no kept clip go to the trash by itself (the 14-day undo stays)? It is 18 files and 7.5 GB today.
- Lead: commit `dash/maps/t554-charlotte-2025-roval2025.json`? The other telemetry maps are tracked (*).
