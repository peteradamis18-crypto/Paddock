# Broadcast finesse: rules to copy, and our race screen judged against them

Research date 2026-12-03. Read first: `design-system.md` (palette, type, motion) and `research-benchmarks.md` (features); nothing
from them is repeated unless a number changes.

**Honest limit up front.** The broadcast graphics packages (F1 FOM tower, Al Kamel, IMSA, MotoGP, NASCAR) are proprietary and
have no public spec. No source found gives hold times for the purple/green flash, the gap/interval alternation cadence, the slide
duration, or tower row sizes. Where a number is given for those it is **[O] our recommendation**, not a broadcast fact.
Marks: **[V]** = stated by a page I read (URL in section 4); **[C]** = widely repeated convention, no single source;
**[O]** = our recommendation; **[U]** = could not verify, do not quote as fact.

---

## 1. Rules (copyable, with values)

### 1a. Timing colours and holds
1. **Purple = fastest of everyone in the session, across all classes** (Le Mans: "fastest across all classes"); **green = the
   car's own best**; **white = confirmed time**; **grey = not validated (track limits)**. Same logic for sectors and the last-lap
   cell. WEC/Al Kamel. [V] Our map: purple/green/white/grey = `--timing-purple/green/ink/invalid`. We already match.
2. **Colour belongs to the number, not the row.** WEC colours the car number and class position only, plus a thin status bar;
   best lap is a coloured time in a white row. [V] (We do this in standings; the relative still tints whole names, see 3.)
3. **A completed lap's colour stays until the next lap completes** (WEC/F1 cells remain coloured; no published flash time). [C]
   [O] On top of that, one 600 ms brightness lift (+15 % lightness, then settle) when a NEW purple/green lands, so the eye
   catches it; no pulse, no repeat. The F1 Briefing critique is that colour-only, brief signals exclude viewers. [V-see 4]
4. **A new session best is purple for as long as it stands**; it drops to green (if it is also your PB) or white the moment
   someone beats it. [C]
5. **Sector colours must be computed against the same reference as the lap colour.** Mixed references (PB vs previous lap) are the
   commonest source of "that is wrong" complaints; sources disagree on yellow's meaning. [V: racingnews365 / formulaonehistory
   disagree] [O] we have no yellow; slower than PB = white.
6. **Invalid lap = grey time, not hidden.** [V Le Mans]
7. **While a lap is running, show its time dim and the last completed lap in full colour**; never both bright. [C]
8. **A purple sector inside a lap that is not yet complete** shows only on that sector cell; the lap time stays neutral until
   the line. [C] (F1's mini-sector strip works this way: forum says yellow within purple appears. [V-forum, thin])

### 1b. Gaps, order and movement
9. **Position change is shown as a coloured highlight on the driver who moved**: green for gaining, red for losing (F1 2018
   wall). [V motorsportbroadcasting] [O] we do not flash the whole row (design system forbids moving shapes in peripheral
   vision): hold a static `▲2` / `▼1` in `--gain`/`--loss` for 3 s, and tint only the position number for those 3 s.
10. **Rows reorder with a slide on broadcast** (irdashies: 700 ms ease-in-out; F1 duration [U]). [V irdashies] Our
    decision stays instant swap; if a slide is ever added, 300 ms ease-out and only for cars within 3 places of you. [O]
11. **Gap precision is one decimal on the 2026 F1 tower, and it TRUNCATES, not rounds** (0.999 shows 0.9) [V gpfans]. Fans
    noticed. Lesson: pick truncate or round once and test the boundary. [O] We show 3 dp on gaps; keep 3 dp in relative
    (close racing needs it) but standings gap to leader 1 dp, truncated, never rounded up past a position.
12. **Tower updates in mini-sectors (about every 200 m), so gaps change continuously, not once a lap.** [V forum, unofficial]
    We cannot match this: iRacing gives lap-granular `CarIdxF2Time` (our research-benchmarks gotcha 1). Use the EstTime
    interpolation for the relative and only show a gap that was recomputed within the last 2 s; else dim it. [O]
13. **Gap and interval are two different columns in WEC; F1 alternates or toggles per driver by director choice.** [C]
    [U on cadence]. [O] we show both always (standings), fine; never auto-alternate one cell (reader loses the column meaning).
14. **Leader row shows lap count or "—" in the interval cell, never a gap.** [C] We already show "–".
15. **Lapped cars show `+1L`, not seconds.** [C] Already done.
16. **Qualifying: while a car is on its out-lap the broadcast shows order and name but no time**; early order is not
    comparable. [V forum] [O] show "OUT" or "—" not a stale previous-lap time on an out-lap.

### 1c. Status chips, class, plates
17. **Pit state is a thin status bar, not words**, on Al Kamel: green on track, blue pit lane, yellow out-lap, red
    immobilised; plus a Pits count column. [V Le Mans] Our filled `PIT/OUT/OFF/TOW/DC` chips are louder; keep (Peter reads
    words), but only ONE chip per car and fixed slot (we do).
18. **Class colour on car number AND class position, Hypercar red / LMP2 blue / LMGT3 green.** [V] Number plate colour is fill,
    class position carries the same colour so a column of plates reads as a class at a glance. [O] we put iRacing class colour
    on plate + a 6 px bar on class header only; add the class-position number in the class colour on the your-class rows.
19. **A class filter is a one-press control** (Le Mans "All categories" top right). [V] Ours: auto-show own class first.
20. **Tyre info is alternate content on the F1 tower** shown a fraction of the time; director uses it less; it is accuracy-
    sensitive. [V motorsportbroadcasting] Not applicable: Peter had tyres removed.

### 1d. Type and numerals
21. **Broadcast timing figures are tall, open, tabular, and weight 500-600 on black; never italic for numbers.** Reader
    complaint in 2018: new tower took longer to read than the old one, font too small in Melbourne and fixed from Bahrain on,
    names "squashed" (Magnussen/Hulkenberg). [V motorsportbroadcasting, autosport forum] Lesson: size for the longest name;
    reserve width for 12 chars, ellipsis never, condense instead.
22. **F1 uses a bespoke family (Formula1 Regular/Bold, 400/700 on the site; a 900 cut on live timing).** [V formula1.com CSS]
    Not downloadable; Bahnschrift (DIN lineage, tabular with `tnum`) is the closest installed match. [O]
23. **Al Kamel uses Neo Sans Pro** (design-system.md [code]). Neo Sans is a geometric, slightly wide face, which is why WEC
    numbers feel wide. We keep tall-open Bahnschrift. [O]
24. **Sizes relative to screen height (our own maths, not broadcast data):** body digit = 3.7 % of height (40 px at 1080),
    hero = 8.9 % (96 px), label = 1.85 % (20 px). A TV tower row is far smaller (about 2.5 to 3 % of height) because it is
    watched from 3 m; a rig dash read from 1 m can be larger. [O]
25. **Decimal alignment: fixed decimals per column, decimal point on a fixed x.** Gap `+12.345` and `+1.234` must put the
    point in the same place. Right-align the whole string with tabular figures; sign in its own slot. [C]
26. **Lap time format: `m:ss.mmm` above one minute, `ss.mmm` below; never `0:ss`, never leading zero on minutes.** [C]
    Running current lap: tenths only (`1:01.9`), because thousandths at 4 Hz look like noise. We already do.

### 1e. Restraint
27. **Two layers only: always-on data (tower) and event cards (lower thirds) that appear for a reason and leave.** F1 launched
    graphics "see how well it sits" and tests live; tower cannot be hidden on F1TV and users complain of clutter ("death
    by a thousand cuts"). [V autosport forum, motorsportmagazine] [O] Our rule: nothing shows unless it changes a decision.
28. **Event cards hold 4 to 6 s** (lower-third convention; no F1 spec found). [U] [O] 5 s, fade 200 ms. Events worth a card
    on our screen: new purple lap, position gained/lost, pit exit with rejoin position, fastest lap of the race, last lap.
29. **Animated backgrounds drew complaints at F1 2025 testing.** [V design-system.md source: SI.com] Keep static.
30. **Never show a number that is a guess without saying so.** F1's tyre-percentage graphic was called inaccurate by viewers. [V
    forum] Ours: the relative gap and `FUEL ... LAPS` carry a dim state when the estimate is stale.

---

## 2. What is shown when

Phases are from iRacing's session flags. "Broadcast" column is convention/inferred unless marked; nothing here is an F1
or WEC spec (none public). Our column is the recommendation.

| Phase | Broadcast shows | Paddock race screen should show |
|---|---|---|
| Garage / pre-grid | grid order, driver cards, track map [C] | Header: `GRID P4 of 19`; standings = grid order; delta, sectors blank "—"; no gaps |
| Formation / pace laps | grid order only, no gaps or lap times; "FORMATION LAP" caption; fuel and tyres hidden [C] | Header `FORMATION`; relative and gaps greyed; lap counter shows lap 0; no timing colours; fuel visible |
| Start (green) | lap counter `LAP 1/52` appears; gaps appear after the first timing loop; leader highlight [C] | Header `LAP 1/52`; gaps hidden until the leader crosses the line once (they are meaningless before); position-change arrows suppressed on lap 1 (the start reshuffle is noise) [O] |
| Laps 1 to 3 | tower on; no lap-time colours for sector 1 of lap 1 (nothing to compare) [C] | Show laps; no purple/green on lap 1 (every lap is a "best"); delta vs best shows "—" until first lap done |
| Normal running | tower on; intervals; event cards for battles; purple only when it is a real best [C] | As today |
| Pit window open | strategy card / pit board; stops count column [C] | A `PIT · 21 L` chip in the header (we have it); the window itself needs to be one number, not a sentence |
| Pit entry/exit | row marked PIT (blue bar WEC); on exit "OUT" yellow bar for the out-lap [V Le Mans] | `PIT` chip, then `OUT` chip for one lap; "REJOIN P7" line in standings (we have it; good) |
| Safety car / FCY / caution | flag graphic, lap counter replaced or hidden under yellow [V motorsportbroadcasting hints counter can be hidden]; gaps shown as "+" to the car ahead under SC, delta to SC [C] | Header `CAUTION` with the border in flag colour (we have it); delta panel dims (we have it); gaps dim, never coloured gain/loss because they are not racing gaps; lapped cars flagged blue/red as normal |
| Restart | "RESTART" caption, gap graphics return after one timing loop [C] | Delta returns on the first green sector, not on the first frame |
| Last 5 laps | lap counter emphasised; "5 LAPS TO GO" card [C]; [U exact trigger] | Header lap count in gold weight-up is NOT allowed (design system: weight never changes with state); use the label `LAP 48/52 · 4 TO GO` only in the last 5 |
| Last lap | white flag + "FINAL LAP" card; gaps to car ahead/behind become the focus [C] | Header `FINAL LAP`; fuel strip hidden (irrelevant); AHEAD/BEHIND gap largest element |
| Chequered | chequered flag graphic, then results with gap to winner, fastest lap marker (purple), position change vs grid [C] | Header `FINISHED P4`; delta panel replaced by `GAP TO WINNER`; standings frozen; fastest-lap holder in purple; stop all blinking |
| Results (post-race) | classification table: pos, #, name, laps, gap, best lap, grid delta [C] | Same standings table, frozen, plus grid delta column (`▲3`) in place of INT |
| Practice | best-lap order, gap to fastest, no positions race-style; sector purples valid session-wide [C] | Today's practice screen: gap = to fastest; no lap counter; `BEST` delta |
| Qualifying | order by best; during an out-lap shows name, no time [V forum]; on a hot lap shows live sector colours and `+/-` vs the leader's time [C; one commenter: wall shows gap and +/- but not the lap time, unverified] | Same; add a `TO BEAT` line (the time ahead of you) and `-0.051` live; out-lap shows `OUT` |
| Time-based race | "x minutes left" replaces laps; final lap triggers when timer hits zero and the leader crosses the line [C] | We show `22:10 · ~14 TO GO` (good: numbers). Show laps only when the estimate is stable, else `—` |

---

## 3. Our screen versus the broadcast

Based on the 8 pictures (green, multiclass, pit-rejoin, caution, chips, practice, qualifying, timed). I did not open the
practice picture; the practice and chips judgments rely on the other six.

### Header
- **Broadcast:** one strip, labels left, one session datum. Flag graphic replaces the lap counter under yellow.
- **We do well:** `P4 of 19`, `LAP 31/52`, gold border and orange `CAUTION` word that change layout without moving things.
- **Reads amateur:** `+3` (green, unlabelled, next to the lap counter) and `4x / 17` (boxed, no label) are cryptic; a driver
  who must decode them is thinking. `4x / 17` could be incidents but looks like a fraction of laps. Label with `INC` or drop.
  `LIMITER OFF` as a filled red block is the loudest element on the screen for a non-event. Fuel right side is a sentence-
  length string (`FUEL 55.0 L · 23.8 LAPS`).
- **Do:** `▲3` in place of `+3` with `GRID`/`LAP 1` meaning; `INC 4/17`; chips only for states that need action.

### Relative (left)
- **Broadcast:** a battle graphic shows two cars, one gap, nothing else, and only when close; never repeats the standings.
- **We do well:** you in the middle, gold bar, signed gaps, big digits, blue/red for lapped.
- **Reads amateur:** it repeats the standings list's position/number/name/last-lap columns for 6 cars, so the screen has
  the same car twice. In multiclass the rows start `P16, P2, P23, P17...` (overall position beside class neighbours),
  which looks like a sort bug; show class position or the colour-coded class position. The relative's gap column is the
  tallest text on the screen (about 40 px) while the standings gap beside it is smaller, so two gaps compete.
  `−0.512` uses a long minus sign set apart from the digits (U+2212 plus a gap), looks detached.
- **Do:** make the relative show the gap in `--ink` at hero size ONLY for the car immediately ahead and behind; the other
  four rows smaller and dimmer (as a battle graphic does). Drop the last-lap column here; it is in standings.

### Standings (right)
- **Broadcast:** a tower with one column of intervals (two in WEC), class position coloured, mini bar for status, rows
  about 3 % of screen height.
- **We do well:** both GAP and INT columns, tabular right-aligned digits, `+1L`, purple and green only on the number,
  `REJOIN P7` row, chip slot, lapped cars blue.
- **Reads amateur:** (a) the LAST column is mostly white noise; only 2 of 19 cells earn a colour, so the eye has to scan
  19 lap times for nothing. Show best/last only for the 3 cars around you and for purple holders. (b) Class headers repeat
  the full column titles `LAST GAP INT` for every class, wasting 3 rows in multiclass; put titles once. (c) In multiclass,
  `CLASS · 6` appears twice with no names; name them (`GT3`, `LMP2`) and put the class colour bar on the left only on the
  header. (d) Row separators plus alternating width columns plus plate fill make a grid; the broadcast uses almost no rules.
  (e) The `DC` row is greyed, but its grey text still shows `+23.820` and a green last lap as if live; blank it to `—`.
  (f) No paging: 19 cars fit; at 40 cars rows would exceed the height. Broadcast pages in groups of 10 or scrolls around
  your position; we need a rule (show top 3, you +/- 8, last) before a bigger field arrives. [U: F1 shows 20 cars, no paging]

### Map
- **Broadcast:** NASCAR/IMSA use a track-position line or horizontal strip, not a full circuit, because it is steady.
  [C] (research-benchmarks: irdashies has both.)
- **We do well:** numbers in the dots, your dot gold, class outline (blue ring = lapped), the car ahead dotted.
- **Reads amateur:** cars in tight packs collide and numbers overlap (`4` hidden behind `61`, `10`/`19` overlap); the
  map is only readable for the pack ahead and behind, which the relative already gives. It occupies a third of the left
  column for a picture that is mostly empty (right half of the circuit is blank). A leader line from dot to label in packs is a
  fix but adds clutter. [O] Either shrink to a strip with only the 3 cars on each side, or scale the circuit to fill the box.

### Delta and sectors (bottom left)
- **Broadcast:** a sector strip with colours per sector, a running delta, and the previous lap's sectors; not both a bar
  and a 96 px number.
- **We do well:** green `−0.342` is read in a glance; the bar under it is the F1/iRacing delta bar; sector cells with
  reference below them; delta panel dims on caution.
- **Reads amateur:** the `BEST`/`PB` caption sits at baseline beside the big number and is small and grey (user must
  know what `PB` means). S4 `—` and `38.340` reference below it look like a table with missing cells; show the sector row
  only for sectors completed or the current one. `1:01.9` right of the sectors is the running lap, unlabelled and in a dim
  grey. `LAST` and `BEST` stacked right of the delta repeat the standings' LAST column. The green bar under the delta
  stops at an arbitrary x with no scale marks; a delta bar should have a centre tick and a range label (`±1.0`).
- **Do:** one row: `S1 S2 S3 S4` each coloured; delta big; `LAST`/`BEST` removed (they are in standings); delta caption
  `VS BEST` in `--ink-3` 20 px next to the sign.

### What we do that reads as amateur everywhere
1. Two decimals of weight/colour at once: in the relative the same row uses gold (you), blue (lapped), white and grey.
2. Redundancy: lap time, gap and name appear on both sides for the same cars.
3. Unlabelled symbols (`+3`, `4x / 17`, `±0`).
4. Chrome that is not data: panel fills AND hairlines in the header and in the standings headers.
5. The strongest colour on screen (red `LIMITER OFF`, orange `PIT`) is for low-importance states.

---

## 4. Sources

Verified (read):
- Le Mans live timing guide (colours, status bar, class number colours, purple = fastest across classes, grey invalid):
  https://www.24h-lemans.com/en/news/live-timing-at-the-24-hours-of-le-mans-a-handy-guide-59698
- Analysing F1's 2018 on-air package (green/red position change highlight, logos/numbers/tyres rotate, font size fix, name
  squashing): https://motorsportbroadcasting.com/2018/04/22/analysing-formula-1s-new-on-air-package/
- GPFans, 2026 F1 tower (one decimal, truncates):
  https://www.gpfans.com/en/f1-news/1078428/f1-2026-tv-broadcast-new-timing-tower-graphic/
- Autosport forum, "Death by a thousand cuts" (200 m updates, qualifying out-lap, tyre graphic accuracy; forum opinion only):
  https://forums.autosport.com/topic/225206-death-by-a-thousand-cuts-is-f1s-timing-tower-too-much-of-a-good-thing
- Motor Sport magazine, F1's TV graphic balancing act (tested live, balance of casual and hardcore):
  https://www.motorsportmagazine.com/articles/single-seaters/f1/formula-1s-tv-graphic-balancing-act
- formula1.com fonts (Formula1 Regular and Bold files): https://formula1.com/s/fonts.css
- F1 2018 identity and tower complaints: https://forums.autosport.com/topic/209153-new-f1-font ,
  https://wklondon.com/work/formula-1/
- Already in design-system.md (not re-read tonight): Al Kamel stylesheet, F1 Briefing accessibility critique, sector colour
  explainers (racingnews365, formulaonehistory), f1-graphics-css, irdashies source.
- MotoGP guide (conflicts with F1 colours: says red = fastest, orange = personal best; unverified, not used):
  https://motogp101.pages.dev/how-to-understand-motogp-tv-broadcast-graphics/

**Unverified / not found (do not quote as fact):** hold time of a purple/green flash on any broadcast; the gap/interval
alternation cadence on F1; position-change slide duration; tower row height or tower share of screen; paging behaviour for
more than 20 cars; the exact Al Kamel font sizes and weights; IMSA, NASCAR ticker and IndyCar tower specifics (no public
document found; WEC/IMSA share Al Kamel timing so rule 1 to 6 likely hold for IMSA); F1 safety-car and last-lap graphic
behaviour (table rows marked [C] are convention from watching, not from a document); MotoGP colour key.
