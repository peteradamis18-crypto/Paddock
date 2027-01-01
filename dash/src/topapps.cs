// Top-Screen App Freedom (dash\src\topapps.cs):
// Lets Peter open and use SimHub, Simucube Tuner, Trading Paints, CrewChief, SensitHaptics,
// or any rescued utility cleanly on the TOP monitor even while iRacing spans all 3 lower racing monitors.
//   - Never lets Paddock Chrome stay WS_EX_TOPMOST (EnsureDashNotTopmost).
//   - Handles /api/do?c=topapp&a=<yield|unpin|paddock|simhub|tuner|crewchief|tradingpaints|sensit|rescue>.
//   - Moves & fits target apps centered with 32 px margin inside the top screen bounds, unminimized, above Paddock.
//   - Never touches iRacingSim64DX11 or irDashies overlay windows.
// C# 5 only (Windows' csc.exe).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace IRDash
{
    static class TopApps
    {
        delegate bool EnumProc(IntPtr h, IntPtr l);

        [StructLayout(LayoutKind.Sequential)]
        struct WinRect { public int Left, Top, Right, Bottom; }

        [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
        [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out WinRect r);
        [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int idx);
        [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
        [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
        [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
        [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
        [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int val, int cb);

        static readonly IntPtr HWND_TOP = IntPtr.Zero;
        static readonly IntPtr HWND_BOTTOM = new IntPtr(1);
        static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
        static readonly IntPtr HWND_NOTOPMOST = new IntPtr(-2);

        const int GWL_EXSTYLE = -20;
        const int WS_EX_TOPMOST = 0x00000008;
        const int WS_EX_TOOLWINDOW = 0x00000080;
        const int WS_EX_APPWINDOW = 0x00040000;
        const int SW_SHOW = 5;
        const int SW_RESTORE = 9;
        const uint GW_OWNER = 4;
        const int DWMWA_CLOAKED = 14;
        const uint SWP_NOSIZE = 0x0001;
        const uint SWP_NOMOVE = 0x0002;
        const uint SWP_NOZORDER = 0x0004;
        const uint SWP_NOACTIVATE = 0x0010;
        const uint SWP_SHOWWINDOW = 0x0040;
        const uint SWP_NOOWNERZORDER = 0x0200;
        const int TopMarginPx = 32;

        // Test seam (optional override for unit tests)
        public static Func<Rectangle> TopScreenOverride = null;

        sealed class AppSpec
        {
            public string Id;
            public string Label;
            public string[] Procs;
            public string[] Exes;
            public string[] TitleHints;
            public bool LaunchIfMissing;
            public bool ExcludeToolSaveBits;
        }

        static AppSpec SpecFor(string arg)
        {
            string pf = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            string pf86 = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            switch (arg)
            {
                case "simhub":
                    return new AppSpec
                    {
                        Id = "simhub",
                        Label = "SIMHUB",
                        Procs = new[] { "SimHubWPF" },
                        Exes = new[] {
                            Path.Combine(pf86, @"SimHub\SimHubWPF.exe"),
                            Path.Combine(pf, @"SimHub\SimHubWPF.exe")
                        },
                        TitleHints = new[] { "SimHub" },
                        LaunchIfMissing = true
                    };
                case "tuner":
                case "simucube":
                    return new AppSpec
                    {
                        Id = "tuner",
                        Label = "SIMUCUBE TUNER",
                        Procs = new[] { "sc-tuner" },
                        Exes = new[] {
                            Path.Combine(pf, @"SimucubeTuner\sc-tuner.exe"),
                            Path.Combine(pf86, @"SimucubeTuner\sc-tuner.exe")
                        },
                        TitleHints = new[] { "Simucube", "Tuner" },
                        LaunchIfMissing = true,
                        ExcludeToolSaveBits = true
                    };
                case "tradingpaints":
                case "tp":
                    return new AppSpec
                    {
                        Id = "tradingpaints",
                        Label = "TRADING PAINTS",
                        Procs = new[] { "Trading Paints", "TradingPaints", "TPDownloader" },
                        Exes = new[] {
                            Path.Combine(pf86, @"Trading Paints\Trading Paints.exe"),
                            Path.Combine(pf, @"Trading Paints\Trading Paints.exe"),
                            Path.Combine(local, @"Trading Paints\Trading Paints.exe"),
                            Path.Combine(local, @"Programs\Trading Paints\Trading Paints.exe")
                        },
                        TitleHints = new[] { "Trading Paints" },
                        LaunchIfMissing = true
                    };
                case "crewchief":
                    return new AppSpec
                    {
                        Id = "crewchief",
                        Label = "CREW CHIEF",
                        Procs = new[] { "CrewChiefV4" },
                        Exes = new[] {
                            Path.Combine(pf86, @"Britton IT Ltd\CrewChiefV4\CrewChiefV4.exe"),
                            Path.Combine(pf, @"Britton IT Ltd\CrewChiefV4\CrewChiefV4.exe")
                        },
                        TitleHints = new[] { "Crew Chief", "CrewChief" },
                        LaunchIfMissing = true
                    };
                case "sensit":
                    return new AppSpec
                    {
                        Id = "sensit",
                        Label = "SENSIT HAPTICS",
                        Procs = new[] { "cockpit_v2" },
                        Exes = new[] {
                            Path.Combine(local, @"SensitHaptics Cockpit V2\cockpit_v2.exe")
                        },
                        TitleHints = new[] { "SensitHaptics", "Cockpit" },
                        LaunchIfMissing = true
                    };
                default:
                    return null;
            }
        }

        // Processes never touched by "rescue"
        static readonly HashSet<string> RescueExcludedProcs = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "iRacingSim64DX11", "iRacingSim64", "iRacingService64", "iRacingLauncher64", "iRacingUpdater",
            "irdash", "irdeck", "irdashies", "RaceLabApps", "Kapps", "iOverlay",
            "SearchHost", "StartMenuExperienceHost", "ShellExperienceHost", "TextInputHost",
            "LockApp", "dwm", "csrss", "winlogon", "NVIDIA Overlay", "NVDisplay.Container", "nvcontainer"
        };

        static readonly HashSet<string> RescueExcludedClasses = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "Progman", "WorkerW",
            "NotifyIconOverflowWindow", "Windows.UI.Core.CoreWindow", "TopLevelWindowForOverflowXamlIsland",
            "EdgeUiInputTopWndClass", "NativeHWNDHost"
        };

        public static bool Handles(string cmd)
        {
            return string.Equals(cmd, "topapp", StringComparison.OrdinalIgnoreCase);
        }

        // Highest monitor (lowest Bounds.Top) — matches Program.PickScreen()
        public static Screen TopScreen()
        {
            Screen[] all = Screen.AllScreens;
            if (all == null || all.Length == 0) return Screen.PrimaryScreen;
            Screen best = all[0];
            for (int i = 1; i < all.Length; i++)
            {
                if (all[i].Bounds.Top < best.Bounds.Top) best = all[i];
            }
            return best;
        }

        public static Rectangle TopScreenBounds()
        {
            if (TopScreenOverride != null) return TopScreenOverride();
            Screen sc = TopScreen();
            return sc != null ? sc.Bounds : new Rectangle(0, 0, 1920, 1080);
        }

        public static string TopMonitorRectJson()
        {
            Screen sc = TopScreen();
            Rectangle b = TopScreenBounds();
            Rectangle w = sc != null ? sc.WorkingArea : b;
            string dev = sc != null ? (sc.DeviceName ?? "") : "";
            int count = Screen.AllScreens != null ? Screen.AllScreens.Length : 1;
            CultureInfo inv = CultureInfo.InvariantCulture;
            return "{\"x\":" + b.X.ToString(inv)
                + ",\"y\":" + b.Y.ToString(inv)
                + ",\"width\":" + b.Width.ToString(inv)
                + ",\"height\":" + b.Height.ToString(inv)
                + ",\"right\":" + b.Right.ToString(inv)
                + ",\"bottom\":" + b.Bottom.ToString(inv)
                + ",\"workX\":" + w.X.ToString(inv)
                + ",\"workY\":" + w.Y.ToString(inv)
                + ",\"workWidth\":" + w.Width.ToString(inv)
                + ",\"workHeight\":" + w.Height.ToString(inv)
                + ",\"device\":" + Json_.S(dev)
                + ",\"screens\":" + count.ToString(inv) + "}";
        }

        // Clears WS_EX_TOPMOST off Paddock's Chrome/Edge window(s) so apps opened on the top screen never get buried behind Paddock.
        public static void EnsureDashNotTopmost()
        {
            try
            {
                List<IntPtr> dash = FindDashWindows();
                for (int i = 0; i < dash.Count; i++)
                {
                    IntPtr h = dash[i];
                    if (h == IntPtr.Zero || !IsWindow(h)) continue;
                    int ex = GetWindowLong(h, GWL_EXSTYLE);
                    if ((ex & WS_EX_TOPMOST) != 0)
                    {
                        SetWindowPos(h, HWND_NOTOPMOST, 0, 0, 0, 0,
                            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
                    }
                }
            }
            catch (Exception ex)
            {
                Log.W("topapps: EnsureDashNotTopmost: " + ex.Message);
            }
        }

        public static bool Do(string cmd, string arg)
        {
            if (!Handles(cmd)) return false;
            string a = (arg ?? "").Trim().ToLowerInvariant();
            if (a.Length == 0) return false;

            if (a == "yield" || a == "unpin")
            {
                return YieldTopScreen();
            }
            if (a == "paddock")
            {
                return FocusPaddock();
            }
            if (a == "rescue")
            {
                return RescueHiddenApp();
            }

            AppSpec spec = SpecFor(a);
            if (spec == null) return false;
            return OpenOrRaiseOnTop(spec);
        }

        static bool YieldTopScreen()
        {
            try
            {
                Rectangle top = TopScreenBounds();
                List<IntPtr> dash = FindDashWindows();
                HashSet<IntPtr> dashSet = new HashSet<IntPtr>(dash);
                for (int i = 0; i < dash.Count; i++)
                {
                    IntPtr h = dash[i];
                    if (h == IntPtr.Zero || !IsWindow(h)) continue;
                    SetWindowPos(h, HWND_NOTOPMOST, 0, 0, 0, 0,
                        SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
                    SetWindowPos(h, HWND_BOTTOM, 0, 0, 0, 0,
                        SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
                }
                // If another visible app is already waiting on the top monitor, give it focus so it surfaces immediately.
                IntPtr other = FindVisibleAppOnTop(top, dashSet);
                if (other != IntPtr.Zero)
                {
                    GiveFocus(other);
                }
                Log.W("topapps: yielded top screen (" + dash.Count + " paddock window(s) sent to bottom)");
                KeyMsg.Set("topapp", "TOP SCREEN YIELDED", "ok");
                return true;
            }
            catch (Exception ex)
            {
                Log.W("topapps: yield: " + ex.Message);
                return false;
            }
        }

        static bool FocusPaddock()
        {
            try
            {
                Rectangle top = TopScreenBounds();
                List<IntPtr> dash = FindDashWindows();
                if (dash.Count == 0)
                {
                    Log.W("topapps: paddock: no dashboard window found");
                    return false;
                }
                for (int i = 0; i < dash.Count; i++)
                {
                    IntPtr h = dash[i];
                    if (h == IntPtr.Zero || !IsWindow(h)) continue;
                    if (IsIconic(h)) ShowWindow(h, SW_RESTORE);
                    // Bring cleanly to front of the top screen, strictly HWND_NOTOPMOST (never locking topmost!)
                    SetWindowPos(h, HWND_NOTOPMOST, top.X, top.Y, top.Width, top.Height,
                        SWP_SHOWWINDOW | SWP_NOOWNERZORDER);
                    SetWindowPos(h, HWND_TOP, 0, 0, 0, 0,
                        SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW | SWP_NOOWNERZORDER);
                    if (i == 0) GiveFocus(h);
                }
                Log.W("topapps: brought Paddock to front (not-topmost)");
                return true;
            }
            catch (Exception ex)
            {
                Log.W("topapps: paddock: " + ex.Message);
                return false;
            }
        }

        static bool OpenOrRaiseOnTop(AppSpec spec)
        {
            try
            {
                EnsureDashNotTopmost();
                IntPtr h = FindAppWindow(spec, true);
                if (h != IntPtr.Zero)
                {
                    MoveAndRaiseOnTop(h, spec.Label);
                    KeyMsg.Set("topapp", spec.Label + " ON TOP", "ok");
                    return true;
                }

                // Some tray apps (e.g. Simucube Tuner, CrewChief, Sensit) keep a hidden main window when minimized to tray
                IntPtr hidden = FindAppWindow(spec, false);
                if (hidden != IntPtr.Zero)
                {
                    ShowWindow(hidden, SW_SHOW);
                    ShowWindow(hidden, SW_RESTORE);
                    MoveAndRaiseOnTop(hidden, spec.Label);
                    KeyMsg.Set("topapp", spec.Label + " ON TOP", "ok");
                    return true;
                }

                if (!spec.LaunchIfMissing)
                {
                    Log.W("topapps: " + spec.Id + " is not running");
                    KeyMsg.Set("topapp", spec.Label + " NOT RUNNING", "no");
                    return false;
                }

                string exe = FirstExistingExe(spec.Exes);
                if (exe == null)
                {
                    Log.W("topapps: " + spec.Id + " exe not found");
                    KeyMsg.Set("topapp", spec.Label + " NOT INSTALLED", "no");
                    return false;
                }

                LaunchProcess(exe);
                Log.W("topapps: launched " + exe + " (waiting for window to place on top screen)");
                KeyMsg.Set("topapp", "OPENING " + spec.Label, "wait");
                WaitAndPlaceAsync(spec);
                return true;
            }
            catch (Exception ex)
            {
                Log.W("topapps: " + spec.Id + ": " + ex.Message);
                return false;
            }
        }

        static void WaitAndPlaceAsync(AppSpec spec)
        {
            Thread th = new Thread(delegate ()
            {
                try
                {
                    IntPtr found = IntPtr.Zero;
                    for (int i = 0; i < 40; i++)
                    {
                        Thread.Sleep(250);
                        found = FindAppWindow(spec, true);
                        if (found != IntPtr.Zero) break;
                    }
                    if (found == IntPtr.Zero)
                    {
                        Log.W("topapps: " + spec.Id + " window did not appear within 10 s");
                        return;
                    }
                    EnsureDashNotTopmost();
                    MoveAndRaiseOnTop(found, spec.Label);
                    // Re-verify once ~700 ms later in case the app restores its own saved Monitor 0 coords on startup
                    Thread.Sleep(700);
                    if (IsWindow(found) && IsWindowVisible(found))
                    {
                        Rectangle top = TopScreenBounds();
                        WinRect wr;
                        if (GetWindowRect(found, out wr) && !IsRectInsideTop(wr, top))
                        {
                            EnsureDashNotTopmost();
                            MoveAndRaiseOnTop(found, spec.Label);
                        }
                    }
                }
                catch (Exception ex)
                {
                    Log.W("topapps: wait " + spec.Id + ": " + ex.Message);
                }
            });
            th.IsBackground = true;
            th.Name = "TopApps-" + spec.Id;
            th.Start();
        }

        static bool RescueHiddenApp()
        {
            try
            {
                EnsureDashNotTopmost();
                Rectangle top = TopScreenBounds();
                List<IntPtr> dash = FindDashWindows();
                HashSet<IntPtr> dashSet = new HashSet<IntPtr>(dash);

                IntPtr fg = GetForegroundWindow();
                IntPtr target = IntPtr.Zero;
                string targetTitle = "";

                if (fg != IntPtr.Zero && IsRescueCandidate(fg, top, dashSet, out targetTitle))
                {
                    target = fg;
                }
                else
                {
                    EnumWindows(delegate (IntPtr h, IntPtr l)
                    {
                        string title;
                        if (IsRescueCandidate(h, top, dashSet, out title))
                        {
                            target = h;
                            targetTitle = title;
                            return false;
                        }
                        return true;
                    }, IntPtr.Zero);
                }

                if (target == IntPtr.Zero)
                {
                    Log.W("topapps: rescue: no hidden utility window found on lower racing monitors");
                    KeyMsg.Set("topapp", "NO HIDDEN APP ON RACE SCREENS", "ok");
                    return true;
                }

                string label = string.IsNullOrEmpty(targetTitle) ? "APP" : targetTitle;
                if (label.Length > 28) label = label.Substring(0, 28).Trim();
                MoveAndRaiseOnTop(target, label);
                KeyMsg.Set("topapp", "MOVED TO TOP: " + label.ToUpperInvariant(), "ok");
                return true;
            }
            catch (Exception ex)
            {
                Log.W("topapps: rescue: " + ex.Message);
                return false;
            }
        }

        static bool IsRescueCandidate(IntPtr h, Rectangle top, HashSet<IntPtr> dashSet, out string title)
        {
            title = "";
            if (h == IntPtr.Zero || dashSet.Contains(h) || !IsWindow(h) || !IsWindowVisible(h) || IsIconic(h)) return false;
            if (IsCloaked(h)) return false;
            if (GetWindow(h, GW_OWNER) != IntPtr.Zero) return false;

            int ex = GetWindowLong(h, GWL_EXSTYLE);
            if ((ex & WS_EX_TOOLWINDOW) != 0 && (ex & WS_EX_APPWINDOW) == 0) return false;

            string cls = WindowClass(h);
            if (RescueExcludedClasses.Contains(cls)) return false;
            if (cls.IndexOf("QWindowToolSaveBits", StringComparison.OrdinalIgnoreCase) >= 0) return false;

            title = WindowTitle(h);
            if (title.Length == 0) return false;
            if (title.StartsWith("irDashies -", StringComparison.OrdinalIgnoreCase)
                || title.StartsWith("iRacing.com Simulator", StringComparison.OrdinalIgnoreCase)
                || title.StartsWith("iRacing Dash", StringComparison.OrdinalIgnoreCase)
                || title.StartsWith("Paddock", StringComparison.OrdinalIgnoreCase))
                return false;

            WinRect r;
            if (!GetWindowRect(h, out r)) return false;
            int w = r.Right - r.Left;
            int ht = r.Bottom - r.Top;
            if (w < 160 || ht < 100) return false;

            // Only rescue windows currently sitting on a lower/racing screen (outside the top screen)
            int cx = r.Left + w / 2;
            int cy = r.Top + ht / 2;
            if (top.Contains(cx, cy)) return false;
            if (!PointOnAnyOtherScreen(cx, cy, top)) return false;

            string proc = ProcessNameOf(h);
            if (string.IsNullOrEmpty(proc) || RescueExcludedProcs.Contains(proc)) return false;
            return true;
        }

        static bool PointOnAnyOtherScreen(int x, int y, Rectangle top)
        {
            Screen[] all = Screen.AllScreens;
            if (all == null) return false;
            for (int i = 0; i < all.Length; i++)
            {
                Rectangle b = all[i].Bounds;
                if (b.Equals(top)) continue;
                if (b.Contains(x, y)) return true;
            }
            return false;
        }

        static bool IsRectInsideTop(WinRect r, Rectangle top)
        {
            int w = r.Right - r.Left;
            int ht = r.Bottom - r.Top;
            if (w < 160 || ht < 100) return false;
            int cx = r.Left + w / 2;
            int cy = r.Top + ht / 2;
            return top.Contains(cx, cy);
        }

        // Computes a clean centered rectangle with 32 px margin inside the top screen bounds.
        public static Rectangle FitOnTopScreen(Rectangle cur, Rectangle top)
        {
            int maxW = Math.Max(400, top.Width - TopMarginPx * 2);
            int maxH = Math.Max(300, top.Height - TopMarginPx * 2);
            int w = cur.Width;
            int h = cur.Height;
            if (w < 480 || w > maxW) w = Math.Min(maxW, Math.Max(1100, Math.Min(w > 480 ? w : 1400, maxW)));
            if (h < 320 || h > maxH) h = Math.Min(maxH, Math.Max(720, Math.Min(h > 320 ? h : 880, maxH)));
            if (w > maxW) w = maxW;
            if (h > maxH) h = maxH;
            int x = top.Left + (top.Width - w) / 2;
            int y = top.Top + (top.Height - h) / 2;
            if (x < top.Left + TopMarginPx) x = top.Left + TopMarginPx;
            if (y < top.Top + TopMarginPx) y = top.Top + TopMarginPx;
            return new Rectangle(x, y, w, h);
        }

        static void MoveAndRaiseOnTop(IntPtr h, string label)
        {
            if (h == IntPtr.Zero || !IsWindow(h)) return;
            EnsureDashNotTopmost();

            if (IsIconic(h) || IsZoomed(h))
            {
                ShowWindow(h, SW_RESTORE);
                Thread.Sleep(60);
            }
            else if (!IsWindowVisible(h))
            {
                ShowWindow(h, SW_SHOW);
            }

            Rectangle top = TopScreenBounds();
            WinRect r;
            Rectangle cur = GetWindowRect(h, out r)
                ? new Rectangle(r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top)
                : new Rectangle(0, 0, 1280, 820);

            Rectangle target = FitOnTopScreen(cur, top);

            // Move & fit cleanly onto top monitor
            SetWindowPos(h, HWND_TOP, target.X, target.Y, target.Width, target.Height,
                SWP_SHOWWINDOW | SWP_NOOWNERZORDER);

            // Momentary TOPMOST -> NOTOPMOST bump guarantees the window lands cleanly ABOVE Paddock
            // without ever leaving it stuck always-on-top!
            SetWindowPos(h, HWND_TOPMOST, 0, 0, 0, 0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW | SWP_NOOWNERZORDER);
            SetWindowPos(h, HWND_NOTOPMOST, 0, 0, 0, 0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW | SWP_NOOWNERZORDER);

            GiveFocus(h);
            Log.W("topapps: placed " + label + " at " + target.X + "," + target.Y + " " + target.Width + "x" + target.Height + " on top screen");
        }

        static IntPtr FindAppWindow(AppSpec spec, bool visibleOnly)
        {
            HashSet<uint> pids = PidsOf(spec.Procs);
            IntPtr best = IntPtr.Zero;
            long bestScore = -1;

            if (pids.Count > 0)
            {
                EnumWindows(delegate (IntPtr h, IntPtr l)
                {
                    uint pid;
                    GetWindowThreadProcessId(h, out pid);
                    if (!pids.Contains(pid)) return true;

                    bool vis = IsWindowVisible(h);
                    if (visibleOnly && !vis) return true;
                    if (vis && IsCloaked(h)) return true;
                    if (GetWindow(h, GW_OWNER) != IntPtr.Zero) return true;

                    string cls = WindowClass(h);
                    if (spec.ExcludeToolSaveBits && cls.IndexOf("QWindowToolSaveBits", StringComparison.OrdinalIgnoreCase) >= 0)
                        return true;

                    int ex = GetWindowLong(h, GWL_EXSTYLE);
                    if ((ex & WS_EX_TOOLWINDOW) != 0 && (ex & WS_EX_APPWINDOW) == 0) return true;

                    string title = WindowTitle(h);
                    WinRect r;
                    int w = 0, ht = 0;
                    if (GetWindowRect(h, out r)) { w = Math.Max(0, r.Right - r.Left); ht = Math.Max(0, r.Bottom - r.Top); }

                    // For hidden tray windows (e.g. Qt QWindowIcon), require a real class/title match
                    if (!vis)
                    {
                        bool looksMain = cls.IndexOf("QWindowIcon", StringComparison.OrdinalIgnoreCase) >= 0
                            || MatchesTitleHint(title, spec.TitleHints);
                        if (!looksMain) return true;
                    }
                    else if (!IsIconic(h) && (w < 120 || ht < 80))
                    {
                        return true;
                    }

                    long score = (long)w * ht;
                    if (MatchesTitleHint(title, spec.TitleHints)) score += 10000000L;
                    if (title.Length > 0) score += 1000000L;
                    if (vis) score += 500000L;
                    if (score > bestScore) { bestScore = score; best = h; }
                    return true;
                }, IntPtr.Zero);
            }

            if (best != IntPtr.Zero) return best;

            // Fallback: title-only match across visible windows (in case process name differs)
            if (visibleOnly && spec.TitleHints != null && spec.TitleHints.Length > 0)
            {
                EnumWindows(delegate (IntPtr h, IntPtr l)
                {
                    if (!IsWindowVisible(h) || IsCloaked(h)) return true;
                    if (GetWindow(h, GW_OWNER) != IntPtr.Zero) return true;
                    string title = WindowTitle(h);
                    if (!MatchesTitleHint(title, spec.TitleHints)) return true;
                    if (IsDashTitle(title)) return true;
                    string cls = WindowClass(h);
                    if (spec.ExcludeToolSaveBits && cls.IndexOf("QWindowToolSaveBits", StringComparison.OrdinalIgnoreCase) >= 0)
                        return true;
                    best = h;
                    return false;
                }, IntPtr.Zero);
            }
            return best;
        }

        static IntPtr FindVisibleAppOnTop(Rectangle top, HashSet<IntPtr> dashSet)
        {
            IntPtr found = IntPtr.Zero;
            EnumWindows(delegate (IntPtr h, IntPtr l)
            {
                if (dashSet.Contains(h) || !IsWindowVisible(h) || IsIconic(h) || IsCloaked(h)) return true;
                if (GetWindow(h, GW_OWNER) != IntPtr.Zero) return true;
                int ex = GetWindowLong(h, GWL_EXSTYLE);
                if ((ex & WS_EX_TOOLWINDOW) != 0 && (ex & WS_EX_APPWINDOW) == 0) return true;
                string cls = WindowClass(h);
                if (RescueExcludedClasses.Contains(cls)) return true;
                string title = WindowTitle(h);
                if (title.Length == 0 || title.StartsWith("irDashies -", StringComparison.OrdinalIgnoreCase)) return true;
                WinRect r;
                if (!GetWindowRect(h, out r)) return true;
                if (!IsRectInsideTop(r, top)) return true;
                string proc = ProcessNameOf(h);
                if (string.IsNullOrEmpty(proc) || RescueExcludedProcs.Contains(proc)) return true;
                found = h;
                return false;
            }, IntPtr.Zero);
            return found;
        }

        static List<IntPtr> FindDashWindows()
        {
            List<IntPtr> list = new List<IntPtr>();
            EnumWindows(delegate (IntPtr h, IntPtr l)
            {
                if (!IsWindow(h)) return true;
                string wt = WindowTitle(h);
                if (!IsDashTitle(wt)) return true;
                string proc = ProcessNameOf(h);
                if (string.Equals(proc, "chrome", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(proc, "msedge", StringComparison.OrdinalIgnoreCase))
                {
                    list.Add(h);
                }
                return true;
            }, IntPtr.Zero);
            return list;
        }

        static bool IsDashTitle(string wt)
        {
            if (string.IsNullOrEmpty(wt)) return false;
            if (wt.IndexOf("player.html", StringComparison.OrdinalIgnoreCase) >= 0) return false;
            return wt.StartsWith("iRacing Dash", StringComparison.OrdinalIgnoreCase)
                || wt.StartsWith("Paddock", StringComparison.OrdinalIgnoreCase)
                || wt.StartsWith("localhost:8199/", StringComparison.OrdinalIgnoreCase);
        }

        static bool MatchesTitleHint(string title, string[] hints)
        {
            if (string.IsNullOrEmpty(title) || hints == null) return false;
            for (int i = 0; i < hints.Length; i++)
            {
                if (title.IndexOf(hints[i], StringComparison.OrdinalIgnoreCase) >= 0) return true;
            }
            return false;
        }

        static HashSet<uint> PidsOf(string[] names)
        {
            HashSet<uint> set = new HashSet<uint>();
            if (names == null) return set;
            for (int i = 0; i < names.Length; i++)
            {
                string n = names[i];
                if (string.IsNullOrEmpty(n)) continue;
                try
                {
                    Process[] ps = Process.GetProcessesByName(n);
                    for (int k = 0; k < ps.Length; k++)
                    {
                        try { set.Add((uint)ps[k].Id); } catch { }
                        finally { try { ps[k].Dispose(); } catch { } }
                    }
                }
                catch { }
            }
            return set;
        }

        static string FirstExistingExe(string[] paths)
        {
            if (paths == null) return null;
            for (int i = 0; i < paths.Length; i++)
            {
                if (!string.IsNullOrEmpty(paths[i]) && File.Exists(paths[i])) return paths[i];
            }
            return null;
        }

        static void LaunchProcess(string exe)
        {
            ProcessStartInfo psi = new ProcessStartInfo(exe);
            psi.UseShellExecute = true;
            string dir = Path.GetDirectoryName(exe);
            if (!string.IsNullOrEmpty(dir)) psi.WorkingDirectory = dir;
            using (Process p = Process.Start(psi)) { }
        }

        static string WindowTitle(IntPtr h)
        {
            StringBuilder sb = new StringBuilder(256);
            GetWindowText(h, sb, sb.Capacity);
            return sb.ToString();
        }

        static string WindowClass(IntPtr h)
        {
            StringBuilder sb = new StringBuilder(128);
            GetClassName(h, sb, sb.Capacity);
            return sb.ToString();
        }

        static string ProcessNameOf(IntPtr h)
        {
            try
            {
                uint pid;
                GetWindowThreadProcessId(h, out pid);
                if (pid == 0) return "";
                using (Process p = Process.GetProcessById((int)pid))
                {
                    return p.ProcessName ?? "";
                }
            }
            catch { return ""; }
        }

        static bool IsCloaked(IntPtr h)
        {
            try
            {
                int cloaked = 0;
                int hr = DwmGetWindowAttribute(h, DWMWA_CLOAKED, out cloaked, sizeof(int));
                return hr == 0 && cloaked != 0;
            }
            catch { return false; }
        }

        static void GiveFocus(IntPtr h)
        {
            if (h == IntPtr.Zero || !IsWindow(h)) return;
            uint pid;
            uint target = GetWindowThreadProcessId(h, out pid);
            uint fg = GetWindowThreadProcessId(GetForegroundWindow(), out pid);
            uint me = GetCurrentThreadId();
            bool aFg = false, aTarget = false;
            try
            {
                if (fg != 0 && fg != me) aFg = AttachThreadInput(me, fg, true);
                if (target != 0 && target != me && target != fg) aTarget = AttachThreadInput(me, target, true);
                BringWindowToTop(h);
                SetForegroundWindow(h);
            }
            catch { }
            finally
            {
                if (aTarget) try { AttachThreadInput(me, target, false); } catch { }
                if (aFg) try { AttachThreadInput(me, fg, false); } catch { }
            }
        }
    }
}
