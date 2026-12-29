// WORDS V2 (W1-11 + Wave 3C): rewrites a race's YouTube title and the first two paragraphs of its description.
// Auto-hook on upload is OFF by default: dash\irdash.ini youtube_words=templates|claude (templates when missing).
// Supports Anthropic (claude-sonnet-4-20250514, x-api-key) and OpenRouter (anthropic/claude-sonnet-4, sk-or-* keys).
// Key file: dash\yt\claude-key.txt or dash\yt\openrouter-key.txt (never in git, never logged, never in a URL).
// Also exposes 1-click Words.RewriteHook(raceId) for STUDIO's "AI Rewrite Hook" button.
// Every model answer is fact-checked: every number must appear in the facts, no banned clickbait, YouTube's lengths.
// On ANY failure (no key, no internet, refusal, bad answer) clean factual templates stand.
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace IRDash
{
    sealed class Draft
    {
        public string Title = "", About = "", Source = "templates";
        public Draft(string title, string about) { Title = title ?? ""; About = about ?? ""; }
    }

    static class Words
    {
        public const string Model = "claude-sonnet-4-20250514";
        public const string OpenRouterModel = "anthropic/claude-sonnet-4";
        public const int MaxTokens = 400;
        public static string ApiUrl = "https://api.anthropic.com/v1/messages";
        public static string OpenRouterUrl = "https://openrouter.ai/api/v1/chat/completions";
        public static Func<string, string> Ask;            // tests: the request body -> the answer body (a stub); null = real API
        public static string KeyFileOverride, PromptFileOverride;
        static string KeyFile { get { return KeyFileOverride ?? Path.Combine(YouTube.Dir, "claude-key.txt"); } }
        static string OpenRouterKeyFile { get { return Path.Combine(YouTube.Dir, "openrouter-key.txt"); } }
        static string PromptFile { get { return PromptFileOverride ?? Path.Combine(Path.GetDirectoryName(Path.GetDirectoryName(Path.GetFullPath(YouTube.IniFile))) ?? "", "docs", "youtube-words.md"); } }
        static readonly Dictionary<string, Draft> done = new Dictionary<string, Draft>();   // one auto-call per race
        static readonly Dictionary<string, int> cycleIdx = new Dictionary<string, int>();   // template hook rotation per race
        static readonly string[] Banned = { "insane", "unbelievable", "you won't believe", "shocking", "epic", "crazy", "destroyed", "!!", "comeback", "#1", "best ever",
            "\u2014", "elevate", "unlock", "journey", "delve", "stunning", "incredible", "masterclass", "ultimate", "thrilling", "nail-biting", "edge of your seat", "buckle up", "let's", "let\u2019s", "showcase", "unleash" };

        const string FallbackPrompt =
            "You write the YouTube title and description for one iRacing race that the driver recorded himself. Plain sim-racer voice, never hype.\n" +
            "Rules:\n" +
            "- Use only the facts given. Never add a place, time, lap number, rating or event not in FACTS or the drafts.\n" +
            "- No clickbait, no caps shouting, no em dash, no emoji.\n" +
            "- Title leads with the result and names the track; under 70 characters.\n" +
            "- Description is two short paragraphs: what happened, then car/track/lap time. No hashtags or links.\n" +
            "Answer with JSON only: {\"title\": \"...\", \"description\": \"paragraph one\\n\\nparagraph two\"}";

        public static string Mode()
        {
            try
            {
                if (File.Exists(YouTube.IniFile))
                    foreach (string raw in File.ReadAllLines(YouTube.IniFile))
                    {
                        string t = raw.Trim(); int e = t.IndexOf('=');
                        if (e > 0 && t.Substring(0, e).Trim().Equals("youtube_words", StringComparison.OrdinalIgnoreCase))
                        {
                            string v = t.Substring(e + 1).Trim().ToLowerInvariant();
                            return (v == "claude" || v == "openrouter" || v == "ai") ? "claude" : "templates";
                        }
                    }
            }
            catch { }
            return "templates";
        }

        static string ResolveKey(out bool isOpenRouter)
        {
            isOpenRouter = false;
            try
            {
                if (File.Exists(KeyFile))
                {
                    string k = File.ReadAllText(KeyFile).Trim();
                    if (k.Length > 0)
                    {
                        isOpenRouter = k.StartsWith("sk-or-", StringComparison.OrdinalIgnoreCase);
                        return k;
                    }
                }
            }
            catch { }
            try
            {
                if (KeyFileOverride == null && File.Exists(OpenRouterKeyFile))
                {
                    string k = File.ReadAllText(OpenRouterKeyFile).Trim();
                    if (k.Length > 0) { isOpenRouter = true; return k; }
                }
            }
            catch { }
            if (KeyFileOverride == null)
            {
                string envOr = Environment.GetEnvironmentVariable("OPENROUTER_API_KEY") ?? "";
                if (envOr.Trim().Length > 0) { isOpenRouter = true; return envOr.Trim(); }
                string envAnt = Environment.GetEnvironmentVariable("ANTHROPIC_API_KEY") ?? "";
                if (envAnt.Trim().Length > 0) { isOpenRouter = envAnt.Trim().StartsWith("sk-or-", StringComparison.OrdinalIgnoreCase); return envAnt.Trim(); }
            }
            return "";
        }

        public static Draft Improve(Facts f, Draft draft)
        {
            if (Mode() != "claude") return draft;
            bool useOr;
            string apiKey = ResolveKey(out useOr);
            if (apiKey.Length == 0) { RigState.LogOnce("words no key", "youtube words: youtube_words=claude but no API credential file was found - the templates stay"); return draft; }
            string prompt = Prompt();
            if (prompt.Length == 0) { RigState.LogOnce("words no prompt", "youtube words: no prompt in docs\\youtube-words.md - the templates stay"); return draft; }
            string memo = draft.Title + "\n" + draft.About;
            lock (done) { Draft had; if (done.TryGetValue(memo, out had)) return had; }
            string why;
            Draft res = AskModel(prompt, f, draft, apiKey, useOr, out why);
            lock (done) done[memo] = res;
            return res;
        }

        // 1-click AI Rewrite Hook for STUDIO: calls Anthropic/OpenRouter when a credential exists, else cycles factual broadcast hooks
        public static string RewriteHook(string raceId)
        {
            if (string.IsNullOrEmpty(raceId))
                return "{\"ok\":false,\"error\":\"Missing race id\"}";
            RaceInfo r = SessionIndex.Get(raceId);
            if (r == null)
                return "{\"ok\":false,\"error\":\"Race not found\"}";

            string side = "{}";
            try { if (File.Exists(r.Sidecar)) side = File.ReadAllText(r.Sidecar, Encoding.UTF8); } catch { }
            CutPlan p = Cuts.Plan(side, r.Sec);
            Facts f = new Facts();
            f.Car = r.Car ?? ""; f.Track = r.Track ?? ""; f.Config = r.Config ?? "";
            f.Finish = r.Finish; f.Start = r.Start; f.Field = r.Field; f.Laps = r.Laps; f.BestLapN = r.BestLap;
            if (r.StartMs > 0) f.Date = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddMilliseconds(r.StartMs).ToLocalTime();
            try { Pack.Story(r, Recorder.LibFind(r.Id), p, f, new List<Moment>()); } catch { }

            string storyTitle = Cuts.StoryTitle(f);
            string baseTitle = storyTitle.Length > 0 ? storyTitle : Cuts.Title(YouTube.Template, f);
            string baseAbout = Cuts.About(f);
            Draft draft = new Draft(baseTitle, baseAbout);

            bool useOr;
            string apiKey = ResolveKey(out useOr);
            if (apiKey.Length > 0 || Ask != null)
            {
                string prompt = Prompt();
                if (prompt.Length == 0) prompt = FallbackPrompt;
                string why;
                Draft got = AskModel(prompt, f, draft, apiKey, useOr, out why);
                if (got != null && got.Source != "templates")
                {
                    return "{\"ok\":true,\"raceId\":" + Json_.S(raceId)
                         + ",\"title\":" + Json_.S(got.Title)
                         + ",\"description\":" + Json_.S(got.About)
                         + ",\"source\":" + Json_.S(got.Source)
                         + ",\"note\":\"Rewritten with Claude Sonnet 4\"}";
                }
                // Fall through to local factual hook variation with note explaining why
                string altTitle = CycleTemplateHook(raceId, f, baseTitle);
                return "{\"ok\":true,\"raceId\":" + Json_.S(raceId)
                     + ",\"title\":" + Json_.S(altTitle)
                     + ",\"description\":" + Json_.S(baseAbout)
                     + ",\"source\":\"templates\""
                     + ",\"note\":" + Json_.S("Factual hook (" + (string.IsNullOrEmpty(why) ? "template" : why) + ")") + "}";
            }

            string localTitle = CycleTemplateHook(raceId, f, baseTitle);
            return "{\"ok\":true,\"raceId\":" + Json_.S(raceId)
                 + ",\"title\":" + Json_.S(localTitle)
                 + ",\"description\":" + Json_.S(baseAbout)
                 + ",\"source\":\"templates\",\"note\":\"Factual hook variant (add dash\\\\yt\\\\claude-key.txt for AI)\"}";
        }

        static string CycleTemplateHook(string raceId, Facts f, string baseTitle)
        {
            List<string> opts = new List<string>();
            if (!string.IsNullOrEmpty(baseTitle)) opts.Add(baseTitle);
            for (int n = 1; n <= 5; n++)
            {
                string t = Cuts.Title(n, f);
                if (!string.IsNullOrEmpty(t) && t.Length <= 70 && !opts.Contains(t)) opts.Add(t);
            }
            if (f.Start > 0 && f.Finish > 0 && f.Start > f.Finish && !string.IsNullOrEmpty(f.Track))
            {
                string gain = "P" + f.Start.ToString(CultureInfo.InvariantCulture) + " to P" + f.Finish.ToString(CultureInfo.InvariantCulture)
                            + " (+" + (f.Start - f.Finish).ToString(CultureInfo.InvariantCulture) + ") at " + f.Track
                            + (f.BestLap.Length > 0 ? " · " + f.BestLap : "");
                if (gain.Length <= 70 && !opts.Contains(gain)) opts.Add(gain);
            }
            if (f.PassLap > 0 && f.PassFor > 0 && !string.IsNullOrEmpty(f.Track))
            {
                string pass = "Lap " + f.PassLap.ToString(CultureInfo.InvariantCulture) + " pass for P" + f.PassFor.ToString(CultureInfo.InvariantCulture)
                            + " at " + f.Track + (f.Car.Length > 0 ? " · " + f.Car : "");
                if (pass.Length <= 70 && !opts.Contains(pass)) opts.Add(pass);
            }
            if (opts.Count == 0) return baseTitle;
            int idx;
            lock (cycleIdx)
            {
                cycleIdx.TryGetValue(raceId, out idx);
                idx = (idx + 1) % opts.Count;
                cycleIdx[raceId] = idx;
            }
            return opts[idx];
        }

        static Draft AskModel(string prompt, Facts f, Draft draft, string apiKey, bool useOpenRouter, out string why)
        {
            why = "";
            Draft res = draft;
            try
            {
                string body = useOpenRouter ? OpenRouterRequest(prompt, f, draft) : Request(prompt, f, draft);
                Func<string, string> ask = Ask;
                string answer = ask != null ? ask(body) : (useOpenRouter ? PostOpenRouter(body, apiKey) : Post(body, apiKey));
                Draft got = Read(answer, draft, out why);
                if (got != null)
                {
                    if (useOpenRouter) got.Source = "openrouter";
                    res = got;
                    Log.W("youtube words: the model rewrote the title and description");
                }
                else Log.W("youtube words: the model's answer was not used (" + why + ") - the templates stay");
            }
            catch (WebException ex) { why = ex.Status.ToString(); Log.W("youtube words: the API did not answer (" + ex.Status + ") - the templates stay"); }
            catch (Exception ex) { why = ex.GetType().Name; Log.W("youtube words: " + ex.GetType().Name + " - the templates stay"); }
            return res;
        }

        // the fenced block of docs\youtube-words.md is the prompt, word for word
        static string Prompt()
        {
            try
            {
                if (!File.Exists(PromptFile)) return "";
                Match m = Regex.Match(File.ReadAllText(PromptFile, Encoding.UTF8), "```text\\r?\\n(.*?)\\r?\\n```", RegexOptions.Singleline);
                return m.Success ? m.Groups[1].Value.Trim() : "";
            }
            catch { return ""; }
        }

        static string BuildUserPrompt(Facts f, Draft d)
        {
            CultureInfo inv = CultureInfo.InvariantCulture;
            StringBuilder facts = new StringBuilder();
            facts.Append("car: ").Append(f.Car).Append("\ntrack: ").Append(f.Track).Append(f.Config.Length > 0 ? " (" + f.Config + ")" : "");
            if (f.Series.Length > 0) facts.Append("\nseries: ").Append(f.Series);
            if (f.Start > 0) facts.Append("\nstarted: P").Append(f.Start.ToString(inv));
            if (f.Finish > 0) facts.Append("\nfinished: P").Append(f.Finish.ToString(inv));
            if (f.Field > 0) facts.Append("\ncars in class: ").Append(f.Field.ToString(inv));
            if (f.Laps > 0) facts.Append("\nlaps: ").Append(f.Laps.ToString(inv));
            if (f.BestLap.Length > 0) facts.Append("\nbest lap: ").Append(f.BestLap);
            if (f.FastestLap) facts.Append("\nfastest lap of the race: yes");
            if (f.Incidents >= 0) facts.Append("\nincident points: ").Append(f.Incidents.ToString(inv));
            if (f.IrChange != int.MinValue) facts.Append("\niRating change: ").Append(f.IrChange.ToString(inv));
            if (f.PassLap > 0) facts.Append("\ndecisive pass: for P").Append(f.PassFor.ToString(inv)).Append(" on lap ").Append(f.PassLap.ToString(inv));
            return "FACTS\n" + facts + "\n\nDRAFT TITLE\n" + d.Title + "\n\nDRAFT DESCRIPTION\n" + d.About;
        }

        // Standard Anthropic Messages API payload (valid claude-sonnet-4-20250514, no invalid thinking block)
        internal static string Request(string prompt, Facts f, Draft d)
        {
            CultureInfo inv = CultureInfo.InvariantCulture;
            string user = BuildUserPrompt(f, d);
            return "{\"model\":" + Json_.S(Model) + ",\"max_tokens\":" + MaxTokens.ToString(inv) +
                   ",\"system\":" + Json_.S(prompt) + ",\"messages\":[{\"role\":\"user\",\"content\":" + Json_.S(user) + "}]}";
        }

        // Standard OpenRouter Chat Completions payload (anthropic/claude-sonnet-4)
        internal static string OpenRouterRequest(string prompt, Facts f, Draft d)
        {
            CultureInfo inv = CultureInfo.InvariantCulture;
            string user = BuildUserPrompt(f, d);
            return "{\"model\":" + Json_.S(OpenRouterModel) + ",\"max_tokens\":" + MaxTokens.ToString(inv) +
                   ",\"messages\":[{\"role\":\"system\",\"content\":" + Json_.S(prompt) + "},{\"role\":\"user\",\"content\":" + Json_.S(user) + "}]}";
        }

        static string Post(string body, string key)
        {
            try { ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; } catch { }
            HttpWebRequest q = (HttpWebRequest)WebRequest.Create(ApiUrl);
            q.Method = "POST"; q.ContentType = "application/json"; q.Timeout = 30000; q.ReadWriteTimeout = 30000;
            q.Headers["x-api-key"] = key; q.Headers["anthropic-version"] = "2023-06-01";
            byte[] b = Encoding.UTF8.GetBytes(body);
            using (Stream s = q.GetRequestStream()) s.Write(b, 0, b.Length);
            using (HttpWebResponse r = (HttpWebResponse)q.GetResponse())
            using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8)) return rd.ReadToEnd();
        }

        static string PostOpenRouter(string body, string apiKey)
        {
            try { ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; } catch { }
            HttpWebRequest q = (HttpWebRequest)WebRequest.Create(OpenRouterUrl);
            q.Method = "POST"; q.ContentType = "application/json"; q.Timeout = 30000; q.ReadWriteTimeout = 30000;
            q.Headers["Authorization"] = "Bearer " + apiKey;
            q.Headers["HTTP-Referer"] = "http://localhost:8199";
            q.Headers["X-Title"] = "Paddock Studio";
            byte[] b = Encoding.UTF8.GetBytes(body);
            using (Stream s = q.GetRequestStream()) s.Write(b, 0, b.Length);
            using (HttpWebResponse r = (HttpWebResponse)q.GetResponse())
            using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8)) return rd.ReadToEnd();
        }

        // the answer -> a draft, or null with why. Handles both Anthropic and OpenRouter JSON envelopes; enforces facts & anti-clickbait rules.
        internal static Draft Read(string answer, Draft draft, out string why)
        {
            why = "";
            JavaScriptSerializer js = new JavaScriptSerializer();
            Dictionary<string, object> r = js.DeserializeObject(answer ?? "") as Dictionary<string, object>;
            if (r == null) { why = "not JSON"; return null; }

            string text = "";
            if (r.ContainsKey("choices"))
            {
                // OpenRouter / OpenAI envelope
                object[] choices = r["choices"] as object[];
                if (choices != null && choices.Length > 0)
                {
                    Dictionary<string, object> ch = choices[0] as Dictionary<string, object>;
                    Dictionary<string, object> msg = ch != null && ch.ContainsKey("message") ? ch["message"] as Dictionary<string, object> : null;
                    if (msg != null && msg.ContainsKey("content")) text = Convert.ToString(msg["content"]);
                }
            }
            else
            {
                // Anthropic Messages envelope
                object stop; r.TryGetValue("stop_reason", out stop);
                if (Convert.ToString(stop) != "end_turn") { why = "stopped: " + Convert.ToString(stop); return null; }
                object[] content = r.ContainsKey("content") ? r["content"] as object[] : null;
                if (content != null)
                    foreach (object o in content)
                    {
                        Dictionary<string, object> c = o as Dictionary<string, object>;
                        if (c != null && Convert.ToString(c["type"]) == "text") text += Convert.ToString(c["text"]);
                    }
            }

            Match m = Regex.Match(text ?? "", "\\{.*\\}", RegexOptions.Singleline);
            Dictionary<string, object> w = m.Success ? js.DeserializeObject(m.Value) as Dictionary<string, object> : null;
            if (w == null || !w.ContainsKey("title") || !w.ContainsKey("description")) { why = "no title and description"; return null; }
            string t = Convert.ToString(w["title"]).Replace("\r", " ").Replace("\n", " ").Trim(), a = Convert.ToString(w["description"]).Replace("\r", "").Trim();
            if (t.Length < 10 || t.Length > 100) { why = "the title is " + t.Length + " characters"; return null; }
            if (a.Length < 20 || a.Length > 3000) { why = "the description is " + a.Length + " characters"; return null; }
            if (t.IndexOfAny(new char[] { '<', '>' }) >= 0 || a.IndexOfAny(new char[] { '<', '>' }) >= 0) { why = "angle brackets"; return null; }
            string all = (t + " " + a).ToLowerInvariant();
            foreach (string b in Banned) if (all.Contains(b) && !(draft.Title + " " + draft.About).ToLowerInvariant().Contains(b)) { why = "clickbait (" + b + ")"; return null; }
            if (Regex.IsMatch(all, "[\uD83C-\uD83E][\uDC00-\uDFFF]|[\u2600-\u27BF]")) { why = "emoji"; return null; }
            // no lie: every number it writes is one the facts already carry
            HashSet<string> known = new HashSet<string>();
            foreach (Match n in Regex.Matches(draft.Title + " " + draft.About, "\\d+(?:[.:]\\d+)*")) known.Add(n.Value);
            foreach (Match n in Regex.Matches(t + " " + a, "\\d+(?:[.:]\\d+)*")) if (!known.Contains(n.Value)) { why = "a number that is not in the facts (" + n.Value + ")"; return null; }
            Draft d = new Draft(t, a); d.Source = "claude";
            return d;
        }
    }
}
