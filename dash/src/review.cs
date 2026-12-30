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
        public const int Version = 11;                       // a cache written by another version is built again (11: discipline-aware causal physics, ownBrake, signed line offset, kinematic wheelspin, MAD rhythm cutoff, full-lap GPS line offset, ref=prev, clip lapStart, gg & micro-sectors; 10: Pro Telemetry V2; 9: 60 Hz fallback; 8: W27-A)
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        public static string Dir = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, @"data\review");     // tests set their own
        public const string WorkingSay = "READING";
        public const string DefaultUnits = "imperial";      // Peter's iRacing is set to imperial (until the live SDK says otherwise)
        public const string TraceChannels = "Speed,Throttle,Brake,BrakeABSactive,SteeringWheelAngle,Gear,Lat,Lon,LatAccel,LongAccel";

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
            Dictionary<string, object> rvObj = Obj(rvText);
            Defaults(rvObj, out lap, out rf);
            int ql; if (int.TryParse(Q(q, "lap"), NumberStyles.Integer, Inv, out ql) && ql > 0) lap = ql;
            string qr = Q(q, "ref");
            if (qr == "prev")
            {
                int prevLap = FindPrevCountedLap(G(rvObj, "laps") as object[], lap);
                if (prevLap > 0) rf = Path.GetFileName(file) + ":" + prevLap.ToString(Inv);
            }
            else if (qr.Length > 0 && qr != "ever" && qr != "session") rf = qr;      // ever / session: the review's own reference (Defaults)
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

        static int FindPrevCountedLap(object[] laps, int curLap)
        {
            if (laps == null || curLap <= 1) return 0;
            int bestCounted = 0, bestAny = 0;
            foreach (object o in laps)
            {
                Dictionary<string, object> x = o as Dictionary<string, object>;
                if (x == null) continue;
                int n = I(G(x, "n"));
                if (n <= 0 || n >= curLap) continue;
                bool counted = G(x, "counted") is bool && (bool)G(x, "counted");
                if (counted && n > bestCounted) bestCounted = n;
                if (n > bestAny) bestAny = n;
            }
            return bestCounted > 0 ? bestCounted : bestAny;
        }

        static Dictionary<string, object> CornersWithDynamicOffset(Dictionary<string, object> mine, Dictionary<string, object> other)
        {
            if (mine == null || other == null) return mine;
            object[] mRows = G(mine, "rows") as object[];
            object[] rRows = G(other, "rows") as object[];
            if (mRows == null || rRows == null) return mine;
            Dictionary<int, Dictionary<string, object>> refByN = new Dictionary<int, Dictionary<string, object>>();
            foreach (object o in rRows)
            {
                Dictionary<string, object> r = o as Dictionary<string, object>;
                if (r != null) refByN[I(G(r, "n"))] = r;
            }
            object[] outRows = new object[mRows.Length];
            for (int i = 0; i < mRows.Length; i++)
            {
                Dictionary<string, object> src = mRows[i] as Dictionary<string, object>;
                if (src == null) { outRows[i] = mRows[i]; continue; }
                Dictionary<string, object> copy = new Dictionary<string, object>(src);
                Dictionary<string, object> rr;
                if (refByN.TryGetValue(I(G(src, "n")), out rr))
                {
                    double ax = D(G(src, "ax")), ay = D(G(src, "ay"));
                    double rx = D(G(rr, "ax")), ry = D(G(rr, "ay")), tx = D(G(rr, "tx")), ty = D(G(rr, "ty"));
                    if (!double.IsNaN(ax) && !double.IsNaN(ay) && !double.IsNaN(rx) && !double.IsNaN(ry) && !double.IsNaN(tx) && !double.IsNaN(ty))
                    {
                        double off = (ax - rx) * (-ty) + (ay - ry) * tx;
                        if (!double.IsNaN(off) && Math.Abs(off) < 30.0) copy["apexOffM"] = Math.Round(off, 1);
                    }
                }
                outRows[i] = copy;
            }
            Dictionary<string, object> outLap = new Dictionary<string, object>(mine);
            outLap["rows"] = outRows;
            return outLap;
        }

        static object[] ComputeMicroSectorDeltas(Dictionary<string, object> mine, Dictionary<string, object> other)
        {
            if (mine == null || other == null) return null;
            object[] mm = G(mine, "mini") as object[];
            object[] rm = G(other, "mini") as object[];
            if (mm == null || rm == null || mm.Length != 24 || rm.Length != 24) return null;
            object[] res = new object[24];
            for (int i = 0; i < 24; i++)
            {
                double a = D(mm[i]), b = D(rm[i]);
                res[i] = (!double.IsNaN(a) && !double.IsNaN(b)) ? (object)Math.Round(a - b, 4) : null;
            }
            return res;
        }

        static string CornersRoute(Dictionary<string, string> q, out int code)
        {
            code = 200;
            bool pending; string file = FileOf(q, out pending);
            if (file == null) { if (pending) { QueueLast(); code = 202; return WorkingJson(); } code = 404; return Err("no such session"); }
            string rvText = Cached(file);
            if (rvText == null) { Queue(file); code = 202; return WorkingJson(); }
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
            if (rq == "prev")
            {
                int prevLap = FindPrevCountedLap(laps, lap);
                if (prevLap <= 0)
                {
                    Dictionary<string, object> rvObj = Obj(rvText);
                    prevLap = FindPrevCountedLap(G(rvObj, "laps") as object[], lap);
                }
                if (prevLap > 0)
                {
                    foreach (object o in laps) { Dictionary<string, object> x = o as Dictionary<string, object>; if (x != null && I(G(x, "n")) == prevLap) other = x; }
                }
                if (other == null) other = rfo;
            }
            else if (rq.Length == 0 || rq == "ever" || rq == "session" || (rfo != null && rq == Convert.ToString(G(rfo, "file"), Inv) + ":" + I(G(rfo, "n")).ToString(Inv))) other = rfo;
            else
            {
                int rn; string num = rq.IndexOf(':') >= 0 ? rq.Substring(rq.LastIndexOf(':') + 1) : rq;
                string rfile = rq.IndexOf(':') >= 0 ? rq.Substring(0, rq.LastIndexOf(':')) : Path.GetFileName(file);
                if (!string.Equals(rfile, Path.GetFileName(file), StringComparison.OrdinalIgnoreCase) || !int.TryParse(num, NumberStyles.Integer, Inv, out rn))
                { code = 400; return Err("ref must be a lap of this session or the review's reference"); }
                foreach (object o in laps) { Dictionary<string, object> x = o as Dictionary<string, object>; if (x != null && I(G(x, "n")) == rn) other = x; }
                if (other == null) { code = 404; return Err("no corner times for that reference lap"); }
            }
            Dictionary<string, object> mineOut = (other != null && other != mine) ? CornersWithDynamicOffset(mine, other) : mine;
            object[] micro = ComputeMicroSectorDeltas(mine, other);
            object ggMine = G(mine, "gg"), ggRef = other != null ? G(other, "gg") : null;
            JavaScriptSerializer js = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
            return "{\"state\":\"ready\",\"units\":" + js.Serialize(G(d, "units"))
                 + ",\"defs\":" + js.Serialize(G(d, "defs"))
                 + ",\"lap\":" + js.Serialize(mineOut)
                 + ",\"ref\":" + (other == null ? "null" : js.Serialize(other))
                 + ",\"microSectors\":" + (micro == null ? "null" : js.Serialize(micro))
                 + ",\"gg\":" + (ggMine == null ? "null" : js.Serialize(ggMine))
                 + ",\"refGg\":" + (ggRef == null ? "null" : js.Serialize(ggRef)) + "}";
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

        sealed class EnvInfo
        {
            public double TrackTempF = double.NaN, AirTempF = double.NaN, FuelGal = double.NaN;
            public string SessionType = "";
        }
        static readonly Dictionary<string, EnvInfo> envOf = new Dictionary<string, EnvInfo>(StringComparer.OrdinalIgnoreCase);

        static EnvInfo EnvOfFile(string name)
        {
            if (string.IsNullOrEmpty(name)) return new EnvInfo();
            lock (envOf) { EnvInfo hit; if (envOf.TryGetValue(name, out hit)) return hit; }
            EnvInfo info = new EnvInfo();
            try
            {
                string path = string.IsNullOrEmpty(TrackMaps.TelemetryDir) ? null : Path.Combine(TrackMaps.TelemetryDir, name);
                if (path != null && File.Exists(path))
                {
                    using (IbtFile t = IbtFile.Open(path, true))
                    {
                        if (t != null)
                        {
                            string st = "";
                            int cn;
                            if (int.TryParse(TrackMaps.YamlValue(t.Yaml ?? "", "CurrentSessionNum"), NumberStyles.Integer, Inv, out cn))
                                st = Career.SessionTypeOf(t.Yaml ?? "", cn);
                            if (st.Length == 0) st = Career.SessionTypeOf(t.Yaml ?? "", 0);
                            info.SessionType = Analysis.ReviewTypeWord(st);
                            long rec = t.Records > 60 ? 60 : 0;
                            double[][] v = t.Channels(new string[] { "TrackTemp", "TrackTempCrew", "AirTemp", "FuelLevel" }, rec, 1);
                            double tc = v[0] != null && v[0].Length > 0 ? v[0][0] : (v[1] != null && v[1].Length > 0 ? v[1][0] : double.NaN);
                            double ac = v[2] != null && v[2].Length > 0 ? v[2][0] : double.NaN;
                            double fl = v[3] != null && v[3].Length > 0 ? v[3][0] : double.NaN;
                            if (!double.IsNaN(tc) && tc > -50 && tc < 90) info.TrackTempF = tc * 9.0 / 5.0 + 32.0;
                            if (!double.IsNaN(ac) && ac > -50 && ac < 90) info.AirTempF = ac * 9.0 / 5.0 + 32.0;
                            if (!double.IsNaN(fl) && fl >= 0) info.FuelGal = fl / 3.785411784;
                        }
                    }
                }
            }
            catch { }
            lock (envOf) envOf[name] = info;
            return info;
        }

        sealed class ProgDot
        {
            public long Date; public double Best, Avg5;
            public string File = "", SessionType = "";
            public double TrackTempF = double.NaN, AirTempF = double.NaN, FuelGal = double.NaN;
        }
        sealed class CornerTrendPt { public long Date; public double Lost, MedianTime, BestTime; }

        // carId / trackId (iRacing's ids) match when given: names mix the full and the short form. The names only for a caller with no ids.
        public static string Progress(string car, string track, string carId, string trackId)
        {
            bool byCar = (carId ?? "").Length > 0, byTrack = (trackId ?? "").Length > 0;
            StringBuilder sb = new StringBuilder(4096);
            sb.Append("{\"car\":").Append(Json_.S(car)).Append(",\"track\":").Append(Json_.S(track)).Append(",\"carId\":").Append(Json_.S(carId ?? "")).Append(",\"trackId\":").Append(Json_.S(trackId ?? "")).Append(",\"sessions\":[");
            // Map cached review metadata by session file so we attach trackTempF, airTempF, fuelGal, sessionType without reopening .ibt files
            Dictionary<string, EnvInfo> rvEnv = new Dictionary<string, EnvInfo>(StringComparer.OrdinalIgnoreCase);
            SortedDictionary<int, List<CornerTrendPt>> byCorner = new SortedDictionary<int, List<CornerTrendPt>>();
            Dictionary<int, string> labels = new Dictionary<int, string>();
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
                    string sid = Convert.ToString(G(s, "id"), Inv);
                    Dictionary<string, object> envObj = G(s, "env") as Dictionary<string, object>;
                    if (sid.Length > 0)
                    {
                        EnvInfo ei = new EnvInfo();
                        ei.SessionType = Convert.ToString(G(s, "type"), Inv);
                        if (envObj != null)
                        {
                            ei.TrackTempF = D(G(envObj, "trackTempF"));
                            ei.AirTempF = D(G(envObj, "airTempF"));
                            ei.FuelGal = D(G(envObj, "fuelGal"));
                        }
                        rvEnv[sid] = ei;
                    }
                    // Map lost-per-corner from cards for backward compatibility
                    Dictionary<int, double> lostByN = new Dictionary<int, double>();
                    foreach (object o in G(d, "cards") as object[] ?? new object[0])
                    {
                        Dictionary<string, object> c = o as Dictionary<string, object>; Dictionary<string, object> cn = G(c, "corner") as Dictionary<string, object>;
                        if (cn == null) continue;
                        int n = I(G(cn, "n")); double lost = D(G(c, "lost"));
                        if (!double.IsNaN(lost)) { lostByN[n] = lost; labels[n] = Convert.ToString(G(cn, "label"), Inv); }
                    }
                    // Absolute median corner times across ALL corners (fixes inverted slower = green bug!)
                    object[] meds = G(d, "cornerMedians") as object[];
                    if (meds != null && meds.Length > 0)
                    {
                        foreach (object o in meds)
                        {
                            Dictionary<string, object> cm = o as Dictionary<string, object>;
                            if (cm == null) continue;
                            int n = I(G(cm, "n")); double mt = D(G(cm, "medianTime")), bt = D(G(cm, "bestTime"));
                            if (double.IsNaN(mt) || mt <= 0) continue;
                            double lostVal;
                            if (!lostByN.TryGetValue(n, out lostVal)) lostVal = !double.IsNaN(bt) && bt > 0 ? Math.Max(0, mt - bt) : 0;
                            if (!byCorner.ContainsKey(n)) byCorner[n] = new List<CornerTrendPt>();
                            CornerTrendPt pt = new CornerTrendPt(); pt.Date = (long)ms; pt.Lost = lostVal; pt.MedianTime = mt; pt.BestTime = double.IsNaN(bt) ? mt : bt;
                            byCorner[n].Add(pt);
                            string lab = Convert.ToString(G(cm, "label"), Inv);
                            if (lab.Length > 0) labels[n] = lab;
                        }
                    }
                    else
                    {
                        foreach (KeyValuePair<int, double> kv in lostByN)
                        {
                            if (!byCorner.ContainsKey(kv.Key)) byCorner[kv.Key] = new List<CornerTrendPt>();
                            CornerTrendPt pt = new CornerTrendPt(); pt.Date = (long)ms; pt.Lost = kv.Value; pt.MedianTime = double.NaN; pt.BestTime = double.NaN;
                            byCorner[kv.Key].Add(pt);
                        }
                    }
                    Dictionary<string, object> res = G(s, "result") as Dictionary<string, object>;
                    double chg = D(G(res, "irating")), before = D(G(res, "ir"));
                    if (!double.IsNaN(chg) && before > 0) ir.Add(new double[] { ms, before + chg });
                }

            // one dot per session: best counted lap, avg best 5, plus trackTempF, airTempF, fuelGal, sessionType
            List<ProgDot> dots = new List<ProgDot>();
            if (Directory.Exists(LapStore.Dir))
                foreach (string f in Directory.GetFiles(LapStore.Dir, "*.json"))
                {
                    Dictionary<string, object> d = Obj(File.ReadAllText(f, Encoding.UTF8));
                    if (d == null || I(G(d, "rules")) != LapRules.Version) continue;
                    bool trackOk = byTrack ? Same(Convert.ToString(G(d, "trackId"), Inv), trackId) : (Same(Convert.ToString(G(d, "track"), Inv), track) || Same(Convert.ToString(G(d, "trackId"), Inv), track));
                    if (!trackOk) continue;
                    string fname = Convert.ToString(G(d, "file"), Inv);
                    if (byCar ? CarIdOfFile(fname) != carId : !Same(Convert.ToString(G(d, "car"), Inv), car)) continue;
                    List<double> t = new List<double>();
                    foreach (object o in G(d, "laps") as object[] ?? new object[0])
                    {
                        Dictionary<string, object> l = o as Dictionary<string, object>;
                        if (l != null && G(l, "counted") is bool && (bool)G(l, "counted")) { double v = D(G(l, "time")); if (v > 0) t.Add(v); }
                    }
                    double ms = D(G(d, "startMs"));
                    if (t.Count == 0 || double.IsNaN(ms)) continue;
                    t.Sort(); int n = Math.Min(5, t.Count); double s = 0; for (int i = 0; i < n; i++) s += t[i];
                    ProgDot pd = new ProgDot(); pd.Date = (long)ms; pd.Best = t[0]; pd.Avg5 = s / n; pd.File = fname;
                    EnvInfo ei;
                    if (!rvEnv.TryGetValue(fname, out ei) || double.IsNaN(ei.TrackTempF)) ei = EnvOfFile(fname);
                    pd.TrackTempF = ei.TrackTempF; pd.AirTempF = ei.AirTempF; pd.FuelGal = ei.FuelGal; pd.SessionType = ei.SessionType;
                    dots.Add(pd);
                }
            dots.Sort(delegate (ProgDot a, ProgDot b) { return a.Date.CompareTo(b.Date); });
            for (int i = 0; i < dots.Count; i++)
            {
                if (i > 0) sb.Append(',');
                ProgDot pd = dots[i];
                sb.Append("{\"date\":").Append(pd.Date.ToString(Inv))
                  .Append(",\"best\":").Append(pd.Best.ToString("0.000", Inv))
                  .Append(",\"avg5\":").Append(pd.Avg5.ToString("0.000", Inv))
                  .Append(",\"id\":").Append(Json_.S(pd.File))
                  .Append(",\"sessionType\":").Append(Json_.S(pd.SessionType))
                  .Append(",\"trackTempF\":").Append(double.IsNaN(pd.TrackTempF) ? "null" : pd.TrackTempF.ToString("0.0", Inv))
                  .Append(",\"airTempF\":").Append(double.IsNaN(pd.AirTempF) ? "null" : pd.AirTempF.ToString("0.0", Inv))
                  .Append(",\"fuelGal\":").Append(double.IsNaN(pd.FuelGal) ? "null" : pd.FuelGal.ToString("0.0", Inv))
                  .Append('}');
            }
            sb.Append("],\"corners\":[");
            bool first = true;
            foreach (KeyValuePair<int, List<CornerTrendPt>> kv in byCorner)
            {
                kv.Value.Sort(delegate (CornerTrendPt a, CornerTrendPt b) { return a.Date.CompareTo(b.Date); });
                if (!first) sb.Append(','); first = false;
                sb.Append("{\"n\":").Append(kv.Key).Append(",\"label\":").Append(Json_.S(labels.ContainsKey(kv.Key) ? labels[kv.Key] : ("T" + kv.Key.ToString(Inv)))).Append(",\"lost\":[");
                for (int i = 0; i < kv.Value.Count; i++) { if (i > 0) sb.Append(','); sb.Append(kv.Value[i].Lost.ToString("0.000", Inv)); }
                sb.Append("],\"medianTime\":[");
                for (int i = 0; i < kv.Value.Count; i++) { if (i > 0) sb.Append(','); sb.Append(double.IsNaN(kv.Value[i].MedianTime) ? "null" : kv.Value[i].MedianTime.ToString("0.000", Inv)); }
                sb.Append("],\"bestTime\":[");
                for (int i = 0; i < kv.Value.Count; i++) { if (i > 0) sb.Append(','); sb.Append(double.IsNaN(kv.Value[i].BestTime) ? "null" : kv.Value[i].BestTime.ToString("0.000", Inv)); }
                sb.Append("],\"dates\":[");
                for (int i = 0; i < kv.Value.Count; i++) { if (i > 0) sb.Append(','); sb.Append(kv.Value[i].Date.ToString(Inv)); }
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
        internal static string ReviewTypeWord(string t) { return TypeWord(t); }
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

        sealed class CornerEvidence
        {
            public bool HasPeakBrk, HasApexOff, HasThrOnDelta, HasExitDelta;
            public double PeakBrk, RefPeakBrk, TrailMs, RefTrailMs, CoastMs, RefCoastMs, ApexOffM, ThrOnDeltaM, ExitDeltaSpd, AbsMs, RefAbsMs, RampMs, RefRampMs, OverlapMs;
            public int Lifts;
        }

        sealed class RvCard
        {
            public CoachRow Row; public int Rank; public double Lost; public string Code = "", Phase = "", Happened = "", Try = "", Check = "", Sample = "";
            public bool CleanAir; public LapTrace Lap;
            public double Value = double.NaN; public string Unit = "", Board = ""; public int Hit, Of, OnLap;
            // 60 Hz causal physics root cause + evidence strip (measured across ALL clean rhythm laps)
            public string DeepCode = "", DeepLabel = "", DeepTry = "";
            public List<string> DeepChips = new List<string>();
            public CornerEvidence Ev = new CornerEvidence();
        }

        sealed class DeepPhys
        {
            public double AbsMs, CoastMs, TrailMs, PeakSteerDeg, PeakBrakeG, LiftMs, SpinMs, PeakBrkPct, RampMs, ApexOffM, MeanYaw;
            public bool HasApexOff, HasYaw;
        }

        sealed class GpsLine
        {
            public int M; public double L;
            public double[] X, Y;
        }

        sealed class DeepPool
        {
            public DpLap RefDp;
            public List<DpLap> CmpDps = new List<DpLap>();
            public Dictionary<LapTrace, DpLap> ByLap = new Dictionary<LapTrace, DpLap>();
            public Dictionary<LapTrace, GpsLine> GpsByLap = new Dictionary<LapTrace, GpsLine>();
            public GpsLine RefGps;
        }

        static GpsLine LoadGpsOnly(LapTrace lap, double lat0, double lon0)
        {
            if (lap == null || lap.Metres < 10 || (lat0 == 0 && lon0 == 0)) return null;
            List<Chan> chans = new List<Chan>();
            Chan cLa2 = new Chan(); cLa2.Key = "Lat"; cLa2.Name = "Lat"; cLa2.Bias = lat0; chans.Add(cLa2);
            Chan cLo2 = new Chan(); cLo2.Key = "Lon"; cLo2.Name = "Lon"; cLo2.Bias = lon0; chans.Add(cLo2);
            float[][] vals = LapChannels(lap, chans, lap.Metres + 1, true);
            if (!cLa2.Ok || !cLo2.Ok) return null;
            const double R = 6371000.0;
            double kx = Math.PI / 180.0 * R * Math.Cos(lat0 * Math.PI / 180.0), ky = Math.PI / 180.0 * R;
            GpsLine gl = new GpsLine();
            gl.M = lap.Metres; gl.L = lap.LengthM;
            gl.X = new double[gl.M]; gl.Y = new double[gl.M];
            for (int i = 0; i < gl.M; i++) { gl.X[i] = vals[1][i] * kx; gl.Y[i] = vals[0][i] * ky; }
            return gl;
        }

        static GpsLine GpsFromDp(DpLap dp)
        {
            if (dp == null || !dp.Line || dp.X == null || dp.Y == null) return null;
            GpsLine gl = new GpsLine(); gl.M = dp.M; gl.L = dp.L; gl.X = dp.X; gl.Y = dp.Y; return gl;
        }

        static double GpsLineOffset(GpsLine me, GpsLine rf, double pctApex)
        {
            if (me == null || rf == null || me.M != rf.M || me.M < 10) return double.NaN;
            int M = me.M;
            int i = ((int)Math.Round(DistNorm(pctApex * me.L, me.L) * M / me.L)) % M;
            int a = (i + M - 3) % M, b = (i + 3) % M;
            double tx = rf.X[b] - rf.X[a], ty = rf.Y[b] - rf.Y[a], len = Math.Sqrt(tx * tx + ty * ty);
            if (len < 1e-6) return double.NaN;
            tx /= len; ty /= len;
            return (me.X[i] - rf.X[i]) * (-ty) + (me.Y[i] - rf.Y[i]) * tx;
        }

        static bool GpsApexPose(GpsLine g, double pctApex, out double ax, out double ay, out double tx, out double ty)
        {
            ax = ay = tx = ty = double.NaN;
            if (g == null || g.M < 10 || g.X == null || g.Y == null) return false;
            int M = g.M;
            int i = ((int)Math.Round(DistNorm(pctApex * g.L, g.L) * M / g.L)) % M;
            int a = (i + M - 3) % M, b = (i + 3) % M;
            double dtx = g.X[b] - g.X[a], dty = g.Y[b] - g.Y[a], len = Math.Sqrt(dtx * dtx + dty * dty);
            if (len < 1e-6) return false;
            ax = g.X[i]; ay = g.Y[i]; tx = dtx / len; ty = dty / len;
            return true;
        }

        static DeepPool BuildDeepPool(LapTrace rf, List<LapTrace> compare, LapTrace mapLap, List<LapTrace> allTraces)
        {
            DeepPool pool = new DeepPool();
            if (rf == null || rf.Tm == null) return pool;
            double lat0 = 0, lon0 = 0;
            bool hasOrigin = FirstLatLon(rf, out lat0, out lon0);
            try
            {
                Review.Check();
                pool.RefDp = LoadDp(rf, lat0, lon0);
                pool.ByLap[rf] = pool.RefDp;
                pool.RefGps = GpsFromDp(pool.RefDp);
                if (pool.RefGps != null) pool.GpsByLap[rf] = pool.RefGps;
            }
            catch (JobYield) { throw; }
            catch { }
            List<LapTrace> want = new List<LapTrace>();
            if (compare != null)
            {
                foreach (LapTrace lt in compare)
                {
                    if (lt == null || lt.Tm == null || SameLap(lt, rf)) continue;
                    if (!want.Contains(lt) && want.Count < 10) want.Add(lt);
                }
            }
            if (mapLap != null && mapLap.Tm != null && !SameLap(mapLap, rf) && !want.Contains(mapLap)) want.Add(mapLap);
            foreach (LapTrace lt in want)
            {
                try
                {
                    Review.Check();
                    DpLap dp = LoadDp(lt, lat0, lon0);
                    pool.ByLap[lt] = dp;
                    GpsLine gl = GpsFromDp(dp);
                    if (gl != null) pool.GpsByLap[lt] = gl;
                    if (compare != null && compare.Contains(lt)) pool.CmpDps.Add(dp);
                }
                catch (JobYield) { throw; }
                catch { }
            }
            // Load lightweight GPS (Lat/Lon only) for ALL remaining traced/counted laps so every lap has real apexOffM!
            if (hasOrigin && allTraces != null)
            {
                foreach (LapTrace lt in allTraces)
                {
                    if (lt == null || lt.Tm == null || pool.GpsByLap.ContainsKey(lt)) continue;
                    try
                    {
                        Review.Check();
                        GpsLine gl = LoadGpsOnly(lt, lat0, lon0);
                        if (gl != null) pool.GpsByLap[lt] = gl;
                    }
                    catch (JobYield) { throw; }
                    catch { }
                }
            }
            return pool;
        }

        static DeepPhys MeasureDeepCornerFromDp(DpLap g, DpLap rf, Met m)
        {
            DeepPhys dp = new DeepPhys();
            if (g == null || m == null || g.L <= 10 || g.M < 20) return dp;
            double L = g.L; int M = g.M;
            bool ownBrake = m.HasBrake;
            double d0 = DistNorm(m.P0 * L, L), d1 = DistNorm(m.P1 * L, L);
            double z0 = ownBrake ? DistNorm(m.BrakeM, L) : d0;
            double span = Fwd(z0, d1, L);
            if (span < 15 || span > L * 0.45) { z0 = d0; span = Fwd(z0, d1, L); }
            int i0 = (int)Math.Round(z0 * M / L) % M;
            int cnt = Math.Min(M, (int)Math.Floor(span * M / L) + 1);
            double apexD = Fwd(z0, DistNorm(m.Pa * L, L), L);
            double postPeakThr = 0; bool afterApex = false;
            double absS = 0, coastS = 0, trailS = 0, liftS = 0, spinS = 0;
            double yawSum = 0; int yawCnt = 0;
            bool hasBrk = g.Has[cBrk], hasThr = g.Has[cThr], hasAbs = g.Has[cAbs], hasStr = g.Has[cStr], hasLon = g.Has[cLon], hasLat = g.Has[cLat], hasSpd = g.Has[cSpd], hasYaw = g.Has[cYaw], hasRear = g.Has[cLR] && g.Has[cRR];

            // Locate peak brake and brake release end within the corner's own brake application
            double peakBrk = 0; int peakK = 0; int brkEndK = -1;
            if (ownBrake && hasBrk)
            {
                for (int k = 0; k < cnt; k++)
                {
                    int idx = (i0 + k) % M;
                    float bvk = g.C[cBrk][idx];
                    if (k > 0 && bvk < 0.03f) { brkEndK = k; break; }
                    if (bvk > peakBrk) { peakBrk = bvk; peakK = k; }
                }
                if (brkEndK < 0) brkEndK = cnt;
            }

            bool inCoastWindow = false, coastDone = false;
            for (int k = 0; k < cnt; k++)
            {
                int idx = (i0 + k) % M;
                int prevIdx = (i0 + Math.Max(0, k - 1)) % M;
                double dt = g.Dt[idx];
                if (dt <= 0 || dt > 1.0) continue;
                double distInZone = k * (L / M);
                if (distInZone >= apexD * 0.85) afterApex = true;
                float brk = hasBrk ? g.C[cBrk][idx] : 0f;
                float prevBrk = hasBrk ? g.C[cBrk][prevIdx] : brk;
                float thr = hasThr ? g.C[cThr][idx] : 0f;
                float abs = hasAbs ? g.C[cAbs][idx] : 0f;
                double strRad = hasStr ? Math.Abs(g.C[cStr][idx]) : 0;
                double strDeg = strRad * RadDeg;
                double brkG = hasLon ? (-g.LonS[idx] / Gs) : 0;
                double latA = hasLat ? Math.Abs(g.LatS[idx]) : 0;
                float spd = hasSpd ? g.C[cSpd][idx] : 0f;
                double yaw = hasYaw ? g.C[cYaw][idx] : 0.0;
                if (hasYaw) { yawSum += yaw; yawCnt++; }

                if (ownBrake && abs > 0.5f && brk > 0.10f) absS += dt;

                // TrailMs: post-peak releasing samples under lateral load, ONLY when ownBrake && peak >= 0.15
                if (ownBrake && peakBrk >= 0.15 && k >= peakK && k < brkEndK)
                {
                    if (brk >= 0.03f && brk < 0.85 * peakBrk && (brk - prevBrk) <= 0.005f && thr < 0.15f && latA >= 0.35 * Gs)
                        trailS += dt;
                }

                // CoastMs: strictly dead-zone between brake release (<0.03) and meaningful throttle pickup (>0.10)
                if (!coastDone)
                {
                    if (ownBrake)
                    {
                        if (k >= brkEndK)
                        {
                            if (thr > 0.10f) coastDone = true;
                            else if (brk < 0.03f) coastS += dt;
                        }
                    }
                    else
                    {
                        if (!inCoastWindow)
                        {
                            if (thr <= 0.10f && brk < 0.03f) { inCoastWindow = true; coastS += dt; }
                        }
                        else
                        {
                            if (thr > 0.10f) coastDone = true;
                            else if (brk < 0.03f) coastS += dt;
                        }
                    }
                }

                if (strDeg > dp.PeakSteerDeg) dp.PeakSteerDeg = strDeg;
                if (ownBrake && brk > 0.10f && brkG > dp.PeakBrakeG) dp.PeakBrakeG = brkG;
                if (afterApex && hasThr)
                {
                    if (thr > postPeakThr) postPeakThr = thr;
                    else if (postPeakThr >= 0.35 && thr <= postPeakThr - 0.20) liftS += dt;
                }
                // Kinematic wheelspin correction: account for +-YawRate * 0.8 m/s inside/outside wheel track difference
                if (hasRear && hasSpd && spd > 8.0f && thr > 0.15f && brk < 0.05f)
                {
                    double expLR = Math.Max(spd, spd - yaw * 0.8);
                    double expRR = Math.Max(spd, spd + yaw * 0.8);
                    if (g.C[cLR][idx] > expLR * 1.08 || g.C[cRR][idx] > expRR * 1.08) spinS += dt;
                }
            }
            dp.AbsMs = ownBrake ? (absS * 1000.0) : 0.0;
            dp.CoastMs = coastS * 1000.0;
            dp.TrailMs = (ownBrake && peakBrk >= 0.15) ? (trailS * 1000.0) : double.NaN;
            dp.LiftMs = liftS * 1000.0;
            dp.SpinMs = spinS * 1000.0;
            dp.PeakBrkPct = ownBrake ? m.PeakBrakePct : double.NaN;
            dp.RampMs = ownBrake ? m.RampToPeakMs : double.NaN;
            if (yawCnt > 0) { dp.HasYaw = true; dp.MeanYaw = yawSum / yawCnt; }
            // Lateral GPS offset at apex (in metres, signed + left of ref line)
            if (rf != null && g.Line && rf.Line && g.M == rf.M)
            {
                int ai = Ix(g, m.Pa * L);
                double off = LineOffset(g, rf, ai);
                if (!double.IsNaN(off) && Math.Abs(off) < 30.0) { dp.HasApexOff = true; dp.ApexOffM = off; }
            }
            return dp;
        }

        // Physics-first, discipline-aware, phase-gated causal root-cause engine across ALL clean rhythm laps:
        // - Gates entry causes on median(dIn) >= 0.025 s, exit causes on median(dOut) >= 0.025 s
        // - Signed inside/outside apex offset (-sign(meanYaw) * apexOffM >= 1.5 m) on road courses only
        // - Suppresses road-only trail-brake / coasting / single-line scolds on ovals
        // - Kills fabricated 100 ms throttle lifts (requires dLift >= 80 ms AND medLifts > refM.ThrLifts)
        // - Respects imperial units (ft / mph) in evidence & card strings
        static void ApplyCausalPhysics(RvCard c, LapTrace rf, List<LapTrace> compare, DeepPool pool, Met refM, bool advice, bool imperial, string discipline)
        {
            if (rf == null || refM == null) return;
            const double FtPerM = 3.28084;
            bool isOval = (discipline == "oval" || discipline == "dirt_oval");
            string dUnit = imperial ? "ft" : "m";
            string dUnitU = imperial ? "FT" : "M";
            string sUnit = imperial ? "mph" : "km/h";
            string sUnitU = imperial ? "MPH" : "KM/H";
            double L = rf.LengthM;
            DpLap rfDp = pool != null ? pool.RefDp : null;
            DeepPhys b = rfDp != null ? MeasureDeepCornerFromDp(rfDp, null, refM) : new DeepPhys();
            if (rfDp == null) { b.CoastMs = refM.CoastMs; b.TrailMs = refM.TrailBrakeMs; b.PeakBrkPct = refM.PeakBrakePct; b.RampMs = refM.RampToPeakMs; b.PeakSteerDeg = refM.PeakSteerDeg; }

            List<double> absL = new List<double>(), coastL = new List<double>(), trailL = new List<double>(), steerL = new List<double>(),
                         brkGL = new List<double>(), liftL = new List<double>(), spinL = new List<double>(), peakBrkL = new List<double>(),
                         rampL = new List<double>(), offL = new List<double>(), yawL = new List<double>(), brkDL = new List<double>(), thrOnDL = new List<double>(),
                         thrFullDL = new List<double>(), exitDL = new List<double>(), minDL = new List<double>(), overlapL = new List<double>(), liftsL = new List<double>(),
                         dInL = new List<double>(), dOutL = new List<double>();

            List<LapTrace> src = (compare != null && compare.Count > 0) ? compare : (c.Lap != null ? new List<LapTrace> { c.Lap } : new List<LapTrace>());
            foreach (LapTrace lt in src)
            {
                if (lt == null || SameLap(lt, rf) || lt.Corners == null) continue;
                Met a = ByN(lt.Corners, refM.N);
                if (a == null) continue;
                dInL.Add(a.InTime - refM.InTime);
                dOutL.Add(a.OutTime - refM.OutTime);
                if (a.HasBrake && !double.IsNaN(a.PeakBrakePct)) peakBrkL.Add(a.PeakBrakePct);
                if (a.HasBrake && !double.IsNaN(a.RampToPeakMs)) rampL.Add(a.RampToPeakMs);
                if (!double.IsNaN(a.OverlapMs)) overlapL.Add(a.OverlapMs);
                liftsL.Add(a.ThrLifts);
                if (a.HasBrake && refM.HasBrake) { double db = DeltaM(a.BrakeM, refM.BrakeM, L); if (Math.Abs(db) <= 150) brkDL.Add(db); }
                if (a.HasThrOn && refM.HasThrOn) { double dt = DeltaM(a.ThrOnM, refM.ThrOnM, L); if (Math.Abs(dt) <= 150) thrOnDL.Add(dt); }
                if (a.HasPickup && refM.HasPickup) { double dp = DeltaM(a.Pickup, refM.Pickup, L); if (Math.Abs(dp) <= 150) thrFullDL.Add(dp); }
                if (a.HasExit && refM.HasExit) exitDL.Add(SpeedIn(a.Exit - refM.Exit, imperial));
                if (a.HasMin && refM.HasMin) minDL.Add(SpeedIn(a.Min - refM.Min, imperial));
                DpLap dpLap = null;
                if (pool != null) pool.ByLap.TryGetValue(lt, out dpLap);
                if (dpLap != null)
                {
                    DeepPhys dp = MeasureDeepCornerFromDp(dpLap, rfDp, a);
                    absL.Add(dp.AbsMs); coastL.Add(dp.CoastMs); steerL.Add(dp.PeakSteerDeg);
                    if (!double.IsNaN(dp.TrailMs)) trailL.Add(dp.TrailMs);
                    if (a.HasBrake && dp.PeakBrakeG > 0) brkGL.Add(dp.PeakBrakeG);
                    liftL.Add(dp.LiftMs); spinL.Add(dp.SpinMs);
                    if (dp.HasApexOff) offL.Add(dp.ApexOffM);
                    if (dp.HasYaw) yawL.Add(dp.MeanYaw);
                }
                else
                {
                    if (!double.IsNaN(a.CoastMs)) coastL.Add(a.CoastMs);
                    if (!double.IsNaN(a.TrailBrakeMs)) trailL.Add(a.TrailBrakeMs);
                    steerL.Add(a.PeakSteerDeg);
                    GpsLine lg;
                    if (pool != null && pool.RefGps != null && pool.GpsByLap.TryGetValue(lt, out lg))
                    {
                        double off = GpsLineOffset(lg, pool.RefGps, refM.Pa);
                        if (!double.IsNaN(off) && Math.Abs(off) < 30.0) offL.Add(off);
                    }
                }
            }
            if (coastL.Count == 0) return;

            double medAbs = absL.Count > 0 ? Median(absL) : 0;
            double medCoast = Median(coastL);
            double medTrail = trailL.Count > 0 ? Median(trailL) : double.NaN;
            double medSteer = Median(steerL);
            double medBrkG = brkGL.Count > 0 ? Median(brkGL) : 0;
            double medLift = liftL.Count > 0 ? Median(liftL) : 0;
            double medSpin = spinL.Count > 0 ? Median(spinL) : 0;
            double medPeakBrk = peakBrkL.Count > 0 ? Median(peakBrkL) : double.NaN;
            double medRamp = rampL.Count > 0 ? Median(rampL) : double.NaN;
            double medOverlap = overlapL.Count > 0 ? Median(overlapL) : 0;
            double medOff = offL.Count > 0 ? Median(offL) : double.NaN;
            double meanYaw = yawL.Count > 0 ? Median(yawL) : (b.HasYaw ? b.MeanYaw : 0.0);
            double medBrkD = brkDL.Count > 0 ? Median(brkDL) : double.NaN;
            double medThrOnD = thrOnDL.Count > 0 ? Median(thrOnDL) : double.NaN;
            double medThrFullD = thrFullDL.Count > 0 ? Median(thrFullDL) : double.NaN;
            double medExitD = exitDL.Count > 0 ? Median(exitDL) : double.NaN;
            double medMinD = minDL.Count > 0 ? Median(minDL) : double.NaN;
            double medDIn = dInL.Count > 0 ? Median(dInL) : double.NaN;
            double medDOut = dOutL.Count > 0 ? Median(dOutL) : double.NaN;
            int medLifts = liftsL.Count > 0 ? (int)Math.Round(Median(liftsL)) : 0;

            bool entryBlame = !double.IsNaN(medDIn) && medDIn >= 0.025;
            bool exitBlame = !double.IsNaN(medDOut) && medDOut >= 0.025;

            // Populate Physics Evidence Strip
            CornerEvidence ev = c.Ev;
            ev.HasPeakBrk = refM.HasBrake && !double.IsNaN(medPeakBrk) && !double.IsNaN(refM.PeakBrakePct);
            ev.PeakBrk = ev.HasPeakBrk ? medPeakBrk : double.NaN;
            ev.RefPeakBrk = ev.HasPeakBrk ? refM.PeakBrakePct : double.NaN;
            ev.TrailMs = medTrail; ev.RefTrailMs = b.TrailMs;
            ev.CoastMs = medCoast; ev.RefCoastMs = b.CoastMs;
            ev.HasApexOff = !double.IsNaN(medOff); ev.ApexOffM = ev.HasApexOff ? medOff : 0;
            ev.HasThrOnDelta = !double.IsNaN(medThrOnD); ev.ThrOnDeltaM = ev.HasThrOnDelta ? medThrOnD : 0;
            ev.HasExitDelta = !double.IsNaN(medExitD); ev.ExitDeltaSpd = ev.HasExitDelta ? medExitD : 0;
            ev.AbsMs = medAbs; ev.RefAbsMs = b.AbsMs;
            ev.RampMs = medRamp; ev.RefRampMs = b.RampMs;
            ev.OverlapMs = medOverlap; ev.Lifts = medLifts;

            double dAbs = medAbs - b.AbsMs;
            double dCoast = medCoast - b.CoastMs;
            double dTrail = (!double.IsNaN(b.TrailMs) && !double.IsNaN(medTrail)) ? (b.TrailMs - medTrail) : 0;
            double dSteer = medSteer - b.PeakSteerDeg;
            double dG = (refM.HasBrake && b.PeakBrakeG > 0 && medBrkG > 0) ? (b.PeakBrakeG - medBrkG) : 0;
            double dPeakBrk = (refM.HasBrake && !double.IsNaN(refM.PeakBrakePct) && !double.IsNaN(medPeakBrk)) ? (refM.PeakBrakePct - medPeakBrk) : 0;
            double dRamp = (refM.HasBrake && !double.IsNaN(b.RampMs) && !double.IsNaN(medRamp)) ? (medRamp - b.RampMs) : 0;
            double dLift = medLift - b.LiftMs;
            double dSpin = medSpin - b.SpinMs;

            // Signed outside apex offset: + = missed apex WIDE (outside of turn direction)
            double outsideM = (ev.HasApexOff && Math.Abs(meanYaw) >= 0.02) ? (-Math.Sign(meanYaw) * medOff) : double.NaN;

            // Build ranked physics hits (tier priority * normalized severity), phase-gated and discipline-aware
            // tuple: [code, shortLabel, shortTry, happenedSentence (with digit, no %, <=14w), trySentence (<=14w, no %), phaseOverride, valueStrM, unitStrM]
            List<KeyValuePair<double, string[]>> hits = new List<KeyValuePair<double, string[]>>();

            // 1. Line error (Road only, strictly missed apex WIDE: outsideM >= 1.5 m)
            if (!isOval && (entryBlame || exitBlame) && !double.IsNaN(outsideM) && outsideM >= 1.5)
            {
                string od = (imperial ? (outsideM * FtPerM) : outsideM).ToString("0.1", Inv);
                hits.Add(new KeyValuePair<double, string[]>(40.0 + outsideM / 1.5, new[] {
                    "line", "APEX " + od + " " + dUnitU + " WIDE", "TIGHTEN TURN-IN LINE",
                    "Apex " + od + " " + dUnit + " wide of best line",
                    "Tighten turn-in line to clip apex", "", "", "" }));
            }

            // 2. Entry / Braking Execution (gated on entryBlame: median(dIn) >= 0.025 s)
            if (entryBlame)
            {
                if (refM.HasBrake && dAbs >= 120.0)
                {
                    string ms = Math.Round(dAbs).ToString("0", Inv);
                    hits.Add(new KeyValuePair<double, string[]>(30.0 + dAbs / 120.0, new[] {
                        "abs", "ABS +" + ms + " MS", "EASE BRAKE ON TURN-IN",
                        "ABS active " + ms + " ms longer on entry",
                        "Ease peak brake before turn-in", "", "", "" }));
                }
                if (!isOval && dCoast >= 140.0)
                {
                    string ms = Math.Round(dCoast).ToString("0", Inv);
                    hits.Add(new KeyValuePair<double, string[]>(30.0 + dCoast / 140.0, new[] {
                        "coast", "COAST +" + ms + " MS", "BLEND BRAKE TO THROTTLE",
                        "Coasted " + ms + " ms longer between pedals",
                        "Blend brake release straight into throttle", "", "", "" }));
                }
                if (refM.HasBrake && !double.IsNaN(medBrkD) && medBrkD <= -7.0)
                {
                    double absM = Math.Abs(medBrkD);
                    string bd = Whole(imperial ? (absM * FtPerM) : absM);
                    string bmStruct = Whole(absM);
                    if (isOval)
                    {
                        hits.Add(new KeyValuePair<double, string[]>(30.0 + absM / 7.0, new[] {
                            "brake", "ENTRY BRAKE " + bd + " " + dUnitU + " EARLY", "CARRY ENTRY " + bd + " " + dUnitU + " DEEPER",
                            "Braked " + bd + " " + dUnit + " earlier into turn",
                            "Carry entry " + bd + " " + dUnit + " deeper before lift", "brake", bmStruct, "m" }));
                    }
                    else
                    {
                        hits.Add(new KeyValuePair<double, string[]>(30.0 + absM / 7.0, new[] {
                            "brake", "BRAKE " + bd + " " + dUnitU + " EARLY", "BRAKE " + bd + " " + dUnitU + " LATER",
                            "Braked " + bd + " " + dUnit + " earlier than best lap",
                            "Delay brake point " + bd + " " + dUnit + " closer to apex", "brake", bmStruct, "m" }));
                    }
                }
                if (refM.HasBrake && (dG >= 0.12 || dPeakBrk >= 12.0))
                {
                    string gStr = dG >= 0.12 ? dG.ToString("0.00", Inv) + " g" : Math.Round(dPeakBrk).ToString("0", Inv) + " pts";
                    string lbl = dG >= 0.12 ? ("BRAKE -" + dG.ToString("0.00", Inv) + " G") : ("PEAK BRK -" + Math.Round(dPeakBrk).ToString("0", Inv) + " PTS");
                    hits.Add(new KeyValuePair<double, string[]>(28.0 + Math.Max(dG / 0.12, dPeakBrk / 12.0), new[] {
                        "pressure", lbl, "FIRMER INITIAL BRAKE",
                        "Braked " + gStr + " softer than best lap",
                        "Hit firmer initial brake pressure", "", "", "" }));
                }
                if (refM.HasBrake && dRamp >= 120.0)
                {
                    string ms = Math.Round(dRamp).ToString("0", Inv);
                    hits.Add(new KeyValuePair<double, string[]>(27.0 + dRamp / 120.0, new[] {
                        "ramp", "RAMP +" + ms + " MS", "FASTER BRAKE RAMP",
                        "Brake ramp " + ms + " ms slower than best lap",
                        "Build peak brake pressure faster", "", "", "" }));
                }

                // 3. Mid-Corner Rotation / Oval Center Speed
                if (dSteer >= 14.0)
                {
                    string dg = Math.Round(dSteer).ToString("0", Inv);
                    hits.Add(new KeyValuePair<double, string[]>(20.0 + dSteer / 14.0, new[] {
                        "steer", "SCRUB +" + dg + "° LOCK", isOval ? "OPEN WHEEL IN CENTER" : "OPEN STEERING ON ENTRY",
                        "Added " + dg + " deg more lock on entry",
                        isOval ? "Open steering to save right-front tire" : "Open steering to cut front scrub", "", "", "" }));
                }
                if (!isOval && refM.HasBrake && dTrail >= 150.0)
                {
                    string ms = Math.Round(dTrail).ToString("0", Inv);
                    hits.Add(new KeyValuePair<double, string[]>(20.0 + dTrail / 150.0, new[] {
                        "trail", "TRAIL -" + ms + " MS", "TRAIL BRAKE DEEPER",
                        "Trail-braked " + ms + " ms less into apex",
                        "Carry light brake deeper to rotate nose", "", "", "" }));
                }
                if (isOval && !double.IsNaN(medMinD) && medMinD <= (imperial ? -1.5 : -2.5))
                {
                    string sp = Whole(Math.Abs(medMinD));
                    hits.Add(new KeyValuePair<double, string[]>(21.0 + Math.Abs(medMinD) / 2.0, new[] {
                        "center", "CENTER -" + sp + " " + sUnitU, "ROLL MORE CENTER SPEED",
                        "Mid-corner " + sp + " " + sUnit + " slower than best lap",
                        "Roll more center speed before exit throttle", "apex", sp, sUnit }));
                }
            }

            // 4. Exit Execution (gated on exitBlame: median(dOut) >= 0.025 s)
            if (exitBlame)
            {
                if (dSpin >= 90.0)
                {
                    string ms = Math.Round(dSpin).ToString("0", Inv);
                    if (isOval)
                    {
                        hits.Add(new KeyValuePair<double, string[]>(15.0 + dSpin / 90.0, new[] {
                            "spin", "LOOSE OFF +" + ms + " MS", "ROLL INTO EXIT THROTTLE",
                            "Rear broke loose " + ms + " ms off turn",
                            "Roll into exit throttle smoother off turn", "", "", "" }));
                    }
                    else
                    {
                        hits.Add(new KeyValuePair<double, string[]>(15.0 + dSpin / 90.0, new[] {
                            "spin", "WHEELSPIN +" + ms + " MS", "SQUEEZE EXIT THROTTLE",
                            "Rear wheels spun " + ms + " ms on exit",
                            "Squeeze throttle smoother on exit", "", "", "" }));
                    }
                }
                // Kill fabricated 100 ms throttle lifts: require dLift >= 80 ms AND medLifts > refM.ThrLifts
                if (dLift >= 80.0 && medLifts > refM.ThrLifts)
                {
                    string ms = Math.Round(dLift).ToString("0", Inv);
                    hits.Add(new KeyValuePair<double, string[]>(14.0 + dLift / 80.0, new[] {
                        "lift", "THROTTLE LIFT +" + ms + " MS", "ONE SMOOTH THROTTLE",
                        isOval ? ("Lifted throttle " + ms + " ms off turn") : ("Lifted throttle " + ms + " ms on corner exit"),
                        isOval ? "Wait a beat then feed smooth drive" : "Wait a beat then feed smooth throttle", "", "", "" }));
                }
                if (!double.IsNaN(medThrOnD) && medThrOnD >= 8.0)
                {
                    string td = Whole(imperial ? (medThrOnD * FtPerM) : medThrOnD);
                    string tmStruct = Whole(medThrOnD);
                    hits.Add(new KeyValuePair<double, string[]>(13.0 + medThrOnD / 8.0, new[] {
                        "thrOn", "PICKUP +" + td + " " + dUnitU + " LATE", "PICKUP " + td + " " + dUnitU + " EARLIER",
                        isOval ? ("Drive off turn " + td + " " + dUnit + " later than best lap") : ("Throttle pickup " + td + " " + dUnit + " later than best lap"),
                        isOval ? ("Pick up exit drive " + td + " " + dUnit + " earlier") : ("Start initial throttle " + td + " " + dUnit + " earlier"),
                        "throttle", tmStruct, "m" }));
                }
                if (!double.IsNaN(medThrFullD) && medThrFullD >= 10.0)
                {
                    string td = Whole(imperial ? (medThrFullD * FtPerM) : medThrFullD);
                    string tmStruct = Whole(medThrFullD);
                    hits.Add(new KeyValuePair<double, string[]>(12.0 + medThrFullD / 10.0, new[] {
                        "pickup", "FULL THR +" + td + " " + dUnitU + " LATE", "FULL THR " + td + " " + dUnitU + " EARLIER",
                        isOval ? ("Full throttle " + td + " " + dUnit + " later off turn") : ("Full throttle " + td + " " + dUnit + " later than best lap"),
                        isOval ? ("Commit to full drive " + td + " " + dUnit + " earlier") : ("Commit to full throttle " + td + " " + dUnit + " earlier"),
                        "throttle", tmStruct, "m" }));
                }
            }

            hits.Sort(delegate (KeyValuePair<double, string[]> x, KeyValuePair<double, string[]> y) { return y.Key.CompareTo(x.Key); });
            if (hits.Count == 0)
            {
                // Even if no deep threshold tripped, NEVER leave a platitude
                c.Code = ""; c.Phase = ""; c.Value = double.NaN; c.Unit = ""; c.Board = "";
                c.Happened = "Lost " + c.Lost.ToString("0.000", Inv) + " s across corner phase";
                c.Try = advice ? "Compare pedal and GPS traces side by side" : "";
                c.DeepCode = "trace";
                c.DeepLabel = "TRACE DELTA " + c.Lost.ToString("0.000", Inv) + " S";
                c.DeepTry = "COMPARE PEDAL TRACES";
                return;
            }

            for (int i = 0; i < hits.Count && i < 3; i++) c.DeepChips.Add(hits[i].Value[1]);
            string[] top = hits[0].Value;
            c.DeepCode = top[0];
            c.DeepLabel = top[1];
            c.DeepTry = top[2];
            c.Happened = top[3];
            c.Try = advice ? top[4] : "";
            c.Board = ""; // Fake hallucinated brake board strings permanently removed
            if (top[5].Length > 0)
            {
                c.Code = top[0] == "brake" ? "brake" : (top[0] == "center" ? "min" : "pickup");
                c.Phase = top[5];
                double parsedV;
                c.Value = double.TryParse(top[6], NumberStyles.Float, Inv, out parsedV) ? parsedV : double.NaN;
                c.Unit = top[7];
            }
            else
            {
                c.Code = ""; c.Phase = ""; c.Value = double.NaN; c.Unit = "";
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

        static string TryThis(string code, Met refM, double L)
        {
            switch (code)
            {
                case "brake": return "Delay braking closer to best point";
                case "pickup": return "Commit to throttle closer to apex";
            }
            return "Compare pedal and GPS traces side by side";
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

        static RvCard MakeCard(CoachRow r, int minSupport, bool advice, LapTrace rf, List<LapTrace> compare, DeepPool pool, bool imperial, string discipline)
        {
            RvCard c = new RvCard(); c.Row = r; c.Lost = Median(r.Loss); c.Lap = r.Example;
            double v = 0; string second = "";
            if (r.Lost > 0) c.Code = PickCause(r, minSupport, out v, out second);
            c.Phase = PhaseOf(c.Code);
            c.Happened = Happened(c.Code, v, c.Lost, imperial);
            c.Try = advice ? TryThis(c.Code, r.M, rf.LengthM) : "";
            if (c.Code == "brake" || c.Code == "pickup") { c.Value = Math.Round(Math.Abs(v)); c.Unit = "m"; }
            else if (c.Code.Length > 0) { c.Value = Math.Round(Math.Abs(SpeedIn(v, imperial))); c.Unit = imperial ? "mph" : "km/h"; }
            c.Board = "";
            c.Check = advice ? second : "";
            ApplyCausalPhysics(c, rf, compare, pool, r.M, advice, imperial, discipline);
            return c;
        }

        // a clip of the lap the card shows, when the recorder kept one: its id, corner cue time, and lapStart offset in seconds
        static string ClipJson(string file, LapTrace lap, double p0)
        {
            try
            {
                if (lap == null || lap.Tm == null) return "null";
                RecClip c = Recorder.ClipForShare(Path.GetFileName(file) + ":" + lap.Lap.ToString(Inv));
                if (c == null || c.Id.Length == 0) return "null";
                return "{\"id\":" + Json_.S(c.Id)
                     + ",\"at\":" + F(Math.Max(0, c.LapStartOffset + CueAt(lap, p0)), "0.0")
                     + ",\"lapStart\":" + F(Math.Max(0, c.LapStartOffset), "0.00") + "}";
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
            CornerEvidence ev = c.Ev;
            sb.Append(",\"evidence\":{\"peakBrk\":").Append(ev.HasPeakBrk ? Nn(ev.PeakBrk, "0") : "null")
              .Append(",\"refPeakBrk\":").Append(ev.HasPeakBrk ? Nn(ev.RefPeakBrk, "0") : "null")
              .Append(",\"trailMs\":").Append(Nn(ev.TrailMs, "0")).Append(",\"refTrailMs\":").Append(Nn(ev.RefTrailMs, "0"))
              .Append(",\"coastMs\":").Append(Nn(ev.CoastMs, "0")).Append(",\"refCoastMs\":").Append(Nn(ev.RefCoastMs, "0"))
              .Append(",\"apexOffM\":").Append(ev.HasApexOff ? Nn(ev.ApexOffM, "0.0") : "null")
              .Append(",\"thrOnDeltaM\":").Append(ev.HasThrOnDelta ? Nn(ev.ThrOnDeltaM, "0.0") : "null")
              .Append(",\"exitDeltaMph\":").Append(ev.HasExitDelta ? Nn(ev.ExitDeltaSpd, "0.0") : "null")
              .Append(",\"absMs\":").Append(Nn(ev.AbsMs, "0")).Append(",\"rampMs\":").Append(Nn(ev.RampMs, "0"))
              .Append(",\"lifts\":").Append(ev.Lifts).Append('}');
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
            string discipline = Coaching.ClassifyDiscipline(TrackMaps.YamlValue(yaml, "TrackType"), fl.Track);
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
            sb.Append("{\"state\":\"ready\",\"v\":").Append(Review.Version).Append(",\"sig\":").Append(Json_.S(sig)).Append(",\"units\":").Append(Json_.S(imperial ? "imperial" : "metric")).Append(",\"discipline\":").Append(Json_.S(discipline));
            sb.Append(",\"session\":{\"id\":").Append(Json_.S(Path.GetFileName(file))).Append(",\"track\":").Append(Json_.S(fl.Track)).Append(",\"config\":").Append(Json_.S(fl.Config))
              .Append(",\"car\":").Append(Json_.S(fl.Car)).Append(",\"carId\":").Append(Json_.S(ReviewCarId(yaml))).Append(",\"trackId\":").Append(Json_.S(fl.TrackId))
              .Append(",\"discipline\":").Append(Json_.S(discipline))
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
            double envTrackF = double.NaN, envAirF = double.NaN, envFuelG = double.NaN;
            if (best != null) ReadEnvAt(file, best.StartRecord, out envTrackF, out envAirF, out envFuelG);
            sb.Append(",\"conditions\":").Append(Json_.S(best != null ? ConditionsLine(file, best.StartRecord, imperial) : ""))
              .Append(",\"env\":{\"trackTempF\":").Append(double.IsNaN(envTrackF) ? "null" : F(envTrackF, "0.0"))
              .Append(",\"airTempF\":").Append(double.IsNaN(envAirF) ? "null" : F(envAirF, "0.0"))
              .Append(",\"fuelGal\":").Append(double.IsNaN(envFuelG) ? "null" : F(envFuelG, "0.0"))
              .Append("}}");

            // the cards
            bool haveMap = cs != null && cs.Turns != null && cs.Turns.Count > 0 && rf != null && rf.Corners.Count > 0;
            bool habits = rf != null && refKind == "session" && counted >= 3;
            List<RvCard> cards = new List<RvCard>(); List<CoachRow> rows = new List<CoachRow>();
            List<LapTrace> compare = new List<LapTrace>();
            string note = null, noteCode = null;      // noteCode: the same note as a code the page turns into its label (W2)
            if (habits)
            {
                // MAD-based rhythm cutoff: best + min(max(3.5% of best, 2*MAD), 8% of best) so short-oval tire-falloff laps stay in rhythm
                List<double> ctTimes = new List<double>();
                foreach (LapTrace lt in countedTr) ctTimes.Add(lt.Time);
                double medTime = Median(ctTimes);
                List<double> absDevs = new List<double>();
                foreach (double tt in ctTimes) absDevs.Add(Math.Abs(tt - medTime));
                double mad = Median(absDevs);
                double pad = Math.Max(rf.Time * 0.035, 2.0 * mad);
                double cutoff = rf.Time + Math.Min(pad, rf.Time * 0.08);
                foreach (LapTrace lt in countedTr) if (!SameLap(lt, rf) && lt.Time <= cutoff) compare.Add(lt);
                if (compare.Count < 2) habits = false; // never invent a "habit" from 1 lap after rhythm filter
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
            // Pick typical map lap early so DeepPool loads its 60 Hz channels & GPS alongside all rhythm laps in one pass
            LapTrace mapLap = null;
            if (rf != null && compare.Count > 0)
            {
                List<double> times = new List<double>(); foreach (LapTrace lt in compare) times.Add(lt.Time);
                double med = Median(times); foreach (LapTrace lt in compare) if (mapLap == null || Math.Abs(lt.Time - med) < Math.Abs(mapLap.Time - med)) mapLap = lt;
            }
            DeepPool deepPool = (haveMap && rf != null) ? BuildDeepPool(rf, compare, mapLap, traces) : new DeepPool();
            if (haveMap && compare.Count > 0) rows = RowsAgainst(rf, compare);
            if (habits)
            {
                foreach (CoachRow r in rows)
                {
                    if (cards.Count >= 3) break;
                    double med = Median(r.Loss);
                    if (double.IsNaN(med) || med < CoachMinLoss) break;
                    RvCard c = MakeCard(r, 2, true, rf, compare, deepPool, imperial, discipline); c.Rank = cards.Count + 1;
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
                    RvCard c = MakeCard(rows[0], 1, false, rf, compare, deepPool, imperial, discipline); c.Rank = 1;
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
                string head = "Next time: " + Spoken(c.Row.M, Detected(cs, c.Row.M.N)) + ", " + Lower1(c.Try) + (Regex.IsMatch(c.Try, @"\d") ? "" : ", worth " + F(c.Lost, "0.000") + " s");
                plan = head + (c.Check.Length > 0 ? ", check the " + c.Check : "");
                if (Review.Lint(plan) != null) plan = head;
                if (Review.Lint(plan) != null) plan = "Next time: " + Spoken(c.Row.M, Detected(cs, c.Row.M.N)) + ", worth " + F(c.Lost, "0.000") + " s";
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
                        air = MakeCard(ar[0], 1, true, rf, new List<LapTrace> { q }, deepPool, imperial, discipline); air.Rank = 1; air.CleanAir = true; air.Sample = "clean-air lap " + q.Lap; air.OnLap = q.Lap;
                    }
                }
            }
            List<int> incLaps = IncidentLaps(story);
            sb.Append(",\"race\":"); AppendRace(sb, story, rows, air, file, cs, story != null && rf != null ? CleanHere(rf, traces, incLaps) : null);

            // the map: legacy 100-bin gain (sums to best - lap) + high-res 5m fixed-scale delta5m, pedal5m, speed5m, all corners & dual GPS trajectories
            sb.Append(",\"map\":{\"key\":").Append(Json_.S(s.Key)).Append(",\"id\":").Append(TrackIdNum(s.TrackId)).Append(",\"lap\":").Append(mapLap != null ? mapLap.Lap.ToString(Inv) : "null").Append(",\"gain\":[");
            if (mapLap != null)
            {
                double[] rawG = new double[100];
                for (int i = 0; i < 100; i++)
                {
                    double a = i / 100.0, b = (i + 1) / 100.0;
                    rawG[i] = Span(rf, a * rf.LengthM, b * rf.LengthM) - Span(mapLap, a * mapLap.LengthM, b * mapLap.LengthM);
                }
                for (int i = 0; i < 100; i++)
                {
                    if (i > 0) sb.Append(',');
                    double sm = (rawG[(i + 99) % 100] + rawG[i] + rawG[(i + 1) % 100]) / 3.0;
                    sb.Append(F(sm, "0.000"));
                }
            }
            sb.Append("],\"delta5m\":[");
            if (mapLap != null && rf != null && rf.LengthM > 10)
            {
                double Lm = rf.LengthM;
                int bins = Math.Max(1, (int)Math.Ceiling(Lm / 5.0));
                for (int i = 0; i < bins; i++)
                {
                    if (i > 0) sb.Append(',');
                    double d0 = i * 5.0, d1 = Math.Min(Lm, (i + 1) * 5.0), ds = Math.Max(1.0, d1 - d0);
                    double rate = (Span(rf, d0, d1) - Span(mapLap, d0 * mapLap.LengthM / Lm, d1 * mapLap.LengthM / Lm)) / ds;
                    if (rate > 0.004) rate = 0.004; else if (rate < -0.004) rate = -0.004;
                    sb.Append(F(rate, "0.0000"));
                }
            }
            LapTrace mapSrc = mapLap ?? bestTr ?? (traces.Count > 0 ? traces[0] : null);
            sb.Append("],\"pedal5m\":[");
            if (mapSrc != null && mapSrc.LengthM > 10)
            {
                double Lm = mapSrc.LengthM; int bins = Math.Max(1, (int)Math.Ceiling(Lm / 5.0));
                for (int i = 0; i < bins; i++)
                {
                    if (i > 0) sb.Append(',');
                    double dm = Math.Min(Lm - 0.1, i * 5.0 + 2.5);
                    double br = ChAt(mapSrc, mapSrc.Brk, dm), th = ChAt(mapSrc, mapSrc.Thr, dm);
                    int code5 = (br >= 0.02 && th >= 0.05) ? 4 : (br >= 0.02 ? 1 : (th >= 0.85 ? 2 : (th >= 0.05 ? 3 : 0)));
                    sb.Append(code5.ToString(Inv));
                }
            }
            sb.Append("],\"speed5m\":[");
            if (mapSrc != null && mapSrc.LengthM > 10)
            {
                double Lm = mapSrc.LengthM; int bins = Math.Max(1, (int)Math.Ceiling(Lm / 5.0));
                for (int i = 0; i < bins; i++)
                {
                    if (i > 0) sb.Append(',');
                    double dm = Math.Min(Lm - 0.1, i * 5.0 + 2.5);
                    double sp = SpeedIn(ChAt(mapSrc, mapSrc.Spd, dm) * 3.6, imperial);
                    sb.Append(((int)Math.Round(sp)).ToString(Inv));
                }
            }
            sb.Append("],\"corners\":[");
            if (cs != null && cs.Turns != null)
            {
                DpLap mDp = null;
                if (mapLap != null) deepPool.ByLap.TryGetValue(mapLap, out mDp);
                for (int i = 0; i < cs.Turns.Count; i++)
                {
                    CornerTurn ct = cs.Turns[i];
                    if (i > 0) sb.Append(',');
                    double cLost = double.NaN, cOff = double.NaN, cBrkP = double.NaN, cThrP = double.NaN;
                    foreach (CoachRow rw in rows) if (rw.M.N == ct.N) { cLost = Median(rw.Loss); break; }
                    if (mapSrc != null)
                    {
                        Met mm = ByN(mapSrc.Corners, ct.N);
                        if (mm != null && mapSrc.LengthM > 10)
                        {
                            if (mm.HasBrake) cBrkP = DistNorm(mm.BrakeM, mapSrc.LengthM) / mapSrc.LengthM;
                            if (mm.HasThrOn) cThrP = DistNorm(mm.ThrOnM, mapSrc.LengthM) / mapSrc.LengthM;
                        }
                    }
                    if (mDp != null && deepPool.RefDp != null && mDp.Line && deepPool.RefDp.Line && mDp.M == deepPool.RefDp.M)
                    {
                        double off = LineOffset(mDp, deepPool.RefDp, Ix(mDp, ct.Pa * mDp.L));
                        if (!double.IsNaN(off) && Math.Abs(off) < 30) cOff = off;
                    }
                    sb.Append("{\"n\":").Append(ct.N).Append(",\"label\":").Append(Json_.S(LabelOf(ct))).Append(",\"name\":").Append(Json_.S(ct.Name ?? ""))
                      .Append(",\"p0\":").Append(F(ct.P0, "0.0000")).Append(",\"pa\":").Append(F(ct.Pa, "0.0000")).Append(",\"p1\":").Append(F(ct.P1, "0.0000"))
                      .Append(",\"lost\":").Append(double.IsNaN(cLost) ? "null" : F(cLost, "0.000"))
                      .Append(",\"apexOffM\":").Append(double.IsNaN(cOff) ? "null" : F(cOff, "0.0"))
                      .Append(",\"brakeP\":").Append(double.IsNaN(cBrkP) ? "null" : F(cBrkP, "0.0000"))
                      .Append(",\"thrOnP\":").Append(double.IsNaN(cThrP) ? "null" : F(cThrP, "0.0000")).Append('}');
                }
            }
            sb.Append("],\"gps\":");
            AppendDualGps(sb, deepPool, mapLap, rf);
            sb.Append(",\"marks\":[");
            for (int i = 0; i < cards.Count; i++) { if (i > 0) sb.Append(','); sb.Append("{\"n\":").Append(cards[i].Rank).Append(",\"p\":").Append(F(cards[i].Row.M.Pa, "0.0000")).Append(",\"label\":").Append(Json_.S(cards[i].Row.M.Label)).Append(",\"cn\":").Append(cards[i].Row.M.N).Append('}'); }
            sb.Append("]}");

            // Absolute median corner times across ALL corners (for non-inverted Progress trends!)
            sb.Append(",\"cornerMedians\":[");
            List<LapTrace> medPool = countedTr.Count > 0 ? countedTr : traces;
            if (cs != null && cs.Turns != null && medPool.Count > 0)
            {
                bool firstCm = true;
                foreach (CornerTurn ct in cs.Turns)
                {
                    List<double> ctList = new List<double>();
                    foreach (LapTrace lt in medPool)
                    {
                        Met mm = ByN(lt.Corners, ct.N);
                        if (mm != null && mm.Time > 0.1) ctList.Add(mm.Time);
                    }
                    if (ctList.Count == 0) continue;
                    ctList.Sort();
                    if (!firstCm) sb.Append(','); firstCm = false;
                    sb.Append("{\"n\":").Append(ct.N).Append(",\"label\":").Append(Json_.S(LabelOf(ct)))
                      .Append(",\"medianTime\":").Append(F(Median(ctList), "0.000"))
                      .Append(",\"bestTime\":").Append(F(ctList[0], "0.000"))
                      .Append(",\"laps\":").Append(ctList.Count).Append('}');
                }
            }
            sb.Append(']');

            // every full lap of the session (lap truth from the lap store), its iRacing sectors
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
            sb.Append(",\"gg\":"); AppendGgPoints(sb, mapSrc);
            sb.Append(",\"microSectors\":");
            if (mapLap != null && rf != null && mapLap.Mini != null && rf.Mini != null && mapLap.Mini.Length == 24 && rf.Mini.Length == 24)
            {
                sb.Append('[');
                for (int k = 0; k < 24; k++) { if (k > 0) sb.Append(','); sb.Append(F(mapLap.Mini[k] - rf.Mini[k], "0.0000")); }
                sb.Append(']');
            }
            else sb.Append("null");
            sb.Append(",\"note\":").Append(note == null ? "null" : Json_.S(note)).Append(",\"noteCode\":").Append(noteCode == null ? "null" : Json_.S(noteCode)).Append('}');

            cornersJson = CornerTable(sig, imperial, traces, recOf, best, rf, refRec, refFile, cs, deepPool);
            return sb.ToString();
        }

        static void AppendGgPoints(StringBuilder sb, LapTrace lt)
        {
            if (lt == null || lt.Lat == null || lt.Lon == null || lt.Metres < 10) { sb.Append("null"); return; }
            int M = lt.Metres;
            int step = Math.Max(1, M / 180);
            sb.Append('[');
            bool first = true;
            for (int i = 0; i < M; i += step)
            {
                double latG = lt.Lat[i] / Gs, lonG = lt.Lon[i] / Gs;
                if (double.IsNaN(latG) || double.IsNaN(lonG) || Math.Abs(latG) > 8.0 || Math.Abs(lonG) > 8.0) continue;
                float br = lt.Brk != null && i < lt.Brk.Length ? lt.Brk[i] : 0f;
                float th = lt.Thr != null && i < lt.Thr.Length ? lt.Thr[i] : 0f;
                int mode = (br >= 0.03f && th >= 0.10f) ? 4 : (br >= 0.03f ? 1 : (th >= 0.85f ? 2 : (th >= 0.10f ? 3 : 0)));
                if (!first) sb.Append(','); first = false;
                sb.Append('[').Append(F(latG, "0.00")).Append(',').Append(F(lonG, "0.00")).Append(',').Append(mode.ToString(Inv)).Append(']');
            }
            sb.Append(']');
        }

        static void ReadEnvAt(string path, long rec, out double trackF, out double airF, out double fuelGal)
        {
            trackF = double.NaN; airF = double.NaN; fuelGal = double.NaN;
            try
            {
                using (IbtFile t = IbtFile.Open(path, true))
                {
                    if (t == null) return;
                    double[][] v = t.Channels(new string[] { "TrackTemp", "TrackTempCrew", "AirTemp", "FuelLevel" }, Math.Max(0, rec), 1);
                    double tc = v[0] != null && v[0].Length > 0 ? v[0][0] : (v[1] != null && v[1].Length > 0 ? v[1][0] : double.NaN);
                    double ac = v[2] != null && v[2].Length > 0 ? v[2][0] : double.NaN;
                    double fl = v[3] != null && v[3].Length > 0 ? v[3][0] : double.NaN;
                    if (!double.IsNaN(tc) && tc > -50 && tc < 90) trackF = tc * 9.0 / 5.0 + 32.0;
                    if (!double.IsNaN(ac) && ac > -50 && ac < 90) airF = ac * 9.0 / 5.0 + 32.0;
                    if (!double.IsNaN(fl) && fl >= 0) fuelGal = fl / 3.785411784;
                }
            }
            catch { }
        }

        static void AppendDualGps(StringBuilder sb, DeepPool pool, LapTrace mapLap, LapTrace rf)
        {
            DpLap rdp = pool != null ? pool.RefDp : null;
            DpLap ldp = null;
            if (pool != null && mapLap != null) pool.ByLap.TryGetValue(mapLap, out ldp);
            if (rdp == null || !rdp.Line) { sb.Append("null"); return; }
            int step = 3;
            sb.Append("{\"stepM\":").Append(step).Append(",\"lengthM\":").Append(F(rdp.L, "0.0")).Append(",\"ref\":[");
            bool first = true;
            for (int i = 0; i < rdp.M; i += step)
            {
                if (!first) sb.Append(','); first = false;
                sb.Append('[').Append(F(rdp.X[i], "0.00")).Append(',').Append(F(rdp.Y[i], "0.00")).Append(']');
            }
            sb.Append("],\"lap\":");
            if (ldp == null || !ldp.Line) sb.Append("null");
            else
            {
                sb.Append('['); first = true;
                for (int i = 0; i < ldp.M; i += step)
                {
                    if (!first) sb.Append(','); first = false;
                    sb.Append('[').Append(F(ldp.X[i], "0.00")).Append(',').Append(F(ldp.Y[i], "0.00")).Append(']');
                }
                sb.Append(']');
            }
            sb.Append('}');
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
        // CleanHere: count incident/off-track-free laps (or laps within 1.5% of reference lap time without a corner blowup)
        // so a wire-to-wire 0x P1 race with natural tire wear never reports "1 OF 20 CLEAN HERE".
        static Dictionary<int, int[]> CleanHere(LapTrace rf, List<LapTrace> laps) { return CleanHere(rf, laps, null); }
        static Dictionary<int, int[]> CleanHere(LapTrace rf, List<LapTrace> laps, List<int> incLaps)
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
                    bool hadInc = (incLaps != null && incLaps.Contains(l.Lap)) || (l.Truth != null && l.Truth.Incident);
                    bool hadOff = l.OffAny || l.Skip == "off";
                    double dCorner = CompareMet(a, bm, rf.LengthM).DTime;
                    bool paceClean = l.Time <= rf.Time * 1.015 || dCorner < Math.Max(0.25, bm.Time * 0.05);
                    if (SameLap(l, rf) || (!hadInc && !hadOff && paceClean)) clean++;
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
        static string CornerTable(string sig, bool imperial, List<LapTrace> traces, Dictionary<LapTrace, LapRec> recOf, LapRec best, LapTrace rf, LapRec refRec, string refFile, CornerSet cs, DeepPool pool)
        {
            StringBuilder sb = new StringBuilder(12000);
            sb.Append("{\"sig\":").Append(Json_.S(sig)).Append(",\"units\":").Append(Json_.S(imperial ? "mph" : "km/h")).Append(",\"best\":").Append(best != null ? best.N.ToString(Inv) : "null");
            // P3 (findings-pass-3 item 7): the column labels, never sentences (the guide holds the definitions; copy-lint scans these)
            sb.Append(",\"defs\":{\"brakeM\":\"BRAKE POINT\",\"minSpeed\":\"MIN SPEED\",\"pickupM\":\"THROTTLE ON\",\"time\":\"TIME\"}");
            sb.Append(",\"laps\":[");
            bool first = true;
            foreach (LapTrace lt in traces)
            {
                if (lt.Corners.Count == 0) continue;
                if (!first) sb.Append(','); first = false;
                GpsLine lg = null;
                if (pool != null) pool.GpsByLap.TryGetValue(lt, out lg);
                LapRec lr; recOf.TryGetValue(lt, out lr);
                AppendTableLap(sb, lt, lr != null ? lr.N : lt.Lap, lr != null ? lr.Time : lt.Time, lr != null && lr.Counted, null, imperial, cs, lg, pool != null ? pool.RefGps : null);
            }
            sb.Append("],\"ref\":");
            if (rf == null || rf.Corners.Count == 0) sb.Append("null");
            else AppendTableLap(sb, rf, refRec.N, refRec.Time, refRec.Counted, Path.GetFileName(refFile), imperial, cs, pool != null ? pool.RefGps : null, null);
            return sb.Append('}').ToString();
        }

        static void AppendTableLap(StringBuilder sb, LapTrace lt, int n, double time, bool counted, string file, bool imperial, CornerSet cs, GpsLine lg, GpsLine rg)
        {
            sb.Append("{\"n\":").Append(n).Append(",\"time\":").Append(F(time, "0.000")).Append(",\"counted\":").Append(counted ? "true" : "false");
            if (file != null) sb.Append(",\"file\":").Append(Json_.S(file));
            sb.Append(",\"mini\":");
            if (lt.Mini != null && lt.Mini.Length == 24)
            {
                sb.Append('[');
                for (int k = 0; k < 24; k++) { if (k > 0) sb.Append(','); sb.Append(F(lt.Mini[k], "0.0000")); }
                sb.Append(']');
            }
            else sb.Append("null");
            sb.Append(",\"gg\":"); AppendGgPoints(sb, lt);
            sb.Append(",\"rows\":[");
            for (int i = 0; i < lt.Corners.Count; i++)
            {
                Met m = lt.Corners[i]; if (i > 0) sb.Append(',');
                double offM = double.NaN;
                if (lg != null && rg != null && lg != rg && lg.M == rg.M)
                {
                    double o = GpsLineOffset(lg, rg, m.Pa);
                    if (!double.IsNaN(o) && Math.Abs(o) < 30.0) offM = o;
                }
                double ax, ay, tx, ty;
                bool hasPose = GpsApexPose(lg, m.Pa, out ax, out ay, out tx, out ty);
                sb.Append("{\"n\":").Append(m.N).Append(",\"label\":").Append(Json_.S(m.Label)).Append(",\"name\":").Append(Json_.S(m.Name))
                  .Append(",\"detected\":").Append(Detected(cs, m.N) ? "true" : "false")
                  .Append(",\"brakeM\":").Append(NZ(m.HasBrake, m.BrakeM, "0")).Append(",\"minSpeed\":").Append(NZ(m.HasMin, SpeedIn(m.Min, imperial), "0.0"))
                  .Append(",\"pickupM\":").Append(NZ(m.HasPickup, m.Pickup, "0")).Append(",\"time\":").Append(F(m.Time, "0.000"))
                  .Append(",\"thrOnM\":").Append(NZ(m.HasThrOn, m.ThrOnM, "0")).Append(",\"thrLifts\":").Append(m.ThrLifts)
                  .Append(",\"peakBrakePct\":").Append(Nn(m.PeakBrakePct, "0")).Append(",\"rampToPeakMs\":").Append(Nn(m.RampToPeakMs, "0"))
                  .Append(",\"trailBrakeMs\":").Append(Nn(m.TrailBrakeMs, "0")).Append(",\"coastMs\":").Append(Nn(m.CoastMs, "0"))
                  .Append(",\"overlapMs\":").Append(Nn(m.OverlapMs, "0")).Append(",\"exitSpeed\":").Append(NZ(m.HasExit, SpeedIn(m.Exit, imperial), "0.0"))
                  .Append(",\"apexOffM\":").Append(double.IsNaN(offM) ? "null" : F(offM, "0.0"));
                if (hasPose)
                {
                    sb.Append(",\"ax\":").Append(F(ax, "0.00")).Append(",\"ay\":").Append(F(ay, "0.00"))
                      .Append(",\"tx\":").Append(F(tx, "0.0000")).Append(",\"ty\":").Append(F(ty, "0.0000"));
                }
                sb.Append('}');
            }
            sb.Append("]}");
        }
    }
}
