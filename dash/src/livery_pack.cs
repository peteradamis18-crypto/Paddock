// Pro Livery TGA/Spec Generator V2, Starter Pack & Trading Paints Integration (dash\src\livery_pack.cs):
// Self-contained static class LiveryPack:
//   - TradingPaintsStatusJson()       : checks if Trading Paints.exe is installed/running
//   - InstallOrLaunchTradingPaints()  : 1-click launch via explorer.exe or opens official Trading Paints installer page
//   - CatalogJson(carPath)            : 17+ curated Pro Livery Registry (plus optional dash\liveries\catalog.json overrides)
//   - Download(carPath, urlOrId)      : downloads direct HTTPS .tga (and optional _spec.tga) OR procedurally generates
//                                       crisp 1024x1024 uncompressed 24-bit .tga + matching 1024x1024 _spec.tga
//                                       (R=metallic, G=roughness, B=clearcoat), saves named paddock_<slug>.tga copy,
//                                       copies to car_<custId>.tga + car_spec_<custId>.tga, and fires ReloadTextures().
//   - InstallStarterPack()            : 1-click command (a=install_starter) installing signature Pro Liveries for
//                                       Peter's 5 most-driven cars in ~1 second.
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
using Microsoft.Win32;

namespace IRDash
{
    static class LiveryPack
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        const string TradingPaintsUrl = "https://www.tradingpaints.com/install";
        const string TradingPaintsMsiFallback = "https://www.tradingpaints.com/downloader/tp_setup_2_1_5.msi";
        const int MaxTgaBytes = 32 * 1024 * 1024;
        const int MinTgaDim = 64;
        const int MaxTgaDim = 8192;
        const int SynthDim = 1024;

        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
        [DllImport("user32.dll")] static extern bool SendNotifyMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        static readonly IntPtr HWND_BROADCAST = new IntPtr(0xFFFF);
        static uint bcastMsg;

        public static string PaintDirOverride;
        public static Func<string, byte[]> TestDownload;
        public static Action<int> TestReload;

        sealed class ProLivery
        {
            public string Id, CarPath, AltCarPaths, Aliases, Name, Team, Series, Finish, Pattern, BaseHex, AccentHex, StripeHex, TgaUrl, SpecUrl;
        }

        // 17 iconic motorsport liveries covering all of Peter's driven cars (+ 1 universal Paddock edition)
        static readonly ProLivery[] BuiltinCatalog = new ProLivery[]
        {
            // Mercedes-AMG GT3 Evo (3)
            new ProLivery { Id = "amg-petronas", Aliases = "amggt3-gruppe-m", CarPath = "mercedesamgevogt3", Name = "AMG Petronas Silver Arrows", Team = "Mercedes-AMG Petronas", Series = "GTWC / IGTC", Finish = "metallic", Pattern = "arrows", BaseHex = "#B8C0C8", AccentHex = "#00D2BE", StripeHex = "#111418", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "amg-winward-57", CarPath = "mercedesamgevogt3", Name = "Winward Racing #57 Black/Gold", Team = "Winward Racing", Series = "IMSA / DTM", Finish = "matte", Pattern = "carbon", BaseHex = "#121317", AccentHex = "#D4AF37", StripeHex = "#E8E8EC", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "amg-sunenergy1", CarPath = "mercedesamgevogt3", Name = "SunEnergy1 Chrome/Blue", Team = "SunEnergy1 Racing", Series = "IGTC / Bathurst 12H", Finish = "chrome", Pattern = "chrome", BaseHex = "#CFD6DE", AccentHex = "#0077FF", StripeHex = "#FF4D00", TgaUrl = "", SpecUrl = "" },

            // BMW M4 GT3 & Z4 GT3 (2)
            new ProLivery { Id = "bmw-wrt-works", Aliases = "bmwm4gt3-wrt-46", CarPath = "bmwm4gt3", AltCarPaths = "bmwz4gt3", Name = "BMW M Team WRT Works", Team = "Team WRT", Series = "GTWC / WEC", Finish = "metallic", Pattern = "works", BaseHex = "#F4F6F9", AccentHex = "#0066B1", StripeHex = "#E2231A", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "bmw-paul-miller", CarPath = "bmwz4gt3", AltCarPaths = "bmwm4gt3", Name = "Paul Miller Racing #1 Snow/Blue", Team = "Paul Miller Racing", Series = "IMSA GTD Pro", Finish = "gloss", Pattern = "works", BaseHex = "#F7F9FC", AccentHex = "#0052A5", StripeHex = "#00A9E0", TgaUrl = "", SpecUrl = "" },

            // Ferrari 296 GT3 (2)
            new ProLivery { Id = "ferrari-afcorse-51", Aliases = "ferrari296-afcorse-51", CarPath = "ferrari296gt3", Name = "AF Corse #51 Factory Red", Team = "AF Corse", Series = "GTWC / WEC", Finish = "metallic", Pattern = "works", BaseHex = "#B80F16", AccentHex = "#F5C400", StripeHex = "#FFFFFF", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "ferrari-atelier-carbon", Aliases = "ferrari296-atelier-nero", CarPath = "ferrari296gt3", Name = "Scuderia Atelier Carbon & Gold", Team = "Paddock Atelier", Series = "GT3", Finish = "carbon", Pattern = "carbon", BaseHex = "#141519", AccentHex = "#D4AF37", StripeHex = "#A5121B", TgaUrl = "", SpecUrl = "" },

            // Porsche 992 GT3 R & 992 Cup (3)
            new ProLivery { Id = "manthey-grello", Aliases = "porsche992-manthey-grello", CarPath = "porsche992rgt3", AltCarPaths = "porsche992cup,porsche9922cup", Name = "Manthey Grello Works", Team = "Manthey EMA", Series = "NLS / DTM / IGTC", Finish = "gloss", Pattern = "grello", BaseHex = "#D7E800", AccentHex = "#00A859", StripeHex = "#111316", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "porsche-weissach-silver", Aliases = "porsche992-weissach-silver,porschecup-mobil1", CarPath = "porsche992cup", AltCarPaths = "porsche992rgt3,porsche9922cup", Name = "Weissach Motorsport Silver", Team = "Porsche Motorsport", Series = "PMSC / IMSA", Finish = "metallic", Pattern = "martini", BaseHex = "#C8CDD3", AccentHex = "#C8102E", StripeHex = "#181B22", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "porsche-ao-rexy", CarPath = "porsche992rgt3", AltCarPaths = "porsche992cup,porsche9922cup", Name = "AO Racing Rexy Green", Team = "AO Racing", Series = "IMSA GTD Pro", Finish = "gloss", Pattern = "grello", BaseHex = "#39B54A", AccentHex = "#F7F8FA", StripeHex = "#14171A", TgaUrl = "", SpecUrl = "" },

            // Corvette Z06 GT3.R (1)
            new ProLivery { Id = "corvette-pratt-miller", CarPath = "chevyvettez06rgt3", Name = "Pratt Miller Racing Yellow", Team = "Corvette Racing", Series = "IMSA GTD Pro", Finish = "gloss", Pattern = "works", BaseHex = "#FFD100", AccentHex = "#14161A", StripeHex = "#E2231A", TgaUrl = "", SpecUrl = "" },

            // Modified - SK (2)
            new ProLivery { Id = "skmod-whelen-volt", CarPath = "skmodified", Name = "Whelen Tour Volt & Violet", Team = "Short Track Works", Series = "SK Modified", Finish = "metallic", Pattern = "grello", BaseHex = "#2B1464", AccentHex = "#CCFF00", StripeHex = "#111318", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "skmod-stafford-gold", CarPath = "skmodified", Name = "Stafford Midnight Gold", Team = "Heritage Oval", Series = "SK Modified", Finish = "metallic", Pattern = "martini", BaseHex = "#0F1A2E", AccentHex = "#D4AF37", StripeHex = "#F2F2F5", TgaUrl = "", SpecUrl = "" },

            // McLaren 720S GT3 Evo (1)
            new ProLivery { Id = "mclaren-papaya", Aliases = "mclaren720-papaya-pro", CarPath = "mclaren720sgt3evo", AltCarPaths = "mclaren720sgt3", Name = "McLaren Papaya Works", Team = "McLaren GT", Series = "GTWC / WEC", Finish = "gloss", Pattern = "grello", BaseHex = "#FF8000", AccentHex = "#14161B", StripeHex = "#00A3E0", TgaUrl = "", SpecUrl = "" },

            // Toyota GR86 (2)
            new ProLivery { Id = "gr86-gazoo", CarPath = "toyotagr86", Name = "Gazoo Racing #86 White/Red/Black", Team = "TOYOTA GAZOO Racing", Series = "GR Cup", Finish = "gloss", Pattern = "works", BaseHex = "#F5F6F8", AccentHex = "#EB0A1E", StripeHex = "#141518", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "gr86-paddock-carbon", CarPath = "toyotagr86", Name = "Factory Carbon Gold", Team = "Motorsport Carbon", Series = "GR Cup", Finish = "carbon", Pattern = "carbon", BaseHex = "#15161B", AccentHex = "#D4AF37", StripeHex = "#E6E8EC", TgaUrl = "", SpecUrl = "" },

            // Street Stock (2, covers Panther / Casino / Dirt)
            new ProLivery { Id = "streetstock-heritage", CarPath = "streetstock", AltCarPaths = "streetstock streetstock2,streetstock streetstock3,dirtstreetstock", Name = "Daytona Heritage Midnight Gold", Team = "Classic Oval", Series = "Street Stock", Finish = "metallic", Pattern = "martini", BaseHex = "#0E1A2F", AccentHex = "#D4AF37", StripeHex = "#F2EFE6", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "streetstock-martini", CarPath = "streetstock", AltCarPaths = "streetstock streetstock2,streetstock streetstock3,dirtstreetstock", Name = "Martini Classic Stripe", Team = "Classic Racing", Series = "Street Stock", Finish = "gloss", Pattern = "martini", BaseHex = "#F4F5F7", AccentHex = "#002F6C", StripeHex = "#D5001C", TgaUrl = "", SpecUrl = "" },

            // Honda Civic Type R TCR (1)
            new ProLivery { Id = "civic-castrol-jas", CarPath = "hondacivictyper", Name = "JAS Motorsport Castrol Works", Team = "JAS Motorsport", Series = "TCR World Tour", Finish = "gloss", Pattern = "works", BaseHex = "#F6F7F9", AccentHex = "#00853F", StripeHex = "#E31837", TgaUrl = "", SpecUrl = "" },

            // Global Mazda MX-5 Cup (1)
            new ProLivery { Id = "mx5-soul-red", Aliases = "mx5-global-red", CarPath = "mx5 mx52016", AltCarPaths = "globalmazdamx5cup", Name = "Mazda Motorsports Soul Red Crystal", Team = "Mazda Motorsports", Series = "Global MX-5 Cup", Finish = "metallic", Pattern = "arrows", BaseHex = "#A80D1E", AccentHex = "#F4F5F7", StripeHex = "#14161A", TgaUrl = "", SpecUrl = "" },

            // Ray FF1600 (1)
            new ProLivery { Id = "ray-heritage-green", CarPath = "raygr22", AltCarPaths = "rayff1600", Name = "British Racing Green & Gold", Team = "Heritage Formula", Series = "Formula 1600", Finish = "metallic", Pattern = "martini", BaseHex = "#0B3D2E", AccentHex = "#D4AF37", StripeHex = "#F4F5F7", TgaUrl = "", SpecUrl = "" },

            // 6 Universal High-Craft Motorsport Color Schemes (1-click installable on EVERY car folder)
            new ProLivery { Id = "universal-paddock-gold", CarPath = "*", Name = "Factory Carbon Gold", Team = "Works Carbon", Series = "All Cars", Finish = "carbon", Pattern = "carbon", BaseHex = "#141519", AccentHex = "#D4AF37", StripeHex = "#F4F4F6", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "universal-martini-heritage", CarPath = "*", Name = "Martini Heritage Stripes", Team = "Heritage Works", Series = "All Cars", Finish = "gloss", Pattern = "martini", BaseHex = "#F4F5F7", AccentHex = "#002F6C", StripeHex = "#D5001C", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "universal-scuderia-crimson", CarPath = "*", Name = "Scuderia Crimson", Team = "Corsa Rosso", Series = "All Cars", Finish = "metallic", Pattern = "works", BaseHex = "#B80F16", AccentHex = "#F5C400", StripeHex = "#FFFFFF", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "universal-gulf-racing", CarPath = "*", Name = "Gulf Racing Blue & Orange", Team = "Gulf Heritage", Series = "All Cars", Finish = "gloss", Pattern = "martini", BaseHex = "#6EC1E4", AccentHex = "#FF6A13", StripeHex = "#14171C", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "universal-stealth-neon", CarPath = "*", Name = "Stealth Matte & Volt", Team = "Night Ops", Series = "All Cars", Finish = "matte", Pattern = "grello", BaseHex = "#14161A", AccentHex = "#CCFF00", StripeHex = "#2A2E35", TgaUrl = "", SpecUrl = "" },
            new ProLivery { Id = "universal-imsa-works", CarPath = "*", Name = "IMSA Works White & Red", Team = "Factory GT", Series = "All Cars", Finish = "gloss", Pattern = "works", BaseHex = "#F5F6F8", AccentHex = "#D91E2A", StripeHex = "#161920", TgaUrl = "", SpecUrl = "" }
        };

        // Peter's 5 most-driven cars -> 1 signature Pro Livery each for 1-click Starter Pack
        static readonly string[,] StarterPackEntries = new string[,]
        {
            { "mercedesamgevogt3", "amg-petronas" },
            { "toyotagr86",        "gr86-gazoo" },
            { "streetstock",       "streetstock-heritage" },
            { "bmwz4gt3",          "bmw-wrt-works" },
            { "hondacivictyper",   "civic-castrol-jas" }
        };

        public static bool Handles(string c) { return string.Equals(c, "liverypack", StringComparison.OrdinalIgnoreCase); }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            string arg = (a ?? "").Trim();
            if (string.Equals(arg, "tp_launch", StringComparison.OrdinalIgnoreCase) || string.Equals(arg, "tradingpaints", StringComparison.OrdinalIgnoreCase))
            {
                string res = InstallOrLaunchTradingPaints();
                return res.IndexOf("\"ok\":true", StringComparison.Ordinal) >= 0;
            }
            if (string.Equals(arg, "install_starter", StringComparison.OrdinalIgnoreCase) || string.Equals(arg, "starter", StringComparison.OrdinalIgnoreCase))
            {
                string res = InstallStarterPack();
                return res.IndexOf("\"ok\":true", StringComparison.Ordinal) >= 0;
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

        static string ResolveCarPaintDir(string paintRoot, string targetCar)
        {
            string clean = (targetCar ?? "").Trim().Replace('/', '\\');
            string direct = Path.Combine(paintRoot, clean);
            if (Directory.Exists(direct)) return direct;
            if (clean.IndexOf(' ') >= 0)
            {
                string nested = Path.Combine(paintRoot, clean.Replace(' ', '\\'));
                if (Directory.Exists(nested)) return nested;
            }
            return direct;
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
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Trading Paints\Trading Paints.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), @"Trading Paints\Trading Paints.exe")
            };
            for (int i = 0; i < candidates.Length; i++)
                if (File.Exists(candidates[i])) return candidates[i];

            string[] regPaths = {
                @"Software\Microsoft\Windows\CurrentVersion\Uninstall",
                @"Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
            };
            RegistryKey[] roots = { Registry.CurrentUser, Registry.LocalMachine };
            for (int r = 0; r < roots.Length; r++)
            {
                for (int p = 0; p < regPaths.Length; p++)
                {
                    try
                    {
                        using (RegistryKey baseKey = roots[r].OpenSubKey(regPaths[p]))
                        {
                            if (baseKey == null) continue;
                            string[] subs = baseKey.GetSubKeyNames();
                            for (int i = 0; i < subs.Length; i++)
                            {
                                try
                                {
                                    using (RegistryKey sk = baseKey.OpenSubKey(subs[i]))
                                    {
                                        if (sk == null) continue;
                                        string dn = sk.GetValue("DisplayName") as string;
                                        if (string.IsNullOrEmpty(dn) || dn.IndexOf("Trading Paints", StringComparison.OrdinalIgnoreCase) < 0) continue;
                                        string loc = sk.GetValue("InstallLocation") as string;
                                        if (!string.IsNullOrEmpty(loc))
                                        {
                                            string exe = Path.Combine(loc.Trim('"'), "Trading Paints.exe");
                                            if (File.Exists(exe)) return exe;
                                        }
                                    }
                                }
                                catch { }
                            }
                        }
                    }
                    catch { }
                }
            }
            return "";
        }

        static string ResolveTradingPaintsInstallerUrl()
        {
            try
            {
                try { ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls; } catch { }
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(TradingPaintsUrl);
                req.Method = "GET";
                req.UserAgent = "Paddock-LiveryPack/2.0";
                req.Timeout = 6000;
                req.ReadWriteTimeout = 6000;
                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                using (StreamReader sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                {
                    string html = sr.ReadToEnd();
                    Match m = Regex.Match(html, @"https://[^\s""'<>]+\.(?:msi|exe)", RegexOptions.IgnoreCase);
                    if (m.Success) return m.Value;
                }
            }
            catch { }
            return TradingPaintsMsiFallback;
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
                 + ",\"downloadUrl\":" + Json_.S(TradingPaintsMsiFallback)
                 + ",\"paintDir\":" + Json_.S(PaintDir())
                 + ",\"custId\":" + Json_.S(CustId()) + "}";
        }

        public static string InstallOrLaunchTradingPaints()
        {
            if (Program.IsDriving || RigState.Driving)
                return "{\"ok\":false,\"action\":\"blocked_driving\",\"message\":\"Exit car first\"}";

            string exe = FindTradingPaintsExe();
            if (exe.Length > 0)
            {
                if (IsTradingPaintsRunning())
                    return "{\"ok\":true,\"action\":\"already_running\",\"exePath\":" + Json_.S(exe) + ",\"message\":\"Trading Paints running\"}";
                try
                {
                    // Launch via explorer.exe so AppData is never redirected by a packaged host
                    Process.Start("explorer.exe", "\"" + exe + "\"");
                    Log.W("liverypack: launched Trading Paints (" + exe + ")");
                    return "{\"ok\":true,\"action\":\"launched\",\"exePath\":" + Json_.S(exe) + ",\"message\":\"Trading Paints launched\"}";
                }
                catch (Exception ex)
                {
                    return "{\"ok\":false,\"action\":\"launch_failed\",\"message\":" + Json_.S(ex.Message) + "}";
                }
            }

            // Download official Trading Paints Downloader MSI directly to %TEMP% and launch installer
            try
            {
                string installerUrl = ResolveTradingPaintsInstallerUrl();
                byte[] bytes = FetchHttps(installerUrl);
                bool isMsi = installerUrl.EndsWith(".msi", StringComparison.OrdinalIgnoreCase);
                bool validMsi = bytes != null && bytes.Length > 100000 && bytes[0] == 0xD0 && bytes[1] == 0xCF && bytes[2] == 0x11 && bytes[3] == 0xE0;
                bool validExe = bytes != null && bytes.Length > 100000 && bytes[0] == (byte)'M' && bytes[1] == (byte)'Z';
                if ((isMsi && validMsi) || (!isMsi && validExe))
                {
                    string fileName = isMsi ? "TradingPaintsInstaller.msi" : "TradingPaintsInstaller.exe";
                    string installerPath = Path.Combine(Path.GetTempPath(), fileName);
                    WriteAtomic(installerPath, bytes);
                    Process.Start("explorer.exe", "\"" + installerPath + "\"");
                    Log.W("liverypack: downloaded & launched Trading Paints installer (" + installerPath + ", " + bytes.Length + " bytes)");
                    return "{\"ok\":true,\"action\":\"installer_launched\",\"installerPath\":" + Json_.S(installerPath) + ",\"downloadUrl\":" + Json_.S(installerUrl) + ",\"message\":\"Trading Paints installer opened\"}";
                }
            }
            catch (Exception ex)
            {
                Log.W("liverypack: direct Trading Paints download failed, falling back to browser: " + ex.Message);
            }

            try
            {
                Process.Start("explorer.exe", TradingPaintsUrl);
                Log.W("liverypack: opened official Trading Paints download page");
                return "{\"ok\":true,\"action\":\"opened_installer_page\",\"downloadUrl\":" + Json_.S(TradingPaintsUrl) + ",\"message\":\"Opened Trading Paints download page\"}";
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
                            p.Id = Str(d, "id"); p.CarPath = Str(d, "carPath"); p.AltCarPaths = Str(d, "altCarPaths");
                            p.Aliases = Str(d, "aliases"); p.Name = Str(d, "name");
                            p.Team = Str(d, "team"); p.Series = Str(d, "series"); p.Finish = Str(d, "finish");
                            p.Pattern = Str(d, "pattern");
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

        static bool CarMatchesLivery(ProLivery p, string target)
        {
            if (target.Length == 0) return true;
            string pc = NormalizeCarPath(p.CarPath);
            if (pc == "*" || string.Equals(pc, target, StringComparison.OrdinalIgnoreCase)) return true;
            if (!string.IsNullOrEmpty(p.AltCarPaths))
            {
                string[] alts = p.AltCarPaths.Split(',');
                for (int i = 0; i < alts.Length; i++)
                {
                    if (string.Equals(NormalizeCarPath(alts[i]), target, StringComparison.OrdinalIgnoreCase)) return true;
                }
            }
            return false;
        }

        static ProLivery FindCatalogEntry(string idOrAlias)
        {
            string key = (idOrAlias ?? "").Trim();
            if (key.Length == 0) return null;
            List<ProLivery> all = LoadCatalog();
            for (int i = 0; i < all.Count; i++)
            {
                ProLivery p = all[i];
                if (string.Equals(p.Id, key, StringComparison.OrdinalIgnoreCase)) return p;
                if (!string.IsNullOrEmpty(p.Aliases))
                {
                    string[] al = p.Aliases.Split(',');
                    for (int j = 0; j < al.Length; j++)
                        if (string.Equals(al[j].Trim(), key, StringComparison.OrdinalIgnoreCase)) return p;
                }
            }
            return null;
        }

        public static string CatalogJson(string carPath)
        {
            string rawReq = (carPath ?? "").Trim();
            bool wantAll = string.Equals(rawReq, "*", StringComparison.Ordinal) || string.Equals(rawReq, "all", StringComparison.OrdinalIgnoreCase);
            string target = wantAll ? "" : NormalizeCarPath(rawReq.Length > 0 ? rawReq : ActiveCarPath());
            List<ProLivery> all = LoadCatalog();
            List<ProLivery> matched = new List<ProLivery>();
            for (int i = 0; i < all.Count; i++)
            {
                if (wantAll || CarMatchesLivery(all[i], target)) matched.Add(all[i]);
            }

            StringBuilder sb = new StringBuilder(4096);
            sb.Append("{\"carPath\":").Append(Json_.S(target))
              .Append(",\"custId\":").Append(Json_.S(CustId()))
              .Append(",\"paintDir\":").Append(Json_.S(PaintDir()))
              .Append(",\"tradingPaints\":").Append(TradingPaintsStatusJson())
              .Append(",\"liveries\":[");
            for (int i = 0; i < matched.Count; i++)
            {
                ProLivery p = matched[i];
                string emitCar = target.Length > 0 ? target : p.CarPath;
                if (i > 0) sb.Append(',');
                sb.Append("{\"id\":").Append(Json_.S(p.Id))
                  .Append(",\"carPath\":").Append(Json_.S(emitCar))
                  .Append(",\"universal\":").Append(p.CarPath == "*" ? "true" : "false")
                  .Append(",\"name\":").Append(Json_.S(p.Name))
                  .Append(",\"team\":").Append(Json_.S(p.Team))
                  .Append(",\"series\":").Append(Json_.S(p.Series))
                  .Append(",\"finish\":").Append(Json_.S(p.Finish))
                  .Append(",\"pattern\":").Append(Json_.S(p.Pattern ?? "works"))
                  .Append(",\"baseHex\":").Append(Json_.S(p.BaseHex))
                  .Append(",\"accentHex\":").Append(Json_.S(p.AccentHex))
                  .Append(",\"stripeHex\":").Append(Json_.S(p.StripeHex))
                  .Append(",\"hasRemoteUrl\":").Append(!string.IsNullOrEmpty(p.TgaUrl) ? "true" : "false")
                  .Append('}');
            }
            return sb.Append("]}").ToString();
        }

        // ---------------- 1-Click Starter Pack for Peter's 5 Most-Driven Cars ----------------
        public static string InstallStarterPack()
        {
            Stopwatch sw = Stopwatch.StartNew();
            int total = StarterPackEntries.GetLength(0);
            int installed = 0;
            StringBuilder items = new StringBuilder(1024);
            items.Append('[');

            for (int i = 0; i < total; i++)
            {
                string car = StarterPackEntries[i, 0];
                string lid = StarterPackEntries[i, 1];
                string r = InstallInternal(car, lid, false);
                bool ok = r.IndexOf("\"ok\":true", StringComparison.Ordinal) >= 0;
                if (ok) installed++;
                if (i > 0) items.Append(',');
                items.Append(r);
            }
            items.Append(']');

            bool reloaded = installed > 0 && ReloadTextures();
            sw.Stop();
            bool allOk = installed == total;
            Log.W("liverypack: starter pack installed " + installed + "/" + total + " cars in " + sw.ElapsedMilliseconds + " ms (reload=" + reloaded + ")");

            return "{\"ok\":" + (allOk ? "true" : "false")
                 + ",\"installed\":" + installed.ToString(Inv)
                 + ",\"total\":" + total.ToString(Inv)
                 + ",\"custId\":" + Json_.S(CustId())
                 + ",\"paintDir\":" + Json_.S(PaintDir())
                 + ",\"reloaded\":" + (reloaded ? "true" : "false")
                 + ",\"elapsedMs\":" + sw.ElapsedMilliseconds.ToString(Inv)
                 + ",\"items\":" + items.ToString() + "}";
        }

        // ---------------- Direct HTTPS .tga / _spec.tga Downloader & Procedural Pro Livery Installer ----------------
        public static string Download(string carPath, string urlOrId)
        {
            return InstallInternal(carPath, urlOrId, true);
        }

        static string InstallInternal(string carPath, string urlOrId, bool fireReload)
        {
            string targetCar = NormalizeCarPath(string.IsNullOrEmpty(carPath) ? ActiveCarPath() : carPath);
            if (targetCar.Length == 0 || !Regex.IsMatch(targetCar, @"^[A-Za-z0-9_\\ -]+$") || targetCar.Contains(".."))
                return DownloadResult(false, targetCar, "", "", "", "", "", 0, 0, false, "Invalid or empty carPath.");

            string input = (urlOrId ?? "").Trim();
            if (input.Length == 0)
                return DownloadResult(false, targetCar, "", "", "", "", "", 0, 0, false, "Missing livery URL or catalog ID.");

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
                return DownloadResult(false, targetCar, "", "", "", "", "", 0, 0, false, "Only HTTPS URLs are permitted for direct livery downloads.");
            }
            else
            {
                chosen = FindCatalogEntry(input);
                if (chosen == null)
                    return DownloadResult(false, targetCar, "", "", "", "", "", 0, 0, false, "Unknown livery ID: " + input);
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
                    // Offline-safe Pro Livery Generator V2: crisp 1024x1024 24-bit TGA + matched 1024x1024 _spec.tga
                    SynthesizeProLiveryPair(SynthDim, SynthDim, chosen, out tgaBytes, out specBytes);
                }
            }
            catch (Exception ex)
            {
                return DownloadResult(false, targetCar, "", "", "", "", chosen != null ? chosen.Id : "", 0, 0, false, "Download failed: " + ex.Message);
            }

            int w, h; string err;
            if (!ValidateTga(tgaBytes, out w, out h, out err))
                return DownloadResult(false, targetCar, "", "", "", "", chosen != null ? chosen.Id : "", 0, 0, false, "Invalid TGA file: " + err);

            if (specBytes != null)
            {
                int sw, sh; string serr;
                if (!ValidateTga(specBytes, out sw, out sh, out serr)) specBytes = null;
            }

            try
            {
                string dir = ResolveCarPaintDir(PaintDir(), targetCar);
                Directory.CreateDirectory(dir);
                string id = CustId();
                string dst = Path.Combine(dir, "car_" + id + ".tga");
                string specDst = "";
                string namedDst = "";
                string namedSpecDst = "";

                // For curated Pro Liveries, save a named copy (e.g. paddock_amg_petronas.tga + _spec.tga) so it appears
                // cleanly in LOCAL .TGA LIVERIES with a SPEC MAP badge, then copy directly to active car_<custId>.tga!
                if (chosen != null)
                {
                    string slug = BuildLiverySlug(chosen.Id);
                    namedDst = Path.Combine(dir, slug + ".tga");
                    WriteAtomic(namedDst, tgaBytes);
                    File.Copy(namedDst, dst, true);

                    if (specBytes != null)
                    {
                        namedSpecDst = Path.Combine(dir, slug + "_spec.tga");
                        specDst = Path.Combine(dir, "car_spec_" + id + ".tga");
                        WriteAtomic(namedSpecDst, specBytes);
                        File.Copy(namedSpecDst, specDst, true);
                    }
                }
                else
                {
                    WriteAtomic(dst, tgaBytes);
                    if (specBytes != null)
                    {
                        specDst = Path.Combine(dir, "car_spec_" + id + ".tga");
                        WriteAtomic(specDst, specBytes);
                    }
                }

                // Trigger iRacing live texture reload via IRSDK_BROADCASTMSG
                bool reloaded = fireReload ? ReloadTextures() : false;
                Log.W("liverypack: installed " + (chosen != null ? chosen.Id : tgaUrl) + " -> " + dst + (namedDst.Length > 0 ? " (copy: " + Path.GetFileName(namedDst) + ")" : "") + " (" + w + "x" + h + ", spec=" + (specDst.Length > 0) + ", reload=" + reloaded + ")");
                return DownloadResult(true, targetCar, dst, specDst, namedDst, namedSpecDst, chosen != null ? chosen.Id : "", w, h, reloaded, "Scheme installed");
            }
            catch (Exception ex)
            {
                return DownloadResult(false, targetCar, "", "", "", "", chosen != null ? chosen.Id : "", w, h, false, "Save failed: " + ex.Message);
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
        public static bool ReloadTextures()
        {
            return ReloadTextures(ActiveCarIdx());
        }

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
                bool ok1 = SendNotifyMessage(HWND_BROADCAST, bcastMsg, w, new IntPtr(Math.Max(0, carIdx)));
                // Also fire reload-all so showroom/garage textures refresh immediately
                IntPtr wAll = new IntPtr((int)((ushort)7));
                SendNotifyMessage(HWND_BROADCAST, bcastMsg, wAll, IntPtr.Zero);
                return ok1;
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
            req.UserAgent = "Paddock-LiveryPack/2.0";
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

        static string BuildLiverySlug(string id)
        {
            string clean = Regex.Replace((id ?? "pro").ToLowerInvariant(), @"[^a-z0-9]+", "_").Trim('_');
            if (clean.Length == 0) clean = "pro";
            return clean.StartsWith("paddock_", StringComparison.Ordinal) ? clean : ("paddock_" + clean);
        }

        static byte ClampByte(int v)
        {
            if (v < 0) return 0;
            if (v > 255) return 255;
            return (byte)v;
        }

        // Single-pass 1024x1024 uncompressed 24-bit TGA paint + spatially matched 1024x1024 iRacing _spec.tga generator.
        // iRacing spec-map channel mapping: R = metallic, G = roughness, B = clearcoat (stored BGR in 24-bit TGA).
        // Combines clean motorsport base coat, distinct pattern geometry (arrows/works/grello/martini/carbon/chrome),
        // diagonal racing stripes, and 2x2 twill carbon-fiber weave aerodynamic accents.
        static void SynthesizeProLiveryPair(int w, int h, ProLivery liv, out byte[] colorTga, out byte[] specTga)
        {
            byte br, bg, bb, ar, ag, ab, sr, sg, sb;
            ParseHex(liv.BaseHex, out br, out bg, out bb);
            ParseHex(liv.AccentHex, out ar, out ag, out ab);
            ParseHex(liv.StripeHex, out sr, out sg, out sb);

            string finish = (liv.Finish ?? "gloss").Trim().ToLowerInvariant();
            string pattern = (liv.Pattern ?? "works").Trim().ToLowerInvariant();
            int patCode = 0; // 0=works, 1=arrows, 2=grello, 3=martini, 4=carbon, 5=chrome
            if (pattern == "arrows") patCode = 1;
            else if (pattern == "grello") patCode = 2;
            else if (pattern == "martini") patCode = 3;
            else if (pattern == "carbon") patCode = 4;
            else if (pattern == "chrome") patCode = 5;

            // Base coat PBR spec channels: R=metallic, G=roughness, B=clearcoat
            byte baseMet = 24, baseRough = 20, baseClear = 235; // gloss default
            bool baseIsCarbon = false;
            bool baseIsMetallic = false;
            if (finish == "matte") { baseMet = 18; baseRough = 212; baseClear = 12; }
            else if (finish == "metallic") { baseMet = 195; baseRough = 46; baseClear = 218; baseIsMetallic = true; }
            else if (finish == "chrome") { baseMet = 242; baseRough = 14; baseClear = 240; baseIsMetallic = true; }
            else if (finish == "carbon") { baseMet = 52; baseRough = 108; baseClear = 155; baseIsCarbon = true; }
            else if (finish == "satin") { baseMet = 115; baseRough = 112; baseClear = 95; baseIsMetallic = true; }

            // Accent stripe PBR spec: high-contrast metallic sheen on matte/carbon cars so gold/teal accents pop!
            byte accMet = (finish == "matte" || finish == "carbon") ? (byte)225 : (byte)150;
            byte accRough = 26;
            byte accClear = 232;

            // Secondary stripe PBR spec: crisp factory enamel gloss
            byte strMet = 36;
            byte strRough = 22;
            byte strClear = 230;

            int totalBytes = 18 + w * h * 3;
            colorTga = new byte[totalBytes];
            specTga = new byte[totalBytes];
            WriteTgaHeader(colorTga, w, h);
            WriteTgaHeader(specTga, w, h);

            double invW = 1.0 / w;
            double invH = 1.0 / h;
            int p = 18;

            for (int y = 0; y < h; y++)
            {
                double ny = y * invH;
                int shadeY = (int)((0.5 - ny) * 14.0); // subtle vertical studio lighting gradient
                bool isLowerAero = ny > 0.875;
                bool isLowerTrim = ny > 0.867 && ny <= 0.875;
                bool isUpperAero = ny < 0.068;
                bool isUpperTrim = ny >= 0.068 && ny < 0.075;
                double waveY = (patCode == 5) ? (0.032 * Math.Sin(ny * 15.0)) : 0.0;
                int ty = (y >> 1) & 3;

                for (int x = 0; x < w; x++)
                {
                    double nx = x * invW;
                    double cx = nx - 0.5;
                    if (cx < 0.0) cx = -cx;

                    // 2x2 twill carbon-fiber weave pattern
                    int twill = (((x >> 1) & 3) + ty) & 3;
                    int carbonDelta = (twill < 2 ? 9 : -8) + (((x ^ y) & 1) == 0 ? 2 : -2);

                    // Zone classification: 0=base, 1=accent, 2=stripe, 3=carbon aero
                    int zone = 0;

                    if (isLowerAero || isUpperAero)
                    {
                        zone = 3;
                    }
                    else if (isLowerTrim || isUpperTrim)
                    {
                        zone = 1;
                    }
                    else if (patCode == 1)
                    {
                        // Silver Arrows: sweeping flank slash + Petronas pinstripe + twin center spine
                        double diag = nx * 0.70 + ny * 0.30;
                        double mirrorDiag = (1.0 - nx) * 0.70 + ny * 0.30;
                        if (cx < 0.011 || (cx > 0.018 && cx < 0.026)) zone = 1;
                        else if ((diag > 0.68 && diag < 0.75) || (mirrorDiag > 0.88 && mirrorDiag < 0.94)) zone = 2;
                        else if ((diag >= 0.665 && diag <= 0.68) || (diag >= 0.75 && diag < 0.768)) zone = 1;
                        else if (ny > 0.74 && diag > 0.84) zone = 3;
                    }
                    else if (patCode == 2)
                    {
                        // Grello / Rexy / Papaya: bold angular works chevrons & carbon speed shards
                        double chev = cx * 0.82 + ny * 0.45;
                        double diag = nx * 0.60 + ny * 0.40;
                        if (chev > 0.50 && chev < 0.59) zone = 1;
                        else if (chev >= 0.59 && chev < 0.615) zone = 2;
                        else if (diag > 0.78 && diag < 0.86) zone = 3;
                        else if (diag >= 0.765 && diag <= 0.78) zone = 1;
                        else if (cx < 0.018 && ny < 0.52) zone = 2;
                    }
                    else if (patCode == 3)
                    {
                        // Martini / Weissach / Heritage: classic twin longitudinal racing stripes + flank band
                        if (cx < 0.015) zone = 1;
                        else if (cx < 0.044) zone = 2;
                        else if (cx < 0.060) zone = 1;
                        else if (cx > 0.066 && cx < 0.074) zone = 2;
                        else if (ny > 0.46 && ny < 0.50) zone = 1;
                        else if (ny >= 0.50 && ny < 0.535) zone = 2;
                        else if (ny >= 0.535 && ny < 0.545) zone = 1;
                    }
                    else if (patCode == 4)
                    {
                        // Atelier Carbon & Gold / Winward: exposed twill carbon + gleaming metallic gold slashes
                        double diag = nx * 0.64 + ny * 0.36;
                        if (cx < 0.010 || (cx > 0.017 && cx < 0.024)) zone = 1;
                        else if (diag > 0.70 && diag < 0.745) zone = 2;
                        else if ((diag >= 0.685 && diag <= 0.70) || (diag >= 0.745 && diag < 0.765)) zone = 1;
                        else if (ny > 0.76 && cx > 0.30) zone = 3;
                    }
                    else if (patCode == 5)
                    {
                        // SunEnergy1 Chrome/Blue: liquid chrome + dynamic flame-angle sweeps
                        double diag = nx * 0.58 + ny * 0.42 + waveY;
                        if (diag > 0.62 && diag < 0.73) zone = 1;
                        else if (diag >= 0.73 && diag < 0.775) zone = 2;
                        else if (diag >= 0.605 && diag <= 0.62) zone = 2;
                        else if (cx < 0.016) zone = 1;
                        else if (ny > 0.78 && diag > 0.85) zone = 3;
                    }
                    else
                    {
                        // Works (WRT / Gazoo / Castrol / AF Corse / Paul Miller): tri-color factory motorsport diagonals
                        double diag = nx * 0.64 + ny * 0.36;
                        if (cx < 0.013) zone = 1;
                        else if (cx > 0.020 && cx < 0.044) zone = 2;
                        else if (diag > 0.67 && diag < 0.735) zone = 2;
                        else if (diag >= 0.735 && diag < 0.778) zone = 1;
                        else if (diag >= 0.656 && diag < 0.67) zone = 1;
                        else if (diag > 0.87) zone = 3;
                    }

                    byte r, g, b;
                    byte sm, srgh, scl;

                    if (zone == 3)
                    {
                        // Authentic 2x2 twill exposed carbon-fiber aero weave
                        int cBase = 24 + carbonDelta;
                        r = ClampByte(cBase);
                        g = ClampByte(cBase + 1);
                        b = ClampByte(cBase + 3);
                        sm = 52;
                        srgh = (byte)(twill < 2 ? 88 : 138);
                        scl = 155;
                    }
                    else if (zone == 1)
                    {
                        r = ClampByte(ar + (shadeY >> 1));
                        g = ClampByte(ag + (shadeY >> 1));
                        b = ClampByte(ab + (shadeY >> 1));
                        sm = accMet; srgh = accRough; scl = accClear;
                    }
                    else if (zone == 2)
                    {
                        r = ClampByte(sr + (shadeY >> 1));
                        g = ClampByte(sg + (shadeY >> 1));
                        b = ClampByte(sb + (shadeY >> 1));
                        sm = strMet; srgh = strRough; scl = strClear;
                    }
                    else
                    {
                        int delta = shadeY;
                        if (baseIsCarbon || patCode == 4)
                        {
                            delta += carbonDelta;
                            sm = baseIsCarbon ? (byte)52 : baseMet;
                            srgh = baseIsCarbon ? (byte)(twill < 2 ? 92 : 142) : baseRough;
                            scl = baseIsCarbon ? (byte)155 : baseClear;
                        }
                        else
                        {
                            if (baseIsMetallic && (((x * 13 + y * 29) & 15) == 0)) delta += 4;
                            sm = baseMet; srgh = baseRough; scl = baseClear;
                        }
                        r = ClampByte(br + delta);
                        g = ClampByte(bg + delta);
                        b = ClampByte(bb + delta);
                    }

                    // 24-bit TGA is BGR order
                    colorTga[p] = b;
                    colorTga[p + 1] = g;
                    colorTga[p + 2] = r;

                    // iRacing _spec.tga: R=metallic, G=roughness, B=clearcoat -> stored BGR
                    specTga[p] = scl;
                    specTga[p + 1] = srgh;
                    specTga[p + 2] = sm;
                    p += 3;
                }
            }
        }

        static void WriteTgaHeader(byte[] data, int w, int h)
        {
            data[2] = 2; // uncompressed true-color RGB
            data[12] = (byte)(w & 0xFF);
            data[13] = (byte)((w >> 8) & 0xFF);
            data[14] = (byte)(h & 0xFF);
            data[15] = (byte)((h >> 8) & 0xFF);
            data[16] = 24;
            data[17] = 0x20; // top-left origin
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

        static string DownloadResult(bool ok, string carPath, string tgaPath, string specPath, string namedPath, string namedSpecPath, string liveryId, int w, int h, bool reloaded, string msg)
        {
            return "{\"ok\":" + (ok ? "true" : "false")
                 + ",\"carPath\":" + Json_.S(carPath)
                 + ",\"liveryId\":" + Json_.S(liveryId)
                 + ",\"tgaPath\":" + Json_.S(tgaPath)
                 + ",\"specPath\":" + Json_.S(specPath)
                 + ",\"namedPath\":" + Json_.S(namedPath)
                 + ",\"namedSpecPath\":" + Json_.S(namedSpecPath)
                 + ",\"width\":" + w.ToString(Inv)
                 + ",\"height\":" + h.ToString(Inv)
                 + ",\"reloaded\":" + (reloaded ? "true" : "false")
                 + ",\"message\":" + Json_.S(msg) + "}";
        }
    }
}
