# racelive-test.ps1 (1000x R1, docs\rework\1000x\PLAN.md section 3) - the race part's timing keys (dash\src\racelive.cs, the live view in
# dash\src\field.cs, statebuilder.cs RacePart) on Peter's REAL race of 14 Nov 21:27 (Road Atlanta, 19 GR86s).
# OFFLINE: a throw-away exe built from dash\src (the build.ps1 list) + tests\racelive-main.cs. No port, no SDK, no iRacing, no live irdash.
# The feed: every car from irdash's field log of that night (tests\fixtures\f20261114-212650-2.json), interpolated between its logged
# crossings; his lap clock and session-best delta from the .ibt when it is on this PC; the session YAML tests\fixtures\race-14nov-sessioninfo.yaml.
# Checks: board gap/int within 3 ms of the log (with F2Time, and without = field.cs's line crossings), the board's shape, fastest, grid,
# gained, rejoin, the relative's rows / lap relationship / gaps next to a lapped car, a stale F2Time never moves the relative, sectors
# against SplitTimeInfo, practice and qualifying null-safety, the race part under 8 KB for 24 cars.
#   powershell -ExecutionPolicy Bypass -File tests\racelive-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { $me = [Diagnostics.Process]::GetCurrentProcess(); $me.PriorityClass = 'BelowNormal'; $me.ProcessorAffinity = [IntPtr]3 } catch { }
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok   $what" } else { $script:fail++; "  FAIL $what $why" } }
$tmp = Join-Path $env:TEMP ('racelive-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
$fx = Join-Path $root 'tests\fixtures'
$log = Join-Path $fx 'f20261114-212650-2.json'; $yaml = Join-Path $fx 'race-14nov-sessioninfo.yaml'
$ibt = 'C:\Users\peter\OneDrive\Documents\iRacing\telemetry\toyotagr86_roadatlanta full 2026-11-14 21-27-47.ibt'

'1000x R1 race live (offline)'
try {
  Assert-RigFree -Where '0. compile'
  'Section 0. the harness and the source'
  $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  $b = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
  $srcs = @([regex]::Matches($b, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) })
  $srcs += @([regex]::Matches($b, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) })
  $srcs += (Join-Path $PSScriptRoot 'racelive-main.cs')
  $exe = Join-Path $tmp 'racelive.exe'
  $cout = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.RaceLiveMain "/out:$exe" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll @srcs 2>&1 | Out-String
  ok "the harness (dash\src + tests\racelive-main.cs, $($srcs.Count) files) compiles" (Test-Path $exe) ($cout -split "`n" | Select-String 'error' | Select-Object -First 5 | Out-String)
  ok 'racelive.cs is in the build list' ($b -match '"\$d\\src\\racelive\.cs"')
  $rl = [IO.File]::ReadAllText((Join-Path $root 'dash\src\racelive.cs'))
  $sb = [IO.File]::ReadAllText((Join-Path $root 'dash\src\statebuilder.cs'))
  $sdk = [IO.File]::ReadAllText((Join-Path $root 'dash\src\sdkreader.cs'))
  ok 'racelive.cs stays C# 5 (no $", ?., nameof, out var) and writes JSON by hand (Json_.S, no serializer)' (-not ($rl -match '(^|[\s(=,+])\$"|\?\.[A-Za-z]|nameof\(|out var |JavaScriptSerializer'))
  ok 'the relative never reads CarIdxF2Time (only the board''s RaceGap does)' ($rl -match '(?s)static double RaceGap.*CarIdxF2Time.*static void Relative' -and -not ($rl -match '(?s)static void Relative.*CarIdxF2Time'))
  ok 'the SDK reader feeds RaceLive every frame, after the session parse and the fuel tracker' ($sdk -match '(?s)ParseSession\(f\);\s*FeedFuel\(f\);\s*try \{ RaceLive\.Feed\(f, Session\);')
  ok 'RacePart appends RaceLive''s keys and fills pit.rejoin from it' ($sb -match 'live = RaceLive\.Json\(f, s, me, lossS, out rejoin\)' -and $sb -match '"rejoin\\":"\)\.Append\(rejoin\)')
  ok 'board lap times come from field.cs''s live view first (the one source of lap times)' ($rl -match 'RaceField\.LiveView' -and $rl -match 'fl != null && fl\.Last > 0 \? fl\.Last')
  ok 'the fixtures are here (field log, session YAML)' ((Test-Path $log) -and (Test-Path $yaml))

  if ((Test-Path $exe) -and (Test-Path $log)) {
    Assert-RigFree -Where '1-5. run'
    $ibtArg = if (Test-Path $ibt) { $ibt } else { '-' }
    $p = New-Object Diagnostics.ProcessStartInfo $exe
    $p.Arguments = "`"$log`" `"$yaml`" `"$ibtArg`" `"$tmp`""; $p.UseShellExecute = $false; $p.RedirectStandardOutput = $true; $p.CreateNoWindow = $true
    $pr = [Diagnostics.Process]::Start($p); try { $pr.PriorityClass = 'BelowNormal'; $pr.ProcessorAffinity = [IntPtr]3 } catch { }
    $lines = $pr.StandardOutput.ReadToEnd() -split "`r?`n"; $pr.WaitForExit()
    foreach ($l in $lines) {
      if ($l -match '^\s+ok\s+(.*)') { ok $Matches[1] $true } elseif ($l -match '^\s+FAIL\s+(.*)') { ok $Matches[1] $false } elseif ($l -match '^(Section|\s+info)') { $l }
    }
    ok 'the harness ran to the end' ($lines -contains 'DONE') (($lines | Select-Object -Last 8) -join ' | ')

    Assert-RigFree -Where '11. stability'
    'Section 11. formation-lap grid lock, pit-exit stability, majority-posted guard, and S/F wrap desync'
    $stabCs = Join-Path $tmp 'racelive-stability.cs'
    $stabCode = @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class RaceLiveStabilityTest
    {
        static int pass, fail;
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly JavaScriptSerializer J = new JavaScriptSerializer { MaxJsonLength = 16 * 1024 * 1024 };

        static void Ok(string what, bool cond, string why)
        {
            if (cond) { pass++; Console.WriteLine("  ok   " + what); }
            else { fail++; Console.WriteLine("  FAIL " + what + (string.IsNullOrEmpty(why) ? "" : "  (" + why + ")")); }
        }

        static Dictionary<string, object> Obj(string json) { try { return J.DeserializeObject(json) as Dictionary<string, object>; } catch { return null; } }
        static object[] Arr(Dictionary<string, object> o, string k) { return o != null && o.ContainsKey(k) ? o[k] as object[] : null; }
        static Dictionary<string, object> D(object o) { return o as Dictionary<string, object>; }
        static int Int(object o) { return Convert.ToInt32(o, Inv); }

        sealed class FB
        {
            public Frame F = new Frame(); List<byte> data = new List<byte>();
            public FB(string yaml) { F.Connected = true; F.Vars = new Dictionary<string, VarDef>(); F.SessionYaml = yaml; F.SessionVersion = 1; }
            void Add(string n, int type, int count, byte[] b) { VarDef d = new VarDef(); d.Name = n; d.Type = type; d.Count = count; d.Offset = data.Count; data.AddRange(b); F.Vars[n] = d; }
            public void D(string n, double v) { Add(n, 5, 1, BitConverter.GetBytes(v)); }
            public void I(string n, int v) { Add(n, 2, 1, BitConverter.GetBytes(v)); }
            public void B(string n, bool v) { Add(n, 1, 1, new[] { (byte)(v ? 1 : 0) }); }
            public void AF(string n, double[] v) { byte[] b = new byte[256]; for (int i = 0; i < 64; i++) Array.Copy(BitConverter.GetBytes((float)v[i]), 0, b, i * 4, 4); Add(n, 4, 64, b); }
            public void AI(string n, int[] v) { byte[] b = new byte[256]; for (int i = 0; i < 64; i++) Array.Copy(BitConverter.GetBytes(v[i]), 0, b, i * 4, 4); Add(n, 2, 64, b); }
            public void AB(string n, bool[] v) { byte[] b = new byte[64]; for (int i = 0; i < 64; i++) b[i] = (byte)(v[i] ? 1 : 0); Add(n, 1, 64, b); }
            public Frame Done() { data.AddRange(new byte[8]); F.Data = data.ToArray(); return F; }
        }

        static Frame MakeFrame(string yaml, int sessNum, double t, int state, int me, double[] pct, int[] lap, int[] lc, int[] pos, int[] cpos, int[] surf, bool[] pit)
        {
            FB b = new FB(yaml);
            double[] est = new double[64];
            for (int i = 0; i < 64; i++) est[i] = pct[i] >= 0 ? pct[i] * 90.0 : 0;
            b.D("SessionTime", t); b.I("SessionNum", sessNum); b.I("SessionState", state);
            b.I("PlayerCarIdx", me); b.B("IsOnTrack", true); b.B("IsReplayPlaying", false);
            b.I("SessionFlags", state == 4 ? 0x4 : 0x200);
            b.I("Lap", Math.Max(0, lap[me])); b.I("LapCompleted", Math.Max(0, lc[me]));
            b.D("LapDistPct", pct[me] >= 0 ? pct[me] : 0); b.B("OnPitRoad", pit[me]);
            b.AF("CarIdxLapDistPct", pct); b.AI("CarIdxLap", lap); b.AI("CarIdxLapCompleted", lc);
            b.AI("CarIdxPosition", pos); b.AI("CarIdxClassPosition", cpos);
            b.AI("CarIdxTrackSurface", surf); b.AB("CarIdxOnPitRoad", pit);
            b.AF("CarIdxEstTime", est);
            return b.Done();
        }

        static void Blank(out double[] pct, out int[] lap, out int[] lc, out int[] pos, out int[] cpos, out int[] surf, out bool[] pit)
        {
            pct = new double[64]; lap = new int[64]; lc = new int[64]; pos = new int[64]; cpos = new int[64]; surf = new int[64]; pit = new bool[64];
            for (int i = 0; i < 64; i++) { pct[i] = -1; lap[i] = -1; lc[i] = -1; surf[i] = -1; }
        }

        static Dictionary<string, object> StepAndPart(Frame f, SdkSession s)
        {
            RaceLive.Feed(f, s);
            return Obj(StateBuilder.RacePart(f, s, true));
        }

        static string OrderStr(object[] board, int take)
        {
            List<string> ids = new List<string>();
            for (int i = 0; i < Math.Min(take, board.Length); i++) ids.Add(Int(D(board[i])["idx"]).ToString(Inv));
            return string.Join(",", ids.ToArray());
        }

        static int Main(string[] args)
        {
            string yamlPath = args[0], tmp = args[1];
            Log.FilePath = Path.Combine(tmp, "racelive-stab.log");
            Corners.DataRoot = tmp;
            RaceField.Init(tmp);
            string yaml = File.ReadAllText(yamlPath, Encoding.GetEncoding(28591));
            SdkSession s = SdkSession.Parse(yaml, 1);
            int me = s.PlayerIdx;

            // Official grid order from QualifyResultsInfo (19 cars)
            List<int> gridOrder = new List<int>();
            foreach (SdkDriver d in s.Drivers)
                if (d != null && !d.IsPaceCar && !d.IsSpectator && s.Grid.ContainsKey(d.Idx)) gridOrder.Add(d.Idx);
            gridOrder.Sort(delegate (int a, int b) { return s.Grid[a][0].CompareTo(s.Grid[b][0]); });
            int c0 = gridOrder[0], c1 = gridOrder[1], c2 = gridOrder[2], c3 = gridOrder[3], c4 = gridOrder[4];

            // ---- 1. S/F wrap desync: pct wraps 4 ticks BEFORE CarIdxLapCompleted increments ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                bool ordOk = true, downOk = true; string why = "";
                double[] p0 = { 0.992, 0.970, 0.950, 0.920, 0.890 };
                int[] ids = { c0, c1, c2, c3, c4 };
                for (int tick = 0; tick <= 6; tick++)
                {
                    double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                    Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                    for (int k = 0; k < 5; k++)
                    {
                        int id = ids[k]; surf[id] = 3;
                        double raw = p0[k] + tick * 0.004;
                        if (k == 0)
                        {
                            // Car 0 crosses S/F on tick 2 (0.992 -> 0.996 -> 0.000 -> 0.004 -> 0.008 -> 0.012 -> 0.016)
                            // CarIdxLapCompleted lags until tick 6 (4 ticks stale at lc=4!)
                            pct[id] = raw >= 1.0 ? raw - 1.0 : raw;
                            lc[id] = tick >= 6 ? 5 : 4;
                            lap[id] = lc[id] + 1;
                        }
                        else
                        {
                            pct[id] = raw; lc[id] = 4; lap[id] = 5;
                        }
                    }
                    Dictionary<string, object> po = StepAndPart(MakeFrame(yaml, 2, 300.0 + tick * 0.05, 4, me, pct, lap, lc, pos, cpos, surf, pit), s);
                    object[] board = Arr(po, "board");
                    string got = OrderStr(board, 5), want = c0 + "," + c1 + "," + c2 + "," + c3 + "," + c4;
                    if (got != want) { ordOk = false; if (why.Length == 0) why = "tick " + tick + " order " + got + " != " + want; }
                    for (int k = 0; k < 5; k++) if (Int(D(board[k])["down"]) != 0) { downOk = false; if (why.Length == 0) why = "tick " + tick + " row " + k + " down=" + D(board[k])["down"]; }
                }
                Ok("S/F wrap desync (pct wraps 4 ticks before lc increments): order locked and down stays 0 on every tick", ordOk && downOk, why);
            }

            // ---- 2. S/F wrap desync: CarIdxLapCompleted increments 3 ticks BEFORE pct wraps ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                bool ordOk = true, downOk = true; string why = "";
                int[] ids = { c0, c1, c2, c3, c4 };
                // First: trailing car c2 gets lc=5 early (ticks 1..3) while pct=0.992..0.998, then wraps on tick 4; leader c0 also gets lc=5 early on tick 1
                double[] baseP = { 0.990, 0.980, 0.988, 0.950, 0.920 };
                // Keep c0 > c1 > c2 > c3 > c4 monotonically
                baseP = new[] { 0.994, 0.990, 0.986, 0.950, 0.920 };
                for (int tick = 0; tick <= 6; tick++)
                {
                    double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                    Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                    for (int k = 0; k < 5; k++)
                    {
                        int id = ids[k]; surf[id] = 3;
                        double raw = baseP[k] + tick * 0.002;
                        pct[id] = raw >= 1.0 ? raw - 1.0 : raw;
                        if (k == 0) lc[id] = tick >= 1 ? 5 : 4;                     // leader lc early on ticks 1..2 (wraps on tick 3)
                        else if (k == 2) lc[id] = tick >= 2 ? 5 : 4;                // P3 lc early on ticks 2..6 (pct 0.990..0.998, never wraps yet!)
                        else lc[id] = raw >= 1.0 ? 5 : 4;
                        lap[id] = lc[id] + 1;
                    }
                    Dictionary<string, object> po = StepAndPart(MakeFrame(yaml, 2, 400.0 + tick * 0.05, 4, me, pct, lap, lc, pos, cpos, surf, pit), s);
                    object[] board = Arr(po, "board");
                    string got = OrderStr(board, 5), want = c0 + "," + c1 + "," + c2 + "," + c3 + "," + c4;
                    if (got != want) { ordOk = false; if (why.Length == 0) why = "tick " + tick + " order " + got + " != " + want; }
                    for (int k = 0; k < 5; k++) if (Int(D(board[k])["down"]) != 0) { downOk = false; if (why.Length == 0) why = "tick " + tick + " row " + k + " down=" + D(board[k])["down"]; }
                }
                Ok("S/F wrap desync (lc increments 3 ticks before pct wraps): P3 never jumps P1 and leader early lc never flickers down", ordOk && downOk, why);
            }

            // ---- 3. Rolling start green-flag transition (lc -1 -> 0 with mixed desyncs) ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                bool ordOk = true; string why = "";
                int[] ids = { c0, c1, c2, c3, c4 };
                double[] baseP = { 0.992, 0.986, 0.980, 0.950, 0.930 };
                for (int tick = 0; tick <= 6; tick++)
                {
                    double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                    Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                    for (int k = 0; k < 5; k++)
                    {
                        int id = ids[k]; surf[id] = 3;
                        double raw = baseP[k] + tick * 0.004;
                        pct[id] = raw >= 1.0 ? raw - 1.0 : raw;
                        if (k == 0) lc[id] = tick >= 5 ? 0 : -1;                    // pct wraps tick 2, lc catches up tick 5
                        else if (k == 1) lc[id] = tick >= 2 ? 0 : -1;               // lc early tick 2, pct wraps tick 4
                        else lc[id] = raw >= 1.0 ? 0 : -1;
                        lap[id] = lc[id] + 1;
                    }
                    Dictionary<string, object> po = StepAndPart(MakeFrame(yaml, 2, 500.0 + tick * 0.05, 4, me, pct, lap, lc, pos, cpos, surf, pit), s);
                    object[] board = Arr(po, "board");
                    string got = OrderStr(board, 5), want = c0 + "," + c1 + "," + c2 + "," + c3 + "," + c4;
                    if (got != want) { ordOk = false; if (why.Length == 0) why = "tick " + tick + " order " + got + " != " + want; }
                }
                Ok("rolling start green transition (lc -1 -> 0 with both wrap desyncs): order stays rock solid", ordOk, why);
            }

            // ---- 4. Formation lap half-across-S/F & weaving: locked to QualifyResultsInfo grid order ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                bool ordOk = true, downOk = true, pOk = true, qOk = true, relLapOk = true; string why = "";
                string wantAll = string.Join(",", gridOrder.ConvertAll(delegate (int x) { return x.ToString(Inv); }).ToArray());
                for (int frame = 0; frame < 4; frame++)
                {
                    double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                    Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                    for (int k = 0; k < gridOrder.Count; k++)
                    {
                        int id = gridOrder[k]; surf[id] = 3; lc[id] = -1; lap[id] = 0;
                        // Front half already crossed S/F (0.02..0.15), back half still behind S/F (0.85..0.98) — AND weaving swaps pcts between frames!
                        bool front = k < 9;
                        double jitter = ((k + frame) % 2 == 0) ? 0.015 : -0.015;
                        pct[id] = front ? (0.14 - k * 0.012 + jitter) : (0.97 - (k - 9) * 0.01 + jitter);
                        if (pct[id] < 0) pct[id] += 1.0; if (pct[id] >= 1.0) pct[id] -= 1.0;
                    }
                    Dictionary<string, object> po = StepAndPart(MakeFrame(yaml, 2, 100.0 + frame * 0.5, 3, me, pct, lap, lc, pos, cpos, surf, pit), s);
                    object[] board = Arr(po, "board");
                    string gotAll = OrderStr(board, gridOrder.Count);
                    if (gotAll != wantAll) { ordOk = false; if (why.Length == 0) why = "frame " + frame + " order " + gotAll; }
                    for (int k = 0; k < board.Length; k++)
                    {
                        Dictionary<string, object> r = D(board[k]);
                        if (Int(r["p"]) != k + 1 || Int(r["cp"]) != k + 1) pOk = false;
                        if (Int(r["down"]) != 0) downOk = false;
                    }
                    if (!D(board[0]).ContainsKey("q")) qOk = false;
                    object[] rel = Arr(po, "rel");
                    if (rel != null) foreach (object ro in rel) if (Int(D(ro)["lap"]) != 0) relLapOk = false;
                }
                Ok("formation lap (half across S/F, half behind S/F, weaving): locked to official grid order, p/cp 1..19, down 0, q present, rel lap 0", ordOk && pOk && downOk && qOk && relLapOk, why);
            }

            // ---- 5. Grid countdown stability (SessionState 2: cars clicking GRID one by one never shuffle board) ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                bool ordOk = true; string why = "";
                string wantAll = string.Join(",", gridOrder.ConvertAll(delegate (int x) { return x.ToString(Inv); }).ToArray());
                for (int step = 0; step < 4; step++)
                {
                    double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                    Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                    // Back-of-grid cars click GRID first (P18, P15, P10...) while P1 hasn't clicked GRID yet
                    for (int k = gridOrder.Count - 1; k >= gridOrder.Count - (step + 1) * 4 && k >= 0; k--)
                    {
                        int id = gridOrder[k]; surf[id] = 3; pct[id] = 0.90 + (gridOrder.Count - k) * 0.002; lc[id] = -1; lap[id] = 0;
                    }
                    Dictionary<string, object> po = StepAndPart(MakeFrame(yaml, 2, 50.0 + step * 1.0, 2, me, pct, lap, lc, pos, cpos, surf, pit), s);
                    string gotAll = OrderStr(Arr(po, "board"), gridOrder.Count);
                    if (gotAll != wantAll) { ordOk = false; if (why.Length == 0) why = "step " + step + " order " + gotAll; }
                }
                Ok("grid countdown (SessionState 2): cars clicking GRID from the back never shuffle the official starting grid", ordOk, why);
            }

            // ---- 6. Pit-exit & pit-lane starter stability during formation lap ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                int pitExitCar = gridOrder[1];      // P2 qualifier rolling out of pit lane ahead of S/F!
                int pitStallCar = gridOrder[4];     // P5 qualifier sitting in pit stall
                int missedCar = gridOrder[11];      // P12 qualifier never loaded in
                for (int k = 0; k < gridOrder.Count; k++)
                {
                    int id = gridOrder[k];
                    if (id == missedCar) continue;
                    if (id == pitExitCar) { pct[id] = 0.08; lc[id] = 0; lap[id] = 1; surf[id] = 2; pit[id] = true; }
                    else if (id == pitStallCar) { pct[id] = 0.99; lc[id] = -1; lap[id] = 0; surf[id] = 1; pit[id] = true; }
                    else { pct[id] = 0.95 - k * 0.003; lc[id] = -1; lap[id] = 0; surf[id] = 3; pit[id] = false; }
                }
                Dictionary<string, object> po = StepAndPart(MakeFrame(yaml, 2, 120.0, 3, me, pct, lap, lc, pos, cpos, surf, pit), s);
                object[] board = Arr(po, "board");
                List<int> expect = new List<int>();
                foreach (int id in gridOrder) if (id != pitExitCar && id != pitStallCar && id != missedCar) expect.Add(id);
                expect.Add(pitExitCar); expect.Add(pitStallCar); expect.Add(missedCar);
                string want = string.Join(",", expect.ConvertAll(delegate (int x) { return x.ToString(Inv); }).ToArray());
                string got = OrderStr(board, expect.Count);
                bool chipsOk = Convert.ToString(D(board[16])["chip"]) == "PIT" && Convert.ToString(D(board[17])["chip"]) == "PIT";
                Ok("formation pit-lane starters (even ahead of S/F at lc=0, pct=0.08) stay at tail of class, never jumping P1", got == want && chipsOk, "got " + got + " vs " + want);
            }

            // ---- 7. Partial CarIdxPosition leak guard (1 stray car with Pos=1 never flips posted) ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                for (int k = 0; k < gridOrder.Count; k++)
                {
                    int id = gridOrder[k]; surf[id] = 3; lc[id] = 1; lap[id] = 2; pct[id] = 0.60 - k * 0.02;
                }
                // Stray leak: P15 car gets CarIdxPosition=1 while all other 18 cars have 0!
                pos[gridOrder[14]] = 1; cpos[gridOrder[14]] = 1;
                Dictionary<string, object> poLeak = StepAndPart(MakeFrame(yaml, 2, 600.0, 4, me, pct, lap, lc, pos, cpos, surf, pit), s);
                object[] bLeak = Arr(poLeak, "board");
                bool leakBlocked = Int(D(bLeak[0])["idx"]) == gridOrder[0] && Int(D(bLeak[14])["idx"]) == gridOrder[14] && Int(D(bLeak[14])["p"]) == 15;
                // Now genuine majority (12 of 19 active cars) post CarIdxPosition (reversed top 3 to verify posted takes over!)
                pos[gridOrder[14]] = 0; cpos[gridOrder[14]] = 0;
                pos[gridOrder[2]] = 1; cpos[gridOrder[2]] = 1;
                pos[gridOrder[1]] = 2; cpos[gridOrder[1]] = 2;
                pos[gridOrder[0]] = 3; cpos[gridOrder[0]] = 3;
                for (int k = 3; k < 12; k++) { pos[gridOrder[k]] = k + 1; cpos[gridOrder[k]] = k + 1; }
                Dictionary<string, object> poMaj = StepAndPart(MakeFrame(yaml, 2, 600.5, 4, me, pct, lap, lc, pos, cpos, surf, pit), s);
                object[] bMaj = Arr(poMaj, "board");
                bool majActive = Int(D(bMaj[0])["idx"]) == gridOrder[2] && Int(D(bMaj[0])["p"]) == 1 && Int(D(bMaj[2])["idx"]) == gridOrder[0] && Int(D(bMaj[2])["p"]) == 3;
                Ok("partial CarIdxPosition guard: 1 stray Pos=1 ignored (no shuffle, no duplicate P1); 12/19 majority activates posted order", leakBlocked && majActive,
                    "leak=" + OrderStr(bLeak, 3) + " p15=" + D(bLeak[14])["p"] + " maj=" + OrderStr(bMaj, 3));
            }

            // ---- 8. Multiclass formation-lap pit-lane starter stays at tail of its own class ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                string mcYaml =
                    "WeekendInfo:\n TrackDisplayName: MultiTest\n TrackLength: 4.0000 km\n NumCarClasses: 2\n" +
                    "SessionInfo:\n CurrentSessionNum: 0\n Sessions:\n - SessionNum: 0\n   SessionType: Race\n   SessionLaps: 20\n   SessionTime: 1800.0000 sec\n" +
                    "QualifyResultsInfo:\n Results:\n" +
                    " - Position: 0\n   ClassPosition: 0\n   CarIdx: 1\n   FastestTime: 80.1000\n" +
                    " - Position: 1\n   ClassPosition: 1\n   CarIdx: 2\n   FastestTime: 80.4000\n" +
                    " - Position: 2\n   ClassPosition: 2\n   CarIdx: 3\n   FastestTime: 80.9000\n" +
                    " - Position: 3\n   ClassPosition: 0\n   CarIdx: 4\n   FastestTime: 92.1000\n" +
                    " - Position: 4\n   ClassPosition: 1\n   CarIdx: 5\n   FastestTime: 92.5000\n" +
                    "DriverInfo:\n DriverCarIdx: 1\n Drivers:\n" +
                    " - CarIdx: 1\n   UserName: Alpha One\n   CarNumber: \"1\"\n   CarClassID: 100\n   CarClassRelSpeed: 100\n   CarClassEstLapTime: 80.0\n   CarIsPaceCar: 0\n   IsSpectator: 0\n" +
                    " - CarIdx: 2\n   UserName: Alpha Two\n   CarNumber: \"2\"\n   CarClassID: 100\n   CarClassRelSpeed: 100\n   CarClassEstLapTime: 80.0\n   CarIsPaceCar: 0\n   IsSpectator: 0\n" +
                    " - CarIdx: 3\n   UserName: Alpha Three\n   CarNumber: \"3\"\n   CarClassID: 100\n   CarClassRelSpeed: 100\n   CarClassEstLapTime: 80.0\n   CarIsPaceCar: 0\n   IsSpectator: 0\n" +
                    " - CarIdx: 4\n   UserName: Beta One\n   CarNumber: \"4\"\n   CarClassID: 200\n   CarClassRelSpeed: 80\n   CarClassEstLapTime: 92.0\n   CarIsPaceCar: 0\n   IsSpectator: 0\n" +
                    " - CarIdx: 5\n   UserName: Beta Two\n   CarNumber: \"5\"\n   CarClassID: 200\n   CarClassRelSpeed: 80\n   CarClassEstLapTime: 92.0\n   CarIsPaceCar: 0\n   IsSpectator: 0\n";
                SdkSession ms = SdkSession.Parse(mcYaml, 9);
                double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                pct[1] = 0.02; lc[1] = -1; lap[1] = 0; surf[1] = 3;
                pct[2] = 0.10; lc[2] = 0;  lap[2] = 1; surf[2] = 2; pit[2] = true; // Class A P2 in pit lane ahead of S/F!
                pct[3] = 0.96; lc[3] = -1; lap[3] = 0; surf[3] = 3;
                pct[4] = 0.92; lc[4] = -1; lap[4] = 0; surf[4] = 3;
                pct[5] = 0.90; lc[5] = -1; lap[5] = 0; surf[5] = 3;
                Dictionary<string, object> po = StepAndPart(MakeFrame(mcYaml, 0, 100.0, 3, 1, pct, lap, lc, pos, cpos, surf, pit), ms);
                object[] board = Arr(po, "board");
                string got = OrderStr(board, 5);
                bool cpOk = Int(D(board[0])["cp"]) == 1 && Int(D(board[1])["cp"]) == 2 && Int(D(board[2])["cp"]) == 3 && Convert.ToString(D(board[2])["chip"]) == "PIT" && Int(D(board[3])["cp"]) == 1 && Int(D(board[4])["cp"]) == 2;
                Ok("multiclass formation: Class A pit-lane car sits at tail of Class A (cp 3, PIT), never jumping P1, Class B follows in grid order", got == "1,3,2,4,5" && cpOk, "got " + got);
            }

            // ---- 9. Relative lap indicator stability across S/F wrap desync + tow/timeout recovery ----
            {
                RaceField.TestReset(); RaceLive.Reset();
                int rival = c0 == me ? c1 : c0;
                bool relOk = true; string why = "";
                for (int tick = 0; tick <= 4; tick++)
                {
                    double[] pct; int[] lap, lc, pos, cpos, surf; bool[] pit;
                    Blank(out pct, out lap, out lc, out pos, out cpos, out surf, out pit);
                    surf[me] = 3; surf[rival] = 3;
                    pct[me] = 0.992 + tick * 0.0015; lc[me] = 4; lap[me] = 5;
                    double rp = 0.995 + tick * 0.004;
                    pct[rival] = rp >= 1.0 ? rp - 1.0 : rp;
                    lc[rival] = tick >= 4 ? 5 : 4;                          // rival wraps tick 2, lc lags until tick 4
                    lap[rival] = lc[rival] + 1;
                    Dictionary<string, object> po = StepAndPart(MakeFrame(yaml, 2, 700.0 + tick * 0.05, 4, me, pct, lap, lc, pos, cpos, surf, pit), s);
                    object[] rel = Arr(po, "rel");
                    foreach (object ro in rel)
                    {
                        Dictionary<string, object> r = D(ro);
                        if (Int(r["idx"]) == rival && Int(r["lap"]) != 0) { relOk = false; why = "tick " + tick + " rival rel lap=" + r["lap"]; }
                    }
                }
                // Timeout / tow recovery: after > 3s with stale lc or tow to pit stall, LcOff expires cleanly
                double[] pct2; int[] lap2, lc2, pos2, cpos2, surf2; bool[] pit2;
                Blank(out pct2, out lap2, out lc2, out pos2, out cpos2, out surf2, out pit2);
                surf2[me] = 3; pct2[me] = 0.01; lc2[me] = 5; lap2[me] = 6;
                surf2[rival] = 1; pit2[rival] = true; pct2[rival] = 0.95; lc2[rival] = 4; lap2[rival] = 5;
                Dictionary<string, object> poTow = StepAndPart(MakeFrame(yaml, 2, 704.0, 4, me, pct2, lap2, lc2, pos2, cpos2, surf2, pit2), s);
                object[] bTow = Arr(poTow, "board");
                bool towOk = Int(D(bTow[0])["idx"]) == me;
                Ok("relative lap indicator stays 0 across S/F wrap desync, and tow/timeout resets wrap offset cleanly", relOk && towOk, why);
            }

            Console.WriteLine("  " + pass + " passed, " + fail + " failed");
            Console.WriteLine("DONE");
            return fail > 0 ? 1 : 0;
        }
    }
}
'@
    [IO.File]::WriteAllText($stabCs, $stabCode, [Text.Encoding]::UTF8)
    $stabSrcs = @($srcs | Where-Object { $_ -notlike '*racelive-main.cs' }) + $stabCs
    $stabExe = Join-Path $tmp 'racelive-stability.exe'
    $scout = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.RaceLiveStabilityTest "/out:$stabExe" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll @stabSrcs 2>&1 | Out-String
    ok 'the stability harness compiles' (Test-Path $stabExe) ($scout -split "`n" | Select-String 'error' | Select-Object -First 5 | Out-String)
    if (Test-Path $stabExe) {
      $sp = New-Object Diagnostics.ProcessStartInfo $stabExe
      $sp.Arguments = "`"$yaml`" `"$tmp`""; $sp.UseShellExecute = $false; $sp.RedirectStandardOutput = $true; $sp.CreateNoWindow = $true
      $spr = [Diagnostics.Process]::Start($sp); try { $spr.PriorityClass = 'BelowNormal'; $spr.ProcessorAffinity = [IntPtr]3 } catch { }
      $slines = $spr.StandardOutput.ReadToEnd() -split "`r?`n"; $spr.WaitForExit()
      foreach ($l in $slines) {
        if ($l -match '^\s+ok\s+(.*)') { ok $Matches[1] $true } elseif ($l -match '^\s+FAIL\s+(.*)') { ok $Matches[1] $false } elseif ($l -match '^(Section|\s+info)') { $l }
      }
      ok 'the stability harness ran to the end' ($slines -contains 'DONE') (($slines | Select-Object -Last 8) -join ' | ')
    }
  }
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
"`n$($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0) { exit 1 }
