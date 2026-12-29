// Proc (W0-3): the one place irdash looks at the process list, with a counter. About 40 places used to call
// Process.GetProcessesByName inline (never disposed), several every 2 s for the whole race. Now:
//   ByName(name)              a real scan, counted (the caller disposes what it gets)
//   Held(name)                the program's Process, watched through a held handle once found (HasExited costs nothing);
//                             a scan only while it is not there
//   Running(name)             Held(name) != null
//   RunningCached(name, s)    for pages that poll: a held handle answers at once; otherwise the last answer is kept for s
//                             seconds, and while a session is on a program that was missing is not looked for again at all
// Scans / Json(): how many scans, per program name (the load test fails on any scan while a session is on; the perf
// sampler's one 5 s process read for the black box is the only one that does not come through here, on purpose).
// W18-A: also SimWatch (the kernel's process list in one kept buffer, about 1 ms a look), shared by the gallery and RigState;
// ScanTicks (the scans' time, for the cost line) and Clock (a pretend clock for RunningCached in tests).
// Depends on nothing in irdash: tests\jobs-test.ps1 compiles it with jobs.cs.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace IRDash
{
    static class Proc
    {
        static readonly object gate = new object();
        static readonly Dictionary<string, int> perName = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        static readonly Dictionary<string, Process> held = new Dictionary<string, Process>(StringComparer.OrdinalIgnoreCase);
        static readonly Dictionary<string, KeyValuePair<DateTime, bool>> last = new Dictionary<string, KeyValuePair<DateTime, bool>>(StringComparer.OrdinalIgnoreCase);
        static long scans;
        // W18-A: the time the scans took (Stopwatch ticks), taken once a minute by the cost line (gallery.cs CostGather). A field,
        // so proc.cs still compiles on its own.
        public static long ScanTicks;
        // W18-A: the clock RunningCached keeps its answers by (a test sets a pretend one; null = the real clock)
        public static Func<DateTime> Clock;
        static DateTime Now() { return Clock != null ? Clock() : DateTime.UtcNow; }

        // is a session on? (Program sets it to RigState.SessionOn; null = never). Never asked from inside RigState's own probe.
        public static Func<bool> InSession;
        // W21-A: is a program of this name in the kernel's list? (SimWatch's shared pass; a test sets a pretend one; null = always scan)
        public static Func<string, bool> Look = delegate (string name) { return SimWatch.AnyRunning(new[] { name }, 1000); };
        static bool Session() { try { return InSession != null && InSession(); } catch { return false; } }

        public static long Scans { get { return Interlocked.Read(ref scans); } }

        static void Count(string name)
        {
            Interlocked.Increment(ref scans);
            lock (gate) { int n; perName.TryGetValue(name ?? "*", out n); perName[name ?? "*"] = n + 1; }
        }

        // a real scan of the process list (counted). The caller owns (and disposes) what comes back.
        public static Process[] ByName(string name)
        {
            Count(name);
            long t0 = Stopwatch.GetTimestamp();
            try { return Process.GetProcessesByName(name); } catch { return new Process[0]; }
            finally { Interlocked.Add(ref ScanTicks, Stopwatch.GetTimestamp() - t0); }
        }

        // every process (counted as "*")
        public static Process[] All()
        {
            Count("*");
            try { return Process.GetProcesses(); } catch { return new Process[0]; }
        }

        public static void Dispose(Process[] ps) { if (ps == null) return; foreach (Process p in ps) { try { p.Dispose(); } catch { } } }

        [DllImport("user32.dll")] static extern bool IsHungAppWindow(IntPtr hwnd);
        static bool IsHung(Process p)
        {
            try { IntPtr h = p.MainWindowHandle; return h != IntPtr.Zero && IsHungAppWindow(h); }
            catch { return false; }
        }

        // The program's Process, kept with a real handle so the next look is HasExited (no scan). null = not running.
        // Do not dispose what this returns: Proc owns it.
        public static Process Held(string name)
        {
            Process p;
            lock (gate) held.TryGetValue(name, out p);
            if (p != null)
            {
                bool gone; try { gone = p.HasExited || IsHung(p); } catch { gone = true; }
                if (!gone) return p;
                lock (gate) { Process q; if (held.TryGetValue(name, out q) && q == p) held.Remove(name); }
                try { p.Dispose(); } catch { }
            }
            Process[] ps = ByName(name);
            Process keep = null;
            for (int i = 0; i < ps.Length; i++)
            {
                if (keep == null)
                {
                    // reading Handle makes .NET open and keep a real handle (otherwise HasExited would re-open by id, which Windows may reuse);
                    // skip 0-thread zombie processes and hung windows (e.g. hung SimHubWPF waiting on kernel handle teardown)
                    try { if (!ps[i].HasExited && ps[i].Threads.Count > 0 && !IsHung(ps[i]) && ps[i].Handle != IntPtr.Zero) { keep = ps[i]; continue; } } catch { }
                }
                try { ps[i].Dispose(); } catch { }
            }
            lock (gate)
            {
                last[name] = new KeyValuePair<DateTime, bool>(Now(), keep != null);
                if (keep != null)
                {
                    // two threads may have scanned at once: the first one stored wins, the second handle is let go (review W0-3 #9)
                    Process other;
                    if (held.TryGetValue(name, out other) && other != keep)
                    {
                        bool otherGone; try { otherGone = other.HasExited || IsHung(other); } catch { otherGone = true; }
                        if (!otherGone) { try { keep.Dispose(); } catch { } return other; }
                        try { other.Dispose(); } catch { }
                    }
                    held[name] = keep;
                }
            }
            return keep;
        }

        // Held, but while a session is on a program that was missing is not looked for again (no scan every few seconds all race)
        public static Process HeldInSession(string name)
        {
            Process p;
            lock (gate) held.TryGetValue(name, out p);
            if (p != null) { bool gone; try { gone = p.HasExited || IsHung(p); } catch { gone = true; } if (!gone) return p; }
            bool known; lock (gate) known = last.ContainsKey(name);
            if (known && Session()) return null;
            return Held(name);
        }

        public static bool Running(string name) { return Held(name) != null; }

        // For pages that poll every few seconds: never a scan per request.
        public static bool RunningCached(string name, double seconds)
        {
            Process p;
            lock (gate) held.TryGetValue(name, out p);
            if (p != null)
            {
                bool gone; try { gone = p.HasExited || IsHung(p); } catch { gone = true; }
                if (!gone) return true;
                // it ended: that is known without a scan
                lock (gate) { Process q; if (held.TryGetValue(name, out q) && q == p) held.Remove(name); last[name] = new KeyValuePair<DateTime, bool>(Now(), false); }
                try { p.Dispose(); } catch { }
            }
            KeyValuePair<DateTime, bool> l; bool have;
            lock (gate) have = last.TryGetValue(name, out l);
            if (have && (Session() || (Now() - l.Key).TotalSeconds < seconds)) return l.Value;
            // W21-A: a program that is not there costs no .NET scan: the shared kernel list (SimWatch, a pass at most a second old)
            // says so; only one that is there is fetched by name, once, for its held handle
            if (Look != null)
            {
                bool there; try { there = Look(name); } catch { there = true; }
                if (!there) { lock (gate) last[name] = new KeyValuePair<DateTime, bool>(Now(), false); return false; }
            }
            return Held(name) != null;
        }

        // GET /api/test/proc (test mode) and the load test: total scans and per program name
        public static string Json()
        {
            StringBuilder sb = new StringBuilder("{\"scans\":");
            sb.Append(Scans).Append(",\"byName\":{");
            lock (gate)
            {
                bool first = true;
                foreach (KeyValuePair<string, int> kv in perName)
                {
                    if (!first) sb.Append(','); first = false;
                    sb.Append('"').Append(kv.Key.Replace("\\", "\\\\").Replace("\"", "\\\"")).Append("\":").Append(kv.Value);
                }
            }
            return sb.Append("}}").ToString();
        }
    }

    // ---- SimWatch (W14-E) begin: tests\gallery-test.ps1 compiles this part on its own (W18-A: moved here from gallery.cs so RigState asks it too) ----
    // Is the sim program running? The gallery used Process.GetProcessesByName on every 0.6 s tick while it showed: Windows
    // lists every process and thread (about 2 ms in the kernel) and .NET then builds an object for each of them, every tick
    // (2 points of a core for a still picture, STATUS 21:45). Now: the same kernel list into one buffer that is kept, names
    // compared in place (no .NET objects, nothing for the garbage collector).
    // W16-B cadence: the watch tick runs every 1.2 s while showing and every 2.0 s while hidden, with one look on every tick
    // (the sim is seen within 1.2 s, the gallery gone inside 2 s). The gates sit 0.2 s under the tick so a timer that fires a
    // few ms early still looks; an extra Evaluate (a deck command) between ticks does not.
    sealed class SimWatch
    {
        public const int ShowingTickMs = 1200, HiddenTickMs = 2000;
        public const double ShowingEvery = (ShowingTickMs - 200) / 1000.0, HiddenEvery = (HiddenTickMs - 200) / 1000.0;
        DateTime last = DateTime.MinValue; bool up;
        public int Scans;                                    // how many process lists were read (the test counts them)
        public Func<string[], bool> Find = AnyRunning;       // the test swaps in a pretend process list

        public bool Running(string[] names, bool showing, DateTime now)
        {
            if ((now - last).TotalSeconds >= (showing ? ShowingEvery : HiddenEvery))
            {
                last = now; Scans++;
                up = Find(names);
            }
            return up;
        }

        public void Recheck() { last = DateTime.MinValue; }

        [DllImport("ntdll.dll")] static extern int NtQuerySystemInformation(int cls, IntPtr buf, int len, out int need);
        static readonly object bufGate = new object();
        static IntPtr buf = IntPtr.Zero; static int bufSize = 1024 * 1024;     // about 1.1 MB on the rig (490 programs); grows if needed
        // W21-A: the kept list is one snapshot every asker shares: RigState (the sim), the rig apps (every 10 s) and Proc.RunningCached
        // read their names out of the same pass while it is young enough (a pass is about 2 ms, reading names out of it far less)
        static long passAt; static bool passOk;
        public static long Passes;                           // kernel passes made (the tests count them)

        // true when a program with one of these names (as Process.ProcessName has it, no ".exe") is running; "" names are skipped
        public static bool AnyRunning(string[] names) { return AnyRunning(names, 0); }
        // maxAgeMs: a pass younger than this answers (0 = a new pass now)
        public static bool AnyRunning(string[] names, int maxAgeMs)
        {
            foreach (bool b in Each(names, maxAgeMs)) if (b) return true;
            return false;
        }

        // one answer per name, all from ONE pass over the kernel's list
        public static bool[] Each(string[] names, int maxAgeMs)
        {
            bool[] up = new bool[names.Length];
            List<string> want = new List<string>(); List<int> of = new List<int>();
            for (int i = 0; i < names.Length; i++) if (!string.IsNullOrEmpty(names[i])) { want.Add(names[i] + ".exe"); of.Add(i); want.Add(names[i]); of.Add(i); }
            if (want.Count == 0) return up;
            lock (bufGate)
            {
                long age = (Stopwatch.GetTimestamp() - passAt) * 1000 / Stopwatch.Frequency;
                if (!passOk || maxAgeMs <= 0 || age >= maxAgeMs)
                {
                    passOk = false;
                    int st = 0;
                    for (int tries = 0; tries < 4; tries++)
                    {
                        if (buf == IntPtr.Zero) buf = Marshal.AllocHGlobal(bufSize);
                        int need; st = NtQuerySystemInformation(5, buf, bufSize, out need);       // SystemProcessInformation
                        if (st != unchecked((int)0xC0000004)) break;                              // STATUS_INFO_LENGTH_MISMATCH: grow and ask again
                        Marshal.FreeHGlobal(buf); buf = IntPtr.Zero; bufSize = Math.Max(need, bufSize) + 256 * 1024;
                    }
                    Passes++;
                    if (st != 0) { for (int i = 0; i < names.Length; i++) up[i] = Slow(new[] { names[i] }); return up; }
                    passOk = true; passAt = Stopwatch.GetTimestamp();
                }
                // each entry: NextEntryOffset at 0, the image name (UNICODE_STRING) at 0x38: its length in bytes, then its text pointer
                // (the text sits inside the same buffer, so a kept pass can be read again)
                int textAt = IntPtr.Size == 8 ? 0x40 : 0x3C;
                long off = 0; int left = want.Count / 2;
                for (int guard = 0; guard < 100000 && left > 0; guard++)
                {
                    IntPtr e = new IntPtr(buf.ToInt64() + off);
                    int threads = Marshal.ReadInt32(e, 4);
                    int bytes = Marshal.ReadInt16(e, 0x38) & 0xFFFF;
                    IntPtr text = Marshal.ReadIntPtr(e, textAt);
                    if (threads > 0 && text != IntPtr.Zero)
                        for (int k = 0; k < want.Count; k++)
                            if (!up[of[k]] && bytes == want[k].Length * 2 && Same(text, want[k])) { up[of[k]] = true; left--; break; }
                    int next = Marshal.ReadInt32(e, 0);
                    if (next <= 0) break;
                    off += next;
                }
                return up;
            }
        }

        static bool Same(IntPtr text, string w)
        {
            for (int i = 0; i < w.Length; i++)
                if (char.ToUpperInvariant((char)Marshal.ReadInt16(text, i * 2)) != char.ToUpperInvariant(w[i])) return false;
            return true;
        }

        // only if Windows refuses the list: the old, dearer way
        static bool Slow(string[] names)
        {
            foreach (string n in names)
            {
                if (string.IsNullOrEmpty(n)) continue;
                Process[] ps = null;
                try { ps = Process.GetProcessesByName(n); if (ps.Length > 0) return true; }
                catch { }
                finally { if (ps != null) foreach (Process p in ps) p.Dispose(); }
            }
            return false;
        }
    }
    // ---- SimWatch end ----
}
