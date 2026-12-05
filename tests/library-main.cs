// Entry point for tests\library-test.ps1 only: compiled together with dash\src\*.cs (csc /main:IRDash.LibraryMain) into a throw-away
// exe in tests\library-scratch\bin, so Program.RootDir is tests\library-scratch: the vault (sessions, saved, trash, thumbs) and the
// Videos\Paddock stand-in (videos\, test mode) are scratch folders with 1-KB pretend videos and real schema-2 sidecars.
// The same exe stands in for ffmpeg (--mock, Recorder.Mock), as irdash --test does. Prints "ok ..." / "FAIL ..." lines and DONE.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class LibraryMain
    {
        const BindingFlags Any = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static;
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        const double Gb = 1073741824.0, Day = 86400000.0;
        static int fails;
        static void Ok(string what, bool cond, string why)
        {
            if (cond) Console.WriteLine("ok " + what);
            else { fails++; Console.WriteLine("FAIL " + what + (why != null && why.Length > 0 ? " (" + why + ")" : "")); }
        }
        static void Ok(string what, bool cond) { Ok(what, cond, ""); }

        static string Root, Vlt, Sess, Saved, Trash, Thumbs, Videos;
        static double now;
        static volatile bool sessionOn;
        // the pretend disk: free = baseFree + the claimed bytes of fixtures deleted since; or a fixed number
        static long total = (long)(1000 * Gb), baseFree = (long)(500 * Gb), claimedAtStart; static bool fixedDisk;

        static long Claimed()
        {
            long b = 0;
            foreach (string dir in new string[] { Sess, Saved, Trash })
            {
                if (!Directory.Exists(dir)) continue;
                foreach (string j in Directory.GetFiles(dir, "*.json"))
                {
                    if (!File.Exists(Path.ChangeExtension(j, ".mp4"))) continue;
                    Match m = Regex.Match(File.ReadAllText(j), "\"bytes\":([0-9]+)"); if (m.Success) b += long.Parse(m.Groups[1].Value, Inv);
                }
            }
            return b;
        }
        static void DiskFrom(double freeGb, double totalGb, bool fix)
        {
            total = (long)(totalGb * Gb); baseFree = (long)(freeGb * Gb); fixedDisk = fix; claimedAtStart = Claimed();
        }

        static void Clean()
        {
            foreach (string d in new string[] { Sess, Saved, Trash, Thumbs, Videos }) { try { if (Directory.Exists(d)) Directory.Delete(d, true); } catch { } Directory.CreateDirectory(d); }
            Reload();
        }
        static void Reload() { typeof(Recorder).GetMethod("LoadSessions", Any).Invoke(null, null); SessionIndex.Forget(); }
        // a new press of the same command: past the library's 2-s repeat memory
        static string D(string c, string a, out int code) { now += 2500; return Library.Do(c, a, out code); }
        static void Patch(string dir, string id, string from, string to) { string f = Path.Combine(dir, id + ".json"); File.WriteAllText(f, File.ReadAllText(f).Replace(from, to), new UTF8Encoding(false)); }
        static void PeterKeeps(string dir, string id) { Patch(dir, id, "\"recovered\":", "\"keptBy\":\"peter\",\"recovered\":"); }
        static void SetOpen(RecSess s) { typeof(Recorder).GetField("openSess", Any).SetValue(null, s); }

        static string Lap(int n, double offset, double time, bool counted, bool pit)
        {
            return "{\"n\":" + n + ",\"offset\":" + offset.ToString("0.000", Inv) + ",\"time\":" + time.ToString("0.000", Inv) + ",\"clean\":" + (counted ? "true" : "false") +
                   ",\"counted\":" + (counted ? "true" : "false") + ",\"pb\":false,\"startMs\":null,\"pit\":" + (pit ? "true" : "false") + "}";
        }
        // one finished session: <dir>\<id>.mp4 (1 KB) + a schema-2 sidecar
        static void Fix(string dir, string id, string type, double startMs, double dur, long bytes, bool saved, string laps, string incs, double created)
        {
            Directory.CreateDirectory(dir);
            File.WriteAllBytes(Path.Combine(dir, id + ".mp4"), new byte[1024]);
            string j = "{\"schema\":2,\"id\":\"" + id + "\",\"uniqueId\":null,\"sessionNum\":0,\"track\":\"Road Atlanta\",\"config\":\"Full Course\",\"car\":\"Toyota GR86\",\"sessionType\":\"" + type + "\"," +
                       "\"startMs\":" + startMs.ToString("0", Inv) + ",\"endMs\":null,\"durationSec\":" + dur.ToString("0.000", Inv) + ",\"durationSource\":\"ffprobe\",\"bytes\":" + bytes + ",\"encoder\":\"hevc_nvenc\"," +
                       "\"state\":\"ready\",\"gaps\":[],\"audio\":\"ok\",\"audioSource\":\"\",\"saved\":" + (saved ? "true" : "false") + ",\"saveWhenDone\":false,\"saveBlocked\":\"\",\"recovered\":false,\"created\":" + created.ToString("0", Inv) +
                       ",\"laps\":[" + (laps ?? "") + "],\"incidents\":[" + (incs ?? "") + "]}";
            File.WriteAllText(Path.Combine(dir, id + ".json"), j, new UTF8Encoding(false));
        }
        static void Fix(string dir, string id, string type, double startMs, double dur, long bytes, bool saved) { Fix(dir, id, type, startMs, dur, bytes, saved, Lap(1, 5, 100, false, false), "", startMs); }
        static void TrashFix(string id, string type, double deletedMs, long bytes)
        {
            Fix(Trash, id, type, deletedMs - Day, 600, bytes, false);
            File.WriteAllText(Path.Combine(Trash, id + ".trash"), deletedMs.ToString("0", Inv) + "\tsessions\t0");
        }

        static bool In(string dir, string id) { return File.Exists(Path.Combine(dir, id + ".mp4")) && File.Exists(Path.Combine(dir, id + ".json")); }
        static bool Gone(string id) { foreach (string d in new string[] { Sess, Saved, Trash }) if (File.Exists(Path.Combine(d, id + ".mp4"))) return false; return true; }
        static string Export(string id) { string p; Recorder.Export(id, out p); return p; }
        static bool Wait(Func<bool> cond, int ms) { for (int i = 0; i < ms / 50; i++) { if (cond()) return true; Thread.Sleep(50); } return cond(); }
        static List<string> Ids(List<RaceInfo> l) { List<string> r = new List<string>(); foreach (RaceInfo x in l) r.Add(x.Id); return r; }
        static Dictionary<string, object> Parse(string j) { return new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(j) as Dictionary<string, object>; }
        static string Missing(Dictionary<string, object> d, string names) { List<string> m = new List<string>(); foreach (string n in names.Split(',')) if (d == null || !d.ContainsKey(n)) m.Add(n); return string.Join(",", m.ToArray()); }

        static int Main(string[] a)
        {
            // a race id with "slowcut" in it makes the pretend ffmpeg take 6 s (test 9.12: a session starts mid-cut and the runner kills it)
            if (Environment.CommandLine.Contains("--mock ")) { if (Environment.CommandLine.Contains("slowcut") && !Environment.CommandLine.Contains("--mock ffprobe")) Thread.Sleep(6000); return RecMock.Run(); }
            Program.TestMode = true; Recorder.Mock = true;
            Root = Program.RootDir; Vlt = Path.Combine(Root, "vault");
            Sess = Path.Combine(Vlt, "sessions"); Saved = Path.Combine(Vlt, "saved"); Trash = Path.Combine(Vlt, "trash"); Thumbs = Path.Combine(Vlt, "thumbs"); Videos = Path.Combine(Root, "videos");
            if (!Root.Replace('/', '\\').TrimEnd('\\').EndsWith("library-scratch", StringComparison.OrdinalIgnoreCase)) { Console.WriteLine("FAIL the harness must run from tests\\library-scratch\\bin (root is " + Root + ")"); return 1; }
            now = Recorder.WallMs();
            Library.Clock = delegate { return now; };
            Library.Disk = delegate (string p) { return new long[] { fixedDisk ? baseFree : baseFree + (claimedAtStart - Claimed()), total }; };
            Jobs.SessionOn = delegate { return sessionOn; }; Jobs.GraceMs = 0;
            string only = a.Length > 0 ? a[0] : "";
            Func<int, bool> want = delegate (int n) { return only.Length == 0 || Array.IndexOf(only.Split(','), n.ToString(Inv)) >= 0; };

            try
            {
                if (want(1)) Index();
                if (want(2)) TrashUndo();
                if (want(3)) Retention();
                if (want(4)) FreeUp();
                if (want(5)) StorageMaths();
                if (want(6)) Contract();
                if (want(7)) Thumbnails();
                if (want(8)) Review();
                if (want(9)) ShareChain();
                if (want(10)) Positions();
                if (want(11)) Results();
                if (want(12)) OldBlips();
                if (want(13)) SameSecondCuts();
                if (want(14)) IbtNames();
                if (want(15)) PaceMedian();
                if (want(16)) LeadCost();
                if (want(17)) KeepsResult();
                if (want(18)) RecorderEdges();
                if (want(19)) ShareWords();
                if (want(20)) StartScan();
            }
            catch (Exception ex) { Ok("the harness ran without an exception", false, ex.ToString()); }
            Console.WriteLine("DONE");
            return fails > 0 ? 1 : 0;
        }

        // the race of test 1: lap 1 (the start, not counted), lap 2 counted, lap 3 a pit lap, lap 4 the best counted lap; one incident
        static string RaceLaps() { return Lap(1, 10, 100, false, false) + "," + Lap(2, 110, 95.5, true, false) + "," + Lap(3, 205.5, 99, false, true) + "," + Lap(4, 304.5, 93.832, true, false); }

        static void Three()
        {
            Clean();
            Fix(Saved, "r-race", "Race", now - 3 * 3600000, 600, (long)(1.1 * Gb), true, RaceLaps(), "{\"offset\":150.000,\"count\":2}", now - 3 * 3600000);
            Fix(Sess, "q-lone", "Lone Qualify", now - 2 * 3600000, 600, (long)(0.5 * Gb), false);
            Fix(Sess, "p-prac", "Practice", now - 1 * 3600000, 600, (long)(0.6 * Gb), false);
            PeterKeeps(Saved, "r-race");
            Reload();
        }

        static void Index()
        {
            Console.WriteLine("-- 1. the index");
            Three();
            List<RaceInfo> all = SessionIndex.All();
            Ok("1. 3 sessions -> 3 RaceInfo", all.Count == 3, all.Count + "");
            Ok("1. newest first (practice, qualify, race)", string.Join(",", Ids(all).ToArray()) == "p-prac,q-lone,r-race", string.Join(",", Ids(all).ToArray()));
            RaceInfo r = SessionIndex.Get("r-race"), q = SessionIndex.Get("q-lone"), p = SessionIndex.Get("p-prac");
            Ok("1. IsRace: Race yes, Lone Qualify no, Practice no", r != null && q != null && p != null && r.IsRace && !q.IsRace && !p.IsRace);
            Ok("1. Get of an unknown id is null", SessionIndex.Get("nope") == null);
            Ok("1. the race is Kept (it lives in saved)", r.Kept && !p.Kept);
            Ok("1. Best from the sidecar rows: 93.832 on lap 4, 4 laps, 2 counted", Math.Abs(r.Best - 93.832) < 1e-6 && r.BestLap == 4 && r.Laps == 4 && r.Counted == 2, r.Best + " lap " + r.BestLap + ", " + r.Laps + "/" + r.Counted);
            Ok("1. File, Sidecar, Bytes", r.File.EndsWith("r-race.mp4") && r.Sidecar.EndsWith("r-race.json") && r.Bytes == (long)(1.1 * Gb));
            string kinds = "", labels = "", secs = "";
            foreach (RaceMarker m in r.Markers) { kinds += m.Kind + ","; labels += m.Label + "|"; secs += m.Sec.ToString("0.###", Inv) + ","; }
            Ok("1. markers in order: start, incident, pit, best, finish", kinds == "start,incident,pit,best,finish,", kinds);
            Ok("1. marker labels", labels == "START|INCIDENT +2x|PIT \u00B7 L3|BEST LAP 1:33.832 \u00B7 L4|FINISH|", labels);
            Ok("1. marker seconds (lap 1's offset, the incident, lap 3, lap 4, the last lap's end)", secs == "10,150,205.5,304.5,398.332,", secs);
            // W27-B: the lead marker (first lap in P1 from the race story) sits at that lap's offset; 0 or a lap with no row = none
            RecSess lrs = Recorder.LibFind("r-race");
            List<RaceMarker> lm = SessionIndex.Markers(lrs, r.Best, r.BestLap, 2);
            string lk = ""; foreach (RaceMarker m in lm) lk += m.Kind + ":" + m.Label + "|";
            Ok("1. W27-B a lead lap adds LEAD · L2 at lap 2's offset, in time order", lk == "start:START|lead:LEAD · L2|incident:INCIDENT +2x|pit:PIT · L3|best:BEST LAP 1:33.832 · L4|finish:FINISH|", lk);
            Ok("1. W27-B no lead lap (0), or a lap with no row: no LEAD marker", SessionIndex.Markers(lrs, r.Best, r.BestLap, 0).Count == 5 && SessionIndex.Markers(lrs, r.Best, r.BestLap, 9).Count == 5);
            Ok("1. W27-B every label is caps, no em dash", labels.Replace("2x", "2X") == labels.ToUpperInvariant() && labels.IndexOf('—') < 0);
            Ok("1. a session with one uncounted lap has start + finish only", p.Markers.Count == 2 && p.Markers[0].Kind == "start" && p.Markers[1].Kind == "finish", p.Markers.Count + "");
            string rj = Recorder.RacesJson();
            Ok("1. RacesJson (the old deck list) comes from the index: 3 races, min and freeGb", Regex.Matches(rj, "\"id\":").Count == 3 && rj.Contains("\"min\":10") && rj.Contains("\"freeGb\":") && rj.IndexOf("p-prac") < rj.IndexOf("r-race"));
            // the recorder writes the pit flag from now on (SessJson), and reads it back
            RecSess rs = Recorder.LibFind("r-race");
            string sj = (string)typeof(Recorder).GetMethod("SessJson", Any).Invoke(null, new object[] { rs });
            Ok("1. SessJson writes \"pit\" on every lap row (lap 3 true)", Regex.Matches(sj, "\"pit\":").Count == 4 && sj.Contains("\"n\":3,\"offset\":205.500,\"time\":99.000,\"clean\":false,\"counted\":false,\"pb\":false,\"startMs\":null,\"pit\":true"), sj.Length > 300 ? sj.Substring(sj.IndexOf("\"laps\"")) : sj);
            RecSess old = Recorder.LibRead(Path.Combine(Sess, "q-lone.json"));
            File.WriteAllText(Path.Combine(Sess, "q-old.json"), File.ReadAllText(Path.Combine(Sess, "q-lone.json")).Replace(",\"pit\":false", ""));
            RecSess q2 = Recorder.LibRead(Path.Combine(Sess, "q-old.json"));
            string qj = (string)typeof(Recorder).GetMethod("SessJson", Any).Invoke(null, new object[] { q2 });
            Ok("1. an old sidecar without pit stays without it (no made-up pit:false)", old != null && q2 != null && !qj.Contains("\"pit\""));
            File.Delete(Path.Combine(Sess, "q-old.json"));
        }

        static void TrashUndo()
        {
            Console.WriteLine("-- 2. trash and undo");
            Three();
            string lp = Export("p-prac"), lr = Export("r-race");
            Ok("2. setup: both exported to videos\\", File.Exists(lp) && File.Exists(lr));
            int code; string j = D("racetrash", "p-prac", out code);
            Dictionary<string, object> d = Parse(j);
            string batch = d != null && d.ContainsKey("batch") ? (string)d["batch"] : "";
            Ok("2. racetrash answers batch, count 1, mb, \"Deleted 1 race\"", code == 200 && batch.Length > 0 && Convert.ToInt32(d["count"]) == 1 && d.ContainsKey("mb") && (string)d["say"] == "Deleted 1 race", j);
            Ok("2. the files are in vault\\trash, not in sessions\\", In(Trash, "p-prac") && !File.Exists(Path.Combine(Sess, "p-prac.mp4")) && File.Exists(Path.Combine(Trash, "p-prac.trash")));
            Ok("2. the Videos\\Paddock link is gone", !File.Exists(lp));
            Ok("2. the list no longer has it", SessionIndex.Get("p-prac") == null && !Ids(SessionIndex.All()).Contains("p-prac"));
            List<RaceInfo> t = Library.TrashList();
            Ok("2. the trash lists it with daysLeft 14", t.Count == 1 && t[0].Id == "p-prac" && Library.DaysLeft(t[0]) == 14, t.Count > 0 ? Library.DaysLeft(t[0]) + "" : "empty");
            Ok("2. /api/library's trash part has it with \"daysLeft\":14", Library.Json().Contains("\"trash\":[{\"id\":\"p-prac\"") && Library.Json().Contains("\"daysLeft\":14"));
            j = D("raceundo", batch, out code);
            Ok("2. undo: \"1 race is back\"", code == 200 && j.Contains("\"say\":\"1 race is back\""), j);
            Ok("2. undo: the files are back in sessions\\, the trash is empty", In(Sess, "p-prac") && !File.Exists(Path.Combine(Trash, "p-prac.mp4")) && !File.Exists(Path.Combine(Trash, "p-prac.trash")) && Library.TrashList().Count == 0);
            Ok("2. undo: re-exported (the hard link is back)", File.Exists(lp));
            Ok("2. undo: listed again", SessionIndex.Get("p-prac") != null);
            j = D("raceundo", batch, out code);
            Ok("2. undo twice -> \"Nothing to undo\"", code == 409 && j.Contains("Nothing to undo"), j);
            j = D("raceundo", "b-unknown", out code);
            Ok("2. undo of an unknown batch -> \"Nothing to undo\"", code == 409 && j.Contains("Nothing to undo"), j);

            // a Kept race can be trashed by the press; undo puts it back in saved\
            Library.TrashResult k = Library.Trash(new string[] { "r-race" });
            Ok("2. a Kept race is trashed by an explicit press", k.Count == 1 && In(Trash, "r-race") && !File.Exists(Path.Combine(Saved, "r-race.mp4")) && !File.Exists(lr));
            int n; string why = Library.Undo(k.Batch, out n);
            Ok("2. undo puts the Kept race back in saved\\ and re-exports it", why == "" && n == 1 && In(Saved, "r-race") && File.Exists(lr) && SessionIndex.Get("r-race") != null && SessionIndex.Get("r-race").Kept, why);

            // after 60 s the server no longer undoes
            k = Library.Trash(new string[] { "p-prac" });
            now += 61000;
            why = Library.Undo(k.Batch, out n);
            Ok("2. undo after 60 s -> refused, the race stays in the trash", why.StartsWith("Too late") && n == 0 && In(Trash, "p-prac"), why);
            now -= 61000;

            // refused while it is being recorded; through the old command path too
            RecSess open = new RecSess(); open.Id = "q-lone"; SetOpen(open);
            j = D("racetrash", "q-lone", out code);
            Ok("2. refused while that session is being recorded", code == 409 && j.Contains("still being recorded") && In(Sess, "q-lone"), j);
            SetOpen(null);
            Ok("2. the old racedelete (Vault.Do) now trashes too", Vault.Do("racedelete", "q-lone") && In(Trash, "q-lone"));
            Three();
            j = D("racetrash", "q-lone|p-prac|../evil", out code);
            Ok("2. several at once: \"Deleted 2 races\", a bad id is ignored", code == 200 && j.Contains("\"count\":2") && j.Contains("Deleted 2 races") && In(Trash, "q-lone") && In(Trash, "p-prac"), j);
            j = D("racetrash", "nope", out code);
            Ok("2. an unknown id -> \"Nothing to delete\"", code == 409 && j.Contains("Nothing to delete"), j);
        }

        static void Retention()
        {
            Console.WriteLine("-- 3. retention");
            Clean(); DiskFrom(500, 1000, true);
            Fix(Sess, "p15", "Practice", now - 15 * Day, 600, (long)(1 * Gb), false);
            Fix(Sess, "q15", "Qualify", now - 15 * Day, 600, (long)(1 * Gb), false);
            Fix(Sess, "r15", "Race", now - 15 * Day, 240, (long)(1 * Gb), false);         // a short race nobody kept: never removed by itself
            Fix(Saved, "k15", "Practice", now - 15 * Day, 600, (long)(1 * Gb), true);      // a Kept practice
            Fix(Sess, "p13", "Practice", now - 13 * Day, 600, (long)(1 * Gb), false);
            Fix(Sess, "blip", "Practice", now - 20 * 60000, 40, 1000, false, "", "", now - 20 * 60000);
            Fix(Sess, "blipnew", "Practice", now - 2 * 60000, 40, 1000, false, "", "", now - 2 * 60000);
            TrashFix("t15", "Practice", now - 15 * Day, (long)(1 * Gb));
            TrashFix("t3", "Practice", now - 3 * Day, (long)(1 * Gb));
            Reload();
            sessionOn = true;
            Jobs.Routine("library tidy", Library.Tidy);
            Thread.Sleep(1500);
            Ok("3. a session is on: nothing moves", In(Sess, "p15") && In(Sess, "blip") && In(Trash, "t15"));
            sessionOn = false;
            bool ran = Wait(delegate { return In(Trash, "p15") && Gone("t15"); }, 8000);
            Ok("3. the session ends: the tidy runs", ran);
            Ok("3. a 15-day-old practice and qualifying go to the trash", In(Trash, "p15") && In(Trash, "q15") && !File.Exists(Path.Combine(Sess, "p15.mp4")));
            Ok("3. a 15-day-old race does not", In(Sess, "r15"));
            Ok("3. a Kept practice does not", In(Saved, "k15"));
            Ok("3. a 13-day-old practice does not", In(Sess, "p13"));
            Ok("3. a 15-day trash item is deleted for good", Gone("t15") && !File.Exists(Path.Combine(Trash, "t15.json")));
            Ok("3. a 3-day trash item stays", In(Trash, "t3"));
            Ok("3. the blip rule: under 90 s with no lap, 10 minutes old -> deleted (not trashed)", Gone("blip") && !File.Exists(Path.Combine(Trash, "blip.json")));
            Ok("3. a blip written 2 minutes ago stays", In(Sess, "blipnew"));
            // the practice that just went to the trash shows 14 days, not 0 (deleted now, not when it was driven)
            RaceInfo pt = null; foreach (RaceInfo x in Library.TrashList()) if (x.Id == "p15") pt = x;
            Ok("3. it shows 14 days left in the trash", pt != null && Library.DaysLeft(pt) == 14);

            // below the 50 GB floor: the trash first, then the oldest unkept practice, one at a time; never a race
            Clean();
            TrashFix("tOld", "Practice", now - 1 * Day, (long)(5 * Gb));
            Fix(Sess, "pOld", "Practice", now - 5 * Day, 600, (long)(8 * Gb), false);
            Fix(Sess, "pNewer", "Practice", now - 2 * Day, 600, (long)(8 * Gb), false);
            Fix(Sess, "rOld", "Race", now - 9 * Day, 240, (long)(20 * Gb), false);
            Reload(); DiskFrom(40, 1000, false);
            Library.Tidy();
            Ok("3. floor: the trash empties early", Gone("tOld"));
            Ok("3. floor: then the oldest unkept practice goes (pOld), and it stops at 50 GB (pNewer stays)", Gone("pOld") && In(Sess, "pNewer"));
            Ok("3. floor: a race is never removed", In(Sess, "rOld"));
            DiskFrom(500, 1000, true);
        }

        // O1 (live 2026-12-03 21:00: "SESSION 0 LAPS · 20:37" on HOME, "P12 /12 = 0x BEST –" on RACES): the blips already in the library
        // go to the trash at start-up; a session with a counted lap keeps its card even with no result
        static void OldBlips()
        {
            Console.WriteLine("-- 12. old blips to the trash at start-up (O1)");
            Clean(); DiskFrom(500, 1000, true);
            Fix(Sess, "blip-race", "Race", now - 30 * 60000, 55, 1000, false, Lap(1, 5, 50, false, false), "", now - 2 * 60000);        // the start lap, not counted: P12 /12 = 0x
            Fix(Sess, "blip-plain", "Practice", now - 25 * 60000, 40, 1000, false, "", "", now - 2 * 60000);                           // SESSION 0 LAPS
            Fix(Sess, "short-lap", "Practice", now - 20 * 60000, 80, 1000, false, Lap(1, 2, 75.5, true, false), "", now - 2 * 60000);   // one counted lap, no result
            Fix(Sess, "real", "Race", now - 10 * 60000, 900, (long)(1 * Gb), false, RaceLaps(), "", now - 2 * 60000);
            Fix(Saved, "blip-kept", "Practice", now - 40 * 60000, 30, 1000, true, "", "", now - 2 * 60000);                          // kept by hand: never touched
            Reload();
            int n = Library.PurgeBlips();
            Ok("12. two blips moved (returns 2)", n == 2, "" + n);
            Ok("12. the 55 s race with only its uncounted start lap and the 40 s practice with no lap are in the trash (14 days to bring back)", In(Trash, "blip-race") && In(Trash, "blip-plain") && !File.Exists(Path.Combine(Sess, "blip-race.mp4")));
            Ok("12. an 80 s session with one counted lap keeps its card", In(Sess, "short-lap"));
            Ok("12. the real race stays, and a kept blip stays", In(Sess, "real") && In(Saved, "blip-kept"));
            bool listed = false; foreach (RaceInfo r in SessionIndex.All()) if (r.Id == "blip-race" || r.Id == "blip-plain") listed = true;
            Ok("12. neither page's list (the index) shows them any more", !listed);
            Ok("12. a second start-up finds nothing more", Library.PurgeBlips() == 0);
        }

        // ---------------- W14-D: the duplicate incident cut and the nameless session ----------------
        static object RecGet(string f) { return typeof(Recorder).GetField(f, Any).GetValue(null); }
        static string ClipDirOf() { return (string)typeof(Recorder).GetProperty("ClipDir", Any).GetValue(null, null); }
        static string IncClip(double at) { return Path.Combine(ClipDirOf(), "inc-" + (string)typeof(Recorder).GetMethod("Stamp", Any).Invoke(null, new object[] { at }) + ".mp4"); }
        static bool RunGivenUp(RecInc x) { typeof(Recorder).GetMethod("RunIncident", Any).Invoke(null, new object[] { x }); return true; }
        static object RecCall(string m, params object[] a) { return typeof(Recorder).GetMethod(m, Any).Invoke(null, a); }

        // a finished session of 200 s in 20 closed pretend segments (vault\rec), waiting in the recorder's finishing list
        static RecSess PretendSession(string id, double startMs)
        {
            string rec = Path.Combine(Vlt, "rec"); Directory.CreateDirectory(rec);
            RecSess s = new RecSess(); s.Id = id; s.Car = "Toyota GR86"; s.Track = "Road America"; s.Config = "Short West"; s.Type = "Race";
            s.StartMs = startMs; s.EndMs = startMs + 200000; s.Open = false;
            List<RecSeg> segs = (List<RecSeg>)RecGet("segs");
            for (int i = 0; i < 20; i++)
            {
                RecSeg g = new RecSeg(); g.Run = 77; g.Name = "seg-" + id + "-" + i.ToString("00000") + ".ts"; g.Closed = true; g.Size = 1000; g.Enc = "hevc_nvenc";
                g.BaseMs = startMs; g.Start = startMs + i * 10000.0; g.End = g.Start + 10000.0; g.FirstPts = 0;
                File.WriteAllText(Path.Combine(rec, g.Name), "mock segment start=" + (i * 10.0).ToString("0.000000", Inv) + " " + new string('x', 980));
                lock (segs) segs.Add(g);
                s.Segs.Add(g);
            }
            List<RecSess> fin = (List<RecSess>)RecGet("finishing"); fin.Add(s);
            return s;
        }
        // the recorder's housekeeping, as its loop runs it every 0.4 s once the screen recorder has stopped
        static bool Housekeep(string sidecar, int ms)
        {
            return Wait(delegate { RecCall("ResolveIncidents", Recorder.WallMs()); RecCall("QueueFinishing"); return File.Exists(sidecar); }, ms);
        }

        // 2026-12-04 20:30:50: two incident cuts in the same second, one clip, and the 20:26 race never got its session file
        static void SameSecondCuts()
        {
            Console.WriteLine("-- 13. two incident cuts in one second still end with the session file (W14-D)");
            Clean();
            typeof(Recorder).GetField("freeOverride", Any).SetValue(null, (long)(900 * Gb));
            List<RecInc> inc = (List<RecInc>)RecGet("incCuts");
            double t0 = Math.Floor(Recorder.WallMs() / 1000.0) * 1000.0 - 400000;

            // a. through the recorder's own door: the second cut joins the first one's clip
            RecSess a = PretendSession("w14d-a", t0);
            double at = t0 + 100000.4;
            sessionOn = true;
            RecCall("QueueIncident", a, at, 1); RecCall("QueueIncident", a, at + 0.3, 1);
            int mine = 0; RecInc one = null; foreach (RecInc x in inc) if (x.Sess == "w14d-a") { mine++; one = x; }
            Ok("13a. two cuts in the same second make one clip job, with both points", mine == 1 && one.Points == 2, mine + " jobs");
            Ok("13a. the session still counts both incidents", a.Incidents.Count == 2, "" + a.Incidents.Count);
            sessionOn = false;
            string sideA = Path.Combine(Sess, "w14d-a.json");
            Ok("13a. the session file is written", Housekeep(sideA, 30000), "no " + sideA);
            Ok("13a. one incident clip, cut once", File.Exists(IncClip(at)) && one.Done && one.Result == "ok", one.Result);
            Ok("13a. the sidecar lists both incidents", File.Exists(sideA) && Regex.Matches(File.ReadAllText(sideA), "\"count\":").Count == 2, File.Exists(sideA) ? File.ReadAllText(sideA) : "");

            // b. two clip jobs of one name (the way they were made on 2026-12-04): the Jobs queue refuses the second, and nobody waits for it
            RecSess b = PretendSession("w14d-b", t0 + 1000);
            double bt = t0 + 120000.2;
            RecInc b1 = new RecInc(); b1.At = bt; b1.S = bt - 20000; b1.E = bt + 10000; b1.Points = 1; b1.Sess = "w14d-b";
            RecInc b2 = new RecInc(); b2.At = bt + 0.5; b2.S = bt - 20000; b2.E = bt + 10000; b2.Points = 1; b2.Sess = "w14d-b";
            inc.Add(b1); inc.Add(b2);
            sessionOn = true;      // the Jobs queue holds both until the session is over
            RecCall("ResolveIncidents", Recorder.WallMs());
            Ok("13b. the second job of the same name is refused and marked the same clip (never waited for)", b2.Done && b2.Result == "same clip" && !b1.Done, b1.Result + " / " + b2.Result);
            sessionOn = false;
            string sideB = Path.Combine(Sess, "w14d-b.json");
            Ok("13b. the session file is written", Housekeep(sideB, 30000), "no " + sideB);

            // c. a clip that never comes (no job at all): after the bounded wait the session file goes ahead and says so
            double oldLimit = Recorder.ClipWaitLimitMs; Recorder.ClipWaitLimitMs = 1500;
            RecSess c = PretendSession("w14d-c", t0 + 2000);
            RecInc lost = new RecInc(); lost.At = t0 + 150000; lost.S = lost.At - 20000; lost.E = lost.At + 10000; lost.Points = 4; lost.Sess = "w14d-c"; lost.Ready = true;
            inc.Add(lost);
            string sideC = Path.Combine(Sess, "w14d-c.json");
            bool cOk = Wait(delegate { RecCall("QueueFinishing"); return File.Exists(sideC); }, 30000);
            Recorder.ClipWaitLimitMs = oldLimit;
            Ok("13c. a clip that never comes holds the session file only for the bounded wait", cOk && lost.Done && lost.Result == "gave up", lost.Result);
            Ok("13c. the waits are counted per session (a and b did not give up anything)", one.Result == "ok" && b1.Result == "ok", one.Result + " / " + b1.Result);
            Ok("13c. a given-up clip job that runs later does nothing", RunGivenUp(lost) && lost.Result == "gave up" && !File.Exists(IncClip(lost.At)));
            typeof(Recorder).GetField("freeOverride", Any).SetValue(null, -1L);
            inc.Clear();
        }

        // a tiny .ibt: header, one variable (SessionNum), the session YAML, one record (session 2)
        static void WriteIbt(string path, string yaml, int sessionNum)
        {
            byte[] y = Encoding.ASCII.GetBytes(yaml + "\0");
            int varOff = 144, yamlOff = 288, dataOff = 288 + y.Length + 16, bufLen = 4;
            byte[] f = new byte[dataOff + bufLen];
            Array.Copy(BitConverter.GetBytes(2), 0, f, 0, 4); Array.Copy(BitConverter.GetBytes(60), 0, f, 8, 4);
            Array.Copy(BitConverter.GetBytes(y.Length), 0, f, 16, 4); Array.Copy(BitConverter.GetBytes(yamlOff), 0, f, 20, 4);
            Array.Copy(BitConverter.GetBytes(1), 0, f, 24, 4); Array.Copy(BitConverter.GetBytes(varOff), 0, f, 28, 4);
            Array.Copy(BitConverter.GetBytes(1), 0, f, 32, 4); Array.Copy(BitConverter.GetBytes(bufLen), 0, f, 36, 4); Array.Copy(BitConverter.GetBytes(dataOff), 0, f, 52, 4);
            Array.Copy(BitConverter.GetBytes(1), 0, f, 140, 4);
            Array.Copy(BitConverter.GetBytes(2), 0, f, varOff, 4); Array.Copy(BitConverter.GetBytes(0), 0, f, varOff + 4, 4); Array.Copy(BitConverter.GetBytes(1), 0, f, varOff + 8, 4);
            byte[] nm = Encoding.ASCII.GetBytes("SessionNum"); Array.Copy(nm, 0, f, varOff + 16, nm.Length);
            Array.Copy(y, 0, f, yamlOff, y.Length);
            Array.Copy(BitConverter.GetBytes(sessionNum), 0, f, dataOff, 4);
            File.WriteAllBytes(path, f);
            File.SetLastWriteTimeUtc(path, DateTime.UtcNow.AddHours(-1));
        }

        // W17-F: pace {mine, field, median} and cleanLaps / totalLaps on the race item
        static string CacheRow(double date, string pace, string lapRows)
        {
            return "{\"state\":\"ready\",\"v\":6,\"session\":{\"id\":\"x.ibt\",\"date\":" + date.ToString("0", Inv) + ",\"laps\":3,\"clean\":3}" + (pace.Length > 0 ? ",\"pace\":" + pace : "") + ",\"laps\":[" + lapRows + "]}";
        }
        // W27-B: what finding the lead lap costs. The index of the fixture races (no field logs: the read is skipped at once), and the old
        // way (the whole log to JSON, the race story, the JSON read back) against the new one (Debrief.FirstLeadLap on the RfData) on a real
        // race log from Peter's vault, read-only, when one is there.
        static void LeadCost()
        {
            Console.WriteLine("-- 16. the cost of the lead lap (W27-B)");
            Three();
            System.Diagnostics.Stopwatch sw = System.Diagnostics.Stopwatch.StartNew();
            for (int i = 0; i < 20; i++) { Reload(); SessionIndex.All(); }
            Ok("16. index build, 3 fixture sessions, mean of 20: " + (sw.ElapsedMilliseconds / 20.0).ToString("0.0", Inv) + " ms", true);
            string dir = @"C:\Users\peter\iRacingDeck\vault\field";
            RfData d = null; string file = "";
            if (Directory.Exists(dir))
            {
                string[] fs = Directory.GetFiles(dir, "f*.json"); Array.Sort(fs);
                for (int i = fs.Length - 1; i >= 0 && d == null && i > fs.Length - 12; i--)
                {
                    try { RfData x = RfData.FromJson(File.ReadAllText(fs[i], Encoding.UTF8)); if (x != null && x.IsRace && x.Me >= 0 && x.Car(x.Me) != null && x.Cars.Count > 8) { d = x; file = Path.GetFileName(fs[i]); } } catch { }
                }
            }
            if (d == null) { Ok("16. no real race log to time", true); return; }
            int oldLap = 0, newLap = 0;
            sw.Reset(); sw.Start();
            for (int k = 0; k < 5; k++)
            {
                string story = Debrief.RaceStory(d.ToJson(false, RfSummary.Build(d), true));
                Dictionary<string, object> st = new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(story) as Dictionary<string, object>;
                object[] pl = st["positionByLap"] as object[]; oldLap = 0;
                for (int i = 0; i < pl.Length; i++)
                {
                    Dictionary<string, object> pe = pl[i] as Dictionary<string, object>;      // {lap, position, ...}
                    if (pe != null && pe["position"] != null && Convert.ToInt32(pe["position"], Inv) == 1) { oldLap = i + 1; break; }
                }
            }
            double oldMs = sw.ElapsedMilliseconds / 5.0;
            sw.Reset(); sw.Start();
            for (int k = 0; k < 5; k++) newLap = Debrief.FirstLeadLap(d);
            double newMs = sw.ElapsedMilliseconds / 5.0;
            Ok("16. lead lap of " + file + " (" + d.Cars.Count + " cars): old way " + oldMs.ToString("0.0", Inv) + " ms, new way " + newMs.ToString("0.00", Inv) + " ms (lap " + oldLap + " / " + newLap + ")", true);
            Ok("16. the new lead lap is the story's (lap " + oldLap + ")", oldLap == newLap, oldLap + " vs " + newLap);
        }
        static string CRow(int n, double t, bool counted) { return "{\"n\":" + n + ",\"time\":" + t.ToString("0.000", Inv) + ",\"counted\":" + (counted ? "true" : "false") + ",\"why\":\"\",\"whyCode\":\"\",\"sectors\":[1,2,3],\"pb\":false}"; }
        static void PaceMedian()
        {
            Console.WriteLine("-- 15. pace median and clean laps on the race item (W17-F)");
            Clean();
            string saveDir = IRDash.Review.Dir; string rd = Path.Combine(Root, "review-w17f");
            try { if (Directory.Exists(rd)) Directory.Delete(rd, true); } catch { }
            Directory.CreateDirectory(rd); IRDash.Review.Dir = rd;
            double t0 = now - 4 * Day;
            // 21 laps, 18 counted (90.00, 90.02 .. 90.34; the middle two are 90.16 and 90.18), three sit out at 120 s
            StringBuilder laps = new StringBuilder(), cache = new StringBuilder();
            int c = 0;
            for (int i = 1; i <= 21; i++)
            {
                bool ok = i != 4 && i != 9 && i != 15;
                double tm = ok ? 90.0 + c * 0.02 : 120.0; if (ok) c++;
                laps.Append(i > 1 ? "," : "").Append(Lap(i, 10 + i * 90, tm, ok, false));
                cache.Append(i > 1 ? "," : "").Append(CRow(i, tm, ok));
            }
            Fix(Sess, "w-a", "Race", t0, 2000, 1000, false, laps.ToString(), "", t0);
            File.WriteAllText(Path.Combine(rd, "a.json"), CacheRow(t0 + 30000, "{\"mine\":90.5,\"field\":90.3,\"cars\":20}", cache.ToString()), new UTF8Encoding(false));
            // a race whose cache row has no clean lap, one with an odd count, one with no cache row and no laps
            double t1 = t0 + Day;
            Fix(Sess, "w-b", "Race", t1, 900, 1000, false, Lap(1, 10, 100, false, false) + "," + Lap(2, 110, 99, false, false), "", t1);
            File.WriteAllText(Path.Combine(rd, "b.json"), CacheRow(t1, "{\"mine\":99.5,\"field\":98.0,\"cars\":9}", CRow(1, 100, false) + "," + CRow(2, 99, false)), new UTF8Encoding(false));
            double t2 = t0 + 2 * Day;
            Fix(Sess, "w-c", "Race", t2, 900, 1000, false, Lap(1, 10, 100, false, false) + "," + Lap(2, 110, 99, true, false) + "," + Lap(3, 209, 98, true, false) + "," + Lap(4, 307, 97, true, false), "", t2);
            File.WriteAllText(Path.Combine(rd, "c.json"), CacheRow(t2, "{\"mine\":98.0,\"field\":97.0,\"cars\":9}", CRow(2, 99, true) + "," + CRow(3, 98.5, true) + "," + CRow(4, 97, true)), new UTF8Encoding(false));
            double t3 = t0 + 3 * Day;
            Fix(Sess, "w-d", "Race", t3, 900, 1000, false, "", "", t3);
            Reload();
            Dictionary<string, object> d = Parse(Library.Json());
            Dictionary<string, Dictionary<string, object>> by = new Dictionary<string, Dictionary<string, object>>();
            foreach (object x in (object[])d["races"]) { Dictionary<string, object> xx = x as Dictionary<string, object>; by[(string)xx["id"]] = xx; }
            Func<string, string, string> P = delegate (string id, string k) { Dictionary<string, object> p = by[id].ContainsKey("pace") ? by[id]["pace"] as Dictionary<string, object> : null; object o; return p != null && p.TryGetValue(k, out o) ? (o == null ? "null" : Convert.ToString(o, Inv)) : "(missing)"; };
            Func<string, string, string> J = delegate (string id, string k) { object o; return by[id].TryGetValue(k, out o) ? (o == null ? "null" : Convert.ToString(o, Inv)) : "(missing)"; };
            Ok("15. a cache row with clean laps gives his median clean lap (90.17, the two middle laps averaged)", P("w-a", "median") == "90.170", P("w-a", "median"));
            Ok("15. mine and field stay as they were", P("w-a", "mine") == "90.500" && P("w-a", "field") == "90.300", P("w-a", "mine") + " / " + P("w-a", "field"));
            Ok("15. an odd count gives the middle lap (98.5)", P("w-c", "median") == "98.500", P("w-c", "median"));
            Ok("15. a row without a clean lap gives median null", P("w-b", "median") == "null", P("w-b", "median"));
            Ok("15. 18 clean of 21 reports both", J("w-a", "cleanLaps") == "18" && J("w-a", "totalLaps") == "21", J("w-a", "cleanLaps") + "/" + J("w-a", "totalLaps"));
            Ok("15. no clean lap of 2 reports 0 of 2", J("w-b", "cleanLaps") == "0" && J("w-b", "totalLaps") == "2", J("w-b", "cleanLaps") + "/" + J("w-b", "totalLaps"));
            Ok("15. an item with no laps carries neither (the page draws nothing)", J("w-d", "cleanLaps") == "(missing)" && J("w-d", "totalLaps") == "(missing)", J("w-d", "cleanLaps"));
            Ok("15. an item with no cache row has no pace key", P("w-d", "mine") == "(missing)", P("w-d", "mine"));
            Ok("15. the JSON shape: pace {mine, field, median} in that order", Library.Json().Contains("\"pace\":{\"mine\":90.500,\"field\":90.300,\"median\":90.170}"));
            IRDash.Review.Dir = saveDir;
        }

        static void IbtNames()
        {
            Console.WriteLine("-- 14. a nameless session is named from its .ibt; kept is one word in the log and the JSON (W14-D)");
            Clean();
            string tel = Path.Combine(Root, "telemetry-w14d"); try { if (Directory.Exists(tel)) Directory.Delete(tel, true); } catch { } Directory.CreateDirectory(tel);
            SessionIndex.IbtDir = tel; SessionIndex.ForgetIbtNames();
            DateTime ibtLocal = DateTime.Now.AddHours(-2); ibtLocal = new DateTime(ibtLocal.Year, ibtLocal.Month, ibtLocal.Day, ibtLocal.Hour, ibtLocal.Minute, ibtLocal.Second, DateTimeKind.Local);
            double ibtMs = (ibtLocal.ToUniversalTime() - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
            string yaml = "---\nWeekendInfo:\n TrackName: roadamerica 2026 west\n TrackDisplayName: Road America\n TrackConfigName: Short West\n" +
                          "SessionInfo:\n Sessions:\n - SessionNum: 0\n   SessionType: Practice\n - SessionNum: 1\n   SessionType: Lone Qualify\n - SessionNum: 2\n   SessionType: Race\n" +
                          "DriverInfo:\n DriverCarIdx: 3\n Drivers:\n - CarIdx: 0\n   CarScreenName: Safety Car\n - CarIdx: 3\n   CarScreenName: Toyota GR86\n\n...\n";
            WriteIbt(Path.Combine(tel, "toyotagr86_roadamerica 2026 west " + ibtLocal.ToString("yyyy-MM-dd HH-mm-ss", Inv) + ".ibt"), yaml, 2);
            // an older file of another car, 30 minutes before: not this session's
            WriteIbt(Path.Combine(tel, "mx5 mx52016_charlotte " + ibtLocal.AddMinutes(-30).ToString("yyyy-MM-dd HH-mm-ss", Inv) + ".ibt"), yaml.Replace("Toyota GR86", "Global Mazda MX-5 Cup").Replace("Road America", "Charlotte"), 0);
            // the recovered session (no car, no track, no type) starts 2 s after the file; a second one has no telemetry at all
            Fix(Sess, "recovered-w14d", "", ibtMs + 2000, 256, 1000, false, "", "", ibtMs + 300000);
            Fix(Sess, "recovered-none", "", ibtMs - 5 * 3600000.0, 256, 1000, false, "", "", ibtMs);
            foreach (string id in new string[] { "recovered-w14d", "recovered-none" })
            {
                Patch(Sess, id, "\"track\":\"Road Atlanta\",\"config\":\"Full Course\",\"car\":\"Toyota GR86\"", "\"track\":\"\",\"config\":\"\",\"car\":\"\"");
                Patch(Sess, id, "\"recovered\":false", "\"recovered\":true");
            }
            Reload();
            RaceInfo light = null; foreach (RaceInfo r in SessionIndex.All(true)) if (r.Id == "recovered-w14d") light = r;
            Ok("14. the deck's light list opens no file: still nameless until the full list has read it", light != null && light.Car == "", light == null ? "missing" : light.Car);
            SessionIndex.Forget();
            RaceInfo got = SessionIndex.Get("recovered-w14d");
            Ok("14. car, track and layout come from the .ibt's YAML", got != null && got.Car == "Toyota GR86" && got.Track == "Road America" && got.Config == "Short West", got == null ? "missing" : got.Car + " | " + got.Track + " | " + got.Config);
            Ok("14. the type comes from the session in its last record (Race): a race card", got != null && got.Type == "Race" && got.IsRace, got == null ? "" : got.Type);
            Ok("14. the date stays the session's own start", got != null && Math.Abs(got.StartMs - (ibtMs + 2000)) < 1, got == null ? "" : got.StartMs.ToString(Inv));
            string j = Library.Json();
            Ok("14. /api/library names it", Regex.IsMatch(j, "\"id\":\"recovered-w14d\",\"track\":\"Road America\",\"config\":\"Short West\",\"car\":\"Toyota GR86\",\"type\":\"Race\""), j.Length > 400 ? j.Substring(0, 400) : j);
            SessionIndex.Forget(); SessionIndex.Get("recovered-w14d"); SessionIndex.Forget(); SessionIndex.Get("recovered-w14d");
            Ok("14. W15-F: two listings, one 'named from its telemetry file' log line", SessionIndex.IbtLogLines == 1, SessionIndex.IbtLogLines.ToString(Inv));
            // W32-C: the name goes into the sidecar once, so a restart reads it from there and the line is never said again (25 times on 12-04)
            string sideW = File.ReadAllText(Path.Combine(Sess, "recovered-w14d.json"));
            Ok("14. W32-C: the .ibt name (car, track, layout, type) is written into the sidecar", sideW.Contains("\"track\":\"Road America\",\"config\":\"Short West\",\"car\":\"Toyota GR86\",\"sessionType\":\"Race\"") && sideW.Contains("\"recovered\":true"), sideW.Length > 300 ? sideW.Substring(0, 300) : sideW);
            Reload(); SessionIndex.ForgetIbtNames(); SessionIndex.Forget();      // a restart: the in-memory names are gone
            RaceInfo again = SessionIndex.Get("recovered-w14d");
            Ok("14. W32-C: after a restart the name comes from the sidecar and the 'named' line is not said again", again != null && again.Car == "Toyota GR86" && again.Config == "Short West" && again.IsRace && SessionIndex.IbtLogLines == 0, again == null ? "missing" : again.Car + " / lines " + SessionIndex.IbtLogLines);
            Ok("14. W15-F: thumbnail line without result text has no empty place", SessionIndex.ThumbLine("x", "", 8.0) == "pack: x thumbnail made (the frame at 8.0 s)", SessionIndex.ThumbLine("x", "", 8.0));
            Ok("14. W15-F: thumbnail line with result text", SessionIndex.ThumbLine("x", "P12 → P11", 8.0) == "pack: x thumbnail made (P12 → P11, the frame at 8.0 s)", SessionIndex.ThumbLine("x", "P12 → P11", 8.0));
            RaceInfo none = SessionIndex.Get("recovered-none");
            Ok("14. a session with no .ibt near it stays as it was", none != null && none.Car == "" && none.Track == "", none == null ? "missing" : none.Car);
            SessionIndex.IbtDir = null; SessionIndex.ForgetIbtNames();

            // kept: one meaning, "kept for good" (vault\saved), by his SAVE press or by the race rule; keptBy says which
            Clean();
            Fix(Saved, "k-peter", "Race", now - 3 * 3600000, 1200, 1000, true); PeterKeeps(Saved, "k-peter");
            Fix(Saved, "k-auto", "Race", now - 2 * 3600000, 1200, 1000, true);
            Fix(Sess, "k-none", "Practice", now - 1 * 3600000, 600, 1000, false);
            Reload();
            Dictionary<string, object> d = Parse(Library.Json());
            Dictionary<string, Dictionary<string, object>> by = new Dictionary<string, Dictionary<string, object>>();
            foreach (object o in (object[])d["races"]) { Dictionary<string, object> x = (Dictionary<string, object>)o; by[(string)x["id"]] = x; }
            Ok("14. kept by his press: kept true, keptBy peter", (bool)by["k-peter"]["kept"] && (string)by["k-peter"]["keptBy"] == "peter");
            Ok("14. kept for good by the race rule (the log's \"kept for good by itself\"): kept true, keptBy auto", (bool)by["k-auto"]["kept"] && (string)by["k-auto"]["keptBy"] == "auto");
            Ok("14. not kept: kept false, keptBy empty", !(bool)by["k-none"]["kept"] && (string)by["k-none"]["keptBy"] == "");
            Ok("14. FREE UP SPACE still tells them apart (only his press protects a shared race)", SessionIndex.Get("k-peter").Kept && !SessionIndex.Get("k-auto").Kept);
        }

        // ---------------- W32-C: the recorder keeps the result ----------------
        static readonly DateTime Epoch0 = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        static string LogAt(double ms, string text) { return Epoch0.AddMilliseconds(ms).ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss", Inv) + "  " + text; }
        static string ClockAt(double ms) { return Epoch0.AddMilliseconds(ms).ToLocalTime().ToString("HH:mm:ss.fff", Inv); }
        static string StampOf(double ms) { return (string)typeof(Recorder).GetMethod("Stamp", Any).Invoke(null, new object[] { ms }); }
        // leftover pretend segments in vault\rec, named the way the recorder names them (rec-<UTC stamp>-<ms>.ts)
        static void Leftovers(double t0, int n)
        {
            string rec = Path.Combine(Vlt, "rec"); try { if (Directory.Exists(rec)) Directory.Delete(rec, true); } catch { } Directory.CreateDirectory(rec);
            for (int i = 0; i < n; i++) { double st = t0 + i * 12000.0; File.WriteAllText(Path.Combine(rec, "rec-" + StampOf(st) + "-000.ts"), "mock segment start=0.000000 " + new string('x', 980)); }
        }
        static Dictionary<string, object> SideOf(string dir, string id) { string f = Path.Combine(dir, id + ".json"); return File.Exists(f) ? Parse(File.ReadAllText(f)) : null; }
        static int IntOf(Dictionary<string, object> d, string k) { return d != null && d.ContainsKey(k) && d[k] != null ? Convert.ToInt32(d[k]) : -1; }
        static string StrOf(Dictionary<string, object> d, string k) { return d != null && d.ContainsKey(k) && d[k] != null ? Convert.ToString(d[k], Inv) : ""; }
        static int CountOf(Dictionary<string, object> d, string k) { object[] a = d != null && d.ContainsKey(k) ? d[k] as object[] : null; return a == null ? -1 : a.Length; }

        // 18. W32-B: one word for the share state, from the feed (shareWord per race, hlWord, the highlights' and talk's own words)
        static void ShareWords()
        {
            Console.WriteLine("-- 18. one word for the share state (W32-B)");
            string M = " · ";
            DateTime nine = new DateTime(2026, 12, 6, 9, 0, 0), noon = new DateTime(2026, 12, 6, 12, 0, 0), eve = new DateTime(2026, 12, 5, 21, 30, 0);
            Func<string, bool, bool, DateTime, string> W = Library.ShareWordOf;
            Ok("18a. not signed in, nothing pressed: SIGN IN", W("{\"kind\":\"none\"}", false, false, DateTime.MinValue) == "SIGN IN");
            Ok("18a. signed in, nothing pressed: NOT SHARED", W("{\"kind\":\"none\"}", false, true, DateTime.MinValue) == "NOT SHARED");
            Ok("18a. the second copy is being cut: PREPARING", W("{\"kind\":\"queued\",\"pct\":0}", true, true, DateTime.MinValue) == "PREPARING");
            Ok("18a. uploading: SHARING 42 % (the whole percent)", W("{\"kind\":\"sharing\",\"pct\":42}", false, true, DateTime.MinValue) == "SHARING 42 %");
            Ok("18a. queued at YouTube, no reason: WAITING", W("{\"kind\":\"queued\",\"pct\":0}", false, true, DateTime.MinValue) == "WAITING");
            Ok("18a. offline: WAITING · NO INTERNET", W("{\"kind\":\"offline\",\"error\":\"No internet, waiting\"}", false, true, DateTime.MinValue) == "WAITING" + M + "NO INTERNET");
            Ok("18a. the daily-limit hold: WAITING · 9 AM from the retry hour, 12 PM at noon, 9 AM when unknown",
               W("{\"kind\":\"queued\",\"pct\":0,\"error\":\"" + IRDash.YouTube.MsgDailyWait + "\"}", false, true, nine) == "WAITING" + M + "9 AM" &&
               W("{\"kind\":\"queued\",\"error\":\"daily limit\"}", false, true, noon) == "WAITING" + M + "12 PM" &&
               W("{\"kind\":\"queued\",\"error\":\"daily limit\"}", false, true, DateTime.MinValue) == "WAITING" + M + "9 AM" &&
               W("{\"kind\":\"queued\",\"error\":\"daily limit\"}", false, true, eve) == "WAITING" + M + "9 PM");
            Ok("18a. on YouTube: ON YOUTUBE · PRIVATE / PUBLIC", W("{\"kind\":\"shared\",\"privacy\":\"private\"}", false, true, DateTime.MinValue) == "ON YOUTUBE" + M + "PRIVATE" && W("{\"kind\":\"shared\",\"privacy\":\"public\"}", false, true, DateTime.MinValue) == "ON YOUTUBE" + M + "PUBLIC");
            // W35-C: the real Halt messages (youtube.cs) each map to one fixed word; a message nothing matches has no word
            string[,] halts = {
                { "The race video file is gone", "FILE GONE" }, { "The race video file is empty", "FILE GONE" }, { "The race video file got shorter while it was being sent", "FILE GONE" },
                { "YouTube rejected the video (duplicate)", "REJECTED" }, { "YouTube deleted the video", "REJECTED" }, { "YouTube rejected the video", "REJECTED" },
                { "YouTube kept losing the upload. Press Share to try again", "LOST" },
                { "YouTube took the video but did not say its address. Look in YouTube Studio", "UNCONFIRMED" }, { "YouTube took the video but did not confirm it. Look in YouTube Studio", "UNCONFIRMED" },
                { IRDash.YouTube.MsgQuota, "QUOTA" },
                { "YouTube refused the upload (forbidden)", "" }, { "Something odd happened", "" }, { "", "" } };
            bool tableOk = true; string tableBad = "";
            for (int i = 0; i < halts.GetLength(0); i++)
            {
                string got = W("{\"kind\":\"failed\",\"error\":\"" + halts[i, 0] + "\"}", false, true, DateTime.MinValue), want = "SHARE FAILED" + (halts[i, 1].Length > 0 ? M + halts[i, 1] : "");
                if (got != want) { tableOk = false; tableBad += "[" + halts[i, 0] + " -> " + got + "] "; }
            }
            Ok("18a. failed: every real Halt message gives its fixed word (FILE GONE, REJECTED, LOST, UNCONFIRMED, QUOTA); no match = SHARE FAILED alone", tableOk, tableBad);            Ok("18a. a record held for the sign-in: SIGN IN", W("{\"kind\":\"signin\",\"error\":\"Sign in to YouTube\"}", false, true, DateTime.MinValue) == "SIGN IN");
            Ok("18a. no word has a lower-case letter, an em dash or a full stop",
               !Regex.IsMatch(W("{\"kind\":\"failed\",\"error\":\"upload failed. Try again\"}", false, true, DateTime.MinValue) + Library.WordMaking, "[a-z—.]"));
            double end = 1000000;
            Ok("18b. HIGHLIGHTS 2:46 for a 166 s reel, 1:05 for 65 s", Library.HlWordOf(true, 166, end, end + 1) == "HIGHLIGHTS 2:46" && Library.HlWordOf(true, 65, end, end + 1) == "HIGHLIGHTS 1:05");
            Ok("18b. MAKING only for a race, no reel, ended in the last 10 minutes (9:59 yes, 10:01 no, before the end no)",
               Library.HlWordOf(true, 0, end, end + 599000) == "HIGHLIGHTS" + M + "MAKING" && Library.HlWordOf(true, 0, end, end + 601000) == "" && Library.HlWordOf(true, 0, end, end - 5000) == "" && Library.HlWordOf(false, 0, end, end + 1000) == "");
            Ok("18b. a reel under 30 s is not announced", Library.HlWordOf(true, 20, end, end + 1000) == "");

            // the feed: shareWord on every race, hlWord MAKING for the one that just ended, the hl and talk words
            Clean();
            Fix(Sess, "w32new", "Race", now - 15 * 60000.0, 600, 1024 * 1024, false);       // ended 5 minutes ago
            Fix(Sess, "w32old", "Race", now - 40 * 60000.0, 600, 1024 * 1024, false);       // ended 30 minutes ago
            Fix(Sess, "w32prac", "Practice", now - 14 * 60000.0, 600, 1024 * 1024, false);
            Reload();
            Library.YouTubeJson = delegate { return "{\"signedIn\":false,\"privacy\":\"private\",\"template\":1}"; };
            Library.ShareState = null;
            Dictionary<string, object> f = Item(Library.Json(), "w32new");
            Ok("18c. the feed: signed out, nothing pressed: shareWord SIGN IN", f != null && (string)f["shareWord"] == "SIGN IN", f == null ? "none" : (string)f["shareWord"]);
            // W35-C: the sign-in is read once per list, however many races and words there are
            Library.ShareState = delegate (string id) { return "{\"kind\":\"queued\",\"pct\":0}"; };
            int reads0 = Library.SignedInReads; Library.Json(); int readsJson = Library.SignedInReads - reads0;
            reads0 = Library.SignedInReads; Library.DeckJson(); int readsDeck = Library.SignedInReads - reads0;
            Library.ShareState = null;
            Ok("18c. SignedIn is read once per list (Json " + readsJson + ", DeckJson " + readsDeck + ")", readsJson == 1 && readsDeck == 1);            Ok("18c. the feed: a race that ended 5 minutes ago with no reel: hlWord HIGHLIGHTS · MAKING", f != null && (string)f["hlWord"] == "HIGHLIGHTS" + M + "MAKING", f == null ? "" : (string)f["hlWord"]);
            Ok("18c. the feed: the race of 30 minutes ago has no hlWord, a practice has none", (string)Item(Library.Json(), "w32old")["hlWord"] == "" && (string)Item(Library.Json(), "w32prac")["hlWord"] == "");
            Library.YouTubeJson = delegate { return "{\"signedIn\":true,\"privacy\":\"private\",\"template\":1}"; };
            Ok("18c. the feed: signed in: NOT SHARED", (string)Item(Library.Json(), "w32old")["shareWord"] == "NOT SHARED");
            Library.ShareState = delegate (string id) { return id == "w32old" ? "{\"kind\":\"sharing\",\"pct\":42}" : id == "w32new" ? "{\"kind\":\"shared\",\"pct\":100,\"privacy\":\"public\",\"url\":\"https://youtu.be/x\"}" : id == "w32new:c" ? "{\"kind\":\"offline\",\"error\":\"No internet, waiting\"}" : "{\"kind\":\"none\"}"; };
            f = Item(Library.Json(), "w32new");
            Ok("18c. the feed: shared public: ON YOUTUBE · PUBLIC; sharing: SHARING 42 %; its talk video offline: talkWord WAITING · NO INTERNET",
               (string)f["shareWord"] == "ON YOUTUBE" + M + "PUBLIC" && (string)Item(Library.Json(), "w32old")["shareWord"] == "SHARING 42 %" && (string)f["talkWord"] == "WAITING" + M + "NO INTERNET" && (string)Item(Library.Json(), "w32old")["talkWord"] == "");
            Library.ShareState = delegate (string id) { return id == "w32old" ? "{\"kind\":\"queued\",\"pct\":0,\"error\":\"" + IRDash.YouTube.MsgDailyWait + "\"}" : "{\"kind\":\"none\"}"; };
            Ok("18c. the feed: the daily-limit hold says WAITING · and an hour", ((string)Item(Library.Json(), "w32old")["shareWord"]).StartsWith("WAITING" + M) && Regex.IsMatch((string)Item(Library.Json(), "w32old")["shareWord"], " (9 AM|[0-9]+ [AP]M)$"));
            Library.ShareState = null; Library.YouTubeJson = null;
            Ok("18c. the deck's summary carries the same word", Library.DeckJson().Contains("\"shareWord\":\"SIGN IN\"") || Library.DeckJson().Contains("\"shareWord\":\"NOT SHARED\""));
        }
        static Dictionary<string, object> Item(string json, string id)
        {
            Dictionary<string, object> d = Parse(json); object[] races = d == null ? null : d["races"] as object[];
            if (races != null) foreach (object o in races) { Dictionary<string, object> r = o as Dictionary<string, object>; if (r != null && (string)r["id"] == id) return r; }
            return null;
        }

        static void KeepsResult()
        {
            Console.WriteLine("-- 17. the recorder keeps the result (W32-C)");
            Clean(); DiskFrom(500, 1000, true);
            typeof(Recorder).GetField("freeOverride", Any).SetValue(null, (long)(900 * Gb));
            double t0 = Math.Floor(Recorder.WallMs() / 1000.0) * 1000.0 - 3 * 3600000.0, ss = t0 - 2000;
            string id = StampOf(ss) + "-road-america", later = StampOf(t0 + 400000) + "-road-america";
            // the shape of irdash.log on 12-04: a qualifying before, the 20:26 race (P4 of 19 from P4), a race after it, a restart
            string log = string.Join("\r\n", new string[] {
                LogAt(t0 - 1200000, "recorder: session " + StampOf(t0 - 1200000) + "-road-america started (Toyota GR86, Road America, Lone Qualify)"),
                LogAt(t0 - 1000000, "recorder: session " + StampOf(t0 - 1200000) + "-road-america ended (the session changed) - P20 of 20 from P20"),
                LogAt(ss, "recorder: session " + id + " started (Toyota GR86, Road America, Race)"),
                LogAt(ss + 1000, "recorder: started ffmpeg #4 (hevc_nvenc, screen output 0)"),
                LogAt(ss + 60000, "recorder: lap 0 59.733 (from " + ClockAt(ss + 300) + ") not counted (reset or tow) - no clip (not a session best, not a personal best)"),
                LogAt(ss + 100000, "recorder: incident +1 - cutting a clip around it (20 s before, 10 s after)"),
                LogAt(ss + 104000, "recorder: incident +2 within 10 s of the last - it goes in the same clip"),
                LogAt(ss + 146000, "recorder: lap 1 1:24.499 (from " + ClockAt(ss + 60500) + ") counted - a personal best, cutting its clip"),
                LogAt(ss + 231000, "recorder: lap 2 1:25.125 (from " + ClockAt(ss + 145000) + ") counted - no clip (not a session best, not a personal best)"),
                LogAt(ss + 317000, "recorder: lap 3 1:25.961 (from " + ClockAt(ss + 230100) + ") not counted (incident in the lap) - no clip (not a session best, not a personal best)"),
                LogAt(ss + 320000, "recorder: session " + id + " ended (the sim closed) - P4 of 19 from P4"),
                LogAt(ss + 400000, "recorder: lap 1 1:30.000 (from " + ClockAt(ss + 300000) + ") counted - no clip"),
                LogAt(t0 + 400000, "recorder: session " + later + " started (Toyota GR86, Road America, Race)"),
                LogAt(t0 + 900000, "recorder: session " + later + " ended (the sim closed) - P1 of 20 from P20"),
                LogAt(t0 + 1000000, "irdash starting on port 8199") });

            // a. the log lines alone (pure)
            RecSess o = Recorder.FactsFromLog(log, t0, t0 + 36000);
            int counted = 0, pbs = 0; if (o != null) foreach (RecLap l in o.Laps) { if (l.Counted) counted++; if (l.Why == "pb") pbs++; }
            Ok("17a. the log names the session the leftovers were (" + id + "): car, track, type", o != null && o.Id == id && o.Car == "Toyota GR86" && o.Track == "Road America" && o.Type == "Race", o == null ? "none" : o.Id + " | " + o.Car + " | " + o.Track + " | " + o.Type);
            Ok("17a. its result: P4 of 19 from P4", o != null && o.FinishPos == 4 && o.FieldSize == 19 && o.StartPos == 4, o == null ? "" : o.FinishPos + "/" + o.FieldSize + "/" + o.StartPos);
            Ok("17a. its laps (0-3, two counted, lap 1 the PB, its wall start to the ms) and its two incidents; nothing after its end line", o != null && o.Laps.Count == 4 && counted == 2 && pbs == 1 && Math.Abs(o.Laps[1].Start - (ss + 60500)) < 1 && Math.Abs(o.Laps[1].Time - 84.499) < 0.0005 && o.Incidents.Count == 2 && o.Incidents[1][1] == 2, o == null ? "" : o.Laps.Count + " laps, " + counted + " counted, " + pbs + " pb, lap 1 start off by " + (o.Laps.Count > 1 ? (o.Laps[1].Start - (ss + 60500)).ToString("0.0", Inv) + " ms, " + o.Laps[1].Time.ToString("0.000", Inv) + " s" : "-") + ", " + o.Incidents.Count + " incidents");
            Ok("17a. no started line near the leftovers: nothing is made up", Recorder.FactsFromLog(log, t0 + 3 * 3600000.0, t0 + 3 * 3600000.0 + 30000) == null);

            // b. the restart: leftover segments + that log -> the recovered session carries the result (12-04: NO RESULT)
            Recorder.RecoveryLogText = log;
            Leftovers(t0, 3);
            bool salvaged = (bool)RecCall("FinishLeftovers");
            string rid = "recovered-" + StampOf(t0);
            Dictionary<string, object> rs = SideOf(Sess, rid);
            Ok("17b. the leftovers become one recovered session; its id keeps the segments' stamp (" + rid + ")", salvaged && rs != null && StrOf(rs, "id") == rid && rs.ContainsKey("recovered") && (bool)rs["recovered"], salvaged + " / " + (rs == null ? "no sidecar" : StrOf(rs, "id")));
            Ok("17b. its sidecar has the result from the log: start 4, finish 4, field 19", IntOf(rs, "start") == 4 && IntOf(rs, "finish") == 4 && IntOf(rs, "field") == 19, IntOf(rs, "start") + "/" + IntOf(rs, "finish") + "/" + IntOf(rs, "field"));
            Ok("17b. and the car, track, type, laps (1-3) and incidents", StrOf(rs, "car") == "Toyota GR86" && StrOf(rs, "track") == "Road America" && StrOf(rs, "sessionType") == "Race" && CountOf(rs, "laps") == 3 && CountOf(rs, "incidents") == 2, StrOf(rs, "car") + " " + CountOf(rs, "laps") + " laps " + CountOf(rs, "incidents") + " inc");
            Reload();
            RaceInfo rr = SessionIndex.Get(rid);
            Ok("17b. RACES shows P4 of 19 from P4, a race (never NO RESULT)", rr != null && rr.IsRace && rr.Finish == 4 && rr.Field == 19 && rr.Start == 4, rr == null ? "missing" : rr.Finish + "/" + rr.Field);

            // c. the begun sidecar (written while the session ran) wins over the log
            double t1 = t0 + 3600000.0;
            Leftovers(t1, 3);
            RecSess open = new RecSess(); open.Id = StampOf(t1 - 1500) + "-road-atlanta"; open.StartMs = t1 - 1500; open.EndMs = t1 + 30000;
            open.Car = "Mazda MX-5 Cup"; open.Track = "Road Atlanta"; open.Config = "Full Course"; open.Type = "Race"; open.StartPos = 7; open.FinishPos = 3; open.FieldSize = 12; open.UniqueId = 4242; open.SessionNum = 2;
            RecLap ol = new RecLap(); ol.N = 1; ol.Start = t1 + 1000; ol.Time = 98.1; ol.Counted = true; ol.Resolved = true; open.Laps.Add(ol);
            open.Incidents.Add(new double[] { t1 + 5000, 2 });
            RecCall("SaveOpen", open);
            string openFile = Path.Combine(Path.Combine(Vlt, "rec"), "open-" + open.Id + ".json");
            Ok("17c. an open session's facts are on disk (rec\\open-<id>.json)", File.Exists(openFile));
            DateTime before = File.GetLastWriteTimeUtc(openFile); Thread.Sleep(30); RecCall("SaveOpen", open);
            Ok("17c. written again only when they change", File.GetLastWriteTimeUtc(openFile) == before);
            salvaged = (bool)RecCall("FinishLeftovers");
            string rid2 = "recovered-" + StampOf(t1);
            Dictionary<string, object> rs2 = SideOf(Sess, rid2);
            Ok("17c. the recovered session takes them: P3 of 12 from P7, MX-5 at Road Atlanta, its session identity, 1 lap, 1 incident", salvaged && IntOf(rs2, "finish") == 3 && IntOf(rs2, "field") == 12 && IntOf(rs2, "start") == 7 && StrOf(rs2, "car") == "Mazda MX-5 Cup" && StrOf(rs2, "config") == "Full Course" && IntOf(rs2, "uniqueId") == 4242 && CountOf(rs2, "laps") == 1 && CountOf(rs2, "incidents") == 1, rs2 == null ? "no sidecar" : IntOf(rs2, "finish") + "/" + IntOf(rs2, "field") + " " + StrOf(rs2, "car"));
            Recorder.RecoveryLogText = null;
            try { Directory.Delete(Path.Combine(Vlt, "rec"), true); } catch { }

            // d. incidents within 10 s are one clip (12-04 20:36:30 and :31 made two 32 MB clips of the same 30 s)
            List<RecInc> inc = (List<RecInc>)RecGet("incCuts");
            double at = Math.Floor(Recorder.WallMs() / 1000.0) * 1000.0 - 600000 + 200;
            RecSess m = new RecSess(); m.Id = "w32c-merge";
            RecCall("QueueIncident", m, at, 1); RecCall("QueueIncident", m, at + 4000, 1); RecCall("QueueIncident", m, at + 9000, 2); RecCall("QueueIncident", m, at + 25000, 1);
            List<RecInc> mine = inc.FindAll(delegate (RecInc x) { return x.Sess == "w32c-merge"; });
            Ok("17d. four incidents (0, +4, +9, +25 s): two clips; the first holds three (4 points) and runs to 10 s after the third", mine.Count == 2 && mine[0].Points == 4 && Math.Abs(mine[0].E - (at + 19000)) < 1 && mine[1].Points == 1, mine.Count + " clips" + (mine.Count > 0 ? ", " + mine[0].Points + " points" : ""));
            Ok("17d. the session still counts every incident", m.Incidents.Count == 4);
            RecSess cap = new RecSess(); cap.Id = "w32c-cap";
            for (int k = 0; k < 6; k++) RecCall("QueueIncident", cap, at + k * 9000.0, 1);
            List<RecInc> capped = inc.FindAll(delegate (RecInc x) { return x.Sess == "w32c-cap"; });
            Ok("17d. a chain every 9 s stops at a 60 s clip and starts the next", capped.Count == 2 && capped[0].E - capped[0].S <= 60000 && capped[0].Points == 4, capped.Count + " clips");
            inc.RemoveAll(delegate (RecInc x) { return x.Sess == "w32c-merge" || x.Sess == "w32c-cap"; });

            // e. one disk figure: the recorder's 50 GB is RACES' low space too
            Ok("17e. one figure: Recorder.MinFreeGb = the library's = 50 GB", Recorder.MinFreeGb == 50 && Recorder.LibMinFreeGb == 50);
            DiskFrom(49, 1000, true); bool low49 = Library.Storage().LowSpace;
            DiskFrom(51, 1000, true); bool low51 = Library.Storage().LowSpace;
            Ok("17e. 49 GB free of 1000 is low (15 % would have said 150); 51 GB is not", low49 && !low51);
            DiskFrom(500, 1000, true);

            // f. a race kept as segments for lack of disk: SEGMENTS · DISK on RACES until it is written
            double t2 = Math.Floor(Recorder.WallMs() / 1000.0) * 1000.0 - 5 * 3600000.0;
            RecSess held = PretendSession("w32c-disk", t2);
            typeof(Recorder).GetField("freeOverride", Any).SetValue(null, (long)(40 * Gb));
            RecCall("FinishSession", held, false);
            Library.Store sh = Library.Storage();
            Ok("17f. under 50 GB the race stays as segments and is counted (storage.segments 1)", held.DiskHeld && !File.Exists(Path.Combine(Sess, "w32c-disk.json")) && sh.Segments == 1 && Library.Json().Contains("\"segments\":1"), held.DiskHeld + " / " + sh.Segments);
            typeof(Recorder).GetField("freeOverride", Any).SetValue(null, (long)(900 * Gb));
            held.RetryAfterMs = 0; RecCall("FinishSession", held, false);
            Ok("17f. with space back it is written and the chip goes", File.Exists(Path.Combine(Sess, "w32c-disk.json")) && !held.DiskHeld && Library.Storage().Segments == 0);

            // g. the debrief's door to the recorder's own incident clip
            string cd = ClipDirOf(); Directory.CreateDirectory(cd);
            double ia = t2 + 100000; string iid = "inc-" + StampOf(ia);
            File.WriteAllBytes(Path.Combine(cd, iid + ".mp4"), new byte[2048]);
            File.WriteAllText(Path.Combine(cd, iid + ".json"), "{\"id\":\"" + iid + "\",\"kind\":\"incident\",\"points\":2,\"session\":\"w32c-disk\",\"atMs\":" + ia.ToString("0", Inv) + ",\"startMs\":" + (ia - 20000).ToString("0", Inv) + ",\"endMs\":" + (ia + 10000).ToString("0", Inv) + ",\"duration\":30}", new UTF8Encoding(false));
            Ok("17g. a moment inside the recorder's clip finds it; another session's or a later moment does not", Recorder.IncidentClipFor("w32c-disk", ia + 3000) == iid && Recorder.IncidentClipFor("w32c-disk", ia + 40000) == "" && Recorder.IncidentClipFor("other", ia) == "", Recorder.IncidentClipFor("w32c-disk", ia + 3000));
            try { File.Delete(Path.Combine(cd, iid + ".mp4")); File.Delete(Path.Combine(cd, iid + ".json")); } catch { }
            typeof(Recorder).GetField("freeOverride", Any).SetValue(null, -1L);
        }

        // W33-D: a field log for LeadLap. Lap ends (session seconds) of him and of one rival in his class; the file is named by the race start.
        static void LeadLog(string dir, double startMs, double[] mine, double[] rival, int pad)
        {
            RfData d = new RfData(); d.Id = "f" + Epoch0.AddMilliseconds(startMs).ToLocalTime().ToString("yyyyMMdd-HHmmss", Inv) + "-2";
            d.StartMs = (long)startMs; d.EndMs = (long)startMs + 900000; d.SessType = "Race"; d.SessNum = 2; d.Me = 0; d.Complete = true;
            RfCar me = new RfCar(); me.Idx = 0; me.Me = true; me.Cls = "GR86"; me.Name = "Me" + new string('x', pad); me.Num = "7";
            RfCar b = new RfCar(); b.Idx = 1; b.Cls = "GR86"; b.Name = "B"; b.Num = "2";
            double s = 0; for (int i = 0; i < mine.Length; i++) { RfLap l = new RfLap(); l.N = i + 1; l.S = s; l.E = mine[i]; s = mine[i]; me.Laps.Add(l); }
            s = 0; for (int i = 0; i < rival.Length; i++) { RfLap l = new RfLap(); l.N = i + 1; l.S = s; l.E = rival[i]; s = rival[i]; b.Laps.Add(l); }
            d.Cars.Add(me); d.Cars.Add(b);
            File.WriteAllText(Path.Combine(dir, d.Id + ".json"), d.ToJson(true, null, false), new UTF8Encoding(false));
        }
        static void RecorderEdges()
        {
            Console.WriteLine("-- 18. the recorder's edges (W33-D)");
            double wall = Math.Floor(Recorder.WallMs() / 1000.0) * 1000.0;
            string fdir = Path.Combine(Root, "field-w33d");
            try { if (Directory.Exists(fdir)) Directory.Delete(fdir, true); } catch { }
            Directory.CreateDirectory(fdir); Pack.FieldDirOverride = fdir;
            Dictionary<string, SessionIndex.LeadSeen> seen = SessionIndex.leadLaps;
            try
            {
                // a. an old race: read once and kept; the log grows (rewritten after the race), the lap is read again
                RaceInfo r = new RaceInfo(); r.Id = "w33d-old"; r.IsRace = true; r.StartMs = wall - 3 * 3600000.0; r.Sec = 600;
                LeadLog(fdir, r.StartMs, new double[] { 100, 200, 300 }, new double[] { 90, 190, 310 }, 0);
                int a1 = SessionIndex.LeadLap(r);
                Ok("18a. the lead lap of an old race is read (lap 3) and kept", a1 == 3 && seen.ContainsKey(r.Id) && seen[r.Id].File != null, a1.ToString(Inv));
                LeadLog(fdir, r.StartMs, new double[] { 100, 200, 300, 400 }, new double[] { 90, 190, 290, 410 }, 40);
                int a2 = SessionIndex.LeadLap(r);
                Ok("18a. the log grew (a longer file): the lead lap is read again (lap 4), never the frozen 3", a2 == 4, a2.ToString(Inv));
                Ok("18a. and kept again, keyed on the new length", seen.ContainsKey(r.Id) && seen[r.Id].Len == new FileInfo(seen[r.Id].File).Length && seen[r.Id].Lap == 4);

                // b. a race under 10 minutes old is read but never kept (its log may still be being written)
                RaceInfo y = new RaceInfo(); y.Id = "w33d-young"; y.IsRace = true; y.StartMs = wall - 5 * 60000.0; y.Sec = 120;
                LeadLog(fdir, y.StartMs, new double[] { 50, 100 }, new double[] { 60, 110 }, 0);
                int b1 = SessionIndex.LeadLap(y);
                Ok("18b. a race 5 minutes old: lap 1 read, held for 30 s only (no file kept, retry 30 s on)", b1 == 1 && seen.ContainsKey(y.Id) && seen[y.Id].File == null && Math.Abs(seen[y.Id].RetryAt - (Recorder.WallMs() + SessionIndex.LeadYoungRetryMs)) < 5000, b1 + " / kept " + seen.ContainsKey(y.Id));
                LeadLog(fdir, y.StartMs, new double[] { 50, 100, 150 }, new double[] { 60, 110, 140 }, 0);
                int b2 = SessionIndex.LeadLap(y);
                Ok("18b. inside the 30 s the held lap is answered (not read again)", b2 == 1, b2.ToString(Inv));
                seen[y.Id].RetryAt = 0;
                int b3 = SessionIndex.LeadLap(y);
                Ok("18b. after the 30 s it is read again (lap 1 from the longer log), and still not kept for good", b3 == 1 && seen.ContainsKey(y.Id) && seen[y.Id].File == null, b3.ToString(Inv));

                // c. no log yet: 0, kept for 60 s (no folder read on every rebuild), then read again
                RaceInfo n = new RaceInfo(); n.Id = "w33d-none"; n.IsRace = true; n.StartMs = wall - 6 * 3600000.0; n.Sec = 600;
                int c1 = SessionIndex.LeadLap(n);
                Ok("18c. no field log: 0, kept as none with a retry 60 s on", c1 == 0 && seen.ContainsKey(n.Id) && seen[n.Id].File == null && Math.Abs(seen[n.Id].RetryAt - (Recorder.WallMs() + SessionIndex.LeadRetryMs)) < 5000, c1.ToString(Inv));
                LeadLog(fdir, n.StartMs, new double[] { 100, 200 }, new double[] { 110, 190 }, 0);
                int c2 = SessionIndex.LeadLap(n);
                Ok("18c. the log arrives: inside the 60 s it is not read yet (still 0)", c2 == 0, c2.ToString(Inv));
                seen[n.Id].RetryAt = 0;
                int c3 = SessionIndex.LeadLap(n);
                Ok("18c. after the 60 s it is read: lap 1, and kept as a log", c3 == 1 && seen.ContainsKey(n.Id) && seen[n.Id].File != null, c3.ToString(Inv));
            }
            finally { Pack.FieldDirOverride = null; lock (seen) { seen.Remove("w33d-old"); seen.Remove("w33d-young"); seen.Remove("w33d-none"); } }

            // d. two incidents across the Ready edge: the second never extends a span RunIncident has already taken
            List<RecInc> inc = (List<RecInc>)RecGet("incCuts");
            double at = wall - 600000 + 200;
            RecSess m = new RecSess(); m.Id = "w33d-ready";
            RecCall("QueueIncident", m, at, 1);
            RecInc first = inc.Find(delegate (RecInc x) { return x.Sess == "w33d-ready"; });
            if (first != null) first.Ready = true;      // the pump has handed it to RunIncident
            RecCall("QueueIncident", m, at + 4000, 2);
            List<RecInc> two = inc.FindAll(delegate (RecInc x) { return x.Sess == "w33d-ready"; });
            Ok("18d. an incident 4 s after one whose clip is Ready: two clips, the first's span untouched", two.Count == 2 && Math.Abs(two[0].E - (at + 10000)) < 1 && two[0].Points == 1 && two[1].Points == 2 && Math.Abs(two[1].S - (at + 4000 - 20000)) < 1, two.Count + " clips");
            Ok("18d. before Ready the same gap joins (IncJoins)", Recorder.IncJoins(MkInc(at), at + 4000) && !Recorder.IncJoins(MkReady(at), at + 4000) && !Recorder.IncJoins(MkReady(at), at + 100));
            inc.RemoveAll(delegate (RecInc x) { return x.Sess == "w33d-ready"; });

            // e. the recovery reads every recent log file: the session in irdash.1.log, the one in irdash.log, one across the roll, irdash.log.1
            string ld = Path.Combine(Root, "logs-w33d");
            try { if (Directory.Exists(ld)) Directory.Delete(ld, true); } catch { }
            Directory.CreateDirectory(ld);
            double tA = wall - 5 * 3600000.0, tB = wall - 3 * 3600000.0, tC = wall - 4 * 3600000.0;
            string idA = StampOf(tA) + "-a", idB = StampOf(tB) + "-b", idC = StampOf(tC) + "-c";
            File.WriteAllText(Path.Combine(ld, "irdash.1.log"), string.Join("\r\n", new string[] {
                LogAt(tA, "recorder: session " + idA + " started (Toyota GR86, Road America, Race)"),
                LogAt(tA + 600000, "recorder: session " + idA + " ended (the sim closed) - P2 of 10 from P5"),
                LogAt(tC, "recorder: session " + idC + " started (Ford GT, 2017 spec, , Race)") }) + "\r\n", new UTF8Encoding(false));
            File.WriteAllText(Path.Combine(ld, "irdash.log"), string.Join("\r\n", new string[] {
                LogAt(tC + 300000, "recorder: session " + idC + " ended (the sim closed) - P7 of 12 from P9"),
                LogAt(tB, "recorder: session " + idB + " started (Mazda MX-5 Cup, Lime Rock, Race)"),
                LogAt(tB + 600000, "recorder: session " + idB + " ended (the sim closed) - P1 of 8 from P3") }) + "\r\n", new UTF8Encoding(false));
            string all = Recorder.RecoveryLogAt(Path.Combine(ld, "irdash.log"));
            RecSess fa = Recorder.FactsFromLog(all, tA + 1000, tA + 30000), fb = Recorder.FactsFromLog(all, tB + 1000, tB + 30000), fc = Recorder.FactsFromLog(all, tC + 1000, tC + 30000);
            Ok("18e. a session in irdash.1.log is found: P2 of 10 from P5", fa != null && fa.Id == idA && fa.FinishPos == 2 && fa.FieldSize == 10 && fa.StartPos == 5, fa == null ? "none" : fa.Id);
            Ok("18e. a session in irdash.log is found: P1 of 8, MX-5 at Lime Rock", fb != null && fb.Id == idB && fb.FinishPos == 1 && fb.Car == "Mazda MX-5 Cup" && fb.Track == "Lime Rock", fb == null ? "none" : fb.Id);
            Ok("18e. a session across the roll (started in irdash.1.log, ended in irdash.log): P7 of 12", fc != null && fc.Id == idC && fc.FinishPos == 7 && fc.FieldSize == 12, fc == null ? "none" : fc.Id + " P" + fc.FinishPos);
            Ok("18e. a car name with \", \" and no track (\"Ford GT, 2017 spec, , Race\"): one car, no track, a race", fc != null && fc.Car == "Ford GT, 2017 spec" && fc.Track == "" && fc.Type == "Race", fc == null ? "" : fc.Car + " | " + fc.Track + " | " + fc.Type);
            string ld2 = Path.Combine(Root, "logs-w33d-2"); try { if (Directory.Exists(ld2)) Directory.Delete(ld2, true); } catch { }
            Directory.CreateDirectory(ld2);
            File.WriteAllText(Path.Combine(ld2, "irdash.log.1"), LogAt(tA, "recorder: session " + idA + " started (Toyota GR86, Road America, Race)") + "\r\n" + LogAt(tA + 600000, "recorder: session " + idA + " ended (the sim closed) - P3 of 9 from P3") + "\r\n", new UTF8Encoding(false));
            File.WriteAllText(Path.Combine(ld2, "irdash.log"), LogAt(wall, "irdash starting on port 8199") + "\r\n", new UTF8Encoding(false));
            RecSess fd = Recorder.FactsFromLog(Recorder.RecoveryLogAt(Path.Combine(ld2, "irdash.log")), tA + 1000, tA + 30000);
            Ok("18e. a session in irdash.log.1 is found too: P3 of 9", fd != null && fd.Id == idA && fd.FinishPos == 3 && fd.FieldSize == 9, fd == null ? "none" : fd.Id);
            RecSess fe = Recorder.FactsFromLog(LogAt(tA, "recorder: session " + idA + " started (Road America, Race)"), tA + 1000, tA + 30000);
            Ok("18e. a line with a track and no car still reads (track, type)", fe != null && fe.Track == "Road America" && fe.Type == "Race" && fe.Car == "");
            try { Directory.Delete(ld, true); Directory.Delete(ld2, true); Directory.Delete(fdir, true); } catch { }
        }
        static RecInc MkInc(double at) { RecInc x = new RecInc(); x.At = at; x.S = at - 20000; x.E = at + 10000; x.Points = 1; x.Sess = "w33d-probe"; return x; }
        static RecInc MkReady(double at) { RecInc x = MkInc(at); x.Ready = true; return x; }

        static void FreeUp()
        {
            Console.WriteLine("-- 4. free up space");
            Func<string, string> shared = null;
            Action setup = delegate
            {
                Clean();
                Fix(Saved, "k0", "Race", now - 10 * Day, 1200, (long)(3 * Gb), true); PeterKeeps(Saved, "k0");
                Fix(Saved, "a0", "Race", now - 11 * Day, 1200, (long)(3 * Gb), true);      // kept by AutoKeep (no keptBy): may go once shared
                Fix(Sess, "s1", "Race", now - 9 * Day, 1200, (long)(3 * Gb), false);
                Fix(Sess, "s2", "Race", now - 8 * Day, 1200, (long)(3 * Gb), false);
                Fix(Sess, "s3", "Race", now - 7 * Day, 1200, (long)(3 * Gb), false);
                Fix(Sess, "s4", "Race", now - 6 * Day, 1200, (long)(3 * Gb), false);
                Reload(); DiskFrom(45, 1000, false);      // W32-C: 5 GB short of the one 50 GB figure
            };
            setup();
            Library.ShareState = null;
            int code; string j = D("racefree", "", out code);
            Ok("4. no hook: nothing is deleted, and it says so", code == 409 && j.Contains("cannot tell") && In(Sess, "s1") && In(Sess, "s2") && In(Saved, "k0"), j);

            string lk = Export("s1");
            shared = delegate (string id) { return id == "a0" || id == "s1" || id == "s2" || id == "k0" ? "{\"kind\":\"shared\",\"privacy\":\"private\",\"url\":\"https://youtu.be/x\"}" : id == "s3" ? "{\"kind\":\"sharing\",\"pct\":41}" : "{\"kind\":\"none\"}"; };
            Library.ShareState = shared;
            j = D("racefree", "", out code);
            Ok("4. oldest shared first, for good, until 50 GB is free (the recorder's figure): the auto-kept a0 and s1 go (\"Freed 6 GB: 2 shared races\"), s2 stays", code == 200 && j.Contains("Freed 6 GB: 2 shared races") && Gone("a0") && Gone("s1") && In(Sess, "s2"), j);
            Ok("4. not via the trash, and the Videos\\Paddock link went too", Library.TrashList().Count == 0 && !File.Exists(lk));
            Ok("4. a shared race Peter kept by a press, a sharing one and an unshared one stay", In(Saved, "k0") && In(Sess, "s3") && In(Sess, "s4"));

            setup();
            Library.ShareState = delegate (string id) { return id == "s1" || id == "s2" || id == "s3" ? "{\"kind\":\"shared\"}" : "{\"kind\":\"none\"}"; };
            Library.FreeResult fr = Library.FreeUpSpace();
            Ok("4. three shared: oldest first, it stops at 50 GB free (s1, s2 gone; s3 stays)", fr.Count == 2 && Gone("s1") && Gone("s2") && In(Sess, "s3"), fr.Say);
            setup(); DiskFrom(60, 1000, false);
            fr = Library.FreeUpSpace();
            Ok("4. already 60 GB free: nothing deleted", fr.Count == 0 && In(Sess, "s1"), fr.Say);
            Library.ShareState = null;
            DiskFrom(500, 1000, true);
        }

        static void StorageMaths()
        {
            Console.WriteLine("-- 5. storage maths");
            Clean();
            Fix(Sess, "a", "Race", now - 3 * Day, 1200, (long)(2 * Gb), false);
            Fix(Saved, "b", "Race", now - 2 * Day, 1200, (long)(4 * Gb), true);
            Fix(Sess, "c", "Practice", now - 1 * Day, 1200, (long)(1 * Gb), false);
            TrashFix("t", "Practice", now - Day, (long)(0.5 * Gb));
            Reload(); DiskFrom(60, 200, true);
            Library.Store st = Library.Storage();
            Ok("5. used = the listed sessions (7 GB)", st.Used == (long)(7 * Gb), (st.Used / Gb) + "");
            Ok("5. free and the volume from the disk (60 / 200 GB)", st.Free == (long)(60 * Gb) && st.Total == (long)(200 * Gb));
            Ok("5. trash = 0.5 GB", st.Trash == (long)(0.5 * Gb));
            Ok("5. moreRaces = free / the average race (60 / 3 = 20)", st.MoreRaces == 20, st.MoreRaces + "");
            Ok("5. W32-C: 60 GB free is not low (the one figure is 50 GB, not 15 % of the volume)", !st.LowSpace);
            DiskFrom(14, 100, true); st = Library.Storage();
            Ok("5. 14 GB free is low; moreRaces 4", st.LowSpace && st.MoreRaces == 4, st.MoreRaces + "");
            Ok("5. /api/library storage: usedGb 7, freeGb 14, trashGb 1 (0.5 rounds up), moreRaces 4, lowSpace true (+ W1-4: freeUp when low)", Library.Json().StartsWith("{\"storage\":{\"usedGb\":7,\"freeGb\":14,\"trashGb\":1,\"moreRaces\":4,\"lowSpace\":true,\"segments\":0,\"freeUp\":{"), Library.Json().Substring(0, 140));
            Clean(); DiskFrom(12, 100, true); st = Library.Storage();
            Ok("5. no race yet: the average is 1.2 GB (12 / 1.2 = 10)", st.MoreRaces == 10, st.MoreRaces + "");
            DiskFrom(500, 1000, true);
        }

        static void Contract()
        {
            Console.WriteLine("-- 6. the JSON contract");
            Three();
            Library.TrashResult t = Library.Trash(new string[] { "q-lone" });
            Dictionary<string, object> d = Parse(Library.Json());
            Ok("6. /api/library parses", d != null);
            if (d == null) return;
            Ok("6. top level: storage, youtube, races, trash", Missing(d, "storage,youtube,races,trash") == "", Missing(d, "storage,youtube,races,trash"));
            Ok("6. storage names", Missing(d["storage"] as Dictionary<string, object>, "usedGb,freeGb,trashGb,moreRaces,lowSpace") == "");
            Dictionary<string, object> yt = d["youtube"] as Dictionary<string, object>;
            Ok("6. youtube default: signedIn false, privacy private, template 1", yt != null && Missing(yt, "signedIn,privacy,template") == "" && (bool)yt["signedIn"] == false && (string)yt["privacy"] == "private" && Convert.ToInt32(yt["template"]) == 1);
            object[] races = d["races"] as object[];
            Ok("6. two races listed (the third is in the trash)", races != null && races.Length == 2);
            Dictionary<string, object> r = null; foreach (object o in races) { Dictionary<string, object> x = o as Dictionary<string, object>; if ((string)x["id"] == "r-race") r = x; }
            string names = "id,track,config,car,type,isRace,startMs,sec,laps,counted,best,bestLap,mb,kept,thumb,state,markers";
            Ok("6. every race name in the contract", r != null && Missing(r, names) == "", r == null ? "no r-race" : Missing(r, names));
            Ok("6. values: isRace, kept, sec 600, laps 4, counted 2, best 93.832, bestLap 4, mb 1126, thumb false", r != null && (bool)r["isRace"] && (bool)r["kept"] && Convert.ToInt32(r["sec"]) == 600 && Convert.ToInt32(r["laps"]) == 4 && Convert.ToInt32(r["counted"]) == 2 && Math.Abs(Convert.ToDouble(r["best"]) - 93.832) < 1e-6 && Convert.ToInt32(r["bestLap"]) == 4 && Convert.ToInt32(r["mb"]) == 1126 && !(bool)r["thumb"]);
            // P2 (findings-live-2 item 7): the quickest timed lap, clean or not, beside best (RACES shows it NOT CLEAN when best is 0)
            Ok("6. P2 fastest beside best: a timed lap no slower than the best clean one", r != null && r.ContainsKey("fastest") && Convert.ToDouble(r["fastest"]) > 0 && Convert.ToDouble(r["fastest"]) <= Convert.ToDouble(r["best"]) + 1e-6, r == null || !r.ContainsKey("fastest") ? "no fastest" : Convert.ToString(r["fastest"]));
            Dictionary<string, object> st = r == null ? null : r["state"] as Dictionary<string, object>;
            Ok("6. state with no hook: {\"kind\":\"none\"}", st != null && (string)st["kind"] == "none");
            object[] mk = r == null ? null : r["markers"] as object[];
            Ok("6. markers have sec, kind, label", mk != null && mk.Length == 5 && Missing(mk[0] as Dictionary<string, object>, "sec,kind,label") == "" && (string)((Dictionary<string, object>)mk[3])["label"] == "BEST LAP 1:33.832 \u00B7 L4");
            object[] tr = d["trash"] as object[];
            Ok("6. trash names: id, track, car, type, startMs, mb, deletedMs, daysLeft", tr != null && tr.Length == 1 && Missing(tr[0] as Dictionary<string, object>, "id,track,car,type,startMs,mb,deletedMs,daysLeft") == "");

            Library.ShareState = delegate (string id) { return id == "r-race" ? "{\"kind\":\"sharing\",\"pct\":41}" : null; };
            Library.YouTubeJson = delegate { return "{\"signedIn\":true,\"privacy\":\"public\",\"template\":3}"; };
            string j = Library.Json();
            Ok("6. the hooks pass through: state and youtube", j.Contains("\"state\":{\"kind\":\"sharing\",\"pct\":41}") && j.Contains("\"youtube\":{\"signedIn\":true,\"privacy\":\"public\",\"template\":3}") && j.Contains("\"id\":\"p-prac\"") && Regex.IsMatch(j, "\"id\":\"p-prac\"[^}]*\"state\":\\{\"kind\":\"none\"\\}"));
            Library.ShareState = null; Library.YouTubeJson = null;

            Dictionary<string, object> dk = Parse(Library.DeckJson());
            Ok("6. DeckJson parses: freeGb, storage, races", dk != null && Missing(dk, "freeGb,storage,races") == "" && !dk.ContainsKey("trash"));
            object[] dr = dk == null ? null : dk["races"] as object[];
            Dictionary<string, object> d0 = dr != null && dr.Length > 0 ? dr[0] as Dictionary<string, object> : null;
            string dnames = "id,track,car,type,isRace,startMs,sec,laps,best,mb,kept,thumb,state,min,saved";
            Ok("6. DeckJson races: the card's names plus min and saved, no markers", d0 != null && Missing(d0, dnames) == "" && !d0.ContainsKey("markers"), d0 == null ? "none" : Missing(d0, dnames));
            Clean();
            for (int i = 0; i < 45; i++) Fix(Sess, "m" + i.ToString("00"), "Race", now - (i + 1) * 3600000.0, 600, 1000, false);
            Reload();
            dk = Parse(Library.DeckJson());
            Ok("6. DeckJson: the 40 newest", dk != null && ((object[])dk["races"]).Length == 40 && (string)((Dictionary<string, object>)((object[])dk["races"])[0])["id"] == "m00");

            Ok("6. the four commands wait for the session to end (Gate.GuardedDo)", Gate.IsGuardedDo("racetrash", "x") && Gate.IsGuardedDo("raceundo", "b") && Gate.IsGuardedDo("raceempty", "") && Gate.IsGuardedDo("racefree", "") && Gate.IsGuardedDo("racedelete", "x"));
            Ok("6. /api/library and /api/library/thumb are read-only (no header needed); /api/do still needs it", !Gate.ChangesState("GET", "/api/library") && !Gate.ChangesState("GET", "/api/library/thumb") && Gate.ChangesState("GET", "/api/do"));
            Ok("6. Library handles racetrash, raceundo, raceempty, racefree (+ W1-4: raceshare, ytsignin, ytprivacy, yttemplate), not racedelete or recsave", Library.Handles("racetrash") && Library.Handles("raceundo") && Library.Handles("raceempty") && Library.Handles("racefree") && Library.Handles("raceshare") && Library.Handles("ytsignin") && Library.Handles("ytprivacy") && Library.Handles("yttemplate") && !Library.Handles("racedelete") && !Library.Handles("recsave"));

            // EMPTY NOW: a job on the Jobs queue
            Three(); Library.Trash(new string[] { "p-prac", "q-lone" });
            int code; j = D("raceempty", "", out code);
            Ok("6. raceempty: \"Emptying the trash\", then the trash is empty", code == 200 && j.Contains("Emptying the trash") && Wait(delegate { return Library.TrashList().Count == 0; }, 5000) && Gone("p-prac") && Gone("q-lone"), j);
            j = D("raceempty", "", out code);
            Ok("6. raceempty again: \"The trash is already empty\"", code == 409 && j.Contains("already empty"), j);
        }

        // W3-3: where he started and finished. A pretend iRacing session info: he is CarIdx 4, gridded 9th (QualifyResultsInfo is 0-based),
        // 19 cars in the race results, he finished 3rd.
        static string PosYaml(bool withQualify, int finish)
        {
            StringBuilder y = new StringBuilder("---\nWeekendInfo:\n TrackName: roadatlanta full\nDriverInfo:\n DriverCarIdx: 4\n Drivers:\n - CarIdx: 0\n   UserName: Pace Car\n");
            y.Append("SessionInfo:\n Sessions:\n - SessionNum: 0\n   SessionType: Practice\n   ResultsPositions:\n   - Position: 1\n     ClassPosition: 0\n     CarIdx: 4\n     LapsComplete: 9\n   ResultsFastestLap:\n   - CarIdx: 4\n");
            y.Append(" - SessionNum: 2\n   SessionType: Race\n   SessionName: RACE\n   ResultsPositions:\n");
            for (int i = 0; i < 19; i++) { int idx = i == finish - 1 ? 4 : 10 + i; y.Append("   - Position: " + (i + 1) + "\n     ClassPosition: " + i + "\n     CarIdx: " + idx + "\n     Lap: 12\n     LapsComplete: 12\n"); }
            y.Append("   ResultsFastestLap:\n   - CarIdx: 12\n     FastestLap: 5\n");
            if (withQualify)
            {
                y.Append("QualifyResultsInfo:\n Results:\n");
                for (int i = 0; i < 19; i++) { int idx = i == 8 ? 4 : 30 + i; y.Append(" - Position: " + i + "\n   ClassPosition: " + i + "\n   CarIdx: " + idx + "\n   FastestLap: 2\n   FastestTime: 93.5\n"); }
            }
            y.Append("SplitTimeInfo:\n Sectors:\n - SectorNum: 0\n   SectorStartPct: 0.000000\n...\n");
            return y.ToString();
        }

        // 40 cars in two classes (odd CarIdx GT3 = class 1, even GT4 = class 2) and the pace car; he is CarIdx 4 (GT4), 31st overall at the
        // finish (15th of the 20 GT4s) and 3rd overall on the grid (2nd GT4)
        static string MultiYaml()
        {
            StringBuilder y = new StringBuilder("---\nDriverInfo:\n DriverCarIdx: 4\n Drivers:\n - CarIdx: 0\n   UserName: Pace Car\n   CarClassID: 11\n   CarIsPaceCar: 1\n");
            for (int i = 1; i <= 40; i++) y.Append(" - CarIdx: " + i + "\n   UserName: Driver " + i + "\n   CarClassID: " + (i % 2 == 0 ? 2 : 1) + "\n   CarIsPaceCar: 0\n   IsSpectator: 0\n");
            Func<int, List<int>> order = delegate (int at) { List<int> o = new List<int>(); for (int i = 1; i <= 40; i++) if (i != 4) o.Add(i); o.Insert(at, 4); return o; };
            Func<List<int>, int, string> rows = delegate (List<int> o, int baseP)
            {
                StringBuilder b = new StringBuilder(); int c1 = 0, c2 = 0;
                for (int k = 0; k < o.Count; k++) { int cp = o[k] % 2 == 0 ? c2++ : c1++; b.Append("   - Position: " + (k + baseP) + "\n     ClassPosition: " + cp + "\n     CarIdx: " + o[k] + "\n     LapsComplete: 12\n"); }
                return b.ToString();
            };
            y.Append("SessionInfo:\n Sessions:\n - SessionNum: 2\n   SessionType: Race\n   ResultsPositions:\n").Append(rows(order(30), 1)).Append("   ResultsFastestLap:\n   - CarIdx: 1\n");
            y.Append("QualifyResultsInfo:\n Results:\n").Append(rows(order(2), 0).Replace("\n   ", "\n ").Replace("   - Position", " - Position"));
            return y.Append("...\n").ToString();
        }

        static void Positions()
        {
            Console.WriteLine("-- 10. start and finish (W3-3)");
            string y = PosYaml(true, 3);
            int pos, field; RacePlace.Results(y, 2, 4, out pos, out field);
            Ok("10. RacePlace: the race session's results: P3 of 19 for CarIdx 4", pos == 3 && field == 19, pos + " of " + field);
            Ok("10. RacePlace: DriverCarIdx is read (4), the grid from QualifyResultsInfo is 9 (0-based 8)", RacePlace.DriverIdx(y) == 4 && RacePlace.Grid(y, 4) == 9, RacePlace.DriverIdx(y) + " / " + RacePlace.Grid(y, 4));
            RacePlace.Results(y, 0, 4, out pos, out field);
            Ok("10. RacePlace: the practice session is its own (P1 of 1)", pos == 1 && field == 1);
            RecSess live = new RecSess(); live.Type = "Race"; live.SessionNum = 2;
            RacePlace.Update(live, PosYaml(false, 7));
            Ok("10. a race without a qualifying result: no start (0, never the place after lap 1), the finish so far P7 of 19", live.StartPos == 0 && live.FinishPos == 7 && live.FieldSize == 19, live.StartPos + "/" + live.FinishPos);
            RacePlace.Update(live, PosYaml(false, 3));
            Ok("10. later results move the finish (P3); still no start", live.StartPos == 0 && live.FinishPos == 3, live.StartPos + "/" + live.FinishPos);
            RacePlace.Update(live, PosYaml(true, 3));
            Ok("10. once the grid is published it is the start (P9)", live.StartPos == 9 && live.FinishPos == 3);
            // more than one class: his class's place and field ("P15 of 20" in GT4, not "P31 of 40" overall), the grid in his class
            string mc = MultiYaml();
            RacePlace.Results(mc, 2, 4, out pos, out field);
            Ok("10. multiclass: his class place and his class's field (P15 of 20, not P31 of 40)", pos == 15 && field == 20, pos + " of " + field);
            Ok("10. multiclass: the grid in his class (2nd of the GT4s, 3rd overall)", RacePlace.Grid(mc, 4) == 2, RacePlace.Grid(mc, 4) + "");
            Ok("10. one class: the overall place (the pace car is not a class)", RacePlace.Classes(y).Count >= 1 && RacePlace.Grid(y, 4) == 9);
            RecSess prac = new RecSess(); prac.Type = "Practice"; prac.SessionNum = 0;
            RacePlace.Update(prac, y);
            Ok("10. a practice gets no positions (0 = not a race)", prac.StartPos == 0 && prac.FinishPos == 0);
            RecSess none = new RecSess(); none.Type = "Race"; none.SessionNum = 2;
            RacePlace.Update(none, y.Replace(" DriverCarIdx: 4\n", ""));
            Ok("10. no DriverCarIdx: nothing guessed", none.StartPos == 0 && none.FinishPos == 0);

            Clean();
            Fix(Sess, "r-pos", "Race", now - 2 * 3600000, 1500, 1000, false, RaceLaps(), "", now - 2 * 3600000);
            Patch(Sess, "r-pos", "\"recovered\":", "\"start\":9,\"finish\":3,\"field\":19,\"recovered\":");
            Fix(Sess, "r-old", "Race", now - 3 * 3600000, 1500, 1000, false);
            Reload();
            RaceInfo r = SessionIndex.Get("r-pos"), o = SessionIndex.Get("r-old");
            Ok("10. a sidecar with start/finish/field -> the race carries them (9, 3, 19)", r != null && r.Start == 9 && r.Finish == 3 && r.Field == 19, r == null ? "none" : r.Start + "," + r.Finish + "," + r.Field);
            Ok("10. an old sidecar without them -> 0, 0, 0", o != null && o.Start == 0 && o.Finish == 0 && o.Field == 0);
            Dictionary<string, object> d = Parse(Library.Json());
            Dictionary<string, object> jr = null, jo = null;
            foreach (object x in (object[])d["races"]) { Dictionary<string, object> xx = x as Dictionary<string, object>; if ((string)xx["id"] == "r-pos") jr = xx; if ((string)xx["id"] == "r-old") jo = xx; }
            Ok("10. /api/library races carry start, finish, field", jr != null && Convert.ToInt32(jr["start"]) == 9 && Convert.ToInt32(jr["finish"]) == 3 && Convert.ToInt32(jr["field"]) == 19 && jo != null && Convert.ToInt32(jo["finish"]) == 0 && Convert.ToInt32(jo["start"]) == 0);
            Facts f = (Facts)typeof(Library).GetMethod("FactsOf", Any).Invoke(null, new object[] { r });
            Facts fo = (Facts)typeof(Library).GetMethod("FactsOf", Any).Invoke(null, new object[] { o });
            Ok("10. the title facts carry them (Finish 3, Start 9; the old one 0)", f.Finish == 3 && f.Start == 9 && fo.Finish == 0 && fo.Start == 0);
            string t2 = Cuts.Title(2, f);
            Ok("10. a YouTube title (template 2) says P3 from P9", t2.StartsWith("P3 from P9"), t2);
            RecSess rs = Recorder.LibFind("r-pos");
            string sj = (string)typeof(Recorder).GetMethod("SessJson", Any).Invoke(null, new object[] { rs });
            Ok("10. the recorder writes them back (SessJson)", sj.Contains("\"start\":9,\"finish\":3,\"field\":19"));
            RecSess ro = Recorder.LibFind("r-old");
            string so = (string)typeof(Recorder).GetMethod("SessJson", Any).Invoke(null, new object[] { ro });
            Ok("10. an old one is written with 0 (unknown), never a made-up place", so.Contains("\"start\":0,\"finish\":0,\"field\":0"));
        }

        // H1: the RACES card leads with the result: incidents, the PB of the car at the track (and whether this race set it), the vault's
        // place and iRating change for a race whose session info gave none
        static void Results()
        {
            Console.WriteLine("-- 11. the result on the card (H1)");
            Clean();
            double t0 = now - 5 * Day;
            Fix(Sess, "h-old", "Practice", t0, 900, 1000, false, Lap(1, 5, 100, false, false) + "," + Lap(2, 105, 93.0, true, false), "", t0);
            Fix(Sess, "h-race", "Race", t0 + Day, 1500, 1000, false, RaceLaps(), "{\"offset\":150.000,\"count\":2},{\"offset\":420.000,\"count\":1}", t0 + Day);
            Fix(Sess, "h-pb", "Race", t0 + 2 * Day, 1500, 1000, false, Lap(1, 10, 100, false, false) + "," + Lap(2, 110, 92.5, true, false), "", t0 + 2 * Day);
            Fix(Sess, "h-noinc", "Race", t0 + 3 * Day, 1500, 1000, false, RaceLaps(), "", t0 + 3 * Day);
            Patch(Sess, "h-noinc", ",\"incidents\":[]", "");
            // the vault's reading of h-pb's telemetry file (it starts 4 min after the video): P4 of 22, an official race worth +18.4
            List<VSession> vs = (List<VSession>)typeof(Vault).GetField("sessions", Any).GetValue(null);
            VSession v = new VSession(); v.Name = "h-pb.ibt"; v.Track = "Road Atlanta"; v.Type = "Race"; v.StartMs = (long)(t0 + 2 * Day + 240000);
            v.Finished = true; v.Pos = 4; v.Field = 22; v.Official = true; v.IrDelta = 18.4;
            lock (typeof(Vault).GetField("gate", Any).GetValue(null)) vs.Add(v);
            Reload();
            Dictionary<string, object> d = Parse(Library.Json());
            Dictionary<string, Dictionary<string, object>> by = new Dictionary<string, Dictionary<string, object>>();
            foreach (object x in (object[])d["races"]) { Dictionary<string, object> xx = x as Dictionary<string, object>; by[(string)xx["id"]] = xx; }
            Func<string, string, string> J = delegate (string id, string k) { object o; return by.ContainsKey(id) && by[id].TryGetValue(k, out o) ? (o == null ? "null" : Convert.ToString(o, Inv)) : "(missing)"; };
            Ok("11. incidents are the points of the race (2x + 1x = 3)", J("h-race", "inc") == "3", J("h-race", "inc"));
            Ok("11. a race with no incident says 0", J("h-pb", "inc") == "0", J("h-pb", "inc"));
            Ok("11. a sidecar from before incidents were kept says null (not 0)", J("h-noinc", "inc") == "null", J("h-noinc", "inc"));
            Ok("11. the PB of the car at the track is the quickest lap of all its sessions (92.500)", J("h-race", "pb") == "92.500" && J("h-old", "pb") == "92.500", J("h-race", "pb") + " / " + J("h-old", "pb"));
            Ok("11. a race slower than an earlier session did not set a PB", J("h-race", "pbNew") == "False", J("h-race", "pbNew"));
            Ok("11. the race with 92.500 set a new PB", J("h-pb", "pbNew") == "True", J("h-pb", "pbNew"));
            Ok("11. W27-B: an earlier session a later one beat did not set the PB (no PB chip)", J("h-old", "pbNew") == "False", J("h-old", "pbNew"));
            Ok("11. the vault fills the place the session info lacked: P4 of 22", J("h-pb", "finish") == "4" && J("h-pb", "field") == "22", J("h-pb", "finish") + " of " + J("h-pb", "field"));
            Ok("11. and the iRating change, rounded (+18)", J("h-pb", "ir") == "18", J("h-pb", "ir"));
            Ok("11. no vault row: no iRating change (null), no place", J("h-race", "ir") == "null" && J("h-race", "finish") == "0", J("h-race", "ir") + " " + J("h-race", "finish"));
            Ok("11. a practice never gets an iRating change", J("h-old", "ir") == "null", J("h-old", "ir"));
            lock (typeof(Vault).GetField("gate", Any).GetValue(null)) vs.Remove(v);
        }

        static void Thumbnails()
        {
            Console.WriteLine("-- 7. thumbnails");
            Three();
            Ok("7. before: no thumbnail, /api/library/thumb would 404", Library.Thumb("r-race", "600") == null && !Library.HasThumb("r-race"));
            List<string> order = new List<string>();
            sessionOn = false;
            Library.AfterThumb = delegate (string id) { lock (order) { order.Add(id); if (order.Count == 1) sessionOn = true; } };   // a session starts after the first one
            Library.QueueThumbs();
            bool first = Wait(delegate { lock (order) return order.Count >= 1; }, 15000);
            Thread.Sleep(1500);
            Ok("7. the first (newest) thumbnail is made", first && order.Count >= 1 && order[0] == "p-prac" && Library.HasThumb("p-prac"), string.Join(",", order.ToArray()));
            Ok("7. a session started: the job yields, the others wait", order.Count == 1 && !Library.HasThumb("q-lone") && !Library.HasThumb("r-race") && Jobs.Status().Contains("\"name\":\"race thumbnails\""), string.Join(",", order.ToArray()));
            sessionOn = false;
            bool all = Wait(delegate { return Library.HasThumb("q-lone") && Library.HasThumb("r-race"); }, 15000);
            Library.AfterThumb = null;
            Ok("7. after the session: every race has race-<id>.jpg and race-<id>-144.jpg", all && File.Exists(Path.Combine(Thumbs, "race-r-race.jpg")) && File.Exists(Path.Combine(Thumbs, "race-r-race-144.jpg")));
            Ok("7. newest first: p-prac, q-lone, r-race", string.Join(",", order.ToArray()) == "p-prac,q-lone,r-race", string.Join(",", order.ToArray()));
            byte[] big = Library.Thumb("r-race", "600"), small = Library.Thumb("r-race", "144");
            Ok("7. /api/library/thumb serves JPEGs (w=600 and w=144)", big != null && small != null && big.Length > 2 && big[0] == 0xFF && big[1] == 0xD8 && small[0] == 0xFF);
            Ok("7. no leftover .part files", Directory.GetFiles(Thumbs, "*.part.jpg").Length == 0);
            Ok("7. a bad id is refused", Library.Thumb("..\\x", "600") == null);
            Ok("7. /api/library says thumb:true", Library.Json().Contains("\"thumb\":true"));
        }

        // the review's findings (W1-1 review, 14 items), each as behaviour
        static void Review()
        {
            Console.WriteLine("-- 8. review findings");
            int code; string j;

            // 1 + 2: an unknown type, a recovered session and one being uploaded are never aged or taken by the floor
            Clean(); DiskFrom(500, 1000, true);
            Fix(Sess, "u15", "", now - 15 * Day, 600, (long)(1 * Gb), false);
            Fix(Sess, "rec15", "Practice", now - 15 * Day, 600, (long)(1 * Gb), false); Patch(Sess, "rec15", "\"recovered\":false", "\"recovered\":true");
            Fix(Sess, "sh15", "Practice", now - 15 * Day, 600, (long)(1 * Gb), false);
            Fix(Sess, "qq15", "Qualify", now - 15 * Day, 600, (long)(1 * Gb), false);
            Fix(Sess, "p15", "Practice", now - 15 * Day, 600, (long)(1 * Gb), false);
            Reload();
            Library.ShareState = delegate (string id) { return id == "sh15" ? "{\"kind\":\"sharing\",\"pct\":12}" : id == "qq15" ? "{\"kind\":\"queued\"}" : "{\"kind\":\"none\"}"; };
            Library.Tidy();
            Ok("8.1 a 15-day-old session of unknown type is not aged (it may be a race)", In(Sess, "u15"));
            Ok("8.1 a 15-day-old recovered session is not aged", In(Sess, "rec15"));
            Ok("8.2 a 15-day-old practice being uploaded (sharing) and a queued qualifying stay", In(Sess, "sh15") && In(Sess, "qq15"));
            Ok("8.1 the plain 15-day-old practice still goes to the trash", In(Trash, "p15"));
            Clean();
            Fix(Sess, "u5", "", now - 9 * Day, 600, (long)(8 * Gb), false);
            Fix(Sess, "rec5", "Practice", now - 8 * Day, 600, (long)(8 * Gb), false); Patch(Sess, "rec5", "\"recovered\":false", "\"recovered\":true");
            Fix(Sess, "up5", "Practice", now - 7 * Day, 600, (long)(8 * Gb), false);
            Fix(Sess, "p5", "Practice", now - 3 * Day, 600, (long)(8 * Gb), false);
            Reload(); DiskFrom(40, 1000, false);
            Library.ShareState = delegate (string id) { return id == "up5" ? "{\"kind\":\"sharing\"}" : "{\"kind\":\"none\"}"; };
            Library.Tidy();
            Ok("8.1/8.2 the floor takes the plain practice (p5) and never the unknown, recovered or uploading ones", Gone("p5") && In(Sess, "u5") && In(Sess, "rec5") && In(Sess, "up5"));
            Library.ShareState = null; DiskFrom(500, 1000, true);

            // 3: kept = Peter pressed KEEP; AutoKeep / Backfill = "auto"
            Clean();
            Fix(Saved, "a1", "Race", now - 2 * Day, 1200, 3000, true);
            Fix(Sess, "n1", "Race", now - 1 * Day, 1200, 3000, false);
            Reload();
            Ok("8.3 a race in saved\\ without keptBy (AutoKeep) is not \"kept\"", SessionIndex.Get("a1") != null && !SessionIndex.Get("a1").Kept && SessionIndex.Get("a1").Saved);
            string st = Recorder.Save("a1");
            Ok("8.3 a KEEP press on it (Save(id), the recsave path) makes it Peter's: keptBy peter in the sidecar", st == "SAVED" && File.ReadAllText(Path.Combine(Saved, "a1.json")).Contains("\"keptBy\":\"peter\"") && SessionIndex.Get("a1").Kept, st);
            st = Recorder.Save("n1", false);
            Ok("8.3 the automatic Save(id, false) (Backfill) keeps it as \"auto\"", st == "SAVED" && In(Saved, "n1") && File.ReadAllText(Path.Combine(Saved, "n1.json")).Contains("\"keptBy\":\"auto\"") && !SessionIndex.Get("n1").Kept, st);
            st = Recorder.Save("n1");
            Ok("8.3 then a press makes it Peter's", st == "SAVED" && File.ReadAllText(Path.Combine(Saved, "n1.json")).Contains("\"keptBy\":\"peter\""), st);
            Reload();
            Ok("8.3 keptBy survives a reload", SessionIndex.Get("n1").Kept && SessionIndex.Get("a1").Kept);

            // 4: the trash note cannot be written -> the files go back; an item with no note is never emptied by itself
            Three();
            Library.TestNoteFails = true;
            j = D("racetrash", "p-prac", out code);
            Library.TestNoteFails = false;
            Ok("8.4 no trash note: refused, the files are back in sessions\\", code == 409 && j.Contains("Not deleted") && In(Sess, "p-prac") && !File.Exists(Path.Combine(Trash, "p-prac.mp4")) && !File.Exists(Path.Combine(Trash, "p-prac.json")) && SessionIndex.Get("p-prac") != null, j);
            Clean();
            Fix(Trash, "nn", "Practice", now - 30 * Day, 600, 1000, false, Lap(1, 5, 100, false, false), "", now - 30 * Day);
            long fb; Library.Empty(false, out fb);
            RaceInfo nn = null; foreach (RaceInfo x in Library.TrashList()) if (x.Id == "nn") nn = x;
            Ok("8.4 a trash item without its note (sidecar 30 days old) is not emptied by itself, shows 14 days", In(Trash, "nn") && nn != null && nn.NoNote && Library.DaysLeft(nn) == 14);
            Library.Empty(true, out fb);
            Ok("8.4 EMPTY NOW does delete it", Gone("nn"));

            // 5: a stale list (a session of another vault in the list) is never moved or deleted; undo across a vault switch is refused
            Three();
            string other = Path.Combine(Root, @"other\sessions");
            Fix(other, "stale1", "Race", now - 20 * Day, 1200, (long)(3 * Gb), false);
            RecSess stale = Recorder.LibRead(Path.Combine(other, "stale1.json")); Recorder.LibPut(stale); SessionIndex.Forget();
            Library.TrashResult tr = Library.Trash(new string[] { "stale1" });
            Ok("8.5 trash refuses a file outside the active vault", tr.Count == 0 && tr.Why == "NOT HERE" && In(other, "stale1"), tr.Why);
            Library.ShareState = delegate (string id) { return id == "stale1" ? "{\"kind\":\"shared\"}" : "{\"kind\":\"none\"}"; };
            DiskFrom(1, 100, true);
            Library.FreeResult fr = Library.FreeUpSpace();
            Ok("8.5 free up space leaves a shared race outside the active vault alone", fr.Count == 0 && In(other, "stale1"), fr.Say);
            Library.ShareState = null; DiskFrom(500, 1000, true);
            Reload();
            tr = Library.Trash(new string[] { "p-prac" });
            Vault.Root = Path.Combine(Root, "vault2");
            int un; string uw = Library.Undo(tr.Batch, out un);
            Vault.Root = null;
            Ok("8.5 undo after the vault switched is refused; the race stays in its trash", un == 0 && uw == "Nothing to undo" && In(Trash, "p-prac"), uw);
            Reload();

            // 6: the same press twice: the same JSON answer (not "Nothing to delete"), also for a repeat the server's guard dropped
            Three();
            now += 2500;
            int c1, c2, c3;
            string j1 = Library.Do("racetrash", "p-prac", out c1), j2 = Library.Do("racetrash", "p-prac", out c2), j3 = Library.Recent("racetrash", "p-prac", out c3);
            Ok("8.6 a doubled press gets the first answer again", j1 == j2 && j1 == j3 && c1 == 200 && c2 == 200 && c3 == 200 && j1.Contains("Deleted 1 race"), j2);
            now += 2500;
            j = Library.Do("racetrash", "p-prac", out code);
            Ok("8.6 a new press 2.5 s later is a new press", code == 409 && j.Contains("Nothing to delete"), j);
            Ok("8.6 irdash answers a dropped repeat with Library.Recent", File.Exists(Path.Combine(Root, "..\\..\\dash\\src\\irdash.cs")) ? File.ReadAllText(Path.Combine(Root, "..\\..\\dash\\src\\irdash.cs")).Contains("Library.Handles(dc) ? Library.Recent(dc, da, out rc)") : false);

            // 7 + 8: a partial batch says what was not deleted; a file in use says "Try again in a minute"
            Three();
            RecSess open = new RecSess(); open.Id = "q-lone"; SetOpen(open);
            j = D("racetrash", "q-lone|p-prac", out code);
            SetOpen(null);
            Ok("8.7 \"Deleted 1 race. 1 not deleted: it is still being recorded\"", code == 200 && j.Contains("Deleted 1 race. 1 not deleted: it is still being recorded"), j);
            using (FileStream hold = new FileStream(Path.Combine(Saved, "r-race.mp4"), FileMode.Open, FileAccess.Read, FileShare.None))
                j = D("racetrash", "r-race", out code);
            Ok("8.8 a file held open: \"It is in use. Try again in a minute\"", code == 409 && j.Contains("it is in use. Try again in a minute") && In(Saved, "r-race"), j);

            // 9: undo whose sidecar cannot move back: the video goes back into the trash too (never an orphan)
            Three();
            tr = Library.Trash(new string[] { "p-prac" });
            Library.TestUndoJsonFails = true;
            uw = Library.Undo(tr.Batch, out un);
            Library.TestUndoJsonFails = false;
            Ok("8.9 undo with a stuck sidecar: the video stays in the trash with it", uw == "Nothing to undo" && In(Trash, "p-prac") && !File.Exists(Path.Combine(Sess, "p-prac.mp4")) && File.Exists(Path.Combine(Trash, "p-prac.trash")), uw);

            // 10: the deck's list in a session: no markers and no telemetry (light), trash from file sizes
            Three(); SessionIndex.Forget();
            List<RaceInfo> light = SessionIndex.All(true);
            RaceInfo lr = null; foreach (RaceInfo x in light) if (x.Id == "r-race") lr = x;
            Ok("8.10 the light list has no markers but the sidecar's best lap", lr != null && lr.Markers.Count == 0 && Math.Abs(lr.Best - 93.832) < 1e-6);
            Ok("8.10 after a change the full list is rebuilt (markers back)", SessionIndex.Get("r-race").Markers.Count == 5);

            // 12: under 1 GB the trash is said in MB
            Three(); Library.Trash(new string[] { "p-prac" });
            j = D("raceempty", "", out code);
            Ok("8.12 \"Emptying the trash: 614 MB\"", j.Contains("Emptying the trash: 614 MB"), j);
            Wait(delegate { return Library.TrashList().Count == 0; }, 5000);

            // 14: RetainSessions outside the sandbox (testOn false) deletes nothing by count or budget
            Clean();
            for (int i = 0; i < 5; i++) Fix(Sess, "keep" + i, "Practice", now - (i + 1) * 3600000.0, 600, (long)(2 * Gb), false);
            Reload();
            FieldInfo ks = typeof(Recorder).GetField("keepSessions", Any), rb = typeof(Recorder).GetField("recentBudgetBytes", Any);
            object ks0 = ks.GetValue(null), rb0 = rb.GetValue(null);
            ks.SetValue(null, 1); rb.SetValue(null, 0L);
            typeof(Recorder).GetMethod("RetainSessions", Any).Invoke(null, null);
            ks.SetValue(null, ks0); rb.SetValue(null, rb0);
            bool allThere = true; for (int i = 0; i < 5; i++) if (!In(Sess, "keep" + i)) allThere = false;
            Ok("8.14 RetainSessions (not the sandbox) with keep=1 and a 0-byte budget deletes nothing", allThere && Recorder.LibFinished().Count == 5);
        }
        // W1-4: SHARE TO YOUTUBE (raceshare) through the real Cuts.Run and the recorder's tool runner (the pretend ffmpeg, --mock), the
        // real YouTube class with its folder in the scratch and its upload job paused (Enqueue records; nothing reaches Google), plus the
        // three settings commands.
        static string Yt { get { return Path.Combine(Root, "yt"); } }
        static void YtReload(string uploadsJson)
        {
            if (uploadsJson != null) File.WriteAllText(Path.Combine(Yt, "uploads.json"), uploadsJson, new UTF8Encoding(false));
            YouTube.Reset(); typeof(YouTube).GetField("paused", Any).SetValue(null, true);
        }
        static HashSet<string> Pending() { return (HashSet<string>)typeof(Library).GetField("pendingShare", Any).GetValue(null); }

        static void ShareChain()
        {
            Console.WriteLine("-- 9. share to YouTube");
            string ini = Path.Combine(Root, "irdash.ini"), cuts = Path.Combine(Vlt, "cuts"), pend = Path.Combine(cuts, "pending.txt");
            try { if (Directory.Exists(Yt)) Directory.Delete(Yt, true); if (Directory.Exists(cuts)) Directory.Delete(cuts, true); File.Delete(ini); } catch { }
            Directory.CreateDirectory(Yt);
            YouTube.Dir = Yt; YouTube.IniFile = ini;
            YouTube.AuthUrl = YouTube.TokenUrl = YouTube.UploadUrl = YouTube.ApiUrl = "http://127.0.0.1:9/nothing";
            YouTube.OpenBrowser = delegate (string u) { Console.WriteLine("FAIL 9. a browser was opened"); };
            YtReload(null);
            bool signed = false;
            Library.ShareState = YouTube.StateJson;
            Library.YouTubeJson = delegate { string j = YouTube.Json(); return signed ? j.Replace("\"signedIn\":false", "\"signedIn\":true") : j; };
            // the pretend ffprobe answers the length the plan asked for (the real tool would measure the file)
            Cuts.Ffmpeg = null;
            Cuts.Ffprobe = delegate (string args, int ms)
            {
                string id = Regex.Match(args, "\\\\([^\\\\\"]+)-cut\\.mp4\"").Groups[1].Value;
                RaceInfo r = SessionIndex.Get(id); if (r == null) return null;
                CutPlan p = Cuts.Plan(File.ReadAllText(r.Sidecar), r.Sec);
                return (p.EndSec - p.StartSec).ToString("0.000", Inv);
            };
            List<string[]> seen = new List<string[]>();
            Func<string, string[]> Seen = delegate (string id) { lock (seen) foreach (string[] x in seen) if (x[0] == id) return x; return null; };
            Library.Enqueued = delegate (string id, string file, string title, string desc, string priv, string thumb) { lock (seen) seen.Add(new string[] { id, file, title, desc, priv, thumb }); };
            try
            {
                Three();
                Fix(Saved, "r-two", "Race", now - 5 * 3600000, 1300, (long)(1.2 * Gb), true, RaceLaps(), "", now - 5 * 3600000);
                Fix(Saved, "d-del", "Race", now - 6 * 3600000, 1300, (long)(1.2 * Gb), true, RaceLaps(), "", now - 6 * 3600000);
                Fix(Saved, "slowcut1", "Race", now - 7 * 3600000, 1300, (long)(1.2 * Gb), true, RaceLaps(), "", now - 7 * 3600000);
                Reload();
                int code; string j;

                // 1. not signed in: nothing is cut, the answer asks for the sign-in
                j = D("raceshare", "r-race", out code);
                Ok("9.1 not signed in: 409 \"Sign in to YouTube first\", signin true, nothing queued, no cut", code == 409 && j.Contains("\"say\":\"Sign in to YouTube first\"") && j.Contains("\"signin\":true") && Pending().Count == 0 && !Directory.Exists(cuts) && Library.Json().Contains("\"id\":\"r-race\"") && Regex.IsMatch(Library.Json(), "\"id\":\"r-race\"[^\\]]*?\"state\":\\{\"kind\":\"none\""), j);
                signed = true;

                // 2. the press answers at once; the work waits for the session to end; the list is on disk
                sessionOn = true;
                j = D("raceshare", "r-race|r-two|r-race|../x", out code);
                Dictionary<string, object> d = Parse(j);
                Ok("9.2 raceshare answers at once: 2 races, \"Sharing 2 races\"", code == 200 && d != null && Convert.ToInt32(d["count"]) == 2 && (string)d["say"] == "Sharing 2 races", j);
                Ok("9.2 both say \"queued\" from the press", Regex.IsMatch(Library.Json(), "\"id\":\"r-race\"[^\\]]*?\"state\":\\{\"kind\":\"queued\"") && Regex.IsMatch(Library.Json(), "\"id\":\"r-two\"[^\\]]*?\"state\":\\{\"kind\":\"queued\""));
                Ok("9.2 the pressed races are on disk (vault\\cuts\\pending.txt)", File.Exists(pend) && File.ReadAllText(pend).Contains("r-race") && File.ReadAllText(pend).Contains("r-two"));
                Thread.Sleep(300);
                Ok("9.2 nothing is cut while the session is on", seen.Count == 0 && Directory.GetFiles(cuts, "*.mp4").Length == 0);

                // 3. a restart between the press and YouTube's queue: a new irdash reads the list and queues them again
                Pending().Clear();
                Ok("9.3 (a restart forgets the presses held in memory)", Regex.IsMatch(Library.Json(), "\"id\":\"r-race\"[^\\]]*?\"state\":\\{\"kind\":\"none\""));
                int back = Library.ResumeShares();
                Ok("9.3 Library.Start's ResumeShares queues both again from the file", back == 2 && Regex.IsMatch(Library.Json(), "\"id\":\"r-race\"[^\\]]*?\"state\":\\{\"kind\":\"queued\""), back.ToString());

                sessionOn = false;
                Ok("9.4 after the session both are cut (real Cuts.Run, the pretend ffmpeg) and queued for YouTube", Wait(delegate { lock (seen) return seen.Count == 2; }, 20000), seen.Count + " queued");
                string[] q = Seen("r-race");
                Ok("9.4 the cut is vault\\cuts\\r-race-cut.mp4 and exists", q != null && q[1] == Path.Combine(cuts, "r-race-cut.mp4") && File.Exists(q[1]), q == null ? "none" : q[1]);
                Ok("9.4 the title is template 1 with the race's facts (no series known)", q != null && q[2].StartsWith("Toyota GR86 at Road Atlanta") && !q[2].Contains("{") && q[2].Length < 70, q == null ? "" : q[2]);
                Ok("9.4 (W1-11) the description: what happened, then the car at the track, then the chapters from 0:00 Start; no sign-off unless youtube_signoff= says one", q != null && q[3].StartsWith("The full race.\n\nToyota GR86 at Road Atlanta") && q[3].Contains("\n0:00 Start") && !q[3].Contains("Recorded with Paddock"), q == null ? "" : q[3]);
                Ok("9.4 privacy private (the default), no thumbnail made yet", q != null && q[4] == "private" && q[5] == "");
                Ok("9.4 YouTube's own record says queued; the list on disk is empty again", YouTube.StateJson("r-race").Contains("\"kind\":\"queued\"") && !File.Exists(pend));

                lock (seen) seen.Clear();
                j = D("raceshare", "r-race", out code);
                Thread.Sleep(500);
                Ok("9.5 a second press of a waiting race: \"Already waiting for YouTube\", no second cut", code == 200 && j.Contains("\"say\":\"Already waiting for YouTube\"") && seen.Count == 0, j);
                j = Library.Do("raceshare", "r-race", out code); string j2 = Library.Do("raceshare", "r-race", out code);
                Ok("9.5 the same press twice within 2 s gets the same answer", j == j2);

                // 6. the daily limit: a failed record with a retry time shows as waiting (gold), SHARE does not cut it again or move the retry
                long retry = (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds + 6 * 3600000L;
                YtReload("{\"r-two\":{\"kind\":\"failed\",\"error\":" + Json_.S(YouTube.MsgQuota) + ",\"retryAtMs\":" + retry + ",\"file\":" + Json_.S(Path.Combine(cuts, "r-two-cut.mp4")) + "}}");
                Ok("9.6 a daily-limit record reads queued with the plain words", YouTube.StateJson("r-two") == "{\"kind\":\"queued\",\"pct\":0,\"error\":\"YouTube's daily limit is reached. Trying again after 9 in the morning\"}", YouTube.StateJson("r-two"));
                DateTime before = YouTube.RetryAt("r-two");
                j = D("raceshare", "r-two", out code); Thread.Sleep(300);
                Ok("9.6 SHARE on it: \"Already waiting for YouTube\", no cut, the retry time unchanged", j.Contains("Already waiting for YouTube") && seen.Count == 0 && YouTube.RetryAt("r-two") == before, j);

                // 7. a second press on an offline (or signed-out) race reaches YouTube.Enqueue with the cut it has
                YtReload("{\"r-two\":{\"kind\":\"offline\",\"error\":\"No internet, waiting\",\"retryAtMs\":" + retry + ",\"file\":" + Json_.S(Path.Combine(cuts, "r-two-cut.mp4")) + "}}");
                j = D("raceshare", "r-two", out code);
                string[] o2 = Seen("r-two");
                Ok("9.7 offline + SHARE: Enqueue again with the existing cut, no new cut", code == 200 && o2 != null && o2[1] == Path.Combine(cuts, "r-two-cut.mp4") && j.Contains("Sharing 1 race"), j);
                YtReload("{}");

                Library.ShareState = delegate (string id) { return id == "r-race" ? "{\"kind\":\"shared\",\"pct\":100,\"privacy\":\"private\",\"url\":\"https://youtu.be/x\"}" : id == "r-two" ? "{\"kind\":\"sharing\",\"pct\":41}" : "{\"kind\":\"none\"}"; };
                lock (seen) seen.Clear();
                j = D("raceshare", "r-race|r-two", out code);
                Ok("9.8 a shared or sharing race: 409 \"Already on YouTube\", nothing cut", code == 409 && j.Contains("\"say\":\"Already on YouTube\"") && seen.Count == 0, j);

                // 9. the cuts: counted in the storage line, removed when shared / nothing waits / failed for good after 2 days
                long used0 = Library.Storage().Used;
                File.WriteAllBytes(Path.Combine(cuts, "x-big-cut.mp4"), new byte[1048576]);
                Ok("9.9 the cuts in vault\\cuts count in the storage line's \"used\"", Library.Storage().Used - used0 == 1048576, (Library.Storage().Used - used0).ToString());
                File.Delete(Path.Combine(cuts, "x-big-cut.mp4"));
                File.SetLastWriteTimeUtc(Path.Combine(cuts, "r-two-cut.mp4"), DateTime.UtcNow.AddHours(-2));
                Library.TidyCuts();
                Ok("9.9 the tidy removes the cut of a shared race and keeps the one still uploading", !File.Exists(Path.Combine(cuts, "r-race-cut.mp4")) && File.Exists(Path.Combine(cuts, "r-two-cut.mp4")));
                Library.ShareState = delegate (string id) { return id == "r-two" ? "{\"kind\":\"failed\",\"error\":\"YouTube said no\"}" : "{\"kind\":\"none\"}"; };
                File.SetLastWriteTimeUtc(Path.Combine(cuts, "r-two-cut.mp4"), DateTime.UtcNow.AddHours(-30));
                Library.TidyCuts();
                Ok("9.9 failed for good: the cut stays for 2 days", File.Exists(Path.Combine(cuts, "r-two-cut.mp4")));
                File.SetLastWriteTimeUtc(Path.Combine(cuts, "r-two-cut.mp4"), DateTime.UtcNow.AddHours(-50));
                Library.TidyCuts();
                Ok("9.9 failed for good after 2 days: the cut goes", !File.Exists(Path.Combine(cuts, "r-two-cut.mp4")));
                Library.ShareState = YouTube.StateJson;

                // 10. settings change the template and privacy of the next share
                Config.SetKey(ini, "youtube_template", "4"); Config.SetKey(ini, "youtube_privacy", "public");
                lock (seen) seen.Clear();
                j = D("raceshare", "q-lone", out code);
                Ok("9.10 \"Sharing 1 race\"; template 4 and public from the settings", code == 200 && j.Contains("\"say\":\"Sharing 1 race\"") && Wait(delegate { return Seen("q-lone") != null; }, 15000) && Seen("q-lone")[2].StartsWith("Road Atlanta Toyota GR86 full race") && Seen("q-lone")[4] == "public", Seen("q-lone") != null ? Seen("q-lone")[2] + " / " + Seen("q-lone")[4] : j);
                Config.SetKey(ini, "youtube_privacy", "private");

                // 11. DELETE stops a share: a press not yet cut, and a record still queued
                Ok("9.11 (q-lone is queued at YouTube with its cut)", YouTube.StateJson("q-lone").Contains("\"kind\":\"queued\"") && File.Exists(Path.Combine(cuts, "q-lone-cut.mp4")));
                j = D("racetrash", "q-lone", out code);
                Ok("9.11 DELETE of a queued race: YouTube's record goes (Cancel), the cut goes", code == 200 && YouTube.StateJson("q-lone") == "{\"kind\":\"none\"}" && !File.Exists(Path.Combine(cuts, "q-lone-cut.mp4")), YouTube.StateJson("q-lone"));
                sessionOn = true; lock (seen) seen.Clear();
                j = D("raceshare", "d-del", out code);
                Ok("9.11 (d-del pressed, waiting for the session to end)", Pending().Contains("d-del") && File.ReadAllText(pend).Contains("d-del"), j);
                j = D("racetrash", "d-del", out code);
                Ok("9.11 DELETE of a pressed race: off the list and off the file", !Pending().Contains("d-del") && !File.Exists(pend), j);
                sessionOn = false; Thread.Sleep(1500);
                Ok("9.11 after the session nothing of d-del is cut or queued", Seen("d-del") == null && !File.Exists(Path.Combine(cuts, "d-del-cut.mp4")) && YouTube.StateJson("d-del") == "{\"kind\":\"none\"}");
                int un; Library.Do("raceundo", Regex.Match(j, "\"batch\":\"([^\"]+)\"").Groups[1].Value, out un);
                Ok("9.11 UNDO brings d-del back as Not shared", Regex.IsMatch(Library.Json(), "\"id\":\"d-del\"[^\\]]*?\"state\":\\{\"kind\":\"none\""));

                // 12. a cut stopped by a session (the recorder's runner kills the pretend ffmpeg) is queued again; a timed-out cut is reported
                lock (seen) seen.Clear();
                j = D("raceshare", "slowcut1", out code);
                Thread.Sleep(1500);
                sessionOn = true;
                Thread.Sleep(2500);
                Ok("9.12 a session starts mid-cut: the cut stops, nothing queued, the race still says queued", Seen("slowcut1") == null && !File.Exists(Path.Combine(cuts, "slowcut1-cut.mp4")) && Regex.IsMatch(Library.Json(), "\"id\":\"slowcut1\"[^\\]]*?\"state\":\\{\"kind\":\"queued\""));
                sessionOn = false;
                Ok("9.12 after the session it is cut again and queued", Wait(delegate { return Seen("slowcut1") != null; }, 30000) && File.Exists(Path.Combine(cuts, "slowcut1-cut.mp4")));
                Cuts.Ffmpeg = delegate (string a2, int ms) { return -1; };
                j = D("raceshare", "p-prac", out code);
                Ok("9.12 a cut that times out: failed with the reason, not queued again", Wait(delegate { return Library.Json().Contains("\"kind\":\"failed\",\"error\":\"The cut took too long, so it was not used.\""); }, 15000) && !Pending().Contains("p-prac"));
                Cuts.Ffmpeg = null;

                lock (seen) seen.Clear();
                Library.CutTool = delegate (string mp4, string outDir, CutPlan p, out string outPath) { outPath = ""; return "Not enough space for the cut (needs 10 GB free)"; };
                j = D("raceshare", "p-prac", out code);
                Ok("9.13 a cut that fails: the race says failed with the reason in plain words", Wait(delegate { return Library.Json().Contains("\"kind\":\"failed\",\"error\":\"Not enough space for the cut (needs 10 GB free)\""); }, 15000) && seen.Count == 0, Library.Json());
                Library.CutTool = null;

                j = D("raceshare", "r-race:c", out code);
                Ok("9.14 raceshare a=<id>:c with no commentary yet (W1-6): 409 \"Talk over the race first\"", code == 409 && j.Contains("\"say\":\"Talk over the race first: there is no commentary yet\""), j);

                j = D("ytprivacy", "public", out code);
                Ok("9.15 ytprivacy a=public: saved as youtube_privacy=public, \"New uploads are public\"", code == 200 && j.Contains("New uploads are public") && File.ReadAllText(ini).Contains("youtube_privacy=public") && YouTube.Json().Contains("\"privacy\":\"public\""), j);
                j = D("ytprivacy", "everyone", out code);
                Ok("9.15 ytprivacy with a wrong word: 400, nothing changed", code == 400 && YouTube.Privacy == "public", j);
                j = D("ytprivacy", "private", out code);
                Ok("9.15 ytprivacy a=private: back to private", code == 200 && YouTube.Privacy == "private");
                j = D("yttemplate", "3", out code);
                Ok("9.15 yttemplate a=3: template 3", code == 200 && YouTube.Template == 3 && YouTube.Json().Contains("\"template\":3"), j);
                j = D("yttemplate", "9", out code);
                Ok("9.15 yttemplate a=9: 400, still 3", code == 400 && YouTube.Template == 3, j);
                j = D("ytsignin", "", out code);
                Ok("9.15 ytsignin with no client.json: 409 and the set-up words, no browser", code == 409 && j.Contains("Set up YouTube first"), j);

                Dictionary<string, object> lj = Parse(Library.Json());
                object[] titles = lj == null ? null : lj["titles"] as object[];
                Ok("9.16 /api/library has the five titles for the newest race", titles != null && titles.Length == 5 && ((string)titles[0]).StartsWith("Toyota GR86 at Road Atlanta") && ((string)titles[3]).StartsWith("Road Atlanta Toyota GR86 full race"), titles == null ? "none" : string.Join(" | ", Array.ConvertAll(titles, o => (string)o)));

                Ok("9.17 raceshare and ytsignin wait for the session to end; the two settings do not", Gate.IsGuardedDo("raceshare", "x") && Gate.IsGuardedDo("ytsignin", "") && !Gate.IsGuardedDo("ytprivacy", "public") && !Gate.IsGuardedDo("yttemplate", "3"));

                // FREE UP SPACE says what it would delete: 40 GB free (under the 50 GB figure, W32-C), two old shared races of 5 GB, one kept
                Clean();
                Fix(Sess, "s1", "Race", now - 9 * Day, 1200, (long)(5 * Gb), false);
                Fix(Sess, "s2", "Race", now - 8 * Day, 1200, (long)(5 * Gb), false);
                Fix(Saved, "s3", "Race", now - 7 * Day, 1200, (long)(5 * Gb), true); PeterKeeps(Saved, "s3");
                Reload();
                DiskFrom(40, 1000, true);
                Library.ShareState = delegate (string id) { return "{\"kind\":\"shared\"}"; };
                Dictionary<string, object> fs = Parse(Library.Json())["storage"] as Dictionary<string, object>;
                Dictionary<string, object> fu = fs == null ? null : fs["freeUp"] as Dictionary<string, object>;
                Ok("9.18 low space: storage.freeUp = 2 races, 10.0 GB (not the kept one)", fu != null && Convert.ToInt32(fu["count"]) == 2 && Math.Abs(Convert.ToDouble(fu["gb"]) - 10.0) < 0.05, fu == null ? "none" : fu["count"] + " / " + fu["gb"]);
                DiskFrom(500, 1000, true);
                fs = Parse(Library.Json())["storage"] as Dictionary<string, object>;
                Ok("9.18 enough space: no freeUp", fs != null && !fs.ContainsKey("freeUp"));
            }
            finally
            {
                Library.ShareState = null; Library.YouTubeJson = null; Library.Enqueued = null; Library.CutTool = null; Cuts.Ffmpeg = null; Cuts.Ffprobe = null; sessionOn = false;
                DiskFrom(500, 1000, true);
            }
        }

        // W37-A: the start scan. A library of eight races with field logs (the lead lap) and a nameless recovered session with its .ibt:
        // the eager first list (every file read inside the first /api/library) against the sliced scan (the feed answers with what it
        // knows, the scan waits for the first page and for the session to end, then reads one session at a time).
        static void ScanFixtures(string tel, string fdir, double wall)
        {
            Clean();
            foreach (string d in new string[] { tel, fdir }) { try { if (Directory.Exists(d)) Directory.Delete(d, true); } catch { } Directory.CreateDirectory(d); }
            for (int i = 0; i < 8; i++)
            {
                double st = wall - (3 + i * 0.75) * 3600000.0;
                Fix(Sess, "scan-r" + i, "Race", st, 600, 1000, false, RaceLaps(), "", st);
                LeadLog(fdir, st, new double[] { 100, 200, 300 }, new double[] { 90, 190, 310 }, 2000);
            }
            DateTime ibtLocal = Epoch0.AddMilliseconds(wall - 1.5 * 3600000.0).ToLocalTime(); ibtLocal = new DateTime(ibtLocal.Year, ibtLocal.Month, ibtLocal.Day, ibtLocal.Hour, ibtLocal.Minute, ibtLocal.Second, DateTimeKind.Local);
            double ibtMs = (ibtLocal.ToUniversalTime() - Epoch0).TotalMilliseconds;
            string yaml = "---\nWeekendInfo:\n TrackName: roadamerica 2026 west\n TrackDisplayName: Road America\n TrackConfigName: Short West\n" +
                          "SessionInfo:\n Sessions:\n - SessionNum: 0\n   SessionType: Practice\n - SessionNum: 1\n   SessionType: Lone Qualify\n - SessionNum: 2\n   SessionType: Race\n" +
                          "DriverInfo:\n DriverCarIdx: 3\n Drivers:\n - CarIdx: 0\n   CarScreenName: Safety Car\n - CarIdx: 3\n   CarScreenName: Toyota GR86\n\n...\n";
            WriteIbt(Path.Combine(tel, "toyotagr86_roadamerica 2026 west " + ibtLocal.ToString("yyyy-MM-dd HH-mm-ss", Inv) + ".ibt"), yaml, 2);
            Fix(Sess, "recovered-scan", "", ibtMs + 2000, 256, 1000, false, "", "", ibtMs + 300000);
            Patch(Sess, "recovered-scan", "\"track\":\"Road Atlanta\",\"config\":\"Full Course\",\"car\":\"Toyota GR86\"", "\"track\":\"\",\"config\":\"\",\"car\":\"\"");
            Patch(Sess, "recovered-scan", "\"recovered\":false", "\"recovered\":true");
            Reload();
            SessionIndex.ForgetIbtNames(); lock (SessionIndex.leadLaps) SessionIndex.leadLaps.Clear(); SessionIndex.Forget();
        }
        // a LEAD marker on lap 3 (the fixture's races) anywhere in the feed
        static bool HasLead(string j)
        {
            object[] races = Parse(j)["races"] as object[];
            if (races == null) return false;
            foreach (object o in races)
            {
                object[] mk = ((Dictionary<string, object>)o)["markers"] as object[];
                if (mk == null) continue;
                foreach (object m in mk) { string l = (string)((Dictionary<string, object>)m)["label"]; if (l.StartsWith("LEAD ") && l.EndsWith(" L3")) return true; }
            }
            return false;
        }
        static void StartScan()
        {
            Console.WriteLine("-- 20. the start scan: sliced, after the first page, never in a session; the same feed as the eager list (W37-A)");
            double wall = Math.Floor(Recorder.WallMs() / 1000.0) * 1000.0;
            string tel = Path.Combine(Root, "telemetry-w37a"), fdir = Path.Combine(Root, "field-w37a");
            FieldInfo served = typeof(Library).GetField("pageServed", Any);
            int waitWas = Library.ScanWaitMs, pauseWas = Library.ScanPauseMs;
            SessionIndex.IbtDir = tel; Pack.FieldDirOverride = fdir;
            try
            {
                // the eager list: every file read inside the first answer (as before W37-A)
                ScanFixtures(tel, fdir, wall);
                SessionIndex.ScanPending(false);
                System.Diagnostics.Stopwatch sw = System.Diagnostics.Stopwatch.StartNew();
                string eager = Library.Json();
                double eagerMs = sw.Elapsed.TotalMilliseconds;
                Ok("20. the eager list names the recovered session and finds the lead laps (the fixture is real work)", eager.Contains("\"id\":\"recovered-scan\",\"track\":\"Road America\"") && HasLead(eager), eager.Length > 300 ? eager.Substring(0, 300) : eager);

                // the sliced scan, from the same fresh files
                ScanFixtures(tel, fdir, wall);
                served.SetValue(null, false); Library.ScanWaitMs = 60000; Library.ScanPauseMs = 50; sessionOn = false;
                Library.ScanStarter = delegate (Thread th) { throw new InvalidOperationException("no thread for you"); };
                bool failedStart = Library.StartScan();
                Library.ScanStarter = null;
                Ok("W39-A 20. a StartScan whose thread cannot start returns false, leaves ScanDone true and no thread kept", !failedStart && SessionIndex.ScanDone, failedStart + " " + SessionIndex.ScanDone);
                Ok("20. the scan starts (one thread)", Library.StartScan());
                Ok("20. a second start while it runs is refused", !Library.StartScan());
                sw = System.Diagnostics.Stopwatch.StartNew();
                string first = Library.Json();
                double firstMs = sw.Elapsed.TotalMilliseconds;
                Ok("20. the first feed answers before the scan: the recovered session nameless for now, no lead lap yet", !SessionIndex.ScanDone && first.Contains("\"id\":\"recovered-scan\",\"track\":\"\"") && !HasLead(first), first.Length > 300 ? first.Substring(0, 300) : first);
                Thread.Sleep(700);
                Ok("20. no page served yet (and under 20 s): nothing scanned", SessionIndex.ScanCount == 0 && !SessionIndex.ScanDone, SessionIndex.ScanCount.ToString(Inv));
                sessionOn = true; Library.PageServed();
                Thread.Sleep(1500);
                Ok("20. a page was served, but a session is on: still nothing scanned", SessionIndex.ScanCount == 0 && !SessionIndex.ScanDone && SessionIndex.IbtLogLines == 0, SessionIndex.ScanCount.ToString(Inv));
                Ok("W42-A 20. the scan thread only waited (a session is on): the cost line's scan mark is not set", !SessionIndex.TakeScanWorked(), "");
                string during = Library.Json();
                Ok("20. the feed during the session answers with what it knows (no file read: still nameless)", during.Contains("\"id\":\"recovered-scan\",\"track\":\"\""));
                sessionOn = false;
                sw = System.Diagnostics.Stopwatch.StartNew();
                bool done = Wait(delegate { return SessionIndex.ScanDone; }, 20000);
                double scanWall = sw.Elapsed.TotalMilliseconds;
                Ok("W42-A 20. the thread worked sessions: the scan mark is set once, then taken (cleared)", SessionIndex.TakeScanWorked() && !SessionIndex.TakeScanWorked(), "");
                Ok("20. the session ended: the scan runs to the end", done, SessionIndex.ScanCount.ToString(Inv));
                Ok("20. the log line: " + Library.ScanLine, Regex.IsMatch(Library.ScanLine, "^library: start scan 9 sessions in [0-9]+\\.[0-9][0-9] s \\(sliced\\)$"), Library.ScanLine);
                string after = Library.Json();
                Ok("20. the sliced scan ends with the same feed as the eager list", after == eager, Diff(eager, after));
                Ok("20. the name was said once and kept in the sidecar", SessionIndex.IbtLogLines == 1 && File.ReadAllText(Path.Combine(Sess, "recovered-scan.json")).Contains("\"track\":\"Road America\""), SessionIndex.IbtLogLines.ToString(Inv));
                Console.WriteLine("-- 20. timings: eager first /api/library " + eagerMs.ToString("0.0", Inv) + " ms; sliced first /api/library " + firstMs.ToString("0.0", Inv) + " ms; the scan " + scanWall.ToString("0", Inv) + " ms of wall after the session (" + Library.ScanLine + ")");
                Ok("20. the first answer of the sliced start is quicker than the eager one (" + firstMs.ToString("0.0", Inv) + " ms against " + eagerMs.ToString("0.0", Inv) + " ms)", firstMs < eagerMs, "");
            }
            finally
            {
                SessionIndex.ScanPending(false); served.SetValue(null, false); Library.ScanWaitMs = waitWas; Library.ScanPauseMs = pauseWas; sessionOn = false;
                SessionIndex.IbtDir = null; Pack.FieldDirOverride = null; SessionIndex.ForgetIbtNames(); lock (SessionIndex.leadLaps) SessionIndex.leadLaps.Clear();
            }
        }
        static string Diff(string a, string b)
        {
            int i = 0; while (i < a.Length && i < b.Length && a[i] == b[i]) i++;
            int from = Math.Max(0, i - 60);
            return "first difference at " + i + ": eager ..." + a.Substring(from, Math.Min(160, a.Length - from)) + " | sliced ..." + b.Substring(from, Math.Min(160, b.Length - from));
        }
    }
}
