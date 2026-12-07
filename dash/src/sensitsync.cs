// Phase 4 Per-Car Automatic SensitHaptics Sync & Unified Rig Audit (dash\src\sensitsync.cs):
// Automatically adapts Peter's SensitHaptics MTC-P Extreme seat-bottom routing on http://127.0.0.1:4884
// whenever he switches car class in iRacing (gt | tcr | formula | oval) with zero clicks.
//   GET /api/do?c=haptics&a=gt|tcr|formula|oval   -> manual override
//   GET /api/audit                                -> unified Command & Audit JSON across every rig & room subsystem
// C# 5 only (Windows' csc).
using System;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;

namespace IRDash
{
    static class SensitSync
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        public const string BaseUrl = "http://127.0.0.1:4884";
        public const string ProfileUuid = "2c20668a-f27c-41c5-a98d-a8f0f6a4f798";

        static string activeClass = "gt";
        static string lastCar = "";
        static string lastErr = "";
        static long updatedAtMs;

        // Test seam: intercepts HTTP POST (url, formBody -> ok)
        public static Func<string, string, bool> TestPost;

        public static bool Handles(string c) { return string.Equals(c, "haptics", StringComparison.OrdinalIgnoreCase); }

        public static string ClassifyCar(string carName)
        {
            string s = (carName ?? "").ToLowerInvariant();
            if (s.Length == 0) return "gt";
            if (s.Contains("tcr") || s.Contains("civic type r") || s.Contains("elantra n") || s.Contains("rs 3 lms") || s.Contains("veloster") || s.Contains("touring"))
                return "tcr";
            if (s.Contains("nascar") || s.Contains("next gen") || s.Contains("xfinity") || s.Contains("arca") || s.Contains("late model") || s.Contains("stock car") || s.Contains("truck"))
                return "oval";
            if (s.Contains("formula") || s.Contains("f1") || s.Contains("f3") || s.Contains("f4") || s.Contains("ir-04") || s.Contains("sf23") || s.Contains("sf lights") || s.Contains("fr2.0") || s.Contains("fr3.5") || s.Contains("w12") || s.Contains("w13") || s.Contains("ff1600") || s.Contains("vee") || s.Contains("skip barber") || s.Contains("dallara") || s.Contains("usf 2000") || s.Contains("pm-18") || s.Contains("lotus 49") || s.Contains("lotus 79"))
                return "formula";
            return "gt";
        }

        public static string BuildEffectSetsJson(string cls)
        {
            double eng = 0.34, shift = 0.22, abs = 0.72, tex = 0.36, imp = 0.76, slip = 0.88, impThresh = 0.42;
            double slipFront = 1.0, slipRearSeat = 1.0, slipRearBack = 0.50;
            if (cls == "tcr")
            {
                // FWD touring: emphasize front thigh traction/wheelspin & kerb bite, tame shift kick
                eng = 0.32; shift = 0.20; abs = 0.72; tex = 0.38; imp = 0.76; slip = 0.90; impThresh = 0.40;
                slipFront = 1.0; slipRearSeat = 0.85; slipRearBack = 0.40;
            }
            else if (cls == "formula")
            {
                // Open-wheel: high road/kerb detail, crisp light shift thud, lower ABS (most open-wheel cars lack ABS)
                eng = 0.30; shift = 0.18; abs = 0.55; tex = 0.44; imp = 0.82; slip = 0.86; impThresh = 0.36;
                slipFront = 1.0; slipRearSeat = 1.0; slipRearBack = 0.45;
            }
            else if (cls == "oval")
            {
                // Stock / oval: steady V8 floor rumble, progressive tire scrub, softer kerbs
                eng = 0.38; shift = 0.20; abs = 0.50; tex = 0.30; imp = 0.68; slip = 0.84; impThresh = 0.48;
                slipFront = 0.95; slipRearSeat = 1.0; slipRearBack = 0.45;
            }

            return "["
              + "{\"effectName\":\"engine\",\"instanceId\":\"18db1ad474090cc0-0\",\"enabled\":true,\"channels\":[{\"channel\":\"mono\",\"zones\":[{\"zoneName\":\"seatMiddleLeft\",\"amplitude\":1.0},{\"zoneName\":\"seatMiddleRight\",\"amplitude\":1.0},{\"zoneName\":\"seatFrontLeft\",\"amplitude\":0.6},{\"zoneName\":\"seatFrontRight\",\"amplitude\":0.6},{\"zoneName\":\"backrestBottomLeft\",\"amplitude\":0.35},{\"zoneName\":\"backrestBottomRight\",\"amplitude\":0.35}]}],\"relativeGain\":1.0,\"params\":{\"carrier_fixed\":false,\"envelope_enabled\":true,\"envelope_freq_max\":54.0,\"envelope_freq_min\":30.0,\"envelope_scale\":true,\"freq_max\":95.0,\"freq_min\":35.0,\"intensity\":" + N(eng) + ",\"load_sensitivity\":0.25,\"rpm_max\":8000.0,\"rpm_min\":1000.0},\"casualParams\":{\"intensity\":" + N(eng) + "},\"selectedPresetId\":\"18db1ad474093434-6\"},"
              + "{\"effectName\":\"gearShift\",\"instanceId\":\"18db1ad474091b34-1\",\"enabled\":true,\"channels\":[{\"channel\":\"mono\",\"zones\":[{\"zoneName\":\"seatMiddleLeft\",\"amplitude\":0.85},{\"zoneName\":\"seatMiddleRight\",\"amplitude\":0.85},{\"zoneName\":\"backrestBottomLeft\",\"amplitude\":0.45},{\"zoneName\":\"backrestBottomRight\",\"amplitude\":0.45}]}],\"relativeGain\":1.0,\"params\":{\"frequency\":45.0,\"intensity\":" + N(shift) + "},\"casualParams\":{\"frequency\":45.0,\"intensity\":" + N(shift) + "},\"selectedPresetId\":\"18db1ad474093a10-7\"},"
              + "{\"effectName\":\"abs\",\"instanceId\":\"18db1ad474091df0-2\",\"enabled\":true,\"channels\":[{\"channel\":\"mono\",\"zones\":[{\"zoneName\":\"seatFrontLeft\",\"amplitude\":1.0},{\"zoneName\":\"seatFrontRight\",\"amplitude\":1.0},{\"zoneName\":\"seatMiddleLeft\",\"amplitude\":0.7},{\"zoneName\":\"seatMiddleRight\",\"amplitude\":0.7},{\"zoneName\":\"backrestMiddleLeft\",\"amplitude\":0.25},{\"zoneName\":\"backrestMiddleRight\",\"amplitude\":0.25}]}],\"relativeGain\":1.0,\"params\":{\"intensity\":" + N(abs) + "},\"casualParams\":{\"intensity\":" + N(abs) + "},\"selectedPresetId\":\"18db1ad474093ba0-8\"},"
              + "{\"effectName\":\"roadTexture\",\"instanceId\":\"18db1ad4740923cc-3\",\"enabled\":true,\"channels\":[{\"channel\":\"front_left\",\"zones\":[{\"zoneName\":\"seatFrontLeft\",\"amplitude\":1.0},{\"zoneName\":\"seatMiddleLeft\",\"amplitude\":0.85}]},{\"channel\":\"front_right\",\"zones\":[{\"zoneName\":\"seatFrontRight\",\"amplitude\":1.0},{\"zoneName\":\"seatMiddleRight\",\"amplitude\":0.85}]},{\"channel\":\"back_left\",\"zones\":[{\"zoneName\":\"seatMiddleLeft\",\"amplitude\":0.9},{\"zoneName\":\"backrestBottomLeft\",\"amplitude\":0.4},{\"zoneName\":\"backrestMiddleLeft\",\"amplitude\":0.3}]},{\"channel\":\"back_right\",\"zones\":[{\"zoneName\":\"seatMiddleRight\",\"amplitude\":0.9},{\"zoneName\":\"backrestBottomRight\",\"amplitude\":0.4},{\"zoneName\":\"backrestMiddleRight\",\"amplitude\":0.3}]}],\"relativeGain\":1.0,\"params\":{\"base_intensity\":" + N(tex) + ",\"grain_duration_ms\":20.0,\"grain_freq_hz\":80.0,\"grain_rate_max_hz\":70.0,\"grain_rate_min_hz\":8.0,\"speed_gamma\":2.0,\"speed_max_kmh\":150.0,\"speed_min_kmh\":5.0,\"susp_cutoff_velocity\":1.0,\"susp_gamma\":1.3,\"susp_max_velocity\":0.6224,\"susp_smoothing\":0.85,\"suspension_weight\":0.5},\"casualParams\":{\"base_intensity\":" + N(tex) + ",\"grain_freq_hz\":80.0},\"selectedPresetId\":\"18db1ad474093ccc-9\"},"
              + "{\"effectName\":\"roadImpact\",\"instanceId\":\"18db1ad474092818-4\",\"enabled\":true,\"channels\":[{\"channel\":\"front_left\",\"zones\":[{\"zoneName\":\"seatFrontLeft\",\"amplitude\":1.0},{\"zoneName\":\"seatMiddleLeft\",\"amplitude\":0.75}]},{\"channel\":\"front_right\",\"zones\":[{\"zoneName\":\"seatFrontRight\",\"amplitude\":1.0},{\"zoneName\":\"seatMiddleRight\",\"amplitude\":0.75}]},{\"channel\":\"back_left\",\"zones\":[{\"zoneName\":\"seatMiddleLeft\",\"amplitude\":1.0},{\"zoneName\":\"backrestBottomLeft\",\"amplitude\":0.5},{\"zoneName\":\"backrestMiddleLeft\",\"amplitude\":0.35}]},{\"channel\":\"back_right\",\"zones\":[{\"zoneName\":\"seatMiddleRight\",\"amplitude\":1.0},{\"zoneName\":\"backrestBottomRight\",\"amplitude\":0.5},{\"zoneName\":\"backrestMiddleRight\",\"amplitude\":0.35}]}],\"relativeGain\":1.0,\"params\":{\"axle_suppress_ms\":275.0,\"burst_duration_ms\":90.0,\"cooldown_ms\":20.0,\"diagonal_suppress_ms\":275.0,\"frequency\":35.0,\"gain_gamma\":2.75,\"intensity\":" + N(imp) + ",\"min_gain\":0.65,\"travel_rate_cap\":7.0,\"travel_rate_threshold\":" + N(impThresh) + "},\"casualParams\":{\"frequency\":35.0,\"intensity\":" + N(imp) + "},\"selectedPresetId\":\"18db1ad474093f24-a\"},"
              + "{\"effectName\":\"wheelSlip\",\"instanceId\":\"18db1ad4740932a4-5\",\"enabled\":true,\"channels\":[{\"channel\":\"front_left\",\"zones\":[{\"zoneName\":\"seatFrontLeft\",\"amplitude\":" + N(slipFront) + "}]},{\"channel\":\"front_right\",\"zones\":[{\"zoneName\":\"seatFrontRight\",\"amplitude\":" + N(slipFront) + "}]},{\"channel\":\"back_left\",\"zones\":[{\"zoneName\":\"seatMiddleLeft\",\"amplitude\":" + N(slipRearSeat) + "},{\"zoneName\":\"backrestBottomLeft\",\"amplitude\":" + N(slipRearBack) + "}]},{\"channel\":\"back_right\",\"zones\":[{\"zoneName\":\"seatMiddleRight\",\"amplitude\":" + N(slipRearSeat) + "},{\"zoneName\":\"backrestBottomRight\",\"amplitude\":" + N(slipRearBack) + "}]}],\"relativeGain\":1.0,\"params\":{\"intensity\":" + N(slip) + "},\"casualParams\":{\"intensity\":" + N(slip) + "},\"selectedPresetId\":\"18db1ad474093fec-b\"}"
              + "]";
        }

        static string N(double v) { return v.ToString("0.##", Inv); }

        public static void OnCarChanged(string carName)
        {
            if (string.IsNullOrEmpty(carName)) return;
            string cls = ClassifyCar(carName);
            lock (gate)
            {
                lastCar = carName;
                if (cls == activeClass && updatedAtMs > 0) return;
            }
            ApplyAsync(cls, "auto (" + carName + ")");
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            string cls = (a ?? "").Trim().ToLowerInvariant();
            if (cls != "gt" && cls != "tcr" && cls != "formula" && cls != "oval") return false;
            ApplyAsync(cls, "manual");
            return true;
        }

        static void ApplyAsync(string cls, string why)
        {
            if (TestPost != null) { ApplySync(cls, why); return; }
            Thread t = new Thread(delegate () { ApplySync(cls, why); });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "SensitSync"; t.Start();
        }

        public static bool ApplySync(string cls, string why)
        {
            try
            {
                string json = BuildEffectSetsJson(cls);
                string form = "profile_name=" + Uri.EscapeDataString("GT3 Realistic")
                            + "&author=Peter&vehicle=" + Uri.EscapeDataString(cls.ToUpperInvariant())
                            + "&tags=" + Uri.EscapeDataString("GT3, Realistic, Standalone, " + cls.ToUpperInvariant())
                            + "&effect_sets_json=" + Uri.EscapeDataString(json);
                bool ok1 = PostForm(BaseUrl + "/games/iracing/profiles/new?edit=" + ProfileUuid, form);
                bool ok2 = PostForm(BaseUrl + "/games/iracing/profiles/" + ProfileUuid + "/select", "");
                lock (gate)
                {
                    if (ok1)
                    {
                        activeClass = cls;
                        lastErr = "";
                        updatedAtMs = (long)(DateTime.UtcNow - new DateTime(1970, 1, 1)).TotalMilliseconds;
                    }
                    else lastErr = "Cockpit V2 unreachable";
                }
                if (ok1) Log.W("haptics: synced SensitHaptics to '" + cls + "' (" + why + ")" + (ok2 ? "" : " [select skipped]"));
                return ok1;
            }
            catch (Exception ex)
            {
                lock (gate) lastErr = ex.Message;
                Log.W("haptics: sync '" + cls + "' failed: " + ex.Message);
                return false;
            }
        }

        static bool PostForm(string url, string body)
        {
            if (TestPost != null) return TestPost(url, body);
            try
            {
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "POST";
                req.ContentType = "application/x-www-form-urlencoded";
                req.Timeout = 2500;
                req.ReadWriteTimeout = 2500;
                req.Proxy = null;
                byte[] data = Encoding.UTF8.GetBytes(body ?? "");
                req.ContentLength = data.Length;
                if (data.Length > 0) using (Stream s = req.GetRequestStream()) s.Write(data, 0, data.Length);
                using (HttpWebResponse r = (HttpWebResponse)req.GetResponse()) return (int)r.StatusCode >= 200 && (int)r.StatusCode < 300;
            }
            catch { return false; }
        }

        public static string Json()
        {
            string cls, car, err; long at;
            lock (gate) { cls = activeClass; car = lastCar; err = lastErr; at = updatedAtMs; }
            return "{\"endpoint\":" + Json_.S(BaseUrl)
                 + ",\"class\":" + Json_.S(cls)
                 + ",\"lastCar\":" + Json_.S(car)
                 + ",\"updatedAt\":" + at.ToString("0", Inv)
                 + ",\"error\":" + Json_.S(err)
                 + ",\"classes\":[\"gt\",\"tcr\",\"formula\",\"oval\"]}";
        }

        // Unified Command & Audit endpoint (GET /api/audit): every rig subsystem, manifest, theme, room, haptics, protests & shorts in one call
        public static string AuditJson()
        {
            string manifest = "null";
            try
            {
                string mf = Path.Combine(Program.RootDir, @"dash\rig-devices.json");
                if (File.Exists(mf)) manifest = File.ReadAllText(mf, Encoding.UTF8).Trim();
            }
            catch { }
            return "{"
                 + "\"theme\":" + Json_.S(RigPage.Theme)
                 + ",\"health\":" + Watch.Json(Sdk.Latest.Connected)
                 + ",\"room\":" + HomeAssistant.Json()
                 + ",\"haptics\":" + Json()
                 + ",\"protests\":" + Protest.Json()
                 + ",\"shorts\":" + Shorts.Json()
                 + ",\"manifest\":" + manifest
                 + "}";
        }
    }
}
