// Multi-Camera "TV Director" Replay Engine V2 (dash\src\tvdirector.cs):
// Programmatically switches iRacing replay cameras (Chopper -> TV1 -> Chase -> Cockpit) using iRacing's official
// Win32 IRSDK_BROADCASTMSG protocol:
//   - CamSwitchNum (msg 1, CarNumberRaw, Pack(groupNum, camNum)) — exact car targeting matching replay.cs
//   - CamSetState  (msg 2, UiHidden | ~AutoShot)                — cleanly hides replay UI & stops AutoShot during shoots
//   - ReplaySearchSessionTime (msg 12, sessionNum, timeMs)      — seeks replay directly to top Race Story timestamps
//   - ReplaySetPlaySpeed (msg 3, 1, 0)                          — starts smooth 1x playback at each storyboard beat
// HTTP routes:
//   GET /api/director                     -> current status + discovered camera groups + storyboard progress
//   GET /api/do?c=tvdir&a=shoot           -> runs 4-angle broadcast director cut sequence on live replay
//   GET /api/do?c=tvdir&a=shoot:<raceId>  -> runs storyboard shoot across top Race Story timestamps for <raceId>
//   GET /api/do?c=tvdir&a=cam:<GroupName> -> instant camera cut by group name (Chopper, TV1, TV2, Chase, Cockpit, ...)
//   GET /api/do?c=tvdir&a=ui:hide|show    -> toggle replay UI visibility cleanly
//   GET /api/do?c=tvdir&a=stop            -> stop active director sequence & restore replay UI
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace IRDash
{
    static class TvDirector
    {
        static readonly object gate = new object();
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static volatile bool directing;
        static volatile bool cancelReq;
        static string lastShot = "idle";
        static string activeGroupName = "";
        static string activeRaceId = "";
        static int activeShotIdx;
        static int activeShotTotal;
        static uint broadcastMsg;

        // IRSDK BroadcastMessage constants (matching replay.cs)
        const int BroadcastCamSwitchPos = 0;
        const int BroadcastCamSwitchNum = 1;
        const int BroadcastCamSetState = 2;
        const int BroadcastReplaySetPlaySpeed = 3;
        const int BroadcastReplaySearchSessionTime = 12;

        // CamCameraState flags (matching replay.cs)
        const int UiHidden = 0x08;
        const int AutoShot = 0x10;
        const int Settable = 0x1FC;

        static readonly IntPtr HWND_BROADCAST = new IntPtr(0xFFFF);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern uint RegisterWindowMessage(string lpString);

        [DllImport("user32.dll")]
        static extern bool SendNotifyMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

        sealed class CamGroup
        {
            public int Num;
            public string Name = "";
            public bool Scenic;
            public int Count;
        }

        sealed class StoryBeat
        {
            public double SessionSec;
            public string Label = "";
            public string[] CamPrefs;
            public int HoldMs;
        }

        public static bool Handles(string c) { return string.Equals(c, "tvdir", StringComparison.OrdinalIgnoreCase) || string.Equals(c, "director", StringComparison.OrdinalIgnoreCase); }

        static int PackCam(int group, int camera) { return (group & 0xFFFF) | ((camera & 0xFFFF) << 16); }

        static void SendBroadcast(int msg, int v1, int v2)
        {
            // Safety: never send ReplaySetState (msg 6) which erases the tape
            if (msg == 6) return;
            if (Sdk.Pretend)
            {
                Log.W("tvdirector: (pretend) msg " + msg.ToString(Inv) + " v1=" + v1.ToString(Inv) + " v2=" + v2.ToString(Inv));
                return;
            }
            if (broadcastMsg == 0) broadcastMsg = RegisterWindowMessage("IRSDK_BROADCASTMSG");
            if (broadcastMsg == 0) return;
            IntPtr w = new IntPtr(unchecked((int)(((ushort)msg) | ((uint)(ushort)v1 << 16))));
            SendNotifyMessage(HWND_BROADCAST, broadcastMsg, w, new IntPtr(v2));
        }

        static void SendCamSwitchNum(int carNumberRaw, int groupNum, int camNum, bool scenic)
        {
            int cam = camNum > 0 ? camNum : 1;
            if (!scenic && carNumberRaw >= 0)
                SendBroadcast(BroadcastCamSwitchNum, carNumberRaw, PackCam(groupNum, cam));
            else
                SendBroadcast(BroadcastCamSwitchPos, 0, PackCam(groupNum, cam));
        }

        static void SendCamState(int bits)
        {
            SendBroadcast(BroadcastCamSetState, bits & Settable, 0);
        }

        static void SendSeekSessionTime(int sessionNum, double sessionSec)
        {
            int ms = (int)Math.Max(0, Math.Round(sessionSec * 1000.0));
            SendBroadcast(BroadcastReplaySearchSessionTime, Math.Max(0, sessionNum), ms);
            Thread.Sleep(120);
            SendBroadcast(BroadcastReplaySetPlaySpeed, 1, 0);
        }

        static string YamlSection(string yaml, string key)
        {
            if (string.IsNullOrEmpty(yaml)) return "";
            Match m = Regex.Match(yaml, "(?m)^" + key + ":");
            if (!m.Success) return "";
            string rest = yaml.Substring(m.Index + m.Length);
            Match n = Regex.Match(rest, "(?m)^[A-Za-z]");
            return n.Success ? rest.Substring(0, n.Index) : rest;
        }

        static string YamlVal(string block, string key)
        {
            Match m = Regex.Match(block, "(?m)^[ \\t]*" + key + ":[ \\t]*([^\\r\\n]*?)[ \\t]*\\r?$");
            return m.Success ? m.Groups[1].Value.Trim().Trim('"') : "";
        }

        static int IntOf(string s, int def)
        {
            int n;
            return int.TryParse((s ?? "").Trim(), NumberStyles.Integer, Inv, out n) ? n : def;
        }

        // Parse CameraInfo -> Groups from live SessionYaml so camera group numbers & scenic flags are ALWAYS exact.
        static List<CamGroup> DiscoverCameras(string yaml)
        {
            List<CamGroup> list = new List<CamGroup>();
            if (string.IsNullOrEmpty(yaml)) return list;
            string sec = YamlSection(yaml, "CameraInfo");
            if (sec.Length == 0) return list;
            string[] parts = Regex.Split(sec, "(?m)^[ \\t]*- GroupNum:");
            for (int i = 1; i < parts.Length; i++)
            {
                Match lm = Regex.Match(parts[i], "^\\s*(\\d+)");
                if (!lm.Success) continue;
                int gn = IntOf(lm.Groups[1].Value, -1);
                if (gn <= 0) continue;
                string name = YamlVal(parts[i], "GroupName");
                if (name.Length == 0) continue;
                CamGroup g = new CamGroup();
                g.Num = gn;
                g.Name = name;
                g.Scenic = string.Equals(YamlVal(parts[i], "IsScenic"), "true", StringComparison.OrdinalIgnoreCase);
                g.Count = Math.Max(1, Regex.Matches(parts[i], "CameraNum:").Count);
                list.Add(g);
            }
            return list;
        }

        // Resolve player's CarNumberRaw from DriverInfo so CamSwitchNum (msg 1) always locks onto Peter's car.
        static int ResolvePlayerCarNumRaw(string yaml, Frame f)
        {
            string di = YamlSection(yaml, "DriverInfo");
            int myIdx = IntOf(YamlVal(di, "DriverCarIdx"), -1);
            if (myIdx < 0 && f != null) myIdx = (int)f.Num("PlayerCarIdx");
            if (myIdx < 0 || di.Length == 0) return -1;
            string[] parts = Regex.Split(di, "(?m)^[ \\t]*- CarIdx:");
            for (int i = 1; i < parts.Length; i++)
            {
                Match lm = Regex.Match(parts[i], "^\\s*(-?\\d+)");
                if (!lm.Success) continue;
                int idx = IntOf(lm.Groups[1].Value, -1);
                if (idx != myIdx) continue;
                string rawStr = YamlVal(parts[i], "CarNumberRaw");
                int raw = IntOf(rawStr, -1);
                if (raw >= 0) return raw;
                string numStr = YamlVal(parts[i], "CarNumber");
                return IntOf(numStr, -1);
            }
            return -1;
        }

        static CamGroup ResolveGroup(List<CamGroup> cams, params string[] prefs)
        {
            foreach (string p in prefs)
            {
                if (string.IsNullOrEmpty(p)) continue;
                for (int i = 0; i < cams.Count; i++)
                    if (string.Equals(cams[i].Name, p, StringComparison.OrdinalIgnoreCase)) return cams[i];
                for (int i = 0; i < cams.Count; i++)
                    if (cams[i].Name.IndexOf(p, StringComparison.OrdinalIgnoreCase) >= 0) return cams[i];
            }
            return null;
        }

        // Build top Race Story timestamps for storyboard shoot when a raceId is given (or latest race in replay).
        static List<StoryBeat> BuildStoryboard(string raceId, double fallbackSessionSec)
        {
            string[][] anglePlan = new string[][] {
                new[] { "Chopper", "Blimp", "TV2" },
                new[] { "TV1", "TV2", "TV3" },
                new[] { "Chase", "Far Chase", "Rear Chase" },
                new[] { "Cockpit", "Roll Bar", "Nose" }
            };
            int[] holds = new int[] { 5500, 6500, 6000, 6500 };

            List<StoryBeat> beats = new List<StoryBeat>();
            if (!string.IsNullOrEmpty(raceId))
            {
                try
                {
                    RaceInfo r = SessionIndex.Get(raceId);
                    if (r != null)
                    {
                        List<Moment> moments = new List<Moment>();
                        Facts fx = new Facts();
                        try
                        {
                            RecSess rs = Recorder.LibFind(r.Id);
                            Pack.Story(r, rs, new CutPlan(), fx, moments);
                        }
                        catch { }

                        // Map video seconds to approximate session time offset if a field log exists
                        double sessionShift = 0;
                        try
                        {
                            RfData rf = Pack.FieldLog(r);
                            if (rf != null && !double.IsNaN(rf.GreenT))
                            {
                                double startVideo = 0;
                                foreach (RaceMarker mk in r.Markers) if (mk.Kind == "start") { startVideo = mk.Sec; break; }
                                sessionShift = Math.Max(0, rf.GreenT - startVideo);
                            }
                        }
                        catch { }

                        // Rank top moments: decisive pass -> wheel-to-wheel battle -> pass -> best lap -> start -> incident
                        List<KeyValuePair<int, KeyValuePair<double, string>>> ranked = new List<KeyValuePair<int, KeyValuePair<double, string>>>();
                        foreach (Moment m in moments)
                        {
                            int sc = m.Decisive ? 120 : m.Kind == "battle" ? 105 : m.Kind == "pass" ? 90 : m.Kind == "incident" ? 65 : 50;
                            ranked.Add(new KeyValuePair<int, KeyValuePair<double, string>>(sc, new KeyValuePair<double, string>(Math.Max(0, m.Sec + sessionShift - 4.0), m.Label)));
                        }
                        if (r.Markers != null)
                        {
                            foreach (RaceMarker mk in r.Markers)
                            {
                                int sc = mk.Kind == "lead" ? 110 : mk.Kind == "best" ? 80 : mk.Kind == "start" ? 75 : mk.Kind == "finish" ? 70 : 40;
                                ranked.Add(new KeyValuePair<int, KeyValuePair<double, string>>(sc, new KeyValuePair<double, string>(Math.Max(0, mk.Sec + sessionShift - 4.0), mk.Label)));
                            }
                        }
                        ranked.Sort(delegate (KeyValuePair<int, KeyValuePair<double, string>> a, KeyValuePair<int, KeyValuePair<double, string>> b)
                        {
                            return b.Key.CompareTo(a.Key);
                        });

                        // Pick up to 4 well-separated story timestamps (>= 12 s apart)
                        List<KeyValuePair<double, string>> picked = new List<KeyValuePair<double, string>>();
                        for (int i = 0; i < ranked.Count && picked.Count < 4; i++)
                        {
                            double t = ranked[i].Value.Key;
                            bool tooClose = false;
                            for (int j = 0; j < picked.Count; j++) if (Math.Abs(picked[j].Key - t) < 12.0) { tooClose = true; break; }
                            if (!tooClose) picked.Add(ranked[i].Value);
                        }
                        picked.Sort(delegate (KeyValuePair<double, string> a, KeyValuePair<double, string> b) { return a.Key.CompareTo(b.Key); });

                        for (int i = 0; i < picked.Count; i++)
                        {
                            StoryBeat b = new StoryBeat();
                            b.SessionSec = picked[i].Key;
                            b.Label = picked[i].Value;
                            b.CamPrefs = anglePlan[i % anglePlan.Length];
                            b.HoldMs = holds[i % holds.Length];
                            beats.Add(b);
                        }
                    }
                }
                catch (Exception ex) { Log.W("tvdirector: storyboard build failed: " + ex.Message); }
            }

            // Fallback: continuous 4-angle broadcast cut from current replay position
            if (beats.Count == 0)
            {
                string[] labels = new string[] { "CHOPPER ESTABLISH", "TV1 APEX", "CHASE BATTLE", "COCKPIT ONBOARD" };
                for (int i = 0; i < anglePlan.Length; i++)
                {
                    StoryBeat b = new StoryBeat();
                    b.SessionSec = -1; // -1 = stay on live replay playback without seeking
                    b.Label = labels[i];
                    b.CamPrefs = anglePlan[i];
                    b.HoldMs = holds[i];
                    beats.Add(b);
                }
            }
            return beats;
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            a = (a ?? "").Trim();
            if (string.Equals(a, "stop", StringComparison.OrdinalIgnoreCase))
            {
                cancelReq = true;
                lock (gate) { lastShot = "stopping"; }
                return true;
            }
            Frame f = Sdk.Latest;
            if (!f.Connected) return false;
            int curState = (int)f.Num("CamCameraState") & Settable;

            if (string.Equals(a, "ui:hide", StringComparison.OrdinalIgnoreCase))
            {
                if (RigState.Driving) return false;
                SendCamState(curState | UiHidden);
                lock (gate) lastShot = "ui:hidden";
                return true;
            }
            if (string.Equals(a, "ui:show", StringComparison.OrdinalIgnoreCase))
            {
                SendCamState(curState & ~UiHidden);
                lock (gate) lastShot = "ui:shown";
                return true;
            }

            List<CamGroup> cams = DiscoverCameras(f.SessionYaml);
            if (cams.Count == 0) return false;
            int carNumRaw = ResolvePlayerCarNumRaw(f.SessionYaml, f);

            if (a.StartsWith("cam:", StringComparison.OrdinalIgnoreCase))
            {
                if (RigState.Driving) return false;
                string want = a.Substring(4).Trim();
                CamGroup g = ResolveGroup(cams, want);
                if (g == null) return false;
                // Disable iRacing's AutoShot so manual cuts stay locked
                if ((curState & AutoShot) != 0) SendCamState(curState & ~AutoShot);
                SendCamSwitchNum(carNumRaw, g.Num, 1, g.Scenic);
                lock (gate) { lastShot = "cut:" + g.Name + " (#" + g.Num.ToString(Inv) + ")"; activeGroupName = g.Name; }
                Log.W("tvdirector: cam cut -> " + g.Name + " (group #" + g.Num.ToString(Inv) + ", carRaw " + carNumRaw.ToString(Inv) + ")");
                return true;
            }

            if (string.Equals(a, "shoot", StringComparison.OrdinalIgnoreCase) || a.StartsWith("shoot:", StringComparison.OrdinalIgnoreCase))
            {
                // Safety: never run automated director cuts while actively driving on track
                if (RigState.Driving) return false;
                string raceId = a.Length > 6 ? a.Substring(6).Trim() : "";
                lock (gate)
                {
                    if (directing) return false;
                    directing = true;
                    cancelReq = false;
                    activeRaceId = raceId;
                    activeShotIdx = 0;
                    lastShot = "starting";
                }
                try
                {
                    int replaySess = (int)f.Num("ReplaySessionNum");
                    if (replaySess < 0) replaySess = (int)f.Num("SessionNum");
                    double curTime = f.Num("ReplaySessionTime");
                    List<StoryBeat> beats = BuildStoryboard(raceId, curTime);
                    RunSequenceAsync(carNumRaw, replaySess, curState, raceId, cams, beats);
                    return true;
                }
                catch
                {
                    lock (gate) { directing = false; lastShot = "error"; }
                    return false;
                }
            }
            return false;
        }

        static void RunSequenceAsync(int carNumRaw, int sessionNum, int origCamState, string raceId, List<CamGroup> cams, List<StoryBeat> beats)
        {
            lock (gate) { activeRaceId = raceId; activeShotIdx = 0; activeShotTotal = beats.Count; lastShot = "starting"; }
            Thread t = new Thread(delegate ()
            {
                bool hidUi = false;
                try
                {
                    // Hide replay UI cleanly and disable iRacing's AutoShot before rolling cameras
                    int shootBits = (origCamState & ~AutoShot) | UiHidden;
                    SendCamState(shootBits);
                    hidUi = (origCamState & UiHidden) == 0;
                    Thread.Sleep(250);

                    for (int i = 0; i < beats.Count && !cancelReq && !RigState.Driving; i++)
                    {
                        StoryBeat beat = beats[i];
                        if (beat.SessionSec >= 0)
                        {
                            SendSeekSessionTime(sessionNum, beat.SessionSec);
                        }
                        CamGroup g = ResolveGroup(cams, beat.CamPrefs);
                        if (g != null)
                        {
                            SendCamSwitchNum(carNumRaw, g.Num, 1, g.Scenic);
                            lock (gate)
                            {
                                activeShotIdx = i + 1;
                                activeGroupName = g.Name;
                                lastShot = g.Name + (beat.Label.Length > 0 ? " · " + beat.Label : "");
                            }
                            Log.W("tvdirector: shot " + (i + 1) + "/" + beats.Count + " -> " + g.Name + (beat.SessionSec >= 0 ? " @" + beat.SessionSec.ToString("0.0", Inv) + "s" : ""));
                        }
                        for (int w = 0; w < beat.HoldMs && !cancelReq && !RigState.Driving; w += 200) Thread.Sleep(200);
                    }
                    lock (gate) lastShot = cancelReq ? "stopped" : (RigState.Driving ? "yielded" : "complete");
                }
                catch (Exception ex) { Log.W("tvdirector: " + ex.Message); lock (gate) lastShot = "error"; }
                finally
                {
                    // Restore replay UI cleanly if we hid it
                    if (hidUi) { try { SendCamState(origCamState & ~UiHidden); } catch { } }
                    lock (gate) { directing = false; activeShotIdx = 0; }
                }
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "TvDirector"; t.Start();
        }

        public static string Json()
        {
            Frame f = Sdk.Latest;
            List<CamGroup> cams = f.Connected ? DiscoverCameras(f.SessionYaml) : new List<CamGroup>();
            bool uiHidden = f.Connected && (((int)f.Num("CamCameraState")) & UiHidden) != 0;
            string shot, grp, rid; bool dir; int idx, tot;
            lock (gate) { shot = lastShot; dir = directing; grp = activeGroupName; rid = activeRaceId; idx = activeShotIdx; tot = activeShotTotal; }
            StringBuilder sb = new StringBuilder("{");
            sb.Append("\"connected\":").Append(f.Connected ? "true" : "false")
              .Append(",\"driving\":").Append(RigState.Driving ? "true" : "false")
              .Append(",\"directing\":").Append(dir ? "true" : "false")
              .Append(",\"uiHidden\":").Append(uiHidden ? "true" : "false")
              .Append(",\"status\":").Append(Json_.S(shot))
              .Append(",\"activeGroup\":").Append(Json_.S(grp))
              .Append(",\"raceId\":").Append(Json_.S(rid))
              .Append(",\"shotIdx\":").Append(idx.ToString(Inv))
              .Append(",\"shotTotal\":").Append(tot.ToString(Inv))
              .Append(",\"groups\":[");
            for (int i = 0; i < cams.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append("{\"num\":").Append(cams[i].Num.ToString(Inv))
                  .Append(",\"name\":").Append(Json_.S(cams[i].Name))
                  .Append(",\"scenic\":").Append(cams[i].Scenic ? "true" : "false")
                  .Append(",\"count\":").Append(cams[i].Count.ToString(Inv)).Append('}');
            }
            return sb.Append("]}").ToString();
        }
    }
}
