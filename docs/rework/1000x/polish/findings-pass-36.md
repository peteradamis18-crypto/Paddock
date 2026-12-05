# Findings pass 36 (2026-12-05 14:56, PC clock): Peter's 14:51 session, as the logs show it

Finder: Sonnet, read-only (irdash.log, irdeck.log, timings.tsv, one /health and two /state GETs; no irdeck command). What the lead took for an AI race (state event=AI) was a 98 s Practice in the GR86 at Road America, launched from iRacing's own UI (no deck press between 08:13 and 14:51, so no words and no start_to_* timing rows).

Timeline: 14:50:44 sim started; 14:50:45 gallery off (1.1 s); 14:50:47 CrewChief; 14:51:30 iRacing connected (sim_to_session 46.7 s), field "session 0 (Practice) of Road America: 20 cars", PB reference 1:24.499; 14:51:35 in the car (session_to_car 4.6 s; 51 s from sim start), recorder on, picture check ok; 14:52:24 lap 0 44.784 not counted (pits); 14:53:09 left the car (92 focus checks, sim in front 92/92); 14:53:14 iRacing disconnected (sim closed; the UI stays, no quitmain: he closed it himself); 14:53:15 recorder and sound off (98.8 s in 98.9 s); 14:53:17 gallery back; 14:53:35 jobs (review last, perf, gain, tidy) 21 s after close; 14:53:37 session file 95.8 s, 96 MB, 0 laps; 14:53:50 irdash restarted (the W44-A deploy).

1. **A 96 MB no-lap recording was kept** (recorder.cs:1779 BlipMaxSec = 90: IsBlip needs under 90 s and zero laps; this one ran 95.8 s with zero counted laps and the car never left pit road). vault\sessions\20261205-195135-road-america.mp4 + .json + thumbnails now sit at the top of RACES. Fix: zero counted laps AND the car never left pit road = a blip whatever its length (he never drove); zero laps after leaving pit road (an out-lap crash) stays, as today. XS.
2. **The AI level and mode are not logged** for a session: nothing in either log names the level; the field line says only "session 0 (Practice)". Fix: the `field: logging session` line carries ailevel's mode, level, min and max when the event is AI. XS.
3. **Recorder ids are UTC, every other stamp is local** (recorder.cs:376 Stamp(): 20261205-195135 for a 14:51:35 start; field ids and the black box use local time). A grep by clock time misses the session. Fix: the "recorder: session ... started" line names the local start time (the id stays: files and links use it). XS.
4. Nothing in the logs shows what the top screen showed during the 51 s from sim start to the car when the launch comes from iRacing's own UI (keymsg.seq 0). Fix: log the shell's page at connect and at car entry. S. Not now.
5. The gallery line at 14:53:15 says "not showing - the sim is running" one second after "iRacing disconnected": the process was still exiting. Fix: "the sim is closing" when the disconnect was within 3 s. XS.
6. Claude's desktop app was the busiest other process during the drive (30 % of a core against Paddock's 23 %; perf 105 fps, 0 dips). Keep the lead's work light while he drives; nothing to build.

Right: gallery off within 1.1 s and back 3 s after the close; the delta bar never took focus (92/92); no W, ERR, exception, stall, slow or reconnect line in the whole window; the spotter guard ran at 14:51:32 and rightly did nothing (level above the floor); the recorder joined the picture without re-encoding, with sound; the jobs waited their 20 s grace; 105 fps.

## Lead's rulings
- W45-A (dash/src/recorder.cs; Sonnet, XS): item 1.
- W45-B (dash/src/field.cs, recorder.cs, gallery.cs; same builder, XS): items 2, 3, 5.
- Item 4 waits. Item 6 is on the lead. The 14:51 recording itself is left where it is (Peter's files are never deleted without his word); the rule stops the next one.
