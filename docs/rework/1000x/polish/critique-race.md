# Race screen v3: polish critique (2026-12-03)

Evidence: ten fixture pictures from headless Chrome (green, multiclass with `session-multi3`, pit-rejoin, pit-rejoin-multi, caution,
chips, practice, qualifying, timed, short, unknown), read against PLAN.md 1-3, design-system.md and research-benchmarks.md, and
the code in `race.js`, `race.css`, `map.js`, `format.js` and `design.css`. Ranked by what Peter's eye hits first in a 0.3 s glance from
the seat. Each item gives the defect, why it matters, the fix, and the file. Nothing here changes data or the zone boxes unless it says so.

Note on "CLASS · 6": that was the preview pairing `race-multiclass` with `session-single` (class ids 4074/2523 are not in that
session). With `session-multi3` the headers read `GTP · 6 / LMP2 · 6 / GT3 · 12` and the plates take iRacing's colours. The code's
fallback when a class is missing is still weak (item 14).

## Ranked defects

**1. The map shows car numbers. Peter asked for position numbers.**
- Why: his words in PLAN.md line 4: "no position numbers on the map". `#22` means nothing at a glance; `P5` tells him who he is
  fighting without looking at the standings. Every broadcast map (F1, WEC) labels the dot with something he can use straight away.
- Fix: the label on the dot is the position: class position `cp` in multiclass, `p` otherwise, digits only (no `P`, no `#`), the
  same number as the standings' first column. YOU keeps the gold 44 px dot with your position. Car numbers stay on the plates in
  the relative and the standings. Unknown position: a plain 14 px dot with no number, never `–`. The lead decides whether PLAN 2C
  changes; I recommend it does.
- Files: `race.js` drawMap (`num:` → the position string), `map.js` (the label comes from `c.num`; no change needed beyond the input).

**2. The track outline is faint and draws the map at about 68 % of the zone's width.**
- Why: the road is drawn as an 18 px black casing, a 10.6 px ink line and an 8.7 px panel fill. That leaves two hairlines about
  1 px wide (k = 336/440 = 0.76), which disappear at 1 m. The track spans x 170-790 of 912, and the edges are empty.
- Fix (map.js lines 145-151): drop the three-stroke road. Draw one solid stroke, `lineWidth = 9 * k` (about 7 px), `--ink-4`
  (#5E5B56), alpha 1. Pit lane: dashed `[6, 6]`, 3 px, `--ink-4` at alpha .6. S/F tick: 4 px `--ink`, 16 px long each side.
  Sector ticks: 3 px `--ink-3`, 12 px. In `fit()`, try the rotation every 5° within ±30° of the current orientation (so the
  track still looks the way he knows it) and keep the angle with the largest scale. Measure before and after: if the gain is
  under 8 %, keep 0°. The pad stays 24.
- Files: `map.js` (draw road, `fit`, `toScreen` takes an angle instead of the 90° flag).

**3. Packs overlap: in green, caution and timed, plates 22/61/25, 40/49 and 58/61/4 cover each other's digits.**
- Why: a number half hidden is worse than no number. The cap (1.5 dots) is reached in any real lap-1 or restart pack.
- Fix: in a pack that cannot be laid out without overlap, rank the cars and number only the top ones. The order is YOU, the
  rel ahead/behind cars, cars within ±3 positions of you, the class leader, then the rest. A car whose plate cannot show at least
  85 % of its face becomes a plain 14 px dot in its fill colour, with no number and a 2 px `--bg` keyline. Never draw a plate
  over another plate's digits.
- File: `map.js` layout(): replace "the cap is reached: overlap" (line 263) with "demote to a plain dot". drawCars() already
  has the plain-dot path.

**4. With no delta (pit road, caution, lap 1, unknown) the 96 px `–` draws as a fat white bar beside "BEST".**
- Why: it is the largest glyph on the left half. It reads as a minus sign or a glitch, and it is in `--ink`, not the no-data
  grey.
- Fix: when `d === null`, add class `none` to `#dDelta`. `.d-delta.none b { color: var(--ink-4); font-size: var(--t-title); }`,
  and hide `#dRef` (`.d-delta.none label { visibility: hidden; }`). The bar is already hidden.
- Files: `race.js` drawD, `race.css`.

**5. The standings column headers sit one column to the left of their numbers.**
- Why: `LAST` sits over the chip column, `GAP` over the lap times and `INT` over the gaps (green: `LAST` ends at x 1460, lap
  times end at 1613). The cause: `.row.head .p` spans columns 1-4, `.mk/.pl/.nm/.ch` are `display:none`, so `.lt/.gp/.iv`
  flow into columns 5-7.
- Fix: `.row.head .lt { grid-column: 6; } .row.head .gp { grid-column: 7; } .row.head .iv { grid-column: 8; }`, or
  `visibility: hidden` instead of `display: none` on the hidden cells. Add a test that header right edges match the column's
  right edge within 2 px.
- File: `race.css`.

**6. Multiclass: the strip leads with the overall position (`P17 of 24`, gold, 56 px); the class position is secondary
(`CLASS P5`, 36 px white).**
- Why: in multiclass he races his class. WEC and IMSA towers lead with the class position on the class colour. Overall P17 is
  trivia.
- Fix (multiclass only): `P5` gold 56 px + `of 12` 36 px `--ink-2` (class size), then the class plate (`.pl.cl`, 40 px tall,
  24 px, class colour fill, black digits, the short class name `GT3`), then `OVERALL` 24 px `--ink-3` + `P17` 36 px
  `--ink-2`. Single class is unchanged.
- File: `race.js` drawA, `race.css` (.a-cls becomes the plate plus the small overall pair).

**7. Multiclass relative: the `P` column shows overall positions (`P2`, `P23`, `P10` mixed across classes).**
- Why: a GTP at "P2" next to his "P17" says nothing. The plate colour already shows the class; the number should be the
  position within that class, as in the standings.
- Fix: in multiclass show `P` + `bmap[row.idx].cp` (the board has it; `rel` does not need a new key). Fall back to `row.p`.
- File: `race.js` drawB.

**8. Practice and qualifying: the standings are ordered by best lap but show LAST.**
- Why: P1 Kowalski 1:50.501 is purple and P2 Okafor shows 1:52.308 at `+0.080`. The column contradicts the order, and every row
  is green (last = best), so green stops meaning anything.
- Fix: when `!isRace`, the third number column is `BEST` (`x.best`), coloured purple for `x.fast` only, plain otherwise. GAP and
  INT are best-lap gaps (irdash already sends them so). The header reads `BEST`. The relative keeps LAST (traffic is live).
  No setting: the session type decides.
- File: `race.js` eSlot + the head row (`o.lt = race ? 'Last' : 'Best'`).

**9. The incidents box `4x / 17` is the only outlined element on the screen.**
- Why: a 2 px bordered pill next to a label-value fuel group breaks the strip's grammar. Design-system 4 says a zone gets a fill
  or a hairline, and inside a zone nothing else is boxed. It also draws the eye harder than fuel does.
- Fix: no border, no padding. `<span class="k">INC</span> 4x / 17`, with `INC` styled like `LAP`/`FUEL` (`--ink-3`, 600,
  `--track`) and the digits 36 px `--ink`. Near the limit (≤3 left): the digits `--amber`, the label stays grey. Same 32 px gap as
  the rest.
- Files: `race.html` (#aInc markup), `race.css` (.a-inc), `race.js` drawA.

**10. Places gained `+3` floats after `/52` and reads as part of the lap counter.**
- Why: `LAP 31/52 +3` looks like "52 plus 3". It belongs to the position.
- Fix: move `#aGain` to sit directly after `#aOf` with a 12 px gap. Write it `▲3` / `▼1` / `=` in `--gain` / `--loss` /
  `--ink-3`, 36 px 600: the same glyphs as the standings' 3 s marks, so one sign means one thing.
- Files: `race.html` (order), `format.js` places() (keep `±0` only if copy-lint needs it; prefer `=`), `race.css`.

**11. There are two greens in the delta panel: `--gain #4CD07D` (the delta, the bar, `+3`) and `--timing-green #3DDC84` (S2, LAST).**
- Why: design-system 1.7 says to collapse them to one green that means "better". Side by side they look like a mistake.
- Fix: `--gain: #3DDC84;` in design.css. No other change.
- File: `design.css`.

**12. No-data dashes are drawn in `--ink` (white).**
- Why: the leader row has `– –` in full white, and the lap-1/unknown standings are a wall of 57 white dashes, the brightest
  things on the board. Design-system 4: "—" goes in `--ink-3`.
- Fix: `put()` callers mark empties. `.lt.none, .gp.none, .iv.none, .rr .lt.none { color: var(--ink-3); }`. In race.js set
  `'... none'` when the value equals `NONE`. The leader's GAP shows `L31` (laps completed, 24 px `--ink-3`), as design-system 4
  says ("its interval column shows the lap count"). The leader's INT stays `–` in `--ink-3`.
- Files: `race.js` eSlot/drawB, `race.css`.

**13. The fastest-lap holder vanishes from the board as soon as they do another lap.**
- Why: purple sits only on a LAST that equals the class fastest. F1 and WEC keep a fastest-lap marker on the holder all
  session; Peter wants to know who has it without waiting for that car to repeat it.
- Fix: use the empty 50 px `mk` column. When `x.fast`, show `FL` 20 px 700 `--timing-purple`, `--track`. The ▲/▼ mark wins it
  for its 3 s. One holder per class.
- File: `race.js` eSlot (`o.mk = 'FL'`, `o.mkCls = 'mk fl'`), `race.css` (`.row .mk.fl { color: var(--timing-purple); font-size: var(--t-label); letter-spacing: var(--track); }`).

**14. The map has six ring meanings: red, blue, yellow, solid grey, dashed grey (leader) and thin ink-3 (default).**
- Why: no one decodes six 2-3 px rings at a glance. The dashed leader ring (#10 in green) is invisible.
- Fix: keep the F3 red/blue and OFF yellow outlines at 3 px. The ahead/behind ring becomes solid 3 px `--ink` (not 2 px
  `--ink-2`). Drop the dashed leader ring. The default single-class keyline drops to 1.5 px `--ink-4`.
- File: `map.js` lines 219, 227, 308-310.

**15. Class headers: `GTP · 6` is an unlabelled count, and an unknown class falls back to `CLASS · n` with no band.**
- Why: a bare `6` in a column of position numbers reads as a position. A missing class name should never show the word `Class`.
- Fix: the header shows the class name only (`GTP`), 24 px `--ink-2` (not `--ink-3`) with the 6 px band. Name fallback order:
  `CarClassShortName`, then the first car's `CarScreenNameShort` (cut to 14), then `CLASS 1/2/3` by class speed order. Colour
  fallback: iRacing's palette slot by that order (`#FFDA59, #33CEFF, #FF5888, #AE6BFF`; tokens `--cls-1..4` in design.css).
- Files: `race.js` session()/eSlot, `design.css`.

**16. The short-fuel warning is colour alone: `9.7 LAPS` in red, with no laps-to-go to compare.**
- Why: design-system 5.13 says colour is never alone. Red `9.7` does not say how short. Units at full weight crowd the numbers.
- Fix: `FUEL 22.4 L · 9.7 / 21 LAPS` when `race.laps` or `toGo` is known (the `/ 21` in `--ink-2`). Units `L` and `LAPS` in
  `--ink-3`, 600, `--track`, 24 px; the numbers 36 px. Short = digits `--loss`; save = `--amber`.
- Files: `race.js` drawFuel, `race.css` (.a-fuel .u), `tests/copy-lint-test.ps1` shape list.

**17. With PB as the reference (multiclass, timed) the delta says `+0.111 PB` but the right side shows BEST 1:51.103.**
- Why: the delta is against a time that is not on screen. He cannot tell what he is chasing.
- Fix: when `pb`, the second line is `PB` + `F.time(lp.pb)` instead of `BEST`. The label tracks the reference, so the delta's
  label and the right-hand label are the same word.
- File: `race.js` drawD, `race.html` (give the second label an id).

**18. The grey sector line under each sector is unlabelled and is the least useful number (the last lap).**
- Why: Peter can't tell what the grey `18.592` is. The broadcast question is "up or down on my best in this sector".
- Fix: under a completed sector, show its delta to your best sector, `−0.087` / `+0.112`, 24 px `--gain`/`--loss`. Under a
  sector not yet run, show your best sector time as the target in `--ink-3`. The data is already in `sectors.best`. PLAN 2D
  wording changes from "last lap's sectors dim underneath" to "your best sector as the target; the delta once crossed".
- File: `race.js` drawD.

**19. Strip baselines wander: `+3` sits 4 px high, and the INC box and FUEL are centred, not baseline-aligned.**
- Why: a broadcast bar shares one baseline. Mixed 56/36 px items centred on the box look jittery.
- Fix: `.strip { align-items: baseline; padding-top: 22px; }` (puts the 56 px baseline at about y 88 as now). Separators `·`
  `--ink-4`, not `--ink-3`.
- File: `race.css`.

**20. The LIMITER chip uses its own geometry (4/12 padding, .08em tracking, no fixed height).**
- Why: it is a chip, so it should share the chips' form: black on fill, fixed height, .04em tracking.
- Fix: `height: 40px; line-height: 40px; padding: 0 12px; letter-spacing: .04em; font-size: var(--t-body); font-weight: 700`
  (40 px is the strip's chip size; the rows keep 32/30). Keep the words `LIMITER` / `LIMITER OFF`.
- File: `race.css` (.a-lim).

**21. `0.000` has no sign, so a level gap sits one sign-width off the column.**
- Why: fixed sign slot (design-system 2).
- Fix: `gap(0)` returns `±0.000`, or `+0.000` if copy-lint objects. The same goes for the delta.
- File: `format.js` gap().

**22. B and E do not share a top line: the relative's first row baseline is about 8 px below the standings header baseline.**
- Why: two columns starting at y 136 should line up for the eye.
- Fix: `.stand { padding-top: 0 }` and give `.row.head` `height: 44px` for the FIRST header only (`.row.head:first-child`). The
  relative's 44 px rows then align row-for-row with the standings when `--rh` is 44-46.
- File: `race.css`.

**23. Plan conflict, not a page bug: multiclass with 24 cars draws 34 px rows (24 px type), under PLAN 2E's 40 px minimum.**
- Why: 24 × 40 + 3 × 32 = 1056 > 920. Windowing would break "no ··· in a field of 24 or fewer".
- Fix: keep 34 px but use the `big` look's 28 px P column at ≥34 px. The lead should amend PLAN 2E to "34-72 px".
- File: `race.css` (`#eRows.small .row .p { font-size: 28px; }`), PLAN.md.

## Keep (do not undo)

- Thousandths everywhere, tabular digits on `.race *`, real minus U+2212, gaps right-aligned so decimal points stack.
- YOU row: `--gold-wash`, 4 px gold bar, gold P and name, white numbers, in both B and E.
- F3 colours on position/number/name only, never on the gap digits; pit rows greyed. The relative's YOU stays in the middle
  slot even with five rows (pit-rejoin-multi).
- Chips: filled, black letters, fixed-width slot, so LAST never moves when a chip appears. One chip per row.
- Single-class plates on `--raise`; class colour only as plate fill and header band in multiclass.
- The delta at 96 px as the left half's hero, signed and coloured, with the ±2 s bar from the centre.
- The `REJOIN P7` ghost row in its own slot, in place in the order, outlined in `--gold-dim`.
- Caution: the strip word in amber, an inset amber rule, D dimmed to .35, nothing moving.
- `LAP 12 · 22:10 · ~14 TO GO` in timed races; `PRACTICE · 20:14` in practice.
- The 3 s ▲/▼ marks with instant re-sort (no sliding); greyed DC rows; the stale state greying everything.
- Panels with a fill and no border; 1 px `--rule` row separators; no zebra; no gradients, glows or italics anywhere.
- `put()` writing only changed text, 4 Hz draw.
