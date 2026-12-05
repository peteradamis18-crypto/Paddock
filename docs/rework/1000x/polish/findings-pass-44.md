# Findings pass 44 (2026-12-05 17:39, PC clock): what fires by itself around the race hour (17:45 to 18:45)

Finder: Sonnet, read-only (code, logs, GET /rig/state and /official). Nothing inside Paddock restarts an app or runs heavy work once the SDK is connected; the risks are in the minutes before (the sim program starts about 47 s before the SDK connects: 14:50:44 → 14:51:30 today, 08:12:51 → 08:13:29, 20:31:43 → 20:32:31 on 4 Dec) and in tooling that does not know an official race is near.

| Job | Fires | Checks | 18:05 loading / 18:15 racing / 18:40 over | Risk |
|---|---|---|---|---|
| Jobs queue (join, cuts, thumbs, career, review, vault copy, maps, SHARE cut, YouTube upload) | event-queued, polled every 0.5 s | SessionOn + 20 s grace only (jobs.cs:46-53, irdash.cs:2858) | runs until the SDK connects / held / starts 20 s after the disconnect | real (3) |
| Rig Doctor full check and app fixes | +100 s, +300 s, every 30 min; a 20 s missing-app look | SessionNow() and uptime (doctor.cs:250); app fixes also 2 min keyboard/mouse idle (deck and wheel presses do not count) | can start SimHub, overlays or CrewChief or restart the Stream Deck app / held / after 60 s quiet | real (4) |
| Watchdog Recover | every 2 s | a sim without a window and under 3 s CPU a minute after 120 s, or the launcher alone 60 s | can kill the sim and iRacingUI / skipped / n/a | real (2) |
| Watchdog Stream Deck restart | app gone 10 s, USB lost 2 s, wake | none by design (irdash.cs:1666) | restarts | low |
| Spotter guard | sim process starts | not in a session | restarts CrewChief (design) | low |
| Vault worker | every 20 s; prune every 10 min | SessionOn; files under 120 s old skipped | may read old .ibt | low |
| Gallery | 2 s tick | sim process | off 1.0-1.2 s after the sim starts | none |
| Official fetch | 60 s loop | autodownload=no | none | none |
| Nightly check | 03:00-06:00 | idle 10 min, rig free | none | none |
| Test hook, build.ps1, addon-update.ps1, deck-refresh.ps1 | on demand | Get-RigBusy: the sim process or a START mark under 10 min | not blocked before the sim starts | real (1) |
| Windows, irdashies, Steam | various | none | see 5 and 9 | low to real |

1. **Deploys, tests, add-on installs and deck-refresh are not blocked before the sim starts** (guard.ps1:160-171 knows the sim process and the START mark only; build.ps1:53, addon-update.ps1:9, deck-refresh.ps1:11 use it): at 17:50-18:04 an irdash restart, a Stream Deck app kill or a pretend-session test would go through (today's irdash restarts 14:53, 15:03, …; the add-on install 17:20). Fix: Get-RigBusy also refuses from 60 min before to 45 min after /official next.countdownSeconds (his series); a RigState.RaceSoon in irdash for the same window. S.
2. **Watch.Recover can kill the sim and iRacingUI** (irdash.cs:1693-1715, 1879-1896): the EAC launcher alone 60 s, or no window and under 3 s CPU a minute after 120 s; a slow launcher on a patch day would trip it, with a sound and a UI restart mid-join. Never fired yet (no "cleared a stuck launch" line since 3 Nov). Fix: log "would clear" and do nothing while RaceSoon or StartPressed; the launcher wait 180 s. XS/S.
3. **Jobs.Free ignores a loading sim, the START mark and the countdown**: a 21.4 s recorder join ran in the gap on 4 Dec (20:32:11); a pressed SHARE upload is unthrottled (720 MB in 22 s on 2 Dec 23:07, 8 MB chunks, youtube.cs:40) and would hit the line while the sim joins the server. Fix: FreeNow false while SimLoading, StartPressed or RaceSoon ("jobs: held, official race in N min"). S.
4. **Doctor app fixes can run at 18:03-18:05** (CanFix checks the SDK only; PeterHere reads keyboard and mouse only): a missing app started, the overlays fix restarting irdashies (last 05:35 today). Fix: hold app fixes while SimLoading, StartPressed or RaceSoon, never a FIX press. KeepDash (irdash.cs:3157) reopens a closed dashboard in the garage (IsOnTrack only): use SessionOn. S + XS.
5. **Quiet PC is not set up** ("quiet pc: not set up" at every session start, 96 lines): nothing pauses Windows Update, indexing or OneDrive; UsoSvc runs; active hours 08:00-23:00 block reboots only; Defender definitions 00:12 and 15:45 today, a Defender idle scan 15:16; the Doctor has no Windows Update check. Fix: Peter runs tools\quiet-pc-setup.cmd once (UNDO exists). Peter's yes.
6. **share.cs:645-660 Allowed checks IsDriving only**: a lap-clip render can start in the garage. Fix: also SessionOn. XS.
7. The test hook: as item 1.
8. **A stale irdashies launch entry (app-1.1.0) errors after each Stream Deck restart** (the Doctor closed "launcher error … irdashies\app-1.1.0\irdashies.exe" at 01:24, 03:00, 05:47, 16:46 today; only 2.1.1, 3.0.0, 3.1.1 exist). Fix: find and remove the stale entry. XS once found.
9. **irdashies checks for updates every 10 min** (last 17:30:35; 173 MB; installed 28 Nov): a release tomorrow could download mid-race; unknown whether it shows a restart dialog. The lead reads the releases page tonight. CrewChief auto-updates its plugin at sim start (65 times, no trouble). Steam running since 26 Nov.
10. The deck restart in a session is by design (7-15 s dead); no change.

Right: Doctor Tick, the full check and the 30-min check stop on SessionOn; overlays ApplyWhenQuiet waits for the session's end; the vault skips files under 120 s old; library scan, thumbnails, tidy, retention and the career scan use Jobs.Free or ShouldYield; friends mode off and refused in official races; log_all_cars=0; the sim-ini sync off; the add-on install and the file-moving routes session-guarded; 227 GB free against the 50 GB floor; no scheduled task due 17:30-19:00 tomorrow.

## Lead's rulings
- W55 (Opus, M; tests\guard.ps1, build.ps1, tools\addon-update.ps1, tools\deck-refresh.ps1; dash/src/rigstate.cs, jobs.cs, doctor.cs, irdash.cs (Watch.Recover, KeepDash), share.cs): items 1, 2, 3, 4, 6, 7, 8 (find; fix if in the repo). Live before 17:15 tomorrow.
- Item 5 to Peter (one .cmd, UNDO exists). Item 9: the lead tonight (read-only). Item 10 stays.
