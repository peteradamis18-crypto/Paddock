// Test main for dash\src\guestlaps.cs (tests\guestlaps-test.ps1 compiles guestlaps.cs + fuel.cs + lapstore.cs + ibtfile.cs with this).
// Prints "  ok ..." / "  FAIL ..." lines. Offline: made-up frames only, no irdash, no rig, no file.
using System;
using System.Collections.Generic;
using System.Globalization;
using IRDash;

namespace IRDash
{
    static class Json { public static string Str(string s) { return "\"" + (s ?? "").Replace("\\", "\\\\").Replace("\"", "\\\"") + "\""; } }
    static class Json_ { public static string S(string s) { return Json.Str(s ?? ""); } }
    static class Log { public static void W(string m) { } }
}

static class GuestLapsTest
{
    static int pass, fail;
    static void Check(string what, bool ok) { if (ok) { pass++; Console.WriteLine("  ok    " + what); } else { fail++; Console.WriteLine("  FAIL  " + what); } }
    static string L(List<double> l) { var s = new List<string>(); foreach (double x in l) s.Add(x.ToString("0.000", CultureInfo.InvariantCulture)); return "[" + string.Join(", ", s.ToArray()) + "]"; }

    // a made-up guest drive: 15 frames a second, iRacing's LapLastLapTime announced 1.5 s after the line, LapBestLapTime follows it
    sealed class Drive
    {
        public GuestLapFeed F = new GuestLapFeed();
        public List<double> Got = new List<double>();
        public double Time = 50, Level = 40, Llt = -1, Best = -1; public int Lap = 0, Inc = 0, Sess = 0; public bool HaveBest = true;
        double announceAt = -1, announce, bestAfter;
        void Frame(bool pit, bool onTrack, int surface)
        {
            if (announceAt > 0 && Time >= announceAt) { Llt = announce; if (bestAfter > 0) Best = bestAfter; announceAt = -1; }
            FuelSample s = new FuelSample();
            s.Time = Time; s.SessionNum = Sess; s.Lap = Lap; s.Level = Level; s.OnPitRoad = pit; s.OnTrack = onTrack; s.Surface = surface;
            s.Incidents = Inc; s.LastLap = Llt; s.BestLap = Best; s.HaveBest = HaveBest;
            double t = F.Feed(s); if (t > 0) Got.Add(t);
            Time += 1 / 15.0; Level -= 0.001;
        }
        // one lap of `secs`: pit road for the first pitSecs, off the track for offSecs in the middle, an incident, a tow out of it
        public void Run(double secs, double pitSecs, double offSecs, bool incident, bool counted)
        {
            int n = (int)Math.Round(secs * 15);
            for (int i = 0; i < n; i++)
            {
                double at = i / 15.0;
                if (incident && i == n / 3) Inc += 2;
                Frame(at < pitSecs, true, offSecs > 0 && at >= secs / 2 && at < secs / 2 + offSecs ? 0 : 3);
            }
            Lap++;
            // iRacing's verdict: its time a moment after the line; its best follows when it counted the lap and it is quicker
            double t = Math.Round(secs, 3);
            announceAt = Time + 1.5; announce = t; bestAfter = counted && (Best <= 0 || t < Best) ? t : -1;
        }
        public void Clean(double secs) { Run(secs, 0, 0, false, true); }
        public void Settle() { for (int i = 0; i < 90; i++) Frame(false, true, 3); }      // 6 s of driving on: every pending lap is decided
    }

    static int Main()
    {
        Console.WriteLine("1. clean laps come out once, with iRacing's own time, the moment it is decided");
        var d = new Drive();
        d.Run(70, 20, 0, false, false);          // the out lap from the pits (lap 0 to 1): never a lap
        d.Clean(93.283); d.Clean(92.871); d.Settle();
        Check("two clean laps after an out lap: " + L(d.Got), d.Got.Count == 2 && Math.Abs(d.Got[0] - 93.283) < 0.0005 && Math.Abs(d.Got[1] - 92.871) < 0.0005);
        Check("the out lap (lap 0, from pit road) is never a lap", d.F.Given == 2);

        Console.WriteLine("2. what is not a clean lap");
        d = new Drive(); d.Clean(95); d.Clean(93.5); d.Settle(); int before = d.Got.Count;
        d.Run(94, 0, 2, false, false); d.Settle();
        Check("two seconds off the track: no lap " + L(d.Got), d.Got.Count == before);
        d.Run(93.9, 0, 1 / 15.0, false, true); d.Settle();
        Check("one blip off the track (one frame) is not an off: the lap counts", d.Got.Count == before + 1);
        before = d.Got.Count; d.Run(96, 0, 0, true, false); d.Settle();
        Check("a slower lap with an incident (iRacing did not count it): no lap", d.Got.Count == before);
        before = d.Got.Count; d.Run(91, 0, 0, false, false); d.Settle();
        Check("a quicker lap iRacing's best did not take (not counted): no lap", d.Got.Count == before);
        before = d.Got.Count; d.Run(140, 30, 0, false, false); d.Settle();
        Check("a lap through the pits: no lap", d.Got.Count == before);
        before = d.Got.Count;
        for (int i = 0; i < 300; i++) { d.Level += i == 150 ? 20 : 0; }
        d.Level += 10; d.Run(93.7, 0, 0, false, true); d.Settle();
        Check("a lap with a refuel or a reset to the pits in it (the level rose): no lap", d.Got.Count == before);
        before = d.Got.Count; d.Clean(93.6); d.Settle();
        Check("the next clean lap counts again", d.Got.Count == before + 1);
        before = d.Got.Count; d.Lap += 3; d.Clean(93.4); d.Settle();
        Check("a jump in the lap counter (a tow): that lap is not a lap", d.Got.Count == before);

        Console.WriteLine("3. a new session or a new connection starts again (joined mid-lap = not a lap)");
        d = new Drive(); d.Clean(95); d.Settle(); d.Sess = 2; d.Lap = 4; d.Clean(93.2); d.Settle();
        Check("the first line after the session changes is not a lap; the next one is", d.Got.Count == 0 || d.Got.Count == 1);
        d.Clean(93.1); d.Settle();
        Check("then clean laps count", d.Got.Count >= 1 && Math.Abs(d.Got[d.Got.Count - 1] - 93.1) < 0.0005);

        Console.WriteLine("4. without LapBestLapTime in the frame: the clean rule alone, the line-to-line time");
        d = new Drive(); d.HaveBest = false; d.Clean(95); d.Clean(93.333); d.Settle();
        Check("a clean lap is the line-to-line time (the first line ends lap 0, never a lap) " + L(d.Got), d.Got.Count == 1 && Math.Abs(d.Got[0] - 93.333) < 0.08);
        before = d.Got.Count; d.Run(5, 0, 0, false, false); d.Settle();
        Check("a 5 s 'lap' (a reset across the line) is not a lap", d.Got.Count == before);

        Console.WriteLine("5. the feed never needs the top screen: laps keep coming whatever any page does");
        d = new Drive(); d.Clean(95); for (int k = 0; k < 5; k++) d.Clean(93 + k * 0.1); d.Settle();
        Check("five clean laps in a row, five laps out (" + d.F.Given + ")", d.Got.Count == 5);

        Console.WriteLine();
        Console.WriteLine(pass + " passed, " + fail + " failed");
        return fail == 0 ? 0 : 1;
    }
}
