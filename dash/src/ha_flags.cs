// Telemetry-Reactive Home Assistant Flag Wall-Wash & In-Sim Time-of-Day Engine (dash\src\ha_flags.cs):
// Self-contained module called from irdash's tick loop (HaFlags.Tick()) without fighting homeassistant.cs.
//   - Drives ONLY ZoneDesk (light.smart_led_bulb_3, light.smart_led_bulb_4) for peripheral flag wall-wash:
//       Green 2 s surge | Yellow/Caution amber | Meatball/Black deep red | Blue cobalt | Pit Limiter cyan | Checkered gold
//       Strictly rate-limited (<= 2 cmd/s, 550 ms minimum gap), deduplicated, zero spam.
//   - Drives ONLY ZoneAmbient (light.office_ambient_1..3, color_temp_kelvin 2000-4000 K ONLY, NEVER transition or rgb_color)
//     at most every 4 minutes for in-sim Night / Dawn / Daylight ambient dimming.
//   - NEVER touches ZoneOverhead (kept 0% OFF during racing) or virtual light groups.
//   - Uses existing HomeAssistant.BaseUrl + dash\ha.token (never logs or returns the token).
// C# 5 only (Windows' csc).
using System;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;

namespace IRDash
{
    static class HaFlags
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();

        // Physical leaf zones ONLY (mirrors homeassistant.cs; ZoneOverhead is NEVER touched here)
        const string DeskEntitiesJson = "[\"light.smart_led_bulb_3\",\"light.smart_led_bulb_4\"]";
        const string AmbientEntitiesJson = "[\"light.office_ambient_1\",\"light.office_ambient_2\",\"light.office_ambient_3\"]";

        // iRacing SessionFlags & EngineWarnings masks
        const uint MaskCheckered = 0x00000001;
        const uint MaskGreen     = 0x80000004; // green (0x4) + startGo (0x80000000)
        const uint MaskYellow    = 0x0000C148; // yellow (0x8) | debris (0x40) | yellowWaving (0x100) | caution (0x4000) | cautionWaving (0x8000)
        const uint MaskRed       = 0x00000010;
        const uint MaskBlue      = 0x00000020;
        const uint MaskBlack     = 0x00330000; // black (0x10000) | dq (0x20000) | meatball/repair (0x100000) | dq-black (0x200000)
        const uint MaskPitLimit  = 0x00000010; // EngineWarnings: irsdk_pitSpeedLimiter

        const int MinSendGapMs = 550;          // strict <= 2 cmd/s rate limit
        const int GreenSurgeMs = 2000;         // green flag 2 s peripheral surge
        const int AmbientPeriodSec = 240;      // in-sim time-of-day ambient sync every 4 minutes
        const int AmbientStartDelaySec = 10;   // wait 10 s after entering track so HomeAssistant.SessionStarted finishes first

        static bool enabled = true;
        static bool activeSession;
        static DateTime sessionEnteredUtc = DateTime.MinValue;
        static DateTime lastSendUtc = DateTime.MinValue;
        static DateTime lastAmbientUtc = DateTime.MinValue;
        static DateTime greenStartedUtc = DateTime.MinValue;
        static bool wasGreen;

        static string activeFlag = "idle";
        static string lastDeskKey = "";
        static string lastAmbientKey = "";
        static string activeTimeBucket = "";
        static string lastErr = "";
        static int commandsSent;
        static volatile bool workerBusy;
        static Thread loopThread;

        // Test seams (never used in production)
        public static Action<string, string, string> TestServiceCall;
        public static Func<DateTime> TestClock;

        static DateTime UtcNow() { return TestClock != null ? TestClock() : DateTime.UtcNow; }

        // Dedicated 250 ms background loop so 2 s Green surges and Yellow/Meatball flags react in <300 ms
        public static void Start()
        {
            lock (gate)
            {
                if (loopThread != null) return;
                loopThread = new Thread(delegate ()
                {
                    while (true)
                    {
                        Thread.Sleep(250);
                        try { Tick(); } catch { }
                    }
                });
                loopThread.IsBackground = true;
                loopThread.Priority = ThreadPriority.BelowNormal;
                loopThread.Name = "HaFlagsLoop";
                loopThread.Start();
            }
        }

        public static bool Handles(string c) { return string.Equals(c, "haflags", StringComparison.OrdinalIgnoreCase); }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            string arg = (a ?? "").Trim().ToLowerInvariant();
            if (arg == "on" || arg == "1" || arg == "true") { Toggle(true); return true; }
            if (arg == "off" || arg == "0" || arg == "false") { Toggle(false); return true; }
            if (arg == "toggle") { Toggle(!Enabled); return true; }
            return false;
        }

        public static bool Enabled
        {
            get { lock (gate) return enabled; }
        }

        public static void Toggle(bool on)
        {
            lock (gate)
            {
                enabled = on;
                if (!on)
                {
                    activeFlag = "off";
                    lastDeskKey = "";
                    lastAmbientKey = "";
                    wasGreen = false;
                }
                else
                {
                    activeFlag = "idle";
                    lastDeskKey = "";
                }
            }
            Log.W("ha_flags: " + (on ? "enabled" : "disabled"));
        }

        // Called periodically from HaFlagsLoop (250 ms) — non-blocking; HTTP runs on a single background thread
        public static void Tick()
        {
            if (!Enabled) return;
            if (TestServiceCall == null && (!HomeAssistant.Configured || !HomeAssistant.Auto)) return;

            Frame f = Sdk.Latest;
            bool onTrack = f != null && f.Connected && f.Num("IsOnTrack") != 0 && f.Num("IsReplayPlaying") == 0;
            DateTime now = UtcNow();

            if (!onTrack)
            {
                bool sendCalm = false;
                lock (gate)
                {
                    if (activeSession)
                    {
                        if (lastDeskKey.Length > 0 && lastDeskKey != "calm" && !workerBusy)
                        {
                            sendCalm = true;
                            lastSendUtc = now;
                        }
                        activeSession = false;
                        activeFlag = "idle";
                        lastDeskKey = "";
                        lastAmbientKey = "";
                        activeTimeBucket = "";
                        wasGreen = false;
                        greenStartedUtc = DateTime.MinValue;
                    }
                }
                if (sendCalm)
                {
                    string calmBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":10,\"color_temp_kelvin\":2700,\"transition\":1}";
                    Dispatch("light", "turn_on", calmBody, "flag:calm", null, null);
                }
                return;
            }

            uint flags = unchecked((uint)(long)f.Num("SessionFlags"));
            bool onPit = f.Num("OnPitRoad") != 0;
            uint engWarn = unchecked((uint)(long)f.Num("EngineWarnings"));
            bool pitLimiter = onPit || (engWarn & MaskPitLimit) != 0;
            double todSec = f.SessionTimeOfDay();
            bool hasTod = Sdk.Has(f, "SessionTimeOfDay");

            string deskState, deskBody;
            string ambBucket = null, ambBody = null;
            bool sendDesk = false, sendAmb = false;

            lock (gate)
            {
                if (!activeSession)
                {
                    activeSession = true;
                    sessionEnteredUtc = now;
                    lastDeskKey = "";
                    lastAmbientKey = "";
                    lastAmbientUtc = DateTime.MinValue;
                    wasGreen = false;
                }

                // Determine target peripheral desk flag state
                bool greenBit = (flags & MaskGreen) != 0;
                if (greenBit && !wasGreen) greenStartedUtc = now;
                wasGreen = greenBit;
                bool greenSurgeActive = greenBit && (now - greenStartedUtc).TotalMilliseconds <= GreenSurgeMs;

                ResolveDeskState(flags, pitLimiter, greenSurgeActive, out deskState, out deskBody);
                activeFlag = deskState;

                // Rate limit check (<= 2 cmd/s) + deduplication
                bool rateOk = (now - lastSendUtc).TotalMilliseconds >= MinSendGapMs;

                // Only send "calm" baseline if we had previously shown a colored flag (don't fight HomeAssistant.SessionStarted)
                bool needDeskChange = deskState != lastDeskKey && !(deskState == "calm" && lastDeskKey.Length == 0);
                if (needDeskChange && rateOk && !workerBusy)
                {
                    sendDesk = true;
                    lastSendUtc = now;
                }
                else if (hasTod && rateOk && !workerBusy &&
                         (now - sessionEnteredUtc).TotalSeconds >= AmbientStartDelaySec &&
                         (lastAmbientUtc == DateTime.MinValue || (now - lastAmbientUtc).TotalSeconds >= AmbientPeriodSec))
                {
                    ResolveAmbientTimeOfDay(todSec, out ambBucket, out ambBody);
                    activeTimeBucket = ambBucket;
                    lastAmbientUtc = now;
                    if (ambBucket != lastAmbientKey)
                    {
                        sendAmb = true;
                        lastSendUtc = now;
                    }
                }
            }

            if (sendDesk) Dispatch("light", "turn_on", deskBody, "flag:" + deskState, deskState, null);
            else if (sendAmb) Dispatch("light", "turn_on", ambBody, "tod:" + ambBucket, null, ambBucket);
        }

        static void ResolveDeskState(uint flags, bool pitLimiter, bool greenSurge, out string state, out string jsonBody)
        {
            // Priority order: Black/Meatball > Red > Checkered > Yellow/Caution > Blue > Pit Limiter > Green 2s surge > Calm
            if ((flags & MaskBlack) != 0)
            {
                state = (flags & 0x100000) != 0 ? "meatball" : "black";
                jsonBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":65,\"rgb_color\":[220,18,18],\"transition\":0}";
                return;
            }
            if ((flags & MaskRed) != 0)
            {
                state = "red";
                jsonBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":65,\"rgb_color\":[255,20,20],\"transition\":0}";
                return;
            }
            if ((flags & MaskCheckered) != 0)
            {
                state = "checkered";
                jsonBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":55,\"rgb_color\":[255,196,40],\"transition\":1}";
                return;
            }
            if ((flags & MaskYellow) != 0)
            {
                state = "yellow";
                jsonBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":55,\"rgb_color\":[255,165,0],\"transition\":0}";
                return;
            }
            if ((flags & MaskBlue) != 0)
            {
                state = "blue";
                jsonBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":55,\"rgb_color\":[20,95,255],\"transition\":0}";
                return;
            }
            if (pitLimiter)
            {
                state = "pit_limiter";
                jsonBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":45,\"rgb_color\":[0,210,235],\"transition\":0}";
                return;
            }
            if (greenSurge)
            {
                state = "green";
                jsonBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":55,\"rgb_color\":[20,225,85],\"transition\":0}";
                return;
            }
            // Calm race cockpit desk baseline (matches HomeAssistant.Apply "race" scene)
            state = "calm";
            jsonBody = "{\"entity_id\":" + DeskEntitiesJson + ",\"brightness_pct\":10,\"color_temp_kelvin\":2700,\"transition\":1}";
        }

        // ZoneAmbient: STRICTLY color_temp_kelvin (2000-4000 K) + brightness_pct ONLY; NEVER transition or rgb_color!
        static void ResolveAmbientTimeOfDay(double secOfDay, out string bucket, out string jsonBody)
        {
            double s = secOfDay % 86400.0;
            if (s < 0) s += 86400.0;
            double hr = s / 3600.0;
            int pct, kelvin;
            if (hr < 5.5 || hr >= 20.5)
            {
                bucket = "night"; pct = 8; kelvin = 2000;
            }
            else if (hr < 7.5 || hr >= 18.5)
            {
                bucket = hr < 12.0 ? "dawn" : "dusk"; pct = 14; kelvin = 2400;
            }
            else if (hr < 10.0 || hr >= 16.0)
            {
                bucket = "golden"; pct = 18; kelvin = 2900;
            }
            else
            {
                bucket = "daylight"; pct = 22; kelvin = 3600;
            }
            jsonBody = "{\"entity_id\":" + AmbientEntitiesJson + ",\"brightness_pct\":" + pct.ToString(Inv) + ",\"color_temp_kelvin\":" + kelvin.ToString(Inv) + "}";
        }

        static void Dispatch(string domain, string service, string jsonBody, string label, string commitDeskKey, string commitAmbKey)
        {
            if (TestServiceCall != null)
            {
                try
                {
                    TestServiceCall(domain, service, jsonBody);
                    lock (gate)
                    {
                        commandsSent++;
                        lastErr = "";
                        if (commitDeskKey != null) lastDeskKey = commitDeskKey;
                        if (commitAmbKey != null) lastAmbientKey = commitAmbKey;
                    }
                }
                catch (Exception ex) { lock (gate) { lastErr = ex.Message; if (commitDeskKey != null) lastDeskKey = ""; } }
                return;
            }

            workerBusy = true;
            Thread t = new Thread(delegate ()
            {
                try
                {
                    string tok = ReadToken();
                    if (tok.Length <= 10) return;
                    CallService(tok, domain, service, jsonBody);
                    lock (gate)
                    {
                        commandsSent++;
                        lastErr = "";
                        if (commitDeskKey != null) lastDeskKey = commitDeskKey;
                        if (commitAmbKey != null) lastAmbientKey = commitAmbKey;
                    }
                }
                catch (Exception ex)
                {
                    lock (gate)
                    {
                        lastErr = label + ": " + ex.Message;
                        if (commitDeskKey != null) lastDeskKey = "";
                        if (commitAmbKey != null) lastAmbientKey = "";
                    }
                    RigState.LogOnce("ha_flags " + label, "ha_flags: " + label + " failed: " + ex.Message);
                }
                finally
                {
                    workerBusy = false;
                }
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "HaFlags"; t.Start();
        }

        static string ReadToken()
        {
            try
            {
                string f = !string.IsNullOrEmpty(HomeAssistant.TokenFileOverride)
                    ? HomeAssistant.TokenFileOverride
                    : Path.Combine(Path.GetDirectoryName(Voice.IniPath ?? RigPage.IniPath ?? YouTube.IniFile ?? Path.Combine(Program.RootDir, @"dash\irdash.ini")) ?? "", "ha.token");
                if (!File.Exists(f)) return "";
                return File.ReadAllText(f, Encoding.UTF8).Trim();
            }
            catch { return ""; }
        }

        static void CallService(string tok, string domain, string service, string jsonBody)
        {
            string url = (HomeAssistant.BaseUrl ?? "http://192.168.7.45").TrimEnd('/') + "/api/services/" + domain + "/" + service;
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "POST";
            req.ContentType = "application/json";
            req.Timeout = 2500;
            req.ReadWriteTimeout = 2500;
            req.Proxy = null;
            req.Headers["Authorization"] = "Bearer " + tok;
            byte[] data = Encoding.UTF8.GetBytes(jsonBody);
            req.ContentLength = data.Length;
            using (Stream s = req.GetRequestStream()) s.Write(data, 0, data.Length);
            using (HttpWebResponse r = (HttpWebResponse)req.GetResponse()) { }
        }

        public static string StatusJson()
        {
            bool en, act;
            string fl, tod, err, dk, ak;
            int sent;
            lock (gate)
            {
                en = enabled; act = activeSession; fl = activeFlag; tod = activeTimeBucket;
                err = lastErr; sent = commandsSent; dk = lastDeskKey; ak = lastAmbientKey;
            }
            return "{\"enabled\":" + (en ? "true" : "false")
                 + ",\"configured\":" + (HomeAssistant.Configured ? "true" : "false")
                 + ",\"activeSession\":" + (act ? "true" : "false")
                 + ",\"flag\":" + Json_.S(fl)
                 + ",\"deskState\":" + Json_.S(dk)
                 + ",\"timeOfDay\":" + Json_.S(tod)
                 + ",\"ambientState\":" + Json_.S(ak)
                 + ",\"commandsSent\":" + sent.ToString(Inv)
                 + ",\"rateLimitMs\":" + MinSendGapMs.ToString(Inv)
                 + ",\"ambientPeriodSec\":" + AmbientPeriodSec.ToString(Inv)
                 + ",\"error\":" + Json_.S(err) + "}";
        }
    }
}
