// ADD-ON INSTALL (W1-8, docs/rework/cards/W1-8.md): irdash installs the Stream Deck add-on itself, so Peter never clicks Install.
// Why irdash: the lead's Claude session runs in a packaged app whose %APPDATA% writes are redirected to a private copy that Stream
// Deck never sees (CLAUDE.md rule 3); irdash runs outside it. deck-intro\install.ps1 -Stage builds the folder inside the repo,
// tools\addon-update.ps1 then asks /api/do?c=addoninstall: copy the folder in place (atomic swap), restart Stream Deck on MAIN,
// wait for the add-on to connect. Every step the test must not really do is a hook (Func/Action field) the test replaces.
using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;

namespace IRDash
{
    static class AddOn
    {
        const string Uuid = "com.peter.rigintro";
        const string StreamDeckExe = @"C:\Program Files\Elgato\StreamDeck\StreamDeck.exe";
        static readonly object gate = new object();
        static bool busy;

        // ---- hooks (null = the real thing); the file moves are always real ----
        public static string PluginsDir;                 // %APPDATA%\Elgato\StreamDeck\Plugins
        public static string StagedDir;                  // <repo>\deck-intro\build\com.peter.rigintro.sdPlugin
        public static string LockDir;                    // where deck-build.lock goes (the watchdog leaves Stream Deck alone while it is fresh)
        public static Action StopDeck;                   // stop the Stream Deck app
        public static Action StartDeck;                  // set the deck to MAIN and start the app
        public static Func<bool> DeckRunning;            // is a StreamDeck process there
        public static Func<DateTime, bool> AddOnConnected; // has the add-on polled irdash since this moment (and lately)
        public static Action AfterOldAside;              // test only: runs between "installed -> .old" and ".new -> installed"
        // W10-B: 2026-12-04 the app came back, the add-on connected, and 3 s later the app was gone again for 14 s; "done" was said
        // after the first return. Now: connected within 40 s AND still connected 5 s later, the deck lock held the whole time.
        public static double WaitSeconds = 40, StableSeconds = 5, RestartAfterSeconds = 10;
        public static int PollMs = 500;
        // W59-A: how fresh the add-on's last sign of life must be. Its heartbeat and summary go out every 5 s and none at all while the boot
        // intro plays (8 s), so the old 4 s window was shorter than the 5 s StableSeconds: "connected" could never hold long enough
        // (2026-12-05: six installs said "not stayed connected after 41-44 s"). Two beats plus the intro gap.
        public static double AliveWindow = 15;

        // the last update since irdash started, for GET /api/addon (its real end, not the first return)
        static string lastState = "", lastVersion = "", lastSay = "";
        static DateTime lastStart = DateTime.MinValue, lastEnd = DateTime.MinValue;
        static double lastSecs; static int lastExits;
        static bool lateOk;                              // W18-B: the failed was only "not connected within the wait" (not a copy that failed)

        static string Plugins { get { return PluginsDir ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), @"Elgato\StreamDeck\Plugins"); } }
        static string Installed { get { return Path.Combine(Plugins, Uuid + ".sdPlugin"); } }
        static string Staged
        {
            get
            {
                if (StagedDir != null) return StagedDir;
                string root = Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, ".."));
                return Path.Combine(root, @"deck-intro\build\" + Uuid + ".sdPlugin");
            }
        }

        public static bool Handles(string c) { return c == "addoninstall"; }

        public static string Version(string dir)
        {
            try
            {
                string m = Path.Combine(dir, "manifest.json");
                if (!File.Exists(m)) return "";
                Match v = Regex.Match(File.ReadAllText(m), "\"Version\"\\s*:\\s*\"([0-9.]+)\"");
                return v.Success ? v.Groups[1].Value : "";
            }
            catch { return ""; }
        }

        static bool Connected()
        {
            try { return Showcase.DeckPollAge < AliveWindow; } catch { return false; }
        }

        // GET /api/addon; "update" is the last install since irdash started (null when none): state installing / done / failed,
        // ended = when it really settled (connected and still connected 5 s later), exits = times the app went away again meanwhile
        public static string Status()
        {
            string u = "null";
            LateConnect();
            lock (gate)
            {
                if (lastState != "")
                    u = "{\"state\":" + Json_.S(lastState) + ",\"version\":" + Json_.S(lastVersion) + ",\"started\":" + Json_.S(Clock(lastStart)) + ",\"ended\":" + Json_.S(Clock(lastEnd))
                      + ",\"secs\":" + Math.Round(lastSecs).ToString("0", CultureInfo.InvariantCulture) + ",\"exits\":" + lastExits + ",\"say\":" + Json_.S(lastSay) + "}";
            }
            return "{\"installed\":" + Json_.S(Version(Installed)) + ",\"staged\":" + Json_.S(Version(Staged)) + ",\"connected\":" + (Connected() ? "true" : "false") + ",\"update\":" + u + "}";
        }
        // W18-B: an install that said "failed" after its wait is done after all when the add-on connects within LateMinutes of the
        // install's start (the poll must be newer than the start, so an old connection cannot count)
        public static double LateMinutes = 10;
        // W48-A: irdash drives it too (a timer after a failed install), so the flip no longer waits for someone to poll /api/addon
        public static Func<DateTime> NowFn;              // test only: pretend time
        public static int LateTickMs = 5000;
        static System.Threading.Timer lateTimer;
        static DateTime Now() { return NowFn != null ? NowFn() : DateTime.Now; }
        static bool LateWanted()
        {
            lock (gate) { return lastState == "failed" && lateOk && lastStart != DateTime.MinValue && (Now() - lastStart).TotalMinutes <= LateMinutes; }
        }
        static void StartLateTimer()
        {
            lock (gate)
            {
                if (lateTimer != null) { lateTimer.Dispose(); lateTimer = null; }
                lateTimer = new System.Threading.Timer(delegate { LateTick(); }, null, LateTickMs, LateTickMs);
            }
        }
        public static bool LateTimerRunning { get { lock (gate) { return lateTimer != null; } } }
        public static void LateTick()
        {
            try { LateConnect(); } catch { }
            if (!LateWanted())
                lock (gate) { if (lateTimer != null) { lateTimer.Dispose(); lateTimer = null; } }
        }
        static void LateConnect()
        {
            DateTime t0;
            lock (gate) { if (lastState != "failed" || !lateOk || lastStart == DateTime.MinValue || (Now() - lastStart).TotalMinutes > LateMinutes) return; t0 = lastStart; }
            bool up; try { up = AddOnSince(t0); } catch { up = false; }
            if (!up) return;
            lock (gate)
            {
                if (lastState != "failed" || lastStart != t0) return;
                lastState = "done"; lastEnd = Now(); lastSecs = (lastEnd - lastStart).TotalSeconds;
                lastSay = "Add-on " + lastVersion + " installed";
                Log.W("addon: the add-on connected " + Math.Round(lastSecs).ToString("0", CultureInfo.InvariantCulture) + " s after the install began: update done");
            }
        }
        static string Clock(DateTime t) { return t == DateTime.MinValue ? "" : t.ToString("HH:mm:ss", CultureInfo.InvariantCulture); }

        // /api/do?c=addoninstall -> {"say":"..."}; code 200 = done or already there, 409 = not done
        public static string Do(string c, string a, out int code)
        {
            return Install(out code);
        }

        static string Say(string say) { return "{\"say\":" + Json_.S(say) + "}"; }

        static void Stop() { if (StopDeck != null) StopDeck(); else RealStop(); }
        static void Start() { if (StartDeck != null) StartDeck(); else RealStart(); }
        static bool Running() { return DeckRunning != null ? DeckRunning() : Process.GetProcessesByName("StreamDeck").Length > 0; }
        static bool AddOnSince(DateTime t) { return AddOnConnected != null ? AddOnConnected(t) : RealConnectedSince(t); }

        // the update's end for GET /api/addon (installing while it runs)
        static void Mark(string state, string ver, string say, int exits, DateTime t0)
        {
            lock (gate)
            {
                lastState = state; lastVersion = ver; lastSay = say; lastExits = exits; lateOk = false;
                if (state == "installing") { lastStart = DateTime.Now; lastEnd = DateTime.MinValue; lastSecs = 0; }
                else { lastEnd = DateTime.Now; lastSecs = t0 == DateTime.MinValue ? 0 : (lastEnd - t0).TotalSeconds; }
            }
        }

        public static string Install(out int code)
        {
            lock (gate) { if (busy) { code = 409; return Say("The add-on is being installed already - wait a moment"); } busy = true; }
            string lockFile = null, sv = "";
            try
            {
                string staged = Staged, inst = Installed;
                sv = Version(staged); string iv = Version(inst);
                if (sv == "") { code = 409; Log.W("addon: nothing staged at " + staged); return Say("No new add-on is ready - run tools\\addon-update.ps1"); }
                if (sv == iv) { code = 200; Log.W("addon: " + sv + " is already installed"); return Say("Add-on " + sv + " is already installed"); }
                Log.W("addon: installing " + sv + " over " + (iv == "" ? "nothing" : iv));
                Mark("installing", sv, "", 0, DateTime.MinValue);

                // the watchdog restarts a missing Stream Deck after 10 s; its own lock file says "somebody is rebuilding it" (W10-B: and it
                // keeps quiet about the app's exits meanwhile). Held until the add-on has stayed connected, not just until the first return.
                try { lockFile = Path.Combine(LockDir ?? AppDomain.CurrentDomain.BaseDirectory, "deck-build.lock"); File.WriteAllText(lockFile, "addon " + sv); }
                catch (Exception ex) { Log.W("addon: no lock file: " + ex.Message); lockFile = null; }

                Stop();
                Log.W("addon: Stream Deck stopped");

                string nw = inst + ".new", old = inst + ".old"; string err = null; bool asideDone = false;
                try
                {
                    Directory.CreateDirectory(Plugins);
                    // a crash last time can leave pieces: put the installed one back before anything else
                    if (Directory.Exists(old)) { if (Directory.Exists(inst)) Directory.Delete(old, true); else Directory.Move(old, inst); }
                    if (Directory.Exists(nw)) Directory.Delete(nw, true);
                    CopyDir(staged, nw);
                    if (Directory.Exists(inst)) { Directory.Move(inst, old); asideDone = true; }
                    if (AfterOldAside != null) AfterOldAside();
                    Directory.Move(nw, inst);
                    asideDone = false;
                }
                catch (Exception ex)
                {
                    err = ex.Message;
                    try { if (Directory.Exists(nw)) Directory.Delete(nw, true); } catch { }
                    try { if (asideDone && Directory.Exists(old)) { if (Directory.Exists(inst)) Directory.Delete(inst, true); Directory.Move(old, inst); } } catch (Exception ex2) { Log.W("addon: could not put the old one back: " + ex2.Message); }
                }
                if (err != null)
                {
                    Log.W("addon: copy failed, the old add-on is back: " + err);
                    try { Start(); } catch (Exception ex) { Log.W("addon: Stream Deck start failed: " + ex.Message); }
                    code = 409; string s1 = "Add-on " + sv + " was not installed (" + err + "); the old one is back";
                    Mark("failed", sv, s1, 0, DateTime.MinValue); return Say(s1);
                }
                try { if (Directory.Exists(old)) Directory.Delete(old, true); } catch (Exception ex) { Log.W("addon: could not delete the old copy: " + ex.Message); }
                Log.W("addon: files in place");

                DateTime t0 = DateTime.Now;
                Start();
                int exits;
                bool back = Settle(t0, out exits);
                string secs = (DateTime.Now - t0).TotalSeconds.ToString("0", CultureInfo.InvariantCulture);
                if (back)
                {
                    // the exit is part of the update: said here, once, with the time it took to settle (the watchdog stayed quiet)
                    Log.W(exits == 0 ? "addon: Stream Deck back, add-on connected after " + secs + " s"
                                     : "addon: Stream Deck went away again during the update (" + exits + (exits == 1 ? " time" : " times") + "), add-on back after " + secs + " s");
                    code = 200; string s2 = "Add-on " + sv + " installed and running";
                    Mark("done", sv, s2, exits, t0); return Say(s2);
                }
                string lastSeen = "";
                try { double pa = Showcase.DeckPollAge; lastSeen = pa > 86400 ? " (no request from the add-on at all)" : " (last request " + pa.ToString("0.0", CultureInfo.InvariantCulture) + " s ago via " + Showcase.DeckPollRoute + ")"; } catch { }
                Log.W("addon: Stream Deck started but the add-on has not stayed connected after " + secs + " s" + lastSeen + (exits > 0? " (the app went away " + exits + (exits == 1 ? " time" : " times") + ")" : ""));
                code = 409; string s3 = "Add-on " + sv + " copied, but it has not connected yet - look at the deck";
                Mark("failed", sv, s3, exits, t0); lock (gate) lateOk = true; StartLateTimer(); return Say(s3);
            }
            catch (Exception ex)
            {
                Log.W("addon: install failed: " + ex.Message);
                try { Start(); } catch { }
                code = 409; string s4 = "Add-on not installed (" + ex.Message + ")";
                if (sv != "") Mark("failed", sv, s4, 0, DateTime.MinValue);
                return Say(s4);
            }
            finally
            {
                try { if (lockFile != null && File.Exists(lockFile)) File.Delete(lockFile); } catch { }
                lock (gate) busy = false;
            }
        }

        // After the start: true when the add-on connected within WaitSeconds and was still connected StableSeconds later. An exit in
        // between (the app gone again) counts in exits and starts the wait for a connection over; if the app has not come back by
        // itself after RestartAfterSeconds it is started once more here (the watchdog leaves it alone while the lock is held).
        static bool Settle(DateTime t0, out int exits)
        {
            exits = 0;
            bool seen = false, restarted = false;
            DateTime since = t0, connectedAt = DateTime.MinValue, goneAt = DateTime.MinValue;
            while (true)
            {
                Thread.Sleep(PollMs);
                DateTime now = DateTime.Now; double el = (now - t0).TotalSeconds;
                if (el >= WaitSeconds && (connectedAt == DateTime.MinValue || el >= WaitSeconds + StableSeconds)) return false;
                if (!Running())
                {
                    connectedAt = DateTime.MinValue;
                    if (seen && goneAt == DateTime.MinValue)
                    {
                        goneAt = now; exits++;
                        Log.W("addon: Stream Deck went away again " + el.ToString("0", CultureInfo.InvariantCulture) + " s after the start - part of the update, waiting for it");
                    }
                    if (goneAt != DateTime.MinValue && !restarted && (now - goneAt).TotalSeconds >= RestartAfterSeconds)
                    {
                        restarted = true;
                        Log.W("addon: Stream Deck did not come back by itself in " + RestartAfterSeconds.ToString("0", CultureInfo.InvariantCulture) + " s - starting it");
                        try { Start(); } catch (Exception ex) { Log.W("addon: Stream Deck start failed: " + ex.Message); }
                    }
                    continue;
                }
                if (goneAt != DateTime.MinValue) { goneAt = DateTime.MinValue; since = now; }   // back: only a poll from the new app counts
                seen = true;
                if (!AddOnSince(since)) { connectedAt = DateTime.MinValue; continue; }
                if (connectedAt == DateTime.MinValue) connectedAt = now;
                if ((now - connectedAt).TotalSeconds >= StableSeconds) return true;
            }
        }

        static void CopyDir(string from, string to)
        {
            Directory.CreateDirectory(to);
            foreach (string f in Directory.GetFiles(from)) File.Copy(f, Path.Combine(to, Path.GetFileName(f)), true);
            foreach (string d in Directory.GetDirectories(from)) CopyDir(d, Path.Combine(to, Path.GetFileName(d)));
        }

        // ---- the real steps (the same ones the watchdog uses: kill, wait, MAIN, start --runinbk) ----
        static void RealStop()
        {
            foreach (Process p in Process.GetProcessesByName("StreamDeck")) { try { p.Kill(); } catch { } }
            for (int i = 0; i < 30 && Process.GetProcessesByName("StreamDeck").Length > 0; i++) Thread.Sleep(100);
        }
        static void RealStart()
        {
            try { string r = IRDeck.DeckProfile.SetCurrentToMain(IRDeck.DeckProfile.ProfileDir()); if (r != "already") Log.W("addon: deck page before the start: " + r); }
            catch (Exception ex) { Log.W("addon: deck page: " + ex.Message); }
            Thread.Sleep(800);
            if (!File.Exists(StreamDeckExe)) throw new Exception("Stream Deck is not installed");
            Process.Start(new ProcessStartInfo(StreamDeckExe, "--runinbk") { UseShellExecute = true, WorkingDirectory = Path.GetDirectoryName(StreamDeckExe) });
        }
        // any sign of life from the add-on (beat, summary, a request with its secret; Showcase.AddOnAlive): one newer than t (and fresh)
        // proves the NEW add-on page is running in the current app
        static bool RealConnectedSince(DateTime t)
        {
            double age = Showcase.DeckPollAge;
            return age < AliveWindow && age < (DateTime.Now - t).TotalSeconds - 0.5;
        }
    }
}
