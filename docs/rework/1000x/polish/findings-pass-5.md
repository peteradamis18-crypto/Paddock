# Findings, pass 5 (2026-12-04 03:15, everything deployed through wave 6)

Evidence: scratchpad p5/*.png (live 03:04), top-030555.png, pv-<case>.png (03:05); deck tests 32/0 76/0 65/0 44/0 + shots/rework;
/health /perf /api/addon; irdeck.log 5741-5910, irdash.log 4666-5205 (12-03 19:30-21:20). S = under an hour, M = an evening.

## 1. Did pass 4 land?
1 partly: FAILED · SUMMARY on START (airace 6b ok); the A1 walk itself was running at 03:07 (uilist in irdeck.log).
2 partly: RIG says LIME ROCK · YESTERDAY 20:13; the phone's LAST SESSION and the Doctor (20:58:43) still name the 20:54 restart.
3 yes (LAP 31 under LAP 31).  5 yes (BLACK · PIT 320 px in the lap counter's place).  9 yes (ft, green best chip).
4 partly: page one number (+0.412, clean-air card gone); REVIEW title still mixed case (Lime Rock Park, Toyota GR86); the
  test's own picture deck-review-race.png draws SHOW TURN 1 +0.221 under TURN 1 · +0.624 while its check reads +0.624.
6 partly: HOME's hero said 10 MIN at 03:05 while the gold button still said DRIVE PRACTICE (flips at 600 s, the hero rounds);
  the deck draws OFFICIAL over 7:20 where HOME says OFFICIAL · 7 MIN: two forms of one countdown.
7 partly: AI RACE gold START, WATCH and LOCK grey; FRIENDS, MY DRIVE, OVERLAYS, REPLAY untouched (section 2, item 4).
8 yes (◀ 1-8, eight chips, one REFERENCE chip); incident laps are bare text, not chips, and lose their times.
10 yes.  11 partly: P4 over ▲3 and the day landed; the track still breaks ROAD | ATLANTA over two keys with a blank third.
12 partly: TOW 1:10 and OUT · LAP 23 landed; the chip beside him says DC, and OUT already means the green out-lap chip.
13 partly: numbers thin out in a race; when he is out (out-me) all 18 cars are numbered again.
14 yes for +/-, CHANGE, failures only, caps, NIGHT/QUIET, MORE; the grid relative's own row is "– –" (his QUAL missing).

## 2. What is still wrong (ranked by what Peter feels first)
**1. Neither race last night was started by Paddock** (M, lead live): no airace, mydrive or go before the sim starts at 20:04:34
and 20:33:53; the Stream Deck was dead until the watchdog restarted it at 20:04:16. Peter went in by iRacing's own screens.
Cause: A1 (RACE/START from the menu or a Test Drive backs out) and a deck that died unseen. Fix: finish A1, then one live
journey HOME → AI RACE START → car; the watchdog logs the deck's exit and the top screen says DECK RESTARTING.
**2. RESTART is silent for 3.6 s, longer when rolling** (S): 20:40:56 twelve repeat presses in 6 s and a RACE press while it
waited for the car; 4 of 9 restarts got a DRIVE press 1-2 s after "Session restarted". irdeck.cs:1368 says Restarting only
after the Prev click; 1385 says Session restarted 3 s before he is in. Fix: Say Restarting as the first line of
CmdRestartRaceBody (1338), "RESTART · CAR STOPPING" while waiting, and "Getting in" in place of "Session restarted".
**3. SKIP's second Next lands in the race and ends the weekend** (S): 20:36:53 confirm, race arrived 20:37:03, second Next
20:37:04, back to Lone Qualify 20:37:14; Peter pressed SKIP again (+30 s). deckrules.cs:13 SecondNextMs 10000 equals
iRacing's own 10 s switch. Fix: 15 s, and re-read SessionNum from telemetry right before the second click.
**4. Four deck screens break the colour rules the guide states** (S): MY DRIVE (plugin.html:952-956) DRIVE green, GET OUT
grey, ★ SAVE and RESET CAR amber, no gold; FRIENDS (447-468) GET OUT grey, DONE and DRIVE green, RESET CAR amber;
OVERLAYS (672-682) SAVE AS and ALL OFF amber, EDIT green; REPLAY (1119-1169) LIVE, PLAY, SAVED green, no gold. MAIN's GET
OUT is red: one key, two colours. Fix: DRIVE / NEXT DRIVER / PLAY gold, GET OUT red, SAVE and ALL OFF grey, selected = ink.
**5. Fresh race clips are deleted half an hour later** (M): 20:58:41 removed rec-...-l1, l2, l5 of the 20:13 race ("old,
not a keeper"); vault: "keepers alone are over the budget" 125 times on 12-03, "47 removed" three runs in a row (20:58,
21:00, 21:10: nothing actually goes). Cause: vault_gb 60 GB under the keepers; disk has 226 GB free. Fix: the budget counts
only what may go, nothing under 7 days old is trimmed, and a run that frees nothing logs once.
**6. The top screen sat on REVIEW six hours after the race** (S): top-030555.png at 03:05 with his official race in 10 min;
HOME's countdown and OFFICIAL button were not in sight. shell.js has no idle return. Fix: back to HOME after 30 min with
no press and at once at T−10 (not while driving or a guest is on).
**7. The phone is off the design system and on the wrong race** (M): rounded cards, mixed case (Personal best, Optimal,
Paired phones, Yesterday, 20:54), 14 px grey times, COSWORTH DEEP DIVE; LAST SESSION and LAPS open the 20:54 restart with
Laps 0 (app.js:330 counts unclean laps). Fix: design.css tokens and caps; last = Review.Last(); times 24 px ink.
**8. The sector strip has two meanings in one slot** (S): under S1/S2 a delta (−0.087), under S3/S4 a plain time (38.340)
beside "–". pv-green, pv-timed. Fix: unrun sectors show the reference time grey in the number slot, nothing beneath.
**9. OUT means two things** (S): the strip chip OUT (green) is the out-lap (PLAN 1.7); out-me's hero says OUT · LAP 23 with
DC on his row and the relative shrinks to one row. Fix: hero RETIRED · LAP 23, chip DC only for a real disconnect,
relative and map numbering unchanged (item 13 rule).
**10. The deck's REVIEW SHOW number** (S): see 1.4; draw the SHOW span from the same region text the test reads, and make
the picture part of the check (the region and the pixels can disagree).
**11. Timed race header says 14 LAPS twice** (S): LAP 12 · 22 MIN · 14 LAPS and LAPS 18.2 / 14 (pv-timed); PLAN 1.5 asks
LAP 12 · 22:10 · ~14 TO GO. race.js:251. Fix: clock m:ss and ~14 TO GO; the fuel pair keeps / 14.
**12. Small** (S each): MORE is a page for THANKS and LOCK (28 blank keys); MAIN (7,2) blank; LAPS axis "ft" on 15 ticks
(once, every 1000 ft); the grid relative's own QUAL; the recorder logs sound at twice the run (recaudio.cs:184 counts both
channels: 886.7 s in 443.8 s); HOME hero and button flip at different seconds (home.js:88-93).

## 3. Journeys from the logs (2026-12-03 evening)
- 20:04 start: deck dead (watchdog 20:04:16); sim up 20:04:34 with no Paddock start; 44.6 s to session, 23.8 s to the car.
- Lime Rock AI weekend 20:05-20:32: practice 5 laps (PB 58.789), qualify 30 s, race P20 → P11 8x; one press (SPOTTER 20:05).
- 20:33:53 Virginia AI weekend, again no Paddock start; 124.1 s from session to car.
- SKIP 20:36:49: 14.5 s and a bounce back to qualify; second SKIP 20:37:19: race at 20:37:47. Cost 58 s and a second press.
- RESTART x9 20:38-20:54 (P12 of 12 each time, 0 clean laps): 6.2-7.7 s press to restarted, +3 s to the car, 3.6 s blank
  first; 4 wasted DRIVE presses; 12 ignored repeats at 20:40:56. Nine recorder sessions and 14 incident clips for one race.
- GET OUT 20:58:12, out in 1.8 s; no REVIEW, QUIT or SHUT DOWN press; the Doctor then named the 20:54 restart.
- Noise: AC auto 598 of 2217 irdash lines (27 %, every 2 min, 3.6-4.7 s wall); taskbar window lines 200; vault 125;
  gpsmap at every start 36; irdeck.log is 67 % "> state" from agents.

## 4. Ideas (kept A-E; left out at the end)
A. RESTART that ends the doubt: RESTARTING at once, GETTING IN until he is in (item 2): saves the press seen 4 times.
B. HOME by itself after 30 min idle and at T−10 (item 6): no look, no press, the countdown is where his eyes are.
C. THANKS on MAIN's blank key, LOCK on the QUIT page, MORE gone: one press less for THANKS.
D. RACE replaces SKIP in an AI weekend (one key does qualify → race → car); SKIP stays for practice only.
E. After a quit, HOME's gold AGAIN · VIRGINIA relaunches that AI weekend (he relaunched by hand at 20:33).
Left out: a restart counter (decoration); auto-restart after a lap-1 incident (his call); a phone rebuild beyond item 7.
USER-GUIDE, 10 claims: right: START gold, FAILED · SUMMARY, QUAL on the grid, P11 over ▲9, LOCK on MORE, RIG's LAST RACE.
Wrong: line 6 (colours: item 4); lines 7 and 29 (RESTART: item 2); line 42 (SKIP: item 3); line 16 (OFFICIAL from T−10).