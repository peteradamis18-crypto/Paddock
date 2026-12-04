// Entry point for tests\review-last-test.ps1 only (card P3, findings-pass-3 item 1): compiled with dash\src\*.cs (the build.ps1 list,
// csc /main:IRDash.ReviewLastMain) into a throw-away exe in %TEMP%. It asks Review.Last (REVIEW's id=last, the deck's REVIEW screen)
// and PerfJson.LastRow / Perf.LastSession (RIG's LAST RACE) which drive they open on, with the shapes of Peter's real files of
// 3 Dec 2026 (tests\fixtures\review\last: the lap-store caches of the 20:54 Virginia one-lap restart and the 20:13 Lime Rock race).
// The .ibt files are stand-ins of 100 bytes (Last reads only the lap store); everything is written under <work dir>.
//   review-last.exe <fixture dir> <work dir>
// Prints "ok ..." / "FAIL ..." lines and DONE.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

namespace IRDash
{
    static class ReviewLastMain
    {
        static void Ok(string what, bool cond, string why) { Console.WriteLine((cond ? "ok " : "FAIL ") + what + (cond || string.IsNullOrEmpty(why) ? "" : " (" + why + ")")); }

        const string Vir54 = "mx5 mx52016_virginia 2022 north 2026-12-03 20-54-41", Vir53 = "mx5 mx52016_virginia 2022 north 2026-12-03 20-53-30",
                     Vir51 = "mx5 mx52016_virginia 2022 north 2026-12-03 20-51-00", Lime = "toyotagr86_limerock 2019 gp 2026-12-03 20-13-55",
                     Lime22 = "toyotagr86_limerock 2019 gp 2026-12-03 22-14-10", LimeP = "toyotagr86_limerock 2019 gp 2026-12-03 20-05-42";
        static string fx, work; static int n;

        // one telemetry folder and one lap store per case: the fixture caches (size set to the stand-in's 100 bytes) plus made-up ones
        static void Case(string[] names, Dictionary<string, string> extra, string[] noCache)
        {
            n++;
            string tele = Path.Combine(work, "tele" + n), laps = Path.Combine(work, "laps" + n);
            Directory.CreateDirectory(tele); Directory.CreateDirectory(laps);
            TrackMaps.TelemetryDir = tele; LapStore.Dir = laps;
            List<string> all = new List<string>(names); if (extra != null) all.AddRange(extra.Keys); if (noCache != null) all.AddRange(noCache);
            foreach (string b in all)
            {
                File.WriteAllBytes(Path.Combine(tele, b + ".ibt"), new byte[100 + n]);       // a new size per case: the lap store's memory never mixes cases
                string json = null;
                if (extra != null && extra.ContainsKey(b)) json = extra[b];
                else if (Array.IndexOf(names, b) >= 0) json = File.ReadAllText(Path.Combine(fx, b + ".json"), Encoding.UTF8);
                if (json == null) continue;
                json = Regex.Replace(json, "\"size\":\\d+", "\"size\":" + (100 + n));
                File.WriteAllText(Path.Combine(laps, b + ".json"), json, new UTF8Encoding(false));
            }
        }
        static string Last(out bool pending) { string f = Review.Last(out pending); return f == null ? "null" : Path.GetFileNameWithoutExtension(f); }

        static string TwoLaps(string name, long startMs)
        {
            return "{\"rules\":" + LapRules.Version + ",\"file\":\"" + name + ".ibt\",\"size\":1,\"startMs\":" + startMs + ",\"car\":\"Mazda MX-5 Cup\",\"track\":\"Virginia International Raceway\",\"config\":\"North\",\"trackId\":\"467\",\"lapCount\":2,\"counted\":1,\"best\":{\"n\":2,\"time\":97.912}," +
                "\"laps\":[{\"n\":1,\"time\":104.2,\"counted\":false,\"why\":\"lap0\",\"pit\":false,\"off\":false,\"offRecords\":0,\"session\":0,\"incident\":false,\"start\":20,\"startRecord\":100,\"endRecord\":6000}," +
                "{\"n\":2,\"time\":97.912,\"counted\":true,\"why\":\"\",\"pit\":false,\"off\":false,\"offRecords\":0,\"session\":0,\"incident\":false,\"start\":124,\"startRecord\":6000,\"endRecord\":11900}]}";
        }

        public static int Main(string[] a)
        {
            fx = a[0]; work = a[1];
            Environment.SetEnvironmentVariable("PADDOCK_TEST", "1");
            bool p; string got;
            string[] tonight = { Vir54, Vir53, Vir51, Lime, Lime22, LimeP };

            // 1. tonight's folder: the 22:14 Lime Rock file (no lap), the 20:54 restart (one lap, no time), the 20:53 (no lap), the 20:51
            //    restart, the 20:13 race (16 laps) and the 20:05 practice: id=last is the race
            Case(tonight, null, null);
            got = Last(out p);
            Ok("1. 3 Dec: id=last is the 20:13 Lime Rock race, not the 20:54 Virginia restart", got == Lime && !p, got);
            FileLaps v54 = LapStore.Peek(Path.Combine(TrackMaps.TelemetryDir, Vir54 + ".ibt")), lime = LapStore.Peek(Path.Combine(TrackMaps.TelemetryDir, Lime + ".ibt"));
            Ok("1. Abandoned: the 20:54 file (one lap, iRacing gave it no time) is a restart; the Lime Rock race is not", v54 != null && Review.Abandoned(v54) && lime != null && !Review.Abandoned(lime),
               (v54 == null ? "no 20:54 laps" : v54.Laps.Count + " laps") + " / " + (lime == null ? "no race laps" : lime.Laps.Count + " laps"));

            // 2. a 2-lap try at 21:30 after the race: the race (3 laps or more, the same evening) still wins
            Dictionary<string, string> x = new Dictionary<string, string>();
            string try2130 = "mx5 mx52016_virginia 2022 north 2026-12-03 21-30-00";
            x[try2130] = TwoLaps(try2130, 1796351400000);
            Case(tonight, x, null);
            got = Last(out p);
            Ok("2. a 2-lap try at 21:30 after the race: id=last is still the race", got == Lime && !p, got);

            // 3. the 2-lap try is all there is from the last 24 h (the race was two days before it): the try
            x.Clear(); string try0512 = "mx5 mx52016_virginia 2022 north 2026-12-05 21-30-00";
            x[try0512] = TwoLaps(try0512, 1796524200000);
            Case(tonight, x, null);
            got = Last(out p);
            Ok("3. a 2-lap try two days after the race: id=last is the try (the race is older than 24 h)", got == try0512 && !p, got);

            // 4. only restarts: the newest file with a lap (as before; REVIEW never says nothing when there is a lap)
            Case(new string[] { Vir54, Vir53, Vir51 }, null, null);
            got = Last(out p);
            Ok("4. only restarts in the folder: the newest file with a lap (the 20:54 one)", got == Vir54 && !p, got);

            // 5. a newer file the lap store has not worked out: pending (the job works it out), nothing read on the request
            Case(tonight, null, new string[] { "mx5 mx52016_virginia 2022 north 2026-12-03 23-00-00" });
            got = Last(out p);
            Ok("5. a newer file without its laps: pending, no answer yet", got == "null" && p, got + " pending " + p);

            // 6. no telemetry at all: no file, not pending
            Case(new string[0], null, null);
            got = Last(out p);
            Ok("6. an empty folder: no file, not pending", got == "null" && !p, got);

            // 7. RIG's LAST RACE (perf): a report under 3 minutes is passed over (the 60 s restart); the race's report is the last one
            PerfRow race = new PerfRow(); race.File = Lime + ".ibt"; race.Size = 72898463; race.Start = 1796346835; race.Dur = 1268; race.Secs = 1180; race.Avg = 104; race.Track = "Lime Rock Park";
            PerfRow restart = new PerfRow(); restart.File = Vir54 + ".ibt"; restart.Size = 13856686; restart.Start = 1796349281; restart.Dur = 61; restart.Secs = 60; restart.Avg = 118; restart.Track = "Virginia International Raceway";
            PerfRow mid = new PerfRow(); mid.File = Vir51 + ".ibt"; mid.Size = 5000; mid.Start = 1796349060; mid.Dur = 179; mid.Secs = 150; mid.Avg = 117;
            List<PerfRow> rows = new List<PerfRow> { race, mid, restart };
            PerfRow lr = PerfJson.LastRow(rows);
            Ok("7. perf last: the 60 s restart and a 179 s try are passed over; LAST RACE is Lime Rock", lr == race, lr == null ? "null" : lr.File);
            PerfFile fr = new PerfFile(); fr.Name = race.File; fr.Size = race.Size; fr.Start = race.Start;
            PerfFile fm = new PerfFile(); fm.Name = mid.File; fm.Size = mid.Size; fm.Start = mid.Start;
            PerfFile fs = new PerfFile(); fs.Name = restart.File; fs.Size = restart.Size; fs.Start = restart.Start;
            string pend; PerfRow ls = Perf.LastSession(rows, new List<PerfFile> { fr, fm, fs }, false, out pend);
            Ok("7. Rig Doctor's last session: the same race (not the restart)", ls == race && pend == null, (ls == null ? "null" : ls.File) + " " + pend);
            PerfRow nodur = new PerfRow(); nodur.File = "old.ibt"; nodur.Secs = 600; nodur.Avg = 100; nodur.Dur = 0;
            Ok("7. a report without a length counts by its driven seconds (600 s: kept; the old rows)", PerfJson.Counts(nodur) && !PerfJson.Counts(restart) && PerfJson.Counts(race), "");

            // 8. P4 (findings-pass-4 item 2): the real 20:54 report ran 213 s (over the 180 s floor). RIG's LAST RACE follows REVIEW's
            //    last (the 20:13 Lime Rock race), and Counts drops a Race row with one lap or none.
            Case(tonight, null, null);
            PerfRow r54 = new PerfRow(); r54.File = Vir54 + ".ibt"; r54.Size = 13856686; r54.Start = 1796349281; r54.Dur = 213; r54.Secs = 200; r54.Avg = 118; r54.Type = "Race"; r54.Track = "Virginia International Raceway";
            race.Type = "Race";
            List<PerfRow> rows8 = new List<PerfRow> { race, r54 };
            lr = PerfJson.LastRow(rows8);
            Ok("8. 20:54 (213 s) and 20:13 rows: LAST RACE is the 20:13 Lime Rock race (REVIEW's last)", lr == race, lr == null ? "null" : lr.File);
            Ok("8. Counts: a Race row with one lap is passed over even at 213 s; the 16-lap race counts", !PerfJson.Counts(r54) && PerfJson.Counts(race), "");
            PerfRow prac = new PerfRow(); prac.File = Vir54 + ".ibt"; prac.Dur = 213; prac.Secs = 200; prac.Avg = 118; prac.Type = "Lone Practice";
            Ok("8. a practice of one lap still counts by its length (only a Race needs two laps)", PerfJson.Counts(prac), "");
            PerfRow r2 = new PerfRow(); r2.File = "nolaps 2026-12-04 01-00-00.ibt"; r2.Dur = 900; r2.Secs = 880; r2.Avg = 110; r2.Type = "Race";
            Ok("8. a Race row the lap store has not worked out counts by its length (unknown is not a restart)", PerfJson.Counts(r2), "");

            // 9. S2 (findings-pass-5 item 1): the Doctor (Perf.LastSession) names REVIEW's last (Review.Last), not the newest file that counts.
            //    A 213 s practice after the race counts by its length, so the old newest-first walk named it; REVIEW opens the 20:13 race.
            Case(tonight, null, null);
            PerfRow p9 = new PerfRow(); p9.File = Vir54 + ".ibt"; p9.Size = 13856686; p9.Start = 1796349281; p9.Dur = 213; p9.Secs = 200; p9.Avg = 118; p9.Type = "Lone Practice";
            PerfFile f9 = new PerfFile(); f9.Name = p9.File; f9.Size = p9.Size; f9.Start = p9.Start;
            string pend9; PerfRow ls9 = Perf.LastSession(new List<PerfRow> { race, p9 }, new List<PerfFile> { fr, f9 }, false, out pend9);
            Ok("9. the Doctor's last session is REVIEW's (the 20:13 Lime Rock race), not the newer 213 s practice", ls9 == race && pend9 == null, (ls9 == null ? "null" : ls9.File) + " " + pend9);
            string pend9b; PerfRow ls9b = Perf.LastSession(new List<PerfRow> { race, p9 }, new List<PerfFile> { fr, f9 }, false, null, out pend9b);
            Ok("9. (without REVIEW's pick the newest that counts would have been named: the practice)", ls9b == p9, ls9b == null ? "null" : ls9b.File);
            Ok("9. GET /analysis/session?id=last opens REVIEW's last too (Analysis.LastForReview)", Path.GetFileNameWithoutExtension(Analysis.LastForReview(null) ?? "") == Lime, Analysis.LastForReview(null) ?? "null");
            lr = PerfJson.LastRow(new List<PerfRow> { nodur, r54 });
            Ok("8. REVIEW's last (the race) has no frame-rate report: the newest row that counts (not the restart)", lr == nodur, lr == null ? "null" : lr.File);

            // 10. W11-D (findings-pass-9 item 8): RIG's LAST 5 RACES: the five newest races that count, up to and with LAST RACE (the
            //     20:13 race); the 20:54 restart (one lap), a newer race, a 150 s race and a practice are left out; the sixth goes
            Case(tonight, null, null);
            race.Worst = 78.7; race.Avg = 114;
            List<PerfRow> rows10 = new List<PerfRow> { race, r54 };
            double[][] older = { new[] { 110, 76.0 }, new[] { 106, 74.0 }, new[] { 104, 75.0 }, new[] { 106, 76.5 }, new[] { 90, 50.0 } };
            for (int k = 0; k < older.Length; k++)
            {
                PerfRow o = new PerfRow(); o.File = "old race " + k + ".ibt"; o.Start = race.Start - 86400 * (k + 1); o.Dur = 1200; o.Secs = 1150; o.Type = "Race"; o.Avg = older[k][0]; o.Worst = older[k][1];
                rows10.Insert(0, o);
            }
            PerfRow newer = new PerfRow(); newer.File = "newer race.ibt"; newer.Start = race.Start + 7200; newer.Dur = 1200; newer.Secs = 1150; newer.Type = "Race"; newer.Avg = 60; newer.Worst = 20;
            PerfRow shortR = new PerfRow(); shortR.File = "short race.ibt"; shortR.Start = race.Start - 3600; shortR.Dur = 150; shortR.Secs = 140; shortR.Type = "Race"; shortR.Avg = 60; shortR.Worst = 20;
            PerfRow pr10 = new PerfRow(); pr10.File = "practice.ibt"; pr10.Start = race.Start - 1800; pr10.Dur = 900; pr10.Secs = 880; pr10.Type = "Practice"; pr10.Avg = 60; pr10.Worst = 20;
            rows10.Add(newer); rows10.Add(shortR); rows10.Add(pr10);
            PerfJson.RecentFps rf = PerfJson.Recent(rows10, race, PerfJson.RecentN);
            Ok("10. LAST 5 RACES: five races, avg 108.0 (114 110 106 104 106), low 76.0 (78.7 76 74 75 76.5)", rf != null && rf.N == 5 && Math.Abs(rf.Avg - 108.0) < 0.001 && Math.Abs(rf.Low - 76.04) < 0.001,
               rf == null ? "null" : rf.N + " " + rf.Avg + " " + rf.Low);
            Ok("10. the answer's part: {\"n\":5,\"avg\":108.0,\"low\":76.0}", PerfJson.RecentJson(rf) == "{\"n\":5,\"avg\":108.0,\"low\":76.0}", PerfJson.RecentJson(rf));
            PerfJson.RecentFps rf2 = PerfJson.Recent(new List<PerfRow> { rows10[0], race, newer }, race, PerfJson.RecentN);
            Ok("10. two races held: n 2 (RIG says LAST 2 RACES), the newer race left out", rf2 != null && rf2.N == 2 && Math.Abs(rf2.Avg - (114 + 90) / 2.0) < 0.001, rf2 == null ? "null" : rf2.N + " " + rf2.Avg);
            Ok("10. no race that counts (a practice, a 150 s race, the restart): null, RIG draws no line", PerfJson.Recent(new List<PerfRow> { pr10, shortR, r54 }, null, 5) == null && PerfJson.RecentJson(null) == "null", "");
            PerfRow noWorst = new PerfRow(); noWorst.File = "nw.ibt"; noWorst.Start = race.Start - 60; noWorst.Dur = 900; noWorst.Secs = 880; noWorst.Type = "Race"; noWorst.Avg = 100;
            PerfJson.RecentFps rf3 = PerfJson.Recent(new List<PerfRow> { noWorst, race }, race, 5);
            Ok("10. a race without a worst second: its average counts, the low is the others' (78.7)", rf3 != null && rf3.N == 2 && rf3.LowN == 1 && Math.Abs(rf3.Low - 78.7) < 0.001, rf3 == null ? "null" : rf3.LowN + " " + rf3.Low);
            Console.WriteLine("DONE");
            return 0;
        }
    }
}
