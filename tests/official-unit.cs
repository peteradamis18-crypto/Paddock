// Offline checks for official racing (tests\official-test.ps1 compiles this with dash\src\officialcore.cs and dash\src\official.cs).
//   official-unit unit                 the pure parts: PDF reading, patterns, ownership, eligibility
//   official-unit glue <root>          irdash's side against a pretend root folder (made by the test script)
//   official-unit json <root> <now>    print /official as of that time (the real files, for the picture and the invariants)
// Prints "  ok    ..." / "  FAIL  ..." lines and "RESULT pass fail".
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using System.Web.Script.Serialization;
using IRDash;

namespace IRDash
{
    // the few irdash types official.cs leans on
    static class Log { public static void W(string m) { Console.WriteLine("        [log] " + m); } }
    static class Json_ { public static string S(string s) { s = s ?? ""; StringBuilder sb = new StringBuilder("\""); foreach (char c in s) { if (c == '"') sb.Append("\\\""); else if (c == '\\') sb.Append("\\\\"); else if (c < 32) sb.Append(' '); else sb.Append(c); } return sb.Append('"').ToString(); } }
    class Frame { public bool Connected; public string SessionYaml; }
    static class TrackMaps { public static string YamlValue(string y, string k) { return ""; } }      // D6: official.cs InTestDrive reads EventType
    static class Sdk { public static bool FakeConnected; public static string FakeBusy; public static Frame Latest { get { Frame f = new Frame(); f.Connected = FakeConnected; return f; } } public static string RealBusy() { return FakeBusy; } }
    static class Program { public static bool Driving; public static bool IsDriving { get { return Driving; } } }
static class RigState { public static bool SessionOn { get { return Sdk.FakeConnected || Program.Driving; } } }      // W0-2: official.cs asks the one rig state
    static class Watch { public static string IrdeckPath; }
    // W0-3 queue: here a job runs at once, except while Official.Init runs: irdash runs that first job later, after the profile (and so the
    // pretend iRacing folder) is read; run at once it would list the real iRacing install instead of the test's folders
    static class Jobs { public static bool Hold; public static bool Run(string name, Action work, bool whenFree) { if (!Hold) work(); return true; } }
}

static class T
{
    static int pass, fail;
    static void OfInit(string dir) { Jobs.Hold = true; try { Official.Init(dir); } finally { Jobs.Hold = false; } }
    static void Check(string what, bool ok) { if (ok) { pass++; Console.WriteLine("  ok    " + what); } else { fail++; Console.WriteLine("  FAIL  " + what); } }
    static DateTime U(string s) { return DateTime.ParseExact(s, "yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal); }
    static string Times(List<DateTime> l) { return string.Join(" ", l.Select(delegate (DateTime d) { return d.ToString("ddd HH:mm", CultureInfo.InvariantCulture); }).ToArray()); }

    static int Main(string[] a)
    {
        string mode = a.Length > 0 ? a[0] : "unit";
        // W49: never the user's real Downloads: a folder of the test's own (only the rollover modes make it)
        Official.DownloadsOverride = Path.Combine(a.Length > 1 ? a[1] : Path.GetTempPath(), "Downloads-test");
        if (mode == "roll") { Roll(a[1]); Console.WriteLine("RESULT " + pass + " " + fail); return fail == 0 ? 0 : 1; }
        if (mode == "fetchnext") { FetchNext(a[1]); Console.WriteLine("RESULT " + pass + " " + fail); return fail == 0 ? 0 : 1; }
        if (mode == "rollfx") { RollFx(a[1], a[2], a.Length > 3 && a[3] == "pdf"); return 0; }
        if (mode == "unit") Unit();
        else if (mode == "glue") Glue(a[1]);
        else if (mode == "source") Source(a[1], a.Length > 2 ? a[2] : a[1]);
        else if (mode == "mine") Mine(a[1]);
        else if (mode == "homefx") { HomeFx(a[1], a[2]); return 0; }
        else if (mode == "json")
        {
            OfInit(Path.Combine(a[1], @"data\official"));
            Console.WriteLine(Official.Json(a.Length > 2 ? a[2] : null));
            return 0;
        }
        Console.WriteLine("RESULT " + pass + " " + fail);
        return fail == 0 ? 0 : 1;
    }

    // ---------------------------------------------------------------- a small PDF in the same shape iRacing's is (iText, Flate, Tm + Tj)
    public static byte[] MakePdf(List<List<string[]>> pages)    // page = list of { x, y, text }
    {
        MemoryStream ms = new MemoryStream(); Encoding L = Encoding.GetEncoding(28591);
        Action<string> w = delegate (string s) { byte[] b = L.GetBytes(s); ms.Write(b, 0, b.Length); };
        w("%PDF-1.4\n"); int obj = 1;
        for (int p = 0; p < pages.Count; p++)
        {
            StringBuilder c = new StringBuilder();
            foreach (string[] it in pages[p]) c.Append("BT\n1 0 0 1 " + it[0] + " " + it[1] + " Tm\n/F1 9 Tf\n(" + it[2].Replace("\\", "\\\\").Replace("(", "\\(").Replace(")", "\\)") + ")Tj\nET\n");
            byte[] raw = L.GetBytes(c.ToString()); MemoryStream z = new MemoryStream(); z.WriteByte(0x78); z.WriteByte(0x9C);
            using (DeflateStream d = new DeflateStream(z, CompressionMode.Compress, true)) d.Write(raw, 0, raw.Length);
            z.WriteByte(0); z.WriteByte(0); z.WriteByte(0); z.WriteByte(0);
            w(obj + " 0 obj\n<</Type/Page/MediaBox[0 0 612 792]/Resources<</Font<</F1 99 0 R>>>>/Contents " + (obj + 1) + " 0 R>>\nendobj\n");
            w((obj + 1) + " 0 obj\n<</Length " + z.Length + "/Filter/FlateDecode>>stream\r\n"); byte[] zb = z.ToArray(); ms.Write(zb, 0, zb.Length); w("\r\nendstream\nendobj\n");
            obj += 2;
        }
        w("trailer\n<<>>\n%%EOF\n");
        return ms.ToArray();
    }

    static string[] I(int x, int y, string t) { return new string[] { x.ToString(), y.ToString(), t }; }

    // one series block: title, cars, licence, pattern, then the week rows (date, track - layout, length)
    static void Series(List<string[]> pg, ref int y, string title, string[] carLines, string lic, string freq, string[][] weeks)
    {
        pg.Add(I(58, y, title)); y -= 14;
        foreach (string cl in carLines) { pg.Add(I(58, y, cl)); y -= 14; }
        pg.Add(I(58, y, lic)); y -= 14;
        pg.Add(I(58, y, freq)); y -= 12;
        pg.Add(I(58, y, "Min entries for official: 6 | Split at: 20 | Drops: 4")); y -= 12;
        pg.Add(I(58, y, "Penalty every 17 incidents. DQ at 25 incidents.")); y -= 20;
        foreach (string[] wk in weeks)
        {
            pg.Add(I(58, y, "Week " + wk[0] + " (" + wk[1] + ")")); pg.Add(I(158, y, wk[2])); pg.Add(I(358, y, "70F/21C, Rain chance None, Rolling")); pg.Add(I(518, y, wk[3])); y -= 9;
            pg.Add(I(158, y, "(2026-10-10 11:30 1x)")); pg.Add(I(358, y, "start, Local enforced cautions.")); y -= 24;
        }
        y -= 10;
    }

    public static byte[] FixturePdf()
    {
        List<string[]> pg = new List<string[]>(); int y = 740;
        pg.Add(I(302, 18, "1"));
        string[][] wk = new string[][] { new string[] { "1", "2026-10-06", "Silverstone Circuit - Grand Prix", "20 mins" }, new string[] { "2", "2026-10-13", "Circuit Zandvoort - Grand Prix", "20 mins" } };
        Series(pg, ref y, "Alpha GT3 Challenge by Foo - 2026 Season 4", new string[] { "BMW M4 GT3 EVO, Porsche 911 GT3 R (992), Ferrari", "296 GT3, Lamborghini Huracán GT3 EVO" }, "Class C (4.0) --> Pro/WC (4.0)", "Races every 2 hours at :15 past", wk);
        Series(pg, ref y, "Bravo Rookie Cup - 2026 Season 4", new string[] { "Mini Stock" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races hourly at :45", new string[][] { new string[] { "1", "2026-10-06", "Silverstone Circuit - Grand Prix", "12 laps" }, new string[] { "2", "2026-10-13", "Road Atlanta - Full Course", "12 laps" } });
        List<string[]> pg2 = new List<string[]>(); y = 740;
        pg2.Add(I(302, 18, "2"));
        Series(pg2, ref y, "Charlie Endurance - 2026 Season 4", new string[] { "BMW M4 GT3 EVO" }, "Class B (4.0) --> Pro/WC (4.0)", "Races Saturday at 7 & 17:00 GMT & Sunday at 0 GMT", new string[][] { new string[] { "1", "2026-10-06", "Road Atlanta - Full Course", "240 mins" } });
        Series(pg2, ref y, "Delta Draft - 2026 Season 4", new string[] { "See race week for cars in use that week." }, "Rookie (4.0) --> Pro/WC (4.0)", "Races every hour on the hour", new string[][] { new string[] { "1", "2026-10-06", "Silverstone Circuit - Ruf RT 12R Track", "20 mins" } });
        Series(pg2, ref y, "Echo Mini Cup - 2026 Season 4", new string[] { "Mini Stock" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races hourly at :45", new string[][] { new string[] { "1", "2026-10-06", "Silverstone Circuit - Grand Prix", "12 laps" } });
        Series(pg2, ref y, "Foxtrot Slots - 2026 Season 4", new string[] { "Mini Stock" }, "Rookie (1.0) --> Pro/WC (4.0)", "5 Timeslots Per Week", new string[][] { new string[] { "1", "2026-10-06", "Silverstone Circuit - Grand Prix", "12 laps" } });
        return MakePdf(new List<List<string[]>> { pg, pg2 });
    }

    public static readonly string[][] S4Expect = new string[][] {
        new string[] { "GT3 Challenge Fixed by Fanatec", "BMW M4 GT3 EVO", "Silverstone Circuit", "Races every 2 hours at :15 past" },
        new string[] { "Production Car Challenge by Sim-Lab", "Mini Stock", "Road Atlanta", "Races hourly at :45" },
        new string[] { "IMSA iRacing Series", "Ferrari 296 GT3", "Circuit de Spa-Francorchamps", "Races Saturday at 17:00 GMT" },
        new string[] { "Porsche Cup", "Porsche 911 GT3 R (992)", "Silverstone Circuit", "Races every 2 hours on the hour" },
        new string[] { "Ferrari Challenge", "Ferrari 296 GT3", "Road Atlanta", "Races hourly at :30" },
        new string[] { "Global Mazda Cup", "Global Mazda MX-5 Cup", "Silverstone Circuit", "Races every 30 minutes" },
        new string[] { "Formula Vee", "Formula Vee - Classic", "Road Atlanta", "Races hourly at :15" },
        new string[] { "TCR Challenge", "Audi RS3 LMS Gen2 TCR", "Silverstone Circuit", "Races every 2 hours at :45 past" },
        new string[] { "Skip Barber", "Skip Barber Formula 2000", "Road Atlanta", "Races Thursday at 18 GMT" },
        new string[] { "Spec Racer Ford", "SCCA Spec Racer Ford", "Silverstone Circuit", "Races every hour on the hour" }
    };

    static string[][] OneWeek(string track) { return new string[][] { new string[] { "1", "2026-10-06", track, "20 mins" } }; }

    public static byte[] S4FixturePdf()
    {
        List<string[]> p1 = new List<string[]>(); int y = 740; p1.Add(I(302, 18, "1"));
        Series(p1, ref y, "GT3 Challenge Fixed by Fanatec - 2026 Season 4", new string[] { "BMW M4 GT3 EVO" }, "Class C (4.0) --> Pro/WC (4.0)", "Races every 2 hours at :15 past", OneWeek("Silverstone Circuit - Grand Prix"));
        Series(p1, ref y, "Production Car Challenge by Sim-Lab - 2026 Season 4", new string[] { "Mini Stock" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races hourly at :45", OneWeek("Road Atlanta - Full Course"));
        Series(p1, ref y, "IMSA iRacing Series - 2026 Season 4", new string[] { "Ferrari 296 GT3" }, "Class B (4.0) --> Pro/WC (4.0)", "Races Saturday at 17:00 GMT", OneWeek("Circuit de Spa-Francorchamps - Grand Prix Pits"));
        Series(p1, ref y, "Porsche Cup - 2026 Season 4", new string[] { "Porsche 911 GT3 R (992)" }, "Class C (4.0) --> Pro/WC (4.0)", "Races every 2 hours on the hour", OneWeek("Silverstone Circuit - Grand Prix"));
        List<string[]> p2 = new List<string[]>(); y = 740; p2.Add(I(302, 18, "2"));
        Series(p2, ref y, "Ferrari Challenge - 2026 Season 4", new string[] { "Ferrari 296 GT3" }, "Class C (4.0) --> Pro/WC (4.0)", "Races hourly at :30", OneWeek("Road Atlanta - Full Course"));
        Series(p2, ref y, "Global Mazda Cup - 2026 Season 4", new string[] { "Global Mazda MX-5 Cup" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races every 30 minutes", OneWeek("Silverstone Circuit - Grand Prix"));
        Series(p2, ref y, "Formula Vee - 2026 Season 4", new string[] { "Formula Vee - Classic" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races hourly at :15", OneWeek("Road Atlanta - Full Course"));
        Series(p2, ref y, "TCR Challenge - 2026 Season 4", new string[] { "Audi RS3 LMS Gen2 TCR" }, "Class D (4.0) --> Pro/WC (4.0)", "Races every 2 hours at :45 past", OneWeek("Silverstone Circuit - Grand Prix"));
        List<string[]> p3 = new List<string[]>(); y = 740; p3.Add(I(302, 18, "3"));
        Series(p3, ref y, "Skip Barber - 2026 Season 4", new string[] { "Skip Barber Formula 2000" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races Thursday at 18 GMT", OneWeek("Road Atlanta - Full Course"));
        Series(p3, ref y, "Spec Racer Ford - 2026 Season 4", new string[] { "SCCA Spec Racer Ford" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races every hour on the hour", OneWeek("Silverstone Circuit - Grand Prix"));
        return MakePdf(new List<List<string[]>> { p1, p2, p3 });
    }

    public static string S4HtmlTable()
    {
        StringBuilder sb = new StringBuilder("<html><body><table>");
        foreach (string[] e in S4Expect)
        {
            sb.Append("<tr><td>").Append(e[0]).Append(" - 2026 Season 4</td><td>").Append(e[1]).Append("</td><td>Class C (4.0)</td><td>").Append(e[3]).Append("</td></tr>");
            sb.Append("<tr><td>Week 1 (2026-10-06)</td><td>").Append(e[2]).Append(" - Grand Prix</td><td>70F</td><td>20 mins</td></tr>");
        }
        return sb.Append("</table></body></html>").ToString();
    }

    public static string Absent2027Html()
    {
        return "<html><head><title>iRacing 2027 Season 1</title></head><body><p>The 2027 Season 1 schedule has not been published.</p></body></html>";
    }

    // ---------------------------------------------------------------- the pure parts
    static void Unit()
    {
        Console.WriteLine("1. reading a schedule PDF");
        List<OfSeries> ser = OfficialCore.ParseSeason(PdfText.Extract(FixturePdf()));
        Check("six series found in the pretend PDF (found " + ser.Count + ")", ser.Count == 6);
        OfSeries al = ser.Count > 0 ? ser[0] : new OfSeries();
        Check("series name, short name without the season, and licence class", al.Name == "Alpha GT3 Challenge by Foo - 2026 Season 4" && al.Short == "Alpha GT3 Challenge by Foo" && al.Lic == "C");
        Check("cars wrapped over two lines are put back together, accents kept (4 cars: " + string.Join(" / ", al.Cars.ToArray()) + ")", al.Cars.Count == 4 && al.Cars[2] == "Ferrari 296 GT3" && al.Cars[3].StartsWith("Lamborghini Hurac"));
        Check("the repeat pattern text is kept", al.Freq == "Races every 2 hours at :15 past");
        Check("two weeks, each with a track, a layout and a length", al.Weeks.Count == 2 && al.Weeks[0].Track == "Silverstone Circuit" && al.Weeks[0].Layout == "Grand Prix" && al.Weeks[1].Track == "Circuit Zandvoort" && al.Weeks[0].Length == "20 mins");
        Check("a week starts on its Tuesday at midnight UTC", al.Weeks[0].Start == U("2026-10-06 00:00") && al.Weeks[0].Start.DayOfWeek == DayOfWeek.Tuesday);
        Check("licence letters: Rookie = R, Class B = B", ser[1].Lic == "R" && ser[2].Lic == "B");
        Check("'See race week for cars' means no car list", ser[3].Cars.Count == 0 && !ser[3].CarsKnown);
        Check("every series has a stable id (o + 8 hex) and they differ", ser.All(delegate (OfSeries s) { return System.Text.RegularExpressions.Regex.IsMatch(s.Id, "^o[0-9a-f]{8}$"); }) && ser.Select(delegate (OfSeries s) { return s.Id; }).Distinct().Count() == ser.Count);
        Check("short names drop the season and the doubled words (as in the real PDF)",
            OfficialCore.ShortName("NASCAR Class A Series - Fixed - 2026 Season 4 Fixed") == "NASCAR Class A Series - Fixed" && OfficialCore.ShortName("GT3 Challenge Fixed by Fanatec - 2026 Season 4") == "GT3 Challenge Fixed by Fanatec"
            && OfficialCore.ShortName("NASCAR iRacing Class B Series Series - 2026 Season") == "NASCAR iRacing Class B Series");
        Check("garbage is not a schedule (no series, no crash)", OfficialCore.ParseSeason(PdfText.Extract(new byte[] { 1, 2, 3, 4, 5 })).Count == 0);

        Console.WriteLine("2. repeat patterns -> start times (UTC)");
        Func<string, string, string, string> proj = delegate (string text, string from, string to) { return Times(OfficialCore.Project(OfficialCore.ParsePattern(text), U(from), U(to))); };
        Check("every 2 hours at :15 past = even UTC hours, and it is marked est (parity is not stated)", proj("Races every 2 hours at :15 past", "2026-10-10 00:00", "2026-10-10 06:00") == "Sat 00:15 Sat 02:15 Sat 04:15" && OfficialCore.ParsePattern("Races every 2 hours at :15 past").Est);
        Check("every 2 hours on the hour", proj("Races every 2 hours on the hour", "2026-10-10 00:00", "2026-10-10 06:00") == "Sat 00:00 Sat 02:00 Sat 04:00");
        Check("'every odd 2 hours' is odd hours and NOT est", proj("Races every odd 2 hours on the hour", "2026-10-10 00:00", "2026-10-10 06:00") == "Sat 01:00 Sat 03:00 Sat 05:00" && !OfficialCore.ParsePattern("Races every odd 2 hours on the hour").Est);
        Check("'every even 2 hours at :30 past'", proj("Races every even 2 hours at :30 past", "2026-10-10 00:00", "2026-10-10 06:00") == "Sat 00:30 Sat 02:30 Sat 04:30");
        Check("hourly at :45 past is exact (not est)", proj("Races hourly at :45 past", "2026-10-10 00:00", "2026-10-10 03:00") == "Sat 00:45 Sat 01:45 Sat 02:45" && !OfficialCore.ParsePattern("Races hourly at :45 past").Est);
        Check("every 30 minutes", proj("Races every 30 minutes", "2026-10-10 00:00", "2026-10-10 02:00") == "Sat 00:00 Sat 00:30 Sat 01:00 Sat 01:30");
        Check("every 30 minutes at :15 & :45", proj("Races every 30 minutes at :15 & :45", "2026-10-10 00:00", "2026-10-10 02:00") == "Sat 00:15 Sat 00:45 Sat 01:15 Sat 01:45");
        Check("'15 past every 2 hours' and '45 past every 2 hours'", proj("Races at 15 past every 2 hours", "2026-10-10 00:00", "2026-10-10 05:00") == "Sat 00:15 Sat 02:15 Sat 04:15" && proj("Races 45 past every 2 hours", "2026-10-10 00:00", "2026-10-10 05:00") == "Sat 00:45 Sat 02:45 Sat 04:45");
        Check("'Every hour on the :30' and 'every hour at half past'", proj("Every hour on the :30", "2026-10-10 00:00", "2026-10-10 02:00") == "Sat 00:30 Sat 01:30" && proj("Races every hour at half past", "2026-10-10 00:00", "2026-10-10 02:00") == "Sat 00:30 Sat 01:30");
        Check("'at :15 and :45' (every hour)", proj("Races at :15 and :45", "2026-10-10 00:00", "2026-10-10 02:00") == "Sat 00:15 Sat 00:45 Sat 01:15 Sat 01:45");
        Check("a window starting mid-hour only returns later starts", proj("Races hourly at :45", "2026-10-10 05:46", "2026-10-10 07:00") == "Sat 06:45");
        Check("fixed days: Thursday 10 & 18 GMT and Friday 00 & 3 GMT", proj("Races Thursday at 10 & 18 GMT and Friday at 00 & 3 GMT", "2026-10-08 00:00", "2026-10-10 00:00") == "Thu 10:00 Thu 18:00 Fri 00:00 Fri 03:00");
        Check("fixed days: 'Thur & Sat at 10, 19 GMT & Fri & Sun at 1,4 GMT'", proj("Races Thur & Sat at 10, 19 GMT & Fri & Sun at 1,4 GMT", "2026-10-08 00:00", "2026-10-12 00:00") == "Thu 10:00 Thu 19:00 Fri 01:00 Fri 04:00 Sat 10:00 Sat 19:00 Sun 01:00 Sun 04:00");
        Check("fixed days: 'Weds 2 GMT, Sat 8 GMT, Sun 19 GMT, & Mon at 18 GMT'", proj("Races Weds 2 GMT, Sat 8 GMT, Sun 19 GMT, & Mon at 18 GMT", "2026-10-07 00:00", "2026-10-13 00:00") == "Wed 02:00 Sat 08:00 Sun 19:00 Mon 18:00");
        Check("fixed days with 17:00 written out", proj("Races on Saturday at 7 & 17:00 GMT & Sunday at 0 & 13 GMT", "2026-10-10 00:00", "2026-10-12 00:00") == "Sat 07:00 Sat 17:00 Sun 00:00 Sun 13:00");
        OfPattern alt = OfficialCore.ParsePattern("Races every other Saturday at 4 & 15 GMT and Sunday at 0 GMT, 20 GMT");
        Check("'every other Saturday' is est, and 'Sunday at 0 GMT, 20 GMT' keeps both hours", alt.Ok && alt.Est && Times(OfficialCore.Project(alt, U("2026-10-10 00:00"), U("2026-10-12 00:00"))) == "Sat 04:00 Sat 15:00 Sun 00:00 Sun 20:00");
        Check("an event week dated on its own Saturday is exact even for \"every other Saturday\"; a Tuesday week stays est", EstOf("Races every other Saturday at 4 & 15 GMT", "2026-10-10") == false && EstOf("Races every other Saturday at 4 & 15 GMT", "2026-10-06") == true);
        Check("'5 Timeslots Per Week' and empty text cannot be projected (not guessed)", !OfficialCore.ParsePattern("5 Timeslots Per Week").Ok && !OfficialCore.ParsePattern("").Ok);
        Check("a qualifying clause after | is ignored", proj("Races on every hour on the hour | Qualifying every hour at :30", "2026-10-10 00:00", "2026-10-10 02:00") == "Sat 00:00 Sat 01:00");

        Console.WriteLine("3. what Peter owns, from folder lists");
        OfficialCore.OwnedMap o = OfficialCore.BuildOwned(new string[] { "bmwm4gt3", "porsche992rgt3", "ministock", "lamborghinievogt3", "stockcars\\chevycamarozl12022", "mystery\\car" }, new string[] { "silverstone", "roadatlanta", "lemans", "nonesuch" }, null, null);
        Check("a car folder gives its iRacing names (BMW M4 GT3 EVO, Porsche 911 GT3 R (992))", OfficialCore.OwnsCar(o, "BMW M4 GT3 EVO") && OfficialCore.OwnsCar(o, "Porsche 911 GT3 R (992)"));
        Check("spelling differences do not matter (accent, case, spaces)", OfficialCore.OwnsCar(o, "Lamborghini Huracán GT3 EVO") && OfficialCore.OwnsCar(o, "lamborghini huracan gt3 evo"));
        Check("a sub-folder car is its own car (Next Gen Camaro yes, Next Gen Mustang no)", OfficialCore.OwnsCar(o, "NASCAR Cup Series Next Gen Chevrolet Camaro ZL1") && !OfficialCore.OwnsCar(o, "NASCAR Cup Series Next Gen Ford Mustang"));
        Check("cars he does not have are not owned", !OfficialCore.OwnsCar(o, "Ferrari 296 GT3") && !OfficialCore.OwnsCar(o, "McLaren 720S GT3 EVO"));
        Check("tracks: Silverstone yes, Zandvoort no, Le Mans by its long name", OfficialCore.OwnsTrack(o, "Silverstone Circuit") && !OfficialCore.OwnsTrack(o, "Circuit Zandvoort") && OfficialCore.OwnsTrack(o, "Circuit des 24 Heures du Mans"));
        Check("folders we cannot name are listed, not guessed (mystery\\car, nonesuch)", o.UnknownCars.Contains("mystery\\car") && o.UnknownTracks.Contains("nonesuch") && o.UnknownCars.Count == 1);
        OfficialCore.OwnedMap old = OfficialCore.BuildOwned(new string[] { "porsche911rgt3" }, new string[0], null, null);
        Check("the old 991 GT3 R does not stand in for the 992 (no prefix guessing)", OfficialCore.OwnsCar(old, "Porsche 911 GT3 R") && !OfficialCore.OwnsCar(old, "Porsche 911 GT3 R (992)"));
        Dictionary<string, string> learned = new Dictionary<string, string>(); learned["mystery"] = "Mystery Racer 9000";
        OfficialCore.OwnedMap lo = OfficialCore.BuildOwned(new string[] { "mystery" }, new string[0], learned, null);
        Check("a name iRacing gave the car in his own session is used for an unknown folder", OfficialCore.OwnsCar(lo, "Mystery Racer 9000") && lo.UnknownCars.Count == 0);

        Console.WriteLine("4. which races he can enter");
        OfficialCore.OwnedMap own = OfficialCore.BuildOwned(new string[] { "bmwm4gt3", "ministock", "rufrt12r" }, new string[] { "silverstone", "roadatlanta" }, null, null);
        OfficialCore.Query q = new OfficialCore.Query(); q.Owned = own; q.RoadLic = "C"; q.OvalLic = "R"; q.DirtLic = "R";
        OfficialCore.Why why = new OfficialCore.Why();
        List<OfRace> r = OfficialCore.Upcoming(ser, q, U("2026-10-10 00:00"), U("2026-10-11 00:00"), why);
        Func<string, List<OfRace>> of = delegate (string key) { return r.Where(delegate (OfRace x) { return x.S.Short.StartsWith(key); }).ToList(); };
        Check("Alpha (owns BMW M4 GT3 EVO, Silverstone this week, licence C ok): 12 starts, all est", of("Alpha").Count == 12 && of("Alpha").All(delegate (OfRace x) { return x.Est; }) && of("Alpha")[0].Utc == U("2026-10-10 00:15"));
        Check("Bravo: 24 starts at :45, not est", of("Bravo").Count == 24 && of("Bravo").All(delegate (OfRace x) { return !x.Est && x.Utc.Minute == 45; }));
        Check("Charlie is Class B and his road licence is C: left out", of("Charlie").Count == 0 && why.Licence >= 1);
        q.RoadLic = "B"; List<OfRace> rb = OfficialCore.Upcoming(ser, q, U("2026-10-10 00:00"), U("2026-10-11 00:00"), null);
        Check("with a B licence Charlie shows: Saturday 07:00 and 17:00", rb.Where(delegate (OfRace x) { return x.S.Short.StartsWith("Charlie"); }).Select(delegate (OfRace x) { return x.Utc.ToString("HH:mm"); }).SequenceEqual(new string[] { "07:00", "17:00" }));
        q.RoadLic = "C";
        Check("Delta (no car list: his Ruf RT 12R is named in the week's track cell): 24 starts", of("Delta").Count == 24 && OfficialCore.OwnedCarsOf(of("Delta")[0].S, of("Delta")[0].W, own)[0] == "Ruf RT 12R");
        Check("Foxtrot has no usable times: not listed, and counted as such", of("Foxtrot").Count == 0 && why.NoTimes == 1);
        List<OfRace> wk2 = OfficialCore.Upcoming(ser, q, U("2026-10-12 12:00"), U("2026-10-14 12:00"), null);
        Check("the track changes on Tuesday 00:00 UTC: Alpha runs at Silverstone until Mon 24:00, then Zandvoort (not owned) = nothing", wk2.Where(delegate (OfRace x) { return x.S.Short.StartsWith("Alpha"); }).All(delegate (OfRace x) { return x.Utc < U("2026-10-13 00:00"); }) && wk2.Count(delegate (OfRace x) { return x.S.Short.StartsWith("Alpha"); }) == 6);
        Check("Bravo moves to Road Atlanta (owned) on Tuesday", wk2.Any(delegate (OfRace x) { return x.S.Short.StartsWith("Bravo") && x.Utc >= U("2026-10-13 00:00") && x.W.Track == "Road Atlanta"; }));
        q.Favs.Add(ser[5].Key);   // Foxtrot is not listed; favour Echo instead
        q.Favs.Clear(); q.Favs.Add(ser.First(delegate (OfSeries s) { return s.Short.StartsWith("Echo"); }).Key);
        List<OfRace> rf = OfficialCore.Upcoming(ser, q, U("2026-10-10 00:00"), U("2026-10-10 01:00"), null);
        int ie = rf.FindIndex(delegate (OfRace x) { return x.S.Short.StartsWith("Echo"); }), ib = rf.FindIndex(delegate (OfRace x) { return x.S.Short.StartsWith("Bravo"); });
        Check("same start time: the favourite comes first (Echo before Bravo at 00:45)", ie >= 0 && ib >= 0 && ie < ib && rf[ie].Utc == rf[ib].Utc);
        Check("the list is in time order", r.Zip(r.Skip(1), delegate (OfRace x, OfRace y) { return x.Utc <= y.Utc; }).All(delegate (bool b) { return b; }));
        Check("licence: C 2.54 -> C; Rookie / unknown pass; a lower class does not", OfficialCore.LicLetter("C 2.54") == "C" && OfficialCore.LicOk("C", "C") && !OfficialCore.LicOk("C", "B") && OfficialCore.LicOk("", "A") && OfficialCore.LicOk("R", "R") && !OfficialCore.LicOk("R", "D"));
        Check("oval and dirt are told apart from road by the track name", OfficialCore.Category(ser[0], new OfWeek { Track = "Charlotte Motor Speedway", Layout = "Oval" }) == "oval" && OfficialCore.Category(ser[0], new OfWeek { Track = "Lanier National Speedway", Layout = "Dirt" }) == "dirt" && OfficialCore.Category(ser[0], ser[0].Weeks[0]) == "road");

        Console.WriteLine("series eligibility");
        DateTime nowH = U("2026-10-10 12:00");
        List<OfficialCore.SessionHint> sess = new List<OfficialCore.SessionHint>();
        OfficialCore.SessionHint recent = new OfficialCore.SessionHint(); recent.When = U("2026-09-20 12:00"); recent.Series = "Alpha GT3 Challenge by Foo - 2026 Season 4"; sess.Add(recent);
        OfficialCore.SessionHint oldSess = new OfficialCore.SessionHint(); oldSess.When = U("2026-06-01 12:00"); oldSess.Series = "Bravo Rookie Cup - 2026 Season 4"; sess.Add(oldSess);
        HashSet<string> k1 = OfficialCore.HisSeriesKeys(null, sess, nowH);
        Check("recent included", k1.Contains(OfficialCore.Norm("Alpha GT3 Challenge by Foo")));
        Check("older excluded", !k1.Contains(OfficialCore.Norm("Bravo Rookie Cup")));
        HashSet<string> k2 = OfficialCore.HisSeriesKeys(new string[] { "Echo Mini Cup" }, sess, nowH);
        Check("favourite included", k2.Contains(OfficialCore.Norm("Echo Mini Cup")));

        Console.WriteLine("ownership");
        OfficialCore.OwnedMap ow = OfficialCore.BuildOwned(new string[] { "bmwm4gt3" }, new string[] { "silverstone" }, null, null);
        Check("installed car", OfficialCore.OwnsCar(ow, "BMW M4 GT3 EVO"));
        Check("installed track", OfficialCore.OwnsTrack(ow, "Silverstone Circuit"));
        Check("non-installed item rejected", !OfficialCore.OwnsCar(ow, "Ferrari 296 GT3") && !OfficialCore.OwnsTrack(ow, "Circuit Zandvoort"));

        Console.WriteLine("next race");
        TimeZoneInfo gmt = TimeZoneInfo.FindSystemTimeZoneById("GMT Standard Time");
        OfPattern cad = OfficialCore.ParsePattern("Races every 2 hours at :15 past");
        List<DateTime> slots = OfficialCore.Project(cad, U("2026-10-10 00:00"), U("2026-10-10 06:00"));
        Check("UTC cadence projection", slots.Count == 3 && slots[0] == U("2026-10-10 00:15") && slots[2] == U("2026-10-10 04:15"));
        DateTime springUtc = new DateTime(2026, 3, 29, 1, 30, 0, DateTimeKind.Utc);
        DateTime springLocal = TimeZoneInfo.ConvertTimeFromUtc(springUtc, gmt);
        Check("DST spring", springLocal.Hour == 2 && OfficialCore.LocalStart(springUtc, gmt) == springLocal.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture));
        DateTime autumnUtc = new DateTime(2026, 10, 25, 1, 30, 0, DateTimeKind.Utc);
        DateTime autumnLocal = TimeZoneInfo.ConvertTimeFromUtc(autumnUtc, gmt);
        Check("DST autumn", OfficialCore.LocalStart(autumnUtc, gmt) == autumnLocal.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture));
        Check("local date/time", OfficialCore.LocalStart(U("2026-10-10 16:00"), gmt) == TimeZoneInfo.ConvertTimeFromUtc(U("2026-10-10 16:00"), gmt).ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture));
        Check("seconds never negative", OfficialCore.CountdownSeconds(U("2026-10-10 12:00"), U("2026-10-10 13:00"), gmt) == 0);
        OfPattern none = OfficialCore.ParsePattern("5 Timeslots Per Week");
        Check("unknown cadence gives no race", !none.Ok && OfficialCore.Project(none, U("2026-10-10 00:00"), U("2026-10-11 00:00")).Count == 0);
    }

    static bool EstOf(string freq, string weekStart)
    {
        OfSeries s = new OfSeries(); s.Id = "o00000001"; s.Short = "X"; s.Key = "x"; s.Freq = freq; s.Lic = "R"; s.Cars.Add("Mini Stock");
        OfWeek w = new OfWeek(); w.N = 1; w.Start = U(weekStart + " 00:00"); w.Track = "Silverstone Circuit"; s.Weeks.Add(w);
        OfficialCore.Query q = new OfficialCore.Query(); q.Owned = OfficialCore.BuildOwned(new string[] { "ministock" }, new string[] { "silverstone" }, null, null);
        List<OfRace> r = OfficialCore.Upcoming(new List<OfSeries> { s }, q, w.Start, w.Start.AddDays(7), null);
        return r.Count > 0 && r[0].Est;
    }

    // ---------------------------------------------------------------- irdash's side
    static Dictionary<string, object> Obj(object o) { return o as Dictionary<string, object>; }
    static object[] Arr(object o) { ArrayList l = o as ArrayList; if (l != null) return l.ToArray(); return o as object[]; }
    static string S(object o) { return Convert.ToString(o, CultureInfo.InvariantCulture); }
    static Dictionary<string, object> Parse(string json) { JavaScriptSerializer js = new JavaScriptSerializer(); js.MaxJsonLength = int.MaxValue; return js.DeserializeObject(json) as Dictionary<string, object>; }

    static void Glue(string root)
    {
        string dir = Path.Combine(root, @"data\official");
        OfInit(dir);
        Console.WriteLine("5. irdash: nothing loaded yet");
        Dictionary<string, object> j = Parse(Official.Json("2026-10-10T16:00:00Z"));
        Check("before any schedule is loaded the answer says so and has no days", S(j["ready"]) == "True" && S(j["loaded"]) == "False" && S(j["msg"]).Length > 5);

        Console.WriteLine("6. importing the schedule");
        Official.MinSeries = 3;
        string pdf = Path.Combine(dir, "fixture.pdf"); File.WriteAllBytes(pdf, FixturePdf());
        string m1 = Official.ImportPath(pdf, "fixture");
        Check("the pretend PDF is read (6 series)" + (m1 == null ? "" : " - " + m1), m1 == null && File.Exists(Path.Combine(dir, "season.json")));
        string junk = Path.Combine(dir, "junk.pdf"); File.WriteAllBytes(junk, Encoding.ASCII.GetBytes("%PDF-1.4 " + new string('x', 3000)));
        string why = Official.ImportPath(junk, "junk");
        Check("a PDF that is not a schedule is refused with a reason, and the good one stays", why != null && why.Length > 5 && Parse(Official.Json("2026-10-10T16:00:00Z"))["loaded"].ToString() == "True");

        Console.WriteLine("7. the answer for the home screen (Saturday 12:00 local)");
        string nowIso = "2026-10-10T16:00:00Z";
        j = Parse(Official.Json(nowIso));
        Check("loaded, season name read from the titles, ends on a Monday night", S(j["loaded"]) == "True" && S(Obj(j["season"])["name"]) == "2026 Season 4" && S(Obj(j["season"])["ends"]) == "2026-10-20");
        Check("road licence is read from the career cache (C), oval and dirt are assumed Rookie", S(Obj(j["licence"])["road"]) == "C" && S(Obj(j["licence"])["oval"]) == "R" && S(Obj(j["licence"])["ovalKnown"]) == "False");
        object[] days = Arr(j["days"]);
        TimeZoneInfo tz = TimeZoneInfo.Local; DateTime nowLocal = TimeZoneInfo.ConvertTimeFromUtc(U("2026-10-10 16:00"), tz);
        Check("days: today, and Sunday (today is Saturday here), in that order", S(Obj(days[0])["key"]) == "today" && days.Length == 2 && S(Obj(days[1])["key"]) == "sunday" && S(j["view"]) == "weekend" || nowLocal.DayOfWeek != DayOfWeek.Saturday);
        object[] rows = Arr(Obj(days[0])["rows"]);
        Check("today has rows, every one for a car and a track he owns (Alpha, Bravo, Delta, Echo; not Charlie: Class B)", rows.Length >= 3 && rows.All(delegate (object x) { string s = S(Obj(x)["series"]); return s.StartsWith("Alpha") || s.StartsWith("Bravo") || s.StartsWith("Delta") || s.StartsWith("Echo"); }));
        Check("each row carries start (UTC ISO), est flag, car, track, layout, length, licence, id", rows.All(delegate (object x) { Dictionary<string, object> d = Obj(x); return S(d["t"]).EndsWith("Z") && S(d["car"]).Length > 0 && S(d["track"]).Length > 0 && S(d["len"]).Length > 0 && S(d["lic"]).Length == 1 && S(d["id"]).StartsWith("o"); }));
        Check("nothing starts in the past: every row is at or after 'now'", rows.All(delegate (object x) { return DateTime.Parse(S(Obj(x)["t"]), CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal) >= U("2026-10-10 16:00"); }));
        Dictionary<string, object> alpha = rows.Select(Obj).FirstOrDefault(delegate (Dictionary<string, object> d) { return S(d["series"]).StartsWith("Alpha"); });
        Dictionary<string, object> bravo = rows.Select(Obj).FirstOrDefault(delegate (Dictionary<string, object> d) { return S(d["series"]).StartsWith("Bravo"); });
        Check("Alpha's start is est (2-hourly, parity guessed), Bravo's is not", alpha != null && S(alpha["est"]) == "True" && bravo != null && S(bravo["est"]) == "False");
        TimeZoneInfo tzRow = TimeZoneInfo.Local;
        DateTime alphaUtc = DateTime.Parse(S(alpha["t"]), CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal);
        Check("ownedCar ownedTrack localStart countdownSeconds cadence match the fixture", S(alpha["ownedCar"]) == "True" && S(alpha["ownedTrack"]) == "True" && S(alpha["localStart"]) == OfficialCore.LocalStart(alphaUtc, tzRow) && Convert.ToInt32(alpha["countdownSeconds"]) == OfficialCore.CountdownSeconds(alphaUtc, U("2026-10-10 16:00"), tzRow) && Convert.ToInt32(alpha["countdownSeconds"]) >= 0 && S(alpha["cadence"]).Length > 0);
        Check("deck list: one entry per series, soonest first within the favourites-first rule, with ids and tiny names", Arr(j["deck"]).Length == 4 && Arr(j["deck"]).All(delegate (object x) { return S(Obj(x)["tiny"]).Length > 0; }));
        Check("what was left out is counted: Charlie by licence", Convert.ToInt32(Obj(j["left"])["licence"]) >= 1 && Convert.ToInt32(Obj(j["left"])["noTimes"]) == 1);

        Console.WriteLine("8. favourites");
        string idB = S(bravo["id"]);
        Check("star Bravo: accepted", Official.Do("offav", idB));
        string[] favLines = File.ReadAllLines(Path.Combine(dir, "favourites.ini")).Where(delegate (string l) { return l.Trim().Length > 0 && !l.StartsWith(";"); }).ToArray();
        Check("favourites.ini holds the series name without the season", favLines.Length == 1 && favLines[0] == "Bravo Rookie Cup");
        j = Parse(Official.Json(nowIso)); rows = Arr(Obj(Arr(j["days"])[0])["rows"]);
        Check("Bravo is now a favourite and the first row of today", S(Obj(rows[0])["series"]).StartsWith("Bravo") && S(Obj(rows[0])["fav"]) == "True");
        Check("the top favourite's next race is in the header data (next)", j["next"] != null && S(Obj(j["next"])["series"]).StartsWith("Bravo"));
        Check("un-star: the line goes and the favourite flag with it", Official.Do("offav", idB) && !File.ReadAllText(Path.Combine(dir, "favourites.ini")).Contains("Bravo Rookie Cup") && NotFavNext(Parse(Official.Json(nowIso))));
        Check("a hand-edited favourites.ini is picked up (Notepad)", Hand(dir, "Echo Mini Cup") && Parse(Official.Json(nowIso))["next"] != null && S(Obj(Parse(Official.Json(nowIso))["next"])["series"]).StartsWith("Echo"));
        File.WriteAllText(Path.Combine(dir, "favourites.ini"), "");

        Console.WriteLine("9. the whitelist");
        Check("there is no register / join / withdraw command at all", !Official.Handles("ofregister") && !Official.Handles("ofjoin") && !Official.Handles("ofwithdraw") && !Official.Handles("ofpay"));
        Check("a star needs a real series id (no path tricks, no empty, no upper case)", !Official.Do("offav", "") && !Official.Do("offav", "..\\..\\x") && !Official.Do("offav", "o12") && !Official.Do("offav", "oABCDEF12") && !Official.Do("offav", "o00000000"));
        Check("the UI-touching commands refuse while a session is on", Dry());

        Console.WriteLine("10. ownership overrules: iRacing's own list said Mini Stock is not his");
        File.WriteAllText(Path.Combine(dir, "owned-ui.json"), "{\"checkedAt\":\"2026-10-10T00:00:00Z\",\"cars\":{\"Mini Stock\":false,\"BMW M4 GT3 EVO\":true},\"tracks\":{}}");
        Official.Do("ofrefresh", "");
        j = Parse(Official.Json(nowIso)); rows = Arr(Obj(Arr(j["days"])[0])["rows"]);
        Check("Bravo and Echo (Mini Stock) are gone from today, Alpha stays", !rows.Any(delegate (object x) { string s = S(Obj(x)["series"]); return s.StartsWith("Bravo") || s.StartsWith("Echo"); }) && rows.Any(delegate (object x) { return S(Obj(x)["series"]).StartsWith("Alpha"); }));
        Check("owned.json is written and lists the folder it could not name", File.ReadAllText(Path.Combine(dir, "owned.json")).Contains("mystery") && S(Obj(Parse(File.ReadAllText(Path.Combine(dir, "owned.json"))))["checkedInIRacing"]) == "2");
        File.Delete(Path.Combine(dir, "owned-ui.json")); Official.Do("ofrefresh", "");

        Console.WriteLine("11. weekdays, Friday evening, and the end of the season");
        j = Parse(Official.Json("2026-10-07T16:00:00Z"));   // Wednesday noon local
        days = Arr(j["days"]);
        Check("Wednesday: today, Saturday, Sunday; view is 'today'", days.Length == 3 && S(Obj(days[1])["key"]) == "saturday" && S(Obj(days[2])["key"]) == "sunday" && S(j["view"]) == "today");
        Check("Saturday's list starts from the evening hour (18:00 local), not midnight", Arr(Obj(days[1])["rows"]).All(delegate (object x) { DateTime t = TimeZoneInfo.ConvertTimeFromUtc(DateTime.Parse(S(Obj(x)["t"]), CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal), tz); return t.Hour >= 18 || S(Obj(x)["series"]).StartsWith("Charlie"); }));
        DateTime fri = TimeZoneInfo.ConvertTimeToUtc(new DateTime(2026, 10, 9, 18, 30, 0, DateTimeKind.Unspecified), tz);
        j = Parse(Official.Json(fri.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture)));
        Check("Friday 18:30: the weekend is the default view", S(j["view"]) == "weekend");
        j = Parse(Official.Json("2026-12-30T12:00:00Z"));
        Check("after the last week the answer says the season is over (no stale races)", S(Obj(j["season"])["over"]) == "True" && Arr(Obj(Arr(j["days"])[0])["rows"]).Length == 0);

        Console.WriteLine("12. a bad clock value does not break it");
        Check("garbage in ?now= falls back to the real clock", Parse(Official.Json("not a date"))["ready"].ToString() == "True");
    }

    static void WriteProfile(string dir, string auto, string url)
    {
        File.WriteAllText(Path.Combine(dir, "profile.ini"), "autodownload=" + auto + "\r\nscheduleurl=" + url + "\r\nevening=18\r\n");
        File.SetLastWriteTimeUtc(Path.Combine(dir, "profile.ini"), DateTime.UtcNow.AddSeconds(2));
    }

    static void Source(string root, string fixtures)
    {
        string dir = Path.Combine(root, @"data\official");
        Directory.CreateDirectory(dir);
        Directory.CreateDirectory(fixtures);
        byte[] pdf = S4FixturePdf();
        string pdfPath = Path.Combine(fixtures, "2026-s4.pdf");
        File.WriteAllBytes(pdfPath, pdf);
        File.WriteAllText(Path.Combine(fixtures, "2027-s1-absent.html"), Absent2027Html(), new UTF8Encoding(false));

        Console.WriteLine("source page PDF/fallback");
        Check("S4 PDF fixture has a PDF header", pdf.Length > 100 && pdf[0] == (byte)'%' && pdf[1] == (byte)'P');
        string pageWithPdf = "<html><body><a href=\"https://www.iracing.com/seasons/2026-s4/schedule.pdf\">Season PDF</a></body></html>";
        Check("PDF href found on the season page", OfficialCore.FindSeasonPdfHref(pageWithPdf) == "https://www.iracing.com/seasons/2026-s4/schedule.pdf");
        Check("HTML fallback: no PDF href, season table is used", OfficialCore.FindSeasonPdfHref(S4HtmlTable()).Length == 0 && OfficialCore.ParseHtmlSeason(S4HtmlTable()).Count == 10);

        OfInit(dir);
        Official.MinSeries = 10;
        WriteProfile(dir, "no", "https://www.iracing.com/seasons/2026-s4/");
        Official.TransportCalls = 0; Official.TestTransport = delegate (string u) { return Encoding.UTF8.GetBytes("should not run"); };
        string blocked = Official.FetchIfAllowed();
        Check("profile consent blocks request", blocked == "consent" && Official.TransportCalls == 0);
        Official.TestTransport = null;

        WriteProfile(dir, "yes", "https://www.iracing.com/seasons/2026-s4/");
        Dictionary<string, byte[]> bag = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
        bag["https://www.iracing.com/seasons/2026-s4/"] = Encoding.UTF8.GetBytes(pageWithPdf);
        bag["https://www.iracing.com/seasons/2026-s4/schedule.pdf"] = pdf;
        Official.TransportCalls = 0;
        Official.TestTransport = delegate (string u) { byte[] b; return bag.TryGetValue(u, out b) ? b : null; };
        try { File.Delete(Path.Combine(dir, "fetch.txt")); } catch { }
        string gotPdf = Official.FetchIfAllowed();
        Check("season page with PDF href downloads the PDF (no live HTTP)", gotPdf == null && Official.TransportCalls == 2 && File.Exists(Path.Combine(dir, "season.json")));
        Official.TestTransport = null; WriteProfile(dir, "no", "");

        WriteProfile(dir, "yes", "https://www.iracing.com/seasons/2026-s4/");
        bag.Clear();
        bag["https://www.iracing.com/seasons/2026-s4/"] = Encoding.UTF8.GetBytes(S4HtmlTable());
        Official.TransportCalls = 0;
        Official.TestTransport = delegate (string u) { byte[] b; return bag.TryGetValue(u, out b) ? b : null; };
        try { File.Delete(Path.Combine(dir, "fetch.txt")); } catch { }
        try { File.Delete(Path.Combine(dir, "season.json")); } catch { }      // W49: no schedule loaded (an ended S4 would send it on to 2027-s1)
        string gotHtml = Official.FetchIfAllowed();
        Check("HTML fallback selected only when PDF link is absent", gotHtml == null && Official.TransportCalls == 1);
        Official.TestTransport = null; WriteProfile(dir, "no", "");

        Console.WriteLine("S4 schedule fixture");
        List<OfSeries> s4 = OfficialCore.ParseSeason(PdfText.Extract(File.ReadAllBytes(pdfPath)));
        Check("S4 fixture has 10 named series", s4.Count == 10);
        for (int i = 0; i < S4Expect.Length; i++)
        {
            OfSeries s = i < s4.Count ? s4[i] : new OfSeries();
            string[] e = S4Expect[i];
            Check("S4 " + e[0] + " car", s.Cars.Count > 0 && s.Cars[0] == e[1]);
            Check("S4 " + e[0] + " track", s.Weeks.Count > 0 && s.Weeks[0].Track == e[2]);
            Check("S4 " + e[0] + " cadence", s.Freq == e[3]);
        }

        Console.WriteLine("2027 S1 absent");
        string abs = File.ReadAllText(Path.Combine(fixtures, "2027-s1-absent.html"), Encoding.UTF8);
        Check("2027 S1 remains not published", OfficialCore.SeasonPublishedState(abs) == "not published" && OfficialCore.ParseHtmlSeason(abs).Count == 0 && OfficialCore.FindSeasonPdfHref(abs).Length == 0);

        string good = File.ReadAllText(Path.Combine(dir, "season.json"), Encoding.UTF8);
        Check("prior season.json is a published S4 cache", good.IndexOf("GT3 Challenge Fixed by Fanatec", StringComparison.Ordinal) >= 0);
        Official.MinSeries = 10;
        byte[] junk = Encoding.ASCII.GetBytes("%PDF-1.4 " + new string('x', 3000));
        string junkPath = Path.Combine(dir, "malformed.pdf"); File.WriteAllBytes(junkPath, junk);
        string why = Official.ImportPath(junkPath, "malformed");
        string still = File.ReadAllText(Path.Combine(dir, "season.json"), Encoding.UTF8);
        Check("malformed fixture is refused", why != null && why.Length > 5);
        Check("prior cache retained after malformed fixture", still == good);
        Official.TestTransport = null;
        WriteProfile(dir, "no", "");
    }

    static bool NotFavNext(Dictionary<string, object> j) { return j["next"] == null || S(Obj(j["next"])["fav"]) == "False"; }

    // ---------------------------------------------------------------- W3-3: his series from his own races, and HOME's next race
    // Week 10 (10-16 Nov): the GR Cup at Road Atlanta, the Porsche Cup at Lime Rock (his two series), a Mazda Cup at Road Atlanta (a car he
    // has driven, but not his series) and a Ferrari series he has no car for. tests\home-test.ps1 takes its /official from this too (homefx).
    public static byte[] GrCupPdf()
    {
        List<string[]> pg = new List<string[]>(); int y = 740; pg.Add(I(302, 18, "1"));
        string[][] gr = new string[][] { new string[] { "9", "2026-11-03", "Silverstone Circuit - Grand Prix", "30 mins" }, new string[] { "10", "2026-11-10", "Road Atlanta - Full Course", "30 mins" }, new string[] { "11", "2026-11-17", "Silverstone Circuit - Grand Prix", "30 mins" } };
        Series(pg, ref y, "Toyota GR Cup - 2026 Season 4", new string[] { "Toyota GR86" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races every 2 hours at :15 past", gr);
        Series(pg, ref y, "Global Mazda MX-5 Cup - 2026 Season 4", new string[] { "Global Mazda MX-5 Cup" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races hourly at :10", new string[][] { new string[] { "10", "2026-11-10", "Road Atlanta - Full Course", "20 mins" } });
        List<string[]> pg2 = new List<string[]>(); y = 740; pg2.Add(I(302, 18, "2"));
        Series(pg2, ref y, "Ferrari GT3 Challenge - 2026 Season 4", new string[] { "Ferrari 296 GT3" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races every 30 minutes", new string[][] { new string[] { "10", "2026-11-10", "Road Atlanta - Full Course", "20 mins" } });
        Series(pg2, ref y, "Porsche Cup by Fanatec - 2026 Season 4", new string[] { "Porsche 911 GT3 Cup (992.1)" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races Saturday at 14 & 18 GMT", new string[][] { new string[] { "10", "2026-11-10", "Lime Rock Park - Full Course", "30 mins" } });
        return MakePdf(new List<List<string[]>> { pg, pg2 });
    }

    // a career-cache.tsv row in format 2 (the columns Career writes): file, ticks, secs, metres, laps, iR, car, track, event, name, number, licence, 2, best, fuel, fuel laps, config, track id, start ticks, session type
    static string CareerRow(string file, DateTime startUtc, string car, string track, string ev, string stype, int ir)
    {
        long t = startUtc.Ticks;
        return string.Join("\t", new string[] { file + "|1", (t + 1800L * 10000000L).ToString(), "1800", "60000", "15", ir.ToString(), car, track, ev, "Peter", "7", "D 3.10", "2", "93.8", "2.1", "14", "Full Course", "127", t.ToString(), stype });
    }

    // the pretend root: his cars and tracks, the schedule, and his career: three rated GR86 races at Road Atlanta and a rated Porsche Cup race
    // at Lime Rock in week 10 (the session calls the car "(992)", the schedule "(992.1)"), an AI race in the MX-5 at Road Atlanta (iRating 1)
    // and an MX-5 practice. No favourites file.
    static string BuildMineRoot(string root)
    {
        string dir = Path.Combine(root, @"data\official");
        Directory.CreateDirectory(dir); Directory.CreateDirectory(Path.Combine(root, "dash"));
        foreach (string c in new string[] { "toyotagr86", "mx5\\mx52016", "porsche992cup" }) { string cd = Path.Combine(root, "iRacing\\cars\\" + c); Directory.CreateDirectory(cd); File.WriteAllText(Path.Combine(cd, Path.GetFileName(c) + ".dat"), "x"); }
        foreach (string t in new string[] { "roadatlanta", "silverstone", "limerock" }) Directory.CreateDirectory(Path.Combine(root, "iRacing\\tracks\\" + t));
        File.WriteAllText(Path.Combine(dir, "profile.ini"), "iracing=" + Path.Combine(root, "iRacing") + "\r\nevening=18\r\nautodownload=no\r\nscheduleurl=\r\n");
        File.WriteAllText(Path.Combine(root, @"dash\career-cache.tsv"), string.Join("\n", new string[] {
            CareerRow("toyotagr86_roadatlanta full 2026-11-11 20-00-00.ibt", U("2026-11-11 20:00"), "Toyota GR86", "Road Atlanta", "Race", "Race", 1350),
            CareerRow("toyotagr86_roadatlanta full 2026-11-12 20-00-00.ibt", U("2026-11-12 20:00"), "Toyota GR86", "Road Atlanta", "Race", "Race", 1350),
            CareerRow("toyotagr86_roadatlanta full 2026-11-13 20-00-00.ibt", U("2026-11-13 20:00"), "Toyota GR86", "Road Atlanta", "Race", "Race", 1350),
            CareerRow("porsche992cup_limerock 2026-11-12 22-00-00.ibt", U("2026-11-12 22:00"), "Porsche 911 GT3 Cup (992)", "Lime Rock Park", "Race", "Race", 1350),
            CareerRow("mx52016_roadatlanta full 2026-11-13 18-00-00.ibt", U("2026-11-13 18:00"), "Global Mazda MX-5 Cup", "Road Atlanta", "Race", "Race", 1),
            CareerRow("mx52016_roadatlanta full 2026-11-12 18-00-00.ibt", U("2026-11-12 18:00"), "Global Mazda MX-5 Cup", "Road Atlanta", "Practice", "Practice", 1350) }) + "\n");
        OfInit(dir);
        Official.MinSeries = 2;
        string pdf = Path.Combine(dir, "grcup.pdf"); File.WriteAllBytes(pdf, GrCupPdf());
        return Official.ImportPath(pdf, "fixture");
    }

    static void Mine(string root)
    {
        Console.WriteLine("13. his series from his last races (W3-3)");
        // the pure part first
        List<OfSeries> ser = OfficialCore.ParseSeason(PdfText.Extract(GrCupPdf()));
        Check("the fixture has 4 series and the GR Cup has weeks 9-11", ser.Count == 4 && ser[0].Weeks.Count == 3 && ser[0].Weeks[1].N == 10 && ser[0].Weeks[1].Track == "Road Atlanta");
        string grKey = ser.Count > 0 ? ser[0].Key : "?", pcKey = ser.Count > 3 ? ser[3].Key : "?";
        List<OfficialCore.SessionHint> hs = new List<OfficialCore.SessionHint>();
        foreach (string d in new string[] { "2026-11-11 20:00", "2026-11-12 20:00", "2026-11-13 20:00" }) { OfficialCore.SessionHint h = new OfficialCore.SessionHint(); h.When = U(d); h.Car = "Toyota GR86"; h.Track = "Road Atlanta"; h.Race = true; hs.Add(h); }
        HashSet<string> k = OfficialCore.SeriesOfRaces(ser, hs, 10);
        Check("three GR86 races at Road Atlanta in week 10 -> his series is the GR Cup and nothing else (" + string.Join(",", k.ToArray()) + ")", k.Count == 1 && k.Contains(grKey));
        OfficialCore.SessionHint prac = new OfficialCore.SessionHint(); prac.When = U("2026-11-12 18:00"); prac.Car = "Global Mazda MX-5 Cup"; prac.Track = "Road Atlanta"; prac.Race = false; hs.Add(prac);
        Check("a practice in the MX-5 at the same track adds nothing (races only)", OfficialCore.SeriesOfRaces(ser, hs, 10).Count == 1);
        OfficialCore.SessionHint wrongWeek = new OfficialCore.SessionHint(); wrongWeek.When = U("2026-11-05 20:00"); wrongWeek.Car = "Toyota GR86"; wrongWeek.Track = "Road Atlanta"; wrongWeek.Race = true;
        Check("a GR86 race at Road Atlanta in week 9 (the GR Cup was at Silverstone) matches no series", OfficialCore.SeriesOfRaces(ser, new List<OfficialCore.SessionHint> { wrongWeek }, 10).Count == 0);
        List<OfficialCore.SessionHint> many = new List<OfficialCore.SessionHint>();
        for (int i = 0; i < 10; i++) { OfficialCore.SessionHint h = new OfficialCore.SessionHint(); h.When = U("2026-11-13 10:00").AddMinutes(i); h.Car = "Mystery Car"; h.Track = "Nowhere"; h.Race = true; many.Add(h); }
        many.Add(hs[0]);
        Check("only the last 10 races count: an 11th, older GR Cup race is not looked at", OfficialCore.SeriesOfRaces(ser, many, 10).Count == 0 && OfficialCore.SeriesOfRaces(ser, many, 11).Count == 1);
        // the names iRacing's sessions and the season PDF really use (career-cache.tsv vs season.json on the rig)
        Check("car: \"Porsche 718 Cayman GT4\" (session) = \"Porsche 718 Cayman GT4 Clubsport MR\" (schedule)", OfficialCore.SameCar("Porsche 718 Cayman GT4", "Porsche 718 Cayman GT4 Clubsport MR"));
        Check("car: \"Porsche 911 GT3 Cup (992)\" = \"Porsche 911 GT3 Cup (992.1)\"; a GR86 is not an MX-5; \"BMW M4 GT3\" is not \"BMW M4 GT4\"", OfficialCore.SameCar("Porsche 911 GT3 Cup (992)", "Porsche 911 GT3 Cup (992.1)") && !OfficialCore.SameCar("Toyota GR86", "Global Mazda MX-5 Cup") && !OfficialCore.SameCar("BMW M4 GT3", "BMW M4 GT4"));
        Check("track: \"Snetterton Racing Circuit\" = \"Snetterton Circuit\"", OfficialCore.SameTrack("Snetterton Racing Circuit", "Snetterton Circuit"));
        Check("track: \"Nordschleife Industriefahrten\" = \"Nürburgring Nordschleife\"", OfficialCore.SameTrack("Nordschleife Industriefahrten", "Nürburgring Nordschleife"));
        Check("track: \"WeatherTech Raceway Laguna Seca\" = \"WeatherTech Raceway at Laguna Seca\"", OfficialCore.SameTrack("WeatherTech Raceway Laguna Seca", "WeatherTech Raceway at Laguna Seca"));
        Check("track: not the same: Road Atlanta / Lime Rock Park, Silverstone Circuit / Snetterton Circuit, Road America / Road Atlanta", !OfficialCore.SameTrack("Road Atlanta", "Lime Rock Park") && !OfficialCore.SameTrack("Silverstone Circuit", "Snetterton Circuit") && !OfficialCore.SameTrack("Road America", "Road Atlanta"));
        OfficialCore.SessionHint pc = new OfficialCore.SessionHint(); pc.When = U("2026-11-12 22:00"); pc.Car = "Porsche 911 GT3 Cup (992)"; pc.Track = "Lime Rock Park"; pc.Race = true;
        Check("a Porsche race named \"(992)\" at Lime Rock in week 10 is the Porsche Cup (\"(992.1)\" in the schedule)", OfficialCore.SeriesOfRaces(ser, new List<OfficialCore.SessionHint> { pc }, 10).Contains(pcKey));

        // irdash's side: the pretend root
        string m = BuildMineRoot(root);
        string dir = Path.Combine(root, @"data\official"), cache = Path.Combine(root, @"dash\career-cache.tsv");
        Check("the schedule is read" + (m == null ? "" : " - " + m), m == null);
        Check("no favourites file is needed", !File.Exists(Path.Combine(dir, "favourites.ini")));
        string nowIso = "2026-11-14T12:00:00Z";
        Dictionary<string, object> j = Parse(Official.Json(nowIso));
        object[] mine = Arr(j.ContainsKey("mine") ? j["mine"] : null) ?? new object[0];
        Console.WriteLine("        his series (mine): " + string.Join(", ", mine.Select(delegate (object o) { return S(o); }).ToArray()));
        Check("/official \"mine\" holds the GR Cup and the Porsche Cup, not the Mazda Cup (an AI race in the MX-5 does not count)", mine.Length == 2 && mine.Select(delegate (object o) { return S(o); }).Contains(grKey) && mine.Select(delegate (object o) { return S(o); }).Contains(pcKey));
        Dictionary<string, object> nx = j["next"] == null ? null : Obj(j["next"]);
        Check("next is the GR Cup's next race (12:15 UTC), not the Mazda Cup at 12:10 that is sooner", nx != null && S(nx["series"]).StartsWith("Toyota GR Cup") && S(nx["t"]) == "2026-11-14T12:15:00Z" && S(j["nextMine"]) == "True", nx == null ? "" : " (" + S(nx["series"]) + " " + S(nx["t"]) + ")");
        TimeZoneInfo tz = TimeZoneInfo.Local;
        Check("next carries the local start and the countdown (15 min = 900 s)", nx != null && S(nx["localStart"]) == OfficialCore.LocalStart(U("2026-11-14 12:15"), tz) && Convert.ToInt32(nx["countdownSeconds"]) == 900);
        Check("the Ferrari series (no car) is never his next race", nx != null && !S(nx["series"]).StartsWith("Ferrari"));
        List<Dictionary<string, object>> rows = Arr(j["days"]).SelectMany(delegate (object d) { return Arr(Obj(d)["rows"]); }).Select(Obj).ToList();
        Dictionary<string, object> mz = rows.FirstOrDefault(delegate (Dictionary<string, object> r) { return S(r["series"]).StartsWith("Global Mazda"); });
        Check("the Mazda Cup row: \"mine\" (a car he has driven) but not \"his\" - HOME trusts \"his\" only", mz != null && S(mz["mine"]) == "True" && S(mz["his"]) == "False");
        Check("the GR Cup and Porsche Cup rows say \"his\"", rows.Where(delegate (Dictionary<string, object> r) { return S(r["series"]).StartsWith("Toyota GR") || S(r["series"]).StartsWith("Porsche"); }).All(delegate (Dictionary<string, object> r) { return S(r["his"]) == "True"; }) && rows.Count(delegate (Dictionary<string, object> r) { return S(r["his"]) == "True"; }) >= 2);
        Check("nothing is kept by a test's pretend clock (no mine.txt yet)", !File.Exists(Path.Combine(dir, "mine.txt")));
        Official.Json(null);      // the real clock: the log line, and mine.txt is written (his series does not depend on the clock)
        Check("the real clock keeps his series in data\\official\\mine.txt", File.Exists(Path.Combine(dir, "mine.txt")) && File.ReadAllText(Path.Combine(dir, "mine.txt")).Contains(grKey) && File.ReadAllText(Path.Combine(dir, "mine.txt")).Contains(pcKey));

        // W55: hisRace = the first race of his series at or after the evening hour (18:00 local), today's until 45 min after its start,
        // then tomorrow's. Not "next": that would be 12:15 UTC here, and his real series races every 30 min (always within the hour).
        Func<string, Dictionary<string, object>> his = delegate (string iso) { Dictionary<string, object> jj = Parse(Official.Json(iso)); return jj["hisRace"] == null ? null : Obj(jj["hisRace"]); };
        Dictionary<string, object> hr = his(nowIso);
        DateTime hrT = hr == null ? DateTime.MinValue : DateTime.Parse(S(hr["t"]), CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal);
        DateTime hrLocal = hr == null ? DateTime.MinValue : TimeZoneInfo.ConvertTimeFromUtc(hrT, tz);
        DateTime day14 = TimeZoneInfo.ConvertTimeFromUtc(U("2026-11-14 12:00"), tz).Date;
        Check("W55 hisRace at 12:00 UTC: the first GR Cup race at or after 18:00 local that day (every 2 h, so before 20:00 local), not next (12:15 UTC)" + (hr == null ? "" : " (" + S(hr["t"]) + ", local " + hrLocal.ToString("HH:mm", CultureInfo.InvariantCulture) + ")"),
              hr != null && hrLocal.Date == day14 && hrLocal >= day14.AddHours(18) && hrLocal < day14.AddHours(20) && hrT != U("2026-11-14 12:15"));
        Check("W55 hisRace.inSec is the signed seconds to it", hr != null && Convert.ToInt64(hr["inSec"]) == (long)(hrT - U("2026-11-14 12:00")).TotalSeconds);
        string iso44 = hrT.AddMinutes(44).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture), iso46 = hrT.AddMinutes(46).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture);
        Dictionary<string, object> h44 = hr == null ? null : his(iso44), h46 = hr == null ? null : his(iso46);
        Check("W55 44 min after its start: still that race, inSec -2640", h44 != null && S(h44["t"]) == S(hr["t"]) && Convert.ToInt64(h44["inSec"]) == -2640);
        Check("W55 46 min after its start: tomorrow's evening race", h46 != null && S(h46["t"]) != S(hr["t"]) && TimeZoneInfo.ConvertTimeFromUtc(DateTime.Parse(S(h46["t"]), CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal), tz).Date == day14.AddDays(1));

        // the season changes: his old races fall in no week of the new schedule; mine.txt keeps his series
        File.WriteAllText(cache, CareerRow("toyotagr86_lime 2026-11-05.ibt", U("2026-11-05 20:00"), "Toyota GR86", "Lime Rock Park", "Race", "Race", 1350) + "\n");
        File.SetLastWriteTimeUtc(cache, DateTime.UtcNow.AddSeconds(10));
        Official.Do("ofrefresh", "");
        j = Parse(Official.Json(nowIso));
        mine = Arr(j["mine"]) ?? new object[0]; nx = j["next"] == null ? null : Obj(j["next"]);
        Check("no race of his matches any more (a new season), but mine.txt keeps the GR Cup: next is still the GR Cup", mine.Length == 2 && nx != null && S(nx["series"]).StartsWith("Toyota GR Cup") && S(j["nextMine"]) == "True");
        Official.Json(null);
        Check("an empty find never wipes mine.txt", File.ReadAllText(Path.Combine(dir, "mine.txt")).Contains(grKey));

        // the fallback: nothing of his at all -> the next race he has a car and track for
        File.Delete(Path.Combine(dir, "mine.txt"));
        j = Parse(Official.Json(nowIso));
        mine = Arr(j["mine"]) ?? new object[0]; nx = j["next"] == null ? null : Obj(j["next"]);
        Check("nothing known: \"mine\" is empty and next falls back to the soonest race he can enter (Mazda Cup 12:10)", mine.Length == 0 && nx != null && S(nx["series"]).StartsWith("Global Mazda") && S(nx["t"]) == "2026-11-14T12:10:00Z" && S(j["nextMine"]) == "False");
    }

    // ---------------------------------------------------------------- W49: the season rollover (findings-pass-39)
    // 2026 Season 4: his GR86 Cup (by SIMAGIC) at Road Atlanta in week 11 and at Road America in week 12 (he does not own Road America),
    // no week 13; a Toyota Spec Challenge with the same car at the same track in week 11 (the two-series week); the MX-5 Cup at Lime Rock
    // in weeks 11-13 (owned, not his series: the week-13 series that keeps the season open to 15 Dec). 2027 Season 1: the GR86 Cup renamed
    // ("Toyota GR86 Cup", no sponsor), its Fixed twin, and the MX-5 Cup.
    static readonly string Gr = "Races every 2 hours at :15 past", Mx = "Races hourly at :10";
    public static byte[] S4RollPdf()
    {
        List<string[]> pg = new List<string[]>(); int y = 740; pg.Add(I(302, 18, "1"));
        Series(pg, ref y, "Toyota GR86 Cup by SIMAGIC - 2026 Season 4", new string[] { "Toyota GR86" }, "Rookie (1.0) --> Pro/WC (4.0)", Gr, new string[][] {
            new string[] { "11", "2026-11-24", "Road Atlanta - Full Course", "30 mins" }, new string[] { "12", "2026-12-01", "Road America - Full Course", "30 mins" } });
        Series(pg, ref y, "Toyota Spec Challenge - 2026 Season 4", new string[] { "Toyota GR86" }, "Rookie (1.0) --> Pro/WC (4.0)", Gr, new string[][] {
            new string[] { "11", "2026-11-24", "Road Atlanta - Full Course", "20 mins" } });
        List<string[]> pg2 = new List<string[]>(); y = 740; pg2.Add(I(302, 18, "2"));
        Series(pg2, ref y, "Global Mazda MX-5 Cup - 2026 Season 4", new string[] { "Global Mazda MX-5 Cup" }, "Rookie (1.0) --> Pro/WC (4.0)", Mx, new string[][] {
            new string[] { "11", "2026-11-24", "Lime Rock Park - Full Course", "20 mins" }, new string[] { "12", "2026-12-01", "Lime Rock Park - Full Course", "20 mins" }, new string[] { "13", "2026-12-08", "Lime Rock Park - Full Course", "20 mins" } });
        return MakePdf(new List<List<string[]>> { pg, pg2 });
    }
    public static byte[] S1RollPdf()
    {
        List<string[]> pg = new List<string[]>(); int y = 740; pg.Add(I(302, 18, "1"));
        string[][] wk = new string[][] { new string[] { "1", "2026-12-15", "Road Atlanta - Full Course", "30 mins" }, new string[] { "2", "2026-12-22", "Lime Rock Park - Full Course", "30 mins" } };
        Series(pg, ref y, "Toyota GR86 Cup - 2027 Season 1", new string[] { "Toyota GR86" }, "Rookie (1.0) --> Pro/WC (4.0)", Gr, wk);
        Series(pg, ref y, "Toyota GR86 Cup - Fixed - 2027 Season 1", new string[] { "Toyota GR86" }, "Rookie (1.0) --> Pro/WC (4.0)", "Races every 2 hours at :45 past", wk);
        List<string[]> pg2 = new List<string[]>(); y = 740; pg2.Add(I(302, 18, "2"));
        Series(pg2, ref y, "Global Mazda MX-5 Cup - 2027 Season 1", new string[] { "Global Mazda MX-5 Cup" }, "Rookie (1.0) --> Pro/WC (4.0)", Mx, wk);
        return MakePdf(new List<List<string[]>> { pg, pg2 });
    }

    // the pretend root: he owns the GR86, the MX-5, Road Atlanta and Lime Rock (not Road America); two rated GR86 races at Road Atlanta in
    // week 11 (both GR86 series fit them) and an AI race in the MX-5; mine.txt already names his GR86 Cup (by SIMAGIC); S4 imported
    static string BuildRollRoot(string root, bool mine)
    {
        string dir = Path.Combine(root, @"data\official");
        Directory.CreateDirectory(dir); Directory.CreateDirectory(Path.Combine(root, "dash"));
        foreach (string c in new string[] { "toyotagr86", "mx5\\mx52016" }) { string cd = Path.Combine(root, "iRacing\\cars\\" + c); Directory.CreateDirectory(cd); File.WriteAllText(Path.Combine(cd, Path.GetFileName(c) + ".dat"), "x"); }
        foreach (string t in new string[] { "roadatlanta", "limerock" }) Directory.CreateDirectory(Path.Combine(root, "iRacing\\tracks\\" + t));
        File.WriteAllText(Path.Combine(dir, "profile.ini"), "iracing=" + Path.Combine(root, "iRacing") + "\r\nevening=18\r\nautodownload=no\r\nscheduleurl=\r\n");
        File.WriteAllText(Path.Combine(root, @"dash\career-cache.tsv"), string.Join("\n", new string[] {
            CareerRow("toyotagr86_roadatlanta full 2026-11-25 20-15-00.ibt", U("2026-11-25 20:15"), "Toyota GR86", "Road Atlanta", "Race", "Race", 1350),
            CareerRow("toyotagr86_roadatlanta full 2026-11-26 20-15-00.ibt", U("2026-11-26 20:15"), "Toyota GR86", "Road Atlanta", "Race", "Race", 1350),
            CareerRow("mx52016_limerock full 2026-11-26 18-00-00.ibt", U("2026-11-26 18:00"), "Global Mazda MX-5 Cup", "Lime Rock Park", "Race", "Race", 1) }) + "\n");
        if (mine) File.WriteAllText(Path.Combine(dir, "mine.txt"), "; his series\r\ntoyotagr86cupbysimagic\r\n");
        OfInit(dir);
        Official.MinSeries = 2;
        string pdf = Path.Combine(root, "s4-roll.pdf"); File.WriteAllBytes(pdf, S4RollPdf());
        return Official.ImportPath(pdf, "fixture");
    }

    static string RouteJ(string path, string name, out int code)
    {
        Dictionary<string, string> q = new Dictionary<string, string>(); if (name != null) q["name"] = name;
        return Official.Route(path, q, out code);
    }
    static int AltCopies(string dir, string text) { int n = 0; foreach (string f in Directory.GetFiles(dir, "season-2026s4*.json")) if (File.ReadAllText(f) == text) n++; return n; }
    static string Say(string j) { return j == null ? "" : S(Parse(j)["say"]); }

    static void Roll(string root)
    {
        Console.WriteLine("14. the season rollover (W49)");
        // the pure parts
        Check("season slug: 2026 Season 4 -> 2026s4, a page /seasons/2027-s1/ -> 2027s1, no season -> \"\"", OfficialCore.SeasonSlug("2026 Season 4") == "2026s4" && OfficialCore.SeasonSlug("https://www.iracing.com/seasons/2027-s1/") == "2027s1" && OfficialCore.SeasonSlug("Season schedule") == "");
        Check("next season page: 2026 Season 4 -> /seasons/2027-s1/ (the year wraps), 2027 Season 1 -> 2027-s2, 2027 Season 3 -> 2027-s4, unknown -> \"\"",
            OfficialCore.NextSeasonPage("2026 Season 4") == "https://www.iracing.com/seasons/2027-s1/" && OfficialCore.NextSeasonPage("2027 Season 1") == "https://www.iracing.com/seasons/2027-s2/" &&
            OfficialCore.NextSeasonPage("https://www.iracing.com/seasons/2027-s3/") == "https://www.iracing.com/seasons/2027-s4/" && OfficialCore.NextSeasonPage("") == "");
        Check("a season page is a /seasons/20xx-sN/ page, not a PDF link", OfficialCore.IsSeasonPage("https://www.iracing.com/seasons/2026-s4/") && !OfficialCore.IsSeasonPage("https://www.iracing.com/seasons/2026-s4/schedule.pdf"));
        List<OfSeries> s4 = OfficialCore.ParseSeason(PdfText.Extract(S4RollPdf()));
        OfficialCore.SessionHint h = new OfficialCore.SessionHint(); h.When = U("2026-11-25 20:15"); h.Car = "Toyota GR86"; h.Track = "Road Atlanta"; h.Race = true;
        HashSet<string> both = OfficialCore.SeriesOfRaces(s4, new OfficialCore.SessionHint[] { h }, 1), pref = OfficialCore.SeriesOfRaces(s4, new OfficialCore.SessionHint[] { h }, 1, new HashSet<string> { "toyotagr86cupbysimagic" });
        Check("two-series week: a GR86 race at Road Atlanta in week 11 fits both GR86 series; with his saved key only his (" + string.Join(",", both.ToArray()) + " / " + string.Join(",", pref.ToArray()) + ")", both.Count == 2 && pref.Count == 1 && pref.Contains("toyotagr86cupbysimagic"));

        string m = BuildRollRoot(root, true);
        string dir = Path.Combine(root, @"data\official"), dl = Official.DownloadsOverride;
        Check("the S4 fixture is read" + (m == null ? "" : " - " + m), m == null);
        Dictionary<string, object> j = Parse(Official.Json("2026-11-25T12:00:00Z"));
        Check("week 11: his GR86 Cup counts down (status race, nextMine), at Road Atlanta", S(j["status"]) == "race" && S(j["nextMine"]) == "True" && S(Obj(j["next"])["series"]).StartsWith("Toyota GR86 Cup by SIMAGIC"), S(j["status"]) + " " + S(j["nextMine"]));
        object[] mine = Arr(j["mine"]) ?? new object[0];
        Check("two-series week: his series is the GR86 Cup only (mine.txt wins), not the Spec Challenge he raced the same car at", mine.Length == 1 && S(mine[0]) == "toyotagr86cupbysimagic", string.Join(",", mine.Select(delegate (object o) { return S(o); }).ToArray()));
        Official.Json(null);    // the real clock writes mine.txt
        Check("mine.txt does not grow the other series of the two-series week", !File.ReadAllText(Path.Combine(dir, "mine.txt")).Contains("toyotaspecchallenge"));
        Check("two-series week label: the race is GR86 CUP (his), not \"\" for two matches", Official.SeriesLabelFor("Toyota GR86", "Road Atlanta", U("2026-11-25 20:15")) == "GR86 CUP");

        j = Parse(Official.Json("2026-12-02T12:00:00Z"));
        Dictionary<string, object> nx = j["next"] == null ? null : Obj(j["next"]);
        Check("week 12 (Road America, not owned): status track, statusTrack Road America, the week is not his race", S(j["status"]) == "track" && S(j["statusTrack"]) == "Road America" && S(j["nextMine"]) == "False", S(j["status"]) + " / " + S(j["statusTrack"]));
        Check("a race that is not his: next is the MX-5 Cup (he can enter it), his:false, nextMine false (HOME: a plain NEXT row, no hero, no gold button)", nx != null && S(nx["series"]).StartsWith("Global Mazda") && S(nx["his"]) == "False");
        j = Parse(Official.Json("2026-12-09T12:00:00Z"));
        Check("week 13 (his series has none): status off (OFF WEEK), the season is not over (the MX-5 runs a week 13)", S(j["status"]) == "off" && S(Obj(j["season"])["over"]) == "False" && S(Obj(j["season"])["ends"]) == "2026-12-15", S(j["status"]));
        j = Parse(Official.Json("2026-12-16T00:00:00Z"));
        Check("16 Dec: season over, status over, no PDF found (pdf \"\")", S(Obj(j["season"])["over"]) == "True" && S(j["status"]) == "over" && S(j["pdf"]) == "", S(j["status"]) + " " + S(j["pdf"]));
        Check("SeasonOver() by the real clock (5 Dec) is false for this season (ends 15 Dec)", !Official.SeasonOver() || DateTime.UtcNow >= U("2026-12-15 00:00"));
        int code; string r;
        r = RouteJ("/official/race", null, out code);
        Check("/official/race carries over (" + r + ")", code == 200 && r.Contains("\"over\":"));

        Console.WriteLine("15. the import route (no download)");
        r = RouteJ("/official/import", null, out code);
        Check("no season PDF anywhere: 404 NO PDF", code == 404 && Say(r) == "NO PDF", code + " " + r);
        r = RouteJ("/official/import", "..\\..\\x.pdf", out code);
        Check("a path in the name: 400 BAD NAME (only a file name in data\\official or Downloads)", code == 400 && Say(r) == "BAD NAME", code + " " + r);
        r = RouteJ("/official/import", "missing.pdf", out code);
        Check("a named PDF that is not there: 404 NO PDF", code == 404 && Say(r) == "NO PDF", code + " " + r);
        Directory.CreateDirectory(dl);
        string junk = Path.Combine(dl, "Season junk.pdf"); File.WriteAllBytes(junk, Encoding.ASCII.GetBytes("%PDF-1.4 " + new string('x', 3000))); File.SetLastWriteTimeUtc(junk, DateTime.UtcNow.AddSeconds(5));
        File.WriteAllText(Path.Combine(dl, "holiday photos.pdf"), "%PDF-1.4 x"); File.SetLastWriteTimeUtc(Path.Combine(dl, "holiday photos.pdf"), DateTime.UtcNow.AddSeconds(9));
        j = Parse(Official.Json("2026-12-16T00:00:00Z"));
        Check("a PDF named like a season schedule in Downloads is offered (pdf), one with another name is not", S(j["pdf"]) == "Season junk.pdf", S(j["pdf"]));
        string before = File.ReadAllText(Path.Combine(dir, "season.json"));
        r = RouteJ("/official/import", null, out code);
        Check("it is not a schedule: 422 NOT A SEASON PDF, season.json untouched", code == 422 && Say(r) == "NOT A SEASON PDF" && File.ReadAllText(Path.Combine(dir, "season.json")) == before, code + " " + r);
        j = Parse(Official.Json("2026-12-16T00:00:00Z"));
        Check("the refused PDF is not offered again (pdf \"\")", S(j["pdf"]) == "", S(j["pdf"]));
        Sdk.FakeConnected = true; r = RouteJ("/official/import", null, out code); Sdk.FakeConnected = false;
        Check("in a session: 409 NOT WHILE DRIVING", code == 409 && Say(r) == "NOT WHILE DRIVING", code + " " + r);
        string s1 = Path.Combine(dl, "2027 Season 1 Schedule.pdf"); File.WriteAllBytes(s1, S1RollPdf()); File.SetLastWriteTimeUtc(s1, DateTime.UtcNow.AddSeconds(10));
        j = Parse(Official.Json("2026-12-16T00:00:00Z"));
        Check("the 2027 S1 PDF in Downloads is offered: pdf names it (HOME: NEW SEASON - LOAD)", S(j["pdf"]) == "2027 Season 1 Schedule.pdf", S(j["pdf"]));
        r = RouteJ("/official/import", null, out code);
        Dictionary<string, object> ans = Parse(r);
        Check("LOAD: 200 LOADED, the file and the season it parsed (2027 Season 1)", code == 200 && S(ans["ok"]) == "True" && S(ans["say"]) == "LOADED" && S(ans["file"]) == "2027 Season 1 Schedule.pdf" && S(ans["season"]) == "2027 Season 1", r);
        Check("the old schedule is kept as season-2026s4.json before season.json is replaced", File.Exists(Path.Combine(dir, "season-2026s4.json")) && File.ReadAllText(Path.Combine(dir, "season-2026s4.json")) == before && File.ReadAllText(Path.Combine(dir, "season.json")).Contains("2027 Season 1"));
        j = Parse(Official.Json("2026-12-16T00:00:00Z"));
        Check("after the load: not over, nothing offered", S(Obj(j["season"])["over"]) == "False" && S(j["pdf"]) == "", S(Obj(j["season"])["over"]));

        Console.WriteLine("16. labels across seasons and names");
        Check("archived season: a race of week 11 of S4 is still GR86 CUP after S1 replaced season.json (two series fit: his wins)", Official.SeriesLabelFor("Toyota GR86", "Road Atlanta", U("2026-11-25 20:15")) == "GR86 CUP", Official.SeriesLabelFor("Toyota GR86", "Road Atlanta", U("2026-11-25 20:15")));
        Check("an MX-5 race at Lime Rock in week 12 of S4 is MX-5 CUP (one series, from the kept file)", Official.SeriesLabelFor("Global Mazda MX-5 Cup", "Lime Rock Park", U("2026-12-02 20:10")) == "MX-5 CUP");
        Check("a GR86 race in week 1 of S1 at Road Atlanta: two series (the Cup and its Fixed twin) give the one label GR86 CUP", Official.SeriesLabelFor("Toyota GR86", "Road Atlanta", U("2026-12-16 20:15")) == "GR86 CUP");
        j = Parse(Official.Json("2026-12-16T18:00:00Z"));
        mine = Arr(j["mine"]) ?? new object[0]; nx = j["next"] == null ? null : Obj(j["next"]);
        Check("renamed series: mine.txt holds only toyotagr86cupbysimagic, the new schedule calls it Toyota GR86 Cup: that one counts as his (the open one, not Fixed)",
            mine.Select(delegate (object o) { return S(o); }).Contains("toyotagr86cup") && !mine.Select(delegate (object o) { return S(o); }).Contains("toyotagr86cupfixed") && S(j["nextMine"]) == "True" && nx != null && S(nx["series"]) == "Toyota GR86 Cup" && S(j["status"]) == "race",
            string.Join(",", mine.Select(delegate (object o) { return S(o); }).ToArray()) + " / " + (nx == null ? "" : S(nx["series"])));
    }

    // tests\home-test.ps1: /official at a moment of the rollover root (pdf: a 2027 S1 PDF waits in Downloads)
    static void RollFx(string root, string nowIso, bool pdf)
    {
        string m = BuildRollRoot(root, true);
        if (m != null) { Console.WriteLine("ERROR " + m); return; }
        if (pdf) { string dl = Official.DownloadsOverride; Directory.CreateDirectory(dl); string f = Path.Combine(dl, "2027 Season 1 Schedule.pdf"); File.WriteAllBytes(f, S1RollPdf()); File.SetLastWriteTimeUtc(f, DateTime.UtcNow.AddSeconds(10)); }
        Console.WriteLine("JSON " + Official.Json(nowIso));
    }

    // W49 (item 1): with Peter's yes (autodownload=yes) a schedule that is over looks at the next season's page; a fake fetcher, no network
    static void FetchNext(string root)
    {
        Console.WriteLine("17. the yes that keeps working: the next season's page (fake fetcher)");
        string dir = Path.Combine(root, @"data\official"); Directory.CreateDirectory(dir);
        OfInit(dir); Official.MinSeries = 3;
        string old = Path.Combine(root, "old.pdf"); File.WriteAllBytes(old, FixturePdf());      // 2026 Season 4, its last week ended 20 Oct
        Check("an S4 schedule whose last week has gone is loaded (over by the real clock)", Official.ImportPath(old, "fixture") == null && Official.SeasonOver());
        List<string> asked = new List<string>();
        Dictionary<string, byte[]> bag = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
        bag["https://www.iracing.com/seasons/2027-s1/"] = Encoding.UTF8.GetBytes("<html><body><a href=\"/seasons/2027-s1/schedule.pdf\">2027 Season 1</a></body></html>");
        bag["https://www.iracing.com/seasons/2027-s1/schedule.pdf"] = S1RollPdf();
        bag["https://www.iracing.com/seasons/2026-s4/"] = Encoding.UTF8.GetBytes("<html><body><a href=\"/seasons/2026-s4/schedule.pdf\">2026 Season 4</a></body></html>");
        bag["https://www.iracing.com/seasons/2026-s4/schedule.pdf"] = FixturePdf();
        Official.TestTransport = delegate (string u) { asked.Add(u); byte[] b; return bag.TryGetValue(u, out b) ? b : null; };
        WriteProfile(dir, "no", "https://www.iracing.com/seasons/2026-s4/");
        try { File.Delete(Path.Combine(dir, "fetch.txt")); } catch { }
        Official.TransportCalls = 0;
        Check("autodownload=no stays a no: nothing asked, even with the season over", Official.FetchIfAllowed() == "consent" && Official.TransportCalls == 0);
        WriteProfile(dir, "yes", "https://www.iracing.com/seasons/2026-s4/");
        Official.MinSeries = 2;
        string got = Official.FetchIfAllowed();
        Check("autodownload=yes, pinned to 2026-s4, the season over: it asks /seasons/2027-s1/ and its PDF, not the old page (" + string.Join(" ", asked.ToArray()) + ")", got == null && asked.Count == 2 && asked[0] == "https://www.iracing.com/seasons/2027-s1/" && asked[1] == "https://www.iracing.com/seasons/2027-s1/schedule.pdf");
        Check("the new season is loaded (2027 Season 1), the old one kept as season-2026s4.json, profile.ini still names 2026-s4", File.ReadAllText(Path.Combine(dir, "season.json")).Contains("2027 Season 1") && File.Exists(Path.Combine(dir, "season-2026s4.json")) && File.ReadAllText(Path.Combine(dir, "profile.ini")).Contains("2026-s4"));
        asked.Clear();
        Check("once a day: a second try the same day asks nothing", Official.FetchIfAllowed() == "fresh" && asked.Count == 0);
        try { File.Delete(Path.Combine(dir, "fetch.txt")); } catch { }
        Official.FetchIfAllowed();
        Check("2027 S1 loaded, not over: the next daily look is 2027-s1's own page, never back to the pinned 2026-s4 (it would put the old season back)", asked.Count >= 1 && asked[0] == "https://www.iracing.com/seasons/2027-s1/" && !asked.Contains("https://www.iracing.com/seasons/2026-s4/") && File.ReadAllText(Path.Combine(dir, "season.json")).Contains("2027 Season 1"), string.Join(" ", asked.ToArray()));
        WriteProfile(dir, "yes", "https://www.iracing.com/seasons/2027-s2/"); try { File.Delete(Path.Combine(dir, "fetch.txt")); } catch { } asked.Clear();
        Official.FetchIfAllowed();
        Check("a later page Peter pinned himself (2027-s2) is asked as it is", asked.Count >= 1 && asked[0] == "https://www.iracing.com/seasons/2027-s2/", string.Join(" ", asked.ToArray()));
        Sdk.FakeBusy = "pretend session"; try { File.Delete(Path.Combine(dir, "fetch.txt")); } catch { } asked.Clear();
        Check("never in a session: busy, nothing asked", Official.FetchIfAllowed() == "busy" && asked.Count == 0);
        Sdk.FakeBusy = null;

        // W53 (1): a PDF link pinned as scheduleurl, the season over: the next season's page is asked, not the PDF (fake fetcher only)
        File.WriteAllText(Path.Combine(dir, "season.json"), "{\"season\":\"Pretend Season\",\"series\":[]}");   // W54: an older slug than the loaded one is refused, so nothing dated is loaded here
        Check("W53: the 2026 S4 schedule is back and over", Official.ImportPath(old, "fixture") == null && Official.SeasonOver());
        WriteProfile(dir, "yes", "https://www.iracing.com/files/2026-season-4-schedule.pdf"); try { File.Delete(Path.Combine(dir, "fetch.txt")); } catch { } asked.Clear();
        Official.FetchIfAllowed();
        Check("W53: scheduleurl is a PDF link, the season over: it asks /seasons/2027-s1/ first (" + string.Join(" ", asked.ToArray()) + ")", asked.Count >= 1 && asked[0] == "https://www.iracing.com/seasons/2027-s1/");
        Official.TestTransport = null; WriteProfile(dir, "no", "");

        // W53 (4): a kept season is never overwritten; the same text is not kept twice; a season with no number still archives
        string sj = Path.Combine(dir, "season.json"), kept = Path.Combine(dir, "season-2026s4.json"), kept2 = Path.Combine(dir, "season-2026s4-2.json"), kept3 = Path.Combine(dir, "season-2026s4-3.json");
        string keptBefore = File.ReadAllText(kept);
        string rollp = Path.Combine(root, "roll53.pdf"); File.WriteAllBytes(rollp, S1RollPdf());
        string alt = "{\"season\":\"2026 Season 4\",\"source\":\"alt\",\"series\":[]}";
        File.WriteAllText(sj, alt); Check("W53: import over a different 2026 S4 file", Official.ImportPath(rollp, "fixture") == null);
        Check("W53: season-2026s4.json is not overwritten; the different one is season-2026s4-2.json", File.ReadAllText(kept) == keptBefore && AltCopies(dir, alt) == 1," files: " + string.Join(",", Array.ConvertAll(Directory.GetFiles(dir, "season*"), delegate (string x) { return Path.GetFileName(x); })) + " keptSame=" + (File.ReadAllText(kept) == keptBefore));
        File.WriteAllText(sj, alt); Official.ImportPath(rollp, "fixture");
        Check("W53: the identical file again is skipped (still one copy)", AltCopies(dir, alt) == 1);
        File.WriteAllText(sj, "{\"season\":\"Old Times\",\"series\":[]}"); Official.ImportPath(rollp, "fixture");
        Check("W53: a season name without a number still archives (season-oldtimes or season-old)", Directory.GetFiles(dir, "season-old*.json").Length >= 1);

        // W53 (5): a PDF that exists but is locked answers 423 PDF IN USE, not NO PDF
        string lk = Path.Combine(dir, "locked.pdf"); File.WriteAllBytes(lk, FixturePdf());
        int lcode; string lr;
        using (FileStream hold = new FileStream(lk, FileMode.Open, FileAccess.Read, FileShare.None)) { lr = RouteJ("/official/import", "locked.pdf", out lcode); }
        Check("W53: a locked PDF: 423 PDF IN USE", lcode == 423 && Say(lr) == "PDF IN USE", lcode + " " + lr);
        File.Delete(lk);

        // W54 (5): a PDF that vanishes between the check and the read says NO PDF, a locked one still PDF IN USE
        object gone = typeof(Official).GetMethod("ImportAt", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Static).Invoke(null, new object[] { Path.Combine(dir, "vanished.pdf"), "vanished.pdf" });
        Check("W54: a PDF gone before the read: NO PDF", gone != null && gone.ToString().Contains("NO PDF"), "" + gone);
        object gone2 = typeof(Official).GetMethod("ImportAt", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Static).Invoke(null, new object[] { Path.Combine(Path.Combine(dir, "no-such-folder"), "x.pdf"), "x.pdf" });
        Check("W54: its folder gone: NO PDF", gone2 != null && gone2.ToString().Contains("NO PDF"), "" + gone2);

        // W54 (4): last season's PDF (the pinned link) never replaces the loaded newer season
        string newer = "{\"season\":\"2027 Season 1\",\"source\":\"newer\",\"series\":[]}";
        File.WriteAllText(sj, newer);
        string olds4 = Path.Combine(root, "fixture-s4.pdf"); File.WriteAllBytes(olds4, FixturePdf());
        string oldWhy = Official.ImportPath(olds4, "fixture");
        Check("W54: a 2026 Season 4 PDF over a loaded 2027 Season 1 is refused", oldWhy != null, "" + oldWhy);
        Check("W54: season.json is left alone by the refused import", File.ReadAllText(sj) == newer);
        Official.TestTransport = null; WriteProfile(dir, "no", "");
    }

    // tests\home-test.ps1: /official for HOME, made by this same code (the "his" flags are the server's, not typed by hand)
    static void HomeFx(string root, string nowIso)
    {
        string m = BuildMineRoot(root);
        if (m != null) { Console.WriteLine("ERROR " + m); return; }
        Console.WriteLine("JSON " + Official.Json(nowIso));
    }
    static void Check(string what, bool ok, string extra) { Check(what + (ok ? "" : extra), ok); }

    static bool Hand(string dir, string line) { File.WriteAllText(Path.Combine(dir, "favourites.ini"), "; hand written\r\n" + line + "\r\n"); System.Threading.Thread.Sleep(30); File.SetLastWriteTimeUtc(Path.Combine(dir, "favourites.ini"), DateTime.UtcNow.AddSeconds(5)); return true; }
    static bool Dry() { Sdk.FakeConnected = true; bool a = !Official.Do("ofscan", "") && !Official.Do("ofdry", "o00000000"); Sdk.FakeConnected = false; Program.Driving = true; bool b = !Official.Do("ofscan", ""); Program.Driving = false; return a && b; }
    static int Route(string path, string k, string v) { int code; Dictionary<string, string> q = new Dictionary<string, string>(); q[k] = v; Official.Route(path, q, out code); return code; }
}
