# Paddock glossary: one name per job

Rule (C1, 2026-12-03): **the word on the Stream Deck key wins.** The deck, the top screen, the add-on screens, the key messages
(`src/keymsg.cs`) and the guide all use the canonical name below, and never the words in the last column. Code names (`mydrive`,
`get-out`, `best-lap-car`, `quit-main`) may stay as they are; only words Peter reads must follow this table.
`tests/names-test.ps1` checks that every key title in the deck layout file is in this table and that the replaced words do not
come back in what Peter reads.

The ways out are five different jobs, so they are five different words: **GET OUT** (of the car), **QUIT TO MENU** (out of
the session), **QUIT** (the page with the end-of-day keys, and its door key on MAIN), **EXIT** (out of a screen or page: always bottom right),
**BACK** (inside a screen, one step back to its list; the key always says where to).

D3 (2026-12-03, PLAN 7 decision 10): TO THE RACE became **RACE**, the LEAVE page and its door key became **QUIT**, SHUT DOWN PC and
SLEEP PC became **SHUT DOWN** and **SLEEP** (one empty key between them, SLEEP in amber). QUIT alone is only ever the page and its
door; leaving the session is always the three words QUIT TO MENU.

| Canonical name | What it is | Replaces |
|---|---|---|
| **HOME** | Wakes the rig and shows HOME on the top screen | RIG ON |
| **DRIVE** | The gold key: in the car in his last car and track, one press. | SMART |
| **AI RACE** | The AI race screen: car, track, AI level, START. (D5: the race countdown moved to OFFICIAL; this key is plain again.) DRIVE practises the picked race's car at its track inside the race hour | MY DRIVE, My Drive, CAR TRACK, AI LEVEL, LAST DRIVE |
| **OFFICIAL** | Opens iRacing's official race list for his series. D5: within 60 minutes of his race its note line counts down to the start, HOME's way: 14 MIN above ten minutes, then 4:55; whole minutes in the car. D6: from ten minutes before, a press opens the Official page on that race's series; in a Test Drive from five minutes before the key reads QUIT over 4:55 and one press quits to the menu, then opens the series | RACE 14:00 (on AI RACE, D4) |
| **FRIENDS** | The screen where a friend drives (name, car, track, wheel strength) | GUEST |
| **KIDS** | Locks keyboard, mouse and deck (the state is called Kids mode; KIDS then HOME unlocks) | KIDS MODE (as a key) |
| **AC** | The air-conditioner screen | |
| **GET OUT** | Out of the car (Esc held); the car must be stopped | |
| **RESET CAR** | The car back to the pits (iRacing's tow / reset) | TOW |
| **RESTART** | Starts the session again (practice or AI race) | RESTART RACE |
| **TO RACE** | Jumps an AI race weekend to the race session | RACE NOW, TO THE RACE, RACE (until W30-B) |
| **PAUSE** | Pauses or carries on (AI race, Test Drive) | |
| **SAVE SPOT** | Remembers where the car is (Test Drive) | |
| **BACK TO SPOT** | Puts the car back at the saved spot (Test Drive) | |
| **QUIT** | The deck page with QUIT TO MENU, SHUT DOWN and SLEEP, and the door key on MAIN that opens it | LEAVE |
| **FUEL TO FINISH** | Sets the pit fuel to what the race needs | AUTOFUEL |
| **TIRES** | Pit service: tires on or off | |
| **FAST REPAIR** | Pit service: fast repair on or off | |
| **CLEAR PIT** | Clears every pit service | |
| **BEST LAP CAR** | iRacing's reference car on the best lap, on or off | ghost car, GHOST |
| **REPLAY** | The replay screen | |
| **SKIP** | Moves the session on to the next one | SKIP SESSION |
| **VOL −** | Game volume down | |
| **VOL +** | Game volume up | |
| **SPOTTER** | CrewChief spotter volume steps | |
| **SOUND** | The sound screen | |
| **OVERLAYS** | The overlays screen | |
| **RACES** | His recorded races (videos and results); on the deck one key per race opens it | VAULT, SESSIONS |
| **REVIEW** | Where the time went on the last drive; D4: the key opens the page and the REVIEW deck screen that drives it. D5: for 3 hours after a race the key shows the costliest corner's time (+0.312), and a press opens REVIEW on that corner | DEBRIEF, ANALYSIS |
| **RIG** | The rig's health and settings; D4: a press while its dot is amber or red also runs the fix (the key says FIXING) | |
| **EXIT** | Out of a screen or page, back to the keys; always bottom right (7,3); grey (D5: red is only for SHUT DOWN, GET OUT, QUIT TO MENU and YES) | CLOSE, Close, DONE (as a way out), GO BACK, EXIT MY DRIVE |
| **BACK** | Inside a screen only: one step back to its list; says where (BACK · ALL RACES, BACK · TO CONTROLS) | Close (on a card) |
| **THANKS** | Says thanks in the iRacing chat | |
| **TALK** | Listens to what you say and does it: press, speak, press again (it stops by itself after 10 s). W15-B: the key shows STARTING, LISTENING with the seconds left (red), THINKING, CANCEL · 3 while a plan waits, TRY AGAIN (TRY AGAIN lasts 8 s, then the key says TALK), KEY NEEDED (amber); on a race in RACES, TALK is the talk-over version (TALK OVER IT, SHARE / TALK, TALK / SHARED) | COMMENT., SHARE COMMENTARY (on a key) |
| **LOCK** | Locks the PC (asks first; grey since D6) | |
| **QUIT TO MENU** | Leaves the iRacing session, back to iRacing's menu (on the QUIT page) | |
| **SHUT DOWN** | Turns the PC off (asks first: a red YES and a CANCEL) | POWER OFF, SHUT DOWN PC |
| **SLEEP** | Puts the PC to sleep (asks first; amber, one empty key away from SHUT DOWN) | SLEEP PC |

D4 (2026-12-03): the words of the add-on's REVIEW and RACES screens and the offline words. They are keys of add-on screens (not key titles of
the deck layout) and use the top screen's own button words.

| Canonical name | What it is | Replaces |
|---|---|---|
| **SHOW** | REVIEW deck screen (gold, the screen's one primary key): the subject corner on the laps screen, as the page's SHOW button. D5: a corner is named as on the top screen (LEFT HOOK), else TURN 5. D6: its number is the card key's (the TIME LOST number), never a second one | |
| **WATCH** | REVIEW deck screen (grey since D6, only when there is a clip): plays his video of the subject corner on the page; RACES' WATCH plays the race on the middle screen | |
| **P11 / ▲9** | REVIEW deck screen, key 0 (D6): where he finished and the places gained (▲), lost (▼) or held (=); outside a race the kind and the laps (PRACTICE, 10 LAPS) | |
| **FAILED** | AI RACE deck screen (D6): START reads FAILED over the reason in two words (SUMMARY, NO CAR, NO TRACK, UPDATE) for at least 6 s when the start backed out; the AI RACE key says FAILED too; a press tries again | |
| **QUIET** | SOUND deck screen (D6): the line under NIGHT (every sound lower, never louder) | ALL LOWER |
| **PREV CORNER** | REVIEW deck screen: the subject one corner back (the three cards and the page's own subject) | |
| **NEXT CORNER** | REVIEW deck screen: the subject one corner on | |
| **SELECT** | RACES (deck and top screen): turns ticking on; a race key then ticks instead of opening | |
| **CANCEL** | Ends RACES' select mode with nothing done; on the confirm screen, does not shut down, sleep or lock | DONE |
| **SHARE LAST RACE** | RACES deck screen, the first key right after a race (gold): shares that race on YouTube, as the page's SHARE | |
| **FIXING** | The RIG key's line while the fix it started runs | |
| **LAPS** | REVIEW deck screen (D5, at 5,3): the page's LAPS button, the laps screen at the whole lap | |
| **◀ DRIVE / DRIVE ▶** | REVIEW deck screen (D5, top right): the drive one older / one newer, through his last ten drives (restarts he abandoned on lap 1 are skipped); the top screen follows | |
| **SPEAKERS / HEADSET** | SOUND deck screen (D5): the line under SOUND saying where the sound goes, never the device's own name | ON REALTEK USB2.0 AUDIO, WINDOWS DEFAULT |
| **RESTARTING** | Paddock is coming back (the first 30 s after it went away); nothing to press | DASH OFFLINE |
| **OFFLINE** | Paddock has been away 30 s or more; an open deck screen adds PRESS HOME | DASH OFFLINE |
| **VOICE · KEY NEEDED** | TALK has no key yet; PASTE KEY on the RIG page's VOICE row puts it there | |
| **VOICE · OFF** | Voice is switched off | |
| **VOICE · NOT SIGNED IN** | Share by voice needs YouTube signed in | |
| **STARTING** | TALK is opening the microphone; LISTENING follows within a second or so | |
| **LISTENING** | TALK is hearing you (red on the key, with the seconds left) | |
| **THINKING** | TALK sent what it heard and waits for the plan | |
| **NO MIC · PLUG ONE IN** | Windows lists no microphone at all: plug in the headset | |
| **NO MIC · CHECK HEADSET** | A microphone is listed but would not open or gave no sound within 1.5 s (is the headset on?) | |
| **VOICE · NO RECORDER** | The recorder is missing from the PC: a rig fault, not the mic. Tell Claude | |
| **KEY WRONG · PASTE AGAIN** | The voice service refused the key; copy it again and press PASTE KEY | |
| **NO CREDIT · TOP UP** | The key's account has run out of credit | |
| **NO ANSWER · TRY AGAIN** | The voice service did not answer within 12 s | |
| **VOICE · BUSY · TRY AGAIN** | The voice service is busy for a moment; press TALK again shortly | |
| **VOICE · MODEL · NO ACCESS** | The key works but its account cannot use the voice model. Tell Claude | |
| **TOO QUIET · SPEAK UP** | TALK heard almost nothing; speak closer to the microphone | |
| **DRIVE · ...** | A plan from TALK: practice or AI race with car, track, layout; it starts in three seconds unless TALK is pressed (the key says CANCEL) | |
| **GET OUT / RESTART / AGAIN** | Plans from TALK: leave the car, restart the race, run the last AI race again | |
| **VOLUME · UP / DOWN** | A plan from TALK: the game volume | |
| **SPOTTER · ...** | A plan from TALK: the spotter's level | |
| **SHARE · LAST RACE / HIGHLIGHTS · LAST RACE / WATCH · LAST RACE** | Plans from TALK for the newest race | |
| **CANCELLED** | A TALK plan was stopped before it ran | |
| **NOT NOW · SESSION ON** | TALK will not start or restart a drive while a session is on | |
| **NOT SHARED / NOT PLAYED / NOT STARTED / NOT DONE** | A TALK plan failed when it ran | |
| **DIDN'T CATCH THAT** | TALK did not understand; the words after it are what it heard, in lower case (the one place lower case is allowed) | |
| **CANCEL / TRY AGAIN / KEY NEEDED** | What the TALK key itself says: stop the waiting plan, press to try again, no key yet. TRY AGAIN lasts 8 s, then the key says TALK | |

W29-B (2026-12-05): every word the guide uses, and the words the top screen says after a key press (the key messages in
`src/keymsg.cs`). Screen words are written in capitals as the screen shows them.

| Canonical name | What it is | Replaces |
|---|---|---|
| **START** | The AI RACE screen's big gold key: one press to the race car. After a quit, HOME's gold button says AGAIN | |
| **DAMAGE** | AI RACE screen: damage on or off for the drive (OFF · NOT SET when Paddock could not read it; the top screen says DAMAGE · NOT READ) | |
| **PRACTICE** | AI RACE screen: START stops in the practice car. Also the RACES tab and the review's kind of session | |
| **RANGE** | AI RACE screen: a fixed AI skill range (25-50, 50-75, 75-100), then back to Adaptive | |
| **AI LEVEL** | AI RACE screen: LOW, MEDIUM, HIGH. The top screen says NEXT AI RACE · 65 TO 75 | |
| **TARGET** | AC screen: the temperature the AC aims for | |
| **FIX** | RIG page's gold button, only when something is wrong. FIX IT is HOME's | |
| **SHARE** | Puts a race, its highlights or a lap on YouTube. The count shows when races are ticked (SHARE 3) | |
| **HIGHLIGHTS** | The short highlights video of a race (HIGHLIGHTS 2:28) | |
| **DELETE** | Sends a race to the trash. UNDO brings it back for a few seconds | |
| **UNDO** | Brings back what was just deleted | |
| **KEEP** | Keeps a practice or qualifying video for good | |
| **TALK OVER IT** | Records Peter's voice over a race. The deck shows TALKING 03:12 and STOP | |
| **TEST MIC** | RIG page: listens 2 seconds and says MIC OK · 34 %. It sends nothing anywhere | |
| **NEXT MIC** | RIG page: picks the next microphone, then back to Windows' own. With none: NO MIC · PLUG ONE IN | |
| **PASTE KEY** | RIG page's VOICE row: takes the voice key from the clipboard. KEY NEEDED opens RIG, where it is | |
| **NIGHT CHECK** | RIG page: what the 03:00 check found (OK, 2 FIXED, 1 FOUND, SKIPPED) | |
| **QUIET PC** | RIG page: ON while he races, Windows chores paused | |
| **MEDIAN** | REVIEW and RACES: his middle lap of the race. It sits beside FIELD | AVG |
| **FIELD** | REVIEW and RACES: the field's lap beside his MEDIAN | |
| **BEST** | REVIEW: his best lap, with the rank (20 OF 20) and the gap to the quickest (+1.748) | |
| **OPTIMAL** | REVIEW: his best bits joined into one lap. FASTEST is the quickest lap anyone set | |
| **CLEAN HERE** | REVIEW card: how often it happened in his clean laps (4 OF 11 CLEAN HERE) | |
| **INCIDENT** | REVIEW: INCIDENT · L2 · T3 is the lap and turn. RACES moments: INCIDENT +1x | |
| **NO RESULT** | RACES card: a session with no start, finish or lap time | |
| **LEAD · L10** | RACES moment: the lap he first led. REVIEW says LED FROM L10, or LEADER when he led every lap | |
| **DNF** | RACES: a race he left after the first lap. DNF · LAP 1 | |
| **DISK FULL** | RACES: the disk is nearly full. A gold FREE key deletes the oldest races already on YouTube | |
| **AHEAD / BEHIND** | Race screen: the gap to the car ahead (the big number when there is no delta) and to the car behind | |
| **YELLOW / DEBRIS / BLUE / RED / BLACK / WHITE / GRID** | Race screen: the flag chip. It stays as long as iRacing shows the flag | |
| **NOT DURING A SESSION** | HOME does nothing in a session, so it cannot cover the sim. W47-B: also every deck press that clicks in iRacing, restarts an app or moves big files, while a session is on | |
| **IRACING LOADING** | W47-B: the same presses while the sim is still loading (no session yet) | |
| **NOT IN AN OFFICIAL RACE** | W47-B: FRIENDS, its wheel and TALK's restart, skip, pause and friends in an official iRacing race | |
| **OPENING IRACING** | HOME is starting the apps. IRACING ON follows; IRACING DID NOT OPEN if it never came | |
| **IRACING ON** | HOME: the iRacing app is on the middle screen | |
| **IRACING DID NOT OPEN** | HOME: the app window never appeared | |
| **OUT OF THE CAR** | GET OUT worked | |
| **STILL IN THE CAR** | GET OUT held Esc but iRacing kept him in (amber) | |
| **STILL WORKING** | He pressed a key again while it was still running (amber). Wait; the press did nothing | |
| **DONE / NOT RIGHT NOW / DID NOT WORK** | The fallback words after a key: it worked, it cannot run now, it tried and failed | |
| **RESTARTED · IN THE CAR / RESTARTED · PRESS DRIVE** | RESTART finished; the second (amber) means DRIVE gets him in | |
| **PAUSED · PAUSE TO CARRY ON / RUNNING AGAIN** | PAUSE froze the race / carried on | |
| **BACK AT THE SPOT · TRY 3 · 9.82 · +0.21** | BACK TO SPOT: the try number, its time and the gap to his best try | |
| **TEST DRIVE ONLY** | SAVE SPOT and BACK TO SPOT only work in a Test Drive | |
| **IRACING NEEDS UPDATE · 1.2 GB** | A big iRacing update must come first; Paddock never downloads a big one | |
| **AI RACE LOADED · PRESS DRIVE** | The race loaded but he is not in the car | |
| **SKIPPING** | START's step while it skips practice and qualifying (SKIPPING 1/2, 2/2) | |
| **PADDOCK NOT RUNNING · PRESS HOME** | The bottom line when the top screen cannot reach Paddock | |
| **RESET CAR · WAIT** | The bottom line while the car stops | |
| **CANCEL · 3** | TALK key while a plan waits: counts 3, 2, 1. A press stops the plan | |
| **TRY · PRACTICE AT ...** | TALK's hint under LISTENING: one thing to say, from his own drives. Never spoken | |
| **SAY · GET OUT · VOLUME UP ...** | The same hint on the RIG page's VOICE row | |
| **WHICH · SPA · SPA 2023?** | TALK: two names fit. Say a longer name. Nothing starts | |
| **LEVEL NOT SET** | TALK: the AI level could not be set. The drive still goes | |
| **NOT WHILE DRIVING** | TALK RESTART with the car moving. Also the RIG page FIX in a session, and a REPLAY key while he drives | |
| **NOT IN A SESSION** | TALK pause and the pit words need a session | |
| **BUSY · TRY AGAIN** | TEST MIC: TALK is listening, so the test waits. The TALK key's own word is VOICE · BUSY · TRY AGAIN | |

TALK sounds: a high beep means TALK is listening and a lower beep means it stopped. In the car the PC does not speak: a high
beep then a higher one means understood, one low beep means failed. Out of the car the PC speaks.
