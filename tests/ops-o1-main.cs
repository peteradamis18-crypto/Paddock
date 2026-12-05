// Entry point for tests\ops-o1-test.ps1 only (card O1): compiled with dash\src\*.cs (the build.ps1 list) into a throw-away exe in
// %TEMP% (csc /main:IRDash.OpsO1Main). Everything happens in a scratch folder given as args[0]: Vault.Root points there, so the
// recorder's rec folder and the vault's files are scratch files. Prints "ok ..." / "FAIL ..." lines and DONE. Touches no irdash.
//   1. the blip rule (Recorder.IsBlip) and Recorder.DropBlip: a session under 90 s with no lap leaves no segments and no join
//   2. Vault.Prune: the budget counts only what may go; keepers are outside it; nothing removed = no log line, no save; a pruned item is
//      remembered (deleted.txt) so the scan never puts it back
//   3. Recorder.NightJson: the night check's recorder verdict from the sessions it knows
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;

namespace IRDash
{
    static class OpsO1Main
    {
        const BindingFlags Any = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static;
        static int fails;
        static void Ok(string what, bool cond, string why)
        {
            if (cond) Console.WriteLine("ok " + what);
            else { fails++; Console.WriteLine("FAIL " + what + (why.Length > 0 ? " (" + why + ")" : "")); }
        }

        static FieldInfo RF(string n) { return typeof(Recorder).GetField(n, Any); }
        static FieldInfo VF(string n) { return typeof(Vault).GetField(n, Any); }
        static List<RecSeg> Segs() { return (List<RecSeg>)RF("segs").GetValue(null); }
        static List<RecSess> Finishing() { return (List<RecSess>)RF("finishing").GetValue(null); }
        static List<RecSess> Sessions() { return (List<RecSess>)RF("sessions").GetValue(null); }
        static bool Drop(RecSess s) { return (bool)typeof(Recorder).GetMethod("DropBlip", Any).Invoke(null, new object[] { s }); }
        static string rec;

        static RecSeg Seg(string name, double start, double end)
        {
            RecSeg g = new RecSeg(); g.Name = name; g.Start = start; g.End = end; g.Closed = true; g.Size = 4;
            File.WriteAllText(Path.Combine(rec, name), "seg!");
            Segs().Add(g); return g;
        }
        static RecSess Sess(string id, double start, double secs)
        {
            RecSess s = new RecSess(); s.Id = id; s.StartMs = start; s.EndMs = start + secs * 1000; s.Open = false;
            Finishing().Add(s); return s;
        }
        static RecLap Lap(int n) { RecLap l = new RecLap(); l.N = n; l.Counted = true; l.Time = 90; return l; }
        static string LogText() { Log.Flush(3000); try { return File.ReadAllText(Log.FilePath); } catch { return ""; } }

        static int Main(string[] a)
        {
            string dir = a[0];
            Log.FilePath = Path.Combine(dir, "o1.log");
            Vault.Root = Path.Combine(dir, "vault");
            rec = Path.Combine(Vault.Root, "rec"); Directory.CreateDirectory(rec);
            double now = Recorder.WallMs();

            // ---------------- 1. blips ----------------
            Ok("1. the rule: 53 s, no lap -> a blip (the 2026-11-30 20:55 one)", Recorder.IsBlip(53, 0, false, false), "");
            Ok("1. the rule: 89.9 s yes, 90 s no, 0 s (unknown) no", Recorder.IsBlip(89.9, 0, false, false) && !Recorder.IsBlip(90, 0, false, false) && !Recorder.IsBlip(0, 0, false, false), "");
            Ok("1. the rule: a lap, a recovered session, or a kept one is never a blip", !Recorder.IsBlip(60, 1, false, false) && !Recorder.IsBlip(60, 0, true, false) && !Recorder.IsBlip(60, 0, false, true), "");
            Ok("1. the same 90 s as the library's rule", Recorder.BlipMaxSec == 90, "");

            RecSess other = Sess("OTHER", now - 400000, 300);
            RecSeg shared = Seg("rec-1-9.ts", now - 130000, now - 120000); other.Segs.Add(shared);
            RecSess b = Sess("BLIP", now - 125000, 60);
            RecSeg s1 = Seg("rec-1-10.ts", now - 125000, now - 115000), s2 = Seg("rec-1-11.ts", now - 115000, now - 105000);
            RecSeg open = Seg("rec-1-12.ts", now - 105000, now - 95000); open.Closed = false;
            b.Segs.Add(shared); b.Segs.Add(s1); b.Segs.Add(s2); b.Segs.Add(open);
            b.Laps.Add(Lap(0));      // the out lap is no lap
            bool dropped = Drop(b);
            Ok("1. a 60 s session with only the out lap is dropped before the join", dropped, "");
            Ok("1. its own closed segments are deleted (files and list)", !File.Exists(Path.Combine(rec, s1.Name)) && !File.Exists(Path.Combine(rec, s2.Name)) && !Segs().Contains(s1) && !Segs().Contains(s2), "");
            Ok("1. a segment another session still holds is kept", File.Exists(Path.Combine(rec, shared.Name)) && Segs().Contains(shared), "");
            Ok("1. a segment still being written is left alone", File.Exists(Path.Combine(rec, open.Name)) && Segs().Contains(open), "");
            Ok("1. it leaves the finishing list and no session file is made", !Finishing().Contains(b) && !Sessions().Contains(b) && b.File.Length == 0 && !Directory.Exists(Path.Combine(Vault.Root, "sessions")), "");
            Ok("1. one log line says so", LogText().Contains("recorder: session BLIP dropped before the join - a blip (60 s, no lap); 2 segments deleted, no video written"), LogText());

            RecSess longer = Sess("LONG", now - 300000, 120); longer.Segs.Add(Seg("rec-2-1.ts", now - 300000, now - 290000));
            Ok("1. a 120 s session with no lap is joined as before", !Drop(longer) && Finishing().Contains(longer) && File.Exists(Path.Combine(rec, "rec-2-1.ts")), "");
            RecSess lapped = Sess("LAP", now - 300000, 70); lapped.Laps.Add(Lap(1)); lapped.Segs.Add(Seg("rec-3-1.ts", now - 300000, now - 290000));
            Ok("1. 70 s with a lap is joined", !Drop(lapped) && File.Exists(Path.Combine(rec, "rec-3-1.ts")), "");
            RecSess kept = Sess("KEPT", now - 300000, 40); kept.SaveWhenDone = true; kept.Segs.Add(Seg("rec-4-1.ts", now - 300000, now - 290000));
            RecSess peter = Sess("PETER", now - 300000, 40); peter.PeterKept = true;
            RecSess recov = Sess("RECOV", now - 300000, 40); recov.Recovered = true;
            Ok("1. a SAVE pressed, KEEP pressed, or a recovered session is joined whatever its length", !Drop(kept) && !Drop(peter) && !Drop(recov) && File.Exists(Path.Combine(rec, "rec-4-1.ts")), "");
            FieldInfo testOn = RF("testOn"); testOn.SetValue(null, true);
            RecSess sandbox = Sess("SANDBOX", now - 300000, 20);
            Ok("1. the recorder sandbox (tests\\recorder-test.ps1: 12-25 s test sessions with no lap) keeps its sessions", !Drop(sandbox), "");
            testOn.SetValue(null, false);
            // W45-A: zero counted laps and the car never left pit road is a blip whatever its length (2026-12-05 14:51: 96 s in the pits)
            Ok("1. W45-A rule: 95 s / 0 laps / never left the pits -> a blip; left the pits -> kept; 60 s -> a blip either way", Recorder.IsBlip(95, 0, false, false, false) && !Recorder.IsBlip(95, 0, false, false, true) && Recorder.IsBlip(60, 0, false, false, true) && Recorder.IsBlip(60, 0, false, false, false), "");
            Ok("1. W45-A rule: a lap, a SAVE/KEEP, or a recovered session with unknown pits is never a blip", !Recorder.IsBlip(95, 1, false, false, false) && !Recorder.IsBlip(95, 0, false, true, false) && !Recorder.IsBlip(95, 0, true, false, false), "");
            RecSess pits = Sess("PITS", now - 125000, 95); pits.LeftPits = false; pits.Laps.Add(Lap(0)); pits.Segs.Add(Seg("rec-5-1.ts", now - 125000, now - 115000));
            Ok("1. W45-A: a 95 s session that never left the pits is dropped, its segments deleted", Drop(pits) && !File.Exists(Path.Combine(rec, "rec-5-1.ts")) && !Finishing().Contains(pits) && !Directory.Exists(Path.Combine(Vault.Root, "sessions")), "");
            Ok("1. W45-A: one log line gives the reason 'never left the pits'", LogText().Contains("recorder: session PITS dropped before the join - a blip (95 s, no lap, never left the pits); 1 segment deleted, no video written"), LogText());
            RecSess outl = Sess("OUTLAP", now - 125000, 95); outl.LeftPits = true; outl.Segs.Add(Seg("rec-5-2.ts", now - 125000, now - 115000));
            Ok("1. W45-A: 95 s with no lap after the car left the pits (an out-lap crash) is kept", !Drop(outl) && File.Exists(Path.Combine(rec, "rec-5-2.ts")), "");
            RecSess recNever = Sess("RECNEVER", now - 125000, 95); recNever.Recovered = true; recNever.LeftPits = false; recNever.Segs.Add(Seg("rec-5-3.ts", now - 125000, now - 115000));
            Ok("1. W45-A: a recovered session whose facts say it never left the pits is dropped the same way", Drop(recNever) && !File.Exists(Path.Combine(rec, "rec-5-3.ts")), "");
            System.Web.Script.Serialization.JavaScriptSerializer js = new System.Web.Script.Serialization.JavaScriptSerializer();
            MethodInfo ofd = typeof(Recorder).GetMethod("OpenFromDict", Any);
            RecSess oldFacts = (RecSess)ofd.Invoke(null, new object[] { (Dictionary<string, object>)js.DeserializeObject("{\"id\":\"X\",\"startMs\":1,\"laps\":[],\"incidents\":[]}") });
            RecSess newFacts = (RecSess)ofd.Invoke(null, new object[] { (Dictionary<string, object>)js.DeserializeObject("{\"id\":\"X\",\"startMs\":1,\"leftPits\":false,\"laps\":[],\"incidents\":[]}") });
            Ok("1. W45-A: a facts file without leftPits counts as left-pits (never drop on a guess); leftPits:false is read", oldFacts.LeftPits && !newFacts.LeftPits, "");
            RecSess jsess = new RecSess(); jsess.Id = "J"; jsess.LeftPits = false;
            string oj = (string)typeof(Recorder).GetMethod("OpenJson", Any).Invoke(null, new object[] { jsess });
            Ok("1. W45-A: the begun sidecar writes leftPits", oj.Contains("\"leftPits\":false"), oj);
            // W45-B: the "started" line ends with the local clock; the recovery's log reader still takes it (and the old wording)
            double idMs = (double)typeof(Recorder).GetMethod("IdStartMs", Any).Invoke(null, new object[] { "20261205-195135-road-america" });
            RecSess fl1 = Recorder.FactsFromLog("2026-12-05 14:51:35  recorder: session 20261205-195135-road-america started (Toyota GR86, Road America, Practice) at 14:51:35\n", idMs, idMs + 60000);
            RecSess fl2 = Recorder.FactsFromLog("2026-12-05 14:51:35  recorder: session 20261205-195135-road-america started (Toyota GR86, Road America, Practice)\n", idMs, idMs + 60000);
            Ok("1. W45-B: a recovery reads the 'started ... at HH:mm:ss' line and the older one alike", fl1 != null && fl1.Car == "Toyota GR86" && fl1.Track == "Road America" && fl1.Type == "Practice" && fl2 != null && fl2.Type == "Practice", "");
            Finishing().Clear(); Segs().Clear();

            // ---------------- 2. the vault prune ----------------
            Dictionary<string, VMoment> moments = (Dictionary<string, VMoment>)VF("moments").GetValue(null);
            HashSet<string> deleted = (HashSet<string>)VF("deleted").GetValue(null);
            FieldInfo budget = VF("budgetOverride");
            string thumbs = Path.Combine(Vault.Root, "thumbs"), clips = Path.Combine(Vault.Root, "clips"), keep = Path.Combine(Vault.Root, "keepers");
            Directory.CreateDirectory(thumbs); Directory.CreateDirectory(clips); Directory.CreateDirectory(keep);
            Func<string, string, bool, long, VMoment> mk = delegate (string id, string kind, bool pin, long ts)
            {
                VMoment m = new VMoment(); m.Id = id; m.Kind = kind; m.Pinned = pin; m.Ts = ts; moments[id] = m; return m;
            };
            // keepers: 3 starred clips of 1 MB each (the keepers alone are "over" a 1 MB budget - the 2026-12-03 churn)
            for (int i = 0; i < 3; i++) { VMoment k = mk("K" + i, "clip", true, 100 + i); k.Video = @"keepers\K" + i + ".mp4"; File.WriteAllBytes(Path.Combine(Vault.Root, k.Video), new byte[1048576]); }
            // 46 recent items with no file at all (they free nothing) - before O1 every pass "removed" them and the scan put them back
            for (int i = 0; i < 46; i++) mk("R" + i, "lap", false, 200 + i);
            budget.SetValue(null, 1048576L);
            int linesBefore = LogText().Split('\n').Length;
            string m1 = Vault.Prune();
            Ok("2. keepers over the budget, nothing that may go: 'within the budget', nothing removed (was: '46 old items removed ... keepers alone are over the budget')", m1 == "within the budget" && moments.Count == 49, m1 + " / " + moments.Count);
            Ok("2. ... and no log line", LogText().Split('\n').Length == linesBefore, "");
            Ok("2. the budget counts only what may go: removable 0 bytes although the vault holds 3 MB", Vault.RemovableBytes() == 0 && Vault.UsedBytes() >= 3 * 1048576, Vault.RemovableBytes() + " / " + Vault.UsedBytes());
            // two unstarred clips (600 KB each, the older first) and a recent item with a picture
            VMoment c1 = mk("C1", "clip", false, 10); c1.Video = @"clips\C1.mp4"; File.WriteAllBytes(Path.Combine(Vault.Root, c1.Video), new byte[600 * 1024]);
            VMoment c2 = mk("C2", "clip", false, 20); c2.Video = @"clips\C2.mp4"; File.WriteAllBytes(Path.Combine(Vault.Root, c2.Video), new byte[600 * 1024]);
            File.WriteAllBytes(Path.Combine(thumbs, "R5.png"), new byte[100 * 1024]);
            Ok("2. removable now: the two clips and one picture (1300 KB)", Vault.RemovableBytes() == (600 + 600 + 100) * 1024L, "" + Vault.RemovableBytes());
            string m2 = Vault.Prune();
            Ok("2. over by 276 KB: the oldest unstarred clip goes first, the rest stay", !moments.ContainsKey("C1") && moments.ContainsKey("C2") && moments.ContainsKey("R5") && !File.Exists(Path.Combine(Vault.Root, @"clips\C1.mp4")), m2);
            Ok("2. every keeper stays (never deleted)", moments.ContainsKey("K0") && moments.ContainsKey("K1") && moments.ContainsKey("K2") && File.Exists(Path.Combine(Vault.Root, @"keepers\K2.mp4")), "");
            Ok("2. the message: 1 item, keepers outside the budget", m2 == "1 old item removed to keep what may go inside 1 MB (keepers are outside the budget)", m2);
            Ok("2. one log line, and the index written", LogText().Contains("vault: 1 old item removed to keep what may go inside 1 MB (keepers are outside the budget)") && File.Exists(Path.Combine(Vault.Root, "deleted.txt")), "");
            Ok("2. the pruned item is remembered (deleted.txt), so the scan never puts it back", deleted.Contains("C1") && File.ReadAllText(Path.Combine(Vault.Root, "deleted.txt")).Contains("C1"), "");
            budget.SetValue(null, 1L);
            string m3 = Vault.Prune();
            Ok("2. a tiny budget: the clip and the recent item with a picture go (tombstoned too); recent items with no file stay (they free nothing)", !moments.ContainsKey("C2") && !moments.ContainsKey("R5") && deleted.Contains("C2") && deleted.Contains("R5") && moments.ContainsKey("R6") && Vault.RemovableBytes() == 0, m3);
            int lines2 = LogText().Split('\n').Length; long w0 = File.GetLastWriteTimeUtc(Path.Combine(Vault.Root, "deleted.txt")).Ticks;
            System.Threading.Thread.Sleep(30);
            string m4 = Vault.Prune(); string m5 = Vault.Prune();
            Ok("2. passes after that remove nothing, write no line and save nothing", m4 == "within the budget" && m5 == "within the budget" && LogText().Split('\n').Length == lines2 && File.GetLastWriteTimeUtc(Path.Combine(Vault.Root, "deleted.txt")).Ticks == w0, m4 + " / " + m5);
            budget.SetValue(null, -1L);

            // ---------------- 2b. S2: nothing under seven days old goes; a run that frees nothing logs once ----------------
            long nowMs = Vault.Now();
            Ok("2b. the rule: a keeper never; 6.9 days old no; 7 days yes; unknown (0) is old", !Vault.MayGo(true, 0, nowMs) && !Vault.MayGo(false, nowMs - 6.9 * 86400000, nowMs) && Vault.MayGo(false, nowMs - 7 * 86400000.0, nowMs) && Vault.MayGo(false, 0, nowMs) && Vault.MinAgeDays == 7, "");
            List<RecClip> rclips = (List<RecClip>)RF("clips").GetValue(null);
            Directory.CreateDirectory(Path.Combine(Vault.Root, "clips"));
            Func<string, double, RecClip> rc = delegate (string id, double daysOld)
            {
                RecClip c = new RecClip(); c.Id = id; c.File = Path.Combine(Vault.Root, @"clips\" + id + ".mp4"); c.Size = 512 * 1024; c.LapStartMs = Recorder.WallMs() - daysOld * 86400000.0;
                File.WriteAllBytes(c.File, new byte[c.Size]); rclips.Add(c); return c;
            };
            RecClip fresh1 = rc("rec-fresh-l1", 0.02), fresh2 = rc("rec-fresh-l2", 6.5), old8 = rc("rec-old-l3", 8);
            Ok("2b. the budget counts only clips that may go: the 8-day one (512 KB), not the race of half an hour ago nor the 6.5-day one", Recorder.UnkeptClipBytes() == 512 * 1024L, "" + Recorder.UnkeptClipBytes());
            long freedT = Recorder.TrimClips(10L * 1048576, false);
            Ok("2b. TrimClips asked for 10 MB: only the 8-day clip goes; the 20:13 race's clips of 30 min ago (and 6.5 days) stay, files too", freedT == 512 * 1024L && rclips.Contains(fresh1) && rclips.Contains(fresh2) && !rclips.Contains(old8) && File.Exists(fresh1.File) && File.Exists(fresh2.File) && !File.Exists(old8.File), "" + freedT);
            Ok("2b. the old-age trim (onlyOld) leaves them too", Recorder.TrimClips(0, true) == 0 && rclips.Contains(fresh1) && rclips.Contains(fresh2), "");
            VMoment young = mk("Y1", "clip", false, nowMs - 3600000L); young.Video = @"clips\Y1.mp4"; File.WriteAllBytes(Path.Combine(Vault.Root, young.Video), new byte[300 * 1024]);
            Ok("2b. a vault moment of an hour ago is not counted against the budget", Vault.RemovableBytes() == 0, "" + Vault.RemovableBytes());
            budget.SetValue(null, 1L);
            string y1 = Vault.Prune();
            Ok("2b. a tiny budget never takes the hour-old clip (within the budget: what may go is nothing)", moments.ContainsKey("Y1") && File.Exists(Path.Combine(Vault.Root, young.Video)) && y1 == "within the budget", y1);
            int linesS = LogText().Split('\n').Length;
            string y2 = Vault.Prune(), y3 = Vault.Prune();
            Ok("2b. passes after it write no line (the 125 lines of 2026-12-03 came from runs that freed nothing)", y2 == "within the budget" && y3 == "within the budget" && LogText().Split('\n').Length == linesS, y2 + " / " + y3);
            // a run that frees nothing (in Prune: gone == 0 && trimmed == 0) says so once, and again only after a run that fit or freed something
            VF("pruneStuck").SetValue(null, "");
            string w1 = Vault.StuckOnce("over the budget by 5 MB"), w2 = Vault.StuckOnce("over the budget by 5 MB"), w3 = Vault.StuckOnce("over the budget by 6 MB");
            Ok("2b. 'nothing may go' is logged by the first such run only", w1 == "vault: over the budget by 5 MB" && w2 == null && w3 == null, w1 + " / " + w2 + " / " + w3);
            budget.SetValue(null, -1L); Vault.Prune();      // fits again: the stuck word is cleared
            Ok("2b. after a run that fits, the next stuck run logs once again", Vault.StuckOnce("x") == "vault: x", "");
            foreach (RecClip c in new List<RecClip>(rclips)) { try { File.Delete(c.File); } catch { } }
            rclips.Clear(); moments.Remove("Y1"); VF("pruneStuck").SetValue(null, "");

            // ---------------- 2c. S2: the recorder's sound length (both sources were added: 886.7 s in a 443.8 s run) ----------------
            Ok("2c. two sources of 443.8 s each: 443.8 s, not 887.6", Math.Abs(RecAudio.CapturedSec(new List<long> { 21302400, 21302400 }, 42604800) - 443.8) < 0.01, "");
            Ok("2c. one source alone, or none counted (the test source): the run's own total", Math.Abs(RecAudio.CapturedSec(new List<long> { 480000 }, 480000) - 10) < 0.01 && Math.Abs(RecAudio.CapturedSec(new List<long> { 0 }, 96000) - 2) < 0.01 && Math.Abs(RecAudio.CapturedSec(null, 48000) - 1) < 0.01, "");

            // ---------------- 2d. S2: gpsmap reads (and logs) a track with no usable lap once, again only when its telemetry changes ----------------
            string gdir = Path.Combine(dir, "gps"); Directory.CreateDirectory(gdir);
            string ibtA = Path.Combine(gdir, "a.ibt"); File.WriteAllBytes(ibtA, new byte[100]);
            List<FileInfo> fl = new List<FileInfo> { new FileInfo(ibtA) };
            string sig1 = Analysis.GpsSig(fl);
            Dictionary<string, string> none = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            Ok("2d. a track never tried is tried", Analysis.GpsWorthTrying(none, "t1-x", sig1), "");
            none["t1-x"] = sig1; string nf = Path.Combine(gdir, "gps-none.txt"); Analysis.GpsNoneWrite(nf, none);
            Dictionary<string, string> back = Analysis.GpsNoneRead(nf);
            Ok("2d. after 'no clean full lap' it is remembered (gps-none.txt) and the next start skips it, no line", back.Count == 1 && !Analysis.GpsWorthTrying(back, "T1-X", sig1), File.ReadAllText(nf));
            File.WriteAllBytes(Path.Combine(gdir, "b.ibt"), new byte[50]); fl.Add(new FileInfo(Path.Combine(gdir, "b.ibt")));
            Ok("2d. a new telemetry file for it: tried (and logged) again", Analysis.GpsWorthTrying(back, "t1-x", Analysis.GpsSig(fl)), "");

            // ---------------- 2e. S2: the Doctor's last session follows REVIEW's pick (Perf.LastSession with Review.Last's file) ----------------
            PerfRow raceR = new PerfRow(); raceR.File = "race.ibt"; raceR.Size = 100; raceR.Start = 1000; raceR.Dur = 1200; raceR.Secs = 1100; raceR.Avg = 104; raceR.Type = "Race";
            PerfRow pracR = new PerfRow(); pracR.File = "prac.ibt"; pracR.Size = 50; pracR.Start = 3000; pracR.Dur = 213; pracR.Secs = 200; pracR.Avg = 118; pracR.Type = "Lone Practice";
            PerfFile raceF = new PerfFile(); raceF.Name = "race.ibt"; raceF.Size = 100; raceF.Start = 1000;
            PerfFile pracF = new PerfFile(); pracF.Name = "prac.ibt"; pracF.Size = 50; pracF.Start = 3000;
            List<PerfRow> prs = new List<PerfRow> { raceR, pracR }; List<PerfFile> pfs = new List<PerfFile> { raceF, pracF };
            string pend;
            PerfRow p0 = Perf.LastSession(prs, pfs, false, null, out pend);
            Ok("2e. no REVIEW pick: the newest that counts (the 213 s practice), as before", p0 == pracR && pend == null, p0 == null ? "null" : p0.File);
            PerfRow p1 = Perf.LastSession(prs, pfs, false, "race.ibt", out pend);
            Ok("2e. REVIEW opens the race: the Doctor names the race, not the newer practice", p1 == raceR && pend == null, p1 == null ? "null" : p1.File);
            raceF.Size = 120;
            PerfRow p2 = Perf.LastSession(prs, pfs, false, "race.ibt", out pend);
            Ok("2e. REVIEW's file has no report of its size yet: still being processed (not another file)", p2 == null && pend != null && pend.Contains("still being processed"), pend ?? "");
            raceF.Size = 100;
            Sessions().Clear(); Finishing().Clear();
            string nj = Recorder.NightJson();
            Ok("3. recorder switched off (irdash.ini): verdict off", nj.Contains("\"verdict\":\"off\""), nj);
            RF("enabled").SetValue(null, true);
            nj = Recorder.NightJson();
            Ok("3. no ffmpeg in vault\\bin: fault", nj.Contains("\"verdict\":\"fault: the recorder's ffmpeg is missing\""), nj);
            // NightJson reads FfmpegPath from Program.RootDir\vault\bin (RootDir = the parent of Program.Dir): point it at the scratch folder
            typeof(Program).GetField("Dir", Any).SetValue(null, Path.Combine(dir, "dash"));
            Directory.CreateDirectory(Path.Combine(dir, @"vault\bin")); File.WriteAllText(Path.Combine(dir, @"vault\bin\ffmpeg.exe"), "x");
            nj = Recorder.NightJson();
            Ok("3. ffmpeg there, no drive in the telemetry, nothing waiting: ok", nj.Contains("\"verdict\":\"ok\"") && nj.Contains("\"known\":false"), nj);
            RecSess late = new RecSess(); late.Id = "LATE"; late.StartMs = now - 3 * 3600000; late.EndMs = now - 2 * 3600000; Finishing().Add(late);
            nj = Recorder.NightJson();
            Ok("3. a session ended 2 hours ago still not joined: fault, 1 waiting", nj.Contains("\"verdict\":\"fault: 1 session video is not joined yet\"") && nj.Contains("\"waiting\":1"), nj);
            Finishing().Clear();
            RecSess fresh = new RecSess(); fresh.Id = "FRESH"; fresh.StartMs = now - 10 * 60000; fresh.EndMs = now - 5 * 60000; Finishing().Add(fresh);
            nj = Recorder.NightJson();
            Ok("3. a session ended 5 minutes ago and still joining is not a fault yet", nj.Contains("\"verdict\":\"ok\"") && nj.Contains("\"waiting\":0"), nj);
            Finishing().Clear();

            // ---------------- 4. the drive's Paddock share, split (the CPU climb was the dashboard browser: which part of it) ----------------
            Ok("4. Chrome's programs by kind: renderer = page, gpu-process = gpu, utility, none = main", PerfSampler.BrowserKind("chrome.exe --type=renderer --user-data-dir=x") == "page" && PerfSampler.BrowserKind("chrome.exe --type=gpu-process") == "gpu" && PerfSampler.BrowserKind("chrome.exe --type=utility --utility-sub-type=network") == "utility" && PerfSampler.BrowserKind("chrome.exe --kiosk --user-data-dir=x") == "main" && PerfSampler.BrowserKind(null) == "main", "");
            Dictionary<string, double> sp = new Dictionary<string, double>(); sp["page"] = 218 * 14.2; sp["gpu"] = 218 * 3.9; sp["main"] = 218 * 0.7;
            string w = PerfSampler.SplitWords(5.69, sp, 218);
            Ok("4. the drive-over line ends with the split, biggest first: " + w, w == " (Paddock program 6 %, top screen: page 14 %, gpu 4 %, main 1 %)", w);
            Ok("4. no samples: nothing added", PerfSampler.SplitWords(5, sp, 0) == "", "");

            Console.WriteLine("DONE");
            return fails > 0 ? 1 : 0;
        }
    }
}
