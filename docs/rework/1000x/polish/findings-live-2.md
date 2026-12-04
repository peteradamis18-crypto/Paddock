# Findings from the live pictures, round 2 (2026-12-03, 21:00, real data)

Judged on the deployed pages with Peter's own sessions (live2-home/races/review/rig.png of 21:00), the live grid picture
`docs/rework/1000x/live-race-screen-2026-12-03-2014-grid-r4.png`, and the R6 fixture pictures (r6-finished/black/grid/sixty/three).
Code read on main at 11d65bf. Nothing here repeats `findings-next.md` (I1-I17, N1-N11). Ranked by what Peter notices first.
S = under an hour, M = an evening. Data checked offline in `dash/data/review/*.json`. (Written by the critic agent; saved by the lead.)

**1. Abandoned restarts show as last-place finishes: `P12 /12 =` on 4 of 9 RACES cards and HOME's top MY RACES row.** (M)
- `mx5 … 2026-12-02 18-50-33.json` has `laps:1, best:null, result:{finish:12,start:12,field:12}`: he restarted and the sim filed
  him last. Peter reads four last places he never raced.
- Fix: `F.abandoned(r) = r.isRace && !(r.best > 0) && (r.laps || 0) <= 1` in `Fmt`. RACES card: the P row becomes `DNF` (96 px,
  600, `--ink-3`) + `LAP 1` (36 px `--ink-3`); no `/12`, no `=`, no incidents. HOME drawMine filters them out before `slice`.
  RACES keeps them under ALL only. Files: `app/lib/format.js`, `app/pages/races.js` (~l.98), `app/pages/home.js` (drawMine ~l.252).

**2. REVIEW names the corner twice: `Left Hook · Left Hook`.** (S) `cornerName()` always appends the name. Fix: `review.js:31`
append the name only when it differs from the label (case-insensitive); test. (Sent to S1.)

**3. HOME's countdown `14:17` at 96 px reads as a time of day, above `TODAY 21:15` and beside a clock face.** (S)
- Fix: above 10 min, `14` (96 px, 600, `--ink`) + `MIN` (36 px, caps, `--ink-3`), repainted once a minute; under 10 min `4:55`.
  `home.js:31` (`countdown()` returns `{v, unit}`) and the `.nx.big .v` markup.

**4. MY RACES shows a blip: `SESSION 0 LAPS` with an orphan `· 20:37`.** (S)
- Fix: drawMine lists races plus sessions with `laps >= 1`; detail = `[F.trackShort(r.track), when].filter(Boolean).join(DOT)`.
  A practice row leads `PRACTICE` 56 px `--ink-2` + `14 LAPS` 36 px. (O1 trashes blips at start-up; the page still guards.)

**5. The standings never grow: 12 cars draw 44 px rows with 24 px names and leave 400 px empty; 3 cars leave 75 %.** (M)
- Fix: `race.js:36` add `ROW_MAX = 72` and look `xl` at h >= 64; `h = min(ROW_MAX, floor((E_ROOM - heads) / n))`. `v2/race.css`:
  `#eRows.xl .row { font-size: 32px } #eRows.xl .row .p { font-size: 40px }`, plate 72 × 48. 12 cars → 72 px rows; 19-20 unchanged.

**6. The map is unreadable on the grid and in every multiclass pack.** (M)
- Fix in `app/lib/map.js` layout(): (a) multiclass: only his class carries numbers; other classes are 14 px plain dots in class
  colour with a 2 px `--bg` keyline; (b) a plate covering > 15 % of another becomes a plain dot, ranked YOU, rel ±1, ±3 places,
  class leader, rest; (c) grid/formation (`phase`): number only YOU and the cars directly ahead and behind.

**7. RACES shows `BEST –` on 5 of 9 cards, including a P6 ▲6 finish.** (S-M)
- Fix: no clean lap but a timed one: the fastest timed lap in `--timing-invalid` + `NOT CLEAN` 20 px `--ink-3`. `–` only when
  nothing has a time. Library rows need `fastest` beside `best`. Files: `races.js:105`, the library row builder in `dash/src`.

**8. REVIEW's PROGRESS says `NO SESSIONS YET` at a track with eight MX-5 races, and sits below the fold.** (M)
- Find why the count is zero (`review-progress.js:130`; `review.cs` Progress matches by track NAME, may require a clean best).
- Fix: with ≤ 2 cards, mount Progress in `.rv-right` under the cards. Empty state `FIRST DRIVE HERE` only when the library has
  none; else `8 RACES · BEST 1:37.385`.

**9. REVIEW's top line has no result and no time; the panel says `NO CLEAN LAP` above a card it shows anyway.** (S)
- Fix: sub line ends `RACE · TODAY 20:54`; no result → `1 LAP` (or `DNF`, item 1) in the result slot. `NO CLEAN LAP` moves to
  the card's lap line `LAP 1 · NOT CLEAN` (`--ink-3`). Bar sub line `VS 1:37.385 · 2 DEC` (`review.js:52`); `75°` → `75°F`.

**10. RIG's right column runs 44 px past the margin: NEXT MIC, EMPTY TRASH and the rules end at x 1900, not 1856.** (S)
- Fix: `rig.css:34` `grid-template-columns: 760px minmax(0, 1fr)`; `micText()` (`rig.js:158`): drop a leading
  `Headset`/`Microphone`/`Speakers`, trailing `Hands-Free`, brackets and a possessive owner → `AirPods Max`, max 24 chars.

**11. FINISHED says it three times: the strip, zone D's line, BEST on the right.** (S)
- Fix: drop zone D's bottom line (`race.js` ~l.453); the right label reads `PB` when BEST is a PB. Optional `RACE 1:37:12.345`.

**12. The relative paints a lapped car's lap time and gap blue; the standings leave the same car white.** (S)
- `v2/race.css:112-113` `.rr.ahead > *` hits every cell. Fix: colour only position, plate and name (`.p`, `.pl:not(.cl)`, `.nm`),
  the same three cells in the standings so one car has one look.

**13. On the grid zone D is seven dashes.** (S)
- Fix: while `phase` is grid/formation the hero is the target: `BEST HERE` label + his PB in this car here (56 px `--ink`), best
  sectors in `--ink-3`, clock slot empty. HOME's `bestHere` data already exists.

**14. One lap, two formats: RACES `0:58.571`, race screen `58.571`.** (S) Fix: `Fmt.lap = Fmt.time`; update timefmt-test and
`timefmt.cs` to match.

**15. The race strip writes `P4 of 19`; HOME, RACES, REVIEW write `P4 /19`.** (S) Fix: `race.js:217` `'/' + headOf`, 36 px
`--ink-2`, as `Fmt.result`.

**16. Five date forms across the doors.** (S)
- Fix: `Fmt.whenShort(v)` → `TODAY 20:43` / `YESTERDAY 22:50` / `SAT 5 DEC 18:15`, label style everywhere including the header
  (`THU 3 DEC`); every drive reference carries its time. `format.js`, `shell.js:397`, `home.js`, `review.js` top line, `rig.js`.

**17. RACES thumbnails: recorded overlays read as data; the date sits at roughly 2.5:1 on sky.** (S-M)
- Fix: `races.css:41` scrim 62 % → 78 %; date `--ink-2`; card foot on a flat 56 px band of `--panel` at 90 %. Later: the thumb
  from the clean feed or cropped to the windscreen (`dash/src/vault.cs`).

**18. Ten-second highlight reels (`HIGHLIGHTS 0:10`, `0:11`) on the abandoned starts.** (S) Fix: no reel under 30 s
(`dash/src/highlights.cs`); the slot stays empty.

**19. HOME's gold ring does not point at anything on the dial.** (S)
- Fix (`lib/clock.js` ~l.129): arc from the minute hand to the start minute, shrinking to nothing as the hand arrives. Gold on
  HOME counts 5 (door, ring, seconds hand, hub, DRIVE): seconds hand and hub to `--ink-2`.

**20. RIG colours whole values: `03:00 · OK` and `SMOOTH` 36 px green, plus a dot.** (S) Fix: `03:00` `--ink`, `OK` `--gain`,
no dot; `SMOOTH` 24 px caps `--gain` beside `GPU 47% CPU 37%`.

**21. ▲ is green in the strip and on HOME/RACES but ink in the FINISHED GRID column.** (S) After the flag the column is a
result: `--gain`/`--loss`/`--ink-3` as `Fmt.result`. Live 3 s marks stay ink (I4).

**22. The header changes between doors: no rule under it on HOME, a rule on the other three.** (S) `shell.css` draws the 2 px
`--rule` on HOME too.

**23. REVIEW's corner mark is gold on the map and white on the card.** (S) Both `--ink` 3 px rings; the selected corner filled
`--ink` with `--bg` digits. `lib/map.js`, `review.css`.

Not repeated (queued elsewhere): PB chip vs word (I15), RESTARTING banner (I5), REVIEW deck screen (I8), multiclass row floor
(critique-race 23). Still not on screen from last night: the map packs (critique-race 3) and REVIEW's result line (3.3, this drive
has no result).
