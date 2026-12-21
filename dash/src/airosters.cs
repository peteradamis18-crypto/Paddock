// Real-World Motorsport AI Roster Generator (dash\src\airosters.cs):
// Generates authentic iRacing AI opponent rosters (IMSA GTD Pro, FIA WEC LMGT3, GT World Challenge, IMSA MX-5 Cup)
// directly in Documents\iRacing\airosters\Paddock_*\roster.json using real pro drivers and car numbers.
// IMPORTANT: Never modifies Peter's iRacing AI difficulty/skill slider (all drivers use neutral skill 50 so
// Peter's own manual AI skill band in iRacing stays 100% predictable).
//   GET /api/rosters              -> JSON list of installed Paddock real-world AI rosters
//   GET /api/do?c=rosters&a=sync  -> rebuild/update all rosters (idle only)
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace IRDash
{
    static class AiRosters
    {
        static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
        static readonly object gate = new object();
        static int count;
        static string rootFolder = "";

        sealed class DriverSpec { public string Name, Num; public int CarId; public string Design; }

        static DriverSpec D(string name, string num, int carId, string design)
        {
            DriverSpec d = new DriverSpec(); d.Name = name; d.Num = num; d.CarId = carId; d.Design = design; return d;
        }

        // Authentic real-world driver lineups with real iRacing CarIDs (132=BMW M4 GT3, 133=Lambo GT3, 156=AMG GT3 2020, 169=Porsche 992 GT3R, 173=Ferrari 296 GT3, 184=Corvette Z06 GT3.R, 185=Mustang GT3, 67=MX-5)
        static readonly KeyValuePair<string, DriverSpec[]>[] Catalog = new KeyValuePair<string, DriverSpec[]>[]
        {
            new KeyValuePair<string, DriverSpec[]>("Paddock_IMSA_GTD_Pro", new DriverSpec[] {
                D("Antonio Garcia", "3", 184, "1,FFFF00,111111,C8102E"),
                D("Tommy Milner", "4", 184, "1,E5E5E5,111111,FFFF00"),
                D("Laurin Heinrich", "77", 169, "1,00A651,111111,FFFFFF"),
                D("Madison Snow", "1", 132, "1,0033A0,FFFFFF,E4002B"),
                D("Mike Rockenfeller", "64", 185, "1,003478,FFFFFF,D5001C"),
                D("Christopher Mies", "65", 185, "1,D5001C,FFFFFF,003478"),
                D("Daniel Serra", "62", 173, "1,DC0000,111111,FFD700"),
                D("Maro Engel", "75", 156, "1,00A19B,111111,C0C0C0"),
                D("Philip Ellis", "57", 156, "1,111111,00A19B,FFFFFF"),
                D("Mirko Bortolotti", "9", 133, "1,FF6600,111111,FFFFFF"),
                D("Jack Hawksworth", "14", 156, "1,111111,E4002B,FFFFFF"),
                D("Ross Gunn", "23", 169, "1,005EB8,00A8E8,FFFFFF"),
                D("Klaus Bachler", "120", 169, "1,111111,D4AF37,FFFFFF"),
                D("Dan Harper", "48", 132, "1,FFFFFF,0033A0,E4002B")
            }),
            new KeyValuePair<string, DriverSpec[]>("Paddock_WEC_LMGT3", new DriverSpec[] {
                D("Valentino Rossi", "46", 132, "1,111111,CCFF00,005EB8"),
                D("Augusto Farfus", "31", 132, "1,E4002B,FFFFFF,111111"),
                D("Richard Lietz", "91", 169, "1,111111,00A651,FFFFFF"),
                D("Klaus Bachler", "92", 169, "1,FFFFFF,111111,00A651"),
                D("Alessio Rovera", "55", 173, "1,DC0000,C0C0C0,111111"),
                D("Davide Rigon", "54", 173, "1,C0C0C0,DC0000,111111"),
                D("Charlie Eastwood", "81", 184, "1,111111,FFD700,FFFFFF"),
                D("Daniel Juncadella", "82", 184, "1,111111,FF6600,FFFFFF"),
                D("Dennis Olsen", "88", 185, "1,003478,FFD700,FFFFFF"),
                D("Ben Barker", "77", 185, "1,111111,003478,FFFFFF"),
                D("Franck Perera", "60", 133, "1,FFD700,111111,FFFFFF"),
                D("Michelle Gatting", "85", 133, "1,FF2E93,111111,FFFFFF")
            }),
            new KeyValuePair<string, DriverSpec[]>("Paddock_IMSA_MX5_Cup", new DriverSpec[] {
                D("Jared Thomas", "96", 67, "1,0033A0,FFFFFF,E4002B"),
                D("Gresham Wagner", "5", 67, "1,111111,00A651,FFFFFF"),
                D("Connor Zilisch", "72", 67, "1,FFFFFF,0033A0,FF6600"),
                D("Selin Rollan", "87", 67, "1,E4002B,111111,FFFFFF"),
                D("Tyler Gonzalez", "57", 67, "1,FF6600,111111,FFFFFF"),
                D("Jeremy Fletcher", "22", 67, "1,00A8E8,FFFFFF,111111"),
                D("Nate Cicero", "83", 67, "1,111111,FFD700,FFFFFF"),
                D("Westin Workman", "13", 67, "1,FFFFFF,E4002B,111111"),
                D("Aaron Jeansonne", "24", 67, "1,0033A0,FFD700,FFFFFF"),
                D("Heather Hadley", "54", 67, "1,6B2D90,FFFFFF,00A8E8")
            })
        };

        public static bool Handles(string c) { return string.Equals(c, "rosters", StringComparison.OrdinalIgnoreCase); }

        public static void Init()
        {
            string docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
            string od = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), @"OneDrive\Documents\iRacing\airosters");
            rootFolder = Directory.Exists(Path.GetDirectoryName(od)) ? od : Path.Combine(docs, @"iRacing\airosters");
            SyncAll(false);
        }

        public static bool Do(string c, string a)
        {
            if (!Handles(c) || RigState.SessionOn) return false;
            SyncAll(true);
            return true;
        }

        public static void SyncAll(bool overwrite)
        {
            try
            {
                if (string.IsNullOrEmpty(rootFolder)) return;
                Directory.CreateDirectory(rootFolder);
                int built = 0;
                for (int r = 0; r < Catalog.Length; r++)
                {
                    string folder = Path.Combine(rootFolder, Catalog[r].Key);
                    string file = Path.Combine(folder, "roster.json");
                    if (!overwrite && File.Exists(file)) { built++; continue; }
                    Directory.CreateDirectory(folder);
                    DriverSpec[] ds = Catalog[r].Value;
                    StringBuilder sb = new StringBuilder(4096);
                    sb.Append("{\"drivers\":[");
                    for (int i = 0; i < ds.Length; i++)
                    {
                        if (i > 0) sb.Append(',');
                        DriverSpec d = ds[i];
                        // Neutral skill=50, optimism=50, smoothness=65, aggression=45 so Peter's own iRacing skill slider controls pace cleanly.
                        sb.Append("{\"driverName\":").Append(Json_.S(d.Name))
                          .Append(",\"carNumber\":").Append(Json_.S(d.Num))
                          .Append(",\"carId\":").Append(d.CarId.ToString(Inv))
                          .Append(",\"carDesign\":").Append(Json_.S(d.Design))
                          .Append(",\"driverSkill\":50,\"driverAggression\":45,\"driverOptimism\":50,\"driverSmoothness\":65,\"driverAge\":28,\"pitCrewSkill\":65,\"strategyRiskiness\":45}");
                    }
                    sb.Append("]}");
                    File.WriteAllText(file, sb.ToString(), new UTF8Encoding(false));
                    built++;
                }
                lock (gate) count = built;
                Log.W("airosters: synced " + built + " real-world rosters in " + rootFolder);
            }
            catch (Exception ex) { Log.W("airosters: " + ex.Message); }
        }

        public static string Json()
        {
            int n; lock (gate) n = count;
            StringBuilder sb = new StringBuilder("{\"count\":" + n.ToString(Inv) + ",\"dir\":" + Json_.S(rootFolder) + ",\"rosters\":[");
            for (int i = 0; i < Catalog.Length; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append("{\"id\":").Append(Json_.S(Catalog[i].Key)).Append(",\"drivers\":").Append(Catalog[i].Value.Length.ToString(Inv)).Append('}');
            }
            return sb.Append("]}").ToString();
        }
    }
}
