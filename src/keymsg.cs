using System;
using System.Net;
using System.Text.RegularExpressions;

namespace IRDeck
{
    // Deck v2: every Stream Deck press says what happened on the top screen for 4 s, a refusal in red for 8 s (irdash /api/keymsg, dash\src\keymsg.cs,
    // shown by dash\www\v2\keymsg.js). Before this, a refused or waiting key only beeped and Peter could not tell why.
    // The words come from the last thing the command logged, put into plain language below; a key that logs nothing new
    // falls back to its result code. Fire and forget: it never throws and never holds a key up.
    static partial class Program
    {
        static string KeyId = "";          // the deck key's exe name ("get-out"), or irdash's --key id ("ai-race"); empty for irdeck-cli and tests = silent
        static bool KeyFromMap;            // true only for a keys\<name>.exe copy that read keys.map (not for irdash's --key runs)
        // The PC-acting guard (DeckGuard.LiveExe): true = this exe is the live install and no test runs it. Else it logs "<what>: not
        // from here" and says so (only to a pretend irdash), and the caller returns 2 before any side effect.
        static bool IsLiveExe()
        {
            string d; try { d = System.IO.Path.GetFullPath(AppDomain.CurrentDomain.BaseDirectory); } catch { return false; }
            return DeckGuard.LiveExe(d, Environment.GetEnvironmentVariable("PADDOCK_TEST"));
        }
        static bool LiveOnly(string what)
        {
            if (IsLiveExe()) return true;
            Log(what + ": not from here (" + AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\') + (string.IsNullOrEmpty(Environment.GetEnvironmentVariable("PADDOCK_TEST")) ? "" : ", PADDOCK_TEST set") + ") - nothing done");
            SayNo("Not from here");
            return false;
        }
        // where irdash answers; IRDECK_DASH points a test at a pretend irdash (tests\journeys-test.ps1)
        static string DashBase()
        {
            string b = Environment.GetEnvironmentVariable("IRDECK_DASH");
            return string.IsNullOrEmpty(b) ? "http://127.0.0.1:8199" : b.TrimEnd('/');
        }
        static bool KeyMsgSent;            // something was already said for this press (a waiting message, or kids mode)
        static string LastLog = "";        // the last result line this press logged
        static IAsyncResult sayPending; static DateTime sayAt;
        static bool RefusalSaid;           // a refusal already said why (Refuse / SayNo): SayResult adds nothing after it

        // D1 (2026-12-02): a key that does not do its job says why at once, in 3-6 plain words, in red (irdash keeps a "no" line on
        // the top screen for 8 s). Before this, RESTART refused at 22:42:55 with "iRacing is not in front" only in irdeck.log and
        // Peter said "restart session doesn't even work".
        // J1: no "press again" any more. The words come only after every bring-forward step and irdash's own try failed (Fore.Bring,
        // BringSimForward), and a car still rolling after the 15 s wait is said as it is (the keys wait for the car; pressing again does not help).
        const string NotInFrontWords = "iRacing behind another window";
        const string MovingWords = "Car still moving after 15 s";
        // S2 (findings-pass-5 item 2): RESTART speaks at once and its line stays up until the next step replaces it (showMs 20 s, the most
        // irdash keeps one): it was silent for 3.6 s, and its "restarted" line came 3 s before he was in (a wasted DRIVE press 4 of 9 times)
        const string RestartSay = "RESTARTING";
        const string RestartStopSay = "CAR STOPPING";
        const string RestartGetInSay = "GETTING IN";
        const int RestartShowMs = 20000;
        static int Refuse(string logLine, string words) { Log(logLine); SayNo(words); return 3; }
        static void SayNo(string words) { Say("no", words); RefusalSaid = true; }
        static string GoFailWords() { return "Could not get in the car"; }
        // true when the SayTable has its own words for this log line
        static bool KeySaysSomething(string line)
        {
            foreach (string[] r in SayTable) if (Regex.IsMatch(line ?? "", r[0], RegexOptions.IgnoreCase)) return true;
            return false;
        }

        static void Say(string kind, string text) { Say(kind, text, 0); }
        // W8-D: while AI RACE's START skips to the race for him, a skip's refusal is said in amber, not red (no beep): he is in the
        // practice car and the RACE key finishes it (findings-pass-6 idea D, failure a)
        static bool NoBeep;
        // showMs (1-20 s): how long the top screen keeps the line unless a newer one replaces it; 0 = irdash's own (4 s, a refusal 8 s)
        static void Say(string kind, string text, int showMs)
        {
            try
            {
                if (NoBeep && kind == "no") kind = "wait";
                if (KeyId.Length == 0 || string.IsNullOrEmpty(text) || Environment.GetEnvironmentVariable("PADDOCK_KEYMSG_OFF") == "1") return;   // tests run key copies without telling the real top screen
                if (!IsLiveExe() && string.IsNullOrEmpty(Environment.GetEnvironmentVariable("IRDECK_DASH"))) return;   // a copy outside the live install only ever talks to a pretend irdash
                KeyMsgSent = true;
                HttpWebRequest rq = (HttpWebRequest)WebRequest.Create(DashBase() + "/api/keymsg?key=" + Uri.EscapeDataString(KeyId) +
                    "&kind=" + kind + "&text=" + Uri.EscapeDataString(text) + (showMs > 0 ? "&ms=" + showMs : ""));
                rq.Timeout = 800; rq.ReadWriteTimeout = 800; rq.Proxy = null; rq.KeepAlive = false; rq.Headers["X-Paddock"] = "1";   // no proxy lookup: it adds seconds
                sayAt = DateTime.UtcNow;
                sayPending = rq.BeginGetResponse(delegate (IAsyncResult ar) { try { ((HttpWebRequest)ar.AsyncState).EndGetResponse(ar).Close(); } catch { } }, rq);
            }
            catch { }
        }

        // Lets the last request reach irdash (800 ms at most since it started), then the exe may exit. 127.0.0.1, never "localhost":
        // from a fresh process "localhost" tries IPv6 first and took 2.1 s (live 2026-10-23: every message but the first was lost).
        static void SayFlush()
        {
            try { if (sayPending != null) { int ms = 800 - (int)(DateTime.UtcNow - sayAt).TotalMilliseconds; if (ms > 0) sayPending.AsyncWaitHandle.WaitOne(ms); } } catch { }
        }

        // log wording -> {kind, plain words}. First match wins; $1 copies a captured part.
        static readonly string[][] SayTable = new string[][] {
            new[] { @"already in the car", "ok", "Already in the car" },
            // W9-A: every press into a paused iRacing app is refused (Press, TdClick, tdfind / tdsetup / quitmain): the same words as AiStopWords
            new[] { @"the iRacing app is paused", "no", "IRACING APP PAUSED" },
            new[] { @"restart: test drive - back in the car", "ok", "Back in the pits, in the car" },
            // J1: RESTART says GETTING IN (S2; the old line said "restarted" too early) the moment the session starts over, then one of these two. Getting back in failed once
            // (2026-12-02 18:53) and the screen said "That did not work" although the restart had worked: now it is amber, with the key to press.
            new[] { @"restart: back in the car", "ok", "Restarted · in the car" },
            new[] { @"restart: NOT in the car yet", "wait", "Restarted · press DRIVE" },
            new[] { @"airace start: loaded, NOT in the car yet", "wait", "AI race loaded · press DRIVE" },
            // W8-D: START goes on from the practice car to the race car; a skip that stops leaves him in practice (amber, RACE finishes it)
            new[] { @"airace start: in the race car", "ok", "In the car" },
            new[] { @"airace start: in (\w+(?:-\w+)?), not at the race", "wait", "In $1, not at the race" },            new[] { @"to-the-race: finish - back at the menu", "ok", "Race over · REVIEW open" },
            new[] { @"rigon: a session is running", "wait", "Not during a session" },
            new[] { @"tow: back in the car", "ok", "Car reset to the pits" },
            new[] { @"airace wait: IsOnTrack ready", "ok", "In the car" },
            new[] { @"go: in the car|smart: in the car|START -> in the car|back in the car in the pits", "ok", "In the car" },
            new[] { @"getout: held Esc", "ok", "Out of the car" },
            new[] { @"you are not in the car", "ok", "Already out of the car" },
            new[] { @"could not bring the sim to the front|iRacing is not in front", "no", "iRacing behind another window" },   // D1: was only logged (RESTART 22:42:55); J1: after every step and irdash's try
            new[] { @"refused: the car is moving", "no", "Stop the car first" },
            new[] { @"did not stop|never stopped|still moving", "no", "The car did not stop" },
            new[] { @"skip: now in session \d+ \((.+)\)", "ok", "Next session: $1" },
            new[] { @"racenow: only an AI race", "no", "Only AI races jump ahead" },
            new[] { @"racenow: (in the race, in the car|already in the race|the race session is up)", "ok", "Race starting" },
            new[] { @"racenow: still in", "no", "Could not reach the race" },
            new[] { @"Test Drive has no next session", "ok", "Test drive ended" },
            new[] { @"official sessions cannot be skipped", "no", "Official races cannot skip" },
            new[] { @"the session did not advance", "no", "Session did not skip" },
            new[] { @"the session did not start over", "no", "Restart did not happen" },
            new[] { @"the session started over", "wait", "GETTING IN" },   // S2: not "restarted" yet: he is not in the car
            new[] { @"only AI races can be restarted", "no", "Only AI races restart" },
            new[] { @"quitmain: back on the main screen|the sim has left the session", "ok", "Back at the menu" },
            new[] { @"no sim session running|no session is running|no session running", "no", "No session running" },
            new[] { @"chat say sent", "ok", "Sent" },
            new[] { @"chat say: .*repeat", "ok", "Sent" },
            new[] { @"pit clear sent", "ok", "Pit stop cleared" },
            new[] { @"pit: (.+)", "ok", "Pit: $1" },
            new[] { @"only takes pit commands while you are in the car", "wait", "Get in the car first" },
            new[] { @"appvol game: (\d+)%", "ok", "Game volume $1 %" },
            new[] { @"appvol spotter: (\d+)%", "ok", "Spotter volume $1 %" },
            new[] { @"appvol mute: \S+ muted", "ok", "Spotter muted" },
            new[] { @"appvol mute: \S+ sound back on", "ok", "Spotter on" },
            new[] { @"not making sound right now|no audio from", "no", "No game sound right now" },
            new[] { @"kids: press HOME", "wait", "Press HOME within 4 seconds to unlock" },
            new[] { @"kids: locked|kids hook: keyboard and mouse locked", "ok", "Kids mode on" },
            new[] { @"kids: unlocked", "ok", "Kids mode off" },
            new[] { @"(spot|pause): refused - iRacing is not in a session", "wait", "iRacing is not in a session" },
            new[] { @"spot: refused - this is for a Test Drive", "no", "Test Drive only (Active Reset)" },
            new[] { @"spot: refused - get in the car", "wait", "Get in the car first" },
            new[] { @"spot: refused - nothing saved", "wait", "Press SAVE SPOT first" },
            new[] { @"spot: refused - (.+)", "no", "$1" },
            new[] { @"spot: iRacing did not move the car", "no", "Nothing saved in iRacing - press SAVE SPOT" },
            new[] { @"spot: ok - back at the spot, timing (.+)", "ok", "Back at the spot - timing $1" },
            new[] { @"spot: ok - (.+)", "ok", "$1" },
            new[] { @"pause: ok - Paused", "ok", "Paused · PAUSE to carry on" },
            new[] { @"pause: ok - Running", "ok", "Running again" },
            new[] { @"pause: the sim did not", "no", "The sim did not pause here" },
            new[] { @"key ctrl\+c sent", "ok", "Best lap car switched" },
            new[] { @"power \w+: cancelled", "no", "Stopped: iRacing did not quit" },
            new[] { @"^power off$", "ok", "PC turning off in 5 seconds" },
            new[] { @"^power sleep$", "ok", "PC going to sleep" },
            new[] { @"^power lock$", "ok", "PC locked" },
            new[] { @"^ac: (AC did not answer.*|AC not connected.*|AC is not answering|AC control is not installed)$", "no", "$1" },
            new[] { @"^ac: (AC (on|off).*)$", "ok", "$1" },
            new[] { @"mydrive: START|starting your last drive", "wait", "Starting your last drive" },
            new[] { @"choose a car and track first", "no", "Choose a car and track first" },
            new[] { @"The Test Drive window isn't open|iRacing UI is not running|press HOME", "no", "iRacing is not open" },
            // J1: no "Ask Claude" (nothing Peter can press) and no key that does not exist (AI RACE only opens a screen; START starts)
            new[] { @"iRacing asks to download a big update first \((.+?)\)", "no", "iRacing needs an update ($1)" },   // 2026-11-15: the AI race's launch waits on iRacing's content check; small ones (under 50 MB) the key accepts (Peter), big ones need his yes
            new[] { @"iRacing's own download failed \((.+?)\)", "no", "iRacing's download failed ($1)" },   // journey run 8: iRacing's updater said "Download failed"
            new[] { @"iRacing did not start the race after its update", "no", "iRacing updated · press START again" },
            new[] { @"to-the-race refused: a Test Drive has no race", "no", "Test Drive has no race" },   // before "has no " below (deck-v2-live 2026-11-14: the car rule won and the screen said "could not find that car")
            new[] { @"is not in the list|has no ", "no", "iRacing could not find that car" },
            new[] { @"pressed \[\w+\] (.+)", "ok", "Opened $1" },
            new[] { @"not found: (.+?) \(", "no", "Could not find $1" },
        };

        static void SayResult(int rc)
        {
            if (KeyId.Length == 0) return;
            if (RefusalSaid) return;    // the refusal's own words stay up (a table row for the same line would only repeat or blur them)
            string line = LastLog ?? "";
            foreach (string[] r in SayTable)
            {
                Match m = Regex.Match(line, r[0], RegexOptions.IgnoreCase);
                if (!m.Success) continue;
                string text = r[2];
                for (int g = 1; g < m.Groups.Count; g++) text = text.Replace("$" + g, m.Groups[g].Value.Trim());
                if (text.Length > 70) text = text.Substring(0, 70);
                Say(r[1], text);
                return;
            }
            if (KeyMsgSent) return;     // a waiting message already said it
            Say(rc == 0 ? "ok" : rc == 3 ? "wait" : "no", rc == 0 ? "Done" : rc == 3 ? "Not right now" : rc == 2 ? "iRacing is not open" : "That did not work");
        }
    }
}
