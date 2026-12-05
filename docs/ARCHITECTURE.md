# Paddock — architecture

How the rig is put together. For build, deploy, test and recover, use `docs\OPERATIONS.md`. What Peter sees is `docs\USER-GUIDE.md`. Feature detail stays in the other docs (`data.md`, `benchmark.md`, `performance.md`, `corners.md`, `replay.md`).

The product name is **Paddock**. The folder, the exe names, port **8199** and the add-on UUID stay as they are. They are wired into the Stream Deck profile, the logon task and irdash.

## The rig

Three 2560×1440 race screens at x −2560 / 0 / 2560, y 0. The middle one (x 0) is the Windows primary. A 1920×1080 dashboard monitor sits above at 320,−1080. Find screens by position. Windows renumbers `\\.\DISPLAYn`. The race screens are rotated 180° in Windows (physically upside down). The sim is one window across the three race screens.

## Parts

| Part | Source | What runs | What it does |
|---|---|---|---|
| irdeck | `src\irdeck.cs`, `guest.cs`, `testdrive.cs`, `overlays.cs`, `mydrive.cs`, `actions.cs`, `official.cs`, `sound.cs` (one `static partial class Program`) | `irdeck.exe` (no console) and `irdeck-cli.exe` (`-define:CLI`) | One command per launch. Stream Deck MAIN keys are copies of `irdeck.exe` in `keys\`. With no arguments, a copy looks up its own file name in `keys\keys.map`. |
| irdash | `dash\src\` (the `$src` list in `dash\build.ps1`) and `dash\www\v2\` | `dash\irdash.exe`, `dash\probe.exe` | Tray app. Local web server. Reads the iRacing SDK. Draws the top-screen dashboard, the delta bar and the side-screen gallery. Watchdog, Rig Doctor, career cache, sessions, benchmark, performance, corners. |
| Paddock add-on | `deck-intro\plugin.html`, `deck-intro\install.ps1` | Stream Deck plugin UUID `com.peter.rigintro` | Display name Paddock. SDK 2. Live screens: intro, FRIENDS, OVERLAYS, MY DRIVE (race setup), REPLAY, SOUND. Source version in `install.ps1` is `$ver` (1.7.0.0 adds ANALYSIS and SOUND; installed only after Peter clicks Install, C-42). The deck's old ANALYSIS feed is gone (W4-8): the deck's REVIEW arrows send `wb-*` commands, irdash keeps the last one in the state part `workbench` (`Workbench` in `workbench.cs`) and the review pages read it from `/state`. SOUND reads `/sound` (`dash\src\sound.cs`, which runs `irdeck sound ...`, `src\sound.cs`). The deck runs a new build only after Peter clicks Install. |
| MAIN page | `build-deck.ps1` | Stream Deck profile "iRacing GT3" | 32 keys, one row per stage of a session. Profile id `65E017A2-2219-43EE-A4E4-44D505F5B406` under `%APPDATA%\Elgato\StreamDeck\ProfilesV3`. |
| Overlays | irdashies, newest `%LOCALAPPDATA%\irdashies\app-*\irdashies.exe` | that exe | In-car widgets. Our presets are `overlays\presets\*.json`. irdashies does not reload `config.json` by itself; a change restarts it, and never while the car is moving. |
| CrewChief | `C:\Program Files (x86)\Britton IT Ltd\CrewChiefV4\CrewChiefV4.exe` | CrewChiefV4 | Spotter. Friends mode can change the name it says, and puts Peter's name back on exit. |
| Tests | `tests\*.ps1` | — | Each one dot-sources `tests\guard.ps1`. `tests\run-all.ps1` runs the safe set. |

`dash\src\vault.cs` and `dash\src\official.cs` compile into irdash. Both stay off until `dash\irdash.ini` says `vault=1` or `official=1`. Today both are `0`. They are not part of what Peter uses.

## Newer irdash parts (waves 13 to 19)

One row each. The header of each file says the rest.

| Part | What it is |
|---|---|
| `voice.cs`, the TALK flow | Peter speaks, the top screen shows what Paddock heard and will do. Path: the TALK key on MAIN (`GET /api/do?c=talk&a=toggle`) -> irdash starts `vault\bin\ffmpeg.exe` on the microphone (16 kHz mono, 10 s at most) -> one request to OpenAI or Gemini (key from `voice_key` in `irdash.ini`, else `dash\voice.key`) -> a plan (words plus presses) -> a 3 s window in which TALK cancels -> the same `/api/do` presses the deck keys send, so every guard applies. While a session is on, drive and restart answer NOT NOW and press nothing. `GET /api/voice` is the state: off, ready, key, listening, thinking, confirm, done, failed. The key is never logged or answered; the wav is deleted after the request. |
| `voicekey.cs` (PASTE KEY) | `/api/do?c=voicekey&a=paste` reads the PC clipboard once and keeps it in `dash\voice.key` only when it looks like a key (`sk-` or `AIza`, no spaces, 20 to 200 characters). RIG's VOICE row shows the provider word at once. |
| TALK key in the add-on | `deck-intro\plugin.html`, `Talk` in the live-key section: MAIN 7,0 is a live key, not a fixed picture. It sends the press itself and draws LISTENING with a countdown, THINKING, KEY NEEDED (amber) or TALK from `/api/voice`. It asks every 0.5 s only while busy, else once a minute with the summary. |
| `SimWatch` in `proc.cs` | Is the sim running? The kernel's process list is read into one kept buffer (about 1 ms a look, no .NET objects). The gallery (every 1.2 s showing, 2 s hidden) and `RigState` both ask it. `Proc` also keeps `ScanTicks` for the cost line. |
| `CostLedger` in `gallery.cs`, `perf_cost` | Where irdash's time goes. Stopwatch buckets (gallery tick, guard loop, doctor, jobs, state, pictures, rig probe, scans, http, sdk, recorder) are added from their own threads and emptied once a minute into one `irdash cost:` line in `irdash.log`: percent of one core, the UI thread, each bucket in ms, the three dearest HTTP routes. The line is written only in test mode or with `perf_cost=1` in `irdash.ini`. Skip rule: a minute in which a test held `dash\deploy.lock` or `dash\test-hook.on` writes `irdash cost: skipped (a test ran)` instead, because it measured the test. |
| Recorder: duplicate cuts, nameless sessions | `recorder.cs`: two incident cuts in the same second go in one clip (named by its second), so the session file is never blocked; a session's file waits at most 5 minutes for its own clips, then they are given up with one log line. `library.cs`: a session with no car or track (a `recovered-*` one) is named from the `.ibt` iRacing wrote while it ran (the nearest start, at most 10 minutes before), remembered, a miss retried after 10 minutes. |
| `kept` and `keptBy` | In the sidecar and `/api/library`. `keptBy` is `peter` (his KEEP or SAVE press), `auto` (a race of 5 minutes or more, kept by the rule), or empty. `kept` in the JSON means saved by either; FREE UP SPACE may take an `auto` one once it is shared, never a `peter` one. |

Other files under `dash\src\` are named in their own headers and in the docs they link to.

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

- Chrome, or Edge if Chrome is missing, in a kiosk on the top screen. Window title **iRacing Dash** (irdash finds that window by the title). Page `http://localhost:8199/v2/` because `irdash.ini` has `page=v2/`. Profile data is `dash\browser-profile\`.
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
| `/v2/` | the dashboard |
| `/health` | watchdog JSON |
| `/version` | the page, to decide when to reload |
| `/stream` | live telemetry (server-sent events) |
| `/api/do?c=<command>&a=<arg>` | add-on screens. Whitelisted. Friends, overlays, My Drive, replay, gallery, performance, and the same friends commands as below. One repeat guard first (`src/deckguard.cs`): the same command + argument within 0.7 s is dropped (steps such as deltaup, sndvol, rp*, wb-* and screen housekeeping are free). `shutdown` / `sleep` are taken only from this PC with the `X-Paddock: 1` header, kids lock off, within 5 s of the CONFIRM screen's `confirmarm` (`DeckGuard.PowerGate`); they start `irdeck power off --confirmed` / `power sleep --confirmed` (irdeck refuses `power off/sleep` without `--confirmed` or from a key exe). `key`shutdown` / `sleep` (only the CONFIRM screen sends them) start `irdeck power off` / `power sleep`. |a=shutdown|sleep` is refused. |
| `/api/guest/do?c=&a=` | friends screen |
| `/guest`, `/overlays`, `/replay`, `/gallery`, `/mydrive`, `/doctor`, `/career` | JSON for those screens |
| `/api/doctor/run` | run Rig Doctor (`?quiet=1` checks without showing the list) |
| `/api/test/...` | pretend session. Answers only while `dash\test-hook.on` exists and `Sdk.RealBusy()` is null. Otherwise 409 if he is racing or about to, else 404. `/api/test/end` always stops a pretend session. Never reachable from the LAN. |
| `/cars/<carpath>.jpg`, `/cars/manifest.json`, `/cars/need?path=` | iRacing's OWN car pictures (CP-1; `dash\src\cars.cs`, `dash\www\v2\carpics.js`, `paddock\cars\`): the small picture (480x270) iRacing's image server shows for each car, kept on disk, one file per CarPath (`manifest.json` has source URL + CarID, `catalog.json` every car the server has). RACE tower + header chips, CAREER race rows and HOME show them; a car with no picture shows nothing. `need` fetches a missing one in the background, one file at a time, NEVER while a session is on (`Sdk.RealBusy`); `tools\cars-build.ps1` makes the first set from his telemetry. |
| `/analysis/raw?id=&from=&to=&hz=` | ALL THE DATA (`dash\src\rawdata.cs`, `dash\www\v2\rawdata.html`): every channel of any drive over time (speed mph, pedals, steering, gear, RPM, lap distance, GPS, wheel speeds, g, fuel), events (pit lane, line crossings, incidents, off-tracks), the laps as blocks, and a plain summary. Needs no full lap. A lap that is not full (out, in, pit, cut short) is served by the lap engines over the stretch it covers (`dash\src\partial.cs`: `partial` in the reply, NaN where it was not driven); the deep dive answers 200 `partial:true` with the reason. 503 while he drives; the newest file while the sim runs is refused. |
| `/home`, `/home/hero` | Paddock HOME on the top screen (`dash\src\home.cs`, `dash\www\v2\home.js`): name, number, PB per track, last session, the hero picture (`paddock\home\hero.jpg` wins; stand-in with credit until then). |
| `/share/make`, `/share/status`, `/share/video` (Range), `/share/open`, `/share/jump`, `/share/test/frame` | the share studio (`dash\src\share.cs`: overlay drawing, ffmpeg/NVENC job queue, `Analysis.ShareCollect` reads the lap's own .ibt records) and the replay jump (`dash\src\replayjump.cs`, SDK broadcast through `Replay`). `/share/open`, `/share/jump` and `/share/test/*` are this PC only (404 for the phone, `Phone.Hidden`). Docs: `docs\vault.md` "Share video". |
| `/phone/`, `/phone/state`, `/phone/qr`, `/phone/pair`, `/phone/devices`, `/phone/revoke` | the iPhone app (`dash\www\phone`, `dash\src\phone.cs`). `/api/do?c=key&a=<name>` runs `keys\<name>.exe`, the deck's own key. |

**The phone.** irdash listens on the LAN address only while `dash\phone-allowed.txt` exists (written by `tools\phone-allow.cmd`, Peter's double-click: firewall rule `Paddock phone (irdash 8199 in)`, Private profile, local subnet, `irdash.exe` only; `phone-undo.cmd` reverses it). Checked every 30 s, no restart. A request that is not from this PC needs a pairing token (cookie `pt`, header `X-Paddock-Token` or `?t=`), except the app's own files and `/phone/pair`. Tokens are SHA-256 hashes in `dash\phone-tokens.txt`; the one-time code (10 min, single use) comes from `/phone/qr`, localhost only, drawn as a QR on HOME (writer in `phone.cs`, decoder check in `tests\phone-test.ps1`). `?asphone=1` makes any local request go through the same gate (stricter only) for tests. The Host check also accepts the bound LAN address, nothing else. |

A command the whitelist does not know gets HTTP 400 and the body `no`.

## Folders

| Path | Holds |
|---|---|
| `src\` | irdeck C# |
| `keys\` | one exe per MAIN key, plus `keys.map` (`name=command`) |
| `dash\` | `irdash.exe`, `probe.exe`, `irdash.ini`, `irdash.log`, `build.ps1`, `career-cache.tsv` (column 22 = did the car leave pit road; a session with no lap that never left it, or that a test started, is a "short run": not an outing, seat time or the HOME car), `timings.tsv`, `start-mark.txt` (label TEST when a test that owns the sim pressed START), `test-sessions.txt` (the runs a test started: start and end, UTC ticks), `deploy.lock` (only while a test holds it), `test-hook.on` (only while a test holds it) |
| `dash\src\` | irdash C# |
| `dash\www\v2\` | the dashboard Peter sees |
| `dash\www\` | the older dashboard. `page=v2/` means it is not the one on the top screen. |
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
