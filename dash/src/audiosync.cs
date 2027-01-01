// Auto-Audio Sync & Truthful Health Checks (dash\src\audiosync.cs):
// Eliminates "lying green" health checks and prevents CrewChief / iRacing spotter audio from going silent
// when switching headsets (AirPods Pro 2 <-> AirPods Max <-> Speakers).
//   - Windows Core Audio COM interop (< 2 ms) to read default & active playback endpoints
//   - CrewChief user.config NAUDIO_DEVICE_GUID_MESSAGES / _BACKGROUND inspection & atomic sync
//   - iRacing app.ini [Audio] dev*Default & dev*Id inspection & atomic sync (strictly blocked while sim runs)
//   - Real functional 6-gate Preflight (spotter_audio, iracing_audio, simhub_dv8, simucube, sensit, disk)
//   - In-memory 400 ms 880 Hz -> 1175 Hz dual-beep radio check WAV via System.Media.SoundPlayer
// C# 5 only (Windows' csc.exe).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Management;
using System.Media;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace IRDash
{
    static class AudioSync
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

        // ---- Windows Core Audio COM Interop (private to AudioSync to avoid collisions) ----
        [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
        class MMDevEnumCom { }

        [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMMDevEnumerator
        {
            [PreserveSig] int EnumAudioEndpoints(int dataFlow, int stateMask, out IMMDevCollection devices);
            [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDev device);
        }

        [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMMDevCollection
        {
            [PreserveSig] int GetCount(out int count);
            [PreserveSig] int Item(int index, out IMMDev device);
        }

        [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMMDev
        {
            [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
            [PreserveSig] int OpenPropertyStore(int access, out IPropStore props);
            [PreserveSig] int GetId(out IntPtr idPtr);
            [PreserveSig] int GetState(out int state);
        }

        [StructLayout(LayoutKind.Sequential)]
        struct PropKeyAudio { public Guid fmtid; public uint pid; }

        [StructLayout(LayoutKind.Sequential)]
        struct PropVarAudio { public ushort vt, r1, r2, r3; public IntPtr p, p2; }

        [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPropStore
        {
            [PreserveSig] int GetCount(out uint c);
            [PreserveSig] int GetAt(uint i, out PropKeyAudio k);
            [PreserveSig] int GetValue(ref PropKeyAudio key, out PropVarAudio v);
        }

        [DllImport("ole32.dll")]
        static extern int PropVariantClear(ref PropVarAudio v);

        const int ERender = 0;
        const int EConsole = 0;
        const int DeviceStateActive = 1;
        static readonly Guid PkeyFriendlyNameFmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0");
        const uint PkeyFriendlyNamePid = 14;

        // ---- Test seams (deterministic offline testing without touching live rig files) ----
        public static Func<string> TestDefaultId;
        public static Func<string> TestDefaultName;
        public static Func<HashSet<string>> TestActiveIds;
        public static string TestCrewChiefConfig;
        public static string TestAppIni;
        public static Func<bool> TestSimRunning;
        public static string TestSimHubLog;
        public static Func<DateTime> TestNow;
        public static Func<double> TestDiskFreeGb;
        public static Func<bool> TestSimucubeUsb;
        public static Func<string, bool> TestProcRunning;

        static readonly Regex GuidRx = new Regex(@"\{[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\}", RegexOptions.Compiled);
        static readonly Regex SimHubTsRx = new Regex(@"^\[(\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2})(?:[.,]\d+)?\]", RegexOptions.Compiled);
        static readonly Regex SimHubLicRx = new Regex(@"License status\s*:\s*([A-Za-z0-9 _-]+)", RegexOptions.Compiled | RegexOptions.IgnoreCase);

        static DateTime NowLocal { get { return TestNow != null ? TestNow() : DateTime.Now; } }

        public static string ExtractShortGuid(string id)
        {
            if (string.IsNullOrEmpty(id)) return "";
            MatchCollection ms = GuidRx.Matches(id);
            if (ms.Count == 0) return "";
            return ms[ms.Count - 1].Value.ToLowerInvariant();
        }

        static bool GuidsEqual(string a, string b)
        {
            string aa = (a ?? "").Trim();
            string bb = (b ?? "").Trim();
            if (aa.Length == 0 || bb.Length == 0) return false;
            if (string.Equals(aa, bb, StringComparison.OrdinalIgnoreCase)) return true;
            string ga = ExtractShortGuid(aa);
            string gb = ExtractShortGuid(bb);
            return ga.Length > 0 && gb.Length > 0 && string.Equals(ga, gb, StringComparison.OrdinalIgnoreCase);
        }

        static bool IsGuidInSet(string idOrGuid, HashSet<string> activeSet)
        {
            if (string.IsNullOrEmpty(idOrGuid) || activeSet == null || activeSet.Count == 0) return false;
            string norm = idOrGuid.Trim().ToLowerInvariant();
            if (activeSet.Contains(norm)) return true;
            string shortG = ExtractShortGuid(norm);
            if (shortG.Length == 0) return false;
            foreach (string item in activeSet)
            {
                if (string.Equals(item, norm, StringComparison.OrdinalIgnoreCase)) return true;
                if (string.Equals(ExtractShortGuid(item), shortG, StringComparison.OrdinalIgnoreCase)) return true;
            }
            return false;
        }

        static string ReadDevId(IMMDev dev)
        {
            IntPtr p = IntPtr.Zero;
            try
            {
                if (dev.GetId(out p) != 0 || p == IntPtr.Zero) return "";
                return Marshal.PtrToStringUni(p) ?? "";
            }
            catch { return ""; }
            finally { if (p != IntPtr.Zero) Marshal.FreeCoTaskMem(p); }
        }

        static string ReadFriendlyName(IMMDev dev)
        {
            IPropStore ps = null;
            try
            {
                if (dev.OpenPropertyStore(0, out ps) != 0 || ps == null) return "";
                PropKeyAudio k = new PropKeyAudio();
                k.fmtid = PkeyFriendlyNameFmtid;
                k.pid = PkeyFriendlyNamePid;
                PropVarAudio v;
                if (ps.GetValue(ref k, out v) != 0) return "";
                try
                {
                    return v.vt == 31 && v.p != IntPtr.Zero ? (Marshal.PtrToStringUni(v.p) ?? "") : "";
                }
                finally { PropVariantClear(ref v); }
            }
            catch { return ""; }
            finally { if (ps != null) { try { Marshal.ReleaseComObject(ps); } catch { } } }
        }

        public static bool GetDefaultPlaybackDevice(out string fullId, out string shortGuid, out string friendlyName)
        {
            fullId = ""; shortGuid = ""; friendlyName = "";
            if (TestDefaultId != null)
            {
                fullId = (TestDefaultId() ?? "").Trim();
                shortGuid = ExtractShortGuid(fullId);
                friendlyName = TestDefaultName != null ? (TestDefaultName() ?? "") : (fullId.Length > 0 ? "Test Playback Device" : "");
                return fullId.Length > 0;
            }
            IMMDevEnumerator en = null;
            IMMDev dev = null;
            try
            {
                en = (IMMDevEnumerator)new MMDevEnumCom();
                if (en.GetDefaultAudioEndpoint(ERender, EConsole, out dev) != 0 || dev == null) return false;
                fullId = ReadDevId(dev);
                shortGuid = ExtractShortGuid(fullId);
                friendlyName = ReadFriendlyName(dev);
                return fullId.Length > 0;
            }
            catch { return false; }
            finally
            {
                if (dev != null) { try { Marshal.ReleaseComObject(dev); } catch { } }
                if (en != null) { try { Marshal.ReleaseComObject(en); } catch { } }
            }
        }

        public static HashSet<string> GetActivePlaybackDeviceIds()
        {
            HashSet<string> set = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (TestActiveIds != null)
            {
                HashSet<string> src = TestActiveIds();
                if (src != null)
                {
                    foreach (string s in src)
                        if (!string.IsNullOrEmpty(s)) set.Add(s.Trim().ToLowerInvariant());
                }
                return set;
            }
            IMMDevEnumerator en = null;
            IMMDevCollection col = null;
            try
            {
                en = (IMMDevEnumerator)new MMDevEnumCom();
                if (en.EnumAudioEndpoints(ERender, DeviceStateActive, out col) != 0 || col == null) return set;
                int n;
                if (col.GetCount(out n) != 0 || n <= 0) return set;
                for (int i = 0; i < n; i++)
                {
                    IMMDev dev = null;
                    try
                    {
                        if (col.Item(i, out dev) != 0 || dev == null) continue;
                        string id = ReadDevId(dev);
                        if (!string.IsNullOrEmpty(id)) set.Add(id.Trim().ToLowerInvariant());
                    }
                    finally { if (dev != null) { try { Marshal.ReleaseComObject(dev); } catch { } } }
                }
            }
            catch { }
            finally
            {
                if (col != null) { try { Marshal.ReleaseComObject(col); } catch { } }
                if (en != null) { try { Marshal.ReleaseComObject(en); } catch { } }
            }
            return set;
        }

        // ---- Process & Hardware Helpers ----
        static bool IsSimRunningNow()
        {
            if (TestSimRunning != null) return TestSimRunning();
            return RigState.SimRunning || RigState.SessionOn;
        }

        static bool IsProcRunning(string name)
        {
            if (TestProcRunning != null) return TestProcRunning(name);
            try { return RigApps.UpCached(name, 2); }
            catch
            {
                try { return Proc.Running(name); }
                catch { return false; }
            }
        }

        static bool IsCrewChiefRunningNow()
        {
            if (TestProcRunning != null) return TestProcRunning("CrewChiefV4");
            // In offline unit tests using TestCrewChiefConfig without a process stub, do not let the live PC's CrewChief block temp-file tests.
            if (!string.IsNullOrEmpty(TestCrewChiefConfig)) return false;
            try
            {
                Process[] ps = Proc.ByName("CrewChiefV4");
                bool up = ps.Length > 0;
                foreach (Process p in ps) p.Dispose();
                return up;
            }
            catch { return false; }
        }

        static bool usbCached;
        static DateTime usbCachedAt = DateTime.MinValue;
        static readonly object usbGate = new object();

        public static bool IsSimucubeUsbPresent()
        {
            if (TestSimucubeUsb != null) return TestSimucubeUsb();
            lock (usbGate)
            {
                if ((DateTime.UtcNow - usbCachedAt).TotalSeconds < 15) return usbCached;
            }
            bool found = false;
            try
            {
                using (ManagementObjectSearcher q = new ManagementObjectSearcher("SELECT DeviceID FROM Win32_PnPEntity WHERE DeviceID LIKE 'USB\\\\VID_16D0%'"))
                {
                    foreach (ManagementBaseObject o in q.Get()) { found = true; break; }
                }
            }
            catch { found = false; }
            lock (usbGate) { usbCached = found; usbCachedAt = DateTime.UtcNow; }
            return found;
        }

        static double GetCDriveFreeGb()
        {
            if (TestDiskFreeGb != null) return TestDiskFreeGb();
            try
            {
                DriveInfo di = new DriveInfo("C:\\");
                if (!di.IsReady) return -1;
                return di.AvailableFreeSpace / 1073741824.0;
            }
            catch { return -1; }
        }

        // ---- File IO Helpers ----
        static string ReadShared(string path, Encoding enc)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (StreamReader r = new StreamReader(fs, enc))
                return r.ReadToEnd();
        }

        static void WriteAtomic(string path, string content, Encoding enc)
        {
            string dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir)) Directory.CreateDirectory(dir);
            string tmp = path + ".tmp." + Guid.NewGuid().ToString("N").Substring(0, 8);
            try
            {
                using (FileStream fs = new FileStream(tmp, FileMode.Create, FileAccess.Write, FileShare.None))
                using (StreamWriter sw = new StreamWriter(fs, enc))
                {
                    sw.Write(content);
                    sw.Flush();
                    fs.Flush(true);
                }
                if (File.Exists(path))
                {
                    try { File.Replace(tmp, path, null, true); }
                    catch
                    {
                        File.Copy(tmp, path, true);
                        try { File.Delete(tmp); } catch { }
                    }
                }
                else
                {
                    File.Move(tmp, path);
                }
            }
            finally
            {
                if (File.Exists(tmp)) { try { File.Delete(tmp); } catch { } }
            }
        }

        // ---- CrewChief user.config Locator, Inspector & Sync ----
        public static string FindCrewChiefConfig()
        {
            if (!string.IsNullOrEmpty(TestCrewChiefConfig)) return TestCrewChiefConfig;
            try
            {
                string rootDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Britton_IT_Ltd");
                if (!Directory.Exists(rootDir)) return null;
                string best = null;
                DateTime bestTime = DateTime.MinValue;
                foreach (string dir in Directory.GetDirectories(rootDir, "CrewChiefV4*"))
                {
                    string[] files;
                    try { files = Directory.GetFiles(dir, "user.config", SearchOption.AllDirectories); }
                    catch { continue; }
                    foreach (string f in files)
                    {
                        DateTime wt = File.GetLastWriteTimeUtc(f);
                        if (wt > bestTime) { bestTime = wt; best = f; }
                    }
                }
                return best;
            }
            catch { return null; }
        }

        static bool TryReadXmlSetting(string xml, string settingName, out string value)
        {
            value = "";
            if (string.IsNullOrEmpty(xml)) return false;
            string pat = "<setting\\s+name=\"" + Regex.Escape(settingName) + "\"[^>]*>\\s*(?:<value>([^<]*)</value>|<value\\s*/>)";
            Match m = Regex.Match(xml, pat, RegexOptions.Singleline | RegexOptions.IgnoreCase);
            if (!m.Success) return false;
            value = m.Groups[1].Success ? m.Groups[1].Value.Trim() : "";
            return true;
        }

        static string ReplaceXmlSetting(string xml, string settingName, string newValue, out bool changed)
        {
            bool didChange = false;
            string pat = "(<setting\\s+name=\"" + Regex.Escape(settingName) + "\"[^>]*>\\s*)(?:(<value>)([^<]*)(</value>)|<value\\s*/>)";
            string safeVal = (newValue ?? "").Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;");
            string result = Regex.Replace(xml, pat, delegate (Match m)
            {
                string oldVal = m.Groups[3].Success ? m.Groups[3].Value.Trim() : "";
                if (string.Equals(oldVal, newValue ?? "", StringComparison.OrdinalIgnoreCase)) return m.Value;
                didChange = true;
                return m.Groups[1].Value + "<value>" + safeVal + "</value>";
            }, RegexOptions.Singleline | RegexOptions.IgnoreCase);
            changed = didChange;
            return result;
        }

        public static bool InspectCrewChiefAudio(out string configuredGuid, out string defaultGuid, out bool isActive, out bool matchesDefault, out string reason)
        {
            configuredGuid = ""; defaultGuid = ""; isActive = false; matchesDefault = false; reason = "";
            string defFull, defShort, defName;
            GetDefaultPlaybackDevice(out defFull, out defShort, out defName);
            defaultGuid = defFull ?? "";
            HashSet<string> activeIds = GetActivePlaybackDeviceIds();

            string cfgPath = FindCrewChiefConfig();
            if (string.IsNullOrEmpty(cfgPath) || !File.Exists(cfgPath))
            {
                reason = "user.config not found";
                return false;
            }
            string xml;
            try { xml = ReadShared(cfgPath, Encoding.UTF8); }
            catch (Exception ex) { reason = "config unreadable: " + ex.Message; return false; }

            string val;
            if (!TryReadXmlSetting(xml, "NAUDIO_DEVICE_GUID_MESSAGES", out val))
            {
                // Setting absent means CrewChief uses Windows default device
                isActive = true;
                matchesDefault = true;
                reason = "ok";
                return true;
            }
            configuredGuid = val;
            if (string.IsNullOrEmpty(configuredGuid))
            {
                isActive = true;
                matchesDefault = true;
                reason = "ok";
                return true;
            }

            isActive = IsGuidInSet(configuredGuid, activeIds);
            matchesDefault = defaultGuid.Length > 0 && GuidsEqual(configuredGuid, defaultGuid);
            if (!isActive) { reason = "dead audio device"; return false; }
            if (!matchesDefault) { reason = "wrong headset"; return false; }
            reason = "ok";
            return true;
        }

        public static bool SyncCrewChiefAudio(out string detail)
        {
            detail = "";
            if (IsCrewChiefRunningNow())
            {
                detail = "refused: CrewChiefV4 is running";
                return false;
            }
            string cfgPath = FindCrewChiefConfig();
            if (string.IsNullOrEmpty(cfgPath) || !File.Exists(cfgPath))
            {
                detail = "user.config not found";
                return false;
            }
            string defFull, defShort, defName;
            if (!GetDefaultPlaybackDevice(out defFull, out defShort, out defName) || string.IsNullOrEmpty(defFull))
            {
                detail = "no active default playback device";
                return false;
            }

            string xml;
            try { xml = ReadShared(cfgPath, Encoding.UTF8); }
            catch (Exception ex) { detail = "read failed: " + ex.Message; return false; }

            bool c1, c2;
            string updated = ReplaceXmlSetting(xml, "NAUDIO_DEVICE_GUID_MESSAGES", defFull, out c1);
            updated = ReplaceXmlSetting(updated, "NAUDIO_DEVICE_GUID_BACKGROUND", defFull, out c2);
            if (!c1 && !c2)
            {
                detail = "already synced to " + (defName.Length > 0 ? defName : defFull);
                return true;
            }
            try
            {
                WriteAtomic(cfgPath, updated, new UTF8Encoding(false));
                string label = defName.Length > 0 ? defName : defFull;
                detail = "synced CrewChief to " + label;
                Log.W("audiosync: " + detail + " (" + defFull + ")");
                return true;
            }
            catch (Exception ex)
            {
                detail = "write failed: " + ex.Message;
                Log.W("audiosync: CrewChief write failed: " + ex.Message);
                return false;
            }
        }

        // ---- iRacing app.ini Audio Guard ----
        public static string FindAppIni()
        {
            if (!string.IsNullOrEmpty(TestAppIni)) return TestAppIni;
            string p1 = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), @"iRacing\app.ini");
            if (File.Exists(p1)) return p1;
            string p2 = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), @"OneDrive\Documents\iRacing\app.ini");
            if (File.Exists(p2)) return p2;
            return p1;
        }

        static Dictionary<string, string> ParseAudioSection(string text)
        {
            Dictionary<string, string> d = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            bool inAudio = false;
            foreach (string raw in (text ?? "").Split('\n'))
            {
                string l = raw.Trim();
                if (l.StartsWith("[", StringComparison.Ordinal))
                {
                    inAudio = string.Equals(l, "[Audio]", StringComparison.OrdinalIgnoreCase);
                    continue;
                }
                if (!inAudio || l.Length == 0 || l.StartsWith(";", StringComparison.Ordinal)) continue;
                int eq = l.IndexOf('=');
                if (eq <= 0) continue;
                string key = l.Substring(0, eq).Trim();
                string rest = l.Substring(eq + 1);
                int semi = rest.IndexOf(';');
                if (semi >= 0) rest = rest.Substring(0, semi);
                d[key] = rest.Trim();
            }
            return d;
        }

        static string GetIni(Dictionary<string, string> d, string key)
        {
            string v;
            return d != null && d.TryGetValue(key, out v) ? (v ?? "") : "";
        }

        public static bool InspectIracingAudio(out bool allDefault, out string badDetail)
        {
            allDefault = false; badDetail = "";
            string path = FindAppIni();
            if (string.IsNullOrEmpty(path) || !File.Exists(path))
            {
                badDetail = "app.ini not found";
                return false;
            }
            string text;
            try { text = ReadShared(path, Encoding.GetEncoding(28591)); }
            catch (Exception ex) { badDetail = "app.ini unreadable: " + ex.Message; return false; }

            Dictionary<string, string> au = ParseAudioSection(text);
            HashSet<string> activeIds = GetActivePlaybackDeviceIds();

            string[][] channels = {
                new[] { "Speaker", "devSpeakerDefault", "devSpeakerId" },
                new[] { "SPCC", "devSPCCDefault", "devSPCCId" },
                new[] { "VoiceChat", "devVoiceChatDefault", "devVoiceChatId" }
            };

            List<string> deadList = new List<string>();
            List<string> pinnedList = new List<string>();
            allDefault = true;

            for (int i = 0; i < channels.Length; i++)
            {
                string label = channels[i][0];
                string defVal = GetIni(au, channels[i][1]);
                string idVal = GetIni(au, channels[i][2]);
                bool isDef = defVal == "1";
                if (!isDef)
                {
                    allDefault = false;
                    if (!string.IsNullOrEmpty(idVal) && !IsGuidInSet(idVal, activeIds))
                        deadList.Add(label + " dead device");
                    else
                        pinnedList.Add(label + " pinned");
                }
            }

            if (deadList.Count > 0)
            {
                badDetail = string.Join(", ", deadList.ToArray());
                return false;
            }
            if (!allDefault)
            {
                badDetail = string.Join(", ", pinnedList.ToArray());
                return false;
            }
            badDetail = "ok";
            return true;
        }

        static string ReplaceIniLineValue(string line, string newValue)
        {
            int eq = line.IndexOf('=');
            if (eq < 0) return line;
            string lhs = line.Substring(0, eq + 1);
            string rhs = line.Substring(eq + 1);
            int semi = rhs.IndexOf(';');
            if (semi < 0) return lhs + newValue;
            string beforeSemi = rhs.Substring(0, semi);
            string comment = rhs.Substring(semi);
            // Preserve column padding before inline ';' comment where possible
            int padLen = beforeSemi.Length;
            int tabIdx = beforeSemi.LastIndexOf('\t');
            if (tabIdx >= 0)
            {
                string trailing = beforeSemi.Substring(tabIdx);
                int targetWidth = tabIdx;
                string padded = newValue.Length < targetWidth ? newValue.PadRight(targetWidth) : newValue;
                return lhs + padded + trailing + comment;
            }
            string sp = newValue.Length < padLen ? newValue.PadRight(padLen) : newValue + " ";
            return lhs + sp + comment;
        }

        public static bool SyncIracingAudio(out string detail)
        {
            detail = "";
            // Hard safety gate: NEVER write iRacing's app.ini while the sim is running!
            if (IsSimRunningNow())
            {
                detail = "refused: iRacing sim is running";
                Log.W("audiosync: SyncIracingAudio refused while sim is running");
                return false;
            }
            string path = FindAppIni();
            if (string.IsNullOrEmpty(path) || !File.Exists(path))
            {
                detail = "app.ini not found";
                return false;
            }
            string defFull, defShort, defName;
            GetDefaultPlaybackDevice(out defFull, out defShort, out defName);
            string upperGuid = string.IsNullOrEmpty(defShort) ? "" : defShort.ToUpperInvariant();

            string text;
            try { text = ReadShared(path, Encoding.GetEncoding(28591)); }
            catch (Exception ex) { detail = "read failed: " + ex.Message; return false; }

            Dictionary<string, string> updates = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            updates["devSpeakerDefault"] = "1";
            updates["devSPCCDefault"] = "1";
            updates["devVoiceChatDefault"] = "1";
            if (upperGuid.Length > 0)
            {
                updates["devSpeakerId"] = upperGuid;
                updates["devSPCCId"] = upperGuid;
                updates["devVoiceChatId"] = upperGuid;
            }

            string eol = text.IndexOf("\r\n", StringComparison.Ordinal) >= 0 ? "\r\n" : "\n";
            string[] lines = text.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None);
            bool inAudio = false;
            bool changed = false;
            for (int i = 0; i < lines.Length; i++)
            {
                string trimmed = lines[i].Trim();
                if (trimmed.StartsWith("[", StringComparison.Ordinal))
                {
                    inAudio = string.Equals(trimmed, "[Audio]", StringComparison.OrdinalIgnoreCase);
                    continue;
                }
                if (!inAudio || trimmed.Length == 0 || trimmed.StartsWith(";", StringComparison.Ordinal)) continue;
                int eq = lines[i].IndexOf('=');
                if (eq <= 0) continue;
                string key = lines[i].Substring(0, eq).Trim();
                string want;
                if (!updates.TryGetValue(key, out want)) continue;

                string cur = lines[i].Substring(eq + 1);
                int semi = cur.IndexOf(';');
                if (semi >= 0) cur = cur.Substring(0, semi);
                cur = cur.Trim();
                if (!string.Equals(cur, want, StringComparison.OrdinalIgnoreCase))
                {
                    lines[i] = ReplaceIniLineValue(lines[i], want);
                    changed = true;
                }
            }

            if (!changed)
            {
                detail = "app.ini audio already synced";
                return true;
            }

            try
            {
                WriteAtomic(path, string.Join(eol, lines), Encoding.GetEncoding(28591));
                string label = !string.IsNullOrEmpty(defName) ? defName : upperGuid;
                detail = "synced app.ini to default" + (label.Length > 0 ? " (" + label + ")" : "");
                Log.W("audiosync: " + detail);
                return true;
            }
            catch (Exception ex)
            {
                detail = "write failed: " + ex.Message;
                Log.W("audiosync: app.ini write failed: " + ex.Message);
                return false;
            }
        }

        // ---- SimHub Log Inspector (DV-8 COM10 / Pipe / Timeout in last 90 s + License) ----
        public static string FindSimHubLog()
        {
            if (!string.IsNullOrEmpty(TestSimHubLog)) return TestSimHubLog;
            string p1 = @"C:\Program Files (x86)\SimHub\Logs\SimHub.txt";
            if (File.Exists(p1)) return p1;
            string p2 = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"SimHub\Logs\SimHub.txt");
            if (File.Exists(p2)) return p2;
            return p1;
        }

        public static bool SimHubHasRecentUsbErrors(out string errWhy)
        {
            string lic;
            return InspectSimHubLog(out errWhy, out lic);
        }

        public static bool InspectSimHubLog(out string errWhy, out string license)
        {
            errWhy = "";
            license = "Unknown";
            string path = FindSimHubLog();
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return false;

            string headText = "";
            string tailText = "";
            try
            {
                using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                {
                    long len = fs.Length;
                    int headBytes = (int)Math.Min(len, 16384);
                    if (headBytes > 0)
                    {
                        byte[] hb = new byte[headBytes];
                        int hn = fs.Read(hb, 0, headBytes);
                        headText = Encoding.UTF8.GetString(hb, 0, hn);
                    }
                    long tailStart = Math.Max(0, len - 65536);
                    fs.Position = tailStart;
                    int tailBytes = (int)(len - tailStart);
                    if (tailBytes > 0)
                    {
                        byte[] tb = new byte[tailBytes];
                        int tn = fs.Read(tb, 0, tailBytes);
                        tailText = Encoding.UTF8.GetString(tb, 0, tn);
                    }
                }
            }
            catch { return false; }

            // License status (near startup at top of log, or in tail if short log)
            Match lm = SimHubLicRx.Match(headText);
            if (!lm.Success) lm = SimHubLicRx.Match(tailText);
            if (lm.Success)
            {
                string rawLic = lm.Groups[1].Value.Trim();
                if (rawLic.IndexOf("Free", StringComparison.OrdinalIgnoreCase) >= 0) license = "Free";
                else if (rawLic.IndexOf("Licens", StringComparison.OrdinalIgnoreCase) >= 0) license = "Licensed";
                else if (rawLic.Length > 0) license = rawLic;
            }

            // Recent COM10 / Pipe / Timeout errors in last 90 seconds
            DateTime now = NowLocal;
            string[] lines = tailText.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            DateTime lastTs = DateTime.MinValue;
            bool found = false;
            string latestWhy = "";

            for (int i = 0; i < lines.Length; i++)
            {
                string line = lines[i];
                Match tm = SimHubTsRx.Match(line);
                if (tm.Success)
                {
                    DateTime parsed;
                    if (DateTime.TryParseExact(tm.Groups[1].Value, "yyyy-MM-dd HH:mm:ss", Inv, DateTimeStyles.AssumeLocal, out parsed))
                        lastTs = parsed;
                }
                if (lastTs == DateTime.MinValue) continue;
                double ageSec = (now - lastTs).TotalSeconds;
                if (ageSec > 90.0 || ageSec < -10.0) continue;

                bool isCom10 = line.IndexOf("COM10", StringComparison.OrdinalIgnoreCase) >= 0;
                bool isPipe = line.IndexOf("PipeServer", StringComparison.OrdinalIgnoreCase) >= 0
                           || line.IndexOf("PipeBitmap", StringComparison.OrdinalIgnoreCase) >= 0
                           || (line.IndexOf("Pipe", StringComparison.OrdinalIgnoreCase) >= 0 && line.IndexOf("ERROR", StringComparison.OrdinalIgnoreCase) >= 0);
                bool isTimeout = line.IndexOf("Timeout", StringComparison.OrdinalIgnoreCase) >= 0
                              || line.IndexOf("semaphore timeout", StringComparison.OrdinalIgnoreCase) >= 0;
                bool isErrLine = line.IndexOf("ERROR", StringComparison.OrdinalIgnoreCase) >= 0
                              || line.IndexOf("Exception", StringComparison.OrdinalIgnoreCase) >= 0
                              || line.IndexOf("NoResponse", StringComparison.OrdinalIgnoreCase) >= 0
                              || line.IndexOf("connection lost", StringComparison.OrdinalIgnoreCase) >= 0;

                if (isCom10 && (isErrLine || isTimeout))
                {
                    found = true;
                    latestWhy = isTimeout ? "DV-8 COM10 timeout" : "DV-8 COM10 error";
                }
                else if (isPipe && isErrLine)
                {
                    found = true;
                    latestWhy = "SimHub pipe error";
                }
                else if (isTimeout && isErrLine)
                {
                    found = true;
                    latestWhy = "SimHub USB timeout";
                }
            }

            if (found) errWhy = latestWhy;
            return found;
        }

        // ---- 400 ms 880 Hz -> 1175 Hz Dual-Beep Radio Check WAV (in-memory, zero files) ----
        public static byte[] BuildRadioCheckWav()
        {
            const int sampleRate = 44100;
            const int halfSamples = (sampleRate * 200) / 1000;   // 200 ms per tone
            const int totalSamples = halfSamples * 2;            // 400 ms total
            const int fadeSamples = (sampleRate * 10) / 1000;    // 10 ms smooth ramp
            const int dataBytes = totalSamples * 2;              // 16-bit mono PCM

            using (MemoryStream ms = new MemoryStream(44 + dataBytes))
            using (BinaryWriter bw = new BinaryWriter(ms))
            {
                bw.Write(Encoding.ASCII.GetBytes("RIFF"));
                bw.Write(36 + dataBytes);
                bw.Write(Encoding.ASCII.GetBytes("WAVE"));
                bw.Write(Encoding.ASCII.GetBytes("fmt "));
                bw.Write(16);                // PCM chunk size
                bw.Write((short)1);          // PCM format
                bw.Write((short)1);          // Mono
                bw.Write(sampleRate);
                bw.Write(sampleRate * 2);    // Byte rate
                bw.Write((short)2);          // Block align
                bw.Write((short)16);         // Bits per sample
                bw.Write(Encoding.ASCII.GetBytes("data"));
                bw.Write(dataBytes);

                const double amp = 0.25 * 32767.0;
                for (int i = 0; i < totalSamples; i++)
                {
                    bool second = i >= halfSamples;
                    int localIdx = second ? (i - halfSamples) : i;
                    double freq = second ? 1175.0 : 880.0;
                    double env = 1.0;
                    if (localIdx < fadeSamples) env = (double)localIdx / fadeSamples;
                    else if (localIdx >= halfSamples - fadeSamples) env = (double)(halfSamples - localIdx) / fadeSamples;
                    double sample = Math.Sin(2.0 * Math.PI * freq * localIdx / sampleRate) * amp * env;
                    bw.Write((short)Math.Max(-32767, Math.Min(32767, (int)Math.Round(sample))));
                }
                bw.Flush();
                return ms.ToArray();
            }
        }

        public static void PlayRadioCheckTone()
        {
            Thread t = new Thread(delegate ()
            {
                try
                {
                    byte[] wav = BuildRadioCheckWav();
                    using (MemoryStream ms = new MemoryStream(wav))
                    using (SoundPlayer sp = new SoundPlayer(ms))
                    {
                        sp.PlaySync();
                    }
                }
                catch (Exception ex) { Log.W("audiosync: radio check tone: " + ex.Message); }
            });
            t.IsBackground = true;
            t.Name = "RadioCheckTone";
            t.Start();
        }

        // ---- 6-Gate Real Functional Preflight ----
        static void AppendGate(StringBuilder sb, string id, string name, string state, string detail, string extraJson)
        {
            sb.Append("{\"id\":").Append(Json_.S(id))
              .Append(",\"name\":").Append(Json_.S(name))
              .Append(",\"state\":").Append(Json_.S(state))
              .Append(",\"detail\":").Append(Json_.S(detail));
            if (!string.IsNullOrEmpty(extraJson)) sb.Append(',').Append(extraJson);
            sb.Append('}');
        }

        public static string PreflightJson()
        {
            string defFull, defShort, defName;
            GetDefaultPlaybackDevice(out defFull, out defShort, out defName);

            int failCount = 0, warnCount = 0;

            // 1. spotter_audio
            bool ccUp = IsProcRunning("CrewChiefV4");
            string ccGuid, ccDef, ccWhy; bool ccAct, ccMatch;
            bool ccAudioOk = InspectCrewChiefAudio(out ccGuid, out ccDef, out ccAct, out ccMatch, out ccWhy);
            string g1State, g1Detail;
            if (!ccUp) { g1State = "fail"; g1Detail = "CrewChief not running"; }
            else if (!ccAudioOk) { g1State = "fail"; g1Detail = ccWhy; }
            else { g1State = "ok"; g1Detail = "running · " + (defName.Length > 0 ? defName : "matched"); }
            if (g1State == "fail") failCount++; else if (g1State == "warn") warnCount++;

            // 2. iracing_audio
            bool irAllDef; string irBad;
            bool irOk = InspectIracingAudio(out irAllDef, out irBad);
            string g2State, g2Detail;
            if (irOk) { g2State = "ok"; g2Detail = "all channels default"; }
            else if (irBad.IndexOf("dead", StringComparison.OrdinalIgnoreCase) >= 0) { g2State = "fail"; g2Detail = irBad; }
            else { g2State = "warn"; g2Detail = irBad; }
            if (g2State == "fail") failCount++; else if (g2State == "warn") warnCount++;

            // 3. simhub_dv8
            bool shUp = IsProcRunning("SimHubWPF");
            string shErr, shLic;
            bool shHasErr = InspectSimHubLog(out shErr, out shLic);
            string g3State, g3Detail;
            if (!shUp) { g3State = "fail"; g3Detail = "SimHub not running"; }
            else if (shHasErr) { g3State = "fail"; g3Detail = shErr; }
            else { g3State = "ok"; g3Detail = "running · 0 USB errors"; }
            if (g3State == "fail") failCount++; else if (g3State == "warn") warnCount++;

            // 4. simucube
            bool scUp = IsProcRunning("sc-tuner");
            bool scUsb = IsSimucubeUsbPresent();
            string g4State, g4Detail;
            if (scUp && scUsb) { g4State = "ok"; g4Detail = "sc-tuner + USB VID_16D0"; }
            else if (!scUp && !scUsb) { g4State = "fail"; g4Detail = "sc-tuner down · USB missing"; }
            else if (!scUp) { g4State = "fail"; g4Detail = "sc-tuner not running"; }
            else { g4State = "fail"; g4Detail = "Simucube USB VID_16D0 missing"; }
            if (g4State == "fail") failCount++; else if (g4State == "warn") warnCount++;

            // 5. sensit
            bool snUp = IsProcRunning("cockpit_v2");
            string g5State = snUp ? "ok" : "fail";
            string g5Detail = snUp ? "running" : "cockpit_v2 not running";
            if (g5State == "fail") failCount++;

            // 6. disk
            double freeGb = GetCDriveFreeGb();
            string g6State, g6Detail;
            if (freeGb < 0) { g6State = "warn"; g6Detail = "C:\\ unreadable"; }
            else if (freeGb >= 120.0) { g6State = "ok"; g6Detail = Math.Floor(freeGb).ToString("0", Inv) + " GB free"; }
            else if (freeGb >= 80.0) { g6State = "warn"; g6Detail = Math.Floor(freeGb).ToString("0", Inv) + " GB free (< 120 GB)"; }
            else { g6State = "fail"; g6Detail = Math.Floor(freeGb).ToString("0", Inv) + " GB free (< 80 GB)"; }
            if (g6State == "fail") failCount++; else if (g6State == "warn") warnCount++;

            string overall = failCount > 0 ? "fail" : warnCount > 0 ? "warn" : "ok";

            StringBuilder sb = new StringBuilder("{");
            sb.Append("\"ok\":").Append(failCount == 0 ? "true" : "false")
              .Append(",\"status\":").Append(Json_.S(overall))
              .Append(",\"failCount\":").Append(failCount.ToString(Inv))
              .Append(",\"warnCount\":").Append(warnCount.ToString(Inv))
              .Append(",\"checkedAt\":").Append(Json_.S(NowLocal.ToString("yyyy-MM-dd'T'HH:mm:ss", Inv)))
              .Append(",\"defaultAudio\":{\"id\":").Append(Json_.S(defFull))
              .Append(",\"guid\":").Append(Json_.S(defShort))
              .Append(",\"name\":").Append(Json_.S(defName)).Append('}')
              .Append(",\"checks\":[");

            AppendGate(sb, "spotter_audio", "Spotter Audio", g1State, g1Detail,
                "\"running\":" + (ccUp ? "true" : "false") + ",\"configuredGuid\":" + Json_.S(ccGuid) + ",\"active\":" + (ccAct ? "true" : "false") + ",\"matchesDefault\":" + (ccMatch ? "true" : "false"));
            sb.Append(',');
            AppendGate(sb, "iracing_audio", "iRacing Audio", g2State, g2Detail,
                "\"allDefault\":" + (irAllDef ? "true" : "false"));
            sb.Append(',');
            AppendGate(sb, "simhub_dv8", "SimHub & DV-8", g3State, g3Detail,
                "\"running\":" + (shUp ? "true" : "false") + ",\"usbErrors\":" + (shHasErr ? "true" : "false") + ",\"license\":" + Json_.S(shLic));
            sb.Append(',');
            AppendGate(sb, "simucube", "Simucube", g4State, g4Detail,
                "\"running\":" + (scUp ? "true" : "false") + ",\"usbPresent\":" + (scUsb ? "true" : "false"));
            sb.Append(',');
            AppendGate(sb, "sensit", "SensitHaptics", g5State, g5Detail,
                "\"running\":" + (snUp ? "true" : "false"));
            sb.Append(',');
            AppendGate(sb, "disk", "Disk Space (C:)", g6State, g6Detail,
                "\"freeGb\":" + (freeGb < 0 ? "-1" : freeGb.ToString("0.0", Inv)));

            sb.Append("]}");
            return sb.ToString();
        }

        public static string RunPreflight(bool playTone)
        {
            string json = PreflightJson();
            if (playTone) PlayRadioCheckTone();
            return json;
        }

        // ---- /api/do Command Handler ----
        public static bool Handles(string cmd)
        {
            return string.Equals(cmd, "preflight", StringComparison.OrdinalIgnoreCase)
                || string.Equals(cmd, "audiosync", StringComparison.OrdinalIgnoreCase);
        }

        public static bool Do(string cmd, string arg)
        {
            if (string.Equals(cmd, "preflight", StringComparison.OrdinalIgnoreCase))
            {
                bool playTone = !string.Equals((arg ?? "").Trim(), "silent", StringComparison.OrdinalIgnoreCase);
                RunPreflight(playTone);
                return true;
            }
            if (string.Equals(cmd, "audiosync", StringComparison.OrdinalIgnoreCase))
            {
                string d1;
                if (!IsSimRunningNow()) SyncIracingAudio(out d1);

                string cfgGuid, defGuid, why; bool act, match;
                bool ccOk = InspectCrewChiefAudio(out cfgGuid, out defGuid, out act, out match, out why);
                if (!ccOk)
                {
                    if (!RigState.SessionOn)
                    {
                        if (IsCrewChiefRunningNow())
                        {
                            Log.W("audiosync: restarting CrewChief (" + why + ")");
                            SpotterGuard.RestartCrewChief("audiosync");
                        }
                        else
                        {
                            string d2;
                            SyncCrewChiefAudio(out d2);
                        }
                    }
                    else
                    {
                        Log.W("audiosync: CrewChief audio mismatch (" + why + ") - deferred while session is on");
                    }
                }
                return true;
            }
            return false;
        }
    }
}
