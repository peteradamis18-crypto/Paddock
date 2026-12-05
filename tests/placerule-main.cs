// placerule-main.cs - the harness of tests\placerule-test.ps1 (W1-12): the start and finish place of the 2026-11-14 21:27 Road Atlanta
// race, from REVIEW's path and from the YouTube pack's path, from the race's real field log and the real session info of its .ibt.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class PlaceRuleMain
    {
        static int fails;
        static void Ok(string what, bool cond, string why)
        {
            if (cond) Console.WriteLine("ok " + what);
            else { fails++; Console.WriteLine("FAIL " + what + (string.IsNullOrEmpty(why) ? "" : " (" + why + ")")); }
        }

        static void Ok(string what, bool cond) { Ok(what, cond, ""); }

        // REVIEW's path: the story from the field log, the rule applied with the .ibt's session info (review.cs does exactly this)
        static Dictionary<string, object> Review(string logJson, string yaml, int sessNum)
        {
            string sj = Debrief.RaceStory(logJson);
            Dictionary<string, object> story = new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(sj) as Dictionary<string, object>;
            PlaceRule.Apply(story, yaml, sessNum);
            return story["result"] as Dictionary<string, object>;
        }

        // the pack's path: the sidecar's facts (Library.FactsOf), then Pack.Story from the field log
        static Facts Pack_(string fdir, long startMs, int sideStart, int sideFinish)
        {
            Pack.FieldDirOverride = fdir;
            RaceInfo r = new RaceInfo(); r.Id = "race-x"; r.IsRace = true; r.StartMs = startMs; r.Sec = 1196; r.Laps = 10; r.Car = "Toyota GR86"; r.Track = "Road Atlanta";
            r.File = Path.Combine(fdir, "none.mp4"); r.Start = sideStart; r.Finish = sideFinish;
            RecSess s = new RecSess(); s.Id = r.Id;
            Facts f = new Facts(); f.Car = r.Car; f.Track = r.Track; f.Start = sideStart; f.Finish = sideFinish;
            Pack.Story(r, s, new CutPlan(), f, new List<Moment>());
            return f;
        }

        static int Main(string[] a)
        {
            string logPath = a[0], yamlPath = a[1], tmp = a[2];
            Directory.CreateDirectory(tmp); Log.FilePath = Path.Combine(tmp, "pr.log");
            string fdir = Path.Combine(tmp, "field"); Directory.CreateDirectory(fdir);
            string logText = File.ReadAllText(logPath, Encoding.UTF8);
            File.WriteAllText(Path.Combine(fdir, "f20261114-212650-2.json"), logText, new UTF8Encoding(false));
            string yaml = File.ReadAllText(yamlPath, Encoding.GetEncoding(1252));
            RfData d = RfData.FromJson(logText);
            string full = d.ToJson(false, RfSummary.Build(d), true);
            long ms = d.StartMs + 57000;

            // the sources, one by one (the evidence for the report)
            int grid = RacePlace.Grid(yaml, RacePlace.DriverIdx(yaml));
            Ok("1. the session info's grid for car 6 (qualifying P6) is 6", grid == 6, grid.ToString());
            RfCar me = d.Car(d.Me); int firstPos = 0, n0 = int.MaxValue; foreach (RfLap l in me.Laps) if (l.N < n0) { n0 = l.N; firstPos = l.Pos; }
            Ok("1. the field log's first crossing also says 6", firstPos == 6, firstPos.ToString());

            // the real race: both paths, with the sidecar's real numbers (start 6, finish 4) and without any sidecar numbers
            Dictionary<string, object> rv = Review(full, yaml, 2);
            Facts withSide = Pack_(fdir, ms, 6, 4), noSide = Pack_(fdir, ms, 0, 0);
            Ok("2. REVIEW says P4 from P6", Convert.ToInt32(rv["finishPosition"]) == 4 && Convert.ToInt32(rv["startPosition"]) == 6, rv["startPosition"] + " -> " + rv["finishPosition"]);
            Ok("2. the pack (sidecar numbers) says P6 -> P4", withSide.Start == 6 && withSide.Finish == 4, withSide.Start + " -> " + withSide.Finish);
            Ok("2. the pack (no sidecar numbers, the field log only) says P6 -> P4", noSide.Start == 6 && noSide.Finish == 4, noSide.Start + " -> " + noSide.Finish);
            Ok("2. REVIEW and the pack agree on start and finish", Convert.ToInt32(rv["startPosition"]) == withSide.Start && Convert.ToInt32(rv["finishPosition"]) == withSide.Finish);
            Ok("2. the pack's story title says P6 to P4", Cuts.StoryTitle(withSide).Contains("P6 to P4"), Cuts.StoryTitle(withSide));

            // the rule where the sources differ: a grid of 7 in the session info and 7 in the sidecar beat the log's 6, in BOTH paths
            string qi = "QualifyResultsInfo:";
            int qa = yaml.IndexOf(qi);
            string swapped = yaml.Substring(0, qa) + SwapGrid(yaml.Substring(qa)); // cars 6 and 17 trade places 6 <-> 7
            Ok("3. (a made-up grid: P7 in qualifying) the session info gives 7", RacePlace.Grid(swapped, 6) == 7, RacePlace.Grid(swapped, 6).ToString());
            Dictionary<string, object> rv7 = Review(full, swapped, 2);
            Facts p7 = Pack_(fdir, ms, RacePlace.Grid(swapped, 6), 4);
            Ok("3. REVIEW takes the grid (7), not the first crossing (6)", Convert.ToInt32(rv7["startPosition"]) == 7, rv7["startPosition"].ToString());
            Ok("3. the pack (sidecar start 7) says 7 too", p7.Start == 7, p7.Start.ToString());
            Ok("3. gain follows: REVIEW +3", Convert.ToInt32(rv7["positionsGained"]) == 3, rv7["positionsGained"].ToString());
            Dictionary<string, object> rvNo = Review(full, "", 2);
            Ok("3. no session info: REVIEW falls back to the first crossing (6) and the log order (4)", Convert.ToInt32(rvNo["startPosition"]) == 6 && Convert.ToInt32(rvNo["finishPosition"]) == 4);
            Ok("3. PlaceRule.Start/Finish: known wins, else the fallback, else 0", PlaceRule.Start(7, 6) == 7 && PlaceRule.Start(0, 6) == 6 && PlaceRule.Start(0, 0) == 0 && PlaceRule.Finish(5, 4) == 5 && PlaceRule.Finish(0, 4) == 4);

            // W46-A: a late joiner. His qualifying row belongs to a car that is not there; the field log kept his parade place (P20 here)
            int qb = yaml.IndexOf("QualifyResultsInfo:"), qe = yaml.IndexOf("CameraInfo:");
            string late = yaml.Substring(0, qb) + System.Text.RegularExpressions.Regex.Replace(yaml.Substring(qb, qe - qb), "(?m)^(\\s+CarIdx: )6(\\r?)$", "${1}63$2") + yaml.Substring(qe);
            Ok("4. (a late joiner) the session info has no grid for car 6", RacePlace.Grid(late, 6) == 0, RacePlace.Grid(late, 6).ToString());
            RfData dp = RfData.FromJson(logText); dp.ParadePos = 20; dp.ParadeCPos = 20;
            string withParade = dp.ToJson(false, RfSummary.Build(dp), true);
            RfData back = RfData.FromJson(withParade);
            Ok("4. the field log keeps the parade place (pp / pcp) through its JSON", back.ParadePos == 20 && back.ParadeCPos == 20 && withParade.Contains("\"pp\":20,\"pcp\":20"), back.ParadePos + "/" + back.ParadeCPos);
            Ok("4. an older log (no pp) reads 0", d.ParadePos == 0 && d.ParadeCPos == 0);
            Dictionary<string, object> rvLate = Review(withParade, late, 2);
            Ok("4. REVIEW: no qualifying row -> FROM P20 (the parade), not the first crossing (6)", Convert.ToInt32(rvLate["startPosition"]) == 20 && Convert.ToInt32(rvLate["positionsGained"]) == 16, rvLate["startPosition"] + " gained " + rvLate["positionsGained"]);
            Dictionary<string, object> rvQual = Review(withParade, yaml, 2);
            Ok("4. REVIEW: a qualifying row still wins over the parade (P6)", Convert.ToInt32(rvQual["startPosition"]) == 6, rvQual["startPosition"].ToString());
            Dictionary<string, object> rvNoYaml = Review(withParade, "", 2);
            Ok("4. no session info at all: the parade place (20) before the first crossing (6)", Convert.ToInt32(rvNoYaml["startPosition"]) == 20, rvNoYaml["startPosition"].ToString());
            // W50: the parade place is the start only when he has no qualifying row (GridRow, set at the green); a mixed field gains class place against class place
            RfData dg = RfData.FromJson(logText); dg.ParadePos = 20; dg.ParadeCPos = 20; dg.GridRow = true;
            string gJson = dg.ToJson(false, RfSummary.Build(dg), true);
            Ok("6. the log keeps GridRow through its JSON (gr), an older log reads false", RfData.FromJson(gJson).GridRow && gJson.Contains("\"gr\":1") && !d.GridRow && !back.GridRow);
            Dictionary<string, object> rvGr = StoryResult(RfData.FromJson(gJson));
            Ok("6. a qualifying row for him: the parade place (20) is not his start, the first crossing is (" + rvNoYaml["startPosition"] + " is the parade; here 6)", Convert.ToInt32(rvGr["startPosition"]) == 6, rvGr["startPosition"].ToString());
            RfData dm = RfData.FromJson(logText); dm.ParadePos = 20; dm.ParadeCPos = 12;
            foreach (RfCar c in dm.Cars) if (!c.Me) { c.Cls = c.Cls + "X"; break; }
            Dictionary<string, object> rvMix = StoryResult(RfData.FromJson(dm.ToJson(false, RfSummary.Build(dm), true)));
            Ok("6. a mixed field: START is the class parade place (12) and the gain is class against class (12 - class place)", Convert.ToInt32(rvMix["startPosition"]) == 12 && Convert.ToInt32(rvMix["positionsGained"]) == 12 - Convert.ToInt32(rvMix["classPosition"]), rvMix["startPosition"] + " gained " + rvMix["positionsGained"] + " class " + rvMix["classPosition"]);

            // W53: a mixed field, overall P18 on lap 1 but class P5: the gain is class against class
            RfData dq = RfData.FromJson(logText); dq.GridRow = true; dq.ParadePos = 0; dq.ParadeCPos = 0;
            foreach (RfCar c in dq.Cars) if (!c.Me) { c.Cls = c.Cls + "X"; break; }
            RfLap fl = null; foreach (RfLap l in dq.Car(dq.Me).Laps) if (fl == null || l.N < fl.N) fl = l;
            fl.Pos = 18; fl.CPos = 5;
            Dictionary<string, object> rvQ = StoryResult(RfData.FromJson(dq.ToJson(false, RfSummary.Build(dq), true)));
            Ok("7. mixed field, qualifying row: START is the lap-1 class place (5), not the overall 18; the gain is class against class", Convert.ToInt32(rvQ["startPosition"]) == 5 && Convert.ToInt32(rvQ["positionsGained"]) == 5 - Convert.ToInt32(rvQ["classPosition"]), rvQ["startPosition"] + " gained " + rvQ["positionsGained"] + " class " + rvQ["classPosition"]);

            // W54: a mixed field whose start is only an overall place (parade with no class place): no gain is written, not a class-against-overall number
            RfData dz = RfData.FromJson(logText); dz.ParadePos = 20; dz.ParadeCPos = 0; dz.GridRow = false;
            foreach (RfCar c in dz.Cars) if (!c.Me) { c.Cls = c.Cls + "X"; break; }
            Dictionary<string, object> rvZ = StoryResult(RfData.FromJson(dz.ToJson(false, RfSummary.Build(dz), true)));
            Ok("8. mixed field, only an overall start place: positionsGained is 0, not a mixed-up number", Convert.ToInt32(rvZ["positionsGained"]) == 0, rvZ["startPosition"] + " gained " + rvZ["positionsGained"]);

            // W46-B/C: what the story's result says about the race itself (the 21:27 race was a real official GR86 race: Official 1, no AI)
            RfData dk = RfData.FromJson(logText); dk.IncLimit = 17;
            Dictionary<string, object> rk = StoryResult(dk);
            List<double> irs = new List<double>(); foreach (RfCar c in dk.Cars) if (c.IR > 0) irs.Add(c.IR);
            int wantSof = (int)Math.Round(Race.Sof(irs));
            Ok("5. the story result of the official race: official true, ai false, incLimit 17, sof " + wantSof + " (iRacing's formula over " + irs.Count + " rated drivers)",
                rk["official"] is bool && (bool)rk["official"] && !(bool)rk["ai"] && Convert.ToInt32(rk["incLimit"]) == 17 && Convert.ToInt32(rk["sof"]) == wantSof && wantSof > 500, rk["official"] + " " + rk["ai"] + " " + rk["incLimit"] + " " + rk["sof"]);
            Ok("5. an older log (no limit kept) says incLimit 0", Convert.ToInt32(StoryResult(RfData.FromJson(logText))["incLimit"]) == 0);
            RfData da = RfData.FromJson(logText); int marked = 0; List<double> real = new List<double>();
            foreach (RfCar c in da.Cars) { if (!c.Me && marked < 3) { c.Ai = true; marked++; } else if (c.IR > 0) real.Add(c.IR); }
            string daJson = da.ToJson(false, RfSummary.Build(da), true);
            Ok("5. the log keeps a car's AI flag through its JSON (ai:1 on 3 cars)", RfData.FromJson(daJson).Cars.FindAll(c => c.Ai).Count == 3);
            Dictionary<string, object> ra = StoryResult(RfData.FromJson(daJson));
            Ok("5. AI cars in the field: ai true, and the SOF leaves them out (" + ra["sof"] + ")", (bool)ra["ai"] && Convert.ToInt32(ra["sof"]) == (int)Math.Round(Race.Sof(real)), ra["sof"].ToString());
            Ok("5. Debrief.Sof: one rated driver or none is 0", Debrief.Sof(new RfData()) == 0);

            // W46-C: the series label (the deck's short name, no brand, caps) and the schedule's car + track + week match
            Ok("5. SeriesLabel: Toyota GR86 Cup by SIMAGIC - 2026 Season 1 = GR86 CUP; Global Mazda MX-5 Fanatec Cup = MX-5 FANATEC CUP; Porsche Carrera Cup by Fanatec - Fixed = CARRERA CUP",
                Official.SeriesLabel("Toyota GR86 Cup by SIMAGIC - 2026 Season 1") == "GR86 CUP" && Official.SeriesLabel("Global Mazda MX-5 Fanatec Cup") == "MX-5 FANATEC CUP" && Official.SeriesLabel("Porsche Carrera Cup by Fanatec - Fixed") == "CARRERA CUP",
                Official.SeriesLabel("Toyota GR86 Cup by SIMAGIC - 2026 Season 1") + " / " + Official.SeriesLabel("Global Mazda MX-5 Fanatec Cup") + " / " + Official.SeriesLabel("Porsche Carrera Cup by Fanatec - Fixed"));
            DateTime wk = new DateTime(2026, 12, 1, 0, 0, 0, DateTimeKind.Utc), race = new DateTime(2026, 12, 6, 17, 15, 0, DateTimeKind.Utc);
            Official.SeriesOverride = new List<OfSeries> { Series("Toyota GR86 Cup by SIMAGIC", "gr86", "Toyota GR86", wk, "Road America", "Full Course"), Series("Mazda MX-5 Cup", "mx5", "Global Mazda MX-5 Cup", wk, "Road America", "Full Course") };
            Ok("5. SeriesLabelFor: the GR86 at Road America in that week = GR86 CUP", Official.SeriesLabelFor("Toyota GR86", "Road America", race) == "GR86 CUP", Official.SeriesLabelFor("Toyota GR86", "Road America", race));
            Ok("5. SeriesLabelFor: another track, another week or another car = \"\"", Official.SeriesLabelFor("Toyota GR86", "Road Atlanta", race) == "" && Official.SeriesLabelFor("Toyota GR86", "Road America", race.AddDays(7)) == "" && Official.SeriesLabelFor("Porsche 911 GT3 Cup (992)", "Road America", race) == "");
            Official.SeriesOverride.Add(Series("Toyota GR86 Fixed", "gr86f", "Toyota GR86", wk, "Road America", "Full Course"));
            Ok("5. SeriesLabelFor: two series match = \"\" (never a guess)", Official.SeriesLabelFor("Toyota GR86", "Road America", race) == "");
            Official.SeriesOverride = null;

            // W46-B: two real drivers named Smith get initials; one Smith, AI fields and the pace car keep the surname
            SdkDriver[] ds = { Drv(0, "John Smith", false), Drv(1, "Anna Smith2", false), Drv(2, "Peter Adamis", false), Drv(3, "Kim Jones", false), Drv(4, "Pace Car", false) };
            ds[4].IsPaceCar = true; SdkSession.TellApart(ds);
            Ok("5. two real SMITHs: J. Smith and A. Smith; Adamis and Jones keep the surname", ds[0].ShortName == "J. Smith" && ds[1].ShortName == "A. Smith" && ds[2].ShortName == "Adamis" && ds[3].ShortName == "Jones", ds[0].ShortName + " / " + ds[1].ShortName + " / " + ds[2].ShortName);
            SdkDriver[] one = { Drv(0, "John Smith", false), Drv(1, "Kim Jones", false) }; SdkSession.TellApart(one);
            Ok("5. one SMITH: Smith, no initial", one[0].ShortName == "Smith", one[0].ShortName);
            SdkDriver[] ai = { Drv(0, "John Smith", true), Drv(1, "Anna Smith", true), Drv(2, "Peter Adamis", false) }; SdkSession.TellApart(ai);
            Ok("5. AI drivers sharing a surname are left as they are", ai[0].ShortName == "Smith" && ai[1].ShortName == "Smith", ai[0].ShortName);

            // W46-C: RACES and HOME read the kind from REVIEW's cache (Library.KindJson, joined by start time within two minutes)
            string rdir = Path.Combine(tmp, "review"); Directory.CreateDirectory(rdir); IRDash.Review.Dir = rdir;
            File.WriteAllText(Path.Combine(rdir, "a.json"), "{\"state\":\"ready\",\"session\":{\"id\":\"a.ibt\",\"date\":1796600000000,\"result\":{\"finish\":12,\"start\":20,\"field\":20,\"inc\":4,\"irating\":18,\"ir\":1450,\"incLimit\":17,\"official\":true,\"ai\":false,\"sof\":1450,\"series\":\"GR86 CUP\"}}}", new UTF8Encoding(false));
            File.WriteAllText(Path.Combine(rdir, "b.json"), "{\"state\":\"ready\",\"session\":{\"id\":\"b.ibt\",\"date\":1796500000000,\"result\":{\"finish\":3,\"start\":9,\"field\":19,\"inc\":2,\"irating\":null,\"ir\":null,\"incLimit\":null,\"official\":false,\"ai\":true,\"sof\":null,\"series\":\"\"}}}", new UTF8Encoding(false));
            string k1 = Library.KindJson(1796600000000 + 60000), k2 = Library.KindJson(1796500000000), k3 = Library.KindJson(1796700000000);
            Ok("5. Library.KindJson: the official race " + k1, k1 == ",\"official\":true,\"ai\":false,\"sof\":1450,\"series\":\"GR86 CUP\"", k1);
            Ok("5. Library.KindJson: an AI race " + k2 + "; no review within two minutes: nothing", k2 == ",\"official\":false,\"ai\":true,\"sof\":0,\"series\":\"\"" && k3 == "", k2 + " | " + k3);

            Console.WriteLine("DONE");
            return fails == 0 ? 0 : 1;
        }

        static Dictionary<string, object> StoryResult(RfData d)
        {
            string sj = Debrief.RaceStory(d.ToJson(false, RfSummary.Build(d), true));
            return (new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(sj) as Dictionary<string, object>)["result"] as Dictionary<string, object>;
        }
        static OfSeries Series(string name, string key, string car, DateTime week, string track, string layout)
        {
            OfSeries s = new OfSeries(); s.Name = name; s.Short = OfficialCore.ShortName(name); s.Key = key; s.Cars.Add(car);
            OfWeek w = new OfWeek(); w.N = 1; w.Start = week; w.Track = track; w.Layout = layout; s.Weeks.Add(w);
            return s;
        }
        static SdkDriver Drv(int idx, string user, bool ai)
        {
            SdkDriver d = new SdkDriver(); d.Idx = idx; d.UserName = user; d.ShortName = SdkSession.Surname(user); d.IsAi = ai;
            return d;
        }

        // the block's Position rows of car 6 and car 17 swap their Position/ClassPosition (5 <-> 6)
        static string SwapGrid(string block)
        {
            string a = "- Position: 5\n   ClassPosition: 5\n   CarIdx: 6\n", b = "- Position: 6\n   ClassPosition: 6\n   CarIdx: 17\n";
            string a2 = "- Position: 6\n   ClassPosition: 6\n   CarIdx: 6\n", b2 = "- Position: 5\n   ClassPosition: 5\n   CarIdx: 17\n";
            block = block.Replace("\r\n", "\n");
            return block.Replace(a, "@@A").Replace(b, "@@B").Replace("@@A", a2).Replace("@@B", b2);
        }
    }
}
