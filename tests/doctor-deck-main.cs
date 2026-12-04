using System;
using System.IO;
using IRDash;

// W11-A: the Rig Doctor's Stream Deck fix and the deck-build.lock. deckwatch.cs is compiled on its own (the one age rule lives there).
namespace IRDash
{
    static class DoctorDeckT
    {
        static int bad;
        static void C(string what, bool ok) { Console.WriteLine((ok ? "ok " : "FAIL ") + what); if (!ok) bad++; }
        static void Main(string[] a)
        {
            string dir = a[0]; string lk = Path.Combine(dir, "deck-build.lock"); DateTime now = DateTime.Now;
            C("no lock file: not building", !DeckWatch.LockFresh(lk, now));
            File.WriteAllText(lk, "addon 1.16.0");
            C("a lock written just now: building", DeckWatch.LockFresh(lk, now));
            File.SetLastWriteTime(lk, now.AddMinutes(-4.5));
            C("a lock 4.5 min old: still building", DeckWatch.LockFresh(lk, now));
            File.SetLastWriteTime(lk, now.AddMinutes(-5.5));
            C("a lock 5.5 min old (a crashed build): stale, not building", !DeckWatch.LockFresh(lk, now));
            C("the age rule is one number, 5 min", DeckWatch.LockFreshMin == 5);

            // the doctor's decision over one lock: fresh = hold, one log line; stale = the old behaviour (go on and start it)
            bool logged = false, say;
            bool hold = DeckWatch.DoctorHold(true, ref logged, out say);
            C("fresh lock: the doctor holds (no start, no try used) and says one line", hold && say);
            int lines = say ? 1 : 0;
            for (int i = 0; i < 20; i++) { hold = DeckWatch.DoctorHold(true, ref logged, out say); if (say) lines++; if (!hold) lines += 100; }
            C("fresh lock, 20 more checks: still holding, still only one line in all (" + lines + ")", lines == 1);
            hold = DeckWatch.DoctorHold(false, ref logged, out say);
            C("stale or no lock: the old behaviour (not held, nothing said)", !hold && !say);
            hold = DeckWatch.DoctorHold(true, ref logged, out say);
            C("the next lock says its own one line again", hold && say);
            Console.WriteLine("UNIT-DONE " + bad);
        }
    }
}
