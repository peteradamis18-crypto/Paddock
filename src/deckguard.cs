// The repeat guard for every deck press (W0-1). Pure rules, no files, no clock: compiled into irdeck (keys\*.exe) and irdash
// (/api/do), and on its own by tests\deckguard-test.ps1. C# 5.
// Why: the Stream Deck delivers one press two or three times, 29 ms to 1.06 s apart. The old guard dropped a repeat only
// within 0.12 s, so a key that finished fast ran twice (26 double runs 20 Oct - 12 Nov), and `key` / `media` had no guard
// at all, so a doubled GHOST or RELATIVE press opened and closed the box. Now: 0.7 s for every key, 1.5 s for on/off keys,
// and only the keys Peter taps quickly on purpose (volume, spotter level, seat) keep the short bounce floor.
using System;
using System.Collections.Generic;

namespace IRDeck
{
    public static class DeckGuard
    {
        public const int RepeatMs = 700;    // a second start of the same key inside this is the same press
        public const int ToggleMs = 1500;   // on/off keys: a repeat 1 s later flipped MUTE SPOTTER back (2026-10-24)
        public const int BounceMs = 120;    // keys tapped quickly on purpose: only a bounce (< 0.1 s) is dropped

        // Keys Peter presses several times in a row on purpose, by key name (keys.map). Nothing else is exempt.
        static readonly string[] FastKeys = { "vol-up", "vol-down", "spot-up", "spot-down", "seat-up", "seat-down" };

        public static bool IsFastKey(string keyName)
        {
            if (string.IsNullOrEmpty(keyName)) return false;
            return Array.IndexOf(FastKeys, keyName.Trim().ToLowerInvariant()) >= 0;
        }

        // on/off keys: SPOTTER (spotter-tap) and the old MUTE SPOTTER, the pit toggles, AC on/off
        public static bool IsToggle(string[] a)
        {
            if (a == null || a.Length == 0 || a[0] == null) return false;
            string v = a[0].ToLowerInvariant();
            string w = a.Length > 1 && a[1] != null ? a[1].ToLowerInvariant() : "";
            return (v == "appvol" && w == "mute") || v == "spotter-tap" || v == "pittoggle" || (v == "talk" && w != "status") || (v == "ac" && w == "toggle");
        }

        public static int GapMs(string keyName, string[] a)
        {
            if (IsFastKey(keyName)) return BounceMs;
            return IsToggle(a) ? ToggleMs : RepeatMs;
        }

        // Fast keys do not wait for the previous run (a volume step is quick, and a second tap while it runs is meant).
        public static bool UsesMutex(string keyName) { return !IsFastKey(keyName); }

        // W24-B: a repeat inside RepeatMs is the same press (silent, as before). A press that finds the key still running long after its start
        // (Peter pressed again because nothing seemed to happen) is told STILL WORKING in amber; it still does not run.
        public const int StillWorkingMs = 1200;
        public static bool SaysStillWorking(long lastTicks, long nowTicks)
        {
            return lastTicks > 0 && nowTicks >= lastTicks && nowTicks - lastTicks > TimeSpan.FromMilliseconds(StillWorkingMs).Ticks;
        }

        // Does this start of a key run? lastTicks = the key's last start (0 = never), mutexFree = no copy of this key is still running.
        public static bool KeyRuns(string keyName, string[] a, long lastTicks, long nowTicks, bool mutexFree)
        {
            if (UsesMutex(keyName) && !mutexFree) return false;
            if (lastTicks <= 0 || nowTicks < lastTicks) return true;   // never ran, or the clock went back: run
            return nowTicks - lastTicks >= TimeSpan.FromMilliseconds(GapMs(keyName, a)).Ticks;
        }

        // ---------- irdash /api/do: one guard by command + argument ----------
        // Commands that are steps or screen housekeeping, sent several times in a row on purpose (a level, a page, the replay
        // timeline, the search draft). Everything else - every command that ends in an irdeck run - gets the 0.7 s rule.
        static readonly string[] DoFree = {
            "mdopen", "mdclose", "mdclear", "mddraft", "mdspeedtest", "on", "off",
            "deltaup", "deltadown", "sndvol", "actemp", "acfan", "volup", "voldown", "seatup", "seatdown",
            "pagenext", "pageprev", "picknext", "pickprev", "pickpagenext", "pickpageprev"
        };

        public static bool DoExempt(string c, string a)
        {
            if (string.IsNullOrEmpty(c)) return true;
            string v = c.ToLowerInvariant();
            if (v.StartsWith("rp", StringComparison.Ordinal) || v.StartsWith("wb-", StringComparison.Ordinal)) return true;   // REPLAY and ANALYSIS steps: SDK messages / page state, never irdeck
            if (v == "key") return IsFastKey(a);   // the phone's deck keys: the same names as the key exes
            return Array.IndexOf(DoFree, v) >= 0;
        }

        public static string DoKey(string c, string a) { return (c ?? "").ToLowerInvariant() + "\t" + (a ?? ""); }

        // ---------- SHUT DOWN / SLEEP through irdash (review of W0-1, finding 1) ----------
        // The 5 s confirm must not live only in the add-on: one GET to /api/do?c=shutdown from any page in a browser on this PC
        // (an <img> needs no CORS) would turn the PC off. So the add-on's CONFIRM screen arms irdash when it opens
        // (c=confirmarm&a=shutdown|sleep), and irdash takes shutdown / sleep only with the X-Paddock: 1 header, from this PC, with
        // the kids lock off, and within ArmMs of an arm for the same thing. The arm is used up by the first YES.
        // J1 / decision 10 (2026-12-03): the CONFIRM screen has no time limit any more (D3), so the arm lasts a minute: Peter may take his
        // time reading it. It still needs the screen's own arm (the add-on's secret header, this PC) and is used up by the first YES.
        public const int ArmMs = 60000;

        // ---------- only the live install acts on the PC (2026-12-03, after a builder's test copy turned the PC off) ----------
        // Power off / sleep / lock / restart, and killing or starting Stream Deck, CrewChief, SimHub, irdash or the overlays, happen only
        // when the exe runs from the live checkout (its own folder or keys\ under it) and PADDOCK_TEST is not set. A copy in a worktree,
        // %TEMP% or a test folder logs "not from here" and exits 2 with no side effect. exeDir = the folder of the running exe.
        public const string LiveRoot = @"C:\Users\peter\iRacingDeck";
        public static bool LiveExe(string exeDir, string testEnv)
        {
            if (!string.IsNullOrEmpty(testEnv)) return false;
            string d = (exeDir ?? "").Replace('/', '\\').TrimEnd('\\');
            if (d.Length == 0) return false;
            return string.Equals(d, LiveRoot, StringComparison.OrdinalIgnoreCase) || string.Equals(d, LiveRoot + @"\keys", StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsPowerCommand(string c) { return c == "shutdown" || c == "sleep" || c == "lock"; }   // D1: LOCK asks on the CONFIRM screen too

        // what irdash runs after YES. J1: --key <command> so irdeck's words reach the top screen (a power step that is cancelled because
        // iRacing would not quit used to end with the deck saying SHUTTING DOWN and nothing said at all).
        public static string PowerArgs(string c)
        {
            string verb = c == "lock" ? "lock" : c == "shutdown" ? "off" : "sleep";
            return "--key " + (c == "lock" ? "lock" : c == "shutdown" ? "shutdown" : "sleep") + " power " + verb + " --confirmed";
        }

        // Kids mode (W3-4 review): the deck keys a child could press that START a drive through the iRacing UI. irdash refuses them while
        // the kids lock is on (the key exes already obey DeckRules.KidsAllows; these come through /api/do from the add-on's screens).
        public static bool KidsBlocks(string c, string a)
        {
            string v = (c ?? "").ToLowerInvariant(), w = (a ?? "").Trim().ToLowerInvariant();
            return (v == "ailevel" && w == "start") || (v == "airace" && w == "again") || v == "mdstart";
        }

        public sealed class PowerGate
        {
            string what; long at;
            readonly object gate = new object();
            public bool Arm(string w, long nowTicks)
            {
                if (!IsPowerCommand(w)) return false;
                lock (gate) { what = w; at = nowTicks; }
                return true;
            }
            // "ok" (and the arm is gone), or why not: "no-header", "not-local", "kids", "not-armed"
            public string Check(string c, bool headerOk, bool local, bool kidsLocked, long nowTicks)
            {
                if (!local) return "not-local";
                if (!headerOk) return "no-header";
                if (kidsLocked) return "kids";
                lock (gate)
                {
                    bool fresh = what == c && nowTicks >= at && nowTicks - at <= TimeSpan.FromMilliseconds(ArmMs).Ticks;
                    if (!fresh) return "not-armed";
                    what = null; at = 0;
                    return "ok";
                }
            }
        }

        // One per irdash: remembers when each command + argument last ran. Thread-safe (irdash answers on many threads).
        public sealed class DoMemory
        {
            readonly Dictionary<string, long> last = new Dictionary<string, long>();
            readonly object gate = new object();
            public bool Allow(string c, string a, long nowTicks)
            {
                if (DoExempt(c, a)) return true;
                string k = DoKey(c, a);
                lock (gate)
                {
                    long t;
                    if (last.TryGetValue(k, out t) && nowTicks >= t && nowTicks - t < TimeSpan.FromMilliseconds(RepeatMs).Ticks) return false;
                    last[k] = nowTicks;
                    if (last.Count > 500) last.Clear();   // a long day of presses: forgetting old ones is harmless
                    return true;
                }
            }
        }
    }
}
