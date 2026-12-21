# protest-test.ps1 - offline unit test for dash\src\protest.cs (Official Race Auto-Incident & Protest Packet)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP ('protest-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null

$harness = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace IRDash
{
    static class Log { public static void W(string m) { } }
    static class Program { public static string RootDir = ""; }
    static class RigPage { public static string CaptureRoot = ""; }
    static class Json_
    {
        public static string S(string s)
        {
            if (s == null) return "\"\"";
            return "\"" + s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", "\\r").Replace("\n", "\\n") + "\"";
        }
    }
    sealed class VarDef { public int Type, Offset, Count; }
    sealed class Frame
    {
        public bool Connected; public byte[] Data;
        public Dictionary<string, VarDef> Vars; public int SessionVersion; public string SessionYaml = "";
        public double Num(string name) { return NumAt(name, 0); }
        public double NumAt(string name, int idx)
        {
            VarDef d;
            if (!Connected || Vars == null || idx < 0 || !Vars.TryGetValue(name, out d)) return 0;
            if (d.Count > 0 && idx >= d.Count) return 0;
            int sz = d.Type <= 1 ? 1 : (d.Type == 5 ? 8 : 4);
            int off = d.Offset + idx * sz;
            if (off < 0 || off + sz > Data.Length) return 0;
            if (d.Type == 2 || d.Type == 3) return BitConverter.ToInt32(Data, off);
            if (d.Type == 4) return BitConverter.ToSingle(Data, off);
            if (d.Type == 5) return BitConverter.ToDouble(Data, off);
            return Data[off];
        }
    }
    static class SessionIndex { public static bool IsRaceType(string t) { return (t ?? "").IndexOf("Race", StringComparison.OrdinalIgnoreCase) >= 0; } }
    static class StateBuilder
    {
        // minimal YAML parser matching iRacing SessionInfo structure for tests
        public static Dictionary<string, object> ParseYaml(string yaml)
        {
            // reuse real parser? No, simple recursive indent parser for test fixture
            var root = new Dictionary<string, object>();
            var lines = (yaml ?? "").Replace("\r\n", "\n").Split('\n');
            int i = 0;
            ParseMap(lines, ref i, 0, root);
            return root;
        }
        static int Indent(string l) { int n = 0; while (n < l.Length && l[n] == ' ') n++; return n; }
        static void ParseMap(string[] lines, ref int i, int minInd, Dictionary<string, object> map)
        {
            while (i < lines.Length)
            {
                string raw = lines[i];
                if (string.IsNullOrWhiteSpace(raw) || raw.TrimStart().StartsWith("#") || raw.Trim() == "---" || raw.Trim() == "...") { i++; continue; }
                int ind = Indent(raw);
                if (ind < minInd) break;
                string t = raw.Trim();
                if (t.StartsWith("- ")) break;
                int c = t.IndexOf(':');
                if (c <= 0) { i++; continue; }
                string k = t.Substring(0, c).Trim();
                string v = t.Substring(c + 1).Trim().Trim('\'', '"');
                i++;
                if (v.Length > 0) { map[k] = v; continue; }
                // peek next non-empty line
                int p = i; while (p < lines.Length && string.IsNullOrWhiteSpace(lines[p])) p++;
                if (p < lines.Length && (Indent(lines[p]) > ind || (Indent(lines[p]) == ind && lines[p].Trim().StartsWith("- "))))
                {
                    if (lines[p].Trim().StartsWith("- "))
                    {
                        var list = new List<object>();
                        ParseList(lines, ref i, Indent(lines[p]), list);
                        map[k] = list;
                    }
                    else
                    {
                        var sub = new Dictionary<string, object>();
                        ParseMap(lines, ref i, Indent(lines[p]), sub);
                        map[k] = sub;
                    }
                }
            }
        }
        static void ParseList(string[] lines, ref int i, int listInd, List<object> list)
        {
            while (i < lines.Length)
            {
                string raw = lines[i];
                if (string.IsNullOrWhiteSpace(raw)) { i++; continue; }
                int ind = Indent(raw);
                if (ind < listInd) break;
                string t = raw.Trim();
                if (!t.StartsWith("- ")) break;
                var item = new Dictionary<string, object>();
                string rest = t.Substring(2).Trim();
                int c = rest.IndexOf(':');
                if (c > 0) item[rest.Substring(0, c).Trim()] = rest.Substring(c + 1).Trim().Trim('\'', '"');
                i++;
                ParseMap(lines, ref i, ind + 2, item);
                list.Add(item);
            }
        }
        public static string SessionJsonOf(Dictionary<string, object> y, int ver) { return "{}"; }
    }
    sealed class SdkDriver
    {
        public int Idx, ClassId, UserId, IRating; public string Num = "", ShortName = "", UserName = "", CarName = "", ClassShort = "", ClassColor = ""; public bool IsPaceCar, IsSpectator, IsAi;
        public double ClassEstLap, ClassRelSpeed;
    }
    sealed class SdkSessionRow { public int Num = -1, Laps; public double TimeSec; public string Type = "", Name = ""; }
    sealed class SdkSession
    {
        public int Ver; public string Yaml, Json = "null", Type = "", Track = "", TrackName = "", Config = "", SubSessionId = "", SessionId = "";
        public int Num = -1, Laps, IncidentLimit, PlayerIdx = -1; public double TimeSec, FuelMaxL, EstLap, TrackM, PitLimitKmh;
        public bool Multiclass, Official;
        public SdkDriver[] Drivers = new SdkDriver[64];
        public SdkDriver Me { get { return PlayerIdx >= 0 && PlayerIdx < Drivers.Length ? Drivers[PlayerIdx] : null; } }
        static string S(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) && v is string ? (string)v : ""; }
        static Dictionary<string, object> M(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) ? v as Dictionary<string, object> : null; }
        static List<object> L(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) ? v as List<object> : null; }
        static int I(string s) { int v; return int.TryParse((s ?? "").Split(' ')[0], out v) ? v : 0; }
        public static SdkSession Parse(string yaml, int ver)
        {
            var y = StateBuilder.ParseYaml(yaml);
            var s = new SdkSession(); s.Ver = ver; s.Yaml = yaml;
            var wi = M(y, "WeekendInfo");
            s.Official = S(wi, "Official") == "1";
            s.SubSessionId = S(wi, "SubSessionID");
            s.SessionId = S(wi, "SessionID");
            s.Track = S(wi, "TrackDisplayName");
            s.TrackM = 4000.0;
            var si = M(y, "SessionInfo");
            var rows = L(si, "Sessions");
            if (rows != null && rows.Count > 0) s.Type = S(rows[0] as Dictionary<string, object>, "SessionType");
            var di = M(y, "DriverInfo");
            s.PlayerIdx = I(S(di, "DriverCarIdx"));
            var drs = L(di, "Drivers");
            if (drs != null) foreach (object o in drs)
            {
                var r = o as Dictionary<string, object>; if (r == null) continue;
                int idx = I(S(r, "CarIdx"));
                s.Drivers[idx] = new SdkDriver {
                    Idx = idx, Num = S(r, "CarNumber"), UserName = S(r, "UserName"),
                    UserId = I(S(r, "UserID")), IRating = I(S(r, "IRating")), CarName = S(r, "CarScreenName"),
                    IsPaceCar = S(r, "CarIsPaceCar") == "1", IsSpectator = S(r, "IsSpectator") == "1"
                };
            }
            return s;
        }
    }

    static class TestMain
    {
        static int pass = 0, fail = 0;
        static void Ok(string name, bool cond)
        {
            if (cond) { pass++; Console.WriteLine("  ok    " + name); }
            else { fail++; Console.WriteLine("  FAIL  " + name); }
        }
        static Frame MakeFrame(string yaml, int lap, double sessTime, int incTotal, float[] pcts)
        {
            byte[] buf = new byte[512];
            var vars = new Dictionary<string, VarDef>();
            vars["Lap"] = new VarDef { Type = 2, Offset = 0, Count = 1 };
            BitConverter.GetBytes(lap).CopyTo(buf, 0);
            vars["SessionTime"] = new VarDef { Type = 5, Offset = 8, Count = 1 };
            BitConverter.GetBytes(sessTime).CopyTo(buf, 8);
            vars["PlayerCarMyIncidentCount"] = new VarDef { Type = 2, Offset = 16, Count = 1 };
            BitConverter.GetBytes(incTotal).CopyTo(buf, 16);
            vars["LapDistPct"] = new VarDef { Type = 4, Offset = 20, Count = 1 };
            BitConverter.GetBytes(pcts[1]).CopyTo(buf, 20);
            vars["CarIdxLapDistPct"] = new VarDef { Type = 4, Offset = 64, Count = pcts.Length };
            for (int i = 0; i < pcts.Length; i++) BitConverter.GetBytes(pcts[i]).CopyTo(buf, 64 + i * 4);
            return new Frame { Connected = true, Data = buf, Vars = vars, SessionVersion = 1, SessionYaml = yaml };
        }
        static string Yaml(bool official, string sessType)
        {
            return
                "WeekendInfo:\n" +
                " TrackDisplayName: Circuit de Spa-Francorchamps\n" +
                " Official: " + (official ? "1" : "0") + "\n" +
                " SubSessionID: 88442211\n" +
                " SessionID: 11223344\n" +
                "SessionInfo:\n" +
                " Sessions:\n" +
                " - SessionNum: 0\n" +
                "   SessionType: " + sessType + "\n" +
                "DriverInfo:\n" +
                " DriverCarIdx: 1\n" +
                " Drivers:\n" +
                " - CarIdx: 0\n" +
                "   UserName: Pace Car\n" +
                "   CarNumber: 0\n" +
                "   CarIsPaceCar: 1\n" +
                " - CarIdx: 1\n" +
                "   UserName: Peter Adamis\n" +
                "   CarNumber: 18\n" +
                "   UserID: 100001\n" +
                "   CarScreenName: BMW Z4 GT3\n" +
                " - CarIdx: 2\n" +
                "   UserName: Max Rival\n" +
                "   CarNumber: 42\n" +
                "   UserID: 654321\n" +
                "   IRating: 2450\n" +
                "   CarScreenName: Porsche 911 GT3 R\n" +
                " - CarIdx: 3\n" +
                "   UserName: Far Driver\n" +
                "   CarNumber: 99\n" +
                "   UserID: 999999\n";
        }
        static int Main(string[] args)
        {
            string outDir = args[0];
            Directory.CreateDirectory(outDir);
            Protest.RootOverride = outDir;
            // pcts: pace car at 0.999, Peter (idx 1) at 0.999, Max Rival (idx 2) at 0.001 (wrapped = 0.002 * 4000m = 8.0m ahead!), Far Driver (idx 3) at 0.500
            float[] pcts = new float[] { 0.999f, 0.999f, 0.001f, 0.500f };

            // 1. Solo 1x off-track ignored
            Protest.OnIncident("sess1", MakeFrame(Yaml(true, "Race"), 3, 754.0, 1, pcts), 100000, 1);
            Ok("ignores 1x solo off-track", Protest.Json().Contains("\"count\":0"));

            // 2. Non-official AI race 4x ignored
            Protest.OnIncident("sess2", MakeFrame(Yaml(false, "Race"), 3, 754.0, 4, pcts), 100000, 4);
            Ok("ignores non-official AI race", Protest.Json().Contains("\"count\":0"));

            // 3. Official Practice 4x ignored
            Protest.OnIncident("sess3", MakeFrame(Yaml(true, "Practice"), 3, 754.0, 4, pcts), 100000, 4);
            Ok("ignores official Practice", Protest.Json().Contains("\"count\":0"));

            // 4. Official Race 4x creates full protest packet across finish-line wraparound
            Protest.OnIncident("sess4", MakeFrame(Yaml(true, "Race"), 5, 754.0, 4, pcts), 200000, 4);
            string j1 = Protest.Json();
            Ok("creates official race protest packet", j1.Contains("\"count\":1") && j1.Contains("\"readyCount\":1"));
            Ok("captures SubSessionID and track", j1.Contains("\"subSessionId\":\"88442211\"") && j1.Contains("Spa-Francorchamps"));
            Ok("identifies wrapped suspect Max Rival #42 (ID 654321) at 8.0m", j1.Contains("\"userName\":\"Max Rival\"") && j1.Contains("\"carNum\":\"42\"") && j1.Contains("\"userId\":654321") && j1.Contains("\"distM\":8.0"));
            Ok("excludes Pace Car despite 0.0m distance", !j1.Contains("Pace Car"));
            Ok("formats replay timestamp 12:34", j1.Contains("\"sessionTimeFmt\":\"12:34\""));

            // 5. Follow-up +2x within 12s merges into same packet (+6x total)
            Protest.OnIncident("sess4", MakeFrame(Yaml(true, "Race"), 5, 757.0, 6, pcts), 203000, 2);
            string j2 = Protest.Json();
            Ok("merges follow-up incident within 12s (+6x total)", j2.Contains("\"count\":1") && j2.Contains("\"incidentPoints\":6"));

            // 6. Attach MP4 review clip
            string fakeMp4 = Path.Combine(outDir, "tmp-inc.mp4");
            File.WriteAllBytes(fakeMp4, new byte[] { 0, 1, 2, 3, 4 });
            Protest.AttachClip("sess4", 200500, fakeMp4);
            string j3 = Protest.Json();
            Ok("attaches incident review clip", j3.Contains("\"hasClip\":true"));

            // 7. Verify PROTEST_DESCRIPTION.txt written on disk with copy-ready description
            string[] dirs = Directory.GetDirectories(outDir);
            string txt = dirs.Length > 0 ? File.ReadAllText(Path.Combine(dirs[0], "PROTEST_DESCRIPTION.txt")) : "";
            Ok("writes copy-ready PROTEST_DESCRIPTION.txt", txt.Contains("SubSession #88442211") && txt.Contains("Max Rival") && txt.Contains(".rpy") && txt.Contains("12:34"));

            // 8. Dismiss packet
            string id = Path.GetFileName(dirs[0]);
            bool dis = Protest.Do("protest", "dismiss:" + id);
            string j4 = Protest.Json();
            Ok("dismisses packet cleanly", dis && j4.Contains("\"readyCount\":0") && j4.Contains("\"status\":\"dismissed\""));

            Console.WriteLine("Result: " + pass + " passed, " + fail + " failed");
            return fail == 0 ? 0 : 1;
        }
    }
}
'@

$harnessPath = Join-Path $tmp 'harness.cs'
[IO.File]::WriteAllText($harnessPath, $harness, (New-Object Text.UTF8Encoding($false)))
$exe = Join-Path $tmp 'protest-test.exe'
& $csc /nologo /target:exe "/out:$exe" /r:System.dll /r:System.Core.dll /r:System.Web.Extensions.dll $harnessPath (Join-Path $root 'dash\src\timefmt.cs') (Join-Path $root 'dash\src\protest.cs')
if ($LASTEXITCODE -ne 0) { throw "protest-test compile failed" }
$outDir = Join-Path $tmp 'protests'
& $exe $outDir
$rc = $LASTEXITCODE
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
exit $rc
