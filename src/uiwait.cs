// Patience for iRacing's UI (D5, 2026-12-03). Pure rules, no UI Automation: compiled into irdeck and on its own by tests\uiwait-test.ps1. C# 5.
// Why: 2026-12-03 22:12 the AI RACE search stopped with "no search box" while the PC was busy: iRacing drew its Set Car panel and the
// Search box a moment after Paddock first looked, and TdLookup looked once. Now the Search box (TdLookup, PickRow) and the Set Car / Set
// Track panel (EnsurePanel) are looked for again every 300 ms for up to 6 s before giving up, and the wait is logged.
using System;
using System.Diagnostics;
using System.Threading;

namespace IRDeck
{
    public static class UiWait
    {
        public const int MaxMs = 6000;   // the longest a step waits for iRacing to draw what it asked for
        public const int StepMs = 300;   // how often it looks again

        // Calls look() until it returns something (not null), every stepMs, for up to maxMs. waitedMs = how long it took (or waited in vain).
        // The first look is at once. sleep / nowMs are for the test (a pretend clock); null = the real ones. stop (may be null): true = give up
        // now (the dialog closed: nothing will appear).
        public static T Until<T>(Func<T> look, int maxMs, int stepMs, out int waitedMs, Action<int> sleep, Func<long> nowMs, Func<bool> stop) where T : class
        {
            if (sleep == null) sleep = Thread.Sleep;
            Stopwatch sw = null;
            if (nowMs == null) { sw = Stopwatch.StartNew(); nowMs = delegate { return sw.ElapsedMilliseconds; }; }
            long t0 = nowMs();
            for (;;)
            {
                T found = look();
                long spent = nowMs() - t0;
                if (found != null) { waitedMs = (int)spent; return found; }
                if (spent >= maxMs || (stop != null && stop())) { waitedMs = (int)spent; return null; }
                sleep((int)Math.Max(1, Math.Min(stepMs, maxMs - spent)));
            }
        }

        public static T Until<T>(Func<T> look, out int waitedMs) where T : class { return Until(look, MaxMs, StepMs, out waitedMs, null, null, null); }

        // the log line for a wait: nothing for an instant find, else how long it waited and whether it came
        public static string Said(string what, int waitedMs, bool found)
        {
            if (found && waitedMs < StepMs) return null;
            return found ? what + " appeared after " + (waitedMs / 1000.0).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture) + " s"
                         : what + " did not appear in " + (waitedMs / 1000.0).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture) + " s";
        }
    }
}
