// LIBRARY (W1-1, docs/rework/cards/W1-1.md): SessionIndex (one list of recorded sessions with their lap truth) and Library
// (the RACES door: trash with undo, retention, thumbnails made between sessions, the storage line, the markers of a race).
// Peter 2026-11-12: "delete when done so I don't nuke the hard drive", "deleting from HD needs to be easy and clear".
// So: a delete is a rename into vault\trash (instant, UNDO for 60 s on the server), the trash empties itself after 14 days,
// practice and qualifying go to the trash after 14 days, and nothing automatic ever removes a race or a Kept session.
// The recorder still owns its session list and its lock (recorder.cs, the Lib* accessors); this file only asks and moves files.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace IRDash
{
    sealed class RaceMarker { public double Sec; public string Kind = "", Label = ""; public int Order; }

    // one recorded session as every page and the deck sees it
    sealed class RaceInfo
    {
        public string Id = "", Track = "", Config = "", Car = "", Type = "", File = "", Sidecar = "", ExportPath = "";
        public bool IsRace, InTrash;
        public bool Kept;               // Peter pressed KEEP ("keptBy":"peter"); a race kept by AutoKeep is not "Kept" here (FREE UP SPACE may take it). The JSON's "kept" is Saved (W14-D)
        public bool Saved;              // in vault\saved (Peter's KEEP or AutoKeep): nothing automatic removes it
        public bool Recovered;          // rebuilt from segments after a crash: its type may be unknown, so it is treated as a race
        public double StartMs, Sec, Best, DeletedMs, Created;
        public double Fastest;          // P2: the quickest timed lap, clean or not (0 = none): RACES shows it NOT CLEAN when Best is 0
        public int Laps, Counted, BestLap;
        public int Start, Finish, Field;  // W3-3: grid place, finishing place, cars in the results (0 = not known)
        // H1 (the RACES card leads with the result): incident points (-1 = not known), the personal best of this car at this track and
        // layout (0 = none), whether this session set it, and the estimated iRating change (NaN = not known: not an official rated race)
        public int Inc = -1;
        public double Pb, Ir = double.NaN;
        public bool PbNew;
        public long Bytes;
        public List<RaceMarker> Markers = new List<RaceMarker>();
        public string From = "";        // trash only: "sessions" or "saved", where UNDO puts it back
        public bool WasExported;        // trash only: it was in Videos\Paddock, so UNDO puts the link back
        public bool NoNote;             // trash only: its .trash note is missing, so nobody knows when it was deleted: never emptied by itself
        public bool Busy;               // SAVE is moving it right now
        public double MB { get { return Bytes / 1048576.0; } }
    }

    static class SessionIndex
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object cacheGate = new object();
        static List<RaceInfo> cache; static string cacheKey = ""; static bool cacheLight; static double cacheAt;

        // the rule used everywhere today (deck plugin.html isRace, Recorder.AutoKeep): "race" in the type, not qualifying or practice
        public static bool IsRaceType(string t)
        {
            t = t ?? "";
            return Regex.IsMatch(t, "race", RegexOptions.IgnoreCase) && !Regex.IsMatch(t, "qual|prac", RegexOptions.IgnoreCase);
        }
        // what retention and the low-disk clean-up may ever take by themselves: a session that SAYS practice or qualifying. An unknown
        // type ("", a session rebuilt after a crash) counts as a race: never aged, never taken.
        public static bool PracticeOrQualify(string type, bool recovered)
        {
            return !recovered && Regex.IsMatch(type ?? "", "prac|qual", RegexOptions.IgnoreCase);
        }

        // what changes the list: which sessions, where their files are, how they are kept (cheap: no file is opened)
        static string Key(List<RecSess> all)
        {
            StringBuilder k = new StringBuilder(Library.Version.ToString(Inv));
            k.Append('#').Append(ScanCount.ToString(Inv));      // W37-A: each slice of the start scan makes the next full list fresh
            foreach (RecSess s in all) k.Append('|').Append(s.Id).Append(s.Saved ? 'S' : 's').Append(s.PeterKept ? 'P' : 'p').Append(s.Saving ? 'B' : 'b').Append(s.Bytes).Append('/').Append(s.LapRows.Count).Append(s.File);
            return k.ToString();
        }

        // every finished session on disk, newest first (the recorder's list; the trash is Library.TrashList).
        // Cached until the list changes; light = no telemetry lookup and no markers (the deck's list during a session).
        public static List<RaceInfo> All() { return All(false); }
        public static List<RaceInfo> All(bool light)
        {
            List<RecSess> sess = Recorder.LibFinished();
            string key = Key(sess);
            lock (cacheGate)
            {
                // a full list goes stale only when the recorder's list changes, or after 2 minutes between sessions (a telemetry file read later can fix a best lap)
                bool fresh = cache != null && cacheKey == key && (light || !cacheLight) && (light || Library.Now - cacheAt < 120000 || RigState.SessionOn);
                if (fresh) return new List<RaceInfo>(cache);
            }
            List<RaceInfo> all = new List<RaceInfo>();
            foreach (RecSess s in sess)
            {
                if (s.File.Length == 0 || !System.IO.File.Exists(s.File)) continue;
                all.Add(From(s, light));
            }
            all.Sort(delegate (RaceInfo a, RaceInfo b) { return b.StartMs.CompareTo(a.StartMs); });
            if (!light) Pbs(all);
            lock (cacheGate) { cache = all; cacheKey = key; cacheLight = light; cacheAt = Library.Now; }
            return new List<RaceInfo>(all);
        }
        internal static void Forget() { lock (cacheGate) cache = null; }

        // W37-A: the start scan (Library.StartScan). From irdash's start until the scan has reached a session, the full list gives that
        // session only what is already known (a name in memory or in its sidecar, a lead lap already read, the sidecar's laps), so the
        // first /api/library answers at once (4.1 s at 23:34 on 12-04) and fills in as the scan goes. Not pending = every session is
        // read in full as before (the tests, and irdash once the scan is over).
        static volatile bool scanPending;
        static readonly HashSet<string> scanned = new HashSet<string>();
        internal static bool ScanDone { get { return !scanPending; } }
        // W42-A: set when the scan thread works a session, taken (and cleared) by the cost line each minute
        static volatile bool scanWorked;
        internal static bool ScanWorked { set { scanWorked = value; } }
        internal static bool TakeScanWorked() { bool w = scanWorked; scanWorked = false; return w; }
        internal static int ScanCount { get { lock (scanned) return scanned.Count; } }
        internal static void ScanPending(bool on)
        {
            lock (scanned) { scanPending = on; scanned.Clear(); }
            Forget();
        }
        static bool Deep(string id) { if (!scanPending) return true; lock (scanned) return !scanPending || scanned.Contains(id); }
        // one slice: this session's files are read now (the .ibt name, the field log's lead lap, the telemetry laps) and remembered
        internal static void ScanOne(RecSess s)
        {
            lock (scanned) scanned.Add(s.Id);
            if (s.File.Length == 0 || !System.IO.File.Exists(s.File)) return;
            From(s, false);
        }

        public static RaceInfo Get(string id)
        {
            foreach (RaceInfo r in All()) if (r.Id == id) return r;
            return null;
        }

        // W14-D: a session whose sidecar has no car or track (a recovered-* one, rebuilt from segments after irdash restarted: the
        // 20:26 race of 2026-12-04 showed as a nameless 0-lap card) is named from the telemetry file iRacing wrote while it ran:
        // the .ibt whose name time is nearest the session's start (10 minutes before it at most, never after its end). Car, track,
        // layout from its YAML, the type from the session number in its last record. Remembered per session; a miss is tried again
        // after 10 minutes. light = the list during a session: only what is remembered, no file is opened.
        internal static string IbtDir;      // null = TrackMaps.TelemetryDir (tests point it at a fixture folder)
        static readonly Dictionary<string, string[]> ibtNamed = new Dictionary<string, string[]>();
        static readonly Dictionary<string, double> ibtMissAt = new Dictionary<string, double>();
        internal static void ForgetIbtNames() { lock (ibtNamed) { ibtNamed.Clear(); ibtMissAt.Clear(); ibtSaid.Clear(); IbtLogLines = 0; } }
        // W15-F: the "named from its telemetry file" line is said once per session id (three lines in one second at 21:33:08 on 12-04)
        static readonly HashSet<string> ibtSaid = new HashSet<string>();
        internal static int IbtLogLines;

        // the pack's "thumbnail made" line: no empty place before the comma when there is no result text
        internal static string ThumbLine(string id, string big, double at)
        {
            return "pack: " + id + " thumbnail made (" + (string.IsNullOrEmpty(big) ? "" : big + ", ") + "the frame at " + at.ToString("0.0", Inv) + " s)";
        }

        internal static string[] IbtName(RecSess s, bool light)
        {
            lock (ibtNamed)
            {
                string[] c; if (ibtNamed.TryGetValue(s.Id, out c)) return c;
                double at; if (light || (ibtMissAt.TryGetValue(s.Id, out at) && Library.Now - at < 600000)) return null;
            }
            string[] got = null;
            try { got = FindIbtName(s.StartMs, s.Duration); } catch (Exception ex) { Log.W("library: telemetry name for " + s.Id + ": " + ex.Message); }
            bool say = false;
            lock (ibtNamed) { if (got != null) { ibtNamed[s.Id] = got; ibtMissAt.Remove(s.Id); say = ibtSaid.Add(s.Id); if (say) IbtLogLines++; } else ibtMissAt[s.Id] = Library.Now; }
            // W32-C: written into the sidecar once, so the next start reads the name from there and says nothing (25 lines on 12-04)
            bool kept = false;
            if (say) { try { kept = Recorder.LibSetName(s, got[0], got[1], got[2], got[3]); } catch { } }
            if (say) Log.W("library: session " + s.Id + " named from its telemetry file: " + got[0] + ", " + got[1] + (got[3].Length > 0 ? ", " + got[3] : "") + (kept ? " (kept in its sidecar)" : ""));
            return got;
        }

        // {car, track, config, type} or null
        static string[] FindIbtName(double startMs, double sec)
        {
            string dir = IbtDir ?? TrackMaps.TelemetryDir;
            if (startMs <= 0 || string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return null;
            double endMs = startMs + Math.Max(60, sec) * 1000.0;
            string best = null; double bestGap = double.MaxValue;
            foreach (string f in Directory.GetFiles(dir, "*.ibt"))
            {
                Match m = Regex.Match(Path.GetFileName(f), @"(\d{4})-(\d\d)-(\d\d) (\d\d)-(\d\d)-(\d\d)\.ibt$");
                if (!m.Success) continue;
                double t;
                try
                {
                    DateTime st = new DateTime(int.Parse(m.Groups[1].Value), int.Parse(m.Groups[2].Value), int.Parse(m.Groups[3].Value), int.Parse(m.Groups[4].Value), int.Parse(m.Groups[5].Value), int.Parse(m.Groups[6].Value), DateTimeKind.Local);
                    t = (st.ToUniversalTime() - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
                }
                catch { continue; }
                if (t < startMs - 600000 || t > endMs) continue;
                double gap = Math.Abs(t - startMs);
                if (gap < bestGap) { bestGap = gap; best = f; }
            }
            if (best == null) return null;
            FileInfo fi = new FileInfo(best);
            if (Career.OnlineOnly(fi) || (DateTime.UtcNow - fi.LastWriteTimeUtc).TotalSeconds < 120) return null;     // a OneDrive download / still being written
            TrackMaps.Ibt ibt = TrackMaps.OpenIbt(best, true);
            if (ibt == null) return null;
            using (ibt.fs)
            {
                string car = LapStore.CarOf(ibt.yaml), track = TrackMaps.YamlValue(ibt.yaml, "TrackDisplayName"), config = TrackMaps.YamlValue(ibt.yaml, "TrackConfigName"), type = "";
                if (car.Length == 0 && track.Length == 0) return null;
                VarDef vNum;
                if (ibt.records > 0 && ibt.vars.TryGetValue("SessionNum", out vNum))
                {
                    byte[] buf = new byte[ibt.bufLen]; ibt.fs.Position = ibt.dataOff + (ibt.records - 1) * (long)ibt.bufLen;
                    if (ibt.fs.Read(buf, 0, ibt.bufLen) == ibt.bufLen) type = Career.SessionTypeOf(ibt.yaml, (int)TrackMaps.Read(buf, vNum));
                }
                return new string[] { car, track, config, type };
            }
        }

        internal static RaceInfo From(RecSess s) { return From(s, false); }
        internal static RaceInfo From(RecSess s, bool light)
        {
            RaceInfo r = new RaceInfo();
            r.Id = s.Id; r.Track = s.Track; r.Config = s.Config; r.Car = s.Car; r.Type = s.Type; r.IsRace = IsRaceType(s.Type);
            r.StartMs = s.StartMs; r.Sec = s.Duration; r.Kept = s.PeterKept && s.Saved; r.Saved = s.Saved; r.Recovered = s.Recovered; r.Busy = s.Saving; r.Created = s.Created;
            bool deep = !light && Deep(s.Id);       // W37-A: false = only what is known now, no file is read (the start scan has not reached it)
            if (r.Car.Length == 0 || r.Track.Length == 0)
            {
                string[] n = IbtName(s, !deep);
                if (n != null)
                {
                    if (r.Car.Length == 0) r.Car = n[0];
                    if (r.Track.Length == 0) { r.Track = n[1]; r.Config = n[2]; }
                    if (r.Type.Length == 0) { r.Type = n[3]; r.IsRace = IsRaceType(r.Type); }
                }
            }
            r.File = s.File; r.Sidecar = s.File.Length > 0 ? Path.ChangeExtension(s.File, ".json") : "";
            r.Bytes = s.Bytes;
            if (r.Bytes <= 0) { try { r.Bytes = new FileInfo(s.File).Length; } catch { } }
            try { r.ExportPath = Recorder.LibExportPath(s); } catch { }
            int laps, counted, bestN; double best, fastest;
            Recorder.RaceLaps(s, deep, out laps, out counted, out best, out bestN, out fastest);
            r.Laps = laps; r.Counted = counted; r.Best = best; r.BestLap = bestN; r.Fastest = fastest;
            r.Start = s.StartPos; r.Finish = s.FinishPos; r.Field = s.FieldSize;
            if (s.IncKnown) { double inc = 0; foreach (double[] x in s.Incidents) if (x.Length >= 2 && !double.IsNaN(x[1])) inc += x[1]; r.Inc = (int)Math.Round(inc); }
            if (!light)
            {
                r.Markers = Markers(s, best, bestN, r.IsRace ? LeadLap(r, deep) : 0);
                // H1: the vault's reading of the race's telemetry file fills a place the session info never gave, and adds the iRating change
                if (r.IsRace)
                {
                    try
                    {
                        int vp, vf; double vir;
                        if (Vault.RaceResult((long)r.StartMs, r.Track, out vp, out vf, out vir))
                        {
                            if (r.Finish <= 0 && vp > 0) { r.Finish = vp; if (r.Field <= 0) r.Field = vf; }
                            r.Ir = vir;
                        }
                    }
                    catch { }
                }
            }
            return r;
        }

        // H1: the personal best of each session's car at its track and layout, from the career cache (every telemetry file) and this list
        // (a race just finished is here before the career scan reads its file). PbNew = no session before it had a quicker lap
        // (the same lap within a millisecond is this one, read twice).
        internal static void Pbs(List<RaceInfo> all)
        {
            Dictionary<string, List<double[]>> byCombo = new Dictionary<string, List<double[]>>(StringComparer.OrdinalIgnoreCase);
            foreach (RaceInfo r in all)
            {
                string k = r.Car + "|" + r.Track + "|" + r.Config;
                List<double[]> l;
                if (!byCombo.TryGetValue(k, out l))
                {
                    try { l = Career.BestsOf(r.Car, r.Track, r.Config); } catch { l = new List<double[]>(); }
                    byCombo[k] = l;
                }
                if (r.Best > 0) l.Add(new double[] { r.StartMs, r.Best });
            }
            foreach (RaceInfo r in all)
            {
                List<double[]> l = byCombo[r.Car + "|" + r.Track + "|" + r.Config];
                double pb = 0; bool beaten = false;
                foreach (double[] x in l)
                {
                    if (pb <= 0 || x[1] < pb) pb = x[1];
                    if (r.Best > 0 && x[0] < r.StartMs - 60000 && x[1] < r.Best - 0.0005) beaten = true;
                }
                // W27-B: the chip is for the session that holds the PB; an earlier session that a later one beat did not set it
                r.Pb = pb; r.PbNew = r.Best > 0 && !beaten && r.Best <= pb + 0.0005;
            }
        }

        // the moments of a race for the OPEN card's timeline and the YouTube chapters, from the sidecar (offsets in seconds into the video)
        public static List<RaceMarker> Markers(RecSess s, double best, int bestN) { return Markers(s, best, bestN, 0); }

        // W27-B: caps and the middle dot (INCIDENT +1x, BEST LAP 1:24.499 \u00B7 L5, PIT \u00B7 L3, LEAD \u00B7 L10); leadLap = the first lap he was
        // in P1 (the race story's position by lap), 0 = never led or not known
        public static List<RaceMarker> Markers(RecSess s, double best, int bestN, int leadLap)
        {
            List<RaceMarker> m = new List<RaceMarker>();
            double start = 0; double[] last = null;
            foreach (double[] r in s.LapRows)
            {
                if (r.Length < 3 || double.IsNaN(r[1])) continue;          // a lap with no video (a gap) has no moment to jump to
                if ((int)r[0] == 1) start = r[1];
                if (last == null || r[1] > last[1]) last = r;
            }
            Add(m, start, "start", "START");
            foreach (double[] r in s.Incidents)
            {
                if (r.Length < 2 || double.IsNaN(r[0])) continue;
                Add(m, r[0], "incident", "INCIDENT +" + ((int)r[1]).ToString(Inv) + "x");
            }
            foreach (double[] r in s.LapRows)
                if (r.Length > 7 && r[7] == 1 && !double.IsNaN(r[1])) Add(m, r[1], "pit", "PIT \u00B7 L" + ((int)r[0]).ToString(Inv));
            if (best > 0 && bestN > 0)
                foreach (double[] r in s.LapRows)
                    if ((int)r[0] == bestN && !double.IsNaN(r[1])) { Add(m, r[1], "best", "BEST LAP " + PbRef.Lap(best) + " \u00B7 L" + bestN.ToString(Inv)); break; }
            if (leadLap > 0)
                foreach (double[] r in s.LapRows)
                    if ((int)r[0] == leadLap && r.Length > 1 && !double.IsNaN(r[1])) { Add(m, r[1], "lead", "LEAD \u00B7 L" + leadLap.ToString(Inv)); break; }
            if (last != null && last[2] > 0) Add(m, last[1] + last[2], "finish", "FINISH");
            // in time order; on the same second the start comes first and the finish last
            m.Sort(delegate (RaceMarker a, RaceMarker b) { int c = a.Sec.CompareTo(b.Sec); return c != 0 ? c : a.Order.CompareTo(b.Order); });
            return m;
        }

        // W33-D: what LeadLap read, and from which log as it was then (File null = no log yet, asked again after RetryMs)
        internal class LeadSeen { public string File; public long Len; public DateTime Write; public int Lap; public double RetryAt; }
        internal static readonly Dictionary<string, LeadSeen> leadLaps = new Dictionary<string, LeadSeen>();
        internal const double LeadRetryMs = 60000, LeadYoungMs = 600000, LeadYoungRetryMs = 30000;

        // the first lap he was in P1, read straight from the field log (Debrief.FirstLeadLap, no JSON); 0 = never led, or no log yet.
        // Kept while the log is the same length and write time (the log is large and the index is rebuilt often). W33-D: a race under
        // 10 minutes old is never kept (its log may still be being written), and "no log" is kept for 60 s, not read on every rebuild.
        internal static int LeadLap(RaceInfo r) { return LeadLap(r, true); }
        // read = false: only a lap already read (W37-A, before the start scan reaches the race); 0 when none is known yet
        internal static int LeadLap(RaceInfo r, bool read)
        {
            double now = Recorder.WallMs();
            lock (leadLaps)
            {
                LeadSeen c;
                if (leadLaps.TryGetValue(r.Id, out c))
                {
                    if (!read) return c.Lap;
                    if (c.File == null) { if (now < c.RetryAt) return c.Lap; }
                    else
                    {
                        try { FileInfo fi = new FileInfo(c.File); if (fi.Exists && fi.Length == c.Len && fi.LastWriteTimeUtc == c.Write) return c.Lap; }
                        catch { }
                    }
                    leadLaps.Remove(r.Id);
                }
            }
            if (!read) return 0;
            int lap = 0; string file = null;
            try
            {
                RfData d = Pack.FieldLog(r, out file);
                if (d != null) lap = Debrief.FirstLeadLap(d); else file = null;
            }
            catch (Exception ex) { Log.W("library: the lead lap of " + r.Id + ": " + ex.Message); return 0; }
            LeadSeen n = new LeadSeen(); n.Lap = lap; n.File = file;
            if (file == null) n.RetryAt = now + LeadRetryMs;
            else
            {
                if (now - (r.StartMs + r.Sec * 1000) < LeadYoungMs)      // W35-C: too fresh to keep for good: held 30 s, then read again
                {
                    n.File = null; n.RetryAt = now + LeadYoungRetryMs;
                    lock (leadLaps) leadLaps[r.Id] = n;
                    return lap;
                }
                try { FileInfo fi = new FileInfo(file); n.Len = fi.Length; n.Write = fi.LastWriteTimeUtc; } catch { return lap; }
            }
            lock (leadLaps) leadLaps[r.Id] = n;
            return lap;
        }

        static void Add(List<RaceMarker> m, double sec, string kind, string label)
        {
            RaceMarker x = new RaceMarker(); x.Sec = Math.Max(0, sec); x.Kind = kind; x.Label = label;
            x.Order = kind == "start" ? 0 : kind == "finish" ? 9 : m.Count + 1;
            m.Add(x);
        }
    }

    static class Library
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        const double Gb = 1073741824.0;
        public const int TrashDays = 14, PracticeDays = 14;
        // W32-C: "low space" and the target of FREE UP SPACE are the recorder's one disk figure (Recorder.MinFreeGb, 50 GB): below it a race
        // stays as segments, so RACES says so from the same figure (it warned at 15 % of the volume, about 39 GB here: a silent band)
        static long LowBytes { get { return (long)(Recorder.LibMinFreeGb * Gb); } }
        const double UndoMs = 60000;                // the page offers UNDO for 8 s; the server keeps the batch for 60 s (a slow press still works)
        const double DefaultRaceBytes = 1.2 * Gb;   // "about N more races" before any race was recorded
        const double AnswerMs = 2000;               // a repeated press within 2 s gets the first press's answer again

        // ---- the two hooks the lead wires at merge time (W1-2, YouTube, is built in parallel) ----
        public static Func<string, string> ShareState;     // race id -> {"kind":"none|queued|sharing|shared|failed|signin|offline",...}
        public static Func<string> YouTubeJson;            // {"signedIn":..,"privacy":..,"template":..}
        // ---- for the tests ----
        public static Func<string, long[]> Disk;            // path -> {free bytes, volume size}; null = Windows
        public static Func<double> Clock;                   // wall ms; null = the recorder's clock
        internal static Action<string> AfterThumb;          // called after each thumbnail (test 7 starts a session mid-way)

        internal static double Now { get { return Clock != null ? Clock() : Recorder.WallMs(); } }
        static string TrashDir { get { return Path.Combine(Recorder.LibVaultRoot, "trash"); } }
        static string ThumbDir { get { return Path.Combine(Recorder.LibVaultRoot, "thumbs"); } }
        public static string ThumbPath(string id, bool small) { return Path.Combine(ThumbDir, "race-" + id + (small ? "-144" : "") + ".jpg"); }
        public static bool IdOk(string id) { return id != null && Regex.IsMatch(id, "^[A-Za-z0-9._-]{1,80}$"); }

        sealed class Batch { public string Id = ""; public double Ms; public List<RaceInfo> Items = new List<RaceInfo>(); }
        static readonly Dictionary<string, Batch> batches = new Dictionary<string, Batch>();
        static int batchNo;

        // the list's version: every change here; the cached lists (SessionIndex, the trash) are rebuilt when it moves
        static long version;
        internal static long Version { get { return Interlocked.Read(ref version); } }
        internal static void Bump() { Changed(); }       // W1-6: a talk changed state (commentary.cs)
        static void Changed()
        {
            Interlocked.Increment(ref version);
            try { StateBuilder.BumpLists(false, false, true, false); } catch { }
        }

        // ---------------- disk ----------------
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool GetDiskFreeSpaceEx(string dir, out ulong avail, out ulong total, out ulong free);
        static long[] Measure()
        {
            string root = Recorder.LibVaultRoot;
            if (Disk != null) return Disk(root);
            try { ulong a, t, f; if (GetDiskFreeSpaceEx(Path.GetPathRoot(Path.GetFullPath(root)), out a, out t, out f)) return new long[] { (long)a, (long)t }; } catch { }
            return new long[] { long.MaxValue / 4, long.MaxValue / 2 };
        }
        static long FreeNow() { return Measure()[0]; }

        static string Kind(string id)
        {
            Match m = Regex.Match(StateJson(id), "\"kind\"\\s*:\\s*\"([a-z]+)\"");
            return m.Success ? m.Groups[1].Value : "none";
        }
        // an upload waiting or running holds the file: nothing automatic touches it
        static bool Uploading(string id) { string k = Kind(id); return k == "queued" || k == "sharing"; }

        // ---------------- the trash ----------------
        // <id>.mp4 + <id>.json moved here, and <id>.trash: "deletedMs<TAB>sessions|saved<TAB>1 if it was in Videos\Paddock"
        static List<RaceInfo> trashCache; static string trashKey = "";
        static readonly HashSet<string> noNoteSaid = new HashSet<string>();
        public static List<RaceInfo> TrashList()
        {
            string key = "";
            try { key = Version + "|" + TrashDir + "|" + (Directory.Exists(TrashDir) ? Directory.GetLastWriteTimeUtc(TrashDir).Ticks.ToString(Inv) : "none"); } catch { }
            lock (noNoteSaid) if (trashCache != null && key == trashKey) return new List<RaceInfo>(trashCache);
            List<RaceInfo> list = new List<RaceInfo>();
            try
            {
                if (Directory.Exists(TrashDir))
                    foreach (string j in Directory.GetFiles(TrashDir, "*.json"))
                    {
                        RecSess s = Recorder.LibRead(j);
                        if (s == null || s.Id.Length == 0) continue;
                        RaceInfo r = new RaceInfo();
                        r.Id = s.Id; r.Track = s.Track; r.Config = s.Config; r.Car = s.Car; r.Type = s.Type; r.IsRace = SessionIndex.IsRaceType(s.Type);
                        r.StartMs = s.StartMs; r.Sec = s.Duration; r.Kept = s.PeterKept && s.Saved; r.Saved = s.Saved; r.Recovered = s.Recovered; r.InTrash = true; r.Bytes = s.Bytes;
                        r.File = Path.ChangeExtension(j, ".mp4"); r.Sidecar = j;
                        if (r.Bytes <= 0) { try { r.Bytes = new FileInfo(r.File).Length; } catch { } }
                        try { r.ExportPath = Recorder.LibExportPath(s); } catch { }
                        r.From = s.Saved ? "saved" : "sessions";
                        string mk = Path.ChangeExtension(j, ".trash");
                        try
                        {
                            if (File.Exists(mk))
                            {
                                string[] p = File.ReadAllText(mk).Trim().Split('\t');
                                double d; if (p.Length > 0 && double.TryParse(p[0], NumberStyles.Float, Inv, out d)) r.DeletedMs = d;
                                if (p.Length > 1 && (p[1] == "saved" || p[1] == "sessions")) r.From = p[1];
                                r.WasExported = p.Length > 2 && p[2] == "1";
                            }
                        }
                        catch { }
                        if (r.DeletedMs <= 0)
                        {
                            // never guessed from the sidecar's time (that is when it was recorded): kept until Peter empties the trash himself
                            r.NoNote = true; r.DeletedMs = Now;
                            bool say; lock (noNoteSaid) say = noNoteSaid.Add(r.Id);
                            if (say) Log.W("library: " + r.Id + " is in the trash without its note - it stays until EMPTY NOW");
                        }
                        list.Add(r);
                    }
            }
            catch (Exception ex) { Log.W("library: could not read the trash (" + ex.Message + ")"); }
            list.Sort(delegate (RaceInfo a, RaceInfo b) { return b.DeletedMs.CompareTo(a.DeletedMs); });
            lock (noNoteSaid) { trashCache = list; trashKey = key; }
            return new List<RaceInfo>(list);
        }
        // the trash's size from the file sizes alone (the deck's storage line: no sidecar is read)
        static long TrashBytesQuick()
        {
            long b = 0;
            try { if (Directory.Exists(TrashDir)) foreach (string f in Directory.GetFiles(TrashDir, "*.mp4")) b += new FileInfo(f).Length; } catch { }
            return b;
        }

        public static int DaysLeft(RaceInfo r) { return r.NoNote ? TrashDays : Math.Min(TrashDays, Math.Max(0, (int)Math.Ceiling(TrashDays - Math.Max(0, Now - r.DeletedMs) / 86400000.0))); }   // a note written in the same millisecond can round later than Now: never 15 days

        // Move one finished session into the trash. "" = done, else why not (RECORDING / BUSY / NOTHING / IN USE / NOT HERE / NO NOTE).
        static string MoveToTrash(string id, out RaceInfo moved)
        {
            moved = null;
            string busy = Recorder.LibBusy(id);
            if (busy.Length > 0) return busy;
            RecSess s = Recorder.LibFind(id);
            if (s == null || s.File.Length == 0 || !File.Exists(s.File)) return "NOTHING";
            // only files of the vault that is active now (2026-10-15/18: a stale list of the other vault deleted four real race videos)
            if (!Recorder.LibInVault(s.File)) { Log.W("library: " + s.Id + " is not in the active vault - not moved"); return "NOT HERE"; }
            RaceInfo r = SessionIndex.From(s, true);
            r.From = s.File.StartsWith(Recorder.LibSavedDir, StringComparison.OrdinalIgnoreCase) ? "saved" : "sessions";
            r.WasExported = r.ExportPath.Length > 0 && File.Exists(r.ExportPath);
            string mp4 = s.File, json = Path.ChangeExtension(mp4, ".json");
            string tMp4 = Path.Combine(TrashDir, s.Id + ".mp4"), tJson = Path.ChangeExtension(tMp4, ".json"), tMark = Path.ChangeExtension(tMp4, ".trash");
            try
            {
                Directory.CreateDirectory(TrashDir);
                foreach (string old in new string[] { tMp4, tJson, tMark }) if (File.Exists(old)) File.Delete(old);
                File.Move(mp4, tMp4);       // same folder tree, same volume: a rename, instant
            }
            catch (Exception ex) { Log.W("library: could not move " + s.Id + " to the trash (" + ex.Message + ")"); return "IN USE"; }
            try { if (File.Exists(json)) File.Move(json, tJson); }
            catch (Exception ex)
            {
                try { File.Move(tMp4, mp4); } catch { }
                Log.W("library: could not move the sidecar of " + s.Id + " to the trash (" + ex.Message + ")"); return "IN USE";
            }
            // the note says when it was deleted; without it the trash could not age it, so no note = no trash (the files go back)
            try { if (TestNoteFails) throw new IOException("test"); File.WriteAllText(tMark, Now.ToString("0", Inv) + "\t" + r.From + "\t" + (r.WasExported ? "1" : "0")); }
            catch (Exception ex)
            {
                try { File.Delete(tMark); } catch { }
                try { if (File.Exists(tJson)) File.Move(tJson, json); } catch { }
                try { File.Move(tMp4, mp4); } catch { }
                Log.W("library: could not write the trash note of " + s.Id + " (" + ex.Message + ") - left where it was"); return "NO NOTE";
            }
            Recorder.LibForget(s);
            try { Pack.Forget(r); } catch { }       // W1-11: its thumbnail and highlights (made again by themselves after an UNDO)
            // the Videos\Paddock copy is the same file (a hard link): it goes too, or the space is never freed
            try { if (r.WasExported) File.Delete(r.ExportPath); } catch (Exception ex) { Log.W("library: could not remove the Videos\\Paddock copy of " + s.Id + " (" + ex.Message + ")"); }
            r.File = tMp4; r.Sidecar = tJson; r.InTrash = true; r.DeletedMs = Now;
            moved = r;
            return "";
        }
        internal static bool TestNoteFails;        // test: the .trash note cannot be written

        public sealed class TrashResult { public string Batch = "", Why = ""; public int Count, Refused; public long Bytes; }

        // DELETE (one press, no "are you sure"): into the trash, UNDO-able for 60 s, gone for good after 14 days. A Kept race CAN be
        // trashed by this explicit press (Peter chose it); nothing automatic ever trashes one.
        public static TrashResult Trash(IList<string> ids)
        {
            TrashResult res = new TrashResult(); List<string> moved = new List<string>();
            lock (gate)
            {
                Batch b = new Batch(); b.Ms = Now; b.Id = "b" + ((long)b.Ms).ToString(Inv) + "-" + (++batchNo).ToString(Inv);
                foreach (string id in ids)
                {
                    if (!IdOk(id)) continue;
                    RaceInfo r; string why = MoveToTrash(id, out r);
                    if (why.Length > 0) { if (res.Why.Length == 0) res.Why = why; res.Refused++; continue; }
                    b.Items.Add(r); res.Count++; res.Bytes += r.Bytes;
                }
                if (b.Items.Count > 0) { batches[b.Id] = b; res.Batch = b.Id; }
                Purge();
                foreach (RaceInfo r in b.Items) moved.Add(r.Id);
            }
            foreach (string id in moved) ShareCancel(id);       // W1-4: a deleted race is never uploaded
            if (res.Count > 0)
            {
                Log.W("library: " + res.Count + " race" + (res.Count == 1 ? "" : "s") + " moved to the trash (" + (res.Bytes / 1048576) + " MB, batch " + res.Batch + ")" + (res.Refused > 0 ? ", " + res.Refused + " not (" + res.Why + ")" : ""));
                Changed();
            }
            return res;
        }

        // the old deck screen's DELETE and /api/rec/delete: the same path, answered in the recorder's old words
        public static string TrashOne(string id)
        {
            TrashResult r = Trash(new string[] { id });
            return r.Count > 0 ? "DELETED" : r.Why.Length > 0 ? r.Why : "NOTHING";
        }

        static void Purge()
        {
            List<string> old = new List<string>();
            foreach (KeyValuePair<string, Batch> kv in batches) if (Now - kv.Value.Ms > 10 * UndoMs) old.Add(kv.Key);
            foreach (string k in old) batches.Remove(k);
        }

        // UNDO: the files back where they were, the Videos\Paddock link back. "" = done; else the plain words for the page.
        public static string Undo(string batch, out int count)
        {
            count = 0; Batch b;
            lock (gate)
            {
                if (batch == null || !batches.TryGetValue(batch, out b)) return "Nothing to undo";
                batches.Remove(batch);
                if (Now - b.Ms > UndoMs) { Log.W("library: undo of " + batch + " refused - more than 60 s later"); return "Too late to undo: they stay in the trash for " + TrashDays + " days"; }
                foreach (RaceInfo r in b.Items)
                {
                    // the trash it went to must be the active vault's (the vault switched to the test copy, or back, in between: leave it)
                    if (!Recorder.LibInVault(r.File)) { Log.W("library: undo of " + r.Id + " refused - its trash is not in the active vault"); continue; }
                    string dir = r.From == "saved" ? Recorder.LibSavedDir : Recorder.LibSessDir;
                    string mp4 = Path.Combine(dir, r.Id + ".mp4"), json = Path.ChangeExtension(mp4, ".json");
                    string tMp4 = r.File, tJson = Path.ChangeExtension(tMp4, ".json"), tMark = Path.ChangeExtension(tMp4, ".trash");
                    try
                    {
                        if (!File.Exists(tMp4)) continue;
                        Directory.CreateDirectory(dir);
                        File.Move(tMp4, mp4);
                    }
                    catch (Exception ex) { Log.W("library: could not put " + r.Id + " back (" + ex.Message + ")"); continue; }
                    try { if (TestUndoJsonFails) throw new IOException("test"); if (File.Exists(tJson)) File.Move(tJson, json); }
                    catch (Exception ex)
                    {
                        // a video without its sidecar is listed nowhere: it goes back into the trash with its sidecar and note
                        try { File.Move(mp4, tMp4); } catch { }
                        Log.W("library: could not put the sidecar of " + r.Id + " back (" + ex.Message + ") - it stays in the trash"); continue;
                    }
                    try { File.Delete(tMark); } catch { }
                    RecSess s = Recorder.LibRead(json);
                    if (s == null) continue;
                    Recorder.LibPut(s);
                    if (r.WasExported) { string p; Recorder.Export(r.Id, out p); }
                    count++;
                }
            }
            if (count == 0) return "Nothing to undo";
            Log.W("library: undo " + batch + " - " + count + " race" + (count == 1 ? "" : "s") + " back");
            Changed();
            return "";
        }
        internal static bool TestUndoJsonFails;    // test: the sidecar cannot be moved back

        // for good: the video, its sidecar, the trash note and the Videos\Paddock link. true when the video is gone.
        static bool Erase(RaceInfo r)
        {
            try { if (r.ExportPath.Length > 0 && File.Exists(r.ExportPath)) File.Delete(r.ExportPath); } catch { }
            try { if (File.Exists(r.File)) File.Delete(r.File); } catch (Exception ex) { Log.W("library: could not delete " + r.Id + " (" + ex.Message + ")"); return false; }
            if (File.Exists(r.File)) return false;
            try { if (File.Exists(r.Sidecar)) File.Delete(r.Sidecar); } catch { }
            try { string mk = Path.ChangeExtension(r.File, ".trash"); if (File.Exists(mk)) File.Delete(mk); } catch { }
            try { File.Delete(ThumbPath(r.Id, false)); File.Delete(ThumbPath(r.Id, true)); } catch { }
            try { Commentary.Forget(r.Id); } catch { }        // W1-6: its commentary goes with it
            return true;
        }

        // the trash: items older than 14 days (all = EMPTY NOW). Runs on the Jobs worker; stops when a session starts.
        // An item without its note is emptied only by EMPTY NOW.
        internal static int Empty(bool all, out long bytes)
        {
            int n = 0; bytes = 0;
            lock (gate)
            {
                List<RaceInfo> list = TrashList();
                list.Sort(delegate (RaceInfo a, RaceInfo b) { return a.DeletedMs.CompareTo(b.DeletedMs); });
                foreach (RaceInfo r in list)
                {
                    if (!all && (r.NoNote || Now - r.DeletedMs < TrashDays * 86400000.0)) continue;
                    if (!Recorder.LibInVault(r.File)) continue;
                    if (Jobs.ShouldYield) { Jobs.Again(all ? "empty the trash" : "library empty old trash", delegate { long b2; Empty(all, out b2); }); break; }
                    if (Erase(r)) { n++; bytes += r.Bytes; }
                }
            }
            if (n > 0) { Log.W("library: trash emptied - " + n + " race" + (n == 1 ? "" : "s") + " deleted for good (" + (bytes / 1048576) + " MB freed)"); Changed(); }
            return n;
        }
        public static bool EmptyTrash() { return Jobs.Run("library empty old trash", delegate { long b; Empty(false, out b); }, true); }
        public static bool EmptyTrashNow() { return Jobs.Run("empty the trash", delegate { long b; Empty(true, out b); }, true); }

        // the race's share state: YouTube's record when it has one; before that, "queued" from the SHARE press while the cut is made
        // (pendingShare), or the plain reason a cut failed
        static string StateJson(string id) { bool cutting; return StateJson(id, out cutting); }
        static string StateJson(string id, out bool cutting)
        {
            cutting = false;
            Func<string, string> h = ShareState;
            string j = "";
            if (h != null) { try { j = (h(id) ?? "").Trim(); } catch { j = ""; } }
            if (!(j.StartsWith("{") && j.EndsWith("}"))) j = "{\"kind\":\"none\"}";
            if (Regex.IsMatch(j, "\"kind\"\\s*:\\s*\"none\""))
                lock (shareGate)
                {
                    if (pendingShare.Contains(id)) { cutting = true; return "{\"kind\":\"queued\",\"pct\":0}"; }
                    string err; if (cutFailed.TryGetValue(id, out err)) return "{\"kind\":\"failed\",\"error\":" + Json_.S(err) + "}";
                }
            return j;
        }

        // ---- W32-B: ONE word for the share state, from here; the RACES page, the deck's RACES screen and the voice show it as it comes ----
        // (findings-pass-28 items 2, 3, 5). Caps, the middle dot, no sentence. Nothing else in Paddock spells these words.
        public const string WordSignIn = "SIGN IN", WordNotShared = "NOT SHARED", WordPreparing = "PREPARING", WordWaiting = "WAITING",
                            WordOnYouTube = "ON YOUTUBE", WordFailed = "SHARE FAILED", WordMaking = "HIGHLIGHTS \u00B7 MAKING", WordHighlights = "HIGHLIGHTS",
                            WordFileGone = "FILE GONE", WordRejected = "REJECTED", WordLost = "LOST", WordUnconfirmed = "UNCONFIRMED", WordQuota = "QUOTA";      // W35-C: why a share failed, one word per Halt
        public const double HlMinSec = 30, HlMakingMs = 10 * 60000;      // no reel under 30 s; a race that ended in the last 10 minutes has its reel coming
        const string Mid = " \u00B7 ";

        static string JStr(string j, string key)
        {
            Match m = Regex.Match(j ?? "", "\"" + key + "\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"");
            return m.Success ? m.Groups[1].Value.Replace("\\\"", "\"").Replace("\\\\", "\\") : "";
        }
        // W35-C: each Halt message (youtube.cs) has ONE fixed word; a message nothing matches gets none (never the first word of a sentence)
        static string FailWord(string err)
        {
            string e = err ?? "";
            if (Regex.IsMatch(e, "race video file (is gone|is empty|got shorter)", RegexOptions.IgnoreCase)) return WordFileGone;
            if (Regex.IsMatch(e, "YouTube (rejected|deleted) the video", RegexOptions.IgnoreCase)) return WordRejected;
            if (Regex.IsMatch(e, "kept losing the upload", RegexOptions.IgnoreCase)) return WordLost;
            if (Regex.IsMatch(e, "did not (say its address|confirm it)", RegexOptions.IgnoreCase)) return WordUnconfirmed;
            if (Regex.IsMatch(e, "upload limit|daily limit|quota", RegexOptions.IgnoreCase)) return WordQuota;
            return "";
        }
        // 9 AM, 12 PM: the hour the daily-limit hold ends (YouTube's retry time; 9 AM when it is not known yet)
        static string HourWord(DateTime retry)
        {
            int h = retry == DateTime.MinValue ? 9 : retry.Hour;
            return (h % 12 == 0 ? 12 : h % 12).ToString(Inv) + (h < 12 ? " AM" : " PM");
        }
        // the word for one share state ({"kind":..}), a race or its highlights. cutting = the second copy is being cut (the press has no YouTube
        // record yet); signedIn only matters for a race nothing was pressed on.
        internal static string ShareWordOf(string state, bool cutting, bool signedIn, DateTime retry)
        {
            string kind = JStr(state, "kind"), err = JStr(state, "error");
            switch (kind)
            {
                case "shared": return WordOnYouTube + Mid + (JStr(state, "privacy") == "public" ? "PUBLIC" : "PRIVATE");
                case "sharing":
                    { Match m = Regex.Match(state ?? "", "\"pct\"\\s*:\\s*(\\d+)"); return "SHARING " + (m.Success ? int.Parse(m.Groups[1].Value, Inv) : 0).ToString(Inv) + " %"; }
                case "queued":
                    if (cutting) return WordPreparing;
                    if (Regex.IsMatch(err, "daily limit|upload limit", RegexOptions.IgnoreCase)) return WordWaiting + Mid + HourWord(retry);
                    if (Regex.IsMatch(err, "no internet", RegexOptions.IgnoreCase)) return WordWaiting + Mid + "NO INTERNET";
                    return WordWaiting;
                case "offline": return WordWaiting + Mid + "NO INTERNET";
                case "failed": { string w = FailWord(err); return WordFailed + (w.Length > 0 ? Mid + w : ""); }
                case "signin": return WordSignIn;
            }
            return signedIn ? WordNotShared : WordSignIn;
        }
        // the highlights word: the reel's length, or MAKING for a race that ended in the last 10 minutes with no reel yet, else ""
        internal static string HlWordOf(bool isRace, double sec, double endMs, double nowMs)
        {
            if (!isRace) return "";
            if (sec >= HlMinSec) { int s = (int)Math.Round(sec); return WordHighlights + " " + TimeFmt.Clock(s); }   // T3: the one clock format (timefmt.cs), not a hand-made m:ss
            if (sec <= 0 && nowMs - endMs >= 0 && nowMs - endMs <= HlMakingMs) return WordMaking;
            return "";
        }
        static string WordFor(string id, string state, bool cutting)
        {
            DateTime retry = DateTime.MinValue;
            if (JStr(state, "kind") == "queued" && !cutting) { try { retry = IRDash.YouTube.RetryAt(id); } catch { } }
            return ShareWordOf(state, cutting, SignedIn(), retry);
        }

        public sealed class FreeResult { public int Count; public long Bytes; public string Say = ""; }

        // FREE UP SPACE: delete for good the oldest races already on YouTube ("shared"), oldest first, until the recorder's 50 GB floor is free again.
        // Never a race that is not shared (or still sharing, or failed), never one Peter kept by a press. A race kept by AutoKeep may go
        // once it is on YouTube. Measured again after every file.
        public static FreeResult FreeUpSpace()
        {
            FreeResult res = new FreeResult();
            if (ShareState == null) { res.Say = "Nothing freed \u00B7 YouTube status of the races unknown"; return res; }
            lock (gate)
            {
                long[] d = Measure(); long target = LowBytes;
                if (d[0] >= target) { res.Say = "Nothing to free: " + (d[0] / Gb).ToString("0", Inv) + " GB is free"; return res; }
                List<RaceInfo> all = SessionIndex.All(true);
                all.Sort(delegate (RaceInfo a, RaceInfo b) { return a.StartMs.CompareTo(b.StartMs); });
                foreach (RaceInfo r in all)
                {
                    if (FreeNow() >= target) break;
                    if (r.Kept || r.Busy || Kind(r.Id) != "shared" || Recorder.LibBusy(r.Id).Length > 0) continue;
                    if (!Recorder.LibInVault(r.File)) { Log.W("library: free up space - " + r.Id + " is not in the active vault, left alone"); continue; }
                    RecSess s = Recorder.LibFind(r.Id); if (s == null) continue;
                    long before = FreeNow();
                    if (!Erase(r)) break;          // a locked file: stop rather than spin
                    Recorder.LibForget(s);
                    res.Count++; res.Bytes += r.Bytes;
                    Log.W("library: free up space - deleted the shared race " + r.Id + " (" + (r.Bytes / 1048576) + " MB)");
                    if (FreeNow() - before < r.Bytes / 2) { Log.W("library: free space did not come back after deleting " + r.Id + " - stopping"); break; }
                }
            }
            if (res.Count > 0) Changed();
            res.Say = res.Count == 0 ? "Nothing to free: no race on YouTube can go"
                : "Freed " + Size(res.Bytes) + ": " + res.Count + " shared race" + (res.Count == 1 ? "" : "s");
            return res;
        }

        // ---------------- retention (replaces the recorder's last-8 / 60 GB rule for finished sessions) ----------------
        // practice and qualifying (by their type; not Kept or kept by AutoKeep) -> the trash after 14 days; races, and sessions of unknown
        // type, never go by themselves; the trash empties after 14 days. A blip (under 90 s, no lap, not a recovered session) is deleted
        // after 10 minutes, as before. Below the recorder's hard floor (50 GB) the trash empties early, then the oldest unkept
        // practice/qualifying are deleted, one at a time with a re-measure (2026-10-17: measuring once before deleting picked EVERY
        // session because the free space had not changed yet). Nothing being uploaded is touched. Runs as Jobs.Routine, never in a session.
        internal static void Tidy()
        {
            try
            {
                double now = Now; bool changed = false;
                lock (gate)
                {
                    foreach (RecSess s in Recorder.LibFinished())
                    {
                        if (Jobs.ShouldYield) return;
                        if (s.Saved || s.Saving || s.SaveWhenDone || !Recorder.LibInVault(s.File) || Recorder.LibBusy(s.Id).Length > 0 || Uploading(s.Id)) continue;
                        bool blip = !s.Recovered && s.Duration > 0 && s.Duration < 90 && s.LapRows.Count == 0 && now - s.Created > 600000;
                        if (blip)
                        {
                            RaceInfo r = SessionIndex.From(s, true);
                            if (Erase(r)) { Recorder.LibForget(s); changed = true; Log.W("library: removed the blip " + s.Id + " (" + s.Duration.ToString("0", Inv) + " s, no lap)"); }
                            continue;
                        }
                        if (!SessionIndex.PracticeOrQualify(s.Type, s.Recovered) || now - s.StartMs < PracticeDays * 86400000.0) continue;
                        RaceInfo moved; if (MoveToTrash(s.Id, out moved) == "") { changed = true; Log.W("library: " + s.Type + " " + s.Id + " is " + PracticeDays + " days old - moved to the trash (" + TrashDays + " more days to bring it back)"); }
                    }
                }
                if (Jobs.ShouldYield) return;
                long freed; if (Empty(false, out freed) > 0) changed = true;
                if (Floor()) changed = true;
                TidyCuts();
                if (changed) Changed();
            }
            catch (Exception ex) { Log.W("library: tidy: " + ex.Message); }
        }

        // O1 (seen live 2026-12-03 21:00): HOME's MY RACES listed "SESSION 0 LAPS · 20:37" and RACES "P12 /12 = 0x BEST –" cards for blips
        // written before the recorder dropped them itself. At irdash start-up (on the Jobs queue, so never in a session) every finished
        // session under 90 s with no counted lap goes to the trash (14 days to bring it back), with one log line naming how many.
        // A session with a counted lap keeps its card, result or not; kept, saved, recovered, busy or uploading ones are never touched.
        internal static bool IsOldBlip(RecSess s)
        {
            if (s.Saved || s.Saving || s.SaveWhenDone || s.PeterKept || s.Recovered) return false;
            int counted = 0; foreach (double[] r in s.LapRows) if (r.Length > 3 && r[0] >= 1 && r[3] != 0) counted++;
            return Recorder.IsBlip(s.Duration, counted, false, false);
        }
        internal static int PurgeBlips()
        {
            int n = 0;
            try
            {
                lock (gate)
                {
                    foreach (RecSess s in Recorder.LibFinished())
                    {
                        if (Jobs.ShouldYield) break;
                        if (!IsOldBlip(s) || !Recorder.LibInVault(s.File) || Recorder.LibBusy(s.Id).Length > 0 || Uploading(s.Id)) continue;
                        RaceInfo moved; if (MoveToTrash(s.Id, out moved) == "") n++;
                    }
                }
                if (n > 0) { Log.W("library: " + n + " blip" + (n == 1 ? "" : "s") + " (under 90 s, no counted lap) moved to the trash at start-up"); Changed(); }
            }
            catch (Exception ex) { Log.W("library: blips: " + ex.Message); }
            return n;
        }

        static bool Floor()
        {
            long min = (long)(Recorder.LibMinFreeGb * Gb);
            if (FreeNow() >= min) return false;
            bool any = false;
            lock (gate)
            {
                // 1. the trash, oldest first (an item without its note too: the disk is full, and it was deleted on purpose)
                List<RaceInfo> trash = TrashList();
                trash.Sort(delegate (RaceInfo a, RaceInfo b) { return a.DeletedMs.CompareTo(b.DeletedMs); });
                foreach (RaceInfo r in trash)
                {
                    if (FreeNow() >= min || Jobs.ShouldYield) return any;
                    if (!Recorder.LibInVault(r.File)) continue;
                    long before = FreeNow();
                    if (!Erase(r)) break;
                    any = true; Log.W("library: the disk is nearly full - emptied " + r.Id + " from the trash early");
                    if (FreeNow() - before < r.Bytes / 2) { Log.W("library: free space did not come back - stopping the clean-up"); return any; }
                }
                // 2. the oldest unkept practice / qualifying, one at a time (never a race or an unknown type, never kept, never one written in
                // the last 10 minutes, never one being uploaded)
                for (int guard = 0; guard < 1000 && FreeNow() < min && !Jobs.ShouldYield; guard++)
                {
                    RecSess victim = null; double now = Now;
                    foreach (RecSess s in Recorder.LibFinished())
                        if (!s.Saved && !s.Saving && !s.SaveWhenDone && SessionIndex.PracticeOrQualify(s.Type, s.Recovered) && Recorder.LibInVault(s.File) && now - s.Created > 600000 && Recorder.LibBusy(s.Id).Length == 0 && !Uploading(s.Id) && (victim == null || s.StartMs < victim.StartMs)) victim = s;
                    if (victim == null) break;
                    RaceInfo r = SessionIndex.From(victim, true);
                    long before = FreeNow();
                    if (!Erase(r)) break;
                    Recorder.LibForget(victim); any = true;
                    Log.W("library: the disk is nearly full - deleted the practice/qualifying " + victim.Id + " (" + (r.Bytes / 1048576) + " MB)");
                    if (FreeNow() - before < r.Bytes / 2) { Log.W("library: free space did not come back after " + victim.Id + " - stopping the clean-up"); break; }
                }
            }
            return any;
        }

        // ---------------- thumbnails: one ffmpeg run per race, between sessions, newest first ----------------
        static readonly HashSet<string> thumbFailed = new HashSet<string>();
        public static bool HasThumb(string id) { return File.Exists(ThumbPath(id, false)) && File.Exists(ThumbPath(id, true)); }
        static bool ThumbsMissing()
        {
            foreach (RecSess s in Recorder.LibFinished())
                if (s.File.Length > 0 && !HasThumb(s.Id)) { lock (thumbFailed) if (!thumbFailed.Contains(s.Id)) return true; }
            return PacksMissing(SessionIndex.All());      // W1-11: the newest races' YouTube pack goes in the same job
        }
        public static bool QueueThumbs() { return Jobs.Run("race thumbnails", delegate { Thumbs(); }, true); }

        internal static int Thumbs()
        {
            int made = 0;
            if (!Recorder.Mock && !File.Exists(Recorder.LibFfmpegPath)) { RigState.LogOnce("library thumbs ffmpeg", "library: no ffmpeg (vault\\bin) - race thumbnails wait"); return 0; }
            List<RaceInfo> all = SessionIndex.All();
            bool yielded = false;
            for (int i = 0; i < all.Count; i++)
            {
                RaceInfo r = all[i];
                if (HasThumb(r.Id)) continue;
                lock (thumbFailed) if (thumbFailed.Contains(r.Id)) continue;
                if (Jobs.ShouldYield) { Jobs.Again("race thumbnails", delegate { Thumbs(); }); yielded = true; break; }
                if (MakeThumb(r)) made++;
                else if (Jobs.ShouldYield) { Jobs.Again("race thumbnails", delegate { Thumbs(); }); yielded = true; break; }     // ffmpeg was stopped for a session: not a failure
                else lock (thumbFailed) thumbFailed.Add(r.Id);
                Action<string> after = AfterThumb; if (after != null) after(r.Id);
            }
            if (made > 0) { Log.W("library: " + made + " race thumbnail" + (made == 1 ? "" : "s") + " made"); Changed(); }
            // W1-11: then the YouTube pack of the newest races (thumbnail 1280 x 720 + highlights), never while a session is on
            if (!yielded && !Packs(all)) Jobs.Again("race thumbnails", delegate { Thumbs(); });
            return made;
        }

        static bool MakeThumb(RaceInfo r)
        {
            try
            {
                Directory.CreateDirectory(ThumbDir);
                double at = 60;
                foreach (RaceMarker m in r.Markers) if (m.Kind == "start") { at = m.Sec + 60; break; }
                if (r.Sec > 0 && at > r.Sec - 2) at = Math.Max(0, r.Sec / 2);      // a short session: the middle of it
                string big = ThumbPath(r.Id, false), small = ThumbPath(r.Id, true);
                string tb = Path.Combine(ThumbDir, "race-" + r.Id + ".part.jpg"), ts = Path.Combine(ThumbDir, "race-" + r.Id + "-144.part.jpg");
                string args = "-v error -y -ss " + at.ToString("0.000", Inv) + " -i \"" + r.File + "\" -filter_complex \"[0:v]split=2[a][b];[a]scale=600:-1[o1];[b]scale=144:144:force_original_aspect_ratio=increase,crop=144:144[o2]\"" +
                              " -map \"[o1]\" -frames:v 1 -q:v 3 \"" + tb + "\" -map \"[o2]\" -frames:v 1 -q:v 3 \"" + ts + "\"";
                LastThumbArgs = args;
                string err; int rc = Recorder.LibFfmpeg(args, 60000, out err);
                if (rc != 0 || !File.Exists(tb) || !File.Exists(ts))
                {
                    try { File.Delete(tb); File.Delete(ts); } catch { }
                    if (rc != -1) Log.W("library: no thumbnail for " + r.Id + " (ffmpeg " + rc + ": " + (err ?? "").Trim() + ")");
                    return false;
                }
                if (File.Exists(big)) File.Delete(big); File.Move(tb, big);
                if (File.Exists(small)) File.Delete(small); File.Move(ts, small);
                return true;
            }
            catch (Exception ex) { Log.W("library: thumbnail of " + r.Id + ": " + ex.Message); return false; }
        }
        internal static string LastThumbArgs = "";

        // GET /api/library/thumb?id=&w=600|144: the JPEG, null = not made yet (404)
        public static byte[] Thumb(string id, string w)
        {
            if (!IdOk(id)) return null;
            string f = ThumbPath(id, w == "144");
            try { return File.Exists(f) ? File.ReadAllBytes(f) : null; } catch { return null; }
        }

        // ---------------- storage ----------------
        public sealed class Store { public long Used, Free, Total, Trash; public int MoreRaces, Segments; public bool LowSpace; }     // Segments: W32-C, races kept as segments for lack of disk
        public static Store Storage() { List<RaceInfo> t = TrashList(); long b = 0; foreach (RaceInfo r in t) b += r.Bytes; return Storage(SessionIndex.All(), b); }
        static Store Storage(List<RaceInfo> races, long trashBytes)
        {
            Store st = new Store();
            long[] d = Measure(); st.Free = d[0]; st.Total = d[1];
            long raceBytes = 0; int raceCount = 0;
            foreach (RaceInfo r in races) { st.Used += r.Bytes; if (r.IsRace && r.Bytes > 0) { raceBytes += r.Bytes; raceCount++; } if (r.IsRace) { try { st.Used += Pack.Bytes(r); } catch { } } }   // W1-11: + its highlights
            st.Used += CutBytes();       // W1-4: the YouTube cuts waiting in vault\cuts take space too
            try { st.Used += Commentary.Bytes(); } catch { }      // W1-6: and the commentary videos
            st.Trash = trashBytes;
            double avg = raceCount > 0 ? (double)raceBytes / raceCount : DefaultRaceBytes;
            st.MoreRaces = (int)Math.Max(0, Math.Floor(st.Free / avg));
            st.LowSpace = st.Total > 0 && st.Free < LowBytes;
            st.Segments = Recorder.LibHeldForDisk();
            return st;
        }
        static string GbOf(long b) { return Math.Round(b / Gb, MidpointRounding.AwayFromZero).ToString("0", Inv); }   // half a GB in the trash shows as 1, not 0
        static string Size(long b) { return b < Gb ? Math.Max(1, Math.Round(b / 1048576.0)).ToString("0", Inv) + " MB" : (b / Gb).ToString("0", Inv) + " GB"; }
        static string StoreJson(Store st)
        {
            return "{\"usedGb\":" + GbOf(st.Used) + ",\"freeGb\":" + GbOf(st.Free) + ",\"trashGb\":" + GbOf(st.Trash) +
                   ",\"moreRaces\":" + st.MoreRaces.ToString(Inv) + ",\"lowSpace\":" + (st.LowSpace ? "true" : "false") + ",\"segments\":" + st.Segments.ToString(Inv) + "}";
        }

        // ---------------- JSON ----------------
        static string N(double v, string f) { return double.IsNaN(v) || double.IsInfinity(v) ? "0" : v.ToString(f, Inv); }
        static string B(bool b) { return b ? "true" : "false"; }

        // the facts of one race both lists share
        static string RaceFacts(RaceInfo r)
        {
            return "\"id\":" + Json_.S(r.Id) + ",\"track\":" + Json_.S(r.Track) + ",\"config\":" + Json_.S(r.Config) + ",\"car\":" + Json_.S(r.Car) + ",\"type\":" + Json_.S(r.Type) +
                   ",\"isRace\":" + B(r.IsRace) + ",\"startMs\":" + N(r.StartMs, "0") + ",\"sec\":" + N(Math.Round(r.Sec), "0") + ",\"laps\":" + r.Laps + ",\"counted\":" + r.Counted +
                   (r.Laps > 0 ? ",\"cleanLaps\":" + r.Counted + ",\"totalLaps\":" + r.Laps : "") +      // W17-F: the page's CLEAN 18/21
                   ",\"best\":" + (r.Best > 0 ? N(r.Best, "0.000") : "0") + ",\"fastest\":" + (r.Fastest > 0 ? N(r.Fastest, "0.000") : "0") + ",\"bestLap\":" + r.BestLap + ",\"mb\":" + N(Math.Round(r.MB), "0") +
                   // W14-D: kept = kept for good (vault\saved), the same word as the recorder's log ("kept for good by itself", "kept by
                   // Peter's press"); keptBy says which: "peter" (his SAVE press) or "auto" (a race of 5 minutes or more), "" = not kept
                   ",\"kept\":" + B(r.Saved) + ",\"keptBy\":" + Json_.S(r.Saved ? (r.Kept ? "peter" : "auto") : "") +
                   ",\"start\":" + r.Start + ",\"finish\":" + r.Finish + ",\"field\":" + r.Field +
                   ",\"inc\":" + (r.Inc >= 0 ? r.Inc.ToString(Inv) : "null") + ",\"pb\":" + (r.Pb > 0 ? N(r.Pb, "0.000") : "0") + ",\"pbNew\":" + B(r.PbNew) +
                   ",\"ir\":" + (double.IsNaN(r.Ir) ? "null" : N(Math.Round(r.Ir), "0")) +
                   ",\"thumb\":" + B(HasThumb(r.Id)) + ShareJson(r) + ",\"talk\":" + Commentary.StateJson(r.Id) + PaceJson(r.StartMs) + KindJson(r.IsRace ? r.StartMs : 0);
        }

        // W11-E: how he paced against the field in this race, from the review cache (dash\data\review\<ibt>.json: session.date = the
        // sim's start in ms, race.pace {mine, field} = average clean-ish lap, his and the field's). Joined by start time within two
        // minutes; no match (or a pace without both numbers) = no key. Read here, never through review.cs (its cache layout only).
        // The small answer is kept per folder state (file count + newest write), so the 10 s deck asks cost nothing.
        sealed class PaceRow { public double Date, Mine, Field, Median; public bool HasPace, HasKind, Official, Ai; public int Sof; public string Series = ""; }      // Median 0 = none (W17-F); W46-C: the kind of race from its result
        static readonly object paceGate = new object();
        static string paceSig = "";
        static List<PaceRow> paceRows = new List<PaceRow>();
        internal static string PaceJson(double startMs)
        {
            try
            {
                if (startMs <= 0) return "";
                List<PaceRow> rows = PaceRows();
                PaceRow best = null; double bd = 120000.0 + 1;
                foreach (PaceRow p in rows) { double d = Math.Abs(p.Date - startMs); if (p.HasPace && d <= 120000.0 && d < bd) { best = p; bd = d; } }
                if (best == null) return "";
                return ",\"pace\":{\"mine\":" + best.Mine.ToString("0.000", Inv) + ",\"field\":" + best.Field.ToString("0.000", Inv) +
                       ",\"median\":" + (best.Median > 0 ? best.Median.ToString("0.000", Inv) : "null") + "}";
            }
            catch { return ""; }
        }
        // W46-C: what kind of race it was, from the same review cache row as the pace (joined by start time within two minutes):
        // ,"official":true,"ai":false,"sof":1450,"series":"GR86 CUP"; no row (no review yet, or one from before W46) = no keys
        static PaceRow FindKind(double startMs)
        {
            try
            {
                if (startMs <= 0) return null;
                PaceRow best = null; double bd = 120000.0 + 1;
                foreach (PaceRow p in PaceRows()) { double d = Math.Abs(p.Date - startMs); if (p.HasKind && d <= 120000.0 && d < bd) { best = p; bd = d; } }
                return best;
            }
            catch { return null; }
        }
        internal static string KindJson(double startMs)
        {
            try
            {
                PaceRow best = FindKind(startMs);
                if (best == null) return "";
                return ",\"official\":" + B(best.Official) + ",\"ai\":" + B(best.Ai) + ",\"sof\":" + (best.Official && best.Sof > 0 ? best.Sof.ToString(Inv) : "0") + ",\"series\":" + Json_.S(best.Official ? best.Series : "");
            }
            catch { return ""; }
        }
        // W17-F: his median clean lap from the cache row's own laps ({"n":..,"time":..,"counted":true,..}); the row has no median field.
        // 0 = no clean lap.
        internal static double MedianClean(string rowJson)
        {
            List<double> t = new List<double>();
            foreach (Match m in Regex.Matches(rowJson, "\\{\"n\":\\d+,\"time\":(-?[0-9.]+),\"counted\":true"))
            { double v = double.Parse(m.Groups[1].Value, Inv); if (v > 0) t.Add(v); }
            if (t.Count == 0) return 0;
            t.Sort(); int h = t.Count / 2;
            return t.Count % 2 == 1 ? t[h] : (t[h - 1] + t[h]) / 2.0;
        }
        static List<PaceRow> PaceRows()
        {
            string dir = Review.Dir;
            if (!Directory.Exists(dir)) return new List<PaceRow>();
            string[] files = Directory.GetFiles(dir, "*.json");
            long newest = 0; int n = 0;
            foreach (string f in files) { if (f.EndsWith(".corners.json", StringComparison.OrdinalIgnoreCase)) continue; n++; long t = File.GetLastWriteTimeUtc(f).Ticks; if (t > newest) newest = t; }
            string sig = dir + "|" + n + "|" + newest;
            lock (paceGate)
            {
                if (sig == paceSig) return paceRows;
                List<PaceRow> rows = new List<PaceRow>();
                foreach (string f in files)
                {
                    if (f.EndsWith(".corners.json", StringComparison.OrdinalIgnoreCase)) continue;
                    try
                    {
                        string t = File.ReadAllText(f, Encoding.UTF8);
                        Match d = Regex.Match(t, "\"date\"\\s*:\\s*(\\d+)");
                        Match p = Regex.Match(t, "\"pace\"\\s*:\\s*\\{\\s*\"mine\"\\s*:\\s*(-?[0-9.]+)\\s*,\\s*\"field\"\\s*:\\s*(-?[0-9.]+)");
                        // W46-C: the result's kind (review.cs AppendResult): official, AI cars, the strength of field, the series label
                        Match k = Regex.Match(t, "\"official\":(true|false),\"ai\":(true|false),\"sof\":(null|\\d+),\"series\":\"([^\"\\\\]*)\"");
                        if (!d.Success || (!p.Success && !k.Success)) continue;
                        PaceRow row = new PaceRow();
                        row.Date = double.Parse(d.Groups[1].Value, Inv);
                        if (p.Success) { row.Mine = double.Parse(p.Groups[1].Value, Inv); row.Field = double.Parse(p.Groups[2].Value, Inv); row.Median = MedianClean(t); row.HasPace = row.Mine > 0 && row.Field > 0; }
                        if (k.Success) { row.HasKind = true; row.Official = k.Groups[1].Value == "true"; row.Ai = k.Groups[2].Value == "true"; row.Sof = k.Groups[3].Value == "null" ? 0 : int.Parse(k.Groups[3].Value, Inv); row.Series = k.Groups[4].Value; }
                        if (row.HasPace || row.HasKind) rows.Add(row);
                    }
                    catch { }
                }
                paceRows = rows; paceSig = sig;
                return rows;
            }
        }

        // W1-11: the HIGHLIGHTS card under a race: its length and its own YouTube state (null = no highlights yet)
        static string HlJson(RaceInfo r, double sec)
        {
            if (!r.IsRace || sec <= 0) return "null";
            string st = "{\"kind\":\"none\"}";
            Func<string, string> h = ShareState;
            if (h != null) { try { string j = (h(r.Id + ":h") ?? "").Trim(); if (j.StartsWith("{")) st = j; } catch { } }
            return "{\"sec\":" + N(Math.Round(sec), "0") + ",\"state\":" + st + ",\"shareWord\":" + Json_.S(WordFor(r.Id + ":h", st, false)) + "}";
        }
        // W32-B: the race's state, its one word, the highlights card and its word (shareWord / hlWord: the words every screen shows)
        static string ShareJson(RaceInfo r)
        {
            bool cutting; string st = StateJson(r.Id, out cutting);
            double sec = 0; if (r.IsRace) { try { sec = Pack.HlSec(r); } catch { } }
            string tw = "", ts = ""; Func<string, string> h = ShareState;     // the talk-over video's own word (its row and the deck's TALK key)
            if (h != null) { try { ts = (h(r.Id + ":c") ?? "").Trim(); } catch { ts = ""; } }
            if (ts.StartsWith("{") && JStr(ts, "kind").Length > 0 && JStr(ts, "kind") != "none") tw = WordFor(r.Id + ":c", ts, false);
            return ",\"state\":" + st + ",\"shareWord\":" + Json_.S(WordFor(r.Id, st, cutting)) + ",\"talkWord\":" + Json_.S(tw) + ",\"hl\":" + HlJson(r, sec) +
                   ",\"hlWord\":" + Json_.S(HlWordOf(r.IsRace, sec, r.StartMs + r.Sec * 1000.0, Now));
        }

        static string YouTube()
        {
            Func<string> h = YouTubeJson;
            if (h != null) { try { string j = (h() ?? "").Trim(); if (j.StartsWith("{") && j.EndsWith("}")) return j; } catch { } }
            return "{\"signedIn\":false,\"privacy\":\"private\",\"template\":1}";
        }

        // a session under 30 s is not shown (the blips the old list hid too)
        static List<RaceInfo> Shown(List<RaceInfo> all) { List<RaceInfo> r = new List<RaceInfo>(); foreach (RaceInfo x in all) if (x.Sec >= 30) r.Add(x); return r; }

        // GET /api/library: the RACES page (W1-4)
        public static string Json()
        {
            HoldSignedIn();
            try { return JsonBody(); } finally { signedMemo = 0; }
        }
        static string JsonBody()
        {
            List<RaceInfo> all = SessionIndex.All(), trash = TrashList();
            long tb = 0; foreach (RaceInfo r in trash) tb += r.Bytes;
            Store st = Storage(all, tb); string sj = StoreJson(st);
            if (st.LowSpace) sj = sj.Substring(0, sj.Length - 1) + ",\"freeUp\":" + FreeUpJson(all) + "}";      // W1-4: the page's FREE UP SPACE key says what it would delete
            StringBuilder sb = new StringBuilder("{\"simClosedMs\":" + SimClosedMs.ToString(Inv) + ",\"storage\":" + sj + ",\"youtube\":" + YouTube() + ",\"titles\":" + TitlesJson(all) + ",\"races\":[");
            bool first = true;
            foreach (RaceInfo r in Shown(all))
            {
                if (!first) sb.Append(','); first = false;
                sb.Append('{').Append(RaceFacts(r)).Append(",\"markers\":[");
                for (int i = 0; i < r.Markers.Count; i++)
                {
                    RaceMarker m = r.Markers[i]; if (i > 0) sb.Append(',');
                    sb.Append("{\"sec\":" + N(m.Sec, "0.0") + ",\"kind\":" + Json_.S(m.Kind) + ",\"label\":" + Json_.S(m.Label) + "}");
                }
                sb.Append("]}");
            }
            sb.Append("],\"trash\":[");
            for (int i = 0; i < trash.Count; i++)
            {
                RaceInfo r = trash[i]; if (i > 0) sb.Append(',');
                sb.Append("{\"id\":" + Json_.S(r.Id) + ",\"track\":" + Json_.S(r.Track) + ",\"car\":" + Json_.S(r.Car) + ",\"type\":" + Json_.S(r.Type) + ",\"startMs\":" + N(r.StartMs, "0") +
                          ",\"mb\":" + N(Math.Round(r.MB), "0") + ",\"deletedMs\":" + N(r.DeletedMs, "0") + ",\"daysLeft\":" + DaysLeft(r) + "}");
            }
            return sb.Append("]}").ToString();
        }

        // /deck/summary's "races" (asked every 10 s, in a session too): the 40 newest, no markers, no trash list. During a session the list is
        // the cached one, or a light one from the sidecars (never the telemetry folder); the trash is summed from file sizes.
        // min, saved and freeGb stay for the old deck screen until W1-5.
        // W58: when the sim last ended a session or closed (epoch ms, 0 = not since irdash started): the deck offers SHARE LAST RACE only for a race that ended near it
        public static long SimClosedMs;
        public static string DeckJson()
        {
            HoldSignedIn();
            try { return DeckBody(); } finally { signedMemo = 0; }
        }
        static string DeckBody()
        {
            List<RaceInfo> all = SessionIndex.All(RigState.SessionOn);
            Store st = Storage(all, TrashBytesQuick());
            StringBuilder sb = new StringBuilder("{\"simClosedMs\":" + SimClosedMs.ToString(Inv) + ",\"freeGb\":" + GbOf(st.Free) + ",\"storage\":" + StoreJson(st) + ",\"races\":[");
            int n = 0;
            foreach (RaceInfo r in Shown(all))
            {
                if (n == 40) break;
                if (n++ > 0) sb.Append(',');
                sb.Append('{').Append(RaceFacts(r)).Append(",\"min\":" + N(Math.Round(r.Sec / 60.0), "0") + ",\"saved\":" + B(r.Saved) + "}");
            }
            return sb.Append("]}").ToString();
        }

        // ---------------- SHARE TO YOUTUBE (W1-4): cut the out lap off, then hand the cut to YouTube's queue ----------------
        // The press answers at once; each race is one whenFree job (ffmpeg + a long upload never run in a session). From the press until
        // YouTube's own record exists the race says "queued" (pendingShare, kept in vault\cuts\pending.txt so a restart does not lose it).
        // The cut lives in vault\cuts until its upload is shared. Nothing is cut while YouTube is not signed in.
        static readonly object shareGate = new object();
        static readonly HashSet<string> pendingShare = new HashSet<string>();
        static readonly Dictionary<string, string> cutFailed = new Dictionary<string, string>();
        static string CutDir { get { return Path.Combine(Recorder.LibVaultRoot, "cuts"); } }
        static string PendingFile { get { return Path.Combine(CutDir, "pending.txt"); } }
        static string CutPath(string id) { return Path.Combine(CutDir, id + "-cut.mp4"); }
        internal delegate string CutFn(string mp4, string outDir, CutPlan p, out string outPath);
        internal static CutFn CutTool;                      // tests: stands in for Cuts.Run
        internal static Action<string, string, string, string, string, string> Enqueued;   // tests: id, file, title, description, privacy, thumb
        const string MsgAlready = "ON YOUTUBE ALREADY", MsgWaiting = "ALREADY WAITING", MsgCommentary = "TALK FIRST" + Mid + "NO COMMENTARY";

        // W35-C: a list (Json / DeckJson) reads the sign-in once, not once per race per word
        [ThreadStatic] static int signedMemo;       // 0 = not held (a lone call reads), 1 = signed out, 2 = signed in
        internal static int SignedInReads;          // tests: how many real reads
        static bool SignedIn()
        {
            if (signedMemo != 0) return signedMemo == 2;
            SignedInReads++;
            return Regex.IsMatch(YouTube(), "\"signedIn\"\\s*:\\s*true");
        }
        static void HoldSignedIn() { signedMemo = 0; signedMemo = SignedIn() ? 2 : 1; }
        static int TemplateNow() { Match m = Regex.Match(YouTube(), "\"template\"\\s*:\\s*([1-5])"); return m.Success ? int.Parse(m.Groups[1].Value, Inv) : 1; }
        static string PrivacyNow()
        {
            Match m = Regex.Match(YouTube(), "\"privacy\"\\s*:\\s*\"(public|unlisted|private)\"");
            return m.Success ? m.Groups[1].Value : "private";
        }

        // what a title knows about a race. Series: no clean link from a recording to Peter's registered series yet (the schedule in
        // official.cs knows series, not which one a session was), so it stays empty and the templates leave it out. Finish/Start: from
        // the sidecar since W3-3 (the recorder reads iRacing's results); an older sidecar has 0 and the P segments vanish.
        static Facts FactsOf(RaceInfo r)
        {
            Facts f = new Facts();
            f.Car = r.Car ?? ""; f.Track = r.Track ?? ""; f.Config = r.Config ?? ""; f.Series = "";
            // W51: the kind of race and its series from the review cache row of this race (none yet = a plain race to the titles)
            PaceRow kr = r.IsRace ? FindKind(r.StartMs) : null;
            if (kr != null) { f.Official = kr.Official; f.Ai = kr.Ai; f.Sof = kr.Official ? kr.Sof : 0; f.Series = kr.Official ? kr.Series : ""; }
            f.Finish = r.Finish; f.Start = r.Start;
            if (r.StartMs > 0) f.Date = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddMilliseconds(r.StartMs).ToLocalTime();
            return f;
        }

        // the pending presses on disk (temp + move): a restart between the press and YouTube's queue picks them up again (ResumeShares)
        static void SavePending()
        {
            try
            {
                string[] ids; lock (shareGate) { ids = new string[pendingShare.Count]; pendingShare.CopyTo(ids); }
                if (ids.Length == 0) { if (File.Exists(PendingFile)) File.Delete(PendingFile); return; }
                Directory.CreateDirectory(CutDir);
                string tmp = PendingFile + ".tmp";
                File.WriteAllText(tmp, string.Join("\r\n", ids) + "\r\n", new UTF8Encoding(false));
                if (File.Exists(PendingFile)) File.Delete(PendingFile);
                File.Move(tmp, PendingFile);
            }
            catch (Exception ex) { Log.W("library: could not write the share list (" + ex.Message + ")"); }
        }
        internal static int ResumeShares()
        {
            List<string> again = new List<string>();
            try
            {
                if (!File.Exists(PendingFile)) return 0;
                foreach (string raw in File.ReadAllLines(PendingFile))
                {
                    string id = raw.Trim();
                    if (!IdOk(id)) continue;
                    lock (shareGate) { if (!pendingShare.Add(id)) continue; }
                    again.Add(id);
                }
            }
            catch (Exception ex) { Log.W("library: could not read the share list (" + ex.Message + ")"); }
            foreach (string id in again) { string x = id; Jobs.Run("share " + x, delegate { ShareOne(x); }, true); }
            if (again.Count > 0) { Log.W("library: " + Plural(again.Count) + " still to share after a restart"); Changed(); }
            return again.Count;
        }

        public sealed class ShareResult { public int Started, Already, Waiting, Missing, Commentary; public bool SignIn; public string Say = ""; }

        // keys are race ids, or "<id>:c": the race with Peter's commentary (W1-6), a second YouTube video of its own
        public static ShareResult Share(IList<string> keys)
        {
            ShareResult res = new ShareResult();
            List<string> start = new List<string>(), resend = new List<string>(), talk = new List<string>(), hl = new List<string>();
            foreach (string key in keys)
            {
                string id = key; int c = key.IndexOf(':');
                if (c >= 0)
                {
                    id = key.Substring(0, c);
                    if (key.Substring(c + 1) == "h" && IdOk(id))
                    {
                        // W1-11: the highlights clip, a second video of its own ("<id>:h"); the full race stays the default upload
                        string kh = Kind(id + ":h");
                        RaceInfo rh = SessionIndex.Get(id);
                        if (kh == "shared" || kh == "sharing") res.Already++;
                        else if (kh == "queued") res.Waiting++;
                        else if (rh == null || rh.InTrash || Pack.HlSec(rh) <= 0) res.Missing++;
                        else hl.Add(id);
                        continue;
                    }
                    if (key.Substring(c + 1) != "c" || !IdOk(id)) continue;
                    string kc = Kind(id + ":c");
                    if (kc == "shared" || kc == "sharing") res.Already++;
                    else if (kc == "queued") res.Waiting++;
                    else if (!Commentary.Ready(id)) res.Commentary++;
                    else talk.Add(id);
                    continue;
                }
                if (!IdOk(id)) continue;
                RaceInfo r = SessionIndex.Get(id);
                if (r == null || r.InTrash) { res.Missing++; continue; }
                string k = Kind(id);
                if (k == "shared" || k == "sharing") { res.Already++; continue; }
                if (k == "queued") { res.Waiting++; continue; }                 // waiting (or held to the daily limit's retry time): never cut again
                lock (shareGate) { if (pendingShare.Contains(id)) { res.Waiting++; continue; } }
                if (k == "offline" || k == "signin") resend.Add(id); else start.Add(id);
            }
            res.SignIn = !SignedIn();
            if (res.SignIn && start.Count + resend.Count + talk.Count + hl.Count > 0)
            {
                // nothing is cut while YouTube is not signed in (a cut is 1 GB that would only wait): the banner's key comes first
                res.Say = "SIGN IN FIRST";
                return res;
            }
            lock (shareGate) foreach (string id in start) { pendingShare.Add(id); cutFailed.Remove(id); }
            if (start.Count > 0) SavePending();
            foreach (string id in start) { string x = id; Jobs.Run("share " + x, delegate { ShareOne(x); }, true); }
            foreach (string id in resend) ShareAgain(id);
            foreach (string id in talk) { string m; if (ShareCommentary(id, out m)) res.Started++; else if (m == MsgAlready) res.Already++; }
            foreach (string id in hl) { string x = id; Jobs.Run("share " + x + " highlights", delegate { ShareHighlights(x); }, true); res.Started++; }
            if (hl.Count > 0) { Log.W("library: share pressed for the highlights of " + string.Join(", ", hl.ToArray())); Changed(); }
            res.Started += start.Count + resend.Count;
            if (talk.Count > 0) Changed();
            if (hl.Count > 0 && start.Count + resend.Count + talk.Count == 0) { res.Say = "SHARING HIGHLIGHTS"; return res; }
            if (start.Count + resend.Count > 0) { Log.W("library: share pressed for " + Plural(res.Started) + " (" + string.Join(", ", start.ToArray()) + (resend.Count > 0 ? (start.Count > 0 ? ", " : "") + string.Join(", ", resend.ToArray()) : "") + ")"); Changed(); }
            res.Say = res.Started > 0 && start.Count + resend.Count == 0 ? "SHARING" + Mid + "COMMENTARY"
                : res.Started > 0 ? "SHARING " + res.Started + (res.Already > 0 ? Mid + res.Already + " ON YOUTUBE" : "")
                : res.Waiting > 0 ? MsgWaiting
                : res.Already > 0 ? MsgAlready
                : res.Commentary > 0 ? MsgCommentary
                : "NOTHING TO SHARE";
            return res;
        }

        // a race YouTube holds for a sign-in or the internet: a press tries it now with the cut it already has (or cuts again if it is gone)
        static void ShareAgain(string id)
        {
            string cut = CutPath(id);
            RaceInfo r = SessionIndex.Get(id);
            if (r == null) return;
            if (!File.Exists(cut))
            {
                lock (shareGate) { pendingShare.Add(id); cutFailed.Remove(id); }
                SavePending();
                Jobs.Run("share " + id, delegate { ShareOne(id); }, true);
                return;
            }
            string title, desc; List<string> tags; Facts fx; Words(r, true, out title, out desc, out tags, out fx);
            string thumb = ThumbFor(r);
            Action<string, string, string, string, string, string> seen = Enqueued; if (seen != null) seen(id, cut, title, desc, PrivacyNow(), thumb);
            string m; IRDash.YouTube.Enqueue(id, cut, title, desc, PrivacyNow(), thumb, tags, out m);
        }

        // W1-6: the race with Peter's voice over it goes up as a second video "... (with commentary)" (never in place of the first: YouTube
        // cannot swap a video's file). Its record in YouTube's queue is "<id>:c", so "never twice" holds for it on its own. No cut needed:
        // the commentary video is already the cut with the new sound.
        static bool ShareCommentary(string id, out string m)
        {
            m = "";
            RaceInfo r = SessionIndex.Get(id);
            string file = Commentary.VideoPath(id);
            if (r == null || r.InTrash || !File.Exists(file)) { m = MsgCommentary; return false; }
            string title, desc; List<string> tags; Facts fx; Words(r, true, out title, out desc, out tags, out fx);
            title = Commentary.TitleWith(title);
            string thumb = ThumbFor(r);
            Action<string, string, string, string, string, string> seen = Enqueued; if (seen != null) seen(id + ":c", file, title, desc, PrivacyNow(), thumb);
            bool ok = IRDash.YouTube.Enqueue(id + ":c", file, title, desc, PrivacyNow(), thumb, tags, out m);
            Log.W("library: " + id + " with commentary " + (ok ? "queued for YouTube: " + title : "not queued: " + m));
            return ok;
        }

        // W1-11: the highlights go up as their own video "Highlights: <title>" with its own chapters (the cuts); no cut needed, the file is short
        static void ShareHighlights(string id)
        {
            RaceInfo r = SessionIndex.Get(id);
            if (r == null || r.InTrash || Pack.HlSec(r) <= 0) return;
            string title, desc; List<string> tags; Facts f;
            Words(r, true, out title, out desc, out tags, out f);
            string about = desc; int cut = desc.IndexOf("\n\n"); if (cut >= 0) { int two = desc.IndexOf("\n\n", cut + 2); if (two >= 0) about = desc.Substring(0, two); }
            title = HighlightsTitle(title);
            desc = about + "\n\n" + Cuts.Chapters(Pack.HlChapters(r), IRDash.YouTube.Signoff);
            string thumb = ThumbFor(r), file = Pack.HlPath(r);
            Action<string, string, string, string, string, string> seen = Enqueued; if (seen != null) seen(id + ":h", file, title, desc, PrivacyNow(), thumb);
            string m; bool ok = IRDash.YouTube.Enqueue(id + ":h", file, title, desc, PrivacyNow(), thumb, tags, out m);
            Log.W("library: " + id + " highlights " + (ok ? "queued for YouTube: " + title : "not queued: " + m));
            Changed();
        }
        internal static string HighlightsTitle(string title)
        {
            string t = "Highlights: " + title;
            return t.Length <= 100 ? t : t.Substring(0, 100).TrimEnd();
        }

        // W1-6: TALK OVER IT plays the race's YouTube cut; it is made here when it is not there yet (on the Jobs worker). "ok", "YIELD" or why not.
        internal static string CutFile(string id) { return IdOk(id) ? CutPath(id) : ""; }
        internal static string MakeCut(string id, out string path)
        {
            path = CutPath(id);
            if (File.Exists(path)) return "ok";
            RaceInfo r = SessionIndex.Get(id);
            if (r == null || r.InTrash) return "Race video missing";
            string title, desc; CutPlan p = Words(r, out title, out desc);
            string made, res = Cut(r.File, CutDir, p, out made);
            if (res == "ok") { path = made; Log.W("library: " + id + " cut for TALK OVER IT (" + p.Why + ")"); }
            return res;
        }

        static CutPlan Words(RaceInfo r, out string title, out string desc) { List<string> tags; Facts f; return Words(r, false, out title, out desc, out tags, out f); }

        // W1-11: the story title (the race's hook; the chosen template when there is no story), the three-paragraph description
        // (what happened, the car and track with the lap time and iRating, the chapters and Peter's sign-off) and the tags.
        // improve = the share itself: the model hook may rewrite title and the first two paragraphs (youtube_words=claude; off by default).
        static CutPlan Words(RaceInfo r, bool improve, out string title, out string desc, out List<string> tags, out Facts f)
        {
            string side = "{}";
            try { if (File.Exists(r.Sidecar)) side = File.ReadAllText(r.Sidecar, Encoding.UTF8); } catch { }
            CutPlan p = Cuts.Plan(side, r.Sec);
            f = FactsOf(r);
            try { Pack.Story(r, Recorder.LibFind(r.Id), p, f, new List<Moment>()); } catch (Exception ex) { Log.W("library: the story of " + r.Id + ": " + ex.Message); }
            string story = Cuts.StoryTitle(f);
            title = story.Length > 0 ? story : Cuts.Title(TemplateNow(), f);
            string about = Cuts.About(f);
            if (improve) { Draft d = IRDash.Words.Improve(f, new Draft(title, about)); title = d.Title; about = d.About; }
            desc = about + "\n\n" + Cuts.Chapters(p.Chapters, IRDash.YouTube.Signoff);
            tags = Cuts.Tags(f);
            return p;
        }

        // the picture YouTube gets: the 1280 x 720 race thumbnail (W1-11), else the library's 600 px frame
        static string ThumbFor(RaceInfo r)
        {
            try { string t = Pack.ThumbPath(r); if (File.Exists(t)) return t; } catch { }
            return File.Exists(ThumbPath(r.Id, false)) ? ThumbPath(r.Id, false) : "";
        }

        // ---------------- W1-11: the pack (thumbnail + highlights) of a race, between sessions ----------------
        internal static Func<RaceInfo, string> PackTool;     // tests: stands in for Pack.Make (the mock recorder has no real ffmpeg)
        static readonly HashSet<string> packFailed = new HashSet<string>();
        const int PackNewest = 5;                            // only the newest races get a pack by themselves (older ones on SHARE)
        static string MakePack(RaceInfo r)
        {
            Func<RaceInfo, string> t = PackTool;
            if (t != null) return t(r);
            if (Recorder.Mock) return "no ffmpeg in the mock";
            if (!File.Exists(Recorder.FfmpegExe)) return "Video tool missing";
            if (IRDash.Thumb.Ffmpeg == null) IRDash.Thumb.Ffmpeg = CutFfmpeg;
            if (Highlights.Ffmpeg == null) Highlights.Ffmpeg = CutFfmpeg;
            string side = "{}";
            try { if (File.Exists(r.Sidecar)) side = File.ReadAllText(r.Sidecar, Encoding.UTF8); } catch { }
            return Pack.Make(r, Recorder.LibFind(r.Id), Cuts.Plan(side, r.Sec), FactsOf(r), Recorder.FfmpegExe, Recorder.FfprobeExe);
        }
        static bool PacksMissing(List<RaceInfo> all)
        {
            int n = 0;
            foreach (RaceInfo r in all)
            {
                if (!r.IsRace || r.Sec < 30) continue;
                if (n++ >= PackNewest) break;
                lock (packFailed) if (packFailed.Contains(r.Id)) continue;
                if (!Pack.Done(r)) return true;
            }
            return false;
        }
        // in the thumbnail job: newest first; false = a session started (the job goes again after it)
        static bool Packs(List<RaceInfo> all)
        {
            int n = 0;
            foreach (RaceInfo r in all)
            {
                if (!r.IsRace || r.Sec < 30) continue;
                if (n++ >= PackNewest) break;
                lock (packFailed) if (packFailed.Contains(r.Id)) continue;
                if (Pack.Done(r)) continue;
                if (Jobs.ShouldYield) return false;
                string res;
                try { res = MakePack(r); } catch (Exception ex) { res = ex.Message; }
                if (res == "YIELD") return false;
                if (res != "ok") { lock (packFailed) packFailed.Add(r.Id); Log.W("library: no YouTube pack for " + r.Id + " (" + res + ")"); }
                else Changed();
            }
            return true;
        }

        // DELETE took the race: whatever was waiting to share it stops (the press not yet cut, YouTube's queued record, the cut).
        // A race already sending, or on YouTube, is left as it is.
        static void ShareCancel(string id)
        {
            bool had;
            lock (shareGate) { had = pendingShare.Remove(id); cutFailed.Remove(id); }
            if (had) SavePending();
            bool gone = false;
            try { gone = IRDash.YouTube.Cancel(id); } catch { }
            string k = Kind(id);
            if (gone || k == "none" || k == "failed") { try { if (File.Exists(CutPath(id))) File.Delete(CutPath(id)); } catch { } }
            if (had || gone) Log.W("library: " + id + " was deleted - its YouTube share is cancelled");
        }

        // on the Jobs worker, between sessions: plan -> title/description -> cut -> YouTube's queue
        static void ShareOne(string id)
        {
            string err = "";
            lock (shareGate) { if (!pendingShare.Contains(id)) return; }     // deleted (or cancelled) since the press
            try
            {
                if (Jobs.ShouldYield) { Jobs.Again("share " + id, delegate { ShareOne(id); }); return; }
                RaceInfo r = SessionIndex.Get(id);
                if (r == null || r.InTrash) { lock (shareGate) pendingShare.Remove(id); SavePending(); Changed(); return; }   // in the trash: nothing to share
                string title, desc; List<string> tags; Facts fx; CutPlan p = Words(r, true, out title, out desc, out tags, out fx);
                // a talk is playing this cut right now (W1-6): the same cut, used as it is, never made again under the player
                string cut = CutPath(id), res = Commentary.Holds(id) && File.Exists(cut) ? "ok" : Cut(r.File, CutDir, p, out cut);
                if (res == "YIELD") { Log.W("library: the cut of " + id + " stopped - a session started; it runs again after the session"); Jobs.Again("share " + id, delegate { ShareOne(id); }); return; }
                if (res != "ok") err = res;
                else
                {
                    lock (shareGate) { if (!pendingShare.Contains(id)) { try { File.Delete(cut); } catch { } return; } }   // deleted while it was cut
                    // W1-11: an older race has no pack yet: it is made now (thumbnail + highlights), on this same whenFree job
                    if (!Pack.Done(r)) { string pk; try { pk = MakePack(r); } catch (Exception ex) { pk = ex.Message; } if (pk != "ok" && pk != "YIELD") Log.W("library: no YouTube pack for " + id + " (" + pk + ")"); }
                    string thumb = ThumbFor(r);
                    Action<string, string, string, string, string, string> seen = Enqueued; if (seen != null) seen(id, cut, title, desc, PrivacyNow(), thumb);
                    string m;
                    if (!IRDash.YouTube.Enqueue(id, cut, title, desc, PrivacyNow(), thumb, tags, out m)) { if (m != MsgAlready) err = m; try { File.Delete(cut); } catch { } }
                    else Log.W("library: " + id + " cut (" + p.Why + ") and queued for YouTube: " + title);
                }
            }
            catch (Exception ex) { err = "Could not share it (" + ex.Message + ")"; }
            lock (shareGate) { pendingShare.Remove(id); if (err.Length > 0) cutFailed[id] = err; }
            SavePending();
            if (err.Length > 0) Log.W("library: " + id + " not shared: " + err);
            Changed();
        }

        // the cut goes through the recorder's tool runner: BelowNormal, very low disk priority, killed when a session starts (Cuts.Yielded)
        static int CutFfmpeg(string args, int timeoutMs)
        {
            string err; int rc = Recorder.LibFfmpeg(args, timeoutMs, out err);
            if (rc == -1 && ((err ?? "").StartsWith("stopped", StringComparison.Ordinal) || Jobs.ShouldYield)) return Cuts.Yielded;   // the runner says "stopped: a session started"; the yield flag is the second witness
            return rc;
        }

        static string Cut(string mp4, string outDir, CutPlan p, out string outPath)
        {
            CutFn t = CutTool;
            if (t != null) return t(mp4, outDir, p, out outPath);
            outPath = "";
            if (!Recorder.Mock && !File.Exists(Recorder.FfmpegExe)) return "Video tool missing";
            if (Cuts.Ffmpeg == null) Cuts.Ffmpeg = CutFfmpeg;
            return Cuts.Run(Recorder.FfmpegExe, Recorder.FfprobeExe, mp4, outDir, p, out outPath);
        }

        static long CutBytes()
        {
            long b = 0;
            try { if (Directory.Exists(CutDir)) foreach (string f in Directory.GetFiles(CutDir, "*-cut.mp4")) b += new FileInfo(f).Length; } catch { }
            return b;
        }

        // a cut is only the upload's copy: gone once YouTube has the race, when nothing waits for it any more, or 2 days after a failure for good
        internal static void TidyCuts()
        {
            try
            {
                if (!Directory.Exists(CutDir)) return;
                foreach (string f in Directory.GetFiles(CutDir, "*-cut.mp4"))
                {
                    if (Jobs.ShouldYield) return;
                    string n = Path.GetFileNameWithoutExtension(f), id = n.Substring(0, n.Length - 4);
                    if (Commentary.Holds(id)) continue;         // W1-6: a talk is playing it, or its mix still needs it
                    string k = Kind(id);
                    double hours; try { hours = (DateTime.UtcNow - File.GetLastWriteTimeUtc(f)).TotalHours; } catch { continue; }
                    bool go = k == "shared" || (k == "none" && hours >= 1) || (k == "failed" && hours >= 48);   // "none" just written: its queue entry may be on the way
                    if (!go) continue;
                    try { File.Delete(f); Log.W("library: removed the YouTube cut of " + id + (k == "shared" ? " (it is on YouTube)" : k == "failed" ? " (it could not go to YouTube)" : " (nothing waits for it)")); } catch { }
                }
            }
            catch (Exception ex) { Log.W("library: tidy cuts: " + ex.Message); }
            try { Commentary.Tidy(); } catch (Exception ex) { Log.W("library: tidy commentary: " + ex.Message); }
        }

        // the five title templates as they would read for the newest race (the page's picker: Peter presses one, never types)
        static string TitlesJson(List<RaceInfo> all)
        {
            RaceInfo pick = null;
            foreach (RaceInfo r in all) if (r.IsRace) { pick = r; break; }
            if (pick == null && all.Count > 0) pick = all[0];
            StringBuilder sb = new StringBuilder("[");
            for (int n = 1; n <= 5; n++)
            {
                if (n > 1) sb.Append(',');
                string t = "";
                try { t = pick == null ? "" : Cuts.Title(n, FactsOf(pick)); } catch { }
                sb.Append(Json_.S(t));
            }
            return sb.Append(']').ToString();
        }

        // what FREE UP SPACE would delete now (the same choice as FreeUpSpace, without deleting): the page's "delete the 6 oldest shared races (7 GB)"
        static string FreeUpJson(List<RaceInfo> all)
        {
            long[] d = Measure(); long target = LowBytes, free = d[0], bytes = 0; int n = 0;
            List<RaceInfo> old = new List<RaceInfo>(all);
            old.Sort(delegate (RaceInfo a, RaceInfo b) { return a.StartMs.CompareTo(b.StartMs); });
            foreach (RaceInfo r in old)
            {
                if (free >= target) break;
                if (r.Kept || r.Busy || Kind(r.Id) != "shared") continue;
                n++; bytes += r.Bytes; free += r.Bytes;
            }
            return "{\"count\":" + n + ",\"gb\":" + (bytes / Gb).ToString("0.0", Inv) + "}";
        }

        // ---------------- commands (/api/do?c=...; all in Gate.GuardedDo but the two settings: never while a session is on) ----------------
        public static bool Handles(string c)
        {
            return c == "racetrash" || c == "raceundo" || c == "raceempty" || c == "racefree" || c == "raceshare" || c == "ytsignin" || c == "ytprivacy" || c == "yttemplate"
                || c == "racetalk" || c == "racetalkstop";      // W1-6 TALK OVER IT and its STOP (commentary.cs)
        }

        static string Say(string json, string say) { return json.Substring(0, json.Length - 1) + (json.Length > 2 ? "," : "") + "\"say\":" + Json_.S(say) + "}"; }
        static string Plural(int n) { return n + " race" + (n == 1 ? "" : "s"); }
        static string WhyWords(string why)
        {
            switch (why)
            {
                case "RECORDING": return "it is still being recorded";
                case "BUSY": return "it is still being saved, try again in a minute";
                case "IN USE": return "it is in use \u00B7 try again in a minute";
                case "NOT HERE": return "it is not in the video folder";
                case "NO NOTE": return "the trash could not be written \u00B7 try again in a minute";
            }
            return "it was not found";
        }

        // the last answer per command + argument: a press the deck or the page sends twice gets the same answer (not "Nothing to delete")
        sealed class Answer { public string Json; public int Code; public double At; public bool Pending; }
        static readonly Dictionary<string, Answer> answers = new Dictionary<string, Answer>();
        // the answer to a repeat of this press; waits up to 3 s for a first press still running; null = none
        public static string Recent(string c, string a, out int code)
        {
            code = 200; string k = c + "\n" + (a ?? "");
            for (int i = 0; i < 60; i++)
            {
                lock (answers)
                {
                    Answer x; if (!answers.TryGetValue(k, out x) || Now - x.At > AnswerMs + 3000) return null;
                    if (!x.Pending) { code = x.Code; return x.Json; }
                }
                Thread.Sleep(50);
            }
            return null;
        }

        public static string Do(string c, string a, out int code)
        {
            string k = c + "\n" + (a ?? "");
            lock (answers)
            {
                Answer x;
                if (answers.TryGetValue(k, out x) && !x.Pending && Now - x.At < AnswerMs) { code = x.Code; return x.Json; }
                Answer p = new Answer(); p.Pending = true; p.At = Now; answers[k] = p;
                List<string> old = new List<string>(); foreach (KeyValuePair<string, Answer> kv in answers) if (Now - kv.Value.At > 60000) old.Add(kv.Key);
                foreach (string o in old) answers.Remove(o);
            }
            string j = "{}"; code = 500;
            try { j = Run(c, a, out code); }
            finally { lock (answers) { Answer done = new Answer(); done.Json = j; done.Code = code; done.At = Now; answers[k] = done; } }
            return j;
        }

        static string Run(string c, string a, out int code)
        {
            code = 200;
            switch (c)
            {
                case "racetrash":
                    {
                        List<string> ids = new List<string>();
                        foreach (string id in (a ?? "").Split('|')) if (IdOk(id.Trim())) ids.Add(id.Trim());
                        TrashResult r = Trash(ids);
                        string j = "{\"batch\":" + Json_.S(r.Batch) + ",\"count\":" + r.Count + ",\"mb\":" + (r.Bytes / 1048576) + "}";
                        if (r.Count == 0) { code = 409; return Say(j, r.Why.Length == 0 || r.Why == "NOTHING" ? "Nothing to delete" : "Not deleted: " + WhyWords(r.Why)); }
                        return Say(j, "Deleted " + Plural(r.Count) + (r.Refused > 0 ? ". " + r.Refused + " not deleted: " + WhyWords(r.Why) : ""));
                    }
                case "raceundo":
                    {
                        int n; string why = Undo(a, out n);
                        if (why.Length > 0) { code = 409; return Say("{\"ok\":false,\"count\":0}", why); }
                        return Say("{\"ok\":true,\"count\":" + n + "}", (n == 1 ? "1 race is" : n + " races are") + " back");
                    }
                case "raceempty":
                    {
                        List<RaceInfo> t = TrashList(); long b = 0; foreach (RaceInfo r in t) b += r.Bytes;
                        if (t.Count == 0) { code = 409; return Say("{\"ok\":false}", "The trash is already empty"); }
                        EmptyTrashNow();
                        return Say("{\"ok\":true,\"count\":" + t.Count + "}", "Emptying the trash: " + Size(b));
                    }
                case "racefree":
                    {
                        FreeResult r = FreeUpSpace();
                        if (r.Count == 0) code = 409;
                        return Say("{\"ok\":" + B(r.Count > 0) + ",\"count\":" + r.Count + ",\"gb\":" + (r.Bytes / Gb).ToString("0.0", Inv) + "}", r.Say);
                    }
                case "raceshare":
                    {
                        List<string> ids = new List<string>();
                        // "<id>" or "<id>:c" (with commentary, W1-6)
                        foreach (string raw in (a ?? "").Split('|')) { string k = raw.Trim(); string id = k.Split(':')[0]; if (IdOk(id) && !ids.Contains(k)) ids.Add(k); }
                        ShareResult r = Share(ids);
                        if (r.Started == 0 && r.Waiting == 0) code = 409;
                        return Say("{\"ok\":" + B(r.Started > 0) + ",\"count\":" + r.Started + ",\"already\":" + r.Already + ",\"waiting\":" + r.Waiting + ",\"signin\":" + B(r.SignIn) + "}", r.Say);
                    }
                case "racetalk": return Commentary.Start((a ?? "").Trim(), out code);
                case "racetalkstop": return Commentary.Stop((a ?? "").Trim(), "stop", out code);
                case "ytsignin":
                    {
                        string m = IRDash.YouTube.SignIn();
                        bool opened = m != IRDash.YouTube.MsgSetup;      // the only refusal: no client.json yet
                        if (!opened) code = 409;
                        return Say("{\"ok\":" + B(opened) + "}", m);
                    }
                case "ytprivacy":
                    {
                        if (!IRDash.YouTube.SetPrivacy(a)) { code = 400; return Say("{\"ok\":false}", "Uploads can be private or public"); }
                        string p = PrivacyNow();
                        return Say("{\"ok\":true,\"privacy\":" + Json_.S(p) + "}", p == "public" ? "New uploads are public" : "New uploads are private");
                    }
                case "yttemplate":
                    {
                        int n; if (!int.TryParse(a ?? "", NumberStyles.Integer, Inv, out n) || !IRDash.YouTube.SetTemplate(n)) { code = 400; return Say("{\"ok\":false}", "Pick one of the five titles"); }
                        return Say("{\"ok\":true,\"template\":" + n + "}", "Titles will look like this from now on");
                    }
            }
            code = 404; return "{\"say\":\"Unknown command\"}";
        }

        // ---------------- W37-A: the start scan ----------------
        // At 23:34 on 12-04 the first minute after a start cost 5.6 s of CPU against 1.5 to 2.2 s in a quiet one: the first full list
        // read every session's files at once (the .ibt naming, the field logs' lead laps, the telemetry laps) inside /api/library (4.1 s).
        // Now one BelowNormal thread reads them one session at a time with a short pause between, once a page has been served (or 20 s
        // after start), and never while a session is on (Jobs.Free: the session and its grace period). The feed answers at once with
        // what it knows meanwhile; the version moves at the end, so the page and the deck read it again.
        internal static int ScanWaitMs = 20000, ScanPauseMs = 150;
        internal static string ScanLine = "";               // the log line of the last scan (tests)
        static volatile bool pageServed;
        static Thread scanThread;
        // a page or the RACES feed was answered: the dashboard's first load is done, the scan may begin
        public static void PageServed() { pageServed = true; }
        internal static Action<Thread> ScanStarter;          // test seam: replaces t.Start() (to make it throw)
        internal static bool StartScan()
        {
            Thread t = new Thread(ScanLoop);
            t.IsBackground = true; t.Name = "library scan"; t.Priority = ThreadPriority.BelowNormal;
            lock (gate)
            {
                if (scanThread != null && scanThread.IsAlive) return false;
                scanThread = t;      // set with the check, so a second start cannot slip in between
                SessionIndex.ScanPending(true);
            }
            try { if (ScanStarter != null) ScanStarter(t); else t.Start(); }
            catch (Exception ex)
            {
                // a thread that never ran would leave the lists light for good (ScanLoop's finally never comes)
                Log.W("library: start scan could not start: " + ex.Message);
                lock (gate) { if (scanThread == t) scanThread = null; }
                SessionIndex.ScanPending(false);
                return false;
            }
            return true;
        }
        static void ScanLoop()
        {
            int n = 0; long work = 0;
            try
            {
                System.Diagnostics.Stopwatch since = System.Diagnostics.Stopwatch.StartNew();
                while (!pageServed && since.ElapsedMilliseconds < ScanWaitMs) Thread.Sleep(100);
                List<RecSess> all = Recorder.LibFinished();
                all.Sort(delegate (RecSess a, RecSess b) { return b.StartMs.CompareTo(a.StartMs); });     // the newest races fill in first
                foreach (RecSess s in all)
                {
                    while (!Jobs.Free) Thread.Sleep(1000);
                    long t0 = System.Diagnostics.Stopwatch.GetTimestamp();
                    SessionIndex.ScanWorked = true;      // W42-A: the cost line reads (scan) only if the thread worked a slice, not if it only waited
                    try { SessionIndex.ScanOne(s); } catch (Exception ex) { Log.W("library: start scan of " + s.Id + ": " + ex.Message); }
                    long dt = System.Diagnostics.Stopwatch.GetTimestamp() - t0; work += dt;
                    try { CostLedger.Add(CostLedger.JobsRun, dt); } catch { }      // the cost line counts it as background work
                    n++;
                    Thread.Sleep(ScanPauseMs);
                }
            }
            catch (Exception ex) { Log.W("library: start scan: " + ex.Message); }
            finally
            {
                SessionIndex.ScanPending(false);
                Changed();
                ScanLine = "library: start scan " + n + " sessions in " + (work / (double)System.Diagnostics.Stopwatch.Frequency).ToString("0.00", Inv) + " s (sliced)";
                Log.W(ScanLine);
            }
        }

        // ---------------- start: once a minute the tidy and the missing thumbnails go on the Jobs queue (both wait for the session to end) ----------------
        static Timer tick;
        public static void Start()
        {
            if (tick != null) return;
            try { ResumeShares(); } catch (Exception ex) { Log.W("library: " + ex.Message); }      // W1-4: shares pressed before a restart (they wait for the session to end)
            try { Jobs.Routine("library blips", delegate { PurgeBlips(); }); } catch (Exception ex) { Log.W("library: " + ex.Message); }   // O1: old blips to the trash, once
            // the test server (--test) keeps the eager list: its suites read the feed right after start (tests\library-test.ps1 section 20 drives the scan)
            if (!Program.TestMode) StartScan();
            tick = new Timer(delegate
            {
                try
                {
                    Jobs.Routine("library tidy", Tidy);
                    // W37-A: the thumbnails and the newest five packs wait for the start scan (the first minute was 5.6 s of CPU)
                    if (Jobs.Free && SessionIndex.ScanDone && ThumbsMissing()) QueueThumbs();
                }
                catch (Exception ex) { Log.W("library: " + ex.Message); }
            }, null, 15000, 60000);
        }
    }
}
