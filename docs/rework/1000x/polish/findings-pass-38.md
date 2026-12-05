# Findings pass 38 (2026-12-05 15:15, PC clock): every press he could make during the official session

Finder: Sonnet, read-only (code only; no GET, no command). Premise corrected first: HOME (rigon) does not close iRacing's results or dialogs; only LeaveToHome does, and only QUIT TO MENU reaches it (actions.cs:372/374). W44-A's word DIALOG OPEN · PRESS HOME (src/official.cs:241) therefore names a key that cannot fix it. `Official: 1` is read only by data.cs:838 (the recording); no guard reads it; skip, restart and to-the-race decide on CarIsAI and EventType: Test alone.

| Action | In an official race today | Should | Size |
|---|---|---|---|
| FRIENDS key (opens the screen, sends guest on) and every guest command | does it: friends mode on, the wheel set light and re-sent every 15 s (Guest.Tick `guest hold`, irdash.cs:2510-2543; ApplyWheel/SendForce guest.cs:480-502); guest next runs CmdGetOut (guest.cs:298) | refuse NOT IN AN OFFICIAL RACE | S |
| KIDS (key, voice, phone) | does it: locks the pit, chat and GET OUT keys (KidsAllows deckrules.cs:39-46) | refuse | XS |
| TO RACE once SessionState is 5 or 6 (the leader has finished) | "finish": quits (deckrules.cs:149-155, irdeck.cs:1533); stopped in the pits with a lap left, one press ends his race before his own flag | finish only after his own flag (state 6, or his car stopped after the checkered) | XS |
| QUIT TO MENU (key, voice, TO RACE finish) | does it: holds Esc, presses Quit, answers every question (CmdQuitMain actions.cs:332) | the deck path is already two presses on the QUIT page: left as is; voice quit keeps its 3 s window | – |
| DRIVE, AI RACE START, OFFICIAL while the sim is loading | does it: RigState.SessionOn needs the SDK (rigstate.cs:279-280); between the sim process starting and the SDK connecting, mdstart / ailevel start pass, DRIVE's GetInPlan says "start" once the START mark is 4 min old (deckrules.cs:23-28) and runs CmdTdSetup --launch (UI clicks over the loading sim), a second OFFICIAL runs OfMap (PlaceOnCentre over the loading sim); voice already treats "loading" as a session | refuse IRACING LOADING | S |
| GET OUT, RESET CAR, voice getout on the grid or parade (SessionState 2-3) | does it at once (a stopped car skips the 15 s wait, irdeck.cs:952, CmdTowBody 1241): out of the car before the green | refuse NOT BEFORE THE GREEN | S |
| SHUT DOWN, SLEEP | asks (CONFIRM), then quits the race | the CONFIRM note says it ends the race | XS, later |
| LOCK | asks, then locks Windows with the sim running | refuse NOT DURING A SESSION | XS |
| PAUSE | sends the Pause key, then says SIM DID NOT PAUSE | refuse NO PAUSE · OFFICIAL RACE | XS |
| RESTART key | says RESTARTING, then refuses ONLY AI RACES RESTART (irdeck.cs:1391) | check first, no early say | XS |
| Voice restart_race, skip | speaks "Restarting the race.", then the key refuses | refuse before speaking | XS |
| /api/do refusal in a session | KeyMsg "Not while a session is on." (irdash.cs:527, rigstate.cs:24): a sentence | NOT DURING A SESSION | XS |
| REPLAY press while driving | replay.cs:346 refuses with a bare 400: no word | a word on the top screen | XS |
| SKIP, TO RACE in practice or qualifying; SAVE SPOT, BACK TO SPOT; HOME; MY DRIVE, AI LEVEL start, RACES, OVERLAYS apply, Vault, KEEP (409 once the SDK is on); phone (in-car keys only, rp* off track); VOL, SPOTTER, SOUND, pit keys, THANKS, FUEL TO FINISH, SEAT, gallery | right | – | – |

Other findings: (6) at T-5 a moving car gets CAR STILL MOVING · 15 S and the chain stops (right, labelled) but nothing says stop and press again; in the pits or garage fine (Esc skipped when OnTrack is false, actions.cs:347); a dialog or news window over Home (or a stale results page) stops `register --dry` with a word pointing at HOME. Fix: OfMap closes the window with LeaveToHome's verified close (Close/Back hyperlink, the results' Back / X; actions.cs:490-495) and carries on; the word stays only when the close fails. (7) After the race with the sim gone and the results page open: HOME does nothing for it; QUIT TO MENU with no session reaches LeaveToHome but sits two pages deep. Fix: HOME out of a session calls LeaveToHome when the results page is open. (8) BEST LAP CAR (ctrl+c) in an official race: unknown effect, left alone.

Right: SKIP and TO RACE refuse in an official session before the race (irdeck.cs:1445); RESTART refuses (1391); SAVE SPOT / BACK TO SPOT check for a Test Drive first (spot.cs:46-55); HOME refuses in a session (2111); the plain OFFICIAL key says NOT DURING A SESSION; the add-on's QUIT-mode OFFICIAL needs r.test so it never quits a real race; overlay presets defer; ovapply, ovedit, racedelete, the Vault and share open are in GuardedDo; the phone allow-list; the 0.7 s repeat guard; QUIT's second key is not under the QUIT key's position.

## Lead's rulings
- W47-A (Sonnet, M, the irdeck side: src/irdeck.cs, guest.cs, kids.cs, actions.cs, official.cs, deckrules.cs, keymsg.cs): the refusals (FRIENDS/guest, KIDS, PAUSE, LOCK, GET OUT / RESET CAR before the green, RESTART's order, TO RACE finish after his flag), IRACING LOADING for DRIVE / OFFICIAL while the sim process runs without the SDK, OfMap closes a window over Home, HOME closes the results page out of a session, the words.
- W47-B (Opus, M, the irdash side and the add-on: dash/src/irdash.cs, rigstate.cs, replay.cs, voice.cs, deck-intro/plugin.html): `official` in the rig state, Guest.Do and Tick refuse in an official session, GuardDo/GuardRoute count a running sim process as a session, the /api/do label, the REPLAY word, voice restart_race / skip refuse before speaking, the FRIENDS screen gate (add-on 1.17.10).
- SHUT DOWN / SLEEP's note and BEST LAP CAR wait.
