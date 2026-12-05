// tests\session-guards-test.ps1 compiles dash\src\rigstate.cs with this file.
//   session-guards-unit.exe unit                     the rules: session guards, the phone's lists, the X-Paddock header rule, the preflight
//   session-guards-unit.exe serve <dir> <sec> <log>  a pretend irdash on 8299 (and a "foreign" site on 8298) that answers /api/do and
//                                                    OPTIONS with the SAME Gate functions irdash uses, for a real browser to try
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

namespace IRDash
{
    static class Log { public static readonly List<string> Lines = new List<string>(); public static void W(string m) { lock (Lines) Lines.Add(m); } }

    static class GuardsUnit
    {
        static int pass, fail;
        static void Check(string what, bool ok) { if (ok) { pass++; Console.WriteLine("  ok    " + what); } else { fail++; Console.WriteLine("  FAIL  " + what); } }
        static Dictionary<string, string> D(params string[] kv) { var d = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); for (int i = 0; i + 1 < kv.Length; i += 2) d[kv[i]] = kv[i + 1]; return d; }

        // what irdash's /api/do does with a command: the guard first, then (here) a stub that "runs" it
        static string ApiDo(string c, string a, bool phone, List<string> ran)
        {
            string g = Gate.GuardDo(c, a);
            if (g == null && phone && RigState.SessionOn && !Gate.PhoneMayWhileSession(c, a)) g = RigState.Refuse("phone " + c);
            if (g != null) return "409 " + g;
            ran.Add(c + (a == null ? "" : " " + a));
            return "200 ok";
        }
        static string Route(string path, Dictionary<string, string> q, List<string> ran)
        {
            string g = Gate.GuardRoute(path, q);
            if (g != null) return "409 " + g;
            ran.Add(path); return "200";
        }

        static bool simUp;
        static int Unit()
        {
            RigState.SimProbe = delegate { return simUp; };
            RigState.MarkFile = Path.Combine(Path.GetTempPath(), "no-such-start-mark-" + Guid.NewGuid().ToString("N") + ".txt");
            List<string> ran = new List<string>();
            string[][] guardedDo = { new[] { "mdfindcar", "CUP" }, new[] { "mdfindtrack", "LIME" }, new[] { "mdfindlayout", "" }, new[] { "mdstart", "" },
                                     new[] { "ailevel", "start" }, new[] { "airace", "again" }, new[] { "ovapply", "" }, new[] { "ovedit", "" }, new[] { "racedelete", "r1" }, new[] { "vkdelete", "m1" },
                                     new[] { "raceexport", "r1" }, new[] { "racewatch", "r1" }, new[] { "db-cosworth", "x.ibt" } };
            string[][] guardedRoutes = { new[] { "/api/rec/backfill", "" }, new[] { "/api/rec/delete", "" }, new[] { "/vault/delete", "" }, new[] { "/vault/edit", "star" },
                                         new[] { "/analysis/pro/save", "" }, new[] { "/analysis/pro/delete", "" }, new[] { "/vault/open", "" }, new[] { "/share/open", "" } };

            Console.WriteLine("1. a session is on (the test hook's pretend session: SDK connected, no sim program)");
            simUp = false; RigState.Probe(); RigState.Feed(true, false, true);
            Check("RigState says a session is on (in the garage, not on track)", RigState.SessionOn && !RigState.Driving);
            foreach (string[] g in guardedDo)
            {
                string r = ApiDo(g[0], g[1], false, ran);
                Check("/api/do?c=" + g[0] + (g[1].Length > 0 ? "&a=" + g[1] : "") + " -> 409 NOT DURING A SESSION (W47-B: a label, not a sentence)", r == "409 NOT DURING A SESSION");
            }
            foreach (string[] g in guardedRoutes)
            {
                string r = Route(g[0], g[1] == "star" ? D("id", "x", "star", "1") : D("id", "x"), ran);
                Check(g[0] + (g[1] == "star" ? "?star=1" : "") + " -> 409 NOT DURING A SESSION", r == "409 NOT DURING A SESSION");
            }
            Check("nothing of that reached the stub", ran.Count == 0);
            Check("the deck keys that only pick or toggle still work in a session (mdpick, ovtoggle, AI LEVEL low, deltaon)",
                  ApiDo("mdpick", "c00000001", false, ran) == "200 ok" && ApiDo("ovtoggle", "relative", false, ran) == "200 ok" && ApiDo("ailevel", "low", false, ran) == "200 ok" && ApiDo("deltaon", null, false, ran) == "200 ok");
            Check("SAVE of the session being recorded still works (recsave is not refused here; Recorder.Save refuses only the big move)", ApiDo("recsave", "", false, ran) == "200 ok" && Route("/api/rec/save", D(), ran) == "200");
            Check("a note or tag on a Vault moment is fine (only star=1 copies 78 MB)", Route("/vault/edit", D("id", "x", "note", "hi"), ran) == "200" && Route("/vault/edit", D("id", "x", "star", "0"), ran) == "200");
            Check("Stream Deck restart in Watch is not one of the guarded commands (it stays allowed)", !Gate.IsGuardedDo("deckrestart", null));

            Console.WriteLine("2. the phone while a session is on: only sound, pit, chat and in-car helpers");
            // F2: the phone-only exes (black boxes, wipe, seat, sorry / GG, mute PC, the old volume exes) left the phone, so they are refused too
            string[] refusedKeys = { "shutdown", "quit-main", "quit-main2", "restart-race", "skip-session", "race-now", "ai-race", "pause", "kids", "rig-on", "sleep", "lock", "showcase", "smart", "official", "mute-spotter", "spot-up",
                "mute", "vol-up", "vol-down", "pit-ws", "say-gg", "say-sorry", "bb-f3", "seat-up" };
            foreach (string k in refusedKeys) Check("phone key " + k + " mid-session -> refused", ApiDo("key", k, true, ran).StartsWith("409 "));
            string[] okKeys = { "fuel-finish", "pit-tires", "pit-clear", "pit-fr", "say-thanks", "tow", "get-out", "spot-save", "spot-back" };
            foreach (string k in okKeys) Check("phone key " + k + " mid-session -> allowed", ApiDo("key", k, true, ran) == "200 ok");
            Check("phone sound page (sndmute, sndvol, sndpreset) mid-session -> allowed", ApiDo("sndmute", "game", true, ran) == "200 ok" && ApiDo("sndvol", "game:+10", true, ran) == "200 ok" && ApiDo("sndpreset", "race", true, ran) == "200 ok");
            Check("phone REPLAY tab mid-session -> allowed (SDK replay messages only)", ApiDo("rpplay", null, true, ran) == "200 ok");
            Check("phone MY DRIVE pick and overlay presets mid-session -> refused", ApiDo("mdpick", "c00000001", true, ran).StartsWith("409 ") && ApiDo("ovpreset", "race", true, ran).StartsWith("409 "));
            Check("the same keys from the deck on this PC are not limited by the phone list", ApiDo("key", "quit-main", false, ran) == "200 ok");

            Console.WriteLine("3. the session is over: everything passes through to the stub");
            RigState.Feed(false, false, false);
            ran.Clear();
            foreach (string[] g in guardedDo) ApiDo(g[0], g[1], false, ran);
            foreach (string[] g in guardedRoutes) Route(g[0], g[1] == "star" ? D("star", "1") : D(), ran);
            Check("every guarded command and route ran (" + ran.Count + " of " + (guardedDo.Length + guardedRoutes.Length) + ")", ran.Count == guardedDo.Length + guardedRoutes.Length);
            Check("phone shutdown with no session -> passes the session rule (the deck's own x2 confirm still applies)", ApiDo("key", "shutdown", true, ran) == "200 ok");
            simUp = true; RigState.Probe(); RigState.Feed(true, true, false);
            Check("a REAL session (sim program + SDK, on track) is refused the same way", ApiDo("mdfindcar", "CUP", false, ran).StartsWith("409 ") && ApiDo("key", "shutdown", true, ran).StartsWith("409 "));
            simUp = false; RigState.Probe(); RigState.Feed(false, false, false);

            Console.WriteLine("3b. W47-B: the sim is loading (its program or the watcher says so, no SDK yet): a session for the guards, IRACING LOADING");
            string watch = "off";
            RigState.WatchSimState = delegate { return watch; };
            ran.Clear();
            simUp = true; RigState.Probe();
            Check("the sim program runs, no SDK: not SessionOn, but SimLoading", !RigState.SessionOn && RigState.SimLoading);
            string[] loadRes = { ApiDo("mdstart", "", false, ran), ApiDo("ailevel", "start", false, ran), ApiDo("airace", "again", false, ran), Route("/vault/delete", D("id", "x"), ran) };
            Check("mdstart, AI LEVEL START, AGAIN and a guarded route -> 409 IRACING LOADING, nothing ran (" + string.Join(" | ", loadRes) + ")",
                  Array.TrueForAll(loadRes, delegate (string x) { return x == "409 IRACING LOADING"; }) && ran.Count == 0);
            Check("a pick or a toggle still goes while it loads (mdpick, ovtoggle)", ApiDo("mdpick", "c00000001", false, ran) == "200 ok" && ApiDo("ovtoggle", "relative", false, ran) == "200 ok");
            ran.Clear();
            Check("W53: /official/import is a guarded route: a loading sim -> 409 IRACING LOADING, nothing ran", Route("/official/import", null, ran) == "409 IRACING LOADING" && Gate.IsGuardedRoute("/official/import", null) && ran.Count == 0);
            simUp = false; RigState.Probe(); ran.Clear();
            foreach (string w in new[] { "starting", "loading", "stuck" })
            {
                watch = w;
                Check("the watcher says " + w + " (no sim program seen yet): mdstart -> 409 IRACING LOADING", ApiDo("mdstart", "", false, ran) == "409 IRACING LOADING" && ran.Count == 0);
            }
            watch = "off";
            Check("the watcher says off and no sim program: mdstart goes (a START press that came to nothing does not block it: not Busy)", !RigState.SimLoading && ApiDo("mdstart", "", false, ran) == "200 ok");
            simUp = true; RigState.Probe(); RigState.Feed(true, false, false); ran.Clear();
            Check("the SDK connects: the usual label NOT DURING A SESSION, not IRACING LOADING", !RigState.SimLoading && ApiDo("mdstart", "", false, ran) == "409 NOT DURING A SESSION");
            simUp = false; RigState.Probe(); RigState.Feed(false, false, false); RigState.WatchSimState = null;

            Console.WriteLine("3c. W47-B: RigState.Official (WeekendInfo Official: 1, fed by the SDK reader)");
            RigState.FeedOfficial(true);
            Check("Official fed true with no session: still false (no session, no official race)", !RigState.Official);
            RigState.Feed(true, false, true);
            Check("Official fed true in a session: true, and /rig/state carries \"official\":true", RigState.Official && RigState.Json().Contains("\"official\":true"));
            RigState.FeedOfficial(false);
            Check("an AI race or a Test Drive (Official: 0): false, /rig/state \"official\":false", !RigState.Official && RigState.Json().Contains("\"official\":false"));
            Check("the labels: NOT DURING A SESSION, IRACING LOADING, NOT IN AN OFFICIAL RACE", RigState.NotInSession == "NOT DURING A SESSION" && RigState.Loading == "IRACING LOADING" && RigState.NotOfficial == "NOT IN AN OFFICIAL RACE");
            RigState.Feed(false, false, false);

            Console.WriteLine("3d. W55: RaceSoon, 60 min before to 45 min after his next official race; the jobs hold while it, a loading sim or the START mark holds");
            DateTime t0 = new DateTime(2026, 12, 6, 23, 15, 0, DateTimeKind.Utc);      // 18:15 Eastern, the race
            DateTime clk = t0; DateTime nextRace = t0;
            RigState.Clock = delegate { return clk; };
            RigState.NextRaceUtc = delegate { return nextRace; };
            Func<double, bool> soonAt = delegate (double minFromStart) { clk = t0.AddMinutes(minFromStart); RigState.RefreshRace(true); return RigState.RaceSoon; };
            RigState.ForgetRace();
            Check("61 min before: not RaceSoon", !soonAt(-61));
            Check("59 min before: RaceSoon, why \"official race in 59 min\"", soonAt(-59) && RigState.RaceSoonWhy == "official race in 59 min");
            Check("1 min before: \"official race in 1 min\"", soonAt(-0.5) && RigState.RaceSoonWhy == "official race in 1 min");
            // the race starts: the schedule's next moves on to the race an hour later; the start that passed is remembered
            nextRace = t0.AddHours(2);
            Check("44 min after (the schedule's next is 2 h later now): RaceSoon, \"official race 44 min ago\"", soonAt(44) && RigState.RaceSoonWhy == "official race 44 min ago");
            Check("46 min after: not RaceSoon", !soonAt(46));
            Check("/rig/state outside the window: \"raceSoon\":false,\"raceSoonWhy\":null", RigState.Json().Contains("\"raceSoon\":false,\"raceSoonWhy\":null"));
            RigState.ForgetRace(); nextRace = t0;
            Check("/rig/state in the window: \"raceSoon\":true,\"raceSoonWhy\":\"official race in 30 min\"", soonAt(-30) && RigState.Json().Contains("\"raceSoon\":true,\"raceSoonWhy\":\"official race in 30 min\""));
            RigState.ForgetRace(); nextRace = DateTime.MinValue;      // Official says MinValue when the next race is not of his series (nextMine false)
            Check("nextMine false (no race of his): not RaceSoon at any time", !soonAt(-30) && !soonAt(10));
            RigState.ForgetRace(); nextRace = DateTime.MinValue; soonAt(-30);
            nextRace = t0; clk = clk.AddSeconds(20); RigState.RefreshRace(false);
            Check("cheap: the schedule is asked at most every 30 s (a race that appeared 20 s after the last look is not seen yet)", !RigState.RaceSoon);
            clk = clk.AddSeconds(11); RigState.RefreshRace(false);
            Check("... and it is seen at the next look, 31 s after the last", RigState.RaceSoon);
            RigState.Feed(true, false, true); RigState.ForgetRace(); nextRace = t0; clk = t0.AddMinutes(-30); RigState.RefreshRace(false);
            Check("not asked during a session (the window only matters around one)", !RigState.RaceSoon);
            RigState.Feed(false, false, false);
            Check("RigState.RaceWindow (pure): 60 min before = in 60 min, 45 min after = 45 min ago, 45.5 after = null",
                  RigState.RaceWindow(t0.AddMinutes(-60), t0, DateTime.MinValue) == "official race in 60 min" && RigState.RaceWindow(t0.AddMinutes(45), DateTime.MinValue, t0) == "official race 45 min ago" && RigState.RaceWindow(t0.AddMinutes(45.5), DateTime.MinValue, t0) == null);

            // the jobs, wired as irdash wires them (Jobs.SessionOn / Jobs.HoldWhy = RigState)
            Jobs.SessionOn = delegate { return RigState.SessionOn; };
            Jobs.HoldWhy = delegate { return RigState.JobsHoldWhy; };
            Jobs.Clock = delegate { return clk; };
            RigState.ForgetRace(); nextRace = t0; Log.Lines.Clear();
            soonAt(-30);
            Check("jobs: NOT held by RaceSoon before the race (\"official race in 30 min\": a Test Drive at 17:30 gets its REVIEW at once), the Doctor's HoldWhy still holds",
                  RigState.RaceSoonWhy == "official race in 30 min" && RigState.JobsHoldWhy == null && RigState.HoldWhy == "official race in 30 min" && Jobs.Free && Log.Lines.FindAll(l => l.StartsWith("jobs: held")).Count == 0);
            nextRace = t0.AddHours(2); soonAt(20); Log.Lines.Clear();
            Check("jobs: NOT held after the race either (\"official race 20 min ago\")",
                  RigState.RaceSoonWhy == "official race 20 min ago" && RigState.JobsHoldWhy == null && RigState.HoldWhy == "official race 20 min ago" && Jobs.Free && Log.Lines.Count == 0);
            // W56: RefreshRace does not run in a session; a start at or before now is the previous race, so RaceSoon holds through the race
            nextRace = t0; RigState.ForgetRace(); soonAt(-30); clk = t0.AddMinutes(20);
            Check("W56 RaceSoon stays true through the race with no refresh (\"official race 20 min ago\"), and ends 45 min after",
                  RigState.RaceSoon && RigState.RaceSoonWhy == "official race 20 min ago" && (clk = t0.AddMinutes(46)) == clk && !RigState.RaceSoon);
            nextRace = t0; RigState.ForgetRace(); soonAt(50);
            watch = "loading"; RigState.WatchSimState = delegate { return watch; }; Log.Lines.Clear();
            Check("jobs: held while the sim loads (\"jobs: held, the sim is loading\" once)", !Jobs.Free && !Jobs.Free && Log.Lines.FindAll(l => l == "jobs: held, the sim is loading").Count == 1);
            watch = "off"; RigState.WatchSimState = null;
            Check("jobs: free again when it has loaded, said once", Jobs.Free && Jobs.Free && Log.Lines.FindAll(l => l.StartsWith("jobs: free again")).Count == 1);
            string mark = Path.Combine(Path.GetTempPath(), "w55-start-mark-" + Guid.NewGuid().ToString("N") + ".txt");
            File.WriteAllText(mark, clk.Ticks.ToString(System.Globalization.CultureInfo.InvariantCulture) + "\tSTART");
            RigState.MarkFile = mark; RigState.Probe();
            Check("jobs: held while the START mark is fresh (HoldWhy \"a START key was pressed\")", RigState.StartPressed && !Jobs.Free && RigState.HoldWhy == "a START key was pressed");
            // W56: a session that connected after the press ends the mark for the jobs (a 5-minute Test Drive's REVIEW runs seconds after it ends)
            clk = clk.AddMinutes(1); RigState.Feed(true, false, true); RigState.Feed(false, false, false);
            Check("W56 jobs: the START mark ends at a connect since the press (JobsHoldWhy null), the Doctor's/Busy rule still sees the mark",
                  RigState.StartPressed && RigState.JobsHoldWhy == null && RigState.HoldWhy == "a START key was pressed");
            File.Delete(mark); RigState.MarkFile = Path.Combine(Path.GetTempPath(), "no-such-start-mark-" + Guid.NewGuid().ToString("N") + ".txt"); RigState.Probe();
            Check("no hold, no session: Jobs.Free", Jobs.Free && RigState.HoldWhy == null);
            Check("a session still holds them on its own and the 20 s grace after it stays", Jobs.GraceMs == 20000);
            Jobs.HoldWhy = null; Jobs.SessionOn = null; Jobs.Clock = null;
            RigState.NextRaceUtc = null; RigState.ForgetRace(); RigState.Clock = null;

            Console.WriteLine("4. which requests change something (they need the header)");
            Check("/api/do, /api/guest/do, /api/doctor/run, /api/keymsg, /api/open, /api/rec/delete need it", Gate.ChangesState("GET", "/api/do") && Gate.ChangesState("GET", "/api/guest/do") && Gate.ChangesState("GET", "/api/doctor/run") && Gate.ChangesState("GET", "/api/keymsg") && Gate.ChangesState("GET", "/api/open") && Gate.ChangesState("GET", "/api/rec/delete"));
            Check("/vault/edit, /vault/delete, /analysis/pro/save, /analysis/pro/delete, /share/make, /phone/revoke need it", Gate.ChangesState("GET", "/vault/edit") && Gate.ChangesState("GET", "/vault/delete") && Gate.ChangesState("GET", "/analysis/pro/save") && Gate.ChangesState("GET", "/analysis/pro/delete") && Gate.ChangesState("GET", "/share/make") && Gate.ChangesState("GET", "/phone/revoke"));
            Check("any POST needs it", Gate.ChangesState("POST", "/vault/list"));
            Check("reads do not: /deck/state, /rig/state, /api/rec/races, /api/kids, /api/tow-wait, /mydrive, /stream", !Gate.ChangesState("GET", "/deck/state") && !Gate.ChangesState("GET", "/rig/state") && !Gate.ChangesState("GET", "/api/rec/races") && !Gate.ChangesState("GET", "/api/kids") && !Gate.ChangesState("GET", "/api/tow-wait") && !Gate.ChangesState("GET", "/mydrive") && !Gate.ChangesState("GET", "/stream"));

            Console.WriteLine("5. the X-Paddock header rule (null = allowed)");
            const int P = 8199; string H = "localhost:8199";
            Check("a web page's blind fetch (cross-site, foreign Origin, no header) -> refused", Gate.HeaderRefusal(D("Host", H, "Sec-Fetch-Site", "cross-site", "Origin", "https://evil.example"), true, P) != null);
            Check("an <img> or no-cors request from another site (Sec-Fetch-Site only) -> refused", Gate.HeaderRefusal(D("Host", H, "Sec-Fetch-Site", "cross-site"), true, P) != null);
            Check("a page on another local port (same-site but not same-origin) -> refused", Gate.HeaderRefusal(D("Host", H, "Sec-Fetch-Site", "same-site", "Origin", "http://localhost:8080"), true, P) != null);
            Check("an old browser with only a Referer from elsewhere -> refused", Gate.HeaderRefusal(D("Host", H, "Referer", "https://evil.example/x"), true, P) != null);
            Check("X-Paddock: 1 -> ok, from anywhere", Gate.HeaderRefusal(D("Host", H, "X-Paddock", "1", "Sec-Fetch-Site", "cross-site", "Origin", "null"), true, P) == null);
            Check("X-Paddock: 0 is not the header", Gate.HeaderRefusal(D("Host", H, "X-Paddock", "0", "Sec-Fetch-Site", "cross-site", "Origin", "https://evil.example"), true, P) != null);
            Check("the top screen's own pages (Sec-Fetch-Site: same-origin) -> ok", Gate.HeaderRefusal(D("Host", H, "Sec-Fetch-Site", "same-origin"), true, P) == null);
            Check("a same-origin POST (Origin = this server) -> ok", Gate.HeaderRefusal(D("Host", H, "Origin", "http://localhost:8199"), true, P) == null);
            Check("before the add-on is installed with its secret: Origin null, no header -> still ok (the deck keeps working until Peter clicks Install)", Gate.HeaderRefusal(D("Host", "127.0.0.1:8199", "Origin", "null", "Sec-Fetch-Site", "cross-site"), true, P, null) == null);
            const string S = "0123456789abcdef0123456789abcdef";
            Check("with the secret in force: Origin null and no header -> REFUSED (a sandboxed or data: iframe of any web page)", Gate.HeaderRefusal(D("Host", H, "Origin", "null", "Sec-Fetch-Site", "cross-site"), true, P, S) != null);
            Check("with the secret in force: Origin null with X-Paddock: 1 -> REFUSED (a page can pass the preflight and send 1 itself)", Gate.HeaderRefusal(D("Host", H, "Origin", "null", "X-Paddock", "1"), true, P, S) != null);
            Check("with the secret in force: Origin null with a wrong secret -> refused", Gate.HeaderRefusal(D("Host", H, "Origin", "null", "X-Paddock", "ffffffffffffffffffffffffffffffff"), true, P, S) != null);
            Check("with the secret in force: the add-on (Origin null + its secret) -> ok", Gate.HeaderRefusal(D("Host", H, "Origin", "null", "X-Paddock", S), true, P, S) == null);
            // W16-A: GET /api/voice carries the heard words, so it is not a read-only route: the TALK key's poll needs the add-on's secret
            Check("GET /api/voice is a changing route: refused without the header, answered with the add-on's secret", Gate.ChangesState("GET", "/api/voice") && Gate.HeaderRefusal(D("Host", H, "Origin", "null", "Sec-Fetch-Site", "cross-site"), true, P, S) != null && Gate.HeaderRefusal(D("Host", H, "Origin", "null", "X-Paddock", S), true, P, S) == null);
            Check("with the secret in force: a file: origin is treated the same (refused without it)", Gate.HeaderRefusal(D("Host", H, "Origin", "file://", "X-Paddock", "1"), true, P, S) != null);
            // 2026-11-15: Stream Deck's own browser (Qt WebEngine) did not send the "null" origin headless Chrome sends, and every deck press was refused for a day
            Check("with the secret in force: the add-on's secret from ANY origin the deck's browser sends (another local port, same-site) -> ok", Gate.HeaderRefusal(D("Host", H, "Origin", "http://localhost:12345", "Sec-Fetch-Site", "same-site", "X-Paddock", S), true, P, S) == null);
            Check("with the secret in force: the add-on's secret with no Origin at all but a browser's cross-site mark -> ok", Gate.HeaderRefusal(D("Host", H, "Sec-Fetch-Site", "cross-site", "X-Paddock", S), true, P, S) == null);
            Check("with the secret in force: a wrong secret from another local port -> refused", Gate.HeaderRefusal(D("Host", H, "Origin", "http://localhost:12345", "Sec-Fetch-Site", "same-site", "X-Paddock", "ffffffffffffffffffffffffffffffff"), true, P, S) != null);
            Check("with the secret in force: the top screen, irdeck and the phone are unchanged", Gate.HeaderRefusal(D("Host", H, "Sec-Fetch-Site", "same-origin"), true, P, S) == null && Gate.HeaderRefusal(D("Host", H), true, P, S) == null && Gate.HeaderRefusal(D("Host", "192.168.1.5:8199", "X-Paddock", "1"), false, P, S) == null);
            Check("a program on this PC (irdeck, tests: none of a browser's marks) -> ok", Gate.HeaderRefusal(D("Host", "127.0.0.1:8199", "User-Agent", "x"), true, P) == null);
            Check("from the LAN with no header (a phone's browser following a link) -> refused", Gate.HeaderRefusal(D("Host", "192.168.1.5:8199"), false, P) != null);
            Check("from the LAN with the phone app's token header -> ok (the token itself is checked by the phone gate)", Gate.HeaderRefusal(D("Host", "192.168.1.5:8199", "X-Paddock-Token", "abc"), false, P) == null);

            Console.WriteLine("6. the CORS preflight the header causes");
            Check("the add-on (Origin null) may send X-Paddock", Gate.PreflightOk(D("Origin", "null", "Access-Control-Request-Headers", "x-paddock"), P));
            Check("a foreign site may not", !Gate.PreflightOk(D("Origin", "https://evil.example"), P) && !Gate.PreflightOk(D("Origin", "http://localhost:8080"), P) && !Gate.PreflightOk(D(), P));
            Check("Origin null from a PUBLIC page (Chrome adds Access-Control-Request-Private-Network) -> refused", !Gate.PreflightOk(D("Origin", "null", "Access-Control-Request-Private-Network", "true"), P));
            string ph = Gate.PreflightHeaders(D("Origin", "null"));
            Check("the yes names the origin, GET and the two headers", ph.Contains("Access-Control-Allow-Origin: null") && ph.Contains("Access-Control-Allow-Headers: X-Paddock, X-Paddock-Token") && ph.Contains("GET"));

            Console.WriteLine("6b. the add-on's secret comes into force with its first request (dash\\deck-secret-new.txt -> deck-secret.txt)");
            string sd = Path.Combine(Path.GetTempPath(), "deck-secret-" + Guid.NewGuid().ToString("N")); Directory.CreateDirectory(sd);
            DeckSecret.Dir = sd; DeckSecret.Forget(); Log.Lines.Clear();
            DateTime later = DateTime.UtcNow.AddHours(2); RigState.Clock = delegate { return later; };      // past the hourly log line section 5 caused
            Check("no files: no secret in force", DeckSecret.Active() == null);
            Check("no files: an opaque origin is let through, and the log says so (once an hour)", Gate.HeaderRefusal(D("Origin", "null"), true, P) == null && Gate.HeaderRefusal(D("Origin", "null"), true, P) == null && Log.Lines.FindAll(l => l.Contains("deck add-on not yet installed with its secret")).Count == 1);
            File.WriteAllText(Path.Combine(sd, "deck-secret-new.txt"), S);           // install.ps1 ran; Peter has not clicked Install yet
            Check("installed but not yet clicked: today's add-on (no secret) still works", Gate.HeaderRefusal(D("Origin", "null"), true, P) == null && DeckSecret.Active() == null);
            Check("a wrong value does not bring anything into force", Gate.HeaderRefusal(D("Origin", "null", "X-Paddock", "1"), true, P) == null && DeckSecret.Active() == null);
            Check("the new add-on's first request (its secret) -> ok, and the secret is in force from now on", Gate.HeaderRefusal(D("Origin", "null", "X-Paddock", S), true, P) == null && DeckSecret.Active() == S && File.Exists(Path.Combine(sd, "deck-secret.txt")) && !File.Exists(Path.Combine(sd, "deck-secret-new.txt")));
            Check("... after which Origin null without it is refused", Gate.HeaderRefusal(D("Origin", "null"), true, P) != null && Gate.HeaderRefusal(D("Origin", "null", "X-Paddock", "1"), true, P) != null);
            DeckSecret.Forget();
            Check("irdash restarted: the secret is read back from dash\\deck-secret.txt", DeckSecret.Active() == S);
            // the same first request from the deck's real browser, which does not send Origin null (2026-11-15): the secret comes into force all the same
            const string S2 = "fedcba9876543210fedcba9876543210";
            File.Delete(Path.Combine(sd, "deck-secret.txt")); File.WriteAllText(Path.Combine(sd, "deck-secret-new.txt"), S2); DeckSecret.Forget(); Log.Lines.Clear();
            Check("a new add-on's first request from a non-null origin (its secret) -> ok, in force from now on, and the log says what its browser sends (once an hour)",
                Gate.HeaderRefusal(D("Host", H, "Origin", "http://localhost:12345", "Sec-Fetch-Site", "same-site", "X-Paddock", S2), true, P) == null && DeckSecret.Active() == S2
                && Gate.HeaderRefusal(D("Host", H, "Origin", "http://localhost:12345", "Sec-Fetch-Site", "same-site", "X-Paddock", S2), true, P) == null
                && Log.Lines.FindAll(l => l.Contains("the Stream Deck add-on's requests carry origin=http://localhost:12345 site=same-site") && l.Contains("paddock=secret")).Count == 1);
            Check("... and a wrong value from that origin is refused", Gate.HeaderRefusal(D("Host", H, "Origin", "http://localhost:12345", "Sec-Fetch-Site", "same-site", "X-Paddock", S), true, P) != null);
            RigState.Clock = null;
            try { Directory.Delete(sd, true); } catch { }
            DeckSecret.Dir = Path.Combine(sd, "none"); DeckSecret.Forget();

            Console.WriteLine("6c. the phone listener's adapters");
            Check("the Wi-Fi with the default route: yes", Gate.PhoneAdapter("Wi-Fi", "Intel(R) Wi-Fi 6E AX211 160MHz", true, true));
            Check("a full-tunnel VPN that took the default route: no (the Wi-Fi with its gateway still listens)", !Gate.PhoneAdapter("NordLynx", "NordLynx Tunnel", true, false) && Gate.PhoneAdapter("Wi-Fi", "Intel(R) Wi-Fi", false, true));
            Check("no default route known: an Ethernet adapter with a gateway still listens", Gate.PhoneAdapter("Ethernet", "Realtek PCIe 2.5GbE Family Controller", false, true));
            Check("Hyper-V, WSL, VMware, VirtualBox, TAP and other VPN adapters: no", !Gate.PhoneAdapter("vEthernet (WSL)", "Hyper-V Virtual Ethernet Adapter", false, true) && !Gate.PhoneAdapter("VMware Network Adapter VMnet8", "VMware Virtual Ethernet Adapter", false, true) && !Gate.PhoneAdapter("Ethernet 3", "TAP-Windows Adapter V9", false, true) && !Gate.PhoneAdapter("Ethernet 4", "Cisco AnyConnect Secure Mobility Client Virtual Miniport Adapter", false, true) && !Gate.PhoneAdapter("VirtualBox Host-Only Network", "VirtualBox Host-Only Ethernet Adapter", false, false));
            Check("an adapter with no gateway and no default route (a cable to nothing): no", !Gate.PhoneAdapter("Ethernet 2", "Intel(R) Ethernet", false, false));

            Console.WriteLine("7. from the LAN: the phone app's own routes only (an allow-list)");
            string[] phoneOk = { "/phone/", "/phone/app.js", "/phone/state", "/phone/pair", "/phone/revoke", "/api/do", "/api/rec/for", "/api/rec/save", "/sound", "/mydrive", "/overlays", "/replay", "/sessions", "/debrief", "/vault", "/vault/list", "/vault/video", "/vault/thumb", "/analysis/session", "/share/make", "/share/video", "/rig/state" };
            string[] phoneNo = { "/phone/qr", "/api/guest/do", "/api/guest/draft", "/api/watch/open", "/api/test/frame", "/perf/status", "/perf/scan", "/vault/edit", "/vault/delete", "/api/rec/delete", "/api/rec/backfill", "/analysis/pro/save", "/share/open", "/api/doctor/run", "/api/open", "/api/keymsg", "/v2/index.html", "/deck/state", "/stream" };
            bool allOk = true; foreach (string p in phoneOk) if (!Gate.PhonePath(p)) { allOk = false; Console.WriteLine("        not allowed but should be: " + p); }
            bool allNo = true; foreach (string p in phoneNo) if (Gate.PhonePath(p)) { allNo = false; Console.WriteLine("        allowed but should not be: " + p); }
            Check("every route the phone page uses is allowed (" + phoneOk.Length + ")", allOk);
            Check("everything else is not (" + phoneNo.Length + " checked, incl. /api/guest/*, /perf/*, /api/watch/open, the test hooks)", allNo);

            Console.WriteLine(pass + " passed, " + fail + " failed.");
            return fail == 0 ? 0 : 1;
        }

        // ---------------- the pretend irdash for the browser ----------------
        static string logFile;
        static void Note(string s) { lock (typeof(GuardsUnit)) File.AppendAllText(logFile, s + "\r\n"); }

        static int Serve(string dir, int seconds)
        {
            foreach (int port in new[] { 8299, 8298 })
            {
                TcpListener l = new TcpListener(IPAddress.Loopback, port); l.Start();
                int p = port;
                Thread t = new Thread(delegate () { while (true) { TcpClient c; try { c = l.AcceptTcpClient(); } catch { return; } new Thread(delegate () { Handle(c, dir, p); }) { IsBackground = true }.Start(); } });
                t.IsBackground = true; t.Start();
            }
            Note("ready");
            Thread.Sleep(seconds * 1000);
            return 0;
        }

        static void Handle(TcpClient c, string dir, int port)
        {
            using (c)
            {
                try
                {
                    NetworkStream s = c.GetStream(); s.ReadTimeout = 5000;
                    StringBuilder head = new StringBuilder(); int last4 = 0;
                    while (head.Length < 16384) { int b = s.ReadByte(); if (b < 0) return; head.Append((char)b); last4 = (last4 << 8) | b; if (last4 == 0x0D0A0D0A) break; }
                    string[] lines = head.ToString().Split(new[] { "\r\n" }, StringSplitOptions.None);
                    string[] req = lines[0].Split(' '); if (req.Length < 2) return;
                    var hdr = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
                    for (int i = 1; i < lines.Length; i++) { int k = lines[i].IndexOf(':'); if (k > 0) hdr[lines[i].Substring(0, k).Trim()] = lines[i].Substring(k + 1).Trim(); }
                    string method = req[0], target = req[1], path = target, query = "";
                    int q = target.IndexOf('?'); if (q >= 0) { path = target.Substring(0, q); query = target.Substring(q + 1); }
                    string origin; hdr.TryGetValue("Origin", out origin); string site; hdr.TryGetValue("Sec-Fetch-Site", out site);
                    DeckSecret.Forget();      // the test writes dash\deck-secret.txt between browser runs
                    if (method == "OPTIONS")
                    {
                        bool ok = Gate.PreflightOk(hdr, 8299);
                        Note("OPTIONS " + target + " origin=" + origin + " -> " + (ok ? 204 : 403));
                        Send(s, ok ? 204 : 403, "text/plain", "", ok ? Gate.PreflightHeaders(hdr) : "");
                        return;
                    }
                    if (path == "/api/do")
                    {
                        string why = Gate.ChangesState(method, path) ? Gate.HeaderRefusal(hdr, true, 8299) : null;
                        int code = why == null ? 200 : 403;
                        Note("GET " + query + " origin=" + origin + " site=" + site + " paddock=" + (hdr.ContainsKey("X-Paddock") ? hdr["X-Paddock"] : "") + " -> " + code);
                        Send(s, code, "text/plain", code == 200 ? "ok" : "refused: " + why, "Access-Control-Allow-Origin: *\r\n");
                        return;
                    }
                    string f = Path.Combine(dir, path.TrimStart('/'));
                    if (path.EndsWith(".html") && File.Exists(f)) { Send(s, 200, "text/html; charset=utf-8", File.ReadAllText(f), ""); return; }
                    Send(s, 404, "text/plain", "not found", "");
                }
                catch { }
            }
        }
        static void Send(NetworkStream s, int code, string type, string body, string extra)
        {
            byte[] b = Encoding.UTF8.GetBytes(body);
            byte[] h = Encoding.ASCII.GetBytes("HTTP/1.1 " + code + " X\r\nContent-Type: " + type + "\r\nContent-Length: " + b.Length + "\r\nCache-Control: no-store\r\nConnection: close\r\n" + extra + "\r\n");
            s.Write(h, 0, h.Length); if (b.Length > 0) s.Write(b, 0, b.Length); s.Flush();
        }

        static int Main(string[] args)
        {
            if (args.Length >= 1 && args[0] == "keys") { foreach (string k in Gate.PhoneSessionKeyList) Console.WriteLine(k); return 0; }
            if (args.Length >= 4 && args[0] == "serve") { logFile = args[3]; DeckSecret.Dir = args[1]; return Serve(args[1], int.Parse(args[2])); }
            return Unit();
        }
    }
}
