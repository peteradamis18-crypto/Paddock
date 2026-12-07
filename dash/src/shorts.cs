// Phase 3 Viral 9:16 Video Studio Core (dash\src\shorts.cs):
//   1. LosslessCut .llc project exporter: exports every race marker (best lap, passes, incidents, highlights)
//      into a ready-to-open LosslessCut v1 .llc file beside the race video (zero re-encoding edits in 3 s).
//   2. Viral 9:16 Vertical Shorts renderer (1080x1920, <=59 s): transforms the race highlight reel (or clip)
//      into a broadcast-framed vertical Short using RTX 4080 h264_nvenc (automatic libx264 fallback):
//      blurred atmospheric cockpit backdrop + sharp centered cockpit action in TikTok/IG/Shorts safe zone.
// HTTP routes:
//   GET /api/shorts                         -> {"busy":bool,"current":"...","items":[...]}
//   GET /api/do?c=shorts&a=llc:<raceId>     -> creates <race>.llc immediately
//   GET /api/do?c=shorts&a=render:<raceId>  -> queues background 9:16 NVENC vertical Short render
//   GET /api/do?c=shorts&a=open:<raceId>    -> opens output folder in Explorer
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
        static string currentId = "", lastMsg = "";

        // Test seam: overrides ffmpeg invocation in unit tests (args -> exit code)
        public static Func<string, int> TestFfmpeg;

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

        public static string BuildVerticalFilter(bool blurredBackdrop)
        {
            if (!blurredBackdrop)
                return "scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1";
            // Atmospheric blurred cockpit backdrop (1080x1920) + sharp centered 16:9 action frame (1080x608 -> zoomed 1.25x to 1080x960 safe zone)
            return "[0:v]split=2[bg][fg];"
                 + "[bg]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,gblur=sigma=24,eq=brightness=-0.12:saturation=1.15[b];"
                 + "[fg]scale=-2:960,crop=min(iw\\,1080):960:(iw-min(iw\\,1080))/2:0[f];"
                 + "[b][f]overlay=(W-w)/2:(H-h)/2,setsar=1[v]";
        }

        public static string BuildFfmpegArgs(string srcMp4, string dstMp4, double maxSec, bool useNvenc)
        {
            double cap = maxSec > 5 && maxSec <= 180 ? maxSec : 59.0;
            string fc = BuildVerticalFilter(true);
            string vcodec = useNvenc
                ? "-c:v h264_nvenc -preset p5 -cq 20 -b:v 0 -pix_fmt yuv420p"
                : "-c:v libx264 -preset fast -crf 20 -pix_fmt yuv420p";
            return "-y -i \"" + srcMp4 + "\" -t " + cap.ToString("0.###", Inv)
                 + " -filter_complex \"" + fc + "\" -map \"[v]\" -map 0:a? "
                 + vcodec + " -c:a aac -b:a 192k -movflags +faststart \"" + dstMp4 + "\"";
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
                    double pre = m.Kind == "incident" ? 12.0 : 8.0;
                    double post = m.Kind == "incident" ? 8.0 : 12.0;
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
                whole.End = Math.Min(r.Sec, 59.0);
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
                    lock (gate) lastMsg = "Exported " + Path.GetFileName(p);
                    Log.W("shorts: wrote LosslessCut project " + p);
                    return true;
                }
                catch (Exception ex) { Log.W("shorts: llc failed: " + ex.Message); return false; }
            }
            if (act.StartsWith("render:", StringComparison.OrdinalIgnoreCase))
            {
                string id = act.Substring(7).Trim();
                RaceInfo r = SessionIndex.Get(id);
                if (r == null) return false;
                string hl = Pack.HlPath(r);
                string src = File.Exists(hl) ? hl : r.File;
                if (string.IsNullOrEmpty(src) || !File.Exists(src)) return false;
                string dst = ShortPathOf(r.File);
                lock (gate) { if (busy) return false; busy = true; currentId = id; lastMsg = "Queued 9:16 Short for " + id; }
                Jobs.Routine("shorts 9:16 " + id, delegate () { RunRender(id, src, dst); });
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
            if (string.IsNullOrEmpty(srcMp4) || string.IsNullOrEmpty(dstMp4)) return false;
            string tmp = dstMp4 + ".part.mp4";
            try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
            int rc = RunTool(BuildFfmpegArgs(srcMp4, tmp, maxSec, true));
            if (rc != 0)
            {
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                rc = RunTool(BuildFfmpegArgs(srcMp4, tmp, maxSec, false));
            }
            if (rc != 0 || (TestFfmpeg == null && (!File.Exists(tmp) || new FileInfo(tmp).Length < 1000)))
            {
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                return false;
            }
            if (File.Exists(tmp))
            {
                if (File.Exists(dstMp4)) File.Delete(dstMp4);
                File.Move(tmp, dstMp4);
            }
            return true;
        }

        static int RunTool(string args)
        {
            if (TestFfmpeg != null) return TestFfmpeg(args);
            string err;
            return Recorder.LibFfmpeg(args, 6 * 60 * 1000, out err);
        }

        static void RunRender(string id, string src, string dst)
        {
            try
            {
                Log.W("shorts: rendering 9:16 vertical Short for " + id + " from " + Path.GetFileName(src));
                bool ok = RenderVerticalSync(src, dst, 59.0);
                lock (gate) lastMsg = ok ? ("9:16 Short ready: " + Path.GetFileName(dst)) : ("9:16 render failed for " + id);
                Log.W("shorts: " + (ok ? "saved " + dst : "failed for " + id));
            }
            catch (Exception ex) { lock (gate) lastMsg = "error: " + ex.Message; Log.W("shorts: " + ex.Message); }
            finally { lock (gate) { busy = false; currentId = ""; } }
        }

        public static string Json()
        {
            bool b; string cur, msg;
            lock (gate) { b = busy; cur = currentId; msg = lastMsg; }
            StringBuilder sb = new StringBuilder("{");
            sb.Append("\"busy\":").Append(b ? "true" : "false")
              .Append(",\"current\":").Append(Json_.S(cur))
              .Append(",\"message\":").Append(Json_.S(msg))
              .Append(",\"items\":[");
            try
            {
                List<RaceInfo> all = SessionIndex.All(true);
                int n = 0;
                for (int i = 0; i < all.Count && n < 20; i++)
                {
                    RaceInfo r = all[i];
                    if (r == null || string.IsNullOrEmpty(r.File)) continue;
                    string sp = ShortPathOf(r.File), lp = LlcPathOf(r.File);
                    bool hasShort = File.Exists(sp), hasLlc = File.Exists(lp);
                    if (!hasShort && !hasLlc) continue;
                    if (n > 0) sb.Append(',');
                    sb.Append("{\"id\":").Append(Json_.S(r.Id))
                      .Append(",\"track\":").Append(Json_.S(r.Track ?? ""))
                      .Append(",\"car\":").Append(Json_.S(r.Car ?? ""))
                      .Append(",\"hasShort\":").Append(hasShort ? "true" : "false")
                      .Append(",\"shortFile\":").Append(Json_.S(hasShort ? sp : ""))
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
