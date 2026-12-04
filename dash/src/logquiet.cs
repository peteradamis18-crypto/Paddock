// Log lines that say the same thing again and again are written once (W9-C, findings pass 7 section 4).
// Pure helpers with no dependencies, so tests\log-quiet-test.ps1 can compile this file alone.
//   Rig Doctor: its counts line only when the three counts change, plus one line a day.
//   Maps at start: a track's "not enough track covered yet" line only when its coverage figure changed since the last start
//   (the figures are kept in dash\maps\uncovered.txt); the rest are one "unchanged" line.
using System;
using System.Collections.Generic;
using System.Text;

namespace IRDash
{
    static class LogQuiet
    {
        // true = write the doctor's counts line now. counts is e.g. "17 fine, 0 to look at, 0 to fix"; day is yyyy-MM-dd.
        public static bool DoctorChanged(string counts, ref string lastCounts, ref string lastDay, string day)
        {
            bool changed = counts != lastCounts || day != lastDay;
            lastCounts = counts; lastDay = day;
            return changed;
        }

        // true = the figure for this track differs from the stored one (or there was none): log it. The stored figure is updated.
        public static bool MapChanged(Dictionary<string, string> stored, string key, string figure)
        {
            string old;
            bool same = stored.TryGetValue(key, out old) && old == figure;
            stored[key] = figure;
            return !same;
        }

        public static Dictionary<string, string> ParseFigures(string text)
        {
            Dictionary<string, string> d = new Dictionary<string, string>();
            foreach (string raw in (text ?? "").Split('\n'))
            {
                string line = raw.TrimEnd('\r');
                int t = line.IndexOf('\t');
                if (t > 0) d[line.Substring(0, t)] = line.Substring(t + 1);
            }
            return d;
        }

        public static string FormatFigures(Dictionary<string, string> d)
        {
            List<string> keys = new List<string>(d.Keys);
            keys.Sort(StringComparer.Ordinal);
            StringBuilder sb = new StringBuilder();
            foreach (string k in keys) sb.Append(k).Append('\t').Append(d[k]).Append('\n');
            return sb.ToString();
        }

        public static string UnchangedLine(int n)
        {
            return "maps: " + n + " track" + (n == 1 ? "" : "s") + " not covered enough yet (unchanged)";
        }
    }
}
