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
//   GET /api/voice  {"state":"off|ready|key|listening|thinking|confirm|done|failed","heard":"...","plan":"...","say":"...","provider":"openai|gemini|none|off"}
// ini (dash\irdash.ini): voice=on|off (default on), voice_key= (sk-... = OpenAI, AIza... = Gemini; empty: dash\voice.key, else KEY NEEDED),
//   voice_model= (default gpt-4o-mini-audio-preview / gemini-2.5-flash), voice_speak=1|0 (default 1: Windows' own voice says it back).
//   Test seams, only with PADDOCK_TEST=1: voice_capture=file:<wav> (no ffmpeg), voice_url=<pretend backend>; the dispatcher then logs
//   "voice: would do ..." and presses nothing, and Windows' voice only records what it would say or cancel (Voice.Spoken).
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
using System.Threading;

namespace IRDash
{
    // The pure part: the prompt, the request bodies, the JSON reader and the plan. No files, no network, no irdash state.
    static class VoiceCore
    {
        public const string OpenAiModel = "gpt-4o-mini-audio-preview", GeminiModel = "gemini-2.5-flash";
        public const string OpenAiUrl = "https://api.openai.com/v1/chat/completions";
        public const string GeminiBase = "https://generativelanguage.googleapis.com/v1beta/models";
        public static readonly string[] Pages = { "home", "races", "review", "rig" };
        public static readonly string[] Kinds = { "practice", "race", "ai race" };

        public static string ProviderOf(string key)
        {
            key = (key ?? "").Trim();
            if (key.Length == 0) return "none";
            return key.StartsWith("AIza", StringComparison.Ordinal) ? "gemini" : "openai";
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
        public sealed class Lists { public List<string> Cars = new List<string>(), Tracks = new List<string>(); public Dictionary<string, List<string>> Layouts = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase); public Dictionary<string, string> Short = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); }
        public static Lists ReadLists(string json)
        {
            Lists r = new Lists();
            object o = Parse(json);
            List<object> cars = Get(o, "cars") as List<object>, tracks = Get(o, "tracks") as List<object>;
            if (cars != null) foreach (object c in cars) { string n = S(c, "name"); if (n.Length > 0 && !r.Cars.Contains(n)) { r.Cars.Add(n); r.Short[n] = S(c, "short"); } }
            if (tracks != null) foreach (object t in tracks)
                {
                    string n = S(t, "name"); if (n.Length == 0 || r.Tracks.Contains(n)) continue;
                    r.Tracks.Add(n); r.Short[n] = S(t, "short");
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
            "drive: {\"kind\": \"practice|race|ai race\", \"car\": \"<car>\", \"track\": \"<track>\", \"layout\": \"<layout or empty>\"} (start a new drive with this car and track; no kind said = practice)\n" +
            "show: {\"page\": \"home|races|review|rig\"} (show that page on the top screen)\n" +
            "getout: {} (leave the car now)\n" +
            "restart_race: {} (restart the race he is in right now, from the grid)\n" +
            "again: {} (after a race: start the last race again, same car and track)\n" +
            "volume: {\"dir\": \"up|down\"} (the game's volume)\n" +
            "spotter: {\"dir\": \"up|down|off\"}\n" +
            "share: {} (put the last race on YouTube)\n" +
            "highlights: {} (make and share the last race's highlights on YouTube)\n" +
            "watch: {} (play the last race on the top screen)\n" +
            "unknown: {} (anything else, or not sure)\n" +
            "Use car, track and layout names exactly as written in his lists, or answer unknown. Never invent a name.\n" +
            "Answer unknown for noise or silence: engine sound, wind, music, breathing, a cough, or no clear words.\n" +
            "Examples:\n" +
            "\"practice at road america in the gr86\" -> {\"heard\": \"practice at road america in the gr86\", \"intent\": \"drive\", \"args\": {\"kind\": \"practice\", \"car\": \"Toyota GR86\", \"track\": \"Road America\", \"layout\": \"\"}, \"say\": \"Road America, GR86, practice. Starting.\"}\n" +
            "\"show me the rig page\" -> {\"heard\": \"show me the rig page\", \"intent\": \"show\", \"args\": {\"page\": \"rig\"}, \"say\": \"Rig.\"}\n" +
            "\"rest art the rice\" (a mishear, not clear) -> {\"heard\": \"rest art the rice\", \"intent\": \"unknown\", \"args\": {}, \"say\": \"\"}\n" +
            "JSON only.";

        // the text part: his lists, the only names he can be answered with
        public static string ListsText(Lists l)
        {
            StringBuilder sb = new StringBuilder(1024);
            sb.Append("His lists (use these names exactly):\n");
            sb.Append("Cars: ").Append(l.Cars.Count == 0 ? "none" : string.Join("; ", l.Cars.ToArray())).Append('\n');
            sb.Append("Tracks (layouts in brackets):");
            if (l.Tracks.Count == 0) sb.Append(" none");
            foreach (string t in l.Tracks)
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
            return "{\"model\":" + Q(model) + ",\"modalities\":[\"text\"],\"temperature\":0,\"max_tokens\":200,\"messages\":[" +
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
            return "-hide_banner -nostats -f dshow -i audio=\"" + (mic ?? "").Replace("\"", "") + "\" -t " + MaxListenSec.ToString(CultureInfo.InvariantCulture) +
                   " -ac 1 -ar 16000 -y \"" + wav + "\"";
        }
        // the loudest 16-bit sample of a wav as a percentage of full scale; -1 = not a 16-bit PCM wav it can read (then it is sent as is)
        public static double PeakPercent(byte[] w)
        {
            try
            {
                if (w == null || w.Length < 12 || Encoding.ASCII.GetString(w, 0, 4) != "RIFF" || Encoding.ASCII.GetString(w, 8, 4) != "WAVE") return -1;
                int bits = 0, at = 12;
                while (at + 8 <= w.Length)
                {
                    string id = Encoding.ASCII.GetString(w, at, 4);
                    long size = BitConverter.ToUInt32(w, at + 4);
                    int start = at + 8;
                    if (id == "fmt " && start + 16 <= w.Length) bits = BitConverter.ToInt16(w, start + 14);
                    if (id == "data")
                    {
                        if (bits != 16) return -1;
                        long end = Math.Min(w.Length, start + size);     // a wav cut short (ffmpeg stopped hard) still has its samples
                        int peak = 0;
                        for (long i = start; i + 1 < end; i += 2)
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

        // ---- words for a provider's refusal (W14-A): a wrong key and no credit are his to fix, anything else is NO ANSWER ----
        public static string FailWords(int status)
        {
            if (status == 401 || status == 403) return "VOICE · KEY WRONG";
            if (status == 402 || status == 429) return "VOICE · NO CREDIT";
            return "VOICE · NO ANSWER";
        }

        // ---- the session guard (W14-A): these start or restart a drive; never while a session is on ----
        public const string NotNow = "NOT NOW · SESSION ON";
        public static bool NeedsNoSession(string intent) { return intent == "drive" || intent == "restart_race" || intent == "again" || NeedsRace(intent); }
        // W15-C: these act on the last race; share and highlights go to YouTube, so they need its sign-in too
        public static bool NeedsRace(string intent) { return intent == "share" || intent == "highlights" || intent == "watch"; }
        public static bool NeedsSignIn(string intent) { return intent == "share" || intent == "highlights"; }
        public const string NotSignedIn = "VOICE · NOT SIGNED IN";
        // W16-D: the press after the 3 s window was refused or failed: say what did not happen (the log line names the answer code)
        public static string PressFailWords(string intent)
        {
            if (intent == "share" || intent == "highlights") return "NOT SHARED";
            if (intent == "watch") return "NOT PLAYED";
            if (intent == "drive") return "NOT STARTED";
            return "NOT DONE";
        }
        // the last race and the sign-in out of /api/library's answer: races[0].id ("" = no race) and youtube.signedIn (the RACES tile's)
        public static string LastRaceId(string libraryJson, out bool signedIn)
        {
            object o = Parse(libraryJson);
            object si = Get(o, "youtube.signedIn");
            signedIn = si is bool && (bool)si;
            return S(o, "races.0.id").Trim();
        }
        // the sim app as the Doctor's apps row shows it (Watch.SimState), or the SDK connected (RigState.SessionOn)
        public static bool SessionOn(string simState, bool sdkSession) { return sdkSession || simState == "live" || simState == "starting" || simState == "loading"; }
        // the model's text out of either provider's answer
        public static string ModelText(string provider, string envelope)
        {
            object o = Parse(envelope);
            return provider == "gemini" ? S(o, "candidates.0.content.parts.0.text") : S(o, "choices.0.message.content");
        }

        public sealed class Answer { public string Heard = "", Intent = "unknown", Say = ""; public Dictionary<string, string> Args = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); }
        // the model may wrap its JSON in a code fence or a sentence: the first { to the last }
        public static Answer ReadAnswer(string text)
        {
            Answer a = new Answer();
            text = text ?? "";
            int b = text.IndexOf('{'), e = text.LastIndexOf('}');
            if (b < 0 || e <= b) return a;
            object o = Parse(text.Substring(b, e - b + 1));
            if (!(o is Dictionary<string, object>)) return a;
            a.Heard = S(o, "heard").Trim(); a.Say = S(o, "say").Trim();
            string it = S(o, "intent").Trim().ToLowerInvariant().Replace(' ', '_');
            a.Intent = it.Length > 0 ? it : "unknown";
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
            public bool Confirm;                                               // true: 3 s on screen (TALK cancels) before Later runs
            public List<string[]> Now = new List<string[]>(), Later = new List<string[]>();   // { c, a } /api/do presses
        }
        static string Pick(List<string> names, string want)
        {
            want = (want ?? "").Trim();
            if (want.Length == 0 || want.ToLowerInvariant() == "unknown") return null;
            foreach (string n in names) if (string.Equals(n, want, StringComparison.OrdinalIgnoreCase)) return n;
            return null;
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
                    {
                        string car = Pick(l.Cars, Arg(a, "car")), track = Pick(l.Tracks, Arg(a, "track"));
                        if (car == null || track == null) break;
                        List<string> ls; l.Layouts.TryGetValue(track, out ls);
                        string layout = Pick(ls ?? new List<string>(), Arg(a, "layout"));
                        string kind = Arg(a, "kind").ToLowerInvariant().Replace('_', ' ');
                        if (kind != "race" && kind != "ai race") kind = "practice";
                        p.Intent = "drive";
                        // the same presses MY DRIVE's lists send: the car (clears the track), the track, the layout, then START; all of
                        // them after the 3 s window (W14-A: a cancel leaves his pick as it was)
                        p.Later.Add(new[] { "mdpick", Id('c', car) }); p.Later.Add(new[] { "mdpick", Id('t', track) });
                        if (layout != null) p.Later.Add(new[] { "mdpick", Id('l', track + "|" + layout) });
                        // practice = the deck's START (a test drive of the pick); a race = the AI RACE screen's START
                        if (kind == "practice") p.Later.Add(new[] { "mdstart", "" }); else p.Later.Add(new[] { "ailevel", "start" });
                        p.Confirm = true;
                        p.Words = "DRIVE · " + (kind == "practice" ? "PRACTICE" : "AI RACE") + " · " + Up(Short(l, car)) + " · " + Up(Short(l, track)) + (layout != null ? " · " + Up(layout) : "");
                        p.Log = "drive " + kind + " " + car + " " + track + (layout != null ? " (" + layout + ")" : "");
                        return p;
                    }
                case "show":
                    {
                        string pg = Arg(a, "page").ToLowerInvariant();
                        if (Array.IndexOf(Pages, pg) < 0) break;
                        p.Intent = "show"; p.Page = pg; p.Words = Up(pg); p.Log = "show " + pg;
                        return p;
                    }
                case "getout": p.Intent = "getout"; p.Confirm = true; p.Later.Add(new[] { "key", "get-out" }); p.Words = "GET OUT"; p.Log = "getout"; return p;
                case "restart_race": p.Intent = "restart_race"; p.Confirm = true; p.Later.Add(new[] { "key", "restart-race" }); p.Words = "RESTART"; p.Log = "restart_race"; return p;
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
                        p.Intent = a.Intent; p.Confirm = true;
                        if (a.Intent == "share") { p.Later.Add(new[] { "raceshare", id }); p.Words = "SHARE · LAST RACE"; p.Say = "Sharing the last race."; }
                        else if (a.Intent == "highlights") { p.Later.Add(new[] { "raceshare", id + ":h" }); p.Words = "HIGHLIGHTS · LAST RACE"; p.Say = "Sharing the highlights."; }
                        else { p.Later.Add(new[] { "racewatch", id }); p.Words = "WATCH · LAST RACE"; p.Say = "Playing the last race."; }
                        p.Log = a.Intent + " " + id;
                        return p;
                    }
            }
            p = new Plan(); p.Intent = "unknown"; p.Words = DidntCatch; p.Log = "unknown"; p.Say = "";
            return p;
        }
        static string Arg(Answer a, string k) { string v; return a.Args.TryGetValue(k, out v) ? v ?? "" : ""; }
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
        public static Func<string> LibraryJson;                               // W15-C: /api/library's answer (null = Library.Json, the route's own)
        public static int TimeoutMs = 20000, ConfirmMs = 3000;
        public static readonly List<string> WouldDo = new List<string>();     // test mode: the presses it would have made
        static bool TestMode { get { return Environment.GetEnvironmentVariable("PADDOCK_TEST") == "1"; } }

        static readonly object gate = new object();
        static string state = "ready", heard = "", plan = "", say = "";
        static int gen;                         // a cancel or a new press makes the older work stop at its next look
        static bool stopAsked;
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
        static string Key()
        {
            string k = Setting("voice_key", "");
            if (k.Length > 0) return k;
            try { string f = Path.Combine(Path.GetDirectoryName(Ini) ?? "", "voice.key"); if (File.Exists(f)) return File.ReadAllText(f).Trim(); } catch { }
            return "";
        }
        static bool On { get { return Setting("voice", "on").ToLowerInvariant() != "off"; } }
        public static string Provider() { return !On ? "off" : VoiceCore.ProviderOf(Key()); }
        // the RIG page's VOICE row: OPENAI / GEMINI / KEY NEEDED / OFF
        public static string RigWords()
        {
            string p = Provider();
            return p == "off" ? "OFF" : p == "none" ? "KEY NEEDED" : p.ToUpperInvariant();
        }

        public static string Json()
        {
            lock (gate)
                return "{\"state\":" + VoiceCore.Q(state) + ",\"heard\":" + VoiceCore.Q(heard) + ",\"plan\":" + VoiceCore.Q(plan) + ",\"say\":" + VoiceCore.Q(say) + ",\"provider\":" + VoiceCore.Q(Provider()) + "}";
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
                if (!File.Exists(f)) File.WriteAllBytes(f, ToneWav(which == "start" ? 880 : 440, 80));
                new System.Media.SoundPlayer(f).Play();      // plays in the background on the default output
            }
            catch (Exception ex) { Log.W("voice: tone: " + ex.Message); }
        }
        // a 16-bit mono 22.05 kHz wav of one sine beep, 8 ms fades so it does not click
        static byte[] ToneWav(int hz, int ms)
        {
            int rate = 22050, n = rate * ms / 1000, fade = rate * 8 / 1000;
            MemoryStream buf = new MemoryStream(); BinaryWriter w = new BinaryWriter(buf);
            w.Write(Encoding.ASCII.GetBytes("RIFF")); w.Write(36 + n * 2); w.Write(Encoding.ASCII.GetBytes("WAVEfmt "));
            w.Write(16); w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
            w.Write(Encoding.ASCII.GetBytes("data")); w.Write(n * 2);
            for (int i = 0; i < n; i++)
            {
                double env = Math.Min(1.0, Math.Min(i, n - 1 - i) / (double)fade);
                w.Write((short)(Math.Sin(2 * Math.PI * hz * i / rate) * 9000 * env));
            }
            w.Flush(); return buf.ToArray();
        }

        // the /api/do?c=talk press
        public static string Do(string a, out int code)
        {
            a = (a ?? "").Trim().ToLowerInvariant();
            code = 200;
            if (a == "status") return Answer(true, "");
            if (a != "toggle" && a != "cancel") { code = 400; return Answer(false, ""); }
            string p = Provider();
            lock (gate)
            {
                if (a == "toggle")
                {
                    // a deck press can arrive 2-3 times up to 1 s apart: one press, not start-then-stop
                    if ((DateTime.UtcNow - lastToggle).TotalMilliseconds < 1000) return Answer(true, "");
                    lastToggle = DateTime.UtcNow;
                }
                bool busy = state == "listening" || state == "thinking" || state == "confirm";
                if (a == "cancel" || (busy && state != "listening"))
                {
                    if (!busy) return Answer(true, "");
                    gen++; stopAsked = true; state = "ready"; plan = "";
                    StopSpeech();     // under the gate: Speak looks at gen under it too, so nothing is said after this
                    Log.W("voice: cancelled");
                    Show("CANCELLED", "ok", 0);
                    return Answer(true, "CANCELLED");
                }
                if (state == "listening") { stopAsked = true; return Answer(true, "THINKING"); }
                if (p == "off") { state = "off"; Show("VOICE · OFF", "no", 0); code = 409; return Answer(false, "VOICE · OFF"); }
                if (p == "none") { state = "key"; Log.W("voice: no key (voice_key in irdash.ini)"); Show("VOICE · KEY NEEDED", "no", 0); code = 409; return Answer(false, "VOICE · KEY NEEDED"); }
                gen++; stopAsked = false; state = "listening"; heard = ""; plan = ""; say = "";
                int my = gen;
                Show("LISTENING", "wait", (VoiceCore.MaxListenSec + 1) * 1000);
                Tone("start");
                Thread t = new Thread(delegate () { Run(my); });
                t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "Voice"; t.Start();
            }
            return Answer(true, "LISTENING");
        }
        static bool Live(int my) { lock (gate) return my == gen; }

        // one press: listen, ask once, show, do
        static void Run(int my)
        {
            string wav = WavPath ?? Path.Combine(Path.GetTempPath(), "paddock-voice.wav");
            Stopwatch sw = new Stopwatch();
            try
            {
                string why;
                bool got = Capture(wav, my, out why);
                Tone("stop");
                if (!Live(my)) return;
                if (why != null || !got) { Fail("VOICE · " + (why ?? "NO MIC"), "capture: " + (why ?? "NO MIC")); return; }
                byte[] bytes = File.ReadAllBytes(wav);
                double peak = VoiceCore.PeakPercent(bytes);
                string pk = VoiceCore.PeakWords(peak);
                // silence or noise by level: nothing is sent, DIDN'T CATCH THAT at once (no request, no cost)
                if (peak >= 0 && peak < VoiceCore.SilenceFloorPct) { Done(VoiceCore.DidntCatch, "", "voice: nothing heard (" + pk + ", under " + VoiceCore.SilenceFloorPct.ToString("0", CultureInfo.InvariantCulture) + " %): nothing sent"); return; }
                SetState("thinking");
                Show("THINKING", "wait", 20000);
                string key = Key(), provider = VoiceCore.ProviderOf(key);
                string model = Setting("voice_model", ""); if (model.Length == 0) model = provider == "gemini" ? VoiceCore.GeminiModel : VoiceCore.OpenAiModel;
                VoiceCore.Lists lists = VoiceCore.ReadLists(SafeLists());
                string b64 = Convert.ToBase64String(bytes);
                int status;
                sw.Start();
                string envelope = Ask(provider, model, key, VoiceCore.Rules, VoiceCore.ListsText(lists), b64, out why, out status);
                sw.Stop();
                try { File.Delete(wav); } catch { }
                if (!Live(my)) return;
                if (envelope == null) { Fail(VoiceCore.FailWords(status), "no answer from " + provider + " (" + why + ", " + Secs(sw) + ", " + pk + ")"); return; }
                VoiceCore.Answer ans = VoiceCore.ReadAnswer(VoiceCore.ModelText(provider, envelope));
                string h = VoiceCore.Heard(ans.Heard);
                // W15-C: the last race comes from the library, read only for share, highlights and watch, and never in a session
                string lastRace = ""; bool signedIn = false;
                if (VoiceCore.NeedsRace(ans.Intent))
                {
                    if (SessionOn())
                    {
                        Log.W("voice: heard \"" + h + "\" -> " + ans.Intent + " (" + Secs(sw) + ", " + pk + ")");
                        lock (gate) { heard = h; plan = VoiceCore.NotNow; say = ""; }
                        Done(VoiceCore.NotNow, "", "voice: " + ans.Intent + " refused: a session is on"); return;
                    }
                    lastRace = VoiceCore.LastRaceId(SafeLibrary(), out signedIn);
                }
                VoiceCore.Plan p = VoiceCore.MakePlan(ans, lists, lastRace);
                Log.W("voice: heard \"" + h + "\" -> " + p.Log + " (" + Secs(sw) + ", " + pk + ")");
                lock (gate) { heard = h; plan = p.Words; say = p.Say; }
                if (p.Intent == "unknown") { Done(VoiceCore.DidntCatch + (h.Length > 0 ? " · " + h : ""), "", null); return; }
                if (VoiceCore.NeedsNoSession(p.Intent) && SessionOn()) { Done(VoiceCore.NotNow, "", "voice: " + p.Intent + " refused: a session is on"); return; }
                if (VoiceCore.NeedsSignIn(p.Intent) && !signedIn) { Done(VoiceCore.NotSignedIn, "", "voice: " + p.Intent + " refused: YouTube is not signed in"); return; }
                foreach (string[] c in p.Now) Press(c[0], c[1]);
                if (p.Page.Length > 0) Page(p.Page);
                Speak(my, p.Say);
                if (!p.Confirm) { Done(p.Words, "ok", null); return; }
                // 3 s on screen: a TALK press now cancels (Do bumps gen); nothing has moved yet
                SetState("confirm");
                Show(p.Words, "wait", ConfirmMs + 1000);
                DateTime until = DateTime.UtcNow.AddMilliseconds(ConfirmMs);
                while (DateTime.UtcNow < until) { if (!Live(my)) return; Thread.Sleep(50); }
                // a session that came on inside the window still stops a drive
                if (VoiceCore.NeedsNoSession(p.Intent) && SessionOn()) { StopSpeechIf(my); if (Live(my)) Done(VoiceCore.NotNow, "", "voice: " + p.Intent + " refused: a session is on"); return; }
                lock (gate)
                {
                    if (my != gen) return;
                    state = "done";
                }
                // W16-D: the first press the deck's own route refuses (or that fails) ends the line in words; the rest are not sent
                foreach (string[] c in p.Later)
                    if (Press(c[0], c[1]) != 200) { if (Live(my)) Done(VoiceCore.PressFailWords(p.Intent), "", null); return; }
            }
            catch (Exception ex) { if (Live(my)) Fail("VOICE · NO ANSWER", ex.GetType().Name + ": " + ex.Message); }
            finally { try { if (File.Exists(wav)) File.Delete(wav); } catch { } }
        }
        static string Secs(Stopwatch sw) { return (sw.ElapsedMilliseconds / 1000.0).ToString("0.0", CultureInfo.InvariantCulture) + " s"; }
        static void Fail(string words, string why) { Log.W("voice: " + why); SetState("failed"); lock (gate) plan = words; Show(words, "no", 0); }
        static void Done(string words, string kind, string logLine)
        {
            if (logLine != null) Log.W(logLine);
            SetState("done"); lock (gate) plan = words;
            Show(words, kind == "" ? "no" : kind, kind == "" ? 6000 : 0);
        }
        static string SafeLibrary() { try { Func<string> f = LibraryJson; return f != null ? f() : Library.Json(); } catch { return "{}"; } }
        static string SafeLists() { try { Func<string> f = ListsJson; return f != null ? f() : MyDrive.ListsJson(); } catch { return "{}"; } }
        // the same answer the Doctor's apps row and the deck's guards give: the sim app live, starting or loading, or the SDK in a session
        static bool SessionOn()
        {
            bool sdk = false; try { sdk = RigState.SessionOn; } catch { }
            return VoiceCore.SessionOn(Watch.SimState, sdk);
        }

        // ---- the mic: ffmpeg (dshow, 16 kHz mono) from the first press to the second, 10 s at most (ffmpeg's own -t) ----
        static bool Capture(string wav, int my, out string why)
        {
            why = null;
            try { if (File.Exists(wav)) File.Delete(wav); } catch { }
            string cap = TestMode ? Setting("voice_capture", "") : "";
            if (cap.StartsWith("file:", StringComparison.OrdinalIgnoreCase))
            {
                // test seam: the file stands in for the mic (copied, so the fixture itself is never deleted)
                string src = cap.Substring(5).Trim();
                if (!File.Exists(src)) { why = "NO MIC"; return false; }
                File.Copy(src, wav, true);
                return true;
            }
            string ff = Recorder.FfmpegExe;
            if (!File.Exists(ff)) { why = "NO RECORDER"; Log.W("voice: ffmpeg is missing (vault\\bin\\ffmpeg.exe)"); return false; }
            string mic = RigPage.MicName;
            if (mic.Length == 0) { foreach (RigPage.Mic m in RigPage.Mics()) if (m.Default) mic = m.Name; }
            if (mic.Length == 0) { List<RigPage.Mic> ms = RigPage.Mics(); if (ms.Count > 0) mic = ms[0].Name; }
            if (mic.Length == 0) { why = "NO MIC"; return false; }
            ProcessStartInfo psi = new ProcessStartInfo(ff, VoiceCore.FfmpegArgs(mic, wav));
            psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardError = true; psi.RedirectStandardInput = true;
            using (Process p = new Process())
            {
                p.StartInfo = psi;
                p.ErrorDataReceived += delegate (object o, DataReceivedEventArgs e) { };     // drained, so ffmpeg never blocks on a full pipe
                p.Start();
                try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
                p.BeginErrorReadLine();
                Stopwatch sw = Stopwatch.StartNew();
                // ffmpeg stops itself at 10 s; the second press (or a cancel) stops it sooner
                while (!p.HasExited && sw.ElapsedMilliseconds < VoiceCore.MaxListenSec * 1000 + 1500)
                {
                    bool stop;
                    lock (gate) stop = stopAsked || my != gen;
                    if (stop) break;
                    Thread.Sleep(50);
                }
                if (!p.HasExited)
                {
                    try { p.StandardInput.Write("q"); p.StandardInput.Flush(); } catch { }     // "q": ffmpeg closes the wav properly
                    if (!p.WaitForExit(3000)) { try { p.Kill(); } catch { } }
                }
                if (!File.Exists(wav) || new FileInfo(wav).Length < 2000) { if (my == gen) why = "NO MIC"; return false; }
            }
            return true;
        }

        // ---- the one request (20 s, no retries); the reason comes back in why (and the HTTP status, 0 = none), never the key ----
        static string Ask(string provider, string model, string key, string rules, string lists, string b64, out string why, out int status)
        {
            why = null; status = 0;
            string url = TestMode ? Setting("voice_url", "") : "";
            bool gem = provider == "gemini";
            if (url.Length == 0) url = gem ? VoiceCore.GeminiBase : VoiceCore.OpenAiUrl;
            if (gem) url = url.TrimEnd('/') + "/" + Uri.EscapeDataString(model) + ":generateContent";
            string body = gem ? VoiceCore.GeminiBody(rules, lists, b64) : VoiceCore.OpenAiBody(model, rules, lists, b64);
            try
            {
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "POST"; req.ContentType = "application/json"; req.Timeout = TimeoutMs; req.ReadWriteTimeout = TimeoutMs;
                req.Proxy = null;
                if (gem) req.Headers["x-goog-api-key"] = key; else req.Headers["Authorization"] = "Bearer " + key;
                byte[] data = Encoding.UTF8.GetBytes(body);
                req.ContentLength = data.Length;
                using (Stream s = req.GetRequestStream()) s.Write(data, 0, data.Length);
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse())
                using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8)) return rd.ReadToEnd();
            }
            catch (WebException ex)
            {
                HttpWebResponse r = ex.Response as HttpWebResponse;
                if (r != null) status = (int)r.StatusCode;
                why = r != null ? "HTTP " + (int)r.StatusCode : ex.Status == WebExceptionStatus.Timeout ? "timed out after " + (TimeoutMs / 1000) + " s" : ex.Status.ToString();
                return null;
            }
            catch (Exception ex) { why = ex.GetType().Name; return null; }
        }

        // ---- the presses: the deck's own /api/do (every guard applies); test mode only logs them ----
        // returns the answer code (200 = done; a refusal's own code, e.g. 409; -1 = no answer); the log line names it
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
                req.Timeout = 5000; req.Proxy = null; req.Headers["X-Paddock"] = "1";
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse()) { Log.W("voice: did " + line + " (" + (int)r.StatusCode + ")"); return (int)r.StatusCode; }
            }
            catch (WebException ex) { HttpWebResponse r = ex.Response as HttpWebResponse; Log.W("voice: " + line + " refused (" + (r != null ? ((int)r.StatusCode).ToString(CultureInfo.InvariantCulture) : ex.Status.ToString()) + ")"); return r != null ? (int)r.StatusCode : -1; }
            catch (Exception ex) { Log.W("voice: " + line + ": " + ex.Message); return -1; }
        }
        // a top-screen door: the same page request the deck's keys make (Nav, the "nav" state part)
        static void Page(string page)
        {
            if (TestMode) { lock (WouldDo) WouldDo.Add("nav=" + page); Log.W("voice: would do nav=" + page); return; }
            if (!Nav.Set(page)) Log.W("voice: page " + page + " refused (driving)");
        }

        // ---- Windows' own voice: the say text, 12 words; never while he is in the car (CrewChief owns the sound then) ----
        // test mode: what it would have said ("say: ...") and every cancel ("cancel"), in order; nothing is spoken
        public static readonly List<string> Spoken = new List<string>();
        static object synth;
        static void Speak(int my, string text)
        {
            if (string.IsNullOrEmpty(text)) return;
            if (TestMode) { lock (gate) { if (my == gen) lock (Spoken) Spoken.Add("say: " + text); } return; }
            if (Setting("voice_speak", "1") == "0" || Program.IsDriving) return;
            try
            {
                if (synth == null)
                {
                    Type t = Type.GetType("System.Speech.Synthesis.SpeechSynthesizer, System.Speech, Version=4.0.0.0, Culture=neutral, PublicKeyToken=31bf3856ad364e35");
                    if (t == null) { Log.W("voice: System.Speech is missing"); return; }
                    object s = Activator.CreateInstance(t);
                    t.GetMethod("SetOutputToDefaultAudioDevice").Invoke(s, null);
                    synth = s;
                }
                // under the gate: a cancel (which takes the gate) either comes first and this says nothing, or comes after and stops it
                lock (gate) { if (my != gen) return; synth.GetType().GetMethod("SpeakAsync", new[] { typeof(string) }).Invoke(synth, new object[] { text }); }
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
