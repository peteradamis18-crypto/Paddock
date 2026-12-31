// Wave 8: 60 fps NVENC Broadcast HUD Burn-In Engine (dash\src\hudburn.cs)
// Burns REAL 60 Hz .ibt telemetry (Speed, Gear, RPM, Throttle, Brake, Steer, Lap, LapTime, Live Delta)
// into exported MP4 race highlights and single-lap clips in both 16:9 widescreen (1920x1080) and
// 9:16 vertical Shorts (1080x1920) using RTX 4080 h264_nvenc (automatic libx264 CPU fallback).
//
// Commands (via /api/do):
//   c=hudburn&a=<raceId>|<startSec>|<durSec>|<layout>|<label>
//   c=hudburn&a=<raceId>|lap=<N>|layout=16x9
//   c=hudcancel
// Routes (wired in irdash.cs):
//   GET /api/hud               -> HudBurn.StatusJson()
//   GET /api/hud/video?file=.. -> HudBurn.ServeVideo(s, file, hdr)
//
// C# 5 only (Windows csc.exe). Zero fabricated telemetry: missing .ibt channels are omitted cleanly.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class HudBurn
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly DateTime Epoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        static readonly object gate = new object();

        public const double DefaultDurSec = 25.0;
        public const double MaxDurSec = 120.0;
        public const double MinDurSec = 3.0;
        public const int TargetFps = 60;

        static string rootDir = "";
        static string hudDir = "";

        // Live job status
        static string state = "idle"; // idle | running | done | error
        static int progressPct = 0;
        static string curRaceId = "";
        static string curLayout = "16x9";
        static string curLabel = "";
        static int curLap = 0;
        static string outFile = "";
        static string outPath = "";
        static long elapsedMs = 0;
        static double renderFps = 0;
        static string encoderUsed = "";
        static string errorMsg = "";

        static volatile bool cancelRequested = false;
        static Process activeProc = null;

        // ---------------- Public API ----------------

        public static void Init(string root)
        {
            rootDir = root ?? "";
            hudDir = ResolveHudDir(rootDir);
            try { if (!Directory.Exists(hudDir)) Directory.CreateDirectory(hudDir); }
            catch (Exception ex) { Log.W("hudburn: could not create " + hudDir + ": " + ex.Message); }
        }

        static string ResolveHudDir(string root)
        {
            try
            {
                if (Program.TestMode && !string.IsNullOrEmpty(root))
                    return Path.Combine(Path.Combine(root, "videos"), "HUD");
                string myVid = Environment.GetFolderPath(Environment.SpecialFolder.MyVideos);
                if (!string.IsNullOrEmpty(myVid))
                    return Path.Combine(Path.Combine(myVid, "Paddock"), "HUD");
            }
            catch { }
            if (!string.IsNullOrEmpty(root))
                return Path.Combine(Path.Combine(root, "vault"), "hud");
            return Path.Combine(Path.GetTempPath(), "paddock-hud");
        }

        static string EnsureHudDir()
        {
            if (string.IsNullOrEmpty(hudDir)) hudDir = ResolveHudDir(rootDir);
            try { if (!Directory.Exists(hudDir)) Directory.CreateDirectory(hudDir); } catch { }
            return hudDir;
        }

        public static bool Handles(string cmd)
        {
            return string.Equals(cmd, "hudburn", StringComparison.OrdinalIgnoreCase)
                || string.Equals(cmd, "hudcancel", StringComparison.OrdinalIgnoreCase);
        }

        public static bool Do(string cmd, string arg)
        {
            if (string.Equals(cmd, "hudcancel", StringComparison.OrdinalIgnoreCase))
            {
                CancelActive();
                return true;
            }
            if (!string.Equals(cmd, "hudburn", StringComparison.OrdinalIgnoreCase)) return false;

            if (Program.IsDriving || RigState.SessionOn)
            {
                lock (gate)
                {
                    if (state != "running") { state = "error"; errorMsg = "Not while driving"; }
                }
                return false;
            }

            BurnReq req = ParseRequest(arg);
            if (req == null || string.IsNullOrEmpty(req.RaceId))
            {
                lock (gate)
                {
                    if (state != "running") { state = "error"; errorMsg = "Missing raceId"; }
                }
                return false;
            }

            lock (gate)
            {
                if (state == "running") return false;
                state = "running";
                progressPct = 1;
                curRaceId = req.RaceId;
                curLayout = req.Layout;
                curLabel = req.Label;
                curLap = req.Lap;
                outFile = "";
                outPath = "";
                elapsedMs = 0;
                renderFps = 0;
                encoderUsed = "";
                errorMsg = "";
                cancelRequested = false;
            }

            Thread t = new Thread(delegate () { RunJob(req); });
            t.IsBackground = true;
            t.Priority = ThreadPriority.BelowNormal;
            t.Name = "hudburn-" + req.Layout;
            t.Start();
            return true;
        }

        static void CancelActive()
        {
            cancelRequested = true;
            Process p = null;
            lock (gate) { p = activeProc; }
            if (p != null)
            {
                try { if (!p.HasExited) p.Kill(); } catch { }
            }
            lock (gate)
            {
                if (state == "running")
                {
                    state = "idle";
                    progressPct = 0;
                    errorMsg = "Cancelled";
                }
            }
        }

        public static string StatusJson()
        {
            string st, rid, lay, lbl, ofile, opath, enc, err;
            int pct, lap;
            long elap;
            double fps;
            lock (gate)
            {
                st = state; pct = progressPct; rid = curRaceId; lay = curLayout; lbl = curLabel; lap = curLap;
                ofile = outFile; opath = outPath; elap = elapsedMs; fps = renderFps; enc = encoderUsed; err = errorMsg;
            }
            string url = !string.IsNullOrEmpty(ofile) ? ("/api/hud/video?file=" + Uri.EscapeDataString(ofile)) : "";
            StringBuilder sb = new StringBuilder(1024);
            sb.Append("{\"state\":").Append(Json_.S(st))
              .Append(",\"progressPct\":").Append(pct.ToString(Inv))
              .Append(",\"raceId\":").Append(Json_.S(rid))
              .Append(",\"layout\":").Append(Json_.S(lay))
              .Append(",\"label\":").Append(Json_.S(lbl))
              .Append(",\"lap\":").Append(lap.ToString(Inv))
              .Append(",\"outFile\":").Append(Json_.S(ofile))
              .Append(",\"outPath\":").Append(Json_.S(opath))
              .Append(",\"outUrl\":").Append(Json_.S(url))
              .Append(",\"elapsedMs\":").Append(elap.ToString(Inv))
              .Append(",\"fps\":").Append(fps.ToString("0.0", Inv))
              .Append(",\"encoder\":").Append(Json_.S(enc))
              .Append(",\"error\":").Append(Json_.S(err))
              .Append(",\"recent\":[");
            AppendRecentJson(sb);
            sb.Append("]}");
            return sb.ToString();
        }

        static void AppendRecentJson(StringBuilder sb)
        {
            try
            {
                string dir = EnsureHudDir();
                if (!Directory.Exists(dir)) return;
                List<FileInfo> files = new List<FileInfo>();
                foreach (string f in Directory.GetFiles(dir, "*.mp4"))
                {
                    if (f.EndsWith(".part.mp4", StringComparison.OrdinalIgnoreCase)) continue;
                    try
                    {
                        FileInfo fi = new FileInfo(f);
                        if (fi.Length > 1000) files.Add(fi);
                    }
                    catch { }
                }
                files.Sort(delegate (FileInfo a, FileInfo b) { return b.LastWriteTimeUtc.CompareTo(a.LastWriteTimeUtc); });
                int n = Math.Min(16, files.Count);
                for (int i = 0; i < n; i++)
                {
                    FileInfo fi = files[i];
                    if (i > 0) sb.Append(',');
                    string name = fi.Name;
                    string lay = name.IndexOf("9x16", StringComparison.OrdinalIgnoreCase) >= 0 ? "9x16" : "16x9";
                    long modMs = (long)(fi.LastWriteTimeUtc - Epoch).TotalMilliseconds;
                    double mb = fi.Length / 1048576.0;
                    sb.Append("{\"file\":").Append(Json_.S(name))
                      .Append(",\"url\":").Append(Json_.S("/api/hud/video?file=" + Uri.EscapeDataString(name)))
                      .Append(",\"sizeMb\":").Append(mb.ToString("0.0", Inv))
                      .Append(",\"layout\":").Append(Json_.S(lay))
                      .Append(",\"modifiedMs\":").Append(modMs.ToString(Inv))
                      .Append('}');
                }
            }
            catch { }
        }

        public static bool ServeVideo(NetworkStream s, string file, Dictionary<string, string> hdr)
        {
            string full = null;
            if (!string.IsNullOrEmpty(file)
                && file.Length <= 180
                && file.IndexOf("..", StringComparison.Ordinal) < 0
                && file.IndexOf('/') < 0
                && file.IndexOf('\\') < 0
                && Regex.IsMatch(file, @"^[A-Za-z0-9_.\-]+\.mp4$", RegexOptions.IgnoreCase))
            {
                try
                {
                    string dir = Path.GetFullPath(EnsureHudDir());
                    string cand = Path.GetFullPath(Path.Combine(dir, file));
                    if (cand.StartsWith(dir + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase) && File.Exists(cand))
                        full = cand;
                }
                catch { full = null; }
            }
            return Vault.ServeMp4(s, full, hdr);
        }

        // ---------------- Argument Parsing ----------------

        sealed class BurnReq
        {
            public string RaceId = "";
            public double StartSec = -1; // < 0 means auto
            public double DurSec = -1;   // <= 0 means auto
            public int Lap = 0;
            public string Layout = "16x9";
            public string Label = "";
        }

        static string NormalizeLayout(string s)
        {
            string v = (s ?? "").Trim().ToLowerInvariant();
            if (v == "9x16" || v == "9:16" || v == "vertical" || v == "short" || v == "shorts") return "9x16";
            return "16x9";
        }

        static BurnReq ParseRequest(string arg)
        {
            string raw = (arg ?? "").Trim();
            if (raw.Length == 0) return null;
            BurnReq r = new BurnReq();
            string[] parts = raw.Split('|');
            r.RaceId = (parts[0] ?? "").Trim();
            if (r.RaceId.Length == 0) return null;

            bool hasKv = false;
            for (int i = 1; i < parts.Length; i++)
            {
                if ((parts[i] ?? "").IndexOf('=') > 0) { hasKv = true; break; }
            }

            if (hasKv)
            {
                for (int i = 1; i < parts.Length; i++)
                {
                    string p = (parts[i] ?? "").Trim();
                    if (p.Length == 0) continue;
                    int eq = p.IndexOf('=');
                    if (eq <= 0)
                    {
                        if (string.Equals(p, "9x16", StringComparison.OrdinalIgnoreCase) || string.Equals(p, "9:16", StringComparison.OrdinalIgnoreCase) || string.Equals(p, "16x9", StringComparison.OrdinalIgnoreCase) || string.Equals(p, "16:9", StringComparison.OrdinalIgnoreCase))
                            r.Layout = NormalizeLayout(p);
                        continue;
                    }
                    string k = p.Substring(0, eq).Trim().ToLowerInvariant();
                    string v = p.Substring(eq + 1).Trim();
                    double dv; int iv;
                    if ((k == "lap" || k == "l") && int.TryParse(v, NumberStyles.Integer, Inv, out iv) && iv > 0) r.Lap = iv;
                    else if ((k == "start" || k == "startsec" || k == "from") && double.TryParse(v, NumberStyles.Float, Inv, out dv) && dv >= 0) r.StartSec = dv;
                    else if ((k == "dur" || k == "dursec" || k == "duration") && double.TryParse(v, NumberStyles.Float, Inv, out dv) && dv > 0) r.DurSec = dv;
                    else if (k == "layout" || k == "aspect" || k == "fmt") r.Layout = NormalizeLayout(v);
                    else if (k == "label" || k == "title") r.Label = v;
                }
            }
            else
            {
                // Positional: raceId|startSec|durSec|layout|label
                double dv;
                if (parts.Length >= 2 && double.TryParse((parts[1] ?? "").Trim(), NumberStyles.Float, Inv, out dv) && dv >= 0) r.StartSec = dv;
                if (parts.Length >= 3 && double.TryParse((parts[2] ?? "").Trim(), NumberStyles.Float, Inv, out dv) && dv > 0) r.DurSec = dv;
                if (parts.Length >= 4 && !string.IsNullOrEmpty((parts[3] ?? "").Trim())) r.Layout = NormalizeLayout(parts[3]);
                if (parts.Length >= 5) r.Label = (parts[4] ?? "").Trim();
            }

            if (r.Label.Length > 48) r.Label = r.Label.Substring(0, 48).Trim();
            return r;
        }

        // ---------------- Session, Video & .ibt Resolution ----------------

        sealed class SyncAnchor
        {
            public double VideoSec;
            public double IbtSessionTime;
            public int LapN;
        }

        sealed class ResolvedSource
        {
            public string Mp4Path = "";
            public string IbtPath = "";
            public string Track = "";
            public string Car = "";
            public double VideoDuration = 0;
            public double RecStartMs = 0;
            public double StartSec = 0;
            public double DurSec = DefaultDurSec;
            public int TargetLap = 0;
            public List<SyncAnchor> Anchors = new List<SyncAnchor>();
            public string Err = "";
        }

        static Dictionary<string, object> ParseJsonObj(string json)
        {
            try
            {
                JavaScriptSerializer js = new JavaScriptSerializer();
                js.MaxJsonLength = int.MaxValue;
                return js.DeserializeObject(json) as Dictionary<string, object>;
            }
            catch { return null; }
        }
        static object JGet(Dictionary<string, object> d, string k) { object o; return d != null && d.TryGetValue(k, out o) ? o : null; }
        static string JStr(object o) { return o == null ? "" : Convert.ToString(o, Inv); }
        static double JNum(object o) { double v; return o != null && double.TryParse(Convert.ToString(o, Inv), NumberStyles.Float, Inv, out v) ? v : double.NaN; }
        static int JInt(object o) { double v = JNum(o); return double.IsNaN(v) ? 0 : (int)Math.Round(v); }

        static string FindRecMp4ById(string recId)
        {
            if (string.IsNullOrEmpty(recId)) return "";
            RecSess rs = Recorder.LibFind(recId);
            if (rs != null && !string.IsNullOrEmpty(rs.File) && File.Exists(rs.File)) return rs.File;
            string vroot = Vault.Root ?? (string.IsNullOrEmpty(rootDir) ? "" : Path.Combine(rootDir, "vault"));
            if (!string.IsNullOrEmpty(vroot))
            {
                string a = Path.Combine(Path.Combine(vroot, "sessions"), recId + ".mp4");
                if (File.Exists(a)) return a;
                string b = Path.Combine(Path.Combine(vroot, "saved"), recId + ".mp4");
                if (File.Exists(b)) return b;
            }
            return "";
        }

        static RecSess FindRecSessById(string recId)
        {
            if (string.IsNullOrEmpty(recId)) return null;
            RecSess rs = Recorder.LibFind(recId);
            if (rs != null) return rs;
            string mp4 = FindRecMp4ById(recId);
            if (!string.IsNullOrEmpty(mp4))
            {
                string js = Path.ChangeExtension(mp4, ".json");
                if (File.Exists(js)) return Recorder.LibRead(js);
            }
            return null;
        }

        static string FindIbtForSession(RecSess rs, RaceInfo ri)
        {
            string dir = TrackMaps.TelemetryDir;
            if (string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return "";
            double startMs = rs != null && rs.StartMs > 0 ? rs.StartMs : (ri != null ? ri.StartMs : 0);
            double durSec = rs != null && rs.Duration > 0 ? rs.Duration : (ri != null ? ri.Sec : 0);
            double uid = rs != null ? rs.UniqueId : -1;
            if (startMs <= 0) return "";

            double endMs = startMs + Math.Max(60.0, durSec) * 1000.0;
            List<KeyValuePair<double, string>> cands = new List<KeyValuePair<double, string>>();
            foreach (string f in Directory.GetFiles(dir, "*.ibt"))
            {
                DateTime st = IbtFile.StartFromName(Path.GetFileName(f));
                if (st == DateTime.MinValue) continue;
                double tMs = (st - Epoch).TotalMilliseconds;
                if (tMs < startMs - 600000.0 || tMs > endMs + 120000.0) continue;
                cands.Add(new KeyValuePair<double, string>(Math.Abs(tMs - startMs), f));
            }
            cands.Sort(delegate (KeyValuePair<double, string> a, KeyValuePair<double, string> b) { return a.Key.CompareTo(b.Key); });

            string fallback = "";
            for (int i = 0; i < cands.Count; i++)
            {
                string f = cands[i].Value;
                try
                {
                    FileInfo fi = new FileInfo(f);
                    if (Career.OnlineOnly(fi)) continue;
                    if (fallback.Length == 0) fallback = f;
                    if (uid > 0)
                    {
                        using (IbtFile ibt = IbtFile.Open(f, true))
                        {
                            if (ibt != null && ibt.SessionUniqueID == (int)Math.Round(uid))
                                return f;
                        }
                    }
                    else
                    {
                        return f;
                    }
                }
                catch { }
            }
            return fallback;
        }

        static ResolvedSource ResolveSource(BurnReq req)
        {
            ResolvedSource res = new ResolvedSource();
            res.TargetLap = req.Lap;

            RecSess rs = FindRecSessById(req.RaceId);
            RaceInfo ri = SessionIndex.Get(req.RaceId);
            RecClip lapClip = null;
            Dictionary<int, double> sidecarOffsets = new Dictionary<int, double>();
            Dictionary<int, double> sidecarLapTimes = new Dictionary<int, double>();

            // Try resolving raceId directly as an .ibt / Vault review id if not found as a recorder session
            string directIbt = "";
            try { directIbt = Analysis.ReviewFile(req.RaceId) ?? ""; } catch { directIbt = ""; }

            if (rs != null && !string.IsNullOrEmpty(rs.File) && File.Exists(rs.File))
            {
                res.Mp4Path = rs.File;
                res.Track = rs.Track ?? "";
                res.Car = rs.Car ?? "";
                res.VideoDuration = rs.Duration;
                res.RecStartMs = rs.StartMs;
            }
            else if (ri != null && !string.IsNullOrEmpty(ri.File) && File.Exists(ri.File))
            {
                res.Mp4Path = ri.File;
                res.Track = ri.Track ?? "";
                res.Car = ri.Car ?? "";
                res.VideoDuration = ri.Sec;
                res.RecStartMs = ri.StartMs;
                if (rs == null && !string.IsNullOrEmpty(ri.Sidecar) && File.Exists(ri.Sidecar))
                    rs = Recorder.LibRead(ri.Sidecar);
            }

            // If raceId was a telemetry/review id (e.g. from DEBRIEF -> LAPS), ask Debrief.RecordingFor
            if (string.IsNullOrEmpty(res.Mp4Path))
            {
                string recJson = Debrief.RecordingFor(req.RaceId, req.Lap > 0 ? req.Lap.ToString(Inv) : "");
                Dictionary<string, object> rd = ParseJsonObj(recJson);
                if (rd != null)
                {
                    string recId = JStr(JGet(rd, "id"));
                    if (!string.IsNullOrEmpty(recId))
                    {
                        rs = FindRecSessById(recId);
                        if (rs != null && !string.IsNullOrEmpty(rs.File) && File.Exists(rs.File))
                        {
                            res.Mp4Path = rs.File;
                            res.Track = rs.Track ?? "";
                            res.Car = rs.Car ?? "";
                            res.VideoDuration = rs.Duration;
                            res.RecStartMs = rs.StartMs;
                        }
                        else
                        {
                            res.Mp4Path = FindRecMp4ById(recId);
                        }
                    }
                    object[] lapsArr = JGet(rd, "laps") as object[];
                    if (lapsArr != null)
                    {
                        for (int i = 0; i < lapsArr.Length; i++)
                        {
                            Dictionary<string, object> lo = lapsArr[i] as Dictionary<string, object>;
                            if (lo == null) continue;
                            int ln = JInt(JGet(lo, "n"));
                            double loff = JNum(JGet(lo, "offset"));
                            if (ln > 0 && !double.IsNaN(loff)) sidecarOffsets[ln] = loff;
                        }
                    }
                }
            }

            // Fallback for DEBRIEF single-lap export: check kept lap clip via Recorder.ClipForShare
            if (string.IsNullOrEmpty(res.Mp4Path) && req.Lap > 0 && !string.IsNullOrEmpty(directIbt))
            {
                try
                {
                    RecClip c = Recorder.ClipForShare(Path.GetFileName(directIbt) + ":" + req.Lap.ToString(Inv));
                    if (c != null && !string.IsNullOrEmpty(c.File) && File.Exists(c.File))
                    {
                        lapClip = c;
                        res.Mp4Path = c.File;
                        res.Track = c.Track ?? "";
                        res.Car = c.Car ?? "";
                        res.VideoDuration = c.Duration;
                        res.RecStartMs = c.ClipStartMs;
                    }
                }
                catch { }
            }

            if (string.IsNullOrEmpty(res.Mp4Path) || !File.Exists(res.Mp4Path))
            {
                res.Err = "Source MP4 recording not found for " + req.RaceId;
                return res;
            }

            // Populate sidecar lap offsets from RecSess
            if (rs != null && rs.LapRows != null)
            {
                for (int i = 0; i < rs.LapRows.Count; i++)
                {
                    double[] row = rs.LapRows[i];
                    if (row == null || row.Length < 3 || double.IsNaN(row[1])) continue;
                    int ln = (int)Math.Round(row[0]);
                    if (ln <= 0) continue;
                    sidecarOffsets[ln] = row[1];
                    if (!double.IsNaN(row[2]) && row[2] > 0) sidecarLapTimes[ln] = row[2];
                }
            }

            // Resolve .ibt telemetry file
            if (!string.IsNullOrEmpty(directIbt) && File.Exists(directIbt))
                res.IbtPath = directIbt;
            else
                res.IbtPath = FindIbtForSession(rs, ri);

            if (string.IsNullOrEmpty(res.IbtPath) || !File.Exists(res.IbtPath))
            {
                res.Err = "Matching .ibt telemetry file not found";
                return res;
            }

            // Build exact lap-anchored video <-> .ibt SessionTime alignment
            FileLaps fl = null;
            try { fl = LapStore.ForFile(res.IbtPath); } catch { fl = null; }
            if (fl != null)
            {
                if (string.IsNullOrEmpty(res.Car) && !string.IsNullOrEmpty(fl.Car)) res.Car = fl.Car;
                if (string.IsNullOrEmpty(res.Track) && !string.IsNullOrEmpty(fl.Track)) res.Track = fl.Track;

                int preferSess = rs != null && rs.SessionNum >= 0 ? rs.SessionNum : -1;
                foreach (KeyValuePair<int, double> kv in sidecarOffsets)
                {
                    LapRec lr = FindLapRec(fl, kv.Key, preferSess, sidecarLapTimes.ContainsKey(kv.Key) ? sidecarLapTimes[kv.Key] : 0);
                    if (lr != null)
                    {
                        SyncAnchor a = new SyncAnchor();
                        a.LapN = kv.Key;
                        a.VideoSec = kv.Value;
                        a.IbtSessionTime = lr.Start;
                        res.Anchors.Add(a);
                    }
                }
                if (lapClip != null)
                {
                    LapRec lr = FindLapRec(fl, lapClip.Lap, -1, lapClip.LapTime);
                    if (lr != null)
                    {
                        SyncAnchor a = new SyncAnchor();
                        a.LapN = lapClip.Lap;
                        a.VideoSec = lapClip.LapStartOffset;
                        a.IbtSessionTime = lr.Start;
                        res.Anchors.Add(a);
                    }
                }
                res.Anchors.Sort(delegate (SyncAnchor a, SyncAnchor b) { return a.VideoSec.CompareTo(b.VideoSec); });
            }

            // Compute exact startSec and durSec
            if (req.Lap > 0)
            {
                double lapOff = double.NaN;
                double lapDur = 0;
                if (lapClip != null)
                {
                    lapOff = lapClip.LapStartOffset;
                    lapDur = lapClip.LapTime;
                }
                else
                {
                    double offVal;
                    if (sidecarOffsets.TryGetValue(req.Lap, out offVal)) lapOff = offVal;
                    double tVal;
                    if (sidecarLapTimes.TryGetValue(req.Lap, out tVal)) lapDur = tVal;
                }
                if (lapDur <= 0 && fl != null)
                {
                    LapRec lr = FindLapRec(fl, req.Lap, rs != null ? rs.SessionNum : -1, 0);
                    if (lr != null && lr.Time > 0) lapDur = lr.Time;
                }
                if (double.IsNaN(lapOff))
                {
                    res.Err = "Lap " + req.Lap.ToString(Inv) + " has no video timestamp in this recording";
                    return res;
                }
                if (lapDur <= 1.0) lapDur = DefaultDurSec;

                double leadIn = 1.0;
                double leadOut = 1.0;
                res.StartSec = Math.Max(0, lapOff - leadIn);
                double wantDur = (lapOff - res.StartSec) + lapDur + leadOut;
                res.DurSec = Math.Max(MinDurSec, Math.Min(MaxDurSec, wantDur));
            }
            else
            {
                double start = req.StartSec;
                if (start < 0)
                {
                    // Auto-pick best lap start if available, else 0
                    start = 0;
                    if (ri != null && ri.BestLap > 0 && sidecarOffsets.ContainsKey(ri.BestLap))
                        start = Math.Max(0, sidecarOffsets[ri.BestLap] - 1.0);
                    else if (ri != null && ri.Markers != null)
                    {
                        for (int i = 0; i < ri.Markers.Count; i++)
                        {
                            if (ri.Markers[i] != null && string.Equals(ri.Markers[i].Kind, "best", StringComparison.OrdinalIgnoreCase))
                            {
                                start = Math.Max(0, ri.Markers[i].Sec - 2.0);
                                break;
                            }
                        }
                    }
                }
                double dur = req.DurSec > 0 ? req.DurSec : DefaultDurSec;
                dur = Math.Max(MinDurSec, Math.Min(MaxDurSec, dur));
                res.StartSec = Math.Max(0, start);
                res.DurSec = dur;
            }

            if (res.VideoDuration > 2.0)
            {
                if (res.StartSec >= res.VideoDuration - 1.5)
                    res.StartSec = Math.Max(0, res.VideoDuration - Math.Min(res.DurSec, res.VideoDuration));
                double avail = res.VideoDuration - res.StartSec;
                if (avail > 1.0 && res.DurSec > avail)
                    res.DurSec = Math.Max(MinDurSec, avail);
            }

            return res;
        }

        static LapRec FindLapRec(FileLaps fl, int lapN, int preferSess, double expectedTime)
        {
            if (fl == null || fl.Laps == null) return null;
            LapRec best = null;
            double bestScore = double.MaxValue;
            for (int i = 0; i < fl.Laps.Count; i++)
            {
                LapRec l = fl.Laps[i];
                if (l == null || l.N != lapN) continue;
                double sc = 0;
                if (preferSess >= 0 && l.SessionNum >= 0 && l.SessionNum != preferSess) sc += 1000.0;
                if (expectedTime > 0 && l.Time > 0) sc += Math.Abs(l.Time - expectedTime);
                if (!l.Counted) sc += 5.0;
                if (best == null || sc < bestScore) { best = l; bestScore = sc; }
            }
            return best;
        }

        // ---------------- 60 Hz .ibt Telemetry Extraction ----------------

        sealed class HudSample
        {
            public double SessionTime;
            public int Lap;
            public double LapDistPct;
            public double Speed;       // already converted to mph or km/h
            public int Gear;
            public double Throttle;    // 0..1
            public double Brake;       // 0..1
            public double SteerDeg;    // degrees (positive = left, negative = right)
            public double Rpm;
            public double LapTime;     // seconds
            public double Delta;       // seconds (NaN if unavailable at this instant)
        }

        sealed class TelemetryTrack
        {
            public HudSample[] Samples;
            public bool Imperial = true;
            public string SpeedUnit = "MPH";
            public string Car = "";
            public string Track = "";
            public bool HasSpeed, HasGear, HasThrottle, HasBrake, HasSteer, HasRpm, HasLap, HasLapTime, HasDelta;
            public double RpmIdle = 1200, RpmFirst = 6000, RpmLast = 7800, RpmRedline = 8200;
            public double FirstSessionTime = 0;
            public double IbtStartMs = 0;
        }

        static double MapVideoToIbtTime(ResolvedSource src, TelemetryTrack tel, double videoSec)
        {
            if (src.Anchors.Count > 0)
            {
                SyncAnchor pick = null;
                if (src.TargetLap > 0)
                {
                    for (int i = 0; i < src.Anchors.Count; i++)
                        if (src.Anchors[i].LapN == src.TargetLap) { pick = src.Anchors[i]; break; }
                }
                if (pick == null)
                {
                    for (int i = 0; i < src.Anchors.Count; i++)
                    {
                        if (src.Anchors[i].VideoSec <= videoSec + 0.05) pick = src.Anchors[i];
                        else break;
                    }
                    if (pick == null) pick = src.Anchors[0];
                }
                return pick.IbtSessionTime + (videoSec - pick.VideoSec);
            }
            if (src.RecStartMs > 0 && tel.IbtStartMs > 0)
                return tel.FirstSessionTime + ((src.RecStartMs - tel.IbtStartMs) / 1000.0) + videoSec;
            return tel.FirstSessionTime + videoSec;
        }

        static double YamlDouble(IbtFile ibt, string key, double defVal)
        {
            string s = ibt.YamlValue(key);
            double v;
            return !string.IsNullOrEmpty(s) && double.TryParse(s, NumberStyles.Float, Inv, out v) && v > 0 ? v : defVal;
        }

        static long FindRecordBySessionTime(IbtFile ibt, VarDef vSt, double targetSt, byte[] oneRec)
        {
            if (ibt.Records <= 1) return 0;
            long lo = 0, hi = ibt.Records - 1;
            while (lo < hi)
            {
                long mid = lo + ((hi - lo) >> 1);
                if (ibt.ReadRecords(mid, 1, oneRec) < 1) break;
                double st = IbtFile.At(oneRec, 0, vSt);
                if (st < targetSt) lo = mid + 1;
                else hi = mid;
            }
            return lo;
        }

        static double[] BuildBestLapDistTable(IbtFile ibt, FileLaps fl, VarDef vSt, VarDef vPct)
        {
            if (fl == null || vSt == null || vPct == null) return null;
            LapRec best = fl.BestLap;
            if (best == null || best.EndRecord <= best.StartRecord + 30) return null;
            long count = best.EndRecord - best.StartRecord;
            if (count > 36000) count = 36000;
            double[][] ch = ibt.Channels(new string[] { "SessionTime", "LapDistPct" }, best.StartRecord, count);
            double[] st = ch[0], pct = ch[1];
            if (st == null || pct == null || st.Length < 30) return null;

            const int Bins = 1000;
            double[] tbl = new double[Bins + 1];
            for (int i = 0; i <= Bins; i++) tbl[i] = double.NaN;

            double t0 = best.Start > 0 ? best.Start : st[0];
            for (int i = 0; i < st.Length; i++)
            {
                double p = pct[i];
                if (p < 0 || p > 1.0) continue;
                int b = (int)Math.Round(p * Bins);
                if (b < 0) b = 0; if (b > Bins) b = Bins;
                double dt = st[i] - t0;
                if (dt >= 0 && dt <= best.Time + 2.0 && (double.IsNaN(tbl[b]) || dt < tbl[b]))
                    tbl[b] = dt;
            }
            tbl[0] = 0;
            tbl[Bins] = best.Time > 0 ? best.Time : (st[st.Length - 1] - t0);
            // Linearly fill sparse bins
            int lastValid = 0;
            for (int i = 1; i <= Bins; i++)
            {
                if (!double.IsNaN(tbl[i]))
                {
                    if (i > lastValid + 1)
                    {
                        double v0 = tbl[lastValid], v1 = tbl[i];
                        int span = i - lastValid;
                        for (int k = 1; k < span; k++)
                            tbl[lastValid + k] = v0 + (v1 - v0) * ((double)k / span);
                    }
                    lastValid = i;
                }
            }
            return tbl;
        }

        static TelemetryTrack ExtractTelemetry(ResolvedSource src, out string err)
        {
            err = "";
            TelemetryTrack tel = new TelemetryTrack();
            tel.Imperial = DisplayUnits.Imperial;
            tel.SpeedUnit = tel.Imperial ? "MPH" : "KM/H";
            double speedMul = tel.Imperial ? 2.23693629 : 3.6;

            using (IbtFile ibt = IbtFile.Open(src.IbtPath, true))
            {
                if (ibt == null || ibt.Records < 10)
                {
                    err = "Telemetry .ibt file is unreadable or empty";
                    return null;
                }
                VarDef vSt = ibt.Var("SessionTime");
                if (vSt == null)
                {
                    err = "Telemetry .ibt missing SessionTime channel";
                    return null;
                }

                tel.Car = !string.IsNullOrEmpty(src.Car) ? src.Car : LapStore.CarOf(ibt.Yaml);
                tel.Track = !string.IsNullOrEmpty(src.Track) ? src.Track : ibt.YamlValue("TrackDisplayName");
                DateTime startUtc = ibt.StartUtc;
                tel.IbtStartMs = startUtc != DateTime.MinValue ? (startUtc - Epoch).TotalMilliseconds : 0;

                byte[] oneRec = new byte[ibt.BufLen];
                if (ibt.ReadRecords(0, 1, oneRec) >= 1)
                    tel.FirstSessionTime = IbtFile.At(oneRec, 0, vSt);

                double stStart = MapVideoToIbtTime(src, tel, src.StartSec);
                double stEnd = MapVideoToIbtTime(src, tel, src.StartSec + src.DurSec);

                long recA = FindRecordBySessionTime(ibt, vSt, stStart - 2.5, oneRec);
                long recB = FindRecordBySessionTime(ibt, vSt, stEnd + 2.5, oneRec);
                if (recA > 60) recA -= 60; else recA = 0;
                recB = Math.Min(ibt.Records, recB + 120);
                long count = Math.Max(0, recB - recA);
                if (count < 10)
                {
                    // Clamp to available telemetry span if timestamps drifted slightly
                    recA = 0;
                    count = Math.Min(ibt.Records, (long)Math.Ceiling((src.DurSec + 10.0) * ibt.Tick));
                }
                if (count > 30000) count = 30000;

                VarDef vLap = ibt.Var("Lap");
                VarDef vPct = ibt.Var("LapDistPct");
                VarDef vSpd = ibt.Var("Speed");
                VarDef vGear = ibt.Var("Gear");
                VarDef vThr = ibt.Var("Throttle");
                VarDef vBrk = ibt.Var("Brake");
                VarDef vSteer = ibt.Var("SteeringWheelAngle");
                VarDef vRpm = ibt.Var("RPM");
                VarDef vLapT = ibt.Var("LapCurrentLapTime");
                VarDef vDelta = ibt.Var("LapDeltaToSessionBestLap");
                VarDef vDeltaOk = ibt.Var("LapDeltaToSessionBestLap_OK");

                tel.HasLap = vLap != null;
                tel.HasSpeed = vSpd != null;
                tel.HasGear = vGear != null;
                tel.HasThrottle = vThr != null;
                tel.HasBrake = vBrk != null;
                tel.HasSteer = vSteer != null;
                tel.HasRpm = vRpm != null;
                tel.HasLapTime = vLapT != null || vLap != null;

                FileLaps fl = null;
                try { fl = LapStore.ForFile(src.IbtPath); } catch { fl = null; }
                double[] bestDistTbl = BuildBestLapDistTable(ibt, fl, vSt, vPct);
                Dictionary<int, double> lapStartSt = new Dictionary<int, double>();
                if (fl != null && fl.Laps != null)
                {
                    for (int i = 0; i < fl.Laps.Count; i++)
                    {
                        LapRec lr = fl.Laps[i];
                        if (lr != null && lr.N > 0 && !lapStartSt.ContainsKey(lr.N))
                            lapStartSt[lr.N] = lr.Start;
                    }
                }

                // Read shift-light / redline RPM from YAML
                tel.RpmIdle = YamlDouble(ibt, "DriverCarIdleRPM", 1200);
                tel.RpmRedline = YamlDouble(ibt, "DriverCarRedLine", 0);
                tel.RpmLast = YamlDouble(ibt, "DriverCarSLLastRPM", 0);
                tel.RpmFirst = YamlDouble(ibt, "DriverCarSLFirstRPM", 0);
                double blinkRpm = YamlDouble(ibt, "DriverCarSLBlinkRPM", 0);
                if (tel.RpmRedline <= 0) tel.RpmRedline = blinkRpm > 0 ? blinkRpm : tel.RpmLast;

                string[] chNames = new string[] {
                    "SessionTime", "Lap", "LapDistPct", "Speed", "Gear",
                    "Throttle", "Brake", "SteeringWheelAngle", "RPM",
                    "LapCurrentLapTime", "LapDeltaToSessionBestLap", "LapDeltaToSessionBestLap_OK"
                };
                double[][] cols = ibt.Channels(chNames, recA, count);
                double[] cSt = cols[0];
                if (cSt == null || cSt.Length < 5)
                {
                    err = "No telemetry samples in selected window";
                    return null;
                }

                int n = cSt.Length;
                List<HudSample> list = new List<HudSample>(n);
                double maxObsRpm = 0;
                bool anyDelta = false;
                const double RadToDeg = 180.0 / Math.PI;

                for (int i = 0; i < n; i++)
                {
                    double st = cSt[i];
                    if (list.Count > 0 && st <= list[list.Count - 1].SessionTime + 1e-6) continue;
                    HudSample s = new HudSample();
                    s.SessionTime = st;
                    s.Lap = cols[1] != null ? (int)Math.Round(cols[1][i]) : 0;
                    s.LapDistPct = cols[2] != null ? cols[2][i] : double.NaN;
                    s.Speed = cols[3] != null ? Math.Max(0, cols[3][i] * speedMul) : double.NaN;
                    s.Gear = cols[4] != null ? (int)Math.Round(cols[4][i]) : 0;
                    s.Throttle = cols[5] != null ? Clamp01(cols[5][i]) : double.NaN;
                    s.Brake = cols[6] != null ? Clamp01(cols[6][i]) : double.NaN;
                    s.SteerDeg = cols[7] != null ? cols[7][i] * RadToDeg : double.NaN;
                    s.Rpm = cols[8] != null ? Math.Max(0, cols[8][i]) : double.NaN;
                    if (!double.IsNaN(s.Rpm) && s.Rpm > maxObsRpm) maxObsRpm = s.Rpm;

                    double lt = cols[9] != null ? cols[9][i] : -1;
                    if (lt <= 0 && s.Lap > 0 && lapStartSt.ContainsKey(s.Lap))
                    {
                        double computed = st - lapStartSt[s.Lap];
                        if (computed >= 0 && computed < 600) lt = computed;
                    }
                    s.LapTime = lt >= 0 ? lt : double.NaN;

                    // Real delta: prefer iRacing's live channel when OK, else exact distance-based delta vs session best clean lap
                    double dlt = double.NaN;
                    if (cols[10] != null)
                    {
                        bool ok = cols[11] == null || cols[11][i] > 0.5;
                        double rawD = cols[10][i];
                        if (ok && Math.Abs(rawD) < 60.0 && (cols[11] != null || Math.Abs(rawD) > 1e-5))
                            dlt = rawD;
                    }
                    if (double.IsNaN(dlt) && bestDistTbl != null && !double.IsNaN(s.LapTime) && !double.IsNaN(s.LapDistPct) && s.LapDistPct >= 0.005 && s.LapDistPct <= 0.995)
                    {
                        double idxF = s.LapDistPct * 1000.0;
                        int i0 = (int)Math.Floor(idxF);
                        int i1 = Math.Min(1000, i0 + 1);
                        double frac = idxF - i0;
                        double refT = bestDistTbl[i0] + (bestDistTbl[i1] - bestDistTbl[i0]) * frac;
                        if (!double.IsNaN(refT))
                        {
                            double cd = s.LapTime - refT;
                            if (Math.Abs(cd) < 45.0) dlt = cd;
                        }
                    }
                    s.Delta = dlt;
                    if (!double.IsNaN(dlt)) anyDelta = true;
                    list.Add(s);
                }

                if (tel.RpmRedline <= 0) tel.RpmRedline = maxObsRpm > 1000 ? maxObsRpm * 1.03 : 8000;
                if (tel.RpmLast <= 0 || tel.RpmLast > tel.RpmRedline) tel.RpmLast = tel.RpmRedline * 0.95;
                if (tel.RpmFirst <= 0 || tel.RpmFirst >= tel.RpmLast) tel.RpmFirst = tel.RpmRedline * 0.72;
                tel.HasDelta = anyDelta;
                tel.Samples = list.ToArray();
            }

            if (tel.Samples == null || tel.Samples.Length < 2)
            {
                err = "Insufficient telemetry samples for HUD overlay";
                return null;
            }
            return tel;
        }

        static double Clamp01(double v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

        static void SampleAt(HudSample[] arr, double sessionTime, ref int cursor, HudSample dst)
        {
            int n = arr.Length;
            if (sessionTime <= arr[0].SessionTime) { CopySample(arr[0], dst); return; }
            if (sessionTime >= arr[n - 1].SessionTime) { CopySample(arr[n - 1], dst); return; }
            if (cursor < 0 || cursor >= n - 1 || arr[cursor].SessionTime > sessionTime) cursor = 0;
            while (cursor + 1 < n - 1 && arr[cursor + 1].SessionTime < sessionTime) cursor++;

            HudSample a = arr[cursor];
            HudSample b = arr[cursor + 1];
            double span = b.SessionTime - a.SessionTime;
            double f = span > 1e-6 ? Clamp01((sessionTime - a.SessionTime) / span) : 0;

            dst.SessionTime = sessionTime;
            dst.Lap = f < 0.5 ? a.Lap : b.Lap;
            dst.Gear = f < 0.5 ? a.Gear : b.Gear;
            dst.LapDistPct = LerpNum(a.LapDistPct, b.LapDistPct, f);
            dst.Speed = LerpNum(a.Speed, b.Speed, f);
            dst.Throttle = LerpNum(a.Throttle, b.Throttle, f);
            dst.Brake = LerpNum(a.Brake, b.Brake, f);
            dst.SteerDeg = LerpNum(a.SteerDeg, b.SteerDeg, f);
            dst.Rpm = LerpNum(a.Rpm, b.Rpm, f);
            // Do not interpolate across a lap-time reset at start/finish
            dst.LapTime = (!double.IsNaN(a.LapTime) && !double.IsNaN(b.LapTime) && b.LapTime >= a.LapTime - 0.5)
                ? (a.LapTime + (b.LapTime - a.LapTime) * f) : (f < 0.5 ? a.LapTime : b.LapTime);
            dst.Delta = (!double.IsNaN(a.Delta) && !double.IsNaN(b.Delta) && Math.Abs(b.Delta - a.Delta) < 2.0)
                ? (a.Delta + (b.Delta - a.Delta) * f) : (f < 0.5 ? a.Delta : b.Delta);
        }

        static double LerpNum(double a, double b, double f)
        {
            if (double.IsNaN(a)) return b;
            if (double.IsNaN(b)) return a;
            return a + (b - a) * f;
        }

        static void CopySample(HudSample s, HudSample d)
        {
            d.SessionTime = s.SessionTime; d.Lap = s.Lap; d.LapDistPct = s.LapDistPct; d.Speed = s.Speed;
            d.Gear = s.Gear; d.Throttle = s.Throttle; d.Brake = s.Brake; d.SteerDeg = s.SteerDeg;
            d.Rpm = s.Rpm; d.LapTime = s.LapTime; d.Delta = s.Delta;
        }

        // ---------------- 60 fps Broadcast HUD Strip Renderer ----------------

        sealed class HudStripRenderer : IDisposable
        {
            public readonly int Width;
            public readonly int Height;
            readonly bool vertical;
            readonly TelemetryTrack tel;
            readonly string badgeText;
            readonly string customLabel;

            readonly Bitmap curBmp;
            readonly Graphics gfx;
            readonly byte[] bgBytes;
            readonly byte[] outBytes;

            readonly Font fMicro, fBadge, fLabel, fLapVal, fDelta, fGear, fSpeed, fSpeedUnit, fPct, fSteerVal;
            readonly SolidBrush bInk, bInk2, bMuted, bGold, bGain, bGainBg, bLoss, bLossBg, bAmber, bTrack, bGearBg, bDivider, bWhiteHair;
            readonly Pen pBorder, pGoldHair, pGainBorder, pLossBorder, pTickCenter;
            readonly StringFormat sfLeft, sfRight, sfCenter;

            public HudStripRenderer(bool isVertical, TelemetryTrack telemetry, string label)
            {
                vertical = isVertical;
                tel = telemetry;
                Width = vertical ? 1080 : 1920;
                Height = vertical ? 240 : 210;
                customLabel = (label ?? "").Trim().ToUpperInvariant();

                string car = CleanTitle(tel.Car);
                string trk = CleanTitle(tel.Track);
                if (car.Length > 0 && trk.Length > 0) badgeText = (car + "  ·  " + trk).ToUpperInvariant();
                else if (trk.Length > 0) badgeText = trk.ToUpperInvariant();
                else if (car.Length > 0) badgeText = car.ToUpperInvariant();
                else badgeText = "PADDOCK TELEMETRY";

                string family = PickFontFamily();
                fMicro = new Font(family, vertical ? 12f : 13f, FontStyle.Bold, GraphicsUnit.Pixel);
                fBadge = new Font(family, vertical ? 16f : 18f, FontStyle.Bold, GraphicsUnit.Pixel);
                fLabel = new Font(family, vertical ? 13f : 14f, FontStyle.Bold, GraphicsUnit.Pixel);
                fLapVal = new Font(family, vertical ? 28f : 36f, FontStyle.Bold, GraphicsUnit.Pixel);
                fDelta = new Font(family, vertical ? 22f : 26f, FontStyle.Bold, GraphicsUnit.Pixel);
                fGear = new Font(family, vertical ? 54f : 66f, FontStyle.Bold, GraphicsUnit.Pixel);
                fSpeed = new Font(family, vertical ? 52f : 64f, FontStyle.Bold, GraphicsUnit.Pixel);
                fSpeedUnit = new Font(family, vertical ? 16f : 19f, FontStyle.Bold, GraphicsUnit.Pixel);
                fPct = new Font(family, vertical ? 17f : 20f, FontStyle.Bold, GraphicsUnit.Pixel);
                fSteerVal = new Font(family, vertical ? 16f : 19f, FontStyle.Bold, GraphicsUnit.Pixel);

                // Luxury motorsport carbon palette (#0E1116 @ 85% alpha = 217)
                bInk = new SolidBrush(Color.FromArgb(255, 244, 246, 250));
                bInk2 = new SolidBrush(Color.FromArgb(255, 188, 198, 212));
                bMuted = new SolidBrush(Color.FromArgb(255, 132, 144, 163));
                bGold = new SolidBrush(Color.FromArgb(255, 214, 180, 108));
                bGain = new SolidBrush(Color.FromArgb(255, 25, 210, 124));      // #19D27C
                bGainBg = new SolidBrush(Color.FromArgb(56, 25, 210, 124));
                bLoss = new SolidBrush(Color.FromArgb(255, 240, 68, 56));      // #F04438
                bLossBg = new SolidBrush(Color.FromArgb(56, 240, 68, 56));
                bAmber = new SolidBrush(Color.FromArgb(255, 255, 176, 46));
                bTrack = new SolidBrush(Color.FromArgb(230, 22, 27, 36));
                bGearBg = new SolidBrush(Color.FromArgb(235, 19, 23, 31));
                bDivider = new SolidBrush(Color.FromArgb(38, 255, 255, 255));
                bWhiteHair = new SolidBrush(Color.FromArgb(44, 255, 255, 255));

                pBorder = new Pen(Color.FromArgb(48, 255, 255, 255), 1f);
                pGoldHair = new Pen(Color.FromArgb(230, 214, 180, 108), 2f);
                pGainBorder = new Pen(Color.FromArgb(190, 25, 210, 124), 1.5f);
                pLossBorder = new Pen(Color.FromArgb(190, 240, 68, 56), 1.5f);
                pTickCenter = new Pen(Color.FromArgb(130, 255, 255, 255), 1.5f);

                sfLeft = new StringFormat(StringFormatFlags.NoWrap);
                sfLeft.Alignment = StringAlignment.Near;
                sfLeft.LineAlignment = StringAlignment.Center;
                sfLeft.Trimming = StringTrimming.EllipsisCharacter;

                sfRight = new StringFormat(StringFormatFlags.NoWrap);
                sfRight.Alignment = StringAlignment.Far;
                sfRight.LineAlignment = StringAlignment.Center;

                sfCenter = new StringFormat(StringFormatFlags.NoWrap);
                sfCenter.Alignment = StringAlignment.Center;
                sfCenter.LineAlignment = StringAlignment.Center;

                curBmp = new Bitmap(Width, Height, PixelFormat.Format32bppArgb);
                gfx = Graphics.FromImage(curBmp);
                gfx.SmoothingMode = SmoothingMode.AntiAlias;
                gfx.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                gfx.PixelOffsetMode = PixelOffsetMode.HighQuality;
                gfx.CompositingQuality = CompositingQuality.HighSpeed;

                outBytes = new byte[Width * Height * 4];
                bgBytes = BuildStaticPlate();
            }

            static string PickFontFamily()
            {
                try
                {
                    using (InstalledFontCollection ifc = new InstalledFontCollection())
                    {
                        foreach (FontFamily ff in ifc.Families)
                            if (string.Equals(ff.Name, "Bahnschrift", StringComparison.OrdinalIgnoreCase)) return "Bahnschrift";
                        foreach (FontFamily ff in ifc.Families)
                            if (string.Equals(ff.Name, "Segoe UI", StringComparison.OrdinalIgnoreCase)) return "Segoe UI";
                    }
                }
                catch { }
                return FontFamily.GenericSansSerif.Name;
            }

            static string CleanTitle(string s)
            {
                if (string.IsNullOrEmpty(s)) return "";
                string r = Regex.Replace(s, @"\s*\([^)]*\)", "").Trim();
                return r.Length > 34 ? r.Substring(0, 34).Trim() : r;
            }

            byte[] BuildStaticPlate()
            {
                using (Bitmap bg = new Bitmap(Width, Height, PixelFormat.Format32bppArgb))
                using (Graphics g = Graphics.FromImage(bg))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                    g.Clear(Color.Transparent);

                    using (SolidBrush dockBrush = new SolidBrush(Color.FromArgb(217, 14, 17, 22))) // #0E1116 @ 85%
                    {
                        if (!vertical)
                        {
                            // 1920x210 Widescreen Luxury Motorsport Dock
                            int dx = 40, dy = 14, dw = 1840, dh = 178;
                            FillRoundedRect(g, dockBrush, dx, dy, dw, dh, 8);
                            DrawRoundedRect(g, pBorder, dx, dy, dw, dh, 8);
                            // Crisp gold top hairline + left telemetry accent bar
                            g.DrawLine(pGoldHair, dx + 8, dy + 1, dx + dw - 8, dy + 1);
                            g.FillRectangle(bGold, dx, dy + 12, 4, dh - 24);

                            // Section vertical hairlines
                            g.FillRectangle(bDivider, 712, dy + 22, 1, dh - 44);
                            g.FillRectangle(bDivider, 1206, dy + 22, 1, dh - 44);

                            // Top-left Car + Track badge
                            string topBadge = customLabel.Length > 0 ? (customLabel + "  ·  " + badgeText) : badgeText;
                            g.DrawString(topBadge, fBadge, bInk2, new RectangleF(68, 34, 620, 26), sfLeft);

                            // Left micro headers
                            if (tel.HasLap) g.DrawString("LAP", fMicro, bMuted, new RectangleF(68, 72, 120, 18), sfLeft);
                            if (tel.HasLapTime) g.DrawString("LAP TIME", fMicro, bMuted, new RectangleF(214, 72, 180, 18), sfLeft);
                            if (tel.HasDelta) g.DrawString("DELTA", fMicro, bMuted, new RectangleF(452, 72, 160, 18), sfLeft);

                            // Center Gear box frame + Speed unit label
                            if (tel.HasGear)
                            {
                                FillRoundedRect(g, bGearBg, 748, 42, 108, 126, 6);
                                DrawRoundedRect(g, pBorder, 748, 42, 108, 126, 6);
                                g.DrawString("GEAR", fMicro, bMuted, new RectangleF(748, 48, 108, 18), sfCenter);
                            }
                            if (tel.HasSpeed)
                            {
                                g.DrawString("SPEED", fMicro, bMuted, new RectangleF(884, 46, 160, 18), sfLeft);
                                g.DrawString(tel.SpeedUnit, fSpeedUnit, bGold, new RectangleF(1082, 102, 92, 28), sfLeft);
                            }

                            // Right Telemetry meter labels + tracks
                            if (tel.HasThrottle)
                            {
                                g.DrawString("THR", fLabel, bGain, new RectangleF(1234, 46, 54, 24), sfLeft);
                                FillRoundedRect(g, bTrack, 1296, 48, 452, 22, 4);
                            }
                            if (tel.HasBrake)
                            {
                                g.DrawString("BRK", fLabel, bLoss, new RectangleF(1234, 88, 54, 24), sfLeft);
                                FillRoundedRect(g, bTrack, 1296, 90, 452, 22, 4);
                            }
                            if (tel.HasSteer)
                            {
                                g.DrawString("STR", fLabel, bMuted, new RectangleF(1234, 134, 54, 24), sfLeft);
                                FillRoundedRect(g, bTrack, 1296, 139, 452, 14, 4);
                                g.DrawLine(pTickCenter, 1296 + 226, 133, 1296 + 226, 159);
                            }

                            // Subtle PADDOCK brand mark in top-right corner
                            g.DrawString("PADDOCK", fMicro, bGold, new RectangleF(1730, 20, 132, 18), sfRight);
                        }
                        else
                        {
                            // 1080x240 Vertical Shorts Luxury Motorsport Dock
                            int dx = 22, dy = 12, dw = 1036, dh = 212;
                            FillRoundedRect(g, dockBrush, dx, dy, dw, dh, 8);
                            DrawRoundedRect(g, pBorder, dx, dy, dw, dh, 8);
                            g.DrawLine(pGoldHair, dx + 8, dy + 1, dx + dw - 8, dy + 1);
                            g.FillRectangle(bGold, dx, dy + 14, 4, dh - 28);

                            // Top badge row
                            string topBadge = customLabel.Length > 0 ? (customLabel + " · " + badgeText) : badgeText;
                            g.DrawString(topBadge, fBadge, bInk2, new RectangleF(44, 28, 860, 24), sfLeft);
                            g.DrawString("PADDOCK", fMicro, bGold, new RectangleF(920, 28, 118, 22), sfRight);

                            // Horizontal divider between header & telemetry deck
                            g.FillRectangle(bWhiteHair, dx + 20, 62, dw - 40, 1);

                            // Left column (Lap + Time + Delta) -> divider -> Center (Gear + Speed) -> divider -> Right (Pedals + Steer)
                            g.FillRectangle(bDivider, 332, 74, 1, 138);
                            g.FillRectangle(bDivider, 650, 74, 1, 138);

                            if (tel.HasLap) g.DrawString("LAP", fMicro, bMuted, new RectangleF(44, 76, 80, 16), sfLeft);
                            if (tel.HasLapTime) g.DrawString("TIME", fMicro, bMuted, new RectangleF(132, 76, 170, 16), sfLeft);

                            if (tel.HasGear)
                            {
                                FillRoundedRect(g, bGearBg, 352, 82, 90, 116, 6);
                                DrawRoundedRect(g, pBorder, 352, 82, 90, 116, 6);
                                g.DrawString("GEAR", fMicro, bMuted, new RectangleF(352, 87, 90, 16), sfCenter);
                            }
                            if (tel.HasSpeed)
                            {
                                g.DrawString("SPEED", fMicro, bMuted, new RectangleF(458, 84, 120, 16), sfLeft);
                                g.DrawString(tel.SpeedUnit, fSpeedUnit, bGold, new RectangleF(458, 166, 90, 24), sfLeft);
                            }

                            if (tel.HasThrottle)
                            {
                                g.DrawString("THR", fLabel, bGain, new RectangleF(670, 84, 46, 22), sfLeft);
                                FillRoundedRect(g, bTrack, 720, 86, 244, 20, 4);
                            }
                            if (tel.HasBrake)
                            {
                                g.DrawString("BRK", fLabel, bLoss, new RectangleF(670, 124, 46, 22), sfLeft);
                                FillRoundedRect(g, bTrack, 720, 126, 244, 20, 4);
                            }
                            if (tel.HasSteer)
                            {
                                g.DrawString("STR", fLabel, bMuted, new RectangleF(670, 168, 46, 22), sfLeft);
                                FillRoundedRect(g, bTrack, 720, 173, 244, 12, 4);
                                g.DrawLine(pTickCenter, 720 + 122, 167, 720 + 122, 191);
                            }
                        }
                    }

                    byte[] raw = new byte[Width * Height * 4];
                    BitmapData bd = bg.LockBits(new Rectangle(0, 0, Width, Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                    try { Marshal.Copy(bd.Scan0, raw, 0, raw.Length); }
                    finally { bg.UnlockBits(bd); }
                    return raw;
                }
            }

            public byte[] RenderFrame(HudSample s)
            {
                // Restore static carbon plate in <0.1 ms
                BitmapData bdIn = curBmp.LockBits(new Rectangle(0, 0, Width, Height), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                try { Marshal.Copy(bgBytes, 0, bdIn.Scan0, bgBytes.Length); }
                finally { curBmp.UnlockBits(bdIn); }

                gfx.CompositingMode = CompositingMode.SourceOver;
                if (!vertical) DrawDynamic16x9(gfx, s);
                else DrawDynamic9x16(gfx, s);

                BitmapData bdOut = curBmp.LockBits(new Rectangle(0, 0, Width, Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                try { Marshal.Copy(bdOut.Scan0, outBytes, 0, outBytes.Length); }
                finally { curBmp.UnlockBits(bdOut); }
                return outBytes;
            }

            void DrawDynamic16x9(Graphics g, HudSample s)
            {
                // Mini RPM LED bar along top edge of dock
                if (tel.HasRpm && !double.IsNaN(s.Rpm))
                    DrawRpmBar(g, 52, 20, 1670, 5, s.Rpm);

                // Left block: Lap, Lap Time, Live Delta pill
                if (tel.HasLap)
                {
                    string lapTxt = s.Lap > 0 ? s.Lap.ToString(Inv) : "-";
                    g.DrawString(lapTxt, fLapVal, bInk, new RectangleF(66, 98, 130, 52), sfLeft);
                }
                if (tel.HasLapTime)
                {
                    string ltTxt = !double.IsNaN(s.LapTime) ? FormatLapTime(s.LapTime) : "--:--.---";
                    g.DrawString(ltTxt, fLapVal, bInk, new RectangleF(212, 98, 224, 52), sfLeft);
                }
                if (tel.HasDelta && !double.IsNaN(s.Delta))
                {
                    bool gain = s.Delta <= 0.0005;
                    string dtTxt = FormatDelta(s.Delta);
                    FillRoundedRect(g, gain ? bGainBg : bLossBg, 452, 98, 164, 46, 6);
                    DrawRoundedRect(g, gain ? pGainBorder : pLossBorder, 452, 98, 164, 46, 6);
                    g.DrawString(dtTxt, fDelta, gain ? bGain : bLoss, new RectangleF(452, 99, 164, 46), sfCenter);
                }

                // Center block: Gear + Speed + RPM readout
                if (tel.HasGear)
                {
                    bool nearShift = tel.HasRpm && !double.IsNaN(s.Rpm) && s.Rpm >= tel.RpmLast;
                    g.DrawString(GearStr(s.Gear), fGear, nearShift ? bGold : bInk, new RectangleF(748, 66, 108, 92), sfCenter);
                }
                if (tel.HasSpeed && !double.IsNaN(s.Speed))
                {
                    int spd = (int)Math.Round(s.Speed);
                    g.DrawString(spd.ToString(Inv), fSpeed, bInk, new RectangleF(876, 66, 198, 84), sfRight);
                }
                if (tel.HasRpm && !double.IsNaN(s.Rpm))
                {
                    int rpm = (int)Math.Round(s.Rpm);
                    g.DrawString(rpm.ToString("N0", Inv) + " RPM", fMicro, bMuted, new RectangleF(884, 150, 260, 20), sfLeft);
                }

                // Right block: Throttle, Brake, Steer
                if (tel.HasThrottle && !double.IsNaN(s.Throttle))
                {
                    int w = (int)Math.Round(452.0 * Clamp01(s.Throttle));
                    if (w > 2) FillRoundedRect(g, bGain, 1296, 48, w, 22, 4);
                    int p = (int)Math.Round(Clamp01(s.Throttle) * 100.0);
                    g.DrawString(p.ToString(Inv) + "%", fPct, bInk, new RectangleF(1756, 44, 96, 28), sfRight);
                }
                if (tel.HasBrake && !double.IsNaN(s.Brake))
                {
                    int w = (int)Math.Round(452.0 * Clamp01(s.Brake));
                    if (w > 2) FillRoundedRect(g, bLoss, 1296, 90, w, 22, 4);
                    int p = (int)Math.Round(Clamp01(s.Brake) * 100.0);
                    g.DrawString(p.ToString(Inv) + "%", fPct, bInk, new RectangleF(1756, 86, 96, 28), sfRight);
                }
                if (tel.HasSteer && !double.IsNaN(s.SteerDeg))
                {
                    DrawSteerBar(g, 1296, 139, 452, 14, s.SteerDeg);
                    int deg = (int)Math.Round(-s.SteerDeg); // screen-intuitive: negative left, positive right
                    string sTxt = (deg > 0 ? "+" : "") + deg.ToString(Inv) + "\u00B0";
                    g.DrawString(sTxt, fSteerVal, bInk2, new RectangleF(1756, 132, 96, 28), sfRight);
                }
            }

            void DrawDynamic9x16(Graphics g, HudSample s)
            {
                // Mini RPM bar along top edge
                if (tel.HasRpm && !double.IsNaN(s.Rpm))
                    DrawRpmBar(g, 34, 17, 1012, 5, s.Rpm);

                // Left column: Lap + Lap Time + Delta pill
                if (tel.HasLap)
                {
                    string lapTxt = s.Lap > 0 ? s.Lap.ToString(Inv) : "-";
                    g.DrawString(lapTxt, fLapVal, bInk, new RectangleF(42, 96, 84, 42), sfLeft);
                }
                if (tel.HasLapTime)
                {
                    string ltTxt = !double.IsNaN(s.LapTime) ? FormatLapTime(s.LapTime) : "--:--.---";
                    g.DrawString(ltTxt, fLapVal, bInk, new RectangleF(130, 96, 190, 42), sfLeft);
                }
                if (tel.HasDelta && !double.IsNaN(s.Delta))
                {
                    bool gain = s.Delta <= 0.0005;
                    string dtTxt = FormatDelta(s.Delta);
                    FillRoundedRect(g, gain ? bGainBg : bLossBg, 44, 152, 156, 42, 6);
                    DrawRoundedRect(g, gain ? pGainBorder : pLossBorder, 44, 152, 156, 42, 6);
                    g.DrawString(dtTxt, fDelta, gain ? bGain : bLoss, new RectangleF(44, 153, 156, 42), sfCenter);
                }

                // Center column: Gear + Speed + RPM
                if (tel.HasGear)
                {
                    bool nearShift = tel.HasRpm && !double.IsNaN(s.Rpm) && s.Rpm >= tel.RpmLast;
                    g.DrawString(GearStr(s.Gear), fGear, nearShift ? bGold : bInk, new RectangleF(352, 106, 90, 84), sfCenter);
                }
                if (tel.HasSpeed && !double.IsNaN(s.Speed))
                {
                    int spd = (int)Math.Round(s.Speed);
                    g.DrawString(spd.ToString(Inv), fSpeed, bInk, new RectangleF(454, 102, 180, 62), sfLeft);
                }
                if (tel.HasRpm && !double.IsNaN(s.Rpm))
                {
                    int rpm = (int)Math.Round(s.Rpm);
                    g.DrawString(rpm.ToString("N0", Inv) + " RPM", fMicro, bMuted, new RectangleF(534, 170, 106, 20), sfRight);
                }

                // Right column: Throttle, Brake, Steer
                if (tel.HasThrottle && !double.IsNaN(s.Throttle))
                {
                    int w = (int)Math.Round(244.0 * Clamp01(s.Throttle));
                    if (w > 2) FillRoundedRect(g, bGain, 720, 86, w, 20, 4);
                    int p = (int)Math.Round(Clamp01(s.Throttle) * 100.0);
                    g.DrawString(p.ToString(Inv) + "%", fPct, bInk, new RectangleF(968, 82, 72, 26), sfRight);
                }
                if (tel.HasBrake && !double.IsNaN(s.Brake))
                {
                    int w = (int)Math.Round(244.0 * Clamp01(s.Brake));
                    if (w > 2) FillRoundedRect(g, bLoss, 720, 126, w, 20, 4);
                    int p = (int)Math.Round(Clamp01(s.Brake) * 100.0);
                    g.DrawString(p.ToString(Inv) + "%", fPct, bInk, new RectangleF(968, 122, 72, 26), sfRight);
                }
                if (tel.HasSteer && !double.IsNaN(s.SteerDeg))
                {
                    DrawSteerBar(g, 720, 173, 244, 12, s.SteerDeg);
                    int deg = (int)Math.Round(-s.SteerDeg);
                    string sTxt = (deg > 0 ? "+" : "") + deg.ToString(Inv) + "\u00B0";
                    g.DrawString(sTxt, fSteerVal, bInk2, new RectangleF(968, 166, 72, 26), sfRight);
                }
            }

            void DrawRpmBar(Graphics g, int x, int y, int w, int h, double rpm)
            {
                double lo = Math.Max(0, tel.RpmIdle * 0.8);
                double hi = Math.Max(lo + 500, tel.RpmRedline);
                double frac = Clamp01((rpm - lo) / (hi - lo));
                int fillW = (int)Math.Round(w * frac);
                if (fillW < 2) return;
                SolidBrush br = rpm >= tel.RpmLast ? bLoss : (rpm >= tel.RpmFirst ? bAmber : bGain);
                g.FillRectangle(br, x, y, fillW, h);
            }

            void DrawSteerBar(Graphics g, int x, int y, int w, int h, double steerRadDeg)
            {
                // iRacing positive SteeringWheelAngle = CCW (left). Negate so left turn moves indicator left, right moves right.
                double norm = Math.Max(-1.0, Math.Min(1.0, (-steerRadDeg) / 180.0));
                int cx = x + w / 2;
                int half = w / 2 - 4;
                int px = cx + (int)Math.Round(norm * half);
                int segX = Math.Min(cx, px);
                int segW = Math.Abs(px - cx);
                if (segW > 1) g.FillRectangle(bGold, segX, y + 2, segW, h - 4);
                g.FillRectangle(bInk, px - 3, y - 2, 6, h + 4);
            }

            static string GearStr(int g)
            {
                if (g < 0) return "R";
                if (g == 0) return "N";
                return g.ToString(Inv);
            }

            static string FormatLapTime(double sec)
            {
                if (sec < 0) sec = 0;
                int mins = (int)(sec / 60.0);
                double rem = sec - mins * 60.0;
                if (mins > 0) return mins.ToString(Inv) + ":" + rem.ToString("00.000", Inv);
                return rem.ToString("0.000", Inv);
            }

            static string FormatDelta(double d)
            {
                string sign = d < -0.0005 ? "-" : (d > 0.0005 ? "+" : "");
                return sign + Math.Abs(d).ToString("0.000", Inv);
            }

            static GraphicsPath RoundedRectPath(int x, int y, int w, int h, int r)
            {
                GraphicsPath p = new GraphicsPath();
                int d = Math.Min(r * 2, Math.Min(w, h));
                if (d <= 0) { p.AddRectangle(new Rectangle(x, y, w, h)); return p; }
                p.AddArc(x, y, d, d, 180, 90);
                p.AddArc(x + w - d, y, d, d, 270, 90);
                p.AddArc(x + w - d, y + h - d, d, d, 0, 90);
                p.AddArc(x, y + h - d, d, d, 90, 90);
                p.CloseFigure();
                return p;
            }

            static void FillRoundedRect(Graphics g, Brush b, int x, int y, int w, int h, int r)
            {
                using (GraphicsPath p = RoundedRectPath(x, y, w, h, r)) g.FillPath(b, p);
            }

            static void DrawRoundedRect(Graphics g, Pen pen, int x, int y, int w, int h, int r)
            {
                using (GraphicsPath p = RoundedRectPath(x, y, w, h, r)) g.DrawPath(pen, p);
            }

            public void Dispose()
            {
                try { gfx.Dispose(); } catch { }
                try { curBmp.Dispose(); } catch { }
                try { fMicro.Dispose(); fBadge.Dispose(); fLabel.Dispose(); fLapVal.Dispose(); fDelta.Dispose(); fGear.Dispose(); fSpeed.Dispose(); fSpeedUnit.Dispose(); fPct.Dispose(); fSteerVal.Dispose(); } catch { }
                try { bInk.Dispose(); bInk2.Dispose(); bMuted.Dispose(); bGold.Dispose(); bGain.Dispose(); bGainBg.Dispose(); bLoss.Dispose(); bLossBg.Dispose(); bAmber.Dispose(); bTrack.Dispose(); bGearBg.Dispose(); bDivider.Dispose(); bWhiteHair.Dispose(); } catch { }
                try { pBorder.Dispose(); pGoldHair.Dispose(); pGainBorder.Dispose(); pLossBorder.Dispose(); pTickCenter.Dispose(); } catch { }
                try { sfLeft.Dispose(); sfRight.Dispose(); sfCenter.Dispose(); } catch { }
            }
        }

        // ---------------- Pipeline Execution ----------------

        static string GetFfmpegPath()
        {
            try
            {
                string p = Recorder.FfmpegExe;
                if (!string.IsNullOrEmpty(p) && File.Exists(p)) return p;
            }
            catch { }
            if (!string.IsNullOrEmpty(rootDir))
            {
                string c = Path.Combine(rootDir, @"vault\bin\ffmpeg.exe");
                if (File.Exists(c)) return c;
            }
            return "ffmpeg.exe";
        }

        static string MakeSafeSlug(string s)
        {
            StringBuilder sb = new StringBuilder();
            string src = (s ?? "").ToLowerInvariant();
            for (int i = 0; i < src.Length && sb.Length < 28; i++)
            {
                char c = src[i];
                if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) sb.Append(c);
                else if (c == ' ' || c == '-' || c == '_')
                {
                    if (sb.Length > 0 && sb[sb.Length - 1] != '-') sb.Append('-');
                }
            }
            string r = sb.ToString().Trim('-');
            return r.Length > 0 ? r : "session";
        }

        static void RunJob(BurnReq req)
        {
            Stopwatch sw = Stopwatch.StartNew();
            string tmpOut = "";
            try
            {
                ResolvedSource src = ResolveSource(req);
                if (!string.IsNullOrEmpty(src.Err))
                {
                    Fail(src.Err, sw);
                    return;
                }
                if (cancelRequested) { FinishCancelled(); return; }

                string telErr;
                TelemetryTrack tel = ExtractTelemetry(src, out telErr);
                if (tel == null)
                {
                    Fail(string.IsNullOrEmpty(telErr) ? "Failed to extract .ibt telemetry" : telErr, sw);
                    return;
                }
                if (cancelRequested) { FinishCancelled(); return; }

                string ffmpeg = GetFfmpegPath();
                if (!File.Exists(ffmpeg) && !string.Equals(ffmpeg, "ffmpeg.exe", StringComparison.OrdinalIgnoreCase))
                {
                    Fail("ffmpeg.exe not found at " + ffmpeg, sw);
                    return;
                }

                string dir = EnsureHudDir();
                string stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss", Inv);
                string slug = MakeSafeSlug(tel.Track.Length > 0 ? tel.Track : req.RaceId);
                string lapPart = req.Lap > 0 ? ("-lap" + req.Lap.ToString(Inv)) : "";
                string fileName = "hud-" + slug + lapPart + "-" + req.Layout + "-" + stamp + ".mp4";
                string finalPath = Path.Combine(dir, fileName);
                tmpOut = finalPath + ".part.mp4";
                try { if (File.Exists(tmpOut)) File.Delete(tmpOut); } catch { }

                bool vertical = string.Equals(req.Layout, "9x16", StringComparison.OrdinalIgnoreCase);
                int totalFrames = Math.Max(TargetFps, (int)Math.Ceiling(src.DurSec * TargetFps));

                Log.W("hudburn: starting " + req.Layout + " burn for " + req.RaceId + " (" + src.StartSec.ToString("0.0", Inv) + "s +" + src.DurSec.ToString("0.0", Inv) + "s, " + totalFrames + " frames)");

                using (HudStripRenderer renderer = new HudStripRenderer(vertical, tel, req.Label))
                {
                    string ffErr;
                    int rc = RunEncodePass(ffmpeg, src, tel, renderer, totalFrames, vertical, true, tmpOut, sw, out ffErr);
                    if (rc == 2)
                    {
                        try { if (File.Exists(tmpOut)) File.Delete(tmpOut); } catch { }
                        if (cancelRequested) FinishCancelled();
                        else Fail("Stopped because driving session started", sw);
                        return;
                    }
                    if (rc != 0)
                    {
                        // Automatic fallback to libx264 -preset veryfast if NVENC returns non-zero
                        Log.W("hudburn: h264_nvenc exited " + rc + " (" + FirstLine(ffErr) + "), falling back to libx264");
                        try { if (File.Exists(tmpOut)) File.Delete(tmpOut); } catch { }
                        lock (gate) { progressPct = 2; }
                        rc = RunEncodePass(ffmpeg, src, tel, renderer, totalFrames, vertical, false, tmpOut, sw, out ffErr);
                        if (rc == 2)
                        {
                            try { if (File.Exists(tmpOut)) File.Delete(tmpOut); } catch { }
                            if (cancelRequested) FinishCancelled();
                            else Fail("Stopped because driving session started", sw);
                            return;
                        }
                        if (rc != 0)
                        {
                            try { if (File.Exists(tmpOut)) File.Delete(tmpOut); } catch { }
                            Fail("ffmpeg failed: " + FirstLine(ffErr), sw);
                            return;
                        }
                    }
                }

                if (!File.Exists(tmpOut) || new FileInfo(tmpOut).Length < 2000)
                {
                    try { if (File.Exists(tmpOut)) File.Delete(tmpOut); } catch { }
                    Fail("Output MP4 was empty", sw);
                    return;
                }

                if (File.Exists(finalPath)) File.Delete(finalPath);
                File.Move(tmpOut, finalPath);

                double finalFps = sw.Elapsed.TotalSeconds > 0.05 ? (totalFrames / sw.Elapsed.TotalSeconds) : 0;
                lock (gate)
                {
                    state = "done";
                    progressPct = 100;
                    outFile = fileName;
                    outPath = finalPath;
                    elapsedMs = sw.ElapsedMilliseconds;
                    renderFps = finalFps;
                    errorMsg = "";
                }
                Log.W("hudburn: saved " + finalPath + " (" + totalFrames + " frames, " + sw.Elapsed.TotalSeconds.ToString("0.0", Inv) + "s, " + finalFps.ToString("0.0", Inv) + " fps, " + encoderUsed + ")");
            }
            catch (Exception ex)
            {
                try { if (!string.IsNullOrEmpty(tmpOut) && File.Exists(tmpOut)) File.Delete(tmpOut); } catch { }
                Fail(ex.Message, sw);
                Log.W("hudburn: exception: " + ex.Message);
            }
            finally
            {
                lock (gate) { activeProc = null; }
            }
        }

        // Returns 0 = ok, 1 = encode error, 2 = cancelled or yielded for driving
        static int RunEncodePass(
            string ffmpeg, ResolvedSource src, TelemetryTrack tel, HudStripRenderer renderer,
            int totalFrames, bool vertical, bool useNvenc, string tmpOut, Stopwatch sw, out string errText)
        {
            errText = "";
            string encName = useNvenc ? "h264_nvenc" : "libx264";
            lock (gate) { encoderUsed = encName; }

            string fc = vertical
                ? "[0:v]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1,fps=60,format=yuv420p[bg];[1:v]format=yuva420p[hud];[bg][hud]overlay=0:H-h:shortest=1,format=yuv420p[out]"
                : "[0:v]scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=black,fps=60,format=yuv420p[bg];[1:v]format=yuva420p[hud];[bg][hud]overlay=0:H-h:shortest=1,format=yuv420p[out]";

            string vcodec = useNvenc
                ? "-c:v h264_nvenc -preset p4 -cq 20 -b:v 0 -pix_fmt yuv420p"
                : "-c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p";

            string args = "-hide_banner -y -loglevel error"
                + " -ss " + src.StartSec.ToString("0.000", Inv)
                + " -t " + src.DurSec.ToString("0.000", Inv)
                + " -i \"" + src.Mp4Path + "\""
                + " -f rawvideo -pix_fmt bgra -s " + renderer.Width.ToString(Inv) + "x" + renderer.Height.ToString(Inv) + " -r 60 -i pipe:0"
                + " -filter_complex \"" + fc + "\""
                + " -map \"[out]\" -map 0:a? "
                + vcodec
                + " -c:a aac -b:a 192k -movflags +faststart -f mp4 \"" + tmpOut + "\"";

            ProcessStartInfo psi = new ProcessStartInfo(ffmpeg, args);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardInput = true;
            psi.RedirectStandardError = true;

            Process p = Process.Start(psi);
            lock (gate) { activeProc = p; }
            try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
            try { RecJob.Add(p); } catch { }

            StringBuilder se = new StringBuilder();
            p.ErrorDataReceived += delegate (object sender, DataReceivedEventArgs e)
            {
                if (e.Data != null) lock (se) { if (se.Length < 4000) se.AppendLine(e.Data); }
            };
            p.BeginErrorReadLine();

            bool aborted = false;
            int cursor = 0;
            HudSample sample = new HudSample();
            Stopwatch passSw = Stopwatch.StartNew();

            try
            {
                Stream stdin = p.StandardInput.BaseStream;
                for (int f = 0; f < totalFrames; f++)
                {
                    if (cancelRequested || ((f & 31) == 0 && (Program.IsDriving || RigState.SessionOn)))
                    {
                        aborted = true;
                        break;
                    }

                    double videoSec = src.StartSec + (f / (double)TargetFps);
                    double ibtTime = MapVideoToIbtTime(src, tel, videoSec);
                    SampleAt(tel.Samples, ibtTime, ref cursor, sample);
                    byte[] frameBytes = renderer.RenderFrame(sample);

                    try
                    {
                        stdin.Write(frameBytes, 0, frameBytes.Length);
                    }
                    catch (IOException)
                    {
                        // Pipe closed early (either shortest=1 completed or encoder exited)
                        break;
                    }

                    if ((f % 6) == 0 || f == totalFrames - 1)
                    {
                        int pct = Math.Max(1, Math.Min(99, (int)Math.Round(((f + 1) * 100.0) / totalFrames)));
                        double elapSec = passSw.Elapsed.TotalSeconds;
                        double fps = elapSec > 0.05 ? ((f + 1) / elapSec) : 0;
                        lock (gate)
                        {
                            progressPct = pct;
                            elapsedMs = sw.ElapsedMilliseconds;
                            renderFps = fps;
                        }
                    }
                }
                try { stdin.Flush(); } catch { }
                try { stdin.Close(); } catch { }
            }
            catch (Exception ex)
            {
                lock (se) { se.AppendLine(ex.Message); }
            }

            if (aborted)
            {
                try { if (!p.HasExited) p.Kill(); } catch { }
                try { p.WaitForExit(3000); } catch { }
                p.Dispose();
                lock (gate) { activeProc = null; }
                return 2;
            }

            if (!p.WaitForExit(5 * 60 * 1000))
            {
                try { p.Kill(); } catch { }
                errText = "ffmpeg timed out";
                p.Dispose();
                lock (gate) { activeProc = null; }
                return 1;
            }
            p.WaitForExit();
            int exitCode = p.ExitCode;
            p.Dispose();
            lock (gate) { activeProc = null; }
            lock (se) { errText = se.ToString(); }
            return exitCode == 0 ? 0 : 1;
        }

        static void Fail(string msg, Stopwatch sw)
        {
            lock (gate)
            {
                state = "error";
                progressPct = 0;
                elapsedMs = sw != null ? sw.ElapsedMilliseconds : 0;
                errorMsg = msg ?? "Render failed";
            }
        }

        static void FinishCancelled()
        {
            lock (gate)
            {
                state = "idle";
                progressPct = 0;
                errorMsg = "";
            }
        }

        static string FirstLine(string s)
        {
            s = (s ?? "").Trim();
            int i = s.IndexOf('\n');
            return (i > 0 ? s.Substring(0, i) : s).Trim();
        }
    }
}
