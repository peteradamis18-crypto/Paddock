// Multi-Camera "TV Director" Replay Engine (dash\src\tvdirector.cs):
// Programmatically switches iRacing replay cameras (Chopper -> TV1 -> Chase -> Cockpit) using iRacing's official
// Win32 IRSDK_BROADCASTMSG protocol, discovering exact camera group IDs directly from live SessionYaml CameraInfo.
//   GET /api/director              -> current status + discovered camera groups
//   GET /api/do?c=tvdir&a=shoot    -> runs a 4-angle broadcast director cut sequence (24 s) on live replay
//   GET /api/do?c=tvdir&a=cam:TV1  -> instant camera cut by group name (Chopper, TV1, TV2, Chase, Rear Chase, Cockpit)
//   GET /api/do?c=tvdir&a=stop     -> stop active director sequence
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
        static uint broadcastMsg;

        const int BroadcastCamSwitchPos = 0;
        const int BroadcastCamSwitchNum = 1;
        static readonly IntPtr HWND_BROADCAST = new IntPtr(0xFFFF);

        [DllImport("user32.dll", CharSet = CharSet.Auto)]
        static extern uint RegisterWindowMessage(string lpString);

        [DllImport("user32.dll", SetLastError = true)]
        static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

        public static bool Handles(string c) { return string.Equals(c, "tvdir", StringComparison.OrdinalIgnoreCase); }

        static void SendCamSwitch(int carIdx, int groupNum)
        {
            if (broadcastMsg == 0) broadcastMsg = RegisterWindowMessage("IRSDK_BROADCASTMSG");
            if (broadcastMsg == 0) return;
            // wParam = msg | (var1 << 16); lParam = var2 | (var3 << 16)
            // BroadcastCamSwitchPos: var1 = carIdx (or 0 for focus), var2 = groupNum, var3 = 0 (first camera in group)
            int wp = (BroadcastCamSwitchPos & 0xFFFF) | ((carIdx & 0xFFFF) << 16);
            int lp = (groupNum & 0xFFFF);
            PostMessage(HWND_BROADCAST, broadcastMsg, new IntPtr(wp), new IntPtr(lp));
        }

        // Parse CameraInfo -> Groups from live SessionYaml so camera group numbers are ALWAYS exact for the active track.
        static Dictionary<string, int> DiscoverCameras(string yaml)
        {
            Dictionary<string, int> cams = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            if (string.IsNullOrEmpty(yaml)) return cams;
            int ci = yaml.IndexOf("CameraInfo:", StringComparison.Ordinal);
            if (ci < 0) return cams;
            string sub = yaml.Substring(ci, Math.Min(yaml.Length - ci, 12000));
            foreach (Match m in Regex.Matches(sub, @"-\s*GroupNum:\s*(\d+)\s*\r?\n\s*GroupName:\s*([^\r\n]+)", RegexOptions.Multiline))
            {
                int gn;
                if (int.TryParse(m.Groups[1].Value, out gn))
                {
                    string name = m.Groups[2].Value.Trim().Trim('"');
                    if (name.Length > 0 && !cams.ContainsKey(name)) cams[name] = gn;
                }
            }
            return cams;
        }

        static int ResolveGroup(Dictionary<string, int> cams, params string[] prefs)
        {
            foreach (string p in prefs)
            {
                int g;
                if (cams.TryGetValue(p, out g)) return g;
                foreach (KeyValuePair<string, int> kv in cams)
                    if (kv.Key.IndexOf(p, StringComparison.OrdinalIgnoreCase) >= 0) return kv.Value;
            }
            return -1;
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            a = (a ?? "").Trim();
            if (string.Equals(a, "stop", StringComparison.OrdinalIgnoreCase)) { cancelReq = true; return true; }
            Frame f = Sdk.Latest;
            if (!f.Connected) return false;
            Dictionary<string, int> cams = DiscoverCameras(f.SessionYaml);
            if (cams.Count == 0) return false;
            int myIdx = 0;
            int.TryParse(TrackMaps.YamlValue(f.SessionYaml ?? "", "DriverCarIdx"), out myIdx);

            if (a.StartsWith("cam:", StringComparison.OrdinalIgnoreCase))
            {
                string want = a.Substring(4).Trim();
                int gn = ResolveGroup(cams, want);
                if (gn < 0) return false;
                SendCamSwitch(myIdx, gn);
                lock (gate) lastShot = "cut:" + want + " (#" + gn + ")";
                return true;
            }
            if (string.Equals(a, "shoot", StringComparison.OrdinalIgnoreCase))
            {
                if (directing) return false;
                // Only run automated director cuts while NOT actively driving on track (replay / out-of-car)
                if (RigState.Driving) return false;
                RunSequenceAsync(myIdx, cams);
                return true;
            }
            return false;
        }

        static void RunSequenceAsync(int carIdx, Dictionary<string, int> cams)
        {
            cancelReq = false;
            directing = true;
            Thread t = new Thread(delegate ()
            {
                try
                {
                    // F1/IMSA TV Director 4-shot rhythm: Chopper establishing -> TV1 apex -> Chase battle -> Cockpit onboard
                    string[][] shots = new string[][] {
                        new[] { "Chopper", "Blimp", "TV2" },
                        new[] { "TV1", "TV2", "TV3" },
                        new[] { "Chase", "Far Chase", "Rear Chase" },
                        new[] { "Cockpit", "Roll Bar", "Nose" }
                    };
                    int[] holdMs = new int[] { 5000, 6000, 5000, 6000 };
                    for (int i = 0; i < shots.Length && !cancelReq && !RigState.Driving; i++)
                    {
                        int gn = ResolveGroup(cams, shots[i]);
                        if (gn >= 0)
                        {
                            SendCamSwitch(carIdx, gn);
                            lock (gate) lastShot = shots[i][0] + " (#" + gn + ")";
                        }
                        for (int w = 0; w < holdMs[i] && !cancelReq && !RigState.Driving; w += 200) Thread.Sleep(200);
                    }
                    lock (gate) lastShot = cancelReq ? "stopped" : "complete";
                }
                catch (Exception ex) { Log.W("tvdirector: " + ex.Message); }
                finally { directing = false; }
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "TvDirector"; t.Start();
        }

        public static string Json()
        {
            Frame f = Sdk.Latest;
            Dictionary<string, int> cams = f.Connected ? DiscoverCameras(f.SessionYaml) : new Dictionary<string, int>();
            string shot; bool dir;
            lock (gate) { shot = lastShot; dir = directing; }
            StringBuilder sb = new StringBuilder("{\"directing\":" + (dir ? "true" : "false") + ",\"status\":" + Json_.S(shot) + ",\"groups\":[");
            int i = 0;
            foreach (KeyValuePair<string, int> kv in cams)
            {
                if (i++ > 0) sb.Append(',');
                sb.Append("{\"num\":").Append(kv.Value.ToString(Inv)).Append(",\"name\":").Append(Json_.S(kv.Key)).Append('}');
            }
            return sb.Append("]}").ToString();
        }
    }
}
