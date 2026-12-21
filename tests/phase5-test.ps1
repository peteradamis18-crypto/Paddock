# Phase 5 tests: Live AI Race Engineer (engineer.cs) & 60 Hz .ibt Physics/TC Coach (coaching.cs)
# Pure offline unit tests — safe to run even while iRacing is running.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$csc  = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp  = Join-Path $env:TEMP ('phase5-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null

$harness = @'
using System;
using System.Collections.Generic;
using IRDash;

namespace IRDash
{
    static class Log { public static void W(string s) { } }
    static class Json_
    {
        public static string S(string s)
        {
            if (s == null) return "null";
            return "\"" + s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", "").Replace("\n", "\\n") + "\"";
        }
    }
    static class Protest { public static int ReadyCount = 2; }
    static class SensitSync { public static string Json() { return "{\"class\":\"gt\"}"; } }
    sealed class Frame { public bool Connected; public double Num(string n) { return 0; } }
    sealed class SdkDriver { public bool IsPaceCar, IsSpectator; public string ShortName = "", CarName = ""; }
    sealed class SdkSession { public bool Official; public string Track = "", TrackName = "", Type = ""; public int IncidentLimit, PlayerIdx; public SdkDriver[] Drivers = new SdkDriver[0]; public SdkDriver Driver(int i) { return null; } }
    static class Sdk { public static Frame Latest = new Frame(); public static SdkSession Session = null; public static double NumAt(Frame f, string n, int i) { return 0; } }
    sealed class FuelView { public string State = "measuring"; public double? LapsOfFuel, Burn, Spare; public int? ToGo; public int Stops; }
    sealed class FuelTracker { public FuelView View() { return new FuelView(); } }
    static class Fuel { public static FuelTracker Live = new FuelTracker(); }
}

static class Phase5Runner
{
    static int pass, fail;
    static void Check(string name, bool ok, string detail)
    {
        if (ok) { pass++; Console.WriteLine("  ok   " + name); }
        else    { fail++; Console.WriteLine("  FAIL " + name + " -> " + detail); }
    }

    static int Main()
    {
        // --- 1. Engineer live fuel / gaps / pace / incidents / haptics / prompt ---
        var snap = new EngineerSnapshot();
        snap.Connected = true; snap.OnTrack = true; snap.Official = true;
        snap.Track = "Spa"; snap.Car = "Ferrari 488 GT3"; snap.ChairClass = "gt";
        snap.Position = 4; snap.FieldSize = 18; snap.Lap = 12;
        snap.Incidents = 4; snap.IncidentLimit = 17; snap.ProtestsReady = 1;
        snap.FuelLiters = 18.0; snap.FuelGal = 4.75;
        snap.LapsOfFuel = 6.4; snap.LapsToGo = 5; snap.StopsNeeded = 0; snap.BurnLiters = 2.8;
        snap.AheadName = "Smith"; snap.GapAheadSec = 1.4;
        snap.BehindName = "Jones"; snap.GapBehindSec = 0.9;
        snap.LastLap = 138.2; snap.BestLap = 137.9; snap.LiveDelta = -0.3;

        Engineer.TestSnapshot = delegate () { return snap; };
        string spoken = "";
        Engineer.SpeakHook = delegate (string s) { spoken = s; };

        string fuelOk = Engineer.Answer("how's my fuel", snap);
        Check("Engineer fuel good to flag", fuelOk.Contains("6.4 laps of fuel") && fuelOk.Contains("Good to the flag"), fuelOk);

        snap.LapsOfFuel = 3.1; snap.LapsToGo = 8; snap.StopsNeeded = 1;
        string fuelStop = Engineer.Answer("fuel", snap);
        Check("Engineer fuel 1 stop needed with gallons", fuelStop.Contains("1 stop needed") && fuelStop.Contains("gallons"), fuelStop);

        string gaps = Engineer.Answer("gap ahead", snap);
        Check("Engineer gaps ahead & behind", gaps.Contains("P4 of 18") && gaps.Contains("1.400 seconds behind Smith") && gaps.Contains("0.900 ahead of Jones"), gaps);

        string pace = Engineer.Answer("pace", snap);
        Check("Engineer pace & delta", pace.Contains("2:18.200") && pace.Contains("2:17.900") && pace.Contains("\u22120.300"), pace);

        string inc = Engineer.Answer("incidents", snap);
        Check("Engineer incidents & protests", inc.Contains("4x of 17x") && inc.Contains("1 protest clip ready"), inc);

        string ctx = Engineer.PromptContext();
        Check("Engineer PromptContext injects live session", ctx.Contains("LIVE_SESSION:") && ctx.Contains("pos=P4/18") && ctx.Contains("chair=gt"), ctx);

        bool doOk = Engineer.Do("engineer", "gaps");
        Check("Engineer.Do speaks and succeeds", doOk && spoken.Contains("P4 of 18"), spoken);

        string ej = Engineer.Json();
        Check("Engineer.Json serializes cleanly", ej.Contains("\"position\":4") && ej.Contains("\"aheadName\":\"Smith\""), ej);

        // --- 2. Coaching 60 Hz physics analysis ---
        // Scenario A: Heavy exit catches + high coasting + high ABS + low trail braking
        int n = 600; // 10s @ 60 Hz
        double[] spd = new double[n], thr = new double[n], brk = new double[n], str = new double[n];
        double[] absA = new double[n], onT = new double[n], tc1 = new double[n], tc2 = new double[n], bb = new double[n];
        for (int i = 0; i < n; i++)
        {
            spd[i] = 40.0; onT[i] = 1.0; tc1[i] = 4.0; tc2[i] = 5.0; bb[i] = 54.5;
            if (i < 180) { brk[i] = 0.90; absA[i] = 1.0; str[i] = 0.02; } // straight heavy ABS braking (0% trail)
            else if (i < 320) { thr[i] = 0.0; brk[i] = 0.0; }             // 23% coasting
            else
            {
                thr[i] = 0.85;
                // Inject 2 sharp counter-steer exit catches separated by > 2s
                if (i >= 350 && i < 360) str[i] = 0.50;
                if (i >= 500 && i < 510) str[i] = -0.50;
            }
        }
        PhysicsReport ra = Coaching.AnalyzeArrays(spd, thr, brk, str, absA, onT, tc1, tc2, null, bb, 60);
        Check("Coaching detects heavy ABS", ra.Available && ra.AbsActivePct > 90 && ra.BrakeAdvice.Contains("Heavy ABS"), ra.BrakeAdvice);
        Check("Coaching detects high coasting", ra.CoastPct > 20 && ra.CoastAdvice.Contains("Coasting"), ra.CoastAdvice);
        Check("Coaching detects exit catches & suggests +TC1", ra.ExitCatches >= 2 && ra.TcAdvice.Contains("+1 to +2 clicks TC1"), "catches=" + ra.ExitCatches + " " + ra.TcAdvice);
        Check("Coaching reads TC1/TC2/BrakeBias dials", ra.HasTc1 && ra.Tc1 == 4.0 && ra.HasBrakeBias && Math.Abs(ra.BrakeBias - 54.5) < 0.01, Coaching.ToJson(ra));

        // Scenario B: Clean trail-braking, low coasting, zero catches at high TC1 (8) -> suggest -1 click TC1
        for (int i = 0; i < n; i++)
        {
            spd[i] = 45.0; onT[i] = 1.0; tc1[i] = 8.0; tc2[i] = 6.0;
            absA[i] = 0.0; str[i] = 0.0; thr[i] = 0.0; brk[i] = 0.0;
            if (i < 150) { brk[i] = 0.40; str[i] = 0.35; } // smooth trail braking
            else { thr[i] = 0.98; }                        // full throttle, zero coasting, zero catches
        }
        PhysicsReport rb = Coaching.AnalyzeArrays(spd, thr, brk, str, absA, onT, tc1, tc2, null, bb, 60);
        Check("Coaching recognizes strong trail-braking", rb.TrailBrakePct > 90 && rb.BrakeAdvice.Contains("Strong trail-braking"), rb.BrakeAdvice);
        Check("Coaching recognizes tight transitions", rb.CoastPct < 1.0 && rb.CoastAdvice.Contains("Tight pedal transitions"), rb.CoastAdvice);
        Check("Coaching suggests -1 click TC1 when zero catches at high TC1", rb.ExitCatches == 0 && rb.TcAdvice.Contains("-1 click TC1"), rb.TcAdvice);

        string cj = Coaching.ToJson(rb);
        Check("Coaching.ToJson serializes cleanly", cj.Contains("\"available\":true") && cj.Contains("\"tc1\":8"), cj);

        Console.WriteLine(string.Format("Phase 5 tests: {0} passed, {1} failed", pass, fail));
        return fail == 0 ? 0 : 1;
    }
}
'@

Set-Content -Path (Join-Path $tmp 'Harness.cs') -Value $harness -Encoding UTF8
$exe = Join-Path $tmp 'phase5-test.exe'
& $csc /nologo /target:exe /optimize+ "/out:$exe" `
    (Join-Path $tmp 'Harness.cs') `
    (Join-Path $root 'dash\src\timefmt.cs') `
    (Join-Path $root 'dash\src\ibtfile.cs') `
    (Join-Path $root 'dash\src\engineer.cs') `
    (Join-Path $root 'dash\src\coaching.cs')
if ($LASTEXITCODE -ne 0) { Write-Host 'FAIL: phase5-test compile failed'; exit 1 }
& $exe
$rc = $LASTEXITCODE
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
exit $rc
