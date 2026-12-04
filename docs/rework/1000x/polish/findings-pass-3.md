# Findings, pass 3 (2026-12-03 22:25, everything deployed through wave 4)

Read-only pass by the finder agent (saved by the lead). Pictures in the scratchpad: p3/home|races|review|review-laps|rig|rig-ac.png,
pv-<case>.png, top-222534.png. Nothing here repeats findings-next (I1-I17, N1-N11) or findings-live-2 (1-23); section 3 checks
whether those landed. Ranked by what Peter feels first. S = under an hour, M = an evening.

## 1. What is still wrong

**1. REVIEW, the deck's REVIEW screen and RIG's LAST RACE all open on the abandoned restart, not his race.** (S-M)
- The real top screen at 22:25: REVIEW shows `Virginia · RACE · TODAY 20:54 · DNF LAP 1` and coaches him on lap 1 (a standing
  start). His real race (Lime Rock, P11 ▲9, 20:13) cannot be reached without the mouse. RIG's LAST RACE is the same restart.
- Cause: `dash/src/review.cs:133-146` `Last()` returns the newest file with laps > 0; the deck reads `/api/review?id=last`; RIG
  reads `perf.last` (a row of about 60 s). P2 hid abandoned restarts from MY RACES and RACES, not from these three.
- Fix: `Last()` skips a race file that `Fmt.abandoned` would flag (race, no timed lap past lap 1, laps <= 1) and prefers a file
  with 3 or more laps from the last 24 h over a shorter newer one; perf's `last` skips rows with dur < 180; REVIEW never makes lap
  1 or an out-lap its subject when a flying lap exists. Test: the 20:54 Virginia file plus the 20:13 Lime Rock file, id=last
  must be Lime Rock. Files: review.cs, perf.cs, review and rig tests.

**2. The race countdown sits on the AI RACE key, and a press opens the AI picker.** (M)
- `plugin.html:715-724`: within 60 min the AI RACE key reads `RACE 13:37` (a time of day) and opens the picker for another car.
- Fix: the countdown on the OFFICIAL key (the add-on paints its face as it does for RIG), HOME's form `14 MIN` above 10 min and
  `4:55` under; AI RACE plain again. Files: plugin.html, deck/layout.json, deck tests.

**3. The deck's RACES keys show only the track's first word: five VIRGINIA keys.** (S)
- `plugin.html:1669` takes the first word; with a picture the day is not drawn. Fix: band = the result `P8` (24 px, 700, ink)
  over `Fmt.trackShort` plus a short day (`VIR · TUE`, 16 px, ink-2); no picture: the same two lines on --raise.

**4. In the standings `L14` (last stop) sits one column from `L18` (the leader's lap).** (S)
- Fix: the leader's GAP cell reads `LAP 18`; the stop mark reads `PIT 14` (20 px, 600, ink-3). race.js:666, 679.

**5. The relative's LAST column holds lap times on some rows and `−0.21/L` trends on others; `+0.09/L` is green.** (S)
- Fix: LAST keeps lap times on every row; the car ahead gets `CATCH 9 L` (gain colour) beside the name; the car behind gets
  `CAUGHT 6 L` (loss colour) only while it closes; no `/L` numbers anywhere. race.js:348-376, race.css.

**6. Practice and timed races show the time left as `20:14`, which reads as the wall clock.** (S)
- Fix: `20 MIN` above 10 min (repainted once a minute) and `4:55` under; timed races `20 MIN · 13 LAPS`, no tilde.
  race.js:244-252 (reuse HOME's countdown or add Fmt.left).

**7. REVIEW's LAPS screen contradicts itself and breaks the house rules.** (M)
- The lap chip says `LAP 1 NO TIME` while the line under it says `LAP 1 1:41.673`; the right panel's header is cut to `BEST …`
  and GEAR is clipped; the foot has four definition sentences from irdash (review.cs:1045 `defs`) that copy-lint never sees
  (delete the footer; copy-lint also scans the strings irdash sends); `OPTIMAL 1:36.535 LAPS 2, 3, 4, 5, 6, 7 2 DEC` puts a list
  where a number belongs (`OPTIMAL 1:36.535` only, review-laps.js:37-38); gold as a data colour (this lap in --ink, the
  reference in --ink-2, the delta in gain/loss, the selected chip in a 3 px --ink frame; gold only on the one button); metres
  beside MPH (feet when imperial, or M once in the header).

**8. REVIEW's main screen says `Left Hook 0.374` four times and shows a placeholder.** (S)
- Drop PROGRESS's TIME LOST block when it repeats the card (review-progress.js:168-172); drop `TREND NEXT SESSION`; the card's
  `0.374` as `+0.374` in --loss everywhere including the deck's rvSecs; PROGRESS best line in --ink, average --ink-3; axis
  labels `25 NOV`.

**9. The deck's REVIEW screen names corners `TURN 5` where the top screen says `Left Hook`; no LAPS key.** (S)
- `rvCorner` prefers the number: use the name when there is one (fitted), the number otherwise, like review.js cornerName();
  add LAPS at (5,3) sending the page's LAPS command.

**10. EXIT is red on every deck screen, the same red as SHUT DOWN, GET OUT and YES.** (S)
- plugin.html:45 `style: 'stop'`. Fix: EXIT on --raise grey with ink icon and word on every add-on screen and the MORE / QUIT
  pages (layout.json); red only for SHUT DOWN, GET OUT, QUIT TO MENU and YES; deck-render-test checks it.

**11. On the grid the relative shows seconds gaps that mean nothing, and the standings are 57 dashes.** (M)
- Fix: during grid and formation the relative's gap column is `–`; the standings' LAST column becomes `QUAL` with each car's
  qualifying time (QualifyResultsInfo, else its best lap in this event): who is fast behind him at the start. racelive.cs
  (optional field), race.js.

**12. RIG's AC screen is laid out loosely.** (S) `AC` twice, BACK floating mid-screen, the active PRESET not shown, the right
half empty, the title still `RIG READY`. Fix: title `AC` with BACK at the right margin of that row; drop the repeated label;
draw the matching preset as selected (the SWITCH look) or none. rig.js, rig.css.

**13. On the deck, gold means five things** (selected, on, busy, the primary key, titles). Decision: selected and on = ink fill
with black text; titles ink; gold only the screen's one primary key and the kept-race corner. Every D3 shot redone after.

**14. The SOUND screen's top row reads `ON REALTEK | SOUND USB2.0 | AUDIO`** (a device name split across keys); `WINDOWS
BUTTKICKER` and `DEFAULT PRO` dimmed jargon. Fix: one key `SOUND` plus `SPEAKERS` or `HEADSET`, no device name; hide dead
preset keys instead of dimming them.

**15. Small race-screen inconsistencies.** (S each) The multiclass header plate `Test car` mixed case on a white plate (upper-case
the class name; a white class plate uses --raise with ink digits); the last five laps about 22 px and run together (30 px,
16 px gaps, oldest left); sector deltas `±0.000` without `prev` (race.js:488 compares with itself: no prev means nothing under
the sector; add prev to the green, practice and multiclass fixtures).

**16. HOME's DRIVE, 23 minutes before a race, does not say it will practise.** (S) Sub line `PRACTICE · GR86 · ROAD AMERICA`
inside the race hour. home.js.

**17. RACES: two colour slips.** (S) `ON YOUTUBE` is a filled green block (the OUT chip's look): --ink-2 word with a green dot;
the selected filter pill has the same white frame as a focused pill: selected = ink fill with black text, focus = the frame.

## 2. Ideas (faster, or a press saved)
- A. QUAL times on the grid (item 11). B. `◀ DRIVE` / `DRIVE ▶` on the deck's REVIEW screen: steps through the last ten drives,
  skipping abandoned ones. C. The REVIEW key shows `+0.312`, the costliest corner, after a race; one press opens it there.
  D. The RACES key shows the result (item 3). E. The relative says what to do, not a rate (item 5).
- Judged and left out: a spoken finish (CrewChief owns the voice); switching to REVIEW by itself at the flag.

## 3. Did the earlier cards land?
- Landed (findings-live-2): 1 on RACES and HOME (not REVIEW or RIG: item 1 above), 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15, 17,
  19, 20, 21, 22. Partly: 16 (PROGRESS axis still `25 Nov`), 23 (the map's corner ring still gold). Landed (findings-next): I14,
  I16, N1, N2, N5, N7, N11. Wrong place: N8 (item 2).

## 4. What landed tonight that he will notice (plain words)
- The race screen grows to fit: in a small field, names and times are much bigger.
- The map is readable in a pack: numbers only on your class and the cars around you, dots for the rest.
- On the grid it shows your best lap at this track. After the flag it says FINISHED once, with your gap to the winner.
- It tells you when to pit: PIT LAP 23, +1 STOP or NO STOP, and SAVE when saving fuel gets you home.
- The car ahead shows CATCH 9 L when you are reeling it in. In practice it shows the lap you need to beat to move up a place.
- Your last five laps sit under the clock, compared with your best. A black flag or a meatball stays on screen until iRacing
  clears it.
- RACES and HOME no longer show restarts as last places; laps that were not clean say NOT CLEAN instead of a dash.
- HOME counts down in minutes (23 MIN), and the gold ring runs from now to the start.
- RIG fits the screen, the AC has its own page, and pressing RIG when it is red fixes the problem.
- The deck has a REVIEW screen, one key per race on RACES, and SHARE LAST RACE right after a race.
- RESTART should work on one press now; after an update the screen says RESTARTING instead of "press HOME".
- The night check results reach HOME, and the AC stops checking all night when nobody is racing.
