// Phase 5 Driving Physics & Traction Control Coach (dash\src\coaching.cs):
// Analyzes 60 Hz iRacing .ibt telemetry to compute real driving-physics coaching metrics:
//   - Trail-Braking Overlap % (smooth brake release while turning > 12 deg)
//   - Coasting % (moving > 35 mph with both throttle & brake < 5%)
//   - ABS Engagement % (fraction of braking samples where BrakeABSactive fired)
//   - Rear Exit Catches & Traction Control Dial Audit (dcTractionControl, dcTractionControl2, dcABS, dcBrakeBias)
//   - Plain-English Savu Pro thumb-encoder coaching tips
// Exposes GET /api/coaching (cached by .ibt file path + last-write ticks so zero repeated CPU).
// C# 5 only (Windows' csc).
using System;
using System.Globalization;
using System.IO;
using System.Text;

namespace IRDash
{
    sealed class PhysicsReport
    {
        public bool Available;
        public string File = "", Track = "", Car = "";
        public int Samples, BrakingSamples, ExitCatches;
        public double DrivingSec;
        public double TrailBrakePct;   // % of braking samples with steering > 0.20 rad & brake 0.08..0.80
        public double CoastPct;        // % of moving samples with throttle < 0.05 & brake < 0.05
        public double AbsActivePct;    // % of braking samples with BrakeABSactive > 0.5
        public double FullThrottlePct; // % of moving samples at >= 95% throttle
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
        static string cachedPath = "";
        static long cachedTicks;
        static string cachedJson = "";

        public static string TelemetryDirOverride;

        public static PhysicsReport AnalyzeArrays(
            double[] speed, double[] throttle, double[] brake, double[] steer,
            double[] absActive, double[] onTrack,
            double[] tc1, double[] tc2, double[] absDial, double[] brakeBias,
            int tickRate)
        {
            PhysicsReport r = new PhysicsReport();
            if (speed == null || throttle == null || brake == null || steer == null) return r;
            int n = Math.Min(Math.Min(speed.Length, throttle.Length), Math.Min(brake.Length, steer.Length));
            if (n < 60) return r;
            if (tickRate <= 0 || tickRate > 1000) tickRate = 60;

            int moving = 0, coast = 0, braking = 0, trail = 0, absOn = 0, fullThr = 0;
            int catches = 0, catchCooldown = 0;
            double tc1Last = 0, tc2Last = 0, absLast = 0, bbLast = 0;
            bool hasTc1 = false, hasTc2 = false, hasAbs = false, hasBb = false;

            for (int i = 0; i < n; i++)
            {
                if (onTrack != null && i < onTrack.Length && onTrack[i] < 0.5) continue;
                double v = speed[i];
                if (v < 15.0) continue; // > ~33 mph moving on track

                moving++;
                double th = throttle[i], br = brake[i], st = steer[i];
                if (th >= 0.95) fullThr++;
                if (th < 0.05 && br < 0.05) coast++;
                if (br >= 0.08)
                {
                    braking++;
                    if (br <= 0.80 && Math.Abs(st) >= 0.20) trail++;
                    if (absActive != null && i < absActive.Length && absActive[i] > 0.5) absOn++;
                }

                // Exit catch detection: rapid counter-steer snap (> 2.5 rad/s & >= 0.35 rad swing into opposite lock or sharp snap) while > 65% throttle
                if (catchCooldown > 0) catchCooldown--;
                int back = Math.Max(1, tickRate / 10);
                if (catchCooldown == 0 && th >= 0.65 && i >= back)
                {
                    double prev = steer[i - back];
                    double delta = Math.Abs(st - prev);
                    double dt = (double)back / tickRate;
                    bool sharpSnap = (delta / dt) >= 2.5 && delta >= 0.35 && Math.Abs(st) >= 0.20;
                    if (sharpSnap)
                    {
                        catches++;
                        catchCooldown = tickRate * 2; // 2-second debounce per corner exit
                    }
                }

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
            r.TrailBrakePct = braking > 0 ? (100.0 * trail / braking) : 0;
            r.AbsActivePct = braking > 0 ? (100.0 * absOn / braking) : 0;
            r.ExitCatches = catches;
            r.HasTc1 = hasTc1; r.Tc1 = tc1Last;
            r.HasTc2 = hasTc2; r.Tc2 = tc2Last;
            r.HasAbsDial = hasAbs; r.AbsDial = absLast;
            r.HasBrakeBias = hasBb; r.BrakeBias = bbLast;

            BuildAdvice(r);
            return r;
        }

        static void BuildAdvice(PhysicsReport r)
        {
            const double SecPerMin = 60.0;
            double mins = Math.Max(0.5, r.DrivingSec / SecPerMin);
            double catchesPerMin = r.ExitCatches / mins;

            // Traction Control & exit stability advice (tailored for Savu Pro thumb wheels)
            if (catchesPerMin >= 1.5)
            {
                r.TcAdvice = r.HasTc1
                    ? ("Rear stepped out " + r.ExitCatches + " times at TC1 " + r.Tc1.ToString("0", Inv) + " — try +1 to +2 clicks TC1 on your left thumb wheel.")
                    : ("Detected " + r.ExitCatches + " rear exit catches — squeeze initial throttle more gradually off the apex.");
            }
            else if (r.ExitCatches == 0 && r.HasTc1 && r.Tc1 >= 6)
            {
                r.TcAdvice = "Zero exit catches at TC1 " + r.Tc1.ToString("0", Inv) + " — try -1 click TC1 for sharper corner exit drive.";
            }
            else
            {
                r.TcAdvice = r.HasTc1
                    ? ("Balanced exits at TC1 " + r.Tc1.ToString("0", Inv) + (r.HasTc2 ? (" / TC2 " + r.Tc2.ToString("0", Inv)) : "") + " (" + r.ExitCatches + " catches).")
                    : ("Clean exits (" + r.ExitCatches + " catches).");
            }

            // Braking & ABS advice
            if (r.AbsActivePct >= 30.0)
                r.BrakeAdvice = "Heavy ABS (" + r.AbsActivePct.ToString("0", Inv) + "%) — trail off brake slightly earlier or nudge Brake Bias back.";
            else if (r.TrailBrakePct < 15.0)
                r.BrakeAdvice = "Low trail-braking (" + r.TrailBrakePct.ToString("0", Inv) + "%) — keep 10–20% brake while turning in to rotate the nose.";
            else
                r.BrakeAdvice = "Strong trail-braking (" + r.TrailBrakePct.ToString("0", Inv) + "%) with controlled ABS (" + r.AbsActivePct.ToString("0", Inv) + "%).";

            // Coasting advice
            if (r.CoastPct >= 14.0)
                r.CoastAdvice = "Coasting " + r.CoastPct.ToString("0.0", Inv) + "% of the lap — get back to throttle earlier after apex.";
            else
                r.CoastAdvice = "Tight pedal transitions — only " + r.CoastPct.ToString("0.0", Inv) + "% coasting.";

            // Pick top single headline
            if (catchesPerMin >= 1.5) r.Headline = r.TcAdvice;
            else if (r.CoastPct >= 14.0) r.Headline = r.CoastAdvice;
            else if (r.AbsActivePct >= 30.0 || r.TrailBrakePct < 15.0) r.Headline = r.BrakeAdvice;
            else r.Headline = "Clean physics: " + r.TrailBrakePct.ToString("0", Inv) + "% trail-brake, " + r.CoastPct.ToString("0.0", Inv) + "% coast.";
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
                    // Cap scan at last 36,000 samples (~10 min @ 60 Hz) so response stays instant
                    long maxRec = 36000;
                    long from = ibt.Records > maxRec ? (ibt.Records - maxRec) : 0;
                    long count = ibt.Records - from;
                    string[] names = new string[] {
                        "Speed", "Throttle", "Brake", "SteeringWheelAngle",
                        "BrakeABSactive", "IsOnTrack",
                        "dcTractionControl", "dcTractionControl2", "dcABS", "dcBrakeBias"
                    };
                    double[][] ch = ibt.Channels(names, from, count);
                    PhysicsReport r = AnalyzeArrays(ch[0], ch[1], ch[2], ch[3], ch[4], ch[5], ch[6], ch[7], ch[8], ch[9], ibt.Tick);
                    r.File = Path.GetFileName(ibtPath);
                    r.Track = ibt.YamlValue("TrackDisplayShortName");
                    if (string.IsNullOrEmpty(r.Track)) r.Track = ibt.YamlValue("TrackName");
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

        public static string FindLatestIbt()
        {
            string dir = !string.IsNullOrEmpty(TelemetryDirOverride)
                ? TelemetryDirOverride
                : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), @"iRacing\telemetry");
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

        public static string ToJson(PhysicsReport r)
        {
            if (r == null) r = new PhysicsReport();
            StringBuilder sb = new StringBuilder(512);
            sb.Append("{\"available\":").Append(r.Available ? "true" : "false")
              .Append(",\"file\":").Append(Json_.S(r.File))
              .Append(",\"track\":").Append(Json_.S(r.Track))
              .Append(",\"car\":").Append(Json_.S(r.Car))
              .Append(",\"drivingSec\":").Append(r.DrivingSec.ToString("0.0", Inv))
              .Append(",\"trailBrakePct\":").Append(r.TrailBrakePct.ToString("0.0", Inv))
              .Append(",\"coastPct\":").Append(r.CoastPct.ToString("0.0", Inv))
              .Append(",\"absActivePct\":").Append(r.AbsActivePct.ToString("0.0", Inv))
              .Append(",\"fullThrottlePct\":").Append(r.FullThrottlePct.ToString("0.0", Inv))
              .Append(",\"exitCatches\":").Append(r.ExitCatches)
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

        public static string LatestJson()
        {
            string f = FindLatestIbt();
            if (string.IsNullOrEmpty(f)) return ToJson(new PhysicsReport());
            long ticks = 0;
            try { ticks = File.GetLastWriteTimeUtc(f).Ticks; } catch { }
            lock (gate)
            {
                if (f == cachedPath && ticks == cachedTicks && !string.IsNullOrEmpty(cachedJson))
                    return cachedJson;
            }
            string json = ToJson(AnalyzeFile(f));
            lock (gate) { cachedPath = f; cachedTicks = ticks; cachedJson = json; }
            return json;
        }
    }
}
