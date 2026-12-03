# Race screen audit (2026-12-02)

Peter's verdict: the race UI "sucks". He named split times at 1 decimal, no lap numbers, no position numbers on the map, and "barely any details during the race".
This is an audit of what is on the screen today and why. It changes no code.

**What is live.** The top screen runs the shell (`dash/www/app/shell.js`; irdash `Page = "app/"`, `dash/src/irdash.cs:1816`).
While Peter drives, the shell puts `dash/www/v2/race.html` in an iframe over everything (`app/shell.js:228`). The switch needs four things: `rig.driving`, irdash answering, a frame less than 3 s old, and no replay (`app/shell.js:236-240`).
The page has two script files of its own:
- `dash/www/app/pages/race.js` (478 lines), which does all the drawing.
- `dash/www/v2/race.css`, for the layout.

It also uses the shared helpers `app/lib/format.js`, `app/lib/data.js` (the one connection) and `app/lib/map.js` (the track map, loaded as a module, `race.js:51`).
The old `v2/ui.js` and `RaceSwitch` are only used by the old HOME (`v2/index.html`). Its flag table lives on in `app/lib/flags.js`.

**Where the data comes from.** The page never polls. It gets everything from one SSE stream, `/stream?state=1&set=race&hz=15` (`app/lib/data.js:109`, `irdash.cs:863-875`):
1. **Telemetry frames, 15 Hz.** These carry exactly the 28 channels of `Sdk.RaceSet` (`dash/src/sdkreader.cs:70-74`). A missing channel is sent as `null` (`sdkreader.cs:405`).
2. **State part `race`.** Built by `StateBuilder.RacePart` (`dash/src/statebuilder.cs:355-396`). It is pushed every 250 ms while he drives (`irdash.cs:833`) and is `null` when he is not driving.
3. **State part `session`.** This is the YAML, parsed once per SessionVersion (`statebuilder.cs:400-445`). It keeps only these keys:
   - `DriverKeys` (`statebuilder.cs:413`)
   - `SessionKeys` with `ResultsPositions` (`statebuilder.cs:414-415`)
   - `WeekendInfo` (all of it)
   - `SplitTimeInfo.Sectors` (`statebuilder.cs:443-444`)
4. **One `/trackmap` fetch per track** (`app/lib/map.js:153`, `irdash.cs:750`).

**How often it draws.** `race.js` draws every 260 ms, about 3.8 times a second (`race.js:22`, `race.js:52`). A gap or interval is rewritten only when its text changes, and never twice inside 250 ms (`race.js:446-450`). The header comment (`race.js:10`) states the rule as "written only when its tenth changes".

---

## 1. What the race screen shows now

Screen 1920x1080. Fonts come from `app/design.css:17`: `--t-display` 96 px, `--t-title` 56 px, `--t-read` 36 px, `--t-body` 24 px. The font is Bahnschrift with tabular numbers.
Zone boxes are in `v2/race.css:3`:

| Zone | Box (x, y, w, h) |
|---|---|
| A | 24,24,1872x96 |
| B | 24,136,912x288 |
| C | 24,440,912x360 |
| D | 24,816,912x240 |
| E | 952,136,944x920 |

### Zone A, the strip (`race.js:206-239`, `race.css:15-41`)

| Element | Field read | Format and decimals | Size | Cadence | file:line |
|---|---|---|---|---|---|
| Position "P4" | `race.pos` (= `CarIdxPosition[me]`, `statebuilder.cs:379`), else stream `CarIdxPosition[me]` | integer; **"–" while iRacing has no position yet** (formation, early lap 1); `Pos()` returns null below 1 (`statebuilder.cs:341`) | 56 px gold | 4 Hz | `race.js:208-210`, `race.css:18` |
| "of 22" | `race.of` = cars in the world (`InWorld`, `statebuilder.cs:343-353`), else the session count | integer | 36 px grey | 4 Hz | `race.js:211` |
| "Class P2/9" | `race.classPos`, `race.classOf` | integer; **multiclass only** | 36 px | 4 Hz | `race.js:212` |
| Lap counter "Lap 31/52" | `race.lapNum` (= `Lap`, `statebuilder.cs:374`), else stream `Lap`; `/52` = `race.laps` (session YAML laps, lap races only) | integer. A timed race gives "Lap 12 · 22:10 left" with no total. **`race.toGo` (laps to go, already computed in `fuel.cs:10`) is never shown** | 36 px, in the middle of the strip | 4 Hz | `race.js:216-221`, `race.css:21` |
| Time left "22:10 left" | stream `SessionTimeRemain`, else `race.timeLeft` | m:ss, whole seconds (`Math.floor`) | 36 px | 4 Hz | `race.js:157-161`, `race.js:456-460` |
| Practice / qualifying name | session type | word | 36 px | 4 Hz | `race.js:218` |
| Caution word | `race.flags.caution` | word "Caution", strip turns amber | 56 px | 4 Hz | `race.js:232` |
| Flag flash | the shell's `Flags.flagName` (`app/shell.js:416`, `app/lib/flags.js`) | 1-2 words, strip in the flag colour for 2 s | 56 px | on change | `race.js:223-230`, `race.css:31-41` |
| Incidents "4x / 17" | `race.inc.n`, `race.inc.limit`, else stream `PlayerCarMyIncidentCount` | integer; amber within 3 of the limit | 36 px chip | 4 Hz | `race.js:234-237` |
| Clock | `race.clock` = **`SessionTime`, the elapsed sim session time** (`statebuilder.cs:384`) | m:ss / h:mm:ss, whole seconds | 36 px grey, right | 4 Hz | `race.js:238` |
| "No data 5s" | frame age | integer seconds | 36 px amber | 4 Hz | `race.js:238` |

### Zone B, gaps (`race.js:247-292`, `race.css:44-58`)

| Element | Field read | Format and decimals | Size | Cadence | file:line |
|---|---|---|---|---|---|
| AHEAD gap "−1.4" | `CarIdxF2Time` difference between his row and the row above (`race.js:137`); fallback `CarIdxEstTime` difference (`race.js:139`); a whole lap or more gives "+1 lap" | **1 decimal, `g.s.toFixed(1)`** | 96 px | 4 Hz, only when the text changes, held 250 ms | `race.js:276`, **`race.js:454`**, `race.css:48` |
| BEHIND gap "+0.6" | same, with the row below | **1 decimal** (`race.js:454`) | 96 px | same | `race.js:277` |
| Trend "▼ 0.3/lap" | change of the gap at the line over up to the last 3 laps (`race.js:164-180`) | **1 decimal, `toFixed(1)`**; hidden when under 0.05 s per lap | 36 px | once a lap | **`race.js:289`** |
| Who "#19 Santos" | session `CarNumber`, short surname (`race.js:463`, cut to 13 characters) | text | 36 px grey | on change | `race.js:284` |
| Under caution: "To leader +12.3" | `between(leader, me)` | **1 decimal** | 96 px | 4 Hz | `race.js:269-274` |
| On pit road: "Limiter on/off" | `race.pit.limiter` (`EngineWarnings & 0x10`, `statebuilder.cs:387`) | words | 96 px | 4 Hz | `race.js:252-259` |
| Practice / qualifying: "Best 1:33.832" | `race.lap.best` (`LapBestLapTime`) | m:ss.000, 3 decimals (`format.js:10-15`) | 96 px | 4 Hz | `race.js:261-267` |

### Zone C, map and fuel (`race.js:301-334`, `race.css:61-69`)

| Element | Field read | Format and decimals | Size | Cadence | file:line |
|---|---|---|---|---|---|
| Track map | `/trackmap?key=t<TrackID>-<name>` once per track | outline | **908x290 px canvas**, padding 20 | once | `race.js:321-325`, `map.js:150-168` |
| Car dots | stream `CarIdxLapDistPct`, session `CarClassColor`, me, leader | **colour only: no number, no position, no label**. Field dots are 9 px radius, his is 13 px gold, the leader has a thin ring (`map.js:117-125`) | — | 4 Hz | `race.js:326-333` |
| Fuel line "FUEL 12.3 L · 8.1 LAPS · +1.8" | `race.fuel.level`, `.lapsOfFuel`, `.spare`, `.state` (`fuel.cs`) | **1 decimal everywhere** (`race.js:303`, `race.js:311-312`); "PIT NOW · 24 L" with 0 decimals (`race.js:309`) | 36 px | 4 Hz | `race.js:301-317` |

### Zone D, the split (`race.js:337-349`, `race.css:72-89`)

| Element | Field read | Format and decimals | Size | Cadence | file:line |
|---|---|---|---|---|---|
| Split / delta "−0.62" | stream `LapDeltaToBestLap` (+`_OK`), else `race.lap.delta` (server rounds to `"0.00"`, `statebuilder.cs:394`) | **2 decimals, `toFixed(2)`**; compares against **his best lap of this session only** | 96 px, green/red | 4 Hz | **`race.js:347`**, `race.css:74` |
| Delta bar | same | scale ±2 s (`race.js:345`) | 912x40 | 4 Hz with a 0.25 s ease | `race.css:83-88` |
| Last "1:34.192" | `race.lap.last` (`LapLastLapTime`) | m:ss.000, 3 decimals; purple when it is his best | 36 px | 4 Hz | `race.js:339-340`, `race.css:80` |
| Best "1:33.919" | `race.lap.best` (`LapBestLapTime`) | m:ss.000 | 36 px | 4 Hz | `race.js:341` |
| (hidden on pit road, 35 % opacity under caution) | | | | | `race.css:89`, `race.css:128` |

### Zone E, standings (`race.js:351-439`, `race.css:92-125`)

| Element | Field read | Format and decimals | Size | Cadence | file:line |
|---|---|---|---|---|---|
| Rows | order from `CarIdxClassPosition` (falls back to lap + lap fraction, `race.js:115-130`); **his class only in multiclass** (`race.js:121`) | **about 10 cars**: the leader pinned, a "···" cut, then 4 ahead, him, 4 behind (`race.js:390-398`); 12 slots, 916 px of room (`race.js:24`, `race.js:42`) | 80 px rows, his 104 px | 4 Hz | `race.js:366-386` |
| Position cell | `CarIdxClassPosition[i]` | integer; **"–" until iRacing posts positions**; **36 px grey** (`--muted`, `race.css:95`) | 96 px column | 4 Hz | `race.js:420` |
| Number "#19" on a class-colour band | session `CarNumber`, `CarClassColor` | text | 112 px column | — | `race.js:420`, `race.css:96` |
| Name | short surname (`race.js:463`) | text, cut at 13 characters | flexible | — | `race.js:420` |
| Interval | `between(row above, row)` (F2Time, else EstTime); the gap to the leader under caution only | **1 decimal** (`race.js:454`) or "+n laps"; "Leader" for P1 | 200 px column | 4 Hz, held 250 ms | `race.js:372-374` |
| PIT chip | stream `CarIdxOnPitRoad[i]` | word | 24 px | 4 Hz | `race.js:422`, `race.css:102` |
| Class header "GT3 · 12 cars" | session class | text | 24 px | — | `race.js:356` |
| Rejoin ghost "Rejoin P7" | `race.pit.rejoin` | **never shows live: irdash always sends `"rejoin":null`** (`statebuilder.cs:388`) | 80 px | — | `race.js:358-365` |
| Practice / qualifying: lap list | the page's own `LapCompleted`/`LapLastLapTime` log (`race.js:66-87`) | "Lap n", m:ss.000, "+0.123" (`toFixed(3)`, `race.js:407`) | 80 px rows, last 9 laps | per lap | `race.js:401-410` |

### Every place a number is rounded or cut
- `race.js:454` — gap / interval `toFixed(1)`. **This is the "1 decimal" Peter sees: the biggest numbers on the screen (96 px, zone B) and every standings interval.**
- `race.js:10`, `race.js:446-450` — the no-flicker rule is designed around tenths, and a changed number is held for 250 ms.
- `race.js:289` — gap trend per lap `toFixed(1)`.
- `race.js:347` — split `toFixed(2)`. `statebuilder.cs:394` rounds the race part's delta to `"0.00"`. (irdash's own native delta bar shows 3 decimals, `deltabar.cs:303`.)
- `race.js:303`, `race.js:311`, `race.js:312` — fuel `toFixed(1)`. `race.js:309` — PIT NOW litres `toFixed(0)`. The server also rounds to 1 decimal (`fuel.cs:59`).
- `race.js:458` — clocks `Math.floor` to whole seconds.
- `race.js:463` — names cut at 13 characters.
- `statebuilder.cs:384` — the clock is `SessionTime` to 0.1 s (shown as whole seconds).

**Size of the whole screen.** Over a whole race the screen carries about 14 single values plus 10 standings rows of 4 cells (position, number, surname, interval). That is the "barely any details".

---

## 2. Data in the SDK but not used by the race screen

The **"In race set"** column means the channel is in `Sdk.RaceSet` (`sdkreader.cs:70-74`). **"Read by irdash elsewhere"** means irdash already reads it somewhere (`field.cs` is the 10 Hz field logger, written to the vault, not live; `deltabar.cs` is the native delta window).

| SDK item | In race set | Used by `race.js` | Read by irdash elsewhere | Comment |
|---|---|---|---|---|
| CarIdxLap | yes | yes (distance only, `race.js:124`) | field.cs | **never shown as a lap number per car** |
| CarIdxLapCompleted | **no** | no | field.cs:769 area, irdash.cs:153 | laps completed per car / laps down |
| CarIdxPosition | yes | own position fallback only (`race.js:208`) | statebuilder.cs:379 | overall order of the other cars is not shown in multiclass |
| CarIdxClassPosition | yes | yes (order, position cell) | statebuilder.cs:380 | |
| CarIdxF2Time | yes | yes (gaps, 1 decimal) | — | |
| CarIdxEstTime | yes | fallback only (`race.js:139`) | — | not used for a continuous on-track relative |
| CarIdxLastLapTime | **no** | no | field.cs:769 | each car's last lap |
| CarIdxBestLapTime | **no** | no | field.cs:769, bench.cs | each car's best lap, purple fastest lap |
| CarIdxOnPitRoad | yes | yes (PIT chip) | field.cs | not on the map |
| CarIdxTrackSurface | **no** | no | field.cs:769, perf.cs | off-track / in stall / towing / not in world |
| CarIdxClass | yes | **no** (uses session `CarClassID`) | — | sent for nothing |
| SessionTimeRemain | yes | yes | fuel.cs | |
| SessionLapsRemainEx | yes | **no** (fuel.cs turns it into `race.toGo`, which the page never shows) | fuel.cs:36,112 | "12 TO GO" (PLAN 4.2 zone A) was never built |
| LapDeltaToBestLap(+_OK) | yes | yes (2 decimals) | deltabar.cs | |
| LapDeltaToSessionBestLap / LapDeltaToOptimalLap | **no** | no | deltabar.cs:222-223 | |
| PB reference (refs.cs, all-time best) | — | no | deltabar.cs (`PB` mode) | Peter's own wish: "delta to all-time PB" (memory idea-taste) |
| LapLastLapTime / LapBestLapTime | yes | yes (race part, 3 decimals) | many | |
| LapCurrentLapTime | **no** | no | recorder.cs, refs.cs | no running lap clock |
| PlayerCarPosition / PlayerCarClassPosition | **no** | no (CarIdx copies used) | irdash.cs, data.cs | fine: duplicates of the CarIdx values |
| SplitTimeInfo.Sectors | in the session part (`statebuilder.cs:443`) | **no** | analysis.cs (after the race) | **no sector/split times at all**; the sector start fractions are already in the page's state |
| DriverInfo IRating, LicString, LicColor | in the session part (`statebuilder.cs:413`) | **no** | field.cs:627, bench.cs | |
| DriverInfo CarClassColor, CarClassShortName | session part | yes (number band, header, dots) | | |
| DriverInfo CarClassEstLapTime | session part | no | | |
| SessionInfo ResultsPositions (Position, ClassPosition, FastestTime, LastTime, LapsComplete) | session part (`statebuilder.cs:415`) | **no** | | iRacing's official per-car laps / last / fastest; the qualifying session's rows give the start positions |
| QualifyResultsInfo (grid) | **not parsed** | no | | start position, places gained |
| SessionFlags | yes | indirectly (shell `Flags`, the 2 s flash, `race.caution`) | fuel.cs, statebuilder | the flag shows only as a 2 s flash by decision |
| Per-car flags (CarIdxSessionFlags: blue/black for a car) | **no** | no | — | |
| CarIdxFastRepairsUsed, CarIdxTireCompound, CarIdxP2P_* | **no** | no | — | low value; tyres are banned anyway |
| Pit loss per track (`pitloss.cs`) | race part `pit.loss` | **no** | Fuel.PitLossFor | `rejoin` is hard-coded null (`statebuilder.cs:388`) |
| Field log (field.cs): passes, pit in/out, stall time, per-car lap times | — | no | field.cs (vault only) | already computes most of a timing screen at 10 Hz, but only writes it to disk |

---

## 3. The track map: what the dots carry

- **Where the outline comes from.** One `/trackmap` fetch (`map.js:153`). irdash answers from his telemetry map, else iRacing's own drawing by track id, else the library (`map.js:6-8`). The road is drawn once into an offscreen layer: casing, edge, surface, a start/finish tick, and a dashed pit lane if there is one (`map.js:61-71`).
- **Which cars get a dot.** Every driver in the session part except the pace car and spectators, with `CarIdxLapDistPct >= 0` (`race.js:327-331`). **All classes go on the map**, while the standings list his class only.
- **What a dot carries** (`race.js:330`, `map.js:117-125`):
  - `p`: the lap fraction.
  - `me`: gold, radius 13.
  - `lead`: an ink ring, and only when the top row is P1 of his class.
  - `color`: the class colour; in a one-class race every car has the same colour.
  - Field radius is 9 px. The map is 908x290, so the scale `sc()` clamps to 0.7 (`map.js:50`).
- **What is missing:**
  - The car number and the position, on any dot. **No text is drawn for cars at all.** `map.js` can draw numbers, but only for the REVIEW marks (`map.js:127-136`).
  - The car directly ahead and behind are not highlighted, and there is no gap label on them.
  - Pit road: a car on pit road is drawn on the racing line at its lap fraction, not on the pit lane, and is not dimmed (CarIdxOnPitRoad is not passed).
  - Off-track and towing cars are not marked (CarIdxTrackSurface is not in the set).
  - Sector lines are not drawn (SplitTimeInfo is unused) and there are no corner numbers.
  - Lapped and lapping cars look the same (no CarIdxLap comparison).
  - The map is small: it shares zone C with the fuel line, and its 290 px height is about 27 % of the screen height.

---

## 4. Owner's decisions that constrain a redesign

1. **No sentences on screens while driving.** Numbers and one-word labels only.
   - Peter, 2026-11-14 21:50: "fuel is way too much text … remove sentences and slop" (PLAN.md section 10 item 10; memory no-sentences-on-screens).
   - `tests/copy-lint-test.ps1` enforces it: no text node over 3 words except a driver's or class's name; no full stop that is not part of a number; no "you/your/will/please"; the fuel line must be one of 4 fixed shapes (`copy-lint-test.ps1:9-13`). **A new label or line format must pass it, or the lint's shape list must change.**
2. **The race screen keeps a map with the cars, a leaderboard with gaps, and the split as a big number.** PLAN 10.9 reversed the earlier "never a map" rule: "no map during race, i need one back; missing leaderboard and split time easily viewable".
3. **Look: premium black and gold broadcast, never cheesy.**
   - Gold is `#C9A24B` (PLAN 10.1).
   - One stylesheet: colours only from `app/design.css`, enforced by `tests/design-lint-test.ps1`.
   - No decoration (memory idea-taste).
   - Real assets only, no home-made car drawings (memory premium-real-assets-only).
4. **Seat text at least 24 px; headline facts 48-72 px** (PLAN 2.4; design-lint). The screen is read from about 1 m.
5. **No tyres of any kind** (taken out on purpose 2026-11-02, "remove it from paddock"; PLAN 4.2 "Never shows"; PLAN 11). Do not re-add or estimate them. **No damage either.**
6. **Flags: one source and one table.** `app/lib/flags.js` / `v2/ui.js` / `tools/df8-flags.js`, compared by `tests/df8-flags-test.ps1`.
   - On the race screen a flag is only a 2 s flash of the strip; the LED box and the edge glow carry it after that (PLAN 4.2, 11: "flags beyond a 2 s flash" are out of scope).
   - iRacing's and irdashies' on-screen flags stay off.
7. **Nothing to configure, and one screen.** Automatic by default, nothing to set up (CLAUDE.md Style). There is one in-car layout (PLAN 4.2 "this is the one in-car layout"), and nothing on the deck changes while driving.
8. **F1-style calm.** No flashing; a value changes at most 4 times a second (PLAN 4.2 Refresh; `race-page-test` section 2). PLAN 4.2 also wrote "only when the tenth changes". That is the design choice behind the 1 decimal, and Peter now rejects it.
9. **Nothing heavy while he drives.**
   - One stream; at most 1 request a second besides it (`tests/request-rate-test.ps1`).
   - No disk work over 1 MB.
   - irdash does the parsing; the page does not (PLAN 2.2, 2.3).
10. **One truth per number.** One format helper (`app/lib/format.js`), one best-lap rule; a page may not compute a "best lap" itself (PLAN 2.3).
11. **Honest numbers.** An estimate says so (PLAN 2.7). A rejoin position shows only once the pit loss is measured.
12. **Rig rules** (CLAUDE.md):
   - Never deploy, restart or run live tests while he is in a session.
   - Editing www during a session is safe: the reload waits until he is out of the car.
13. **What the race screen never shows** (PLAN 4.2):
   - oil, water, voltage or humidity;
   - a second standings list, a radar, input traces, corner names.
   - The map was originally on this list, but Peter reversed that.
   - Section 4.2 also says "no damage".

---

## 5. Tests that cover the race screen today

| Test | What it checks |
|---|---|
| `tests/race-page-test.ps1` | Headless Chrome on a pretend irdash, port 8311. (1) Every fixture state in `tests/fixtures/race/*.json` (green, caution, gallons, measuring, multiclass, pit, pit-rejoin x3, practice, qualifying, restale, save, short, timed + session-single/multi) gets a picture in `tests/shots/rework/race-<state>.png`; nothing under 24 px; zones where PLAN puts them. (2) No flicker: a gap changes at most 4 times a second, only on a tenth change. (3) Standings order equals CarIdxClassPosition; YOU gold; leader pinned; PIT chips; class header. (4) Fuel line shapes. (5) The 12 Nov replay at 20x, at most 1 request a second. (6) The switch. **Section 2 pins the tenths rule, so more decimals will need it changed.** |
| `tests/race-real-test.ps1` | Peter's real 14 Nov 21:27 race (.ibt plus field log `f20261114-212650-2`) rebuilt by `tests/tools/race-real-timeline.cs` and played at 20x into the page (stub `data.js`, no irdash). Checks: standings with names and intervals, split visible after green, every car on the map, fuel line format, nothing off screen; contact sheets. |
| `tests/copy-lint-test.ps1` (+ `copy-lint-offtrack-test.ps1`) | No sentences (3-word limit), no full stops, the fixed fuel-line shapes; all fixtures, all flags, no data, frozen, plus the real race at 40x. |
| `tests/design-lint-test.ps1` | No colour outside `design.css`; no font under 24 px on seat pages. |
| `tests/map-test.ps1` | `app/lib/map.js`: outline, colour, marks, cursor, **cars (Peter in gold)**, the no-outline retry, unmount, no polling. |
| `tests/trackmap-test.ps1`, `tests/gpsmap-test.ps1` | irdash's `/trackmap` sources. |
| `tests/request-rate-test.ps1` | Requests per second on HOME and while driving (at most 1/s besides the stream; the stream asks for `set=race`). |
| `tests/state-push-test.ps1` | The state parts, including `race` and `session`. |
| `tests/sdkreader-test.ps1` | The YAML parse once per version and `RaceSet` frames from a real .ibt. Adding channels needs a look at it. |
| `tests/fuel-test.ps1`, `tests/pitloss-test.ps1` | The fuel maths (burn, toGo, spare, window) and pit loss per track. |
| `tests/df8-flags-test.ps1` | The flag table matches between the page and the LED box script. |
| `tests/race-field-test.ps1` | The field logger (field.cs) against a simulated 20-car race. It proves irdash's per-car laps, lap times, pit in/out, passes and gaps to 3 ms (offline/vault only). **This is the data a richer live screen would reuse.** |
| `tests/race-truth-test.ps1` | After-race numbers (Vault card "P14 of N", /debrief) against the raw .ibt; not the live screen. |

---

## 6. The 15 most damaging gaps against a professional timing screen

The reference is a broadcast or F1 live-timing / iRacing pro timing tower: lap counter, positions, gaps to 0.001 (TV to 0.1, but the tower to 0.001), sectors, last and best per car, relative, pit status. They are ranked by how much they hurt Peter at a glance, given his own complaints.

The **"irdash has it?"** column has three answers:
- **yes, in stream**: the page already receives it; only the page changes.
- **irdash reads it**: add it to `RaceSet` or the race part.
- **no**: new computation is needed.

| # | Gap | Evidence | Data it needs | irdash has it? |
|---|---|---|---|---|
| 1 | **Gaps and intervals shown to 1 decimal only, and redrawn only when the tenth changes.** These are the biggest numbers on the screen (96 px) and every standings interval. A 0.04 s gain per lap is invisible for a while. | `race.js:454`, `race.js:289`, `race.js:10` / `446-450`; pinned by `race-page-test` section 2 | CarIdxF2Time / CarIdxEstTime (floats) | **yes, in stream** |
| 2 | **Map dots carry no number or position.** He cannot tell who any dot is; ahead and behind are not marked; the dots are 9 px on a 908x290 map. | `race.js:330`, `map.js:117-125` | CarNumber (session), CarIdxClassPosition, his row index | **yes, in stream** (only `map.js` needs a label pass) |
| 3 | **Position missing until iRacing posts positions** (formation, start, early lap 1: strip "–", every standings cell "–"). Afterwards the standings position is a 36 px grey number, the least visible cell in the row. | `race.js:209-210`, `race.js:420`, `statebuilder.cs:341`, `race.css:95` | CarIdxLap + CarIdxLapDistPct order (already sorted, `race.js:127-128`), CarIdxClassPosition | **yes, in stream** (the page sorts by distance but does not number that order) |
| 4 | **Lap counter is weak.** "Lap 12" at 36 px in the middle of the strip. In timed races (most official races) there is no total and no estimated laps left. `race.toGo` is computed and never shown. There are no per-car laps in the standings. | `race.js:216-219`, `fuel.cs:10`, `statebuilder.cs:382` (toGo sent, unused) | Lap, SessionLapsRemainEx / `race.toGo`, CarIdxLap | **yes, in stream / race part** |
| 5 | **No sector or split times at all.** No S1/S2/S3 for him (live or last lap), no purple/green sectors, no sector delta. | SplitTimeInfo in the session part (`statebuilder.cs:443-444`) but no reader in `race.js` | SplitTimeInfo.SectorStartPct + LapDistPct + SessionTime crossing times (per car: CarIdxLapDistPct); field.cs already times corner-boundary crossings | **partly**: sector fractions yes; crossing times are computed only in field.cs (vault), not live to the page |
| 6 | **No last-lap or best-lap per car in the standings.** He cannot see if the car ahead is faster this lap, and there is no fastest-lap (purple) marker in the field. | Not in `RaceSet` (`sdkreader.cs:70-74`) | CarIdxLastLapTime, CarIdxBestLapTime | **irdash reads it** (field.cs:769), not in the set |
| 7 | **Gaps rest on CarIdxF2Time, iRacing's timing-line gap.** It moves in steps, not smoothly. There is no continuous on-track relative to the car physically ahead or behind, and no lapped / lapping traffic view. The CarIdxEstTime fallback runs only when F2Time is unusable. *Needs a live check on a real race to measure how coarse F2Time is.* | `race.js:133-141` | CarIdxEstTime + CarIdxLapDistPct + CarIdxLap (all in stream) | **yes, in stream** |
| 8 | **The split shows only the delta to his best lap of this session, at 2 decimals.** There is no all-time PB reference (Peter asked for "delta to all-time PB"), no session-best or optimal, and no running lap time. irdash's own native delta bar already does PB/optimal/session at 3 decimals. | `race.js:342-347`, `statebuilder.cs:394`; `deltabar.cs:222-223,303`; refs.cs | LapDeltaToSessionBestLap/OptimalLap, refs.cs PB, LapCurrentLapTime | **irdash reads it** (deltabar.cs, refs.cs), not in the set |
| 9 | **No gap-to-leader in green running.** Standings show only the interval to the car in front; the gap to the leader shows only under caution. There is also no gap to the car two places ahead. | `race.js:372-374`, `race.js:269-274` | CarIdxF2Time | **yes, in stream** |
| 10 | **Standings show about 10 cars of his own class only.** In multiclass the other classes vanish from the list (but not the map); the middle of the field is hidden behind "···". | `race.js:121`, `race.js:390-398`, `race.js:24` | CarIdxClassPosition / CarIdxPosition | **yes, in stream** |
| 11 | **No places gained or lost since the start, and no start position.** | ResultsPositions in the session part unused; QualifyResultsInfo not parsed | QualifyResultsInfo or the qualifying session's ResultsPositions | **partly**: ResultsPositions is in the session part; the grid is not parsed |
| 12 | **No car status.** An off-track, towing, stopped-in-stall or disconnected car looks like a normal row and a normal dot. There is no PIT-in / OUT-lap distinction and no "laps down" marker. | `CarIdxTrackSurface` not in `RaceSet` | CarIdxTrackSurface, CarIdxOnPitRoad, CarIdxLapCompleted | **irdash reads it** (field.cs, perf.cs), not in the set |
| 13 | **Pit information is thin.** The "Rejoin P7" ghost row can never appear live because irdash sends `rejoin: null`. The measured pit loss (`pit.loss`) is sent but unused. There are no stop counts or stint lengths per car. | `statebuilder.cs:388`, `race.js:358-365` | PitLoss.For (pitloss.cs) + gaps behind; field.cs pit in/out events | **partly**: loss yes; rejoin never computed; per-car stops only in field.cs |
| 14 | **The map is small and flat.** 908x290 shared with the fuel line; pit-road cars drawn on the racing line; no sector lines; lapped cars look like rivals; the leader ring shows only for P1 of his class. | `race.css:62`, `race.js:325-331`, `map.js:117-125` | CarIdxOnPitRoad, CarIdxTrackSurface, SplitTimeInfo, CarIdxLap | **mostly yes** |
| 15 | **Wasted or low-value slots.** The strip's clock shows elapsed `SessionTime` (not time left or the time of day); the fuel line is 1 decimal; iRating and licence of the car ahead and behind are not shown, though they are in the session part. | `statebuilder.cs:384`, `race.js:238`; `statebuilder.cs:413` | SessionTimeRemain, IRating, LicString | **yes** (session part / stream) |

**What this adds up to.** Items 1, 2, 3, 4, 7, 9, 10 and 15 need **no new data from irdash**: the page already receives everything and throws precision away or does not draw it.
Items 6, 8 and 12 need only channels irdash already reads, added to `Sdk.RaceSet`, with `sdkreader-test` and `request-rate-test` checked.
Items 5, 11 and 13 need new irdash work: live sector crossing times, the grid parse, and the rejoin computation. The field logger (field.cs) already does most of this per car at 10 Hz; it only writes to the vault today.
