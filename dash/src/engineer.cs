// Phase 5 Live AI Race Engineer (dash\src\engineer.cs):
// Pulls live iRacing SDK telemetry, Fuel.Live, gaps, pace, incidents, protests, and SensitHaptics state
// to answer instant hands-free race-engineer queries (zero API latency/cost) and inject live context into Voice TALK.
//   GET /api/engineer                -> full live race-engineer snapshot JSON
//   GET /api/engineer/ask?q=<topic>  -> instant answer JSON (fuel | gaps | pace | incidents | haptics | status)
//   GET /api/do?c=engineer&a=<topic> -> triggers answer and speaks it cleanly via Windows Speech
// C# 5 only (Windows' csc).
using System;
using System.Globalization;
using System.Text;

namespace IRDash
{
    sealed class EngineerSnapshot
    {
        public bool Connected, OnTrack, Official;
        public string Track = "", Car = "", SessionType = "", ChairClass = "gt";
        public int Position, FieldSize, Lap, Incidents, IncidentLimit, ProtestsReady;
        public double FuelLiters, FuelGal, LastLap, BestLap, LiveDelta;
        public double? LapsOfFuel, BurnLiters, SpareLaps;
        public int? LapsToGo, StopsNeeded;
        public string FuelState = "measuring";
        public string AheadName = "", BehindName = "";
        public double? GapAheadSec, GapBehindSec;
        public double TrackTempF;
    }

    static class Engineer
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        static string lastAnswer = "";
        static string lastTopic = "";
        static long lastAtMs;

        // Optional test overrides
        public static Func<EngineerSnapshot> TestSnapshot;
        public static Action<string> SpeakHook;

        public static bool Handles(string c) { return string.Equals(c, "engineer", StringComparison.OrdinalIgnoreCase); }

        public static EngineerSnapshot Capture()
        {
            if (TestSnapshot != null) return TestSnapshot();
            EngineerSnapshot s = new EngineerSnapshot();
            s.ProtestsReady = Protest.ReadyCount;
            s.ChairClass = ReadChairClass();

            Frame f = Sdk.Latest;
            SdkSession ss = Sdk.Session;
            if (f == null || !f.Connected) return s;

            s.Connected = true;
            s.OnTrack = f.Num("IsOnTrack") != 0;
            s.Lap = (int)f.Num("Lap");
            s.Incidents = (int)f.Num("PlayerCarMyIncidentCount");
            s.FuelLiters = f.Num("FuelLevel");
            s.FuelGal = s.FuelLiters * 0.264172;
            s.LastLap = f.Num("LapLastLapTime");
            s.BestLap = f.Num("LapBestLapTime");
            s.LiveDelta = f.Num("LapDeltaToSessionBestLap_OK") != 0 ? f.Num("LapDeltaToSessionBestLap") : 0;
            double tc = f.Num("TrackTempCrew");
            if (tc <= 0) tc = f.Num("TrackTemp");
            s.TrackTempF = tc > 0 ? (tc * 9.0 / 5.0 + 32.0) : 0;

            int me = (int)f.Num("PlayerCarIdx");
            if (ss != null)
            {
                s.Official = ss.Official;
                s.Track = string.IsNullOrEmpty(ss.Track) ? ss.TrackName : ss.Track;
                s.SessionType = ss.Type ?? "";
                s.IncidentLimit = ss.IncidentLimit;
                if (me < 0) me = ss.PlayerIdx;
                SdkDriver md = ss.Driver(me);
                if (md != null) s.Car = md.CarName ?? "";
            }

            // Fuel model
            FuelView fv = Fuel.Live.View();
            if (fv != null)
            {
                s.FuelState = fv.State ?? "measuring";
                s.LapsOfFuel = fv.LapsOfFuel;
                s.BurnLiters = fv.Burn;
                s.SpareLaps = fv.Spare;
                s.LapsToGo = fv.ToGo;
                if (fv.Burn.HasValue && fv.ToGo.HasValue) s.StopsNeeded = fv.Stops;
            }

            // Position, field size, and gaps ahead / behind
            if (me >= 0 && ss != null)
            {
                int myPos = (int)Sdk.NumAt(f, "CarIdxPosition", me);
                s.Position = myPos;
                int field = 0;
                double myF2 = Sdk.NumAt(f, "CarIdxF2Time", me);
                double bestAhead = double.MaxValue, bestBehind = double.MaxValue;
                string aheadNm = "", behindNm = "";

                for (int i = 0; i < ss.Drivers.Length; i++)
                {
                    SdkDriver d = ss.Drivers[i];
                    if (d == null || d.IsPaceCar || d.IsSpectator) continue;
                    field++;
                    if (i == me) continue;
                    int pos = (int)Sdk.NumAt(f, "CarIdxPosition", i);
                    double f2 = Sdk.NumAt(f, "CarIdxF2Time", i);
                    if (myPos > 0 && pos > 0 && myF2 > 0 && f2 > 0)
                    {
                        if (pos == myPos - 1)
                        {
                            double gap = Math.Abs(myF2 - f2);
                            if (gap < bestAhead) { bestAhead = gap; aheadNm = d.ShortName; }
                        }
                        else if (pos == myPos + 1)
                        {
                            double gap = Math.Abs(f2 - myF2);
                            if (gap < bestBehind) { bestBehind = gap; behindNm = d.ShortName; }
                        }
                    }
                }
                s.FieldSize = field;
                if (bestAhead < 600) { s.GapAheadSec = bestAhead; s.AheadName = aheadNm; }
                if (bestBehind < 600) { s.GapBehindSec = bestBehind; s.BehindName = behindNm; }
            }
            return s;
        }

        static string ReadChairClass()
        {
            try
            {
                string j = SensitSync.Json();
                int idx = j.IndexOf("\"activeClass\":\"", StringComparison.Ordinal);
                if (idx >= 0)
                {
                    int start = idx + 15;
                    int end = j.IndexOf('"', start);
                    if (end > start) return j.Substring(start, end - start);
                }
            }
            catch { }
            return "gt";
        }

        public static string NormalizeTopic(string q)
        {
            string s = (q ?? "").Trim().ToLowerInvariant();
            if (s.Length == 0) return "status";
            if (s.Contains("fuel") || s.Contains("gas") || s.Contains("pit") || s.Contains("tank") || s.Contains("burn")) return "fuel";
            if (s.Contains("gap") || s.Contains("ahead") || s.Contains("behind") || s.Contains("pos") || s.Contains("place") || s.Contains("interval")) return "gaps";
            if (s.Contains("pace") || s.Contains("lap") || s.Contains("delta") || s.Contains("best") || s.Contains("time")) return "pace";
            if (s.Contains("inc") || s.Contains("protest") || s.Contains("damage") || s.Contains("offtrack") || s.Contains("contact")) return "incidents";
            if (s.Contains("chair") || s.Contains("haptic") || s.Contains("sensit") || s.Contains("seat")) return "haptics";
            return "status";
        }

        public static string Answer(string query, EngineerSnapshot s)
        {
            string topic = NormalizeTopic(query);
            if (s == null) s = Capture();

            if (topic == "haptics")
            {
                return "Seat haptics synced to " + (s.ChairClass ?? "gt").ToUpperInvariant() + ".";
            }

            if (topic == "incidents")
            {
                if (!s.Connected)
                {
                    if (s.ProtestsReady > 0) return s.ProtestsReady + (s.ProtestsReady == 1 ? " protest packet ready." : " protest packets ready.");
                    return "No active session and no protests pending.";
                }
                string lim = s.IncidentLimit > 0 ? (" of " + s.IncidentLimit + "x") : "";
                string pr = s.ProtestsReady > 0 ? (" " + s.ProtestsReady + (s.ProtestsReady == 1 ? " protest clip ready." : " protest clips ready.")) : "";
                return s.Incidents + "x" + lim + "." + pr;
            }

            if (!s.Connected) return "No active iRacing session.";

            if (topic == "fuel")
            {
                if (s.LapsOfFuel.HasValue && s.LapsToGo.HasValue)
                {
                    string laps = s.LapsOfFuel.Value.ToString("0.0", Inv);
                    int toGo = s.LapsToGo.Value;
                    if (s.StopsNeeded.HasValue && s.StopsNeeded.Value == 0)
                        return laps + " laps of fuel, " + toGo + " to go. Good to the flag.";
                    if (s.StopsNeeded.HasValue && s.StopsNeeded.Value > 0)
                    {
                        double needL = Math.Max(0, (toGo - s.LapsOfFuel.Value + 1.0) * (s.BurnLiters.HasValue ? s.BurnLiters.Value : 2.5));
                        double needGal = needL * 0.264172;
                        return laps + " laps of fuel, " + toGo + " to go. " + s.StopsNeeded.Value + (s.StopsNeeded.Value == 1 ? " stop needed, about " : " stops needed, about ") + needGal.ToString("0.0", Inv) + " gallons.";
                    }
                    return laps + " laps of fuel, " + toGo + " to go.";
                }
                if (s.LapsOfFuel.HasValue)
                    return s.LapsOfFuel.Value.ToString("0.0", Inv) + " laps of fuel, " + s.FuelGal.ToString("0.0", Inv) + " gallons in the tank.";
                return s.FuelGal.ToString("0.0", Inv) + " gallons in the tank, still measuring burn.";
            }

            if (topic == "gaps")
            {
                if (s.Position <= 0) return "No live race position yet.";
                StringBuilder sb = new StringBuilder();
                sb.Append("P").Append(s.Position);
                if (s.FieldSize > 0) sb.Append(" of ").Append(s.FieldSize);
                sb.Append(".");
                if (s.Position == 1) sb.Append(" Leading the field.");
                else if (s.GapAheadSec.HasValue)
                    sb.Append(" ").Append(s.GapAheadSec.Value.ToString("0.0", Inv)).Append(" seconds behind ").Append(string.IsNullOrEmpty(s.AheadName) ? "car ahead" : s.AheadName).Append(".");
                if (s.GapBehindSec.HasValue)
                    sb.Append(" ").Append(s.GapBehindSec.Value.ToString("0.0", Inv)).Append(" ahead of ").Append(string.IsNullOrEmpty(s.BehindName) ? "car behind" : s.BehindName).Append(".");
                return sb.ToString();
            }

            if (topic == "pace")
            {
                if (s.BestLap <= 0 && s.LastLap <= 0) return "No timed lap yet.";
                StringBuilder sb = new StringBuilder();
                if (s.LastLap > 0) sb.Append("Last ").Append(FmtLap(s.LastLap));
                if (s.BestLap > 0) sb.Append(sb.Length > 0 ? ", best " : "Best ").Append(FmtLap(s.BestLap));
                if (Math.Abs(s.LiveDelta) >= 0.05)
                {
                    sb.Append(", live delta ").Append(s.LiveDelta > 0 ? "+" : "-").Append(Math.Abs(s.LiveDelta).ToString("0.0", Inv));
                }
                sb.Append(".");
                return sb.ToString();
            }

            // Default: compact race status brief
            StringBuilder st = new StringBuilder();
            if (s.Position > 0)
            {
                st.Append("P").Append(s.Position);
                if (s.FieldSize > 0) st.Append(" of ").Append(s.FieldSize);
                st.Append(", ");
            }
            if (s.Lap > 0) st.Append("lap ").Append(s.Lap).Append(". ");
            if (s.LapsOfFuel.HasValue)
                st.Append(s.LapsOfFuel.Value.ToString("0.0", Inv)).Append(" laps of fuel");
            else
                st.Append(s.FuelGal.ToString("0.0", Inv)).Append(" gallons");
            if (s.LapsToGo.HasValue) st.Append(", ").Append(s.LapsToGo.Value).Append(" to go");
            st.Append(". ").Append(s.Incidents).Append("x.");
            return st.ToString();
        }

        // Compact live telemetry context line injected into Voice TALK LLM prompt when driving
        public static string PromptContext()
        {
            EngineerSnapshot s = Capture();
            if (!s.Connected) return "";
            StringBuilder sb = new StringBuilder("LIVE_SESSION: ");
            if (!string.IsNullOrEmpty(s.Car)) sb.Append("car=").Append(s.Car).Append("; ");
            if (!string.IsNullOrEmpty(s.Track)) sb.Append("track=").Append(s.Track).Append("; ");
            if (s.Position > 0) sb.Append("pos=P").Append(s.Position).Append("/").Append(s.FieldSize).Append("; ");
            if (s.Lap > 0) sb.Append("lap=").Append(s.Lap).Append("; ");
            if (s.LapsOfFuel.HasValue) sb.Append("fuelLaps=").Append(s.LapsOfFuel.Value.ToString("0.0", Inv)).Append("; ");
            if (s.LapsToGo.HasValue) sb.Append("lapsToGo=").Append(s.LapsToGo.Value).Append("; ");
            if (s.GapAheadSec.HasValue) sb.Append("ahead=").Append(s.GapAheadSec.Value.ToString("0.0", Inv)).Append("s; ");
            if (s.GapBehindSec.HasValue) sb.Append("behind=").Append(s.GapBehindSec.Value.ToString("0.0", Inv)).Append("s; ");
            sb.Append("inc=").Append(s.Incidents).Append("x; chair=").Append(s.ChairClass);
            return sb.ToString();
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            string topic = NormalizeTopic(a);
            string ans = Answer(topic, Capture());
            lock (gate) { lastTopic = topic; lastAnswer = ans; lastAtMs = NowMs(); }
            Log.W("engineer: [" + topic + "] " + ans);
            try { if (SpeakHook != null) SpeakHook(ans); } catch { }
            return true;
        }

        public static string AskJson(string q)
        {
            string topic = NormalizeTopic(q);
            EngineerSnapshot s = Capture();
            string ans = Answer(topic, s);
            lock (gate) { lastTopic = topic; lastAnswer = ans; lastAtMs = NowMs(); }
            return "{\"topic\":" + Json_.S(topic) + ",\"say\":" + Json_.S(ans) + ",\"connected\":" + (s.Connected ? "true" : "false") + "}";
        }

        public static string Json()
        {
            EngineerSnapshot s = Capture();
            string la, lt; long lat;
            lock (gate) { la = lastAnswer; lt = lastTopic; lat = lastAtMs; }
            StringBuilder sb = new StringBuilder(512);
            sb.Append("{\"connected\":").Append(s.Connected ? "true" : "false")
              .Append(",\"onTrack\":").Append(s.OnTrack ? "true" : "false")
              .Append(",\"official\":").Append(s.Official ? "true" : "false")
              .Append(",\"track\":").Append(Json_.S(s.Track))
              .Append(",\"car\":").Append(Json_.S(s.Car))
              .Append(",\"sessionType\":").Append(Json_.S(s.SessionType))
              .Append(",\"position\":").Append(s.Position)
              .Append(",\"fieldSize\":").Append(s.FieldSize)
              .Append(",\"lap\":").Append(s.Lap)
              .Append(",\"incidents\":").Append(s.Incidents)
              .Append(",\"incidentLimit\":").Append(s.IncidentLimit)
              .Append(",\"protestsReady\":").Append(s.ProtestsReady)
              .Append(",\"chairClass\":").Append(Json_.S(s.ChairClass))
              .Append(",\"fuelGal\":").Append(s.FuelGal.ToString("0.00", Inv))
              .Append(",\"fuelState\":").Append(Json_.S(s.FuelState))
              .Append(",\"lapsOfFuel\":").Append(s.LapsOfFuel.HasValue ? s.LapsOfFuel.Value.ToString("0.0", Inv) : "null")
              .Append(",\"lapsToGo\":").Append(s.LapsToGo.HasValue ? s.LapsToGo.Value.ToString(Inv) : "null")
              .Append(",\"stopsNeeded\":").Append(s.StopsNeeded.HasValue ? s.StopsNeeded.Value.ToString(Inv) : "null")
              .Append(",\"aheadName\":").Append(Json_.S(s.AheadName))
              .Append(",\"gapAhead\":").Append(s.GapAheadSec.HasValue ? s.GapAheadSec.Value.ToString("0.00", Inv) : "null")
              .Append(",\"behindName\":").Append(Json_.S(s.BehindName))
              .Append(",\"gapBehind\":").Append(s.GapBehindSec.HasValue ? s.GapBehindSec.Value.ToString("0.00", Inv) : "null")
              .Append(",\"lastLap\":").Append(s.LastLap > 0 ? s.LastLap.ToString("0.000", Inv) : "null")
              .Append(",\"bestLap\":").Append(s.BestLap > 0 ? s.BestLap.ToString("0.000", Inv) : "null")
              .Append(",\"liveDelta\":").Append(s.LiveDelta.ToString("0.000", Inv))
              .Append(",\"trackTempF\":").Append(s.TrackTempF.ToString("0.0", Inv))
              .Append(",\"brief\":").Append(Json_.S(Answer("status", s)))
              .Append(",\"fuelBrief\":").Append(Json_.S(Answer("fuel", s)))
              .Append(",\"lastTopic\":").Append(Json_.S(lt))
              .Append(",\"lastAnswer\":").Append(Json_.S(la))
              .Append(",\"lastAtMs\":").Append(lat)
              .Append("}");
            return sb.ToString();
        }

        static string FmtLap(double sec)
        {
            if (sec <= 0) return "";
            int m = (int)(sec / 60.0);
            double r = sec - m * 60.0;
            return m > 0 ? (m + ":" + r.ToString("00.0", Inv)) : r.ToString("0.0", Inv);
        }

        static long NowMs() { return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds; }
    }
}
