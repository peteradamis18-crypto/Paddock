# Findings pass 34 (2026-12-05 05:09, PC clock): a review of waves 38 to 41

Reviewer: Sonnet, read-only. No high-severity problem; nothing writes iRacing's files or touches Windows settings.

1. **W40-A ARCHITECTURE.md, the phone server paragraph: "trusts the clock again" after one skip** is W36-A's rule; W39-B (merged after the doc was written) holds the forget off for 24 h of awake time. Fixed by the lead at 05:09.
2. **W39-B phone.cs ClockSane: a PC that sleeps over an hour every night re-baselines every morning and sets a fresh 24 h hold**; awake under 24 h a day, the 90-day forget never runs (a missed forget, nothing wrongly forgotten; Peter's rig is always on). Fix: do not extend holdUntil while a hold is running. XS.
3. **W38-B rig.js fitNow: an unrelated overflow of the row (the word, the chip or the button alone) hides the SAY line for that draw** even though no shorter text would help. Fix: when even the shortest form fails the row test but the span itself fits, keep the shortest form. XS.
4. **W38-B rig.js fitSay: the fitWait latch stays set if document.fonts.ready never settles** (only the after-fonts re-measure is lost; later draws still fit). Fix: reset fitWait on a short timeout too. XS.
5. **W39-A library.cs ScanLoop with the (scan) mark: while a session is on the scan waits in Jobs.Free, so every cost line of the session is marked (scan)** and thumbnails do not queue (by design, but the mark no longer separates a working minute from a waiting one; the line is written only with perf_cost=1). Fix: mark (scan) only while the thread is working. XS.
6. **W41-A phone-layout.js __reset masks the app's own state cleanup between pages** (mitigated by the leave-and-return check through the real show() and renderLaps); -Reverse is off by default and only one baseline run is evidenced in the diff. Fix: the nightly runs -Reverse on alternate nights. XS.

Clean: DeckPit's rules against CmdPitToggle (tires all four, fast repair 0x40, fuel any-bit); StartScan's lock and failure path; (start) over (scan); fitSay's one-pass loop (no oscillation on resize, the hidden span empty, no document.fonts handled, cleanup on unmount); show()'s db drop and the single retry; the ClockSane seams off in live code; W41-A tests only; ARCHITECTURE against voice.cs, phone.cs, rigstate.cs, review.cs (Version 8) and doctor.cs (22 items).

## Lead's rulings
- Item 1 fixed in this commit. Items 2 to 6 -> W42-A (phone.cs, rig.js, library.cs or gallery.cs, run-all's nightly; Sonnet, S).
