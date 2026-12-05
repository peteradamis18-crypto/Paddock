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

        // ---- W19-A: the pretend models route (the paste's key check): a key with BADKEY is refused the way each provider refuses it
        // (OpenAI 401 invalid_api_key, Gemini 400 API_KEY_INVALID), BUSY gets a 429 rate limit, any other key 200; every request kept
        sealed class Req { public string Line = ""; public Dictionary<string, string> H = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); }
        static readonly List<Req> got = new List<Req>();
        static TcpListener backend;
        static void Backend(int bp)
        {
            backend = new TcpListener(System.Net.IPAddress.Loopback, bp); backend.Start();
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
                    lock (got) got.Add(r);
                    string key = r.H.ContainsKey("x-goog-api-key") ? r.H["x-goog-api-key"] : r.H.ContainsKey("Authorization") ? r.H["Authorization"] : "";
                    bool gem = r.H.ContainsKey("x-goog-api-key");
                    int code = 200; string body = gem ? "{\"models\":[{\"name\":\"models/gemini-2.5-flash\"}]}" : "{\"object\":\"list\",\"data\":[{\"id\":\"gpt-4o-mini-audio-preview\"}]}";
                    if (key.Contains("BADKEY") && gem) { code = 400; body = "{\"error\":{\"code\":400,\"message\":\"API key not valid. BODYTEXT\",\"status\":\"INVALID_ARGUMENT\",\"details\":[{\"reason\":\"API_KEY_INVALID\"}]}}"; }
                    else if (key.Contains("BADKEY")) { code = 401; body = "{\"error\":{\"message\":\"Incorrect API key provided. BODYTEXT\",\"type\":\"invalid_request_error\",\"code\":\"invalid_api_key\"}}"; }
                    else if (key.Contains("RESTRICTED")) { code = 403; body = "{\"error\":{\"message\":\"You have insufficient permissions for this operation. BODYTEXT\",\"type\":\"invalid_request_error\",\"code\":\"insufficient_permissions\"}}"; }
                    else if (key.Contains("FORBIDDEN")) { code = 403; body = "{\"error\":{\"message\":\"Incorrect API key provided. BODYTEXT\",\"type\":\"invalid_request_error\",\"code\":\"invalid_api_key\"}}"; }
                    else if (key.Contains("BUSY")) { code = 429; body = "{\"error\":{\"message\":\"Rate limit reached. BODYTEXT\",\"code\":\"rate_limit_exceeded\"}}"; }
                    byte[] o = Encoding.UTF8.GetBytes(body);
                    byte[] h = Encoding.ASCII.GetBytes("HTTP/1.1 " + code + " X\r\nContent-Type: application/json\r\nContent-Length: " + o.Length + "\r\nConnection: close\r\n\r\n");
                    s.Write(h, 0, h.Length); s.Write(o, 0, o.Length);
                }
            }
            catch { }
        }
        static Req Last() { lock (got) return got.Count > 0 ? got[got.Count - 1] : new Req(); }
        static int Requests() { lock (got) return got.Count; }
        static string U = "";

        static string ini, keyFile;
        static readonly List<string> answers = new List<string>();
        static void Clip(string text) { Environment.SetEnvironmentVariable("PADDOCK_VOICEKEY_CLIP", text); }
        static string Paste(out int code) { string j = VoiceKey.Do("paste", true, out code); answers.Add(j); return j; }
        static void NoFile() { if (File.Exists(keyFile)) File.Delete(keyFile); }

        static int Main(string[] a)
        {
            port = int.Parse(a[0]); string tmp = a[1]; int bp = int.Parse(a[2]);
            Backend(bp); U = "voicekey_url=http://127.0.0.1:" + bp + "\r\n";
            ini = Path.Combine(tmp, "irdash.ini"); keyFile = Path.Combine(tmp, "voice.key");
            Log.FilePath = Path.Combine(tmp, "voicekey-test.log");
            File.WriteAllText(ini, "; throw-away (tests\\voicekey-test.ps1)\r\nvoice_speak=0\r\n" + U);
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
                File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n" + U + "voicekey_clip=" + SK + "\r\n"); o = Obj(Paste(out code));
                Ok("the ini seam (voicekey_clip=) when the environment has none: an sk- key kept", code == 200 && File.Exists(keyFile) && File.ReadAllText(keyFile) == SK, code + "");
                NoFile(); File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n" + U + "voicekey_clip=the key is sk-proj-0123456789abcdef\r\n"); o = Obj(Paste(out code));
                Ok("the ini seam with a sentence: 409, nothing written", code == 409 && !File.Exists(keyFile), code + "");
                File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n" + U); o = Obj(Paste(out code));
                Ok("no seam at all in test mode: empty (the real clipboard is never read), 409", code == 409 && !File.Exists(keyFile), code + "");
                Clip(SK); string j2 = VoiceKey.Do("sing", true, out code);
                Ok("an argument it does not know: 400 NOT DONE, nothing written", code == 400 && Sv(Obj(j2), "say") == "NOT DONE" && !File.Exists(keyFile), code + "");
                j2 = VoiceKey.Do("paste", false, out code);
                Ok("from the phone (not this PC): 400, nothing written", code == 400 && !File.Exists(keyFile), code + "");
                File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n" + U + "voice=off\r\n"); o = Obj(Paste(out code));
                Ok("voice=off: the key is still kept, the answer names the provider and the row word OFF", code == 200 && Sv(o, "provider") == "OPENAI" && Sv(o, "voice") == "OFF" && File.Exists(keyFile), code + " " + Sv(o, "voice"));
                NoFile(); File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n" + U);

                Console.WriteLine("Section 2b. W19-A: the key is checked before it is kept (one GET to the provider's models list)");
                const string SKBAD = "sk-proj-TESTONLYBADKEY0123456789xyz", AIBAD = "AIzaSyTESTONLYBADKEY0123456789abcd", SKBUSY = "sk-proj-TESTONLYBUSY0123456789abcd";
                NoFile(); int n0 = Requests(); Clip(SK); o = Obj(Paste(out code)); Req q = Last();
                Ok("W19-A an sk- key: one GET /v1/models with the key as Bearer (nothing in the path), 200 keeps it", code == 200 && Requests() == n0 + 1 && q.Line.StartsWith("GET /v1/models ") && q.H.ContainsKey("Authorization") && q.H["Authorization"] == "Bearer " + SK && !q.H.ContainsKey("x-goog-api-key") && q.Line.IndexOf("TESTONLY", StringComparison.Ordinal) < 0 && File.Exists(keyFile), code + " " + q.Line);
                NoFile(); Clip(AI); o = Obj(Paste(out code)); q = Last();
                Ok("W19-A an AIza key: one GET /v1beta/models with the key in x-goog-api-key (not in the query), 200 keeps it", code == 200 && q.Line.StartsWith("GET /v1beta/models ") && q.H.ContainsKey("x-goog-api-key") && q.H["x-goog-api-key"] == AI && !q.H.ContainsKey("Authorization") && q.Line.IndexOf("key=", StringComparison.Ordinal) < 0 && File.Exists(keyFile), code + " " + q.Line);
                NoFile(); Clip(SKBAD); o = Obj(Paste(out code));
                Ok("W19-A OpenAI refuses the key (401 invalid_api_key): 403, say KEY WRONG · PASTE AGAIN, nothing kept, the row still KEY NEEDED", code == 403 && !Bv(o, "ok") && Sv(o, "say") == "KEY WRONG · PASTE AGAIN" && Sv(o, "provider") == "" && !File.Exists(keyFile) && Voice.RigWords() == "KEY NEEDED", code + " " + Sv(o, "say"));
                Clip(AIBAD); o = Obj(Paste(out code));
                Ok("W19-A Gemini refuses the key (400 API_KEY_INVALID): 403, KEY WRONG · PASTE AGAIN, nothing kept", code == 403 && Sv(o, "say") == "KEY WRONG · PASTE AGAIN" && !File.Exists(keyFile), code + " " + Sv(o, "say"));
                File.WriteAllText(keyFile, AI); Clip(SKBAD); o = Obj(Paste(out code));
                Ok("W19-A a refused key never replaces the key already kept", code == 403 && File.ReadAllText(keyFile) == AI, File.ReadAllText(keyFile).Length + "");
                NoFile(); Clip(SKBUSY); o = Obj(Paste(out code));
                Ok("W19-A the provider is busy (429 rate limit): 502, VOICE · BUSY · TRY AGAIN, nothing kept", code == 502 && Sv(o, "say") == "VOICE · BUSY · TRY AGAIN" && !File.Exists(keyFile), code + " " + Sv(o, "say"));
                File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\nvoicekey_url=http://127.0.0.1:1\r\n"); Clip(SK); o = Obj(Paste(out code));
                Ok("W19-A no route (nothing answers): 502, NO ANSWER · TRY AGAIN, nothing kept", code == 502 && Sv(o, "say") == "NO ANSWER · TRY AGAIN" && !File.Exists(keyFile), code + " " + Sv(o, "say"));
                n0 = Requests(); File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n"); Clip(SK); o = Obj(Paste(out code));
                Ok("W19-A test mode without voicekey_url never asks the network: NO ANSWER, nothing kept, no request", code == 502 && Sv(o, "say") == "NO ANSWER · TRY AGAIN" && !File.Exists(keyFile) && Requests() == n0, code + " " + Sv(o, "say"));
                NoFile(); File.WriteAllText(ini, "; throw-away\r\nvoice_speak=0\r\n" + U);

                Console.WriteLine("Section 2c. W22-A: a restricted key is kept (403 insufficient_permissions), a wrong one is not");
                const string SKRES = "sk-proj-TESTONLYRESTRICTED0123456789", SKFORB = "sk-proj-TESTONLYFORBIDDEN0123456789";
                NoFile(); Clip(SKRES); o = Obj(Paste(out code));
                Ok("W22-A OpenAI 403 insufficient_permissions on the models check: the key is KEPT, the answer is OK with the provider", code == 200 && Bv(o, "ok") && Sv(o, "provider") == "OPENAI" && File.Exists(keyFile) && File.ReadAllText(keyFile) == SKRES, code + " " + Sv(o, "say"));
                NoFile(); Clip(SKFORB); o = Obj(Paste(out code));
                Ok("W22-A OpenAI 403 invalid_api_key: refused as KEY WRONG · PASTE AGAIN, nothing kept", code == 403 && Sv(o, "say") == "KEY WRONG · PASTE AGAIN" && !File.Exists(keyFile), code + " " + Sv(o, "say"));
                NoFile(); Clip(SKBAD); o = Obj(Paste(out code));
                Ok("W22-A OpenAI 401 still refuses (KEY WRONG, nothing kept)", code == 403 && Sv(o, "say") == "KEY WRONG · PASTE AGAIN" && !File.Exists(keyFile), code + " " + Sv(o, "say"));
                Log.Flush(3000); string klog = File.ReadAllText(Log.FilePath);
                Ok("W22-A the log says the key was kept and the models check was refused (the code only, no key, no body)", klog.Contains("voicekey: kept; the models check was refused (insufficient_permissions), the first TALK will say") && klog.IndexOf("TESTONLY", StringComparison.Ordinal) < 0 && klog.IndexOf("BODYTEXT", StringComparison.Ordinal) < 0, "");
                NoFile();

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
                Ok("W19-A the log names a refused key's status and code only (never the key, never the body)", log.Contains("voicekey: a OPENAI key not kept (HTTP 401 invalid_api_key)") && log.Contains("voicekey: a GEMINI key not kept (HTTP 400 API_KEY_INVALID)") && log.Contains("voicekey: a OPENAI key not kept (HTTP 429 rate_limit_exceeded)") && log.Contains("voicekey: a OPENAI key not kept (no answer)") && log.IndexOf("BODYTEXT", StringComparison.Ordinal) < 0, "");
                bool clean = true; foreach (string s in answers) if (s.IndexOf("TESTONLY", StringComparison.Ordinal) >= 0 || s.IndexOf("sk-proj", StringComparison.Ordinal) >= 0 || s.IndexOf("AIzaSy", StringComparison.Ordinal) >= 0 || s.IndexOf("BODYTEXT", StringComparison.Ordinal) >= 0) clean = false;
                Ok("the key never appears in an answer (" + answers.Count + " answers)", clean && answers.Count >= 12, answers.Count + "");
            }
            catch (Exception ex) { fail++; Console.WriteLine("  FAIL the run stopped: " + ex.GetType().Name + " " + ex.Message); }
            finally { NoFile(); try { if (backend != null) backend.Stop(); } catch { } }
            Console.WriteLine("result: " + pass + " ok, " + fail + " FAIL");
            Environment.Exit(fail > 0 ? 1 : 0);
            return 0;
        }
    }
}
