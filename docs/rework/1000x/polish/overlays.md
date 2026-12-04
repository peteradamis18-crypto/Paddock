# Overlay polish spec: finesse ripped from the best iRacing overlays

Research date 2026-12-03. Scope: finesse only (type, spacing, colour opacity, states, motion, cadence). Features are in
`../research-benchmarks.md`; palette and type scale are in `../design-system.md` and are not repeated, only checked.
Evidence marks: **[code]** read from source today (irdashies at `main`, iRon at `main`); **[doc]** vendor or forum page;
**[pic]** read off our eight race-screen pictures; **[ours]** our judgement; **[unverified]** could not confirm.
Honest limit: RaceLab, Kapps, iOverlay, Garage 61 and the paid SimHub dashes publish no numbers (pages say "clean,
readable" and nothing else); no installers were downloaded, and screenshots were not opened. Everything numeric below
comes from irdashies and iRon source, plus two forum changelogs.

## 1. Rules (copy these)

1. **Player row = wash + bar, text in the accent.** irdashies: `text-amber-300` plus `bg-yellow-500` at **20 %**
   (`--player-row-opacity = rowOpacity*20/70`). iRon: accent `(0.94,0.67,0.13)` = `#F0AB21` on text and the number
   plate. Ours (14 % gold wash, 4 px bar, gold text) is already the best of the three; keep, do not raise past 20 %. [code]
   https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/components/DriverInfoRow/DriverInfoRow.tsx
2. **Lapped / lapping recolour the whole row, not one cell.** irdashies: `text-blue-400` lapped, `text-red-400`
   lapping, applied to the `<tr>` so position, number, name, gap all change. iRon: `lap_ahead (0.90,0.17,0.17)` =
   `#E62B2B`, `lap_behind (0,0.71,0.95)` = `#00B5F2`, same colour on every text cell of the row. Both also print the lap
   count in the gap cell (`+1L`; iRon `+1L  -2.3`). Colour is never alone. [code]
   https://github.com/lespalt/iRon/blob/main/OverlayRelative.h
3. **Pit-lane car: same text, half strength.** iRon: `col.a *= 0.5` (50 % alpha) on the whole row, plus a small pit
   chip. irdashies: `text-white/60` for any row that is off-track or on pit road. Ours (`--lap-pit` grey on
   position/number/name) is equivalent. Use alpha, not a new hue, so a lapped car in the pits stays blue-ish. [code]
4. **Off track = fill the position cell, not the row.** irdashies: position cell `bg-yellow-400 text-yellow-900`
   (a yellow square behind the number). Reads from across the room and costs 1 cell of area. Ours uses an OFF chip in a
   far-right slot; a yellow position cell is faster to find. [code]
   https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/components/DriverInfoRow/cells/PositionCell.tsx
5. **Status chip geometry.** irdashies badge: `text-xs` (10 px) `border-2 rounded-md px-2 leading-tight`, `min-w-6`,
   fixed cell `w-[4.5rem]` (72 px), `w-[7rem]` when a pit time is shown. Colours: PIT yellow-500, OUT green-700, TOW
   orange-500, DNF red-500, REQ filled `#22AA00` black bold text. Chip height equals text line + border, so it never
   makes the row taller. Ours: 30 to 32 px chip in a 46 px row is the right ratio (about 65 %). [code]
   https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/components/DriverInfoRow/cells/DriverStatusBadges.tsx
6. **OUT survives one full lap, PIT only while on pit road.** irdashies keeps OUT until `lastPitLap == lastLap`, plus
   one extra lap when the pit exit lies in the last 15 % of the lap (`pitExitAfterSF`), so the badge is never skipped
   because the line was crossed 3 s after exit. TOW is raised only in a Race session after a car was on track.
   Copy both rules. [code] cells/PitStatusCell.tsx (same folder as #5)
7. **After a stop show one more chip: last-stop lap and duration** (`L 12 23.4`, yellow border). Peter cannot ask a
   spotter; it is the cheapest "did he stop?" signal. Ours has no last-stop chip. [code] DriverStatusBadges.tsx
8. **Pulse: irdashies pulses PIT/TOW/REQ at 1 s, opacity 1 to 0.5 to 1 (`@keyframes pulse`); iRon blinks a new best lap
   for 5 s at an 800 ms period, 500 ms on.** We refuse both (design-system 3). Keep refusing; if a one-time "new"
   marker is ever wanted, use a single 200 ms fade, not a loop. [code]
   https://github.com/tariknz/irdashies/blob/main/src/frontend/theme.css
9. **Lap time colours are text, two states.** irdashies `LastTimeCell`: session-fastest `text-purple-400`
   (`#C084FC`), personal best `text-green-400` (`#4ADE80`), everything else inherits the row colour. iRon standings:
   fastest lap `(1,0,1)` magenta text. Same grammar as ours. [code] cells/LastTimeCell.tsx
10. **Delta is shown only when the sim says it is valid.** iRon: `LapDeltaToSessionBestLap_OK` gates the whole box;
    format `%+4.2f`; good fill `(0,0.80,0,0.60)`, bad fill `(0.80,0.10,0.10,0.60)` (60 % alpha), text white 90 %.
    Not valid = box absent, not a dash. [code] https://github.com/lespalt/iRon/blob/main/OverlayDDU.h
11. **Sector card = dark card + 5 px coloured underline, text stays white.** irdashies: `bg-slate-800/80 rounded-sm
    px-2 py-1`, label `text-xs font-semibold text-slate-400 leading-none mb-0.5`, value `text-sm font-bold
    tabular-nums`, underline `border-b-[5px]` purple-400 / green-400 / yellow-400 / red-500. Current sector value at
    `opacity-70` with live delta; 1 px centre line `bg-sky-400/60`; unclean sector gets a 10 px amber-300 warning
    glyph. [code] https://github.com/tariknz/irdashies/blob/main/src/frontend/components/SectorDelta/SectorDeltaDisplay.tsx
12. **Four-step sector colour by percentage, not three.** `delta <= 0` purple; `<= 0.5 %` of the reference green;
    `<= 1.0 %` yellow; else red. A near miss (0.3 s on 90 s) reads green, not red. Ours has purple/green/white only.
    [code] https://github.com/tariknz/irdashies/blob/main/src/frontend/domain/sectors/sectorColorUtils.ts
13. **Names fade, they do not get an ellipsis.** irdashies name cell: `mask-[linear-gradient(90deg,#000_90%,transparent)]`
    on a `truncate` box; two-line mode `text-[0.92em] leading-[1.1] font-semibold` over a team line `text-[0.67em]
    leading-[1.125] text-slate-400`. Ours uses `text-overflow: ellipsis`. [code] cells/DriverNameCell.tsx
14. **Secondary text is 0.8 x the primary size.** iRon builds `fontSize*0.8` for licence, iRating, pit age. irdashies
    ladder: 10 / 12 / 13 / 14 / 18 px (`--text-xs..lg`). Ours: 20 label / 24 body / 28 / 36 read: ratio 0.67 to 0.86,
    in range. [code] iRon OverlayRelative.h line 68; irdashies theme.css
15. **Row pitch = 1.4 to 1.5 x font size, no more.** iRon: `lineHeight = font(15.3) + 6` = 21.3 px (1.39x) relative,
    `15 + 8` = 23 px (1.53x) standings. irdashies: `border-spacing-y-0.5` (2 px) between rows, 0 in compact. Ours:
    relative 44 / 28 = 1.57; standings about 46 / 24 = 1.9. Standings is loose; at 24 px a 38 px row (1.6x) would fit
    24 rows where 19 fit today. [code]
16. **Zebra: none on relative, 10 % grey on standings, never both with hairlines.** iRon: relative
    `alternate_line_background_col = (0.5,0.5,0.5,0)` (off), standings `(0.5,0.5,0.5,0.1)`. irdashies: slate-800/slate-900
    at 70 %. Ours: 1 px `--rule` at 8 % and no zebra. Choose one; ours is the quieter. [code]
17. **Number plate fills carry class or role, black text.** iRon: plate `(1,1,1,0.9)` white with `(0,0,0,0.9)` text;
    self = accent fill, buddy `(0.2,0.75,0)`, flagged `(0.6,0.35,0.2)`. irdashies: `border-l-4` class colour plus
    class colour at **30 %** (`bg-[#ff000a]/30 border-[#ff000a]`) with white text. The 30 % tint keeps the number
    white and contrast fixed; ours (full class fill, black digits) is louder but fine for multiclass. [code]
18. **Gap cell: tabular, fixed decimals, lap form wins.** irdashies `DeltaCell`: `tabular-nums`, 2 dp default
    (1 / 2 / 3 selectable), `+1L` replaces the time when laps differ, `px-2`. iRon: `%.1f` relative. SHO-XD changelog:
    relative gap changed from hundredths to **tenths** "to reduce clutter and visual update frequency". We carry 3 dp
    by Peter's directive; compensate with hysteresis and weight (rule 24), not by dropping digits. [code/doc]
    https://www.overtake.gg/downloads/sho-xd-style-simhub-overlays.47212/updates
19. **Position change is a 10 px caret + number, start-aligned, 3 colours.** irdashies `RatingChange`: `CaretUp`
    green-400, `CaretDown` red-400, 0 as a gray-400 dash; undefined = gray-400 dash. Start-aligned because a
    centred column leaves a gap before 2-digit values (comment in `IratingChangeCell.tsx`). [code]
20. **Class header: 4 px class bar on the left, bold name, then a stats cluster, then column labels.** irdashies
    `DriverClassHeader`: `border-l-4`, `px-2 py-1 font-bold`, labels `text-xs font-bold uppercase tracking-wide
    text-slate-400`, 8 px blank row (`h-2`) between class blocks. Column labels sit once per class block, same as ours.
    [code] .../DriverClassHeader/DriverClassHeader.tsx
21. **Fuel gauge = 6 px bar, label row above at 0.75 em.** irdashies: bar `h-1.5` (6 px) `bg-slate-700/80 rounded-sm`,
    fill transition `300 ms`, label row `text-[0.75em] text-slate-400 font-medium uppercase tracking-wide`, value
    `text-white font-bold`, separator `·` in slate-500. [code] .../FuelCalculator/widgets/FuelCalculatorGauge.tsx
22. **Fuel average uses green-flag laps only.** iRon DDU drops any lap with a yellow/caution/red/pit flag or on pit road
    from the average, averages the last **4** green laps, multiplies by **1.1** safety. Without it a caution lap reads
    as "100 laps of fuel". [code] OverlayDDU.h lines 454 to 474
23. **Map: interpolate dots at screen rate between slow snapshots.** irdashies: snapshots at 25 Hz, positions rounded
    to 0.001 of a lap, per-car interpolation in a 60 fps `requestAnimationFrame`, wrap-aware shortest delta (`> 0.5`
    wraps), duration = measured snapshot gap clamped 16.7 to 100 ms, default 40 ms. Our dots hop every 260 ms. [code]
    docs/rework/1000x/irdashies-algorithms.md section 6 (same author, read 2026-12-02)
24. **Cadence: 5 Hz for lists, 25 Hz for the map, 20 Hz (50 ms ease-out) for a live bar.** irdashies standings and
    relative: 5 Hz; benofficial2 standings/relative: 500 ms ("optimized performance"); irdashies input bars:
    `transition-transform duration-50 ease-out`, `scaleY` not height. Ours: 260 ms tick (about 4 Hz) is in range;
    the delta bar uses `.25 s linear`, fine. [code/doc]
    https://github.com/fixfactory/bo2-official-overlays (release notes, via https://github-users.yhajoa.workers.dev/fixfactory/bo2-official-overlays/releases?page=2)
25. **Selected-car mode dims the rest to 40 %.** irdashies: highlighted row gets a 1 px outline (`-outline-offset-1`),
    every other row `opacity-40`. Ours dims the delta panel to 35 % on caution; same device, good. [code]
26. **Pit-lane marker on the map is a "P" in a 60 % black circle at 0.6 x the dot size.** irdashies `TrackCanvas`
    overlay. Ours draws pit cars at 0.5 alpha on a dashed pit path: more honest, keep. [code]
27. **Title/info bar: `bg-slate-900/70 text-sm px-3 py-2`, centred, items reorderable, progress fill 100 % to 90 %
    alpha of one colour.** irdashies `TitleBar` / `SessionBar`. Nothing there beats our 96 px strip; do not copy. [code]
28. **Track line widths: 20 px track, 40 px outline, car dot 40 px (player) at default scale.** irdashies
    `TrackCanvas` defaults (`trackLineWidth = 20`, `trackOutlineWidth = 40`, `playerCircleSize = 40`). Ours: 24 px
    road, 14 px ink, 34 px pill, 44 px YOU. Ratio dot / road is 1.4 (ours) vs 2.0 (theirs): ours hides less road. [code]
29. **Empty state is the same shape as data.** irdashies: undefined delta renders a placeholder with the same
    decimals (`buildDeltaPlaceholder(dp)`; exact glyphs [unverified]); undefined position is an empty string; rating
    change undefined is a gray-400 dash. iRon omits a cell outright when position `<= 0`. Ours: "–" in `--ink-3`. [code]
30. **One scale knob per widget (50 to 200 %), one opacity knob per layer.** irdashies background opacity and
    foreground opacity are separate (`--bg-opacity`, `--fg-opacity`); rows default to 70 %. Peter has no settings, so
    the lesson is to ship one fixed value per layer: zone 100 % `#0E0E0E`, row washes 8 to 20 %. [code]

## 2. Per widget: what the best do that we do not, and what they would call slop

**Relative (top left, seven rows, 44 px)**
- They do: gap decimals constant, `+1L` text, whole-row colour (rule 2), pit alpha (3), fading names (13), no zebra,
  YOU in the middle of a fixed window. We match all but the fade and the whole-row colour.
- We do not: **the gap is the biggest thing in the row (36 px / 600) and sits 8 px lower than the last-lap cell [pic
  pv-green]**; iRon and irdashies keep every cell on one baseline and one size, with emphasis by colour. Align baselines
  (`align-items: baseline` or equal cap height) and drop gap to 32 px so 3 dp does not shout.
- The YOU row leaves its gap cell empty [pic]. That reads as "data missing". Put the same `–` as other no-data cells,
  or YOUR gap to the leader; do not leave a hole in a tabular column. [ours]
- A car in another class prints a P-position that is not yours to chase (P2 red in pv-multiclass). irdashies and iRon
  both show **class** position when multiclass; the red P2 plus red name is two lap-colour signals in one cell.
- Slop they would call out: coloured position **and** coloured number plate **and** coloured name on 3 of 7 rows
  makes the block look like a flag shop. iRon colours text only; the plate stays neutral.

**Standings (right, up to 24 rows)**
- They do: class header with real class name (`GT3`, `LMP2`), stats cluster (SoF, cars), column labels once per class
  block, 8 px gap between blocks.
- We do not: **two class headers read `CLASS · 6` [pic pv-multiclass]**: the name is missing for all but our class.
  A header that cannot say which class is worse than no header. Use iRacing `CarClassShortName`, fall back to the
  class colour chip only.
- We do not: 24 rows at 46 px leave the page 5 rows short; rule 15 gives a 38 to 40 px row.
- Slop: the LAST column shows the session-best lap for the leader and the last lap for others in practice [pic
  pv-practice]: one column, two meanings. iRon splits `last` and `best` in separate columns. Label it BEST in
  practice/qualifying or use two columns.
- Slop: `+0.006` gaps in practice [pic] are real but the INT column shows +0.014 on the same row: two near-identical
  numbers per row is noise when GAP and INT are within a few ms. Hide INT when `INT < 0.1 s` or show only one. [ours]
- Number plate in single class: neutral grey [pic], which matches the irdashies `border-l-4` idea without adding a
  fill. Good. Do not add a class tint in single class (iRacing sends white).

**Delta, last, best (bottom left)**
- They do: delta shown only when valid (rule 10), good/bad fill at 60 % alpha, 2 dp, `%+4.2f`. Hold last-lap
  colour until next completed lap.
- We do: 96 px, 3 dp, coloured digits, bar. That is stronger than every source read. The **giant white dash** in
  pv-pit-rejoin and pv-caution is the one blemish: a 60 px bar of white at 100 % is the brightest object on the screen
  when there is nothing to say. Make "no delta" a 36 px `–` at `--ink-3`, or hide the number and keep the label.
- Label `BEST` / `PB` under the delta is 20 px at 60 % ink; their equivalents (`text-xs slate-400`) are the same
  strength. Fine.
- The running clock `1:01.9` (1 dp) beside LAST/BEST at 3 dp [pic]: three different precisions in one panel. iRon
  shows no running clock at all; if kept, show it in `--ink-3`, not `--ink`.
- The `S3 –` / `S4 –` cells print a dash AND a ghost lap time below (38.340): good (colour not alone), but the dash
  and a time in the same cell can read as "no data" when it is "not reached yet". irdashies: current sector value
  at `opacity-70` with the live delta in place of a dash.

**Sectors**
- They do: 5 px bottom underline, not coloured digits; 4-step colour (rules 11, 12); incident glyph.
- We do: coloured digits S1 purple S2 green with the reference time under it. Keep the digits; add the near-miss
  yellow-step only if it does not add a 4th hue (use `--ink` for 0.5 to 1.0 %, `--loss` beyond). [ours]

**Track map**
- They do: interpolate (rule 23), fixed dot size, player a distinct fill, `P` marker for pit, turn numbers (optional).
- We do not interpolate: dots jump 4x a second [code: no tween in `map.js`]. Biggest finesse gap on the screen.
- We stack dots at the pit/start straight and labels collide (`61 4` in pv-timed, clipped "4"); leader lines help but
  at 17 cars in 15 % of the lap the map is a wad. Their answer is to scale the dot, not move it; ours moves it.
  Cap the stack at 6 labels and draw `+n` for the rest. [ours]
- The track itself fills only 70 % of the 912 x 336 panel (empty right third and lower fifth [pic]). irdashies fits
  the drawing to the container; fit-to-bounds with 16 px inset would add 20 to 30 % to dot room.
- Rings: leader dotted, lapped blue, lapping pink, off yellow, near white [pic]. Five ring styles on 34 px pills is
  where they would say slop. Keep leader (dotted) and the two lap colours; move OFF to the OFF chip in the list.
- Slop: double rings (a car both lapped and near gets two). One ring max.

**Header (position, lap, incidents, fuel)**
- They do: ordered items in one strip, `text-sm`, no boxes around data; iRacing F1 box shows incidents as `4x` with
  the limit only when near.
- We do: a 2 px bordered box around `4x / 17` [pic] while nothing else is boxed: the one box says "alarm" while the
  value is normal. Border only when near the limit (the `.near` amber rule exists); otherwise plain digits with `INC`.
- Fuel `FUEL 55.0 L · 23.8 LAPS` is a mini sentence with two units; the broadcast form is two labelled numbers
  `FUEL 55.0` `LAPS 23.8`, label 20 px `--ink-3`, value 36 px. Cuts about 25 % of the width. [ours]
- Strip height 96 px with 56 px numerals is generous; irdashies' bar is 14 px text. Fine on a monitor 1 m away.
- `LIMITER OFF` in a solid red chip beside the lap counter [pic pv-pit-rejoin]: loud, good; it is the only red
  filled block. Keep it filled (design-system 1.6).

## 3. Slop list: never do these

1. **Pulsing status badges** (irdashies PIT/TOW/REQ, `animate-pulse` forever). Peripheral motion on a driver's screen.
2. **Blinking a lap time for 5 s** (iRon best-lap blink, 500 / 800 ms). Hides the number half the time it matters.
3. **Zebra and hairlines together** (irdashies slate-800/900 stripes at 70 % over `border-spacing`). Doubles the
   chrome; every row becomes a box.
4. **Full-row fills in a status colour** (the irdashies README says "row yellow when off track", though its source fills only the position cell; any broadcast row wash
   for pit). Colour the cell or the number, not the row.
5. **Coloured outlines as status chips** (2 px borders in irdashies). They vanish at distance; ours are filled.
6. **Italic caps, gradient headers, 700 ms row slides** (irdashies Broadcast tower, `Broadcast/components/TowerRows.tsx`).
   Great for viewers, wrong for the one person driving.
7. **Five font families loaded** (irdashies loads Lato, Noto Sans, Figtree, Inter, Roboto from Google Fonts at start).
   One family, tabular digits, no network at race time.
8. **A different decimal count per widget** (ours: 3 dp gap, 1 dp running clock, iRon: `%.1f` / `%+4.2f` / `m:ss.mmm`).
   Fix one per quantity and keep it across screens.
9. **A word-ellipsis on names** (`Hartl…`). Use the 10 % fade (rule 13) or cut at 12 characters.
10. **Header text that is a sentence with units** (`FUEL 55.0 L · 23.8 LAPS`, `~14 TO GO`). Two labelled numbers.

## 4. Sources

- irdashies (MIT), `main`, read 2026-12-03 unless noted:
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/components/DriverInfoRow/DriverInfoRow.tsx
  - https://github.com/tariknz/irdashies/tree/main/src/frontend/components/Standings/components/DriverInfoRow/cells (PositionCell, CarNumberCell, DeltaCell, LastTimeCell, PitStatusCell, DriverStatusBadges, DriverNameCell, PositionChangeCell, IratingChangeCell)
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/components/DriverClassHeader/DriverClassHeader.tsx
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/Standings.tsx and Relative.tsx
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/components/TitleBar/TitleBar.tsx and SessionBar/SessionBar.tsx
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/components/SectorDelta/SectorDeltaDisplay.tsx
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/domain/sectors/sectorColorUtils.ts
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/components/FuelCalculator/widgets/FuelCalculatorGauge.tsx
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Input/InputBar/InputBar.tsx
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/components/TrackMap/TrackCanvas.tsx
  - https://github.com/tariknz/irdashies/blob/main/src/frontend/theme.css and src/frontend/utils/colors.ts
- iRon (open source C++ overlay): https://github.com/lespalt/iRon (`OverlayRelative.h`, `OverlayStandings.h`, `OverlayDDU.h`)
- benofficial2 overlays: https://github.com/fixfactory/bo2-official-overlays and https://www.simhubdash.com/community-2/dashboard-templates/benofficial2s-official-overlays-for-iracing (functional text only)
- SHO-XD SimHub overlay changelog (tenths for relative gap, 10 px padding): https://www.overtake.gg/downloads/sho-xd-style-simhub-overlays.47212/updates
- RaceLab features: https://docs.racelab.app/news/tags/feature and https://racelab.app/iracing (Lumina theme named; no values)
- iOverlay help: https://ioverlay.app/help (settings only, no values)
- Lovely Dashboard: https://github.com/Lovely-Sim-Racing and https://www.overtake.gg/downloads/lovely-dashboard.51112/updates (releases only)
- Our pictures: `scratchpad/pv-*.png` (8 states); code `dash/www/v2/race.css`, `dash/www/app/pages/race.js`, `dash/www/app/lib/map.js`.

**Unverified:** every exact RaceLab, Kapps, iOverlay, DNR, Garage 61 and SimHub-dash-studio value (nothing public; Garage 61
is a web analysis site with no live overlay, and no UI numbers were found); the glyphs of irdashies'
`buildDeltaPlaceholder`; irdashies Tailwind v4 OKLCH hexes (hex quoted here are Tailwind v3 equivalents); the iRon
`formatLaptime` output format (in `util.h`, not read); any community "best looking dashboard" thread (searches returned
only shop pages and changelogs, no Reddit threads).
