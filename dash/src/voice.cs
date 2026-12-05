// TALK (W13-V1, docs/rework/1000x/PLAN.md section 18): one deck key; Peter speaks, the top screen shows what Paddock heard and will
// do, and it does it through the same /api/do presses the deck keys send (so every guard applies). Nothing to type, nothing to pick.
//   /api/do?c=talk&a=toggle   start listening; while listening: stop and send; while thinking or in the 3 s window: cancel
//   /api/do?c=talk&a=cancel   stop whatever is going on (nothing heard is sent, nothing planned is done)
//   /api/do?c=talk&a=status   the state, changes nothing
//   every answer: {"ok":bool,"say":"<the top-screen words, empty = nothing new>","voice":{the /api/voice object}}; 409 = refused
//   (VOICE · KEY NEEDED, VOICE · OFF), 400 = an argument it does not know
//   GET /api/voice  {"state":"off|ready|key|listening|thinking|confirm|done|failed","heard":"...","plan":"...","say":"...","provider":"openai|gemini|none|off"}
// ini (dash\irdash.ini): voice=on|off (default on), voice_key= (sk-... = OpenAI, AIza... = Gemini; empty: dash\voice.key, else KEY NEEDED),
//   voice_model= (default gpt-4o-mini-audio-preview / gemini-2.5-flash), voice_speak=1|0 (default 1: Windows' own voice says it back).
//   Test seams, only with PADDOCK_TEST=1: voice_capture=file:<wav> (no ffmpeg), voice_url=<pretend backend>; the dispatcher then logs
//   "voice: would do ..." and presses nothing.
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

        public static string Prompt(Lists l)
        {
            StringBuilder sb = new StringBuilder(2048);
            sb.Append("You control a sim racing rig by voice. Listen to the driver and answer with ONE JSON object and nothing else:\n");
            sb.Append("{\"heard\": \"<his words, lowercase>\", \"intent\": \"<one intent>\", \"args\": {...}, \"say\": \"<at most 12 words to say back>\"}\n");
            sb.Append("Intents and their args:\n");
            sb.Append("drive: {\"kind\": \"practice|race|ai race\", \"car\": \"<car>\", \"track\": \"<track>\", \"layout\": \"<layout or empty>\"} (no kind said = practice)\n");
            sb.Append("show: {\"page\": \"home|races|review|rig\"}\n");
            sb.Append("getout: {} (leave the car)\nrestart_race: {}\nagain: {} (drive the last race again)\n");
            sb.Append("volume: {\"dir\": \"up|down\"} (the game's volume)\nspotter: {\"dir\": \"up|down|off\"}\n");
            sb.Append("unknown: {} (anything else, or not sure)\n");
            sb.Append("Use the names exactly as written in these lists, or \"unknown\". Never invent a name.\n");
            sb.Append("Cars: ").Append(l.Cars.Count == 0 ? "none" : string.Join("; ", l.Cars.ToArray())).Append('\n');
            sb.Append("Tracks (layouts in brackets):");
            if (l.Tracks.Count == 0) sb.Append(" none");
            foreach (string t in l.Tracks)
            {
                List<string> ls; l.Layouts.TryGetValue(t, out ls);
                sb.Append("\n- ").Append(t);
                if (ls != null && ls.Count > 0) sb.Append(" (").Append(string.Join("; ", ls.ToArray())).Append(')');
            }
            sb.Append("\nTemperature is 0: be exact. JSON only.");
            return sb.ToString();
        }

        // OpenAI chat completions with the audio as an input_audio part (the key goes in the Authorization header, never here)
        public static string OpenAiBody(string model, string prompt, string b64)
        {
            return "{\"model\":" + Q(model) + ",\"modalities\":[\"text\"],\"temperature\":0,\"max_tokens\":200,\"messages\":[" +
                   "{\"role\":\"system\",\"content\":" + Q(prompt) + "}," +
                   "{\"role\":\"user\",\"content\":[{\"type\":\"input_audio\",\"input_audio\":{\"data\":" + Q(b64) + ",\"format\":\"wav\"}}]}]}";
        }
        // Gemini generateContent with the audio inline (the key goes in the x-goog-api-key header); no thinking, so 200 tokens are all answer
        public static string GeminiBody(string prompt, string b64)
        {
            return "{\"system_instruction\":{\"parts\":[{\"text\":" + Q(prompt) + "}]}," +
                   "\"contents\":[{\"role\":\"user\",\"parts\":[{\"inline_data\":{\"mime_type\":\"audio/wav\",\"data\":" + Q(b64) + "}}]}]," +
                   "\"generationConfig\":{\"temperature\":0,\"maxOutputTokens\":200,\"responseMimeType\":\"application/json\",\"thinkingConfig\":{\"thinkingBudget\":0}}}";
        }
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

        public static Plan MakePlan(Answer a, Lists l)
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
                        // the same presses MY DRIVE's lists send: the car (clears the track), the track, the layout; then START after 3 s
                        p.Now.Add(new[] { "mdpick", Id('c', car) }); p.Now.Add(new[] { "mdpick", Id('t', track) });
                        if (layout != null) p.Now.Add(new[] { "mdpick", Id('l', track + "|" + layout) });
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
                    Log.W("voice: cancelled");
                    Show("CANCELLED", "ok", 0);
                    return Answer(true, "CANCELLED");
                }
                if (state == "listening") { stopAsked = true; return Answer(true, "THINKING"); }
                if (p == "off") { state = "off"; Show("VOICE · OFF", "no", 0); code = 409; return Answer(false, "VOICE · OFF"); }
                if (p == "none") { state = "key"; Log.W("voice: no key (voice_key in irdash.ini)"); Show("VOICE · KEY NEEDED", "no", 0); code = 409; return Answer(false, "VOICE · KEY NEEDED"); }
                gen++; stopAsked = false; state = "listening"; heard = ""; plan = ""; say = "";
                int my = gen;
                Show("LISTENING", "wait", 16000);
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
                bool spoke = Capture(wav, my, out why);
                if (!Live(my)) return;
                if (why != null) { Fail("VOICE · " + why, "capture: " + why); return; }
                if (!spoke) { Done(VoiceCore.DidntCatch, "", "voice: nothing heard (silence)"); return; }
                SetState("thinking");
                Show("THINKING", "wait", 20000);
                string key = Key(), provider = VoiceCore.ProviderOf(key);
                string model = Setting("voice_model", ""); if (model.Length == 0) model = provider == "gemini" ? VoiceCore.GeminiModel : VoiceCore.OpenAiModel;
                VoiceCore.Lists lists = VoiceCore.ReadLists(SafeLists());
                string prompt = VoiceCore.Prompt(lists);
                string b64 = Convert.ToBase64String(File.ReadAllBytes(wav));
                sw.Start();
                string envelope = Ask(provider, model, key, prompt, b64, out why);
                sw.Stop();
                try { File.Delete(wav); } catch { }
                if (!Live(my)) return;
                if (envelope == null) { Fail("VOICE · NO ANSWER", "no answer from " + provider + " (" + why + ", " + Secs(sw) + ")"); return; }
                VoiceCore.Answer ans = VoiceCore.ReadAnswer(VoiceCore.ModelText(provider, envelope));
                VoiceCore.Plan p = VoiceCore.MakePlan(ans, lists);
                string h = VoiceCore.Heard(ans.Heard);
                Log.W("voice: heard \"" + h + "\" -> " + p.Log + " (" + Secs(sw) + ")");
                lock (gate) { heard = h; plan = p.Words; say = p.Say; }
                if (p.Intent == "unknown") { Done(VoiceCore.DidntCatch + (h.Length > 0 ? " · " + h : ""), "", null); return; }
                foreach (string[] c in p.Now) Press(c[0], c[1]);
                if (p.Page.Length > 0) Page(p.Page);
                Speak(p.Say);
                if (!p.Confirm) { Done(p.Words, "ok", null); return; }
                // 3 s on screen: a TALK press now cancels (Do bumps gen)
                SetState("confirm");
                Show(p.Words, "wait", ConfirmMs + 1000);
                DateTime until = DateTime.UtcNow.AddMilliseconds(ConfirmMs);
                while (DateTime.UtcNow < until) { if (!Live(my)) return; Thread.Sleep(50); }
                lock (gate)
                {
                    if (my != gen) return;
                    state = "done";
                }
                foreach (string[] c in p.Later) Press(c[0], c[1]);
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
        static string SafeLists() { try { Func<string> f = ListsJson; return f != null ? f() : MyDrive.ListsJson(); } catch { return "{}"; } }

        // ---- the mic: ffmpeg (dshow, 16 kHz mono) until the second press, 1.2 s of silence after speech, or 15 s ----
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
            if (!File.Exists(ff)) { why = "NO MIC"; Log.W("voice: ffmpeg is missing (vault\\bin\\ffmpeg.exe)"); return false; }
            string mic = RigPage.MicName;
            if (mic.Length == 0) { foreach (RigPage.Mic m in RigPage.Mics()) if (m.Default) mic = m.Name; }
            if (mic.Length == 0) { List<RigPage.Mic> ms = RigPage.Mics(); if (ms.Count > 0) mic = ms[0].Name; }
            if (mic.Length == 0) { why = "NO MIC"; return false; }
            ProcessStartInfo psi = new ProcessStartInfo(ff, "-hide_banner -nostats -f dshow -i audio=\"" + mic.Replace("\"", "") + "\" -t 15 -ac 1 -ar 16000 " +
                "-af silencedetect=n=-35dB:d=1.2 -y \"" + wav + "\"");
            psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardError = true; psi.RedirectStandardInput = true;
            bool spoke = false, silentAtStart = false, quiet = false;
            object lk = new object();
            using (Process p = new Process())
            {
                p.StartInfo = psi;
                p.ErrorDataReceived += delegate (object o, DataReceivedEventArgs e)
                {
                    string l = e.Data ?? "";
                    lock (lk)
                    {
                        int i = l.IndexOf("silence_start:", StringComparison.Ordinal);
                        if (i >= 0)
                        {
                            double t; double.TryParse(l.Substring(i + 14).Trim().Split(' ')[0], NumberStyles.Float, CultureInfo.InvariantCulture, out t);
                            if (t < 0.3 && !spoke) silentAtStart = true; else if (spoke) quiet = true;
                        }
                        if (l.IndexOf("silence_end:", StringComparison.Ordinal) >= 0) spoke = true;
                    }
                };
                p.Start();
                try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
                p.BeginErrorReadLine();
                Stopwatch sw = Stopwatch.StartNew();
                while (!p.HasExited && sw.ElapsedMilliseconds < 16500)
                {
                    bool stop;
                    lock (lk)
                    {
                        if (sw.ElapsedMilliseconds > 1600 && !silentAtStart) spoke = true;   // sound from the first moment: silencedetect never said silence
                        stop = quiet;
                    }
                    lock (gate) stop = stop || stopAsked || my != gen;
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
            lock (lk) return spoke;
        }

        // ---- the one request (20 s, no retries); the reason comes back in why, never the key ----
        static string Ask(string provider, string model, string key, string prompt, string b64, out string why)
        {
            why = null;
            string url = TestMode ? Setting("voice_url", "") : "";
            bool gem = provider == "gemini";
            if (url.Length == 0) url = gem ? VoiceCore.GeminiBase : VoiceCore.OpenAiUrl;
            if (gem) url = url.TrimEnd('/') + "/" + Uri.EscapeDataString(model) + ":generateContent";
            string body = gem ? VoiceCore.GeminiBody(prompt, b64) : VoiceCore.OpenAiBody(model, prompt, b64);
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
                why = r != null ? "HTTP " + (int)r.StatusCode : ex.Status == WebExceptionStatus.Timeout ? "timed out after " + (TimeoutMs / 1000) + " s" : ex.Status.ToString();
                return null;
            }
            catch (Exception ex) { why = ex.GetType().Name; return null; }
        }

        // ---- the presses: the deck's own /api/do (every guard applies); test mode only logs them ----
        static void Press(string c, string a)
        {
            string line = "c=" + c + (a.Length > 0 ? "&a=" + a : "");
            if (TestMode) { lock (WouldDo) WouldDo.Add(line); Log.W("voice: would do " + line); return; }
            try
            {
                string port = Setting("port", "8199");
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + port + "/api/do?c=" + Uri.EscapeDataString(c) + (a.Length > 0 ? "&a=" + Uri.EscapeDataString(a) : ""));
                req.Timeout = 5000; req.Proxy = null; req.Headers["X-Paddock"] = "1";
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse()) Log.W("voice: did " + line + " (" + (int)r.StatusCode + ")");
            }
            catch (WebException ex) { HttpWebResponse r = ex.Response as HttpWebResponse; Log.W("voice: " + line + " refused (" + (r != null ? ((int)r.StatusCode).ToString(CultureInfo.InvariantCulture) : ex.Status.ToString()) + ")"); }
            catch (Exception ex) { Log.W("voice: " + line + ": " + ex.Message); }
        }
        // a top-screen door: the same page request the deck's keys make (Nav, the "nav" state part)
        static void Page(string page)
        {
            if (TestMode) { lock (WouldDo) WouldDo.Add("nav=" + page); Log.W("voice: would do nav=" + page); return; }
            if (!Nav.Set(page)) Log.W("voice: page " + page + " refused (driving)");
        }

        // ---- Windows' own voice: the say text, 12 words; never while he is in the car (CrewChief owns the sound then) ----
        static object synth;
        static void Speak(string text)
        {
            if (string.IsNullOrEmpty(text) || TestMode || Setting("voice_speak", "1") == "0" || Program.IsDriving) return;
            try
            {
                if (synth == null)
                {
                    Type t = Type.GetType("System.Speech.Synthesis.SpeechSynthesizer, System.Speech, Version=4.0.0.0, Culture=neutral, PublicKeyToken=31bf3856ad364e35");
                    if (t == null) { Log.W("voice: System.Speech is missing"); return; }
                    synth = Activator.CreateInstance(t);
                    t.GetMethod("SetOutputToDefaultAudioDevice").Invoke(synth, null);
                }
                synth.GetType().GetMethod("SpeakAsync", new[] { typeof(string) }).Invoke(synth, new object[] { text });
            }
            catch (Exception ex) { Log.W("voice: speak: " + ex.Message); }
        }
    }
}
