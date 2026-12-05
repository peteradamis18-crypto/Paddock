// Entry point for tests\review-test.ps1 only: compiled with dash\src\*.cs (the build.ps1 list, csc /main:IRDash.ReviewMain) into a
// throw-away exe in %TEMP%, so the review engine (dash\src\review.cs) is asked about real telemetry offline, without irdash.
//   review.exe <root> <work dir> <telemetry dir> <12 Nov race> <13 Nov race | -> <2-lap cut> <no-lap cut>
// Prints "ok ..." / "FAIL ..." / "skip ..." lines and DONE; the test counts them. Reads the .ibt files only; writes only <work dir>.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class ReviewMain
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static void Ok(string what, bool cond, string why) { Console.WriteLine((cond ? "ok " : "FAIL ") + what + (cond || string.IsNullOrEmpty(why) ? "" : " (" + why + ")")); }
        static void Ok(string what, bool cond) { Ok(what, cond, ""); }
        static void Skip(string what) { Console.WriteLine("skip " + what); }

        static Dictionary<string, object> Obj(string j) { try { return new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(j) as Dictionary<string, object>; } catch { return null; } }
        static object G(object d, string k) { Dictionary<string, object> x = d as Dictionary<string, object>; object o; return x != null && x.TryGetValue(k, out o) ? o : null; }
        static object[] A(object o) { return o as object[] ?? new object[0]; }
        static double D(object o) { double v; return o != null && double.TryParse(Convert.ToString(o, Inv), NumberStyles.Float, Inv, out v) ? v : double.NaN; }
        static int I(object o) { double v = D(o); return double.IsNaN(v) ? -999 : (int)Math.Round(v); }
        static string S(object o) { return o == null ? "" : Convert.ToString(o, Inv); }
        static string Short(string j) { return j == null ? "null" : (j.Length > 400 ? j.Substring(0, 400) + "..." : j); }

        static string Route(string path, string query, out int code)
        {
            Dictionary<string, string> q = new Dictionary<string, string>();
            foreach (string kv in query.Split('&')) { int e = kv.IndexOf('='); if (e > 0) q[kv.Substring(0, e)] = Uri.UnescapeDataString(kv.Substring(e + 1)); }
            string type; byte[] b = Review.Route(path, q, out code, out type);
            return type.StartsWith("application/octet", StringComparison.Ordinal) ? "BIN:" + Encoding.ASCII.GetString(b, 0, Math.Min(4, b.Length)) + ":" + Encoding.UTF8.GetString(b, 8, Math.Min(b.Length - 8, 20000)) : Encoding.UTF8.GetString(b);
        }

        // the "card" checks every review must pass: at most 3, ranked by loss, the words lint clean
        static void Cards(string tag, Dictionary<string, object> rv, bool advice)
        {
            object[] cards = A(G(rv, "cards"));
            double last = double.MaxValue; bool ranked = true, lint = true, sample = true, adv = true; string bad = "";
            foreach (object c in cards)
            {
                double lost = D(G(c, "lost")); if (lost > last + 1e-9) ranked = false; last = lost;
                string line = S(G(G(c, "corner"), "label")) + ": " + S(G(c, "happened"));
                string r1 = Review.Lint(line), r2 = Review.LintLine(S(G(c, "tryThis")));
                if (r1 != null || r2 != null) { lint = false; bad = line + " | " + S(G(c, "tryThis")) + " -> " + (r1 ?? r2); }
                if (S(G(c, "sample")).Length == 0) sample = false;
                if (advice != (S(G(c, "tryThis")).Length > 0)) adv = false;
            }
            Ok(tag + ": at most 3 cards, ranked by seconds lost", cards.Length <= 3 && ranked);
            Ok(tag + ": every card passes Lint (a corner and a number, 14 words at most, nothing on the never-say list)", lint, bad);
            Ok(tag + ": every card says its sample size", sample);
            Ok(tag + (advice ? ": every card has a \"try this\" line" : ": no advice on any card"), adv);
            // W2 (audit item 16): the facts as fields, so the page never parses the sentences; seconds in thousandths
            bool st = true; string sbad = "";
            foreach (object c in cards)
            {
                string ph = S(G(c, "phase")), u = S(G(c, "unit")); object v = G(c, "value");
                bool shape = ph.Length == 0 ? v == null : (v != null && D(v) >= 0 && (((ph == "brake" || ph == "throttle") && u == "m") || ((ph == "entry" || ph == "apex" || ph == "exit") && (u == "mph" || u == "km/h"))));
                bool samp = (I(G(c, "hit")) > 0 && I(G(c, "of")) >= I(G(c, "hit"))) || I(G(c, "onLap")) > 0;
                bool adv2 = (G(c, "advice") is bool) && (bool)G(c, "advice") == advice;
                bool board = ph != "brake" || !advice || G(c, "board") == null || (I(G(c, "board")) >= 50 && I(G(c, "board")) <= 200);
                double lost = D(G(c, "lost")); bool milli = Math.Abs(lost * 1000 - Math.Round(lost * 1000)) < 1e-6;
                if (!(shape && samp && adv2 && board && milli)) { st = false; sbad = new JavaScriptSerializer().Serialize(c); }
            }
            Ok(tag + ": every card carries its facts as fields (phase, value + unit, board, advice, hit / of or onLap) and the seconds to the thousandth", st, Short(sbad));
        }

        static int Main(string[] a)
        {
            string root = a[0], work = a[1], tele = a[2], f12 = a[3], f13 = a[4] == "-" ? null : a[4], cut2 = a[5], cut0 = a[6];
            LapStore.Dir = Path.Combine(work, "laps"); Review.Dir = Path.Combine(work, "review");
            Vault.Root = Path.Combine(work, "vault"); Directory.CreateDirectory(Path.Combine(Vault.Root, "field"));
            RaceField.Init(work);
            Corners.DataRoot = Directory.Exists(Path.Combine(work, @"data\corners")) ? work : root; TrackMaps.MapsDir = Path.Combine(root, @"dash\maps"); TrackMaps.TelemetryDir = tele;
            Jobs.GraceMs = 300;
            bool on = false; Jobs.SessionOn = delegate { return on; };

            // ---------------------------------------------------------------- 1. the 12 Nov race
            Console.WriteLine("section 1. the 12 Nov race (lap truth on the review too)");
            string j12 = Review.BuildNow(f12);
            Dictionary<string, object> rv = Obj(j12), ses = G(rv, "session") as Dictionary<string, object>;
            Ok("1. the review is ready", S(G(rv, "state")) == "ready", Short(j12));
            Ok("1. best 1:33.832 on lap 9", Math.Abs(D(G(G(ses, "best"), "time")) - 93.832) < 0.0005 && I(G(G(ses, "best"), "lap")) == 9, Short(S(new JavaScriptSerializer().Serialize(G(ses, "best")))));
            Ok("1. 10 laps, 7 counted (session.laps / session.clean)", I(G(ses, "laps")) == 10 && I(G(ses, "clean")) == 7, G(ses, "laps") + "/" + G(ses, "clean"));
            int cnt = 0, pbs = 0, pbLap = 0; foreach (object l in A(G(rv, "laps"))) { if (G(l, "counted") is bool && (bool)G(l, "counted")) cnt++; if (G(l, "pb") is bool && (bool)G(l, "pb")) { pbs++; pbLap = I(G(l, "n")); } }
            Ok("1. the lap list: 7 counted, one pb (lap 9)", cnt == 7 && pbs == 1 && pbLap == 9, cnt + " counted, pb " + pbLap);
            Ok("1. the type is Race, units imperial", S(G(ses, "type")) == "Race" && S(G(rv, "units")) == "imperial");
            Ok("1. the reference is this session's lap 9 (kind session)", S(G(G(ses, "ref"), "kind")) == "session" && I(G(G(ses, "ref"), "lap")) == 9);
            object[] cards = A(G(rv, "cards"));
            Ok("1. three cards", cards.Length == 3, cards.Length + " cards, note " + S(G(rv, "note")));
            Cards("1", rv, true);
            foreach (object c in cards) Console.WriteLine("info card " + I(G(c, "rank")) + " " + S(G(G(c, "corner"), "label")) + " " + S(G(c, "lost")) + " s | " + S(G(c, "happened")) + " | " + S(G(c, "tryThis")) + " | " + S(G(c, "sample")) + " | " + S(G(c, "phase")));
            string plan = S(G(rv, "plan"));
            Console.WriteLine("info plan " + plan);
            if (cards.Length > 0)
            {
                string lab = S(G(G(cards[0], "corner"), "label")), name = S(G(G(cards[0], "corner"), "name"));
                string spoken = lab.StartsWith("T") ? "Turn " + lab.Substring(1) : lab;
                Ok("1. the plan names card 1's corner and lints clean", plan.StartsWith("Next time: ") && (plan.Contains(spoken) || (name.Length > 0 && plan.Contains(name))) && Review.Lint(plan) == null, plan + " / " + Review.Lint(plan));
            }
            object[] gain = A(G(G(rv, "map"), "gain")); double sum = 0; foreach (object g in gain) sum += D(g);
            int mapLap = I(G(G(rv, "map"), "lap")); double lapT = double.NaN; foreach (object l in A(G(rv, "laps"))) if (I(G(l, "n")) == mapLap) lapT = D(G(l, "time"));
            Ok("1. map.gain: 100 values summing to about best - lap " + mapLap, gain.Length == 100 && Math.Abs(sum - (93.832 - lapT)) < 0.05, "sum " + sum.ToString("0.000", Inv) + " vs " + (93.832 - lapT).ToString("0.000", Inv));
            Ok("1. map.marks: one per card", A(G(G(rv, "map"), "marks")).Length == cards.Length);
            Ok("1. the optimal lap is no slower than the best", D(G(G(rv, "optimal"), "time")) <= 93.832 + 0.001 && A(G(G(rv, "optimal"), "from")).Length == 24, S(G(G(rv, "optimal"), "time")));
            // W27-A (findings-pass-23, not verified there): each of the 24 mini-sectors carries its time, and they add up to optimal.time
            double osum = 0; bool otimes = true;
            foreach (object o in A(G(G(rv, "optimal"), "from"))) { double t = D(G(o, "time")); if (double.IsNaN(t) || t <= 0) otimes = false; else osum += t; }
            Ok("1. W27-A optimal.from: 24 mini-sector times summing to optimal.time within 0.002 s", otimes && Math.Abs(osum - D(G(G(rv, "optimal"), "time"))) <= 0.002,
               "sum " + osum.ToString("0.0000", Inv) + " vs " + S(G(G(rv, "optimal"), "time")));
            Ok("1. no note on a session with 7 clean laps", G(rv, "note") == null);
            Ok("1. no field log here: race is null", G(rv, "race") == null);
            Ok("1. the cache file is written (and no .tmp is left)", File.Exists(Review.CachePath(f12)) && File.Exists(Review.CornersPath(f12)) && Directory.GetFiles(Review.Dir, "*.tmp").Length == 0);
            Ok("1. the cache answers the same review", Review.Cached(f12) == j12);

            // ---------------------------------------------------------------- 3. the 13 Nov race with its field log
            Console.WriteLine("section 3. the 13 Nov race");
            if (f13 == null) Skip("3. the 13 Nov 16-27-02 race file is not readable here: section 3 and the 'ever' reference of section 5 cannot run");
            else
            {
                FileLaps fl = LapStore.ForFile(f13);
                string yaml; using (IbtFile t = IbtFile.Open(f13, false)) yaml = t.Yaml;
                int sn = -1; foreach (LapRec l in fl.Laps) if (Career.SessionTypeOf(yaml, l.SessionNum).ToLowerInvariant().Contains("race")) sn = l.SessionNum;
                int maxLap = 0; foreach (LapRec l in LapStore.OfSession(fl, sn)) if (l.N > maxLap) maxLap = l.N;
                Ok("3. the file holds a race with laps", sn >= 0 && maxLap >= 3, "session " + sn + ", " + maxLap + " laps");
                // a field log for that race: 19 cars, Peter (idx 3) from P7 to P4, in traffic for the first half, clean air after it.
                // (The real log of that race is in the rig's vault\field: the lead checks it live.)
                FileInfo fi = new FileInfo(f13);
                long start = (long)(IbtFile.StartFromName(fi.Name) - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
                long end = (long)(fi.LastWriteTimeUtc - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
                RfData d = new RfData(); d.Id = "f20261113-162702-" + sn; d.StartMs = start + 60000; d.EndMs = end - 30000; d.Track = fl.Track; d.TrackName = fl.Track; d.Config = fl.Config;
                d.TrackId = fl.TrackId; d.SessNum = sn; d.SessType = "Race"; d.Me = 3; d.LengthM = 4088;
                int[] pos = new int[maxLap + 1];
                for (int n = 1; n <= maxLap; n++) pos[n] = Math.Max(4, 7 - (n - 1) * 3 / Math.Max(1, maxLap - 2));
                pos[maxLap] = 4;
                int other = 0;
                for (int idx = 0; idx < 19; idx++)
                {
                    RfCar c = new RfCar(); c.Idx = idx; c.Me = idx == 3; c.Cls = "4083"; c.ClsName = "GR86"; c.IR = 1500 + idx * 20; c.Num = (idx + 10).ToString(Inv); c.Name = "Driver " + idx;
                    c.ResBest = 90 + idx * 0.1;                                    // W12-B: the sim's best laps: idx 0-2 quicker than him (idx 3), P4 OF 19
                    int rank = c.Me ? 0 : ++other;
                    for (int n = 1; n <= maxLap; n++)
                    {
                        RfLap l = new RfLap(); l.N = n;
                        double off = c.Me ? 3 * (pos[n] - 1) + (n <= maxLap / 2 ? 0.5 : 2.5) : 3 * rank;
                        l.E = 1000 + 100 * n + off;
                        double offPrev = n == 1 ? off : (c.Me ? 3 * (pos[n - 1] - 1) + (n - 1 <= maxLap / 2 ? 0.5 : 2.5) : 3 * rank);
                        l.S = 1000 + 100 * (n - 1) + offPrev;
                        int p = 1; if (c.Me) p = pos[n]; else p = rank < pos[n] ? rank : rank + 1;
                        l.Pos = p; l.CPos = p; c.Laps.Add(l);
                    }
                    d.Cars.Add(c);
                }
                File.WriteAllText(Path.Combine(Path.Combine(Vault.Root, "field"), d.Id + ".json"), d.ToJson(true, null, false), new UTF8Encoding(false));
                // W11-C: the recorder's sidecar of THIS race (its identity read from the file, as the recorder writes it): laps every
                // 100 s of video, four incidents: two in lap 1 (one tick), one in lap 4, one before lap 1 (lap 0)
                LapRec b13 = LapStore.Best(LapStore.OfSession(fl, sn));
                ShareEv ev13 = Analysis.ShareEvent(fi.Name, b13 != null ? b13.N : 1, 0, true, 0, false);
                string sess = Path.Combine(Vault.Root, "sessions"); Directory.CreateDirectory(sess);
                StringBuilder sc = new StringBuilder("{\"schema\":2,\"id\":\"20261113-212702-road-atlanta\",\"uniqueId\":" + ev13.Unique + ",\"sessionNum\":" + ev13.SessNum +
                    ",\"track\":" + Json_.S(fl.Track) + ",\"car\":" + Json_.S(fl.Car) + ",\"sessionType\":\"Race\",\"startMs\":" + (start - 60000) + ",\"endMs\":" + (end + 60000) + ",\"durationSec\":3000,\"laps\":[");
                for (int n = 1; n <= maxLap; n++) sc.Append(n > 1 ? "," : "").Append("{\"n\":" + n + ",\"offset\":" + (100 * n) + ",\"time\":100}");
                sc.Append("],\"incidents\":[{\"offset\":150.5,\"count\":2},{\"offset\":160,\"count\":1},{\"offset\":450,\"count\":4},{\"offset\":50,\"count\":1}]}");
                File.WriteAllText(Path.Combine(sess, "20261113-212702-road-atlanta.json"), sc.ToString(), new UTF8Encoding(false));
                File.WriteAllBytes(Path.Combine(sess, "20261113-212702-road-atlanta.mp4"), new byte[16]);
                Console.WriteLine("info 13nov identity unique " + ev13.Unique + " session " + ev13.SessNum + (ev13.Err.Length > 0 ? " err " + ev13.Err : ""));
                string j13 = Review.BuildNow(f13);
                Dictionary<string, object> r13 = Obj(j13), s13 = G(r13, "session") as Dictionary<string, object>, race = G(r13, "race") as Dictionary<string, object>;
                Ok("3. the review is about the race session", S(G(s13, "type")) == "Race" && I(G(s13, "sessionNum")) == sn, S(G(s13, "type")) + " " + S(G(s13, "sessionNum")));
                Ok("3. race is filled", race != null, Short(j13));
                Ok("3. the result: P4 of 19 from the .ibt grid P5 (W1-12: the grid beats the made-up log's first crossing P7)", I(G(G(s13, "result"), "finish")) == 4 && I(G(G(s13, "result"), "field")) == 19 && I(G(G(s13, "result"), "start")) == 5, Short(new JavaScriptSerializer().Serialize(G(s13, "result"))));
                object[] ps = A(G(race, "positions"));
                Ok("3. positions by lap: one per lap, ending P4", ps.Length == maxLap && I(ps[ps.Length - 1]) == 4, new JavaScriptSerializer().Serialize(ps));
                // W9-B: the gap to the leader per lap and the pit laps travel with the race story, so REVIEW draws its gap line
                object[] gs = A(G(race, "gaps")); int gNum = 0; bool gOk = true;
                foreach (object g in gs) { if (g == null) continue; double gd = D(g); if (double.IsNaN(gd) || gd < 0) gOk = false; else gNum++; }
                Ok("3. W9-B gaps by lap: one per lap (seconds or null), at least 3 known, none negative; pits is a list of laps", gs.Length == maxLap && gNum >= 3 && gOk && G(race, "pits") is object[], new JavaScriptSerializer().Serialize(gs) + " pits " + new JavaScriptSerializer().Serialize(G(race, "pits")));
                Ok("3. pace against the field: his median, the field's, 19 cars", !double.IsNaN(D(G(G(race, "pace"), "mine"))) && !double.IsNaN(D(G(G(race, "pace"), "field"))) && I(G(G(race, "pace"), "cars")) == 19, new JavaScriptSerializer().Serialize(G(race, "pace")));
                Ok("3. at most three costliest corners", A(G(race, "corners")).Length <= 3);
                object air = G(race, "cleanAir");
                Ok("3. at most one clean-air card, marked as one", air == null || (G(air, "cleanAir") is bool && (bool)G(air, "cleanAir") && S(G(air, "sample")).StartsWith("clean-air lap")), Short(new JavaScriptSerializer().Serialize(air)));
                if (air != null) Ok("3. the clean-air card lints clean", Review.Lint(S(G(G(air, "corner"), "label")) + ": " + S(G(air, "happened"))) == null);
                if (air != null) Ok("3. the clean-air card names its lap as a number (onLap, W2)", I(G(air, "onLap")) > 0 && S(G(air, "sample")) == "clean-air lap " + I(G(air, "onLap")), Short(new JavaScriptSerializer().Serialize(air)));
                bool rc = true; foreach (object o in A(G(race, "corners"))) { double l = D(G(o, "lost")); if (double.IsNaN(l) || Math.Abs(l * 1000 - Math.Round(l * 1000)) > 1e-6 || !(G(o as Dictionary<string, object>, "name") is string)) rc = false; }
                Ok("3. the costliest corners carry their name and the seconds to the thousandth (W2)", rc, Short(new JavaScriptSerializer().Serialize(G(race, "corners"))));
                // W10-C: each row says how many laps lost time there (hit OF of, as the cards), and no row is under 0.020 s (noise)
                object[] rcs = A(G(race, "corners")); bool ho = rcs.Length > 0, cardsAgree = true;
                foreach (object o in rcs)
                {
                    Dictionary<string, object> cd = o as Dictionary<string, object>;
                    if (cd == null || !cd.ContainsKey("hit") || !cd.ContainsKey("of") || I(cd["of"]) < 1 || I(cd["hit"]) < 0 || I(cd["hit"]) > I(cd["of"]) || D(cd["lost"]) < 0.020) ho = false;
                    // the same corner on a card says the same n OF m (both come from one coach row)
                    foreach (object c in A(G(r13, "cards")))
                        if (cd != null && I(G(G(c, "corner"), "n")) == I(cd["n"]) && I(G(c, "of")) > 0 && (I(G(c, "hit")) != I(cd["hit"]) || I(G(c, "of")) != I(cd["of"]))) cardsAgree = false;
                }
                Ok("3. W10-C every TIME LOST row carries hit and of (0 <= hit <= of, of >= 1) and none is under 0.020 s", ho, Short(new JavaScriptSerializer().Serialize(rcs)));
                Ok("3. W10-C a row and a card about the same corner say the same n OF m", cardsAgree, Short(new JavaScriptSerializer().Serialize(G(r13, "cards"))));
                Ok("3. W27-A the answer is layout v 8 (old caches with the cm pace and not-best incident laps are built again)", I(G(r13, "v")) == 8 && Review.Version == 8, S(G(r13, "v")));
                // W27-A: pace.mine is the median of this race's counted laps (RACES' MEDIAN), not the field log's
                double m13 = Analysis.PaceMine(LapStore.OfSession(fl, sn));
                Ok("3. W27-A pace.mine = the median of the counted laps (" + m13.ToString("0.000", Inv) + ")", Math.Abs(D(G(G(race, "pace"), "mine")) - Math.Round(m13, 3)) < 0.0005, new JavaScriptSerializer().Serialize(G(race, "pace")));
                // W27-A (the lead's ruling on item 6): each row also says how many of ALL his laps were clean at that corner
                bool chOk = rcs.Length > 0; string chs = "";
                foreach (object o in rcs)
                {
                    int ch = I(G(o, "cleanHere")), co = I(G(o, "cleanOf"));
                    chs += (chs.Length > 0 ? "," : "") + S(G(o, "label")) + " " + ch + "/" + co + " (coach " + I(G(o, "hit")) + "/" + I(G(o, "of")) + ")";
                    if (ch < 0 || co < 1 || ch > co || co < I(G(o, "of")) || co > maxLap) chOk = false;
                }
                Console.WriteLine("info 13nov clean here " + chs);
                Ok("3. W27-A every TIME LOST row carries cleanHere OF cleanOf: all his laps measured there (at least the coach's sample, at most the race's laps)", chOk, chs);
                // W27-A: the made-up field log never has him in P1: ledFrom null (the key always there)
                Ok("3. W27-A ledFrom: null when he never crossed the line in P1 (Debrief.FirstLeadLap 0)", race.ContainsKey("ledFrom") && race["ledFrom"] == null, S(G(race, "ledFrom")));
                // W27-A: the made-up field log has no corners, so the incidents are placed with the review's own (Road Atlanta's Lovely turns)
                string icn = ""; foreach (object o in A(G(race, "incidents"))) icn += (icn.Length > 0 ? "," : "") + I(G(o, "lap")) + ":" + S(G(o, "corner"));
                Console.WriteLine("info 13nov incident turns " + icn);
                bool turnsOk = true; foreach (object o in A(G(race, "incidents"))) if ((I(G(o, "lap")) == 0) != (S(G(o, "corner")).Length == 0)) turnsOk = false;
                Ok("3. W27-A with no corners in the field log every incident in a lap gets the review's own turn (1:T7, 1:T8, 4:T7); lap 0 none", turnsOk && icn == "1:T7,1:T8,4:T7,0:", icn);
                // W18-C: incidentCost = the incident laps' time over his median clean lap (a lap under it adds nothing), from the answer's own laps
                Ok("3. W18-C the answer carries incidentCost (a number or null, the key always there)", race.ContainsKey("incidentCost"), Short(new JavaScriptSerializer().Serialize(race)));
                Ok("3. W12-B bestRank from the same field log: P4 OF 19, FASTEST 90.000", I(G(G(race, "bestRank"), "rank")) == 4 && I(G(G(race, "bestRank"), "of")) == 19 && j13.Contains("\"bestRank\":{\"rank\":4,\"of\":19,\"fastest\":90.000}"), new JavaScriptSerializer().Serialize(G(race, "bestRank")));
                // W11-C: the gap to the car directly ahead at his crossing, from the same field log (made up: 0.5 s behind it in the
                // first half, 2.5 s after), one per lap
                object[] ah = A(G(race, "ahead")); bool ahOk = ah.Length == maxLap;
                for (int n = 1; ahOk && n <= maxLap; n++) if (Math.Abs(D(ah[n - 1]) - (n <= maxLap / 2 ? 0.5 : 2.5)) > 0.0005) ahOk = false;
                Ok("3. W11-C ahead by lap: one per lap, 0.500 then 2.500 (the car one place up at his crossing), thousandths", ahOk && j13.Contains("\"ahead\":[0.500,"), new JavaScriptSerializer().Serialize(ah));
                object[] ic = A(G(race, "incidents"));
                string icl = ""; foreach (object o in ic) icl += (icl.Length > 0 ? "," : "") + I(G(o, "lap"));
                Ok("3. W11-C incidents from the verified recording's sidecar: laps 1, 1, 4 and 0 (before lap 1), each with a corner field", G(race, "incidents") is object[] && icl == "1,1,4,0" && Array.TrueForAll(ic, o => G(o, "corner") is string), icl + " " + new JavaScriptSerializer().Serialize(G(race, "incidents")));
                // no video for that sidecar: not a recording, so nothing is known (null), and the gap to the car ahead stays
                File.Delete(Path.Combine(sess, "20261113-212702-road-atlanta.mp4"));
                Dictionary<string, object> r13b = Obj(Review.BuildNow(f13)), race13b = G(r13b, "race") as Dictionary<string, object>;
                Ok("3. W11-C no recording: incidents null, ahead still drawn", race13b != null && race13b.ContainsKey("incidents") && race13b["incidents"] == null && A(G(race13b, "ahead")).Length == maxLap, Short(new JavaScriptSerializer().Serialize(race13b)));
                // another race's recording (session number off by one) is never used
                File.WriteAllBytes(Path.Combine(sess, "20261113-212702-road-atlanta.mp4"), new byte[16]);
                File.WriteAllText(Path.Combine(sess, "20261113-212702-road-atlanta.json"), sc.ToString().Replace("\"sessionNum\":" + ev13.SessNum + ",", "\"sessionNum\":" + (ev13.SessNum + 1) + ","), new UTF8Encoding(false));
                Dictionary<string, object> race13c = G(Obj(Review.BuildNow(f13)), "race") as Dictionary<string, object>;
                Ok("3. W11-C a recording of another session: incidents null", race13c != null && race13c.ContainsKey("incidents") && race13c["incidents"] == null);
                File.WriteAllText(Path.Combine(sess, "20261113-212702-road-atlanta.json"), sc.ToString(), new UTF8Encoding(false));
                Ok("3. the result carries the incidents as a number or null (W2)", (G(s13, "result") as Dictionary<string, object>).ContainsKey("inc"), Short(new JavaScriptSerializer().Serialize(G(s13, "result"))));
                { Dictionary<string, object> rr = G(s13, "result") as Dictionary<string, object>; Ok("3. W46-B/C the result carries incLimit (number or null), official and ai (true/false), sof (number or null) and series (text)", rr != null && rr.ContainsKey("incLimit") && rr["official"] is bool && rr["ai"] is bool && rr.ContainsKey("sof") && rr["series"] is string && (rr["incLimit"] == null || I(rr["incLimit"]) > 0) && ((bool)rr["official"] || (string)rr["series"] == ""), Short(new JavaScriptSerializer().Serialize(rr))); }
                Cards("3", r13, I(G(s13, "clean")) >= 3);
                Console.WriteLine("info 13nov clean " + S(G(s13, "clean")) + " best " + new JavaScriptSerializer().Serialize(G(s13, "best")) + " cleanAir " + (air == null ? "none" : S(G(air, "sample"))));
            }


            // ---------------------------------------------------------------- 3a. W18-C the incident cost from a made-up lap list
            Console.WriteLine("section 3a. W18-C the incident cost");
            {
                List<LapRec> il = new List<LapRec>();
                double[] tm = { 120.0, 100.0, 101.0, 99.0, 100.0, 99.0, 100.0, 101.2, 100.0, 98.0, 100.0 };   // lap 1 is the start lap, not counted
                for (int n = 1; n <= tm.Length; n++) { LapRec l = new LapRec(); l.N = n; l.Time = tm[n - 1]; l.Counted = !(n == 1 || n == 3 || n == 5 || n == 8); il.Add(l); }
                List<KeyValuePair<int, string>> inc3 = new List<KeyValuePair<int, string>>();
                inc3.Add(new KeyValuePair<int, string>(3, "T1")); inc3.Add(new KeyValuePair<int, string>(3, "T2")); inc3.Add(new KeyValuePair<int, string>(6, "T3")); inc3.Add(new KeyValuePair<int, string>(8, "T4")); inc3.Add(new KeyValuePair<int, string>(0, ""));
                // lap 3 once (+1.0), lap 6 is a 99 (under the median: nothing), lap 8 +1.2, lap 0 no lap: 2.2
                double c3 = Analysis.IncidentCost(inc3, il);
                Ok("3a. W18-C three incident laps (one under the median adds nothing, a lap twice counts once, lap 0 none): +2.200", Math.Abs(c3 - 2.2) < 0.0005, c3.ToString(Inv));
                Ok("3a. W18-C no incident (null list) or an empty list: NaN (the page draws nothing)", double.IsNaN(Analysis.IncidentCost(null, il)) && double.IsNaN(Analysis.IncidentCost(new List<KeyValuePair<int, string>>(), il)));
                List<KeyValuePair<int, string>> only0 = new List<KeyValuePair<int, string>>(); only0.Add(new KeyValuePair<int, string>(0, ""));
                Ok("3a. W18-C only a lap-0 incident: NaN", double.IsNaN(Analysis.IncidentCost(only0, il)));
                foreach (LapRec l in il) l.Counted = false;
                Ok("3a. W18-C no clean lap, no median: NaN", double.IsNaN(Analysis.IncidentCost(inc3, il)));
            }
            // ---------------------------------------------------------------- 3b. W12-B the best-lap rank on the real field file shape
            Console.WriteLine("section 3b. the best-lap rank (the Lime Rock 3 Dec field log, names taken out)");
            string flr = Path.Combine(root, @"tests\fixtures\review\field-limerock.json");
            RfData lr = File.Exists(flr) ? RfData.FromJson(File.ReadAllText(flr)) : null;
            Ok("3b. the Lime Rock field log reads: 20 cars, his index 0", lr != null && lr.Cars.Count == 20 && lr.Me == 0, lr == null ? "no file" : lr.Cars.Count + " cars, me " + lr.Me);
            Dictionary<string, object> brk = Obj(Analysis.BestRank(lr));
            Ok("3b. his best 58.571 is P10 OF 20; the class's fastest 58.085", I(G(brk, "rank")) == 10 && I(G(brk, "of")) == 20 && Math.Abs(D(G(brk, "fastest")) - 58.085) < 0.0005 && Analysis.BestRank(lr).Contains("\"fastest\":58.085"), Analysis.BestRank(lr));
            if (lr != null) { lr.Car(lr.Me).ResBest = -1; }
            Ok("3b. no best lap of his: no rank (null)", lr != null && Analysis.BestRank(lr) == null);
            Ok("3b. no field log: no rank (null)", Analysis.BestRank(null) == null);

            // ---------------------------------------------------------------- 3c. W27-A Road America 4 Dec (won from P20): the figures tell the truth
            Console.WriteLine("section 3c. W27-A REVIEW's figures (the Road America 4 Dec race: its laps and its field log, names taken out)");
            {
                // the race's 11 laps as the lap store has them (live /api/review): lap 1 no time, 2-4 not counted by iRacing, 7 incident
                double[] rt = { 87.279, 84.676, 85.027, 85.883, 84.499, 85.125, 85.961, 84.573, 85.877, 86.118, 86.796 };
                string[] rw = { "no-time", "not-best", "not-best", "not-best", "", "", "incident", "", "", "", "" };
                List<LapRec> ra = new List<LapRec>();
                for (int n = 1; n <= rt.Length; n++) { LapRec l = new LapRec(); l.N = n; l.Time = rt[n - 1]; l.Why = rw[n - 1]; l.Counted = rw[n - 1].Length == 0; l.Incident = n == 7; ra.Add(l); }
                double pm = Analysis.PaceMine(ra);
                Ok("3c. W27-A pace.mine = the median of the 6 counted laps: 85.501 (RACES' MEDIAN, not the field log's 85.877)", Math.Abs(pm - 85.501) < 0.0005, pm.ToString("0.0000", Inv));
                Ok("3c. W27-A no counted lap: no pace (NaN, null in the answer)", double.IsNaN(Analysis.PaceMine(new List<LapRec>())) && double.IsNaN(Analysis.PaceMine(null)));
                // the recorder's incidents of that race: laps 2, 3, 4 and twice 7 (8x)
                List<KeyValuePair<int, string>> ri = new List<KeyValuePair<int, string>>();
                foreach (int n in new int[] { 2, 3, 4, 7, 7 }) ri.Add(new KeyValuePair<int, string>(n, ""));
                List<int> il3 = new List<int> { 2, 3, 4, 7 };
                string words = ""; foreach (LapRec l in ra) if (!l.Counted) words += (words.Length > 0 ? "," : "") + l.N + ":" + Analysis.WhyCode(l, il3);
                Ok("3c. W27-A not counted with an incident is an incident: 1:no-time, 2-4 and 7 incident", words == "1:no-time,2:incident,3:incident,4:incident,7:incident", words);
                Ok("3c. W27-A not-best without an incident stays not-best; the lap store's own incident flag counts too; a counted lap stays \"\"",
                   Analysis.WhyCode(ra[1], new List<int>()) == "not-best" && Analysis.WhyCode(ra[1], null) == "not-best" && Analysis.WhyCode(ra[4], il3) == "" &&
                   Analysis.WhyCode(new LapRec { N = 3, Why = "not-best", Incident = true }, null) == "incident" && Analysis.WhyCode(new LapRec { N = 9, Why = "pit" }, new List<int> { 9 }) == "pit");
                double c = Analysis.IncidentCost(ri, ra);
                Ok("3c. W27-A incidentCost tonight stays 0.842 (lap 4 +0.382, lap 7 +0.460; laps 2 and 3 under the median add nothing)", Math.Abs(c - 0.842) < 0.0005, c.ToString(Inv));
                List<KeyValuePair<int, string>> ri1 = new List<KeyValuePair<int, string>>(ri); ri1.Add(new KeyValuePair<int, string>(1, "T1"));
                double c1 = Analysis.IncidentCost(ri1, ra);
                Ok("3c. W27-A a lap 1 incident adds nothing (lap 1 has no time of iRacing's: the 87.279 holds the standing start)", Math.Abs(c1 - 0.842) < 0.0005, c1.ToString(Inv));
                List<LapRec> rp = new List<LapRec>(ra);
                rp.Add(new LapRec { N = 12, Time = 121.5, Why = "pit" }); rp.Add(new LapRec { N = 13, Time = 9.5, Why = "short" }); rp.Add(new LapRec { N = 0, Time = 140, Why = "lap0" });
                List<KeyValuePair<int, string>> rip = new List<KeyValuePair<int, string>>(ri); rip.Add(new KeyValuePair<int, string>(12, "")); rip.Add(new KeyValuePair<int, string>(13, ""));
                double cp = Analysis.IncidentCost(rip, rp);
                Ok("3c. W27-A an incident on a pit lap or a part lap adds nothing (the stop is not the incident)", Math.Abs(cp - 0.842) < 0.0005, cp.ToString(Inv));
                List<KeyValuePair<int, string>> only1 = new List<KeyValuePair<int, string>> { new KeyValuePair<int, string>(1, "T1") };
                Ok("3c. W27-A only a lap-1 incident: NaN (no lap to cost)", double.IsNaN(Analysis.IncidentCost(only1, ra)));

                // the field log of that race (vault\field\f20261204-203313-2.json, names taken out): no corners of its own (cornerSrc none)
                string fra = Path.Combine(root, @"tests\fixtures\review\field-roadamerica.json");
                RfData rd = File.Exists(fra) ? RfData.FromJson(File.ReadAllText(fra)) : null;
                Ok("3c. the Road America field log reads: 20 cars, his index 0, no corners", rd != null && rd.Cars.Count == 20 && rd.Me == 0 && rd.Corners.Count == 0, rd == null ? "no file" : rd.Cars.Count + " cars, " + rd.Corners.Count + " corners");
                Ok("3c. its best-lap rank: 20 OF 20, the fastest 82.751 (his 84.499 minus it is the +1.748 on BEST)", Analysis.BestRank(rd) == "{\"rank\":20,\"of\":20,\"fastest\":82.751}", Analysis.BestRank(rd));
                Ok("3c. W27-A LED FROM comes from the log: he first crossed the line in P1 at the end of lap 10 (RACES' LEAD · L10)", Debrief.FirstLeadLap(rd) == 10, Debrief.FirstLeadLap(rd).ToString(Inv));
                CornerSet raCs = new CornerSet(); raCs.Source = "auto";
                raCs.Turns.Add(new CornerTurn { N = 1, P0 = 0.1035, Pa = 0.1225, P1 = 0.1900, Source = "auto" });
                raCs.Turns.Add(new CornerTurn { N = 3, P0 = 0.2375, Pa = 0.2485, P1 = 0.2750, Source = "auto" });
                raCs.Turns.Add(new CornerTurn { N = 4, P0 = 0.2920, Pa = 0.3100, P1 = 0.3375, Source = "auto" });
                List<Dictionary<string, object>> rc = Analysis.IncidentCorners(rd, raCs);
                string rcs = ""; foreach (Dictionary<string, object> x in rc) rcs += (rcs.Length > 0 ? "," : "") + S(x["label"]) + "@" + D(x["p0"]).ToString("0.0000", Inv) + "-" + D(x["p1"]).ToString("0.0000", Inv);
                Ok("3c. W27-A no corners in the field log: the incidents use the review's own turns T1, T3, T4 (their lap fractions)", rcs == "T1@0.1035-0.1900,T3@0.2375-0.2750,T4@0.2920-0.3375", rcs);
                RfData lr2 = File.Exists(flr) ? RfData.FromJson(File.ReadAllText(flr)) : null;
                List<Dictionary<string, object>> lc = Analysis.IncidentCorners(lr2, raCs);
                Ok("3c. W27-A a field log with its corners (Lime Rock, Lovely) keeps them (Big Bend first), the review's turns unused", lr2 != null && lc.Count == lr2.Corners.Count && lc.Count > 0 && S(lc[0]["label"]) == "Big Bend", lc.Count > 0 ? S(lc[0]["label"]) : "none");
                Ok("3c. W27-A no field log and no turns: no corners (the incident's turn stays \"\")", Analysis.IncidentCorners(null, null).Count == 0 && Analysis.IncidentCorners(rd, new CornerSet()).Count == 0);
            }

            // ---------------------------------------------------------------- 2. few laps and no full lap
            Console.WriteLine("section 2. a 2-lap session, a session with no full lap");
            string j2 = Review.BuildNow(cut2);
            Dictionary<string, object> r2 = Obj(j2), s2 = G(r2, "session") as Dictionary<string, object>;
            Ok("2. the 2-lap cut: 2 clean laps", I(G(s2, "clean")) == 2, Short(j2));
            Ok("2. one card, no advice, no plan", A(G(r2, "cards")).Length == 1 && S(G(r2, "plan")) == "", Short(j2));
            Cards("2", r2, false);
            Ok("2. the note says it", S(G(r2, "note")) == "Only 2 clean laps: the costliest corner, no advice", S(G(r2, "note")));
            Ok("2. the note as a code too (few-clean, W2)", S(G(r2, "noteCode")) == "few-clean", S(G(r2, "noteCode")));
            string j0 = Review.BuildNow(cut0);
            Dictionary<string, object> r0 = Obj(j0);
            Ok("2. no full lap: note \"No full lap yet\" (code no-lap), laps and cards empty", S(G(r0, "note")) == "No full lap yet" && S(G(r0, "noteCode")) == "no-lap" &&A(G(r0, "laps")).Length == 0 && A(G(r0, "cards")).Length == 0, Short(j0));

            // ---------------------------------------------------------------- 5. the corner table, progress, the "ever" reference
            Console.WriteLine("section 5. the corner table, progress, ref ever");
            int code; string cj = Route("/api/review/corners", "id=" + Uri.EscapeDataString(Path.GetFileName(f12)), out code);
            Dictionary<string, object> ct = Obj(cj);
            object[] rows = A(G(G(ct, "lap"), "rows")), rrows = A(G(G(ct, "ref"), "rows"));
            bool fields = rows.Length > 0;
            foreach (object r in rows) foreach (string k in new string[] { "n", "label", "detected", "brakeM", "minSpeed", "pickupM", "time" }) if (!(r as Dictionary<string, object>).ContainsKey(k)) fields = false;
            Ok("5. the corner table: lap 9's rows with n, label, detected, brakeM, minSpeed, pickupM, time", code == 200 && I(G(G(ct, "lap"), "n")) == 9 && fields, Short(cj));
            Ok("5. and the reference's rows", rrows.Length == rows.Length);
            { StringBuilder rb = new StringBuilder(); foreach (object r in rows) rb.Append(S(G(r, "label"))).Append("=").Append(S(G(r, "brakeM"))).Append(" "); Console.WriteLine("info lap 9 brake points (m from the line): " + rb); }
            Dictionary<string, object> defs = G(ct, "defs") as Dictionary<string, object>;
            Ok("5. the four column labels (P3: labels, never sentences)", defs != null && defs.Count == 4 && S(G(defs, "brakeM")) == "BRAKE POINT" && S(G(defs, "time")) == "TIME");
            string cj8 = Route("/api/review/corners", "id=" + Uri.EscapeDataString(Path.GetFileName(f12)) + "&lap=8&ref=9", out code);
            Ok("5. lap 8 against lap 9 of the same session", code == 200 && I(G(G(Obj(cj8), "lap"), "n")) == 8 && I(G(G(Obj(cj8), "ref"), "n")) == 9, Short(cj8));
            string labels12 = ""; foreach (object c in cards) { int n = I(G(G(c, "corner"), "n")); foreach (object r in rows) if (I(G(r, "n")) == n && S(G(r, "label")) != S(G(G(c, "corner"), "label"))) labels12 = "card " + n + " label differs"; }
            Ok("5. a corner's n and label are the same on the cards and in the corner table", labels12.Length == 0, labels12);
            Func<string, double> brakeOf = delegate (string lab) { foreach (object r in rows) if (S(G(r, "label")) == lab) return D(G(r, "brakeM")); return double.NaN; };
            Ok("5. 12 Nov lap 9 brake points: T7 = 2044 m (its own press), T6 = 1861 m, T4 = 748 m (the press shared with T3 is kept)",
               Math.Abs(brakeOf("T7") - 2044) <= 1 && Math.Abs(brakeOf("T6") - 1861) <= 1 && Math.Abs(brakeOf("T4") - 748) <= 1, "T7 " + brakeOf("T7") + ", T6 " + brakeOf("T6") + ", T4 " + brakeOf("T4"));
            foreach (string rq in new string[] { "ever", "session" })
            {
                string cr = Route("/api/review/corners", "id=" + Uri.EscapeDataString(Path.GetFileName(f12)) + "&lap=8&ref=" + rq, out code);
                Ok("5. corners ref=" + rq + " = the review's own reference (lap 9)", code == 200 && I(G(G(Obj(cr), "ref"), "n")) == 9, code + " " + Short(cr));
            }
            Ok("5. session.carId and session.trackId are in the review", S(G(ses, "carId")).Length > 0 && S(G(ses, "trackId")) == "127", S(G(ses, "carId")) + " / " + S(G(ses, "trackId")));
            string pid = Review.Progress("", "", S(G(ses, "carId")), S(G(ses, "trackId")));
            Dictionary<string, object> prid = Obj(pid);
            bool idBest = false; foreach (object o in A(G(prid, "sessions"))) if (Math.Abs(D(G(o, "best")) - 93.832) < 0.0005) idBest = true;
            Ok("5. progress by carId and trackId (no names): the 12 Nov dot and the corner trend", idBest && A(G(prid, "corners")).Length > 0, Short(pid));
            string pwrong = Review.Progress(S(G(ses, "car")), S(G(ses, "track")), "99999", S(G(ses, "trackId")));
            Ok("5. progress with another car's id: no dots, whatever the names say", A(G(Obj(pwrong), "sessions")).Length == 0 && A(G(Obj(pwrong), "corners")).Length == 0, Short(pwrong));
            string junk = Path.Combine(work, "junk 2026-01-01 10-00-00.ibt"); File.WriteAllBytes(junk, new byte[300]);
            string jj = Review.BuildNow(junk);
            Ok("5. an unreadable file: state error, and nothing is written down (built again later)", S(G(Obj(jj), "state")) == "error" && !File.Exists(Review.CachePath(junk)), Short(jj));
            if (f13 != null)
            {
                int tc; byte[] tb = Analysis.ReviewTraces(cut2, 9, Path.GetFileName(f13) + ":8", out tc);
                string th = tc == 200 ? Encoding.UTF8.GetString(tb, 8, Math.Min(tb.Length - 8, 20000)) : Encoding.UTF8.GetString(tb);
                Ok("5. traces against his best from another session (the ever reference, 13 Nov lap 8)", tc == 200 && th.Contains("\"ref\":{\"file\":" + new JavaScriptSerializer().Serialize(Path.GetFileName(f13))), tc + " " + Short(th));
            }
            string pj = Review.Progress(S(G(ses, "car")), S(G(ses, "track")));
            Dictionary<string, object> pr = Obj(pj);
            object[] dots = A(G(pr, "sessions"));
            bool dotsOk = dots.Length >= 1; foreach (object o in dots) if (double.IsNaN(D(G(o, "best"))) || D(G(o, "avg5")) < D(G(o, "best")) - 1e-6) dotsOk = false;
            bool has12 = false; foreach (object o in dots) if (Math.Abs(D(G(o, "best")) - 93.832) < 0.0005) has12 = true;
            Ok("5. progress for " + S(G(ses, "car")) + " at " + S(G(ses, "track")) + ": a dot per session (best, avg5) from the lap caches, the 12 Nov best among them", dotsOk && has12 && (f13 == null || dots.Length >= 2), Short(pj));
            bool trend = A(G(pr, "corners")).Length > 0;
            foreach (object o in A(G(pr, "corners"))) if (A(G(o, "lost")).Length != A(G(o, "dates")).Length || A(G(o, "lost")).Length == 0) trend = false;
            Ok("5. progress: the corner trend from the reviews (lost and dates, one each per session)", trend, Short(pj));
            Ok("5. progress: an iRating list (each marked estimate)", G(pr, "irating") is object[]);
            if (f13 == null) Skip("5. ref.kind ever: needs the 13 Nov file");
            else
            {
                Dictionary<string, object> rf2 = G(s2, "ref") as Dictionary<string, object>;
                Ok("5. under 3 clean laps the reference is his best here from another session (kind ever) with a conditions line", S(G(rf2, "kind")) == "ever" && S(G(rf2, "conditions")).StartsWith("track ") && S(G(rf2, "file")) == Path.GetFileName(f13), Short(new JavaScriptSerializer().Serialize(rf2)));
                Console.WriteLine("info ever ref " + new JavaScriptSerializer().Serialize(rf2));
            }

            // ---------------------------------------------------------------- 4. working, then ready (the job, the cache, the session)
            Console.WriteLine("section 4. working first, ready after the job; the job waits for the session");
            Review.Dir = Path.Combine(work, "review-jobs");
            on = true;
            string id12 = "id=" + Uri.EscapeDataString(Path.GetFileName(f12));
            string w = Route("/api/review", id12, out code);
            Ok("4. not built yet: 202 working, \"Reading your laps...\"", code == 202 && S(G(Obj(w), "state")) == "working" && S(G(Obj(w), "say")) == Review.WorkingSay, code + " " + w);
            Thread.Sleep(1500);
            string st = Jobs.Status();
            w = Route("/api/review", id12, out code);
            Ok("4. a session is on: the job waits (still queued, still working, no cache)", st.Contains("\"name\":\"review " + Path.GetFileName(f12) + "\",\"whenFree\":true") && code == 202 && !File.Exists(Review.CachePath(f12)), st);
            string lists0 = StateBuilder.ListsJson();
            on = false;
            DateTime until = DateTime.UtcNow.AddSeconds(120);
            while (DateTime.UtcNow < until) { w = Route("/api/review", id12, out code); if (code == 200) break; Thread.Sleep(300); }
            Ok("4. the session is over: the job ran, the review is ready", code == 200 && S(G(Obj(w), "state")) == "ready", code + " " + Short(w));
            Ok("4. the cache file is there, written temp + move (no .tmp left)", File.Exists(Review.CachePath(f12)) && Directory.GetFiles(Review.Dir, "*.tmp").Length == 0);
            Ok("4. the review list was bumped", StateBuilder.ListsJson() != lists0 && StateBuilder.ListsJson().Contains("\"review\":"), lists0 + " -> " + StateBuilder.ListsJson());
            string tr = Route("/api/review/traces", id12 + "&lap=8", out code);
            Ok("4. traces: 202 working first", code == 202, code + " " + Short(tr));
            until = DateTime.UtcNow.AddSeconds(120);
            while (DateTime.UtcNow < until) { tr = Route("/api/review/traces", id12 + "&lap=8", out code); if (code != 202) break; Thread.Sleep(300); }
            Ok("4. traces: then the PWB1 of lap 8 against lap 9 with the corner set in its header", code == 200 && tr.StartsWith("BIN:PWB1") && tr.Contains("\"corners\":[{") && tr.Contains("\"ref\":{"), code + " " + Short(tr));
            foreach (string rq in new string[] { "ever", "session" })
            {
                string tq = id12 + "&lap=8&ref=" + rq; until = DateTime.UtcNow.AddSeconds(120);
                while (DateTime.UtcNow < until) { tr = Route("/api/review/traces", tq, out code); if (code != 202) break; Thread.Sleep(300); }
                Ok("4. traces ref=" + rq + ": lap 8 against the review's own reference (lap 9)", code == 200 && tr.StartsWith("BIN:PWB1") && tr.Contains("\"kind\":\"lap\"}") && tr.Contains(",\"lap\":9,"), code + " " + Short(tr));
            }
            // at=<ms>: RACES opens a race by its start time
            DateTime s12 = IbtFile.StartFromName(Path.GetFileName(f12));
            double at12 = (s12.AddMinutes(5) - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
            Ok("4. at=<12 Nov start + 5 min> picks the 12 Nov race file", string.Equals(Review.FileAt(at12), f12, StringComparison.OrdinalIgnoreCase), Review.FileAt(at12));
            string aw = Route("/api/review", "id=last&at=" + ((long)at12).ToString(Inv), out code);
            Ok("4. /api/review?id=last&at=... answers the 12 Nov review", code == 200 && S(G(G(Obj(aw), "session"), "id")) == Path.GetFileName(f12), code + " " + Short(aw));
            if (f13 != null)
            {
                DateTime s13 = IbtFile.StartFromName(Path.GetFileName(f13));
                double at13 = (s13.AddMinutes(15) - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
                Ok("4. at=<13 Nov 16-27 start + 15 min, inside its 21 min span> picks the 13 Nov 16-27-02 file", string.Equals(Review.FileAt(at13), f13, StringComparison.OrdinalIgnoreCase), Review.FileAt(at13));
            }
            Ok("4. at= a moment no file covers: no file (the route falls back to last)", Review.FileAt(1000.0) == null);
            // "last" with laps the store has not worked out: pending, a job, nothing read on the request (the job is left waiting: a session is on)
            on = true; Thread.Sleep(100);
            bool pending; string last = Review.Last(out pending);
            Console.WriteLine("info last " + (last ?? "null") + " pending " + pending);
            string lw = Route("/api/review", "id=last", out code);
            Ok("4. id=last: answers at once (202 working while the lap store works out the newest file, or 200 from the cache)", code == 202 || code == 200, code + " " + Short(lw));

            // ---------------------------------------------------------------- 6. the never-say list
            Console.WriteLine("section 6. Lint");
            string[] never = {
                "T5: You lost 12 % of your speed",
                "T5: That was a mistake under braking 14 m early",
                "T3: An error on the way in cost 0.3 s",
                "T2: Bad exit, 4 mph slower",
                "T7: You should brake 10 m later",
                "T1: You braked 14 m earlier than your best lap and then again later in the corner",
                "You braked 14 m earlier than your best lap",
                "T5: You braked earlier than your best lap",
                "T4: Your exit was 20 percent slower",
                "T6: A terrible entry, 5 mph down" };
            int caught = 0; foreach (string n in never) { string r = Review.Lint(n); if (r != null) caught++; else Console.WriteLine("info not caught: " + n); }
            Ok("6. Lint catches all 10 never-say sentences", caught == 10, caught + " of 10");
            Ok("6. Lint passes a good card line", Review.Lint("T5: You braked 14 m earlier than your best lap") == null);
            Ok("6. LintLine passes \"Brake at the 100 m board\" and the plan shape", Review.LintLine("Brake at the 100 m board") == null && Review.Lint("Next time: Turn 5, brake at the 100 m board, check the entry speed") == null);
            Console.WriteLine("DONE");
            return 0;
        }
    }
}
