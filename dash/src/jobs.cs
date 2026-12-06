// Jobs (W0-3): one background queue for the heavy work that must never run while Peter drives (plan rule 2).
// The 12 Nov freeze happened while Paddock cut a 90 MB clip at normal disk priority; housekeeping could delete GB files every
// 5 s; the last session's 1.1 GB encode could run during the next one. None of it waited for the session to end.
//   Run(name, work, whenFree)  whenFree jobs wait until no session has been on for GraceMs (20 s), then run ONE AT A TIME, in
//                              the order they were queued, on one thread in Windows' background mode (THREAD_MODE_BACKGROUND_BEGIN:
//                              low CPU, very low disk and memory priority for this thread). Other jobs run on the same thread at
//                              once. A job with the same name already waiting is not queued twice.
//   ShouldYield                true inside a whenFree job once a session starts: the job finishes the step it is on and queues
//                              the rest again with Again() (which jobs do: see docs in the report / the W0-3 card).
//   LowerChild(p)              a program a job starts (ffmpeg) gets very low disk priority too: background mode is per thread
//                              and does not pass to child processes.
//   Status()                   JSON for RIG and the tests.
// One log line per job: "jobs: <name> ran (waited 12.3 s, took 0.8 s)". Routine upkeep that neither waited nor took a second
// stays out of the log (it runs every 30 s).
// Depends on nothing in irdash but Log: tests\jobs-test.ps1 compiles it with log.cs and a pretend session.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace IRDash
{
    static class Jobs
    {
        sealed class Job { public string Name; public Action Work; public bool WhenFree, Routine, Save; public DateTime Queued; }
        sealed class Ran { public string Name; public double Waited, Took; public bool WhenFree, Yielded; public string Error = ""; public DateTime At; }

        // is a session on? Program sets it to RigState.SessionOn; tests set a stub. null = never.
        public static Func<bool> SessionOn;
        public static Func<DateTime> Clock;                 // tests
        public static int GraceMs = 20000;                  // after a session ends: a practice -> race visit reconnects in seconds
        public static long RunTicks;                        // Stopwatch ticks the jobs took (W16-B); kept here so jobs.cs still compiles on its own
        public static int StartWindowS = 60;                // W16-D: jobs that ran in the first minute after start are logged as one line
        static DateTime startedAt; static int startN; static double startTook; static bool startFlushed;

        static readonly object gate = new object();
        static readonly List<Job> queue = new List<Job>();
        static readonly List<Ran> recent = new List<Ran>();
        static Thread worker;
        static Job running; static DateTime runningSince;
        static bool wasOn; static DateTime freeSince = DateTime.MinValue;      // MinValue = no session seen yet: free at once
        static bool yielded;
        static long ranCount, yieldCount;
        [ThreadStatic] static bool onWorker;

        // W55: why the heavy work holds with no session on (the sim loading, a START or OFFICIAL press; never his race hour); Program sets it to
        // RigState.HoldWhy, tests set a stub. null = nothing holds. Findings-pass-44: a 21 s recorder join ran while the sim joined.
        public static Func<string> HoldWhy;
        static string held;                                  // the hold the log last said, null = not held

        static DateTime Now { get { return Clock != null ? Clock() : DateTime.UtcNow; } }
        static bool On() { try { return SessionOn != null && SessionOn(); } catch { return false; } }
        static string Hold() { try { return HoldWhy != null ? HoldWhy() : null; } catch { return null; } }

        // one look at the session: remembers when it ended (the grace period counts from there)
        static bool FreeNow(DateTime now, bool askHold = true)
        {
            bool on = On();
            string h = on ? null : askHold ? Hold() : held, say = null; bool free;   // W56: the holds are looked at only when a when-free job waits
            lock (gate)
            {
                if (on) { wasOn = true; return false; }
                if (wasOn) { wasOn = false; freeSince = now; }
                free = freeSince == DateTime.MinValue || (now - freeSince).TotalMilliseconds >= GraceMs;
                if (h != null) { if (held == null) say = "jobs: held, " + h; held = h; free = false; }
                else if (held != null) { say = "jobs: free again (was held: " + held + ")"; held = null; }
            }
            if (say != null) Log.W(say);       // once when the hold starts, once when it ends
            return free;
        }
        public static bool Free { get { return FreeNow(Now); } }

        // irdash start: the worker watches the session from now on, so the grace period after a session is never skipped
        public static void Start() { lock (gate) EnsureWorker(); }
        static void EnsureWorker()
        {
            if (worker != null) return;
            worker = new Thread(Loop);
            worker.IsBackground = true; worker.Name = "Jobs"; worker.Priority = ThreadPriority.BelowNormal;
            worker.Start();
        }

        public static bool Run(string name, Action work, bool whenFree) { return Add(name, work, whenFree, false, false); }
        // upkeep that runs every few seconds: logged only when it waited for a session or took a second
        public static bool Routine(string name, Action work) { return Add(name, work, true, true, false); }
        // a small save that waits for the session to end, but is written at once when irdash closes (Drain): field laps, the PB
        // reference, the Vault's index (review #7: they lived only in memory until the grace period and the queue had run)
        public static bool Save(string name, Action work) { return Add(name, work, true, false, true); }

        // irdash is closing (tray Exit, Windows shutting down, the SHUT DOWN key): the queued saves run now, on this thread, without the
        // grace period. Clip cuts and the session file are not run here: their segments stay on disk and the recorder makes a recovered
        // session of them at the next start (Recorder.FinishLeftovers); a lap clip still waiting is lost.
        public static int Drain(int ms)
        {
            Stopwatch sw = Stopwatch.StartNew(); int n = 0;
            while (sw.ElapsedMilliseconds < ms)
            {
                Job j = null;
                lock (gate) { foreach (Job q in queue) if (q.Save) { j = q; break; } if (j != null) queue.Remove(j); }
                if (j == null) break;
                try { j.Work(); n++; Log.W("jobs: " + j.Name + " ran at exit (waited " + S((Now - j.Queued).TotalSeconds) + " s)"); }
                catch (Exception ex) { Log.W("jobs: " + j.Name + " failed at exit: " + ex.Message); }
            }
            return n;
        }

        static bool Add(string name, Action work, bool whenFree, bool routine, bool save)
        {
            if (work == null) return false;
            lock (gate)
            {
                foreach (Job q in queue) if (q.Name == name) return false;      // already waiting: once is enough
                Job j = new Job(); j.Name = name ?? "job"; j.Work = work; j.WhenFree = whenFree; j.Routine = routine; j.Save = save; j.Queued = Now;
                queue.Add(j);
                EnsureWorker();
                Monitor.PulseAll(gate);
            }
            return true;
        }

        // inside a whenFree job: a session has started (W55: or a hold began: the sim loading, a START press), stop after this step
        public static bool ShouldYield { get { return onWorker && running != null && running.WhenFree && (On() || Hold() != null); } }
        public static bool OnWorker { get { return onWorker; } }

        // the rest of a job that stopped for a session: queued again, waiting for the next free moment
        public static void Again(string name, Action rest)
        {
            lock (gate) { yielded = true; yieldCount++; }
            string h = On() ? null : Hold();
            Log.W("jobs: " + name + " paused - " + (h == null ? "a session started" : h) + "; the rest runs after it");
            Add(name, rest, true, false, false);
        }

        [DllImport("kernel32.dll")] static extern IntPtr GetCurrentThread();
        [DllImport("kernel32.dll")] static extern bool SetThreadPriority(IntPtr thread, int priority);
        const int THREAD_MODE_BACKGROUND_BEGIN = 0x00010000;
        public static bool Background;           // true once Windows accepted background mode for the worker

        static void Loop()
        {
            onWorker = true; startedAt = Now;
            // low CPU, very low disk and memory priority for everything this thread does (deletes, copies, file reads)
            try { Background = SetThreadPriority(GetCurrentThread(), THREAD_MODE_BACKGROUND_BEGIN); } catch { Background = false; }
            if (!Background) Log.W("jobs: Windows did not accept background mode for the job thread - jobs run at below-normal priority only");
            while (true)
            {
                Job j = null;
                try
                {
                    DateTime now = Now;
                    FlushStart(now);
                    bool anyWf = false; lock (gate) { foreach (Job q0 in queue) if (q0.WhenFree) { anyWf = true; break; } }
                    bool free = FreeNow(now, anyWf);
                    lock (gate)
                    {
                        foreach (Job q in queue) if (!q.WhenFree || (free && anyWf)) { j = q; break; }     // the first one that may run, in order
                        if (j == null) { Monitor.Wait(gate, 500); continue; }                  // nothing may run: look again in 0.5 s
                        queue.Remove(j); running = j; runningSince = now; yielded = false;
                    }
                    Stopwatch sw = Stopwatch.StartNew(); string err = "";
                    try { j.Work(); }
                    catch (Exception ex) { err = ex.Message; Log.W("jobs: " + j.Name + " failed: " + ex.Message); }
                    Interlocked.Add(ref RunTicks, sw.ElapsedTicks);      // W16-B: the gallery's test-mode "irdash cost" line takes it once a minute
                    Ran r = new Ran(); r.Name = j.Name; r.WhenFree = j.WhenFree; r.At = Now; r.Error = err;
                    r.Waited = Math.Max(0, (runningSince - j.Queued).TotalSeconds); r.Took = sw.Elapsed.TotalSeconds;
                    lock (gate) { r.Yielded = yielded; running = null; recent.Add(r); if (recent.Count > 40) recent.RemoveAt(0); ranCount++; }
                    if (!j.Routine || r.Waited >= 1 || r.Took >= 1 || r.Yielded || err.Length > 0)
                    {
                        if (err.Length == 0 && !startFlushed && (Now - startedAt).TotalSeconds < StartWindowS) { startN++; startTook += r.Took; }   // W16-D: counted, summed up in one line later
                        else Log.W("jobs: " + j.Name + " ran (waited " + S(r.Waited) + " s, took " + S(r.Took) + " s" + (r.Yielded ? ", paused for a session" : "") + ")");
                    }
                }
                catch (Exception ex) { lock (gate) running = null; Log.W("jobs: " + ex.Message); Thread.Sleep(1000); }
            }
        }

        // W16-D: once the first minute is over, the start-up jobs are one line ("jobs after start: 14 ran in 3.2 s"); a failed job keeps its own line
        static void FlushStart(DateTime now)
        {
            if (startFlushed || (now - startedAt).TotalSeconds < StartWindowS) return;
            startFlushed = true;
            if (startN > 0) Log.W("jobs after start: " + startN + " ran in " + S(startTook) + " s");
        }

        static string S(double v) { return v.ToString("0.0", CultureInfo.InvariantCulture); }

        // ---- child programs (ffmpeg, ffprobe) a job starts: very low disk priority, below-normal CPU ----
        [DllImport("ntdll.dll")] static extern int NtSetInformationProcess(IntPtr process, int cls, ref int info, int len);
        const int ProcessIoPriority = 33;        // 0 = very low, 1 = low, 2 = normal (lowering needs no privilege)
        public static bool LowerChild(Process p)
        {
            if (p == null) return false;
            bool ok = false;
            try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
            try { int io = 0; ok = NtSetInformationProcess(p.Handle, ProcessIoPriority, ref io, 4) == 0; } catch { ok = false; }
            return ok;
        }

        // ---- GET /api/test/jobs (test mode), RIG later ----
        public static string Status()
        {
            DateTime now = Now; bool free = FreeNow(now), on = On();
            StringBuilder sb = new StringBuilder("{");
            lock (gate)
            {
                sb.Append("\"free\":").Append(free ? "true" : "false").Append(",\"sessionOn\":").Append(on ? "true" : "false").Append(",\"held\":").Append(held == null ? "null" : Q(held))
                  .Append(",\"graceS\":").Append(S(GraceMs / 1000.0)).Append(",\"background\":").Append(Background ? "true" : "false")
                  .Append(",\"ran\":").Append(ranCount).Append(",\"yields\":").Append(yieldCount);
                sb.Append(",\"running\":");
                if (running == null) sb.Append("null");
                else sb.Append("{\"name\":").Append(Q(running.Name)).Append(",\"forS\":").Append(S((now - runningSince).TotalSeconds)).Append('}');
                sb.Append(",\"queued\":[");
                for (int i = 0; i < queue.Count; i++)
                {
                    if (i > 0) sb.Append(',');
                    sb.Append("{\"name\":").Append(Q(queue[i].Name)).Append(",\"whenFree\":").Append(queue[i].WhenFree ? "true" : "false")
                      .Append(",\"waitingS\":").Append(S((now - queue[i].Queued).TotalSeconds)).Append('}');
                }
                sb.Append("],\"recent\":[");
                for (int i = 0; i < recent.Count; i++)
                {
                    Ran r = recent[i]; if (i > 0) sb.Append(',');
                    sb.Append("{\"name\":").Append(Q(r.Name)).Append(",\"whenFree\":").Append(r.WhenFree ? "true" : "false")
                      .Append(",\"waitedS\":").Append(S(r.Waited)).Append(",\"tookS\":").Append(r.Took.ToString("0.000", CultureInfo.InvariantCulture))
                      .Append(",\"yielded\":").Append(r.Yielded ? "true" : "false").Append(",\"error\":").Append(Q(r.Error))
                      .Append(",\"at\":").Append(Q(r.At.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture))).Append('}');
                }
                sb.Append("]");
            }
            return sb.Append('}').ToString();
        }

        static string Q(string s)
        {
            StringBuilder b = new StringBuilder("\"");
            foreach (char c in s ?? "")
            {
                if (c == '"' || c == '\\') b.Append('\\').Append(c);
                else if (c < ' ') b.Append("\\u").Append(((int)c).ToString("x4"));
                else b.Append(c);
            }
            return b.Append('"').ToString();
        }
    }
}
