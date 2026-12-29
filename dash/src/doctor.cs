// Rig Doctor (WS6) and the timing log (S1).
// Rig Doctor checks the whole rig in about 5 seconds, and FIXES what it safely can by itself (see Fixes below): an app that
// is not running is started, CrewChief's name is put back, OneDrive is told to keep iRacing's files on this PC. It does that
// only when no sim session is running, tries each fix a few times at most, and logs every one ("Rig Doctor fixed: ...").
// What only you can do (a cable, an add-on update) stays in the list when you open it (RIG DOCTOR key, deck OVERLAYS screen,
// or irdeck doctor) and does not nag on the idle screen, which says "All good" unless something truly needs you.
// Timings records how long START, loading and getting in the car take.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace IRDash
{
    static class Doctor
    {
        // Ask: the one short line the idle screen may show for this item (empty = it does not need you)
        // Say: a one-label state of the fix itself (WAITING · PC IN USE), empty when there is none
        sealed class Item { public string Id, Name, State, Detail, Fix, Ask = "", Done = "", Say = ""; }

        // ---- test seams (W31-B): tests\doctor-test.ps1 swaps these in a throw-away exe, so no real app, mic or disk is asked ----
        public static Func<bool> SessionNow = delegate { return Program.IsDriving || Sdk.Latest.Connected || RigState.SessionOn; };
        public static Func<double> Uptime = delegate { return Showcase.UptimeSec; };          // seconds since Windows started (the rig logs on by itself)
        public static Func<double> IdleSec = delegate { return Nightly.IdleMinutes() * 60; };   // the same keyboard/mouse reading the nightly check waits on
        public static Action RunCheck = delegate { Run(false); };                              // what a FIX press starts
        public static Func<string> VoiceProvider = delegate { return Voice.Provider(); };       // off | none | openai | gemini
        public static Func<int> MicCount = delegate { return RigPage.Mics().Count; };
        public static Func<string> FfmpegFile = delegate { return Recorder.FfmpegExe; };
        public static Func<string, double> FreeGb = RealFreeGb;                                 // free space on the drive of a path, -1 = no such drive
        public static Func<string> VaultDir = delegate { return Vault.Root ?? Path.Combine(Program.RootDir ?? "", "vault"); };
        public static Func<string[]> WritableDirs = delegate { return new[] { TrackMaps.TelemetryDir, Path.Combine(VaultDir(), "field") }; };
        public static readonly string[] WritableNames = { "TELEMETRY", "FIELD LOG" };
        public static Func<string> AddonInstalledDir = delegate { return Path.Combine(AddOn.PluginsDir ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), @"Elgato\StreamDeck\Plugins"), "com.peter.rigintro.sdPlugin"); };
        public static Func<string> AddonStagedDir = delegate { return AddOn.StagedDir ?? Path.Combine(root ?? "", @"deck-intro\build\com.peter.rigintro.sdPlugin"); };
        // W49: the official schedule (official.cs): its last week has gone; the newest season PDF found on this PC; load it (null = loaded, else the label)
        public static Func<bool> ScheduleOver = delegate { return Official.SeasonOver(); };
        public static Func<string> SchedulePdf = delegate { return Official.NewestSeasonPdf(); };
        public static Func<string> ScheduleLoad = delegate { string f; return Official.ImportNewest(out f); };
        // W55/W56: the automatic fixes hold while the sim loads and after a START press, never for RaceSoon (null = they may run)
        public static Func<string> HoldWhy = delegate { return RigState.JobsHoldWhy; };
        public const string NoPdfSay = "NOT FIXED · NO PDF";

        public const string NotFixed = "NOT FIXED", Waiting = "WAITING \u00B7 PC IN USE";
        public const double HereIdleSec = 120, LogonGraceSec = 600;      // 2 minutes without input; the first 10 minutes after logon the apps are meant to come up

        static readonly object gate = new object();
        static List<Item> items = new List<Item>();
        static DateTime ranAt = DateTime.MinValue, showUntil = DateTime.MinValue;
        static bool running, autoShow, auto1, auto2, rerun;   // rerun: a FIX press came while a check ran (W33-A)
        static int showSeq;
        static string root, dash;
        static string lastCounts = "", lastDay = "";   // the last counts line written, and the day it was written
        static string lastFix = ""; static DateTime lastFixAt = DateTime.MinValue;

        public static void Init(string rootDir, string dashDir) { root = rootDir; dash = dashDir; TunerBox.OwnerFile = Path.Combine(dashDir, "tuner-owner.txt"); RegFixes(); }

        // show = also put the list on the top screen for a minute (never while you are driving)
        public static void Run(bool show)
        {
            lock (gate)
            {
                if (show && !Program.IsDriving) { showUntil = DateTime.Now.AddSeconds(60); showSeq++; }
                if (RigState.SessionOn) { RigState.Refuse("Rig Doctor check (showing the last one)"); return; }     // W0-2: its fixes start and close apps
                if (running) return;
                running = true;
            }
            Thread t = new Thread(delegate ()
            {
              bool again;
              do {
                List<Item> list = new List<Item>();
                try { ClearStrayDialogs(); } catch (Exception ex) { Log.W("doctor: stray dialogs: " + ex.Message); }
                try { TunerBox.HideNow(); } catch (Exception ex) { Log.W("doctor: tuner box: " + ex.Message); }
                try { list = RunChecks(); list = ApplyFixes(list); }
                catch (Exception ex) { Log.W("doctor: " + ex.Message); }
                int bad = 0, warn = 0;
                foreach (Item i in list) { if (i.State == "bad") bad++; else if (i.State == "warn") warn++; }
                lock (gate)
                {
                    items = list; ranAt = DateTime.Now;
                    // W33-A: a FIX press that came during this check gets one more look, so FIXING is never a lie
                    again = rerun && !RigState.SessionOn; rerun = false; if (!again) running = false;
                    // a problem found a few minutes after the rig started is put in front of you once
                    if (autoShow) { autoShow = false; if ((bad > 0 || warn > 0) && Showcase.UptimeSec < 1800 && !Program.IsDriving) { showUntil = DateTime.Now.AddSeconds(45); showSeq++; } }
                }
                // W9-C: only when the three counts change, plus one line a day (it used to say "17 fine" 48 times a day)
                string counts = (list.Count - bad - warn) + " fine, " + warn + " to look at, " + bad + " to fix";
                if (LogQuiet.DoctorChanged(counts, ref lastCounts, ref lastDay, DateTime.Now.ToString("yyyy-MM-dd")))
                {
                    Log.W("doctor: " + counts);
                    foreach (Item i in list) if (i.State != "ok") Log.W("doctor: " + i.Name + ": " + i.Detail + " - " + i.Fix);
                }
              } while (again);
            });
            t.IsBackground = true; t.Start();
        }

        // first check 100 s after irdash starts (the rig is still starting apps), again at 5 minutes, then every 30 minutes out of the car.
        // Between those, every 20 s a cheap look at the programs the doctor can start: one that has been missing for 45 s
        // (not just restarting) brings the full check - and its fixes - forward.
        static DateTime lastQuick = DateTime.MinValue, lastStray = DateTime.MinValue;
        static bool strayThisSession;
        public static void Tick()
        {
            if (root == null) return;
            // The error box sits behind the sim for the whole session. WM_CLOSE does not move the focus, so this look is safe.
            // W0-3: every 20 s out of a session, but ONCE when a session starts, not every 20 s during it (window changes on his screens).
            bool sess = RigState.SessionOn;
            bool due = sess ? !strayThisSession : (DateTime.Now - lastStray).TotalSeconds >= 20;
            strayThisSession = sess && (strayThisSession || due);
            if (due)
            {
                lastStray = DateTime.Now;
                try { ClearStrayDialogs(); } catch (Exception ex) { Log.W("doctor: stray dialogs: " + ex.Message); }
                // The Simucube Tuner's blank grey box: hidden (never closed). ShowWindowAsync is posted, so this is safe while you drive too.
                try { TunerBox.HideNow(); } catch (Exception ex) { Log.W("doctor: tuner box: " + ex.Message); }
            }
            if (RigState.SessionOn) return;      // never while a session is on (W0-2: it used to wait only while on track)
            if (RigState.JustClosed) return;     // O1: nor in the minute after the sim closes (a closing sim is no alarm)
            try { RefreshPerf(); } catch (Exception ex) { Log.W("doctor: frame rate: " + ex.Message); }
            double age = (DateTime.Now - Program.StartedAt).TotalSeconds;
            if (!auto1 && age >= 100) { auto1 = true; Run(false); }
            else if (!auto2 && age >= 300) { auto2 = true; lock (gate) autoShow = true; Run(false); }
            else if (auto2 && !Program.IsDriving && (DateTime.Now - ranAt).TotalMinutes > 30) Run(false);
            else if (auto2 && (DateTime.Now - lastQuick).TotalSeconds >= 20)
            {
                lastQuick = DateTime.Now;
                if (CanFix() && QuickMissing()) Run(false);
            }
        }

        static Item Mk(string id, string name, string state, string detail, string fix)
        { Item i = new Item(); i.Id = id; i.Name = name; i.State = state; i.Detail = detail; i.Fix = state == "ok" ? "" : fix; return i; }

        sealed class Check { public string Id, Name; public Func<Item> Run; }
        static readonly List<Check> checks = new List<Check>();
        static void Reg(string id, string name, Func<Item> run) { Check c = new Check(); c.Id = id; c.Name = name; c.Run = run; checks.Add(c); }

        static Item RunOne(Check c)
        {
            try { return c.Run(); }
            catch (Exception ex) { return Mk(c.Id, c.Name, "warn", "Check failed (" + ex.Message + ")", "Ask Claude"); }
        }

        static List<Item> RunChecks()
        {
            RegChecks();
            List<Item> l = new List<Item>();
            foreach (Check c in checks) l.Add(RunOne(c));
            return l;
        }

        static void RegChecks()
        {
            lock (checks)
                if (checks.Count == 0)
                {
                    Reg("overlays_visible", "Overlays app visible", CheckOverlaysVisible);
                    Reg("overlays_running", "Overlays running", CheckOverlaysRunning);
                    Reg("crewchief", "Spotter (CrewChief)", CheckCrewChief);
                    // G1: the flag lights, the wheel software and the chair haptics software (rigapps.cs)
                    Reg("simhub", "Flag lights (SimHub)", delegate { return CheckRigApp("simhub"); });
                    Reg("simhub_profile", "Flag profile", CheckFlagProfile);
                    Reg("wheel", "Wheel (Simucube Tuner)", delegate { return CheckRigApp("wheel"); });
                    Reg("sensit", "Haptics (Sensit)", delegate { return CheckRigApp("sensit"); });
                    Reg("streamdeck", "Stream Deck", CheckStreamDeck);
                    Reg("irdash", "Paddock program", CheckIrdash);
                    Reg("screens", "Race screens", CheckScreens);
                    Reg("graphics", "iRacing graphics", CheckGraphics);
                    Reg("disk", "Disk space", CheckDisk);
                    Reg("telemetry", "Telemetry saving", CheckTelemetry);
                    Reg("sim_priority", "Sim priority", CheckSimPriority);
                    Reg("onedrive", "iRacing files on this PC", CheckOneDrive);
                    Reg("timings", "Start and load times", delegate { return Mk("timings", "Start and load times", "ok", Timings.Summary(), ""); });
                    Reg("performance", "Frame rate", CheckPerf);
                    // W31-B: warn-only, none has a fix (the add-on update is the lead's: it restarts Stream Deck)
                    Reg("voice", "Voice", CheckVoice);
                    Reg("recorder", "Recorder", CheckRecorder);
                    Reg("vault_disk", "Vault disk", CheckVaultDisk);
                    Reg("folders", "Folders writable", CheckFolders);
                    Reg("addon", "Stream Deck add-on", CheckAddon);
                    Reg("schedule", "Season schedule", CheckSchedule);      // W49: fixed by loading the season PDF found on this PC
                }
        }

        // ---- for tests\doctor-test.ps1 only: a throw-away exe with the seams above swapped; nothing here runs in irdash ----
        static string[] Row(Item i) { return new[] { i.Id, i.Name, i.State, i.Detail, i.Fix, i.Ask, i.Say }; }
        internal static string[] CheckForTest(string id) { RegChecks(); foreach (Check c in checks) if (c.Id == id) return Row(RunOne(c)); return null; }
        internal static void TriesForTest(string id, int n, double secsAgo) { Tries t = TriesFor(id); t.N = n; t.Last = n == 0 ? DateTime.MinValue : DateTime.Now.AddSeconds(-secsAgo); lock (asked) asked.Clear(); }
        internal static void StubFixesForTest(Func<string, string> f) { RegFixes(); foreach (Fix x in fixes.Values) { string id = x.Id; x.Do = delegate { return f(id); }; } }
        internal static string[] GiveupsForTest() { RegFixes(); List<string> l = new List<string>(); foreach (Fix x in fixes.Values) if (x.Giveup.Length > 0) l.Add(x.Giveup); return l.ToArray(); }
        internal static string[] ApplyForTest(string id, string state) { List<Item> l = new List<Item>(); l.Add(Mk(id, id, state, "pretend", "pretend")); return Row(ApplyFixes(l)[0]); }
        internal static string JsonForTest(string[][] rows)
        {
            List<Item> l = new List<Item>(); foreach (string[] r in rows) l.Add(Mk(r[0], r[0], r[1], "pretend", "pretend"));
            lock (gate) { items = l; ranAt = DateTime.Now; }
            return Json();
        }

        // ---- the fixes ----
        // Only safe ones, only with no sim session running, each tried at most 3 times (then it asks for help, once the
        // tries are used up it waits two hours before trying again). Everything is started by irdash, which runs outside
        // the Claude app, so what it starts is visible to the Stream Deck, Explorer and the other programs.
        sealed class Fix { public string Id, Giveup; public int GapMin; public Func<string> Do; }
        sealed class Tries { public int N; public DateTime Last = DateTime.MinValue, Missing = DateTime.MinValue; }
        static readonly Dictionary<string, Fix> fixes = new Dictionary<string, Fix>();
        static readonly Dictionary<string, Tries> tries = new Dictionary<string, Tries>();

        static Tries TriesFor(string id) { Tries t; lock (tries) { if (!tries.TryGetValue(id, out t)) { t = new Tries(); tries[id] = t; } } return t; }

        static void RegFixes()
        {
            lock (fixes) { if (fixes.Count > 0) return; RegFixesNow(); }
        }
        static void RegFixesNow()
        {
            // the Giveup is the label HOME and RIG show once the tries are used up (W31-B: a label, never "ask Claude")
            fixes["overlays_running"] = new Fix { Id = "overlays_running", Do = FixOverlays, Giveup = "OVERLAYS WON'T START" };
            fixes["crewchief"] = new Fix { Id = "crewchief", Do = FixCrewChief, Giveup = "SPOTTER WON'T START" };
            fixes["streamdeck"] = new Fix { Id = "streamdeck", Do = FixStreamDeck, GapMin = 60, Giveup = "STREAM DECK WON'T START" };
            fixes["onedrive"] = new Fix { Id = "onedrive", Do = FixOneDrive, Giveup = "" };
            // G1: started from their known exe when installed and not running, nothing more (rigapps.cs StartIfDown); the flag profile has no fix
            fixes["simhub"] = new Fix { Id = "simhub", Do = delegate { return RigApps.StartIfDown("simhub", 25); }, Giveup = "FLAG LIGHTS WON'T START" };
            fixes["wheel"] = new Fix { Id = "wheel", Do = delegate { return RigApps.StartIfDown("wheel", 20); }, Giveup = "WHEEL APP WON'T START" };
            fixes["sensit"] = new Fix { Id = "sensit", Do = delegate { return RigApps.StartIfDown("sensit", 20); }, Giveup = "HAPTICS WON'T START" };
            // W49: loads the newest season PDF in Downloads or data\official (never a download); no PDF = no try used (ApplyFixes)
            fixes["schedule"] = new Fix { Id = "schedule", Do = FixSchedule, Giveup = "" };
        }

        static string FixSchedule()
        {
            string pdf = SchedulePdf(); if (string.IsNullOrEmpty(pdf)) return null;
            string why = ScheduleLoad();
            if (why != null) { Log.W("doctor: schedule: " + pdf + " not loaded - " + why); return null; }
            return "loaded the new season from " + pdf;
        }
        internal static string FixScheduleForTest() { return FixSchedule(); }

        // W31-B: the fixes that start or restart an app. Background tray apps (SimHubWPF, sc-tuner, cockpit_v2, CrewChiefV4, irdashies)
        // auto-heal whenever no session is active or loading (!RigState.SessionOn && !RigState.SimLoading) even if Peter is at the PC.
        static readonly HashSet<string> AppFixes = new HashSet<string> { "overlays_running", "crewchief", "streamdeck", "simhub", "wheel", "sensit" };
        static readonly HashSet<string> TrayAutoHeal = new HashSet<string> { "simhub", "wheel", "sensit", "crewchief", "overlays_running" };
        static bool PeterHere() { return Uptime() >= LogonGraceSec && IdleSec() < HereIdleSec; }

        // no sim session and not driving (the sim program itself may be sitting idle: the iRacing UI keeps it warm)
        static bool CanFix() { return root != null && !SessionNow() && Uptime() > 150; }

        static bool Spent(Tries t) { return t.N >= 3 && (DateTime.Now - t.Last).TotalMinutes < 120; }

        // why a fix is not tried now, as a short code (null = try it). asked: Peter pressed FIX for it, and his press is his yes (no idle wait)
        static string WhyNot(string id, bool asked)
        {
            Fix fx; if (!fixes.TryGetValue(id ?? "", out fx)) return "nofix";
            Tries t = TriesFor(id);
            bool can = CanFix();
            bool spent = Spent(t);
            // W5-5: the Stream Deck fix is tried at most once an hour (three tries in four minutes helped nothing on 2026-11-14)
            bool hourly = fx.GapMin > 0 && t.N > 0 && (DateTime.Now - t.Last).TotalMinutes < fx.GapMin;
            bool soon = t.N > 0 && (DateTime.Now - t.Last).TotalSeconds < 60;
            if (!can || spent || hourly || soon)
                return !can ? (SessionNow() ? "session" : root == null ? "notready" : "uptime") : spent ? "spent" : hourly ? "hourly" : "soon";
            // W55/W56: no fix starts by itself while the sim loads or within the START mark (RaceSoon does not hold them, W56: a spotter that dies at 17:30 is restarted); his FIX press is his yes, as with "here"
            if (!asked && Held() != null) return "race";
            if (!asked && AppFixes.Contains(id) && PeterHere())
            {
                bool trayOk = TrayAutoHeal.Contains(id) && !RigState.SessionOn && !RigState.SimLoading;
                if (!trayOk) return "here";
            }
            return null;
        }
        static string Held() { try { return HoldWhy(); } catch { return null; } }
        static string Reason(string why)
        {
            switch (why)
            {
                case "nofix": return "no fix for it";
                case "session": return "a session is on";
                case "uptime": return "the PC started under 150 s ago";
                case "notready": return "the Doctor is not started";
                case "spent": return "3 tries used, the next after 120 min";
                case "hourly": return "tried within the hour (Stream Deck)";
                case "soon": return "tried under 60 s ago";
                case "here": return "Peter is at the PC";
                case "nopdf": return "no season PDF in Downloads or data\\official";
                case "race": return Held() ?? "held";
            }
            return why;
        }

        // FIX pressed on HOME or RIG (/api/do?c=doctorfix&a=<item id>). Answers at once in JSON: FIXING (the check runs and fixes it)
        // or NOT FIXED with the reason in the log, never silence.
        static readonly Dictionary<string, DateTime> asked = new Dictionary<string, DateTime>();
        static string lastPress = "{\"ok\":false,\"say\":\"\",\"why\":\"\"}";
        public static string LastPress() { lock (asked) return lastPress; }
        // a press while a check runs: Run() would return at once, so the running thread repeats the check when it ends
        static void NoteRerun() { lock (gate) if (running) rerun = true; }
        internal static void RunningForTest(bool on) { lock (gate) { running = on; rerun = false; } }
        internal static bool TakeRerunForTest() { lock (gate) { bool r = rerun; rerun = false; return r; } }
        static bool Asked(string id) { DateTime t; lock (asked) return asked.TryGetValue(id, out t) && (DateTime.Now - t).TotalMinutes < 2; }
        public static string Press(string id, out int code)
        {
            code = 200; RegFixes();
            id = (id ?? "").Trim().ToLowerInvariant();
            string why = null, say = "FIXING";
            if (id.Length == 0) say = "CHECKING";
            else if (!Regex.IsMatch(id, "^[a-z0-9_]{1,40}$")) { code = 400; why = "nofix"; }
            else if (id == "schedule" && string.IsNullOrEmpty(SchedulePdf())) why = "nopdf";       // W49: nothing to load; never a download
            else why = WhyNot(id, true);
            if (why != null)
            {
                say = why == "nopdf" ? NoPdfSay : NotFixed;
                Log.W("doctor: fix " + (code == 400 ? "?" : id) + " not fixed: " + Reason(why));
                if (why == "nofix" && code == 200 && CanFix()) RunCheck();      // a cable plugged back in shows on the next look
            }
            else
            {
                if (id.Length > 0) { lock (asked) asked[id] = DateTime.Now; Log.W("doctor: fix " + id + " pressed"); }
                NoteRerun();
                RunCheck();
            }
            string j = "{\"ok\":" + (why == null ? "true" : "false") + ",\"say\":" + Json_.S(say) + ",\"why\":" + Json_.S(why ?? "") + "}";
            lock (asked) lastPress = j;
            return j;
        }

        // the programs the doctor can start, as cheap process checks (no files read): true when one has been gone for 45 s
        static bool QuickMissing()
        {
            RegFixes(); bool go = false; DateTime now = DateTime.Now;
            bool here = PeterHere();
            bool canTray = !RigState.SessionOn && !RigState.SimLoading;
            if (here && !canTray) return false;
            bool held = Held() != null;         // W56: while held t.Missing still tracks, only the start is skipped (nothing restarts the second the hold ends)
            Func<string, bool, bool> gone = delegate (string id, bool missing)
            {
                Tries t = TriesFor(id);
                if (!missing) { t.Missing = DateTime.MinValue; return false; }
                if (t.Missing == DateTime.MinValue || held) t.Missing = now;      // W57: held re-arms, so the 45 s run again after the hold ends
                return !held && (now - t.Missing).TotalSeconds >= 45 && !(t.N >= 3 && (now - t.Last).TotalMinutes < 120) && (t.N == 0 || (now - t.Last).TotalSeconds >= 60);
            };
            if (!here || canTray)
            {
                string irdRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "irdashies");
                if (gone("overlays_running", Directory.Exists(irdRoot) && !Running("irdashies") && !Overlays.Busy)) go = true;
                if (gone("crewchief", File.Exists(SpotterGuard.Exe) && !Running("CrewChiefV4"))) go = true;
                // Core rig hardware apps (SimHub, Simucube Tuner, SensitHaptics): heal within 45 s instead of waiting for the 30-min sweep
                foreach (RigApps.App ra in RigApps.List)
                    if (gone(ra.Id, RigApps.Installed(ra.Exe) && !Running(ra.Proc))) go = true;
            }
            // W11-A: while dash\deck-build.lock is fresh (build-deck, deck-refresh, the add-on install) the app is down on purpose: not "gone", nothing counted
            if (!here && gone("streamdeck", File.Exists(StreamDeckExe) && !Running("StreamDeck") && !DeckWatch.Building())) go = true;
            return go;
        }

        static readonly HashSet<string> waitSaid = new HashSet<string>();     // the items whose "waits, Peter is at the PC" is in the log already

        static List<Item> ApplyFixes(List<Item> list)
        {
            RegFixes();
            for (int k = 0; k < list.Count; k++)
            {
                Item it = list[k]; Fix fx; Tries t = TriesFor(it.Id);
                if (it.State == "ok") { t.N = 0; t.Missing = DateTime.MinValue; lock (waitSaid) waitSaid.Remove(it.Id); lock (asked) asked.Remove(it.Id); continue; }   // W33-A: a later death inside the 2 minutes meets the idle rule again
                if (!fixes.TryGetValue(it.Id, out fx)) continue;
                string why = WhyNot(it.Id, Asked(it.Id));
                if (why == "race")
                {
                    // W55: no try used; one line a minute at most for all of them
                    RigState.LogEvery("doctor race hold", 60, "doctor: automatic fixes held, " + Reason(why) + " (" + it.Id + " not " + (AppFixes.Contains(it.Id) ? "started" : "fixed") + ")");
                    continue;
                }
                if (why == "here")
                {
                    // W31-B: no try used; said once per wait in the log, and the item reads the Waiting label
                    it.Say = Waiting;
                    bool first; lock (waitSaid) first = waitSaid.Add(it.Id);
                    if (first) Log.W("doctor: fix " + it.Id + " waits, Peter is at the PC");
                    continue;
                }
                if (why != null) { if (Spent(t) && fx.Giveup.Length > 0) it.Ask = fx.Giveup; continue; }
                lock (waitSaid) waitSaid.Remove(it.Id);
                lock (asked) asked.Remove(it.Id);
                // W11-A: same lock, same rule as the watchdog (DeckWatch.Building): no start, no try used, one log line per lock
                if (it.Id == "streamdeck")
                {
                    bool say; bool hold = DeckWatch.DoctorHold(DeckWatch.Building(), ref deckLockLogged, out say);
                    if (say) Log.W("doctor: Stream Deck is being rebuilt or updated (deck-build.lock) - not starting it");
                    if (hold) continue;
                }
                // Starting irdashies while Squirrel is replacing it (or the exe is locked) is what leaves the
                // Explorer error box. Skip without using up a try, and look again on the next check.
                if (it.Id == "overlays_running" && Overlays.StartWouldFail())
                { Log.W("doctor: overlays app is updating or its program file is in use - not starting it yet"); continue; }
                // W49: no season PDF on this PC: nothing to try (no try used, so his FIX works the moment a PDF is there)
                if (it.Id == "schedule" && string.IsNullOrEmpty(SchedulePdf())) continue;
                t.N++; t.Last = DateTime.Now;
                string did = null;
                try { did = fx.Do(); } catch (Exception ex) { Log.W("Rig Doctor: fixing " + it.Name + ": " + ex.Message); }
                Check c = null; foreach (Check x in checks) if (x.Id == it.Id) c = x;
                Item again = c != null ? RunOne(c) : it;
                if (again.State == "ok")
                {
                    again.Done = did ?? "fixed";
                    Log.W("Rig Doctor fixed: " + it.Name + " - " + again.Done + " (it was: " + it.Detail + ")");
                    lock (gate) { lastFix = again.Done; lastFixAt = DateTime.Now; }
                    t.N = 0; t.Missing = DateTime.MinValue;
                }
                else
                {
                    Log.W("Rig Doctor tried to fix " + it.Name + (did != null ? " (" + did + ")" : "") + " but it still shows: " + again.Detail + " (try " + t.N + " of 3)");
                    if (t.N >= 3 && fx.Giveup.Length > 0) again.Ask = fx.Giveup;
                }
                list[k] = again;
            }
            return list;
        }

        const string StreamDeckExe = @"C:\Program Files\Elgato\StreamDeck\StreamDeck.exe";

        static bool WaitRunning(string name, int seconds) { for (int i = 0; i < seconds * 4 && !Running(name); i++) Thread.Sleep(250); return Running(name); }

        static void StartProgram(string exe, string args)
        {
            ProcessStartInfo psi = new ProcessStartInfo(exe, args ?? ""); psi.UseShellExecute = true; psi.WorkingDirectory = Path.GetDirectoryName(exe);
            Process.Start(psi);
        }

        static bool deckLockLogged;   // W11-A: the "not starting it" line is said once per lock, not every check

        static string FixStreamDeck()
        {
            if (Running("StreamDeck") || !File.Exists(StreamDeckExe) || DeckWatch.Building()) return null;
            StartProgram(StreamDeckExe, "--runinbk");
            return WaitRunning("StreamDeck", 20) ? "started the Stream Deck app" : null;
        }

        // the same restart the OVERLAYS screen uses (irdeck ovl apply, one irdeck command at a time through irdash)
        static string FixOverlays()
        {
            string irdRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "irdashies");
            if (!Directory.Exists(irdRoot) || Running("irdashies") || Overlays.Busy) return null;
            Overlays.Do("ovapply", null);
            for (int i = 0; i < 200 && (Overlays.Busy || i < 4); i++) Thread.Sleep(250);
            return WaitRunning("irdashies", 15) ? "started the overlays app" : null;
        }

        // not running: start it. Running with the wrong name while friends mode is off: put your own name back (the irdeck
        // guest commands that EXIT and the "waiting for the car to stop" retry use).
        static string FixCrewChief()
        {
            if (!Running("CrewChiefV4"))
            {
                // one owner starts CrewChief (09: the doctor and the spotter guard each had a path and could start two within seconds)
                if (!SpotterGuard.StartCrewChief("Rig Doctor")) return null;
                return WaitRunning("CrewChiefV4", 25) ? "started CrewChief" : null;
            }
            string how = CrewChiefNameFix();
            if (how == null || Watch.IrdeckPath == null || !File.Exists(Watch.IrdeckPath)) return null;
            ProcessStartInfo psi = new ProcessStartInfo(Watch.IrdeckPath, "guest " + how);
            psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WorkingDirectory = Path.GetDirectoryName(Watch.IrdeckPath);
            using (Process p = Process.Start(psi)) { if (!p.WaitForExit(45000)) { try { p.Kill(); } catch { } return null; } }
            Thread.Sleep(7000);      // CrewChief restarts to take the name (about 5 s)
            return "reset the CrewChief driver name";
        }

        // Documents\iRacing in OneDrive: pin it (tools\keep-iracing-local.cmd). Started by irdash with no window; irdash runs
        // outside the Claude app, so it is the same as double-clicking it. The tool writes "pinned: N of M" to its log when done.
        static string FixOneDrive()
        {
            string cmd = Path.Combine(root, @"tools\keep-iracing-local.cmd"), log = Path.Combine(root, @"tools\keep-iracing-local.log");
            if (!File.Exists(cmd) || Proc.Running("iRacingSim64DX11")) return null;
            DateTime t0 = DateTime.Now;
            ProcessStartInfo psi = new ProcessStartInfo("cmd.exe", "/c \"\"" + cmd + "\"\"");
            psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WorkingDirectory = Path.GetDirectoryName(cmd);
            using (Process p = Process.Start(psi))
            {
                for (int i = 0; i < 240; i++)
                {
                    Thread.Sleep(250);
                    try { if (File.Exists(log) && File.GetLastWriteTime(log) >= t0 && File.ReadAllText(log).Contains("pinned:")) break; } catch { }
                    if (p.HasExited) break;
                }
            }
            return "set Documents\\iRacing to always stay on this PC (OneDrive)";
        }
        // ---- the checks ----
        static bool Running(string name) { return Proc.Running(name); }

        // A helper started through Explorer runs outside any app sandbox, so it sees what normal programs see:
        // programs started from the Claude app get private AppData copies (2026-10-09, see tools\fix-overlay-install.cmd).
        static Item CheckOverlaysVisible()
        {
            string probe = Path.Combine(dash, "probe.exe"), res = Path.Combine(dash, "probe.txt");
            if (!File.Exists(probe)) return Mk("overlays_visible", "Overlays app visible", "warn", "Check helper dash\\probe.exe missing", "Run dash\\build.ps1");
            DateTime t0 = DateTime.Now;
            try { if (File.Exists(res)) File.Delete(res); } catch { }
            // explorer.exe shows a #32770 titled with the path when the file it was told to open is locked or half-written
            // (a deploy replacing probe.exe). Do not hand it a file we cannot read.
            try { using (FileStream fs = new FileStream(probe, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) { } }
            catch { return Mk("overlays_visible", "Overlays app visible", "warn", "Check helper in use", "Run the check again in a minute"); }
            Process.Start("explorer.exe", "\"" + probe + "\"");
            for (int i = 0; i < 100 && !(File.Exists(res) && File.GetLastWriteTime(res) >= t0.AddSeconds(-1)); i++) Thread.Sleep(100);
            if (!File.Exists(res)) return Mk("overlays_visible", "Overlays app visible", "warn", "Check helper did not answer", "Run the check again");
            Dictionary<string, string> d = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            Thread.Sleep(100);
            foreach (string line in File.ReadAllLines(res)) { int e = line.IndexOf('='); if (e > 0) d[line.Substring(0, e)] = line.Substring(e + 1); }
            string exe = d.ContainsKey("overlays_exe") ? d["overlays_exe"] : "MISSING", cfg = d.ContainsKey("config") ? d["config"] : "MISSING";
            if (exe == "MISSING" || cfg == "MISSING")
                return Mk("overlays_visible", "Overlays app visible", "bad", (exe == "MISSING" ? "Overlays app" : "Overlays settings") + " not visible to normal programs (private copy)",
                    "Double-click tools\\fix-overlay-install.cmd, then press OVERLAYS and a preset");
            return Mk("overlays_visible", "Overlays app visible", "ok", "Overlays app and settings visible", "");
        }

        static Item CheckOverlaysRunning()
        {
            string irdRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "irdashies");
            if (!Directory.Exists(irdRoot)) return Mk("overlays_running", "Overlays running", "bad", "Overlays app (irdashies) not installed", "Run tools\\fix-overlay-install.cmd");
            if (!Running("irdashies")) return Mk("overlays_running", "Overlays running", "bad", "Overlays app not running: no overlays on the race screens", "Press OVERLAYS on the deck, then a preset such as RACE");
            string j = Overlays.Json();
            Match m = Regex.Match(j, "\"onCount\":(\\d+)");
            int n = m.Success ? int.Parse(m.Groups[1].Value) : 0;
            if (n == 0) return Mk("overlays_running", "Overlays running", "ok", "Running \u00B7 all overlays off", "");
            return Mk("overlays_running", "Overlays running", "ok", "Running \u00B7 " + n + " overlay" + (n == 1 ? "" : "s") + " on", "");
        }

        static string CrewChiefName()
        {
            string rootDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Britton_IT_Ltd");
            if (!Directory.Exists(rootDir)) return null;
            string best = null; DateTime bt = DateTime.MinValue;
            foreach (string f in Directory.GetFiles(rootDir, "user.config", SearchOption.AllDirectories))
                if (File.GetLastWriteTime(f) > bt) { bt = File.GetLastWriteTime(f); best = f; }
            if (best == null) return null;
            Match m = Regex.Match(File.ReadAllText(best), "name=\"PERSONALISATION_NAME\"[^>]*>\\s*<value>([^<]*)</value>");
            return m.Success ? m.Groups[1].Value : "";
        }

        // friends mode changes CrewChief's name on purpose; with it off, your own name must be back. Returns the irdeck guest
        // command that puts it right ("voice": a change that was waiting for the car to stop; "off": the remembered own name), or null.
        static string CrewChiefNameFix()
        {
            string dir = Guest.Dir; if (dir == null) return null;
            string f = Path.Combine(dir, "state.ini"); if (!File.Exists(f)) return null;
            Dictionary<string, string> st = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (string l in File.ReadAllLines(f)) { int e = l.IndexOf('='); if (e > 0) st[l.Substring(0, e)] = l.Substring(e + 1); }
            Func<string, string> g = delegate (string k) { string v; return st.TryGetValue(k, out v) ? v.Trim() : ""; };
            if (g("active") == "1") return null;
            string cur = CrewChiefName(); if (cur == null) return null;
            if (g("cc_pending") != "") return "voice";
            string own = g("own_cc_name");
            if (own != "" && cur != (own == "-" ? "" : own)) return "off";
            return null;
        }

        // G1: a device app, by its process (rigapps.cs). Detail is the 2-4 word reason RIG and HOME may show.
        static readonly Dictionary<string, string[]> RigAppWords = new Dictionary<string, string[]> {
            { "simhub", new[] { "Flag lights (SimHub)", "SimHub" } }, { "wheel", new[] { "Wheel (Simucube Tuner)", "Simucube Tuner" } }, { "sensit", new[] { "Haptics (Sensit)", "Sensit Cockpit" } } };
        public static string[] CheckRigAppForTest(string id) { Item i = CheckRigApp(id); return new[] { i.Id, i.Name, i.State, i.Detail, i.Fix }; }
        public static string[] CheckFlagProfileForTest() { Item i = CheckFlagProfile(); return new[] { i.Id, i.Name, i.State, i.Detail, i.Fix }; }
        static Item CheckRigApp(string id)
        {
            RigApps.App a = RigApps.Find(id); string[] w = RigAppWords[id];
            RigApps.Look l = RigApps.Of(a, 0);
            if (!l.Installed) return Mk(id, w[0], "warn", w[1] + " not installed", "Ask Claude");
            if (!l.Up) return Mk(id, w[0], "bad", w[1] + " not running", "Press RIG ON");
            return Mk(id, w[0], "ok", w[1] + " running", "");
        }
        // what SimHub last saved for the DF-8's matrix (it writes on close; not a live reading). Never changed here: Peter picks it in SimHub.
        static Item CheckFlagProfile()
        {
            string name; string p = RigApps.FlagProfileState(out name);
            if (p == "ok") return Mk("simhub_profile", "Flag profile", "ok", "Flags Only profile", "");
            if (p == "other") return Mk("simhub_profile", "Flag profile", "bad", "Wrong flag profile", "Pick Flags Only in SimHub");
            return Mk("simhub_profile", "Flag profile", "warn", "Flag profile unread", "Ask Claude");
        }

        static Item CheckCrewChief()
        {
            if (!Running("CrewChiefV4")) return Mk("crewchief", "Spotter (CrewChief)", "warn", "CrewChief not running: no spotter or engineer voice", "Press RIG ON");
            string n = CrewChiefName();
            if (CrewChiefNameFix() != null) return Mk("crewchief", "Spotter (CrewChief)", "warn", "Running \u00B7 driver name is " + (string.IsNullOrEmpty(n) ? "empty" : n) + " (friends mode leftover)", "Reset when no session is running");
            return Mk("crewchief", "Spotter (CrewChief)", "ok", "Running" + (n == null ? "" : n.Length > 0 ? " \u00B7 driver name " + n : " \u00B7 no driver name"), "");
        }
        static string FileText(string path) { using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) using (StreamReader r = new StreamReader(fs, Encoding.GetEncoding(28591))) return r.ReadToEnd(); }

        // the Windows lock screen is in front (the same look tests\guard.ps1 takes): the add-on's page does not run then, and a
        // Stream Deck restart cannot help until Peter unlocks. No window in front at all counts as locked too (screens off).
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();     // GetWindowThreadProcessId is declared further down (the stray-dialog look)
        static bool PcLocked()
        {
            try
            {
                IntPtr h = GetForegroundWindow(); if (h == IntPtr.Zero) return true;
                uint pid; GetWindowThreadProcessId(h, out pid); if (pid == 0) return true;
                return Process.GetProcessById((int)pid).ProcessName.StartsWith("LockApp", StringComparison.OrdinalIgnoreCase);
            }
            catch { return false; }
        }

        static Item CheckStreamDeck()
        {
            if (!Running("StreamDeck")) return Mk("streamdeck", "Stream Deck", "bad", "Stream Deck app not running: the keys do nothing", "Starts when no session is running");
            string installed = "", ready = "";
            string man = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), @"Elgato\StreamDeck\Plugins\com.peter.rigintro.sdPlugin\manifest.json");
            if (File.Exists(man)) { Match m = Regex.Match(FileText(man), "\"Version\"\\s*:\\s*\"([\\d.]+)\""); if (m.Success) installed = m.Groups[1].Value; }
            string inst = Path.Combine(root, @"deck-intro\install.ps1");
            if (File.Exists(inst)) { Match m = Regex.Match(FileText(inst), "\\$ver\\s*=\\s*'([\\d.]+)'"); if (m.Success) ready = m.Groups[1].Value; }
            if (installed == "") return Mk("streamdeck", "Stream Deck", "warn", "Rig Intro add-on not installed (friends mode, overlays)", "Run deck-intro\\install.ps1, then click Install in Stream Deck");
            if (ready != "" && installed != ready) return Mk("streamdeck", "Stream Deck", "ok", "Running \u00B7 Rig Intro add-on " + installed + " (" + ready + " ready to install)", "");
            // the add-on asks every 2 s, but an older add-on page is slowed to about once a minute when hidden: only 2.5 minutes of silence counts.
            // 2026-11-14 21:02 (the first night check): irdash had been restarted at 21:00 with the PC locked; the add-on could not come back
            // until Peter unlocked at 21:06, and the Doctor restarted Stream Deck three times for nothing. So: silence counts only after
            // irdash has been up 10 minutes (the add-on reconnects on its own), and never while the PC is locked (asleep, not broken).
            if (Showcase.DeckPollAge > 150)
            {
                if (PcLocked()) return Mk("streamdeck", "Stream Deck", "ok", "Running \u00B7 Rig Intro add-on asleep (the PC is locked)", "");
                if (Showcase.UptimeSec < 600) return Mk("streamdeck", "Stream Deck", "ok", "Running \u00B7 Rig Intro add-on starting", "");
                return Mk("streamdeck", "Stream Deck", "warn", "Rig Intro add-on silent for over 2 min", "Close and open the Stream Deck app");
            }
            return Mk("streamdeck", "Stream Deck", "ok", "Running \u00B7 Rig Intro add-on " + installed, "");
        }

        static string Duration(TimeSpan t) { return t.TotalHours >= 1 ? (int)t.TotalHours + " h " + t.Minutes + " min" : (int)t.TotalMinutes + " min"; }

        static Item CheckIrdash()
        {
            DateTime built = File.GetLastWriteTime(Assembly.GetExecutingAssembly().Location);
            return Mk("irdash", "Paddock program", "ok", "Built " + built.ToString("d MMM HH:mm", CultureInfo.InvariantCulture) + " \u00B7 running " + Duration(DateTime.Now - Program.StartedAt) + (Sdk.Latest.Connected ? " \u00B7 linked to iRacing" : " \u00B7 waiting for iRacing"), "");
        }

        static Item CheckScreens()
        {
            List<Systems.Disp> all = Systems.Displays(), race = new List<Systems.Disp>();
            foreach (Systems.Disp d in all) if (d.W == 2560 && d.H == 1440) race.Add(d);
            if (race.Count < 3) return Mk("screens", "Race screens", "bad", "Windows shows " + race.Count + " race screen" + (race.Count == 1 ? "" : "s") + " (2560\u00D71440), not 3", "Check display cables and screen power");
            int hz = int.MaxValue, notFlipped = 0; bool middleMain = false, layout = false; int left = 0, right = 0;
            foreach (Systems.Disp d in race)
            {
                hz = Math.Min(hz, d.Hz);
                if (d.Orient != 2) notFlipped++;
                if (d.Bounds.X == 0 && d.Bounds.Y == 0 && d.Primary) middleMain = true;
                if (d.Bounds.X == -2560 && d.Bounds.Y == 0) left++;
                if (d.Bounds.X == 2560 && d.Bounds.Y == 0) right++;
            }
            layout = left == 1 && right == 1 && middleMain;
            string detail = race.Count + " \u00D7 2560\u00D71440 at " + hz + " Hz, " + (notFlipped == 0 ? "rotated 180\u00B0" : notFlipped + " not rotated") + (layout ? " \u00B7 middle is main" : "");
            if (hz < 165) return Mk("screens", "Race screens", "warn", detail, "Set 165 Hz in Windows display settings (Advanced display)");
            if (notFlipped > 0) return Mk("screens", "Race screens", "warn", detail, "Double-click FLIP SIM SCREENS.cmd");
            if (!layout) return Mk("screens", "Race screens", "warn", detail + " \u00B7 wrong screen order", "Double-click MAKE MIDDLE SCREEN MAIN.cmd, or SWAP SCREENS 1 and 3.cmd");
            return Mk("screens", "Race screens", "ok", detail, "");
        }

        // iRacing's own graphics file, read-only (iRacing rewrites it when the sim closes)
        static Item CheckGraphics()
        {
            string ini = SimSettings.GraphicsFile;
            if (!File.Exists(ini)) return Mk("graphics", "iRacing graphics", "warn", "Graphics file not found", "Start iRacing once");
            Dictionary<string, string> v = SimSettings.Graphics(ini);
            Func<string, string> g = delegate (string k) { string s; return v.TryGetValue(k, out s) ? s : "?"; };
            // W5-1: the frame limit is the sim's own setting (SimSettings.FpsCap, W0-9's reader), whatever number Peter set it to
            double fps = SimSettings.FpsCap(v);
            string cap = fps > 0 ? "frame limit " + fps.ToString("0", CultureInfo.InvariantCulture) : "no frame limit";
            string reflex = g("NvReflexMode") == "0" ? "Reflex off" : "Reflex on";
            string mirrors = g("MaxCockpitMirrors") + " mirrors, " + (g("MirrorDetail") == "1" ? "high" : "low") + " detail" + (g("VirtualMirrors") == "1" ? ", virtual mirror on" : "");
            string detail = cap + " · " + reflex + " · " + mirrors;
            // Accept either the original 4-mirror setup or the FPS-optimized Reflex + 2-mirror setup (frame limit required)
            int mCnt; int.TryParse(g("MaxCockpitMirrors"), out mCnt);
            string nv = g("NvReflexMode");
            bool settled = fps > 0 && (nv == "0" || nv == "1" || nv == "2") && mCnt >= 2;
            if (!settled) return Mk("graphics", "iRacing graphics", "warn", detail + " (expected: frame limit on, >= 2 mirrors)", "Check iRacing graphics settings");
            return Mk("graphics", "iRacing graphics", "ok", detail, "");
        }

        static Item CheckDisk()
        {
            string[] paths = { @"C:\Program Files (x86)\iRacing", TrackMaps.TelemetryDir };
            double free = double.MaxValue; string where = "";
            foreach (string p in paths)
            {
                if (string.IsNullOrEmpty(p) || !Directory.Exists(p)) continue;
                DriveInfo di = new DriveInfo(Path.GetPathRoot(p));
                double gb = di.AvailableFreeSpace / 1073741824.0;
                if (gb < free) { free = gb; where = di.Name.TrimEnd('\\'); }
            }
            if (free == double.MaxValue) return Mk("disk", "Disk space", "warn", "iRacing drive not found", "Ask Claude");
            double tel = 0; int files = 0;
            try { foreach (string f in Directory.GetFiles(TrackMaps.TelemetryDir, "*.ibt")) { tel += new FileInfo(f).Length; files++; } } catch { }
            string detail = where + " has " + free.ToString("0") + " GB free" + (files > 0 ? "; telemetry files take " + (tel / 1073741824.0).ToString("0.0", CultureInfo.InvariantCulture) + " GB (" + files + " files)" : "");
            string st = DiskState(free);
            Item it = Mk("disk", "Disk space", st, detail, "Delete old .ibt files in Documents\\iRacing\\telemetry");
            if (st == "bad") it.Ask = "DISK " + Gb(free) + " GB LEFT";
            return it;
        }

        // W33-A: the vault drive uses the recorder's one figure (Recorder.MinFreeGb, 50 GB) like the recorder and RACES; under 15 GB needs him
        public static string VaultState(double gb) { return gb < 15 ? "bad" : gb < Recorder.MinFreeGb ? "warn" : "ok"; }
        // W35-A: the iRacing drive holds the sim and the .ibt files, so it warns at 40 GB (the vault keeps the recorder's 50); under 15 GB needs him
        public static string DiskState(double gb) { return gb < 15 ? "bad" : gb < 40 ? "warn" : "ok"; }
        static string Gb(double gb) { return Math.Floor(gb).ToString("0", CultureInfo.InvariantCulture); }
        static double RealFreeGb(string path)
        {
            try
            {
                string r = Path.GetPathRoot(path ?? ""); if (string.IsNullOrEmpty(r)) return -1;
                DriveInfo di = new DriveInfo(r); if (!di.IsReady) return -1;
                return di.AvailableFreeSpace / 1073741824.0;
            }
            catch { return -1; }
        }

        // ---- W31-B: the checks the nightly had and the Doctor did not; each warns only, none has a fix ----
        // VOICE: TALK needs a key and a microphone (voice.cs Provider, the RIG page's mic list)
        static Item CheckVoice()
        {
            string p = VoiceProvider() ?? "none"; int mics = MicCount();
            if (p == "off") return Mk("voice", "Voice", "ok", "VOICE OFF", "");
            if (p == "none") return Mk("voice", "Voice", "warn", "KEY NEEDED", "Press PASTE KEY on the RIG page");
            if (mics <= 0) return Mk("voice", "Voice", "warn", "NO MIC", "Plug in the headset");
            return Mk("voice", "Voice", "ok", p.ToUpperInvariant() + " \u00B7 " + mics + (mics == 1 ? " MIC" : " MICS"), "");
        }

        // the recorder and the voice both need vault\bin\ffmpeg.exe
        static Item CheckRecorder()
        {
            string f = FfmpegFile();
            bool there = false; try { there = !string.IsNullOrEmpty(f) && File.Exists(f); } catch { }
            return there ? Mk("recorder", "Recorder", "ok", "RECORDER READY", "") : Mk("recorder", "Recorder", "warn", "NO RECORDER", "vault\\bin\\ffmpeg.exe is missing");
        }

        // the videos and the field logs live on the vault's drive, which may not be the iRacing drive
        static Item CheckVaultDisk()
        {
            double gb = FreeGb(VaultDir());
            if (gb < 0) return Mk("vault_disk", "Vault disk", "warn", "VAULT DRIVE MISSING", "Plug in the vault drive");
            string st = VaultState(gb);
            Item it = Mk("vault_disk", "Vault disk", st, "VAULT DISK " + Gb(gb) + " GB", "Delete old races on the RACES page");
            if (st == "bad") it.Ask = "VAULT DISK " + Gb(gb) + " GB LEFT";
            return it;
        }

        // the .ibt folder (iRacing writes it, the maps and REVIEW read it) and the field logs (field.cs writes them every leader lap):
        // a probe file is written (and deleted) in the field log folder only; the .ibt folder is read, not written (W33-A)
        static Item CheckFolders()
        {
            string[] dirs = WritableDirs();
            // W33-A: iRacing's telemetry folder is only looked at (attributes + access rules), never a file made there (CLAUDE.md rule 2)
            if (dirs.Length > 0 && string.IsNullOrEmpty(dirs[0])) return Mk("folders", "Folders writable", "warn", "TELEMETRY FOLDER NOT SET", "iRacing's telemetry folder is not known yet");
            for (int i = 0; i < dirs.Length && i < WritableNames.Length; i++)
                if (!(i == 0 ? AccessAllows(dirs[i]) : CanWrite(dirs[i], true))) return Mk("folders", "Folders writable", "warn", "FOLDER NOT WRITABLE \u00B7 " + WritableNames[i], "Check the folder's permissions and the drive");
            return Mk("folders", "Folders writable", "ok", "FOLDERS WRITABLE", "");
        }
        // make: the folder is ours (the field logs) and may be made now, as field.cs would; iRacing's own telemetry folder is never made here
        // folder exists, is not read-only, and the user (or a group of theirs) may create files there and is not denied it. No file is touched.
        // test seam: the ACL read
        public static Func<DirectoryInfo, System.Security.AccessControl.DirectorySecurity> AclRead = delegate (DirectoryInfo d) { return d.GetAccessControl(); };
        static bool AccessAllows(string dir)
        {
            try
            {
                DirectoryInfo di = new DirectoryInfo(dir);
                // a missing folder is not writable; ReadOnly is ignored (Windows does not enforce it for new files, redirected Documents carry it)
                if (!di.Exists) return false;
                System.Security.Principal.WindowsIdentity me = System.Security.Principal.WindowsIdentity.GetCurrent();
                HashSet<string> sids = new HashSet<string>();
                if (me.User != null) sids.Add(me.User.Value);
                // deny-only groups (a filtered admin token) never grant anything
                HashSet<string> denyOnly = new HashSet<string>();
                foreach (System.Security.Claims.Claim c in me.Claims) if (c.Type == System.Security.Claims.ClaimTypes.DenyOnlySid) denyOnly.Add(c.Value);
                if (me.Groups != null) foreach (System.Security.Principal.IdentityReference g in me.Groups) sids.Add(g.Value);
                System.Security.AccessControl.FileSystemRights allow = 0, deny = 0, need = System.Security.AccessControl.FileSystemRights.CreateFiles;
                foreach (System.Security.AccessControl.FileSystemAccessRule r in AclRead(di).GetAccessRules(true, true, typeof(System.Security.Principal.SecurityIdentifier)))
                {
                    if (!sids.Contains(r.IdentityReference.Value)) continue;
                    if (r.AccessControlType == System.Security.AccessControl.AccessControlType.Allow) { if (!denyOnly.Contains(r.IdentityReference.Value)) allow |= r.FileSystemRights; }
                    else deny |= r.FileSystemRights;
                }
                return (allow & need) == need && (deny & need) == 0;
            }
            catch { return true; } // an unreadable ACL is unknown, not "not writable"
        }
        static bool CanWrite(string dir, bool make)
        {
            if (string.IsNullOrEmpty(dir)) return false;
            string f = null;
            try
            {
                if (!Directory.Exists(dir)) { if (!make) return false; Directory.CreateDirectory(dir); }
                f = Path.Combine(dir, "paddock-probe-" + Guid.NewGuid().ToString("N").Substring(0, 8) + ".tmp");
                File.WriteAllText(f, "probe");
                File.Delete(f);
                return true;
            }
            catch { try { if (f != null && File.Exists(f)) File.Delete(f); } catch { } return false; }
        }

        // the add-on: a newer build staged than installed is said, never installed here (the update restarts Stream Deck: the lead's)
        static Item CheckAddon()
        {
            string inst = AddOn.Version(AddonInstalledDir()), staged = AddOn.Version(AddonStagedDir());
            if (inst == "") return Mk("addon", "Stream Deck add-on", "warn", "ADD-ON MISSING", "The add-on installs from deck-intro");
            if (staged != "" && Newer(staged, inst)) return Mk("addon", "Stream Deck add-on", "warn", "ADD-ON " + staged + " READY", "The update restarts Stream Deck");
            return Mk("addon", "Stream Deck add-on", "ok", "ADD-ON " + inst, "");
        }
        // W49 (findings-pass-39 item 2): the official schedule's last week has gone (HOME says SEASON OVER). Warn only: FIX loads the
        // newest season PDF found in Downloads or data\official; with none there the press says NOT FIXED · NO PDF.
        static Item CheckSchedule()
        {
            if (!ScheduleOver()) return Mk("schedule", "Season schedule", "ok", "SCHEDULE CURRENT", "");      // (official=0: never over)
            string pdf = SchedulePdf();
            return Mk("schedule", "Season schedule", "warn", "SCHEDULE OLD", string.IsNullOrEmpty(pdf) ? "Download the new season PDF" : "Load " + pdf);
        }

        // 1.17.10 is newer than 1.17.9 (by number, part by part; a missing part is 0)
        public static bool Newer(string a, string b)
        {
            string[] x = a.Split('.'), y = b.Split('.');
            for (int i = 0; i < Math.Max(x.Length, y.Length); i++)
            {
                long p = 0, q = 0;
                if (i < x.Length) long.TryParse(x[i], out p);
                if (i < y.Length) long.TryParse(y[i], out q);
                if (p != q) return p > q;
            }
            return false;
        }

        static Item CheckTelemetry()
        {
            string ini = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), @"iRacing\app.ini");
            if (!File.Exists(ini)) return Mk("telemetry", "Telemetry saving", "warn", "app.ini not found", "Start iRacing once");
            string t = FileText(ini);
            bool disk = Regex.IsMatch(t, @"(?m)^irsdkEnableDisk=1"), auto = Regex.IsMatch(t, @"(?m)^irsdkAutoLogDisk=1");
            if (disk && auto) return Mk("telemetry", "Telemetry saving", "ok", "Saving a telemetry file every session", "");
            return Mk("telemetry", "Telemetry saving", "warn", "iRacing is not saving telemetry: no new track maps or lap analysis", "Ask Claude to switch it on (sim closed)");
        }

        // irdash.ini sim_priority: the sim is raised to High priority when a session starts (data.cs)
        // last session's frame rate in one sentence (perf.cs); amber only when the Performance page found something for Peter to look at
        // A freeze in the last race shows in amber with the black box sentence (lap, place, likely cause).
        static Item CheckPerf()
        {
            string pending; PerfRow last = Perf.LastSession(PerfStore.All(), PerfFiles.List(), PerfReports.SimBusy, out pending);
            bool froze = pending == null && last != null && last.V >= 2 && last.FrzLen > 0;      // the same rule as Perf.Summary
            int look = PerfCheck.AttentionCount();
            // 2026-11-14 (W5-4 night run): amber only for a FREEZE. The checklist's advisory ("N to check") stays in the words, never a thing of its own:
            // the nightly line and RIG count amber items, and a smooth race must not read as a fault every morning.
            return Mk("performance", "Frame rate", froze ? "warn" : "ok", PerfLabel(pending != null, PerfReports.State == "done", last, look), froze ? "Open the Performance page" : "");
        }

        // W31-B: the frame-rate line as a label: SMOOTH, middle dot, 3 TO CHECK; FREEZE, middle dot, LAP 12; GPU LIMIT (the Performance page keeps the sentences)
        public static string PerfLabel(bool pending, bool reportsDone, PerfRow last, int look)
        {
            string s;
            if (pending) s = "REPORT PENDING";
            else if (last == null) s = reportsDone ? "NO REPORT YET" : "REPORTS PREPARING";
            else if (last.V >= 2 && last.FrzLen > 0) s = "FREEZE" + (last.FrzLap >= 0 ? " \u00B7 LAP " + ((int)last.FrzLap).ToString(CultureInfo.InvariantCulture) : "");
            else
                switch (last.Verdict)
                {
                    case "held": s = "HELD LIMIT"; break;
                    case "gpu": s = "GPU LIMIT"; break;
                    case "cpu": s = "CPU LIMIT"; break;
                    default: s = "SMOOTH"; break;
                }
            if (look > 0 && last != null && !pending) s += " \u00B7 " + look + " TO CHECK";
            return s;
        }

        // Once a minute with the sim closed (Tick's 20 s timer runs on the UI thread, so the work goes to a background thread): the
        // frame-rate line follows the reports as they land ("still being processed" -> the race's own sentence) without a whole new check.
        static DateTime lastPerf = DateTime.MinValue;
        static int perfBusy;
        static void RefreshPerf()
        {
            if ((DateTime.Now - lastPerf).TotalSeconds < 60 || PerfSampler.SimRunning) return;
            bool has; lock (gate) has = !running && items.Exists(delegate (Item i) { return i.Id == "performance"; });
            if (!has || Interlocked.CompareExchange(ref perfBusy, 1, 0) != 0) return;
            lastPerf = DateTime.Now;
            Thread t = new Thread(delegate ()
            {
                try
                {
                    Item fresh = CheckPerf();
                    lock (gate)
                        for (int k = 0; k < items.Count; k++)
                            if (items[k].Id == "performance" && (items[k].Detail != fresh.Detail || items[k].State != fresh.State)) { items[k] = fresh; Log.W("doctor: frame rate now: " + fresh.Detail); }
                }
                catch (Exception ex) { Log.W("doctor: frame rate: " + ex.Message); }
                finally { Interlocked.Exchange(ref perfBusy, 0); }
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Start();
        }

        static Item CheckSimPriority()
        {
            bool problem; string d = SimPriority.Describe(out problem);
            if (problem) return Mk("sim_priority", "Sim priority", "warn", d, "Ask Claude: priority not raised (the sim may run as administrator)");
            return Mk("sim_priority", "Sim priority", "ok", d, "");
        }

        // Documents\iRacing lives in OneDrive on this PC. "Always keep on this device" (the pinned attribute) stops OneDrive
        // from turning settings and telemetry into online-only files. Read-only: tools\keep-iracing-local.cmd sets it.
        static Item CheckOneDrive()
        {
            string docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), dir = Path.Combine(docs, "iRacing");
            if (!Directory.Exists(dir)) return Mk("onedrive", "iRacing files on this PC", "warn", "Documents\\iRacing folder not found", "Start iRacing once");
            string od = Environment.GetEnvironmentVariable("OneDrive");
            bool inOneDrive = docs.IndexOf("OneDrive", StringComparison.OrdinalIgnoreCase) >= 0 || (!string.IsNullOrEmpty(od) && dir.StartsWith(od, StringComparison.OrdinalIgnoreCase));
            if (!inOneDrive) return Mk("onedrive", "iRacing files on this PC", "ok", "Documents\\iRacing is not in OneDrive", "");
            int attr = (int)File.GetAttributes(dir);
            bool pinned = (attr & 0x80000) != 0, unpinned = (attr & 0x100000) != 0;
            int online = 0, total = 0;
            try { foreach (string f in Directory.GetFiles(TrackMaps.TelemetryDir, "*.ibt")) { total++; if (Career.OnlineOnly(new FileInfo(f))) online++; } } catch { }
            const string fix = "Double-click tools\\keep-iracing-local.cmd";
            if (online > 0) return Mk("onedrive", "iRacing files on this PC", "warn", online + " of " + total + " telemetry files are online-only in OneDrive: lap data and track maps skip them", fix);
            if (unpinned) return Mk("onedrive", "iRacing files on this PC", "warn", "Documents\\iRacing is set to \"free up space\" in OneDrive", fix);
            if (!pinned) return Mk("onedrive", "iRacing files on this PC", "warn", "Documents\\iRacing is not set to \"always keep on this device\" in OneDrive", fix);
            return Mk("onedrive", "iRacing files on this PC", "ok", "Documents\\iRacing is kept on this PC (OneDrive)", "");
        }

        // ---- stray launcher dialogs (WS6 follow-up, 2026-10-10) ----
        // Starting an app through explorer.exe leaves a standard dialog (class #32770, title = the exe path, one OK
        // button) when the launch fails — for example while Squirrel is replacing irdashies.exe. It has no owner on
        // screen, so it sat on the middle screen, behind the sim, for a whole session. WM_CLOSE does not activate it.
        // The owner is explorer.exe. tests\doctor-test.ps1 writes dash\stray-owner.txt with a stand-in process name
        // so the same check can close a fake dialog that explorer does not own.
        delegate bool StrayEnum(IntPtr h, IntPtr l);
        static readonly object strayGate = new object();
        [DllImport("user32.dll")] static extern bool EnumWindows(StrayEnum f, IntPtr l);
        [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, StrayEnum f, IntPtr l);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);

        static string ExtraOwner()
        {
            try
            {
                if (dash == null || !Sdk.TestHook) return "";   // test hook only: a stand-in owner for tests
                string f = Path.Combine(dash, "stray-owner.txt");
                if (!File.Exists(f)) return "";
                string s = File.ReadAllText(f);
                int n = s.IndexOfAny(new char[] { '\r', '\n' });
                if (n >= 0) s = s.Substring(0, n);
                s = s.Trim();
                if (s.Length == 0 || s.Length > 40) return "";
                if (s.IndexOf('\\') >= 0 || s.IndexOf('/') >= 0) return "";
                return s;
            }
            catch { return ""; }
        }

        static bool StrayTitle(string title)
        {
            if (string.IsNullOrEmpty(title) || title.IndexOf('\\') < 0) return false;
            string t = title.ToLowerInvariant();
            if (t.IndexOf("irdashies") >= 0) return true;
            if (t.IndexOf("irdash.exe") >= 0) return true;
            if (t.IndexOf("crewchief") >= 0) return true;
            if (t.IndexOf("streamdeck") >= 0) return true;
            return false;
        }

        static bool LauncherOwns(IntPtr h, string extra)
        {
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            if (pid == 0) return false;
            string name;
            try { name = Process.GetProcessById((int)pid).ProcessName; }
            catch { return false; }
            if (name.Equals("explorer", StringComparison.OrdinalIgnoreCase)) return true;
            return extra.Length > 0 && name.Equals(extra, StringComparison.OrdinalIgnoreCase);
        }

        static string DialogText(IntPtr h)
        {
            StringBuilder acc = new StringBuilder();
            StrayEnum cb = delegate (IntPtr c, IntPtr l)
            {
                StringBuilder cls = new StringBuilder(64);
                GetClassName(c, cls, 64);
                if (cls.ToString() != "Static") return true;
                StringBuilder t = new StringBuilder(1024);
                GetWindowText(c, t, 1024);
                string s = t.ToString().Trim();
                if (s.Length == 0) return true;
                if (acc.Length > 0) acc.Append(' ');
                if (acc.Length < 500) acc.Append(s);
                return true;
            };
            EnumChildWindows(h, cb, IntPtr.Zero);
            return acc.ToString().Trim();
        }

        static int ClearStrayDialogs()
        {
            if (!Monitor.TryEnter(strayGate)) return 0;
            try
            {
                string extra = ExtraOwner();
                List<IntPtr> hit = new List<IntPtr>();
                StrayEnum cb = delegate (IntPtr h, IntPtr l)
                {
                    if (!IsWindowVisible(h)) return true;
                    StringBuilder cls = new StringBuilder(32);
                    GetClassName(h, cls, 32);
                    if (cls.ToString() != "#32770") return true;
                    StringBuilder tb = new StringBuilder(512);
                    GetWindowText(h, tb, 512);
                    if (!StrayTitle(tb.ToString())) return true;
                    if (!LauncherOwns(h, extra)) return true;
                    hit.Add(h);
                    return true;
                };
                EnumWindows(cb, IntPtr.Zero);
                int closed = 0;
                foreach (IntPtr h in hit)
                {
                    if (!IsWindowVisible(h)) continue;
                    StringBuilder tb = new StringBuilder(512);
                    GetWindowText(h, tb, 512);
                    string title = tb.ToString();
                    string text = DialogText(h);
                    if (text.Length > 400) text = text.Substring(0, 400);
                    PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero);   // WM_CLOSE. Posted, so it cannot steal focus.
                    string show = title.Length > 300 ? title.Substring(0, 300) : title;
                    Log.W("Rig Doctor: closed a launcher error (" + show + ")" + (text.Length > 0 ? " - " + text : ""));
                    closed++;
                }
                return closed;
            }
            finally { Monitor.Exit(strayGate); }
        }

        // ---- JSON for the top screen ----
        public static string Json()
        {
            RegFixes();
            lock (gate)
            {
                CultureInfo inv = CultureInfo.InvariantCulture;
                int ok = 0, warn = 0, bad = 0;
                List<string> js = new List<string>(); string ask = "";
                foreach (Item i in items)
                {
                    if (i.State == "ok") ok++; else if (i.State == "warn") warn++; else bad++;
                    // W31-B: fixable = the Doctor has a fix for this item (the pages show FIX only then); say = the fix's own state label
                    js.Add("{\"id\":" + Json_.S(i.Id) + ",\"name\":" + Json_.S(i.Name) + ",\"state\":" + Json_.S(i.State) + ",\"detail\":" + Json_.S(i.Detail) + ",\"fix\":" + Json_.S(i.Fix) + ",\"done\":" + Json_.S(i.Done) + ",\"ask\":" + Json_.S(i.Ask) +
                           ",\"fixable\":" + (fixes.ContainsKey(i.Id) ? "true" : "false") + ",\"say\":" + Json_.S(i.Say) + "}");
                    if (i.Ask.Length > 0 && ask.Length == 0) ask = i.Ask;
                }
                string head = ranAt == DateTime.MinValue ? (running ? "Checking the rig" : "Not checked yet")
                            : bad > 0 ? bad + (bad == 1 ? " thing needs fixing" : " things need fixing")
                            : warn > 0 ? warn + (warn == 1 ? " thing to look at" : " things to look at") : "All " + ok + " checks pass";
                bool show = DateTime.Now < showUntil && !Program.IsDriving;
                return "{\"ranAt\":" + (ranAt == DateTime.MinValue ? "null" : Json_.S(ranAt.ToString("s"))) + ",\"age\":" + (ranAt == DateTime.MinValue ? "null" : (DateTime.Now - ranAt).TotalSeconds.ToString("0", inv)) +
                       ",\"ask\":" + Json_.S(ask) + ",\"fixed\":" + Json_.S(lastFixAt != DateTime.MinValue && (DateTime.Now - lastFixAt).TotalMinutes < 120 ? lastFix : "") + ",\"running\":" + (running ? "true" : "false") + ",\"show\":" + (show ? "true" : "false") + ",\"showSeq\":" + showSeq +
                       ",\"ok\":" + ok + ",\"warn\":" + warn + ",\"bad\":" + bad + ",\"headline\":" + Json_.S(head) +
                       ",\"deckAge\":" + (Showcase.DeckPollAge > 86400 ? "null" : Showcase.DeckPollAge.ToString("0", inv)) + ",\"timings\":" + Json_.S(Timings.Summary()) + ",\"items\":[" + string.Join(",", js.ToArray()) + "]}";
            }
        }
    }

    // ---------------- Timing log (S1) ----------------
    // dash\timings.tsv: when, event, seconds, note. Events:
    //   boot_irdash      Windows start -> this program running
    //   boot_ui          Windows start -> the iRacing UI window is up
    //   start_to_sim     START pressed -> the sim program started (only when START had to start it)
    //   sim_to_session   sim started -> session loaded (telemetry flowing)
    //   start_to_session START pressed -> session loaded
    //   start_to_car     START pressed -> in the car on track
    //   session_to_car   session loaded -> in the car on track
    //   sim_exit         session ended -> sim program gone
    // irdeck writes dash\start-mark.txt when a START key runs; the rest irdash sees for itself.
    static class Timings
    {
        static string file, markFile;
        static readonly object gate = new object();
        static DateTime connectedAt = DateTime.MinValue, disconnectedAt = DateTime.MinValue;
        static bool carLogged = true, exitPending;
        static Process exiting;
        static bool bootUiDone;
        static DateTime bootAt;

        public static void Init(string tsv, string mark)
        {
            file = tsv; markFile = mark;
            try { if (!string.IsNullOrEmpty(mark)) TestRuns.FilePath = Path.Combine(Path.GetDirectoryName(mark), "test-sessions.txt"); } catch { }   // PL-1: sessions a test started (home.cs)
            bootAt = DateTime.Now.AddSeconds(-Showcase.UptimeSec);
            try
            {
                // keep the log short
                if (File.Exists(file)) { string[] l = File.ReadAllLines(file); if (l.Length > 2000) File.WriteAllLines(file, new List<string>(l).GetRange(l.Length - 1500, 1500).ToArray()); }
            }
            catch { }
            if (Showcase.UptimeSec < 900 && !LoggedSinceBoot("boot_irdash")) Add("boot_irdash", Showcase.UptimeSec, "");
            bootUiDone = Showcase.UptimeSec > 1200 || LoggedSinceBoot("boot_ui");
        }

        public static void Add(string ev, double secs, string note)
        {
            if (file == null) return;
            try
            {
                lock (gate)
                    File.AppendAllText(file, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "\t" + ev + "\t" + secs.ToString("0.0", CultureInfo.InvariantCulture) + "\t" + (note ?? "") + "\r\n");
                Log.W("timing: " + ev + " " + secs.ToString("0.0", CultureInfo.InvariantCulture) + " s");
            }
            catch (Exception ex) { Log.W("timings: " + ex.Message); }
        }

        static bool LoggedSinceBoot(string ev)
        {
            try
            {
                if (!File.Exists(file)) return false;
                foreach (string l in File.ReadAllLines(file))
                {
                    string[] f = l.Split('\t'); DateTime when;
                    if (f.Length >= 3 && f[1] == ev && DateTime.TryParseExact(f[0], "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture, DateTimeStyles.None, out when) && when >= bootAt.AddSeconds(-10)) return true;
                }
            }
            catch { }
            return false;
        }

        // the START key's moment (UTC ticks, then a tab and what pressed it); only trusted for 20 minutes
        static bool Mark(out DateTime when)
        {
            when = DateTime.MinValue;
            try
            {
                if (markFile == null || !File.Exists(markFile)) return false;
                long t; string[] p = File.ReadAllText(markFile).Split('\t');
                if (!long.TryParse(p[0].Trim(), out t)) return false;
                when = new DateTime(t, DateTimeKind.Utc).ToLocalTime();
                return (DateTime.Now - when).TotalMinutes < 20 && when < DateTime.Now;
            }
            catch { return false; }
        }

        // the label after the START key's moment: "TEST" when a test that owns the sim pressed it (irdeck: MarkLabel)
        static bool MarkIsTest()
        {
            try { string[] p = File.ReadAllText(markFile).Split('\t'); return p.Length > 1 && p[1].Trim() == "TEST"; }
            catch { return false; }
        }

        // ---- called by the SDK reader thread ----
        public static void OnConnected()
        {
            connectedAt = DateTime.Now; carLogged = false; exitPending = false;
            try
            {
                DateTime mark; bool hasMark = Mark(out mark);
                if (hasMark && MarkIsTest()) TestRuns.Begin();      // PL-1: this session is a test's, not Peter's (it does not count as an outing)
                DateTime simStart = DateTime.MinValue;
                Process[] sims = Process.GetProcessesByName("iRacingSim64DX11");
                if (sims.Length > 0) { try { simStart = sims[0].StartTime; } catch { } }
                // the sim program is often already warm (the UI preloads it), so these only count when it started after START
                bool fresh = simStart != DateTime.MinValue && (hasMark ? simStart > mark : (DateTime.Now - simStart).TotalMinutes < 10);
                if (fresh && hasMark) Add("start_to_sim", (simStart - mark).TotalSeconds, "");
                if (fresh) Add("sim_to_session", (connectedAt - simStart).TotalSeconds, "");
                if (hasMark) Add("start_to_session", (connectedAt - mark).TotalSeconds, "");
            }
            catch (Exception ex) { Log.W("timings: " + ex.Message); }
        }

        public static void OnFrame(Frame f)
        {
            if (carLogged || f.Num("IsOnTrack") == 0) return;
            carLogged = true;
            if (connectedAt != DateTime.MinValue) Add("session_to_car", (DateTime.Now - connectedAt).TotalSeconds, "");
            DateTime mark;
            if (Mark(out mark)) { Add("start_to_car", (DateTime.Now - mark).TotalSeconds, ""); try { File.Delete(markFile); } catch { } }
        }

        public static void OnDisconnected()
        {
            disconnectedAt = DateTime.Now; carLogged = true; exitPending = true;
            TestRuns.End();
            try { Process[] s = Process.GetProcessesByName("iRacingSim64DX11"); exiting = s.Length > 0 ? s[0] : null; } catch { exiting = null; }
            try { if (markFile != null && File.Exists(markFile)) File.Delete(markFile); } catch { }   // a START that never got into the car
        }

        // guard tick: boot events and the sim's exit time
        public static void Tick()
        {
            if (file == null) return;
            if (!bootUiDone)
            {
                // the window titled "iRacing", not the process's own "main window" guess (a tiny untitled strip can take that over: rigwin.cs)
                try { if (RigWin.IracingUiReady()) { bootUiDone = true; Add("boot_ui", Showcase.UptimeSec, ""); } } catch { }
                if (Showcase.UptimeSec > 1200) bootUiDone = true;
            }
            if (exitPending)
            {
                try
                {
                    if (exiting == null || exiting.HasExited)
                    {
                        exitPending = false;
                        if (exiting != null) { double s = (exiting.ExitTime - disconnectedAt).TotalSeconds; if (s >= 0 && s < 120) Add("sim_exit", s, ""); }
                    }
                    else if ((DateTime.Now - disconnectedAt).TotalSeconds > 120) exitPending = false;   // the sim stays loaded between sessions
                }
                catch { exitPending = false; }
            }
        }

        // a wait as a clock (W31-B: 1:13): rounded to whole seconds FIRST so 119.6 is 2:00, never 1:60
        static string Fmt(double s) { return TimeFmt.Clock(Math.Round(s)); }

        // newest value of each event (read again only when the file changes: the screens ask every 1.5 s)
        static string latestKey; static Dictionary<string, KeyValuePair<string, double>> latestCache = new Dictionary<string, KeyValuePair<string, double>>();
        static Dictionary<string, KeyValuePair<string, double>> Latest()
        {
            lock (gate)
            {
                try
                {
                    if (file == null || !File.Exists(file)) { latestKey = null; return new Dictionary<string, KeyValuePair<string, double>>(); }
                    FileInfo fi = new FileInfo(file);
                    string key = fi.LastWriteTimeUtc.Ticks + ":" + fi.Length;
                    if (key == latestKey) return latestCache;
                    Dictionary<string, KeyValuePair<string, double>> d = new Dictionary<string, KeyValuePair<string, double>>();
                    foreach (string l in File.ReadAllLines(file))
                    {
                        string[] f = l.Split('\t'); double s;
                        if (f.Length >= 3 && f[1] != "test" && double.TryParse(f[2], NumberStyles.Float, CultureInfo.InvariantCulture, out s)) d[f[1]] = new KeyValuePair<string, double>(f[0], s);
                    }
                    latestKey = key; latestCache = d;
                    return d;
                }
                catch { return new Dictionary<string, KeyValuePair<string, double>>(); }
            }
        }

        // one line of labels for RIG and Rig Doctor (W31-B): LOADED 0:51 \u00B7 IN CAR 0:55 \u00B7 SIM CLOSES 0:08 \u00B7 IRACING READY \u00B7 1:13 AFTER LOGON
        public static string Summary()
        {
            Dictionary<string, KeyValuePair<string, double>> d = Latest();
            KeyValuePair<string, double> v;
            List<string> parts = new List<string>();
            if (d.TryGetValue("start_to_session", out v)) parts.Add("LOADED " + Fmt(v.Value));
            if (d.TryGetValue("start_to_car", out v)) parts.Add("IN CAR " + Fmt(v.Value));
            else if (d.TryGetValue("session_to_car", out v)) parts.Add("IN CAR " + Fmt(v.Value) + " AFTER LOAD");
            if (d.TryGetValue("sim_exit", out v)) parts.Add("SIM CLOSES " + Fmt(v.Value));
            if (d.TryGetValue("boot_ui", out v)) parts.Add("IRACING READY \u00B7 " + Fmt(v.Value) + " AFTER LOGON");
            return parts.Count > 0 ? string.Join(" \u00B7 ", parts.ToArray()) : "NO START TIMED";
        }

        public static string Json()
        {
            Dictionary<string, KeyValuePair<string, double>> d = Latest();
            List<string> o = new List<string>();
            foreach (KeyValuePair<string, KeyValuePair<string, double>> kv in d)
                o.Add(Json_.S(kv.Key) + ":{\"when\":" + Json_.S(kv.Value.Key) + ",\"secs\":" + kv.Value.Value.ToString("0.0", CultureInfo.InvariantCulture) + "}");
            return "{\"latest\":{" + string.Join(",", o.ToArray()) + "},\"text\":" + Json_.S(Summary()) + "}";
        }
    }
}
