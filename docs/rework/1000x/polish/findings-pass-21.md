# Findings pass 21 (2026-12-04 23:58, PC clock): tomorrow morning, the first 120 s

Finder: Sonnet, read-only (logs, source, two GETs). Saved by the lead; rulings at the end.

Boot evidence: the PC last cold-started on 11-11 (Windows 19:54:16, irdash 19:54:58); uptime 21 days, no sleep or resume since 11-11, Fast Startup off. No `rigon --boot` lines survive in irdeck.log. Tomorrow is most likely NOT a cold boot: UptimeSec < 600 is false, so the intro, boot_irdash and boot_ui do not fire; he presses HOME, which runs rigon without --boot. The boot branch has not run for three weeks.

Cold boot timeline (11-11 log): 0-25 s the logon task runs `irdeck rigon --boot` (says nothing: KeyId empty), Stream Deck starts, screens black; ~30 s WaitForDeck sees the pipe, starts the other apps, deck MAIN with live keys grey or OFFLINE; 42 s irdash starts, add-on connects at 43; 50-54 s wheel, recorder, dashboard, delta bar, gallery held by the intro; 57-75 s schedule, boot_ui at 72.8 s, phone at 75 s, side screens black ("2 race screens, not 3"); 143 s first gallery picture and the first Doctor run (CanFix needs uptime over 150 s); 300 s Doctor run 2.
HOME press tomorrow: 0 s NavHome, OPENING IRACING, every StartApp logs "already running"; 1-3 s Sleep(3000), PlaceOnCentre, Focus; 3 s "iRacing UI is on the centre screen" then HideTunerBox logs its own line.

1. **IRACING ON never shows; OPENING IRACING stays 20 s** (certain on every HOME press). irdeck.cs:2151-2152: HideTunerBox always logs `tunerbox: ...` (tunerbox.cs:42, :52) after the centre-screen line; Log() (:212) overwrites LastLog, SayResult (keymsg.cs:184) finds no row. Fix: keep and restore LastLog around HideTunerBox as :316 does for EnsureSpotter. S. keymsg-unit: feed the real sequence, expect IRACING ON.
2. **OPENING IRACING disappears at 20 s while the wait runs up to 90 s** (only when iRacing is closed). irdeck.cs:2147 loops 180 x 0.5 s; :2119 is one Say; irdash caps a line at 20 s. Fix: re-Say every 15 s. XS.
3. **Key exes' first run after the 23:46 rebuild** (check only): Defender may scan each changed exe on its first press (1-3 s); a deck repeat may then be swallowed by the 0.7 s guard. Morning check: /health and the [key] lines after his first presses.
4. **Add-on 1.17.4 install record says "not stayed connected after 44 s"** (23:14:14; the same for 1.17.3 and 1.17.2): cosmetic, the 44 s wait is shorter than Stream Deck's real start (30-44 s); the add-on connected at 23:16:51, 23:28:54, 23:33:11; LateConnect never logged "update done" because the irdash restart cleared the record. Morning check: GET /api/addon connected:true. XS.
5. **Nightly at 03:00 restarts Stream Deck on purpose**; the add-on reconnects in 30-44 s; needs 10 min of no input. Its dry runs use irdeck-cli (silent); their expected strings were not changed by W24-B. Check at 07:00: tests\nightly.txt ends `2026-12-05T03:00 ... all good`; if "skipped" or "did not finish", suspect W24-B's GET OUT 2 s poll.
6. **Cold boot only: the deck says OFFLINE or RESTARTING for 40 s** (irdash starts after WaitForDeck, irdeck.cs:2126); a HOME press then races the first rigon and StartApp could launch iRacingUI twice. Low. Fix: a mutex in CmdRigOn while --boot runs. S.
7. **Cold boot only: side screens black from 75 to 143 s** (gallery ScreenSettle, gallery.cs:758). Cosmetic. M.
8. **Library start scan**: "named from its telemetry file" for the same two recovered sessions at every irdash start (14 times tonight); /api/library 4.1 s warm. Matters only if he opens RACES in the first minute. M, low.
9. **W24-C caps**: the page version is a live hash (statebuilder.cs:416) so the dashboard reloaded itself by about 23:47; not confirmed from a log. Morning check: one picture of the top screen (NO RACE THIS WEEK in caps).
10. **Voice with no key**: a press returns state key at once (voice.cs:702): KEY NEEDED, no STARTING. Fine. The 22:00-22:06 /api/voice refusals were the old 1.17.0 build.
11. **Doctor**: a non-boot morning has every app ok (/health: Stream Deck, UI, CrewChief, overlays, SimHub, wheel, ButtKicker ok, sim off). Boot case: the first run cannot fix anything before 150 s of uptime.
12. **Recorder parts (W23-A)**: no errors or warnings since 22:00; the recorder is on.

Morning checks, GET or picture only: /health, /api/addon, tests\nightly.txt, one top-screen picture after HOME, the rigon: and tunerbox: lines in irdeck.log after the first HOME.

## Lead's rulings
- Items 1 and 2 go into W24-D (the builder is in irdeck.cs now; sent 23:58). Items 4 and 6 are XS/S cards for a later wave (W26). Items 7 and 8 are not taken. The morning checks are the lead's first job on 12-05.
