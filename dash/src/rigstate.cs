// RigState (W0-2): the ONE answer to "is Peter busy?". Before this there were seven different tests (IsDriving, CarMoving, RealBusy,
// official's Busy, realworld's BusyWhy by reflection, Sdk.Latest.Connected, inline process lookups) and several actions that click,
// launch or delete used the wrong one (IsOnTrack is false in the garage with a session connected).
//   SimRunning   the sim program exists (checked every 2 s on a small background thread, never on the SDK or UI thread)
//   SessionOn    the SDK is connected and the sim program exists or its frames are still arriving (or the test hook's pretend session)
//   Driving      SessionOn and IsOnTrack (fed from every SDK frame)
//   StartPressed a START key was pressed in the last 10 minutes (dash\start-mark.txt; "TEST" marks do not count)
//   Busy         SessionOn || SimRunning || StartPressed (the same rule as tests\guard.ps1 Get-RigBusy), BusyWhy says why in one sentence
//   Official     W47-B: SessionOn and the session YAML says WeekendInfo Official: 1 (fed by the SDK reader once per session version)
//   SimLoading   W47-B: no SDK session yet but the sim is on its way (its program runs, or the watcher reads starting / loading)
//   RaceSoon     W55: from 60 min before to 45 min after a race of HIS series (Official's next, the same one HOME counts down to)
//   HoldWhy      W55: why nothing should fire by itself now (SimLoading, the START mark, RaceSoon), null = nothing holds
// Gate (below) holds the rules every route and command asks: the session guards, the X-Paddock header rule and the phone's lists.
// This file depends on nothing in irdash but Log, so tests\rigstate-test.ps1 and tests\session-guards-test.ps1 compile it alone.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;

namespace IRDash
{
    static class RigState
    {
        public const string SimProcess = "iRacingSim64DX11";
        // W47-B: labels, not sentences (they go to the top screen as they are)
        public const string NotInSession = "NOT DURING A SESSION", Loading = "IRACING LOADING", NotOfficial = "NOT IN AN OFFICIAL RACE";

        static readonly object gate = new object();
        static volatile bool connected, onTrack, pretend, sim, start, replay;
        static DateTime connectedSince = DateTime.MinValue, drivingSince = DateTime.MinValue, simSince = DateTime.MinValue, startSince = DateTime.MinValue, lastConnectAt = DateTime.MinValue, markAt = DateTime.MinValue;   // W56: the last time a session connected; when the START mark was written
        static DateTime lastProbe = DateTime.MinValue;
        static long lastFrameTicks;      // the last connected frame: frames still arriving means the sim is there, whatever its program is called
        static Thread prober;

        // test seams: a pretend sim process and clock (tests only; null = the real ones)
        public static Func<bool> SimProbe;
        public static Func<DateTime> Clock;
        // W47-B: the watcher's sim state (Watch.SimState: off, starting, loading, stuck, live), set by irdash at start; null = not known
        public static Func<string> WatchSimState;
        public static string MarkFile = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "start-mark.txt");

        static DateTime Now { get { return Clock != null ? Clock() : DateTime.UtcNow; } }

        // ---- inputs ----
        // every SDK frame (Sdk.Publish): cheap, no scans, no files. isReplay: the frame's IsReplayPlaying (W35-B, the phone's REPLAY tab)
        public static void Feed(bool isConnected, bool isOnTrack, bool isPretend, bool isReplay = false)
        {
            replay = isConnected && isReplay;
            if (isConnected) lastFrameTicks = Now.Ticks;
            bool track = isConnected && isOnTrack;
            if (isConnected != connected || track != onTrack)
            {
                lock (gate)
                {
                    DateTime now = Now;
                    if (isConnected != connected) { connectedSince = now; if (isConnected) lastConnectAt = now; }
                    if (track != onTrack) drivingSince = now;
                    connected = isConnected; onTrack = track;
                }
            }
            pretend = isPretend;
        }

        // the sim process and the START mark, every 2 s on its own thread (a process scan must never delay a frame or the delta bar)
        public static void Start()
        {
            if (prober != null) return;
            Probe();
            prober = new Thread(delegate ()
            {
                while (true)
                {
                    Thread.Sleep(2000);
                    try { Probe(); } catch (Exception ex) { Log.W("rig state: " + ex.Message); }
                    try { RefreshRace(false); } catch (Exception ex) { Log.W("rig state: race look: " + ex.Message); }
                }
            });
            prober.IsBackground = true; prober.Priority = ThreadPriority.BelowNormal; prober.Name = "RigState"; prober.Start();
        }

        // W18-A: the gallery's kept-buffer reader (proc.cs SimWatch): the kernel's process list read into one kept buffer and the names
        // compared in place, about 1 ms. The .NET process scan it replaces cost about 10 ms every 2 s (490 programs, an object each).
        // W21-A: a pass of the kernel's list younger than SimReuseMs answers (the gallery's, the rig apps'): the sim cannot start AND be
        // in a session inside a second, and the START mark (read on every look) covers a press at once.
        public const int SimReuseMs = 900;
        static readonly string[] simNames = { SimProcess };
        public static int SimLooks;                          // how many times the sim was looked for (the tests count them)
        static bool SimAlive()
        {
            SimLooks++;
            if (SimProbe != null) return SimProbe();
            try { return SimWatch.AnyRunning(simNames, SimReuseMs); } catch { return false; }
        }

        // W18-A: the probe's time (Stopwatch ticks), taken once a minute by the cost line (a field: rigstate.cs compiles on its own in tests)
        public static long ProbeTicks;

        static bool MarkFresh()
        {
            try
            {
                string mark = MarkFile;
                if (string.IsNullOrEmpty(mark) || !File.Exists(mark)) return false;
                string[] p = File.ReadAllText(mark).Split('\t'); long t;
                bool fresh = p.Length > 1 && p[1].Trim() != "TEST" && long.TryParse(p[0], NumberStyles.Integer, CultureInfo.InvariantCulture, out t) &&
                       (Now - new DateTime(t, DateTimeKind.Utc)).TotalMinutes < 10;
                if (fresh) markAt = new DateTime(long.Parse(p[0], CultureInfo.InvariantCulture), DateTimeKind.Utc);     // W56: when the press was written
                return fresh;
            }
            catch { return false; }
        }

        // public for the tests; the prober calls it every 2 s
        static readonly object probeGate = new object();
        public static void Probe()
        {
            lock (probeGate)
            {
                long t0 = Stopwatch.GetTimestamp();
                bool s = SimAlive(), m = MarkFresh();
                Interlocked.Add(ref ProbeTicks, Stopwatch.GetTimestamp() - t0);
                lock (gate)
                {
                    DateTime now = Now;
                    if (s != sim) simSince = now;
                    if (m != start) startSince = now;
                    sim = s; start = m; lastProbe = now; lastSimLook = now;
                }
            }
        }

        // the START mark alone (a small file: about 0.02 ms when there is none)
        static void ProbeMark()
        {
            lock (probeGate)
            {
                long t0 = Stopwatch.GetTimestamp();
                bool m = MarkFresh();
                Interlocked.Add(ref ProbeTicks, Stopwatch.GetTimestamp() - t0);
                lock (gate)
                {
                    DateTime now = Now;
                    if (m != start) startSince = now;
                    start = m; lastProbe = now;
                }
            }
        }

        // a "free" answer is fresh when it is asked: when the cache says no, look again now (at most 4 times a second, and only while
        // that part is free, so never a scan per call in a race). A "busy" answer may be 2 s old: the safe side.
        // W21-A: the START mark is read on each of those looks (a press shows within 250 ms), the sim at most once a second (FreeSimMs):
        // the free answers were asked about 4 times a second, so the sim look ran 270 times a minute (0.5 s of CPU, STATUS 23:05).
        public const int FreeSimMs = 1000;
        static DateTime lastSimLook = DateTime.MinValue;
        static void FreshIfFree()
        {
            DateTime now = Now;
            if ((now - lastProbe).TotalMilliseconds < 250) return;
            try { if ((now - lastSimLook).TotalMilliseconds >= FreeSimMs) Probe(); else ProbeMark(); } catch { }
        }

        // ---- answers ----
        public static bool SimRunning { get { if (!sim) FreshIfFree(); return sim; } }
        // Connected AND (frames are still arriving OR the sim program exists). A sim that died leaves the SDK memory saying
        // "connected" with no new frames: that is not a session. A renamed sim program (a future DX12 build) with frames flowing still is.
        public static bool SessionOn { get { if (!connected) return false; if (pretend || (Now.Ticks - lastFrameTicks) < 2 * TimeSpan.TicksPerSecond) return true; if (!sim) FreshIfFree(); return sim; } }
        public static bool Driving { get { return onTrack && SessionOn; } }
        public static bool Replaying { get { return replay && SessionOn; } }      // a replay he started (IsReplayPlaying), even of an on-track moment
        public static bool StartPressed { get { if (!start) FreshIfFree(); return start; } }
        public static bool Busy { get { return SessionOn || SimRunning || StartPressed; } }

        // W47-B: the sim between its program starting and the SDK connecting (findings-pass-38: mdstart and AI LEVEL START passed there and
        // would click over a loading sim). The same source VoiceCore.SessionOn reads: the watcher's starting / loading, or the sim program.
        // Not Busy: that holds the 10-minute START mark, which must not block the deck after a press that came to nothing.
        public static bool SimLoading
        {
            get
            {
                if (SessionOn) return false;
                string w = null; Func<string> f = WatchSimState; if (f != null) { try { w = f(); } catch { } }
                return w == "starting" || w == "loading" || w == "stuck" || SimRunning;
            }
        }

        // W47-B: WeekendInfo Official: 1 in the session YAML (Sdk.ParseSession feeds it once per session version; false with no session)
        static volatile bool official;
        public static void FeedOfficial(bool isOfficial)
        {
            if (isOfficial != official) Log.W("rig state: " + (isOfficial ? "an official session (WeekendInfo Official: 1): friends mode and its wheel hold are off" : "the official session is over"));
            official = isOfficial;
        }
        public static bool Official { get { return official && SessionOn; } }

        // ---- W55 (findings-pass-44): the hour around an official race of his. Before it nothing knew a race was near: a deploy, an app
        // fix or a 720 MB upload could land while the sim joined the server. NextRaceUtc is Official's next race of HIS series (the one
        // HOME counts down to; MinValue = none of his). It is asked by the prober every 30 s, never during a session (the window
        // only matters around one); the start that has passed is remembered, so "N min ago" holds after the schedule moves on.
        public static Func<DateTime> NextRaceUtc;
        public const int RaceBeforeMin = 60, RaceAfterMin = 45, RaceLookSec = 30;
        static DateTime raceNext = DateTime.MinValue, racePrev = DateTime.MinValue, raceLooked = DateTime.MinValue;
        public static void RefreshRace(bool force)
        {
            DateTime now = Now;
            if (!force && ((now - raceLooked).TotalSeconds < RaceLookSec || SessionOn)) return;
            raceLooked = now;
            DateTime n = DateTime.MinValue; Func<DateTime> f = NextRaceUtc;
            if (f != null) { try { n = f(); } catch { n = DateTime.MinValue; } }
            lock (gate)
            {
                if (raceNext != DateTime.MinValue && raceNext <= now && raceNext > racePrev) racePrev = raceNext;
                if (n != DateTime.MinValue && n <= now && n > racePrev) racePrev = n;
                raceNext = n > now ? n : DateTime.MinValue;
            }
        }
        // tests: forget the remembered start
        public static void ForgetRace() { lock (gate) { raceNext = DateTime.MinValue; racePrev = DateTime.MinValue; raceLooked = DateTime.MinValue; } }
        // pure: the reason, or null outside the window. "official race in 12 min" / "official race 20 min ago"
        public static string RaceWindow(DateTime now, DateTime next, DateTime prev)
        {
            if (next != DateTime.MinValue && next > now)
            {
                double m = (next - now).TotalMinutes;
                if (m <= RaceBeforeMin) return "official race in " + Math.Max(1, (int)Math.Ceiling(m)) + " min";
            }
            if (prev != DateTime.MinValue && prev <= now)
            {
                double m = (now - prev).TotalMinutes;
                if (m <= RaceAfterMin) return "official race " + (int)Math.Floor(m) + " min ago";
            }
            return null;
        }
        public static string RaceSoonWhy { get { DateTime n, p, now = Now; lock (gate) { n = raceNext; p = racePrev; } if (n != DateTime.MinValue && n <= now) { if (n > p) p = n; n = DateTime.MinValue; } return RaceWindow(now, n, p); } }   // W56: a start at or before now is the previous race: RefreshRace does not run in a session
        public static bool RaceSoon { get { return RaceSoonWhy != null; } }
        // what holds the jobs and the Doctor's automatic fixes (a session holds them on its own)
        public static string HoldWhy
        {
            get
            {
                if (SimLoading) return "the sim is loading";
                if (StartPressed) return "a START key was pressed";
                return RaceSoonWhy;
            }
        }
        // the jobs' hold: the sim loading and the START mark only, never RaceSoon. On an ordinary evening he drives a Test Drive at 17:30
        // and expects REVIEW seconds after it ends; a hold until his race would leave READING LAPS on the screen for 45 minutes.
        public static string JobsHoldWhy
        {
            get
            {
                if (SimLoading) return "the sim is loading";
                // W56: the mark ends when a session has connected since the press (a 5-minute Test Drive's REVIEW runs seconds after it ends)
                if (StartPressed && !(lastConnectAt != DateTime.MinValue && lastConnectAt > markAt)) return "a START key was pressed";
                return null;
            }
        }

        // O1: the minute after the sim closes (the session ended or the sim program went) is not looked at by Rig Doctor: 2026-12-02 20:11:21,
        // one second after "iRacing disconnected", it read the closing sim's priority ("the process has exited") and raised a false alarm.
        public const int AfterSimQuietSec = 60;
        public static bool JustClosed
        {
            get
            {
                bool c, s; DateTime cs, ss; lock (gate) { c = connected; s = sim; cs = connectedSince; ss = simSince; }
                return ClosedWithin(Now, c, cs, s, ss, AfterSimQuietSec);
            }
        }
        // pure (tests\rigstate-test.ps1): a flag that went false less than `sec` ago. A since of MinValue = it never changed.
        public static bool ClosedWithin(DateTime now, bool connectedNow, DateTime connectedSince, bool simNow, DateTime simSince, int sec)
        {
            if (!connectedNow && connectedSince != DateTime.MinValue && (now - connectedSince).TotalSeconds < sec) return true;
            if (!simNow && simSince != DateTime.MinValue && (now - simSince).TotalSeconds < sec) return true;
            return false;
        }

        // one plain sentence, null = nothing is going on
        public static string BusyWhy
        {
            get
            {
                if (Driving) return "Peter is driving";
                if (SessionOn) return "a session is on";
                if (SimRunning) return "the sim is running";
                if (StartPressed) return "a START key was pressed in the last 10 minutes";
                return null;
            }
        }

        // Sdk.RealBusy (the test hook's gate): a REAL session only. The pretend session is the test hook's own, so it must not close the hook.
        public static string RealBusyWhy()
        {
            if (connected && !pretend) return "iRacing is connected";
            if (SimRunning) return "the sim is running";
            if (StartPressed) return "a START key was pressed in the last 10 minutes";
            return null;
        }

        // GET /rig/state: read-only, any caller (tests\guard.ps1 and the deck can share the one rule later)
        public static string Json()
        {
            bool s = SimRunning, on = SessionOn, d = Driving, st = StartPressed;
            string why = BusyWhy, race = RaceSoonWhy;
            DateTime cs, ds, ss, ts; lock (gate) { cs = connectedSince; ds = drivingSince; ss = simSince; ts = startSince; }
            StringBuilder sb = new StringBuilder("{");
            sb.Append("\"simRunning\":").Append(B(s)).Append(",\"sessionOn\":").Append(B(on)).Append(",\"driving\":").Append(B(d))
              .Append(",\"startPressed\":").Append(B(st)).Append(",\"busy\":").Append(B(why != null))
              .Append(",\"busyWhy\":").Append(why == null ? "null" : "\"" + why + "\"")
              .Append(",\"pretend\":").Append(B(pretend && connected)).Append(",\"official\":").Append(B(Official))
              .Append(",\"raceSoon\":").Append(B(race != null)).Append(",\"raceSoonWhy\":").Append(race == null ? "null" : "\"" + race + "\"")
              .Append(",\"since\":{\"simRunning\":").Append(T(ss)).Append(",\"sessionOn\":").Append(T(cs)).Append(",\"driving\":").Append(T(ds)).Append(",\"startPressed\":").Append(T(ts)).Append("}}");
            return sb.ToString();
        }
        static string B(bool b) { return b ? "true" : "false"; }
        static string T(DateTime t) { return t == DateTime.MinValue ? "null" : "\"" + t.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture) + "\""; }

        // ---- refusals: one plain sentence back, one log line a minute at most per action ----
        static readonly Dictionary<string, DateTime> lastSaid = new Dictionary<string, DateTime>();
        public static void LogOnce(string key, string line) { LogEvery(key, 60, line); }
        public static void LogEvery(string key, int seconds, string line)
        {
            lock (lastSaid)
            {
                DateTime t; DateTime now = Now;
                if (lastSaid.TryGetValue(key, out t) && (now - t).TotalSeconds < seconds) return;
                lastSaid[key] = now;
            }
            Log.W(line);
        }
        public static string Refuse(string what)
        {
            LogOnce("refuse " + what, "refused " + what + ": " + (BusyWhy ?? "a session is on"));
            return NotInSession;
        }
        // W47-B: the sim is loading (no SDK yet): the same refusal with its own label
        public static string RefuseLoading(string what)
        {
            LogOnce("refuse " + what, "refused " + what + ": the sim is loading (no session yet)");
            return Loading;
        }
    }

    // The rules every route and command asks (one place, unit-tested). Only DeckSecret (below) reads a file.
    static class Gate
    {
        // ---- session guards: these click in iRacing, launch, restart or change files, so never while a session is on ----
        static readonly HashSet<string> GuardedDo = new HashSet<string> {
            "mdfindcar", "mdfindtrack", "mdfindlayout", "mdstart", "mddrive", "rwlaunch", // MY DRIVE & RealWeekend: iRacing UI automation (irdeck mydrive)
            "ovapply", "ovedit",                                         // OVERLAYS: restarts irdashies / sends its hotkey and moves focus
            "racedelete", "vkdelete",                                    // the Vault and the recorder: deletes of GB files
            "racetrash", "raceundo", "raceempty", "racefree", "ytsignin", "raceshare", // W1-1 RACES library: moves and deletes of GB files; W1-2: SIGN IN opens a browser
            "raceexport", "racewatch", "db-cosworth", "addoninstall", "racetalk" };      // RACES / DEBRIEF: open Explorer, a browser, the video player or Pi Toolbox on his screens; W1-6 TALK OVER IT (its STOP is not guarded)
        // recsave and /api/rec/save are not here on purpose: SAVE of the session being recorded only writes a small note and must work
        // mid-session (recorder-test 13). Recorder.Save itself refuses the big move of a FINISHED session while one is on ("SESSION").

        // null = go ahead; else the command is one that must wait for the session to end
        public static bool IsGuardedDo(string c, string a)
        {
            if (c == null) return false;
            if (c == "ailevel") return (a ?? "").Trim().ToLowerInvariant() == "start";      // AI LEVEL's START runs irdeck airace (UI automation)
            if (c == "airace") return (a ?? "").Trim().ToLowerInvariant() == "again";       // W8-E: HOME's AGAIN runs irdeck airace again (the same)
            return GuardedDo.Contains(c);
        }
        public static bool IsGuardedRoute(string path, IDictionary<string, string> q)
        {
            switch (path)
            {
                case "/api/rec/backfill": case "/api/rec/delete":
                case "/vault/delete":
                case "/vault/open": case "/share/open":                  // open Explorer / Pi Toolbox / the folder on his screens
                case "/analysis/pro/save": case "/analysis/pro/delete":
                case "/official/import":                                 // W53: a loading sim refuses it too (it keeps its own 409 NOT WHILE DRIVING)
                    return true;
                case "/vault/edit":
                    { string v; return q != null && q.TryGetValue("star", out v) && v == "1"; }   // a star copies the 78 MB telemetry file
            }
            return false;
        }
        // the label to answer with (409), or null to go ahead. W47-B: a sim that is loading (its program runs, no SDK yet) counts as a session
        public static string GuardDo(string c, string a) { return IsGuardedDo(c, a) ? Guard(c + (c == "ailevel" ? " start" : c == "airace" ? " again" : "")) : null; }
        // W53: /official/import keeps its own 409 NOT WHILE DRIVING for a running session; the gate only adds IRACING LOADING
        public static string GuardRoute(string path, IDictionary<string, string> q)
        {
            if (path == "/official/import" && RigState.SessionOn) return null;
            return IsGuardedRoute(path, q) ? Guard(path) : null;
        }
        static string Guard(string what) { return RigState.SessionOn ? RigState.Refuse(what) : RigState.SimLoading ? RigState.RefuseLoading(what) : null; }

        // ---- the X-Paddock header rule: a web page's blind fetch('http://localhost:8199/api/do?c=...') must not work ----
        static readonly HashSet<string> ReadOnlyApi = new HashSet<string> {
            "/api/tow-wait", "/api/kids", "/api/rec/races", "/api/rec/sessions", "/api/rec/for", "/api/rec/session-video",
            "/api/library", "/api/library/thumb",       // W1-1: the RACES library list and its thumbnails
            "/api/library/video", "/api/talk/state", "/api/addon",
            "/api/review", "/api/review/traces", "/api/review/corners", "/api/review/progress",    // W4-1: the review engine only reads
            "/api/room", "/api/engineer", "/api/engineer/ask", "/api/engineer/context", "/api/coaching", "/api/haptics", "/api/audit", "/api/protests", "/api/protest/clip", "/api/shorts", "/api/theme",
            "/api/ha/flags", "/api/livery/catalog", "/api/liveries/catalog", "/api/livery/tp", "/api/liveries", "/api/g61", "/api/g61/ref",
            "/api/weekend", "/api/rosters", "/api/director", "/api/galfetch",
            "/api/setups", "/api/setups/diff", "/api/hud", "/api/hud/video", "/api/showroom", "/api/showroom/photo", "/api/preflight", "/api/topscreen",
            "/api/youtube", "/api/youtube/preflight", "/api/youtube/frame", "/api/youtube/video" };
        public static bool ChangesState(string method, string path)
        {
            if (path == null) return false;
            if (method == "POST") return true;
            if (path.StartsWith("/api/", StringComparison.Ordinal)) return !ReadOnlyApi.Contains(path);
            switch (path)
            {
                case "/vault/edit": case "/vault/delete": case "/vault/open": case "/vault/scan":
                case "/analysis/pro/save": case "/analysis/pro/delete":
                case "/share/make": case "/share/open": case "/share/jump":
                case "/phone/revoke": case "/perf/scan":
                case "/official/import":                                  // W49: replaces the season schedule
                    return true;
            }
            return path.StartsWith("/vault/test/", StringComparison.Ordinal) || path.StartsWith("/perf/test/", StringComparison.Ordinal) || path.StartsWith("/share/test/", StringComparison.Ordinal);
        }

        static string H(IDictionary<string, string> hdr, string k) { string v; return hdr != null && hdr.TryGetValue(k, out v) ? (v ?? "") : ""; }

        // An opaque origin ("null"): the Stream Deck add-on (a local file page), but ALSO any web page that puts itself in a sandboxed or
        // data: iframe or goes through a cross-origin redirect. So "null" alone proves nothing: it needs the add-on's secret (DeckSecret).
        public static bool Opaque(string origin) { return origin == "null" || origin.StartsWith("file:", StringComparison.OrdinalIgnoreCase); }

        // origins that are Paddock's own: the top screen (same server). Never "null" (see Opaque).
        public static bool OwnOrigin(string origin, string host, int port)
        {
            if (origin == "http://localhost:" + port || origin == "http://127.0.0.1:" + port) return true;
            return host.Length > 0 && origin == "http://" + host;
        }

        // null = allowed; else why not (the request is answered 403)
        // local: the caller is this PC (and did not ask to be treated as a phone)
        public static string HeaderRefusal(IDictionary<string, string> hdr, bool local, int port) { return HeaderRefusal(hdr, local, port, DeckSecret.Active()); }
        // secret: the add-on's secret in force (dash\deck-secret.txt); null = the add-on is not yet installed with one
        public static string HeaderRefusal(IDictionary<string, string> hdr, bool local, int port, string secret)
        {
            string x = H(hdr, "X-Paddock"), site = H(hdr, "Sec-Fetch-Site"), origin = H(hdr, "Origin"), host = H(hdr, "Host");
            // The add-on's own random secret proves the add-on, whatever origin its browser puts on the request. 2026-11-15: Stream Deck's
            // Qt WebEngine sent the deck's commands without the "null" origin the test's Chrome sends, and every deck press was refused.
            if (x.Length > 1 && x != "1" && (secret != null ? x == secret : DeckSecret.Offer(x)))
            {
                if (!Opaque(origin)) RigState.LogEvery("addon-origin", 3600, "http: the Stream Deck add-on's requests carry " + HeaderSummary(hdr));   // once an hour: what its browser sends
                return null;
            }
            if (Opaque(origin))
            {
                if (secret != null) return x == secret ? null : "an opaque origin needs the Stream Deck add-on's secret";
                // Transition: until Peter clicks Install for the add-on that carries its secret, the deck keeps working as today.
                // That add-on's first request proves it is installed: from then on the secret is required (DeckSecret.Offer).
                if (x.Length > 1 && DeckSecret.Offer(x)) return null;
                RigState.LogEvery("deck-secret", 3600, "http: deck add-on not yet installed with its secret: a page with an opaque origin is still let through (deck-intro\\install.ps1, then Peter clicks Install)");
                return null;
            }
            if (x == "1" || (secret != null && x == secret)) return null;   // a foreign origin cannot send a custom header: its preflight is refused
            if (H(hdr, "X-Paddock-Token").Length > 0) return null;          // the phone app (a custom header: a page cannot send it blind either)
            if (site == "same-origin") return null;                         // the top-screen pages (Chrome tells us; a page cannot fake it)
            if (origin.Length > 0 && OwnOrigin(origin, host, port)) return null;
            // A program on this PC (irdeck, the tests, PowerShell) sends none of a browser's marks. A web page always does: Chrome, Edge and
            // Firefox add Sec-Fetch-Site (and Origin on a cross-site fetch) to every request to localhost, and neither can be removed by the page.
            if (local && site.Length == 0 && origin.Length == 0 && H(hdr, "Referer").Length == 0) return null;
            if (site == "none") return null;                                // typed in the address bar by hand
            return "a state-changing request needs the X-Paddock: 1 header";
        }

        // what a refused request carried, for the log: never the secret itself, only whether the header was "1", the secret, something else or absent
        public static string HeaderSummary(IDictionary<string, string> hdr)
        {
            string x = H(hdr, "X-Paddock"), secret = DeckSecret.Active();
            string xp = x.Length == 0 ? "none" : x == "1" ? "1" : secret != null && x == secret ? "secret" : "other(" + x.Length + ")";
            string ua = H(hdr, "User-Agent"); if (ua.Length > 60) ua = ua.Substring(0, 60);
            return "origin=" + (H(hdr, "Origin").Length == 0 ? "-" : H(hdr, "Origin")) + " site=" + (site(hdr).Length == 0 ? "-" : site(hdr)) + " mode=" + (H(hdr, "Sec-Fetch-Mode").Length == 0 ? "-" : H(hdr, "Sec-Fetch-Mode")) +
                " referer=" + (H(hdr, "Referer").Length == 0 ? "-" : "yes") + " paddock=" + xp + " token=" + (H(hdr, "X-Paddock-Token").Length == 0 ? "-" : "yes") + " ua=\"" + ua + "\"";
        }
        static string site(IDictionary<string, string> hdr) { return H(hdr, "Sec-Fetch-Site"); }

        // CORS preflight for the X-Paddock header: only from Paddock's own pages. A public web page asking for a local address carries
        // Access-Control-Request-Private-Network (Chrome) and is refused whatever its origin says.
        public static bool PreflightOk(IDictionary<string, string> hdr, int port)
        {
            string origin = H(hdr, "Origin");
            // an opaque origin may ASK (the add-on must be able to send the header); its real request then needs the secret
            if (origin.Length == 0 || !(Opaque(origin) || OwnOrigin(origin, H(hdr, "Host"), port))) return false;
            if (H(hdr, "Access-Control-Request-Private-Network").Length > 0) return false;
            return true;
        }
        public static string PreflightHeaders(IDictionary<string, string> hdr)
        {
            return "Access-Control-Allow-Origin: " + H(hdr, "Origin") + "\r\nAccess-Control-Allow-Methods: GET, POST\r\nAccess-Control-Allow-Headers: X-Paddock, X-Paddock-Token\r\nAccess-Control-Max-Age: 600\r\nVary: Origin\r\n";
        }

        // ---- the phone: only its own routes from the LAN (an allow-list, not a deny-list) ----
        static readonly HashSet<string> PhoneRoutes = new HashSet<string> {
            "/api/do", "/api/rec/for", "/api/rec/save", "/rig/state",
            "/sound", "/mydrive", "/overlays", "/replay", "/sessions", "/debrief",
            "/vault", "/vault/list", "/vault/open", "/vault/recorder", "/vault/thumb", "/vault/video",
            "/analysis/career", "/analysis/race", "/analysis/session",
            "/share/make", "/share/status", "/share/video",
            "/api/review", "/api/review/traces", "/api/review/corners", "/api/review/progress",      // W4-1: REVIEW on the phone (read only)
            "/api/room", "/api/engineer", "/api/engineer/ask", "/api/coaching", "/api/haptics", "/api/audit", "/api/protests", "/api/shorts", "/api/theme", "/ac",
            "/app/design.css", "/app/lib/format.js" };    // F2: the phone uses the top screen's palette and its one formatter (Fmt); nothing else under /app
        // which network adapters the phone listener uses: the default-route one or any with a gateway, never a VPN or virtual one
        // (a full-tunnel VPN takes the default route; Hyper-V, WSL, VMware and the like have private addresses nobody's phone is on)
        static readonly string[] VirtualWords = { "vpn", "virtual", "hyper-v", "vethernet", "wsl", "vmware", "virtualbox", "tap-", "tap adapter", "tunnel", "wireguard", "openvpn", "nordlynx", "tailscale", "zerotier", "wintun", "loopback", "bluetooth" };
        public static bool PhoneAdapter(string name, string description, bool defaultRoute, bool hasGateway)
        {
            string s = ((name ?? "") + " " + (description ?? "")).ToLowerInvariant();
            foreach (string w in VirtualWords) if (s.Contains(w)) return false;
            return defaultRoute || hasGateway;
        }

        public static bool PhonePath(string path)
        {
            if (path == null) return false;
            if (path == "/phone" || path.StartsWith("/phone/", StringComparison.Ordinal)) return path != "/phone/qr";
            return PhoneRoutes.Contains(path);
        }

        // what a phone may still do while a session is on, taken from the phone page's own buttons (dash\www\phone\app.js KEYS that are
        // deck keys in keys\keys.map; tests\session-guards-test.ps1 checks the lists agree): the pit and chat groups and the in-car helpers of
        // the session group. Start, quit, restart, skip and the PC keys wait. F2 (2026-12-03): the phone has only the deck's keys now; its VOL and
        // SPOTTER keys send the SOUND commands (sndvol / sndmute, PhoneSessionCmds) like the deck's live keys, so no volume exe is on this list.
        public static readonly string[] PhoneSessionKeyList = {
            "get-out", "tow", "spot-save", "spot-back",                                                // in the car: get out, reset, save / back to spot
            "fuel-finish", "pit-tires", "pit-fr", "pit-clear",                                         // pit
            "say-thanks" };                                                                            // chat
        static readonly HashSet<string> PhoneSessionKeys = new HashSet<string>(PhoneSessionKeyList, StringComparer.OrdinalIgnoreCase);
        static readonly HashSet<string> PhoneSessionCmds = new HashSet<string> { "sndmute", "sndvol", "sndpreset", "deltaon", "deltaref", "room", "theme", "engineer", "haptics", "acpower", "actemp", "acmode", "acfan", "acpreset", "acauto", "acstart" };
        public static bool PhoneMayWhileSession(string c, string a) { return PhoneMayWhileSession(c, a, RigState.SessionOn, RigState.Driving, RigState.Replaying); }
        // W35-B: the REPLAY tab (rp*, SDK replay messages), said here, not left to replay.cs's own "driving". In a replay of an on-track
        // moment IsOnTrack can still read true, so the replay flag decides first. The deck keys' own guard is unchanged.
        //   session  replay flag  on track   rp* from the phone
        //   no       -            -          no  (replay.cs needs a session anyway)
        //   yes      on           any        yes (a replay he started: the view is his to drive)
        //   yes      off          yes        no  (live in the car: nothing moves the view he drives with)
        //   yes      off          no         yes (the garage, a tow)
        public static bool PhoneMayWhileSession(string c, string a, bool inSession, bool onTrack, bool replaying)
        {
            if (c == null) return false;
            if (c == "key") return PhoneSessionKeys.Contains((a ?? "").Trim());
            if (c.StartsWith("rp", StringComparison.Ordinal) || c == "tvdir") return inSession && (replaying || !onTrack);
            return PhoneSessionCmds.Contains(c);
        }
    }

    // The Stream Deck add-on's secret (W0-2 review). deck-intro\install.ps1 puts a random value into the installed plugin.html (its
    // PADDOCK_SECRET, sent as X-Paddock) and, while none is in force, into dash\deck-secret-new.txt. The first request that carries it
    // proves the new add-on is installed (Peter clicked Install): the value moves to dash\deck-secret.txt and from then on a page with an
    // opaque origin needs it. Waiting for that first request keeps today's add-on working until the click. Both files are gitignored (*.txt).
    static class DeckSecret
    {
        public static string Dir = AppDomain.CurrentDomain.BaseDirectory;
        static readonly object gate = new object();
        static string cached; static DateTime readAt = DateTime.MinValue;
        static string ActiveFile { get { return Path.Combine(Dir, "deck-secret.txt"); } }
        static string NewFile { get { return Path.Combine(Dir, "deck-secret-new.txt"); } }
        static string Read(string f) { try { if (!File.Exists(f)) return null; string v = File.ReadAllText(f).Trim(); return v.Length >= 16 ? v : null; } catch { return null; } }

        // the secret in force (null = none yet); the file is read again at most every 10 s
        public static string Active()
        {
            lock (gate)
            {
                if ((DateTime.UtcNow - readAt).TotalSeconds >= 10) { cached = Read(ActiveFile); readAt = DateTime.UtcNow; }
                return cached;
            }
        }
        public static void Forget() { lock (gate) readAt = DateTime.MinValue; }      // tests: read the files again now

        // a request carried this value: if it is the newly installed add-on's, it is in force from now on
        public static bool Offer(string value)
        {
            lock (gate)
            {
                string pending = Read(NewFile);
                if (pending == null || value != pending) return false;
                try { File.WriteAllText(ActiveFile, pending); try { File.Delete(NewFile); } catch { } }
                catch (Exception ex) { Log.W("http: could not store the deck add-on's secret: " + ex.Message); return false; }
                cached = pending; readAt = DateTime.UtcNow;
            }
            Log.W("http: the Stream Deck add-on is installed with its secret - a page with an opaque origin now needs it");
            return true;
        }
    }
}
