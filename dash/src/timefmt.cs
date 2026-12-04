// timefmt.cs (1000x F1): the ONE way irdash writes a lap time, a gap, a delta, a lap clock or a session clock as text.
// Same rules and the same outputs as dash/www/app/lib/format.js (Fmt); tests/timefmt-test.ps1 runs the same cases through
// both and fails when a time is formatted by hand anywhere else.
// Every timing figure is rounded ONCE to whole thousandths and then split into minutes and seconds, so the rounding carries:
// 59.9996 is 1:00.000 (never 0:60.000), 119.9996 is 2:00.000. Thousandths everywhere (Peter: one decimal "is not at all how
// racing is"); only the running lap clock has tenths, and it is cut, never rounded up. The minus is the real one (U+2212).
// C# 5 only.
using System;
using System.Globalization;

namespace IRDash
{
    static class TimeFmt
    {
        public const string None = "–";      // the one "no value" mark (en dash), as Fmt.none
        public const string Minus = "−";     // the real minus sign, as Fmt.MINUS
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

        static bool Ok(double s) { return !double.IsNaN(s) && !double.IsInfinity(s); }
        // JavaScript's Math.round (half up), so both sides agree to the thousandth
        static long Ms(double s) { return (long)Math.Floor(s * 1000 + 0.5); }
        static string P2(long n) { return (n < 10 ? "0" : "") + n.ToString(Inv); }
        static string P3(long n) { return (n < 10 ? "00" : n < 100 ? "0" : "") + n.ToString(Inv); }
        static string SecMs(long ms) { return (ms / 1000).ToString(Inv) + "." + P3(ms % 1000); }                    // 23412 -> 23.412
        static string MinMs(long ms) { long m = ms / 60000, r = ms - m * 60000; return m.ToString(Inv) + ":" + P2(r / 1000) + "." + P3(r % 1000); }

        // a lap: the same form as Time (P2, findings-live-2 item 14: one lap, one format): 93.832 -> 1:33.832, 58.571 -> 58.571 (never
        // 0:58.571); no lap (0, negative, NaN) -> None. Fmt.lap
        public static string Lap(double s) { return Time(s); }

        // a lap or sector time: 1:50.819; under a minute 23.412. Fmt.time
        public static string Time(double s)
        {
            if (!Ok(s) || s <= 0) return None;
            long ms = Ms(s);
            return ms < 60000 ? SecMs(ms) : MinMs(ms);
        }

        // a gap or interval, always signed, in thousandths: +0.873 / −0.342; exactly level (after rounding) 0.000. Fmt.gap
        public static string Gap(double s)
        {
            if (!Ok(s)) return None;
            long ms = Ms(Math.Abs(s));
            return ms == 0 ? "0.000" : (s < 0 ? Minus : "+") + SecMs(ms);
        }

        // a delta to a lap: as Gap, but a minute or more is written with minutes: −1:02.500. Fmt.delta
        public static string Delta(double s)
        {
            if (!Ok(s)) return None;
            long ms = Ms(Math.Abs(s));
            if (ms == 0) return "0.000";
            return (s < 0 ? Minus : "+") + (ms >= 60000 ? MinMs(ms) : SecMs(ms));
        }

        // laps behind: +1L, +2L; under a lap None. Fmt.lapsDown
        public static string LapsDown(double n) { return Ok(n) && n >= 1 ? "+" + ((long)Math.Floor(n)).ToString(Inv) + "L" : None; }

        // the running lap clock to the tenth, cut: 1:12.4, 8.7. Fmt.lapClock
        public static string LapClock(double s)
        {
            if (!Ok(s) || s < 0) return None;
            long t = (long)Math.Floor(s * 10 + 1e-6), m = t / 600, r = t - m * 600;
            string body = (r / 10).ToString(Inv) + "." + (r % 10).ToString(Inv);
            return m > 0 ? m.ToString(Inv) + ":" + (r < 100 ? "0" : "") + body : body;
        }

        // a clock in whole seconds, cut: 9:03, 1:02:33. Fmt.clock
        public static string Clock(double s)
        {
            if (!Ok(s) || s < 0) return None;
            long t = (long)Math.Floor(s + 1e-6), h = t / 3600, m = (t / 60) % 60, x = t % 60;
            return h > 0 ? h.ToString(Inv) + ":" + P2(m) + ":" + P2(x) : m.ToString(Inv) + ":" + P2(x);
        }

        // the session clock, always with hours, cut: 0:12:34, 1:00:00. Fmt.hms
        public static string Hms(double s)
        {
            if (!Ok(s) || s < 0) return None;
            long t = (long)Math.Floor(s + 1e-6), h = t / 3600, m = (t / 60) % 60, x = t % 60;
            return h.ToString(Inv) + ":" + P2(m) + ":" + P2(x);
        }

        // a race's total time in thousandths: 47:12.345, over an hour 1:02:03.456. Fmt.total
        public static string Total(double s)
        {
            if (!Ok(s) || s <= 0) return None;
            long ms = Ms(s);
            if (ms < 3600000) return MinMs(ms);
            long h = ms / 3600000;
            return h.ToString(Inv) + ":" + P2((ms / 60000) % 60) + ":" + P2((ms / 1000) % 60) + "." + P3(ms % 1000);
        }
    }
}
