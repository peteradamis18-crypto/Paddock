// Home Assistant local LAN room automation (dash\src\homeassistant.cs):
// Controls Peter's office lights (Lutron, Philips Hue, Govee, Oasis) & Office HomePod via his Dell Home Assistant PC (http://192.168.7.45).
// Token lives privately in dash\ha.token (gitignored, never logged or returned in HTTP responses).
//   GET  /api/room                  -> {"configured":bool,"url":"...","scene":"...","auto":bool,"unavailableLights":int,...}
//   GET  /api/do?c=room&a=<scene>   -> race | ignition | showroom | bright | dim | off | toggle | music_*
// Automatic hooks (when ha_auto != 0 and dash\ha.token exists):
//   SessionStarted -> applies "race" (main lights off, ambient 15% warm, zero screen glare, pauses HomePod)
//   SessionEnded   -> applies "ignition" (debounced 10 s so double disconnects never fight HA)
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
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

        // Fixture tiers matched to verified HA supported_color_modes & Kelvin ranges:
        // Tier A (brightness-only): office_main_lights, office_glow
        // Tier B (color_temp 2000-4000 K, NO RGB): office_ambient_1..3
        // Tier C (color_temp 2000-9009 K + RGB): smart_led_bulb, smart_led_bulb_2
        // Tier D (color_temp 2702-6535 K + RGB): office_desk_lights, smart_led_bulb_3, smart_led_bulb_4
        static readonly string[] TierB = { "light.office_ambient_1", "light.office_ambient_2", "light.office_ambient_3" };
        static readonly string[] TierC = { "light.smart_led_bulb", "light.smart_led_bulb_2" };
        static readonly string[] TierD = { "light.office_desk_lights", "light.smart_led_bulb_3", "light.smart_led_bulb_4" };
        static readonly string[] AllOfficeLights = {
            "light.office_main_lights", "light.office_glow",
            "light.office_ambient_1", "light.office_ambient_2", "light.office_ambient_3",
            "light.office_desk_lights", "light.smart_led_bulb", "light.smart_led_bulb_2", "light.smart_led_bulb_3", "light.smart_led_bulb_4"
        };

        static readonly object gate = new object();
        static string lastScene = "";
        static string lastErr = "";
        static long lastAtMs;
        static DateTime lastSessionEnd = DateTime.MinValue;
        static string cachedStatesRaw = "";
        static DateTime cachedAt = DateTime.MinValue;
        static int unavailableCount = 0;
        static int showroomGen = 0;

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
            Interlocked.Increment(ref showroomGen);
            if (!Auto || !Configured) return;
            ApplyAsync("race", "session start");
        }

        public static void SessionEnded()
        {
            if (!Auto || !Configured) return;
            // Debounce 10 s: SessionOn and SimRunning drop ~3 s apart and used to double-fire HA scenes
            lock (gate)
            {
                DateTime now = DateTime.UtcNow;
                if ((now - lastSessionEnd).TotalSeconds < 10) return;
                lastSessionEnd = now;
            }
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

        static HashSet<string> OnlineSet(string tok)
        {
            string raw;
            lock (gate)
            {
                if (cachedStatesRaw.Length > 0 && (DateTime.UtcNow - cachedAt).TotalSeconds < 5) raw = cachedStatesRaw;
                else raw = null;
            }
            if (raw == null)
            {
                raw = GetStatesRaw(tok);
                lock (gate) { cachedStatesRaw = raw; cachedAt = DateTime.UtcNow; }
            }
            HashSet<string> online = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (string.IsNullOrEmpty(raw))
            {
                // Fallback if /api/states timed out: assume core non-Govee lights are online
                online.Add("light.office_main_lights");
                online.Add("light.office_glow");
                foreach (string e in TierB) online.Add(e);
                return online;
            }
            int unavail = 0;
            foreach (string id in AllOfficeLights)
            {
                Match m = Regex.Match(raw, "\"entity_id\"\\s*:\\s*\"" + Regex.Escape(id) + "\"[^\\}]{0,300}\"state\"\\s*:\\s*\"([^\"]+)\"");
                if (m.Success)
                {
                    string st = m.Groups[1].Value;
                    if (!string.Equals(st, "unavailable", StringComparison.OrdinalIgnoreCase) &&
                        !string.Equals(st, "unknown", StringComparison.OrdinalIgnoreCase))
                        online.Add(id);
                    else
                        unavail++;
                }
            }
            lock (gate) unavailableCount = unavail;
            return online;
        }

        static string JsonArray(List<string> ids)
        {
            StringBuilder sb = new StringBuilder("[");
            for (int i = 0; i < ids.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append('"').Append(ids[i]).Append('"');
            }
            return sb.Append(']').ToString();
        }

        static List<string> PickOnline(HashSet<string> online, string[] ids)
        {
            List<string> outList = new List<string>();
            for (int i = 0; i < ids.Length; i++) if (online.Contains(ids[i])) outList.Add(ids[i]);
            return outList;
        }

        static void SetMainOff(string tok, HashSet<string> online)
        {
            // Sync HA's own office_glow_power script first so office_retry_overheads does not fight back
            TryCallService(tok, "script", "office_glow_off", "{}");
            if (online.Contains("light.office_main_lights"))
                TryCallService(tok, "light", "turn_off", "{\"entity_id\":[\"light.office_main_lights\"],\"transition\":1}");
        }

        static void SetDimmer(string tok, HashSet<string> online, string entityId, int pct, int transitionSec)
        {
            if (!online.Contains(entityId)) return;
            if (pct <= 0) TryCallService(tok, "light", "turn_off", "{\"entity_id\":[\"" + entityId + "\"],\"transition\":" + transitionSec + "}");
            else TryCallService(tok, "light", "turn_on", "{\"entity_id\":[\"" + entityId + "\"],\"brightness_pct\":" + pct + ",\"transition\":" + transitionSec + "}");
        }

        static void SetColorTempGroup(string tok, HashSet<string> online, string[] group, int pct, int kelvin, int minK, int maxK, int transitionSec, string fallbackRgb)
        {
            List<string> list = PickOnline(online, group);
            if (list.Count == 0) return;
            if (pct <= 0)
            {
                TryCallService(tok, "light", "turn_off", "{\"entity_id\":" + JsonArray(list) + ",\"transition\":" + transitionSec + "}");
                return;
            }
            if (!string.IsNullOrEmpty(fallbackRgb) && kelvin < minK)
            {
                TryCallService(tok, "light", "turn_on", "{\"entity_id\":" + JsonArray(list) + ",\"brightness_pct\":" + pct + ",\"rgb_color\":" + fallbackRgb + ",\"transition\":" + transitionSec + "}");
                return;
            }
            int k = Math.Max(minK, Math.Min(maxK, kelvin));
            TryCallService(tok, "light", "turn_on", "{\"entity_id\":" + JsonArray(list) + ",\"brightness_pct\":" + pct + ",\"color_temp_kelvin\":" + k + ",\"transition\":" + transitionSec + "}");
        }

        // Apply coordinated lighting across all 4 fixture tiers; sets Tier B ambient AFTER main/glow so HA scripts cannot clobber it
        static void ApplyTiers(string tok, HashSet<string> online, int mainPct, int glowPct, int ambPct, int goveePct, int kelvin, int transitionSec, string tierDRgbIfWarm)
        {
            if (mainPct <= 0) SetMainOff(tok, online);
            else SetDimmer(tok, online, "light.office_main_lights", mainPct, transitionSec);

            SetDimmer(tok, online, "light.office_glow", glowPct, transitionSec);
            SetColorTempGroup(tok, online, TierB, ambPct, kelvin, 2000, 4000, transitionSec, null);
            SetColorTempGroup(tok, online, TierC, goveePct, kelvin, 2000, 9009, transitionSec, null);
            SetColorTempGroup(tok, online, TierD, goveePct, kelvin, 2702, 6535, transitionSec, tierDRgbIfWarm);
        }

        static void Apply(string scene, string why)
        {
            string tok = ReadToken();
            if (tok.Length == 0) return;
            HashSet<string> online = OnlineSet(tok);

            if (scene == "toggle")
            {
                bool anyOn = AnyOfficeLightOn(tok);
                scene = anyOn ? "off" : "bright";
            }

            if (scene == "off")
            {
                Interlocked.Increment(ref showroomGen);
                TryCallService(tok, "script", "office_glow_off", "{}");
                List<string> onList = PickOnline(online, AllOfficeLights);
                if (onList.Count > 0) TryCallService(tok, "light", "turn_off", "{\"entity_id\":" + JsonArray(onList) + ",\"transition\":1}");
            }
            else if (scene == "race")
            {
                // Zero-glare race cockpit: main overhead off, subtle 15% warm ambient glow, and auto-pause Office HomePod/Apple TV
                TryCallService(tok, "media_player", "media_pause", "{\"entity_id\":\"" + OfficeMedia + "\"}");
                ApplyTiers(tok, online, 0, 15, 15, 10, 2700, 1, null);
            }
            else if (scene == "showroom")
            {
                // Synchronized Weissach/Maranello friend-demo arrival choreography (aborts cleanly if driving starts)
                int gen = Interlocked.Increment(ref showroomGen);
                int hr = DateTime.Now.Hour;
                bool quiet = (hr >= 23 || hr < 7);
                string theme = (RigPage.Theme ?? "atelier").Trim().ToLowerInvariant();
                int k = theme == "silverstone" ? 4000 : theme == "chrono" ? 2900 : theme == "monza" ? 2200 : 2700;
                string warmRgb = theme == "monza" ? "[255,138,45]" : null;

                // T+0.0 s: architectural low charcoal dim + safe HomePod volume cap (0.28)
                ApplyTiers(tok, online, 0, 8, 8, 8, Math.Min(k, 2700), 1, "[255,152,60]");
                if (!quiet)
                {
                    TryCallService(tok, "media_player", "volume_set", "{\"entity_id\":\"" + OfficeMedia + "\",\"volume_level\":0.28}");
                    TryCallService(tok, "media_player", "media_play", "{\"entity_id\":\"" + OfficeMedia + "\"}");
                }
                if (!Program.IsDriving) Showcase.Request();

                // T+2.0..6.5 s: 5-step architectural pit-garage ramp synced with the 5-light gantry
                int[] steps = quiet ? new[] { 10, 14, 18, 22, 26 } : new[] { 12, 20, 28, 36, 44 };
                for (int i = 0; i < steps.Length; i++)
                {
                    Thread.Sleep(1000);
                    if (Program.IsDriving || showroomGen != gen) return;
                    SetColorTempGroup(tok, online, TierB, steps[i], k, 2000, 4000, 1, null);
                    SetColorTempGroup(tok, online, TierC, steps[i], k, 2000, 9009, 1, null);
                    SetColorTempGroup(tok, online, TierD, steps[i], k, 2702, 6535, 1, warmRgb);
                }
                Thread.Sleep(900);
                if (Program.IsDriving || showroomGen != gen) return;
                // T+7.0 s: settle into full architectural theme spotlighting
                ApplyThemeLights(tok, online, theme, quiet);
            }
            else if (scene.StartsWith("theme_", StringComparison.Ordinal))
            {
                ApplyThemeLights(tok, online, scene.Substring(6), false);
            }
            else if (scene == "music_play") { TryCallService(tok, "media_player", "media_play", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_pause") { TryCallService(tok, "media_player", "media_pause", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_toggle") { TryCallService(tok, "media_player", "media_play_pause", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_next") { TryCallService(tok, "media_player", "media_next_track", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_vol_up") { TryCallService(tok, "media_player", "volume_up", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "music_vol_down") { TryCallService(tok, "media_player", "volume_down", "{\"entity_id\":\"" + OfficeMedia + "\"}"); }
            else if (scene == "ignition")
            {
                ApplyThemeLights(tok, online, RigPage.Theme, false);
            }
            else if (scene == "dim")
            {
                ApplyTiers(tok, online, 0, 35, 35, 30, 2400, 1, "[255,152,60]");
            }
            else if (scene == "bright")
            {
                ApplyTiers(tok, online, 100, 100, 85, 85, 3500, 1, null);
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

        static void ApplyThemeLights(string tok, HashSet<string> online, string theme, bool quiet)
        {
            int cap = quiet ? 25 : 100;
            Func<int, int> cl = delegate (int v) { return Math.Min(v, cap); };
            if (theme == "silverstone")
            {
                // Clamped to 4000 K (office_ambient_1..3 max_color_temp_kelvin = 4000) so all sides match
                ApplyTiers(tok, online, 0, cl(45), cl(45), cl(50), 4000, 1, null);
            }
            else if (theme == "chrono")
            {
                ApplyTiers(tok, online, cl(15), cl(55), cl(55), cl(60), 2900, 1, null);
            }
            else if (theme == "monza")
            {
                // Tier D min is 2702 K, so send matched warm amber RGB [255,138,45] to match 2200 K side lights
                ApplyTiers(tok, online, 0, cl(35), cl(35), cl(40), 2200, 1, "[255,138,45]");
            }
            else
            {
                // Scuderia Atelier (default): warm smoked architectural gold
                ApplyTiers(tok, online, cl(20), cl(65), cl(65), cl(70), 2700, 1, null);
            }
        }

        static bool AnyOfficeLightOn(string tok)
        {
            string raw = GetStatesRaw(tok);
            if (string.IsNullOrEmpty(raw)) return false;
            return Regex.IsMatch(raw, "\"entity_id\"\\s*:\\s*\"light\\.(office_|smart_led_bulb)[^\"]+\"[^\\}]+?\"state\"\\s*:\\s*\"on\"");
        }

        static void TryCallService(string tok, string domain, string service, string jsonBody)
        {
            try { CallService(tok, domain, service, jsonBody); }
            catch (Exception ex) { Log.W("room: " + domain + "." + service + " failed: " + ex.Message); }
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
            string sc, err; long at; int unavail;
            lock (gate) { sc = lastScene; err = lastErr; at = lastAtMs; unavail = unavailableCount; }
            StringBuilder sb = new StringBuilder("{");
            sb.Append("\"configured\":").Append(cfg ? "true" : "false")
              .Append(",\"url\":").Append(Json_.S(BaseUrl))
              .Append(",\"auto\":").Append(Auto ? "true" : "false")
              .Append(",\"scene\":").Append(Json_.S(sc))
              .Append(",\"at\":").Append(at.ToString(CultureInfo.InvariantCulture))
              .Append(",\"error\":").Append(Json_.S(err))
              .Append(",\"unavailableLights\":").Append(unavail.ToString(CultureInfo.InvariantCulture))
              .Append(",\"scenes\":[\"race\",\"ignition\",\"showroom\",\"bright\",\"dim\",\"off\",\"toggle\",\"music_play\",\"music_pause\",\"music_toggle\",\"music_next\",\"music_vol_up\",\"music_vol_down\"]")
              .Append(",\"mediaEntity\":").Append(Json_.S(OfficeMedia))
              .Append(",\"theme\":").Append(Json_.S(RigPage.Theme))
              .Append('}');
            return sb.ToString();
        }
    }
}
