// Garage 61 Pro Reference Telemetry Bridge V2 (dash\src\garage61.cs):
// Structured integration with Garage 61's v1 REST API (https://garage61.net/api/v1/...).
//   - Caches car & track ID catalogs (/api/v1/cars, /api/v1/tracks) and matches iRacing CarName/TrackName gracefully.
//   - Queries /api/v1/laps with structured car, track, clean=true, matching Track Temp (+/- 5 C).
//   - Picks two target tiers: PACE TARGET (~1.0 s faster than Peter) and PRO / ALIEN (fastest clean lap).
//   - Downloads actual lap telemetry CSV (/api/v1/laps/{id}/csv), resamples onto Paddock's 1 m grid
//     (Time, Speed, Throttle, Brake, SteeringWheelAngle, Gear, Lat, Lon), and caches to dash\data\g61.
// Reads Personal Access Token from dash\g61.key (never logged, never committed). Unconfigured -> configured=false.
//   GET /api/g61                                           -> { configured, cachedRefs, hint }
//   GET /api/g61/ref?car=...&track=...&tier=target|pro     -> cached or live resampled reference telemetry (idle only)
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class Garage61
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        static string cacheDir = "", keyFile = "";

        sealed class G61Entity
        {
            public string Id = "", Name = "", ShortName = "", PlatformId = "", Variant = "";
            public double LengthM;
            public string Norm = "";
            public string[] Tokens = new string[0];
        }

        sealed class G61Lap
        {
            public string Id = "", Driver = "", Date = "", CarId = "", TrackId = "";
            public double LapTime, TrackTempC = double.NaN;
            public bool Clean = true;
        }

        sealed class CsvPt
        {
            public double D, T, Spd, Thr, Brk, Str, Gear, Lat, Lon;
        }

        static List<G61Entity> carCatalog, trackCatalog;
        static DateTime carCatalogAt = DateTime.MinValue, trackCatalogAt = DateTime.MinValue;

        public static void Init(string dashDir)
        {
            if (string.IsNullOrEmpty(dashDir)) return;
            keyFile = Path.Combine(dashDir, "g61.key");
            cacheDir = Path.Combine(dashDir, @"data\g61");
            try { Directory.CreateDirectory(cacheDir); } catch { }
        }

        static string Token()
        {
            try
            {
                if (!string.IsNullOrEmpty(keyFile) && File.Exists(keyFile))
                {
                    string t = File.ReadAllText(keyFile, Encoding.UTF8).Trim();
                    if (t.Length >= 16) return t;
                }
            }
            catch { }
            string env = (Environment.GetEnvironmentVariable("GARAGE61_API_KEY") ?? "").Trim();
            return env.Length >= 16 ? env : "";
        }

        public static string StatusJson()
        {
            bool cfg = Token().Length > 0;
            int cnt = 0;
            try
            {
                if (!string.IsNullOrEmpty(cacheDir) && Directory.Exists(cacheDir))
                {
                    foreach (string f in Directory.GetFiles(cacheDir, "ref_*.json")) cnt++;
                    if (cnt == 0) cnt = Directory.GetFiles(cacheDir, "*.json").Length;
                }
            }
            catch { }
            return "{\"configured\":" + (cfg ? "true" : "false")
                 + ",\"cachedRefs\":" + cnt.ToString(Inv)
                 + ",\"hint\":" + Json_.S(cfg ? "Garage 61 v1 API active" : "Paste your free Garage 61 Personal Access Token into dash\\g61.key")
                 + "}";
        }

        // Backward-compatible 2-arg entry point used by existing irdash.cs route
        public static string RefJson(string car, string track)
        {
            return RefJson(car, track, "", double.NaN, 0, 0, "", "");
        }

        // Full query-dictionary entry point for irdash.cs V2 route hook
        public static string RefJson(Dictionary<string, string> q)
        {
            string car = Q(q, "car"), track = Q(q, "track"), tier = Q(q, "tier"), carId = Q(q, "carId"), trackId = Q(q, "trackId");
            double tempC = ParseD(Q(q, "tempC"), double.NaN);
            double best = ParseD(Q(q, "best"), 0);
            double lenM = ParseD(Q(q, "lengthM"), 0);
            return RefJson(car, track, tier, tempC, best, lenM, carId, trackId);
        }

        public static string RefJson(string car, string track, string tier, double trackTempC, double driverBestSec, double lengthM, string irCarId, string irTrackId)
        {
            string tok = Token();
            if (tok.Length == 0)
                return "{\"configured\":false,\"ok\":false,\"hint\":\"Paste your free Garage 61 Personal Access Token into dash\\\\g61.key\"}";
            car = (car ?? "").Trim(); track = (track ?? "").Trim();
            tier = (tier ?? "").Trim().ToLowerInvariant();
            if (tier != "target" && tier != "pro") tier = "both";
            if (car.Length == 0 || track.Length == 0)
                return "{\"configured\":true,\"ok\":false,\"error\":\"car and track required\"}";

            string tempSlug = double.IsNaN(trackTempC) ? "any" : ((int)Math.Round(trackTempC / 2.0) * 2).ToString(Inv);
            string bestSlug = driverBestSec > 10 ? ((int)Math.Round(driverBestSec)).ToString(Inv) : "0";
            string slug = Slug(car + "_" + track + "_" + tempSlug + "_" + bestSlug);
            string cf = string.IsNullOrEmpty(cacheDir) ? "" : Path.Combine(cacheDir, "ref_" + slug + ".json");

            // Return fresh cached reference even while driving
            if (cf.Length > 0)
            {
                try
                {
                    if (File.Exists(cf) && (DateTime.UtcNow - File.GetLastWriteTimeUtc(cf)).TotalHours < 12)
                    {
                        string cached = File.ReadAllText(cf, Encoding.UTF8);
                        if (cached.Contains("\"ok\":true")) return SelectTierView(cached, tier);
                    }
                }
                catch { }
            }

            if (RigState.SessionOn || RigState.Busy)
                return "{\"configured\":true,\"ok\":false,\"error\":\"skipped while driving\"}";

            try
            {
                ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
                List<G61Entity> cars = LoadCatalog("cars", tok);
                List<G61Entity> tracks = LoadCatalog("tracks", tok);
                G61Entity matchedCar = MatchEntity(cars, car, irCarId);
                G61Entity matchedTrack = MatchEntity(tracks, track, irTrackId);
                if (matchedCar == null || matchedTrack == null)
                {
                    return "{\"configured\":true,\"ok\":false,\"car\":" + Json_.S(car) + ",\"track\":" + Json_.S(track)
                         + ",\"error\":" + Json_.S("Garage 61 catalog match not found (" + (matchedCar == null ? "car" : "track") + ")") + "}";
                }

                double targetLenM = lengthM > 200 ? lengthM : (matchedTrack.LengthM > 200 ? matchedTrack.LengthM : 0);
                List<G61Lap> laps = QueryLaps(matchedCar.Id, matchedTrack.Id, tok);
                if (laps.Count == 0)
                {
                    return "{\"configured\":true,\"ok\":false,\"car\":" + Json_.S(car) + ",\"track\":" + Json_.S(track)
                         + ",\"matchedCar\":" + Json_.S(matchedCar.Name) + ",\"matchedTrack\":" + Json_.S(matchedTrack.Name)
                         + ",\"error\":\"no clean Garage 61 laps found for this combo\"}";
                }

                bool tempMatched = false;
                List<G61Lap> pool = FilterByTemp(laps, trackTempC, out tempMatched);
                pool.Sort(delegate (G61Lap a, G61Lap b) { return a.LapTime.CompareTo(b.LapTime); });

                G61Lap proLap = pool[0];
                G61Lap targetLap = PickTargetLap(pool, driverBestSec, proLap);

                string proTrace = LoadResampledTraceJson(proLap, targetLenM, tok);
                string targetTrace = (targetLap != null && targetLap.Id == proLap.Id) ? proTrace : LoadResampledTraceJson(targetLap, targetLenM, tok);

                StringBuilder sb = new StringBuilder(32768);
                sb.Append("{\"configured\":true,\"ok\":true")
                  .Append(",\"car\":").Append(Json_.S(car))
                  .Append(",\"track\":").Append(Json_.S(track))
                  .Append(",\"matchedCar\":").Append(Json_.S(matchedCar.Name))
                  .Append(",\"matchedTrack\":").Append(Json_.S(matchedTrack.Name))
                  .Append(",\"carId\":").Append(Json_.S(matchedCar.Id))
                  .Append(",\"trackId\":").Append(Json_.S(matchedTrack.Id))
                  .Append(",\"tempMatched\":").Append(tempMatched ? "true" : "false")
                  .Append(",\"trackTempC\":").Append(double.IsNaN(trackTempC) ? "null" : trackTempC.ToString("0.0", Inv))
                  .Append(",\"fetchedUtc\":").Append(Json_.S(DateTime.UtcNow.ToString("o", Inv)))
                  .Append(",\"poolCount\":").Append(pool.Count.ToString(Inv))
                  .Append(",\"target\":");
                AppendTierJson(sb, "target", targetLap, targetTrace);
                sb.Append(",\"pro\":");
                AppendTierJson(sb, "pro", proLap, proTrace);
                sb.Append('}');

                string fullJson = sb.ToString();
                if (cf.Length > 0)
                {
                    try { SaveAtomic(cf, fullJson); } catch { }
                }
                return SelectTierView(fullJson, tier);
            }
            catch (Exception ex)
            {
                Log.W("garage61: " + ex.Message);
                return "{\"configured\":true,\"ok\":false,\"error\":" + Json_.S(ex.Message) + "}";
            }
        }

        static string SelectTierView(string fullJson, string tier)
        {
            if (tier != "target" && tier != "pro") return fullJson;
            // Append requested tier tag cleanly without re-serializing huge trace arrays
            if (fullJson.EndsWith("}", StringComparison.Ordinal))
                return fullJson.Substring(0, fullJson.Length - 1) + ",\"tier\":" + Json_.S(tier) + "}";
            return fullJson;
        }

        static void AppendTierJson(StringBuilder sb, string tierName, G61Lap lap, string traceJson)
        {
            if (lap == null) { sb.Append("null"); return; }
            sb.Append("{\"tier\":").Append(Json_.S(tierName))
              .Append(",\"id\":").Append(Json_.S(lap.Id))
              .Append(",\"lapTime\":").Append(lap.LapTime.ToString("0.000", Inv))
              .Append(",\"driver\":").Append(Json_.S(lap.Driver))
              .Append(",\"date\":").Append(Json_.S(lap.Date))
              .Append(",\"clean\":").Append(lap.Clean ? "true" : "false")
              .Append(",\"trackTempC\":").Append(double.IsNaN(lap.TrackTempC) ? "null" : lap.TrackTempC.ToString("0.0", Inv))
              .Append(",\"trace\":").Append(string.IsNullOrEmpty(traceJson) ? "null" : traceJson)
              .Append('}');
        }

        static G61Lap PickTargetLap(List<G61Lap> sortedClean, double driverBestSec, G61Lap proLap)
        {
            if (sortedClean == null || sortedClean.Count == 0) return null;
            if (sortedClean.Count == 1) return sortedClean[0];
            double goal = driverBestSec > 10 ? (driverBestSec - 1.0) : (proLap.LapTime + 1.0);
            G61Lap best = null;
            double bestErr = double.MaxValue;
            foreach (G61Lap l in sortedClean)
            {
                if (driverBestSec > 10 && l.LapTime >= driverBestSec - 0.10) continue; // prefer strictly faster than Peter
                double err = Math.Abs(l.LapTime - goal);
                if (err < bestErr) { bestErr = err; best = l; }
            }
            if (best != null) return best;
            // Fallback: closest overall to goal
            foreach (G61Lap l in sortedClean)
            {
                double err = Math.Abs(l.LapTime - goal);
                if (err < bestErr) { bestErr = err; best = l; }
            }
            return best ?? sortedClean[0];
        }

        static List<G61Lap> FilterByTemp(List<G61Lap> laps, double trackTempC, out bool tempMatched)
        {
            tempMatched = false;
            if (double.IsNaN(trackTempC)) return new List<G61Lap>(laps);
            List<G61Lap> matched = new List<G61Lap>();
            foreach (G61Lap l in laps)
                if (!double.IsNaN(l.TrackTempC) && Math.Abs(l.TrackTempC - trackTempC) <= 5.0) matched.Add(l);
            if (matched.Count > 0) { tempMatched = true; return matched; }
            return new List<G61Lap>(laps);
        }

        // ---------------- Catalog loading & matching (/api/v1/cars, /api/v1/tracks) ----------------
        static List<G61Entity> LoadCatalog(string kind, string tok)
        {
            lock (gate)
            {
                if (kind == "cars" && carCatalog != null && (DateTime.UtcNow - carCatalogAt).TotalHours < 24) return carCatalog;
                if (kind == "tracks" && trackCatalog != null && (DateTime.UtcNow - trackCatalogAt).TotalHours < 24) return trackCatalog;
            }
            string cf = string.IsNullOrEmpty(cacheDir) ? "" : Path.Combine(cacheDir, "catalog_" + kind + ".json");
            string raw = null;
            if (cf.Length > 0)
            {
                try
                {
                    if (File.Exists(cf) && (DateTime.UtcNow - File.GetLastWriteTimeUtc(cf)).TotalDays < 7)
                        raw = File.ReadAllText(cf, Encoding.UTF8);
                }
                catch { }
            }
            if (string.IsNullOrEmpty(raw))
            {
                raw = HttpGet("https://garage61.net/api/v1/" + kind, tok, 10000);
                if (!string.IsNullOrEmpty(raw) && cf.Length > 0)
                {
                    try { SaveAtomic(cf, raw); } catch { }
                }
            }
            List<G61Entity> list = ParseEntities(raw);
            lock (gate)
            {
                if (kind == "cars") { carCatalog = list; carCatalogAt = DateTime.UtcNow; }
                else { trackCatalog = list; trackCatalogAt = DateTime.UtcNow; }
            }
            return list;
        }

        static List<G61Entity> ParseEntities(string json)
        {
            List<G61Entity> outp = new List<G61Entity>();
            if (string.IsNullOrEmpty(json)) return outp;
            object root;
            try { root = new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(json); }
            catch { return outp; }
            object[] arr = ExtractArray(root);
            if (arr == null) return outp;
            foreach (object o in arr)
            {
                Dictionary<string, object> d = o as Dictionary<string, object>;
                if (d == null) continue;
                G61Entity e = new G61Entity();
                e.Id = Str(d, "id");
                e.Name = Str(d, "name");
                e.ShortName = Str(d, "short_name");
                if (e.ShortName.Length == 0) e.ShortName = Str(d, "shortName");
                e.Variant = Str(d, "variant");
                if (e.Variant.Length == 0) e.Variant = Str(d, "config");
                e.PlatformId = Str(d, "platform_id");
                if (e.PlatformId.Length == 0) e.PlatformId = Str(d, "platformId");
                if (e.PlatformId.Length == 0) e.PlatformId = Str(d, "iracing_id");
                double len = Num(d, "track_length");
                if (double.IsNaN(len)) len = Num(d, "length");
                if (double.IsNaN(len)) len = Num(d, "trackLength");
                if (!double.IsNaN(len) && len > 0) e.LengthM = len < 50 ? len * 1000.0 : len;
                if (e.Id.Length == 0 || e.Name.Length == 0) continue;
                string full = e.Variant.Length > 0 && !e.Name.ToLowerInvariant().Contains(e.Variant.ToLowerInvariant()) ? (e.Name + " " + e.Variant) : e.Name;
                e.Norm = Norm(full);
                e.Tokens = SplitTokens(e.Norm);
                outp.Add(e);
            }
            return outp;
        }

        static G61Entity MatchEntity(List<G61Entity> list, string name, string platformId)
        {
            if (list == null || list.Count == 0) return null;
            if (!string.IsNullOrEmpty(platformId))
            {
                foreach (G61Entity e in list)
                    if (string.Equals(e.PlatformId, platformId, StringComparison.OrdinalIgnoreCase)) return e;
            }
            string qNorm = Norm(name);
            string[] qTok = SplitTokens(qNorm);
            if (qTok.Length == 0) return null;
            foreach (G61Entity e in list)
                if (e.Norm == qNorm || (e.ShortName.Length > 0 && Norm(e.ShortName) == qNorm)) return e;
            G61Entity best = null; double bestScore = 0;
            foreach (G61Entity e in list)
            {
                int hit = 0;
                foreach (string t in qTok)
                {
                    for (int i = 0; i < e.Tokens.Length; i++)
                        if (e.Tokens[i] == t) { hit++; break; }
                }
                if (hit == 0) continue;
                double union = qTok.Length + e.Tokens.Length - hit;
                double score = hit / Math.Max(1.0, union);
                if (e.Norm.Contains(qNorm) || qNorm.Contains(e.Norm)) score += 0.25;
                if (score > bestScore) { bestScore = score; best = e; }
            }
            return bestScore >= 0.35 ? best : null;
        }

        // ---------------- Structured laps query (/api/v1/laps) ----------------
        static List<G61Lap> QueryLaps(string carId, string trackId, string tok)
        {
            string url = "https://garage61.net/api/v1/laps?cars=" + Uri.EscapeDataString(carId)
                       + "&tracks=" + Uri.EscapeDataString(trackId)
                       + "&clean=true&limit=40";
            string raw = null;
            try { raw = HttpGet(url, tok, 10000); }
            catch
            {
                // Fallback parameter spelling if G61 endpoint uses singular car/track
                string alt = "https://garage61.net/api/v1/laps?car=" + Uri.EscapeDataString(carId)
                           + "&track=" + Uri.EscapeDataString(trackId)
                           + "&clean=true&limit=40";
                raw = HttpGet(alt, tok, 10000);
            }
            return ParseLaps(raw);
        }

        static List<G61Lap> ParseLaps(string json)
        {
            List<G61Lap> outp = new List<G61Lap>();
            if (string.IsNullOrEmpty(json)) return outp;
            object root;
            try { root = new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(json); }
            catch { return outp; }
            object[] arr = ExtractArray(root);
            if (arr == null) return outp;
            foreach (object o in arr)
            {
                Dictionary<string, object> d = o as Dictionary<string, object>;
                if (d == null) continue;
                G61Lap l = new G61Lap();
                l.Id = Str(d, "id");
                l.LapTime = Num(d, "lapTime");
                if (double.IsNaN(l.LapTime)) l.LapTime = Num(d, "lap_time");
                if (double.IsNaN(l.LapTime)) l.LapTime = Num(d, "time");
                if (l.Id.Length == 0 || double.IsNaN(l.LapTime) || l.LapTime <= 10 || l.LapTime > 900) continue;
                object clObj;
                if (d.TryGetValue("clean", out clObj) && clObj is bool) l.Clean = (bool)clObj;
                if (!l.Clean) continue;
                double tt = Num(d, "trackTemp");
                if (double.IsNaN(tt)) tt = Num(d, "track_temp");
                if (double.IsNaN(tt))
                {
                    object condObj;
                    if (d.TryGetValue("conditions", out condObj))
                    {
                        Dictionary<string, object> cd = condObj as Dictionary<string, object>;
                        if (cd != null) { tt = Num(cd, "trackTemp"); if (double.IsNaN(tt)) tt = Num(cd, "track_temp"); }
                    }
                }
                l.TrackTempC = tt;
                l.Date = Str(d, "startTime");
                if (l.Date.Length == 0) l.Date = Str(d, "createdAt");
                if (l.Date.Length == 0) l.Date = Str(d, "date");
                l.Driver = ExtractDriverName(d);
                outp.Add(l);
            }
            return outp;
        }

        static string ExtractDriverName(Dictionary<string, object> d)
        {
            string s = Str(d, "driverName");
            if (s.Length > 0) return s;
            object o;
            if (d.TryGetValue("driver", out o))
            {
                if (o is string) return (string)o;
                Dictionary<string, object> dd = o as Dictionary<string, object>;
                if (dd != null)
                {
                    string fn = Str(dd, "firstName"), ln = Str(dd, "lastName");
                    if (fn.Length > 0 || ln.Length > 0) return (fn + " " + ln).Trim();
                    string nm = Str(dd, "name"); if (nm.Length > 0) return nm;
                    string sl = Str(dd, "slug"); if (sl.Length > 0) return sl;
                }
            }
            return "Garage 61 Driver";
        }

        // ---------------- CSV download & 1 m resampling (/api/v1/laps/{id}/csv) ----------------
        static string LoadResampledTraceJson(G61Lap lap, double targetLenM, string tok)
        {
            if (lap == null || string.IsNullOrEmpty(lap.Id)) return null;
            int wantM = targetLenM > 200 ? (int)Math.Round(targetLenM) : 0;
            string cf = string.IsNullOrEmpty(cacheDir) ? "" : Path.Combine(cacheDir, "trace_" + Slug(lap.Id) + "_" + wantM.ToString(Inv) + ".json");
            if (cf.Length > 0 && File.Exists(cf))
            {
                try { return File.ReadAllText(cf, Encoding.UTF8); } catch { }
            }
            string csv;
            try { csv = HttpGet("https://garage61.net/api/v1/laps/" + Uri.EscapeDataString(lap.Id) + "/csv", tok, 15000); }
            catch (Exception ex) { Log.W("garage61 csv " + lap.Id + ": " + ex.Message); return null; }
            if (string.IsNullOrEmpty(csv)) return null;
            string resampled = ResampleCsvToJson(csv, lap.LapTime, targetLenM);
            if (resampled != null && cf.Length > 0)
            {
                try { SaveAtomic(cf, resampled); } catch { }
            }
            return resampled;
        }

        internal static string ResampleCsvToJson(string csv, double lapTime, double targetLenM)
        {
            if (string.IsNullOrEmpty(csv)) return null;
            StringReader sr = new StringReader(csv);
            string headerLine = sr.ReadLine();
            if (string.IsNullOrEmpty(headerLine)) return null;
            string[] cols = headerLine.Split(',');
            int cPct = -1, cDist = -1, cTime = -1, cSpd = -1, cThr = -1, cBrk = -1, cStr = -1, cGear = -1, cLat = -1, cLon = -1;
            for (int i = 0; i < cols.Length; i++)
            {
                string h = cols[i].Trim().Trim('"').ToLowerInvariant();
                if (h == "lapdistpct") cPct = i;
                else if (h == "lapdist" || h == "distance") cDist = i;
                else if (h == "lapcurrentlaptime" || h == "time" || h == "laptime") { if (cTime < 0) cTime = i; }
                else if (h == "sessiontime" && cTime < 0) cTime = i;
                else if (h == "speed") cSpd = i;
                else if (h == "throttle") cThr = i;
                else if (h == "brake") cBrk = i;
                else if (h == "steeringwheelangle" || h == "steering" || h == "steer") cStr = i;
                else if (h == "gear") cGear = i;
                else if (h == "lat" || h == "latitude") cLat = i;
                else if (h == "lon" || h == "lng" || h == "longitude") cLon = i;
            }
            if (cPct < 0 && cDist < 0) return null;

            List<CsvPt> raw = new List<CsvPt>(4096);
            double maxDist = 0, tFirst = double.NaN;
            string line;
            while ((line = sr.ReadLine()) != null)
            {
                if (line.Length == 0) continue;
                string[] f = line.Split(',');
                double pct = cPct >= 0 && cPct < f.Length ? ParseD(f[cPct], double.NaN) : double.NaN;
                double dist = cDist >= 0 && cDist < f.Length ? ParseD(f[cDist], double.NaN) : double.NaN;
                if (double.IsNaN(pct) && double.IsNaN(dist)) continue;
                CsvPt p = new CsvPt();
                p.D = !double.IsNaN(dist) ? dist : pct;
                if (!double.IsNaN(dist) && dist > maxDist) maxDist = dist;
                double tv = cTime >= 0 && cTime < f.Length ? ParseD(f[cTime], double.NaN) : double.NaN;
                if (!double.IsNaN(tv))
                {
                    if (double.IsNaN(tFirst)) tFirst = tv;
                    p.T = tv - tFirst;
                }
                else p.T = double.NaN;
                p.Spd = cSpd >= 0 && cSpd < f.Length ? ParseD(f[cSpd], 0) : 0;
                p.Thr = cThr >= 0 && cThr < f.Length ? ParseD(f[cThr], 0) : 0;
                p.Brk = cBrk >= 0 && cBrk < f.Length ? ParseD(f[cBrk], 0) : 0;
                p.Str = cStr >= 0 && cStr < f.Length ? ParseD(f[cStr], 0) : 0;
                p.Gear = cGear >= 0 && cGear < f.Length ? ParseD(f[cGear], 0) : 0;
                p.Lat = cLat >= 0 && cLat < f.Length ? ParseD(f[cLat], 0) : 0;
                p.Lon = cLon >= 0 && cLon < f.Length ? ParseD(f[cLon], 0) : 0;
                raw.Add(p);
            }
            if (raw.Count < 20) return null;

            double L = targetLenM > 200 ? targetLenM : (maxDist > 200 ? maxDist : 4000.0);
            bool usingPct = cDist < 0 || maxDist <= 2.0;
            if (usingPct)
            {
                for (int i = 0; i < raw.Count; i++) raw[i].D = raw[i].D * L;
            }
            // Synthesize monotonic time from speed if CSV omitted Time column
            if (double.IsNaN(tFirst))
            {
                double accT = 0;
                raw[0].T = 0;
                for (int i = 1; i < raw.Count; i++)
                {
                    double dd = Math.Max(0, raw[i].D - raw[i - 1].D);
                    double v = Math.Max(2.0, 0.5 * (raw[i].Spd + raw[i - 1].Spd));
                    accT += dd / v;
                    raw[i].T = accT;
                }
            }
            // Filter strictly monotonic distance samples
            List<CsvPt> pts = new List<CsvPt>(raw.Count);
            double lastD = -1e9;
            for (int i = 0; i < raw.Count; i++)
            {
                if (raw[i].D < 0 || raw[i].D > L + 5) continue;
                if (raw[i].D <= lastD + 0.05) continue;
                if (pts.Count > 0 && raw[i].T < pts[pts.Count - 1].T) raw[i].T = pts[pts.Count - 1].T;
                pts.Add(raw[i]);
                lastD = raw[i].D;
            }
            if (pts.Count < 10) return null;
            double rawEndT = pts[pts.Count - 1].T;
            double scale = (lapTime > 5 && rawEndT > 5) ? (lapTime / rawEndT) : 1.0;

            int metres = Math.Max(100, Math.Min(25000, (int)Math.Round(L)));
            int n = metres + 1;
            double step = L / metres;
            double[] tA = new double[n], spdA = new double[n], thrA = new double[n], brkA = new double[n], strA = new double[n], latA = new double[n], lonA = new double[n];
            int[] gearA = new int[n];
            int j = 0;
            for (int i = 0; i < n; i++)
            {
                double d = i >= metres ? L : i * step;
                while (j + 1 < pts.Count && pts[j + 1].D <= d) j++;
                if (j + 1 >= pts.Count || d <= pts[j].D)
                {
                    CsvPt a = pts[Math.Min(j, pts.Count - 1)];
                    tA[i] = a.T * scale; spdA[i] = a.Spd; thrA[i] = a.Thr; brkA[i] = a.Brk; strA[i] = a.Str; gearA[i] = (int)Math.Round(a.Gear); latA[i] = a.Lat; lonA[i] = a.Lon;
                }
                else
                {
                    CsvPt a = pts[j], b = pts[j + 1];
                    double span = b.D - a.D, f = span > 1e-9 ? (d - a.D) / span : 0;
                    tA[i] = (a.T + (b.T - a.T) * f) * scale;
                    spdA[i] = a.Spd + (b.Spd - a.Spd) * f;
                    thrA[i] = a.Thr + (b.Thr - a.Thr) * f;
                    brkA[i] = a.Brk + (b.Brk - a.Brk) * f;
                    strA[i] = a.Str + (b.Str - a.Str) * f;
                    gearA[i] = (int)Math.Round(a.Gear);
                    latA[i] = a.Lat + (b.Lat - a.Lat) * f;
                    lonA[i] = a.Lon + (b.Lon - a.Lon) * f;
                }
            }
            tA[0] = 0;
            if (lapTime > 5) tA[n - 1] = lapTime;
            for (int i = 1; i < n; i++) if (tA[i] < tA[i - 1]) tA[i] = tA[i - 1];

            StringBuilder sb = new StringBuilder(n * 44);
            sb.Append("{\"n\":").Append(n).Append(",\"metres\":").Append(metres).Append(",\"lengthM\":").Append(L.ToString("0.0", Inv))
              .Append(",\"step\":").Append(step.ToString("0.00000", Inv));
            AppendArr(sb, "t", tA, "0.000");
            AppendArr(sb, "Speed", spdA, "0.00");
            AppendArr(sb, "Throttle", thrA, "0.000");
            AppendArr(sb, "Brake", brkA, "0.000");
            AppendArr(sb, "SteeringWheelAngle", strA, "0.000");
            sb.Append(",\"Gear\":[");
            for (int i = 0; i < n; i++) { if (i > 0) sb.Append(','); sb.Append(gearA[i].ToString(Inv)); }
            sb.Append(']');
            if (cLat >= 0 && cLon >= 0)
            {
                AppendArr(sb, "Lat", latA, "0.000000");
                AppendArr(sb, "Lon", lonA, "0.000000");
            }
            sb.Append('}');
            return sb.ToString();
        }

        static void AppendArr(StringBuilder sb, string key, double[] a, string fmt)
        {
            sb.Append(",\"").Append(key).Append("\":[");
            for (int i = 0; i < a.Length; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append(a[i].ToString(fmt, Inv));
            }
            sb.Append(']');
        }

        // ---------------- HTTP & utilities ----------------
        static string HttpGet(string url, string tok, int timeoutMs)
        {
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "GET";
            req.Timeout = timeoutMs;
            req.ReadWriteTimeout = timeoutMs;
            req.Proxy = null;
            req.Headers[HttpRequestHeader.Authorization] = "Bearer " + tok;
            req.UserAgent = "PaddockRig/2.0 (reference telemetry)";
            using (HttpWebResponse r = (HttpWebResponse)req.GetResponse())
            using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8))
                return rd.ReadToEnd();
        }

        static void SaveAtomic(string path, string text)
        {
            string dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            string tmp = path + ".tmp";
            File.WriteAllText(tmp, text, new UTF8Encoding(false));
            if (File.Exists(path)) File.Delete(path);
            File.Move(tmp, path);
        }

        static object[] ExtractArray(object root)
        {
            if (root is object[]) return (object[])root;
            Dictionary<string, object> d = root as Dictionary<string, object>;
            if (d == null) return null;
            foreach (string k in new string[] { "items", "data", "laps", "cars", "tracks", "results" })
            {
                object o;
                if (d.TryGetValue(k, out o) && o is object[]) return (object[])o;
            }
            return null;
        }

        static string Str(Dictionary<string, object> d, string k)
        {
            object o; return d != null && d.TryGetValue(k, out o) && o != null ? Convert.ToString(o, Inv).Trim() : "";
        }

        static double Num(Dictionary<string, object> d, string k)
        {
            object o; if (d == null || !d.TryGetValue(k, out o) || o == null) return double.NaN;
            double v; return double.TryParse(Convert.ToString(o, Inv), NumberStyles.Float, Inv, out v) ? v : double.NaN;
        }

        static string Q(Dictionary<string, string> q, string k) { string v; return q != null && q.TryGetValue(k, out v) && v != null ? v : ""; }
        static double ParseD(string s, double fallback)
        {
            double v; return !string.IsNullOrEmpty(s) && double.TryParse(s.Trim().Trim('"'), NumberStyles.Float, Inv, out v) && !double.IsNaN(v) && !double.IsInfinity(v) ? v : fallback;
        }
        static string Slug(string s)
        {
            string r = Regex.Replace((s ?? "").ToLowerInvariant(), "[^a-z0-9]+", "_").Trim('_');
            return r.Length > 80 ? r.Substring(0, 80) : r;
        }
        static string Norm(string s)
        {
            return Regex.Replace((s ?? "").ToLowerInvariant(), "[^a-z0-9]+", " ").Trim();
        }
        static string[] SplitTokens(string norm)
        {
            return string.IsNullOrEmpty(norm) ? new string[0] : norm.Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
        }
    }
}
