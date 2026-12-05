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
            SayNo("NOT FROM HERE");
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
        const string NotInFrontWords = "IRACING BEHIND ANOTHER WINDOW";
        const string MovingWords = "CAR STILL MOVING · 15 S";
        // S2 (findings-pass-5 item 2): RESTART speaks at once and its line stays up until the next step replaces it (showMs 20 s, the most
        // irdash keeps one): it was silent for 3.6 s, and its "restarted" line came 3 s before he was in (a wasted DRIVE press 4 of 9 times)
        const string RestartSay = "RESTARTING";
        const string RestartStopSay = "CAR STOPPING";
        const string RestartGetInSay = "GETTING IN";
        const int RestartShowMs = 20000;
        // W47-A (findings-pass-38): an official race is never touched by a key that is only for fun, for him alone, or that leaves the car early
        const string OfficialNoWords = "NOT IN AN OFFICIAL RACE";
        const string NoPauseWords = "NO PAUSE · OFFICIAL RACE";
        const string NotDuringWords = "NOT DURING A SESSION";
        const string BeforeGreenWords = "NOT BEFORE THE GREEN";
        const string FinishLapWords = "FINISH YOUR LAP";
        const string WindowStuckWords = "WINDOW OPEN · NOT CLOSED";
        const string LoadingSay = "IRACING LOADING";   // two words: the same label the rest of Paddock shows for a loading sim
        static int Refuse(string logLine, string words) { Log(logLine); SayNo(words); return 3; }
        // HOME waits up to 90 s (180 x 500 ms) for iRacing; every 30th pass (15 s) its word is said again so the 20 s cap never blanks it
        static bool RigOnSayAgain(int pass) { return pass > 0 && pass % 30 == 0; }
        static void SayNo(string words) { Say("no", words); RefusalSaid = true; }
        static string GoFailWords() { return "COULD NOT GET IN"; }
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
        // W24-B: every shown text is a LABEL: caps, no sentence, at most 5 words, no full stop (tests\keymsg-test.ps1 lints it). $1 / $2 are
        // captured from the log line and keep their own case; the middle dot separates a state from its detail.
        static readonly string[][] SayTable = new string[][] {
            // W44-A: the OFFICIAL press (plain `official` and `official register --dry`, both run with --key official). First, so no series name in
            // the row line ("has no ...", "pressed [..]") can win over them; each is the LAST line its path logs.
            new[] { @"official: the Official page is open|official register --dry: row '", "ok", "OFFICIAL PAGE OPEN" },
            new[] { @"official register --dry: '.*' is not on the page that is showing", "no", "SERIES NOT ON PAGE" },
            new[] { @"official: another step is using iRacing", "wait", "IRACING BUSY" },
            new[] { @"official: the Official page shows only", "no", "PAGE DID NOT LOAD" },
            new[] { @"official: the Official button was not found", "no", "OFFICIAL BUTTON NOT FOUND" },
            new[] { @"official: a session is running", "no", "NOT DURING A SESSION" },
            // W47-A: the official-race refusals and the loading sim, first so no generic row (still moving, has no, press HOME) wins over them
            new[] { @"pause: refused - an official race is on", "no", "NO PAUSE · OFFICIAL RACE" },
            new[] { @"refused - an official race is on", "no", "NOT IN AN OFFICIAL RACE" },
            new[] { @"power lock: refused - a session is on", "no", "NOT DURING A SESSION" },
            new[] { @"refused - not before the green", "no", "NOT BEFORE THE GREEN" },
            new[] { @"refused - his own flag has not come", "no", "FINISH YOUR LAP" },
            new[] { @"refused - iRacing is loading", "no", "IRACING LOADING" },
            new[] { @"official: the window over iRacing's home did not close", "no", "WINDOW OPEN · NOT CLOSED" },
            new[] { @"already in the car", "ok", "ALREADY IN THE CAR" },
            // W9-A: every press into a paused iRacing app is refused (Press, TdClick, tdfind / tdsetup / quitmain): the same words as AiStopWords
            new[] { @"the iRacing app is paused", "no", "IRACING APP PAUSED" },
            new[] { @"restart: test drive - back in the car", "ok", "BACK IN THE PITS" },
            // J1: RESTART says GETTING IN (S2; the old line said "restarted" too early) the moment the session starts over, then one of these two. Getting back in failed once
            // (2026-12-02 18:53) and the screen said "That did not work" although the restart had worked: now it is amber, with the key to press.
            new[] { @"restart: back in the car", "ok", "RESTARTED · IN THE CAR" },
            new[] { @"restart: NOT in the car yet", "wait", "RESTARTED · PRESS DRIVE" },
            new[] { @"airace start: loaded, NOT in the car yet", "wait", "AI RACE LOADED · PRESS DRIVE" },
            // W8-D: START goes on from the practice car to the race car; a skip that stops leaves him in practice (amber, RACE finishes it)
            new[] { @"airace start: in the race car", "ok", "IN THE CAR" },
            new[] { @"airace start: in (\w+(?:-\w+)?), not at the race", "wait", "IN $1 · NOT AT RACE" },
            new[] { @"to-the-race: finish - back at the menu", "ok", "RACE OVER · REVIEW OPEN" },
            // W24-B: HOME's first and last words (CmdRigOn says OPENING IRACING itself; a session refuses it)
            new[] { @"rigon: iRacing UI is on the centre screen", "ok", "IRACING ON" },
            new[] { @"rigon: the iRacing UI window did not appear", "no", "IRACING DID NOT OPEN" },
            new[] { @"rigon: a session is running", "wait", "NOT DURING A SESSION" },
            new[] { @"tow: back in the car", "ok", "CAR RESET TO PITS" },
            new[] { @"airace wait: IsOnTrack ready", "ok", "IN THE CAR" },
            new[] { @"go: in the car|smart: in the car|START -> in the car|back in the car in the pits", "ok", "IN THE CAR" },
            // W24-B: GET OUT says OUT OF THE CAR only when IsOnTrack really went false (CmdGetOut polls 2 s); this row must come first
            new[] { @"getout: held Esc but still in the car", "wait", "STILL IN THE CAR" },
            new[] { @"getout: held Esc", "ok", "OUT OF THE CAR" },
            new[] { @"you are not in the car", "ok", "ALREADY OUT OF THE CAR" },
            new[] { @"could not bring the sim to the front|iRacing is not in front", "no", "IRACING BEHIND ANOTHER WINDOW" },   // D1: was only logged (RESTART 22:42:55); J1: after every step and irdash's try
            new[] { @"refused: the car is moving", "no", "STOP THE CAR FIRST" },
            new[] { @"did not stop|never stopped|still moving", "no", "CAR DID NOT STOP" },
            new[] { @"skip: now in session \d+ \((.+)\)", "ok", "NEXT SESSION · $1" },
            new[] { @"racenow: only an AI race", "no", "ONLY AI RACES JUMP AHEAD" },
            new[] { @"racenow: (in the race, in the car|already in the race|the race session is up)", "ok", "RACE STARTING" },
            new[] { @"racenow: still in", "no", "COULD NOT REACH THE RACE" },
            new[] { @"Test Drive has no next session", "ok", "TEST DRIVE ENDED" },
            new[] { @"official sessions cannot be skipped", "no", "OFFICIAL RACES CANNOT SKIP" },
            new[] { @"the session did not advance", "no", "SESSION DID NOT SKIP" },
            new[] { @"the session did not start over", "no", "RESTART DID NOT HAPPEN" },
            new[] { @"the session started over", "wait", "GETTING IN" },   // S2: not "restarted" yet: he is not in the car
            new[] { @"only AI races can be restarted", "no", "ONLY AI RACES RESTART" },
            new[] { @"quitmain: back on the main screen|the sim has left the session", "ok", "BACK AT THE MENU" },
            new[] { @"no sim session running|no session is running|no session running", "no", "NO SESSION RUNNING" },
            // W24-B: the chat keys say their own word (the log line carries the text: #autofuel = FUEL TO FINISH, Thanks! = THANKS); a repeat says the same word
            new[] { @"chat say(?: sent|: .*repeat).*#autofuel", "ok", "FUEL TO FINISH" },
            new[] { @"chat say(?: sent|: .*repeat).*thanks", "ok", "THANKS" },
            new[] { @"chat say sent", "ok", "SENT" },
            new[] { @"chat say: .*repeat", "ok", "SENT" },
            new[] { @"pit clear sent", "ok", "PIT STOP CLEARED" },
            new[] { @"pit: (.+)", "ok", "PIT · $1" },
            new[] { @"only takes pit commands while you are in the car", "wait", "GET IN THE CAR FIRST" },
            new[] { @"appvol game: (\d+)%", "ok", "GAME VOLUME $1 %" },
            new[] { @"appvol spotter: (\d+)%", "ok", "SPOTTER VOLUME $1 %" },
            new[] { @"appvol mute: \S+ muted", "ok", "SPOTTER MUTED" },
            new[] { @"appvol mute: \S+ sound back on", "ok", "SPOTTER ON" },
            new[] { @"not making sound right now|no audio from", "no", "NO GAME SOUND NOW" },
            new[] { @"kids: press HOME", "wait", "HOME TO UNLOCK · 4 S" },
            new[] { @"kids: locked|kids hook: keyboard and mouse locked", "ok", "KIDS ON" },
            new[] { @"kids: unlocked", "ok", "KIDS OFF" },
            new[] { @"(spot|pause): refused - iRacing is not in a session", "wait", "NOT IN A SESSION" },
            new[] { @"spot: refused - this is for a Test Drive", "no", "TEST DRIVE ONLY" },
            new[] { @"spot: refused - get in the car", "wait", "GET IN THE CAR FIRST" },
            new[] { @"spot: refused - nothing saved", "wait", "PRESS SAVE SPOT FIRST" },
            new[] { @"spot: refused - (.+)", "no", "$1" },
            new[] { @"spot: iRacing did not move the car", "no", "NOT SAVED · PRESS SAVE SPOT" },
            new[] { @"spot: ok - back at the spot, timing (.+)", "ok", "BACK AT THE SPOT · $1" },
            new[] { @"spot: ok - (.+)", "ok", "$1" },
            new[] { @"pause: ok - Paused", "ok", "PAUSED · PAUSE TO CARRY ON" },
            new[] { @"pause: ok - Running", "ok", "RUNNING AGAIN" },
            new[] { @"pause: the sim did not", "no", "SIM DID NOT PAUSE" },
            new[] { @"key ctrl\+c sent", "ok", "BEST LAP CAR SWITCHED" },
            new[] { @"power \w+: cancelled", "no", "STOPPED · IRACING DID NOT QUIT" },
            new[] { @"^power off$", "ok", "PC TURNING OFF · 5 S" },
            new[] { @"^power sleep$", "ok", "PC GOING TO SLEEP" },
            new[] { @"^power lock$", "ok", "PC LOCKED" },
            new[] { @"^ac: (AC did not answer.*|AC not connected.*|AC is not answering|AC control is not installed)$", "no", "$1" },
            new[] { @"^ac: (AC (on|off).*)$", "ok", "$1" },
            // W24-B: MY DRIVE logs the car and track; the row keeps them (STARTING · car · track), else just STARTING LAST DRIVE
            new[] { @"mydrive: START (.+?) at (.+?)(?: \(|, damage|$)", "wait", "STARTING · $1 · $2" },
            new[] { @"mydrive: START|starting your last drive", "wait", "STARTING LAST DRIVE" },
            new[] { @"choose a car and track first", "no", "CHOOSE A CAR AND TRACK" },
            new[] { @"The Test Drive window isn't open|iRacing UI is not running|press HOME", "no", "IRACING IS NOT OPEN" },
            // J1: no "Ask Claude" (nothing Peter can press) and no key that does not exist (AI RACE only opens a screen; START starts)
            new[] { @"iRacing asks to download a big update first \((.+?)\)", "no", "IRACING NEEDS UPDATE · $1" },   // 2026-11-15: the AI race's launch waits on iRacing's content check; small ones (under 50 MB) the key accepts (Peter), big ones need his yes
            new[] { @"iRacing's own download failed \((.+?)\)", "no", "DOWNLOAD FAILED · $1" },   // journey run 8: iRacing's updater said "Download failed"
            new[] { @"iRacing did not start the race after its update", "no", "IRACING UPDATED · PRESS START AGAIN" },
            new[] { @"to-the-race refused: a Test Drive has no race", "no", "TEST DRIVE HAS NO RACE" },   // before "has no " below (deck-v2-live 2026-11-14: the car rule won and the screen said "could not find that car")
            new[] { @"is not in the list|has no ", "no", "COULD NOT FIND THAT CAR" },
            new[] { @"pressed \[\w+\] (.+)", "ok", "OPENED · $1" },
            new[] { @"not found: (.+?) \(", "no", "NOT FOUND · $1" },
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
                // a session name caught by (\w+) ("practice") is shown in caps with the rest of the label; car and track names keep their own case
                bool capsGroups = r[0].Contains(@"(\w+");
                for (int g = 1; g < m.Groups.Count; g++) text = text.Replace("$" + g, capsGroups ? m.Groups[g].Value.Trim().ToUpperInvariant() : m.Groups[g].Value.Trim());
                if (text.Length > 70) text = text.Substring(0, 70);
                Say(r[1], text);
                return;
            }
            if (KeyMsgSent) return;     // a waiting message already said it
            Say(rc == 0 ? "ok" : rc == 3 ? "wait" : "no", rc == 0 ? "DONE" : rc == 3 ? "NOT RIGHT NOW" : rc == 2 ? "IRACING IS NOT OPEN" : "DID NOT WORK");
        }
    }
}
