// Official Race Auto-Incident & iRacing Protest Packet (dash\src\protest.cs):
// Watches live incident count jumps during iRacing OFFICIAL RACES (2x/4x contact; ignores 1x off-tracks).
// Automatically identifies the nearest real car(s) at the moment of impact from CarIdxLapDistPct + DriverInfo,
// creates a ready-to-submit protest folder under <CaptureRoot>\Protests\<id>\ with:
//   - protest.json             (full structured packet: SubSessionID, SessionID, Lap, Timestamp, Suspect Name/Car#/CustomerID)
//   - PROTEST_DESCRIPTION.txt  (copy-ready iRacing Sporting Code protest text + exact .rpy replay timestamp)
//   - incident.mp4             (attached automatically when Recorder finishes cutting the 30s incident video clip)
// HTTP routes:
//   GET /api/protests                    -> {"count":N,"packets":[...]}
//   GET /api/do?c=protest&a=open:<id>    -> opens packet folder in Windows Explorer
//   GET /api/do?c=protest&a=dismiss:<id> -> marks packet dismissed (e.g. racing incident)
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;

namespace IRDash
{
    sealed class ProtestSuspect
    {
        public int CarIdx, UserId, IRating;
        public string CarNum = "", UserName = "", CarName = "";
        public double DistM;
        public string Side = "";   // "ahead" | "behind" | "alongside"
    }

    sealed class ProtestPacket
    {
        public string Id = "", SessionRecId = "", CreatedUtc = "", Status = "ready";
        public string SubSessionId = "", SessionId = "", Track = "", PlayerCar = "", PlayerName = "";
        public int Lap, IncidentPoints, TotalIncidents;
        public double LapDistPct, SessionTimeSec, WallMs;
        public string SessionTimeFmt = "", Folder = "", ClipFile = "", Description = "";
        public ProtestSuspect Suspect;
        public readonly List<ProtestSuspect> Nearby = new List<ProtestSuspect>();
    }

    static class Protest
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        static readonly List<ProtestPacket> packets = new List<ProtestPacket>();
        static bool loaded;

        // Test overrides (never set in production)
        public static string RootOverride;
        public static bool TestForceOfficial;
        // Wired by irdash.cs to Sdk.Session (avoids YAML re-parse on Recorder loop) and Jobs.Save (offloads disk writes off sim loop)
        public static Func<int, SdkSession> SessionLookup;
        public static Action<string, Action> SaveHook;

        public static string RootDir
        {
            get
            {
                if (!string.IsNullOrEmpty(RootOverride)) return RootOverride;
                return Path.Combine(Program.RootDir, "protests");
            }
        }

        public static int ReadyCount
        {
            get
            {
                EnsureLoaded();
                lock (gate)
                {
                    int n = 0;
                    for (int i = 0; i < packets.Count; i++) if (packets[i].Status == "ready") n++;
                    return n;
                }
            }
        }

        public static bool Handles(string c) { return string.Equals(c, "protest", StringComparison.OrdinalIgnoreCase); }

        public static string ClipPath(string id)
        {
            if (string.IsNullOrEmpty(id)) return null;
            ProtestPacket p = Find(id.Trim());
            if (p == null || string.IsNullOrEmpty(p.ClipFile) || !File.Exists(p.ClipFile)) return null;
            return p.ClipFile;
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c)) return false;
            string act = (a ?? "").Trim();
            if (act.StartsWith("open:", StringComparison.OrdinalIgnoreCase))
            {
                string id = act.Substring(5).Trim();
                ProtestPacket p = Find(id);
                if (p == null || string.IsNullOrEmpty(p.Folder) || !Directory.Exists(p.Folder)) return false;
                try { Process.Start("explorer.exe", "\"" + p.Folder + "\""); return true; }
                catch (Exception ex) { Log.W("protest: open failed: " + ex.Message); return false; }
            }
            if (act.StartsWith("dismiss:", StringComparison.OrdinalIgnoreCase))
            {
                string id = act.Substring(8).Trim();
                ProtestPacket p = Find(id);
                if (p == null) return false;
                lock (gate) { p.Status = "dismissed"; }
                try { SavePacket(p); } catch { }
                Log.W("protest: dismissed " + id);
                return true;
            }
            return false;
        }

        static ProtestPacket Find(string id)
        {
            EnsureLoaded();
            lock (gate)
            {
                for (int i = 0; i < packets.Count; i++)
                    if (string.Equals(packets[i].Id, id, StringComparison.OrdinalIgnoreCase)) return packets[i];
            }
            return null;
        }

        public static void OnIncident(string sessRecId, Frame f, double wallMs, int added)
        {
            if (f == null || !f.Connected || added < 2) return;   // ignore solo 1x off-tracks
            SdkSession sess = null;
            Func<int, SdkSession> lookup = SessionLookup;
            if (lookup != null) { try { sess = lookup(f.SessionVersion); } catch { } }
            if (sess == null) sess = SdkSession.Parse(f.SessionYaml, f.SessionVersion);
            if (sess == null) return;
            bool isRace = SessionIndex.IsRaceType(sess.Type);
            if (!TestForceOfficial && (!sess.Official || !isRace)) return;

            int lap = (int)f.Num("Lap");
            double sessTime = f.Num("SessionTime");
            int totalInc = (int)f.Num("PlayerCarMyIncidentCount");
            double myPct = f.Num("LapDistPct");
            int myIdx = sess.PlayerIdx;
            if (myPct < 0 && myIdx >= 0) myPct = f.NumAt("CarIdxLapDistPct", myIdx);

            List<ProtestSuspect> nearby = FindNearbyCars(sess, f, myIdx, myPct, 45.0);

            // Merge if another packet for the same official session happened within 12 seconds
            ProtestPacket merged = null;
            string mergedId = null;
            lock (gate)
            {
                EnsureLoadedLocked();
                for (int i = packets.Count - 1; i >= 0; i--)
                {
                    ProtestPacket prev = packets[i];
                    if (prev.SessionRecId == sessRecId && Math.Abs(wallMs - prev.WallMs) <= 12000)
                    {
                        prev.IncidentPoints += added;
                        prev.TotalIncidents = totalInc;
                        if (prev.Suspect == null && nearby.Count > 0)
                        {
                            prev.Suspect = nearby[0];
                            prev.Nearby.Clear();
                            prev.Nearby.AddRange(nearby);
                        }
                        prev.Description = BuildDescription(prev);
                        merged = prev;
                        mergedId = prev.Id;
                        break;
                    }
                }
            }
            if (merged != null)
            {
                SavePacketAsync(merged);
                Log.W("protest: merged +" + added + "x into " + mergedId);
                return;
            }

            ProtestPacket p = new ProtestPacket();
            p.SessionRecId = sessRecId ?? "";
            p.WallMs = wallMs;
            p.CreatedUtc = DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ", Inv);
            p.SubSessionId = sess.SubSessionId;
            p.SessionId = sess.SessionId;
            p.Track = sess.Track;
            p.Lap = lap;
            p.LapDistPct = myPct;
            p.SessionTimeSec = sessTime;
            p.SessionTimeFmt = FormatClock(sessTime);
            p.IncidentPoints = added;
            p.TotalIncidents = totalInc;
            if (sess.Me != null) { p.PlayerCar = sess.Me.CarName; p.PlayerName = sess.Me.UserName; }
            p.Nearby.AddRange(nearby);
            if (nearby.Count > 0) p.Suspect = nearby[0];

            string stamp = DateTime.UtcNow.ToString("yyyyMMdd-HHmmss", Inv);
            string trackSlug = Slug(p.Track, 20);
            string carSlug = p.Suspect != null && p.Suspect.CarNum.Length > 0 ? "-car" + Slug(p.Suspect.CarNum, 8) : "";
            p.Id = stamp + "-" + (trackSlug.Length > 0 ? trackSlug : "race") + "-L" + lap.ToString("0", Inv) + carSlug;
            p.Folder = Path.Combine(RootDir, p.Id);
            p.Description = BuildDescription(p);

            lock (gate) { EnsureLoadedLocked(); packets.Add(p); }
            SavePacketAsync(p);
            string who = p.Suspect != null ? ("#" + p.Suspect.CarNum + " " + p.Suspect.UserName + " (" + p.Suspect.DistM.ToString("0.0", Inv) + " m)") : "no car within 45 m";
            Log.W("protest: prepared official race packet " + p.Id + " (+" + added + "x, lap " + lap + ", " + p.SessionTimeFmt + ", suspect: " + who + ")");
        }

        public static void AttachClip(string sessRecId, double wallMs, string mp4Path)
        {
            if (string.IsNullOrEmpty(mp4Path) || !File.Exists(mp4Path)) return;
            ProtestPacket target = null;
            lock (gate)
            {
                EnsureLoadedLocked();
                double best = 35000;
                for (int i = packets.Count - 1; i >= 0; i--)
                {
                    ProtestPacket p = packets[i];
                    if (p.SessionRecId != sessRecId) continue;
                    double dt = Math.Abs(p.WallMs - wallMs);
                    if (dt < best) { best = dt; target = p; }
                }
            }
            if (target == null) return;
            try
            {
                Directory.CreateDirectory(target.Folder);
                string dst = Path.Combine(target.Folder, "incident-review.mp4");
                File.Copy(mp4Path, dst, true);
                lock (gate) { target.ClipFile = dst; }
                SavePacket(target);
                Log.W("protest: attached review clip to " + target.Id);
            }
            catch (Exception ex) { Log.W("protest: attach clip failed: " + ex.Message); }
        }

        public static List<ProtestSuspect> FindNearbyCars(SdkSession sess, Frame f, int myIdx, double myPct, double maxDistM)
        {
            List<ProtestSuspect> res = new List<ProtestSuspect>();
            if (sess == null || f == null || myPct < 0 || myPct > 1.001) return res;
            double trackM = sess.TrackM > 100 ? sess.TrackM : 4000.0;
            bool hasPit = f.Vars != null && f.Vars.ContainsKey("CarIdxOnPitRoad");
            bool hasSurf = f.Vars != null && f.Vars.ContainsKey("CarIdxTrackSurface");
            for (int i = 0; i < sess.Drivers.Length; i++)
            {
                if (i == myIdx) continue;
                SdkDriver d = sess.Drivers[i];
                if (d == null || d.IsPaceCar || d.IsSpectator) continue;
                if (hasPit && f.NumAt("CarIdxOnPitRoad", i) != 0) continue;
                if (hasSurf && (int)f.NumAt("CarIdxTrackSurface", i) <= 1) continue;
                double pct = f.NumAt("CarIdxLapDistPct", i);
                if (pct < 0 || pct > 1.001) continue;
                double diff = pct - myPct;
                if (diff > 0.5) diff -= 1.0;
                else if (diff < -0.5) diff += 1.0;
                double distM = Math.Abs(diff) * trackM;
                if (distM > maxDistM) continue;
                ProtestSuspect s = new ProtestSuspect();
                s.CarIdx = i;
                s.CarNum = d.Num ?? "";
                s.UserName = d.UserName ?? "";
                s.UserId = d.UserId;
                s.IRating = d.IRating;
                s.CarName = d.CarName ?? "";
                s.DistM = Math.Round(distM, 1);
                s.Side = distM < 4.5 ? "alongside" : (diff >= 0 ? "ahead" : "behind");
                res.Add(s);
            }
            res.Sort(delegate (ProtestSuspect a, ProtestSuspect b) { return a.DistM.CompareTo(b.DistM); });
            if (res.Count > 3) res.RemoveRange(3, res.Count - 3);
            return res;
        }

        public static string BuildDescription(ProtestPacket p)
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("iRACING OFFICIAL PROTEST PACKET (Prepared automatically by Paddock)");
            sb.AppendLine("=================================================================");
            sb.AppendLine("Track:          " + (p.Track.Length > 0 ? p.Track : "Unknown"));
            sb.AppendLine("SubSession ID:  " + (p.SubSessionId.Length > 0 ? p.SubSessionId : "Check iRacing Results"));
            if (p.SessionId.Length > 0) sb.AppendLine("Session ID:     " + p.SessionId);
            sb.AppendLine("Lap:            " + p.Lap.ToString("0", Inv) + " (" + (p.LapDistPct * 100.0).ToString("0.0", Inv) + "% of lap)");
            sb.AppendLine("Replay Time:    " + p.SessionTimeFmt + " (SessionTime " + p.SessionTimeSec.ToString("0.0", Inv) + " s)");
            sb.AppendLine("Incident:       +" + p.IncidentPoints.ToString("0", Inv) + "x (session total: " + p.TotalIncidents.ToString("0", Inv) + "x)");
            if (p.Suspect != null)
            {
                sb.AppendLine("Driver Named:   " + p.Suspect.UserName + " (Car #" + p.Suspect.CarNum + ", Customer ID: " + (p.Suspect.UserId > 0 ? p.Suspect.UserId.ToString("0", Inv) : "n/a") + ")");
                sb.AppendLine("Proximity:      " + p.Suspect.DistM.ToString("0.0", Inv) + " m (" + p.Suspect.Side + ")");
            }
            else
            {
                sb.AppendLine("Driver Named:   No car detected within 45 m — verify in replay");
            }
            if (p.Nearby.Count > 1)
            {
                sb.Append("Other Nearby:   ");
                for (int i = 1; i < p.Nearby.Count; i++)
                {
                    if (i > 1) sb.Append(", ");
                    sb.Append("#").Append(p.Nearby[i].CarNum).Append(" ").Append(p.Nearby[i].UserName)
                      .Append(" (").Append(p.Nearby[i].DistM.ToString("0.0", Inv)).Append(" m)");
                }
                sb.AppendLine();
            }
            sb.AppendLine();
            sb.AppendLine("--- COPY-READY PROTEST DESCRIPTION ---");
            if (p.Suspect != null)
            {
                sb.Append("During Official Race ");
                if (p.SubSessionId.Length > 0) sb.Append("SubSession #").Append(p.SubSessionId).Append(" ");
                sb.Append("at ").Append(p.Track).Append(", on Lap ").Append(p.Lap.ToString("0", Inv))
                  .Append(" at Session Time ").Append(p.SessionTimeFmt)
                  .Append(" (").Append((p.LapDistPct * 100.0).ToString("0.0", Inv)).Append("% lap distance), ")
                  .Append("Car #").Append(p.Suspect.CarNum).Append(" (").Append(p.Suspect.UserName);
                if (p.Suspect.UserId > 0) sb.Append(", ID ").Append(p.Suspect.UserId.ToString("0", Inv));
                sb.Append(") was involved in a +").Append(p.IncidentPoints.ToString("0", Inv))
                  .AppendLine("x contact incident with my car (" + (p.PlayerCar.Length > 0 ? p.PlayerCar : "player car") + ").");
                sb.AppendLine("Please review the attached .rpy replay clip at " + p.SessionTimeFmt + " under the iRacing Official Sporting Code.");
            }
            else
            {
                sb.AppendLine("During Official Race at " + p.Track + " on Lap " + p.Lap.ToString("0", Inv) + " at Session Time " + p.SessionTimeFmt + ", a +" + p.IncidentPoints.ToString("0", Inv) + "x incident occurred. Please review the attached .rpy replay clip.");
            }
            sb.AppendLine();
            sb.AppendLine("--- SUBMISSION REMINDER ---");
            sb.AppendLine("1. Review incident-review.mp4 in this folder to verify fault before filing.");
            sb.AppendLine("2. iRacing's Steward form requires a .rpy file: open the race replay in iRacing, jump to " + p.SessionTimeFmt + ", and cut a short .rpy clip.");
            sb.AppendLine("3. Paste the description above into iRacing -> Results -> File Protest (available 30 min after race finish).");
            return sb.ToString();
        }

        static void SavePacket(ProtestPacket p)
        {
            string folder, desc, json;
            lock (gate) { folder = p.Folder; desc = p.Description ?? ""; json = PacketJson(p); }
            WritePacketFiles(folder, desc, json);
        }

        static void SavePacketAsync(ProtestPacket p)
        {
            string id, folder, desc, json;
            lock (gate) { id = p.Id; folder = p.Folder; desc = p.Description ?? ""; json = PacketJson(p); }
            Action<string, Action> hook = SaveHook;
            if (hook != null)
            {
                hook("protest " + id, delegate () { try { WritePacketFiles(folder, desc, json); } catch (Exception ex) { Log.W("protest: save failed: " + ex.Message); } });
                return;
            }
            WritePacketFiles(folder, desc, json);
        }

        static void WritePacketFiles(string folder, string desc, string json)
        {
            Directory.CreateDirectory(folder);
            File.WriteAllText(Path.Combine(folder, "PROTEST_DESCRIPTION.txt"), desc ?? "", new UTF8Encoding(false));
            File.WriteAllText(Path.Combine(folder, "protest.json"), json ?? "{}", new UTF8Encoding(false));
        }

        static void EnsureLoaded()
        {
            lock (gate) EnsureLoadedLocked();
        }

        static void EnsureLoadedLocked()
        {
            if (loaded) return;
            loaded = true;
            try
            {
                if (!Directory.Exists(RootDir)) return;
                string[] dirs = Directory.GetDirectories(RootDir);
                Array.Sort(dirs, StringComparer.OrdinalIgnoreCase);
                foreach (string d in dirs)
                {
                    string jf = Path.Combine(d, "protest.json");
                    if (!File.Exists(jf)) continue;
                    ProtestPacket p = LoadFromJson(File.ReadAllText(jf, Encoding.UTF8), d);
                    if (p != null) packets.Add(p);
                }
            }
            catch { }
        }

        static ProtestPacket LoadFromJson(string raw, string folder)
        {
            try
            {
                var js = new System.Web.Script.Serialization.JavaScriptSerializer();
                var d = js.DeserializeObject(raw) as Dictionary<string, object>;
                if (d == null) return null;
                ProtestPacket p = new ProtestPacket();
                p.Id = S(d, "id"); if (p.Id.Length == 0) p.Id = Path.GetFileName(folder);
                p.SessionRecId = S(d, "sessionRecId");
                p.CreatedUtc = S(d, "createdUtc");
                p.Status = S(d, "status"); if (p.Status.Length == 0) p.Status = "ready";
                p.SubSessionId = S(d, "subSessionId");
                p.SessionId = S(d, "sessionId");
                p.Track = S(d, "track");
                p.PlayerCar = S(d, "playerCar");
                p.PlayerName = S(d, "playerName");
                p.Lap = (int)N(d, "lap");
                p.LapDistPct = N(d, "lapDistPct");
                p.SessionTimeSec = N(d, "sessionTimeSec");
                p.SessionTimeFmt = S(d, "sessionTimeFmt");
                p.IncidentPoints = (int)N(d, "incidentPoints");
                p.TotalIncidents = (int)N(d, "totalIncidents");
                p.WallMs = N(d, "wallMs");
                p.Folder = folder;
                p.ClipFile = S(d, "clipFile");
                p.Description = S(d, "description");
                object so;
                if (d.TryGetValue("suspect", out so) && so is Dictionary<string, object>)
                {
                    var sd = (Dictionary<string, object>)so;
                    p.Suspect = new ProtestSuspect
                    {
                        CarIdx = (int)N(sd, "carIdx"),
                        UserId = (int)N(sd, "userId"),
                        IRating = (int)N(sd, "iRating"),
                        CarNum = S(sd, "carNum"),
                        UserName = S(sd, "userName"),
                        CarName = S(sd, "carName"),
                        DistM = N(sd, "distM"),
                        Side = S(sd, "side")
                    };
                }
                object no;
                if (d.TryGetValue("nearby", out no) && no is System.Collections.IList)
                {
                    foreach (object item in (System.Collections.IList)no)
                    {
                        var nd = item as Dictionary<string, object>;
                        if (nd == null) continue;
                        p.Nearby.Add(new ProtestSuspect
                        {
                            CarIdx = (int)N(nd, "carIdx"),
                            UserId = (int)N(nd, "userId"),
                            IRating = (int)N(nd, "iRating"),
                            CarNum = S(nd, "carNum"),
                            UserName = S(nd, "userName"),
                            CarName = S(nd, "carName"),
                            DistM = N(nd, "distM"),
                            Side = S(nd, "side")
                        });
                    }
                }
                return p;
            }
            catch { return null; }
        }

        static string S(Dictionary<string, object> d, string k) { object o; return d.TryGetValue(k, out o) && o != null ? Convert.ToString(o, Inv) : ""; }
        static double N(Dictionary<string, object> d, string k) { object o; double v; return d.TryGetValue(k, out o) && o != null && double.TryParse(Convert.ToString(o, Inv), NumberStyles.Float, Inv, out v) ? v : 0; }

        static string FormatClock(double sec)
        {
            return TimeFmt.Clock(sec < 0 ? 0 : sec);
        }

        static string Slug(string s, int max)
        {
            if (string.IsNullOrEmpty(s)) return "";
            StringBuilder sb = new StringBuilder();
            foreach (char ch in s.ToLowerInvariant())
            {
                if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) sb.Append(ch);
                else if (sb.Length > 0 && sb[sb.Length - 1] != '-') sb.Append('-');
                if (sb.Length >= max) break;
            }
            return sb.ToString().Trim('-');
        }

        static string SuspectJson(ProtestSuspect s)
        {
            if (s == null) return "null";
            return "{\"carIdx\":" + s.CarIdx.ToString("0", Inv)
                 + ",\"carNum\":" + Json_.S(s.CarNum)
                 + ",\"userName\":" + Json_.S(s.UserName)
                 + ",\"userId\":" + s.UserId.ToString("0", Inv)
                 + ",\"iRating\":" + s.IRating.ToString("0", Inv)
                 + ",\"carName\":" + Json_.S(s.CarName)
                 + ",\"distM\":" + s.DistM.ToString("0.0", Inv)
                 + ",\"side\":" + Json_.S(s.Side) + "}";
        }

        static string PacketJson(ProtestPacket p)
        {
            StringBuilder nb = new StringBuilder("[");
            for (int i = 0; i < p.Nearby.Count; i++) { if (i > 0) nb.Append(','); nb.Append(SuspectJson(p.Nearby[i])); }
            nb.Append(']');
            return "{\"id\":" + Json_.S(p.Id)
                 + ",\"sessionRecId\":" + Json_.S(p.SessionRecId)
                 + ",\"createdUtc\":" + Json_.S(p.CreatedUtc)
                 + ",\"status\":" + Json_.S(p.Status)
                 + ",\"subSessionId\":" + Json_.S(p.SubSessionId)
                 + ",\"sessionId\":" + Json_.S(p.SessionId)
                 + ",\"track\":" + Json_.S(p.Track)
                 + ",\"playerCar\":" + Json_.S(p.PlayerCar)
                 + ",\"playerName\":" + Json_.S(p.PlayerName)
                 + ",\"lap\":" + p.Lap.ToString("0", Inv)
                 + ",\"lapDistPct\":" + p.LapDistPct.ToString("0.0000", Inv)
                 + ",\"sessionTimeSec\":" + p.SessionTimeSec.ToString("0.0", Inv)
                 + ",\"sessionTimeFmt\":" + Json_.S(p.SessionTimeFmt)
                 + ",\"incidentPoints\":" + p.IncidentPoints.ToString("0", Inv)
                 + ",\"totalIncidents\":" + p.TotalIncidents.ToString("0", Inv)
                 + ",\"wallMs\":" + p.WallMs.ToString("0", Inv)
                 + ",\"folder\":" + Json_.S(p.Folder)
                 + ",\"clipFile\":" + Json_.S(p.ClipFile)
                 + ",\"hasClip\":" + (!string.IsNullOrEmpty(p.ClipFile) && File.Exists(p.ClipFile) ? "true" : "false")
                 + ",\"suspect\":" + SuspectJson(p.Suspect)
                 + ",\"nearby\":" + nb.ToString()
                 + ",\"description\":" + Json_.S(p.Description) + "}";
        }

        public static string Json()
        {
            EnsureLoaded();
            StringBuilder sb = new StringBuilder();
            lock (gate)
            {
                int ready = 0;
                sb.Append("{\"root\":").Append(Json_.S(RootDir)).Append(",\"packets\":[");
                int wrote = 0;
                for (int i = packets.Count - 1; i >= 0; i--)
                {
                    ProtestPacket p = packets[i];
                    if (p.Status == "ready") ready++;
                    if (wrote > 0) sb.Append(',');
                    sb.Append(PacketJson(p));
                    wrote++;
                }
                sb.Append("],\"count\":").Append(wrote.ToString("0", Inv))
                  .Append(",\"readyCount\":").Append(ready.ToString("0", Inv)).Append('}');
            }
            return sb.ToString();
        }
    }
}
