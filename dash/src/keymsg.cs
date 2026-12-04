// The one-line "what that deck key just did" message on the top screen (dash\www\v2\keymsg.js).
// irdeck (the exe behind every Stream Deck key) sends GET /api/keymsg?key=<deck key id>&text=<plain words>&kind=ok|wait|no after each
// press; the page polls GET /keymsg every 400 ms and shows a new seq for 4 s (a refusal, kind=no, in red for 8 s: showMs). Only the last message is kept, in memory only.
// Nothing here touches iRacing, so it is safe while Peter drives. The write route answers this PC only (the phone never writes it).
using System;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace IRDash
{
    static class KeyMsg
    {
        static readonly object gate = new object();
        static long seq;
        static string key = "", text = "", kind = "ok";
        static int showMs = ShowMs;
        static long atMs;   // unix ms (UTC) of the last message
        static DateTime atUtc = DateTime.MinValue;
        public static Action Changed;   // set by the server (W0-5 state push); this file still compiles on its own (tests\keymsg-test.ps1)

        // Returns the sanitized text kept (empty = nothing to show, the route answers 400).
        public static string Set(string k, string t, string kd) { return Set(k, t, kd, 0); }
        // ms (S2): the key asks how long its line stays (1-20 s; RESTART's RESTARTING / GETTING IN stay until the next line); 0 = ShowMsFor
        public static string Set(string k, string t, string kd, int ms)
        {
            k = k ?? ""; t = t ?? ""; kd = (kd ?? "").ToLowerInvariant();
            if (!Regex.IsMatch(k, "^[a-z0-9_-]{1,40}$")) k = "";
            if (kd != "ok" && kd != "wait" && kd != "no") kd = "ok";
            // plain words only: control characters and angle brackets out, runs of spaces folded, 80 characters at most
            StringBuilder sb = new StringBuilder(t.Length);
            foreach (char c in t)
            {
                if (c < 32 || c == 127 || c == '<' || c == '>') { sb.Append(' '); continue; }
                sb.Append(c);
            }
            string clean = Regex.Replace(sb.ToString(), "\\s+", " ").Trim();
            if (clean.Length > 80) clean = clean.Substring(0, 80).TrimEnd();
            if (clean.Length == 0) return "";
            lock (gate)
            {
                seq++; key = k; text = clean; kind = kd; showMs = ms >= 1000 && ms <= 20000 ? ms : ShowMsFor(kd);
                atUtc = DateTime.UtcNow;
                atMs = (long)(atUtc - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
            }
            Action changed = Changed; if (changed != null) changed();   // W0-5: irdash pushes it to the top screen now (StateBuilder), not at the next look
            return clean;
        }

        // How long the top screen shows a message: a refusal ("no", red) 8 s, so Peter can read why from the wheel; the rest 4 s.
        // D1 (2026-12-02): RESTART refused while he typed in another window and he never saw why.
        public const int ShowMs = 4000, NoShowMs = 8000;
        public static int ShowMsFor(string kd) { return kd == "no" ? NoShowMs : ShowMs; }

        // {seq, key, text, kind, at (unix ms), ageMs, showMs}: ageMs lets the page ignore an old message without trusting its own clock
        public static string Current()
        {
            lock (gate)
            {
                long age = seq == 0 ? 0 : (long)(DateTime.UtcNow - atUtc).TotalMilliseconds;
                return "{\"seq\":" + seq.ToString(CultureInfo.InvariantCulture) + ",\"key\":" + IRDash.Json.Str(key) + ",\"text\":" + IRDash.Json.Str(text) +
                       ",\"kind\":" + IRDash.Json.Str(kind) + ",\"at\":" + atMs.ToString(CultureInfo.InvariantCulture) + ",\"ageMs\":" + age.ToString(CultureInfo.InvariantCulture) +
                       ",\"showMs\":" + showMs.ToString(CultureInfo.InvariantCulture) + "}";
            }
        }
    }
}
