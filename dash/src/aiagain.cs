// AGAIN after a quit, decided once in irdash (W9-C): /mydrive carries again {ok, car, track, trackShort, at} so the deck's AI RACE key
// and HOME's gold button cannot disagree. A 1:1 port of dash\www\app\pages\home.js aiAgain() (W8-E) and of the two conditions HOME
// checks before it (no official race inside ten minutes; no session now, which MyDrive.Build checks itself).
// Pure: no state, no files, so tests\mydrive-again-test.ps1 compiles it with officialcore.cs (SameTrack) and runs the cases.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class AiAgain
    {
        public const double AgainMs = 12 * 3600000.0;     // home.js AGAIN_MS: the AI weekend is his newest drive for 12 hours
        public const double OfficialSoonSecs = 600;       // home.js OFFICIAL_S

        public sealed class RaceRef { public double StartMs; public string Track = ""; }

        // aiAt / runAt / lastAt / nowMs: ms since 1970; runAt and lastAt 0 = none. races: the library's races (startMs, track).
        public static bool Ok(string car, string track, double aiAt, double nowMs, double runAt, string runPhase, double lastAt, IList<RaceRef> races)
        {
            if (string.IsNullOrEmpty(car) || string.IsNullOrEmpty(track) || !(aiAt > 0) || !(nowMs > 0)) return false;
            if (!(nowMs - aiAt < AgainMs) || aiAt > nowMs + 60000) return false;
            if (runAt > 0 && runAt > aiAt && runPhase == "failed") return false;      // a stopped AGAIN or START: the button is START's way again
            if (lastAt > 0 && lastAt > aiAt) return false;                            // a Test Drive since
            if (races != null)
                foreach (RaceRef r in races)       // a library drive that started after it (two minutes' grace at the same track)
                    if (r != null && r.StartMs > 0 && r.StartMs > aiAt && (r.StartMs > aiAt + 120000 || !OfficialCore.SameTrack(r.Track, track))) return false;
            return true;
        }

        // HOME's officialSoon(upcoming(), now): true when the earliest race of HIS (the schedule's "next" and the day rows marked his) that
        // starts after now starts within ten minutes. officialJson is Official.Json(null); anything unreadable = false.
        public static bool OfficialSoon(string officialJson, double nowMs)
        {
            try
            {
                Dictionary<string, object> o = new JavaScriptSerializer().DeserializeObject(officialJson ?? "") as Dictionary<string, object>;
                if (o == null || !(o.ContainsKey("loaded") && true.Equals(o["loaded"]))) return false;     // home.js races(): nothing until loaded
                double best = double.MaxValue;
                object nx; if (o.TryGetValue("next", out nx)) best = Math.Min(best, StartOf(nx as Dictionary<string, object>, nowMs));
                object days;
                if (o.TryGetValue("days", out days) && days is System.Collections.IEnumerable)
                    foreach (object d in (System.Collections.IEnumerable)days)
                    {
                        Dictionary<string, object> dd = d as Dictionary<string, object>; object rows;
                        if (dd == null || !dd.TryGetValue("rows", out rows) || !(rows is System.Collections.IEnumerable)) continue;
                        foreach (object r in (System.Collections.IEnumerable)rows)
                        {
                            Dictionary<string, object> rd = r as Dictionary<string, object>; object his;
                            if (rd != null && rd.TryGetValue("his", out his) && true.Equals(his)) best = Math.Min(best, StartOf(rd, nowMs));
                        }
                    }
                if (best == double.MaxValue) return false;
                double secs = Math.Floor((best - nowMs) / 1000);
                return secs > 0 && secs <= OfficialSoonSecs;
            }
            catch { return false; }
        }

        // the start (ms) of a schedule row when it is after now, else "never"
        static double StartOf(Dictionary<string, object> row, double nowMs)
        {
            object t;
            if (row == null || !row.TryGetValue("t", out t) || t == null) return double.MaxValue;
            DateTime d;
            if (!DateTime.TryParse(t.ToString(), CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out d)) return double.MaxValue;
            double ms = (d - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
            return ms > nowMs ? ms : double.MaxValue;
        }
    }
}
