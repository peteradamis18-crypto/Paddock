// Drives SimWatch (W14-E) and the cost ledger (W16-B), the two parts of dash\src\gallery.cs between their markers, for
// tests\gallery-test.ps1: a pretend clock and a pretend process list count how often the gallery's watch tick looks at the
// processes at its real cadence (1.2 s showing, 2.0 s hidden); then a few real looks (read only) time the kernel's process
// list; then the two test-mode log lines are made from known numbers. No window is made, moved or looked at.
// Prints one name=value per line.
using System;
using System.Diagnostics;
using System.Globalization;
using IRDash;
static class P
{
    static readonly DateTime T0 = new DateTime(2026, 12, 4, 22, 0, 0);
    static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    // a pretend minute of watch ticks at the gallery's own interval for that state; jitter: every other tick fires 15 ms early
    // (a timer is not exact): how many looks
    static int Looks(bool showing, int jitterMs)
    {
        SimWatch w = new SimWatch(); w.Find = delegate (string[] n) { return false; };
        int every = showing ? SimWatch.ShowingTickMs : SimWatch.HiddenTickMs;
        for (int ms = 0, i = 0; ms < 60000; ms += every + (i % 2 == 0 ? -jitterMs : jitterMs), i++)
            w.Running(new string[] { "iRacingSim64DX11", "" }, showing, T0.AddMilliseconds(ms));
        return w.Scans;
    }

    // an extra Evaluate between ticks (a deck command, galon) must not add a look
    static int LooksWithExtras()
    {
        SimWatch w = new SimWatch(); w.Find = delegate (string[] n) { return false; };
        for (int ms = 0; ms < 60000; ms += SimWatch.ShowingTickMs)
        {
            w.Running(new string[] { "x" }, true, T0.AddMilliseconds(ms));
            w.Running(new string[] { "x" }, true, T0.AddMilliseconds(ms + 300));
        }
        return w.Scans;
    }

    // the sim appears at 'at' seconds while showing: seconds until the tick that sees it
    static double Seen(double at)
    {
        SimWatch w = new SimWatch(); bool sim = false;
        w.Find = delegate (string[] n) { return sim; };
        double step = SimWatch.ShowingTickMs / 1000.0;
        for (int i = 0; i < 200; i++)
        {
            double t = i * step;
            sim = t >= at;
            if (w.Running(new string[] { "iRacingSim64DX11" }, true, T0.AddSeconds(t))) return t - at;
        }
        return 99;
    }

    static void Main()
    {
        Console.WriteLine("showTickMs=" + SimWatch.ShowingTickMs);
        Console.WriteLine("hideTickMs=" + SimWatch.HiddenTickMs);
        Console.WriteLine("showing60=" + Looks(true, 0));
        Console.WriteLine("hidden60=" + Looks(false, 0));
        Console.WriteLine("showing60j=" + Looks(true, 15));
        Console.WriteLine("hidden60j=" + Looks(false, 15));
        Console.WriteLine("extras60=" + LooksWithExtras());
        double worst = 0;
        for (double at = 10; at < 12.4; at += 0.05) worst = Math.Max(worst, Seen(at));
        Console.WriteLine("worstSeen=" + worst.ToString("0.00", Inv));
        // Recheck (the galsim test command) looks at once on the next tick
        SimWatch r = new SimWatch(); r.Find = delegate (string[] n) { return false; };
        r.Running(new string[] { "x" }, true, T0); r.Running(new string[] { "x" }, true, T0.AddSeconds(0.1)); r.Recheck(); r.Running(new string[] { "x" }, true, T0.AddSeconds(0.2));
        Console.WriteLine("recheck=" + r.Scans);
        // the real list: this program is found by its name, a made-up one is not, empty names are skipped
        string me = Process.GetCurrentProcess().ProcessName;
        Console.WriteLine("findSelf=" + SimWatch.AnyRunning(new string[] { "", me }));
        Console.WriteLine("findNone=" + SimWatch.AnyRunning(new string[] { "irdash-test-not-running-w14e", "" }));
        Console.WriteLine("findEmpty=" + SimWatch.AnyRunning(new string[] { "", "" }));
        // what one look costs in CPU time, against the old way
        Process self = Process.GetCurrentProcess();
        SimWatch.AnyRunning(new string[] { "iRacingSim64DX11" });
        self.Refresh(); TimeSpan c0 = self.TotalProcessorTime;
        for (int i = 0; i < 200; i++) SimWatch.AnyRunning(new string[] { "iRacingSim64DX11" });
        self.Refresh(); double snapMs = (self.TotalProcessorTime - c0).TotalMilliseconds / 200;
        self.Refresh(); c0 = self.TotalProcessorTime;
        for (int i = 0; i < 200; i++) { Process[] ps = Process.GetProcessesByName("iRacingSim64DX11"); foreach (Process p in ps) p.Dispose(); }
        self.Refresh(); double oldMs = (self.TotalProcessorTime - c0).TotalMilliseconds / 200;
        Console.WriteLine("snapMs=" + snapMs.ToString("0.00", Inv));
        Console.WriteLine("oldMs=" + oldMs.ToString("0.00", Inv));

        // W16-B: the per-state tick line, from known tick costs (a pretend 1000 Hz clock: one tick = 1 ms)
        TickLedger tl = new TickLedger();
        for (int i = 0; i < 40; i++) tl.Add(true, i == 7 ? 48 : 2);
        for (int i = 0; i < 10; i++) tl.Add(false, 1);
        tl.Flips = 2;
        Console.WriteLine("tickLine=" + tl.Line(40, 1000));
        tl.Reset();
        Console.WriteLine("tickLineEmpty=" + tl.Line(0, 1000));
        // the cost line: buckets added from several threads, taken once (and empty after)
        CostLedger.Take(1000); CostLedger.TakeRoutes(1000);
        CostLedger.Add(CostLedger.GalleryTick, 125); CostLedger.Add(CostLedger.GuardLoop, 300); CostLedger.Add(CostLedger.GuardLoop, 1);
        CostLedger.Add(CostLedger.DoctorTick, 12); CostLedger.Add(CostLedger.JobsRun, 0);
        // W18-A: the new buckets and the per-route HTTP time (four routes: the three dearest are named)
        CostLedger.Add(CostLedger.StateTick, 80); CostLedger.Add(CostLedger.GalleryMake, 0); CostLedger.Add(CostLedger.RigProbe, 2);
        CostLedger.Add(CostLedger.ProcScans, 60); CostLedger.Add(CostLedger.SdkReader, 5); CostLedger.Add(CostLedger.RecorderLoop, 3);
        CostLedger.AddHttp("/state", 9); CostLedger.AddHttp("/mydrive", 30); CostLedger.AddHttp("/mydrive", 10); CostLedger.AddHttp("/gallery", 5); CostLedger.AddHttp("/health", 1);
        double[] b = CostLedger.Take(1000);
        Console.WriteLine("costLine=" + CostLedger.Line(1566, 60.0, 410, b, CostLedger.TakeRoutes(1000)));
        double[] after = CostLedger.Take(1000);
        bool empty = after.Length == 11; foreach (double v in after) if (v != 0) empty = false;
        Console.WriteLine("costEmpty=" + (empty && CostLedger.TakeRoutes(1000) == "none"));
        Console.WriteLine("costLineQuiet=" + CostLedger.Line(0, 60.0, 0, CostLedger.Take(1000), CostLedger.TakeRoutes(1000)));
        // at most 64 routes a minute are told apart; the rest count as "other"
        for (int i = 0; i < 70; i++) CostLedger.AddHttp("/r" + i, 1);
        CostLedger.AddHttp("/r69", 100);
        Console.WriteLine("routesCap=" + CostLedger.TakeRoutes(1000));
        CostLedger.Take(1000);
        // W37-A: a connection that sent nothing is "(no request)" and its 2 s wait stays out of the http bucket; the start mark
        CostLedger.AddHttp(null, 2000); CostLedger.AddHttp("", 2000); CostLedger.AddHttp("/api/library", 40);
        double[] nb = CostLedger.Take(1000);
        Console.WriteLine("noReqRoutes=" + CostLedger.TakeRoutes(1000));
        Console.WriteLine("noReqHttp=" + nb[CostLedger.Http].ToString("0", CultureInfo.InvariantCulture));
        Console.WriteLine("costLineScan=" + CostLedger.Line(5600, 60.0, 410, CostLedger.Take(1000), "none", false, true));
        Console.WriteLine("costLineScanAfter=" + CostLedger.Line(5600, 60.0, 410, CostLedger.Take(1000), "none", false, false));
        Console.WriteLine("costLineStart=" + CostLedger.Line(5600, 60.0, 410, CostLedger.Take(1000), "none", true));
        Console.WriteLine("startMarks=" + CostLedger.IsStart(8) + "," + CostLedger.IsStart(59.9) + "," + CostLedger.IsStart(61) + "," + CostLedger.IsStart(-1));
    }
}
