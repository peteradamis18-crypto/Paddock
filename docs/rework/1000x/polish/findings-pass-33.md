# Findings pass 33 (2026-12-05 04:12, PC clock): a review of W37-A, W36-A and W30-C part 2

Reviewer: Sonnet, read-only. Nothing writes iRacing's files or touches Windows settings; the only action on the PC is the pit commands through irdash, as before.

1. **W30-C part 2 racelive.cs DeckPit vs irdeck.cs CmdPitToggle: the TIRES key lies when one to three tyres are picked.** The summary says tires when any of the four bits (0x0F) is set; the exe turns tyres off only when all four are set, else sets all four. Peter picks the fronts, the key lights ON, he presses expecting OFF, the key flips OFF for up to 3 s then returns ON (now all four). Fix: DeckPit's tires means all four ((sv & 0x0F) == 0x0F), matching the exe. XS. a DeckPit table over 0x01, 0x03, 0x0F.
2. **W36-A phone/app.js:254 show(): a tab tap can leave the debrief on a skeleton for good** (show() clears dbTimer but leaves db = {loading:true}; coming back to LAPS draws the skeleton until Back). Fix: when leaving, db = null unless it has data; or renderLaps calls loadDebrief when loading with no timer. XS.
3. **W36-A phone.cs:119 ClockSane: the re-baseline lets a real clock jump through** (the second Prune trusts the new clock; a year's forward jump forgets every phone within a minute; the old latch did protect). Fix: a hold, not a latch: after a re-baseline skip for 24 h of monotonic time (a sleep costs a day's delay); route the time through the Now seam so tests reach it. XS. 400 days forward: three Prunes forget nothing.
4. **W37-A library.cs StartScan: a thread-start failure leaves pending true for good** (lists stay light, thumbnails never queue); the second-start guard is not atomic between two lock blocks. Fix: scanThread set inside the first lock; t.Start() in a try that resets pending. XS.
5. **W37-A: the --test server skips the scan**, so the tests cannot see the page re-read, the thumbnail gating or Jobs.Free through the real route. A live check that /api/library before and after the scan differs only in names and the races stamp moves. S, later.
6. **W37-A gallery.cs (start) mark covers only 60 s**; the scan's CPU can fall in minutes two to five as a normal line (in the jobs bucket). Fix: lines while ScanDone is false carry "(scan)". XS.
7. **W36-A lapStrip titles**: a one-lap bucket says "L901-901"; an all-missing bucket titles its first lap only. XS.

Clean: W37-A's empty-request close (kept connections pass NextRequest; the phone's first line arrives in milliseconds), the scan thread (BelowNormal, one, resumes after a session, the cache key includes ScanCount, the races stamp bumps at the end so the page and deck re-read), Tidy and PurgeBlips on the light path; W36-A's timers set from one place; W30-C part 2's 1.5 s floor, the 3 s hold against the stale summary, the restore on a failed press, phoneOnly in build-deck and keys.map, the lastRace signin fix (a shared race never reads SIGN IN), ytsignin refused in a session, the dim face from openerSpec.

## Lead's rulings
- W39-A (racelive.cs, library.cs, gallery.cs; Sonnet, S): items 1, 4, 6. W39-B (phone.cs, phone/app.js; Sonnet, XS): items 2, 3, 7. Item 5 later.
