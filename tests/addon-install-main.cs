// Test main for dash\src\addon.cs (tests\addon-install-test.ps1 compiles both). Prints "  ok ..." / "  FAIL ..." lines.
// args: <tmp dir>. The file moves are real (scratch folders); stopping/starting Stream Deck and the connect wait are hooks.
// Log, Json_, Showcase and IRDeck.DeckProfile are tiny stand-ins so addon.cs compiles alone.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using IRDash;

namespace IRDash
{
    static class Log { public static List<string> Lines = new List<string>(); public static void W(string m) { Lines.Add(m); } }
    static class Json_ { public static string S(string s) { return "\"" + (s ?? "").Replace("\\", "\\\\").Replace("\"", "\\\"") + "\""; } }
    // W59-A: DeckPollAge is 1 s until a test calls Sim(); then it is the time since the pretend add-on's last request (Poll)
    static class Showcase
    {
        static bool sim; static DateTime at = DateTime.MinValue; static string route = "-";
        public static void Sim(bool on) { sim = on; at = DateTime.MinValue; route = "-"; }
        public static void Poll(string r) { at = DateTime.Now; route = r; }
        public static double DeckPollAge { get { return !sim ? 1 : (at == DateTime.MinValue ? double.MaxValue : (DateTime.Now - at).TotalSeconds); } }
        public static string DeckPollRoute { get { return route; } }
    }
}
namespace IRDeck
{
    static class DeckProfile { public static string ProfileDir() { return "x"; } public static string SetCurrentToMain(string d) { return "already"; } }
}

static class AddonTest
{
    static int pass, fail;
    static void Check(string what, bool ok) { if (ok) { pass++; Console.WriteLine("  ok    " + what); } else { fail++; Console.WriteLine("  FAIL  " + what); } }

    static void Make(string dir, string ver, string marker)
    {
        Directory.CreateDirectory(Path.Combine(dir, "img"));
        File.WriteAllText(Path.Combine(dir, "manifest.json"), "{\r\n  \"UUID\": \"com.peter.rigintro\",\r\n  \"Version\": \"" + ver + "\"\r\n}");
        File.WriteAllText(Path.Combine(dir, "plugin.html"), "<html>" + marker + "</html>");
        File.WriteAllBytes(Path.Combine(dir, "img", "tile.png"), new byte[] { 1, 2, 3, 4, (byte)marker.Length });
        File.WriteAllBytes(Path.Combine(dir, "RigRaces.streamDeckProfile"), Encoding.ASCII.GetBytes("profile-" + marker));
    }
    static bool Same(string a, string b)
    {
        List<string> fa = new List<string>(Directory.GetFiles(a, "*", SearchOption.AllDirectories)), fb = new List<string>(Directory.GetFiles(b, "*", SearchOption.AllDirectories));
        if (fa.Count != fb.Count) return false;
        foreach (string f in fa)
        {
            string o = Path.Combine(b, f.Substring(a.Length).TrimStart('\\'));
            if (!File.Exists(o)) return false;
            byte[] x = File.ReadAllBytes(f), y = File.ReadAllBytes(o);
            if (x.Length != y.Length) return false;
            for (int i = 0; i < x.Length; i++) if (x[i] != y[i]) return false;
        }
        return true;
    }

    // the fake Stream Deck app: Stop kills it (exit 1), Start starts it; armed through AfterOldAside it goes away again a few polls
    // after the start (exit 2, as on 2026-12-04 11:02:04) and comes back by itself after backAfter polls (-1 = never)
    static int stops, starts, polls; static bool connect, up, lockAlways;
    static int upPolls, gonePolls, exitAgainAt, backAfter;
    static string lockPath;
    static void Reset(bool conn) { stops = 0; starts = 0; polls = 0; connect = conn; up = true; lockAlways = true; upPolls = 0; gonePolls = -1; exitAgainAt = -1; backAfter = -1; AddOn.AfterOldAside = null; Log.Lines.Clear(); }
    static int At(string start) { return Log.Lines.FindIndex(delegate (string l) { return l.StartsWith(start); }); }

    static int Main(string[] args)
    {
        string tmp = args[0]; Directory.CreateDirectory(tmp);
        string plugins = Path.Combine(tmp, "Plugins"), staged = Path.Combine(tmp, "staged"), inst = Path.Combine(plugins, "com.peter.rigintro.sdPlugin");
        Directory.CreateDirectory(plugins); lockPath = Path.Combine(tmp, "deck-build.lock");
        AddOn.PluginsDir = plugins; AddOn.StagedDir = staged; AddOn.LockDir = tmp;
        AddOn.WaitSeconds = 3; AddOn.StableSeconds = 0.3; AddOn.RestartAfterSeconds = 0.6; AddOn.PollMs = 20;
        AddOn.StopDeck = delegate { stops++; up = false; if (File.Exists(lockPath) == false) throw new Exception("no lock while Stream Deck is down"); };
        AddOn.StartDeck = delegate { starts++; up = true; upPolls = 0; gonePolls = -1; };
        AddOn.DeckRunning = delegate
        {
            polls++; if (!File.Exists(lockPath)) lockAlways = false;
            if (up) { upPolls++; if (exitAgainAt >= 0 && upPolls == exitAgainAt) { up = false; exitAgainAt = -1; gonePolls = 0; } }
            else if (gonePolls >= 0) { gonePolls++; if (backAfter >= 0 && gonePolls >= backAfter) { up = true; upPolls = 0; gonePolls = -1; } }
            return up;
        };
        AddOn.AddOnConnected = delegate (DateTime since) { return connect && up && upPolls >= 2; };   // the add-on's first poll comes a moment after the app
        int code; string r;

        // 1. lower installed version -> replaced
        Make(inst, "1.9.1.0", "old"); Make(staged, "1.9.2.0", "newer"); Reset(true);
        Check("Status before: installed 1.9.1.0, staged 1.9.2.0", AddOn.Status().Contains("\"installed\":\"1.9.1.0\"") && AddOn.Status().Contains("\"staged\":\"1.9.2.0\""));
        r = AddOn.Install(out code);
        Check("lower version: 200 'installed and running' (" + r + ")", code == 200 && r.Contains("Add-on 1.9.2.0 installed and running"));
        Check("lower version: stop once, start once, then the settle wait (" + polls + " polls, the lock held on every one)", stops == 1 && starts == 1 && polls >= 5 && lockAlways);
        Check("lower version: /api/addon update = done 1.9.2.0, 0 exits, an end time", AddOn.Status().Contains("\"update\":{\"state\":\"done\",\"version\":\"1.9.2.0\"") && AddOn.Status().Contains("\"exits\":0") && !AddOn.Status().Contains("\"ended\":\"\""));
        Check("lower version: files replaced byte for byte", Same(staged, inst) && AddOn.Version(inst) == "1.9.2.0");
        Check("lower version: no .old / .new left, lock file gone", !Directory.Exists(inst + ".old") && !Directory.Exists(inst + ".new") && !File.Exists(Path.Combine(tmp, "deck-build.lock")));
        Check("lower version: log says installing 1.9.2.0 over 1.9.1.0 and the connect time", Log.Lines.Exists(delegate (string l) { return l == "addon: installing 1.9.2.0 over 1.9.1.0"; }) && Log.Lines.Exists(delegate (string l) { return l.StartsWith("addon: Stream Deck back, add-on connected after "); }));

        // 2. same version -> nothing happens
        Reset(true);
        r = AddOn.Install(out code);
        Check("same version: 200 'already installed' (" + r + ")", code == 200 && r.Contains("Add-on 1.9.2.0 is already installed"));
        Check("same version: no stop, no start, no wait", stops == 0 && starts == 0 && polls == 0);

        // 3. a copy that fails (a staged file held open) -> old one untouched, Stream Deck started again
        Directory.Delete(staged, true); Directory.Delete(inst, true); Make(inst, "1.9.1.0", "old"); Make(staged, "1.9.3.0", "third"); Reset(true);
        string keep = Path.Combine(tmp, "keep-old"); Make(keep, "1.9.1.0", "old");
        using (FileStream lk = new FileStream(Path.Combine(staged, "plugin.html"), FileMode.Open, FileAccess.Read, FileShare.None))
        {
            r = AddOn.Install(out code);
        }
        Check("copy failure: 409 and the words say the old one is back (" + r + ")", code == 409 && r.Contains("was not installed") && r.Contains("the old one is back"));
        Check("copy failure: the old folder is untouched, nothing left beside it", Same(keep, inst) && !Directory.Exists(inst + ".old") && !Directory.Exists(inst + ".new"));
        Check("copy failure: Stream Deck was stopped and started again, no connect wait", stops == 1 && starts == 1 && polls == 0 && !File.Exists(Path.Combine(tmp, "deck-build.lock")));

        // 4. a failure after the old one was moved aside -> moved back
        Reset(true); AddOn.AfterOldAside = delegate { throw new Exception("disk went away"); };
        r = AddOn.Install(out code);
        Check("swap failure: 409 and 'old one is back' (" + r + ")", code == 409 && r.Contains("the old one is back"));
        Check("swap failure: old folder back untouched, no .old/.new", Same(keep, inst) && !Directory.Exists(inst + ".old") && !Directory.Exists(inst + ".new"));
        AddOn.AfterOldAside = null;

        // 5. connect timeout -> 409 with the look-at-the-deck words, files stay in place
        Reset(false);
        r = AddOn.Install(out code);
        Check("connect timeout: 409 'copied, but it has not connected yet \u00B7 look at the deck' (" + r + ")", code == 409 && r.Contains("Add-on 1.9.3.0 copied, but it has not connected yet \u00B7 look at the deck"));
        Check("connect timeout: the new files are in place", Same(staged, inst) && polls > 0);
        Check("connect timeout: /api/addon update = failed, with the words", AddOn.Status().Contains("\"state\":\"failed\"") && AddOn.Status().Contains("has not connected yet"));

        // 5b. W10-B, 2026-12-04 11:01:57-11:02:18: the app comes back, the add-on connects, the app exits AGAIN (armed through
        // AfterOldAside, between the old folder going aside and the new one landing) and comes back by itself. Done only after that.
        Directory.Delete(staged, true); Make(staged, "1.9.3.5", "again"); Reset(true);
        AddOn.AfterOldAside = delegate { exitAgainAt = 4; backAfter = 10; };
        DateTime w0 = DateTime.Now;
        r = AddOn.Install(out code);
        double took = (DateTime.Now - w0).TotalSeconds;
        Check("second exit: 200 'installed and running' (" + r + ")", code == 200 && r.Contains("Add-on 1.9.3.5 installed and running"));
        Check("second exit: the fake app exited twice (the stop and once more) and came back by itself: one stop, one start", stops == 1 && starts == 1);
        int gone = At("addon: Stream Deck went away again "), done = At("addon: Stream Deck went away again during the update (1 time), add-on back after ");
        Check("second exit: logged as part of the update, then the end with the count (" + string.Join(" / ", Log.Lines.ToArray()) + ")", gone >= 0 && done > gone && Log.Lines[gone].Contains("part of the update"));
        Check("second exit: no 'connected' line before the app settled (the old code said done after the first return)", At("addon: Stream Deck back, add-on connected after ") < 0);
        Check("second exit: the deck lock was held through the whole wait and is gone after", lockAlways && !File.Exists(lockPath));
        Check("second exit: it waited for the add-on to stay connected (" + took.ToString("0.00") + " s >= 0.3 s stable)", took >= 0.3);
        Check("second exit: /api/addon update = done, exits 1", AddOn.Status().Contains("\"state\":\"done\",\"version\":\"1.9.3.5\"") && AddOn.Status().Contains("\"exits\":1"));

        // 5c. it exits again and does NOT come back by itself: the install (which holds the watchdog off) starts it once more
        Directory.Delete(staged, true); Make(staged, "1.9.3.6", "again2"); Reset(true);
        AddOn.AfterOldAside = delegate { exitAgainAt = 4; backAfter = -1; };
        r = AddOn.Install(out code);
        Check("second exit, no return: started once more after the wait, then 200 (" + r + ")", code == 200 && starts == 2 && At("addon: Stream Deck did not come back by itself in ") > At("addon: Stream Deck went away again "));
        Check("second exit, no return: the lock held throughout", lockAlways && !File.Exists(lockPath));

        // 5d. connected but it never stays connected 0.3 s (it keeps going away): 409, not "installed"
        Directory.Delete(staged, true); Make(staged, "1.9.3.7", "flap"); Reset(true); AddOn.WaitSeconds = 1;
        AddOn.DeckRunning = delegate
        {
            polls++; if (!File.Exists(lockPath)) lockAlways = false;
            if (up) { upPolls++; if (upPolls == 4) { up = false; gonePolls = 0; } }
            else if (gonePolls >= 0) { gonePolls++; if (gonePolls >= 3) { up = true; upPolls = 0; gonePolls = -1; } }
            return up;
        };
        r = AddOn.Install(out code);
        Check("flapping app: 409 'not connected yet' and the log counts the exits (" + r + ")", code == 409 && r.Contains("has not connected yet") && At("addon: Stream Deck started but the add-on has not stayed connected after ") >= 0 && Log.Lines[At("addon: Stream Deck started but")].Contains("went away"));
        // 5e. W18-B: that failed record flips to done when the add-on connects within 3 minutes of the install's start, not before
        Check("late connect: before it connects the record stays failed", AddOn.Status().Contains("\"state\":\"failed\""));
        bool late = false;
        Func<DateTime, bool> keepConn = AddOn.AddOnConnected;
        AddOn.AddOnConnected = delegate (DateTime since) { return late; };
        Check("late connect: still failed while the add-on is not connected", AddOn.Status().Contains("\"state\":\"failed\"") && !AddOn.Status().Contains("\"state\":\"done\""));
        late = true;
        string st = AddOn.Status();
        Check("late connect: connected within 3 minutes -> state done, an end time, version kept (" + st + ")", st.Contains("\"state\":\"done\",\"version\":\"1.9.3.7\"") && !st.Contains("\"ended\":\"\"") && st.Contains("\"say\":\"Add-on 1.9.3.7 installed\""));
        Check("late connect: logged", At("addon: the add-on connected ") >= 0);
        // outside the 3 minutes: stays failed
        AddOn.LateMinutes = 0; late = false;
        Directory.Delete(staged, true); Make(staged, "1.9.3.8", "late2"); Reset(true); AddOn.WaitSeconds = 1; AddOn.AddOnConnected = delegate (DateTime since) { return false; };
        r = AddOn.Install(out code);
        late = true; System.Threading.Thread.Sleep(20);
        Check("late connect: after the 3 minutes it stays failed (" + r + ")", code == 409 && AddOn.Status().Contains("\"state\":\"failed\""));
        AddOn.LateMinutes = 10;
        // 5f. W48-A: no poll at all; the timer tick alone flips a failed record when the add-on connects at 200 s of pretend time
        AddOn.LateTickMs = 3600000;   // the real timer is parked; the test drives the tick itself
        Directory.Delete(staged, true); Make(staged, "1.9.4.0", "timer"); Reset(true); AddOn.WaitSeconds = 1; AddOn.AddOnConnected = delegate (DateTime since) { return false; };
        r = AddOn.Install(out code);
        Check("timer: the install ended failed and the timer runs", code == 409 && AddOn.LateTimerRunning);
        DateTime realNow = DateTime.Now; double shiftSecs = 0;
        AddOn.NowFn = delegate { return realNow.AddSeconds(shiftSecs); };
        shiftSecs = 100; AddOn.LateTick();
        Check("timer: still failed at 100 s with no connection, timer still running", AddOn.LateTimerRunning);
        late = true; shiftSecs = 200; Log.Lines.Clear();
        AddOn.AddOnConnected = delegate (DateTime since) { return late; };
        AddOn.LateTick(); AddOn.LateTick();
        int lateLines = 0; foreach (string ln in Log.Lines) if (ln.Contains("addon: the add-on connected ")) lateLines++;
        string st2 = AddOn.Status();
        Check("timer: the tick alone made it done, say 'Add-on 1.9.4.0 installed', logged once (" + st2 + ")", st2.Contains("\"state\":\"done\",\"version\":\"1.9.4.0\"") && st2.Contains("\"say\":\"Add-on 1.9.4.0 installed\"") && lateLines == 1);
        Check("timer: stopped after the flip", !AddOn.LateTimerRunning);
        // nothing connects in 10 minutes: stays failed, the timer stops
        Directory.Delete(staged, true); Make(staged, "1.9.4.1", "timer2"); Reset(true); AddOn.WaitSeconds = 1; AddOn.NowFn = null;
        late = false; AddOn.AddOnConnected = delegate (DateTime since) { return late; };
        r = AddOn.Install(out code);
        realNow = DateTime.Now; shiftSecs = 0; AddOn.NowFn = delegate { return realNow.AddSeconds(shiftSecs); };
        shiftSecs = 560; AddOn.LateTick();
        Check("timer: running just inside the 10 minutes", AddOn.LateTimerRunning);
        shiftSecs = 660; late = true; AddOn.LateTick();
        Check("timer: past 10 minutes it stays failed and stops, even if the add-on connects now", AddOn.Status().Contains("\"state\":\"failed\"") && !AddOn.LateTimerRunning);
        AddOn.NowFn = null;
        // a copy that failed (not a missing connection) never flips
        Reset(true); AddOn.AfterOldAside = delegate { throw new Exception("disk went away"); };
        Directory.Delete(staged, true); Make(staged, "1.9.3.9", "late3");
        r = AddOn.Install(out code); AddOn.AfterOldAside = null;
        Check("late connect: a failed copy is not turned into done by a connect", code == 409 && AddOn.Status().Contains("\"state\":\"failed\""));
        AddOn.AddOnConnected = keepConn;
        Directory.Delete(staged, true); Make(staged, "1.9.3.7", "flap");
        AddOn.WaitSeconds = 3;
        AddOn.DeckRunning = delegate
        {
            polls++; if (!File.Exists(lockPath)) lockAlways = false;
            if (up) { upPolls++; if (exitAgainAt >= 0 && upPolls == exitAgainAt) { up = false; exitAgainAt = -1; gonePolls = 0; } }
            else if (gonePolls >= 0) { gonePolls++; if (backAfter >= 0 && gonePolls >= backAfter) { up = true; upPolls = 0; gonePolls = -1; } }
            return up;
        };

        // 6. a crash left .old behind with no installed folder -> it comes back first, then the install goes on
        Directory.Delete(staged, true); Make(staged, "1.9.4.0", "fourth"); Directory.Move(inst, inst + ".old"); Reset(true);
        r = AddOn.Install(out code);
        Check("leftover .old: install still works, nothing left over (" + r + ")", code == 200 && Same(staged, inst) && !Directory.Exists(inst + ".old"));

        // 7. no staged folder
        Directory.Delete(staged, true); Reset(true);
        r = AddOn.Install(out code);
        Check("nothing staged: 409 and no stop (" + r + ")", code == 409 && stops == 0);

        // 6b. W59-A: the REAL connected check (RealConnectedSince) against a pretend add-on that talks at its real rhythm, scaled 1:12.5
        // (beat 5 s -> 0.4 s, StableSeconds 5 s -> 0.4 s, AliveWindow 15 s -> 1.2 s; the old 4 s window would be 0.32 s, shorter than
        // the stable time, so it could never be satisfied). The first request comes 0.7 s after the start (the check wants a request at least 0.5 s newer than the start).
        Func<DateTime, bool> stubConn = AddOn.AddOnConnected; AddOn.AddOnConnected = null;
        AddOn.StableSeconds = 0.4; AddOn.AliveWindow = 1.2; AddOn.WaitSeconds = 3;
        string[] routes = new string[] { "/deck/beat", "/api/voice" }; int[] periodsMs = new int[] { 400, 2400 };   // beat every 5 s; one other route every 30 s
        for (int k = 0; k < 2; k++)
        {
            if (Directory.Exists(staged)) Directory.Delete(staged, true); Make(staged, "1.9.5." + k, "real" + k); Reset(true); Showcase.Sim(true);
            bool talk = false; int per = periodsMs[k]; string rt = routes[k];
            AddOn.StartDeck = delegate
            {
                starts++; up = true; upPolls = 0; gonePolls = -1; talk = true;
                System.Threading.Thread th = new System.Threading.Thread(delegate () { System.Threading.Thread.Sleep(700); while (talk) { Showcase.Poll(rt); System.Threading.Thread.Sleep(per); } });
                th.IsBackground = true; th.Start();
            };
            DateTime x0 = DateTime.Now; r = AddOn.Install(out code); double xs = (DateTime.Now - x0).TotalSeconds; talk = false;
            Check("real check, " + rt + " every " + per + " ms: 200 installed and running (" + r + ")", code == 200 && r.Contains("installed and running"));
            Check("real check, " + rt + ": done " + xs.ToString("0.00") + " s after the start (0.7 first request + 0.4 stable + under 0.6 s)", xs < 0.7 + 0.4 + 0.6);
            Check("real check, " + rt + ": never logs 'not stayed connected'", At("addon: Stream Deck started but the add-on has not stayed connected") < 0);
            System.Threading.Thread.Sleep(per + 50);
        }
        // a poll older than the start does not count: the old page's last request, 100 ms before the install's start
        if (Directory.Exists(staged)) Directory.Delete(staged, true); Make(staged, "1.9.5.9", "stale"); Reset(true); Showcase.Sim(true); AddOn.AliveWindow = 100; AddOn.WaitSeconds = 1.2;
        AddOn.StartDeck = delegate { starts++; up = true; upPolls = 0; gonePolls = -1; };
        Showcase.Poll("/deck/beat"); System.Threading.Thread.Sleep(100);
        r = AddOn.Install(out code);
        Check("real check: a request older than the start does not count: 409 (" + r + ")", code == 409 && r.Contains("has not connected yet"));
        string gl = Log.Lines.Find(delegate (string l) { return l.StartsWith("addon: Stream Deck started but the add-on has not stayed connected after "); });
        Check("real check: the give-up line says how old the last request was and which route (" + gl + ")", gl != null && gl.Contains("last request ") && gl.Contains(" s ago via /deck/beat"));
        Showcase.Sim(false); AddOn.AddOnConnected = stubConn; AddOn.AliveWindow = 15; AddOn.WaitSeconds = 3; AddOn.StableSeconds = 0.3;
        AddOn.StartDeck = delegate { starts++; up = true; upPolls = 0; gonePolls = -1; };

        // 8. Do / Handles / Status shape
        Check("Handles: addoninstall only", AddOn.Handles("addoninstall") && !AddOn.Handles("raceshare"));
        Check("Status says connected true (poll age 1 s)", AddOn.Status().Contains("\"connected\":true"));

        Console.WriteLine(pass + " passed, " + fail + " failed");
        return fail == 0 ? 0 : 1;
    }
}
