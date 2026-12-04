# Findings, pass 10 (2026-12-04 18:35, wave 11 live since 16:29; sim ON since 18:22, Charlotte Roval AI race)

Finder: Sonnet, read-only. Evidence: the five live pictures in `tests/shots/live/` (18:21, 18:22), GETs on localhost:8199 (/health, /api/review, /api/library, /api/rec/races), irdash.log 6650-6671, irdeck.log 15190-15214, the page sources, vault\field\f20261203-201344-2.json (read through ConvertFrom-Json, nothing run). Starred (*) means not verified. I did not open the deck page build or the add-on (item 4 deck pages is not covered). The Charlotte map bug at 18:23 (`maps: t554-...: Object reference not set`) is the lead's; see irdash.cs FromIracing, not repeated here.

## 0. Log questions
1. **RESTART RACE with no session (irdeck.log 15211-15214).** Peter sees one red line on the top screen: `No session running`. Path: `src/irdeck.cs:1366` calls `Refuse(log, "No session running")`, `src/keymsg.cs:53` turns that into `SayNo` (red, beep, shown 8 s). The hint `(GET IN starts one)` is in the log only. The three `repeat press ignored` lines are the deck guard (rule 6) doing its job and say nothing on screen. Nothing half-done: no click, no key. Fine. Small wish: the words could say what to do (`NO RACE · GET IN`), see Shortlist 6.
2. **The 4 s screen flap (irdash.log 18:20:28-33) was handled without damage, but not quietly.** `gallery.cs:535` stopped at once on `1 race screens, not 3`, `StartShow` restarted 4 s later (`18:20:32`), the picture counter went on (56 then 57), so nothing was reset. `irdash.cs:3188 KeepDash` found one screen (`DashScreenFound` returns true when `all.Length <= 1`, line 3048) and `PlaceDash` moved the dashboard to `{0,0,1920,1080}` at 18:20:30, then back to `{320,-1080,...}` at 18:20:33. For 3 s the dashboard window sat at 0,0 where the middle race screen comes back. Harmless while he was not driving, but it is a flash on a race screen. Fix: act on a changed layout only after it has been the same for 3 s (Shortlist 5).
3. **Jargon in logs:** `moved dashboard back to {X=0,Y=0,Width=1920,Height=1080}` is the .NET Rectangle text. Only the lead reads logs, so low value, but `moved dashboard to 0,0 1920x1080` costs nothing. Everything else read plainly (`gallery: stopped (the sim is running)`, `doctor: 17 fine, 0 to look at, 0 to fix`).
4. **Gallery hour line and ac auto both present** (`17:30:01 ... 31 pictures`, `17:31:03 ac auto: 30 looks ...`): owed checks from pass 9 are closed.
5. **18:20 deploy log is clean:** doctor 17 fine at 16:31:37, review job 16:30:19, no WARN anywhere in 6650-6671.

## 1. Findings

**1. [wave 11 landed] All five cards match the decisions.**
- W11-A: `git status --short --ignored` lists `dash/player-profile`, `dash/data` and rolled logs as ignored and nothing untracked; the doctor lock is in the log story only (owed).
- W11-B: no U+2014 on any page. Home.png reads `PB – · 1 DRIVE` with the en dash.
- W11-C: review.png (18:21) shows `+6.3 S` / `+12.7 S`, `10 OF 10 CLEAN`, `BEST 58.571 · OPTIMAL 57.694`, five gold ticks, `AHEAD +5.176`. /api/review v5 answers `"v":5`.
- W11-D: rig.png shows `LAST 5 RACES 122 · 97`; race.png shows `WAITING GR86 · ROAD AMERICA`.
- W11-E: races.png first card has PB, so no FIELD chip (PB wins, as decided). Pace is on 11 of 54 races in /api/library.
- No old-version text left: `Review.Version = 5` (`review.cs:32`), no `v=4` in the page sources.

**2. [rough edge] The AHEAD dashed line runs inside the position line (review.png, x 1100-1745, y 255-290).**
- The gap to the car ahead (0 to 5 s) is drawn on the gap-to-P1 axis (0 to 12.7 s), which puts it in the top quarter of the plot, exactly where a P10-P11 position line sits. Two thin lines and five gold ticks share 30 px. Readable, busy.
- Rule: AHEAD gets its own strip, not the position/gap axes. A 28 px strip under the START and LAP 16 labels (y about 385-413), its own zero at the bottom, its own top at the largest gap (rounded up to a whole second), one thin dim line, the end label `AHEAD +5.176` at the right of the strip. The head row keeps only the dashed key removed. The position and gap lines then never meet it. There is room: the right column is empty below y 650.
- Size M. Files `review.js`, `review.css`, `tests/review-card-test.ps1`. Test: the picture, plus an assert that no AHEAD point and no position point share a y within 6 px (compute from the drawn path).

**3. [lint gap] The "title-case button" problem is not what the STATUS note says.**
- `tests/pages-lint-test.ps1:94` already reads `getComputedStyle(el).textTransform`, so Drive again, Copy link, Talk over it and Highlights DO render as capitals (races.css:24, 109, 115 have `text-transform: uppercase`) and the pictures show capitals.
- The real gap is line 97: a node counts as a label only if the transform is uppercase OR 60 percent of its letters are capitals. If someone drops the CSS rule, `Copy link` is no longer a label and passes silently.
- Rule: any text inside `button`, `[role=tab]`, `[role=button]`, `.btn`, `.tab` is a label by tag, so it must render in capitals. Then deleting the CSS rule fails the lint on exactly that node.
- Size S. File `tests/pages-lint-test.ps1`. Test: bite check, a fixture with `text-transform:none` on a `.btn` fails on that node.
- Also: the lint does not treat U+2212 (the minus in `iR −42`, used in `format.js`, `chart.js`, `rig.js`, `review*.js`) as a dash glyph. Decide: keep U+2212 for negative numbers and say so in the lint header, or move to the en dash. I recommend keep (typographically a minus) and write it into the rules.

**4. [housekeeping, real money in GB] 25 recordings with no clean lap hold 9.4 GB, 16 with no laps at all hold 7.4 GB.**
- /api/library: 54 races, 53 with state `none`; `counted == 0` and not kept: 25 files, 9451 MB; `laps == 0`: 16 files, 7361 MB (includes a 4.5 GB offline testing file, `20261117-235832-sebring...`). The two named in the STATUS note (`recovered-20261204-013748` 957 MB, no track or car; `20261204-014307-virginia` 4 min 0 laps 279 MB) are the two newest of these.
- `library.cs:4-5`: nothing automatic removes a race or a Kept session; practice and qualifying go after 14 days. The zero-lap "races" are RACES-tab cards only if `abandoned(r)` is false, so some show, some hide under ALL.
- Today's route: ALL tab, SELECT, tick each card, DELETE. A dozen taps and he must judge each one. That is thinking.
- Least-thought design: in SELECT mode a chip beside `All shared` (`races.js:29`, `selectShared`, line 394 shows the pattern) named `NO LAPS 16 · 7.4 GB` that ticks every card with `laps == 0` that is not kept and not shared; then the existing DELETE (trash, UNDO 60 s, trash empties in 14 days). Two presses, no choosing.
- Lead/Peter decision: instead (or as well) move `laps == 0 AND not kept AND not shared AND older than 1 hour` to the trash by itself at housekeeping, because a recording with no lap is not a race he raced and the 14-day trash is the undo. That removes the press altogether. Rule today forbids automatic removal of races, so this needs his yes.
- Size S (chip) or M (chip plus the housekeeping rule, `library.cs`, `recorder.cs`). Test: `tests/races-page-test.ps1` with a fixture of 3 zero-lap cards (one kept) and a chip count; for the housekeeping rule `tests/library-test.ps1` (name to check *).

**5. [rough edge] RIG headline says RIG READY while the UI dot is red (rig.png 18:22).**
- `rig.js:69-73 seven()` turns state `off` or `down` into `bad`. The iRacing UI is closed by design while the sim starts, and `ready()` (line 83) does not count the UI as a drive part, so the band is green and the dot is red on one screen. /health at 18:30 says `ui ok`, so the red lasted seconds (*).
- Rule: while the sim is `live` or starting, the UI dot is neutral grey (tone `none`), not red.
- Size S. File `rig.js`, test `tests/rig-test.ps1` (health fixture: sim live, ui off, headline READY, UI tone none).

**6. [rough edge] `LAST 5 RACES 122 · 97` has no labels (rig.png y 608).**
- The two numbers above it carry `AVG FPS` and `LOW FPS` under them; the new line does not, so he must remember the order. Not a sentence problem, a missing label.
- Rule: `LAST 5 RACES` with the two numbers set under the same two column labels (AVG FPS 114 · 122, LOW FPS 79 · 97), or `122 AVG · 97 LOW` in the dim tone (is 6 tokens, within the lint). I prefer a second row under the first columns, in the dim tone, aligned with the 114 and the 79: `122` under `114`, `97` under `79`, the words `LAST 5` at the left. No new label text.
- Size S. Files `rig.js`, `rig.css`, `tests/rig-test.ps1`, picture.

**7. [rough edge] `PB – · 1 DRIVE` under the DRIVE button (home.png y 1020).**
- `home.js:135` writes `PB` plus the no-value dash when he has no PB for the car and track. A label with no number is noise.
- Rule: no PB, no PB part: the line is `1 DRIVE`. The dash stays for tables, not here.
- Size S. File `home.js`, test `tests/home-test.ps1` (fixture with no pb, text `1 DRIVE`).

**8. [candidate verified, ready] The field log already ranks his best lap.**
- `vault\field\f20261203-201344-2.json` carries `rb` (best lap) for all 20 cars and `mi` 8 (his index). His best 58.5706 is P10 of 20; the fastest is 58.0848, so he was 0.486 off the fastest, finishing P11.
- Draw it with the pace pair on REVIEW: `BEST 58.571 · P10 OF 20` and `FASTEST 58.085` (or the gap `+0.486`). RACES keeps cards as they are.
- Size S. Files `review.cs AppendRace` (`race.bestRank {rank, of, fastest}`; `Review.Version` 6), `review.js`, `tests/review-card-test.ps1` + fixture. Test: assert rank 10, of 20, fastest 58.085 and a v5 answer draws nothing.

## 2. Candidate list
- **Passes by corner is in the data but thin.** `passes[]` has `by`, `over`, `where` ("after Diving Turn", "Esses"). For him (`mi` 8): 3 made, 2 lost (Esses 2, Big Bend 1 across made and lost). He gained 9 places, so the log sees far fewer passes than positions (start and pit order are not passes) (*). Not carded until the 3-versus-9 gap is explained.
- **Pit rejoin line:** still no race with a pit. `/api/library` has no pits key; the Lime Rock `pits` is `[]`. Drop.
- **Fuel per lap:** `review.cs:600-608` already reads `FuelLevel` at every lap start (for the conditions text, `11.4 gal`). Fuel per lap is the difference of consecutive values; no new .ibt read is needed. Value is low for 16-lap AI races, so do not card it.
- **RACES pace key imprecision:** answered. `library.cs:781-782` picks the NEAREST row within 120 s (`bd`), not the first, so two recordings within two minutes cannot take each other's pace unless both lie inside the window of one review row. Fine as is.
- **RIG bottom third** (rig.png, below y 730) is empty. Leave it: the lead chose "no new panels".
- **REVIEW right column below y 650** is empty; the AHEAD strip (finding 2) can live there.
- **`iR −42` and `/12 ▼1` on the 25 Nov card (races.png)** is the old result shape; old data.
- **`ON YOUTUBE` and `NOT CLEAN` chips** read well. No change.
- **`.gitignore` hygiene:** `git status --short --ignored` shows `300` and `armed-*.txt` ignored at the repo root. These are test leftovers; harmless while ignored. A cleanup line in `tests/guard.ps1` is optional.
- **Test port collisions:** 8298/8299 are still used by `tests/request-rate-test.ps1` (lines 53-195) next to the other pretend servers. It runs alone in run-all, so no collision found today (*); not run.

## 3. Ripped from other tools (nothing decorative; the data each needs is already there)
- **iRacing results page and Garage 61, fastest-lap rank:** finding 8. Data: `vault\field\f*.json` `cars[].rb`, `mi` (read by `field.cs`).
- **Garage 61, consistency:** a single number `SPREAD 0.412` (best clean lap to the average clean lap) beside AVG, so he sees if he is fast once or fast always. Data: `/api/review` `laps[]` times and `clean` (already in `review.cs`). S.
- **RaceLab and F1 timing, positions lost and where:** `passes[]` with `where` names the corner. After the 3-versus-9 gap is explained, `LOST 2 · ESSES` on REVIEW. Data: `field.cs` log. M.
- **Crew Chief and iOverlay, incident cost:** `8x` is shown; the review recorder sidecar already holds the lap and corner of every incident (`debrief.cs:778-791`). `5 LAPS WITH INCIDENTS` is drawn as ticks now; what is missing is time lost in those laps (their lap time minus best). One number, `INCIDENTS COST 4.2 S`. Data: sidecar plus `laps[]`. M.
- **Popometer and VRS, braking point:** deltas in metres on corner cards already exist (`value 12 unit m`). Nothing new that the data lacks.
- **Kapps, stint fuel:** see candidates, low value for his races.

## 4. Wave 12 shortlist (finder's order: Peter's minutes saved, then mistakes avoided)
1. **NO LAPS chip on RACES (finding 4), plus the lead's call on auto-trash.** S (chip) or M with the rule. Files `races.js`, `races.css`, `tests/races-page-test.ps1`, fixture; optional `library.cs`, `recorder.cs`. Rule: chip text `NO LAPS n · x.x GB`, ticks `laps == 0 && !kept && !shared`; the housekeeping rule (if approved) is the same test plus `older than 1 h`, to the trash, never deleted. Test: 3-card fixture, chip says `NO LAPS 2 · …`, kept card not ticked.
2. **AHEAD strip on REVIEW (finding 2).** M. Files `review.js`, `review.css`, `tests/review-card-test.ps1`. Rule: a 28 px strip under the axis, own scale, own end label; the dashed line leaves the gap chart. Test: the picture and a y-distance assert.
3. **Best-lap rank vs the field (finding 8).** S. Files `review.cs`, `review.js`, `tests/review-card-test.ps1`, `tests/fixtures/review/card-race.json`. Rule: `BEST 58.571 · P10 OF 20` and `FASTEST 58.085`; `Review.Version` 6. Test: rank 10 of 20 from the real field file shape.
4. **Pages lint: buttons are labels by tag (finding 3).** S. File `tests/pages-lint-test.ps1`. Rule: `button, [role=tab], [role=button], .btn, .tab` text must render in capitals; the minus U+2212 is allowed and written into the header. Test: bite check with `text-transform:none`.
5. **Screen flap debounce (log question 2).** S. Files `dash/src/gallery.cs` (`WhyNot` "screens" and "layout"), `dash/src/irdash.cs` (`KeepDash`). Rule: a screen layout that differs from the last good one acts only after it has been the same for 3 s; a single-screen layout never moves the dashboard. Test: `tests/gallery-test.ps1` with a layout that flips for 2 s (no stop) and for 4 s (one stop, one start, no dashboard move).
6. **Small words: RIG, HOME, the restart key (findings 5, 6, 7 and log question 1).** S. Files `rig.js`, `rig.css`, `home.js`, `src/irdeck.cs:1366`, `tests/rig-test.ps1`, `tests/home-test.ps1`. Rules: UI dot grey while the sim is live or starting; `LAST 5` numbers aligned under AVG FPS and LOW FPS; no `PB –` part; the restart refusal reads `NO RACE · GET IN`. Test: the three fixtures and `tests/keys-test.ps1` for the words (lead runs it).

## 5. Owed live (nothing to build)
- The Rig Doctor `not starting it` line at the next deck rebuild (W11-A).
- The W9 list (one START to the race car, one AGAIN, QUIT after a session) with the screens on and Peter away.
