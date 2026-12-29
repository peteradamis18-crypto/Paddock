// Official racing on the home screen (WS8, docs\official.md): which official races can Peter enter, and when.
// What it knows comes from iRacing's own published season schedule (a PDF: every series, its cars, the weekly track,
// "Races every 2 hours at :15 past") and from what is installed on this PC (cars and tracks he owns). The pure parts
// (PDF reading, patterns, ownership, eligibility) are in officialcore.cs; this file is the irdash side:
//   /official                     the JSON for the idle-screen "Race weekend" panel and the OFFICIAL deck screen
//   /official/import?name=x.pdf   read a season schedule PDF that was put in data\official (or Downloads); no name = the newest one
//                                 that looks like a season schedule (W49: HOME's LOAD and the Doctor's SCHEDULE OLD fix). Never a download.
//   /official/owned               what is installed and what each folder is called
//   /official/refresh             read the files again and rebuild now
//   /api/do?c=offav&a=<series id> star / un-star a series (favourites.ini); ofopen / ofclose / ofrefresh; ofscan / ofdry (irdeck; ofdry and ofrace run it with --key official so its words reach the top screen)
// Everything lives in <root>\data\official: season.json, owned.json, schedule.json (what the screens last showed),
// favourites.ini, profile.ini. Nothing here touches iRacing's own files (it only lists the folders), never signs in,
// and never registers for anything: there is no register command at all in the whitelist (SPEC WS8 R6).
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class Official
    {
        static string dir = "", rootDir = "";
        static readonly object gate = new object();
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

        // ---- loaded data ----
        static List<OfSeries> series = new List<OfSeries>(); static DateTime seasonStamp = DateTime.MinValue; static string seasonName = "", seasonSource = ""; static DateTime seasonImported;
        static OfficialCore.OwnedMap owned; static DateTime ownedBuilt = DateTime.MinValue;
        static Dictionary<string, string> profile = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); static DateTime profileStamp = DateTime.MinValue;
        static List<string> favNames = new List<string>(); static DateTime favStamp = DateTime.MinValue;
        static string careerLic = "", careerLicRoad = "", careerLicOval = "", careerLicDirt = "";
        static HashSet<string> familiar = new HashSet<string>(); static List<OfficialCore.SessionHint> careerSessions = new List<OfficialCore.SessionHint>(); static DateTime careerStamp = DateTime.MinValue;
        static string snapJson = ""; static DateTime snapBuilt = DateTime.MinValue, snapNow = DateTime.MinValue;
        static DateTime openUntil = DateTime.MinValue;
        sealed class Special { public string Name = "", Car = "", Track = ""; public DateTime From, To; }
        static List<Special> specials = new List<Special>(); static DateTime specialsStamp = DateTime.MinValue;
        static volatile bool dirty = true;
        static bool enabled = false;   // official=1 in dash\irdash.ini is the only ON when that file exists
        public static bool Enabled { get { return enabled; } }

        // The offline harness (tests\official-unit.cs) has no irdash.ini next to its pretend root, so a missing file
        // leaves the code available for those checks. The live file is always there, and a missing official=1 stays off.
        static void ReadSwitch()
        {
            enabled = false;
            string f = "";
            try { if (!string.IsNullOrEmpty(rootDir)) f = Path.Combine(rootDir, @"dash\irdash.ini"); } catch { f = ""; }
            if (f.Length == 0 || !File.Exists(f)) { enabled = true; return; }
            try
            {
                foreach (string raw in File.ReadAllLines(f))
                {
                    string l = raw.Trim();
                    if (l.Length == 0 || l[0] == ';' || l[0] == '#') continue;
                    int e = l.IndexOf('='); if (e <= 0) continue;
                    if (string.Equals(l.Substring(0, e).Trim(), "official", StringComparison.OrdinalIgnoreCase) && l.Substring(e + 1).Trim() == "1") enabled = true;
                }
            }
            catch (Exception ex) { Log.W("official: irdash.ini: " + ex.Message); }
        }

        public static void Init(string d)
        {
            dir = d;
            rootDir = "";
            try { rootDir = Path.GetDirectoryName(Path.GetDirectoryName(d)); } catch { rootDir = ""; }
            if (rootDir == null) rootDir = "";
            ReadSwitch();
            if (!enabled) { Log.W("official: switched off (official=0 in irdash.ini)"); return; }   // no thread, no files, no download
            try { Directory.CreateDirectory(dir); } catch { }
            QueueOwned();      // W0-3: the owned cars and tracks, once at start-up when no session is on (then every 6 h from EnsureData)
            loopTimer = new Timer(delegate { LoopOnce(); }, null, 20000, 60000);      // W0-3: a timer, not a sleeping thread
        }

        static readonly HashSet<string> Commands = new HashSet<string> { "offav", "ofopen", "ofclose", "ofrefresh", "ofscan", "ofdry", "ofrace" };
        public static bool Handles(string c) { return enabled && Commands.Contains(c ?? ""); }

        // W0-2: one rig state (rigstate.cs) instead of a rule of its own and a lookup by reflection
        static bool Busy() { return RigState.SessionOn; }
        // never start a fetch while he races or is about to (the sim is up or a START key was just pressed)
        static bool FetchBusy() { return Sdk.RealBusy() != null || Busy(); }

        // ---- the whitelisted deck presses ----
        public static bool Do(string c, string a)
        {
            if (!enabled) return false;
            a = (a ?? "").Trim();
            switch (c)
            {
                case "ofopen": openUntil = DateTime.UtcNow.AddMinutes(3); return true;      // the add-on repeats this while the screen is up
                case "ofclose": openUntil = DateTime.MinValue; return true;
                case "ofrefresh": dirty = true; ownedBuilt = DateTime.MinValue; return true;
                case "offav":
                    if (!Regex.IsMatch(a, "^o[0-9a-f]{8}$")) return false;
                    return ToggleFav(a);
                case "ofscan":
                    // check which cars and tracks iRacing's own lists show as yours (read-only, out of the car, sim closed)
                    if (Busy()) return false;
                    RunIrdeck("official scan owned"); return true;
                case "ofdry":
                    if (!Regex.IsMatch(a, "^o[0-9a-f]{8}$") || Busy()) return false;
                    RunIrdeck("--key official official register --dry " + a); return true;
                case "ofrace":
                    {
                        // D6 (findings-pass-4 item 6): the deck's OFFICIAL key from ten minutes before his race. Out of a session it opens
                        // iRacing's Official page on that series (register --dry: finds the row, clicks nothing); in a Test Drive it first
                        // quits to the menu (QUIT TO MENU's own path: waits for the car, answers iRacing's questions). Any other session: no.
                        string id = NextId();
                        string open = id.Length > 0 ? "--key official official register --dry " + id : "--key official official";
                        if (!RigState.SessionOn) { RunIrdeck(open); return true; }
                        if (!InTestDrive()) return false;
                        RunIrdeck("--key official-quit quitmain", open); return true;
                    }
            }
            return false;
        }

        static int irdeckBusy;
        // one or more irdeck commands, one after the other; a step that fails (exit code not 0) stops the rest
        static void RunIrdeck(params string[] steps)
        {
            string args = string.Join(" ; ", steps);
            if (Watch.IrdeckPath == null || !File.Exists(Watch.IrdeckPath)) { Log.W("official: irdeck.exe not found"); return; }
            if (Interlocked.CompareExchange(ref irdeckBusy, 1, 0) != 0) return;     // one at a time
            Thread t = new Thread(delegate ()
            {
                try
                {
                    foreach (string step in steps)
                    {
                        ProcessStartInfo psi = new ProcessStartInfo(Watch.IrdeckPath, step);
                        psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WorkingDirectory = Path.GetDirectoryName(Watch.IrdeckPath);
                        using (Process p = Process.Start(psi))
                        {
                            if (!p.WaitForExit(900000)) { try { p.Kill(); } catch { } Log.W("official: '" + step + "' took too long"); break; }
                            if (p.ExitCode != 0 && steps.Length > 1) { Log.W("official: '" + step + "' ended " + p.ExitCode + ", the rest is not run"); break; }
                        }
                    }
                }
                catch (Exception ex) { Log.W("official: '" + args + "': " + ex.Message); }
                finally { Interlocked.Exchange(ref irdeckBusy, 0); dirty = true; }
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Start();
        }

        // D6: the next race's series id (the one HOME and the DRIVE pick show), "" when none is known
        static string NextId()
        {
            try
            {
                Dictionary<string, object> o = Ser().DeserializeObject(Json(null)) as Dictionary<string, object>;
                object nx; Dictionary<string, object> n = o != null && o.TryGetValue("next", out nx) ? nx as Dictionary<string, object> : null;
                string id = n != null ? Str(n, "id") : "";
                return Regex.IsMatch(id, "^o[0-9a-f]{8}$") ? id : "";
            }
            catch (Exception ex) { Log.W("official: next id: " + ex.Message); return ""; }
        }
        // D6: a Test Drive is the one session the OFFICIAL key may end (iRacing's EventType "Test", which QUIT TO MENU reads too)
        static bool InTestDrive()
        {
            Frame f = Sdk.Latest;
            return f.Connected && string.Equals(TrackMaps.YamlValue(f.SessionYaml ?? "", "EventType"), "Test", StringComparison.OrdinalIgnoreCase);
        }

        // ---- HTTP routes ----
        public static string Route(string path, Dictionary<string, string> q, out int code)
        {
            code = 200;
            if (!enabled) return "{\"enabled\":false}";
            try
            {
                if (path == "/official")
                {
                    string now; q.TryGetValue("now", out now);          // ?now=2026-10-09T18:30:00Z shows the panel as of then (screenshots, tests)
                    return Json(now);
                }
                if (path == "/official/refresh") { dirty = true; ownedBuilt = DateTime.MinValue; return Json(null); }
                if (path == "/official/owned") { EnsureData(); return OwnedJson(); }
                // D6: what the deck's OFFICIAL key needs in the ten minutes before his race: in a session, in a Test Drive, the series id
                // W49: over = the last week of the season has gone (the deck's OFFICIAL key then says NEW SEASON)
                if (path == "/official/race") { bool on = RigState.SessionOn; return "{\"session\":" + (on ? "true" : "false") + ",\"test\":" + (on && InTestDrive() ? "true" : "false") + ",\"id\":" + Json_.S(NextId()) + ",\"over\":" + (SeasonOver() ? "true" : "false") + "}"; }
                // W49: GET, as the header says. Reads a PDF already on this PC; never downloads. Not in a session (the parse takes a moment).
                if (path == "/official/import")
                {
                    string nm; q.TryGetValue("name", out nm); nm = (nm ?? "").Trim();
                    if (Busy()) { code = 409; return ImportAnswer(NotNow, nm); }
                    string file = nm, why = nm.Length > 0 ? ImportFile(nm) : ImportNewest(out file);
                    code = why == null ? 200 : why == NoPdf ? 404 : why == BadName ? 400 : why == PdfInUse ? 423 : 422;
                    return ImportAnswer(why, file);
                }
            }
            catch (Exception ex) { Log.W("official route: " + ex.Message); code = 500; return "{\"ok\":false}"; }
            return null;
        }

        // ---- background: keep the cached schedule fresh, never during a session ----
        static Timer loopTimer;
        static int looping;
        static void LoopOnce()
        {
            if (Interlocked.CompareExchange(ref looping, 1, 0) != 0) return;      // a slow fetch never overlaps the next tick
            try
            {
                if (!Busy())
                {
                    FetchIfAllowed();
                    if (dirty || snapJson.Length == 0 || (DateTime.UtcNow - snapBuilt).TotalMinutes >= 30) Json(null);
                }
            }
            catch (Exception ex) { Log.W("official loop: " + ex.Message); }
            finally { looping = 0; }
        }

        // ---------------------------------------------------------------- files
        static string P(string name) { return Path.Combine(dir, name); }

        static void WriteFile(string name, string text)
        {
            string f = P(name), tmp = f + ".tmp";
            File.WriteAllText(tmp, text, new UTF8Encoding(false));
            try { if (File.Exists(f)) File.Replace(tmp, f, null); else File.Move(tmp, f); }
            catch { try { File.Copy(tmp, f, true); File.Delete(tmp); } catch { } }
        }

        static JavaScriptSerializer Ser() { JavaScriptSerializer s = new JavaScriptSerializer(); s.MaxJsonLength = int.MaxValue; s.RecursionLimit = 100; return s; }
        static string Str(Dictionary<string, object> d, string k) { object o; return d.TryGetValue(k, out o) && o != null ? Convert.ToString(o, Inv) : ""; }

        // W0-3: never BuildOwned from a request (it walks the whole iRacing install for *.dat under the lock, and /home asks every 5 s,
        // so it could land mid-race). It is a job on the Jobs queue at start-up and every 6 h, when no session is on; until the first one
        // has run the answer simply has no owned cars and tracks yet.
        static void EnsureData()
        {
            lock (gate)
            {
                LoadSeason(); LoadProfile(); LoadFavs(); LoadCareer(); LoadSpecials(); LoadMine();
            }
            if (owned == null || (DateTime.UtcNow - ownedBuilt).TotalHours >= 6) QueueOwned();
        }

        static void QueueOwned()
        {
            Jobs.Run("official owned", delegate { if (owned == null || (DateTime.UtcNow - ownedBuilt).TotalHours >= 6) BuildOwned(); }, true);      // review #5: the walk runs outside the lock
        }

        // ---- the season (parsed from the PDF once, kept as JSON) ----
        static void LoadSeason()
        {
            string f = P("season.json");
            if (!File.Exists(f)) { if (series.Count > 0) series.Clear(); seasonStamp = DateTime.MinValue; return; }
            DateTime st = File.GetLastWriteTimeUtc(f);
            if (st == seasonStamp) return;
            try
            {
                Dictionary<string, object> root;
                List<OfSeries> list = ReadSeasonJson(File.ReadAllText(f, Encoding.UTF8), out root);
                series = list; seasonStamp = st;
                seasonName = Str(root, "season"); seasonSource = Str(root, "source");
                DateTime.TryParse(Str(root, "importedAt"), Inv, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out seasonImported);
                dirty = true;
                Log.W("official: season schedule loaded - " + list.Count + " series (" + seasonName + ")");
                mineLogged = null;      // the next build names his series again (at start-up and with every new schedule)
            }
            catch (Exception ex) { Log.W("official: season.json unreadable: " + ex.Message); }
        }

        // season.json (and a kept season-*.json) -> the series; root = the whole file (season name, source, importedAt)
        static List<OfSeries> ReadSeasonJson(string text, out Dictionary<string, object> root)
        {
            root = Ser().DeserializeObject(text) as Dictionary<string, object>;
            List<OfSeries> list = new List<OfSeries>();
            foreach (object o in (IList)root["series"])
            {
                Dictionary<string, object> d = (Dictionary<string, object>)o;
                OfSeries s = new OfSeries();
                s.Id = Str(d, "id"); s.Name = Str(d, "name"); s.Short = Str(d, "short"); s.Key = Str(d, "key"); s.Lic = Str(d, "lic"); s.LicText = Str(d, "licText"); s.Freq = Str(d, "freq");
                foreach (object c in (IList)d["cars"]) s.Cars.Add(Convert.ToString(c, Inv));
                foreach (object wo in (IList)d["weeks"])
                {
                    Dictionary<string, object> wd = (Dictionary<string, object>)wo;
                    OfWeek w = new OfWeek();
                    w.N = int.Parse(Str(wd, "n"), Inv); w.Start = DateTime.SpecifyKind(DateTime.ParseExact(Str(wd, "start"), "yyyy-MM-dd", Inv), DateTimeKind.Utc);
                    w.Track = Str(wd, "track"); w.Layout = Str(wd, "layout"); w.Length = Str(wd, "len");
                    w.Weather = Str(wd, "weather"); w.SimDate = Str(wd, "simDate");
                    s.Weeks.Add(w);
                }
                list.Add(s);
            }
            return list;
        }

        // W49 (findings-pass-39 item 7): the seasons kept before an import (season-2026s4.json ...), so a past race keeps its series label.
        // Read again only when a file changes; the folder is listed at most once a minute (REVIEW and RACES ask per race).
        sealed class Kept { public DateTime Stamp; public List<OfSeries> List = new List<OfSeries>(); }
        static readonly Dictionary<string, Kept> kept = new Dictionary<string, Kept>(StringComparer.OrdinalIgnoreCase);
        static string[] keptFiles = new string[0]; static DateTime keptListed = DateTime.MinValue;
        static List<List<OfSeries>> KeptSeasons()
        {
            List<List<OfSeries>> r = new List<List<OfSeries>>();
            if (string.IsNullOrEmpty(dir)) return r;
            if ((DateTime.UtcNow - keptListed).TotalSeconds >= 60 || keptListed > DateTime.UtcNow)
            {
                try { keptFiles = Directory.Exists(dir) ? Directory.GetFiles(dir, "season-*.json") : new string[0]; } catch { keptFiles = new string[0]; }
                Array.Sort(keptFiles, StringComparer.OrdinalIgnoreCase);
                keptListed = DateTime.UtcNow;
            }
            foreach (string f in keptFiles)
            {
                try
                {
                    DateTime st = File.GetLastWriteTimeUtc(f); Kept k;
                    if (!kept.TryGetValue(f, out k) || k.Stamp != st)
                    {
                        Dictionary<string, object> root; k = new Kept(); k.Stamp = st; k.List = ReadSeasonJson(File.ReadAllText(f, Encoding.UTF8), out root);
                        kept[f] = k;
                    }
                    r.Add(k.List);
                }
                catch (Exception ex) { Log.W("official: " + Path.GetFileName(f) + " unreadable: " + ex.Message); }
            }
            return r;
        }

        static string SeasonJson(List<OfSeries> list, string name, string source)
        {
            StringBuilder sb = new StringBuilder("{\"season\":" + Json_.S(name) + ",\"source\":" + Json_.S(source) + ",\"importedAt\":" + Json_.S(DateTime.UtcNow.ToString("o", Inv)) + ",\"series\":[");
            for (int i = 0; i < list.Count; i++)
            {
                OfSeries s = list[i]; if (i > 0) sb.Append(',');
                sb.Append("{\"id\":" + Json_.S(s.Id) + ",\"name\":" + Json_.S(s.Name) + ",\"short\":" + Json_.S(s.Short) + ",\"key\":" + Json_.S(s.Key) + ",\"lic\":" + Json_.S(s.Lic) + ",\"licText\":" + Json_.S(s.LicText) + ",\"freq\":" + Json_.S(s.Freq) + ",\"cars\":[");
                for (int c = 0; c < s.Cars.Count; c++) sb.Append(c > 0 ? "," : "").Append(Json_.S(s.Cars[c]));
                sb.Append("],\"weeks\":[");
                for (int k = 0; k < s.Weeks.Count; k++)
                {
                    OfWeek w = s.Weeks[k]; if (k > 0) sb.Append(',');
                    sb.Append("{\"n\":" + w.N + ",\"start\":" + Json_.S(w.Start.ToString("yyyy-MM-dd", Inv)) + ",\"track\":" + Json_.S(w.Track) + ",\"layout\":" + Json_.S(w.Layout) + ",\"len\":" + Json_.S(w.Length) + ",\"weather\":" + Json_.S(w.Weather) + ",\"simDate\":" + Json_.S(w.SimDate) + "}");
                }
                sb.Append("]}");
            }
            return sb.Append("]}").ToString();
        }

        // ---- W49: the import of a season PDF that is already on this PC (Peter downloads it; Paddock never does without his yes) ----
        // The answers are labels for HOME, RIG and the route: null = loaded.
        public const string NoPdf = "NO PDF", NotSeasonPdf = "NOT A SEASON PDF", BadName = "BAD NAME", PdfInUse = "PDF IN USE", NotNow = "NOT WHILE DRIVING";
        public static string DownloadsOverride;          // tests: a folder of their own instead of the user's Downloads
        static string DownloadsDir() { return DownloadsOverride ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads"); }
        static bool PdfNameOk(string name) { return Regex.IsMatch(name ?? "", @"^[A-Za-z0-9._ ()+-]{1,120}\.pdf$", RegexOptions.IgnoreCase); }
        // iRacing's own names: "2027 Season 1 Schedule.pdf", "iRacing_2027_S1_Schedule.pdf", "2027-s1.pdf"
        static readonly Regex SeasonPdfRx = new Regex(@"season|schedule|20\d\d[ _.-]?s[1-4](?![0-9])", RegexOptions.IgnoreCase);
        static readonly HashSet<string> refusedPdfs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);    // file|time that did not parse: not offered again
        static string PdfSig(string f) { try { return f + "|" + File.GetLastWriteTimeUtc(f).Ticks; } catch { return f; } }

        // the newest *.pdf in data\official or Downloads whose name looks like a season schedule, saved after the schedule now loaded
        // (the PDF it came from is older) and not refused before. "" = none.
        static string NewestSeasonPdfPath()
        {
            DateTime best = DateTime.MinValue, since; string bp = "";
            lock (gate) { LoadSeason(); since = seasonImported; }
            foreach (string d in new string[] { dir, DownloadsDir() })
            {
                string[] fs;
                try { if (string.IsNullOrEmpty(d) || !Directory.Exists(d)) continue; fs = Directory.GetFiles(d, "*.pdf"); } catch { continue; }
                foreach (string f in fs)
                {
                    string n = Path.GetFileName(f);
                    if (!PdfNameOk(n) || !SeasonPdfRx.IsMatch(n)) continue;
                    DateTime t; try { t = File.GetLastWriteTimeUtc(f); } catch { continue; }
                    if (since != DateTime.MinValue && t <= since) continue;
                    lock (gate) if (refusedPdfs.Contains(PdfSig(f))) continue;
                    if (t > best) { best = t; bp = f; }
                }
            }
            return bp;
        }
        public static string NewestSeasonPdf() { if (!enabled) return ""; string p = NewestSeasonPdfPath(); return p.Length > 0 ? Path.GetFileName(p) : ""; }

        // the newest season PDF found here (HOME's LOAD, the Doctor's fix, /official/import with no name)
        public static string ImportNewest(out string file)
        {
            file = "";
            string p = NewestSeasonPdfPath();
            if (p.Length == 0) { Log.W("official: import - no season PDF in data\\official or Downloads"); return NoPdf; }
            file = Path.GetFileName(p);
            return ImportAt(p, file);
        }

        // Read a schedule PDF that is already on this PC (data\official or Downloads). null = it worked, else the label why not.
        static string ImportFile(string name)
        {
            if (!PdfNameOk(name)) { Log.W("official: import refused - not a PDF file name"); return BadName; }
            string f = P(name);
            if (!File.Exists(f)) f = Path.Combine(DownloadsDir(), name);
            if (!File.Exists(f)) { Log.W("official: import - " + name + " is not in data\\official or Downloads"); return NoPdf; }
            return ImportAt(f, name);
        }

        static string ImportAt(string f, string name)
        {
            byte[] b;
            try { b = File.ReadAllBytes(f); }
            catch (FileNotFoundException) { Log.W("official: import " + name + " - the PDF is gone"); return NoPdf; }
            catch (DirectoryNotFoundException) { Log.W("official: import " + name + " - the PDF folder is gone"); return NoPdf; }
            catch (IOException ex) { Log.W("official: import " + name + " - the PDF is in use (" + ex.Message + ")"); return PdfInUse; }   // W53: locked by the browser or antivirus
            catch (Exception ex) { Log.W("official: import " + name + ": " + ex.Message); return NoPdf; }
            string why = ImportBytes(b, "file " + name);
            if (why == null) return null;
            lock (gate) refusedPdfs.Add(PdfSig(f));
            Log.W("official: import " + name + " refused - " + why);
            return NotSeasonPdf;
        }

        static string ImportAnswer(string why, string file)
        {
            string name; lock (gate) name = seasonName;
            return "{\"ok\":" + (why == null ? "true" : "false") + ",\"say\":" + Json_.S(why ?? "LOADED") + ",\"file\":" + Json_.S(file ?? "") + ",\"season\":" + Json_.S(why == null ? name : "") + "}";
        }

        // W49 (item 7): before a new schedule replaces season.json, the old one is kept as season-<slug>.json (season-2026s4.json), so
        // REVIEW and RACES still name the series of a race from that season. The same season again is not kept twice.
        static void KeepSeason(string newName)
        {
            string f = P("season.json");
            try
            {
                if (!File.Exists(f)) return;
                string text = File.ReadAllText(f, Encoding.UTF8);
                Match m = Regex.Match(text, "\"season\"\\s*:\\s*\"([^\"]*)\"");
                string old = m.Success ? m.Groups[1].Value : "", slug = OfficialCore.SeasonSlug(old);
                if (old.Length > 0 && old == newName) return;
                if (slug.Length == 0) slug = "old";
                // W53: a kept season is never overwritten: the same text again is skipped, a different one gets -2, -3, ...
                string keep = "season-" + slug + ".json";
                for (int n = 2; File.Exists(P(keep)); n++)
                {
                    if (File.ReadAllText(P(keep), Encoding.UTF8) == text) { Log.W("official: the old schedule is already kept as " + keep); return; }
                    keep = "season-" + slug + "-" + n + ".json";
                }
                File.Copy(f, P(keep), false);
                keptListed = DateTime.MinValue;
                Log.W("official: kept the old schedule as " + keep);
            }
            catch (Exception ex) { Log.W("official: keeping the old schedule: " + ex.Message); }
        }

        // For tools and tests: read a PDF from any path. null = it worked.
        public static string ImportPath(string full, string label)
        {
            if (!File.Exists(full)) return "no such file";
            return ImportBytes(File.ReadAllBytes(full), label);
        }

        public static int MinSeries = 20;      // a real schedule has 150; tests set it lower for their pretend PDF
        static string ImportBytes(byte[] pdf, string source)
        {
            if (pdf.Length < 100 || pdf[0] != '%' || pdf[1] != 'P') return "That is not a PDF.";
            List<OfSeries> list = OfficialCore.ParseSeason(PdfText.Extract(pdf));
            if (list.Count < MinSeries) return "Could not read the schedule in that PDF (" + list.Count + " series found).";
            string name = "";
            foreach (OfSeries s in list) { Match m = Regex.Match(s.Name, @"20\d\d Season( \d)?"); if (m.Success) { name = m.Value; break; } }
            // W54: an older season than the loaded one never replaces it (the pinned PDF link would put last season back)
            string haveName; lock (gate) { LoadSeason(); haveName = seasonName; }
            string haveSlug = OfficialCore.SeasonSlug(haveName), newSlug = OfficialCore.SeasonSlug(name);
            if (haveSlug.Length > 0 && newSlug.Length > 0 && string.CompareOrdinal(newSlug, haveSlug) < 0)
            { Log.W("official: import refused - " + name + " is older than the loaded " + haveName + " (" + source + ")"); return "That is last season's schedule."; }
            lock (gate) { KeepSeason(name); WriteFile("season.json", SeasonJson(list, name, source)); seasonStamp = DateTime.MinValue; dirty = true; }
            Log.W("official: imported " + list.Count + " series (" + name + ") from " + source);
            EnsureData();
            return null;
        }

        // Tests inject bytes for a URL; null = real HTTP. Never set in the live irdash process.
        public static Func<string, byte[]> TestTransport;
        public static int TransportCalls;

        static bool SeasonPageUrlOk(string url)
        {
            if (string.IsNullOrEmpty(url)) return false;
            if (Regex.IsMatch(url, @"^https://www\.iracing\.com/seasons/20\d\d-s[1-4]/?$", RegexOptions.IgnoreCase)) return true;
            if (Regex.IsMatch(url, @"^https://www\.iracing\.com/seasons/20\d\d-s[1-4]/[A-Za-z0-9._/%-]*$", RegexOptions.IgnoreCase)) return true;
            if (Regex.IsMatch(url, @"^https://www\.iracing\.com/[A-Za-z0-9./_%-]{8,200}\.pdf$", RegexOptions.IgnoreCase)) return true;
            if (Regex.IsMatch(url, @"^https://members-assets\.iracing\.com/[A-Za-z0-9./_%-]{8,220}\.pdf$", RegexOptions.IgnoreCase)) return true;
            return false;
        }

        static bool IsRollingPdfUrl(string url)
        {
            return !string.IsNullOrEmpty(url) && Regex.IsMatch(url, @"^https://members-assets\.iracing\.com/.*SeasonSchedule\.pdf$", RegexOptions.IgnoreCase);
        }

        static string CacheDir() { return Path.Combine(dir, "source-cache"); }

        static void WriteSourceCache(string name, byte[] bytes, string url, string asOfUtc)
        {
            string c = CacheDir();
            try { Directory.CreateDirectory(c); } catch { }
            string f = Path.Combine(c, name);
            File.WriteAllBytes(f, bytes);
            File.WriteAllText(Path.Combine(c, "asof.txt"), "url=" + url + "\r\nasOf=" + asOfUtc + "\r\nfile=" + name + "\r\n", new UTF8Encoding(false));
        }

        static byte[] GetUrlBytes(string url, out bool notModified)
        {
            notModified = false;
            TransportCalls++;
            if (TestTransport != null) return TestTransport(url);
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
            HttpWebRequest rq = (HttpWebRequest)WebRequest.Create(url);
            rq.UserAgent = "Paddock/1.0 (personal sim-rig tool; reads iRacing's public season schedule)";
            rq.Timeout = 30000; rq.ReadWriteTimeout = 30000;
            string metaFile = P("fetch-meta.txt");
            string prevUrl = "", prevEtag = "", prevMod = "";
            try
            {
                if (File.Exists(metaFile))
                    foreach (string raw in File.ReadAllLines(metaFile, Encoding.UTF8))
                    {
                        int e = raw.IndexOf('='); if (e <= 0) continue;
                        string k = raw.Substring(0, e).Trim(), v = raw.Substring(e + 1).Trim();
                        if (k == "url") prevUrl = v; else if (k == "etag") prevEtag = v; else if (k == "lastmod") prevMod = v;
                    }
            }
            catch { }
            if (string.Equals(prevUrl, url, StringComparison.OrdinalIgnoreCase))
            {
                if (prevEtag.Length > 0) rq.Headers[HttpRequestHeader.IfNoneMatch] = prevEtag;
                DateTime ims;
                if (prevMod.Length > 0 && DateTime.TryParse(prevMod, Inv, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out ims)) rq.IfModifiedSince = ims;
            }
            try
            {
                using (HttpWebResponse rs = (HttpWebResponse)rq.GetResponse())
                using (Stream s = rs.GetResponseStream())
                using (MemoryStream ms = new MemoryStream())
                {
                    byte[] buf = new byte[16384]; int n;
                    while ((n = s.Read(buf, 0, buf.Length)) > 0)
                    {
                        ms.Write(buf, 0, n);
                        if (ms.Length > 8000000) throw new IOException("too big");
                        int wait = (int)Math.Ceiling(n / 500.0);     // ~500 KB/s
                        if (wait > 0) Thread.Sleep(wait);
                    }
                    try
                    {
                        string et = rs.Headers["ETag"] ?? "";
                        string lm = rs.Headers["Last-Modified"] ?? "";
                        File.WriteAllText(metaFile, "url=" + url + "\r\netag=" + et + "\r\nlastmod=" + lm + "\r\n", new UTF8Encoding(false));
                    }
                    catch { }
                    return ms.ToArray();
                }
            }
            catch (WebException wex)
            {
                HttpWebResponse hr = wex.Response as HttpWebResponse;
                if (hr != null && hr.StatusCode == HttpStatusCode.NotModified) { notModified = true; return null; }
                throw;
            }
        }
        static byte[] GetUrlBytes(string url) { bool nm; return GetUrlBytes(url, out nm); }

        static string ImportHtml(string html, string source)
        {
            if (OfficialCore.SeasonPublishedState(html) == "not published") return "not published";
            List<OfSeries> list = OfficialCore.ParseHtmlSeason(html);
            if (list.Count < MinSeries) return "Could not read the schedule in that page (" + list.Count + " series found).";
            string name = "";
            foreach (OfSeries s in list) { Match m = Regex.Match(s.Name, @"20\d\d Season( \d)?"); if (m.Success) { name = m.Value; break; } }
            lock (gate) { KeepSeason(name); WriteFile("season.json", SeasonJson(list, name, source)); seasonStamp = DateTime.MinValue; dirty = true; }
            Log.W("official: imported " + list.Count + " series (" + name + ") from " + source);
            EnsureData();
            return null;
        }

        // Once a day at most, and only when Peter has said yes in profile.ini (autodownload=yes + scheduleurl=...): the public iRacing seasons page or PDF. No default URL.
        public static string FetchIfAllowed()
        {
            LoadProfile();
            if (!"yes".Equals(Pv("autodownload"), StringComparison.OrdinalIgnoreCase)) return "consent";
            string url = Pv("scheduleurl");
            if (!SeasonPageUrlOk(url)) return "url";
            if (FetchBusy()) return "busy";
            // W49 (item 1): once the season is over the pinned page is last season's; his yes stays a yes, so look at the next season's page
            // (2026 Season 4 -> /seasons/2027-s1/), and once that season is loaded at its own page (never back to an older season, which
            // would replace the new schedule with the old one). Same once-a-day stamp and session rule; profile.ini is not changed.
            bool over, nearEnd; string sname;
            lock (gate)
            {
                LoadSeason();
                DateTime se = SeasonEnd();
                over = se != DateTime.MinValue && DateTime.UtcNow >= se;
                nearEnd = over || (se != DateTime.MinValue && (se - DateTime.UtcNow).TotalDays <= 14);
                sname = seasonName;
            }
            if (OfficialCore.IsSeasonPage(url))
            {
                string want = sname.Length > 0 ? OfficialCore.SeasonPage(sname, over ? 1 : 0) : over ? OfficialCore.NextSeasonPage(url) : "";
                if (want.Length > 0 && string.CompareOrdinal(OfficialCore.SeasonSlug(want), OfficialCore.SeasonSlug(url)) > 0) url = want;     // a later page Peter pinned himself stays
            }
            else if (over && sname.Length > 0 && !IsRollingPdfUrl(url))
            {
                // W53: a dated PDF link pinned in profile.ini is last season's file; once the season is over look at the next season's page
                string next = OfficialCore.SeasonPage(sname, 1);
                if (next.Length > 0) url = next;
            }
            string stampFile = P("fetch.txt");
            double minHours = nearEnd ? 6.0 : 24.0;
            try { if (File.Exists(stampFile) && (DateTime.UtcNow - File.GetLastWriteTimeUtc(stampFile)).TotalHours < minHours) return "fresh"; } catch { }
            Action stampFetch = delegate { try { File.WriteAllText(stampFile, DateTime.UtcNow.ToString("o", Inv)); } catch { } };
            try
            {
                bool notMod;
                byte[] raw = GetUrlBytes(url, out notMod);
                if (notMod) { stampFetch(); return "not modified"; }
                if (raw == null || raw.Length < 8) return "empty";
                string asOf = DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", Inv);
                if (raw.Length >= 4 && raw[0] == '%' && raw[1] == 'P')
                {
                    string why = ImportBytes(raw, url);
                    if (why != null) { Log.W("official: downloaded schedule not used - " + why); return why; }
                    stampFetch();
                    WriteSourceCache("season.pdf", raw, url, asOf);
                    return null;
                }
                string html = Encoding.UTF8.GetString(raw);
                string pdf = OfficialCore.FindSeasonPdfHref(html);
                if (pdf.Length > 0)
                {
                    byte[] pdfBytes = GetUrlBytes(pdf);
                    string why = ImportBytes(pdfBytes, pdf);
                    if (why != null) { Log.W("official: downloaded schedule not used - " + why); return why; }
                    stampFetch();
                    WriteSourceCache("season.pdf", pdfBytes, pdf, asOf);
                    try { Directory.CreateDirectory(CacheDir()); File.WriteAllBytes(Path.Combine(CacheDir(), "season.html"), raw); } catch { }
                    return null;
                }
                string state = OfficialCore.SeasonPublishedState(html);
                if (state == "not published")
                {
                    stampFetch();
                    try { Directory.CreateDirectory(CacheDir()); File.WriteAllText(Path.Combine(CacheDir(), "asof.txt"), "url=" + url + "\r\nasOf=" + asOf + "\r\nstate=not published\r\n", new UTF8Encoding(false)); } catch { }
                    return "not published";
                }
                string hw = ImportHtml(html, url);
                if (hw != null) { Log.W("official: downloaded schedule not used - " + hw); return hw; }
                stampFetch();
                WriteSourceCache("season.html", raw, url, asOf);
                return null;
            }
            catch (Exception ex) { Log.W("official: schedule download failed - " + ex.Message); return ex.Message; }
        }

        // ---- profile.ini: licence classes, evening hour, download permission ----
        static string Pv(string k) { string v; return profile.TryGetValue(k, out v) ? v : ""; }

        static void LoadProfile()
        {
            string f = P("profile.ini");
            if (!File.Exists(f))
            {
                try
                {
                    WriteFile("profile.ini",
                        "; Paddock official racing - settings. Lines starting with ; are notes.\r\n" +
                        "; Licence class per kind of racing (R D C B A P). Road is read from your last race; oval and dirt are not, so say them here.\r\n" +
                        "; Leave one empty and Paddock treats it as Rookie (it only shows series a Rookie can enter).\r\n" +
                        "road=\r\noval=\r\ndirt=\r\n" +
                        "; The hour (local time) the weekend lists start from, because every series races all day. 18 = from 6 pm.\r\nevening=18\r\n" +
                        "; Peter's yes for reading iRacing's public season schedule PDF once a day (about 0.5 MB). yes / no. scheduleurl is the PDF link.\r\n" +
                        "autodownload=no\r\nscheduleurl=\r\n");
                }
                catch { }
            }
            DateTime st = File.Exists(f) ? File.GetLastWriteTimeUtc(f) : DateTime.MinValue;
            if (st == profileStamp) return;
            profileStamp = st; profile.Clear();
            try
            {
                foreach (string raw in File.ReadAllLines(f))
                {
                    string l = raw.Trim(); if (l.Length == 0 || l.StartsWith(";") || l.StartsWith("#")) continue;
                    int e = l.IndexOf('='); if (e > 0) profile[l.Substring(0, e).Trim()] = l.Substring(e + 1).Trim();
                }
            }
            catch { }
            dirty = true;
        }

        // ---- special events: iRacing publishes dates only (iracing.com/special-events), no start times, so they are a one-line note ----
        static void LoadSpecials()
        {
            string f = P("specials.ini");
            if (!File.Exists(f))
            {
                try
                {
                    WriteFile("specials.ini",
                        "; Special events from iRacing's public calendar (iracing.com/special-events) - dates only, the page gives no start times.\r\n" +
                        "; name | first day | last day | car | track.  Edit or add lines when iRacing announces more.\r\n" +
                        "Bathurst 1000 | 2026-10-02 | 2026-10-04 | Supercars | Mount Panorama Circuit\r\n" +
                        "8 Hours of Indianapolis | 2026-10-16 | 2026-10-18 | GT3 | Indianapolis Motor Speedway\r\n" +
                        "iRacing FF1600 Festival | 2026-10-30 | 2026-10-31 | Ray FF1600 | Brands Hatch Circuit\r\n" +
                        "Homestead Championship | 2026-11-04 | 2026-11-09 | NASCAR Cup Series | Homestead Miami Speedway\r\n" +
                        "SFL Mountain Showdown | 2026-11-13 | 2026-11-15 | Super Formula Lights | Mount Panorama Circuit\r\n" +
                        "SCCA Runoffs | 2026-11-17 | 2026-11-21 | Six classes | \r\n" +
                        "992 Endurance Cup | 2026-11-27 | 2026-11-29 | Porsche 911 Cup (992.2) | \r\n" +
                        "Winter Derby | 2026-12-02 | 2026-12-07 | Super Late Model | Five Flags Speedway\r\n" +
                        "Chili Bowl | 2026-12-15 | 2026-12-20 | Dirt Midget | \r\n" +
                        "THE Production Car Challenge at VIR | 2026-12-18 | 2026-12-19 | Production Car Challenge cars | Virginia International Raceway\r\n");
                }
                catch { }
            }
            DateTime st = File.Exists(f) ? File.GetLastWriteTimeUtc(f) : DateTime.MinValue;
            if (st == specialsStamp) return;
            specialsStamp = st; specials.Clear();
            try
            {
                foreach (string raw in File.ReadAllLines(f, Encoding.UTF8))
                {
                    string l = raw.Trim(); if (l.Length == 0 || l.StartsWith(";") || l.StartsWith("#")) continue;
                    string[] p = l.Split('|'); if (p.Length < 3) continue;
                    Special s = new Special(); s.Name = p[0].Trim(); s.Car = p.Length > 3 ? p[3].Trim() : ""; s.Track = p.Length > 4 ? p[4].Trim() : "";
                    if (DateTime.TryParseExact(p[1].Trim(), "yyyy-MM-dd", Inv, DateTimeStyles.None, out s.From) && DateTime.TryParseExact(p[2].Trim(), "yyyy-MM-dd", Inv, DateTimeStyles.None, out s.To)) specials.Add(s);
                }
            }
            catch { }
            dirty = true;
        }

        // ---- favourites ----
        static void LoadFavs()
        {
            string f = P("favourites.ini");
            DateTime st = File.Exists(f) ? File.GetLastWriteTimeUtc(f) : DateTime.MinValue;
            if (st == favStamp) return;
            favStamp = st; favNames.Clear();
            try
            {
                if (File.Exists(f))
                    foreach (string raw in File.ReadAllLines(f, Encoding.UTF8))
                    {
                        string l = raw.Trim(); if (l.Length == 0 || l.StartsWith(";") || l.StartsWith("#")) continue;
                        if (!favNames.Contains(l)) favNames.Add(l);
                    }
            }
            catch { }
            dirty = true;
        }

        static void SaveFavs()
        {
            StringBuilder sb = new StringBuilder();
            sb.Append("; Paddock favourite series, one per line, newest first. The star key on the OFFICIAL screen adds and removes lines;\r\n");
            sb.Append("; you can edit this with Notepad too. Names ignore the season (\"2026 Season 4\"), so a favourite survives into the next season.\r\n");
            foreach (string n in favNames) sb.Append(n).Append("\r\n");
            WriteFile("favourites.ini", sb.ToString());
            favStamp = File.GetLastWriteTimeUtc(P("favourites.ini"));
        }

        static bool ToggleFav(string id)
        {
            lock (gate)
            {
                LoadSeason(); LoadFavs();
                OfSeries s = series.Find(delegate (OfSeries x) { return x.Id == id; });
                if (s == null) return false;
                int i = favNames.FindIndex(delegate (string n) { return OfficialCore.Norm(n) == OfficialCore.Norm(s.Short); });
                if (i >= 0) { favNames.RemoveAt(i); Log.W("official: star removed from " + s.Short); }
                else { favNames.Insert(0, s.Short); Log.W("official: starred " + s.Short); }
                SaveFavs(); dirty = true; snapJson = "";
                return true;
            }
        }

        static HashSet<string> FavKeys()
        {
            HashSet<string> k = new HashSet<string>();
            foreach (string n in favNames) k.Add(OfficialCore.Norm(n));
            return k;
        }

        // one log line at start-up and whenever it changes, so the lead can check it names his real series (PLAN 9 C1)
        static string mineLogged;
        // his series for this build (RaceJson's "his": the one flag HOME may trust; "mine" also means "a car he has driven")
        static HashSet<string> curHis = new HashSet<string>();
        static void LogMine(HashSet<string> mine)
        {
            List<string> names = new List<string>(); HashSet<string> left = new HashSet<string>(mine);
            foreach (OfSeries s in series) if (left.Remove(s.Key)) names.Add(s.Short);
            foreach (string n in favNames) { string k = OfficialCore.Norm(OfficialCore.ShortName(n)); if (left.Remove(k)) names.Add(n + " (favourite, not in this schedule)"); }
            foreach (string k in left) names.Add(k);
            names.Sort(StringComparer.OrdinalIgnoreCase);
            string line = names.Count > 0 ? string.Join(", ", names.ToArray()) : "none found in his last 10 races; HOME counts down to the next race he has a car and track for";
            if (line == mineLogged) return;
            mineLogged = line;
            Log.W("official: Peter's series: " + line);
        }

        // data\official\mine.txt: the series keys found in his races, kept, so they survive the season change (the new schedule's
        // weeks hold none of last season's races, so nothing would match until he races again). One key per line.
        static HashSet<string> savedMine = new HashSet<string>(); static DateTime mineStamp = DateTime.MinValue;
        static void LoadMine()
        {
            string f = P("mine.txt");
            DateTime st = File.Exists(f) ? File.GetLastWriteTimeUtc(f) : DateTime.MinValue;
            if (st == mineStamp) return;
            mineStamp = st; HashSet<string> k = new HashSet<string>();
            try { if (st != DateTime.MinValue) foreach (string raw in File.ReadAllLines(f, Encoding.UTF8)) { string l = raw.Trim(); if (l.Length > 0 && !l.StartsWith(";")) k.Add(l); } }
            catch { }
            savedMine = k; dirty = true;
        }
        static void SaveMine(HashSet<string> found)
        {
            if (found.Count == 0) return;                       // nothing new: keep what was found before
            HashSet<string> all = new HashSet<string>(savedMine); all.UnionWith(found);
            if (all.SetEquals(savedMine)) return;
            List<string> l = new List<string>(all); l.Sort(StringComparer.Ordinal);
            try { WriteFile("mine.txt", "; his series, found in his own races (HOME's next race); one key per line\r\n" + string.Join("\r\n", l.ToArray()) + "\r\n"); savedMine = all; mineStamp = File.GetLastWriteTimeUtc(P("mine.txt")); }
            catch (Exception ex) { Log.W("official: mine.txt: " + ex.Message); }
        }

        // ---- career cache: licence and the cars he drives (read only) ----
        static void LoadCareer()
        {
            string f = Path.Combine(rootDir, @"dash\career-cache.tsv");
            DateTime st = File.Exists(f) ? File.GetLastWriteTimeUtc(f) : DateTime.MinValue;
            if (st == careerStamp) return;
            careerStamp = st;
            HashSet<string> cars = new HashSet<string>();
            string lic = "", licRoad = "", licOval = "", licDirt = "";
            long licWhen = 0, licRoadWhen = 0, licOvalWhen = 0, licDirtWhen = 0;
            List<OfficialCore.SessionHint> hints = new List<OfficialCore.SessionHint>();
            try
            {
                if (st != DateTime.MinValue)
                    using (FileStream fs = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (StreamReader sr = new StreamReader(fs, Encoding.UTF8))
                    {
                        string line;
                        while ((line = sr.ReadLine()) != null)
                        {
                            string[] p = line.Split('\t'); if (p.Length < 13) continue;
                            double secs; long ticks; int ir;
                            if (!double.TryParse(p[2], NumberStyles.Float, Inv, out secs) || secs < 30 || !long.TryParse(p[1], out ticks)) continue;
                            if (p[6].Trim().Length > 0) cars.Add(OfficialCore.Norm(p[6]));
                            OfficialCore.SessionHint h = new OfficialCore.SessionHint();
                            h.When = new DateTime(ticks, DateTimeKind.Utc);
                            long st0; if (p.Length >= 20 && p[12] == "2" && long.TryParse(p[18], out st0) && st0 > 0) h.When = new DateTime(st0, DateTimeKind.Utc);   // format 2 knows when the session began
                            h.Car = p[6].Trim();
                            h.Track = p[7].Trim();
                            h.Series = "";
                            // W3-3: a rated race (the event or the session says race; iRating above the 1 that AI races and test drives carry)
                            // can name his series by car, track and week; an AI race in the same car says nothing about his series
                            string kind = p[8] + " " + (p.Length >= 20 ? p[19] : "");
                            int irr;
                            h.Race = int.TryParse(p[5], out irr) && irr > 1 && Regex.IsMatch(kind, "race", RegexOptions.IgnoreCase) && !Regex.IsMatch(kind, "qual|prac|test", RegexOptions.IgnoreCase);
                            hints.Add(h);
                            // Track each licence discipline separately so a Dirt/Oval session never overwrites his Road class (e.g. Sports Car C 2.14).
                            if (int.TryParse(p[5], out ir) && ir > 1 && p[11].Trim().Length > 0)
                            {
                                string lv = p[11].Trim();
                                if (ticks > licWhen) { licWhen = ticks; lic = lv; }
                                string disc = OfficialCore.SessionDiscipline(h.Car, h.Track, p[0]);
                                if (disc == "dirt") { if (ticks > licDirtWhen) { licDirtWhen = ticks; licDirt = lv; } }
                                else if (disc == "oval") { if (ticks > licOvalWhen) { licOvalWhen = ticks; licOval = lv; } }
                                else { if (ticks > licRoadWhen) { licRoadWhen = ticks; licRoad = lv; } }
                            }
                        }
                    }
            }
            catch (Exception ex) { Log.W("official: career cache: " + ex.Message); }
            familiar = cars; careerLic = lic; careerLicRoad = licRoad; careerLicOval = licOval; careerLicDirt = licDirt; careerSessions = hints;
        }

        // ---- what is installed ----
        static string IRacingDir()
        {
            string p = Pv("iracing");
            if (p.Length > 0 && Directory.Exists(p)) return p;
            string x86 = Environment.GetEnvironmentVariable("ProgramFiles(x86)");
            return Path.Combine(string.IsNullOrEmpty(x86) ? @"C:\Program Files (x86)" : x86, "iRacing");
        }

        static void BuildOwned()
        {
            string ir = IRacingDir(), cars = Path.Combine(ir, "cars"), tracks = Path.Combine(ir, "tracks");
            List<string> carPaths = new List<string>(), trackDirs = new List<string>();
            try
            {
                if (Directory.Exists(cars))
                    foreach (string f in Directory.GetFiles(cars, "*.dat", SearchOption.AllDirectories))
                    {
                        string rel = f.Substring(cars.Length + 1); rel = rel.Substring(0, rel.Length - 4);
                        string[] seg = rel.Split('\\');
                        if (seg.Length >= 2 && seg[seg.Length - 1] == seg[seg.Length - 2]) rel = string.Join("\\", seg, 0, seg.Length - 1);   // cars\x\y\y.dat is car "x\y"
                        if (rel.IndexOf('\\') < 0 && rel == "cars") continue;
                        if (!carPaths.Contains(rel)) carPaths.Add(rel);
                    }
                if (Directory.Exists(tracks)) foreach (string d in Directory.GetDirectories(tracks)) trackDirs.Add(Path.GetFileName(d));
            }
            catch (Exception ex) { Log.W("official: cannot list the iRacing folders: " + ex.Message); }
            // names iRacing itself gave his cars in his own sessions: telemetry file names start with the car folder
            Dictionary<string, string> learned = LearnCarNames();
            OfficialCore.OwnedMap o = OfficialCore.BuildOwned(carPaths, trackDirs, learned, null);
            ApplyUiCheck(o);
            lock (gate) { owned = o; ownedBuilt = DateTime.UtcNow; dirty = true; }      // swapped in under the lock; /home never waited for the walk
            try { WriteFile("owned.json", OwnedJson()); } catch { }
        }

        // owned-ui.json (irdeck "official scan owned"): what iRacing's own Set Car / Set Track lists said. It overrules the folders:
        // an installed car the list does not show as yours is dropped, one it shows is kept.
        static int uiChecked;
        static void ApplyUiCheck(OfficialCore.OwnedMap o)
        {
            uiChecked = 0;
            try
            {
                string f = P("owned-ui.json"); if (!File.Exists(f)) return;
                Dictionary<string, object> root = Ser().DeserializeObject(File.ReadAllText(f, Encoding.UTF8)) as Dictionary<string, object>;
                foreach (string kind in new string[] { "cars", "tracks" })
                {
                    Dictionary<string, object> d = root[kind] as Dictionary<string, object>; if (d == null) continue;
                    HashSet<string> keys = kind == "cars" ? o.CarKeys : o.TrackKeys;
                    foreach (KeyValuePair<string, object> kv in d)
                    {
                        string k = OfficialCore.Norm(kv.Key);
                        if (Convert.ToBoolean(kv.Value)) keys.Add(k); else keys.Remove(k);
                        uiChecked++;
                    }
                }
            }
            catch (Exception ex) { Log.W("official: owned-ui.json unreadable: " + ex.Message); }
        }

        static Dictionary<string, string> LearnCarNames()
        {
            Dictionary<string, string> d = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            try
            {
                string f = Path.Combine(rootDir, @"dash\career-cache.tsv");
                if (File.Exists(f))
                    using (FileStream fs = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (StreamReader sr = new StreamReader(fs, Encoding.UTF8))
                    {
                        string line;
                        while ((line = sr.ReadLine()) != null)
                        {
                            string[] p = line.Split('\t'); if (p.Length < 13) continue;
                            int u = p[0].IndexOf('_'); if (u <= 0 || p[6].Trim().Length == 0) continue;
                            d[p[0].Substring(0, u)] = p[6].Trim();
                        }
                    }
            }
            catch { }
            return d;
        }

        static string OwnedJson()
        {
            OfficialCore.OwnedMap o = owned; if (o == null) return "{\"ready\":false}";
            StringBuilder sb = new StringBuilder("{\"builtAt\":" + Json_.S(ownedBuilt.ToString("o", Inv)) + ",\"source\":\"the folders under iRacing\\\\cars and iRacing\\\\tracks\",\"cars\":" + o.CarFolders.Count + ",\"tracks\":" + o.TrackFolders.Count + ",\"checkedInIRacing\":" + uiChecked);
            Action<string, List<string>> arr = delegate (string k, List<string> l)
            {
                sb.Append(",\"" + k + "\":[");
                for (int i = 0; i < l.Count; i++) sb.Append(i > 0 ? "," : "").Append(Json_.S(l[i]));
                sb.Append("]");
            };
            List<string> cn = new List<string>(new SortedDictionary<string, int>(ToDict(o.CarNames)).Keys), tn = new List<string>(new SortedDictionary<string, int>(ToDict(o.TrackNames)).Keys);
            arr("carNames", cn); arr("trackNames", tn); arr("unknownCars", o.UnknownCars); arr("unknownTracks", o.UnknownTracks);
            return sb.Append("}").ToString();
        }
        static Dictionary<string, int> ToDict(List<string> l) { Dictionary<string, int> d = new Dictionary<string, int>(); foreach (string s in l) d[s] = 1; return d; }

        // ---------------------------------------------------------------- the answer
        static string Iso(DateTime utc) { return utc.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", Inv); }

        // W55: the start (UTC) of HIS race: the first race of his series at or after the evening hour (profile.ini evening=, 18 = 6 pm,
        // the hour the weekend lists start from), today's until 45 min after its start, then tomorrow's; MinValue = none.
        // Not simply HOME's next race: his GR86 series races every 30 min, so "60 min before the next one" would hold every job, fix,
        // deploy and test all day, every day. RigState.RaceSoon asks it every 30 s out of a session; Json(null) answers from the
        // minute's snapshot, so this rebuilds at most once a minute. The start may be in the past (up to 45 min): RaceSoon says "N min ago".
        static DateTime hisRaceUtc = DateTime.MinValue;
        public static DateTime HisRaceUtc()
        {
            if (!enabled) return DateTime.MinValue;
            Json(null);
            lock (gate) return hisRaceUtc;
        }
        public const int HisRaceAfterMin = 45;
        static DateTime HisEveningRace(DateTime nowUtc, DateTime today, int evening, TimeZoneInfo tz, OfficialCore.Query q, HashSet<string> his)
        {
            if (his.Count == 0) return DateTime.MinValue;
            for (int d = 0; d < 2; d++)
            {
                DateTime e = TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(today.AddDays(d).AddHours(evening), DateTimeKind.Unspecified), tz);
                DateTime end = TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(today.AddDays(d + 1), DateTimeKind.Unspecified), tz);
                if (end <= e) continue;
                foreach (OfRace r in OfficialCore.Upcoming(series, q, e, end, null))
                {
                    if (!OfficialCore.IsHisSeries(r.S, his)) continue;
                    if (nowUtc <= r.Utc.AddMinutes(HisRaceAfterMin)) return r.Utc;
                    break;       // today's has gone by more than 45 min: tomorrow's
                }
            }
            return DateTime.MinValue;
        }

        // nowOverride: ISO time for screenshots and tests; null = the real clock
        public static string Json(string nowOverride)
        {
            DateTime nowUtc = DateTime.UtcNow; bool fake = false;
            if (!string.IsNullOrEmpty(nowOverride))
            {
                DateTime t;
                if (DateTime.TryParse(nowOverride, Inv, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out t)) { nowUtc = t; fake = true; }
            }
            try
            {
                EnsureData();
                lock (gate)
                {
                    // rebuild when the minute changes so countdownSeconds does not freeze
                    DateTime clock = DateTime.UtcNow;
                    if (!fake && snapJson.Length > 0 && !dirty && clock.Year == snapNow.Year && clock.Month == snapNow.Month && clock.Day == snapNow.Day && clock.Hour == snapNow.Hour && clock.Minute == snapNow.Minute) return snapJson;
                    string j = Build(nowUtc, fake);
                    if (!fake)
                    {
                        snapJson = j; snapNow = DateTime.UtcNow; dirty = false;
                        if ((DateTime.UtcNow - snapBuilt).TotalMinutes >= 30 || snapBuilt == DateTime.MinValue) { snapBuilt = DateTime.UtcNow; try { WriteFile("schedule.json", j); } catch { } }
                    }
                    return j;
                }
            }
            catch (Exception ex) { Log.W("official json: " + ex.Message + " " + ex.StackTrace); return "{\"ready\":false}"; }
        }

        sealed class Row
        {
            public OfRace R; public int N; public bool Fav, Fam; public OfPattern Pat; public string Car = ""; public int CarCount;
        }

        static string LicWord(string l) { return l == "R" ? "Rookie" : l == "P" ? "Pro" : "Class " + l; }

        // the end of the season: the end of the last week of any series (week 13 included); MinValue = no schedule
        static DateTime SeasonEnd() { DateTime end = DateTime.MinValue; foreach (OfSeries s in series) foreach (OfWeek w in s.Weeks) if (w.Start.AddDays(7) > end) end = w.Start.AddDays(7); return end; }
        static bool OverAt(DateTime nowUtc) { DateTime end = SeasonEnd(); return end != DateTime.MinValue && nowUtc >= end; }
        // W49: the last week has gone (HOME's SEASON OVER, the deck's NEW SEASON, the Doctor's SCHEDULE OLD)
        public static bool SeasonOver() { if (!enabled) return false; lock (gate) { LoadSeason(); return OverAt(DateTime.UtcNow); } }

        // W49 (item 6): a renamed series ("Toyota GR86 Cup by SIMAGIC" -> "Toyota GR86 Cup") matches no key in mine.txt. When none of his
        // saved keys is in this schedule, the one-car series whose car is his car counts as his: his car = the one car of his saved series
        // in a kept season, else the car of his newest rated race. Fixed and open both there: the open one. "" = none or not one.
        static string renamedLogged = "";
        static string RenamedSeries()
        {
            if (savedMine.Count == 0) return "";
            foreach (OfSeries s in series) if (OfficialCore.IsHisSeries(s, savedMine)) return "";
            string car = "";
            foreach (List<OfSeries> l in KeptSeasons())
            {
                foreach (OfSeries s in l) if (s.Cars.Count == 1 && OfficialCore.IsHisSeries(s, savedMine)) { car = s.Cars[0]; break; }
                if (car.Length > 0) break;
            }
            if (car.Length == 0)
            {
                OfficialCore.SessionHint last = null;
                foreach (OfficialCore.SessionHint h in careerSessions) if (h.Race && h.Car.Length > 0 && (last == null || h.When > last.When)) last = h;
                if (last != null) car = last.Car;
            }
            if (car.Length == 0) return "";
            List<OfSeries> c = series.FindAll(delegate (OfSeries s) { return s.Cars.Count == 1 && OfficialCore.SameCar(s.Cars[0], car); });
            if (c.Count > 1) { List<OfSeries> open = c.FindAll(delegate (OfSeries s) { return s.Short.IndexOf("Fixed", StringComparison.OrdinalIgnoreCase) < 0; }); if (open.Count > 0) c = open; }
            if (c.Count != 1) return "";
            if (renamedLogged != c[0].Key) { renamedLogged = c[0].Key; Log.W("official: no saved series of his is in this schedule; " + c[0].Short + " counts as his (the one series for his " + car + ")"); }
            return c[0].Key;
        }

        static string Build(DateTime nowUtc, bool fake)
        {
            TimeZoneInfo tz = TimeZoneInfo.Local;
            DateTime nowLocal = TimeZoneInfo.ConvertTimeFromUtc(nowUtc, tz);
            DateTime today = nowLocal.Date;
            // this weekend only: on Sunday there is just today; on Saturday today and tomorrow; otherwise the coming Saturday and Sunday
            DateTime sat = today.DayOfWeek == DayOfWeek.Sunday ? today.AddDays(-1) : today.AddDays((int)DayOfWeek.Saturday - (int)today.DayOfWeek), sun = sat.AddDays(1);
            int evening; if (!int.TryParse(Pv("evening"), out evening) || evening < 0 || evening > 23) evening = 18;

            StringBuilder sb = new StringBuilder("{\"ready\":true");
            sb.Append(",\"now\":").Append(Json_.S(Iso(nowUtc))).Append(",\"fake\":").Append(fake ? "true" : "false");
            sb.Append(",\"tz\":").Append(Json_.S(tz.StandardName));
            if (series.Count == 0 || owned == null)
            {
                if (!fake) hisRaceUtc = DateTime.MinValue;
                sb.Append(",\"loaded\":false,\"msg\":").Append(Json_.S(series.Count == 0 ? "No schedule yet" : "Loading"));
                sb.Append(",\"days\":[],\"deck\":[],\"mine\":[],\"next\":null}");
                return sb.ToString();
            }

            string road = Pv("road").Length > 0 ? OfficialCore.LicLetter(Pv("road")) : OfficialCore.LicLetter(careerLicRoad.Length > 0 ? careerLicRoad : careerLic);
            string oval = Pv("oval").Length > 0 ? OfficialCore.LicLetter(Pv("oval")) : OfficialCore.LicLetter(careerLicOval);
            string dirt = Pv("dirt").Length > 0 ? OfficialCore.LicLetter(Pv("dirt")) : OfficialCore.LicLetter(careerLicDirt);
            bool ovalKnown = Pv("oval").Length > 0 || careerLicOval.Length > 0;
            bool dirtKnown = Pv("dirt").Length > 0 || careerLicDirt.Length > 0;
            if (oval.Length == 0) oval = "R";
            if (dirt.Length == 0) dirt = "R";                       // not known: assume Rookie (shows only series a Rookie can enter)
            OfficialCore.Query q = new OfficialCore.Query(); q.Owned = owned; q.RoadLic = road; q.OvalLic = oval; q.DirtLic = dirt; q.Favs = FavKeys();
            HashSet<string> his = OfficialCore.HisSeriesKeys(favNames, careerSessions, nowUtc);
            // W3-3: HIS series = the favourites and the series of his last 10 races (car + track + week, officialcore SeriesOfRaces).
            // It picks HOME's next race and sorts his series first; the day and deck lists keep filtering on the favourites alone,
            // as before, so the OFFICIAL deck screen does not shrink to one series by surprise.
            HashSet<string> hisAll = new HashSet<string>(his);
            HashSet<string> found = OfficialCore.SeriesOfRaces(series, careerSessions, 10, savedMine);     // W49: a two-series week keeps his one
            hisAll.UnionWith(found); hisAll.UnionWith(savedMine);       // mine.txt: the ones found before (they outlive a season change)
            string renamed = RenamedSeries(); if (renamed.Length > 0) hisAll.Add(renamed);      // W49: his series under a new name
            if (!fake) { SaveMine(found); LogMine(hisAll); }            // a test's pretend clock never writes or logs
            curHis = hisAll;

            DateTime lastDayEnd = TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(sun.AddDays(1), DateTimeKind.Unspecified), tz);
            DateTime to = nowUtc.AddDays(8) > lastDayEnd ? nowUtc.AddDays(8) : lastDayEnd;
            OfficialCore.Why why = new OfficialCore.Why();
            List<OfRace> races = OfficialCore.Upcoming(series, q, nowUtc, to, why);

            // one entry per series (and day): the first start after `from`, how many more that day, how it repeats
            Dictionary<string, OfPattern> pats = new Dictionary<string, OfPattern>();
            Func<OfSeries, OfPattern> pat = delegate (OfSeries s) { OfPattern p; if (!pats.TryGetValue(s.Id, out p)) { p = OfficialCore.ParsePattern(s.Freq); pats[s.Id] = p; } return p; };
            Func<OfSeries, bool> isFam = delegate (OfSeries s) { foreach (string c in s.Cars) if (familiar.Contains(OfficialCore.Norm(c))) return true; return OfficialCore.IsHisSeries(s, hisAll); };

            List<List<Row>> dayRows = new List<List<Row>>();
            List<DateTime> dayDates = new List<DateTime>(); List<string> dayKeys = new List<string>(), dayLabels = new List<string>();
            dayDates.Add(today); dayKeys.Add("today"); dayLabels.Add("Today");
            if (sat > today) { dayDates.Add(sat); dayKeys.Add("saturday"); dayLabels.Add("Saturday"); }
            if (sun > today) { dayDates.Add(sun); dayKeys.Add("sunday"); dayLabels.Add("Sunday"); }
            if (today == sat) { dayLabels[0] = "Today"; }
            for (int di = 0; di < dayDates.Count; di++)
            {
                DateTime ds = TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(dayDates[di], DateTimeKind.Unspecified), tz), de = TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(dayDates[di].AddDays(1), DateTimeKind.Unspecified), tz);
                DateTime from = di == 0 ? nowUtc : ds.AddHours(evening);       // later days start from the evening hour: every series races all day
                if (di > 0 && from < ds) from = ds;
                Dictionary<string, Row> by = new Dictionary<string, Row>(); List<Row> rows = new List<Row>();
                foreach (OfRace r in races)
                {
                    if (r.Utc < ds || r.Utc >= de) continue;
                    if (his.Count > 0 && !OfficialCore.IsHisSeries(r.S, his)) continue;
                    Row row;
                    if (!by.TryGetValue(r.S.Id, out row)) { row = new Row(); row.R = null; by[r.S.Id] = row; rows.Add(row); }
                    if (r.Utc >= from) { if (row.R == null) row.R = r; row.N++; }
                }
                // nothing at/after the evening hour (a once-a-day series): use the day's first start
                foreach (OfRace r in races)
                {
                    if (r.Utc < ds || r.Utc >= de) continue;
                    if (his.Count > 0 && !OfficialCore.IsHisSeries(r.S, his)) continue;
                    Row row = by[r.S.Id];
                    if (row.R == null) { row.R = r; row.N = 1; }
                }
                rows.RemoveAll(delegate (Row x) { return x.R == null; });
                foreach (Row x in rows)
                {
                    x.Fav = q.Favs.Contains(x.R.S.Key); x.Fam = isFam(x.R.S); x.Pat = pat(x.R.S);
                    List<string> mine = OfficialCore.OwnedCarsOf(x.R.S, x.R.W, owned);
                    x.CarCount = mine.Count; x.Car = mine.Count > 0 ? mine[0] : "";
                    foreach (string c in mine) if (familiar.Contains(OfficialCore.Norm(c))) { x.Car = c; break; }
                }
                rows.Sort(delegate (Row a, Row b)
                {
                    if (a.Fav != b.Fav) return a.Fav ? -1 : 1;
                    if (a.Fam != b.Fam) return a.Fam ? -1 : 1;
                    int c = a.R.Utc.CompareTo(b.R.Utc); if (c != 0) return c;
                    return string.Compare(a.R.S.Short, b.R.S.Short, StringComparison.OrdinalIgnoreCase);
                });
                dayRows.Add(rows);
            }

            // HOME's countdown (W3-3): the next race of his series; none coming = the next race he has a car and track for (PLAN 4.1)
            OfRace nextRace = null; bool nextMine = false;
            foreach (OfRace r in races) if (OfficialCore.IsHisSeries(r.S, hisAll)) { nextRace = r; nextMine = true; break; }
            DateTime hisRace = HisEveningRace(nowUtc, today, evening, tz, q, hisAll);      // W55: RigState.RaceSoon and tests\guard.ps1
            if (!fake) hisRaceUtc = hisRace;
            if (nextRace == null && races.Count > 0) nextRace = races[0];

            bool weekend = (nowLocal.DayOfWeek == DayOfWeek.Friday && nowLocal.Hour >= 17) || nowLocal.DayOfWeek == DayOfWeek.Saturday || nowLocal.DayOfWeek == DayOfWeek.Sunday;
            DateTime end = SeasonEnd();
            bool endsSoon = end != DateTime.MinValue && nowUtc >= end;
            // W49 (findings-pass-39 items 2-5): why HOME has no race of his to count down to. over = the season has gone; race = his next race
            // is in "next"; track = a week of his series at a track he does not own (statusTrack); off = no race of his this week (the off
            // week); other = none of his series is known and "next" is just the soonest race he can enter (a plain NEXT row, never the hero)
            string status = endsSoon ? "over" : nextMine ? "race" : "", statusTrack = "";
            if (status.Length == 0)
            {
                DateTime firstWeek = DateTime.MaxValue;
                foreach (OfSeries s in series)
                {
                    if (!OfficialCore.IsHisSeries(s, hisAll)) continue;
                    foreach (OfWeek w in s.Weeks)
                        if (w.Start.AddDays(7) > nowUtc && w.Start < to && w.Start < firstWeek && OfficialCore.Blocked(s, w, q) == "track") { firstWeek = w.Start; statusTrack = w.Track; }
                }
                status = statusTrack.Length > 0 ? "track" : hisAll.Count > 0 || nextRace == null ? "off" : "other";
            }

            sb.Append(",\"loaded\":true,\"view\":").Append(Json_.S(weekend ? "weekend" : "today"));
            sb.Append(",\"asOfUtc\":").Append(Json_.S(Iso(fake ? nowUtc : (snapBuilt == DateTime.MinValue ? DateTime.UtcNow : snapBuilt))));
            sb.Append(",\"season\":{\"name\":").Append(Json_.S(seasonName)).Append(",\"ends\":").Append(Json_.S(end == DateTime.MinValue ? "" : end.ToString("yyyy-MM-dd", Inv))).Append(",\"over\":").Append(endsSoon ? "true" : "false")
              .Append(",\"source\":").Append(Json_.S("iRacing's published season schedule")).Append(",\"loadedUtc\":").Append(Json_.S(seasonImported == DateTime.MinValue ? "" : Iso(seasonImported))).Append("}");
            sb.Append(",\"licence\":{\"road\":").Append(Json_.S(road)).Append(",\"oval\":").Append(Json_.S(oval)).Append(",\"dirt\":").Append(Json_.S(dirt)).Append(",\"ovalKnown\":").Append(ovalKnown ? "true" : "false").Append(",\"dirtKnown\":").Append(dirtKnown ? "true" : "false").Append("}");
            sb.Append(",\"owned\":{\"cars\":").Append(owned.CarFolders.Count).Append(",\"tracks\":").Append(owned.TrackFolders.Count).Append(",\"unknownCars\":").Append(owned.UnknownCars.Count).Append(",\"unknownTracks\":").Append(owned.UnknownTracks.Count).Append("}");
            sb.Append(",\"left\":{\"series\":").Append(why.Total).Append(",\"noTimes\":").Append(why.NoTimes).Append(",\"noCar\":").Append(why.NoCar).Append(",\"noTrack\":").Append(why.NoTrack).Append(",\"licence\":").Append(why.Licence).Append("}");
            sb.Append(",\"favCount\":").Append(favNames.Count).Append(",\"open\":").Append(DateTime.UtcNow < openUntil ? "true" : "false");
            List<string> mineKeys = new List<string>(hisAll); mineKeys.Sort(StringComparer.Ordinal);
            sb.Append(",\"mine\":[");
            for (int i = 0; i < mineKeys.Count; i++) sb.Append(i > 0 ? "," : "").Append(Json_.S(mineKeys[i]));
            sb.Append("],\"nextMine\":").Append(nextMine ? "true" : "false");
            // pdf: the season PDF found on this PC while the season is over (HOME: NEW SEASON - LOAD), "" = none
            sb.Append(",\"status\":").Append(Json_.S(status)).Append(",\"statusTrack\":").Append(Json_.S(statusTrack)).Append(",\"pdf\":").Append(Json_.S(endsSoon ? NewestSeasonPdf() : ""));
            sb.Append(",\"next\":").Append(nextRace == null ? "null" : RaceJson(nextRace, null, q, pat(nextRace.S), owned, isFam, 0, nowUtc, tz));
            // W55: his evening race (see HisRaceUtc); inSec < 0 = it started that long ago. tests\guard.ps1 reads it.
            sb.Append(",\"hisRace\":").Append(hisRace == DateTime.MinValue ? "null" : "{\"t\":" + Json_.S(Iso(hisRace)) + ",\"inSec\":" + ((long)Math.Floor((hisRace - nowUtc).TotalSeconds)).ToString(Inv) + "}");
            // special events from today to three weeks ahead (dates only)
            List<Special> soon = specials.FindAll(delegate (Special s) { return s.To >= today && s.From <= today.AddDays(21) && (s.Track.Length == 0 || OfficialCore.OwnsTrack(owned, s.Track)); });   // only ones at tracks he owns
            soon.Sort(delegate (Special a, Special b) { bool oa = OfficialCore.OwnsTrack(owned, a.Track), ob = OfficialCore.OwnsTrack(owned, b.Track); if (oa != ob) return oa ? -1 : 1; return a.From.CompareTo(b.From); });
            sb.Append(",\"events\":[");
            for (int i = 0; i < soon.Count; i++)
            {
                Special s = soon[i]; if (i > 0) sb.Append(',');
                string when = s.From.Date == s.To.Date ? s.From.ToString("d MMM", Inv) : (s.From.Month == s.To.Month ? s.From.Day + "-" + s.To.ToString("d MMM", Inv) : s.From.ToString("d MMM", Inv) + " - " + s.To.ToString("d MMM", Inv));
                sb.Append("{\"name\":" + Json_.S(s.Name) + ",\"when\":" + Json_.S(when) + ",\"car\":" + Json_.S(s.Car) + ",\"track\":" + Json_.S(TinyTrack(s.Track)) + ",\"ownsTrack\":" + (s.Track.Length == 0 || OfficialCore.OwnsTrack(owned, s.Track) ? "true" : "false") + "}");
            }
            sb.Append("]");
            sb.Append(",\"days\":[");
            for (int di = 0; di < dayRows.Count; di++)
            {
                if (di > 0) sb.Append(',');
                sb.Append("{\"key\":").Append(Json_.S(dayKeys[di])).Append(",\"label\":").Append(Json_.S(dayLabels[di]))
                  .Append(",\"date\":").Append(Json_.S(dayDates[di].ToString("dddd d MMMM", Inv))).Append(",\"total\":").Append(dayRows[di].Count).Append(",\"rows\":[");
                int k = 0;
                foreach (Row x in dayRows[di]) { if (k >= 14) break; if (k++ > 0) sb.Append(','); sb.Append(RaceJson(x.R, x, q, x.Pat, owned, isFam, x.N, nowUtc, tz)); }
                sb.Append("]}");
            }
            sb.Append("]");

            // the OFFICIAL deck screen: every enterable series once, with its next start in the coming week
            sb.Append(",\"deck\":[");
            Dictionary<string, bool> seen = new Dictionary<string, bool>(); List<OfRace> first = new List<OfRace>();
            foreach (OfRace r in races) { if (his.Count > 0 && !OfficialCore.IsHisSeries(r.S, his)) continue; if (seen.ContainsKey(r.S.Id)) continue; seen[r.S.Id] = true; first.Add(r); }
            first.Sort(delegate (OfRace a, OfRace b)
            {
                bool fa = q.Favs.Contains(a.S.Key), fb = q.Favs.Contains(b.S.Key);
                if (fa != fb) return fa ? -1 : 1;
                bool ma = isFam(a.S), mb = isFam(b.S);
                if (ma != mb) return ma ? -1 : 1;
                return a.Utc.CompareTo(b.Utc);
            });
            for (int i = 0; i < first.Count && i < 40; i++) { if (i > 0) sb.Append(','); sb.Append(RaceJson(first[i], null, q, pat(first[i].S), owned, isFam, 0, nowUtc, tz)); }
            sb.Append("],\"deckTotal\":").Append(first.Count).Append("}");
            return sb.ToString();
        }

        // row fields: id, series, tiny, fav, mine, t (UTC ISO), est, more, pattern, every, car, carShort, carsOwned,
        // track, trackShort, layout, len, lic, licName, week, ownedCar, ownedTrack, localStart (yyyy-MM-dd HH:mm local), countdownSeconds (>=0), cadence
        static string RaceJson(OfRace r, Row row, OfficialCore.Query q, OfPattern p, OfficialCore.OwnedMap o, Func<OfSeries, bool> isFam, int n, DateTime nowUtc, TimeZoneInfo tz)
        {
            List<string> mine = OfficialCore.OwnedCarsOf(r.S, r.W, o);
            string car = row != null && row.Car.Length > 0 ? row.Car : (mine.Count > 0 ? mine[0] : "");
            foreach (string c in mine) if (familiar.Contains(OfficialCore.Norm(c))) { car = c; break; }
            bool fav = q.Favs.Contains(r.S.Key);
            bool ownedCar = mine.Count > 0;
            bool ownedTrack = OfficialCore.OwnsTrack(o, r.W.Track);
            int cd = OfficialCore.CountdownSeconds(r.Utc, nowUtc, tz);
            return "{\"id\":" + Json_.S(r.S.Id) + ",\"series\":" + Json_.S(r.S.Short) + ",\"tiny\":" + Json_.S(TinySeries(r.S.Short)) + ",\"fav\":" + (fav ? "true" : "false") + ",\"mine\":" + (isFam(r.S) ? "true" : "false") + ",\"his\":" + (OfficialCore.IsHisSeries(r.S, curHis) ? "true" : "false") +
                   ",\"t\":" + Json_.S(Iso(r.Utc)) + ",\"est\":" + (r.Est ? "true" : "false") + ",\"more\":" + Math.Max(0, n - 1) + ",\"pattern\":" + Json_.S(OfficialCore.PatternShort(p)) + ",\"every\":" + Json_.S(OfficialCore.PatternTiny(p)) +
                   ",\"car\":" + Json_.S(car) + ",\"carShort\":" + Json_.S(TinyCar(car)) + ",\"carsOwned\":" + mine.Count +
                   ",\"track\":" + Json_.S(r.W.Track) + ",\"trackShort\":" + Json_.S(TinyTrack(r.W.Track)) + ",\"layout\":" + Json_.S(r.W.Layout) +
                   ",\"len\":" + Json_.S(r.W.Length) + ",\"lic\":" + Json_.S(r.S.Lic) + ",\"licName\":" + Json_.S(LicWord(r.S.Lic)) + ",\"week\":" + r.W.N +
                   ",\"ownedCar\":" + (ownedCar ? "true" : "false") + ",\"ownedTrack\":" + (ownedTrack ? "true" : "false") +
                   ",\"localStart\":" + Json_.S(OfficialCore.LocalStart(r.Utc, tz)) + ",\"countdownSeconds\":" + cd + ",\"cadence\":" + Json_.S(p != null && p.Ok ? OfficialCore.PatternShort(p) : "") + "}";
        }

        // ---- short names for the small deck keys ----
        static readonly string[] Brands = { "Chevrolet", "Ford", "Toyota", "Porsche", "Ferrari", "Mercedes-AMG", "Audi", "McLaren", "Lamborghini", "Aston Martin", "Acura", "Cadillac", "Dallara", "Honda", "Hyundai",
            "Global Mazda", "Mazda", "Nissan", "Subaru", "Volkswagen", "Lotus", "Pontiac", "Radical", "Renault", "Ruf", "Skip Barber", "Williams", "Ligier", "Kia", "BMW", "Supercars", "NASCAR" };
        static readonly string[] TrackTail = { "International", "Raceway", "Circuit", "Speedway", "Motorsports", "Motorsport", "Park", "Motor", "Racing" };

        static string TinyCar(string full)
        {
            string s = Regex.Replace(full ?? "", @"\s*\([^)]*\)", "").Trim();
            foreach (string b in Brands) if (s.StartsWith(b + " ", StringComparison.OrdinalIgnoreCase) && s.Length - b.Length - 1 >= 4) { s = s.Substring(b.Length + 1); break; }
            return s;
        }
        static string TinyTrack(string full)
        {
            List<string> words = new List<string>((full ?? "").Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries));
            while (words.Count > 1 && Array.Exists(TrackTail, delegate (string t) { return t.Equals(words[words.Count - 1], StringComparison.OrdinalIgnoreCase); })) words.RemoveAt(words.Count - 1);
            return string.Join(" ", words.ToArray());
        }
        static string TinySeries(string full)
        {
            string s = Regex.Replace(full ?? "", @"\s+by\s+.*$", "");
            s = Regex.Replace(s, @"\b(Series|Challenge|Cup)\b", "$1");
            return s.Trim();
        }

        // W46-C: the series as a label on REVIEW, RACES and HOME: the deck's short name (no "by SIMAGIC"), no brand in front, at most three
        // words, in caps. "Toyota GR86 Cup by SIMAGIC" -> GR86 CUP, "Global Mazda MX-5 Fanatec Cup" -> MX-5 FANATEC CUP
        public static string SeriesLabel(string full)
        {
            string s = TinySeries(OfficialCore.ShortName(full));
            s = Regex.Replace(s, @"\s*-\s*Fixed$", "", RegexOptions.IgnoreCase).Trim();
            foreach (string b in Brands) if (s.StartsWith(b + " ", StringComparison.OrdinalIgnoreCase) && s.Length - b.Length - 1 >= 4) { s = s.Substring(b.Length + 1); break; }
            string[] w = s.Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            if (w.Length > 3) { string[] k = new string[3]; Array.Copy(w, k, 3); w = k; }
            return string.Join(" ", w).ToUpperInvariant();
        }

        // W46-C: which series a race was, as a label. A session never names its series (WeekendInfo has a SeriesID, the season schedule
        // has none), so it is the schedule's one honest link (SeriesOfRaces): the car, the track and the week. "" = no series or more than one.
        // W49 (items 7, 8): every kept season too (season-*.json: a race of last season keeps its label after an import); two series that
        // fit one race: the one in mine.txt (his) wins.
        internal static List<OfSeries> SeriesOverride;       // tests: the schedule to match against
        public static string SeriesLabelFor(string car, string track, DateTime utc) { return SeriesPick(car, track, utc, SeriesLabel); }
        // W58: the same series as YouTube writes it: the schedule's full name without the sponsor ("Toyota GR86 Cup by SIMAGIC" -> "Toyota GR86 Cup")
        public static string SeriesFullFor(string car, string track, DateTime utc) { return SeriesPick(car, track, utc, SeriesFull); }
        public static string SeriesFull(string full) { return Regex.Replace(full ?? "", @"(?i)\s+(?:presented\s+)?by\s+.*$", "").Trim(); }
        static string SeriesPick(string car, string track, DateTime utc, Func<string, string> name)
        {
            try
            {
                List<List<OfSeries>> seasons = new List<List<OfSeries>>(); HashSet<string> his = new HashSet<string>();
                if (string.IsNullOrEmpty(dir) && SeriesOverride == null) return "";
                lock (gate)
                {
                    if (!string.IsNullOrEmpty(dir)) { LoadSeason(); LoadMine(); his.UnionWith(savedMine); his.UnionWith(curHis); }
                    seasons.Add(SeriesOverride ?? series);
                    seasons.AddRange(KeptSeasons());
                }
                OfficialCore.SessionHint h = new OfficialCore.SessionHint(); h.When = utc; h.Car = car ?? ""; h.Track = track ?? ""; h.Race = true;
                OfficialCore.SessionHint[] one = new OfficialCore.SessionHint[] { h };
                List<OfSeries> fit = new List<OfSeries>();
                foreach (List<OfSeries> all in seasons)
                {
                    HashSet<string> keys = OfficialCore.SeriesOfRaces(all, one, 1);
                    foreach (OfSeries s in all) if (keys.Contains(s.Key)) fit.Add(s);
                }
                string label = OneLabel(fit, name);
                if (label == null) label = OneLabel(fit.FindAll(delegate (OfSeries s) { return OfficialCore.IsHisSeries(s, his); }), name);
                return label ?? "";
            }
            catch (Exception ex) { Log.W("official: series of a race: " + ex.Message); }
            return "";
        }
        // the one label these series share; null = none, or more than one (the same series in two kept files is one label)
        static string OneLabel(List<OfSeries> l, Func<string, string> name)
        {
            string label = null;
            foreach (OfSeries s in l) { string x = name(s.Name); if (label == null) label = x; else if (label != x) return null; }
            return label;
        }
    }
}
