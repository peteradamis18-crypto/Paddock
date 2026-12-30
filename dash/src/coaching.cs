// Phase 5 Driving Physics & Traction Control Coach (dash\src\coaching.cs):
// Analyzes 60 Hz iRacing .ibt telemetry to compute real, session-locked, discipline-aware driving-physics metrics:
//   - Discipline classification from WeekendInfo.TrackType ("road" | "oval" | "dirt_oval")
//   - Trail-Braking % (road only: post-peak releasing samples under lateral load)
//   - Coasting % (clean green-flag running > 15 m/s with both pedals released)
//   - ABS Engagement % (gated on hasAbsSystem so Street Stock / Formula never render fake 0.0%)
//   - Exit Oversteer Catch Detector (4-condition physics gate: rear slip >= 5.5 deg, counter-steer opposing yaw, >= 2.5 rad/s snap, on throttle)
//   - Pro Derivatives: gripUtilPct, peakG, rfPressGainPsi, rfSurfaceTempF, paceSigmaSec, falloffPer10LapsSec
//   - Zero-slop discipline-aware motorsport observations (empty when clean)
// Exposes Coaching.JsonForSession(idOrFile) & Coaching.LatestJson() (cached per file + mtime).
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace IRDash
{
    sealed class PhysicsReport
    {
        public bool Available;
        public string File = "", Track = "", Car = "", TrackType = "", Discipline = "road";
        public int Samples, BrakingSamples, ExitCatches, CleanLaps;
        public double DrivingSec;
        public bool HasTrailBrake;
        public double TrailBrakePct;   // road only: % of braking samples in post-peak release under lateral load
        public double CoastPct;        // % of clean moving samples with throttle < 0.05 & brake < 0.03
        public bool HasAbsSystem;      // true ONLY when HasAbsDial || absOn > 0
        public double AbsActivePct;    // % of braking samples with BrakeABSactive > 0.5
        public double FullThrottlePct; // % of moving samples at >= 95% throttle
        public bool HasGripUtil;
        public double GripUtilPct;     // mean corner combined G / P95 combined G * 100
        public double PeakG;           // P95 combined G
        public bool HasRfPressGain;
        public double RfPressGainPsi;  // (RFpressure_end - RFpressure_start) * 0.1450377
        public bool HasRfSurfaceTemp;
        public double RfSurfaceTempF;  // end/mean RFtempM * 9/5 + 32
        public bool HasPaceSigma;
        public double PaceSigmaSec;    // std dev of clean green-flag lap times (>= 3 clean laps)
        public bool HasFalloff;
        public double FalloffPer10LapsSec; // linear regression slope of clean lap times * 10 laps
        public bool HasTc1, HasTc2, HasAbsDial, HasBrakeBias;
        public double Tc1, Tc2, AbsDial, BrakeBias;
        public string Headline = "";
        public string TcAdvice = "";
        public string BrakeAdvice = "";
        public string CoastAdvice = "";
    }

    static class Coaching
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        const double Gs = 9.80665;
        const double KpaToPsi = 0.1450377;

        sealed class CacheEntry
        {
            public long Ticks;
            public string Json;
        }
        static readonly Dictionary<string, CacheEntry> cache = new Dictionary<string, CacheEntry>(StringComparer.OrdinalIgnoreCase);

        public static string TelemetryDirOverride;

        public static string ClassifyDiscipline(string trackType, string trackName)
        {
            string tt = (trackType ?? "").Trim().ToLowerInvariant();
            if (tt.Length > 0)
            {
                if (tt.Contains("dirt") && tt.Contains("oval")) return "dirt_oval";
                if (tt.Contains("oval") || tt.Contains("speedway")) return "oval";
                if (tt.Contains("road") || tt.Contains("rally")) return "road";
            }
            string tn = (trackName ?? "").Trim().ToLowerInvariant();
            if (tn.Contains("dirt") && tn.Contains("oval")) return "dirt_oval";
            if (tn.Contains("oval") || tn.Contains("speedway") && !tn.Contains("road")) return "oval";
            return "road";
        }

        // Backwards-compatible 11-argument test seam
        public static PhysicsReport AnalyzeArrays(
            double[] speed, double[] throttle, double[] brake, double[] steer,
            double[] absActive, double[] onTrack,
            double[] tc1, double[] tc2, double[] absDial, double[] brakeBias,
            int tickRate)
        {
            return AnalyzeTelemetry(
                speed, throttle, brake, steer, absActive, onTrack,
                tc1, tc2, absDial, brakeBias,
                null, null, null, null, null, null, null,
                null, null, null, null, null, null, null, null,
                null, null, "road", tickRate);
        }

        public static PhysicsReport AnalyzeTelemetry(
            double[] speed, double[] throttle, double[] brake, double[] steer,
            double[] absActive, double[] onTrack,
            double[] tc1, double[] tc2, double[] absDial, double[] brakeBias,
            double[] yawRate, double[] latAccel, double[] longAccel, double[] vx, double[] vy,
            double[] onPitRoad, double[] sessionFlags,
            double[] lfTempM, double[] rfTempM, double[] lrTempM, double[] rrTempM,
            double[] lfPress, double[] rfPress, double[] lrPress, double[] rrPress,
            double[] lapLastTime, double[] lapNum,
            string discipline, int tickRate)
        {
            PhysicsReport r = new PhysicsReport();
            r.Discipline = string.IsNullOrEmpty(discipline) ? "road" : discipline;
            bool isOval = (r.Discipline == "oval" || r.Discipline == "dirt_oval");
            if (speed == null || throttle == null || brake == null || steer == null) return r;
            int n = Math.Min(Math.Min(speed.Length, throttle.Length), Math.Min(brake.Length, steer.Length));
            if (n < 60) return r;
            if (tickRate <= 0 || tickRate > 1000) tickRate = 60;

            bool hasPhysics = yawRate != null && vx != null && vy != null &&
                              yawRate.Length >= n && vx.Length >= n && vy.Length >= n;
            bool hasLat = latAccel != null && latAccel.Length >= n;
            bool hasLon = longAccel != null && longAccel.Length >= n;

            // Identify pit / caution laps so clean lap time stats exclude out/in/caution laps
            HashSet<int> dirtyLaps = new HashSet<int>();
            if (lapNum != null && lapNum.Length >= n)
            {
                for (int i = 0; i < n; i++)
                {
                    int ln = (int)Math.Round(lapNum[i]);
                    bool pit = onPitRoad != null && i < onPitRoad.Length && onPitRoad[i] > 0.5;
                    bool caut = sessionFlags != null && i < sessionFlags.Length && ((((uint)(long)sessionFlags[i]) & 0xC000u) != 0);
                    if (pit || caut) dirtyLaps.Add(ln);
                }
            }

            int moving = 0, coast = 0, braking = 0, trail = 0, absOn = 0, fullThr = 0;
            int catches = 0, catchCooldown = 0;
            double tc1Last = 0, tc2Last = 0, absLast = 0, bbLast = 0;
            bool hasTc1 = false, hasTc2 = false, hasAbs = false, hasBb = false;

            // Braking peak tracking for post-peak release trail-braking
            double brkEventPeak = 0;
            bool inBrkEvent = false;

            // Friction circle combined G (active cornering/braking samples)
            List<double> combGs = new List<double>();
            double cornerGSum = 0;
            int cornerGCnt = 0;

            // RF pressure build & RF surface temp
            List<double> rfPressValid = new List<double>();
            List<double> rfTempValid = new List<double>();

            int back = Math.Max(1, tickRate / 10);
            double dtBack = (double)back / tickRate;

            for (int i = 0; i < n; i++)
            {
                if (onTrack != null && i < onTrack.Length && onTrack[i] < 0.5) { inBrkEvent = false; brkEventPeak = 0; continue; }
                if (onPitRoad != null && i < onPitRoad.Length && onPitRoad[i] > 0.5) { inBrkEvent = false; brkEventPeak = 0; continue; }
                if (sessionFlags != null && i < sessionFlags.Length && ((((uint)(long)sessionFlags[i]) & 0xC000u) != 0)) { inBrkEvent = false; brkEventPeak = 0; continue; }

                double v = speed[i];
                if (v < 15.0) { inBrkEvent = false; brkEventPeak = 0; continue; } // exclude slow out/in/stopped samples

                moving++;
                double th = throttle[i], br = brake[i], st = steer[i];
                double prevBr = i > 0 ? brake[i - 1] : br;
                double latG = hasLat ? (latAccel[i] / Gs) : 0.0;
                double lonG = hasLon ? (longAccel[i] / Gs) : 0.0;

                if (th >= 0.95) fullThr++;
                if (th < 0.05 && br < 0.03) coast++;

                if (br >= 0.08)
                {
                    if (!inBrkEvent) { inBrkEvent = true; brkEventPeak = br; }
                    else if (br > brkEventPeak) brkEventPeak = br;
                    braking++;
                    if (absActive != null && i < absActive.Length && absActive[i] > 0.5) absOn++;
                }
                else
                {
                    inBrkEvent = false;
                    brkEventPeak = 0;
                }

                // Trail-Brake % (Road only): post-peak releasing samples under lateral load
                if (!isOval && br >= 0.05 && br <= 0.85 && (br - prevBr) <= 0.005 && th < 0.15)
                {
                    bool postPeak = !inBrkEvent || br < brkEventPeak - 0.005 || (br - prevBr) < -0.0005;
                    bool turning = hasLat ? (Math.Abs(latG) >= 0.35) : (Math.Abs(st) >= 0.20);
                    if (postPeak && turning) trail++;
                }

                // Combined G for friction-circle grip utilization
                if (hasLat && hasLon)
                {
                    double cg = Math.Sqrt(latG * latG + lonG * lonG);
                    if (!double.IsNaN(cg) && cg < 8.0)
                    {
                        if (cg >= 0.25) combGs.Add(cg);
                        if (Math.Abs(latG) >= 0.35 || br >= 0.10) { cornerGSum += cg; cornerGCnt++; }
                    }
                }

                // Exit oversteer catch detector (4-condition physics gate when full channels present)
                if (catchCooldown > 0) catchCooldown--;
                if (catchCooldown == 0 && i >= back)
                {
                    double prev = steer[i - back];
                    double dSt = st - prev;
                    double absDSt = Math.Abs(dSt);
                    if (hasPhysics)
                    {
                        if (th >= 0.35)
                        {
                            double slipRad = Math.Abs(Math.Atan2(vy[i], Math.Max(1.0, vx[i])));
                            double yaw = yawRate[i];
                            bool realRearSlip = slipRad >= 0.096; // > 5.5 deg
                            bool opposesYaw = Math.Abs(yaw) >= 0.10 && Math.Sign(dSt) != 0 && Math.Sign(dSt) != Math.Sign(yaw);
                            bool rapidSnap = (absDSt / dtBack) >= 2.5 && absDSt >= 0.25;
                            if (realRearSlip && opposesYaw && rapidSnap)
                            {
                                catches++;
                                catchCooldown = tickRate * 2;
                            }
                        }
                    }
                    else if (th >= 0.65)
                    {
                        // Legacy 11-array fallback (unit tests without yaw/vx/vy)
                        if ((absDSt / dtBack) >= 2.5 && absDSt >= 0.35 && Math.Abs(st) >= 0.20)
                        {
                            catches++;
                            catchCooldown = tickRate * 2;
                        }
                    }
                }

                if (rfPress != null && i < rfPress.Length && rfPress[i] > 50.0 && rfPress[i] < 500.0)
                    rfPressValid.Add(rfPress[i]);
                if (rfTempM != null && i < rfTempM.Length && rfTempM[i] > 10.0 && rfTempM[i] < 220.0)
                    rfTempValid.Add(rfTempM[i]);

                if (tc1 != null && i < tc1.Length && tc1[i] > 0) { tc1Last = tc1[i]; hasTc1 = true; }
                if (tc2 != null && i < tc2.Length && tc2[i] > 0) { tc2Last = tc2[i]; hasTc2 = true; }
                if (absDial != null && i < absDial.Length && absDial[i] > 0) { absLast = absDial[i]; hasAbs = true; }
                if (brakeBias != null && i < brakeBias.Length && brakeBias[i] > 10 && brakeBias[i] < 90) { bbLast = brakeBias[i]; hasBb = true; }
            }

            if (moving < 60) return r;
            r.Available = true;
            r.Samples = moving;
            r.BrakingSamples = braking;
            r.DrivingSec = (double)moving / tickRate;
            r.CoastPct = 100.0 * coast / moving;
            r.FullThrottlePct = 100.0 * fullThr / moving;
            r.HasTrailBrake = !isOval;
            r.TrailBrakePct = (!isOval && braking > 0) ? Math.Min(100.0, 100.0 * trail / braking) : 0.0;
            r.HasAbsSystem = hasAbs || absOn > 0;
            r.AbsActivePct = (r.HasAbsSystem && braking > 0) ? (100.0 * absOn / braking) : 0.0;
            r.ExitCatches = catches;
            r.HasTc1 = hasTc1; r.Tc1 = tc1Last;
            r.HasTc2 = hasTc2; r.Tc2 = tc2Last;
            r.HasAbsDial = hasAbs; r.AbsDial = absLast;
            r.HasBrakeBias = hasBb; r.BrakeBias = bbLast;

            // Friction-circle grip utilization & P95 peak G
            if (combGs.Count >= 30 && cornerGCnt >= 30)
            {
                combGs.Sort();
                int p95Idx = (int)Math.Floor(0.95 * (combGs.Count - 1));
                if (p95Idx < 0) p95Idx = 0;
                double peakG = combGs[p95Idx];
                if (peakG >= 0.30)
                {
                    r.PeakG = peakG;
                    double meanCornerG = cornerGSum / cornerGCnt;
                    r.GripUtilPct = Math.Max(0.0, Math.Min(100.0, (meanCornerG / peakG) * 100.0));
                    r.HasGripUtil = true;
                }
            }

            // RF pressure gain (PSI) & stabilized RF surface temp (F)
            if (rfPressValid.Count >= 120)
            {
                int win = Math.Min(60, rfPressValid.Count / 4);
                double pStart = MeanSlice(rfPressValid, 0, win);
                double pEnd = MeanSlice(rfPressValid, rfPressValid.Count - win, win);
                r.RfPressGainPsi = (pEnd - pStart) * KpaToPsi;
                r.HasRfPressGain = true;
            }
            if (rfTempValid.Count >= 30)
            {
                int win = Math.Min(300, rfTempValid.Count);
                double tEndC = MeanSlice(rfTempValid, rfTempValid.Count - win, win);
                r.RfSurfaceTempF = tEndC * 9.0 / 5.0 + 32.0;
                r.HasRfSurfaceTemp = true;
            }

            // Clean green-flag lap pace sigma & falloff per 10 laps
            ComputeLapPaceStats(lapNum, lapLastTime, dirtyLaps, n, tickRate, r);

            BuildAdvice(r);
            return r;
        }

        static double MeanSlice(List<double> list, int start, int count)
        {
            if (count <= 0) return 0;
            double sum = 0;
            int end = Math.Min(list.Count, start + count);
            int actual = 0;
            for (int i = Math.Max(0, start); i < end; i++) { sum += list[i]; actual++; }
            return actual > 0 ? (sum / actual) : 0;
        }

        static void ComputeLapPaceStats(double[] lapNum, double[] lapLastTime, HashSet<int> dirtyLaps, int n, int tickRate, PhysicsReport r)
        {
            if (lapNum == null || lapLastTime == null || lapNum.Length < n || lapLastTime.Length < n) return;
            List<KeyValuePair<int, double>> rawLaps = new List<KeyValuePair<int, double>>();
            int prevLap = (int)Math.Round(lapNum[0]);
            double prevLlt = lapLastTime[0];
            int lookWin = tickRate * 4;
            for (int i = 1; i < n; i++)
            {
                int curLap = (int)Math.Round(lapNum[i]);
                if (curLap > prevLap && prevLap > 0)
                {
                    int completedLap = prevLap;
                    double foundT = -1;
                    int lim = Math.Min(n, i + lookWin);
                    for (int k = i; k < lim; k++)
                    {
                        double llt = lapLastTime[k];
                        if (llt >= 5.0 && llt < 900.0 && Math.Abs(llt - prevLlt) > 0.0005)
                        {
                            foundT = llt;
                            prevLlt = llt;
                            break;
                        }
                    }
                    if (foundT >= 5.0 && !dirtyLaps.Contains(completedLap))
                        rawLaps.Add(new KeyValuePair<int, double>(completedLap, foundT));
                }
                prevLap = curLap;
                if (lapLastTime[i] >= 5.0 && lapLastTime[i] < 900.0 && Math.Abs(lapLastTime[i] - prevLlt) > 0.0005)
                    prevLlt = lapLastTime[i];
            }
            if (rawLaps.Count < 3) return;

            // Filter out gross outlier laps (> 1.12 * median, e.g. unflagged spin or traffic jam)
            List<double> sorted = new List<double>();
            foreach (KeyValuePair<int, double> kv in rawLaps) sorted.Add(kv.Value);
            sorted.Sort();
            double med = sorted.Count % 2 == 1 ? sorted[sorted.Count / 2] : 0.5 * (sorted[sorted.Count / 2 - 1] + sorted[sorted.Count / 2]);
            List<KeyValuePair<int, double>> clean = new List<KeyValuePair<int, double>>();
            foreach (KeyValuePair<int, double> kv in rawLaps)
                if (kv.Value <= med * 1.12 && kv.Value >= med * 0.85) clean.Add(kv);

            r.CleanLaps = clean.Count;
            if (clean.Count < 3) return;

            double sum = 0;
            foreach (KeyValuePair<int, double> kv in clean) sum += kv.Value;
            double mean = sum / clean.Count;
            double sq = 0;
            foreach (KeyValuePair<int, double> kv in clean) { double d = kv.Value - mean; sq += d * d; }
            r.PaceSigmaSec = Math.Sqrt(sq / clean.Count);
            r.HasPaceSigma = true;

            // Linear regression slope (seconds per lap) * 10 laps when >= 4 clean laps
            if (clean.Count >= 4)
            {
                double sx = 0, sy = 0, sxx = 0, sxy = 0;
                int m = clean.Count;
                for (int i = 0; i < m; i++)
                {
                    double x = clean[i].Key;
                    double y = clean[i].Value;
                    sx += x; sy += y; sxx += x * x; sxy += x * y;
                }
                double denom = m * sxx - sx * sx;
                if (denom > 1e-6)
                {
                    double slopePerLap = (m * sxy - sx * sy) / denom;
                    r.FalloffPer10LapsSec = slopePerLap * 10.0;
                    r.HasFalloff = true;
                }
            }
        }

        static void BuildAdvice(PhysicsReport r)
        {
            r.Headline = "";
            r.TcAdvice = "";
            r.BrakeAdvice = "";
            r.CoastAdvice = "";

            double mins = Math.Max(0.5, r.DrivingSec / 60.0);
            double catchesPerMin = r.ExitCatches / mins;
            bool isOval = (r.Discipline == "oval" || r.Discipline == "dirt_oval");

            if (isOval)
            {
                if (r.ExitCatches >= 2 && catchesPerMin >= 1.2)
                    r.TcAdvice = "Loose off: " + r.ExitCatches + " rear exit catches — roll into exit throttle more progressively.";

                if (r.HasRfPressGain && r.RfPressGainPsi >= 3.5)
                    r.BrakeAdvice = "RF pressure built +" + r.RfPressGainPsi.ToString("0.0", Inv) + " psi"
                        + (r.HasRfSurfaceTemp ? (" (" + r.RfSurfaceTempF.ToString("0", Inv) + "°F)") : "")
                        + " — ease entry scrub to protect right-front.";
                else if (r.HasFalloff && r.FalloffPer10LapsSec >= 0.25)
                    r.BrakeAdvice = "Pace falloff +" + r.FalloffPer10LapsSec.ToString("0.2", Inv) + " s/10 laps — back up entry slightly to save RF tire.";

                if (r.HasPaceSigma && r.PaceSigmaSec >= 0.35)
                    r.CoastAdvice = "Green-flag lap spread " + r.PaceSigmaSec.ToString("0.2", Inv) + " s sigma — tighten entry lift consistency.";

                if (r.TcAdvice.Length > 0) r.Headline = r.TcAdvice;
                else if (r.BrakeAdvice.Length > 0) r.Headline = r.BrakeAdvice;
                else if (r.CoastAdvice.Length > 0) r.Headline = r.CoastAdvice;
                return;
            }

            // Road discipline: strict, falsifiable, measured observations only (zero filler)
            if (r.ExitCatches >= 2 && catchesPerMin >= 1.2)
            {
                r.TcAdvice = r.HasTc1
                    ? ("Rear stepped out " + r.ExitCatches + " times at TC1 " + r.Tc1.ToString("0", Inv) + " — try +1 click TC1 or softer initial throttle.")
                    : ("Detected " + r.ExitCatches + " rear exit catches — squeeze initial throttle more gradually off the apex.");
            }

            if (r.HasAbsSystem && r.AbsActivePct >= 30.0)
                r.BrakeAdvice = "ABS active " + r.AbsActivePct.ToString("0", Inv) + "% of braking — bleed peak pressure earlier before turn-in.";
            else if (r.HasTrailBrake && r.BrakingSamples >= 120 && r.TrailBrakePct < 12.0)
                r.BrakeAdvice = "Trail-braking " + r.TrailBrakePct.ToString("0", Inv) + "% of braking — carry light brake release past turn-in to rotate nose.";

            if (r.CoastPct >= 14.0)
                r.CoastAdvice = "Coasting " + r.CoastPct.ToString("0.0", Inv) + "% of green-flag running — shorten off-pedal transition between brake release and throttle.";

            if (r.TcAdvice.Length > 0) r.Headline = r.TcAdvice;
            else if (r.BrakeAdvice.Length > 0) r.Headline = r.BrakeAdvice;
            else if (r.CoastAdvice.Length > 0) r.Headline = r.CoastAdvice;
        }

        public static PhysicsReport AnalyzeFile(string ibtPath)
        {
            PhysicsReport empty = new PhysicsReport();
            if (string.IsNullOrEmpty(ibtPath) || !File.Exists(ibtPath)) return empty;
            try
            {
                using (IbtFile ibt = IbtFile.Open(ibtPath, true))
                {
                    if (ibt == null || ibt.Records < 60) return empty;
                    // Cap scan at last 72,000 samples (~20 min @ 60 Hz) for full stint falloff & RF pressure build
                    long maxRec = 72000;
                    long from = ibt.Records > maxRec ? (ibt.Records - maxRec) : 0;
                    long count = ibt.Records - from;
                    string track = ibt.YamlValue("TrackDisplayShortName");
                    if (string.IsNullOrEmpty(track)) track = ibt.YamlValue("TrackDisplayName");
                    if (string.IsNullOrEmpty(track)) track = ibt.YamlValue("TrackName");
                    string trackType = ibt.YamlValue("TrackType");
                    string discipline = ClassifyDiscipline(trackType, track);
                    string[] names = new string[] {
                        "Speed", "Throttle", "Brake", "SteeringWheelAngle",
                        "BrakeABSactive", "IsOnTrack",
                        "dcTractionControl", "dcTractionControl2", "dcABS", "dcBrakeBias",
                        "YawRate", "LatAccel", "LongAccel", "VelocityX", "VelocityY",
                        "OnPitRoad", "SessionFlags",
                        "LFtempM", "RFtempM", "LRtempM", "RRtempM",
                        "LFpressure", "RFpressure", "LRpressure", "RRpressure",
                        "LapLastLapTime", "Lap"
                    };
                    double[][] ch = ibt.Channels(names, from, count);
                    PhysicsReport r = AnalyzeTelemetry(
                        ch[0], ch[1], ch[2], ch[3], ch[4], ch[5],
                        ch[6], ch[7], ch[8], ch[9],
                        ch[10], ch[11], ch[12], ch[13], ch[14],
                        ch[15], ch[16],
                        ch[17], ch[18], ch[19], ch[20],
                        ch[21], ch[22], ch[23], ch[24],
                        ch[25], ch[26],
                        discipline, ibt.Tick);
                    r.File = Path.GetFileName(ibtPath);
                    r.Track = track;
                    r.TrackType = trackType;
                    r.Discipline = discipline;
                    r.Car = ibt.YamlValue("CarScreenName");
                    return r;
                }
            }
            catch (Exception ex)
            {
                Log.W("coaching: analyze failed: " + ex.Message);
                return empty;
            }
        }

        static string TelemetryDir()
        {
            if (!string.IsNullOrEmpty(TelemetryDirOverride)) return TelemetryDirOverride;
            try { if (!string.IsNullOrEmpty(TrackMaps.TelemetryDir) && Directory.Exists(TrackMaps.TelemetryDir)) return TrackMaps.TelemetryDir; } catch { }
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), @"iRacing\telemetry");
        }

        public static string FindLatestIbt()
        {
            string dir = TelemetryDir();
            if (!Directory.Exists(dir)) return "";
            string best = "";
            long bestTicks = 0;
            try
            {
                foreach (string f in Directory.GetFiles(dir, "*.ibt"))
                {
                    FileInfo fi = new FileInfo(f);
                    if (fi.Length < 65536) continue;
                    long t = fi.LastWriteTimeUtc.Ticks;
                    if (t > bestTicks) { bestTicks = t; best = f; }
                }
            }
            catch { }
            return best;
        }

        static string ResolveIbt(string idOrFile)
        {
            string q = (idOrFile ?? "").Trim();
            if (q.Length == 0 || string.Equals(q, "last", StringComparison.OrdinalIgnoreCase))
                return FindLatestIbt();

            // 1. Exact path on disk
            if (q.EndsWith(".ibt", StringComparison.OrdinalIgnoreCase) && File.Exists(q))
                return q;

            // 2. Vault / Analysis resolver (vault IDs, exact .ibt filenames, Vault copies)
            try
            {
                string rf = Analysis.ReviewFile(q);
                if (!string.IsNullOrEmpty(rf) && File.Exists(rf)) return rf;
            }
            catch { }

            // 3. Exact file or filename stem match in TelemetryDir
            string dir = TelemetryDir();
            if (Directory.Exists(dir))
            {
                string withExt = q.EndsWith(".ibt", StringComparison.OrdinalIgnoreCase) ? q : (q + ".ibt");
                string direct = Path.Combine(dir, Path.GetFileName(withExt));
                if (File.Exists(direct)) return direct;

                string stem = Path.GetFileNameWithoutExtension(q);
                if (stem.Length > 0)
                {
                    try
                    {
                        foreach (string f in Directory.GetFiles(dir, "*.ibt"))
                        {
                            if (string.Equals(Path.GetFileNameWithoutExtension(f), stem, StringComparison.OrdinalIgnoreCase))
                                return f;
                        }
                    }
                    catch { }
                }
            }

            // 4. Match via Review cache file stem (dash\data\review or dash\review) -> session.id
            try
            {
                string stem = Path.GetFileNameWithoutExtension(q);
                string[] reviewDirs = new string[] {
                    Review.Dir,
                    Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "review"),
                    Path.Combine(AppDomain.CurrentDomain.BaseDirectory, @"data\review")
                };
                foreach (string rd in reviewDirs)
                {
                    if (string.IsNullOrEmpty(rd) || !Directory.Exists(rd)) continue;
                    string cand = Path.Combine(rd, stem + ".json");
                    if (!File.Exists(cand)) continue;
                    string txt = File.ReadAllText(cand, Encoding.UTF8);
                    int idx = txt.IndexOf("\"id\":\"", StringComparison.Ordinal);
                    if (idx >= 0)
                    {
                        int end = txt.IndexOf('"', idx + 6);
                        if (end > idx + 6)
                        {
                            string sid = txt.Substring(idx + 6, end - (idx + 6));
                            if (sid.EndsWith(".ibt", StringComparison.OrdinalIgnoreCase))
                            {
                                string p = Path.Combine(dir, Path.GetFileName(sid));
                                if (File.Exists(p)) return p;
                            }
                        }
                    }
                }
            }
            catch { }

            // Explicit session requested and not found: NEVER fall back to another session's telemetry!
            return "";
        }

        public static string ToJson(PhysicsReport r)
        {
            if (r == null) r = new PhysicsReport();
            StringBuilder sb = new StringBuilder(768);
            sb.Append("{\"available\":").Append(r.Available ? "true" : "false")
              .Append(",\"file\":").Append(Json_.S(r.File))
              .Append(",\"track\":").Append(Json_.S(r.Track))
              .Append(",\"car\":").Append(Json_.S(r.Car))
              .Append(",\"discipline\":").Append(Json_.S(r.Discipline))
              .Append(",\"drivingSec\":").Append(r.DrivingSec.ToString("0.0", Inv))
              .Append(",\"trailBrakePct\":").Append(r.HasTrailBrake ? r.TrailBrakePct.ToString("0.0", Inv) : "null")
              .Append(",\"coastPct\":").Append(r.CoastPct.ToString("0.0", Inv))
              .Append(",\"hasAbsSystem\":").Append(r.HasAbsSystem ? "true" : "false")
              .Append(",\"absActivePct\":").Append(r.HasAbsSystem ? r.AbsActivePct.ToString("0.0", Inv) : "null")
              .Append(",\"fullThrottlePct\":").Append(r.FullThrottlePct.ToString("0.0", Inv))
              .Append(",\"exitCatches\":").Append(r.ExitCatches)
              .Append(",\"gripUtilPct\":").Append(r.HasGripUtil ? r.GripUtilPct.ToString("0.0", Inv) : "null")
              .Append(",\"peakG\":").Append(r.HasGripUtil ? r.PeakG.ToString("0.00", Inv) : "null")
              .Append(",\"rfPressGainPsi\":").Append(r.HasRfPressGain ? r.RfPressGainPsi.ToString("0.0", Inv) : "null")
              .Append(",\"rfSurfaceTempF\":").Append(r.HasRfSurfaceTemp ? r.RfSurfaceTempF.ToString("0.0", Inv) : "null")
              .Append(",\"paceSigmaSec\":").Append(r.HasPaceSigma ? r.PaceSigmaSec.ToString("0.000", Inv) : "null")
              .Append(",\"falloffPer10LapsSec\":").Append(r.HasFalloff ? r.FalloffPer10LapsSec.ToString("0.000", Inv) : "null")
              .Append(",\"cleanLaps\":").Append(r.CleanLaps)
              .Append(",\"tc1\":").Append(r.HasTc1 ? r.Tc1.ToString("0.#", Inv) : "null")
              .Append(",\"tc2\":").Append(r.HasTc2 ? r.Tc2.ToString("0.#", Inv) : "null")
              .Append(",\"absDial\":").Append(r.HasAbsDial ? r.AbsDial.ToString("0.#", Inv) : "null")
              .Append(",\"brakeBias\":").Append(r.HasBrakeBias ? r.BrakeBias.ToString("0.0", Inv) : "null")
              .Append(",\"headline\":").Append(Json_.S(r.Headline))
              .Append(",\"tcAdvice\":").Append(Json_.S(r.TcAdvice))
              .Append(",\"brakeAdvice\":").Append(Json_.S(r.BrakeAdvice))
              .Append(",\"coastAdvice\":").Append(Json_.S(r.CoastAdvice))
              .Append("}");
            return sb.ToString();
        }

        public static string JsonForSession(string idOrFile)
        {
            string f = ResolveIbt(idOrFile);
            if (string.IsNullOrEmpty(f)) return ToJson(new PhysicsReport());
            long ticks = 0;
            try { ticks = File.GetLastWriteTimeUtc(f).Ticks; } catch { }
            lock (gate)
            {
                CacheEntry hit;
                if (cache.TryGetValue(f, out hit) && hit.Ticks == ticks && !string.IsNullOrEmpty(hit.Json))
                    return hit.Json;
            }
            string json = ToJson(AnalyzeFile(f));
            lock (gate)
            {
                if (cache.Count >= 16) cache.Clear();
                cache[f] = new CacheEntry { Ticks = ticks, Json = json };
            }
            return json;
        }

        public static string LatestJson()
        {
            return JsonForSession(null);
        }
    }
}
