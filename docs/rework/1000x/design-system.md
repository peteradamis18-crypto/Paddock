# Paddock design system: broadcast timing standard (race screen first)

Research date 2026-12-02. Scope: the look (colour, type, motion, density) of the race screen and everything built after it.
Feature research is in `research-benchmarks.md` and is not repeated here. House style stays: black, one gold, broadcast
register, numbers and labels, never sentences (CLAUDE.md "Style", PLAN.md 2.4).

How to read the evidence marks: **[code]** = read from open-source code or a live stylesheet; **[measured]** = measured on
this PC (headless Chrome / WCAG maths); **[doc]** = vendor or press page; **[convention]** = widely used, no single
source; **[ours]** = our decision; **[unverified]** = could not confirm, do not quote as fact.

---

## 0. What the pros actually do (the short version)

- **F1 world feed**: black/near-black tower, one bold red accent for the header, white position boxes, team colour as a
  thin bar, not a fill. Timing colours only on the number that earned them. The 2018 typeface (F1 Regular / Wide /
  Turbo / Torque, Wieden+Kennedy, 2017) was criticised by viewers for being harder to read than the 2017 tower: "much
  less legible than last year" (Autosport forum). Lesson: a "designed" display face loses to a plain, tall, open one
  for numbers. [doc]
- **WEC / IMSA (Al Kamel)**: colour on the car **number** and class position only, never the whole row; status as a
  thin coloured bar. Their live stylesheet still uses 2010-era vertical gradients on every label (best-lap
  `#D902D9 → #770177`, pit `#0200FE → #020187`, flags with gradients): the colour meanings are right, the rendering is
  dated. Copy the meanings, not the gradients. [code]
- **irdashies** (open source, the most-used free iRacing overlay): Lato at 10 to 18 px, tabular numerals on gap cells,
  zebra rows in slate, player row amber, lapped cars blue-400, lapping cars red-400, PIT/TOW badges that **pulse**,
  broadcast tower in bold italic caps with gradient headers, rows that slide for 700 ms. Good data rules, busy look. [code]
- **SimHub dashes** (Tritium, Lovely): condensed DIN-style digits (Tritium looks like Bahnschrift Condensed; Lovely asks
  for Roboto), but nearly every number has its own colour (yellow, green, red, cyan boxes): the opposite of broadcast
  restraint. [doc/measured from screenshot]
- **Common ground**: black background, white numbers, one accent, colour used as a signal (purple / green / red / blue /
  grey), tabular digits, right-aligned columns, very little motion.

---

## 1. Palette (CSS tokens for `dash/www/app/design.css`)

All ratios are WCAG contrast against `--bg #050505` [measured]. Every text size on the race screen is 20 px or more and
semibold, which counts as "large text" (AA needs 3:1, AAA 4.5:1); we hold **4.5:1 minimum for anything that carries
data** and 7:1 for numbers read at a glance.

### 1.1 Surfaces

| Token | Value | Role |
|---|---|---|
| `--bg` | `#050505` | page (keep) |
| `--panel` | `#0E0E0E` | zone card. A zone gets a fill **or** a hairline, never both |
| `--raise` | `#1A1A1A` | neutral fill: single-class number plate, empty chip slot, pressed state |
| `--line` | `rgba(242,238,228,.16)` | zone border / header underline (keep) |
| `--rule` | `rgba(242,238,228,.08)` | 1 px separator between standings rows |

### 1.2 Text tiers

| Token | Value | Contrast | Role |
|---|---|---|---|
| `--ink` | `#F2EEE4` | 17.6:1 | primary: every number that matters, YOUR data |
| `--ink-2` | `#B9B4AA` | 9.9:1 | secondary: other drivers' names, "of 22", best lap |
| `--ink-3` | `#8F8A82` | 6.0:1 | labels (AHEAD, LAST), units, "—" no-data dash |
| `--ink-4` | `#5E5B56` | 3.0:1 | decoration only (tick marks, disabled). **Never data** |

Solid hexes, not alpha: alpha text over a coloured row wash changes colour row by row. Keep `--muted` / `--dim` as
aliases (`--muted: var(--ink-3)`, `--dim: var(--ink-4)`) so older pages keep working.

### 1.3 Gold (the one accent)

| Token | Value | Role |
|---|---|---|
| `--gold` | `#C9A24B` | 8.5:1. Only: headline position (P4), the YOU row (bar + name + position), the one primary button |
| `--gold-ink` | `#0A0A0A` | text on gold |
| `--gold-wash` | `rgba(201,162,75,.14)` | YOU row background |
| `--gold-dim` | `rgba(201,162,75,.50)` | gold borders (keep) |

Rule: gold never marks a *state* (good/bad, best, warning). If gold appears more than three times on a screen it is
decoration. [ours]

### 1.4 Timing colours (sector / lap)

| Token | Value | Contrast | Meaning |
|---|---|---|---|
| `--timing-purple` | `#B36BFF` | 6.3:1 | fastest of anyone in the session (same value as today's `--purple`; alias it) |
| `--timing-green` | `#3DDC84` | 11.4:1 | your own best this session |
| (no token) | `--ink` | 17.6:1 | any other completed lap: plain white, as WEC does. **No yellow**: yellow is taken by the flag and OFF |
| `--timing-invalid` | `#8F8A82` | 6.0:1 | cut / off-track lap (Le Mans greys a non-validated time). Same value as `--ink-3` |

Why these: real timing purples are deep violets that die on black (f1-dash uses Tailwind violet-600 `#7C3AED`, 3.6:1;
Al Kamel uses magenta `#D902D9`, 4.8:1) [code + measured]. `#B36BFF` keeps the violet hue at 6.3:1 and is far enough
from iRacing's blue class colour. Al Kamel's personal-best is cyan (`#3FD1D1`), F1's is green; we follow F1 and iRacing
because that is what Peter reads in the sim. [code/convention]

### 1.5 Lap relationship (iRacing F3 rule)

| Token | Value | Contrast | Meaning |
|---|---|---|---|
| `--lap-ahead` | `#FF8A8A` | 9.0:1 | car is a lap (or more) ahead of you: will lap you / do not fight it |
| `--lap-behind` | `#6FA8FF` | 8.5:1 | car is a lap (or more) down on you: you will lap it |
| `--lap-pit` | `#8F8A82` | 6.0:1 | car is on pit road (same grey as `--ink-3`) |

Applied to the **position, number and name** of that row, never to the gap digits. irdashies uses Tailwind red-400
`#F87171` / blue-400 `#60A5FA` / white at 60 % for the same three [code]; ours are a step lighter so they still read at
40 px on black and the red is pinker than `--loss` so the two reds do not merge.

### 1.6 Status chips (filled block, black text, 3 letters)

| Token | Value | Black text on it | Meaning |
|---|---|---|---|
| `--chip-pit` | `#FFA630` | 10.1:1 | on pit road / in stall (amber; same as `--amber`) |
| `--chip-out` | `#22C55E` | 8.7:1 | out-lap after a stop |
| `--chip-tow` | `#FF7A1A` | 7.6:1 | being towed (same orange as the flag glow / meatball) |
| `--chip-off` | `#FFD400` | 13.8:1 | off track right now |
| `--chip-dc` | `#E5484D` | 5.1:1 | disconnected / retired |
| `--chip-ink` | `#0A0A0A` | | text on every chip |

Chips are the **only** filled colour blocks on the race screen (apart from class plates in multiclass). The letters,
not the hue, carry the meaning; hue just lets the eye find them. irdashies draws these as coloured outlines with white
text, PIT/TOW pulsing [code]; outlines at 2 px vanish at a glance, so we fill.

### 1.7 Deltas and gaps (better / worse)

| Token | Value | Contrast | Use |
|---|---|---|---|
| `--gain` | `#3DDC84` (= `--timing-green`) | 11.4:1 | negative split, closing on the car ahead, pulling away from the car behind |
| `--loss` | `#FF6B5E` | 7.3:1 | positive split, losing time (keep today's value) |

Deltas are **coloured digits on black**; chips are **black letters on a colour**. That difference in form is what keeps
"OUT" green and "−0.12" green from being confused, so the rule is absolute: never fill a delta, never write a chip as
coloured text. Today's `--gain #4CD07D` and `#3DDC84` are near-identical; collapse to one green that means "better".

### 1.8 Class colours

iRacing sends a class colour per driver (`CarClassColor`). Its own palette, fastest class first, as irdashies reads it
[code; note irdashies' names for slots 4 to 8 are wrong, these are the real hexes]:

`#FFDA59` yellow · `#33CEFF` blue · `#FF5888` pink-red · `#AE6BFF` purple · `#53FF77` green · `#D35400` orange ·
`#CCCCCC` grey · `#009999` teal. Single-class sessions send `#FFFFFF` (our 14 Nov fixture: every car `0xffffff`).

Policy [ours]:
1. **Single class: no class colour at all.** Number plates are `--raise` with `--ink-2` digits. (Tonight's screen fills
   11 plates with white: they are the brightest things on the screen and say nothing.)
2. **Multiclass: use iRacing's own colour**, because it is what Peter sees in the sim's F2/F3 boxes. It appears only as
   the number-plate fill (black digits) and a 6 px bar on the class header row. Never as text colour, never a row wash.
3. Because `#AE6BFF` sits next to `--timing-purple` and `#FF5888` next to `--lap-ahead`, the form rule above (plates are
   fills, timing is text) is what separates them; do not "fix" it by remapping iRacing's colours.
Real-world reference: WEC Hypercar red, LMP2 blue, LMGT3 green; IMSA GTP black, LMP2 blue, GTD PRO red, GTD green
(number panels) [doc]; LMU uses `#FF000A`, `#0690FF`, `#763993`, `#00FF6A`, `#FFF600` [code, irdashies].

### 1.9 Flags

Not tokens (unchanged): the flag glow at the end of `design.css` and the shared table in `dash/www/v2/ui.js` own them.
The race screen never uses a flag colour for anything else.

---

## 2. Typography

**Font: stay on Bahnschrift** (installed with Windows 11, DIN 1451 lineage, variable weight 300 to 700 and width
axis). Measured in Chrome on this PC [measured]:
- Default digits are **proportional** (`1111` = 133 px wide, `0000` = 215 px at 100 px). With
  `font-variant-numeric: tabular-nums` all digits become 213 px. design.css already sets it on `body`; any component
  that resets `font` shorthand must set it again. Tests should assert it.
- Figure height 0.72 em, cap height 0.71 em, x-height 0.51 em (tall, open digits: what the F1 forum missed in 2018).
- `font-stretch: condensed` and `semi-condensed` both rendered at the same width (188 vs 215 px): Chrome snaps to the
  Condensed instance. Use condensed only for long names in a narrow column, never for numbers.
- Other installed faces with tabular digits by default: Segoe UI, Arial, Arial Narrow, Calibri, Tahoma, Verdana,
  Consolas, Trebuchet. None beat Bahnschrift for numbers; Segoe UI Variable Display is the fallback.

**Google Fonts option for Peter (needs his yes to download):** Titillium Web is the motorsport-world default (used
across sim-racing overlays; its stencil-cut geometry reads "racing"). **Barlow / Barlow Condensed** is the closer
match to the broadcast-tower look (grotesk, DIN-like, nine weights) and **Inter** has the best tabular figures of the
free fonts. Which of them carry a `tnum` feature could not be checked here (the headless test could not load web
fonts) [unverified]; before adopting one, run the same 1111/0000 width test. Recommendation: **keep Bahnschrift**;
offer Barlow as the one alternative, shown side by side on a contact sheet.

**Size from distance [measured maths]:** the dashboard monitor is 27 in at 1920×1080 (0.311 mm per px). Read from
1 m, a digit's height in arc-minutes ≈ 0.77 × font-size in px. In-vehicle display practice (ISO 15008, commonly cited
as 20′ minimum, 24′ preferred) [unverified: standard is paywalled] gives:

| Role | Size | Weight | Arc-min | Notes |
|---|---|---|---|---|
| Hero (P4, AHEAD/BEHIND gap, fuel margin) | 96 px | 600 | 74′ | read in a 0.3 s glance |
| Key number (last lap, split, laps to go) | 56 px | 500 | 43′ | |
| Row number (position, interval) | 40 px | 500 | 31′ | standings |
| Name | 32 px | 400 | 25′ | `--ink-2`, max 12 characters, surname only |
| Label (AHEAD, LAST, LAP) | 20 px | 600, caps, `letter-spacing: .08em` | 15′ | `--ink-3`; the number must make sense without it |
| Chip | 22 px | 700, caps, `letter-spacing: .04em` | 17′ | black on fill |

Rules:
- One family, two to three weights per screen (400, 500/600, 700 for chips). Weight never changes with state (no
  bold-when-best): it moves the layout. State is colour only.
- Bright text on black blooms: above 56 px use 500 to 600, not 700. Below 32 px never use 300.
- Signs: always show `+` / `−` (U+2212, not a hyphen), in a fixed sign slot so the digits do not shift.
- Fixed decimals per field so decimal points line up: gaps, intervals, deltas and sector times 3 dp (thousandths), lap times
  `m:ss.mmm`; only the running lap clock stays at tenths (PLAN.md section 1.2 and section 7 decision 2 overrule the earlier
  "gap 1 dp, interval 1 dp, split 2 dp" line). Exactly level keeps its sign slot: `±0.000`.
- Never: italics (irdashies' broadcast tower, F1's 2025 "varsity" position font), outlined or shadowed text,
  letter-spaced numbers, all-caps names in a table, a second font for "style".

---

## 3. Motion and cadence

| What | Rule | Evidence |
|---|---|---|
| Number refresh | at most 4 per second; repaint only when the displayed string changes; gaps get hysteresis (move the tenth only after it has passed the boundary by 0.05 s) | PLAN 4.2; f1 timing feeds update per timing loop [convention] |
| Blinking | none on the race screen. irdashies pulses PIT and TOW at 1 s; we do not. Flags blink on the light box only | [code] / Peter 2026-11-01 |
| Purple / green lap | the colour belongs to the lap: it shows when the lap completes and stays until the next lap completes. No flash, no glow; a 200 ms colour fade at most | WEC/F1 keep the cell coloured [convention] |
| Row reorder | **instant swap**, then a static `▲2` / `▼1` beside the position in `--gain` / `--loss` for 3 s. Broadcast towers slide rows (irdashies 700 ms ease-in-out) because viewers watch the tower; a driver should not have moving shapes at the edge of vision | [code] / [ours] |
| State change (caution, pit road) | 200 ms crossfade (`--fast`); layout jumps are fine, animated layout is not | [ours] |
| Entrances | none on the race screen (`.enter` is for pages, not live data) | [ours] |
| Background | static black. Nothing animated behind data (F1's 2025 tower added an animated background and drew complaints) | [doc] |

---

## 4. Layout and density

- **Rows**: 80 px tall in standings, 40 px digits (half the row). Row separators are 1 px `--rule`; **no zebra
  banding** (irdashies' slate zebra makes every row a box). The YOU row: `--gold-wash` fill, 4 px `--gold` bar at the
  left, position and name in gold, numbers in `--ink`.
- **Columns**: position right-aligned in a fixed 2-digit slot; number plate 72 × 48 px; name left-aligned; interval
  right-aligned to one fixed edge with tabular digits so decimal points stack; chip slot fixed width at the far right
  (empty when no chip, so the interval never moves).
- **Alignment**: numbers right, words left, nothing centred in a table.
- **Zones**: 24 px outer margin, 16 px gutter, 24 px inner padding. A zone is a `--panel` fill without a border (tonight
  every zone has both). Labels sit top-left of the zone, never above every number.
- **Chrome budget**: no more than about 10 % of pixels non-data (borders, fills, labels). If removing a line loses no
  information, remove it.
- **No-data**: "—" in `--ink-3` in the exact place the number goes. Never blank, never "…" rows.
- **Leader row**: separated from the window by an 8 px gap, not a "…" row or a LEADER label; its interval column shows
  the lap count or the gap to you instead.

---

## 5. Good versus slop: 15 checks (builders and reviewers tick all 15)

1. **One accent.** Gold only on P-position, YOU, primary button. (F1: one red. Slop: Tritium's yellow, green, red,
   cyan and blue boxes all at once.)
2. **Colour is a signal, never a decoration.** If a coloured thing does not mean purple/green/red/blue/grey/chip/class,
   it is ink. (Slop: coloured labels, gold headings.)
3. **Flat fills.** No gradients anywhere. (Slop: Al Kamel's gradient labels, irdashies' IMSA/WEC gradient headers.)
4. **No glows, shadows, bevels, outlines on text.** (Slop: the F1 CSS clone puts a 7 px team-colour text-shadow on
   names.) The flag glow is the one sanctioned glow and it lives at the screen edge.
5. **No textures.** No carbon fibre, no brushed metal, no hex mesh, no noise.
6. **No neon.** Saturated colours only in chips and class plates; text colours stay at the tested values above.
7. **Nothing moves unless a number changed.** No animated backgrounds, sweeps, pulsing badges, tickers, logo loops.
8. **One font family.** Bahnschrift everywhere, tabular digits on every changing number. (Slop: irdashies loads five
   Google families; mixed fonts per widget.)
9. **No italics, no skew, no slanted boxes.** "Speed" styling ages fast (F1 2025 varsity numerals, irdashies italic
   tower, Tritium's angled header).
10. **Words, not icons.** PIT, OUT, TOW, OFF, DC, LAP, FUEL. An icon only when it is the universal one (flag colours).
    (Slop: weather, wind, track-temp and rating icons in a row.)
11. **Numbers do not jump.** Tabular digits, fixed decimals, fixed sign slot, fixed chip slot, right alignment.
12. **Same thing, same place, every state.** Caution and pit road change content, not positions of zones.
13. **Colour never alone.** Every colour state also has letters or a sign (−0.12, ▲2, PIT), for glare and for colour
    blindness (F1 Briefing's main criticism of F1 timing). Purple/green laps: the number itself is the label.
14. **Real assets only.** No drawn cars, helmets or liveries; number plates are type on a fill (Peter's rule).
15. **Fewer, bigger.** If it cannot be read at 1 m in 0.3 s, it is the wrong thing on the race screen, not the wrong
    size. (Before picture: map, "FUEL 0/3 LAPS" sentence, LEADER label, "…" row, white plates.)

Copy list: F1's black tower with white numbers and one accent; WEC's colour-on-the-number-only and grey invalid laps;
iRacing's F3 lap colours; irdashies' data rules (gap and interval, lapped/lapping colours, status words, tabular gap
cells); the DIN-style condensed digits SimHub dashes use.

---

## 6. Token block for builders

```css
:root {
  /* surfaces */
  --bg: #050505; --panel: #0E0E0E; --raise: #1A1A1A;
  --line: rgba(242,238,228,.16); --rule: rgba(242,238,228,.08);
  /* text */
  --ink: #F2EEE4; --ink-2: #B9B4AA; --ink-3: #8F8A82; --ink-4: #5E5B56;
  --muted: var(--ink-3); --dim: var(--ink-4);
  /* gold */
  --gold: #C9A24B; --gold-ink: #0A0A0A; --gold-wash: rgba(201,162,75,.14); --gold-dim: rgba(201,162,75,.50);
  /* timing */
  --timing-purple: #B36BFF; --timing-green: #3DDC84; --timing-invalid: #8F8A82;
  --purple: var(--timing-purple);
  /* lap relationship (iRacing F3) */
  --lap-ahead: #FF8A8A; --lap-behind: #6FA8FF; --lap-pit: #8F8A82;
  /* status chips: filled, black text */
  --chip-pit: #FFA630; --chip-out: #22C55E; --chip-tow: #FF7A1A; --chip-off: #FFD400; --chip-dc: #E5484D;
  --chip-ink: #0A0A0A;
  /* better / worse */
  --gain: #3DDC84; --loss: #FF6B5E;
}
```

---

## 7. Sources

- irdashies source (read 2026-12-02):
  - class colours and LMU colours: https://github.com/tariknz/irdashies/blob/main/src/types/carClass.ts
  - class colour lookup: https://github.com/tariknz/irdashies/blob/main/src/frontend/utils/colors.ts
  - theme, fonts, text sizes, pulse/blink keyframes: https://github.com/tariknz/irdashies/blob/main/src/frontend/theme.css
  - status badges (PIT, OUT, TOW, DNF, pulse): https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/components/DriverInfoRow/cells/DriverStatusBadges.tsx
  - row colours (player amber-300, lapped blue-400, lapping red-400, pit white/60, zebra slate): https://github.com/tariknz/irdashies/blob/main/src/frontend/components/Standings/components/DriverInfoRow/DriverInfoRow.tsx
  - sector thresholds (green ≤ 0.5 %, yellow ≤ 1.0 %): https://github.com/tariknz/irdashies/blob/main/src/frontend/domain/sectors/sectorColorUtils.ts
  - broadcast tower themes (F1 red-600 header, IMSA/WEC gradients, italic caps, 700 ms row slide): https://github.com/tariknz/irdashies/tree/main/src/frontend/components/Broadcast
  - Tailwind values used to translate class names to hex: Tailwind v3 default palette (red-400 `#F87171`, blue-400 `#60A5FA`, violet-600 `#7C3AED`, emerald-500 `#10B981`). irdashies is on Tailwind v4, whose OKLCH values differ slightly [unverified per shade].
- Al Kamel live timing stylesheet (WEC/IMSA timing supplier): https://livetiming.alkamelsystems.com/fiawec (CSS bundle linked from that page): best overall `#D902D9→#770177`, personal best `#3FD1D1`, pit `#0200FE`, Neo Sans Pro.
- Le Mans live timing guide (class colours on number, status bar): https://www.24h-lemans.com/en/news/live-timing-at-the-24-hours-of-le-mans-a-handy-guide-59698
- IMSA classes (number panel colours): https://www.imsa.com/weathertech/discover/the-classes/ and https://www.imsa.com/news/2023/01/12/discerning-the-weathertech-championship-prototype-classes-simplified/
- f1-dash (open-source F1 live timing; violet-600 / emerald-500 / zinc, tabular-nums): https://github.com/slowlydev/f1-dash
- F1 world-feed CSS clone (team colours, F1 font files, 3.25 rem rows): https://github.com/bodzaital/f1-graphics-css
- F1 2017 identity and typefaces: https://wklondon.com/work/formula-1/ and https://www.creativereview.co.uk/formula-1-logo-wieden-kennedy-london/
- F1 font legibility complaints: https://forums.autosport.com/topic/209153-new-f1-font/
- F1 2025 testing graphics (animated background, varsity numerals, reaction): https://www.si.com/onsi/f1/news/f1-fans-rip-apart-2025-graphics-at-pre-season-testing-such-a-shame-01jn19jk806c and https://x.com/mattamys/status/1894680893505273927
- F1 timing accessibility critique (colour-only signals, motion, duration): https://f1briefing.com/f1-digital-content-leaves-fans-behind/
- Sector colour meanings: https://www.formulaonehistory.com/purple-sector-in-f1/ and https://racingnews365.com/what-sectors-are-f1-and-what-do-the-different-colours-mean
- Tritium SimHub dash (screenshot): https://github.com/Tritium-Sim-Racing/tritium-dash
- Lovely Dashboard (Roboto requirement): https://www.overtake.gg/downloads/lovely-dashboard.51112/updates
- SDK Gaming overlay themes (NASCAR / WEC-inspired towers): https://www.sdk-gaming.co.uk/article-categories/overlay-components/
- ISO 15008 table of contents (contrast and character height clauses, values paywalled): https://www.iso.org/standard/62784.html
- This PC: font list `C:\Windows\Fonts`; digit widths, cap and figure heights and contrast ratios measured with Chrome headless and the WCAG 2 formula (2026-12-02).

**Not verified (do not quote as fact):** the exact hex of F1 TV's purple, green and yellow (no published source; screen
grabs vary with broadcast colour grading); F1 tower row heights and refresh rate; RaceSpot and iRacing's official
broadcast overlay specs (nothing public found; "The Gantry" turned out to be an irdashies widget); iRacing's in-sim UI
hex values; IndyCar and MotoGP timing colour keys (MotoGP's are in the paid TimingPass guide); Lovely Dashboard and
RaceLab colour values (Discord / in-app only); ISO 15008 numbers (20′ / 24′ are the commonly cited values); whether
Titillium Web, Barlow or Inter enable `tabular-nums` (test before adopting).
