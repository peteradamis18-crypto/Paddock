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
8. Tabular digits everywhere; numbers right-aligned, names left-aligned; body text 24 px or more, rows 40-72 px, headline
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
- **E. Standings** 952,136,944x920: every car, grouped by class with a class header, rows 40-72 px (auto to fit, window
  around YOU with the leaders pinned only when the field does not fit at 40 px). Columns: P (bright), `#` on the class band,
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
