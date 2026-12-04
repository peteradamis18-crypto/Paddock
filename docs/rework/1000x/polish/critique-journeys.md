# Journeys as Peter: where he still has to think, wait blind, press twice or finish by hand (2026-12-03)

Read-only critique; no code changed. Every claim checked in the code and in `irdeck.log`, not just the guide. Sources: `deck/layout.json`, `deck-intro/plugin.html`, `src/irdeck.cs`, `src/actions.cs`, `src/keymsg.cs`, `src/mydrive.cs`,
`src/testdrive.cs`, `src/official.cs`, `dash/src/keymsg.cs`, `dash/src/ailevel.cs`, `dash/www/app/shell.js`, `dash/www/app/pages/home.js`,
`docs/USER-GUIDE.md`, `docs/rework/1000x/audit-everything-else.md` and STATUS "## 1000x".

**Last night's two complaints**
- **SKIP is back.** It is at MAIN 3,2 (`layout.json:51`, `keys.map:18 skip-session=skip`).
- **RESTART: the restart itself works**, 9 times out of 9 last night (`irdeck.log`, 18:50 to 22:50).
- **Not fixed yet:**
  - At 18:53:47 the session restarted, then `go: the sim's green button never appeared` and Peter was left outside the car. The key said only "That did not work" (#3).
  - At 22:42:55 the refusal now has words ("iRacing not in front, press again"), but a second press fails the same way (#4).

## Ranked defects (worst first)

### 1. AI RACE START, SHUT DOWN, SLEEP and LOCK are silent on the top screen
- **Step:** journey 1 (AI RACE > START) and journey 7 (LEAVE > SHUT DOWN > YES).
- **Today:**
  - START sends `/api/do?c=ailevel&a=start`. irdash then runs `irdeck airace start` (`dash/src/ailevel.cs:118`).
  - `KeyId` is set only when a key copy reads `keys.map` (`src/irdeck.cs:270`), and `Say()` returns at once when `KeyId` is empty (`src/keymsg.cs:38`). So every `Say` in `CmdAirace` is thrown away: "Starting the AI race", "Opening iRacing first", "AI race stopped: ...", "iRacing update first" (`src/testdrive.cs:128,662,673,678,748`).
  - The deck jumps back to MAIN after 0.8 s (`plugin.html:677`). Peter then waits a minute or more with nothing on the deck or the top screen. If it fails he only hears a beep.
  - `CmdAirace` never calls `MdPhase`, so HOME's gold button (H1) does not follow it either.
  - The same hole hits the CONFIRM screen. The PC power step runs through irdash too (`src/irdeck.cs:1754`). If iRacing will not quit (car still rolling after 15 s, `actions.cs:299`), the deck shows "SHUTTING DOWN" for 2.5 s (`plugin.html:1644,1675`) and closes, and the PC stays on with nothing said.
  - The AI RACE in-session keys `mdgetout` and `mdtow` and the Friends keys also go through irdash and are just as silent.
- **Should be:** every press through irdash speaks like a key exe: "Starting · GR86 · Road Atlanta", then "In the car" or the reason in red.
- **Fix:**
  - `irdeck` accepts `--key <id>`, which sets `KeyId`, before the verb (`src/irdeck.cs` Main).
  - irdash passes it everywhere it starts irdeck for a deck press: `dash/src/ailevel.cs:118` (`--key ai-race`), the confirm/power path and the guest and mydrive `/api/do` runners.
  - `CmdAirace` writes `MdPhase` ("setup", "loading", "joining", "failed") so HOME's button shows the step.
  - CONFIRM waits for the power result and shows NOT DONE with the reason.
- **Test:**
  - `tests/keymsg-test.ps1`: `irdeck --key ai-race airace start --dry` against a pretend irdash must post one `/api/keymsg?key=ai-race`.
  - `tests/deck-airace-test.ps1`: a `wait` line within 1 s of START.
  - `tests/deck-confirm-test.ps1`: a pretend power refusal turns the screen to NOT DONE, not SHUTTING DOWN.

### 2. The gold DRIVE starts a lonely Test Drive, and then TO THE RACE is a dead end
- **Step:** journey 1, sitting down cold.
- **Today:**
  - With nothing loaded, DRIVE runs `MdStart`, which is a **Test Drive** with the AI RACE screen's car and track (`src/irdeck.cs:630-641`, `src/mydrive.cs:2,13,472`). HOME's gold DRIVE does the same.
  - In that Test Drive, TO THE RACE answers "Test Drive has no race" (`src/irdeck.cs:1341`).
  - To actually race he has to press LEAVE > QUIT TO MENU > EXIT > AI RACE > START > TO THE RACE: six presses over three pages, after a press that did the wrong thing.
  - The log shows he no longer uses the deck to start an AI race: the last `airace start` from the deck was 2026-11-15 and it failed on iRacing's "Download 23 KB". Last night's VIR races were started by hand in the iRacing app.
- **Should be:** one gold press gets him to what he last did. If his last drive was an AI race, DRIVE starts an AI race. In a Test Drive, TO THE RACE turns it into the AI race with the same car and track. It finishes the job instead of refusing.
- **Fix:**
  - `mydrive.cs` stores `lastKind` (td or ai) when either start succeeds.
  - `SmartGetIn` picks `CmdAirace start` when `lastKind=ai`.
  - `DeckRules.ToTheRacePlan` returns `airace` for a Test Drive; `CmdToTheRace` then does QuitMain and then `CmdAirace start`.
  - The DRIVE subtitle on HOME names which kind it will start ("AI RACE · GR86 · Road Atlanta").
- **Test:**
  - `tests/deck-behaviour-test.ps1`: `to-the-race --fake 0:Practice 0 0 1` gives AI RACE, not the refusal.
  - `smart --dry` with `lastKind=ai` gives the plan "airace".
  - `tests/home-test.ps1` checks the subtitle.

### 3. RESTART restarts the session but can leave him out of the car, and calls that a failure
- **Step:** journey 2 (and 6).
- **Today:**
  - `CmdRestartRaceBody` logs "the session started over" and then calls `CmdGo` (`src/irdeck.cs:1245-1247`).
  - At 18:53 `CmdGo` waited 40 s for a green button that never came (`irdeck.cs:766`). The return code was 1, the log line matches no `SayTable` row, so the top screen said the generic "That did not work" (`keymsg.cs:141`). Peter's "restart session doesn't even work" fits this exactly: the session had in fact restarted.
  - At 22:36 it took 3 GO presses (40 s), all silent.
- **Should be:** after a restart, the screen says "Session restarted" at once. Then either "In the car", or "Restarted · press DRIVE" in amber, never "did not work". GO is retried with a fresh look at the sim's screen.
- **Fix:**
  - In `CmdRestartRaceBody`, `Say("ok","Session restarted")` as soon as `restarted()` is true.
  - If `CmdGo` fails, run `SmartGetIn()` once more (it also handles a loading screen). Then fall back to `Log("restart: NOT in the car yet")`, which already maps to "Session restarted, press DRIVE" (`keymsg.cs:61`), and return 0, not 1.
  - Look at `fail-go.png` from that moment: a race restart may go to a grid with no Drive button.
- **Test:** `tests/deck-behaviour-test.ps1` with a pretend restart whose GO fails must say "Session restarted" and then "press DRIVE", with no beep.

### 4. "iRacing not in front, press again": the second press fails the same way, and GET OUT and QUIT never retry
- **Step:** journey 2 and 6, whenever a window on another screen has the keyboard.
- **Today:**
  - `FocusSimFor` asks for 3 s but deliberately never pushes harder (`src/irdeck.cs:692-705`). While another window holds the focus, every press gets the same answer, so "press again" is advice that does not work.
  - GET OUT (`irdeck.cs:839`) and QUIT TO MENU (`actions.cs:302`) still call `FocusWindow` once, without the 3 s retry.
  - QUIT TO MENU is also run by SKIP in a Test Drive, by RESTART's fallback and by SHUT DOWN.
- **Should be:** a deck press for iRacing **is** Peter's request to bring iRacing forward. It should win in one press.
- **Fix:**
  - One `BringSimForward()` used by every key that clicks or sends keys to the sim: retry with `AttachThreadInput` to the foreground thread, then `SwitchToThisWindow`.
  - If it still fails, ask irdash to do it. irdash is long-running and can take the foreground through a registered hotkey or `AllowSetForegroundWindow` granted to irdeck.
  - The words become "iRacing behind another window" only after all of that.
  - GET OUT and QUIT use the same call.
- **Test:** a new `tests/focus-test.ps1` (offline, Notepad as the foreground window and a pretend sim window): the pretend sim is in front within 3 s in 10 of 10 runs. Also a grep check that no key path calls a bare `FocusWindow(SimWindow())`.

### 5. Official racing still ends at the mouse
- **Step:** journey 1, official race.
- **Today:**
  - OFFICIAL only opens iRacing's Official page (`src/official.cs:56-60`). Registering needs a mouse click in the iRacing app.
  - `official register` exists only with `--dry` and says "that key is not built yet" (`official.cs:72`).
  - HOME already knows his series and the next start, and `/official` has the data.
- **Should be:** an OFFICIAL deck screen that lists the next three races of his series, one key each, with a big REGISTER. His press is his yes. When the session loads, DRIVE (or auto-join) puts him in the car.
- **Fix:**
  - An add-on screen `official` in `plugin.html`, fed by `/official`.
  - `official register <id>` built on the controls the `--dry` path already finds, with the `testdrive.cs` UI rules (verify the dialog, only on-screen rows).
- **Test:**
  - `tests/deck-screens-test.ps1` renders the screen from a fixture.
  - An offline UI-map test checks that `register --dry` finds exactly one Register control per row.
  - A live check by the lead with Peter's yes.

### 6. After a race, REVIEW needs a mouse
- **Step:** journey 3.
- **Today:**
  - The REVIEW key only opens the page (`dash debrief`).
  - The cards, SHOW ME, WATCH and MORE DATA are top-screen buttons.
  - The guide's "deck's REVIEW arrows" (USER-GUIDE.md:210) do not exist: `SCREENS` has no review screen, and `plugin.html:1697` says the ANALYSIS screen is gone.
- **Should be:** REVIEW opens a deck screen as well: keys 1, 2 and 3 (the corner cards, with the time lost on each key), WATCH and SHOW ME for the chosen card, NEXT and PREV corner on the laps view, and EXIT.
- **Fix:** a `review` Screen class in `plugin.html` that sends the page's own actions through `/api/nav` and `/api/do`; `dash/www/app/pages/review.js` accepts them.
- **Test:** `tests/deck-screens-test.ps1` (keys drawn from a pretend `/review`); `tests/review-card-test.ps1` (a deck "card 2" press opens card 2 on the page).

### 7. Rig Doctor's FIX is a top-screen click; the RIG key only looks
- **Step:** journey 6.
- **Today:**
  - The RIG key paints the dot and opens the page (`plugin.html:1225-1240`).
  - FIX lives on the RIG page (USER-GUIDE.md:218) and FIX IT on HOME. Both need a mouse.
- **Should be:** when the dot is amber or red, a RIG press opens the page **and** runs the fix. The key then reads CHECKING, then ALL GOOD.
- **Fix:** in `Rig.open()`, if `this.d.bad + this.d.warn > 0` and not driving, also call `RigDoctor.press()`, which already exists (`plugin.html:459`).
- **Test:** `tests/deck-screens-test.ps1`: a RIG press with a bad pretend doctor sends the fix request; with a good doctor it sends only the nav.

### 8. Pit keys look the same on and off; FUEL TO FINISH says only "Sent"
- **Step:** journey 2.
- **Today:**
  - TIRES and FAST REPAIR toggle from `PitSvFlags` (`src/irdeck.cs:1383-1406`). The new state shows on the top screen for 4 s ("Pit: fast repair on"), but the key picture never changes, so mid-race he cannot glance at it.
  - FUEL TO FINISH sends `#autofuel` and the top screen says "Sent" (`keymsg.cs:82`): no amount.
  - Card P1 is queued.
- **Should be:** key art that is gold when a service is set. FUEL says "Fuel to finish · 22.4 L" (the fuel line already has the number).
- **Fix:** P1: stream `PitSvFlags` and `PitSvFuel`, and make TIRES, FAST REPAIR and FUEL add-on keys (live art) instead of static exes; `chat say #autofuel` logs the amount irdash computes.
- **Test:** `tests/deck-render-test.ps1` renders both states from a pretend `PitSvFlags`; `tests/keymsg-test.ps1` checks that the fuel line carries a number.

### 9. SKIP and TO THE RACE are near-twins, and SKIP ends a Test Drive from MAIN
- **Step:** journey 2 and 4.
- **Today:**
  - In an AI weekend both keys skip (SKIP by one session, TO THE RACE all the way). He has to remember which is which.
  - In a Test Drive, TO THE RACE refuses, but SKIP silently quits to the menu (`src/irdeck.cs:1276`). That breaks the guide's rule that keys which end things live on LEAVE (USER-GUIDE.md:8).
- **Should be:**
  - SKIP is labelled NEXT / SESSION.
  - In a Test Drive both keys do the same useful thing (#2: become the AI race), or both refuse with "QUIT is on LEAVE". Neither ends anything.
- **Fix:** `CmdSkip`'s Test Drive branch follows `ToTheRacePlan`; the SKIP label in `deck/layout.json:51` becomes ["NEXT", "SESSION"]; `tools\deck-render.ps1` redraws it.
- **Test:** `tests/deck-behaviour-test.ps1`: `skip` on a pretend Test Drive never calls QuitMain; `tests/deck-layout-test.ps1` checks the label.

### 10. The corner trap is half fixed: a doubled EXIT opens RIG
- **Step:** journey 6 (MORE and LEAVE, and any add-on screen).
- **Today:**
  - MAIN 7,3 is RIG, an add-on opener (`layout.json:60`).
  - EXIT on MORE and LEAVE is a native Stream Deck page key, so the add-on's 0.8 s deaf time (`plugin.html:36`) never starts. Only `switchTo` and `back` set `switchedAt` (`plugin.html:297,1837`).
  - A repeat that lands 0.8-1 s after an add-on EXIT also gets through (CLAUDE.md rule 6: repeats can come up to 1 s apart).
  - The top screen then jumps to RIG.
  - The comment "no opener sits at 7,3 any more" (`plugin.html:1656`) is wrong for MAIN.
- **Should be:** nothing ever sits under EXIT on MAIN.
- **Fix:** move RIG to the empty MAIN 7,2 (`layout.json`), and/or record `appearedAt` on an opener's `willAppear` and ignore its `keyDown` for 1.1 s. Set `SWITCH_DEAF_MS` to 1100.
- **Test:** `tests/deck-layout-test.ps1` fails if MAIN has any key at `exitAt`; in `tests/deck-harness.ps1`, a `keyDown` 900 ms after `willAppear` is ignored.

### 11. Words that send him to a key that does not exist, or to Claude
- **Step:** all journeys.
- **Today:**
  - "iRacing wants a big update first (...). Ask Claude." and "iRacing's download failed (...). Ask Claude." (`keymsg.cs:116-117`): there is nothing he can press.
  - "iRacing updated but did not start. Press AI RACE again." (`keymsg.cs:118`): AI RACE only opens a screen; START is the key.
  - "Rig off · press RIG ON" (`home.js:277`): no deck key is called RIG ON; it is HOME.
  - "Paddock is not running. Press HOME on the deck." (`shell.js:32`): during a session HOME refuses (`irdeck.cs:1819`) and only says "Not right now" (`keymsg.cs:141`).
  - "GET OUT · car must be stopped" on the AI RACE session view and on Friends (`plugin.html:797,411`): GET OUT now waits by itself.
  - "Car still moving, press again" (`keymsg.cs:23`) comes after a 15 s wait, but the guide says these keys wait for the car.
- **Should be:**
  - Every word names a real key, or nothing.
  - A big update becomes a CONFIRM screen: "UPDATE iRACING · 1.2 GB" > YES. His press is the yes that the no-downloads rule needs.
  - HOME in a session says "In session · after the drive".
- **Fix:** the strings above. CONFIRM gets a `download` kind that answers through `airace cap`.
- **Test:** extend `tests/copy-lint`: any capitalised key word in `keymsg.cs`, `plugin.html` or `app/` text must exist in `deck/layout.json` labels or add-on screen labels; ban "Ask Claude" in user text.

### 12. RACES on the deck: two different jobs per card, and three presses to share the last race
- **Step:** journey 3.
- **Today:**
  - Each race is two keys: the picture opens it, the name ticks it. A hint key has to explain this ("PICTURE OPENS · NAME TICKS", `plugin.html:1546`).
  - Sharing the race he just drove takes RACES > picture > SHARE.
- **Should be:** one key per race (a press opens it), and ticking only after SELECT. Right after a race, the RACES opener says LAST RACE, and the first key on the screen is SHARE LAST RACE.
- **Fix:** `Races.card()` and `build()` in `plugin.html`; the opener art in `keyIcon`.
- **Test:** `tests/deck-races-test.ps1`: a card is one key that opens; a tick works only in select mode; a new race gives the SHARE LAST RACE key.

### 13. The end of a race takes four presses on two pages
- **Step:** journey 3.
- **Today:** after the flag: GET OUT, LEAVE, QUIT TO MENU, then REVIEW. QUIT already waits for the car and clears iRacing's results window (`actions.cs:290-331`).
- **Should be:** after the checkered flag, TO THE RACE (MAIN 3,1, under his hand) means FINISH: quit to the menu and open REVIEW. One press.
- **Fix:** `DeckRules.ToTheRacePlan` returns `finish` when the session is a race and `SessionState` is checkered or cool-down; `CmdToTheRace` then does `CmdQuitMain` and `/api/nav?to=review`.
- **Test:** `tests/deck-behaviour-test.ps1`: `to-the-race --fake` with a checkered race gives FINISH.

### 14. The guide and the code disagree (Peter reads the guide)
- **Press twice:**
  - Line 5 says "No key asks you to press twice", yet lines 8 and 65-74 describe the CONFIRM screens.
  - Line 97 says "DELETE FROM PC: press twice", but the deck deletes in one press with UNDO (`plugin.html:1417-1432,1577`).
- **SHARE:** line 96 says the deck SHARE "Opens YouTube's upload page ... drag the file". It now uploads by itself (`raceshare`, `plugin.html:1409-1415`; live 23:07).
- **Stale page notes:**
  - Line 161: "HOME is being rebuilt: for now it says so".
  - Lines 164-165 describe RIG twice.
  - Line 167 names "VAULT and PERFORMANCE keys" that do not exist.
- **Replay:** line 155 says camera group, hide UI and My last incident are "still being finished", but they are built (`dash/src/replay.cs:415-469`).
- **REVIEW and VIDEO:**
  - Line 210 describes "deck's REVIEW arrows", which do not exist (#6).
  - Line 290 sends him to an analysis "VIDEO page"; line 270 says that page is gone.
- **Page-change guard:** line 9 says the deck ignores presses after any page change. That is only true for add-on screens (#10).
- **Fix:** rewrite these lines in `docs/USER-GUIDE.md` as labels, as the race-screen part already is.
- **Test:** `tests/guide-lint` (new): every bold key name in the guide exists in `layout.json` or `plugin.html`.

### 15. Small waits with no feedback, and messages hidden behind other messages
- RESTART's silent retry clicks at 22:50 (20 s, three Prev clicks) said nothing after "Waiting for the car to stop". It should add "Restarting…" when the first Prev is clicked (`irdeck.cs:1228`).
- The banner shows only one line, in a fixed order (`shell.js:381-385`):
  - The tow line "Reset car · waiting for the car to stop" covers any other key's refusal while a tow waits.
  - Kids mode covers every key line.
  - It should show the newest key line over the tow line for its 8 s.
- In the CONFIRM screen the first second ignores presses (`plugin.html:1657`), but the count starts at 5, so YES really has 4 s. The count should start after the deaf second.
- **Test:** keymsg and shell tests with stacked states.

## Keep: already one press or automatic (verified in code or log)
- **Power on:** the logon task runs `rigon --boot`. Stream Deck comes first and gets the machine to itself, then irdash, wheel, ButtKicker, SimHub, overlays, CrewChief, and the iRacing app on the middle screen (`irdeck.cs:1814-1857`). The deck opens on MAIN (`DeckProfile.SetCurrentToMain`).
- **The intro** plays at boot, any key skips it, and it never stays longer than 15 s (`plugin.html:1802-1831`).
- **DRIVE when a session is loaded** gets in, or waits up to 150 s for a loading session ("iRacing is loading · getting in when ready"), and opens iRacing first if needed (`irdeck.cs:600-647`). The gold key is right once a session exists.
- **GET OUT, RESET CAR, RESTART, SKIP, TO THE RACE and QUIT TO MENU** wait up to 15-20 s for a rolling car instead of refusing. One press each, guarded against the deck's doubled presses (named mutexes, DeckGuard).
- **RESTART** restarts an AI session in one press (9 restarts last night), confirms iRacing's own question, and re-clicks a Prev that did not land (`irdeck.cs:1225-1248`). In a Test Drive it tows to the pits and puts him back in.
- **TO THE RACE** from practice or qualifying hops sessions to the race and puts him in the car (`irdeck.cs:1354-1381`).
- **QUIT TO MENU** quits, confirms every question and clears iRacing's results window back to Home (`actions.cs:290-331`).
- **Refusals** show in red for 8 s with their reason (D1, `dash/src/keymsg.cs:49`). Kids mode says "Kids mode is on" to every blocked key.
- **The race screen** takes over by itself when he drives and gives HOME back 5 s after.
- **RACES:** SHARE uploads in one press, cut, titled and chaptered (live 23:07, 22 s). DELETE is one press with UNDO.
- **The Rig Doctor** starts CrewChief and the ButtKicker software by itself (STATUS 23:37).
- **SHUT DOWN and SLEEP** quit iRacing first, stop auto-cool's AC, and bring the deck back on MAIN (`irdeck.cs:1759-1767`). The CONFIRM screen closes itself if nothing is pressed.
- **KIDS** locks in one press and unlocks with KIDS then HOME. VOL and SPOTTER are instant taps. AI RACE remembers the car, track and level.
- **Friends EXIT** puts Peter's wheel back even if the session closed first.
