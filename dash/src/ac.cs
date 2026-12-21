using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    // The rig room's Midea AC (2026-10-23), all through ac\ac.py (portable Python in tools\python; Midea's server, the Midea Air
    // app's own route, ~7 s a command).
    //  - Auto-cool: every 2 minutes ac.py decides (the rule and its numbers live in ac.py / ac\settings.json). Only network
    //    traffic to the AC: safe while Peter drives. When it switches the AC, the top screen says so for 4 s like a deck key.
    //  - The AC screen on the deck (deck-intro\plugin.html, /ac + /api/do ac...): a press changes what Peter WANTS at once (the
    //    keys show it straight away), and one worker sends everything that changed as one `ac.py set` - so three COOLER presses
    //    in a row are one command, not three 7-second waits. While the screen is open the state is re-read every 20 s.
    static class AcAuto
    {
        static string root;
        public static int EveryMs = 120000;
        static int running;                                 // 1 while an ac.py runs: one at a time (auto-cool, the screen, a status read)
        public static int SessionEveryMs = 600000;          // W0-3: while a session is on, auto-cool asks the AC every 10 min instead of 2
        static DateTime lastAuto = DateTime.MinValue;
        static readonly object gate = new object();
        static readonly Dictionary<string, string> want = new Dictionary<string, string>();       // pressed, not sent yet
        static readonly Dictionary<string, string> sending = new Dictionary<string, string>();    // sent, AC not confirmed yet
        static bool working;
        static DateTime watchedUntil = DateTime.MinValue, readAt = DateTime.MinValue;
        static readonly HashSet<string> Commands = new HashSet<string> { "acpower", "actemp", "acmode", "acfan", "acpreset", "acauto", "acstart" };

        public static void Init(string rootDir) { root = rootDir; }
        public static bool Handles(string c) { return Commands.Contains(c ?? ""); }
        static bool Connected() { return root != null && (File.Exists(Path.Combine(root, @"ac\ac.json")) || File.Exists(Path.Combine(root, @"ac\cloud.bin"))); }

        // W0-3: one thread for both (auto-cool every 2 min, the open AC screen every 20 s): one fewer thread in irdash all day
        // W0-3: a one-shot timer re-armed after each step (no thread of its own, no overlap); BelowNormal for the ac.py it starts is kept
        static Timer loopTimer; static DateTime nextAuto;
        public static void Start()
        {
            nextAuto = DateTime.UtcNow.AddMilliseconds(60000);   // never compete with boot
            loopTimer = new Timer(delegate { Step(); }, null, 1000, Timeout.Infinite);
        }

        [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)] struct LII { public uint cbSize; public uint dwTime; }
        [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LII p);
        static DateTime pokedAt = DateTime.UtcNow;
        // a deck key or a page press through /api/do (irdash.cs): Peter is about. The next look comes within 2 minutes.
        public static void Poke()
        {
            bool wasAway = IdleMinutes() >= AcRules.AwayMinutes;
            pokedAt = DateTime.UtcNow;
            if (wasAway && !AcRules.QuietHour(DateTime.Now.Hour)) { DateTime soon = DateTime.UtcNow.AddMilliseconds(AcRules.AwakeEveryMs); if (soon < nextAuto) nextAuto = soon; }
        }
        // minutes since the last keyboard / mouse input or deck press, whichever is newer
        static double IdleMinutes()
        {
            double input = double.MaxValue;
            try { LII l = new LII(); l.cbSize = 8; if (GetLastInputInfo(ref l)) input = ((uint)Environment.TickCount - l.dwTime) / 60000.0; } catch { }
            return Math.Min(input, (DateTime.UtcNow - pokedAt).TotalMinutes);
        }

        static void Step()
        {
            try
            {
                WatchOnce();
                if (DateTime.UtcNow >= nextAuto)
                {
                    try { Tick(); } catch (Exception ex) { Log.W("ac auto: " + ex.Message); }
                    // O1: 2 min while Peter is about, 10 min when nobody is (an hour without input) and 23:00-07:00
                    int every = EveryMs != 120000 ? EveryMs : AcRules.EveryMs(RigState.SessionOn, RigState.SimRunning, DateTime.Now.Hour, IdleMinutes());
                    nextAuto = DateTime.UtcNow.AddMilliseconds(every);
                }
            }
            finally { try { loopTimer.Change(1000, Timeout.Infinite); } catch { } }
        }

        // O1: one line an hour for the looks that changed nothing (before: one line every 2 minutes, 2,524 lines in 3.7 days)
        static string lastQuietFigs = "", lastQuietDay = "";
        static int quietLooks; static double quietWall, quietCpu; static DateTime lastSummary = DateTime.UtcNow;
        static void Tick()
        {
            if (!Connected()) return;   // not connected yet (local key or Midea Air login)
            if (RigState.SessionOn && (DateTime.UtcNow - lastAuto).TotalMilliseconds < SessionEveryMs) return;
            lastAuto = DateTime.UtcNow;
            string last = RunPy("auto");
            if (last.StartsWith("AUTO ", StringComparison.Ordinal))
            {
                string said = "AC \u00B7 " + last.Substring(5).ToUpperInvariant().Replace(" - ", " \u00B7 ");
                Log.W("ac auto: " + said);
                KeyMsg.Set("ac-auto", said, "ok");
            }
            if (AcRules.SummaryDue(lastSummary, DateTime.UtcNow, quietLooks))
            {
                Dictionary<string, object> st = State();
                string room = st.ContainsKey("room_f") && st["room_f"] != null ? ", room " + ((int)Num(st, "room_f", 0)).ToString(CultureInfo.InvariantCulture) + " F" : "";
                // W10-F: written when the room temperature or the decision (on, mode, target) changed, else once a day
                string decision = Cur(st, "power") + "," + Cur(st, "mode") + "," + Cur(st, "temp");
                string roomNow = st.ContainsKey("room_f") && st["room_f"] != null ? ((int)Num(st, "room_f", 0)).ToString(CultureInfo.InvariantCulture) : "";
                if (LogQuiet.AcLineDue(roomNow, decision, ref lastQuietFigs, ref lastQuietDay, DateTime.Now.ToString("yyyy-MM-dd")))
                    Log.W("ac auto: " + quietLooks + " look" + (quietLooks == 1 ? "" : "s") + " with no change in the last hour (" +
                      (quietWall / quietLooks).ToString("0.0", CultureInfo.InvariantCulture) + " s wall and " + (quietCpu / quietLooks).ToString("0.00", CultureInfo.InvariantCulture) + " s CPU each" + room + ")");
                quietLooks = 0; quietWall = 0; quietCpu = 0; lastSummary = DateTime.UtcNow;
            }
            else if (quietLooks == 0 && (DateTime.UtcNow - lastSummary).TotalMinutes >= AcRules.SummaryEveryMin) lastSummary = DateTime.UtcNow;
        }

        // ac.py with these arguments, hidden, BelowNormal, at most 30 s. Returns its last line ("" when it did not answer).
        // W0-3 (H5, measure first): one log line per call with its wall time and CPU time, and whether a session was on:
        //   "ac: python auto took 7.4 s wall, 0.31 s CPU (session on)"
        // One at a time, but no lock is held across the call: a second caller waits outside any lock (a press) or skips (a status read).
        static string RunPy(string args) { return RunPy(args, true); }
        static string RunPy(string args, bool wait)
        {
            string py = Path.Combine(root, @"tools\python\python.exe"), script = Path.Combine(root, @"ac\ac.py");
            if (!File.Exists(py) || !File.Exists(script)) return "";
            for (int i = 0; Interlocked.CompareExchange(ref running, 1, 0) != 0; i++)
            {
                if (!wait || i >= 160) return "";        // 40 s: the one before it timed out at 30
                Thread.Sleep(250);
            }
            bool sess = RigState.SessionOn; Stopwatch sw = Stopwatch.StartNew(); double cpu = -1; string res = "";
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(py, "-I -X utf8 \"" + script + "\" " + args);
                psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
                psi.StandardOutputEncoding = Encoding.UTF8; psi.WorkingDirectory = root;
                using (Process p = Process.Start(psi))
                {
                    try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
                    StringBuilder sb = new StringBuilder();
                    p.OutputDataReceived += delegate (object s, DataReceivedEventArgs e) { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
                    p.ErrorDataReceived += delegate { };
                    p.BeginOutputReadLine(); p.BeginErrorReadLine();
                    if (!p.WaitForExit(30000)) { try { cpu = p.TotalProcessorTime.TotalSeconds; } catch { } try { p.Kill(); } catch { } Log.W("ac: the AC did not answer in 30 s (" + args + ")"); return ""; }
                    p.WaitForExit();
                    try { cpu = p.TotalProcessorTime.TotalSeconds; } catch { }
                    readAt = DateTime.UtcNow;
                    string o; lock (sb) o = sb.ToString().Trim();
                    res = o.Length == 0 ? "" : o.Substring(o.LastIndexOf('\n') + 1).Trim();
                    return res;
                }
            }
            finally
            {
                Interlocked.Exchange(ref running, 0);
                string verb = args.Split(' ')[0];
                double wall = sw.Elapsed.TotalSeconds;
                // O1: a plain auto look that changed nothing is counted into Tick's hourly line; the rest (a press, a status read, a slow
                // or an acting look) keep their own line
                if (AcRules.LogCall(verb, wall, res.StartsWith("AUTO ", StringComparison.Ordinal)))
                    Log.W("ac: python " + verb + " took " + wall.ToString("0.0", CultureInfo.InvariantCulture) + " s wall, " +
                          (cpu >= 0 ? cpu.ToString("0.00", CultureInfo.InvariantCulture) + " s CPU" : "CPU unknown") + (sess ? " (session on)" : " (no session)"));
                else { quietLooks++; quietWall += wall; quietCpu += Math.Max(0, cpu); }
            }
        }

        static Dictionary<string, object> State()
        {
            try { return new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(File.ReadAllText(Path.Combine(root, @"ac\state.json"))); }
            catch { return new Dictionary<string, object>(); }
        }
        static double Num(Dictionary<string, object> d, string k, double def)
        {
            object o; double v;
            return d.TryGetValue(k, out o) && o != null && double.TryParse(Convert.ToString(o, CultureInfo.InvariantCulture), NumberStyles.Float, CultureInfo.InvariantCulture, out v) ? v : def;
        }
        static bool Bool(Dictionary<string, object> d, string k) { object o; return d.TryGetValue(k, out o) && o is bool && (bool)o; }

        // what the AC is (state.json) with what is being sent and what was pressed laid over it, newest last
        static string Cur(Dictionary<string, object> st, string k)
        {
            string v;
            if (want.TryGetValue(k, out v)) return v;
            if (sending.TryGetValue(k, out v)) return v;
            switch (k)
            {
                case "power": return Bool(st, "on") ? "1" : "0";
                case "mode": return ((int)Num(st, "mode", 2)).ToString(CultureInfo.InvariantCulture);
                case "temp": return Num(st, "target_c", 22).ToString("0.0", CultureInfo.InvariantCulture);
                case "fan": return ((int)Num(st, "fan", 102)).ToString(CultureInfo.InvariantCulture);
            }
            return "";
        }

        // A press on the AC screen. Every argument is checked here.
        public static bool Do(string c, string a)
        {
            if (!Connected()) return false;
            a = (a ?? "").Trim().ToLowerInvariant();
            if (c == "acauto" || c == "acstart")
            {
                // Paddock's own settings (ac\settings.json): no AC traffic, done at once
                Dictionary<string, object> s0 = State();
                string args;
                if (c == "acauto") args = "autocool " + (Bool(s0, "auto") ? "off" : "on");
                else
                {
                    if (a != "+1" && a != "-1") return false;
                    args = "startat " + ((int)Num(s0, "on_above_f", 76) + (a == "+1" ? 1 : -1)).ToString(CultureInfo.InvariantCulture);
                }
                new Thread(Crash.Guard("ac setting", delegate () { RunPy(args); })) { IsBackground = true }.Start();      // W0-2: a failure is logged, irdash stays
                return true;
            }
            lock (gate)
            {
                Dictionary<string, object> st = State();
                switch (c)
                {
                    case "acpower": want["power"] = Cur(st, "power") == "1" ? "0" : "1"; break;
                    case "actemp":
                        {
                            if (a == "+1" || a == "-1")
                            {
                                double t; if (!double.TryParse(Cur(st, "temp"), NumberStyles.Float, CultureInfo.InvariantCulture, out t)) t = 22; t += a == "+1" ? 0.5 : -0.5;   // 0.5 °C = about 1 °F; a bad stored value starts from 22
                                want["temp"] = Math.Max(16.0, Math.Min(30.0, t)).ToString("0.0", CultureInfo.InvariantCulture);
                            }
                            else
                            {
                                // Absolute °F target (60..86 °F, e.g. from Siri Shortcuts: /api/do?c=actemp&a=68)
                                double fTarget;
                                if (!double.TryParse(a, NumberStyles.Float, CultureInfo.InvariantCulture, out fTarget) || fTarget < 60.0 || fTarget > 86.0) return false;
                                double cTarget = Math.Round(((fTarget - 32.0) * 5.0 / 9.0) * 2.0, MidpointRounding.AwayFromZero) / 2.0;
                                want["temp"] = Math.Max(16.0, Math.Min(30.0, cTarget)).ToString("0.0", CultureInfo.InvariantCulture);
                                want["mode"] = "2";
                            }
                            if (Cur(st, "power") != "1") want["power"] = "1";
                            break;
                        }
                    case "acmode":
                        {
                            int m = Array.IndexOf(new[] { "", "auto", "cool", "dry", "heat", "fan" }, a);
                            if (m <= 0) return false;
                            want["mode"] = m.ToString(CultureInfo.InvariantCulture); want["power"] = "1";
                            break;
                        }
                    case "acfan":
                        {
                            int f = a == "low" ? 40 : a == "medium" ? 60 : a == "high" ? 80 : a == "auto" ? 102 : 0;
                            if (f == 0) return false;
                            want["fan"] = f.ToString(CultureInfo.InvariantCulture); want["power"] = "1";
                            if (f != 102 && (Cur(st, "mode") == "1" || Cur(st, "mode") == "3")) want["mode"] = "2";   // Midea locks the fan in Auto / Dry
                            break;
                        }
                    case "acpreset":
                        // one press, the whole setting: MAX COOL 64 °F fan high / COMFORT 72 °F fan auto / QUIET 72 °F fan low
                        if (a == "max") { want["power"] = "1"; want["mode"] = "2"; want["temp"] = "18.0"; want["fan"] = "80"; }
                        else if (a == "comfort") { want["power"] = "1"; want["mode"] = "2"; want["temp"] = "22.5"; want["fan"] = "102"; }
                        else if (a == "quiet") { want["power"] = "1"; want["mode"] = "2"; want["temp"] = "22.5"; want["fan"] = "40"; }
                        else return false;
                        break;
                    default: return false;
                }
                if (!working) { working = true; new Thread(Crash.Guard("ac send", Send)) { IsBackground = true, Priority = ThreadPriority.BelowNormal }.Start(); }
            }
            return true;
        }

        // sends what was pressed as one `ac.py set`, again while presses keep coming
        static void Send()
        {
            Thread.Sleep(600);   // a quick burst of presses (COOLER x3) goes out as one command
            while (true)
            {
                string args;
                lock (gate)
                {
                    if (want.Count == 0) { working = false; sending.Clear(); return; }
                    sending.Clear();
                    foreach (KeyValuePair<string, string> kv in want) sending[kv.Key] = kv.Value;
                    want.Clear();
                    StringBuilder b = new StringBuilder("set");
                    foreach (KeyValuePair<string, string> kv in sending) b.Append(' ').Append(kv.Key).Append('=').Append(kv.Value);
                    args = b.ToString();
                }
                string last = "";
                try { last = RunPy(args); } catch (Exception ex) { Log.W("ac screen: " + ex.Message); }      // W0-2: python missing or locked: log it, keep the loop (and `working`) right
                Log.W("ac screen: " + args + " -> " + (last.Length > 0 ? last : "no answer"));
                lock (gate) { sending.Clear(); }
            }
        }

        // while the AC screen is open: read the AC every 20 s, so a change made with the remote or the app shows too
        static void WatchOnce()
        {
            try
            {
                bool due;
                lock (gate) due = DateTime.UtcNow < watchedUntil && !working && (DateTime.UtcNow - readAt).TotalSeconds > 20;
                if (due && Connected()) RunPy("status", false);      // a status read never waits for another call
            }
            catch (Exception ex) { Log.W("ac screen: " + ex.Message); }
        }

        // GET /ac (the AC screen and its opener key). ?live=1 = the screen is open, keep it fresh.
        public static string Json(bool live)
        {
            if (live) lock (gate) watchedUntil = DateTime.UtcNow.AddSeconds(5);
            if (!Connected()) return "{\"connected\":false}";
            Dictionary<string, object> st = State();
            string power, mode, temp, fan; bool busy;
            lock (gate) { power = Cur(st, "power"); mode = Cur(st, "mode"); temp = Cur(st, "temp"); fan = Cur(st, "fan"); busy = working || want.Count > 0; }
            double tc; if (!double.TryParse(temp, NumberStyles.Float, CultureInfo.InvariantCulture, out tc)) { tc = 22; temp = "22.0"; }      // W0-2: a bad value must not throw
            double at = Num(st, "at", 0), age = at > 0 ? (DateTime.UtcNow - new DateTime(1970, 1, 1)).TotalSeconds - at : -1;
            CultureInfo ci = CultureInfo.InvariantCulture;
            return "{\"connected\":true,\"read\":" + (st.Count > 0 ? "true" : "false") +
                ",\"on\":" + (power == "1" ? "true" : "false") + ",\"mode\":" + mode + ",\"fan\":" + fan +
                ",\"target_c\":" + temp + ",\"target_f\":" + Math.Round(tc * 9 / 5 + 32).ToString(ci) +
                ",\"room_f\":" + (st.ContainsKey("room_f") && st["room_f"] != null ? ((int)Num(st, "room_f", 0)).ToString(ci) : "null") +
                ",\"auto\":" + (Bool(st, "auto") ? "true" : "false") + ",\"paused\":" + (Bool(st, "paused") ? "true" : "false") +
                ",\"on_above_f\":" + ((int)Num(st, "on_above_f", 76)).ToString(ci) + ",\"off_below_f\":" + ((int)Num(st, "off_below_f", 72)).ToString(ci) +
                ",\"busy\":" + (busy ? "true" : "false") + ",\"age\":" + Math.Round(age).ToString(ci) + "}";
        }
    }
}
