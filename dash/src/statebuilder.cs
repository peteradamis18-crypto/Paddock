// StateBuilder (W0-5): ONE answer to "what does the top screen need to know?". Before this the page asked 14 routes on their own
// timers (about 16 requests a second sitting idle, 11 while Peter drives) and the deck add-on 6 routes every 2 s, each a new
// connection and a new thread. Now:
//   GET /state          one JSON object: every part below plus "seq" (rises when any part changed) and "now" (irdash's clock, unix ms)
//   /stream?state=1     the same parts pushed as "event: state" whenever seq rises (at most 4 times a second, only the parts that
//                       changed), so a page with the stream open never asks
//   GET /deck/summary   what every opener key on the deck paints, from the same parts (deck-only parts are made only when asked)
// Each part is one module's existing JSON, made on this one background thread at its own pace (faster when a module says Changed(),
// slower while Peter drives). A part only counts as changed when its words change (a seconds-ago counter does not).
// Also here: the www version (computed at start and when a file changes, never by walking the folder per request) and the
// session YAML parsed once into the few fields the pages use.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace IRDash
{
    // C1 (audit item 14): the ONE units source. Every page and every C# word that picks mph/km/h, °F/°C, gallons/litres or
    // miles/km asks this. iRacing's own DisplayUnits wins once the sim has said it (the last value it said is kept: it is
    // Peter's setting, not the session's); before that, irdash.ini units= (imperial | metric), default imperial (Peter).
    static class DisplayUnits
    {
        public static volatile string Ini = "imperial";
        public static string Current
        {
            get { string u = StateBuilder.LiveUnits; return u == "metric" || u == "imperial" ? u : Ini; }
        }
        public static bool Imperial { get { return Current != "metric"; } }
        // irdash.ini: anything but "metric" is imperial (the safe default for Peter)
        public static string Parse(string v) { return (v ?? "").Trim().ToLowerInvariant() == "metric" ? "metric" : "imperial"; }
    }

    static class StateBuilder
    {
        sealed class Part
        {
            public string Name; public Func<string> Make; public int IdleMs, DriveMs; public bool Deck;
            public string Json = "null", Cmp = null, Raw = null; public long Ver; public long At = -10000000; public volatile bool Dirty = true;
            // Raw (W18-A): the last made JSON as it came, so Stable() runs only when it changed; Makes and Stables count both (tests)
            public int Makes, Stables;
            public long Ticks;                   // W21-A: the time its makes took (Stopwatch ticks), for PartCost
            public Func<string> Key; public string KeyWas;      // W21-A: a deck part with a key is made again only when the key moved (or IdleMs passed)
        }

        static readonly object gate = new object();
        static readonly List<Part> parts = new List<Part>();
        static readonly Dictionary<string, Part> byName = new Dictionary<string, Part>();
        static readonly Stopwatch clock = Stopwatch.StartNew();
        static readonly AutoResetEvent wake = new AutoResetEvent(false);
        static long seq, lastBump = -10000000, hotUntil;
        static Thread worker;

        // test seams: what "driving" means here (null = RigState.Driving) and the cached sim answer
        public static Func<bool> DrivingProbe;
        static volatile bool simCached; static long simAt = -10000000;

        public static long UnixMs { get { return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds; } }
        static bool Driving() { try { return DrivingProbe != null ? DrivingProbe() : RigState.Driving; } catch { return false; } }

        // ---- the parts ----
        public static void Add(string name, int idleMs, int driveMs, Func<string> make) { AddPart(name, idleMs, driveMs, make, false); }
        public static void AddDeck(string name, int everyMs, Func<string> make) { AddPart(name, everyMs, everyMs, make, true); }
        // W21-A: a deck part that is made again only when key() moved (or everyMs passed, the backstop): the races list is about 20 ms a make
        public static void AddDeck(string name, int everyMs, Func<string> key, Func<string> make)
        {
            AddPart(name, everyMs, everyMs, make, true);
            lock (gate) { byName[name].Key = key; byName[name].KeyWas = null; }
        }
        // the races list's own stamp: it rises whenever the library may have changed (a session's files, a press, a share, a review built, the 2-minute backstop)
        public static string RacesStamp() { return Interlocked.Read(ref lRaces).ToString(CultureInfo.InvariantCulture) + "," + Interlocked.Read(ref lReview).ToString(CultureInfo.InvariantCulture); }
        static void AddPart(string name, int idleMs, int driveMs, Func<string> make, bool deck)
        {
            lock (gate)
            {
                Part p;
                if (!byName.TryGetValue(name, out p)) { p = new Part(); p.Name = name; parts.Add(p); byName[name] = p; }
                p.Make = make; p.IdleMs = idleMs; p.DriveMs = driveMs; p.Deck = deck; p.Dirty = true; p.Key = null; p.KeyWas = null;
            }
        }

        // a module changed something the screens show: look at that part now (not at its next turn)
        public static void Changed(string name)
        {
            Part p; lock (gate) byName.TryGetValue(name ?? "", out p);
            if (p != null) p.Dirty = true;
            wake.Set();
        }

        // a request that changes something came in (a deck press, a command): look at everything now, and keep looking twice a second
        // for 5 s, because the program the press started (irdeck) finishes a moment later. Not while he drives: one look only.
        public static void Poke(bool lists)
        {
            lock (gate) foreach (Part p in parts) if (!p.Deck) p.Dirty = true;
            if (!Driving()) hotUntil = clock.ElapsedMilliseconds + 5000;
            if (lists) BumpLists(true, true, true, true);
            wake.Set();
        }

        public static void Start()
        {
            lock (gate)
            {
                if (worker != null) return;
                worker = new Thread(Loop) { IsBackground = true, Priority = ThreadPriority.BelowNormal, Name = "state builder" };
                worker.Start();
            }
        }

        static void Loop()
        {
            while (true)
            {
                long t0 = Stopwatch.GetTimestamp();
                try { Tick(); } catch (Exception ex) { RigState.LogOnce("state tick", "state: " + ex.Message); }
                Interlocked.Add(ref TickTicks, Stopwatch.GetTimestamp() - t0);      // W18-A: the state builder in the cost line
                wake.WaitOne(250);
                // at most 4 changes a second: a Changed() right after a change waits for the rest of the 250 ms
                long gap = 250 - (clock.ElapsedMilliseconds - lastBump);
                if (gap > 0) Thread.Sleep((int)gap);
            }
        }

        // W18-A: the worker's time in Tick (Stopwatch ticks), taken once a minute by the cost line (gallery.cs CostGather)
        public static long TickTicks;
        // W18-A: how many times a part was made and how many of those ran Stable() (state-push-test: only when its JSON changed)
        public static string MakeCounts(string name) { Part p; lock (gate) byName.TryGetValue(name ?? "", out p); return p == null ? "" : p.Makes + "," + p.Stables; }
        // W21-A: a part's average make in microseconds (state-push-test prints the 250 ms parts': each must stay under 1 ms)
        public static double PartCostUs(string name)
        {
            Part p; lock (gate) byName.TryGetValue(name ?? "", out p);
            return p == null || p.Makes == 0 ? 0 : p.Ticks * 1000000.0 / Stopwatch.Frequency / p.Makes;
        }

        // public for the tests (state-push-test drives it without the thread)
        public static void Tick()
        {
            long now = clock.ElapsedMilliseconds;
            bool driving = Driving(), hot = now < hotUntil;
            if (now - simAt >= 2000) { simAt = now; bool was = simCached; try { simCached = RigState.SimRunning; } catch { } if (was && !simCached) { try { if (SessionEnded != null) SessionEnded(); } catch { } } }      // W4-1: the sim closed (he may have left the car long before): the review once more
            ListsTick(now);
            List<Part> todo = new List<Part>();
            lock (gate) foreach (Part p in parts) if (!p.Deck) todo.Add(p);
            List<Part> changed = new List<Part>();
            foreach (Part p in todo)
            {
                int every = driving ? p.DriveMs : p.IdleMs;
                if (hot && every > 500) every = 500;
                if (!p.Dirty && now - p.At < every) continue;
                p.Dirty = false; p.At = now;
                Make(p, changed);
            }
            if (changed.Count > 0)
            {
                lock (gate)
                {
                    seq++;
                    foreach (Part p in changed) p.Ver = seq;
                    lastBump = clock.ElapsedMilliseconds;
                    Monitor.PulseAll(gate);
                }
            }
        }

        // make one part; true (and added to changed) when its words changed
        static bool Make(Part p, List<Part> changed)
        {
            string j;
            long t0 = Stopwatch.GetTimestamp();
            try { j = p.Make(); }
            catch (Exception ex) { RigState.LogOnce("state part " + p.Name, "state: " + p.Name + ": " + ex.Message); return false; }
            finally { p.Ticks += Stopwatch.GetTimestamp() - t0; }
            if (string.IsNullOrEmpty(j)) j = "null";
            p.Makes++;
            if (j == p.Raw) return false;          // W18-A: the same words as last time: no regex over them
            p.Stables++;
            string c = Stable(j);
            p.Raw = j;
            if (c == p.Cmp) return false;
            lock (gate) { p.Json = j; p.Cmp = c; }
            changed.Add(p);
            return true;
        }

        // numbers that only count seconds (how long ago a check ran) are not a change worth a push
        static readonly Regex Ages = new Regex("\"(?:age|ageMs|deckAge)\":-?[0-9.]+", RegexOptions.Compiled);
        public static string Stable(string j) { return Ages.Replace(j, "\"age\":0"); }

        // ---- answers ----
        public static long Seq { get { lock (gate) return seq; } }

        // blocks up to ms for seq to move past last; returns the current seq
        public static long Wait(long last, int ms)
        {
            lock (gate) { if (seq == last) Monitor.Wait(gate, ms); return seq; }
        }

        // the whole object (GET /state, and the first push on a stream)
        public static string Json()
        {
            lock (gate)
            {
                StringBuilder sb = new StringBuilder(8192);
                sb.Append("{\"seq\":").Append(seq).Append(",\"now\":").Append(UnixMs).Append(",\"full\":true");
                foreach (Part p in parts) if (!p.Deck) sb.Append(",\"").Append(p.Name).Append("\":").Append(p.Json);
                return sb.Append('}').ToString();
            }
        }

        // only the parts that changed after seq "since" (a stream's later pushes); null when nothing did
        public static string Since(long since, out long upTo)
        {
            lock (gate)
            {
                upTo = seq;
                if (seq <= since) return null;
                StringBuilder sb = new StringBuilder(1024);
                sb.Append("{\"seq\":").Append(seq).Append(",\"now\":").Append(UnixMs);
                foreach (Part p in parts) if (!p.Deck && p.Ver > since) sb.Append(",\"").Append(p.Name).Append("\":").Append(p.Json);
                return sb.Append('}').ToString();
            }
        }

        public static string PartJson(string name) { lock (gate) { Part p; return byName.TryGetValue(name, out p) ? p.Json : "null"; } }

        // S1/I5, the goodbye: before a planned exit (a deploy) the "bye" part says {"restarting":true}, so the top screen shows RESTARTING
        // at once instead of waiting for the stream to drop. It runs out after 60 s by itself (a deploy that never stopped this copy).
        // Goodbye waits up to ms for the push to be made, so the streams have it before the process goes.
        static long byeAt = -1;
        public static string ByeJson() { long b = Interlocked.Read(ref byeAt); return b >= 0 && clock.ElapsedMilliseconds - b < 60000 ? "{\"restarting\":true}" : "null"; }
        public static void Goodbye(int ms)
        {
            long before = Seq;
            Interlocked.Exchange(ref byeAt, clock.ElapsedMilliseconds);
            Changed("bye");
            Stopwatch w = Stopwatch.StartNew();
            while (w.ElapsedMilliseconds < ms && Seq == before) Wait(before, 100);
            Thread.Sleep(Math.Max(0, Math.Min(300, ms - (int)w.ElapsedMilliseconds)));      // the stream threads write it out
        }

        // GET /deck/summary: the deck's opener keys. showcase is the deck's own /showcase?who=deck answer (it marks the deck as seen).
        // Deck-only parts are made here, on the asking thread, when they are older than their own interval.
        // W21-A: the answer after "now" is kept and built again only when a part it reads or the showcase answer changed (it was built
        // on every ask, 38 KB every 5 s); seq and now are put in front fresh each time. A keyed deck part (races) is made again only when
        // its key moved. DeckBuilds counts the builds (state-push-test: at most one per change).
        static readonly object deckGate = new object();
        static string deckTail, deckTailKey; static long deckStamp;
        public static int DeckBuilds;
        public static string DeckJson(string showcase)
        {
            string show = string.IsNullOrEmpty(showcase) ? "null" : showcase;
            lock (deckGate)
            {
                long now = clock.ElapsedMilliseconds;
                List<Part> due = new List<Part>();
                lock (gate)
                {
                    if (!byName.ContainsKey("cockpit"))
                    {
                        Part cp = new Part();
                        cp.Name = "cockpit"; cp.Make = CockpitPart; cp.IdleMs = 1000; cp.DriveMs = 1000; cp.Deck = true; cp.Dirty = true;
                        parts.Add(cp); byName["cockpit"] = cp;
                    }
                    foreach (Part p in parts)
                    {
                        if (!p.Deck) continue;
                        bool old = now - p.At >= p.IdleMs;
                        if (p.Key != null && !p.Dirty && !old) { string k; try { k = p.Key(); } catch { k = null; } if (k == p.KeyWas) continue; }
                        else if (!p.Dirty && !old) continue;
                        due.Add(p);
                    }
                }
                List<Part> changed = new List<Part>();
                foreach (Part p in due)
                {
                    if (p.Key != null) { try { p.KeyWas = p.Key(); } catch { p.KeyWas = null; } }      // read before the make: a change during it is seen next time
                    p.Dirty = false; p.At = now; Make(p, changed);
                }
                lock (gate)
                {
                    if (changed.Count > 0) { long v = seq; foreach (Part p in changed) p.Ver = v; deckStamp++; }
                    // the key: the versions of the shared parts the summary reads, the deck parts' own stamp, and the showcase answer
                    StringBuilder key = new StringBuilder(64);
                    key.Append(deckStamp);
                    foreach (string[] n in DeckParts) { Part p; key.Append(',').Append(byName.TryGetValue(n[1], out p) ? p.Ver : -1); }
                    key.Append('|').Append(show);
                    string ks = key.ToString();
                    if (ks != deckTailKey || deckTail == null)
                    {
                        StringBuilder sb = new StringBuilder(40960);
                        sb.Append(",\"showcase\":").Append(show);
                        foreach (string[] n in DeckParts) { Part p; sb.Append(",\"").Append(n[0]).Append("\":").Append(byName.TryGetValue(n[1], out p) ? p.Json : "null"); }
                        deckTail = sb.Append('}').ToString(); deckTailKey = ks; DeckBuilds++;
                    }
                    return "{\"seq\":" + seq.ToString(CultureInfo.InvariantCulture) + ",\"now\":" + UnixMs.ToString(CultureInfo.InvariantCulture) + deckTail;
                }
            }
        }
        // the summary's name -> the part: the shared parts the deck reads, then its own (W4-8: the old ANALYSIS feed is gone;
        // the page's "workbench" part, the deck's last command for the page, is in /state, not here)
        static readonly string[][] DeckParts = { new[] { "overlays", "overlays" }, new[] { "guest", "guest" }, new[] { "mydrive", "mydrive" }, new[] { "doctor", "doctor" },
            new[] { "replay", "replay" }, new[] { "races", "races" }, new[] { "sound", "sound" }, new[] { "ac", "ac" }, new[] { "pit", "pit" }, new[] { "cockpit", "cockpit" } };

        // ---- the lists an open page shows (Sessions, Vault, My Races, Performance): a number that rises when the list may have changed ----
        static long lSessions, lVault, lRaces, lPerf, lReview, lastBackstop;
        public static Action SessionStarted;    // W5-2: a session just started (SessionOn rose): irdash sets QuietPC.SessionStarted
        public static Action SessionEnded;      // W4-1: the session just ended (irdash sets Review.QueueLast: the newest review builds itself)
        public static volatile string LiveUnits = "";    // W4-1: the units of Peter's iRacing (the live DisplayUnits): the review's words follow them
        public static void BumpReview() { Interlocked.Increment(ref lReview); Changed("lists"); }      // W4-1: a review (or its traces) is built
        static bool wasSession; static readonly List<long> followUps = new List<long>();
        public static Func<int> PerfVersion;    // PerfStore + PerfChanges versions (set by the server; null in tests)
        public static void BumpLists(bool sessions, bool vault, bool races, bool perf)
        {
            if (sessions) Interlocked.Increment(ref lSessions);
            if (vault) Interlocked.Increment(ref lVault);
            if (races) Interlocked.Increment(ref lRaces);
            if (perf) Interlocked.Increment(ref lPerf);
            Changed("lists");
        }
        // after a session the files arrive over a few minutes (telemetry, the Vault copy, the race video): look again at 5 s, 30 s, 2 and 5 min.
        // Every 2 minutes anyway, so a list never stays wrong for long (today's pages asked every 10-20 s).
        static void ListsTick(long now)
        {
            bool on = false; try { on = RigState.SessionOn; } catch { }
            if (!wasSession && on) { try { if (SessionStarted != null) SessionStarted(); } catch { } }
            if (wasSession && !on) { lock (followUps) { followUps.Clear(); foreach (int s in new[] { 5, 30, 120, 300 }) followUps.Add(now + s * 1000L); } try { if (SessionEnded != null) SessionEnded(); } catch { } }
            wasSession = on;
            bool due = false;
            lock (followUps) for (int i = followUps.Count - 1; i >= 0; i--) if (now >= followUps[i]) { followUps.RemoveAt(i); due = true; }
            if (now - lastBackstop >= 120000) { if (lastBackstop != 0) due = true; lastBackstop = now; }
            if (due) BumpLists(true, true, true, false);
        }
        public static string ListsJson()
        {
            int pv = 0; try { if (PerfVersion != null) pv = PerfVersion(); } catch { }
            return "{\"sessions\":" + Interlocked.Read(ref lSessions) + ",\"vault\":" + Interlocked.Read(ref lVault) + ",\"races\":" + Interlocked.Read(ref lRaces) + ",\"perf\":" + (Interlocked.Read(ref lPerf) + pv) + ",\"review\":" + Interlocked.Read(ref lReview) + "}";
        }

        public static string RigJson()
        {
            bool d = false, on = false, off = false; string race = null; try { d = RigState.Driving; on = RigState.SessionOn; off = RigState.Official; race = RigState.RaceSoonWhy; } catch { }
            if (DrivingProbe != null) d = Driving();
            // W47-B: official = WeekendInfo Official: 1 in the session he is in (false with no session)
            // W55: raceSoon = an official race of his is 60 min away to 45 min gone (raceSoonWhy says which, null outside)
            return "{\"driving\":" + (d ? "true" : "false") + ",\"sessionOn\":" + (on ? "true" : "false") + ",\"simRunning\":" + (simCached ? "true" : "false") + ",\"official\":" + (off ? "true" : "false") +
                   ",\"raceSoon\":" + (race != null ? "true" : "false") + ",\"raceSoonWhy\":" + (race == null ? "null" : Json_.S(race)) + ",\"online\":true}";
        }

        // ---- the www version: newest change to the dashboard files or the exe. The page reloads itself when it changes. ----
        static string wwwDir; static volatile string version = "0"; static FileSystemWatcher watcher; static Timer recount; static long lastWalk = -10000000;
        public static string Version
        {
            get
            {
                // no watcher (it could not start): walk at most every 15 s instead of on every request
                if (watcher == null && wwwDir != null && clock.ElapsedMilliseconds - lastWalk > 15000) Recount();
                return version;
            }
        }
        public static void WatchWww(string www)
        {
            wwwDir = www;
            recount = new Timer(delegate (object o) { Recount(); if (watcher == null) StartWatcher(); });
            Recount();
            StartWatcher();
        }
        static void StartWatcher()
        {
            FileSystemWatcher w = null;
            try
            {
                w = new FileSystemWatcher(wwwDir) { IncludeSubdirectories = true, NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.FileName | NotifyFilters.DirectoryName | NotifyFilters.Size };
                FileSystemEventHandler later = delegate (object s, FileSystemEventArgs e) { try { recount.Change(400, Timeout.Infinite); } catch { } };   // a save is several events: count once after they settle
                w.Changed += later; w.Created += later; w.Deleted += later;
                w.Renamed += delegate (object s, RenamedEventArgs e) { try { recount.Change(400, Timeout.Infinite); } catch { } };
                // a watcher that fails (buffer overflow, the folder gone for a moment) stops for good: drop it, so the 15 s walk takes over
                // at once, and try a new one with the next count (in 5 s)
                w.Error += delegate (object s, ErrorEventArgs e)
                {
                    FileSystemWatcher dead = watcher; watcher = null;
                    try { if (dead != null) dead.Dispose(); } catch { }
                    RigState.LogOnce("www watcher", "www watcher stopped: " + (e.GetException() != null ? e.GetException().Message : "?") + " (recounting, a new watcher in 5 s)");
                    try { recount.Change(5000, Timeout.Infinite); } catch { }
                };
                w.EnableRaisingEvents = true;
                watcher = w;
            }
            catch (Exception ex)
            {
                watcher = null; try { if (w != null) w.Dispose(); } catch { }
                RigState.LogOnce("www watcher", "www watcher: " + ex.Message + " (the version is recounted every 15 s instead)");
                try { recount.Change(15000, Timeout.Infinite); } catch { }
            }
        }
        // test seam: what happens when the watcher fails
        public static void WatcherFailedForTest() { FileSystemWatcher dead = watcher; watcher = null; try { if (dead != null) dead.Dispose(); } catch { } try { recount.Change(5000, Timeout.Infinite); } catch { } }
        public static bool Watching { get { return watcher != null; } }
        static readonly object walkGate = new object();
        static void Recount()
        {
            lock (walkGate)
            {
                lastWalk = clock.ElapsedMilliseconds;
                try
                {
                    // a hash over every file's name, size and time (and the exe's time): a file copied in with an OLDER time still
                    // changes it (the newest time alone did not, and ?v= scripts are kept by the browser for good)
                    ulong h = 14695981039346656037UL;
                    Action<string> mix = delegate (string t) { foreach (char ch in t) { h ^= ch; h *= 1099511628211UL; } h ^= 0xFF; h *= 1099511628211UL; };
                    try { mix(File.GetLastWriteTimeUtc(System.Reflection.Assembly.GetExecutingAssembly().Location).Ticks.ToString(CultureInfo.InvariantCulture)); } catch { }
                    if (wwwDir != null)
                    {
                        string[] files = Directory.GetFiles(wwwDir, "*", SearchOption.AllDirectories);
                        Array.Sort(files, StringComparer.OrdinalIgnoreCase);
                        foreach (string f in files)
                        {
                            if (f.EndsWith(".png", StringComparison.OrdinalIgnoreCase)) continue;
                            FileInfo fi = new FileInfo(f);
                            mix(f.Substring(wwwDir.Length).ToLowerInvariant()); mix(fi.Length.ToString(CultureInfo.InvariantCulture)); mix(fi.LastWriteTimeUtc.Ticks.ToString(CultureInfo.InvariantCulture));
                        }
                    }
                    string s = (h % 1000000000000000000UL).ToString(CultureInfo.InvariantCulture);
                    if (s != version) { version = s; Changed("version"); }
                }
                catch (Exception ex) { RigState.LogOnce("www version", "www version: " + ex.Message); }
            }
        }

        // ---- the session: iRacing's YAML parsed once here, only the fields the pages read, under the same names ----
        // ---- W2-1: the race screen's part (PLAN 4.2; the card's JSON is the contract docs/rework/cards/W2-1.md item 4) ----
        // Made on this thread's 4 Hz tick from the latest frame, the parsed session and the fuel tracker; "null" unless he drives (RigState.Driving:
        // a fresh frame with IsOnTrack), so the garage, spectating and an in-sim replay give null (and the part is looked at every 2 s then).
        // Standings order is not here: the page sorts the stream's CarIdxClassPosition and takes the names from the session part.
        // The lap number is "lapNum" and "lap" is the lap times object (the lead's call on the card's double "lap", 2026-11-14).
        static string R(double v, string fmt) { return double.IsNaN(v) || double.IsInfinity(v) ? "null" : v.ToString(fmt, CultureInfo.InvariantCulture); }
        static string Pos(double v) { return v >= 1 ? ((int)v).ToString(CultureInfo.InvariantCulture) : "null"; }
        // the cars in the world (a position, or somewhere on the lap), not every DriverInfo row (a car that left stays in the YAML);
        // per class for classOf. A frame without those channels counts every racing row.
        public static int InWorld(SdkSession s, Frame f, int classId)
        {
            if (!Sdk.Has(f, "CarIdxPosition") && !Sdk.Has(f, "CarIdxLapDistPct")) return s.Field(classId);
            int n = 0;
            for (int i = 0; i < s.Drivers.Length && i < 64; i++)
            {
                SdkDriver d = s.Drivers[i];
                if (d == null || d.IsPaceCar || d.IsSpectator || (classId >= 0 && d.ClassId != classId)) continue;
                if (Sdk.NumAt(f, "CarIdxPosition", i) > 0 || Sdk.NumAt(f, "CarIdxLapDistPct", i) >= 0) n++;
            }
            return n;
        }
        public static string RacePart() { return RacePart(Sdk.Latest, Sdk.Session, Driving()); }
        // W30-C part 1: the deck's pit part (racelive.cs DeckPit), a deck part (made only while /deck/summary is asked, at most every 1 s).
        // PitFrame: the tests' frame (null = the SDK reader's latest).
        public static Func<Frame> PitFrame;
        public static string PitPart() { Func<Frame> pf = PitFrame; return RaceLive.DeckPit(pf != null ? pf() : Sdk.Latest, Driving()); }

        // Wave 2: lightweight live cockpit summary for Stream Deck XL V2 (/deck/summary -> "cockpit").
        // Zero StringBuilder allocations while idle when roomScene / haptics / protests / recorder are unchanged.
        public static Func<Frame> CockpitFrame;
        static string cockpitIdleJson, cockpitIdleScene, cockpitIdleHaptics, cockpitIdleTheme;
        static int cockpitIdleProtests = -1;
        static double cockpitLastSimTime = double.NaN;
        static long cockpitSameSinceMs;

        static string ExtractJsonStr(string json, string field)
        {
            if (string.IsNullOrEmpty(json)) return "";
            string pat = "\"" + field + "\":\"";
            int idx = json.IndexOf(pat, StringComparison.Ordinal);
            if (idx < 0) return "";
            int start = idx + pat.Length;
            int end = json.IndexOf('"', start);
            return end > start ? json.Substring(start, end - start) : "";
        }

        static void ReadRecorderSlim(out bool recLive, out int recSec)
        {
            recLive = false; recSec = 0;
            string rj = PartJson("recorder");
            if (string.IsNullOrEmpty(rj) || rj == "null") return;
            recLive = rj.IndexOf("\"state\":\"recording\"", StringComparison.Ordinal) >= 0;
            int si = rj.IndexOf("\"secs\":", StringComparison.Ordinal);
            if (si >= 0)
            {
                int p = si + 7, v = 0;
                while (p < rj.Length && rj[p] >= '0' && rj[p] <= '9') { v = v * 10 + (rj[p] - '0'); p++; }
                recSec = v;
            }
        }

        public static string CockpitPart()
        {
            Func<Frame> cf = CockpitFrame;
            Frame f = cf != null ? cf() : Sdk.Latest;
            bool sess = f != null && f.Connected;
            int protests = 0;
            try { protests = Protest.ReadyCount; } catch { }
            string roomScene = "";
            try { roomScene = ExtractJsonStr(HomeAssistant.Json(), "scene"); } catch { }
            string haptics = "gt";
            try { string h = ExtractJsonStr(SensitSync.Json(), "class"); if (h.Length > 0) haptics = h; } catch { }
            string theme = "atelier";
            try { if (!string.IsNullOrEmpty(RigPage.Theme)) theme = RigPage.Theme; } catch { }
            bool recLive; int recSec;
            ReadRecorderSlim(out recLive, out recSec);

            if (!sess)
            {
                cockpitLastSimTime = double.NaN;
                cockpitSameSinceMs = 0;
                if (!recLive && cockpitIdleJson != null && protests == cockpitIdleProtests && roomScene == cockpitIdleScene && haptics == cockpitIdleHaptics && theme == cockpitIdleTheme)
                    return cockpitIdleJson;
                StringBuilder isb = new StringBuilder(340);
                isb.Append("{\"session\":false,\"onTrack\":false,\"official\":false,\"type\":\"\",\"state\":0,\"towSec\":0,\"paused\":false")
                   .Append(",\"lap\":0,\"lapsTotal\":null,\"remainSec\":null,\"inc\":0,\"incLimit\":0,\"protests\":").Append(protests.ToString(CultureInfo.InvariantCulture))
                   .Append(",\"trackTempF\":null,\"wet\":false,\"pitLossSec\":null,\"fuelL\":0.0,\"fuelLaps\":null,\"spareLaps\":null")
                   .Append(",\"pitFuelL\":0.0,\"pitFlags\":0,\"frLeft\":0,\"gapAhead\":null,\"gapBehind\":null")
                   .Append(",\"recLive\":").Append(recLive ? "true" : "false")
                   .Append(",\"recSec\":").Append(recSec.ToString(CultureInfo.InvariantCulture))
                   .Append(",\"roomScene\":").Append(IRDash.Json.Str(roomScene))
                   .Append(",\"haptics\":").Append(IRDash.Json.Str(haptics))
                   .Append(",\"theme\":").Append(IRDash.Json.Str(theme)).Append('}');
                string res = isb.ToString();
                if (!recLive) { cockpitIdleJson = res; cockpitIdleProtests = protests; cockpitIdleScene = roomScene; cockpitIdleHaptics = haptics; cockpitIdleTheme = theme; }
                return res;
            }

            SdkSession s = Sdk.Session;
            bool onTrack = Driving() || f.Num("IsOnTrack") != 0;
            bool official = s != null ? s.Official : false;
            int sessNum = (int)f.Num("SessionNum");
            SdkSessionRow row = s != null ? s.For(sessNum) : null;
            string type = row != null ? row.Type : (s != null ? s.Type : "");
            int state = (int)f.Num("SessionState");
            double towRaw = f.Num("PlayerCarTowTime");
            int towSec = towRaw > 0.05 ? (int)Math.Ceiling(towRaw) : 0;

            double simTime = f.Num("SessionTime");
            long nowMs = clock.ElapsedMilliseconds;
            bool isRep = f.Num("IsReplayPlaying") != 0;
            bool paused = isRep && f.Num("ReplayPlaySpeed") == 0;
            if (!isRep && onTrack && !official && simTime > 0)
            {
                if (!double.IsNaN(cockpitLastSimTime) && Math.Abs(simTime - cockpitLastSimTime) < 1e-6)
                {
                    if (cockpitSameSinceMs == 0) cockpitSameSinceMs = nowMs;
                    else if (nowMs - cockpitSameSinceMs >= 1000) paused = true;
                }
                else { cockpitLastSimTime = simTime; cockpitSameSinceMs = nowMs; }
            }
            else { cockpitLastSimTime = simTime; cockpitSameSinceMs = nowMs; }

            int lap = (int)f.Num("Lap");
            int lapsTotal = row != null ? row.Laps : (s != null ? s.Laps : 0);
            double remain = f.Num("SessionTimeRemain");
            int inc = (int)f.Num("PlayerCarMyIncidentCount");
            int incLimit = s != null && s.IncidentLimit > 0 ? s.IncidentLimit : 0;

            double tc = f.Num("TrackTempCrew");
            if (tc <= 0) tc = f.Num("TrackTemp");
            double trackTempF = tc > 0 ? (tc * 9.0 / 5.0 + 32.0) : double.NaN;
            bool wet = f.Num("TrackWetness") > 1 || f.Num("Precipitation") > 0.05;

            double pitLossSec = double.NaN;
            if (s != null && Fuel.PitLossFor != null)
            {
                try { double? pl = Fuel.PitLossFor(s.Track); if (pl.HasValue) pitLossSec = pl.Value; } catch { }
            }

            double fuelL = f.Num("FuelLevel");
            FuelView fv = null;
            try { fv = Fuel.Live.View(); } catch { }
            double pitFuelL = f.Num("PitSvFuel");
            int pitFlags = (int)f.Num("PitSvFlags");
            int frLeft = (int)f.Num("FastRepairAvailable");

            double gapAhead = double.NaN, gapBehind = double.NaN;
            int me = Sdk.Has(f, "PlayerCarIdx") ? (int)f.Num("PlayerCarIdx") : (s != null ? s.PlayerIdx : -1);
            if (me >= 0 && s != null && s.Drivers != null)
            {
                int myPos = (int)Sdk.NumAt(f, "CarIdxPosition", me);
                double myF2 = Sdk.NumAt(f, "CarIdxF2Time", me);
                if (myPos > 0 && myF2 > 0)
                {
                    double bestA = double.MaxValue, bestB = double.MaxValue;
                    for (int i = 0; i < s.Drivers.Length && i < 64; i++)
                    {
                        if (i == me) continue;
                        SdkDriver d = s.Drivers[i];
                        if (d == null || d.IsPaceCar || d.IsSpectator) continue;
                        int pos = (int)Sdk.NumAt(f, "CarIdxPosition", i);
                        if (pos <= 0) continue;
                        double f2 = Sdk.NumAt(f, "CarIdxF2Time", i);
                        if (f2 <= 0) continue;
                        if (pos == myPos - 1) { double g = Math.Abs(myF2 - f2); if (g < bestA) bestA = g; }
                        else if (pos == myPos + 1) { double g = Math.Abs(f2 - myF2); if (g < bestB) bestB = g; }
                    }
                    if (bestA < 600) gapAhead = bestA;
                    if (bestB < 600) gapBehind = bestB;
                }
            }

            StringBuilder sb = new StringBuilder(420);
            sb.Append("{\"session\":true,\"onTrack\":").Append(onTrack ? "true" : "false")
              .Append(",\"official\":").Append(official ? "true" : "false")
              .Append(",\"type\":").Append(IRDash.Json.Str(type ?? ""))
              .Append(",\"state\":").Append(state.ToString(CultureInfo.InvariantCulture))
              .Append(",\"towSec\":").Append(towSec.ToString(CultureInfo.InvariantCulture))
              .Append(",\"paused\":").Append(paused ? "true" : "false")
              .Append(",\"lap\":").Append(lap.ToString(CultureInfo.InvariantCulture))
              .Append(",\"lapsTotal\":").Append(lapsTotal > 0 ? lapsTotal.ToString(CultureInfo.InvariantCulture) : "null")
              .Append(",\"remainSec\":").Append(remain >= 0 && remain <= 86400 ? R(remain, "0.0") : "null")
              .Append(",\"inc\":").Append(inc.ToString(CultureInfo.InvariantCulture))
              .Append(",\"incLimit\":").Append(incLimit.ToString(CultureInfo.InvariantCulture))
              .Append(",\"protests\":").Append(protests.ToString(CultureInfo.InvariantCulture))
              .Append(",\"trackTempF\":").Append(R(trackTempF, "0.0"))
              .Append(",\"wet\":").Append(wet ? "true" : "false")
              .Append(",\"pitLossSec\":").Append(R(pitLossSec, "0.0"))
              .Append(",\"fuelL\":").Append(R(fuelL, "0.0"))
              .Append(",\"fuelLaps\":").Append(fv != null && fv.LapsOfFuel.HasValue ? R(fv.LapsOfFuel.Value, "0.0") : "null")
              .Append(",\"spareLaps\":").Append(fv != null && fv.Spare.HasValue ? R(fv.Spare.Value, "0.0") : "null")
              .Append(",\"pitFuelL\":").Append(R(pitFuelL, "0.0"))
              .Append(",\"pitFlags\":").Append(pitFlags.ToString(CultureInfo.InvariantCulture))
              .Append(",\"frLeft\":").Append(frLeft.ToString(CultureInfo.InvariantCulture))
              .Append(",\"gapAhead\":").Append(R(gapAhead, "0.0"))
              .Append(",\"gapBehind\":").Append(R(gapBehind, "0.0"))
              .Append(",\"recLive\":").Append(recLive ? "true" : "false")
              .Append(",\"recSec\":").Append(recSec.ToString(CultureInfo.InvariantCulture))
              .Append(",\"roomScene\":").Append(IRDash.Json.Str(roomScene))
              .Append(",\"haptics\":").Append(IRDash.Json.Str(haptics))
              .Append(",\"theme\":").Append(IRDash.Json.Str(theme)).Append('}');
            return sb.ToString();
        }
        // 1000x R1: the frame and session handed in, so tests/racelive-test.ps1 can make the part from a replayed race without the reader
        public static string RacePart(Frame f, SdkSession s, bool driving)
        {
            if (f == null || !f.Connected || s == null || !driving || f.Num("IsReplayPlaying") != 0) return "null";      // a replay is not driving
            int me = Sdk.Has(f, "PlayerCarIdx") ? (int)f.Num("PlayerCarIdx") : s.PlayerIdx;
            SdkDriver d = s.Driver(me);
            int sessNum = (int)f.Num("SessionNum");
            SdkSessionRow row = s.For(sessNum);
            string type = row != null ? row.Type : s.Type;
            int laps = row != null ? row.Laps : s.Laps;
            FuelView fv = Fuel.Live.View();
            double remain = f.Num("SessionTimeRemain");
            bool lapRace = laps > 0;
            uint raw = unchecked((uint)(long)f.Num("SessionFlags"));
            bool caution = Fuel.Caution(raw), green = (raw & (Fuel.NotGreenMask | 0x1)) == 0;
            double last = f.Num("LapLastLapTime"), best = f.Num("LapBestLapTime");
            string loss = "null"; double? lossS = null;
            if (Fuel.PitLossFor != null) { try { double? pl = Fuel.PitLossFor(s.Track); if (pl.HasValue) { loss = R(pl.Value, "0.0"); lossS = pl; } } catch { } }
            // 1000x R1: board, rel, sectors, fastest, grid, gained, rejoin (racelive.cs); a failure there must not take the rest of the part with it
            string live, rejoin = "null";
            try { live = RaceLive.Json(f, s, me, lossS, out rejoin); }
            catch (Exception ex) { RigState.LogOnce("race live", "state: race live: " + ex.Message); live = ",\"board\":[],\"rel\":[],\"sectors\":null,\"fastest\":null,\"grid\":null,\"gained\":null,\"rejoin\":null"; rejoin = "null"; }
            string lapNo = ((int)f.Num("Lap")).ToString(CultureInfo.InvariantCulture);
            StringBuilder sb = new StringBuilder(700);
            sb.Append("{\"on\":true,\"type\":").Append(IRDash.Json.Str(type)).Append(",\"multiclass\":").Append(s.Multiclass ? "true" : "false");
            sb.Append(",\"me\":{\"idx\":").Append(me).Append(",\"num\":").Append(IRDash.Json.Str(d == null ? "" : d.Num)).Append(",\"name\":").Append(IRDash.Json.Str(d == null ? "" : d.ShortName))
              .Append(",\"classId\":").Append(d == null ? 0 : d.ClassId).Append(",\"classColor\":").Append(IRDash.Json.Str(d == null ? "" : d.ClassColor)).Append('}');
            sb.Append(",\"pos\":").Append(Pos(Sdk.NumAt(f, "CarIdxPosition", me))).Append(",\"of\":").Append(InWorld(s, f, -1))
              .Append(",\"classPos\":").Append(Pos(Sdk.NumAt(f, "CarIdxClassPosition", me))).Append(",\"classOf\":").Append(InWorld(s, f, d == null ? -1 : d.ClassId));
            sb.Append(",\"lapNum\":").Append(lapNo).Append(",\"laps\":").Append(lapRace ? laps.ToString(CultureInfo.InvariantCulture) : "null")
              .Append(",\"toGo\":").Append(fv.ToGo.HasValue ? fv.ToGo.Value.ToString(CultureInfo.InvariantCulture) : "null")
              .Append(",\"timeLeft\":").Append(!lapRace && remain >= 0 && remain <= 86400 ? R(remain, "0.0") : "null")
              .Append(",\"clock\":").Append(R(f.Num("SessionTime"), "0.0"));
            sb.Append(",\"inc\":{\"n\":").Append((int)f.Num("PlayerCarMyIncidentCount")).Append(",\"limit\":").Append(s.IncidentLimit > 0 ? s.IncidentLimit.ToString(CultureInfo.InvariantCulture) : "null").Append('}');
            sb.Append(",\"flags\":{\"caution\":").Append(caution ? "true" : "false").Append(",\"green\":").Append(green ? "true" : "false").Append(",\"raw\":").Append(raw).Append('}');
            sb.Append(",\"pit\":{\"onRoad\":").Append(f.Num("OnPitRoad") != 0 ? "true" : "false").Append(",\"limiter\":").Append(((long)f.Num("EngineWarnings") & 0x10) != 0 ? "true" : "false")
              .Append(",\"loss\":").Append(loss).Append(",\"rejoin\":").Append(rejoin);
            // W28-C: on pit road his speed, the pit limit and the pit clock (racelive.cs PitJson); a failure there loses only those
            try { sb.Append(RaceLive.PitJson(f, s, me)); } catch (Exception ex) { RigState.LogOnce("race pit", "state: race pit: " + ex.Message); }
            sb.Append('}');
            if (Sdk.Has(f, "DisplayUnits")) LiveUnits = f.Num("DisplayUnits") != 0 ? "metric" : "imperial";      // iRacing: 1 = metric; the page converts
            sb.Append(",\"units\":").Append(IRDash.Json.Str(DisplayUnits.Current));     // C1: the one source (a file without DisplayUnits: irdash.ini, default imperial)
            sb.Append(",\"fuel\":").Append(fv.Json());
            sb.Append(",\"lap\":{\"last\":").Append(last > 0 ? R(last, "0.000") : "null").Append(",\"best\":").Append(best > 0 ? R(best, "0.000") : "null")
              .Append(",\"lastIsBest\":").Append(last > 0 && best > 0 && Math.Abs(last - best) < 0.0005 ? "true" : "false")
              // 1000x R1: delta against the session best lap (LapDeltaToSessionBestLap, null while iRacing says it is not valid), the running
              // lap clock, and the all-time personal best with the native delta bar's own delta to it (refs.cs PbRef)
              .Append(",\"delta\":").Append(f.Num("LapDeltaToSessionBestLap_OK") != 0 ? R(f.Num("LapDeltaToSessionBestLap"), "0.000") : "null")
              .Append(",\"deltaOk\":").Append(f.Num("LapDeltaToSessionBestLap_OK") != 0 ? "true" : "false");
            double cur = f.Num("LapCurrentLapTime"); RefData pb = null; bool pbOk = false; double pbD = 0;
            try { pb = PbRef.Current; pbOk = PbRef.Ok; pbD = PbRef.Delta; } catch { }
            sb.Append(",\"cur\":").Append(Sdk.Has(f, "LapCurrentLapTime") && cur > 0 ? R(cur, "0.000") : "null")
              .Append(",\"pb\":").Append(pb != null && pb.Time > 0 ? R(pb.Time, "0.000") : "null")
              .Append(",\"deltaPb\":").Append(pb != null && pbOk ? R(pbD, "0.000") : "null").Append('}');
            sb.Append(live);
            return sb.Append('}').ToString();
        }

        // W2-1: the SDK reader has already parsed this version (Sdk.Session, on its own thread): its JSON is used, no second parse
        static int sessVer = int.MinValue; static string sessJson = "null";
        public static string SessionPart(bool connected, int ver, string yaml)
        {
            if (!connected) { sessVer = int.MinValue; sessJson = "null"; return sessJson; }
            if (ver == sessVer) return sessJson;
            SdkSession s = Sdk.Session;
            if (s != null && s.Ver >= ver) { sessVer = s.Ver; sessJson = s.Json; return sessJson; }      // the reader's parse (maybe a version ahead)
            if (s != null) return sessJson;          // the reader parses this version right after the frame: take it on the next tick
            sessVer = ver;                           // no reader parse (a test calling this alone): parse here
            sessJson = SessionJson(yaml, ver);
            return sessJson;
        }

        static readonly string[] DriverInfoKeys = { "DriverCarIdx", "DriverUserID", "DriverCarFuelMaxLtr", "DriverCarMaxFuelPct", "DriverCarSLFirstRPM", "DriverCarSLShiftRPM", "DriverCarSLLastRPM", "DriverCarSLBlinkRPM", "DriverCarRedLine", "DriverCarIdleRPM" };
        static readonly string[] DriverKeys = { "CarIdx", "UserName", "TeamName", "CarNumber", "CarScreenName", "CarScreenNameShort", "CarClassID", "CarClassShortName", "CarClassColor", "CarClassEstLapTime", "IRating", "LicString", "LicColor", "CarIsPaceCar", "IsSpectator", "CarPath", "CarID", "UserID" };
        static readonly string[] SessionKeys = { "SessionNum", "SessionType", "SessionName", "SessionLaps", "SessionTime" };
        static readonly string[] ResultKeys = { "CarIdx", "Position", "ClassPosition", "FastestTime", "LastTime", "LapsComplete" };

        public static string SessionJson(string yaml, int ver)
        {
            if (string.IsNullOrEmpty(yaml)) return "null";
            Dictionary<string, object> y;
            try { y = ParseYaml(yaml); } catch (Exception ex) { RigState.LogOnce("session yaml", "state: session yaml: " + ex.Message); return "null"; }
            return SessionJsonOf(y, ver);
        }
        // the same JSON from a YAML already parsed (sdkreader.cs parses once per version and hands the tree here)
        public static string SessionJsonOf(Dictionary<string, object> y, int ver)
        {
            if (y == null) return "null";
            StringBuilder sb = new StringBuilder(8192);
            sb.Append("{\"ver\":").Append(ver);
            object wi; if (y.TryGetValue("WeekendInfo", out wi)) { sb.Append(",\"WeekendInfo\":"); Write(sb, wi); }
            Dictionary<string, object> di = Map(y, "DriverInfo");
            if (di != null)
            {
                sb.Append(",\"DriverInfo\":{");
                bool first = true;
                foreach (string k in DriverInfoKeys) { object v; if (di.TryGetValue(k, out v) && v is string) { if (!first) sb.Append(','); first = false; sb.Append(IRDash.Json.Str(k)).Append(':').Append(IRDash.Json.Str((string)v)); } }
                if (!first) sb.Append(',');
                sb.Append("\"Drivers\":"); Rows(sb, List(di, "Drivers"), DriverKeys, null, null);
                sb.Append('}');
            }
            Dictionary<string, object> si = Map(y, "SessionInfo");
            if (si != null) { sb.Append(",\"SessionInfo\":{\"Sessions\":"); Rows(sb, List(si, "Sessions"), SessionKeys, "ResultsPositions", ResultKeys); sb.Append('}'); }
            Dictionary<string, object> st = Map(y, "SplitTimeInfo");
            if (st != null) { sb.Append(",\"SplitTimeInfo\":{\"Sectors\":"); Rows(sb, List(st, "Sectors"), new[] { "SectorNum", "SectorStartPct" }, null, null); sb.Append('}'); }
            // 1000x R1: the starting grid (iRacing writes Position and ClassPosition 0-based here)
            Dictionary<string, object> qi = Map(y, "QualifyResultsInfo");
            if (qi != null) { sb.Append(",\"QualifyResultsInfo\":{\"Results\":"); Rows(sb, List(qi, "Results"), new[] { "Position", "ClassPosition", "CarIdx", "FastestLap", "FastestTime" }, null, null); sb.Append('}'); }
            return sb.Append('}').ToString();
        }

        static Dictionary<string, object> Map(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) ? v as Dictionary<string, object> : null; }
        static List<object> List(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) ? v as List<object> : null; }
        static void Rows(StringBuilder sb, List<object> rows, string[] keys, string subName, string[] subKeys)
        {
            sb.Append('[');
            bool firstRow = true;
            if (rows != null)
                foreach (object o in rows)
                {
                    Dictionary<string, object> r = o as Dictionary<string, object>; if (r == null) continue;
                    if (!firstRow) sb.Append(','); firstRow = false;
                    sb.Append('{'); bool first = true;
                    foreach (string k in keys) { object v; if (r.TryGetValue(k, out v) && v is string) { if (!first) sb.Append(','); first = false; sb.Append(IRDash.Json.Str(k)).Append(':').Append(IRDash.Json.Str((string)v)); } }
                    if (subName != null) { if (!first) sb.Append(','); sb.Append(IRDash.Json.Str(subName)).Append(':'); Rows(sb, List(r, subName), subKeys, null, null); }
                    sb.Append('}');
                }
            sb.Append(']');
        }
        static void Write(StringBuilder sb, object o)
        {
            Dictionary<string, object> m = o as Dictionary<string, object>;
            if (m != null) { sb.Append('{'); bool f = true; foreach (KeyValuePair<string, object> kv in m) { if (!f) sb.Append(','); f = false; sb.Append(IRDash.Json.Str(kv.Key)).Append(':'); Write(sb, kv.Value); } sb.Append('}'); return; }
            List<object> l = o as List<object>;
            if (l != null) { sb.Append('['); for (int i = 0; i < l.Count; i++) { if (i > 0) sb.Append(','); Write(sb, l[i]); } sb.Append(']'); return; }
            if (o == null) { sb.Append("null"); return; }
            sb.Append(IRDash.Json.Str(o.ToString()));
        }

        // iRacing's session YAML: the same small parser the page used (core.js parseYaml), so the values are the same strings
        sealed class YLine { public int Ind; public string S; }
        public static Dictionary<string, object> ParseYaml(string text)
        {
            List<YLine> lines = new List<YLine>();
            foreach (string raw0 in text.Split('\n'))
            {
                string raw = raw0.TrimEnd('\r');
                string t = raw.Trim();
                if (t.Length == 0 || t == "---" || t == "..." || t.StartsWith("#", StringComparison.Ordinal)) continue;
                lines.Add(new YLine { Ind = raw.Length - raw.TrimStart().Length, S = t });
            }
            int[] i = { 0 };
            Dictionary<string, object> root = new Dictionary<string, object>();
            while (i[0] < lines.Count)
            {
                int before = i[0];
                foreach (KeyValuePair<string, object> kv in YMap(lines, i, lines[i[0]].Ind)) root[kv.Key] = kv.Value;
                if (i[0] == before) i[0]++;
            }
            return root;
        }
        static bool IsItem(YLine l) { return l.S == "-" || l.S.StartsWith("- ", StringComparison.Ordinal); }
        static string Scalar(string v)
        {
            v = v.Trim();
            if (v.Length >= 2 && ((v[0] == '"' && v[v.Length - 1] == '"') || (v[0] == '\'' && v[v.Length - 1] == '\''))) return v.Substring(1, v.Length - 2);
            return v;
        }
        static object YNode(List<YLine> lines, int[] i)
        {
            if (i[0] >= lines.Count) return null;
            return IsItem(lines[i[0]]) ? (object)YList(lines, i, lines[i[0]].Ind) : YMap(lines, i, lines[i[0]].Ind);
        }
        static Dictionary<string, object> YMap(List<YLine> lines, int[] i, int ind)
        {
            Dictionary<string, object> obj = new Dictionary<string, object>();
            while (i[0] < lines.Count && lines[i[0]].Ind == ind && !IsItem(lines[i[0]]))
            {
                string s = lines[i[0]].S; int c = s.IndexOf(':');
                i[0]++;
                if (c < 0) continue;
                string k = s.Substring(0, c).Trim(), v = s.Substring(c + 1).Trim();
                if (v.Length > 0) obj[k] = Scalar(v);
                else if (i[0] < lines.Count && (lines[i[0]].Ind > ind || (lines[i[0]].Ind == ind && IsItem(lines[i[0]])))) obj[k] = YNode(lines, i);
                else obj[k] = "";
            }
            return obj;
        }
        static List<object> YList(List<YLine> lines, int[] i, int ind)
        {
            List<object> arr = new List<object>();
            while (i[0] < lines.Count && lines[i[0]].Ind == ind && IsItem(lines[i[0]]))
            {
                string rest = lines[i[0]].S.Substring(1).TrimStart();
                if (rest.Length == 0) { i[0]++; arr.Add(YNode(lines, i)); continue; }
                int itemInd = ind + (lines[i[0]].S.Length - rest.Length);
                if (rest.IndexOf(':') < 0) { arr.Add(Scalar(rest)); i[0]++; continue; }
                lines[i[0]] = new YLine { Ind = itemInd, S = rest };      // the item's first key sits on the dash line
                arr.Add(YMap(lines, i, itemInd));
            }
            return arr;
        }
    }
}
