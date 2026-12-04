# Findings, pass 4 (2026-12-04 00:10, everything deployed through wave 5)

Read-only pass by the finder agent (saved by the lead, condensed). Pictures in the scratchpad: p4/home|races|review|review-laps|
rig|rig-ac.png (live, 00:08), top-000831.png, pv-<case>.png (00:09); the deck from .claude/worktrees/agent-adb93b59d8089afb1/
tests/shots/rework/d5-*-after.png and keysheets/preview-*.png. Live GETs: /perf (last = the 20:54 Virginia file, dur 213 s),
/api/review?id=last (Lime Rock 20:13). S = under an hour, M = an evening.

## 1. Did pass 3 land? Yes for 1 (REVIEW and the deck; NOT RIG), 2, 3, 4 (but the leader's lap is one behind), 5, 6, 9, 10, 11,
12, 14, 15, 16 (Practice in mixed case), 17. Partly: 7 (the LAPS trace axis and readout still in metres; the best-lap chip
purple), 8 (Uphill still three times with two numbers), 13 (AI RACE's START a green 6-key block, WATCH a green fill).

## 2. What is still wrong (ranked)
**1. AI RACE and RACE from a Test Drive end in a backed-out failure** (M, the lead live): the A1 walk (PLAN section 10). Until
then the add-on shows FAILED · SUMMARY on the key for 6 s instead of going silent.
**2. RIG's LAST RACE is still the abandoned 20:54 restart** (S): it ran 213 s, over perf.cs:1913's 180 s floor. Fix: perf's
LastRow() prefers the row whose File equals what Review.Last() picks (one definition); or Counts() also drops a Race row with
laps <= 1. rig-test: the 20:54 and 20:13 rows → LIME ROCK · YESTERDAY 20:13.
**3. The leader's lap cell is one behind his header** (S): race.js:688 shows laps completed (LAP 30 under LAP 31). Fix: the
leader's cell follows the header (lapsDone + 1 while racing, the total after the flag). Test: the cell equals the header.
**4. One corner, three numbers** (M): TIME LOST Uphill +0.412, the clean-air card +0.417, the bar +0.417, LAPS +0.414; the deck's
card key +0.624 and SHOW +0.183 (plugin.html:1924-1931 uses the clean-air card as the subject while the keys show the race
corners). Fix: drop the CLEAN AIR card (review.js:327) when its corner is already in TIME LOST; the bar's number is the TIME LOST
number; the single-lap number only on LAPS; the deck's SHOW uses the card key's number; caps everywhere on REVIEW.
**5. The black flag chip is 160 × 40 px** (S): .a-pen (v2/race.css:64) min-width 320 px, height 72 px, 40 px weight 700; while
it shows it replaces the lap counter (one alert in a fixed place); the same for REPAIR · PIT and DQ; race-page-test measures it.
**6. Seven minutes before the official race the gold button still offers a practice Test Drive** (M, decision: yes): from
T−10 the gold button reads OFFICIAL · 7 MIN and opens iRacing's Official page on that series (official register --dry finds it);
DRIVE goes grey; in a Test Drive at T−5 the OFFICIAL key reads QUIT · 4:55 and one press quits to the menu and opens the series.
home.js pick(), plugin.html, official.cs.
**7. Gold and green on the deck still mean more than one thing** (S): START a green 6-key block, WATCH a green fill, LOCK amber;
START gold (primary), WATCH and LOCK grey; MAIN's greens stay only as "starts a session"; deck-render-test counts fills.
**8. REVIEW's LAPS strip cuts chips and will not scale** (M): 8 chips at most (the selected lap, its neighbours, the best) with
◀ 1-4 / 17-40 ▶ at the ends; REFERENCE one chip VS LAP 9 58.571 cycling BEST / PREV / FIELD; pit laps say PIT.
**9. The LAPS trace in metres and the best-lap chip purple** (S): review-laps.js:396 unit 'm' → distUnit; axis ticks every
1000 ft; the best-lap chip --timing-green (purple means fastest of anyone).
**10. HOME's practice row has its own style and no time** (S): header MY DRIVES; the practice row shows the best clean lap 58.912
(56 px ink) with PRACTICE · 5 LAPS at 24 px ink-3. home.js:285-287.
**11. The deck's REVIEW screen has no result and a split title** (S): key 0 = P11 over ▲9, keys 1-3 the track as one span, key 4
the day. plugin.html:1993-1995.
**12. A tow or a retirement is silent on the race screen** (M): racelive sends towS and out for him (PlayerCarTowTime); the hero
becomes TOW 1:12 counting down, then OUT · LAP 23; fixtures race-tow-me, race-out-me.
**13. The map's numbers pile up in a pack in a single class** (M): number only him, the cars within 3 places and the leader, the
rest 10 px dots; two numbered discs closer than 36 px: the one further from him becomes a dot; map-test for timed and black.
**14. Small** (S each): the finished standings' GRID header over ▲18 → +/-; the grid relative shows QUAL times instead of dashes;
RIG shows only failures under RIG READY (not seven green dots) and the AC row's button reads CHANGE; HOME's DRIVE sub line in caps;
SOUND's NIGHT ALL LOWER → NIGHT over QUIET; MORE's AC COOLER / AC WARMER repeat MAIN's AC screen.

## 3. Ideas: A. one press to the race at T−5 (item 6); B. the REVIEW key's number equals the TIME LOST row; C. QUAL in the grid
relative; D. a tow countdown. Left out: switching to REVIEW by itself at the flag; voice for the black flag.
