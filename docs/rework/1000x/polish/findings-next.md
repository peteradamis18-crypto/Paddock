# The next wave: issues the merged work left, and ideas worth building (2026-12-03, after R5)

Read-only pass over main at 7de5711 (R4 H2 V2 W2 G2 D3 J1 R5 merged). Two lists, each ranked by what Peter would feel most.
Sizes: S under an hour for a builder, M an evening, L more. "Evidence" is file:line on main or the research rule it follows.
(Written by the finder agent; saved by the lead because the agent could not write files.)

## 1. Issues

**I1. What runs live does not match main: three pages already call an irdash that is not deployed.** (S, lead)
- `dash/irdash.exe` is dated 2026-12-02 23:35. irdash serves `dash/www` straight from the repo, so H2, W2 and R5 went live on the
  next reload. HOME's DRIVE asks `/mydrive/pick`, which the running irdash does not have (FAILED · RETRY). Every REVIEW card reads
  NO SINGLE CAUSE (`review.js:59-60` needs `phase/value/unit` from the new `review.cs`, cache v2). R5's `sectors.prev` is missing.
- `irdeck.exe` is dated 19:48, before J1 and D3. Add-on 1.10.0 and build-deck have not run.
- Fix: the deploy batch the moment the sim is off. Rule: a www change that needs a new irdash field either detects the field and
  degrades to the old look, or merges with the deploy, never before it.

**I2. A black flag or a meatball shows for 2 seconds and is then gone from every screen he reads.** (S-M)
- `race.js:217-223` flashes the strip for `FLASH_MS = 2000` only; iRacing's own on-screen flag is off. `CarIdxSessionFlags` is
  still not read (audit item 19). A missed drive-through ends in a DQ.
- Fix: while his SessionFlags carry black, repair (meatball) or DQ, keep a filled chip in the strip's fixed alert slot (where
  LIMITER sits): `BLACK · PIT` red, `REPAIR · PIT` orange, `DQ` red; clears only when iRacing clears the flag.
- Files: `race.js`, `race.css`, `lib/flags.js`. Test: race-page fixtures with the flag set and cleared.

**I3. The race screen has no start or finish: no grid, no formation, no final lap, no finished state.** (M)
- Neither the race set nor the race part sends `SessionState`. broadcast.md section 2 asks for `GRID` / `FORMATION` (no gaps, no
  timing colours), `FINAL LAP` held for the whole last lap (today the white flag says "Last lap" for 2 s), `FINISHED P4 ▲3` after
  the flag with the delta panel showing GAP TO WINNER, the standings frozen and the grid delta in INT. The lap counter is not
  capped (`race.js:206`): the cool-down lap can read `LAP 11/10`.
- Fix: irdash adds `phase` (grid / formation / green / final / finished) to the race part; the page draws one word per phase,
  caps the lap, and after the flag freezes the board and swaps zone D to the finish line (`Fmt.result`).
- Files: `dash/src/racelive.cs` or `statebuilder.cs`, `race.js`, `race.css`, fixtures (one per phase).

**I4. The ▲/▼ marks fire in bulk, and their green is also the "own best" green.** (S)
- `race.js:469-476` marks every class-position change: the start reshuffle and every pit cycle mark 10 or more rows. `--gain` is
  the same hex as `--timing-green`.
- Fix: no marks until the leader has finished lap 1; none on a car that moved only because the car ahead pitted, or because it
  pitted itself; marks only within ±3 places of him; the arrow in the ink or its own weight.

**I5. Every restart tells him to press HOME.** (S)
- `shell.js:33` 'Paddock is not running. Press HOME on the deck.' shows the moment the stream drops, including every deploy and
  watchdog restart. The deck says `DASH OFFLINE` (`plugin.html:286`) and greys every opener.
- Fix: for the first 30 s `RESTARTING` in amber with nothing to press (irdash can say "restarting" before a planned exit); after
  30 s `OFFLINE · PRESS HOME`; the deck says PADDOCK, not DASH, and the same RESTARTING word.

**I6. The tow line still hides refusals, and the banners are sentences.** (S)
- `shell.js:379-385` keeps the order offline > kids > tow > key: "Reset car · waiting for the car to stop" covers a red refusal
  for its whole 8 s. `shell.js:34-35` (TOW_TEXT, KIDS_TEXT) and `races.js:17` (OWN_LINE) are sentences.
- Fix: the newest key line shows over the tow line for its 8 s; labels `RESET CAR · WAIT`, `KIDS · LOCKED · KIDS THEN HOME`,
  `OFFLINE · OLD DATA`.

**I7. What the night check finds never reaches him.** (S)
- The result shows only on RIG (`rig.js:296-301`); HOME's RIG line and the RIG key's dot are the doctor's. A `1 FOUND` at 03:00
  sits unseen.
- Fix: an unfixed night finding counts as a fault on HOME's RIG line (its name and FIX IT) and turns the RIG key's dot red until
  a fix or the next clean night.

**I8. REVIEW and RIG's fix still need the mouse.** (M)
- `deck/layout.json` lists no `review` screen; the guide still promises "the deck's REVIEW arrows"; `plugin.html:1357` (Rig.open)
  only navigates, and FIX / FIX IT are top-screen buttons.
- Fix: a REVIEW deck screen (cards 1-3 with their time on the key, SHOW, WATCH, PREV/NEXT corner, EXIT); a RIG press while the
  dot is amber or red also runs the fix.

**I9. The RACES deck screen still needs a hint key to explain itself.** (M)
- `plugin.html:1666` draws `PICTURE OPENS · NAME TICKS`: two keys per race, two jobs. No SHARE LAST RACE key.
- Fix: one key per race opens it, ticking only after SELECT, and right after a race the first key is SHARE LAST RACE.

**I10. The pit keys still look the same on and off, and the fuel save number is computed but never drawn.** (M)
- Card P1 still queued. `fuel.cs:60` sends `save` (litres a lap to save) but `race.js:258-275` never reads it.
- Fix: P1 as carded; in the strip the save state reads `SAVE 0.12` in place of the laps figure.

**I11. The phone app was untouched tonight and breaks most of the standard.** (M)
- Own palette (`app.css:5-7`, a second gold), gold gradients (`app.css:99,107`), 32 font sizes under 16 px, hand-made time formats
  (`app.js:854`), gap to winner at 1 dp with " s" (`app.js:614`), corner losses at 2 dp (`app.js:640`), sentences (`app.js:551`),
  key names that differ from the deck (`app.js:19-49`), a Tires key after Peter had tyres removed.
- Fix: design.css tokens (own size scale), `Fmt` for every number, the glossary for every key word; phone-only keys shrink.

**I12. Friends mode: sentences, " s" units, and guest laps that live in the browser.** (M)
- `guest.js:65,71,78,34` sentences; " s" after a time; laps posted from the frame (`guest.js:133`, audit item 18).
- Fix: labels (`AIDS ON`, `NO AIDS`, `SPOTTER · NAME`, `−0.412`); irdash records guest laps from its own lap feed.

**I13. The copy lint does not cover the screens with the most words.** (S)
- copy-lint covers the race screen, RIG, REVIEW and HOME; not RACES, the shell's banners, Friends or the phone. No guide-lint.
- Fix: add those four to mode 2; a guide-lint: every bold key name in USER-GUIDE exists in `layout.json` or `plugin.html`.

**I14. Targets under the seat floor and too many stops on RIG.** (S)
- `.btn` min-height 64 px against the 72 px floor; `races.css:122` is 56 px; RIG has 13 tab stops against 7.
- Fix: `.btn` 72 px, delete the 56 px override, move the AC rows to a sub-screen; design-lint checks the floor.

**I15. "Chip" means three different looks, and some tokens are the same colour under two names.** (S)
- Race screen: black word on a colour block; RACES: dot and text (`races.css:152`); REVIEW laps: a 72 px button
  (`review-laps.css:18`). RACES' PB is a green fill while on the race screen PB is a word. `--purple`/`--timing-purple`,
  `--amber`/`--chip-pit` are one colour each; three reds (`--loss`, `--danger`, `--chip-dc`).
- Fix: status = the race chip everywhere; rename REVIEW's lap buttons; alias the duplicates; design-lint refuses the old names.

**I16. The strip still has two mini-sentences.** (S)
- `FUEL 22.5 L · 8.1 / 21 LAPS` (overlays.md slop item 10); `No data 3s` (`race.js:244`) mixed case.
- Fix: `FUEL 22.5` `LAPS 8.1 / 21` as label/value pairs; `NO DATA 3 S`.

**I17. The tests miss the states Peter will meet next.** (M)
- No fixture for grid/formation, lap 1, white flag, chequered/cool-down, black flag, a 3-car field, a 60-car 4-class field. No
  test runs a page against the previous irdash (would have caught I1).
- Fix: the seven fixtures with pictures; a contract test serving each page the last deployed irdash's answers (recorded once).

Smaller: `review.js:34` (`secs`) and `review-progress.js:49` format by hand (use `Fmt.gap`); v2 frames hold 37 `toFixed` calls
(`workbench.js` 20, `rawdata.js` 9); `design.css` `.empty` says "one sentence, one action"; USER-GUIDE line 145 says "change it
on the AC screen".

## 2. Ideas (filtered: faster, or one press or thought saved, nothing to configure)

**N1. Gap trend on the cars he is fighting.** (S-M) On the relative rows ahead and behind, the change in gap per lap `−0.21/L` and
the laps to catch `CATCH 4 L`, counted at each line crossing (RaceLab and Kapps show a trend). Answers "push or defend" without
remembering last lap's number. Files: `racelive.cs` (per-lap gap history for the ±1 cars), `race.js`.

**N2. Pit call as one number.** (S) `PIT LAP 14` / `NO STOP` / `+1 STOP` in the strip, from `Fuel.Window` and `WindowStops`
(`fuel.cs:109-134` already computes them), plus `SAVE 0.12` when a save gets him home. Files: `fuel.cs`, `race.js`.

**N3. Start readiness.** (S) On the grid and in the parade the strip says `GREEN 0:42` from SessionTimeRemain, then `FORMATION`.
Needs I3's `phase`.

**N4. Finish card, automatic.** (S after I3) At the flag zone D becomes `FINISHED P4 ▲3 · BEST 1:37.412 PB · iR +18`, standings
frozen with the grid delta. (A spoken verdict was judged and dropped: CrewChief owns the voice.)

**N5. TO BEAT in practice and qualifying.** (S) Outside races the delta panel's right side shows the lap of the car one place
ahead `TO BEAT 1:37.204` and the live delta to it on the bar.

**N6. His best lap as a ghost dot on the map, outside races.** (M) One hollow gold dot where his session best (or PB) would be at
this moment of the lap, from the per-car 10 m profiles. Practice and qualifying only.

**N7. Last five laps in a row.** (S) Replace the grey running clock in zone D with his last five laps as deltas to his best
`+0.412 +0.208 −0.031 +0.390 +0.611` in the timing colours.

**N8. DRIVE turns gold with a countdown before his race.** (S) Within 60 min of a race drivepick picks, the deck's DRIVE key
shows `RACE 14:00` on a gold fill, counting down; a press practises that car there. Nothing starts by itself.

**N9. Where it went, one line per lap.** (M-L) For 5 s after the line, the sector row shows the one sector that cost most against
his best (`S2 +0.312`), the others dim.

**N10. A weekly "better" line on HOME.** (S) `THIS WEEK · 6 RACES · ▲2.1 AVG · 3 PB` from career and progress data.

**N11. Last-stop chip in the standings.** (S) After a car's stop, `L12` beside its chip until the end (overlays.md rule 7). Long
races only.

**Judged and left out:** incident replays cut by themselves (highlights.cs does it); live iRating projection (decoration while
driving); a spoken post-race verdict (a second voice over CrewChief); starting the next practice by itself (acts on the PC);
tyre trends (removed by Peter); a corner-name lap card (no corner names on the race screen).

## Log findings (findings-logs.md, same pass)
RESTART needed a second or third press 5 times in 19 (irdeck clicks before the sim's button is lit, `src/irdeck.cs` ~1337-1360);
Paddock's CPU climbs with drive length (25 % in the long race, fps 115 against about 124; cause unproven); the vault prune
removes the same 46 items after every session and logs 277 lines (vault 66 GB against `vault_gb` 60); 23 of 38 recorded sessions
were blips (53-72 s, no lap) each joined in full first; the AC Python ran 2,533 times at 4 s each, through the night; the nightly
check never checks the recorder or the deck start page; menu-to-car waits 40-45 s (once 124 s); a false Rig Doctor alarm when the
sim had just closed.
