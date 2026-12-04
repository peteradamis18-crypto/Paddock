# Critique: HOME, RACES, REVIEW, RIG (polish and ease of use, 2026-12-03)

Judged on the live pictures of 2026-12-03 (scratchpad `live-home.png`, `live-races.png`, `live-rig.png`, `live-review.png`) and the
code on main (d615393). No code changed. Tokens are from `dash/www/app/design.css`; type sizes are its scale (`--t-display` 96,
`--t-title` 56, `--t-banner` 48, `--t-read` 36, `--t-body` 24, `--t-label` 20). Labels are 3 words at most.
Benchmarks used: F1 TV and iRacing's own app (home: the next event with one action; results: P and the change lead),
Garage 61 (session list: one row per session, the numbers in columns), YouTube Studio (content list: the state is a small column,
settings live elsewhere), Apple TV (one focused action, big titles, no settings on content pages).

Items are ranked by what Peter notices first. Columns: defect · why it matters · fix (exact) · file.

---

## 0. Across all four pages

| # | Defect | Why | Fix | File |
|---|---|---|---|---|
| 0.1 | On RIG the shell header shows a 20 px grey disc between PADDOCK and the date; the other pages show a "·" | rig.css line 12 declares `.dot {…}` with no page scope, so it restyles the shell's `<span class="dot">` separator. It is a leak, not a design choice | Scope it: `.rig .dot`, `.rig .dot.ok`, etc. Do the same for review.css's unscoped `.card`, `.cards`, `.mk`, `.pos`, `.note`, `.lost`, `.btn .no` (`.card{display:grid;padding:20px 24px}` lands on RACES cards after a REVIEW visit). Add a design-lint rule: every selector in `pages/*.css` starts with the page root class | `app/pages/rig.css:12-13`, `app/pages/review.css:25-60`, `tests/design-lint-test.ps1` |
| 0.2 | The same result reads three ways: RACES "P12 of 12 0 1x", HOME "P12 of 12", REVIEW "P8 of 12" with no +4 | One race, one line, everywhere, or it looks like three products | One helper `Fmt.result(r)` → `P8` (ink) `/12` (`--ink-2`) `▲4` (`--gain`) / `▼2` (`--loss`) / `=` (`--ink-3`), `3x`, `iR +18`. Kill `signed()` in the H1 block: `F.gained` must use `places()` (today `0` vs `±0`) and then the arrow form | `app/lib/format.js:100-125` |
| 0.3 | Track names truncate ("Virginia International Race…") or repeat at 36 px on every card | The longest, least useful words get the most space | `Fmt.trackShort(name)`: drop the FILLER words HOME already has (`home.js:47`) → "Virginia", "Road America", "Sebring". Full name only on REVIEW's top line and RACES' open card | `app/lib/format.js`, `home.js:47` (move FILLER) |
| 0.4 | Gold marks states and dates: "Rig ready" (RIG), "YESTERDAY, 22:50" (RACES), the RACES tab fill, 0.06 s (REVIEW) | design-system 1.3: gold is the P, YOU and the one primary button. Nine gold fills on RACES alone | Dates and labels `--ink-3`; states use `--gain`/`--loss` + words; tabs `--raise` fill + `--ink` border. Count gold per page in the lint: max 3 | all page css |
| 0.5 | CLOSE sits beside the HOME door and does the same thing | Two buttons, one job: a thing to think about | Drop CLOSE; the HOME door, Esc and the deck's HOME key remain. Doors then end at 1872 px on every page | `app/shell.js`, `app/shell.css:24-26` |

---

## 1. HOME (`live-home.png`)

| # | Defect | Why | Fix | File |
|---|---|---|---|---|
| 1.1 | Five minutes before his Toyota GR86 race at Road America, the one gold button reads DRIVE · Mazda MX-5 Cup · Virginia International Raceway | The hero says one race and the only button starts another car at another track. Pressed in a hurry it opens the wrong test drive | `pick()`: (a) when the next race is ≤ 60 min away and its car+track is in MY DRIVE's recents, DRIVE practises that: sub `GR86 · Road America`; (b) otherwise the label says what it is: `DRIVE AGAIN`, sub `MX-5 · Virginia` (short names, 0.3). Never a sub longer than 28 characters | `app/pages/home.js:308-320` |
| 1.2 | Two timepieces: 19:15 at 96 px on the left and the 720 px clock with a countdown in the middle | The eye has to decide which time matters | Within 60 min of a race the left hero becomes the countdown: label `GREEN FLAG IN` (`--t-label`, `--ink-3`), value `4:55` (`--t-display`, 600, `--ink`), and `TODAY 19:15` drops to the label line. The clock keeps only its gold ring; its readout is removed | `home.js:24-30, 200-212, 410-414`, `lib/clock.js` |
| 1.3 | "NEXT GREEN FLAG 0:04:55" is drawn under the hands; the second hand crosses "FLAG" and the 5 | A number that is crossed by a moving line cannot be read in a glance | Follows from 1.2 (no readout in the dial). If it stays: put it at cy + 170 px on a `--bg` plate 360 × 120, hands under it (z-order), and drop the `0:` hour when under 1 h | `lib/clock.js` |
| 1.4 | MY RACES: three identical "Virginia International Race…" rows; the result is the small grey line | The three rows only differ in the part he cannot read | Row = result first: `P8` 56 px `--ink`, `/12` 36 `--ink-2`, `▲4` 36 `--gain`; under it `Virginia · 22:50` 24 `--ink-2`. Row height 112, gap 16. Same track three times: time, not the name, tells them apart | `home.js:229-241`, `home.css:26-29` |
| 1.5 | LAST RACE floats alone 340 px below the list | An orphan button with no visible link to the rows; a second button on a "one button" screen | Remove it. Each MY RACES row is the button (`<button class="mr">`, min-height 112, `--line` hairline on focus) and opens REVIEW for that race (`ctx.go('review',{at:r.startMs})`) | `home.js:117, 121, 241`, `home.css:47` |
| 1.6 | Status line mixes cases and lists four of seven apps: "Rig ready · iRacing · deck · spotter · overlays" | The list says nothing when all is well, and it omits flag lights, wheel, ButtKicker that G1 does check | All good: dot + `RIG READY` (`--t-read`, 600, caps, `--track`, `--ink`) + `7/7` `--ink-3`. Fault: `FLAG LIGHTS OFF` in `--loss` + FIX IT. No app list | `home.js:286-289`, `home.css:53-55` |
| 1.7 | NEXT RACE rows repeat "Toyota GR86 Cup" three times; the hero adds "by SIMAGIC" and "Road America · GR86" | Sponsor words and the car twice: 40 % of the column is repetition | Hero: series without sponsor (`/\s+by\s+.+$/i`), track; car only if it differs from the series name. Later rows of the same series and track: `SAT 18:15`, `SUN 18:15` only (36 px), the series once | `home.js:200-212` |
| 1.8 | Labels "NEXT RACE" (24 px, 600) and "TODAY" (24 px, 400) sit 30 px apart in two styles | Two labels stacked = one too many | One label `TODAY` → merged into the label line: `NEXT · TODAY` | `home.js:201, 206`, `home.css:12-13, 22` |

---

## 2. RACES (`live-races.png`)

| # | Defect | Why | Fix | File |
|---|---|---|---|---|
| 2.1 | Highlights are separate cards wedged between races (3 of the 6 cards on screen), with the same picture as their race | The grid reads race, clip, race, clip; a race's clip sits on another row from its race. Half the screen is duplicates | The card model below: one card per race; highlights are a line inside it and a key in the open card | `races.js:329-342, 282-298`, `races.css:185-192` |
| 2.2 | Nine gold fills: OPEN on every race card, SHARE on every highlight card, the RACES tab | Gold = "press this one"; nine of them is no guidance | Remove OPEN (the whole card already opens: `gridClick`, races.js:426) and the card SHARE. Gold appears once: SHARE in the open card | `races.js:288, 336`, `races.css:66, 188` |
| 2.3 | The page starts with housekeeping: a storage sentence and a thin bar, EMPTY NOW, "Uploads are private MAKE PUBLIC · YOUTUBE TITLES", SELECT ALL SHARED: 175 px before the first race | Apple TV / YouTube Studio: content pages hold content; settings live elsewhere | Move STORAGE (value `236 GB FREE`, action `EMPTY TRASH`) and YOUTUBE (switch `PRIVATE│PUBLIC`, action `TITLES`) to RIG (section 4). RACES keeps a banner only when `lowSpace` (`DISK FULL` + gold `FREE 7 GB`) | `races.js:209-231, 246-270`, `races.css:6-31` |
| 2.4 | A 56 px checkbox on every card, always | Select is a rare job; the box sits on the date and reads as a form | Hidden by default. A `SELECT` outline button ends the tab row; in select mode the boxes show, the bar shows `ALL SHARED`, `SHARE`, `DELETE`, `CANCEL` | `races.js:284`, `races.css:55-58` |
| 2.5 | The biggest line on each card is "Virginia International Raceway" (36 px), the same on all nine | The race's own facts (P, gain, incidents) are what differ | Card model: P at 96 px leads; the track is a 24 px `--ink-2` line, short name | `races.js:286-291`, `races.css:68-87` |
| 2.6 | "On YouTube (private)" in 36 px green and "Not shared" in 36 px grey are the loudest text after P | The share state shouts; the default state ("not shared") need not be said at all | Not shared: nothing. Else a 20 px caps label top-right: `ON YOUTUBE` (`--gain`), `SHARING 41%` (`--ink`), `WAITING` (`--ink-3`), `SHARE FAILED` (`--loss`). "Private" only in the open card | `races.js:259-271, 291`, `races.css:87-95` |
| 2.7 | "+4", "0", "3x" with no anchor; "0" reads as a score | 0.2 | `▲4` / `=` / `▼2`, `3x`; `iR +18` when official | `format.js`, `races.js:301-309` |
| 2.8 | "no clean lap" in lower-case prose where the best lap goes | A sentence in a number slot | `BEST –` : label 20 px `--ink-3` + the one no-value mark `–` 36 px | `races.js:313` |
| 2.9 | Date "YESTERDAY, 22:50" in gold caps with a comma | Gold for a date; comma is prose | `YESTERDAY 22:50`, 20 px, 600, caps, `--ink-3` | `races.js:285`, `races.css:68` |
| 2.10 | Nine near-identical cockpit frames | A picture that tells races apart is worth its 600 × 280; these are not | Flat scrim `color-mix(in srgb, var(--bg) 62%, transparent)` over the whole picture (no gradients, design-system check 3) so the numbers lead; the picture is the race's decisive moment as the thumbnail already promises (USER-GUIDE "the moment of the pass that decided it") | `races.css:51-53`, `dash/src/vault.cs` (thumb pick) |
| 2.11 | Tab label "PRACTICE & QUALIFYING" is 337 px wide | Longest label on the page for the least used tab | `PRACTICE` (qualifying included) | `races.js:219` |
| 2.12 | Open card: "Back to all races" (4 words), "Share with commentary", "With commentary: ready (sync may be off by 0.6 s)" | Sentences on keys and state lines | `BACK`, `SHARE TALK`, state `TALK READY` (`--gain`); the sync figure goes to the log | `races.js:283-288, 393-412` |

### Proposed RACES card (one per race; 3 × 3 visible)

Page: tab row at y 24 (64 px: `RACES  PRACTICE  ALL` left, `SELECT` right), grid from y 112 to 976: cards **600 × 272**, gap 24,
3 columns × 3 rows = nine races on one screen (today: 4.5). Whole card = one button (opens the race). Fill `--panel`, picture under
the flat scrim (2.10), no border; focus/hover: 3 px `--ink` outline (gold stays for SHARE).

```
┌──────────────────────────────────────────────────────────── 600 ┐
│ YESTERDAY 22:50                                      ON YOUTUBE │  20 px caps, --ink-3 │ state label (2.6), absent when not shared
│                                                                 │
│ P8  /12   ▲4   3x   iR +18                                      │  P 96 px 600 --ink · /12 36 --ink-2 · ▲4 36 --gain · 3x 36 --ink-2
│ 1:37.385  PB                                                    │  36 px --ink; PB = chip 20 px 700, --chip-ink on --timing-green
│ Virginia · MX-5 Cup                          HIGHLIGHTS 2:28    │  24 px --ink-2 │ 20 px caps --ink-2 (absent when no clip)
└─────────────────────────────────────────────────────────── 272 ┘
```
Practice/qualifying card: `PRACTICE` (20 px caps `--ink-3`) replaces the P row; `14 LAPS` 36 px; best lap row as above.

Open card (press a card): picture 960 × 540 left; right: track (full name, `--t-title`), car, the result row at the same sizes,
`BEST 1:37.385 · LAP 3`, the share state with `PRIVATE`/`PUBLIC`, the link + `COPY LINK`. One key row, six keys, 72 px:
`WATCH` · `HIGHLIGHTS` (plays the clip) · `SHARE` (gold; opens a two-row pick: `RACE 11:52` / `HIGHLIGHTS 2:28`, the same list the
deck shows) · `TALK OVER IT` · `REVIEW` · `DELETE`. Moments rail under it as today.

---

## 3. REVIEW (`live-review.png`)

| # | Defect | Why | Fix | File |
|---|---|---|---|---|
| 3.1 | The bottom bar says "NEXT TIME · T9a · 0.08 s", but SHOW ME opens T12b and the boxed card is T12b | For a race `top = cards[0]` (T9a) while `showN`/`watchClip` come from `main = race.cleanAir` (T12b): the sentence and its buttons point at different corners | One subject: `planShort(j.plan, main)` and `showN = main.corner.n` from the same object; the bar reads `NEXT TIME · TURN 12B · 0.060` and SHOW ME opens that | `app/pages/review.js:279-295` |
| 3.2 | Four disabled "WATCH no clip" buttons | Four dead controls, each a promise not kept (audit 3, sev 1; still live) | No clip: no button. The row keeps a fixed 200 px empty slot so numbers stay aligned | `review.js:307-310, 342` |
| 3.3 | Hierarchy upside down: the result "P8 of 12" is 36 px top right; the biggest, only gold number is 0.06 s (the smallest loss on the page) | Peter's first question is "how did I do", then "what to change" | Top line right: the 0.2 result row at `--t-banner` 48 (P 600 `--ink`). Losses: all in `--ink`, same size (`--t-read`); the clean-air card's number 36 px, not 56 gold | `review.js:283-287`, `review.css:13, 40` |
| 3.4 | "Your average 1:38.1 · the field 1:37.7 · 12 cars" | A sentence, and tenths where the product standard is thousandths | Two stat pairs: `AVG` 1:38.112 · `FIELD` 1:37.703 · `+0.409` (`--loss`). Label 20 px `--ink-3`, value 36 px | `review.js:185-189` (`paceLine`, `lap1`) |
| 3.5 | Mixed corner names: "T9a", "T12b" beside "Turn 2", "Turn 7" | `cornerName` maps only `/^T\d+$/` | `/^T(\d+)([a-z]?)$/i` → `Turn 9a`; one form on map, list and bar | `review.js:121-126` |
| 3.6 | Labels are phrases: "WHERE THE RACE LOST TIME" (5 words), "POSITION BY LAP" | Rule: 3 words | `TIME LOST`, `POSITION` | `review.js:338-340` |
| 3.7 | Card copy in mixed case and grammar: "TURN-IN 4 mph SLOWER · best lap 3", "Try More entry speed", "clean-air lap 5" | Reads as stitched text | Line 1 `ENTRY −4 MPH` (caps, `--ink`); line 2 `TRY MORE SPEED` (`--ink-2`); sample `LAP 5` (`--ink-3`); tag `CLEAN AIR` | `review.js:164-174, 311-318` |
| 3.8 | Seconds lost at 2 dp ("0.08 s"); deltas elsewhere are 3 dp | Same quantity, different precision per door | `Fmt.delta` → `0.080` (no " s"; the label says TIME LOST). Needs review.cs to stop rounding at 0.01 (`review.cs:1020`) | `review.js:128`, `dash/src/review.cs:1020` |
| 3.9 | Position chart starts at P10 (lap 1) while RACES says started P12 (▲4) | Two pages disagree on the same race | Point 0 = grid slot, x-label `START`; y labels at every distinct place, 20 px `--ink-3`; chart 872 × 150 kept | `review.js:347-359` |
| 3.10 | Map red/green with no key | Green could be "good" or "fast"; it is "gained vs ref" | Key under the map, 20 px caps `--ink-3`: `▬ GAIN ▬ LOSS` in `--gain` / `--loss`; `S/F` at the line | `review.js:367-383`, `lib/map.js` |
| 3.11 | Buttons do not say what they do: SHOW ME (opens the laps screen at a corner), MORE DATA (opens the old v2 workbench in another palette) | One obvious button: its label must name the result | `SHOW TURN 12B` (gold); `LAPS` replaces MORE DATA until the workbench is ported (audit top-20 #11) | `review.js:293-295`, `review-more.js:17` |
| 3.12 | "vs lap 3 · 1:37.385" and "North" mixed case beside caps labels | Small, but every line in two cases | `VS LAP 3 · 1:37.385` label style; config `NORTH` 24 px `--ink-3` | `review.js:154-158, 285` |

Empty areas: the map column's top-left 400 × 300 is empty because the map is centred in a 1:1 box; align the map host top-left
(`justify-content:flex-start; align-items:flex-start`) and give the freed bottom 120 px to the 3.10 key. Laps / progress screens
(`review-laps.js:324,356-358`, `review-progress.js:52-53,146`) carry the sentences audit 3 lists; same treatment as 3.4 and 3.7.

---

## 4. RIG (`live-rig.png`)

| # | Defect | Why | Fix | File |
|---|---|---|---|---|
| 4.1 | Buttons filled white ("AC ON", "AUTO-COOL ON", start-up "ON") mean "this is the state", outlined ones are actions, gold means "the one"; nothing says which is which | "AC ON" filled: is it on, or does pressing turn it on? He has to think, every time | The control model below: states are status text, choices are connected switches, actions are outlined buttons | `rig.js:248-269`, `rig.css:47-60` |
| 4.2 | The AC is a wall of 9 controls; MODE · COOL and FAN · AUTO are buttons whose labels are states that cycle on press | A cycling button hides the next value: he cannot know what a press does | Page: power switch, temperature stepper, auto-cool switch, three presets. Mode and fan only as status (`COOL · FAN AUTO`); cycling stays on the deck's AC screen | `rig.js:250-259` |
| 4.3 | "Rig ready" 56 px in gold | Gold for a state (0.4) | Dot 24 px `--gain` + `RIG READY` 56 px `--ink`; fault: `FLAG LIGHTS OFF` `--loss` + gold `FIX` (the page's one gold) | `rig.js:205-213`, `rig.css:18-20` |
| 4.4 | Seven boxed tiles, six reading "running" with a green dot, each 104 px with both a fill and a border | Repetition hides the one that is wrong; design-system 4: fill or hairline, never both | Compact status list, 2 columns × 4 rows, row 56 px, no box: dot 20 px + name 24 px `--ink-2`; fine rows show no word; a fault row: name `--ink`, word `NOT RUNNING` 24 px caps `--loss`, row fill `--raise` | `rig.js:220-224`, `rig.css:23-31` |
| 4.5 | "Rig check 03:00: all good" | A sentence with a colon | `NIGHT CHECK` label + `03:00 · OK` (`--gain`) / `03:00 · 2 FIXED` (`--amber`). Send `{at, ok, fixed}` and let the page write it | `rig.js:222-223`, `dash/src/nightlyrules.cs:51` |
| 4.6 | "Quiet PC · not set up" in dim grey at the top of the right column | A note about a feature that does nothing, in prime space | Not set up: render nothing (or one row under MORE). Set up: switch `QUIET PC  ON│OFF` + status list | `rig.js:236-240` |
| 4.7 | LAST RACE: "124" with no unit beside "103.2 fps"; labels "Average fps" / "Worst second" mixed case; "SMOOTH · GPU 45 % · CPU 34 %" | Two numbers, two formats | `AVG FPS` 124 · `LOW FPS` 103 (both 0 dp, 96 px, `--ink`); verdict as label `SMOOTH` (`--gain`) + `GPU 45%  CPU 34%` 24 px `--ink-2`; track short + date in the label line | `rig.js:105-131, 226-235`, `rig.css:38-46` |
| 4.8 | MIC "● Default" + NEXT: the green dot here means "Windows default", elsewhere "running" | One symbol, two meanings | `MIC` label, value = device name 24 px, `DEFAULT` 20 px caps `--ink-3` after it; button `NEXT MIC` | `rig.js:262-266` |
| 4.9 | MORE alone at bottom-left opens the old Performance page (11-15 px type, blue band) | An orphan into another product | Rename `PC DETAIL`; place it under LAST RACE as the block's own action; retire `v2/perf.html` (audit top-20 #11) | `rig.js:183, 207` |
| 4.10 | "room 69°F", "Cool · fan auto" lower-case status words | Mixed case | `ROOM 69°F`, `COOL · FAN AUTO` as label style | `rig.js:252-255` |

### Proposed RIG control model

Three kinds of thing, each with one look, used the same way on every page (RIG first, then RACES' select bar and Friends):

| Kind | Look | Used for |
|---|---|---|
| STATUS (not pressable) | label 20 px 600 caps `--ink-3` + value 36 px `--ink`; optional 20 px dot (`--gain` ok, `--loss` fault, `--amber` attention, `--ink-4` off). No border, no fill | rig apps, AC mode/fan, room temp, last race, night check, disk free |
| SWITCH (pick one of 2-3) | one connected pill: track `--raise`, 2 px `--line`, radius 32 px; segments min 128 × 64, 24 px 600 caps; current segment fill `--ink`, text `--bg`; others text `--ink-2`. Never a lone filled button | AC power `ON│OFF`, auto-cool `ON│OFF`, start-up sound `ON│OFF`, YouTube `PRIVATE│PUBLIC`, Quiet PC `ON│OFF` |
| ACTION (does something once) | `.btn` outline (2 px `--line`, 64 px); gold only for the page's one primary (FIX when a fault; none when all is well) | presets `MAX COOL`, `COMFORT`, `QUIET`; `NEXT MIC`; `EMPTY TRASH`; `TITLES`; `PC DETAIL` |

Steppers are an ACTION pair around a STATUS: `[−] 69°F [+]` (buttons 72 × 64, value 36 px, `ROOM 69°F` under it).

RIG layout (1920 × 992 under the header, 64 px side margins):
- Top band (y 24-120): status dot + `RIG READY` 56 px; right end: gold `FIX` only on a fault.
- Left column (760 px): `RIG` status list (4.4), then `NIGHT CHECK`, then `LAST RACE` (4.7) with `PC DETAIL`.
- Right column (920 px), rows of 80 px, label column 240 px: `AC` status `COOL · FAN AUTO`; `POWER` switch; `TARGET` stepper;
  `AUTO-COOL` switch; `PRESET` three actions; then `START-UP SOUND` switch; `MIC` + `NEXT MIC`; then (moved from RACES)
  `DISK` status `236 GB FREE · 6 GB TRASH` + `EMPTY TRASH`; `YOUTUBE` switch `PRIVATE│PUBLIC` + `TITLES`.

---

## 5. Keep (already right)

- The four doors in 36 px caps, the active one gold with a 3 px underline; the 88 px header; the page area starting under it.
- HOME's quiet layout and the 720 px clock with the gold ring in the last 30 minutes (only the readout goes, 1.2).
- The DRIVE button's step words while it runs (CHOOSING CAR, OPENING IRACING, LOADING) and `FAILED · <step>` + RETRY.
- The H1 result data on RACES and HOME: P, field, places, incidents, iR, best vs PB, PB in green. The data is right; only the form changes.
- RACES: the whole card opens the race; DELETE with an 8 s UNDO instead of "are you sure"; the moments rail in the open card.
- REVIEW: map as the hero with numbered corners that match the list; position-by-lap chart (plain SVG, no library); one plan line.
- RIG: the seven apps checked (SimHub flag lights, wheel, ButtKicker since G1); FIX greys with `NOT WHILE DRIVING` in a session.
- design.css as the one owner of colours and sizes, and the lint that enforces it; tabular digits on `body`; 64 px minimum buttons.
- Offline: pages grey and keep the last answer instead of going blank.
