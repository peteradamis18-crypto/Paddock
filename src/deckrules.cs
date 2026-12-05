// Pure rules behind the one-press deck keys. No sim, no screen, no files: tests\deck-behaviour-test.ps1 compiles this
// file on its own and runs every rule, so what the keys decide is proven offline (C# 5).
using System;
using System.Globalization;

namespace IRDeck
{
    public static class DeckRules
    {
        public const int RaceHopsMax = 3;        // RACE NOW: at most this many session skips
        public const int StopWaitMs = 15000;     // GET OUT / RESTART: how long a moving car is waited for
        public const int ChatRepeatMs = 3000;    // the same chat line inside this window is the deck's doubled press
        // an AI Qualify that has not moved on after this gets one more Next. S2: 15 s, not 10 s - iRacing's own switch to the race takes
        // 10 s, so a second Next at 10 s landed in the race and ended the weekend (2026-12-03 20:37:04)
        public const int SecondNextMs = 15000;

        // GET IN: what to do, from what can be seen. The key works the state out; it never asks.
        //   already       on track: nothing to press
        //   go            a session exists (session screen, replay behind it, garage): press the sim's green Drive button
        //   wait-load     the sim was started a moment ago and is still loading: wait for the session, then Drive
        //   open-then-start  the iRacing app is not open: open it (RIG ON), then start the last drive
        //   start         no session: start the last drive (Test Drive with the car and track of MY DRIVE)
        //   loading       W47-A: the sim process runs, the SDK is not connected, and no start of ours is recent: iRacing is loading (an official
        //                 race can take minutes); nothing is started or clicked over it
        public static string GetInPlan(bool ui, bool simProcess, bool session, bool onTrack, bool startedRecently)
        {
            if (session) return onTrack ? "already" : "go";
            if (simProcess) return startedRecently ? "wait-load" : "loading";
            return ui ? "start" : "open-then-start";
        }

        // W47-A (findings-pass-38): what an OFFICIAL session must not be touched by. All pure, so tests\deck-behaviour-test.ps1 runs them.
        // The session info (YAML iRacing publishes) has "Official: 1" under WeekendInfo; a Test Drive and an AI race have 0.
        public static bool IsOfficialInfo(string yaml)
        {
            return yaml != null && System.Text.RegularExpressions.Regex.IsMatch(yaml, @"^\s*Official:\s*1\b", System.Text.RegularExpressions.RegexOptions.Multiline);
        }
        // GET OUT and RESET CAR stay out of an official race until the green: SessionState 1 = cars gridding, 2 = warmup, 3 = parade laps
        public static bool BeforeGreen(bool official, string sessionType, int sessionState)
        {
            return official && IsRaceType(sessionType) && (sessionState >= 1 && sessionState <= 3);
        }
        // TO RACE's "finish" (quit to the menu) in an official race waits for his own flag: the cool-down (6), or after the checkered (5)
        // his car stopped (under 2 m/s) or on pit road. Anywhere else (Test Drive, AI race) the old rule stands: finish whenever it is over.
        public static bool FinishAllowed(bool official, int sessionState, double speedMs, bool onPitRoad)
        {
            if (!official) return true;
            if (sessionState == 6) return true;
            return sessionState == 5 && (speedMs < 2.0 || onPitRoad);
        }

        // 0 = stopped or out of the car (go on), 1 = still moving (keep waiting), 2 = time is up.
        public static int StopWait(bool inCar, double speed, int elapsedMs, int limitMs)
        {
            if (!inCar || speed <= 1.0) return 0;
            return elapsedMs >= limitMs ? 2 : 1;
        }

        // Kids mode: the only deck keys that still work while the keyboard and mouse are locked. `a` is the key's command words
        // (from keys.map): GET IN, RESET CAR, RESTART (one press), the game volume pair, and the kids key itself.
        public static bool KidsAllows(string[] a)
        {
            if (a == null || a.Length == 0 || a[0] == null) return false;
            string v = a[0].ToLowerInvariant();
            if (v == "kids" || v == "smart" || v == "tow" || v == "restartrace") return true;
            if (v == "appvol") return a.Length >= 3 && (a[1].ToLowerInvariant() == "game" || a[1].ToLowerInvariant() == "spotter") && (a[2] == "-5" || a[2] == "+5" || a[2] == "-10" || a[2] == "+10");
            return false;
        }

        // The low-level hooks let input that irdeck itself injected through (SendInput / keybd_event / mouse_event set these flags),
        // so GET IN, RESTART and chat still reach the sim while a child's own keyboard and mouse are blocked.
        public const uint KbdInjected = 0x10;    // LLKHF_INJECTED
        public const uint MouseInjected = 0x01;  // LLMHF_INJECTED
        public static bool HookPasses(uint flags, bool mouse, bool blockInjectedForTest)
        {
            if (blockInjectedForTest) return false;
            return (flags & (mouse ? MouseInjected : KbdInjected)) != 0;
        }

        // Chat: the deck sends one press 2-3 times (THANKS went out twice, 0.96 s apart). The stamp is "ticks<TAB>text".
        public static string ChatNorm(string text) { return (text ?? "").Trim().ToLowerInvariant(); }
        public static string ChatStamp(string text, long nowTicks) { return nowTicks.ToString(CultureInfo.InvariantCulture) + "\t" + ChatNorm(text); }
        public static bool ChatIsRepeat(string stamp, string text, long nowTicks, int windowMs)
        {
            if (string.IsNullOrEmpty(stamp)) return false;
            int tab = stamp.IndexOf('\t');
            if (tab <= 0) return false;
            long then;
            if (!long.TryParse(stamp.Substring(0, tab), NumberStyles.Integer, CultureInfo.InvariantCulture, out then)) return false;
            long age = nowTicks - then;
            if (age < 0 || age >= TimeSpan.FromMilliseconds(windowMs).Ticks) return false;
            return stamp.Substring(tab + 1).TrimEnd('\r', '\n') == ChatNorm(text);
        }

        // NEXT SESSION in an AI Qualify: iRacing sometimes ignores the first Next. One more click when nothing moved after 10 s.
        public static bool IsQualify(string sessionType)
        {
            return (sessionType ?? "").IndexOf("qualif", StringComparison.OrdinalIgnoreCase) >= 0;
        }
        public const int NextNeverLandedMs = 6000;   // no "Skip to Next Session?" question after this long: the click did not reach the sim
        // dialogsSeen = how many of the sim's own questions were answered after the click. None at all means the click never landed (live 2026-10-23:
        // one Next in a Practice did nothing for 48 s, no question ever came up), and a second click is safe: nothing is pending that it could double.
        public static bool SecondNextDue(bool qualify, int clicks, int msSinceClick, bool advanced, int dialogsSeen)
        {
            if (advanced || clicks < 1 || clicks >= 3) return false;
            if (dialogsSeen == 0) return msSinceClick >= NextNeverLandedMs;
            return qualify && clicks == 1 && msSinceClick >= SecondNextMs;
        }

        // S2: right before SKIP's second Next, SessionNum read again from telemetry: still the session the first Next was meant to leave
        // (and the sim still there) = click; anything else = the session already changed, no click
        public static bool SecondNextStillDue(int numAtFirst, int numNow, bool live)
        {
            return live && numNow == numAtFirst;
        }

        // O1: RESTART / SKIP click the sim's session bar only once it is ready. irdeck.log 2026-11-30 .. 12-03: 47 of 47 Prev clicks found
        // no coloured button (out of the car the bar's middle button is grey: "Towing..."), so waiting for the colour alone would always
        // run to the ceiling. Ready = the coloured button, or the bar on screen with the Prev / Next glyph lit and unchanged for 1 s.
        // The ceiling: clean clicks landed 3.6 s after the press; the retried ones landed by 13 s after the car stopped (12-02 22:50:29 ->
        // 22:50:42), so 10 s of waiting after the bar shows (the Esc and the slide-in come first) covers them with margin; then it clicks
        // anyway and the up-to-3-clicks retry (J1) stays.
        public const int BarReadyMaxMs = 10000;
        public const int BarStableMs = 1000;
        public const int ConfirmWaitMs = 6000;      // was 4 s: a click that did land gets 6 s for the sim's question before Prev is clicked again
        // "click" (ready), "wait" (look again in 250 ms), "late" (the ceiling: click anyway)
        public static string BarReady(bool coloured, bool barVisible, bool glyphLit, int stableMs, int waitedMs)
        {
            if (coloured) return "click";
            if (barVisible && glyphLit && stableMs >= BarStableMs) return "click";
            return waitedMs >= BarReadyMaxMs ? "late" : "wait";
        }

        // O1: after the session started over (RESTART) or loaded (GO from the menu), the sim's Drive button is looked for at once instead of
        // after a fixed 2.5 s / 3 s sleep: it is pressed as soon as it has been seen on two looks in a row (a button still being drawn is not
        // pressed), never before 1 s, and at the old wait at the latest (CmdGo then looks for it as before).
        public const int DriveMinMs = 1000;
        public static bool DriveReady(int sinceMs, int greenInRow, int maxMs)
        {
            if (sinceMs >= maxMs) return true;
            return sinceMs >= DriveMinMs && greenInRow >= 2;
        }

        // RACE NOW: keep skipping until the session is the race.
        public static bool IsRaceType(string sessionType)
        {
            return string.Equals((sessionType ?? "").Trim(), "Race", StringComparison.OrdinalIgnoreCase);
        }

        // TO THE RACE (W3-4: NEXT SESSION and RACE NOW on one key). sessions = the loaded event's sessions as "num:type" (actions.cs Snap),
        // curNum = the session running now. Is the race this session or one still to come?
        public static bool RaceAhead(string[] sessions, int curNum)
        {
            if (sessions == null) return false;
            foreach (string s in sessions)
            {
                if (string.IsNullOrEmpty(s)) continue;
                int c = s.IndexOf(':'); if (c <= 0) continue;
                int n; if (!int.TryParse(s.Substring(0, c), NumberStyles.Integer, CultureInfo.InvariantCulture, out n)) continue;
                if (n >= curNum && IsRaceType(s.Substring(c + 1))) return true;
            }
            return false;
        }
        // racenow = skip ahead to the race and get in the car (only an AI weekend can be skipped); skip = NEXT SESSION as before
        // (an official session refuses, in plain words).
        // airace = a Test Drive (J1, critique-journeys #2): it has no race, so the key MAKES one: the AI race with the same car and track
        //          (quit the drive, then the AI RACE start path). Before this it refused ("Test Drive has no race") and racing took six presses.
        // finish = the race is over (checkered or cool-down, J1 #13): quit to the menu and open REVIEW, one press instead of four.
        // SessionState (irsdk): 5 = checkered, 6 = cool down.
        public static string ToTheRacePlan(bool ai, bool raceAhead, bool testDrive) { return ToTheRacePlan(ai, raceAhead, testDrive, false); }
        public static string ToTheRacePlan(bool ai, bool raceAhead, bool testDrive, bool raceOver)
        {
            if (testDrive && !ai) return "airace";
            if (raceOver) return "finish";
            return ai && raceAhead ? "racenow" : "skip";
        }
        public static bool RaceOver(string sessionType, int sessionState) { return IsRaceType(sessionType) && (sessionState == 5 || sessionState == 6); }

        // W8-D (findings-pass-6 idea D): AI RACE's START, once he is in the practice car, goes on to the race car (the RACE key's body).
        // sessions = the event's sessions as "num:type", curNum = the session now, practiceFirst = MY DRIVE's PRACTICE FIRST switch.
        //   practice  PRACTICE FIRST is on: START stops in practice as before (RACE or SKIP continue)
        //   race      this session is the race already: nothing to skip (0 hops)
        //   skip      hops = the sessions to leave before the race (1:practice,2:qualify,3:race from 1 = 2)
        //   far       the race is more than RaceHopsMax skips away: START stops in practice (the RACE key would stop there too)
        //   none      no race in this event: nothing to skip to
        public static string ChainPlan(string[] sessions, int curNum, bool practiceFirst, out int hops)
        {
            hops = 0;
            if (practiceFirst) return "practice";
            int raceNum = -1; string curType = "";
            if (sessions != null)
                foreach (string s in sessions)
                {
                    if (string.IsNullOrEmpty(s)) continue;
                    int c = s.IndexOf(':'); if (c <= 0) continue;
                    int n; if (!int.TryParse(s.Substring(0, c), NumberStyles.Integer, CultureInfo.InvariantCulture, out n)) continue;
                    if (n == curNum) curType = s.Substring(c + 1);
                    if (n >= curNum && IsRaceType(s.Substring(c + 1)) && (raceNum < 0 || n < raceNum)) raceNum = n;
                }
            if (IsRaceType(curType)) return "race";
            if (raceNum < 0) return "none";
            foreach (string s in sessions)
            {
                int c = s == null ? -1 : s.IndexOf(':'); if (c <= 0) continue;
                int n; if (!int.TryParse(s.Substring(0, c), NumberStyles.Integer, CultureInfo.InvariantCulture, out n)) continue;
                if (n >= curNum && n < raceNum) hops++;
            }
            if (hops < 1) hops = 1;
            return hops > RaceHopsMax ? "far" : "skip";
        }
        // W9-A (findings-pass-7 item 4): START's words when the chain finds no race to go to (plan none or far): he stays in this car, the
        // top screen and HOME say why in numbers and labels. far: hops = the sessions before the race (more than RaceHopsMax).
        public static string ChainEndWords(string plan, int hops)
        {
            if (plan == "none") return "NO RACE IN THIS EVENT";
            if (plan == "far") return "RACE " + hops + " SESSIONS AWAY";
            return "";
        }
        // the key line per skip: SKIPPING 1/2, then 2/2 (the names rule keeps TO THE RACE for the key that became RACE) (a race further than planned shows the hop it is on)
        public static string ChainHopWords(int hop, int hops) { return "SKIPPING " + hop + "/" + Math.Max(hop, hops); }
    }
}
