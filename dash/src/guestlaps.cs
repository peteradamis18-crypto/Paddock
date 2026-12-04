// guestlaps.cs (F2, 2026-12-03) - Friends mode's lap times come from irdash's own lap feed, not from the top screen.
// Before F2 the Friends frame (dash\www\v2\guest.js) watched its own lap list and sent each clean lap to /api/guest/lap: a lap that ended
// while the frame was reloading (a www change, the shell's own reload, a dropped stream) was never recorded (audit item 18, findings I12).
// Now the SDK reader (sdkreader.cs FeedFuel) gives every frame to GuestLaps.Live as well; a clean lap that iRacing counted comes out the
// moment it is decided, and Guest (irdash.cs) puts it on the board. The frame only shows.
//   clean = on track all the way, never on pit road, never off the track for two samples running (one blip is not an off, as LapRules),
//           no refuel or reset to the pits in it, and counted by iRacing (LiveJudge: lap 0, incident and "not its best" laps are out) when
//           the frame carries LapBestLapTime; without it the clean rule alone with the line-to-line time.
// Pure: no files, no clock, no Sdk. Fed FuelSample (fuel.cs) so the reader builds one sample for both. tests\guestlaps-test.ps1 drives it.
using System;

namespace IRDash
{
    sealed class GuestLapFeed
    {
        readonly object gate = new object();
        readonly LiveJudge judge = new LiveJudge();
        int lap = int.MinValue, sess = int.MinValue, offRun, incStart;
        bool dirty, pit, off, pending, pendingClean;
        double lapStartTime, lastTime = double.NaN, low, lastLlt, lastBest;
        public int Given;                                   // clean laps handed out since the start (tests, the log)

        public void Reset()
        {
            lock (gate) { judge.Reset(); pending = false; lap = int.MinValue; sess = int.MinValue; lastTime = double.NaN; offRun = 0; }
        }

        // one frame of the player's car; the time of a clean lap (iRacing's own, 3 decimals) the moment it is decided, else 0
        public double Feed(FuelSample s)
        {
            if (s == null) return 0;
            lock (gate)
            {
                // the fuel tracker's rate: 15 samples a second of sim time is plenty for a line crossing (it keeps the first frame after it)
                if (!double.IsNaN(lastTime) && s.SessionNum == sess && s.Time >= lastTime && s.Time - lastTime < FuelTracker.MinGap) return 0;
                double got = 0;
                if (s.SessionNum != sess || double.IsNaN(lastTime) || s.Time < lastTime - 1)
                {
                    // a new session or a new connection: joined mid-lap, so this lap is not a lap
                    judge.Reset(); pending = false; sess = s.SessionNum; low = s.Level; Start(s); dirty = true;
                }
                else
                {
                    if (s.Level < low) low = s.Level;
                    if (s.Level > low + 0.5) { if (pending) { pending = false; judge.Cancel(); } dirty = true; low = s.Level; }   // a refuel or a reset to the pits
                    if (s.OnPitRoad) pit = true;
                    if (!s.OnTrack) dirty = true;
                    if (s.Surface == 0) { if (++offRun >= 2) off = true; } else offRun = 0;
                    if (s.Lap == lap + 1)
                    {
                        double lineToLine = s.Time - lapStartTime;
                        bool clean = !dirty && !pit && !off && lap >= 1;
                        if (s.HaveBest)
                        {
                            judge.Line(lap, s.Time, lineToLine, lastBest, pit, s.Incidents > incStart, off ? 1 : 0, lastLlt);
                            pending = true; pendingClean = clean;
                        }
                        else if (clean && lineToLine >= LapRules.MinLap && lineToLine <= LapRules.MaxLap) got = Math.Round(lineToLine, 3);
                        Start(s);
                    }
                    else if (s.Lap != lap) { Start(s); dirty = true; }      // a jump (a tow, a reset): not a lap, and the next one starts mid-way
                }
                if (pending)
                {
                    LapRec r = judge.Poll(s.Time, s.LastLap, s.BestLap);
                    if (r != null) { pending = false; if (r.Counted && pendingClean) got = r.Time; }
                }
                lastTime = s.Time; lastLlt = s.LastLap; lastBest = s.BestLap;
                if (got > 0) Given++;
                return got;
            }
        }

        void Start(FuelSample s)
        {
            lap = s.Lap; lapStartTime = s.Time; incStart = s.Incidents;
            dirty = !s.OnTrack; pit = s.OnPitRoad; off = false; offRun = 0;
        }
    }

    static class GuestLaps
    {
        public static readonly GuestLapFeed Live = new GuestLapFeed();
    }
}
