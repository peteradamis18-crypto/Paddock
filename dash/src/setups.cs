// Setup Vault & Automatic .ibt Setup-Diff Engine (dash\src\setups.cs):
//   GET /api/setups                       -> vault of .sto setups grouped by car + tags + active car setup summary
//   GET /api/setups/diff?id=...&ref=...   -> automatic CarSetup YAML extraction & zero-noise diff from .ibt headers (<5 ms)
//   GET /api/do?c=setup&a=tag:<rel>|<tag> -> toggles/clears Quali, Race, Wet, Favorite tags persisted in dash\setup-tags.json
// C# 5 syntax only (Windows csc.exe).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class Setups
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object tagGate = new object();
        static string setupsDir = "";
        static string tagsPath = "";
        static Dictionary<string, List<string>> tagMap;

        static readonly string[] KnownTags = { "Quali", "Race", "Wet", "Favorite" };

        static readonly HashSet<string> NoisyKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "UpdateCount", "LastHotPressure", "HotPressure",
            "LastTempsOMI", "LastTempsIMO", "LastTemps",
            "TireTemperaturesOMI", "TireTemperaturesIMO",
            "TreadRemaining", "TireSetsAvailable", "TireSetsUsed",
            "CornerWeight", "FenderHeight", "Stint"
        };

        static readonly Dictionary<string, string> CarDisplayNames = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            { "mx5 mx52016", "Global Mazda MX-5 Cup" },
            { "raygr22", "Ray FF1600" },
            { "toyotagr86", "Toyota GR86" },
            { "bmwz4gt3", "BMW Z4 GT3" },
            { "bmwm4gt3", "BMW M4 GT3" },
            { "bmwm4gt3evo", "BMW M4 GT3 EVO" },
            { "bmwm4gt4", "BMW M4 GT4" },
            { "bmwm4evogt4", "BMW M4 G82 GT4 EVO" },
            { "bmwm2csr", "BMW M2 CS Racing" },
            { "ferrari296gt3", "Ferrari 296 GT3" },
            { "ferrarievogt3", "Ferrari 488 GT3 Evo" },
            { "mercedesamgevogt3", "Mercedes-AMG GT3 2020" },
            { "porsche992rgt3", "Porsche 911 GT3 R (992)" },
            { "porsche992cup", "Porsche 911 GT3 Cup (992)" },
            { "lamborghinievogt3", "Lamborghini Huracan GT3 EVO" },
            { "audir8lmsevo2gt3", "Audi R8 LMS EVO II GT3" },
            { "mclaren720sgt3", "McLaren 720S GT3 EVO" },
            { "fordmustanggt3", "Ford Mustang GT3" },
            { "chevroletcorvettez06gt3r", "Chevrolet Corvette Z06 GT3.R" },
            { "acuransxevo22gt3", "Acura NSX GT3 EVO 22" },
            { "amvantageevogt3", "Aston Martin Vantage GT3 EVO" },
            { "formulair04", "FIA F4" },
            { "superformulalights324", "Super Formula Lights" },
            { "superformulasf23", "Super Formula SF23" },
            { "dallaraf3", "Dallara F3" },
            { "formulavee", "Formula Vee" },
            { "skmodified", "SK Modified" },
            { "streetstock", "Street Stock" },
            { "streetstock2", "Street Stock" },
            { "legends ford34c", "Legends Ford '34 Coupe" },
            { "latemodel2023", "Late Model Stock" },
            { "superlatemodel", "Super Late Model" },
            { "trucks silverado2019", "NASCAR Truck Chevrolet Silverado" },
            { "stockcars2 chevy", "ARCA Menards Chevrolet" },
            { "cadillacvseriesrgtp", "Cadillac V-Series.R GTP" },
            { "porsche963gtp", "Porsche 963 GTP" },
            { "ferrari499p", "Ferrari 499P" },
            { "acuraarx06gtp", "Acura ARX-06 GTP" },
            { "bmwlmdh", "BMW M Hybrid V8" },
            { "dallarap217", "Dallara P217 LMP2" },
            { "ligierjsp320", "Ligier JS P320" },
            { "hyundaielantracn7", "Hyundai Elantra N TC" },
            { "hondacivictyper", "Honda Civic Type R TCR" },
            { "audirs3lmsgen2", "Audi RS 3 LMS Gen2" },
            { "radicalsr10", "Radical SR10" }
        };

        public static void Init(string dashDir)
        {
            string od = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), @"OneDrive\Documents\iRacing\setups");
            string docs = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), @"iRacing\setups");
            setupsDir = Directory.Exists(od) ? od : docs;
            string baseDir = !string.IsNullOrEmpty(dashDir) ? dashDir : AppDomain.CurrentDomain.BaseDirectory;
            tagsPath = Path.Combine(baseDir, "setup-tags.json");
            EnsureTagsLoaded();
        }

        static void EnsureInit()
        {
            if (string.IsNullOrEmpty(setupsDir) || string.IsNullOrEmpty(tagsPath))
                Init(AppDomain.CurrentDomain.BaseDirectory);
        }

        public static bool Handles(string c)
        {
            return string.Equals(c, "setup", StringComparison.OrdinalIgnoreCase);
        }

        static string NormRel(string rel)
        {
            if (string.IsNullOrEmpty(rel)) return "";
            return rel.Trim().Replace('\\', '/').Trim('/');
        }

        static bool SafeRel(string rel)
        {
            if (string.IsNullOrEmpty(rel) || rel.Length > 300) return false;
            if (rel.IndexOf("..", StringComparison.Ordinal) >= 0) return false;
            if (rel.IndexOf(':') >= 0) return false;
            if (rel.StartsWith("/", StringComparison.Ordinal)) return false;
            return true;
        }

        static string CanonicalTag(string raw)
        {
            string t = (raw ?? "").Trim();
            foreach (string k in KnownTags)
                if (string.Equals(t, k, StringComparison.OrdinalIgnoreCase)) return k;
            if (Regex.IsMatch(t, "^[A-Za-z0-9 _-]{1,24}$")) return t;
            return "";
        }

        static void EnsureTagsLoaded()
        {
            lock (tagGate)
            {
                if (tagMap != null) return;
                tagMap = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
                try
                {
                    if (!string.IsNullOrEmpty(tagsPath) && File.Exists(tagsPath))
                    {
                        string raw = File.ReadAllText(tagsPath, Encoding.UTF8);
                        Dictionary<string, object> obj = new JavaScriptSerializer().DeserializeObject(raw) as Dictionary<string, object>;
                        if (obj != null)
                        {
                            foreach (KeyValuePair<string, object> kv in obj)
                            {
                                string rk = NormRel(kv.Key);
                                if (rk.Length == 0) continue;
                                object[] arr = kv.Value as object[];
                                if (arr == null) continue;
                                List<string> list = new List<string>();
                                foreach (object item in arr)
                                {
                                    string ct = CanonicalTag(Convert.ToString(item, Inv));
                                    if (ct.Length > 0 && !list.Contains(ct)) list.Add(ct);
                                }
                                if (list.Count > 0) tagMap[rk] = list;
                            }
                        }
                    }
                }
                catch (Exception ex) { Log.W("setups: load tags: " + ex.Message); }
            }
        }

        static void SaveTagsLocked()
        {
            if (string.IsNullOrEmpty(tagsPath)) return;
            try
            {
                StringBuilder sb = new StringBuilder("{");
                bool first = true;
                List<string> keys = new List<string>(tagMap.Keys);
                keys.Sort(StringComparer.OrdinalIgnoreCase);
                foreach (string k in keys)
                {
                    List<string> list = tagMap[k];
                    if (list == null || list.Count == 0) continue;
                    if (!first) sb.Append(',');
                    first = false;
                    sb.Append(Json_.S(k)).Append(":[");
                    for (int i = 0; i < list.Count; i++)
                    {
                        if (i > 0) sb.Append(',');
                        sb.Append(Json_.S(list[i]));
                    }
                    sb.Append(']');
                }
                sb.Append('}');
                string dir = Path.GetDirectoryName(tagsPath);
                if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir)) Directory.CreateDirectory(dir);
                string tmp = tagsPath + ".tmp";
                File.WriteAllText(tmp, sb.ToString(), new UTF8Encoding(false));
                if (File.Exists(tagsPath)) File.Delete(tagsPath);
                File.Move(tmp, tagsPath);
            }
            catch (Exception ex) { Log.W("setups: save tags: " + ex.Message); }
        }

        // GET /api/do?c=setup&a=tag:<relPath>|<tag>
        // Supports Quali, Race, Wet, Favorite (toggles), +<tag> (add), -<tag> (remove), or empty/"clear"/"none" (clear all).
        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            EnsureInit();
            EnsureTagsLoaded();
            a = (a ?? "").Trim();
            if (!a.StartsWith("tag:", StringComparison.OrdinalIgnoreCase)) return false;
            string payload = a.Substring(4);
            int bar = payload.LastIndexOf('|');
            if (bar <= 0) return false;
            string rel = NormRel(payload.Substring(0, bar));
            string rawTag = payload.Substring(bar + 1).Trim();
            if (!SafeRel(rel)) return false;

            lock (tagGate)
            {
                if (rawTag.Length == 0 || string.Equals(rawTag, "clear", StringComparison.OrdinalIgnoreCase) || string.Equals(rawTag, "none", StringComparison.OrdinalIgnoreCase))
                {
                    tagMap.Remove(rel);
                    SaveTagsLocked();
                    Log.W("setups: cleared tags for " + rel);
                    return true;
                }
                int mode = 0; // 0 = toggle, 1 = add, -1 = remove
                if (rawTag.StartsWith("+", StringComparison.Ordinal)) { mode = 1; rawTag = rawTag.Substring(1).Trim(); }
                else if (rawTag.StartsWith("-", StringComparison.Ordinal)) { mode = -1; rawTag = rawTag.Substring(1).Trim(); }
                string tag = CanonicalTag(rawTag);
                if (tag.Length == 0) return false;
                List<string> list;
                if (!tagMap.TryGetValue(rel, out list)) { list = new List<string>(); tagMap[rel] = list; }
                int idx = list.FindIndex(delegate (string x) { return string.Equals(x, tag, StringComparison.OrdinalIgnoreCase); });
                if (mode == -1) { if (idx >= 0) list.RemoveAt(idx); }
                else if (mode == 1) { if (idx < 0) list.Add(tag); }
                else { if (idx >= 0) list.RemoveAt(idx); else list.Add(tag); }
                if (list.Count == 0) tagMap.Remove(rel);
                SaveTagsLocked();
                Log.W("setups: tag " + tag + " updated for " + rel);
                return true;
            }
        }

        static List<string> TagsFor(string rel)
        {
            lock (tagGate)
            {
                List<string> list;
                if (tagMap != null && tagMap.TryGetValue(rel, out list)) return new List<string>(list);
                return new List<string>();
            }
        }

        static string PrettyCarName(string carFolder, string liveCarPath, string liveCarName)
        {
            if (!string.IsNullOrEmpty(liveCarPath) && !string.IsNullOrEmpty(liveCarName) &&
                string.Equals(carFolder, liveCarPath, StringComparison.OrdinalIgnoreCase))
                return liveCarName;
            string mapped;
            if (CarDisplayNames.TryGetValue(carFolder, out mapped)) return mapped;
            string spaced = (carFolder ?? "").Replace('_', ' ').Replace('-', ' ').Trim();
            if (spaced.Length == 0) return "General";
            string[] words = spaced.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < words.Length; i++)
            {
                if (i > 0) sb.Append(' ');
                string w = words[i];
                if (w.Length <= 3) sb.Append(w.ToUpperInvariant());
                else sb.Append(char.ToUpperInvariant(w[0])).Append(w.Substring(1));
            }
            return sb.ToString();
        }

        // ---------------- YAML CarSetup Parser ----------------
        sealed class SetupEntry
        {
            public string Key;      // e.g. Chassis.InCarDials.BrakePressureBias
            public string Group;    // e.g. Chassis / In-Car Dials
            public string Param;    // e.g. Brake Pressure Bias
            public string Value;    // e.g. 56.6%
        }

        sealed class ParsedSetup
        {
            public string File = "";
            public string Car = "";
            public string CarId = "";
            public string CarPath = "";
            public string Track = "";
            public string TrackId = "";
            public string SetupName = "";
            public bool FixedSetup;
            public bool Modified;
            public double TrackTempF = double.NaN;
            public readonly List<SetupEntry> Entries = new List<SetupEntry>();
            public readonly Dictionary<string, SetupEntry> ByKey = new Dictionary<string, SetupEntry>(StringComparer.OrdinalIgnoreCase);
        }

        static string CleanYamlVal(string v)
        {
            if (string.IsNullOrEmpty(v)) return "";
            // Fix UTF-8 degree sign (0xC2 0xB0) decoded as ISO-8859-1 in IbtFile
            v = v.Replace("\u00C2\u00B0", "\u00B0").Replace("\u00C2", "");
            return v.Trim().Trim('"').Trim();
        }

        static string SplitCamel(string name)
        {
            if (string.IsNullOrEmpty(name)) return "";
            StringBuilder sb = new StringBuilder(name.Length + 8);
            for (int i = 0; i < name.Length; i++)
            {
                char ch = name[i];
                if (i > 0 && char.IsUpper(ch))
                {
                    char prev = name[i - 1];
                    bool nextLower = i + 1 < name.Length && char.IsLower(name[i + 1]);
                    if (char.IsLower(prev) || char.IsDigit(prev) || (char.IsUpper(prev) && nextLower))
                        sb.Append(' ');
                }
                sb.Append(ch);
            }
            return sb.ToString().Replace("In Car", "In-Car").Replace("Arb", "ARB").Replace("Abs", "ABS").Replace("Tc ", "TC ");
        }

        static double ParseTempF(string raw)
        {
            if (string.IsNullOrEmpty(raw)) return double.NaN;
            Match m = Regex.Match(raw, @"(-?[0-9]+(?:\.[0-9]+)?)");
            double v;
            if (!m.Success || !double.TryParse(m.Groups[1].Value, NumberStyles.Float, Inv, out v)) return double.NaN;
            if (raw.IndexOf('F') >= 0 || raw.IndexOf('f') >= 0) return v;
            return v * 9.0 / 5.0 + 32.0;
        }

        sealed class IndentNode { public int Indent; public string Name; }

        static ParsedSetup ParseYamlSetup(string yaml, string fileName)
        {
            ParsedSetup ps = new ParsedSetup();
            ps.File = fileName ?? "";
            if (string.IsNullOrEmpty(yaml)) return ps;

            string meIdx = TrackMaps.YamlValue(yaml, "DriverCarIdx");
            string drvBlock = LapStore.DriverBlock(yaml, meIdx);
            if (drvBlock.Length > 0)
            {
                ps.Car = TrackMaps.YamlValue(drvBlock, "CarScreenName");
                if (ps.Car.Length == 0) ps.Car = TrackMaps.YamlValue(drvBlock, "CarScreenNameShort");
                ps.CarId = TrackMaps.YamlValue(drvBlock, "CarID");
                ps.CarPath = TrackMaps.YamlValue(drvBlock, "CarPath");
                if (ps.Car.Length == 0) ps.Car = ps.CarPath;
            }
            string trackDisp = TrackMaps.YamlValue(yaml, "TrackDisplayName");
            string trackCfg = TrackMaps.YamlValue(yaml, "TrackConfigName");
            if (trackDisp.Length == 0) trackDisp = TrackMaps.YamlValue(yaml, "TrackName");
            if (trackCfg.Length > 0 && trackDisp.IndexOf(trackCfg, StringComparison.OrdinalIgnoreCase) < 0)
                ps.Track = trackDisp + " - " + trackCfg;
            else
                ps.Track = trackDisp;
            ps.TrackId = TrackMaps.YamlValue(yaml, "TrackID");

            ps.SetupName = CleanYamlVal(TrackMaps.YamlValue(yaml, "DriverSetupName"));
            string loadType = TrackMaps.YamlValue(yaml, "DriverSetupLoadTypeName");
            string modStr = TrackMaps.YamlValue(yaml, "DriverSetupIsModified");
            ps.Modified = modStr == "1";
            ps.FixedSetup = string.Equals(loadType, "fixed", StringComparison.OrdinalIgnoreCase) ||
                            (!ps.Modified && ps.SetupName.IndexOf("fixed", StringComparison.OrdinalIgnoreCase) >= 0);

            string tempRaw = TrackMaps.YamlValue(yaml, "TrackSurfaceTemp");
            if (tempRaw.Length == 0) tempRaw = TrackMaps.YamlValue(yaml, "TrackSurfaceTempCrew");
            ps.TrackTempF = ParseTempF(tempRaw);

            // Locate CarSetup: block at column 0
            int start = -1;
            if (yaml.StartsWith("CarSetup:", StringComparison.Ordinal)) start = 0;
            else
            {
                int idx = yaml.IndexOf("\nCarSetup:", StringComparison.Ordinal);
                if (idx >= 0) start = idx + 1;
            }
            if (start < 0) return ps;

            List<IndentNode> stack = new List<IndentNode>();
            using (StringReader sr = new StringReader(yaml.Substring(start)))
            {
                string line = sr.ReadLine(); // consume "CarSetup:"
                while ((line = sr.ReadLine()) != null)
                {
                    if (line.Length == 0) continue;
                    string trimEnd = line.TrimEnd('\r', ' ', '\t');
                    if (trimEnd.Length == 0) continue;
                    if (trimEnd == "..." || trimEnd == "---") break;
                    int indent = 0;
                    while (indent < trimEnd.Length && (trimEnd[indent] == ' ' || trimEnd[indent] == '\t')) indent++;
                    if (indent == 0) break; // next top-level YAML section
                    string body = trimEnd.Substring(indent);
                    if (body.StartsWith("#", StringComparison.Ordinal)) continue;
                    if (body.StartsWith("- ", StringComparison.Ordinal)) { body = body.Substring(2).TrimStart(); indent += 2; }

                    int col = body.IndexOf(':');
                    if (col <= 0) continue;
                    string k = body.Substring(0, col).Trim();
                    string v = CleanYamlVal(body.Substring(col + 1));

                    while (stack.Count > 0 && stack[stack.Count - 1].Indent >= indent)
                        stack.RemoveAt(stack.Count - 1);

                    if (v.Length == 0)
                    {
                        IndentNode node = new IndentNode();
                        node.Indent = indent;
                        node.Name = k;
                        stack.Add(node);
                    }
                    else
                    {
                        if (NoisyKeys.Contains(k)) continue;
                        StringBuilder keySb = new StringBuilder();
                        StringBuilder grpSb = new StringBuilder();
                        for (int i = 0; i < stack.Count; i++)
                        {
                            if (i > 0) { keySb.Append('.'); grpSb.Append(" / "); }
                            keySb.Append(stack[i].Name);
                            grpSb.Append(SplitCamel(stack[i].Name));
                        }
                        if (keySb.Length > 0) keySb.Append('.');
                        keySb.Append(k);
                        string fullKey = keySb.ToString();
                        string grp = grpSb.Length > 0 ? grpSb.ToString() : "General";

                        SetupEntry e = new SetupEntry();
                        e.Key = fullKey;
                        e.Group = grp;
                        e.Param = SplitCamel(k);
                        e.Value = v;
                        if (!ps.ByKey.ContainsKey(fullKey))
                        {
                            ps.Entries.Add(e);
                            ps.ByKey[fullKey] = e;
                        }
                    }
                }
            }
            return ps;
        }

        // ---------------- Highlight Picker ----------------
        sealed class HighlightSpec
        {
            public string Label;
            public string[] Suffixes;
            public HighlightSpec(string label, params string[] suffixes) { Label = label; Suffixes = suffixes; }
        }

        static readonly HighlightSpec[] HighlightRules =
        {
            new HighlightSpec("Brake Bias", "BrakePressureBias", "FrontBrakeBias", "BrakeBias"),
            new HighlightSpec("LF Cold PSI", "LeftFront.ColdPressure", "LeftFront.StartingPressure"),
            new HighlightSpec("RF Cold PSI", "RightFront.ColdPressure", "RightFront.StartingPressure"),
            new HighlightSpec("LR Cold PSI", "LeftRear.ColdPressure", "LeftRear.StartingPressure"),
            new HighlightSpec("RR Cold PSI", "RightRear.ColdPressure", "RightRear.StartingPressure"),
            new HighlightSpec("Rear Wing", "Rear.WingSetting", "RearWingSetting", "WingSetting", "WingAngle", "SpoilerAngle"),
            new HighlightSpec("Front ARB", "Front.ArbBlades", "Front.ArbSetting", "FrontArb.AntiRollBarSize", "Front.ArbSize"),
            new HighlightSpec("Rear ARB", "Rear.ArbBlades", "Rear.ArbSetting", "RearArb.AntiRollBarSize", "Rear.ArbSize"),
            new HighlightSpec("Cross Weight", "CrossWeight"),
            new HighlightSpec("Front Ride Ht", "Front.RideHeight", "LeftFront.RideHeight"),
            new HighlightSpec("Rear Ride Ht", "Rear.RideHeight", "LeftRear.RideHeight"),
            new HighlightSpec("Fuel", "FuelLevel", "FuelFillTo"),
            new HighlightSpec("TC", "TractionControlSetting", "TcSetting", "TcGainSetting"),
            new HighlightSpec("ABS", "AbsSetting")
        };

        static SetupEntry FindMatch(ParsedSetup ps, string[] suffixes)
        {
            foreach (string suf in suffixes)
            {
                foreach (SetupEntry e in ps.Entries)
                {
                    if (e.Key.EndsWith(suf, StringComparison.OrdinalIgnoreCase))
                    {
                        int prefixLen = e.Key.Length - suf.Length;
                        if (prefixLen == 0 || e.Key[prefixLen - 1] == '.') return e;
                    }
                }
            }
            return null;
        }

        static void AppendHighlights(StringBuilder sb, ParsedSetup ps, HashSet<string> changedKeys)
        {
            sb.Append('[');
            int count = 0;
            foreach (HighlightSpec spec in HighlightRules)
            {
                if (count >= 8) break;
                SetupEntry e = FindMatch(ps, spec.Suffixes);
                if (e == null) continue;
                if (count > 0) sb.Append(',');
                bool chg = changedKeys != null && changedKeys.Contains(e.Key);
                string dispVal = e.Value;
                if (spec.Label.IndexOf("PSI", StringComparison.OrdinalIgnoreCase) >= 0 &&
                    !string.Equals(DisplayUnits.Current, "metric", StringComparison.OrdinalIgnoreCase) &&
                    dispVal.IndexOf("kPa", StringComparison.OrdinalIgnoreCase) >= 0)
                {
                    Match pm = Regex.Match(dispVal, @"([0-9]+(?:\.[0-9]+)?)");
                    double kpa;
                    if (pm.Success && double.TryParse(pm.Groups[1].Value, NumberStyles.Float, Inv, out kpa) && kpa > 0)
                        dispVal = Math.Round(kpa * 0.1450377377, 1).ToString("0.0", Inv) + " PSI";
                }
                sb.Append("{\"label\":").Append(Json_.S(spec.Label))
                  .Append(",\"value\":").Append(Json_.S(dispVal))
                  .Append(",\"key\":").Append(Json_.S(e.Key))
                  .Append(",\"changed\":").Append(chg ? "true" : "false")
                  .Append('}');
                count++;
            }
            sb.Append(']');
        }

        // ---------------- GET /api/setups (Vault) ----------------
        sealed class StoItem
        {
            public string CarFolder, CarName, File, SubFolder, RelPath, ModifiedUtc;
            public long MtimeMs, SizeBytes;
            public List<string> Tags;
        }

        static readonly DateTime UnixEpoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);

        public static string VaultJson()
        {
            EnsureInit();
            EnsureTagsLoaded();

            // Check live sim session for active car & active setup summary
            string liveCarPath = "", liveCarName = "";
            ParsedSetup activeSetup = null;
            try
            {
                Frame f = Sdk.Latest;
                if (f != null && f.Connected && !string.IsNullOrEmpty(f.SessionYaml))
                {
                    activeSetup = ParseYamlSetup(f.SessionYaml, "");
                    liveCarPath = activeSetup.CarPath;
                    liveCarName = activeSetup.Car;
                }
            }
            catch { }

            List<StoItem> items = new List<StoItem>();
            int totalFolders = 0;
            try
            {
                if (!string.IsNullOrEmpty(setupsDir) && Directory.Exists(setupsDir))
                {
                    try { totalFolders = Directory.GetDirectories(setupsDir).Length; } catch { }
                    string rootPrefix = setupsDir.TrimEnd('\\', '/');
                    foreach (string full in Directory.GetFiles(setupsDir, "*.sto", SearchOption.AllDirectories))
                    {
                        try
                        {
                            FileInfo fi = new FileInfo(full);
                            string rel = full.Length > rootPrefix.Length ? full.Substring(rootPrefix.Length).TrimStart('\\', '/') : fi.Name;
                            string normRel = rel.Replace('\\', '/');
                            int slash = normRel.IndexOf('/');
                            string carFolder = slash > 0 ? normRel.Substring(0, slash) : "_root";
                            string rest = slash > 0 ? normRel.Substring(slash + 1) : normRel;
                            int lastSlash = rest.LastIndexOf('/');
                            string subFolder = lastSlash > 0 ? rest.Substring(0, lastSlash) : "";

                            StoItem it = new StoItem();
                            it.CarFolder = carFolder;
                            it.CarName = PrettyCarName(carFolder, liveCarPath, liveCarName);
                            it.File = fi.Name;
                            it.SubFolder = subFolder;
                            it.RelPath = normRel;
                            it.ModifiedUtc = fi.LastWriteTimeUtc.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", Inv);
                            it.MtimeMs = (long)(fi.LastWriteTimeUtc - UnixEpoch).TotalMilliseconds;
                            it.SizeBytes = fi.Length;
                            it.Tags = TagsFor(normRel);
                            items.Add(it);
                        }
                        catch { }
                    }
                }
            }
            catch (Exception ex) { Log.W("setups: vault scan: " + ex.Message); }

            items.Sort(delegate (StoItem a, StoItem b)
            {
                int q = string.Compare(a.CarName, b.CarName, StringComparison.OrdinalIgnoreCase);
                if (q != 0) return q;
                return string.Compare(b.ModifiedUtc, a.ModifiedUtc, StringComparison.Ordinal);
            });

            // Group by carFolder
            List<string> groupOrder = new List<string>();
            Dictionary<string, List<StoItem>> byCar = new Dictionary<string, List<StoItem>>(StringComparer.OrdinalIgnoreCase);
            foreach (StoItem it in items)
            {
                List<StoItem> list;
                if (!byCar.TryGetValue(it.CarFolder, out list))
                {
                    list = new List<StoItem>();
                    byCar[it.CarFolder] = list;
                    groupOrder.Add(it.CarFolder);
                }
                list.Add(it);
            }

            StringBuilder sb = new StringBuilder(8192);
            sb.Append("{\"setupsDir\":").Append(Json_.S(setupsDir))
              .Append(",\"totalFiles\":").Append(items.Count.ToString(Inv))
              .Append(",\"totalCars\":").Append(groupOrder.Count.ToString(Inv))
              .Append(",\"totalFolders\":").Append(totalFolders.ToString(Inv))
              .Append(",\"knownTags\":[");
            for (int i = 0; i < KnownTags.Length; i++) { if (i > 0) sb.Append(','); sb.Append(Json_.S(KnownTags[i])); }
            sb.Append("],\"groups\":[");
            for (int g = 0; g < groupOrder.Count; g++)
            {
                if (g > 0) sb.Append(',');
                List<StoItem> list = byCar[groupOrder[g]];
                StoItem first = list[0];
                sb.Append("{\"carFolder\":").Append(Json_.S(first.CarFolder))
                  .Append(",\"carName\":").Append(Json_.S(first.CarName))
                  .Append(",\"count\":").Append(list.Count.ToString(Inv))
                  .Append(",\"setups\":[");
                for (int i = 0; i < list.Count; i++)
                {
                    if (i > 0) sb.Append(',');
                    AppendStoItem(sb, list[i]);
                }
                sb.Append("]}");
            }
            sb.Append("],\"setups\":[");
            for (int i = 0; i < items.Count; i++)
            {
                if (i > 0) sb.Append(',');
                AppendStoItem(sb, items[i]);
            }
            sb.Append("],\"active\":");
            if (activeSetup == null)
                sb.Append("null");
            else
            {
                sb.Append("{\"connected\":true")
                  .Append(",\"car\":").Append(Json_.S(activeSetup.Car))
                  .Append(",\"carPath\":").Append(Json_.S(activeSetup.CarPath))
                  .Append(",\"track\":").Append(Json_.S(activeSetup.Track))
                  .Append(",\"setupName\":").Append(Json_.S(activeSetup.SetupName))
                  .Append(",\"fixedSetup\":").Append(activeSetup.FixedSetup ? "true" : "false")
                  .Append(",\"setupModified\":").Append(activeSetup.Modified ? "true" : "false")
                  .Append(",\"trackTempF\":").Append(double.IsNaN(activeSetup.TrackTempF) ? "null" : activeSetup.TrackTempF.ToString("0.0", Inv))
                  .Append(",\"totalParams\":").Append(activeSetup.Entries.Count.ToString(Inv))
                  .Append(",\"highlights\":");
                AppendHighlights(sb, activeSetup, null);
                sb.Append('}');
            }
            sb.Append('}');
            return sb.ToString();
        }

        static void AppendStoItem(StringBuilder sb, StoItem it)
        {
            sb.Append("{\"carFolder\":").Append(Json_.S(it.CarFolder))
              .Append(",\"carName\":").Append(Json_.S(it.CarName))
              .Append(",\"file\":").Append(Json_.S(it.File))
              .Append(",\"subFolder\":").Append(Json_.S(it.SubFolder))
              .Append(",\"relPath\":").Append(Json_.S(it.RelPath))
              .Append(",\"modifiedUtc\":").Append(Json_.S(it.ModifiedUtc))
              .Append(",\"modified\":").Append(Json_.S(it.ModifiedUtc))
              .Append(",\"mtimeMs\":").Append(it.MtimeMs.ToString(Inv))
              .Append(",\"sizeBytes\":").Append(it.SizeBytes.ToString(Inv))
              .Append(",\"tags\":[");
            for (int i = 0; i < it.Tags.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append(Json_.S(it.Tags[i]));
            }
            sb.Append("]}");
        }

        // ---------------- GET /api/setups/diff?id=...&ref=... ----------------
        static string ResolveIbt(string id)
        {
            if (string.IsNullOrEmpty(id)) return null;
            string clean = id.Trim();
            // Strip optional ":lap" suffix (from Review refSpec "file.ibt:7")
            int col = clean.LastIndexOf(':');
            if (col > 1 && Regex.IsMatch(clean.Substring(col + 1), "^[0-9]+$"))
                clean = clean.Substring(0, col);
            if (clean.Length == 0 || string.Equals(clean, "last", StringComparison.OrdinalIgnoreCase))
            {
                bool pending;
                string last = Review.Last(out pending);
                if (!string.IsNullOrEmpty(last) && File.Exists(last)) return last;
                return NewestIbt();
            }
            string resolved = Analysis.ReviewFile(clean);
            if (!string.IsNullOrEmpty(resolved) && File.Exists(resolved)) return resolved;
            string tdir = TrackMaps.TelemetryDir;
            if (!string.IsNullOrEmpty(tdir) && Directory.Exists(tdir))
            {
                string name = Path.GetFileName(clean);
                string cand = Path.Combine(tdir, name);
                if (File.Exists(cand)) return cand;
                if (!name.EndsWith(".ibt", StringComparison.OrdinalIgnoreCase))
                {
                    cand = Path.Combine(tdir, name + ".ibt");
                    if (File.Exists(cand)) return cand;
                }
            }
            return null;
        }

        static string NewestIbt()
        {
            try
            {
                string tdir = TrackMaps.TelemetryDir;
                if (string.IsNullOrEmpty(tdir) || !Directory.Exists(tdir)) return null;
                string best = null;
                DateTime bestTime = DateTime.MinValue;
                foreach (string f in Directory.GetFiles(tdir, "*.ibt"))
                {
                    DateTime d = IbtFile.StartFromName(Path.GetFileName(f));
                    if (d == DateTime.MinValue) d = File.GetLastWriteTimeUtc(f);
                    if (d > bestTime) { bestTime = d; best = f; }
                }
                return best;
            }
            catch { return null; }
        }

        static string IbtCarTrackPrefix(string fileName)
        {
            // iRacing names .ibt files "<car>_<track> YYYY-MM-DD HH-MM-SS.ibt"
            Match m = Regex.Match(fileName ?? "", @"^(.+?)\s+\d{4}-\d{2}-\d{2}\s+\d{2}-\d{2}-\d{2}\.ibt$", RegexOptions.IgnoreCase);
            return m.Success ? m.Groups[1].Value : "";
        }

        static string FindReferenceIbt(string curPath, ParsedSetup cur, string refId)
        {
            if (!string.IsNullOrEmpty(refId) &&
                !string.Equals(refId, "auto", StringComparison.OrdinalIgnoreCase) &&
                !string.Equals(refId, "pb", StringComparison.OrdinalIgnoreCase) &&
                !string.Equals(refId, "ever", StringComparison.OrdinalIgnoreCase) &&
                !string.Equals(refId, "session", StringComparison.OrdinalIgnoreCase))
            {
                string explicitRef = ResolveIbt(refId);
                if (!string.IsNullOrEmpty(explicitRef) && File.Exists(explicitRef)) return explicitRef;
            }

            string curName = Path.GetFileName(curPath);

            // 1. Check Review cache for this session's PB/ever reference file
            try
            {
                string cached = Review.Cached(curPath);
                if (!string.IsNullOrEmpty(cached))
                {
                    Dictionary<string, object> obj = new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(cached) as Dictionary<string, object>;
                    Dictionary<string, object> sess = obj != null && obj.ContainsKey("session") ? obj["session"] as Dictionary<string, object> : null;
                    Dictionary<string, object> refObj = sess != null && sess.ContainsKey("ref") ? sess["ref"] as Dictionary<string, object> : null;
                    if (refObj != null && refObj.ContainsKey("file"))
                    {
                        string rf = Convert.ToString(refObj["file"], Inv);
                        if (!string.IsNullOrEmpty(rf) && !string.Equals(rf, curName, StringComparison.OrdinalIgnoreCase))
                        {
                            string rPath = ResolveIbt(rf);
                            if (!string.IsNullOrEmpty(rPath) && File.Exists(rPath)) return rPath;
                        }
                    }
                }
            }
            catch { }

            // 2. Scan TelemetryDir for PB session (via LapStore.Peek) or most recent sibling .ibt for the same car+track
            string tdir = TrackMaps.TelemetryDir;
            if (string.IsNullOrEmpty(tdir) || !Directory.Exists(tdir)) return null;
            string prefix = IbtCarTrackPrefix(curName);
            string pbFile = null;
            double pbTime = double.MaxValue;
            string newestSibling = null;
            DateTime newestSiblingTime = DateTime.MinValue;

            try
            {
                foreach (string f in Directory.GetFiles(tdir, "*.ibt"))
                {
                    string fn = Path.GetFileName(f);
                    if (string.Equals(fn, curName, StringComparison.OrdinalIgnoreCase)) continue;
                    bool prefixMatch = prefix.Length > 0 && string.Equals(IbtCarTrackPrefix(fn), prefix, StringComparison.OrdinalIgnoreCase);

                    FileLaps fl = LapStore.Peek(f);
                    bool metaMatch = fl != null &&
                                     !string.IsNullOrEmpty(cur.Car) && !string.IsNullOrEmpty(cur.Track) &&
                                     string.Equals(fl.Car, cur.Car, StringComparison.OrdinalIgnoreCase) &&
                                     (!string.IsNullOrEmpty(cur.TrackId) && !string.IsNullOrEmpty(fl.TrackId)
                                        ? string.Equals(fl.TrackId, cur.TrackId, StringComparison.OrdinalIgnoreCase)
                                        : cur.Track.StartsWith(fl.Track ?? "", StringComparison.OrdinalIgnoreCase));

                    if (!prefixMatch && !metaMatch) continue;

                    if (fl != null)
                    {
                        LapRec best = fl.BestLap;
                        if (best != null && best.Time > 0 && best.Time < pbTime)
                        {
                            pbTime = best.Time;
                            pbFile = f;
                        }
                    }

                    DateTime st = IbtFile.StartFromName(fn);
                    if (st == DateTime.MinValue) st = File.GetLastWriteTimeUtc(f);
                    if (st > newestSiblingTime)
                    {
                        newestSiblingTime = st;
                        newestSibling = f;
                    }
                }
            }
            catch { }

            return pbFile ?? newestSibling;
        }

        static ParsedSetup ReadIbtSetup(string path)
        {
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return null;
            try
            {
                using (IbtFile ibt = IbtFile.Open(path, false))
                {
                    if (ibt == null || string.IsNullOrEmpty(ibt.Yaml)) return null;
                    return ParseYamlSetup(ibt.Yaml, Path.GetFileName(path));
                }
            }
            catch (Exception ex)
            {
                Log.W("setups: read ibt " + Path.GetFileName(path) + ": " + ex.Message);
                return null;
            }
        }

        public static string DiffJson(string sessionId, string refId)
        {
            EnsureInit();
            string curPath = ResolveIbt(sessionId);
            if (string.IsNullOrEmpty(curPath) || !File.Exists(curPath))
                return "{\"available\":false,\"reason\":\"no session telemetry file found\"}";

            ParsedSetup cur = ReadIbtSetup(curPath);
            if (cur == null)
                return "{\"available\":false,\"reason\":\"could not read CarSetup YAML from session telemetry\"}";

            string refPath = FindReferenceIbt(curPath, cur, refId);
            ParsedSetup rps = !string.IsNullOrEmpty(refPath) ? ReadIbtSetup(refPath) : null;

            List<string> diffRows = new List<string>();
            HashSet<string> changedKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            if (rps != null)
            {
                // Compare keys present in cur
                foreach (SetupEntry ce in cur.Entries)
                {
                    SetupEntry re;
                    string rv = rps.ByKey.TryGetValue(ce.Key, out re) ? re.Value : "";
                    if (!string.Equals(ce.Value, rv, StringComparison.OrdinalIgnoreCase))
                    {
                        changedKeys.Add(ce.Key);
                        string refDisp = rv.Length > 0 ? rv : "-";
                        diffRows.Add("{\"key\":" + Json_.S(ce.Key)
                            + ",\"group\":" + Json_.S(ce.Group)
                            + ",\"param\":" + Json_.S(ce.Param)
                            + ",\"cur\":" + Json_.S(ce.Value)
                            + ",\"today\":" + Json_.S(ce.Value)
                            + ",\"ref\":" + Json_.S(refDisp)
                            + ",\"pb\":" + Json_.S(refDisp) + "}");
                    }
                }
                // Any keys present only in ref
                foreach (SetupEntry re in rps.Entries)
                {
                    if (cur.ByKey.ContainsKey(re.Key)) continue;
                    changedKeys.Add(re.Key);
                    diffRows.Add("{\"key\":" + Json_.S(re.Key)
                        + ",\"group\":" + Json_.S(re.Group)
                        + ",\"param\":" + Json_.S(re.Param)
                        + ",\"cur\":\"-\""
                        + ",\"today\":\"-\""
                        + ",\"ref\":" + Json_.S(re.Value)
                        + ",\"pb\":" + Json_.S(re.Value) + "}");
                }
            }

            StringBuilder sb = new StringBuilder(4096);
            sb.Append("{\"available\":true")
              .Append(",\"sessionFile\":").Append(Json_.S(cur.File))
              .Append(",\"refFile\":").Append(rps == null ? "null" : Json_.S(rps.File))
              .Append(",\"hasRef\":").Append(rps != null ? "true" : "false")
              .Append(",\"car\":").Append(Json_.S(cur.Car))
              .Append(",\"track\":").Append(Json_.S(cur.Track))
              .Append(",\"setupName\":").Append(Json_.S(cur.SetupName))
              .Append(",\"refSetupName\":").Append(rps == null ? "null" : Json_.S(rps.SetupName))
              .Append(",\"fixedSetup\":").Append(cur.FixedSetup ? "true" : "false")
              .Append(",\"setupModified\":").Append(cur.Modified ? "true" : "false")
              .Append(",\"trackTempF\":").Append(double.IsNaN(cur.TrackTempF) ? "null" : cur.TrackTempF.ToString("0.0", Inv))
              .Append(",\"refTrackTempF\":").Append(rps == null || double.IsNaN(rps.TrackTempF) ? "null" : rps.TrackTempF.ToString("0.0", Inv))
              .Append(",\"totalParams\":").Append(cur.Entries.Count.ToString(Inv))
              .Append(",\"diffCount\":").Append(diffRows.Count.ToString(Inv))
              .Append(",\"diffs\":[");
            for (int i = 0; i < diffRows.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append(diffRows[i]);
            }
            sb.Append("],\"highlights\":");
            AppendHighlights(sb, cur, changedKeys);
            sb.Append(",\"current\":");
            AppendCurrentSnapshot(sb, cur);
            sb.Append('}');
            return sb.ToString();
        }

        // Emits all parsed setup parameters plus canonical display aliases (BrakeBias, LeftFront.ColdPressure, etc.)
        // so both generic viewers and the Garage Setup Snapshot rail work cleanly on every iRacing car schema.
        static void AppendCurrentSnapshot(StringBuilder sb, ParsedSetup ps)
        {
            sb.Append('{');
            bool first = true;
            HashSet<string> emitted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            Action<string, string> put = delegate (string k, string v)
            {
                if (string.IsNullOrEmpty(k) || string.IsNullOrEmpty(v) || emitted.Contains(k)) return;
                emitted.Add(k);
                if (!first) sb.Append(',');
                first = false;
                sb.Append(Json_.S(k)).Append(':').Append(Json_.S(v));
            };
            SetupEntry bb = FindMatch(ps, HighlightRules[0].Suffixes);
            if (bb != null) put("BrakeBias", bb.Value);
            SetupEntry lf = FindMatch(ps, HighlightRules[1].Suffixes);
            if (lf != null) put("LeftFront.ColdPressure", lf.Value);
            SetupEntry rf = FindMatch(ps, HighlightRules[2].Suffixes);
            if (rf != null) put("RightFront.ColdPressure", rf.Value);
            SetupEntry lr = FindMatch(ps, HighlightRules[3].Suffixes);
            if (lr != null) put("LeftRear.ColdPressure", lr.Value);
            SetupEntry rr = FindMatch(ps, HighlightRules[4].Suffixes);
            if (rr != null) put("RightRear.ColdPressure", rr.Value);
            SetupEntry wing = FindMatch(ps, HighlightRules[5].Suffixes);
            if (wing != null) put("Rear.Wing", wing.Value);
            SetupEntry farb = FindMatch(ps, HighlightRules[6].Suffixes);
            if (farb != null) put("Front.ARB", farb.Value);
            SetupEntry rarb = FindMatch(ps, HighlightRules[7].Suffixes);
            if (rarb != null) put("Rear.ARB", rarb.Value);
            foreach (SetupEntry e in ps.Entries) put(e.Key, e.Value);
            sb.Append('}');
        }
    }
}
