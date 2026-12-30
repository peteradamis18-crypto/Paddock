// TALK (W13-V1, docs/rework/1000x/PLAN.md section 18): one deck key; Peter speaks, the top screen shows what Paddock heard and will
// do, and it does it through the same /api/do presses the deck keys send (so every guard applies). Nothing to type, nothing to pick.
//   /api/do?c=talk&a=toggle   start listening; while listening: stop and send (10 s at most); while thinking or in the 3 s window: cancel
//   /api/do?c=talk&a=cancel   stop whatever is going on (nothing heard is sent, nothing planned is done, Windows' voice stops)
// W14-A (PLAN section 20): nothing moves until the 3 s window ends (a DRIVE's car, track and layout picks go with its START); a cancel
//   stops the speech; while a session is on, drive / restart_race / again answer NOT NOW · SESSION ON and press nothing (getout,
//   volume and spotter are the in-car keys and still work); a capture whose peak is under 2 % is silence or noise and sends nothing.
// W15-C (PLAN section 21): share, highlights and watch of the last race (the first item of /api/library's races, read in-process
//   through Library.Json, the route's own method): raceshare <id>, raceshare <id>:h and racewatch <id> after the same 3 s window and
//   session guard as drive; share and highlights need YouTube signed in (the RACES tile's youtube.signedIn), else VOICE · NOT SIGNED IN;
//   no race in the list = DIDN'T CATCH THAT.
//   /api/do?c=talk&a=status   the state, changes nothing
//   every answer: {"ok":bool,"say":"<the top-screen words, empty = nothing new>","voice":{the /api/voice object}}; 409 = refused
//   (VOICE · KEY NEEDED, VOICE · OFF), 400 = an argument it does not know
//   GET /api/voice  {"state":"off|ready|key|listening|thinking|confirm|done|failed","heard":"...","plan":"...","say":"...","provider":"openai|gemini|none|off","hint":"TRY · PRACTICE AT <TRACK> IN THE <CAR>"}
// ini (dash\irdash.ini): voice=on|off (default on), voice_key= (sk-... = OpenAI, AIza... = Gemini; empty: dash\voice.key, else KEY NEEDED),
//   voice_model= (default gpt-4o-mini-audio-preview / gemini-2.5-flash), voice_speak=1|0 (default 1: Windows' own voice says it back).
//   Test seams, only with PADDOCK_TEST=1: voice_capture=file:<wav> (no ffmpeg), voice_url=<pretend backend>; the dispatcher then logs
//   "voice: would do ..." and presses nothing, and Windows' voice only records what it would say or cancel (Voice.Spoken).
//   W19-A seams: voice_devices= (ffmpeg's device list: file:<stderr>, none, fail, or names split by |), voice_capture_ms= (the
//   pretend mic's delay before audio) and voice_capture_hold= (how long it keeps "recording"); test mode never records a real mic.
// W19-A (PLAN section 25, findings-pass-16 section 4): the mic is found at press time from ffmpeg's own dshow list (the RIG MIC
//   setting's best match, else the first device; logged), STARTING until the wav grows past its header, then LISTENING and the start
//   tone; nothing in 1.5 s = VOICE · NO MIC; a press under 100 ms of audio = DIDN'T CATCH THAT; under 2 % peak = TOO QUIET; the
//   provider's error code picks KEY WRONG / NO CREDIT / BUSY · TRY AGAIN / MODEL · NO ACCESS / NO ANSWER; no layout said = the
//   layout of his last drive at that track.
// W22-B (PLAN section 28): /api/do?c=talk&a=testmic opens the picked mic for 2 s and answers MIC OK · 34 % / MIC · TOO QUIET · 1 % /
//   VOICE · NO MIC / VOICE · NO RECORDER / NOT NOW · SESSION ON / BUSY · TRY AGAIN; no model is asked, no key is needed, TALK is untouched.
// W25-A (PLAN section 31): KEY NEEDED also opens RIG; a new press silences the last say; in the car nothing is spoken but an ok earcon
//   (880 then 1100 Hz) or a low no earcon (330 Hz) plays; failure words end in the next step (NO MIC · PLUG ONE IN / CHECK HEADSET,
//   KEY WRONG · PASTE AGAIN, NO CREDIT · TOP UP, TOO QUIET · SPEAK UP, NO ANSWER · TRY AGAIN); the request times out at 12 s; a HEAD to
//   the provider warms the connection while he talks; voice_say_voice= picks the SAPI voice; the log line carries the token usage;
//   dash\voice.key wins over voice_key=; the wav is named per press; failed and done fade to ready after 30 s.
//   Test seams: voice_incar=1 (pretend in the car). Voice.RecStarts, Voice.DecayMs, Voice.ApplySynth (a fake synthesizer).
// W25-B (PLAN section 31) PROMPT V3, what he can say. The prompt is the rules, then his lists, then the audio (prefix caching).
//   Names: the model's car and track are matched exactly, in any case, by Short name, then by a unique part ("GR86", "Road America");
//   two names that fit stay unknown and the words ask WHICH · A · B. A car or track he did not say comes from his newest drive.
//   drive {kind, car, track, layout, ailevel}  3 s window (a car, track and layout pick, the AI level, then START); "AI at 70" is the
//        ailevel route's number press (skill range 65 to 75); a level the route cannot take shows LEVEL NOT SET (an arg it does not know,
//        ARG · NOT SET) and the drive still goes
//   last          "the usual": his newest car, track and layout, DRIVE · <car> · <track>, 3 s window
//   again, share, highlights   3 s window; quit (QUIT TO MENU) and restart_race keep it too
//   getout, watch, show, volume, spotter   at once
//   replay (rpback10), pause, fuel, tires, repair, clearpit, thanks, skip (the deck keys' own exes through /api/do?c=key), overlays and
//        friends (state on|off)   at once; pause and the pit keys only in a session (NOT IN A SESSION)
//   restart_race  in a session when the car is not moving (the RESTART key's own rule); NOT WHILE DRIVING while it moves
//   W47-B: restart_race, skip, pause and friends in an official race: NOT IN AN OFFICIAL RACE (failed), the say names it, nothing pressed
//   unknown       DIDN'T CATCH THAT · his words; the say is a reprompt from his lists ("Try: practice at Road America.")
//   The lists text is cut to the tracks he drives most when it passes 2000 tokens (4 characters a token).
// The key is never logged, never answered, never in a request body. One request per press, no retries, the wav deleted after it.
// System.Speech is loaded by name (dash\build.ps1 references it too): the test harnesses that compile every dash\src file need no extra reference.
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace IRDash
{
    // The pure part: the prompt, the request bodies, the JSON reader and the plan. No files, no network, no irdash state.
    static class VoiceCore
    {
        public const string OpenAiModel = "gpt-4o-mini-audio-preview", GeminiModel = "gemini-2.5-flash", OpenRouterModel = "google/gemini-2.5-flash";
        public const string OpenAiUrl = "https://api.openai.com/v1/chat/completions";
        public const string OpenRouterUrl = "https://openrouter.ai/api/v1/chat/completions";
        public const string GeminiBase = "https://generativelanguage.googleapis.com/v1beta/models";
        public static readonly string[] Pages = { "home", "races", "review", "rig" };
        public static readonly string[] Kinds = { "practice", "race", "ai race" };

        public static string ProviderOf(string key)
        {
            key = (key ?? "").Trim();
            if (key.Length == 0) return "none";
            if (key.StartsWith("AIza", StringComparison.Ordinal)) return "gemini";
            if (key.StartsWith("sk-or-", StringComparison.Ordinal)) return "openrouter";
            return "openai";
        }

        // ---- a small tolerant JSON reader: objects -> Dictionary, arrays -> List, strings, doubles, bools, null ----
        public static object Parse(string s)
        {
            if (s == null) return null;
            int i = 0;
            try { object v = Value(s, ref i); return v; } catch { return null; }
        }
        static void Ws(string s, ref int i) { while (i < s.Length && char.IsWhiteSpace(s[i])) i++; }
        static object Value(string s, ref int i)
        {
            Ws(s, ref i);
            if (i >= s.Length) throw new FormatException("end");
            char c = s[i];
            if (c == '{')
            {
                Dictionary<string, object> o = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase); i++;
                Ws(s, ref i); if (i < s.Length && s[i] == '}') { i++; return o; }
                while (true)
                {
                    Ws(s, ref i); string k = Str(s, ref i); Ws(s, ref i);
                    if (i >= s.Length || s[i] != ':') throw new FormatException(":"); i++;
                    o[k] = Value(s, ref i); Ws(s, ref i);
                    if (i < s.Length && s[i] == ',') { i++; continue; }
                    if (i < s.Length && s[i] == '}') { i++; return o; }
                    throw new FormatException("}");
                }
            }
            if (c == '[')
            {
                List<object> a = new List<object>(); i++;
                Ws(s, ref i); if (i < s.Length && s[i] == ']') { i++; return a; }
                while (true)
                {
                    a.Add(Value(s, ref i)); Ws(s, ref i);
                    if (i < s.Length && s[i] == ',') { i++; continue; }
                    if (i < s.Length && s[i] == ']') { i++; return a; }
                    throw new FormatException("]");
                }
            }
            if (c == '"') return Str(s, ref i);
            if (string.CompareOrdinal(s, i, "true", 0, 4) == 0) { i += 4; return true; }
            if (string.CompareOrdinal(s, i, "false", 0, 5) == 0) { i += 5; return false; }
            if (string.CompareOrdinal(s, i, "null", 0, 4) == 0) { i += 4; return null; }
            int st = i;
            while (i < s.Length && "+-0123456789.eE".IndexOf(s[i]) >= 0) i++;
            if (i == st) throw new FormatException("value");
            return double.Parse(s.Substring(st, i - st), NumberStyles.Float, CultureInfo.InvariantCulture);
        }
        static string Str(string s, ref int i)
        {
            if (i >= s.Length || s[i] != '"') throw new FormatException("string");
            i++;
            StringBuilder sb = new StringBuilder();
            while (i < s.Length)
            {
                char c = s[i++];
                if (c == '"') return sb.ToString();
                if (c != '\\') { sb.Append(c); continue; }
                if (i >= s.Length) break;
                char e = s[i++];
                switch (e)
                {
                    case 'n': sb.Append('\n'); break;
                    case 'r': sb.Append('\r'); break;
                    case 't': sb.Append('\t'); break;
                    case 'b': sb.Append('\b'); break;
                    case 'f': sb.Append('\f'); break;
                    case 'u': sb.Append((char)int.Parse(s.Substring(i, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture)); i += 4; break;
                    default: sb.Append(e); break;
                }
            }
            throw new FormatException("unterminated");
        }
        public static object Get(object o, string path)
        {
            // "choices.0.message.content": dots walk objects and list indexes
            foreach (string p in path.Split('.'))
            {
                if (o == null) return null;
                Dictionary<string, object> d = o as Dictionary<string, object>;
                List<object> l = o as List<object>;
                int n;
                if (d != null) { object v; o = d.TryGetValue(p, out v) ? v : null; }
                else if (l != null && int.TryParse(p, NumberStyles.Integer, CultureInfo.InvariantCulture, out n)) o = n >= 0 && n < l.Count ? l[n] : null;
                else return null;
            }
            return o;
        }
        public static string S(object o, string path) { object v = Get(o, path); return v == null ? "" : Convert.ToString(v, CultureInfo.InvariantCulture); }

        // JSON string by hand (irdash's Json_.S does the same; this part compiles on its own)
        public static string Q(string s)
        {
            StringBuilder sb = new StringBuilder((s ?? "").Length + 2).Append('"');
            foreach (char c in s ?? "")
            {
                if (c == '"') sb.Append("\\\""); else if (c == '\\') sb.Append("\\\\");
                else if (c == '\n') sb.Append("\\n"); else if (c == '\r') sb.Append("\\r"); else if (c == '\t') sb.Append("\\t");
                else if (c < 0x20) sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                else sb.Append(c);
            }
            return sb.Append('"').ToString();
        }

        // ---- what he can say, from MY DRIVE's lists (/mydrive/lists: cars[].name, tracks[].name + layouts) ----
        public sealed class Lists
        {
            public List<string> Cars = new List<string>(), Tracks = new List<string>();
            public Dictionary<string, List<string>> Layouts = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
            public Dictionary<string, string> Short = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            // W19-A: the layout of his newest drive at each track, any car (MY DRIVE's recent: track, layout, last)
            public Dictionary<string, string> LastLayout = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            // W25-B: his drives, newest first: { car, track, layout } (the `last` intent takes the first)
            public List<string[]> Recent = new List<string[]>();
            // W25-B: how often he drove each track (MY DRIVE's count), so a long list can be cut to the ones he uses
            public Dictionary<string, int> TrackCount = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        }
        public static Lists ReadLists(string json)
        {
            Lists r = new Lists();
            object o = Parse(json);
            List<object> recent = Get(o, "recent") as List<object>;
            Dictionary<string, string> lastAt = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            List<string[]> drives = new List<string[]>();     // { when, car, track, layout }
            if (recent != null) foreach (object x in recent)
                {
                    string tr = S(x, "track").Trim(), lay = S(x, "layout").Trim(), when = S(x, "last");
                    string seen;
                    if (S(x, "car").Trim().Length > 0 && tr.Length > 0) drives.Add(new[] { when, S(x, "car").Trim(), tr, lay });
                    if (tr.Length == 0 || lay.Length == 0) continue;
                    if (lastAt.TryGetValue(tr, out seen) && string.CompareOrdinal(seen, when) >= 0) continue;     // ISO times sort as text
                    lastAt[tr] = when; r.LastLayout[tr] = lay;
                }
            drives.Sort(delegate (string[] x, string[] y) { return string.CompareOrdinal(y[0], x[0]); });     // ISO times sort as text; stable enough for ties
            foreach (string[] d in drives) r.Recent.Add(new[] { d[1], d[2], d[3] });
            List<object> cars = Get(o, "cars") as List<object>, tracks = Get(o, "tracks") as List<object>;
            if (cars != null) foreach (object c in cars) { string n = S(c, "name"); if (n.Length > 0 && !r.Cars.Contains(n)) { r.Cars.Add(n); r.Short[n] = S(c, "short"); } }
            if (tracks != null) foreach (object t in tracks)
                {
                    string n = S(t, "name"); if (n.Length == 0 || r.Tracks.Contains(n)) continue;
                    r.Tracks.Add(n); r.Short[n] = S(t, "short");
                    int cnt; if (int.TryParse(S(t, "count"), NumberStyles.Integer, CultureInfo.InvariantCulture, out cnt)) r.TrackCount[n] = cnt;
                    List<string> ls = new List<string>();
                    List<object> lo = Get(t, "layouts") as List<object>;
                    if (lo != null) foreach (object l in lo) { string x = Convert.ToString(l, CultureInfo.InvariantCulture); if (!string.IsNullOrEmpty(x)) ls.Add(x); }
                    r.Layouts[n] = ls;
                }
            return r;
        }

        // Prompt v2 (W14-A): the rules (the same text for both providers, as the system part), then a text part with his lists, then the audio.
        // Three examples: a drive, a page, and a mishear that must answer unknown (an engine-noise "restart" must never restart a live race).
        public const string Rules =
            "You control a sim racing rig by voice. First you get the driver's lists as text, then a short recording of him.\n" +
            "Answer with ONE JSON object and nothing else:\n" +
            "{\"heard\": \"<his words, lowercase>\", \"intent\": \"<one intent>\", \"args\": {...}, \"say\": \"<at most 12 words to say back>\"}\n" +
            "Intents and their args:\n" +
            "drive: {\"kind\": \"practice|race|ai race\", \"car\": \"<car>\", \"track\": \"<track>\", \"layout\": \"<layout or empty>\", \"ailevel\": \"<5 to 120, only when he says an AI level>\"} (start a new drive with this car and track; no kind said = practice; an AI level said = ai race; a car or track he did not say = empty)\n" +
            "last: {} (the usual, same as last time, my last drive: his most recent car and track)\n" +
            "show: {\"page\": \"home|races|review|rig\"} (show that page on the top screen)\n" +
            "getout: {} (leave the car now)\n" +
            "restart_race: {} (restart the race he is in right now, from the grid; not while the car is moving)\n" +
            "again: {} (after a race: start the last race again, same car and track)\n" +
            "volume: {\"dir\": \"up|down\"} (the game's volume)\n" +
            "spotter: {\"dir\": \"up|down|off\"}\n" +
            "share: {} (put the last race on YouTube)\n" +
            "highlights: {} (make and share the last race's highlights on YouTube)\n" +
            "watch: {} (play the last race on the top screen)\n" +
            "replay: {} (iRacing's replay: back 10 seconds)\n" +
            "pause: {} (pause the sim)\n" +
            "fuel: {} (fuel to the finish at the next stop)\n" +
            "tires: {} (tires at the next stop, on or off)\n" +
            "repair: {} (fast repair at the next stop, on or off)\n" +
            "clearpit: {} (clear everything asked for at the next stop)\n" +
            "overlays: {\"state\": \"on|off\"} (the on-screen overlays)\n" +
            "friends: {\"state\": \"on|off\"} (friends mode)\n" +
            "room: {\"scene\": \"race|ignition|showroom|bright|dim|off|toggle\"} (office lights or showroom demo mode)\n" +
            "music: {\"action\": \"play|pause|toggle|next|up|down\"} (office HomePod / Apple Music playback)\n" +
            "theme: {\"name\": \"atelier|silverstone|chrono|monza|classic|next\"} (switch cockpit and room visual theme)\n" +
            "haptics: {\"class\": \"gt|tcr|formula|oval\"} (switch SensitHaptics seat pad profile by car class)\n" +
            "engineer: {\"topic\": \"fuel|gaps|pace|incidents|haptics|status\"} (ask live race engineer for fuel, gaps, pace, incidents, or chair status)\n" +
            "thanks: {} (say thanks in the chat)\n" +
            "skip: {} (skip to the next session)\n" +
            "quit: {} (quit to the menu)\n" +
            "unknown: {} (anything else, or not sure)\n" +
            "Use car, track and layout names exactly as written in his lists, or answer unknown. Never invent a name.\n" +
            "Answer unknown for noise or silence: engine sound, wind, music, breathing, a cough, or no clear words.\n" +
            "The say is the fact or the action in plain words: no Sure, Okay, Got it, Absolutely, Of course, Certainly, No problem; never I or we; no exclamation mark; no question.\n" +
            "Examples:\n" +
            "\"practice at road america in the gr86\" -> {\"heard\": \"practice at road america in the gr86\", \"intent\": \"drive\", \"args\": {\"kind\": \"practice\", \"car\": \"Toyota GR86\", \"track\": \"Road America\", \"layout\": \"\"}, \"say\": \"Road America, GR86, practice. Starting.\"}\n" +
            "\"show me the rig page\" -> {\"heard\": \"show me the rig page\", \"intent\": \"show\", \"args\": {\"page\": \"rig\"}, \"say\": \"Rig.\"}\n" +
            "\"rest art the rice\" (a mishear, not clear) -> {\"heard\": \"rest art the rice\", \"intent\": \"unknown\", \"args\": {}, \"say\": \"\"}\n" +
            "JSON only.";

        // the text part: his lists, the only names he can be answered with
        // W25-B: about 4 characters a token; over MaxListTokens the tracks are cut to the ones he drives most (the cars are never cut)
        public const int MaxListTokens = 2000;
        public static int Tokens(string s) { return ((s ?? "").Length + 3) / 4; }
        public static string ListsText(Lists l) { return ListsText(l, MaxListTokens); }
        public static string ListsText(Lists l, int maxTokens)
        {
            string text = ListsTextOf(l, l.Tracks);
            if (Tokens(text) <= maxTokens) return text;
            List<string> byUse = new List<string>(l.Tracks);
            Dictionary<string, int> at = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            for (int i = 0; i < l.Tracks.Count; i++) at[l.Tracks[i]] = i;
            byUse.Sort(delegate (string x, string y)
            {
                int cx, cy; l.TrackCount.TryGetValue(x, out cx); l.TrackCount.TryGetValue(y, out cy);
                return cx != cy ? cy.CompareTo(cx) : at[x].CompareTo(at[y]);      // most driven first, then the list's own order
            });
            while (byUse.Count > 0)
            {
                byUse.RemoveAt(byUse.Count - 1);
                List<string> keep = new List<string>();
                foreach (string t in l.Tracks) if (byUse.Contains(t)) keep.Add(t);
                text = ListsTextOf(l, keep);
                if (Tokens(text) <= maxTokens) break;
            }
            return text;
        }
        static string ListsTextOf(Lists l, List<string> tracks)
        {
            StringBuilder sb = new StringBuilder(1024);
            sb.Append("His lists (use these names exactly):\n");
            sb.Append("Cars: ").Append(l.Cars.Count == 0 ? "none" : string.Join("; ", l.Cars.ToArray())).Append('\n');
            sb.Append("Tracks (layouts in brackets):");
            if (tracks.Count == 0) sb.Append(" none");
            foreach (string t in tracks)
            {
                List<string> ls; l.Layouts.TryGetValue(t, out ls);
                sb.Append("\n- ").Append(t);
                if (ls != null && ls.Count > 0) sb.Append(" (").Append(string.Join("; ", ls.ToArray())).Append(')');
            }
            sb.Append("\nThe recording follows.");
            return sb.ToString();
        }

        // OpenAI chat completions: the rules as system, then his lists as a text part and the audio as an input_audio part
        // (the key goes in the Authorization header, never here)
        public static string OpenAiBody(string model, string rules, string lists, string b64)
        {
            return "{\"model\":" + Q(model) + ",\"modalities\":[\"text\"],\"temperature\":0,\"max_tokens\":500,\"reasoning\":{\"effort\":\"none\"},\"messages\":[" +
                   "{\"role\":\"system\",\"content\":" + Q(rules) + "}," +
                   "{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":" + Q(lists) + "},{\"type\":\"input_audio\",\"input_audio\":{\"data\":" + Q(b64) + ",\"format\":\"wav\"}}]}]}";
        }
        // Gemini generateContent: the same rules and text part, the audio inline (the key goes in the x-goog-api-key header);
        // no thinking, so 200 tokens are all answer
        public static string GeminiBody(string rules, string lists, string b64)
        {
            return "{\"system_instruction\":{\"parts\":[{\"text\":" + Q(rules) + "}]}," +
                   "\"contents\":[{\"role\":\"user\",\"parts\":[{\"text\":" + Q(lists) + "},{\"inline_data\":{\"mime_type\":\"audio/wav\",\"data\":" + Q(b64) + "}}]}]," +
                   "\"generationConfig\":{\"temperature\":0,\"maxOutputTokens\":200,\"responseMimeType\":\"application/json\",\"thinkingConfig\":{\"thinkingBudget\":0}}}";
        }

        // ---- the mic (W14-A): press to start, press to stop, 10 s at most; no silence rule (it never fires in a loud room) ----
        public const int MaxListenSec = 10;
        public const double SilenceFloorPct = 2.0;      // a capture whose loudest sample is under 2 % of full scale is silence or noise: nothing is sent
        public static string FfmpegArgs(string mic, string wav)
        {
            // W22-A: -audio_buffer_size 50 (a dshow input option, ms: before -i) and -flush_packets 1 (output) make the wav grow as soon as
            // dshow delivers, instead of after a 32 KB write buffer (about 1 s): the LISTENING signal is the file growing
            return "-hide_banner -nostats -f dshow -audio_buffer_size 50 -i audio=\"" + (mic ?? "").Replace("\"", "") + "\" -t " + MaxListenSec.ToString(CultureInfo.InvariantCulture) +
                   " -ac 1 -ar 16000 -flush_packets 1 -y \"" + wav + "\"";
        }
        // the loudest 16-bit sample of a wav as a percentage of full scale; -1 = not a 16-bit PCM wav it can read (then it is sent as is)
        public static double PeakPercent(byte[] w) { return PeakPercent(w, 0); }
        // W25-A: skipMs of audio at the start are not counted: the start beep plays after the wav began growing and, through open
        // speakers, lands in the capture; it must not lift a silent press over the floor (the sent audio is unchanged). A clip shorter
        // than the skip has nothing left to measure: 0.
        public const int BeepSkipMs = 300;
        public static double PeakPercent(byte[] w, int skipMs)
        {
            try
            {
                if (w == null || w.Length < 12 || Encoding.ASCII.GetString(w, 0, 4) != "RIFF" || Encoding.ASCII.GetString(w, 8, 4) != "WAVE") return -1;
                int bits = 0, at = 12, rate = 16000, chans = 1;
                while (at + 8 <= w.Length)
                {
                    string id = Encoding.ASCII.GetString(w, at, 4);
                    long size = BitConverter.ToUInt32(w, at + 4);
                    int start = at + 8;
                    if (id == "fmt " && start + 16 <= w.Length) { bits = BitConverter.ToInt16(w, start + 14); rate = BitConverter.ToInt32(w, start + 4); chans = BitConverter.ToInt16(w, start + 2); }
                    if (id == "data")
                    {
                        if (bits != 16) return -1;
                        long end = Math.Min(w.Length, start + size);     // a wav cut short (ffmpeg stopped hard) still has its samples
                        int peak = 0;
                        long from = start + (long)Math.Max(1, chans) * 2 * ((long)Math.Max(0, rate) * Math.Max(0, skipMs) / 1000);
                        for (long i = from; i + 1 < end; i += 2)
                        {
                            int v = BitConverter.ToInt16(w, (int)i); if (v < 0) v = -v;
                            if (v > peak) peak = v;
                        }
                        return peak * 100.0 / 32768.0;
                    }
                    long next = start + size + (size & 1);
                    if (next > int.MaxValue) return -1;
                    at = (int)next;
                }
            }
            catch { }
            return -1;
        }
        public static string PeakWords(double pct) { return pct < 0 ? "peak ?" : "peak " + Math.Round(pct).ToString("0", CultureInfo.InvariantCulture) + " %"; }

        // ---- the mic at press time (W19-A): ffmpeg's own dshow list, so the name is one ffmpeg can open ----
        public const int WavHeader = 44;                // a wav that has grown past this holds audio: the mic is open
        public const int MinAudioBytes = 3200;          // 100 ms of 16 kHz mono 16-bit: less is a press too short to hear
        public const int StartWaitMs = 1500;            // no audio this long after the press: the mic did not open (NO MIC)
        public const int ListCapMs = 1500;              // W22-A: the device listing is cut off after this; what came is used
        // W22-A: STARTING stays up for the longest listing plus the open time plus a margin (and Capture shows it again if the listing was slow)
        public const int StartingMs = ListCapMs + StartWaitMs + 500;
        // the last lines of a capture's stderr for the NO MIC log: the last three non-empty, each cut to 160 characters, joined by " | "
        public static string StderrTail(List<string> lines)
        {
            if (lines == null) return "";
            List<string> keep = new List<string>();
            for (int i = lines.Count - 1; i >= 0 && keep.Count < 3; i--)
            {
                string t = (lines[i] ?? "").Trim();
                if (t.Length == 0) continue;
                if (t.Length > 160) t = t.Substring(0, 160);
                keep.Insert(0, t);
            }
            return string.Join(" | ", keep.ToArray());
        }
        public const string ListDevicesArgs = "-hide_banner -list_devices true -f dshow -i dummy";
        // the capture devices out of ffmpeg's stderr: new ffmpeg prints [dshow @ x] "Name" (audio), old ffmpeg a "DirectShow audio
        // devices" heading with one "Name" per line; the Alternative name lines (@device_...) are skipped
        public static List<string> ParseDevices(string stderr)
        {
            List<string> r = new List<string>();
            bool audioPart = false;
            foreach (string raw in (stderr ?? "").Split('\n'))
            {
                string l = raw.TrimEnd('\r');
                if (l.IndexOf("DirectShow audio devices", StringComparison.OrdinalIgnoreCase) >= 0) { audioPart = true; continue; }
                if (l.IndexOf("DirectShow video devices", StringComparison.OrdinalIgnoreCase) >= 0) { audioPart = false; continue; }
                if (l.IndexOf("Alternative name", StringComparison.OrdinalIgnoreCase) >= 0) continue;
                int q1 = l.IndexOf('"'), q2 = q1 >= 0 ? l.IndexOf('"', q1 + 1) : -1;
                if (q2 <= q1) continue;
                string name = l.Substring(q1 + 1, q2 - q1 - 1).Trim(), tail = l.Substring(q2 + 1).Trim();
                bool audio = tail.Length > 0 ? tail.StartsWith("(") && tail.IndexOf("audio", StringComparison.OrdinalIgnoreCase) >= 0 : audioPart;
                if (audio && name.Length > 0 && !name.StartsWith("@device", StringComparison.OrdinalIgnoreCase) && !r.Contains(name)) r.Add(name);
            }
            return r;
        }
        // the MIC setting's best match: the same name, then the same name in any case, then one name inside the other (dshow cuts long
        // names to 31 characters), else the first capture device; null = no device at all
        public static string PickMic(List<string> devices, string want)
        {
            if (devices == null || devices.Count == 0) return null;
            want = (want ?? "").Trim();
            if (want.Length > 0)
            {
                foreach (string d in devices) if (d == want) return d;
                foreach (string d in devices) if (string.Equals(d, want, StringComparison.OrdinalIgnoreCase)) return d;
                foreach (string d in devices) if (d.IndexOf(want, StringComparison.OrdinalIgnoreCase) >= 0 || want.IndexOf(d, StringComparison.OrdinalIgnoreCase) >= 0) return d;
            }
            return devices[0];
        }

        // W22-A: did the pick come from the setting (true) or is it the first-device fallback (false; also when no MIC setting is made)
        public static bool MicMatched(List<string> devices, string want, string picked)
        {
            want = (want ?? "").Trim();
            if (want.Length == 0 || picked == null) return false;
            return picked == want || string.Equals(picked, want, StringComparison.OrdinalIgnoreCase) ||
                   picked.IndexOf(want, StringComparison.OrdinalIgnoreCase) >= 0 || want.IndexOf(picked, StringComparison.OrdinalIgnoreCase) >= 0;
        }

        // ---- the words while the mic opens and for a capture that cannot be sent (W19-A) ----
        public const string Starting = "STARTING";
        // W25-A: a failure word ends in the next step (5 words or fewer). NO MIC has two: no device in the listing at all, or one that
        // would not open / gave no audio. The same two words are TEST MIC's.
        public const string NoMicNone = "NO MIC · PLUG ONE IN";
        public const string NoMicHeadset = "NO MIC · CHECK HEADSET";
        public const string NoRecorder = "VOICE · NO RECORDER";
        public const string TooQuiet = "TOO QUIET · SPEAK UP";
        public const string KeyWrong = "KEY WRONG · PASTE AGAIN";
        public const string NoCredit = "NO CREDIT · TOP UP";
        public const string NoAnswer = "NO ANSWER · TRY AGAIN";
        public static bool IsNoMic(string words) { return words == NoMicNone || words == NoMicHeadset; }

        // ---- words for a provider's refusal: the error body's code decides (W19-A), the HTTP status only when it names none ----
        // OpenAI: {"error":{"code":"invalid_api_key"|"insufficient_quota"|"model_not_found"|"rate_limit_exceeded","type":...}};
        // Gemini: {"error":{"code":400,"status":"INVALID_ARGUMENT"|"RESOURCE_EXHAUSTED"|"NOT_FOUND","details":[{"reason":"API_KEY_INVALID"}]}}
        public static string FailWords(int status, string code)
        {
            string c = (code ?? "").ToLowerInvariant();
            if (c == "api_key_invalid" || c == "invalid_api_key") return KeyWrong;
            if (c == "insufficient_quota") return NoCredit;
            if (status == 404 || c == "model_not_found") return "VOICE · MODEL · NO ACCESS";
            if (status == 429 || c == "resource_exhausted" || c == "rate_limit_exceeded") return "VOICE · BUSY · TRY AGAIN";
            if (status == 401 || status == 403) return KeyWrong;
            if (status == 402) return NoCredit;
            return NoAnswer;
        }
        // the one code an error body names (the telling ones first), letters, digits, _ . - only, 40 at most: the only part of a
        // provider's error that is ever logged ("" = none)
        public static string ErrorCode(string body)
        {
            object o = Parse(body);
            List<string> found = new List<string>();
            List<object> det = Get(o, "error.details") as List<object>;
            if (det != null) foreach (object d in det) found.Add(S(d, "reason"));
            string num = S(o, "error.code");
            double dummy;
            if (!double.TryParse(num, NumberStyles.Float, CultureInfo.InvariantCulture, out dummy)) found.Add(num);     // Gemini's code is the HTTP number
            found.Add(S(o, "error.type")); found.Add(S(o, "error.status"));
            foreach (string t in new[] { "API_KEY_INVALID", "invalid_api_key", "insufficient_quota", "model_not_found", "rate_limit_exceeded", "RESOURCE_EXHAUSTED" })
                foreach (string f in found) if (string.Equals(f, t, StringComparison.OrdinalIgnoreCase)) return t;
            foreach (string f in found) { string c = CleanCode(f); if (c.Length > 0) return c; }
            return "";
        }
        static string CleanCode(string s)
        {
            StringBuilder sb = new StringBuilder();
            foreach (char c in s ?? "") if (sb.Length < 40 && ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '.' || c == '-')) sb.Append(c);
            return sb.ToString();
        }

        // ---- the session guard (W14-A): these start or restart a drive; never while a session is on ----
        public const string NotNow = "NOT NOW · SESSION ON";
        // W25-B: restart_race is not here any more: it is allowed in a session (the RESTART key's own rule: only a moving car refuses it,
        // see CarMoving); last is a drive
        public static bool NeedsNoSession(string intent) { return intent == "drive" || intent == "last" || intent == "again" || NeedsRace(intent); }
        // W25-B: the pit keys and PAUSE mean nothing without a session (the key's own rule)
        public const string NotInSession = "NOT IN A SESSION", NotWhileDriving = "NOT WHILE DRIVING";
        public static bool NeedsSession(string intent) { return intent == "pause" || intent == "fuel" || intent == "tires" || intent == "repair" || intent == "clearpit"; }
        // W25-B: the RESTART key waits for a car that is moving (DeckRules.StopWait: in the car and faster than 1 m/s): that is "driving"
        public static bool CarMoving(bool driving, double speed) { return driving && speed > 1.0; }
        // W47-B (findings-pass-38): what irdeck refuses in an official race (RESTART, SKIP, PAUSE, FRIENDS) is refused here first, before
        // "Restarting the race." is said; the words and the say name why
        public const string NotOfficial = "NOT IN AN OFFICIAL RACE", NotOfficialSay = "Not in an official race.";
        public static bool NeedsNotOfficial(string intent) { return intent == "restart_race" || intent == "skip" || intent == "pause" || intent == "friends"; }
        // "friends off" puts his own wheel back, so it is never refused (only friends on is)
        public static bool NeedsNotOfficial(string intent, string log) { return NeedsNotOfficial(intent) && !(intent == "friends" && log == "friends off"); }
        // W15-C: these act on the last race; share and highlights go to YouTube, so they need its sign-in too
        public static bool NeedsRace(string intent) { return intent == "share" || intent == "highlights" || intent == "watch"; }
        public static bool NeedsSignIn(string intent) { return intent == "share" || intent == "highlights"; }
        public const string NotSignedIn = "VOICE · NOT SIGNED IN";
        // W16-D: the press after the 3 s window was refused or failed: say what did not happen (the log line names the answer code)
        public static string PressFailWords(string intent)
        {
            if (intent == "share" || intent == "highlights") return "NOT SHARED";
            if (intent == "watch") return "NOT PLAYED";
            if (intent == "drive" || intent == "last") return "NOT STARTED";
            return "NOT DONE";
        }
        // W32-D: "the last race" is the newest feed entry WITH laps (never a practice without laps, an abandoned start or a blip)
        static object LastRaceItem(object o)
        {
            List<object> l = Get(o, "races") as List<object>;
            if (l == null) return null;
            for (int i = 0; i < l.Count; i++)
            {
                double laps;
                if (double.TryParse(S(l[i], "laps"), NumberStyles.Float, CultureInfo.InvariantCulture, out laps) && laps > 0 && S(l[i], "id").Trim().Length > 0) return l[i];
            }
            return null;
        }
        // the last race and the sign-in out of /api/library's answer: that race's id ("" = no race) and youtube.signedIn (the RACES tile's)
        public static string LastRaceId(string libraryJson, out bool signedIn)
        {
            object o = Parse(libraryJson);
            object si = Get(o, "youtube.signedIn");
            signedIn = si is bool && (bool)si;
            return S(LastRaceItem(o), "id").Trim();
        }
        // W32-D: the checks before the promise: "" = go ahead, else the words; nothing is pressed or said
        public const string NoHighlights = "NO HIGHLIGHTS YET", Waiting = "WAITING", AlreadyOnYouTube = "ALREADY ON YOUTUBE";
        public static string RaceCheck(string libraryJson, string intent)
        {
            object r = LastRaceItem(Parse(libraryJson));
            if (r == null) return "";
            if (intent == "highlights")
            {
                double sec;
                if (!double.TryParse(S(r, "hl.sec"), NumberStyles.Float, CultureInfo.InvariantCulture, out sec) || sec <= 0) return NoHighlights;
                return StateWords(S(r, "hl.state.kind"), S(r, "hl.shareWord"));
            }
            return intent == "share" ? StateWords(S(r, "state.kind"), S(r, "shareWord")) : "";
        }
        // W32-B: a race on its way says the feed's own word (PREPARING, SHARING 42 %, WAITING · 9 AM) when it has one: the card and the voice never differ
        static string StateWords(string kind, string word) { return kind == "queued" || kind == "sharing" ? (word.Trim().Length > 0 ? word.Trim() : Waiting) : kind == "shared" ? AlreadyOnYouTube : ""; }
        // the sim app as the Doctor's apps row shows it (Watch.SimState), or the SDK connected (RigState.SessionOn)
        public static bool SessionOn(string simState, bool sdkSession) { return sdkSession || simState == "live" || simState == "starting" || simState == "loading"; }
        // the model's text out of either provider's answer
        public static string ModelText(string provider, string envelope)
        {
            object o = Parse(envelope);
            return provider == "gemini" ? S(o, "candidates.0.content.parts.0.text") : S(o, "choices.0.message.content");
        }

        // W25-A: the token usage the provider reports, for the log: "tokens 1210+42" (prompt+answer), then " (audio 800)" when the
        // answer splits it out. OpenAI: usage.prompt_tokens / completion_tokens / prompt_tokens_details.audio_tokens; Gemini:
        // usageMetadata.promptTokenCount / candidatesTokenCount / promptTokensDetails[modality AUDIO].tokenCount. "" = none reported.
        public static string Usage(string provider, string envelope)
        {
            object o = Parse(envelope);
            bool gem = provider == "gemini";
            string pin = S(o, gem ? "usageMetadata.promptTokenCount" : "usage.prompt_tokens"), pout = S(o, gem ? "usageMetadata.candidatesTokenCount" : "usage.completion_tokens");
            if (pin.Length == 0 && pout.Length == 0) return "";
            string audio = "";
            if (gem)
            {
                List<object> det = Get(o, "usageMetadata.promptTokensDetails") as List<object>;
                if (det != null) foreach (object d in det) if (string.Equals(S(d, "modality"), "AUDIO", StringComparison.OrdinalIgnoreCase)) audio = S(d, "tokenCount");
            }
            else audio = S(o, "usage.prompt_tokens_details.audio_tokens");
            return "tokens " + (pin.Length > 0 ? pin : "0") + "+" + (pout.Length > 0 ? pout : "0") + (audio.Length > 0 ? " (audio " + audio + ")" : "");
        }

        public sealed class Answer { public string Heard = "", Intent = "unknown", Say = ""; public Dictionary<string, string> Args = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); }
        // Zero AI tell (2026-12-06): the say is spoken back, so a chat opener is cut, "!" becomes ".", and a say that still talks as a person
        // (I, we, your, a question) is replaced by the intent's fixed say (the key table) or by nothing.
        static readonly Regex SayOpener = new Regex(@"^\s*(sure|okay|ok|got it|absolutely|of course|certainly|no problem|alright|all right)\b[\s,.!:;-]*", RegexOptions.IgnoreCase);
        static readonly Regex SayPerson = new Regex(@"\bI\b|\bwe\b|\byour\b|\?", RegexOptions.None);
        public static string CleanSay(string say, string intent)
        {
            string s = (say ?? "").Trim();
            for (int i = 0; i < 3; i++) { Match m = SayOpener.Match(s); if (!m.Success || m.Length == 0) break; s = s.Substring(m.Length); }
            s = s.Replace('!', '.').Trim();
            if (s.Length > 0) s = char.ToUpperInvariant(s[0]) + s.Substring(1);
            if (s.Length > 0 && (SayPerson.IsMatch(s) || Regex.IsMatch(s, @"\b(we|your)\b", RegexOptions.IgnoreCase)))
            {
                s = "";
                foreach (string[] k in KeyIntents) if (k[0] == intent) s = k[4];
            }
            return s;
        }
        // the model may wrap its JSON in a code fence or a sentence: the first { to the last }
        public static Answer ReadAnswer(string text)
        {
            Answer a = new Answer();
            text = text ?? "";
            int b = text.IndexOf('{'), e = text.LastIndexOf('}');
            if (b < 0 || e <= b) return a;
            object o = Parse(text.Substring(b, e - b + 1));
            if (!(o is Dictionary<string, object>)) return a;
            a.Heard = S(o, "heard").Trim();
            string it = S(o, "intent").Trim().ToLowerInvariant().Replace(' ', '_');
            a.Intent = it.Length > 0 ? it : "unknown";
            a.Say = CleanSay(S(o, "say"), a.Intent);
            Dictionary<string, object> args = Get(o, "args") as Dictionary<string, object>;
            if (args != null) foreach (KeyValuePair<string, object> kv in args) a.Args[kv.Key] = kv.Value == null ? "" : Convert.ToString(kv.Value, CultureInfo.InvariantCulture).Trim();
            return a;
        }

        // same hash as MY DRIVE's ids (mydrive.cs Id, irdeck MdId): c = car, t = track, l = track|layout
        public static string Id(char kind, string text)
        {
            uint h = 2166136261u;
            foreach (char c in (text ?? "").ToLowerInvariant()) { h ^= c; h = unchecked(h * 16777619u); }
            return kind + h.ToString("x8", CultureInfo.InvariantCulture);
        }

        // ---- the plan: what the top screen says and which presses it makes ----
        public sealed class Plan
        {
            public string Intent = "unknown", Words = "", Say = "", Log = "", Page = "";
            public string Warn = "";                                           // W25-B: LEVEL NOT SET / ARG · NOT SET (also at the end of Words; the drive still goes)
            public bool Which;                                                 // W25-B: unknown, but Words ask WHICH of two names (shown instead of DIDN'T CATCH THAT)
            public bool Confirm;                                               // true: 3 s on screen (TALK cancels) before Later runs
            public List<string[]> Now = new List<string[]>(), Later = new List<string[]>();   // { c, a } /api/do presses
        }
        // W25-B: the model's name to one of his names, in this order: the exact name, the same in any case, the car or track's Short name,
        // then a name (or Short name) that contains it, when only one does. Two or more that contain it stay unknown and are put in
        // `maybe` (the words then ask WHICH). null = no match. Layouts have no Short name and never ask.
        static string Pick(Lists l, List<string> names, string want, List<string> maybe)
        {
            want = (want ?? "").Trim();
            if (want.Length == 0 || want.ToLowerInvariant() == "unknown") return null;
            foreach (string n in names) if (n == want) return n;
            foreach (string n in names) if (string.Equals(n, want, StringComparison.OrdinalIgnoreCase)) return n;
            foreach (string n in names) { string s; if (l != null && l.Short.TryGetValue(n, out s) && s.Length > 0 && string.Equals(s, want, StringComparison.OrdinalIgnoreCase)) return n; }
            if (want.Length < 3) return null;
            List<string> hit = new List<string>();
            foreach (string n in names)
            {
                string s; bool in1 = n.IndexOf(want, StringComparison.OrdinalIgnoreCase) >= 0;
                if (!in1 && l != null && l.Short.TryGetValue(n, out s) && s.Length > 0) in1 = s.IndexOf(want, StringComparison.OrdinalIgnoreCase) >= 0;
                if (in1) hit.Add(n);
            }
            if (hit.Count == 1) return hit[0];
            if (hit.Count > 1 && maybe != null) { maybe.Clear(); maybe.AddRange(hit); }
            return null;
        }
        // WHICH · SPA · SPA 2023? : the Short names of the first two, or the full names when the Short names are the same
        static string WhichWords(Lists l, List<string> two)
        {
            string a = Short(l, two[0]), b = Short(l, two[1]);
            if (string.Equals(a, b, StringComparison.OrdinalIgnoreCase)) { a = two[0]; b = two[1]; }
            return "WHICH · " + Up(a) + " · " + Up(b) + "?";
        }
        // an arg the plan can use: empty and "unknown" are not said
        static bool Said(string v) { v = (v ?? "").Trim(); return v.Length > 0 && v.ToLowerInvariant() != "unknown"; }
        // W25-B: "AI at 70" -> the ailevel route's own press: a number the route takes (5 to 120: a skill range of 10 around it) or its
        // low / medium / high; anything else is not set
        public const string LevelNotSet = "LEVEL NOT SET", ArgNotSet = "ARG · NOT SET";
        public static bool LevelPress(string v, out string press)
        {
            press = "";
            v = (v ?? "").Trim().ToLowerInvariant();
            if (v == "low" || v == "medium" || v == "high") { press = v; return true; }
            int n;
            if (v.Length > 0 && v.Length <= 3 && int.TryParse(v, NumberStyles.Integer, CultureInfo.InvariantCulture, out n) && n >= 5 && n <= 120) { press = n.ToString(CultureInfo.InvariantCulture); return true; }
            return false;
        }
        static string Up(string s) { return (s ?? "").ToUpperInvariant(); }
        public const string DidntCatch = "DIDN'T CATCH THAT";

        public static Plan MakePlan(Answer a, Lists l) { return MakePlan(a, l, ""); }
        // lastRace: the id of the first race /api/library lists ("" = none: share, highlights and watch are then unknown)
        public static Plan MakePlan(Answer a, Lists l, string lastRace)
        {
            Plan p = new Plan(); p.Say = Words12(a.Say);
            string arg; a.Args.TryGetValue("dir", out arg); arg = (arg ?? "").ToLowerInvariant();
            switch (a.Intent)
            {
                case "drive":
                case "last":
                    {
                        Plan dp = DrivePlan(a, l);
                        if (dp == null) break;
                        return dp;
                    }
                case "show":
                    {
                        string pg = Arg(a, "page").ToLowerInvariant();
                        if (Array.IndexOf(Pages, pg) < 0) break;
                        p.Intent = "show"; p.Page = pg; p.Words = Up(pg); p.Log = "show " + pg;
                        return p;
                    }
                // W25-B: GET OUT is the in-car key: at once (no window), the say names what is happening
                case "getout": p.Intent = "getout"; p.Now.Add(new[] { "key", "get-out" }); p.Words = "GET OUT"; p.Say = "Getting out."; p.Log = "getout"; return p;
                case "restart_race": p.Intent = "restart_race"; p.Confirm = true; p.Later.Add(new[] { "key", "restart-race" }); p.Words = "RESTART"; p.Say = "Restarting the race."; p.Log = "restart_race"; return p;
                case "again": p.Intent = "again"; p.Confirm = true; p.Later.Add(new[] { "airace", "again" }); p.Words = "AGAIN"; p.Log = "again"; return p;
                case "volume":
                    // the MAIN page's VOL keys send exactly these
                    if (arg != "up" && arg != "down") break;
                    p.Intent = "volume"; p.Now.Add(new[] { "sndvol", arg == "up" ? "sim:+5" : "sim:-5" }); p.Words = "VOLUME · " + Up(arg); p.Log = "volume " + arg; return p;
                case "spotter":
                    // SOUND screen's SPOTTER + / - keys, and SPOTTER's mute (a flip, as on the deck)
                    if (arg == "up" || arg == "down") { p.Now.Add(new[] { "sndvol", arg == "up" ? "spotter:+10" : "spotter:-10" }); }
                    else if (arg == "off") p.Now.Add(new[] { "sndmute", "spotter" });
                    else break;
                    p.Intent = "spotter"; p.Words = "SPOTTER · " + Up(arg); p.Log = "spotter " + arg; return p;
                case "share":
                case "highlights":
                case "watch":
                    {
                        // the RACES page's own presses (races.js share, shareHl, watch), after the 3 s window
                        string id = (lastRace ?? "").Trim();
                        if (id.Length == 0) break;
                        p.Intent = a.Intent; p.Confirm = a.Intent != "watch";     // W25-B: watching changes nothing, so it goes at once
                        if (a.Intent == "share") { p.Later.Add(new[] { "raceshare", id }); p.Words = "SHARE · LAST RACE"; p.Say = "Sharing the last race."; }
                        else if (a.Intent == "highlights") { p.Later.Add(new[] { "raceshare", id + ":h" }); p.Words = "HIGHLIGHTS · LAST RACE"; p.Say = "Sharing the highlights."; }
                        else { p.Now.Add(new[] { "racewatch", id }); p.Words = "WATCH · LAST RACE"; p.Say = "Playing the last race."; }
                        p.Log = a.Intent + " " + id;
                        return p;
                    }
                case "overlays":
                case "friends":
                    {
                        // OVERLAYS: ALL OFF (ovalloff) or the race preset (ovpreset race); FRIENDS: the Friends screen's own on / off
                        string st = Arg(a, "state").ToLowerInvariant();
                        if (st != "on" && st != "off") break;
                        p.Intent = a.Intent;
                        if (a.Intent == "overlays") { if (st == "off") p.Now.Add(new[] { "ovalloff", "" }); else p.Now.Add(new[] { "ovpreset", "race" }); p.Say = st == "off" ? "Overlays off." : "Overlays on."; }
                        else { p.Now.Add(new[] { st, "" }); p.Say = st == "off" ? "Friends mode off." : "Friends mode on."; }
                        p.Words = Up(a.Intent) + " · " + Up(st); p.Log = a.Intent + " " + st;
                        return p;
                    }
                case "room":
                    {
                        string sc = Arg(a, "scene").ToLowerInvariant();
                        if (sc != "race" && sc != "ignition" && sc != "showroom" && sc != "bright" && sc != "dim" && sc != "off" && sc != "toggle") break;
                        p.Intent = "room"; p.Now.Add(new[] { "room", sc });
                        p.Words = sc == "showroom" ? "SHOWROOM MODE" : ("LIGHTS · " + Up(sc));
                        p.Say = sc == "showroom" ? "Showroom mode." : ("Lights " + sc + ".");
                        p.Log = "room " + sc;
                        return p;
                    }
                case "music":
                    {
                        string act = Arg(a, "action").ToLowerInvariant();
                        string ma = act == "play" ? "music_play" : act == "pause" ? "music_pause" : act == "toggle" ? "music_toggle" : act == "next" ? "music_next" : act == "up" ? "music_vol_up" : act == "down" ? "music_vol_down" : "";
                        if (ma.Length == 0) break;
                        p.Intent = "music"; p.Now.Add(new[] { "room", ma });
                        p.Words = "MUSIC · " + Up(act); p.Say = "Music " + act + "."; p.Log = "music " + act;
                        return p;
                    }
                case "theme":
                    {
                        string th = Arg(a, "name").ToLowerInvariant();
                        if (th != "atelier" && th != "silverstone" && th != "chrono" && th != "monza" && th != "classic" && th != "next") break;
                        p.Intent = "theme"; p.Now.Add(new[] { "theme", th });
                        p.Words = "THEME · " + Up(th); p.Say = "Theme " + th + "."; p.Log = "theme " + th;
                        return p;
                    }
                case "haptics":
                    {
                        string hc = Arg(a, "class").ToLowerInvariant();
                        if (hc != "gt" && hc != "tcr" && hc != "formula" && hc != "oval") break;
                        p.Intent = "haptics"; p.Now.Add(new[] { "haptics", hc });
                        p.Words = "CHAIR · " + Up(hc); p.Say = "Chair " + hc + "."; p.Log = "haptics " + hc;
                        return p;
                    }
                case "engineer":
                    {
                        string tp = Arg(a, "topic").ToLowerInvariant();
                        if (tp.Length == 0) tp = "status";
                        if (tp != "fuel" && tp != "gaps" && tp != "pace" && tp != "incidents" && tp != "haptics" && tp != "status") tp = "status";
                        p.Intent = "engineer"; p.Now.Add(new[] { "engineer", tp });
                        p.Words = "ENGINEER · " + Up(tp); p.Say = ""; p.Log = "engineer " + tp;
                        return p;
                    }
            }
            // W25-B: the deck keys with a plain press: intent, c, a, the words, what is said (the pit keys and PAUSE need a session, QUIT keeps the window)
            foreach (string[] k in KeyIntents)
                if (k[0] == a.Intent)
                {
                    p.Intent = a.Intent; p.Confirm = a.Intent == "quit";
                    (p.Confirm ? p.Later : p.Now).Add(new[] { k[1], k[2] });
                    p.Words = k[3]; p.Say = k[4]; p.Log = a.Intent;
                    return p;
                }
            p = new Plan(); p.Intent = "unknown"; p.Words = DidntCatch; p.Log = "unknown"; p.Say = Reprompt(l);
            return p;
        }
        // W25-B: each deck key's own press, from deck/layout.json (an exe key is /api/do?c=key&a=<exe>; REPLAY opens a screen, so it sends the
        // screen's first button, 10 s back): intent, c, a, the top-screen words, the say
        static readonly string[][] KeyIntents = {
            new[] { "replay", "rpback10", "", "REPLAY", "Replaying." },
            new[] { "pause", "key", "pause", "PAUSE", "Pausing." },
            new[] { "fuel", "key", "fuel-finish", "FUEL TO FINISH", "Fuel to the finish." },
            new[] { "tires", "key", "pit-tires", "TIRES", "Tires." },
            new[] { "repair", "key", "pit-fr", "FAST REPAIR", "Fast repair." },
            new[] { "clearpit", "key", "pit-clear", "CLEAR PIT", "Pit cleared." },
            new[] { "thanks", "key", "say-thanks", "THANKS", "Saying thanks." },
            new[] { "skip", "key", "skip-session", "SKIP", "Skipping." },
            new[] { "quit", "key", "quit-main", "QUIT TO MENU", "Quitting to the menu." } };
        // W25-B: an unknown's say: one real thing he can say, from his own lists (his newest track, else the first)
        static string Reprompt(Lists l)
        {
            if (l == null) return "";
            string t = l.Recent.Count > 0 ? l.Recent[0][1] : l.Tracks.Count > 0 ? l.Tracks[0] : "";
            return t.Length > 0 ? "Try: practice at " + Short(l, t) + "." : "";
        }

        // W25-B: drive and last. Names are picked as Pick says; a car or track he did not say comes from his newest drive (both missing =
        // "the usual": his newest car, track and layout). null = not understood.
        static Plan DrivePlan(Answer a, Lists l)
        {
            Plan p = new Plan(); p.Say = Words12(a.Say);
            bool last = a.Intent == "last";
            string carArg = last ? "" : Arg(a, "car").Trim(), trackArg = last ? "" : Arg(a, "track").Trim();
            string[] rec = l.Recent.Count > 0 ? l.Recent[0] : null;
            string car = null, track = null, wantLayout = null;
            bool usual = carArg.Length == 0 && trackArg.Length == 0;
            List<string> maybe = new List<string>();
            if (usual)
            {
                if (rec == null) return null;
                car = Pick(l, l.Cars, rec[0], null); track = Pick(l, l.Tracks, rec[1], null); wantLayout = rec[2];
            }
            else
            {
                if (carArg.Length > 0) { car = Pick(l, l.Cars, carArg, maybe); if (maybe.Count > 1) return WhichPlan(l, maybe, p); }
                if (trackArg.Length > 0) { track = Pick(l, l.Tracks, trackArg, maybe); if (maybe.Count > 1) return WhichPlan(l, maybe, p); }
                if (carArg.Length == 0 && track != null) { foreach (string[] r in l.Recent) if (string.Equals(r[1], track, StringComparison.OrdinalIgnoreCase)) { car = Pick(l, l.Cars, r[0], null); break; } if (car == null && rec != null) car = Pick(l, l.Cars, rec[0], null); }
                if (trackArg.Length == 0 && car != null) { foreach (string[] r in l.Recent) if (string.Equals(r[0], car, StringComparison.OrdinalIgnoreCase)) { track = Pick(l, l.Tracks, r[1], null); break; } if (track == null && rec != null) track = Pick(l, l.Tracks, rec[1], null); }
            }
            if (car == null || track == null) return null;
            List<string> ls; l.Layouts.TryGetValue(track, out ls);
            if (!usual) wantLayout = Arg(a, "layout");
            string layout = Pick(null, ls ?? new List<string>(), wantLayout, null);
            // W19-A: no layout said and the track has more than one: the layout of his last drive there (shown in the words)
            string lastLay;
            if (layout == null && ls != null && ls.Count > 1 && l.LastLayout.TryGetValue(track, out lastLay)) layout = Pick(null, ls, lastLay, null);
            string kind = Arg(a, "kind").ToLowerInvariant().Replace('_', ' ');
            if (kind != "race" && kind != "ai race") kind = "practice";
            // "AI at 70": the ailevel route's own press, before START; a level it cannot take is shown (amber) and the drive still goes
            string level = Arg(a, "ailevel").Trim(), press = "", warn = "";
            if (Said(level)) { if (LevelPress(level, out press)) kind = "ai race"; else warn = LevelNotSet; }
            foreach (KeyValuePair<string, string> kv in a.Args)
            {
                string k = kv.Key.ToLowerInvariant();
                if (k == "kind" || k == "car" || k == "track" || k == "layout" || k == "ailevel" || !Said(kv.Value)) continue;
                if (warn.Length == 0) warn = (k.IndexOf("level", StringComparison.Ordinal) >= 0 || k.IndexOf("skill", StringComparison.Ordinal) >= 0) ? LevelNotSet : ArgNotSet;
            }
            p.Intent = last ? "last" : "drive";
            // the same presses MY DRIVE's lists send: the car (clears the track), the track, the layout, the AI level, then START; all of
            // them after the 3 s window (W14-A: a cancel leaves his pick as it was)
            p.Later.Add(new[] { "mdpick", Id('c', car) }); p.Later.Add(new[] { "mdpick", Id('t', track) });
            if (layout != null) p.Later.Add(new[] { "mdpick", Id('l', track + "|" + layout) });
            // practice = the deck's START (a test drive of the pick); a race = the AI RACE screen's START
            if (kind == "practice") p.Later.Add(new[] { "mdstart", "" });
            else { if (press.Length > 0) p.Later.Add(new[] { "ailevel", press }); p.Later.Add(new[] { "ailevel", "start" }); }
            p.Confirm = true;
            string kindWords = kind == "practice" ? (usual ? "" : "PRACTICE · ") : "AI RACE · " + (press.Length > 0 ? Up(press) + " · " : "");
            p.Words = "DRIVE · " + kindWords + Up(Short(l, car)) + " · " + Up(Short(l, track)) + (layout != null ? " · " + Up(layout) : "") + (warn.Length > 0 ? " · " + warn : "");
            p.Warn = warn;
            p.Log = (last ? "last " : "drive ") + kind + (press.Length > 0 ? " level " + press : "") + " " + car + " " + track + (layout != null ? " (" + layout + ")" : "") + (warn.Length > 0 ? " [" + warn + "]" : "");
            return p;
        }
        static Plan WhichPlan(Lists l, List<string> two, Plan p)
        {
            p.Intent = "unknown"; p.Which = true; p.Words = WhichWords(l, two); p.Log = "unknown (which: " + two[0] + " or " + two[1] + ")";
            p.Say = Words12("Which one, " + Short(l, two[0]) + " or " + Short(l, two[1]) + "?");
            return p;
        }
        static string Arg(Answer a, string k) { string v; return a.Args.TryGetValue(k, out v) ? v ?? "" : ""; }
        public static string ShortName(Lists l, string name) { return Short(l, name); }
        static string Short(Lists l, string name) { string s; return l.Short.TryGetValue(name, out s) && !string.IsNullOrEmpty(s) ? s : name; }

        // his own words, the one lowercase line: one line, 60 characters at most, cut at a word
        public static string Heard(string s)
        {
            s = System.Text.RegularExpressions.Regex.Replace((s ?? "").Replace((char)0x2014, '-'), "\\s+", " ").Trim().ToLowerInvariant();
            if (s.Length <= 60) return s;
            string cut = s.Substring(0, 61); int sp = cut.LastIndexOf(' ');
            return (sp >= 30 ? cut.Substring(0, sp) : s.Substring(0, 60)).Trim();
        }
        public static string Words12(string s)
        {
            string[] w = (s ?? "").Split(new[] { ' ', '\t', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            if (w.Length > 12) Array.Resize(ref w, 12);
            return string.Join(" ", w).Replace((char)0x2014, '-');
        }
    }

    // The running part: the state, the mic, the one request, the presses, Windows' voice.
    static class Voice
    {
        // seams for tests\voice-main.cs (null / defaults = irdash's own)
        public static string IniPath, WavPath;
        public static Func<string> ListsJson;
        public static Func<string> LiveContext; // Phase 5: live race-engineer telemetry line injected when driving
        public static Func<string> LibraryJson;                               // W15-C: /api/library's answer (null = Library.Json, the route's own)
        // W25-A: 12 s (was 20): a model that has not answered in 12 s will not make the press useful (a 4 s clip answers in 1 to 3 s)
        public static int TimeoutMs = 12000, ConfirmMs = 3000;
        public static int DecayMs = 30000;      // W25-A: failed and done read as ready after this long (the test shortens it)
        public static readonly List<string> WouldDo = new List<string>();     // test mode: the presses it would have made
        static bool TestMode { get { return Environment.GetEnvironmentVariable("PADDOCK_TEST") == "1"; } }

        static readonly object gate = new object();
        static string heard = "", plan = "", say = "";
        // W25-A: every change of state is stamped (the property), so failed and done can fade to ready after DecayMs
        static string stateV = "ready";
        static DateTime stateAt = DateTime.UtcNow;
        static string state { get { return stateV; } set { stateV = value; stateAt = DateTime.UtcNow; } }
        static int gen;                         // a cancel or a new press makes the older work stop at its next look
        static bool stopAsked;
        static DateTime confirmUntil = DateTime.MinValue;   // W24-A: the end of the 3 s window, for the poll's `left`
        static DateTime lastToggle = DateTime.MinValue;

        // ---- settings (irdash.ini, read each time: one small file) ----
        static string Ini { get { return IniPath ?? RigPage.IniPath ?? YouTube.IniFile; } }
        static string Setting(string key, string def)
        {
            try
            {
                string f = Ini;
                if (string.IsNullOrEmpty(f) || !File.Exists(f)) return def;
                string text;
                using (FileStream fs = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (StreamReader r = new StreamReader(fs)) text = r.ReadToEnd();
                foreach (string raw in text.Split('\n'))
                {
                    string t = raw.Trim();
                    if (t.StartsWith(";") || t.StartsWith("#")) continue;
                    int e = t.IndexOf('=');
                    if (e > 0 && t.Substring(0, e).Trim().Equals(key, StringComparison.OrdinalIgnoreCase)) return t.Substring(e + 1).Trim();
                }
            }
            catch { }
            return def;
        }
        // W25-A: dash\voice.key (the one PASTE KEY writes) wins over voice_key= in irdash.ini: the pasted key is the one he meant, and a
        // stale ini key must not hide it. The source is logged once per change, never the key.
        static string keySource = "";
        static string Key()
        {
            string fk = "";
            try { string f = Path.Combine(Path.GetDirectoryName(Ini) ?? "", "voice.key"); if (File.Exists(f)) fk = File.ReadAllText(f).Trim(); } catch { }
            string ik = Setting("voice_key", "");
            string ek = "", ekSrc = "";
            if (fk.Length == 0 && ik.Length == 0 && !TestMode)
            {
                string oa = (Environment.GetEnvironmentVariable("OPENAI_API_KEY") ?? "").Trim();
                string orKey = (Environment.GetEnvironmentVariable("OPENROUTER_API_KEY") ?? "").Trim();
                if (oa.Length >= 20) { ek = oa; ekSrc = "env OPENAI_API_KEY"; }
                else if (orKey.Length >= 20) { ek = orKey; ekSrc = "env OPENROUTER_API_KEY"; }
            }
            string src = fk.Length > 0 ? (ik.Length > 0 ? "voice.key (irdash.ini also has voice_key=, not used)" : "voice.key") : ik.Length > 0 ? "irdash.ini" : ekSrc;
            if (src != keySource) { keySource = src; if (src.Length > 0) Log.W("voice: key from " + src); }
            return fk.Length > 0 ? fk : ik.Length > 0 ? ik : ek;
        }
        static bool On { get { return Setting("voice", "on").ToLowerInvariant() != "off"; } }
        public static string Provider() { return !On ? "off" : VoiceCore.ProviderOf(Key()); }
        // the RIG page's VOICE row: OPENAI / GEMINI / KEY NEEDED / OFF
        public static string RigWords()
        {
            string p = Provider();
            return p == "off" ? "OFF" : p == "none" ? "KEY NEEDED" : p.ToUpperInvariant();
        }

        // W25-C: the hint shown dim under LISTENING and on the RIG page, from his newest drive (the `last` intent's source), else the first
        // track of his lists. Worked out only when the lists change (MyDrive.ListsJson is itself cached on two file stamps): the poll
        // costs a string compare. Never spoken (the mic would hear it).
        static string hintFor = null, hintText = "", hintTrack = "";
        static void HintRefresh()
        {
            string j = SafeLists();
            if (hintFor != null && string.Equals(j, hintFor, StringComparison.Ordinal)) return;
            string text = "", track = "";
            try
            {
                VoiceCore.Lists l = VoiceCore.ReadLists(j);
                string[] rec = l.Recent.Count > 0 ? l.Recent[0] : null;
                string t = rec != null ? rec[1] : l.Tracks.Count > 0 ? l.Tracks[0] : "";
                if (t.Length > 0)
                {
                    track = VoiceCore.ShortName(l, t);
                    text = "TRY · PRACTICE AT " + track + (rec != null && rec[0].Length > 0 ? " IN THE " + VoiceCore.ShortName(l, rec[0]) : "");
                }
            }
            catch { }
            hintFor = j; hintText = text; hintTrack = track;
        }
        // the RIG page's SAY line wants the track alone (rigpage.cs: voiceTrack)
        public static string HintTrack() { lock (gate) { HintRefresh(); return hintTrack; } }

        public static string Json()
        {
            lock (gate)
            {
                HintRefresh();
                // W24-A: a pasted key clears KEY NEEDED without a press; the confirm state says whole seconds left of the window
                string st = state;
                string prov = Provider();
                if (st == "key" && prov != "none" && prov != "off") st = "ready";
                // W33-C: OFF is read the same way: once the provider is no longer off (the setting is back on), the state is ready
                if (st == "off" && prov != "off") st = "ready";
                // W25-A: a finished press (failed or done) fades to ready after 30 s; the next press starts from ready anyway
                if ((st == "failed" || st == "done") && (DateTime.UtcNow - stateAt).TotalMilliseconds >= DecayMs) st = "ready";
                string left = "";
                if (st == "confirm") { int l = (int)Math.Ceiling((confirmUntil - DateTime.UtcNow).TotalSeconds); if (l < 0) l = 0; left = ",\"left\":" + l.ToString(CultureInfo.InvariantCulture); }
                return "{\"state\":" + VoiceCore.Q(st) + left + ",\"heard\":" + VoiceCore.Q(heard) + ",\"plan\":" + VoiceCore.Q(plan) + ",\"say\":" + VoiceCore.Q(say) + ",\"provider\":" + VoiceCore.Q(prov) + ",\"hint\":" + VoiceCore.Q(hintText) + "}";
            }
        }
        static string Answer(bool ok, string words) { return "{\"ok\":" + (ok ? "true" : "false") + ",\"say\":" + VoiceCore.Q(words) + ",\"voice\":" + Json() + "}"; }

        static void Show(string words, string kind, int ms) { try { KeyMsg.Set("talk", words, kind, ms); } catch { } }
        static void SetState(string s) { lock (gate) state = s; }

        // W18-B: a short beep through the default output when listening starts (880 Hz) and when it stops (440 Hz), 80 ms each.
        // voice_tone=0 turns it off. Test mode plays nothing: Tones records "start" / "stop" instead.
        public static readonly List<string> Tones = new List<string>();
        static void Tone(string which)
        {
            if (Setting("voice_tone", "1") == "0") return;
            if (TestMode) { lock (Tones) Tones.Add(which); return; }
            try
            {
                string f = Path.Combine(Path.GetTempPath(), "paddock-tone-" + which + ".wav");
                if (!File.Exists(f))
                {
                    // W25-A earcons for the car: ok = 880 then 1100 Hz, 80 ms each; no = one low 330 Hz, 120 ms
                    if (which == "ok") File.WriteAllBytes(f, ToneWav(new[] { 880, 1100 }, 80));
                    else if (which == "no") File.WriteAllBytes(f, ToneWav(new[] { 330 }, 120));
                    else File.WriteAllBytes(f, ToneWav(new[] { which == "start" ? 880 : 440 }, 80));
                }
                new System.Media.SoundPlayer(f).Play();      // plays in the background on the default output
            }
            catch (Exception ex) { Log.W("voice: tone: " + ex.Message); }
        }
        // a 16-bit mono 22.05 kHz wav of sine beeps one after the other (ms each), 8 ms fades so they do not click
        static byte[] ToneWav(int[] hzs, int ms)
        {
            int rate = 22050, each = rate * ms / 1000, n = each * hzs.Length, fade = rate * 8 / 1000;
            MemoryStream buf = new MemoryStream(); BinaryWriter w = new BinaryWriter(buf);
            w.Write(Encoding.ASCII.GetBytes("RIFF")); w.Write(36 + n * 2); w.Write(Encoding.ASCII.GetBytes("WAVEfmt "));
            w.Write(16); w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
            w.Write(Encoding.ASCII.GetBytes("data")); w.Write(n * 2);
            foreach (int hz in hzs)
                for (int i = 0; i < each; i++)
                {
                    double env = Math.Min(1.0, Math.Min(i, each - 1 - i) / (double)fade);
                    w.Write((short)(Math.Sin(2 * Math.PI * hz * i / rate) * 9000 * env));
                }
            w.Flush(); return buf.ToArray();
        }
        // W25-A: in the car nothing is spoken (CrewChief owns the sound) and he is not looking at the top screen, so the answer is a
        // short earcon instead: ok when a plan is accepted, a low no when a press fails. Test seam: voice_incar=1 (test mode only).
        static bool InCar { get { return Program.IsDriving || (TestMode && Setting("voice_incar", "0") == "1"); } }
        static void Cue(string which) { if (InCar) Tone(which); }

        // W22-B TEST MIC: /api/do?c=talk&a=testmic. The picked mic opens for 2 s with the same ffmpeg arguments, nothing is sent to any
        // model (no key needed), nothing is spoken, the TALK key and its banner are not touched; the peak says whether it hears.
        public const int TestMicMs = 2000;
        static bool testing;
        static string TestMic(out int code)
        {
            code = 409;
            if (SessionOn()) return Answer(false, VoiceCore.NotNow);
            lock (gate)
            {
                if (state == "starting" || state == "listening" || state == "thinking" || state == "confirm" || testing) return Answer(false, "BUSY · TRY AGAIN");
                testing = true;
            }
            string wav = (WavPath ?? Path.Combine(Path.GetTempPath(), "paddock-voice.wav")) + ".test.wav";
            try
            {
                string why;
                string words = TestMicRun(wav, out why);
                if (VoiceCore.IsNoMic(words) || words == VoiceCore.NoRecorder) Log.W("voice: test mic: " + (words == VoiceCore.NoRecorder ? "no recorder" : "no mic (" + why + ")"));
                else Log.W("voice: test mic: " + words);
                if (words.StartsWith("MIC OK", StringComparison.Ordinal)) code = 200;
                return Answer(code == 200, words);
            }
            catch (Exception ex) { Log.W("voice: test mic: " + ex.GetType().Name); return Answer(false, VoiceCore.NoMicHeadset); }
            finally { try { if (File.Exists(wav)) File.Delete(wav); } catch { } lock (gate) testing = false; }
        }
        static string TestMicRun(string wav, out string why)
        {
            why = "";
            try { if (File.Exists(wav)) File.Delete(wav); } catch { }
            string cap = TestMode ? Setting("voice_capture", "") : "";
            bool pretend = cap.StartsWith("file:", StringComparison.OrdinalIgnoreCase);
            string ff = Recorder.FfmpegExe;
            if (!pretend && !File.Exists(ff)) return VoiceCore.NoRecorder;
            if (!pretend && TestMode) { why = "test mode records no real mic"; return VoiceCore.NoMicHeadset; }
            string listing = TestMode ? PretendDevices() : DeviceListing(ff);
            if (listing == null) { why = "ffmpeg did not list devices"; return VoiceCore.NoMicHeadset; }
            List<string> devs = VoiceCore.ParseDevices(listing);
            string want = RigPage.MicName;
            if (want.Length == 0 && !TestMode) { try { foreach (RigPage.Mic m in RigPage.Mics()) if (m.Default) want = m.Name; } catch { } }
            string mic = VoiceCore.PickMic(devs, want);
            if (mic == null) { why = "no capture device"; return VoiceCore.NoMicNone; }
            Rec rec = pretend ? Rec.Pretend(cap.Substring(5).Trim(), wav, SettingInt("voice_capture_ms", 0), SettingInt("voice_capture_hold", 0)) : Rec.Ffmpeg(ff, mic, wav);
            if (rec == null) { why = "ffmpeg did not start"; return VoiceCore.NoMicHeadset; }
            Stopwatch sw = Stopwatch.StartNew();
            bool open = false, noAudio = false;
            int code;
            try
            {
                while (true)
                {
                    if (!open && FileSize(wav) > VoiceCore.WavHeader) open = true;
                    if (rec.Exited || sw.ElapsedMilliseconds >= TestMicMs) break;
                    if (!open && sw.ElapsedMilliseconds >= VoiceCore.StartWaitMs) { noAudio = true; break; }
                    Thread.Sleep(50);
                }
            }
            finally { rec.Stop(); code = rec.Code; rec.Close(); }
            string tail = rec.Tail();
            string tl = tail.Length > 0 ? "; ffmpeg said: " + tail : "";
            if (noAudio) { why = "nothing from the mic in 1.5 s" + tl; return VoiceCore.NoMicHeadset; }
            if (FileSize(wav) < VoiceCore.WavHeader + VoiceCore.MinAudioBytes) { why = "ffmpeg ended (" + code.ToString(CultureInfo.InvariantCulture) + ") with no audio" + tl; return VoiceCore.NoMicHeadset; }
            double peak = VoiceCore.PeakPercent(File.ReadAllBytes(wav));
            string pk = peak < 0 ? "" : " · " + Math.Round(peak).ToString("0", CultureInfo.InvariantCulture) + " %";
            if (peak >= 0 && peak < VoiceCore.SilenceFloorPct) return "MIC · TOO QUIET" + pk;
            return "MIC OK" + pk;
        }

        // Optional bridge to local <550ms paddock-voice sidecar on 127.0.0.1:8198
        static string TrySidecarPtt(string action)
        {
            if (Program.TestMode || TestMode) return null;
            try
            {
                HttpWebRequest rq = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:8198/ptt/" + action);
                rq.Method = "POST";
                rq.Timeout = 2000;
                rq.ReadWriteTimeout = 2000;
                rq.Proxy = null;
                rq.ContentLength = 0;
                using (HttpWebResponse rs = (HttpWebResponse)rq.GetResponse())
                using (StreamReader sr = new StreamReader(rs.GetResponseStream(), Encoding.UTF8))
                {
                    if ((int)rs.StatusCode == 200)
                    {
                        string body = sr.ReadToEnd();
                        if (!string.IsNullOrEmpty(body) && body.IndexOf("\"ok\":true", StringComparison.OrdinalIgnoreCase) >= 0) return body;
                    }
                }
            }
            catch { }
            return null;
        }

        static bool TrySidecarProactive(string text)
        {
            if (Program.TestMode || TestMode || string.IsNullOrEmpty(text)) return false;
            try
            {
                HttpWebRequest rq = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:8198/proactive");
                rq.Method = "POST";
                rq.ContentType = "application/json";
                rq.Timeout = 2000;
                rq.ReadWriteTimeout = 2000;
                rq.Proxy = null;
                byte[] data = Encoding.UTF8.GetBytes("{\"text\":" + VoiceCore.Q(text) + ",\"priority\":\"normal\",\"mode\":\"in_car\"}");
                rq.ContentLength = data.Length;
                using (Stream s = rq.GetRequestStream()) s.Write(data, 0, data.Length);
                using (HttpWebResponse rs = (HttpWebResponse)rq.GetResponse())
                    return (int)rs.StatusCode == 200;
            }
            catch { return false; }
        }

        // the /api/do?c=talk press
        public static string Do(string a, out int code)
        {
            a = (a ?? "").Trim().ToLowerInvariant();
            code = 200;
            if (a == "status") return Answer(true, "");
            if (a == "testmic") return TestMic(out code);     // W22-B
            if (a != "toggle" && a != "cancel" && a != "down" && a != "up") { code = 400; return Answer(false, ""); }
            if (a == "down" || a == "up" || a == "toggle")
            {
                string side = TrySidecarPtt(a);
                if (side != null) return side;
            }
            string p = Provider();
            lock (gate)
            {
                if (a == "up")
                {
                    if (state == "listening" || state == "starting") { stopAsked = true; return Answer(true, "THINKING"); }
                    return Answer(true, "");
                }
                if (a == "toggle")
                {
                    // a deck press can arrive 2-3 times up to 1 s apart: one press, not start-then-stop
                    if ((DateTime.UtcNow - lastToggle).TotalMilliseconds < 1000) return Answer(true, "");
                    lastToggle = DateTime.UtcNow;
                    // W25-A: TEST MIC holds the mic for 2 s; a second dshow capture on top of it would end in NO MIC
                    if (testing) { code = 409; return Answer(false, "BUSY · TRY AGAIN"); }
                }
                else if (a == "down")
                {
                    if (testing) { code = 409; return Answer(false, "BUSY · TRY AGAIN"); }
                    if (state == "listening" || state == "starting") return Answer(true, "");
                }
                bool busy = state == "starting" || state == "listening" || state == "thinking" || state == "confirm";
                if (a == "cancel" || (busy && state != "listening" && state != "starting"))
                {
                    if (!busy) return Answer(true, "");
                    gen++; stopAsked = true; state = "ready"; plan = "";
                    StopSpeech();     // under the gate: Speak looks at gen under it too, so nothing is said after this
                    Log.W("voice: cancelled");
                    Show("CANCELLED", "ok", 0);
                    return Answer(true, "CANCELLED");
                }
                if (state == "listening" || state == "starting") { stopAsked = true; return Answer(true, "THINKING"); }
                // W25-A barge-in: a new press silences the last say first (the headset mic would hear it); under the gate like the cancel's
                StopSpeech();
                if (p == "off") { state = "off"; Show("VOICE · OFF", "no", 0); Cue("no"); code = 409; return Answer(false, "VOICE · OFF"); }
                if (p == "none")
                {
                    state = "key"; Log.W("voice: no key (voice_key in irdash.ini)"); Show("VOICE · KEY NEEDED", "no", 0); Cue("no");
                    Page("rig");     // W25-A: and the RIG page, where PASTE KEY is (the same door the show intent uses)
                    code = 409; return Answer(false, "VOICE · KEY NEEDED");
                }
                gen++; stopAsked = false; state = "starting"; heard = ""; plan = ""; say = "";
                int my = gen;
                // W19-A: STARTING until the mic is really open (the wav grows past its header); Capture then shows LISTENING and
                // plays the start tone. The state is starting from the press on, listening once the mic is open (a second press stops either; the TALK key follows it).
                Show(VoiceCore.Starting, "wait", VoiceCore.StartingMs);
                Thread t = new Thread(delegate () { Run(my); });
                t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "Voice"; t.Start();
            }
            return Answer(true, VoiceCore.Starting);
        }
        static bool Live(int my) { lock (gate) return my == gen; }
        // W25-A: the wav is named per press (paddock-voice-<gen>.wav): an older run's delete can never hit a newer press's file
        static string WavFor(int my)
        {
            string b = WavPath ?? Path.Combine(Path.GetTempPath(), "paddock-voice.wav");
            return Path.Combine(Path.GetDirectoryName(b) ?? "", Path.GetFileNameWithoutExtension(b) + "-" + my.ToString(CultureInfo.InvariantCulture) + Path.GetExtension(b));
        }
        public static int RecStarts;     // test seam: how many captures were really started

        // one press: listen, ask once, show, do
        static void Run(int my)
        {
            string wav = WavFor(my);
            Stopwatch sw = new Stopwatch();
            try
            {
                string why;
                bool toned;
                long size;
                string got = Capture(wav, my, out why, out toned, out size);
                if (toned) Tone("stop");
                if (!Live(my)) return;
                if (got == "nodevice") { Fail(VoiceCore.NoMicNone, "capture: no mic (" + why + ")"); return; }
                if (got == "nomic") { Fail(VoiceCore.NoMicHeadset, "capture: no mic (" + why + ")"); return; }
                if (got == "norecorder") { Fail(VoiceCore.NoRecorder, "capture: no recorder"); return; }
                // W19-A: a press too short to hold 100 ms of audio is a mishear, not a missing mic
                if (got == "short") { Done(VoiceCore.DidntCatch, "", "voice: too short (" + size.ToString(CultureInfo.InvariantCulture) + " bytes, under 100 ms of audio): nothing sent"); return; }
                byte[] bytes = File.ReadAllBytes(wav);
                double peak = VoiceCore.PeakPercent(bytes, VoiceCore.BeepSkipMs);     // W25-A: not the start beep's first 300 ms
                string pk = VoiceCore.PeakWords(peak);
                // silence or noise by level: nothing is sent, TOO QUIET at once (W19-A: not the same words as a mishear; no request, no cost)
                if (peak >= 0 && peak < VoiceCore.SilenceFloorPct) { Done(VoiceCore.TooQuiet, "", "voice: too quiet (" + pk + ", under " + VoiceCore.SilenceFloorPct.ToString("0", CultureInfo.InvariantCulture) + " %): nothing sent"); return; }
                SetState("thinking");
                Show("THINKING", "wait", 20000);
                string key = Key(), provider = VoiceCore.ProviderOf(key);
                string model = Setting("voice_model", ""); if (model.Length == 0) model = provider == "gemini" ? VoiceCore.GeminiModel : provider == "openrouter" ? VoiceCore.OpenRouterModel : VoiceCore.OpenAiModel;
                VoiceCore.Lists lists = VoiceCore.ReadLists(SafeLists());
                string b64 = Convert.ToBase64String(bytes);
                int status;
                string errCode;
                sw.Start();
                string listsText = VoiceCore.ListsText(lists);
                try { if (LiveContext != null) { string lc = LiveContext(); if (!string.IsNullOrEmpty(lc)) listsText = lc + "\n" + listsText; } } catch { }
                string envelope = Ask(provider, model, key, VoiceCore.Rules, listsText, b64, out why, out status, out errCode);
                sw.Stop();
                try { File.Delete(wav); } catch { }
                if (!Live(my)) return;
                // the error body's code (only the code, never the body) picks the words: KEY WRONG, NO CREDIT, BUSY, MODEL, NO ANSWER
                if (envelope != null) { string us = VoiceCore.Usage(provider, envelope); if (us.Length > 0) pk += ", " + us; }     // W25-A: the tokens go in the log line
                if (envelope == null) { Fail(VoiceCore.FailWords(status, errCode), "no answer from " + provider + " (" + why + (errCode.Length > 0 ? " " + errCode : "") + ", " + Secs(sw) + ", " + pk + ")"); return; }
                VoiceCore.Answer ans = VoiceCore.ReadAnswer(VoiceCore.ModelText(provider, envelope));
                string h = VoiceCore.Heard(ans.Heard);
                // W15-C: the last race comes from the library, read only for share, highlights and watch, and never in a session
                string lastRace = "", libJson = ""; bool signedIn = false;
                if (VoiceCore.NeedsRace(ans.Intent))
                {
                    if (SessionOn())
                    {
                        Log.W("voice: heard \"" + h + "\" -> " + ans.Intent + " (" + Secs(sw) + ", " + pk + ")");
                        lock (gate) { heard = h; plan = VoiceCore.NotNow; say = ""; }
                        Done(VoiceCore.NotNow, "", "voice: " + ans.Intent + " refused: a session is on"); return;
                    }
                    libJson = SafeLibrary(); lastRace = VoiceCore.LastRaceId(libJson, out signedIn);
                }
                VoiceCore.Plan p = VoiceCore.MakePlan(ans, lists, lastRace);
                Log.W("voice: heard \"" + h + "\" -> " + p.Log + " (" + Secs(sw) + ", " + pk + ")");
                lock (gate) { heard = h; plan = p.Words; say = p.Say; }
                if (p.Intent == "unknown")
                {
                    // W25-B: the say is a reprompt naming one real phrase from his lists; the words stay DIDN'T CATCH THAT · his words (or WHICH · A · B?)
                    Speak(my, p.Say);
                    Done(p.Which ? p.Words : VoiceCore.DidntCatch + (h.Length > 0 ? " · " + h : ""), "", null); return;
                }
                if (VoiceCore.NeedsNoSession(p.Intent) && SessionOn()) { Done(VoiceCore.NotNow, "", "voice: " + p.Intent + " refused: a session is on"); return; }
                if (VoiceCore.NeedsSession(p.Intent) && !SessionOn()) { Done(VoiceCore.NotInSession, "", "voice: " + p.Intent + " refused: no session"); return; }
                if (VoiceCore.NeedsNotOfficial(p.Intent, p.Log) && Official()) { Refused(my, VoiceCore.NotOfficial, VoiceCore.NotOfficialSay, "voice: " + p.Intent + " refused: an official race"); return; }
                if (p.Intent == "restart_race" && CarMoving()) { Done(VoiceCore.NotWhileDriving, "", "voice: restart_race refused: the car is moving"); return; }
                if (VoiceCore.NeedsSignIn(p.Intent) && !signedIn) { Done(VoiceCore.NotSignedIn, "", "voice: " + p.Intent + " refused: YouTube is not signed in"); return; }
                // W32-D: the promise comes after the check: no highlights, waiting or already shared = the word, nothing pressed or said
                if (VoiceCore.NeedsSignIn(p.Intent)) { string chk = VoiceCore.RaceCheck(libJson, p.Intent); if (chk.Length > 0) { Done(chk, "", "voice: " + p.Intent + " not pressed: " + chk); return; } }
                // W22-A: a refused immediate press (a volume step, a page) ends the line in the failure word, never in green
                foreach (string[] c in p.Now)
                    if (Press(c[0], c[1]) != 200) { if (Live(my)) Done(VoiceCore.PressFailWords(p.Intent), "", null); return; }
                if (p.Page.Length > 0 && !Page(p.Page)) { if (Live(my)) Done(VoiceCore.PressFailWords(p.Intent), "", null); return; }
                Speak(my, p.Say);
                Cue("ok");     // W25-A: in the car, the plan was accepted: an earcon (nothing is spoken there)
                if (!p.Confirm) { Done(p.Words, "ok", null); return; }
                // 3 s on screen: a TALK press now cancels (Do bumps gen); nothing has moved yet
                DateTime until = DateTime.UtcNow.AddMilliseconds(ConfirmMs);
                lock (gate) { confirmUntil = until; state = "confirm"; }
                Show(p.Words, "wait", ConfirmMs + 1000);
                while (DateTime.UtcNow < until) { if (!Live(my)) return; Thread.Sleep(50); }
                // a session that came on inside the window still stops a drive
                if (VoiceCore.NeedsNoSession(p.Intent) && SessionOn()) { StopSpeechIf(my); if (Live(my)) Done(VoiceCore.NotNow, "", "voice: " + p.Intent + " refused: a session is on"); return; }
                if (p.Intent == "restart_race" && CarMoving()) { StopSpeechIf(my); if (Live(my)) Done(VoiceCore.NotWhileDriving, "", "voice: restart_race refused: the car started moving"); return; }
                lock (gate)
                {
                    if (my != gen) return;
                    state = "done";
                }
                // W16-D: the first press the deck's own route refuses (or that fails) ends the line in words; the rest are not sent
                foreach (string[] c in p.Later)
                    if (Press(c[0], c[1]) != 200) { if (Live(my)) Done(VoiceCore.PressFailWords(p.Intent), "", null); return; }
            }
            catch (Exception ex) { if (Live(my)) Fail(VoiceCore.NoAnswer, ex.GetType().Name + ": " + ex.Message); }
            finally { try { if (File.Exists(wav)) File.Delete(wav); } catch { } }
        }
        static string Secs(Stopwatch sw) { return (sw.ElapsedMilliseconds / 1000.0).ToString("0.0", CultureInfo.InvariantCulture) + " s"; }
        static void Fail(string words, string why) { Log.W("voice: " + why); SetState("failed"); lock (gate) plan = words; Show(words, "no", 0); Cue("no"); }
        static void Done(string words, string kind, string logLine)
        {
            if (logLine != null) Log.W(logLine);
            SetState("done"); lock (gate) { plan = words; if (kind == "") say = ""; }     // W33-C: a refusal never shows a promise beside it
            Show(words, kind == "" ? "no" : kind, kind == "" ? 6000 : 0);
            if (kind == "") Cue("no");     // W25-A: a failure word in the car is a low earcon
        }
        // W47-B: a refusal that names why out loud (out of the car; in the car Speak is silent and Fail's low earcon plays): failed, nothing pressed
        static void Refused(int my, string words, string sayIt, string why)
        {
            lock (gate) { if (my != gen) return; say = sayIt; }
            Speak(my, sayIt);
            Fail(words, why);
        }
        static string SafeLibrary() { try { Func<string> f = LibraryJson; return f != null ? f() : Library.Json(); } catch { return "{}"; } }
        static string SafeLists() { try { Func<string> f = ListsJson; return f != null ? f() : MyDrive.ListsJson(); } catch { return "{}"; } }
        // the same answer the Doctor's apps row and the deck's guards give: the sim app live, starting or loading, or the SDK in a session
        // W25-B: the RESTART key's own rule (VoiceCore.CarMoving): in the car and faster than 1 m/s. Test seam: voice_moving=1 (test mode only)
        static bool CarMoving()
        {
            if (TestMode) return Setting("voice_moving", "0") == "1";
            double speed = 0; try { speed = Sdk.Latest.Num("Speed"); } catch { }
            return VoiceCore.CarMoving(Program.IsDriving, speed);
        }
        // W47-B: an official race (RigState.Official, WeekendInfo Official: 1). Test seam: voice_official=1 (test mode only)
        static bool Official()
        {
            if (TestMode) return Setting("voice_official", "0") == "1";
            try { return RigState.Official; } catch { return false; }
        }
        static bool SessionOn()
        {
            bool sdk = false; try { sdk = RigState.SessionOn; } catch { }
            return VoiceCore.SessionOn(Watch.SimState, sdk);
        }

        // ---- the mic: ffmpeg (dshow, 16 kHz mono) from the first press to the second, 10 s at most (ffmpeg's own -t) ----
        // W19-A: the device is found at press time from ffmpeg's own list (the RIG MIC setting's best match, else the first); the wav is
        // looked at every 100 ms: past its header = the mic is open (LISTENING and the start tone), nothing in 1.5 s = NO MIC.
        // Answers "ok", "nomic" (why says which), "norecorder", "short" (under 100 ms of audio after a normal end), "cancelled".
        public static string LastMic = "";                                   // the device the last press picked (the test reads it)
        static string Capture(string wav, int my, out string why, out bool toned, out long size)
        {
            why = ""; toned = false; size = 0;
            try { if (File.Exists(wav)) File.Delete(wav); } catch { }
            string cap = TestMode ? Setting("voice_capture", "") : "";
            bool pretend = cap.StartsWith("file:", StringComparison.OrdinalIgnoreCase);
            string ff = Recorder.FfmpegExe;
            if (!pretend && !File.Exists(ff)) { Log.W("voice: ffmpeg is missing (vault\\bin\\ffmpeg.exe)"); return "norecorder"; }
            if (!pretend && TestMode) { why = "test mode records no real mic"; return "nomic"; }
            // the devices ffmpeg can open, at press time (about 0.3 s); in test mode the seam stands in for ffmpeg's list
            Stopwatch lsw = Stopwatch.StartNew();
            string listing = TestMode ? PretendDevices() : DeviceListing(ff);
            long listMs = lsw.ElapsedMilliseconds;
            if (listing == null) { why = "ffmpeg did not list devices"; return "nomic"; }
            List<string> devs = VoiceCore.ParseDevices(listing);
            string want = RigPage.MicName;
            if (want.Length == 0 && !TestMode) { try { foreach (RigPage.Mic m in RigPage.Mics()) if (m.Default) want = m.Name; } catch { } }
            string mic = VoiceCore.PickMic(devs, want);
            if (mic == null) { why = "no capture device"; return "nodevice"; }
            LastMic = mic;
            Log.W("voice: mic " + mic + " (of " + devs.Count.ToString(CultureInfo.InvariantCulture) + ", want=" + want + ", " + (VoiceCore.MicMatched(devs, want, mic) ? "matched" : "fallback") + ")");
            // W22-A: a listing that outlasted the banner's early part: show STARTING again so it does not lapse before the mic opens
            if (listMs > 1000) lock (gate) { if (my == gen) Show(VoiceCore.Starting, "wait", VoiceCore.StartingMs); }
            // W25-A: a cancel during the listing (up to 1.5 s) must not start ffmpeg: a second press would meet two on one wav
            if (!Live(my)) return "cancelled";
            RecStarts++;
            Rec rec = pretend ? Rec.Pretend(cap.Substring(5).Trim(), wav, SettingInt("voice_capture_ms", 0), SettingInt("voice_capture_hold", 0)) : Rec.Ffmpeg(ff, mic, wav);
            if (rec == null) { why = "ffmpeg did not start"; return "nomic"; }
            Stopwatch sw = Stopwatch.StartNew();
            bool open = false, noAudio = false, asked = false;
            int code;
            try
            {
                while (true)
                {
                    lock (gate) asked = stopAsked || my != gen;
                    if (!open && FileSize(wav) > VoiceCore.WavHeader)
                    {
                        open = true;
                        lock (gate) { if (my == gen) { state = "listening"; Show("LISTENING", "wait", (VoiceCore.MaxListenSec + 1) * 1000); toned = true; } }
                        if (toned) { Tone("start"); WarmUp(my); }
                        Log.W("voice: listening (mic open after " + (sw.ElapsedMilliseconds / 1000.0).ToString("0.0", CultureInfo.InvariantCulture) + " s)");
                    }
                    if (asked || rec.Exited) break;
                    if (!open && sw.ElapsedMilliseconds >= VoiceCore.StartWaitMs) { noAudio = true; break; }
                    if (sw.ElapsedMilliseconds > VoiceCore.MaxListenSec * 1000 + 3000) break;
                    Thread.Sleep(100);
                }
            }
            finally { rec.Stop(); code = rec.Code; rec.Close(); }
            if (!Live(my)) return "cancelled";
            size = FileSize(wav);
            string tail = rec.Tail();
            string tl = tail.Length > 0 ? "; ffmpeg said: " + tail : "";
            if (noAudio) { why = "nothing from the mic in 1.5 s" + tl; return "nomic"; }
            if (size < VoiceCore.WavHeader + VoiceCore.MinAudioBytes)
            {
                // a press stopped early, or ffmpeg ended normally with almost nothing: a mishear; ffmpeg failing on its own: the mic
                if (asked || code == 0) return "short";
                why = "ffmpeg ended (" + code.ToString(CultureInfo.InvariantCulture) + ") with no audio" + tl;
                return "nomic";
            }
            return "ok";
        }
        static long FileSize(string f) { try { FileInfo i = new FileInfo(f); return i.Exists ? i.Length : 0; } catch { return 0; } }
        static int SettingInt(string key, int def) { int v; return int.TryParse(Setting(key, ""), NumberStyles.Integer, CultureInfo.InvariantCulture, out v) ? v : def; }

        // ffmpeg's device list (its stderr), 3 s at most; null = it did not start
        static string DeviceListing(string ff)
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(ff, VoiceCore.ListDevicesArgs);
                psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardError = true;
                psi.StandardErrorEncoding = new UTF8Encoding(false);     // W22-A: ffmpeg prints UTF-8; the OEM page mangled accented names
                StringBuilder sb = new StringBuilder();
                using (Process p = new Process())
                {
                    p.StartInfo = psi;
                    p.ErrorDataReceived += delegate (object o, DataReceivedEventArgs e) { if (e.Data != null) lock (sb) sb.Append(e.Data).Append('\n'); };
                    p.Start();
                    p.BeginErrorReadLine();
                    if (p.WaitForExit(VoiceCore.ListCapMs)) p.WaitForExit();     // the second wait lets the last stderr lines arrive; W22-A: 1.5 s cap, what came is used
                    else { try { p.Kill(); } catch { } }
                }
                lock (sb) return sb.ToString();
            }
            catch (Exception ex) { Log.W("voice: ffmpeg device list: " + ex.GetType().Name); return null; }
        }
        // test seam (PADDOCK_TEST=1): voice_devices= empty = one pretend mic; file:<path> = ffmpeg's stderr from a file (missing = it did
        // not start); fail = it did not start; none = an empty list; else names split by |
        static string PretendDevices()
        {
            int lag = SettingInt("voice_list_ms", 0); if (lag > 0) Thread.Sleep(lag);     // a slow listing (the STARTING re-show)
            string d = Setting("voice_devices", "").Trim();
            if (d.Length == 0) return "[dshow @ 0] \"Test Mic\" (audio)\n";
            if (d == "fail") return null;
            if (d == "none") return "[in#0 @ 0] Could not enumerate audio only devices (or none found).\n";
            if (d.StartsWith("file:", StringComparison.OrdinalIgnoreCase)) { try { return File.ReadAllText(d.Substring(5).Trim()); } catch { return null; } }
            StringBuilder sb = new StringBuilder();
            foreach (string n in d.Split('|')) if (n.Trim().Length > 0) sb.Append("[dshow @ 0] \"").Append(n.Trim()).Append("\" (audio)\n");
            return sb.ToString();
        }

        // one capture: the real ffmpeg, or (test mode) a file written the way ffmpeg writes it: the header, then the audio after
        // voice_capture_ms, then voice_capture_hold ms more "recording" before it ends by itself (a second press ends it sooner)
        sealed class Rec
        {
            Process p;
            volatile bool done, stop;
            readonly List<string> tail = new List<string>();
            public string Tail() { lock (tail) return VoiceCore.StderrTail(tail); }
            public bool Exited { get { try { return p != null ? p.HasExited : done; } catch { return true; } } }
            public int Code { get { try { return p != null ? (p.HasExited ? p.ExitCode : -1) : 0; } catch { return -1; } } }
            public static Rec Ffmpeg(string ff, string mic, string wav)
            {
                ProcessStartInfo psi = new ProcessStartInfo(ff, VoiceCore.FfmpegArgs(mic, wav));
                psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardError = true; psi.RedirectStandardInput = true;
                Rec r = new Rec(); r.p = new Process(); r.p.StartInfo = psi;
                // drained so ffmpeg never blocks on a full pipe; W22-A: the last few lines are kept for the NO MIC log
                r.p.ErrorDataReceived += delegate (object o, DataReceivedEventArgs e) { if (e.Data != null) lock (r.tail) { r.tail.Add(e.Data); if (r.tail.Count > 6) r.tail.RemoveAt(0); } };
                try { r.p.Start(); } catch (Exception ex) { Log.W("voice: ffmpeg did not start: " + ex.GetType().Name); r.p.Dispose(); return null; }
                try { r.p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
                r.p.BeginErrorReadLine();
                return r;
            }
            public static Rec Pretend(string src, string wav, int delayMs, int holdMs)
            {
                if (!File.Exists(src)) return null;      // the file is the mic: none = ffmpeg did not start
                byte[] all = File.ReadAllBytes(src);
                Rec r = new Rec();
                foreach (string sl in Setting("voice_capture_stderr", "").Split(new char[] { (char)124 }, StringSplitOptions.RemoveEmptyEntries)) r.tail.Add(sl);     // test seam: what ffmpeg would have said
                Thread t = new Thread(delegate ()
                {
                    try
                    {
                        using (FileStream fs = new FileStream(wav, FileMode.Create, FileAccess.Write, FileShare.ReadWrite | FileShare.Delete))
                        {
                            int head = Math.Min(all.Length, VoiceCore.WavHeader);
                            fs.Write(all, 0, head); fs.Flush();
                            if (r.Wait(delayMs)) { fs.Write(all, head, all.Length - head); fs.Flush(); r.Wait(holdMs); }
                        }
                    }
                    catch { }
                    r.done = true;
                });
                t.IsBackground = true; t.Start();
                return r;
            }
            bool Wait(int ms) { Stopwatch w = Stopwatch.StartNew(); while (w.ElapsedMilliseconds < ms) { if (stop) return false; Thread.Sleep(20); } return !stop; }
            // "q": ffmpeg closes the wav properly; 3 s, then it is killed
            public void Stop()
            {
                stop = true;
                if (p == null) { Stopwatch w = Stopwatch.StartNew(); while (!done && w.ElapsedMilliseconds < 3000) Thread.Sleep(10); return; }
                try
                {
                    if (!p.HasExited)
                    {
                        try { p.StandardInput.Write("q"); p.StandardInput.Flush(); } catch { }
                        if (!p.WaitForExit(3000)) { try { p.Kill(); } catch { } }
                    }
                }
                catch { }
            }
            public void Close() { try { if (p != null) p.Dispose(); } catch { } }
        }

        // ---- the one request (20 s, no retries); the reason comes back in why (and the HTTP status, 0 = none), never the key ----
        static string Ask(string provider, string model, string key, string rules, string lists, string b64, out string why, out int status, out string errCode)
        {
            why = null; status = 0; errCode = "";
            string url = TestMode ? Setting("voice_url", "") : "";
            bool gem = provider == "gemini", orProv = provider == "openrouter";
            if (url.Length == 0) url = gem ? VoiceCore.GeminiBase : orProv ? VoiceCore.OpenRouterUrl : VoiceCore.OpenAiUrl;
            if (gem) url = url.TrimEnd('/') + "/" + Uri.EscapeDataString(model) + ":generateContent";
            string body = gem ? VoiceCore.GeminiBody(rules, lists, b64) : VoiceCore.OpenAiBody(model, rules, lists, b64);
            try
            {
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "POST"; req.ContentType = "application/json"; req.Timeout = TimeoutMs; req.ReadWriteTimeout = TimeoutMs;
                req.Proxy = null;
                if (gem) req.Headers["x-goog-api-key"] = key; else req.Headers["Authorization"] = "Bearer " + key;
                if (orProv) { req.Headers["HTTP-Referer"] = "http://localhost:8199"; req.Headers["X-Title"] = "Paddock"; }
                byte[] data = Encoding.UTF8.GetBytes(body);
                req.ContentLength = data.Length;
                using (Stream s = req.GetRequestStream()) s.Write(data, 0, data.Length);
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse())
                using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8)) return rd.ReadToEnd();
            }
            catch (WebException ex)
            {
                HttpWebResponse r = ex.Response as HttpWebResponse;
                if (r != null) { status = (int)r.StatusCode; errCode = VoiceCore.ErrorCode(ErrorBody(r)); }
                why = r != null ? "HTTP " + (int)r.StatusCode : ex.Status == WebExceptionStatus.Timeout ? "timed out after " + (TimeoutMs / 1000) + " s" : ex.Status.ToString();
                return null;
            }
            catch (Exception ex) { why = ex.GetType().Name; return null; }
        }
        // a refusal's body, 16 KB at most: only its code is ever kept (VoiceCore.ErrorCode), never logged or answered
        public static string ErrorBody(HttpWebResponse r)
        {
            try
            {
                using (Stream st = r.GetResponseStream())
                {
                    MemoryStream ms = new MemoryStream(); byte[] b = new byte[4096]; int n;
                    while (ms.Length < 16384 && (n = st.Read(b, 0, b.Length)) > 0) ms.Write(b, 0, n);
                    return Encoding.UTF8.GetString(ms.ToArray());
                }
            }
            catch { return ""; }
        }

        // ---- the presses: the deck's own /api/do (every guard applies); test mode only logs them ----
        // returns the answer code (200 = done; a refusal's own code, e.g. 409; -1 = no answer); the log line names it
        // W33-C: the key route (phone.cs Do) only starts the key exe and answers at once (nobody waits for it), so 5 s is enough for most;
        // the keys that wait on the car stopping or the sim answering get 20 s so a busy server is not read as a failed press
        public static int PressTimeoutMs(string c, string a)
        {
            if (c == "key" && (a == "quit-main" || a == "skip-session" || a == "restart-race" || a == "get-out")) return 20000;
            return 5000;
        }
        static int Press(string c, string a)
        {
            string line = "c=" + c + (a.Length > 0 ? "&a=" + a : "");
            if (TestMode)
            {
                int ts = 200; if (!int.TryParse(Setting("voice_press_status", "200"), out ts)) ts = 200;     // test seam: what the route answers
                lock (WouldDo) WouldDo.Add(line);
                Log.W(ts == 200 ? "voice: would do " + line : "voice: " + line + " refused (" + ts + ")");
                return ts;
            }
            try
            {
                string port = Setting("port", "8199");
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + port + "/api/do?c=" + Uri.EscapeDataString(c) + (a.Length > 0 ? "&a=" + Uri.EscapeDataString(a) : ""));
                req.Timeout = PressTimeoutMs(c, a); req.Proxy = null; req.Headers["X-Paddock"] = "1";
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse()) { Log.W("voice: did " + line + " (" + (int)r.StatusCode + ")"); return (int)r.StatusCode; }
            }
            catch (WebException ex) { HttpWebResponse r = ex.Response as HttpWebResponse; Log.W("voice: " + line + " refused (" + (r != null ? ((int)r.StatusCode).ToString(CultureInfo.InvariantCulture) : ex.Status.ToString()) + ")"); return r != null ? (int)r.StatusCode : -1; }
            catch (Exception ex) { Log.W("voice: " + line + ": " + ex.Message); return -1; }
        }
        // a top-screen door: the same page request the deck's keys make (Nav, the "nav" state part)
        static bool Page(string page)
        {
            if (TestMode) { lock (WouldDo) WouldDo.Add("nav=" + page); Log.W("voice: would do nav=" + page); return true; }
            if (!Nav.Set(page)) { Log.W("voice: page " + page + " refused (driving)"); return false; }
            return true;
        }

        // ---- Windows' own voice: the say text, 12 words; never while he is in the car (CrewChief owns the sound then) ----
        // test mode: what it would have said ("say: ...") and every cancel ("cancel"), in order; nothing is spoken
        public static readonly List<string> Spoken = new List<string>();
        static object synth;
        static readonly object synthLock = new object();
        static string notedVoice = "", badVoice = "";
        // the synthesizer, created once (during the first LISTENING, so the first say is not slow); null = not available
        static object EnsureSynth()
        {
            lock (synthLock)
            {
                if (TestMode)
                {
                    // test mode creates nothing and opens no speaker: it only notes which voice it would pick, once per name
                    string want = Setting("voice_say_voice", "");
                    if (want.Length > 0 && want != notedVoice) { notedVoice = want; lock (Spoken) Spoken.Add("voice: " + want); Log.W("voice: say voice " + want); }
                    return null;
                }
                if (synth != null) return synth;
                Type t = Type.GetType("System.Speech.Synthesis.SpeechSynthesizer, System.Speech, Version=4.0.0.0, Culture=neutral, PublicKeyToken=31bf3856ad364e35");
                if (t == null) { Log.W("voice: System.Speech is missing"); return null; }
                object s = Activator.CreateInstance(t);
                t.GetMethod("SetOutputToDefaultAudioDevice").Invoke(s, null);
                ApplySynth(s);
                synth = s;
                return s;
            }
        }
        // W25-A: Rate 1 (a little brisker than the default) and the voice named in voice_say_voice= (irdash.ini), through reflection
        // like the rest; a name that is not installed is logged once and the default voice stays
        public static void ApplySynth(object s)
        {
            try { s.GetType().GetProperty("Rate").SetValue(s, 1, null); } catch (Exception ex) { Log.W("voice: say rate: " + ex.Message); }
            string name = Setting("voice_say_voice", "");
            if (name.Length == 0) return;
            try { s.GetType().GetMethod("SelectVoice", new[] { typeof(string) }).Invoke(s, new object[] { name }); }
            catch (Exception)
            {
                if (badVoice != name) { badVoice = name; Log.W("voice: say voice \"" + name + "\" is not installed (the default stays)"); }
            }
        }
        // W25-A: when LISTENING starts (the second or so he talks): create the synthesizer and warm the connection to the provider with a
        // HEAD (2 s at most, errors ignored), so the answer's request meets an open connection. Never while a session is on; in test
        // mode the HEAD is only logged ("voice: warm <host>"), never sent.
        static void WarmUp(int my)
        {
            if (TestMode) { Warm(my); return; }
            Thread t = new Thread(delegate () { Warm(my); });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "VoiceWarm"; t.Start();
        }
        static void Warm(int my)
        {
            try
            {
                if (!InCar && (TestMode || Setting("voice_speak", "1") != "0")) EnsureSynth();
                string prov = VoiceCore.ProviderOf(Key());
                string host = prov == "gemini" ? "generativelanguage.googleapis.com" : prov == "openrouter" ? "openrouter.ai" : prov == "openai" ? "api.openai.com" : "";
                if (host.Length == 0 || !Live(my)) return;
                if (TestMode) { Log.W("voice: warm " + host); return; }
                try
                {
                    HttpWebRequest req = (HttpWebRequest)WebRequest.Create("https://" + host + "/");
                    req.Method = "HEAD"; req.Timeout = 2000; req.ReadWriteTimeout = 2000; req.Proxy = null;
                    using (req.GetResponse()) { }
                }
                catch (WebException ex) { try { if (ex.Response != null) ex.Response.Close(); } catch { } }
            }
            catch (Exception) { }
        }
        public static void SpeakDirect(string text)
        {
            if (string.IsNullOrEmpty(text)) return;
            if (TestMode) { lock (Spoken) Spoken.Add("eng: " + text); return; }
            if (Setting("voice_speak", "1") == "0") return;
            if (InCar)
            {
                // Never speak raw Windows SAPI over CrewChief while driving: hand off to the Pit Radio sidecar (which checks CrewChief WASAPI meter + straightSafe)
                Thread pt = new Thread(delegate () { TrySidecarProactive(text); });
                pt.IsBackground = true; pt.Priority = ThreadPriority.BelowNormal; pt.Name = "VoiceProactive"; pt.Start();
                return;
            }
            try
            {
                object s = EnsureSynth();
                if (s == null) return;
                lock (gate) { s.GetType().GetMethod("SpeakAsync", new[] { typeof(string) }).Invoke(s, new object[] { text }); }
            }
            catch (Exception ex) { Log.W("voice: speak direct: " + ex.Message); }
        }
        static void Speak(int my, string text)
        {
            if (string.IsNullOrEmpty(text)) return;
            if (InCar) return;      // W25-A: CrewChief owns the sound there; Cue() gives the earcon
            if (TestMode) { lock (gate) { if (my == gen) lock (Spoken) Spoken.Add("say: " + text); } return; }
            if (Setting("voice_speak", "1") == "0") return;
            try
            {
                object s = EnsureSynth();
                if (s == null) return;
                // under the gate: a cancel (which takes the gate) either comes first and this says nothing, or comes after and stops it
                lock (gate) { if (my != gen) return; s.GetType().GetMethod("SpeakAsync", new[] { typeof(string) }).Invoke(s, new object[] { text }); }
            }
            catch (Exception ex) { Log.W("voice: speak: " + ex.Message); }
        }
        // a cancel stops Windows' voice at once (SpeakAsyncCancelAll, through the same reflection path); the caller holds the gate
        static void StopSpeech()
        {
            if (TestMode) { lock (Spoken) Spoken.Add("cancel"); return; }
            object s = synth;
            if (s == null) return;
            try { s.GetType().GetMethod("SpeakAsyncCancelAll", Type.EmptyTypes).Invoke(s, null); }
            catch (Exception ex) { Log.W("voice: speak cancel: " + ex.Message); }
        }
        static void StopSpeechIf(int my) { lock (gate) if (my == gen) StopSpeech(); }
    }
}
