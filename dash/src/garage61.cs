// Garage 61 Pro Reference Lap Bridge (dash\src\garage61.cs):
// Optional, zero-slop integration with Garage 61's public REST API (https://garage61.net/api/v1/laps).
// Reads Personal Access Token from dash\g61.key (never logged, never committed). When unconfigured, answers
// cleanly with configured=false and never invents fake reference laps.
//   GET /api/g61                        -> { configured, cachedCount, hint }
//   GET /api/g61/ref?car=...&track=...  -> cached or live fastest reference lap metadata from Garage 61 (idle only)
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class Garage61
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static string cacheDir = "", keyFile = "";

        public static void Init(string dashDir)
        {
            if (string.IsNullOrEmpty(dashDir)) return;
            keyFile = Path.Combine(dashDir, "g61.key");
            cacheDir = Path.Combine(dashDir, @"data\g61");
            try { Directory.CreateDirectory(cacheDir); } catch { }
        }

        static string Token()
        {
            try
            {
                if (!string.IsNullOrEmpty(keyFile) && File.Exists(keyFile))
                {
                    string t = File.ReadAllText(keyFile, Encoding.UTF8).Trim();
                    if (t.Length >= 16) return t;
                }
            }
            catch { }
            string env = (Environment.GetEnvironmentVariable("GARAGE61_API_KEY") ?? "").Trim();
            return env.Length >= 16 ? env : "";
        }

        public static string StatusJson()
        {
            bool cfg = Token().Length > 0;
            int cnt = 0;
            try { if (Directory.Exists(cacheDir)) cnt = Directory.GetFiles(cacheDir, "*.json").Length; } catch { }
            return "{\"configured\":" + (cfg ? "true" : "false")
                 + ",\"cachedRefs\":" + cnt.ToString(Inv)
                 + ",\"hint\":" + Json_.S(cfg ? "Garage 61 API active" : "Paste your free Garage 61 Personal Access Token into dash\\g61.key")
                 + "}";
        }

        public static string RefJson(string car, string track)
        {
            string tok = Token();
            if (tok.Length == 0)
                return "{\"configured\":false,\"ok\":false,\"hint\":\"Paste your free Garage 61 Personal Access Token into dash\\\\g61.key\"}";
            car = (car ?? "").Trim(); track = (track ?? "").Trim();
            if (car.Length == 0 || track.Length == 0)
                return "{\"configured\":true,\"ok\":false,\"error\":\"car and track required\"}";
            string slug = Regex.Replace((car + "_" + track).ToLowerInvariant(), "[^a-z0-9]+", "_").Trim('_');
            if (slug.Length > 80) slug = slug.Substring(0, 80);
            string cf = Path.Combine(cacheDir, slug + ".json");
            try
            {
                if (File.Exists(cf) && (DateTime.UtcNow - File.GetLastWriteTimeUtc(cf)).TotalHours < 24)
                    return File.ReadAllText(cf, Encoding.UTF8);
            }
            catch { }
            if (RigState.SessionOn || RigState.Busy)
                return "{\"configured\":true,\"ok\":false,\"error\":\"skipped while driving\"}";
            try
            {
                ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
                string url = "https://garage61.net/api/v1/laps?limit=5&clean=true&sort=lapTime&q=" + Uri.EscapeDataString(car + " " + track);
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "GET"; req.Timeout = 8000; req.ReadWriteTimeout = 8000; req.Proxy = null;
                req.Headers[HttpRequestHeader.Authorization] = "Bearer " + tok;
                req.UserAgent = "PaddockRig/1.0 (reference telemetry)";
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse())
                using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8))
                {
                    string raw = rd.ReadToEnd();
                    string wrapped = "{\"configured\":true,\"ok\":true,\"car\":" + Json_.S(car) + ",\"track\":" + Json_.S(track) + ",\"fetchedUtc\":" + Json_.S(DateTime.UtcNow.ToString("o", Inv)) + ",\"data\":" + raw + "}";
                    try { File.WriteAllText(cf, wrapped, new UTF8Encoding(false)); } catch { }
                    return wrapped;
                }
            }
            catch (Exception ex)
            {
                Log.W("garage61: " + ex.Message);
                return "{\"configured\":true,\"ok\":false,\"error\":" + Json_.S(ex.Message) + "}";
            }
        }
    }
}
