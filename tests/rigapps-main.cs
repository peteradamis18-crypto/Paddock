// Entry point for tests\rig-apps-test.ps1 only (G1): compiled together with dash\src\*.cs (csc /main:IRDash.RigAppsMain) into a
// throw-away exe in %TEMP%. RigApps' seams are stubbed: which processes run, which exes are installed, and the launcher (it only
// records the call), so nothing here ever starts, stops or looks at a real SimHub, Simucube Tuner or ButtKicker app. SimHub's device
// settings come from a throw-away folder the test fills. The one real file read is SimHub's own DF-8 settings (read only, shared).
//   rigapps.exe <fixture devices dir> <real SimHub devices dir> <log file>
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class RigAppsMain
    {
        static int pass, fail;
        static void Ok(string what, bool cond, string why) { if (cond) { pass++; Console.WriteLine("  ok   " + what); } else { fail++; Console.WriteLine("  FAIL " + what + (string.IsNullOrEmpty(why) ? "" : "  (" + why + ")")); } }
        static readonly HashSet<string> up = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        static readonly HashSet<string> installed = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        static readonly List<string> launched = new List<string>();
        static bool launchComesUp;
        static int Words(string s) { int n = 0; foreach (string w in s.Split(' ')) if (w.Trim().Length > 0) n++; return n; }

        static void Rig(string simhub, string wheel, string bk)      // each: "up" | "down" | "absent"
        {
            up.Clear(); installed.Clear();
            string[] st = { simhub, wheel, bk };
            for (int i = 0; i < 3; i++)
            {
                RigApps.App a = RigApps.List[i];
                if (st[i] == "up") { up.Add(a.Proc); installed.Add(a.Exe); }
                else if (st[i] == "down") installed.Add(a.Exe);
            }
        }
        static string Health()
        {
            StringBuilder sb = new StringBuilder("{\"apps\":[{\"id\":\"deck\",\"name\":\"Stream Deck\",\"state\":\"ok\"}");
            RigApps.HealthJson(sb); sb.Append("]}");
            return sb.ToString();
        }
        static Dictionary<string, Dictionary<string, object>> Apps(string json)
        {
            var d = new Dictionary<string, Dictionary<string, object>>();
            var root = (Dictionary<string, object>)new JavaScriptSerializer().DeserializeObject(json);
            foreach (object o in (object[])root["apps"]) { var a = (Dictionary<string, object>)o; d[(string)a["id"]] = a; }
            return d;
        }
        static string G(Dictionary<string, object> a, string k) { object v; return a != null && a.TryGetValue(k, out v) ? Convert.ToString(v) : null; }

        static int Main(string[] args)
        {
            string fixDir = args[0], realDir = args[1]; Log.FilePath = args[2];
            RigApps.Running = delegate (string proc, double age) { return up.Contains(proc); };
            RigApps.Installed = delegate (string exe) { return installed.Contains(exe); };
            RigApps.Launch = delegate (string exe, string a) { launched.Add(exe + "|" + a); if (launchComesUp) foreach (RigApps.App x in RigApps.List) if (x.Exe == exe) up.Add(x.Proc); };
            RigApps.SimHubDevices = Path.Combine(fixDir, "flags-only");
            const string P = "SSG 8x8 Matrix - Flags Only";

            Console.WriteLine("1. the three apps: names, processes, paths (the ones irdeck rigon starts)");
            Ok("simhub = SimHubWPF, C:\\Program Files (x86)\\SimHub\\SimHubWPF.exe, no arguments", RigApps.Find("simhub").Proc == "SimHubWPF" && RigApps.Find("simhub").Exe == @"C:\Program Files (x86)\SimHub\SimHubWPF.exe" && RigApps.Find("simhub").Args == "", null);
            Ok("wheel = sc-tuner, C:\\Program Files\\SimucubeTuner\\sc-tuner.exe --tray", RigApps.Find("wheel").Proc == "sc-tuner" && RigApps.Find("wheel").Exe == @"C:\Program Files\SimucubeTuner\sc-tuner.exe" && RigApps.Find("wheel").Args == "--tray", null);
            Ok("bk = bk-connect, C:\\Program Files\\ButtKicker\\connect\\bk-connect.exe --minimized", RigApps.Find("bk").Proc == "bk-connect" && RigApps.Find("bk").Exe == @"C:\Program Files\ButtKicker\connect\bk-connect.exe" && RigApps.Find("bk").Args == "--minimized", null);

            Console.WriteLine("2. health list (the RIG page's rows): ok and failing states");
            Rig("up", "up", "up");
            var h = Apps(Health());
            Ok("all three up: simhub/wheel/bk state ok, why \"running\", names Flag lights / Wheel / ButtKicker", G(h["simhub"], "state") == "ok" && G(h["wheel"], "state") == "ok" && G(h["bk"], "state") == "ok" && G(h["bk"], "why") == "running" &&
               G(h["simhub"], "name") == "Flag lights" && G(h["wheel"], "name") == "Wheel" && G(h["bk"], "name") == "ButtKicker", Health());
            Ok("SimHub up with the Flags Only profile saved: profile \"ok\"", G(h["simhub"], "profile") == "ok", Health());
            Ok("the deck entry before them is untouched (valid JSON, 4 apps)", h.Count == 4 && h.ContainsKey("deck"), Health());
            Rig("down", "up", "up"); h = Apps(Health());
            Ok("SimHub down: simhub state \"off\", why \"not running\"; the other two ok", G(h["simhub"], "state") == "off" && G(h["simhub"], "why") == "not running" && G(h["wheel"], "state") == "ok", Health());
            Rig("up", "down", "up"); h = Apps(Health());
            Ok("Simucube Tuner down: wheel \"off\" / \"not running\"", G(h["wheel"], "state") == "off" && G(h["wheel"], "why") == "not running" && G(h["simhub"], "state") == "ok", Health());
            Rig("up", "up", "down"); h = Apps(Health());
            Ok("HaptiConnect down: bk \"off\" / \"not running\"", G(h["bk"], "state") == "off" && G(h["bk"], "why") == "not running", Health());
            Rig("absent", "absent", "absent"); h = Apps(Health());
            Ok("none installed: none listed (like CrewChief and the overlays)", !h.ContainsKey("simhub") && !h.ContainsKey("wheel") && !h.ContainsKey("bk") && h.Count == 1, Health());
            RigApps.SimHubDevices = Path.Combine(fixDir, "other-profile");
            Rig("up", "up", "up"); h = Apps(Health());
            Ok("SimHub up with another flag profile saved: simhub state \"profile\", why \"wrong profile\"", G(h["simhub"], "state") == "profile" && G(h["simhub"], "why") == "wrong profile" && G(h["simhub"], "profile") == "other", Health());
            RigApps.SimHubDevices = Path.Combine(fixDir, "none");
            h = Apps(Health());
            Ok("no DF-8 settings file: SimHub up still counts as ok, profile \"unknown\" (said, not guessed)", G(h["simhub"], "state") == "ok" && G(h["simhub"], "profile") == "unknown", Health());

            Console.WriteLine("3. Rig Doctor's items (name, state, a 2-4 word reason)");
            RigApps.SimHubDevices = Path.Combine(fixDir, "flags-only");
            Rig("up", "up", "up");
            string[] i1 = Doctor.CheckRigAppForTest("simhub"), i2 = Doctor.CheckRigAppForTest("wheel"), i3 = Doctor.CheckRigAppForTest("bk");
            Ok("up: \"SimHub running\" / \"Simucube Tuner running\" / \"HaptiConnect running\", state ok, no fix", i1[2] == "ok" && i1[3] == "SimHub running" && i2[3] == "Simucube Tuner running" && i3[3] == "HaptiConnect running" && i1[4] == "" && i3[2] == "ok", string.Join(" / ", i1) + " | " + string.Join(" / ", i3));
            Ok("item names: Flag lights (SimHub), Wheel (Simucube Tuner), ButtKicker (HaptiConnect)", i1[1] == "Flag lights (SimHub)" && i2[1] == "Wheel (Simucube Tuner)" && i3[1] == "ButtKicker (HaptiConnect)", null);
            Rig("down", "down", "down");
            i1 = Doctor.CheckRigAppForTest("simhub"); i2 = Doctor.CheckRigAppForTest("wheel"); i3 = Doctor.CheckRigAppForTest("bk");
            Ok("down: state bad, \"SimHub not running\" / \"Simucube Tuner not running\" / \"HaptiConnect not running\", fix \"Press RIG ON\"", i1[2] == "bad" && i2[2] == "bad" && i3[2] == "bad" && i1[3] == "SimHub not running" && i2[3] == "Simucube Tuner not running" && i3[3] == "HaptiConnect not running" && i3[4] == "Press RIG ON", string.Join(" / ", i1));
            Rig("absent", "absent", "absent");
            i1 = Doctor.CheckRigAppForTest("bk");
            Ok("not installed: warn \"HaptiConnect not installed\" (never installs)", i1[2] == "warn" && i1[3] == "HaptiConnect not installed", string.Join(" / ", i1));
            string[] f1 = Doctor.CheckFlagProfileForTest();
            Ok("flag profile saved as Flags Only: ok \"Flags Only profile\"", f1[0] == "simhub_profile" && f1[2] == "ok" && f1[3] == "Flags Only profile", string.Join(" / ", f1));
            RigApps.SimHubDevices = Path.Combine(fixDir, "other-profile"); f1 = Doctor.CheckFlagProfileForTest();
            Ok("another profile saved: bad \"Wrong flag profile\", fix \"Pick Flags Only in SimHub\"", f1[2] == "bad" && f1[3] == "Wrong flag profile" && f1[4] == "Pick Flags Only in SimHub", string.Join(" / ", f1));
            RigApps.SimHubDevices = Path.Combine(fixDir, "zero-id"); f1 = Doctor.CheckFlagProfileForTest();
            Ok("no active profile id (all zeros): warn \"Flag profile unread\"", f1[2] == "warn" && f1[3] == "Flag profile unread", string.Join(" / ", f1));
            RigApps.SimHubDevices = Path.Combine(fixDir, "none"); f1 = Doctor.CheckFlagProfileForTest();
            Ok("no DF-8 settings: warn \"Flag profile unread\"", f1[2] == "warn" && f1[3] == "Flag profile unread", string.Join(" / ", f1));
            RigApps.SimHubDevices = Path.Combine(fixDir, "backup-only"); f1 = Doctor.CheckFlagProfileForTest();
            Ok("a DF-8 file only under _Backups is not read: \"Flag profile unread\"", f1[3] == "Flag profile unread", string.Join(" / ", f1));
            bool short_ = true;
            foreach (string id in new[] { "simhub", "wheel", "bk" }) foreach (string s in new[] { "up", "down", "absent" }) { Rig(s, s, s); if (Words(Doctor.CheckRigAppForTest(id)[3]) > 4) short_ = false; }
            Ok("every reason is 2-4 words", short_, null);

            Console.WriteLine("4. the fix: starts only an installed app that is not running, from its known exe, with rigon's arguments");
            Rig("up", "up", "up"); launched.Clear();
            Ok("all running: nothing started", RigApps.StartIfDown("simhub", 1) == null && RigApps.StartIfDown("wheel", 1) == null && RigApps.StartIfDown("bk", 1) == null && launched.Count == 0, string.Join(",", launched));
            Rig("absent", "absent", "absent"); launched.Clear();
            Ok("not installed: nothing started (never installs or downloads)", RigApps.StartIfDown("bk", 1) == null && launched.Count == 0, string.Join(",", launched));
            Rig("up", "up", "down"); launched.Clear(); launchComesUp = true;
            string did = RigApps.StartIfDown("bk", 1);
            Ok("HaptiConnect down: one launch of C:\\Program Files\\ButtKicker\\connect\\bk-connect.exe --minimized, \"started bk-connect\"", did == "started bk-connect" && launched.Count == 1 && launched[0] == @"C:\Program Files\ButtKicker\connect\bk-connect.exe|--minimized", did + " " + string.Join(",", launched));
            Rig("down", "up", "up"); launched.Clear(); launchComesUp = false;
            did = RigApps.StartIfDown("simhub", 1);
            Ok("SimHub down and it does not come up: one launch, the fix reports nothing done (null)", did == null && launched.Count == 1 && launched[0] == @"C:\Program Files (x86)\SimHub\SimHubWPF.exe|", string.Join(",", launched));
            Rig("up", "down", "up"); launched.Clear(); launchComesUp = true;
            did = RigApps.StartIfDown("wheel", 1);
            Ok("Simucube Tuner down: one launch with --tray", did == "started sc-tuner" && launched.Count == 1 && launched[0] == @"C:\Program Files\SimucubeTuner\sc-tuner.exe|--tray", string.Join(",", launched));

            Console.WriteLine("5. this PC's real SimHub settings (read only)");
            if (Directory.Exists(realDir))
            {
                RigApps.SimHubDevices = realDir;
                string name; string st = RigApps.FlagProfileState(out name);
                Console.WriteLine("  info this PC's saved DF-8 matrix profile: " + st + " \"" + name + "\"");
                Ok("the real file is read: the saved DF-8 profile is known (ok or other, not unknown)", st == "ok" || st == "other", st);
            }
            else Console.WriteLine("  info SimHub's device folder is not on this PC: nothing to read");
            Console.WriteLine("7. W21-A: the app checks over a pretend minute (the health part asks every 4 s)");
            RigApps.SimHubDevices = Path.Combine(fixDir, "flags-only");
            Rig("up", "up", "up");
            DateTime clock = new DateTime(2026, 12, 4, 23, 30, 0, DateTimeKind.Utc);
            RigApps.Clock = delegate { return clock; };
            RigApps.Running = RigApps.UpCached;
            int lists = 0;
            RigApps.ProcLook = delegate (string[] names, int age) { lists++; bool[] r = new bool[names.Length]; for (int i = 0; i < names.Length; i++) r[i] = up.Contains(names[i]); return r; };
            RigApps.Forget();
            int checks0 = RigApps.Checks; int goneAt = -1;
            for (int s = 0; s < 60; s += 4)
            {
                if (s == 20) up.Remove("bk-connect");                  // HaptiConnect dies at 20 s
                if (goneAt < 0 && G(Apps(Health())["bk"], "state") == "off") goneAt = s;
                clock = clock.AddSeconds(4);
            }
            int checks = RigApps.Checks - checks0;
            Console.WriteLine("  info 15 health asks in a minute: " + checks + " app checks, " + lists + " list looks; HaptiConnect gone at 20 s shown at " + goneAt + " s");
            Ok("at most 6 app checks a minute, each ONE list look for every app (" + checks + " checks, " + lists + " looks)", checks >= 1 && checks <= 6 && lists == checks, null);
            Ok("an app that dies shows within 10 s (died at 20 s, shown at " + goneAt + " s)", goneAt >= 20 && goneAt <= 30, null);
            Ok("CrewChief, the overlays, the deck and iRacing's UI are in the same one look", Array.IndexOf(RigApps.Watched, "CrewChiefV4") >= 0 && Array.IndexOf(RigApps.Watched, "irdashies") >= 0 && Array.IndexOf(RigApps.Watched, "StreamDeck") >= 0 && Array.IndexOf(RigApps.Watched, "iRacingUI") >= 0, null);
            // the real kernel list (read only): the same minute makes no .NET process scan
            RigApps.ProcLook = SimWatch.Each; RigApps.Forget();
            long scans0 = Proc.Scans, passes0 = SimWatch.Passes; checks0 = RigApps.Checks;
            for (int s = 0; s < 60; s += 4) { Health(); RigApps.UpCached("CrewChiefV4", RigApps.EverySec); clock = clock.AddSeconds(4); }
            Console.WriteLine("  info the real list: " + (RigApps.Checks - checks0) + " app checks, " + (SimWatch.Passes - passes0) + " kernel passes, " + (Proc.Scans - scans0) + " .NET scans");
            Ok("with the real list: no GetProcessesByName (Proc.Scans unchanged) and at most 6 kernel passes", Proc.Scans == scans0 && SimWatch.Passes - passes0 <= 6 && RigApps.Checks - checks0 <= 6, null);
            RigApps.Clock = null;

            Log.Flush(2000);
            Console.WriteLine(pass + " passed, " + fail + " failed.");
            return fail;
        }
    }
}
