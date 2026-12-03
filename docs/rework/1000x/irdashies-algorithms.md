# irdashies: algorithms worth reusing (with credit)

Source: https://github.com/tariknz/irdashies (TypeScript/Electron), read 2026-12-02.
Commit read: `9a8c1d6d33383d4f7728fbb346e29d42a5f9e3a3` (main, 2026-11-30, "fix: Gantry window keeps the old Windows title bar (#980)").
All paths below are relative to the repo root at that commit.

Licence: MIT, "Copyright (c) 2024 Tarik Alani". The MIT notice must be kept with any copied substantial portion.
We re-implement the *ideas* in C# 5 / vanilla JS, not the code. Credit line for our docs/About:
"Gap, reference-lap and sector algorithms adapted from irdashies by Tarik Alani and contributors (MIT)."

Honesty notes up front:
- The repo has moved on from the "lap history interpolation" that older write-ups describe. At this commit the live
  gap is a **per-car best-lap profile, not a rolling N-lap history**. See section 1.3.
- iRacing semantics of telemetry variables (e.g. what `CarIdxEstTime` means) are NOT documented in the repo; the
  descriptions here are what the code assumes, not independently verified.
- The generator of the bundled track drawings (`tracks/by-id/<TrackID>.json`) was not found (see 3.5).

---------------------------------------------------------------------------------------------------------------

## 6. Telemetry plumbing (read first, everything else hangs off it)

Files: `src/app/bridge/iracingSdk/iracingSdkBridge.ts`, `src/app/processors/ProcessorHost.ts`,
`src/app/processors/TelemetryProcessor.ts`, `src/app/sessionLifecycle/sessionLifecycle.ts`,
`src/app/processors/TrackStateProcessor.ts`, `src/frontend/components/TrackMap/useProgressAnimation.ts`.

**Architecture.** Main process owns the SDK. One poll loop reads a telemetry frame, feeds it to a `ProcessorHost`.
Each "processor" (Standings, RelativeGap, ReferenceLap, SectorTiming, FuelProjection, TrackState, LapLog...) keeps its
own state, declares `tickRateHz` (a number, or `'event'` = every frame) and publishes a versioned **snapshot** over a
channel. The renderer only subscribes to snapshots. The renderer never reads raw telemetry except the optional
Telemetry Inspector.

**Poll rate.**
- Loop: `sdk.waitForData(16 ms)`; on new data read the frame, run processors, then sleep the rest of the period.
- Base rate 25 Hz (`Math.min(60, Math.max(25, channelBus.maxActiveRateHz() ?? 25))`). It rises to the sim's native
  60 Hz only while a visible widget subscribes to a 60 Hz channel (LapTrace samples, Input widget). If no new data and
  the SDK is still OK (paused replay) it just waits 1000/25 ms and retries.
- iRacing SessionTick = 60 per second (`IRACING_TICKS_PER_SECOND = 60`); the host's frame clock is
  `SessionTick/60` (not SessionTime, because SessionTime freezes in a paused replay).

**Per-processor throttle (`takeTick`, ProcessorHost.ts).** Schedule per processor: `nextDueAt`, `lastRunAt`,
`lastFrameTime`.
```
takeTick(sched, hz, t):
  if hz == 'event' or t undefined: return true
  if t == sched.lastRunAt or t == sched.lastFrameTime: return true   # frozen clock (paused replay): always run
  seekBack = previous frame time exists and t < previous
  sched.lastFrameTime = t
  if !seekBack and sched.nextDueAt defined and t < nextDueAt - 1e-6: return false
  interval = 1/hz
  next = nextDueAt + interval          # advance from the previous DUE time, not from now: averages the true rate
  nextDueAt = (seekBack or next undefined or next + interval <= t) ? t + interval : next   # lag > 1 interval: restart, don't burst
  lastRunAt = t; return true
```
Rates: Standings 5 Hz, RelativeGap 5 Hz, FuelProjection 5 Hz, TrackState 25 Hz, LapLog 25 Hz,
ReferenceLap and SectorTiming = every frame.

**UI repaint throttling.** Snapshots are bumped (`version += 1`) only on change; widgets compare `version`.
TrackState rounds `CarIdxLapDistPct` to 0.001 (`Math.round(x*1000)/1000`) and only bumps the version if any array
element changed. The track map then does its own 60 fps requestAnimationFrame interpolation between the 25 Hz
snapshots (`ProgressInterpolator`: per car `start -> target`, `amount = min(1, elapsed/duration)`, wrap-aware shortest
delta (`>0.5 -> -1`, `<-0.5 -> +1`), duration = measured gap between snapshots clamped to 16.7..100 ms, default 40 ms).
An optional `maxFps` cap uses a deadline that advances by `minFrameMs` (never restarts on new data).

**Session YAML.** `SESSION_POLL_INTERVAL = 500 ms`: the bridge calls `sdk.getSessionData()` at most every 500 ms
(each call copies and transcodes the whole YAML even if nothing changed; there is no cheap check first). It republishes
only when `sdk.currDataVersion !== lastSessionVersion` (the SDK's session-info update counter). On republish:
`lifecycle._onSession(session)`, `processorHost.onSession(session)` (every processor's `init(session)` is called again,
so they rebuild their driver maps), then broadcast to renderers. Telemetry frames are processed after the session so a
paused seek has fresh data.

**Session change detection** (`sessionLifecycle.ts`):
- `SessionNum` (telemetry int) changed vs last seen -> `onSessionNumChange` (each processor resets: standings,
  fuel keeps lap history, reference laps clears active/best but keeps persisted).
- `WeekendInfo.SubSessionID` changed (string compare) -> new event: clear session-type table, `lastSessionNum = -1`.
- Session type per number comes from `SessionInfo.Sessions[].SessionType`; `onSessionTypeChange` fires
  'Practice' -> 'Race' etc.
- Extra reset triggers inside StandingsProcessor: `SessionTime` goes backwards, `SessionUniqueID` changes
  (both non-zero), or state falls from >= Checkered to < Checkered (race restart).
- Driver roster: cars with `!CarIsPaceCar && !IsSpectator` are tracked; a car missing from a later YAML is treated
  as "left". A YAML with an empty Drivers list is ignored.
- Disconnect (SDK stops publishing) -> reset everything, `enabled=false` for most processors; replay frames are
  ignored by processors that would otherwise record (`enter` event carries `replay`).

---------------------------------------------------------------------------------------------------------------

## 1. Relative panel

Files: `src/app/processors/RelativeGapProcessor.ts`, `src/app/processors/ReferenceLapProcessor.ts`,
`src/frontend/utils/referenceLapInterpolation.ts`, `src/frontend/utils/referenceLap.ts`,
`src/types/referenceLaps.ts`, `src/frontend/domain/standings/useDriverRelatives.tsx`,
`src/frontend/domain/standings/useDriverPositions.tsx`, `src/frontend/components/Standings/Relative.tsx`,
`src/frontend/domain/standings/relativeGapHelpers.ts`, `src/frontend/context/ReferenceLapStore/ReferenceLapStore.tsx`.

Telemetry used: `CarIdxLapDistPct`, `CarIdxEstTime`, `CarIdxLap`, `CarIdxOnPitRoad`, `CarIdxTrackSurface`,
`CamCarIdx`, `SessionTime`, `SessionNum`; session: `DriverInfo.Drivers[]` (`CarIdx`, `CarClassID`,
`CarClassEstLapTime`, `CarIsPaceCar`, `IsSpectator`), `DriverInfo.DriverCarIdx`, `DriverInfo.PaceCarIdx`.

### 1.1 Picking the cars ahead/behind (wrap-around)
Focus car = `CamCarIdx` if >= 0 else `DriverCarIdx` (so spectating/replay camera works). Runs at 5 Hz.
```
for each driver d (CarIdx >= 0) with finite CarIdxLapDistPct[d]:
    rel = pct[d] - pct[focus]
    if rel >  0.5: rel -= 1          # shortest way round the lap
    elif rel < -0.5: rel += 1
    relativePct[d] = rel             # + = ahead of focus, - = behind
```
Panel (`useDriverRelatives`): keep drivers that pass the filters in 1.4, sort by `relativePct` descending (furthest
ahead first), find the focus row, take `buffer` rows each side (default `buffer = 3`, so 7 rows; Relative.tsx pads to
`2*buffer+1` rows). There is NO distance cut-off other than the +/-0.5 lap wrap: with few cars a "car ahead" can be
nearly half a lap away.

### 1.2 Live gap in seconds
For each opponent a delta in seconds is published (`+` = opponent ahead). Choose a **reference lap** and a method:
```
ahead  = opponent if rel in (0, 0.5] else focus
behind = the other one                       # the chaser
behindLap = CarIdxLap[behind]
usePersist = (behindLap undefined) or behindLap <= 3     # first 3 laps: no personal best yet
ref = usePersist ? persistedLap[class of behind]
                 : (bestLap[behind] or persistedLap[class of behind])
if CarIdxOnPitRoad[ahead] or CarIdxOnPitRoad[behind] or ref missing or ref.finishTime < 0:
      delta = estimatedDelta(...)            # 1.2.3 fallback
else  delta = referenceDelta(ref, pct[opponent], pct[focus])      # 1.2.2
```
So the chaser's own best clean lap is the yard-stick for time-per-distance: "how long does *this car* take to drive
from the back car's position to the front car's position". Rationale given in code comments: the chaser is the one
who has to cover the distance.

#### 1.2.1 What is recorded (ReferenceLapProcessor, every telemetry frame, every car)
- Buckets: `pointsCount = ceil(trackLengthMetres / 10)` (`TARGET_SPACING_METERS = 10`; track length parsed from
  `WeekendInfo.TrackLength` "x.xx km/mi"; note code treats non-km as metres, which is likely wrong for "mi" tracks:
  not verified). `interval = round6(1/pointsCount)`.
- Per car an "active lap": `times[]`, `pointPos[]` (init -1), `tangents[]` (Float32Array), `startTime`, `finishTime=-1`,
  `isCleanLap`, `lastTrackedPct`.
- Each frame, per car with `CarIdxLapDistPct >= 0`:
```
bucket = clamp(floor(pct * pointsCount), 0, pointsCount-1)
clean  = !CarIdxOnPitRoad[car]  (and, LMU only, not voided)
if no active lap: start one: startTime = (pct <= interval ? sessionTime : MAX), isClean = (pct <= interval) && clean
elif active.lastTrackedPct > 0.95 and pct < 0.05:       # crossed the line
      active.finishTime = sessionTime  (no sub-tick interpolation)
      promote(active); start a new active lap
else:
      if !clean: active.isClean = false
      if pointPos[bucket] != -1: continue                # first sample in a bucket wins
      if bucket > 0 and pointPos[bucket-1] == -1: active.isClean = false     # skipped a bucket = gap = not clean
      if active.isClean: times[bucket] = sessionTime - startTime; pointPos[bucket] = pct
      active.lastTrackedPct = pct
```
- `promote(lap)` keeps the lap only if: clean, no `-1` left in `pointPos` (every bucket filled), lapTime > 0,
  and `persistedTime / lapTime >= 0.85` (`VALID_PACE_RATIO`: reject laps more than ~18% slower than the class
  reference), and it beats this car's current `bestLaps[carIdx]` (shorter lap time).
  Then tangents are precomputed (1.2.4) and it is stored as `bestLaps[carIdx]`; if it also beats the class
  persisted lap (class id > 0) it replaces `persistedLaps[classId]` and is saved to disk keyed
  `seriesId_trackId_classId` (speeds stripped). Persisted laps load at session init for every class in the
  field except the pace car's class.
- So: **one best clean lap per car** (not an average, not N laps), 10 m resolution, Float32, plus one class "ghost".
  Pit-road laps, off-script laps, and laps with missing buckets never become references.

#### 1.2.2 Reading a time at a track position (cubic Hermite / PCHIP)
`interpolateAtPoint(lap, pct)` (identical logic inlined in RelativeGapProcessor):
```
i0 = bucket(pct); i1 = bucket(pct + interval)           # clamped, no wrap
x0,y0,m0 = pointPos[i0], times[i0], tangents[i0]
x1,y1,m1 = pointPos[i1], times[i1], tangents[i1]
h = x1 - x0
if h <= 0:                      # next point is past the finish line
    h  = 1 - x0 + x1
    y1 = y1 + (finishTime - startTime)
t = (pct - x0) / h
return h00(t)*y0 + h10(t)*h*m0 + h01(t)*y1 + h11(t)*h*m1
  with h00 = 2t^3-3t^2+1, h10 = t^3-2t^2+t, h01 = -2t^3+3t^2, h11 = t^3-t^2
```
Missing data returns null (store version) or 0 (processor version: `count<2 or pct outside [0,1]` -> 0).
`referenceDelta(lap, pctOpponent, pctFocus)`:
```
d = interp(lap, pctOpponent) - interp(lap, pctFocus)
lapTime = finishTime - startTime
diff = pctOpponent - pctFocus
if diff <= -0.5: d += lapTime        # opponent is ahead across the line
elif diff >= 0.5: d -= lapTime       # opponent is behind across the line
```
Result: positive = opponent ahead, negative = opponent behind (shown as-is; default 2 decimals,
setting `delta.precision`).

#### 1.2.3 Fallback: `CarIdxEstTime`
Used when either car is on pit road, no reference lap exists yet, or the reference is invalid. Scales the leader's
class-relative estimate into the chaser's class pace so mixed-class gaps are sane:
```
FALLBACK_LAP_TIME = 90 (used when CarClassEstLapTime missing/<=0)
aheadLapT  = Drivers[ahead].CarClassEstLapTime  or 90
behindLapT = Drivers[behind].CarClassEstLapTime or 90
scaledAhead = CarIdxEstTime[ahead] * (behindLapT / aheadLapT)
delta = targetAhead ? scaledAhead - CarIdxEstTime[behind] : CarIdxEstTime[behind] - scaledAhead
if targetAhead  and delta < -behindLapT/2: delta += behindLapT        # wrap
if !targetAhead and delta >  behindLapT/2: delta -= behindLapT
```
If either `CarIdxEstTime` is non-finite -> `null` (shows placeholder). (The standings-side variant
`calculateClassEstimatedGap` in `relativeGapHelpers.ts` is simpler: `delta = scaledAhead - behindEst; if delta < 0: delta += behindClassEstLapTime`.)

#### 1.2.4 Tangents (monotone PCHIP, harmonic mean)
`precomputeTangents(lap)` runs once per promoted lap over the periodic lap (wraps ends using `lapTime`):
```
secant[i] = (y[i+1]-y[i]) / (x[i+1]-x[i])                # i in 0..n-2
tangent at i from neighbours left=secant[i-1], right=secant[i], widths wl, wr:
    if left * right <= 0: tangent = 0                    # local extremum or flat: no overshoot
    else: w1 = 2*wr + wl; w2 = wr + 2*wl
          tangent = (w1 + w2) / (w1/left + w2/right)      # weighted harmonic mean (Fritsch-Butland)
ends: left of index 0 = (y[0] - (y[n-1]-lapTime)) / (x[0] - (x[n-1]-1)); right of n-1 symmetric (+lapTime, +1)
```
**Spline: yes (cubic Hermite with PCHIP tangents), not linear.** With 10 m buckets linear would be nearly as good;
the spline matters mostly for sub-bucket accuracy on short tracks.

#### 1.2.5 Port notes for us
Our rig has CarIdx telemetry at 60 Hz in irdash; the same per-car best-lap profile can be built from the same
variables. Keep: 10 m buckets, first-sample-wins, clean-lap rules, 0.85 pace guard, persisted class lap (store in
`dash/` per track+car class), EstTime fallback. 5 Hz publish is plenty for display.

### 1.3 Lapped / lapping colour rule
Computed per row in `useDriverPositions.tsx` (`useDriverStandings`, used by Relative), races only:
```
progress(d) = CarIdxLap[d] + CarIdxLapDistPct[d]
lapDiff = round( progress(d) - progress(focus) )          # Math.round: half a lap or more counts as a lap
lappedState = lapDiff > 0 ? 'ahead' : lapDiff < 0 ? 'behind' : 'same'    (undefined if not a Race session)
```
Row colour (`DriverInfoRow.tsx`, not for the player row): `'behind'` -> `text-blue-400` ("is a lap down on you"),
`'ahead'` -> `text-red-400` ("is a lap or more up on you / lapping you"). Player row `text-amber-300`; cars off track
(surface -1) or on pit road -> `text-white/60` (dimmed). Caveat: `Math.round` makes a car 0.6 lap ahead *in raw
progress* count as one lap up; on a half-lap-wide relative that is the intended effect. Non-race sessions: no colour.

### 1.4 Filters (who is in the list)
`useDriverRelatives.isValidDriver`:
1. `carIdx <= -1`: out.
2. `carIdx === DriverInfo.PaceCarIdx`: out (pace car).
3. `carIdx === focusCarIdx`: always in (even in its own pit stall).
4. optional setting `hideDriversInPitStall`: `CarIdxTrackSurface === InPitStall (1)` -> out. Cars on pit road
   (entering/exiting) stay, dimmed.
5. `onTrack` = `CarIdxTrackSurface > -1` (i.e. not `NotInWorld`): garage / not-yet-loaded / disconnected cars out.
6. Non-finite `relativePct` -> out.
Spectators: no explicit filter in the relative path; they have no world surface (-1) so rule 5 removes them. In
`createDriverStandings` and the track map spectators and `CarIsPaceCar` are filtered explicitly.
`TrackLocation` enum: NotInWorld -1, OffTrack 0, InPitStall 1, ApproachingPits 2, OnTrack 3.

---------------------------------------------------------------------------------------------------------------

## 2. Standings

Files: `src/app/processors/StandingsProcessor.ts`, `src/frontend/domain/standings/createStandings.ts`,
`useDriverStandings.tsx`, `useDriverPositions.tsx`, `src/frontend/utils/time.ts`,
`src/frontend/components/Standings/components/DriverInfoRow/cells/{DeltaCell,PitStatusCell,DriverStatusBadges,LastTimeCell}.tsx`.

### 2.1 Data flow
- Processor (5 Hz) copies raw arrays into one snapshot: `CarIdxOnPitRoad, CarIdxLap, CarIdxLapCompleted,
  CarIdxTrackSurface, CarIdxF2Time, CarIdxPosition, CarIdxClassPosition, CarIdxBestLapTime, CarIdxLastLapTime,
  CarIdxEstTime, CarIdxLapDistPct, CarIdxTireCompound, CarIdxSessionFlags, CarIdxP2P_*`; non-finite -> 0.
  It also tracks per car: `lastPitLap` (= `CarIdxLap` whenever on pit road), `firstObservedLap`, and
  `previousCarTrackSurface` (updated only when surface >= 0 and `SessionState < Checkered`).
- Row ORDER and `Position/ClassPosition` come from the **session YAML**: `SessionInfo.Sessions[n].ResultsPositions`
  (practice/quali fall back to `QualifyResultsInfo`). That list updates at the 2 Hz YAML poll, i.e. it is slower
  than telemetry. Cars absent from results (no lap yet) are appended after the ranked ones, sorted by numeric car
  number, with class positions continuing after the class count (`notYetInResults`).
- Optional **live position** (`useLivePosition`): `StandingsProcessor.updateLiveClassPositions`, race only, state
  Racing/Checkered:
  `progress = CarIdxLapCompleted + CarIdxLapDistPct` per car (pace car skipped), grouped by `CarIdxClass`, sorted by
  (laps completed desc, then progress desc). Towed cars (`surface==InPitStall` and previous surface != ApproachingPits)
  freeze their progress at the last non-tow value. After the chequered flag, cars that completed a lap after the
  leader crossed rank by YAML result position. Gives positions faster than the YAML.

### 2.2 Class grouping and order
`groupStandingsByClass`: bucket by `carClass.id` (`CarClassID`); sort groups by `CarClassRelSpeed` of the first
member, fastest class first. Alternative `groupStandingsBySpeed`: by best overall `Position` of each class leader
(leaders with a lap time), ties by `CarClassRelSpeed`. Inside a class: by `ClassPosition` (YAML `ClassPosition + 1`,
YAML is zero-based; live mode overrides with live class position).
Slicing for a small panel (`sliceRelevantDrivers`): player's class = top 3 + player +/- 3 (`buffer = 3`),
topped up to at least 10 rows; other classes: first 3. Defaults `numNonClassDrivers=3, minPlayerClassDrivers=10,
numTopDrivers=3`.

### 2.3 Gap to class leader (`augmentStandingsWithGap`)
Race, **classic mode** (no live positions): `gap = driver.delta - classLeader.delta` where `delta = CarIdxF2Time`
(iRacing's own "time behind the overall leader"). Class leader: no gap (dash).
Race, **live mode**: use the reference-lap gap (same engine as Relative, but looking *forward only*):
```
ref = getReferenceLap(driverIdx, classId, usePersistence = driver.lap <= 1)
if onPitRoad[leader] or onPitRoad[driver] or ref.finishTime < 0:
      gap = calculateClassEstimatedGap(leader EstTime, driver EstTime)
else  gap = calculateReferenceGap(ref, pct[leader], pct[driver])
referenceGap: d = interp(ref, pctOpp) - interp(ref, pctPlayer); if pctOpp < pctPlayer: d += lapTime
```
Cars not `onTrack` (surface <= -1, or leader off) get no gap in races. Value shown = `abs(gap)`.
Lap difference: `laps = -floor( (leaderLap + leaderPct) - (driverLap + driverPct) )` with
`lapForProgress(lap, pct)`: lap 0/undefined -> 1; negative lap with valid pct -> lap+1.
Non-race (practice/quali): `gap = driver.delta` where delta = `bestLap - classLeaderBestLap` (`<= 0` hidden); leader
shows no gap. Class fastest map is built from results `FastestTime > 0`.

### 2.4 Interval (to the car ahead in the same class)
`augmentStandingsWithInterval`:
- Class leader / no car ahead: undefined.
- Live race mode: forward reference gap from car ahead to this car, plus whole laps:
  `wholeLaps = aheadLap - behindLap - (aheadPct < behindPct ? 1 : 0)`, with `pct == 1` treated as next lap's 0;
  `interval = wholeLaps*lapTime + referenceGap(ref, aheadPct, behindPct)`, `lapTime = ref.finish-ref.start`, or
  fallback `class est lap time` with `fractionalLap * lapTime` when pit road/no ref. Rejects negative or non-finite.
- Classic: `interval = abs(thisGap - aheadGap)`; if the car ahead is the leader (gap undefined), the interval is the
  car's own gap. In "laps" display mode, if the car ahead is >= 1 whole lap up (`floor` of progress difference):
  `{value: undefined, laps: -n}`.
- Race requires both cars `onTrack`; practice/quali ignores that (cars sit in the pits after a hot lap).

### 2.5 Formatting (`utils/time.ts`, `DeltaCell.tsx`)
```
formatGap(s, dp=2): undefined -> ''; |s| >= 60 -> "M:SS" (seconds floored, sign kept for negative); else s.toFixed(dp)
formatTime(s, 'full'): undefined or s < 0 -> '';  totalMs = round(s*1000);  "M:SS.mmm" (h:mm:ss.mmm if >= 1h)
   'mixed': one decimal, floored (not rounded);  'seconds-full': "S.mmm";  'seconds-mixed': "S.d"
```
Defaults in the standings manifest: gap `decimalPlaces: 1`, interval `1`; relative delta `precision: 2`;
fastest/last lap time format `'full'` (m:ss.mmm); average lap `'mixed'`. Decimal places are a per-column setting
(1/2/3).
DeltaCell display: value is a `Gap {value, laps}`: if `laps != 0` -> `"<laps>L"` (laps is **negative** for cars
behind, i.e. "-1L", a deliberate "iRacing shows laps behind as negative" choice; `showSign` only prefixes `+` for
positive); else if value defined -> `formatGap`; else the placeholder `buildDeltaPlaceholder(dp)`: a single `-`
centred in the width of "00.0"/"00.00" (`2 + 1 + dp` characters, padded with non-breaking spaces) so columns do not
jump. If we want "+1L" we must flip the sign ourselves.

### 2.6 Sentinels
- `CarIdxBestLapTime` / `CarIdxLastLapTime`: used only if `> 1`; else fall back to the YAML result's
  `FastestTime` / `LastTime`; else `-1`. `-1` and anything `< 0` prints as empty. 0 is "no time".
- `lastTimeState`: if `lastTime > 0 && lastTime == fastest` -> `'session-fastest'` (purple, `text-purple-400`) when
  this car holds the class fastest lap, else `'personal-best'` (green, `text-green-400`). Class fastest = lowest
  `FastestTime > 0` in results for that class (first car wins on ties).
- Gap/interval/delta `undefined` -> placeholder dash. `CarIdxF2Time` 0 is accepted as-is; leader dash.
- `CarIdxEstTime` must be finite and `>= 0` (in the player-gap variant) or the gap is undefined.
- LapDistPct `-1` (not in world) -> excluded (`> -1` checks).

### 2.7 PIT / OUT / TOW / DNF / off-track
`PitStatusCell.tsx` + `DriverStatusBadges.tsx` (priority order top to bottom as drawn: DNF, TOW, OUT, PIT, "L n"):
```
dnf  = CarIdxSessionFlags & Disqualify (0x00020000)      -> "DNF"
tow  = surface == InPitStall(1) and prevSurface != ApproachingPits(2) and prevSurface defined
       and sessionType == 'Race' and lastLap truthy      -> "TOW"   # teleported to the pit stall without driving in
pit  = onPitRoad and ( surface == ApproachingPits(2)
                       or (surface == InPitStall(1) and prevSurface == ApproachingPits(2))
                       or prevSurface undefined or sessionType != 'Race' )          -> "PIT"
lastPit = !onPitRoad and lastPitLap > 1 and surface != NotInWorld                   -> "L <lap>" (stint lap)
out = !onPitRoad and lastPitLap and (lastPitLap == lastLap or (pitExitAfterSF and lastPitLap+1 == lastLap))
      and surface != NotInWorld                                                       -> "OUT"  (first lap after the stop)
stint lap = pitExitAfterSF ? lap - lastPitLap : lap - lastPitLap + 1
pitExitAfterSF = pit-exit percentage > 0.85 (pit exit is just before the line)
```
Other flag bits used on the row: `Repair 0x00100000`, `Black 0x00010000` (penalty), `Furled 0x00080000` (slowdown).
Off-track: `CarIdxTrackSurface == 0` (`OffTrack`); in standings an `onTrack=false` row (surface -1) is dimmed
(`text-white/60`) and gets no gap in races.

---------------------------------------------------------------------------------------------------------------

## 3. Track map

Files: `src/frontend/components/TrackMap/{TrackCanvas.tsx,trackDrawingUtils.ts,useProgressAnimation.ts}`,
`hooks/{useDriverProgress,useStartFinishLine}.ts(x)`, `src/frontend/domain/track/{useTrackDrawing,trackDrawingLoader,
trackDrawing,useSessionTrackDrawing}.ts`, `src/frontend/context/shared/useCarIdxOffTrack.tsx`,
`src/app/processors/TrackStateProcessor.ts`.

### 3.1 Placing a car on the outline
Outline = precomputed polyline `trackPathPoints[]` (x,y in a 1920x1080 drawing space), `totalLength`, and the
start/finish point's arc length `startFinish.point.length` + `startFinish.direction` ('clockwise'/'anticlockwise').
```
progress = CarIdxLapDistPct (0..1, wrapped; -1 = not on track -> car dropped)
adj = (totalLength * progress) % totalLength
len = direction == 'anticlockwise' ? (sfLength + adj) % totalLength
                                   : (sfLength - adj + totalLength) % totalLength
f   = len / totalLength * (points.length - 1)
i1 = floor(f); i2 = min(i1+1, last); a = f - i1
pos = lerp(points[i1], points[i2], a)             # linear between polyline vertices
```
The path is drawn from the *drawing's* start, the S/F line is somewhere on it, and direction says which way
`LapDistPct` increases relative to the polyline. (Polyline vertices are not equally spaced in metres, so this assumes
the generator spaced them evenly in arc length; not verified.) Interpolated at 60 fps between 25 Hz snapshots
(see section 6).

### 3.2 Dot, label, colours (`drawDrivers`)
- Draw order (`compareDriverDrawOrder`): pit-road cars first (underneath), then everyone else by session position
  descending (leader on top), player always last (on top).
- Dot: filled circle, radius `driverCircleSize` (player `playerCircleSize`), in the 1920x1080 drawing space scaled
  to fit. Fill = player highlight colour (default amber) or class colour (`CarClassColor`); text white.
  Leader highlight (optional `invertLeaderColor`): white fill + class-coloured text and 4 px outline.
- Label text (`displayMode`): car number (default), session position, or live position; **pit-road cars show "P"**.
  Font size = `circleRadius * (trackmapFontSize/100)`, centred, vertically centred using
  `(actualBoundingBoxAscent - actualBoundingBoxDescent)/2` of the measured text (cached per car).
- Pit: `CarIdxOnPitRoad` -> fill `#999999`, text white, label "P". The player's own pit state also shows an
  overlay badge.
- Off track: `CarIdxTrackSurface === 0` (`useCarIdxOffTrack`) -> yellow (`yellow-400`) outline, line width 10 (drawing units).
- Cars with `progress <= -1` (not in world) are removed; the pace car (`PaceCarIdx`), `CarIsPaceCar`, and spectators
  are excluded from the roster; unranked drivers (no class position yet) are numbered after the ranked ones by
  qualifying position, then by car number (`localeCompare numeric`).

### 3.3 Start/finish line
`useStartFinishLine`: find the polyline vertex nearest the S/F point, tangent from its two neighbours
(`next - prev`; at the ends use the single neighbour), normalise, perpendicular = `(-ty, tx)`; the S/F tick is drawn
along the perpendicular.

### 3.4 Sector dividers / colours on the map
`drawSectorDividers` draws short ticks at each `SplitTimeInfo.Sectors[i].SectorStartPct` (skipping sector 0 = S/F);
`drawSectorColors` colours the path per sector using the colours from section 4. Not read in depth.

### 3.5 Where the outline comes from
Bundled JSON per iRacing `WeekendInfo.TrackID`: `src/frontend/domain/track/tracks/by-id/<TrackID>.json`, loaded
lazily with `import.meta.glob` and cached; type `TrackDrawing {active:{inside,outside (SVG path strings),
trackPathPoints, totalLength}, startFinish:{line,arrow,point{x,y,length},direction}, turns[]}`. `tools/track-drawings.ts`
only reads/writes these files; **I did not find the script or data source that produced the geometry** (likely
iRacing's published SVG track assets pre-processed offline). LMU has no drawing: its geometry comes from the session
object (`LmuTrackMap`), loop closed by appending the first point. No runtime derivation from telemetry.
This agrees with our own note that `data/iracing-maps` came from irdashies.

---------------------------------------------------------------------------------------------------------------

## 4. Sector timing, live delta, predicted lap

Files: `src/app/processors/SectorTimingProcessor.ts`, `src/frontend/context/SectorTimingStore/SectorTimingStore.tsx`,
`src/frontend/domain/sectors/sectorColorUtils.ts`, `src/frontend/components/SectorDelta/hooks/useLiveSectorDelta.ts`,
`src/frontend/context/shared/useReferenceLapSectorTimes.ts`, `src/frontend/components/LapTimeLog/hooks/useLapTimeLog.ts`,
`.../LapTimeLog/LapTimeLog.tsx`, `.../LapTimeLog/components/LiveDeltaBar.tsx`, `src/app/processors/LapLogProcessor.ts`.

### 4.1 Sector boundaries
From session YAML `SplitTimeInfo.Sectors[]` (`SectorNum`, `SectorStartPct`), sorted by start pct (init re-run on each
YAML republish; state resets only if the boundaries changed). `sectorIdx(pct)` = last sector whose
`SectorStartPct <= pct`.

### 4.2 Measuring sector times (player car, every frame)
Telemetry: `LapDistPct`, `SessionTime`, `SessionNum`, `IsOnTrack`.
```
crossing time is linearly interpolated inside the tick:
   t_cross = t_prev + (boundary - pct_prev) / (pct_now - pct_prev) * (t_now - t_prev)
wrap at S/F: delta < 0 and prevPct >= lastSector.start and pct < sectors[1].start
   -> t_cross computed with boundary 1, pct_now + 1; completes the last sector and starts a new lap
else if delta >= MIN_PROGRESS (0.00005) and sectorIdx(pct) != current: completeSector(t_cross)
sectorTime = t_cross - sectorEntryTime ; sectorEntryTime = t_cross
```
Guards (constants): `MIN_PROGRESS = 0.00005`; teleport if `delta < -MIN_PROGRESS` (not a wrap), or
`delta > MAX_FORWARD_JUMP = 0.5`, or (`0 < tickDuration < MAX_SPEED_CHECK_WINDOW = 5 s` and
`delta/tickDuration > MAX_LAP_PCT_PER_SECOND = 0.08`, i.e. > 8 % of the lap per second) -> null the current sector
and mark `sectorEntryValid=false` until the next boundary. First frame after leaving the car or tow:
`IsOnTrack` false marks the sector in progress "unclean" (`sectorEntryUnclean`) and everything is skipped while off the
world. Two result sets: **inclusive** (all valid sectors) and **clean** (excludes unclean ones). Per set it keeps
current-lap times, previous-lap times, per-sector session bests and the previous best (to show improvement).
LMU only: `LmuLapInvalidated` past 5 % of the lap marks unclean.

### 4.3 Colours
Final sector colour vs session best of that sector (`computeSectorColor` in the store):
```
if best == null: default
if time <= best: PURPLE
ratio = (time - best) / best
ratio <= green  -> GREEN ; ratio <= yellow -> YELLOW ; else RED
```
Thresholds (widget settings are *percent*): defaults `green = 0.5 %`, `yellow = 1.0 %` (stored as fractions
0.005 / 0.01; the store constants `DEFAULT_GREEN/YELLOW_THRESHOLD` are the same). Ghost comparison
(`computeGhostSectorColor`) is identical but compares to the sector time cut from the class persisted ("ghost") lap,
`refTime <= 0` -> default. Ghost sector times: sector start time = `interpolateAtPoint(refLap, sectorStartPct)`
(sector 0 = 0), sector time = next start - this start (last sector uses `lapTime`).

### 4.4 Live delta within the sector
`useLiveSectorDelta`: `delta = (SessionTime - sectorEntryTime) - ghostElapsed`, where
`ghostElapsed = referenceDelta(refLap, currentLapDistPct, sectorStartPct)` (time the reference lap takes from the sector
start to the current position). `refLap = getReferenceLap(player, class, usePersistence=false)`: own best, else the
class ghost. Positive = behind. `null` if the sector entry is invalid or no ref. Display rounds `LapDistPct` to 4 dp,
`SessionTime` to 2 dp.

### 4.5 Lap delta bar and "predicted lap"
There is **no home-made prediction**; it uses iRacing's own delta channels:
`LapDeltaToSessionBestLap` (+ `_OK`) or `LapDeltaToSessionLastlLap` (+ `_OK`; the SDK name really has the double l).
```
reference = (method == 'lastlap') ? LapLastLapTime : LapBestLapTime      # method default 'bestlap'
liveDelta = chosen LapDelta... ; only accepted if its _OK flag is true
FREEZE_TIME = 5 s : delta is held (not updated) while LapCurrentLapTime <= 5 s or while crossing the line
the held delta is refreshed at most every 100 ms
predictedLap = reference + delta          (shown only if current > FREEZE_TIME and delta defined)
```
Line crossing: `prevLapDistPct > 0.95 && lapDistPct < 0.05` sets a "transitioning" flag until `lapDistPct > 0.05`
(avoids the LapCompleted/LapLastLapTime lag). Delta bar: range +/-1 s (`LIVE_DELTA_BAR_RANGE_S = 1`), fill % =
`min(|delta|/1, 1)`, green when negative (faster), red when positive; inactive/dirty = neutral. A lap is "dirty"
(latched for the lap) on: off-track surface, incident count rose, LMU void; "pitted" latched if the pit surface is seen.
`MAX_HISTORY_ENTRIES = 60` laps kept.

---------------------------------------------------------------------------------------------------------------

## 5. Fuel calculator

Files: `src/app/processors/FuelProjectionProcessor.ts`, `src/shared/fuel/FuelProjectionEngine.ts`,
`src/shared/fuel/lapValidity.ts`, `src/frontend/components/FuelCalculator/{useFuelCalculation.tsx,fuelCalculations.ts,defaults.ts}`.

Telemetry: `FuelLevel`, `FuelLevelPct`, `Lap`, `LapDistPct`, `OnPitRoad`, `PlayerCarTowTime`, `SessionFlags`,
`SessionTime`, `SessionNum`, `SessionLapsRemain`, `SessionTimeRemain`, `SessionState`, `IsOnTrack`, `CamCarIdx`,
`CarIdxLap/Position/LapDistPct/ClassPosition/BestLapTime/LastLapTime`; session `DriverInfo.DriverCarFuelMaxLtr`,
`DriverCarMaxFuelPct`, `CarClassEstLapTime`, `SessionInfo.Sessions[].SessionLaps/SessionType`. 5 Hz.

### 5.1 Measuring a lap's fuel (engine, per frame)
```
lap-start state: lapStartFuel = FuelLevel at the crossing, lapCrossingTime, accumulatedRefuel = 0
flags this lap: wasTowed (PlayerCarTowTime > 0 at any frame), onPitRoadDuringLap, isLapFullyGreen
refuel detect: if FuelLevel rose > 0.05 and > 5 s since last refuel: accumulatedRefuel += rise
crossing = (prevLapDistPct > 0.9 and LapDistPct < 0.1) or Lap incremented by exactly 1
  ignore if no Lap increment and lapTime < MIN_LAP_TIME (10 s)             # false wrap
completedLap = Lap - 1
fuelUsed = lapStartFuel + accumulatedRefuel - FuelLevel
emit lap if completedLap >= 1, fuelUsed > 0, lapTime >= 10 s, and not the first partial lap after a discard/reset
LAP_DIST_RESET_THRESHOLD = 0.5: LapDistPct jumping back by > 0.5 (reset to pits/teleport) -> restart projection
Lap number going DOWN (rewind/new session) -> startLap(), reset
```
Lap record: `{fuelUsed, lapTime, isGreenFlag = isLapFullyGreen, isOutLap = was on pit road at lap start,
isInLap = on pit road at any time in the lap, wasTowed, isValidForCalc = !wasTowed && !isOutlier && isLapFullyGreen}`.
Green = `SessionFlags & (Caution | CautionWaving | Black) == 0` throughout the lap. So **caution laps and pit laps are
excluded** from averages (caution via `isValidForCalc`; in/out laps via the UI filter below). History kept: 50 laps
(`MAX_LAP_HISTORY`), newest first.

Outlier test (`validateLap`, uses last 10 recorded laps): `fuelUsed <= 0 or lapTime <= 0` invalid; with fewer than 3
valid reference laps accept; else with `q1,q3` quartiles of valid laps (`index = floor(n*0.25 / 0.75)`),
accept if `q1-2*IQR <= fuel <= q3+2*IQR` **or** `|fuel - mean| <= 0.15*mean`.

### 5.2 Averages (`useFuelCalculation`)
```
validLaps = laps with isValidForCalc
fullLaps  = validLaps without isOutLap and without isInLap ; lapsToUse = fullLaps if any else validLaps
avgLaps   = mean fuelUsed of lapsToUse[0 .. N-1], N = settings.avgLapsCount || 3   # the "3-lap average"
avg10Laps = mean of lapsToUse[0..9] (else avgLaps)
avgAllGreenLaps = mean of green laps in lapsToUse (else avg10Laps)
fallbacks when avgLaps <= 0: qualifying max consumption, else mean of last 5 historical laps, else live projection
min/max of fuel use over source laps (findFuelMinMax)
consumptionTrend = (mean(newest 3) - mean(laps 3..5)) / mean(older) * 100   (needs >= 4 laps)
trendAdjustedConsumption = avgForConsumption * (1 + max(0, trend)/100)       # only ever increases
lapsWithFuel = FuelLevel / trendAdjustedConsumption
```
Confidence by number of valid laps: `>= 8 high, >= 4 medium, >= 2 low, else very-low`.

### 5.3 Laps remaining
- Fixed-lap race: `SessionLapsRemain + (1 - LapDistPct)` (SessionLapsRemain counts whole laps after this one).
- Timed race (`SessionLapsRemain` == 32767 = `TIMED_SESSION_LAPS`; in the processor a race is "timed" if
  `SessionTimeRemain > 0 and != 604800`): processor projection: leader progress `Lead = (Lap-1) + pct`,
  `leaderFinish = ceil(Lead + TimeRemain / leaderLapTime)`, `timeUntilLeaderFinishes = (leaderFinish - Lead)*leaderLapTime`,
  `playerFinish = ceil(playerProgress + thatTime / playerLapTime)`, capped by configured laps; lap times from the class
  leader pace (mean of last 5 class-leader green-flag laps within +2 s of the fastest, `CLASS_PACE_HISTORY=5`,
  `CLASS_PACE_OUTLIER_SECONDS=2`), else `CarClassEstLapTime`, else best lap; need both >= 10 s.
  Local fallback: `avg lap time` (or the fastest of the 3-lap average), `timeAtLine = TimeRemain - lapTime*(1-pct)`,
  `futureLaps = ceil((timeAtLine + 0.5)/lapTime)`, `0.5 s` padding (`TIME_PADDING_SECONDS`).
- White or chequered flag: only the rest of this lap: `1 - LapDistPct`.
- Race, finished (`SessionState >= 5`): 0.

### 5.4 Fuel to finish / to add / pit window
```
adjustedMargin = (safetyMargin(default 0.3 L) + 0.25 L intrinsic) * confidenceMultiplier   # very-low 1.5, low 1.3, medium 1.15, high 1.0
fuelNeeded   = lapsRemaining * trendAdjustedConsumption + adjustedMargin
canFinish    = FuelLevel >= fuelNeeded
fuelAtFinish = FuelLevel - lapsRemaining * trendAdjustedConsumption
tank         = session DriverCarFuelMaxLtr * DriverCarMaxFuelPct (else FuelLevel/FuelLevelPct, else 60 L)
stopsRemaining = fuelLevel >= fuelNeeded ? 0 : ceil((fuelNeeded - FuelLevel) / tank)
fuelToAdd = stopsRemaining > 1 ? tank - FuelLevel : max(0, fuelNeeded - FuelLevel)
lapsPerStint = tank / trendAdjustedConsumption
pitWindowOpen = Lap + 1
pitWindowClose = max(open, Lap + floor(lapsWithFuel * 0.8))                 # 80 % of the fuel range
earliestPitLap (stops > 0): maxLapsWithAllStops = lapsPerStint * stops; excess = that - lapsRemaining;
        excess >= 0 ? Lap + 1 : Lap + max(1, ceil(-excess)); never later than pitWindowClose
targetConsumption (save-fuel target per lap) = FuelLevel / lapsRemaining
target scenarios: n = floor(lapsWithFuel): offer n-1, n, n+1 laps with fuelPerLap = FuelLevel / lapCount
status thresholds (defaults, % of fuel left to finish?): green 35, amber 15, red 10  (exact meaning not traced)
```
### 5.5 Live (within-lap) projection `project()`
Blends the in-progress lap with history, used for the "this lap" reading:
```
reference = lastLapUsage if within 20 % of avg, else avg, else qualify use, else 3.2 L
if lapDistPct in [0.001, 0.99] and FuelLevel <= lapStartFuel (no refuel this lap):
    live = clamp(currentLapUsage / lapDistPct, 0.1, 20)
    conf = pct < 0.5 ? pct : 0.5 + (pct-0.5)/0.5*0.3
    projected = (live*conf + reference*(1-conf)) * (1.02 + 0.05*(1-conf))     # 2-7 % safety
    clamp to +/-50 % of the previous projection
smoothing: factor = min(0.3, 0.1*(1+2*pct)); 0.05 if pct > 0.9; step limited to 0.2 L; exponential approach
```

---------------------------------------------------------------------------------------------------------------

## Not found / not verified
- Generator and exact source of `tracks/by-id/*.json` geometry (3.5).
- The track-length unit handling for miles (1.2.1), and equal arc-length spacing of `trackPathPoints` (3.1).
- Meaning/scale of `fuelStatusThresholds` green 35 / amber 15 / red 10 (5.4).
- Internals of `drawSectorColors` (3.4) and the LapTrace processors (not needed here).
- Anything about iRacing telemetry semantics beyond how the code uses it.
