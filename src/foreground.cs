// J1 (2026-12-03): ONE bring-iRacing-forward step for every deck key that clicks in the sim or sends it keys, compiled into irdeck
// (keys\*.exe) and irdash (/api/focus, the fallback when a key exe cannot). C# 5, no libraries.
// Why: Windows refuses the foreground to a background process while Peter's keyboard is in another window. The old FocusWindow
// (an Alt tap, then AttachThreadInput) lost that fight, and the key said "iRacing not in front, press again": the second press
// failed the same way (RESTART 2026-12-02 22:42:55). A deck press for iRacing IS Peter's request to bring iRacing forward.
// The steps, cheapest first, each checked before the next:
//   1. restore a minimised window, Alt tap + SetForegroundWindow (what FocusWindow did)
//   2. AttachThreadInput to the foreground window's thread, BringWindowToTop + SetForegroundWindow
//   3. a private hotkey: register F24 for this thread, send F24 to ourselves, and on its WM_HOTKEY call SetForegroundWindow.
//      Windows lets the process that received the last input event take the foreground, and a registered hotkey is swallowed
//      by Windows (no window, the sim included, ever sees the key). F24 is on no keyboard and bound to nothing on the rig.
//   4. SwitchToThisWindow (the Alt+Tab path)
// Repeated every 250 ms until the time is up. Nothing here types into, clicks or closes any window.
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

namespace IRDeck
{
    public static class Fore
    {
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
        [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
        [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
        [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
        [DllImport("user32.dll")] static extern void SwitchToThisWindow(IntPtr h, bool altTab);
        [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
        [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
        [DllImport("user32.dll")] static extern bool PeekMessage(out MSG m, IntPtr h, uint min, uint max, uint remove);

        [StructLayout(LayoutKind.Sequential)]
        struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x, y; }

        const uint WM_HOTKEY = 0x0312, MOD_NOREPEAT = 0x4000, PM_REMOVE = 1, PM_NOREMOVE = 0;
        public const byte HotVk = 0x87;       // VK_F24: irdeck's private hotkey
        public const byte HotVkDash = 0x85;   // VK_F22: irdash's (both may run at once; each registers its own)
        public const int RetryMs = 3000;      // how long a key keeps asking before it hands over to irdash
        public const int StepMs = 250;

        public static bool InFront(IntPtr h) { return h != IntPtr.Zero && GetForegroundWindow() == h; }

        // The names of the steps, in order (tests\focus-test.ps1 reads this to prove every step is in the loop).
        public static readonly string[] Steps = { "alt-tap", "attach-input", "hotkey", "switch-to" };

        // Bring h to the front within ms. Returns the step that won ("already", "alt-tap", ...) or "" when none did.
        public static string Bring(IntPtr h, int ms, byte hotVk)
        {
            if (h == IntPtr.Zero || !IsWindow(h)) return "";
            if (InFront(h)) return "already";
            Stopwatch sw = Stopwatch.StartNew();
            while (true)
            {
                try { if (IsIconic(h)) ShowWindow(h, 9); } catch { }
                if (AltTap(h)) return "alt-tap";
                if (Attach(h)) return "attach-input";
                if (Hotkey(h, hotVk)) return "hotkey";
                try { SwitchToThisWindow(h, true); Thread.Sleep(120); } catch { }
                if (InFront(h)) return "switch-to";
                if (sw.ElapsedMilliseconds >= ms || !IsWindow(h)) return "";
                Thread.Sleep(StepMs);
                if (InFront(h)) return "switch-to";
            }
        }

        static bool AltTap(IntPtr h)
        {
            keybd_event(0x12, 0, 0, UIntPtr.Zero); keybd_event(0x12, 0, 2, UIntPtr.Zero);   // an Alt tap lets a background process take the foreground
            SetForegroundWindow(h);
            Thread.Sleep(120);
            return InFront(h);
        }

        static bool Attach(IntPtr h)
        {
            uint pid; uint fg = GetWindowThreadProcessId(GetForegroundWindow(), out pid), me = GetCurrentThreadId();
            bool att = fg != 0 && fg != me && AttachThreadInput(me, fg, true);
            try { BringWindowToTop(h); SetForegroundWindow(h); }
            finally { if (att) AttachThreadInput(me, fg, false); }
            Thread.Sleep(120);
            return InFront(h);
        }

        // Step 3: the hotkey. Our own thread's queue gets WM_HOTKEY (hwnd null); the input that caused it is ours, so the
        // foreground lock does not apply to the SetForegroundWindow that follows.
        static bool Hotkey(IntPtr h, byte vk)
        {
            const int id = 0x4A31;
            MSG m;
            PeekMessage(out m, IntPtr.Zero, 0, 0, PM_NOREMOVE);   // makes sure this thread has a message queue
            if (!RegisterHotKey(IntPtr.Zero, id, MOD_NOREPEAT, vk)) return false;   // someone else holds it: skip the step
            try
            {
                keybd_event(vk, 0, 0, UIntPtr.Zero); keybd_event(vk, 0, 2, UIntPtr.Zero);
                Stopwatch sw = Stopwatch.StartNew();
                while (sw.ElapsedMilliseconds < 300)
                {
                    if (PeekMessage(out m, IntPtr.Zero, WM_HOTKEY, WM_HOTKEY, PM_REMOVE) && m.message == WM_HOTKEY)
                    {
                        SetForegroundWindow(h); BringWindowToTop(h);
                        Thread.Sleep(120);
                        return InFront(h);
                    }
                    Thread.Sleep(10);
                }
                return false;
            }
            finally { UnregisterHotKey(IntPtr.Zero, id); }
        }
    }
}
