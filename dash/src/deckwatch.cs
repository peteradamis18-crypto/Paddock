using System;

namespace IRDash
{
    // When the Stream Deck app must be restarted (the rules only; Watch in irdash.cs acts on them). 2026-10-24 18:32: the PC woke
    // from sleep, Windows reset the deck's USB connection, and the Stream Deck app kept the dead one: it said "Device connected"
    // at once, the keys did nothing, it only noticed 36 s later ("Read Keys: DISCONNECTED"), and the old check waited 25 s more.
    // 67 s of a dead deck. Now: a wake restarts the app as soon as the deck is back on USB, and a lost device is restarted at once.
    static class DeckWatch
    {
        public const double WakeGapSec = 15;       // Windows slept this long between two watchdog ticks (wall clock minus awake time)
        public const double LostRestartSec = 2;     // a "Device disconnected" that is still the last word after one more tick
        public const double NeverSawSec = 25;       // the app has run this long and never logged the deck as connected
        public const double CooldownSec = 30;       // never two restarts closer than this (a restart takes ~7 s)

        // wallSec: wall-clock time between two ticks; awakeSec: the same on Windows' "unbiased" clock, which stops while asleep.
        // Only a real sleep counts: irdash freezing for a while (both clocks run) must never restart the deck mid-race.
        public static bool IsWake(double wallSec, double awakeSec) { return wallSec - awakeSec > WakeGapSec; }

        // logTail: the end of the current StreamDeck.log (the app starts a new file each run). Returns "lost", "never" or "".
        public static string Action(string logTail, bool appRunning, double appAgeSec, bool devicePresent, double lostForSec, double sinceRestartSec)
        {
            if (!appRunning || !devicePresent || sinceRestartSec < CooldownSec || logTail == null) return "";
            int conn = logTail.LastIndexOf("Device connected, id:", StringComparison.Ordinal);
            int disc = logTail.LastIndexOf("Device disconnected, id:", StringComparison.Ordinal);
            if (disc > conn && lostForSec >= LostRestartSec) return "lost";
            if (conn < 0 && disc < 0 && appAgeSec >= NeverSawSec) return "never";
            return "";
        }

        // S2 (findings-pass-5 item 1): 2026-12-03 the deck was dead until the watchdog restarted it at 20:04:16 and nothing said when it
        // died or for how long. The watchdog now logs the app's exit once and its return with how long it was dead, and the top screen
        // says DECK RESTARTING meanwhile (the state part "deckDown", optional: a page without it shows nothing).
        public const double DownShowSec = 2;       // one missed tick is not a dead deck (the 2 s tick can race a start)
        public static string GoneLine(DateTime lastUp, DateTime upSince)
        {
            string ran = upSince == DateTime.MinValue || lastUp < upSince ? "" : ", it had run " + Math.Round((lastUp - upSince).TotalMinutes).ToString("0", System.Globalization.CultureInfo.InvariantCulture) + " min";
            return "the Stream Deck app is gone (last seen running " + (lastUp == DateTime.MinValue ? "never" : lastUp.ToString("HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture)) + ran + ")";
        }
        public static string BackLine(double deadSec)
        {
            return "the Stream Deck app is running again \u00B7 the deck was dead " + Math.Round(deadSec).ToString("0", System.Globalization.CultureInfo.InvariantCulture) + " s";
        }
        // W11-A: the ONE age rule for dash\deck-build.lock (build-deck, deck-refresh and the add-on install touch it): fresh for 5 min.
        // The watchdog, the wake restart and the Rig Doctor all ask this; nobody keeps their own copy of the 5.
        public const double LockFreshMin = 5;
        public static bool LockFresh(string lockPath, DateTime now)
        {
            try { return System.IO.File.Exists(lockPath) && (now - System.IO.File.GetLastWriteTime(lockPath)).TotalMinutes < LockFreshMin; }
            catch { return false; }
        }
        public static bool Building()
        {
            return LockFresh(System.IO.Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "deck-build.lock"), DateTime.Now);
        }
        // the Rig Doctor's Stream Deck fix while the lock is fresh: hold = do nothing (no start, no try used); say = write the one log
        // line (once per lock: `logged` stays true until the lock is gone)
        public static bool DoctorHold(bool building, ref bool logged, out bool say)
        {
            say = building && !logged; logged = building; return building;
        }
        // the top screen's DECK RESTARTING: the app gone for 2 s or more, or the watchdog's own restart under way
        public static bool ShowDown(bool appRunning, double goneSec, bool restartRunning)
        {
            return restartRunning || (!appRunning && goneSec >= DownShowSec);
        }

        // W10-B: the quiet window's one line, from what dash\deck-build.lock says ("addon <version>" from addon.cs; deck-refresh and
        // build-deck write a time). null = no window.
        public static string QuietLine(bool lockFresh, string lockText)
        {
            if (!lockFresh) return null;
            return (lockText ?? "").StartsWith("addon", StringComparison.Ordinal) ? "add-on update in progress" : "deck rebuild in progress";
        }

        // is the last thing the app said about the deck "connected" (after a restart: did it come back)
        public static bool Connected(string logTail)
        {
            if (logTail == null) return false;
            int conn = logTail.LastIndexOf("Device connected, id:", StringComparison.Ordinal);
            return conn >= 0 && conn > logTail.LastIndexOf("Device disconnected, id:", StringComparison.Ordinal);
        }
    }

    // S2's exit/return lines, fed every watchdog tick (Watch.DeckExitWatch in irdash.cs). W10-B: 2026-12-04 the add-on update and the
    // deck rebuild after it (tools\deck-refresh.ps1) stopped and started the app on purpose, and the log read like two crashes. While
    // deck-build.lock is fresh (quiet != null) the exits and returns are the update's own: one line for the whole window, nothing else.
    sealed class DeckExit
    {
        public DateTime UpSince = DateTime.MinValue, LastUp = DateTime.MinValue, GoneAt = DateTime.MinValue;
        bool inQuiet;

        // returns the line to log (without "watchdog: "), or null. own = the watchdog's own restart (it says its own line).
        public string Step(bool up, DateTime now, bool own, string quiet, bool exeThere)
        {
            string line = null;
            bool left = false;
            if (quiet != null) { if (!inQuiet) line = quiet; inQuiet = true; }
            else if (inQuiet) { inQuiet = false; left = true; }
            if (up)
            {
                if (GoneAt != DateTime.MinValue && !own && quiet == null && !left) line = DeckWatch.BackLine((now - GoneAt).TotalSeconds);
                if (UpSince == DateTime.MinValue || GoneAt != DateTime.MinValue) UpSince = now;
                GoneAt = DateTime.MinValue; LastUp = now;
            }
            else if (GoneAt == DateTime.MinValue)
            {
                GoneAt = now;
                if (!own && quiet == null && exeThere) line = DeckWatch.GoneLine(LastUp, UpSince);
            }
            else if (left && !own && exeThere) line = DeckWatch.GoneLine(LastUp, UpSince);   // the update ended with the app still gone: say it now
            return line;
        }
    }
}
