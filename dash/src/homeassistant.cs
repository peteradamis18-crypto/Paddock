// Home Assistant local LAN room automation (dash\src\homeassistant.cs):
// Controls Peter's office lights (Lutron, Philips Hue, Govee, Oasis) via his Dell Home Assistant PC (http://192.168.7.45).
// Token lives privately in dash\ha.token (gitignored, never logged or returned in HTTP responses).
//   GET  /api/room                  -> {"configured":bool,"url":"...","scene":"...","auto":bool,"lights":[...]}
//   GET  /api/do?c=room&a=<scene>   -> race | ignition | bright | dim | off | toggle
// Automatic hooks (when ha_auto != 0 and dash\ha.token exists):
//   SessionStarted -> applies "race" (main lights off, ambient 15% warm, zero screen glare)
//   SessionEnded   -> applies "ignition" (warm broadcast cockpit glow)
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace IRDash
{
    static class HomeAssistant
    {
        public static string BaseUrl = "http://192.168.7.45";
        public static bool Auto = true;
        public static string TokenFileOverride;

        static readonly HashSet<string> Scenes = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "race", "ignition", "bright", "dim", "off", "toggle", "showroom",
            "music_play", "music_pause", "music_toggle", "music_next", "music_vol_up", "music_vol_down"
        };
        const string OfficeMedia = "media_player.office_office";
        static readonly object gate = new object();
        static string lastScene = "";
        static string lastErr = "";
        static long lastAtMs;
        static string cachedStatesJson = "[]";
        static DateTime cachedAt = DateTime.MinValue;

        public static bool Handles(string c) { return string.Equals(c, "room", StringComparison.OrdinalIgnoreCase); }

        static string TokenPath()
        {
            if (!string.IsNullOrEmpty(TokenFileOverride)) return TokenFileOverride;
            string dir = Path.GetDirectoryName(Voice.IniPath ?? RigPage.IniPath ?? YouTube.IniFile ?? Path.Combine(Program.RootDir, @"dash\irdash.ini")) ?? "";
            return Path.Combine(dir, "ha.token");
        }

        static string ReadToken()
        {
            try
            {
                string f = TokenPath();
                if (!File.Exists(f)) return "";
                return File.ReadAllText(f, Encoding.UTF8).Trim();
            }
            catch { return ""; }
        }

        public static bool Configured { get { return ReadToken().Length > 10; } }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            string scene = (a ?? "").Trim().ToLowerInvariant();
            if (!Scenes.Contains(scene)) return false;
            if (!Configured) { Log.W("room: no dash\\ha.token configured"); return false; }
            ApplyAsync(scene, "press");
            return true;
        }

        public static void ApplyThemeScene(string theme)
        {
            if (!Configured || Program.IsDriving) return;
            string t = (theme ?? "").Trim().ToLowerInvariant();
            ApplyAsync("theme_" + t, "theme switch");
        }

        public static void SessionStarted()
        {
            if (!Auto || !Configured) return;
            ApplyAsync("race", "session start");
        }

        public static void SessionEnded()
        {
            if (!Auto || !Configured) return;
            ApplyAsync("ignition", "session end");
        }

        public static void TriggerIgnition(bool manual)
        {
            if (!Configured) return;
            if (!manual)
            {
                if (!Auto) return;
                int h = DateTime.Now.Hour;
                if (h >= 23 || h < 7) return;   // quiet hours: never blast lights on an overnight boot
            }
            ApplyAsync("ignition", manual ? "cockpit ignition" : "boot ignition");
        }

        static void ApplyAsync(string scene, string why)
        {
            Thread t = new Thread(delegate ()
            {
                try { Apply(scene, why); }
                catch (Exception ex) { lock (gate) lastErr = ex.Message; Log.W("room: " + scene + " failed: " + ex.Message); }
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "RoomHA"; t.Start();
        }

        static void Apply(string scene, string why)
        {
            string tok = ReadToken();
            if (tok.Length == 0) return;

            if (scene == "toggle")
            {
                bool anyOn = AnyOfficeLightOn(tok);
                scene = anyOn ? "off" : "bright";
            }

            if (scene == "off")
            {
                TryCallService(tok, "script", "office_glow_off", "{}");
                CallService(tok, "light", "turn_off", "{\"entity_id\":[\"light.office_main_lights\",\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\",\"light.office_glow\",\"light.office_desk_lights\"]}");
            }
            else if (scene == "race")
            {
                // Zero-glare race cockpit: main overhead off, subtle 15% warm ambient glow, and auto-pause Office HomePod/Apple TV
                TryCallService(tok, "media_player", "media_pause", "{\"entity_id\":\"" + OfficeMedia + "\"}");
                CallService(tok, "light", "turn_off", "{\"entity_id\":[\"light.office_main_lights\"]}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\"],\"brightness_pct\":15,\"kelvin\":2700}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_glow\"],\"brightness_pct\":15}");
            }
            else if (scene == "showroom")
            {
                // Unified friend-demo / walk-in showroom: theme-matched room lights + Office HomePod play + synchronized 5-light Cockpit Ignition
                ApplyThemeLights(tok, RigPage.Theme);
                TryCallService(tok, "media_player", "media_play", "{\"entity_id\":\"" + OfficeMedia + "\"}");
                if (!Program.IsDriving) Showcase.Request();
            }
            else if (scene.StartsWith("theme_", StringComparison.Ordinal))
            {
                ApplyThemeLights(tok, scene.Substring(6));
            }
            else if (scene == "music_play") { CallService(tok, "media_player", "media_play", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_pause") { CallService(tok, "media_player", "media_pause", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_toggle") { CallService(tok, "media_player", "media_play_pause", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_next") { CallService(tok, "media_player", "media_next_track", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_vol_up") { CallService(tok, "media_player", "volume_up", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_vol_down") { CallService(tok, "media_player", "volume_down", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "ignition")
            {
                // Theme-matched broadcast cockpit ambiance
                ApplyThemeLights(tok, RigPage.Theme);
            }
            else if (scene == "dim")
            {
                CallService(tok, "light", "turn_off", "{\"entity_id\":[\"light.office_main_lights\"]}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\"],\"brightness_pct\":35,\"kelvin\":2700}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_glow\"],\"brightness_pct\":35}");
            }
            else if (scene == "bright")
            {
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_main_lights\"],\"brightness_pct\":100}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\"],\"brightness_pct\":85,\"kelvin\":3500}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_glow\"],\"brightness_pct\":100}");
            }

            lock (gate)
            {
                lastScene = scene;
                lastErr = "";
                lastAtMs = (long)(DateTime.UtcNow - new DateTime(1970, 1, 1)).TotalMilliseconds;
                cachedAt = DateTime.MinValue;
            }
            Log.W("room: applied scene '" + scene + "' (" + why + ")");
        }

        static void ApplyThemeLights(string tok, string theme)
        {
            if (theme == "silverstone")
            {
                CallService(tok, "light", "turn_off", "{\"entity_id\":[\"light.office_main_lights\"]}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\"],\"brightness_pct\":45,\"kelvin\":4200}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_glow\"],\"brightness_pct\":45}");
            }
            else if (theme == "chrono")
            {
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_main_lights\"],\"brightness_pct\":15}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\"],\"brightness_pct\":55,\"kelvin\":2900}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_glow\"],\"brightness_pct\":55}");
            }
            else if (theme == "monza")
            {
                CallService(tok, "light", "turn_off", "{\"entity_id\":[\"light.office_main_lights\"]}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\"],\"brightness_pct\":35,\"kelvin\":2200}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_glow\"],\"brightness_pct\":35}");
            }
            else
            {
                // Scuderia Atelier (default): warm smoked architectural gold
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_main_lights\"],\"brightness_pct\":20}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\"],\"brightness_pct\":65,\"kelvin\":2700}");
                CallService(tok, "light", "turn_on", "{\"entity_id\":[\"light.office_glow\"],\"brightness_pct\":65}");
            }
        }

        static bool AnyOfficeLightOn(string tok)
        {
            string raw = GetStatesRaw(tok);
            if (string.IsNullOrEmpty(raw)) return false;
            return Regex.IsMatch(raw, "\"entity_id\"\\s*:\\s*\"light\\.office_[^\"]+\"[^\\}]+?\"state\"\\s*:\\s*\"on\"");
        }

        static void TryCallService(string tok, string domain, string service, string jsonBody)
        {
            try { CallService(tok, domain, service, jsonBody); }
            catch (Exception ex) { Log.W("room: optional " + domain + "." + service + " failed: " + ex.Message); }
        }

        static void CallService(string tok, string domain, string service, string jsonBody)
        {
            string url = BaseUrl.TrimEnd('/') + "/api/services/" + domain + "/" + service;
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "POST";
            req.ContentType = "application/json";
            req.Timeout = 4000;
            req.ReadWriteTimeout = 4000;
            req.Proxy = null;
            req.Headers["Authorization"] = "Bearer " + tok;
            byte[] data = Encoding.UTF8.GetBytes(jsonBody);
            req.ContentLength = data.Length;
            using (Stream s = req.GetRequestStream()) s.Write(data, 0, data.Length);
            using (HttpWebResponse r = (HttpWebResponse)req.GetResponse()) { }
        }

        static string GetStatesRaw(string tok)
        {
            try
            {
                string url = BaseUrl.TrimEnd('/') + "/api/states";
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "GET";
                req.Timeout = 3000;
                req.ReadWriteTimeout = 3000;
                req.Proxy = null;
                req.Headers["Authorization"] = "Bearer " + tok;
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse())
                using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8)) return rd.ReadToEnd();
            }
            catch { return ""; }
        }

        public static string Json()
        {
            bool cfg = Configured;
            string sc, err; long at;
            lock (gate) { sc = lastScene; err = lastErr; at = lastAtMs; }
            StringBuilder sb = new StringBuilder("{");
            sb.Append("\"configured\":").Append(cfg ? "true" : "false")
              .Append(",\"url\":").Append(Json_.S(BaseUrl))
              .Append(",\"auto\":").Append(Auto ? "true" : "false")
              .Append(",\"scene\":").Append(Json_.S(sc))
              .Append(",\"at\":").Append(at.ToString(System.Globalization.CultureInfo.InvariantCulture))
              .Append(",\"error\":").Append(Json_.S(err))
              .Append(",\"scenes\":[\"race\",\"ignition\",\"showroom\",\"bright\",\"dim\",\"off\",\"toggle\",\"music_play\",\"music_pause\",\"music_toggle\",\"music_next\",\"music_vol_up\",\"music_vol_down\"]")
              .Append(",\"mediaEntity\":").Append(Json_.S(OfficeMedia))
              .Append(",\"theme\":").Append(Json_.S(RigPage.Theme))
              .Append('}');
            return sb.ToString();
        }
    }
}
