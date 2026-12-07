// PASTE KEY (W14-B, docs/rework/1000x/PLAN.md section 20, findings-pass-12 item 9): Peter copies his OpenAI or Gemini key anywhere,
// presses PASTE KEY on RIG's VOICE row, and irdash keeps it in dash\voice.key, the file the voice core (voice.cs Key()) reads when
// voice_key in irdash.ini is empty. Nothing to type, no file to edit.
//   /api/do?c=voicekey&a=paste  reads the PC clipboard once, as text; keeps it only when it looks like a key
//     200 {"ok":true,"say":"VOICE · OPENAI","provider":"OPENAI|GEMINI","voice":"<the RIG row's word>","keyFile":true}
//     409 {"ok":false,"say":"NO KEY ON CLIPBOARD","provider":"","voice":"...","keyFile":bool}   nothing written
//     400 the same shape, say NOT DONE: an argument it does not know (or a press from the phone: the clipboard is this PC's)
// A key: starts with sk- (OpenAI) or AIza (Gemini), no whitespace inside, 20 to 200 characters once trimmed.
// The key is never logged, never answered. The file is UTF-8 with no BOM and no newline, beside irdash.ini (where voice.cs looks).
// Test seam, only with PADDOCK_TEST=1: the clipboard is PADDOCK_VOICEKEY_CLIP (environment) else voicekey_clip= in the ini, else
// empty; a test never reads the real clipboard.
// The voice core reads the ini and the file on every call (no cache), so the row's word changes at once: nothing to refresh.
// W19-A (PLAN section 25): before it is kept the key is checked with one GET to the provider's models list (free): 200 keeps it;
//   KEY WRONG · PASTE AGAIN (403: 401 / 403 / 400 API_KEY_INVALID), BUSY / NO CREDIT · TOP UP / NO ANSWER · TRY AGAIN (502; no network = NO ANSWER) keep nothing.
//   Test seam: voicekey_url= in the ini (the test's pretend models route); test mode without it never asks the network (NO ANSWER).
// C# 5 only (Windows' csc).
using System;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace IRDash
{
    static class VoiceKey
    {
        public const string NoKey = "NO KEY ON CLIPBOARD";

        // ---- the pure part ----
        // the trimmed key when the text looks like one, else null
        public static string Looks(string text)
        {
            if (text == null) return null;
            string t = text.Trim();
            if (t.Length < 20 || t.Length > 200) return null;
            if (!t.StartsWith("sk-", StringComparison.Ordinal) && !t.StartsWith("AIza", StringComparison.Ordinal)) return null;
            for (int i = 0; i < t.Length; i++) if (char.IsWhiteSpace(t[i]) || char.IsControl(t[i])) return null;
            return t;
        }
        // OPENAI, OPENROUTER or GEMINI (for a key that passed Looks)
        public static string ProviderWord(string key) { return key != null && key.StartsWith("AIza", StringComparison.Ordinal) ? "GEMINI" : key != null && key.StartsWith("sk-or-", StringComparison.Ordinal) ? "OPENROUTER" : "OPENAI"; }
        public static string Answer(bool ok, string say, string provider, string voice, bool keyFile)
        {
            return "{\"ok\":" + (ok ? "true" : "false") + ",\"say\":" + Json_.S(say) + ",\"provider\":" + Json_.S(provider ?? "") +
                ",\"voice\":" + Json_.S(voice ?? "") + ",\"keyFile\":" + (keyFile ? "true" : "false") + "}";
        }

        // ---- irdash's side ----
        static bool TestMode { get { return Environment.GetEnvironmentVariable("PADDOCK_TEST") == "1"; } }
        static string Ini { get { return Voice.IniPath ?? RigPage.IniPath ?? YouTube.IniFile; } }
        // beside irdash.ini: the same place voice.cs Key() reads
        public static string FilePath { get { return Path.Combine(Path.GetDirectoryName(Ini) ?? "", "voice.key"); } }
        public static bool HasFile() { try { return File.Exists(FilePath) && new FileInfo(FilePath).Length > 0; } catch { return false; } }
        static string Words() { try { return Voice.RigWords(); } catch { return ""; } }

        public static string Do(string a, bool fromPc, out int code)
        {
            if (a != "paste" || !fromPc) { code = 400; return Answer(false, "NOT DONE", "", Words(), HasFile()); }
            string key = Looks(Clip());
            if (key == null)
            {
                Log.W("voicekey: no key on the clipboard, nothing kept");
                code = 409; return Answer(false, NoKey, "", Words(), HasFile());
            }
            string p = ProviderWord(key);
            // W19-A: one free GET to the provider's models list; the key is kept only when it works, so KEY WRONG shows now, not at
            // the first TALK (only the status and the error code are ever logged)
            string errCode;
            int st = Check(key, out errCode);
            // W22-A: a restricted project key is refused 403 insufficient_permissions on the models list yet may work for audio chat:
            // any 403 whose code is not an invalid-key code keeps the key; the first TALK says the real word. 401 and the invalid codes refuse.
            string ec = errCode.ToLowerInvariant();
            bool restricted = st == 403 && ec != "invalid_api_key" && ec != "api_key_invalid";
            if (restricted) Log.W("voicekey: kept; the models check was refused (" + (errCode.Length > 0 ? errCode : "no code") + "), the first TALK will say");
            if (st != 200 && !restricted)
            {
                string words = st == 0 ? VoiceCore.NoAnswer : VoiceCore.FailWords(st, errCode);
                Log.W("voicekey: a " + p + " key not kept (" + (st == 0 ? "no answer" : "HTTP " + st + (errCode.Length > 0 ? " " + errCode : "")) + ")");
                code = words == VoiceCore.KeyWrong ? 403 : 502;
                return Answer(false, words, "", Words(), HasFile());
            }
            try { File.WriteAllText(FilePath, key, new UTF8Encoding(false)); }
            catch (Exception ex) { Log.W("voicekey: voice.key not written: " + ex.GetType().Name); code = 500; return Answer(false, "NOT DONE", "", Words(), HasFile()); }
            Log.W("voicekey: a " + p + " key kept in voice.key");
            code = 200; return Answer(true, "VOICE " + (char)0xB7 + " " + p, p, Words(), true);
        }

        // the key's check: GET the provider's models list (free) with the key in the header; the HTTP status (0 = no answer) and the
        // error body's code. Test mode asks only voicekey_url= (the test's pretend models route), never the real cloud.
        public const string OpenAiModels = "https://api.openai.com/v1/models";
        public const string OpenRouterModels = "https://openrouter.ai/api/v1/models";
        public const string GeminiModels = "https://generativelanguage.googleapis.com/v1beta/models";
        public static int CheckTimeoutMs = 8000;
        static int Check(string key, out string errCode)
        {
            errCode = "";
            bool gem = key.StartsWith("AIza", StringComparison.Ordinal);
            bool orKey = key.StartsWith("sk-or-", StringComparison.Ordinal);
            string url = gem ? GeminiModels : orKey ? OpenRouterModels : OpenAiModels;
            if (TestMode)
            {
                string b = Setting("voicekey_url").Trim();
                if (b.Length == 0) return 0;
                url = b.TrimEnd('/') + (gem ? "/v1beta/models" : "/v1/models");
            }
            try
            {
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "GET"; req.Timeout = CheckTimeoutMs; req.ReadWriteTimeout = CheckTimeoutMs; req.Proxy = null;
                if (gem) req.Headers["x-goog-api-key"] = key; else req.Headers["Authorization"] = "Bearer " + key;
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse()) return (int)r.StatusCode;     // the list itself is not read
            }
            catch (WebException ex)
            {
                HttpWebResponse r = ex.Response as HttpWebResponse;
                if (r == null) return 0;
                errCode = VoiceCore.ErrorCode(Voice.ErrorBody(r));
                return (int)r.StatusCode;
            }
            catch { return 0; }
        }

        // the clipboard as text, once; the seam in test mode (never the real clipboard there)
        static string Clip()
        {
            if (TestMode)
            {
                string e = Environment.GetEnvironmentVariable("PADDOCK_VOICEKEY_CLIP");
                if (e != null) return e;
                return Setting("voicekey_clip");
            }
            // the clipboard needs an STA thread: a short one of its own (irdash's server threads are MTA, and its UI context is Main's local)
            string got = null;
            Thread t = new Thread(delegate ()
            {
                try { if (Clipboard.ContainsText()) got = Clipboard.GetText(TextDataFormat.UnicodeText); }
                catch (Exception ex) { Log.W("voicekey: clipboard not read: " + ex.GetType().Name); }
            });
            t.IsBackground = true; t.SetApartmentState(ApartmentState.STA); t.Start();
            if (!t.Join(3000)) return "";
            return got ?? "";
        }
        static string Setting(string key)
        {
            try
            {
                string f = Ini;
                if (string.IsNullOrEmpty(f) || !File.Exists(f)) return "";
                foreach (string raw in File.ReadAllLines(f))
                {
                    string t = raw.Trim();
                    if (t.StartsWith(";") || t.StartsWith("#")) continue;
                    int e = t.IndexOf('=');
                    // the value as written (Looks trims it): a sentence with spaces reaches Looks whole
                    if (e > 0 && t.Substring(0, e).Trim().Equals(key, StringComparison.OrdinalIgnoreCase)) return raw.Substring(raw.IndexOf('=') + 1);
                }
            }
            catch { }
            return "";
        }
    }
}
