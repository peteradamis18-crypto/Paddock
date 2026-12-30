// Phase 5 + Wave 4 Live AI Race Engineer & In-Process Verified Pit Macros (dash\src\engineer.cs):
// Pulls live iRacing SDK telemetry, RaceLive (PCHIP gaps, 4-lap trends, catch laps, rejoin, sectors, penalties),
// Fuel.Live, weather/wetness, tire wear/temps, PitSvFlags/PitSvFuel, corner-safety state, electronics, and SensitHaptics.
//   GET  /api/engineer                -> legacy live race-engineer snapshot JSON
//   GET  /api/engineer/ask?q=<topic>  -> instant answer JSON (fuel | gaps | pace | incidents | haptics | status)
//   GET  /api/engineer/context        -> compact ~400-token rich telemetry context JSON for Pit Radio AI
//   POST /api/pit/macro               -> <5 ms in-process IRSDK_BROADCASTMSG pit commands + 120 ms verified readback
//   GET  /api/do?c=engineer&a=<topic> -> triggers answer and speaks it cleanly via Windows Speech
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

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

        // Win32 iRacing SDK broadcast for in-process <5 ms pit macros (irsdk_BroadcastPitCommand = 9)
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
        [DllImport("user32.dll")] static extern bool SendNotifyMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        static readonly IntPtr HWND_BROADCAST = new IntPtr(0xFFFF);
        static uint bcastMsg;

        // iRacing irsdk_PitCommandMode IDs
        const int PitCmdClear = 0;
        const int PitCmdWS = 1;
        const int PitCmdFuel = 2;
        const int PitCmdLF = 3;
        const int PitCmdRF = 4;
        const int PitCmdLR = 5;
        const int PitCmdRR = 6;
        const int PitCmdClearTires = 7;
        const int PitCmdFR = 8;
        const int PitCmdClearWS = 9;
        const int PitCmdClearFR = 10;
        const int PitCmdClearFuel = 11;

        // iRacing irsdk_PitSvFlags bits
        const int FlagLF = 0x01;
        const int FlagRF = 0x02;
        const int FlagLR = 0x04;
        const int FlagRR = 0x08;
        const int FlagAllTires = 0x0F;
        const int FlagFuel = 0x10;
        const int FlagWS = 0x20;
        const int FlagFR = 0x40;

        // Optional test overrides
        public static Func<EngineerSnapshot> TestSnapshot;
        public static Action<string> SpeakHook;
        public static Action<int, int, int> TestBcast;
        public static int PitVerifySleepMs = 120;
        public static int PitCmdSpacingMs = 25;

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
            double tc = f.TrackTempCrew();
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
                int idx = j.IndexOf("\"class\":\"", StringComparison.Ordinal);
                if (idx >= 0)
                {
                    int start = idx + 9;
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
                    sb.Append(" ").Append(TimeFmt.Time(s.GapAheadSec.Value)).Append(" seconds behind ").Append(string.IsNullOrEmpty(s.AheadName) ? "car ahead" : s.AheadName).Append(".");
                if (s.GapBehindSec.HasValue)
                    sb.Append(" ").Append(TimeFmt.Time(s.GapBehindSec.Value)).Append(" ahead of ").Append(string.IsNullOrEmpty(s.BehindName) ? "car behind" : s.BehindName).Append(".");
                return sb.ToString();
            }

            if (topic == "pace")
            {
                if (s.BestLap <= 0 && s.LastLap <= 0) return "No timed lap yet.";
                StringBuilder sb = new StringBuilder();
                if (s.LastLap > 0) sb.Append("Last ").Append(TimeFmt.Lap(s.LastLap));
                if (s.BestLap > 0) sb.Append(sb.Length > 0 ? ", best " : "Best ").Append(TimeFmt.Lap(s.BestLap));
                if (Math.Abs(s.LiveDelta) >= 0.005)
                {
                    sb.Append(", live delta ").Append(TimeFmt.Delta(s.LiveDelta));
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
            if (s.GapAheadSec.HasValue) sb.Append("ahead=").Append(TimeFmt.Time(s.GapAheadSec.Value)).Append("s; ");
            if (s.GapBehindSec.HasValue) sb.Append("behind=").Append(TimeFmt.Time(s.GapBehindSec.Value)).Append("s; ");
            sb.Append("inc=").Append(s.Incidents).Append("x; chair=").Append(s.ChairClass);
            return sb.ToString();
        }

        // ---------------- Wave 4: Rich ~400-token Live Telemetry Context (GET /api/engineer/context) ----------------
        public static string RichContextJson()
        {
            Frame f = Sdk.Latest;
            SdkSession ss = Sdk.Session;
            string chair = ReadChairClass();
            if (f == null || !f.Connected)
            {
                return "{\"connected\":false,\"onTrack\":false,\"straightSafe\":true,\"chairClass\":" + Json_.S(chair)
                     + ",\"protestsReady\":" + Protest.ReadyCount.ToString(Inv)
                     + ",\"units\":" + Json_.S(DisplayUnits.Current) + "}";
            }

            FrameScalars sc = f.ReadScalars();
            bool onTrack = f.Num("IsOnTrack") != 0;
            bool onPit = f.Num("OnPitRoad") != 0;
            bool inReplay = f.Num("IsReplayPlaying") != 0;
            bool straightSafe = f.StraightSafe();
            int me = (int)f.Num("PlayerCarIdx");
            if (me < 0 && ss != null) me = ss.PlayerIdx;

            string car = "", track = "", cfg = "", sessType = "";
            bool official = false;
            int incLimit = 0, field = 0, myPos = 0, myClassPos = 0;
            double tankL = 0;
            double? pitLossSec = null;
            if (ss != null)
            {
                official = ss.Official;
                track = string.IsNullOrEmpty(ss.Track) ? ss.TrackName : ss.Track;
                cfg = ss.Config ?? "";
                SdkSessionRow row = ss.For((int)f.Num("SessionNum"));
                sessType = row != null ? (row.Type ?? "") : (ss.Type ?? "");
                incLimit = ss.IncidentLimit;
                tankL = ss.FuelMaxL;
                SdkDriver md = ss.Driver(me);
                if (md != null) car = md.CarName ?? "";
                field = ss.Field(-1);
                try { pitLossSec = PitLoss.For(ss.Track, ss.Config); } catch { }
            }
            if (me >= 0)
            {
                myPos = (int)Sdk.NumAt(f, "CarIdxPosition", me);
                myClassPos = (int)Sdk.NumAt(f, "CarIdxClassPosition", me);
            }

            // Pull compact live RaceLive fields (rel with PCHIP gaps/trends/catch, sectors, rejoin, phase, penalty, tow, recent)
            // without dumping the full 40-car board so LLM context stays tight (~400 tokens).
            Dictionary<string, object> rl = null;
            string rejoinStr = "null";
            if (ss != null && me >= 0)
            {
                try
                {
                    string rawRl = RaceLive.Json(f, ss, me, pitLossSec, out rejoinStr);
                    if (!string.IsNullOrEmpty(rawRl))
                    {
                        string wrapped = "{" + (rawRl[0] == ',' ? rawRl.Substring(1) : rawRl) + "}";
                        rl = VoiceCore.Parse(wrapped) as Dictionary<string, object>;
                    }
                }
                catch { rl = null; }
            }

            FuelView fv = Fuel.Live.View();
            uint flags = unchecked((uint)(long)f.Num("SessionFlags"));
            double speedKmh = Sdk.Has(f, "Speed") ? Math.Max(0, f.Num("Speed") * 3.6) : 0;
            double lastLap = f.Num("LapLastLapTime");
            double bestLap = f.Num("LapBestLapTime");
            double liveDelta = f.Num("LapDeltaToSessionBestLap_OK") != 0 ? f.Num("LapDeltaToSessionBestLap") : 0;
            double timeRem = Sdk.Has(f, "SessionTimeRemain") ? f.Num("SessionTimeRemain") : -1;
            int lapsRem = Sdk.Has(f, "SessionLapsRemainEx") ? (int)f.Num("SessionLapsRemainEx") : 32767;

            StringBuilder sb = new StringBuilder(1600);
            sb.Append("{\"connected\":true")
              .Append(",\"onTrack\":").Append(onTrack ? "true" : "false")
              .Append(",\"onPitRoad\":").Append(onPit ? "true" : "false")
              .Append(",\"inReplay\":").Append(inReplay ? "true" : "false")
              .Append(",\"official\":").Append(official ? "true" : "false")
              .Append(",\"straightSafe\":").Append(straightSafe ? "true" : "false")
              .Append(",\"units\":").Append(Json_.S(DisplayUnits.Current))
              .Append(",\"car\":").Append(Json_.S(car))
              .Append(",\"track\":").Append(Json_.S(track))
              .Append(",\"sessionType\":").Append(Json_.S(sessType))
              .Append(",\"chairClass\":").Append(Json_.S(chair));

            // Race state
            sb.Append(",\"race\":{\"pos\":").Append(myPos)
              .Append(",\"classPos\":").Append(myClassPos)
              .Append(",\"field\":").Append(field)
              .Append(",\"lap\":").Append((int)f.Num("Lap"))
              .Append(",\"lapsRemain\":").Append(lapsRem < 32767 ? lapsRem.ToString(Inv) : "null")
              .Append(",\"timeRemainS\":").Append(timeRem >= 0 && timeRem < 86400 ? timeRem.ToString("0.0", Inv) : "null")
              .Append(",\"inc\":").Append((int)f.Num("PlayerCarMyIncidentCount"))
              .Append(",\"incLimit\":").Append(incLimit)
              .Append(",\"flag\":").Append(Json_.S(FlagLabel(flags)))
              .Append(",\"sessionFlags\":").Append(flags.ToString(Inv))
              .Append(",\"lastLap\":").Append(lastLap > 0 ? lastLap.ToString("0.000", Inv) : "null")
              .Append(",\"bestLap\":").Append(bestLap > 0 ? bestLap.ToString("0.000", Inv) : "null")
              .Append(",\"delta\":").Append(liveDelta.ToString("0.000", Inv))
              .Append(",\"pitLossS\":").Append(pitLossSec.HasValue ? pitLossSec.Value.ToString("0.0", Inv) : "null")
              .Append(",\"rejoinPos\":").Append(rejoinStr);

            if (rl != null)
            {
                AppendObjField(sb, "phase", rl, "phase");
                AppendObjField(sb, "pen", rl, "pen");
                AppendObjField(sb, "towS", rl, "towS");
                AppendObjField(sb, "pitsOpen", rl, "pitsOpen");
                AppendObjField(sb, "paceFlag", rl, "paceFlag");
                AppendObjField(sb, "grid", rl, "grid");
                AppendObjField(sb, "gained", rl, "gained");
                AppendObjField(sb, "recent", rl, "recent");
                AppendCompactRel(sb, rl);
                AppendCompactSectors(sb, rl);
            }
            sb.Append('}');

            // Fuel model
            sb.Append(",\"fuel\":{");
            if (fv != null)
            {
                sb.Append("\"state\":").Append(Json_.S(fv.State ?? "measuring"))
                  .Append(",\"levelL\":").Append(fv.Level.ToString("0.00", Inv))
                  .Append(",\"tankL\":").Append(tankL > 0 ? tankL.ToString("0.0", Inv) : "null")
                  .Append(",\"burnL\":").Append(N(fv.Burn, "0.00"))
                  .Append(",\"lapsOfFuel\":").Append(N(fv.LapsOfFuel, "0.0"))
                  .Append(",\"toGo\":").Append(fv.ToGo.HasValue ? fv.ToGo.Value.ToString(Inv) : "null")
                  .Append(",\"toEndL\":").Append(N(fv.ToEnd, "0.0"))
                  .Append(",\"spareLaps\":").Append(N(fv.Spare, "0.0"))
                  .Append(",\"marginLaps\":").Append(N(fv.Margin, "0.0"))
                  .Append(",\"saveL\":").Append(N(fv.Save, "0.00"))
                  .Append(",\"stops\":").Append(fv.Burn.HasValue && fv.ToGo.HasValue ? fv.Stops.ToString(Inv) : "null")
                  .Append(",\"stale\":").Append(fv.Stale ? "true" : "false");
                AppendWindowSummary(sb, fv.Window);
            }
            else
            {
                sb.Append("\"state\":\"measuring\",\"levelL\":").Append(f.Num("FuelLevel").ToString("0.00", Inv));
            }
            sb.Append('}');

            // Weather & wetness & time of day
            double tc = sc.TrackTempCrew;
            double ac = sc.AirTemp;
            sb.Append(",\"weather\":{\"trackC\":").Append(tc > 0 ? tc.ToString("0.1", Inv) : "null")
              .Append(",\"trackF\":").Append(tc > 0 ? (tc * 9.0 / 5.0 + 32.0).ToString("0.1", Inv) : "null")
              .Append(",\"airC\":").Append(ac > -50 && sc.HasWeather ? ac.ToString("0.1", Inv) : "null")
              .Append(",\"rainPct\":").Append(sc.HasWeather ? ((int)Math.Round(sc.Precipitation * 100.0)).ToString(Inv) : "null")
              .Append(",\"wetness\":").Append(sc.TrackWetness)
              .Append(",\"wetnessLabel\":").Append(Json_.S(WetnessLabel(sc.TrackWetness)))
              .Append(",\"declaredWet\":").Append(sc.WeatherDeclaredWet ? "true" : "false")
              .Append(",\"timeOfDayS\":").Append(sc.HasTimeOfDay ? ((int)Math.Round(sc.SessionTimeOfDay)).ToString(Inv) : "null")
              .Append('}');

            // Tires: live 60 Hz surface temps (L/M/R) & live hot pressures as primary live channels;
            // carcass temps and tread wear only update in iRacing at the last pit stop (marked lastPitStopOnly: true).
            bool hasSurf = Sdk.Has(f, "LFtempM") || Sdk.Has(f, "RFtempM") || Sdk.Has(f, "LRtempM") || Sdk.Has(f, "RRtempM");
            bool hasPress = Sdk.Has(f, "LFpressure") || Sdk.Has(f, "RFpressure") || Sdk.Has(f, "LRpressure") || Sdk.Has(f, "RRpressure");
            sb.Append(",\"tires\":{\"surfaceTempC\":");
            if (hasSurf)
            {
                sb.Append("{\"lf\":{\"l\":").Append(f.Num("LFtempL").ToString("0.0", Inv)).Append(",\"m\":").Append(f.Num("LFtempM").ToString("0.0", Inv)).Append(",\"r\":").Append(f.Num("LFtempR").ToString("0.0", Inv))
                  .Append("},\"rf\":{\"l\":").Append(f.Num("RFtempL").ToString("0.0", Inv)).Append(",\"m\":").Append(f.Num("RFtempM").ToString("0.0", Inv)).Append(",\"r\":").Append(f.Num("RFtempR").ToString("0.0", Inv))
                  .Append("},\"lr\":{\"l\":").Append(f.Num("LRtempL").ToString("0.0", Inv)).Append(",\"m\":").Append(f.Num("LRtempM").ToString("0.0", Inv)).Append(",\"r\":").Append(f.Num("LRtempR").ToString("0.0", Inv))
                  .Append("},\"rr\":{\"l\":").Append(f.Num("RRtempL").ToString("0.0", Inv)).Append(",\"m\":").Append(f.Num("RRtempM").ToString("0.0", Inv)).Append(",\"r\":").Append(f.Num("RRtempR").ToString("0.0", Inv)).Append("}}");
            }
            else sb.Append("null");
            sb.Append(",\"pressurePsi\":");
            if (hasPress)
            {
                const double k2p = 0.1450377;
                sb.Append("{\"lf\":").Append((f.Num("LFpressure") * k2p).ToString("0.1", Inv))
                  .Append(",\"rf\":").Append((f.Num("RFpressure") * k2p).ToString("0.1", Inv))
                  .Append(",\"lr\":").Append((f.Num("LRpressure") * k2p).ToString("0.1", Inv))
                  .Append(",\"rr\":").Append((f.Num("RRpressure") * k2p).ToString("0.1", Inv)).Append('}');
            }
            else sb.Append("null");
            sb.Append(",\"pressureKpa\":");
            if (hasPress)
            {
                sb.Append("{\"lf\":").Append(f.Num("LFpressure").ToString("0.1", Inv))
                  .Append(",\"rf\":").Append(f.Num("RFpressure").ToString("0.1", Inv))
                  .Append(",\"lr\":").Append(f.Num("LRpressure").ToString("0.1", Inv))
                  .Append(",\"rr\":").Append(f.Num("RRpressure").ToString("0.1", Inv)).Append('}');
            }
            else sb.Append("null");
            sb.Append(",\"tempC\":");
            if (hasSurf)
            {
                sb.Append("{\"lf\":").Append(f.Num("LFtempM").ToString("0.0", Inv))
                  .Append(",\"rf\":").Append(f.Num("RFtempM").ToString("0.0", Inv))
                  .Append(",\"lr\":").Append(f.Num("LRtempM").ToString("0.0", Inv))
                  .Append(",\"rr\":").Append(f.Num("RRtempM").ToString("0.0", Inv)).Append('}');
            }
            else sb.Append("null");
            sb.Append(",\"carcassTempC\":");
            if (sc.HasTireTemp)
            {
                sb.Append("{\"lastPitStopOnly\":true,\"lf\":").Append(sc.LFtempCM.ToString("0.0", Inv))
                  .Append(",\"rf\":").Append(sc.RFtempCM.ToString("0.0", Inv))
                  .Append(",\"lr\":").Append(sc.LRtempCM.ToString("0.0", Inv))
                  .Append(",\"rr\":").Append(sc.RRtempCM.ToString("0.0", Inv)).Append('}');
            }
            else sb.Append("null");
            sb.Append(",\"wearPct\":");
            if (sc.HasTireWear)
            {
                sb.Append("{\"lastPitStopOnly\":true,\"lf\":").Append(Math.Round(sc.LFwearM * 100.0, 1).ToString("0.0", Inv))
                  .Append(",\"rf\":").Append(Math.Round(sc.RFwearM * 100.0, 1).ToString("0.0", Inv))
                  .Append(",\"lr\":").Append(Math.Round(sc.LRwearM * 100.0, 1).ToString("0.0", Inv))
                  .Append(",\"rr\":").Append(Math.Round(sc.RRwearM * 100.0, 1).ToString("0.0", Inv)).Append('}');
            }
            else sb.Append("null");
            sb.Append('}');

            // Live Pit Service state (null when PitSv channels are absent instead of fake all-false flags)
            if (!sc.HasPitSv)
            {
                sb.Append(",\"pitService\":null");
            }
            else
            {
                int pf = sc.PitSvFlags;
                sb.Append(",\"pitService\":{\"flags\":").Append(pf)
                  .Append(",\"fuelL\":").Append(sc.PitSvFuel.ToString("0.0", Inv))
                  .Append(",\"fuel\":").Append((pf & FlagFuel) != 0 ? "true" : "false")
                  .Append(",\"lf\":").Append((pf & FlagLF) != 0 ? "true" : "false")
                  .Append(",\"rf\":").Append((pf & FlagRF) != 0 ? "true" : "false")
                  .Append(",\"lr\":").Append((pf & FlagLR) != 0 ? "true" : "false")
                  .Append(",\"rr\":").Append((pf & FlagRR) != 0 ? "true" : "false")
                  .Append(",\"allTires\":").Append((pf & FlagAllTires) == FlagAllTires ? "true" : "false")
                  .Append(",\"ws\":").Append((pf & FlagWS) != 0 ? "true" : "false")
                  .Append(",\"fr\":").Append((pf & FlagFR) != 0 ? "true" : "false")
                  .Append('}');
            }

            // Driving & corner-safety state
            sb.Append(",\"driving\":{\"straightSafe\":").Append(straightSafe ? "true" : "false")
              .Append(",\"speedKmh\":").Append(speedKmh.ToString("0.0", Inv))
              .Append(",\"steerRad\":").Append(sc.SteeringWheelAngle.ToString("0.000", Inv))
              .Append(",\"latG\":").Append((sc.LatAccel / 9.80665).ToString("0.00", Inv))
              .Append(",\"brake\":").Append(sc.Brake.ToString("0.00", Inv))
              .Append('}');

            // Car electronics (in-car adjustments)
            sb.Append(",\"electronics\":{\"tc1\":").Append(OptNum(f, "dcTractionControl", "0.#"))
              .Append(",\"tc2\":").Append(OptNum(f, "dcTractionControl2", "0.#"))
              .Append(",\"abs\":").Append(OptNum(f, "dcABS", "0.#"))
              .Append(",\"brakeBias\":").Append(OptNum(f, "dcBrakeBias", "0.0#"))
              .Append('}');

            sb.Append('}');
            return sb.ToString();
        }

        // ---------------- Wave 4: In-Process Verified Pit Macros (POST /api/pit/macro) ----------------
        // Executes IRSDK_BROADCASTMSG (msg=9) directly in-process in <5 ms, sleeps 120 ms, reads back
        // PitSvFlags & PitSvFuel from live iRacing shared memory, and returns verified status JSON.
        public static string ExecutePitMacro(string jsonBody)
        {
            Dictionary<string, object> req = VoiceCore.Parse(jsonBody ?? "{}") as Dictionary<string, object>;
            if (req == null)
                return PitMacroResult(false, false, new List<string>(), 0, 0, "Invalid JSON payload.");

            Frame live = Sdk.Latest;
            bool mockMode = TestBcast != null;
            if (!mockMode && (live == null || !live.Connected))
                return PitMacroResult(false, false, new List<string>(), 0, 0, "No active iRacing session.");
            if (!mockMode && live.Num("IsOnTrack") == 0)
                return PitMacroResult(false, false, new List<string>(), live.PitSvFlags(), live.PitSvFuel(), "iRacing only accepts pit commands while in the car.");

            List<string> applied = new List<string>();
            List<int[]> cmds = new List<int[]>();
            bool? expectLF = null, expectRF = null, expectLR = null, expectRR = null;
            bool? expectFuel = null, expectWS = null, expectFR = null;
            int? expectFuelL = null;

            // 1. Clear all first if requested
            bool doClear = GetBool(req, "clear", false);
            if (doClear)
            {
                cmds.Add(new int[] { PitCmdClear, 0 });
                applied.Add("clear");
                expectLF = false; expectRF = false; expectLR = false; expectRR = false;
                expectFuel = false; expectWS = false; expectFR = false; expectFuelL = 0;
            }

            // 2. Tires (group string / bool / list + individual lf/rf/lr/rr overrides)
            object tiresObj;
            if (TryGet(req, out tiresObj, "tires", "tyres"))
            {
                if (tiresObj is bool)
                {
                    if ((bool)tiresObj)
                    {
                        cmds.Add(new int[] { PitCmdLF, 0 }); cmds.Add(new int[] { PitCmdRF, 0 }); cmds.Add(new int[] { PitCmdLR, 0 }); cmds.Add(new int[] { PitCmdRR, 0 });
                        applied.Add("tires:all");
                        expectLF = true; expectRF = true; expectLR = true; expectRR = true;
                    }
                    else
                    {
                        cmds.Add(new int[] { PitCmdClearTires, 0 });
                        applied.Add("tires:clear");
                        expectLF = false; expectRF = false; expectLR = false; expectRR = false;
                    }
                }
                else if (tiresObj is string)
                {
                    string ts = ((string)tiresObj).Trim().ToLowerInvariant();
                    if (ts == "all" || ts == "four" || ts == "4")
                    {
                        cmds.Add(new int[] { PitCmdLF, 0 }); cmds.Add(new int[] { PitCmdRF, 0 }); cmds.Add(new int[] { PitCmdLR, 0 }); cmds.Add(new int[] { PitCmdRR, 0 });
                        applied.Add("tires:all");
                        expectLF = true; expectRF = true; expectLR = true; expectRR = true;
                    }
                    else if (ts == "none" || ts == "clear" || ts == "off" || ts == "0")
                    {
                        cmds.Add(new int[] { PitCmdClearTires, 0 });
                        applied.Add("tires:clear");
                        expectLF = false; expectRF = false; expectLR = false; expectRR = false;
                    }
                    else if (ts == "left" || ts == "lefts")
                    {
                        cmds.Add(new int[] { PitCmdClearTires, 0 }); cmds.Add(new int[] { PitCmdLF, 0 }); cmds.Add(new int[] { PitCmdLR, 0 });
                        applied.Add("tires:left");
                        expectLF = true; expectRF = false; expectLR = true; expectRR = false;
                    }
                    else if (ts == "right" || ts == "rights")
                    {
                        cmds.Add(new int[] { PitCmdClearTires, 0 }); cmds.Add(new int[] { PitCmdRF, 0 }); cmds.Add(new int[] { PitCmdRR, 0 });
                        applied.Add("tires:right");
                        expectLF = false; expectRF = true; expectLR = false; expectRR = true;
                    }
                    else if (ts == "front" || ts == "fronts")
                    {
                        cmds.Add(new int[] { PitCmdClearTires, 0 }); cmds.Add(new int[] { PitCmdLF, 0 }); cmds.Add(new int[] { PitCmdRF, 0 });
                        applied.Add("tires:fronts");
                        expectLF = true; expectRF = true; expectLR = false; expectRR = false;
                    }
                    else if (ts == "rear" || ts == "rears")
                    {
                        cmds.Add(new int[] { PitCmdClearTires, 0 }); cmds.Add(new int[] { PitCmdLR, 0 }); cmds.Add(new int[] { PitCmdRR, 0 });
                        applied.Add("tires:rears");
                        expectLF = false; expectRF = false; expectLR = true; expectRR = true;
                    }
                }
                else if (tiresObj is List<object>)
                {
                    List<object> tl = (List<object>)tiresObj;
                    cmds.Add(new int[] { PitCmdClearTires, 0 });
                    expectLF = false; expectRF = false; expectLR = false; expectRR = false;
                    foreach (object item in tl)
                    {
                        string k = (item == null ? "" : item.ToString()).Trim().ToLowerInvariant();
                        if (k == "lf") { cmds.Add(new int[] { PitCmdLF, 0 }); applied.Add("lf"); expectLF = true; }
                        else if (k == "rf") { cmds.Add(new int[] { PitCmdRF, 0 }); applied.Add("rf"); expectRF = true; }
                        else if (k == "lr") { cmds.Add(new int[] { PitCmdLR, 0 }); applied.Add("lr"); expectLR = true; }
                        else if (k == "rr") { cmds.Add(new int[] { PitCmdRR, 0 }); applied.Add("rr"); expectRR = true; }
                    }
                }
            }

            if (GetBool(req, "lf", false)) { cmds.Add(new int[] { PitCmdLF, 0 }); applied.Add("lf"); expectLF = true; }
            if (GetBool(req, "rf", false)) { cmds.Add(new int[] { PitCmdRF, 0 }); applied.Add("rf"); expectRF = true; }
            if (GetBool(req, "lr", false)) { cmds.Add(new int[] { PitCmdLR, 0 }); applied.Add("lr"); expectLR = true; }
            if (GetBool(req, "rr", false)) { cmds.Add(new int[] { PitCmdRR, 0 }); applied.Add("rr"); expectRR = true; }

            // 3. Fuel (explicit liters, gallons, boolean off/fill, or fuelMode="to_end" / "auto")
            object fuelModeObj;
            bool fuelHandled = false;
            if (TryGet(req, out fuelModeObj, "fuelMode", "fuel_mode") && fuelModeObj is string)
            {
                string fm = ((string)fuelModeObj).Trim().ToLowerInvariant();
                if (fm == "none" || fm == "clear" || fm == "off")
                {
                    cmds.Add(new int[] { PitCmdClearFuel, 0 });
                    applied.Add("fuel:clear");
                    expectFuel = false; expectFuelL = 0; fuelHandled = true;
                }
                else if (fm == "full" || fm == "max")
                {
                    SdkSession ss = Sdk.Session;
                    int fullL = ss != null && ss.FuelMaxL > 1 ? (int)Math.Ceiling(ss.FuelMaxL) : 0;
                    cmds.Add(new int[] { PitCmdFuel, fullL });
                    applied.Add(fullL > 0 ? ("fuel:" + fullL + "L") : "fuel:full");
                    expectFuel = true; if (fullL > 0) expectFuelL = fullL;
                    fuelHandled = true;
                }
                else if (fm == "auto" || fm == "to_end" || fm == "finish")
                {
                    FuelView fv = Fuel.Live.View();
                    // P0-4: NEVER clear fuel when burn is unmeasured! Refuse cleanly before sending any commands.
                    if (fv == null || !fv.ToEnd.HasValue)
                    {
                        int curFlags = live != null && live.Connected ? live.PitSvFlags() : 0;
                        double curFuel = live != null && live.Connected ? live.PitSvFuel() : 0;
                        return PitMacroResult(false, false, new List<string>(), curFlags, curFuel, "Refused: fuel burn not yet measured.", "fuel burn not yet measured");
                    }
                    double rawNeed = fv.ToEnd.Value;
                    if (rawNeed <= 0)
                    {
                        cmds.Add(new int[] { PitCmdClearFuel, 0 });
                        applied.Add("fuel:clear");
                        expectFuel = false; expectFuelL = 0;
                    }
                    else
                    {
                        double needL = Math.Ceiling(rawNeed);
                        SdkSession ss = Sdk.Session;
                        int addL = (int)Math.Max(1, needL);
                        if (ss != null && ss.FuelMaxL > 1 && addL > (int)Math.Ceiling(ss.FuelMaxL)) addL = (int)Math.Ceiling(ss.FuelMaxL);
                        cmds.Add(new int[] { PitCmdFuel, addL });
                        applied.Add("fuel:" + addL + "L");
                        expectFuel = true; expectFuelL = addL;
                    }
                    fuelHandled = true;
                }
            }

            if (!fuelHandled)
            {
                object fuelObj;
                double? liters = null;
                if (TryGet(req, out fuelObj, "fuelL", "fuel_l", "fuelLiters", "fuel_liters"))
                {
                    if (fuelObj is double) liters = (double)fuelObj;
                    else if (fuelObj is bool && !(bool)fuelObj) liters = 0;
                }
                else if (TryGet(req, out fuelObj, "fuelGal", "fuel_gal", "fuelGallons"))
                {
                    if (fuelObj is double) liters = ((double)fuelObj) * 3.785411784;
                }
                else if (TryGet(req, out fuelObj, "fuel"))
                {
                    if (fuelObj is double) liters = (double)fuelObj;
                    else if (fuelObj is bool)
                    {
                        if (!(bool)fuelObj) liters = 0;
                        else { cmds.Add(new int[] { PitCmdFuel, 0 }); applied.Add("fuel:on"); expectFuel = true; fuelHandled = true; }
                    }
                }

                if (!fuelHandled && liters.HasValue)
                {
                    int addL = (int)Math.Round(liters.Value);
                    if (addL <= 0)
                    {
                        cmds.Add(new int[] { PitCmdClearFuel, 0 });
                        applied.Add("fuel:clear");
                        expectFuel = false; expectFuelL = 0;
                    }
                    else
                    {
                        cmds.Add(new int[] { PitCmdFuel, addL });
                        applied.Add("fuel:" + addL + "L");
                        expectFuel = true; expectFuelL = addL;
                    }
                }
            }

            // 4. Windshield tearoff (ws)
            object wsObj;
            if (TryGet(req, out wsObj, "ws", "windshield", "tearoff") && wsObj is bool)
            {
                if ((bool)wsObj) { cmds.Add(new int[] { PitCmdWS, 0 }); applied.Add("ws:on"); expectWS = true; }
                else { cmds.Add(new int[] { PitCmdClearWS, 0 }); applied.Add("ws:clear"); expectWS = false; }
            }

            // 5. Fast repair (fr)
            object frObj;
            if (TryGet(req, out frObj, "fr", "fastRepair", "fast_repair") && frObj is bool)
            {
                if ((bool)frObj) { cmds.Add(new int[] { PitCmdFR, 0 }); applied.Add("fr:on"); expectFR = true; }
                else { cmds.Add(new int[] { PitCmdClearFR, 0 }); applied.Add("fr:clear"); expectFR = false; }
            }

            if (applied.Count == 0)
                return PitMacroResult(false, false, applied, live != null ? live.PitSvFlags() : 0, live != null ? live.PitSvFuel() : 0, "No recognized pit commands in request.");

            // Dispatch multi-command broadcasts with 25 ms spacing, verify after 120 ms, and retry once if readback fails
            DispatchPitCmds(cmds, mockMode);
            if (PitVerifySleepMs > 0) Thread.Sleep(PitVerifySleepMs);
            int pitFlags; double pitFuelL;
            bool verified = VerifyPitReadback(expectLF, expectRF, expectLR, expectRR, expectWS, expectFR, expectFuel, expectFuelL, mockMode, out pitFlags, out pitFuelL);
            if (!verified && !mockMode)
            {
                Log.W("pit macro: readback mismatch, retrying once (" + string.Join(", ", applied.ToArray()) + ")");
                DispatchPitCmds(cmds, false);
                if (PitVerifySleepMs > 0) Thread.Sleep(PitVerifySleepMs);
                verified = VerifyPitReadback(expectLF, expectRF, expectLR, expectRR, expectWS, expectFR, expectFuel, expectFuelL, false, out pitFlags, out pitFuelL);
            }

            string msg = (verified ? "Verified: " : "Sent (unverified): ") + string.Join(", ", applied.ToArray())
                       + " (pitFuel=" + pitFuelL.ToString("0.0", Inv) + "L, flags=0x" + pitFlags.ToString("X", Inv) + ")";
            Log.W("pit macro: " + msg);
            return PitMacroResult(true, verified, applied, pitFlags, pitFuelL, msg);
        }

        static void DispatchPitCmds(List<int[]> cmds, bool mockMode)
        {
            for (int i = 0; i < cmds.Count; i++)
            {
                if (i > 0 && PitCmdSpacingMs > 0 && (!mockMode || PitVerifySleepMs > 0))
                    Thread.Sleep(PitCmdSpacingMs);
                SendPitCmd(cmds[i][0], cmds[i][1]);
            }
        }

        static bool VerifyPitReadback(
            bool? expectLF, bool? expectRF, bool? expectLR, bool? expectRR,
            bool? expectWS, bool? expectFR, bool? expectFuel, int? expectFuelL,
            bool mockMode, out int pitFlags, out double pitFuelL)
        {
            Frame after = Sdk.Latest;
            pitFlags = after != null && after.Connected ? after.PitSvFlags() : 0;
            pitFuelL = after != null && after.Connected ? after.PitSvFuel() : 0;
            if (after != null && after.Connected && Sdk.Has(after, "PitSvFlags"))
            {
                if (expectLF.HasValue && (((pitFlags & FlagLF) != 0) != expectLF.Value)) return false;
                if (expectRF.HasValue && (((pitFlags & FlagRF) != 0) != expectRF.Value)) return false;
                if (expectLR.HasValue && (((pitFlags & FlagLR) != 0) != expectLR.Value)) return false;
                if (expectRR.HasValue && (((pitFlags & FlagRR) != 0) != expectRR.Value)) return false;
                if (expectWS.HasValue && (((pitFlags & FlagWS) != 0) != expectWS.Value)) return false;
                if (expectFR.HasValue && (((pitFlags & FlagFR) != 0) != expectFR.Value)) return false;
                if (expectFuel.HasValue)
                {
                    if (((pitFlags & FlagFuel) != 0) != expectFuel.Value) return false;
                    if (expectFuel.Value && expectFuelL.HasValue && expectFuelL.Value > 0)
                    {
                        double tank = Sdk.Session != null ? Sdk.Session.FuelMaxL : 0;
                        bool tankClamped = tank > 1 && pitFuelL >= tank - 1.5 && expectFuelL.Value >= tank - 1.5;
                        if (Math.Abs(pitFuelL - expectFuelL.Value) > 2.5 && !tankClamped) return false;
                    }
                }
                return true;
            }
            return mockMode;
        }

        // Convenience HTTP body reader for 1-line wiring in irdash.cs POST /api/pit/macro
        public static string HandlePitMacroHttp(NetworkStream s, Dictionary<string, string> hdr)
        {
            string cl = "";
            if (hdr != null) hdr.TryGetValue("Content-Length", out cl);
            long len;
            if (!long.TryParse((cl ?? "").Trim(), NumberStyles.Integer, Inv, out len) || len < 0 || len > 16384)
                return ExecutePitMacro("{}");
            if (len == 0) return ExecutePitMacro("{}");
            byte[] buf = new byte[len];
            int got = 0;
            try
            {
                while (got < len)
                {
                    int n = s.Read(buf, got, (int)(len - got));
                    if (n <= 0) break;
                    got += n;
                }
            }
            catch (IOException) { }
            return ExecutePitMacro(Encoding.UTF8.GetString(buf, 0, got));
        }

        static void SendPitCmd(int cmd, int val)
        {
            if (TestBcast != null) { TestBcast(9, cmd, val); return; }
            if (Sdk.Pretend) return;
            if (bcastMsg == 0) bcastMsg = RegisterWindowMessage("IRSDK_BROADCASTMSG");
            if (bcastMsg == 0) return;
            IntPtr w = new IntPtr((int)(((ushort)9) | ((uint)(ushort)cmd << 16)));
            SendNotifyMessage(HWND_BROADCAST, bcastMsg, w, new IntPtr(val));
        }

        static string PitMacroResult(bool ok, bool verified, List<string> applied, int pitFlags, double pitFuelL, string msg)
        {
            return PitMacroResult(ok, verified, applied, pitFlags, pitFuelL, msg, null);
        }

        static string PitMacroResult(bool ok, bool verified, List<string> applied, int pitFlags, double pitFuelL, string msg, string reason)
        {
            StringBuilder sb = new StringBuilder(256);
            sb.Append("{\"ok\":").Append(ok ? "true" : "false")
              .Append(",\"verified\":").Append(verified ? "true" : "false")
              .Append(",\"applied\":[");
            for (int i = 0; i < applied.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append(Json_.S(applied[i]));
            }
            sb.Append("],\"pitFlags\":").Append(pitFlags)
              .Append(",\"pitFuelL\":").Append(pitFuelL.ToString("0.0", Inv))
              .Append(",\"message\":").Append(Json_.S(msg));
            if (!string.IsNullOrEmpty(reason)) sb.Append(",\"reason\":").Append(Json_.S(reason));
            sb.Append('}');
            return sb.ToString();
        }

        // ---------------- RichContextJson helpers ----------------
        static string N(double? v, string fmt)
        {
            return v.HasValue && !double.IsNaN(v.Value) && !double.IsInfinity(v.Value) ? v.Value.ToString(fmt, Inv) : "null";
        }

        static string OptNum(Frame f, string name, string fmt)
        {
            if (!Sdk.Has(f, name)) return "null";
            double v = f.Num(name);
            return double.IsNaN(v) || double.IsInfinity(v) ? "null" : v.ToString(fmt, Inv);
        }

        static string FlagLabel(uint flags)
        {
            if ((flags & 0x20000) != 0) return "dq";
            if ((flags & 0x10000) != 0) return "black";
            if ((flags & 0x100000) != 0) return "meatball";
            if ((flags & 0x80000) != 0) return "slowdown";
            if ((flags & 0x1) != 0) return "checkered";
            if ((flags & 0x10) != 0) return "red";
            if ((flags & 0xC000) != 0) return "caution";
            if ((flags & 0x148) != 0) return "yellow";
            if ((flags & 0x20) != 0) return "blue";
            if ((flags & 0x2) != 0) return "white";
            if ((flags & 0x80000004) != 0) return "green";
            return "clear";
        }

        static string WetnessLabel(int w)
        {
            switch (w)
            {
                case 0: return "dry";
                case 1: return "mostly_dry";
                case 2: return "very_lightly_wet";
                case 3: return "lightly_wet";
                case 4: return "moderately_wet";
                case 5: return "very_wet";
                case 6: return "extremely_wet";
                default: return "dry";
            }
        }

        static void AppendWindowSummary(StringBuilder sb, string[] win)
        {
            if (win == null || win.Length == 0) { sb.Append(",\"window\":null"); return; }
            int firstGreen = -1, lastGreen = -1, firstRed = -1;
            for (int i = 0; i < win.Length; i++)
            {
                if (win[i] == "green") { if (firstGreen < 0) firstGreen = i + 1; lastGreen = i + 1; }
                else if (win[i] == "red" && firstRed < 0) firstRed = i + 1;
            }
            sb.Append(",\"window\":{\"openNow\":").Append(firstGreen == 1 ? "true" : "false")
              .Append(",\"firstGreenInLaps\":").Append(firstGreen > 0 ? firstGreen.ToString(Inv) : "null")
              .Append(",\"lastGreenInLaps\":").Append(lastGreen > 0 ? lastGreen.ToString(Inv) : "null")
              .Append(",\"dryInLaps\":").Append(firstRed > 0 ? firstRed.ToString(Inv) : "null").Append('}');
        }

        static void AppendObjField(StringBuilder sb, string outKey, Dictionary<string, object> src, string srcKey)
        {
            object v;
            if (src == null || !src.TryGetValue(srcKey, out v) || v == null) return;
            sb.Append(",\"").Append(outKey).Append("\":");
            AppendJsonValue(sb, v);
        }

        static void AppendCompactRel(StringBuilder sb, Dictionary<string, object> rl)
        {
            object ro;
            if (!rl.TryGetValue("rel", out ro) || !(ro is List<object>)) return;
            List<object> list = (List<object>)ro;
            sb.Append(",\"rel\":[");
            bool first = true;
            foreach (object o in list)
            {
                Dictionary<string, object> r = o as Dictionary<string, object>;
                if (r == null) continue;
                if (!first) sb.Append(',');
                first = false;
                sb.Append('{');
                bool f2 = true;
                string[] keys = { "p", "name", "num", "gap", "lap", "last", "chip", "trend", "catch", "me" };
                for (int i = 0; i < keys.Length; i++)
                {
                    object v;
                    if (!r.TryGetValue(keys[i], out v) || v == null) continue;
                    if (!f2) sb.Append(',');
                    f2 = false;
                    sb.Append('"').Append(keys[i]).Append("\":");
                    AppendJsonValue(sb, v);
                }
                sb.Append('}');
            }
            sb.Append(']');
        }

        static void AppendCompactSectors(StringBuilder sb, Dictionary<string, object> rl)
        {
            object so;
            if (!rl.TryGetValue("sectors", out so) || !(so is Dictionary<string, object>)) return;
            Dictionary<string, object> s = (Dictionary<string, object>)so;
            sb.Append(",\"sectors\":{");
            bool first = true;
            string[] keys = { "cur", "last", "best", "fast" };
            for (int i = 0; i < keys.Length; i++)
            {
                object v;
                if (!s.TryGetValue(keys[i], out v) || v == null) continue;
                if (!first) sb.Append(',');
                first = false;
                sb.Append('"').Append(keys[i]).Append("\":");
                AppendJsonValue(sb, v);
            }
            sb.Append('}');
        }

        static void AppendJsonValue(StringBuilder sb, object v)
        {
            if (v == null) { sb.Append("null"); return; }
            if (v is bool) { sb.Append(((bool)v) ? "true" : "false"); return; }
            if (v is double)
            {
                double d = (double)v;
                if (double.IsNaN(d) || double.IsInfinity(d)) sb.Append("null");
                else if (Math.Abs(d - Math.Round(d)) < 1e-9 && Math.Abs(d) < 1e12) sb.Append(((long)Math.Round(d)).ToString(Inv));
                else sb.Append(d.ToString("0.###", Inv));
                return;
            }
            if (v is string) { sb.Append(Json_.S((string)v)); return; }
            List<object> list = v as List<object>;
            if (list != null)
            {
                sb.Append('[');
                for (int i = 0; i < list.Count; i++) { if (i > 0) sb.Append(','); AppendJsonValue(sb, list[i]); }
                sb.Append(']');
                return;
            }
            Dictionary<string, object> dict = v as Dictionary<string, object>;
            if (dict != null)
            {
                sb.Append('{');
                bool first = true;
                foreach (KeyValuePair<string, object> kv in dict)
                {
                    if (!first) sb.Append(',');
                    first = false;
                    sb.Append(Json_.S(kv.Key)).Append(':');
                    AppendJsonValue(sb, kv.Value);
                }
                sb.Append('}');
                return;
            }
            sb.Append(Json_.S(v.ToString()));
        }

        static bool TryGet(Dictionary<string, object> d, out object val, params string[] keys)
        {
            val = null;
            if (d == null) return false;
            for (int i = 0; i < keys.Length; i++)
                if (d.TryGetValue(keys[i], out val) && val != null) return true;
            return false;
        }

        static bool GetBool(Dictionary<string, object> d, string key, bool def)
        {
            object v;
            if (d == null || !d.TryGetValue(key, out v) || v == null) return def;
            if (v is bool) return (bool)v;
            if (v is double) return Math.Abs((double)v) > 1e-9;
            string s = v.ToString().Trim().ToLowerInvariant();
            return s == "true" || s == "1" || s == "yes" || s == "on";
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
              .Append(",\"gapAhead\":").Append(s.GapAheadSec.HasValue ? s.GapAheadSec.Value.ToString("0.000", Inv) : "null")
              .Append(",\"behindName\":").Append(Json_.S(s.BehindName))
              .Append(",\"gapBehind\":").Append(s.GapBehindSec.HasValue ? s.GapBehindSec.Value.ToString("0.000", Inv) : "null")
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

        static long NowMs() { return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds; }
    }
}
