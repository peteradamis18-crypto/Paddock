// Drives dash\src\logquiet.cs for tests\log-quiet-test.ps1 (prints one result per line).
using System;
using System.Collections.Generic;
using IRDash;
static class P
{
    static void Main()
    {
        string lc = "", ld = "";
        Console.WriteLine("d1=" + LogQuiet.DoctorChanged("17 fine, 0 to look at, 0 to fix", ref lc, ref ld, "2026-12-04"));   // first line: logged
        Console.WriteLine("d2=" + LogQuiet.DoctorChanged("17 fine, 0 to look at, 0 to fix", ref lc, ref ld, "2026-12-04"));   // same counts, same day: quiet
        Console.WriteLine("d3=" + LogQuiet.DoctorChanged("16 fine, 1 to look at, 0 to fix", ref lc, ref ld, "2026-12-04"));   // counts changed
        Console.WriteLine("d4=" + LogQuiet.DoctorChanged("16 fine, 1 to look at, 0 to fix", ref lc, ref ld, "2026-12-05"));   // a new day
        Dictionary<string, string> m = LogQuiet.ParseFigures("t100\t40% from 2 sessions\nt200\t10% from 1 session\n");
        Console.WriteLine("m1=" + LogQuiet.MapChanged(m, "t100", "40% from 2 sessions"));   // unchanged since last start
        Console.WriteLine("m2=" + LogQuiet.MapChanged(m, "t200", "55% from 2 sessions"));   // coverage grew
        Console.WriteLine("m3=" + LogQuiet.MapChanged(m, "t300", "5% from 1 session"));      // a new track
        Console.WriteLine("rt=" + (LogQuiet.FormatFigures(LogQuiet.ParseFigures(LogQuiet.FormatFigures(m))) == LogQuiet.FormatFigures(m)));
        Console.WriteLine("u=" + LogQuiet.UnchangedLine(6));
        // W10-F: gallery hourly line, the stale WARN, the ac on-change rule (fake clocks)
        DateTime t0 = new DateTime(2026, 12, 4, 12, 0, 0);
        Console.WriteLine("g1=" + LogQuiet.HourlyDue(t0, t0.AddMinutes(59), 30));
        Console.WriteLine("g2=" + LogQuiet.HourlyDue(t0, t0.AddMinutes(60), 30));
        Console.WriteLine("g3=" + LogQuiet.HourlyDue(t0, t0.AddMinutes(90), 0));
        Console.WriteLine("g4=" + LogQuiet.GalleryHourLine(30, "r2-065-x.jpg"));
        Console.WriteLine("w1=" + LogQuiet.StaleWarnDue(t0, DateTime.MinValue, t0.AddMinutes(59)));
        Console.WriteLine("w2=" + LogQuiet.StaleWarnDue(t0, DateTime.MinValue, t0.AddMinutes(60)));
        Console.WriteLine("w3=" + LogQuiet.StaleWarnDue(t0, t0.AddMinutes(60), t0.AddMinutes(100)));
        Console.WriteLine("w4=" + LogQuiet.StaleWarnDue(t0, t0.AddMinutes(60), t0.AddMinutes(120)));
        string af = "", ad = "";
        Console.WriteLine("a1=" + LogQuiet.AcLineDue("72", "1,2,22.0", ref af, ref ad, "2026-12-04"));
        Console.WriteLine("a2=" + LogQuiet.AcLineDue("72", "1,2,22.0", ref af, ref ad, "2026-12-04"));
        Console.WriteLine("a3=" + LogQuiet.AcLineDue("74", "1,2,22.0", ref af, ref ad, "2026-12-04"));
        Console.WriteLine("a4=" + LogQuiet.AcLineDue("74", "0,2,22.0", ref af, ref ad, "2026-12-04"));
        Console.WriteLine("a5=" + LogQuiet.AcLineDue("74", "0,2,22.0", ref af, ref ad, "2026-12-05"));
    }
}
