// O1: auto-cool's pure rules (no irdash types: tests\ac-test.ps1 compiles this file on its own with fake clocks).
// The log (2026-11-30 .. 12-03) showed ac.py run every 2 minutes all night: 2,533 calls in 3.7 days, 2,524 of them with no session,
// 86 to 116 every hour of the day, 55 minutes of CPU, one log line each.
using System;

namespace IRDash
{
    static class AcRules
    {
        public const int AwakeEveryMs = 120000;      // Peter is about: the room is kept right for a drive
        public const int QuietEveryMs = 600000;      // nobody about, quiet hours, or a session on (W0-3: no python mid-race)
        public const double AwayMinutes = 60;        // no keyboard, mouse or deck press for this long = nobody about
        public const int SummaryEveryMin = 60;

        // 23:00 to 07:00
        public static bool QuietHour(int hour) { return hour >= 23 || hour < 7; }

        // the gap between two auto-cool looks. A session on keeps W0-3's 10 minutes. Quiet hours: 10 minutes. Otherwise 2 minutes while
        // Peter is about (the sim running, or input / a press in the last hour), else 10.
        public static int EveryMs(bool sessionOn, bool simRunning, int hour, double idleMinutes)
        {
            if (sessionOn) return QuietEveryMs;
            if (QuietHour(hour)) return QuietEveryMs;
            if (simRunning) return AwakeEveryMs;
            return idleMinutes >= AwayMinutes ? QuietEveryMs : AwakeEveryMs;
        }

        // ac.py's per-call line ("ac: python auto took ...") only for a call worth reading: anything but the auto look, a slow one, or a
        // look that did something; the plain auto looks are counted into one line an hour (SummaryDue)
        // S2 (findings-pass-5 item 12): a look that switched the AC has its own "ac auto: AC: ..." line from Tick, so its timing line went
        // too (two lines per change); only a slow auto look keeps one
        public static bool LogCall(string verb, double wallSec, bool acted)
        {
            if (verb != "auto") return true;
            return wallSec >= 15;
        }

        public static bool SummaryDue(DateTime lastSummary, DateTime now, int looks)
        {
            return looks > 0 && (now - lastSummary).TotalMinutes >= SummaryEveryMin;
        }
    }
}
