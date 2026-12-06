// CUTS (W1-3, docs/rework/cards/W1-3.md): the trim plan of a race video (out lap off, 20 s after the finish), its chapters
// (first 0:00, at least 3, 10 s apart) and the five title templates. Pure rules, no screen, no rig; Run is the one ffmpeg call.
// W1-4 calls: Cuts.Plan -> Cuts.Title / Cuts.Description -> Cuts.Run (inside Jobs.Run(whenFree); Run itself never touches Jobs).
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace IRDash
{
    class Chapter
    {
        public double Sec;      // seconds from the start of the CUT video
        public string Label;
        public Chapter(double sec, string label) { Sec = sec; Label = label; }
    }

    class CutPlan
    {
        public double StartSec, EndSec;
        public List<Chapter> Chapters = new List<Chapter>();
        public int Laps;            // lap rows in the sidecar
        public string BestLap = ""; // "1:33.832" or ""
        public string Why = "";
    }

    class Facts
    {
        public string Car = "", Track = "", Config = "", Series = "", SeriesFull = "";
        public DateTime Date;        // default(DateTime) = unknown
        public int Finish, Start;    // 0 = unknown
        // W1-11: the race's story (from the field log and the REVIEW engine's numbers; every one may be unknown)
        public int Field;                        // cars in his class (0 = unknown)
        public int Incidents = -1;               // his incident points (-1 = unknown)
        public int IrChange = int.MinValue;      // iRating change (MinValue = unknown: not official, or no rated field)
        public int IrBefore;                     // his iRating before the race (0 = unknown)
        // W51: what kind of race it was (the review result's keys): an official race with its series label and strength of field, a field with AI cars, the incident limit
        public bool Official, Ai;
        public int Sof;                          // strength of field (0 = unknown; only an official race has one)
        public int IncLimit;                     // the incident limit (0 = none or not known)
        public bool FastestLap;                  // his best lap was the quickest of his class
        public bool LastLapPass;                 // he passed a car on the last lap
        public int Laps;                         // laps he drove (0 = unknown)
        public string BestLap = "";              // "1:34.850" or ""
        public int BestLapN;                     // the lap it was on
        public int PassLap, PassFor;             // the decisive pass: on lap PassLap, for P{PassFor} (0 = none)
        public string PassWhere = "";            // "T10" or ""
    }

    static class Cuts
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        const double OutLapLead = 3, AfterFinish = 20, MinGap = 10;
        const long NeedFreeBytes = 10L * 1024 * 1024 * 1024;

        // the test sets this to pretend the disk is nearly full
        public static Func<string, long> FreeBytes = DiskFree;
        // W1-4 review: the cut runs through the recorder's tool runner (BelowNormal, very low disk priority, killed when a session starts).
        // args, timeoutMs -> exit code; Yielded = stopped because a session started (the caller queues it again); -1 = timed out. null = run it here.
        public static Func<string, int, int> Ffmpeg;
        public static Func<string, int, string> Ffprobe;     // args, timeoutMs -> what it printed, null = it failed (tests); null hook = run it here
        public const int Yielded = -2;
        static long DiskFree(string dir)
        {
            try { return new DriveInfo(Path.GetPathRoot(Path.GetFullPath(dir))).AvailableFreeSpace; } catch { return long.MaxValue; }
        }

        // ---------- plan ----------
        class Lap { public int N; public double Offset, Time; public bool Clean, Counted, Pit; }

        static double Num(object o)
        {
            if (o == null) return 0;
            try { return Convert.ToDouble(o, Inv); } catch { return 0; }
        }
        static bool Bool(object o) { return o is bool && (bool)o; }
        static object Get(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) ? v : null; }

        public static CutPlan Plan(string sidecarJson, double durationSec)
        {
            CutPlan p = new CutPlan();
            List<Lap> laps = new List<Lap>();
            List<double[]> incidents = new List<double[]>();   // offset, count
            string type = "";
            try
            {
                Dictionary<string, object> root = new JavaScriptSerializer().DeserializeObject(sidecarJson) as Dictionary<string, object>;
                type = Convert.ToString(Get(root, "sessionType"), Inv) ?? "";
                IEnumerable ls = Get(root, "laps") as IEnumerable;
                if (ls != null) foreach (object o in ls)
                    {
                        Dictionary<string, object> d = o as Dictionary<string, object>; if (d == null) continue;
                        Lap l = new Lap(); l.N = (int)Num(Get(d, "n")); l.Offset = Num(Get(d, "offset")); l.Time = Num(Get(d, "time"));
                        l.Clean = Bool(Get(d, "clean")); l.Counted = Bool(Get(d, "counted")); l.Pit = Bool(Get(d, "pit"));
                        if (l.Time > 0) laps.Add(l);
                    }
                IEnumerable ins = Get(root, "incidents") as IEnumerable;
                if (ins != null) foreach (object o in ins)
                    {
                        Dictionary<string, object> d = o as Dictionary<string, object>; if (d == null) continue;
                        double c = Num(Get(d, "count")); if (c < 1) c = 1;
                        incidents.Add(new double[] { Num(Get(d, "offset")), c });
                    }
            }
            catch { laps.Clear(); incidents.Clear(); }
            p.Laps = laps.Count;

            bool race = type.Equals("Race", StringComparison.OrdinalIgnoreCase);
            Lap first = null, last = null;
            foreach (Lap l in laps) { if (l.N == 1 && first == null) first = l; if (last == null || l.Offset + l.Time > last.Offset + last.Time) last = l; }

            p.StartSec = 0; p.EndSec = durationSec;
            string why;
            if (race && first != null)
            {
                p.StartSec = Math.Max(0, first.Offset - OutLapLead);
                why = "out lap off (lap 1 at " + first.Offset.ToString("0.0", Inv) + " s)";
            }
            else why = race ? "no lap rows, whole video" : "not a race, whole video";
            if (race && last != null)
            {
                double e = last.Offset + last.Time + AfterFinish;
                p.EndSec = durationSec > 0 ? Math.Min(e, durationSec) : e;
                why += ", " + AfterFinish.ToString("0", Inv) + " s after the finish";
            }
            if (p.EndSec <= p.StartSec) { p.StartSec = 0; p.EndSec = durationSec; }   // a sidecar that does not add up: do not cut blind
            double len = p.EndSec - p.StartSec;

            // best lap: quickest counted, else quickest clean
            Lap best = null;
            foreach (Lap l in laps) if (l.Counted && (best == null || l.Time < best.Time)) best = l;
            if (best == null) foreach (Lap l in laps) if (l.Clean && (best == null || l.Time < best.Time)) best = l;
            if (best != null) p.BestLap = LapTime(best.Time);

            // candidates in time order; the earlier one wins inside 10 s
            List<Chapter> cand = new List<Chapter>();
            foreach (double[] i in incidents) cand.Add(new Chapter(i[0] - p.StartSec, "Incident +" + ((int)i[1]).ToString(Inv) + "x"));
            foreach (Lap l in laps) if (l.Pit) cand.Add(new Chapter(l.Offset - p.StartSec, "Pit stop"));
            if (best != null) cand.Add(new Chapter(best.Offset - p.StartSec, "Best lap " + LapTime(best.Time) + " (lap " + best.N.ToString(Inv) + ")"));
            if (race && last != null) cand.Add(new Chapter(last.Offset + last.Time - p.StartSec, "Finish"));
            List<Chapter> sorted = new List<Chapter>();
            foreach (Chapter c in cand) if (c.Sec >= 0 && c.Sec <= len) sorted.Add(c);
            // List.Sort is unstable: a tie (a pit lap that is also the best lap) keeps the order they were added in
            List<Chapter> pool = new List<Chapter>(sorted);
            sorted.Sort(delegate (Chapter a, Chapter b) { int c = a.Sec.CompareTo(b.Sec); return c != 0 ? c : pool.IndexOf(a).CompareTo(pool.IndexOf(b)); });

            p.Chapters.Add(new Chapter(0, "Start"));
            foreach (Chapter c in sorted)
                if (c.Sec - p.Chapters[p.Chapters.Count - 1].Sec >= MinGap) p.Chapters.Add(c);

            if (p.Chapters.Count < 3)
            {
                // YouTube shows the chapter bar only with three; Halfway goes where it is 10 s from its neighbours
                // (a video with no lap rows has only Start, so a second marker is needed there)
                double[] tries = new double[] { 0.5, 0.35, 0.65, 0.25, 0.75, 0.15, 0.85 };
                bool halfway = false;
                foreach (double f in tries)
                {
                    if (p.Chapters.Count >= 3) break;
                    double t = len * f; bool ok = true;
                    foreach (Chapter c in p.Chapters) if (Math.Abs(c.Sec - t) < MinGap) ok = false;
                    if (ok) { p.Chapters.Add(new Chapter(t, halfway ? "Later on" : "Halfway")); halfway = true; }
                }
                p.Chapters.Sort(delegate (Chapter a, Chapter b) { return a.Sec.CompareTo(b.Sec); });
            }
            p.Why = why + ", " + p.Chapters.Count.ToString(Inv) + " chapters";
            return p;
        }

        // the one formatter (timefmt.cs): 59.9996 is 1:00.000, never 0:60.000
        internal static string LapTime(double s) { return TimeFmt.Lap(s); }

        // a chapter mark: 0:00, 9:03, 1:02:33 (YouTube reads these; a negative offset is the start)
        internal static string Clock(double sec) { return TimeFmt.Clock(Math.Max(0, sec)); }

        // ---------- titles ----------
        static string Clean(string s)
        {
            if (s == null) return "";
            return s.Replace("{", "").Replace("}", "").Trim();
        }

        static string DateText(Facts f) { return f.Date.Year < 2000 ? "" : f.Date.ToString("d MMM yyyy", Inv); }

        // keep the first n words (n < 1 = nothing)
        static string Words(string s, int n)
        {
            if (n < 1) return "";
            string[] w = s.Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            if (w.Length <= n) return s;
            return string.Join(" ", w, 0, n);
        }
        static int WordCount(string s) { return s.Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries).Length; }

        // one rendering: everything already trimmed to what is allowed
        static string Render(int t, string car, string track, string series, string date, int finish, int start)
        {
            bool hasSeries = series.Length > 0, hasDate = date.Length > 0, hasP = finish > 0, hasFrom = finish > 0 && start > 0;
            string fin = "P" + finish.ToString(Inv);
            switch (t)
            {
                case 2:
                    {
                        string core = car + " at " + track;
                        if (hasFrom) return fin + " from P" + start.ToString(Inv) + " · " + core;
                        return hasDate ? core + " · " + date : core;
                    }
                case 3:
                    {
                        string s = hasSeries ? series + ": " + track + " in the " + car : track + " in the " + car;
                        return hasP ? s + " · " + fin : s;
                    }
                case 4:
                    return track + " " + car + " full race" + (hasDate ? " · " + date : "");
                case 5:
                    return hasSeries ? "Full race: " + series + " at " + track + " (" + car + ")" : "Full race: " + track + " (" + car + ")";
                default:
                    {
                        string s = car + " at " + track;
                        if (hasSeries) s += " · iRacing " + series;
                        return hasDate ? s + " · " + date : s;
                    }
            }
        }

        public static string Title(int template, Facts f)
        {
            if (template < 1 || template > 5) template = 1;
            string car = Clean(f.Car), track = Clean(f.Track), cfg = Clean(f.Config), series = Clean(f.Series), date = DateText(f);
            if (car.Length == 0) car = "iRacing";
            if (track.Length == 0) track = "the track";
            // "Full Course" says nothing; a real layout name does
            if (cfg.Equals("Full Course", StringComparison.OrdinalIgnoreCase) || cfg.Equals("Full", StringComparison.OrdinalIgnoreCase)) cfg = "";
            const int Max = 69;   // under 70
            string full = cfg.Length > 0 ? track + " " + cfg : track;
            string r = Render(template, car, full, series, date, f.Finish, f.Start);
            if (r.Length <= Max) return r;
            r = Render(template, car, track, series, date, f.Finish, f.Start);                       // 1. drop the config
            if (r.Length <= Max) return r;
            r = Render(template, car, track, series, "", f.Finish, f.Start);                         // 2. drop the date
            if (r.Length <= Max) return r;
            for (int n = WordCount(series) - 1; n >= 0; n--)                                         // 3. cut the series, a word at a time
            {
                r = Render(template, car, track, Words(series, n), "", f.Finish, f.Start);
                if (r.Length <= Max) return r;
            }
            for (int n = WordCount(track) - 1; n >= 1; n--)                                          // 4. then the track
            {
                r = Render(template, car, Words(track, n), "", "", f.Finish, f.Start);
                if (r.Length <= Max) return r;
            }
            for (int n = WordCount(car) - 1; n >= 1; n--)                                            // last resort: the car, never below one word
            {
                r = Render(template, Words(car, n), Words(track, 1), "", "", f.Finish, f.Start);
                if (r.Length <= Max) return r;
            }
            return r;
        }

        // ---------- W1-11: the story title, the three-paragraph description, the tags ----------
        // The hook in Peter's voice, from facts only; the first rule that fits wins. "" = no story (the chosen template stands).
        // Never a word the numbers do not carry: P15 to P15 is "P15 of 24", never a comeback.
        public static string Hook(Facts f)
        {
            int s = f.Start, fin = f.Finish, gain = s > 0 && fin > 0 ? s - fin : 0;
            string F = fin.ToString(Inv), S = s.ToString(Inv);
            if (fin == 1 && s == 1) return "Pole and the win";
            if (fin == 1) return s > 1 ? "P" + S + " to the win" : "The win";
            if (f.Field >= 5 && s == f.Field && fin > 0 && fin < s) return "Last to P" + F;
            if (f.LastLapPass && fin > 0) return "Last-lap pass for P" + F;
            if (fin >= 2 && fin <= 3) return gain > 0 ? "P" + S + " to P" + F + " on the podium" : "P" + F + " on the podium";
            if (f.Incidents >= 4 && gain >= 2) return "Recovery drive: P" + S + " to P" + F;
            if (gain > 0) return "P" + S + " to P" + F;
            if (f.FastestLap && fin > 0) return "Fastest lap and P" + F;
            if (f.FastestLap) return "Fastest lap";
            if (s == 1 && fin > 1) return "From pole to P" + F;
            if (fin > 0) return f.Field > 0 ? "P" + F + " of " + f.Field.ToString(Inv) : "P" + F;
            return "";
        }

        // "P15 to P4 at Road Atlanta · Toyota GR86 · 1:34.850": parts drop from the end until it fits YouTube's shown width (under 70);
        // never over YouTube's 100.
        public static string StoryTitle(Facts f)
        {
            string hook = Hook(f);
            if (hook.Length == 0) return "";
            string car = Clean(f.Car), track = Clean(f.Track);
            if (track.Length == 0) track = "the track";
            string head = hook + " at " + track;
            List<string> tries = new List<string>();
            if (car.Length > 0 && f.BestLap.Length > 0) tries.Add(head + " · " + car + " · " + f.BestLap);
            if (car.Length > 0) tries.Add(head + " · " + car);
            for (int n = WordCount(car) - 1; n >= 1; n--) tries.Add(head + " · " + LastWords(car, n));    // "Toyota GR86" -> "GR86"
            tries.Add(head);
            for (int n = WordCount(track) - 1; n >= 1; n--) tries.Add(hook + " at " + Words(track, n));
            foreach (string t in tries) if (t.Length <= 69) return t;
            string last = tries[tries.Count - 1];
            return last.Length <= 100 ? last : last.Substring(0, 100).TrimEnd();
        }

        static string LastWords(string s, int n)
        {
            string[] w = s.Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            if (n >= w.Length) return s;
            return string.Join(" ", w, w.Length - n, n);
        }

        // what happened (paragraph 1) and the car, track, lap time and iRating (paragraph 2): the part the model hook may rewrite
        public static string About(Facts f)
        {
            StringBuilder a = new StringBuilder();
            int s = f.Start, fin = f.Finish, gain = s > 0 && fin > 0 ? s - fin : 0;
            string of = f.Field > 0 ? " of " + f.Field.ToString(Inv) : "";
            if (fin == 1 && s == 1) a.Append("Pole position and the win.");
            else if (fin == 1 && s > 1) a.Append("Started P" + s.ToString(Inv) + " and won.");
            else if (s > 0 && fin > 0) a.Append("Started P" + s.ToString(Inv) + ", finished P" + fin.ToString(Inv) + of + (gain > 0 ? " (+" + gain.ToString(Inv) + ")" : gain < 0 ? " (" + gain.ToString(Inv) + ")" : "") + ".");
            else if (fin > 0) a.Append("Finished P" + fin.ToString(Inv) + of + ".");
            else a.Append("The full race.");
            if (f.PassLap > 0 && f.PassFor > 0)
                a.Append(" The move that decided it: the pass for P" + f.PassFor.ToString(Inv) + " on lap " + f.PassLap.ToString(Inv) + (Clean(f.PassWhere).Length > 0 ? " at " + Clean(f.PassWhere) : "") + ".");
            if (f.FastestLap) a.Append(" Fastest lap of the race.");
            if (f.Incidents == 0) a.Append(" No incidents.");
            else if (f.Incidents > 0) a.Append(" " + f.Incidents.ToString(Inv) + "x" + (f.IncLimit > 0 ? " of " + f.IncLimit.ToString(Inv) : "") + " incidents.");
            a.Append("\n\n");
            string cfg = Clean(f.Config);
            if (cfg.Equals("Full Course", StringComparison.OrdinalIgnoreCase) || cfg.Equals("Full", StringComparison.OrdinalIgnoreCase)) cfg = "";
            string line = Clean(f.Car) + " at " + Clean(f.Track) + (cfg.Length > 0 ? " (" + cfg + ")" : "");
            string d = DateText(f); if (d.Length > 0) line += ", " + d;
            // W51: an official race says so, with its series, strength of field and cars; an AI field says AI race (a real race and an AI one read alike on YouTube before)
            if (f.Official)
            {
                line += " · OFFICIAL";
                if (Clean(SeriesName(f)).Length > 0) line += " · " + Clean(SeriesName(f));
                if (f.Sof > 0) line += " · SOF " + f.Sof.ToString(Inv);
                if (f.Field > 0) line += " · " + f.Field.ToString(Inv) + " cars";
            }
            else
            {
                if (Clean(f.Series).Length > 0) line += " · iRacing " + Clean(f.Series);
                if (f.Ai) line += " · AI race";
            }
            if (f.Laps > 0) line += " · " + f.Laps.ToString(Inv) + (f.Laps == 1 ? " lap" : " laps");
            if (f.BestLap.Length > 0) line += " · best " + f.BestLap + (f.BestLapN > 0 ? " (lap " + f.BestLapN.ToString(Inv) + ")" : "");
            // W46-B: the change is the community formula's estimate, not iRacing's number: a public text says so, and gives no from-to span
            if (f.IrChange != int.MinValue)
                line += " · iRating about " + (f.IrChange >= 0 ? "+" : "") + f.IrChange.ToString(Inv) + " (estimated)";
            a.Append(line);
            return a.ToString();
        }

        // the chapters (paragraph 3) and the sign-off Peter wrote once (youtube_signoff=; "" = none)
        public static string Chapters(List<Chapter> chapters, string signoff)
        {
            StringBuilder sb = new StringBuilder();
            foreach (Chapter c in chapters) sb.Append(Clock(c.Sec)).Append(' ').Append(c.Label).Append('\n');
            string so = (signoff ?? "").Replace("\r", " ").Replace("\n", " ").Trim();
            if (so.Length > 0) sb.Append('\n').Append(so);
            return sb.ToString().TrimEnd('\n');
        }

        public static string StoryDescription(CutPlan p, Facts f, string signoff) { return About(f) + "\n\n" + Chapters(p.Chapters, signoff); }

        // W58: YouTube gets the schedule's full series name ("Toyota GR86 Cup"); the screens keep the label (GR86 CUP)
        static string SeriesName(Facts f) { return !string.IsNullOrEmpty(f.SeriesFull) ? f.SeriesFull : f.Series; }
        // track, car, series, "iRacing", "sim racing" (YouTube: 500 characters in all)
        public static List<string> Tags(Facts f)
        {
            List<string> t = new List<string>();
            foreach (string x in new string[] { Clean(f.Track), Clean(f.Car), Clean(SeriesName(f)), "iRacing", "sim racing" })
            {
                string v = x.Replace(",", " ").Replace("<", "").Replace(">", "").Replace("\"", "").Trim();
                if (v.Length == 0 || v.Length > 100) continue;
                bool dup = false; foreach (string y in t) if (y.Equals(v, StringComparison.OrdinalIgnoreCase)) dup = true;
                if (!dup) t.Add(v);
            }
            return t;
        }

        public static string Description(CutPlan p, Facts f)
        {
            StringBuilder sb = new StringBuilder();
            string line = Clean(f.Car) + " at " + Clean(f.Track);
            string d = DateText(f); if (d.Length > 0) line += ", " + d;
            if (p.Laps > 0) line += " · " + p.Laps.ToString(Inv) + (p.Laps == 1 ? " lap" : " laps");
            if (p.BestLap.Length > 0) line += " · best " + p.BestLap;
            sb.Append(line).Append("\n\n");
            foreach (Chapter c in p.Chapters) sb.Append(Clock(c.Sec)).Append(' ').Append(c.Label).Append('\n');
            sb.Append("\nRecorded with Paddock");
            return sb.ToString();
        }

        // ---------- ffmpeg ----------
        static string N(double v) { return v.ToString("0.###", Inv); }

        public static string FfmpegArgs(string inPath, string outPath, CutPlan p)
        {
            return "-hide_banner -y -ss " + N(p.StartSec) + " -to " + N(p.EndSec) + " -i \"" + inPath + "\" -c copy -map 0:v:0 -map 0:a:0"
                + " -tag:v hvc1 -movflags +faststart -avoid_negative_ts make_zero \"" + outPath + "\"";
        }

        public static string Run(string ffmpegPath, string ffprobePath, string inPath, string outDir, CutPlan p, out string outPath)
        {
            outPath = Path.Combine(outDir, Path.GetFileNameWithoutExtension(inPath) + "-cut.mp4");
            try
            {
                if (!File.Exists(inPath)) return "The race video is missing.";
                if (Ffmpeg == null && !File.Exists(ffmpegPath)) return "The video tool is missing.";
                Directory.CreateDirectory(outDir);
                if (FreeBytes(outDir) < NeedFreeBytes) return "Not enough space for the cut (needs 10 GB free)";
                try { if (File.Exists(outPath)) File.Delete(outPath); } catch { }

                string err = "";
                Func<string, int, int> run = Ffmpeg;
                int code = run != null ? run(FfmpegArgs(inPath, outPath, p), 30 * 60 * 1000) : Exec(ffmpegPath, FfmpegArgs(inPath, outPath, p), 30 * 60 * 1000, true, out err);
                if (code == Yielded) { TryDelete(outPath); return "YIELD"; }
                if (code == -1) { TryDelete(outPath); return "The cut took too long, so it was not used."; }
                if (code != 0 || !File.Exists(outPath)) { TryDelete(outPath); return "The cut did not work (the video tool stopped)."; }

                string probe;
                string pargs = "-v error -show_entries format=duration -of default=nw=1:nk=1 \"" + outPath + "\"";
                Func<string, int, string> pr = Ffprobe;
                int pc; if (pr != null) { probe = pr(pargs, 60 * 1000); pc = probe == null ? 1 : 0; } else pc = Exec(ffprobePath, pargs, 60 * 1000, false, out probe);
                double got;
                if (pc != 0 || !double.TryParse((probe ?? "").Trim().Split('\n')[0].Trim(), NumberStyles.Float, Inv, out got))
                { TryDelete(outPath); return "The cut could not be checked, so it was not used."; }
                double want = p.EndSec - p.StartSec;
                if (Math.Abs(got - want) > 2)
                { TryDelete(outPath); return "The cut came out the wrong length (" + N(got) + " s, expected " + N(want) + " s), so it was not used."; }
                return "ok";
            }
            catch (Exception ex) { return "The cut did not work (" + ex.Message + ")."; }
        }

        static void TryDelete(string path) { try { if (File.Exists(path)) File.Delete(path); } catch { } }

        // runs a tool hidden; returns the exit code and the text it printed (stderr for ffmpeg, stdout for ffprobe)
        internal static int Exec(string exe, string args, int timeoutMs, bool belowNormal, out string text)
        {
            ProcessStartInfo psi = new ProcessStartInfo(exe, args);
            psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
            StringBuilder o = new StringBuilder(), e = new StringBuilder();
            using (Process pr = Process.Start(psi))
            {
                if (belowNormal) { try { pr.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { } }
                pr.OutputDataReceived += delegate (object s, DataReceivedEventArgs a) { if (a.Data != null) lock (o) o.AppendLine(a.Data); };
                pr.ErrorDataReceived += delegate (object s, DataReceivedEventArgs a) { if (a.Data != null) lock (e) { e.AppendLine(a.Data); if (e.Length > 4000) e.Remove(0, e.Length - 2000); } };
                pr.BeginOutputReadLine(); pr.BeginErrorReadLine();
                if (!pr.WaitForExit(timeoutMs)) { try { pr.Kill(); } catch { } text = "timeout"; return -1; }
                pr.WaitForExit();   // flush the async readers
                lock (o) text = belowNormal ? e.ToString() : o.ToString();
                return pr.ExitCode;
            }
        }
    }
}
