// AI LEVEL deck screen, irdash side: how hard the AI is for the next AI RACE. iRacing's AI Opponents step has two ways to set it
// (iracing.com/ai-racing): ADAPTIVE AI, where the AI follows pace and you pick Low, Medium or High challenge, and FIXED SKILL RANGE,
// where you give a minimum and maximum skill and every opponent is spread inside it.
// This file keeps the choice in <root>\ai\level.json ({"mode":"adaptive|range","level":"low|medium|high","min":N,"max":N}); irdeck reads that file
// when AI RACE gets to the AI Opponents step (src\testdrive.cs AiApplyLevel). The screen itself is drawn by the add-on from the key list
// /ailevel gives (the add-on only paints regions and sends presses back), so changing this screen never needs another add-on install.
// Owned by the deck workstream; irdash.cs only calls Handles / Do / Json.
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
    static class AiLevel
    {
        public static bool Handles(string c) { return c == "ailevel" || c == "airace"; }
        public static Func<bool> KidsOn;   // set by irdash (KidsLockOn): /ailevel says "kids":true so the AI RACE screen shows KIDS MODE IS ON and sends nothing

        // the RANGE key of the AI RACE screen (W3-4 review): one press steps adaptive -> 25-50 -> 50-75 -> 75-100 -> adaptive
        public static readonly int[][] RangePresets = { new[] { 25, 50 }, new[] { 50, 75 }, new[] { 75, 100 } };
        internal static void Cycle(St s)
        {
            int at = -1;
            if (s.Mode == "range") for (int i = 0; i < RangePresets.Length; i++) if (RangePresets[i][0] == s.Min && RangePresets[i][1] == s.Max) at = i;
            if (s.Mode == "range" && at == RangePresets.Length - 1) { s.Mode = "adaptive"; return; }
            int n = s.Mode == "range" && at >= 0 ? at + 1 : 0;
            s.Mode = "range"; s.Min = RangePresets[n][0]; s.Max = RangePresets[n][1];
        }

        // the skill scale of the Fixed Skill Range: two handles on a 0 to 125 percent slider (docs\research\ai-opponents-dump-20261023-214722.txt)
        public const int RangeLo = 0, RangeHi = 125, RangeStep = 5, RangeMinGap = 5;
        const int DefMin = 25, DefMax = 50;      // what iRacing shows when you switch to Fixed Skill Range: "Skill Spread 25% - 50%"

        static readonly object gate = new object();
        static string Path_() { return Path.Combine(Program.RootDir, @"ai\level.json"); }
        static string StateIniPath() { return Path.Combine(Program.RootDir, @"ai\state.ini"); }

        static string LoadRoster()
        {
            try
            {
                string f = StateIniPath();
                if (!File.Exists(f)) return "";
                foreach (string raw in File.ReadAllLines(f))
                {
                    string t = raw.Trim();
                    if (t.Length == 0 || t.StartsWith(";") || t.StartsWith("#")) continue;
                    int e = t.IndexOf('=');
                    if (e > 0 && string.Equals(t.Substring(0, e).Trim(), "roster", StringComparison.OrdinalIgnoreCase))
                        return t.Substring(e + 1).Trim();
                }
            }
            catch { }
            return "";
        }

        static void SaveRoster(string name)
        {
            string f = StateIniPath();
            Directory.CreateDirectory(Path.GetDirectoryName(f));
            List<string> lines = File.Exists(f) ? new List<string>(File.ReadAllLines(f)) : new List<string>();
            bool updated = false;
            for (int i = 0; i < lines.Count; i++)
            {
                string t = lines[i].TrimStart();
                if (t.StartsWith("roster=", StringComparison.OrdinalIgnoreCase))
                {
                    lines[i] = "roster=" + name;
                    updated = true;
                    break;
                }
            }
            if (!updated) lines.Add("roster=" + name);
            string tmp = f + ".tmp";
            File.WriteAllLines(tmp, lines.ToArray(), new UTF8Encoding(false));
            if (File.Exists(f)) File.Delete(f);
            File.Move(tmp, f);
        }

        // Level "low" = iRacing's own start-up setting (Adaptive AI, Low): what a race gets until a key is pressed
        internal sealed class St { public string Mode = "adaptive", Level = "low"; public int Min = DefMin, Max = DefMax; }

        static St Load()
        {
            St s = new St();
            try
            {
                string f = Path_();
                if (!File.Exists(f)) return s;
                string t = File.ReadAllText(f);
                Match m;
                m = Regex.Match(t, "\"mode\"\\s*:\\s*\"(adaptive|range)\""); if (m.Success) s.Mode = m.Groups[1].Value;
                m = Regex.Match(t, "\"level\"\\s*:\\s*\"(low|medium|high)\""); if (m.Success) s.Level = m.Groups[1].Value;
                m = Regex.Match(t, "\"min\"\\s*:\\s*(\\d{1,3})"); if (m.Success) s.Min = int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture);
                m = Regex.Match(t, "\"max\"\\s*:\\s*(\\d{1,3})"); if (m.Success) s.Max = int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture);
                Clamp(s);
            }
            catch (Exception ex) { Log.W("ailevel: " + ex.Message); }
            return s;
        }

        static void Clamp(St s)
        {
            s.Min = Math.Max(RangeLo, Math.Min(RangeHi - RangeMinGap, s.Min));
            s.Max = Math.Max(s.Min + RangeMinGap, Math.Min(RangeHi, s.Max));
        }

        static void Save(St s)
        {
            string f = Path_();
            Directory.CreateDirectory(Path.GetDirectoryName(f));
            string body = "{\"mode\":\"" + s.Mode + "\",\"level\":\"" + s.Level + "\",\"min\":" + s.Min + ",\"max\":" + s.Max + "}";
            File.WriteAllText(f + ".tmp", body, new UTF8Encoding(false));
            if (File.Exists(f)) File.Delete(f);
            File.Move(f + ".tmp", f);
        }

        // A press on the screen. a: low | medium | high | range | min- | min+ | max- | max+ | start | a number 5 to 120 | min-max (e.g. 25-50) | roster:<name>
        public static bool Do(string c, string a)
        {
            string raw = (a ?? "").Trim();
            a = raw.ToLowerInvariant();
            if (c == "airace") return a == "again" && Start(AgainArgs, "AGAIN");   // W8-E: HOME's AGAIN; nothing else of airace from /api/do
            if (a == "start") return Start();
            if (raw.StartsWith("roster:", StringComparison.OrdinalIgnoreCase))
            {
                string rname = raw.Substring(7).Trim();
                if (rname.Length > 0 && !Regex.IsMatch(rname, @"^[A-Za-z0-9 _.-]{1,64}$")) return false;
                lock (gate)
                {
                    try { SaveRoster(rname); } catch (Exception ex) { Log.W("ailevel: could not save roster: " + ex.Message); return false; }
                }
                KeyMsg.Set("ailevel", rname.Length > 0 ? ("AI ROSTER \u00B7 " + rname.ToUpperInvariant()) : "AI ROSTER \u00B7 DEFAULT", "ok");
                return true;
            }
            lock (gate)
            {
                St s = Load();
                // Explicit min-max range (e.g. 25-50, 50-75, 75-100)
                Match rm = Regex.Match(a, @"^(\d{1,3})-(\d{1,3})$");
                if (rm.Success)
                {
                    int lo = int.Parse(rm.Groups[1].Value, CultureInfo.InvariantCulture);
                    int hi = int.Parse(rm.Groups[2].Value, CultureInfo.InvariantCulture);
                    if (lo < RangeLo || hi > RangeHi || hi < lo + RangeMinGap) return false;
                    s.Mode = "range"; s.Min = lo; s.Max = hi;
                    Clamp(s);
                    try { Save(s); } catch (Exception ex) { Log.W("ailevel: could not save: " + ex.Message); return false; }
                    KeyMsg.Set("ailevel", "NEXT AI RACE \u00B7 " + Summary(s), "ok");
                    return true;
                }
                // W25-B (voice "AI at 70"): a number 5 to 120 sets the skill range around it (65 to 75), the same state the MIN / MAX keys edit
                int lv;
                if (a.Length > 0 && a.Length <= 3 && int.TryParse(a, NumberStyles.Integer, CultureInfo.InvariantCulture, out lv))
                {
                    if (lv < RangeLo + RangeStep || lv > RangeHi - RangeStep) return false;
                    s.Mode = "range"; s.Min = lv - RangeStep; s.Max = lv + RangeStep;
                    Clamp(s);
                    try { Save(s); } catch (Exception ex) { Log.W("ailevel: could not save: " + ex.Message); return false; }
                    KeyMsg.Set("ailevel", "NEXT AI RACE \u00B7 " + Summary(s), "ok");
                    return true;
                }
                switch (a)
                {
                    case "low": case "medium": case "high": s.Mode = "adaptive"; s.Level = a; break;
                    case "adaptive": s.Mode = "adaptive"; break;
                    case "range": s.Mode = "range"; break;
                    case "cycle": Cycle(s); break;
                    case "min-": s.Mode = "range"; s.Min -= RangeStep; break;
                    case "min+": s.Mode = "range"; s.Min += RangeStep; if (s.Max < s.Min + RangeMinGap) s.Max = s.Min + RangeMinGap; break;
                    case "max-": s.Mode = "range"; s.Max -= RangeStep; if (s.Min > s.Max - RangeMinGap) s.Min = s.Max - RangeMinGap; break;
                    case "max+": s.Mode = "range"; s.Max += RangeStep; break;
                    default: return false;
                }
                Clamp(s);
                try { Save(s); } catch (Exception ex) { Log.W("ailevel: could not save: " + ex.Message); return false; }
                KeyMsg.Set("ailevel", "NEXT AI RACE \u00B7 " + Summary(s), "ok");
                return true;
            }
        }

        // W45-B: for the field log: " · AI adaptive level low (25-50)" from level.json, "" when there is no file (read only, never writes)
        internal static string Describe()
        {
            try
            {
                if (!File.Exists(Path_())) return "";
                St s = Load();
                return " \u00B7 AI " + s.Mode + " level " + s.Level + " (" + s.Min + "-" + s.Max + ")";
            }
            catch { return ""; }
        }

        static string Summary(St s)
        {
            return s.Mode == "range" ? s.Min + " TO " + s.Max : "ADAPTIVE \u00B7 " + s.Level.ToUpperInvariant();
        }

        // AI RACE from the deck screen: the same command as the AI RACE key. J1: with --key ai-race, so irdeck's words reach the top
        // screen ("Starting AI race · car · track", "AI race loading", "In the car", or the reason in red). Without it every Say was
        // thrown away and Peter waited a minute or more with nothing on the deck or the top screen (critique-journeys #1).
        public const string StartArgs = "--key ai-race airace start";
        // W8-E: HOME's AGAIN after a quit: the AI weekend he last finished, again (Single Race, Last Settings, Race: irdeck airace again)
        public const string AgainArgs = "--key ai-race airace again";
        static bool Start() { return Start(StartArgs, "STARTING AI RACE"); }
        static bool Start(string args, string first)
        {
            if (Watch.IrdeckPath == null || !File.Exists(Watch.IrdeckPath)) { Log.W("ailevel: irdeck.exe not found"); KeyMsg.Set("ai-race", "KEY PROGRAM MISSING", "no"); return false; }
            try
            {
                KeyMsg.Set("ai-race", first, "wait");   // at once: irdeck needs a second or two before its own first word
                ProcessStartInfo psi = new ProcessStartInfo(Watch.IrdeckPath, args);
                psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WorkingDirectory = Path.GetDirectoryName(Watch.IrdeckPath);
                Process.Start(psi);
                return true;
            }
            catch (Exception ex) { Log.W("ailevel: " + ex.Message); KeyMsg.Set("ai-race", "AI RACE DID NOT START", "no"); return false; }
        }

        // ---------- the key list the add-on paints ----------
        static void Reg(StringBuilder b, int c, int r, int w, int h, string text, string sub, string act, string arg, string style, int wrap)
        {
            if (b.Length > 1) b.Append(',');
            b.Append("{\"c\":").Append(c).Append(",\"r\":").Append(r).Append(",\"w\":").Append(w).Append(",\"h\":").Append(h)
             .Append(",\"text\":").Append(Json_.S(text)).Append(",\"sub\":").Append(Json_.S(sub))
             .Append(",\"act\":").Append(act == null ? "null" : Json_.S(act)).Append(",\"arg\":").Append(arg == null ? "null" : Json_.S(arg))
             .Append(",\"style\":").Append(Json_.S(style)).Append(",\"wrap\":").Append(wrap).Append('}');
        }

        public static string Json()
        {
            St s; string roster; lock (gate) { s = Load(); roster = LoadRoster(); }
            bool ad = s.Mode == "adaptive", rg = !ad;
            StringBuilder b = new StringBuilder("[");
            // every label sits on ONE key: the deck's bezels between keys cut through text spread over two keys (found on the AC screen, 2026-10-23)
            Reg(b, 0, 0, 1, 1, "AI LEVEL", "next AI race", null, null, "banner", 2);
            Reg(b, 1, 0, 1, 1, ad ? "ADAPTIVE" : "RANGE", ad ? s.Level.ToUpperInvariant() : s.Min + " - " + s.Max, null, null, "gold", 2);
            Reg(b, 0, 1, 1, 1, "ADAPTIVE", "follows pace", "ailevel", "adaptive", ad ? "sel" : "label", 2);
            Reg(b, 1, 1, 1, 1, "LOW", "easier", "ailevel", "low", ad && s.Level == "low" ? "sel" : "", 2);
            Reg(b, 2, 1, 1, 1, "MEDIUM", "", "ailevel", "medium", ad && s.Level == "medium" ? "sel" : "", 2);
            Reg(b, 3, 1, 1, 1, "HIGH", "harder", "ailevel", "high", ad && s.Level == "high" ? "sel" : "", 2);
            Reg(b, 0, 2, 1, 1, "RANGE", "set by hand", "ailevel", "range", rg ? "sel" : "label", 2);
            Reg(b, 1, 2, 1, 1, "MIN", "lower", "ailevel", "min-", "", 2);
            Reg(b, 2, 2, 1, 1, s.Min.ToString(CultureInfo.InvariantCulture), "slowest AI", null, null, rg ? "on" : "off", 1);
            Reg(b, 3, 2, 1, 1, "MIN", "higher", "ailevel", "min+", "", 2);
            Reg(b, 4, 2, 1, 1, "MAX", "lower", "ailevel", "max-", "", 2);
            Reg(b, 5, 2, 1, 1, s.Max.ToString(CultureInfo.InvariantCulture), "fastest AI", null, null, rg ? "on" : "off", 1);
            Reg(b, 6, 2, 1, 1, "MAX", "higher", "ailevel", "max+", "", 2);
            Reg(b, 0, 3, 1, 1, "START", "AI RACE", "ailevel", "start", "go", 2);
            Reg(b, 7, 3, 1, 1, "EXIT", "AI LEVEL", "exit", null, "stop", 2);
            b.Append(']');
            bool kids = false; try { kids = KidsOn != null && KidsOn(); } catch { }
            return "{\"ready\":true,\"kids\":" + (kids ? "true" : "false") + ",\"mode\":" + Json_.S(s.Mode) + ",\"level\":" + Json_.S(s.Level) + ",\"min\":" + s.Min + ",\"max\":" + s.Max + ",\"roster\":" + Json_.S(roster) + ",\"regions\":" + b + "}";
        }
    }
}
