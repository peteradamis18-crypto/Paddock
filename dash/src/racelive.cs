// RACE LIVE (1000x card R1, docs/rework/1000x/PLAN.md section 3): the race screen's timing data, made in irdash so the page only draws.
// The race part (statebuilder.cs RacePart, every 250 ms while he drives) gets from here:
//   board    every car (no pace car, no spectators) by class, then class position (distance order until iRacing posts positions):
//            gap to the class leader (iRacing's CarIdxF2Time; the field log's line crossings while F2Time has nothing), interval,
//            laps down, last/best (field.cs's live view, the one source of lap times; the sim's arrays when nothing is logged), chip
//   rel      three cars ahead on track, Peter, three behind (all classes, the shortest way round the lap), the F3 lap relationship and
//            a live signed gap (never F2Time): irdashies' method (docs/rework/1000x/irdashies-algorithms.md 1.2, MIT, with credit):
//            each car's best clean lap as time-since-the-line in 10 m buckets, read back with a monotone cubic (PCHIP); the chaser's
//            lap is the yard-stick; CarIdxEstTime (scaled by the class est lap time, wrapped by half a lap) while a lap is missing
//            or either car is on pit road
//   sectors  Peter's sectors (SplitTimeInfo), crossing times interpolated between frames: this lap, last lap, his best, his best before
//            this lap's crossing (prev, what a crossed sector is compared to), his class's best
//   outside races (card R5) no lap relationship (rel lap 0), and the board's order, BEST, GAP and INT all from iRacing's best lap
//   fastest  the fastest lap of his class; grid/gained (QualifyResultsInfo); rejoin (pitloss.cs: cars within the stop's loss behind him)
//   phase    card R6 (findings-next I3): grid, formation, green, final, finished (races only, else null) from SessionState, his
//            SessionFlags (white) and the lap counts; "final" holds for the whole last lap, "finished" once HE has crossed the line after
//            the chequered flag; the board rows then carry "g", each car's grid place (the grid delta in place of INT)
//   pen      card R6 (I2): "dq", "black" or "repair" while iRacing flags HIS car (CarIdxSessionFlags[me] when the sim has it, with his
//            SessionFlags; "penFrom" says "car" or "session"), null when it clears
//   card R7 (findings-next N11, N1, N7), every one optional for the page:
//   stop     on a board row in a race: the lap the car last drove into the pit lane (CarIdxLap when CarIdxOnPitRoad turns on); absent = none
//   trend    on the relative's rows right ahead of and right behind him in a race: how much the gap changes a lap, in seconds (the size of
//            the gap at each of HIS line crossings, up to the last 4; negative = closing), and "catch" the laps until it closes (null when
//            it does not close or more than 99); the history starts again when the car was not next to him at a crossing or they swapped
//   recent   his last five lap times, oldest first (each new value of his last lap time, every session type); irdash keeps them, the page
//            does not count laps itself
//   card R8 (findings-pass-3 item 11), optional for the page:
//   q        on a board row on the grid and in the parade: the car's qualifying time (QualifyResultsInfo, else its best lap in this
//            event's other sessions: sdkreader.cs Qual); absent = none, and absent once the race is green (the part stays small)
//   card R9 (findings-pass-4 item 12), optional for the page, sent only while true:
//   towS     the seconds of his tow still to go (PlayerCarTowTime) in a race before his flag
//   out      the lap he left the race on: his car left the world after being in it (a retirement), or iRacing disqualified him
//   card W28-C (findings-pass-24 items 4, 7, 8), optional for the page, sent only while true:
//   gOld/iOld on a board row in a race: its GAP / INT has not moved for 3 s (a timing-point figure held, not live)
//   lapOk    outside races on a flying lap: false once he has been off track since the line (iRacing will not count the lap)
//   PitJson  for statebuilder's pit object while he is on pit road: his speed (km/h), the pit limit (session text), the pit clock
//   DeckPit  card W30-C part 1: /deck/summary's pit part, the services he has asked for (PitSvFlags) and OnPitRoad; null out of the car
// Fed every frame from the SDK reader's thread (Feed: sectors and lap profiles need every frame); read on the state builder's
// thread (Json). One lock. Nothing here touches iRacing or a file.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace IRDash
{
    static class RaceLive
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        const double Bucket = 10;                     // metres per profile point (irdashies TARGET_SPACING_METERS)
        const double FallbackLap = 90;                // irdashies FALLBACK_LAP_TIME, when a class has no CarClassEstLapTime

        // a best clean lap: time since the line at the first sample in each bucket (X = that sample's lap fraction), PCHIP tangents M
        sealed class Prof { public double[] X, T, M; public double Start, Lap = -1; public bool Clean; public int Filled; }

        sealed class Car
        {
            public double PP = -1, PT; public int PSurf = -2; public bool EverIn, Tow;
            public int Sec = -1; public double SecT; public bool SecOk, SecPit;
            public double[] Cur, Last, Best;           // sector times: this lap, the last lap, the best per sector this session (NaN = none)
            public double[] Prev;                      // the best per sector before the last crossing of it (card R5: the comparison target,
                                                       // so a sector that just became his best reads -0.087, not ±0.000 against itself)
            public Prof Active, Ref;                   // the lap being recorded; the car's best clean lap
            public bool PPit; public int StopLap;      // R7 N11: on pit road at the last frame; the lap of its last stop (0 = none)
            public int LapIn;                          // R9: CarIdxLap at the last frame the car was in the world (0 = never)
            public double PitIn = -1;                  // W28-C: the sim time it last drove onto pit road (the pit clock)
            public bool Fly, Cut, NextCut;             // W28-C: this lap began at the line on track (a flying lap); it went off track/incident since
            public int LastInc = -1;                   // player incident counter for unified 1x+ lap validity
            // Monotonic unwrapped lap progress: absorbs 1-5 tick S/F wrap desyncs between CarIdxLapDistPct and CarIdxLapCompleted
            public int LastLc = int.MinValue, LcOff;
            public double LastPct = -1, SmoothProg = double.NaN, LcOffAt, ProgT = -1;
        }

        const double WrapHoldSec = 3.0;

        static double CalcProg(Car c, int lc, double pct, double t, bool tow, bool mutate)
        {
            if (c == null || c.LastLc == int.MinValue || c.LastPct < 0)
            {
                double init = lc + pct;
                if (mutate && c != null) { c.LastLc = lc; c.LastPct = pct; c.LcOff = 0; c.LcOffAt = t; c.ProgT = t; c.SmoothProg = init; }
                return init;
            }
            int off = c.LcOff;
            double offAt = c.LcOffAt;
            int dLc = lc - c.LastLc;
            double dt = t - c.ProgT;
            bool wrapFwd = c.LastPct > 0.75 && pct < 0.25;
            bool wrapBack = c.LastPct < 0.05 && pct > 0.95;

            if (tow || dt < 0 || dt > 5.0 || Math.Abs(dLc) >= 2)
            {
                off = 0;
            }
            else if (off == 0)
            {
                if (dLc == 0 && wrapFwd) { off = 1; offAt = t; }                        // pct wrapped forward before lc incremented
                else if (dLc == 1 && !wrapFwd && pct > 0.75) { off = -1; offAt = t; }   // lc incremented before pct wrapped
                else if (dLc == 0 && wrapBack && dt <= 1.5) { off = -1; offAt = t; }    // tiny backward roll/jitter across S/F
            }
            else if (off == 1)
            {
                if (dLc == 1) off = 0;                                                  // lc caught up
                else if (dLc != 0 || pct >= 0.25 || t - offAt > WrapHoldSec) off = 0;
            }
            else if (off == -1)
            {
                if (dLc == 0 && wrapFwd) off = 0;                                       // pct wrapped to catch up
                else if (dLc == -1) off = 0;
                else if (dLc != 0 || pct <= 0.75 || t - offAt > WrapHoldSec) off = 0;
            }

            double prog = (lc + off) + pct;
            if (mutate) { c.LastLc = lc; c.LastPct = pct; c.LcOff = off; c.LcOffAt = offAt; c.ProgT = t; c.SmoothProg = prog; }
            return prog;
        }

        // W28-C: a race gap that has not moved for this long is held from its last timing point, not live (the page dims it)
        const double GapHeld = 3.0;
        sealed class Held { public double V = double.NaN, At; }
        static readonly Dictionary<int, Held> gapSeen = new Dictionary<int, Held>();
        static bool IsHeld(int idx, double v, double t)
        {
            Held h; if (!gapSeen.TryGetValue(idx, out h)) { h = new Held(); gapSeen[idx] = h; }
            if (double.IsNaN(v)) { h.V = double.NaN; return false; }
            if (double.IsNaN(h.V) || Math.Abs(v - h.V) > 0.0005 || t < h.At) { h.V = v; h.At = t; }
            return t - h.At > GapHeld;
        }

        static Car[] cars = new Car[64];
        static readonly Dictionary<int, Prof> classRef = new Dictionary<int, Prof>();
        static readonly Dictionary<int, double[]> classFast = new Dictionary<int, double[]>();
        static int sessNum = int.MinValue; static string track = ""; static double lastT = -1; static double[] starts = new double[0]; static int buckets;
        // R7 N1: per car, [his laps completed, the gap's size] at his line crossings (last 4); R7 N7: his last lap times (last 5)
        static readonly Dictionary<int, List<double[]>> gapHist = new Dictionary<int, List<double[]>>();
        static int histLc = -1;
        static readonly List<double> recent = new List<double>(); static double recentLast = -1;
        const int HistKeep = 4, RecentKeep = 5;

        static void ClearLaps() { gapHist.Clear(); histLc = -1; recent.Clear(); recentLast = -1; gapSeen.Clear(); }

        public static void Reset()
        {
            lock (gate) { cars = new Car[64]; classRef.Clear(); classFast.Clear(); sessNum = int.MinValue; track = ""; lastT = -1; starts = new double[0]; buckets = 0; ClearLaps(); }
            PhaseReset();
        }

        static double At(Frame f, string n, int i) { return Sdk.NumAt(f, n, i); }

        // ---------------- every frame ----------------
        public static void Feed(Frame f, SdkSession s)
        {
            if (f == null || !f.Connected || s == null) { if (sessNum != int.MinValue) Reset(); return; }
            if (f.Num("IsReplayPlaying") != 0 || !Sdk.Has(f, "CarIdxLapDistPct")) return;
            double t = f.Num("SessionTime"); int sn = (int)f.Num("SessionNum");
            lock (gate)
            {
                if (sn != sessNum || s.Track != track || t < lastT - 1)
                {
                    cars = new Car[64]; classRef.Clear(); classFast.Clear(); ClearLaps();
                    sessNum = sn; track = s.Track; starts = s.SectorStarts ?? new double[0];
                    buckets = s.TrackM > 100 ? (int)Math.Ceiling(s.TrackM / Bucket) : 400;
                }
                if (t <= lastT) return;          // the same sim tick again
                lastT = t;
                bool hasSurf = Sdk.Has(f, "CarIdxTrackSurface"), hasLc = Sdk.Has(f, "CarIdxLapCompleted"), race = IsRace(f, s);
                bool hasInc = Sdk.Has(f, "PlayerCarMyIncidentCount");
                int meIdx = Sdk.Has(f, "PlayerCarIdx") ? (int)f.Num("PlayerCarIdx") : s.PlayerIdx;
                int myInc = hasInc ? (int)f.Num("PlayerCarMyIncidentCount") : 0;
                int n = Math.Min(64, s.Drivers.Length);
                for (int i = 0; i < n; i++)
                {
                    SdkDriver d = s.Drivers[i];
                    if (d == null || d.IsPaceCar || d.IsSpectator) continue;
                    Car c = cars[i]; if (c == null) { c = new Car(); cars[i] = c; }
                    double pct = At(f, "CarIdxLapDistPct", i);
                    int surf = hasSurf ? (int)At(f, "CarIdxTrackSurface", i) : (pct >= 0 ? 3 : -1);
                    bool pit = At(f, "CarIdxOnPitRoad", i) != 0;
                    if (pct < 0 || surf == -1) { c.PP = -1; c.Active = null; c.Sec = -1; c.SecOk = false; c.Tow = false; c.LastLc = int.MinValue; c.LastPct = -1; c.SmoothProg = double.NaN; c.LcOff = 0; continue; }
                    if (pct >= 1) pct -= Math.Floor(pct);
                    c.EverIn = true;
                    { int ln = (int)At(f, "CarIdxLap", i); if (ln > 0) c.LapIn = ln; }      // R9: the lap he goes out on, if he does
                    // TOW: in the pit stall without having driven in (irdashies 2.7); over when it leaves the stall
                    if (surf == 1 && race && c.PSurf >= 0 && c.PSurf != 1 && c.PSurf != 2) c.Tow = true;
                    if (surf != 1) c.Tow = false;
                    {
                        double rawLcD = hasLc ? At(f, "CarIdxLapCompleted", i) : At(f, "CarIdxLap", i) - 1;
                        int rawLc = (int)Math.Max(-1, Math.Floor(rawLcD));
                        CalcProg(c, rawLc, pct, t, c.Tow, true);
                    }
                    // R7 N11: a stop = onto pit road from the track in a race (not the first frame in the world: a pit-lane start), lap 1 on
                    if (race && pit && !c.PPit && c.PP >= 0) { int lp = (int)At(f, "CarIdxLap", i); if (lp >= 1) c.StopLap = lp; }
                    if (pit && !c.PPit) c.PitIn = t;                 // W28-C: the pit clock starts as the car drives onto pit road
                    // W28-C: lap validity (iRacing has no LapInvalidated channel): a lap begun at the line on track is a flying lap; off
                    // track (surface 0) or 1x+ incident anywhere on it and iRacing will not count it in practice or qualifying
                    if (c.PP < 0) { c.Fly = false; c.NextCut = false; }
                    else if (c.PP > 0.75 && pct < 0.25 && t - c.PT <= 1.5) { c.Fly = !pit && surf != 1 && surf != 2; c.Cut = c.NextCut; c.NextCut = false; }
                    if (pit) { c.Fly = false; c.Cut = false; c.NextCut = false; }
                    if (surf == 0)
                    {
                        c.Cut = true;
                        if (pct > 0.85) c.NextCut = true;
                    }
                    if (i == meIdx && hasInc)
                    {
                        if (c.LastInc >= 0 && myInc - c.LastInc >= 1 && c.Fly && !pit)
                        {
                            c.Cut = true;
                            if (pct > 0.85) c.NextCut = true;
                        }
                        c.LastInc = myInc;
                    }
                    c.PPit = pit;
                    Step(c, d.ClassId, pct, t, pit);
                    c.PP = pct; c.PT = t; c.PSurf = surf;
                }
            }
        }

        static bool IsRace(Frame f, SdkSession s)
        {
            SdkSessionRow row = s.For((int)f.Num("SessionNum"));
            string type = row != null ? row.Type : s.Type;
            return (type ?? "").IndexOf("Race", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        static void Step(Car c, int cls, double pct, double t, bool pit)
        {
            int K = starts.Length;
            if (c.PP < 0)       // just came into the world: nothing is timed until the next line or sector line
            {
                c.Sec = K > 1 ? SectorOf(pct) : -1; c.SecOk = false; c.Active = null;
                if (K > 1 && c.Cur == null) { c.Cur = Nans(K); c.Best = Nans(K); c.Prev = Nans(K); }
                return;
            }
            double pp = c.PP, dt = t - c.PT;
            bool wrap = pp > 0.75 && pct < 0.25, fwd;
            double span = wrap ? (1 - pp) + pct : pct - pp;
            fwd = dt > 0 && dt <= 1.5 && span >= 0 && span <= 0.1;
            if (!fwd)
            {
                // a tow, a reset or a hole in the data: the sector and the lap in progress are not timed
                if (span < 0 && span > -0.002 && !wrap) return;        // a tiny step back (the sim's jitter) changes nothing
                c.Sec = K > 1 ? SectorOf(pct) : -1; c.SecOk = false; c.Active = null;
                return;
            }
            if (span == 0) return;
            // ---- sectors: every sector line passed between the two frames, in order, its time interpolated ----
            if (K > 1)
            {
                if (c.Cur == null) { c.Cur = Nans(K); c.Best = Nans(K); c.Prev = Nans(K); }
                if (pit) c.SecPit = true;
                for (int pass = 0; pass < 2; pass++)
                    for (int k = 0; k < K; k++)
                    {
                        double b = starts[k], frac;
                        if (!wrap) { if (pass > 0 || !(b > pp && b <= pct)) continue; frac = (b - pp) / span; }
                        else if (pass == 0) { if (!(b > pp)) continue; frac = (b - pp) / span; }
                        else { if (!(b <= pct)) continue; frac = ((1 - pp) + b) / span; }
                        double tc = c.PT + dt * frac;
                        int done = (k + K - 1) % K;
                        if (c.SecOk && c.Sec == done)
                        {
                            double st = tc - c.SecT;
                            c.Cur[done] = st;
                            c.Prev[done] = c.Best[done];       // the best before this lap's crossing: what this sector is compared to
                            if (!c.SecPit)
                            {
                                if (double.IsNaN(c.Best[done]) || st < c.Best[done]) c.Best[done] = st;
                                double[] cf; if (!classFast.TryGetValue(cls, out cf)) { cf = Nans(K); classFast[cls] = cf; }
                                if (double.IsNaN(cf[done]) || st < cf[done]) cf[done] = st;
                            }
                        }
                        if (k == 0) { c.Last = c.Cur; c.Cur = Nans(K); }      // the line: this lap becomes the last lap
                        c.Sec = k; c.SecT = tc; c.SecOk = true; c.SecPit = pit;
                    }
            }
            // ---- the lap profile (irdashies ReferenceLapProcessor) ----
            int n = buckets; if (n < 10) return;
            if (wrap)
            {
                double tx = c.PT + dt * (1 - pp) / span;
                Prof a = c.Active;
                if (a != null && a.Clean && a.Filled == n) { a.Lap = tx - a.Start; Promote(c, cls, a); }
                a = new Prof(); a.X = Nans(n); a.T = new double[n]; a.Start = tx; a.Clean = !pit; c.Active = a;
            }
            Prof p = c.Active; if (p == null) return;
            if (pit) p.Clean = false;
            if (!p.Clean) return;
            int bk = Math.Max(0, Math.Min(n - 1, (int)Math.Floor(pct * n)));
            if (!double.IsNaN(p.X[bk])) return;                     // the first sample in a bucket wins
            if (bk > 0 && double.IsNaN(p.X[bk - 1])) { p.Clean = false; return; }      // a skipped bucket: not a clean lap
            p.X[bk] = pct; p.T[bk] = t - p.Start; p.Filled++;
        }

        static void Promote(Car c, int cls, Prof a)
        {
            if (a.Lap <= 15) return;
            Prof cr; classRef.TryGetValue(cls, out cr);
            if (cr != null && cr.Lap / a.Lap < 0.85) return;         // more than ~18 % off the class's best: not a yard-stick
            if (c.Ref != null && c.Ref.Lap <= a.Lap) return;
            Tangents(a);
            c.Ref = a;
            if (cr == null || a.Lap < cr.Lap) classRef[cls] = a;
        }

        static int SectorOf(double pct) { int k = 0; for (int i = 0; i < starts.Length; i++) if (starts[i] <= pct) k = i; return k; }
        static double[] Nans(int n) { double[] a = new double[n]; for (int i = 0; i < n; i++) a[i] = double.NaN; return a; }

        // monotone tangents (Fritsch-Butland weighted harmonic mean), the lap closed on itself (irdashies 1.2.4)
        static void Tangents(Prof p)
        {
            int n = p.X.Length; p.M = new double[n];
            for (int i = 0; i < n; i++)
            {
                double xl = i > 0 ? p.X[i - 1] : p.X[n - 1] - 1, yl = i > 0 ? p.T[i - 1] : p.T[n - 1] - p.Lap;
                double xr = i < n - 1 ? p.X[i + 1] : p.X[0] + 1, yr = i < n - 1 ? p.T[i + 1] : p.T[0] + p.Lap;
                double wl = p.X[i] - xl, wr = xr - p.X[i];
                if (wl <= 0 || wr <= 0) { p.M[i] = 0; continue; }
                double left = (p.T[i] - yl) / wl, right = (yr - p.T[i]) / wr;
                if (left * right <= 0) { p.M[i] = 0; continue; }
                double w1 = 2 * wr + wl, w2 = wr + 2 * wl;
                p.M[i] = (w1 + w2) / (w1 / left + w2 / right);
            }
        }

        // time since the line at lap fraction pct on this profile (cubic Hermite between the two points around pct)
        static double Interp(Prof p, double pct)
        {
            int n = p.X.Length;
            int i0 = Math.Max(0, Math.Min(n - 1, (int)Math.Floor(pct * n)));
            if (pct < p.X[i0]) i0--;                                   // the bucket's first sample came after pct: the segment before it
            double x0, y0, m0, x1, y1, m1;
            if (i0 < 0) { x0 = p.X[n - 1] - 1; y0 = p.T[n - 1] - p.Lap; m0 = p.M[n - 1]; } else { x0 = p.X[i0]; y0 = p.T[i0]; m0 = p.M[i0]; }
            int j = i0 + 1;
            if (j >= n) { x1 = p.X[0] + 1; y1 = p.T[0] + p.Lap; m1 = p.M[0]; } else { x1 = p.X[j]; y1 = p.T[j]; m1 = p.M[j]; }
            double h = x1 - x0; if (h <= 0) return y0;
            double u = (pct - x0) / h, u2 = u * u, u3 = u2 * u;
            return (2 * u3 - 3 * u2 + 1) * y0 + (u3 - 2 * u2 + u) * h * m0 + (-2 * u3 + 3 * u2) * y1 + (u3 - u2) * h * m1;
        }

        // ---------------- the JSON (state builder's thread) ----------------
        sealed class Row
        {
            public int Idx, P, Cp, Cls, Down, Pos, CPos, Stop, GridP, GridCp; public SdkDriver D; public string Chip;
            public double Pct, Prog, Gap = double.NaN, Int = double.NaN, Last = -1, Best = -1; public bool In, Pit, InPit, Fast, GHeld, IHeld;
        }

        static string N3(double v) { return double.IsNaN(v) || double.IsInfinity(v) ? "null" : v.ToString("0.000", Inv); }
        static string T3(double v) { return v > 0 && !double.IsInfinity(v) ? v.ToString("0.000", Inv) : "null"; }
        static string Arr(double[] a, int k)
        {
            if (a == null) { StringBuilder z = new StringBuilder("["); for (int i = 0; i < k; i++) z.Append(i > 0 ? ",null" : "null"); return z.Append(']').ToString(); }
            StringBuilder sb = new StringBuilder("[");
            for (int i = 0; i < a.Length; i++) { if (i > 0) sb.Append(','); sb.Append(T3(a[i])); }
            return sb.Append(']').ToString();
        }

        // the race part's new keys, as ",\"board\":...,\"rel\":...,\"sectors\":...,\"fastest\":...,\"grid\":..,\"gained\":..,\"rejoin\":.."
        // (rejoin also comes back on its own for pit.rejoin). loss = pitloss.cs's seconds for this track, null = not measured.
        public static string Json(Frame f, SdkSession s, int me, double? loss, out string rejoin)
        {
            rejoin = "null";
            StringBuilder sb = new StringBuilder(6000);
            bool race = IsRace(f, s);
            RfLiveView fv = RaceField.LiveView;
            if (fv != null && fv.SessNum != (int)f.Num("SessionNum")) fv = null;
            bool hasLc = Sdk.Has(f, "CarIdxLapCompleted"), hasF2 = Sdk.Has(f, "CarIdxF2Time"), hasSurf = Sdk.Has(f, "CarIdxTrackSurface"), hasPct = Sdk.Has(f, "CarIdxLapDistPct");
            bool hasBest = Sdk.Has(f, "CarIdxBestLapTime");
            int sn = (int)f.Num("SessionNum");
            double t = f.Num("SessionTime");
            SdkSessionRow srow = s.For(sn);
            string phase = Phase(f, s, race, srow != null ? srow.Laps : s.Laps);
            bool done = phase == "finished", start = phase == "grid" || phase == "formation";

            // ---- every car ----
            List<Row> rows = new List<Row>(); Row mine = null;
            int nd = Math.Min(64, s.Drivers.Length);
            lock (gate)
            {
                bool sameSess = sn == sessNum && (s.Track ?? "") == (track ?? "");
                for (int i = 0; i < nd; i++)
                {
                    SdkDriver d = s.Drivers[i];
                    if (d == null || d.IsPaceCar || d.IsSpectator) continue;
                    Row r = new Row(); r.Idx = i; r.D = d; r.Cls = d.ClassId;
                    r.Pct = hasPct ? At(f, "CarIdxLapDistPct", i) : -1;          // NumAt says 0 for a channel the frame lacks: that is "not known", not the line
                    if (r.Pct >= 1) r.Pct -= Math.Floor(r.Pct);
                    int surf = hasSurf ? (int)At(f, "CarIdxTrackSurface", i) : (r.Pct >= 0 ? 3 : -1);
                    r.In = r.Pct >= 0 && surf != -1; r.Pit = At(f, "CarIdxOnPitRoad", i) != 0;
                    r.InPit = r.In && (r.Pit || surf == 1 || surf == 2);
                    r.Pos = (int)At(f, "CarIdxPosition", i); r.CPos = (int)At(f, "CarIdxClassPosition", i);
                    double rawLcD = hasLc ? At(f, "CarIdxLapCompleted", i) : At(f, "CarIdxLap", i) - 1;
                    int rawLc = (int)Math.Max(-1, Math.Floor(rawLcD));
                    Car c = sameSess ? cars[i] : null;
                    if (r.In)
                    {
                        if (c != null && c.LastLc != int.MinValue)
                        {
                            if (Math.Abs(t - c.ProgT) < 1e-6 && rawLc == c.LastLc && Math.Abs(r.Pct - c.LastPct) < 1e-6) r.Prog = c.SmoothProg;
                            else r.Prog = CalcProg(c, rawLc, r.Pct, t, c.Tow, false);
                        }
                        else r.Prog = rawLc + r.Pct;
                    }
                    else r.Prog = rawLc;
                    if (race)
                    {
                        int[] gq;
                        if (s.Grid.TryGetValue(i, out gq) && gq != null && gq.Length >= 2 && gq[0] > 0) { r.GridP = gq[0]; r.GridCp = gq[1] > 0 ? gq[1] : gq[0]; }
                        else if (srow != null && srow.Results.TryGetValue(i, out gq) && gq != null && gq.Length >= 2 && gq[0] > 0) { r.GridP = gq[0]; r.GridCp = gq[1] + 1; }
                    }
                    RfLive fl = fv != null && i < fv.Cars.Length ? fv.Cars[i] : null;
                    double sl = At(f, "CarIdxLastLapTime", i), sbst = At(f, "CarIdxBestLapTime", i);
                    r.Last = fl != null && fl.Last > 0 ? fl.Last : (sl > 1 ? sl : -1);
                    r.Best = fl != null && fl.Best > 0 ? fl.Best : (sbst > 1 ? sbst : -1);
                    // outside a race iRacing's positions follow ITS best lap (a lap it threw out, off track, is not one; no such lap = no
                    // lap): the order, the BEST column, GAP and INT all from that one best (card R5: P12 1:02.162 sat above P13's 59.488
                    // with INT -2.674). The field log's best only when the frame has no CarIdxBestLapTime at all.
                    if (!race && hasBest) r.Best = sbst > 1 ? sbst : -1;
                    r.Stop = race && c != null ? c.StopLap : 0;
                    if (!r.In) r.Chip = race && c != null && c.EverIn ? "DC" : null;
                    else if (c != null && c.Tow) r.Chip = "TOW";
                    else if (r.InPit) r.Chip = "PIT";
                    else if (surf == 0) r.Chip = "OFF";
                    else if (fl != null && fl.Out) r.Chip = "OUT";
                    rows.Add(r);
                    if (i == me) mine = r;
                }
            }

            // ---- order: classes, then class position (official grid on grid/formation; unwrapped distance order until a majority have posted positions) ----
            bool posted = false;
            if (!race)
            {
                foreach (Row r in rows) if (r.Pos > 0) { posted = true; break; }
            }
            else
            {
                int inW = 0, inWPos = 0, totPos = 0;
                foreach (Row r in rows)
                {
                    if (r.Pos > 0) totPos++;
                    if (r.In) { inW++; if (r.Pos > 0) inWPos++; }
                }
                posted = inW > 0 ? (inWPos * 2 > inW) : (totPos > 0 && totPos * 2 > rows.Count);
            }
            bool hasGrid = false;
            if (race && start) foreach (Row r in rows) if (r.GridP > 0) { hasGrid = true; break; }
            bool lockGrid = race && start && hasGrid;
            bool usePosted = posted && !lockGrid;
            Comparison<Row> inClass = delegate (Row a, Row b)
            {
                if (!race && (a.Best > 0) != (b.Best > 0)) return a.Best > 0 ? -1 : 1;      // outside a race: the cars with no lap last
                if (race && start)
                {
                    // During grid/formation: pit-lane starters sit behind gridded cars (never leapfrogging P1); during formation (or without a grid), non-gridded cars sit at the tail
                    int ta = (!a.In && (phase == "formation" || !lockGrid || a.GridP <= 0)) ? 2 : a.InPit ? 1 : 0;
                    int tb = (!b.In && (phase == "formation" || !lockGrid || b.GridP <= 0)) ? 2 : b.InPit ? 1 : 0;
                    if (ta != tb) return ta.CompareTo(tb);
                    if (lockGrid)
                    {
                        int ga = a.GridP > 0 ? a.GridP : 10000, gb = b.GridP > 0 ? b.GridP : 10000;
                        if (ga != gb) return ga.CompareTo(gb);
                    }
                }
                if (race || usePosted)
                {
                    if (usePosted) { int pa = a.Pos > 0 ? a.Pos : 10000, pb = b.Pos > 0 ? b.Pos : 10000; if (pa != pb) return pa.CompareTo(pb); }
                    if (race) { if (a.In != b.In) return a.In ? -1 : 1; int c0 = b.Prog.CompareTo(a.Prog); if (c0 != 0) return c0; }
                }
                double ba = a.Best > 0 ? a.Best : 1e9, bb = b.Best > 0 ? b.Best : 1e9;
                int q = ba.CompareTo(bb); return q != 0 ? q : a.Idx.CompareTo(b.Idx);
            };
            List<Row> all = new List<Row>(rows); all.Sort(inClass);
            // iRacing's position once a majority have posted (and not grid-locked); otherwise the sorted order numbers the field
            for (int i = 0; i < all.Count; i++) all[i].P = usePosted && all[i].Pos > 0 ? all[i].Pos : i + 1;
            // classes: the class whose leader is highest overall first (one class: just the one)
            List<int> order = new List<int>(); Dictionary<int, List<Row>> byCls = new Dictionary<int, List<Row>>();
            foreach (Row r in all) { List<Row> l; if (!byCls.TryGetValue(r.Cls, out l)) { l = new List<Row>(); byCls[r.Cls] = l; order.Add(r.Cls); } l.Add(r); }
            if (!usePosted) order.Sort(delegate (int a, int b) { int q = byCls[b][0].D.ClassRelSpeed.CompareTo(byCls[a][0].D.ClassRelSpeed); return q != 0 ? q : byCls[a][0].P.CompareTo(byCls[b][0].P); });

            // ---- gaps ----
            foreach (int cl in order)
            {
                List<Row> g = byCls[cl]; Row lead = g[0];
                double fastest = -1; foreach (Row r in g) if (r.Best > 0 && (fastest < 0 || r.Best < fastest)) fastest = r.Best;
                for (int i = 0; i < g.Count; i++)
                {
                    Row r = g[i]; r.Cp = usePosted && r.CPos > 0 ? r.CPos : i + 1; r.Fast = fastest > 0 && r.Best > 0 && Math.Abs(r.Best - fastest) < 1e-9;
                    if (race)
                    {
                        if (r != lead) r.Down = !start && lead.Prog >= 0 && r.Prog >= 0 ? Math.Max(0, (int)Math.Floor(lead.Prog - r.Prog)) : 0;
                        r.Gap = RaceGap(f, fv, hasF2, r, lead);
                    }
                    else r.Gap = r == lead ? (r.Best > 0 ? 0 : double.NaN) : (r.Best > 0 && lead.Best > 0 ? Math.Max(0, r.Best - lead.Best) : double.NaN);
                    if (i > 0)
                    {
                        Row a = g[i - 1];
                        if (a.Down == r.Down && !double.IsNaN(a.Gap) && !double.IsNaN(r.Gap)) r.Int = race ? r.Gap - a.Gap : Math.Max(0, r.Gap - a.Gap);
                    }
                    // W28-C (findings-pass-24 item 4): GAP and INT in a race come from timing points (F2Time, else the line crossings),
                    // so between two points they hold still while the relative's gap (Gap(), a live estimate between the cars' lap
                    // profiles) moves on: a figure unmoved for GapHeld seconds goes out as held ("gOld" / "iOld") and the page dims it
                    if (race && r != lead) lock (gate) r.GHeld = IsHeld(r.Idx, r.Gap, f.Num("SessionTime"));
                    if (race && i > 0 && !double.IsNaN(r.Int)) r.IHeld = r.GHeld || g[i - 1].GHeld;
                }
            }

            // ---- board ----
            sb.Append(",\"board\":[");
            bool first = true;
            foreach (int cl in order)
                foreach (Row r in byCls[cl])
                {
                    if (!first) sb.Append(','); first = false;
                    sb.Append("{\"idx\":").Append(r.Idx).Append(",\"p\":").Append(r.P).Append(",\"cp\":").Append(r.Cp)
                      .Append(",\"num\":").Append(Json_.S(r.D.Num)).Append(",\"name\":").Append(Json_.S(r.D.ShortName)).Append(",\"cls\":").Append(r.Cls)
                      .Append(",\"chip\":").Append(r.Chip == null ? "null" : Json_.S(r.Chip)).Append(",\"down\":").Append(r.Down)
                      .Append(",\"gap\":").Append(N3(r.Gap)).Append(",\"int\":").Append(N3(r.Int)).Append(",\"last\":").Append(T3(r.Last)).Append(",\"best\":").Append(T3(r.Best))
                      .Append(",\"fast\":").Append(r.Fast ? "true" : "false").Append(",\"me\":").Append(r.Idx == me ? "true" : "false");
                    if (r.GHeld && !double.IsNaN(r.Gap)) sb.Append(",\"gOld\":true");      // W28-C: only while held (the part stays small)
                    if (r.IHeld) sb.Append(",\"iOld\":true");
                    // after his flag: the car's grid place (in its class in multiclass), so the page can show the places won in place of INT
                    int[] gq; if (done && s.Grid.TryGetValue(r.Idx, out gq)) { int gv = s.Multiclass ? gq[1] : gq[0]; if (gv > 0) sb.Append(",\"g\":").Append(gv); }
                    if (r.Stop > 0) sb.Append(",\"stop\":").Append(r.Stop);          // R7 N11: only cars that stopped (the part stays small)
                    // R8 (findings-pass-3 item 11): on the grid and in the parade the car's qualifying time (sdkreader.cs Qual), for QUAL
                    double qt; if (start && s.Qual.TryGetValue(r.Idx, out qt) && qt > 0) sb.Append(",\"q\":").Append(T3(qt));
                    sb.Append('}');
                }
            sb.Append(']');

            // ---- relative ----
            sb.Append(",\"rel\":");
            if (mine == null || !mine.In) sb.Append("[]");
            else lock (gate) Relative(sb, f, s, rows, mine, race, start);

            // ---- R7 N7: his last five lap times, oldest first (a new value of his last lap time is a new lap) ----
            sb.Append(",\"recent\":[");
            double[] recentSnap;
            lock (gate)
            {
                if (mine != null && mine.Last > 0 && Math.Abs(mine.Last - recentLast) > 0.0005)
                {
                    recent.Add(mine.Last); recentLast = mine.Last;
                    while (recent.Count > RecentKeep) recent.RemoveAt(0);
                }
                recentSnap = recent.ToArray();
                for (int i = 0; i < recentSnap.Length; i++) { if (i > 0) sb.Append(','); sb.Append(T3(recentSnap[i])); }
            }
            sb.Append(']');

            // ---- sectors (his) ----
            sb.Append(",\"sectors\":");
            lock (gate)
            {
                Car mc = me >= 0 && me < cars.Length ? cars[me] : null;
                int K = starts.Length;
                if (K < 2) sb.Append("null");
                else
                {
                    double[] cf; if (mine == null || !classFast.TryGetValue(mine.Cls, out cf)) cf = null;
                    sb.Append("{\"starts\":[");
                    for (int k = 0; k < K; k++) { if (k > 0) sb.Append(','); sb.Append(starts[k].ToString("0.######", Inv)); }
                    sb.Append("],\"cur\":").Append(Arr(mc == null ? null : mc.Cur, K)).Append(",\"last\":").Append(Arr(mc == null ? null : mc.Last, K))
                      .Append(",\"best\":").Append(Arr(mc == null ? null : mc.Best, K)).Append(",\"prev\":").Append(Arr(mc == null ? null : mc.Prev, K))
                      .Append(",\"fast\":").Append(Arr(cf, K)).Append('}');
                }
            }

            // ---- fastest of his class, grid, places gained, rejoin ----
            Row fr = null;
            if (mine != null) foreach (Row r in byCls[mine.Cls]) if (r.Best > 0 && (fr == null || r.Best < fr.Best)) fr = r;
            sb.Append(",\"fastest\":").Append(fr == null ? "null" : "{\"idx\":" + fr.Idx + ",\"t\":" + T3(fr.Best) + "}");
            int[] gp; int grid = 0;
            if (race && mine != null && s.Grid.TryGetValue(me, out gp)) grid = s.Multiclass ? gp[1] : gp[0];
            // W46-A: no qualifying row for him (a late joiner): the parade order the field log fixed at the green
            if (race && mine != null && grid <= 0 && fv != null && fv.Green) grid = s.Multiclass && fv.ParadeCPos > 0 ? fv.ParadeCPos : fv.ParadePos;
            sb.Append(",\"grid\":").Append(grid > 0 ? grid.ToString(Inv) : "null");
            sb.Append(",\"gained\":").Append(grid > 0 && usePosted ? (grid - (s.Multiclass ? mine.Cp : mine.P)).ToString(Inv) : "null");
            string rejoinInfoJson = "null";
            if (race && mine != null && loss.HasValue && loss.Value > 0 && !double.IsNaN(mine.Gap))
            {
                List<Row> myCls = byCls[mine.Cls];
                int rj = mine.Cp;
                foreach (Row r in myCls)
                    if (r.Cp > mine.Cp && r.Down == mine.Down && !double.IsNaN(r.Gap) && r.Gap - mine.Gap <= loss.Value) rj++;
                rejoin = rj.ToString(Inv);

                // Wave 7: Live F1 Pit-Rejoin Ghost (exact rejoin track position, nearest traffic, undercut pace delta)
                List<double> classLaps = new List<double>();
                foreach (Row r in myCls) if (!r.Pit && r.Last > 15.0 && r.Last < 600.0) classLaps.Add(r.Last);
                double estLap = 0;
                if (classLaps.Count >= 3) { classLaps.Sort(); estLap = classLaps[classLaps.Count / 2]; }
                else if (mine.Best > 15.0 && mine.Best < 600.0) estLap = mine.Best;
                else if (fr != null && fr.Best > 15.0 && fr.Best < 600.0) estLap = fr.Best;
                else if (s.EstLap > 15.0 && s.EstLap < 600.0) estLap = s.EstLap;
                else if (mine.D.ClassEstLap > 15.0 && mine.D.ClassEstLap < 600.0) estLap = mine.D.ClassEstLap;
                else estLap = FallbackLap;
                if (estLap < 15.0) estLap = 15.0; else if (estLap > 600.0) estLap = 600.0;

                double basePct = mine.Pct >= 0 ? mine.Pct : 0.0;
                double rPct = (basePct - loss.Value / estLap) % 1.0;
                if (rPct < 0) rPct += 1.0;

                Row aheadRow = null, behindRow = null;
                double aheadGap = double.PositiveInfinity, behindGap = double.PositiveInfinity;
                if (mine.Pct >= 0)
                {
                    foreach (Row r in myCls)
                    {
                        if (r == mine || !r.In || r.Pit || r.Pct < 0) continue;
                        double diff = r.Pct - rPct;
                        if (diff > 0.5) diff -= 1.0; else if (diff <= -0.5) diff += 1.0;
                        if (diff >= 0)
                        {
                            double g = diff * estLap;
                            if (g < aheadGap) { aheadGap = g; aheadRow = r; }
                        }
                        else
                        {
                            double g = (-diff) * estLap;
                            if (g < behindGap) { behindGap = g; behindRow = r; }
                        }
                    }
                }
                double ag = aheadRow != null ? aheadGap : 999.0;
                double bg = behindRow != null ? behindGap : 999.0;
                string rjStatus = (ag >= 2.5 && bg >= 2.0) ? "clear" : (ag >= 1.0 && bg >= 1.0) ? "tight" : "traffic";

                // Undercut / overcut pace delta: player's rolling 3-lap clean avg (or last lap) minus car directly ahead in class's last lap
                double undercut = double.NaN;
                int myIdxInCls = myCls.IndexOf(mine);
                Row dirAhead = myIdxInCls > 0 ? myCls[myIdxInCls - 1] : null;
                double myPace = -1;
                double cleanMax = estLap * 1.15, cleanMin = estLap * 0.75;
                double pSum = 0; int pCnt = 0;
                for (int k = recentSnap.Length - 1; k >= 0 && pCnt < 3; k--)
                {
                    double lt = recentSnap[k];
                    if (lt >= cleanMin && lt <= cleanMax) { pSum += lt; pCnt++; }
                }
                if (pCnt > 0) myPace = pSum / pCnt;
                else if (mine.Last > 10.0 && mine.Last < 600.0) myPace = mine.Last;
                if (myPace > 10.0 && dirAhead != null && dirAhead.Last > 10.0 && dirAhead.Last < 600.0)
                {
                    double u = myPace - dirAhead.Last;
                    if (Math.Abs(u) < 30.0) undercut = u;
                }

                double minGap = double.NaN;
                if (aheadRow != null && behindRow != null) minGap = Math.Min(aheadGap, behindGap);
                else if (aheadRow != null) minGap = aheadGap;
                else if (behindRow != null) minGap = behindGap;

                StringBuilder rsb = new StringBuilder(192);
                rsb.Append("{\"pos\":").Append(rj)
                   .Append(",\"pct\":").Append(rPct.ToString("0.000", Inv))
                   .Append(",\"status\":").Append(Json_.S(rjStatus))
                   .Append(",\"minGap\":").Append(double.IsNaN(minGap) ? "null" : minGap.ToString("0.0", Inv))
                   .Append(",\"ahead\":").Append(aheadRow == null ? "null" : Json_.S(aheadRow.D.ShortName))
                   .Append(",\"aheadGap\":").Append(aheadRow == null ? "null" : aheadGap.ToString("0.0", Inv))
                   .Append(",\"behind\":").Append(behindRow == null ? "null" : Json_.S(behindRow.D.ShortName))
                   .Append(",\"behindGap\":").Append(behindRow == null ? "null" : behindGap.ToString("0.0", Inv))
                   .Append(",\"undercut\":").Append(double.IsNaN(undercut) ? "null" : undercut.ToString("0.00", Inv))
                   .Append('}');
                rejoinInfoJson = rsb.ToString();
            }
            sb.Append(",\"rejoin\":").Append(rejoin);
            sb.Append(",\"rejoinInfo\":").Append(rejoinInfoJson);
            string penFrom; string pen = Penalty(f, me, out penFrom);
            sb.Append(",\"phase\":").Append(phase == null ? "null" : Json_.S(phase)).Append(",\"pen\":").Append(pen == null ? "null" : Json_.S(pen))
              .Append(",\"penFrom\":").Append(Json_.S(penFrom));
            // R9 + edge cases: tow countdown works in Practice & Quali too (not just Race)
            double tow = Sdk.Has(f, "PlayerCarTowTime") ? f.Num("PlayerCarTowTime") : 0;
            if (!done && tow > 0) sb.Append(",\"towS\":").Append(tow.ToString("0.0", Inv));
            if (Sdk.Has(f, "PitsOpen")) sb.Append(",\"pitsOpen\":").Append(f.Num("PitsOpen") != 0 ? "true" : "false");
            if (Sdk.Has(f, "CarIdxPaceFlags") && me >= 0 && me < 64)
            {
                int pf = (int)Sdk.NumAt(f, "CarIdxPaceFlags", me);
                string pfs = (pf & 0x04) != 0 ? "free" : (pf & 0x02) != 0 ? "wave" : (pf & 0x01) != 0 ? "eol" : null;
                if (pfs != null) sb.Append(",\"paceFlag\":").Append(Json_.S(pfs));
            }
            if (Sdk.Has(f, "TrackWetness") || Sdk.Has(f, "Precipitation") || Sdk.Has(f, "TrackTempCrew") || Sdk.Has(f, "AirTemp"))
            {
                int wet = Sdk.Has(f, "TrackWetness") ? (int)f.Num("TrackWetness") : 0;
                int rain = Sdk.Has(f, "Precipitation") ? (int)Math.Round(f.Num("Precipitation") * 100.0) : 0;
                bool dw = Sdk.Has(f, "WeatherDeclaredWet") && f.Num("WeatherDeclaredWet") != 0;
                bool hasTrackC = Sdk.Has(f, "TrackTempCrew") || Sdk.Has(f, "TrackTemp");
                double trackC = Sdk.Has(f, "TrackTempCrew") ? f.Num("TrackTempCrew") : f.Num("TrackTemp");
                bool hasAirC = Sdk.Has(f, "AirTemp");
                double airC = hasAirC ? f.Num("AirTemp") : 0;
                sb.Append(",\"weather\":{\"wet\":").Append(wet).Append(",\"rain\":").Append(rain)
                  .Append(",\"declaredWet\":").Append(dw ? "true" : "false")
                  .Append(",\"trackC\":").Append(hasTrackC ? trackC.ToString("0.0", Inv) : "null")
                  .Append(",\"airC\":").Append(hasAirC ? airC.ToString("0.0", Inv) : "null").Append('}');
            }
            int outLap = race && !done && mine != null ? OutLap(mine, pen) : 0;
            if (outLap > 0) sb.Append(",\"out\":").Append(outLap);
            // W28-C (findings-pass-24 item 7): outside races, on a flying lap: is it still a lap iRacing will count (no off track since the line)
            if (!race && mine != null && mine.In && !mine.Pit && hasSurf)
                lock (gate) { Car mc = cars[mine.Idx]; if (mc != null && mc.Fly) sb.Append(",\"lapOk\":").Append(mc.Cut ? "false" : "true"); }
            return sb.ToString();
        }

        // W28-C (findings-pass-24 item 8): on pit road his speed against the limit and the time since he drove onto it, for the race part's
        // pit object: ,"kmh":71.8,"limit":72.42,"t":12.4 (nothing off pit road). km/h whatever his units: iRacing's session text gives the
        // limit in kph. limit null when the session text has none; t null until irdash has seen him drive on.
        public static string PitJson(Frame f, SdkSession s, int me)
        {
            if (f == null || s == null || f.Num("OnPitRoad") == 0 || me < 0 || me >= 64) return "";
            StringBuilder sb = new StringBuilder(",\"kmh\":");
            sb.Append(Sdk.Has(f, "Speed") ? Math.Max(0, f.Num("Speed") * 3.6).ToString("0.0", Inv) : "null");
            sb.Append(",\"limit\":").Append(s.PitLimitKmh > 0 ? s.PitLimitKmh.ToString("0.00", Inv) : "null");
            double t = f.Num("SessionTime"), inT;
            lock (gate) { Car c = cars[me]; inT = c != null && c.PPit && c.PitIn >= 0 && t >= c.PitIn ? t - c.PitIn : -1; }
            sb.Append(",\"t\":").Append(inT >= 0 ? inT.ToString("0.0", Inv) : "null");
            return sb.ToString();
        }

        // W30-C part 1 (findings-pass-26, the pit keys): /deck/summary's "pit" part, what he has asked his crew for, so TIRES and FAST REPAIR
        // can show on or off: {"tires":b,"fr":b,"fuel":b,"onRoad":b} from PitSvFlags (iRacing's irsdk_PitSvFlags: 0x01 LF, 0x02 RF,
        // 0x04 LR, 0x08 RR tire change, 0x10 fuel fill, 0x20 windshield tearoff, 0x40 fast repair) and OnPitRoad. "null" out of the car
        // (the race part's rule: a connected frame while he drives, not a replay). A frame without PitSvFlags reads as nothing asked.
        public const int PitTires = 0x0F, PitFuel = 0x10, PitFastRepair = 0x40;
        public static string DeckPit(Frame f, bool driving)
        {
            if (f == null || !f.Connected || !driving || f.Num("IsReplayPlaying") != 0) return "null";
            long sv = Sdk.Has(f, "PitSvFlags") ? (long)f.Num("PitSvFlags") : 0;
            // W39-A: lit only when all four are asked, because the TIRES key turns them off only then (else it asks for all four):
            // a lit key must mean "a press switches it off"
            return "{\"tires\":" + ((sv & PitTires) == PitTires ? "true" : "false") + ",\"fr\":" + ((sv & PitFastRepair) != 0 ? "true" : "false")
                + ",\"fuel\":" + ((sv & PitFuel) != 0 ? "true" : "false") + ",\"onRoad\":" + (f.Num("OnPitRoad") != 0 ? "true" : "false") + "}";
        }

        // R9: he is out of the race when his car has left the world after being in it (a retirement: the board's DC for him) or iRacing
        // disqualified him; the lap he was on when it happened (his last lap in the world), 0 = still racing
        static int OutLap(Row mine, string pen)
        {
            lock (gate)
            {
                Car c = mine.Idx >= 0 && mine.Idx < cars.Length ? cars[mine.Idx] : null;
                if (c == null || !c.EverIn) return 0;
                if (mine.In && pen != "dq") return 0;
                return c.LapIn > 0 ? c.LapIn : 0;
            }
        }

        // ---------------- card R6: the race's phase and his penalty flags ----------------
        // iRacing's SessionState: 1 get in car, 2 warm-up (the grid), 3 parade laps, 4 racing, 5 chequered (the leader is done), 6 cool-down.
        static readonly object phGate = new object();
        static int phSess = int.MinValue, chkLc = -1; static string phTrack = ""; static bool finalHeld;
        public static void PhaseReset() { lock (phGate) { phSess = int.MinValue; phTrack = ""; chkLc = -1; finalHeld = false; } }
        public static string Phase(Frame f, SdkSession s, bool race, int laps)
        {
            if (!race || f == null || s == null || !Sdk.Has(f, "SessionState")) return null;
            int st = (int)f.Num("SessionState"), sn = (int)f.Num("SessionNum"), lc = (int)f.Num("LapCompleted"), lap = (int)f.Num("Lap");
            uint raw = unchecked((uint)(long)f.Num("SessionFlags"));
            lock (phGate)
            {
                if (sn != phSess || (s.Track ?? "") != phTrack) { phSess = sn; phTrack = s.Track ?? ""; chkLc = -1; finalHeld = false; }
                if (st <= 0) return null;
                if (st <= 3) { chkLc = -1; finalHeld = false; return st == 3 ? "formation" : "grid"; }
                if (st == 4)
                {
                    // the white flag (0x2), or his own last lap of a lap race; held until he takes the flag (a white flag of 2 s is not enough)
                    if ((raw & 0x2) != 0 || (laps > 0 && lap >= laps)) finalHeld = true;
                    return finalHeld ? "final" : "green";
                }
                // the leader has the flag: Peter is done at his next line crossing (or once his laps are the race's, or in the cool-down)
                if (chkLc < 0) chkLc = lc;
                if (st >= 6 || lc > chkLc || (laps > 0 && lc >= laps)) return "finished";
                return "final";
            }
        }
        // his black flag, meatball, slowdown or disqualification: CarIdxSessionFlags for his car when the sim sends it (with his own SessionFlags, so a
        // flag either one carries counts), else SessionFlags alone. iRacing's bits: black 0x10000, disqualify 0x20000, furled/slowdown 0x80000, repair 0x100000, dq-black 0x200000.
        public static string Penalty(Frame f, int me, out string from)
        {
            bool car = Sdk.Has(f, "CarIdxSessionFlags") && me >= 0 && me < 64;
            from = car ? "car" : "session";
            uint all = Sdk.Has(f, "SessionFlags") ? unchecked((uint)(long)f.Num("SessionFlags")) : 0;
            if (car) all |= unchecked((uint)(long)Sdk.NumAt(f, "CarIdxSessionFlags", me));
            return (all & 0x220000) != 0 ? "dq" : (all & 0x10000) != 0 ? "black" : (all & 0x100000) != 0 ? "repair" : (all & 0x80000) != 0 ? "slowdown" : null;
        }

        // gap to the class leader in a race: iRacing's F2Time (behind the overall leader at the last timing point) when it has one,
        // else the field log's line crossings of the car's last lap (field.cs, to 3 ms in tests/race-field-test.ps1)
        static double RaceGap(Frame f, RfLiveView fv, bool hasF2, Row r, Row lead)
        {
            if (r == lead) return lead.Prog >= 0 || lead.Pos > 0 ? 0 : double.NaN;
            if (hasF2 && r.Pos > 0 && lead.Pos > 0)
            {
                double fr = At(f, "CarIdxF2Time", r.Idx), fl = lead.Pos == 1 ? 0 : At(f, "CarIdxF2Time", lead.Idx);
                if (fr > 0 && fl >= 0 && fr - fl >= 0) return fr - fl;
            }
            if (fv == null) return double.NaN;
            RfLive a = r.Idx < fv.Cars.Length ? fv.Cars[r.Idx] : null, b = lead.Idx < fv.Cars.Length ? fv.Cars[lead.Idx] : null;
            if (a == null || b == null || a.Line == null || b.Line == null) return double.NaN;
            int n = a.Done; if (n < 1 || n >= a.Line.Length || n >= b.Line.Length) return double.NaN;
            double g = a.Line[n] - b.Line[n];
            return double.IsNaN(g) || g < 0 ? double.NaN : g;
        }

        static void Relative(StringBuilder sb, Frame f, SdkSession s, List<Row> rows, Row mine, bool race, bool start)
        {
            List<KeyValuePair<double, Row>> near = new List<KeyValuePair<double, Row>>();
            foreach (Row r in rows)
            {
                if (!r.In && r != mine) continue;
                double rel = r.Pct - mine.Pct; if (rel > 0.5) rel -= 1; else if (rel <= -0.5) rel += 1;
                near.Add(new KeyValuePair<double, Row>(r == mine ? 0 : rel, r));
            }
            near.Sort(delegate (KeyValuePair<double, Row> a, KeyValuePair<double, Row> b) { int q = b.Key.CompareTo(a.Key); return q != 0 ? q : (a.Value == mine ? -1 : b.Value == mine ? 1 : a.Value.Idx.CompareTo(b.Value.Idx)); });
            int at = near.FindIndex(delegate (KeyValuePair<double, Row> kv) { return kv.Value == mine; });
            int from = Math.Max(0, at - 3), to = Math.Min(near.Count - 1, at + 3);
            double myLap = At(f, "CarIdxLap", mine.Idx) + mine.Pct;
            double[] gaps = new double[to - from + 1];
            for (int k = from; k <= to; k++) gaps[k - from] = near[k].Value == mine ? 0 : Gap(f, s, near[k].Value, mine, near[k].Key);
            // R7 N1: at each of his line crossings (his laps completed going up), the size of the gap to every car in the window
            int myLc = Sdk.Has(f, "CarIdxLapCompleted") ? (int)At(f, "CarIdxLapCompleted", mine.Idx) : (int)f.Num("LapCompleted");
            if (race && myLc >= 1 && myLc != histLc)
            {
                for (int k = from; k <= to; k++)
                {
                    Row r = near[k].Value; double g = gaps[k - from];
                    if (r == mine || double.IsNaN(g) || r.Pit || mine.Pit) { gapHist.Remove(r.Idx); continue; }
                    List<double[]> h; if (!gapHist.TryGetValue(r.Idx, out h)) { h = new List<double[]>(); gapHist[r.Idx] = h; }
                    // a hole (not next to him at the last crossing) or a pass (the side changed): the trend starts again
                    if (h.Count > 0 && ((int)h[h.Count - 1][0] != myLc - 1 || Math.Sign(h[h.Count - 1][2]) != Math.Sign(g))) h.Clear();
                    h.Add(new[] { myLc, Math.Abs(g), g });
                    while (h.Count > HistKeep) h.RemoveAt(0);
                }
                histLc = myLc;
            }
            sb.Append('[');
            for (int k = from; k <= to; k++)
            {
                Row r = near[k].Value;
                int lap = 0;
                if (race && !start && r != mine)
                {
                    double diff = r.Prog >= 0 && mine.Prog >= 0 && At(f, "CarIdxLap", r.Idx) >= 1 && At(f, "CarIdxLap", mine.Idx) >= 1
                        ? (r.Prog - mine.Prog)
                        : (At(f, "CarIdxLap", r.Idx) + r.Pct - myLap);
                    double d = Math.Round(diff, MidpointRounding.AwayFromZero);
                    lap = d > 0 ? 1 : d < 0 ? -1 : 0;
                }
                double gap = gaps[k - from];
                if (k > from) sb.Append(',');
                sb.Append("{\"idx\":").Append(r.Idx).Append(",\"p\":").Append(r.P).Append(",\"num\":").Append(Json_.S(r.D.Num)).Append(",\"name\":").Append(Json_.S(r.D.ShortName))
                  .Append(",\"cls\":").Append(r.Cls).Append(",\"chip\":").Append(r.Chip == null ? "null" : Json_.S(r.Chip)).Append(",\"lap\":").Append(lap)
                  .Append(",\"gap\":").Append(N3(gap)).Append(",\"last\":").Append(T3(r.Last)).Append(",\"me\":").Append(r == mine ? "true" : "false");
                // R7 N1: the cars right ahead and right behind: the gap's change a lap and the laps until it closes
                List<double[]> th;
                if (race && (k == at - 1 || k == at + 1) && gapHist.TryGetValue(r.Idx, out th) && th.Count >= 2 && (int)th[th.Count - 1][0] == histLc && !double.IsNaN(gap))
                {
                    double[] a = th[0], b = th[th.Count - 1];
                    double trend = (b[1] - a[1]) / (b[0] - a[0]);
                    int laps = trend < -0.005 ? (int)Math.Ceiling(Math.Abs(gap) / -trend - 1e-9) : 0;
                    sb.Append(",\"trend\":").Append(trend.ToString("0.000", Inv)).Append(",\"catch\":").Append(laps >= 1 && laps <= 99 ? laps.ToString(Inv) : "null");
                }
                sb.Append('}');
            }
            sb.Append(']');
        }
        // tests: the gap history of one car (his laps completed, the gap's size) as the trend reads it
        public static double[][] GapHistory(int idx) { lock (gate) { List<double[]> h; return gapHist.TryGetValue(idx, out h) ? h.ToArray() : new double[0][]; } }

        // the live gap between car o and Peter, negative = o ahead (irdashies 1.2.2 / 1.2.3; their sign is the other way round)
        static double Gap(Frame f, SdkSession s, Row o, Row me, double rel)
        {
            bool oAhead = rel > 0;
            Row ahead = oAhead ? o : me, behind = oAhead ? me : o;
            Car cb = cars[behind.Idx];
            Prof p = cb != null ? cb.Ref : null;
            if (p == null) classRef.TryGetValue(behind.Cls, out p);
            double d;
            if (p != null && !o.Pit && !me.Pit && p.M != null)
            {
                d = Interp(p, o.Pct) - Interp(p, me.Pct);
                double diff = o.Pct - me.Pct;
                if (diff <= -0.5) d += p.Lap; else if (diff >= 0.5) d -= p.Lap;
            }
            else
            {
                double ea = At(f, "CarIdxEstTime", ahead.Idx), eb = At(f, "CarIdxEstTime", behind.Idx);
                if (double.IsNaN(ea) || double.IsNaN(eb)) return double.NaN;
                double la = ahead.D.ClassEstLap > 0 ? ahead.D.ClassEstLap : FallbackLap, lb = behind.D.ClassEstLap > 0 ? behind.D.ClassEstLap : FallbackLap;
                double sa = ea * (lb / la);
                if (oAhead) { d = sa - eb; if (d < -lb / 2) d += lb; }
                else { d = eb - sa; if (d > lb / 2) d -= lb; }
            }
            return -d;
        }
    }
}
