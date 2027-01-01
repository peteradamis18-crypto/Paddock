// G1 (docs/rework/1000x/PLAN.md): the rig's own device apps, so RIG and Rig Doctor never say "ready" while one is dead.
//   SimHub (SimHubWPF)        drives the DF-8 flag box with the profile "SSG 8x8 Matrix - Flags Only"
//   Simucube Tuner (sc-tuner) the wheelbase software (the base's "True Drive" successor on this PC)
//   HaptiConnect (bk-connect) the ButtKicker software: it turns the sim's telemetry into the ButtKicker's signal
// The same paths and arguments irdeck rigon starts them with (src/irdeck.cs). Only read here: process lists and SimHub's saved
// device settings. Starting one is Rig Doctor's fix (doctor.cs), the way it starts CrewChief: known exe, not running, nothing else.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

namespace IRDash
{
    static class RigApps
    {
        public sealed class App { public string Id, Name, Proc, Exe, Args; }
        public static readonly string SensitExe = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"SensitHaptics Cockpit V2\cockpit_v2.exe");
        public static readonly App[] List = {
            new App { Id = "simhub", Name = "Flag lights", Proc = "SimHubWPF", Exe = @"C:\Program Files (x86)\SimHub\SimHubWPF.exe", Args = "" },
            new App { Id = "wheel", Name = "Wheel", Proc = "sc-tuner", Exe = @"C:\Program Files\SimucubeTuner\sc-tuner.exe", Args = "--tray" },
            new App { Id = "sensit", Name = "Haptics", Proc = "cockpit_v2", Exe = SensitExe, Args = "--autostarted" },
        };
        public const string FlagProfile = "SSG 8x8 Matrix - Flags Only";

        // seams for tests/rig-apps-test.ps1 (a stub never starts or stops a real app): is it running (maxAge 0 = look now), is it installed,
        // and where SimHub keeps its device settings
        public static Func<string, double, bool> Running = UpCached;

        // W21-A: every app the screens list (these three, CrewChief, the overlays, the deck, iRacing's UI) is looked for in ONE pass
        // of the kernel's list (SimWatch), at most every EverySec, never with GetProcessesByName (a .NET object per program, about
        // 4 ms a name). A fault (an app gone) shows within 10 s. maxAge 0 (the Doctor's own check, its fix) looks now.
        public const double EverySec = 10;
        public const double HealthSec = 9;      // W23-A: the health part is made every 10 s and asks for a look older than 9 s, so a fault shows within 10 s
        public static readonly string[] Watched = { "SimHubWPF", "sc-tuner", "cockpit_v2", "CrewChiefV4", "irdashies", "StreamDeck", "iRacingUI" };
        public static Func<string[], int, bool[]> ProcLook = SimWatch.Each;      // names, max age of a kept pass in ms -> up per name (tests: a pretend list)
        public static Func<DateTime> Clock;                                      // tests: a pretend clock
        public static int Checks;                                                // list looks made (at most 6 a minute)
        static bool[] seen; static DateTime seenAt = DateTime.MinValue;
        static readonly object seenGate = new object();
        static DateTime Now { get { return Clock != null ? Clock() : DateTime.UtcNow; } }

        public static bool UpCached(string proc, double maxAge)
        {
            int i = Array.FindIndex(Watched, delegate (string w) { return string.Equals(w, proc, StringComparison.OrdinalIgnoreCase); });
            if (i < 0 || maxAge <= 0) { bool[] one = ProcLook(new[] { proc }, 0); return one.Length > 0 && one[0]; }
            lock (seenGate)
            {
                DateTime now = Now;
                if (seen == null || (now - seenAt).TotalSeconds >= maxAge || now < seenAt)
                {
                    seen = ProcLook(Watched, 1000);      // a pass the sim look made in the last second answers too
                    seenAt = now; Checks++;
                }
                return seen[i];
            }
        }
        public static void Forget() { lock (seenGate) seen = null; }
        public static Func<string, bool> Installed = File.Exists;
        public static string SimHubDevices = @"C:\Program Files (x86)\SimHub\PluginsData\Common\Devices";

        public static Action<string, string> Launch = delegate (string exe, string args)
        {
            ProcessStartInfo psi = new ProcessStartInfo(exe, args ?? ""); psi.UseShellExecute = true; psi.WorkingDirectory = Path.GetDirectoryName(exe);
            using (Process p = Process.Start(psi)) { }
        };

        public static App Find(string id) { foreach (App a in List) if (a.Id == id) return a; return null; }

        // Rig Doctor's fix (doctor.cs), the CrewChief way: start it from its known exe only when it is installed and not running, with the
        // arguments rigon uses; never installs, downloads or changes a setting. Returns what it did, or null.
        public static string StartIfDown(string id, int waitSec)
        {
            App a = Find(id);
            if (a == null || Running(a.Proc, 0) || !Installed(a.Exe)) return null;
            Log.W("rig apps: starting " + a.Proc + " (Rig Doctor)");
            Launch(a.Exe, a.Args);
            for (int i = 0; i < waitSec * 4 && !Running(a.Proc, 0); i++) System.Threading.Thread.Sleep(250);
            Forget();      // the screens show it up at their next look, not 10 s later
            return Running(a.Proc, 0) ? "started " + a.Proc : null;
        }

        // what one app is doing: State ok | off | profile | error (SimHub up but USB/COM10 error or wrong flag profile); Why = 2-4 words for the screen
        public sealed class Look { public string Id, Name, State, Why, Profile; public bool Installed, Up; }
        public static Look Of(App a, double maxAge)
        {
            Look l = new Look(); l.Id = a.Id; l.Name = a.Name; l.Profile = "";
            l.Up = Running(a.Proc, maxAge); l.Installed = l.Up || Installed(a.Exe);
            if (!l.Installed) { l.State = "off"; l.Why = "not installed"; return l; }
            if (!l.Up) { l.State = "off"; l.Why = "not running"; return l; }
            l.State = "ok"; l.Why = "running";
            if (a.Id == "simhub")
            {
                string name; string p = FlagProfileState(out name); l.Profile = p;
                string errWhy;
                if (AudioSync.SimHubHasRecentUsbErrors(out errWhy)) { l.State = "error"; l.Why = errWhy; }
                else if (p == "other") { l.State = "profile"; l.Why = "wrong profile"; }
            }
            return l;
        }

        // The DF-8's matrix profile as SimHub last saved it (it writes its settings when it closes, so this is the saved choice, not a
        // live reading; SimHub's web server on :8888 has no call for it). ok = "SSG 8x8 Matrix - Flags Only"; other = another profile
        // (name says which); unknown = no DF-8 settings file, or it could not be read. Cached by the file's write time.
        static string cacheKey = "", cacheState = "unknown", cacheName = "", dfFile;
        public static string FlagProfileState(out string name)
        {
            name = "";
            try
            {
                string file; lock (typeof(RigApps)) file = dfFile;
                if (file == null || !file.StartsWith(SimHubDevices, StringComparison.OrdinalIgnoreCase) || !File.Exists(file))
                {
                    file = null;      // found once, then only its write time is looked at
                    if (Directory.Exists(SimHubDevices))
                        foreach (string dir in Directory.GetDirectories(SimHubDevices))
                        {
                            if (Path.GetFileName(dir).StartsWith("_")) continue;      // _Backups
                            string f = Path.Combine(dir, "settings.json");
                            if (File.Exists(f) && ReadShared(f).IndexOf("\"SSG Racing DF-8\"", StringComparison.Ordinal) >= 0) { file = f; break; }
                        }
                    lock (typeof(RigApps)) dfFile = file;
                }
                if (file == null) return "unknown";
                string key = file + "|" + File.GetLastWriteTimeUtc(file).Ticks;
                lock (typeof(RigApps)) if (key == cacheKey) { name = cacheName; return cacheState; }
                string st = ProfileIn(ReadShared(file), out name);
                lock (typeof(RigApps)) { cacheKey = key; cacheState = st; cacheName = name; }
                return st;
            }
            catch (Exception ex) { Log.W("rig apps: SimHub settings: " + ex.Message); return "unknown"; }
        }

        // the "matrix" block's activeProfileId, and the profile of that id's name (JSON by hand: the two regexes, nothing more)
        public static string ProfileIn(string json, out string name)
        {
            name = "";
            int m = json.IndexOf("\"matrix\"", StringComparison.Ordinal);
            if (m < 0) return "unknown";
            Match id = Regex.Match(json.Substring(m), "\"activeProfileId\"\\s*:\\s*\"([0-9a-fA-F-]{36})\"");
            if (!id.Success || id.Groups[1].Value.Trim('0', '-').Length == 0) return "unknown";
            Match n = Regex.Match(json.Substring(m), "\"Name\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"\\s*,\\s*\"ProfileId\"\\s*:\\s*\"" + Regex.Escape(id.Groups[1].Value) + "\"");
            if (!n.Success) return "unknown";
            name = Regex.Unescape(n.Groups[1].Value);
            return name == FlagProfile ? "ok" : "other";
        }

        static string ReadShared(string path)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (StreamReader r = new StreamReader(fs, Encoding.UTF8)) return r.ReadToEnd();
        }

        // the health list's entries (irdash.cs Watch.Json): listed only when installed, like CrewChief and the overlays
        public static void HealthJson(StringBuilder sb)
        {
            foreach (App a in List)
            {
                Look l = Of(a, HealthSec);
                if (!l.Installed) continue;
                if (sb[sb.Length - 1] == '}') sb.Append(',');
                sb.Append("{\"id\":").Append(Json_.S(a.Id)).Append(",\"name\":").Append(Json_.S(a.Name)).Append(",\"state\":").Append(Json_.S(l.State))
                  .Append(",\"why\":").Append(Json_.S(l.Why));
                if (a.Id == "simhub") sb.Append(",\"profile\":").Append(Json_.S(l.Up ? l.Profile : ""));
                sb.Append('}');
            }
        }
    }
}
