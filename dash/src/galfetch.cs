// Daily Motorsport Photography Fetcher (dash\src\galfetch.cs):
// Keeps Peter's 32" 1440p side gallery fresh automatically with ONLY real-world motorsport photography (never iRacing screenshots):
//   Wikimedia Commons Featured/Quality real race car photography (zero auth, CC0 / CC BY / CC BY-SA, >= 2560x1440 landscape)
//   saved to paddock\gallery\daily\ with credits-daily.json (throttled ~500 KB/s, paginated via wiki-cursors.json, rolling pool of 90 files).
//   GET /api/galfetch               -> status JSON
//   GET /api/do?c=galfetch&a=run    -> manual refresh (idle only)
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class GalFetch
    {
        static readonly object gate = new object();
        static string galDir = "", dailyDir = "", mineDir = "";
        static Thread timerThread;
        static volatile bool running;
        static DateTime lastFetchUtc = DateTime.MinValue;
        static int dailyCount, mineAutoCount, lastAdded;
        static string lastStatus = "idle", lastError = "";

        static readonly string[] WikiCategories = {
            "Category:Featured_pictures_of_automobile_racing",
            "Category:24_Hours_of_Le_Mans_race_cars",
            "Category:FIA_World_Endurance_Championship",
            "Category:GT_World_Challenge_Europe_Endurance_Cup",
            "Category:WeatherTech_SportsCar_Championship",
            "Category:24_Hours_of_Daytona",
            "Category:24_Hours_of_Spa",
            "Category:24_Hours_Nürburgring",
            "Category:Formula_One_race_cars",
            "Category:Porsche_Supercup"
        };

        static readonly string[] RejectWords = {
            "watermark", "shutterstock", "getty", "alamy", "logo", "poster", "flyer", "infographic",
            "screenshot", "diecast", "scale model", "toy", "plaque", "selfie", "press conference",
            "portrait", "headshot", "trophy", "diagram", "map", "chart", "stamp", "badge"
        };

        public static bool Handles(string c) { return string.Equals(c, "galfetch", StringComparison.OrdinalIgnoreCase); }

        public static void Init(string galleryDirectory)
        {
            if (string.IsNullOrEmpty(galleryDirectory)) return;
            galDir = galleryDirectory;
            dailyDir = Path.Combine(galDir, "daily");
            mineDir = Path.Combine(galDir, "mine");
            try { Directory.CreateDirectory(dailyDir); } catch { }
            try { Directory.CreateDirectory(mineDir); } catch { }
            RefreshCounts();
            ReadStamp();

            if (timerThread != null) return;
            timerThread = new Thread(Loop);
            timerThread.IsBackground = true;
            timerThread.Priority = ThreadPriority.BelowNormal;
            timerThread.Name = "GalFetch";
            timerThread.Start();
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            if (RigState.Busy || Sdk.Latest.Connected) return false;
            TriggerAsync("manual");
            return true;
        }

        static void Loop()
        {
            Thread.Sleep(90000); // wait 90 s after boot before first idle check
            while (true)
            {
                try
                {
                    if (!RigState.Busy && !Sdk.Latest.Connected && (DateTime.UtcNow - lastFetchUtc).TotalHours >= 20)
                    {
                        RunOnce("daily");
                    }
                }
                catch (Exception ex) { Log.W("galfetch: " + ex.Message); }
                Thread.Sleep(1800000); // check every 30 min
            }
        }

        static void TriggerAsync(string why)
        {
            Thread t = new Thread(delegate () { try { RunOnce(why); } catch (Exception ex) { Log.W("galfetch: " + ex.Message); } });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "GalFetchNow"; t.Start();
        }

        public static void RunOnce(string why)
        {
            lock (gate) { if (running) return; running = true; lastStatus = "running"; lastError = ""; }
            int added = 0;
            bool saturated = false;
            try
            {
                if (RigState.Busy || Sdk.Latest.Connected) { lock (gate) lastStatus = "skipped (busy)"; return; }
                // Real-world race car photography only (never extract iRacing sim screenshots into background gallery)
                if (!RigState.Busy && !Sdk.Latest.Connected) added += FetchWikimediaDaily(6, out saturated);
                PrunePool(dailyDir, "wm-*.jpg", 90, Path.Combine(dailyDir, "credits-daily.json"));
                RefreshCounts();
                if (added > 0 || (saturated && dailyCount >= 90))
                {
                    lastFetchUtc = DateTime.UtcNow;
                    WriteStamp();
                }
                string errSnap;
                lock (gate)
                {
                    lastAdded = added;
                    errSnap = lastError;
                    lastStatus = added > 0 ? "ok (+" + added + ")" : (errSnap.Length > 0 ? "error: " + errSnap : (saturated ? "ok (pool full)" : "ok (+0)"));
                }
                Log.W("galfetch: " + why + " complete (added " + added + ", daily=" + dailyCount + ", mineAuto=" + mineAutoCount + (errSnap.Length > 0 ? ", err=" + errSnap : "") + ")");
            }
            catch (Exception ex)
            {
                lock (gate) { lastError = ex.Message; lastStatus = "error: " + ex.Message; }
                Log.W("galfetch: " + why + " failed: " + ex.Message);
            }
            finally
            {
                lock (gate) running = false;
            }
        }

        // Extract sharp stills from Peter's own .highlights.mp4 reels in Videos\Paddock into paddock\gallery\mine\
        static int ExtractOwnHighlightStills(int maxNew)
        {
            int added = 0;
            try
            {
                string videosDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), "Paddock");
                string ffmpeg = Path.Combine(Program.RootDir, @"vault\bin\ffmpeg.exe");
                if (!Directory.Exists(videosDir) || !File.Exists(ffmpeg)) return 0;

                string[] reels = Directory.GetFiles(videosDir, "*.highlights.mp4");
                Array.Sort(reels, delegate (string a, string b) { return File.GetLastWriteTimeUtc(b).CompareTo(File.GetLastWriteTimeUtc(a)); });
                List<Dictionary<string, object>> credits = LoadCreditsFile(Path.Combine(mineDir, "credits-mine.json"));
                HashSet<string> known = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (Dictionary<string, object> c in credits) { object f; if (c.TryGetValue("file", out f) && f != null) known.Add(f.ToString()); }

                for (int i = 0; i < reels.Length && added < maxNew; i++)
                {
                    if (RigState.Busy || Sdk.Latest.Connected) break;
                    string mp4 = reels[i];
                    string baseName = Path.GetFileName(mp4).Replace(".highlights.mp4", "");
                    string outName = "auto-" + Regex.Replace(baseName, "[^A-Za-z0-9_-]", "-") + ".jpg";
                    string outPath = Path.Combine(mineDir, outName);
                    if (File.Exists(outPath)) continue;

                    string tmpPath = outPath + ".part.jpg";
                    // Note: do NOT pass -noautorotate; recorder.cs stores 180-deg rotation metadata that ffmpeg auto-applies cleanly
                    ProcessStartInfo psi = new ProcessStartInfo(ffmpeg, "-y -ss 8 -i \"" + mp4 + "\" -frames:v 1 -q:v 2 \"" + tmpPath + "\"");
                    psi.CreateNoWindow = true; psi.UseShellExecute = false;
                    using (Process p = Process.Start(psi))
                    {
                        try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
                        p.WaitForExit(15000);
                        if (!p.HasExited) { try { p.Kill(); } catch { } }
                    }
                    if (File.Exists(tmpPath) && new FileInfo(tmpPath).Length > 80000 && PassesImageCheck(tmpPath, 1920, 1080))
                    {
                        if (File.Exists(outPath)) File.Delete(outPath);
                        File.Move(tmpPath, outPath);
                        if (!known.Contains(outName))
                        {
                            Dictionary<string, object> row = new Dictionary<string, object>();
                            row["file"] = outName;
                            row["title"] = "Peter On Track · " + baseName;
                            row["creditRequired"] = false;
                            credits.Add(row);
                            known.Add(outName);
                        }
                        added++;
                    }
                    else { try { if (File.Exists(tmpPath)) File.Delete(tmpPath); } catch { } }
                }
                if (added > 0) SaveCreditsFile(Path.Combine(mineDir, "credits-mine.json"), credits);
            }
            catch (Exception ex) { Log.W("galfetch stills: " + ex.Message); }
            return added;
        }

        // Daily zero-auth Wikimedia Commons Featured/Quality Motorsport photography
        static int FetchWikimediaDaily(int maxNew, out bool saturated)
        {
            int added = 0;
            saturated = false;
            int apiOk = 0, apiErr = 0;
            try
            {
                ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; // TLS 1.2
                List<Dictionary<string, object>> credits = LoadCreditsFile(Path.Combine(dailyDir, "credits-daily.json"));
                HashSet<string> known = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (Dictionary<string, object> c in credits) { object f; if (c.TryGetValue("file", out f) && f != null) known.Add(f.ToString()); }

                Dictionary<string, string> cursors = LoadCursors();
                bool cursorsChanged = false;
                int catIdx = DateTime.UtcNow.DayOfYear % WikiCategories.Length;
                for (int step = 0; step < WikiCategories.Length && added < maxNew; step++)
                {
                    if (RigState.Busy || Sdk.Latest.Connected) break;
                    string cat = WikiCategories[(catIdx + step) % WikiCategories.Length];
                    for (int pageTry = 0; pageTry < 3 && added < maxNew; pageTry++)
                    {
                        if (RigState.Busy || Sdk.Latest.Connected) break;
                        string curToken; cursors.TryGetValue(cat, out curToken);
                        string url = "https://commons.wikimedia.org/w/api.php?action=query&generator=categorymembers&gcmtitle="
                                   + Uri.EscapeDataString(cat)
                                   + "&gcmtype=file&gcmlimit=24&prop=imageinfo&iiprop=url|size|mime|extmetadata&iiurlwidth=2560&format=json";
                        if (!string.IsNullOrEmpty(curToken)) url += "&gcmcontinue=" + Uri.EscapeDataString(curToken);
                        string err;
                        string json = GetText(url, out err);
                        if (string.IsNullOrEmpty(json))
                        {
                            apiErr++;
                            if (!string.IsNullOrEmpty(err)) lock (gate) lastError = err;
                            break;
                        }
                        apiOk++;
                        Dictionary<string, object> root = new JavaScriptSerializer().DeserializeObject(json) as Dictionary<string, object>;
                        if (root == null) break;

                        string nextToken = "";
                        Dictionary<string, object> cont = root.ContainsKey("continue") ? root["continue"] as Dictionary<string, object> : null;
                        if (cont != null && cont.ContainsKey("gcmcontinue") && cont["gcmcontinue"] != null) nextToken = cont["gcmcontinue"].ToString();
                        cursors[cat] = nextToken; // empty token wraps cleanly to page 1 on future cycles
                        cursorsChanged = true;

                        if (!root.ContainsKey("query")) break;
                        Dictionary<string, object> q = root["query"] as Dictionary<string, object>;
                        Dictionary<string, object> pages = q != null && q.ContainsKey("pages") ? q["pages"] as Dictionary<string, object> : null;
                        if (pages == null) break;

                        foreach (KeyValuePair<string, object> kv in pages)
                        {
                            if (added >= maxNew || RigState.Busy || Sdk.Latest.Connected) break;
                            Dictionary<string, object> pg = kv.Value as Dictionary<string, object>;
                            if (pg == null || !pg.ContainsKey("imageinfo")) continue;
                            string pageTitle = pg.ContainsKey("title") ? pg["title"].ToString() : "";
                            if (ContainsReject(pageTitle)) continue;

                            object[] iiArr = pg["imageinfo"] as object[];
                            if (iiArr == null || iiArr.Length == 0) continue;
                            Dictionary<string, object> ii = iiArr[0] as Dictionary<string, object>;
                            if (ii == null) continue;

                            string mime = ii.ContainsKey("mime") ? ii["mime"].ToString().ToLowerInvariant() : "";
                            if (mime != "image/jpeg" && mime != "image/png") continue;
                            int ow = ToInt(ii, "width"), oh = ToInt(ii, "height");
                            if (ow < 2560 || oh < 1440) continue;
                            double aspect = (double)ow / Math.Max(1, oh);
                            if (aspect < 1.55 || aspect > 2.35) continue;

                            string dlUrl = ii.ContainsKey("thumburl") ? ii["thumburl"].ToString() : (ii.ContainsKey("url") ? ii["url"].ToString() : "");
                            if (string.IsNullOrEmpty(dlUrl)) continue;

                            string author = "", licence = "";
                            Dictionary<string, object> meta = ii.ContainsKey("extmetadata") ? ii["extmetadata"] as Dictionary<string, object> : null;
                            if (meta != null)
                            {
                                author = CleanMeta(meta, "Artist");
                                licence = CleanMeta(meta, "LicenseShortName");
                            }
                            if (licence.Length == 0 || !(licence.IndexOf("CC", StringComparison.OrdinalIgnoreCase) >= 0 || licence.IndexOf("Public", StringComparison.OrdinalIgnoreCase) >= 0))
                                continue;

                            string slug = Regex.Replace(pageTitle.Replace("File:", ""), "[^A-Za-z0-9]+", "-").Trim('-').ToLowerInvariant();
                            if (slug.Length > 48) slug = slug.Substring(0, 48);
                            string fileName = "wm-" + kv.Key + "-" + slug + ".jpg";
                            string outPath = Path.Combine(dailyDir, fileName);
                            if (File.Exists(outPath) || known.Contains(fileName)) continue;

                            string tmpPath = outPath + ".part";
                            if (DownloadThrottled(dlUrl, tmpPath) && PassesImageCheck(tmpPath, 2560, 1440))
                            {
                                if (File.Exists(outPath)) File.Delete(outPath);
                                File.Move(tmpPath, outPath);
                                Dictionary<string, object> row = new Dictionary<string, object>();
                                row["file"] = fileName;
                                row["title"] = CleanTitle(pageTitle);
                                row["author"] = author;
                                row["site"] = "Wikimedia Commons";
                                row["licence"] = licence;
                                row["creditRequired"] = licence.IndexOf("BY", StringComparison.OrdinalIgnoreCase) >= 0;
                                credits.Add(row);
                                known.Add(fileName);
                                added++;
                            }
                            else { try { if (File.Exists(tmpPath)) File.Delete(tmpPath); } catch { } }
                        }
                        if (string.IsNullOrEmpty(nextToken)) break;
                    }
                }
                if (cursorsChanged) SaveCursors(cursors);
                if (added > 0) SaveCreditsFile(Path.Combine(dailyDir, "credits-daily.json"), credits);
                if (apiErr == 0 && apiOk > 0) saturated = true;
            }
            catch (Exception ex) { lock (gate) lastError = ex.Message; Log.W("galfetch wiki: " + ex.Message); }
            return added;
        }

        static bool PassesImageCheck(string path, int minW, int minH)
        {
            try
            {
                FileInfo fi = new FileInfo(path);
                if (!fi.Exists || fi.Length < 100000) return false;
                using (Image im = Image.FromFile(path))
                {
                    if (im.Width < minW || im.Height < minH) return false;
                    double aspect = (double)im.Width / Math.Max(1, im.Height);
                    if (aspect < 1.50 || aspect > 2.40) return false;
                    using (Bitmap s = new Bitmap(32, 18))
                    using (Graphics g = Graphics.FromImage(s))
                    {
                        g.DrawImage(im, 0, 0, 32, 18);
                        double lum = 0; int n = 0;
                        for (int y = 0; y < 18; y++) for (int x = 0; x < 32; x++) { Color c = s.GetPixel(x, y); lum += (0.299 * c.R + 0.587 * c.G + 0.114 * c.B) / 255.0; n++; }
                        double avg = lum / Math.Max(1, n);
                        return avg >= 0.06 && avg <= 0.78;
                    }
                }
            }
            catch { return false; }
        }

        static bool ContainsReject(string s)
        {
            string lo = (s ?? "").ToLowerInvariant();
            for (int i = 0; i < RejectWords.Length; i++) if (lo.Contains(RejectWords[i])) return true;
            return false;
        }

        static string CleanTitle(string raw)
        {
            string t = (raw ?? "").Replace("File:", "");
            t = Regex.Replace(t, "\\.(jpg|jpeg|png)$", "", RegexOptions.IgnoreCase);
            t = t.Replace('_', ' ').Trim();
            return t.Length > 68 ? t.Substring(0, 68).Trim() : t;
        }

        static string CleanMeta(Dictionary<string, object> meta, string key)
        {
            if (!meta.ContainsKey(key)) return "";
            Dictionary<string, object> d = meta[key] as Dictionary<string, object>;
            if (d == null || !d.ContainsKey("value") || d["value"] == null) return "";
            string s = Regex.Replace(d["value"].ToString(), "<[^>]+>", " ");
            s = Regex.Replace(s, "\\s+", " ").Trim();
            return s.Length > 60 ? s.Substring(0, 60).Trim() : s;
        }

        static int ToInt(Dictionary<string, object> d, string k)
        {
            object v; if (!d.TryGetValue(k, out v) || v == null) return 0;
            try { return Convert.ToInt32(v, CultureInfo.InvariantCulture); } catch { return 0; }
        }

        static string GetText(string url, out string err)
        {
            err = "";
            try
            {
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "GET"; req.Timeout = 10000; req.ReadWriteTimeout = 10000; req.Proxy = null;
                req.UserAgent = "PaddockRig/1.0 (local cockpit gallery; non-commercial)";
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse())
                using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8)) return rd.ReadToEnd();
            }
            catch (Exception ex) { err = ex.Message; return ""; }
        }

        // Throttled ~500 KB/s download so it never steals bandwidth or stutters anything on the LAN
        static bool DownloadThrottled(string url, string destPath)
        {
            try
            {
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "GET"; req.Timeout = 15000; req.ReadWriteTimeout = 15000; req.Proxy = null;
                req.UserAgent = "PaddockRig/1.0 (local cockpit gallery; non-commercial)";
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse())
                using (Stream src = r.GetResponseStream())
                using (FileStream dst = File.Create(destPath))
                {
                    byte[] buf = new byte[32768];
                    int n;
                    while ((n = src.Read(buf, 0, buf.Length)) > 0)
                    {
                        if (RigState.Busy || Sdk.Latest.Connected) return false;
                        dst.Write(buf, 0, n);
                        Thread.Sleep((int)Math.Ceiling(n / 500.0));
                    }
                }
                return true;
            }
            catch { return false; }
        }

        static List<Dictionary<string, object>> LoadCreditsFile(string path)
        {
            List<Dictionary<string, object>> list = new List<Dictionary<string, object>>();
            try
            {
                if (!File.Exists(path)) return list;
                object o = new JavaScriptSerializer().DeserializeObject(File.ReadAllText(path, Encoding.UTF8));
                object[] arr = o as object[];
                if (arr != null) foreach (object it in arr) { Dictionary<string, object> d = it as Dictionary<string, object>; if (d != null) list.Add(d); }
            }
            catch { }
            return list;
        }

        static void SaveCreditsFile(string path, List<Dictionary<string, object>> list)
        {
            try
            {
                string tmp = path + ".tmp";
                File.WriteAllText(tmp, new JavaScriptSerializer().Serialize(list), new UTF8Encoding(false));
                if (File.Exists(path)) File.Replace(tmp, path, null); else File.Move(tmp, path);
            }
            catch { }
        }

        static Dictionary<string, string> LoadCursors()
        {
            Dictionary<string, string> d = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            try
            {
                string p = Path.Combine(dailyDir, "wiki-cursors.json");
                if (!File.Exists(p)) return d;
                Dictionary<string, object> o = new JavaScriptSerializer().DeserializeObject(File.ReadAllText(p, Encoding.UTF8)) as Dictionary<string, object>;
                if (o != null) foreach (KeyValuePair<string, object> kv in o) d[kv.Key] = kv.Value == null ? "" : kv.Value.ToString();
            }
            catch { }
            return d;
        }

        static void SaveCursors(Dictionary<string, string> d)
        {
            try
            {
                string p = Path.Combine(dailyDir, "wiki-cursors.json"), tmp = p + ".tmp";
                File.WriteAllText(tmp, new JavaScriptSerializer().Serialize(d), new UTF8Encoding(false));
                if (File.Exists(p)) File.Replace(tmp, p, null); else File.Move(tmp, p);
            }
            catch { }
        }

        static void PrunePool(string dir, string pattern, int keep, string creditsPath)
        {
            try
            {
                if (!Directory.Exists(dir)) return;
                string[] files = Directory.GetFiles(dir, pattern);
                if (files.Length <= keep) return;
                Array.Sort(files, delegate (string a, string b) { return File.GetLastWriteTimeUtc(b).CompareTo(File.GetLastWriteTimeUtc(a)); });
                HashSet<string> dropped = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                for (int i = keep; i < files.Length; i++)
                {
                    try { File.Delete(files[i]); dropped.Add(Path.GetFileName(files[i])); } catch { }
                }
                if (dropped.Count > 0 && !string.IsNullOrEmpty(creditsPath) && File.Exists(creditsPath))
                {
                    List<Dictionary<string, object>> credits = LoadCreditsFile(creditsPath);
                    int before = credits.Count;
                    credits.RemoveAll(delegate (Dictionary<string, object> row)
                    {
                        object fn; return row.TryGetValue("file", out fn) && fn != null && dropped.Contains(fn.ToString());
                    });
                    if (credits.Count != before) SaveCreditsFile(creditsPath, credits);
                }
            }
            catch { }
        }

        static void RefreshCounts()
        {
            try { dailyCount = Directory.Exists(dailyDir) ? Directory.GetFiles(dailyDir, "wm-*.jpg").Length : 0; } catch { dailyCount = 0; }
            try { mineAutoCount = Directory.Exists(mineDir) ? Directory.GetFiles(mineDir, "auto-*.jpg").Length : 0; } catch { mineAutoCount = 0; }
        }

        static void ReadStamp()
        {
            try
            {
                string p = Path.Combine(dailyDir, "last-fetch.txt");
                if (File.Exists(p))
                {
                    long ticks;
                    if (long.TryParse(File.ReadAllText(p).Trim(), out ticks)) lastFetchUtc = new DateTime(ticks, DateTimeKind.Utc);
                }
            }
            catch { }
        }

        static void WriteStamp()
        {
            try { File.WriteAllText(Path.Combine(dailyDir, "last-fetch.txt"), lastFetchUtc.Ticks.ToString(CultureInfo.InvariantCulture)); } catch { }
        }

        public static string Json()
        {
            string st, err; int dc, mc, la; bool run;
            lock (gate) { st = lastStatus; err = lastError; dc = dailyCount; mc = mineAutoCount; la = lastAdded; run = running; }
            return "{\"running\":" + (run ? "true" : "false")
                 + ",\"status\":" + Json_.S(st)
                 + ",\"error\":" + Json_.S(err)
                 + ",\"dailyPhotos\":" + dc.ToString(CultureInfo.InvariantCulture)
                 + ",\"mineStills\":" + mc.ToString(CultureInfo.InvariantCulture)
                 + ",\"lastAdded\":" + la.ToString(CultureInfo.InvariantCulture)
                 + "}";
        }
    }
}
