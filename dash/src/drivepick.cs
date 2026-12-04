// What DRIVE starts (PLAN 1000x section 7 decision 7, card H2): ONE decision for HOME's one button and the deck's DRIVE key.
//   race  : his next race (the one HOME shows) is 60 minutes away or less and he owns its car and track (he has driven that car
//           there: MY DRIVE's recents; or it is his series and irdash's owned list has both): practise that car at that track
//   again : otherwise the car and track he picked on the AI RACE screen when he picked them after his newest drive began,
//           else his last car and track (the newest of MY DRIVE's recents); no drives yet: his pick
//   none  : nothing known; HOME then shows START (iRacing's own "Last settings" test drive)
// Pure: no files, no irdash types, only OfficialCore's name rules, so tests\drivepick-test.ps1 compiles it on its own.
// mydrive.cs feeds it (the schedule from Official.Json, the recents from the career cache) and runs what it says.
// C# 5 only (Windows' csc).
using System;
using System.Collections.Generic;

namespace IRDash
{
    public static class DrivePick
    {
        public const int WindowMinutes = 60;

        public sealed class Race { public string Car = "", Track = "", Layout = "", Series = ""; public DateTime Utc; public bool His, OwnedCar, OwnedTrack; }
        public sealed class Recent { public string Car = "", Track = "", Id = ""; public DateTime When; }
        public sealed class Result
        {
            public string Mode = "none", Car = "", Track = "", Layout = "", Id = "", Series = ""; public DateTime RaceUtc;
            public bool Is(string m) { return Mode == m; }
        }

        // recents: newest first (as MY DRIVE keeps them; When = when that drive began). chosenCar/Track/Layout: MY DRIVE's choice
        // (state.ini), may be empty; chosenAtUtc: when he picked it (state.ini pickedAt; MinValue = not known, so not newer).
        public static Result Decide(Race next, List<Recent> recents, string chosenCar, string chosenTrack, string chosenLayout, DateTime chosenAtUtc, DateTime nowUtc)
        {
            Result r = new Result();
            recents = recents ?? new List<Recent>();
            if (next != null && next.Car.Length > 0 && next.Track.Length > 0 && next.Utc > nowUtc && (next.Utc - nowUtc).TotalMinutes <= WindowMinutes)
            {
                // the same car at the same track in his own drives: MY DRIVE's names (they are the Test Drive's names), the race's layout
                foreach (Recent x in recents)
                    if (OfficialCore.SameCar(x.Car, next.Car) && OfficialCore.SameTrack(x.Track, next.Track))
                    {
                        r.Mode = "race"; r.Car = x.Car; r.Track = x.Track; r.Layout = next.Layout; r.Id = ""; r.Series = next.Series; r.RaceUtc = next.Utc;
                        return r;
                    }
                // never driven there, but it is his series and he owns both: the schedule's names (a random series he could join never takes DRIVE)
                if (next.His && next.OwnedCar && next.OwnedTrack)
                {
                    r.Mode = "race"; r.Car = next.Car; r.Track = next.Track; r.Layout = next.Layout; r.Series = next.Series; r.RaceUtc = next.Utc;
                    return r;
                }
            }
            // his habit (USER-GUIDE, the DRIVE row): pick a car and track on the AI RACE screen, then DRIVE on MAIN. A pick made after his
            // newest drive began is what DRIVE AGAIN starts; an older pick (or none) gives way to the newest drive.
            bool chosen = (chosenCar ?? "").Length > 0 && (chosenTrack ?? "").Length > 0;
            if (chosen && (recents.Count == 0 || chosenAtUtc > recents[0].When))
            {
                r.Mode = "again"; r.Car = chosenCar; r.Track = chosenTrack; r.Layout = chosenLayout ?? "";
                return r;
            }
            if (recents.Count > 0)
            {
                Recent x = recents[0];
                r.Mode = "again"; r.Car = x.Car; r.Track = x.Track; r.Id = x.Id;      // irdeck's "mydrive pick r..." finds its last layout
                return r;
            }
            return r;
        }

        // one line for irdeck (the deck's DRIVE key asks GET /mydrive/pick): mode TAB id TAB car TAB track TAB layout TAB race start
        // (D4: the race's start in UTC, "2026-12-03T14:00:00Z", only when mode is race; irdeck reads the first five fields and ignores it.
        // The deck's DRIVE key reads the same time from /deck/summary's mydrive.pick.raceAt)
        public static string Line(Result r)
        {
            Func<string, string> c = delegate (string s) { return (s ?? "").Replace('\t', ' ').Replace('\r', ' ').Replace('\n', ' '); };
            string at = r.Mode == "race" && r.RaceUtc > DateTime.MinValue ? r.RaceUtc.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", System.Globalization.CultureInfo.InvariantCulture) : "";
            return c(r.Mode) + "\t" + c(r.Id) + "\t" + c(r.Car) + "\t" + c(r.Track) + "\t" + c(r.Layout) + "\t" + at;
        }
    }
}
