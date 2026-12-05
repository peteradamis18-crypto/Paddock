# Findings pass 32 (2026-12-05 03:52, PC clock): a review of wave 35 and the lead's two test fixes

Reviewer: Sonnet, read-only. Nothing acts on the PC, writes iRacing's files or touches Windows settings.

1. **W35-C plugin.html:1787 raceState: a signed-out Peter loses the SHARE LAST RACE key.** The SIGN IN override makes the kind signin even when the state kind is none, and lastRace() (:1863) offers the key only for none and failed; every race card also gets the amber signin dot. Fix: offer the key for signin too (it opens the sign-in) or override only when the state kind is signin. XS. -> sent to W30-C part 2 (in plugin.html now).
2. **W35-B phone.cs:121 ClockSane: an hour or more of PC sleep may switch the 90-day forget off until irdash restarts** (if Stopwatch does not count suspend; unverified). Fix: re-baseline instead of latching (return false once, then reset wallAtStart and the stopwatch). XS.
3. **W35-B phone/app.js lapStrip: bars clip past about 340 laps** (gap 0, min-width 1 px, overflow hidden on 343 px); 200 laps fit. Fix: bucket laps over 300 (a bar per N laps, the best position). XS.
4. **W35-B phone/app.js loadDebrief retry: the 5 s timer is not cleared on page change** (one extra fetch; a 401 inside goes to needPair). Fix: store the timer id and clear it where db is reset. XS.
5. W35-C FailWord: every Halt string that sets a word matches exactly one word; two deliberately get none; a table test over every Halt literal would catch drift (low).
6. W35-A AccessAllows: acceptable; the catch hides only a folder where reading permissions is denied but writing allowed (the intent); Claims and DenyOnlySid compile on csc 4.x; Groups null-guarded; a deny-only user SID is not removed (rare).

Clean: PhoneMayWhileSession's table and the replay flag; UtcOf's bounds; the 401 handler; signedMemo ThreadStatic and reset in finally; LeadYoungRetryMs; ytsignin in GuardedDo (refused in a session); the phone-test helper's ErrorDetails-then-stream; the timefmt allowlist still matches with its stale check.

## Lead's rulings
- Item 1 -> W30-C part 2 (sent 03:50). Items 2, 3, 4 -> W36-A (phone.cs, phone/app.js; Sonnet, XS). Items 5 and 6 noted, no card.
