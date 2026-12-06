# findings-pass-51 — the logs of 2026-12-04 22:00 to 2026-12-05 23:30 (read-only, Sonnet; saved by the lead)

Read: dash\irdash.log (3,638 lines, 50 irdash starts), irdeck.log, STATUS.md from 14:30, three plain GETs. No 409/423/500, "crash" or "stuck"; no quota, upload or "would clear" lines. Every real error line is a test's pretend session. tests\run-all.last.txt is the stale 05:17–07:22 run.

## Real problems
1. **Every add-on install since 1.17.0 ends "not connected" first; the connect takes 40–141 s (was 3–5 s up to 1.16.0).** `2026-12-04 11:02:01 addon: Stream Deck back, add-on connected after 3 s` (1.16.0) against `2026-12-05 17:51:12 addon: Stream Deck started but the add-on has not stayed connected after 44 s` then `17:52:28 addon: the add-on connected 120 s after the install began: update done`. Late connects: 41 s (00:11), 135 s (03:13), 141 s (04:00), 46 s (16:46), 90 s (17:22), 120 s (17:52); 1.17.10 (15:49:31) never logged "update done" before the 15:59 restart. Yet the add-on was talking within seconds: `17:50:32 http: the Stream Deck add-on's requests carry ... paddock=secret` came 4 s after the install began (15:49:38: 7 s). So the install's own check is the late part. Peter would see the install answer 409 "copied, but it has not connected yet - look at the deck"; each deploy waits up to 2 min. A plain Stream Deck restart counted the add-on in ~22 s (03:12:57 → 03:13:19). Likely owner: dash/src/addon.cs RealConnectedSince (needs Showcase.DeckPollAge < 4 s); the other end is plugin.html's poll rhythm (a hidden page slows its timers). Fix: accept any secret-bearing add-on request since t0, or a who=deck heartbeat every 2 s from install start; log the poll age on give-up. M.
2. **Paddock's cost during a drive rose from 8–9 % of a core (12-02) to 20–25 % since 12-03.** `2026-12-02 18:53:05 perf: drive over - 48 samples, 125 fps, 0 dips, Paddock 8 % of a core`; `2026-12-04 20:55:54 ... 102 fps, 4 dips, Paddock 24 %`; `2026-12-05 19:36:31 ... 117 fps, 0 dips, Paddock 21 % ... (Paddock program 5 %, top screen: gpu 11 %, page 5 %)`. Today's drive was clean. "irdash cost:" is not logged outside tests (perf_cost=1). Fix: measure first, then find the wave that added ~12 points. M.
3. **A process named `find` used 89–96 % of a core during every real drive on 12-04** (`20:15:53 perf: drive over - ... 106 fps ... busiest other: find 89 %`; 18:29:06 96 %; 20:23:43; 20:31:04 95 fps; 20:55:54 102 fps, 4 dips). An agent's `find` over the repo while Peter raced. Not seen today (14:53 Claude 30 %, 19:36 SimHub 13 %). Fix: no find or recursive grep at normal priority during a session; the sampler prints the culprit's command line. S.
4. **irdash never logs that it is stopping**, so a deploy's outage cannot be measured (15 restarts today, only `irdash starting on port 8199`; the add-on reconnects 0–4 s after each start). Fix: "irdash: stopping (why), up N min" and a "first request served" line. S.

## Slow or odd
- First OFFICIAL press 8.0 s (16:49:46 press; 16:49:47 closing the results window; 16:49:48 closed; 16:49:53 `not found: Official (type=button, 110 controls seen)` after a 5 s wait; 16:49:54 `nav: 'Official' is a hyperlink in this iRacing, not a button - pressed it`; 16:49:54.350 page open); second 1.4 s (17:28:56 → 17:28:58.266, hyperlink at once). Nothing retried; the 5 s button lookup was the waste (W52-A removed it).
- Add-on 1.17.0 posted /api/voice without X-Paddock once a minute, 7 times (22:00:56–22:06:59; `http: refused /api/voice (a state-changing request needs the X-Paddock: 1 header ... paddock=none`); stopped at 1.17.1 (22:07:19). Voice dead ~7 min.
- Recorder ids use UTC (`session 20261206-002117-road-america` for a 19:21 Dec 5 drive). Harmless unless shown.
- Everything the recorder makes waits for the session to end: after `19:36:42 recorder: stopped` no "written" or clip-saved line (he never quit to the menu; the sim sits in the session). On 12-04 the clips saved 24 s after the sim closed; a 1,164 MB join took 14.8 s.
- Doctor launcher-error closes: 16:46:06 and 18:02:36 name app-1.1.0 (the doctor-test's stand-in, pass 46); 19:00:46 and 19:15:16 app-0.0.0-test, so that fix landed. The 19:15 test ran 5 min before the sim started at 19:20:31.
- The Doctor ran "22 fine, 1 to look at" at every start (Voice KEY NEEDED); fixed nothing today; nothing restarted while Peter was at the PC.
- The schedule's age is hidden (`official: season schedule loaded - 151 series (2026 Season 4)` 50 times; loadedUtc 2026-10-10, 8 weeks old, right for tomorrow).
- Hourly lines vanish when irdash restarts within the hour (harmless). ac auto looks cost 3.7–3.9 s wall, 1.2–1.4 s CPU each; none during a drive.
- Timing no slower: sim_to_session 40.5 s (12-04: 41.6, 45.6, 49.6; earlier today 34.2, 32.8, 46.7); session_to_car 5.0 s (4.3–5.3); picture check ok (brightness 61 vs 55–62).

## Noise to cut (about 12 % of the window is per-start boilerplate, ~10 lines × 50 starts)
- `http: the Stream Deck add-on's requests carry origin=- site=cross-site mode=cors ...` 63 times (log on change only).
- `library: session recovered-20261204-013748 named from its telemetry file` 46 times (the same two sessions at every start).
- 50 times each: `official: season schedule loaded`, `official: Peter's series`, `maps: 6 tracks not covered enough yet (unchanged)`, `phone: listening`, `wheel: listening`, `perf: the low-priority experiment is off`, `gallery ready`, `delta bar ready`, `recorder: on - ...` → one start summary line.
- `gallery: showing 118 pictures, the same one on both screens` 138 times; `gallery: stopped (a session is running)` 59 times.
- `doctor: Voice: KEY NEEDED` 30 times, `doctor: 22 fine, 1 to look at` 48 times (on change only).
- `quiet pc: not set up` 52 times (once per sim start); `gain: 12 car and track combinations worked out from 769 files` 52 times, identical.
- `jobs: ... ran (waited, took)` > 250 lines; `vault: incidents for ...` 10 lines per career read.
- Test lines in the live log: `test hook:` 148, `irdash cost: skipped (a test ran)` 83, `phone: pairing refused (code wrong)` 47, `delta bar focus check` 93 → prefix [test].
- Sentences where a label would do: `recorder: lap 3 1:04.044 ... not counted (pits) - no clip (not a session best, not a personal best)`; `gallery: the sim program started at 19:20:31.509, the gallery was gone 0.5 s later`.

## Clean
- The watchdog said only "add-on update in progress" during the four installs (15:49, 16:45, 17:20, 17:50); no unasked Stream Deck restart.
- The Doctor fixed and closed nothing real 14:30–19:36 (the 05:35 fixes were overnight).
- Test Drive start: `19:21:12 iRacing connected`, sim priority already High, the gallery gone 0.5 s after the sim started, "jobs: held, the sim is loading" once with no job running during the drive.
- `19:36:31 perf: drive over - 176 samples, 117 fps, 0 dips` (12-04: 95–113 fps, up to 4 dips).
- The deckguard worked live: `19:31:13 [restart-race] repeat press ignored`; restart-race back in the car in 8 s (19:31) and 4 s (19:33).
- Incident clips merged ("within 10 s of the last - it goes in the same clip"); on 12-04 a 1,164 MB join in 14.8 s, a 19 s blip dropped with no video.
- No share, upload, YouTube or quota lines; no KeepDash or "would clear" lines.

## Cards proposed
1. ADDON-CONNECT (M): the connected check matches the add-on's real traffic (dash/src/addon.cs, irdash.cs; plugin.html if a heartbeat). Test: pretend add-ons polling every 5 s and 30 s; the install says done within 6 s of the first request, never "not stayed connected".
2. PADDOCK-COST-DRIVE (M): find what took Paddock from 8 % to 21 % in a drive (gallery.cs cost ledger, top-screen pages). Test: perf-test holds the share under 15 % with perf_cost=1.
3. SAMPLER-NAMES-THE-BULLY (S): the busiest other process's command line in the perf line; AGENTS.md wording. Test: a fake find at 90 % is named with its command line.
4. IRDASH-STOP-LINE (S): stop reason and first request served (irdash.cs). Test: the deploy-lock test restarts irdash with the hook and reads both lines.
5. ADDON-HEADER-GUARD (S): a lint that every POST in plugin.html carries X-Paddock: 1 (would have caught 1.17.0).
6. LOG-QUIET-START (S–M): one start summary line; repeating lines only on change; test lines [test]. Test: log-lint on a two-restart mock run.
7. OFFICIAL-NAV-NO-WAIT (S): skip the 5 s button lookup for a hyperlink — already done (W52-A, 17:28 live 1.4 s).
8. SCHEDULE-AGE-IN-LOG (S): the schedule file's age on load, flagged past 14 days — covered by W49's SCHEDULE OLD and season.over.

## Lead rulings (23:4x)
See PLAN section 64.
