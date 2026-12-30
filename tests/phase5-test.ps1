# Phase 5 tests: Live AI Race Engineer (engineer.cs) & Discipline-Aware 60 Hz Physics (coaching.cs)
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
    static class DisplayUnits { public static string Current = "imperial"; }
    static class Json_
    {
        public static string S(string s)
        {
            if (s == null) return "null";
            return "\"" + s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", "").Replace("\n", "\\n") + "\"";
        }
    }
    static class TrackMaps
    {
        public static string TelemetryDir = "";
        public static string YamlValue(string yaml, string key) { return ""; }
    }
    static class Analysis
    {
        public static string ReviewFile(string id) { return ""; }
    }
    static class Review
    {
        public static string Dir = "";
    }
    static class PitLoss
    {
        public static double? For(string track, string cfg) { return null; }
    }
    static class RaceLive
    {
        public static string Json(Frame f, SdkSession s, int me, double? pitLoss, out string rejoin) { rejoin = "null"; return ""; }
    }
    static class VoiceCore
    {
        public static object Parse(string s)
        {
            return new System.Web.Script.Serialization.JavaScriptSerializer().DeserializeObject(s);
        }
    }
    static class Protest { public static int ReadyCount = 2; }
    static class SensitSync { public static string Json() { return "{\"class\":\"gt\"}"; } }
    sealed class FrameScalars
    {
        public double LFwearM, RFwearM, LRwearM, RRwearM;
        public double LFtempCM, RFtempCM, LRtempCM, RRtempCM;
        public int PitSvFlags;
        public double PitSvFuel;
        public double SteeringWheelAngle, LatAccel, Brake;
        public double TrackTempCrew, AirTemp, Precipitation;
        public int TrackWetness;
        public bool WeatherDeclaredWet;
        public double SessionTimeOfDay;
        public bool HasTireWear, HasTireTemp, HasPitSv, HasSteering, HasWeather, HasTimeOfDay;
    }
    sealed class Frame
    {
        public bool Connected;
        public Dictionary<string, double> Vals = new Dictionary<string, double>();
        public double Num(string n) { double v; return Vals.TryGetValue(n, out v) ? v : 0; }
        public int PitSvFlags() { return (int)Num("PitSvFlags"); }
        public double PitSvFuel() { return Num("PitSvFuel"); }
        public double TrackTempCrew() { return Num("TrackTempCrew"); }
        public bool StraightSafe() { return true; }
        public FrameScalars ReadScalars() { return new FrameScalars(); }
    }
    sealed class SdkDriver { public bool IsPaceCar, IsSpectator; public string ShortName = "", CarName = ""; }
    sealed class SdkSessionRow { public string Type = ""; }
    sealed class SdkSession
    {
        public bool Official;
        public string Track = "", TrackName = "", Type = "", Config = "";
        public int IncidentLimit, PlayerIdx;
        public double FuelMaxL = 100.0;
        public SdkDriver[] Drivers = new SdkDriver[0];
        public SdkDriver Driver(int i) { return null; }
        public SdkSessionRow For(int n) { return null; }
        public int Field(int cls) { return 0; }
    }
    static class Sdk
    {
        public static Frame Latest = new Frame();
        public static SdkSession Session = null;
        public static bool Pretend;
        public static bool Has(Frame f, string name) { return f != null && f.Vals.ContainsKey(name); }
        public static double NumAt(Frame f, string n, int i) { return 0; }
    }
    sealed class FuelView
    {
        public string State = "measuring";
        public double Level;
        public double? LapsOfFuel, Burn, Spare, ToEnd, Margin, Save;
        public int? ToGo;
        public int Stops;
        public bool Stale;
        public string[] Window;
    }
    sealed class FuelTracker { public FuelView NextView = new FuelView(); public FuelView View() { return NextView; } }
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

        // --- 1b. Engineer P0-4 safety: fuelMode=to_end refuses when ToEnd is null (NEVER clears fuel!) ---
        Sdk.Latest.Connected = true;
        Fuel.Live.NextView = new FuelView { ToEnd = null };
        int bcastCalls = 0;
        Engineer.TestBcast = delegate (int m, int p1, int p2) { bcastCalls++; };
        string macroRes = Engineer.ExecutePitMacro("{\"fuelMode\":\"to_end\"}");
        Check("P0-4: fuelMode=to_end refuses when burn unmeasured (0 pit broadcasts)",
            bcastCalls == 0 && macroRes.Contains("\"ok\":false") && macroRes.Contains("not yet measured"),
            "bcast=" + bcastCalls + " res=" + macroRes);

        // --- 2. Coaching discipline-aware zero-slop 60 Hz physics ---
        int n = 600; // 10s @ 60 Hz
        double[] spd = new double[n], thr = new double[n], brk = new double[n], str = new double[n];
        double[] absA = new double[n], onT = new double[n], tc1 = new double[n], tc2 = new double[n], absD = new double[n], bb = new double[n];
        for (int i = 0; i < n; i++)
        {
            spd[i] = 40.0; onT[i] = 1.0; tc1[i] = 4.0; tc2[i] = 5.0; absD[i] = 3.0; bb[i] = 54.5;
            if (i < 180) { brk[i] = 0.90; absA[i] = 1.0; str[i] = 0.02; }
            else if (i < 320) { thr[i] = 0.0; brk[i] = 0.0; }
            else
            {
                thr[i] = 0.85;
                if (i >= 350 && i < 360) str[i] = 0.50;
                if (i >= 500 && i < 510) str[i] = -0.50;
            }
        }
        PhysicsReport ra = Coaching.AnalyzeArrays(spd, thr, brk, str, absA, onT, tc1, tc2, absD, bb, 60);
        Check("Road GT3 detects heavy ABS & hasAbsSystem", ra.Available && ra.HasAbsSystem && ra.AbsActivePct > 90, Coaching.ToJson(ra));
        Check("Road GT3 detects high coasting", ra.CoastPct > 20, Coaching.ToJson(ra));
        Check("Road GT3 reads TC1/TC2/ABS/BrakeBias dials", ra.HasTc1 && ra.Tc1 == 4.0 && ra.HasAbsDial && ra.HasBrakeBias && Math.Abs(ra.BrakeBias - 54.5) < 0.01, Coaching.ToJson(ra));

        for (int i = 0; i < n; i++)
        {
            spd[i] = 45.0; onT[i] = 1.0; tc1[i] = 0.0; tc2[i] = 0.0;
            absA[i] = 0.0; str[i] = 0.0; thr[i] = 0.0; brk[i] = 0.0;
            if (i < 150) { brk[i] = 0.60 - 0.003 * i; str[i] = 0.35; }
            else { thr[i] = 0.98; }
        }
        PhysicsReport rb = Coaching.AnalyzeArrays(spd, thr, brk, str, absA, onT, tc1, tc2, null, bb, 60);
        string cjb = Coaching.ToJson(rb);
        Check("Non-ABS car hides phantom ABS (hasAbsSystem=false, absActivePct=null)", !rb.HasAbsSystem && cjb.Contains("\"hasAbsSystem\":false") && cjb.Contains("\"absActivePct\":null"), cjb);
        Check("Zero blind -1 click TC1 slop on clean laps", !rb.TcAdvice.Contains("-1 click"), rb.TcAdvice);

        Check("ClassifyDiscipline short oval -> oval", Coaching.ClassifyDiscipline("short oval", "Thompson") == "oval", Coaching.ClassifyDiscipline("short oval", "Thompson"));
        Check("ClassifyDiscipline dirt oval -> dirt_oval", Coaching.ClassifyDiscipline("dirt oval", "Limaland") == "dirt_oval", Coaching.ClassifyDiscipline("dirt oval", "Limaland"));
        Check("ClassifyDiscipline road course -> road", Coaching.ClassifyDiscipline("road course", "Daytona Road") == "road", Coaching.ClassifyDiscipline("road course", "Daytona Road"));

        Console.WriteLine(string.Format("Phase 5 tests: {0} passed, {1} failed", pass, fail));
        return fail == 0 ? 0 : 1;
    }
}
'@

Set-Content -Path (Join-Path $tmp 'Harness.cs') -Value $harness -Encoding UTF8
$exe = Join-Path $tmp 'phase5-test.exe'
& $csc /nologo /target:exe /optimize+ /r:System.Web.Extensions.dll "/out:$exe" `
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
