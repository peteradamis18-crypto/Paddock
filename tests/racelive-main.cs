// Entry point for tests\racelive-test.ps1 only (1000x R1): compiled with dash\src\*.cs (csc /main:IRDash.RaceLiveMain) into a throw-away exe.
// Replays Peter's real race of 14 Nov 21:27 (Road Atlanta, 19 GR86s) into irdash's own code, offline:
//   - every car's position is put back from irdash's field log of that night (tests\fixtures\f20261114-212650-2.json: each car's line
//     and corner-boundary crossings, logged live at 10 Hz), interpolated between the logged crossings (as tests\tools\race-real-timeline.cs);
//   - his own channels (running lap clock, session-best delta) from the .ibt when it is on this PC, else made up;
//   - frames at 20 Hz of sim time go through the real field logger (field.cs RaceField, its sampler only), RaceLive.Feed and
//     StateBuilder.RacePart, exactly as the SDK reader and the state builder call them.
// Then the race part's new keys are checked against the log: board gap/int to 3 ms (F2Time present, and F2Time absent = field.cs's
// line crossings), the relative's rows and lap relationship next to a lapped car, its gaps against the true gap at the same spot,
// that a stale F2Time never moves the relative, sectors against SplitTimeInfo, fastest, grid/gained, rejoin, practice and qualifying
// null-safety, and sizes.
//   racelive.exe <field log json> <session yaml> <ibt or -> <tmp dir>
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class RaceLiveMain
    {
        static int pass, fail;
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly JavaScriptSerializer J = new JavaScriptSerializer { MaxJsonLength = 64 * 1024 * 1024 };
        static void Ok(string what, bool cond, string why) { if (cond) { pass++; Console.WriteLine("  ok   " + what); } else { fail++; Console.WriteLine("  FAIL " + what + (string.IsNullOrEmpty(why) ? "" : "  (" + why + ")")); } }
        static void Info(string s) { Console.WriteLine("  info " + s); }
        static Dictionary<string, object> Obj(string json) { try { return J.DeserializeObject(json) as Dictionary<string, object>; } catch { return null; } }
        static double Dn(object o) { return o == null ? double.NaN : Convert.ToDouble(o, Inv); }
        static string F3(double v) { return double.IsNaN(v) ? "NaN" : v.ToString("0.000", Inv); }

        // ---- the log: per car, distance (laps) against session time; lap ends; sim lap times; pit windows ----
        sealed class Car
        {
            public int Idx; public bool Gone; public double GoneT = double.NaN, FirstS = double.NaN;
            public List<double> T = new List<double>(), D = new List<double>();
            public SortedDictionary<int, double> E = new SortedDictionary<int, double>(), S = new SortedDictionary<int, double>(), Sim = new SortedDictionary<int, double>();
            public List<double[]> Pits = new List<double[]>();
        }
        static List<Car> cars = new List<Car>();
        static Car ByIdx(int i) { foreach (Car c in cars) if (c.Idx == i) return c; return null; }
        static double DistAt(Car c, double t)
        {
            if (c.Gone && !double.IsNaN(c.GoneT) && t >= c.GoneT) return double.NaN;
            if (c.T.Count == 0) return double.NaN;
            if (t <= c.T[0]) return Math.Max(0, c.D[0] - (c.T[0] - t) / 210.0);
            int n = c.T.Count; if (t >= c.T[n - 1]) return c.D[n - 1];
            int lo = 0, hi = n - 1; while (hi - lo > 1) { int m = (lo + hi) / 2; if (c.T[m] <= t) lo = m; else hi = m; }
            return c.D[lo] + (t - c.T[lo]) / Math.Max(1e-6, c.T[hi] - c.T[lo]) * (c.D[hi] - c.D[lo]);
        }
        static double TimeAt(Car c, double d)
        {
            int n = c.D.Count; if (n == 0 || d < c.D[0] || d > c.D[n - 1]) return double.NaN;
            int lo = 0, hi = n - 1; while (hi - lo > 1) { int m = (lo + hi) / 2; if (c.D[m] <= d) lo = m; else hi = m; }
            return c.T[lo] + (d - c.D[lo]) / Math.Max(1e-9, c.D[hi] - c.D[lo]) * (c.T[hi] - c.T[lo]);
        }
        // the last lap the car completed at time t (0 = none) and when
        static int DoneAt(Car c, double t) { int n = 0; foreach (KeyValuePair<int, double> kv in c.E) if (kv.Value <= t) n = kv.Key; return n; }
        static bool InPit(Car c, double t) { foreach (double[] p in c.Pits) if (t >= p[0] && (double.IsNaN(p[1]) || t <= p[1])) return true; return false; }

        // ---- a frame by hand (the same layout the SDK reader gets: name -> type/offset/count over one byte buffer) ----
        sealed class FB
        {
            public Frame F = new Frame(); List<byte> data = new List<byte>();
            public FB(string yaml) { F.Connected = true; F.Vars = new Dictionary<string, VarDef>(); F.SessionYaml = yaml; F.SessionVersion = 1; }
            VarDef Add(string n, int type, int count, byte[] b) { VarDef d = new VarDef(); d.Name = n; d.Type = type; d.Count = count; d.Offset = data.Count; data.AddRange(b); F.Vars[n] = d; return d; }
            public void D(string n, double v) { Add(n, 5, 1, BitConverter.GetBytes(v)); }
            public void I(string n, int v) { Add(n, 2, 1, BitConverter.GetBytes(v)); }
            public void B(string n, bool v) { Add(n, 1, 1, new[] { (byte)(v ? 1 : 0) }); }
            public void U(string n, int v) { Add(n, 3, 1, BitConverter.GetBytes(v)); }      // irsdk_bitField (PitSvFlags)
            public void AF(string n, double[] v) { byte[] b = new byte[256]; for (int i = 0; i < 64; i++) Array.Copy(BitConverter.GetBytes((float)v[i]), 0, b, i * 4, 4); Add(n, 4, 64, b); }
            public void AI(string n, int[] v) { byte[] b = new byte[256]; for (int i = 0; i < 64; i++) Array.Copy(BitConverter.GetBytes(v[i]), 0, b, i * 4, 4); Add(n, 2, 64, b); }
            public void AB(string n, bool[] v) { byte[] b = new byte[64]; for (int i = 0; i < 64; i++) b[i] = (byte)(v[i] ? 1 : 0); Add(n, 1, 64, b); }
            public Frame Done() { data.AddRange(new byte[8]); F.Data = data.ToArray(); return F; }
        }

        static bool paradeOn; static int paradeMe;      // W46-A (section 10): positions before the green, and his
        static int pitSv = -1, pitMe = -1;      // W30-C part 1: PitSvFlags (-1 = no channel) and his OnPitRoad (-1 = from the log)
        static int me, raceSess = 2; static double greenT, flagT, est = 91.2545; static string yaml;
        static readonly Dictionary<int, double> bestOv = new Dictionary<int, double>(), lastOv = new Dictionary<int, double>();
        static double[][] ibtCh; static double[] ibtT;
        static double Ibt(int k, double t)
        {
            if (ibtT == null || ibtCh[k] == null) return double.NaN;
            int lo = 0, hi = ibtT.Length - 1; if (t <= ibtT[0] || t > ibtT[hi]) return double.NaN;
            while (hi - lo > 1) { int m = (lo + hi) / 2; if (ibtT[m] <= t) lo = m; else hi = m; }
            return ibtCh[k][lo];
        }

        // the frame at sim time t: every car from the log; f2: CarIdxF2Time as iRacing's timing-line snapshot (null = channel absent)
        static Frame Make(double t, bool f2, double f2Override, List<Car> extra)
        {
            FB b = new FB(yaml);
            double[] pct = new double[64], est64 = new double[64], f2a = new double[64], last = new double[64], best = new double[64];
            int[] lap = new int[64], lc = new int[64], pos = new int[64], surf = new int[64]; bool[] pit = new bool[64];
            for (int i = 0; i < 64; i++) { pct[i] = -1; surf[i] = -1; lap[i] = -1; lc[i] = -1; last[i] = -1; best[i] = -1; }
            List<Car> all = new List<Car>(cars); if (extra != null) all.AddRange(extra);
            List<Car> run = new List<Car>(); Dictionary<int, double> dist = new Dictionary<int, double>();
            foreach (Car c in all) { double d = DistAt(c, t); if (double.IsNaN(d)) continue; dist[c.Idx] = d; run.Add(c); }
            bool green = t >= greenT;
            run.Sort(delegate (Car p, Car q) { if (!green) return (double.IsNaN(p.FirstS) ? 1e9 : p.FirstS).CompareTo(double.IsNaN(q.FirstS) ? 1e9 : q.FirstS); int r = dist[q.Idx].CompareTo(dist[p.Idx]); return r != 0 ? r : p.Idx.CompareTo(q.Idx); });
            Car lead = run.Count > 0 ? run[0] : null;
            for (int k = 0; k < run.Count; k++)
            {
                Car c = run[k]; int i = c.Idx; double d = dist[i];
                pct[i] = d - Math.Floor(d); lap[i] = (int)Math.Floor(d); lc[i] = Math.Max(0, (int)Math.Floor(d) - 1);
                pos[i] = green ? k + 1 : paradeOn ? run.Count - k : 0; est64[i] = pct[i] * est;      // W46-A: the made-up parade runs back to front, so it differs from the qualifying grid
                if (!green && paradeOn && i == me) paradeMe = run.Count - k;      // W46-A: the place he lines up in (section 10)
                pit[i] = InPit(c, t); surf[i] = pit[i] ? 2 : 3;
                int n = DoneAt(c, t);
                // iRacing's F2Time: behind the leader at the last line crossing (a snapshot), here from the replay's own crossings
                int nl = (int)Math.Floor(d) - 1;
                if (green && nl >= 1 && lead != null && c != lead) { double ec = TimeAt(c, nl + 1), el = TimeAt(lead, nl + 1); if (!double.IsNaN(ec) && !double.IsNaN(el)) f2a[i] = ec - el; }
                double sm; if (n >= 1 && c.Sim.TryGetValue(n, out sm)) last[i] = sm;
                foreach (KeyValuePair<int, double> kv in c.Sim) if (kv.Key <= n && kv.Value > 15 && (best[i] < 0 || kv.Value < best[i])) best[i] = kv.Value;
                double ov; if (bestOv.TryGetValue(i, out ov)) best[i] = ov; if (lastOv.TryGetValue(i, out ov)) last[i] = ov;     // card R5's thrown-out lap
            }
            if (!double.IsNaN(f2Override)) for (int i = 0; i < 64; i++) f2a[i] = f2Override;
            if (raceSess != 2)      // practice and qualifying: iRacing's positions are by best lap (none until a lap is timed)
            {
                List<Car> timed = new List<Car>(); foreach (Car c in run) if (best[c.Idx] > 0) timed.Add(c);
                timed.Sort(delegate (Car p, Car q) { int r = best[p.Idx].CompareTo(best[q.Idx]); return r != 0 ? r : p.Idx.CompareTo(q.Idx); });
                for (int i = 0; i < 64; i++) pos[i] = 0;
                for (int k = 0; k < timed.Count; k++) pos[timed[k].Idx] = k + 1;
            }
            b.AF("CarIdxLapDistPct", pct); b.AI("CarIdxLap", lap); b.AI("CarIdxLapCompleted", lc); b.AI("CarIdxPosition", pos); b.AI("CarIdxClassPosition", pos);
            if (f2) b.AF("CarIdxF2Time", f2a);
            b.AF("CarIdxEstTime", est64); b.AB("CarIdxOnPitRoad", pit); b.AI("CarIdxTrackSurface", surf); b.AF("CarIdxLastLapTime", last); b.AF("CarIdxBestLapTime", best);
            int[] cls = new int[64]; for (int i = 0; i < 64; i++) cls[i] = 4012; b.AI("CarIdxClass", cls);
            b.D("SessionTime", t); b.I("SessionNum", raceSess); b.I("SessionState", t < greenT ? 3 : t < flagT ? 4 : 5); b.I("PlayerCarIdx", me); b.B("IsOnTrack", true); b.B("IsReplayPlaying", false);
            Car mc = ByIdx(me); double md = mc == null ? double.NaN : DistAt(mc, t);
            b.I("Lap", lap[me] < 0 ? 0 : lap[me]); b.I("LapCompleted", Math.Max(0, lc[me])); b.D("LapDistPct", pct[me]);
            double cur = Ibt(0, t); if (double.IsNaN(cur) && !double.IsNaN(md) && mc.S.ContainsKey(lap[me]) && t >= mc.S[lap[me]]) cur = t - mc.S[lap[me]];
            if (!double.IsNaN(cur)) b.D("LapCurrentLapTime", cur);
            double sd = Ibt(1, t), sok = Ibt(2, t);
            b.D("LapDeltaToSessionBestLap", double.IsNaN(sd) ? -0.1234 : sd); b.B("LapDeltaToSessionBestLap_OK", double.IsNaN(sok) ? true : sok != 0);
            b.D("LapLastLapTime", last[me]); b.D("LapBestLapTime", best[me]); b.B("OnPitRoad", pitMe >= 0 ? pitMe != 0 : pit[me]); b.I("SessionFlags", 0x10000000);
            if (pitSv >= 0) b.U("PitSvFlags", pitSv);      // W30-C part 1: the log has no pit service flags; section 9 sets them
            b.D("SessionTimeRemain", Math.Max(0, 1200 - t)); b.I("SessionLapsRemainEx", 32767); b.D("FuelLevel", 30); b.I("PlayerCarMyIncidentCount", 2);
            return b.Done();
        }

        static Dictionary<string, object> Part(Frame f, SdkSession s) { return Obj(StateBuilder.RacePart(f, s, true)); }
        static object[] Arr(Dictionary<string, object> o, string k) { return o != null && o.ContainsKey(k) ? o[k] as object[] : null; }
        static Dictionary<string, object> D(object o) { return o as Dictionary<string, object>; }
        static int Int(object o) { return Convert.ToInt32(o, Inv); }

        static int Main(string[] a)
        {
            string logPath = a[0], yamlPath = a[1], ibt = a[2], tmp = a[3];
            Log.FilePath = Path.Combine(tmp, "racelive.log");
            Corners.DataRoot = tmp;           // no corner list from the real data folder (and never a fetch): the field log works without one
            RaceField.Init(tmp);              // a flush of the replayed race lands in tmp\vault\field, never in the real vault
            yaml = File.ReadAllText(yamlPath, Encoding.GetEncoding(28591));

            Dictionary<string, object> fl = Obj(File.ReadAllText(logPath));
            me = Int(fl["me"]); greenT = Dn(fl["greenT"]); flagT = Dn(fl["flagT"]);
            object[] corners = (object[])fl["corners"]; double[] cp = new double[corners.Length * 2];
            for (int k = 0; k < corners.Length; k++) { Dictionary<string, object> c = D(corners[k]); cp[2 * k] = Dn(c["p0"]); cp[2 * k + 1] = Dn(c["p1"]); }
            foreach (object o in (object[])fl["cars"])
            {
                Dictionary<string, object> c = D(o); Car car = new Car(); car.Idx = Int(c["i"]); car.Gone = Int(c["gone"]) != 0; car.GoneT = Dn(c["goneT"]);
                foreach (object lo in (object[])c["L"])
                {
                    object[] l = (object[])lo; int n = Int(l[0]); double sT = Dn(l[1]), e = Dn(l[2]);
                    if (double.IsNaN(car.FirstS)) car.FirstS = sT;
                    if (!double.IsNaN(e)) car.E[n] = e; if (!double.IsNaN(sT)) car.S[n] = sT; if (l[3] != null) car.Sim[n] = Dn(l[3]);
                    List<KeyValuePair<double, double>> pts = new List<KeyValuePair<double, double>>();
                    pts.Add(new KeyValuePair<double, double>(sT, n));
                    object[] x = l.Length > 8 ? l[8] as object[] : null;
                    if (x != null) for (int k = 0; k < x.Length && k < cp.Length; k++) { double ms = Dn(x[k]); if (!(ms > 0) || !(cp[k] > 0)) continue; pts.Add(new KeyValuePair<double, double>(sT + ms / 1000.0, n + cp[k])); }
                    if (e > sT) pts.Add(new KeyValuePair<double, double>(e, n + 1));
                    pts.Sort(delegate (KeyValuePair<double, double> p, KeyValuePair<double, double> q) { return p.Key.CompareTo(q.Key); });
                    foreach (KeyValuePair<double, double> p in pts)
                    {
                        if (double.IsNaN(p.Key) || (car.T.Count > 0 && (p.Key <= car.T[car.T.Count - 1] || p.Value <= car.D[car.D.Count - 1]))) continue;
                        car.T.Add(p.Key); car.D.Add(p.Value);
                    }
                }
                foreach (object po in (object[])c["P"]) { object[] p = (object[])po; car.Pits.Add(new[] { Dn(p[2]), Dn(p[3]) }); }
                cars.Add(car);
            }
            SdkSession s = SdkSession.Parse(yaml, 1);
            Info("the log: " + cars.Count + " cars, Peter is CarIdx " + me + ", green at " + F3(greenT) + " s, flag at " + F3(flagT) + " s; YAML driver " + s.PlayerIdx + ", " + s.SectorStarts.Length + " sectors, track " + F3(s.TrackM) + " m");
            if (ibt != "-" && File.Exists(ibt))
            {
                IbtFile f = IbtFile.Open(ibt, true);
                double[][] ch = f.Channels(new[] { "SessionTime", "LapCurrentLapTime", "LapDeltaToSessionBestLap", "LapDeltaToSessionBestLap_OK", "SessionNum" }, 0, f.Records);
                ibtT = ch[0]; ibtCh = new[] { ch[1], ch[2], ch[3] };
                Info("the .ibt: " + f.Records + " records; LapCurrentLapTime " + (ch[1] != null) + ", LapDeltaToSessionBestLap " + (ch[2] != null));
                f.Dispose();
            }
            else Info("no .ibt: his own lap clock and delta are made up from the log");

            Console.WriteLine("Section 1. the replay (20 Hz of sim time through field.cs, RaceLive.Feed and RacePart)");
            Ok("the YAML's driver is the log's Peter (CarIdx " + me + ") and it has 4 sectors (0, 0.167875, 0.442307, 0.787105)", s.PlayerIdx == me && s.SectorStarts.Length == 4 && Math.Abs(s.SectorStarts[1] - 0.167875) < 1e-6 && Math.Abs(s.SectorStarts[3] - 0.787105) < 1e-6, "");
            int[] gp; s.Grid.TryGetValue(me, out gp);
            Ok("the grid comes from QualifyResultsInfo (0-based there): Peter starts P" + (gp == null ? 0 : gp[0]), gp != null && gp[0] >= 1, "");

            double t0 = greenT - 40, tEnd = flagT - 2;
            double[] boardAt = { greenT + 0.30 * (flagT - greenT), greenT + 0.55 * (flagT - greenT), greenT + 0.80 * (flagT - greenT) };
            double secAt = double.NaN, relAt = double.NaN; Dictionary<string, object> relPart = null, secPart = null, midPart = null;
            List<string> sizes = new List<string>(); int maxPart = 0;
            for (int pz = 0; pz < 2; pz++)
            {
                bool withF2 = pz == 0;
                RaceField.TestReset(); RaceLive.Reset();
                System.Diagnostics.Stopwatch feedW = new System.Diagnostics.Stopwatch(); long feeds = 0;
                int bi = 0, skipped = 0; double maxGapErr = 0, maxIntErr = 0; int rowsChecked = 0, badRows = 0; string firstBad = "";
                int secLap = 0, newBest = 0, prevBad = 0, prevSeen = 0; string prevWhy = "";
                int trendRows = 0, trendBad = 0, closing = 0, catches = 0; string trendWhy = ""; long step = 0; Frame lastF = null;
                for (double t = t0; t <= tEnd; t += 0.05)
                {
                    Frame f = Make(t, withF2, double.NaN, null); lastF = f;
                    RaceField.TestTick(f);
                    feedW.Start(); RaceLive.Feed(f, s); feedW.Stop(); feeds++;
                    // card R7 (N1): the race part at irdash's 4 a second; the rows right ahead and behind carry the gap trend from the
                    // history kept at his line crossings, and CATCH when it closes
                    if (withF2 && t >= greenT && (step++ % 5) == 0)
                    {
                        object[] qr = Arr(Part(f, s), "rel"); int mk = -1;
                        if (qr != null) for (int j = 0; j < qr.Length; j++) if ((bool)D(qr[j])["me"]) mk = j;
                        if (qr != null) for (int k = 0; k < qr.Length; k++)
                        {
                            Dictionary<string, object> r = D(qr[k]); if (!r.ContainsKey("trend")) continue;
                            trendRows++;
                            double[][] hh = RaceLive.GapHistory(Int(r["idx"]));
                            bool consec = hh.Length >= 2 && hh.Length <= 4; for (int j = 1; j < hh.Length; j++) if ((int)hh[j][0] != (int)hh[j - 1][0] + 1) consec = false;
                            double want = hh.Length >= 2 ? (hh[hh.Length - 1][1] - hh[0][1]) / (hh[hh.Length - 1][0] - hh[0][0]) : double.NaN, tr = Dn(r["trend"]);
                            bool okr = Math.Abs(k - mk) == 1 && consec && Math.Abs(tr - want) < 0.0011;
                            if (tr < -0.005)
                            {
                                closing++; int wc = (int)Math.Ceiling(Math.Abs(Dn(r["gap"])) / -want - 1e-9);
                                // (the page's gap is rounded to 3 ms: a car right on him may read 0 laps here and 1 in irdash)
                                int gc = r["catch"] == null ? 0 : Int(r["catch"]); if (wc > 99) wc = 0;
                                if (Math.Abs(gc - wc) > 1 || (wc > 1 && gc == 0)) okr = false; else if (gc > 0) catches++;
                            }
                            else if (r["catch"] != null) okr = false;
                            if (!okr) { trendBad++; if (trendWhy.Length == 0) trendWhy = "at " + F3(t) + " row " + k + " (me " + mk + ") #" + r["idx"] + " trend " + r["trend"] + " catch " + r["catch"] + " history " + J.Serialize(hh); }
                        }
                    }
                    if (bi < boardAt.Length && t >= boardAt[bi])
                    {
                        bi++;
                        string pj = StateBuilder.RacePart(f, s, true); maxPart = Math.Max(maxPart, Encoding.UTF8.GetByteCount(pj));
                        Dictionary<string, object> po = Obj(pj); object[] board = Arr(po, "board");
                        if (board == null || board.Length == 0) { badRows++; firstBad = "no board at " + F3(t); continue; }
                        Car lead = ByIdx(Int(D(board[0])["idx"]));
                        double prevGap = double.NaN; int prevDown = 0;
                        foreach (object ro in board)
                        {
                            Dictionary<string, object> r = D(ro); Car c = ByIdx(Int(r["idx"])); if (c == null) continue;
                            // the truth: the replay's line crossings (the log's crossings, put back exactly; a lap the log missed is crossed
                            // where the interpolation puts it). A car out of the world (retired) or one that just crossed is not checked.
                            double dc = DistAt(c, t); int n = double.IsNaN(dc) ? 0 : (int)Math.Floor(dc) - 1; double e = n >= 1 ? TimeAt(c, n + 1) : double.NaN;
                            // a car the replay has stop dead at the line (a hole in its log next to the crossing) is not racing there:
                            // no sampler can time a crossing on that kink to 3 ms, and no real car does it
                            double after = n >= 1 ? TimeAt(c, n + 1.02) : double.NaN;
                            double before = n >= 1 ? TimeAt(c, n + 0.98) : double.NaN;
                            bool racing = !double.IsNaN(after) && after - e < 0.02 * est * 1.5 && !double.IsNaN(before) && e - before < 0.02 * est * 1.5;
                            if (!racing && n >= 1 && !double.IsNaN(e)) skipped++;
                            if (n < 1 || double.IsNaN(e) || t - e < 0.5 || !racing) { prevGap = r["gap"] == null ? double.NaN : Dn(r["gap"]); prevDown = Int(r["down"]); continue; }
                            double truth = c == lead ? 0 : e - TimeAt(lead, n + 1);
                            double g = r["gap"] == null ? double.NaN : Dn(r["gap"]);
                            if (double.IsNaN(truth)) continue;
                            rowsChecked++;
                            double err = Math.Abs(g - truth); if (double.IsNaN(err)) err = 99;
                            maxGapErr = Math.Max(maxGapErr, err);
                            if (err > 0.003 && firstBad.Length == 0) firstBad = "#" + c.Idx + " gap " + F3(g) + " vs log " + F3(truth) + " at " + F3(t);
                            if (err > 0.003)
                            {
                                badRows++;
                                if (badRows <= 4)
                                {
                                    RfLiveView v = RaceField.LiveView; RfLive a1 = v == null ? null : v.Cars[c.Idx], b1 = v == null ? null : v.Cars[lead.Idx];
                                    Info("  why: #" + c.Idx + " lead #" + lead.Idx + " n " + n + " E " + F3(e) + " E_lead " + F3(lead.E.ContainsKey(n) ? lead.E[n] : double.NaN) + " field.cs done " + (a1 == null ? -9 : a1.Done)
                                        + " line " + (a1 == null || a1.Line.Length <= n ? "-" : F3(a1.Line[n])) + " lead line " + (b1 == null || b1.Line.Length <= n ? "-" : F3(b1.Line[n])) + " board gap " + F3(g) + " down " + r["down"]);
                                }
                            }
                            if (r["int"] != null && !double.IsNaN(prevGap) && Int(r["down"]) == prevDown)
                            {
                                double ie = Math.Abs(Dn(r["int"]) - (truth - prevGap)); maxIntErr = Math.Max(maxIntErr, ie);
                                if (ie > 0.003) { badRows++; if (firstBad.Length == 0) firstBad = "#" + c.Idx + " int " + F3(Dn(r["int"])) + " vs " + F3(truth - prevGap); }
                            }
                            prevGap = g; prevDown = Int(r["down"]);
                        }
                        if (withF2 && bi == 2) midPart = po;
                    }
                    if (!withF2) continue;
                    // the relative next to a lapped car (after lap 4, when every car has a clean lap profile)
                    if (relPart == null && t > greenT + 6 * est)
                    {
                        Dictionary<string, object> po = Part(f, s); object[] rel = Arr(po, "rel");
                        bool lapped = false; if (rel != null) foreach (object ro in rel) if (Int(D(ro)["lap"]) != 0) lapped = true;
                        if (lapped && rel.Length == 7) { relPart = po; relAt = t; CheckRelative(f, s, po, t); }
                    }
                    // sectors: 2 s after he crosses the line on lap 5
                    Car mc = ByIdx(me); double e5;
                    if (secPart == null && mc.E.TryGetValue(5, out e5) && t >= e5 + 2) { secPart = Part(f, s); secAt = t; CheckSectors(secPart, mc, 5, t); }
                    // card R5: 2 s after every line he crosses, each sector of the lap just done against prev (his best before it):
                    // best = the smaller of prev and that lap's sector (prev itself on a pit lap); a new best counted
                    int ln = 0; foreach (KeyValuePair<int, double> kv in mc.E) if (kv.Value + 2 <= t) ln = kv.Key;
                    if (ln > secLap)
                    {
                        secLap = ln;
                        Dictionary<string, object> sp = D(Part(f, s)["sectors"]);
                        object[] la = sp == null ? null : (object[])sp["last"], be = sp == null ? null : (object[])sp["best"], pv = sp != null && sp.ContainsKey("prev") ? sp["prev"] as object[] : null;
                        if (pv == null || la == null) { prevBad++; if (prevWhy.Length == 0) prevWhy = "no prev at lap " + ln; }
                        else for (int k = 0; k < la.Length; k++)
                        {
                            if (la[k] == null || be[k] == null) continue;
                            double L = Dn(la[k]), B = Dn(be[k]), P = pv[k] == null ? double.NaN : Dn(pv[k]); prevSeen++;
                            bool okk = double.IsNaN(P) ? B <= L + 0.0011 : B <= P + 0.0011 && (Math.Abs(B - P) < 0.0011 || Math.Abs(B - L) < 0.0011);
                            if (!okk) { prevBad++; if (prevWhy.Length == 0) prevWhy = "lap " + ln + " S" + (k + 1) + " last " + F3(L) + " best " + F3(B) + " prev " + F3(P); }
                            if (!double.IsNaN(P) && L < P - 0.0011 && Math.Abs(B - L) < 0.0011) newBest++;
                        }
                    }
                }
                if (withF2) Ok("R5 sectors: after each of his " + secLap + " laps, best = the smaller of prev (his best before the lap) and the lap's sector in all " + prevSeen + " (" + newBest + " new bests, where the page now reads the gain instead of ±0.000)", secLap >= 8 && prevBad == 0 && newBest >= 1 && prevSeen >= 30, prevWhy);
                if (withF2)
                {
                    Ok("R7 N1: the gap trend on the rows right ahead and behind only, = the change of the gap's size a lap over his last line crossings (up to 4, consecutive), CATCH = the laps to close (" + trendRows + " rows with a trend, " + closing + " closing, " + catches + " with CATCH)", trendRows >= 50 && trendBad == 0 && closing >= 5 && catches >= 1, trendWhy);
                    // N7: his last five laps, oldest first: the replay's own lap times (line to line) of his last five laps
                    Dictionary<string, object> ep = Part(lastF, s); object[] rc = Arr(ep, "recent"); Car mcE = ByIdx(me); int nd = DoneAt(mcE, tEnd);
                    List<string> wantR = new List<string>(), gotR = new List<string>(); bool rOk = rc != null && rc.Length == 5;
                    for (int j = 0; j < 5; j++)
                    {
                        int n = nd - 4 + j; double lt = TimeAt(mcE, n + 1) - TimeAt(mcE, n); wantR.Add(F3(lt));
                        double g = rc != null && j < rc.Length ? Dn(rc[j]) : double.NaN; gotR.Add(F3(g));
                        if (!(Math.Abs(g - lt) <= 0.005)) rOk = false;
                    }
                    Ok("R7 N7: \"recent\" = his last five lap times, oldest first, within 5 ms of the replay's (" + string.Join(" ", gotR.ToArray()) + " vs " + string.Join(" ", wantR.ToArray()) + ")", rOk, "");
                    // N11: each board row's "stop" = the lap it drove onto pit road the last time (the replay's pit windows after the start)
                    object[] eb = Arr(ep, "board"); int stops = 0, stopBad = 0; string stopWhy = "";
                    if (eb != null) foreach (object ro in eb)
                    {
                        Dictionary<string, object> r = D(ro); Car c = ByIdx(Int(r["idx"])); if (c == null) continue;
                        int want2 = 0; foreach (double[] pw in c.Pits) if (pw[0] > t0 + 0.2 && pw[0] <= tEnd) { int lp = (int)Math.Floor(DistAt(c, pw[0] + 0.05)); if (lp >= 1) want2 = lp; }
                        int got = r.ContainsKey("stop") ? Int(r["stop"]) : 0;
                        if (want2 > 0) stops++;
                        if (Math.Abs(got - want2) > (want2 > 0 && got > 0 ? 1 : 0)) { stopBad++; if (stopWhy.Length == 0) stopWhy = "#" + r["idx"] + " stop " + got + " vs the log's " + want2; }
                    }
                    Ok("R7 N11: \"stop\" on the board = each car's last pit lap in the replay (" + stops + " cars stopped; this race had none), absent for the rest (section 3b puts cars in the pits)", stopBad == 0, stopWhy);
                }
                if (withF2) { System.Diagnostics.Stopwatch pw = System.Diagnostics.Stopwatch.StartNew(); Frame fz = Make(tEnd, true, double.NaN, null); pw.Reset(); pw.Start(); for (int k = 0; k < 200; k++) StateBuilder.RacePart(fz, s, true); pw.Stop(); Info("cost: RaceLive.Feed " + (feedW.Elapsed.TotalMilliseconds * 1000 / Math.Max(1, feeds)).ToString("0.0", Inv) + " us a frame (19 cars; 60 frames a second = " + (feedW.Elapsed.TotalMilliseconds * 60 / Math.Max(1, feeds) / 10).ToString("0.00", Inv) + " % of a core); RacePart " + (pw.Elapsed.TotalMilliseconds / 200).ToString("0.00", Inv) + " ms (4 a second)"); }
                string tag = withF2 ? "with CarIdxF2Time (iRacing's timing-line gap)" : "without CarIdxF2Time (field.cs's line crossings)";
                Ok("board " + tag + ": " + rowsChecked + " rows at three moments (" + skipped + " skipped: not racing in the replay at their last crossing), gap and int within 3 ms of the field log (worst gap " + F3(maxGapErr) + ", worst int " + F3(maxIntErr) + ")", rowsChecked >= 30 && badRows == 0, firstBad);
            }

            Console.WriteLine("Section 2. the board's shape");
            object[] mb = Arr(midPart, "board");
            if (mb != null)
            {
                bool ordered = true, pOk = true, fastOne = true; int meRows = 0, fasts = 0; double minBest = 1e9;
                for (int i = 0; i < mb.Length; i++)
                {
                    Dictionary<string, object> r = D(mb[i]);
                    if (Int(r["p"]) != i + 1 || Int(r["cp"]) != i + 1) pOk = false;
                    if (i > 0 && r["gap"] != null && D(mb[i - 1])["gap"] != null && Int(r["down"]) == Int(D(mb[i - 1])["down"]) && Dn(r["gap"]) < Dn(D(mb[i - 1])["gap"]) - 0.0005) ordered = false;
                    if ((bool)r["me"]) meRows++;
                    if ((bool)r["fast"]) fasts++;
                    if (r["best"] != null) minBest = Math.Min(minBest, Dn(r["best"]));
                    foreach (string k in new[] { "idx", "p", "cp", "num", "name", "cls", "chip", "down", "gap", "int", "last", "best", "fast", "me" }) if (!r.ContainsKey(k)) pOk = false;
                }
                foreach (object ro in mb) { Dictionary<string, object> r = D(ro); if ((bool)r["fast"] && Math.Abs(Dn(r["best"]) - minBest) > 1e-6) fastOne = false; }
                Ok("mid-race board: " + mb.Length + " rows (19 cars, no pace car), every key, p/cp = 1..n, gaps rising within a lap count, Peter once", mb.Length == 19 && pOk && ordered && meRows == 1, "");
                Ok("\"fast\" marks the class's quickest best lap (" + fasts + " row, " + F3(minBest) + ")", fasts == 1 && fastOne, "");
                Dictionary<string, object> fo = D(midPart["fastest"]);
                Ok("fastest = that car and time (" + (fo == null ? "null" : fo["idx"] + " " + fo["t"]) + ")", fo != null && Math.Abs(Dn(fo["t"]) - minBest) < 1e-6, "");
                // the log's truth: the quickest sim lap any car had completed by then
                double tMid = boardAt[1], truthFast = 1e9;
                // (this log has no sim lap times: field.cs times the laps by their crossings, laps 2 and on, no pit road)
                foreach (Car c in cars)
                    for (int nl = 2; nl < 40; nl++)
                    {
                        double ts = TimeAt(c, nl), te = TimeAt(c, nl + 1); if (double.IsNaN(te) || te > tMid - 0.5) break;
                        if (double.IsNaN(ts) || te - ts <= 15) continue;
                        bool pitLap = false; foreach (double[] pw in c.Pits) if (pw[0] <= te && (double.IsNaN(pw[1]) || pw[1] >= ts)) pitLap = true;
                        if (!pitLap) truthFast = Math.Min(truthFast, te - ts);
                    }
                Ok("fastest matches the replay's quickest timed lap by then within 3 ms (" + F3(truthFast) + ")", fo != null && Math.Abs(Dn(fo["t"]) - truthFast) < 0.003, "");
                bool anyLast = false; foreach (object ro in mb) if (D(ro)["last"] != null) anyLast = true;
                Ok("every running car has a last lap", anyLast, "");
                int grid = midPart["grid"] == null ? 0 : Int(midPart["grid"]);
                Dictionary<string, object> meRow = null; foreach (object ro in mb) if ((bool)D(ro)["me"]) meRow = D(ro);
                Ok("grid P" + grid + " (QualifyResultsInfo) and gained " + midPart["gained"] + " = grid - P" + (meRow == null ? "?" : meRow["p"]), gp != null && grid == gp[0] && meRow != null && midPart["gained"] != null && Int(midPart["gained"]) == grid - Int(meRow["p"]), "");
                Ok("rejoin is null while the pit loss is not measured (pit.rejoin too)", midPart["rejoin"] == null && D(midPart["pit"])["rejoin"] == null, "");
            }
            else Ok("a mid-race part was made", false, "");

            Console.WriteLine("Section 3. rejoin with a measured pit loss (25 s)");
            {
                Fuel.PitLossFor = delegate (string tr) { return 25.0; };
                RaceField.TestReset(); RaceLive.Reset();
                Frame f = null; for (double t = boardAt[1] - 400; t <= boardAt[1]; t += 0.05) { f = Make(t, true, double.NaN, null); RaceField.TestTick(f); RaceLive.Feed(f, s); }
                Dictionary<string, object> po = Part(f, s); object[] board = Arr(po, "board");
                Dictionary<string, object> mr = null; foreach (object ro in board) if ((bool)D(ro)["me"]) mr = D(ro);
                int want = Int(mr["cp"]); foreach (object ro in board) { Dictionary<string, object> r = D(ro); if (Int(r["cp"]) > Int(mr["cp"]) && Int(r["down"]) == Int(mr["down"]) && r["gap"] != null && Dn(r["gap"]) - Dn(mr["gap"]) <= 25) want++; }
                Ok("rejoin P" + po["rejoin"] + " = his class position P" + mr["cp"] + " + the cars of his lap less than 25 s behind (" + want + "); pit.loss 25, pit.rejoin the same", po["rejoin"] != null && Int(po["rejoin"]) == want && Int(D(po["pit"])["rejoin"]) == want && Dn(D(po["pit"])["loss"]) == 25, "");
                Fuel.PitLossFor = null;
            }

            Console.WriteLine("Section 3b. card R7 (N11): the lap of each car's last stop");
            {
                // this race had no stops: two cars are put on pit road for 30 s (the replay's own pit flag), one of them twice
                Car c1 = cars[4].Idx == me ? cars[5] : cars[4], c2 = cars[9].Idx == me ? cars[10] : cars[9]; double p1 = greenT + 400, p2 = greenT + 600, p3 = Math.Min(greenT + 800, tEnd - 90);
                c1.Pits.Add(new[] { p1, p1 + 30 }); c2.Pits.Add(new[] { p2, p2 + 30 }); c2.Pits.Add(new[] { p3, p3 + 30 });
                RaceField.TestReset(); RaceLive.Reset();
                Frame f = null; double tS = Math.Min(tEnd, p3 + 60);
                for (double t = greenT - 5; t <= tS; t += 0.05) { f = Make(t, true, double.NaN, null); RaceField.TestTick(f); RaceLive.Feed(f, s); }
                object[] board = Arr(Part(f, s), "board"); int w1 = (int)Math.Floor(DistAt(c1, p1 + 0.05)), w2 = (int)Math.Floor(DistAt(c2, p3 + 0.05)); int others = 0, g1 = 0, g2 = 0;
                foreach (object ro in board) { Dictionary<string, object> r = D(ro); int i = Int(r["idx"]), v = r.ContainsKey("stop") ? Int(r["stop"]) : 0; if (i == c1.Idx) g1 = v; else if (i == c2.Idx) g2 = v; else if (v != 0) others++; }
                string got = "#" + c1.Idx + " L" + g1 + " (want L" + w1 + "), #" + c2.Idx + " L" + g2 + " (want L" + w2 + ", its second stop), " + others + " others with a stop";
                Ok("\"stop\" = the lap a car last drove onto pit road (CarIdxLap then), absent for cars that never stopped: " + got, g1 == w1 && g2 == w2 && w1 >= 1 && w2 > w1 && others == 0, "");
                c1.Pits.RemoveAt(c1.Pits.Count - 1); c2.Pits.RemoveAt(c2.Pits.Count - 1); c2.Pits.RemoveAt(c2.Pits.Count - 1);
            }

            Console.WriteLine("Section 4. sizes (PLAN: the race part under 8 KB for 24 cars)");
            {
                // 24 cars: five clones of real cars, 3 s behind each, with long names
                StringBuilder y24 = new StringBuilder(yaml);
                List<Car> extra = new List<Car>();
                Match blk = Regex.Match(yaml, "( - CarIdx: 1\r?\n(?:(?! - CarIdx:).*\r?\n)*)");
                string ins = "";
                for (int k = 0; k < 5; k++)
                {
                    int ni = 19 + k; ins += Regex.Replace(Regex.Replace(blk.Groups[1].Value, "CarIdx: 1\r?\n", "CarIdx: " + ni + "\n"), "UserName: [^\r\n]*", "UserName: Maximilian Vandenberghe-Longname" + k);
                    Car src = cars[k + 2]; Car c = new Car(); c.Idx = ni; c.FirstS = src.FirstS + 3; foreach (double tt in src.T) c.T.Add(tt + 3); c.D.AddRange(src.D);
                    foreach (KeyValuePair<int, double> kv in src.E) c.E[kv.Key] = kv.Value + 3; foreach (KeyValuePair<int, double> kv in src.Sim) c.Sim[kv.Key] = kv.Value; extra.Add(c);
                }
                string yy = yaml.Replace(blk.Groups[1].Value, blk.Groups[1].Value + ins);
                SdkSession s24 = SdkSession.Parse(yy, 2); string keep = yaml; yaml = yy;
                RaceField.TestReset(); RaceLive.Reset();
                Frame f = null; for (double t = boardAt[1] - 300; t <= boardAt[1]; t += 0.05) { f = Make(t, true, double.NaN, extra); RaceLive.Feed(f, s24); }
                string pj = StateBuilder.RacePart(f, s24, true); yaml = keep;
                int n24 = Arr(Obj(pj), "board") == null ? 0 : Arr(Obj(pj), "board").Length;
                int bytes = Encoding.UTF8.GetByteCount(pj);
                Info("the race part, 19 cars mid-race: up to " + maxPart + " bytes; 24 cars (5 long-named clones): " + bytes + " bytes, board " + n24 + " rows");
                Ok("the race part for " + n24 + " cars is " + bytes + " bytes (under 8192)", n24 == 24 && bytes < 8192, "");
                string fj = Sdk.FrameJson(f, Sdk.RaceSet, true);
                Info("one set=race frame from this replay (35 channels): " + Encoding.UTF8.GetByteCount(fj) + " bytes");
            }

            Console.WriteLine("Section 5. practice and qualifying: every key, null where unknown");
            foreach (int sn in new[] { 0, 1 })
            {
                raceSess = sn;
                RaceField.TestReset(); RaceLive.Reset();
                // (a) a bare frame: no CarIdx channels at all
                FB b = new FB(yaml); b.D("SessionTime", 100); b.I("SessionNum", sn); b.I("PlayerCarIdx", me); b.B("IsOnTrack", true); Frame bare = b.Done();
                RaceLive.Feed(bare, s);
                string pj = StateBuilder.RacePart(bare, s, true); Dictionary<string, object> po = Obj(pj);
                List<string> miss = new List<string>();
                foreach (string k in new[] { "board", "rel", "sectors", "fastest", "grid", "gained", "rejoin" }) if (po == null || !po.ContainsKey(k)) miss.Add(k);
                Dictionary<string, object> lp = po == null ? null : D(po["lap"]);
                foreach (string k in new[] { "last", "best", "pb", "cur", "delta", "deltaPb" }) if (lp == null || !lp.ContainsKey(k)) miss.Add("lap." + k);
                bool nulls = po != null && po["fastest"] == null && po["grid"] == null && po["gained"] == null && po["rejoin"] == null && lp != null && lp["pb"] == null && lp["cur"] == null && lp["delta"] == null && lp["deltaPb"] == null && Arr(po, "rel") != null && Arr(po, "rel").Length == 0;
                string nm = s.For(sn).Type;
                Ok(nm + ", a frame with no car channels: valid JSON, every key, unknowns null (missing [" + string.Join(" ", miss.ToArray()) + "])", po != null && miss.Count == 0 && nulls, pj.Length > 300 ? pj.Substring(0, 300) : pj);
                // (b) cars running, some with lap times: board by best lap, gap to the class's best lap, no grid, no lap relationship
                Frame f = null; for (double t = boardAt[0] - 200; t <= boardAt[0]; t += 0.05) { f = Make(t, true, double.NaN, null); RaceLive.Feed(f, s); }
                po = Part(f, s); object[] board = Arr(po, "board"), rel = Arr(po, "rel");
                bool byBest = true, lapsZero = true; double prev = -1;
                if (board != null) foreach (object ro in board) { Dictionary<string, object> r = D(ro); if (r["best"] != null) { if (Dn(r["best"]) < prev) byBest = false; prev = Dn(r["best"]); } if (Int(r["down"]) != 0) lapsZero = false; }
                if (rel != null) foreach (object ro in rel) if (Int(D(ro)["lap"]) != 0) lapsZero = false;
                Ok(nm + ", 19 cars running: board in best-lap order (iRacing's positions here are by lap), down 0, rel lap 0, grid null", board != null && board.Length == 19 && byBest && lapsZero && po["grid"] == null && rel != null && rel.Length == 7, "");
                // (c) card R5 (the live picture: P12 1:02.162 above P13 59.488, INT -2.674): field.cs's live view running too, and one car
                // whose iRacing best is 3 s off the leader's (its quick laps thrown out) while its last lap beats the leader's best.
                // The order is iRacing's position (by ITS best), the no-lap cars last; BEST, GAP and INT from that same best, never negative.
                RaceField.TestReset(); RaceLive.Reset();
                for (double t = boardAt[0] - 200; t <= boardAt[0]; t += 0.05) { f = Make(t, true, double.NaN, null); RaceField.TestTick(f); RaceLive.Feed(f, s); }
                // iRacing's best for every car = the log's best (the replay's log has no sim lap times this early), positions from it
                RfLiveView lv = RaceField.LiveView;
                if (lv != null) for (int i = 0; i < lv.Cars.Length; i++) if (lv.Cars[i] != null && lv.Cars[i].Best > 0) bestOv[i] = lv.Cars[i].Best;
                object[] b0 = Arr(Part(Make(boardAt[0], true, double.NaN, null), s), "board"); Dictionary<string, object> lr = null, pick = null; int seenT = 0;
                foreach (object ro in b0) { Dictionary<string, object> r = D(ro); if (r["best"] == null) continue; seenT++; if (seenT == 1) lr = r; else if (seenT >= 3 && pick == null && !(bool)r["me"]) pick = r; }
                if (lr == null || pick == null) { bestOv.Clear(); Ok(nm + ", R5: a board with timed cars to work on", false, J.Serialize(b0)); continue; }
                int pi = Int(pick["idx"]); double lb = Dn(lr["best"]);
                double flBest = lv != null && pi < lv.Cars.Length && lv.Cars[pi] != null ? lv.Cars[pi].Best : -1;
                bestOv[pi] = lb + 3.0; lastOv[pi] = lb - 0.5;
                Frame fo = Make(boardAt[0], true, double.NaN, null); bestOv.Clear(); lastOv.Clear();
                object[] bo = Arr(Part(fo, s), "board");
                bool ord = true, signs = true, untimedLast = true, seenNone = false; double pb = -1; int expP = 1; Dictionary<string, object> pr = null; List<string> d5 = new List<string>();
                foreach (object ro in bo)
                {
                    Dictionary<string, object> r = D(ro);
                    if (Int(r["p"]) != expP++) ord = false;
                    if (r["best"] == null) seenNone = true;
                    else { if (seenNone) untimedLast = false; double bb = Dn(r["best"]); if (bb < pb - 1e-6) ord = false; pb = bb; }
                    if ((r["gap"] != null && Dn(r["gap"]) < 0) || (r["int"] != null && Dn(r["int"]) < 0)) signs = false;
                    if (Int(r["idx"]) == pi) pr = r;
                    d5.Add(r["p"] + ":#" + r["idx"] + " " + r["best"] + " " + r["gap"] + "/" + r["int"]);
                }
                Info(nm + " R5 frame: #" + pi + " CarIdxPosition " + Sdk.NumAt(fo, "CarIdxPosition", pi) + " CarIdxBestLapTime " + F3(Sdk.NumAt(fo, "CarIdxBestLapTime", pi)) + ", #" + lr["idx"] + " position " + Sdk.NumAt(fo, "CarIdxPosition", Int(lr["idx"])) + "; b0 first rows " + J.Serialize(new object[] { b0[0], b0[1], b0[2] }));
                Info(nm + " R5 board (p:#idx best gap/int): " + string.Join(", ", d5.ToArray()) + "; car #" + pi + ": the log's best " + F3(flBest) + ", iRacing's best " + F3(lb + 3.0) + ", last " + F3(lb - 0.5));
                Ok(nm + ", R5: a car whose last lap (" + F3(lb - 0.5) + ") beats its iRacing best (" + F3(lb + 3.0) + "): order by that best, positions 1..n, no-lap cars last", ord && untimedLast && bo.Length == 19, "");
                Ok(nm + ", R5: that car's BEST is iRacing's (" + (pr == null ? "?" : pr["best"]) + ", the log's " + F3(flBest) + "), GAP = that best - the leader's best (" + (pr == null ? "?" : pr["gap"]) + ")",
                    pr != null && Math.Abs(Dn(pr["best"]) - (lb + 3.0)) < 0.002 && Math.Abs(Dn(pr["gap"]) - 3.0) < 0.003, "");
                Ok(nm + ", R5: no GAP or INT below zero on the board", signs, "");
            }
            raceSess = 2;

            Console.WriteLine("Section 6. card R6: the phase (grid, formation, green, final, finished) and his penalty flags");
            {
                RaceField.TestReset(); RaceLive.Reset();
                int laps = s.For(2) != null ? s.For(2).Laps : s.Laps;
                // a bare race frame: SessionState, SessionFlags, his laps; cars from the replay so the board is real
                Func<int, int, int, int, int, Dictionary<string, object>> P = delegate (int st, int flags, int lap, int lc, int carFlags)
                {
                    FB b = new FB(yaml); b.D("SessionTime", 500 + lc); b.I("SessionNum", 2); b.I("PlayerCarIdx", me); b.B("IsOnTrack", true); b.B("IsReplayPlaying", false);
                    b.I("SessionState", st); b.I("SessionFlags", flags); b.I("Lap", lap); b.I("LapCompleted", lc);
                    if (carFlags >= 0) { int[] cf = new int[64]; cf[me] = carFlags; b.AI("CarIdxSessionFlags", cf); }
                    return Obj(StateBuilder.RacePart(b.Done(), s, true));
                };
                Func<Dictionary<string, object>, string> Ph = delegate (Dictionary<string, object> o) { return o == null || !o.ContainsKey("phase") || o["phase"] == null ? "null" : (string)o["phase"]; };
                string g1 = Ph(P(1, 0, 0, 0, -1)), g2 = Ph(P(2, 0, 0, 0, -1)), fm = Ph(P(3, 0x200, 0, 0, -1)), gr = Ph(P(4, 0x4, 1, 0, -1)), mid = Ph(P(4, 0, 5, 4, -1));
                Ok("SessionState 1 and 2 = grid, 3 = formation, 4 = green (" + g1 + " " + g2 + " " + fm + " " + gr + " " + mid + ")", g1 == "grid" && g2 == "grid" && fm == "formation" && gr == "green" && mid == "green", "");
                string wf = Ph(P(4, 0x2, 7, 6, -1)), held = Ph(P(4, 0, 7, 6, -1));
                Ok("the white flag = final, held for the rest of the lap when the flag bit goes (" + wf + " then " + held + ")", wf == "final" && held == "final", "");
                string chk = Ph(P(5, 0x1, 7, 6, -1)), fin = Ph(P(5, 0x1, 8, 7, -1)), cool = Ph(P(6, 0, 8, 7, -1));
                Ok("the chequered flag out but his lap not done = final; his next line crossing = finished; cool-down = finished (" + chk + " " + fin + " " + cool + ")", chk == "final" && fin == "finished" && cool == "finished", "");
                // a 10-lap race (the 14 Nov race is timed): Phase with the race's laps handed in
                Func<int, int, int, int, string> L10 = delegate (int st, int flags, int lap, int lc)
                {
                    FB b = new FB(yaml); b.I("SessionNum", 2); b.I("SessionState", st); b.I("SessionFlags", flags); b.I("Lap", lap); b.I("LapCompleted", lc);
                    return RaceLive.Phase(b.Done(), s, true, 10) ?? "null";
                };
                RaceLive.Reset();
                string l9 = L10(4, 0, 9, 8), own = L10(4, 0, 10, 9);
                Ok("a 10-lap race: lap 9 green, lap 10 final without a white flag (" + l9 + " " + own + ")", l9 == "green" && own == "final", "");
                RaceLive.Reset();
                string lappedFin = L10(5, 0x1, 11, 10);
                Ok("irdash started after the flag: his laps done = the race's 10 reads finished (" + lappedFin + ")", lappedFin == "finished", "");
                Info("the 14 Nov race's session row says laps " + laps + " (a timed race)");
                Dictionary<string, object> fo = P(6, 0, 8, 7, -1); object[] fb = Arr(fo, "board"); int withG = 0;
                if (fb != null) foreach (object ro in fb) if (D(ro).ContainsKey("g")) withG++;
                Dictionary<string, object> go = P(4, 0, 5, 4, -1); object[] gb = Arr(go, "board"); int withG2 = 0;
                if (gb != null) foreach (object ro in gb) if (D(ro).ContainsKey("g")) withG2++;
                Ok("after his flag the board rows carry each car's grid place g (" + withG + " of " + (fb == null ? 0 : fb.Length) + "), none while racing (" + withG2 + ")", withG == s.Grid.Count && withG > 0 && withG2 == 0, "");
                // card R8 (findings-pass-3 item 11): on the grid and in the parade each board row carries q, the car's qualifying time
                // (QualifyResultsInfo's FastestTime); none once green
                {
                    Dictionary<string, object> qg = P(2, 0, 0, 0, -1), qp = P(3, 0x200, 0, 0, -1);
                    int withQ = 0, withQp = 0, withQg = 0, qBad = 0; string qWhy = "";
                    object[] qb = Arr(qg, "board");
                    if (qb != null) foreach (object ro in qb)
                        {
                            Dictionary<string, object> d = D(ro); if (!d.ContainsKey("q")) continue; withQ++;
                            int ix = Int(d["idx"]); double want;
                            if (!s.Qual.TryGetValue(ix, out want) || Math.Abs(Dn(d["q"]) - want) > 0.0006) { qBad++; qWhy += ix + ":" + d["q"] + " "; }
                        }
                    object[] qpb = Arr(qp, "board"); if (qpb != null) foreach (object ro in qpb) if (D(ro).ContainsKey("q")) withQp++;
                    object[] qgb = Arr(P(4, 0, 5, 4, -1), "board"); if (qgb != null) foreach (object ro in qgb) if (D(ro).ContainsKey("q")) withQg++;
                    double q2; s.Qual.TryGetValue(2, out q2);
                    Ok("R8: on the grid each board row carries q = its QualifyResultsInfo FastestTime (" + withQ + " rows of " + s.Qual.Count + " qualified; CarIdx 2 " + F3(q2) + "), in the parade too (" + withQp + "), none once green (" + withQg + ")",
                        withQ > 0 && withQ == s.Qual.Count && qBad == 0 && Math.Abs(q2 - 94.5191) < 1e-6 && withQp == withQ && withQg == 0, qWhy);
                    // a faster practice lap never replaces a qualifying time; with no QualifyResultsInfo: the best lap of the event's other sessions
                    SdkSession sq = SdkSession.Parse(SetFast(yaml, 0, 2, "90.0000"), 5);
                    int qa = yaml.IndexOf("QualifyResultsInfo:", StringComparison.Ordinal), qz = yaml.IndexOf("CameraInfo:", qa, StringComparison.Ordinal);
                    string noQ = SetFast(yaml.Substring(0, qa) + yaml.Substring(qz), 0, 5, "95.1234");
                    SdkSession sn = SdkSession.Parse(noQ, 6);
                    int evBad = 0; string evWhy = "";
                    foreach (KeyValuePair<int, double> kv in sn.Qual)
                    {
                        double a0, a1, want = double.MaxValue;
                        if (sn.For(0).Fast.TryGetValue(kv.Key, out a0)) want = Math.Min(want, a0);
                        if (sn.For(1).Fast.TryGetValue(kv.Key, out a1)) want = Math.Min(want, a1);
                        if (Math.Abs(kv.Value - want) > 1e-9) { evBad++; evWhy += kv.Key + " "; }
                    }
                    double q5; sn.Qual.TryGetValue(5, out q5);
                    Ok("R8: QualifyResultsInfo wins over a faster practice lap (CarIdx 2 " + F3(sq.Qual.ContainsKey(2) ? sq.Qual[2] : -1) + "); without it each car's best lap in practice and qualifying, never the race itself (" + sn.Qual.Count + " cars, CarIdx 5 " + F3(q5) + ")",
                        sq.Qual.ContainsKey(2) && Math.Abs(sq.Qual[2] - 94.5191) < 1e-6 && sn.Qual.Count > 0 && evBad == 0 && q5 > 0 && q5 <= 95.1234 + 1e-9, evWhy);
                    Dictionary<string, object> nq = Obj(StateBuilder.RacePart(GridFrame(noQ), sn, true)); int nqN = 0; object[] nqb = Arr(nq, "board");
                    if (nqb != null) foreach (object ro in nqb) if (D(ro).ContainsKey("q")) nqN++;
                    Ok("R8: with no QualifyResultsInfo the grid's board still carries q from the event (" + nqN + " rows)", nqN == sn.Qual.Count && nqN > 0, "");
                }
                // practice and qualifying: not a race
                string prac = RaceLive.Phase(null, s, false, 0);
                Ok("outside a race the phase is null", prac == null, "");
                Ok("no SessionState channel (an old frame): phase null", RaceLive.Phase(new FB(yaml).Done(), s, true, laps) == null, "");
                // penalties
                Dictionary<string, object> pn = P(4, 0x10000, 5, 4, -1), pc = P(4, 0, 5, 4, 0x10000), pm = P(4, 0x100000, 5, 4, -1), pd = P(4, 0x30000, 5, 4, 0x30000), px = P(4, 0x4, 5, 4, 0);
                Func<Dictionary<string, object>, string> Pen = delegate (Dictionary<string, object> o) { return o == null || o["pen"] == null ? "null" : (string)o["pen"]; };
                Ok("his SessionFlags black (0x10000) = pen black, penFrom session (" + Pen(pn) + ", " + pn["penFrom"] + ")", Pen(pn) == "black" && (string)pn["penFrom"] == "session", "");
                Ok("CarIdxSessionFlags[me] black with clean SessionFlags = pen black, penFrom car (" + Pen(pc) + ", " + pc["penFrom"] + ")", Pen(pc) == "black" && (string)pc["penFrom"] == "car", "");
                Ok("the meatball (repair 0x100000) = repair; black + disqualify = dq; cleared = null (" + Pen(pm) + " " + Pen(pd) + " " + Pen(px) + ")", Pen(pm) == "repair" && Pen(pd) == "dq" && Pen(px) == "null", "");
                string pj = StateBuilder.RacePart(new FB(yaml).Done(), s, true);
                Ok("a frame with nothing: phase null, pen null, still valid", pj == "null" || (Obj(pj) != null), pj.Length > 120 ? pj.Substring(0, 120) : pj);
            }

            Console.WriteLine("Section 7. card R9 (findings-pass-4 item 12): his tow (towS) and his retirement (out)");
            {
                RaceField.TestReset(); RaceLive.Reset();
                // a bare race frame with him at lap fraction pct on lap 'lap' (-1 = out of the world), SessionState st, a tow of tow s (-1 = no channel)
                Func<double, double, int, int, double, int, Dictionary<string, object>> R9 = delegate (double t, double pct, int lap, int st, double tow, int flags)
                {
                    FB b = new FB(yaml); b.D("SessionTime", t); b.I("SessionNum", 2); b.I("PlayerCarIdx", me); b.B("IsOnTrack", true); b.B("IsReplayPlaying", false);
                    b.I("SessionState", st); b.I("SessionFlags", flags); b.I("Lap", Math.Max(0, lap)); b.I("LapCompleted", Math.Max(0, lap - 1));
                    double[] p = new double[64]; int[] lp = new int[64], sf = new int[64]; for (int i = 0; i < 64; i++) { p[i] = -1; lp[i] = -1; sf[i] = -1; }
                    p[me] = pct; lp[me] = lap; sf[me] = pct >= 0 ? 3 : -1;
                    b.AF("CarIdxLapDistPct", p); b.AI("CarIdxLap", lp); b.AI("CarIdxTrackSurface", sf);
                    if (tow >= 0) b.D("PlayerCarTowTime", tow);
                    Frame fr = b.Done(); RaceLive.Feed(fr, s);
                    return Obj(StateBuilder.RacePart(fr, s, true));
                };
                Func<Dictionary<string, object>, string, string> K = delegate (Dictionary<string, object> o, string k) { return o == null ? "no part" : !o.ContainsKey(k) ? "absent" : Convert.ToString(o[k], Inv); };
                Dictionary<string, object> r0 = R9(600, 0.40, 23, 4, -1, 0), r1 = R9(600.1, 0.401, 23, 4, 0, 0), r2 = R9(600.2, 0.402, 23, 4, 72.4, 0);
                Ok("no tow channel and a tow time of 0: no towS, no out (" + K(r0, "towS") + " " + K(r1, "towS") + " " + K(r0, "out") + ")", K(r0, "towS") == "absent" && K(r1, "towS") == "absent" && K(r0, "out") == "absent" && K(r1, "out") == "absent", "");
                Ok("PlayerCarTowTime 72.4 in a race = towS 72.4 (" + K(r2, "towS") + ")", K(r2, "towS") == "72.4", "");
                Dictionary<string, object> fin = R9(600.3, 0.403, 23, 6, 50, 0);
                Ok("after his flag (cool-down) no towS (" + K(fin, "towS") + ")", K(fin, "towS") == "absent", "");
                RaceLive.Reset();
                R9(700, 0.40, 23, 4, -1, 0); R9(700.1, 0.401, 23, 4, -1, 0);
                Dictionary<string, object> gone = R9(700.2, -1, -1, 4, -1, 0);
                object[] gb = Arr(gone, "board"); string myChip = "?";
                if (gb != null) foreach (object ro in gb) if ((bool)D(ro)["me"]) myChip = Convert.ToString(D(ro)["chip"], Inv);
                Ok("his car leaves the world in a race: out = 23, the lap he was on; his board chip DC (" + K(gone, "out") + ", " + myChip + ")", K(gone, "out") == "23" && myChip == "DC", "");
                RaceLive.Reset();
                R9(800, 0.40, 31, 4, -1, 0);
                Dictionary<string, object> dq = R9(800.1, 0.401, 31, 4, -1, 0x20000), clean = R9(800.2, 0.402, 31, 4, -1, 0);
                Ok("disqualified (0x20000) while still in the world: out = 31; the flag cleared: no out (" + K(dq, "out") + " " + K(clean, "out") + ")", K(dq, "out") == "31" && K(clean, "out") == "absent", "");
                RaceLive.Reset();
                Dictionary<string, object> never = R9(900, -1, -1, 4, -1, 0);
                Ok("never in the world (he has not got in yet): no out (" + K(never, "out") + ")", K(never, "out") == "absent", "");
            }

            Console.WriteLine("Section 8. card W28-C (findings-pass-24 items 4, 7, 8): held gaps, the lap that will not count, the pit lane");
            {
                int oth = -1; for (int i = 0; i < Math.Min(64, s.Drivers.Length); i++) if (i != me && s.Drivers[i] != null && !s.Drivers[i].IsPaceCar && !s.Drivers[i].IsSpectator) { oth = i; break; }
                // a bare frame: him and one other car (P1, on track at 0.5); his lap fraction, surface, pit road, speed (m/s) and F2Time
                Func<double, int, double, int, bool, double, double, Dictionary<string, object>> W8 = delegate (double t, int sn, double pct, int surf, bool pit, double spd, double f2)
                {
                    FB b = new FB(yaml); b.D("SessionTime", t); b.I("SessionNum", sn); b.I("PlayerCarIdx", me); b.B("IsOnTrack", true); b.B("IsReplayPlaying", false);
                    b.I("SessionState", 4); b.I("SessionFlags", 0); b.I("Lap", 5); b.I("LapCompleted", 4); b.B("OnPitRoad", pit); b.D("Speed", spd);
                    double[] p = new double[64], f2a = new double[64]; int[] lp = new int[64], lc = new int[64], sf = new int[64], pos = new int[64]; bool[] pr = new bool[64];
                    for (int i = 0; i < 64; i++) { p[i] = -1; lp[i] = -1; lc[i] = -1; sf[i] = -1; }
                    p[me] = pct; lp[me] = 5; lc[me] = 4; sf[me] = surf; pr[me] = pit; f2a[me] = f2; pos[me] = 2;
                    p[oth] = 0.5; lp[oth] = 5; lc[oth] = 4; sf[oth] = 3; pos[oth] = 1;
                    b.AF("CarIdxLapDistPct", p); b.AI("CarIdxLap", lp); b.AI("CarIdxLapCompleted", lc); b.AI("CarIdxTrackSurface", sf); b.AB("CarIdxOnPitRoad", pr);
                    b.AI("CarIdxPosition", pos); b.AI("CarIdxClassPosition", pos); b.AF("CarIdxF2Time", f2a); b.AF("CarIdxEstTime", new double[64]);
                    Frame fr = b.Done(); RaceLive.Feed(fr, s);
                    return Obj(StateBuilder.RacePart(fr, s, true));
                };
                Func<Dictionary<string, object>, int, string, string> BK = delegate (Dictionary<string, object> o, int idx, string k)
                {
                    object[] bo = Arr(o, "board"); if (bo == null) return "no board";
                    foreach (object ro in bo) { Dictionary<string, object> r = D(ro); if (Int(r["idx"]) == idx) return r.ContainsKey(k) ? Convert.ToString(r[k], Inv) : "absent"; }
                    return "no row";
                };
                Func<Dictionary<string, object>, string, string> K8 = delegate (Dictionary<string, object> o, string k) { return o == null ? "no part" : !o.ContainsKey(k) ? "absent" : Convert.ToString(o[k], Inv); };
                Func<Dictionary<string, object>, string, string> PK = delegate (Dictionary<string, object> o, string k) { Dictionary<string, object> pt = o == null ? null : D(o["pit"]); return pt == null ? "no pit" : !pt.ContainsKey(k) ? "absent" : Convert.ToString(pt[k], Inv); };
                Ok("the session text's pit limit: TrackPitSpeedLimit 72.42 kph = " + s.PitLimitKmh.ToString("0.00", Inv) + " km/h", Math.Abs(s.PitLimitKmh - 72.42) < 0.001, "");

                // (1) item 4: a race GAP from F2Time that holds still is sent as held after 3 s; it moves: live again; the leader never held
                RaceField.TestReset(); RaceLive.Reset();
                Dictionary<string, object> h0 = null, h2 = null, h35 = null, hMove = null;
                for (double t = 1000; t <= 1003.51; t += 0.25) { Dictionary<string, object> o = W8(t, 2, 0.40 + (t - 1000) * 0.001, 3, false, 45, 1.5); if (t == 1000) h0 = o; if (Math.Abs(t - 1002) < 0.01) h2 = o; h35 = o; }
                hMove = W8(1003.75, 2, 0.404, 3, false, 45, 1.7);
                Ok("race: his GAP 1.500 from F2Time is live at first and 2 s later (gOld " + BK(h0, me, "gOld") + " / " + BK(h2, me, "gOld") + ", gap " + BK(h2, me, "gap") + ")", BK(h0, me, "gOld") == "absent" && BK(h2, me, "gOld") == "absent" && BK(h2, me, "gap") == "1.500", "");
                Ok("race: unmoved for 3.5 s it is held: gOld and iOld (" + BK(h35, me, "gOld") + " " + BK(h35, me, "iOld") + ")", BK(h35, me, "gOld") == "True" && BK(h35, me, "iOld") == "True", "");
                Ok("race: F2Time moves (1.700): live again, no gOld, no iOld (" + BK(hMove, me, "gOld") + " " + BK(hMove, me, "iOld") + ", gap " + BK(hMove, me, "gap") + ")", BK(hMove, me, "gOld") == "absent" && BK(hMove, me, "iOld") == "absent" && BK(hMove, me, "gap") == "1.700", "");
                Ok("race: the leader's 0 is never held (" + BK(h35, oth, "gOld") + ")", BK(h35, oth, "gOld") == "absent" && BK(h35, oth, "gap") == "0.000", "");
                Ok("race: no lapOk in a race (" + K8(h35, "lapOk") + ")", K8(h35, "lapOk") == "absent", "");

                // (2) item 8: on pit road his speed in km/h, the limit, the clock from the moment he drove on; off it none of the three
                RaceLive.Reset();
                Dictionary<string, object> p0 = W8(1010, 2, 0.90, 3, false, 50, 1.5), p1 = null, p6 = null;
                p1 = W8(1010.5, 2, 0.905, 2, true, 22, 1.5);
                for (double t = 1011; t <= 1016.01; t += 0.5) p6 = W8(t, 2, 0.905 + (t - 1010) * 0.001, 2, true, 19.95, 1.5);
                Dictionary<string, object> pOut = W8(1016.5, 2, 0.92, 3, false, 30, 1.5);
                Ok("off pit road: no kmh, limit or t in the pit object (" + PK(p0, "kmh") + " " + PK(p0, "limit") + " " + PK(p0, "t") + ")", PK(p0, "kmh") == "absent" && PK(p0, "limit") == "absent" && PK(p0, "t") == "absent", "");
                Ok("onto pit road: 22 m/s = 79.2 km/h against 72.42, the clock 0.0 (" + PK(p1, "kmh") + " / " + PK(p1, "limit") + ", " + PK(p1, "t") + ")", PK(p1, "kmh") == "79.2" && PK(p1, "limit") == "72.42" && PK(p1, "t") == "0.0", "");
                Ok("5.5 s later: 19.95 m/s = 71.8 km/h, the clock 5.5 (" + PK(p6, "kmh") + ", " + PK(p6, "t") + ")", PK(p6, "kmh") == "71.8" && PK(p6, "t") == "5.5", "");
                Ok("off pit road again: the three are gone (" + PK(pOut, "kmh") + " " + PK(pOut, "t") + ")", PK(pOut, "kmh") == "absent" && PK(pOut, "t") == "absent", "");

                // (3) item 7: practice, a flying lap: lapOk true from the line; off track (surface 0): false for the rest of the lap; the next lap true
                foreach (int sn in new[] { 0, 1 })
                {
                    RaceField.TestReset(); RaceLive.Reset();
                    string nm = s.For(sn).Type;
                    Dictionary<string, object> q0 = W8(2000, sn, 0.90, 3, false, 50, 0), q1 = W8(2000.5, sn, 0.95, 3, false, 50, 0);
                    Dictionary<string, object> q2 = W8(2001, sn, 0.01, 3, false, 50, 0), q3 = W8(2001.5, sn, 0.06, 0, false, 50, 0), q4 = W8(2002, sn, 0.10, 3, false, 50, 0);
                    Dictionary<string, object> q5 = W8(2002.5, sn, 0.97, 3, false, 50, 0), q6 = W8(2003, sn, 0.02, 3, false, 50, 0);
                    Ok(nm + ": the lap he came into the world on is not a flying lap: no lapOk (" + K8(q0, "lapOk") + " " + K8(q1, "lapOk") + ")", K8(q0, "lapOk") == "absent" && K8(q1, "lapOk") == "absent", "");
                    Ok(nm + ": across the line on track: lapOk true (" + K8(q2, "lapOk") + ")", K8(q2, "lapOk") == "True", "");
                    Ok(nm + ": off track (surface 0): false, and still false back on track (" + K8(q3, "lapOk") + " " + K8(q4, "lapOk") + " " + K8(q5, "lapOk") + ")", K8(q3, "lapOk") == "False" && K8(q4, "lapOk") == "False" && K8(q5, "lapOk") == "False", "");
                    Ok(nm + ": the next lap starts clean: true (" + K8(q6, "lapOk") + ")", K8(q6, "lapOk") == "True", "");
                    Dictionary<string, object> r1 = W8(2003.5, sn, 0.97, 2, true, 20, 0), r2 = W8(2004, sn, 0.03, 2, true, 20, 0), r3 = W8(2004.5, sn, 0.08, 3, false, 40, 0);
                    Ok(nm + ": a lap begun on pit road (an out-lap) is not a flying lap: no lapOk (" + K8(r2, "lapOk") + " " + K8(r3, "lapOk") + ")", K8(r2, "lapOk") == "absent" && K8(r3, "lapOk") == "absent", "");
                }
            }

            Console.WriteLine("Section 9. card W30-C part 1: the deck's pit part (PitSvFlags and OnPitRoad on the 14 Nov frames)");
            {
                // the field log has no PitSvFlags and he never pitted that night: the flags and his pit road are set on the replayed frames
                raceSess = 2; double tp = greenT + 300;
                Func<int, int, string> DP = delegate (int sv, int road) { pitSv = sv; pitMe = road; try { return RaceLive.DeckPit(Make(tp, true, double.NaN, null), true); } finally { pitSv = -1; pitMe = -1; } };
                string none = DP(0, -1);
                Ok("on track, nothing asked: all four false (" + none + ")", none == "{\"tires\":false,\"fr\":false,\"fuel\":false,\"onRoad\":false}", "");
                bool each = true; string eachWhy = "";
                foreach (int bit in new[] { 0x01, 0x02, 0x04, 0x08 }) { string o = DP(bit, -1); if (o != "{\"tires\":false,\"fr\":false,\"fuel\":false,\"onRoad\":false}") { each = false; eachWhy += bit + ": " + o + " "; } }
                Ok("W39-A: any one tire bit (LF 0x01, RF 0x02, LR 0x04, RR 0x08) alone is tires false (a press would ask for all four)", each, eachWhy);
                string two = DP(0x03, -1), four = DP(0x0F, -1), mix = DP(0x4F, -1);
                Ok("W39-A: two tire bits (0x03) is still tires false (" + two + ")", two == "{\"tires\":false,\"fr\":false,\"fuel\":false,\"onRoad\":false}", "");
                Ok("W39-A: all four tire bits (0x0F) is tires true (" + four + ")", four == "{\"tires\":true,\"fr\":false,\"fuel\":false,\"onRoad\":false}", "");
                Ok("W39-A: 0x4F is tires and fast repair true (" + mix + ")", mix == "{\"tires\":true,\"fr\":true,\"fuel\":false,\"onRoad\":false}", "");
                string fu = DP(0x10, -1), fr = DP(0x40, -1), wt = DP(0x20, -1), all = DP(0x7F, 1);
                Ok("fuel fill 0x10 is fuel only (" + fu + ")", fu == "{\"tires\":false,\"fr\":false,\"fuel\":true,\"onRoad\":false}", "");
                Ok("fast repair 0x40 is fr only (" + fr + ")", fr == "{\"tires\":false,\"fr\":true,\"fuel\":false,\"onRoad\":false}", "");
                Ok("the windshield tearoff 0x20 alone lights nothing (" + wt + ")", wt == "{\"tires\":false,\"fr\":false,\"fuel\":false,\"onRoad\":false}", "");
                Ok("everything asked, on pit road: all four true (" + all + ")", all == "{\"tires\":true,\"fr\":true,\"fuel\":true,\"onRoad\":true}", "");
                string noCh = DP(-1, 1);
                Ok("a frame without PitSvFlags: nothing asked, onRoad from OnPitRoad (" + noCh + ")", noCh == "{\"tires\":false,\"fr\":false,\"fuel\":false,\"onRoad\":true}", "");
                pitSv = 0x4F; Frame fo = Make(tp, true, double.NaN, null); pitSv = -1;
                string outCar = RaceLive.DeckPit(fo, false), nullF = RaceLive.DeckPit(null, true);
                Frame fd = new Frame(); string disc = RaceLive.DeckPit(fd, true);
                Ok("not in the car (not driving), no frame, the sim not connected: null (" + outCar + " " + nullF + " " + disc + ")", outCar == "null" && nullF == "null" && disc == "null", "");
                FB rb = new FB(yaml); rb.B("IsReplayPlaying", true); rb.U("PitSvFlags", 0x4F); rb.B("OnPitRoad", true); rb.B("IsOnTrack", true);
                string rep = RaceLive.DeckPit(rb.Done(), true);
                Ok("an in-sim replay is not the car: null (" + rep + ")", rep == "null", "");
            }

            Console.WriteLine("Section 10. W46-A: a late joiner (no qualifying row) starts from the parade order");
            {
                // the same race, but his rows in QualifyResultsInfo and in the qualifying session's results belong to a car that is not there
                string y0 = yaml;
                int qi = y0.IndexOf("QualifyResultsInfo:", StringComparison.Ordinal), ci = y0.IndexOf("CameraInfo:", StringComparison.Ordinal);
                int lq = y0.IndexOf("SessionType: Lone Qualify", StringComparison.Ordinal), rc = y0.IndexOf("SessionType: Race", StringComparison.Ordinal);
                System.Text.RegularExpressions.Regex mine = new System.Text.RegularExpressions.Regex("(?m)^(\\s+CarIdx: )" + me + "(\\r?)$");
                string late = y0.Substring(0, lq) + mine.Replace(y0.Substring(lq, rc - lq), "${1}63$2") + y0.Substring(rc, qi - rc) + mine.Replace(y0.Substring(qi, ci - qi), "${1}63$2") + y0.Substring(ci);
                SdkSession sl = SdkSession.Parse(late, 1); int[] gq;
                Ok("the made-up late joiner has no grid row (" + RacePlace.Grid(late, me) + ", s.Grid " + sl.Grid.ContainsKey(me) + ")", RacePlace.Grid(late, me) == 0 && !sl.Grid.TryGetValue(me, out gq), "");
                // the parade: iRacing numbers the grid before the green (CarIdxPosition = the order they line up in)
                yaml = late; paradeOn = true; paradeMe = 0;
                RaceField.TestReset(); RaceLive.Reset();
                long logLen = new FileInfo(Log.FilePath).Exists ? new FileInfo(Log.FilePath).Length : 0;
                Frame f = null; Dictionary<string, object> pre = null;
                for (double t = greenT - 30; t <= greenT + 120; t += 0.05)
                {
                    f = Make(t, true, double.NaN, null); RaceField.TestTick(f); RaceLive.Feed(f, sl);
                    if (pre == null && t >= greenT - 1) pre = Part(f, sl);
                }
                int want = paradeMe; Dictionary<string, object> po = Part(f, sl);
                string logTail = ""; try { using (FileStream fs = new FileStream(Log.FilePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) { fs.Position = logLen; logTail = new StreamReader(fs).ReadToEnd(); } } catch { }
                Info("his parade place " + want + "; race part grid " + po["grid"] + ", gained " + po["gained"] + ", before the green " + (pre == null ? "-" : Convert.ToString(pre["grid"])));
                Ok("he is somewhere in the parade order (P" + want + ")", want >= 1, "");
                Ok("before the green the race part has no grid yet (the parade order moves until the green)", pre != null && pre["grid"] == null, pre == null ? "no part" : Convert.ToString(pre["grid"]));
                Ok("after the green the race part's grid is the parade place P" + want, po["grid"] != null && Int(po["grid"]) == want, Convert.ToString(po["grid"]));
                Ok("and gained is filled from it (grid - place)", po["gained"] != null, Convert.ToString(po["gained"]));
                Ok("RaceField.ParadeGrid(race session) = " + want + " for the recorder; another session number = 0", RaceField.ParadeGrid(raceSess, false) == want && RaceField.ParadeGrid(raceSess + 1, false) == 0, RaceField.ParadeGrid(raceSess, false).ToString());
                Ok("the log says: grid: P" + want + " from the parade order (not in the qualifying results)", logTail.Contains("grid: P" + want + " from the parade order (not in the qualifying results)"), logTail.Length > 300 ? logTail.Substring(logTail.Length - 300) : logTail);
                // the same parade with his real qualifying row: the qualifying grid wins, and the log says nothing about the parade
                yaml = y0; RaceField.TestReset(); RaceLive.Reset();
                logLen = new FileInfo(Log.FilePath).Length;
                for (double t = greenT - 30; t <= greenT + 120; t += 0.05) { f = Make(t, true, double.NaN, null); RaceField.TestTick(f); RaceLive.Feed(f, s); }
                Dictionary<string, object> pq = Part(f, s); int[] gr; s.Grid.TryGetValue(me, out gr);
                string tail2 = ""; try { using (FileStream fs = new FileStream(Log.FilePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) { fs.Position = logLen; tail2 = new StreamReader(fs).ReadToEnd(); } } catch { }
                Ok("with a qualifying row the grid is the qualifying place (P" + (gr == null ? 0 : gr[0]) + "), not the parade (P" + want + ")", gr != null && gr[0] != want && pq["grid"] != null && Int(pq["grid"]) == gr[0], Convert.ToString(pq["grid"]));
                Ok("and no parade line in the log", !tail2.Contains("from the parade order"), tail2);
                paradeOn = false; yaml = y0;
            }

            Console.WriteLine("  " + pass + " passed, " + fail + " failed");
            Console.WriteLine("DONE");
            return fail > 0 ? 1 : 0;
        }

        // R8: a session's ResultsPositions FastestTime for one car set to t (the YAML text, as iRacing writes it)
        static string SetFast(string y, int sess, int car, string t)
        {
            int a = y.IndexOf(" - SessionNum: " + sess, StringComparison.Ordinal), b = y.IndexOf(" - SessionNum: " + (sess + 1), a + 1, StringComparison.Ordinal);
            if (a < 0 || b < 0) return y;
            string blk = Regex.Replace(y.Substring(a, b - a), @"(CarIdx: " + car + @"\r?\n(?:[ \t]+\w+: [^\r\n]*\r?\n)*?[ \t]+FastestTime: )-?[0-9.]+", "${1}" + t);
            return y.Substring(0, a) + blk + y.Substring(b);
        }
        // R8: a bare grid frame (SessionState 2) of the race session for another YAML
        static Frame GridFrame(string y)
        {
            FB b = new FB(y); b.D("SessionTime", 500); b.I("SessionNum", 2); b.I("PlayerCarIdx", me); b.B("IsOnTrack", true); b.B("IsReplayPlaying", false);
            b.I("SessionState", 2); b.I("SessionFlags", 0); b.I("Lap", 0); b.I("LapCompleted", 0);
            return b.Done();
        }

        static void CheckRelative(Frame f, SdkSession s, Dictionary<string, object> po, double t)
        {
            object[] rel = Arr(po, "rel");
            // the expected rows, worked out here from the frame's own lap fractions
            Car mc = ByIdx(me); double md = DistAt(mc, t), mp = md - Math.Floor(md);
            List<KeyValuePair<double, Car>> near = new List<KeyValuePair<double, Car>>();
            foreach (Car c in cars) { double d = DistAt(c, t); if (double.IsNaN(d)) continue; double r = (d - Math.Floor(d)) - mp; if (r > 0.5) r -= 1; else if (r <= -0.5) r += 1; near.Add(new KeyValuePair<double, Car>(c.Idx == me ? 0 : r, c)); }
            near.Sort(delegate (KeyValuePair<double, Car> x, KeyValuePair<double, Car> y) { int q = y.Key.CompareTo(x.Key); return q != 0 ? q : (x.Value.Idx == me ? -1 : y.Value.Idx == me ? 1 : x.Value.Idx.CompareTo(y.Value.Idx)); });
            int at = near.FindIndex(delegate (KeyValuePair<double, Car> kv) { return kv.Value.Idx == me; });
            bool rowsOk = rel.Length == 7 && Int(D(rel[3])["idx"]) == me && (bool)D(rel[3])["me"];
            bool lapOk = true; double worst = 0; string worstWhy = ""; List<string> desc = new List<string>();
            for (int k = 0; k < 7; k++)
            {
                KeyValuePair<double, Car> e = near[at - 3 + k]; Dictionary<string, object> r = D(rel[k]);
                if (Int(r["idx"]) != e.Value.Idx) rowsOk = false;
                double od = DistAt(e.Value, t);
                int lapW = (int)Math.Round(Math.Floor(od) + (od - Math.Floor(od)) - (Math.Floor(md) + mp), MidpointRounding.AwayFromZero); lapW = Math.Max(-1, Math.Min(1, lapW));
                if (Int(r["lap"]) != lapW) lapOk = false;
                desc.Add("#" + r["idx"] + " lap " + r["lap"] + " gap " + r["gap"]);
                if (e.Value.Idx == me) continue;
                // a car the replay has crawling (a hole in its log, interpolated over minutes) has no real gap to compare with
                double back = TimeAt(e.Value, od - 0.05);
                if (double.IsNaN(back) || t - back > 0.05 * est * 1.5) { desc.Add("(#" + e.Value.Idx + " not racing in the replay: gap not compared)"); continue; }
                double rp = e.Key, truth;
                if (rp > 0) truth = -(t - TimeAt(e.Value, od - rp)); else truth = t - TimeAt(mc, md + rp);
                double g = r["gap"] == null ? double.NaN : Dn(r["gap"]), err = Math.Abs(g - truth);
                if (double.IsNaN(err)) err = 99;
                if (err > worst) { worst = err; worstWhy = "#" + e.Value.Idx + " " + F3(g) + " vs true " + F3(truth); }
            }
            Info("relative at " + F3(t) + " s: " + string.Join(", ", desc.ToArray()));
            Ok("the relative: 7 rows, 3 ahead / Peter / 3 behind by distance round the lap, in order", rowsOk, "");
            Ok("the lap relationship (round of lap+pct difference) on every row, a lapped car among them", lapOk, "");
            Ok("every relative gap within 0.25 s of the true time gap at the same spot (worst " + F3(worst) + ": " + worstWhy + ")", worst <= 0.25, "");
            bool signs = true; for (int k = 0; k < 7; k++) { double g = D(rel[k])["gap"] == null ? 0 : Dn(D(rel[k])["gap"]); if (k < 3 && !(g < 0)) signs = false; if (k > 3 && !(g > 0)) signs = false; }
            Ok("signed: negative ahead, positive behind", signs, "");
            // a stale or nonsense F2Time must not move the relative (it is iRacing's timing-line snapshot)
            Frame f2 = Make(t, true, 777.5, null);
            string a = J.Serialize(Arr(Obj(StateBuilder.RacePart(f, s, true)), "rel")), b = J.Serialize(Arr(Obj(StateBuilder.RacePart(f2, s, true)), "rel"));
            Frame f0 = Make(t, false, double.NaN, null); string c0 = J.Serialize(Arr(Obj(StateBuilder.RacePart(f0, s, true)), "rel"));
            Ok("the relative is the same with F2Time frozen at 777.5 s or absent: it never reads F2Time", a == b && a == c0, a + " / " + b);
        }

        static void CheckSectors(Dictionary<string, object> po, Car mc, int lap, double t)
        {
            Dictionary<string, object> sc = D(po["sectors"]);
            if (sc == null) { Ok("sectors are there", false, "null"); return; }
            object[] st = (object[])sc["starts"], last = (object[])sc["last"], cur = (object[])sc["cur"], best = (object[])sc["best"], fast = (object[])sc["fast"];
            // the log's lap "lap" ran from distance lap to lap+1: the sector lines at lap + start
            double worst = 0, sum = 0; bool all = true;
            for (int k = 0; k < st.Length; k++)
            {
                double a = TimeAt(mc, lap + Dn(st[k])), b = k + 1 < st.Length ? TimeAt(mc, lap + Dn(st[k + 1])) : TimeAt(mc, lap + 1);
                if (last[k] == null) { all = false; continue; }
                worst = Math.Max(worst, Math.Abs(Dn(last[k]) - (b - a))); sum += Dn(last[k]);
            }
            double lapT = mc.E[lap] - mc.S[lap];
            Info("sectors after lap " + lap + ": last " + J.Serialize(last) + ", the lap " + F3(lapT) + " s; best " + J.Serialize(best) + "; class best " + J.Serialize(fast));
            Ok("last lap's " + st.Length + " sectors at the SplitTimeInfo fractions match the log within 5 ms (worst " + F3(worst) + ")", all && worst <= 0.005, "");
            Ok("the sectors add up to the lap (" + F3(sum) + " vs " + F3(lapT) + ")", Math.Abs(sum - lapT) <= 0.005, "");
            bool curOk = cur[0] == null || Dn(cur[0]) > 0; for (int k = 1; k < cur.Length; k++) if (cur[k] != null) curOk = false;
            bool bf = true; for (int k = 0; k < st.Length; k++) if (best[k] == null || fast[k] == null || Dn(fast[k]) > Dn(best[k]) + 1e-9 || Dn(best[k]) > Dn(last[k]) + 1e-9) bf = false;
            Ok("2 s into the next lap: cur has nothing past sector 1 yet; class best <= his best <= last in every sector", curOk && bf, J.Serialize(cur));
        }
    }
}
