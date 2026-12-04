// tests\drivepick-test.ps1 compiles this with dash\src\officialcore.cs and dash\src\drivepick.cs: the one decision of what DRIVE starts.
using System;
using System.Collections.Generic;
using IRDash;

static class DrivePickUnit
{
    static int fails;
    static void Check(string what, bool ok, string got) { Console.WriteLine((ok ? "ok    " : "FAIL  ") + what + (ok ? "" : " -> " + got)); if (!ok) fails++; }
    static DrivePick.Recent R(string car, string track, string id, int hoursAgo, DateTime now) { DrivePick.Recent r = new DrivePick.Recent(); r.Car = car; r.Track = track; r.Id = id; r.When = now.AddHours(-hoursAgo); return r; }
    static DrivePick.Race Race(string car, string track, string layout, DateTime utc, bool his, bool owned)
    { DrivePick.Race r = new DrivePick.Race(); r.Car = car; r.Track = track; r.Layout = layout; r.Utc = utc; r.His = his; r.OwnedCar = owned; r.OwnedTrack = owned; r.Series = "Toyota GR Cup"; return r; }
    static string S(DrivePick.Result r) { return r.Mode + "|" + r.Car + "|" + r.Track + "|" + r.Layout + "|" + r.Id; }

    static int Main()
    {
        DateTime now = new DateTime(2026, 12, 3, 18, 20, 0, DateTimeKind.Utc);
        List<DrivePick.Recent> rec = new List<DrivePick.Recent> {
            R("Global Mazda MX-5 Cup", "Virginia International Raceway", "r00000001", 2, now),
            R("Toyota GR86", "Road America", "r00000002", 30, now),
            R("Porsche 911 GT3 Cup (992)", "Lime Rock Park", "r00000003", 60, now) };

        // 1. 55 minutes before a race whose car and track he has driven: practise that car there, MY DRIVE's names, the race's layout
        DrivePick.Result a = DrivePick.Decide(Race("Toyota GR86", "Road America", "Full Course", now.AddMinutes(55), true, true), rec, "", "", "", DateTime.MinValue, now);
        Check("55 min before his GR86 race at Road America (driven there): race, GR86 at Road America, Full Course", S(a) == "race|Toyota GR86|Road America|Full Course|", S(a));
        // the schedule's car name is longer than the session's ("Porsche 911 GT3 Cup (992.1)" vs "(992)"): same car by OfficialCore.SameCar
        DrivePick.Result a2 = DrivePick.Decide(Race("Porsche 911 GT3 Cup (992.1)", "Lime Rock Park", "Full Course", now.AddMinutes(30), false, true), rec, "", "", "", DateTime.MinValue, now);
        Check("the schedule's longer car name and \"Lime Rock Park\" match his own drive: race with his drive's names", S(a2) == "race|Porsche 911 GT3 Cup (992)|Lime Rock Park|Full Course|", S(a2));
        // 2. never driven there but his series and he owns both: the schedule's names
        DrivePick.Result b = DrivePick.Decide(Race("Toyota GR86", "Sebring International Raceway", "International", now.AddMinutes(55), true, true), rec, "", "", "", DateTime.MinValue, now);
        Check("55 min before his series at a track he owns but never drove: race with the schedule's names", S(b) == "race|Toyota GR86|Sebring International Raceway|International|", S(b));
        // 3. a race he could join but is not his series, never driven: never takes DRIVE
        DrivePick.Result c = DrivePick.Decide(Race("Ferrari 296 GT3", "Spa", "", now.AddMinutes(55), false, true), rec, "", "", "", DateTime.MinValue, now);
        Check("55 min before a race he does not own (not his, never driven): DRIVE AGAIN his last car and track", S(c) == "again|Global Mazda MX-5 Cup|Virginia International Raceway||r00000001", S(c));
        DrivePick.Result c2 = DrivePick.Decide(Race("Ferrari 296 GT3", "Spa", "", now.AddMinutes(55), true, false), rec, "", "", "", DateTime.MinValue, now);
        Check("his series but he does not own the car: DRIVE AGAIN", c2.Mode == "again", S(c2));
        // 4. the hour: 60 min is in, 61 is out; a race that has started is out
        Check("exactly 60 min before: race", DrivePick.Decide(Race("Toyota GR86", "Road America", "", now.AddMinutes(60), true, true), rec, "", "", "", DateTime.MinValue, now).Mode == "race", "");
        Check("61 min before: again (the idle HOME)", DrivePick.Decide(Race("Toyota GR86", "Road America", "", now.AddMinutes(61), true, true), rec, "", "", "", DateTime.MinValue, now).Mode == "again", "");
        Check("a race that has started: again", DrivePick.Decide(Race("Toyota GR86", "Road America", "", now.AddMinutes(-1), true, true), rec, "", "", "", DateTime.MinValue, now).Mode == "again", "");
        Check("no schedule: again, his newest drive", S(DrivePick.Decide(null, rec, "", "", "", DateTime.MinValue, now)) == "again|Global Mazda MX-5 Cup|Virginia International Raceway||r00000001", "");
        // 5. no drives: MY DRIVE's choice; nothing: none (HOME shows START)
        DrivePick.Result e = DrivePick.Decide(null, new List<DrivePick.Recent>(), "Toyota GR86", "Road America", "Bypass", DateTime.MinValue, now);
        Check("no drives yet: MY DRIVE's choice with its layout", S(e) == "again|Toyota GR86|Road America|Bypass|", S(e));
        // 5b. his habit: pick on the AI RACE screen, then DRIVE on MAIN (his newest drive began 2 h ago)
        DrivePick.Result g = DrivePick.Decide(null, rec, "Toyota GR86", "Road America", "Bypass", now.AddMinutes(-10), now);
        Check("a pick made after his newest drive began: DRIVE AGAIN starts the pick (GR86 at Road America, Bypass)", S(g) == "again|Toyota GR86|Road America|Bypass|", S(g));
        DrivePick.Result h = DrivePick.Decide(null, rec, "Toyota GR86", "Road America", "Bypass", now.AddHours(-3), now);
        Check("a pick older than his newest drive: DRIVE AGAIN starts the newest drive", S(h) == "again|Global Mazda MX-5 Cup|Virginia International Raceway||r00000001", S(h));
        DrivePick.Result i = DrivePick.Decide(null, rec, "", "", "", now.AddMinutes(-10), now);
        Check("no pick: DRIVE AGAIN starts the newest drive", S(i) == "again|Global Mazda MX-5 Cup|Virginia International Raceway||r00000001", S(i));
        DrivePick.Result j = DrivePick.Decide(null, rec, "Toyota GR86", "Road America", "", DateTime.MinValue, now);
        Check("a pick with no time (an older state.ini): the newest drive", j.Car == "Global Mazda MX-5 Cup", S(j));
        DrivePick.Result k = DrivePick.Decide(Race("Toyota GR86", "Road America", "Full Course", now.AddMinutes(40), true, true), rec, "Global Mazda MX-5 Cup", "Sebring", "", now.AddMinutes(-5), now);
        Check("the next race he owns (40 min) still wins over a newer pick", S(k) == "race|Toyota GR86|Road America|Full Course|", S(k));
        Check("nothing at all: none", DrivePick.Decide(null, null, "", "", "", DateTime.MinValue, now).Mode == "none", "");
        // 6. the line irdeck reads
        // D4: a sixth field, the race's start in UTC (the deck's DRIVE countdown), only for a race; irdeck reads the first five
        Check("the line for irdeck: mode, id, car, track, layout, race start (UTC), tab separated", DrivePick.Line(a) == "race\t\tToyota GR86\tRoad America\tFull Course\t2026-12-03T19:15:00Z" && DrivePick.Line(c).Split('\t').Length == 6 && DrivePick.Line(c).EndsWith("\t"), DrivePick.Line(a));
        Console.WriteLine(fails == 0 ? "DONE" : "DONE with failures");
        return fails == 0 ? 0 : 1;
    }
}
