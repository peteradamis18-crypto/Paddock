// Phase 3 / Wave 3C Viral 9:16 Video Studio Core (dash\src\shorts.cs):
//   1. LosslessCut .llc project exporter: exports every race marker (best lap, passes, battles, incidents, highlights)
//      into a ready-to-open LosslessCut v1 .llc file beside the race video (zero re-encoding edits in 3 s).
//   2. Viral 9:16 Vertical Shorts renderer (1080x1920, up to YouTube's 180 s Shorts cap):
//      - Accepts optional custom trim window a=render:<id>:<fromSec>:<toSec>
//      - Or auto-selects the #1 highest-scoring Race Story moment (decisive pass, close battle, start chaos, or best lap — NEVER blindly 00:00-00:59!)
//      - Burns clean 9:16 vertical framing with top Race Hook pill + crisp bottom safe-zone telemetry strip (y=1340..1540 above Shorts UI chrome)
//      - Uses RTX 4080 h264_nvenc (automatic libx264 fallback) while preserving engine & spotter audio (-map 0:a? -c:a aac -b:a 192k)
// HTTP routes:
//   GET /api/shorts                                      -> {"busy":bool,"pct":0..100,"current":"...","message":"...","items":[...]}
//   GET /api/do?c=shorts&a=llc:<raceId>                  -> creates <race>.llc immediately
//   GET /api/do?c=shorts&a=render:<raceId>               -> queues background 9:16 NVENC Short around #1 Race Story moment
//   GET /api/do?c=shorts&a=render:<raceId>:<from>:<to>   -> queues background 9:16 NVENC Short for exact custom window (<= 180 s)
//   GET /api/do?c=shorts&a=open:<raceId>                 -> opens output folder in Explorer
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;

namespace IRDash
{
    sealed class LlcSegment
    {
        public double Start, End;
        public string Name = "";
    }

    static class Shorts
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        static bool busy;
        static int pct;
        static string currentId = "", lastMsg = "", currentHook = "";
        static double currentFrom, currentTo;

        public const double MaxShortSec = 180.0;
        public const double DefaultShortSec = 59.0;

        // Test seam: overrides ffmpeg invocation in unit tests (args -> exit code)
        public static Func<string, int> TestFfmpeg;
        // Wired by irdash.cs to Pack.Story so decisive passes & wheel-to-wheel battles are scored while standalone tests stay decoupled
        public static Func<RaceInfo, List<RaceMarker>> StoryMarkersHook;
        static volatile bool lastYielded;

        public static bool Handles(string c) { return string.Equals(c, "shorts", StringComparison.OrdinalIgnoreCase); }

        public static string ShortPathOf(string videoPath)
        {
            if (string.IsNullOrEmpty(videoPath)) return "";
            string dir = Path.GetDirectoryName(videoPath) ?? "";
            string stem = Path.GetFileNameWithoutExtension(videoPath);
            return Path.Combine(dir, stem + ".short-9x16.mp4");
        }

        public static string LlcPathOf(string videoPath)
        {
            if (string.IsNullOrEmpty(videoPath)) return "";
            string dir = Path.GetDirectoryName(videoPath) ?? "";
            string stem = Path.GetFileNameWithoutExtension(videoPath);
            return Path.Combine(dir, stem + ".llc");
        }

        static string EscapeDrawText(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            // Replace ASCII apostrophe with Unicode right single quote (U+2019) so ffmpeg drawtext single-quoted text never breaks
            return s.Replace("'", "\u2019").Replace("\\", "\\\\").Replace(":", "\\:").Replace("%", "\\%").Replace(",", "\\,").Replace("[", "\\[").Replace("]", "\\]");
        }

        static string FontSpec()
        {
            string bahn = @"C:\Windows\Fonts\bahnschrift.ttf";
            if (File.Exists(bahn)) return "fontfile='C\\:/Windows/Fonts/bahnschrift.ttf'";
            string segoe = @"C:\Windows\Fonts\segoeui.ttf";
            if (File.Exists(segoe)) return "fontfile='C\\:/Windows/Fonts/segoeui.ttf'";
            return "font='Segoe UI'";
        }

        public static string BuildVerticalFilter(bool blurredBackdrop)
        {
            return BuildVerticalFilter(blurredBackdrop, "", "");
        }

        // 1080x1920 vertical framing: blurred cockpit backdrop + sharp action frame + top Race Hook pill + bottom safe-zone telemetry strip (y=1340..1540)
        public static string BuildVerticalFilter(bool blurredBackdrop, string hookText, string subText)
        {
            if (!blurredBackdrop)
                return "scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1";

            string hook = (hookText ?? "").Trim().ToUpperInvariant();
            string sub = (subText ?? "").Trim().ToUpperInvariant();
            if (hook.Length > 42) hook = hook.Substring(0, 42).TrimEnd();
            if (sub.Length > 48) sub = sub.Substring(0, 48).TrimEnd();

            StringBuilder sb = new StringBuilder();
            sb.Append("[0:v]split=2[bg][fg];");
            sb.Append("[bg]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,gblur=sigma=24,eq=brightness=-0.14:saturation=1.15[b];");
            // Sharp centered cockpit action placed cleanly above the y=1340..1540 telemetry strip
            sb.Append("[fg]scale=-2:940,crop=min(iw\\,1080):940:(iw-min(iw\\,1080))/2:0[f];");
            sb.Append("[b][f]overlay=(W-w)/2:380");

            string fspec = FontSpec();
            // Top Race Hook pill (y=170..270)
            if (hook.Length > 0)
            {
                sb.Append(",drawbox=x=60:y=176:w=960:h=92:color=0x08080A@0.84:t=fill");
                sb.Append(",drawbox=x=60:y=176:w=10:h=92:color=0xD6B46C@1.0:t=fill");
                sb.Append(",drawtext=").Append(fspec).Append(":text='").Append(EscapeDrawText(hook))
                  .Append("':fontcolor=0xF5F1E8:fontsize=40:x=94:y=204");
            }
            // Bottom safe-zone broadcast telemetry strip (y=1340..1540 — safely above Shorts/TikTok/IG bottom UI chrome)
            sb.Append(",drawbox=x=0:y=1340:w=1080:h=200:color=0x08080A@0.86:t=fill");
            sb.Append(",drawbox=x=0:y=1340:w=1080:h=5:color=0xD6B46C@1.0:t=fill");
            sb.Append(",drawtext=").Append(fspec).Append(":text='PADDOCK BROADCAST':fontcolor=0xD6B46C:fontsize=28:x=56:y=1370");
            if (sub.Length > 0)
            {
                sb.Append(",drawtext=").Append(fspec).Append(":text='").Append(EscapeDrawText(sub))
                  .Append("':fontcolor=0xF5F1E8:fontsize=38:x=56:y=1420");
            }
            if (hook.Length > 0)
            {
                sb.Append(",drawtext=").Append(fspec).Append(":text='").Append(EscapeDrawText(hook))
                  .Append("':fontcolor=0xBDB7AC:fontsize=26:x=56:y=1482");
            }
            sb.Append(",setsar=1[v]");
            return sb.ToString();
        }

        public static string BuildFfmpegArgs(string srcMp4, string dstMp4, double maxSec, bool useNvenc)
        {
            return BuildFfmpegArgs(srcMp4, dstMp4, 0, maxSec, useNvenc, "", "");
        }

        public static string BuildFfmpegArgs(string srcMp4, string dstMp4, double fromSec, double durSec, bool useNvenc, string hookText, string subText)
        {
            double cap = durSec >= 5 && durSec <= MaxShortSec ? durSec : DefaultShortSec;
            string fc = BuildVerticalFilter(true, hookText, subText);
            string vcodec = useNvenc
                ? "-c:v h264_nvenc -preset p5 -cq 20 -b:v 0 -pix_fmt yuv420p"
                : "-c:v libx264 -preset fast -crf 20 -pix_fmt yuv420p";
            string seek = fromSec > 0.05 ? ("-ss " + fromSec.ToString("0.###", Inv) + " ") : "";
            return "-y " + seek + "-i \"" + srcMp4 + "\" -t " + cap.ToString("0.###", Inv)
                 + " -filter_complex \"" + fc + "\" -map \"[v]\" -map 0:a? "
                 + vcodec + " -c:a aac -b:a 192k -movflags +faststart \"" + dstMp4 + "\"";
        }

        // Auto-select the #1 highest-scoring Race Story moment from Pack.Story + markers (decisive pass / lead > battle > overtake > start chaos > best lap > incident — NEVER blindly 00:00-00:59!)
        public static bool PickBestWindow(RaceInfo r, out double fromSec, out double durSec, out string hookLabel)
        {
            fromSec = 0;
            durSec = DefaultShortSec;
            hookLabel = "RACE HIGHLIGHT";
            if (r == null) return false;

            List<RaceMarker> pool = new List<RaceMarker>();
            if (r.Markers != null) pool.AddRange(r.Markers);
            Func<RaceInfo, List<RaceMarker>> sh = StoryMarkersHook;
            if (sh != null)
            {
                try
                {
                    List<RaceMarker> extra = sh(r);
                    if (extra != null && extra.Count > 0) pool.AddRange(extra);
                }
                catch { }
            }
            if (pool.Count == 0) return false;

            double startSec = -1;
            for (int i = 0; i < pool.Count; i++)
                if (pool[i] != null && string.Equals(pool[i].Kind, "start", StringComparison.OrdinalIgnoreCase)) { startSec = pool[i].Sec; break; }

            RaceMarker best = null;
            int bestScore = -1;
            for (int i = 0; i < pool.Count; i++)
            {
                RaceMarker m = pool[i];
                if (m == null) continue;
                string k = (m.Kind ?? "").ToLowerInvariant();
                string lbl = (m.Label ?? "").ToUpperInvariant();
                int sc = 10;
                if (k == "lead" || lbl.Contains("P1") || lbl.Contains("DECISIVE") || lbl.Contains("WIN")) sc = 115;
                else if (k == "battle") sc = 105;
                else if (k == "pass") sc = 95 + (m.Sec > r.Sec * 0.6 ? 10 : 0); // late decisive passes rank even higher
                else if (k == "incident" && startSec >= 0 && Math.Abs(m.Sec - startSec) <= 35.0) sc = 90; // lap 1 start chaos
                else if (k == "best") sc = 78;
                else if (k == "incident") sc = lbl.Contains("4X") ? 74 : 62;
                else if (k == "finish") sc = 55;
                else if (k == "start") sc = 45;

                if (sc > bestScore)
                {
                    bestScore = sc;
                    best = m;
                }
            }
            if (best == null) return false;

            double pre = (best.Kind == "best") ? 5.0 : 14.0;
            fromSec = Math.Max(0, best.Sec - pre);
            double maxEnd = r.Sec > 5 ? r.Sec : (fromSec + DefaultShortSec);
            if (fromSec + DefaultShortSec > maxEnd && maxEnd > DefaultShortSec)
                fromSec = Math.Max(0, maxEnd - DefaultShortSec);
            durSec = Math.Max(5.0, Math.Min(DefaultShortSec, maxEnd - fromSec));
            hookLabel = (best.Label ?? best.Kind ?? "RACE HIGHLIGHT").Trim();
            if (hookLabel.Length == 0) hookLabel = "RACE HIGHLIGHT";
            return true;
        }

        public static string BuildLlcContent(string mediaFileName, List<LlcSegment> segs)
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("{");
            sb.AppendLine("  version: 1,");
            sb.AppendLine("  mediaFileName: " + Json_.S(mediaFileName) + ",");
            sb.AppendLine("  cutSegments: [");
            if (segs != null)
            {
                for (int i = 0; i < segs.Count; i++)
                {
                    LlcSegment g = segs[i];
                    sb.Append("    { start: ").Append(Math.Max(0, g.Start).ToString("0.###", Inv))
                      .Append(", end: ").Append(Math.Max(g.Start + 0.5, g.End).ToString("0.###", Inv))
                      .Append(", name: ").Append(Json_.S(g.Name ?? ""))
                      .Append(i + 1 < segs.Count ? " }," : " }").AppendLine();
                }
            }
            sb.AppendLine("  ],");
            sb.AppendLine("}");
            return sb.ToString();
        }

        public static string WriteLosslessCut(string videoPath, List<LlcSegment> segs)
        {
            if (string.IsNullOrEmpty(videoPath)) return "";
            string outPath = LlcPathOf(videoPath);
            string content = BuildLlcContent(Path.GetFileName(videoPath), segs);
            File.WriteAllText(outPath, content, new UTF8Encoding(false));
            return outPath;
        }

        public static List<LlcSegment> SegmentsFromRace(RaceInfo r)
        {
            List<LlcSegment> segs = new List<LlcSegment>();
            if (r == null) return segs;
            if (r.Markers != null)
            {
                for (int i = 0; i < r.Markers.Count; i++)
                {
                    RaceMarker m = r.Markers[i];
                    if (m == null) continue;
                    double t = m.Sec;
                    double pre = m.Kind == "incident" ? 12.0 : (m.Kind == "battle" ? 10.0 : 8.0);
                    double post = m.Kind == "incident" ? 8.0 : (m.Kind == "battle" ? 12.0 : 12.0);
                    LlcSegment s = new LlcSegment();
                    s.Start = Math.Max(0, t - pre);
                    s.End = r.Sec > 0 ? Math.Min(r.Sec, t + post) : (t + post);
                    s.Name = (m.Label ?? m.Kind ?? "Marker").Trim();
                    segs.Add(s);
                }
            }
            if (segs.Count == 0 && r.Sec > 0)
            {
                LlcSegment whole = new LlcSegment();
                whole.Start = 0;
                whole.End = Math.Min(r.Sec, DefaultShortSec);
                whole.Name = "Opening Highlight";
                segs.Add(whole);
            }
            return segs;
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            string act = (a ?? "").Trim();
            if (act.StartsWith("llc:", StringComparison.OrdinalIgnoreCase))
            {
                string id = act.Substring(4).Trim();
                RaceInfo r = SessionIndex.Get(id);
                if (r == null || string.IsNullOrEmpty(r.File) || !File.Exists(r.File)) return false;
                try
                {
                    string p = WriteLosslessCut(r.File, SegmentsFromRace(r));
                    lock (gate) { lastMsg = "Exported " + Path.GetFileName(p); pct = 100; }
                    Log.W("shorts: wrote LosslessCut project " + p);
                    return true;
                }
                catch (Exception ex) { Log.W("shorts: llc failed: " + ex.Message); return false; }
            }
            if (act.StartsWith("render:", StringComparison.OrdinalIgnoreCase))
            {
                // Format: render:<id> OR render:<id>:<fromSec>:<toSec>
                string rest = act.Substring(7).Trim();
                string[] parts = rest.Split(':');
                string id = parts[0].Trim();
                RaceInfo r = SessionIndex.Get(id);
                if (r == null) return false;

                bool customWindow = false;
                double fromSec = 0, durSec = DefaultShortSec;
                string hookLabel = "";
                if (parts.Length >= 3)
                {
                    double f0, f1;
                    if (double.TryParse(parts[1], NumberStyles.Float, Inv, out f0) &&
                        double.TryParse(parts[2], NumberStyles.Float, Inv, out f1) &&
                        f0 >= 0 && f1 > f0 + 1.0)
                    {
                        customWindow = true;
                        fromSec = f0;
                        durSec = Math.Min(MaxShortSec, Math.Max(5.0, f1 - f0));
                        hookLabel = "CUSTOM CLIP · " + Math.Round(durSec).ToString("0", Inv) + "S";
                    }
                }

                string src;
                if (customWindow)
                {
                    src = r.File;
                }
                else if (PickBestWindow(r, out fromSec, out durSec, out hookLabel))
                {
                    // Auto-selected #1 Race Story moment directly from the full race recording
                    src = r.File;
                }
                else
                {
                    string hl = Pack.HlPath(r);
                    src = File.Exists(hl) ? hl : r.File;
                    fromSec = 0;
                    durSec = DefaultShortSec;
                    hookLabel = "RACE HIGHLIGHTS";
                }

                if (string.IsNullOrEmpty(src) || !File.Exists(src)) return false;
                string dst = ShortPathOf(r.File);
                string subText = ((r.Track ?? "").Trim() + (string.IsNullOrEmpty(r.Car) ? "" : " · " + r.Car.Trim())).Trim();

                lock (gate)
                {
                    if (busy) return false;
                    busy = true;
                    pct = 5;
                    currentId = id;
                    currentFrom = fromSec;
                    currentTo = fromSec + durSec;
                    currentHook = hookLabel;
                    lastMsg = "Queued 9:16 Short (" + hookLabel + ")";
                }
                Jobs.Routine("shorts 9:16 " + id, delegate () { RunRender(id, src, dst, fromSec, durSec, hookLabel, subText); });
                return true;
            }
            if (act.StartsWith("open:", StringComparison.OrdinalIgnoreCase))
            {
                string id = act.Substring(5).Trim();
                RaceInfo r = SessionIndex.Get(id);
                if (r == null || string.IsNullOrEmpty(r.File)) return false;
                string dir = Path.GetDirectoryName(r.File);
                if (string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return false;
                try { Process.Start("explorer.exe", "\"" + dir + "\""); return true; }
                catch { return false; }
            }
            return false;
        }

        public static bool RenderVerticalSync(string srcMp4, string dstMp4, double maxSec)
        {
            return RenderVerticalSync(srcMp4, dstMp4, 0, maxSec, "", "");
        }

        public static bool RenderVerticalSync(string srcMp4, string dstMp4, double fromSec, double durSec, string hookText, string subText)
        {
            lastYielded = false;
            if (string.IsNullOrEmpty(srcMp4) || string.IsNullOrEmpty(dstMp4)) return false;
            string tmp = dstMp4 + ".part.mp4";
            try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
            lock (gate) { if (busy) { pct = 25; lastMsg = "Encoding 9:16 Short (NVENC)"; } }
            int rc = RunTool(BuildFfmpegArgs(srcMp4, tmp, fromSec, durSec, true, hookText, subText));
            if (rc == -1)
            {
                // Yielded for sim start: NEVER fall back to CPU libx264 while iRacing is launching
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                lastYielded = true;
                return false;
            }
            if (rc != 0)
            {
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                lock (gate) { if (busy) { pct = 55; lastMsg = "Encoding 9:16 Short (CPU fallback)"; } }
                rc = RunTool(BuildFfmpegArgs(srcMp4, tmp, fromSec, durSec, false, hookText, subText));
                if (rc == -1)
                {
                    try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                    lastYielded = true;
                    return false;
                }
            }
            if (rc != 0 || (TestFfmpeg == null && (!File.Exists(tmp) || new FileInfo(tmp).Length < 1000)))
            {
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                return false;
            }
            if (File.Exists(tmp))
            {
                lock (gate) { if (busy) pct = 92; }
                if (File.Exists(dstMp4)) File.Delete(dstMp4);
                File.Move(tmp, dstMp4);
            }
            return true;
        }

        static int RunTool(string args)
        {
            if (TestFfmpeg != null) return TestFfmpeg(args);
            string err;
            return Recorder.LibFfmpeg(args, 8 * 60 * 1000, out err);
        }

        static void RunRender(string id, string src, string dst, double fromSec, double durSec, string hookLabel, string subText)
        {
            try
            {
                Log.W("shorts: rendering 9:16 Short for " + id + " (" + fromSec.ToString("0.0", Inv) + "s +" + durSec.ToString("0.0", Inv) + "s, " + hookLabel + ")");
                bool ok = RenderVerticalSync(src, dst, fromSec, durSec, hookLabel, subText);
                bool yld = !ok && lastYielded;
                lock (gate)
                {
                    pct = ok ? 100 : 0;
                    lastMsg = ok ? ("9:16 Short ready: " + Path.GetFileName(dst)) : (yld ? "yielded" : ("9:16 render failed for " + id));
                }
                Log.W("shorts: " + (ok ? "saved " + dst : (yld ? "yielded for sim start (" + id + ")" : "failed for " + id)));
            }
            catch (Exception ex) { lock (gate) { pct = 0; lastMsg = "error: " + ex.Message; } Log.W("shorts: " + ex.Message); }
            finally { lock (gate) { busy = false; currentId = ""; } }
        }

        public static string Json()
        {
            bool b; int p; string cur, msg, hk; double f0, f1;
            lock (gate) { b = busy; p = pct; cur = currentId; msg = lastMsg; hk = currentHook; f0 = currentFrom; f1 = currentTo; }
            StringBuilder sb = new StringBuilder("{");
            sb.Append("\"busy\":").Append(b ? "true" : "false")
              .Append(",\"pct\":").Append(p.ToString(Inv))
              .Append(",\"current\":").Append(Json_.S(cur))
              .Append(",\"hook\":").Append(Json_.S(hk))
              .Append(",\"fromSec\":").Append(f0.ToString("0.0", Inv))
              .Append(",\"toSec\":").Append(f1.ToString("0.0", Inv))
              .Append(",\"message\":").Append(Json_.S(msg))
              .Append(",\"items\":[");
            try
            {
                List<RaceInfo> all = SessionIndex.All(true);
                int n = 0, recentAdded = 0;
                for (int i = 0; i < all.Count && n < 24; i++)
                {
                    RaceInfo r = all[i];
                    if (r == null || string.IsNullOrEmpty(r.File)) continue;
                    string sp = ShortPathOf(r.File), lp = LlcPathOf(r.File);
                    bool hasShort = File.Exists(sp), hasLlc = File.Exists(lp);
                    if (!hasShort && !hasLlc)
                    {
                        if (recentAdded >= 10 || !File.Exists(r.File)) continue;
                        recentAdded++;
                    }
                    long shortBytes = 0;
                    if (hasShort) { try { shortBytes = new FileInfo(sp).Length; } catch { } }
                    if (n > 0) sb.Append(',');
                    sb.Append("{\"id\":").Append(Json_.S(r.Id))
                      .Append(",\"track\":").Append(Json_.S(r.Track ?? ""))
                      .Append(",\"car\":").Append(Json_.S(r.Car ?? ""))
                      .Append(",\"sec\":").Append(r.Sec.ToString("0.0", Inv))
                      .Append(",\"hasShort\":").Append(hasShort ? "true" : "false")
                      .Append(",\"shortFile\":").Append(Json_.S(hasShort ? sp : ""))
                      .Append(",\"shortMb\":").Append((shortBytes / 1048576.0).ToString("0.0", Inv))
                      .Append(",\"hasLlc\":").Append(hasLlc ? "true" : "false")
                      .Append(",\"llcFile\":").Append(Json_.S(hasLlc ? lp : ""))
                      .Append('}');
                    n++;
                }
            }
            catch { }
            sb.Append("]}");
            return sb.ToString();
        }
    }
}
