# Findings, pass 9 (2026-12-04 15:50, wave 10 live since 13:37; sim off)

Finder: Sonnet, read-only. Evidence: the five live pictures in `tests/shots/live/` (15:39), GETs on localhost:8199 (/health, /api/review, /mydrive, /api/addon, /api/rec/races, /perf/summary, /perf/status), the last 150 lines of both logs, and the page sources. Starred (*) means not verified. Pictures are cited as name plus place.

## 0. Log questions
1. **Gallery hour line works.** irdash.log has `14:37:05 gallery: 31 pictures in the last hour, now 11-porsche-bmw-petit-le-mans.jpg` and `15:39:05 ... 31 pictures ... r2-023-...`. 31 an hour is right for 120 s a picture, and there is no WARN.
2. **ac auto is right.** `14:38:17 ac auto: 30 looks with no change in the last hour (...)` and no line at 15:38. The earlier lines at 08:45, 09:45, 10:45, 12:07 and 13:07 were the old hourly rule.
3. **Doctor and maps are quiet.** The last `doctor: 17 fine` is 13:38:42 and the last map line is 13:37:00 ("6 tracks not covered enough yet (unchanged)"). Nothing in irdash.log is noisy or contradicts a page.
4. **irdeck.log has no line after 13:09:47** (`not found:  (type=any, 73 controls seen)`, an empty-name `ui` call from the lead's tooling). The iRacing app tree was 10196 s stale at 13:09 (the lead has declined a PAUSED word). No new tree reading since, so I cannot say if it resumed (*).
5. **/api/addon:** `installed 1.16.0, staged 1.16.0, update null`. No add-on update has run since the 13:37 restart, so W10-B's new wait is merged but not proven live.
6. **/perf/summary says "2 things to look at on the Performance page."** RIG draws only SMOOTH, GPU 50% and CPU 44% (finding 8).

## 1. Findings

**1. [bug, hygiene] A blanket `git add` would push a 65 MB Chrome profile to the public repo.**
- git status lists `dash/player-profile/` (65 MB, the headless Chrome profile that `commentary.cs:270` and `:564` create), `dash/data/` (2.5 MB, review and corner caches), and `irdeck.log.1` (1 MB, rolled by `src/irdeck.cs:210`).
- `.gitignore` has only `/dash/data/laps/` (line 119), and `*.log` (line 57) does not match `.log.1`.
- Rule: nothing private or generated goes to the public repo (memory: GitHub public repo).
- Fix: add `/dash/player-profile/`, `/dash/data/review/`, `/dash/data/corners/` (check what else lives in dash/data) and `*.log.*`. Lead calls on the rest (section 4).
- `overlays/presets/race.json`: `overlays.cs:256` rewrote it 2026-11-29 (twitchchat became streamchat, five broadcast widgets added), a true upgrade, so commit it.
- `dash/maps/*.json` (6 new, from telemetry) are tracked elsewhere (`git ls-files dash/maps` shows 10+), so commit them or ignore `*.gps.json`.
- Size S. Sonnet. Test: a `git check-ignore -v` section in `tests/bom-lint-test.ps1` that fails on a listed set of paths.

**2. [bug] Rig Doctor's Stream Deck fix ignores `dash\deck-build.lock`.**
- `doctor.cs:245-249` `FixStreamDeck` checks only `Running("StreamDeck")` and the exe, then `StartProgram(..., "--runinbk")`.
- The watchdog (`irdash.cs:1608-1611`) and deckwatch both honour the lock. `doctor.cs:166,191,205` does not.
- Failure: a doctor pass (it runs every 30 min) lands in the second between `deck-refresh`'s close and start and double-starts the app, which is the "second death" W10-B just explained.
- Fix: `if (DeckBuildLockFresh()) return null;` at the top of the fix and of `gone("streamdeck", ...)`. Reuse the helper deckwatch already has.
- Size S. Sonnet. Test: `tests/doctor-test.ps1` with a fresh lock (no start, no "gone" count), then with a stale one (starts).

**3. [rough edge] TIME LOST rows say "10 OF 10 LAPS" under a "LAP 16" axis.**
- review.png, right column y 538-610 reads `10 OF 10 LAPS` and `9 OF 10 LAPS`. The chart's end label (x 1783, y 370) reads `LAP 16`. /api/review has `laps:16, clean:11`, and the card text says "in 10 of 10 clean laps".
- The word CLEAN was dropped, so a 16-lap race reads as a contradiction. He has to work out why.
- Rule: never make him think; a number without its label.
- Fix: the row says `10 OF 10 CLEAN` (or `10 OF 10 CLEAN LAPS`, check the width at x 1337).
- Size S. Sonnet. Test: review-card pictures plus an assert on the row text.

**4. [rough edge] One chart shows the gap in two formats and without a unit.**
- review.png, right axis `0 / 6.3 / 12.7` (one decimal, no unit, x 1840) against the end label `+12.653` (x 1730, y 309, three decimals).
- Rule: 3-decimal times; the owner's broadcast-timing standard.
- Fix: drop the two inner right-axis numbers and keep the `+12.653` end label plus `0` at the leader line. Or draw the axis as `+6.3 S` and `+12.7 S`. Design judgement.
- Size S. Opus. Test: review-card picture seen by the lead; a chart.js test that axis labels carry the unit.

**5. [rough edge] The "no value" mark is not one mark.**
- `format.js:5` says one mark, an en dash `–`. `home.js:135` draws a `—` em dash in `PB — · 1 DRIVE`.
- `home.js:128` and `:527` repeat the em dash in comments.
- Rule: one switch language; consistent separators.
- Fix: use `F.none` in `driveLine`.
- Size S. Sonnet. Test: a rule in a pages lint (finding 6).
- I did not see the line in home.png: the gold button is OFFICIAL there, not MY DRIVE (*).

**6. [lint gap] copy-lint and design-lint cover the race screen and colour/size only, not the four door pages.**
- `tests/copy-lint-test.ps1` header: it reads "THE RACE SCREEN" only.
- `design-lint-test.ps1` rules 1-8 are colour, font size, `:root` and 72 px targets.
- Nothing stops a sentence, a second dash glyph (finding 5), a lowercase `x`/`iR` or a one-decimal time on HOME, RACES, REVIEW or RIG.
- Fix: a pages-lint over the rendered text of the four pages against the stub data. Rules: at most 4 words a node, no full stop, the one dash `–`, times with 3 decimals, caps (CSS caps count) for labels, `·` only as a separator.
- Size M. Sonnet. Test: it is the test, with a bite check on a sample sentence.

**7. [rough edge] Incidents show as a bare "8x", and where they happened is not drawn.**
- review.png top right `P11 · FROM P20 8x`. races.png every card (`8x`, `3x`, `14x`), built at `format.js:159` and `:188` (`i + 'x'`). No word says it is incidents.
- `debrief.cs:778-791` holds incidents with lap and corner (from the recorder sidecar). /api/review `race` has no incidents key (positions, gaps, pits, pace, corners, cleanAir).
- Fix: pass `race.incidents` (lap list) through `review.cs AppendRace`, and draw a small gold tick per incident lap on the position line, with `8 INC` in the header on REVIEW. RACES keeps `8x`, which is iRacing's own style, so the lead decides on the label there.
- Size M. Opus. Test: review-card with a fake incident lap. Whether this race's sidecar has incidents is not verified (*).

**8. [rough edge] RIG leaves the bottom third black and drops the 2 things the summary counts.**
- rig.png: nothing below y 720. LAST RACE shows `114 AVG FPS`, `79 LOW FPS`, `SMOOTH`, then PC DETAIL.
- /perf/summary says "2 things to look at on the Performance page"; `perf.cs:176` builds that count. RIG shows only SMOOTH, so the "2 things" is not on the page (`rig.js` has no `look` count, but I did not trace the data path (*)).
- Fix: a second line `vs LAST 5 RACES 108 · 76` from the black box and perf reports (691 reports, 261 counted in /perf/status). If `look` > 0, a gold `2 TO CHECK` chip beside PC DETAIL.
- Size M. Opus (judgement) or Sonnet for the chip. Test: rig test with a fake summary.

**9. [rough edge] The race page's no-session state is three empty, unlabelled panels.**
- race.png: `WAITING` at top, two empty dark boxes on the left, a big empty box on the right with one tiny `–` at (1167,155), and `LAST –`, `BEST –`, `S1 – S2 – S3 –` at the bottom.
- It shows when iRacing is connected but no car is on track. It is dark and quiet, not wrong.
- Fix: leave the panels empty but put the track and car name from /mydrive (or the session) in the top panel. No new words.
- Size S. Opus (taste). Test: race-page picture.

**10. [bug candidate] The phone test's section 9 flakes.**
- `tests/phone-test.ps1:664-700`: the test swaps `PhoneApp.mock`, `PhoneApp.sessions` and `PhoneApp.db` (line 695), calls `PhoneApp.poll()` once and waits up to 60 s.
- Probable cause (*): the page's own interval poll is in flight against the real irdash when the mock is installed, so its answer sets `PhoneApp.db` or `.page` after the reset.
- No failing run was in the logs I read.
- Fix: stop the page's timer (`clearInterval` on its handle) before installing the mock, and print `PhoneApp.db` and `.page` on failure.
- Size S. Sonnet. Test: run section 9 five times at a free hour.

## 2. Candidate list
- **The unnamed 957 MB recording** `recovered-20261204-013748` (16 min, no track or car) and a 4-min 0-lap Virginia file (279 MB) sit in /api/rec/races, hidden from RACES. Check that housekeeping prunes them (*).
- **HOME left column** is empty below y 540 (home.png). Leave it: the owner chose "no new panels" in PLAN 15.
- **`P9 /12 ▼1 14x iR −42`** (races.png, 25 Nov card) is an older result shape next to `P8 · FROM P12`. Old data, fine.
- **Dates:** HOME lists `TOMORROW 18:15` then `SUN 6 DEC 18:15`. The two forms are correct, but the second repeats the time. Fine.
- **review.png** is empty below y 650 on the right. Room for finding 7 or the passes ripped below.
- **"Windows DEFAULT"** is now caps (rig.png MIC). Landed.
- **guide-lint** cap landed (`tests/guide-lint-test.ps1`). The `docs/USER-GUIDE.md` START cell was not re-measured (*).
- **Pit rejoin line:** drop until a race has a pit (`pits` is `[]`). Gap to car ahead: see section 3.

## 3. Ripped tools, and pass-8 leftovers
- **Gap to the car ahead by lap: feasible-now (M).** `field.cs` logs every car's line crossings, and `vault\field\f20261203-201344-2.json` (45 KB) exists for the Lime Rock race. Join it in `review.cs AppendRace` as `race.ahead[]`. Draw it as a second thin line, or as the number on hover (the lead decides).
- **F1 tower and iRacing results: "BEST LAP P7 OF 20".** `race.pace.cars = 20` exists. Add the rank of his best in the field to the header, from `fieldlaps.tsv`. S (*).
- **Garage 61: OPTIMAL LAP from this race's own sectors.** `laps[]` has four sectors per lap (see /api/review). Compute `58.2xx` and the gap to the best lap in `review.cs`. S. Not drawn today.
- **RaceLab: incident marks on the position chart.** Finding 7.
- **Kapps: stint fuel per lap.** `fuel.cs` is live-only. The .ibt has FuelLevel, so `FUEL 0.71 GAL / LAP` could join the conditions line (needs a new .ibt read, (*)).
- **VRS and Lovely Dashboard:** nothing new that the data lacks (traces and the delta bar already exist).
- **irdashies:** nothing new.
- **Pass-8 leftovers:** RACES pace vs field is feasible-now (M): `race.pace` lives in the review cache per .ibt, and /api/rec/races has `startMs` and no .ibt name. Join by start time and put `+0.026` where the PB chip sits (decision). RIG `vs LAST 5 RACES` is feasible-now (finding 8). Phone section 9 is finding 10. The doctor lock is finding 2. Git hygiene is finding 1.

## 4. Wave 11 shortlist (finder's order: owner minutes saved or mistakes avoided)
1. **Findings 1 + 2: git ignore set and the doctor lock check.** Two S fixes that prevent a 65 MB private profile reaching the public repo and a double deck start. Lead decision: commit or ignore the 6 new `dash/maps` files, and commit `overlays/presets/race.json`.
2. **Finding 3: `10 OF 10 CLEAN`, plus the optimal-lap number.** One small word that removes a contradiction he has to think about, and a number the data already holds.
3. **Findings 5 + 6: one dash and a pages-lint.** Stops the next slip on all four door pages before the owner sees it. No decision needed.
4. **Gap to the car ahead by lap (section 3).** The only broadcast number missing from the gap chart; the field file exists for the last race. Lead decision: second line or hover only, and whether finding 4's axis change goes with it.
5. **Finding 7 + RACES pace vs field.** Incident ticks on the position line and `+0.026` on the race card. Lead decision: does `8x` on RACES stay as iRacing writes it, and does the pace delta replace the PB chip on non-PB races.

Findings 4, 8, 9 and the phone flake (10) fit in a sixth builder slot if the paced budget allows.
