// Entry point for tests\voicekey-test.ps1 only (W14-B): compiled together with dash\src\*.cs (csc /main:IRDash.VoiceKeyMain) into a
// throw-away exe in %TEMP%. PADDOCK_TEST=1 (set by the test): the clipboard is the seam (PADDOCK_VOICEKEY_CLIP, else voicekey_clip= in
// the throw-away ini), never the real one. Every voice.key is written in the temp dir, never dash\voice.key. It also runs irdash's
// real Server on a test port (never 8199) for /api/do?c=voicekey and /api/settings. The pretend keys are made up (TESTONLY).
//   voicekey.exe <server port> <temp dir>
using System;
using System.Collections.Generic;
using System.IO;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class VoiceKeyMain
    {
        static int pass, fail, port;
        static void Ok(string what, bool cond, string why) { if (cond) { pass++; Console.WriteLine("  ok   " + what); } else { fail++; Console.WriteLine("  FAIL " + what + (string.IsNullOrEmpty(why) ? "" : " -> " + why)); } }
        static readonly JavaScriptSerializer J = new JavaScriptSerializer();
        static Dictionary<string, object> Obj(string j) { try { return J.DeserializeObject(j) as Dictionary<string, object>; } catch { return null; } }
        static string Sv(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) && v != null ? Convert.ToString(v) : ""; }
        static bool Bv(Dictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) && v is bool && (bool)v; }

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

        static string ini, keyFile;
        static readonly List<string> answers = new List<string>();
        static void Clip(string text) { Environment.SetEnvironmentVariable("PADDOCK_VOICEKEY_CLIP", text); }
        static string Paste(out int code) { string j = VoiceKey.Do("paste", true, out code); answers.Add(j); return j; }
        static void NoFile() { if (File.Exists(keyFile)) File.Delete(keyFile); }

        static int Main(string[] a)
        {
            port = int.Parse(a[0]); string tmp = a[1];
            ini = Path.Combine(tmp, "irdash.ini"); keyFile = Path.Combine(tmp, "voice.key");
            Log.FilePath = Path.Combine(tmp, "voicekey-test.log");
            File.WriteAllText(ini, "; throw-away (tests\\voicekey-test.ps1)\r\nvoice_speak=0\r\n");
            Voice.IniPath = ini; RigPage.IniPath = ini;
            const string SK = "sk-proj-TESTONLY0123456789abcdefXYZ", AI = "AIzaSyTESTONLY0123456789abcdefghijk";
            try
            {
                Console.WriteLine("Section 1. the pure part (what looks like a key)");
                Ok("an sk- key looks like one", VoiceKey.Looks(SK) == SK, "");
                Ok("an AIza key looks like one", VoiceKey.Looks(AI) == AI, "");
                Ok("spaces and a newline round it are trimmed", VoiceKey.Looks("  " + SK + "\r\n") == SK && VoiceKey.Looks("\t" + AI + "\n") == AI, "");
                Ok("a sentence, empty, null, only spaces: not a key", VoiceKey.Looks("Please paste your key here, thanks") == null && VoiceKey.Looks("") == null && VoiceKey.Looks(null) == null && VoiceKey.Looks("   ") == null, "");
                Ok("a space or a newline inside: not a key", VoiceKey.Looks("sk-proj-TESTONLY 0123456789abcdef") == null && VoiceKey.Looks("sk-proj-TESTONLY\n0123456789abcdef") == null, "");
                Ok("20 to 200 characters: 19 no, 20 yes, 200 yes, 201 no", VoiceKey.Looks("sk-" + new string('a', 16)) == null && VoiceKey.Looks("sk-" + new string('a', 17)) != null &&
                    VoiceKey.Looks("AIza" + new string('b', 196)) != null && VoiceKey.Looks("AIza" + new string('b', 197)) == null, "");
                Ok("other prefixes: not a key (sk without the dash, aiza lower case, a Bearer line, ghp_)", VoiceKey.Looks("skproj0123456789abcdefgh") == null && VoiceKey.Looks("aizaSy0123456789abcdefgh") == null &&
                    VoiceKey.Looks("Bearer sk-proj-0123456789abcdef") == null && VoiceKey.Looks("ghp_0123456789abcdefghijkl") == null, "");
                Ok("the provider: sk- OPENAI, AIza GEMINI", VoiceKey.ProviderWord(SK) == "OPENAI" && VoiceKey.ProviderWord(AI) == "GEMINI", "");
                Ok("voice.key sits beside the ini (where voice.cs reads it): the temp dir", VoiceKey.FilePath.Equals(keyFile, StringComparison.OrdinalIgnoreCase), VoiceKey.FilePath);

                Console.WriteLine("Section 2. PASTE KEY through the clipboard seam");
                NoFile(); int code; Dictionary<string, object> o;
                Ok("no key yet: the row says KEY NEEDED, no key file", Voice.RigWords() == "KEY NEEDED" && !VoiceKey.HasFile(), Voice.RigWords());
                Clip("  " + SK + "\r\n"); o = Obj(Paste(out code));
                byte[] raw = File.Exists(keyFile) ? File.ReadAllBytes(keyFile) : new byte[0];
                Ok("an sk- key: 200, ok, provider OPENAI, say VOICE (dot) OPENAI, keyFile true", code == 200 && Bv(o, "ok") && Sv(o, "provider") == "OPENAI" && Sv(o, "say") == "VOICE " + (char)0xB7 + " OPENAI" && Bv(o, "keyFile") && Sv(o, "voice") == "OPENAI", code + " " + Sv(o, "say"));
                Ok("... voice.key holds exactly the trimmed key: UTF-8, no BOM, no newline", raw.Length == SK.Length && Encoding.UTF8.GetString(raw) == SK && raw[0] == (byte)'s', raw.Length + " bytes");
                Ok("... the voice core reads it at once (Provider openai, the row OPENAI)", Voice.Provider() == "openai" && Voice.RigWords() == "OPENAI", Voice.Provider());
                NoFile(); Clip(AI); o = Obj(Paste(out code));
                Ok("an AIza key: 200, provider GEMINI, the file is the key", code == 200 && Sv(o, "provider") == "GEMINI" && File.Exists(keyFile) && File.ReadAllText(keyFile) == AI && Voice.RigWords() == "GEMINI", code + " " + Sv(o, "provider"));
                NoFile(); Clip("Please paste your key here, thanks"); o = Obj(Paste(out code));
                Ok("a sentence: 409, say NO KEY ON CLIPBOARD, no provider, nothing written", code == 409 && !Bv(o, "ok") && Sv(o, "say") == "NO KEY ON CLIPBOARD" && Sv(o, "provider") == "" && !File.Exists(keyFile), code + " " + Sv(o, "say"));
                Clip(""); o = Obj(Paste(out code));
                Ok("empty: 409, NO KEY ON CLIPBOARD, nothing written", code == 409 && Sv(o, "say") == "NO KEY ON CLIPBOARD" && !File.Exists(keyFile), code + "");
                Clip(AI); File.WriteAllText(keyFile, SK); o = Obj(Paste(out code)); Clip("not a key at all"); Obj(Paste(out code));
                Ok("a key kept, then a sentence: the kept key stays (nothing overwritten)", File.ReadAllText(keyFile) == AI, "");
                NoFile(); Clip(null);
                File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\nvoicekey_clip=" + SK + "\r\n"); o = Obj(Paste(out code));
                Ok("the ini seam (voicekey_clip=) when the environment has none: an sk- key kept", code == 200 && File.Exists(keyFile) && File.ReadAllText(keyFile) == SK, code + "");
                NoFile(); File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\nvoicekey_clip=the key is sk-proj-0123456789abcdef\r\n"); o = Obj(Paste(out code));
                Ok("the ini seam with a sentence: 409, nothing written", code == 409 && !File.Exists(keyFile), code + "");
                File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n"); o = Obj(Paste(out code));
                Ok("no seam at all in test mode: empty (the real clipboard is never read), 409", code == 409 && !File.Exists(keyFile), code + "");
                Clip(SK); string j2 = VoiceKey.Do("sing", true, out code);
                Ok("an argument it does not know: 400 NOT DONE, nothing written", code == 400 && Sv(Obj(j2), "say") == "NOT DONE" && !File.Exists(keyFile), code + "");
                j2 = VoiceKey.Do("paste", false, out code);
                Ok("from the phone (not this PC): 400, nothing written", code == 400 && !File.Exists(keyFile), code + "");
                File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\nvoice=off\r\n"); o = Obj(Paste(out code));
                Ok("voice=off: the key is still kept, the answer names the provider and the row word OFF", code == 200 && Sv(o, "provider") == "OPENAI" && Sv(o, "voice") == "OFF" && File.Exists(keyFile), code + " " + Sv(o, "voice"));
                NoFile(); File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n");

                Console.WriteLine("Section 3. the routes on irdash's real Server (port " + port + ")");
                string www = Path.Combine(tmp, "www"); Directory.CreateDirectory(Path.Combine(www, "app")); File.WriteAllText(Path.Combine(www, "app\\index.html"), "<!doctype html><title>t</title>");
                Server srv = new Server(port, www, Path.GetTempPath());
                srv.Start();
                Thread.Sleep(1500);
                string[] g = Get("/api/settings"); o = Obj(g[1]);
                Ok("GET /api/settings: voice KEY NEEDED, voiceKeyFile false", g[0] == "200" && Sv(o, "voice") == "KEY NEEDED" && o != null && o.ContainsKey("voiceKeyFile") && !Bv(o, "voiceKeyFile"), g[1]);
                Clip("hello there"); g = Get("/api/do?c=voicekey&a=paste"); o = Obj(g[1]); answers.Add(g[1]);
                Ok("GET /api/do?c=voicekey&a=paste with a sentence: 409 JSON NO KEY ON CLIPBOARD", g[0] == "409" && Sv(o, "say") == "NO KEY ON CLIPBOARD" && !File.Exists(keyFile), g[0] + " " + g[1]);
                Clip(SK); g = Get("/api/do?c=voicekey&a=paste"); o = Obj(g[1]); answers.Add(g[1]);
                Ok("GET /api/do?c=voicekey&a=paste with an sk- key: 200 JSON {ok, say, provider OPENAI, voice, keyFile}", g[0] == "200" && Bv(o, "ok") && Sv(o, "provider") == "OPENAI" && Sv(o, "voice") == "OPENAI" && Bv(o, "keyFile") && File.ReadAllText(keyFile) == SK, g[0] + " " + g[1]);
                g = Get("/api/do?c=voicekey&a=paste"); answers.Add(g[1]);
                Ok("a repeat press at once: the same answer, the same file (idempotent)", g[0] == "200" && File.ReadAllText(keyFile) == SK, g[0]);
                g = Get("/api/settings"); o = Obj(g[1]); answers.Add(g[1]);
                Ok("... /api/settings then: voice OPENAI, voiceKeyFile true", Sv(o, "voice") == "OPENAI" && Bv(o, "voiceKeyFile"), g[1]);
                g = Get("/api/do?c=voicekey&a=sing");
                Ok("GET /api/do?c=voicekey&a=sing: 400", g[0] == "400", g[0]);
                NoFile();

                Console.WriteLine("Section 4. the key in no log line and no answer");
                Log.Flush(3000);
                string log = File.Exists(Log.FilePath) ? File.ReadAllText(Log.FilePath) : "";
                Ok("the log says what happened (a OPENAI / GEMINI key kept, no key on the clipboard)", log.Contains("voicekey: a OPENAI key kept in voice.key") && log.Contains("voicekey: a GEMINI key kept in voice.key") && log.Contains("voicekey: no key on the clipboard"), "");
                Ok("the key never appears in the log", log.IndexOf("TESTONLY", StringComparison.Ordinal) < 0 && log.IndexOf("sk-proj", StringComparison.Ordinal) < 0 && log.IndexOf("AIzaSy", StringComparison.Ordinal) < 0, "");
                bool clean = true; foreach (string s in answers) if (s.IndexOf("TESTONLY", StringComparison.Ordinal) >= 0 || s.IndexOf("sk-proj", StringComparison.Ordinal) >= 0 || s.IndexOf("AIzaSy", StringComparison.Ordinal) >= 0) clean = false;
                Ok("the key never appears in an answer (" + answers.Count + " answers)", clean && answers.Count >= 12, answers.Count + "");
            }
            catch (Exception ex) { fail++; Console.WriteLine("  FAIL the run stopped: " + ex.GetType().Name + " " + ex.Message); }
            finally { NoFile(); }
            Console.WriteLine("result: " + pass + " ok, " + fail + " FAIL");
            Environment.Exit(fail > 0 ? 1 : 0);
            return 0;
        }
    }
}
