// Entry point for tests\voice-test.ps1 only (W13-V1): compiled together with dash\src\*.cs (csc /main:IRDash.VoiceMain) into a
// throw-away exe in %TEMP%. PADDOCK_TEST=1 (set by the test): the mic is a wav file (voice_capture=file:), the one request goes to
// this program's own pretend backend on 127.0.0.1 (voice_url=), Windows' voice is silent and every press is only logged ("would do").
// It also runs irdash's real Server on a test port (never 8199) for /api/voice and /api/do?c=talk. No real mic, no cloud, no key.
//   voice.exe <server port> <backend port> <fixtures dir> <temp dir>
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class VoiceMain
    {
        static int pass, fail, port;
        static void Ok(string what, bool cond, string why) { if (cond) { pass++; Console.WriteLine("  ok   " + what); } else { fail++; Console.WriteLine("  FAIL " + what + (string.IsNullOrEmpty(why) ? "" : "  (" + why + ")")); } }
        static readonly JavaScriptSerializer J = new JavaScriptSerializer();
        static Dictionary<string, object> Obj(string j) { try { return J.DeserializeObject(j) as Dictionary<string, object>; } catch { return null; } }
        static string Sv(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) && v != null ? Convert.ToString(v) : ""; }

        // ---- the pretend model backend: one answer per request, in order; every request kept ----
        sealed class Req { public string Line = "", Body = ""; public Dictionary<string, string> H = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); }
        sealed class Res { public int Delay, Code = 200; public string Body = ""; }
        static readonly List<Req> got = new List<Req>();
        static readonly Queue<Res> answers = new Queue<Res>();
        static TcpListener backend;
        static void Backend(int bp)
        {
            backend = new TcpListener(IPAddress.Loopback, bp); backend.Start();
            Thread t = new Thread(delegate ()
            {
                while (true)
                {
                    TcpClient c; try { c = backend.AcceptTcpClient(); } catch { return; }
                    ThreadPool.QueueUserWorkItem(delegate { Serve(c); });
                }
            });
            t.IsBackground = true; t.Start();
        }
        static void Serve(TcpClient c)
        {
            try
            {
                using (c)
                {
                    NetworkStream s = c.GetStream();
                    MemoryStream head = new MemoryStream(); int b, m = 0;
                    while ((b = s.ReadByte()) >= 0) { head.WriteByte((byte)b); m = (b == '\r' || b == '\n') ? m + 1 : 0; if (m == 4) break; }
                    string[] lines = Encoding.ASCII.GetString(head.ToArray()).Split(new[] { "\r\n" }, StringSplitOptions.RemoveEmptyEntries);
                    Req r = new Req(); r.Line = lines.Length > 0 ? lines[0] : "";
                    for (int i = 1; i < lines.Length; i++) { int k = lines[i].IndexOf(':'); if (k > 0) r.H[lines[i].Substring(0, k).Trim()] = lines[i].Substring(k + 1).Trim(); }
                    string cl; int n = r.H.TryGetValue("Content-Length", out cl) ? int.Parse(cl) : 0;
                    byte[] body = new byte[n]; int at = 0; while (at < n) { int x = s.Read(body, at, n - at); if (x <= 0) break; at += x; }
                    r.Body = Encoding.UTF8.GetString(body, 0, at);
                    Res res; lock (got) { got.Add(r); res = answers.Count > 0 ? answers.Dequeue() : new Res { Code = 500, Body = "{}" }; }
                    if (res.Delay > 0) Thread.Sleep(res.Delay);
                    byte[] o = Encoding.UTF8.GetBytes(res.Body);
                    byte[] h = Encoding.ASCII.GetBytes("HTTP/1.1 " + res.Code + " X\r\nContent-Type: application/json\r\nContent-Length: " + o.Length + "\r\nConnection: close\r\n\r\n");
                    s.Write(h, 0, h.Length); s.Write(o, 0, o.Length);
                }
            }
            catch { }
        }
        static string OpenAiEnvelope(string text) { return "{\"id\":\"x\",\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":" + VoiceCore.Q(text) + "}}]}"; }
        static string GeminiEnvelope(string text) { return "{\"candidates\":[{\"content\":{\"role\":\"model\",\"parts\":[{\"text\":" + VoiceCore.Q(text) + "}]}}]}"; }
        static void Answer(string body, int delay, int code) { lock (got) answers.Enqueue(new Res { Body = body, Delay = delay, Code = code }); }
        static int Requests() { lock (got) return got.Count; }
        static Req Last() { lock (got) return got.Count > 0 ? got[got.Count - 1] : new Req(); }

        // ---- irdash's real Server on the test port ----
        static string[] Get(string target)
        {
            using (TcpClient c = new TcpClient("127.0.0.1", port))
            {
                c.ReceiveTimeout = 5000;
                NetworkStream s = c.GetStream();
                byte[] req = Encoding.ASCII.GetBytes("GET " + target + " HTTP/1.1\r\nHost: localhost:" + port + "\r\nX-Paddock: 1\r\nConnection: close\r\n\r\n");
                s.Write(req, 0, req.Length);
                MemoryStream ms = new MemoryStream(); byte[] b = new byte[8192]; int n;
                try { while ((n = s.Read(b, 0, b.Length)) > 0) ms.Write(b, 0, n); } catch (IOException) { }
                string all = Encoding.UTF8.GetString(ms.ToArray());
                int h = all.IndexOf("\r\n\r\n", StringComparison.Ordinal);
                return new[] { all.Length > 12 ? all.Substring(9, 3) : "0", h >= 0 ? all.Substring(h + 4) : "" };
            }
        }

        static string ini, wav, fixtures;
        // the ini reader takes the first line of a key (as RigPage.Get and Config.SetKey do), so a test that wants another mic file gives it here
        static void Ini(string lines) { Ini(lines, "one-second.wav"); }
        static void Ini(string lines, string mic) { File.WriteAllText(ini, "; throw-away (tests\\voice-test.ps1)\r\nvoice_capture=file:" + Path.Combine(fixtures, mic) + "\r\nvoice_speak=0\r\n" + lines); }
        static string State() { return Sv(Obj(Voice.Json()), "state"); }
        static bool WaitState(string want, int ms) { DateTime until = DateTime.UtcNow.AddMilliseconds(ms); while (DateTime.UtcNow < until) { if (State() == want) return true; Thread.Sleep(20); } return State() == want; }
        static Dictionary<string, object> Msg() { return Obj(KeyMsg.Current()); }
        static List<string> Did() { lock (Voice.WouldDo) return new List<string>(Voice.WouldDo); }
        static void Clear() { lock (Voice.WouldDo) Voice.WouldDo.Clear(); }
        static string Press(string a) { int code; string j = Voice.Do(a, out code); return code + " " + j; }
        static void Gap() { Thread.Sleep(1100); }     // TALK's own repeat rule: a second toggle within 1 s is the same press
        // W25-B: one whole press with a pretend answer that goes at once (or is refused): the top-screen words once it settles
        static string One(string answerJson)
        {
            Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(answerJson), 0, 200);
            Press("toggle");
            WaitState("done", 8000); Thread.Sleep(300);
            return Sv(Msg(), "text");
        }
        static List<string> Said() { lock (Voice.Spoken) return new List<string>(Voice.Spoken); }
        static List<string> Says() { List<string> r = new List<string>(); foreach (string x in Said()) if (x.StartsWith("say: ", StringComparison.Ordinal)) r.Add(x); return r; }     // the words said, without the barge-in cancels
        static string LogText() { Log.Flush(3000); return File.ReadAllText(Log.FilePath); }
        static int CountOf(string text, string part) { int n = 0, at = 0; while ((at = text.IndexOf(part, at, StringComparison.Ordinal)) >= 0) { n++; at += part.Length; } return n; }
        // W25-A: a stand-in for System.Speech's synthesizer: the same two members voice.cs reaches by reflection (no speaker, nothing real)
        public sealed class FakeSynth
        {
            public int Rate { get; set; }
            public string Chosen = "";
            public void SelectVoice(string name) { if (name == "Missing Voice") throw new ArgumentException("not installed"); Chosen = name; }
        }
        static int Left() { return Directory.GetFiles(Path.GetDirectoryName(wav), "paddock-voice-*.wav").Length; }     // W25-A: the per-press wavs left behind
        static void ClearSaid() { lock (Voice.Spoken) Voice.Spoken.Clear(); }
        static List<string> Tones() { lock (Voice.Tones) return new List<string>(Voice.Tones); }
        static void ClearTones() { lock (Voice.Tones) Voice.Tones.Clear(); }
        // the presses after the window are made just after the state turns done: wait for them
        static bool WaitDid(int n, int ms) { DateTime until = DateTime.UtcNow.AddMilliseconds(ms); while (DateTime.UtcNow < until && Did().Count < n) Thread.Sleep(20); return Did().Count == n; }
        // the three examples in the rules: each answer reads as drive, show, unknown
        static bool ExamplesRead(string rules)
        {
            List<string> got = new List<string>();
            foreach (string line in rules.Split('\n')) { int i = line.IndexOf(" -> {", StringComparison.Ordinal); if (i > 0) got.Add(VoiceCore.ReadAnswer(line.Substring(i + 4)).Intent); }
            return string.Join(",", got.ToArray()) == "drive,show,unknown";
        }

        // W15-C: the library fixtures (tests\fixtures\voice\library-*.json) and how often the voice read the library
        const string RaceId = "20261204-201500-road-america";
        static string libLast, libNone, libOut, libNow;
        static int libReads;
        static string Ans(string intent) { return "{\"heard\":\"" + intent + " my last race\",\"intent\":\"" + intent + "\",\"args\":{},\"say\":\"Okay.\"}"; }

        static int Main(string[] a)
        {
            port = int.Parse(a[0]); int bp = int.Parse(a[1]); fixtures = a[2]; string tmp = a[3];
            ini = Path.Combine(tmp, "irdash.ini"); wav = Path.Combine(tmp, "paddock-voice.wav");
            Log.FilePath = Path.Combine(tmp, "voice-test.log");
            string lists = File.ReadAllText(Path.Combine(fixtures, "lists.json"));
            string drive = File.ReadAllText(Path.Combine(fixtures, "answer-drive.json")).Trim(), show = File.ReadAllText(Path.Combine(fixtures, "answer-show.json")).Trim(),
                   unknown = File.ReadAllText(Path.Combine(fixtures, "answer-unknown.json")).Trim();
            byte[] wavBytes = File.ReadAllBytes(Path.Combine(fixtures, "one-second.wav"));
            string b64 = Convert.ToBase64String(wavBytes);
            libLast = File.ReadAllText(Path.Combine(fixtures, "library-last.json")); libNone = File.ReadAllText(Path.Combine(fixtures, "library-none.json"));
            libOut = File.ReadAllText(Path.Combine(fixtures, "library-signedout.json")); libNow = libLast;
            string listsRecent = File.ReadAllText(Path.Combine(fixtures, "lists-recent.json"));
            List<string[]> errors = new List<string[]>();
            foreach (string l in File.ReadAllLines(Path.Combine(fixtures, "errors.list"), Encoding.UTF8)) { string[] e = l.Split(new[] { '|' }, 3); if (e.Length == 3) errors.Add(e); }
            try
            {
                Console.WriteLine("Section 1. the pure part (prompt, bodies, reader, plan)");
                Ok("the fixture wav is 1 s of 16 kHz mono 16-bit (32044 bytes, RIFF/WAVE)", wavBytes.Length == 32044 && Encoding.ASCII.GetString(wavBytes, 0, 4) == "RIFF" && BitConverter.ToInt32(wavBytes, 24) == 16000 && BitConverter.ToInt16(wavBytes, 22) == 1, wavBytes.Length.ToString());
                VoiceCore.Lists L = VoiceCore.ReadLists(lists);
                Ok("MY DRIVE's lists read: 3 cars, 3 tracks, Road America's two layouts", L.Cars.Count == 3 && L.Tracks.Count == 3 && L.Layouts["Road America"].Count == 2, L.Cars.Count + "/" + L.Tracks.Count);
                string prompt = VoiceCore.Rules, listsText = VoiceCore.ListsText(L);
                bool allNames = true; foreach (string n in new[] { "Toyota GR86", "Mazda MX-5 Cup", "BMW Z4 GT3", "Road America (Full Course; Bend)", "Virginia International Raceway (North; Full Course)", "Lime Rock Park (Grand Prix)" }) if (listsText.IndexOf(n, StringComparison.Ordinal) < 0) allNames = false;
                Ok("the text part holds his cars and his tracks with their layouts", allNames, listsText);
                Ok("the rules name the kinds, the pages, every intent, the JSON shape and \"answer unknown\"", prompt.Contains("practice|race|ai race") && prompt.Contains("home|races|review|rig") &&
                    prompt.Contains("drive:") && prompt.Contains("show:") && prompt.Contains("getout:") && prompt.Contains("restart_race:") && prompt.Contains("again:") && prompt.Contains("volume:") && prompt.Contains("spotter:") &&
                    prompt.Contains("\"heard\"") && prompt.Contains("\"intent\"") && prompt.Contains("\"args\"") && prompt.Contains("\"say\"") && prompt.Contains("or answer unknown") && prompt.EndsWith("JSON only."), "");
                Ok("prompt v2: restart_race and again are two intents with their meanings", prompt.Contains("restart_race: {} (restart the race he is in right now") && prompt.Contains("again: {} (after a race: start the last race again"), "");
                Ok("prompt v2: the noise rule (answer unknown for noise or silence)", prompt.Contains("Answer unknown for noise or silence"), "");
                Ok("prompt v2: three examples: a drive, a page and a mishear that answers unknown",
                    prompt.Contains("\"intent\": \"drive\", \"args\": {\"kind\": \"practice\", \"car\": \"Toyota GR86\"") && prompt.Contains("\"intent\": \"show\", \"args\": {\"page\": \"rig\"}") &&
                    prompt.Contains("(a mishear, not clear) -> {\"heard\": \"rest art the rice\", \"intent\": \"unknown\"") && System.Text.RegularExpressions.Regex.Matches(prompt, " -> \\{").Count == 3, "");
                Ok("prompt v2: every example answer is JSON the reader takes", ExamplesRead(prompt), "");
                Ok("an empty list says none (no names to invent)", VoiceCore.ListsText(VoiceCore.ReadLists("{}")).Contains("Cars: none") && VoiceCore.ListsText(VoiceCore.ReadLists("not json")).Contains("Tracks (layouts in brackets): none"), "");

                object ob = VoiceCore.Parse(VoiceCore.OpenAiBody(VoiceCore.OpenAiModel, prompt, listsText, b64));
                Ok("OpenAI body: model gpt-4o-mini-audio-preview, temperature 0, max_tokens 500, reasoning none, the rules as system, his lists as a text part, then the wav as input_audio (base64, wav)",
                    VoiceCore.S(ob, "model") == "gpt-4o-mini-audio-preview" && VoiceCore.S(ob, "temperature") == "0" && VoiceCore.S(ob, "max_tokens") == "500" &&
                    VoiceCore.S(ob, "reasoning.effort") == "none" &&
                    VoiceCore.S(ob, "messages.0.role") == "system" && VoiceCore.S(ob, "messages.0.content") == prompt && VoiceCore.S(ob, "messages.1.content.0.type") == "text" && VoiceCore.S(ob, "messages.1.content.0.text") == listsText &&
                    VoiceCore.S(ob, "messages.1.content.1.type") == "input_audio" &&
                    VoiceCore.S(ob, "messages.1.content.1.input_audio.data") == b64 && VoiceCore.S(ob, "messages.1.content.1.input_audio.format") == "wav", "");
                object gb = VoiceCore.Parse(VoiceCore.GeminiBody(prompt, listsText, b64));
                Ok("Gemini body: the same rules as system_instruction, the same lists text part, inline_data audio/wav base64, temperature 0, 200 tokens, JSON out, no thinking",
                    VoiceCore.S(gb, "system_instruction.parts.0.text") == prompt && VoiceCore.S(gb, "contents.0.parts.0.text") == listsText && VoiceCore.S(gb, "contents.0.parts.1.inline_data.mime_type") == "audio/wav" &&
                    VoiceCore.S(gb, "contents.0.parts.1.inline_data.data") == b64 && VoiceCore.S(gb, "generationConfig.temperature") == "0" && VoiceCore.S(gb, "generationConfig.maxOutputTokens") == "200" &&
                    VoiceCore.S(gb, "generationConfig.responseMimeType") == "application/json" && VoiceCore.S(gb, "generationConfig.thinkingConfig.thinkingBudget") == "0", "");
                Ok("the provider comes from the key: sk-... OpenAI, AIza... Gemini, empty none", VoiceCore.ProviderOf("sk-proj-abc") == "openai" && VoiceCore.ProviderOf(" AIzaXYZ ") == "gemini" && VoiceCore.ProviderOf("") == "none" && VoiceCore.ProviderOf(null) == "none", "");
                Ok("the model text out of each provider's answer", VoiceCore.ModelText("openai", OpenAiEnvelope("hi")) == "hi" && VoiceCore.ModelText("gemini", GeminiEnvelope("yo")) == "yo" && VoiceCore.ModelText("openai", "junk") == "", "");

                VoiceCore.Answer ans = VoiceCore.ReadAnswer("```json\n" + drive + "\n```");
                Ok("the answer inside a code fence is read: drive, car, track, layout, kind, heard, say", ans.Intent == "drive" && ans.Args["car"] == "Toyota GR86" && ans.Args["track"] == "Road America" && ans.Args["layout"] == "Full Course" && ans.Args["kind"] == "practice" && ans.Heard == "practice at road america in the gr86" && ans.Say.StartsWith("Road America"), ans.Intent);
                Ok("a sentence around the JSON, escapes and unicode are read too", VoiceCore.ReadAnswer("Sure! {\"heard\":\"a \\\"b\\\" \\u00e9\",\"intent\":\"Show\",\"args\":{\"page\":\"rig\"}} done").Heard == "a \"b\" \u00e9" && VoiceCore.ReadAnswer("{\"intent\":\"Show\"}").Intent == "show", "");
                Ok("no JSON, broken JSON or no intent = unknown", VoiceCore.ReadAnswer("I cannot help").Intent == "unknown" && VoiceCore.ReadAnswer("{\"intent\": \"drive\", ").Intent == "unknown" && VoiceCore.ReadAnswer("{\"heard\":\"x\"}").Intent == "unknown" && VoiceCore.ReadAnswer(null).Intent == "unknown", "");
                Ok("zero AI tell: a chat opener is cut from the say, a ! becomes a full stop", VoiceCore.CleanSay("Sure, showing the rig page!", "show") == "Showing the rig page." && VoiceCore.CleanSay("Absolutely. Of course, pausing!", "pause") == "Pausing." && VoiceCore.CleanSay("No problem, fuel to the finish", "fuel") == "Fuel to the finish", "");
                Ok("zero AI tell: a say with I, we, your or a question falls back to the intent's fixed say, or nothing", VoiceCore.CleanSay("I'll replay that for you", "replay") == "Replaying." && VoiceCore.CleanSay("Okay, got it. We are pausing", "pause") == "Pausing." && VoiceCore.CleanSay("Did you want your last race?", "show") == "" && VoiceCore.CleanSay("Sure!", "unknown") == "", "");
                Ok("zero AI tell: ReadAnswer applies it to the model's JSON (no API is called)", VoiceCore.ReadAnswer("{\"heard\":\"pause\",\"intent\":\"pause\",\"args\":{},\"say\":\"Got it! I'm pausing now\"}").Say == "Pausing." && VoiceCore.ReadAnswer("{\"heard\":\"x\",\"intent\":\"show\",\"args\":{\"page\":\"rig\"},\"say\":\"Rig page.\"}").Say == "Rig page.", "");

                VoiceCore.Plan p = VoiceCore.MakePlan(ans, L);
                Ok("MY DRIVE's ids: the same hash (the real recent id of GR86 at Road America is r6d620960)", VoiceCore.Id('r', "Toyota GR86|Road America") == "r6d620960", VoiceCore.Id('r', "Toyota GR86|Road America"));
                Ok("drive practice: nothing now; after the 3 s window the car, the track, the layout (MY DRIVE's mdpick), then START (mdstart)",
                    p.Intent == "drive" && p.Confirm && p.Now.Count == 0 && p.Later.Count == 4 && p.Later[0][0] == "mdpick" && p.Later[0][1] == VoiceCore.Id('c', "Toyota GR86") && p.Later[1][1] == VoiceCore.Id('t', "Road America") &&
                    p.Later[2][1] == VoiceCore.Id('l', "Road America|Full Course") && p.Later[3][0] == "mdstart", p.Log);
                Ok("drive words: DRIVE · PRACTICE · GR86 · ROAD AMERICA · FULL COURSE (labels, caps, dots)", p.Words == "DRIVE \u00b7 PRACTICE \u00b7 GR86 \u00b7 ROAD AMERICA \u00b7 FULL COURSE", p.Words);
                Ok("say back: the model's words, 12 at most", p.Say == "Road America, GR86, practice. Starting." && VoiceCore.Words12("one two three four five six seven eight nine ten eleven twelve thirteen") == "one two three four five six seven eight nine ten eleven twelve", p.Say);
                VoiceCore.Answer ai = VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"kind\":\"AI race\",\"car\":\"mazda mx-5 cup\",\"track\":\"Virginia International Raceway\",\"layout\":\"unknown\"}}");
                VoiceCore.Plan pa = VoiceCore.MakePlan(ai, L);
                Ok("drive an AI race: names matched without case, no layout said = none picked, the AI RACE screen's START (ailevel start)", pa.Intent == "drive" && pa.Now.Count == 0 && pa.Later.Count == 3 && pa.Later[2][0] == "ailevel" && pa.Later[2][1] == "start" && pa.Words == "DRIVE \u00b7 AI RACE \u00b7 MX-5 CUP \u00b7 VIRGINIA", pa.Words);
                Ok("a car or track not in his lists, or \"unknown\" = DIDN'T CATCH THAT, nothing pressed",
                    VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"Ferrari 499P\",\"track\":\"Road America\"}}"), L).Intent == "unknown" &&
                    VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"Toyota GR86\",\"track\":\"unknown\"}}"), L).Later.Count == 0, "");
                VoiceCore.Plan ps = VoiceCore.MakePlan(VoiceCore.ReadAnswer(show), L);
                Ok("show rig: the page at once (no window), words RIG", ps.Intent == "show" && ps.Page == "rig" && !ps.Confirm && ps.Now.Count == 0 && ps.Words == "RIG", ps.Words);
                Ok("show a page that is not a door = unknown", VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"show\",\"args\":{\"page\":\"garage\"}}"), L).Intent == "unknown", "");
                VoiceCore.Plan pv = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"volume\",\"args\":{\"dir\":\"up\"}}"), L), pso = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"spotter\",\"args\":{\"dir\":\"off\"}}"), L);
                Ok("volume up = the VOL key's own press (sndvol sim:+5) at once; spotter off = SPOTTER's mute (sndmute spotter)", pv.Now.Count == 1 && pv.Now[0][0] == "sndvol" && pv.Now[0][1] == "sim:+5" && !pv.Confirm && pso.Now[0][0] == "sndmute" && pso.Now[0][1] == "spotter" && pso.Words == "SPOTTER \u00b7 OFF", pv.Words);
                VoiceCore.Plan pg = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"getout\"}"), L), pr = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"restart race\"}"), L), pg2 = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"again\"}"), L);
                Ok("getout / restart_race / again: the deck's GET OUT (at once, W25-B), RESTART RACE and HOME's AGAIN (after the 3 s window)", !pg.Confirm && pg.Now.Count == 1 && pg.Now[0][0] == "key" && pg.Now[0][1] == "get-out" && pg.Say == "Getting out." && pr.Confirm && pr.Later[0][1] == "restart-race" && pg2.Confirm && pg2.Later[0][0] == "airace" && pg2.Later[0][1] == "again", pr.Intent);
                Ok("share, highlights and watch with no race, and anything else = unknown", VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"highlights\"}"), L).Intent == "unknown" && VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"share\"}"), L, "").Intent == "unknown" &&
                    VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"watch\"}"), L, null).Intent == "unknown" && VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"volume\",\"args\":{\"dir\":\"max\"}}"), L).Intent == "unknown", "");

                // W15-C: share, highlights and watch of the last race
                Ok("W15-C prompt: the three intents with their meanings", prompt.Contains("share: {} (put the last race on YouTube)\n") && prompt.Contains("highlights: {} (make and share the last race's highlights on YouTube)\n") && prompt.Contains("watch: {} (play the last race on the top screen)\n") && prompt.IndexOf("watch:", StringComparison.Ordinal) < prompt.IndexOf("unknown: {}", StringComparison.Ordinal), "");
                bool si;
                string lastId = VoiceCore.LastRaceId(libLast, out si); bool si2; string noneId = VoiceCore.LastRaceId(libNone, out si2); bool si3; VoiceCore.LastRaceId(libOut, out si3); bool si4;
                Ok("W15-C: the last race is the library's first race item, signed in from its youtube tile; none = \"\"; junk = \"\", not signed in", lastId == RaceId && si && noneId == "" && si2 && !si3 && VoiceCore.LastRaceId("junk", out si4) == "" && !si4, lastId);
                VoiceCore.Plan psh = VoiceCore.MakePlan(VoiceCore.ReadAnswer(Ans("share")), L, RaceId), phl = VoiceCore.MakePlan(VoiceCore.ReadAnswer(Ans("highlights")), L, RaceId), pw = VoiceCore.MakePlan(VoiceCore.ReadAnswer(Ans("watch")), L, RaceId);
                Ok("W15-C plans: raceshare <id> and raceshare <id>:h after the 3 s window; W25-B racewatch <id> at once (watching changes nothing)",
                    psh.Confirm && phl.Confirm && !pw.Confirm && psh.Now.Count == 0 && phl.Now.Count == 0 && pw.Later.Count == 0 && psh.Later.Count == 1 && phl.Later.Count == 1 && pw.Now.Count == 1 &&
                    psh.Later[0][0] == "raceshare" && psh.Later[0][1] == RaceId && phl.Later[0][0] == "raceshare" && phl.Later[0][1] == RaceId + ":h" && pw.Now[0][0] == "racewatch" && pw.Now[0][1] == RaceId, psh.Log + " / " + phl.Log + " / " + pw.Log);
                Ok("W15-C words: SHARE · LAST RACE, HIGHLIGHTS · LAST RACE, WATCH · LAST RACE; the say text short",
                    psh.Words == "SHARE · LAST RACE" && phl.Words == "HIGHLIGHTS · LAST RACE" && pw.Words == "WATCH · LAST RACE" && psh.Say == "Sharing the last race." && phl.Say == "Sharing the highlights." && pw.Say == "Playing the last race.", psh.Words + " | " + phl.Words + " | " + pw.Words);
                Ok("W15-C: share, highlights and watch wait for no session; share and highlights need the sign-in, watch does not",
                    VoiceCore.NeedsNoSession("share") && VoiceCore.NeedsNoSession("highlights") && VoiceCore.NeedsNoSession("watch") && VoiceCore.NeedsSignIn("share") && VoiceCore.NeedsSignIn("highlights") && !VoiceCore.NeedsSignIn("watch") && VoiceCore.NotSignedIn == "VOICE · NOT SIGNED IN", "");
                string h = VoiceCore.Heard("  What is the WEATHER like on Mars this afternoon and will it rain on the track later ");
                Ok("his words: one lowercase line, 60 characters at most, cut at a word (" + h + ")", h.Length <= 60 && h == h.ToLowerInvariant() && h.StartsWith("what is the weather") && !h.EndsWith(" "), h);

                string fa = VoiceCore.FfmpegArgs("Mic (Rode \"NT\")", "C:\\t\\v.wav");
                Ok("ffmpeg's arguments: dshow, the mic (quotes dropped), the 10 s cap (-t 10), 16 kHz mono, no silence rule", fa == "-hide_banner -nostats -f dshow -audio_buffer_size 50 -i audio=\"Mic (Rode NT)\" -t 10 -ac 1 -ar 16000 -flush_packets 1 -y \"C:\\t\\v.wav\"" && VoiceCore.MaxListenSec == 10 && fa.IndexOf("silencedetect", StringComparison.Ordinal) < 0, fa);
                byte[] silentBytes = File.ReadAllBytes(Path.Combine(fixtures, "silent.wav"));
                double pkLoud = VoiceCore.PeakPercent(wavBytes), pkQuiet = VoiceCore.PeakPercent(silentBytes);
                Ok("the peak from the samples: the tone fixture 18 %, the quiet room fixture under the 2 % floor", VoiceCore.PeakWords(pkLoud) == "peak 18 %" && pkQuiet >= 0 && pkQuiet < VoiceCore.SilenceFloorPct && VoiceCore.SilenceFloorPct == 2.0, pkLoud + " / " + pkQuiet);
                byte[] full = (byte[])wavBytes.Clone(); full[44] = 0x00; full[45] = 0x80;     // one sample at -32768
                Ok("a full-scale sample is 100 %; not a wav or not 16-bit = -1 (sent as is, peak ?)", Math.Abs(VoiceCore.PeakPercent(full) - 100.0) < 0.001 && VoiceCore.PeakPercent(Encoding.ASCII.GetBytes("not a wav at all")) == -1 && VoiceCore.PeakWords(-1) == "peak ?", "");
                byte[] cut = new byte[1044]; Array.Copy(wavBytes, cut, 1044);
                Ok("a wav cut short (ffmpeg stopped hard, the data size says more) still reads its samples", VoiceCore.PeakPercent(cut) > 0, "");
                // W19-A: the error body's code decides the words (tests\fixtures\voice\errors.list: status|words|body)
                foreach (string[] e in errors)
                {
                    int st = int.Parse(e[0]); string code = VoiceCore.ErrorCode(e[2]), w = VoiceCore.FailWords(st, code);
                    Ok("W19-A provider words: HTTP " + st + " " + (code.Length > 0 ? code : "(no code)") + " = " + e[1] + " (only the code is kept, never the message)", w == e[1] && code.IndexOf("BODYTEXT", StringComparison.Ordinal) < 0 && code.Length <= 40, w + " / " + code);
                }
                Ok("W19-A provider words with no body: 401 / 403 KEY WRONG, 402 NO CREDIT, 429 BUSY, 404 MODEL, 0 and 500 NO ANSWER",
                    VoiceCore.FailWords(401, "") == "KEY WRONG \u00b7 PASTE AGAIN" && VoiceCore.FailWords(403, null) == "KEY WRONG \u00b7 PASTE AGAIN" && VoiceCore.FailWords(402, "") == "NO CREDIT \u00b7 TOP UP" &&
                    VoiceCore.FailWords(429, "") == "VOICE \u00b7 BUSY \u00b7 TRY AGAIN" && VoiceCore.FailWords(404, "") == "VOICE \u00b7 MODEL \u00b7 NO ACCESS" && VoiceCore.FailWords(500, "") == "NO ANSWER \u00b7 TRY AGAIN" && VoiceCore.FailWords(0, "") == "NO ANSWER \u00b7 TRY AGAIN", "");
                Ok("W19-A the error code: letters, digits, _ . - only (a hostile code is cut down), \"\" for junk", VoiceCore.ErrorCode("{\"error\":{\"code\":\"bad code <script> with spaces\"}}") == "badcodescriptwithspaces" && VoiceCore.ErrorCode("junk") == "" && VoiceCore.ErrorCode(null) == "", VoiceCore.ErrorCode("{\"error\":{\"code\":\"bad code <script> with spaces\"}}"));

                // W19-A: the mic from ffmpeg's own list (tests\fixtures\voice\devices-*.stderr: new ffmpeg, old ffmpeg, this rig today)
                List<string> dn = VoiceCore.ParseDevices(File.ReadAllText(Path.Combine(fixtures, "devices-new.stderr"))), dold = VoiceCore.ParseDevices(File.ReadAllText(Path.Combine(fixtures, "devices-old.stderr"))),
                             dnone = VoiceCore.ParseDevices(File.ReadAllText(Path.Combine(fixtures, "devices-none.stderr")));
                Ok("W19-A devices, new ffmpeg: the two (audio) lines, not the camera, not the Alternative names", dn.Count == 2 && dn[0] == "Microphone (Arctis Nova Pro Wir" && dn[1] == "Line In (Realtek(R) Audio)", string.Join(" | ", dn.ToArray()));
                Ok("W19-A devices, old ffmpeg: the names under DirectShow audio devices only", dold.Count == 1 && dold[0] == "Headset Microphone (Arctis Nova Pro Wireless)", string.Join(" | ", dold.ToArray()));
                Ok("W19-A devices, this rig today (Could not enumerate audio only devices): none", dnone.Count == 0 && VoiceCore.ParseDevices(null).Count == 0 && VoiceCore.ParseDevices("").Count == 0, dnone.Count.ToString());
                Ok("W19-A the MIC setting's match: the registry name finds dshow's cut-short name (near match)", VoiceCore.PickMic(dn, "Microphone (Arctis Nova Pro Wireless)") == "Microphone (Arctis Nova Pro Wir", VoiceCore.PickMic(dn, "Microphone (Arctis Nova Pro Wireless)"));
                Ok("W19-A the match: exact first, then any case, then a part of the name", VoiceCore.PickMic(dn, "Line In (Realtek(R) Audio)") == "Line In (Realtek(R) Audio)" && VoiceCore.PickMic(dn, "line in (realtek(r) audio)") == "Line In (Realtek(R) Audio)" && VoiceCore.PickMic(dn, "realtek") == "Line In (Realtek(R) Audio)" && VoiceCore.PickMic(dold, "Arctis Nova Pro") == "Headset Microphone (Arctis Nova Pro Wireless)", "");
                Ok("W19-A no setting or no match: the first capture device; no device at all: null", VoiceCore.PickMic(dn, "") == dn[0] && VoiceCore.PickMic(dn, "Blue Yeti") == dn[0] && VoiceCore.PickMic(dnone, "Blue Yeti") == null && VoiceCore.PickMic(null, "") == null, "");
                Ok("W19-A the device list is ffmpeg -hide_banner -list_devices true -f dshow -i dummy", VoiceCore.ListDevicesArgs == "-hide_banner -list_devices true -f dshow -i dummy", "");
                Ok("W19-A the thresholds: past the 44-byte header = open, 3,200 bytes = 100 ms at 16 kHz mono, 1.5 s to open", VoiceCore.WavHeader == 44 && VoiceCore.MinAudioBytes == 3200 && VoiceCore.StartWaitMs == 1500, "");

                // W22-A: the real ffmpeg 7 listing shape (UTF-8, an accented name, "(audio, video)" and "(none)" lines) and the capture's flags
                List<string> d7 = VoiceCore.ParseDevices(File.ReadAllText(Path.Combine(fixtures, "devices-ffmpeg7.stderr"), new UTF8Encoding(false)));
                Ok("W22-A devices, ffmpeg 7 listing: the accented name whole, the (audio, video) device in, the camera and the (none) line out", d7.Count == 2 && d7[0] == "Micr\u00f3fono (Realtek(R) Audio)" && d7[1] == "Game Capture HD60 X", string.Join(" | ", d7.ToArray()));
                byte[] f7 = File.ReadAllBytes(Path.Combine(fixtures, "devices-ffmpeg7.stderr"));
                Ok("W22-A the ffmpeg 7 fixture is UTF-8 without a BOM (the listing is read as UTF-8)", !(f7.Length > 2 && f7[0] == 0xEF && f7[1] == 0xBB) && Encoding.UTF8.GetString(f7).Contains("Micr\u00f3fono"), "");
                string fa2 = VoiceCore.FfmpegArgs("Mic", "C:\\t\\v.wav");
                int iAbs = fa2.IndexOf("-audio_buffer_size 50", StringComparison.Ordinal), iIn = fa2.IndexOf(" -i ", StringComparison.Ordinal), iFl = fa2.IndexOf("-flush_packets 1", StringComparison.Ordinal);
                Ok("W22-A ffmpeg carries -audio_buffer_size 50 before -i (dshow's input option) and -flush_packets 1 before the output, so the wav grows at once", iAbs > 0 && iAbs < iIn && iFl > iIn && iFl < fa2.IndexOf(" -y ", StringComparison.Ordinal), fa2);
                Ok("W22-A the listing is cut off at 1.5 s and STARTING outlasts it (cap + open time + margin)", VoiceCore.ListCapMs == 1500 && VoiceCore.StartingMs == 3500, VoiceCore.StartingMs + "");
                Ok("W22-A the stderr tail: the last three non-empty lines, 160 characters each", VoiceCore.StderrTail(new List<string>(new[] { "a", "b", "", "c", "d" })) == "b | c | d" && VoiceCore.StderrTail(new List<string>(new[] { new string('x', 200) })).Length == 160 && VoiceCore.StderrTail(null) == "", "");
                Ok("W22-A the pick is matched for an exact, any-case or part name, fallback for a mismatch or no setting", VoiceCore.MicMatched(dn, "Line In (Realtek(R) Audio)", "Line In (Realtek(R) Audio)") && VoiceCore.MicMatched(dn, "realtek", "Line In (Realtek(R) Audio)") && !VoiceCore.MicMatched(dn, "Blue Yeti", dn[0]) && !VoiceCore.MicMatched(dn, "", dn[0]), "");

                // W19-A: no layout said, the track has two: the layout of his last drive there (any car), in the plan's words
                VoiceCore.Lists LR = VoiceCore.ReadLists(listsRecent);
                VoiceCore.Plan pl = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"kind\":\"practice\",\"car\":\"Toyota GR86\",\"track\":\"Road America\",\"layout\":\"\"}}"), LR);
                Ok("W19-A the last drive at each track from MY DRIVE's recent (the newest by its time, any car)", LR.LastLayout["Road America"] == "Bend" && LR.LastLayout["Lime Rock Park"] == "Grand Prix" && !LR.LastLayout.ContainsKey("Virginia International Raceway"), "");
                Ok("W19-A drive GR86 at Road America, no layout said: BEND (his last drive there), picked and shown: DRIVE \u00b7 PRACTICE \u00b7 GR86 \u00b7 ROAD AMERICA \u00b7 BEND",
                    pl.Intent == "drive" && pl.Later.Count == 4 && pl.Later[2][1] == VoiceCore.Id('l', "Road America|Bend") && pl.Words == "DRIVE \u00b7 PRACTICE \u00b7 GR86 \u00b7 ROAD AMERICA \u00b7 BEND" && pl.Log.EndsWith("(Bend)"), pl.Words);
                VoiceCore.Plan pl2 = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"Toyota GR86\",\"track\":\"Road America\",\"layout\":\"Full Course\"}}"), LR);
                VoiceCore.Plan pl3 = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"Toyota GR86\",\"track\":\"Virginia International Raceway\"}}"), LR);
                VoiceCore.Plan pl4 = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"Toyota GR86\",\"track\":\"Lime Rock Park\"}}"), LR);
                Ok("W19-A a layout he said wins; no drive there yet = no layout picked (MY DRIVE's own); one layout only = nothing added",
                    pl2.Words.EndsWith("\u00b7 FULL COURSE") && pl3.Later.Count == 3 && pl3.Words == "DRIVE \u00b7 PRACTICE \u00b7 GR86 \u00b7 VIRGINIA" && pl4.Later.Count == 3 && pl4.Words == "DRIVE \u00b7 PRACTICE \u00b7 GR86 \u00b7 LIME ROCK", pl2.Words + " | " + pl3.Words + " | " + pl4.Words);
                Ok("a session is on: the sim app live, starting or loading, or the SDK in a session; off and stuck are not",
                    VoiceCore.SessionOn("live", false) && VoiceCore.SessionOn("starting", false) && VoiceCore.SessionOn("loading", false) && VoiceCore.SessionOn("off", true) &&
                    !VoiceCore.SessionOn("off", false) && !VoiceCore.SessionOn("stuck", false), "");
                Ok("drive, last and again wait for no session; W25-B restart_race (the car may be stopped in a session), getout, volume, spotter and show do not",
                    VoiceCore.NeedsNoSession("drive") && VoiceCore.NeedsNoSession("last") && VoiceCore.NeedsNoSession("again") && !VoiceCore.NeedsNoSession("restart_race") &&
                    !VoiceCore.NeedsNoSession("getout") && !VoiceCore.NeedsNoSession("volume") && !VoiceCore.NeedsNoSession("spotter") && !VoiceCore.NeedsNoSession("show"), "");

                // ================= W25-B: prompt v3, what he will say =================
                Console.WriteLine("Section 1b. prompt v3 (names, the usual, the AI level, the deck keys, the reprompt, the lists cap)");
                // the prompt names every new intent and the ailevel arg; the order is rules, lists, audio (the bodies above prove it)
                bool v3names = true; foreach (string it in new[] { "last:", "replay:", "pause:", "fuel:", "tires:", "repair:", "clearpit:", "overlays:", "friends:", "thanks:", "skip:", "quit:" }) if (prompt.IndexOf("\n" + it, StringComparison.Ordinal) < 0) v3names = false;
                Ok("W25-B prompt v3: last, replay, pause, fuel, tires, repair, clearpit, overlays, friends, thanks, skip, quit, the ailevel arg and restart_race's \"not while the car is moving\"",
                    v3names && prompt.Contains("\"ailevel\": \"<5 to 120") && prompt.Contains("not while the car is moving") && prompt.Contains("the usual, same as last time"), "");
                // Pick: exact, any case, the Short name, a unique part; two parts that fit stay unknown and the words ask WHICH
                string pickCar = "Toyota GR86", pickTrack = "Road America";
                string[] carSaid = { "Toyota GR86", "toyota gr86", "GR86", "gr86", "86" , "Toyota" };
                string[] carWant = { pickCar, pickCar, pickCar, pickCar, null, pickCar };
                for (int ci = 0; ci < carSaid.Length; ci++)
                {
                    VoiceCore.Plan pp = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"" + carSaid[ci] + "\",\"track\":\"Road America\"}}"), L);
                    string gotCar = pp.Later.Count > 0 ? pp.Later[0][1] : null;
                    Ok("W25-B Pick car \"" + carSaid[ci] + "\" " + (carWant[ci] == null ? "stays unknown (under 3 letters)" : "= " + carWant[ci] + (ci == 0 ? " (exact)" : ci == 1 ? " (any case)" : ci < 4 ? " (the Short name)" : " (a unique part)")),
                        carWant[ci] == null ? pp.Intent == "unknown" : gotCar == VoiceCore.Id('c', carWant[ci]), pp.Words);
                }
                string[] trSaid = { "Lime", "raceway", "Virginia", "LIME ROCK" };
                string[] trWant = { "Lime Rock Park", "Virginia International Raceway", "Virginia International Raceway", "Lime Rock Park" };
                for (int ti = 0; ti < trSaid.Length; ti++)
                {
                    VoiceCore.Plan pp = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"GR86\",\"track\":\"" + trSaid[ti] + "\"}}"), L);
                    Ok("W25-B Pick track \"" + trSaid[ti] + "\" = " + trWant[ti], pp.Later.Count > 1 && pp.Later[1][1] == VoiceCore.Id('t', trWant[ti]), pp.Words);
                }
                VoiceCore.Lists LA = VoiceCore.ReadLists("{\"recent\":[],\"cars\":[{\"name\":\"Toyota GR86\",\"short\":\"GR86\"}],\"tracks\":[{\"name\":\"Spa-Francorchamps\",\"short\":\"SPA\",\"layouts\":[]},{\"name\":\"Spa-Francorchamps 2023\",\"short\":\"SPA 2023\",\"layouts\":[]},{\"name\":\"Road America\",\"short\":\"Road America\",\"layouts\":[]}]}");
                VoiceCore.Plan pam = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"GR86\",\"track\":\"Francorchamps\"}}"), LA);
                Ok("W25-B Pick: two tracks contain \"Francorchamps\": unknown, nothing planned, the words WHICH · SPA · SPA 2023?, a say that names both",
                    pam.Intent == "unknown" && pam.Which && pam.Later.Count == 0 && pam.Now.Count == 0 && pam.Words == "WHICH · SPA · SPA 2023?" && pam.Say == "Which one, SPA or SPA 2023?", pam.Words + " / " + pam.Say);
                VoiceCore.Plan pam2 = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"GR86\",\"track\":\"Spa-Francorchamps\"}}"), LA);
                Ok("W25-B Pick: an exact name beats a longer name that contains it (Spa-Francorchamps is not ambiguous)", pam2.Intent == "drive" && pam2.Later[1][1] == VoiceCore.Id('t', "Spa-Francorchamps"), pam2.Words);
                Ok("W25-B Pick: a name that is in no list stays unknown (the model's invention)", VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"Ferrari\",\"track\":\"Road America\"}}"), LA).Intent == "unknown", "");

                // last: the usual, same as last time, a drive with no car and no track (lists-recent.json: his newest drive is the MX-5 Cup at Road America, Bend)
                VoiceCore.Lists LRc = VoiceCore.ReadLists(listsRecent);
                Ok("W25-B recents are read newest first", LRc.Recent.Count == 3 && LRc.Recent[0][0] == "Mazda MX-5 Cup" && LRc.Recent[0][1] == "Road America" && LRc.Recent[0][2] == "Bend" && LRc.Recent[2][1] == "Road America", LRc.Recent.Count + "");
                VoiceCore.Plan plast = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"heard\":\"the usual\",\"intent\":\"last\",\"args\":{},\"say\":\"Your usual.\"}"), LRc);
                Ok("W25-B last: his newest car, track and layout, picks then START after the window, words DRIVE · MX-5 CUP · ROAD AMERICA · BEND",
                    plast.Intent == "last" && plast.Confirm && plast.Now.Count == 0 && plast.Later.Count == 4 && plast.Later[0][1] == VoiceCore.Id('c', "Mazda MX-5 Cup") && plast.Later[1][1] == VoiceCore.Id('t', "Road America") &&
                    plast.Later[2][1] == VoiceCore.Id('l', "Road America|Bend") && plast.Later[3][0] == "mdstart" && plast.Words == "DRIVE · MX-5 CUP · ROAD AMERICA · BEND", plast.Words);
                VoiceCore.Plan pnone = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"kind\":\"practice\",\"car\":\"\",\"track\":\"\",\"layout\":\"\"}}"), LRc);
                Ok("W25-B a drive with no car and no track is the usual too (the same plan and words)", pnone.Intent == "drive" && pnone.Words == plast.Words && pnone.Later.Count == 4, pnone.Words);
                VoiceCore.Plan ptr = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"track\":\"Lime Rock Park\"}}"), LRc);
                Ok("W25-B a drive with a track and no car takes the car he drove there (MX-5 Cup at Lime Rock)", ptr.Intent == "drive" && ptr.Later[0][1] == VoiceCore.Id('c', "Mazda MX-5 Cup") && ptr.Words == "DRIVE · PRACTICE · MX-5 CUP · LIME ROCK", ptr.Words);
                Ok("W25-B last with no drives in his lists = unknown (nothing invented)", VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"last\"}"), LA).Intent == "unknown", "");
                // the AI level
                string aiBase = "{\"intent\":\"drive\",\"args\":{\"kind\":\"ai race\",\"car\":\"GR86\",\"track\":\"Virginia\",\"ailevel\":\"";
                VoiceCore.Plan p70 = VoiceCore.MakePlan(VoiceCore.ReadAnswer(aiBase + "70\"}}"), L);
                Ok("W25-B ailevel 70: the ailevel route's number press, then START (ailevel start), after the window; words say the level (AI RACE · 70)",
                    p70.Intent == "drive" && p70.Later.Count == 4 && p70.Later[2][0] == "ailevel" && p70.Later[2][1] == "70" && p70.Later[3][0] == "ailevel" && p70.Later[3][1] == "start" && p70.Words == "DRIVE · AI RACE · 70 · GR86 · VIRGINIA" && p70.Warn == "", p70.Words);
                VoiceCore.Plan p70b = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"GR86\",\"track\":\"Virginia\",\"ailevel\":\"70\"}}"), L);
                Ok("W25-B an AI level said without a kind makes it an AI race", p70b.Words == p70.Words && p70b.Later[3][1] == "start", p70b.Words);
                string lp; bool lok = VoiceCore.LevelPress("5", out lp) && lp == "5" && VoiceCore.LevelPress("120", out lp) && lp == "120" && VoiceCore.LevelPress(" 70 ", out lp) && lp == "70" && VoiceCore.LevelPress("Medium", out lp) && lp == "medium";
                Ok("W25-B level values the route takes: 5 to 120 and low / medium / high", lok && !VoiceCore.LevelPress("4", out lp) && !VoiceCore.LevelPress("121", out lp) && !VoiceCore.LevelPress("-5", out lp) && !VoiceCore.LevelPress("seventy", out lp) && !VoiceCore.LevelPress("7.5", out lp) && !VoiceCore.LevelPress("", out lp), "");
                VoiceCore.Plan p150 = VoiceCore.MakePlan(VoiceCore.ReadAnswer(aiBase + "150\"}}"), L);
                Ok("W25-B ailevel 150 (out of range): LEVEL NOT SET shown at the end of the words, no level pressed, the drive still goes (AI RACE START)",
                    p150.Intent == "drive" && p150.Warn == "LEVEL NOT SET" && p150.Words == "DRIVE · AI RACE · GR86 · VIRGINIA · LEVEL NOT SET" && p150.Later.Count == 3 && p150.Later[2][0] == "ailevel" && p150.Later[2][1] == "start", p150.Words);
                VoiceCore.Plan psk = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"GR86\",\"track\":\"Virginia\",\"skill\":\"70\"}}"), L), pcl = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"GR86\",\"track\":\"Virginia\",\"weather\":\"rain\"}}"), L);
                Ok("W25-B an arg name it does not know: a level-like name = LEVEL NOT SET, any other = ARG · NOT SET; the drive still goes (practice, mdstart); an empty one says nothing",
                    psk.Warn == "LEVEL NOT SET" && psk.Words.EndsWith("· LEVEL NOT SET") && psk.Later[psk.Later.Count - 1][0] == "mdstart" && pcl.Warn == "ARG · NOT SET" && pcl.Words.EndsWith("· ARG · NOT SET") && pcl.Later[pcl.Later.Count - 1][0] == "mdstart" &&
                    VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"drive\",\"args\":{\"car\":\"GR86\",\"track\":\"Virginia\",\"weather\":\"\"}}"), L).Warn == "", psk.Words + " | " + pcl.Words);
                // the deck keys: intent -> the press (deck\layout.json: pit-tires is /api/do?c=key&a=pit-tires, and so on)
                string[][] keyRows = {
                    new[] { "replay", "rpback10", "", "REPLAY", "Replaying." }, new[] { "pause", "key", "pause", "PAUSE", "Pausing." }, new[] { "fuel", "key", "fuel-finish", "FUEL TO FINISH", "Fuel to the finish." },
                    new[] { "tires", "key", "pit-tires", "TIRES", "Tires." }, new[] { "repair", "key", "pit-fr", "FAST REPAIR", "Fast repair." }, new[] { "clearpit", "key", "pit-clear", "CLEAR PIT", "Pit cleared." },
                    new[] { "thanks", "key", "say-thanks", "THANKS", "Saying thanks." }, new[] { "skip", "key", "skip-session", "SKIP", "Skipping." }, new[] { "quit", "key", "quit-main", "QUIT TO MENU", "Quitting to the menu." } };
                foreach (string[] kr in keyRows)
                {
                    VoiceCore.Plan pk = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"" + kr[0] + "\",\"args\":{},\"say\":\"model words\"}"), L);
                    bool win = kr[0] == "quit";
                    Ok("W25-B " + kr[0] + ": c=" + kr[1] + (kr[2].Length > 0 ? "&a=" + kr[2] : "") + ", " + (win ? "after the 3 s window" : "at once") + ", words " + kr[3],
                        pk.Intent == kr[0] && pk.Confirm == win && (win ? pk.Later : pk.Now).Count == 1 && (win ? pk.Now : pk.Later).Count == 0 && (win ? pk.Later : pk.Now)[0][0] == kr[1] && (win ? pk.Later : pk.Now)[0][1] == kr[2] && pk.Words == kr[3] && pk.Say == kr[4], pk.Words);
                }
                VoiceCore.Plan pov = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"overlays\",\"args\":{\"state\":\"off\"}}"), L), pon = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"overlays\",\"args\":{\"state\":\"on\"}}"), L),
                    pfo = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"friends\",\"args\":{\"state\":\"on\"}}"), L), pff = VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"friends\",\"args\":{\"state\":\"off\"}}"), L);
                Ok("W25-B overlays off = ALL OFF (ovalloff), on = the race preset (ovpreset race); friends on / off = the Friends screen's own on / off; all at once",
                    !pov.Confirm && pov.Now[0][0] == "ovalloff" && pov.Words == "OVERLAYS · OFF" && !pon.Confirm && pon.Now[0][0] == "ovpreset" && pon.Now[0][1] == "race" && pon.Words == "OVERLAYS · ON" &&
                    !pfo.Confirm && pfo.Now[0][0] == "on" && pfo.Words == "FRIENDS · ON" && pff.Now[0][0] == "off" && pff.Words == "FRIENDS · OFF", pov.Words);
                Ok("W25-B overlays or friends with no state said = unknown", VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"overlays\"}"), L).Intent == "unknown" && VoiceCore.MakePlan(VoiceCore.ReadAnswer("{\"intent\":\"friends\",\"args\":{\"state\":\"toggle\"}}"), L).Intent == "unknown", "");
                Ok("W25-B the session rules: pause and the pit keys need a session (NOT IN A SESSION); no other intent does; restart_race is refused only by a moving car (the RESTART key's own rule: faster than 1 m/s in the car)",
                    VoiceCore.NeedsSession("pause") && VoiceCore.NeedsSession("fuel") && VoiceCore.NeedsSession("tires") && VoiceCore.NeedsSession("repair") && VoiceCore.NeedsSession("clearpit") &&
                    !VoiceCore.NeedsSession("replay") && !VoiceCore.NeedsSession("thanks") && !VoiceCore.NeedsSession("skip") && !VoiceCore.NeedsSession("quit") && !VoiceCore.NeedsSession("restart_race") && !VoiceCore.NeedsSession("getout") &&
                    VoiceCore.NotInSession == "NOT IN A SESSION" && VoiceCore.NotWhileDriving == "NOT WHILE DRIVING" && VoiceCore.CarMoving(true, 30) && VoiceCore.CarMoving(true, 1.5) && !VoiceCore.CarMoving(true, 0.5) && !VoiceCore.CarMoving(false, 30), "");
                // the reprompt
                VoiceCore.Plan punk = VoiceCore.MakePlan(VoiceCore.ReadAnswer(unknown), L);
                Ok("W25-B an unknown's say is a reprompt with one real phrase from his lists: \"Try: practice at Road America.\" (his newest track); the words stay DIDN'T CATCH THAT",
                    punk.Intent == "unknown" && !punk.Which && punk.Words == "DIDN'T CATCH THAT" && punk.Say == "Try: practice at Road America." && VoiceCore.MakePlan(VoiceCore.ReadAnswer(unknown), LRc).Say == "Try: practice at Road America." &&
                    VoiceCore.MakePlan(VoiceCore.ReadAnswer(unknown), VoiceCore.ReadLists("{}")).Say == "", punk.Say);
                // the lists cap: about 4 characters a token, cut to the tracks he drives most when over 2000 tokens
                StringBuilder big = new StringBuilder("{\"recent\":[],\"cars\":[{\"name\":\"Toyota GR86\",\"short\":\"GR86\"}],\"tracks\":[");
                for (int bi = 0; bi < 400; bi++) big.Append(bi > 0 ? "," : "").Append("{\"name\":\"Track Number " + bi + " Raceway\",\"short\":\"T" + bi + "\",\"layouts\":[\"Full\",\"Short\"],\"count\":" + (bi == 399 ? 50 : bi == 0 ? 0 : 1) + "}");
                big.Append("]}");
                VoiceCore.Lists LB = VoiceCore.ReadLists(big.ToString());
                string capped = VoiceCore.ListsText(LB), uncapped = VoiceCore.ListsText(LB, int.MaxValue);
                Ok("W25-B the lists cap: " + VoiceCore.Tokens(uncapped) + " tokens cut to " + VoiceCore.Tokens(capped) + " (limit 2000): cars kept, the most driven track kept, the never-driven one dropped",
                    VoiceCore.Tokens(uncapped) > 2000 && VoiceCore.Tokens(capped) <= 2000 && capped.Contains("Cars: Toyota GR86") && capped.Contains("Track Number 399 Raceway (Full; Short)") && !capped.Contains("Track Number 0 Raceway") && capped.EndsWith("The recording follows."), VoiceCore.Tokens(capped) + "");
                Ok("W25-B a normal list is not cut (the same text with or without the cap), and the real shape stays under the cap", VoiceCore.ListsText(L) == VoiceCore.ListsText(L, int.MaxValue) && VoiceCore.Tokens(VoiceCore.ListsText(L)) < 2000 && VoiceCore.MaxListTokens == 2000, VoiceCore.Tokens(VoiceCore.ListsText(L)) + "");

                Console.WriteLine("Section 2. a press, start to end (file mic, pretend backend on " + bp + ")");
                Backend(bp);
                Voice.IniPath = ini; Voice.WavPath = wav; Voice.ListsJson = delegate () { return lists; };
                RigPage.IniPath = ini;      // the MIC setting (mic=) is read from the throw-away ini too
                Voice.LibraryJson = delegate () { Interlocked.Increment(ref libReads); return libNow; };
                Ok("W25-A the request timeout is 12 s (was 20) and the window 3 s (the defaults)", Voice.TimeoutMs == 12000 && Voice.ConfirmMs == 3000, Voice.TimeoutMs + "/" + Voice.ConfirmMs);
                string oaUrl = "voice_url=http://127.0.0.1:" + bp + "/v1/chat/completions\r\n";

                // no key: KEY NEEDED and nothing sent
                Ini(oaUrl);
                string r = Press("toggle"); Dictionary<string, object> km = Msg();
                Ok("no key: 409, VOICE · KEY NEEDED on the top screen (red), state key, RIG says KEY NEEDED", r.StartsWith("409 ") && r.Contains("\"say\":\"VOICE \u00b7 KEY NEEDED\"") && Sv(km, "text") == "VOICE \u00b7 KEY NEEDED" && Sv(km, "kind") == "no" && State() == "key" && Voice.RigWords() == "KEY NEEDED", r);
                Thread.Sleep(300);
                Ok("no key: no request was made", Requests() == 0, Requests().ToString());
                Gap(); Ini(oaUrl + "voice=off\r\nvoice_key=sk-test-SECRET123\r\n");
                r = Press("toggle");
                Ok("voice=off: 409 VOICE · OFF, RIG says OFF, no request", r.StartsWith("409 ") && Sv(Msg(), "text") == "VOICE \u00b7 OFF" && Voice.RigWords() == "OFF" && Requests() == 0, r);
                Ok("W33-C voice=off: the state reads off", Sv(Obj(Voice.Json()), "state") == "off", Voice.Json());
                Gap(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n");
                Ok("W33-C the provider is back: the state reads ready (off repaired like key)", Sv(Obj(Voice.Json()), "state") == "ready", Voice.Json());
                Ok("W33-C press timeout: 20 s for quit, skip, restart-race, get-out; 5 s for the rest", Voice.PressTimeoutMs("key", "quit-main") == 20000 && Voice.PressTimeoutMs("key", "skip-session") == 20000 && Voice.PressTimeoutMs("key", "restart-race") == 20000 && Voice.PressTimeoutMs("key", "get-out") == 20000 && Voice.PressTimeoutMs("key", "say-thanks") == 5000 && Voice.PressTimeoutMs("mdstart", "") == 5000, "");
                Gap(); Ini(oaUrl + "voice=off\r\nvoice_key=sk-test-SECRET123\r\n");
                Ok("a word TALK does not know: 400; status changes nothing", Press("loud").StartsWith("400 ") && Press("status").StartsWith("200 "), "");

                // OpenAI, drive: picks now, START after 3 s
                Gap(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n"); Clear();
                Ok("RIG says OPENAI with an sk- key", Voice.RigWords() == "OPENAI", Voice.RigWords());
                Answer(OpenAiEnvelope(drive), 0, 200);
                Ok("W18-B: no key / off / refused presses made no tone", Tones().Count == 0, string.Join(" ", Tones().ToArray()));
                r = Press("toggle");
                Ok("TALK: 200 STARTING (W19-A: LISTENING once the mic is open)", r.StartsWith("200 ") && r.Contains("\"say\":\"STARTING\""), r);
                Ok("the drive answer: the 3 s window (state confirm)", WaitState("confirm", 8000), State());
                Req q = Last(); object qb = VoiceCore.Parse(q.Body);
                Ok("one POST to the OpenAI path with the key as Bearer", Requests() == 1 && q.Line.StartsWith("POST /v1/chat/completions ") && q.H.ContainsKey("Authorization") && q.H["Authorization"] == "Bearer sk-test-SECRET123" && !q.H.ContainsKey("x-goog-api-key"), q.Line);
                Ok("the body: the model, temperature 0, the wav as base64, the prompt with his lists, never the key", VoiceCore.S(qb, "model") == "gpt-4o-mini-audio-preview" && VoiceCore.S(qb, "temperature") == "0" &&
                    VoiceCore.S(qb, "messages.1.content.1.input_audio.data") == b64 && VoiceCore.S(qb, "messages.1.content.0.text").Contains("Road America (Full Course; Bend)") && VoiceCore.S(qb, "messages.0.content") == VoiceCore.Rules && q.Body.IndexOf("SECRET123", StringComparison.Ordinal) < 0, "");
                List<string> d = Did(); km = Msg();
                Ok("nothing moves in the window: no pick, no START", d.Count == 0, string.Join(" ", d.ToArray()));
                Ok("Windows' voice says the model's words in the window (the speak seam)", Says().Count == 1 && Says()[0] == "say: Road America, GR86, practice. Starting.", string.Join(" | ", Says().ToArray()));
                Ok("the top screen: DRIVE · PRACTICE · GR86 · ROAD AMERICA · FULL COURSE (amber, a wait)", Sv(km, "key") == "talk" && Sv(km, "text") == "DRIVE \u00b7 PRACTICE \u00b7 GR86 \u00b7 ROAD AMERICA \u00b7 FULL COURSE" && Sv(km, "kind") == "wait", Sv(km, "text"));
                Ok("/api/voice's fields: heard, plan, say, provider", Sv(Obj(Voice.Json()), "heard") == "practice at road america in the gr86" && Sv(Obj(Voice.Json()), "plan").StartsWith("DRIVE") && Sv(Obj(Voice.Json()), "provider") == "openai" && Sv(Obj(Voice.Json()), "say") == "Road America, GR86, practice. Starting.", Voice.Json());
                Ok("the wav is deleted after the answer", Left() == 0, Left() + " paddock-voice-*.wav left");
                Thread.Sleep(1500);
                Ok("1.5 s in: still nothing pressed", Did().Count == 0, string.Join(" ", Did().ToArray()));
                Ok("after 3 s: the pick (car, track, layout) then START (the deck's mdstart), in that order, state done", WaitState("done", 3000) && WaitDid(4, 2000) &&
                    Did()[0] == "c=mdpick&a=" + VoiceCore.Id('c', "Toyota GR86") && Did()[1] == "c=mdpick&a=" + VoiceCore.Id('t', "Road America") && Did()[2] == "c=mdpick&a=" + VoiceCore.Id('l', "Road America|Full Course") && Did()[3] == "c=mdstart", string.Join(" ", Did().ToArray()));

                Ok("W18-B: one press (listen, then answer): two tones, start then stop, nothing played (the seam)", Tones().Count == 2 && Tones()[0] == "start" && Tones()[1] == "stop", string.Join(" ", Tones().ToArray()));
                // voice_tone=0: no tone at all
                Gap(); Clear(); ClearSaid(); ClearTones(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\nvoice_tone=0\r\n"); Answer(OpenAiEnvelope(drive), 0, 200);
                Press("toggle");
                bool toneOffWin = WaitState("confirm", 8000);
                Ok("W18-B: voice_tone=0: the press works and makes no tone", toneOffWin && Tones().Count == 0, string.Join(" ", Tones().ToArray()));
                Gap(); Press("cancel"); Thread.Sleep(300); Gap(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n"); Clear();
                // cancel inside the 3 s: a second TALK press, then the cancel argument
                foreach (string how in new[] { "toggle", "cancel" })
                {
                    Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(drive), 0, 200);
                    Press("toggle");
                    bool inWin = WaitState("confirm", 8000);
                    Thread.Sleep(how == "toggle" ? 1100 : 300);
                    r = Press(how);
                    Ok("a TALK " + how + " inside the 3 s: CANCELLED on the top screen", inWin && r.Contains("\"say\":\"CANCELLED\"") && Sv(Msg(), "text") == "CANCELLED", r);
                    Thread.Sleep(3500);
                    Ok("cancelled by " + how + ": his MY DRIVE pick untouched and START never pressed (nothing at all)", Did().Count == 0 && State() == "ready", string.Join(" ", Did().ToArray()));
                    List<string> sd = Said();
                    Ok("cancelled by " + how + ": the barge-in stops the old say first, then the model's words, then the cancel stops the speech (SpeakAsyncCancelAll) and nothing is said after it", sd.Count == 3 && sd[0] == "cancel" && sd[1].StartsWith("say: ") && sd[2] == "cancel", string.Join(" | ", sd.ToArray()));
                }

                // a session is on (the sim app live, as the Doctor's apps row reads it): drive, last and again answer NOT NOW (W25-B: restart_race has its own rule)
                Watch.SimState = "live";
                int readsBefore = libReads;
                foreach (string it in new[] { "drive", "last", "again", "share", "highlights", "watch" })
                {
                    Gap(); Clear(); ClearSaid();
                    Answer(OpenAiEnvelope(it == "drive" ? drive : "{\"heard\":\"x\",\"intent\":\"" + it + "\",\"args\":{},\"say\":\"Again.\"}"), 0, 200);
                    Press("toggle");
                    bool doneAt = WaitState("done", 8000); km = Msg();
                    Thread.Sleep(3300);
                    Ok("W33-C session on, " + it + ": /api/voice say is empty beside NOT NOW", Sv(Obj(Voice.Json()), "say") == "", Voice.Json());
                    Ok("session on, " + it + ": NOT NOW · SESSION ON on the top screen (red), no window, nothing pressed, nothing said", doneAt && Sv(km, "text") == "NOT NOW · SESSION ON" && Sv(km, "kind") == "no" && Did().Count == 0 && Says().Count == 0, Sv(km, "text") + " / " + string.Join(" ", Did().ToArray()));
                }
                Ok("W15-C: in a session the library is not even read for share, highlights or watch", libReads == readsBefore, libReads + "/" + readsBefore);
                Gap(); Clear(); Answer(OpenAiEnvelope("{\"heard\":\"get out\",\"intent\":\"getout\",\"args\":{},\"say\":\"Getting out.\"}"), 0, 200);
                Press("toggle");
                WaitState("done", 8000); Thread.Sleep(300);
                Ok("session on, getout still works and (W25-B) goes at once, no window: the deck's GET OUT, the say names it", WaitState("done", 8000) && WaitDid(1, 2000) && Did()[0] == "c=key&a=get-out" && Says().Count == 1 && Says()[0] == "say: Getting out." && Sv(Msg(), "text") == "GET OUT" && Sv(Msg(), "kind") == "ok", string.Join(" ", Did().ToArray()) + " / " + Sv(Msg(), "text"));
                Gap(); Clear(); Answer(OpenAiEnvelope("{\"heard\":\"volume up\",\"intent\":\"volume\",\"args\":{\"dir\":\"up\"},\"say\":\"\"}"), 0, 200);
                Press("toggle");
                Ok("session on, volume still works (sndvol sim:+5 at once)", WaitState("done", 8000) && Did().Count == 1 && Did()[0] == "c=sndvol&a=sim:+5", string.Join(" ", Did().ToArray()));
                Watch.SimState = "off";

                // ---- W25-B: one whole press per new intent (the pretend answer, the words, the WouldDo list) and the session guard ----
                string k1 = oaUrl + "voice_key=sk-test-SECRET123\r\n";
                Gap(); Ini(k1);
                // intent, its args JSON, what it would do, the words, needs a session (1)
                string[][] keyPress = {
                    new[] { "replay", "{}", "c=rpback10", "REPLAY", "0" }, new[] { "pause", "{}", "c=key&a=pause", "PAUSE", "1" }, new[] { "fuel", "{}", "c=key&a=fuel-finish", "FUEL TO FINISH", "1" },
                    new[] { "tires", "{}", "c=key&a=pit-tires", "TIRES", "1" }, new[] { "repair", "{}", "c=key&a=pit-fr", "FAST REPAIR", "1" }, new[] { "clearpit", "{}", "c=key&a=pit-clear", "CLEAR PIT", "1" },
                    new[] { "overlays", "{\"state\":\"off\"}", "c=ovalloff", "OVERLAYS · OFF", "0" }, new[] { "friends", "{\"state\":\"on\"}", "c=on", "FRIENDS · ON", "0" },
                    new[] { "thanks", "{}", "c=key&a=say-thanks", "THANKS", "0" }, new[] { "skip", "{}", "c=key&a=skip-session", "SKIP", "0" } };
                foreach (string[] kp in keyPress)
                {
                    foreach (bool inSession in new[] { false, true })
                    {
                        Watch.SimState = inSession ? "live" : "off";
                        string w = One("{\"heard\":\"x\",\"intent\":\"" + kp[0] + "\",\"args\":" + kp[1] + ",\"say\":\"model words\"}"); km = Msg();
                        if (!inSession && kp[4] == "1")
                            Ok("W25-B " + kp[0] + " out of a session: NOT IN A SESSION (red), nothing pressed", w == "NOT IN A SESSION" && Sv(km, "kind") == "no" && Did().Count == 0 && State() == "done", w + " / " + string.Join(" ", Did().ToArray()));
                        else
                            Ok("W25-B " + kp[0] + (inSession ? " in a session" : " out of a session") + ": at once, no window, " + kp[2] + ", " + kp[3] + " (green)", w == kp[3] && Sv(km, "kind") == "ok" && Did().Count == 1 && Did()[0] == kp[2], w + " / " + string.Join(" ", Did().ToArray()));
                    }
                }
                // quit keeps the 3 s window and has no session rule (it ends the session)
                Watch.SimState = "live"; Gap(); Clear(); Answer(OpenAiEnvelope("{\"heard\":\"quit\",\"intent\":\"quit\",\"args\":{},\"say\":\"x\"}"), 0, 200); Press("toggle");
                bool qwin = WaitState("confirm", 8000); km = Msg(); bool qnone = Did().Count == 0;
                Ok("W25-B quit: QUIT TO MENU in the 3 s window (amber), nothing pressed yet", qwin && Sv(km, "text") == "QUIT TO MENU" && Sv(km, "kind") == "wait" && qnone, Sv(km, "text"));
                Ok("W25-B quit: after the window c=key&a=quit-main", WaitState("done", 4000) && WaitDid(1, 2000) && Did()[0] == "c=key&a=quit-main", string.Join(" ", Did().ToArray()));
                // restart_race: in a session with the car stopped it goes (window, then the RESTART key); a moving car = NOT WHILE DRIVING, no window
                Gap(); Clear(); Answer(OpenAiEnvelope("{\"heard\":\"restart\",\"intent\":\"restart_race\",\"args\":{},\"say\":\"x\"}"), 0, 200); Press("toggle");
                bool rwin = WaitState("confirm", 8000); km = Msg();
                Ok("W25-B restart_race in a session, car stopped: RESTART in the window (amber), nothing yet", rwin && Sv(km, "text") == "RESTART" && Sv(km, "kind") == "wait" && Did().Count == 0, Sv(km, "text"));
                Ok("W25-B restart_race: after the window c=key&a=restart-race (the key checks the rest itself)", WaitState("done", 4000) && WaitDid(1, 2000) && Did()[0] == "c=key&a=restart-race", string.Join(" ", Did().ToArray()));
                Gap(); Ini(k1 + "voice_moving=1\r\n");
                string rmv = One("{\"heard\":\"restart\",\"intent\":\"restart_race\",\"args\":{},\"say\":\"x\"}"); km = Msg();
                Ok("W25-B restart_race while the car moves: NOT WHILE DRIVING (red), no window, nothing pressed, nothing said", rmv == "NOT WHILE DRIVING" && Sv(km, "kind") == "no" && Did().Count == 0 && Says().Count == 0, rmv);
                Watch.SimState = "off"; Gap(); Ini(k1 + "voice_moving=0\r\n");
                Gap(); Clear(); Answer(OpenAiEnvelope("{\"heard\":\"restart\",\"intent\":\"restart_race\",\"args\":{},\"say\":\"x\"}"), 0, 200); Press("toggle");
                Ok("W25-B restart_race with no session: allowed through (the key answers NO RACE · GET IN itself): the window, then the press", WaitState("confirm", 8000) && WaitState("done", 4000) && WaitDid(1, 2000) && Did()[0] == "c=key&a=restart-race", string.Join(" ", Did().ToArray()));
                Gap(); Ini(k1);

                // W47-B (findings-pass-38): in an official race (RigState.Official; seam voice_official=1) restart_race, skip, pause and friends
                // are refused BEFORE anything is said or pressed: failed, NOT IN AN OFFICIAL RACE, the say names it (never "Restarting the race.")
                Watch.SimState = "live"; Gap(); Ini(k1 + "voice_official=1\r\n");
                foreach (string[] oi in new[] { new[] { "restart_race", "{}" }, new[] { "skip", "{}" }, new[] { "pause", "{}" }, new[] { "friends", "{\"state\":\"on\"}" } })
                {
                    Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope("{\"heard\":\"x\",\"intent\":\"" + oi[0] + "\",\"args\":" + oi[1] + ",\"say\":\"model words\"}"), 0, 200); Press("toggle");
                    bool failedAt = WaitState("failed", 8000); Thread.Sleep(400); km = Msg();
                    List<string> sy = Says();
                    Ok("W47-B " + oi[0] + " in an official race: failed, NOT IN AN OFFICIAL RACE (red), no window, nothing pressed, said only \"Not in an official race.\"",
                       failedAt && Sv(km, "text") == "NOT IN AN OFFICIAL RACE" && Sv(km, "kind") == "no" && Did().Count == 0 && sy.Count == 1 && sy[0] == "say: Not in an official race." && Sv(Obj(Voice.Json()), "say") == "Not in an official race.",
                       Sv(km, "text") + " / " + State() + " / " + string.Join(" ", Did().ToArray()) + " / " + string.Join(" | ", sy.ToArray()));
                }
                Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope("{\"heard\":\"get out\",\"intent\":\"getout\",\"args\":{},\"say\":\"Getting out.\"}"), 0, 200); Press("toggle");
                Ok("W47-B getout in an official race is not refused here (irdeck holds it on the grid itself): the deck's GET OUT at once", WaitState("done", 8000) && WaitDid(1, 2000) && Did()[0] == "c=key&a=get-out", string.Join(" ", Did().ToArray()));
                // W50: "friends off" puts his own wheel back: not refused in an official race (only friends on / start / next are)
                Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope("{\"heard\":\"friends off\",\"intent\":\"friends\",\"args\":{\"state\":\"off\"},\"say\":\"x\"}"), 0, 200); Press("toggle");
                Ok("W50 friends off in an official race is not refused: c=off goes", WaitState("done", 8000) && WaitDid(1, 2000) && Did()[0] == "c=off" && VoiceCore.NeedsNotOfficial("friends", "friends on") && !VoiceCore.NeedsNotOfficial("friends", "friends off"), string.Join(" ", Did().ToArray()));
                // an AI race (Official: 0), same session: restart_race goes as before (the window, then the RESTART key)
                Gap(); Ini(k1 + "voice_official=0\r\n");
                Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope("{\"heard\":\"restart\",\"intent\":\"restart_race\",\"args\":{},\"say\":\"x\"}"), 0, 200); Press("toggle");
                Ok("W47-B restart_race in an AI race (not official): the window, then c=key&a=restart-race", WaitState("confirm", 8000) && WaitState("done", 4000) && WaitDid(1, 2000) && Did()[0] == "c=key&a=restart-race", string.Join(" ", Did().ToArray()));
                Ok("W47-B the refused intents are exactly restart_race, skip, pause and friends", VoiceCore.NeedsNotOfficial("restart_race") && VoiceCore.NeedsNotOfficial("skip") && VoiceCore.NeedsNotOfficial("pause") && VoiceCore.NeedsNotOfficial("friends") &&
                   !VoiceCore.NeedsNotOfficial("getout") && !VoiceCore.NeedsNotOfficial("quit") && !VoiceCore.NeedsNotOfficial("fuel") && !VoiceCore.NeedsNotOfficial("volume") && !VoiceCore.NeedsNotOfficial("thanks"), "");
                Watch.SimState = "off"; Gap(); Ini(k1);

                // last, a drive by Short name and a part of a name, the AI level, WHICH (all through the 3 s window)
                string[][] driveRows = {
                    new[] { "{\"heard\":\"the usual\",\"intent\":\"last\",\"args\":{},\"say\":\"Your usual.\"}", "DRIVE · GR86 · ROAD AMERICA · FULL COURSE", "mdpick=c,mdpick=t,mdpick=l,mdstart" },
                    new[] { "{\"heard\":\"gr86 at road america\",\"intent\":\"drive\",\"args\":{\"car\":\"gr86\",\"track\":\"america\",\"layout\":\"bend\"}}", "DRIVE · PRACTICE · GR86 · ROAD AMERICA · BEND", "mdpick=c,mdpick=t,mdpick=l,mdstart" },
                    new[] { "{\"heard\":\"ai at 70\",\"intent\":\"drive\",\"args\":{\"kind\":\"ai race\",\"car\":\"GR86\",\"track\":\"Lime\",\"ailevel\":\"70\"}}", "DRIVE · AI RACE · 70 · GR86 · LIME ROCK", "mdpick=c,mdpick=t,ailevel=70,ailevel=start" },
                    new[] { "{\"heard\":\"ai at 150\",\"intent\":\"drive\",\"args\":{\"kind\":\"ai race\",\"car\":\"GR86\",\"track\":\"Lime\",\"ailevel\":\"150\"}}", "DRIVE · AI RACE · GR86 · LIME ROCK · LEVEL NOT SET", "mdpick=c,mdpick=t,ailevel=start" } };
                foreach (string[] dr in driveRows)
                {
                    Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(dr[0]), 0, 200); Press("toggle");
                    bool dwin = WaitState("confirm", 8000); km = Msg();
                    Ok("W25-B window: " + dr[1] + " (amber), nothing pressed yet", dwin && Sv(km, "text") == dr[1] && Sv(km, "kind") == "wait" && Did().Count == 0, Sv(km, "text"));
                    string[] want = dr[2].Split(',');
                    bool got4 = WaitState("done", 4000) && WaitDid(want.Length, 2000); List<string> dd = Did(); bool okSeq = got4;
                    for (int wi = 0; wi < want.Length && okSeq; wi++)
                    {
                        string[] kv = want[wi].Split('='); string line = dd[wi];
                        okSeq = kv[0] == "mdpick" ? line.StartsWith("c=mdpick&a=" + (kv[1] == "c" ? "c" : kv[1] == "t" ? "t" : "l")) : kv[0] == "mdstart" ? line == "c=mdstart" : line == "c=ailevel&a=" + kv[1];
                    }
                    Ok("W25-B after the window: " + dr[2], okSeq, string.Join(" ", dd.ToArray()));
                }
                // the ailevel press is before START (the order above), and a TALK inside the window cancels the whole drive including the level
                Gap(); Clear(); Answer(OpenAiEnvelope(driveRows[2][0]), 0, 200); Press("toggle");
                bool cw = WaitState("confirm", 8000); Thread.Sleep(1100); r = Press("toggle"); Thread.Sleep(3500);
                Ok("W25-B a TALK inside the window cancels an AI race with its level: nothing pressed", cw && r.Contains("\"say\":\"CANCELLED\"") && Did().Count == 0, r + " / " + string.Join(" ", Did().ToArray()));
                // WHICH: two tracks fit, nothing is planned, red words, the say names both
                string listsKeep = lists;
                lists = "{\"recent\":[],\"cars\":[{\"name\":\"Toyota GR86\",\"short\":\"GR86\"}],\"tracks\":[{\"name\":\"Spa-Francorchamps\",\"short\":\"SPA\",\"layouts\":[]},{\"name\":\"Spa-Francorchamps 2023\",\"short\":\"SPA 2023\",\"layouts\":[]}]}";
                string wh = One("{\"heard\":\"gr86 at francorchamps\",\"intent\":\"drive\",\"args\":{\"car\":\"GR86\",\"track\":\"Francorchamps\"},\"say\":\"Going.\"}"); km = Msg();
                Ok("W25-B two tracks fit: WHICH · SPA · SPA 2023? (red), nothing pressed, the say asks which", wh == "WHICH · SPA · SPA 2023?" && Sv(km, "kind") == "no" && Did().Count == 0 && Says().Count == 1 && Says()[0] == "say: Which one, SPA or SPA 2023?", wh + " / " + string.Join(" | ", Says().ToArray()));
                lists = listsKeep;

                // W15-C: share, highlights and watch of the last race (library-last.json: signed in, the first race 20261204-...)
                string[][] races = { new[] { "share", "SHARE · LAST RACE", "c=raceshare&a=" + RaceId, "Sharing the last race." },
                                     new[] { "highlights", "HIGHLIGHTS · LAST RACE", "c=raceshare&a=" + RaceId + ":h", "Sharing the highlights." } };
                libNow = libLast;
                // W25-B: watch goes at once (no window, no cancel): the press, then the words in green, the say names it
                Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(Ans("watch")), 0, 200); Press("toggle");
                bool wdone = WaitState("done", 8000) && WaitDid(1, 2000); Thread.Sleep(300); km = Msg();
                Ok("W25-B watch at once: racewatch <id> pressed with no window, WATCH · LAST RACE (green), says \"Playing the last race.\"", wdone && Did()[0] == "c=racewatch&a=" + RaceId && Sv(km, "text") == "WATCH · LAST RACE" && Sv(km, "kind") == "ok" && Says().Count == 1 && Says()[0] == "say: Playing the last race.", Sv(km, "text") + " / " + string.Join(" ", Did().ToArray()));
                foreach (string[] rc in races)
                {
                    Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(Ans(rc[0])), 0, 200);
                    Press("toggle");
                    bool win = WaitState("confirm", 8000); km = Msg();
                    Ok("W15-C " + rc[0] + ": " + rc[1] + " in the 3 s window (amber), nothing pressed yet, says \"" + rc[3] + "\"", win && Sv(km, "text") == rc[1] && Sv(km, "kind") == "wait" && Did().Count == 0 && Says().Count == 1 && Says()[0] == "say: " + rc[3], Sv(km, "text") + " / " + string.Join(" | ", Says().ToArray()));
                    Ok("W15-C " + rc[0] + ": after the window one press, " + rc[2], WaitState("done", 4000) && WaitDid(1, 2000) && Did()[0] == rc[2], string.Join(" ", Did().ToArray()));
                    Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(Ans(rc[0])), 0, 200);
                    Press("toggle");
                    bool w2 = WaitState("confirm", 8000);
                    Thread.Sleep(1100);
                    r = Press("toggle");
                    Thread.Sleep(3500);
                    Ok("W15-C " + rc[0] + ": a TALK inside the window cancels it, nothing pressed", w2 && r.Contains("\"say\":\"CANCELLED\"") && Did().Count == 0 && State() == "ready", r + " / " + string.Join(" ", Did().ToArray()));
                }
                // no race in the library: DIDN'T CATCH THAT with his words
                libNow = libNone;
                foreach (string it in new[] { "share", "watch" })
                {
                    Gap(); Clear(); Answer(OpenAiEnvelope(Ans(it)), 0, 200); Press("toggle");
                    bool nd = WaitState("done", 8000); km = Msg(); Thread.Sleep(300);
                    Ok("W15-C no race, " + it + ": DIDN'T CATCH THAT · " + it + " my last race, nothing pressed", nd && Sv(km, "text") == VoiceCore.DidntCatch + " · " + it + " my last race" && Sv(km, "kind") == "no" && Did().Count == 0, Sv(km, "text"));
                }
                // not signed in to YouTube: share and highlights refuse, watch still plays
                libNow = libOut;
                foreach (string it in new[] { "share", "highlights" })
                {
                    Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(Ans(it)), 0, 200); Press("toggle");
                    bool od = WaitState("done", 8000); km = Msg(); Thread.Sleep(3300);
                    Ok("W15-C not signed in, " + it + ": VOICE · NOT SIGNED IN (red), no window, nothing pressed, nothing said", od && Sv(km, "text") == "VOICE · NOT SIGNED IN" && Sv(km, "kind") == "no" && Did().Count == 0 && Says().Count == 0, Sv(km, "text") + " / " + string.Join(" ", Did().ToArray()));
                }
                Gap(); Clear(); Answer(OpenAiEnvelope(Ans("watch")), 0, 200); Press("toggle");
                Ok("W15-C not signed in, watch still goes (W25-B: at once): racewatch <id>", WaitState("done", 8000) && WaitDid(1, 2000) && Did()[0] == "c=racewatch&a=" + RaceId, string.Join(" ", Did().ToArray()));
                Thread.Sleep(300);
                libNow = libLast;

                // W32-D: the promise comes after the check. A practice (no laps) first, then a race; the race is "the last race"
                string R1 = "{\"id\":\"20261205-100000-practice\",\"isRace\":false,\"laps\":0,\"state\":{\"kind\":\"none\"},\"hl\":null}";
                string head = "{\"youtube\":{\"signedIn\":true},\"races\":[" + R1 + ",";
                string rNormal = head + "{\"id\":\"" + RaceId + "\",\"laps\":11,\"state\":{\"kind\":\"none\"},\"hl\":{\"sec\":166,\"state\":{\"kind\":\"none\"}}}]}";
                string rNoHl = head + "{\"id\":\"" + RaceId + "\",\"laps\":11,\"state\":{\"kind\":\"none\"},\"hl\":null}]}";
                string rHl0 = head + "{\"id\":\"" + RaceId + "\",\"laps\":11,\"state\":{\"kind\":\"none\"},\"hl\":{\"sec\":0,\"state\":{\"kind\":\"none\"}}}]}";
                string rQueued = head + "{\"id\":\"" + RaceId + "\",\"laps\":11,\"state\":{\"kind\":\"queued\"},\"hl\":{\"sec\":166,\"state\":{\"kind\":\"sharing\"}}}]}";
                string rShared = head + "{\"id\":\"" + RaceId + "\",\"laps\":11,\"state\":{\"kind\":\"shared\"},\"hl\":{\"sec\":166,\"state\":{\"kind\":\"shared\"}}}]}";
                bool sx;
                Ok("W32-D the last race is the newest entry WITH laps: a practice first is skipped; only blips = no race",
                    VoiceCore.LastRaceId(rNormal, out sx) == RaceId && sx && VoiceCore.LastRaceId("{\"races\":[" + R1 + "]}", out sx) == "", VoiceCore.LastRaceId(rNormal, out sx));
                Ok("W32-D the checks: normal = go; no hl / hl.sec 0 = NO HIGHLIGHTS YET; queued or sharing = WAITING; shared = ALREADY ON YOUTUBE",
                    VoiceCore.RaceCheck(rNormal, "share") == "" && VoiceCore.RaceCheck(rNormal, "highlights") == "" && VoiceCore.RaceCheck(rNoHl, "highlights") == "NO HIGHLIGHTS YET" && VoiceCore.RaceCheck(rHl0, "highlights") == "NO HIGHLIGHTS YET" &&
                    VoiceCore.RaceCheck(rNoHl, "share") == "" && VoiceCore.RaceCheck(rQueued, "share") == "WAITING" && VoiceCore.RaceCheck(rQueued, "highlights") == "WAITING" &&
                    VoiceCore.RaceCheck(rShared, "share") == "ALREADY ON YOUTUBE" && VoiceCore.RaceCheck(rShared, "highlights") == "ALREADY ON YOUTUBE" && VoiceCore.RaceCheck(rShared, "watch") == "", "");
                // normal: the press goes to the race, not the practice
                libNow = rNormal;
                Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(Ans("share")), 0, 200); Press("toggle");
                bool w32 = WaitState("confirm", 8000) && WaitState("done", 4000) && WaitDid(1, 2000);
                Ok("W32-D normal case: share presses the race (not the practice), says it", w32 && Did()[0] == "c=raceshare&a=" + RaceId && Says().Count == 1 && Says()[0] == "say: Sharing the last race.", string.Join(" ", Did().ToArray()));
                string[][] chk32 = { new[] { "highlights", rNoHl, "NO HIGHLIGHTS YET" }, new[] { "highlights", rHl0, "NO HIGHLIGHTS YET" }, new[] { "share", rQueued, "WAITING" }, new[] { "highlights", rQueued, "WAITING" },
                                     new[] { "share", rShared, "ALREADY ON YOUTUBE" }, new[] { "highlights", rShared, "ALREADY ON YOUTUBE" } };
                foreach (string[] c32 in chk32)
                {
                    libNow = c32[1];
                    Gap(); Clear(); ClearSaid(); Answer(OpenAiEnvelope(Ans(c32[0])), 0, 200); Press("toggle");
                    bool d32 = WaitState("done", 8000); km = Msg(); Thread.Sleep(3300);
                    Ok("W32-D " + c32[0] + ": " + c32[2] + " (red), no window, nothing pressed, nothing said", d32 && Sv(km, "text") == c32[2] && Sv(km, "kind") == "no" && Did().Count == 0 && Says().Count == 0, Sv(km, "text") + " / " + string.Join(" ", Did().ToArray()));
                }
                libNow = libLast;

                // W16-D: the route refuses the press after the window (the pretend backend answers 409): the words say what did not happen
                Gap(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\nvoice_press_status=409\r\n");
                string[][] refused = { new[] { "share", "NOT SHARED", "c=raceshare&a=" + RaceId }, new[] { "highlights", "NOT SHARED", "c=raceshare&a=" + RaceId + ":h" } };
                foreach (string[] rf in refused)
                {
                    Gap(); Clear(); Answer(OpenAiEnvelope(Ans(rf[0])), 0, 200); Press("toggle");
                    bool rw = WaitState("confirm", 8000) && WaitState("done", 4000) && WaitDid(1, 2000); Thread.Sleep(300); km = Msg();
                    Ok("W16-D " + rf[0] + " refused after the window: " + rf[1] + " (red), one press only", rw && Sv(km, "text") == rf[1] && Sv(km, "kind") == "no" && Did()[0] == rf[2], Sv(km, "text") + " / " + string.Join(" ", Did().ToArray()));
                }
                Gap(); Clear(); Answer(OpenAiEnvelope(Ans("watch")), 0, 200); Press("toggle");
                bool wr = WaitState("done", 8000) && WaitDid(1, 2000); Thread.Sleep(300); km = Msg();
                Ok("W16-D / W25-B watch refused at once: NOT PLAYED (red), one press", wr && Sv(km, "text") == "NOT PLAYED" && Sv(km, "kind") == "no" && Did()[0] == "c=racewatch&a=" + RaceId, Sv(km, "text"));
                Gap(); Clear(); Answer(OpenAiEnvelope(drive), 0, 200); Press("toggle");
                bool dw =WaitState("confirm", 8000) && WaitState("done", 4000) && WaitDid(1, 2000); Thread.Sleep(300); km = Msg();
                Ok("W16-D a drive whose press is refused: NOT STARTED (red), the rest of its presses are not sent", dw && Sv(km, "text") == "NOT STARTED" && Sv(km, "kind") == "no" && Did().Count == 1 && Did()[0].StartsWith("c=mdpick"), Sv(km, "text") + " / " + string.Join(" ", Did().ToArray()));
                Ok("W16-D the words for each intent", VoiceCore.PressFailWords("share") == "NOT SHARED" && VoiceCore.PressFailWords("highlights") == "NOT SHARED" && VoiceCore.PressFailWords("watch") == "NOT PLAYED" && VoiceCore.PressFailWords("drive") == "NOT STARTED", "");
                Gap(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n"); Clear();

                // W22-A: an immediate press the route refuses (volume, 409) shows its failure word, never green
                Gap(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\nvoice_press_status=409\r\n"); Clear();
                Answer(OpenAiEnvelope("{\"heard\":\"volume up\",\"intent\":\"volume\",\"args\":{\"dir\":\"up\"},\"say\":\"\"}"), 0, 200); Press("toggle");
                bool vw = WaitState("done", 8000); Thread.Sleep(300); km = Msg();
                Ok("W22-A volume up refused (409): NOT DONE in red, never the plan's green", vw && Sv(km, "text") == "NOT DONE" && Sv(km, "kind") == "no" && Did().Count == 1 && Did()[0] == "c=sndvol&a=sim:+5", Sv(km, "text") + " " + Sv(km, "kind") + " / " + string.Join(" ", Did().ToArray()));
                Gap(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n"); Clear();

                // silence or noise by level: nothing is sent
                Gap(); Clear(); int sent = Requests(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n", "silent.wav");
                Press("toggle");
                bool quietDone = WaitState("done", 6000); km = Msg();
                Thread.Sleep(300);
                Ok("W19-A a quiet-room capture (peak under 2 %): TOO QUIET at once (not DIDN'T CATCH THAT), no request, nothing pressed", quietDone && Sv(km, "text") == "TOO QUIET · SPEAK UP" && Sv(km, "kind") == "no" && Requests() == sent && Did().Count == 0, Sv(km, "text") + " " + Requests() + "/" + sent);
                Ok("the wav is deleted after a silent capture too", Left() == 0, Left() + " paddock-voice-*.wav left");

                // Gemini, show: the page at once
                Gap(); Clear(); Ini("voice_url=http://127.0.0.1:" + bp + "/v1beta/models\r\nvoice_key=AIzaTEST-SECRET456\r\n");
                Ok("RIG says GEMINI with an AIza key", Voice.RigWords() == "GEMINI", Voice.RigWords());
                Answer(GeminiEnvelope(show), 0, 200);
                Press("toggle");
                Ok("show: done at once (no window)", WaitState("done", 8000), State());
                q = Last(); qb = VoiceCore.Parse(q.Body);
                Ok("one POST to models/gemini-2.5-flash:generateContent with the key in x-goog-api-key, no Authorization", q.Line.StartsWith("POST /v1beta/models/gemini-2.5-flash:generateContent ") && q.H.ContainsKey("x-goog-api-key") && q.H["x-goog-api-key"] == "AIzaTEST-SECRET456" && !q.H.ContainsKey("Authorization"), q.Line);
                Ok("the Gemini body: inline_data audio/wav with the wav, temperature 0, never the key", VoiceCore.S(qb, "contents.0.parts.1.inline_data.mime_type") == "audio/wav" && VoiceCore.S(qb, "contents.0.parts.1.inline_data.data") == b64 && VoiceCore.S(qb, "generationConfig.temperature") == "0" && q.Body.IndexOf("SECRET456", StringComparison.Ordinal) < 0, "");
                Ok("show rig: the page request (nav=rig), RIG on the top screen", Did().Count == 1 && Did()[0] == "nav=rig" && Sv(Msg(), "text") == "RIG" && Sv(Msg(), "kind") == "ok", string.Join(" ", Did().ToArray()));
                Gap(); Clear(); Ini("voice_url=http://127.0.0.1:" + bp + "/v1beta/models/\r\nvoice_key=AIzaTEST-SECRET456\r\nvoice_model=gemini-2.0-flash-lite\r\n");
                Answer(GeminiEnvelope(show), 0, 200); Press("toggle"); WaitState("done", 8000);
                Ok("voice_model= picks another model", Last().Line.StartsWith("POST /v1beta/models/gemini-2.0-flash-lite:generateContent "), Last().Line);

                // unknown, a fenced answer, a timeout, an error
                Gap(); Clear(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n");
                Answer(OpenAiEnvelope(unknown), 0, 200); Press("toggle"); WaitState("done", 8000); km = Msg();
                string hw = VoiceCore.Heard("what is the weather like on mars this afternoon and will it rain on the track later");
                Ok("unknown: DIDN'T CATCH THAT · his words (cut at 60), red for 6 s, nothing pressed", Sv(km, "text") == "DIDN'T CATCH THAT \u00b7 " + hw && Sv(km, "kind") == "no" && Sv(km, "showMs") == "6000" && Did().Count == 0, Sv(km, "text"));
                Ok("W33-C unknown: /api/voice say is empty beside DIDN'T CATCH THAT", Sv(Obj(Voice.Json()), "say") == "", Voice.Json());
                Ok("W25-B unknown: the say is a reprompt from his lists (\"Try: practice at Road America.\"), the words stay DIDN'T CATCH THAT", Says().Count > 0 && Says()[Says().Count - 1] == "say: Try: practice at Road America.", string.Join(" | ", Says().ToArray()));
                Gap(); Clear();
                Answer(OpenAiEnvelope("```json\n{\"heard\":\"go home\",\"intent\":\"show\",\"args\":{\"page\":\"home\"},\"say\":\"Home.\"}\n```"), 0, 200); Press("toggle"); WaitState("done", 8000);
                Ok("a fenced answer works the same (nav=home)", Did().Count == 1 && Did()[0] == "nav=home", string.Join(" ", Did().ToArray()));
                Gap(); Clear(); Voice.TimeoutMs = 1500;
                Answer(OpenAiEnvelope(drive), 4000, 200); Press("toggle");
                Ok("no answer in time (the timeout, 1.5 s here): NO ANSWER · TRY AGAIN in red, state failed, nothing pressed", WaitState("failed", 6000) && Sv(Msg(), "text") == "NO ANSWER \u00b7 TRY AGAIN" && Sv(Msg(), "kind") == "no" && Did().Count == 0, State() + " " + Sv(Msg(), "text"));
                Ok("the wav is deleted after a failure too", Left() == 0, Left() + " paddock-voice-*.wav left");
                Voice.TimeoutMs = 12000; Thread.Sleep(3000);
                // W19-A: the pretend backend refuses with each provider's real error body (errors.list): the body's code picks the words
                foreach (string[] e in errors)
                {
                    int code = int.Parse(e[0]);
                    Gap(); Clear(); int n0 = Requests(); Answer(e[2], 0, code); Press("toggle");
                    string want = e[1];
                    bool f = WaitState("failed", 6000); Thread.Sleep(300);
                    Ok("W19-A the provider answers " + code + " " + VoiceCore.ErrorCode(e[2]) + ": " + want + " in red, one request, no retry, nothing pressed", f && Sv(Msg(), "text") == want && Sv(Msg(), "kind") == "no" && Requests() == n0 + 1 && Did().Count == 0, State() + " " + Sv(Msg(), "text"));
                }
                Thread.Sleep(500);
                int before = Requests();
                Gap(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n", "missing.wav"); Press("toggle");
                Ok("no recording (ffmpeg did not start): NO MIC · CHECK HEADSET, no request", WaitState("failed", 6000) && Sv(Msg(), "text") == "NO MIC · CHECK HEADSET" && Requests() == before, Sv(Msg(), "text"));

                // W19-A: the mic at press time, from the device list seam (voice_devices=)
                string key1 = oaUrl + "voice_key=sk-test-SECRET123\r\n";
                Gap(); Clear(); ClearTones(); Ini(key1 + "voice_devices=none\r\n"); before = Requests(); Press("toggle");
                Ok("W19-A an empty device list (this rig's listing today): NO MIC · PLUG ONE IN, no tone, no request", WaitState("failed", 6000) && Sv(Msg(), "text") == "NO MIC · PLUG ONE IN" && Requests() == before && Tones().Count == 0, Sv(Msg(), "text"));
                Gap(); Ini(key1 + "voice_devices=fail\r\n"); Press("toggle");
                Ok("W19-A ffmpeg cannot list devices (it did not start): NO MIC · CHECK HEADSET, no request", WaitState("failed", 6000) && Sv(Msg(), "text") == "NO MIC · CHECK HEADSET" && Requests() == before, Sv(Msg(), "text"));
                Gap(); Clear(); Voice.LastMic = ""; Ini(key1 + "mic=Microphone (Arctis Nova Pro Wireless)\r\nvoice_devices=file:" + Path.Combine(fixtures, "devices-new.stderr") + "\r\n"); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle");
                Ok("W19-A the MIC setting (the registry's full name) picks ffmpeg's cut-short device name, and the press goes on", WaitState("done", 8000) && Voice.LastMic == "Microphone (Arctis Nova Pro Wir" && Did().Count == 1 && Did()[0] == "nav=rig", Voice.LastMic);
                Gap(); Clear(); Voice.LastMic = ""; Ini(key1 + "mic=Blue Yeti\r\nvoice_devices=file:" + Path.Combine(fixtures, "devices-old.stderr") + "\r\n"); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle");
                Ok("W19-A a MIC setting no device matches: the first capture device (old ffmpeg's listing)", WaitState("done", 8000) && Voice.LastMic == "Headset Microphone (Arctis Nova Pro Wireless)", Voice.LastMic);
                // STARTING until the wav grows past its header (the pretend mic opens after 0.6 s and records 1.5 s more), then LISTENING and the tone
                Gap(); Clear(); ClearTones(); Ini(key1 + "voice_capture_ms=600\r\nvoice_capture_hold=1500\r\n"); Answer(OpenAiEnvelope(show), 0, 200);
                r = Press("toggle"); Thread.Sleep(250); km = Msg(); int tonesEarly = Tones().Count; string stEarly = State();
                Ok("W19-A before the mic opens: STARTING on the top screen, no tone yet, state starting (the key follows it)", r.Contains("\"say\":\"STARTING\"") && Sv(km, "text") == "STARTING" && Sv(km, "kind") == "wait" && tonesEarly == 0 && stEarly == "starting", Sv(km, "text") + " " + tonesEarly + " " + stEarly);
                Thread.Sleep(750); km = Msg();
                Ok("W19-A once the wav has grown past its header: LISTENING and the start tone", Sv(km, "text") == "LISTENING" && Tones().Count == 1 && Tones()[0] == "start", Sv(km, "text") + " " + string.Join(" ", Tones().ToArray()));
                Thread.Sleep(400); r = Press("toggle");
                Ok("W19-A a second press stops it (THINKING) and the press goes on to the answer", r.Contains("\"say\":\"THINKING\"") && WaitState("done", 8000) && Did().Count == 1 && Did()[0] == "nav=rig" && Tones().Count == 2 && Tones()[1] == "stop", r);
                // W24-A: the poll tells the truth: starting -> listening -> thinking -> confirm (with left) -> done, and key -> ready when a key appears
                Gap(); Clear(); ClearTones(); Ini(key1 + "voice_capture_ms=500\r\nvoice_capture_hold=300\r\n"); Answer(OpenAiEnvelope(drive), 500, 200);
                Press("toggle");
                List<string> seq = new List<string>(); List<string> lefts = new List<string>(); string lastSt = ""; int noHint = 0, polls = 0; string hintSeen = "";
                DateTime seqEnd = DateTime.UtcNow.AddSeconds(12);
                while (DateTime.UtcNow < seqEnd)
                {
                    Dictionary<string, object> vj = Obj(Voice.Json()); string st = Sv(vj, "state"); polls++; if (!vj.ContainsKey("hint")) noHint++; else hintSeen = Sv(vj, "hint");
                    if (st != lastSt) { seq.Add(st); lastSt = st; }
                    if (st == "confirm") { string lf = Sv(vj, "left"); if (lefts.Count == 0 || lefts[lefts.Count - 1] != lf) lefts.Add(lf); }
                    if (st == "done") break;
                    Thread.Sleep(20);
                }
                Ok("W24-A the poll's states in order: starting, listening, thinking, confirm, done", string.Join(",", seq.ToArray()) == "starting,listening,thinking,confirm,done", string.Join(",", seq.ToArray()));
                Ok("W24-A the confirm state carries left = whole seconds of the 3 s window (3, 2, 1) and no other state carries it", lefts.Count >= 3 && lefts[0] == "3" && lefts.Contains("2") && lefts.Contains("1") && !Obj(Voice.Json()).ContainsKey("left"), string.Join(",", lefts.ToArray()));
                // W25-C: the hint, present in every state the poll passed through, from his newest drive; the fallback; the track alone for RIG
                Ok("W25-C /api/voice carries hint in every state of a press (" + polls + " polls: starting, listening, thinking, confirm, done)", polls > 20 && noHint == 0 && hintSeen.StartsWith("TRY · PRACTICE AT "), polls + " polls, " + noHint + " without");
                Func<string> listsWas = Voice.ListsJson;
                Voice.ListsJson = delegate () { return listsRecent; };
                Ok("W25-C the hint from a pretend recents list: his newest drive (MX-5 Cup at Road America), labels in caps, the names in their own case",
                    Sv(Obj(Voice.Json()), "hint") == "TRY · PRACTICE AT Road America IN THE MX-5 Cup" && Voice.HintTrack() == "Road America", Sv(Obj(Voice.Json()), "hint"));
                Voice.ListsJson = delegate () { return "{\"recent\":[{\"car\":\"Toyota GR86\",\"track\":\"Lime Rock Park\",\"layout\":\"Grand Prix\",\"last\":\"2026-12-05T10:00:00Z\"},{\"car\":\"Mazda MX-5 Cup\",\"track\":\"Road America\",\"last\":\"2026-12-06T10:00:00Z\"}],\"cars\":[{\"name\":\"Toyota GR86\",\"short\":\"GR86\"},{\"name\":\"Mazda MX-5 Cup\",\"short\":\"MX-5 Cup\"}],\"tracks\":[{\"name\":\"Lime Rock Park\",\"short\":\"LIME ROCK\"},{\"name\":\"Road America\",\"short\":\"Road America\"}]}"; };
                Ok("W25-C the hint follows the lists when they change (not stuck on the first answer)", Sv(Obj(Voice.Json()), "hint") == "TRY · PRACTICE AT Road America IN THE MX-5 Cup", Sv(Obj(Voice.Json()), "hint"));
                Voice.ListsJson = delegate () { return "{\"recent\":[],\"cars\":[],\"tracks\":[{\"name\":\"Road America\",\"short\":\"Road America\"},{\"name\":\"Lime Rock Park\",\"short\":\"LIME ROCK\"}]}"; };
                Ok("W25-C no drive yet: TRY · PRACTICE AT <the first track of his lists>", Sv(Obj(Voice.Json()), "hint") == "TRY · PRACTICE AT Road America" && Voice.HintTrack() == "Road America", Sv(Obj(Voice.Json()), "hint"));
                Voice.ListsJson = delegate () { return "{}"; };
                Ok("W25-C no lists at all: the field is still there, empty (and no em dash anywhere in a hint)", Obj(Voice.Json()).ContainsKey("hint") && Sv(Obj(Voice.Json()), "hint") == "" && Voice.HintTrack() == "", Voice.Json());
                Voice.ListsJson = listsWas;
                Gap(); Ini(oaUrl); r = Press("toggle");
                Ok("W24-A no key: the press is refused (KEYNEEDED) and the poll says key", r.StartsWith("409 ") && State() == "key", r + " " + State());
                Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n");
                Ok("W24-A a pasted key clears KEY NEEDED without a press: the poll says ready", State() == "ready", State());
                // nothing arrives within 1.5 s: NO MIC
                Gap(); Clear(); ClearTones(); before = Requests(); Ini(key1 + "voice_capture_ms=4000\r\n"); System.Diagnostics.Stopwatch nm = System.Diagnostics.Stopwatch.StartNew(); Press("toggle");
                bool nmFail = WaitState("failed", 4000); long nmAt = nm.ElapsedMilliseconds;
                Ok("W19-A no audio within 1.5 s: NO MIC · CHECK HEADSET (after about 1.5 s, not 10), no tone, no request", nmFail && Sv(Msg(), "text") == "NO MIC · CHECK HEADSET" && nmAt >= 1400 && nmAt < 3500 && Tones().Count == 0 && Requests() == before, nmAt + " ms " + Sv(Msg(), "text"));
                // W22-A: ffmpeg's last words are in the NO MIC log line (the pretend capture says them through the seam)
                Gap(); Clear(); ClearTones(); Ini(key1 + "voice_capture_ms=4000\r\nvoice_capture_stderr=first line|[dshow @ 0] Could not run graph (device in use)|[in#0 @ 0] Error opening input: I/O error|" + new string('z', 200) + "\r\n"); Press("toggle");
                bool tailFail = WaitState("failed", 4000); Log.Flush(3000); string tlog = File.ReadAllText(Log.FilePath);
                Ok("W22-A NO MIC logs ffmpeg's last three stderr lines (160 characters each, the first line left out)", tailFail && tlog.Contains("ffmpeg said: [dshow @ 0] Could not run graph (device in use) | [in#0 @ 0] Error opening input: I/O error | " + new string('z', 160)) && !tlog.Contains("first line") && !tlog.Contains(new string('z', 161)), "");
                // W22-A: a listing slower than 1 s shows STARTING again once it is read
                Gap(); Clear(); ClearTones(); Ini(key1 + "voice_list_ms=1200\r\nvoice_capture_ms=300\r\nvoice_capture_hold=1500\r\n"); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle");
                Thread.Sleep(1350); km = Msg();
                Ok("W22-A a slow listing (1.2 s): STARTING is shown again after it (the mic opens 0.3 s later)", Sv(km, "text") == "STARTING" || Sv(km, "text") == "LISTENING", Sv(km, "text"));
                WaitState("done", 8000); Thread.Sleep(300); before = Requests();     // this one asked the pretend model once
                // a 1-byte wav after a normal end, and a press stopped before 100 ms of audio: DIDN'T CATCH THAT, never NO MIC
                Gap(); Clear(); Ini(key1, "one-byte.wav"); Press("toggle");
                bool sh = WaitState("done", 6000); km = Msg();
                Ok("W19-A a 1-byte wav after a normal end: DIDN'T CATCH THAT (not NO MIC), no request", sh && Sv(km, "text") == VoiceCore.DidntCatch && Sv(km, "kind") == "no" && Requests() == before, Sv(km, "text"));
                Gap(); Clear(); Ini(key1 + "voice_capture_ms=3000\r\n"); Press("toggle"); Thread.Sleep(1100); r = Press("toggle");
                bool sh2 = WaitState("done", 6000); km = Msg();
                Ok("W19-A a press stopped before the mic gave audio: DIDN'T CATCH THAT (not NO MIC), no request", sh2 && Sv(km, "text") == VoiceCore.DidntCatch && Requests() == before, Sv(km, "text") + " " + State());

                // W17-C: no ffmpeg (vault\bin\ffmpeg.exe) is a rig fault, not the mic: NO RECORDER (no voice_capture seam: the real path)
                if (!File.Exists(Recorder.FfmpegExe))
                {
                    int before2 = Requests();
                    Gap(); File.WriteAllText(ini, "; throw-away (tests\\voice-test.ps1)\r\nvoice_speak=0\r\n" + oaUrl + "voice_key=sk-test-SECRET123\r\n"); Press("toggle");
                    Ok("no ffmpeg: VOICE - NO RECORDER, no request", WaitState("failed", 6000) && Sv(Msg(), "text") == "VOICE · NO RECORDER" && Requests() == before2, Sv(Msg(), "text"));
                }
                else Ok("ffmpeg is installed here, so NO RECORDER cannot be shown (this check runs on a PC without vault\\bin\\ffmpeg.exe)", true, "");

                // W22-B TEST MIC: the picked mic opens for 2 s; no model, no key, nothing spoken, the TALK key's banner untouched
                {
                    int tmReq = Requests(); double pk1 = VoiceCore.PeakPercent(wavBytes), pkq = VoiceCore.PeakPercent(File.ReadAllBytes(Path.Combine(fixtures, "silent.wav")));
                    string midot = "·";
                    Gap(); Clear(); ClearTones(); ClearSaid(); Ini(oaUrl); Voice.LastMic = "";      // no voice_key: the test needs none
                    string bannerBefore = Sv(Msg(), "text") + "|" + Sv(Msg(), "kind"); string stBefore = State();
                    r = Press("testmic"); Dictionary<string, object> tj = Obj(r.Substring(4));
                    Ok("W22-B TEST MIC with a loud capture and no key: 200, ok, say MIC OK · <peak> %", r.StartsWith("200 ") && Sv(tj, "ok") == "True" && Sv(tj, "say") == "MIC OK " + midot + " " + Math.Round(pk1).ToString("0") + " %" && Math.Round(pk1) > 2, r);
                    Ok("W22-B ... no request to any model, nothing spoken, no tone, the TALK banner and state untouched, the test wav deleted",
                        Requests() == tmReq && Said().Count == 0 && Tones().Count == 0 && Sv(Msg(), "text") + "|" + Sv(Msg(), "kind") == bannerBefore && State() == stBefore && !File.Exists(wav + ".test.wav") && Did().Count == 0, Requests() + " " + Sv(Msg(), "text"));
                    Ok("W22-B ... the same device pick as a press is not stored (LastMic is TALK's)", Voice.LastMic == "", Voice.LastMic);
                    Ini(oaUrl, "silent.wav"); r = Press("testmic"); tj = Obj(r.Substring(4));
                    Ok("W22-B a quiet capture: 409, MIC · TOO QUIET · <peak> %", r.StartsWith("409 ") && Sv(tj, "ok") == "False" && Sv(tj, "say") == "MIC " + midot + " TOO QUIET " + midot + " " + Math.Round(pkq).ToString("0") + " %", r);
                    Ini(oaUrl + "voice_devices=none\r\n"); r = Press("testmic");
                    Ok("W22-B no capture device: NO MIC · PLUG ONE IN (409), and the reason is in the log", r.StartsWith("409 ") && r.Contains("\"say\":\"NO MIC " + midot + " PLUG ONE IN\""), r);
                    Log.Flush(3000); Ok("W22-B ... the log says why (no capture device) and never the key", File.ReadAllText(Log.FilePath).Contains("voice: test mic: no mic (no capture device)"), "");
                    Ini(oaUrl, "missing.wav"); r = Press("testmic");
                    Ok("W22-B the recorder cannot start: NO MIC · CHECK HEADSET", r.StartsWith("409 ") && r.Contains("\"say\":\"NO MIC " + midot + " CHECK HEADSET\""), r);
                    Ini(oaUrl + "voice_capture_ms=4000\r\n"); System.Diagnostics.Stopwatch tsw = System.Diagnostics.Stopwatch.StartNew(); r = Press("testmic");
                    Ok("W22-B no audio from the mic: NO MIC · CHECK HEADSET after about 1.5 s", r.Contains("\"say\":\"NO MIC " + midot + " CHECK HEADSET\"") && tsw.ElapsedMilliseconds >= 1400 && tsw.ElapsedMilliseconds < 3500, tsw.ElapsedMilliseconds + " ms " + r);
                    Ini(oaUrl + "voice_capture_ms=100\r\nvoice_capture_hold=5000\r\n"); tsw.Restart(); r = Press("testmic");
                    Ok("W22-B a mic that keeps going is stopped after 2 s", r.StartsWith("200 ") && tsw.ElapsedMilliseconds >= 1900 && tsw.ElapsedMilliseconds < 4000, tsw.ElapsedMilliseconds + " ms");
                    Watch.SimState = "live"; Ini(oaUrl); Clear(); Voice.LastMic = "x"; r = Press("testmic");
                    Ok("W22-B a session is on: NOT NOW · SESSION ON (409), the mic never opened", r.StartsWith("409 ") && r.Contains("\"say\":\"NOT NOW " + midot + " SESSION ON\"") && Voice.LastMic == "x", r);
                    Watch.SimState = "off";
                    Gap(); Clear(); Ini(oaUrl + "voice_key=sk-test-SECRET123\r\nvoice_capture_ms=3000\r\n"); Press("toggle");
                    r = Press("testmic");
                    Ok("W22-B while TALK is listening: BUSY · TRY AGAIN (409), TALK goes on", r.StartsWith("409 ") && r.Contains("\"say\":\"BUSY " + midot + " TRY AGAIN\"") && (State() == "starting" || State() == "listening"), r + " " + State());
                    Press("cancel"); Gap(); Clear(); Ini(oaUrl);
                    Ok("W22-B after the cancel the test works again", Press("testmic").StartsWith("200 "), "");
                }

                // ======== W25-A: the small truths ========
                {
                    string[] w25words = { VoiceCore.NoMicNone, VoiceCore.NoMicHeadset, VoiceCore.KeyWrong, VoiceCore.NoCredit, VoiceCore.TooQuiet, VoiceCore.NoAnswer };
                    bool w25form = true; string w25bad = "";
                    foreach (string wd in w25words)
                    {
                        string[] wparts = wd.Replace(" · ", " ").Split(' ');     // the middle dot is a separator, not a word
                        if (wparts.Length > 5 || wd != wd.ToUpperInvariant() || !wd.Contains("·") || wd.IndexOf((char)0x2014) >= 0) { w25form = false; w25bad += wd + "; "; }
                    }
                    Ok("W25-A the failure words end in the next step: caps, the middle dot, 5 words or fewer", w25form && VoiceCore.NoMicNone == "NO MIC · PLUG ONE IN" && VoiceCore.NoMicHeadset == "NO MIC · CHECK HEADSET" && VoiceCore.KeyWrong == "KEY WRONG · PASTE AGAIN" &&
                        VoiceCore.NoCredit == "NO CREDIT · TOP UP" && VoiceCore.TooQuiet == "TOO QUIET · SPEAK UP" && VoiceCore.NoAnswer == "NO ANSWER · TRY AGAIN", w25bad);

                    // 1 + 2: no key: KEY NEEDED also opens RIG (where PASTE KEY is); the press silences the last say first
                    Gap(); Clear(); ClearSaid(); Ini(oaUrl);
                    r = Press("toggle");
                    Ok("W25-A a KEY NEEDED press also opens RIG (the show intent's own page door), and it still says VOICE · KEY NEEDED (409)", r.StartsWith("409 ") && r.Contains("KEY NEEDED") && Did().Count == 1 && Did()[0] == "nav=rig", r + " / " + string.Join(" ", Did().ToArray()));
                    Ok("W25-A ... and the barge-in stop came first (Spoken: cancel)", Said().Count >= 1 && Said()[0] == "cancel", string.Join(" | ", Said().ToArray()));
                    Gap(); Clear(); ClearSaid(); Ini(key1);
                    Answer(OpenAiEnvelope(show), 0, 200); Press("toggle"); bool w25a = WaitState("done", 8000);
                    Gap(); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle"); bool w25b = WaitState("done", 8000); Thread.Sleep(200);
                    List<string> w25s = Said();
                    Ok("W25-A barge-in: every new press stops the last say before it listens (Spoken: cancel, say, cancel, say)", w25a && w25b && w25s.Count == 4 && w25s[0] == "cancel" && w25s[1].StartsWith("say: ") && w25s[2] == "cancel" && w25s[3].StartsWith("say: "), string.Join(" | ", w25s.ToArray()));

                    // 3: in the car nothing is spoken; an ok earcon when a plan is accepted, a low no earcon on a failure
                    Gap(); Clear(); ClearSaid(); ClearTones(); Ini(key1 + "voice_incar=1\r\n");
                    Answer(OpenAiEnvelope(show), 0, 200); Press("toggle"); bool w25c = WaitState("done", 8000); Thread.Sleep(200);
                    Ok("W25-A in the car: a plan accepted = nothing spoken and the ok earcon after the start and stop tones", w25c && Says().Count == 0 && Tones().Count == 3 && Tones()[0] == "start" && Tones()[1] == "stop" && Tones()[2] == "ok", string.Join(" ", Tones().ToArray()) + " / " + string.Join(" | ", Said().ToArray()));
                    Gap(); Clear(); ClearTones(); Answer(OpenAiEnvelope(unknown), 0, 200); Press("toggle"); bool w25d = WaitState("done", 8000); Thread.Sleep(200);
                    Ok("W25-A in the car: DIDN'T CATCH THAT (a failure word in Done) = the low no earcon", w25d && Tones().Count == 3 && Tones()[2] == "no", string.Join(" ", Tones().ToArray()));
                    Gap(); Clear(); ClearTones(); Answer(OpenAiEnvelope(show), 0, 401); Press("toggle"); bool w25e = WaitState("failed", 8000); Thread.Sleep(200);
                    Ok("W25-A in the car: a provider refusal (Fail) = the low no earcon", w25e && Tones().Count == 3 && Tones()[2] == "no", string.Join(" ", Tones().ToArray()));
                    Gap(); Clear(); ClearTones(); ClearSaid(); Ini(key1); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle"); WaitState("done", 8000); Thread.Sleep(200);
                    Ok("W25-A out of the car: no earcons (start, stop only) and the say is recorded", Tones().Count == 2 && Says().Count == 1, string.Join(" ", Tones().ToArray()));

                    // 5: the warm HEAD is logged, not sent, once per press with a key; never while a session is on
                    int warm0 = CountOf(LogText(), "voice: warm api.openai.com");
                    Gap(); Clear(); Ini(key1); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle"); WaitState("done", 8000);
                    int warm1 = CountOf(LogText(), "voice: warm api.openai.com");
                    Gap(); Clear(); Ini("voice_url=http://127.0.0.1:" + bp + "/v1beta/models\r\nvoice_key=AIzaTEST-SECRET456\r\n"); Answer(GeminiEnvelope(show), 0, 200); Press("toggle"); WaitState("done", 8000);
                    string w25log1 = LogText();
                    Ok("W25-A the warm HEAD during LISTENING is only logged in test mode: voice: warm api.openai.com / generativelanguage.googleapis.com", warm1 == warm0 + 1 && w25log1.Contains("voice: warm generativelanguage.googleapis.com"), warm0 + "/" + warm1);
                    Watch.SimState = "live"; Gap(); Clear(); Ini(key1); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle"); WaitState("done", 8000);
                    int warm2 = CountOf(LogText(), "voice: warm api.openai.com"); Watch.SimState = "off";
                    Ok("W25-A warm HEAD also fires during session for low-latency pit radio", warm2 == warm1 + 1, warm1 + "/" + warm2);

                    // 6: the voice name through reflection: Rate 1, SelectVoice, a name that is not installed is logged once
                    Ini(oaUrl + "voice_say_voice=Zira Fake\r\n"); FakeSynth fs1 = new FakeSynth(); Voice.ApplySynth(fs1);
                    Ok("W25-A voice_say_voice= picks the voice by name (SelectVoice) and the rate is 1", fs1.Rate == 1 && fs1.Chosen == "Zira Fake", fs1.Rate + " " + fs1.Chosen);
                    Ini(oaUrl + "voice_say_voice=Missing Voice\r\n"); FakeSynth fs2 = new FakeSynth(), fs3 = new FakeSynth(); Voice.ApplySynth(fs2); Voice.ApplySynth(fs3);
                    Ok("W25-A a voice that is not installed: the default stays, logged once", fs2.Chosen == "" && fs3.Chosen == "" && fs2.Rate == 1 && CountOf(LogText(), "voice: say voice \"Missing Voice\" is not installed") == 1, fs2.Chosen);
                    Ini(oaUrl); FakeSynth fs4 = new FakeSynth(); Voice.ApplySynth(fs4);
                    Ok("W25-A no voice_say_voice= : the default voice, the rate still 1", fs4.Chosen == "" && fs4.Rate == 1, fs4.Chosen);
                    Gap(); ClearSaid(); Ini(key1 + "voice_say_voice=Test Voice Z\r\n"); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle"); WaitState("done", 8000); Thread.Sleep(200);
                    List<string> w25v = Said();
                    Ok("W25-A the synthesizer is created during LISTENING (before the say), once per name", w25v.Count >= 3 && w25v[0] == "cancel" && w25v[1] == "voice: Test Voice Z" && w25v[2].StartsWith("say: "), string.Join(" | ", w25v.ToArray()));

                    // 7: the token usage in the log line
                    string oaUse = "\"usage\":{\"prompt_tokens\":1210,\"completion_tokens\":42,\"prompt_tokens_details\":{\"audio_tokens\":800}}";
                    string gmUse = "\"usageMetadata\":{\"promptTokenCount\":930,\"candidatesTokenCount\":31,\"promptTokensDetails\":[{\"modality\":\"TEXT\",\"tokenCount\":130},{\"modality\":\"AUDIO\",\"tokenCount\":800}]}";
                    string oaEnv = OpenAiEnvelope(show), gmEnv = GeminiEnvelope(show);
                    Ok("W25-A VoiceCore.Usage: OpenAI prompt+completion with the audio detail, Gemini the same, none reported = \"\"", VoiceCore.Usage("openai", oaEnv.Substring(0, oaEnv.Length - 1) + "," + oaUse + "}") == "tokens 1210+42 (audio 800)" && VoiceCore.Usage("gemini", gmEnv.Substring(0, gmEnv.Length - 1) + "," + gmUse + "}") == "tokens 930+31 (audio 800)" && VoiceCore.Usage("openai", oaEnv) == "" && VoiceCore.Usage("gemini", "junk") == "" &&
                        VoiceCore.Usage("openai", oaEnv.Substring(0, oaEnv.Length - 1) + ",\"usage\":{\"prompt_tokens\":5,\"completion_tokens\":2}}") == "tokens 5+2", "");
                    Gap(); Clear(); Ini(key1); Answer(oaEnv.Substring(0, oaEnv.Length - 1) + "," + oaUse + "}", 0, 200); Press("toggle"); WaitState("done", 8000);
                    Gap(); Clear(); Ini("voice_url=http://127.0.0.1:" + bp + "/v1beta/models\r\nvoice_key=AIzaTEST-SECRET456\r\n"); Answer(gmEnv.Substring(0, gmEnv.Length - 1) + "," + gmUse + "}", 0, 200); Press("toggle"); WaitState("done", 8000);
                    string w25log2 = LogText();
                    Ok("W25-A the voice log line carries the tokens: (n s, peak 18 %, tokens 1210+42 (audio 800)) for OpenAI and tokens 930+31 for Gemini", System.Text.RegularExpressions.Regex.IsMatch(w25log2, "voice: heard \"[^\"]*\" -> show rig \\(\\d+\\.\\d s, peak 18 %, tokens 1210\\+42 \\(audio 800\\)\\)") && System.Text.RegularExpressions.Regex.IsMatch(w25log2, "-> show rig \\(\\d+\\.\\d s, peak 18 %, tokens 930\\+31 \\(audio 800\\)\\)"), "");

                    // 8: TALK refuses while TEST MIC runs
                    Gap(); Clear(); Ini(key1 + "voice_capture_ms=100\r\nvoice_capture_hold=5000\r\n");
                    string w25tm = ""; Thread w25t = new Thread(delegate () { w25tm = Press("testmic"); }); w25t.Start(); Thread.Sleep(400);
                    r = Press("toggle"); string w25st = State();
                    w25t.Join(8000);
                    Ok("W25-A TALK during TEST MIC: 409 BUSY · TRY AGAIN, nothing started, the state untouched", r.StartsWith("409 ") && r.Contains("\"say\":\"BUSY · TRY AGAIN\"") && w25st != "starting" && w25st != "listening" && w25tm.StartsWith("200 "), r + " " + w25st + " / " + w25tm);
                    Gap(); Ini(key1); Thread.Sleep(100);

                    // 8b: a cancel during a slow listing starts no ffmpeg (no capture, no wav)
                    Gap(); Clear(); Ini(key1 + "voice_list_ms=1200\r\n"); int rs0 = Voice.RecStarts;
                    Press("toggle"); Thread.Sleep(300); r = Press("cancel"); Thread.Sleep(1600);
                    Ok("W25-A a cancel during the device listing: no capture is started, no wav is made, the state is ready", Voice.RecStarts == rs0 && Left() == 0 && State() == "ready" && r.Contains("CANCELLED"), Voice.RecStarts + "/" + rs0 + " " + Left() + " " + State());
                    // the wav is named per press: paddock-voice-<gen>.wav; an older run's cleanup never hits a newer press's file
                    Gap(); Clear(); Ini(key1 + "voice_capture_ms=100\r\nvoice_capture_hold=4000\r\n");
                    Press("toggle"); Thread.Sleep(500);
                    string[] wf1 = Directory.GetFiles(Path.GetDirectoryName(wav), "paddock-voice*.wav");
                    Press("cancel"); Thread.Sleep(300); Gap(); Press("toggle"); Thread.Sleep(900);
                    string[] wf2 = Directory.GetFiles(Path.GetDirectoryName(wav), "paddock-voice*.wav");
                    Ok("W25-A the wav is named per press (paddock-voice-<gen>.wav, never paddock-voice.wav); the old press's cleanup leaves the new press's file alone",
                        wf1.Length == 1 && System.Text.RegularExpressions.Regex.IsMatch(Path.GetFileName(wf1[0]), "^paddock-voice-\\d+\\.wav\\z") && wf2.Length == 1 && System.Text.RegularExpressions.Regex.IsMatch(Path.GetFileName(wf2[0]), "^paddock-voice-\\d+\\.wav\\z") && wf1[0] != wf2[0] && !File.Exists(wav), string.Join(",", wf1) + " / " + string.Join(",", wf2));
                    Press("cancel"); Thread.Sleep(600); Gap();

                    // 8c: the peak skips the first 300 ms: a beep there then silence is TOO QUIET; the same audio over its whole length is not
                    byte[] beep = (byte[])wavBytes.Clone();
                    for (int bi = 44 + 6400; bi < beep.Length; bi++) beep[bi] = 0;      // the first 200 ms keep the tone, the rest is silence
                    string beepWav = Path.Combine(tmp, "beep-then-silence.wav"); File.WriteAllBytes(beepWav, beep);
                    Ok("W25-A the peak with a beep in the first 300 ms then silence: under the floor with the skip, over it without", VoiceCore.PeakPercent(beep) > 10 && VoiceCore.PeakPercent(beep, VoiceCore.BeepSkipMs) < VoiceCore.SilenceFloorPct && VoiceCore.PeakPercent(wavBytes, VoiceCore.BeepSkipMs) > 10 && VoiceCore.PeakPercent(full, 0) > 99 && VoiceCore.PeakPercent(cut, 300) == 0, VoiceCore.PeakPercent(beep) + "/" + VoiceCore.PeakPercent(beep, 300));
                    Gap(); Clear(); Ini(key1, beepWav); int w25sent = Requests(); Press("toggle"); bool w25q = WaitState("done", 6000); km = Msg(); Thread.Sleep(200);
                    Ok("W25-A a press whose only sound is the start beep: TOO QUIET · SPEAK UP, nothing sent", w25q && Sv(km, "text") == "TOO QUIET · SPEAK UP" && Requests() == w25sent, Sv(km, "text"));
                    File.Delete(beepWav);

                    // 8d: dash\voice.key wins over voice_key= in irdash.ini; the log says which, never the key
                    string keyFile25 = Path.Combine(tmp, "voice.key");
                    Gap(); Ini(key1);
                    File.WriteAllText(keyFile25, "AIzaTEST-FILEKEY789");
                    string w25prov = Voice.RigWords(); string w25p2 = Voice.Provider();
                    File.Delete(keyFile25);
                    string w25prov2 = Voice.RigWords();
                    string w25log3 = LogText();
                    Ok("W25-A dash\\voice.key over a stale voice_key= in irdash.ini: GEMINI with both, OPENAI once the file is gone", w25prov == "GEMINI" && w25p2 == "gemini" && w25prov2 == "OPENAI", w25prov + " " + w25prov2);
                    Ok("W25-A the log says the source once per change and never the key", w25log3.Contains("voice: key from voice.key (irdash.ini also has voice_key=, not used)") && w25log3.Contains("voice: key from irdash.ini") && w25log3.IndexOf("FILEKEY", StringComparison.Ordinal) < 0, "");

                    // 8e: failed and done fade to ready after 30 s (a shortened cap here)
                    Ok("W25-A the decay is 30 s by default", Voice.DecayMs == 30000, Voice.DecayMs + "");
                    Gap(); Clear(); Ini(key1 + "voice_devices=none\r\n"); Press("toggle"); bool w25f = WaitState("failed", 6000);
                    Voice.DecayMs = 1500; string w25at = State(); Thread.Sleep(1700); string w25after = State();
                    Ok("W25-A failed fades to ready after the decay (Json reports ready)", w25f && w25at == "failed" && w25after == "ready" && Sv(Obj(Voice.Json()), "state") == "ready", w25at + " -> " + w25after);
                    Voice.DecayMs = 30000; Gap(); Clear(); Ini(key1); Answer(OpenAiEnvelope(show), 0, 200); Press("toggle"); bool w25g = WaitState("done", 6000);
                    Voice.DecayMs = 1500; string w25d1 = State(); Thread.Sleep(1700); string w25d2 = State(); Voice.DecayMs = 30000;
                    Ok("W25-A done fades to ready too", w25g && w25d1 == "done" && w25d2 == "ready", w25d1 + " -> " + w25d2);
                    Gap(); Ini(oaUrl);
                }

                Console.WriteLine("Section 3. the routes on irdash's real Server (port " + port + ")");
                Gap(); Ini(oaUrl);
                string www = Path.Combine(tmp, "www"); Directory.CreateDirectory(Path.Combine(www, "app")); File.WriteAllText(Path.Combine(www, "app\\index.html"), "<!doctype html><title>t</title>");
                RigPage.IniPath = ini;
                Server srv = new Server(port, www, Path.GetTempPath());
                srv.Start();
                Thread.Sleep(1500);
                string[] g = Get("/api/voice"); Dictionary<string, object> o = Obj(g[1]);
                Ok("GET /api/voice: 200 {state, heard, plan, say, provider}", g[0] == "200" && o != null && o.ContainsKey("state") && o.ContainsKey("heard") && o.ContainsKey("plan") && o.ContainsKey("say") && Sv(o, "provider") == "none", g[0] + " " + g[1]);
                g = Get("/api/do?c=talk&a=status"); o = Obj(g[1]);
                Ok("GET /api/do?c=talk&a=status: 200 JSON {ok, say, voice: {state ...}}", g[0] == "200" && o != null && o.ContainsKey("ok") && o.ContainsKey("say") && o["voice"] is Dictionary<string, object> && ((Dictionary<string, object>)o["voice"]).ContainsKey("state"), g[0] + " " + g[1]);
                g = Get("/api/do?c=talk&a=toggle"); o = Obj(g[1]);
                Ok("GET /api/do?c=talk&a=toggle with no key: 409 JSON, say VOICE · KEY NEEDED", g[0] == "409" && o != null && Sv(o, "say") == "VOICE \u00b7 KEY NEEDED" && Sv(o["voice"] as Dictionary<string, object>, "state") == "key", g[0] + " " + g[1]);
                g = Get("/api/do?c=talk&a=sing");
                Ok("GET /api/do?c=talk&a=sing: 400", g[0] == "400", g[0]);
                g = Get("/api/settings"); o = Obj(g[1]);
                Ok("W25-C the route carries hint, and /api/settings carries voiceTrack (the VOICE row's SAY line)", Obj(Get("/api/voice")[1]).ContainsKey("hint") && o != null && o.ContainsKey("voiceTrack"), g[1]);
                Ok("GET /api/settings carries the VOICE row's word (KEY NEEDED)", g[0] == "200" && Sv(o, "voice") == "KEY NEEDED", g[1]);
                Ini(oaUrl + "voice_key=sk-test-SECRET123\r\n");
                Ok("... and OPENAI once a key is set", Sv(Obj(Get("/api/settings")[1]), "voice") == "OPENAI", "");

                Console.WriteLine("Section 4. the log");
                Log.Flush(3000);
                string log = File.ReadAllText(Log.FilePath);
                Ok("the log says what was heard and done, with the capture's peak: voice: heard \"...\" -> drive practice Toyota GR86 Road America (Full Course) (n s, peak 18 %)", System.Text.RegularExpressions.Regex.IsMatch(log, "voice: heard \"practice at road america in the gr86\" -> drive practice Toyota GR86 Road America \\(Full Course\\) \\(\\d+\\.\\d s, peak 18 %\\)"), "");
                Ok("the log says why there was no answer (timed out, HTTP 401 invalid_api_key, HTTP 429 insufficient_quota, HTTP 400 API_KEY_INVALID)", log.Contains("timed out after 1 s") && log.Contains("HTTP 401 invalid_api_key") && log.Contains("HTTP 429 insufficient_quota") && log.Contains("HTTP 429 rate_limit_exceeded") && log.Contains("HTTP 400 API_KEY_INVALID") && log.Contains("HTTP 404 model_not_found"), "");
                Ok("W19-A no provider error body reaches the log (its code only)", log.IndexOf("BODYTEXT", StringComparison.Ordinal) < 0 && log.IndexOf("exceeded your current quota", StringComparison.Ordinal) < 0, "");
                Ok("the log names the quiet capture's peak and that nothing was sent", System.Text.RegularExpressions.Regex.IsMatch(log, "voice: too quiet \\(peak [01] %, under 2 %\\): nothing sent"), "");
                Ok("W19-A the log names the mic it picked and how many there were", log.Contains("voice: mic Microphone (Arctis Nova Pro Wir (of 2, want=Microphone (Arctis Nova Pro Wireless), matched)") && log.Contains("voice: mic Headset Microphone (Arctis Nova Pro Wireless) (of 1, want=Blue Yeti, fallback)") && log.Contains("voice: mic Test Mic (of 1, want="), "");
                Ok("W19-A the log says when the mic opened, why NO MIC, and a press too short", System.Text.RegularExpressions.Regex.IsMatch(log, "voice: listening \\(mic open after 0\\.[5-9] s\\)") && log.Contains("capture: no mic (no capture device)") && log.Contains("capture: no mic (nothing from the mic in 1.5 s)") && log.Contains("capture: no mic (ffmpeg did not start)") && log.Contains("capture: no mic (ffmpeg did not list devices)") && System.Text.RegularExpressions.Regex.IsMatch(log, "voice: too short \\(1 bytes, under 100 ms of audio\\): nothing sent"), "");
                Ok("the log names each refusal while a session is on", log.Contains("voice: drive refused: a session is on") && log.Contains("voice: last refused: a session is on") && log.Contains("voice: again refused: a session is on") &&
                    log.Contains("voice: share refused: a session is on") && log.Contains("voice: highlights refused: a session is on") && log.Contains("voice: watch refused: a session is on"), "");
                Ok("W15-C log: heard -> share <id>, would do c=raceshare, and the sign-in refusal", log.Contains("\"share my last race\" -> share " + RaceId) && log.Contains("voice: would do c=raceshare&a=" + RaceId + ":h") && log.Contains("voice: would do c=racewatch&a=" + RaceId) &&
                    log.Contains("voice: share refused: YouTube is not signed in") && log.Contains("voice: highlights refused: YouTube is not signed in"), "");
                Ok("W16-D log: a refused press names the answer code (voice: c=raceshare&a=<id> refused (409)), and a drive's first refusal ends it", log.Contains("voice: c=raceshare&a=" + RaceId + " refused (409)") && log.Contains("voice: c=raceshare&a=" + RaceId + ":h refused (409)") && log.Contains("voice: c=racewatch&a=" + RaceId + " refused (409)") && log.Contains("voice: c=mdpick&a=") && System.Text.RegularExpressions.Regex.IsMatch(log, "voice: c=mdpick&a=\\S+ refused \\(409\\)"), "");
                Ok("test mode: every press only logged (voice: would do c=mdstart)", log.Contains("voice: would do c=mdstart") && log.Contains("voice: would do nav=rig"), "");
                Ok("the key never appears in the log", log.IndexOf("SECRET123", StringComparison.Ordinal) < 0 && log.IndexOf("SECRET456", StringComparison.Ordinal) < 0 && log.IndexOf("sk-test", StringComparison.Ordinal) < 0, "");
                Ok("the key never appears in an answer", Voice.Json().IndexOf("SECRET", StringComparison.Ordinal) < 0 && Get("/api/voice")[1].IndexOf("SECRET", StringComparison.Ordinal) < 0, "");
            }
            catch (Exception ex) { fail++; Console.WriteLine("  FAIL the run stopped: " + ex); }
            finally { try { if (backend != null) backend.Stop(); } catch { } }
            Console.WriteLine("result: " + pass + " ok, " + fail + " FAIL");
            Environment.Exit(fail > 0 ? 1 : 0);
            return 0;
        }
    }
}
