// review.cs - REVIEW (W4-1, docs\rework\cards\W4-1.md, PLAN 4.4): ONE engine behind one API for the after-session review.
//   GET /api/review?id=<telemetry file | Vault id | last>   the whole review of one session (the card, the race story, the plan)
//   GET /api/review/traces?id&lap&ref                        the workbench PWB1 (analysis/channels) for this lap and the reference
//   GET /api/review/corners?id&lap&ref                       the corner table: brake point, minimum speed, throttle point, time
//   GET /api/review/progress?car&track                       one dot per session, the corner trend, the iRating line (estimate)
// How it runs: a review is built ONCE per telemetry file by a whenFree job (Jobs.Run, one BelowNormal background thread, never
// while a session is on) and written to dash\data\review\<file>.json (temp + move). A request answers from that file at once;
// a review not built yet answers {"state":"working"} with 202 and queues the job; the page asks again on data.onList('review')
// (the job bumps the list when it is done). The newest finished session is built by itself when the session ends
// (StateBuilder.SessionEnded). Inside the job every heavy step stops on Jobs.ShouldYield (JobYield) and queues the rest again.
// Rules (PLAN 4.4): the reference is this session's best clean counted lap (LapStore.Best, the one best-lap rule); under 3 clean
// laps his best at this car and track from the lap-store index (ref.kind "ever", with the conditions at that lap's start); cards
// ranked by seconds lost, at most 3, with the sample size and one "try this" line; under 3 clean laps one card with numbers and no
// advice; a race also gets the race story from the field log and at most one card from a clean-air lap. Words: Review.Lint.
// Units follow Peter's iRacing setting (the live DisplayUnits the state builder saw; the .ibt does not carry it). phase is one
// of brake | entry | apex | throttle | exit | "" (no single input). C# 5; reads telemetry only; writes only dash\data\review.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace IRDash
{
    // thrown inside a review job once a session starts (Jobs.ShouldYield): the job stops where it is and queues itself again
    sealed class JobYield : Exception { public JobYield() : base("a session started") { } }

    static class Review
    {
        public const int Version = 9;                        // a cache written by another version is built again (9: 60 Hz deep-physics fallback eliminates NO SINGLE CAUSE, smoothed map.gain, scoped DriverBlock YAML, 2-lap habit gate; 8: W27-A; 7: W18-C; 6: W12-B; 5: W11-C; 4: W10-C; 3: W9-B; 2: W2)
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        public static string Dir = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, @"data\review");     // tests set their own
        public const string WorkingSay = "READING";
        public const string DefaultUnits = "imperial";      // Peter's iRacing is set to imperial (until the live SDK says otherwise)
        public const string TraceChannels = "Speed,Throttle,Brake,SteeringWheelAngle,Gear,Lat,Lon";

        [ThreadStatic] static bool yielding;               // true on the job thread while a review is being built
        public static void Check() { if (yielding && Jobs.ShouldYield) throw new JobYield(); }

        static string Err(string m) { return "{\"error\":" + Json_.S(m) + "}"; }
        static string Q(Dictionary<string, string> q, string k) { string v; return q != null && q.TryGetValue(k, out v) && v != null ? v : ""; }
        static byte[] U(string s) { return Encoding.UTF8.GetBytes(s); }
        public static string WorkingJson() { return "{\"state\":\"working\",\"say\":" + Json_.S(WorkingSay) + "}"; }

        public static string Units
        {
            get { return DisplayUnits.Current; }     // C1: the one units source (statebuilder.cs)
        }

        // ================================================================================ routes
        public static byte[] Route(string path, Dictionary<string, string> q, out int code, out string type)
        {
            type = "application/json; charset=utf-8"; code = 200;
            try
            {
                if (path == "/api/review") return U(MainRoute(q, out code));
                if (path == "/api/review/traces") return TracesRoute(q, out code, out type);
                if (path == "/api/review/corners") return U(CornersRoute(q, out code));
                if (path == "/api/review/progress") return U(Progress(Q(q, "car"), Q(q, "track"), Q(q, "carId"), Q(q, "trackId")));
            }
            catch (Exception ex) { Log.W("review: " + path + ": " + ex.Message); code = 500; type = "application/json; charset=utf-8"; return U(Err("could not read that session")); }
            code = 404; return U(Err("not found"));
        }

        static string MainRoute(Dictionary<string, string> q, out int code)
        {
            code = 200;
            bool pending;
            string file = FileOf(q, out pending);
            if (file == null)
            {
                if (pending) { QueueLast(); code = 202; return WorkingJson(); }
                code = 404; return Err(Q(q, "id").Length == 0 || Q(q, "id") == "last" ? "no finished session yet" : "no such session");
            }
            string c = Cached(file);
            if (c != null) return c;
            Queue(file);
            code = 202; return WorkingJson();
        }

        // id: a telemetry file name, a Vault id, or "last" (the newest finished session the lap store knows)
        // at=<ms> (RACES opens a race by its start time): the file whose span holds that moment, else "last"
        static string FileOf(Dictionary<string, string> q, out bool pending)
        {
            pending = false;
            string id = Q(q, "id");
            if (id.Length == 0 || id == "last")
            {
                double at; string f = null;
                if (double.TryParse(Q(q, "at"), NumberStyles.Float, Inv, out at) && at > 0) f = FileAt(at);
                return f ?? Last(out pending);
            }
            return Analysis.ReviewFile(id);
        }

        // the telemetry file whose span (its name's start time, 5 min of slack before, to its last write) holds the moment at (unix ms);
        // of several, the one that started nearest to it. null = none.
        public static string FileAt(double atMs)
        {
            DateTime at = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddMilliseconds(atMs);
            FileInfo pick = null; DateTime ps = DateTime.MinValue;
            foreach (FileInfo fi in NewestFirst())
            {
                DateTime s = IbtFile.StartFromName(fi.Name);
                if (s == DateTime.MinValue || at < s.AddMinutes(-5) || at > fi.LastWriteTimeUtc.AddMinutes(2)) continue;
                if (pick == null || Math.Abs((at - s).TotalSeconds) < Math.Abs((at - ps).TotalSeconds)) { pick = fi; ps = s; }
            }
            return pick == null ? null : pick.FullName;
        }

        // the sim is still writing it: never reviewed (its laps are not final)
        static bool Writing(FileInfo fi)
        {
            bool busy = false; try { busy = RigState.SessionOn || RigState.SimRunning; } catch { }
            return busy && (DateTime.UtcNow - fi.LastWriteTimeUtc).TotalMinutes < 2;
        }

        static List<FileInfo> NewestFirst()
        {
            List<FileInfo> l = new List<FileInfo>();
            string dir = TrackMaps.TelemetryDir;
            if (string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return l;
            foreach (string f in Directory.GetFiles(dir, "*.ibt")) l.Add(new FileInfo(f));
            l.Sort(delegate (FileInfo a, FileInfo b) { return Stamp(b).CompareTo(Stamp(a)); });
            return l;
        }
        static DateTime Stamp(FileInfo fi) { DateTime d = IbtFile.StartFromName(fi.Name); return d == DateTime.MinValue ? fi.LastWriteTimeUtc : d; }

        // ONE "last session" picker (REVIEW's id=last, the deck's REVIEW screen): the newest finished file worth a review. A newer finished
        // file the lap store has not worked out yet = pending (the "review last" job works it out first: nothing heavy on a request thread).
        // P3 (findings-pass-3 item 1): an abandoned restart (one lap or none, no timed lap past lap 1: the shape Fmt.abandoned flags on
        // RACES) is passed over, and a drive of 3 laps or more from the 24 h before the newest one wins over a shorter newer one (a
        // 2-lap try after the race does not hide the race). Nothing worth it at all: the newest file with a lap, as before.
        public const int LastMinLaps = 3;
        public static string Last(out bool pending)
        {
            pending = false;
            int looked = 0;
            string first = null, shortNewest = null; DateTime newestStart = DateTime.MinValue;
            foreach (FileInfo fi in NewestFirst())
            {
                if (++looked > 60) break;
                if (Writing(fi) || Career.OnlineOnly(fi)) continue;
                if (shortNewest != null && Stamp(fi) < newestStart.AddHours(-24)) break;
                FileLaps fl = LapStore.Peek(fi.FullName);
                if (fl == null) { if (shortNewest != null) break; pending = true; return null; }
                if (fl.Laps.Count == 0) continue;
                if (first == null) first = fi.FullName;
                if (Abandoned(fl)) continue;
                if (fl.Laps.Count >= LastMinLaps) return fi.FullName;
                if (shortNewest == null) { shortNewest = fi.FullName; newestStart = Stamp(fi); }
            }
            return shortNewest ?? first;
        }

        // the lap-store side of Fmt.abandoned (format.js): no lap past lap 1 with a time of iRacing's, and one lap at most
        public static bool Abandoned(FileLaps fl)
        {
            if (fl == null) return true;
            if (fl.Laps.Count > 1) return false;
            foreach (LapRec l in fl.Laps) if (l.N > 1 && l.Time > 0 && l.Why != "no-time") return false;
            return true;
        }

        // ================================================================================ the cache
        static string Base(string file) { return Path.GetFileNameWithoutExtension(file); }
        public static string CachePath(string file) { return Path.Combine(Dir, Base(file) + ".json"); }
        public static string CornersPath(string file) { return Path.Combine(Dir, Base(file) + ".corners.json"); }
        static string TracePath(string key) { return Path.Combine(Path.Combine(Dir, "traces"), key + ".bin"); }
        public static string Sig(string file)
        {
            long len = 0; try { len = new FileInfo(file).Length; } catch { }
            // r = LapRules.Version (which laps count), v = Review.Version (this answer's layout): "r4|v3" is two versions, not one
            return Path.GetFileName(file).ToLowerInvariant() + "|" + len.ToString(Inv) + "|r" + LapRules.Version + "|v" + Version;
        }

        // an error, or a review made without the track's corners, is never written down: it is built again (after 10 minutes at most),
        // so a corner file that arrives later is used
        // W11-C: a race reviewed before the recorder wrote its sidecar (about a minute after the session ends) has no incidents yet;
        // while the telemetry file is under 30 minutes old it is kept in memory only, so it is built again with them
        static bool WaitsForVideo(string file, string json)
        {
            if (!json.Contains("\"incidents\":null") || !json.Contains("\"type\":\"Race\"")) return false;
            try { return (DateTime.UtcNow - new FileInfo(file).LastWriteTimeUtc).TotalMinutes < 30; } catch { return false; }
        }
        static bool Lasting(string json) { return json.StartsWith("{\"state\":\"ready\"", StringComparison.Ordinal) && !json.Contains("\"note\":\"No corner map for this track yet\""); }
        static readonly Dictionary<string, KeyValuePair<DateTime, string>> memo = new Dictionary<string, KeyValuePair<DateTime, string>>();
        static readonly Dictionary<string, KeyValuePair<DateTime, byte[]>> traceErr = new Dictionary<string, KeyValuePair<DateTime, byte[]>>();

        // the review as built, or null (none yet, or built for another file of that name, rules or engine version)
        public static string Cached(string file)
        {
            try
            {
                KeyValuePair<DateTime, string> m;
                lock (memo) if (memo.TryGetValue(Sig(file), out m)) { if ((DateTime.UtcNow - m.Key).TotalMinutes < 10) return m.Value; memo.Remove(Sig(file)); }
                string p = CachePath(file);
                if (!File.Exists(p)) return null;
                string t = File.ReadAllText(p, Encoding.UTF8);
                return t.Contains("\"sig\":" + Json_.S(Sig(file))) ? t : null;
            }
            catch { return null; }
        }

        // written temp + move, so a reader never sees half a file
        public static void Save(string path, string text) { SaveBytes(path, new UTF8Encoding(false).GetBytes(text)); }
        static void SaveBytes(string path, byte[] b)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string tmp = path + ".tmp";
            File.WriteAllBytes(tmp, b);
            if (File.Exists(path)) File.Delete(path);
            File.Move(tmp, path);
        }

        // ================================================================================ the jobs
        public static bool Queue(string file)
        {
            string f = file;
            return Jobs.Run("review " + Path.GetFileName(f), delegate { BuildJob(f); }, true);
        }

        // the session just ended (StateBuilder.SessionEnded): the newest finished session's review, by itself
        public static void QueueLast() { Jobs.Run("review last", LastJob, true); }

        // W58: the recorder wrote a Race's session file (its sidecar now holds the incidents): the review built a minute ago without them
        // lived in memory only; it is forgotten and the newest one is built again, so the card says OFFICIAL within a minute
        // The old answer stays up (no memo clear: the page would get 202 and flash READING LAPS) until BuildNow's new one replaces it.
        // A copy saved to disk without incidents (he stayed in the sim over 30 min) is deleted first, or Cached would keep it for good.
        public static void SessionFileLanded() { Jobs.Run("review rebuild", RebuildJob, true); }
        static void RebuildJob()
        {
            yielding = true;
            try
            {
                bool p; string pick = Last(out p);
                if (pick != null)
                {
                    Check();
                    try
                    {
                        string cp = CachePath(pick);
                        if (File.Exists(cp)) { string t = File.ReadAllText(cp, Encoding.UTF8); if (t.Contains("\"incidents\":null") && t.Contains("\"type\":\"Race\"")) File.Delete(cp); }
                    }
                    catch (JobYield) { throw; }
                    catch { }
                    string j = BuildNow(pick);
                    if (Lasting(j) && !WaitsForVideo(pick, j)) lock (memo) memo.Remove(Sig(pick));      // the new answer is on disk: the old memory copy goes
                }
                Bump();
            }
            catch (JobYield) { Jobs.Again("review rebuild", RebuildJob); }
            finally { yielding = false; }
        }

        static void LastJob()
        {
            yielding = true;
            try
            {
                int looked = 0;
                foreach (FileInfo fi in NewestFirst())
                {
                    if (++looked > 30) break;            // P3: a race behind a dozen short restarts (3 Dec: 12 files)
                    if (Writing(fi)) { LookAgainLater(); continue; }
                    if (Career.OnlineOnly(fi)) continue;
                    Check();
                    FileLaps fl = LapStore.ForFile(fi.FullName);
                    Check();
                    if (fl == null || fl.Laps.Count == 0 || Abandoned(fl)) continue;
                    if (fl.Laps.Count >= LastMinLaps) break;      // P3: Last() can stop here; shorter newer files are worked out above
                }
                // the one Last() picks (an abandoned restart passed over, a race preferred over a shorter newer try)
                bool p; string pick = Last(out p);
                if (pick != null && Cached(pick) == null) { Check(); BuildNow(pick); }
                Bump();
            }
            catch (JobYield) { Jobs.Again("review last", LastJob); }
            finally { yielding = false; }
        }

        static void BuildJob(string file)
        {
            yielding = true;
            try { if (Cached(file) == null) BuildNow(file); Bump(); }
            catch (JobYield) { string f = file; Jobs.Again("review " + Path.GetFileName(f), delegate { BuildJob(f); }); }
            finally { yielding = false; }
        }

        static void Bump() { try { StateBuilder.BumpReview(); } catch { } }

        static string Hash(string s)
        {
            using (System.Security.Cryptography.SHA1 h = System.Security.Cryptography.SHA1.Create())
            {
                byte[] b = h.ComputeHash(Encoding.UTF8.GetBytes(s)); StringBuilder x = new StringBuilder();
                for (int i = 0; i < 5; i++) x.Append(b[i].ToString("x2"));
                return x.ToString();
            }
        }

        // he left the car but iRacing stays open: the newest file is skipped while it may still be written (Writing), so "review last"
        // looks again once that 2-minute window is over, by itself (no page has to ask)
        static System.Threading.Timer again;
        static void LookAgainLater()
        {
            lock (memo)
            {
                if (again == null) again = new System.Threading.Timer(delegate (object o) { QueueLast(); }, null, System.Threading.Timeout.Infinite, System.Threading.Timeout.Infinite);
                again.Change(125000, System.Threading.Timeout.Infinite);
            }
        }

        // the build itself (the job thread; tests call it directly). Returns the review JSON it wrote.
        public static string BuildNow(string file)
        {
            string corners = null, json;
            try { json = Analysis.BuildReview(file, Sig(file), Units, out corners); }
            catch (JobYield) { throw; }
            catch (Exception ex) { Log.W("review: " + Path.GetFileName(file) + ": " + ex.Message); json = null; }
            if (json == null) json = "{\"state\":\"error\",\"sig\":" + Json_.S(Sig(file)) + ",\"say\":\"Could not read this session\"}";
            if (!Lasting(json) || WaitsForVideo(file, json)) { lock (memo) memo[Sig(file)] = new KeyValuePair<DateTime, string>(DateTime.UtcNow, json); return json; }
            if (corners != null) Save(CornersPath(file), corners);
            Save(CachePath(file), json);
            return json;
        }

        // ================================================================================ traces and corners
        static Dictionary<string, object> Obj(string json)
        {
            try { return new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(json) as Dictionary<string, object>; }
            catch { return null; }
        }
        static object G(Dictionary<string, object> d, string k) { object o; return d != null && d.TryGetValue(k, out o) ? o : null; }
        static int I(object o) { double v; return o != null && double.TryParse(Convert.ToString(o, Inv), NumberStyles.Float, Inv, out v) ? (int)Math.Round(v) : 0; }

        // the review's own best lap and reference ("file:lap"), for the defaults of the traces and the corner table
        static bool Defaults(Dictionary<string, object> rv, out int lap, out string refSpec)
        {
            lap = 0; refSpec = "";
            Dictionary<string, object> s = G(rv, "session") as Dictionary<string, object>;
            Dictionary<string, object> b = G(s, "best") as Dictionary<string, object>, r = G(s, "ref") as Dictionary<string, object>;
            if (b != null) lap = I(G(b, "lap"));
            if (r != null) refSpec = Convert.ToString(G(r, "file"), Inv) + ":" + I(G(r, "lap")).ToString(Inv);
            return lap > 0;
        }

        static byte[] TracesRoute(Dictionary<string, string> q, out int code, out string type)
        {
            type = "application/json; charset=utf-8"; code = 200;
            bool pending; string file = FileOf(q, out pending);
            if (file == null) { if (pending) { QueueLast(); code = 202; return U(WorkingJson()); } code = 404; return U(Err("no such session")); }
            string rvText = Cached(file);
            if (rvText == null) { Queue(file); code = 202; return U(WorkingJson()); }
            int lap; string rf;
            Defaults(Obj(rvText), out lap, out rf);
            int ql; if (int.TryParse(Q(q, "lap"), NumberStyles.Integer, Inv, out ql) && ql > 0) lap = ql;
            string qr = Q(q, "ref");
            if (qr.Length > 0 && qr != "ever" && qr != "session") rf = qr;      // ever / session: the review's own reference (Defaults)
            if (lap <= 0) { code = 404; return U(Err("no full lap in this session")); }
            if (rf.Length > 0 && rf.IndexOf(':') < 0) rf = Path.GetFileName(file) + ":" + rf;      // ref=7: lap 7 of this session
            string key = Regex.Replace(Base(file) + "-" + lap.ToString(Inv) + "-" + rf, "[^A-Za-z0-9._-]+", "_");
            if (key.Length > 120) key = key.Substring(0, 120);
            key += "-" + Hash(Sig(file) + "|" + rf);       // a new file of the same name, rules or engine version: new traces
            string bin = TracePath(key), err = key;
            if (File.Exists(bin)) { type = "application/octet-stream"; return File.ReadAllBytes(bin); }
            KeyValuePair<DateTime, byte[]> te;
            lock (traceErr) if (traceErr.TryGetValue(key, out te) && (DateTime.UtcNow - te.Key).TotalMinutes < 10)
            {
                string t = Encoding.UTF8.GetString(te.Value); int c = 500; int bar = t.IndexOf('|');
                if (bar > 0) int.TryParse(t.Substring(0, bar), out c);
                code = c; return U(bar > 0 ? t.Substring(bar + 1) : t);
            }
            string f = file, r2 = rf; int l2 = lap;
            Jobs.Run("review traces " + key, delegate { TraceJob(f, l2, r2, bin, err); }, true);
            code = 202; return U(WorkingJson());
        }

        static void TraceJob(string file, int lap, string rf, string bin, string err)
        {
            yielding = true;
            try
            {
                int code; byte[] b = Analysis.ReviewTraces(file, lap, rf, out code);
                if (code == 200) SaveBytes(bin, b); else lock (traceErr) traceErr[err] = new KeyValuePair<DateTime, byte[]>(DateTime.UtcNow, Encoding.UTF8.GetBytes(code.ToString(Inv) + "|" + Encoding.UTF8.GetString(b)));      // an error only for a while, never a file
                Bump();
            }
            catch (JobYield) { string f = file, r = rf, bb = bin, ee = err; int l = lap; Jobs.Again("review traces " + Path.GetFileNameWithoutExtension(bin), delegate { TraceJob(f, l, r, bb, ee); }); }
            catch (Exception ex) { Log.W("review traces: " + ex.Message); }
            finally { yielding = false; }
        }

        static string CornersRoute(Dictionary<string, string> q, out int code)
        {
            code = 200;
            bool pending; string file = FileOf(q, out pending);
            if (file == null) { if (pending) { QueueLast(); code = 202; return WorkingJson(); } code = 404; return Err("no such session"); }
            if (Cached(file) == null) { Queue(file); code = 202; return WorkingJson(); }
            string p = CornersPath(file);
            Dictionary<string, object> d = File.Exists(p) ? Obj(File.ReadAllText(p, Encoding.UTF8)) : null;
            if (d == null || Convert.ToString(G(d, "sig"), Inv) != Sig(file)) { code = 404; return Err("no corner table for this session"); }
            object[] laps = G(d, "laps") as object[] ?? new object[0];
            Dictionary<string, object> rfo = G(d, "ref") as Dictionary<string, object>;
            int lap; int.TryParse(Q(q, "lap"), NumberStyles.Integer, Inv, out lap);
            if (lap <= 0) lap = I(G(d, "best"));
            Dictionary<string, object> mine = null, other = null;
            foreach (object o in laps) { Dictionary<string, object> x = o as Dictionary<string, object>; if (x != null && I(G(x, "n")) == lap) mine = x; }
            if (mine == null) { code = 404; return Err("no corner times for that lap"); }
            string rq = Q(q, "ref");
            if (rq.Length == 0 || rq == "ever" || rq == "session" || (rfo != null && rq == Convert.ToString(G(rfo, "file"), Inv) + ":" + I(G(rfo, "n")).ToString(Inv))) other = rfo;
            else
            {
                int rn; string num = rq.IndexOf(':') >= 0 ? rq.Substring(rq.LastIndexOf(':') + 1) : rq;
                string rfile = rq.IndexOf(':') >= 0 ? rq.Substring(0, rq.LastIndexOf(':')) : Path.GetFileName(file);
                if (!string.Equals(rfile, Path.GetFileName(file), StringComparison.OrdinalIgnoreCase) || !int.TryParse(num, NumberStyles.Integer, Inv, out rn))
                { code = 400; return Err("ref must be a lap of this session or the review's reference"); }
                foreach (object o in laps) { Dictionary<string, object> x = o as Dictionary<string, object>; if (x != null && I(G(x, "n")) == rn) other = x; }
                if (other == null) { code = 404; return Err("no corner times for that reference lap"); }
            }
            JavaScriptSerializer js = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
            return "{\"state\":\"ready\",\"units\":" + js.Serialize(G(d, "units")) + ",\"defs\":" + js.Serialize(G(d, "defs")) + ",\"lap\":" + js.Serialize(mine) + ",\"ref\":" + (other == null ? "null" : js.Serialize(other)) + "}";
        }

        // ================================================================================ progress (from the caches only: cheap)
        static double D(object o) { double v; return o != null && double.TryParse(Convert.ToString(o, Inv), NumberStyles.Float, Inv, out v) ? v : double.NaN; }
        static bool Same(string a, string b) { return string.Equals((a ?? "").Trim(), (b ?? "").Trim(), StringComparison.OrdinalIgnoreCase); }

        public static string Progress(string car, string track) { return Progress(car, track, "", ""); }

        // the car id of a telemetry file (its YAML: DriverCarIdx's CarID), read once per file: the lap caches keep only the car's name
        static readonly Dictionary<string, string> carIdOf = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        static string CarIdOfFile(string name)
        {
            lock (carIdOf) { string v; if (carIdOf.TryGetValue(name, out v)) return v; }
            string id = "";
            try
            {
                string path = string.IsNullOrEmpty(TrackMaps.TelemetryDir) ? null : Path.Combine(TrackMaps.TelemetryDir, name);
                if (path != null && File.Exists(path)) using (IbtFile t = IbtFile.Open(path, false)) if (t != null) id = Analysis.ReviewCarId(t.Yaml);
            }
            catch { }
            lock (carIdOf) carIdOf[name] = id;
            return id;
        }

        // carId / trackId (iRacing's ids) match when given: names mix the full and the short form. The names only for a caller with no ids.
        public static string Progress(string car, string track, string carId, string trackId)
        {
            bool byCar = (carId ?? "").Length > 0, byTrack = (trackId ?? "").Length > 0;
            StringBuilder sb = new StringBuilder(4096);
            sb.Append("{\"car\":").Append(Json_.S(car)).Append(",\"track\":").Append(Json_.S(track)).Append(",\"carId\":").Append(Json_.S(carId ?? "")).Append(",\"trackId\":").Append(Json_.S(trackId ?? "")).Append(",\"sessions\":[");
            // one dot per session: the best counted lap and the average of the 5 quickest counted laps (the lap caches: LapStore.Dir)
            List<double[]> dots = new List<double[]>();
            if (Directory.Exists(LapStore.Dir))
                foreach (string f in Directory.GetFiles(LapStore.Dir, "*.json"))
                {
                    Dictionary<string, object> d = Obj(File.ReadAllText(f, Encoding.UTF8));
                    if (d == null || I(G(d, "rules")) != LapRules.Version) continue;
                    bool trackOk = byTrack ? Same(Convert.ToString(G(d, "trackId"), Inv), trackId) : (Same(Convert.ToString(G(d, "track"), Inv), track) || Same(Convert.ToString(G(d, "trackId"), Inv), track));
                    if (!trackOk) continue;
                    if (byCar ? CarIdOfFile(Convert.ToString(G(d, "file"), Inv)) != carId : !Same(Convert.ToString(G(d, "car"), Inv), car)) continue;
                    List<double> t = new List<double>();
                    foreach (object o in G(d, "laps") as object[] ?? new object[0])
                    {
                        Dictionary<string, object> l = o as Dictionary<string, object>;
                        if (l != null && G(l, "counted") is bool && (bool)G(l, "counted")) { double v = D(G(l, "time")); if (v > 0) t.Add(v); }
                    }
                    double ms = D(G(d, "startMs"));
                    if (t.Count == 0 || double.IsNaN(ms)) continue;
                    t.Sort(); int n = Math.Min(5, t.Count); double s = 0; for (int i = 0; i < n; i++) s += t[i];
                    dots.Add(new double[] { ms, t[0], s / n });
                }
            dots.Sort(delegate (double[] a, double[] b) { return a[0].CompareTo(b[0]); });
            for (int i = 0; i < dots.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append("{\"date\":").Append(((long)dots[i][0]).ToString(Inv)).Append(",\"best\":").Append(dots[i][1].ToString("0.000", Inv)).Append(",\"avg5\":").Append(dots[i][2].ToString("0.000", Inv)).Append('}');
            }
            // the corner trend and the iRating line: from the reviews already built (dash\data\review\*.json)
            SortedDictionary<int, List<double[]>> byCorner = new SortedDictionary<int, List<double[]>>(); Dictionary<int, string> labels = new Dictionary<int, string>();
            List<double[]> ir = new List<double[]>();
            if (Directory.Exists(Dir))
                foreach (string f in Directory.GetFiles(Dir, "*.json"))
                {
                    if (f.EndsWith(".corners.json", StringComparison.OrdinalIgnoreCase)) continue;
                    Dictionary<string, object> d = Obj(File.ReadAllText(f, Encoding.UTF8));
                    Dictionary<string, object> s = G(d, "session") as Dictionary<string, object>;
                    if (s == null || Convert.ToString(G(d, "state"), Inv) != "ready") continue;
                    if (byCar ? Convert.ToString(G(s, "carId"), Inv) != carId : !Same(Convert.ToString(G(s, "car"), Inv), car)) continue;
                    if (byTrack ? Convert.ToString(G(s, "trackId"), Inv) != trackId : !Same(Convert.ToString(G(s, "track"), Inv), track)) continue;
                    double ms = D(G(s, "date")); if (double.IsNaN(ms)) continue;
                    foreach (object o in G(d, "cards") as object[] ?? new object[0])
                    {
                        Dictionary<string, object> c = o as Dictionary<string, object>; Dictionary<string, object> cn = G(c, "corner") as Dictionary<string, object>;
                        if (cn == null) continue;
                        int n = I(G(cn, "n")); double lost = D(G(c, "lost")); if (double.IsNaN(lost)) continue;
                        if (!byCorner.ContainsKey(n)) byCorner[n] = new List<double[]>();
                        byCorner[n].Add(new double[] { ms, lost }); labels[n] = Convert.ToString(G(cn, "label"), Inv);
                    }
                    Dictionary<string, object> res = G(s, "result") as Dictionary<string, object>;
                    double chg = D(G(res, "irating")), before = D(G(res, "ir"));
                    if (!double.IsNaN(chg) && before > 0) ir.Add(new double[] { ms, before + chg });
                }
            sb.Append("],\"corners\":[");
            bool first = true;
            foreach (KeyValuePair<int, List<double[]>> kv in byCorner)
            {
                kv.Value.Sort(delegate (double[] a, double[] b) { return a[0].CompareTo(b[0]); });
                if (!first) sb.Append(','); first = false;
                sb.Append("{\"n\":").Append(kv.Key).Append(",\"label\":").Append(Json_.S(labels[kv.Key])).Append(",\"lost\":[");
                for (int i = 0; i < kv.Value.Count; i++) { if (i > 0) sb.Append(','); sb.Append(kv.Value[i][1].ToString("0.000", Inv)); }
                sb.Append("],\"dates\":[");
                for (int i = 0; i < kv.Value.Count; i++) { if (i > 0) sb.Append(','); sb.Append(((long)kv.Value[i][0]).ToString(Inv)); }
                sb.Append("]}");
            }
            ir.Sort(delegate (double[] a, double[] b) { return a[0].CompareTo(b[0]); });
            sb.Append("],\"irating\":[");
            for (int i = 0; i < ir.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append("{\"date\":").Append(((long)ir[i][0]).ToString(Inv)).Append(",\"value\":").Append(((int)Math.Round(ir[i][1])).ToString(Inv)).Append(",\"estimate\":true}");
            }
            return sb.Append("]}").ToString();
        }

        // ================================================================================ the words
        // The "never say" list (PLAN 4.4, docs\research 12): the first rule a line breaks, or null. Lint is for a card's main line
        // ("T5: Braked 14 m earlier than the best lap"): it also needs a corner and a number. LintLine is for "try this" and the plan.
        static readonly Regex Corner = new Regex(@"\b(T\d+[a-z]?|Turn \d+[a-z]?)\b", RegexOptions.IgnoreCase);
        public static string Lint(string text) { return LintText(text, true); }
        public static string LintLine(string text) { return LintText(text, false); }
        static string LintText(string text, bool card)
        {
            string t = text ?? "";
            if (t.IndexOf('%') >= 0 || Regex.IsMatch(t, @"\bper ?cent", RegexOptions.IgnoreCase)) return "no percentages";
            if (Regex.IsMatch(t, @"\b(mistakes?|errors?|bad|badly|worse|terrible|poor)\b", RegexOptions.IgnoreCase)) return "no \"mistake\", \"error\" or \"bad\"";
            if (Regex.IsMatch(t, @"\byou (should|must|need to|have to)\b", RegexOptions.IgnoreCase)) return "no \"you should\"";
            int words = 0; foreach (string w in t.Split(new char[] { ' ', '\t', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)) if (Regex.IsMatch(w, "[A-Za-z0-9]")) words++;
            if (words > 14) return "14 words at most";
            if (card)
            {
                // the corner: "T5" / "Turn 5", or a named corner as the card's label ("The Esses: ...")
                Match named = Regex.Match(t, @"^([A-Z][A-Za-z' .-]{1,30}):\s");
                if (!Corner.IsMatch(t) && !named.Success) return "a corner on every card";
                string rest = Corner.Replace(named.Success ? t.Substring(named.Length) : t, "");
                if (!Regex.IsMatch(rest, @"\d")) return "a number on every card";
            }
            return null;
        }
    }

    static partial class Analysis
    {
        internal static string ReviewFile(string id) { return ResolveFile(id); }
        const double RaceRowMin = 0.020;     // W10-C: a race's TIME LOST row under this is noise (seconds a lap, median)

        // iRacing's id of his car (the driver block of DriverCarIdx in DriverInfo.Drivers); "" when the file does not say
        internal static string ReviewCarId(string yaml)
        {
            string me = TrackMaps.YamlValue(yaml ?? "", "DriverCarIdx");
            string b = LapStore.DriverBlock(yaml, me);
            return b.Length > 0 ? TrackMaps.YamlValue(b, "CarID") : "";
        }

        // a part of the workbench reply for the traces route: this lap and the reference, only the files they are in (no 40-file gather)
        internal static byte[] ReviewTraces(string file, int lap, string refSpec, out int code)
        {
            Review.Check();
            return BuildChannels(file, lap, refSpec, Review.TraceChannels, null, false, out code, "");
        }

        sealed class RvCard
        {
            public CoachRow Row; public int Rank; public double Lost; public string Code = "", Phase = "", Happened = "", Try = "", Check = "", Sample = "";
            public bool CleanAir; public LapTrace Lap;
            // the same facts as numbers (W2, audit item 16: the page lays these out and never parses the sentences): the measured
            // difference (metres for brake / throttle, speed in Unit for entry / min / exit), the brake board, the sample counts
            public double Value = double.NaN; public string Unit = "", Board = ""; public int Hit, Of, OnLap;
            // 60 Hz deep-physics cause & telemetry chips (eliminates NO SINGLE CAUSE when basic 5-point thresholds don't fire)
            public string DeepCode = "", DeepLabel = "", DeepTry = "";
            public List<string> DeepChips = new List<string>();
        }

        // Fast 60 Hz corner physics probe on the example lap vs reference lap (Brake, Throttle, ABS, Steer, LongAccel, Speed, Rear wheels)
        sealed class DeepPhys { public double AbsSec, CoastSec, TrailSec, PeakSteerDeg, PeakBrakeG, LiftSec, SpinSec; }
        static readonly string[] RvDeepChans = { "Brake", "Throttle", "BrakeABSactive", "SteeringWheelAngle", "LongAccel", "Speed", "LRspeed", "RRspeed" };

        static DeepPhys MeasureDeepCorner(LapTrace lt, Met m)
        {
            DeepPhys dp = new DeepPhys();
            if (lt == null || m == null || lt.LengthM <= 10 || lt.Metres < 20) return dp;
            try
            {
                int M = lt.Metres, N = M + 1; double L = lt.LengthM;
                List<Chan> chans = new List<Chan>();
                foreach (string nm in RvDeepChans) { Chan ch = new Chan(); ch.Key = nm; ch.Name = nm; chans.Add(ch); }
                float[][] C = LapChannels(lt, chans, N, true);
                bool hasBrk = chans[0].Ok, hasThr = chans[1].Ok, hasAbs = chans[2].Ok, hasStr = chans[3].Ok, hasLon = chans[4].Ok, hasSpd = chans[5].Ok, hasRear = chans[6].Ok && chans[7].Ok;
                double z0 = m.HasBrake ? DistNorm(m.BrakeM, L) : DistNorm(m.P0 * L, L);
                double z1 = DistNorm(m.P1 * L, L);
                double span = Fwd(z0, z1, L);
                if (span < 15 || span > L * 0.45) { z0 = DistNorm(m.P0 * L, L); span = Fwd(z0, z1, L); }
                int i0 = (int)Math.Round(z0 * M / L) % M;
                int cnt = Math.Min(M, (int)Math.Floor(span * M / L) + 1);
                double apexD = Fwd(z0, DistNorm(m.Pa * L, L), L);
                double postPeakThr = 0; bool afterApex = false;
                for (int k = 0; k < cnt; k++)
                {
                    int idx = (i0 + k) % M;
                    double d0 = idx * L / M, d1 = (idx + 1) * L / M;
                    double dt = Math.Max(0, TAt(lt, d1) - TAt(lt, d0));
                    if (dt <= 0 || dt > 1.0) continue;
                    double distInZone = k * (L / M);
                    if (distInZone >= apexD * 0.85) afterApex = true;
                    float brk = hasBrk ? C[0][idx] : 0f;
                    float thr = hasThr ? C[1][idx] : 0f;
                    float abs = hasAbs ? C[2][idx] : 0f;
                    double strDeg = hasStr ? Math.Abs(C[3][idx] * 180.0 / Math.PI) : 0;
                    double brkG = hasLon ? (-C[4][idx] / 9.80665) : 0;
                    float spd = hasSpd ? C[5][idx] : 0f;
                    if (abs > 0.5f && brk > 0.10f) dp.AbsSec += dt;
                    if (brk < 0.02f && thr < 0.05f) dp.CoastSec += dt;
                    if (brk > 0.02f && strDeg > 10.0) dp.TrailSec += dt;
                    if (strDeg > dp.PeakSteerDeg) dp.PeakSteerDeg = strDeg;
                    if (brk > 0.10f && brkG > dp.PeakBrakeG) dp.PeakBrakeG = brkG;
                    if (afterApex && hasThr)
                    {
                        if (thr > postPeakThr) postPeakThr = thr;
                        else if (postPeakThr >= 0.40 && thr <= postPeakThr - 0.25) dp.LiftSec += dt;
                    }
                    if (hasRear && hasSpd && spd > 8.0f && thr > 0.15f && brk < 0.05f)
                    {
                        float rw = Math.Max(C[6][idx], C[7][idx]);
                        if (rw > spd * 1.08f) dp.SpinSec += dt;
                    }
                }
            }
            catch { }
            return dp;
        }

        static void ApplyDeepPhysics(RvCard c, LapTrace rf, LapTrace ex, Met m, bool advice)
        {
            if (rf == null || ex == null || m == null) return;
            DeepPhys a = MeasureDeepCorner(ex, m), b = MeasureDeepCorner(rf, m);
            double dAbs = a.AbsSec - b.AbsSec;
            double dCoast = a.CoastSec - b.CoastSec;
            double dTrail = b.TrailSec - a.TrailSec;
            double dSteer = a.PeakSteerDeg - b.PeakSteerDeg;
            double dG = b.PeakBrakeG - a.PeakBrakeG;
            double dLift = a.LiftSec - b.LiftSec;
            double dSpin = a.SpinSec - b.SpinSec;

            List<KeyValuePair<double, string[]>> hits = new List<KeyValuePair<double, string[]>>();
            if (dAbs >= 0.15) hits.Add(new KeyValuePair<double, string[]>(dAbs / 0.15, new[] { "abs", "ABS +" + Math.Round(dAbs * 1000).ToString("0", Inv) + " MS", "EASE BRAKE ON TURN-IN", "ABS active " + dAbs.ToString("0.00", Inv) + " s longer on entry", "Ease brake pressure before turn-in" }));
            if (dCoast >= 0.15) hits.Add(new KeyValuePair<double, string[]>(dCoast / 0.15, new[] { "coast", "COAST +" + Math.Round(dCoast * 1000).ToString("0", Inv) + " MS", "BLEND BRAKE TO THROTTLE", "Coasted " + dCoast.ToString("0.00", Inv) + " s longer than the best lap", "Blend brake release straight into throttle" }));
            if (dTrail >= 0.20) hits.Add(new KeyValuePair<double, string[]>(dTrail / 0.20, new[] { "trail", "TRAIL −" + Math.Round(dTrail * 1000).ToString("0", Inv) + " MS", "TRAIL BRAKE DEEPER", "Released brake " + dTrail.ToString("0.00", Inv) + " s earlier than best lap", "Trail brake deeper to the apex" }));
            if (dSteer >= 15.0) hits.Add(new KeyValuePair<double, string[]>(dSteer / 15.0, new[] { "steer", "SCRUB +" + Math.Round(dSteer).ToString("0", Inv) + "° LOCK", "OPEN STEERING ON ENTRY", "Turned wheel " + Math.Round(dSteer).ToString("0", Inv) + " deg wider than best lap", "Open steering to stop front scrub" }));
            if (dG >= 0.12) hits.Add(new KeyValuePair<double, string[]>(dG / 0.12, new[] { "pressure", "BRAKE −" + dG.ToString("0.00", Inv) + " G", "FIRMER INITIAL BRAKE", "Braked " + dG.ToString("0.00", Inv) + " G softer than best lap", "Hit firmer initial brake pressure" }));
            if (dLift >= 0.12) hits.Add(new KeyValuePair<double, string[]>(dLift / 0.12, new[] { "lift", "THROTTLE LIFT +" + Math.Round(dLift * 1000).ToString("0", Inv) + " MS", "SMOOTH EXIT THROTTLE", "Lifted throttle " + dLift.ToString("0.00", Inv) + " s on corner exit", "Wait a beat then feed smooth throttle" }));
            if (dSpin >= 0.10) hits.Add(new KeyValuePair<double, string[]>(dSpin / 0.10, new[] { "spin", "WHEELSPIN +" + Math.Round(dSpin * 1000).ToString("0", Inv) + " MS", "SQUEEZE EXIT THROTTLE", "Rear wheels spun " + dSpin.ToString("0.00", Inv) + " s on exit", "Squeeze throttle smoother on exit" }));
            hits.Sort(delegate (KeyValuePair<double, string[]> x, KeyValuePair<double, string[]> y) { return y.Key.CompareTo(x.Key); });
            if (hits.Count == 0) return;
            for (int i = 0; i < hits.Count && i < 3; i++) c.DeepChips.Add(hits[i].Value[1]);
            if (c.Code.Length == 0)
            {
                string[] top = hits[0].Value;
                c.DeepCode = top[0];
                c.DeepLabel = top[1];
                c.DeepTry = top[2];
                c.Happened = top[3];
                if (advice) c.Try = top[4];
            }
        }

        static string TypeWord(string t)
        {
            string s = (t ?? "").ToLowerInvariant();
            if (s.Contains("race")) return "Race";
            if (s.Contains("qual")) return "Qualify";
            if (s.Contains("test")) return "Test";
            return "Practice";
        }

        static long Ms(DateTime utc) { return utc == DateTime.MinValue ? 0 : (long)(utc - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds; }

        // the session of the file the review is about: the race when the file holds one with laps, else the one with the most laps
        static int PickSession(FileLaps fl, string yaml)
        {
            Dictionary<int, int> count = new Dictionary<int, int>();
            foreach (LapRec l in fl.Laps) { int c; count.TryGetValue(l.SessionNum, out c); count[l.SessionNum] = c + 1; }
            int best = int.MinValue, bestN = -1;
            foreach (KeyValuePair<int, int> kv in count)
            {
                bool race = TypeWord(Career.SessionTypeOf(yaml, kv.Key)) == "Race";
                int score = (race ? 100000 : 0) + kv.Value * 10 + Math.Max(0, kv.Key);
                if (score > best) { best = score; bestN = kv.Key; }
            }
            if (count.Count == 0) { int cn; if (int.TryParse(TrackMaps.YamlValue(yaml ?? "", "CurrentSessionNum"), NumberStyles.Integer, Inv, out cn)) return cn; }
            return bestN;
        }

        // his best at this car and track in OTHER sessions, from the lap-store index (LapStore.Peek: never reads an .ibt). A copy or a cut of
        // this same session (the same start time) is not another session.
        static bool EverBest(FileLaps mine, string mainPath, out string path, out LapRec lap, out FileLaps of)
        {
            path = null; lap = null; of = null;
            string dir = TrackMaps.TelemetryDir;
            if (string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return false;
            foreach (string f in Directory.GetFiles(dir, "*.ibt"))
            {
                if (string.Equals(Path.GetFullPath(f), Path.GetFullPath(mainPath), StringComparison.OrdinalIgnoreCase)) continue;
                FileLaps fl = LapStore.Peek(f);
                if (fl == null || fl.Car != mine.Car || fl.Track != mine.Track || fl.Config != mine.Config) continue;
                if (mine.StartUtc != DateTime.MinValue && fl.StartUtc == mine.StartUtc) continue;
                LapRec b = fl.BestLap;
                if (b != null && (lap == null || b.Time < lap.Time - 1e-9)) { lap = b; path = f; of = fl; }
            }
            return lap != null;
        }

        // track temperature and fuel at the start of a lap (the .ibt's TrackTemp / FuelLevel at the lap's first record), in his units
        static string ConditionsLine(string path, long rec, bool imperial)
        {
            try
            {
                using (IbtFile t = IbtFile.Open(path, true))
                {
                    if (t == null) return "";
                    double[][] v = t.Channels(new string[] { "TrackTemp", "TrackTempCrew", "FuelLevel" }, Math.Max(0, rec), 1);
                    double tc = v[0] != null && v[0].Length > 0 ? v[0][0] : (v[1] != null && v[1].Length > 0 ? v[1][0] : double.NaN);
                    double fuel = v[2] != null && v[2].Length > 0 ? v[2][0] : double.NaN;
                    List<string> parts = new List<string>();
                    // P2 (findings-live-2 item 9): the unit with the number, 75°F / 24°C (a bare 75° is not a temperature anyone can read)
                    if (!double.IsNaN(tc) && tc > -50 && tc < 90) parts.Add("track " + Math.Round(imperial ? tc * 9 / 5 + 32 : tc).ToString("0", Inv) + (imperial ? "°F" : "°C"));
                    if (!double.IsNaN(fuel) && fuel >= 0) parts.Add(imperial ? Math.Round(fuel / 3.785411784, 1).ToString("0.#", Inv) + " gal fuel" : Math.Round(fuel).ToString("0", Inv) + " L fuel");
                    return string.Join(", ", parts.ToArray());
                }
            }
            catch { return ""; }
        }

        static double SpeedIn(double kmh, bool imperial) { return imperial ? kmh / KmhPerMph : kmh; }

        // what was measured, the same rules as the coach (AppendFocus): each typical difference against its noise floor, the side of the apex
        // where the time goes, the biggest difference on that side that LOSES time picks the phase. second = the next fact on that side.
        static string PickCause(CoachRow r, int minSupport, out double value, out string second)
        {
            value = 0; second = "";
            int support = Math.Max(minSupport, (int)Math.Ceiling(r.Lost / 2.0));
            Func<List<double>, double> typical = delegate (List<double> v) { return v.Count >= support ? Median(v) : double.NaN; };
            double br = typical(r.Br), en = typical(r.En), mn = typical(r.Mn), pk = typical(r.Pk), ex = typical(r.Ex);
            bool brake = !double.IsNaN(br) && Math.Abs(br) >= 5 && br < 0, entry = !double.IsNaN(en) && Math.Abs(en) / KmhPerMph >= 3 && en < 0,
                 apex = !double.IsNaN(mn) && Math.Abs(mn) / KmhPerMph >= 3 && mn < 0, pick = !double.IsNaN(pk) && Math.Abs(pk) >= 10 && pk > 0, exit = !double.IsNaN(ex) && Math.Abs(ex) / KmhPerMph >= 3 && ex < 0;
            double tin = Median(r.In), tout = Median(r.Out);
            bool before = double.IsNaN(tout) || (!double.IsNaN(tin) && tin >= tout);
            string code = ""; double size = 0;
            Action<string, bool, double, double> pickIf = delegate (string c, bool ok, double v, double floor) { if (!ok) return; double s = Math.Abs(v) / floor; if (s > size) { size = s; code = c; } };
            Action<bool> side = delegate (bool b4)
            {
                if (b4) { pickIf("brake", brake, br, 5); pickIf("entry", entry, en / KmhPerMph, 3); pickIf("min", apex, mn / KmhPerMph, 3); }
                else { pickIf("pickup", pick, pk, 10); pickIf("exit", exit, ex / KmhPerMph, 3); pickIf("min", apex, mn / KmhPerMph, 3); }
            };
            side(before);
            double other = before ? tout : tin;
            if (code.Length == 0 && !double.IsNaN(other) && other >= CoachMinLoss) { side(!before); if (code.Length > 0) before = !before; }
            switch (code) { case "brake": value = br; break; case "entry": value = en; break; case "min": value = mn; break; case "pickup": value = pk; break; case "exit": value = ex; break; }
            string[] order = before ? new string[] { "brake", "entry", "min" } : new string[] { "pickup", "exit", "min" };
            foreach (string c in order)
            {
                if (c == code) continue;
                bool has = c == "brake" ? brake : c == "entry" ? entry : c == "min" ? apex : c == "pickup" ? pick : exit;
                if (has) { second = c == "brake" ? "braking point" : c == "entry" ? "entry speed" : c == "min" ? "slowest point" : c == "pickup" ? "throttle point" : "exit speed"; break; }
            }
            return code;
        }

        static string PhaseOf(string code) { return code == "brake" ? "brake" : code == "entry" ? "entry" : code == "min" ? "apex" : code == "pickup" ? "throttle" : code == "exit" ? "exit" : ""; }

        static string Happened(string code, double v, double lost, bool imperial)
        {
            string u = imperial ? "mph" : "km/h";
            string sp = Whole(Math.Abs(SpeedIn(v, imperial)));
            switch (code)
            {
                case "brake": return "Braked " + Whole(Math.Abs(v)) + " m earlier than the best lap";
                case "entry": return "Turned in " + sp + " " + u + " slower than the best lap";
                case "min": return sp + " " + u + " slower at the slowest point";
                case "pickup": return "Full throttle " + Whole(Math.Abs(v)) + " m later than the best lap";
                case "exit": return "Left the corner " + sp + " " + u + " slower than the best lap";
            }
            return "No single input explains the " + lost.ToString("0.000", Inv) + " s here";
        }

        // the brake board nearest to the reference's braking point, counted back from the apex: 50 / 100 / 150 / 200 m
        static string Board(Met refM, double L)
        {
            if (refM == null || !refM.HasBrake) return "";
            double d = DeltaM(refM.Pa * L, refM.BrakeM, L);
            if (d <= 0) return "";
            int b = (int)(Math.Round(d / 50.0) * 50); if (b < 50) b = 50; if (b > 200) b = 200;
            return b.ToString(Inv);
        }

        static string TryThis(string code, Met refM, double L)
        {
            switch (code)
            {
                case "brake": { string b = Board(refM, L); return b.Length > 0 ? "Brake at the " + b + " m board" : "Brake later: at the best lap's braking point"; }
                case "entry": return "Carry more speed to the turn-in";
                case "min": return "Keep more speed through the slowest point";
                case "pickup": return "Back on the throttle earlier";
                case "exit": return "Carry more speed onto the exit";
            }
            return "Watch both laps side by side";
        }

        static bool Detected(CornerSet cs, int n)
        {
            if (cs == null) return true;
            foreach (CornerTurn t in cs.Turns) if (t.N == n) return !(t.Source == "lovely" || (t.Source.Length == 0 && cs.Source == "lovely"));
            return cs.Source != "lovely";
        }

        // how Peter says it: the corner's real name when Lovely gave one, else "Turn 5"
        static string Spoken(Met m, bool detected)
        {
            if (!detected && m.Name.Length > 0) return m.Name;
            string l = m.Label ?? "";
            Match x = Regex.Match(l, @"^T(\d+[a-z]?)$", RegexOptions.IgnoreCase);
            return x.Success ? "Turn " + x.Groups[1].Value : (l.Length > 0 ? l : "Turn " + m.N.ToString(Inv));
        }

        static string Lower1(string s) { return string.IsNullOrEmpty(s) ? "" : char.ToLowerInvariant(s[0]) + s.Substring(1); }

        // compare laps with the reference corner by corner (the coach's row: every loss, the losing laps' facts, the typical lap)
        static List<CoachRow> RowsAgainst(LapTrace rf, List<LapTrace> compare)
        {
            List<CoachRow> rows = new List<CoachRow>();
            foreach (Met bm in rf.Corners)
            {
                CoachRow r = new CoachRow(); r.M = bm;
                foreach (LapTrace l in compare)
                {
                    if (SameLap(l, rf) || l.Corners == null) continue;
                    Met a = ByN(l.Corners, bm.N); if (a == null) continue;
                    Diff d = CompareMet(a, bm, rf.LengthM);
                    r.Laps++; r.Loss.Add(d.DTime);
                    if (d.DTime >= CoachMinLoss)
                    {
                        r.Lost++; r.In.Add(d.DIn); r.Out.Add(d.DOut);
                        if (d.HasBr) r.Br.Add(d.DBr); if (d.HasEn) r.En.Add(d.DEn); if (d.HasMn) r.Mn.Add(d.DMn); if (d.HasPk) r.Pk.Add(d.DPk); if (d.HasEx) r.Ex.Add(d.DEx);
                    }
                }
                double med = Median(r.Loss), gap = double.MaxValue;
                foreach (LapTrace l in compare)
                {
                    if (SameLap(l, rf)) continue; Met a = ByN(l.Corners, bm.N); if (a == null) continue;
                    double g = Math.Abs((a.Time - bm.Time) - med);
                    if (g < gap) { gap = g; r.Example = l; r.ExampleLoss = a.Time - bm.Time; }
                }
                if (r.Laps > 0) rows.Add(r);
            }
            rows.Sort(delegate (CoachRow a, CoachRow b) { return Median(b.Loss).CompareTo(Median(a.Loss)); });
            return rows;
        }

        static RvCard MakeCard(CoachRow r, int minSupport, bool advice, LapTrace rf, bool imperial)
        {
            RvCard c = new RvCard(); c.Row = r; c.Lost = Median(r.Loss); c.Lap = r.Example;
            double v = 0; string second = "";
            if (r.Lost > 0) c.Code = PickCause(r, minSupport, out v, out second);
            c.Phase = PhaseOf(c.Code);
            c.Happened = Happened(c.Code, v, c.Lost, imperial);
            c.Try = advice ? TryThis(c.Code, r.M, rf.LengthM) : "";
            if (c.Code == "brake" || c.Code == "pickup") { c.Value = Math.Round(Math.Abs(v)); c.Unit = "m"; }
            else if (c.Code.Length > 0) { c.Value = Math.Round(Math.Abs(SpeedIn(v, imperial))); c.Unit = imperial ? "mph" : "km/h"; }
            if (advice && c.Code == "brake") c.Board = Board(r.M, rf.LengthM);
            c.Check = advice ? second : "";
            ApplyDeepPhysics(c, rf, r.Example, r.M, advice);
            return c;
        }

        // a clip of the lap the card shows, when the recorder kept one: its id and the second the corner's run-up starts
        static string ClipJson(string file, LapTrace lap, double p0)
        {
            try
            {
                if (lap == null || lap.Tm == null) return "null";
                RecClip c = Recorder.ClipForShare(Path.GetFileName(file) + ":" + lap.Lap.ToString(Inv));
                if (c == null || c.Id.Length == 0) return "null";
                return "{\"id\":" + Json_.S(c.Id) + ",\"at\":" + F(Math.Max(0, c.LapStartOffset + CueAt(lap, p0)), "0.0") + "}";
            }
            catch { return "null"; }
        }

        static void AppendCorner(StringBuilder sb, Met m, CornerSet cs)
        {
            sb.Append("{\"n\":").Append(m.N).Append(",\"label\":").Append(Json_.S(m.Label)).Append(",\"name\":").Append(Json_.S(m.Name))
              .Append(",\"detected\":").Append(Detected(cs, m.N) ? "true" : "false")
              .Append(",\"p0\":").Append(F(m.P0, "0.0000")).Append(",\"pa\":").Append(F(m.Pa, "0.0000")).Append(",\"p1\":").Append(F(m.P1, "0.0000")).Append('}');
        }

        static void AppendCard(StringBuilder sb, RvCard c, string file, CornerSet cs)
        {
            sb.Append("{\"rank\":").Append(c.Rank).Append(",\"corner\":"); AppendCorner(sb, c.Row.M, cs);
            sb.Append(",\"lost\":").Append(F(c.Lost, "0.000")).Append(",\"happened\":").Append(Json_.S(c.Happened)).Append(",\"tryThis\":").Append(Json_.S(c.Try))
              .Append(",\"sample\":").Append(Json_.S(c.Sample)).Append(",\"phase\":").Append(Json_.S(c.Phase)).Append(",\"clip\":").Append(ClipJson(file, c.Lap, c.Row.M.P0));
            // the structured facts (W2): what the page shows; happened / tryThis / sample stay for the lint and older readers
            sb.Append(",\"value\":").Append(double.IsNaN(c.Value) ? "null" : c.Value.ToString("0", Inv)).Append(",\"unit\":").Append(Json_.S(c.Unit))
              .Append(",\"board\":").Append(c.Board.Length > 0 ? c.Board : "null").Append(",\"advice\":").Append(c.Try.Length > 0 ? "true" : "false")
              .Append(",\"hit\":").Append(c.Hit).Append(",\"of\":").Append(c.Of).Append(",\"onLap\":").Append(c.OnLap);
            if (c.CleanAir) sb.Append(",\"cleanAir\":true,\"lap\":").Append(c.Lap != null ? c.Lap.Lap : 0);
            if (c.DeepLabel.Length > 0 || c.DeepChips.Count > 0)
            {
                sb.Append(",\"deep\":{\"code\":").Append(Json_.S(c.DeepCode)).Append(",\"label\":").Append(Json_.S(c.DeepLabel))
                  .Append(",\"try\":").Append(Json_.S(c.DeepTry)).Append(",\"chips\":[");
                for (int i = 0; i < c.DeepChips.Count; i++) { if (i > 0) sb.Append(','); sb.Append(Json_.S(c.DeepChips[i])); }
                sb.Append("]}");
            }
            sb.Append('}');
        }

        static string Plural(int n, string one) { return n == 1 ? one : one + "s"; }

        // ---------------------------------------------------------------- the build (a whenFree job; never a request thread)
        internal static string BuildReview(string file, string sig, string units, out string cornersJson)
        {
            cornersJson = null;
            bool imperial = units != "metric";
            Review.Check();
            FileLaps fl = LapStore.ForFile(file);
            Review.Check();
            if (fl == null) return null;
            string yaml = "";
            using (IbtFile t = IbtFile.Open(file, false)) if (t != null) yaml = t.Yaml;
            int sn = PickSession(fl, yaml);
            List<LapRec> laps = sn < 0 ? new List<LapRec>(fl.Laps) : LapStore.OfSession(fl, sn);
            string type = TypeWord(Career.SessionTypeOf(yaml, sn));
            LapRec best = LapStore.Best(laps);
            int counted = 0; foreach (LapRec l in laps) if (l.Counted) counted++;

            // a race's session and corners first: the race story names each incident's turn from them (W27-A)
            Sess s = null; CornerSet cs = null;
            if (type == "Race" && laps.Count > 0) { Review.Check(); s = Get(file); Review.Check(); cs = LoadCorners(s); }

            // the race story first (the field log): it does not need a full lap
            Dictionary<string, object> story = null;
            if (type == "Race")
            {
                Review.Check();
                string log = RaceField.LogFor(Path.GetFileName(file), sn);
                string sj = log != null ? Debrief.RaceStory(log) : null;
                if (sj != null) story = new System.Web.Script.Serialization.JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(sj) as Dictionary<string, object>;
                PlaceRule.Apply(story, yaml, sn);     // W1-12: the same start and finish place the YouTube pack uses
                // W46-C: an official race names its series (the schedule's car + track + week match; "" when none or not official)
                Dictionary<string, object> sr = story != null && story.ContainsKey("result") ? story["result"] as Dictionary<string, object> : null;
                if (sr != null) { object of; sr["series"] = sr.TryGetValue("official", out of) && of is bool && (bool)of ? Official.SeriesLabelFor(fl.Car, fl.Track, fl.StartUtc) : ""; }
                if (story != null) { Review.Check(); RaceExtras(story, log, file, best != null ? best.N : 0, fl.Track, laps, cs); }
            }

            StringBuilder sb = new StringBuilder(16000);
            sb.Append("{\"state\":\"ready\",\"v\":").Append(Review.Version).Append(",\"sig\":").Append(Json_.S(sig)).Append(",\"units\":").Append(Json_.S(imperial ? "imperial" : "metric"));
            sb.Append(",\"session\":{\"id\":").Append(Json_.S(Path.GetFileName(file))).Append(",\"track\":").Append(Json_.S(fl.Track)).Append(",\"config\":").Append(Json_.S(fl.Config))
              .Append(",\"car\":").Append(Json_.S(fl.Car)).Append(",\"carId\":").Append(Json_.S(ReviewCarId(yaml))).Append(",\"trackId\":").Append(Json_.S(fl.TrackId))
              .Append(",\"type\":").Append(Json_.S(type)).Append(",\"sessionNum\":").Append(sn)
              .Append(",\"date\":").Append(Ms(fl.StartUtc).ToString(Inv)).Append(",\"laps\":").Append(laps.Count).Append(",\"clean\":").Append(counted)
              .Append(",\"best\":").Append(best == null ? "null" : "{\"lap\":" + best.N + ",\"time\":" + F(best.Time, "0.000") + "}");

            if (laps.Count == 0)
            {
                // nothing to compare: the facts there are, and the race story when there is one
                sb.Append(",\"ref\":null,\"result\":"); AppendResult(sb, story);
                sb.Append(",\"conditions\":\"\"}");
                sb.Append(",\"cards\":[],\"plan\":\"\",\"race\":"); AppendRace(sb, story, null, null, file, null, null);
                sb.Append(",\"map\":{\"key\":\"\",\"id\":").Append(TrackIdNum(fl.TrackId)).Append(",\"lap\":null,\"gain\":[],\"marks\":[]}");
                sb.Append(",\"laps\":[],\"optimal\":null,\"note\":").Append(Json_.S("No full lap yet")).Append(",\"noteCode\":\"no-lap\"}");
                return sb.ToString();
            }

            if (s == null) { Review.Check(); s = Get(file); Review.Check(); cs = LoadCorners(s); }
            Dictionary<long, LapTrace> byRec = new Dictionary<long, LapTrace>();
            foreach (LapTrace lt in s.Laps) if (lt.Tm != null && !lt.Partial) byRec[lt.RecA] = lt;
            List<LapTrace> traces = new List<LapTrace>(), countedTr = new List<LapTrace>();
            Dictionary<LapTrace, LapRec> recOf = new Dictionary<LapTrace, LapRec>();
            foreach (LapRec r in laps)
            {
                LapTrace lt; if (!byRec.TryGetValue(r.StartRecord, out lt)) continue;
                Measure(lt, cs); traces.Add(lt); recOf[lt] = r;
                if (r.Counted) countedTr.Add(lt);
            }
            LapTrace bestTr = null; foreach (LapTrace lt in countedTr) if (best != null && recOf[lt] == best) bestTr = lt;

            // the reference
            LapTrace rf = null; string refKind = "", refFile = file; LapRec refRec = null; long refDate = Ms(fl.StartUtc); Sess refSess = null;
            if (counted >= 3 && bestTr != null) { rf = bestTr; refKind = "session"; refRec = best; }
            else
            {
                string ep; LapRec er; FileLaps ef;
                if (EverBest(fl, file, out ep, out er, out ef))
                {
                    Review.Check();
                    Sess es = Get(ep);
                    Review.Check();
                    foreach (LapTrace lt in es.Laps) if (lt.RecA == er.StartRecord && lt.Tm != null && !lt.Partial) rf = lt;
                    if (rf != null) { Measure(rf, cs); refKind = "ever"; refFile = ep; refRec = er; refDate = Ms(ef.StartUtc); refSess = es; }
                }
                if (rf == null && bestTr != null && countedTr.Count >= 2) { rf = bestTr; refKind = "session"; refRec = best; }
            }
            string refCond = rf != null ? ConditionsLine(refFile, refRec.StartRecord, imperial) : "";
            sb.Append(",\"ref\":");
            if (rf == null) sb.Append("null");
            else sb.Append("{\"kind\":").Append(Json_.S(refKind)).Append(",\"lap\":").Append(refRec.N).Append(",\"time\":").Append(F(refRec.Time, "0.000"))
                   .Append(",\"date\":").Append(refDate.ToString(Inv)).Append(",\"conditions\":").Append(Json_.S(refCond)).Append(",\"file\":").Append(Json_.S(Path.GetFileName(refFile))).Append('}');
            sb.Append(",\"result\":"); AppendResult(sb, story);
            sb.Append(",\"conditions\":").Append(Json_.S(best != null ? ConditionsLine(file, best.StartRecord, imperial) : "")).Append('}');

            // the cards
            bool haveMap = cs != null && cs.Turns != null && cs.Turns.Count > 0 && rf != null && rf.Corners.Count > 0;
            bool habits = rf != null && refKind == "session" && counted >= 3;
            List<RvCard> cards = new List<RvCard>(); List<CoachRow> rows = new List<CoachRow>();
            List<LapTrace> compare = new List<LapTrace>();
            string note = null, noteCode = null;      // noteCode: the same note as a code the page turns into its label (W2)
            if (habits)
            {
                // laps in his rhythm only (within 2 % of the best): a start, a traffic or a cool-down lap is not a habit (the coach's rule)
                foreach (LapTrace lt in countedTr) if (!SameLap(lt, rf) && lt.Time <= rf.Time * 1.02) compare.Add(lt);
                if (compare.Count < 2) habits = false; // never invent a "habit" from 1 lap after the 2 % rhythm filter
            }
            else if (rf != null)
            {
                foreach (LapTrace lt in countedTr) if (!SameLap(lt, rf)) compare.Add(lt);
                if (compare.Count == 0 && counted == 0)
                {
                    // P3 (item 1): lap 1 (a standing start, an out-lap) is the subject only when no flying lap has a trace
                    LapTrace q = null; bool qFly = false;
                    foreach (LapTrace lt in traces)
                    {
                        if (!(lt.Clean || lt.Skip == "off")) continue;
                        bool fly = lt.Lap > 1;
                        if (q == null || (fly && !qFly) || (fly == qFly && lt.Time < q.Time)) { q = lt; qFly = fly; }
                    }
                    if (q != null && !SameLap(q, rf)) compare.Add(q);
                }
            }
            if (haveMap && compare.Count > 0) rows = RowsAgainst(rf, compare);
            if (habits)
            {
                foreach (CoachRow r in rows)
                {
                    if (cards.Count >= 3) break;
                    double med = Median(r.Loss);
                    if (double.IsNaN(med) || med < CoachMinLoss) break;
                    RvCard c = MakeCard(r, 2, true, rf, imperial); c.Rank = cards.Count + 1;
                    c.Sample = "in " + r.Lost + " of " + r.Laps + " clean " + Plural(r.Laps, "lap"); c.Hit = r.Lost; c.Of = r.Laps;
                    cards.Add(c);
                }
                if (cards.Count == 0) { note = haveMap ? "No corner lost 0.05 s lap after lap" : "No corner map for this track yet"; noteCode = haveMap ? "no-loss" : "no-map"; }
            }
            else
            {
                // under 3 clean laps: the one costliest corner, with numbers and no advice
                if (rows.Count > 0 && Median(rows[0].Loss) > 0)
                {
                    RvCard c = MakeCard(rows[0], 1, false, rf, imperial); c.Rank = 1;
                    c.Sample = counted == 0 ? "on the quickest full lap" : "in " + rows[0].Lost + " of " + rows[0].Laps + " clean " + Plural(rows[0].Laps, "lap");
                    if (counted == 0) c.OnLap = rows[0].Example != null ? rows[0].Example.Lap : 0; else { c.Hit = rows[0].Lost; c.Of = rows[0].Laps; }
                    cards.Add(c);
                }
                if (rf == null) { note = "First drive here: nothing to compare with yet"; noteCode = "first"; }
                else if (!haveMap) { note = "No corner map for this track yet"; noteCode = "no-map"; }
                else { note = (counted == 0 ? "No clean lap" : "Only " + counted + " clean " + Plural(counted, "lap")) + ": the costliest corner, no advice"; noteCode = counted == 0 ? "no-clean" : "few-clean"; }
            }
            sb.Append(",\"cards\":[");
            for (int i = 0; i < cards.Count; i++) { if (i > 0) sb.Append(','); AppendCard(sb, cards[i], file, cs); }
            sb.Append("],\"plan\":");
            string plan = "";
            if (habits && cards.Count > 0)
            {
                RvCard c = cards[0];
                // one line, a corner and a number: the board when the brake is the cause, else what the corner is worth
                string head = "Next time: " + Spoken(c.Row.M, Detected(cs, c.Row.M.N)) + ", " + Lower1(c.Try) + (Regex.IsMatch(c.Try, @"\d") ? "" : ", worth " + F(c.Lost, "0.000") + " s");
                plan = head + (c.Check.Length > 0 ? ", check the " + c.Check : "");
                if (Review.Lint(plan) != null) plan = head;
            }
            sb.Append(Json_.S(plan));

            // the race story: positions, pace against the field, the three costliest corners, one clean-air card
            RvCard air = null;
            if (story != null && rf != null && haveMap)
            {
                List<int> airLaps = new List<int>();
                foreach (object o in story.ContainsKey("air") ? story["air"] as object[] ?? new object[0] : new object[0]) airLaps.Add(Convert.ToInt32(o, Inv));
                LapTrace q = null;
                foreach (LapTrace lt in countedTr) if (!SameLap(lt, rf) && airLaps.Contains(lt.Lap) && (q == null || lt.Time < q.Time)) q = lt;
                if (q != null)
                {
                    List<CoachRow> ar = RowsAgainst(rf, new List<LapTrace> { q });
                    if (ar.Count > 0 && Median(ar[0].Loss) >= CoachMinLoss)
                    {
                        air = MakeCard(ar[0], 1, true, rf, imperial); air.Rank = 1; air.CleanAir = true; air.Sample = "clean-air lap " + q.Lap; air.OnLap = q.Lap;
                    }
                }
            }
            sb.Append(",\"race\":"); AppendRace(sb, story, rows, air, file, cs, story != null && rf != null ? CleanHere(rf, traces) : null);

            // the map: where the typical lap lost (-) or gained (+) time against the reference, per 1 % of the lap
            LapTrace mapLap = null;
            if (rf != null)
            {
                if (compare.Count > 0)
                {
                    List<double> times = new List<double>(); foreach (LapTrace lt in compare) times.Add(lt.Time);
                    double med = Median(times); foreach (LapTrace lt in compare) if (mapLap == null || Math.Abs(lt.Time - med) < Math.Abs(mapLap.Time - med)) mapLap = lt;
                }
            }
            sb.Append(",\"map\":{\"key\":").Append(Json_.S(s.Key)).Append(",\"id\":").Append(TrackIdNum(s.TrackId)).Append(",\"lap\":").Append(mapLap != null ? mapLap.Lap.ToString(Inv) : "null").Append(",\"gain\":[");
            if (mapLap != null)
            {
                double[] rawG = new double[100];
                for (int i = 0; i < 100; i++)
                {
                    double a = i / 100.0, b = (i + 1) / 100.0;
                    rawG[i] = Span(rf, a * rf.LengthM, b * rf.LengthM) - Span(mapLap, a * mapLap.LengthM, b * mapLap.LengthM);
                }
                // 3-bin circular average eliminates raw 1%-bin braking dipoles while keeping total sum mathematically identical to best - lap
                for (int i = 0; i < 100; i++)
                {
                    if (i > 0) sb.Append(',');
                    double sm = (rawG[(i + 99) % 100] + rawG[i] + rawG[(i + 1) % 100]) / 3.0;
                    sb.Append(F(sm, "0.000"));
                }
            }
            sb.Append("],\"marks\":[");
            for (int i = 0; i < cards.Count; i++) { if (i > 0) sb.Append(','); sb.Append("{\"n\":").Append(cards[i].Rank).Append(",\"p\":").Append(F(cards[i].Row.M.Pa, "0.0000")).Append(",\"label\":").Append(Json_.S(cards[i].Row.M.Label)).Append('}'); }
            sb.Append("]}");

            // every full lap of the session (lap truth from the lap store), its iRacing sectors
            List<int> incLaps = IncidentLaps(story);
            sb.Append(",\"laps\":[");
            for (int i = 0; i < laps.Count; i++)
            {
                LapRec r = laps[i]; LapTrace lt; byRec.TryGetValue(r.StartRecord, out lt);
                if (i > 0) sb.Append(',');
                string why = WhyCode(r, incLaps);
                sb.Append("{\"n\":").Append(r.N).Append(",\"time\":").Append(F(r.Time, "0.000")).Append(",\"counted\":").Append(r.Counted ? "true" : "false")
                  .Append(",\"why\":").Append(Json_.S(r.Counted ? "" : LapRules.Words(why))).Append(",\"whyCode\":").Append(Json_.S(why)).Append(",\"sectors\":[");
                if (lt != null && lt.SectorT != null) for (int k = 0; k < lt.SectorT.Length; k++) { if (k > 0) sb.Append(','); sb.Append(F(lt.SectorT[k], "0.000")); }
                sb.Append("],\"pb\":").Append(r == best ? "true" : "false").Append('}');
            }
            sb.Append(']');

            // the theoretical best: the quickest of the 24 mini-sectors over the laps that may be joined (counted, no off-track at all), with their dates
            List<LapTrace> pool = new List<LapTrace>();
            foreach (LapTrace lt in countedTr) if (Pure(lt) && lt.Mini != null && lt.Mini.Length == 24) pool.Add(lt);
            Dictionary<string, long> dateOf = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase); dateOf[file] = Ms(fl.StartUtc);
            if (refSess != null)
            {
                dateOf[refFile] = refDate;
                foreach (LapTrace lt in refSess.Laps) if (Pure(lt) && lt.Mini != null && lt.Mini.Length == 24 && Math.Abs(lt.LengthM - s.LengthM) <= 1) pool.Add(lt);
            }
            sb.Append(",\"optimal\":");
            if (pool.Count == 0) sb.Append("null");
            else
            {
                double total = 0; StringBuilder from = new StringBuilder();
                for (int k = 0; k < 24; k++)
                {
                    LapTrace src = null;
                    foreach (LapTrace lt in pool) if (src == null || lt.Mini[k] < src.Mini[k] - 1e-9 || (Math.Abs(lt.Mini[k] - src.Mini[k]) <= 1e-9 && Better(lt, src))) src = lt;
                    total += src.Mini[k];
                    long dt; if (!dateOf.TryGetValue(src.Path, out dt)) dt = 0;
                    if (k > 0) from.Append(',');
                    from.Append("{\"sector\":").Append(k + 1).Append(",\"lap\":").Append(src.Lap).Append(",\"date\":").Append(dt.ToString(Inv))
                      .Append(",\"time\":").Append(F(src.Mini[k], "0.0000")).Append('}');     // W27-A: four decimals, so the 24 still add up to time within 0.002 s
                }
                sb.Append("{\"time\":").Append(F(total, "0.000")).Append(",\"from\":[").Append(from).Append("]}");
            }
            sb.Append(",\"note\":").Append(note == null ? "null" : Json_.S(note)).Append(",\"noteCode\":").Append(noteCode == null ? "null" : Json_.S(noteCode)).Append('}');

            cornersJson = CornerTable(sig, imperial, traces, recOf, best, rf, refRec, refFile, cs);
            return sb.ToString();
        }

        static string TrackIdNum(string id) { int n; return int.TryParse(id ?? "", NumberStyles.Integer, Inv, out n) ? n.ToString(Inv) : "null"; }

        static void AppendResult(StringBuilder sb, Dictionary<string, object> story)
        {
            Dictionary<string, object> r = story != null && story.ContainsKey("result") ? story["result"] as Dictionary<string, object> : null;
            if (r == null) { sb.Append("null"); return; }
            Func<string, string> num = delegate (string k) { object o; return r.TryGetValue(k, out o) && o != null ? Convert.ToString(o, Inv) : "null"; };
            object irv; story.TryGetValue("myIR", out irv);
            sb.Append("{\"finish\":").Append(num("finishPosition")).Append(",\"start\":").Append(num("startPosition")).Append(",\"field\":").Append(story.ContainsKey("field") ? Convert.ToString(story["field"], Inv) : "null")
              .Append(",\"inc\":").Append(num("incidents")).Append(",\"irating\":").Append(num("iratingChange")).Append(",\"ir\":").Append(irv != null && Convert.ToInt32(irv, Inv) > 0 ? Convert.ToString(irv, Inv) : "null");
            // W46-B/C: the incident limit (null = none or not known), official, a field with AI cars, the strength of field, the series label
            Func<string, bool> flag = delegate (string k) { object o; return r.TryGetValue(k, out o) && o is bool && (bool)o; };
            Func<string, int> whole = delegate (string k) { object o; if (!r.TryGetValue(k, out o) || o == null) return 0; try { return Convert.ToInt32(o, Inv); } catch { return 0; } };
            object so; string series = r.TryGetValue("series", out so) && so != null ? Convert.ToString(so, Inv) : "";
            sb.Append(",\"incLimit\":").Append(whole("incLimit") > 0 ? whole("incLimit").ToString(Inv) : "null").Append(",\"official\":").Append(flag("official") ? "true" : "false")
              .Append(",\"ai\":").Append(flag("ai") ? "true" : "false").Append(",\"sof\":").Append(whole("sof") > 0 ? whole("sof").ToString(Inv) : "null").Append(",\"series\":").Append(Json_.S(series)).Append('}');
        }

        // W11-C: what the race story gains from the field log and the recording, kept in the story for AppendRace.
        // ahead: per lap of the chart, his gap to the car directly ahead in his class at his own line crossing (the field log
        // RaceField.LogFor joined: the same file the positions and gaps come from; a lap he led, or the log missed, is NaN).
        // incidents: the recorder sidecar's (Debrief.RaceIncidents, verified recording only); none = null.
        static void RaceExtras(Dictionary<string, object> story, string log, string file, int bestLap, string track, List<LapRec> laps, CornerSet cs)
        {
            // W27-A: his pace is the median of his counted laps (RACES' MEDIAN, library.pace.median), never the field log's cm
            double paceMine = PaceMine(laps);
            if (!double.IsNaN(paceMine)) story["paceMine"] = paceMine;
            RfData d = log != null ? RfData.FromJson(log) : null;
            RfCar me = d != null && d.Me >= 0 ? d.Car(d.Me) : null;
            object[] pl = story.ContainsKey("positionByLap") ? story["positionByLap"] as object[] ?? new object[0] : new object[0];
            if (me != null)
            {
                double[] ahead = new double[pl.Length];
                for (int n = 1; n <= pl.Length; n++)
                {
                    double mine = double.NaN, near = double.NaN;
                    foreach (RfLap l in me.Laps) if (l.N == n) mine = l.E;
                    if (!double.IsNaN(mine))
                        foreach (RfCar c in d.Cars)
                        {
                            if (c.Idx == d.Me || c.Cls != me.Cls) continue;
                            foreach (RfLap l in c.Laps) if (l.N == n && !double.IsNaN(l.E) && l.E < mine && (double.IsNaN(near) || l.E > near)) near = l.E;
                        }
                    ahead[n - 1] = double.IsNaN(mine) || double.IsNaN(near) ? double.NaN : mine - near;
                }
                story["aheadByLap"] = ahead;
                string br = BestRank(d);
                if (br != null) story["bestRank"] = br;
                // W27-A: LED FROM is the lap he first crossed the line in P1, from the field log (Debrief.FirstLeadLap, the lap RACES'
                // LEAD · L10 shows); the page falls back to its positions only when there is no field log
                int lead = Debrief.FirstLeadLap(d);
                if (lead > 0) story["ledFrom"] = lead;
            }
            List<Dictionary<string, object>> corners = IncidentCorners(d, cs);
            List<KeyValuePair<int, string>> inc = Debrief.RaceIncidents(file, bestLap, track, corners);
            if (inc != null) story["incidentList"] = inc;
            double cost = IncidentCost(inc, laps);
            if (!double.IsNaN(cost)) story["incidentCost"] = cost;
        }

        // W27-A: the corners an incident is placed in: the field log's when it has them, else the review's own turns (the log of a
        // track with no Lovely corners has none, cornerSrc none: Road America 4 Dec showed no turn although REVIEW knew T1, T3, T4).
        // {p0, p1, label} as Debrief.RaceIncidents reads them; the label is the one the TIME LOST rows use.
        internal static List<Dictionary<string, object>> IncidentCorners(RfData d, CornerSet cs)
        {
            List<Dictionary<string, object>> corners = new List<Dictionary<string, object>>();
            if (d != null)
                foreach (RfCorner c in d.Corners)
                {
                    Dictionary<string, object> x = new Dictionary<string, object>();
                    x["p0"] = c.P0; x["p1"] = c.P1; x["label"] = c.Lab; corners.Add(x);
                }
            if (corners.Count == 0 && cs != null && cs.Turns != null)
                foreach (CornerTurn t in cs.Turns)
                {
                    Dictionary<string, object> x = new Dictionary<string, object>();
                    x["p0"] = t.P0; x["p1"] = t.P1; x["label"] = LabelOf(t); corners.Add(x);
                }
            return corners;
        }

        // W27-A: the median of his counted laps (the figure RACES shows as MEDIAN); NaN = no counted lap with a time
        internal static double PaceMine(List<LapRec> laps)
        {
            List<double> t = new List<double>();
            if (laps != null) foreach (LapRec l in laps) if (l.Counted && l.Time > 0) t.Add(l.Time);
            return Median(t);
        }

        // the laps (1 and up) the recorder saw an incident in, each once
        static List<int> IncidentLaps(Dictionary<string, object> story)
        {
            List<int> r = new List<int>();
            List<KeyValuePair<int, string>> inc = story != null && story.ContainsKey("incidentList") ? story["incidentList"] as List<KeyValuePair<int, string>> : null;
            if (inc != null) foreach (KeyValuePair<int, string> k in inc) if (k.Key >= 1 && !r.Contains(k.Key)) r.Add(k.Key);
            return r;
        }

        // W27-A: the reason a lap shows. iRacing's "not counted" on a lap that had an incident is the incident (4 Dec laps 2, 3, 4 read
        // NOT COUNTED while lap 7 read INCIDENT; all four had one): the lap store's flag or the recorder's incident list says so.
        internal static string WhyCode(LapRec r, List<int> incLaps)
        {
            if (r == null) return "";
            if (r.Why == "not-best" && (r.Incident || (incLaps != null && incLaps.Contains(r.N)))) return "incident";
            return r.Why ?? "";
        }

        // W18-C: what his incident laps cost him: the sum, over each lap that carries an incident (lap 0 = before lap 1 is no lap), of that
        // lap's time minus the median of his clean (counted) laps; a lap under the median adds nothing. NaN = no incident lap, no timed
        // incident lap, or no median. The caller writes it to the thousandth.
        // W27-A: a lap with no time of iRacing's, through the pits, the out lap or a part lap is skipped: its time holds the standing
        // start or the stop, not the incident.
        internal static double IncidentCost(List<KeyValuePair<int, string>> inc, List<LapRec> laps)
        {
            if (inc == null || laps == null) return double.NaN;
            List<double> clean = new List<double>();
            foreach (LapRec l in laps) if (l.Counted && l.Time > 0) clean.Add(l.Time);
            if (clean.Count == 0) return double.NaN;
            double med = Median(clean), sum = 0; bool any = false;
            List<int> seen = new List<int>();
            foreach (KeyValuePair<int, string> k in inc)
            {
                if (k.Key < 1 || seen.Contains(k.Key)) continue;
                seen.Add(k.Key);
                foreach (LapRec l in laps)
                    if (l.N == k.Key && l.Time > 0 && !NotARaceLap(l.Why)) { any = true; if (l.Time > med) sum += l.Time - med; break; }
            }
            return any ? Math.Round(sum, 3) : double.NaN;
        }

        static bool NotARaceLap(string why) { return why == "no-time" || why == "pit" || why == "lap0" || why == "short"; }

        // W12-B: his best lap's place among the cars of his class, from the field log's result best laps (rb, the sim's own
        // results). rank = 1 + the cars strictly quicker; of = the cars of his class that set a best lap; fastest = the quickest.
        // null when the log has no car for him or he set no best lap. As JSON, ready for AppendRace.
        internal static string BestRank(RfData d)
        {
            RfCar me = d != null && d.Me >= 0 ? d.Car(d.Me) : null;
            if (me == null || me.ResBest <= 0) return null;
            int rank = 1, of = 0; double fastest = me.ResBest;
            foreach (RfCar c in d.Cars)
            {
                if (c.Cls != me.Cls || c.ResBest <= 0) continue;
                of++;
                if (c.Idx != me.Idx && c.ResBest < me.ResBest) rank++;
                if (c.ResBest < fastest) fastest = c.ResBest;
            }
            return "{\"rank\":" + rank.ToString(Inv) + ",\"of\":" + of.ToString(Inv) + ",\"fastest\":" + F(fastest, "0.000") + "}";
        }

        // The race record of /api/review (v 8), as the page reads it. Every array runs per lap of the chart from lap 1; null = not known.
        //   positions [int]      his place at each line crossing (the field log's rank in his class)
        //   gaps [s]             to the class leader at his crossing, thousandths
        //   ahead [s] | null     W11-C: to the car directly ahead in his class at his crossing; null (the key) when no field log
        //   pits [lap]           the laps he pitted
        //   incidents [{lap, corner}] | null   W11-C: the recorder's incidents (lap 0 = before lap 1 or in a hole of the video); W27-A: corner is
        //                        the field log's turn, else the review's own (T3), "" off a turn;
        //                        null when no verified recording; the page draws one tick per lap that has any
        //   incidentCost [s] | null   W18-C: the incident laps' time over his median clean lap, summed (a lap under it adds nothing);
        //                        null when no incident lap or no median; the head says 8x · +4.2 S
        //   bestRank {rank, of, fastest} | null   W12-B: his best lap's place in his class (BEST 58.571 · 10 OF 20 · +0.486) and the
        //                        class's quickest best lap (OPTIMAL ... · FASTEST 58.085); null when no field log or no best lap of his
        //   pace {mine, field, cars}           W27-A: mine = the median of his counted laps (RACES' MEDIAN), field = the class median, the class size
        //   ledFrom lap | null   W27-A: the lap he first crossed the line in P1 (Debrief.FirstLeadLap on the field log, RACES' LEAD · L10);
        //                        null without a field log or a lap in P1 (the page then reads its positions)
        //   corners [{n, label, name, lost, hit, of, cleanHere, cleanOf, clip}]   TIME LOST, at most 3, none under RaceRowMin; hit OF of
        //                        the coach's laps lost there (the cards' figure); W27-A cleanHere OF cleanOf: all his laps clean there (CleanHere)
        //   cleanAir  a card or null
        // The best and optimal laps it is read with are j.session.best and j.optimal (not part of race).
        // W27-A (the lead's ruling on findings-pass-23 item 6): per corner, how many of ALL his laps of the race with a trace were clean
        // there: n = the laps that lost under CoachMinLoss at that corner against the reference (the reference itself is clean), of = the
        // laps measured there (tonight 11, the laps RACES counts in CLEAN 6/11). Not the coach's within-2 % compare set (3 OF 4).
        // corner n -> {clean, of}
        static Dictionary<int, int[]> CleanHere(LapTrace rf, List<LapTrace> laps)
        {
            Dictionary<int, int[]> r = new Dictionary<int, int[]>();
            if (rf == null || rf.Corners == null || laps == null) return r;
            foreach (Met bm in rf.Corners)
            {
                int clean = 0, of = 0;
                foreach (LapTrace l in laps)
                {
                    if (l.Corners == null) continue;
                    Met a = ByN(l.Corners, bm.N); if (a == null) continue;
                    of++;
                    if (SameLap(l, rf) || CompareMet(a, bm, rf.LengthM).DTime < CoachMinLoss) clean++;
                }
                if (of > 0) r[bm.N] = new int[] { clean, of };
            }
            return r;
        }

        static void AppendRace(StringBuilder sb, Dictionary<string, object> story, List<CoachRow> rows, RvCard air, string file, CornerSet cs, Dictionary<int, int[]> here)
        {
            if (story == null) { sb.Append("null"); return; }
            sb.Append("{\"positions\":[");
            object[] pl = story.ContainsKey("positionByLap") ? story["positionByLap"] as object[] ?? new object[0] : new object[0];
            for (int i = 0; i < pl.Length; i++)
            {
                Dictionary<string, object> p = pl[i] as Dictionary<string, object>; object v = p != null && p.ContainsKey("position") ? p["position"] : null;
                if (i > 0) sb.Append(','); sb.Append(v == null ? "null" : Convert.ToString(v, Inv));
            }
            // W9-B: the gap to the leader per lap (null where the log has none) and the laps he pitted, so REVIEW draws the gap line
            sb.Append("],\"gaps\":[");
            StringBuilder pits = new StringBuilder();
            for (int i = 0; i < pl.Length; i++)
            {
                Dictionary<string, object> p = pl[i] as Dictionary<string, object>;
                object g = p != null && p.ContainsKey("gapToLeader") ? p["gapToLeader"] : null;
                if (i > 0) sb.Append(',');
                double gd;
                if (g != null && double.TryParse(Convert.ToString(g, Inv), NumberStyles.Float, Inv, out gd)) sb.Append(F(gd, "0.000")); else sb.Append("null");
                object ps = p != null && p.ContainsKey("pitStop") ? p["pitStop"] : null;
                if (ps is bool && (bool)ps)
                {
                    object lp = p.ContainsKey("lap") ? p["lap"] : null;
                    int ln; if (!int.TryParse(Convert.ToString(lp, Inv), NumberStyles.Integer, Inv, out ln)) ln = i + 1;
                    if (pits.Length > 0) pits.Append(','); pits.Append(ln.ToString(Inv));
                }
            }
            sb.Append("],\"pits\":[").Append(pits.ToString()).Append(']');
            double[] ah = story.ContainsKey("aheadByLap") ? story["aheadByLap"] as double[] : null;
            sb.Append(",\"ahead\":");
            if (ah == null) sb.Append("null");
            else { sb.Append('['); for (int i = 0; i < ah.Length; i++) { if (i > 0) sb.Append(','); sb.Append(double.IsNaN(ah[i]) ? "null" : F(ah[i], "0.000")); } sb.Append(']'); }
            List<KeyValuePair<int, string>> inc = story.ContainsKey("incidentList") ? story["incidentList"] as List<KeyValuePair<int, string>> : null;
            sb.Append(",\"incidents\":");
            if (inc == null) sb.Append("null");
            else
            {
                sb.Append('[');
                for (int i = 0; i < inc.Count; i++) { if (i > 0) sb.Append(','); sb.Append("{\"lap\":").Append(inc[i].Key).Append(",\"corner\":").Append(Json_.S(inc[i].Value)).Append('}'); }
                sb.Append(']');
            }
            sb.Append(",\"incidentCost\":").Append(story.ContainsKey("incidentCost") ? F((double)story["incidentCost"], "0.000") : "null");
            sb.Append(",\"bestRank\":").Append(story.ContainsKey("bestRank") ? (string)story["bestRank"] : "null");
            sb.Append(",\"ledFrom\":").Append(story.ContainsKey("ledFrom") ? Convert.ToString(story["ledFrom"], Inv) : "null");
            Dictionary<string, object> pace = story.ContainsKey("pace") ? story["pace"] as Dictionary<string, object> : null;
            Func<string, string> pv = delegate (string k) { object o; return pace != null && pace.TryGetValue(k, out o) && o != null ? Convert.ToString(o, Inv) : "null"; };
            sb.Append(",\"pace\":{\"mine\":").Append(story.ContainsKey("paceMine") ? F((double)story["paceMine"], "0.000") : "null").Append(",\"field\":").Append(pv("classMedian")).Append(",\"cars\":").Append(pv("n")).Append('}');
            sb.Append(",\"corners\":[");
            int shown = 0;
            if (rows != null)
                foreach (CoachRow r in rows)
                {
                    // W10-C: under 0.020 s is noise (live: ESSES +0.011, not on the map), so the deck and the page never show it;
                    // hit / of = how many of his laps lost time there, as the cards say it (6 OF 8 LAPS)
                    double med = Median(r.Loss); if (shown >= 3 || double.IsNaN(med) || med < RaceRowMin) break;
                    if (shown > 0) sb.Append(',');
                    sb.Append("{\"n\":").Append(r.M.N).Append(",\"label\":").Append(Json_.S(r.M.Label)).Append(",\"name\":").Append(Json_.S(r.M.Name)).Append(",\"lost\":").Append(F(med, "0.000"))
                      .Append(",\"hit\":").Append(r.Lost).Append(",\"of\":").Append(r.Laps);
                    int[] h; if (here != null && here.TryGetValue(r.M.N, out h)) sb.Append(",\"cleanHere\":").Append(h[0]).Append(",\"cleanOf\":").Append(h[1]);
                    sb.Append(",\"clip\":").Append(ClipJson(file, r.Example, r.M.P0)).Append('}');
                    shown++;
                }
            sb.Append("],\"cleanAir\":");
            if (air == null) sb.Append("null"); else AppendCard(sb, air, file, cs);
            sb.Append('}');
        }

        // the corner table of every lap and of the reference (served by /api/review/corners from its own file)
        static string CornerTable(string sig, bool imperial, List<LapTrace> traces, Dictionary<LapTrace, LapRec> recOf, LapRec best, LapTrace rf, LapRec refRec, string refFile, CornerSet cs)
        {
            StringBuilder sb = new StringBuilder(8000);
            sb.Append("{\"sig\":").Append(Json_.S(sig)).Append(",\"units\":").Append(Json_.S(imperial ? "mph" : "km/h")).Append(",\"best\":").Append(best != null ? best.N.ToString(Inv) : "null");
            // P3 (findings-pass-3 item 7): the column labels, never sentences (the guide holds the definitions; copy-lint scans these)
            sb.Append(",\"defs\":{\"brakeM\":\"BRAKE POINT\",\"minSpeed\":\"MIN SPEED\",\"pickupM\":\"THROTTLE ON\",\"time\":\"TIME\"}");
            sb.Append(",\"laps\":[");
            bool first = true;
            foreach (LapTrace lt in traces)
            {
                if (lt.Corners.Count == 0) continue;
                if (!first) sb.Append(','); first = false;
                AppendTableLap(sb, lt, recOf[lt].N, recOf[lt].Time, null, imperial, cs);
            }
            sb.Append("],\"ref\":");
            if (rf == null || rf.Corners.Count == 0) sb.Append("null"); else AppendTableLap(sb, rf, refRec.N, refRec.Time, Path.GetFileName(refFile), imperial, cs);
            return sb.Append('}').ToString();
        }

        static void AppendTableLap(StringBuilder sb, LapTrace lt, int n, double time, string file, bool imperial, CornerSet cs)
        {
            sb.Append("{\"n\":").Append(n).Append(",\"time\":").Append(F(time, "0.000"));
            if (file != null) sb.Append(",\"file\":").Append(Json_.S(file));
            sb.Append(",\"rows\":[");
            for (int i = 0; i < lt.Corners.Count; i++)
            {
                Met m = lt.Corners[i]; if (i > 0) sb.Append(',');
                sb.Append("{\"n\":").Append(m.N).Append(",\"label\":").Append(Json_.S(m.Label)).Append(",\"detected\":").Append(Detected(cs, m.N) ? "true" : "false")
                  .Append(",\"brakeM\":").Append(NZ(m.HasBrake, m.BrakeM, "0")).Append(",\"minSpeed\":").Append(NZ(m.HasMin, SpeedIn(m.Min, imperial), "0.0"))
                  .Append(",\"pickupM\":").Append(NZ(m.HasPickup, m.Pickup, "0")).Append(",\"time\":").Append(F(m.Time, "0.000")).Append('}');
            }
            sb.Append("]}");
        }
    }
}
