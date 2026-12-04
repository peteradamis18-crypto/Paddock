// Drives dash\src\aiagain.cs (the AGAIN rule behind /mydrive again) for tests\mydrive-again-test.ps1: one "name=True|False" per line.
using System;
using System.Collections.Generic;
using IRDash;
static class P
{
    const double H = 3600000.0;
    static AiAgain.RaceRef R(double at, string track) { AiAgain.RaceRef r = new AiAgain.RaceRef(); r.StartMs = at; r.Track = track; return r; }
    static void Say(string n, bool v) { Console.WriteLine(n + "=" + v); }
    static void Main()
    {
        double now = 1800000000000.0, at = now - 2 * H;
        string car = "Toyota GR86 Cup", trk = "Lime Rock Park";
        Say("fresh", AiAgain.Ok(car, trk, at, now, 0, "", 0, new List<AiAgain.RaceRef>()));
        Say("noCar", AiAgain.Ok("", trk, at, now, 0, "", 0, null));
        Say("noTrack", AiAgain.Ok(car, "", at, now, 0, "", 0, null));
        Say("noAt", AiAgain.Ok(car, trk, 0, now, 0, "", 0, null));
        Say("twelveHours", AiAgain.Ok(car, trk, now - 12 * H, now, 0, "", 0, null));
        Say("justUnderTwelve", AiAgain.Ok(car, trk, now - 11.9 * H, now, 0, "", 0, null));
        Say("future", AiAgain.Ok(car, trk, now + 2 * 60000, now, 0, "", 0, null));
        Say("failedSince", AiAgain.Ok(car, trk, at, now, at + 1000, "failed", 0, null));
        Say("failedBefore", AiAgain.Ok(car, trk, at, now, at - 1000, "failed", 0, null));
        Say("doneSince", AiAgain.Ok(car, trk, at, now, at + 1000, "done", 0, null));
        Say("testDriveSince", AiAgain.Ok(car, trk, at, now, 0, "", at + 5000, null));
        Say("testDriveBefore", AiAgain.Ok(car, trk, at, now, 0, "", at - 5000, null));
        Say("raceSameTrackGrace", AiAgain.Ok(car, trk, at, now, 0, "", 0, new List<AiAgain.RaceRef> { R(at + 60000, "Lime Rock Park") }));
        Say("raceSameTrackLate", AiAgain.Ok(car, trk, at, now, 0, "", 0, new List<AiAgain.RaceRef> { R(at + 130000, "Lime Rock Park") }));
        Say("raceOtherTrack", AiAgain.Ok(car, trk, at, now, 0, "", 0, new List<AiAgain.RaceRef> { R(at + 30000, "Road America") }));
        Say("raceBefore", AiAgain.Ok(car, trk, at, now, 0, "", 0, new List<AiAgain.RaceRef> { R(at - 30000, "Road America") }));
        string soon = "{\"loaded\":true,\"next\":{\"t\":\"2026-12-04T12:08:00Z\"},\"days\":[]}";
        double n0 = (new DateTime(2026, 12, 4, 12, 0, 0, DateTimeKind.Utc) - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
        Say("officialIn8", AiAgain.OfficialSoon(soon, n0));
        Say("officialIn11", AiAgain.OfficialSoon("{\"loaded\":true,\"next\":{\"t\":\"2026-12-04T12:11:00Z\"},\"days\":[]}", n0));
        Say("officialPast", AiAgain.OfficialSoon("{\"loaded\":true,\"next\":{\"t\":\"2026-12-04T11:55:00Z\"},\"days\":[]}", n0));
        Say("officialHisRow", AiAgain.OfficialSoon("{\"loaded\":true,\"next\":null,\"days\":[{\"rows\":[{\"his\":false,\"t\":\"2026-12-04T12:03:00Z\"},{\"his\":true,\"t\":\"2026-12-04T12:05:00Z\"}]}]}", n0));
        Say("officialNotHis", AiAgain.OfficialSoon("{\"loaded\":true,\"next\":null,\"days\":[{\"rows\":[{\"his\":false,\"t\":\"2026-12-04T12:03:00Z\"}]}]}", n0));
        Say("officialNotLoaded", AiAgain.OfficialSoon("{\"loaded\":false,\"next\":{\"t\":\"2026-12-04T12:08:00Z\"}}", n0));
        Say("officialBad", AiAgain.OfficialSoon("not json", n0));
    }
}
