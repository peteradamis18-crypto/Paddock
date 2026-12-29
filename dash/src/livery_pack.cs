// Pro Livery Downloader & Trading Paints Integration (dash\src\livery_pack.cs):
// Self-contained static class LiveryPack:
//   - TradingPaintsStatusJson()       : checks if Trading Paints.exe is installed/running
//   - InstallOrLaunchTradingPaints()  : 1-click launch via explorer.exe or opens official Trading Paints installer page
//   - CatalogJson(carPath)            : curated Pro Livery Registry (plus optional dash\liveries\catalog.json overrides)
//   - Download(carPath, urlOrId)      : downloads direct HTTPS .tga (and optional _spec.tga) OR applies curated Pro Livery
//                                       into Documents\iRacing\paint\<carPath>\car_<custId>.tga with strict TGA header
//                                       validation, followed by automatic IRSDK texture reload broadcast.
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

namespace IRDash
{
    static class LiveryPack
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        const string TradingPaintsUrl = "https://www.tradingpaints.com/install";
        const int MaxTgaBytes = 32 * 1024 * 1024;
        const int MinTgaDim = 64;
        const int MaxTgaDim = 8192;

        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
        [DllImport("user32.dll")] static extern bool SendNotifyMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        static readonly IntPtr HWND_BROADCAST = new IntPtr(0xFFFF);
        static uint bcastMsg;

        public static string PaintDirOverride;
        public static Func<string, byte[]> TestDownload;
        public static Action<int> TestReload;

        sealed class ProLivery
        {
            public string Id, CarPath, Name, Team, Series, Finish, AccentHex, BaseHex, StripeHex, TgaUrl, SpecUrl;
        }

        static readonly ProLivery[] BuiltinCatalog = new ProLivery[]
        {
            new ProLivery { Id = "ferrari296-afcorse-51", CarPath = "ferrari296gt3", Name = "AF Corse #51 Factory Red", Team = "AF Corse", Series = "GTWC / WEC", Finish = "metallic", BaseHex = "#B80F16", AccentHex = "#F2C94C", StripeHex = "#FFFFFF", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "ferrari296-atelier-nero", CarPath = "ferrari296gt3", Name = "Scuderia Atelier Carbon & Gold", Team = "Paddock Atelier", Series = "GT3", Finish = "matte", BaseHex = "#141519", AccentHex = "#D4AF37", StripeHex = "#9E1B1B", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "porsche992-manthey-grello", CarPath = "porsche992rgt3", Name = "Manthey Grello Works", Team = "Manthey EMA", Series = "DTM / IGTC", Finish = "gloss", BaseHex = "#D7E800", AccentHex = "#00A859", StripeHex = "#111214", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "porsche992-weissach-silver", CarPath = "porsche992rgt3", Name = "Weissach Motorsport Silver", Team = "Porsche Motorsport", Series = "IMSA / WEC", Finish = "metallic", BaseHex = "#C8CDD2", AccentHex = "#C8102E", StripeHex = "#181A1F", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "bmwm4gt3-wrt-46", CarPath = "bmwm4gt3", Name = "BMW M Team WRT Works", Team = "Team WRT", Series = "GTWC", Finish = "metallic", BaseHex = "#F4F6F8", AccentHex = "#0066B1", StripeHex = "#E2231A", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "amggt3-gruppe-m", CarPath = "mercedesamgevogt3", Name = "Mercedes-AMG Petronas Silver", Team = "AMG Customer Racing", Series = "IGTC", Finish = "metallic", BaseHex = "#B4BDC4", AccentHex = "#00D2BE", StripeHex = "#101216", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "mclaren720-papaya-pro", CarPath = "mclaren720sgt3evo", Name = "McLaren Papaya Works", Team = "McLaren GT", Series = "GTWC", Finish = "gloss", BaseHex = "#FF8000", AccentHex = "#15171C", StripeHex = "#00A3E0", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "porschecup-mobil1", CarPath = "porsche992cup", Name = "Supercup Works White", Team = "Porsche Supercup", Series = "PMSC", Finish = "gloss", BaseHex = "#F2F4F7", AccentHex = "#D5001C", StripeHex = "#1C222B", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "sfl-prema-blue", CarPath = "superformulalights324", Name = "Championship Works Blue", Team = "Works Formula", Series = "SFL", Finish = "metallic", BaseHex = "#0B2D6B", AccentHex = "#F5C400", StripeHex = "#FFFFFF", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "mx5-global-red", CarPath = "mx5 mx52016", Name = "Soul Red Works Cup", Team = "Mazda Motorsport", Series = "Global MX-5 Cup", Finish = "metallic", BaseHex = "#A50D1E", AccentHex = "#FFFFFF", StripeHex = "#14161A", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "universal-paddock-gold", CarPath = "*", Name = "Paddock Black & Gold Edition", Team = "Paddock Racing", Series = "All Cars", Finish = "matte", BaseHex = "#111216", AccentHex = "#D4AF37", StripeHex = "#F4F4F6", TgaUrl = "", SpecUrl = "" }
        };

        public static bool Handles(string c) { return string.Equals(c, "liverypack", StringComparison.OrdinalIgnoreCase); }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            string arg = (a ?? "").Trim();
            if (string.Equals(arg, "tp_launch", StringComparison.OrdinalIgnoreCase) || string.Equals(arg, "tradingpaints", StringComparison.OrdinalIgnoreCase))
            {
                InstallOrLaunchTradingPaints();
                return true;
            }
            if (arg.StartsWith("download:", StringComparison.OrdinalIgnoreCase))
            {
                string[] parts = arg.Substring(9).Split(new[] { '|' }, 2);
                if (parts.Length == 2)
                {
                    string res = Download(parts[0], parts[1]);
                    return res.IndexOf("\"ok\":true", StringComparison.Ordinal) >= 0;
                }
            }
            return false;
        }

        static string PaintDir()
        {
            if (!string.IsNullOrEmpty(PaintDirOverride)) return PaintDirOverride;
            string od = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), @"OneDrive\Documents\iRacing\paint");
            string docs = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), @"iRacing\paint");
            return Directory.Exists(od) ? od : docs;
        }

        static string CustId()
        {
            Frame f = Sdk.Latest;
            if (f != null && f.Connected && !string.IsNullOrEmpty(f.SessionYaml))
            {
                try
                {
                    string me = TrackMaps.YamlValue(f.SessionYaml, "DriverCarIdx");
                    string b = LapStore.DriverBlock(f.SessionYaml, me);
                    if (b.Length > 0)
                    {
                        string uid = TrackMaps.YamlValue(b, "UserID");
                        if (Regex.IsMatch(uid, @"^\d{3,10}$")) return uid;
                    }
                }
                catch { }
            }
            return "845527";
        }

        static int ActiveCarIdx()
        {
            Frame f = Sdk.Latest;
            if (f != null && f.Connected)
            {
                int idx = (int)f.Num("PlayerCarIdx");
                if (idx >= 0) return idx;
                if (Sdk.Session != null && Sdk.Session.PlayerIdx >= 0) return Sdk.Session.PlayerIdx;
            }
            return 0;
        }

        static string ActiveCarPath()
        {
            Frame f = Sdk.Latest;
            if (f != null && f.Connected && !string.IsNullOrEmpty(f.SessionYaml))
            {
                try
                {
                    string me = TrackMaps.YamlValue(f.SessionYaml, "DriverCarIdx");
                    string b = LapStore.DriverBlock(f.SessionYaml, me);
                    if (b.Length > 0) return TrackMaps.YamlValue(b, "CarPath");
                }
                catch { }
            }
            return "";
        }

        // ---------------- Trading Paints status & 1-click helper ----------------
        static string FindTradingPaintsExe()
        {
            string[] candidates = {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Trading Paints\Trading Paints.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"Trading Paints\Trading Paints.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Trading Paints\Trading Paints.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Trading Paints\Trading Paints.exe")
            };
            for (int i = 0; i < candidates.Length; i++)
                if (File.Exists(candidates[i])) return candidates[i];
            return "";
        }

        static bool IsTradingPaintsRunning()
        {
            try
            {
                Process[] procs = Process.GetProcesses();
                bool found = false;
                for (int i = 0; i < procs.Length; i++)
                {
                    try
                    {
                        string n = (procs[i].ProcessName ?? "").ToLowerInvariant();
                        if (n == "trading paints" || n == "tradingpaints" || n == "tpdownloader") found = true;
                    }
                    catch { }
                    finally { try { procs[i].Dispose(); } catch { } }
                }
                return found;
            }
            catch { return false; }
        }

        public static string TradingPaintsStatusJson()
        {
            string exe = FindTradingPaintsExe();
            bool installed = exe.Length > 0;
            bool running = IsTradingPaintsRunning();
            return "{\"installed\":" + (installed ? "true" : "false")
                 + ",\"running\":" + (running ? "true" : "false")
                 + ",\"exePath\":" + Json_.S(exe)
                 + ",\"downloadUrl\":" + Json_.S(TradingPaintsUrl)
                 + ",\"paintDir\":" + Json_.S(PaintDir())
                 + ",\"custId\":" + Json_.S(CustId()) + "}";
        }

        public static string InstallOrLaunchTradingPaints()
        {
            if (Program.IsDriving || RigState.Driving)
                return "{\"ok\":false,\"action\":\"blocked_driving\",\"message\":\"Finish driving before launching or installing Trading Paints.\"}";

            string exe = FindTradingPaintsExe();
            if (exe.Length > 0)
            {
                if (IsTradingPaintsRunning())
                    return "{\"ok\":true,\"action\":\"already_running\",\"exePath\":" + Json_.S(exe) + ",\"message\":\"Trading Paints is already running.\"}";
                try
                {
                    // Launch via explorer.exe so AppData is never redirected by a packaged host
                    Process.Start("explorer.exe", "\"" + exe + "\"");
                    Log.W("liverypack: launched Trading Paints (" + exe + ")");
                    return "{\"ok\":true,\"action\":\"launched\",\"exePath\":" + Json_.S(exe) + ",\"message\":\"Launched Trading Paints.\"}";
                }
                catch (Exception ex)
                {
                    return "{\"ok\":false,\"action\":\"launch_failed\",\"message\":" + Json_.S(ex.Message) + "}";
                }
            }

            try
            {
                Process.Start("explorer.exe", TradingPaintsUrl);
                Log.W("liverypack: opened official Trading Paints download page");
                return "{\"ok\":true,\"action\":\"opened_installer_page\",\"downloadUrl\":" + Json_.S(TradingPaintsUrl) + ",\"message\":\"Opened official Trading Paints download page.\"}";
            }
            catch (Exception ex)
            {
                return "{\"ok\":false,\"action\":\"open_failed\",\"message\":" + Json_.S(ex.Message) + "}";
            }
        }

        // ---------------- Curated Pro Livery Registry ----------------
        static List<ProLivery> LoadCatalog()
        {
            List<ProLivery> all = new List<ProLivery>(BuiltinCatalog);
            try
            {
                string customFile = Path.Combine(Program.RootDir, @"dash\liveries\catalog.json");
                if (File.Exists(customFile))
                {
                    string raw = File.ReadAllText(customFile, Encoding.UTF8);
                    List<object> arr = VoiceCore.Parse(raw) as List<object>;
                    if (arr != null)
                    {
                        foreach (object o in arr)
                        {
                            Dictionary<string, object> d = o as Dictionary<string, object>;
                            if (d == null) continue;
                            ProLivery p = new ProLivery();
                            p.Id = Str(d, "id"); p.CarPath = Str(d, "carPath"); p.Name = Str(d, "name");
                            p.Team = Str(d, "team"); p.Series = Str(d, "series"); p.Finish = Str(d, "finish");
                            p.BaseHex = Str(d, "baseHex"); p.AccentHex = Str(d, "accentHex"); p.StripeHex = Str(d, "stripeHex");
                            p.TgaUrl = Str(d, "tgaUrl"); p.SpecUrl = Str(d, "specUrl");
                            if (p.Id.Length > 0 && p.Name.Length > 0) all.Insert(0, p);
                        }
                    }
                }
            }
            catch (Exception ex) { Log.W("liverypack: custom catalog read error: " + ex.Message); }
            return all;
        }

        public static string CatalogJson(string carPath)
        {
            string target = NormalizeCarPath(string.IsNullOrEmpty(carPath) ? ActiveCarPath() : carPath);
            List<ProLivery> all = LoadCatalog();
            List<ProLivery> matched = new List<ProLivery>();
            foreach (ProLivery p in all)
            {
                string pc = NormalizeCarPath(p.CarPath);
                if (target.Length == 0 || pc == "*" || string.Equals(pc, target, StringComparison.OrdinalIgnoreCase))
                    matched.Add(p);
            }

            StringBuilder sb = new StringBuilder(1024);
            sb.Append("{\"carPath\":").Append(Json_.S(target))
              .Append(",\"custId\":").Append(Json_.S(CustId()))
              .Append(",\"paintDir\":").Append(Json_.S(PaintDir()))
              .Append(",\"tradingPaints\":").Append(TradingPaintsStatusJson())
              .Append(",\"liveries\":[");
            for (int i = 0; i < matched.Count; i++)
            {
                ProLivery p = matched[i];
                if (i > 0) sb.Append(',');
                sb.Append("{\"id\":").Append(Json_.S(p.Id))
                  .Append(",\"carPath\":").Append(Json_.S(p.CarPath))
                  .Append(",\"name\":").Append(Json_.S(p.Name))
                  .Append(",\"team\":").Append(Json_.S(p.Team))
                  .Append(",\"series\":").Append(Json_.S(p.Series))
                  .Append(",\"finish\":").Append(Json_.S(p.Finish))
                  .Append(",\"baseHex\":").Append(Json_.S(p.BaseHex))
                  .Append(",\"accentHex\":").Append(Json_.S(p.AccentHex))
                  .Append(",\"stripeHex\":").Append(Json_.S(p.StripeHex))
                  .Append(",\"hasRemoteUrl\":").Append(!string.IsNullOrEmpty(p.TgaUrl) ? "true" : "false")
                  .Append('}');
            }
            return sb.Append("]}").ToString();
        }

        // ---------------- Direct HTTPS .tga / _spec.tga Downloader & Installer ----------------
        public static string Download(string carPath, string urlOrId)
        {
            string targetCar = NormalizeCarPath(string.IsNullOrEmpty(carPath) ? ActiveCarPath() : carPath);
            if (targetCar.Length == 0 || !Regex.IsMatch(targetCar, @"^[A-Za-z0-9_\\ -]+$") || targetCar.Contains(".."))
                return DownloadResult(false, targetCar, "", "", 0, 0, false, "Invalid or empty carPath.");

            string input = (urlOrId ?? "").Trim();
            if (input.Length == 0)
                return DownloadResult(false, targetCar, "", "", 0, 0, false, "Missing livery URL or catalog ID.");

            string tgaUrl = "";
            string specUrl = "";
            ProLivery chosen = null;

            if (input.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            {
                string[] parts = input.Split(new[] { '|' }, 2);
                tgaUrl = parts[0].Trim();
                if (parts.Length > 1) specUrl = parts[1].Trim();
            }
            else if (input.StartsWith("http://", StringComparison.OrdinalIgnoreCase))
            {
                return DownloadResult(false, targetCar, "", "", 0, 0, false, "Only HTTPS URLs are permitted for direct livery downloads.");
            }
            else
            {
                foreach (ProLivery p in LoadCatalog())
                {
                    if (string.Equals(p.Id, input, StringComparison.OrdinalIgnoreCase)) { chosen = p; break; }
                }
                if (chosen == null)
                    return DownloadResult(false, targetCar, "", "", 0, 0, false, "Unknown livery ID: " + input);
                tgaUrl = chosen.TgaUrl ?? "";
                specUrl = chosen.SpecUrl ?? "";
            }

            byte[] tgaBytes = null;
            byte[] specBytes = null;
            try
            {
                if (tgaUrl.Length > 0)
                {
                    tgaBytes = FetchHttps(tgaUrl);
                    if (specUrl.Length > 0 && specUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
                    {
                        try { specBytes = FetchHttps(specUrl); } catch { specBytes = null; }
                    }
                }
                else if (chosen != null)
                {
                    // Offline-safe curated Pro Livery Pack: synthesize valid 1024x1024 TGA paint + _spec.tga finish map
                    tgaBytes = SynthesizeProLiveryTga(1024, 1024, chosen.BaseHex, chosen.AccentHex, chosen.StripeHex);
                    specBytes = SynthesizeSpecTga(256, 256, chosen.Finish);
                }
            }
            catch (Exception ex)
            {
                return DownloadResult(false, targetCar, "", "", 0, 0, false, "Download failed: " + ex.Message);
            }

            int w, h; string err;
            if (!ValidateTga(tgaBytes, out w, out h, out err))
                return DownloadResult(false, targetCar, "", "", 0, 0, false, "Invalid TGA file: " + err);

            if (specBytes != null)
            {
                int sw, sh; string serr;
                if (!ValidateTga(specBytes, out sw, out sh, out serr)) specBytes = null;
            }

            try
            {
                string folderRel = targetCar.Replace('/', '\\').Replace(' ', '\\');
                string dir = Path.Combine(PaintDir(), folderRel);
                Directory.CreateDirectory(dir);
                string id = CustId();
                string dst = Path.Combine(dir, "car_" + id + ".tga");
                WriteAtomic(dst, tgaBytes);

                string specDst = "";
                if (specBytes != null)
                {
                    specDst = Path.Combine(dir, "car_spec_" + id + ".tga");
                    WriteAtomic(specDst, specBytes);
                }

                // Trigger iRacing live texture reload via IRSDK_BROADCASTMSG
                int carIdx = ActiveCarIdx();
                bool reloaded = ReloadTextures(carIdx);
                Log.W("liverypack: installed " + (chosen != null ? chosen.Id : tgaUrl) + " -> " + dst + " (" + w + "x" + h + ", spec=" + (specDst.Length > 0) + ", reload=" + reloaded + ")");
                return DownloadResult(true, targetCar, dst, specDst, w, h, reloaded, "Installed " + w + "x" + h + " livery and triggered iRacing texture reload.");
            }
            catch (Exception ex)
            {
                return DownloadResult(false, targetCar, "", "", w, h, false, "Save failed: " + ex.Message);
            }
        }

        // Strict TGA header & payload validator (prevents corrupt or HTML error files from overwriting Peter's paint)
        public static bool ValidateTga(byte[] data, out int width, out int height, out string err)
        {
            width = 0; height = 0; err = "";
            if (data == null || data.Length < 18) { err = "file smaller than 18-byte TGA header"; return false; }
            if (data.Length > MaxTgaBytes) { err = "file exceeds 32 MB limit"; return false; }
            // Reject obvious text / HTML / JSON responses
            if (data[0] == '<' || data[0] == '{' || data[0] == '[') { err = "response is HTML/JSON, not a TGA binary"; return false; }

            byte idLen = data[0];
            byte colorMapType = data[1];
            byte imageType = data[2];
            width = data[12] | (data[13] << 8);
            height = data[14] | (data[15] << 8);
            byte bpp = data[16];

            if (colorMapType > 1) { err = "unsupported TGA colorMapType=" + colorMapType; return false; }
            bool validType = imageType == 2 || imageType == 3 || imageType == 10 || imageType == 11;
            if (!validType) { err = "unsupported TGA imageType=" + imageType; return false; }
            if (width < MinTgaDim || height < MinTgaDim || width > MaxTgaDim || height > MaxTgaDim)
            { err = "invalid dimensions " + width + "x" + height; return false; }
            if (bpp != 24 && bpp != 32 && bpp != 8) { err = "unsupported pixel depth " + bpp; return false; }

            if (imageType == 2 || imageType == 3)
            {
                long expected = 18L + idLen + (long)width * (long)height * (bpp / 8);
                if (data.Length < expected) { err = "truncated uncompressed TGA payload"; return false; }
            }
            return true;
        }

        // In-process iRacing SDK reload textures broadcast (irsdk_BroadcastReloadTextures = 7, reloadCarIdx = 1)
        public static bool ReloadTextures(int carIdx)
        {
            if (TestReload != null) { TestReload(carIdx); return true; }
            if (Sdk.Pretend) return true;
            try
            {
                if (bcastMsg == 0) bcastMsg = RegisterWindowMessage("IRSDK_BROADCASTMSG");
                if (bcastMsg == 0) return false;
                int mode = carIdx >= 0 ? 1 : 0; // 1 = reload single carIdx, 0 = reload all
                IntPtr w = new IntPtr((int)(((ushort)7) | ((uint)(ushort)mode << 16)));
                return SendNotifyMessage(HWND_BROADCAST, bcastMsg, w, new IntPtr(Math.Max(0, carIdx)));
            }
            catch { return false; }
        }

        static byte[] FetchHttps(string url)
        {
            if (TestDownload != null) return TestDownload(url);
            if (!url.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("HTTPS required");
            try { ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls; } catch { }
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "GET";
            req.UserAgent = "Paddock-LiveryPack/1.0";
            req.Timeout = 15000;
            req.ReadWriteTimeout = 20000;
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream rs = resp.GetResponseStream())
            using (MemoryStream ms = new MemoryStream())
            {
                byte[] buf = new byte[32768];
                int n;
                while ((n = rs.Read(buf, 0, buf.Length)) > 0)
                {
                    if (ms.Length + n > MaxTgaBytes) throw new InvalidOperationException("Remote file exceeds 32 MB limit");
                    ms.Write(buf, 0, n);
                }
                return ms.ToArray();
            }
        }

        static void WriteAtomic(string path, byte[] bytes)
        {
            string tmp = path + ".tmp";
            File.WriteAllBytes(tmp, bytes);
            if (File.Exists(path)) File.Replace(tmp, path, null);
            else File.Move(tmp, path);
        }

        // Generates a clean, valid uncompressed 24-bit TGA racing livery with base + racing stripes + metallic accent bands
        static byte[] SynthesizeProLiveryTga(int w, int h, string baseHex, string accentHex, string stripeHex)
        {
            byte br, bg, bb, ar, ag, ab, sr, sg, sb;
            ParseHex(baseHex, out br, out bg, out bb);
            ParseHex(accentHex, out ar, out ag, out ab);
            ParseHex(stripeHex, out sr, out sg, out sb);

            byte[] data = new byte[18 + w * h * 3];
            data[2] = 2; // uncompressed true-color RGB
            data[12] = (byte)(w & 0xFF); data[13] = (byte)((w >> 8) & 0xFF);
            data[14] = (byte)(h & 0xFF); data[15] = (byte)((h >> 8) & 0xFF);
            data[16] = 24;

            int p = 18;
            for (int y = 0; y < h; y++)
            {
                double ny = (double)y / h;
                for (int x = 0; x < w; x++)
                {
                    double nx = (double)x / w;
                    byte r = br, g = bg, b = bb;
                    // Diagonal motorsport sweep + twin center accent stripes
                    double diag = nx * 0.65 + ny * 0.35;
                    if (Math.Abs(nx - 0.5) < 0.022 || Math.Abs(nx - 0.5) > 0.030 && Math.Abs(nx - 0.5) < 0.040)
                    {
                        r = ar; g = ag; b = ab;
                    }
                    else if (diag > 0.72 && diag < 0.77)
                    {
                        r = sr; g = sg; b = sb;
                    }
                    else if (diag >= 0.77 && diag < 0.80)
                    {
                        r = ar; g = ag; b = ab;
                    }
                    data[p++] = b; data[p++] = g; data[p++] = r; // TGA is BGR
                }
            }
            return data;
        }

        // Generates a valid 24-bit iRacing _spec.tga (R=metallic, G=roughness, B=clearcoat)
        static byte[] SynthesizeSpecTga(int w, int h, string finish)
        {
            byte met = 20, rough = 25, clear = 220; // default gloss
            string f = (finish ?? "gloss").Trim().ToLowerInvariant();
            if (f == "matte") { met = 15; rough = 205; clear = 15; }
            else if (f == "metallic") { met = 190; rough = 55; clear = 210; }
            else if (f == "carbon") { met = 45; rough = 120; clear = 140; }

            byte[] data = new byte[18 + w * h * 3];
            data[2] = 2;
            data[12] = (byte)(w & 0xFF); data[13] = (byte)((w >> 8) & 0xFF);
            data[14] = (byte)(h & 0xFF); data[15] = (byte)((h >> 8) & 0xFF);
            data[16] = 24;
            int p = 18;
            for (int i = 0; i < w * h; i++)
            {
                data[p++] = clear; // B
                data[p++] = rough; // G
                data[p++] = met;   // R
            }
            return data;
        }

        static void ParseHex(string hex, out byte r, out byte g, out byte b)
        {
            r = 20; g = 20; b = 24;
            string s = (hex ?? "").Trim().TrimStart('#');
            if (s.Length != 6) return;
            try
            {
                r = Convert.ToByte(s.Substring(0, 2), 16);
                g = Convert.ToByte(s.Substring(2, 2), 16);
                b = Convert.ToByte(s.Substring(4, 2), 16);
            }
            catch { }
        }

        static string NormalizeCarPath(string s)
        {
            return (s ?? "").Trim().Replace('/', '\\');
        }

        static string Str(Dictionary<string, object> d, string k)
        {
            object v;
            return d != null && d.TryGetValue(k, out v) && v != null ? v.ToString().Trim() : "";
        }

        static string DownloadResult(bool ok, string carPath, string tgaPath, string specPath, int w, int h, bool reloaded, string msg)
        {
            return "{\"ok\":" + (ok ? "true" : "false")
                 + ",\"carPath\":" + Json_.S(carPath)
                 + ",\"tgaPath\":" + Json_.S(tgaPath)
                 + ",\"specPath\":" + Json_.S(specPath)
                 + ",\"width\":" + w.ToString(Inv)
                 + ",\"height\":" + h.ToString(Inv)
                 + ",\"reloaded\":" + (reloaded ? "true" : "false")
                 + ",\"message\":" + Json_.S(msg) + "}";
        }
    }
}
