# Findings, pass 16 (2026-12-04 22:36, wave 17 merged; report returned as text, saved by the lead)

## 1. Did wave 17 land?
W17-A: add-on 1.17.3 installed and connected (22:35). W17-B merged (the deck pictures are from 16:29: re-shoot after the install). W17-C: the voice words are in the guide and the glossary. W17-D: run-all has touches (107 entries) and the literal-count lint. W17-E: on the open card only (no live picture of an open card). W17-F live: the newest race carries cleanLaps 6, totalLaps 11, pace {85.877, 84.584, median 85.501}; counted and cleanLaps are now two names for one number (retire one).

## 2. Regression sweep (the log from 22:19)
One irdash start in range; no WARN or error; the repeats are test traffic (phone pairing refusals, the gallery test's on/off churn); the add-on's requests carry the secret (22:20:03); doctor 17 fine; /gallery healthy (shown, 118 captioned, simLooks 62); /health all ok, sim off; /api/voice ready, none; /perf sane. The cost lines at 22:22 (21.43 %) and 22:23 (12.46 %) were the gallery test's own load: the ledger should skip minutes with a test running (told to W18-A).

## 3. Pictures with the day's vocabulary
review.png's gap axis ticks +6.5 S / +12.9 S are one-decimal by the W11-C decision (axis ticks with sign and unit; the end label keeps three decimals): no change. 8x stays (iRacing's own word, Peter's rule). RACES says NOT CLEAN where REVIEW says 3 OF 4 CLEAN: CLEAN n/m on the closed card too. RIG's 227 GB FREE · 6 GB TRASH against the page's disk words: one form. The WAITING race screen has three unlabelled blank panels: label them or hide them until a session.

## 4. Peter's first voice use, on paper (no real press has run yet)
(1) The mic's dshow name has never been proved: the capture takes the registry name from rigpage.cs and dshow names can differ; the lead's own probe (ffmpeg -list_devices from the packaged session) listed no audio device and the live mic list is empty (the headset is likely off), so the capture would run with audio="" and show NO MIC. Rule: enumerate dshow devices at press time (about 0.3 s), pick the MIC setting's best match else the first capture device, log the choice; NO MIC only when the list is empty. (2) LISTENING shows before ffmpeg has the mic open (0.3 to 1 s): show LISTENING when the wav first grows past its header, STARTING until then. (3) A very short press (under 2000 bytes) says NO MIC: DIDN'T CATCH THAT instead; NO MIC only when ffmpeg failed to start. (4) Quiet and mishear read the same: under 2 % peak shows TOO QUIET. (5) Provider words: Gemini answers an invalid key with HTTP 400 (API_KEY_INVALID) and a free-tier rate limit with 429; OpenAI's 429 is rate limit or out of quota: read the error body's code before choosing KEY WRONG / NO CREDIT / NO ANSWER; a 404 on the audio model shows MODEL · NO ACCESS. (6) The key is checked only at the first TALK: after PASTE KEY one free GET (OpenAI /v1/models, Gemini /v1beta/models) shows KEY WRONG at paste time and checks the audio model is listed. (7) No layout said: use the layout of his last drive at that track and show it in the plan words. (8) The spoken sentence before the window stays. (9) ignore-test should name dash\voice.key.

## 5. The test suite after W17-D
Too narrow: voice misses mydrive.cs, library.cs and plugin.html; doctor misses rigapps.cs, rigstate.cs, deckwatch.cs; recorder misses recaudio.cs; ignore lists only .gitignore. Too wide: official's src/s* glob. Literal counts worth deriving: career-test:393 (7), data-test:193 (11) and analysis-test:230 (6), journeys-test:149 (6).

## 6. Ripped ideas
CONSISTENCY on HOME (median minus best over the last five races at a track); INC / LAP beside CLEAN with a trend over ten races.

## Shortlist for wave 19
1. Voice first-use hardening (M, Opus): items 1-4, 7 and 9. 2. Voice provider words and the key check at paste (folded into 1). 3. Touches table repairs (S). 4. The last words: CLEAN n/m on the closed RACES card, the WAITING panels labelled or hidden, one disk form (S).
