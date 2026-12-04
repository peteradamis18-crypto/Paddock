# Findings, pass 8 (2026-12-04 13:10, wave 9 deployed at 11:02 and 11:06; sim off all day)

Finder: Sonnet, read-only. Evidence: live pictures taken at 13:05 (`live-home.png`, `live-races.png`, `live-review.png`, `live-rig.png`,
`live-race.png` in the lead's scratchpad `p8` folder), the logs since deploy, and live GETs on localhost:8199 at 13:07. There is no
/api/home or /api/races route; the races list is /api/rec/races. Starred (*) means not verified. Lead's verdicts are in PLAN section 15.

## 0. The three log questions
1. **Gallery lines stop at 11:11: by design.** `gallery.cs:975` logs `logged++ < 4` pictures per start. `irdash.ini:72` reads
   `gallery_at=r2-065-spa-peugeot-9x8.jpg`: 61 pictures in 2 h 02 min from 11:05 is exactly 120 s each. W9-C's "continuing after r2-003"
   at 11:05:53 works.
2. **"gain" at 11:04 and 11:08, then never: by design.** `gain.cs:52-60` re-checks at most once a minute, keeps the table in memory per
   start and logs only when it computes. Both lines came right after the two starts. Not verified (*): whether a new .ibt recomputes
   before the next restart.
3. **Deck dead 14 s is two deaths.** 11:01:57 stopped, 11:02:00 back (2 s), 11:02:01 "connected after 3 s", 11:02:04 gone again,
   11:02:18 back (14 s). It repeats from pass 7 (07:44).

W9 live checks from the logs: doctor and maps now log on change (correct). W9-A ran live at 13:07 (lead; STATUS 13:10).

## 1. Findings

**1. [bug] The iRacing app has been paused 43+ minutes and every screen says all is fine** (HOME, RIG, deck, ops).
- irdeck.log 11:02:51: "app tree: stale (clock 10:19:46 AM, 2585 s behind)". /health: `ui state ok`. HOME shows "RIG READY 7/7" and a
  live OFFICIAL · 9:13 button.
- `rigapps.cs`, `doctor.cs` and `rigpage.cs` contain no stale or paused check.
- irdeck.log 10:17-10:19 shows four `mydrive find` runs and one `mydrive start` pressing Test Drive into the frozen app, each waiting
  18-20 s. These ran before the W9-A deploy.
- **Card W10-A (proposed):** irdash reads the cached app-tree age irdeck already logs and reports `ui: paused` when it is over 30 s behind
  and the sim is off. RIG READY becomes 6/7 and names it (IRACING APP PAUSED, amber), HOME's gold button goes grey with the same words,
  and the doctor offers one fix, RESTART iRacing UI. Tests: rigapps with a fake age, home, doctor, names, session-guards.

**2. [bug] The add-on update kills the deck twice and reports success after the first return** (deck, ops).
- `addon.cs` says "back" at 11:02:01, then the app dies at 11:02:04 and stays down 14 s with no face and no top-screen word.
- **Card W10-B:** wait for the app to stay up before saying done, holding the deck lock meanwhile; show a word on the top screen; log the
  second exit as part of the update; find out why it exits (it had run 0 min; likely a profile reload). Tests: addon with a fake process
  that exits twice (the AfterOldAside hook exists), deckwatch.

**3. [rough edge] HOME says the countdown twice and leaves about 40% black** (HOME, RIG, REVIEW).
- live-home.png shows "GREEN FLAG IN 9:13" and "OFFICIAL · 9:13" side by side. Both columns end near y 520-530 of 1080.
- RIG is empty below y 660; REVIEW is empty below y 720 on the right.
- **Card (taste call):** the right column grows to 5 drives at rest and the countdown appears once. Tests: home layout shots, design-lint.

**4. [rough edge] The PB · OPT · FIND line is silently absent for the race he is about to drive** (HOME).
- /mydrive has `gain` only for the Porsche 911 Cup (pb 128.346, gap 0.848) and no `gainPick`. The pick is GR86 at Road America with
  `all[0].n = 1`, so `home.js:521` draws nothing and he cannot tell "no data" from "broken".
- **Card:** in `gainLine`, when the pick has no row, draw a line from `mydrive.all`. Tests: home with and without a row.

**5. [rough edge] The REVIEW gap chart lacks a lap-1 number and an end label** (REVIEW).
- `race.gaps` runs 5.578 to 12.653 and `positions` is `[12,11,10,...]`, but the chart shows the P20-to-P12 jump as the biggest feature
  with no number. The right axis reads 0 / 6.3 / 12.7 with no unit. `pits` is empty, so the existing pit tick (`review.js:389-390`) can't
  be seen.
- The third TIME LOST row, ESSES +0.011, is noise and is not on the map.
- **Card:** a "LAP 1 · P20 > P12" label, a "+12.653 S" end label, and rows under 0.020 greyed or dropped. Tests: review-card with a start
  field and a fake pit lap.

**6. [rough edge] TIME LOST rows carry no "10 OF 10 LAPS"** (REVIEW). `race.corners[]` has n, label, lost and clip only, while the cards
carry `hit` and `of` (`review.js:97`). **Card:** add `hit` and `of` in review.cs AppendRace. Tests: review-main, review-card.

**7. [rough edge] RIG READY 7/7 never names the seven** (RIG, HOME).
- /health has them (`ui deck cc overlays simhub wheel bk`). **Card:** one row of seven small words with a dot each, under the title.
- "Windows DEFAULT" on the mic row is still mixed case (pass 7 item 9, never carded). Tests: rig, copy-lint.

**8. [rough edge] The gallery log hides a stall; "ac auto" is still one line an hour** (ops). **Card:** one gallery line an hour with the
change count, and "ac auto" on change plus one a day (08:45, 09:45, 10:45, 12:07 today).

**9. [rough edge] The USER-GUIDE START cell is 315 words and guide-lint has no cap** (guide). `docs/USER-GUIDE.md:81` is 315 words (the
lead's figure was 311). `tests/guide-lint-test.ps1` has no word or length rule. **Card:** a cap of 120 words a cell, then split the START
cell into a short row plus a list.

**10. [rough edge] live-race.png is HOME, so the race screen has no fresh picture** (finder tooling). `shell.js:290` forces the race page
with `?race` and the shot did not pass it. **Card:** `tests\live-shots.ps1` also shoots `/?race`, only when sim is off.

## 2. Candidate list
- **Unify `aiAgain` with `/mydrive` again: worth it, small.** `mydrive.cs:597-662` has `AgainJson` and the deck already reads it
  (`plugin.html:972-977`), while `home.js:115-121` keeps a second copy that can drift.
- **AI RACE title line on the key: drop.** The key already reads AGAIN over the track (`plugin.html:977`).
- **Gap to the car ahead by lap: not yet.** The review cache has the leader gap only, and the ahead gap needs `field.cs` joined per lap (*).
- **First-lap marker: worth it** (finding 5). **Pit rejoin line: not yet**, no pit race to test it.
- **Deck dead 14-16 s: worth it** (finding 2).
- **Guide START cell: worth it** (finding 9). guide-lint has no cap.
- **Tests on the live hook: drop.** No hook runs appear in the logs since 11:01.
- **Review cache signature "r4": nothing wrong.** `review.cs:175` builds `file|len|r<LapRules.Version>|v<Review.Version>`, so `r4` is the
  lap-rules version and `v3` is the layout. Add one comment line, no card.

## 3. Ripped from the best tools (one per page)
- **HOME: Garage 61's "your best here" on the next-session card.** It needs finding 4.
- **RACES: the iRacing results page's per-row pace and RaceLab's pace vs field.** `race.pace` (mine 59.420, field 59.394) exists in the
  review cache. The card shows PB only, so add "+0.026". The races list would need a join (*).
- **REVIEW: Garage 61 and VRS "how often" per corner.** That is finding 6, and the data exists.
- **RIG: SimHub's frame-time trend.** RIG shows 114 and 79 fps for the last race only, so add "vs LAST 5 RACES" from the black box (*).
- **Race screen: irdashies' relative and Kapps' stint table.** Not judged, since there is no picture (finding 10).
- **Deck and phone:** nothing new this pass.

## 4. Wave 10 shortlist (finder's order)
1. W10-A. A paused iRacing app is visible and fixable by one press (1).
2. W10-B. The add-on update stops killing the deck twice and shows a top-screen word (2).
3. W10-C. Numbers that exist but are not drawn: the pick's line, lap-1 and end gap labels, "10 OF 10" (4, 5, 6).
4. W10-D. RIG names its seven apps; HOME shows five drives and the countdown once (3, 7), taste call.
5. W10-E. One source for AGAIN and a guide-lint cap (9).
6. W10-F. Quiet logs and a live shot of the race page (8, 10).
