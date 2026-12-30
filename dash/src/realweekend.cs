// Real-World Motorsport Weekend Auto-Matcher (dash\src\realweekend.cs):
// Automatically surfaces the active or next marquee real-world motorsport weekend (IMSA, F1, FIA WEC, GTWC)
// directly on Paddock's HOME screen with live real-world circuit weather (Open-Meteo, zero auth, cached 60 min,
// never fetched while driving) and 1-tap launch into Peter's matching owned iRacing car + track.
//   GET /api/weekend            -> JSON { ready, active, series, event, dates, daysUntil, track, layout, car, weather }
//   GET /api/do?c=rwlaunch&a=go -> 1-tap MyDrive pick + start (refused while session is on)
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class RealWeekend
    {
        static readonly object gate = new object();
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

        sealed class Ev
        {
            public string Series, Name, Track, Layout, Car, StartYmd, EndYmd;
            public double Lat, Lon;
            public DateTime StartUtc, EndUtc;
        }

        static Ev Make(string series, string name, string start, string end, string track, string layout, string car, double lat, double lon)
        {
            Ev e = new Ev();
            e.Series = series; e.Name = name; e.StartYmd = start; e.EndYmd = end;
            e.Track = track; e.Layout = layout; e.Car = car; e.Lat = lat; e.Lon = lon;
            e.StartUtc = DateTime.SpecifyKind(DateTime.ParseExact(start, "yyyy-MM-dd", Inv), DateTimeKind.Utc);
            e.EndUtc = DateTime.SpecifyKind(DateTime.ParseExact(end, "yyyy-MM-dd", Inv).AddDays(1), DateTimeKind.Utc);
            return e;
        }

        // Verified 2026-2027 real-world motorsport marquee weekends mapped to Peter's owned iRacing tracks & cars.
        static readonly Ev[] Calendar = new Ev[]
        {
            Make("IMSA", "Roar Before the 24", "2027-01-15", "2027-01-17", "Daytona International Speedway", "Road Course", "Mercedes-AMG GT3 2020", 29.1856, -81.0705),
            Make("IMSA", "Rolex 24 at Daytona", "2027-01-23", "2027-01-24", "Daytona International Speedway", "Road Course", "Mercedes-AMG GT3 2020", 29.1856, -81.0705),
            Make("IGTC", "Bathurst 12 Hour", "2027-02-19", "2027-02-21", "Mount Panorama Circuit", "", "Mercedes-AMG GT3 2020", -33.4472, 149.5553),
            Make("IMSA", "12 Hours of Sebring", "2027-03-19", "2027-03-20", "Sebring International Raceway", "International", "Mercedes-AMG GT3 2020", 27.4547, -81.3483),
            Make("IMSA", "Grand Prix of Long Beach", "2027-04-16", "2027-04-17", "Long Beach Street Circuit", "", "Mercedes-AMG GT3 2020", 33.7652, -118.1892),
            Make("IMSA", "Monterey SportsCar Championship", "2027-05-08", "2027-05-09", "WeatherTech Raceway at Laguna Seca", "Full Course", "Mercedes-AMG GT3 2020", 36.5844, -121.7533),
            Make("WEC", "6 Hours of Spa-Francorchamps", "2027-05-14", "2027-05-15", "Circuit de Spa-Francorchamps", "Grand Prix Pits", "BMW M4 GT3 EVO", 50.4372, 5.9714),
            Make("ADAC", "Nürburgring 24 Hours", "2027-05-22", "2027-05-23", "Nurburgring Combined", "Gesamtstrecke 24h", "BMW M4 GT3 EVO", 50.3356, 6.9475),
            Make("WEC", "24 Hours of Le Mans", "2027-06-12", "2027-06-13", "Circuit des 24 Heures du Mans", "24 Heures du Mans", "Ferrari 296 GT3", 47.9560, 0.2075),
            Make("IMSA", "Sahlen's Six Hours of The Glen", "2027-06-26", "2027-06-27", "Watkins Glen International", "Boot", "Mercedes-AMG GT3 2020", 42.3369, -76.9272),
            Make("GTWC", "24 Hours of Spa", "2027-07-03", "2027-07-04", "Circuit de Spa-Francorchamps", "Grand Prix Pits", "Mercedes-AMG GT3 2020", 50.4372, 5.9714),
            Make("F1", "British Grand Prix", "2027-07-09", "2027-07-11", "Silverstone Circuit", "Grand Prix", "Mercedes-AMG W13 E Performance", 52.0786, -1.0169),
            Make("IMSA", "Road America SportsCar Weekend", "2027-08-07", "2027-08-08", "Road America", "Full Course", "Mercedes-AMG GT3 2020", 43.7979, -87.9896),
            Make("IMSA", "Michelin GT Challenge at VIR", "2027-08-21", "2027-08-22", "Virginia International Raceway", "Full Course", "Mercedes-AMG GT3 2020", 36.5689, -79.2067),
            Make("F1", "Italian Grand Prix", "2027-09-03", "2027-09-05", "Autodromo Nazionale Monza", "Grand Prix", "Ferrari 296 GT3", 45.6156, 9.2811),
            Make("IMSA", "Motul Petit Le Mans", "2027-10-08", "2027-10-09", "Road Atlanta", "Full Course", "Chevrolet Corvette Z06 GT3.R", 34.1458, -83.8177)
        };

        static string weatherForEvent = "";
        static DateTime weatherAtUtc = DateTime.MinValue;
        static bool weatherOk;
        static double weatherTempF, weatherWindMph;
        static string weatherSky = "";
        static int fetching;
        static int launching;

        public static bool Handles(string c) { return string.Equals(c, "rwlaunch", StringComparison.OrdinalIgnoreCase); }

        static Ev PickCurrent(DateTime nowUtc)
        {
            // Active weekend (within [-1 day, end]) wins; otherwise the soonest upcoming marquee weekend.
            for (int i = 0; i < Calendar.Length; i++)
            {
                Ev e = Calendar[i];
                if (nowUtc >= e.StartUtc.AddDays(-1) && nowUtc <= e.EndUtc) return e;
            }
            for (int i = 0; i < Calendar.Length; i++)
                if (Calendar[i].EndUtc > nowUtc) return Calendar[i];
            return Calendar[0];
        }

        static string WmoSky(int code)
        {
            if (code == 0) return "CLEAR";
            if (code <= 2) return "PARTLY CLOUDY";
            if (code == 3) return "OVERCAST";
            if (code >= 45 && code <= 48) return "FOG";
            if (code >= 51 && code <= 67) return "RAIN";
            if (code >= 71 && code <= 77) return "SNOW";
            if (code >= 80 && code <= 82) return "SHOWERS";
            if (code >= 95) return "STORM";
            return "CLOUDY";
        }

        static void RefreshWeatherAsync(Ev ev)
        {
            if (ev == null || RigState.SessionOn || RigState.Busy) return;
            lock (gate)
            {
                if (weatherForEvent == ev.Name && (DateTime.UtcNow - weatherAtUtc).TotalMinutes < 60) return;
            }
            if (Interlocked.CompareExchange(ref fetching, 1, 0) != 0) return;
            Thread t = new Thread(delegate ()
            {
                try
                {
                    ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
                    string url = "https://api.open-meteo.com/v1/forecast?latitude=" + ev.Lat.ToString("0.####", Inv)
                               + "&longitude=" + ev.Lon.ToString("0.####", Inv)
                               + "&current=temperature_2m,weather_code,wind_speed_10m&temperature_unit=fahrenheit&wind_speed_unit=mph";
                    HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                    req.Method = "GET"; req.Timeout = 6000; req.ReadWriteTimeout = 6000; req.Proxy = null;
                    req.UserAgent = "PaddockRig/1.0 (circuit weather)";
                    using (HttpWebResponse r = (HttpWebResponse)req.GetResponse())
                    using (StreamReader rd = new StreamReader(r.GetResponseStream(), Encoding.UTF8))
                    {
                        string raw = rd.ReadToEnd();
                        Dictionary<string, object> root = new JavaScriptSerializer().DeserializeObject(raw) as Dictionary<string, object>;
                        Dictionary<string, object> cur = root != null && root.ContainsKey("current") ? root["current"] as Dictionary<string, object> : null;
                        if (cur != null)
                        {
                            double tf = cur.ContainsKey("temperature_2m") ? Convert.ToDouble(cur["temperature_2m"], Inv) : 0;
                            double wm = cur.ContainsKey("wind_speed_10m") ? Convert.ToDouble(cur["wind_speed_10m"], Inv) : 0;
                            int wc = cur.ContainsKey("weather_code") ? Convert.ToInt32(cur["weather_code"], Inv) : 0;
                            lock (gate)
                            {
                                weatherForEvent = ev.Name; weatherAtUtc = DateTime.UtcNow;
                                weatherTempF = Math.Round(tf); weatherWindMph = Math.Round(wm);
                                weatherSky = WmoSky(wc); weatherOk = true;
                            }
                        }
                    }
                }
                catch { }
                finally { Interlocked.Exchange(ref fetching, 0); }
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "RealWeekendWeather"; t.Start();
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c) || RigState.SessionOn || RigState.SimLoading) return false;
            Ev ev = PickCurrent(DateTime.UtcNow);
            if (ev == null) return false;
            if (Watch.IrdeckPath == null || !File.Exists(Watch.IrdeckPath)) { Log.W("realweekend: irdeck.exe not found"); return false; }
            if (Interlocked.CompareExchange(ref launching, 1, 0) != 0) return true;
            bool practice = string.Equals(a, "practice", StringComparison.OrdinalIgnoreCase);
            Thread t = new Thread(delegate ()
            {
                try
                {
                    VoiceCore.Lists l = VoiceCore.ReadLists(MyDrive.ListsJson());
                    string car = MatchItem(l.Cars, ev.Car);
                    string track = MatchItem(l.Tracks, ev.Track);
                    if (car.Length > 0 && track.Length > 0)
                    {
                        RunIrdeckSync("mydrive pick " + MyDrive.Id('c', car), 30000);
                        RunIrdeckSync("mydrive pick " + MyDrive.Id('t', track), 30000);
                        List<string> ls;
                        if (ev.Layout.Length > 0 && l.Layouts.TryGetValue(track, out ls))
                        {
                            string lay = MatchItem(ls, ev.Layout);
                            if (lay.Length > 0) RunIrdeckSync("mydrive pick " + MyDrive.Id('l', track + "|" + lay), 30000);
                        }
                    }
                    else
                    {
                        // Combo not yet in career-cache: fall back cleanly to mydrive set with the marquee car/track/layout
                        Func<string, string> q = delegate (string s) { return "\"" + (s ?? "").Replace("\"", "") + "\""; };
                        car = ev.Car; track = ev.Track;
                        RunIrdeckSync("mydrive set " + q(ev.Car) + " " + q(ev.Track) + " " + q(ev.Layout), 30000);
                    }
                    if (RigState.SessionOn || RigState.SimLoading) return;
                    if (practice) MyDrive.Do("mdstart", "");
                    else AiLevel.Do("ailevel", "start");
                    Log.W("realweekend: launched " + ev.Series + " " + ev.Name + " (" + car + " @ " + track + ")");
                }
                catch (Exception ex) { Log.W("realweekend launch: " + ex.Message); }
                finally { Interlocked.Exchange(ref launching, 0); }
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Name = "RealWeekendLaunch"; t.Start();
            return true;
        }

        static void RunIrdeckSync(string args, int timeoutMs)
        {
            System.Diagnostics.ProcessStartInfo psi = new System.Diagnostics.ProcessStartInfo(Watch.IrdeckPath, args);
            psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WorkingDirectory = Path.GetDirectoryName(Watch.IrdeckPath);
            using (System.Diagnostics.Process p = System.Diagnostics.Process.Start(psi))
            {
                if (!p.WaitForExit(timeoutMs)) { try { p.Kill(); } catch { } Log.W("realweekend: '" + args + "' took too long"); }
            }
        }

        static string MatchItem(List<string> items, string want)
        {
            if (items == null || string.IsNullOrEmpty(want)) return "";
            foreach (string s in items) if (string.Equals(s, want, StringComparison.OrdinalIgnoreCase)) return s;
            string w = want.ToLowerInvariant();
            foreach (string s in items) if (s.ToLowerInvariant().Contains(w) || w.Contains(s.ToLowerInvariant())) return s;
            return "";
        }

        public static string Json()
        {
            DateTime now = DateTime.UtcNow;
            Ev ev = PickCurrent(now);
            if (ev == null) return "{\"ready\":false}";
            RefreshWeatherAsync(ev);
            bool active = now >= ev.StartUtc.AddDays(-1) && now <= ev.EndUtc;
            int days = (int)Math.Ceiling((ev.StartUtc - now.Date).TotalDays);
            if (days < 0) days = 0;
            string dates = ev.StartUtc.ToString("d MMM", Inv);
            if (ev.StartYmd != ev.EndYmd)
            {
                DateTime ed = DateTime.ParseExact(ev.EndYmd, "yyyy-MM-dd", Inv);
                dates = ev.StartUtc.Month == ed.Month ? ev.StartUtc.Day + "-" + ed.ToString("d MMM", Inv) : ev.StartUtc.ToString("d MMM", Inv) + " - " + ed.ToString("d MMM", Inv);
            }
            bool wok; double tf, wm; string sky;
            lock (gate) { wok = weatherOk && weatherForEvent == ev.Name; tf = weatherTempF; wm = weatherWindMph; sky = weatherSky; }
            return "{\"ready\":true,\"active\":" + (active ? "true" : "false")
                 + ",\"series\":" + Json_.S(ev.Series)
                 + ",\"event\":" + Json_.S(ev.Name)
                 + ",\"dates\":" + Json_.S(dates)
                 + ",\"daysUntil\":" + days.ToString(Inv)
                 + ",\"track\":" + Json_.S(ev.Track)
                 + ",\"layout\":" + Json_.S(ev.Layout)
                 + ",\"car\":" + Json_.S(ev.Car)
                 + ",\"weather\":" + (wok ? "{\"tempF\":" + tf.ToString("0", Inv) + ",\"windMph\":" + wm.ToString("0", Inv) + ",\"sky\":" + Json_.S(sky) + "}" : "null")
                 + "}";
        }
    }
}
