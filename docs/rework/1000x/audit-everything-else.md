# Audit: everything except the race screen (2026-12-02)

Peter said tonight: "everything is broken... the UI sucks... structurally broken". This audit covers the whole product except the in-car race screen, which has its own audit (`audit-race-screen.md`). It changes no code.

- I read the top-screen pages and the data paths myself.
- The Stream Deck, irdash-formatter, open-items and test-coverage sections come from three helper read-throughs. I re-checked their key lines: `cuts.cs:170-173`, `v2/core.js:21-29,44`, `deck/layout.json:3,60-74`, `build-deck.ps1:77` and `src/irdeck.cs:1358-1377`.

**Severity:** 3 hurts Peter during a race or in the minutes around one. 2 is visible every day and makes the product feel cheap or broken. 1 is polish.

**What is live.** irdash serves the shell `dash/www/app/index.html`. The `page=v2/` line in `irdash.ini` is remapped to `app/` at `irdash.cs:1894`.
- The shell has four doors (`app/shell.js:25`): HOME, RACES, REVIEW and RIG.
- Old v2 pages still run inside it in iframes:
  - the race screen (`shell.js:228`)
  - Friends mode, `v2/guest.html` (`shell.js:307`)
  - REVIEW > MORE DATA, `v2/workbench.html` (`review-more.js:17`)
  - RIG > MORE, `v2/perf.html` (`rig.js:142`)
  - from that, the old Sessions library `v2/sessions.html` (`v2/perf.js:316`)
- `docs/ARCHITECTURE.md` is stale. It still says the page is `v2/` and that `vault`/`official` are 0, but `irdash.ini:63-64` has both at 1.

---

## 0. Problems that run through the whole product

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| **Two front-ends and two design systems ship side by side.** The shell uses `app/design.css`: bg `#050505`, gain `#4CD07D`, a 20 px minimum. The v2 frames use `v2/theme.css` (bg `#060606`, gain `#2fe07a`) plus their own colour literals: 26 in `guest.css`, 47 in `workbench.css`, 30 in `perf.css`, 80 in `style.css`. RIG > MORE even has a blue "identity band" (`theme.css` `--id-perf-bg: #0d1420`, `perf.css:20`). | `app/design.css:11-16`; `v2/theme.css:3-19`; `v2/perf.css:20` | 2 | One token set and one component kit. SimHub, Garage61 and broadcast graphics packages never mix two palettes on one screen. |
| **Text far under the product's own size rule inside the live frames.** `design.css:8-9` says seat pages never go under 24 px and lean-in pages never under 20 px. RIG > MORE uses 11-15 px all over (`perf.css:13,16,23,32,35,45,52,71,82,86,91,107,108,112`). Friends mode labels are 14-16 px (`guest.css:6,7,9,33`). `design-lint-test` only polices `app/`. | as listed | 2 | Fixed type scale, enforced everywhere, sized for the viewing distance. |
| **Many lap/delta formatters with different outputs.** The shell has one correct helper (`app/lib/format.js:10-22`: `1:33.832`, `+0.123`, U+2212 minus, guards the 60.000 carry). The v2 pages have their own: `fmtLap` (`v2/core.js:21`) has no carry guard and drops the minutes under 60 s, and `fmtDelta` (`core.js:26-29`) defaults to **2 decimals** and shows zero as `+0.00`. The pages keep adding their own as well: `review.js:30` `secs()` (2 dp + " s"), `review.js:32` `lap1()` (tenths), `guest.js:125` `fmtTenths` (tenths, no carry guard), `races.js:52` `mmss` (rounds) vs `race.js:456` `clock` (floors), `review-progress.js:52-53,146` (`toFixed(2)` and `toFixed(3)` in the same page). | as listed | 3 | One timing formatter. Laps are always `m:ss.fff`, lap deltas always ±0.000, race gaps ±0.0, used by every surface. |
| **Two clocks.** `Fmt.when`/`whenRel` is pinned to `America/New_York` (`format.js:31`). The shell date (`shell.js:392`), HOME (`home.js:30-37`), REVIEW `day()` (`review.js:39-44`) and RIG (`rig.js:106`) use the PC's local time. `review-progress.js:20` says it uses New York. The same race can carry two different days or times on RACES and REVIEW whenever the PC zone is not New York. | as listed | 2 | One zone: the PC's. |
| **Three "no value" marks.** `–` en dash in `format.js:5`, `—` em dash in RIG (`rig.js:33,36,123,130,131,244`), and `–:––.–––` in `core.js:22`. | as listed | 1 | One placeholder glyph. |
| **Pages parse the engine's English back into numbers.** REVIEW regexes numbers out of review.cs sentences (`review.js:64-67`, `unitOf`/`whatShort`). RIG regexes "Likely cause:" (`rig.js:87-88`) and "still being processed" (`rig.js:101`) out of the perf text. If an engine sentence is reworded, the label silently turns into "NO SINGLE CAUSE" or vanishes. | as listed | 2 | The engine sends structured fields (phase, metres, km/h, cause id). The view chooses the words. |
| **Units.** The v2 `Units.metric` defaults to **true** (`v2/core.js:44`). Peter's iRacing is imperial (`review.cs:36` `DefaultUnits="imperial"`), so v2 frames show km/h and litres until a frame arrives. Units are also hard-coded: mph/gal in `coach.js:46-47` and `rawdata.js:116,252`, °F in `rig.js:244`, km/h on the phone (`phone.cs:428`). | as listed | 2 | One units switch, read once from `DisplayUnits`, honoured by every page. |
| **Dead code shipped and still reachable.** The old HOME `v2/index.html` (63 lines, loading `home.js`, `brief.js`, `debrief-v4.js`, `mydrive.js`, `intro.js`) is opened by `?demo=` (`irdash.cs:2996`). Old `sessions.html` is a second race library reachable from RIG > MORE (`perf.js:316`). `coach.html`, `rawdata.html` and `sessionreview.html` are reachable only from other v2 pages. | as listed | 2 | One library, one review, everything else deleted. |

---

## 1. HOME (`app/pages/home.js`, 377 lines)

**What it shows:** a 720 px analog clock as the hero (`home.js:138`); NOW/NEXT on the left; MY RACES on the right (last 3 drives) with an after-drive card; a RIG line; one gold button (RIG ON / DRIVE / START).

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| The hero is a decorative clock. The data around it is thin. irdash already sends name, number and **PB per track** (`home.cs:64-72`, `pbs[]`), but HOME reads only `home.last` (`home.js:148,267`). No PB is shown, not even for the track of the next race. | `home.js:138`, `home.cs:65-72`, `home.js:267` | 2 | Garage61 and iRacing's own home put "your best here" and recent form next to the next event. |
| The after-drive card is one line, e.g. "Race · P3 from P9" (`home.js:206-208`). It has no best lap vs PB, no iRating/SR change and no incidents. REVIEW computes an iRating estimate (`review.js:47-52`), but HOME does not show it. | `home.js:206-208` | 2 | A post-race summary tile: finish, Δpos, best vs PB, inc, iR/SR delta. |
| MY RACES rows show track, day and place only. They carry no car and no lap time (`home.js:214-216`). | `home.js:214-216` | 1 | Track · car · P · best lap. |
| DRIVE from HOME **polls /mydrive**: 24 × 250 ms, then up to 300 × 1 s (`home.js:322,335`). It uses raw `fetch` (`home.js:309`), not the shell's connection. The header says "Nothing here polls" (`home.js:9`). If it fails, it shows a sentence that sends Peter to "MY DRIVE", a name that exists nowhere on the deck: the key is "AI RACE" (`home.js:326`; `deck/layout.json` MAIN 0/2). | `home.js:9,309,322,326,335` | 3 | One press either works or says "FAILED · <step>" with a RETRY on the same button. The state comes from a push, not a poll. |
| Sentences remain: "Next race you can join" (`:184`), "No series race this week" and "No race schedule yet" (`:185`), "Loaded at 18:15" (`:180`), "Rig off · press RIG ON" (`:237`). The Doctor's own sentences are shown unedited and exempted from the copy lint on purpose (`:238,242`). | as listed | 2 | Label and value: "NEXT · 19:00 · Sebring", "RIG · DECK OFF". |
| The countdown readout "NEXT GREEN FLAG 0:12:33" is h:mm:ss (`home.js:28`). `Fmt.dur` elsewhere writes "1 h 02" (`format.js:28`). | as listed | 1 | One duration style. |

## 2. RACES (`app/pages/races.js`, 632 lines)

**What it shows:** a storage bar, tabs (Races / Practice & qualifying / All), a grid of cards (thumbnail, when, track, facts, YouTube state), and an open card with markers, Share, Watch, Talk over it and Review.

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| **A race card has no result.** `facts()` lists car, duration, laps, best lap and **file size** (`races.js:108-115`). Finish position, start, field size, incidents and iR/SR change are on no card and not in the open card either (`races.js:337-342`). The page reads as a video file manager, not a racing logbook. | `races.js:108-115,337-342` | 3 | iRacing results and Garage61 lead with P, Δpos, iR, inc and best lap. File size belongs in settings. |
| Empty states and toasts are sentences: "No races yet. Every race longer than 5 minutes lands here by itself." (`:266`), "YouTube is not signed in yet. Sign in once, then press SHARE and the race goes up by itself." (`:308`), "Playing on the middle screen." (`:519`), five "Not while a session is on. … after the session." lines (`:469-473`), and "The dashboard is not answering. What you see may be out of date." (`:14`). | as listed | 2 | "NO RACES", "YOUTUBE · SIGN IN", "LOCKED · IN SESSION". |
| The page header is about storage and YouTube settings: "x GB in trash · Empty now", "Uploads are private · Make public", "YouTube titles" (`races.js:20-31`). Peter's first look lands on housekeeping. | `races.js:20-31` | 2 | Housekeeping lives in a settings sheet, and the list is the hero. |
| YouTube is the one admitted dead end. Sign-in was never completed, no SHARE has ever happened (STATUS.md:139-145), and every SHARE press is blocked behind it. | STATUS.md:145 | 2 | Finish the one-time setup with Peter once, or hide SHARE until it is done. |
| The "Waiting to share" and "With commentary: ready (sync may be off by 0.6 s)" lines put raw engine state in front of Peter (`races.js:89-92`). | `races.js:85-96` | 1 | One state chip. |
| Marker times are rounded with `mmss` (`races.js:52`). The race screen floors them (`race.js:456`). | as listed | 1 | Floor, always. |

## 3. REVIEW (`review.js` card, `review-laps.js`, `review-progress.js`, `review-more.js` > `v2/workbench.html`)

**What it shows:**
- **Card:** track, car, type and day; the result line; a map; up to 3 corner cards; a NEXT TIME plan; buttons MORE DATA, SHOW ME and WATCH.
- **Laps screen:** a lap list and traces.
- **Progress band:** a best and average trend.
- **MORE:** the old workbench in a frame.

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| **Precision changes from screen to screen.**<br>- Corner losses: 2 dp "0.31 s" (`review.js:30`), already rounded at the source (`review.cs:1020` `F(med,"0.00")`).<br>- Race pace: **tenths** "1:34.1" (`review.js:32-37,90`).<br>- Lap deltas on the laps screen: 3 dp **plus** " s" (`review-laps.js:359`).<br>- Progress: `toFixed(2)` (`review-progress.js:52-53`) then `toFixed(3)` (`:146`).<br>- Workbench `sgn`: 3 dp, zero shown as "±0.000".<br>The same 0.3 s can be written four ways in one door. | as listed | 3 | MoTeC and Garage61 use ±0.000 for lap deltas and m:ss.fff for laps, everywhere. |
| Words are rebuilt from the engine's sentences with regexes (`review.js:64-83`). When a sentence carries no number, the card says "NO SINGLE CAUSE" or "Watch both laps" (`:67,75`). | as listed | 2 | Structured phase and metric fields from review.cs. |
| Sentences remain:<br>- "Your average 1:34.1 · the field 1:34.8 · 19 cars" (`review.js:90`)<br>- "Lap 7 1:34.424 against your best here (6 Nov) …" (`review-laps.js:356-358`)<br>- "Turn 5: lost 0.31 → 0.22 s over three sessions" (`review-progress.js:52-53`)<br>- "… s since 6 Nov" in a `<p>` (`:146`)<br>- "Drive one full lap and the traces show here." (`review-laps.js:324`)<br>- "The traces would not load. Press the lap again." (`:181,192`)<br>- "No lap is open. Pick a lap on the REVIEW screen, then press MORE DATA." (`review-more.js:54`)<br>- "Could not read this session. Press HOME and try again." (`:68`) | as listed | 2 | Labels: "AVG 1:34.112 · FIELD 1:34.803 · 19". |
| WATCH is often a disabled button reading "Watch · no clip" (`review.js:209-210`). It is there whenever the recorder kept no clip, so it promises something it cannot do. | `review.js:209-210` | 1 | Hide it when there is no clip. |
| The iRating figure is labelled "(estimate)" (`review.js:50`). | `review.js:50` | 1 | Show the real figure when official data is on (`official=1`), else nothing. |
| MORE DATA drops into the old workbench: its own palette (47 colour literals), 20 px type, its own `fmt`/`sgn` (`workbench.js:54-56`). It feels like a different product inside the REVIEW door. | `review-more.js:17`, `workbench.css` | 2 | One visual system. |

## 4. RIG (`app/pages/rig.js`, 292 lines) and RIG > MORE (`v2/perf.html`, `sessions.html`)

**What it shows:** a ready line; 4 app rows (iRacing, Stream Deck, Spotter, Overlays); last night's check; LAST RACE fps; QUIET PC; AC; START-UP SOUND / MIC switches; MORE.

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| **The rig status ignores half the rig.** irdash's health list has only deck, iRacing UI, sim, CrewChief and irdashies (`irdash.cs:1778-1784`). There is no **SimHub** (it drives the DF-8 flag lights Peter wants LOUD), no Simucube tuner, no ButtKicker. "Rig ready" can show while the flag box is dead. | `irdash.cs:1778-1784`; `rig.js:3-4,22-43` | 3 | A pre-flight check covering every device the driver relies on (SimHub's own device list; a broadcast rig's "all green" board). |
| Fault text is a sentence, for example "Stream Deck is not running" (`rig.js:50`), "Checking the rig…" and "Looking at the rig…" (`:47-48`). "% round the lap" also remains (`:56`). | as listed | 1 | "DECK · OFF". |
| RIG > MORE is the old Performance page: 11-15 px type, a blue identity band, and a SESSIONS button into the old library (`perf.css`, `perf.js:316`). | as listed | 2 | Delete, or rebuild in the shell's system. |
| LAST RACE depends on the regexes in section 0 (`rig.js:87-88,101`). | as listed | 1 | Structured fields. |

## 5. Friends mode (`v2/guest.html`, `guest.js`, `guest.css`) over the shell

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| It is the old v2 stack: `core.js` with its own telemetry and lap logic, `fmtLap` with no carry guard, `fmtTenths` with no carry guard (`guest.js:125-129`), 14-16 px labels (`guest.css:6,7,9,33`), and its own colours. | as listed | 2 | Same kit as the shell. |
| Guest laps reach the leaderboard only if this browser frame sees them and posts `/api/guest/lap` (`guest.js:131-138`). A reload or a frame mid-lap loses the lap. | `guest.js:131-138` | 2 | Server-side lap capture (irdash already sees every lap). |
| There is no direct page test. `shell-test` covers only the layer and `friends-test` drives the API. | test sweep | 1 | A render test of the guest view. |

## 6. Start-up and gallery

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| The start-up is 7 s of five lights at every dashboard boot (`startup.js:1-13`). Any key skips it. It is fine as it is, but it is decoration. | `startup.js:17-20` | 1 | Fine; keep it skippable. |
| The gallery rebuilds itself when Windows briefly reports 1 race screen instead of 3, 8 times since 11 Nov (STATUS.md:39). Its tests still reference the old intro (`gallery-test.ps1:170,450-456`). | STATUS.md:39,101 | 1 | Debounce screen changes for several seconds. |
| The caption is 16 px on a 2560×1440 screen (`gallery.cs:1058`). This is by Peter's own wish ("one small caption line"), so leave it. | `gallery.cs:1058` | 0 | n/a |

## 7. Stream Deck: MAIN page (`deck/layout.json` via `build-deck.ps1`) and the add-on (`deck-intro/plugin.html`)

MAIN (8×4):

| Row | Keys |
|---|---|
| 0 | HOME, DRIVE, AI RACE, OFFICIAL, FRIENDS, KIDS, AC, MORE |
| 1 | GET OUT, RESET CAR, RESTART, TO THE RACE, PAUSE, SAVE SPOT, BACK TO SPOT, LEAVE |
| 2 | FUEL TO FINISH, TIRES, FAST REPAIR, CLEAR PIT, BEST LAP CAR, REPLAY, –, – |
| 3 | VOL −, VOL +, SPOTTER, SOUND, OVERLAYS, RACES, REVIEW, RIG |

Two smaller pages:
- **MORE:** BACK, THANKS, AC COOLER, AC WARMER, LOCK
- **LEAVE:** BACK, QUIT TO MENU ×2, SHUT DOWN PC, SLEEP PC

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| **Key faces never change.** Every command key is a static PNG with `ShowTitle=$false` (`build-deck.ps1:77`). TIRES, FAST REPAIR, PAUSE, SPOTTER and BEST LAP CAR are toggles (`src/irdeck.cs:1359-1377`), but neither the key nor any Paddock screen shows their state. `PitSvFlags` is not among the streamed channels (`sdkreader.cs:70-75`). Mid-race, Peter cannot tell whether fast repair is on. | as listed | 3 | Two-state keys (Elgato) or live key art (SimHub, the add-on already draws live keys): gold = ON. |
| **The corner key is a trap.** EXIT on every add-on screen is at 7,3 (`layout.json:3`). On the MORE page 7,3 is LOCK, which has no confirm, and on the LEAVE page it is SLEEP PC (`layout.json:66,73`). BACK sits at 0,3 on the pages, 0,0 in the pickers, and 7,3 for EXIT. | `deck/layout.json:3,62,66,69,73`; `plugin.html:711,1005,1591` | 3 | One "back" position on every page. Destructive keys are never where "back" lives. |
| Feedback is a 4 s line on the top screen (`src/keymsg.cs:7`). Unmatched commands just say "Done" (`keymsg.cs:120`). A failed add-on press is only logged (`plugin.html:293-296`). | as listed | 2 | Flash the pressed key green or red, and keep the top-screen line. |
| One feature has three names: AI RACE (key), MY DRIVE (code, HOME's error text) and "EXIT MY DRIVE". BEST LAP CAR's message says "Ghost car toggled". The ways out are called LEAVE, EXIT, BACK, QUIT TO MENU and GET OUT. | `layout.json` MAIN 0/2, 1/7; `keymsg.cs:87`; `home.js:326`; `v2/mydrive.js:73` | 2 | One word per job across deck and screens. |
| Multi-step flows:<br>- **AI RACE:** a screen, then START, or a 4+ press picker (`plugin.html:639,670-679`).<br>- **FRIENDS:** 4 numbered steps, plus an A-Z grid for a new name (`plugin.html:394-440`).<br>- **SHUT DOWN:** LEAVE, then SHUT DOWN, then YES within 5 s (`plugin.html:1629-1683`).<br>- **Saved replays:** "Open it from the sim's Replay screen" (`plugin.html:1020`). | as listed | 2 | One press repeats the last choice. Pickers are the exception. |
| Sentences on key faces: "Unlock first: KIDS, then HOME" (`plugin.html:766`), "Press YES within 5 seconds. Nothing happens if you wait." (`:1677`), "Run Connect AC once (ac folder)" (`:1195`), raw share errors (`:1270`). Labels too long for a key: FAVOURITES, AUTO-COOL ON (`:773,1213`). | as listed | 2 | ≤ 2 × 8 characters, a label only (the layout's own rule, `layout.json:2`). |
| Duplicates and dead entries: AC COOLER/WARMER on MORE duplicate the AC screen. MAIN 2/6 and 2/7 are empty. 15 phone-only exes remain in `keys.map`. The RigDoctor action is unused (`plugin.html:456-476`). | as listed | 1 | Trim. |

## 8. irdash data quality (`dash/src`)

| Problem | Evidence | Sev | What a professional product does |
|---|---|---|---|
| **C# lap formatters miss the 60 s carry**: `Cuts.LapTime` (`cuts.cs:170-173`, `(int)(s/60)` then `ToString("00.000")`), `PbRef.Lap` (`refs.cs:95`, reused by `recorder.cs:371` and `vault.cs:268`), `Deltabar.Lap` (`deltabar.cs:425`). 1:59.9996 prints as "1:60.000". JS `core.js:21-25` has the same flaw. | as listed | 2 | One tested formatter per language, plus a shared test vector. |
| Six C# lap/time formatters: `Cuts.LapTime`, `Deltabar.Lap`, `PbRef.Lap`, `Share.LapStr` (`share.cs:371`), `Spotcore.Secs` (2 dp, `spotcore.cs:133`) and `Analysis.Clock1` (tenths, `analysis.cs:773-779`). The SAVE SPOT readout ("Try 3: 9.82 s") is 2 dp while laps are 3 dp. | as listed | 2 | One. |
| Values rounded at the source:<br>- review corner loss at 0.01 (`review.cs:1020`)<br>- pit-loss median at 0.1 (`pitloss.cs:135,150`)<br>- the race part's time left and clock at 0.1 (`statebuilder.cs:383-384`)<br>- review conditions: track temperature in whole degrees, fuel at 0.1 gal (`review.cs:579-580`)<br>Lap times themselves are kept at 0.001 (`lapstore.cs:118,281`, `career.cs:586`). | as listed | 1 | Store full precision and trim only in the view. |
| **Cadence:** the SDK thread waits on iRacing's data event, the stream sends 15 Hz (`sdkreader.cs:69`), and the `race` state part goes out every 250 ms while driving (`irdash.cs:833`). The `field` tracker samples `CarIdxPosition/Lap/LapCompleted/LastLapTime/BestLapTime/OnPitRoad/TrackSurface` (`field.cs:765-772`). | as listed | – | Fine for a dashboard. |
| **Not read:**<br>- `CarIdxSessionFlags` (per-car black/meatball flags)<br>- `PitSvFlags` / `PitSvFuel` for the pit keys' state<br>- `CarIdxFastRepairsUsed`<br>- `CarIdxPaceLine/Row` (formation)<br>Session YAML reads `DriverInfo`, `SessionInfo` rows, `WeekendInfo` and sector starts, but not `QualifyResultsInfo` or `ResultsFastestLap` (`sdkreader.cs:444,495`; `analysis.cs:277-280`). | as listed | 2 | Show the pit-service state and per-car penalties: iRacing's own black box does. |
| **Units:** the v2 default is metric (`core.js:44`), the phone is always km/h (`phone.cs:428`), and the coach and raw pages hard-code mph/gal (`coach.js:46-47`, `rawdata.js:116,252`). | as listed | 2 | `DisplayUnits` everywhere. |

## 9. Admitted open items (STATUS.md, PLAN.md section 10, TASKS.md), the ones still open

| Item | Evidence | Race? | Sev |
|---|---|---|---|
| The race screen's other cars have never been seen live, and race-page-test is at 150/1. W2-4 still needs a real race (gallons, 19 cars, the switch). | STATUS.md:92-93,159,163 | yes | 3 |
| The PerfPrio decision is open: Paddock still lowers irdashies' and the browser's priority during races. | PLAN.md:574 | yes | 2 |
| Pit loss has never been measured (no stop found in ~450 files). Fuel laps-remaining is only proven on a 2-lap qualifying. | STATUS.md:89,91 | yes | 1 |
| AI RACE start fails on iRacing's "Download 23 KB". The deck live journey is stuck at 42/50. | STATUS.md:123-131 | around | 2 |
| YouTube sign-in was never done. W1-7 and W1-11 (a real upload, a real SHARE) are blocked. | STATUS.md:68-69,139-145,166 | no | 2 |
| MY DRIVE search fails in mydrive-test (47/6). The damage switch lookup has been failing quietly since 23 Oct. | STATUS.md:33 | around | 2 |
| Quiet PC needs Peter's one click. A non-elevated run of the task is not proven. | STATUS.md:152 | around | 2 |
| Two things are on branches and not merged: W5-6 "words off screens" (RIG, REVIEW, HOME) and add-on 1.9.6 reconnect. | STATUS.md:158-164 | no | 1 |
| The wording audit hits in `player.js` and `plugin.html` (1485, 1592, 1598, 1604, 1637, 1639) are still open. | STATUS.md:118 | no | 1 |
| Update pop-ups (Stream Deck 7.6.1, CrewChief, Chrome) appear on the middle screen at restarts, undecided. | STATUS.md:64,79,141 | around | 1 |
| Older reds: perf-test 96/1, overlays-test 75/1, deck-screens 216/1. | STATUS.md:33,41,80 | no | 1 |
| Shutdown proof is still owed (no log of the press). | STATUS.md:9,32,59-62 | no | 1 |

## 10. Tests

| Screen | Tests | Kind | Gap |
|---|---|---|---|
| Shell | shell-test | headless render, pretend irdash | live irdash |
| HOME | home-test (`app/pages/home.js`); home-v3-test renders the **old** `v2/home.js` (`home-v3-test.ps1:79`) | render | One test keeps a dead page alive. |
| RACES | races-page-test, races-hl, library, youtube* | render + engine | real sign-in and share |
| REVIEW card, laps, progress, more | review-card, review-laps, review-progress, review-more, workbench | render | WATCH clip cannot decode headless |
| RIG | rig-test (render), rigpage-test (no browser) | render / unit | no check of SimHub/wheel/ButtKicker (not modelled) |
| RIG > MORE perf, sessions.html | perf-test, page-audit, session-review | render | old pages kept alive by tests |
| Friends `guest.html` | none directly (shell-test layer only; friends-test is API) | – | **no page test** |
| Start-up | startup-test, clock-test | render | sound not heard |
| Deck add-on | deck-render, deck-screens, deck-confirm, deck-races… (pretend Stream Deck) | render | the real-deck journey is stuck at 42/50 |
| Gallery | gallery-test, photo-order | live windows | needs the screens; old intro refs |
| `v2/mydrive.js` | none | – | no test |
| **Cross-page formats** | format-test checks only `format.js` | unit | **Nothing stops a page from using its own toFixed.** No lint for formatter use, units or time zone. |

---

## Top 20: what hurts Peter most during and around a race (ranked)

1. **Pit toggles are invisible.** TIRES, FAST REPAIR and PAUSE keys never show on/off, and no screen shows the pit-service state (`build-deck.ps1:77`, `irdeck.cs:1359-1377`, no `PitSvFlags` in `sdkreader.cs:70-75`). Fix: stream PitSvFlags/PitSvFuel and draw live key art plus a pit chip on the race screen.
2. **Deck corner trap.** EXIT is at 7,3 on screens, but 7,3 is LOCK (no confirm) on MORE and SLEEP PC on LEAVE (`layout.json:3,66,73`). Fix: one back position on every page; destructive keys never there; LOCK behind a confirm.
3. **RIG says "ready" without checking the flag lights, wheel or ButtKicker** (`irdash.cs:1778-1784`). Fix: add SimHub (and its DF-8 profile loaded), sc-tuner and bk-connect to health and Rig Doctor.
4. **One timing formatter, everywhere.** Laps m:ss.fff, lap deltas ±0.000, gaps ±0.0. Today it is 1, 2 or 3 dp depending on the page (`core.js:26-29`, `review.js:30-37`, `review-laps.js:359`, `review-progress.js:52,146`, `spotcore.cs:133`, `analysis.cs:773`). Fix: `Fmt` for JS, one C# twin, and a lint that bans `toFixed` on times outside them.
5. **The 60.000 carry bug** in `cuts.cs:170-173`, `refs.cs:95`, `deltabar.cs:425` and `core.js:21-25`. Fix: carry-safe rounding as in `format.js:12-13`, plus a test vector.
6. **DRIVE from HOME polls for up to 5 min and fails with a sentence** that names "MY DRIVE", which is not a key (`home.js:309-341,326`). Fix: a pushed start state, a step-named failure and RETRY on the same gold button.
7. **AI RACE is not one press, and it is currently broken** by iRacing's download failure (`plugin.html:639,670-679`; STATUS.md:127-131). Fix: AI RACE repeats the last choice; the picker only on hold or second page.
8. **RACES cards show file size instead of the result** (`races.js:108-115`). Fix: P, Δpos, inc, best vs PB, iR on the card; storage moves to a settings sheet.
9. **No key or press feedback beyond a 4 s top-screen line.** "Done" for unknown results; failed add-on presses only logged (`keymsg.cs:7,120`, `plugin.html:293-296`). Fix: a key flash in green or red on every press.
10. **The post-race moment is thin.** HOME's card is "Race · P3 from P9" (`home.js:206-208`), and /home's PBs go unused (`home.cs:65-72`). Fix: a result tile with finish, Δpos, best vs PB, inc and iR/SR, plus "your best here" for the next race.
11. **Two design systems in one product.** v2 frames (Friends, MORE DATA, RIG > MORE) use their own palette and 11-16 px type (`theme.css`, `perf.css:13-112`, `guest.css:6-33`). Fix: port to `design.css` or delete.
12. **Sentences on screens and keys** despite Peter's rule: RACES (`races.js:266,308,469-473,519`), REVIEW (`review.js:90`, `review-laps.js:324,356-358`, `review-progress.js:52-53,146`, `review-more.js:54,68`), HOME (`home.js:184-185,237-242`), add-on (`plugin.html:766,1195,1677`). Fix: extend copy-lint to every page, `plugin.html` included, and merge W5-6.
13. **Two clocks.** New York (`format.js:31`) vs local (`shell.js:392`, `home.js:30`, `review.js:39`). Fix: one local-time helper in `Fmt`.
14. **Units default to metric in v2 frames** while Peter is imperial; some pages hard-code units (`core.js:44`, `phone.cs:428`, `coach.js:46`). Fix: one units source (`DisplayUnits`), default imperial.
15. **Names drift**: AI RACE / MY DRIVE, BEST LAP CAR / ghost car, and LEAVE / EXIT / BACK / QUIT / GET OUT (`layout.json`, `keymsg.cs:87`, `home.js:326`). Fix: a glossary file that deck, keymsg and pages read.
16. **Pages parse engine sentences** (`review.js:64-83`, `rig.js:87-88,101`). A reworded sentence silently blanks a label. Fix: structured fields from `review.cs` and `blackbox.cs`.
17. **A second, old library and review are still reachable**: RIG > MORE > SESSIONS (`perf.js:316`), `?demo=` (`irdash.cs:2996`), and tests that keep them alive (home-v3-test). Fix: delete `v2/index.html`, `sessions.html`, `sessionreview.html` and `coach.html`; remove their tests.
18. **Friends mode laps are captured in the browser frame** (`guest.js:131-138`). A reload loses a guest's lap, and the page has no test. Fix: irdash records guest laps server-side.
19. **Per-car penalties and flags are not read** (`CarIdxSessionFlags`), and the race session's `QualifyResultsInfo` and `ResultsFastestLap` are ignored. Fix: read them for the race screen and REVIEW's result line.
20. **Live proof is still owed for the race path**: other cars never seen live, race-page-test 150/1, PerfPrio undecided (STATUS.md:92-93,163; PLAN.md:574). Fix: settle PerfPrio, then a lead-run live check in Peter's next real race before any more UI work lands.
