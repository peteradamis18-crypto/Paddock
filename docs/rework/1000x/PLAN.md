# Paddock 1000x: plan of record (started 2026-12-02 22:30)

Peter, 2026-12-02 22:30, from the sim: the UI "sucks"; split times at 1 decimal are "not at all how racing is"; no lap numbers,
no position numbers on the map, "barely any details during the race"; "everything is structurally broken"; benchmark the good
motorsports products and make Paddock as good; work through the night with as many agents as it takes; interview him if needed,
otherwise figure it out. This file is what we are building and the rules builders follow. Evidence behind it:
`before-race-screen-2026-12-02.png` (his top screen at 22:40 tonight, lap 2 of an AI race at VIR), `audit-race-screen.md`
(what the page draws and rounds away, with file:line), `research-benchmarks.md` (what the best displays do), and
`irdashies-algorithms.md` (the gap and standings maths of the best open-source overlay, MIT, reused with credit).

The audit's headline: most of what Peter misses is already in the data stream; the page rounds it away (`toFixed(1)` on every
gap) or does not draw it (numbers on the map, laps, last/best per car). The rest is data irdash already reads for the vault
(`field.cs` times every car to 3 ms at 10 Hz) but never sends to the screen.

## 1. The standard (every screen, every number)

1. Lap times `m:ss.mmm`; under a minute `ss.mmm`; unknown is `–`, never `-1` or `0:00.000`.
2. Gaps, intervals, deltas and sector times in thousandths: `+1.234`, `−0.842`, `+12.407`. Signed where a sign carries meaning
   (relative, delta); unsigned gap to leader. A lap or more down: `+1L`, `+2L`.
3. Fuel: litres to 1 decimal, laps of fuel to 1 decimal (`22.5 L · 8.1 LAPS`). Clocks `m:ss`; a running lap clock `m:ss.m`.
4. Position is `P` + integer and the brightest number on its row. Never `–` once cars move: before iRacing posts positions
   (grid, formation, early lap 1) the distance order on track is numbered instead.
5. Lap counter always visible: `LAP 12/25` in lap races; `LAP 12 · 9:03 · ~6 TO GO` in timed races (`race.toGo` is already
   computed; show it).
6. Timing colours: purple = fastest of the class this session, green = that car's own best, white otherwise. Relative rows use
   iRacing's F3 rule: gold you, white same lap, red a lap ahead of you, blue a lap behind you, grey in the pit lane.
7. Car status is a 3-4 letter chip, never a sentence: `PIT` amber, `OUT` green (out-lap), `TOW` orange, `OFF` yellow (off
   track), `DC` red (gone). On the map: pit-lane cars on the pit lane, dimmed; off-track cars with a yellow outline.
8. Tabular digits everywhere; numbers right-aligned, names left-aligned; body text 24 px or more, rows 34-72 px, headline
   facts 48-96 px (design-lint stays as it is).
9. Redraw 4 times a second; every digit may change on a redraw. The old "only when the tenth changes" rule is gone.
10. Unchanged rules: numbers and labels, no sentences (copy-lint); nothing to configure; one in-car layout; no tyres, no
    damage; flags stay a 2 s flash of the strip (the LED box and the glow carry the flag); colours only from `design.css`;
    one format helper (`app/lib/format.js`); the page never computes a best lap itself (irdash is the one truth).

## 2. The race screen, version 3 (1920x1080 top screen)

Zones (x, y, w, h). Fonts: display 96, title 56, read 36, body 24-28 (tabular).

- **A. Strip** 24,24,1872x96. Left to right: `P11` 56 px gold with `of 12` 36 px; `CLASS P3` in multiclass; `LAP 12/25` or
  `LAP 12 · 9:03 · ~6 TO GO` (lap number 56 px); `+2` / `−1` places since the start as a chip once the grid is known;
  `1x / 17` incidents (amber within 3 of the limit); `FUEL 22.5 L · 8.1 LAPS` at the right (amber `PIT · 24 L` when the
  pit window says now; `FUEL 22.5 L` alone while still measuring). The elapsed-time clock goes.
- **B. Relative** 24,136,912x312: seven rows of 44 px: three cars ahead on track, YOU, three behind (all classes, by distance
  around the lap). Columns: P (36 px), `#64` on the class band, surname, status chip, LAST lap `m:ss.mmm`, GAP `−1.234`
  (live, signed, negative ahead). Row colours by the F3 lap rule; YOU gold. Fewer rows when the field is small.
- **C. Map** 24,464,912x336: the outline with sector ticks and the start/finish tick; every car as a dot carrying its
  **car number** (24 px, dot 34 px); YOU gold and larger; the car ahead and the car behind ringed; pit-lane cars on the dashed
  pit lane, dimmed; off-track cars with a yellow outline; cars a lap down or a lap up tinted by the F3 rule; overlapping dots
  fan out so numbers stay readable.
- **D. Delta** 24,816,912x240: `−0.342` 96 px green/red against the session best lap, bar ±2 s; the reference label `BEST`
  turns `PB` when an all-time personal best for this track and car exists (irdash already keeps it for its delta bar);
  the sector row `S1 23.412  S2 41.880  S3 –  S4 –` (as many as the track has) filling in during the lap in purple/green/white,
  last lap's sectors dim underneath; `LAST 1:50.819  BEST 1:49.991` 36 px; a running lap clock `1:12.4`.
- **E. Standings** 952,136,944x920: every car, grouped by class with a class header, rows 34-72 px (auto to fit; R4: 44 px to 20 cars, 36 px above, 34 px for 24 cars in three classes; window
  around YOU with the leaders pinned only when the field does not fit at 34 px). Columns: P (bright), `#` on the class band,
  surname, chip, LAST (purple = class fastest, green = own best), GAP to class leader `+12.407` / `+1L`, INT to the car ahead
  `+0.812`. YOU gold. No `···` in a field of 24 or fewer.

What stays out (Peter's standing decisions): tyres, damage, oil/water, a radar, input traces, corner names, a second standings
list, any setting.

## 3. Data contract (irdash → page). Both builders code to this exactly; the page treats every missing value as `–`.

Stream `set=race` (15 Hz) adds the channels `CarIdxLastLapTime`, `CarIdxBestLapTime`, `CarIdxLapCompleted`,
`CarIdxTrackSurface`, `LapCurrentLapTime`, `LapDeltaToSessionBestLap`, `LapDeltaToSessionBestLap_OK`. Keep `set=race` under
the request-rate and stream-size budgets the tests pin; measure the frame size before and after.

State part `race` (pushed every 250 ms while driving) gains these keys, computed in irdash from the same maths `field.cs`
already proves to 3 ms (`tests/race-field-test.ps1`), floats in seconds, `null` when unknown:

```
"board":  [ { "idx":12, "p":4, "cp":2, "num":"64", "name":"Adamis", "cls":2, "chip":null|"PIT"|"OUT"|"TOW"|"OFF"|"DC",
              "down":0, "gap":12.407, "int":0.812, "last":110.819, "best":109.991, "fast":false, "me":true }, ... ]
          every car in the session except the pace car and spectators, sorted by class then class position
          (distance order while iRacing has not posted positions; "p"/"cp" then come from that order).
          "gap" is to the class leader (CarIdxF2Time, iRacing's timing-line gap), "int" to the car ahead in class,
          "down" laps behind the class leader (0,1,2...), "fast" = this car holds the fastest lap of its class this session.
"rel":    [ up to 7 rows { "idx","p","num","name","cls","chip","lap":-1|0|1,"gap":-1.234,"last":110.819,"me" } ]
          three ahead on track, YOU, three behind, by distance around the lap with wrap-around; "lap" is the F3 relationship
          (1 = a lap or more ahead of you, -1 = a lap or more behind, 0 = racing you); "gap" live and signed (negative = ahead),
          from CarIdxEstTime at the two positions with wrap-around, refined by the lap-history method in irdashies-algorithms.md
          when that document shows it to be better; never from F2Time.
"sectors": { "starts":[0,0.1679,0.4423,0.7871], "cur":[23.412,41.880,null,null], "last":[...], "best":[...], "fast":[...] }
          YOU only: "cur" fills in as this lap's sector lines are crossed (crossing time interpolated between frames),
          "last" the previous lap, "best" your best per sector this session, "fast" the class's best per sector this session.
"fastest": { "idx":3, "t":109.102 }      the fastest lap of your class this session
"grid":   7, "gained": 3                  your start position (QualifyResultsInfo, else the qualifying session's results) and places gained since
"rejoin": 9                               your position if you pitted now (cars within pit.loss behind you), from pitloss.cs; null until the loss is measured
"lap":    { "last":110.819, "best":109.991, "pb":108.772, "cur":72.4, "delta":-0.342, "deltaPb":+0.118 }   delta to session best; deltaPb from the same code as the native delta bar
```
`toGo`, `laps`, `lapNum`, `pos`, `of`, `classPos`, `classOf`, `inc`, `fuel`, `pit`, `flags`, `clock` stay as they are.
The session part keeps `DriverKeys`, `ResultsPositions`, `WeekendInfo`, `SplitTimeInfo.Sectors`, and adds `QualifyResultsInfo`.

Map input (page → `map.js`), one object per car: `{ p, num, pos, color, me, lead, near:"ahead"|"behind"|null, pit, off, lap:-1|0|1 }`.

## 4. Cards (builders in parallel worktrees, one piece each, every piece with tests)

**R1. irdash race data** (C#): `dash/src/sdkreader.cs` (the seven channels), `dash/src/statebuilder.cs` (the race part keys),
a new `dash/src/racelive.cs` that builds `board`, `rel`, `sectors`, `fastest`, `grid`, `rejoin` and `lap.pb/deltaPb` by
reusing the per-car maths in `field.cs`, the pit loss in `pitloss.cs`, and the PB/optimal references the native delta bar
already uses (`deltabar.cs`, `refs.cs`). Tests: `tests/sdkreader-test.ps1` and `tests/state-push-test.ps1` updated; a new
`tests/racelive-test.ps1` that replays the 14 Nov race (`.ibt` + field log, as `race-field-test.ps1` does) and checks a
board row's gap/int to 3 ms against the field log, the relative's seven rows and lap relationship at known moments, sector
times against the known sector fractions, `fastest`, and that every key is `null`-safe in practice and qualifying.
Done = compiles with `dash\build.ps1 -NoDeploy`, the three tests pass offline, the race part's size stays under 8 KB.

**R2. Race page v3** (JS/CSS): `dash/www/app/pages/race.js` rewritten to section 2 (zones A, B, D, E, and the call into the
map), `dash/www/v2/race.css`, `dash/www/app/lib/format.js` (thousandths helpers, `+1L`, chip words); every fixture in
`tests/fixtures/race/*.json` extended with the section 3 keys (realistic values, a multiclass one with 3 classes and 24 cars,
one with positions unknown, one with every status chip); `tests/race-page-test.ps1` section 2 rewritten (digits may change,
still at most 4 changes a second, never a flicker between two values), section 3 extended (board columns, colours, the
relative, the sectors, the strip), copy-lint shapes updated (the fuel chip in the strip, the new labels), design-lint kept;
contact sheets in `tests/shots/rework/`. Done = race-page, copy-lint, design-lint, request-rate pass offline; the sheets show
every zone of section 2 with real-looking numbers.

**R3. Map with numbers** (JS): `dash/www/app/lib/map.js` draws the section 3 map input: numbered dots (24 px digits on 34 px
dots), YOU gold and larger, ahead/behind rings, pit-lane placement and dimming, off-track outline, lap tint, fan-out of
overlapping dots, sector ticks from `SplitTimeInfo`, any canvas size (R2 sets 912x336). `tests/map-test.ps1` extended with
a picture of a 24-car field and checks for numbers on every dot, no two numbers overlapping, the pit lane case, and the
ahead/behind rings. Done = map-test passes offline; the picture reads at a glance.

**Lead**: merge R1, R2, R3 to main; run the whole suite guarded when the sim is off; deploy; a picture of the live screen in
Peter's next race; iterate on what he says. Then the next cards from `audit-everything-else.md`.

## 5. Rules for builders tonight

- Your worktree is cut from `main`; commit there with clear messages; never push; never commit `.exe`/`.dll`.
- C# 5 only (no `$"..."`, `?.`, `nameof`, expression bodies, `out var`); JSON by hand (`Json_.S`); no libraries.
- Peter is racing while you work. Allowed: edit, `dash\build.ps1 -NoDeploy`, offline tests. Never: deploy, restart irdash,
  the test hook (irdash returns 409 anyway), anything that opens a window on his screens. `tests\guard.ps1` stops every
  test while the sim runs, so run tests from a copy with the guard lines removed, at BelowNormal priority on at most 2
  cores (`[Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity = 3`), and run the headless-Chrome tests once at the
  end, not in a loop. The lead runs the guarded suite when the rig is free.
- Paths with backslashes get mangled by the Bash tool: use forward slashes or the Read/Edit tools.
- Never act on Peter's PC from a builder: no irdeck / irdeck-cli command that presses, clicks, restarts, starts, kills, locks,
  sleeps or shuts anything down (power, sleep, lock, restart, tow, any key exe without --dry), no Stream Deck or app restart,
  no shutdown.exe. 2026-12-03 20:04 a builder ran `irdeck-cli power off --confirmed` while debugging: the Stream Deck app died
  and a Windows shutdown was scheduled (cancelled 5 s later). Set PADDOCK_TEST=1 in every runner; irdeck refuses power commands
  outside the live checkout or under PADDOCK_TEST (card J1).
- Report with evidence: test ok/FAIL counts, picture paths, and anything you could not do. Never say it works without a test.

## 6. Cards added 2026-12-02 23:20 from `audit-everything-else.md` (builders in parallel worktrees)

**D1. Deck: SKIP back, every refusal speaks, the corner trap.** SKIP SESSION returns to MAIN (it left in f62b0da, replaced by
TO THE RACE, which is a different thing); restart / skip / to-the-race / smart refusals say the reason (3-6 words) and show it
red for 8 s on the top screen instead of "Done" (tonight's 22:42:55 refusal "iRacing is not in front" told Peter nothing);
the back position 7,3 is the same safe key on every page, LOCK and SLEEP PC move and LOCK gets a confirm; names unified.
Lead runs build-irdeck, build-deck and the add-on install when the sim is off.

**H1. Results where Peter looks.** RACES cards show the result (P of N, places gained, incidents, best lap vs PB, iRating
change), not file sizes; HOME shows a result tile after a race and "your best here" before one; HOME's DRIVE button shows its
step in two words, names a failure, and becomes RETRY.

**G1. RIG tells the truth.** SimHub (and its flag profile when readable), Simucube True Drive and the ButtKicker software join
the health list and Rig Doctor; RIG says ready only when what driving needs is up.

Deferred until R1 merges (same files): **F1** one timing formatter in JS and C# with a lint, and the 1:60.000 carry bug
(`cuts.cs`, `refs.cs`, `deltabar.cs`, `core.js`); **P1** pit-service state on the TIRES / FAST REPAIR / PAUSE keys and a pit
chip (needs `PitSvFlags` in a stream set). Needs the rig free and the lead at the controls: **A1** AI RACE one press and the
download step. After `design-system.md` lands: **D2** apply the tokens in `design.css` and retire the second design system in
the old frames.

## 7. Polish wave (2026-12-03 19:08, Peter: "don't just add features, add polish, finesse and ease of use; rip other tools; don't stop until perfect")

Inputs, all in `docs/rework/1000x/polish/`: `overlays.md` (irdashies, iRon, SHO-XD values), `broadcast.md` (F1 / WEC / Al Kamel),
`ergonomics.md` (text floors at 1 m: labels 24 px, rows 30, secondary 36, primary 68, hero 90; four items per glance; targets
72 px with 16 px gaps; at most 7 focusable things on a seat page), `deck.md` (keys and the add-on), `critique-race.md` (23 ranked
defects), `critique-pages.md` (HOME / RACES / REVIEW / RIG, with the one-card-per-race model and the RIG control model),
`critique-journeys.md` (where Peter has to think). Builders read their card, then the critique for their screen, then the three
research files; the critique's fix is the spec unless a decision below says otherwise.

**Decisions (the lead's, so nobody flips them mid-build):**
1. Map labels are POSITION numbers (overall in a single class, class position in multiclass), the same number as the first
   column of the standings. Peter asked for "position numbers in the map". The `#` plates stay in the relative and standings.
2. Gaps, intervals, deltas and sectors are thousandths everywhere (PLAN 1); design-system.md section 2's "1 dp" line is overruled
   (the race builder corrects that line). The running lap clock alone stays at tenths.
3. Sector and lap colours stay purple / green / white / grey; no yellow or red steps.
4. Standings never scroll: row pitch 44 px up to 20 rows, 36 px (30 px digits) above that, so 24 cars fit (34 px when three class headers must fit too).
5. Map dots move smoothly: positions interpolate on requestAnimationFrame between pushes (at most 250 ms behind); numbers still
   change four times a second; nothing else on the race screen animates except the 3 s position-change cue (static ▲n / ▼n).
6. Multiclass leads with the class position; the relative shows class positions on class-coloured plates.
7. HOME's one button and the deck's DRIVE key do the same thing, decided in one place (irdash's MY DRIVE pick): within 60 minutes
   of the next race whose car and track he owns, it practises that car there; otherwise his last car and track, and the button says
   `DRIVE AGAIN` with the short car and track under it.
8. RACES holds races only: storage and YouTube settings move to RIG (DISK and YOUTUBE rows); one card per race, highlights inside.
9. RIG uses the three looks from critique-pages section 4 (STATUS text, SWITCH pill, ACTION outline); gold only for FIX.
10. Deck names: TO THE RACE becomes RACE; the LEAVE page becomes QUIT (its door key too); SHUT DOWN PC / SLEEP PC become SHUT
    DOWN / SLEEP with one empty cell between them and SLEEP in amber; EXIT (7,3) and GET OUT keep their words; BEST LAP CAR keeps
    its name (the glossary rule: the key's word wins). The confirm screen has no time limit, a CANCEL key beside a red YES, and
    no sentences. `docs/GLOSSARY.md` and `tests/names-test.ps1` (card C1) follow the renames.
11. Per-page CSS is scoped to the page root class (critique-pages 0.1) and design-lint enforces it; gold fills per page: at most 3.
12. One result line everywhere (`Fmt.result`: P8 /12 ▲4 3x iR +18) and short track names (`Fmt.trackShort`), both in format.js
    (the HOME builder adds them; the others call them, merging main first).

**Cards (one builder each, parallel worktrees, rules of section 5 still apply; Peter is at the PC: no deploys, no windows):**

**R4. Race screen finesse** (`race.js`, `race.css`, `race.html`, `map.js`; `format.js` only through F1's Fmt). critique-race.md
items 1-23 with decisions 1-6; plus from overlays.md: player row wash at most 20 %, lapped and lapping colour on the whole row,
pit cars at half strength, a fixed chip slot, the YOU row's gap cell, the relative gap on the same baseline as the lap cell, map
at 85 % or more of its zone with one solid outline stroke, names condensed never ellipsised; from broadcast.md: out-lap shows "–"
not a stale time, BEST column outside races, a purple FL mark on the fastest lap, stale estimates dim. Pictures of all 20 fixtures
before and after (tests/tools/race-fixture-gen.ps1 and the scratchpad preview script are the pattern); race-page-test extended for
the header grid, the label ranking, the tween (positions between two pushes), the FL mark and the BEST column.

**H2. HOME finesse** (`home.js`, `home.css`, `shell.js`, `shell.css`, `lib/clock.js`, `format.js` additions, and the MY DRIVE
pick in `dash/src`). critique-pages.md sections 0 and 1 with decisions 7, 11, 12. Picture before/after; shell-test and the home
tests extended (the countdown hero inside 60 min, DRIVE AGAIN outside, the rows open REVIEW, RIG READY 7/7, a fault line).

**V2. RACES finesse** (`races.js`, `races.css`, `dash/src/vault.cs` only for fields the card needs). critique-pages.md section 2
and the card model, decisions 8, 11, 12 (`Fmt.result` and `Fmt.trackShort` land with H2: merge main, or add them yourself in the
same shape if H2 is not on main yet). Pictures: list, select mode, open card, low disk. Tests extended.

**W2. REVIEW finesse** (`review*.js`, `review*.css`, `dash/src/review.cs` for thousandths and structured fields). critique-pages.md
section 3 (3.1 is a bug: one subject for the bar and its buttons) and audit-everything-else items 12 and 16 for the laps and
progress screens. Pictures of every review screen before/after. Tests extended.

**G2. RIG finesse** (`rig.js`, `rig.css`, `dash/src/rigapps.cs`, `doctor.cs`, `nightlyrules.cs` for the structured night check;
the DISK and YOUTUBE rows call the endpoints RACES uses today). critique-pages.md section 4 and the control model, decisions 8, 9,
11. Pictures: all good, one fault, quiet PC set up and not. Tests extended.

**D3. Deck finesse** (`deck/layout.json`, `deck-intro/plugin.html`, `deck-intro/install.ps1` version, `src/*.cs` for key
behaviour, `docs/GLOSSARY.md`, `docs/USER-GUIDE.md`). deck.md sections 2 and 3, critique-journeys.md, decision 10: the confirm
screen; names; state on the keys the add-on owns (PAUSE, KIDS, BEST LAP CAR, SPOTTER level, VOL level; TIRES and FAST REPAIR wait
for P1); dead keys dimmed when the sim state makes them impossible; captions in the add-on screens at or above the deck.md floor;
the startup animation at most 3.5 s with the spaced "G R E E N" cut. Pictures of every add-on screen before/after through
tests/deck-harness.ps1. The lead runs build-deck and the add-on install when the rig is free.

**J1. Journeys: every press answers, every press finishes the job** (`src/*.cs`, `dash/src/ailevel.cs`, `dash/src/keymsg.cs`,
`docs/USER-GUIDE.md` lines the code contradicts). critique-journeys.md items except the OFFICIAL register screen (needs the rig
and the lead; queued as A1): presses that go through irdash (AI RACE START, SHUT DOWN, SLEEP, LOCK) carry a key id so the top
screen shows their steps and failures; RESTART says "Session restarted" at once, retries getting in once, then says `PRESS DRIVE`
rather than "did not work"; one stronger bring-iRacing-forward step shared by every key, with irdash as the fallback, so "press
again" is never the answer; a doubled EXIT on MORE or QUIT never lands on RIG (deckguard covers page changes); no message names a
key that does not exist or says "Ask Claude"; TO THE RACE in a Test Drive starts the AI race with the same car and track instead
of refusing (the pick of what DRIVE starts stays in H2's one place). Tests for each with the pretend sim; the guide corrected.

**Follow-ups found by the builders (not yet carded):** irdash's best sectors include the current lap, so a sector that just became
your best compares to itself and reads `±0.000` (R4): the race set needs a previous-best per sector (`racelive.cs`). RIG has 13 tab
stops against the 7 ergonomics.md allows (G2): the AC rows could become a sub-screen. The phone app still formats times by hand
(F1). Pre-existing test failures on main the builders met: coach-test 7/3, keys-test 115/1 (J1 looks), review-laps-test 12/1,
deck-races-test 76/1 (request rate), commentary-test deck part 48/2.

## 8. Wave 3 (2026-12-03 20:45, from polish/findings-next.md and findings-logs.md; Peter's standing order: never done)

Rules of section 5 apply, plus: a www change that needs a new irdash field must detect the field and keep the old look without
it (the pages are live before the deploy); PADDOCK_TEST=1 in every runner; nothing acts on the PC.

**R6. Race screen: phases, penalties, marks, strip, fixtures** (`racelive.cs`/`statebuilder.cs`, `race.js`, `race.css`,
`lib/flags.js`, fixtures, race-page-test). I2 (penalty chips that stay: BLACK · PIT, REPAIR · PIT, DQ), I3 (`phase`: grid,
formation, green, final, finished; one word per phase; the lap capped; the board frozen and zone D the finish line after the flag),
I4 (marks after the leader's lap 1 only, not for pit moves, within ±3 places, the arrow in ink), I16 (FUEL / LAPS pairs, NO DATA
3 S), I17's fixtures (grid, formation, lap 1, white flag, chequered, black flag, 3 cars, 60 cars in 4 classes), and the ideas that
ride on the phase: N3 (GREEN 0:42 on the grid, FORMATION), N4 (the finish card). Pictures of every new fixture.

**S1. Shell and consistency** (`shell.js`, `shell.css`, `races.js`, `home.js`, `design.css`, `review-laps.*`, the lints,
`dash/src/irdash.cs` for the goodbye, `nightlyrules.cs` if a field is missing). I5 (RESTARTING for 30 s, then OFFLINE · PRESS
HOME; the deck's word is for D4), I6 (the key line over the tow line; labels), I7 (an unfixed night finding is a fault on HOME),
I13 (copy-lint over RACES, the banners, Friends, the phone; a guide-lint), I14 (`.btn` 72 px, the 56 px override gone; RIG's tab
stops: the AC rows become a sub-screen reached by one button), I15 (one chip look, token aliases, design-lint refuses the old
names), I17's contract test (each page against the last deployed irdash's recorded answers keeps the old look), and the small
ones (review.js secs, review-progress, the 37 toFixed in the v2 frames, `.empty`, the guide's AC line).

**D4. Deck: REVIEW screen, RIG fixes, RACES one key, DRIVE countdown** (`plugin.html`, `layout.json`, `review.js` for the actions,
`install.ps1` version 1.11.0, deck tests). I8, I9, N8, the PADDOCK / RESTARTING words of I5.

**F2. Phone and Friends to the standard** (`dash/www/phone/*`, `dash/src/phone.cs`, `dash/www/v2/guest.*`, the guest endpoint,
phone and friends tests). I11, I12 (guest laps recorded by irdash).

**O1. Operations from the logs** (`dash/src/vault.cs`, `recorder.cs`, the AC auto code, `nightlyrules.cs`, `doctor.cs`,
`src/irdeck.cs` for RESTART). RESTART waits for the sim's button to be lit before it clicks (with a ceiling), so one press does
it; blips (under 90 s, no lap) are dropped before the video join; the vault prune does not churn (a budget that fits the keepers,
one log line only when something goes); the AC auto backs off to 10 minutes with no session and in quiet hours; the nightly check
also checks the recorder and the deck's start page; no Rig Doctor alarm in the minute after the sim closes; a first look at the CPU
climb over a long race (what grows: measure with the perf sampler's own data, report, fix if it is ours).

Queued after R6 merges: **N-cards** N1 (gap trend, laps to catch), N2 (pit call, SAVE), N5 (TO BEAT), N7 (last five laps), N11
(last stop), N6 (ghost dot outside races), N9, N10; **P1** (pit keys with state, PitSvFlags in the race set) after D4.

## 9. Wave 4 (2026-12-03 21:35, from polish/findings-live-2.md: the deployed pages with real data)

**R7. Race screen with real fields** (`race.js`, `race.css`, `lib/map.js`, fixtures): findings-live-2 items 5 (rows grow to 72 px
for small fields), 6 (the map: his class numbered, other classes plain dots, overlap demotion by rank, grid numbers only around
him), 11 (FINISHED once), 12 (lap colour on position, plate and name only, relative and standings alike), 13 (the grid's zone D
shows BEST HERE), 15 (`P4 /19`), 21 (the GRID column in result colours). Then, in the same worktree once those are green, the
N-cards that live in race.js and racelive.cs: N5 (TO BEAT outside races), N7 (the last five laps as deltas in zone D's clock
slot), N2 (PIT LAP n / NO STOP / +1 STOP and SAVE from fuel.cs's window), N11 (the last-stop mark in long races), N1 (gap trend
and laps to catch on the relative's ±1 rows). Every new irdash field optional.

**P2. Pages with real data** (`format.js`, `clock.js`, `home.js`, `races.js`, `review*.js`, `rig.js`, their css, `shell.css`,
`dash/src` for `fastest` beside `best` in library rows and the 30 s reel floor in highlights.cs): items 1 (abandoned restarts as
DNF · LAP 1, filtered from MY RACES), 3 (`14 MIN`), 4, 7 (`NOT CLEAN` fastest lap), 8 (PROGRESS: why zero, and placed under the
cards), 9, 10, 14 (`Fmt.lap = Fmt.time`), 16 (`Fmt.whenShort` everywhere), 17 (scrim 78 %, the foot band), 18, 19 (the ring
points at the start minute; seconds hand and hub in ink), 20, 22, 23. Starts after S1 merges (same files).

## 10. Wave 5 (2026-12-03 22:35, from polish/findings-pass-3.md; three builders, paced)

Decisions: the race countdown lives on the OFFICIAL key in HOME's form (14 MIN, then 4:55), AI RACE plain; EXIT is grey on every
deck screen and page, red only for SHUT DOWN, GET OUT, QUIT TO MENU and YES; on the deck gold means only the screen's one primary
key (selected and on = ink fill with black text, titles in ink); the relative's LAST column keeps lap times, the rivals carry
CATCH n L / CAUGHT n L beside the name, no rates; the grid shows QUAL times; DRIVE's sub line says PRACTICE inside the race hour.

**R8. Race screen** (`race.js`, `race.css`, `lib/map.js`, `racelive.cs`, fixtures): findings-pass-3 items 4, 5, 6, 11, 15, and
findings-live-2 item 23's map half (REVIEW's corner ring in ink through map.js).

**P3. Pages and the engine's "last"** (`review.cs`, `perf.cs`, `review*.js`, `review-progress.js`, `rig.js`, `rig.css`, `home.js`,
`races.js`, `races.css`, the review and rig tests): items 1 (the one that matters most), 7, 8, 12, 16, 17, and the PROGRESS axis
form (findings-live-2 16); copy-lint also scans the strings irdash sends to REVIEW.

**D5. Deck** (`plugin.html`, `layout.json`, `keyart.js`, `install.ps1` 1.12.0, deck tests, `src/testdrive.cs`): items 2, 3, 9,
10, 13, 14, ideas B and C, and the patience fix: TdLookup and EnsurePanel wait up to 6 s (re-scan every 300 ms) for iRacing's
search box and panel before giving up (the 22:12 "no search box" under load).

**A1 evidence (2026-12-03 22:54, live):** RACE from a Test Drive ran the AI race wizard to Continue, then "Single Race → Last
Settings" landed on iRacing's My Seasons list (docs/rework/1000x/live-airace-summary-2026-12-03-2254.png), the summary check
refused and irdeck backed out. The Last Settings path no longer reaches a single-race summary on this iRacing build: A1 needs a
live walk of the AI Single Player page with `irdeck-cli uilist` at each step (the lead, Peter away), then the wizard's last
step corrected and the summary check updated.

## 11. Wave 6 (2026-12-04 00:15, from polish/findings-pass-4.md; three builders, paced; A1 stays with the lead)

Decision: from ten minutes before his official race the gold button and the OFFICIAL key lead to the race (OFFICIAL · 7 MIN; in
a Test Drive QUIT · 4:55 quits and opens the series); DRIVE goes grey in that window.

**R9. Race screen** (`race.js`, `race.css`, `lib/map.js`, `racelive.cs`, `sdkreader.cs`, fixtures): items 3, 5, 12, 13 and 14's
race parts (GRID → +/-, QUAL in the grid relative).

**P4. Pages and perf** (`perf.cs`, `review.js`, `review-laps.js` and css, `home.js`, `rig.js`, the tests): items 2, 4 (the page
side), 8, 9, 10, 14's page parts (RIG shows only failures, CHANGE, PRACTICE in caps), and item 6's HOME part (the gold button
from T−10).

**D6. Deck** (`plugin.html`, `layout.json`, `keyart.js`, `install.ps1` 1.13.0, `official.cs` if needed, deck tests): items 4 (the
deck side: SHOW uses the card key's number), 7, 11, 14's deck parts (SOUND, MORE), item 6's deck part (OFFICIAL · 7 MIN, QUIT ·
4:55), item 1's FAILED · SUMMARY on the AI RACE key when irdeck backs out.

## 12. Wave 7 (2026-12-04 03:30, from polish/findings-pass-5.md; three builders, paced; A1 stays with the lead)

Rules of section 5 and the section 8 preface apply (optional fields, PADDOCK_TEST=1, nothing acts on the PC, every .ps1 with
a UTF-8 BOM, tests from guard-stripped copies at BelowNormal). Decisions taken by the lead for this wave:
- MORE goes: THANKS takes MAIN's blank key (7,2), LOCK moves to the QUIT page; no page for two keys.
- One countdown form everywhere: above ten minutes `7 MIN`, under it `4:55`; HOME's hero and its button flip in the same
  second; the deck's OFFICIAL key draws the same form as HOME.
- OUT is the out-lap chip only. A retirement reads `RETIRED · LAP 23` in the hero; `DC` only for a real disconnect; the relative
  and the map keep their rows and numbers.
- The vault never trims a clip under seven days old; the budget counts only what may go; a run that frees nothing logs once.
- The top screen returns to HOME by itself after 30 minutes without a press, and at T-10 before his official race; never while he
  drives or a guest is on.
- RESTART speaks at once: RESTARTING the moment it is pressed, CAR STOPPING while it waits, GETTING IN until he is in the car;
  "Session restarted" goes.
- Ideas D (RACE does the whole AI weekend) and E (AGAIN after a quit) wait for wave 8.

**S2. Journeys and ops** (`src/irdeck.cs` restart, `src/deckrules.cs`, `dash/src/vault.cs`, `dash/src/recaudio.cs`, the Doctor
and the night check's "last race", the watchdog, `statebuilder.cs`, `shell.js` for one banner, the tests): items 2, 3, 5, the
recaudio double count and the log noise of item 12 (AC auto lines only on a change, no taskbar window lines, the vault once per
run, gpsmap once per track), item 1's second half (the watchdog logs the deck's exit and the top screen says DECK RESTARTING
through an optional state field), the Doctor and the phone's "last" use Review.Last(). USER-GUIDE lines 7, 29 and 42 follow.

**P5. Pages and phone** (`shell.js`, `home.js`, `race.js`, `race.css`, `lib/map.js`, `review.js`, `review-laps.js`,
`dash/www/phone/*`, one optional field in `racelive.cs` if his own qualifying time is missing, the tests): items 6, 7, 8, 9,
11, the LAPS axis and the grid relative's own QUAL and the HOME flip of item 12; pass-4 leftovers 4 (REVIEW title in caps) and
13 (out-me keeps the race numbering). USER-GUIDE line 16 follows.

**D7. Deck** (`deck-intro/plugin.html`, `deck/layout.json`, `deck/keyart.js`, `install.ps1` 1.14.0, `build-deck.ps1` if MAIN's
key moves, the deck tests): items 4 and 10, MORE gone (THANKS on MAIN (7,2), LOCK on the QUIT page), pass-4 leftovers 11 (the
track name on one key, no blank third) and 6 (OFFICIAL's face in HOME's form), the SHOW number drawn from the region the test
reads with the picture part of the check. USER-GUIDE line 6 follows.

**Follow-ups found during wave 7 (not yet carded):** `build-irdeck.ps1 -NoDeploy` writes `%TEMP%\ird` from every checkout and
worktree, and five tests load it (airace, deck-behaviour, deck-screens, deckguard, deckpower): a per-checkout build folder
(`<repo>\.build\ird`, ignored) with those tests following. A1's live rehearsal (`irdeck-cli airace start --rehearse`, then
`--rehearse --car "Toyota GR86" --track "Lime Rock Park" --layout "Grand Prix"` for the wizard path) waits for a moment with the
display on and Peter away ten minutes: with the screens off iRacing's web UI ignores most presses.

## 13. Wave 8 (2026-12-04 07:00, from polish/findings-pass-6.md; three builders, paced; E follows D; live acceptance with the lead)

Rules of section 5 and the section 8 preface apply (optional fields, PADDOCK_TEST=1, nothing acts on the PC, every .ps1 with a UTF-8
BOM, tests from guard-stripped copies at BelowNormal; -NoDeploy builds now go to `<repo>\.build\ird`, B1). Decisions by the lead:
- START does the whole AI weekend (idea D): after CmdGo puts him in the practice car it chains the RACE key's body (CmdRaceNowBody) and
  says `done` only in the race car. Qualifying is skipped (he starts last; AI level adapts). `PRACTICE FIRST`, off by default, is the one
  switch, on the AI RACE screen; nothing is asked.
- HOME follows a run it did not start: any mydrive.phase newer than its step time draws the busy word, with or without H.run.
- Damage: a switch Paddock could not read is never shown as set; the key message says `DAMAGE ?` once; the element names go to the log.
- AGAIN · <track> (idea E) is carded after D merges, on D's code. MAIN (7,0) stays blank (a key for nothing is worse than none).
- Item 5 (suites that use the live test hook) is noted, not carded: the hook is the design; the gallery restart it causes is the lead's to
  look at. Idea 3 (gap by lap in REVIEW) waits for per-lap gaps in the telemetry read (wave 9).

**W8-D. One press to the race car** (`src/testdrive.cs` CmdAiraceStart ~985-1000 and the damage switch ~1668, `src/irdeck.cs` only if
CmdRaceNowBody needs a parameter, `src/keymsg.cs` rows, `src/mydrive.cs` the `practice` field, `deck-intro/plugin.html` AI RACE screen
(PRACTICE FIRST key, the phase word under START and MAIN's AI RACE key), `deck/keyart.js` if a face is new, `dash/www/app/pages/home.js`
pick/follow/STEP/STEP_MS only, `install.ps1` 1.15.0, USER-GUIDE lines 30, 42, 80, the tests named in findings-pass-6 idea D, tests for
item 3): idea D in full, items 1 and 3. Opus builder.

**W8-P. Pages** (`dash/www/phone/app.js`, `dash/www/app/pages/race.js` relative rows, `dash/www/app/pages/home.js` hero sub line only,
`race.css`, the tests): item 4 (track by its name, one RACE label, no CLASS row that repeats the result), idea 1 (gap trend
triangles on the relative, closing or opening against the last lap, nothing drawn when nothing changes), idea 2's HOME part (one line
`GR86 · LIME ROCK · LOW · 12 CARS · 15 LAPS` from what Paddock knows: the pick and ai\level.json; a part it does not know is left out,
never guessed). Sonnet builder.

**W8-O. Logs and docs** (`src/irdeck.cs` state command, the uilist dump, `docs/USER-GUIDE.md` 250, `tests/guide-lint-test.ps1`, the
fixture name in docs): item 6 (`state` logs only when the facts change; uilist dumps go to their own file under docs/research), item 7's
line 250 with a guide-lint check on the timed header words, item 8's fixture naming. Sonnet builder.

**W8-E. AGAIN · <track> after a quit** (carded 06:55 on W8-D's merge b02c5a3; `src/testdrive.cs` CmdAirace op `again` and AiFinish's
rescue branch, `src/mydrive.cs` the lastAi* record written on `done`, `dash/src/mydrive.cs` the optional `mydrive.ai {car, track, layout,
at}`, `dash/src/rigstate.cs` allowing `airace again` from /api/do, `dash/www/app/pages/home.js` pick() mode `aiagain` only, USER-GUIDE 80 and
196, the tests named in findings-pass-6 idea E): idea E in full. HOME's gold button reads `AGAIN · LIME ROCK` when the newest drive is a
finished AI weekend under 12 hours old and no session or official race inside ten minutes stands in the way; one press relaunches the
same car, track and settings through Single Race → Last Settings → the Summary's Race, then W8-D's chain to the race car. Opus builder.

## 14. Wave 9 (2026-12-04 10:10, from polish/findings-pass-7.md; three builders, paced; live acceptance with the lead)

Rules of section 5 and the section 8 preface apply. Decisions by the lead:
- The lead's 09:50 and 09:53 rehearsals (findings-pass-7 section 0) pressed Single Race into a paused iRacing app: its renderer idle, its
  frame and its accessibility tree a stale snapshot. irdeck must never press into a paused app: the tree is live only when the app's own
  clock in it is within 5 s of the wall clock; a stale tree gets 10 s to come alive, then a plain stop (IRACING APP PAUSED), never
  UI CHANGED and never a press (also no cleanup presses). No clock in the tree (a login page) is "unknown" and is logged, not a stop.
- A stop word that is hours old is never kept: ai-status.txt is cleared when START or AGAIN begins and on done (item 3).
- A chain that finds no race (plan none or far) is never silent (item 4): phase failed, amber, numbers-and-labels words.
- HOME keeps the busy word while he is driving if a deck-started run is on (the skips happen in the practice car; item 4).
- An AI weekend started from the back shows FROM P20, not a gained triangle (item 5); official races keep the triangle.
- Idea 1 (gap to the leader by lap) is drawn from debrief's positionByLap now; gap to the car ahead waits for field data.
- Idea 2: one grey PB · OPT · FIND line under HOME's gold button for the pick only, never the global best.
- Item 1: AGAIN reaches the deck: the AI RACE screen's START reads AGAIN · <track> under HOME's exact rule, which irdash now computes
  once (mydrive.again) so the deck and HOME cannot disagree; home.js keeps its own copy this wave (the lead unifies after).
- Item 2 and section 4: the gallery continues where it was across restarts; doctor and maps log on change (plus one line a day).
- Item 7 stays noted; item 8 dismissed (one switch language); item 9's RIG 7/7 carded; items 10 and 11 not carded.

**W9-A. irdeck never presses into a paused app** (`src/testdrive.cs` CmdAiraceStart/again, the WaitFor loops, AiCleanup, AiStopWords;
`src/mydrive.cs` ai-status clear; `src/deckrules.cs`/`src/keymsg.cs` chain-end words; `tests/airace-test.ps1`, keymsg, deck-behaviour,
names, session-guards, mydrive): the paused-app rule, the ai-status clear, the chain end words. Opus builder.

**W9-B. Pages** (`dash/www/app/pages/home.js` busy word while driving and the PB · OPT · FIND line, `review.js` gap-to-leader line,
`races.js`/`review.js`/`phone/app.js` FROM P20, `rig.js` RIG READY 7/7, css, `dash/src/debrief.cs` only for a start-position field if the
feed lacks it; tests home, review-card, race-page, phone, format, design-lint, copy-lint, names, shell). Opus builder.

**W9-C. irdash ops and the deck's AGAIN** (`dash/src/gallery.cs` position kept in irdash.ini, `dash/src/doctor.cs` and the maps start
log on change, `dash/src/mydrive.cs` `again {ok, car, track, trackShort, at}` ported 1:1 from home.js aiAgain(), `deck-intro/plugin.html`
AI RACE START reads AGAIN · <track> and presses `airace again` through irdash as HOME does, `install.ps1` 1.16.0, USER-GUIDE 197; tests
deck-airace, deck-render, deck-screens, keys, mydrive, guide-lint, names, bom-lint and the irdash tests). Sonnet builder.

## 15. Wave 10 (2026-12-04 13:25, from polish/findings-pass-8.md; five builders, paced; live acceptance with the lead)

Rules of section 5 and the section 8 preface apply. Decisions by the lead:
- Finding 1 (a PAUSED word on RIG and HOME, a RESTART fix) is NOT carded: the app's pause looks like what happens when its screen is not
  being drawn (the frame irdeck saved at 13:08 is a stale frame too), so it most likely resumes the moment Peter is at the rig; a PAUSED
  word would then be a false alarm in the seconds after he sits down, and the iRacing app is never restarted without his yes. W9-A's
  gate is the protection that matters (seen live 13:07: waited 10 s, pressed nothing). Revisit with irdeck.log's "app tree" lines from
  his next START.
- Finding 2: the add-on update expects the Stream Deck app's own second restart and says done only when the add-on is back and stays;
  the watchdog is quiet for the update (one line names it); the deck shows no face for it (it is dead), the top screen says nothing new.
- Finding 3 (taste): a number appears once on HOME: while GREEN FLAG IN shows the countdown, the gold button reads OFFICIAL over
  series · track with no time (the deck's OFFICIAL key keeps its countdown, it has no big number). MY DRIVES shows five at rest and three
  when the column has other content (a run panel, an AGAIN or FAILED line). The columns sit beside the clock as now; no new panels.
- Finding 4: the pick's line under the gold button is never blank once the pick has a drive: without a gain row it reads
  PB <best or —> · <n> DRIVE(S) from /mydrive all; OPT and FIND only with a gain row.
- Findings 5, 6 and the RACES rip: REVIEW's gap chart labels lap 1 (P20 › P12 when the start position differs by 2 or more) and the end
  (+12.653 at the last point, 3 decimals; axis labels keep one); TIME LOST drops rows under 0.020 s with their map marker and each row
  carries n OF m like the cards; the race card shows the pace pair (mine · field, 3 decimals) when review.cs has it.
- Finding 7: RIG names the seven under RIG READY as one row of short caps words with a dot each, from /health's apps; the mic device
  name is drawn in caps; copy-lint catches mixed case on RIG.
- Findings 8 and 10 and section 2: the gallery logs one line an hour with the count (and a WARN when it did not change for an hour while
  on); ac auto logs on change plus one a day; `tests\live-shots.ps1` becomes the lead's repo tool (every page, the race page via ?race,
  only when the sim is off). The r4/v3 cache signature gets one comment line (W10-C). AI RACE title on the key: dropped. Gap to the car
  ahead, pit rejoin line, hook tests: not this wave.
- Finding 9: guide-lint caps a table cell at 120 words; the START cell becomes a short row plus a list.
- The AGAIN rule has one source: home.js reads /mydrive again and its own aiAgain() goes (W9-C's promise).

**W10-B. The add-on update and the deck's second death** (`dash/src/addon.cs`, `dash/src/deckwatch.cs`; `tests/addon-install-test.ps1`
with `addon-install-main.cs`, `tests/deckwatch-test.ps1`). Today: 11:01:57 stopped, 11:02:00 back, 11:02:01 "connected after 3 s", 11:02:04
gone again, 11:02:18 back; the watchdog logs two "gone" and two "running again" lines and addon.cs says done after the first return. Build:
find why the Stream Deck app exits again (it had run 0 min: its own relaunch after a plugin install is the likely reason; read its log in
%APPDATA%\Elgato\StreamDeck\logs if that helps, never change its files); addon.cs waits up to 40 s for the add-on to connect and stay
connected 5 s before "done" and logs the second exit as part of the update ("addon: Stream Deck restarted itself, add-on back after 17 s");
deckwatch stays quiet while an update is on (one line "watchdog: add-on update in progress" at most) and never starts the app itself
during the window; the /api/addon answer carries the real end. Tests: a fake process that exits twice through the AfterOldAside hook,
the watchdog quiet window, the log lines; addon-install and deckwatch green; irdash compiles with `dash\build.ps1 -NoDeploy`. Opus.

**W10-C. REVIEW numbers that exist but are not drawn** (`dash/src/review.cs` AppendRace: `hit` and `of` per corner, the pace pair if
not already in the race record, one comment at the signature line ~175 that r = LapRules.Version and v = Review.Version; `dash/www/app/
pages/review.js` and `review.css`: the lap-1 label, the end label, rows under 0.020 s dropped with their marker, n OF m on TIME LOST
rows, the pace pair on the race card; `dash/www/app/lib/format.js` only if a formatter is missing; tests `review-test.ps1` with
`review-main.cs`, `review-card-test.ps1`, format, design-lint, copy-lint, names; refreshed pictures tests/shots/rework/review-card-race.png
and review-card-race-from-back.png). Cache: bump `Review.Version` to 4 only if the race record's shape changes. Opus.

**W10-D. HOME: one source, one number, no blank line** (`dash/www/app/pages/home.js`, `home.css`; `tests/home-test.ps1`, design-lint,
copy-lint, names; pictures tests/shots/rework/home-rest.png with five drives and home-again.png from the pretend irdash). Build: (1) delete
`aiAgain()` (home.js:113-130) and read `again` from the state: `act = { again: true, mode: 'aiagain', label: 'Again', car: again.car,
track: again.track, busy: STEP.setup }` when `again.ok`, FAILED still before AGAIN as on the deck; drop the races load if nothing else
uses `H.lib.races`; home-test check 3 becomes "HOME's button follows /mydrive again" (ok true → AGAIN with car · track, ok false → START,
failed + ok → FAILED) plus a code-shape check (no `aiAgain(`, reads `again.ok`). (2) The gold button reads OFFICIAL over series · track
while GREEN FLAG IN shows the countdown; keep the OFFICIAL · 7 MIN form only where the big number is absent. (3) MY DRIVES: five at rest,
three when the column holds a run panel or an AGAIN/FAILED line. (4) gainLine: PB <best or —> · <n> DRIVE(S) from `mydrive.all`'s row
for the pick when there is no gain row; OPT · FIND only with one. Sonnet.

**W10-E. RIG names its seven** (`dash/www/app/pages/rig.js`, `rig.css`; `tests/rig-test.ps1`, copy-lint; picture
tests/shots/rework/rig-seven.png). One row under RIG READY 7/7: UI · DECK · CREWCHIEF · OVERLAYS · LIGHTS · WHEEL · BUTTKICKER, each with
its dot (green ok, amber to look at, red off) from /health's apps, in the small grey label style; the mic device name in caps (text-
transform, the badge stays); a copy-lint rule that RIG's labels are caps. Sonnet.

**W10-F. Quiet logs, the guide cap and the lead's live-shots tool** (`dash/src/gallery.cs` and `logquiet.cs`: one gallery line an hour
"gallery: 30 pictures in the last hour, now r2-065-…" and a WARN when it did not change for an hour while on; `dash/src/ac.cs`: the
"looks with no change" line on change plus one a day; `tests/log-quiet-test.ps1`, `photo-order-test.ps1`; `tests/guide-lint-test.ps1`:
a cell is at most 120 words, and `docs/USER-GUIDE.md` line 81's START cell becomes a short row plus a list under the table; new
`tests/live-shots.ps1`: dot-sources guard.ps1, Assert-RigFree, shoots home, races, review, rig and ?race from http://localhost:8199 over
CDP (tests/tools/cdp-lib.ps1, ports 9499+) into tests/shots/live/, prints the sizes, never presses anything). Sonnet.

## 16. Wave 11 (2026-12-04 15:58, from findings-pass-9.md)

Lead decisions (Peter's rules applied; the finder's text is in `polish/findings-pass-9.md`):
- Finding 1: ignore `/dash/player-profile/` (a headless Chrome profile, 65 MB), the whole of `/dash/data/` (caches irdash rebuilds) and rolled logs `*.log.*`. The six new `dash/maps/*.json` and `overlays/presets/race.json` (the app's own 2026-11-29 upgrade of the preset, widget layout only) are committed by the lead with this section.
- Finding 3: the TIME LOST rows say `10 OF 10 CLEAN` (the laps counted are the clean ones; LAPS alone contradicted the LAP 16 axis).
- Finding 4: the gap axis keeps two ticks but each carries its unit and sign, `+6.3 S` / `+12.7 S`; the end label stays `+12.653` (a time, three decimals). Ticks are gridlines, not times.
- Optimal lap: /api/review already carries `optimal {time 57.694 …}`; it is drawn on the race card next to the best lap (`BEST 58.xxx · OPTIMAL 57.694`), nowhere else.
- Finding 7: `8x` stays everywhere, it is iRacing's own word and Peter reads it daily. What is new is WHERE: one small gold tick per incident lap on the position line. No `8 INC`.
- Gap to the car ahead: a second thin line in the dim tone on the gap chart, its end labelled `AHEAD +0.812`; the leader line keeps its `+12.653`. No hover, the top screen has no mouse.
- Finding 8: a `LAST 5 RACES 108 · 76` line under LAST RACE on RIG (same two figures: AVG FPS and LOW FPS, averaged over the last five races in the black box). No `2 TO CHECK` chip: a count of unnamed things makes him think.
- Finding 9: the WAITING race screen shows the car and track he is about to drive (from /mydrive's pick, or the session when iRacing already knows it) in the top panel. No other words.
- RACES pace vs field: `FIELD +0.026` where the PB chip sits, only on cards that have no PB (PB wins). Same sign as REVIEW's pair (plus = slower than the field average).
- Pages-lint rules: no full stop at the end of a text node; no node over six words unless on the test's allowlist; the one dash `–` (U+2013); `·` the only separator; a lap time has exactly three decimals; label nodes have no lowercase except an allowlist (`x` on incidents, `iR`).
- Not now: the pit rejoin line (no race with a pit yet), fuel per lap from the .ibt (a new .ibt read), the best-lap rank in the field (data unverified), any pruning of the two unnamed recordings (W11-A reports what the housekeeping rule is; nothing is deleted by code).

Cards (each in a worktree cut from main; builders never act on Peter's PC, GET only on the live irdash, `-NoDeploy` builds, PADDOCK_TEST=1 and PADDOCK_KEYMSG_OFF=1 in every runner, never keys-test, never commit exes):

### W11-A (Sonnet, S): hygiene, the doctor's deck lock, the phone flake
Files: `.gitignore`, `dash/src/doctor.cs`, `tests/doctor-test.ps1` (+ a `tests/doctor-main.cs` harness in the pattern of the other `*-main.cs` if none exists), `tests/bom-lint-test.ps1` or a new `tests/ignore-test.ps1`, `tests/phone-test.ps1`.
1. `.gitignore`: `/dash/player-profile/`, `/dash/data/`, `*.log.*` (the `/dash/data/laps/` line becomes redundant; keep or drop). Test: `git check-ignore -q` says ignored for `dash/player-profile/Default/x`, `dash/data/review/x.json`, `irdeck.log.1`, `dash/irdash.log.1`, and NOT ignored for `dash/maps/t1-roadatlanta.json`, `overlays/presets/race.json`, `dash/www/app/pages/home.js`.
2. `doctor.cs`: `FixStreamDeck` and the "gone" counting for the Stream Deck honour `dash\deck-build.lock` exactly as deckwatch/irdash.cs do (reuse that helper; no copy of the age rule). While the lock is fresh: no start, no gone count, one log line at most. Test: fresh lock → nothing started and nothing counted; stale lock → the old behaviour.
3. `tests/phone-test.ps1` section 9: stop the page's own poll timer before installing the mock, print `PhoneApp.db` and `.page` on failure; run the section five times in a row and report the five results.
4. Report only (no code): which housekeeping rule covers `recovered-20261204-013748` (957 MB, no track/car) and the 4-min 0-lap Virginia recording in /api/rec/races, and whether it will ever prune them.
Done: ignore test, doctor test, phone section 9 ×5, bom-lint, names, dead-code green; irdash compiles with `-NoDeploy`.

### W11-B (Sonnet, M): one dash, and a lint over the four door pages
Files: `dash/www/app/pages/home.js` (driveLine uses `F.none`; the em dashes in comments go too), new `tests/pages-lint-test.ps1`. Do NOT edit `review.js`, `rig.js`, `race.js`, `races.js` or their css (other cards own them): when the lint finds a violation there, allowlist it with a `// W11-B: carry to the owner` note and list it in the final report.
The lint renders HOME, RACES, REVIEW and RIG with the fixtures/pretend irdash the existing page tests use (ports 9400+, never 8298/8299), reads every visible text node through `tests/tools/cdp-lib.ps1`, and applies the rules in the decisions above. A source-level rule over `dash/www/app/**/*.js` and `*.css`: no U+2014 anywhere. Bite check: a copy of a fixture with a sentence injected makes the lint fail on exactly that node. Add the suite to the test list the lead's run-suites uses (see how `copy-lint` is registered in `tests/`).
Done: pages-lint green on main's pages (with the allowlist listed), bite check proves it bites, home 373/0, copy-lint, design-lint, names, bom-lint green.

### W11-C (Opus, L): REVIEW finesse — CLEAN, the axis unit, OPTIMAL, incident ticks, the AHEAD line
Files: `dash/src/review.cs` (AppendRace; `Review.Version` 5), `dash/src/debrief.cs` (a public accessor for the incidents if needed, nothing else), `dash/src/field.cs` read (the join), `dash/www/app/pages/review.js` + css, `tests/review-card-test.ps1`, `tests/review-main.cs`, `tests/fixtures/review/card-race.json`.
1. Rows: `n OF m CLEAN`.
2. Gap axis ticks: `+6.3 S` / `+12.7 S`.
3. `BEST 58.xxx · OPTIMAL 57.694` from the `optimal` the answer already has, placed with the pace pair (check first that nothing on the race card draws it already; a v4 answer without it draws nothing).
4. `race.incidents` = [{lap, corner}] from the recorder sidecar debrief.cs reads (lines ~778-791): one small gold tick per incident lap on the position line; several in one lap = one tick. If this race's sidecar has none, the fixture gets two.
5. `race.ahead` = per lap the gap to the car directly ahead at his crossing, from the field file (`vault\field\f*.json`, joined to the race the way field.cs names them); a second thin line in the dim tone on the gap chart, end label `AHEAD +0.812`. When the field file is missing the line is simply not drawn.
Pictures: `review-card-race.png`, `review-card-race-from-back.png`, `review-card-race-limerock.png` regenerated, plus one with the AHEAD line and ticks. The lead looks at them before merging.
Done: review, review-card, design-lint, copy-lint, names, bom-lint green; irdash compiles `-NoDeploy`; the live answer shape documented in a comment at AppendRace.

### W11-D (Opus, M): RIG's last five races, and the WAITING race screen names the drive
Files: `dash/www/app/pages/rig.js` + `rig.css`, `dash/src/perf.cs` (only if the five-race figures are not already in an answer), the race page files under `dash/www/app/pages/` (race.js + css, nothing in review/races/home/rig beyond rig), `tests/rig-test.ps1`, `tests/race-page-test.ps1`, their fixtures.
1. RIG: under `LAST RACE 114 AVG FPS · 79 LOW FPS` one more line `LAST 5 RACES 108 · 76` in the dim tone (the same two figures averaged over the last five races the black box holds; fewer than five → `LAST n RACES`; none → no line). No chip, no count of things to check.
2. Race screen WAITING state: the top panel carries the car and track names (short forms) from /mydrive's pick, or the session when iRacing already knows them. Nothing else changes; the empty panels stay empty.
Pictures: `rig-last5.png`, `race-waiting.png`. Done: rig 329+/0, race-page green (it takes ~5 min), design-lint, copy-lint, names, bom-lint green; irdash compiles `-NoDeploy`.

### W11-E (Sonnet, M): RACES cards say how he paced against the field
Files: the C# file that answers `/api/rec/races` (grep for the route; NOT `review.cs`, W11-C owns it: read the review cache files under `dash/data/review/` with a small helper in the route's own file), `dash/www/app/pages/races.js` + css, `tests/races-page-test.ps1`, its fixtures.
Each race in the answer gains `pace {mine, field}` when a review cache matches it (join by start time within two minutes; no match → no key). The card shows `FIELD +0.026` where the PB chip sits, only when the card has no PB chip; three decimals, sign as REVIEW (plus = slower). Fixture: one card with PB (chip unchanged), one with pace only, one with neither.
Picture: `races-field.png`. Done: races-page green, design-lint, copy-lint, names, bom-lint green; irdash compiles `-NoDeploy`.

## 17. Wave 12 (2026-12-04 18:50, from findings-pass-10.md and the 18:27 live race picture)

Lead decisions (the finder's text is in `polish/findings-pass-10.md`; the live race picture is `tests/shots/rework/race-live-roval-182723.png`):
- Fixed on main before the wave (6790751): the app's `lib/map.js` asked `/trackmap` without the track's name and the server threw on the null when it fell back to iRacing's own drawing, so every track without a telemetry map had no map since D2 (the 18:23 Charlotte Roval race showed `Map not available`). `Json.Str` takes a null, `race.js` hands the map the display name. Deploy waits for the sim to be off.
- Finding 4: recordings with no laps get a `NO LAPS 16 · 7.4 GB` chip in SELECT that ticks them all (not kept, not shared); DELETE is the one that exists (trash, UNDO, 14 days). Automatic trash would break the rule that nothing removes a race by itself: asked Peter, not carded.
- Finding 3: the minus U+2212 is the sign of a negative number (`iR −42`, `−41.814`); the en dash U+2013 is the one dash for none and ranges. The pages lint says so in its header and treats buttons and tabs as labels by tag.
- Finding 2: AHEAD leaves the gap chart for its own 28 px strip under the axis labels, its own scale (0 at the bottom, the largest gap rounded up to a whole second at the top), one thin dim line, `AHEAD +5.176` at its right end. The head row loses the dashed key. Position and gap lines never meet it.
- Finding 8: `BEST 58.571 · P10 OF 20` with `FASTEST 58.085` beside OPTIMAL, from the field log's best laps; `Review.Version` 6. A v5 answer draws nothing new.
- Live RACE screen (18:27 picture, AI race qualifying at Charlotte Roval): `QUALIFYING · 1438 MIN` is iRacing's no-limit session time (a day or more); over 12 hours left shows no time, the lap count when the session has one, else the session word alone. `Map not available` becomes the label `NO MAP` (rare now). The delta `0.0` with no reference lap shows the none dash, not a number.
- Log question 2: a changed screen layout acts only after it has held for 3 s; a layout with one screen never moves the dashboard; the log line reads `moved dashboard to 0,0 1920x1080`.
- Findings 5-7 and log question 1: the UI dot is grey (tone none) while the sim is live or starting; the LAST 5 figures sit under AVG FPS and LOW FPS in the dim tone with `LAST 5` at the left; no `PB –` part under DRIVE (the line is `1 DRIVE`); the RESTART RACE refusal reads `NO RACE · GET IN`.
- Not now: passes by corner (the field log sees 3 passes for 9 places gained, unexplained), fuel per lap, SPREAD, INCIDENTS COST (next pass, if REVIEW has room under the strip), the pit rejoin line (no race with a pit), RIG's bottom third, the two old drawing-alignment failures in `iracing-maps-test` (Virginia North, Sebring Club: data, not in run-all).

File ownership (no two cards touch the same file): A races.js/races.css/races-page test; B review.cs/review.js/review.css/review tests and fixtures; C pages-lint test; D gallery.cs/irdash.cs KeepDash/gallery test; E rig.js/rig.css/home.js/irdeck.cs (one line)/rig, home and keys tests; F race.js/v2 race.css/race-page test.

### W12-A (Sonnet, S): NO LAPS chip in SELECT on RACES
Files: `dash/www/app/pages/races.js`, `dash/www/v2/races.css` (or the app's races css, whichever holds `.chip`), `tests/races-page-test.ps1`, `tests/tools/races-v2-fixture.ps1`.
In SELECT mode, beside the existing `All shared` chip (`selectShared`, the pattern at races.js ~394), a chip `NO LAPS n · x.x GB` that ticks every card with `laps == 0` that is not kept and not shared (n and the size summed over those cards; the size from the item's bytes field, one decimal GB, `MB` under 1 GB). Hidden when n is 0. Pressing it twice unticks them. The existing DELETE does the rest. Test: a fixture with three zero-lap cards (one kept) and one normal card: the chip says `NO LAPS 2 · …`, two cards ticked, the kept one not, DELETE enabled; a fixture with none hides the chip. Picture: `races-nolaps.png` (SELECT mode, chip visible, two cards ticked).
Done: races-page, pages-lint, design-lint, copy-lint, names, bom-lint green.

### W12-B (Opus, M): REVIEW's AHEAD strip and the best-lap rank
Files: `dash/src/review.cs` (AppendRace, Version 6), `dash/www/app/pages/review.js`, `dash/www/app/pages/review.css`, `tests/review-card-test.ps1`, `tests/review-test.ps1`, `tests/review-main.cs`, `tests/fixtures/review/card-race.json`.
1. The AHEAD strip: the dashed line and its swatch leave the gap chart and the head row. Under START / LAP 16 a 28 px strip, own scale (0 at the bottom, ceil(max gap) seconds at the top), one thin line in the dim tone, broken on laps he led, `AHEAD +5.176` right-aligned at its end in the same tone. The strip is absent when `race.ahead` is empty or every value is null. The card's total height must still fit the fullest fixture (three rows + clean air + BEST row + the strip): shrink the chart by the strip's height if needed, never the map.
2. `race.bestRank {rank, of, fastest}`: his best lap's rank among the cars in his class from the field log (`vault/field/f*.json`, `cars[].rb` best lap, `mi` his index; join through `RaceField.LogFor` as `ahead` does), `fastest` the quickest best lap in his class. Drawn as `BEST 58.571 · P10 OF 20` on the BEST row and `FASTEST 58.085` where OPTIMAL sits when there is no optimal, else after it (`OPTIMAL 57.694 · FASTEST 58.085`); absent when there is no field log. `Review.Version` 6; the sig changes so caches rebuild.
Tests: review-main asserts rank 10 of 20 and fastest 58.085 from a fixture in the real field file shape; review-card asserts no AHEAD point shares a y within 6 px of any position point (compute from the drawn paths), the strip's label text, the BEST row text, and that a v5 fixture without bestRank draws no rank. Pictures: `review-card-race.png`, `review-card-ahead-strip.png`, `review-card-full.png` (fullest fixture, nothing clipped).
Done: review, review-card, pages-lint, copy-lint-offtrack, design-lint, copy-lint, names, bom-lint, dead-code green; irdash compiles `-NoDeploy`.

### W12-C (Sonnet, S): the pages lint treats buttons and tabs as labels by tag
Files: `tests/pages-lint-test.ps1` only.
Any text node inside `button`, `[role=tab]`, `[role=button]`, `.btn`, `.tab` is a label by tag, so it must render in capitals (computed `text-transform: uppercase` or the text itself in capitals); the 60-percent rule stays for other nodes. The header states the glyph rules: U+2013 the one dash (none, ranges), U+2212 the minus of a negative number, U+2014 never. Bite check: a fixture button with `text-transform: none` and the text `Copy link` fails on exactly that node; the same button with the CSS rule passes. Keep `-Dump`. Registered already.
Done: pages-lint green on main's pages (0 allowlisted cases), the bite check in the suite's own output.

### W12-D (Opus, S): screen layout changes settle for 3 s before anything moves
Files: `dash/src/gallery.cs` (`WhyNot`'s screens and layout reasons, `StartShow`), `dash/src/irdash.cs` (`KeepDash`, `DashScreenFound`, `PlaceDash` log line), `tests/gallery-test.ps1` (and the C# harness it compiles, if any).
A screen layout that differs from the last good one is acted on only after it has read the same for 3 s (one shared rule, a small static class or method both callers use, not two copies). A layout with one screen never moves the dashboard (the race screen comes back where it was). The log line is `moved dashboard to 0,0 1920x1080` (no .NET Rectangle text). Test: a layout that flips for 2 s causes no stop and no move; one that holds for 4 s causes one stop and one start and no dashboard move when it is a one-screen layout. Fast-forward your worktree to main first (6790751 touched irdash.cs).
Done: gallery, deckwatch, names, bom-lint, dead-code green; irdash compiles `-NoDeploy`.

### W12-E (Sonnet, S): small words on RIG, HOME and the restart key
Files: `dash/www/app/pages/rig.js`, `dash/www/app/pages/rig.css`, `dash/www/app/pages/home.js`, `src/irdeck.cs` (line ~1366, the refusal words only), `tests/rig-test.ps1`, `tests/home-test.ps1`, `tests/keys-test.ps1` (the expected words only; do not run it).
RIG: `seven()` gives the UI dot tone `none` while the sim app's state is `live`, `starting` or `loading`; the LAST 5 figures move under the AVG FPS and LOW FPS columns as a second row in the dim tone, `122` under `114`, `97` under `79`, the words `LAST 5` at the left of that row (no `LAST 5 RACES` line). HOME: with no PB for the car and track the line under DRIVE is `1 DRIVE` (no `PB –`). irdeck: `Refuse("restartrace: no session is running - nothing to restart (GET IN starts one)", "NO RACE · GET IN")`. Tests: rig-test fixtures (sim live + ui off: headline READY, UI tone none; the LAST 5 row's column alignment by x), home-test fixture with no pb (`1 DRIVE`), keys-test expectation updated (the lead runs keys-test and build-irdeck). Pictures: `rig-last5.png`, `home-nopb.png`.
Done: rig, home, pages-lint, design-lint, copy-lint, names, bom-lint green.

### W12-F (Sonnet, M): the live RACE screen in an AI race (the 18:27 picture)
Files: `dash/www/app/pages/race.js`, `dash/www/v2/race.css`, `tests/race-page-test.ps1` (and its fixtures under `tests/fixtures`).
1. The session time: when the time left is over 12 hours (iRacing's no-limit sessions report a day or more) the head shows no time; the lap count when the session has one (`LAP 3 OF 12` as the race already does); else the session word alone (`QUALIFYING`).
2. The map's fallback words are the label `NO MAP` (lib/map.js `say(...)` is the writer; if the text lives in map.js, change it there, it is one string; tell the lead).
3. The delta figure at the bottom right of the lap panel shows the none dash until there is a reference lap; never `0.0`.
4. While you are there: any other sentence, one-decimal time or lowercase label the picture shows in the lap panel and the relative (the first column of dashes is fine).
Tests: race-page fixtures for a no-limit qualifying (head text `QUALIFYING`, no MIN), a timed race (unchanged `… MIN`), a lap-count race, no reference (dash), and a reference (three decimals). Pictures: `race-quali-nolimit.png`, `race-noref.png`.
Done: race-page, pages-lint, copy-lint-offtrack, design-lint, copy-lint, names, bom-lint green.

## 18. Voice (2026-12-04 20:20, Peter: "I want voice dictation ... a really good cheap model in the back end, definitely not Claude ... say I want to do this race here or that ... really easy and intuitive")

The idea in one line: one deck key, TALK. Peter speaks; the top screen shows what Paddock heard and what it will do; three seconds later it does it (or at once for the harmless ones); Windows' own voice says it back. Nothing to type, nothing to pick.

Lead decisions:
- Capture: irdash records the mic (the RIG page's MIC setting, else the default) with `vault\bin\ffmpeg.exe` (the recorder already uses it; dshow, 16 kHz mono wav in %TEMP%\paddock-voice.wav). Listening starts on the TALK press and ends on a second press, 1.2 s of silence after speech, or 15 s. While listening the top screen shows `LISTENING` with a level bar (the keymsg word path); the deck key shows the same word.
- Understanding: ONE request to a cheap cloud model with the audio and a short system prompt, answer in JSON: `{"heard": "...", "intent": "...", "args": {...}, "say": "..."}`. Providers, both implemented, picked by the key: OpenAI (`voice_key=sk-...`, chat completions with input_audio, model `gpt-4o-mini-audio-preview` by default) and Google Gemini (`voice_key=AIza...`, generateContent with inline audio, model `gemini-2.5-flash` by default). `voice_model=` overrides. The key lives in `dash\irdash.ini` only (never in logs, never in git: the ini is already ignored? check; if not, the key goes in `dash\voice.key`, ignored like `dash\yt\*`). No key: the TALK press says `VOICE · KEY NEEDED` on the top screen and the RIG page shows a VOICE row with the same words; nothing else happens.
- The prompt names what he can say and the exact names to answer with: his cars and tracks with layouts from MyDrive's lists (`/mydrive/lists`: cars, tracks, recent), the kinds (practice, race, AI race), the pages (home, races, review, rig), and the actions below. The model must answer with names from the list or `unknown`. Temperature 0, max 200 tokens, 20 s timeout; a failure shows `VOICE · NO ANSWER` (and the reason in the log, never the key).
- Intents (first set), each through the SAME paths the deck keys use (so every guard applies: never while he is on track, the Sdk.RealBusy and deckguard rules):
  - `drive {kind, car, track, layout}`: set the MyDrive pick (the existing car / track / kind setters), show `DRIVE · PRACTICE · GR86 · ROAD AMERICA` for 3 s, then START (what the deck's DRIVE key does). A TALK press inside the 3 s cancels (`CANCELLED`).
  - `show {page}`: the top screen page (home, races, review, rig; `replay` = the REPLAY live screen if it has a command; else unknown).
  - `getout`, `restart_race`, `again` (drive the last thing again), `volume {up|down}`, `spotter {up|down|off}` (only where a deck key exists with the same command; map by the key exe's command, do not invent).
  - `highlights` / `share` of the last race = the RACES card's existing actions (if they are one /api/do call each; else unknown for now).
  - `unknown`: `DIDN'T CATCH THAT` and the heard words in the dim tone under it, 6 s.
- Saying it back: Windows' own voice (System.Speech.Synthesis, no install; the GAC assembly, add the `/r:` to `dash\build.ps1`), the `say` text from the model trimmed to 12 words, e.g. "Road America, GR86, practice. Starting." `voice_speak=0` turns it off; muted automatically while he is in the car (CrewChief owns the sound then).
- Words on screen: labels, not sentences, caps, the dot separator; the heard text is the one exception (his own words, dim, one line, cut at 60 characters).
- Logs: `voice: heard "race at road america in the gr86" -> drive practice GR86 Road America (1.8 s)`; never the key, never the audio path's contents.
- Cost guard: at most one request per press, no retries, the wav deleted after the answer; the RIG VOICE row shows `VOICE · OPENAI` / `VOICE · GEMINI` / `VOICE · KEY NEEDED` / `VOICE · OFF`.
- Not now: wake words (the mic would be always on), free-form questions ("how was my last race": later, with the review data in the prompt), TTS of race data, any local model.

### W13-V1 (Opus, L): irdash voice core
Files: NEW `dash/src/voice.cs` (allowed for this card; add it to `$src` in `dash/build.ps1` and the System.Speech reference), `dash/src/irdash.cs` (one `/api/do` case `talk` with argument `toggle|cancel|status`, and `/api/voice` GET for the state `{state: off|ready|key|listening|thinking|confirm|done|failed, heard, plan, say, provider}`), `dash/src/rigpage.cs` or the RIG state (the VOICE row's words), `dash/www/app/pages/rig.js` + `rig.css` (one VOICE row under MIC: the words above, no button), `tests/voice-test.ps1` + `tests/voice-main.cs` (compile voice.cs's pure parts with csc as doctor-deck-main does), `tests/fixtures/voice/*` (a 1 s 16 kHz wav, three model answers as JSON: drive, show, unknown), `docs/USER-GUIDE.md` (one short section: "TALK: press, speak, it shows and does it; press again to cancel").
Rules: everything in the decisions above. Mock seams for the tests (PADDOCK_TEST): `voice_capture=file:<wav>` skips ffmpeg and uses the file; `voice_url=http://127.0.0.1:829x/...` points the request at the test's pretend backend (the test runs its own HttpListener on 8298 or 8299, answering a fixture per request); `voice_speak=0`. The dispatcher in test mode logs the /api/do calls it would make (`voice: would do car=..., track=..., start`) instead of pressing anything, the same way other tests avoid live actions.
Tests: the prompt holds his cars and tracks from a MyDrive lists fixture; OpenAI and Gemini request bodies are shaped right (audio base64, model, temperature 0, the key in the header or the query, never in the body for OpenAI); the drive answer sets the pick and plans START after 3 s and a `talk cancel` inside 3 s plans nothing; show → page; unknown → DIDN'T CATCH THAT with the heard words; no key → KEY NEEDED and no request made; a 20 s timeout → NO ANSWER; the key never appears in the log; the wav is deleted. Picture: the RIG page with the VOICE row (`rig-voice.png`), the top screen word (`voice-word.png`) through the shell the keymsg test uses.
Done: voice, rig, pages-lint, design-lint, copy-lint, names, bom-lint, dead-code green; irdash compiles `-NoDeploy`.

### W13-V2 (Sonnet, S): the TALK key
Files: `src/irdeck.cs` (a `talk` command: GET `/api/do?c=talk&a=toggle`, the top-screen word comes from irdash; rc 0; the refusal words `VOICE · KEY NEEDED` pass through from irdash's answer), `keys/` (the TALK key exe follows how the other key copies are made by `build-irdeck.ps1`: add the name where the list of key copies lives), `build-deck.ps1` (one TALK key on the MAIN page, a microphone glyph in the existing icon style, placed where the lead's deck layout rules put a new action key: read the layout rules in the file's header and `docs/rework/PLAN.md`'s deck section; do not move other keys), `tests/keys-test.ps1` (the talk command's dry form), `tests/deck-layout-test.ps1` / `deck-render-test.ps1` (the key renders, the label is TALK), `docs/USER-GUIDE.md` key table (one row). Do not run keys-test or build-irdeck or build-deck (the lead does); render the key picture with the deck-render test's existing renderer (`deck-talk.png`).
Done: deck-layout, deck-render, deck-polish, names, bom-lint green; irdeck's source compiles (the lead builds).

## 19. Wave 13 (2026-12-04 20:35, from findings-pass-11.md; small cards, one Sonnet builder each)

Lead decisions (the finder's text is in `polish/findings-pass-11.md`):
- The 18:23 Charlotte session was a practice (99 s) and a lone qualify (192 s) with no laps, not a race: REVIEW keeping Lime Rock is right; nothing to card.
- Finding 3: `tests\run-all.ps1` registers 42 of 158 test files and last ran in October. Every `tests\*-test.ps1` is either registered or named in a live/manual list with its reason; run-all says `registered N of M`; a `-List` switch prints the plan without running.
- Finding 4: the two drawing-alignment failures are a start-point offset (Virginia North 2.5 % of a lap, Sebring Club 7.5 %); the test fits the best start shift and prints it; a shift over 1 % is an info line. Whether `FromIracing` must apply the shift when the drawing is the map in use is the next pass's question (report the offsets for every track that has both).
- Finding 5: RIG's big figures go flush left with LAST RACE and SMOOTH; `LAST 5` trails the second row in the dim tone (after the voice core lands, it owns rig.js now).
- Plain words: perf.cs's "N things to look at on the Performance page." names a page that is now PC DETAIL and reads like a second count beside the Doctor's "0 to look at"; it becomes `N to check on PC DETAIL` (no full stop; "to look at" stays the Doctor's own word). The phone's toast "Not while a session is on." becomes the label `NOT NOW · SESSION ON`; the builder fixes every other toast with a full stop or a sentence the same way and lists them.
- Housekeeping: the two untracked telemetry maps (Charlotte Roval 2025, Road America 2026 west) are committed like the other sixteen.
- Peter's open call (asked, not carded): recordings with 0 laps under 5 minutes and no kept clip to the trash by themselves (18 files, 7.5 GB).

### W13-A (Sonnet, S): run-all knows every test
Files: `tests/run-all.ps1` only (and its self-test lines inside it).
Every `tests\*-test.ps1` is registered or listed in `$live` with a one-line reason (starts the real sim, clicks the iRacing app, puts windows on the screens, runs the key exes, needs Peter away: read each test's header and its guard use, `-NeedAway`, `Enter-TestLock`, `-Live`, `-PeterIsAway`). Order: the fast lints first (bom-lint, names, design-lint, copy-lint, pages-lint, dead-code, guide-lint), then the page suites, then the long ones; `gallery -StaticOnly`, `race-page` as it is. Prints `registered N of M (K live or manual: ...)` at the start; `-List` prints the plan and exits 0 without running anything. The self-test asserts: no test file unaccounted for, no name twice, every registered file exists. Do NOT run the whole suite (hours); run `-List` and the self-test, and one short registered suite to prove the runner still runs.
Done: `run-all -List` lists 158 accounted for, the self-test lines green, names, bom-lint green.

### W13-C (Sonnet, S): the drawing test fits the start point
Files: `tests/iracing-maps-test.ps1` only.
For each track with both a drawing and a telemetry map, fit the drawing at the best start shift (0.5 % steps over the lap, the smallest rms wins), print `start offset n.n %` in the check's words, pass when the fitted rms is under 40 m, and print an info line when the shift is over 1 % (the drawing's zero differs from iRacing's lap-percent zero). The report lists every track's offset so the lead can decide whether `FromIracing` must apply it.
Done: iracing-maps 24+/0 (the two data failures become passes with their offsets shown), bom-lint, names green.

### W13-D (Sonnet, S): plain words in the Doctor's frame-rate line and the phone's toasts
Files: `dash/src/perf.cs` (line ~176), `dash/www/phone/app.js` (toasts), the tests that cover them (grep the texts under tests\; `tests/phone-test.ps1`, the perf words test).
perf.cs: `N to check on PC DETAIL` (no full stop, one or many the same). Phone: `NOT NOW · SESSION ON`, and every other toast with a full stop or more than six words becomes a label the same way (list each before/after in the report). Tests follow; the phone test's section 9 flake rule from W11-A stays.
Done: phone, perf words test, pages-lint, copy-lint, names, bom-lint green; irdash compiles `-NoDeploy`.

### W13-B (Sonnet, S, after W13-V1 merges): RIG figures flush left
Files: `dash/www/app/pages/rig.js`, `rig.css`, `tests/rig-test.ps1`.
The big AVG and LOW figures share the left edge with LAST RACE and SMOOTH; the second row keeps `122` under `114` and `97` under `79`; the words `LAST 5` trail that row in the dim tone. Picture `rig-last5-flush.png`; the test asserts the left edges by x.
Done: rig, pages-lint, design-lint, names, bom-lint green.

## 20. Wave 14 (2026-12-04 21:35, from findings-pass-12.md; voice first)

Lead decisions:
- Voice must be safe before it is clever: nothing moves until the 3 s window ends; a cancel stops the speech; while a session is on, drive / restart_race / again answer NOT NOW · SESSION ON (getout, volume and spotter still work: they are the in-car keys); listening is press to start, press to stop, 10 s cap, no silence rule (it never fires in a loud room); the mic's peak level goes in the log line; a capture that is silence or noise by level sends nothing (DIDN'T CATCH THAT at once).
- Prompt v2: a text part with his lists, three short examples (a drive, a page, a mishear), restart_race and again as two intents with their meaning, "answer unknown for noise or silence", JSON only; the same prompt for both providers.
- Words: 401/403 VOICE · KEY WRONG; 402/429 VOICE · NO CREDIT; KEY NEEDED stays (it says what is missing).
- The key's way in: PASTE KEY on RIG's VOICE row. Peter copies the key on any device, presses the button; irdash reads the PC clipboard once on its UI thread, keeps the text in dash\voice.key only when it looks like a key (sk- or AIza, no spaces, 20 to 200 characters), clears nothing else, never logs or answers the key, and the row shows OPENAI or GEMINI. A press with no key on the clipboard shows NO KEY ON CLIPBOARD for 6 s. (dash\voice.key is ignored by git: check, add if not.)
- REVIEW: LEADER as the gap end label when he is P1 at the end; the strip's label LED FROM L10, or LEADER when he led every lap; never – or +0.000. BEST keeps its rank (P20 OF 20 beside a win is the insight: he won on racecraft, not pace) and FASTEST gains the gap: FASTEST 1:22.751 · +1.748.
- Recorder: a duplicate incident cut in the same second never blocks the session file; a session whose file is missing still gets its car and track from the .ibt (no more nameless recovered-* cards); library kept means one thing (his SAVE press or the keep-for-good rule, named the same in the log and the JSON).
- Not now: the LISTENING level bar, SPREAD, INCIDENTS COST, the LAST 5 word order.

### W14-A (Opus, M): voice safe and clean
Files: dash/src/voice.cs, tests/voice-test.ps1, tests/voice-main.cs, tests/fixtures/voice/*. Rules: the decisions above (window, cancel, session guard, 10 s press-to-press, peak level, prompt v2, KEY WRONG / NO CREDIT). Tests: a cancel inside 3 s leaves the MyDrive pick untouched and stops the speech (the speak call is a seam that records); with the sim state live, drive answers NOT NOW · SESSION ON and nothing is pressed while getout still is; a 10 s cap; a silent wav sends no request; 401 and 429 fixtures show their words; the prompt text contains the examples and the noise rule. Pictures: voice-notnow.png (the top-screen word).
Done: voice, rig, pages-lint, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W14-B (Opus, M): PASTE KEY on RIG
Files: NEW dash/src/voicekey.cs (allowed; add to build.ps1 $src), dash/src/irdash.cs (one /api/do case voicekey, a=paste), dash/src/rigpage.cs (the row's state), dash/www/app/pages/rig.js + rig.css (the PASTE KEY button on the VOICE row, hidden once a key is kept; the NO KEY ON CLIPBOARD word), tests/voicekey-test.ps1 (+ a harness), tests/rig-test.ps1, .gitignore (dash/voice.key if missing), docs/USER-GUIDE.md (two lines). Clipboard: read on irdash's UI thread (the SynchronizationContext irdash keeps for its forms; see how Post(ui, ...) is used in irdash.cs), text only; the key is written with no BOM and no newline; the voice core already reads dash\voice.key when voice_key is empty. Tests: a fixture clipboard seam (PADDOCK_TEST: voicekey_clip=<text>) with an sk- key, an AIza key, a sentence, empty: the file is written only for the two keys, the answer names the provider, the key never appears in the log or any answer. Picture: rig-pastekey.png.
Done: voicekey, rig, pages-lint, design-lint, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W14-C (Sonnet, S): REVIEW leader words, the gap to fastest, one phone line
Files: dash/www/app/pages/review.js, review.css if needed, tests/review-card-test.ps1, tests/fixtures/review/*, dash/www/phone/app.js (line ~669 to a label), tests/phone-test.ps1. Rules: LEADER / LED FROM L10 / LEADER-every-lap as decided; FASTEST 1:22.751 · +1.748 (his best minus the fastest, three decimals, plus sign). Tests: a fixture where he leads from lap 10, one where he leads every lap, one where he never leads (unchanged words). Pictures: review-card-leader.png.
Done: review-card, phone, pages-lint, copy-lint-offtrack, design-lint, names, bom-lint green.

### W14-D (Opus, M): the duplicate incident cut and the nameless session
Files: dash/src/recorder.cs, dash/src/library.cs, their tests (tests/recorder-test.ps1 or the nearest; tests/library-test.ps1 or races-page fixtures), nothing else. First read the evidence: irdash.log around 20:26 to 20:36 today (recorder start, cuts at 20:30:50, the session end, the 21:04 restart's recovered-* line), the vault folders for that session, and today's /api/library items (the recovered-20261205-012701 item: 0 laps, no car). Then: two cuts in the same second produce two clips or one, but the session file is always written at the end; a session with no file still gets car, track and date from the .ibt; kept has one meaning in the log and the JSON. Tests: a pretend session with two cuts in one second ends with its file; a nameless session is named from an .ibt fixture header. Report the cause you found with line numbers.
Done: recorder/library suites, races-page, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W14-E (Opus, M, added 21:50): the gallery's idle cost
Files: dash/src/gallery.cs, tests/gallery-test.ps1 (part 0 and the static part only), a harness under tests/ if needed. The guarded run at 21:25 (STATUS 21:45) measured: off 4.94 % of one core, hidden 4.14, showing and still 6.98, crossfading 9.04. A still picture must cost under 1.0 point over off and a crossfade under 4.0. Find what Evaluate() does every 0.6 s while showing (gallery.cs:646) that costs about 2 points: read every call on that path (the sim check, the foreground and z-order checks, FindSides / Screen.AllScreens, ScreenSettle.Key, any Process enumeration, any window repaint) and reason about cost; make the expensive call cheap (cache what cannot change within a second; enumerate processes at most once a second and only by name; never repaint a still picture) or less frequent without losing the 2 s "sim appeared" reaction. In test mode (PADDOCK_TEST=1) log the per-tick Stopwatch cost once a minute ("gallery: tick 0.3 ms avg, 2.1 ms max") so the lead's next guarded run shows the numbers. Tests: part 0 / static checks that the per-tick path does not call the expensive API more than once a second (a counter seam), and that the still picture is not repainted by the tick. The window part and the CPU checks are the lead's guarded run; say so in the report with the numbers you expect.
Done: gallery -StaticOnly and -SettleOnly, deckwatch, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W14-F (Sonnet, S, added 22:05): RACES shows EXPORT MISSING again
Files: dash/www/app/pages/races.js, the RACES css if a chip style is missing, tests/races-page-test.ps1, tests/tools/races-v2-fixture.ps1, tests/recorder-safety-test.ps1 (its last check reads the old dash\www\v2\races.js and a recorder.cs pattern with s.Id that is now r.Id: point it at the app's races.js and the current pattern). The recorder marks a race whose exported video is no longer in Videos\Paddock with exportMissing true and note "export missing" (recorder.cs ~2184); since D2 the app's RACES page shows nothing for it. Rule: a chip EXPORT MISSING in the warning tone where the ON YOUTUBE / SHARE FAILED chips sit (the same slot, the same size), nothing else changes; the card stays selectable. Test: a fixture item with exportMissing true shows the chip, one without does not; recorder-safety's check passes against the app page. Picture races-export-missing.png.
Done: races-page, recorder-safety, pages-lint, design-lint, copy-lint, names, bom-lint green.

## 21. Wave 15 (2026-12-04 22:00, from findings-pass-13.md)

Lead decisions:
- The guide tells the truth about TALK (press, speak, press again; it stops by itself at 10 s) and names every new word once (NOT NOW · SESSION ON, KEY WRONG, NO CREDIT, PASTE KEY, NO LAPS, EXPORT MISSING, LEADER, LED FROM, FASTEST); PC DETAIL replaces the Performance page's name; the RIG listing gains the VOICE row; TALK OVER IT keeps one name. voice-test and voicekey-test join run-all (offline).
- The TALK key becomes a live key in the add-on: TALK, LISTENING with the seconds left in red, THINKING, KEY NEEDED amber, from /api/voice; the press still goes through irdash's talk toggle; the three add-on sentences become labels (TALK / SHARED, MIC MUTED, FILMED). Add-on $ver bump; the lead installs it (tools\addon-update.ps1) with the sim off.
- Voice gains share, highlights and watch of the last race (raceshare, raceshare :h, racewatch on /api/library's first race), through the 3 s window and the session guard; a YouTube sign-in check for share; DIDN'T CATCH THAT when there is no race. Words: SHARE · LAST RACE, HIGHLIGHTS · LAST RACE, WATCH · LAST RACE.
- REVIEW: no gap ticks and one LEADER when the largest gap is under 0.5 s; the FASTEST pair is omitted when best minus fastest is under 0.0005; the right edge holds "+12.456".
- RIG: LAST 5 sits 24 px after the second figure (at most 32 px), same baseline, dim; a main-view tab-stop test (at most 7 with a key, 8 while PASTE KEY shows; the header says so). HOME: each MY DRIVES race row carries the iRating change (iR +41) after FROM Pn, from the library; the three upcoming rows share one size.
- Logs: one "named from its telemetry file" line per session; the pack thumbnail line without the empty place.
- Pit keys: Peter's call (asked in the chat, not carded). The LISTENING countdown bar and the tones: next pass.

### W15-A (Sonnet, S): the guide and run-all
Files: docs/USER-GUIDE.md, tests/run-all.ps1, tests/guide-lint-test.ps1 if a rule needs it. Rules above; the guide's 120-word cap per section stays. Test: run-all -List accounts for all 160 files and its self-test passes; guide-lint green.
Done: run-all self-test, guide-lint, names, bom-lint green.

### W15-B (Opus, M): TALK as a live key, and the add-on's three sentences
Files: deck-intro/plugin.html, deck-intro/install.ps1 ($ver bump), deck/layout.json (TALK as plugin live what talk), build-deck.ps1 only if the layout needs it, tests/deck-layout-test.ps1, tests/deck-render-test.ps1, tests/deck-behaviour-test.ps1 if it lists live keys, docs/GLOSSARY.md if a word changes. Rules: the live key reads TALK; LISTENING with the seconds left (10, 9, ...) in red while /api/voice says listening; THINKING while thinking; KEY NEEDED amber while key; the press calls irdash's talk toggle as the exe key did (same guard: 1.5 s repeat); with irdash down the key still reads TALK and a press does nothing harmful. The three sentences become labels: TALK / SHARED (COMMENT. and SHARE COMMENTARY), MIC MUTED (MIC SILENT / MUTED?), FILMED (EVERY DRIVE IS FILMED). Tests: the state words from a fixture /api/voice; the layout and render suites; a picture deck-talk-live.png (LISTENING 7).
Done: deck-layout, deck-render, deck-polish, deck-behaviour (static parts), names, bom-lint green; the lead installs the add-on.

### W15-C (Opus, M): voice share, highlights and watch
Files: dash/src/voice.cs, tests/voice-test.ps1, tests/voice-main.cs, tests/fixtures/voice/*. Rules above; the intents join the prompt's list with one line each; MakePlan maps them; the plan words as decided; the last race from /api/library's first race item (read through the same in-process path the pages use, not HTTP to itself if a method exists); a share needs the YouTube tile's signedIn (else VOICE · NOT SIGNED IN); no race gives DIDN'T CATCH THAT. Tests: a fixture with a last race (each intent plans the right /api/do call after the window), one with none, one not signed in, the session guard.
Done: voice, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W15-D (Sonnet, S): REVIEW rules
Files: dash/www/app/pages/review.js, review.css, tests/review-card-test.ps1. Rules 11a-c as decided. Tests: the all-leader fixture draws no ticks and one LEADER; best equals fastest omits the pair; the right edge with "+12.456" stays inside the card. Pictures: review-card-leader.png refreshed.
Done: review-card, pages-lint, design-lint, names, bom-lint green.

### W15-E (Sonnet, S): RIG LAST 5 and tab stops, HOME iR change and row size
Files: dash/www/app/pages/rig.js, rig.css, home.js, home.css if any, tests/rig-test.ps1, tests/home-test.ps1. Rules as decided (the iR change from the library item's field, the one REVIEW shows; sign and colour as REVIEW; absent when the library has none). Tests: the x-distance at most 32 px; the main-view tab-stop counts; the iR text on a race row; the three upcoming rows share a font size. Pictures: rig-last5-tight.png, home-ir.png.
Done: rig, home, pages-lint, design-lint, names, bom-lint green.

### W15-F (Sonnet, S): log hygiene
Files: dash/src/library.cs, dash/src/recorder.cs (log lines only), the library and recorder tests. Rules: "named from its telemetry file" once per session (remember the id); the pack thumbnail line reads "thumbnail made (the frame at 8.0 s)" when there is no result text. Tests: the library naming test asserts one line; a thumbnail line fixture.
Done: library, recorder-owner, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

## 22. Wave 16 (2026-12-04 22:15, from findings-pass-14.md)

Lead decisions:
- Done at once by the lead: the TALK key's /api/voice poll carries X-Paddock (add-on 1.17.1, installed 22:12); the gate stays as it is (the heard words never leave without the secret).
- The key shows CANCEL on amber during the 3 s window and TRY AGAIN after a failure; the plugin test's pretend irdash refuses the poll without the header as the real gate does; the gate test asserts /api/voice 403 without and 200 with the secret.
- Gallery: the tick line counts per state (showing ticks, hidden ticks, starts and stops, looks); showing Interval 1200 with a look every tick; hidden Interval 2000 with a look every tick (ScreenSettle still decides within 4 s); a volatile windowsUp flag behind shown so the test's one-second wait goes; a test-mode "irdash cost" line a minute (TotalProcessorTime delta and Stopwatch buckets per timer and job) to find the 2.6 % baseline. The memory-map probe only if verified on the rig; not this wave.
- commentary-test's two expectations follow D5 (grey, primary); player.js's three sentences become labels; doctor.cs:442 loses "just"; the performance hit is found by running the audit and fixed or the rule relaxed, whichever is right.
- Voice: a refused share, highlights or watch press after the window ends in NOT SHARED / NOT PLAYED with a log line. Logs: "jobs after start: N ran in T s" once; "debrief: N clips cut" once per session.
- HOME: the same spacing after iR for + and −; the builder reports where the library's ir comes from and why today's race has none (fix only if it is a read that should have happened).

### W16-A (Sonnet, S): TALK key states and the gate test
Files: deck-intro/plugin.html (Talk.spec: confirm -> CANCEL amber, failed -> TRY AGAIN), deck-intro/install.ps1 ($ver 1.17.2), the plugin test and its pretend irdash (the 403 without the header), the gate test (grep tests\ for ReadOnlyApi or X-Paddock). Test: the countdown reaches THINKING against the pretend gate; confirm and failed words. Picture deck-talk-cancel.png.
Done: the plugin test, deck-layout, deck-render, names, bom-lint green; the lead installs 1.17.2.

### W16-B (Opus, M): gallery cost ledger and cadence
Files: dash/src/gallery.cs, dash/src/irdash.cs and dash/src/jobs.cs only for the Stopwatch buckets (a small static class in gallery.cs or a new tests-visible one inside an existing file; no new .cs), tests/gallery-test.ps1 (part 0 and static), tests/gallery-simwatch-main.cs. Rules above. Tests: counter seams for the cadences (showing a look every 1.2 s, hidden every 2.0 s), shown false only after the windows are disposed, the per-state log line's shape, the cost line's shape. The lead's guarded run proves the numbers.
Done: gallery -SettleOnly and -StaticOnly, deckwatch, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W16-C (Sonnet, S): stale tests and three screens
Files: tests/commentary-test.ps1 (lines 364, 373), dash/www/v2/player.js (132, 146, 147), dash/src/doctor.cs (442), tests/copy-audit-test.ps1 and whatever the performance hit points at. Run the copy audit (headless Chrome against file shells; if it needs the live irdash, use GETs only) and make it green.
Done: commentary, copy-audit, names, bom-lint green; irdash compiles -NoDeploy.

### W16-D (Sonnet, S): voice failure words and log summaries
Files: dash/src/voice.cs (the press after the window: a refusal ends in NOT SHARED or NOT PLAYED with a log line), tests/voice-test.ps1 and voice-main.cs, dash/src/jobs.cs (one "jobs after start: N ran in T s" line), dash/src/debrief.cs (one "debrief: N clips cut" line per session), their tests.
Done: voice, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W16-E (Sonnet, S): HOME iR spacing and where today's iR is
Files: dash/www/app/pages/home.js, home.css if any, tests/home-test.ps1; read-only: dash/src/library.cs and review.cs (where ir comes from). Rule: the same gap after iR for a plus and a minus (test by x); the report says when a race's ir arrives and why today's P1 row has none; fix only a read that should have happened.
Done: home, pages-lint, names, bom-lint green.

## 23. Wave 17 (2026-12-04 22:30, from findings-pass-15.md)

Lead decisions:
- Deck words: AC ON takes the toggle look 'on' (green is never an action colour); no question mark on any key (DAMAGE: ON · NOT SET / OFF · NOT SET); SOUND uses offWords() like RACES and AC; the toasts become labels (NOT WHILE DRIVING, SPOTTER OFF, SPOTTER ON); the select keys say what the page says (n PICKED, SHARE n, DELETE n, ALL SHARED; the page's words win because Peter reads them on the big screen); LOW / FREE UP stays on the key (two words) and the page's "Disk full" becomes DISK FULL · n GB LEFT; subs: at most three words, no arrow glyph, no sentence (the finder's table applies: KIDS · THEN HOME, START TO CAR, LAST INCIDENT, WATCH · IRACING, OFF, PAUSED · 1 H, ENDS TALK, LINK · PAGE, MIDDLE SCREEN, NONE · ALL, PRACTICE · QUALI; AC OFFLINE / AC READING / PAIR AC).
- Page and phone: Pick races -> 0 PICKED; Share races first -> NONE TO FREE (the key stays hidden when nothing is shared: NO LAPS is the way off a full disk); PADDOCK NOT RUNNING (LAPS view) and "Paddock is not running" (the shell) -> PADDOCK OFFLINE everywhere; the phone's REPLAY list takes the deck's words (HIDE UI, FAST, SLOW MO, BACK 10 S, PLAY / PAUSE, LAP ◀) in the phone's own case rule.
- Voice words: every state word the top screen or the key can show is in the guide once and in the glossary; VOICE · NO RECORDER when ffmpeg is missing (NO MIC only for the mic); DIDN'T CATCH THAT · his words stays one line (his words are the one allowed lowercase run); guide-lint walks voice.cs's Show("...") literals and the key's words and fails on a missing one.
- Tests: run-all gets a touches list per suite and a -Changed switch (the fast lints always, every suite whose touches match the files changed since origin/main), a -Nightly list for the long suites, and the lead runs one full pass before a deploy; the header-count check is derived per call site (no number in a title); the MAIN grid lives in tests/approved/main-grid.tsv, regenerated by keys-test -Approve (its diff is the review); the self-test flags a literal count in a Check title.
- RACES open card: MEDIAN +0.412 beside FIELD in the dim tone (his median clean lap minus his best, from the pace rows the phone debrief reads); CLEAN 18/21 where NOT CLEAN sits when the best lap is not clean.
- Not now: KIDS MODE's unlock words and AC on the phone (Peter's call, not asked).

### W17-A (Sonnet, S): the deck's words
Files: deck-intro/plugin.html (the lines in findings-pass-15 section 1), deck-intro/install.ps1 ($ver 1.17.3), the plugin test (deck-polish) and copy-lint if it reads the add-on. Tests: no label or sub holds a question mark or an arrow glyph; SOUND's offline words equal offWords(); AC ON's style is 'on'; the select keys' words.
Done: deck-polish, deck-layout, deck-render, names, bom-lint green; the lead installs 1.17.3.

### W17-B (Sonnet, S): one vocabulary for the page, the phone and the shell
Files: dash/www/app/pages/races.js (254, 264), dash/www/app/pages/review-laps.js (409), the shell's "Paddock is not running" (grep dash/www), dash/www/phone/app.js (43-45), their tests (races-page, review-card or review-laps, shell, phone, copy-lint). Rules above.
Done: races-page, phone, shell, pages-lint, copy-lint, names, bom-lint green.

### W17-C (Sonnet, M): voice words in the guide and the glossary, and a lint
Files: docs/USER-GUIDE.md, docs/GLOSSARY.md, tests/guide-lint-test.ps1, dash/src/voice.cs (VOICE · NO RECORDER for a missing ffmpeg; nothing else), tests/voice-test.ps1. The lint reads every Show("...") first argument in voice.cs and the TALK key's words in plugin.html and requires each in the guide or the glossary; the guide's TALK OVER IT no-microphone sentence becomes the key's own words.
Done: guide-lint, voice, names, bom-lint green; irdash compiles -NoDeploy.

### W17-D (Opus, M): the test cadence and the derived checks
Files: tests/run-all.ps1 (touches per suite, -Changed, -Nightly, the self-test lint), tests/session-guards-test.ps1 (the header check per call site), tests/keys-test.ps1 and NEW tests/approved/main-grid.tsv (-Approve regenerates it), docs/OPERATIONS.md (how to run a wave's tests and the nightly). Rules above. Do not run the long suites; run -List, -SelfTest, -Changed against a pretend diff, session-guards, and keys-test only if it is offline for you (it runs the key exes: no; make its grid part run alone with a switch).
Done: run-all self-test, session-guards, names, bom-lint green; the keys-test grid part with -GridOnly green.

### W17-E (Sonnet, S): MEDIAN and CLEAN on the RACES open card
Files: dash/www/app/pages/races.js, the RACES css, tests/races-page-test.ps1 and the fixture. Rules above; three decimals; absent when the data is missing. Picture races-median.png.
Done: races-page, pages-lint, design-lint, names, bom-lint green.

### W17-F (Sonnet, S, added 22:45): the library feed carries median and clean laps
Files: dash/src/library.cs (PaceJson gains "median" from the review cache's pace rows, the race item gains cleanLaps and totalLaps from the laps it already counts for counted / laps), dash/src/recorder.cs only if RacesJson is the place the item is written, tests/library-main.cs and library-test.ps1, tests/races-page-test.ps1's fixture if the shape needs it. Rule: pace {mine, field, median} where median is his median clean lap from the same review cache row (null when the cache has none); cleanLaps and totalLaps on every race item that has laps (0 allowed); nothing else changes. Test: a cache row with laps gives the median; an item with 18 clean of 21 reports both; the page's W17-E fixture shape matches the live shape.
Done: library, races-page, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

## 24. Wave 18 (2026-12-04 22:55): irdash's idle cost, from polish/analysis-idle-cpu.md

Lead decisions: the process list is never scanned on a timer faster than every 10 s (the watchdog's start_protected_game scan through RunningCached(name, 10); RigState.SimAlive through SimWatch.AnyRunning, the kept-buffer reader the gallery already has, moved to a shared place both can use without a new file); the cost line gains buckets for the state builder, the gallery makers, the RigState probe, Proc.ByName, HTTP (per route), the SDK reader and the recorder loop; a perf_cost=1 ini key writes the cost line outside tests (the lead's quiet-minute measurement); the state builder's mydrive part is cached by its files' stamps and the 250 ms and 500 ms parts move to 1 s unless an event changes them (the UI must not feel slower: the keymsg word and the rig band keep their 250 ms); nothing else changes. Not now: the gallery's per-change decode (0.1 to 0.2 s a minute in production) and the test's own polling.

### W18-A (Opus, M): irdash's idle cost
Files: dash/src/irdash.cs (the watchdog line ~1638, HandleOne's bucket), dash/src/rigstate.cs (SimAlive), dash/src/gallery.cs (CostLedger slots; SimWatch.AnyRunning made reachable to rigstate without a new file), dash/src/proc.cs (RunningCached if missing; one stopwatch in ByName), dash/src/statebuilder.cs (the Tick bucket; the cadences), dash/src/mydrive.cs (the stamp-keyed cache), dash/src/sdkreader.cs and dash/src/recorder.cs (their buckets only), the config reader for perf_cost, tests: tests/gallery-test.ps1 part 0 (the cost line's new shape), tests/statebuilder or session-guards tests for the cadences (find them), a harness check that Proc.ByName is not called more than 6 times a minute from the watchdog with the sim off (a counter seam). Rules above. Prove: irdash compiles -NoDeploy; the suites; and in the report the expected idle saving (about 0.8 to 1.2 s of CPU a minute). The lead measures with perf_cost=1 after the deploy.
Done: gallery -SettleOnly and -StaticOnly, deckwatch, session-guards, jobs, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W18-B (Sonnet, S, added 22:50): voice cues and the add-on's update record
Files: dash/src/voice.cs (a short tone through the default output when listening starts and when it stops: System.Media.SoundPlayer with a wav irdash writes once to %TEMP% (two sine beeps, 880 Hz 80 ms and 440 Hz 80 ms) or SystemSounds if the wav route is heavier than ten lines; voice_tone=0 turns it off; silent in test mode), the top-screen word: the LISTENING banner carries a CSS-only bar that empties over 10 s (the keymsg shell: find where the banner is drawn, dash/www/app or v2 shell, and add the bar only for the word LISTENING; no timers in the page), dash/src/addon.cs (the update record flips to done when the add-on connects within 3 minutes of an install, instead of failed after its 44 s wait), tests: voice-test (the tone seam records two tones per press; off with voice_tone=0), the shell or keymsg test (the bar exists only for LISTENING), the addon test (connect within 3 min = done). Picture voice-listening-bar.png.
Done: voice, shell or keymsg, addon, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W18-C (Sonnet, M, added 22:50): INCIDENTS COST on REVIEW
Files: dash/src/review.cs (AppendRace: race.incidentCost = the sum over laps that carry an incident of that lap's time minus his median clean lap, laps under the median excluded, three decimals; Review.Version 7), dash/www/app/pages/review.js (the head's 8x becomes 8x · +4.2 S in the same place and size, the S as the axis unit; absent when incidentCost is null or under 0.1 s), tests/review-main.cs, tests/review-card-test.ps1, tests/fixtures/review/card-race.json. Tests: the sum from a fixture with three incident laps; a v6 answer draws 8x alone; the head still fits.
Done: review, review-card, pages-lint, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

## 25. Wave 19 (2026-12-04 23:00, from findings-pass-16.md): voice first use

Lead decisions: the mic is found at press time (ffmpeg -list_devices, about 0.3 s): the MIC setting's best match, else the first capture device, logged; VOICE · NO MIC only when the list is empty; LISTENING shows when the wav grows past its header (STARTING until then, at most 1.5 s, then NO MIC); a press shorter than the header plus 100 ms of audio says DIDN'T CATCH THAT; under 2 % peak says TOO QUIET; the provider's error body decides the word (API_KEY_INVALID / invalid_api_key -> KEY WRONG; insufficient_quota -> NO CREDIT; a rate limit -> BUSY · TRY AGAIN; a 404 on the model -> MODEL · NO ACCESS; else NO ANSWER); PASTE KEY checks the key with one free models GET and shows KEY WRONG at paste time, and keeps the key only when it works; no layout said -> the layout of his last drive at that track, shown in the plan words; ignore-test names dash\voice.key. The gap axis ticks stay one-decimal (axis ticks, W11-C); 8x stays. CLEAN n/m on the closed RACES card too; the WAITING race screen's empty panels are hidden until a session (the head with the car and track stays); one disk form on RIG and RACES (n GB FREE · n GB TRASH). Touches repairs as the finder lists them.

### W19-A (Opus, M): voice first-use hardening
Files: dash/src/voice.cs, dash/src/voicekey.cs (the key check at paste: one GET to the provider's models list with the key; keep the key only on 200; the word KEY WRONG else; never log the key or the answer body), tests/voice-test.ps1, tests/voice-main.cs, tests/voicekey-test.ps1 and voicekey-main.cs, tests/fixtures/voice/*, tests/ignore-test.ps1 (dash\voice.key), docs/USER-GUIDE.md and docs/GLOSSARY.md for the new words (TOO QUIET, STARTING, BUSY · TRY AGAIN, MODEL · NO ACCESS; guide-lint will demand them). Rules above. Start after W18-B (the tone) is merged: fast-forward to main first. Tests: an injected device list (seam) with a near-match name; an empty list gives NO MIC; a 1-byte wav gives DIDN'T CATCH THAT; a quiet wav TOO QUIET; the pretend backend answering 400 API_KEY_INVALID, 429 insufficient_quota, 429 rate limit, 404 model: each word; the paste check with a pretend models route (200 keeps, 401 refuses); a lists fixture with two layouts and a last drive: the plan names the last drive's layout.
Done: voice, voicekey, guide-lint, ignore, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W19-B (Sonnet, S): touches table repairs
Files: tests/run-all.ps1. voice gains dash/src/mydrive.cs, dash/src/library.cs, deck-intro/plugin.html; doctor gains rigapps.cs, rigstate.cs, deckwatch.cs; recorder gains recaudio.cs; ignore gains tests/ignore-test.ps1's own list of rig-only files; official's src/s* glob becomes the files it means. Test: -Changed -List with a pretend change to each added file picks the suite; the self-test stays green.
Done: run-all self-test, names, bom-lint green.

### W19-C (Sonnet, S): the last words
Files: dash/www/app/pages/races.js (CLEAN n/m on the closed card where NOT CLEAN sits, when the counts exist), dash/www/app/pages/race.js and dash/www/v2/race.css (the WAITING state hides the empty panels; the head stays), dash/www/app/pages/rig.js (n GB FREE · n GB TRASH is the one disk form; races.js's disk words match), tests: races-page, race-page (the waiting fixture), rig-test, pages-lint. Pictures: races-clean-closed.png, race-waiting.png.
Done: races-page, race-page, rig, pages-lint, design-lint, names, bom-lint green.

## 26. Wave 20 (2026-12-04 23:00, from findings-pass-17.md)

Lead decisions: every test reads the hook and the lock from the live repo root (one Get-LiveRoot in guard.ps1: the main checkout when run from a worktree) and a test that would call /api/do on the live irdash from a worktree stops with "NOT RUN: worktree" instead; dash\deploy.lock and dash\test-hook.on are ignored by git. ARCHITECTURE.md gains the day's parts; OPERATIONS.md documents perf_cost; USER-GUIDE.md:143 says CLEAN n/m. The quiet measurement and the post-deploy pictures are the lead's.

### W20-A (Sonnet, S): tests find the live root
Files: tests/guard.ps1 (Get-LiveRoot; a Worktree flag; Assert-RigFree refuses live /api/do calls from a worktree with the words NOT RUN: worktree), the tests the finder lists (phone, perf, replay, vault, corners, cars, gallery and the rest of the about 25: grep test-hook.on and deploy.lock under tests\ and route each through the guard's root), .gitignore (/dash/deploy.lock, /dash/test-hook.on). Test: a pretend worktree run of gallery-test's static part (an env seam that says "worktree") sends no /api/do and prints NOT RUN: worktree; names and bom-lint; the touched suites' own fast parts still pass where offline.
Done: the guard's own checks, names, bom-lint, ignore green; the lead runs the changed suites with run-all -Changed.

### W20-B (Sonnet, S): docs catch-up
Files: docs/ARCHITECTURE.md (one row or paragraph each: voice.cs and the TALK flow, voicekey.cs, SimWatch in proc.cs, CostLedger and perf_cost, the live TALK key in the add-on, the recorder's duplicate-cut and nameless-session rules, kept and keptBy), docs/OPERATIONS.md (perf_cost=1 and the skip rule; the add-on install; what a wave's tests are), docs/USER-GUIDE.md (line 143 CLEAN n/m; a read-through for any sentence a screen no longer shows). Test: guide-lint; a new check in names-test or guide-lint that every .cs file under dash\src is named once in ARCHITECTURE.md (list the missing ones; fail only on voice.cs, voicekey.cs, proc.cs).
Done: guide-lint, names, bom-lint green.

## 27. Wave 21 (2026-12-04 23:10): the next idle cuts, from the quiet measurement

Lead decisions: the measurement (STATUS 23:05) names the next three: the rig probe (490 to 654 ms a minute), /deck/summary (200 to 290 ms: about 20 ms an answer every 5 s) and the state builder (340 to 390). Rules: RigState.Probe does only what changes within 2 s (the sim look through SimWatch); the app checks (RigApps: CrewChief, SimHub, Simucube, HaptiConnect, overlays, the deck) run every 10 s through SimWatch's one buffer, not GetProcessesByName; the mic list and anything from the registry only when RIG asks or every 60 s; /deck/summary is built once per state change (the state builder's stamp) and answered from a cached string in under 1 ms; the state builder's 250 ms parts (rig, keymsg, session) each cost under 1 ms a tick or move to an event. Prove in a harness and by the cost line after the deploy.

### W21-A (Opus, M): the rig probe, the deck summary and the state builder
Files: dash/src/rigstate.cs, dash/src/rigapps.cs, dash/src/proc.cs, the /deck/summary route (grep "deck/summary" in dash/src), dash/src/statebuilder.cs, the tests that cover them (rigstate, rig-apps, deck-summary or deckstate tests, state-push), tests/gallery-test.ps1 part 0 only if the cost line's shape changes. Rules above; nothing on any screen changes; the Doctor's verdicts keep their timing (a fault still shows within 10 s). Tests: counter seams (no GetProcessesByName from RigApps or RigState; at most 6 app checks a minute; /deck/summary built at most once per state change over a pretend minute of 12 requests; the 250 ms parts' per-tick cost measured in the harness). Report the expected saving per item.
Done: rigstate, rig-apps, the deck summary test, state-push, deckwatch, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W21-B (Sonnet, S, added 23:20): the TALK key's STARTING state
Files: deck-intro/plugin.html (Talk.spec: a "starting" state reads STARTING on the dark key until /api/voice says listening; the countdown begins at LISTENING), deck-intro/install.ps1 ($ver 1.17.4), the plugin test (tests/deck-polish-test.ps1 and deck-mock.js: a starting fixture). Rule: the key and the top screen say the same word at every moment (STARTING, LISTENING n, THINKING, CANCEL, TRY AGAIN, KEY NEEDED). Test: the mock answers starting then listening; the key reads STARTING, then LISTENING 10. Picture deck-talk-starting.png.
Done: deck-polish, deck-layout, deck-render, names, bom-lint green; the lead installs 1.17.4.

## 28. Wave 22 (2026-12-04 23:25, from findings-pass-18.md): the first press must not lie

Lead decisions: the capture tells the truth about the mic: ffmpeg writes its packets at once (-flush_packets 1 -audio_buffer_size 50) so the wav grows within the dshow open time; the device listing is read as UTF-8 and capped at 1.5 s; the log carries want=, matched or fallback, and the capture's last three stderr lines on a NO MIC; STARTING is re-shown when the listing outlasts it; every press, immediate or after the window, goes through PressFailWords; a restricted OpenAI key (403 insufficient_permissions on the models check) is kept with a log line and the first TALK says the real word. TEST MIC on RIG's MIC row: a 2 s capture through the same path, the peak and the picked device as MIC OK · 38 % · <device> or TOO QUIET, no key, no tone. The nightly order: the six fast lints, worktree-guard, voice and voicekey, the long suites with recorder last, then the rest. The R1 live check (a 3 s capture) waits for Peter's presence or his first press.

### W22-A (Sonnet, S): real-ffmpeg capture hardening
Files: dash/src/voice.cs, dash/src/voicekey.cs (the 403 rule), tests/voice-test.ps1, voice-main.cs, voicekey-test.ps1, voicekey-main.cs, tests/fixtures/voice/* (a verbatim ffmpeg 7 listing fixture with an accented name, "(audio, video)" and "(none)" lines), docs/USER-GUIDE.md only if a word changes. Rules above (R1, R2, the encoding, the logs, the cap, STARTING, the presses, the restricted key). Tests: FfmpegArgs carries both flags; ParseDevices on the fixture; PickMic logs matched or fallback; the stderr tail on nomic; voice_press_status=409 on a non-confirm plan shows the failure words; the pretend models route answering 403 insufficient_permissions keeps the key, 403 invalid_api_key refuses.
Done: voice, voicekey, guide-lint, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

### W22-B (Sonnet, S): TEST MIC on RIG and the nightly order
Files: dash/src/voice.cs (a test-mic entry that captures 2 s through Capture with no tone and no request, answering {peak, device, word}; after W22-A merges: fast-forward first), dash/src/irdash.cs (one /api/do case micTest), dash/src/rigpage.cs (the MIC row's state word), dash/www/app/pages/rig.js and rig.css (a TEST MIC button beside NEXT MIC; the word MIC OK · 38 % · <device> or TOO QUIET or NO MIC for 8 s; the row's tab-stop count in the header), tests/rig-test.ps1, tests/voice-test.ps1 (the seam), tests/run-all.ps1 (the nightly order: the six fast lints, worktree-guard, voice, voicekey, the long suites with recorder last, then the rest; -Nightly -List prints it; the self-test passes). Picture rig-testmic.png.
Done: rig, voice, run-all self-test, pages-lint, names, bom-lint green; irdash compiles -NoDeploy.

## 29. Wave 23 (2026-12-04 23:40): the small idle cuts left

### W23-A (Sonnet, S): the quiet, health and recorder parts
Files: dash/src/quietpc.cs (the quiet part: its SCM service queries and the OneDrive scan move to every 10 s with a stamp cache; it stays at 1 s only while a session is on if it reads anything that changes then), dash/src/irdash.cs or wherever the health part is made every 4 s (cache by the apps' last look: it changes only when RigApps' 10 s look or the sim state changes), the recorder part (make it only when the recorder's state changed), dash/src/statebuilder.cs only for the cadences, tests: state-push, the quiet and health tests (grep tests\ for quietpc and health), jobs. Rules: nothing on any screen changes; a fault still shows within 10 s; the harness prints the three parts' per-make cost and their makes a minute (quiet under 6, health under 6 unless the apps changed, recorder only on change). Expected saving about 0.15 to 0.2 s a minute. The lead measures after the deploy.
Done: state-push, the quiet and health tests, jobs, names, bom-lint, dead-code green; irdash compiles -NoDeploy.

## 30. Wave 24 (2026-12-04 23:40, from findings-pass-19.md): every key's first word

Theme: the first word on a key or the top screen is true, and it stays only as long as it is true. Pass 19 traced every MAIN key on a cold PC, with irdash up and iRacing down, with the UI up and in a session. The repeat guards and LateConnect were found sound.

- **W24-A (S, Sonnet; after W22-B merges; add-on 1.17.5): TALK's states tell the truth.** `dash/src/voice.cs` Json(): a real `starting` state from the press until the wav grows (then `listening`); when the state is `key` and the provider is no longer none, answer `ready` (a pasted key clears KEY NEEDED without a press). `deck-intro/plugin.html`: drop the fixed 500 ms STARTING timer and follow the `starting` state; keep the last busy state through three failed polls (one missed poll must not end LISTENING or THINKING); show `failed` (TRY AGAIN) for 8 s then TALK; `Live.fetch(true)` on willAppear so VOL and SPOTTER are never blank; `Screen.cmd` and `sendCmd` return `r.ok`, and a failure clears `held` and `local` and repaints (no optimistic ON or level after a 409 or a dead irdash); SPOTTER's keymsg goes after the command, not before. Tests: voice-test (the state sequence), deck-behaviour, deck-hung, deck-screens. Bump `$ver` to 1.17.5; the lead installs it.
- **W24-B (S to M, Sonnet): irdeck's first and last words.** `src/irdeck.cs` CmdRigOn: Say("wait","OPENING IRACING") first; `src/keymsg.cs` SayTable rows for "rigon: iRacing UI is on the centre screen" (ok, IRACING ON) and the did-not-appear line (fail, IRACING DID NOT OPEN). `src/actions.cs` CmdQuitMain: Say("wait","QUITTING",20000) at the top. GET OUT (irdeck.cs:958): after Esc poll IsOnTrack for 2 s; OUT OF THE CAR only when it is false, else amber STILL IN THE CAR. DRIVE's go path: a wait word before "In the car". Long waits (irdeck.cs:666, :677, testdrive.cs:1032, 1277): showMs 20000. `src/deckguard.cs`: a press that finds the mutex held and the stamp older than 1.2 s says amber STILL WORKING (a swallowed repeat within 0.7 s still says nothing). Chat keys: FUEL TO FINISH and THANKS as the sent words; the repeat line sets LastLog for chat only so the dead `chat say: .*repeat` row works. SayTable rewrite: every row's shown text is a label (caps, no sentence, under 5 words): NOT IN A SESSION, HOME TO UNLOCK · 4 S, AI LEVEL · IRACING'S, CAR STILL MOVING · 15 S, KIDS ON · UNLOCK FIRST, STARTING <car> stays. keymsg-test grows a label lint (no lower-case word longer than 3 letters, no full stop, at most 5 words) that fails on the old rows. Tests: keymsg, deckguard, deck-behaviour, journeys, copy-audit.
- **W24-C (XS, Sonnet): caps on the top banner and toasts.** `dash/www/app/shell.css` banner, `races.css` toast, `home.css` .none: text-transform uppercase; `races.js` "Did not start" and `home.js` "No race this week" / "No schedule" become DID NOT START, NO RACE THIS WEEK, NO SCHEDULE in the source as well. Tests: pages-lint, shell, home, races-page, copy-lint. (irdash.cs:536's kids line is W24-B's SayTable concern; leave it.)

Rulings: the incident cost's one decimal stays (an estimate, not a time); the press flash of item 11 is not taken.

## 31. Wave 25 (2026-12-04 23:50, from findings-pass-20.md): voice as Peter will live it

Serial on `dash/src/voice.cs`: each card starts after the one before it merges (W22-B, then W24-A, then these). Peter's words: "say, I want to do this race here or that, and the other, and make it really easy and intuitive."

- **W25-A (S, Sonnet): the small truths.** A KEY NEEDED press also opens RIG (Page("rig")). The start branch calls StopSpeech() (a new press silences the last say: barge-in). In the car an ok earcon (880 then 1100 Hz, 80 ms each) when a plan is accepted and a low no earcon on a failure, through Tone(); nothing spoken (CrewChief owns the sound). Failure words end in the next step, 5 words or fewer: NO MIC · PLUG ONE IN when the listing holds no device at all (the rig had none on 12-04 23:56), NO MIC · CHECK HEADSET when a device would not open, KEY WRONG · PASTE AGAIN, NO CREDIT · TOP UP, TOO QUIET · SPEAK UP, NO ANSWER · TRY AGAIN (guide and glossary follow). TimeoutMs 12000; a HEAD to the provider's host during LISTENING warms the connection (errors ignored, 2 s cap, never while a session is on). A `voice_say_voice=` setting picks the SAPI voice by name (default unchanged), Rate 1, and the synth is created during the first LISTENING. The voice log line gains the token usage (prompt, audio, output) read from the answer. Tests: voice-test (page rig, the Spoken seam's cancel-before-listen, the Tones list, the words, the timeout, the warm HEAD in test mode logged not sent, the usage line), guide-lint, copy-lint.
- **W25-B (M, Sonnet, prompt v3): what he will say.** Pick falls back to a unique case-insensitive substring and to the Short name ("GR86" -> Toyota GR86); a `last` intent ("the usual", "same as last time", a drive with no car) takes MY DRIVE's most recent car and track; an `ailevel` arg ("AI at 70") maps to the existing ailevel presses and the words say the level; an arg present but unmapped shows LEVEL NOT SET (never hidden). Key-backed intents with a plain {c, a} map: replay (iRacing's replay, the REPLAY key), pause, fuel (FUEL TO FINISH), tires, repair (FAST REPAIR), clearpit, overlays, friends, thanks, skip; quit (QUIT TO MENU) and restart_race keep the 3 s window; getout and watch go at once with the say naming what is happening; drive, again, share, highlights keep the window. An unknown's say is a reprompt naming one real phrase from his lists ("Try: practice at Road America"). The prompt stays rules, lists, audio (prefix caching); if MyDrive.ListsJson() is over about 2000 tokens cap the tracks at the ones he has driven plus the top 30 and say so in the report. Tests: one fixture per intent (the pretend model answer and the WouldDo list), the session guard per intent, the Pick cases, the LEVEL NOT SET case.
- **W25-C (S, Sonnet; after W24-C): the hint.** /api/voice carries `hint`: TRY · PRACTICE AT <LAST TRACK> IN THE <LAST CAR> from his lists (caps; the car and track keep their case); shell.js shows it dim under LISTENING; RIG's VOICE row shows SAY · GET OUT · VOLUME UP; never spoken. Tests: voice-test (the hint field), shell, rig, pages-lint.

Not taken: the did-you-mean guess (M), press-and-hold with release-to-send (M), a WinRT voice. The first real round trip (a key pasted) is still the proof that matters; its log line will say the seconds and the tokens.

### 30a. W24-D (S, Sonnet; after W24-B): the Say literals and the *Words constants as labels

W24-B made every SayTable row a label; the words irdeck says straight from code are still sentences: Say("wait", "iRacing is loading - getting in when ready"), Say("wait", "Opening iRacing first"), the SayNo(...) literals ("Session did not load", "iRacing did not open"), and the *Words constants (NotInFrontWords and the rest in src/*.cs). Rule: every string that reaches Say, SayNo or Refuse is a label: caps, no sentence, at most 5 words, the middle dot between a state and its detail (IRACING LOADING · GETTING IN, OPENING IRACING, SESSION DID NOT LOAD, IRACING DID NOT OPEN, IRACING BEHIND ANOTHER WINDOW). keymsg-test's label lint grows to cover them: it reads every Say(, SayNo( and Refuse( literal and every *Words constant out of src/*.cs (a compile-time list in the test is fine) and fails on a sentence. The Kids lines (irdeck.cs and irdash.cs:536) are included this time: KIDS ON · UNLOCK FIRST; tests/deck-v2-live.ps1 follows. Tests: keymsg, deck-behaviour, journeys, copy-audit, guide-lint.

## 32. Wave 26 (2026-12-05 00:10, from findings-pass-22.md): the review's fixes

- **W26-A (XS, Sonnet): HOME's words, exactly.** `src/keymsg.cs`: the row `rigon: a session is running` says NOT DURING A SESSION (it said NOT IN A SESSION, the opposite). `src/irdeck.cs` CmdRigOn: OPENING IRACING (and its 15 s repeats) only when UiWindow() is zero at the start; with iRacing already open the first word is IRACING ON. KeyGuardPasses: STILL WORKING with a 20 s TTL (its 4 s default blanked the running key's 20 s word). keymsg-test gains a per-row expected-text table for the rows that carry meaning (a log line -> the exact words and kind), starting with every rigon:, getout:, quitmain:, kids: and spot: row, so a rewording cannot flip a meaning again. Tests: keymsg (-Offline), deckguard, deck-behaviour, journeys, guide-lint.

Additions to wave 25 (section 31) from the same review: W25-A also takes TALK's toggle refusing BUSY · TRY AGAIN while TEST MIC runs (`testing`), a Live(my) check before ffmpeg starts and a wav named per generation (paddock-voice-<gen>.wav) so a cancel-then-press never collides, the TOO QUIET peak measured over the samples after the first 300 ms (the start beep must not count), dash\voice.key winning over a stale voice_key= in irdash.ini, and failed/done decaying to ready after 30 s. W25-B also decides restart_race: allowed in a session when the car is not moving (the RESTART key's own rule), refused only while driving; the prompt says so.

## 33. Wave 27 (2026-12-05 00:22, from findings-pass-23.md): REVIEW and RACES tell the truth about a real race

Tonight's Road America GR86 race (won from P20, 8x) is the fixture: every figure below is checked against its /api/review and /api/library JSON and the field log vault/field/f20261204-203313-2.json.

- **W27-A (M, Opus): REVIEW's figures.** `dash/src/review.cs` and `dash/www/app/pages/review.js`. (1) The gap to the field's fastest lap sits on the BEST row (`BEST 1:24.499 · 20 OF 20 · +1.748`), the OPTIMAL row reads `OPTIMAL 1:23.653 · FASTEST 1:22.751` alone; no P prefix on a best-lap rank. (2) The pace row is `MEDIAN 1:25.501 · FIELD 1:24.584 · +0.917`: pace.mine is the median of the counted laps (the same figure RACES shows), never the field log's cm median, and the label says MEDIAN, not AVG. (3) A lap whose whyCode is not-best and which carries an incident is written as incident (laps 2, 3, 4 tonight). (4) incidentCost skips laps whose Why is no-time, pit, lap0 or short (a lap 1 incident must not add the standing start). (5) The clean figure counts all counted laps: `6 OF 11 CLEAN`, the same as RACES. (6) race.incidents[].corner falls back to the review's own CornerSet turns (T1, T3, T4 tonight) when the field log has none. (7) A test asserts the sum of optimal.from sector times equals optimal.time within 0.002. Tests: review-card, review-laps, a review.cs unit for 3, 4, 6, 7, format. Nothing else on the page moves.
- **W27-B (S, Sonnet): RACES's rows.** `dash/src/library.cs`, `dash/www/app/pages/races.js`, `races.css`, `dash/www/app/lib/format.js`. (1) Fmt.abandoned: finish and start both 0 -> NO RESULT (never DNF · LAP 1 on a session with no data); DNF stays for the abandoned-restart case. (2) The timeline chips are caps (.marks text-transform uppercase and the source words: INCIDENT +1X, BEST LAP 1:24.499 · L5, PIT · L n) and a LEAD · L10 marker is added from the race story's first lap in P1. (3) pbNew is true only on the session that set the PB, and the PB chip shows only there. Tests: races-page, format, the library feed test.

## 34. Wave 28 (2026-12-05 00:52, from findings-pass-24.md): the in-car race screen reads like a timing screen

Judged at 160 km/h on the 1080 px top screen: the flag stays as long as iRacing shows it, the car ahead and behind are the biggest figures when there is no delta, the map says which way and where.

- **W28-A (S to M, Sonnet): the strip, the hero and the gaps.** `dash/www/app/pages/race.js`, `race.css` (and `dash/www/v2/race.css`/`race.html` if that is where the live rules are: check which the page loads). (1) A fixed-slot flag chip in the flag's colour, fed by R.flag(), shown for the same duration the DF-8 light box uses (flags.js: one table, 3 s minimum): local yellow, debris, blue, red, black, white (last lap) and GRID; the 2 s FLASH_MS flash goes. (2) In a race, when the delta is null (lap 1, pit road, caution, the last lap), zone D's hero shows the interval to the race car ahead with the car behind on the second line (AHEAD / BEHIND labels, signed, three decimals, from the board's int for his row and the next); the delta stays the hero when it exists. (3) The two relative rows right ahead and right behind get about 44 px gap figures (the column widens if needed). (4) AHEAD and BEHIND labels (20 px grey) in the relative's cx slot when no CATCH mark shows. (5) The leader's GAP cell shows the lead over P2 on the last lap and after the flag. Tests: race-page (section 1 reworked; fixtures race-yellow-local, race-blue, race-lap1, race-caution, race-final; a computed-style check for the 44 px), pages-lint, copy-lint. Pictures in tests/shots for the lead.
- **W28-B (S, Sonnet): the map says which way and where.** `dash/www/app/lib/map.js` (and its test). (1) A small arrow on the start line pointing the way he drives (from the first frames' lap-fraction growth or the track's own drawing order). (2) S1 / S2 / S3 labels, 20 px, at the sector ticks. (3) NO MAP falls back to a straight lap bar across the zone with the dots at their lap fraction (R.mapCars carries CarIdxLapDistPct), his dot gold and the cars right ahead and behind labelled with their positions; NO MAP stays as a small word, not the whole zone. Tests: map test (Map.drawn, markLook, the fallback), race-page's NO MAP fixture, pages-lint.
- **W28-C (M, Opus; after W28-A): one truth for the intervals, practice and the pits.** `dash/src/racelive.cs`, `dash/src/statebuilder.cs` RacePart if the part changes, `race.js`. (1) For his row and the rows next to it the standings INT uses the relative's live gap (the same figure as zone B), and any F2Time cell that has not moved since its timing point dims. (2) In practice and qualifying the 56 px slot shows the best lap / TO BEAT and, when the stream carries LapInvalidated (check sdk.cs; add it to the race part if cheap), a LAP VALID / LAP CUT chip; the best-lap rank shrinks to --t-read. (3) On pit road: the speed in km/h against the pit limit (from the session YAML's PitSpeedLimit, through racelive) and the pit clock (s.s) in D's hero slot. Tests: fixtures where rel.gap and board.int disagree, race-practice/qualifying with an invalid lap, race-pit with speed and the clock; race-page, a racelive unit, pages-lint, copy-lint.

### 34a. Notes for wave 29 (2026-12-05 00:58, from the live REVIEW picture after W27-A)

- Incident counts: REVIEW's header says `8x` (iRacing's own notation, lower-case x) while W27-B's RACES chips now say `INCIDENT +1X`. One notation everywhere: iRacing's `x` (what he reads in the sim), so the chips become `INCIDENT +1x` and the copy lint exempts the x after a digit. XS.
- The live REVIEW picture (tests/shots/live/review.png, 00:56) shows every W27-A row as specified; nothing else moved.

## 35. Wave 29 (2026-12-05 01:08): irdash's own words, and one x

- **W29-A (S, Sonnet): irdash's KeyMsg words are labels, and incident counts use iRacing's x.** Every literal that reaches KeyMsg.Set in dash/src/*.cs (except voice.cs, which another card holds) is a label: caps, no sentence, at most 5 words, the middle dot U+00B7 between a state and its detail ("Next AI race: 65 to 75" -> `NEXT AI RACE · 65 TO 75`; "Kids mode is on" rows were done in W24-D); a lint in tests (the keymsg suite or copy-audit, whichever already reads dash/src) reads every KeyMsg.Set literal out of dash/src and fails on a sentence; prove it fails once on the old source. The deck and the pages that echo these words (deck-behaviour, deck-airace, the add-on's screens) follow. Incident counts: iRacing's lower-case x everywhere (`8x`, `INCIDENT +1x`, `4x`): library.cs Markers' `+1X` becomes `+1x`, and the copy/pages lints exempt a lower-case x right after a digit. Tests: the new lint, keymsg, copy-audit, copy-lint, pages-lint, deck-behaviour, deck-airace, races-page, library, names, bom-lint, dead-code; irdash compiles with -NoDeploy.

- **W29-B (S, Sonnet; docs only; after W25-C and W29-A merge): Peter's guide tells the truth and reads in one breath.** docs/USER-GUIDE.md and docs/GLOSSARY.md per findings-pass-25.md: TALK on row 1; the key words as the screen says them (OPENING IRACING, IRACING ON, NOT DURING A SESSION, OUT OF THE CAR / STILL IN THE CAR, STILL WORKING, DONE / NOT RIGHT NOW / DID NOT WORK, RESTARTED · IN THE CAR and the rest in caps); WATCH · LAST RACE in the wait group; "tell Claude" once; REVIEW's rows (MEDIAN, BEST · 20 OF 20, OPTIMAL · FASTEST, n OF 11 CLEAN HERE, INCIDENT · L2 · T3, LED FROM); RACES's NO RESULT and the chips; the map's arrow, S labels and lap bar; the race screen's flag chip and AHEAD / BEHIND only if W28-A is on main; the bottom-line words; an "Every day" block of five lines at the top and TALK moved up; the file-editing steps into "Rare things (Claude sets these up)"; no sentence over 20 words (the colour rules one line per colour); the jargon gone; one form of BUSY · TRY AGAIN; the glossary gains every guide word and tonight's key words, and its TALK rows say STARTING, CANCEL · 3 and "TRY AGAIN lasts 8 s". Tests: guide-lint, copy-lint, bom-lint, names; a new guide-readability check in guide-lint (no sentence over 20 words outside code spans, none of the banned jargon words) that fails on the old guide once.

## 36. Wave 30 (2026-12-05 01:40, from findings-pass-26.md): the deck as Peter's hands

- **W30-A (M, Sonnet; add-on 1.17.6): the screens behave.** `deck-intro/plugin.html`. (1) A press on a dead VOL or SPOTTER key re-fetches the sound state once and acts if the game is there; the words are GAME · NOT RUNNING, MUTED and NOT PLAYING everywhere (one vocabulary with the top screen); MAIN VOL and SOUND both step 5. (2) VOL and SPOTTER use the count face (the big number under a small word), never a 13 px note. (3) AI RACE -> CARS: tabs for the classes present (SPORTS, CUP, GT3, GT4, GTP as the server names them), his last car's class open first, at most four tabs in columns 4-7 and the rest under MORE; his GR86 and MX-5 Cup are two presses away. (4) Out of a session the REPLAY key opens RACES (the films live there); in a session it stays iRacing's replay. (5) Steppers (AC -/+, START -/+, NEWER/OLDER, PREV/NEXT CORNER) take a second tap after 0.25 s, like VOL. (6) BACK at 6,3 on every screen that has one; EXIT stays at 7,3. (7) A press on a dim key sends its text · sub as a keymsg so the top screen says why. (8) RECENT keys show the layout when the track has more than one, cut names on a word boundary, one space. (9) SWITCH_DEAF_MS 1100 (a doubled EXIT never lands on RIG). (10) SHARE FAILED · <first word of the error>, never the raw sentence. (11) FRIENDS: a MORE key when names, cars or tracks exceed the grid. (12) FRIENDS' step label and START stop blinking: a steady lit state. Bump `$ver` to 1.17.6 (the lead installs). Tests: deck-polish (the stale-dead fixture, the count face), deck-airace (five classes, the layout on RECENT, the word cut), deck-screens (REPLAY out of a session), deck-behaviour (steppers, dim keys, the deaf time), deck-layout (BACK), deck-races (SHARE FAILED), deck-hung, guide-lint.
- **W30-B (XS, Sonnet): the key art.** `deck/keyart.js`: a note-size floor of 16 px on the key as shown (openers drawn at 144 and shown at 96 included) and deck-render-test checks notes as it checks labels; `deck/layout.json`: the RACE key (3,1) becomes TO RACE. Tests: deck-render, deck-layout, keys-test's grid file if the word is in it (tests/approved/main-grid.tsv: update, do not run keys-test). The lead runs tools\deck-refresh.ps1 after the merge with the sim off.
- W30-C (later, M): TIRES and FAST REPAIR as live keys with a lit state (pit state into /deck/summary first).

- **W30-C part 1 (S, Opus): the pit state in /deck/summary.** `dash/src/sdkreader.cs` (or the frame reader), `racelive.cs`, `statebuilder.cs` AddDeck: a `pit` deck part with {tires: bool, fr: bool, fuel: bool, onRoad: bool} from iRacing's PitSvFlags (the requested services: LF/RF/LR/RR tires, fast repair, fuel) and OnPitRoad, in the car only (null otherwise), made every 1 s while /deck/summary is asked; the key exes' pittoggle commands are unchanged. Tests: a racelive unit on recorded frames (the fixture with the pit flags set), state-push for the part, the deck summary test. Part 2 (after W30-A merges): TIRES and FAST REPAIR become live keys in plugin.html with a lit state from this part (add-on 1.17.7).

## 37. Wave 31 (2026-12-05 01:52, from findings-pass-27.md): the rig line tells the truth, and the Doctor minds its hands

- **W31-A (S, Sonnet): HOME and RIG.** `dash/www/app/pages/home.js`, `rig.js`, their css. (1) No PB line when the race names a layout the PB does not match. (2) RIG READY and HOME's rig line take the Doctor's items: the first non-ok item is the fault (TELEMETRY OFF, DISK 12 GB, VOICE · KEY NEEDED), APPS 7/7 as the label when all is well. (3) One FIX button word (FIX) and one route on both pages; the button only when the Doctor says the item is fixable (`fixable` from W31-B; until it lands, treat the seven known ids as fixable); NOT FIXED for 6 s after a press that fixed nothing. (4) NIGHT NOT DONE (amber) on HOME's rig line for 24 h after a skipped or failed night; RIG's NIGHT CHECK row shows the day (THU 03:00, amber) when it is older than 30 h. (5) The MIC row says NO MIC (red) when the list is empty and TEST MIC is greyed. (6) doc.ask shown as labels (OVERLAYS WON'T START, DISK 12 GB LEFT), never a sentence or "ask Claude". Tests: home, rig, pages-lint, copy-lint.
- **W31-B (S to M, Opus): the Doctor.** `dash/src/doctor.cs` (and rigstate.cs if the idle time lives there). (1) `fixable` per item in the Doctor JSON (true only when RegFixes has the id); a press that fixes nothing answers NOT FIXED with the reason in the log (throttled, uptime, not fixable). (2) A VOICE item: warn KEY NEEDED or NO MIC (from Voice's own state and the mic list), no fix. (3) New checks: ffmpeg present (warn), the vault drive's free space with the 40 / 15 GB thresholds, the .ibt folder and the field log folder writable (a probe file; warn), the add-on version (warn ADD-ON 1.17.6 READY when a newer build is staged; never a fix). (4) A fix that starts or restarts an app (overlays, crewchief, streamdeck, simhub, wheel, bk) needs 2 minutes without keyboard or mouse input, except in the first 10 minutes after logon; the reason is logged when it waits. (5) The Doctor's detail and timings lines become labels (SMOOTH · 3 TO CHECK, IRACING READY · 1:13 AFTER LOGON). Tests: doctor-test (fixable, NOT FIXED, the voice item, each new check with a pretend path, the idle rule with a faked idle time), rig-apps, names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- (02:12, the live RIG picture after W31-A) RIG's VOICE row: the SAY line is cut mid-word by the PASTE KEY button ("SAY · GET OUT · VOLUM…"); rig.js should shorten it to `SAY · GET OUT · VOLUME UP` when the row lacks room and never cut mid-word. XS, with the next rig.js card.

## 38. Wave 32 (2026-12-05 02:18, from findings-pass-28.md): from the flag to a shared highlight

- **W32-A (S, Sonnet): the highlights tell the race's story.** `dash/src/highlights.cs` (and its test): one slot is reserved for the decisive pass (Story() already names it: tonight the P3 to P1 move at L9/10, the thumbnail's own frame) and one for the largest incident when there is one; the rest ordered by resulting position with later laps first; the reel stays under 180 s; the chapter words caps (START, PASS · P3 TO P1 · L10, INCIDENT · 4x · T6, BEST LAP, LAST LAP). Tests: races-hl / youtube-pack with tonight's moments (a fixture from the field log, pretend names).
- **W32-C (S, Opus): the recorder keeps the result.** `dash/src/recorder.cs`, `library.cs`. (1) A recovery (leftover segments after a restart) reads the old session's result (start, finish, field, laps, car, track) from its own log line or sidecar and writes them into the recovered session, so P4 of 19 is never NO RESULT; the .ibt-derived name is written once to the session's sidecar and the "named from its telemetry file" line is said once ever per session. (2) One disk threshold: RACES warns at 50 GB free (the same figure that keeps a race as segments) and a session kept as segments shows a chip (SEGMENTS · DISK). (3) Incident clips within 10 s are one clip; the debrief reuses the recorder's incident clips instead of cutting its own. (4) Look at why REVIEW's three corner clips (corners 7, 9, 2 of lap 5) do not match its cards (T1, T4, T3 with clip null) and either fix it if small or report the cause. Tests: recorder-test (a recovery fixture with a result in the log line; the sidecar name once; the 10 s merge), races-page (the chip), the debrief test, names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- **W32-D (S, Sonnet): the voice promises after it checks.** `dash/src/voice.cs`: "the last race" is the newest race WITH laps (never a practice or an abandoned start); highlights: when hl is null or hl.sec is 0 the words are NO HIGHLIGHTS YET and nothing is pressed; share: when the race is queued or sharing the words are WAITING, when shared ALREADY ON YOUTUBE; the say is spoken only after these checks (the 3 s window stays for a real share). Tests: voice-test (a races list with a practice first, a race with no highlights, a queued race, a shared race).
- **W32-B (S, Sonnet; after W32-C merges, deck part after W30-A): one word for the share state.** The server (youtube.cs / the library feed) sends a `shareWord` per race (PREPARING while it cuts, SHARING n %, WAITING · NO INTERNET, WAITING · 9 AM for the daily-limit hold, ON YOUTUBE · PRIVATE, SHARE FAILED · <word>, NOT SHARED, SIGN IN) and an `hlWord` (HIGHLIGHTS · MAKING for a race that ended in the last 10 minutes with no pack; HIGHLIGHTS 2:46; none); races.js shows them as they come; the deck's RACES screen and the voice say the same words (add-on bump). Tests: races-page, deck-races, voice-test, a copy lint across the three.

## 39. Wave 33 (2026-12-05 02:38, from findings-pass-29.md): the review's fixes, second round

- **W33-A (S, Sonnet): the Doctor keeps its hands off iRacing's folder.** `dash/src/doctor.cs`: the telemetry folder check reads the folder's attributes and effective access (no file is ever created under Documents\iRacing; rule 2), a null TelemetryDir is "not set", and the probe file stays for the vault's own field folder only; the vault-disk warn uses Recorder's 50 GB figure (bad below 15); a FIX press during a running check sets a rerun flag that runs once when the thread finishes, and asked[id] is cleared when the item turns ok. Tests: doctor-test (no file under a pretend iRacing folder; the 45 GB case; the press-during-run case), names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- **W33-B (XS, Sonnet): HOME and RIG send the fix the Doctor knows.** `home.js`, `rig.js`: the app row `overlays` presses `overlays_running` (and docFixable / DOC_FIXABLE agree); docAsk returns an ask that is already a label unchanged (VAULT DISK 12 GB LEFT stays). Tests: home, rig (every app id the pages send maps to a registered fix id, read from a fixture of the Doctor's fix list), pages-lint, copy-lint.
- **W33-C (XS, Sonnet): three voice truths.** `voice.cs`: state off reads ready once the provider is not off; Done() with a failure word clears say; the Press timeout is 20 s for keys that wait for the car (quit, skip, restart_race, getout) and 5 s otherwise. Tests: voice-test.
- **W33-D (S, Opus): the recorder's edges.** `library.cs` LeadLap: the cache is keyed on the field log's length and write time, races younger than 10 minutes are not cached, a null result is cached with a 60 s retry; `recorder.cs` IncJoins also requires !y.Ready; `highlights.cs` FromField never prints PASS · P1 TO P1 (a pass while leading is skipped). Tests: library (grow the log, call again), the recorder unit (two incidents across the Ready edge), youtube-pack (a pass while leading), names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- Items 9 and 10 (MORE / pickmore as steppers; REPLAY reads a fresh /replay before choosing RACES) join W32-B, which holds plugin.html.

## 40. Wave 34 (2026-12-05 02:54, from findings-pass-30.md): the phone in his hand

- **W34-A (S, Sonnet): the phone opens where he needs it.** `dash/www/phone/app.js`, `app.css`. (1) A cold open stays on HOME; the debrief opens by itself only when the session just ended (connected true -> false). (2) POSITION BY LAP becomes one strip of bars, one per lap, START, FINISH and LED FROM L n under it (the .bars css), no 48 px rows. (3) The pairing screen's words are labels (WRONG CODE, CODE EXPIRED · SCAN AGAIN, LOCKED · TRY IN 60 S, FORGOTTEN BY THE PC) drawn from the server's code (W34-C sends a code; until it lands map the sentence). (4) PHONES / PAIRED / FORGET match the guide's words (or the guide follows: one vocabulary); the AI RACE tab fits 375 px (measure; shorten to AI if it clips); the HOME stat Class is POS; Inc is INCIDENTS or the x count. (5) The tab bar hides while the search field has focus. (6) SOUND levels are bare numbers like the top screen. Tests: phone-test (HOME on a cold open; the strip for a 20-lap fixture; the pairing labels; the tab width at 375 px; the keyboard case), copy-lint, pages-lint.
- **W34-C (S, Opus): the phone's server tells the truth and expires.** `dash/src/phone.cs`, `replay.cs`, `rigpage.cs`. (1) Pairing refusals answer a code (wrong, expired, locked, revoked) and the phone shows the label; the server's sentence goes. (2) After 3 minutes of failed polls the client can learn the PC moved: /phone/state carries the PC's current address and RIG's row shows it (PHONE · 192.168.7.13); the pairing page says PC MOVED · SCAN THE CODE AGAIN when the stored address differs. (3) PhoneMayWhileSession requires inSession && !onTrack explicitly (the garage counts as a session). (4) A phone not seen for 90 days is forgotten (401; Seen exists). (5) One log line per phone command (the phone's short id and the command, never the token). Tests: phone-test / the phone unit (each refusal code, the expiry, the guard, the log line), rigpage, names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- **W34-B (M, Sonnet; after W34-A): the phone debrief is REVIEW's.** `dash/www/phone/app.js`: the debrief rows come from /api/review (already allowed for the phone): the header P1 · FROM P20 8x · +0.8 S, MEDIAN · FIELD · gap, BEST · rank · gap, OPTIMAL · FASTEST, the TIME LOST rows with n OF m CLEAN HERE, INCIDENT · L2 · T3, LED FROM L n; a lint that the phone's row labels are review.js's. Tests: phone-test with the review fixture, the label lint.

## 41. Wave 35 (2026-12-05 03:32, from findings-pass-31.md): the review's fixes, third round

- **W35-A (XS, Sonnet): the Doctor's folder read and the two disk figures.** `dash/src/doctor.cs`: AccessAllows returns true on any exception (unknown is not bad), ignores the ReadOnly attribute on a directory and skips deny-only groups; DiskState keeps 40 GB for the iRacing drive and VaultState the recorder's 50 GB for the vault. Tests: doctor-test (a seam that throws reads ok; a directory with the R attribute reads ok; DiskState(45) ok; VaultState(45) warn), names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- **W35-B (S, Opus): the phone's clock, replay and words.** `dash/src/phone.cs`: Prune never runs when now is earlier than the newest Seen or the device and forgotten files' write times (a clock jump forgets nobody), and a tick value that does not parse is skipped inside a try; `dash/src/rigstate.cs` PhoneMayWhileSession: rp* allowed when the replay flag is on (a replay he started), refused while live on track; `dash/www/phone/app.js`: a 401 reads `code` before needPair so a forgotten phone sees FORGOTTEN BY THE PC on a cold open; lapStrip sizes its gap by lap count and keeps one bar per lap (a lap with no position draws dim), and a failed startDebrief retries once. Tests: the phone unit (clock jump, corrupt ticks, the replay rule table), phone-test -LayoutOnly (the 401 code, a 40-lap and a 200-lap strip), rigstate, names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- **W35-C (S, Sonnet; add-on 1.17.8): the share words, exactly.** `dash/src/library.cs`: ShareWordOf maps each Halt message to a fixed word (FILE GONE, REJECTED, LOST, UNCONFIRMED, QUOTA; no word when nothing matches), SignedIn() is read once per list, LeadLap caches a young race with a 30 s retry; `deck-intro/plugin.html` raceState: a local fallback word per kind when the feed has no shareWord, and the SIGN IN word carries the ytsignin action; bump `$ver` to 1.17.8 (the lead installs). Tests: library (a table of the real Halt messages), deck-races (no shareWord; SIGN IN clickable), copy-lint, names, bom-lint, dead-code; irdash compiles with -NoDeploy.

## 42. Wave 36 (2026-12-05 03:54, from findings-pass-32.md)

- **W36-A (XS, Sonnet): the phone's three edges.** `dash/src/phone.cs` ClockSane re-baselines instead of latching: on a drift over 60 minutes it returns false once, resets wallAtStart and the stopwatch, and a later stable clock lets Prune run again (an overnight sleep must not switch the 90-day forget off until a restart); `dash/www/phone/app.js` lapStrip buckets laps when there are more than 300 (one bar per N laps, the best position in the bucket) so FINISH's bars are never clipped; the debrief retry's timer id is kept and cleared when the page or session changes. Tests: the phone unit (a 2 h jump then a stable clock: Prune runs on the second call), phone-test -LayoutOnly (450 laps fit: scrollWidth <= clientWidth; the timer cleared on a page change), names, bom-lint, dead-code; irdash compiles with -NoDeploy.

## 43. Wave 37 (2026-12-05 04:00, from the 23:34 cost line and findings-pass-21 item 8): the first minute after a start

- **W37-A (S, Opus): the start-up burst.** The first cost line after every irdash start reads about 5.6 s of CPU in the minute (23:34:10: `http 15164 ms; top routes ? 10015 ms, /api/library 4097 ms`) against 1.5 to 2.2 s in a quiet minute: the library's start-up scan (naming the recovered sessions from their .ibt files, the thumbnails and highlights of the newest five, the field logs) runs at once and in full, and an empty-path request (a client that connects and sends nothing, or a keep-alive probe) is counted as the route "?" for 10 s of wall. Rules: (1) the library's start-up work runs on a BelowNormal thread in slices (one session at a time, a short pause between), after the pages have been served once, and never while a session is on; the feed answers at once with what it knows and fills in as the scan goes (the page already re-reads the feed); (2) the empty-path request is named `(no request)` in the ledger and its wall time is not counted in `http`; (3) the cost line's first minute after a start is marked `start` so it is never read as a quiet minute. Measure: the first minute's CPU after a start before and after (perf_cost=1 is already in irdash.ini's hands; the lead flips it), and the time to the first /api/library answer. Tests: the library test (the sliced scan completes with the same result as the eager one; nothing runs during a pretend session), the cost ledger test (the "(no request)" route; the start mark), jobs, names, bom-lint, dead-code; irdash compiles with -NoDeploy.

## 44. Wave 39 (2026-12-05 04:14, from findings-pass-33.md)

- **W39-A (S, Sonnet): the pit part means what the key does.** `dash/src/racelive.cs` DeckPit: `tires` is true only when all four tyre bits are set (the TIRES key exe turns them off only then); `dash/src/library.cs` StartScan: the thread handle is set inside the first lock and t.Start() sits in a try that resets pending on failure (lists never stay light for good); `dash/src/gallery.cs`: a cost line written while the start scan has not finished carries "(scan)" after the "(start)" minute. Tests: the racelive unit (0x01, 0x03, 0x0F), library (a StartScan whose thread start throws leaves ScanDone true), the cost ledger test ((scan)), names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- **W39-B (XS, Sonnet): the phone's skeleton and clock, again.** `dash/www/phone/app.js`: show() drops a debrief that has no data when leaving the page (and renderLaps re-arms loadDebrief when it finds loading with no timer); the strip's bucket titles read "L901" for one lap and "L a-b" with both ends for an all-missing bucket; `dash/src/phone.cs` ClockSane: after a re-baseline it holds Prune off for 24 h of monotonic time (a sleep costs a day; a year's jump forgets nobody), and reads the time through the Now seam. Tests: phone-test -LayoutOnly (leave LAPS at 1 s, return, wait: a debrief or NOT READY, never a skeleton; the 901-lap titles), the phone unit (400 days forward: three Prunes forget nothing), names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- **W38-B (XS, Sonnet; after W38-A): the SAY line measured after layout.** W38-A merged (68fd3cf) but the live RIG picture at 04:20 still shows `SAY · GET OUT · VOLUME` cut before UP: fitSay measured before the fonts and the row were laid out. Rule: measure after `document.fonts.ready` and a frame (requestAnimationFrame), step the forms down while the span overflows (scrollWidth > clientWidth, with the row's gaps counted), run again on resize and after every draw of the row; the test renders at 1920 px with the real fonts and asserts no overflow and a text that is exactly one of the three forms.

## 45. Wave 41 (2026-12-05 04:35): the phone suite's order flake

- **W41-A (S, Sonnet; tests only): the pairing layout checks pass in any order.** tests/phone-test.ps1 (the layout section: the cold-open HOME check, the FORGOTTEN BY THE PC check, the pairing label checks, W39-B's leave-and-return check), tests/phone-layout.js (the mock irdash and the heartbeat): every layout check starts from a reset mock (paired state, session state, the heartbeat paused or running as that check needs) and leaves it reset; the section passes five runs in a row in two orders (the current one and reversed); the cause of the leak is written in a comment at the reset helper. Tests: phone-test -LayoutOnly five times (all green), the -Unit part unchanged.

## 46. Wave 42 (2026-12-05 05:09, from findings-pass-34.md)

- **W42-A (S, Sonnet): five small edges.** (1) phone.cs ClockSane: holdUntil is not extended while a hold is already running, so a PC that sleeps every night still forgets after 90 days. (2) rig.js fitNow: when even the shortest SAY form fails the row test but the span itself fits, keep the shortest form (an unrelated overflow never hides the line); fitSay's fitWait also resets on a 3 s timeout. (3) library.cs / gallery.cs: the cost line reads (scan) only while the scan thread is working a session, not while it waits in Jobs.Free. (4) tests/run-all.ps1: the nightly runs phone-test with -Reverse on alternate nights (odd days). Tests: the phone unit (a 2 h drift once per simulated day for 100 days: the forget still runs), rig (the narrow-row case keeps SAY · GET OUT), the cost ledger test (a waiting minute is plain), run-all -SelfTest (the alternate-night rule), names, bom-lint, dead-code; irdash compiles with -NoDeploy.

## 47. Wave 43 (2026-12-05 07:44, from the full sweep's triage): the old reds and the guard's gap

The full run-all of 05:17 to 07:22 found 39 red suites. Triage (T1, T2, T3): five were stale words from tonight (fixed), two were tonight's regressions (fixed: the HIGHLIGHTS word's hand-made minutes; the map's 20 px labels under the 24 px floor), and about thirty predate tonight: suites nobody has run since their subject moved (races-screen still serves /api/rec/races, spotter-tap keys that no longer exist, P4-era RIG rows, pbdelta's VS cycle, workbench and race-field against old shapes, corners' Road Atlanta file, youtube-guide's path) or live suites that need the hook. A red that nobody reads is worse than no test: each is brought to the current truth or retired with a line in its header saying why.

- **W43-A1 (M, Sonnet; tests only): the deck's old reds.** deck-review, races-screen (its fixture serves /api/library), spotter-guard and build-irdeck (spotter-tap is gone: the SPOTTER live key), restart-spotter, deckspeed, tow-wait, drivepick, pickname (fnv, the retries, career-cache), friends (the four), and replay's expectations for W30-A (22 a page, BACK at 6,3, the PICK CAR blanks; the lead runs replay-test live). For each: STALE -> the current truth; a check about a feature that no longer exists -> removed with a header line; a check that finds a real fault -> report it, do not change the product. Offline suites run in the worktree; live ones (replay, replay-jump, friends-live) are prepared and listed for the lead.
- **W43-A2 (M, Sonnet; tests only): the pages' old reds.** laprules, page-audit (a 12-hour time), reload, share (IN FILES), data-truth (the week's laps), contract-old-irdash (TURN n cards, +0.310, RIG with no rows when all is well), workbench, race-field (Fmt.time's three decimals), pbdelta (the VS cycle and the reference file), race-real (P5 /18, the fuel chip's unit, &name= on the trackmap fetch), corners (the published Road Atlanta file), perf (the baseline marker), youtube-guide (the client.json path; no dash\yt in the tree). Same rules; live ones listed for the lead.
- **W43-B (XS, Sonnet): the guard's gap.** tests/guard.ps1: from a worktree, a suite is refused when its text sends anything to the live port other than a GET (a regex for :8199 with /api/do, /api/guest/do, /api/keymsg, /api/doctor/run, /api/nightly/run, /phone/pair or any POST) even when it never reads the hook or the lock (friends-test drove the live irdash from a worktree at 07:40 and restored it; the W20-A rule keyed on LiveRoot only). Tests: worktree-guard (a pretend suite with /api/guest/do is refused from a pretend worktree; an offline suite against :8299 still runs).
- **W43-B2 (S, Sonnet): the guard at the moment of sending.** W43-B's text rule refuses 32 suites from a worktree, among them deck-polish, keymsg, doctor, phone, copy-audit, mydrive and perf, whose offline parts builders ran all night against a pretend irdash. Replace it: tests/guard.ps1 defines, when run from a worktree without the lead's switch, wrappers that shadow Invoke-WebRequest and Invoke-RestMethod (and a Paddock-Send helper for any curl.exe use the suites have: grep for curl in tests\*.ps1 and route those through it) which refuse at the moment of sending any request to the live port (8199 on localhost, 127.0.0.1 or [::1]) that is not a GET of a read route (/state, /health, /doctor, /api/library, /api/review, /api/addon, /api/voice, /deck/summary, /phone/state, /replay, /sessions, /official/*, /app/*, /v2/*), throwing "NOT RUN: worktree (a live send was refused: <route>)"; requests to 8298/8299 and every other host pass; the W20-A LiveRoot rule stays for the suites that read the hook; the text rule is removed (keep the # paddock-offline marker harmlessly). Tests: worktree-guard (from a pretend worktree a wrapped Invoke-WebRequest to :8199/api/do throws before any connection; a GET of :8199/state passes; :8299 anything passes; the lead's switch opens all; the seven live suites' sends are refused in a dry stand-in), and deck-polish, keymsg, doctor and phone -LayoutOnly still run from a pretend worktree against the pretend irdash.

## 48. Wave 44 (2026-12-05 08:26, from findings-pass-35.md): the OFFICIAL path tells the truth

- **W44-A (S, Sonnet): the OFFICIAL press says what happened and never clicks blind.** `dash/src/official.cs` RunIrdeck passes `--key official` on both calls (HOME's ofdry too) so every outcome reaches the top screen; `src/keymsg.cs` SayTable rows for the official register --dry results: OFFICIAL PAGE OPEN (ok), SERIES NOT ON PAGE (no), IRACING IS NOT OPEN (no), IRACING APP PAUSED (no), IRACING DIALOG OPEN (wait), IRACING BUSY (wait, the UI lock); `src/official.cs` OfMap: UiAwaitLive first (the frozen-tree check START uses), DialogOpen before the Official click (an update or Test Drive dialog on top refuses with IRACING DIALOG OPEN), PlaceOnCentre and MarkStart("official") on the register --dry path, the page poll up to 6 s as TdLookup does instead of a fixed 3.5 s; CmdNav's Official path the same checks; a 20 s OPENING IRACING re-say when rigon runs first. Nothing clicks Register or Join (Peter's decision, item 1). Tests: keymsg (the rows), the official unit / journeys (a frozen tree refuses; a dialog refuses; a slow page loads within 6 s; the mark is set), deck-behaviour, names, bom-lint, dead-code; irdash compiles with -NoDeploy.
- **W44-B (M, after Peter's yes): REGISTER and JOIN.** Not started: the OFFICIAL key clicks Register on the verified row inside the window, waits for the session to open, clicks Join, picks the car and the last setup, and the words run REGISTERED · 18:15, JOINING, IN THE CAR; a REGISTERED state on the key; an auto-join at T-2 after one press.

## 49. Wave 45 (2026-12-05 14:56, from findings-pass-36.md): a no-lap recording that never left the pits, and three log truths

- **W45-A (XS, Sonnet): never keep a recording in which he never drove.** `dash/src/recorder.cs` IsBlip: zero counted laps and the car never left pit road (a fact the recorder gathers from the live telemetry: OnPitRoad false / track surface OnTrack at any point) is a blip whatever its length, dropped as a short blip is today; zero laps after leaving pit road (an out-lap crash) stays. The facts file rec\open-<id>.json carries the new fact so a recovery after a restart knows it. Test: recorder-test cases for 95 s / 0 laps / never left the pits (dropped), 95 s / 0 laps / left the pits (kept), 60 s / 0 laps (dropped as today).
- **W45-B (XS, same builder): three log lines tell the whole truth.** `dash/src/field.cs` "field: logging session" names the AI mode, level, min and max (ailevel's level.json) when the event is AI; `dash/src/recorder.cs` "recorder: session <id> started" names the local start clock (the UTC id stays: files and links use it); `dash/src/gallery.cs` says "the sim is closing" instead of "the sim is running" when iRacing disconnected within the last 3 s. Tests: field / recorder / gallery suites' source and log-line checks.

## 50. Wave 46 (2026-12-05 15:05, from findings-pass-37.md): an official race is told apart, and told the truth

- **W46-A (S, Opus): a grid place for a late joiner.** When QualifyResultsInfo has no row for him (grid 0), his CarIdxPosition at the last sample before SessionState 4 in the Race sub-session is the grid: the recorder's sidecar `start`, racelive's gained and PlaceRule's fallback all take it before the first-line-crossing rule; log "grid: P20 from the parade order (not in the qualifying results)".
- **W46-B (XS ×3, same builder): estimates say so, limits are shown, names are told apart.** `iR EST +18` wherever Fmt.result prints the change (REVIEW line, HOME tile, RACES) and the YouTube description says "iRating about +18 (estimated)" with no from-to span; `4x / 17` in REVIEW when the limit is known (the limit rides in the story); Surname() adds a first initial to both when two real drivers share a surname.
- **W46-C (S, same builder): OFFICIAL · P12 / 20 · SOF 1450.** The story result carries `official` (debrief already emits it), the field's average iRating (`sof`) from the field log and the series' short name when WeekendInfo SeriesID matches irdash's season.json (else nothing); REVIEW's header, the RACES card and HOME's tile show OFFICIAL · GR86 CUP · P12 / 20 · SOF 1450 for an official race and AI RACE · P12 / 20 for one with AI cars; a Test Drive is unchanged.
- **W46-D (S, Sonnet): the start lights.** flags.js and tools\df8-flags.js (both copies, one test reading both): StartSet (0x40000000) shows SET in red with the box red; StartGo (0x80000000) is GREEN; StartReady and StartHidden change nothing. The DF-8 script is applied by the lead with tools\df8-apply.ps1 when the rig is free.
- **W46-E (S, same builder): the analysis side keys laps by session.** analysis.cs and career.cs: a lap is (session, lap number), so a race lap is never dropped for a clean practice lap of the same number, and the per-file type is the lap's own session's type.

## 51. Wave 47 (2026-12-05 15:15, from findings-pass-38.md): nothing on the deck can hurt him in an official race

- **W47-A (M, Sonnet, irdeck):** one helper `SessOfficial()` (WeekendInfo `Official: 1` in the session info) and `SessState()`. In an official session FRIENDS / every guest command, KIDS and PAUSE refuse with NOT IN AN OFFICIAL RACE (PAUSE: NO PAUSE · OFFICIAL RACE); LOCK refuses in any session (NOT DURING A SESSION); GET OUT and RESET CAR refuse in an official Race sub-session while SessionState is 2 or 3 (NOT BEFORE THE GREEN); RESTART checks before it says RESTARTING; TO RACE's "finish" waits for his own flag (SessionState 6, or his car stopped or on pit road after the checkered), else FINISH YOUR LAP. While the sim process runs and the SDK is not connected, DRIVE's start plan and OfMap refuse with IRACING LOADING. OfMap closes a window over iRacing's Home with LeaveToHome's verified close and carries on (WINDOW OPEN · DID NOT CLOSE only when that fails); HOME out of a session with the results page open calls LeaveToHome. SayTable rows and the guide's words follow.
- **W47-B (M, Opus, irdash + add-on):** `rig.official` in /state (from WeekendInfo); Guest.Do refuses every guest command and Guest.Tick skips `hold` in an official session (KeyMsg NOT IN AN OFFICIAL RACE); GuardDo / GuardRoute treat a running sim process as a session (SessionOn || the watcher's sim state running or loading); the /api/do refusal says NOT DURING A SESSION; replay.cs's refusal while driving puts NOT WHILE DRIVING on the top screen; voice restart_race / skip refuse before speaking when the session is official; the add-on's FRIENDS screen shows NOT IN AN OFFICIAL RACE and sends nothing when rig.official is true (`$ver` 1.17.10; the lead installs it with tools\addon-update.ps1).

## 53. Wave 49 (2026-12-05 16:05, from findings-pass-39.md): the season rollover is one press or none

- **W49 (M, Opus): the schedule tells the truth through the off week and into the new season.** HOME: while `season.over` is true SEASON OVER · NEW SEASON SOON, or NEW SEASON · LOAD when a season PDF is found in Downloads or data\official; in a week with no race for him OFF WEEK · NO RACE (the three week-13 series he cannot enter) instead of NO RACE THIS WEEK; TRACK NOT OWNED · <track> for a week of his series blocked by a track he does not own; a race that is not his series is only a plain NEXT row (no hero, no gold button). The deck's OFFICIAL key face says NEW SEASON when over and no race is within the hour. RIG gets a Doctor line SCHEDULE OLD with FIX = load the newest season PDF found locally (ImportFile; a real irdash route /official/import?name= as the header comment promises; never a download). With autodownload=yes in profile.ini, FetchIfAllowed derives the next season's page (20xx-sN from the season name) once `over` is true, so a yes given once keeps working; autodownload=no stays a no (Peter's yes is pending). season.json is archived as season-<season>.json before an import and SeriesLabelFor matches against every kept season. mine.txt: when no saved key matches the new schedule, the one-car series with his car (GR86) is his; when two series match a week, the key in mine.txt wins. Tests: the official suite's fixtures (a season over, an off week, an unowned-track week, a renamed series, a two-series week, an archived season), home, rig, deck faces, doctor.

## 54. Wave 50 (2026-12-05 16:18, from findings-pass-40.md): the day's own regressions

- **W50 (S, Sonnet): the official-race refusals keep his own settings and keys working.** irdeck guest.cs: `off`, `restore` and `voice` always go through (they put his wheel strength and CrewChief name back); irdash Guest.Do refuses only the friends-mode verbs (on, start, reset, next, line, coach, board, car, track, driver, wheel, adddriver, deldriver, hold): voldown, volup, seatdown, seatup, getout, off, restore, voice pass; voice "friends off" passes. SessOfficial / SessBeforeGreen also require the sim process. HOME's results-page close not while the sim is loading. BeforeGreen covers SessionState 1 to 3 of an official Race. debrief.cs: the parade place only when there is no qualifying row, class place against class place. partial.cs copies SessionNum. Tests: journeys / deck-behaviour (the verbs), session-guards (the refused set), voice, placerule / review (a qualifying row wins; class gain), the analysis suite (a partial lap is its own lap), names, bom-lint, dead-code.

## 55. Wave 51 (2026-12-05 16:48, from findings-pass-41.md): the phone, the deck and the YouTube text say what the top screen says

- **W51 (M, Sonnet): parity of the official-race facts.** Phone: Fmt.result gets incLimit, official and sof at its three calls (REVIEW and the two debrief fallbacks) and the card / Result label is Fmt.raceKind of the review result when ready (OFFICIAL · GR86 CUP, AI RACE, RACE). Deck (add-on 1.17.12): REVIEW key 0 says FROM P20 when the start equals the field, key 3 of the review row says OFFICIAL over SOF 1450 (or AI RACE) at 16 px from the review result, the RACES open card says OFFICIAL / AI RACE / RACE from the library row's keys. YouTube pack: Facts carries Official, Ai, Sof, Series (SeriesLabelFor) and IncLimit; the About text's second line adds · OFFICIAL · <series> · SOF 1450 · 20 cars (or · AI race), the series goes into the tags and the titles' series slot, "4x of 17 incidents" when the limit is known. Tests: phone (-Unit / -LayoutOnly), deck-polish / deck-render, youtube-pack, cuts, library, review-card fixtures with the official race (tests/fixtures/review/card-race-official.json), copy-lint, design-lint, names, bom-lint, dead-code.

## 56. Wave 52 (2026-12-05 16:50, from the live OFFICIAL press at 16:49): the press in 3 s, not 8

- **W52-A (XS, Sonnet): OFFICIAL's sidebar click tries the hyperlink first.** The live press (16:49:46 → 16:49:54) spent 5 s in "not found: Official (type=button, 110 controls seen)" before CmdNav's hyperlink fallback pressed it (iRacing's sidebar OFFICIAL has been a Hyperlink since 21 Oct). `src/official.cs` OfMap calls CmdNav for Official with the hyperlink type first (the button as the fallback, same 2.5 s timeout), so the page is open about 3 s after the press. Test: official-test source check; deck-behaviour's nav case if one exists.

## 57. Wave 53 (2026-12-05 16:56, from findings-pass-42.md): the edges of waves 49 and 50

- **W53 (S, Sonnet):** SetCrewChiefName keeps cc_pending while a session is on (as while the car moves) and finishes after it, so a FRIENDS OFF mid-race never restarts the spotter; debrief's places gained in a mixed field use class places on both sides (first.CPos, the class parade place); the next-season fetch advances from a PDF scheduleurl too (SeasonPage(seasonName, 1) once over); the kept season-<slug>.json is never overwritten (suffix); a PDF in use says PDF IN USE, not NO PDF; /official/import is a guarded route (a loading sim counts). Tests: journeys / deck-behaviour (the CrewChief rule from the fixture), placerule / review (mixed-field gain), official unit (the three import edges), session-guards (the route), names, bom-lint, dead-code.

## 58. Wave 54 (2026-12-05 17:33, from findings-pass-43.md): the edges of waves 51 to 53

- **W54 (S, Sonnet):** guest.cs SetCrewChiefName clears cc_pending when CrewChief already has the wanted name; holds the change while the session is official or the car is on track or the sim process is loading, and otherwise keeps the old stopped-car rule (friends still get their name between drivers in a Test Drive); irdash Guest.Tick skips `guest voice` while a session is on or the sim loads (no irdeck start every 15 s, no log line, no state.ini rewrite). official.cs: a downloaded season older than the loaded one is refused by ImportBytes (the pinned PDF never puts last season back); a PDF gone between the check and the read says NO PDF. debrief.cs: a mixed field writes positionsGained only when both sides are class places. Deck (1.17.13): FROM P<n> only when the field is over 1. Phone: format.js cache tag ph5. Tests: journeys / deck-behaviour (the three CrewChief rules from the fixture: official holds, on-track holds, stopped in a Test Drive changes), session-guards (Tick skips), official unit (older season refused; NO PDF on a vanished file), placerule (both-sides rule), deck-review (FROM P1 absent), phone layout (the tag), names, bom-lint, dead-code.

## 59. Wave 55 (2026-12-05 17:39, from findings-pass-44.md): nothing fires by itself when a race is near

- **W55 (M, Opus): RaceSoon.** `RigState.RaceSoon` (irdash) and the tooling guard's `Get-RigBusy` (tests\guard.ps1, used by build.ps1, tools\addon-update.ps1, tools\deck-refresh.ps1 and the test hook) both say busy from 60 minutes before to 45 minutes after the next race of his series (/official next.countdownSeconds; the schedule's own clock), with the reason "official race in N min". While RaceSoon, SimLoading or the START mark: Jobs.FreeNow is false ("jobs: held, official race in N min", once); the Doctor's app fixes and KeepDash hold (a FIX press still works; KeepDash uses SessionOn); Watch.Recover logs "would clear" and does nothing (and its launcher wait becomes 180 s); share.cs Allowed also refuses while SessionOn. The stale irdashies launch entry (app-1.1.0) that errors after every Stream Deck restart is found and, if it lives in the repo (deck pages, rigon's app list, a .cmd), fixed; if outside, reported with its exact location. Tests: session-guards (RaceSoon from a fixture countdown; Jobs held; Doctor fixes held; Recover inert), the guard's own test (worktree-guard / guard-test: Get-RigBusy refuses in the window from a pretend /official), doctor, jobs, share, names, bom-lint, dead-code.

### 59a. W55 decision (2026-12-05 17:59): "his race" is the first race of his series at or after the evening hour
His series runs every 30 minutes, so "60 min before the next race" would hold everything all day. RaceSoon and the tooling guard's window are built on the first race of his series at or after profile.ini `evening=` (18): 17:15 to 19:00 on a day his series races (today's until 45 min after it starts, then tomorrow's). That window holds deploys, tests, the add-on install, deck-refresh, the Doctor's automatic fixes, KeepDash and Watch.Recover. Jobs (review, highlights, thumbnails, share) are NOT held by it: they hold only while the sim loads or within 10 min of a START / OFFICIAL press, so an evening Test Drive's REVIEW still comes in seconds.

## 60. Wave 56 (2026-12-05 18:12, from findings-pass-45.md): the edges of waves 54 and 55

- **W56 (S, Sonnet):** the Doctor's automatic fixes hold only while the sim loads or within the START mark (Doctor.HoldWhy = RigState.JobsHoldWhy), so a spotter that dies at 17:30 is restarted as on any day; the START-mark hold on Jobs ends once a session has connected since the press (a 5-minute Test Drive's REVIEW comes in seconds); a paused session-file join never starts ffmpeg twice (rc -1 excluded); RaceSoon counts a race that has started as the previous one (true through the race); the guard reads hisRace.t against the clock and falls back to data\official\schedule.json when irdash cannot answer, and says "started N min ago"; QuickMissing keeps tracking a missing app while held; Guest.Tick skips `guest voice` only for an official session, while driving or while the sim loads; Jobs check the holds only when a when-free job is queued. Tests: session-guards, jobs, doctor, recorder-owner / ops-o1 (the rc -1 case), worktree-guard (the fallback and the word), names, bom-lint, dead-code.

## 61. Wave 57 (2026-12-05 19:12, from findings-pass-47.md): the last edges of the day

- **W57 (XS, Sonnet):** recorder.cs keeps the picture-only fallback on a timed-out sound join and skips it only for a paused join; doctor.cs QuickMissing re-arms t.Missing while held so the 45 s run again after a hold ends; jobs.cs picks a when-free job only when the holds were asked in that same look. Tests: ops-o1 / recorder-owner (timeout → picture-only, paused → no second ffmpeg), doctor (the re-arm), jobs (the gap), names, bom-lint, dead-code.

## 62. Wave 58 (2026-12-05 19:22, from findings-pass-48.md): the share after an official race says the right thing at once

- **W58 (M, Sonnet):** the Race review is rebuilt when the recorder writes the race's session file (Review.QueueLast again, or LastJob retrying at +90 s while incidents is null), so the RACES card, the deck's open card and the REVIEW row say OFFICIAL · GR86 CUP within a minute of leaving the sim; the deck's SHARE LAST RACE key names only a race newer than the sim's last close; the share toasts and key messages are labels (SIGN IN FIRST, ALREADY WAITING, ON YOUTUBE ALREADY, NOTHING TO SHARE, SHARING 1, TALK FIRST · NO COMMENTARY) while voice keeps its spoken sentences; a SHARE HIGHLIGHTS key at (4,2) on the deck's race card shows the hlWord (HIGHLIGHTS 2:46) and sends raceshare id:h (add-on 1.17.14); an upload paused by the next session says WAITING, not a frozen SHARING n %; the YouTube description and tags use the full series name ("Toyota GR86 Cup"), the screens keep the label. Tests: review / library (the rebuild on the session file; the words), youtube-pack / cuts (the full name), deck-races (the key, the newer-than-close rule), share offline, copy-lint, design-lint, names, bom-lint, dead-code.

## 63. Pass 50 (2026-12-05 23:20, read-only, Sonnet): tomorrow's step-by-step checked against main
- 19 claims true, 4 false, 9 misleading, 5 not verifiable from code; the report is polish/findings-pass-50.md (saved by the lead; the reviewer could not write it).
- Rulings. The Doctor's automatic fixes stay unheld in the race window: W56's decision stands (a spotter that dies at 17:30 is restarted, Peter away 2 minutes); only the stale comment at doctor.cs 268 was corrected, no code change. HOME and the deck count to the NEXT GR86 race (every 30 minutes) by design: the series runs all day and "next race in 14 min" is the truth; hisRace stays the proxy for the deploy/test window only, not projected onto HOME. The OFFICIAL key's 10-minute flip and 5-minute Test Drive quit repeat before every race: by design (he pressed it for a race). The seven text fixes went into NIGHT-2026-12-05.md with a sixth question for Peter: may Paddock close iRacing left open overnight (tonight it blocked every suite from 19:36, so W58 waits for the morning).
- Later, not before the race: the deck's REVIEW and RACES keys could carry 4x / 17; a blank series label when two series fit car, track and week stays OFFICIAL · SOF (as now).

## 64. Pass 51 (2026-12-05 23:40, read-only, Sonnet) and wave 59: what the logs of the last 30 hours say
- Report: polish/findings-pass-51.md (saved by the lead). Four real problems, ten slow-or-odd items, eleven noise groups, eight cards proposed.
- Rulings. Done already: OFFICIAL-NAV-NO-WAIT (W52-A, 1.4 s live at 17:28), the /api/voice header (1.17.1, 2026-12-04 22:07), SCHEDULE-AGE (W49's SCHEDULE OLD and season.over). Kept for after the race: PADDOCK-COST-DRIVE (measure first with perf_cost=1 for a week; 117 fps and 0 dips today, the top screen's gpu 11 % is the bulk), LOG-QUIET-START (one start line, repeats on change, [test] prefix: many suites grep the log, so it needs a full green run afterwards), the recorder's UTC ids (internal; the library names sessions from the telemetry file). The `find` at 89-96 % of a core on 12-04 was an agent's sweep during Peter's drives: AGENTS.md now forbids it at normal priority while the sim runs.
- **W59 (Sonnet, S+S+S+S, irdash + tests, no add-on change):**
  - W59-A: the add-on install's "connected" check matches the add-on's real traffic. Since 1.17.0 every install (six today) first logs "has not stayed connected after 41-44 s" and connects 40-141 s later (1.16.0: 3-5 s), although the add-on's first request with the secret arrives 4-7 s after the install begins. addon.cs Settle/Connected/RealConnectedSince want Showcase.DeckPollAge < 4 s, which only the heartbeat (Showcase.Beat) or a who=deck request refreshes; the builder finds which request the new add-on page sends first and counts it (any request carrying the add-on's secret since t0 is the add-on alive in the current app), logs the poll age when it gives up, and leaves W48-A's late timer as the fallback. Tests: addon-test (a pretend add-on polling every 5 s and one every 30 s without who=deck: the install says done within 6 s of the first request, never "not stayed connected"), the existing late-timer cases still pass.
  - W59-B: irdash logs "irdash: stopping (<why>), up N min" on every orderly stop and "http: first request served N ms after start" once, so a deploy's outage can be read from the log (today 15 restarts showed only "starting"). Tests: the deploy/lock suite or session-guards reads both lines on a hooked restart.
  - W59-C: a lint over deck-intro/plugin.html: every POST fetch carries the X-Paddock: 1 header (1.17.0 posted /api/voice without it for 7 minutes on 12-04). Tests: addon-test or copy-lint gains the check; it fails on a stripped copy of the file.
  - W59-D: the perf sampler's "busiest other" names the process's command line (first 80 chars) when it is a shell tool (find, grep, rg, powershell, python), so an agent's sweep is caught by name. Tests: perf-test with a fake busiest-other entry.
  - Branch from main; no add-on version bump (W58 takes 1.17.14); suites cannot run while the sim is open: the builder builds with -NoDeploy, writes the tests, runs bom-lint, and reports which suites the lead must run behind the guard.
- **W59 built (2026-12-05 23:55, Sonnet):** 17f2d92 (A), 8ad10a3 (B), 4c1b4cc (C), 332968d (D) on worktree-agent-a72274ac2622a2803; the root cause of A confirmed by arithmetic (a 5 s beat against a 4 s window and a 5 s hold; the beat and summary carry no secret, so the window and the secret rule are both needed). Lead review on the branch: sound; one slip, the run marker dash\irdash.run was not ignored (rule added on main). Suites to run behind the guard after the merge and the irdash deploy (they test the live exe): tests\addon-install-test.ps1 first, then tests\server-load-test.ps1 and tests\perf-test.ps1; a real deploy logs "the previous run left no stop line" once (the old exe has no hook).

## 65. The zero-AI-tell pass (2026-12-06 07:17-08:00): Peter's "full de-slopify push for the copy and UI, 0 AI tell"

**What was found first.** The first copy audit (AU-1, `tests\copy-audit-test.ps1`) passed with zero hits, but it read only the v2 frames, the
phone, the add-on and seven C# files, and its table had no first person, no reassurance, no questions, no ellipsis, no generic error, no
marketing word, no hedge. Widened to every surface (the 1000x app, every `dash\src` string that is not a log line or code, irdeck's key
lines, the `.cmd` windows, the docs Peter reads) and to a second table, it found 47 hard hits, 8 `.cmd` lines and 4 doc lines, with 266
soft notes (Title Case, two sentences, Paddock naming itself, a stop at the end of a one-liner). The rules are `docs\COPY-RULES.md`,
"Second pass: zero AI tell"; the test's `-SourceOnly` run reads files only and runs any time, sim open or not.

**Rulings.** Paddock is not a person and does not chat: no "I'll try again", no "One moment", no "Is it muted?"; a one-line status is the
fact, then ` · ` and the action, no full stop, no second sentence; a progress word has no ellipsis (SENDING, FIXING, READING, LOADING);
REVIEW's cause and try-this lines are impersonal (`Braked 14 m earlier than the best lap`, `Brake later: at the best lap's braking point`);
`FINISH YOUR LAP` is `FINISH THE LAP`; `DAMAGE ?` is `DAMAGE · NOT READ`; the voice assistant's spoken `say` is cleaned in code (openers
stripped, `!` to `.`, an "I/we/your/?" say replaced by the intent's fixed words) and the prompt says so; the YouTube word filter refuses the
second table's words and emoji. Kept on purpose: `PADDOCK OFFLINE` (the brand's own banner, ten pins), `THANKS` as the chat key's line, the
YES / NO screens' two-word questions (`SHUT DOWN?`, `SLEEP?`, `LOCK?`), the Doctor's evidence sentences and the coach's report prose with
their punctuation, Windows', Google's, iRacing's and SimHub's own names (exempt by name in the test), the guide's bold key names with a
colon, "you" in the manual.

**How it was built.** An integration branch `deslop-base` = main + W58 + W59 (both reviewed, unmerged because the sim never closed), so the
builders saw the newest strings and merge back cleanly. Four Sonnet builders in worktrees, disjoint files: A the www screens (+ a visual
pass and design-lint section 9: no backdrop-filter, no transition: all, no hover transform, no gradient outside design.css, no emoji, no
skeleton/shimmer/spinner, no "Loading…"), B irdash's strings + voice + YouTube words, C irdeck + add-on + `.cmd` windows, D the docs + the
audit's cut-phrase list + run-all's change detection. Every pin in tests and fixtures updated by the builder that changed the word. After
the merges: 0 hard hits on every surface, 177 soft notes left (all judged), both programs compile without deploying. Lesson: worktrees
made from inside a worktree with a relative path nest under it; make them from the main checkout's path.

**Pending (the sim has been open since 2026-12-05 19:20; Peter was on track at 08:00).** The offline suites run in `deslop-base` by the
parked runner the moment the guard opens (gives up at 15:00); then main fast-forwards to `deslop-base` (= a www deploy at the next
dashboard reload), irdash deploys, irdeck rebuilds (two key lines changed), the add-on installs 1.17.14 (W59-A's live proof). Nothing
new goes live after 15:00 today: his first official race is at 18:15. The full copy-audit (screens, against the live server) runs on main
after the deploy. Open for Peter: none new; the six questions of NIGHT-2026-12-05 stand.

**Deployed (2026-12-06 10:01-10:15, Peter: "Deploy before 15:00").** The integration suites ran at 08:56-09:30 when the sim closed: sixteen
reds, all fixed by 10:00 — my conflict resolution had taken builder A's whole copies of two commentary test files and so dropped builder
B's pins in them (lesson: `git checkout --ours <file>` is the whole file, not the hunk); five pins to the new words; two guide lines over
20 words; W58's own untested slips (its `simClosedMs` now leads the library JSON, its share-sentence check was case-insensitive and matched
its own label, youtube test 6 expected `sharing` where W58 now says `queued`, the RACES page held `ON YOUTUBE ALREADY` itself); and the
card test measured a 985 px viewport (headless Chrome's `--window-size` is the outer window; now 1936x1175 = the real 1920x1080, as the
off-track lint). Then main fast-forwarded (97 files), irdash deployed (health in 2 polls), 20 of 20 key exes updated, add-on 1.17.14
installed: `addon: Stream Deck back, add-on connected after 11 s` (W59-A's live proof; it used to say "not stayed connected"). On main:
copy-audit 44/0 with 0 screen, source, doc and cmd hits, perf 93/0, commentary 146/0, addon-install 77/0, keymsg 159/0, deck-behaviour
208/0, deck-races 113/0, review 138/0, youtube-pack 141/0, library 329/0, names, guide-lint 118/0, design-lint 100/0 (section 9 in).
Two more found on main after the deploy and fixed: the perf page's "with about 22 cars" (a median: now "with 22 cars") and a short-voice
reply ("What you said did not arrive whole") hidden on a log line. The October copy of the audit at the repo root is gone. The deck
pictures of W58 were right but for the YouTube link pair's dangling dot (LINK · | PAGE → LINK | PAGE).

**Open: W60-A (carded).** `tests\server-load-test.ps1` (its own irdash on port 8499, the 12 Nov race replayed) fails three November
ceilings deterministically: two deletes of `vault\rec\open-*.json` during the session (the recorder's open-segment markers), 20 process
lookups by name during the session (`quietpc.cs:157` polls OneDrive 13 times, the sim-priority check 4, the Doctor's apps 3; the W0-3
ceiling of zero dates from full `Process.GetProcesses()` scans) and 49 threads against a ceiling of 48. Cheap lookups, but the test is
the rig's fps guard: make them cheaper or re-justify each ceiling with a number. Not today (race day).
