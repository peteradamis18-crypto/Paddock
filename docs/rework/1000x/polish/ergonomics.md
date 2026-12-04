# Paddock ergonomics: glance reading and seat use (top screen, 1920x1080)

Research date 2026-12-03. Companion to `../design-system.md` (colour, type, motion). Marks: **[doc]** = published guideline
(recalled from the document; URLs in section 4 were NOT fetched in this session, so check a figure before quoting it as
law), **[calc]** = arithmetic shown here, **[ours]** = our decision, **[unverified]** = could not confirm. Peter's real
screen size and eye distance are unknown (assumed 24 to 27 in, 1.0 to 1.3 m): one tape-measure reading would turn the
ranges below into one number.

## 0. The arithmetic (top screen, 16:9, 1920x1080)

Pixel pitch = panel width / 1920. Width = diagonal x 16 / sqrt(16^2+9^2) = diagonal x 0.8716.
- 24 in: 609.6 mm x 0.8716 = 531.3 mm wide, **pitch 0.2767 mm**.
- 27 in: 685.8 mm x 0.8716 = 597.7 mm wide, **pitch 0.3113 mm**.

One arc-minute at distance D = D x tan(1/60 deg) = D x 0.000290888: **0.2909 mm at 1.0 m, 0.3782 mm at 1.3 m**.

Character height means digit height; Bahnschrift digits are 0.72 em (design-system.md). So

`font px = A(arcmin) x (mm per arcmin at D) / (0.72 x pitch)` = **A x k**, with k (font px per arcmin):

| Panel, distance | mm/arcmin | k = mm/arcmin / (0.72 x pitch) |
|---|---|---|
| 27 in, 1.0 m | 0.2909 | 0.2909 / (0.72 x 0.3113 = 0.2241) = **1.30** |
| 24 in, 1.0 m | 0.2909 | 0.2909 / (0.72 x 0.2767 = 0.1992) = **1.46** |
| 27 in, 1.3 m | 0.3782 | 0.3782 / 0.2241 = **1.69** |
| 24 in, 1.3 m | 0.3782 | 0.3782 / 0.1992 = **1.90** |

Check against design-system.md: it says 0.77 arcmin per px at 27 in / 1 m, which is 1/1.30. Agrees.

**Minimum font size in px (digit height A arcmin x k):**

| Tier (target arc-min) | 27in 1.0m | 24in 1.0m | 27in 1.3m | 24in 1.3m | **Baseline k=1.5** |
|---|---|---|---|---|---|
| Tertiary / unit (16', ISO floor) | 21 | 23 | 27 | 30 | **24** |
| Reference table (20') | 26 | 29 | 34 | 38 | **30** |
| Secondary (24', glance) | 31 | 35 | 41 | 46 | **36** |
| Primary (45') | 58 | 66 | 76 | 85 | **68** |
| Hero (60') | 78 | 88 | 101 | 114 | **90** |

Why these arc-minute values: ISO 15008 character height floor about 16', 20 to 22' preferred, hence 16' for things the
number does not depend on, 20' for rows read on demand, 24' and up for what a 2-second glance must catch [doc, paywalled,
exact figures **unverified**]. Cross-check: Apple tvOS body 29 pt on a 1080p 55 in TV (pitch 0.634 mm) read at 3 m is
29 x 0.72 x 0.634 / (3000 x 0.000291) = 15' [calc], so a TV UI that people read relaxed sits right at our 16' floor.
We hold the **baseline k = 1.5** (24 in at 1.0 m, or 27 in at about 1.15 m); every size below is a baseline floor.

**Items per glance [calc].** NHTSA allows 2.0 s per glance. A fixation plus saccade is about 0.28 s (0.25 + 0.03);
refocusing from the road screens to the top screen and back costs about 0.4 s each way [unverified, typical
accommodation figures]. Usable reading time = 2.0 - 0.8 = 1.2 s, so 1.2 / 0.28 = **about 4 items**. This agrees with
Cowan's 4 plus or minus 1 working-memory chunks, and is why the limit is 4, not Miller's 7.

---

## 1. Rules with numbers

### A. Glance reading while driving (race screen, any page shown during a session)

1. **One glance = 2.0 s maximum**; the whole task of reading the screen = **12 s maximum** across glances. NHTSA
   Visual-Manual Driver Distraction Guidelines. https://www.nhtsa.gov/sites/nhtsa.gov/files/distraction_nhtsa-guidelines.pdf [doc]
2. **At most 4 items in the glance zone** (your position, gap or delta, fuel or laps, one alert). A number plus its unit
   is one item; a row of 4 fields is 4. Calc in section 0; Cowan 2001. https://doi.org/10.1017/S0140525X01003922 [calc]
3. **No reading, no scanning for the answer**: the answer is in one fixed place. Every glance item sits at a fixed
   (x, y) that never moves, so the eye goes there without searching. Hick's law: time = b x log2(n+1), so each doubling of
   choices adds a constant; fixed place makes n = 1. https://lawsofux.com/hicks-law/ [doc]
4. **Text floors (baseline k = 1.5)**: hero >= 90 px (60'), primary >= 68 px (45'), secondary >= 36 px (24'),
   reference rows >= 30 px (20'), labels/units >= 24 px (16'). ISO 15008. https://www.iso.org/standard/71528.html [doc, figures unverified]
5. **Max 3 sizes per glance zone** and a ratio of at least 1.6 between neighbouring tiers (36 to 58 to 90), so rank is
   readable without reading. Apple HIG typography. https://developer.apple.com/design/human-interface-guidelines/typography [doc]
6. **Digits only for the glance, max 6 characters per number** (-0.342 is 6). Anything longer is reference. Our
   fixed-decimals rule in design-system.md section 2 keeps the width constant [ours].
7. **Contrast: 7:1 for glance numbers, 4.5:1 for all other data text, 3:1 for non-text marks and focus rings.** WCAG 2.2
   1.4.3 and 1.4.11 (AAA 7:1 is 1.4.6). https://www.w3.org/TR/WCAG22/#contrast-minimum [doc]. ISO 15008 minimum is about 3:1
   [unverified]. Tier ink-4 (3.0:1) is never data.
8. **Alerts: one at a time, in a fixed zone, with a word plus a colour** (PIT, OFF, LOW FUEL). Never two alerts at the
   same moment: show the highest priority and queue the rest. MoTeC / AiM practice: warnings only on exception, never a
   permanent coloured panel. https://www.motec.com.au/ [convention, specific page **unverified**]
9. **Alarm must be visible without looking at it**: filled block >= 12 percent of zone area or >= 240 px wide, edge of
   the glance zone rather than the middle (peripheral detection falls off above 10 to 15 deg) [ours + calc: 1.0 m,
   240 px x 0.3113 = 75 mm = 4.3 deg wide, so peripheral at the screen edge works only if the block is that wide].
10. **No motion in the glance zone except the number changing.** Number refresh <= 4 per second, repaint only when the
    string changes (design-system.md section 3). No carousels, tickers or scrolling while the sim runs. WCAG 2.2.2
    (anything moving > 5 s needs pause). https://www.w3.org/TR/WCAG22/#pause-stop-hide [doc]
11. **Flash <= 3 per second and a slow pulse (about 1 Hz) for alarms**; never faster. WCAG 2.3.1 (3 flashes in any 1 s
    is the hard ceiling). https://www.w3.org/TR/WCAG22/#three-flashes-or-below-threshold [doc]. The 1 Hz is [ours].
12. **Three-glance rule** (a dash is read in at most three looks: where am I, am I gaining, what is next) is a common
    motorsport design maxim [convention, no authoritative source found: **unverified**]. We use it as: glance 1 reads
    P and gap, glance 2 delta, glance 3 fuel/lap.

### B. Feedback timing (any press, any page)

13. **0.1 s**: the screen reacts to a key press (focus moved, button pressed state). Above 100 ms feels like a lag.
    Nielsen response times. https://www.nngroup.com/articles/response-times-3-important-limits/ [doc]
14. **1 s**: the action visibly started and the page shows the result or a busy state. Under 1 s the user keeps his flow
    of thought. Same source. Doherty threshold 400 ms is the stricter figure for repeated actions. [doc]
15. **10 s**: attention limit. Any action that may take > 1 s shows a state word ("STARTING", "WORKING"); > 10 s shows
    a progress number (% or seconds left). Same source. And it ends in a stated result ("DONE" / "FAILED: why"), never silence [ours].
16. **A press that arrives twice (2 to 3 times, 29 ms to 1 s apart, CLAUDE.md rule 6) must not show two outcomes.**
    Visual state flips once; a repeat inside 0.7 s changes nothing on screen [ours].
17. **A toast or confirmation stays >= 6 s and is dismissed by any key**, never by a timer alone; failures stay until
    acknowledged. WCAG 2.2.1 Timing Adjustable. https://www.w3.org/TR/WCAG22/#timing-adjustable [doc] (6 s: [ours]).

### C. Colour as state

18. **Never colour alone**: every state also has a sign, a letter or a shape (-0.34 vs +0.34, PIT, a notch on the bar).
    About 1 in 12 men (8 %) has red-green deficiency. WCAG 1.4.1. https://www.w3.org/TR/WCAG22/#use-of-color ;
    https://www.colourblindawareness.org/colour-blindness/ [doc]
19. **At most 5 state hues on a screen** (purple, green, red, amber, blue); everything else ink tiers. One hue = one
    meaning across all pages (design-system.md sections 1.3 to 1.7). Gold is never a state [ours].
20. **A state colour is applied to the smallest thing that earned it** (the number, a chip), never to a row or panel
    wash, except one alert block (rule 9) [ours; WEC / F1 practice per design-system.md section 0].
21. **Red and green are close in luminance** (loss #FF6B5E 7.3:1 vs
    gain #3DDC84 11.4:1 on black; their mutual ratio is (11.4+.05)/(7.3+.05) = 1.56:1, so red/green alone fails for many). Keep a sign or a
    width/shape difference, rule 18 [calc from design-system.md].

### D. Pages used from the seat (Stream Deck keys, no precise mouse)

22. **One primary action per page, bigger than anything else, focused by default.** tvOS HIG focus, Android TV
    "one clear next step". https://developer.apple.com/design/human-interface-guidelines/focus-and-selection ;
    https://developer.android.com/design/ui/tv/guides/styles/focus-system [doc]
23. **Target size >= 72 x 72 px (22 mm on 27 in), gap between targets >= 16 px.** Floor: WCAG 2.2 2.5.8 is 24 x 24 CSS px
    (AA), 2.5.5 is 44 x 44 (AAA); Apple 44 pt; Google 48 dp (about 9 mm). https://www.w3.org/TR/WCAG22/#target-size-minimum ;
    https://m3.material.io/foundations/accessible-design/accessibility-basics [doc]. 72 and 16 are [ours] for tremor/imprecision (Fitts).
24. **Max 7 focusable things per page (Miller) and reachable in <= 3 key presses** from the default focus [ours;
    Android TV D-pad guideline of short focus paths **unverified**]. Pages with more split into sub-pages ("MORE").
25. **Focus is always visible**: >= 3 px outline at >= 3:1 against both sides, never hidden by another element.
    WCAG 2.4.7 and 2.4.11 (Focus Appearance, 2 px minimum perimeter). https://www.w3.org/TR/WCAG22/#focus-appearance [doc]
26. **Back always works and lands one level up**; the same key everywhere; no focus traps; focus order = reading order
    (top-left to bottom-right). tvOS HIG. https://developer.apple.com/design/human-interface-guidelines/focus-and-selection [doc]
27. **No timeouts, no drag, no hold, no double-click, no gesture.** WCAG 2.2.1, 2.5.1 (pointer gestures), 2.5.7 (no
    drag-only). https://www.w3.org/TR/WCAG22/#dragging-movements [doc]. Act on key-up/press once (2.5.2 pointer cancellation).
28. **Confirm only what cannot be undone** (delete, empty trash, upload public). Everything else gets UNDO for >= 10 s
    instead of "Are you sure?". Confirmation = a second, differently named big button (EMPTY 6 GB), default focus on
    CANCEL. WCAG 3.3.4 Error Prevention; Nielsen heuristic 3 and 5. https://www.nngroup.com/articles/ten-usability-heuristics/ [doc]
29. **Text on seat pages >= 24 px (16'), line text <= 3 words per label; no sentences** (CLAUDE.md, no-sentences rule).
    Safe margin >= 32 px (a monitor has no overscan; tvOS/Android TV TV safe areas of about 5 % (96 x 54 px) do NOT
    apply; **unverified** that the bezel hides nothing) [ours].
30. **A page shows only what can change a decision**: all-green status collapses to one "ALL GOOD" line; only failures
    list themselves. Hick (rule 3). [ours]

## 2. Our screens against the rules

Measurements are estimates from the 1920x1080 pictures (row pitches and glyph heights read off pixel positions, +/- 2 px).
At the baseline k = 1.5, arc-min = font px / 1.5.
### 2.1 Race screen (pv-green.png)
- **V1 Labels too small.** AHEAD/LAST/GAP/INT headers and "of 19", S1..S4 caption row, "BEST" and "LAST" tags: about 20 to 24 px
  = 13 to 16'. Rule 4. Fix: every label >= 24 px (28 px for LAST / BEST next to the delta); header columns in
  ink-3 at 24 px.
- **V2 Sector sub-values too small and grey.** The row under S1..S4 (18.592, 30.448, 38.340, 23.723) is about 22 px in
  a grey near ink-3 = 15'. Rule 4. Fix: 26 px, or drop the row (it duplicates the S line's reference; show the
  reference only for the sector just completed).
- **V3 Too many items.** Count: header 6, left list 7 rows x 4 = 28, map 19 bubbles, delta panel about 17, right table
  19 rows x 5 = 95; about 165 on screen against a glance of 4. Rule 2 and 3. Fix: make the glance zone explicit: hero
  position, delta, gap ahead/behind, fuel margin = 4 items at hero or primary size; every other zone drops one tier
  (ink-2, never bigger than 36 px) so the eye has an obvious place to land.
- **V4 The same standings twice.** Left list (7 neighbours) and right table (all) repeat positions and last laps; the YOU
  row is gold twice. Rule 30. Fix: keep one. Preferred: left = neighbours only (no change), right table shows rows
  position +/- 4 around you in full ink and the others at ink-3, 28 px, 14 rows max in single class.
- **V5 Left list order is confusing at a glance.** It is sorted by on-track gap (P2, P3, P18, P4, P19, P5, P6), so P18
  and P19 sit between P3 and P4. Rule 3. Fix: a 2 px rule above and below the YOU row, and the gap column labelled
  AHEAD / BEHIND in 24 px once per block; lapped cars keep blue/red (they already do).
- **V7 Reference text.** Right table digits about 34 px (23', pass rule 4). Multiclass table digits about 26 to 28 px
  = 17 to 19' (pass floor, under the 20' target). Fix: >= 30 px in multiclass, and cut each class block to 5 rows
  around you (24 rows -> 15).
- **V8 Chip text.** OUT / OFF / PIT / TOW / DC in 22 px bold = 15'; chip is about 64 x 34 px. Rules 4 and 9. Fix: 26 px
  text in a 72 x 40 px chip.
- **V9 Dimmed rows fail contrast.** PIT row (P9) and DC row (Ortega): whole row at about 3:1. Rule 7. Fix: dim by
  one tier (ink-3 = 6:1 at least), not by opacity; the chip carries the state.
- **V10 Header.** "P4 of 19 / LAP 31/52 / +3" ok (P4 about 52 px = 35', below the 45' primary). Fix: P4 to >= 68 px,
  and +3 (positions gained) gets a second cue: an arrow glyph, not colour alone (rule 18).
### 2.2 Multiclass (pv-multiclass.png)
- **V14 "CLASS P5" in the header** is white 36 px bold next to gold P17: two competing primaries. Rule 5. Fix: P17 hero,
  CLASS P5 as secondary (ink-2, 36 px) and one label.
### 2.3 Chips picture (pv-chips.png)
- Same findings as V8 and V9; OUT (green fill) vs green timing digits is kept apart by form (fill vs text) and the word.
### 2.4 Home (live-home.png)
- **V18 Identical, truncated rows.** MY RACES shows "Virginia International Race..." three times, differing only in
  result. Rules 29, 30. Fix: lead with the result at 36 px ("P8 of 12  +4") and the track as a 24 px short name
  ("Virginia"), no ellipsis.
- **V19 Second hand crosses text.** The gold second hand passes over "NEXT GREEN FLAG" and "0:04:55" (countdown 36 px).
  Rule 10 and 7. Fix: move the countdown out of the dial (beside it, 90 px, "GREEN IN 4:55") or hide the second hand
  inside 10 minutes of green.
- **V20 Small sub-lines**: "Road America · GR86", "Sat 5 Dec · Road America", "Yesterday · P8 of 12" at about 22 px in
  ink-3 = 15'. Rule 4 / 29. Fix: 24 px minimum, 26 px recommended.
- **V22 LAST RACE button** (196 x 62, bottom of MY RACES, detached from its list): target < 72 px tall, ambiguous label.
  Rules 22, 23. Fix: 72 px high, label "WATCH LAST RACE" or fold into row 1.
### 2.5 Races (live-races.png)
- **V25 Storage line** "30 GB used · 236 GB free · about 508 more races · 6 GB in trash · EMPTY NOW" is a 24 px sentence
  of 5 numbers with a small destructive link. Rules 28, 29. Fix: one number ("236 GB FREE") and EMPTY as a 72 px button
  inside a Trash block, with the confirmation of rule 28 (EMPTY 6 GB, default focus CANCEL).
- **V26 Tiny underlined links** MAKE PUBLIC, YOUTUBE TITLES: about 24 px tall x 150 px wide, no padding (rule 23), and
  MAKE PUBLIC is irreversible publishing (rule 28). Fix: buttons >= 72 px; MAKE PUBLIC needs the two-step.
- **V27 Gold everywhere**: 3 filter pill (1 filled) + about 9 OPEN/SHARE gold buttons + gold HIGHLIGHTS labels = gold
  well over 3 (design-system.md section 1.3). Fix: only the focused card's OPEN is gold; others outline.
- **V29 Text on photos**: "YESTERDAY, 22:50", "no clean lap · Mazda MX-5 Cup" at 22 px over a busy photo; contrast
  is unmeasured but the scrim is partial (rule 7, 4). Fix: 24 px on a solid #0E0E0E strip under the photo, not over it.
### 2.6 Rig (live-rig.png)
- **V33 Six "running" tiles** repeat one word with a green dot; all good state spends 7 tiles. Rule 30. Fix: one "RIG READY"
  line; tiles only for non-running parts.
- **V34 Low-contrast text**: "Quiet PC · not set up" and its row in ink-4 (about 3:1): rule 7 / 29. Fix: ink-3
  or hide until relevant (not a decision now).
- **V35 About 30 focusable things.** AC row alone has 10 buttons (AC ON, -, +, AUTO-COOL, MODE, FAN, MAX COOL, COMFORT,
  QUIET, plus a value). Rule 24. Fix: one "COOLER / WARMER" pair of 96 px keys + AC ON/OFF; the rest under MORE.
- **V37 NEXT button** (mic cycle) at the bottom right, away from the MIC row it acts on and named with no object.
  Rules 22, 29. Fix: a "CHANGE MIC" button in the MIC row, or hide while the mic is Default.
- **V39 Hierarchy**: "Rig ready" is gold 56 px as a heading while the real primary info (the fps pair, 100 px) is white: gold must
  mark the one thing to act on or read first (rule 5). Fix: heading ink; no gold.
### 2.7 Review (live-review.png / shell-review.png)
- **V41 Disabled buttons "WATCH no clip" x 4**, 220 x 64 px each in ink-4 (<4.5:1 contrast and dead). Rule 7, 30.
  Fix: hide when there is no clip; show WATCH only when it works.
- **V42 Sentence lines**: "Your average 1:38.1 · the field 1:37.7 · 12 cars" (36 px) and "TURN-IN 4 mph SLOWER · best lap 3 /
  Try More entry speed" (22 to 24 px, ink-2). Rule 29 and no-sentences. Fix: "YOU 1:38.1  FIELD 1:37.7" as two numbers with labels;
  the tip becomes "TURN-IN -4 mph" at 36 px and the advice line is cut.
- **V43 Red/green heat-trace on the map** is colour only (rule 18, 21; the ratio between hues is about 1.5:1).
  Fix: add a second cue: loss segments thicker (10 px vs 6 px) or hatched, gain thin.
### 2.8 Across all pages
- **V50 No visible focus** in any picture (nothing indicates which control a deck key would press). Rule 25. Fix: a 3 px gold
  or ink outline plus a 4 px offset on the focused control, on every page, default focus on the primary action.

## 3. The no-think checklist (every Paddock screen)

A builder ticks all ten, in the live picture, before the screen is called done.

1. [ ] **One primary action** is the largest, filled and focused on arrival; there is only one gold button (rule 22).
2. [ ] **Glance zone <= 4 items** while a session runs; everything else is at least one tier smaller (rules 2, 3).
3. [ ] **Text floors**: nothing under 24 px; hero >= 90, primary >= 68, secondary >= 36, rows >= 30 px at 1920x1080 (rule 4).
4. [ ] **No sentence**: no line with a verb; numbers + labels + units only; <= 3 words per label (rule 29).
5. [ ] **Targets**: every control >= 72 x 72 px with >= 16 px between; reachable in <= 3 key presses; <= 7 on the page (rules 23, 24).
6. [ ] **Focus ring** visible on the focused control at >= 3:1, >= 3 px; Back works from every page and lands one level up (rules 25, 26).
7. [ ] **Colour is never the only cue**: each state has a sign, a letter or a shape; <= 5 state hues; gold <= 3 uses (rules 18 to 20).
8. [ ] **Contrast**: glance numbers >= 7:1, other data >= 4.5:1; no ink-4 text; no text over a photo or hand without a solid strip (rule 7).
9. [ ] **Timing**: reaction to a key <= 0.1 s; busy word at 1 s; progress number at 10 s; result stated; duplicate press harmless (rules 13 to 16).
10. [ ] **Nothing to think about**: all-good collapses to one word; no timeouts, drags, holds or gestures; destructive actions
    get one named confirm with CANCEL focused, everything else UNDO >= 10 s (rules 27, 28, 30).

---

## 4. Sources

Nothing was fetched this session; figures are from the documents as recalled, so spot-check a number before quoting it.
- NHTSA Visual-Manual Driver Distraction Guidelines (78 FR 24818, 2013): https://www.nhtsa.gov/sites/nhtsa.gov/files/distraction_nhtsa-guidelines.pdf (2 s, 12 s; detail unverified)
- ISO 15008:2017 in-vehicle visual presentation: https://www.iso.org/standard/71528.html (paywalled; 16 to 20' and 3:1 unverified)
- WCAG 2.2: https://www.w3.org/TR/WCAG22/ (1.4.1, 1.4.3, 1.4.6, 1.4.11, 2.2.1, 2.2.2, 2.3.1, 2.4.7, 2.4.11, 2.5.1, 2.5.2, 2.5.7, 2.5.8, 3.3.4)
- Apple HIG tvOS: https://developer.apple.com/design/human-interface-guidelines/focus-and-selection and /typography (29 pt body unverified)
- Google TV / Android TV: https://developer.android.com/design/ui/tv ; Material 3 target size 48 dp: https://m3.material.io/foundations/accessible-design/accessibility-basics
- Xbox / PlayStation dashboards: pattern only (large tiles, one focused tile); no vendor document read, unverified.
- MoTeC / AiM: https://www.motec.com.au/ , https://www.aim-sportline.com/ ; "alarms on exception" and the "three-glance rule" are convention, unverified.
- Nielsen Norman Group: https://www.nngroup.com/articles/response-times-3-important-limits/ ; https://www.nngroup.com/articles/ten-usability-heuristics/
- Hick https://lawsofux.com/hicks-law/ ; Cowan 2001 https://doi.org/10.1017/S0140525X01003922 ; Colour Blind Awareness https://www.colourblindawareness.org/colour-blindness/
- Ours: `docs/rework/1000x/design-system.md`, CLAUDE.md; pictures in the scratchpad (pixel sizes are +/- 2 px estimates, not scripted).
