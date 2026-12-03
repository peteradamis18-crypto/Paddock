# Around the race: what the best products show before, between, after, in replay, and at idle

Research date 2026-12-02. Companion to `research-benchmarks.md` (the in-race timing screen); nothing from that file is repeated here.

**Honest limits, read first.**
- Web fetch could read vendor docs, GitHub READMEs, iRacing's support site and a few articles. It could NOT read: Garage 61's own pages (only third-party descriptions), iRacing's members-site results page and new-UI analysis (login wall; no public description found), F1 TV / broadcast grid graphics beyond one Autosport article, IMSA PDFs (binary, unreadable by the fetcher), ORBS and RaceSpot (a search found nothing about either), and CrewChief's post-race behaviour (no official doc found).
- Marked **[confirmed]** = read in a source listed in section 5. **[convention]** = how motorsport broadcast and timing normally work, from general knowledge, not a quote. **[memory]** = iRacing API / SDK details I know from experience but did not re-verify on a page today; check against a real response before building. **[not confirmed]** = say exactly that.
- Nothing here is a design. Peter's rule stands: numbers and labels, not sentences. Each item says what he gains.

## 1. Tables per moment

### 1.1 Before the session (garage, grid, "about to start")

| Product | What it shows | Exact fields / format | What Peter would gain |
|---|---|---|---|
| iRacing black boxes F1/F4/F5/F11 [confirmed] | F1: in-sim date and time, DC lap count. F4: fuel to add, refuel toggle, remaining and est. laps, tearoff and fast-repair toggles. F5: tyres to change, compound, cold pressures. F11: basic weather and a "request spotter weather" button | numbers in boxes, set by keys | Baseline: all of this is keyboard-driven. Peter's deck can show the same on one screen and set it with one press |
| F1 broadcast build-up grid [confirmed in part: Autosport 2022 says a redesigned starting-grid format exists; field list not in the article] [convention] | Full-screen grid in rows of two, pole at front | car number, driver 3-letter code or surname, team colour or livery, qualifying time or gap to pole, tyre compound at start, often grid penalties marked | He sees the whole field he is about to race, who is ahead, who he is next to, in one glance |
| Le Mans / WEC timing page [confirmed in benchmarks] | Class-coloured car numbers, class position (PiC) | number + class colour | Class colour on the grid means "which cars are my class" without reading |
| Weather block on F1 live timing [confirmed: a track map with wind direction, north up, and a three-hour graph cycling track temp, air temp, wet/dry, wind speed, humidity, pressure] | Track and air temperature, humidity, wind, rain yes/no | `TRACK 34.2C  AIR 27.0C  WIND 12 km/h` with direction arrow | Temperature predicts grip; he never has to open F11 |
| iRacing session / race info [memory] | Series, track, car, class, number of cars, strength of field (SOF), session type and length, start time, official yes/no | `SOF 2,350  22 CARS  45 MIN  STANDING/ROLLING` | One line says how hard the field is and how long the race is |
| iRacePlan / Stint Planner [confirmed] | Strategy before the event: driver assignments, stint durations, pit timing, fuel loads, tyre compound; colour-coded timeline by driver / tyre / fuel; several strategy options | Inputs: event length, track, car; optional fuel rate, min/max stint, pit preferences. Export to Garage 61 | For a solo sprint: one row "PIT LAP 21-25, ADD x L" decided before green. For long races a stint bar |
| Garage 61 [confirmed in part] | Lap records per car and track; free live timing with track map, gaps, stints and iRacePlan strategy (added May 2026 per Coach Dave Academy; not dated on the iRacePlan page) | Per-car, per-track record list; CSV export | "What is the lap target here for this car" before the first lap |
| Coach Dave Delta [confirmed in part] | Session history, goals, fuel estimator, leaderboards, ranks | not described at field level | Target time and fuel estimate before the race |
| CrewChief [confirmed in part] | Voice only. Fuel per lap and per minute on request, pit-crew fuel/tyre call, optional auto-refuel on pit entry | spoken | Nothing to look at; Peter has no screen need here, but the numbers it uses are the same ones |

### 1.2 In the pits between sessions (practice -> qualifying -> race, or between races)

| Product | What it shows | Exact fields / format | What Peter would gain |
|---|---|---|---|
| Garage 61 browser analyser [confirmed] | Every lap recorded in the background; compare to others in the same car; corner-by-corner, line distance, fuel and tyre stats | CSV export; leaderboards by car and track | "What did I just do" without opening anything: auto-upload |
| Coach Dave Delta [confirmed] | Telemetry vs reference lap: line, braking, throttle, gears; side-by-side video; "Auto Insights" = the corners where most time is lost with a suggested cause (braking, entry, apex, exit) | list of corners ranked by time lost | The one insight he can act on in the next session: a single sentence-free chip "T5 BRAKE EARLY -0.18". Careful: his rule is no sentences, so show corner + cause word + seconds |
| VRS [confirmed in part] | Driving Analyzer comparing your laps with coach/data-pack laps, telemetry in sync with video; a "virtual coach" that suggests a combined best lap or sector focus | not described at field level | Same idea: rank of where time is. "Ideal lap" (sum of best sectors) is the headline number [convention, used by many tools; not confirmed in VRS] |
| iRacing F1/F6 [confirmed] | F6 shows tyre temps and wear of the last set removed (Peter had the tyre panel removed, so skip) | | |
| Pit-wall style strategy board [convention + iRacePlan confirmed] | Stints done / left, fuel at each stop, laps remaining | `STINT 2/3  LAP 31/62  FUEL +34 L` | Before the next race: nothing to configure, auto-filled |
| Setup carry-over [not confirmed in any product I could read] | | | Do not claim; would need his own history |

### 1.3 After the race

| Product | What it shows | Exact fields / format | What Peter would gain |
|---|---|---|---|
| iRacing results page [memory; login-walled, no public description found] | Finish position, class position, starting position, laps, interval, incidents, average and best lap, laps led, iRating and licence change (old -> new), SR change, car/team | table; the API returns old_irating, new_irating, old_license_level, new_license_level, old/new `safety_rating`/CPI, incidents, laps_led, best_lap_time, average_lap | The result he cares about: position, +/- positions, iRating and SR change, incidents. All in one card, no website |
| iRacing new-UI per-session extras [memory] | Lap chart (positions by lap), lap times graph, event log (incidents, cautions), "Race Summary" | graphs | Position-by-lap line is the most readable "story of the race" |
| F1 TV / broadcast classification [convention] | Finishing order with gap to winner, fastest lap holder marked (purple), positions gained/lost arrows vs grid, fastest-lap point, penalties | `1  44 HAM  1:32:15.234`, then `+4.612`, `+1 LAP`; arrows `^3 v2` | At a glance "I gained 5" without maths |
| IMSA official post-race documents [partly confirmed: titles only, PDFs unreadable: lap chart, analysis by lap, drive time, time cards] | Lap chart (position each lap), per-lap analysis (lap times, pit laps), driver drive time, time card per car | printed tables | Shows that lap-by-lap time card per car is the standard post-race record: a lap list with pit laps flagged |
| Racing Reference style [convention] | Start, finish, laps led, incidents/DNF reason, points | start -> finish | "Start 14 -> Finish 9" is the cleanest summary |
| Coach Dave Delta / Garage 61 [confirmed] | Session history, lap list, fuel and tyre stats; Garage 61 free tier keeps the last year | | Race goes into history automatically |
| Trading Paints | Only a source of liveries (user request); no post-race content | | See section 4 |
| Trophi.ai "Post Session Debrief" [search result only; not read] | Described as post-session lap analysis | not confirmed | Ignore except as evidence AI "debrief" is the market trend; likely sentences = slop for Peter |

### 1.4 Replay and highlights

| Product | What it shows / does | Exact fields / format | What Peter would gain |
|---|---|---|---|
| iRacing replay (built in) [confirmed] | Play/pause, fast forward, rewind, slow motion, frame step; camera tool (Ctrl-F12) | key bindings | Baseline; Peter's deck already drives replay by SDK broadcast |
| RobertsmaniaReplay [confirmed] | Auto markers for offtrack incidents, overtakes, undertakes, radio broadcasts, race start, driver finishes, manual markers; filter by car or marker type; next/previous marker, next/previous iRacing incident, watch "most exciting moment", jump to race start / live, camera by name | marker list; thresholds NOT stated in README | The model for "jump to next incident / overtake" keys |
| Replay Director (engineered.at) [confirmed in part] | Auto Director: scan replay for events, apply a generated camera plan, weights per event type, focus on a chosen car number; OBS overlays: Current Driver, Driver Ahead, Driver Behind, F1-style leaderboard | event weights; workflow: start at race start, Scan for Events, Apply Camera Events | The model for "make the highlight automatically about MY car". Event types not named in the article |
| iracing-replay-video (GitHub) [search result only] | Converts replay to video with leaderboards and fastest laps | needs separate capture software | Evidence that the leaderboard overlay + fastest-lap is the standard replay overlay |
| ORBS, RaceSpot [not confirmed] | Search found nothing. Do not cite | | |
| YouTube conventions [confirmed in part, general YouTube guidance, not motorsport-specific] | Median top-ranking video 8-9 min but length is not the goal; manual chapters help retention; titles ~50-60 chars with one keyword and a hook; thumbnails 1280x720, 16:9, JPEG under 2 MB, large legible text; tags matter little; thumbnail A/B testing exists | `Track - Car - Result`, chapters `0:00 Start`, `3:12 Overtake P5`, ... | If Paddock ever exports a highlight, chapters from markers cost nothing. Racing-specific conventions NOT confirmed |
| F1 broadcast replay [convention] | Replays keyed to events: start, first lap, overtakes, incidents, last lap, chequered flag; "driver battle" graphic with gap and tyre age | | Our event list (section 2) |

### 1.5 Idle / home (no session running)

| Product | What it shows | What Peter would gain |
|---|---|---|
| iRacing home / members site [memory, not confirmed] | Next race countdown from the schedule, series list, last results, license and iRating | Not a model: it is a website |
| Garage 61 home [confirmed in part] | Recent sessions, records | "Last race" card |
| Coach Dave Delta [confirmed in part] | Goals, ranks, session history | A goal bar |
| F1 broadcast pre-roll [convention] | Countdown to lights out, session schedule, circuit map with corner numbers and DRS zones | A countdown to the next scheduled race and a clean circuit map |
| Sim rig idle (our own) | Not researched elsewhere; the useful content is: last race card, next race (series/time) from the schedule, rig health, and the gallery | Nothing new to copy; do not fill it with slogans |

## 2. Copy this: 15 specific items

1. **Result card with start -> finish and positions gained** (Racing Reference / F1 classification). `P14 -> P9  +5`, laps led, incidents. Data: results JSON.
2. **iRating and SR change on the same card** (iRacing results page). `iR 2,310 -> 2,342 (+32)  SR 3.48 -> 3.51`. Data: results JSON; requires sign-in.
3. **Position-by-lap line** (iRacing lap chart; IMSA lap chart). One line, his car highlighted, others faint. Data: `lap_chart_data` endpoint, or built from telemetry `CarIdxPosition` per lap.
4. **Fastest lap marker in purple, personal best in green** (F1 and Le Mans convention, in benchmarks). On the result row and the lap list.
5. **Lap list with pit laps and incident laps flagged** (IMSA analysis-by-lap / time card). `L12 1:32.418  PIT`, `L15 1:35.221  4x`.
6. **Corners ranked by time lost, with a cause word** (Coach Dave Delta Auto Insights). `T5 -0.18 BRAKE`. Needs a reference lap; Garage 61 or own best.
7. **Ideal lap / best sectors** (standard in timing tools [convention]). `IDEAL 1:31.9  BEST 1:32.4`.
8. **Next / previous incident, overtake, and "my car" replay keys** (RobertsmaniaReplay). Deck keys, one press.
9. **Auto-markers on the replay timeline** (RobertsmaniaReplay, Replay Director): start, incidents, overtakes, last lap, finish. Marker list becomes chapters.
10. **Grid card before the green**: car number, class colour, name, iRating, qualifying gap (F1 grid graphic + iRacing driver info). Real livery thumbnails only if the real iRacing asset exists (premium rule).
11. **Weather and track temperature chip with wind** (F1 timing weather block). `TRACK 34 C  AIR 27 C  WIND 12`.
12. **Session facts line**: SOF, cars, length, start type (iRacing session info).
13. **Pre-computed pit window and fuel to add before the green** (iRacePlan Stint Planner, RaceLab fuel calculator in benchmarks). `PIT L21-25  ADD 38 L`.
14. **Automatic upload and history, no clicking** (Garage 61 background agent). Our own: write every race to a local history on exit.
15. **Strip that shows only one next action** (F1 designers: "there can't be just numbers everywhere on screen" [confirmed, Autosport]). Applies to every after-race screen: result, then one button "NEXT RACE".

### Top 10 in one line each
1. Result card with start -> finish, +/- positions, laps led, incidents (Racing Reference / F1 classification).
2. iRating and SR change on the same card (iRacing results).
3. Position-by-lap line (iRacing lap chart / IMSA lap chart).
4. Purple fastest-lap and green personal-best markers (F1, Le Mans).
5. Lap list with pit and incident laps flagged (IMSA time card).
6. Corners ranked by time lost with a cause word (Coach Dave Delta).
7. Auto-markers and next-incident / next-overtake deck keys (RobertsmaniaReplay).
8. Grid card before green: number, class colour, iRating, quali gap (F1 grid graphic).
9. Weather, track temp and wind chip (F1 timing weather block).
10. Pre-race pit window and fuel to add (iRacePlan / RaceLab).

## 3. Slop to avoid

- **AI "debrief" paragraphs** (Trophi.ai-style post-session text, "virtual coach" blurbs): sentences, against Peter's rule; also easy to be wrong. Use ranked numbers.
- **Fake liveries or hand-drawn cars** on the grid (memory: real assets only). Use the car class colour and number until a real iRacing asset is loaded.
- **Trading Paints as a feature**: it is only a livery source; do not build a screen around it.
- **Showing every number everywhere** (the F1 designer quote above). One result card, one chart, one button.
- **Rating deltas without a source of truth**: iRating "projected" gains are estimates; label as `EST` if shown live, show real only after the official result exists.
- **Percentile or "consistency score" gimmicks** invented by us. None confirmed in the products read; skip.
- **Highlight reels that need editing**: a video export is a different product. Only copy markers and chapters.
- **Pretending the results API is available offline.** It needs sign-in; see section 4.
- **Confetti, trophies, fireworks**: not premium broadcast style.
- **Tyre panels**: Peter had them removed (memory). Do not add back.

## 4. iRacing data each item needs

Key: **Live** = available from the running sim with no login. **Post** = from the session YAML after the session ends (still no login). **API** = iRacing /data API, needs sign-in.

| Item | Source | Fields / keys | Needs sign-in? |
|---|---|---|---|
| 1 result card: start/finish, laps led, incidents | Session YAML `SessionInfo.Sessions[n].ResultsPositions[]` [memory] | `Position`, `ClassPosition`, `CarIdx`, `Lap`, `Time`, `FastestLap`, `FastestTime`, `LastTime`, `LapsLed`, `LapsComplete`, `Incidents`, `ReasonOutStr`; start position from the qualify session or `QualifyResultsInfo.Results[]` | No (Live while running; final after the chequered flag; sometimes the YAML is only complete a moment after the end) |
| 2 iRating/SR change | `GET /data/results/get?subsession_id=...` [memory] | per driver: `old_irating`, `new_irating`, `old_license_level`, `new_license_level`, `old_sub_level`/`new_sub_level` (safety rating x 100), `old_cpi`/`new_cpi`, `incidents`, `laps_led`, `position`, `starting_position`, `best_lap_time`, `average_lap`, `reason_out` | **Yes** (OAuth2 or legacy login; accounts with 2FA do not work with the legacy method [confirmed: iracingdataapi wrapper page]). Results appear a short time after the race. Live fallback: `DriverInfo.Drivers[].IRating`, `LicString` (before only) and own estimate marked `EST` |
| 3 position-by-lap line | Telemetry `CarIdxPosition`, `CarIdxLapCompleted` sampled each lap, or `GET /data/results/lap_chart_data` [memory; endpoint exists in wrappers, `SubsessionChartLap` class confirmed in Aydsko docs] | per lap: car, lap number, position | Telemetry: no. API: yes |
| 4 purple/green markers | `CarIdxBestLapTime`, `CarIdxLastLapTime`; session-best from ResultsPositions `FastestTime` | | No |
| 5 lap list with pit/incident flags | Telemetry `LapLastLapTime`, `OnPitRoad`, `PlayerCarMyIncidentCount` per lap; API `results/lap_data` has per-lap time and flags (`LapFlags` enum confirmed in Aydsko) | | Telemetry: no. API: yes |
| 6 corners ranked by time lost | Telemetry `LapDistPct`, `Speed`, `Brake`, `Throttle`, `SteeringWheelAngle` for each lap vs best lap; corner list from track map data we own | | No (own data). Garage 61 reference lap requires their login; not planned |
| 7 ideal lap | Sector bests from `SplitTimeInfo.Sectors[].SectorStartPct` and own crossing times (fixture shows 4 sectors at Road Atlanta, see benchmarks) | | No |
| 8 incident / overtake keys | Replay SDK broadcast (existing `dash/src/replay.cs`), iRacing's built-in next-incident replay search; our own markers from `CarIdxPosition` changes and `PlayerCarMyIncidentCount` increments | `ReplayFrameNum`, `ReplayFrameNumEnd`, `ReplaySessionNum`, `ReplaySessionTime` | No |
| 9 replay markers | Same: record `SessionTime` and `ReplayFrameNum` when an event fires during the race (cheap), rather than scanning the replay afterwards (RobertsmaniaReplay monitors telemetry live [confirmed]; thresholds not published) | | No |
| 10 grid card | `DriverInfo.Drivers[]`: `CarNumber`, `UserName`, `IRating`, `LicString`, `CarClassID`, `CarClassColor`, `CarClassShortName`, `CarIsPaceCar`, `IsSpectator`, `CarScreenName`; grid order from `QualifyResultsInfo` or `SessionInfo.Sessions[]` qualify `ResultsPositions` | | No. Livery image: not in the feed; skip until a real asset path is found |
| 11 weather chip | Telemetry `TrackTemp`, `TrackTempCrew`, `AirTemp`, `WindVel`, `WindDir`, `RelativeHumidity`, `Skies`, `WeatherType`; session YAML `WeekendInfo.TrackAirTemp`, `TrackSurfaceTemp`, `TrackWindVel`, `TrackWindDir`, `TrackSkies`, `TrackPrecipitation` | | No |
| 12 session facts line | `WeekendInfo.TrackDisplayName`, `TrackConfigName`, `TrackLength`, `NumCarClasses`, `SeriesID`, `SeasonID`, `EventType`, `Official`; `WeekendInfo.WeekendOptions` (`StandingStart`, `NumStarters`, `IncidentLimit`, `FullCourseCautions`, `TimeOfDay`); `SessionInfo.Sessions[]` `SessionType`, `SessionLaps`, `SessionTime`. Strength of field: **not a YAML key I know of**; compute from `IRating` of drivers (iRacing's SOF formula is not public to me; mark ours `EST`) | | No |
| 13 pit window and fuel to add | Telemetry `FuelLevel`, own per-lap use, `SessionLapsRemainEx`, `SessionTimeRemain`, `PitsOpen` | | No |
| 14 history on exit | Write own JSON at session end from the YAML; for API enrichment, results by `WeekendInfo.SubSessionID` | `SubSessionID` is in YAML; API lookup needs sign-in | YAML part: no |
| 15 next race / schedule | `GET /data/season/race_guide` [memory], `series/seasons` | start times | **Yes** |

Notes on sign-in: the API is the only place iRating/SR after-race values and the official lap chart live. Entering credentials is outside what the build agents may do (project rule 5); a one-time sign-in Peter does himself, or skip the API and use the YAML plus clearly labelled estimates. Rate limits exist [confirmed: the wrapper exposes `rate_limit` data after a request]; results are cached by iRacing for 900 seconds [confirmed in a third-party API note].

## 5. Sources

- iRacing black box screens: https://support.iracing.com/support/solutions/articles/31000167257-black-box-screen-information
- iRacing spotter and crew chief messages: https://support.iracing.com/support/solutions/articles/31000170136-competition-spotter-and-crew-chief-messages
- Python wrapper for the iRacing Data API (auth, methods, 2FA caveat): https://pypi.org/project/iracingdataapi/ and https://github.com/jasondilworth56/iracingdataapi
- Aydsko .NET wrapper class index (SubsessionChartLap, LapFlags, SubsessionEventLogItem): https://adrianjsclark.github.io/aydsko-iracingdata/api/Aydsko.iRacingData.Results.html
- Results endpoint note (900 s cache): https://glama.ai/mcp/servers/@emilioSp/iracing-data-mcp-server/blob/39cfc82ef5b1bb13ad8fa1724ee4644d42a4f5b0/README_API_Documentation.md (third party; field names in section 4 come from my memory of the official docs, not this page)
- RobertsmaniaReplay (replay markers): https://github.com/Robertsmania/RobertsmaniaReplay
- Replay Director article: https://engineered.at/articles/how-to-record-better-iracing-replays-in-2026
- Coach Dave Delta vs Garage 61: https://coachdaveacademy.com/tutorials/coach-dave-delta-vs-garage-61-which-is-best-for-you/
- Coach Dave strategy guide (little hard data): https://coachdaveacademy.com/tutorials/guide-to-strategy-in-iracing/
- VRS FAQ and academy: https://virtualracingschool.com/faq/ (via search results)
- iRacePlan stint planner: https://iraceplan.com/blog/introducing-the-stint-planner-revolutionize-your-race-strategy-with-iraceplan-s-most-powerful-tool-yet
- F1 2022 graphics (Autosport): https://www.autosport.com/f1/news/first-look-at-f1s-fresher-new-tv-graphics-for-2022-season/9098634/
- F1 timing screen weather description (via search result): https://importednonstop.pages.dev/posts/how-to-understand-formula-1-live-timing1455435 (low-quality mirror; treat as unverified)
- YouTube guidance: https://support.google.com/youtube/answer/12340300 and https://www.dreamhost.com/blog/youtube-seo-strategy/ (general, not motorsport)
- IMSA post-race document titles (PDFs not readable by the fetcher): https://nbcsports.brightspotcdn.com/a5/19/7fb054bf474388964c291fe2af0d/19-analysisbylap-race.PDF
- CrewChief: https://github.com/Sparten/CrewChiefV4 and https://simracingcockpit.gg/crew-chief-setup/

**Not confirmed, try next:** iRacing's members results page layout (needs a login; Peter or a screenshot would settle it); Garage 61 session page fields (needs the app or a screenshot); F1 TV grid graphic exact fields; ORBS / RaceSpot; RobertsmaniaReplay detection thresholds (read its source); how iRacing computes strength of field; whether ResultsPositions in the live YAML is final the instant the flag falls; Trading Paints (only relevant as a livery source, no asset path found).
