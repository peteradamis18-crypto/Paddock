# Findings, pass 13 (2026-12-04 21:45, wave 14 merged, the recorder test's hook on during the pass)

Finder: Sonnet, read-only; the report came back as text and the lead saved it. Evidence: plugin.html, layout.json, irdeck.log, irdash.log since 21:30, voice.cs, review.js, rig.js, run-all.ps1, USER-GUIDE.md, pictures home.png (21:07), rig-pastekey.png, rig-last5-flush.png, review-card-leader.png, review-card-led-from.png.

## 0. Log questions
1. /health said sim live and /api/library returned races:[] while "test hook: pretending a session is running" (21:33:51) and deploy.lock were on: the lead's recorder test, not judged (the lead confirms the library is back after it).
2. irdeck.log mixes the lead's --dry / --pretend runs (21:11) into the press counts below.
3. The 21:33 deploy is clean; W14-D works live: the recovered sessions were named "Mazda MX-5 Cup, Virginia International Raceway, Race" and "Toyota GR86, Road America, Race".
4. The 21:07 to 21:09 TALK lines say NO ANSWER (the old regex, fixed); the 21:10 press says KEY NEEDED.

## 1. Findings
1. [guide, real] USER-GUIDE.md:338 says TALK "ends by itself"; after W14-A it is press to start, press to stop, 10 s cap; line 57 says "press again to cancel" (also not the stop). No NOT NOW · SESSION ON, KEY WRONG, NO CREDIT. Rule: "press TALK, speak, press TALK again (it also stops by itself after 10 seconds)".
2. [tests, real] voice-test.ps1 and voicekey-test.ps1 are not in run-all.ps1 (the only two misses of 160); W13-A's self-test should now fail. Rule: register both, offline.
3. [guide, real] Line 240 still says "Performance (RIG's MORE)" (the page is PC DETAIL); the RIG listing (260 to 270) has no VOICE row; NO LAPS, EXPORT MISSING, LEADER, LED FROM, FASTEST have 0 hits; TALK OVER IT / COMMENT. / SHARE COMMENTARY are three names for one thing.
4. [add-on, real] TALK gives no feedback on the deck: an exe key with a fixed picture while listening lasts up to 10 s and the answer is on the top monitor only. VOL and SPOTTER are live keys already. Rule: TALK becomes a live key: TALK, then LISTENING in red with the seconds left, THINKING, KEY NEEDED amber, from /api/voice; a press still goes through irdash's talk toggle.
5. [add-on, nit] "COMMENT." with a full stop (plugin.html:1947-1948); "MIC SILENT / MUTED?" the only question mark on a key (1883); "EVERY DRIVE IS FILMED" a sentence (1893). Rule: labels (TALK / SHARED; MIC MUTED; FILMED).
6. [deck, evidence] MAIN is 32 of 32 keys. Zero presses since 2026-11-15: pit-tires, pit-fr, pit-clear, say-thanks. Last 7 days: restart-race 31 (mostly tests), vol-down 12, smart 10, get-out 8, vol-up 7, spot-back 4, quit-main 3, tow 2, pause 2, skip 2, spot-save 2. Add-on screen keys are not in irdeck.log. Question for Peter: if he never pits, one PIT screen frees three cells. The intro is fine; the spaced "D R I V E R" is the only decoration left.
7. [HOME, picture 21:07] Fine overall. Missing but known to Paddock: the MY DRIVES race rows stop at "P1 · FROM P20" while the library holds the iRating change (library.cs:33, review.cs:1047; REVIEW shows iR +41); no day tally. The upcoming rows are two sizes (TODAY 21:15 small, TOMORROW 18:15 big). Rule: one size for all three.
8. [voice intents, design] share = /api/do?c=raceshare&a=<lastId>, highlights = raceshare <lastId>:h, watch = racewatch <id>; the last race is /api/library's first item; they go to YouTube so they take the 3 s window, the session guard, a signed-in check; unknown when there is no race. Words: SHARE · LAST RACE, HIGHLIGHTS · LAST RACE, WATCH · LAST RACE.
9. [voice, level bar] /api/voice has no level; the page has no timers by rule. Cheap: a CSS-only countdown bar inside the LISTENING message (voice.cs:499) that empties over 10 s; cheaper still: a short tone at start and stop through the headset.
10. [RIG tab stops] 8 stops while KEY NEEDED (rig.js:11 and :416 say at most 7); nothing asserts the main-view count. Rule: the eighth is the one-time PASTE KEY; state it in the header and add a main-view count test (at most 7 with a key, 8 without).
11. [REVIEW rules] a. the all-leader card draws +0.1 S and +0.2 S beside a flat zero line and LEADER twice (review.js:133 floors the axis at 0.2): when the largest gap is under 0.5 s draw no ticks and one LEADER (the end label, not the strip's); b. when he holds the fastest lap BEST and FASTEST show the same number: omit the FASTEST pair when best minus fastest is under 0.0005; c. "FASTEST 1:33.521 · +0.456" ends at x 1855 of 1856: a +10.456 would overflow; the test asserts the right edge with "+12.456"; d. the header's bare "=" and "3x" are a decided format.
12. [RIG LAST 5] the word sits about 107 px after the second figure and reads as a third figure. Rule: 24 px after it, same baseline, dim (at most 32 px). (The red UI dot in that picture is a fixture.)
13. [logs, nit] "library: session recovered-... named from its telemetry file" three times in one second; "pack: ... thumbnail made (, the frame at 8.0 s)" has an empty place before the comma. Rule: once per session; leave the empty place out.
14. [tests] 35 files mention www\v2, all guarded by Test-Path or dead-code's own list; no stale reads found by spot check. The gallery CPU checks wait for the lead's guarded run after W14-E.

## 2. Candidates
A PIT screen (if Peter never pits); HOME "TODAY · 2 DRIVES · iR +41" above MY DRIVES; a tone on TALK start and stop; a RIG row table in the guide that includes VOICE.

## 3. The first real voice round trip (the lead, sim off, a key on the clipboard)
1. PASTE KEY on RIG: the row reads OPENAI or GEMINI, the button goes, the log says "voicekey: kept" and never the key; /api/settings voiceKeyFile true.
2. TALK, "show the rig page", TALK: LISTENING, THINKING, RIG on the top screen; the log: voice: heard "show the rig page" -> show rig (N s, peak P %), peak well above 2 %.
3. "practice at Road America in the GR86": DRIVE · PRACTICE · GR86 · ROAD AMERICA for 3 s; TALK inside the 3 s: CANCELLED, the MY DRIVE pick unchanged, the voice stopped; the log: voice: cancelled.
4. Again, let the 3 s pass: voice: did mdpick ... (200) lines, then START; the speech "Road America, GR86, practice. Starting."
5. TALK and say nothing: DIDN'T CATCH THAT at once, voice: nothing heard (peak N %, under 2 %): nothing sent, no request; no paddock-voice.wav left in %TEMP%.

## 4. Ripped from other tools
Discord's push-to-talk earcons (a tone on start and stop); iRacing's post-race card pairing iR +41 with the result (HOME's rows).

## 5. Shortlist for wave 15
1. Voice words in the guide and run-all registration (S, Sonnet). 2. TALK as a live key plus the add-on word nits (M, Opus). 3. Voice share, highlights and watch (M, Opus). 4. REVIEW rules 11a-c (S, Sonnet). 5. RIG LAST 5 and tab-stop test, HOME iR change and one row size (S, Sonnet). 6. Log hygiene (S, Sonnet).

Questions: is races:[] the hook's sandbox (yes, the lead confirms after the test); Peter: the four pit keys; the red UI dot (a fixture).
