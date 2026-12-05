**The deck's words and pictures live in `deck\layout.json`** (W3-4). `build-deck.ps1` draws the static keys from it, but the add-on paints its opener keys (AI RACE, FRIENDS, OVERLAYS, SOUND, RACES, RIG, AC, REPLAY, SHUT DOWN / SLEEP PC) from the copy packaged with it (`layout.js`, made by `install.ps1`). So a label, glyph or colour change needs BOTH: bump `$ver`, `tools\addon-update.ps1`, then `tools\deck-refresh.ps1`. Pictures to look at first: `deck\preview-MAIN.png`, `-QUIT` (D7: the MORE page is gone; THANKS is on MAIN, LOCK on QUIT) (`tools\deck-render.ps1`).
# Paddock: operations

Build, deploy, test and recover. Run every command from PowerShell on this PC. The repo is `C:\Users\peter\iRacingDeck`. Nothing here needs a download, an install, or a password.

Agents do not run `deck-intro\install.ps1` or `build-deck.ps1`. Those are in section 10 for the lead. Peter clicks Install himself.

## 1. Is the rig free?

```
& 'C:\Users\peter\iRacingDeck\irdeck-cli.exe' state
```

Read the last line.

| Last line contains | Meaning | Deploy, restart, or a test that touches an app |
|---|---|---|
| `telemetry=on` or `onTrack=True` | He is in a session. | No. |
| `sim=True` | The sim process is up (loading counts). | No. |
| `sim=False` and `telemetry=off` | The sim is not running. | Yes, unless a START key was pressed in the last 10 minutes (below). |

`ui=True` only means the iRacing app is open. That is normal when he is out of the car.

Also look at `dash\start-mark.txt`. A test or irdash writes it when a session starts. If the stamp is under 10 minutes old and the second field is not `TEST`, treat the rig as busy. `dash\build.ps1` and `tests\guard.ps1` both do this (`Get-RigBusy`). `build-irdeck.ps1` does not: it only refuses when the state line contains `telemetry=on`. Wait until `sim=False` anyway. Replacing `keys\*.exe` while the sim process is up is the wrong time.

Compiling with `-NoDeploy` does not restart anything. That is allowed while he is in the car. Section 4.

## 2. Build and deploy irdeck

New C# for irdeck goes in `src\` and onto the `$src` line in `build-irdeck.ps1`. The compiler is Windows' own `csc` (C# 5). No SDK, no NuGet.

Compile only, output in `<repo>\.build\ird` (per checkout, ignored by git):

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\build-irdeck.ps1 -NoDeploy
```

Exit 0 and the line `built in ... (not deployed)` means both exes compiled. Exit 1 and `build failed (irdeck.exe)` or `build failed (irdeck-cli.exe)` means the compiler printed an error above that line. Nothing was copied.

Deploy (rig free, section 1):

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\build-irdeck.ps1
```

What it does:

1. Compiles `irdeck.exe` and `irdeck-cli.exe` into `%TEMP%\ird`.
2. Runs `irdeck-cli.exe state`. If that line contains `telemetry=on`, it prints `iRacing is in a session - deploy when you are out of the car.` and exits 1. The new exes stay in `%TEMP%\ird`. Run the same command again when section 1 is clear. Do not copy them by hand.
3. Copies both exes into `C:\Users\peter\iRacingDeck\`.
4. Copies the new `irdeck.exe` over every `keys\*.exe` whose hash matched the old `irdeck.exe`.

Success is the line `deployed irdeck.exe and irdeck-cli.exe; updated N of M key copies`. A warning `key <name> is in use` means that one file was locked (Stream Deck had it open). It keeps the old exe. Run the deploy once more when the rig is free; the next run updates keys that still match the previous hash.

## 3. Build and deploy irdash

This is the only way to put a new `irdash.exe` on the rig. New C# goes on the `$src` line in `dash\build.ps1`. `dash\src\probe.cs` is a separate program; the script already compiles it.

Compile only, output in `%TEMP%\irdash-build-<pid>`:

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\dash\build.ps1 -NoDeploy
```

Exit 0 and `built in ... (not deployed)`. Exit 1 and `build failed (irdash.exe)` or `build failed (probe.exe)` is a compiler error. Nothing was stopped or copied.

Deploy (rig free, section 1):

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\dash\build.ps1
```

What it does, in order:

1. Compiles `irdash.exe` and `probe.exe` into `%TEMP%\irdash-build-<pid>`.
2. Dot-sources `tests\guard.ps1`. If `Get-RigBusy` returns a reason, it prints `not deployed: <reason>` and exits **2**. The new build stays in that temp folder.
3. If `dash\deploy.lock` exists and is under 15 minutes old, it prints `not deployed: a test holds the deploy lock (...)` and exits **2**.
4. Waits up to 120 seconds on the mutex `Local\paddock-irdash-deploy`. If it cannot take it, it prints `not deployed: another deploy is in progress` and exits **2**.
5. Checks `Get-RigBusy` again.
6. If irdash was running, stops it, copies both exes into `dash\`, and starts `dash\irdash.exe` through Explorer. If it was not running, it copies the files and does not start it.
7. If the copy throws, it prints `deploy FAILED: ...`, starts the old irdash again through Explorer when it had been running, and exits 1.

Success is `built C:\Users\peter\iRacingDeck\dash\irdash.exe and probe.exe`. Exit 2 means try the same command later. Do not copy the temp exe over `dash\irdash.exe` yourself, and do not kill irdash, irdashies, CrewChief or Stream Deck to force it.

`www` files need no compile. The dashboard reads them from `dash\www`. It reloads when `/version` changes, and it waits until he is off track.

## 4. Compile while he is in the car

Allowed: edit source and `dash\www`, and the two `-NoDeploy` commands above. Also allowed later: an offline test that only reads old `.ibt` files.

Not allowed until section 1 is clear: either deploy, `install.ps1`, `build-deck.ps1`, starting or stopping an app, a test that uses the test hook, opening windows on his screens.

## 5. Run the tests (run-all)

One command. It waits until the rig is free. It does not deploy.

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\run-all.ps1
```

Optional:

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\run-all.ps1 -Only corners,perf
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\run-all.ps1 -WaitMinutes 90
```

`-WaitMinutes` defaults to 90. `-Only` takes the short names below, separated by commas.

What it does:

1. Sets its own priority to BelowNormal.
2. Takes mutex `Local\paddock-run-all`. If another run-all (or `run-replay-live.ps1`) holds it, it prints `run-all is already running.` and exits 0. That exit code is not a test result. Wait for the other run. Its summary is still `tests\run-all.last.txt` from that other run.
3. For each test, waits until `Get-RigBusy` is clear, `dash\deploy.lock` is absent or older than 15 minutes, and `dash\test-hook.on` is absent. It polls every 30 seconds, up to `-WaitMinutes`.
4. Runs that test in a child PowerShell. Writes the transcript to `tests\last\<name>.txt`.
5. Writes every summary line to `tests\run-all.last.txt` and prints the same lines.

The process exit code is not the result. Read `tests\run-all.last.txt`.

| Line | Meaning |
|---|---|
| `corners      75 ok,  0 FAIL  (exit 0, 40 s)` | That test passed. The counts are lines matching `ok` and `FAIL`. |
| `data          3 ok,  3 FAIL  (exit 1, 90 s)` followed by indented `FAIL` lines | Those checks failed. The indented lines are the reasons. |
| `friends-live SKIPPED: Peter used the PC less than 10 minutes ago` | The wait ended and this test never started. |
| `friends-live SKIPPED: the iRacing sim is running` | Same, for a busy rig. |
| `(no ok/FAIL lines: ...)` | The script produced no checks. Read `tests\last\<name>.txt`. |

A clean run is every line at `0 FAIL`, no `SKIPPED`, and no `(no ok/FAIL lines)`.

### How a wave's tests are run (W17-D, 2026-12-04)

The full set takes hours, so a wave uses three runs:

| When | Command | What runs |
|---|---|---|
| Each card, before its report | `tests\run-all.ps1 -Changed` | The fast lints (bom-lint, names, design-lint, dead-code, guide-lint, ignore) and every suite whose `$touches` globs match a file changed since `origin/main` or in the working tree. It prints each changed file, each picked suite with the file that picked it, and `no suite touches <file>` for the rest. `-Changed -List` prints that plan and runs nothing. |
| Once before a deploy (lead) | `tests\run-all.ps1` | The full registered set, as before. |
| The away slot, nightly | `tests\run-all.ps1 -Nightly` | The long suites first (recorder, race-page, shell, deck-airace, mydrive, review-card, copy-lint: about 22 minutes together), then the full set. `-Nightly -List` prints the order. |

`$touches` in `run-all.ps1` lists, per suite, the source and test files it covers (path globs from the repo root, forward slashes). A new suite needs a line there; `run-all -SelfTest` fails without one. Generous is right: a miss is worse than an extra run. The self-test also lists every check title that carries a literal count such as `(11:` or `(32)`: the code owns that number, so a test derives it instead (an HTTP status like `(403)` is not a count).

**Approving a MAIN grid change.** The approved MAIN grid is `tests\approved\main-grid.tsv` (page, column, row, word; one line per cell). After a change to `deck\layout.json`:

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\keys-test.ps1 -Approve
git diff tests/approved/main-grid.tsv
```

`-Approve` rewrites the file from `deck\layout.json` and prints the cells that changed. That diff is the review: commit it with the layout change. `keys-test -GridOnly` checks only the grid against the file (offline: no build-deck, no key exes). `*.tsv` is in `.gitignore`, so the first commit of the file needs `git add -f`.

Tests, in order:

| Name | Script | Extra argument | Waits until he has not touched the PC for 10 minutes |
|---|---|---|---|
| corners | `corners-test.ps1` | | no |
| perf | `perf-test.ps1` | | no |
| pbdelta | `pbdelta-test.ps1` | | no |
| bench | `bench-test.ps1` | | no |
| data | `data-test.ps1` | | no |
| overlays | `overlays-test.ps1` | | no |
| dialog | `dialog-links-test.ps1` | | no |
| friends | `friends-test.ps1` | | no |
| friends-live | `friends-live-test.ps1` | | yes |
| replay | `replay-test.ps1` | | no |
| mydrive | `mydrive-test.ps1` | `-DeckOnly` | no |
| deckspeed | `deck-speed-test.ps1` | | no |
| gallery | `gallery-test.ps1` | `-PeterIsAway` | yes |

`friends-live` and `gallery` will not start until keyboard and mouse have been idle for 10 minutes. run-all applies that to the whole script, so their offline checks also wait. If he uses the PC during the 90 minutes, those two lines say `SKIPPED` and the others still run. To include them, start run-all when he is away, or run them on their own after 10 quiet minutes (section 6).

Screenshots land in `tests\shots\`.

## 6. Tests that run-all does not start

These start the real sim or click in the iRacing app. Run them only when section 1 is clear and he has been away from the keyboard and mouse for 10 minutes. Each script calls `Assert-RigFree -NeedAway` before that part.

Live replay. It waits up to 180 minutes for a free rig and 10 quiet minutes, then runs `replay-test.ps1 -Live`. Output: `tests\last\replay-live.txt`. Same mutex as run-all, so it waits if run-all is in progress.

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\run-replay-live.ps1
```

Friends live section, on its own. The offline section runs whenever the sim is stopped. The Test Drive runs only after 10 quiet minutes; otherwise the script prints `PENDING live:` and the exact command to repeat.

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\friends-live-test.ps1
```

Action keys (real sim). Flags `-NoFriends` and `-NoTestDrive` exist; omit them for the full test.

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\actions-test.ps1
```

My Drive including the real START (run-all already ran the deck-only part):

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\mydrive-test.ps1
```

Gallery window part, when run-all skipped it. Without `-PeterIsAway` the script runs the file checks and skips the windows if he is not away (exit 4, pending line in the output).

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tests\gallery-test.ps1
```

Not in run-all, and not required to call the suite green: `vault-test.ps1`, `official-test.ps1`, `tv-test.ps1`, `doctor-test.ps1`. Vault and official stay switched off in `irdash.ini`.

**The nightly check (W5-4).** At 03:00 local (or the first tick after 03:00 if irdash was down then, until 06:00) irdash itself starts `tests\nightly.ps1` hidden at BelowNormal, 12-minute kill. No Windows task: irdash runs all day under the logon task. It starts only when `RigState.Busy` is null and the PC has had 10 minutes without keyboard/mouse (a locked PC is fine). The check clicks nothing and never starts the sim: `irdeck-cli state`, five dry key runs (keys-test section 8), `/health`, the Rig Doctor's own run, then ONE real Stream Deck restart through irdash (`/api/nightly/deck`, the watchdog's restart) and a wait for the app and the add-on to come back. It writes one line to `tests\nightly.txt` (60 kept; the state part `nightly` and RIG show the last) and the full log to `tests\last\nightly-<day>.txt`. The recorder has no dry self-test, so the line says "not checked" for it, and for the deck's start page. `nightly=off` in `dash\irdash.ini` stops it. By hand (lead, rig free, PC left alone, `dash\test-hook.on` present): `GET /api/nightly/run` with header `X-Paddock: 1`, then read `tests\nightly.txt`. Never run `tests\nightly.ps1` from a worktree against the live irdash: it restarts Stream Deck. Test: `tests\nightly-test.ps1` (offline).

## 7. Guard, lock, mutex

**Guard.** Every test starts with:

```
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
```

and calls `Section 'n. ...'` before each part (that calls `Assert-RigFree -Where` and throws, so the test's `finally` puts things back). `Assert-RigFree -NeedAway` also requires 10 minutes with no keyboard or mouse input.

`Get-RigBusy` returns a reason when `iRacingSim64DX11` is running, or when `dash\start-mark.txt` shows a non-TEST start under 10 minutes old. A test that started the sim itself sets `$env:RIG_TEST_OWNS_SIM=1` so its own sim does not trip the guard.

If the guard stops a test at the door, the output is `NOT SAFE TO TEST: ...` and the exit code is 3. Nothing was changed.

**Test hook.** irdash answers pretend-session routes only when the file `dash\test-hook.on` exists and `Sdk.RealBusy()` is null. RealBusy is the same idea as the guard: sim process, SDK connected, or a START key in the last 10 minutes. A refused hook is HTTP 409 and a line `test hook refused:` in `dash\irdash.log`. Tests create the file and delete it in `finally`.

**Deploy lock.** A test that needs the running irdash writes `dash\deploy.lock` (the text is the test name and the time) and deletes it in `finally`. `dash\build.ps1` and run-all treat a lock under 15 minutes old as held. An older lock is ignored.

**Mutexes.**

| Name | Who | If it is taken |
|---|---|---|
| `Local\paddock-irdash-deploy` | `dash\build.ps1` | the other deploy waits up to 120 seconds, then exits 2 |
| `Local\paddock-run-all` | `tests\run-all.ps1`, `tests\run-replay-live.ps1` | run-all exits 0 with `run-all is already running.`; the live replay runner waits |
| `Local\IRDashSingleInstance` | `irdash.exe` | the second process asks the first to open the dashboard and exits |
| `Local\irdeck-key-<name>` | a MAIN key exe | a repeat press within 0.7 seconds is ignored |
| `Local\irdeck-ovl` | overlay edits | one edit at a time |
| `Local\irdeck-mydrive-ui` | My Drive, and the official-racing draft, when they click in the iRacing app | one of those passes at a time |

## 8. Logs

| File | What a line looks like | When it is useful |
|---|---|---|
| `irdeck.log` | `yyyy-MM-dd HH:mm:ss.fff  <message>`. Deleted when it grows past 200000 bytes. | Every key command. `rigon:` lines are the boot sequence. `state:` is the rig check. |
| `dash\irdash.log` | irdash's own lines (`irdash starting on port 8199`, `watchdog:`, `test hook refused:`, `deploy` is not here) | Dashboard, doctor, delta bar, gallery, a refused test hook |
| `dash\timings.tsv` | boot, START, in-car, sim exit | Rig Doctor and the idle screen |
| `dash\probe.txt` | what `probe.exe` could see | Doctor thought an app was missing and it was only a private AppData |
| `tests\run-all.last.txt` | one line per test | The result of the last run-all |
| `tests\last\<name>.txt` | the full transcript | The FAIL lines and anything before them |
| `tools\quiet-pc.log` | `yyyy-MM-dd HH:mm:ss  on (admin): UsoSvc: stopped; ...` one line per run of `tools\quiet-pc.ps1` (admin = the task, user = irdash's OneDrive half) | Quiet PC (W5-2): what was paused at session start and handed back at the end; "running again while Quiet PC is on" = Windows restarted Windows Update |
| `%APPDATA%\Elgato\StreamDeck\logs\StreamDeck.log` | Elgato's log | Watchdog reads the tail for USB disconnects |

**The cost line (W16-B, W18-A): `perf_cost=1`.** To measure what irdash costs on a quiet PC, the lead sets `perf_cost=1` in `dash\irdash.ini` (irdash looks once a minute, no restart). irdash then writes two lines a minute to `dash\irdash.log`: `gallery: showing n ticks ...` and `irdash cost: 2.61 % of one core (...), ui thread ... ms cpu; gallery tick ..., guard loop ..., doctor ..., jobs ..., state ..., pictures ..., rig probe ..., scans ..., http ..., sdk ..., recorder ... ms; top routes /state 9 ms, ...`. The skip rule: a minute in which a test held `dash\deploy.lock` or `dash\test-hook.on` is written as `irdash cost: skipped (a test ran)` with no numbers, because it measured the test. Read the lines from a minute with no skip before and after. Turn it off after measuring: remove the key or set `perf_cost=0`. Tests write the same lines on their own (test mode), never on Peter's rig.
**Quiet PC (W5-2)** is two files Peter clicks once: `tools\quiet-pc-setup.cmd` (registers the tasks "Paddock Quiet PC on/off", highest privileges, no trigger, writes `data\quiet-pc\setup.json`) and `tools\quiet-pc-setup-UNDO.cmd` (hands everything back, deletes the tasks and the json). Never run either yourself. Read the state any time, no administrator: `powershell -ExecutionPolicy Bypass -File tools\quiet-pc.ps1 -Status`; `-Preview` shows what an "on" would do. irdash runs the tasks (`schtasks /Run`) at session start/end and at its own start if the PC was left quiet; `dash\irdash.log` has one `quiet pc on|off:` line each.

`irdeck-cli.exe` also prints its log line to the console. `irdeck.exe` only writes the file.

## 9. Recover

Do these only when section 1 says the rig is free, unless the row says the watchdog already did it.

**irdash deploy exited 2.** Read the `not deployed:` line. Wait until that reason is gone (sim closed, START older than 10 minutes, lock older than 15 minutes, or the other deploy finished) and run `dash\build.ps1` again. The compiled files are in the `%TEMP%\irdash-build-<pid>` folder named in the message. They are not installed.

**irdash deploy printed `deploy FAILED`.** The copy could not replace the exe. If irdash had been running, the script started the old exe through Explorer. Close whatever is locking `dash\irdash.exe` (a second build, a test still running) and run `dash\build.ps1` again.

**irdash is not running and the top screen is blank.** Start it through Explorer so it is not tied to the window that launched it:

```
Start-Process explorer.exe -ArgumentList '"C:\Users\peter\iRacingDeck\dash\irdash.exe"'
```

A second start while one is already running is harmless: mutex `Local\IRDashSingleInstance`, then `GET /api/open`.

**A message says irdash could not use port 8199.** Do not change `port=` in `irdash.ini`. The add-on and the tests call 8199. When the rig is free, run `dash\build.ps1`. That stops a stuck irdash and starts a fresh one. If the message comes back, something else is listening. Find it with `netstat -ano -p tcp | findstr :8199` and stop that process only if it is not the sim and section 1 is clear.

**A key still runs old code after an irdeck deploy.** The deploy warned that the exe was in use. Run `build-irdeck.ps1` again when the rig is free.

**`deploy.lock` or `test-hook.on` left behind.** A test deletes both in `finally`. If a test was killed, the lock blocks deploy for 15 minutes and the hook can answer pretend-session routes. Confirm no `powershell` is running a script under `tests\`, then delete `dash\deploy.lock` and `dash\test-hook.on`. A lock older than 15 minutes does not block deploy.

**run-all says it is already running.** Another run holds `Local\paddock-run-all`. Leave it. Read `tests\run-all.last.txt` when `run-all finished` appears at the bottom. Do not start a second one.

**Stream Deck keys are dead, sim is not running.** irdash's watchdog restarts Stream Deck after 10 seconds away, or after a USB blip if the device is still plugged in. If the keys are still dead after a minute, look for `watchdog:` in `dash\irdash.log`. When section 1 is clear, the RIG ON key (or `irdeck.exe rigon`) starts Stream Deck and the rest. Give boot a minute: at logon, Stream Deck is given the machine first.

**Sim stuck on a black launch, and he is not in a session.** The watchdog ends `start_protected_game` and a frozen `iRacingSim64DX11` and starts the iRacing UI again. It will not do that while the SDK is connected, and it stops after three tries in an hour. The line is `watchdog: cleared a stuck launch`. He starts the session again from the UI. If the watchdog has given up, quit the iRacing UI from its own window when section 1 is clear and press RIG ON.

**Dashboard shows yesterday's layout during a race.** It is waiting on purpose. It reloads after he leaves the track.

**Boot starts everything at once and the deck is slow.** Delete `boot-stagger.off` if that file is in the repo root. The next logon then waits for Stream Deck before the other apps. The log line is `rigon: Stream Deck is ready after N s`.

**Bring the whole rig up.** Press RIG ON, or run:

```
& 'C:\Users\peter\iRacingDeck\irdeck.exe' rigon
```

Logon already runs `irdeck.exe rigon --boot` via the task "iRacing Rig". Do not create a second task.

## 10. Stream Deck add-on and MAIN page (lead only)

Agents never run these. One batch; the add-on needs no click any more (below).

Add-on, after `deck-intro\plugin.html` changes (W1-8, 2026-11-14: irdash installs it, nobody clicks Install). Bump `$ver` in `deck-intro\install.ps1` first (Stream Deck treats a higher version as an update), then, with the rig free (`irdeck-cli.exe state` shows sim=False):

```
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tools\addon-update.ps1
```

It stages the folder (`install.ps1 -Stage` builds `deck-intro\build\com.peter.rigintro.sdPlugin` and stops), then asks irdash (`/api/do?c=addoninstall`, header `X-Paddock: 1`). irdash, which runs outside the Claude app's AppData redirect (CLAUDE.md rule 3), swaps the folder into `%APPDATA%\Elgato\StreamDeck\Plugins` (copy to `.new`, installed to `.old`, `.new` into place, a failure puts the old one back), stops Stream Deck, sets the deck to MAIN, starts it and waits for the add-on to connect. The last line is `Add-on x.y.z.w installed and running` (exit 0); anything else exits 1 and says why (`copied, but it has not connected yet - look at the deck`). The real connect took 40 to 141 s on the nights of 2026-12-04 and 05, longer than the script's wait. That line is then not a failure: irdash flips the install record to done when the add-on connects within 3 minutes (`addon: ... update done` in `dash\irdash.log`; `GET /api/addon` says `connected:true`). Same version already installed = nothing is restarted. `GET /api/addon` says `{"installed","staged","connected"}`; irdash.log has the `addon:` lines. It refuses during a session (guarded command). The deck blinks off and back on MAIN within about 20 s.

The package route (`deck-intro\install.ps1` without `-Stage`, opens a `.streamDeckPlugin`, Peter clicks Install) is only for a brand-new PC: a hand-copied folder never gets the bundled profiles registered; an update over an existing install keeps them.

**Order matters (2026-10-18):** when the add-on version changed, let `tools\addon-update.ps1` finish FIRST, then run the MAIN page steps below. Stream Deck's install rewrote the MAIN profile and its key pictures went missing (112 'custom image missing' lines, blank keys) after a build-deck done before the install. Run build-deck again after the install and the deck is whole.

**Use `powershell -ExecutionPolicy Bypass -File tools\deck-refresh.ps1`** for the MAIN page: it closes Stream Deck, runs build-deck, starts it, and CHECKS that every page the build wrote (QUIT, MAIN) kept one picture per key (Stream Deck sometimes dropped the MAIN page at start; it retries up to 4 times). The manual steps below are what it does.
The likely cause of that drop (found 2026-10-23): build-deck named MAIN as the profile's Default page too, and Stream Deck logged "Failed to map default page" for it. Stream Deck's Default page must be its own hidden empty page outside the page list (every profile it makes is like that); build-deck now writes one. Current = MAIN is what opens the deck on MAIN.

MAIN page, after `build-deck.ps1` or `keys\keys.map` changes. Stream Deck must be closed or the script throws `Close Stream Deck first`. When section 1 is clear:

```
Get-Process StreamDeck -ErrorAction SilentlyContinue | Stop-Process
powershell -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\build-deck.ps1
Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = '"C:\Program Files\Elgato\StreamDeck\StreamDeck.exe" --runinbk' }
```

The CIM start keeps Stream Deck out of a packaged app's private AppData. Success is a line that starts with `built: LEAVE`. Preview without touching the profile: `build-deck.ps1 -Preview` (writes `deck\keys\`, `deck\preview-*.png` and `%TEMP%\PaddockPreview-*`).

`-Preview` is the only deck command that is safe while he is in the car. The real build is not.

## 11. Do not

- Do not write `Documents\iRacing\`, `controls.cfg`, or anything under `C:\Program Files (x86)\iRacing\`. Graphics changes go through `gfx-set.ps1`, which backs up and refuses while the sim runs. It is not part of a normal build.
- Do not change port 8199, the exe names, the add-on UUID, or the logon task command.
- Do not deploy irdash except with `dash\build.ps1`.
- Do not kill irdash, irdashies, CrewChief or Stream Deck by hand during a session. Section 9 is the recover path when the rig is free.
- Do not run a test that fails `Assert-RigFree`. Exit 3 means stop.
**Use `powershell -ExecutionPolicy Bypass -File tools\deck-refresh.ps1`** for the deck pages (W3-4): it first makes the key pictures (`build-deck.ps1 -Preview`, headless Chrome) while Stream Deck still runs and stops with Stream Deck untouched if that fails; then it closes Stream Deck, runs `build-deck.ps1 -NoRender`, starts it, and CHECKS that the build printed `built:`, that the profile lists exactly the page ids the build printed (`pages:`), and that every page (QUIT, MAIN) kept one picture per key (Stream Deck sometimes dropped the MAIN page at start; it retries up to 4 times). A `NOT DONE` line from build-deck (a key left off because the installed add-on lacks its action: run addon-update first) makes it exit 1.

## 12. How deploys and checks were run, waves 21 to 39 (2026-12-04 and 05)

This is what the lead did every time, all with the sim off. Section 1 still decides when.

**Deploy only what changed.** There are four separate deploys. `dash\www` needs none: a merge to main is live on the next dashboard reload. irdash C# needs `dash\build.ps1`. irdeck C# needs `build-irdeck.ps1` (it overwrites every `keys\*.exe`). The add-on needs `tools\addon-update.ps1`; a layout change also needs `tools\deck-refresh.ps1`, which kills the Stream Deck app for about 15 s. Do not run one because another ran.

**irdash.** Deploy with the sim off and no START in the last 10 minutes. Check `/health` answers at once afterwards. The restart clears the add-on's install record (it then reads null) and the add-on reconnects within seconds.

**The add-on.** Bump `$ver` in `deck-intro\install.ps1`, run `tools\addon-update.ps1` (section 10). Connect takes 40 to 141 s and the record flips to done by itself. Never deploy irdash in the 3 minutes after an add-on install: the restart clears the record before the late flip. After a layout change run `tools\deck-refresh.ps1` once the add-on is connected, and look at the deck pictures.

**The night window.** The nightly check runs at 03:00 and restarts Stream Deck on purpose. Keep 02:55 to 03:15 free of live suites: it writes `skipped, another test was using the rig` if a test holds `dash\test-hook.on` or `dash\deploy.lock`. A skipped night is re-run by hand: with `dash\test-hook.on` present, the sim off and the PC left alone for 10 minutes, `GET /api/nightly/run` with header `X-Paddock: 1`, then delete the hook file and read the last line of `tests\nightly.txt`. HOME then stops saying NIGHT NOT DONE.

**The sweep after a word wave.** A wave that rewords labels can break suites its builders never ran (two `spot-test` expectations broke on 2026-12-05). After such a wave the lead runs `tests\run-all.ps1 -Only <names>` for the suites no builder ran, and reads every FINAL line. `-Changed -List` shows which suites a diff touches.

**Builders' worktrees lack the key exes and data.** A git worktree has no `irdeck.exe`, `irdeck-cli.exe`, `keys\*.exe` or `data\` (they are ignored by git). `deck-screens`, `deck-behaviour` and the other deck suites need them. The lead copies `irdeck.exe`, `irdeck-cli.exe` and `keys\` into the worktree, runs those suites, and removes the copies. A suite that calls the live irdash from a worktree stops with `NOT RUN: worktree (live irdash is main's)` unless the lead sets `PADDOCK_LIVE_FROM_WORKTREE=1`; `Get-LiveRoot` in `tests\guard.ps1` finds main's hook and lock from a worktree. Never commit those copies.

**A refused request in a PowerShell 5.1 test.** Windows PowerShell's `Invoke-WebRequest` consumes a 4xx body before the `catch`, so reading the response stream gives an empty string. Read it from `$_.ErrorDetails.Message` first (the `Http` helper in `tests\phone-test.ps1` does). Three phone checks looked red on 2026-12-05 for that reason alone.

**The nightly test order** (`run-all.ps1 -Nightly`): the six fast lints, `worktree-guard`, `voice`, `voicekey`, the long suites with `recorder` last, then the rest. `-Nightly -List` prints it. A test hook, `dash\deploy.lock` and a live suite never overlap the 03:00 check.

**Morning checks** (GET or a picture only; from findings-pass-21):

1. `/health`: Stream Deck, iRacing UI, CrewChief, overlays, SimHub, wheel and ButtKicker all ok, sim off.
2. `GET /api/addon`: `connected:true` and the installed version equals `$ver`.
3. `tests\nightly.txt`: the last line ends `all good`. If it says skipped or did not finish, see the night window above.
4. One picture of the top screen after HOME (labels in caps; `tests\live-shots.ps1` is GET only).
5. `irdeck.log`: the `rigon:` and `tunerbox:` lines after the first HOME press; the `[key]` lines after his first presses (a first run of a rebuilt key exe can be slow while Windows scans it).
6. `dash\irdash.log`: no `403` on `/api/voice`, one `library: start scan ... (sliced)` line after the start.
