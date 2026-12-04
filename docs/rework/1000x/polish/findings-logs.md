# Log findings (finder: logs), 2026-12-03

What the logs hold: `dash/irdash.log` runs 2026-11-30 03:00 to 2026-12-03 20:34 (4,895 lines, 3.7 days; there is no
`irdash.log.1`, so nothing older exists). `irdeck.log` runs 2026-11-15 to 2026-12-03; only the lines from 2026-11-26 on are
the last 7 days (470 lines; about 40 % of those are test or pretend presses from 2026-11-29 15:00, not Peter).
`irdeck.log.1` (1 MB) is a one-day dump from 2026-11-14/15 of iRacing UI element lists; nothing in it is recent.
Read-only pass: no code changed, nothing run.

## Ranked: what annoys or slows Peter most first

### 1. RESTART RACE needs a second or third click in 7 of 19 presses
- Count: 19 presses, 7 "never asked to confirm" retries, 5 presses that needed a retry (two needed 3 clicks). Span 2026-11-30 20:39 to 2026-12-02 22:50.
- Quote: `2026-12-02 22:50:37.193  restartrace: the sim never asked to confirm - the click did not land - clicking Prev again (2 of 3)`
- Cost: a clean restart takes 7 to 9 s (18:52:56 to 18:53:04); the retried ones 11 to 20 s (22:50:26 to 22:50:46, with the car still rolling). Peter sits there with no feedback beyond "Restarting".
- Cause: `src/irdeck.cs` restartrace, around lines 1337 to 1360 (`ClickPrevNext(-1,"restartrace")` then `ConfirmDialogs(restarted, 4000, ...)`). 20 of 25 clicks log `bar found by its fixed place: no coloured button showing` (written at `src/irdeck.cs:1267`), so the click lands on a bar that is not live yet, in the first seconds after the car stops.
- Fix: before the first click, wait until the Prev button is coloured (or the bar has been stable for 1 s) and give the confirm 6 s, not 4 s, before re-clicking.

### 2. Stream Deck was dead 18 s before a session, cause unknown
- Count: 1. 2026-12-03 20:04:16.
- Quote: `2026-12-03 20:04:16  watchdog: Stream Deck was not running: restarted it` (the sim started at 20:04:34).
- Cause: the watchdog (`dash/src/irdash.cs:1570-1582`, `Note("Stream Deck was not running: restarted it")`) restarts it after 10 s gone, but records nothing about why it died. The "restarted during a session" warning only fires when `RigState.SessionOn`, which was false here, so nothing marks it as pre-session.
- Why it matters: his only controls were off for about 10 to 20 s right at start-up, and we cannot tell a crash from the nightly restart or an update.
- Fix: when the watchdog restarts it, log the last StreamDeck exit (Application event log entry, or "gone for N s") on the same line.

### 3. A session's video join was killed by the next session starting, retried 16 min later
- Count: 1 (2026-12-02 22:48:33), plus the same yield mechanism is why jobs "wait" up to 1,643 s.
- Quote: `recorder: could not write the session video of 20261203-034335-virginia-international-raceway (stopped: a session started) - keeping segments for retry`
- Result: it finally wrote 23:04:15 (waited 806.8 s) with sound, so no loss; but its highlights and thumbnail came 16 min late, and YouTube share for that race could not be pressed before then.
- Cause: `dash/src/recorder.cs:1209` (`Jobs.ShouldYield` kills ffmpeg when a session starts; the join had been queued since 22:46:15, 2 min before he re-entered).
- Fix: start the join the moment the session ends (it waited 13.1 s in the queue before running), and give a join that is over 50 % done a chance to finish.

### 4. Paddock's CPU in a drive grows with drive length, and the last race had the lowest fps
- Count: 22 drives logged. Paddock "% of a core": 8 to 10 % in short drives, 13 to 17 % in 150-sample drives, 25 % in the last (218 samples).
- Quote: `2026-12-03 20:32:25  perf: drive over - 218 samples, 115 fps, 4 dips, Paddock 25 % of a core, busiest other: Chrome 30 %`
- Compare: `2026-11-30 20:34:36  perf: drive over - 29 samples, 134 fps, 0 dips, Paddock 8 % of a core, busiest other: Claude (desktop app) 13 %`. Doctor says "3 things to look at on the Performance page" (2026-12-03 20:33:32); it was "1 thing" on 11-30.
- Cause (suspect, not proven): something per-session in irdash grows (the recorder, the delta bar `dash/src/deltabar.cs:373` ran 1,072 focus checks in the last session, the black box, or the web page state). Written by `dash/src/perf.cs:1138`.
- Fix: log a per-subsystem split (CPU time of recorder, deltabar, state feed) in that line; check whether the cost grows with minutes in session.

### 5. The vault prune spams the log and rewrites the same 46 items
- Count: 277 lines (268 say `0 old items removed`, 8 say `46`, 1 says `45`). First 2026-11-30 20:54, last 2026-12-03 20:32.
- Quote: `2026-12-03 20:32:36  vault: 46 old items removed to stay inside 61440 MB (keepers alone are over the budget)`
- Cause: `dash/src/vault.cs:1008` (`Prune`, lines 985 to 1010). The vault is 66 GB against the 60 GB `vault_gb` budget, and the keepers alone exceed it, so every pass finds nothing it may delete and still logs and calls `SaveAll()`. The "46" returning after every session end (9 times) means the same count of recent items is re-added by the vault scan and removed again.
- Fix: raise `vault_gb` in `dash/irdash.ini` above what the keepers need (disk is fine: 223 GB free of 919 GB), and in code skip the log and `SaveAll()` when nothing was removed. Find why 46 recent items come back after every session.

### 6. The recorder builds and then deletes "blip" sessions (60 % of sessions)
- Count: 38 session files written, 23 later removed as blips (53 to 72 s, no lap). 2026-11-30 20:55:08 to 2026-12-02 23:14:53.
- Quote: `2026-11-30 20:55:08  library: removed the blip 20261201-013442-virginia-international-raceway (53 s, no lap)`
- Cause: each RESTART RACE ends one session and starts another. `dash/src/recorder.cs` still runs an ffmpeg join, a "recorder session file" job (took up to 11.5 s), field-laps save and a perf report per blip; `dash/src/library.cs:571` deletes it later (library.cs:755 hides under 30 s, but these are over 30 s).
- Fix: in the recorder, when a session ended with 0 counted laps and under 90 s, drop the segments instead of joining them.

### 7. The AC runs a 4 s Python every 2 min all night: 2,533 calls, 55 min of CPU in 3.7 days
- Count: 2,533 (`2,524` no-session, 9 session-on). Average 4.0 s wall; 264 over 5 s; worst 23.5 s at 2026-12-02 02:32:16 and 18.1 s at 22:23:57. First 2026-11-30 03:01:22, last 2026-12-03 20:34.
- Quote: `2026-12-02 02:32:16  ac: python auto took 23.5 s wall, 2.88 s CPU (no session)`
- Cause: `dash/src/ac.cs:20-70` (`Step`/`Tick`/`RunPy`; `EveryMs = 120000`, session `SessionEveryMs = 600000`). It runs flat out in the small hours: 86 to 116 calls in every hour of the day, same at 03:00 as at 15:00.
- Actions it took: 228 (115 "cooling" and 113 "AC off") on 11-30 to 12-02, the room cycling 71 to 76 F. There are none after 2026-12-02 22:28 (22 h), so either the room held or auto is off; the log cannot tell which.
- Is it worth it when no session runs? Only when Peter is about to race. Back off to 10 min when no sim, no Stream Deck press and no irdash page use for an hour; go back to 2 min on the first press or when the PC is woken.
- Also: when the ac.py answer is empty, nothing is logged; add "ac auto: no change (room 72 F)" once an hour so a silent failure is visible.

### 8. Nightly check says "all good" yet never checks the recorder or the deck start page
- Count: 4 of 4 nights (2026-11-30 to 12-03, 03:00). Quote: `nightly: done - {"at":"2026-12-03T03:00","text":"Rig check 03:00: all good","ok":true,"notChecked":["recorder","deck start page"]}`
- Cause: `dash/src/nightly.cs` (writes the `notChecked` list; "all good" is shown anyway).
- Fix: either check them (recorder = ffmpeg and a 1 s picture test; deck start page = the page watchdog already reads) or say "all good (2 not checked)" on the line Peter sees.

### 9. Getting from the menu into the car: 40 to 45 s, once 124 s
- Count: 10 `sim_to_session` and 9 `session_to_car`. Worst `session_to_car 124.1 s` at 2026-12-03 20:36:37 (typical 32 to 52 s); `sim_to_session` 40 to 45 s every time (12-03 20:05:18, 12-02 22:48:32).
- Quote: `2026-12-02 22:48:32  timing: sim_to_session 40.3 s`
- Cause: measured in `dash/src/doctor.cs:722` (comment block). Most of the 40 s is iRacing loading the session, which we cannot shorten; the 124 s one needs a look at what Peter was doing (the earlier 12-03 session was Lone Qualify).
- Fix: record what each wait was for (loading, grid, waiting for a button) so the long one is explained, and look at the 12-03 20:36 run in the black box.

### 10. "Go" green button never appeared once, 43 s after a restart
- Count: 1 in the last 7 days (11 in the whole file, 10 of them 11-16). `2026-12-02 18:53:47.314  go: the sim's green button never appeared (screen saved to C:\Users\peter\iRacingDeck\fail-go.png)`
- Cause: `src/irdeck.cs:847`. It followed the restart at 18:53:04 by 43 s, so GO was pressed when iRacing was already in the car or on a screen with no green button.
- Fix: check `IsOnTrack` first and say "already in the car" instead of searching; look at `fail-go.png` for 12-02 to see what was on screen.

### 11. Small ones
- Gallery stopped once by a screen glitch: `2026-11-30 15:34:30  gallery: stopped (the screens are not as expected: a race screen is 1920x1080, not 2560x1440)` (`dash/src/gallery.cs:531`). It came back 4 s later, and the YouTube sign-in window was moved to the middle screen at 15:34:35. Self-healed; no fix needed beyond keeping it.
- Rig Doctor false alarm: `2026-12-02 20:11:21  doctor: Sim priority: On, but the sim's priority cannot be read (Cannot process request because the process (51652) has exited.) - Ask Claude: priority not raised` (once). The sim had just closed. `dash/src/doctor.cs:63` writes it; fix: when the process has exited, mark the item "not running", not a problem.
- The sound line is misleading: `recorder: sound stopped (2221.7 s captured in 1111.0 s)` (33 of 41 lines show exactly 2x, the iRacing and CrewChief streams added together). Cosmetic; log per stream.
- `recorder: lap 1 dropped (the lap counter went from 1 to 0, that is not a line crossing)` x2 (2026-11-30 20:32:01, 2026-12-03 20:14:27): a restart-race artefact, harmless.
- Window-flip noise: 44 times each of `iRacing window above the taskbar while driving`, `dashboard window above the taskbar while driving`, the two "back to normal" lines and `delta bar focus check`: 220 lines from 44 car entries (`dash/src/irdash.cs:3213`, `dash/src/deltabar.cs:373`). The bar was the front window 0 of 1,072 checks, which is the intended result, so log it only when it is not 0.
- Doctor line every 10 min: 181 lines `doctor: 17 fine, 0 to look at, 0 to fix` (`dash/src/doctor.cs:62`). Log only on change.
- Doubles in `irdeck.log` (`[spot-save] repeat press ignored`, `[restart-race] repeat press ignored`, 11 lines, mostly the 11-29 15:00 test burst, two real RESTART RACE doubles on 11-30 20:39:33 and 20:40:38). The guard works; no change.

## Log hygiene (so the next finder can see 7 days)
- `irdash.log` has no rotation file and begins at 2026-11-30 03:00: keep at least 14 days (rotate by size 5 MB, keep 4).
- Four kinds of line make up 65 % of the file (AC 2,524, doctor 181, vault 277, window flips 220). Quieting them (items 5, 7, 11) takes the log from 4,895 to about 1,700 lines.
- `irdeck.log.1` holds 22,695 lines of one-day UI element dumps (2026-11-14/15): delete it or move it out of the repo root; it is untracked (`irdeck.log.1` shows in git status).

## Healthy: what the logs show working
- Nightly rig check ran at 03:00 on all 4 nights, finished in 8 to 10 s, and the Stream Deck restart came back in 1 s each time.
- Recorder: 41 start/stop cycles, every one with `picture check ok`; 15 lap clips saved ("cut in N ms, picture not re-encoded"); the incident clip path ran 52 times for 52 incidents (`recorder: incident clip saved ... with sound`); races are kept for good by themselves (4 of 4).
- YouTube: sign-in, upload (720.3 MB, private) in about 22 s, thumbnail, and the quota counter (1,650 of 10,000 used) all worked once on 2026-12-02 23:07; the local YouTube cut was removed afterwards.
- Packs: 23 highlights and 25 thumbnails made with no failures; field-laps, career, perf reports and `gain` jobs all ran with `took` under 12 s (the longest, a YouTube upload, 25.9 s).
- Jobs yield to sessions as designed: waits up to 1,643 s, nothing ran while the sim was up, no 409 lines, no exceptions, no crashes in 3.7 days.
- Doctor: 181 passes, 1 with anything to look at (a false alarm, item 11); the frame-rate check reported smooth races at 114 to 126 fps.
- Guards: `key ctrl+c refused: foreground app is claude, needs iRacingSim64DX11` (11-29 15:00) and the `spot: refused - iRacing is not in a session` lines are the guards doing their job.
- Gallery: stops within 0.5 s of the sim starting each time; 118 pictures, both screens in step.
