// timefmt-main.cs (1000x F1): runs tests\timefmt-test.ps1's cases through dash\src\timefmt.cs (TimeFmt).
// In: a UTF-8 file of "fn<TAB>input" lines (input "null" or "NaN" = no number). Out: one result per line, UTF-8, same order.
// Compiled on its own with timefmt.cs by Windows' csc (C# 5).
using System;
using System.Globalization;
using System.IO;
using System.Text;

namespace IRDash
{
    static class TimeFmtMain
    {
        static int Main(string[] args)
        {
            string[] lines = File.ReadAllLines(args[0], Encoding.UTF8);
            StringBuilder sb = new StringBuilder();
            foreach (string line in lines)
            {
                if (line.Length == 0) continue;
                string[] p = line.Split('\t');
                double v = p[1] == "null" || p[1] == "NaN" ? double.NaN : double.Parse(p[1], NumberStyles.Float, CultureInfo.InvariantCulture);
                string r;
                switch (p[0])
                {
                    case "lap": r = TimeFmt.Lap(v); break;
                    case "time": r = TimeFmt.Time(v); break;
                    case "gap": r = TimeFmt.Gap(v); break;
                    case "delta": r = TimeFmt.Delta(v); break;
                    case "lapsDown": r = TimeFmt.LapsDown(v); break;
                    case "lapClock": r = TimeFmt.LapClock(v); break;
                    case "clock": r = TimeFmt.Clock(v); break;
                    case "hms": r = TimeFmt.Hms(v); break;
                    case "total": r = TimeFmt.Total(v); break;
                    default: r = "unknown function " + p[0]; break;
                }
                sb.Append(r).Append('\n');
            }
            File.WriteAllText(args[1], sb.ToString(), new UTF8Encoding(false));
            return 0;
        }
    }
}
