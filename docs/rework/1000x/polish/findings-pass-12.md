# Findings, pass 12 (2026-12-04 21:30, wave 13 and voice live since 21:04)

Finder: Sonnet, read-only (the finder's Write was refused by the harness; the lead saved this text). Evidence: voice.cs, irdeck.cs CmdTalk, deckguard.cs, the 21:07 live pictures, /api/voice, /api/settings, /api/library, /api/review, irdash.log and irdeck.log for today's sessions, dash\vault\field and saved.

## 0. Log questions
1. The 21:07 TALK press showing VOICE · NO ANSWER on the key was the say regex, fixed by the lead at 21:1x (the exe rebuilt after the fix; a press then logs KEY NEEDED).
2. The QUIT results window took six clicks over 50 s in the log; the screen was not seen, not judged.
3. Today's chain for the 20:36 race is clean end to end: recorder, picture check, field log, saved sidecar, highlights (9 cuts, 2:46), review v6.

## 1. Findings
**1. [voice, real] A cancelled DRIVE still changes his MY DRIVE pick.** voice.cs:458 presses the car, track and layout picks before the 3 s window; a cancel leaves them changed. The spoken "Starting" (voice.cs:460) is not stopped by a cancel either. Rule: nothing moves until the window ends; a cancel stops the speech.
**2. [voice, real] Voice is unguarded while a session is on.** mdpick is not guarded; restart_race has no guard, so an engine-noise mishear could restart a live race. A silent or accidental press costs 15 s of listening and a request with noise: loud rooms never trigger the 1.2 s silence rule. Rule: while a session is on, drive / restart_race / again answer NOT NOW · SESSION ON (getout, volume, spotter stay); listening is press to start, press to stop, 10 s cap; the mic's peak level is logged per capture; silence or noise sends nothing.
**3. [recorder, real, cause not verified] The 20:26 race (P4 of 19 on the grid) never got its session file.** Two incident cuts in the same second (20:30:50) produced one clip, so the session waited for ever; the next irdash restart made it recovered-20261205-012701, an unnamed zero-lap file. Rule: a duplicate cut never blocks the session file; a session with no file still gets its name from the .ibt.
**4. [wave 13 landed]** RIG flush left (LAST 5 sits about 107 px from its figures), perf.cs:176 says PC DETAIL, the phone toast is a label, run-all 146 of 158. Nits: phone/app.js:669 is sentence case.
**5. [voice prompt]** No examples, restart_race and again not separated, no noise rule, audio sent with no text part. Rule: a text part with the lists, three examples, "answer unknown for noise or silence", JSON only.
**6. [REVIEW leader]** The gap end label reads +0.000 and the strip AHEAD – when he led at the end. Rule: LEADER as the end label when he is P1 at the end; the strip label LED FROM L10 (or LEADER when every lap); never – or +0.000.
**7. [REVIEW BEST rank beside a win]** rb is each car's best lap from iRacing's results for this race session; his 84.4989 matches; the other 19 run 82.751 to 84.415, so P20 OF 20 is true: he won from P20 with the slowest best lap (8x for the field). Rule: keep the rank (it is the insight) and add the gap after FASTEST: FASTEST 1:22.751 · +1.748.
**8. [voice words]** 401/403 from the provider should read VOICE · KEY WRONG, 402/429 VOICE · NO CREDIT; KEY NEEDED stays.
**9. [the key's way in]** Peter should not edit a file: a PASTE KEY button on RIG's VOICE row reads the clipboard once, keeps the text in dash\voice.key when it looks like a key (sk- or AIza), never logs it; the row then names the provider.
**10. [library kept]** today's race shows kept:false while the log says "kept for good": one meaning needed (D owns library.cs).

## 2. Candidates
RIG LAST 5 word first on its row; SPREAD; INCIDENTS COST; a level bar while LISTENING; the zero-lap auto-trash (Peter's call, asked, 19 files now).

## 3. Wave 14 shortlist
1. Voice plan safe and clean (findings 1, 2, 5, 8): M, Opus, voice.cs + voice-test.
2. PASTE KEY on RIG (finding 9): M, Opus, voicekey + rigpage + rig.js.
3. REVIEW leader and the gap to fastest, the phone nit (6, 7, 4): S, Sonnet, review.js, phone/app.js.
4. The duplicate incident cut and the nameless session (3, 10): M, Opus, recorder.cs, library.cs.
