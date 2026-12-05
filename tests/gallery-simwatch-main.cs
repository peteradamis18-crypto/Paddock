// Drives SimWatch (W14-E, the SimWatch part of dash\src\gallery.cs) for tests\gallery-test.ps1: a pretend clock and a pretend
// process list count how often the gallery's 0.6 s tick looks at the processes; then a few real looks (read only) time the
// kernel's process list. No window is made, moved or looked at. Prints one name=value per line.
using System;
using System.Diagnostics;
using System.Globalization;
using IRDash;
static class P
{
    static readonly DateTime T0 = new DateTime(2026, 12, 4, 22, 0, 0);
    static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    // 60 s of 0.6 s ticks: how many looks
    static int Looks(bool showing)
    {
        SimWatch w = new SimWatch(); w.Find = delegate (string[] n) { return false; };
        for (int i = 0; i < 100; i++) w.Running(new string[] { "iRacingSim64DX11", "" }, showing, T0.AddSeconds(i * 0.6));
        return w.Scans;
    }

    // the sim appears at 'at' seconds while showing: seconds until the tick that sees it
    static double Seen(double at)
    {
        SimWatch w = new SimWatch(); bool sim = false;
        w.Find = delegate (string[] n) { return sim; };
        for (int i = 0; i < 200; i++)
        {
            double t = i * 0.6;
            sim = t >= at;
            if (w.Running(new string[] { "iRacingSim64DX11" }, true, T0.AddSeconds(t))) return t - at;
        }
        return 99;
    }

    static void Main()
    {
        Console.WriteLine("showing60=" + Looks(true));
        Console.WriteLine("hidden60=" + Looks(false));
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
    }
}
