# Paddock — architecture

How the rig is put together. For build, deploy, test and recover, use `docs\OPERATIONS.md`. What Peter sees is `docs\USER-GUIDE.md`. Feature detail stays in the other docs (`data.md`, `benchmark.md`, `performance.md`, `corners.md`, `replay.md`).

The product name is **Paddock**. The folder, the exe names, port **8199** and the add-on UUID stay as they are. They are wired into the Stream Deck profile, the logon task and irdash.

## The rig

Three 2560×1440 race screens at x −2560 / 0 / 2560, y 0. The middle one (x 0) is the Windows primary. A 1920×1080 dashboard monitor sits above at 320,−1080. Find screens by position. Windows renumbers `\\.\DISPLAYn`. The race screens are rotated 180° in Windows (physically upside down). The sim is one window across the three race screens.

## Parts

| Part | Source | What runs | What it does |
|---|---|---|---|
| irdeck | `src\irdeck.cs`, `guest.cs`, `testdrive.cs`, `overlays.cs`, `mydrive.cs`, `actions.cs`, `official.cs`, `sound.cs` (one `static partial class Program`) | `irdeck.exe` (no console) and `irdeck-cli.exe` (`-define:CLI`) | One command per launch. Stream Deck MAIN keys are copies of `irdeck.exe` in `keys\`. With no arguments, a copy looks up its own file name in `keys\keys.map`. |
| irdash | `dash\src\` (the `$src` list in `dash\build.ps1`) and `dash\www\app\` (the shell) | `dash\irdash.exe`, `dash\probe.exe` | Tray app. Local web server. Reads the iRacing SDK. Draws the top-screen dashboard, the delta bar and the side-screen gallery. Watchdog, Rig Doctor, career cache, sessions, benchmark, performance, corners. |
| Paddock add-on | `deck-intro\plugin.html`, `deck-intro\install.ps1` | Stream Deck plugin UUID `com.peter.rigintro` | Display name Paddock. SDK 2. Live screens: intro, FRIENDS, OVERLAYS, MY DRIVE (race setup), REPLAY, SOUND. Source version in `install.ps1` is `$ver`: 1.17.9 is on the deck (2026-12-05). `tools\addon-update.ps1` installs it with no click. The deck's old ANALYSIS feed is gone (W4-8): the deck's REVIEW arrows send `wb-*` commands, irdash keeps the last one in the state part `workbench` (`Workbench` in `workbench.cs`) and the review pages read it from `/state`. SOUND reads `/sound` (`dash\src\sound.cs`, which runs `irdeck sound ...`, `src\sound.cs`). The live keys are TALK, VOL, SPOTTER, TIRES and FAST REPAIR (below). |
| MAIN page | `build-deck.ps1` | Stream Deck profile "iRacing GT3" | 32 keys, one row per stage of a session. Profile id `65E017A2-2219-43EE-A4E4-44D505F5B406` under `%APPDATA%\Elgato\StreamDeck\ProfilesV3`. |
| Overlays | irdashies, newest `%LOCALAPPDATA%\irdashies\app-*\irdashies.exe` | that exe | In-car widgets. Our presets are `overlays\presets\*.json`. irdashies does not reload `config.json` by itself; a change restarts it, and never while the car is moving. |
| CrewChief | `C:\Program Files (x86)\Britton IT Ltd\CrewChiefV4\CrewChiefV4.exe` | CrewChiefV4 | Spotter. Friends mode can change the name it says, and puts Peter's name back on exit. |
| Tests | `tests\*.ps1` | — | Each one dot-sources `tests\guard.ps1`. `tests\run-all.ps1` runs the safe set. |

`dash\src\vault.cs` and `dash\src\official.cs` compile into irdash. Both stay off until `dash\irdash.ini` says `vault=1` or `official=1`. Today both are `0`. They are not part of what Peter uses.

## Newer irdash parts (waves 13 to 19)

One row each. The header of each file says the rest.

| Part | What it is |
|---|---|
| `voice.cs`, the TALK flow | Peter speaks, the top screen shows what Paddock heard and will do. Path: the TALK key on MAIN (`GET /api/do?c=talk&a=toggle`) -> irdash starts `vault\bin\ffmpeg.exe` on the microphone (16 kHz mono, 10 s at most) -> one request to OpenAI or Gemini (key: `dash\voice.key` wins, else `voice_key=` in `irdash.ini`) -> a plan (words plus presses) -> a 3 s window in which TALK cancels -> the same `/api/do` presses the deck keys send, so every guard applies. The key is never logged or answered; the wav is deleted after the request. Waves 21 to 39 changed how it behaves: see "Voice as it is" below. |
| `voicekey.cs` (PASTE KEY) | `/api/do?c=voicekey&a=paste` reads the PC clipboard once and keeps it in `dash\voice.key` only when it looks like a key (`sk-` or `AIza`, no spaces, 20 to 200 characters). RIG's VOICE row shows the provider word at once. |
| TALK key in the add-on | `deck-intro\plugin.html`, `Talk` in the live-key section: MAIN 7,0 is a live key, not a fixed picture. It sends the press itself and draws STARTING, LISTENING with a countdown, THINKING, CANCEL on the 3 s window, TRY AGAIN, KEY NEEDED (amber) or TALK from `/api/voice`, with no timer of its own. It asks every 0.5 s only while busy, else once a minute with the summary. The poll carries `X-Paddock`, or irdash answers 403. |
| `SimWatch` in `proc.cs` | Is the sim running? The kernel's process list is read into one kept buffer (about 1 ms a look, no .NET objects). The gallery (every 1.2 s showing, 2 s hidden) and `RigState` both ask it. `Proc` also keeps `ScanTicks` for the cost line. |
| `CostLedger` in `gallery.cs`, `perf_cost` | Where irdash's time goes. Stopwatch buckets (gallery tick, guard loop, doctor, jobs, state, pictures, rig probe, scans, http, sdk, recorder) are added from their own threads and emptied once a minute into one `irdash cost:` line in `irdash.log`: percent of one core, the UI thread, each bucket in ms, the three dearest HTTP routes. The line is written only in test mode or with `perf_cost=1` in `irdash.ini`. Skip rule: a minute in which a test held `dash\deploy.lock` or `dash\test-hook.on` writes `irdash cost: skipped (a test ran)` instead, because it measured the test. |
| Recorder: duplicate cuts, nameless sessions | `recorder.cs`: two incident cuts in the same second go in one clip (named by its second), so the session file is never blocked; a session's file waits at most 5 minutes for its own clips, then they are given up with one log line. `library.cs`: a session with no car or track (a `recovered-*` one) is named from the `.ibt` iRacing wrote while it ran (the nearest start, at most 10 minutes before), remembered, a miss retried after 10 minutes. |
| `kept` and `keptBy` | In the sidecar and `/api/library`. `keptBy` is `peter` (his KEEP or SAVE press), `auto` (a race of 5 minutes or more, kept by the rule), or empty. `kept` in the JSON means saved by either; FREE UP SPACE may take an `auto` one once it is shared, never a `peter` one. |

Other files under `dash\src\` are named in their own headers and in the docs they link to.

## How it is after waves 21 to 39 (2026-12-05)

The state of the code on main at 04:41. Each part names the file whose header says the rest.

**Rig Doctor** (`doctor.cs`). About 23 items, each with an id, a state (`ok`, `warn`, `bad`), a `fixable` flag, a one-label `say` and an `ask` for the idle screen. Besides the apps, screens, graphics, disk, telemetry and frame-rate items it has:

| Item | Words it can show | Fix |
|---|---|---|
| `voice` | VOICE OFF, KEY NEEDED, NO MIC, `OPENAI · 1 MIC` | none (only Peter can supply them) |
| `recorder` | RECORDER READY, NO RECORDER | none |
| `vault_disk` | VAULT DISK n GB, VAULT DRIVE MISSING | none (warn at the recorder's 50 GB) |
| `folders` | FOLDERS WRITABLE, FOLDER NOT WRITABLE · TELEMETRY / FIELD LOG | none |
| `addon` | ADD-ON 1.17.9, ADD-ON x READY, ADD-ON MISSING | never (an update restarts Stream Deck; the lead does it) |

The folder check reads the telemetry folder's attributes and access rules and writes nothing there (rule 2 of CLAUDE.md). An unreadable access list is "unknown", never a false NOT WRITABLE.

Fixes exist for `overlays_running`, `crewchief`, `streamdeck`, `onedrive`, `simhub`, `wheel` and `bk`. HOME and RIG send FIX as `/api/do?c=doctorfix&a=<id>`; the page sends the id the Doctor registered, not one of its own. The answer is FIXING, CHECKING or NOT FIXED, and the reason is in `irdash.log` (`doctor: fix <id> not fixed: ...`): no fix for it, a session is on, the PC started under 150 s ago, 3 tries used (the next after 120 min), tried under 60 s ago, tried within the hour (Stream Deck only), or Peter is at the PC. A FIX press that comes while a check runs makes one more check after it.

The 2-minute rule: a fix that starts or restarts an app waits while the PC had keyboard or mouse input in the last 2 minutes. The item then reads WAITING · PC IN USE and no try is used. Two exceptions: the first 10 minutes after logon (the apps are meant to come up), and Peter's own FIX press. The nightly check does not count the voice and add-on warnings as night faults.

**Voice as it is** (`voice.cs`, prompt v3). `GET /api/voice` states: `off`, `ready`, `key` (shown as ready once a key exists), `starting` (from the press until the wav grows, at most 1.5 s, else NO MIC), `listening` (10 s at most), `thinking`, `confirm` (the 3 s window; `left` counts it), `failed`, `done`. `failed` and `done` fall back to `ready` after 30 s. The key is `dash\voice.key` first, then `voice_key=` in `irdash.ini`; a stale ini key never beats a pasted one. A restricted OpenAI key is kept. The mic is found at press time from ffmpeg's own device list (the RIG MIC setting, else the first). The answer times out at 12 s; a HEAD to the provider warms the connection while he talks. One wav per press. The peak test skips the start beep's first 300 ms. In the car nothing is spoken: an ok earcon (880 then 1100 Hz) or a low no earcon (330 Hz). TALK and TEST MIC refuse each other with BUSY · TRY AGAIN.

The failure words each end in the next step: NO MIC · PLUG ONE IN (no device), NO MIC · CHECK HEADSET (it will not open), KEY NEEDED (a press also opens RIG), KEY WRONG · PASTE AGAIN, NO CREDIT · TOP UP, TOO QUIET · SPEAK UP, NO ANSWER · TRY AGAIN, DIDN'T CATCH THAT, VOICE · BUSY · TRY AGAIN. TEST MIC on RIG opens the picked mic for 2 s and answers MIC OK · 34 %, MIC · TOO QUIET, VOICE · NO MIC or VOICE · NO RECORDER; it needs no key. The hint (`hint` in `/api/voice`, from his newest drive) reads `TRY · PRACTICE AT <track> IN THE <car>`. It shows dim under STARTING and LISTENING, and on RIG's VOICE row beside PASTE KEY, which drops its tail when the row is short (`fitSay` measures after the fonts load). Nothing speaks it. Prompt v3 is rules, then his lists, then the audio. A car or track is matched by exact name, short name or a unique part of 3 letters or more; two fits ask WHICH · A · B. "The usual" takes his newest drive. "AI at 70" sets the skill range 65 to 75. Deck keys are intents under the keys' own session rules (restart_race in a session only when the car is not moving). The rig has no microphone today, so the first real round trip is still owed.

**The deck's pit part and the two live pit keys** (`racelive.cs` `DeckPit`, `statebuilder.cs`). `/deck/summary` carries `pit: {tires, fr, fuel, onRoad}`, read from `PitSvFlags` and `OnPitRoad`. It is `null` out of the car (live read, not a replay). It is made at most once a second and only while the deck asks. `tires` is true only when all four tyre bits are set, which is what the TIRES key exe toggles. TIRES and FAST REPAIR are add-on live keys (`plugin.html`): dim out of the car (a press says NOT IN THE CAR and sends nothing), plain when the service is not asked for, lit green with ON when it is. A press sends the key's own command (`pit-tires`, `pit-fr`), flips at once and asks the summary again; a refusal rolls it back and the top screen says why. The 1.5 s pit-toggle repeat floor stays.

**The phone server** (`phone.cs`, `rigstate.cs`, `rigpage.cs`). Pairing: a 6-digit code, 10 minutes, single use; 8 wrong tries lock pairing for 60 s. A refusal answers JSON with a `code` and a label: `wrong` WRONG CODE, `expired` CODE EXPIRED · SCAN AGAIN, `locked` LOCKED · TRY IN 60 S, `revoked` FORGOTTEN BY THE PC. A phone not seen for 90 days is forgotten (checked every 30 s). A forgotten or revoked token keeps its hash, never the token, for a year in `dash\phone-forgotten.txt`, so that phone hears FORGOTTEN BY THE PC and not a bare pairing screen. `Prune` forgets nobody when the clock is not sane (`ClockSane`): earlier than the newest `Seen` or than the token and forgotten files' write times, or the wall clock drifted over an hour from the monotonic one. After one such skip it holds the forget off for 24 h of awake time, then trusts the clock again (W39-B). RIG's PHONE row reads `PHONE · 192.168.7.13 · 2 PAIRED` (`/phone/state` carries the PC's address). One log line per phone command.

What a phone may do while a session is on (`Gate.PhoneMayWhileSession`):

| Request | Rule |
|---|---|
| `key` | only `get-out`, `tow`, `spot-save`, `spot-back`, `fuel-finish`, `pit-tires`, `pit-fr`, `pit-clear`, `say-thanks` |
| `sndmute`, `sndvol`, `sndpreset`, `deltaon`, `deltaref` | yes |
| `rp*` (replay) | needs a session; yes in a replay he started or in the garage; no live on track |
| anything else | no (start, quit, restart, skip and the PC keys wait) |

The phone app's debrief reads `/api/review`, the same JSON as the top screen.

**The library** (`library.cs`, `recorder.cs`). Start-up scan: from irdash's start the full list answers at once with what it knows. One BelowNormal thread reads each session's files in turn (150 ms pause) once a page has been served or 20 s after start, never while a session is on. Log line: `library: start scan 61 sessions in 1.52 s (sliced)`. The version moves at the end, so the page and the deck read the list again. The cost line of that minute is marked `(start)`, or `(scan)` while the scan runs. A race's facts (result, laps, car, track, incidents) are written to `vault\rec\open-<id>.json` as they change. After a restart the recovery reads that file, else the session's own log lines (the rotated logs oldest first), so a real race is never NO RESULT again. Two incidents within 10 s share one clip. The feed sends one word per race, not each screen its own: `shareWord` (SIGN IN, NOT SHARED, PREPARING, SHARING 42 %, WAITING · NO INTERNET, WAITING · 9 AM, ON YOUTUBE · PRIVATE, SHARE FAILED · QUOTA / FILE GONE / REJECTED / LOST / UNCONFIRMED) and `hlWord` (HIGHLIGHTS 2:46, HIGHLIGHTS · MAKING). RACES, the deck and the voice show that word and keep none of their own.

**REVIEW** (`review.cs`, `Review.Version` 8). The figures: `BEST 1:24.499 · 20 OF 20 · +1.748` (a lap rank, no P; the gap is to the field's fastest), `OPTIMAL ... · FASTEST ...`, `MEDIAN 1:25.501 · FIELD 1:24.584 · +0.917` (the median of his counted laps, the same figure RACES shows), laps with incidents read INCIDENT, `TURN 1 · 4 OF 11 CLEAN HERE · +0.208` rows, incident corners from the review's own corner set, `LED FROM L10` (the field log's first lap in P1, the same rule as RACES), and `8x` with iRacing's lower-case x. A cache written by another version is built again.

**The race screen** (`dash\www\app\pages\race.js`). A 200 x 64 px flag chip after the lap counter shows the flag's colour for as long as iRacing shows it. The zone D hero is the delta; with no delta (lap 1, pit road, caution, last lap) it is the interval AHEAD at 80 px with BEHIND under it. The relative rows carry 44 px gap figures. In practice and qualifying the big figure is his best lap, and a LAP VALID or LAP CUT chip takes the flag chip's slot (the lap left the track since the line; iRacing exposes no better signal). On pit road the hero is the speed over the limit (red over) with the pit clock. The map has a direction arrow and S1 to Sn labels; with no drawing it is a lap bar with every car at its lap fraction. A GAP or INT that has not moved for 3 s is greyed.

**The add-on** is 1.17.9 (installed 2026-12-05 04:00). `tools\addon-update.ps1` installs it with no click; the install record flips from "not connected yet" to done when the add-on connects, 40 to 141 s later.

## Processes and who starts them

Logon task **iRacing Rig** (state Ready) runs:

```
C:\Users\peter\iRacingDeck\irdeck.exe rigon --boot
```

`rigon` starts programs in this order. At boot (`--boot`) it starts Stream Deck, waits until the pipe `\\.\pipe\com.elgato.streamdeck.local` exists (or 30 seconds), then starts the rest. An empty file `boot-stagger.off` in the repo root skips that pipe wait. Logon then waits only until the Stream Deck process exists, up to 15 seconds. The RIG ON key is `rigon` without `--boot`: it still starts Stream Deck first, waits up to 3 seconds for the process, then the rest.

| Order | Process | Path | If it is already running |
|---|---|---|---|
| 1 | StreamDeck | `C:\Program Files\Elgato\StreamDeck\StreamDeck.exe --runinbk` | left alone |
| 2 | irdash | `dash\irdash.exe` | started again; the new process only asks the running one to open the dashboard |
| 3 | sc-tuner | `C:\Program Files\SimucubeTuner\sc-tuner.exe --tray` | left alone |
| 4 | bk-connect | `C:\Program Files\ButtKicker\connect\bk-connect.exe --minimized` | left alone |
| 5 | irdashies | newest `app-*` folder under `%LOCALAPPDATA%\irdashies` | left alone |
| 6 | CrewChiefV4 | the path above | left alone |
| 7 | iRacingUI | `C:\Program Files (x86)\iRacing\ui\iRacingUI.exe` | left alone, then moved onto the centre screen |

Windows also starts Stream Deck from the user Run key. The second start quits at once. Leave that Run entry.

irdash then starts:

- Chrome, or Edge if Chrome is missing, in a kiosk on the top screen. Window title **iRacing Dash** (irdash finds that window by the title). Page `http://localhost:8199/app/`, the shell (HOME, RACE, RACES, REVIEW, RIG). An old `page=v2/` in `irdash.ini` means the same page now. Profile data is `dash\browser-profile\`.
- The delta bar, a click-through window on the middle race screen. No extra process.
- The gallery, click-through windows on the left and right race screens. No extra process. Destroyed while the sim runs.
- `dash\probe.exe`, only when Rig Doctor needs to see what a normal program sees (AppData is wrong for a process started inside a packaged app). Started through Explorer. It writes `dash\probe.txt`.
- A background SDK thread, a career scan, map building, performance scan. All in the irdash process.
- The black box (`dash\src\blackbox.cs`, v2 since W5-3): while the sim runs, one row a second to `data\blackbox\<start>.tsv` (SDK frame, CPU, disk read/write, free RAM, and the graphics card from `nvml.cs`, a read-only P/Invoke of `C:\Windows\System32\nvml.dll`); `/perf` carries the Coach Dave Delta on/off comparison (`perfdelta.cs`).

The sim process is `iRacingSim64DX11`. iRacing starts it. The anti-cheat launcher process is `start_protected_game`. irdash does not start either.

The watchdog inside irdash (on unless `irdash.ini` turns it off; the default is on):

- Stream Deck process gone for 10 seconds: start it again, at most once a minute.
- Stream Deck log shows a USB disconnect and the device is still plugged in: restart the Stream Deck app, at most every 2 minutes.
- Sim not connected, launcher sat alone for 60 seconds, or the sim is over 2 minutes old with no window and almost no CPU: end those processes and start the iRacing UI again. Never when the SDK is connected. At most 3 times an hour. Logged as `watchdog:`.

## Port

**8199**, localhost only, from `port=` in `dash\irdash.ini`. The add-on, the tests and the dashboard all call `http://localhost:8199`. Do not change it.

One irdash at a time: mutex `Local\IRDashSingleInstance`. A second start calls `GET /api/open` on the running copy and exits. If the port will not bind, irdash shows a message and exits. Recover in `OPERATIONS.md`. The page reloads itself when `GET /version` changes (newest write time of the exe or any file under `dash\www`, png files ignored). While he is on track and not in a replay, the page keeps the old version and tries again in 15 seconds.

Useful routes (all GET):

| Route | Who uses it |
|---|---|
| `/app/` (`/v2/` too) | the dashboard |
| `/health` | watchdog JSON |
| `/version` | the page, to decide when to reload |
| `/stream` | live telemetry (server-sent events) |
| `/api/do?c=<command>&a=<arg>` | add-on screens. Whitelisted. Friends, overlays, My Drive, replay, gallery, performance, and the same friends commands as below. One repeat guard first (`src/deckguard.cs`): the same command + argument within 0.7 s is dropped (steps such as deltaup, sndvol, rp*, wb-* and screen housekeeping are free). `shutdown` / `sleep` are taken only from this PC with the `X-Paddock: 1` header, kids lock off, within 5 s of the CONFIRM screen's `confirmarm` (`DeckGuard.PowerGate`); they start `irdeck power off --confirmed` / `power sleep --confirmed` (irdeck refuses `power off/sleep` without `--confirmed` or from a key exe). `key`shutdown` / `sleep` (only the CONFIRM screen sends them) start `irdeck power off` / `power sleep`. |a=shutdown|sleep` is refused. |
| `/api/guest/do?c=&a=` | friends screen |
| `/guest`, `/overlays`, `/replay`, `/gallery`, `/mydrive`, `/doctor`, `/career` | JSON for those screens |
| `/api/doctor/run` | run Rig Doctor (`?quiet=1` checks without showing the list) |
| `/api/do?c=doctorfix&a=<item id>` | the FIX press on HOME and RIG. Answers `{ok, say, why}`: FIXING, CHECKING or NOT FIXED (the reason goes to the log). |
| `/api/voice` | the TALK state (below). The add-on sends `X-Paddock` with it. |
| `/deck/summary` | one read for the deck's live keys, with the `pit` part (below). |
| `/api/test/...` | pretend session. Answers only while `dash\test-hook.on` exists and `Sdk.RealBusy()` is null. Otherwise 409 if he is racing or about to, else 404. `/api/test/end` always stops a pretend session. Never reachable from the LAN. |
| `/cars/<carpath>.jpg`, `/cars/manifest.json`, `/cars/need?path=` | iRacing's OWN car pictures (CP-1; `dash\src\cars.cs`, `dash\www\v2\carpics.js`, `paddock\cars\`): the small picture (480x270) iRacing's image server shows for each car, kept on disk, one file per CarPath (`manifest.json` has source URL + CarID, `catalog.json` every car the server has). RACE tower + header chips, CAREER race rows and HOME show them; a car with no picture shows nothing. `need` fetches a missing one in the background, one file at a time, NEVER while a session is on (`Sdk.RealBusy`); `tools\cars-build.ps1` makes the first set from his telemetry. |
| `/analysis/raw?id=&from=&to=&hz=` | ALL THE DATA (`dash\src\rawdata.cs`, `dash\www\v2\rawdata.html`): every channel of any drive over time (speed mph, pedals, steering, gear, RPM, lap distance, GPS, wheel speeds, g, fuel), events (pit lane, line crossings, incidents, off-tracks), the laps as blocks, and a plain summary. Needs no full lap. A lap that is not full (out, in, pit, cut short) is served by the lap engines over the stretch it covers (`dash\src\partial.cs`: `partial` in the reply, NaN where it was not driven); the deep dive answers 200 `partial:true` with the reason. 503 while he drives; the newest file while the sim runs is refused. |
| `/home`, `/home/hero` | Paddock HOME on the top screen (`dash\src\home.cs`, `dash\www\v2\home.js`): name, number, PB per track, last session, the hero picture (`paddock\home\hero.jpg` wins; stand-in with credit until then). |
| `/share/make`, `/share/status`, `/share/video` (Range), `/share/open`, `/share/jump`, `/share/test/frame` | the share studio (`dash\src\share.cs`: overlay drawing, ffmpeg/NVENC job queue, `Analysis.ShareCollect` reads the lap's own .ibt records) and the replay jump (`dash\src\replayjump.cs`, SDK broadcast through `Replay`). `/share/open`, `/share/jump` and `/share/test/*` are this PC only (404 for the phone, `Phone.Hidden`). Docs: `docs\vault.md` "Share video". |
| `/phone/`, `/phone/state`, `/phone/qr`, `/phone/pair`, `/phone/devices`, `/phone/revoke` | the iPhone app (`dash\www\phone`, `dash\src\phone.cs`). `/api/do?c=key&a=<name>` runs `keys\<name>.exe`, the deck's own key. |

**The phone.** irdash listens on the LAN address only while `dash\phone-allowed.txt` exists (written by `tools\phone-allow.cmd`, Peter's double-click: firewall rule `Paddock phone (irdash 8199 in)`, Private profile, local subnet, `irdash.exe` only; `phone-undo.cmd` reverses it). Checked every 30 s, no restart. A request that is not from this PC needs a pairing token (cookie `pt`, HttpOnly, or header `X-Paddock-Token`; never `?t=`), except the app's own files and `/phone/pair`. Tokens are SHA-256 hashes in `dash\phone-tokens.txt`; the one-time code (6 digits, 10 min, single use) comes from `/phone/qr`, localhost only, drawn as a QR on HOME (writer in `phone.cs`, decoder check in `tests\phone-test.ps1`). `?asphone=1` makes any local request go through the same gate (stricter only) for tests. The Host check also accepts the bound LAN address, nothing else. |

A command the whitelist does not know gets HTTP 400 and the body `no`.

## Folders

| Path | Holds |
|---|---|
| `src\` | irdeck C# |
| `keys\` | one exe per MAIN key, plus `keys.map` (`name=command`) |
| `dash\` | `irdash.exe`, `probe.exe`, `irdash.ini`, `irdash.log`, `build.ps1`, `career-cache.tsv` (column 22 = did the car leave pit road; a session with no lap that never left it, or that a test started, is a "short run": not an outing, seat time or the HOME car), `timings.tsv`, `start-mark.txt` (label TEST when a test that owns the sim pressed START), `test-sessions.txt` (the runs a test started: start and end, UTC ticks), `deploy.lock` (only while a test holds it), `test-hook.on` (only while a test holds it) |
| `dash\src\` | irdash C# |
| `dash\www\app\` | the dashboard Peter sees: `index.html`, `shell.js`, `pages\*` (HOME, RACE, RACES, REVIEW, RIG), `lib\` |
| `dash\www\v2\`, `dash\www\` | scripts the pages share (map, corners, car pictures) and the older dashboard. HOME in `v2\` was deleted (D2). |
| `dash\maps\` | track outlines built from his telemetry or the local library copy |
| `dash\refs\` | all-time best-lap traces for the delta bar (`<car>__<track>-<layout>.json`) |
| `dash\browser-profile\` | the kiosk browser. Leave it. |
| `deck-intro\` | add-on source. `install.ps1` is for the lead, and Peter clicks Install. |
| `guest\` | friends names, wheel, leaderboard (`guest.ini`, `state.ini`, `board.tsv`) |
| `mydrive\` | his favourites |
| `overlays\presets\` | race, practice, quali, minimal, friends |
| `paddock\gallery\` | side-screen photos and `credits.json`. `mine\` is photos from the replay PHOTO key. |
| `data\` | `perf*.tsv`, `corners\` (offline corner lists), `pro-refs.json`, `fieldlaps.tsv` |
| `data\official\` | official-racing draft data. The feature is off. |
| `replay\` | replay working files |
| `vault\bin\` | ffmpeg and ffprobe (already installed, for later recording) |
| `tests\` | tests, `guard.ps1`, `run-all.ps1`, `shots\`, `last\`, `run-all.last.txt` |
| `tools\` | one-click commands for Peter (`phone-allow.cmd` / `phone-undo.cmd` for the iPhone), and the Grok queue |
| `paddock\home\` | HOME's hero picture: `hero.jpg` (Peter's own, when captured), the credited stand-in, `credits.json` |
| `dash\www\phone\` | the iPhone app (installable web app) |
| `backup\` | old copies. Do not delete them to tidy up. |
| `docs\` | this file, the roadmap, the task cards |

iRacing's own files stay where iRacing put them: `Documents\iRacing\` (telemetry `.ibt` files are read, never written) and `C:\Program Files (x86)\iRacing\`. irdash will not edit them while `log_all_cars=0` and `sync_sim_ini=0`, which is how `irdash.ini` is set.

## Data flows

1. **Boot.** Windows logs on. Task "iRacing Rig" runs `irdeck.exe rigon --boot`. Stream Deck comes up, then irdash, wheel and haptics apps, overlays, CrewChief, and the iRacing UI on the centre screen. irdash opens the top-screen dashboard.

2. **A MAIN key.** Stream Deck runs `keys\<name>.exe`. That process reads `keys\keys.map`, ignores a repeat of the same key while it still runs or within 0.7 seconds of its last start (1.5 s for on/off keys; only VOL, SPOTTER level and SEAT are exempt, by name; `src/deckguard.cs`, every verb including `key` and `media`), runs one command, appends a line to `irdeck.log`, and exits. No key exe ends the PC: SHUT DOWN PC / SLEEP PC open the add-on CONFIRM screen, whose YES (within 5 s) is the only thing that sends `/api/do?c=shutdown` or `sleep`.

3. **A live deck screen** (FRIENDS, OVERLAYS, MY DRIVE, REPLAY). The add-on draws the 32 keys. A press is `GET http://localhost:8199/api/do?c=...` or, for friends, `/api/guest/do`. irdash runs a whitelisted command. Overlay and friends actions that must change another app call `irdeck.exe`. Replay actions send iRacing SDK broadcast messages from irdash. No mouse click for those.

4. **Driving.** The sim maps its SDK into memory. irdash's reader publishes a frame. The dashboard listens on `/stream`. The delta bar reads the same frames plus `dash\refs\` for VS PB. Career, performance and corner scans read `Documents\iRacing\telemetry\*.ibt` in the background, read-only, and wait while he is on track. The gallery windows are destroyed while the sim process is up.

5. **After the session.** The new `.ibt` is picked up into `dash\career-cache.tsv` (not while he is on track). The sessions page, the benchmark card, the performance page and the delta-bar reference are built from that cache and from the file. Nothing is uploaded.

6. **A test.** The script calls `Assert-RigFree`, writes `dash\deploy.lock`, and for a pretend session creates `dash\test-hook.on`. irdash then accepts `/api/test/...` and does not broadcast replay messages. The script deletes both files when it finishes. `dash\build.ps1` will not replace irdash while the lock is under 15 minutes old or while the rig is busy.

7. **A practice loop (Test Drive).** SAVE SPOT / BACK TO SPOT run `irdeck spot save|back` (`src\spot.cs`): iRacing's own Active Reset keys (Ctrl+Shift+F1 / F2) are pressed in the sim, and irdeck tells irdash (`GET /api/spot`, this PC only, always 127.0.0.1: "localhost" costs 2 s from a fresh process). irdash's `spot.cs` watches every telemetry frame; `spotcore.cs` (pure, tested on made-up laps by `tests\spot-test.ps1`) notices the reset, times the car from the spot to the exit of the next corner (the corner list from `corners.cs`; 300 m on when a track has none) and puts "Try 3: 9.82 s - best 9.61 (+0.21)" on the top screen through `KeyMsg`. PAUSE (`irdeck pause`) presses iRacing's Pause key and reads the sim's clock to say whether it really stopped.

8. **AI level.** The AI LEVEL key opens a screen whose key list comes from irdash (`GET /ailevel`, `dash\src\ailevel.cs`; the add-on only paints it). The choice lives in `ai\level.json`. AI RACE reads it at the wizard's AI Opponents step (`src\testdrive.cs`). iRacing's own start-up setting there is Adaptive AI, Low challenge (`docs\research\ai-opponents-dump-*.txt`).
## Names that stay

Do not rename: folder `iRacingDeck`, `irdeck.exe`, `irdeck-cli.exe`, `irdash.exe`, port 8199, add-on UUID `com.peter.rigintro`, profile names `RigIntro`, `RigFriends`, `RigOverlays`, `RigMyDrive`, `RigReplay`, logon task "iRacing Rig", dashboard window title "iRacing Dash".
