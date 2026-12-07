# sensitsync-test.ps1 - offline unit test for dash\src\sensitsync.cs (Per-Car SensitHaptics Sync & /api/audit)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP ('sensitsync-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null

$harness = @'
using System;
using System.Collections.Generic;

namespace IRDash
{
    static class Log { public static void W(string m) { } }
    static class Program { public static string RootDir = ""; }
    static class RigPage { public static string Theme = "atelier"; }
    static class HomeAssistant { public static string Json() { return "{\"configured\":true}"; } }
    static class Protest { public static string Json() { return "{\"count\":0}"; } }
    static class Shorts { public static string Json() { return "{\"items\":[]}"; } }
    sealed class Frame { public bool Connected; }
    static class Sdk { public static Frame Latest = new Frame(); }
    static class Watch { public static string Json(bool c) { return "{\"apps\":[]}"; } }
    static class Json_ { public static string S(string s) { return "\"" + (s ?? "").Replace("\\", "\\\\").Replace("\"", "\\\"") + "\""; } }

    static class TestMain
    {
        static int pass = 0, fail = 0;
        static void Ok(string name, bool cond) { if (cond) { pass++; Console.WriteLine("  ok    " + name); } else { fail++; Console.WriteLine("  FAIL  " + name); } }
        static int Main(string[] args)
        {
            Program.RootDir = args[0];
            Ok("classifies BMW Z4 GT3 -> gt", SensitSync.ClassifyCar("BMW Z4 GT3") == "gt");
            Ok("classifies Hyundai Elantra N TC -> tcr", SensitSync.ClassifyCar("Hyundai Elantra N TCR") == "tcr");
            Ok("classifies Super Formula SF23 -> formula", SensitSync.ClassifyCar("Super Formula SF23 - Honda") == "formula");
            Ok("classifies NASCAR Next Gen -> oval", SensitSync.ClassifyCar("NASCAR Cup Series Next Gen Chevrolet Camaro ZL1") == "oval");

            List<string> urls = new List<string>();
            SensitSync.TestPost = delegate (string u, string body) { urls.Add(u); return true; };

            SensitSync.OnCarChanged("Hyundai Elantra N TCR");
            Ok("syncs SensitHaptics to tcr via edit + select POSTs", urls.Count == 2 && urls[0].Contains("/profiles/new?edit=") && urls[1].Contains("/select") && SensitSync.Json().Contains("\"class\":\"tcr\""));

            // Second TCR car does not spam Cockpit V2
            urls.Clear();
            SensitSync.OnCarChanged("Honda Civic Type R TCR");
            Ok("skips redundant POST when car class unchanged", urls.Count == 0);

            // Switching to Formula triggers clean update
            SensitSync.OnCarChanged("FIA F4");
            Ok("switches automatically to formula profile", urls.Count == 2 && SensitSync.Json().Contains("\"class\":\"formula\""));

            // Verify AuditJson loads rig-devices.json manifest
            string audit = SensitSync.AuditJson();
            Ok("/api/audit includes manifest, theme, haptics, room, protests, shorts", audit.Contains("\"theme\":\"atelier\"") && audit.Contains("SensitHaptics MTC-P Extreme") && audit.Contains("\"haptics\":") && audit.Contains("\"protests\":"));

            Console.WriteLine("Result: " + pass + " passed, " + fail + " failed");
            return fail == 0 ? 0 : 1;
        }
    }
}
'@

$hp = Join-Path $tmp 'harness.cs'
[IO.File]::WriteAllText($hp, $harness, (New-Object Text.UTF8Encoding($false)))
$exe = Join-Path $tmp 'sensitsync-test.exe'
& $csc /nologo /target:exe "/out:$exe" /r:System.dll /r:System.Core.dll $hp (Join-Path $root 'dash\src\sensitsync.cs')
if ($LASTEXITCODE -ne 0) { throw "sensitsync-test compile failed" }
& $exe $root
$rc = $LASTEXITCODE
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
exit $rc
