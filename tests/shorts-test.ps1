# shorts-test.ps1 - offline unit test for dash\src\shorts.cs (9:16 vertical Shorts + LosslessCut .llc exporter)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP ('shorts-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null

$harness = @'
using System;
using System.Collections.Generic;
using System.IO;

namespace IRDash
{
    static class Log { public static void W(string m) { } }
    static class Json_ { public static string S(string s) { return "\"" + (s ?? "").Replace("\\", "\\\\").Replace("\"", "\\\"") + "\""; } }
    sealed class RaceMarker { public double Sec; public string Kind = "", Label = ""; }
    sealed class RaceInfo { public string Id = "", File = "", Track = "", Car = ""; public double Sec; public List<RaceMarker> Markers = new List<RaceMarker>(); }
    static class Pack { public static string HlPath(RaceInfo r) { return ""; } }
    static class Recorder { internal static int LibFfmpeg(string a, int ms, out string e) { e = ""; return 1; } }
    static class Jobs { public static bool Routine(string n, Action a) { a(); return true; } }
    static class SessionIndex
    {
        public static List<RaceInfo> Items = new List<RaceInfo>();
        public static List<RaceInfo> All(bool light) { return Items; }
        public static RaceInfo Get(string id) { return Items.Find(delegate (RaceInfo r) { return r.Id == id; }); }
    }

    static class TestMain
    {
        static int pass = 0, fail = 0;
        static void Ok(string name, bool cond) { if (cond) { pass++; Console.WriteLine("  ok    " + name); } else { fail++; Console.WriteLine("  FAIL  " + name); } }
        static int Main(string[] args)
        {
            string dir = args[0];
            Directory.CreateDirectory(dir);
            string vid = Path.Combine(dir, "20261206-spa.mp4");
            File.WriteAllBytes(vid, new byte[] { 1, 2, 3 });

            var r = new RaceInfo { Id = "20261206-spa", File = vid, Track = "Spa", Car = "BMW Z4 GT3", Sec = 900 };
            r.Markers.Add(new RaceMarker { Sec = 120.5, Kind = "pass", Label = "Overtake P4" });
            r.Markers.Add(new RaceMarker { Sec = 410.0, Kind = "incident", Label = "INCIDENT +4x" });
            SessionIndex.Items.Add(r);

            // 1. LosslessCut .llc export
            bool llcOk = Shorts.Do("shorts", "llc:20261206-spa");
            string llcPath = Shorts.LlcPathOf(vid);
            string llcTxt = File.Exists(llcPath) ? File.ReadAllText(llcPath) : "";
            Ok("exports LosslessCut .llc file", llcOk && File.Exists(llcPath));
            Ok(".llc contains mediaFileName and markers", llcTxt.Contains("20261206-spa.mp4") && llcTxt.Contains("Overtake P4") && llcTxt.Contains("INCIDENT +4x"));

            // 2. Vertical 9:16 filter + NVENC fallback to libx264
            string fc = Shorts.BuildVerticalFilter(true);
            Ok("builds 1080x1920 blurred-backdrop vertical filter", fc.Contains("1080:1920") && fc.Contains("gblur") && fc.Contains("overlay"));

            List<string> calls = new List<string>();
            Shorts.TestFfmpeg = delegate (string a)
            {
                calls.Add(a);
                if (a.Contains("h264_nvenc")) return 1; // simulate nvenc unavailable -> must fall back to libx264!
                return 0;
            };
            bool renOk = Shorts.RenderVerticalSync(vid, Shorts.ShortPathOf(vid), 59.0);
            Ok("falls back cleanly from h264_nvenc to libx264", renOk && calls.Count == 2 && calls[0].Contains("h264_nvenc") && calls[1].Contains("libx264") && calls[0].Contains("-t 59"));

            // 3. /api/shorts JSON reflects exported .llc
            string j = Shorts.Json();
            Ok("/api/shorts reports exported .llc item", j.Contains("\"hasLlc\":true") && j.Contains("20261206-spa"));

            Console.WriteLine("Result: " + pass + " passed, " + fail + " failed");
            return fail == 0 ? 0 : 1;
        }
    }
}
'@

$hp = Join-Path $tmp 'harness.cs'
[IO.File]::WriteAllText($hp, $harness, (New-Object Text.UTF8Encoding($false)))
$exe = Join-Path $tmp 'shorts-test.exe'
& $csc /nologo /target:exe "/out:$exe" /r:System.dll /r:System.Core.dll $hp (Join-Path $root 'dash\src\shorts.cs')
if ($LASTEXITCODE -ne 0) { throw "shorts-test compile failed" }
& $exe (Join-Path $tmp 'vids')
$rc = $LASTEXITCODE
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
exit $rc
