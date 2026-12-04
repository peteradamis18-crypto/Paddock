// The nightly check's pure rules (W5-4): when it is time, and what RIG's "nightly" part says. No irdash types in here, so
// tests\nightly-test.ps1 compiles this one file with a harness (fake clocks, a fixture file).
//   tests\nightly.txt   one line per night, newest last: yyyy-MM-ddTHH:mm <TAB> 1|0 <TAB> text      (written by tests\nightly.ps1)
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace IRDash
{
    static class NightlyRules
    {
        // 03:00 local, once a day. Also at the first tick after 03:00 when irdash was down at 03:00 (a restart at 03:30 still does it),
        // but never from 06:00 on. lastDay = the yyyyMMdd of the last night that has a line or was started ("" = none).
        public static bool IsTime(DateTime now, string lastDay, bool on)
        {
            if (!on) return false;
            if (lastDay == now.ToString("yyyyMMdd", CultureInfo.InvariantCulture)) return false;
            return now.Hour >= 3 && now.Hour < 6;
        }

        // the window closed (06:00 or later) without a run today
        public static bool WindowPassed(DateTime now, string lastDay, bool on)
        {
            return on && now.Hour >= 6 && now.Hour < 9 && lastDay != now.ToString("yyyyMMdd", CultureInfo.InvariantCulture);
        }

        // "yyyyMMdd" of the last line in the file, or ""
        public static string LastDay(string file)
        {
            string[] f = LastFields(file);
            return f == null ? "" : f[0].Substring(0, 10).Replace("-", "");
        }

        static string[] LastFields(string file)
        {
            try
            {
                if (file == null || !File.Exists(file)) return null;
                string last = null;
                foreach (string l in File.ReadAllLines(file, Encoding.UTF8)) if (l.Trim().Length > 0) last = l;
                if (last == null) return null;
                string[] f = last.Split('\t');
                if (f.Length < 3 || f[0].Length < 10 || f[2].Trim().Length == 0) return null;
                return f;
            }
            catch { return null; }
        }

        // W5-1's contract plus G2's structured fields, so RIG writes "03:00 OK" / "03:00 2 FIXED" itself instead of showing the sentence:
        // {"at":"2026-11-15T03:00","text":"Rig check 03:00: all good","ok":true,"time":"03:00","found":0,"fixed":0,"names":[],
        //  "skipped":false,"failed":false,"notChecked":[...]}. open = found - fixed: what the night left unfixed (S1/I7: HOME's RIG line
        //  shows it as a fault until a FIX IT check after it, or the next clean night). found = the things the night found (the "N things" of the line); fixed = how
        // many of them the Doctor started again ("(started it)" in that night's log, tests\last\nightly-yyyyMMdd.txt beside the file);
        // skipped = the rig was busy or Peter at the PC; failed = the check did not finish. No file or no usable line = null.
        public static string PartJson(string file)
        {
            string[] f = LastFields(file);
            if (f == null) return "null";
            string at = f[0].Trim(), text = f[2].Trim();
            string log = null;
            try
            {
                string day = at.Substring(0, 10).Replace("-", "");
                string lf = Path.Combine(Path.Combine(Path.GetDirectoryName(Path.GetFullPath(file)), "last"), "nightly-" + day + ".txt");
                if (File.Exists(lf)) log = File.ReadAllText(lf, Encoding.UTF8);
            }
            catch { log = null; }
            return Part(at, f[1].Trim() == "1", text, log);
        }

        // the part from one line and that night's log (null = no log): pure, so the test feeds it lines
        public static string Part(string at, bool ok, string text, string log)
        {
            string body = text;
            int c = body.IndexOf(": ", StringComparison.Ordinal);
            if (body.StartsWith("Rig check", StringComparison.Ordinal) && c >= 0) body = body.Substring(c + 2).Trim();
            bool skipped = body.StartsWith("skipped", StringComparison.Ordinal);
            bool failed = body.StartsWith("did not finish", StringComparison.Ordinal);
            int found = 0; List<string> names = new List<string>();
            int colon = body.IndexOf(':');
            if (!ok && !skipped && !failed && colon > 0)
            {
                string head = body.Substring(0, colon).Trim();          // "2 things"
                int sp = head.IndexOf(' ');
                int n; if (sp > 0 && int.TryParse(head.Substring(0, sp), NumberStyles.Integer, CultureInfo.InvariantCulture, out n)) found = n;
                foreach (string x in body.Substring(colon + 1).Split(',')) { string t = x.Trim(); if (t.Length > 0) names.Add(t); }
            }
            int fixedN = 0;
            if (found > 0 && log != null)
            {
                // the log's "the things in full: A was not running (started it); B ... (could not start it)"
                foreach (string l in log.Split('\n'))
                {
                    int i = l.IndexOf("the things in full:", StringComparison.Ordinal);
                    if (i < 0) continue;
                    int k = 0, p = i;
                    while ((p = l.IndexOf("(started it)", p, StringComparison.Ordinal)) >= 0) { k++; p++; }
                    fixedN = Math.Min(found, k);
                }
            }
            string time = at.Length >= 16 ? at.Substring(11, 5) : "";
            StringBuilder nb = new StringBuilder("[");
            for (int i = 0; i < names.Count; i++) { if (i > 0) nb.Append(','); nb.Append(Str(names[i])); }
            nb.Append(']');
            return "{\"at\":" + Str(at) + ",\"text\":" + Str(text) + ",\"ok\":" + (ok ? "true" : "false") + ",\"time\":" + Str(time) +
                   ",\"found\":" + found + ",\"fixed\":" + fixedN + ",\"names\":" + nb + ",\"skipped\":" + (skipped ? "true" : "false") +
                   ",\"failed\":" + (failed ? "true" : "false") + ",\"notChecked\":[\"recorder\",\"deck start page\"],\"open\":" + Math.Max(0, found - fixedN) + "}";
        }

        // may the check's Stream Deck restart go ahead? null = yes, else the reason. Only inside a check irdash started, once per check,
        // and only with the PC left alone for needIdle minutes.
        public static string DeckGate(bool checkRunning, bool alreadyTaken, double idleMinutes, double needIdle)
        {
            if (!checkRunning) return "no night check is running";
            if (alreadyTaken) return "the restart was already done in this check";
            if (idleMinutes < needIdle) return "the PC was used " + Math.Round(idleMinutes, 1).ToString(CultureInfo.InvariantCulture) + " minutes ago";
            return null;
        }

        // one file line (the script writes the same form)
        public static string Row(DateTime at, bool ok, string text)
        {
            return at.ToString("yyyy-MM-ddTHH:mm", CultureInfo.InvariantCulture) + "\t" + (ok ? "1" : "0") + "\t" + text.Replace("\t", " ").Replace("\r", " ").Replace("\n", " ");
        }

        // add a line, keep the newest 60
        public static void Append(string file, string row)
        {
            List<string> all = new List<string>();
            if (File.Exists(file)) foreach (string l in File.ReadAllLines(file, Encoding.UTF8)) if (l.Trim().Length > 0) all.Add(l);
            all.Add(row);
            if (all.Count > 60) all.RemoveRange(0, all.Count - 60);
            File.WriteAllLines(file, all.ToArray(), new UTF8Encoding(false));
        }

        static string Str(string s)
        {
            StringBuilder b = new StringBuilder("\"");
            foreach (char c in s)
            {
                if (c == '"') b.Append("\\\""); else if (c == '\\') b.Append("\\\\"); else if (c < 32) b.Append(' ');
                else b.Append(c);
            }
            return b.Append('"').ToString();
        }
    }
}
