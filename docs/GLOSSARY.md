# Paddock glossary: one name per job

Rule (C1, 2026-12-03): **the word on the Stream Deck key wins.** The deck, the top screen, the add-on screens, the key messages
(`src/keymsg.cs`) and the guide all use the canonical name below, and never the words in the last column. Code names (`mydrive`,
`get-out`, `best-lap-car`, `quit-main`) may stay as they are; only words Peter reads must follow this table.
`tests/names-test.ps1` checks that every key title in `deck/layout.json` is in this table and that the replaced words do not
come back in what Peter reads.

The ways out are five different jobs, so they are five different words: **GET OUT** (of the car), **QUIT TO MENU** (out of
the session), **LEAVE** (the page with the end-of-day keys), **EXIT** (out of a screen or page: always bottom right),
**BACK** (inside a screen, one step back to its list; the key always says where to).

| Canonical name | What it is | Replaces |
|---|---|---|
| **HOME** | Wakes the rig and shows HOME on the top screen | RIG ON |
| **DRIVE** | The gold key: in the car in his last car and track, one press | SMART |
| **AI RACE** | The AI race screen: car, track, AI level, START | MY DRIVE, My Drive, CAR TRACK, AI LEVEL, LAST DRIVE |
| **OFFICIAL** | Opens iRacing's official race list for his series | |
| **FRIENDS** | The screen where a friend drives (name, car, track, wheel strength) | GUEST |
| **KIDS** | Locks keyboard, mouse and deck (the state is called Kids mode; KIDS then HOME unlocks) | KIDS MODE (as a key) |
| **AC** | The air-conditioner screen | |
| **MORE** | The deck page with the extra keys | |
| **GET OUT** | Out of the car (Esc held); the car must be stopped | |
| **RESET CAR** | The car back to the pits (iRacing's tow / reset) | TOW |
| **RESTART** | Starts the session again (practice or AI race) | RESTART RACE |
| **TO THE RACE** | Jumps an AI race weekend to the race session | RACE NOW |
| **PAUSE** | Pauses or carries on (AI race, Test Drive) | |
| **SAVE SPOT** | Remembers where the car is (Test Drive) | |
| **BACK TO SPOT** | Puts the car back at the saved spot (Test Drive) | |
| **LEAVE** | The deck page with QUIT TO MENU, SLEEP PC and SHUT DOWN PC | |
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
| **RACES** | His recorded races (videos and results) | VAULT, SESSIONS |
| **REVIEW** | Where the time went on the last drive | DEBRIEF, ANALYSIS |
| **RIG** | The rig's health and settings | |
| **EXIT** | Out of a screen or page, back to the keys; always bottom right (7,3) | CLOSE, Close, DONE (as a way out), GO BACK, EXIT MY DRIVE |
| **BACK** | Inside a screen only: one step back to its list; says where (BACK · ALL RACES, BACK · TO CONTROLS) | Close (on a card) |
| **THANKS** | Says thanks in the iRacing chat | |
| **AC COOLER** | The AC a step cooler | |
| **AC WARMER** | The AC a step warmer | |
| **LOCK** | Locks the PC (asks first) | |
| **QUIT TO MENU** | Leaves the iRacing session, back to iRacing's menu | QUIT |
| **SHUT DOWN PC** | Turns the PC off (asks first) | POWER OFF |
| **SLEEP PC** | Puts the PC to sleep (asks first) | |
