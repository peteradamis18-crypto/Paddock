// Drives ScreenSettle (W12-D, the ScreenSettle part of dash\src\gallery.cs) for tests\gallery-test.ps1 with a pretend clock and
// pretend screen layouts: no window is made, moved or looked at. Prints one name=value per line.
// The gallery and KeepDash are played the way they use it: the gallery looks every 0.6 s, KeepDash every 2 s.
using System;
using System.Collections.Generic;
using System.Drawing;
using IRDash;
static class P
{
    static readonly Rectangle Dash = new Rectangle(320, -1080, 1920, 1080);
    static readonly Rectangle[] Normal = { new Rectangle(0, 0, 2560, 1440), new Rectangle(-2560, 0, 2560, 1440), new Rectangle(2560, 0, 2560, 1440), Dash };
    static readonly Rectangle[] One = { new Rectangle(0, 0, 1920, 1080) };     // 18:20 on 2026-12-04: Windows saw one screen for 4 s
    static readonly Rectangle[] Moved = { new Rectangle(0, 0, 2560, 1440), new Rectangle(-2560, 0, 2560, 1440), new Rectangle(2560, 0, 2560, 1440), new Rectangle(0, -1080, 1920, 1080) };
    static readonly DateTime T0 = new DateTime(2026, 12, 4, 18, 20, 0);

    // the layout at second t: 'other' from 'from' for 'hold' seconds, else Normal
    static Rectangle[] At(double t, double from, double hold, Rectangle[] other) { return t >= from && t < from + hold ? other : Normal; }

    static int RaceScreens(Rectangle[] s) { int n = 0; foreach (Rectangle r in s) if (r.Width == 2560 && r.Height == 1440) n++; return n; }

    static Rectangle Top(Rectangle[] s) { Rectangle b = s[0]; foreach (Rectangle r in s) if (r.Y < b.Y) b = r; return b; }

    // the gallery: shows while three race screens are there; acts only on a steady layout. Returns "stops,starts,firstStartAt"
    static string Gallery(double from, double hold, Rectangle[] other)
    {
        ScreenSettle s = new ScreenSettle();
        bool showing = false; int stops = 0, starts = 0; double first = -1;
        for (double t = 0; t < 30; t += 0.6)
        {
            Rectangle[] lay = At(t, from, hold, other);
            if (!s.Steady(ScreenSettle.Key(lay), T0.AddSeconds(t))) continue;     // carry on as before
            bool want = RaceScreens(lay) == 3;
            if (want && !showing) { showing = true; if (first < 0) first = t; else starts++; }
            else if (!want && showing) { showing = false; stops++; }
        }
        return stops + "," + starts + "," + first.ToString("0.0", System.Globalization.CultureInfo.InvariantCulture);
    }

    // W16-B: the gallery at its real cadence (a tick every 1.2 s while showing, every 2.0 s while hidden; SimWatch.ShowingTickMs
    // and HiddenTickMs, which the test checks are 1200 and 2000). Returns "stops,starts,stopDelay,startDelay": the delays are
    // from the tick that first saw the new layout to the tick that acted on it (-1.0 = no such action)
    static string GalleryCadence(double from, double hold, Rectangle[] other)
    {
        ScreenSettle s = new ScreenSettle();
        bool showing = false; int stops = 0, starts = 0; double stopDelay = -1, startDelay = -1, firstSeen = -1;
        string lastKey = null;
        for (double t = 0; t < 40; t += showing ? 1.2 : 2.0)
        {
            Rectangle[] lay = At(t, from, hold, other);
            string key = ScreenSettle.Key(lay);
            if (key != lastKey) { lastKey = key; firstSeen = t; }
            if (!s.Steady(key, T0.AddSeconds(t))) continue;
            bool want = RaceScreens(lay) == 3;
            if (want && !showing) { showing = true; if (t > 0) { starts++; startDelay = t - firstSeen; } }
            else if (!want && showing) { showing = false; stops++; stopDelay = t - firstSeen; }
        }
        System.Globalization.CultureInfo inv = System.Globalization.CultureInfo.InvariantCulture;
        return stops + "," + starts + "," + stopDelay.ToString("0.0", inv) + "," + startDelay.ToString("0.0", inv);
    }

    // KeepDash: moves the window to the top screen when allowed and it is not there. Returns "moves,firstMoveAt,lastTarget"
    static string KeepDash(double from, double hold, Rectangle[] other)
    {
        ScreenSettle s = new ScreenSettle();
        Rectangle win = Dash; int moves = 0; double first = -1;
        for (double t = 0; t < 30; t += 2)
        {
            Rectangle[] lay = At(t, from, hold, other);
            if (!s.DashMayMove(lay, T0.AddSeconds(t))) continue;
            Rectangle b = Top(lay);
            if (b != win) { win = b; moves++; if (first < 0) first = t; }
        }
        return moves + "," + first.ToString("0.0", System.Globalization.CultureInfo.InvariantCulture) + "," + win.X + "," + win.Y;
    }

    static void Main()
    {
        // the first layout ever is acted on at once (no 3 s wait at startup)
        ScreenSettle a = new ScreenSettle();
        Console.WriteLine("first=" + a.Steady(ScreenSettle.Key(Normal), T0));
        Console.WriteLine("same=" + a.Steady(ScreenSettle.Key(Normal), T0.AddSeconds(0.1)));
        Console.WriteLine("dashfirst=" + new ScreenSettle().DashMayMove(Normal, T0));
        // the order Windows lists the screens in does not matter
        Rectangle[] rev = (Rectangle[])Normal.Clone(); Array.Reverse(rev);
        Console.WriteLine("order=" + (ScreenSettle.Key(rev) == ScreenSettle.Key(Normal)));
        // a new layout: not at 0, 2.9 s; yes at 3.0 s
        Console.WriteLine("new0=" + a.Steady(ScreenSettle.Key(One), T0.AddSeconds(1)));
        Console.WriteLine("new29=" + a.Steady(ScreenSettle.Key(One), T0.AddSeconds(3.9)));
        Console.WriteLine("new30=" + a.Steady(ScreenSettle.Key(One), T0.AddSeconds(4.0)));
        // a flip that changes again before 3 s starts the count afresh
        ScreenSettle b = new ScreenSettle();
        b.Steady(ScreenSettle.Key(Normal), T0);
        b.Steady(ScreenSettle.Key(One), T0.AddSeconds(1));
        b.Steady(ScreenSettle.Key(Moved), T0.AddSeconds(2));
        Console.WriteLine("restart=" + b.Steady(ScreenSettle.Key(Moved), T0.AddSeconds(4.5)) + "," + b.Steady(ScreenSettle.Key(Moved), T0.AddSeconds(5.0)));
        // the dashboard never moves onto one screen, however long it lasts
        ScreenSettle c = new ScreenSettle();
        Console.WriteLine("dashone=" + c.DashMayMove(One, T0) + "," + c.DashMayMove(One, T0.AddSeconds(60)));

        Console.WriteLine("gal_flip2=" + Gallery(10, 2, One));
        Console.WriteLine("gal_hold4=" + Gallery(10, 4, One));
        Console.WriteLine("gal_steady=" + Gallery(0, 0, One));
        Console.WriteLine("cad_flip2=" + GalleryCadence(10, 2, One));
        Console.WriteLine("cad_hold8=" + GalleryCadence(10, 8, One));
        Console.WriteLine("cad_steady=" + GalleryCadence(0, 0, One));
        Console.WriteLine("dash_flip2=" + KeepDash(10, 2, One));
        Console.WriteLine("dash_hold4=" + KeepDash(10, 4, One));
        Console.WriteLine("dash_hold20=" + KeepDash(10, 20, One));
        Console.WriteLine("dash_moved2=" + KeepDash(10, 2, Moved));
        Console.WriteLine("dash_moved8=" + KeepDash(10, 8, Moved));
    }
}
