# Race-time display benchmarks: what the best ones show, and how

Research date 2026-12-02. Method: web search + page fetches of vendor docs, iRacing's support site and open-source READMEs.
**Honest limit:** most vendors (RaceLab, Kapps, iOverlay, Garage 61, SimHub Lovely Dashboard) keep their exact layouts in
screenshots, Discord or paywalled pages that automated fetching could not read. Where a cell says "not confirmed" it means
exactly that; where it says "convention" it is the widely used motorsport rule, not a vendor quote. Rows marked [repo] were
checked against our own fixture `tests\fixtures\race-14nov-sessioninfo.yaml`.

## 1. What the best ones have in common (copyable rules)

1. **Relative is a short list centred on you.** iRacing's F3 and irdashies Relative show you in the middle with cars ahead
   above, behind below. irdashies lets the user pick 1 to 10 cars each side; RaceLab ships a "More cars" setup. Copy: 3 ahead / 3 behind default, up to 5.
2. **Relative colours are by lap relationship, not by class alone.** iRacing F3: gold = you and pace car, white = same lap,
   red = more than one lap ahead (will lap you / is ahead on lap), blue = more than one lap behind, grey = in pit lane. Copy that table exactly; it is what every sim racer already reads.
3. **Gap is seconds with one to three decimals, user-selectable.** irdashies Standings offers 1, 2 or 3 decimals for gap and interval. Copy: `s.mmm` hidden behind a setting is overkill; default **`+1.234`** on Relative (3 dp reads steady), standings gap to leader with 1 dp (`+12.3`), lapped cars as `+1L` / `+2L`.
4. **Two numbers in Standings: gap to leader and interval to car ahead.** iRacing F2 shows only gap to leader; irdashies and The Gantry show both. Interval is the one that matters in a fight.
5. **Lap times are `m:ss.mmm`** (iRacing F1 box shows Current / Last / Best; RaceLab and irdashies show last + best columns). Below one minute show `ss.mmm`, never `0:ss.mmm`.
6. **Purple / green / yellow is the universal timing colour code.** Purple = fastest of everyone in the session (outright, across classes at Le Mans), green = your own personal best, yellow/white = slower than your best. Le Mans live timing also greys a time that is not validated (track limits). irdashies sector delta uses green/yellow/red against a ghost lap or session best with percentage thresholds.
7. **Pit state is a coloured badge, not text.** irdashies: PIT yellow (animated), OUT green, TOW orange, DNF red. Le Mans: a thin status bar per car, green on track, blue in pit lane, yellow on out-lap, red immobilised. Copy: one coloured chip, 3 to 4 letters max.
8. **Class is a colour stripe or colour-coded car number plus a class-position column**, and standings are grouped by class with a header per class (irdashies: class headers with estimated lap counts and strength of field). Le Mans colours car number and class position (PiC) in the class colour.
9. **Track map: dots, your car highlighted, optional position number.** irdashies: circle size 10 to 100 px, your own circle a highlight colour or custom icon, race-position labels optional, pit-lane "P" indicator, off-track cars get a yellow outline, turn numbers on the map. RaceLab's Trackmap V3 adds distinct markers for friends, leader and reference car. Gaps and lap counts are NOT drawn on the map in any product found; they stay in the lists.
10. **Delta is a bar plus a number, green when gaining, red when losing.** The community SimHub dashes copy iRacing's own delta bar: green gaining, red losing, reference = session best (or your best). irdashies and RaceLab both offer a "Delta Bar" / "Delta Trace" as separate widgets. Copy: `-0.12` green, `+0.34` red, 2 decimals, signed always.
11. **Fuel block = remaining, per-lap use, laps of fuel, fuel to add, pit window.** irdashies Fuel Calculator: level, last / 3-lap / 10-lap average / min / max per lap, fuel needed, pit window, safety margin 0 to 20 %. RaceLab Fuel Calculator: pit window laps (e.g. 21 to 25), litres left, add amount, time and laps of fuel. iRacing F4: Add, Remaining, Est. Laps.
12. **Top info strip is: flag, lap x/y (or laps to go), session clock, incidents, position.** irdashies Information Bar is reorderable items: flag status, lap count, session time, fuel, lap times, speed, position, weather. iRacing F1: Lap, Elapsed/Remaining, Incidents with "remaining before next penalty".
13. **One thing per widget, every widget can be hidden per session type** (race, qualify, practice, offline). irdashies and RaceLab both do this; widget scale 50 to 200 %.
14. **Cars not on the lead lap / off-track / in the pits must be visibly different** (grey for pit in iRacing; yellow row highlight when off track in irdashies). Never hide them silently.
15. **Standings are data-limited by iRacing's own "Max Cars" setting.** iOverlay warns that below 71 cars can go missing. Check `CarIdxClassPosition` etc. are valid (0 = not in race) rather than trusting list length.

## 2. The matrix

### 2.1 Relative / standings panel

| Product | Cars shown | Columns (confirmed) | Gap format | Pit / status | Class | Licence / iRating | Lap times | Source quality |
|---|---|---|---|---|---|---|---|---|
| iRacing F3 Relative | cars nearest on track, you in gold | helmet, name, overall position, "Distance Behind" in seconds | seconds (decimals not confirmed in docs) | grey = in pit lane | not colour-coded by class in docs | none | none | iRacing support page |
| iRacing F2 Standings | all, scrollable | number, name, gap to leader (race) or to fastest lap (practice/quali) | seconds to leader | none confirmed | none confirmed | none | none | iRacing support page |
| iRacing F1 Lap Timing | n/a | Lap, Elapsed/Remaining, Current/Last/Best, Ahead and Behind driver with their previous lap, Incidents + remaining before penalty, DC lap | n/a | n/a | n/a | n/a | previous lap of car ahead and behind | iRacing support page |
| irdashies Standings | all, class grouped, class order selectable | position, car number, flag, name (3 formats: `J. Smith`, `John S.`, `John Smith`), team, iRating, pit/DNF, gap, interval, best, last, tyre compound, optional average lap column | gap + interval, 1 / 2 / 3 decimals | PIT yellow animated, OUT green, TOW orange animated, DNF red, orange dot for repair/meatball; row yellow when off track | class headers with est. lap count + strength of field | iRating column (licence not confirmed) | best and last columns (format not stated) | irdashies README |
| irdashies Relative | 1 to 10 each side (setting), flag border, pit-stall filter | same family as Standings; time shown in 6 formats (full, mixed, minutes, seconds-full, seconds-mixed, seconds) | enhanced gap: linear or cubic-spline interpolation over 3 / 5 / 7 / 10 lap history, handles multi-class | same badges | class | iRating | optional | irdashies README |
| irdashies Battle | exactly 3 rows: car ahead in class, you, car behind in class | name, gap | gap precision setting | n/a | in-class | n/a | lap-time format setting | irdashies README |
| RaceLab Relative | nearby cars; "More cars" setup | live lap times, stint information, Elo ratings, driver tags, driver flags, car brands, pit stops, tyres, flat map inside, column order, flag frame, classic theme (13 setups) | not confirmed | pit stops column | not confirmed | Elo (own rating) | live lap times | racelab.app (feature list only) |
| RaceLab Standings | all | Standings + Horizontal Standings + Laptime Spread | not confirmed | not confirmed | not confirmed | not confirmed | not confirmed | not confirmed |
| iOverlay Standings / Relative | 71+ cars needs Max Cars >= 71 | Standings: 21 selectable driver columns; iRating row has "Show iRating gain" | not confirmed | not confirmed | not confirmed | iRating (+ projected gain option) | not confirmed | ioverlay.app/help |
| SimHub community dashes | usually 8 drivers around you | relative with iRating and licence, last / best / current lap, in-class position | not confirmed | not confirmed | not confirmed | iRating + licence | last, best, current | simhubdash.com, overtake.gg threads; Lovely Dashboard iRacing layout NOT confirmed |
| Kapps | NOT CONFIRMED: kapps.app is a DevOps company site; I could not find the sim-racing product's docs. Do not rely on any Kapps claim. | | | | | | | |
| Le Mans / WEC live timing | all, 62 rows | P, status bar, #, class, team, driver, tyre brand, PiC, best lap, gap (to leader), S1 S2 S3 (expert mode), last, laps, max speed, pits | gap to leader (format not described) | status bar green / blue / yellow / red; Pits = stop count | car number and PiC coloured: Hypercar red, LMP2 blue, LMGT3 green | n/a | best and last with purple = fastest outright | 24h-lemans.com guide |
| F1 broadcast timing tower | not confirmed (fetch failed) | convention: position, team colour bar, 3-letter code, gap to leader or interval, tyre | convention only | | | | | not confirmed |
| Garage 61 | no live panel; it is a lap-record site plus a background agent | | | | | | | coachdaveacademy comparison; FlyLap is a third-party overlay using G61 CSV |

### 2.2 Delta and split display

| Product | What it compares | Display | Colours | Notes |
|---|---|---|---|---|
| iRacing | best lap (LapDeltaToBestLap), session best, optimal | bar and number in the in-sim display | green gaining, red losing (copied by SimHub dashes) | there is no "best clean lap" channel; only best overall, so delta can be odd before the first clean lap |
| irdashies Lap Timer | current, predicted, best, last, lap history with deltas | numbers + history list, optional personal-best, can hide pit and caution laps | n/a | |
| irdashies Delta Speed | speed vs your best clean lap at same point | numeric difference with units | not stated | |
| irdashies Sector Delta | per-sector vs ghost lap or session best | scrolling strip or carousel, incident warning icon on a sector | green / yellow / red by threshold % of session best (defaults not stated) | |
| irdashies Lap Trace | throttle / brake / gear vs saved reference (.ibt or Garage 61 CSV) | trace + braking countdown | | |
| RaceLab | "Delta", "Delta Trace", "Delta Bar" (pro), Head to Head, Laptime Log, Laptime Graph | not described | not described | decimals/colours not confirmed |
| FlyLap (G61 reference) | live sector delta vs reference and PB | overlay | not confirmed | developer claims only |
| SDK Gaming sectors component | selected driver vs +1 / -1 / named driver, current or best, scroll back through history | sector times plus difference | colours not stated on that page | |

### 2.3 Sectors and splits

| Source | Rule |
|---|---|
| F1 / FIA convention (racingnews365, formulaonehistory) | Purple = fastest by anyone this session; green = your personal best; yellow = slower than your best. Sources differ on whether yellow compares to PB or to previous lap, so pick PB and document it. |
| Le Mans live timing | White = confirmed time, grey = not validated (track limits), green = car's best, purple = session best; last-lap cell uses the same logic. Sectors only in "Expert mode". |
| irdashies | Green/yellow/red, thresholds relative to session best; incident icon. |
| Decimals and on-screen duration | Not confirmed for any product. Convention: `ss.mmm` (3 dp), shown on crossing a sector line and held until the next sector line or for the whole next sector. |

### 2.4 Track map

| Product | Dot content | Cars | Extras | Orientation / size |
|---|---|---|---|---|
| irdashies Track Map | circle 10 to 100 px; your circle highlight colour or custom icon; optional race position label; leader colour inversion | all | turn numbers + names, pit-lane "P", off-track yellow outline, line width 1 to 100 px | size by setting; orientation not stated |
| irdashies Flat Track Map | dots on a horizontal line, checkered start/finish | all | auto-scales to container width, line 5 to 40 px | horizontal strip |
| RaceLab | Track Map, Flat Map, Minimap; V3 rewritten; markers for friends, leader, reference car; driver tags | all | not stated | not stated |
| iOverlay | Trackmap keeps its shape when resized | | | |
| None found | lap counts or time gaps drawn on the map | | | |

### 2.5 Lap / stint info: default vs optional

| Item | iRacing | irdashies | RaceLab | Default or optional |
|---|---|---|---|---|
| Lap x / y, laps to go | F1 box | Information Bar | Session Timer | default |
| Time remaining | F1 | Information Bar | Session Timer | default |
| Incidents | F1 (with remaining to penalty) | not confirmed in Info Bar list | not confirmed | iRacing default |
| Fuel: remaining, laps left | F4 | Fuel Calculator | Fuel Calculator | default |
| Fuel per lap (last, 3, 10, min, max) | no | yes | not confirmed | optional |
| Pit window | no | yes | yes (laps 21 to 25 example) | optional |
| Flag | on screen | Flag widget (LED style, blink, glow) and Information Bar item | Digiflag, Flags | optional |
| Stint plan | no | via iRacePlan key | Race Briefing (pro) | optional |

### 2.6 Typography and layout

Confirmed from docs: irdashies and RaceLab scale widgets 50 to 200 %; irdashies has compact / ultra-compact row modes and name-format choices; Le Mans uses colour on the number, not on the whole row. **Not confirmed anywhere:** minimum font sizes, refresh cadence, whether tabular numerals are enforced. These are therefore our own decisions, listed under "Recommended defaults" below.

## 3. iRacing SDK variables each feature needs

Descriptions below are quoted from the SDK variable list (goirsdk `variables.md`); all `CarIdx*` are 64-element arrays indexed by car index (CarIdx in DriverInfo).

| Feature | Variable | Unit / type | SDK description | Gotcha |
|---|---|---|---|---|
| Position | `CarIdxPosition`, `CarIdxClassPosition` | int[64] | position in race / in class | 0 means not classified yet (grid, practice, no timing). In practice/qualifying positions come from the session YAML ResultsPositions, not from telemetry; treat 0 as unknown. |
| Gap to leader | `CarIdxF2Time` | s, float[64] | "Race time behind leader or fastest lap time otherwise" | Only updates when the car crosses the timing line / reaches a timing point, so it is stale between crossings; cannot be used as live relative gap. |
| Live relative gap | `CarIdxEstTime` + `CarIdxLapDistPct` | s, float[64] | "Estimated time to reach current location on track" | EstTime is based on a reference lap iRacing recorded for the track, so the number is wrong when drivers are far from that pace (pacing, out-laps, wet). Gap between two cars = difference in EstTime at the same track position; compute with wrap-around (a car at 0.98 and one at 0.02 are close). irdashies avoids this by interpolating its own lap-history position/time records (3 to 10 laps), which is the more accurate method. |
| Lap numbers | `CarIdxLap` (laps started), `CarIdxLapCompleted` | int[64] | | Lap is completed + 1 (started). Lapped detection: compare the other car's LapCompleted + LapDistPct with yours; use fractional laps, not integer laps, to decide "on your lap". |
| Lap times | `CarIdxLastLapTime`, `CarIdxBestLapTime` | s, float[64] | | -1 (or 0) means none yet; clear before showing. |
| Own timing | `LapCurrentLapTime`, `LapLastLapTime`, `LapBestLap` (lap number, not time) | s / int | "Estimate of players current lap time as shown in F3 box" | LapBestLap is a lap number; get best time from `LapBestLapTime`. |
| Delta | `LapDeltaToBestLap` with `LapDeltaToBestLap_OK` and `_DD` | s, bool, s/s | "Delta time for best lap", "...is valid", "rate of change" | Hide the number when `_OK` is false. Also `LapDeltaToSessionBestLap`, `LapDeltaToOptimalLap`, `LapDeltaToSessionOptimalLap`. |
| Track position | `CarIdxLapDistPct` | 0..1 | percentage around lap | Off-track / in garage cars report -1; filter. |
| Pit state | `CarIdxOnPitRoad`, `CarIdxTrackSurface` | bool / irsdk_TrkLoc | on pit road between the cones | TrackSurface also gives OffTrack, InPitStall, ApproachingPits, OnTrack; use it for OUT / PIT / TOW-like badges. |
| Flags | `SessionFlags`, `CarIdxSessionFlags` | bitfield | | Use the raw bits; single source of truth. |
| Time / laps left | `SessionTimeRemain`, `SessionLapsRemainEx` | s / int | "Seconds left till session ends"; Ex is the "new improved laps left" | Do not use the old `SessionLapsRemain`. Unlimited sessions return huge sentinel values; format as dashes. |
| Incidents | `PlayerCarMyIncidentCount` | int | own incident count | Remaining-before-penalty comes from the session limit in session YAML. |
| Fuel | `FuelLevel`, `FuelUsePerHour` | l, kg/h | | FuelUsePerHour is instantaneous mass flow in kg/h: laps of fuel is better computed from measured per-lap use (complete laps, exclude pit / caution laps) as irdashies does with 3 and 10-lap averages. |
| Tyre compound | `CarIdxTireCompound` | int[64] | | |

### Session YAML fields (verified in our fixture [repo])

- `SplitTimeInfo: Sectors:` list of `SectorNum` and `SectorStartPct`. Sector 0 always starts at 0.000000; sector n runs from its start pct to the next sector's start (last one to 1.0). Road Atlanta in the fixture has **four** sectors (0, 0.167875, 0.442307, 0.787105); the number is per track, not always 3. Telemetry has no per-sector time channel: sector times must be built by watching `CarIdxLapDistPct` cross each start pct and subtracting timestamps (our `dash\src\analysis.cs` already falls back to equal thirds when the list is missing).
- `DriverInfo.Drivers[]`: `CarIdx`, `CarNumber`, `UserName`, `IRating`, `LicString` (e.g. `A 3.48`), `CarClassID`, `CarClassColor` (hex, e.g. `0xffffff`), `CarClassShortName`, `CarClassRelSpeed`, `CarIsPaceCar`, `IsSpectator`. Skip pace car and spectators in all lists.
- `WeekendInfo.TrackLength` (e.g. `4.0569 km`) and `TrackName`; needed to convert distance to time on the map.
- The session YAML changes in the middle of a session (results, drivers joining): reparse on the SessionInfoUpdate counter, do not assume it is static. Wrappers also warn that new fields appear across iRacing builds.

## 4. Known gotchas, in plain English

1. **Gap to leader (F2Time) is a snapshot.** It jumps when a car crosses a timing point. Showing it as a live gap makes numbers freeze then leap. Use it only for standings gap to leader, and say so.
2. **Live relative gap (EstTime) is an estimate** built from an average lap. It is good when everyone is at race pace and wrong in slow cars. A SimHub user saw the car behind within a few tenths of F3 but the car ahead up to 3 s off. iRacing's own F3 has the same weakness.
3. **Wrap-around at the start/finish line.** Compute difference in lap-fraction modulo 1; when the leader crosses the line gap values can briefly reset to zero (SimHub report). Hold the previous value for a tick.
4. **Lapped cars.** Decide "ahead" and "behind" by shortest distance around the lap, then colour by lap count (red / blue rule of iRacing F3), otherwise a lapped car looks like it is in front.
5. **Best lap channel is not "clean".** There is no best clean lap; delta right after a spin can compare to an invalid reference.
6. **Max Cars in iRacing settings** limits what overlays can see (iOverlay note).
7. **Empty values:** lap times of -1 / 0, position 0, LapDistPct -1 are "none". Show a dash, never `-1:59.999`.

## 5. Recommended defaults for Paddock (our decisions, not from a source)

These follow the common ground above and Peter's rule of numbers and labels, not sentences.

- Lap time `m:ss.mmm` (`ss.mmm` under a minute); relative gap `+1.234` / `-0.842`; standings gap to leader `+12.3`, lapped `+1L`; delta `-0.12` / `+0.34`.
- Tabular (monospaced digit) font for every changing number, so columns do not jitter; right-align numbers, left-align names.
- Relative: 3 ahead, you, 3 behind, class colour stripe, pit chip, lap colour rule from F3.
- Purple / green / yellow for last lap, best lap and sectors with the PB rule.
- On the 1920x1080 side screen keep body numbers at 24 px or larger and labels at 16 px or larger (our judgment for viewing distance from a rig; no vendor publishes a minimum).
- Refresh: telemetry-driven values at 10 to 20 Hz, text only repainted when the string changes (vendor cadence not published).

## 6. Sources

- iRacing black box screen information: https://support.iracing.com/support/solutions/articles/31000167257-black-box-screen-information
- irdashies README (widgets, standings, relative, track map, sector delta): https://github.com/tariknz/irdashies and https://raw.githubusercontent.com/tariknz/irdashies/main/README.md
- RaceLab overlay list: https://racelab.app/iracing ; docs portal (no detail readable): https://docs.racelab.app
- iOverlay help: https://ioverlay.app/help
- iRacing SDK variable list (mirror): https://github.com/mpapenbr/goirsdk/blob/v0.6.0/variables.md
- iRacingSDK.Net data sample note: https://github.com/Herbstein/iRacingSDK.Net/blob/master/Docs/DataSample.md
- SimHub relative gap mismatch thread: https://www.simhubdash.com/community-2/simhub-support/iracing-relative-gaps-dont-match-simhub-data/
- SDK Gaming live timing manual and sectors component: https://sdk-gaming.co.uk/?p=1285 and https://www.sdk-gaming.co.uk/knowledge-base/sectors-component
- Le Mans live timing guide: https://www.24h-lemans.com/en/news/live-timing-at-the-24-hours-of-le-mans-a-handy-guide-59698
- Sector colour conventions: https://racingnews365.com/what-sectors-are-f1-and-what-do-the-different-colours-mean and https://www.formulaonehistory.com/purple-sector-in-f1/
- Garage 61 vs Coach Dave Delta: https://coachdaveacademy.com/tutorials/coach-dave-delta-vs-garage-61-which-is-best-for-you/ ; FlyLap: https://flylap.pages.dev/
- Tritium / SimHub iRacing dashes (delta bar behaviour): https://www.overtake.gg/downloads/bens-delta-overlay.65615/ and https://overtake.gg/threads/universal-simhub-dash-for-iracing.165188/page-2
- Our own fixture and code: `tests\fixtures\race-14nov-sessioninfo.yaml`, `dash\src\analysis.cs`, `dash\www\v2\core.js`

**Not confirmed (try next):** Kapps product docs (kapps.app is not the sim product); exact RaceLab and iOverlay column/decimal settings (Discord or in-app only); Lovely Dashboard iRacing relative layout; F1 TV and IMSA/WEC graphic specifics beyond Le Mans live timing; iRacing eSports broadcast overlay specs; official SDK text on EstTime/F2Time semantics (the SDK docs site was unreachable); minimum font sizes and refresh rates of any product.
