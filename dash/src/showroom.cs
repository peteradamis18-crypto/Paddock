// Wave 8 Builder 3: Synchronized Live Telemetry Showroom Rehearsal ("Showroom Mode V2") (dash\src\showroom.cs):
// 3-Act synchronized motorsport showcase for Peter's simulator room:
//   Act 1 (0-12 s,  "ignition")  : GARAGE HERO & RIG STATUS — warm ignition HA lighting + HomePod cue + real car photo + career & hardware
//   Act 2 (12-28 s, "cinema")    : 1440P60 BROADCAST HIGHLIGHT REEL — dim cinema HA lighting + Peter's latest/best 1440p60 race MP4
//   Act 3 (28-44 s, "telemetry") : LIVE PIT-WALL TELEMETRY REHEARSAL — pit-wall race HA lighting + real .ibt telemetry playback + pit rejoin ghost
// Strict safety:
//   - Refuses to start if Program.IsDriving or RigState.Driving is true.
//   - Immediately auto-aborts on Tick() if Program.IsDriving becomes true (never touches driving lighting).
//   - Act 1 photography comes STRICTLY from real-world motorsport photos (paddock\gallery, paddock\gallery\daily, paddock\home\corvette-z06-gt3r-le-mans.jpg) — NEVER iRacing screenshots.
//   - C# 5 syntax ONLY (Windows' csc.exe).
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class Showroom
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();

        static readonly string[] ActIds = { "ignition", "cinema", "telemetry" };
        static readonly string[] ActNames = { "IGNITION", "CINEMA", "PIT WALL" };
        static readonly string[] ActTitles = {
            "GARAGE HERO & RIG STATUS",
            "1440P60 BROADCAST HIGHLIGHT REEL",
            "LIVE PIT-WALL TELEMETRY REHEARSAL"
        };
        static readonly int[] ActDurs = { 12, 16, 16 };
        static readonly string[] ActScenes = { "ignition", "dim", "race" };

        static string rootDir = "";
        static Timer ticker;

        static bool active;
        static int actIndex;
        static int loopCount;
        static DateTime actStartedUtc = DateTime.MinValue;
        static string currentLightsScene = "";
        static string restoreScene = "bright";

        // Cached showcase payload built once per rehearsal start (or refreshed when stale > 30 s)
        static string heroJson = "null";
        static string cinemaJson = "null";
        static string telemetryJson = "null";
        static DateTime payloadAtUtc = DateTime.MinValue;
        static readonly Dictionary<string, string> photoMap = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        sealed class RealPhoto
        {
            public string Key = "", Path = "", Title = "", Credit = "";
        }

        public static void Init(string root)
        {
            lock (gate)
            {
                rootDir = string.IsNullOrEmpty(root) ? Program.RootDir : root;
                if (ticker == null)
                {
                    ticker = new Timer(delegate (object o)
                    {
                        try { Tick(); }
                        catch (Exception ex) { Log.W("showroom: tick: " + ex.Message); }
                    }, null, 1000, 1000);
                }
            }
            Log.W("showroom: ready (3-act synchronized rehearsal)");
        }

        public static bool Handles(string cmd)
        {
            return string.Equals(cmd, "showroom", StringComparison.OrdinalIgnoreCase);
        }

        static bool IsDrivingNow()
        {
            try { return Program.IsDriving || RigState.Driving; }
            catch { return Program.IsDriving; }
        }

        public static bool Do(string cmd, string arg)
        {
            if (!Handles(cmd)) return false;
            string a = (arg ?? "").Trim().ToLowerInvariant();

            if (a == "stop" || a == "off" || a == "exit")
            {
                StopRehearsal(true, "command");
                return true;
            }

            if (IsDrivingNow())
            {
                bool wasActive;
                lock (gate) wasActive = active;
                if (wasActive) StopRehearsal(false, "driving");
                Log.W("showroom: refused '" + a + "' while driving");
                return false;
            }

            if (a.Length == 0 || a == "toggle")
            {
                bool isOn;
                lock (gate) isOn = active;
                if (isOn) { StopRehearsal(true, "toggle"); return true; }
                StartOrJump(0, true);
                return true;
            }
            if (a == "start" || a == "on") { StartOrJump(0, true); return true; }
            if (a == "act1" || a == "1" || a == "ignition") { StartOrJump(0, false); return true; }
            if (a == "act2" || a == "2" || a == "cinema") { StartOrJump(1, false); return true; }
            if (a == "act3" || a == "3" || a == "telemetry" || a == "pitwall") { StartOrJump(2, false); return true; }
            if (a == "next")
            {
                int nextIdx;
                lock (gate) nextIdx = active ? (actIndex + 1) % ActIds.Length : 0;
                StartOrJump(nextIdx, false);
                return true;
            }
            if (a == "prev")
            {
                int prevIdx;
                lock (gate) prevIdx = active ? (actIndex + ActIds.Length - 1) % ActIds.Length : ActIds.Length - 1;
                StartOrJump(prevIdx, false);
                return true;
            }
            return false;
        }

        static void StartOrJump(int targetIndex, bool triggerMusic)
        {
            if (targetIndex < 0 || targetIndex >= ActIds.Length) targetIndex = 0;
            bool wasActive;
            bool needRefresh;
            lock (gate)
            {
                wasActive = active;
                needRefresh = !wasActive || payloadAtUtc == DateTime.MinValue || (DateTime.UtcNow - payloadAtUtc).TotalSeconds > 30 || heroJson == "null";
            }

            // Populate real hero/cinema/telemetry payloads BEFORE flipping active=true so SSE never emits hero:null
            if (needRefresh) RefreshPayload();

            lock (gate)
            {
                if (!active)
                {
                    restoreScene = PickRestoreScene();
                    loopCount = 0;
                }
                active = true;
                actIndex = targetIndex;
                actStartedUtc = DateTime.UtcNow;
                currentLightsScene = ActScenes[actIndex];
            }

            FireActLighting(targetIndex, !wasActive && (triggerMusic || targetIndex == 0));
            NotifyChanged();
            Log.W("showroom: act " + (targetIndex + 1).ToString(Inv) + "/3 (" + ActIds[targetIndex] + ") started");
        }

        static void StopRehearsal(bool restoreLights, string why)
        {
            string sceneToRestore;
            bool wasActive;
            lock (gate)
            {
                wasActive = active;
                active = false;
                actIndex = 0;
                actStartedUtc = DateTime.MinValue;
                sceneToRestore = string.IsNullOrEmpty(restoreScene) ? "bright" : restoreScene;
                currentLightsScene = restoreLights ? sceneToRestore : "";
            }
            if (restoreLights && !IsDrivingNow())
            {
                try
                {
                    if (HomeAssistant.Configured) HomeAssistant.Do("room", sceneToRestore);
                }
                catch (Exception ex) { Log.W("showroom: restore lights failed: " + ex.Message); }
            }
            if (wasActive || restoreLights) NotifyChanged();
            Log.W("showroom: stopped (" + why + (restoreLights ? ", lights -> " + sceneToRestore : "") + ")");
        }

        public static void Tick()
        {
            bool isOn;
            int idx;
            DateTime started;
            lock (gate)
            {
                isOn = active;
                idx = actIndex;
                started = actStartedUtc;
            }
            if (!isOn) return;

            if (IsDrivingNow())
            {
                StopRehearsal(false, "auto-abort driving");
                return;
            }

            double elapsed = (DateTime.UtcNow - started).TotalSeconds;
            int dur = ActDurs[idx];
            if (elapsed >= dur)
            {
                int nextIdx = (idx + 1) % ActIds.Length;
                lock (gate)
                {
                    if (!active) return;
                    actIndex = nextIdx;
                    actStartedUtc = DateTime.UtcNow;
                    if (nextIdx == 0) loopCount++;
                    currentLightsScene = ActScenes[nextIdx];
                }
                FireActLighting(nextIdx, false);
                NotifyChanged();
                Log.W("showroom: advanced -> act " + (nextIdx + 1).ToString(Inv) + "/3 (" + ActIds[nextIdx] + ")");
            }
        }

        static string PickRestoreScene()
        {
            try
            {
                string j = HomeAssistant.Json();
                Match m = Regex.Match(j ?? "", "\"scene\"\\s*:\\s*\"([^\"]+)\"");
                if (m.Success)
                {
                    string sc = m.Groups[1].Value.Trim().ToLowerInvariant();
                    if (sc == "bright" || sc == "ignition" || sc == "dim") return sc;
                    if (sc.StartsWith("theme_", StringComparison.Ordinal)) return "ignition";
                }
            }
            catch { }
            return "bright";
        }

        static void FireActLighting(int idx, bool nudgeHomePod)
        {
            try
            {
                if (!HomeAssistant.Configured || IsDrivingNow()) return;
                string scene = ActScenes[idx];
                HomeAssistant.Do("room", scene);
                if (nudgeHomePod)
                {
                    int hr = DateTime.Now.Hour;
                    if (hr >= 7 && hr < 23)
                    {
                        ThreadPool.QueueUserWorkItem(delegate (object o)
                        {
                            try
                            {
                                Thread.Sleep(450);
                                bool stillOn;
                                lock (gate) stillOn = active;
                                if (stillOn && !IsDrivingNow()) HomeAssistant.Do("room", "music_play");
                            }
                            catch { }
                        });
                    }
                }
            }
            catch (Exception ex) { Log.W("showroom: HA cue failed: " + ex.Message); }
        }

        static void NotifyChanged()
        {
            try { StateBuilder.Changed("showroom"); }
            catch { }
        }

        // ---- HTTP helper for real-world car photography (GET /api/showroom/photo?f=<key>) ----
        public static bool TryServePhoto(string path, Dictionary<string, string> q, out int code, out string type, out byte[] body)
        {
            code = 200; type = "image/jpeg"; body = null;
            if (!string.Equals(path, "/api/showroom/photo", StringComparison.OrdinalIgnoreCase)) return false;
            string key = "";
            if (q != null) q.TryGetValue("f", out key);
            key = (key ?? "").Trim();
            if (key.Length == 0 || key.IndexOf("..", StringComparison.Ordinal) >= 0)
            {
                code = 404; type = "text/plain"; body = Encoding.ASCII.GetBytes("not found");
                return true;
            }
            string full = null;
            lock (gate)
            {
                if (photoMap.Count == 0) IndexRealPhotosLocked();
                photoMap.TryGetValue(key, out full);
            }
            if (string.IsNullOrEmpty(full) || !File.Exists(full))
            {
                code = 404; type = "text/plain"; body = Encoding.ASCII.GetBytes("photo not found");
                return true;
            }
            try
            {
                body = File.ReadAllBytes(full);
                type = full.EndsWith(".png", StringComparison.OrdinalIgnoreCase) ? "image/png" : "image/jpeg";
                return true;
            }
            catch
            {
                code = 500; type = "text/plain"; body = Encoding.ASCII.GetBytes("read failed");
                return true;
            }
        }

        // ---- StateJson() for /state and /api/showroom ----
        public static string Json() { return StateJson(); }

        public static string StateJson()
        {
            bool isOn;
            int idx, loops;
            DateTime started;
            string lights, restore, hJson, cJson, tJson;
            lock (gate)
            {
                isOn = active;
                idx = actIndex;
                loops = loopCount;
                started = actStartedUtc;
                lights = currentLightsScene;
                restore = restoreScene;
                hJson = heroJson;
                cJson = cinemaJson;
                tJson = telemetryJson;
            }

            if (!isOn)
            {
                return "{\"active\":false,\"act\":\"\",\"actName\":\"\",\"actTitle\":\"\",\"actIndex\":0,\"actSec\":0,\"actDur\":0,\"actStartMs\":0,\"totalActs\":3,\"loopCount\":0,\"lightsScene\":" + Json_.S(lights) + ",\"restoreScene\":" + Json_.S(restore) + ",\"hero\":null,\"cinema\":null,\"telemetry\":null}";
            }

            int dur = ActDurs[idx];
            double sec = started == DateTime.MinValue ? 0 : Math.Max(0, Math.Min(dur, (DateTime.UtcNow - started).TotalSeconds));
            long startMs = started == DateTime.MinValue ? 0 : (long)(started - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;

            StringBuilder sb = new StringBuilder(2048);
            sb.Append("{\"active\":true")
              .Append(",\"act\":").Append(Json_.S(ActIds[idx]))
              .Append(",\"actName\":").Append(Json_.S(ActNames[idx]))
              .Append(",\"actTitle\":").Append(Json_.S(ActTitles[idx]))
              .Append(",\"actIndex\":").Append(idx.ToString(Inv))
              .Append(",\"actSec\":").Append(sec.ToString("0.0", Inv))
              .Append(",\"actDur\":").Append(dur.ToString(Inv))
              .Append(",\"actStartMs\":").Append(startMs.ToString(Inv))
              .Append(",\"totalActs\":3")
              .Append(",\"loopCount\":").Append(loops.ToString(Inv))
              .Append(",\"lightsScene\":").Append(Json_.S(lights))
              .Append(",\"restoreScene\":").Append(Json_.S(restore))
              .Append(",\"hero\":").Append(hJson)
              .Append(",\"cinema\":").Append(cJson)
              .Append(",\"telemetry\":").Append(tJson)
              .Append('}');
            return sb.ToString();
        }

        // ---- Payload Refresh (Real Career, Real Car Photography, Real 1440p60 MP4, Real .ibt Telemetry) ----
        static void RefreshPayload()
        {
            string h = "null", c = "null", t = "null";
            try { h = BuildHeroJson(); } catch (Exception ex) { Log.W("showroom: hero: " + ex.Message); }
            try { c = BuildCinemaJson(); } catch (Exception ex) { Log.W("showroom: cinema: " + ex.Message); }
            try { t = BuildTelemetryJson(); } catch (Exception ex) { Log.W("showroom: telemetry: " + ex.Message); }
            lock (gate)
            {
                heroJson = h;
                cinemaJson = c;
                telemetryJson = t;
                payloadAtUtc = DateTime.UtcNow;
            }
        }

        static Dictionary<string, object> ParseObj(string json)
        {
            if (string.IsNullOrEmpty(json)) return null;
            try
            {
                JavaScriptSerializer js = new JavaScriptSerializer();
                js.MaxJsonLength = int.MaxValue;
                return js.DeserializeObject(json) as Dictionary<string, object>;
            }
            catch { return null; }
        }

        static object G(Dictionary<string, object> d, string k)
        {
            object o;
            return d != null && d.TryGetValue(k, out o) ? o : null;
        }
        static Dictionary<string, object> O(object o) { return o as Dictionary<string, object>; }
        static object[] A(object o) { return o as object[] ?? new object[0]; }
        static string S(object o) { return o == null ? "" : Convert.ToString(o, Inv); }
        static double D(object o)
        {
            double v;
            return o != null && double.TryParse(Convert.ToString(o, Inv), NumberStyles.Float, Inv, out v) ? v : double.NaN;
        }
        static int I(object o)
        {
            double v = D(o);
            return double.IsNaN(v) ? 0 : (int)Math.Round(v);
        }

        static string FmtLap(double sec)
        {
            if (double.IsNaN(sec) || double.IsInfinity(sec) || sec <= 0) return "";
            int mins = (int)(sec / 60.0);
            double rem = sec - mins * 60.0;
            return mins > 0
                ? mins.ToString(Inv) + ":" + rem.ToString("00.000", Inv)
                : rem.ToString("0.000", Inv);
        }

        // ---- Real-world motorsport photo pool (STRICTLY real photography; NEVER paddock\gallery\mine or sim screenshots) ----
        static List<RealPhoto> IndexRealPhotosLocked()
        {
            photoMap.Clear();
            List<RealPhoto> list = new List<RealPhoto>();
            string root = string.IsNullOrEmpty(rootDir) ? Program.RootDir : rootDir;
            if (string.IsNullOrEmpty(root)) return list;

            Dictionary<string, string[]> credits = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);
            LoadCreditsInto(credits, Path.Combine(root, @"paddock\gallery\credits.json"));
            LoadCreditsInto(credits, Path.Combine(root, @"paddock\gallery\credits-r2.json"));
            LoadCreditsInto(credits, Path.Combine(root, @"paddock\gallery\daily\credits-daily.json"));

            Action<string, string> scanDir = delegate (string dir, string prefix)
            {
                if (!Directory.Exists(dir)) return;
                string[] files;
                try { files = Directory.GetFiles(dir); } catch { return; }
                Array.Sort(files, StringComparer.OrdinalIgnoreCase);
                foreach (string f in files)
                {
                    string ext = Path.GetExtension(f).ToLowerInvariant();
                    if (ext != ".jpg" && ext != ".jpeg" && ext != ".png") continue;
                    string fn = Path.GetFileName(f);
                    // Exclude any auto-extracted or screenshot filenames
                    if (fn.StartsWith("auto-", StringComparison.OrdinalIgnoreCase) || fn.IndexOf("screenshot", StringComparison.OrdinalIgnoreCase) >= 0) continue;
                    string key = prefix + fn;
                    RealPhoto rp = new RealPhoto();
                    rp.Key = key;
                    rp.Path = f;
                    string[] cr;
                    if (credits.TryGetValue(fn, out cr))
                    {
                        rp.Title = cr[0];
                        rp.Credit = cr[1];
                    }
                    else
                    {
                        rp.Title = CleanPhotoTitle(Path.GetFileNameWithoutExtension(fn));
                        rp.Credit = "Real-World Motorsport Archive";
                    }
                    photoMap[key] = f;
                    list.Add(rp);
                }
            };

            scanDir(Path.Combine(root, @"paddock\gallery"), "g-");
            scanDir(Path.Combine(root, @"paddock\gallery\daily"), "d-");

            // Also include real Le Mans Corvette photo in paddock\home if present
            string corvette = Path.Combine(root, @"paddock\home\corvette-z06-gt3r-le-mans.jpg");
            if (File.Exists(corvette))
            {
                RealPhoto rp = new RealPhoto();
                rp.Key = "h-corvette-z06-gt3r-le-mans.jpg";
                rp.Path = corvette;
                rp.Title = "Corvette Z06 GT3.R · 24 Hours of Le Mans";
                rp.Credit = "Mickael Le rouzic · CC BY 4.0";
                photoMap[rp.Key] = corvette;
                list.Add(rp);
            }
            return list;
        }

        static void LoadCreditsInto(Dictionary<string, string[]> dst, string file)
        {
            if (!File.Exists(file)) return;
            try
            {
                string raw = File.ReadAllText(file, Encoding.UTF8);
                JavaScriptSerializer js = new JavaScriptSerializer();
                js.MaxJsonLength = int.MaxValue;
                object parsed = js.DeserializeObject(raw);
                object[] items = parsed as object[];
                if (items == null)
                {
                    Dictionary<string, object> obj = parsed as Dictionary<string, object>;
                    if (obj != null) items = A(G(obj, "items"));
                }
                if (items == null) return;
                foreach (object it in items)
                {
                    Dictionary<string, object> d = O(it);
                    if (d == null) continue;
                    string fn = S(G(d, "file"));
                    if (fn.Length == 0) continue;
                    string title = S(G(d, "title"));
                    string author = S(G(d, "author"));
                    string lic = S(G(d, "licence"));
                    if (lic.Length == 0) lic = S(G(d, "license"));
                    string credit = author.Length > 0 ? (lic.Length > 0 ? author + " \u00B7 " + lic : author) : "";
                    dst[Path.GetFileName(fn)] = new string[] { title, credit };
                }
            }
            catch { }
        }

        static string CleanPhotoTitle(string raw)
        {
            string s = Regex.Replace(raw ?? "", @"^(r2-\d+-|\d+-|wm-)", "", RegexOptions.IgnoreCase);
            s = Regex.Replace(s, "[-_]+", " ").Trim();
            if (s.Length == 0) return "Factory Motorsport";
            return CultureInfo.InvariantCulture.TextInfo.ToTitleCase(s.ToLowerInvariant());
        }

        static List<RealPhoto> PickHeroPhotos(string carName, string trackName)
        {
            List<RealPhoto> all;
            lock (gate) all = IndexRealPhotosLocked();
            if (all.Count == 0) return all;

            string needle = ((carName ?? "") + " " + (trackName ?? "")).ToLowerInvariant();
            List<string> terms = new List<string>();
            if (needle.Contains("corvette") || needle.Contains("z06")) { terms.Add("corvette"); terms.Add("c8r"); terms.Add("z06"); }
            if (needle.Contains("porsche") || needle.Contains("911") || needle.Contains("992") || needle.Contains("963")) { terms.Add("porsche"); terms.Add("911"); }
            if (needle.Contains("ferrari") || needle.Contains("296") || needle.Contains("488") || needle.Contains("499")) { terms.Add("ferrari"); terms.Add("499p"); terms.Add("488"); }
            if (needle.Contains("mercedes") || needle.Contains("amg")) { terms.Add("mercedes"); terms.Add("amg"); terms.Add("gt3"); }
            if (needle.Contains("bmw") || needle.Contains("m4")) { terms.Add("bmw"); }
            if (needle.Contains("audi") || needle.Contains("r8")) { terms.Add("audi"); terms.Add("r8"); }
            if (needle.Contains("lamborghini") || needle.Contains("huracan")) { terms.Add("huracan"); terms.Add("lamborghini"); }
            if (needle.Contains("cadillac")) { terms.Add("cadillac"); }
            if (needle.Contains("spa")) { terms.Add("spa"); }
            if (needle.Contains("atlanta")) { terms.Add("atlanta"); terms.Add("petit"); }
            if (needle.Contains("le mans") || needle.Contains("sarthe")) { terms.Add("le-mans"); terms.Add("le mans"); }
            if (needle.Contains("sebring")) { terms.Add("sebring"); }
            if (needle.Contains("daytona")) { terms.Add("daytona"); }

            List<KeyValuePair<int, RealPhoto>> scored = new List<KeyValuePair<int, RealPhoto>>();
            for (int i = 0; i < all.Count; i++)
            {
                RealPhoto rp = all[i];
                string hay = (rp.Key + " " + rp.Title).ToLowerInvariant();
                int sc = 0;
                for (int t = 0; t < terms.Count; t++) if (hay.Contains(terms[t])) sc += 10;
                if (hay.Contains("sunset") || hay.Contains("twilight") || hay.Contains("headlights")) sc += 3;
                if (hay.Contains("corvette") || hay.Contains("ferrari") || hay.Contains("porsche")) sc += 2;
                scored.Add(new KeyValuePair<int, RealPhoto>(sc, rp));
            }
            scored.Sort(delegate (KeyValuePair<int, RealPhoto> a, KeyValuePair<int, RealPhoto> b)
            {
                int cmp = b.Key.CompareTo(a.Key);
                return cmp != 0 ? cmp : string.Compare(a.Value.Key, b.Value.Key, StringComparison.OrdinalIgnoreCase);
            });

            List<RealPhoto> picked = new List<RealPhoto>();
            for (int i = 0; i < scored.Count && picked.Count < 6; i++) picked.Add(scored[i].Value);
            return picked;
        }

        // ---- Act 1: Hero, Career Stats & Real Connected Hardware ----
        static string BuildHeroJson()
        {
            Dictionary<string, object> career = ParseObj(Career.Json());
            Dictionary<string, object> home = ParseObj(Career.HomeJson());
            Dictionary<string, object> last = home != null ? O(G(home, "last")) : null;
            Dictionary<string, object> me = home != null ? O(G(home, "me")) : null;

            string driver = S(G(home, "name"));
            if (driver.Length == 0) driver = S(G(career, "name"));
            if (driver.Length == 0) driver = "Peter Adamis";

            string car = S(G(last, "car"));
            if (car.Length == 0) car = S(G(career, "lastCar"));
            if (car.Length == 0) car = S(G(career, "topCar"));
            if (car.Length == 0) car = "Corvette Z06 GT3.R";

            string track = S(G(last, "track"));
            if (track.Length == 0) track = S(G(career, "lastTrack"));
            if (track.Length == 0) track = S(G(career, "topTrack"));

            string carNum = S(G(home, "num"));
            if (carNum.Length == 0 && me != null) carNum = S(G(me, "num"));

            int sessions = I(G(career, "sessions"));
            int laps = I(G(career, "laps"));
            int races = I(G(career, "races"));
            double hours = D(G(career, "hours")); if (double.IsNaN(hours)) hours = 0;
            int ir = I(G(career, "ir"));
            string lic = S(G(career, "lic"));
            int pbCount = I(G(home, "pbCount"));

            double bestLap = 0;
            string bestTrack = "", bestCar = "";
            object[] pbs = home != null ? A(G(home, "pbs")) : new object[0];
            if (pbs.Length > 0)
            {
                Dictionary<string, object> pb0 = O(pbs[0]);
                if (pb0 != null)
                {
                    double bt = D(G(pb0, "best"));
                    if (!double.IsNaN(bt) && bt > 0) bestLap = bt;
                    bestTrack = S(G(pb0, "track"));
                    bestCar = S(G(pb0, "car"));
                }
            }

            // Real wins & podiums from recorded race library (all races: official + AI/hosted)
            int wins = 0, podiums = 0;
            try
            {
                List<RaceInfo> allRaces = SessionIndex.All(false);
                foreach (RaceInfo r in allRaces)
                {
                    if (!r.IsRace || r.Finish <= 0) continue;
                    if (r.Finish == 1) wins++;
                    if (r.Finish <= 3) podiums++;
                }
            }
            catch { }

            // Real-world photography ONLY
            List<RealPhoto> photos = PickHeroPhotos(car, track);
            string photoUrl = photos.Count > 0 ? "/api/showroom/photo?f=" + Uri.EscapeDataString(photos[0].Key) : "";
            string photoTitle = photos.Count > 0 ? photos[0].Title : "";
            string photoCredit = photos.Count > 0 ? photos[0].Credit : "";

            // Real hardware readiness from Watch.Json
            bool wheelOk = false, hapticsOk = false, flagsOk = false, deckOk = false, overlaysOk = false;
            try
            {
                Dictionary<string, object> h = ParseObj(Watch.Json(Sdk.Latest.Connected));
                foreach (object ao in A(G(h, "apps")))
                {
                    Dictionary<string, object> app = O(ao);
                    if (app == null) continue;
                    string id = S(G(app, "id")).ToLowerInvariant();
                    bool ok = string.Equals(S(G(app, "state")), "ok", StringComparison.OrdinalIgnoreCase);
                    if (id == "wheel") wheelOk = ok;
                    else if (id == "sensit") hapticsOk = ok;
                    else if (id == "simhub") flagsOk = ok;
                    else if (id == "deck") deckOk = ok;
                    else if (id == "overlays") overlaysOk = ok;
                }
            }
            catch { }

            bool haOk = HomeAssistant.Configured;
            string theme = string.IsNullOrEmpty(RigPage.Theme) ? "atelier" : RigPage.Theme;

            StringBuilder sb = new StringBuilder(1024);
            sb.Append("{\"driver\":").Append(Json_.S(driver))
              .Append(",\"rigName\":\"RIG 01\"")
              .Append(",\"car\":").Append(Json_.S(car))
              .Append(",\"carNum\":").Append(Json_.S(carNum))
              .Append(",\"track\":").Append(Json_.S(track))
              .Append(",\"theme\":").Append(Json_.S(theme))
              .Append(",\"photoUrl\":").Append(Json_.S(photoUrl))
              .Append(",\"photoTitle\":").Append(Json_.S(photoTitle))
              .Append(",\"photoCredit\":").Append(Json_.S(photoCredit))
              .Append(",\"photos\":[");
            for (int i = 0; i < photos.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append("{\"url\":").Append(Json_.S("/api/showroom/photo?f=" + Uri.EscapeDataString(photos[i].Key)))
                  .Append(",\"title\":").Append(Json_.S(photos[i].Title))
                  .Append(",\"credit\":").Append(Json_.S(photos[i].Credit)).Append('}');
            }
            sb.Append("],\"stats\":{")
              .Append("\"sessions\":").Append(sessions.ToString(Inv))
              .Append(",\"laps\":").Append(laps.ToString(Inv))
              .Append(",\"races\":").Append(races.ToString(Inv))
              .Append(",\"hours\":").Append(hours.ToString("0.0", Inv))
              .Append(",\"ir\":").Append(ir.ToString(Inv))
              .Append(",\"lic\":").Append(Json_.S(lic))
              .Append(",\"pbCount\":").Append(pbCount.ToString(Inv))
              .Append(",\"wins\":").Append(wins.ToString(Inv))
              .Append(",\"podiums\":").Append(podiums.ToString(Inv))
              .Append(",\"bestLap\":").Append(bestLap > 0 ? bestLap.ToString("0.000", Inv) : "null")
              .Append(",\"bestLapFmt\":").Append(Json_.S(FmtLap(bestLap)))
              .Append(",\"bestTrack\":").Append(Json_.S(bestTrack))
              .Append(",\"bestCar\":").Append(Json_.S(bestCar))
              .Append("},\"hardware\":[")
              .Append("{\"name\":\"Simucube 25 Nm\",\"role\":\"DIRECT DRIVE\",\"ok\":").Append(wheelOk ? "true" : "false").Append('}')
              .Append(",{\"name\":\"ActivePedals\",\"role\":\"FORCE FEEDBACK\",\"ok\":").Append(wheelOk ? "true" : "false").Append('}')
              .Append(",{\"name\":\"SensitHaptics\",\"role\":\"MTC-P EXTREME\",\"ok\":").Append(hapticsOk ? "true" : "false").Append('}')
              .Append(",{\"name\":\"SSG DV-8\",\"role\":\"FLAG MATRIX\",\"ok\":").Append(flagsOk ? "true" : "false").Append('}')
              .Append(",{\"name\":\"Stream Deck XL\",\"role\":\"SWITCHGEAR\",\"ok\":").Append(deckOk ? "true" : "false").Append('}')
              .Append(",{\"name\":\"Home Assistant\",\"role\":\"3-ZONE LIGHTS\",\"ok\":").Append(haOk ? "true" : "false").Append('}')
              .Append("],\"overlaysOk\":").Append(overlaysOk ? "true" : "false").Append('}');
            return sb.ToString();
        }

        // ---- Act 2: Latest / Best Recorded 1440p60 Race MP4 ----
        static string BuildCinemaJson()
        {
            RaceInfo bestRace = null, latestAny = null;
            try
            {
                List<RaceInfo> all = SessionIndex.All(false);
                foreach (RaceInfo r in all)
                {
                    if (string.IsNullOrEmpty(r.File) || !File.Exists(r.File)) continue;
                    if (latestAny == null && r.Sec >= 20) latestAny = r;
                    if (r.IsRace && r.Sec >= 30)
                    {
                        if (bestRace == null) bestRace = r;
                        else if (r.Finish > 0 && r.Finish <= 3 && (bestRace.Finish <= 0 || bestRace.Finish > 3)) bestRace = r;
                    }
                }
            }
            catch { }

            RaceInfo pick = bestRace ?? latestAny;
            if (pick == null)
            {
                List<RealPhoto> photos = PickHeroPhotos("", "");
                string fb = photos.Count > 0 ? "/api/showroom/photo?f=" + Uri.EscapeDataString(photos[0].Key) : "";
                return "{\"available\":false,\"clipId\":\"\",\"videoUrl\":\"\",\"startSec\":0,\"durationSec\":0,\"track\":\"\",\"car\":\"\",\"bestLap\":null,\"bestLapFmt\":\"\",\"finish\":0,\"field\":0,\"laps\":0,\"type\":\"\",\"isRace\":false,\"photoFallbackUrl\":" + Json_.S(fb) + "}";
            }

            // Pick exciting broadcast start offset: best lap marker, lead marker, or 30 s into recording
            double startSec = 30.0;
            bool pickedOffset = false;
            if (pick.Markers != null && pick.Markers.Count > 0)
            {
                foreach (RaceMarker m in pick.Markers)
                {
                    if (m.Kind == "best" && m.Sec > 5 && m.Sec < Math.Max(10, pick.Sec - 18)) { startSec = m.Sec; pickedOffset = true; break; }
                }
                if (!pickedOffset)
                {
                    foreach (RaceMarker m in pick.Markers)
                    {
                        if (m.Kind == "lead" && m.Sec > 5 && m.Sec < Math.Max(10, pick.Sec - 18)) { startSec = m.Sec; pickedOffset = true; break; }
                    }
                }
                if (!pickedOffset)
                {
                    foreach (RaceMarker m in pick.Markers)
                    {
                        if (m.Kind == "start" && m.Sec >= 0 && m.Sec + 12 < Math.Max(20, pick.Sec - 16)) { startSec = m.Sec + 12; pickedOffset = true; break; }
                    }
                }
            }
            if (!pickedOffset)
            {
                if (pick.Sec > 50) startSec = 30.0;
                else startSec = Math.Max(0, Math.Round(pick.Sec * 0.25, 1));
            }

            List<RealPhoto> fbPhotos = PickHeroPhotos(pick.Car, pick.Track);
            string fallbackUrl = fbPhotos.Count > 0 ? "/api/showroom/photo?f=" + Uri.EscapeDataString(fbPhotos[0].Key) : "";

            double bestLap = pick.Best;
            if (bestLap <= 0)
            {
                try
                {
                    Dictionary<string, object> home = ParseObj(Career.HomeJson());
                    foreach (object po in A(G(home, "pbs")))
                    {
                        Dictionary<string, object> pb = O(po);
                        if (pb == null) continue;
                        if (string.Equals(S(G(pb, "track")), pick.Track, StringComparison.OrdinalIgnoreCase) &&
                            string.Equals(S(G(pb, "car")), pick.Car, StringComparison.OrdinalIgnoreCase))
                        {
                            double bt = D(G(pb, "best"));
                            if (!double.IsNaN(bt) && bt > 0) { bestLap = bt; break; }
                        }
                    }
                }
                catch { }
            }

            StringBuilder sb = new StringBuilder(512);
            sb.Append("{\"available\":true")
              .Append(",\"clipId\":").Append(Json_.S(pick.Id))
              .Append(",\"videoUrl\":").Append(Json_.S("/api/rec/session-video?id=" + Uri.EscapeDataString(pick.Id)))
              .Append(",\"startSec\":").Append(startSec.ToString("0.0", Inv))
              .Append(",\"durationSec\":").Append(pick.Sec.ToString("0.0", Inv))
              .Append(",\"track\":").Append(Json_.S(pick.Track))
              .Append(",\"config\":").Append(Json_.S(pick.Config))
              .Append(",\"car\":").Append(Json_.S(pick.Car))
              .Append(",\"bestLap\":").Append(bestLap > 0 ? bestLap.ToString("0.000", Inv) : "null")
              .Append(",\"bestLapFmt\":").Append(Json_.S(FmtLap(bestLap)))
              .Append(",\"bestLapNum\":").Append(pick.BestLap.ToString(Inv))
              .Append(",\"finish\":").Append(pick.Finish.ToString(Inv))
              .Append(",\"startPos\":").Append(pick.Start.ToString(Inv))
              .Append(",\"field\":").Append(pick.Field.ToString(Inv))
              .Append(",\"laps\":").Append(pick.Laps.ToString(Inv))
              .Append(",\"type\":").Append(Json_.S(pick.Type))
              .Append(",\"isRace\":").Append(pick.IsRace ? "true" : "false")
              .Append(",\"photoFallbackUrl\":").Append(Json_.S(fallbackUrl))
              .Append('}');
            return sb.ToString();
        }

        // ---- Act 3: Real Historical .ibt Telemetry Session + Pit-Rejoin Ghost Metadata ----
        static string BuildTelemetryJson()
        {
            Dictionary<string, object> rv = PickReadyReview();
            if (rv == null)
            {
                return "{\"available\":false,\"reviewId\":\"\",\"track\":\"\",\"config\":\"\",\"trackKey\":\"\",\"trackId\":\"\",\"car\":\"\",\"units\":" + Json_.S(DisplayUnits.Current) + ",\"bestLap\":0,\"bestLapTime\":null,\"bestLapFmt\":\"\",\"trackLenM\":0,\"pitLossSec\":34.0,\"pitLossMeasured\":false,\"tracesUrl\":\"\",\"reviewUrl\":\"\"}";
            }

            Dictionary<string, object> sess = O(G(rv, "session"));
            Dictionary<string, object> map = O(G(rv, "map"));
            Dictionary<string, object> gps = map != null ? O(G(map, "gps")) : null;
            Dictionary<string, object> best = sess != null ? O(G(sess, "best")) : null;
            Dictionary<string, object> refO = sess != null ? O(G(sess, "ref")) : null;

            string reviewId = S(G(sess, "id"));
            string track = S(G(sess, "track"));
            string config = S(G(sess, "config"));
            string car = S(G(sess, "car"));
            string trackId = S(G(sess, "trackId"));
            string trackKey = S(G(map, "key"));
            string units = S(G(rv, "units"));
            if (units.Length == 0) units = DisplayUnits.Current;

            int bestLap = best != null ? I(G(best, "lap")) : 0;
            double bestLapTime = best != null ? D(G(best, "time")) : double.NaN;
            if (bestLap <= 0)
            {
                // Fallback to fastest timed lap in rv["laps"]
                foreach (object lo in A(G(rv, "laps")))
                {
                    Dictionary<string, object> l = O(lo);
                    if (l == null) continue;
                    int ln = I(G(l, "n"));
                    double lt = D(G(l, "time"));
                    if (ln > 0 && !double.IsNaN(lt) && lt > 5 && (double.IsNaN(bestLapTime) || lt < bestLapTime))
                    {
                        bestLap = ln;
                        bestLapTime = lt;
                    }
                }
            }
            if (bestLap <= 0 && refO != null)
            {
                string rf = S(G(refO, "file"));
                int rl = I(G(refO, "lap"));
                double rt = D(G(refO, "time"));
                if (rf.Length > 0 && rl > 0)
                {
                    reviewId = rf;
                    bestLap = rl;
                    bestLapTime = rt;
                }
            }

            double trackLenM = gps != null ? D(G(gps, "lengthM")) : double.NaN;
            if (double.IsNaN(trackLenM) || trackLenM <= 0) trackLenM = 4000.0;

            double? measuredPit = null;
            try
            {
                if (track.Length > 0) measuredPit = PitLoss.For(track, config.Length > 0 ? config : null);
                if (!measuredPit.HasValue && track.Length > 0) measuredPit = PitLoss.For(track);
            }
            catch { }
            double pitLossSec = measuredPit.HasValue && measuredPit.Value > 5 ? measuredPit.Value : 34.0;

            string tracesUrl = reviewId.Length > 0 && bestLap > 0
                ? "/api/review/traces?id=" + Uri.EscapeDataString(reviewId) + "&lap=" + bestLap.ToString(Inv)
                : "";
            string reviewUrl = reviewId.Length > 0
                ? "/api/review?id=" + Uri.EscapeDataString(reviewId)
                : "/api/review?id=last";

            StringBuilder sb = new StringBuilder(640);
            sb.Append("{\"available\":").Append(reviewId.Length > 0 && bestLap > 0 ? "true" : "false")
              .Append(",\"reviewId\":").Append(Json_.S(reviewId))
              .Append(",\"track\":").Append(Json_.S(track))
              .Append(",\"config\":").Append(Json_.S(config))
              .Append(",\"trackKey\":").Append(Json_.S(trackKey))
              .Append(",\"trackId\":").Append(Json_.S(trackId))
              .Append(",\"car\":").Append(Json_.S(car))
              .Append(",\"units\":").Append(Json_.S(units))
              .Append(",\"bestLap\":").Append(bestLap.ToString(Inv))
              .Append(",\"bestLapTime\":").Append(!double.IsNaN(bestLapTime) && bestLapTime > 0 ? bestLapTime.ToString("0.000", Inv) : "null")
              .Append(",\"bestLapFmt\":").Append(Json_.S(FmtLap(bestLapTime)))
              .Append(",\"trackLenM\":").Append(trackLenM.ToString("0.0", Inv))
              .Append(",\"pitLossSec\":").Append(pitLossSec.ToString("0.0", Inv))
              .Append(",\"pitLossMeasured\":").Append(measuredPit.HasValue ? "true" : "false")
              .Append(",\"tracesUrl\":").Append(Json_.S(tracesUrl))
              .Append(",\"reviewUrl\":").Append(Json_.S(reviewUrl))
              .Append('}');
            return sb.ToString();
        }

        static Dictionary<string, object> PickReadyReview()
        {
            // First try Review.Last cached JSON if it has a clean best lap
            try
            {
                bool pending;
                string lastFile = Review.Last(out pending);
                if (!string.IsNullOrEmpty(lastFile))
                {
                    string cached = Review.Cached(lastFile);
                    Dictionary<string, object> parsed = ParseObj(cached);
                    if (HasUsableBestLap(parsed)) return parsed;
                }
            }
            catch { }

            // Otherwise scan Review.Dir newest-first for the newest ready review JSON with a real best lap
            try
            {
                string dir = Review.Dir;
                if (string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return null;
                string[] files = Directory.GetFiles(dir, "*.json");
                Array.Sort(files, delegate (string a, string b)
                {
                    return File.GetLastWriteTimeUtc(b).CompareTo(File.GetLastWriteTimeUtc(a));
                });

                Dictionary<string, object> fallback = null;
                int checkedN = 0;
                foreach (string f in files)
                {
                    if (f.EndsWith(".corners.json", StringComparison.OrdinalIgnoreCase)) continue;
                    if (++checkedN > 25) break;
                    try
                    {
                        string text = File.ReadAllText(f, Encoding.UTF8);
                        if (!text.StartsWith("{\"state\":\"ready\"", StringComparison.Ordinal)) continue;
                        Dictionary<string, object> d = ParseObj(text);
                        if (d == null) continue;
                        if (fallback == null) fallback = d;
                        if (HasUsableBestLap(d)) return d;
                    }
                    catch { }
                }
                return fallback;
            }
            catch { return null; }
        }

        static bool HasUsableBestLap(Dictionary<string, object> rv)
        {
            if (rv == null || !string.Equals(S(G(rv, "state")), "ready", StringComparison.Ordinal)) return false;
            Dictionary<string, object> sess = O(G(rv, "session"));
            if (sess == null) return false;
            Dictionary<string, object> best = O(G(sess, "best"));
            if (best == null) return false;
            int lap = I(G(best, "lap"));
            double time = D(G(best, "time"));
            return lap > 0 && !double.IsNaN(time) && time > 5;
        }
    }
}
