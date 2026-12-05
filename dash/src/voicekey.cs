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
// C# 5 only (Windows' csc).
using System;
using System.IO;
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
        // OPENAI or GEMINI (for a key that passed Looks)
        public static string ProviderWord(string key) { return key != null && key.StartsWith("AIza", StringComparison.Ordinal) ? "GEMINI" : "OPENAI"; }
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
            try { File.WriteAllText(FilePath, key, new UTF8Encoding(false)); }
            catch (Exception ex) { Log.W("voicekey: voice.key not written: " + ex.GetType().Name); code = 500; return Answer(false, "NOT DONE", "", Words(), HasFile()); }
            Log.W("voicekey: a " + p + " key kept in voice.key");
            code = 200; return Answer(true, "VOICE " + (char)0xB7 + " " + p, p, Words(), true);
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
