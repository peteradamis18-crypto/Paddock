// Home Assistant local LAN room automation (dash\src\homeassistant.cs):
// Controls Peter's office lights (3 physical leaf zones ONLY — never virtual group wrappers) & Office HomePod via http://192.168.7.45.
// Token lives privately in dash\ha.token (gitignored, never logged or returned in HTTP responses).
//   ZoneOverhead : light.smart_led_bulb, light.smart_led_bulb_2 (RGB + color_temp 2000-9009 K + transition; STRICTLY 0% OFF in race)
//   ZoneAmbient  : light.office_ambient_1, light.office_ambient_2, light.office_ambient_3 (color_temp 2000-4000 K ONLY; NEVER transition or rgb_color)
//   ZoneDesk     : light.smart_led_bulb_3, light.smart_led_bulb_4 (RGB + color_temp 2702-6535 K + transition)
//   GET  /api/room                  -> {"configured":bool,"url":"...","scene":"...","auto":bool,"unavailableLights":int,"error":"...",...}
//   GET  /api/do?c=room&a=<scene>   -> race | ignition | showroom | bright | dim | off | toggle | music_*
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
        const string RetryOverheadScript = "script.office_retry_overheads";
        const string GlowPowerBool = "input_boolean.office_glow_power";

        // 3 physical leaf zones ONLY (virtual wrappers light.office_main_lights, light.office_glow, light.office_desk_lights are never called):
        static readonly string[] ZoneOverhead = { "light.smart_led_bulb", "light.smart_led_bulb_2" };
        static readonly string[] ZoneAmbient  = { "light.office_ambient_1", "light.office_ambient_2", "light.office_ambient_3" };
        static readonly string[] ZoneDesk     = { "light.smart_led_bulb_3", "light.smart_led_bulb_4" };
        static readonly string[] AllOfficeLights = {
            "light.smart_led_bulb", "light.smart_led_bulb_2",
            "light.office_ambient_1", "light.office_ambient_2", "light.office_ambient_3",
            "light.smart_led_bulb_3", "light.smart_led_bulb_4"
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
        static bool wasPlaying = false;
        static string pendingScene;
        static string pendingWhy;
        static bool workerRunning;

        public static bool Handles(string c) { return string.Equals(c, "room", StringComparison.OrdinalIgnoreCase); }

        public static void Init()
        {
            try
            {
                string ini = Program.IniFile;
                if (string.IsNullOrEmpty(ini) || !File.Exists(ini)) return;
                foreach (string raw in File.ReadAllLines(ini))
                {
                    string t = raw.Trim();
                    if (t.Length == 0 || t.StartsWith(";") || t.StartsWith("#")) continue;
                    int e = t.IndexOf('=');
                    if (e <= 0) continue;
                    if (string.Equals(t.Substring(0, e).Trim(), "ha_auto", StringComparison.OrdinalIgnoreCase))
                    {
                        Auto = t.Substring(e + 1).Trim() != "0";
                        break;
                    }
                }
            }
            catch { }
        }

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
            if (scene == "auto" || scene == "auto_toggle" || scene == "auto_on" || scene == "auto_off")
            {
                bool next = scene == "auto_on" ? true : scene == "auto_off" ? false : !Auto;
                Auto = next;
                if (!string.IsNullOrEmpty(Program.IniFile))
                    Config.SetKey(Program.IniFile, "ha_auto", Auto ? "1" : "0");
                Log.W("room: auto-scene " + (Auto ? "on" : "off"));
                return true;
            }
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
            if (scene != "showroom") Interlocked.Increment(ref showroomGen);
            bool start = false;
            lock (gate)
            {
                pendingScene = scene;
                pendingWhy = why;
                if (!workerRunning) { workerRunning = true; start = true; }
            }
            if (!start) return;
            Thread t = new Thread(WorkerLoop);
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "RoomHA"; t.Start();
        }

        static void WorkerLoop()
        {
            while (true)
            {
                string sc, wh;
                lock (gate)
                {
                    if (pendingScene == null) { workerRunning = false; return; }
                    sc = pendingScene; wh = pendingWhy;
                    pendingScene = null; pendingWhy = null;
                }
                try { Apply(sc, wh); }
                catch (Exception ex) { lock (gate) lastErr = ex.Message; Log.W("room: " + sc + " failed: " + ex.Message); }
            }
        }

        static string GetCachedStatesRaw(string tok)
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
            return raw;
        }

        static HashSet<string> OnlineSet(string raw)
        {
            HashSet<string> online = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (string.IsNullOrEmpty(raw))
            {
                // Fallback if /api/states timed out: assume all 3 physical leaf zones are online
                foreach (string e in AllOfficeLights) online.Add(e);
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

        static bool IsEntityState(string raw, string entityId, string state)
        {
            if (string.IsNullOrEmpty(raw)) return false;
            Match m = Regex.Match(raw, "\"entity_id\"\\s*:\\s*\"" + Regex.Escape(entityId) + "\"[^\\}]{0,300}\"state\"\\s*:\\s*\"([^\"]+)\"");
            return m.Success && string.Equals(m.Groups[1].Value, state, StringComparison.OrdinalIgnoreCase);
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

        // Stop HA's overhead retry loop and mirror input_boolean.office_glow_power so Lutron Picos stay synced without fighting Paddock.
        static void PrepSceneAndSyncGlow(string tok, bool glowOn)
        {
            TryCallService(tok, "script", "turn_off", "{\"entity_id\":\"" + RetryOverheadScript + "\"}");
            TryCallService(tok, "input_boolean", glowOn ? "turn_on" : "turn_off", "{\"entity_id\":\"" + GlowPowerBool + "\"}");
        }

        // ZoneAmbient (office_ambient_1..3): color_temp_kelvin 2000..4000 K ONLY — NEVER send transition or rgb_color!
        static void SetZoneAmbient(string tok, HashSet<string> online, int pct, int kelvin)
        {
            List<string> list = PickOnline(online, ZoneAmbient);
            if (list.Count == 0) return;
            if (pct <= 0)
            {
                TryCallService(tok, "light", "turn_off", "{\"entity_id\":" + JsonArray(list) + "}");
                return;
            }
            int k = Math.Max(2000, Math.Min(4000, kelvin));
            TryCallService(tok, "light", "turn_on", "{\"entity_id\":" + JsonArray(list) + ",\"brightness_pct\":" + pct + ",\"color_temp_kelvin\":" + k + "}");
        }

        // ZoneOverhead & ZoneDesk (Govee/RGB+CT bulbs): support brightness_pct, color_temp_kelvin, rgb_color, and transition.
        static void SetZoneColorBulb(string tok, HashSet<string> online, string[] zone, int pct, int kelvin, int minK, int maxK, int transitionSec, string fallbackRgb)
        {
            List<string> list = PickOnline(online, zone);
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

        // Apply coordinated 3-zone physical lighting: PrepSceneAndSyncGlow first, then ZoneOverhead, ZoneAmbient, ZoneDesk.
        static void ApplyZones(string tok, HashSet<string> online, int overheadPct, int ambientPct, int deskPct, int kelvin, int transitionSec, string deskRgbIfWarm)
        {
            bool glowOn = (ambientPct > 0 || deskPct > 0 || overheadPct > 0);
            PrepSceneAndSyncGlow(tok, glowOn);
            SetZoneColorBulb(tok, online, ZoneOverhead, overheadPct, kelvin, 2000, 9009, transitionSec, null);
            SetZoneAmbient(tok, online, ambientPct, kelvin);
            SetZoneColorBulb(tok, online, ZoneDesk, deskPct, kelvin, 2702, 6535, transitionSec, deskRgbIfWarm);
        }

        static void ThemeTargets(string theme, bool quiet, out int overheadPct, out int ambientPct, out int deskPct, out int kelvin, out string deskRgb)
        {
            int cap = quiet ? 25 : 100;
            Func<int, int> cl = delegate (int v) { return Math.Min(v, cap); };
            if (theme == "silverstone")
            {
                overheadPct = 0; ambientPct = cl(45); deskPct = cl(50); kelvin = 4000; deskRgb = null;
            }
            else if (theme == "chrono")
            {
                overheadPct = cl(15); ambientPct = cl(55); deskPct = cl(60); kelvin = 2900; deskRgb = null;
            }
            else if (theme == "monza")
            {
                // ZoneDesk min is 2702 K, so send matched warm amber RGB [255,138,45] to match 2200 K ambient lights
                overheadPct = 0; ambientPct = cl(35); deskPct = cl(40); kelvin = 2200; deskRgb = "[255,138,45]";
            }
            else
            {
                // Scuderia Atelier (default): warm smoked architectural gold
                overheadPct = cl(20); ambientPct = cl(65); deskPct = cl(70); kelvin = 2700; deskRgb = null;
            }
        }

        static void Apply(string scene, string why)
        {
            string tok = ReadToken();
            if (tok.Length == 0) return;

            lock (gate) lastErr = "";
            string raw = GetCachedStatesRaw(tok);
            HashSet<string> online = OnlineSet(raw);

            if (scene == "toggle")
            {
                bool anyOn = AnyOfficeLightOn(raw);
                scene = anyOn ? "off" : "bright";
            }

            if (scene == "off")
            {
                Interlocked.Increment(ref showroomGen);
                PrepSceneAndSyncGlow(tok, false);
                SetZoneColorBulb(tok, online, ZoneOverhead, 0, 2700, 2000, 9009, 1, null);
                SetZoneAmbient(tok, online, 0, 2700);
                SetZoneColorBulb(tok, online, ZoneDesk, 0, 2700, 2702, 6535, 1, null);
            }
            else if (scene == "race")
            {
                // Track HomePod playing state before pausing so we never send blind media_play to an idle HomePod
                bool playingNow = IsEntityState(raw, OfficeMedia, "playing");
                lock (gate) wasPlaying = playingNow;
                if (playingNow)
                    TryCallService(tok, "media_player", "media_pause", "{\"entity_id\":\"" + OfficeMedia + "\"}");
                // Zero-glare race cockpit: ZoneOverhead STRICTLY 0% OFF, subtle 15% warm ambient & 10% desk glow
                ApplyZones(tok, online, 0, 15, 10, 2700, 1, null);
            }
            else if (scene == "showroom")
            {
                // Synchronized Weissach/Maranello friend-demo arrival choreography (aborts cleanly if driving starts)
                int gen = Interlocked.Increment(ref showroomGen);
                int hr = DateTime.Now.Hour;
                bool quiet = (hr >= 23 || hr < 7);
                string theme = (RigPage.Theme ?? "atelier").Trim().ToLowerInvariant();
                int ohTgt, ambTgt, deskTgt, k; string deskRgb;
                ThemeTargets(theme, quiet, out ohTgt, out ambTgt, out deskTgt, out k, out deskRgb);

                // T+0.0 s: prep scripts, single Oasis (ZoneAmbient) call directly at theme level (no transition),
                // low architectural charcoal dim on Govee bulbs, and trigger Showcase WITHOUT Ignition room-lights collision!
                PrepSceneAndSyncGlow(tok, true);
                SetZoneAmbient(tok, online, ambTgt, k);
                SetZoneColorBulb(tok, online, ZoneOverhead, 0, Math.Min(k, 2700), 2000, 9009, 1, null);
                SetZoneColorBulb(tok, online, ZoneDesk, 8, Math.Min(k, 2700), 2702, 6535, 1, "[255,152,60]");
                if (!quiet)
                {
                    TryCallService(tok, "media_player", "volume_set", "{\"entity_id\":\"" + OfficeMedia + "\",\"volume_level\":0.28}");
                    TryCallService(tok, "media_player", "media_play", "{\"entity_id\":\"" + OfficeMedia + "\"}");
                }
                if (!Program.IsDriving) Showroom.Do("showroom", "start");

                // T+1.0 s: single smooth 5 s Govee transition into full theme spotlighting (instead of 15 rapid calls)
                Thread.Sleep(1000);
                if (Program.IsDriving || showroomGen != gen) return;
                SetZoneColorBulb(tok, online, ZoneOverhead, ohTgt, k, 2000, 9009, 5, null);
                SetZoneColorBulb(tok, online, ZoneDesk, deskTgt, k, 2702, 6535, 5, deskRgb);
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
                bool resumeMedia = false;
                lock (gate) { if (why == "session end" && wasPlaying) { resumeMedia = true; wasPlaying = false; } }
                if (resumeMedia) TryCallService(tok, "media_player", "media_play", "{\"entity_id\":\"" + OfficeMedia + "\"}");
            }
            else if (scene == "dim")
            {
                ApplyZones(tok, online, 0, 35, 30, 2400, 1, "[255,152,60]");
            }
            else if (scene == "bright")
            {
                ApplyZones(tok, online, 100, 85, 85, 3500, 1, null);
            }

            lock (gate)
            {
                lastScene = scene;
                lastAtMs = (long)(DateTime.UtcNow - new DateTime(1970, 1, 1)).TotalMilliseconds;
                cachedAt = DateTime.MinValue;
            }
            Log.W("room: applied scene '" + scene + "' (" + why + ")");
        }

        static void ApplyThemeLights(string tok, HashSet<string> online, string theme, bool quiet)
        {
            int ohPct, ambPct, deskPct, kelvin; string deskRgb;
            ThemeTargets((theme ?? "atelier").Trim().ToLowerInvariant(), quiet, out ohPct, out ambPct, out deskPct, out kelvin, out deskRgb);
            ApplyZones(tok, online, ohPct, ambPct, deskPct, kelvin, 1, deskRgb);
        }

        static bool AnyOfficeLightOn(string raw)
        {
            if (string.IsNullOrEmpty(raw)) return false;
            for (int i = 0; i < AllOfficeLights.Length; i++)
                if (IsEntityState(raw, AllOfficeLights[i], "on")) return true;
            return false;
        }

        static void TryCallService(string tok, string domain, string service, string jsonBody)
        {
            try { CallService(tok, domain, service, jsonBody); }
            catch (Exception ex)
            {
                string msg = domain + "." + service + ": " + ex.Message;
                lock (gate) lastErr = msg;
                Log.W("room: " + msg);
            }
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
            catch (Exception ex)
            {
                lock (gate) lastErr = "GET /api/states: " + ex.Message;
                return "";
            }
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
