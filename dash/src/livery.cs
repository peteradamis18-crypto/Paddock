// iRacing Livery & Paint Garage (dash\src\livery.cs):
// Inspects Peter's active car Paint Shop colors (CarDesignStr), scans Documents\iRacing\paint\<carPath>\ for custom
// .tga and _spec.tga liveries, checks Trading Paints presence, and applies chosen .tga files to car_<custId>.tga
// with live Ctrl+R refresh when iRacing is running.
//   GET /api/liveries                      -> active car + Paint Shop colors + available .tga liveries
//   GET /api/do?c=livery&a=apply:<car>|<f> -> activates chosen .tga livery as car_<custId>.tga
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace IRDash
{
    static class Livery
    {
        static string paintDir = "";
        static string custId = "845527";

        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
        [DllImport("user32.dll")] static extern bool SendNotifyMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        static readonly IntPtr HWND_BROADCAST = new IntPtr(0xFFFF);

        public static bool Handles(string c) { return string.Equals(c, "livery", StringComparison.OrdinalIgnoreCase); }

        public static void Init()
        {
            string od = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), @"OneDrive\Documents\iRacing\paint");
            string docs = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), @"iRacing\paint");
            paintDir = Directory.Exists(od) ? od : docs;
        }

        static bool TradingPaintsInstalled()
        {
            string[] paths = {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Trading Paints\Trading Paints.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Trading Paints\Trading Paints.exe")
            };
            foreach (string p in paths) if (File.Exists(p)) return true;
            return false;
        }

        static string ActiveCarPath(out string carName, out string design, out string num)
        {
            carName = ""; design = ""; num = "";
            Frame f = Sdk.Latest;
            if (f.Connected && !string.IsNullOrEmpty(f.SessionYaml))
            {
                string me = TrackMaps.YamlValue(f.SessionYaml, "DriverCarIdx");
                string b = LapStore.DriverBlock(f.SessionYaml, me);
                if (b.Length > 0)
                {
                    string uid = TrackMaps.YamlValue(b, "UserID");
                    if (Regex.IsMatch(uid, @"^\d{3,10}$")) custId = uid;
                    carName = TrackMaps.YamlValue(b, "CarScreenName");
                    design = TrackMaps.YamlValue(b, "CarDesignStr");
                    num = TrackMaps.YamlValue(b, "CarNumber");
                    return TrackMaps.YamlValue(b, "CarPath");
                }
            }
            return "";
        }

        static bool SafeRelPath(string rel)
        {
            if (string.IsNullOrEmpty(rel)) return false;
            if (Path.IsPathRooted(rel) || rel.StartsWith("\\", StringComparison.Ordinal) || rel.IndexOf(':') >= 0) return false;
            if (rel.IndexOf("..", StringComparison.Ordinal) >= 0) return false;
            return Regex.IsMatch(rel, @"^[A-Za-z0-9 _\\.\-]+$");
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c) || string.IsNullOrEmpty(paintDir)) return false;
            a = (a ?? "").Trim();
            if (!a.StartsWith("apply:", StringComparison.OrdinalIgnoreCase)) return false;
            string[] parts = a.Substring(6).Split('|');
            if (parts.Length != 2) return false;
            string folder = parts[0].Trim().Replace('/', '\\').Trim('\\');
            string fileRel = parts[1].Trim().Replace('/', '\\').Trim('\\');
            if (!SafeRelPath(folder) || !SafeRelPath(fileRel) || !fileRel.EndsWith(".tga", StringComparison.OrdinalIgnoreCase)) return false;
            string rootFull = Path.GetFullPath(paintDir).TrimEnd('\\') + "\\";
            string dir = Path.Combine(paintDir, folder);
            if (!Directory.Exists(dir) && folder.IndexOf(' ') >= 0)
            {
                string alt = Path.Combine(paintDir, folder.Replace(' ', '\\'));
                if (Directory.Exists(alt)) dir = alt;
            }
            string src = Path.GetFullPath(Path.Combine(dir, fileRel));
            if (!src.StartsWith(rootFull, StringComparison.OrdinalIgnoreCase) || !File.Exists(src)) return false;
            dir = Path.GetDirectoryName(src);
            string file = Path.GetFileName(src);
            try
            {
                string dst = Path.Combine(dir, "car_" + custId + ".tga");
                if (!string.Equals(Path.GetFullPath(src), Path.GetFullPath(dst), StringComparison.OrdinalIgnoreCase))
                    File.Copy(src, dst, true);
                string specSrc = Path.Combine(dir, Path.GetFileNameWithoutExtension(file) + "_spec.tga");
                if (File.Exists(specSrc))
                    File.Copy(specSrc, Path.Combine(dir, "car_spec_" + custId + ".tga"), true);
                int carIdx = 0;
                Frame f = Sdk.Latest;
                if (f.Connected && !string.IsNullOrEmpty(f.SessionYaml))
                {
                    int parsed;
                    if (int.TryParse(TrackMaps.YamlValue(f.SessionYaml, "DriverCarIdx"), NumberStyles.Integer, CultureInfo.InvariantCulture, out parsed) && parsed >= 0)
                        carIdx = parsed;
                }
                uint msg = RegisterWindowMessage("IRSDK_BROADCASTMSG");
                if (msg != 0)
                    SendNotifyMessage(HWND_BROADCAST, msg, (IntPtr)(7 | (1 << 16)), (IntPtr)carIdx);
                Log.W("livery: applied " + file + " for " + folder + " (car_" + custId + ".tga, reload carIdx=" + carIdx + ")");
                return true;
            }
            catch (Exception ex) { Log.W("livery apply: " + ex.Message); return false; }
        }

        public static string Json()
        {
            string carName, design, num;
            string activePath = ActiveCarPath(out carName, out design, out num);
            int folderCount = 0, tgaCount = 0;
            List<string> activeFiles = new List<string>();
            List<string> installedJson = new List<string>();
            try
            {
                if (!string.IsNullOrEmpty(paintDir) && Directory.Exists(paintDir))
                {
                    string[] dirs = Directory.GetDirectories(paintDir);
                    folderCount = dirs.Length;
                    tgaCount = Directory.GetFiles(paintDir, "*.tga", SearchOption.AllDirectories).Length;
                    if (activePath.Length > 0)
                    {
                        string ad = Path.Combine(paintDir, activePath.Replace(' ', '\\'));
                        if (!Directory.Exists(ad)) ad = Path.Combine(paintDir, activePath.Replace(" ", ""));
                        if (Directory.Exists(ad))
                            foreach (string f in Directory.GetFiles(ad, "*.tga")) activeFiles.Add(Path.GetFileName(f));
                    }
                    List<string> allDirs = new List<string>();
                    try { allDirs.AddRange(Directory.GetDirectories(paintDir, "*", SearchOption.AllDirectories)); } catch { }
                    allDirs.Sort(StringComparer.OrdinalIgnoreCase);
                    foreach (string d in allDirs)
                    {
                        string[] tgas = Directory.GetFiles(d, "*.tga", SearchOption.TopDirectoryOnly);
                        if (tgas.Length == 0) continue;
                        string relDir = d.Substring(paintDir.Length).TrimStart('\\', '/');
                        StringBuilder isb = new StringBuilder("{\"path\":" + Json_.S(relDir) + ",\"files\":[");
                        for (int i = 0; i < tgas.Length; i++)
                        {
                            if (i > 0) isb.Append(',');
                            isb.Append(Json_.S(Path.GetFileName(tgas[i])));
                        }
                        isb.Append("]}");
                        installedJson.Add(isb.ToString());
                    }
                }
            }
            catch { }
            StringBuilder sb = new StringBuilder("{\"paintDir\":" + Json_.S(paintDir)
                + ",\"custId\":" + Json_.S(custId)
                + ",\"tradingPaints\":" + (TradingPaintsInstalled() ? "true" : "false")
                + ",\"folders\":" + folderCount.ToString(CultureInfo.InvariantCulture)
                + ",\"tgaCount\":" + tgaCount.ToString(CultureInfo.InvariantCulture)
                + ",\"installed\":[");
            for (int i = 0; i < installedJson.Count; i++) { if (i > 0) sb.Append(','); sb.Append(installedJson[i]); }
            sb.Append("],\"active\":{\"path\":" + Json_.S(activePath) + ",\"car\":" + Json_.S(carName) + ",\"num\":" + Json_.S(num) + ",\"design\":" + Json_.S(design) + ",\"files\":[");
            for (int i = 0; i < activeFiles.Count; i++) { if (i > 0) sb.Append(','); sb.Append(Json_.S(activeFiles[i])); }
            return sb.Append("]}}").ToString();
        }
    }
}
